--!strict

--[=[
	@within Server
	@interface ServerBuilder
	@server

	what [Sync.server] returns: set what the sync holds and who sees it,
	then [ServerBuilder:build] it

	```lua
	local stats = Sync.server("Stats")
		:set_data({ coins = 0, secret = "abc" })
		:set_players(player)
		:set_private_keys({ "secret" })
		:build()
	```
]=]

--[=[
	@class Server
	@server

	a sync on the server. it holds the data, sends what clients may see of it
	once [Server:replicate] runs, and sends events both ways

	each client gets one view of it: the players the replication filter picks
	get the main view, without the private keys, and the others get the shared
	view, with only the shared keys, or nothing when there are none
]=]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Signal = require(script.Parent.Parent.Signal)

const codec = require("./codec")
const net = require("./net")
const paths = require("./paths")
const store = require("./store")
const types = require("./types")

const Lync = net.Lync
const Net = net.Net

const MAX_BYTES = 900_000
const MAX_REFS = 2_000
const MAX_UNSTABLE_BYTES = 800
const MAX_UNSTABLE_REFS = 4
const MAX_TAG_BYTES = 10_000
const MAX_TAG_REFS = 100

type View = {
	name: paths.View,
	key: number,
	ops: { store.Op },
	ready: { store.Op },
	version: number,
	added: boolean,
}

type Sync = {
	_id: number,
	_name: string,
	_tags: { [any]: any },
	_store: store.Store,
	_parent: Sync?,
	_children: { Sync },
	_players: { Player },
	_group: any,
	_filter: types.ReplicationFilter,
	_shared: paths.Keys,
	_private: paths.Keys,
	_views: { main: View, shared: View? },
	_replicating: boolean,
	_auto: boolean,
	_shadow: store.Store?,
	_pending: { store.Op },
	_resend: boolean,
	_destroyed: boolean,
	_attached: RBXScriptConnection?,
	_actions: Signal.Signal<...any>,
	_clients: Signal.Signal<...any>,
}

type Builder = {
	_name: string,
	_data: any,
	_tags: { [any]: any },
	_parent: Sync?,
	_players: { Player },
	_filter: types.ReplicationFilter,
	_shared: { types.Path },
	_private: { types.Path },
	_auto: boolean,
	_built: boolean,
}

const Server = {}
Server.__index = Server

const Builder = {}
Builder.__index = Builder

local last_id = 0
const syncs: { [number]: Sync } = {}
const dirty: { [Sync]: true } = {}

const function check_alive(self: Sync, level: number)
	if self._destroyed then
		error(`the sync "{self._name}" is destroyed`, level + 1)
	end
end

const function to_players(players: any, method: string, level: number): { Player }
	if typeof(players) == "Instance" and (players :: Instance):IsA("Player") then
		return { players }
	elseif type(players) == "table" then
		for _, player in players do
			if typeof(player) ~= "Instance" or not player:IsA("Player") then
				error(`{method} takes a Player or a list of players, got a list with a {typeof(player)}`, level + 1)
			end
		end

		return players :: { Player }
	end

	error(`{method} takes a Player or a list of players, got a {typeof(players)}`, level + 1)
end

const function to_filter(filter: any, method: string, level: number): types.ReplicationFilter
	if filter ~= "Whitelist" and filter ~= "Blacklist" then
		error(`{method} takes "Whitelist" or "Blacklist", got {tostring(filter)}`, level + 1)
	end

	return filter
end

const function to_keys(keys: any, method: string, level: number): paths.Keys
	if type(keys) ~= "table" then
		error(`{method} takes a list of paths, got a {typeof(keys)}`, level + 1)
	end

	const normalized = {}
	for _, key in keys do
		if type(key) ~= "string" and type(key) ~= "table" then
			error(`{method} takes a list of paths, got a list with a {typeof(key)}`, level + 1)
		end

		const path = paths.normalize(key)
		if #path == 0 then
			error(`{method} got an empty path, a key is a part of the data`, level + 1)
		end

		table.insert(normalized, path)
	end

	return normalized
end

const function find_key(keys: paths.Keys, key: { any }): number?
	for index, existing in keys do
		if paths.equals(existing, key) then
			return index
		end
	end

	return nil
end

const function in_list(self: Sync, player: Player): boolean
	return table.find(self._players, player) ~= nil
end

const function view_of(self: Sync, player: Player): View?
	if not self._replicating or player.Parent ~= Players then
		return nil
	end

	const main = if self._filter == "Whitelist" then in_list(self, player) else not in_list(self, player)
	if main then
		return self._views.main
	end

	return self._views.shared
end

const function recipient_of(self: Sync, view: View): any
	const main = view.name == "main"
	if (self._filter == "Whitelist") == main then
		return self._group
	end

	return Lync.except(self._group)
end

const function main_players(self: Sync): { Player }
	const result = {}

	if not self._replicating then
		return result
	end

	for _, player in Players:GetPlayers() do
		if view_of(self, player) == self._views.main then
			table.insert(result, player)
		end
	end

	return result
end

const function filtered(self: Sync, view: View, value: any, path: { any }): (any, boolean)
	return paths.filter(value, path, view.name, self._shared, self._private)
end

const function op_for(self: Sync, view: View, op: store.Op): store.Op?
	const path = op.p or {}

	if op.k == "set" then
		const value, sent = filtered(self, view, op.v, path)
		return if sent then { k = "set", p = path, v = value } else nil
	elseif op.k == "reset" then
		const value = filtered(self, view, op.v, {})
		return { k = "reset", v = value }
	elseif op.k == "values" then
		const _, sent = filtered(self, view, {}, path)
		if not sent then
			return nil
		end

		const values = {}
		local any = false

		for key, item in op.v do
			const child = table.clone(path)
			table.insert(child, key)

			const value, kept = filtered(self, view, item, child)
			if kept then
				values[key] = value
				any = true
			end
		end

		return if any then { k = "values", p = path, v = values } else nil
	end

	if paths.sends_whole(path, view.name, self._shared, self._private) then
		return { k = op.k, p = path, v = paths.deep_copy(op.v), i = op.i }
	end

	const value, sent = filtered(self, view, paths.get(self._store.data, path), path)
	return if sent then { k = "set", p = path, v = value } else nil
end

const function each_view(self: Sync): { View }
	const views = { self._views.main }

	if self._views.shared then
		table.insert(views, self._views.shared)
	end

	return views
end

local fire_ops: (self: Sync, view: View, ops: { store.Op }) -> ()

function fire_ops(self: Sync, view: View, ops: { store.Op })
	const bytes, refs = codec.encode(ops)
	if buffer.len(bytes) > MAX_BYTES or #refs > MAX_REFS then
		if #ops == 1 then
			error(
				`the sync "{self._name}" can not send "{paths.to_string(ops[1].p or {})}", it is larger than 900 KB or holds more than 2000 instances`,
				0
			)
		end

		const half = #ops // 2
		fire_ops(self, view, table.move(ops, 1, half, 1, {}))
		fire_ops(self, view, table.move(ops, half + 1, #ops, 1, {}))

		return
	end

	view.version += 1
	Net.changes:fireClient(
		recipient_of(self, view),
		{
			key = view.key,
			version = view.version,
			bytes = bytes,
			refs = refs,
		}
	)
end

const function encode_tags(self: Sync): (buffer, { Instance })
	const bytes, refs = codec.encode(self._tags)
	if buffer.len(bytes) > MAX_TAG_BYTES or #refs > MAX_TAG_REFS then
		error(`the tags of the sync "{self._name}" are larger than 10 KB or hold more than 100 instances`, 0)
	end

	return bytes, refs
end

const function add_record(self: Sync, view: View)
	const tags, tag_refs = encode_tags(self)
	Net.records:audience(view.key, recipient_of(self, view))
	Net.records:add(
		view.key,
		{
			key = view.key,
			name = self._name,
			tags = tags,
			tag_refs = tag_refs,
			parent = if self._parent then self._parent._id else 0,
		}
	)

	view.added = true
	view.ready = {}
end

const function remove_record(view: View)
	if view.added then
		Net.records:remove(view.key)
	end

	view.added = false
	view.ops = {}
	view.ready = {}
end

const function seal(self: Sync)
	if not net.is_started() then
		return
	end

	dirty[self] = nil
	for _, view in each_view(self) do
		if self._replicating and not view.added then
			add_record(self, view)
		end

		if #view.ready == 0 or not view.added then
			continue
		end

		const ready = view.ready
		view.ready = {}

		fire_ops(self, view, ready)
	end
end

const function seal_all()
	for sync in dirty do
		const ok, err = pcall(seal, sync)
		if not ok then
			task.spawn(error, err, 0)
		end
	end
end

const function queue(list: { store.Op }, op: store.Op)
	if op.k == "reset" then
		table.clear(list)
	end

	table.insert(list, op)
end

const function change(self: Sync, op: store.Op): any
	const result = store.apply(self._store, op)

	if not self._replicating or (not self._auto and self._resend) then
		return result
	end

	for _, view in each_view(self) do
		const sent = op_for(self, view, op)
		if sent then
			queue(if self._auto then view.ready else view.ops, sent)
		end
	end

	if self._auto then
		dirty[self] = true
	else
		queue(self._pending, { k = op.k, p = op.p, v = paths.deep_copy(op.v), i = op.i })
	end

	return result
end

const function sent_data(self: Sync): any
	return if self._shadow then self._shadow.data else self._store.data
end

const function update_shared(self: Sync)
	const shared = self._views.shared
	if #self._shared > 0 and not shared then
		self._views.shared = {
			name = "shared",
			key = self._id * 2 + 1,
			ops = {},
			ready = {},
			version = 0,
			added = false,
		}

		if self._replicating then
			dirty[self] = true
		end
	elseif #self._shared == 0 and shared then
		remove_record(shared)
		self._views.shared = nil
	end
end

const function keys_changed(self: Sync)
	update_shared(self)

	if not self._replicating then
		return
	end

	if self._auto then
		change(self, { k = "reset", v = self._store.data })
		return
	end

	for _, view in each_view(self) do
		view.ops = {}
		queue(view.ready, { k = "reset", v = filtered(self, view, sent_data(self), {}) })
	end

	self._pending = {}
	self._resend = true
	dirty[self] = true
end

const function release(self: Sync)
	const shadow = self._shadow :: store.Store

	if self._resend then
		self._resend = false
		shadow.data = paths.deep_copy(self._store.data)

		for _, view in each_view(self) do
			view.ops = {}
			queue(view.ready, { k = "reset", v = filtered(self, view, self._store.data, {}) })
		end
	else
		for _, op in self._pending do
			store.apply(shadow, op)
		end

		for _, view in each_view(self) do
			for _, op in view.ops do
				queue(view.ready, op)
			end

			view.ops = {}
		end
	end

	self._pending = {}
	dirty[self] = true
end

const function pack(kind: string, action: string?, ...: any): any
	return { k = kind, a = action, v = table.pack(...) }
end

const function fire_event(self: Sync, view: View, to: any, unstable: boolean, event: any, level: number)
	if not net.is_started() then
		return
	end

	seal(self)

	const bytes, refs = codec.encode(event)

	if unstable then
		if buffer.len(bytes) > MAX_UNSTABLE_BYTES or #refs > MAX_UNSTABLE_REFS then
			error(
				`an unstable event takes up to 800 bytes and 4 instances, these arguments take {buffer.len(bytes)} bytes and {#refs} instances`,
				level + 1
			)
		end

		Net.unstable_events:fireClient(to, { key = view.key, bytes = bytes, refs = refs })
	else
		if buffer.len(bytes) > MAX_BYTES or #refs > MAX_REFS then
			error(
				`an event takes up to 900 KB and 2000 instances, these arguments take {buffer.len(bytes)} bytes and {#refs} instances`,
				level + 1
			)
		end

		Net.events:fireClient(to, { key = view.key, bytes = bytes, refs = refs })
	end
end

const function fire_players(self: Sync, players: { Player }, unstable: boolean, event: any, level: number)
	const by_view: { [View]: { Player } } = {}
	for _, player in players do
		const view = view_of(self, player)
		if view then
			by_view[view] = by_view[view] or {}
			table.insert(by_view[view], player)
		end
	end

	for view, list in by_view do
		fire_event(self, view, list, unstable, event, level + 1)
	end
end

const function in_range(player: Player, position: Vector3, range: number): boolean
	const character = player.Character
	if not character then
		return false
	end

	return (character:GetPivot().Position - position).Magnitude <= range
end

const function except_set(except: any, method: string, level: number): { [Player]: true }
	const set = {}
	for _, player in to_players(except, method, level + 1) do
		set[player] = true
	end

	return set
end

const function new_builder(name: string): Builder
	if type(name) ~= "string" or #name == 0 or #name > 100 then
		error(
			`Sync.server takes a name of 1 to 100 characters, got {if type(name) == "string" then `"{name}"` else `a {typeof(name)}`}`,
			3
		)
	end

	return setmetatable(
		{
			_name = name,
			_data = nil,
			_tags = {},
			_parent = nil,
			_players = {},
			_filter = "Whitelist",
			_shared = {},
			_private = {},
			_auto = false,
			_built = false,
		},
		Builder
	) :: any
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_data
	@param data any
	@return ServerBuilder
	@server

	sets the data the sync starts with, `{}` when it is never set. the sync
	keeps this table, it is not copied
]=]
function Builder.set_data(self: Builder, data: any): Builder
	self._data = data
	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_parent
	@param parent Server
	@return ServerBuilder
	@server

	puts the sync under `parent`. it is destroyed with its parent, and a client
	finds it with [Client:get_child]
]=]
function Builder.set_parent(self: Builder, parent: Sync): Builder
	if type(parent) ~= "table" or getmetatable(parent :: any) ~= Server then
		error(`set_parent takes a sync, got a {typeof(parent)}`, 2)
	end

	check_alive(parent, 2)
	self._parent = parent

	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_tags
	@param tags { [any]: any }
	@return ServerBuilder
	@server

	sets the tags clients find the sync by with [Sync.client]
]=]
function Builder.set_tags(self: Builder, tags: { [any]: any }): Builder
	if type(tags) ~= "table" then
		error(`set_tags takes a table, got a {typeof(tags)}`, 2)
	end

	self._tags = tags
	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_players
	@param players Player | { Player }
	@return ServerBuilder
	@server

	sets the list of players the replication filter reads
]=]
function Builder.set_players(self: Builder, players: Player | { Player }): Builder
	self._players = table.clone(to_players(players, "set_players", 2))
	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_replication_filter
	@param filter ReplicationFilter
	@return ServerBuilder
	@server

	"Whitelist", the default, sends the main view to the list and the shared view
	to the others. "Blacklist" is the other way around
]=]
function Builder.set_replication_filter(self: Builder, filter: types.ReplicationFilter): Builder
	self._filter = to_filter(filter, "set_replication_filter", 2)
	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_shared_keys
	@param keys { Path }
	@return ServerBuilder
	@server

	sets the keys the players of the shared view get. without shared keys, they
	get nothing
]=]
function Builder.set_shared_keys(self: Builder, keys: { types.Path }): Builder
	to_keys(keys, "set_shared_keys", 2)
	self._shared = keys

	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method set_private_keys
	@param keys { Path }
	@return ServerBuilder
	@server

	sets the keys that never leave the server
]=]
function Builder.set_private_keys(self: Builder, keys: { types.Path }): Builder
	to_keys(keys, "set_private_keys", 2)
	self._private = keys

	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method replicate_on_change
	@return ServerBuilder
	@server

	sends the sync to the players that see it as soon as it is built, and each
	change at the end of the frame it is made in, without [Server:replicate].
	before `Lync.start`, it waits for it

	```lua
	local round = Sync.server("Round"):set_data({ time = 0 }):replicate_on_change():build()
	round:set_value("time", 10) -- sent at the end of the frame
	```
]=]
function Builder.replicate_on_change(self: Builder): Builder
	self._auto = true
	return self
end

--[=[
	@within Server
	@category ServerBuilder
	@method build
	@return Server
	@server

	builds the sync, once. without [ServerBuilder:replicate_on_change], it is
	not sent to clients until [Server:replicate]
]=]
function Builder.build(self: Builder): Sync
	if self._built then
		error(`the builder of "{self._name}" already built its sync, a builder builds once`, 2)
	end

	if not RunService:IsServer() then
		error("Sync.server is for the server, clients use Sync.client", 2)
	end

	self._built = true

	last_id += 1

	const id = last_id
	const group = Lync.group()

	for _, player in self._players do
		group:add(player)
	end

	const sync: Sync = setmetatable(
		{
			_id = id,
			_name = self._name,
			_tags = self._tags,
			_store = store.new(if self._data == nil then {} else self._data),
			_parent = nil,
			_children = {},
			_players = self._players,
			_group = group,
			_filter = self._filter,
			_shared = to_keys(self._shared, "set_shared_keys", 2),
			_private = to_keys(self._private, "set_private_keys", 2),
			_views = {
				main = { name = "main", key = id * 2, ops = {}, ready = {}, version = 0, added = false },
				shared = nil,
			},
			_replicating = self._auto,
			_auto = self._auto,
			_shadow = nil,
			_pending = {},
			_resend = false,
			_destroyed = false,
			_attached = nil,
			_actions = Signal.new(),
			_clients = Signal.new(),
		},
		Server
	) :: any

	update_shared(sync)
	syncs[id] = sync
	net.start_flushing(seal_all)

	if sync._auto then
		dirty[sync] = true
	end

	if self._parent then
		check_alive(self._parent, 2)
		sync._parent = self._parent
		table.insert(self._parent._children, sync)
	end

	return sync
end

--[=[
	@within Server
	@method get_data
	@return any
	@server

	returns the data, the table itself
]=]
function Server.get_data(self: Sync): any
	return self._store.data
end

--[=[
	@within Server
	@method get_value
	@param path Path?
	@return any
	@server

	returns the value at `path`, or nil when a table on the way is missing
]=]
function Server.get_value(self: Sync, path: types.Path?): any
	return paths.get(self._store.data, paths.normalize(path))
end

--[=[
	@within Server
	@method get_debug_info
	@return string
	@server

	returns the name, the id and the tags of the sync, for logs
]=]
function Server.get_debug_info(self: Sync): string
	const tags = {}
	for key, value in self._tags do
		table.insert(tags, `{tostring(key)}={tostring(value)}`)
	end

	table.sort(tags)
	return `[Sync] "{self._name}" #{self._id}, tags \{{table.concat(tags, ", ")}\}, {if self._replicating then "replicating" else "not replicating"}`
end

--[=[
	@within Server
	@method is_destroyed
	@return boolean
	@server

	returns whether the sync is destroyed
]=]
function Server.is_destroyed(self: Sync): boolean
	return self._destroyed
end

--[=[
	@within Server
	@method get_tags
	@return { [any]: any }
	@server

	returns the tags
]=]
function Server.get_tags(self: Sync): { [any]: any }
	return self._tags
end

--[=[
	@within Server
	@method get_tag_value
	@param name string
	@return any
	@server

	returns the tag `name`
]=]
function Server.get_tag_value(self: Sync, name: string): any
	return self._tags[name]
end

--[=[
	@within Server
	@method get_players
	@return { Player }
	@server

	returns the players that get the main view
]=]
function Server.get_players(self: Sync): { Player }
	if self._filter == "Blacklist" then
		const result = {}
		for _, player in Players:GetPlayers() do
			if not in_list(self, player) then
				table.insert(result, player)
			end
		end

		return result
	end

	return table.clone(self._players)
end

--[=[
	@within Server
	@method is_player_replicated
	@param player Player
	@return boolean
	@server

	returns whether `player` gets the main view
]=]
function Server.is_player_replicated(self: Sync, player: Player): boolean
	if self._filter == "Whitelist" then
		return in_list(self, player)
	end

	return not in_list(self, player)
end

--[=[
	@within Server
	@method has_player_access
	@param player Player
	@return boolean
	@server

	returns whether `player` gets the main view or the shared one
]=]
function Server.has_player_access(self: Sync, player: Player): boolean
	return Server.is_player_replicated(self, player) or #self._shared > 0
end

--[=[
	@within Server
	@method get_shared_keys
	@return { string }
	@server

	returns the shared keys as "a/b" strings
]=]
function Server.get_shared_keys(self: Sync): { string }
	const keys = {}
	for _, key in self._shared do
		table.insert(keys, paths.to_string(key))
	end

	return keys
end

--[=[
	@within Server
	@method get_private_keys
	@return { string }
	@server

	returns the private keys as "a/b" strings
]=]
function Server.get_private_keys(self: Sync): { string }
	const keys = {}
	for _, key in self._private do
		table.insert(keys, paths.to_string(key))
	end

	return keys
end

--[=[
	@within Server
	@method get_replication_filter
	@return ReplicationFilter
	@server

	returns the replication filter
]=]
function Server.get_replication_filter(self: Sync): types.ReplicationFilter
	return self._filter
end

--[=[
	@within Server
	@method set_data
	@param data any
	@return Server
	@server

	replaces the whole data, and tells every observer
]=]
function Server.set_data(self: Sync, data: any): Sync
	check_alive(self, 2)
	change(self, { k = "reset", v = data })

	return self
end

--[=[
	@within Server
	@method set_value
	@param path Path
	@param value any
	@return Server
	@server

	sets the value at `path`. errors when the table it goes in is missing
]=]
function Server.set_value(self: Sync, path: types.Path, value: any): Sync
	check_alive(self, 2)

	const keys = paths.normalize(path)
	if #keys == 0 then
		error("set_value takes the path of a value, set_data replaces the whole data", 2)
	end

	paths.parent_of(self._store.data, keys, 3)
	change(self, { k = "set", p = keys, v = value })

	return self
end

--[=[
	@within Server
	@method set_values
	@param path Path?
	@param values { [any]: any }
	@return Server
	@server

	sets each key of `values` in the table at `path`, sent as one change
]=]
function Server.set_values(self: Sync, path: types.Path?, values: { [any]: any }): Sync
	check_alive(self, 2)

	if type(values) ~= "table" then
		error(`set_values takes a table of values, got a {typeof(values)}`, 2)
	end

	const keys = paths.normalize(path)
	paths.table_at(self._store.data, keys, 3)
	change(self, { k = "values", p = keys, v = values })

	return self
end

--[=[
	@within Server
	@method update_value
	@param path Path
	@param callback (value: any) -> any
	@return Server
	@server

	sets the value at `path` to what `callback` returns for the current one
]=]
function Server.update_value(self: Sync, path: types.Path, callback: (value: any) -> any): Sync
	check_alive(self, 2)

	if type(callback) ~= "function" then
		error(`update_value takes a function, got a {typeof(callback)}`, 2)
	end

	const keys = paths.normalize(path)
	if #keys == 0 then
		error("update_value takes the path of a value, set_data replaces the whole data", 2)
	end

	paths.parent_of(self._store.data, keys, 3)
	change(self, { k = "set", p = keys, v = callback(paths.get(self._store.data, keys)) })

	return self
end

const function add_to(self: Sync, path: types.Path, amount: number, limit: number?, sign: number, method: string): Sync
	check_alive(self, 3)

	if type(amount) ~= "number" then
		error(`{method} takes a number, got a {typeof(amount)}`, 3)
	end

	const keys = paths.normalize(path)
	paths.parent_of(self._store.data, keys, 4)

	const value = paths.get(self._store.data, keys)
	if type(value) ~= "number" then
		error(`{method} needs a number at "{paths.to_string(keys)}", there is a {typeof(value)}`, 3)
	end

	local new = value + amount * sign

	if limit then
		new = if sign > 0 then math.min(new, limit) else math.max(new, limit)
	end

	change(self, { k = "set", p = keys, v = new })
	return self
end

--[=[
	@within Server
	@method increment_value
	@param path Path
	@param amount number
	@param max number?
	@return Server
	@server

	adds `amount` to the number at `path`, up to `max`. errors when it is not a
	number
]=]
function Server.increment_value(self: Sync, path: types.Path, amount: number, max: number?): Sync
	return add_to(self, path, amount, max, 1, "increment_value")
end

--[=[
	@within Server
	@method decrement_value
	@param path Path
	@param amount number
	@param min number?
	@return Server
	@server

	takes `amount` from the number at `path`, down to `min`. errors when it is
	not a number
]=]
function Server.decrement_value(self: Sync, path: types.Path, amount: number, min: number?): Sync
	return add_to(self, path, amount, min, -1, "decrement_value")
end

--[=[
	@within Server
	@method table_insert
	@param path Path?
	@param value any
	@param index number?
	@return number
	@server

	inserts `value` in the array at `path`, at the end without `index`, and
	returns the index it took
]=]
function Server.table_insert(self: Sync, path: types.Path?, value: any, index: number?): number
	check_alive(self, 2)

	const keys = paths.normalize(path)
	const array = paths.table_at(self._store.data, keys, 3)

	if index ~= nil and (type(index) ~= "number" or index < 1 or index > #array + 1 or index % 1 ~= 0) then
		error(`table_insert takes an index from 1 to {#array + 1}, got {tostring(index)}`, 2)
	end

	const at = index or #array + 1
	change(self, { k = "insert", p = keys, v = value, i = at })

	return at
end

--[=[
	@within Server
	@method table_remove
	@param path Path?
	@param index number
	@return any
	@server

	removes index `index` of the array at `path` and returns what it held
]=]
function Server.table_remove(self: Sync, path: types.Path?, index: number): any
	check_alive(self, 2)

	const keys = paths.normalize(path)
	const array = paths.table_at(self._store.data, keys, 3)

	if type(index) ~= "number" or index < 1 or index > #array or index % 1 ~= 0 then
		error(`table_remove takes an index from 1 to {#array}, got {tostring(index)}`, 2)
	end

	return change(self, { k = "remove", p = keys, i = index })
end

--[=[
	@within Server
	@method add_shared_key
	@param key Path
	@return Server
	@server

	adds a shared key. the players of the shared view get it right away
]=]
function Server.add_shared_key(self: Sync, key: types.Path): Sync
	check_alive(self, 2)

	const path = to_keys({ key }, "add_shared_key", 2)[1]
	if not find_key(self._shared, path) then
		table.insert(self._shared, path)
		keys_changed(self)
	end

	return self
end

--[=[
	@within Server
	@method remove_shared_key
	@param key Path
	@return Server
	@server

	removes a shared key. the players of the shared view lose it right away
]=]
function Server.remove_shared_key(self: Sync, key: types.Path): Sync
	check_alive(self, 2)

	const index = find_key(self._shared, to_keys({ key }, "remove_shared_key", 2)[1])
	if index then
		table.remove(self._shared, index)
		keys_changed(self)
	end

	return self
end

--[=[
	@within Server
	@method add_private_key
	@param key Path
	@return Server
	@server

	adds a private key. clients lose it right away
]=]
function Server.add_private_key(self: Sync, key: types.Path): Sync
	check_alive(self, 2)

	const path = to_keys({ key }, "add_private_key", 2)[1]
	if not find_key(self._private, path) then
		table.insert(self._private, path)
		keys_changed(self)
	end

	return self
end

--[=[
	@within Server
	@method remove_private_key
	@param key Path
	@return Server
	@server

	removes a private key. clients that see the value get it right away
]=]
function Server.remove_private_key(self: Sync, key: types.Path): Sync
	check_alive(self, 2)

	const index = find_key(self._private, to_keys({ key }, "remove_private_key", 2)[1])
	if index then
		table.remove(self._private, index)
		keys_changed(self)
	end

	return self
end

--[=[
	@within Server
	@method set_replication_filter
	@param filter ReplicationFilter
	@return Server
	@server

	changes the replication filter. clients move to their new view and keep their
	copy
]=]
function Server.set_replication_filter(self: Sync, filter: types.ReplicationFilter): Sync
	check_alive(self, 2)

	self._filter = to_filter(filter, "set_replication_filter", 2)

	if self._replicating then
		seal(self)

		for _, view in each_view(self) do
			if view.added then
				Net.records:audience(view.key, recipient_of(self, view))
			end
		end
	end

	return self
end

--[=[
	@within Server
	@method observe_data
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@server

	calls `callback` with the data now, then each time it changes, with a copy of
	the data before
]=]
function Server.observe_data(self: Sync, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)
	task.spawn(callback, self._store.data, nil)

	return store.observe_data(self._store, callback)
end

--[=[
	@within Server
	@method observe_value
	@param path Path?
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@server

	calls `callback` with the value at `path` now, then each time it changes,
	even through a table above or under it
]=]
function Server.observe_value(self: Sync, path: types.Path?, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)

	const keys = paths.normalize(path)
	task.spawn(callback, paths.get(self._store.data, keys), nil)

	return store.observe(self._store, "value", keys, callback)
end

--[=[
	@within Server
	@method observe_values
	@param path Path?
	@param callback (new: { [any]: any }, old: { [any]: any }?) -> ()
	@return Connection
	@server

	the same as [Server:observe_value], for a table
]=]
function Server.observe_values(self: Sync, path: types.Path?, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)

	const keys = paths.normalize(path)
	task.spawn(callback, paths.get(self._store.data, keys), nil)

	return store.observe(self._store, "values", keys, callback)
end

--[=[
	@within Server
	@method observe_table_inserted
	@param path Path?
	@param callback (index: number, value: any) -> ()
	@return Connection
	@server

	calls `callback` each time [Server:table_insert] inserts in the array at
	`path`
]=]
function Server.observe_table_inserted(self: Sync, path: types.Path?, callback: (index: number, value: any) -> ()): types.Connection
	check_alive(self, 2)
	return store.observe(self._store, "inserted", paths.normalize(path), callback)
end

--[=[
	@within Server
	@method observe_table_removed
	@param path Path?
	@param callback (index: number, value: any) -> ()
	@return Connection
	@server

	calls `callback` each time [Server:table_remove] removes from the array at
	`path`
]=]
function Server.observe_table_removed(self: Sync, path: types.Path?, callback: (index: number, value: any) -> ()): types.Connection
	check_alive(self, 2)
	return store.observe(self._store, "removed", paths.normalize(path), callback)
end

--[=[
	@within Server
	@method observe_action
	@param name string
	@param callback (...any) -> ()
	@return Connection
	@server

	calls `callback` with the arguments each time the action `name` is performed
]=]
function Server.observe_action(self: Sync, name: string, callback: (...any) -> ()): types.Connection
	check_alive(self, 2)

	return self._actions:connect(function(action: string, ...: any)
		if action == name then
			callback(...)
		end
	end)
end

--[=[
	@within Server
	@method observe_client
	@param callback (player: Player, ...any) -> ()
	@return Connection
	@server

	calls `callback` with the player and the arguments each time a client that
	sees the sync calls [Client:fire_server]
]=]
function Server.observe_client(self: Sync, callback: (player: Player, ...any) -> ()): types.Connection
	check_alive(self, 2)
	return self._clients:connect(callback)
end

--[=[
	@within Server
	@method perform_action
	@param name string
	@param ... any
	@server

	runs the action `name` here and on each client of the main view
]=]
function Server.perform_action(self: Sync, name: string, ...: any)
	check_alive(self, 2)

	if type(name) ~= "string" then
		error(`perform_action takes the name of an action, got a {typeof(name)}`, 2)
	end

	if self._replicating then
		fire_event(self, self._views.main, recipient_of(self, self._views.main), false, pack("a", name, ...), 2)
	end

	self._actions:fire(name, ...)
end

--[=[
	@within Server
	@method add_players
	@param players Player | { Player }
	@return Server
	@server

	adds players to the list
]=]
function Server.add_players(self: Sync, players: Player | { Player }): Sync
	check_alive(self, 2)
	seal(self)

	for _, player in to_players(players, "add_players", 2) do
		if not in_list(self, player) then
			table.insert(self._players, player)
			self._group:add(player)
		end
	end

	return self
end

--[=[
	@within Server
	@method remove_players
	@param players Player | { Player }
	@return Server
	@server

	removes players from the list
]=]
function Server.remove_players(self: Sync, players: Player | { Player }): Sync
	check_alive(self, 2)
	seal(self)

	for _, player in to_players(players, "remove_players", 2) do
		const index = table.find(self._players, player)
		if index then
			table.remove(self._players, index)
			self._group:remove(player)
		end
	end

	return self
end

const function fire_one(self: Sync, player: Player, unstable: boolean, ...: any)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		error(`fire_client takes a Player, got a {typeof(player)}`, 3)
	end

	const view = view_of(self, player)
	if view then
		fire_event(self, view, player, unstable, pack("c", nil, ...), 3)
	end
end

const function fire_all(self: Sync, unstable: boolean, ...: any)
	if self._replicating then
		const main = self._views.main
		fire_event(self, main, recipient_of(self, main), unstable, pack("c", nil, ...), 3)
	end
end

const function fire_except(self: Sync, except: any, unstable: boolean, ...: any)
	const skipped = except_set(except, "fire_clients_except", 3)
	const players = {}

	for _, player in main_players(self) do
		if not skipped[player] then
			table.insert(players, player)
		end
	end

	fire_players(self, players, unstable, pack("c", nil, ...), 3)
end

const function fire_predicate(self: Sync, predicate: (Player) -> boolean, unstable: boolean, ...: any)
	if type(predicate) ~= "function" then
		error(`fire_clients_predicate takes a function, got a {typeof(predicate)}`, 3)
	end

	const players = {}
	for _, player in main_players(self) do
		if predicate(player) then
			table.insert(players, player)
		end
	end

	fire_players(self, players, unstable, pack("c", nil, ...), 3)
end

const function fire_range(
	self: Sync,
	position: Vector3,
	range: number,
	keep: ((Player) -> boolean)?,
	unstable: boolean,
	...: any
)
	if typeof(position) ~= "Vector3" or type(range) ~= "number" then
		error(`fire_clients_in_range takes a Vector3 and a number, got a {typeof(position)} and a {typeof(range)}`, 3)
	end

	const players = {}
	for _, player in main_players(self) do
		if in_range(player, position, range) and (keep == nil or keep(player)) then
			table.insert(players, player)
		end
	end

	fire_players(self, players, unstable, pack("c", nil, ...), 3)
end

--[=[
	@within Server
	@method fire_client
	@param player Player
	@param ... any
	@return Server
	@server

	sends the arguments to `player`, whichever view it gets, after what changed
	before. does nothing when it does not see the sync
]=]
function Server.fire_client(self: Sync, player: Player, ...: any): Sync
	check_alive(self, 2)
	fire_one(self, player, false, ...)

	return self
end

--[=[
	@within Server
	@method fire_clients
	@param ... any
	@return Server
	@server

	sends the arguments to each client of the main view
]=]
function Server.fire_clients(self: Sync, ...: any): Sync
	check_alive(self, 2)
	fire_all(self, false, ...)

	return self
end

--[=[
	@within Server
	@method fire_clients_except
	@param except Player | { Player }
	@param ... any
	@return Server
	@server

	sends the arguments to each client of the main view but `except`
]=]
function Server.fire_clients_except(self: Sync, except: Player | { Player }, ...: any): Sync
	check_alive(self, 2)
	fire_except(self, except, false, ...)

	return self
end

--[=[
	@within Server
	@method fire_clients_predicate
	@param predicate (player: Player) -> boolean
	@param ... any
	@return Server
	@server

	sends the arguments to each client of the main view `predicate` keeps
]=]
function Server.fire_clients_predicate(self: Sync, predicate: (Player) -> boolean, ...: any): Sync
	check_alive(self, 2)
	fire_predicate(self, predicate, false, ...)

	return self
end

--[=[
	@within Server
	@method fire_clients_in_range
	@param position Vector3
	@param range number
	@param ... any
	@return Server
	@server

	sends the arguments to each client of the main view whose character is within
	`range` of `position`
]=]
function Server.fire_clients_in_range(self: Sync, position: Vector3, range: number, ...: any): Sync
	check_alive(self, 2)
	fire_range(self, position, range, nil, false, ...)

	return self
end

--[=[
	@within Server
	@method fire_clients_in_range_except
	@param position Vector3
	@param range number
	@param except Player | { Player }
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_in_range], but not to `except`
]=]
function Server.fire_clients_in_range_except(
	self: Sync,
	position: Vector3,
	range: number,
	except: Player | { Player },
	...: any
): Sync
	check_alive(self, 2)
	const skipped = except_set(except, "fire_clients_in_range_except", 2)
	fire_range(
		self,
		position,
		range,
		function(player)
			return not skipped[player]
		end,
		false,
		...
	)

	return self
end

--[=[
	@within Server
	@method fire_clients_in_range_predicate
	@param position Vector3
	@param range number
	@param predicate (player: Player) -> boolean
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_in_range], only to the players `predicate`
	keeps
]=]
function Server.fire_clients_in_range_predicate(
	self: Sync,
	position: Vector3,
	range: number,
	predicate: (Player) -> boolean,
	...: any
): Sync
	check_alive(self, 2)

	if type(predicate) ~= "function" then
		error(`fire_clients_in_range_predicate takes a function, got a {typeof(predicate)}`, 2)
	end

	fire_range(self, position, range, predicate, false, ...)
	return self
end

--[=[
	@within Server
	@method unstable_fire_client
	@param player Player
	@param ... any
	@return Server
	@server

	the same as [Server:fire_client], unreliable: it can be lost or come out of
	order, and takes up to 800 bytes and 4 instances
]=]
function Server.unstable_fire_client(self: Sync, player: Player, ...: any): Sync
	check_alive(self, 2)
	fire_one(self, player, true, ...)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients], unreliable
]=]
function Server.unstable_fire_clients(self: Sync, ...: any): Sync
	check_alive(self, 2)
	fire_all(self, true, ...)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients_except
	@param except Player | { Player }
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_except], unreliable
]=]
function Server.unstable_fire_clients_except(self: Sync, except: Player | { Player }, ...: any): Sync
	check_alive(self, 2)
	fire_except(self, except, true, ...)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients_predicate
	@param predicate (player: Player) -> boolean
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_predicate], unreliable
]=]
function Server.unstable_fire_clients_predicate(self: Sync, predicate: (Player) -> boolean, ...: any): Sync
	check_alive(self, 2)
	fire_predicate(self, predicate, true, ...)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients_in_range
	@param position Vector3
	@param range number
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_in_range], unreliable
]=]
function Server.unstable_fire_clients_in_range(self: Sync, position: Vector3, range: number, ...: any): Sync
	check_alive(self, 2)
	fire_range(self, position, range, nil, true, ...)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients_in_range_except
	@param position Vector3
	@param range number
	@param except Player | { Player }
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_in_range_except], unreliable
]=]
function Server.unstable_fire_clients_in_range_except(
	self: Sync,
	position: Vector3,
	range: number,
	except: Player | { Player },
	...: any
): Sync
	check_alive(self, 2)
	const skipped = except_set(except, "unstable_fire_clients_in_range_except", 2)

	fire_range(
		self,
		position,
		range,
		function(player)
			return not skipped[player]
		end,
		true,
		...
	)

	return self
end

--[=[
	@within Server
	@method unstable_fire_clients_in_range_predicate
	@param position Vector3
	@param range number
	@param predicate (player: Player) -> boolean
	@param ... any
	@return Server
	@server

	the same as [Server:fire_clients_in_range_predicate], unreliable
]=]
function Server.unstable_fire_clients_in_range_predicate(
	self: Sync,
	position: Vector3,
	range: number,
	predicate: (Player) -> boolean,
	...: any
): Sync
	check_alive(self, 2)

	if type(predicate) ~= "function" then
		error(`unstable_fire_clients_in_range_predicate takes a function, got a {typeof(predicate)}`, 2)
	end

	fire_range(self, position, range, predicate, true, ...)
	return self
end

--[=[
	@within Server
	@method set_parent
	@param parent Server
	@return Server
	@server

	moves the sync under `parent`. errors when `parent` is under this sync
]=]
function Server.set_parent(self: Sync, parent: Sync): Sync
	check_alive(self, 2)

	if type(parent) ~= "table" or getmetatable(parent :: any) ~= Server then
		error(`set_parent takes a sync, got a {typeof(parent)}`, 2)
	end

	check_alive(parent, 2)

	local ancestor: Sync? = parent
	while ancestor do
		if ancestor == self then
			error(`the sync "{self._name}" can not be under itself`, 2)
		end

		ancestor = ancestor._parent
	end

	const old = self._parent
	if old then
		const index = table.find(old._children, self)
		if index then
			table.remove(old._children, index)
		end
	end

	self._parent = parent
	table.insert(parent._children, self)

	for _, view in each_view(self) do
		if view.added then
			Net.records:update(view.key, { parent = parent._id })
		end
	end

	return self
end

--[=[
	@within Server
	@method attach_to
	@param instance Instance
	@return Server
	@server

	destroys the sync when `instance` is destroyed
]=]
function Server.attach_to(self: Sync, instance: Instance): Sync
	check_alive(self, 2)

	if typeof(instance) ~= "Instance" then
		error(`attach_to takes an Instance, got a {typeof(instance)}`, 2)
	end

	if self._attached then
		self._attached:Disconnect()
	end

	self._attached = instance.Destroying:Connect(function()
		Server.destroy(self)
	end)

	return self
end

--[=[
	@within Server
	@method replicate
	@return Server
	@server

	sends what changed since the last call at the end of the frame, all at once.
	the first call sends the sync to the players that see it. until the next
	call, a player that comes gets the data as it was at the last one

	with [ServerBuilder:replicate_on_change], changes go out on their own, and
	this only sends the sync again after [Server:stop_replicate]

	```lua
	page:set_value("coins", 10)
	page:table_insert("inventory", "Sword")
	page:replicate() -- both go out together
	```
]=]
function Server.replicate(self: Sync): Sync
	check_alive(self, 2)

	if not self._replicating then
		self._replicating = true

		if not self._auto then
			self._shadow = store.new(paths.deep_copy(self._store.data))
			self._pending = {}
			self._resend = false
		end

		dirty[self] = true
	elseif not self._auto then
		release(self)
	end

	return self
end

--[=[
	@within Server
	@method stop_replicate
	@return Server
	@server

	takes the sync away from every client, until the next [Server:replicate]
]=]
function Server.stop_replicate(self: Sync): Sync
	check_alive(self, 2)

	if not self._replicating then
		return self
	end

	seal(self)
	self._replicating = false
	self._shadow = nil
	self._pending = {}
	self._resend = false

	dirty[self] = nil
	for _, view in each_view(self) do
		remove_record(view)
	end

	return self
end

--[=[
	@within Server
	@method destroy
	@server

	destroys the sync and the ones under it, here and on every client
]=]
function Server.destroy(self: Sync)
	if self._destroyed then
		return
	end

	for _, child in table.clone(self._children) do
		Server.destroy(child)
	end

	if self._replicating then
		seal(self)
		for _, view in each_view(self) do
			remove_record(view)
		end

		self._replicating = false
	end

	if self._parent then
		const index = table.find(self._parent._children, self)
		if index then
			table.remove(self._parent._children, index)
		end
	end

	if self._attached then
		self._attached:Disconnect()
		self._attached = nil
	end

	self._destroyed = true
	dirty[self] = nil
	syncs[self._id] = nil

	self._group:destroy()
	self._actions:destroy()
	self._clients:destroy()

	table.clear(self._store.watchers)
	table.clear(self._store.data_watchers)
end

const function seen_by(key: any, player: Player): (Sync?, View?)
	if type(key) ~= "number" then
		return nil, nil
	end

	const sync = syncs[key // 2]
	if not sync or sync._destroyed then
		return nil, nil
	end

	const view = view_of(sync, player)
	if not view or view.key ~= key then
		return nil, nil
	end

	return sync, view
end

const function on_event(value: any, player: Player)
	const sync = seen_by(value.key, player)
	if not sync then
		return
	end

	const ok, event = pcall(codec.decode, value.bytes, value.refs)
	if not ok or type(event) ~= "table" or event.k ~= "s" or type(event.v) ~= "table" or type(event.v.n) ~= "number" then
		return
	end

	sync._clients:fire(player, table.unpack(event.v, 1, event.v.n))
end

if RunService:IsServer() then
	Net.fetch:onServer(function(request: any, player: Player)
		const sync, view = seen_by(request.key, player)
		if not sync or not view then
			return { found = false, version = 0, bytes = buffer.create(0), refs = {} }
		end

		seal(sync)
		const data = filtered(sync, view, sent_data(sync), {})
		const bytes, refs = codec.encode(data)

		if buffer.len(bytes) > MAX_BYTES or #refs > MAX_REFS then
			task.spawn(
				error,
				`the data of the sync "{sync._name}" is larger than 900 KB or holds more than 2000 instances`,
				0
			)

			return { found = false, version = 0, bytes = buffer.create(0), refs = {} }
		end

		return { found = true, version = view.version, bytes = bytes, refs = refs }
	end)

	Net.events:onServer(on_event)
	Net.unstable_events:onServer(on_event)

	Players.PlayerRemoving:Connect(function(player: Player)
		for _, sync in syncs do
			const index = table.find(sync._players, player)
			if index then
				table.remove(sync._players, index)
				sync._group:remove(player)
			end
		end
	end)
end

return {
	new = new_builder,
	is = function(value: any): boolean
		return type(value) == "table" and getmetatable(value) == Server
	end,
}

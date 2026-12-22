--!strict

--[=[
	@class Client
	@client

	the copy of a sync on a client, from [Sync.client]. it holds what this
	client sees of the data and follows every change the server makes. it is
	destroyed when the server destroys the sync or stops sending it here
]=]

const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)

const codec = require("./codec")
const net = require("./net")
const paths = require("./paths")
const store = require("./store")
const types = require("./types")

const Net = net.Net

const MAX_BYTES = 900_000
const MAX_REFS = 2_000
const MAX_UNSTABLE_BYTES = 800
const MAX_UNSTABLE_REFS = 4
const SWITCH_DELAY = 0.5

type Entry = {
	kind: "changes" | "event",
	version: number,
	bytes: buffer,
	refs: { Instance? },
}

type Copy = {
	_id: number,
	_key: number,
	_name: string,
	_tags: { [any]: any },
	_store: store.Store,
	_parent_id: number,
	_children: { Copy },
	_version: number,
	_ready: boolean,
	_announced: boolean,
	_destroyed: boolean,
	_removing: thread?,
	_server: Signal.Signal<...any>,
	_actions: Signal.Signal<...any>,
}

const Client = {}
Client.__index = Client

const copies: { [number]: Copy } = {}
const pending: { [number]: { Entry } } = {}

const arrived: Signal.Signal<Copy> = Signal.new()
const gone: Signal.Signal<Copy> = Signal.new()

const function check_alive(self: Copy, level: number)
	if self._destroyed then
		error(`the sync "{self._name}" is destroyed`, level + 1)
	end
end

const function parent_of(self: Copy): Copy?
	const parent = copies[self._parent_id]
	return if parent and parent._announced then parent else nil
end

const function unlink(self: Copy)
	for _, parent in copies do
		const index = table.find(parent._children, self)
		if index then
			table.remove(parent._children, index)
		end
	end
end

const function link(self: Copy)
	const parent = parent_of(self)
	if parent and not table.find(parent._children, self) then
		table.insert(parent._children, self)
	end
end

const function dispatch(self: Copy, entry: Entry)
	if entry.kind == "changes" then
		if entry.version <= self._version then
			return
		end

		self._version = entry.version
		for _, op in codec.decode(entry.bytes, entry.refs) do
			store.apply(self._store, op)
		end

		return
	end

	const event = codec.decode(entry.bytes, entry.refs)
	if event.k == "c" then
		self._server:fire(table.unpack(event.v, 1, event.v.n))
	elseif event.k == "a" then
		self._actions:fire(event.a, table.unpack(event.v, 1, event.v.n))
	end
end

const function receive(key: number, entry: Entry)
	const copy = copies[key // 2]
	if copy and copy._key == key and copy._ready then
		dispatch(copy, entry)
		return
	end

	pending[key] = pending[key] or {}
	table.insert(pending[key], entry)
end

const function announce(self: Copy)
	self._announced = true
	link(self)

	for _, child in copies do
		if child._parent_id == self._id and child._announced then
			link(child)
		end
	end

	arrived:fire(self)
end

const function fetch(self: Copy, key: number)
	const ok, reply = Net.fetch:request({ key = key })

	if self._destroyed or self._key ~= key then
		return
	end

	if not ok or not reply.found then
		return
	end

	const data = codec.decode(reply.bytes, reply.refs)
	self._version = reply.version

	if self._announced then
		store.apply(self._store, { k = "reset", v = data })
	else
		self._store.data = data
	end

	self._ready = true

	const entries = pending[key]
	pending[key] = nil

	if entries then
		for _, entry in entries do
			dispatch(self, entry)
		end
	end

	if not self._announced then
		announce(self)
	end
end

const function destroy(self: Copy)
	if self._destroyed then
		return
	end

	self._destroyed = true
	self._ready = false

	copies[self._id] = nil
	pending[self._key] = nil
	unlink(self)

	gone:fire(self)
	self._server:destroy()
	self._actions:destroy()

	table.clear(self._store.watchers)
	table.clear(self._store.data_watchers)
end

const function on_added(key: number, record: any)
	const id = key // 2
	const tags = codec.decode(record.tags, record.tag_refs)
	local copy = copies[id]

	if copy then
		if copy._removing then
			task.cancel(copy._removing)
			copy._removing = nil
		end

		copy._key = key
		copy._ready = false
		copy._tags = tags

		if copy._parent_id ~= record.parent then
			unlink(copy)
			copy._parent_id = record.parent
			link(copy)
		end
	else
		copy = setmetatable(
			{
				_id = id,
				_key = key,
				_name = record.name,
				_tags = tags,
				_store = store.new({}),
				_parent_id = record.parent,
				_children = {},
				_version = 0,
				_ready = false,
				_announced = false,
				_destroyed = false,
				_removing = nil,
				_server = Signal.new(),
				_actions = Signal.new(),
			},
			Client
		) :: any

		copies[id] = copy :: Copy
	end

	task.spawn(fetch, copy :: Copy, key)
end

const function on_changed(key: number, record: any)
	const copy = copies[key // 2]
	if copy and copy._key == key and copy._parent_id ~= record.parent then
		unlink(copy)
		copy._parent_id = record.parent
		link(copy)
	end
end

const function on_removed(key: number)
	pending[key] = nil

	const copy = copies[key // 2]
	if not copy or copy._key ~= key then
		return
	end

	copy._ready = false
	copy._removing = task.delay(
		SWITCH_DELAY,
		function()
			copy._removing = nil
			destroy(copy)
		end
	)
end

if RunService:IsClient() then
	Net.records:onAdded(on_added)
	Net.records:onChanged(on_changed)
	Net.records:onRemoved(on_removed)

	Net.changes:onClient(function(value: any)
		receive(value.key, { kind = "changes", version = value.version, bytes = value.bytes, refs = value.refs })
	end)

	const function on_event(value: any)
		receive(value.key, { kind = "event", version = 0, bytes = value.bytes, refs = value.refs })
	end

	Net.events:onClient(on_event)
	Net.unstable_events:onClient(on_event)
	net.start_flushing()
end

const function matches(self: Copy, name: string, tags: { [any]: any }?): boolean
	if self._name ~= name or self._destroyed or not self._announced then
		return false
	end

	if tags then
		for key, value in tags do
			if not paths.deep_equals(self._tags[key], value) then
				return false
			end
		end
	end

	return true
end

const function wait_for(find: (Copy?) -> any, stop: ((Copy) -> any)?): types.Future<...any>
	return Future.new(function(pass)
		const found = find(nil)
		if found ~= nil then
			pass(found)
			return
		end

		local settled = false
		local arrived_connection: types.Connection? = nil
		local gone_connection: types.Connection? = nil

		const function settle(...: any)
			if settled then
				return
			end

			settled = true

			if arrived_connection then
				arrived_connection:disconnect()
			end

			if gone_connection then
				gone_connection:disconnect()
			end

			pass(...)
		end

		arrived_connection = arrived:connect(function(copy)
			const result = find(copy)
			if result ~= nil then
				settle(result)
			end
		end)

		const stopper = stop
		if stopper then
			gone_connection = gone:connect(function(copy)
				const result = stopper(copy)
				if result ~= nil then
					settle(result)
				end
			end)
		end
	end)
end

const function find(name: string, tags: { [any]: any }?): types.Future<any>
	if type(name) ~= "string" then
		error(`Sync.client takes the name of a sync, got a {typeof(name)}`, 3)
	end

	if tags ~= nil and type(tags) ~= "table" then
		error(`Sync.client takes a table of tags, got a {typeof(tags)}`, 3)
	end

	if not RunService:IsClient() then
		error("Sync.client is for clients, the server builds syncs with Sync.server", 3)
	end

	return wait_for(function(copy)
		if copy then
			return if matches(copy, name, tags) then copy else nil
		end

		for _, existing in copies do
			if matches(existing, name, tags) then
				return existing
			end
		end

		return nil
	end) :: any
end

--[=[
	@within Client
	@method get_data
	@return any
	@client

	returns the data this client sees
]=]
function Client.get_data(self: Copy): any
	return self._store.data
end

--[=[
	@within Client
	@method get_value
	@param path Path?
	@return any
	@client

	returns the value at `path`, or nil when a table on the way is missing
]=]
function Client.get_value(self: Copy, path: types.Path?): any
	return paths.get(self._store.data, paths.normalize(path))
end

--[=[
	@within Client
	@method get_debug_info
	@return string
	@client

	returns the name, the id, the tags and the view of the sync, for logs
]=]
function Client.get_debug_info(self: Copy): string
	const tags = {}
	for key, value in self._tags do
		table.insert(tags, `{tostring(key)}={tostring(value)}`)
	end

	table.sort(tags)
	return `[Sync] "{self._name}" #{self._id}, tags \{{table.concat(tags, ", ")}\}, {if self._key % 2 == 1 then "shared view" else "main view"}`
end

--[=[
	@within Client
	@method is_destroyed
	@return boolean
	@client

	returns whether the copy is destroyed, after the server destroyed the sync
	or stopped sending it to this client
]=]
function Client.is_destroyed(self: Copy): boolean
	return self._destroyed
end

--[=[
	@within Client
	@method get_tags
	@return { [any]: any }
	@client

	returns the tags
]=]
function Client.get_tags(self: Copy): { [any]: any }
	return self._tags
end

--[=[
	@within Client
	@method get_tag_value
	@param name string
	@return any
	@client

	returns the tag `name`
]=]
function Client.get_tag_value(self: Copy, name: string): any
	return self._tags[name]
end

--[=[
	@within Client
	@method get_children
	@return { Client }
	@client

	returns the copies under this one that this client has
]=]
function Client.get_children(self: Copy): { Copy }
	return table.clone(self._children)
end

--[=[
	@within Client
	@method get_parent
	@return Future<boolean, Client | string>
	@client

	resolves with true and the parent once this client has it, or false and why
	when there is none or the copy is destroyed first
]=]
function Client.get_parent(self: Copy): types.Future<boolean, any>
	return wait_for(
		function(copy)
			if self._destroyed then
				return { false, `the sync "{self._name}" is destroyed` }
			elseif self._parent_id == 0 then
				return { false, `the sync "{self._name}" has no parent` }
			end

			const parent = parent_of(self)
			if parent and (copy == nil or copy == parent) then
				return { true, parent }
			end

			return nil
		end,
		function(copy)
			return if copy == self then { false, `the sync "{self._name}" is destroyed` } else nil
		end
	):and_then(function(result: any)
		return result[1], result[2]
	end) :: any
end

--[=[
	@within Client
	@method get_child
	@param name string
	@return Future<boolean, Client | string>
	@client

	resolves with true and the first child named `name` once this client has it,
	or false and why when the copy is destroyed first
]=]
function Client.get_child(self: Copy, name: string): types.Future<boolean, any>
	if type(name) ~= "string" then
		error(`get_child takes the name of a sync, got a {typeof(name)}`, 2)
	end

	return wait_for(
		function(copy)
			if self._destroyed then
				return { false, `the sync "{self._name}" is destroyed` }
			end

			for _, child in self._children do
				if child._name == name and (copy == nil or copy == child) then
					return { true, child }
				end
			end

			return nil
		end,
		function(copy)
			return if copy == self then { false, `the sync "{self._name}" is destroyed` } else nil
		end
	):and_then(function(result: any)
		return result[1], result[2]
	end) :: any
end

--[=[
	@within Client
	@method observe_data
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@client

	calls `callback` with the data now, then each time it changes, with a copy of
	the data before
]=]
function Client.observe_data(self: Copy, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)
	task.spawn(callback, self._store.data, nil)

	return store.observe_data(self._store, callback)
end

--[=[
	@within Client
	@method observe_value
	@param path Path?
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@client

	calls `callback` with the value at `path` now, then each time it changes,
	even through a table above or under it
]=]
function Client.observe_value(self: Copy, path: types.Path?, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)

	const keys = paths.normalize(path)
	task.spawn(callback, paths.get(self._store.data, keys), nil)

	return store.observe(self._store, "value", keys, callback)
end

--[=[
	@within Client
	@method observe_values
	@param path Path?
	@param callback (new: { [any]: any }, old: { [any]: any }?) -> ()
	@return Connection
	@client

	the same as [Client:observe_value], for a table
]=]
function Client.observe_values(self: Copy, path: types.Path?, callback: (new: any, old: any) -> ()): types.Connection
	check_alive(self, 2)

	const keys = paths.normalize(path)
	task.spawn(callback, paths.get(self._store.data, keys), nil)

	return store.observe(self._store, "values", keys, callback)
end

--[=[
	@within Client
	@method observe_table_inserted
	@param path Path?
	@param callback (index: number, value: any) -> ()
	@return Connection
	@client

	calls `callback` each time the server inserts in the array at `path`
]=]
function Client.observe_table_inserted(self: Copy, path: types.Path?, callback: (index: number, value: any) -> ()): types.Connection
	check_alive(self, 2)
	return store.observe(self._store, "inserted", paths.normalize(path), callback)
end

--[=[
	@within Client
	@method observe_table_removed
	@param path Path?
	@param callback (index: number, value: any) -> ()
	@return Connection
	@client

	calls `callback` each time the server removes from the array at `path`
]=]
function Client.observe_table_removed(self: Copy, path: types.Path?, callback: (index: number, value: any) -> ()): types.Connection
	check_alive(self, 2)
	return store.observe(self._store, "removed", paths.normalize(path), callback)
end

--[=[
	@within Client
	@method observe_action
	@param name string
	@param callback (...any) -> ()
	@return Connection
	@client

	calls `callback` with the arguments each time the server performs the action
	`name`
]=]
function Client.observe_action(self: Copy, name: string, callback: (...any) -> ()): types.Connection
	check_alive(self, 2)

	return self._actions:connect(function(action: string, ...: any)
		if action == name then
			callback(...)
		end
	end)
end

--[=[
	@within Client
	@method observe_server
	@param callback (...any) -> ()
	@return Connection
	@client

	calls `callback` with the arguments of each fire_client the server sends this
	client
]=]
function Client.observe_server(self: Copy, callback: (...any) -> ()): types.Connection
	check_alive(self, 2)
	return self._server:connect(callback)
end

--[ FIRE SERVER ]--

const function fire(self: Copy, unstable: boolean, ...: any)
	check_alive(self, 3)
	const bytes, refs = codec.encode({ k = "s", v = table.pack(...) })

	if unstable then
		if buffer.len(bytes) > MAX_UNSTABLE_BYTES or #refs > MAX_UNSTABLE_REFS then
			error(
				`an unstable event takes up to 800 bytes and 4 instances, these arguments take {buffer.len(bytes)} bytes and {#refs} instances`,
				3
			)
		end

		Net.unstable_events:fireServer({ key = self._key, bytes = bytes, refs = refs })
	else
		if buffer.len(bytes) > MAX_BYTES or #refs > MAX_REFS then
			error(
				`an event takes up to 900 KB and 2000 instances, these arguments take {buffer.len(bytes)} bytes and {#refs} instances`,
				3
			)
		end

		Net.events:fireServer({ key = self._key, bytes = bytes, refs = refs })
	end
end

--[=[
	@within Client
	@method fire_server
	@param ... any
	@client

	sends the arguments to the server, which hears them with
	[Server:observe_client]
]=]
function Client.fire_server(self: Copy, ...: any)
	fire(self, false, ...)
end

--[=[
	@within Client
	@method unstable_fire_server
	@param ... any
	@client

	the same as [Client:fire_server], unreliable: it can be lost or come out of
	order, and takes up to 800 bytes and 4 instances
]=]
function Client.unstable_fire_server(self: Copy, ...: any)
	fire(self, true, ...)
end

return {
	find = find,
}

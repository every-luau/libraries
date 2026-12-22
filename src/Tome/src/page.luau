--!strict

const RunService = game:GetService("RunService")

const Atom = require(script.Parent.Parent.Atom)
const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)
const Sync = require(script.Parent.Parent.Sync)
const Thread = require(script.Parent.Parent.Thread)

const changes = require("./changes")
const paths = require("./paths")
const record = require("./record")

type Change = changes.Change

export type CommitState = "pending" | "saved" | "undone"

export type Host = {
	save: (page: ServerPage) -> Future.Future<boolean>,
	close: (page: ServerPage, reason: string) -> Future.Future<boolean>,
	failed: (page: ServerPage, reason: string, message: string) -> (),
}

export type Replication = {
	name: string,
	private: { any },
	shared: { any },
}

export type Commit = {
	_page: ServerPage,
	_before: any,
	_changes: { Change },
	_name: string?,
	_id: string,
	_given_id: boolean,
	_state: CommitState,
	_saving: boolean?,
}

type Watcher = {
	kind: "value" | "inserted" | "removed",
	path: { any },
	callback: (...any) -> (),
}

export type ServerPage = {
	_key: string,
	_player: Player?,
	_host: Host,
	_schema: any,
	_setup: record.Setup,
	_replication: Replication,
	_committed: any,
	_working: any?,
	_changes: { Change },
	_trace: string?,
	_commits: { Commit },
	_ids: { string },
	_meta: record.Metadata,
	_session: string,
	_open: boolean,
	_close_after_save: boolean,
	_held: number,
	_watchers: { Watcher },
	_data_watchers: { (new: any, old: any) -> () },
	_sync: any?,
	saved: Signal.Signal<{ Commit }>,
	closed: Signal.Signal<string>,
}

const ServerPage = {}
ServerPage.__index = ServerPage

const CommitClass = {}
CommitClass.__index = CommitClass

local made_ids = 0

const function make_id(): string
	made_ids += 1
	return `{string.format("%x", math.floor(os.clock() * 1000))}-{made_ids}-{math.random(0, 2 ^ 30)}`
end

const function check_open(self: ServerPage, level: number)
	if not self._open then
		error(`the page "{self._key}" is closed`, level + 1)
	end
end

const function read(self: ServerPage): any
	return if self._working ~= nil then self._working else self._committed
end

--[ OBSERVERS AND REPLICATION ]--

const function notify(self: ServerPage, before: any, after: any, list: { Change }?)
	for _, watcher in table.clone(self._watchers) do
		if watcher.kind == "value" then
			const old = paths.get(before, watcher.path)
			const new = paths.get(after, watcher.path)

			if not paths.deep_equals(old, new) then
				Thread(watcher.callback, new, old)
			end
		elseif list then
			for _, change in list do
				if paths.equals(change.path, watcher.path) and change.kind == (if watcher.kind == "inserted" then "insert" else "remove") then
					Thread(watcher.callback, change.value, change.index)
				end
			end
		end
	end

	for _, callback in table.clone(self._data_watchers) do
		Thread(callback, after, before)
	end
end

const function send(self: ServerPage, before: any, list: { Change })
	const sync = self._sync
	if sync == nil then
		return
	end

	const scratch = paths.deep_copy(before)
	for _, change in list do
		changes.apply(scratch, change)

		if change.kind == "insert" then
			sync:table_insert(change.path, change.value, change.index)
		elseif change.kind == "remove" then
			sync:table_remove(change.path, change.index)
		else
			sync:set_value(change.path, paths.deep_copy(paths.get(scratch, change.path)))
		end
	end

	sync:replicate()
end

const function send_all(self: ServerPage)
	const sync = self._sync
	if sync then
		sync:set_data(paths.deep_copy(self._committed))
		sync:replicate()
	end
end

const function make_sync(self: ServerPage, players: { Player }): any
	return Sync.server(self._replication.name)
		:set_data(paths.deep_copy(self._committed))
		:set_tags({ key = self._key })
		:set_players(players)
		:set_private_keys(self._replication.private)
		:set_shared_keys(self._replication.shared)
		:build()
		:replicate()
end

--[ CONSTRUCTORS ]--

const page = {}

function page.new(options: {
	key: string,
	player: Player?,
	host: Host,
	setup: record.Setup,
	replication: Replication,
	data: any,
	ids: { string },
	meta: record.Metadata,
	session: string,
}): ServerPage
	const self: ServerPage = setmetatable({
		_key = options.key,
		_player = options.player,
		_host = options.host,
		_schema = options.setup.schema,
		_setup = options.setup,
		_replication = options.replication,
		_committed = options.data,
		_working = nil,
		_changes = {},
		_trace = nil,
		_commits = {},
		_ids = table.clone(options.ids),
		_meta = options.meta,
		_session = options.session,
		_open = true,
		_close_after_save = false,
		_held = 0,
		_watchers = {},
		_data_watchers = {},
		_sync = nil,
		saved = Signal.new(),
		closed = Signal.new(),
	}, ServerPage) :: any

	if options.player then
		self._sync = make_sync(self, { options.player })
	end

	return self
end

function page.snapshot(self: ServerPage): (any, { Commit })
	return paths.deep_copy(self._committed), table.clone(self._commits)
end

function page.given_ids(list: { Commit }): { string }
	const ids = {}
	for _, commit in list do
		if commit._given_id then
			table.insert(ids, commit._id)
		end
	end

	return ids
end

function page.after_save(self: ServerPage, list: { Commit }, mail: { record.Mail }, ids: { string })
	for _, commit in list do
		if commit._state == "pending" then
			commit._state = "saved"
			commit._before = nil
			const index = table.find(self._commits, commit)

			if index then
				table.remove(self._commits, index)
			end
		end
	end

	for _, id in ids do
		if not table.find(self._ids, id) then
			table.insert(self._ids, id)
		end
	end

	for _, letter in mail do
		const before = self._committed
		const after = changes.apply_all(before, letter.changes)

		if after == nil then
			continue
		end

		self._committed = after
		for _, commit in self._commits do
			commit._before = changes.apply_all(commit._before, letter.changes) or commit._before
		end

		if self._working ~= nil then
			self._working = changes.apply_all(self._working, letter.changes) or self._working
		end

		const commit: Commit = setmetatable({
			_page = self,
			_before = nil,
			_changes = letter.changes,
			_name = nil,
			_id = letter.id,
			_given_id = true,
			_state = "saved",
		}, CommitClass) :: any

		table.insert(list, commit)
		notify(self, before, after, letter.changes)
		send(self, before, letter.changes)
	end

	if #list > 0 then
		self.saved:fire(list)
	end
end

function page.shut(self: ServerPage, reason: string)
	if not self._open then
		return
	end

	self._open = false

	if self._sync then
		self._sync:destroy()
		self._sync = nil
	end

	self.closed:fire(reason)
	table.clear(self._watchers)
	table.clear(self._data_watchers)
end

function page.take_changes(self: ServerPage): { Change }
	const list = self._changes
	self._changes = {}
	self._working = nil

	return list
end

page.make_id = make_id

--[ READS ]--

--[=[
	@class ServerPage
	@server

	a page of a tome: the data of one player or one key, held by this server. changes are made on it, committed, then saved
]=]
--[=[
	@within ServerPage
	@prop saved Signal<{ Commit }>
	@server

	fires with the commits a save wrote, and the ones the mail of [Tome:edit] brought
]=]
--[=[
	@within ServerPage
	@prop closed Signal<CloseReason>
	@server

	fires once when the page closes
]=]
--[=[
	@within ServerPage
	@method get_value
	@param path Path
	@return any
	@server

	returns the value at `path`, with the changes not committed
]=]
function ServerPage.get_value(self: ServerPage, path: any): any
	return paths.get(read(self), paths.normalize(path, "get_value", 2))
end

--[=[
	@within ServerPage
	@method get_data
	@return Data
	@server

	returns the whole data, with the changes not committed
]=]
function ServerPage.get_data(self: ServerPage): any
	return read(self)
end

--[=[
	@within ServerPage
	@method get_key
	@return string
	@server

	returns the key of the page in the DataStore
]=]
function ServerPage.get_key(self: ServerPage): string
	return self._key
end

--[=[
	@within ServerPage
	@method get_player
	@return Player?
	@server

	returns the player of the page while they are in the game
]=]
function ServerPage.get_player(self: ServerPage): Player?
	const player = self._player
	if player and player.Parent == nil then
		return nil
	end

	return player
end

--[=[
	@within ServerPage
	@method get_metadata
	@return Metadata
	@server

	returns when the page was made, how many times it opened, its version and its players
]=]
function ServerPage.get_metadata(self: ServerPage): record.Metadata
	return table.clone(self._meta)
end

--[=[
	@within ServerPage
	@method is_open
	@return boolean
	@server

	returns false once the page closed
]=]
function ServerPage.is_open(self: ServerPage): boolean
	return self._open
end

--[ CHANGES ]--

const function write(self: ServerPage, change: Change, level: number): ServerPage
	const _, known = changes.schema_at(self._schema, change.path)
	if not known then
		error(`"{paths.to_string(change.path)}" is not in the schema of the page`, level + 1)
	end

	if self._working == nil then
		self._working = paths.deep_copy(self._committed)

		if RunService:IsStudio() then
			self._trace = debug.traceback("the first change not committed was made here", level + 1)
		end
	end

	const ok, reason, index = changes.apply(self._working, change)
	if not ok then
		error(reason, level + 1)
	end

	if change.kind == "insert" then
		change.index = index
	end

	table.insert(self._changes, change)
	return self
end

--[=[
	@within ServerPage
	@method set
	@param path Path
	@param value any
	@return ServerPage
	@server

	sets the value at `path`
]=]
function ServerPage.set(self: ServerPage, path: any, value: any): ServerPage
	check_open(self, 2)
	return write(self, { kind = "set", path = paths.normalize(path, "set", 2), value = value }, 2)
end

--[=[
	@within ServerPage
	@method update
	@param path Path
	@param callback (value: any) -> any
	@return ServerPage
	@server

	sets the value at `path` to what `callback` returns from a copy of it
]=]
function ServerPage.update(self: ServerPage, path: any, callback: (value: any) -> any): ServerPage
	check_open(self, 2)

	if type(callback) ~= "function" then
		error(`update takes a function, got a {typeof(callback)}`, 2)
	end

	const keys = paths.normalize(path, "update", 2)
	const value = callback(paths.deep_copy(paths.get(read(self), keys)))

	return write(self, { kind = "update", path = keys, value = value }, 2)
end

const function add(self: ServerPage, kind: "increment" | "decrement", path: any, amount: number): ServerPage
	check_open(self, 3)

	if type(amount) ~= "number" or amount ~= amount then
		error(`{kind} takes a number, got a {typeof(amount)}`, 3)
	end

	return write(self, { kind = kind, path = paths.normalize(path, kind, 3), value = amount }, 3)
end

--[=[
	@within ServerPage
	@method increment
	@param path Path
	@param amount number
	@return ServerPage
	@server

	adds `amount` to the number at `path`
]=]
function ServerPage.increment(self: ServerPage, path: any, amount: number): ServerPage
	return add(self, "increment", path, amount)
end

--[=[
	@within ServerPage
	@method decrement
	@param path Path
	@param amount number
	@return ServerPage
	@server

	takes `amount` from the number at `path`
]=]
function ServerPage.decrement(self: ServerPage, path: any, amount: number): ServerPage
	return add(self, "decrement", path, amount)
end

--[=[
	@within ServerPage
	@method insert
	@param path Path
	@param value any
	@param index number?
	@return ServerPage
	@server

	inserts `value` in the array at `path`, at the end without an index
]=]
function ServerPage.insert(self: ServerPage, path: any, value: any, index: number?): ServerPage
	check_open(self, 2)
	return write(self, { kind = "insert", path = paths.normalize(path, "insert", 2), value = value, index = index }, 2)
end

--[=[
	@within ServerPage
	@method remove
	@param path Path
	@param index_or_value any
	@return ServerPage
	@server

	removes an index of the array at `path` when given a number, else the first item equal to it
]=]
function ServerPage.remove(self: ServerPage, path: any, index_or_value: any): ServerPage
	check_open(self, 2)
	const keys = paths.normalize(path, "remove", 2)
	const array = paths.get(read(self), keys)

	if type(array) ~= "table" then
		error(`there is no array at "{paths.to_string(keys)}"`, 2)
	end

	local index = index_or_value

	if type(index_or_value) ~= "number" then
		index = nil
		for at, item in array do
			if paths.deep_equals(item, index_or_value) then
				index = at
				break
			end
		end

		if index == nil then
			error(`there is no {tostring(index_or_value)} in the array at "{paths.to_string(keys)}"`, 2)
		end
	end

	return write(self, { kind = "remove", path = keys, value = paths.deep_copy(array[index]), index = index }, 2)
end

--[=[
	@within ServerPage
	@method reset
	@param path Path
	@return ServerPage
	@server

	sets the value at `path` back to the default of the schema
]=]
function ServerPage.reset(self: ServerPage, path: any): ServerPage
	check_open(self, 2)
	const keys = paths.normalize(path, "reset", 2)
	const node = changes.schema_at(self._schema, keys)

	if node == nil then
		error(`reset needs a path the schema gives a default for, "{paths.to_string(keys)}" is not in a struct`, 2)
	end

	return write(self, { kind = "reset", path = keys, value = node:reconcile(nil) }, 2)
end

--[=[
	@within ServerPage
	@method has_changes
	@return boolean
	@server

	returns whether there are changes not committed
]=]
function ServerPage.has_changes(self: ServerPage): boolean
	return #self._changes > 0
end

--[=[
	@within ServerPage
	@method discard
	@server

	drops the changes not committed
]=]
function ServerPage.discard(self: ServerPage)
	self._changes = {}
	self._working = nil
	self._trace = nil
end

--[ COMMITS ]--

const function make_commit(self: ServerPage, before: any, list: { Change }, name: string?, id: string?): Commit
	return setmetatable({
		_page = self,
		_before = before,
		_changes = list,
		_name = name,
		_id = id or make_id(),
		_given_id = id ~= nil,
		_state = "pending",
	}, CommitClass) :: any
end

const function knows_id(self: ServerPage, id: string): boolean
	if table.find(self._ids, id) then
		return true
	end

	for _, commit in self._commits do
		if commit._id == id then
			return true
		end
	end

	return false
end

--[=[
	@within ServerPage
	@method commit
	@param name string?
	@param id string?
	@return (Commit?, Reason?)
	@server

	checks the changes against the schema and groups them in a [Commit], which observers and replication see at once. a commit that breaks the schema drops the changes and returns nil and `"refused"`. an `id` that was committed already returns nil and `"applied"`: pass `receipt.PurchaseId` for anything paid with Robux

	```lua
	local commit, reason = page:decrement("coins", 50):insert("inventory", "sword"):commit("buy sword")
	```
]=]
function ServerPage.commit(self: ServerPage, name: string?, id: string?): (Commit?, string?)
	check_open(self, 2)

	if name ~= nil and type(name) ~= "string" then
		error(`commit takes a name, a string, got a {typeof(name)}`, 2)
	end

	if id ~= nil and type(id) ~= "string" then
		error(`commit takes an id, a string, got a {typeof(id)}`, 2)
	end

	if id and knows_id(self, id) then
		ServerPage.discard(self)
		return nil, "applied"
	end

	const working = if self._working ~= nil then self._working else paths.deep_copy(self._committed)
	const ok, why = self._schema:check(working)

	if not ok then
		ServerPage.discard(self)
		self._host.failed(self, "refused", `the commit {name or ""} breaks the schema: {why}`)

		return nil, "refused"
	end

	const before = self._committed
	const list = self._changes

	self._committed = working
	self._working = nil
	self._changes = {}
	self._trace = nil

	const commit = make_commit(self, before, list, name, id)
	table.insert(self._commits, commit)

	notify(self, before, working, list)
	send(self, before, list)

	return commit, nil
end

--[=[
	@within ServerPage
	@method commits
	@return { Commit }
	@server

	returns the commits not saved yet, oldest first
]=]
function ServerPage.commits(self: ServerPage): { Commit }
	return table.clone(self._commits)
end

--[=[
	@within ServerPage
	@method undo
	@return boolean
	@server

	undoes the last commit not saved, and returns false when there is none
]=]
function ServerPage.undo(self: ServerPage): boolean
	check_open(self, 2)
	const last = self._commits[#self._commits]

	if last == nil then
		return false
	end

	return CommitClass.undo(last)
end

--[ DATASTORE ]--

--[=[
	@within ServerPage
	@method save
	@return Future<boolean>
	@server

	writes the commits to the DataStore, with the mail [Tome:edit] left. the changes not committed stay, and are not saved
]=]
function ServerPage.save(self: ServerPage): Future.Future<boolean>
	check_open(self, 2)
	return self._host.save(self)
end

--[=[
	@within ServerPage
	@method close
	@return Future<boolean>
	@server

	saves the page and lets another server open it
]=]
function ServerPage.close(self: ServerPage): Future.Future<boolean>
	if not self._open then
		return Future.resolve(true)
	end

	return self._host.close(self, "closed")
end

--[=[
	@within ServerPage
	@method close_after_save
	@return ServerPage
	@server

	closes the page at its next save, for a page opened for someone who is not here
]=]
function ServerPage.close_after_save(self: ServerPage): ServerPage
	self._close_after_save = true
	return self
end

--[ FOLLOWING ]--

--[=[
	@within ServerPage
	@method observe
	@param path Path
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@server

	calls `callback` with the committed value at `path` now, then at each commit and undo that changes it
]=]
function ServerPage.observe(self: ServerPage, path: any, callback: (new: any, old: any) -> ()): Connection.Connection
	check_open(self, 2)
	const watcher: Watcher = { kind = "value", path = paths.normalize(path, "observe", 2), callback = callback }

	table.insert(self._watchers, watcher)
	Thread(callback, paths.get(self._committed, watcher.path), nil)

	return Connection.new(function()
		const index = table.find(self._watchers, watcher)
		if index then
			table.remove(self._watchers, index)
		end
	end)
end

--[=[
	@within ServerPage
	@method observe_data
	@param callback (new: Data, old: Data?) -> ()
	@return Connection
	@server

	calls `callback` with the committed data now, then at each commit and undo
]=]
function ServerPage.observe_data(self: ServerPage, callback: (new: any, old: any) -> ()): Connection.Connection
	check_open(self, 2)
	table.insert(self._data_watchers, callback)
	Thread(callback, self._committed, nil)

	return Connection.new(function()
		const index = table.find(self._data_watchers, callback)
		if index then
			table.remove(self._data_watchers, index)
		end
	end)
end

const function observe_array(self: ServerPage, kind: "inserted" | "removed", path: any, callback: (value: any, index: number) -> ()): Connection.Connection
	check_open(self, 3)
	const watcher: Watcher = { kind = kind, path = paths.normalize(path, `observe_{kind}`, 3), callback = callback }
	table.insert(self._watchers, watcher)

	return Connection.new(function()
		const index = table.find(self._watchers, watcher)
		if index then
			table.remove(self._watchers, index)
		end
	end)
end

--[=[
	@within ServerPage
	@method observe_inserted
	@param path Path
	@param callback (value: any, index: number) -> ()
	@return Connection
	@server

	calls `callback` at each committed insert in the array at `path`
]=]
function ServerPage.observe_inserted(self: ServerPage, path: any, callback: (value: any, index: number) -> ()): Connection.Connection
	return observe_array(self, "inserted", path, callback)
end

--[=[
	@within ServerPage
	@method observe_removed
	@param path Path
	@param callback (value: any, index: number) -> ()
	@return Connection
	@server

	calls `callback` at each committed remove from the array at `path`
]=]
function ServerPage.observe_removed(self: ServerPage, path: any, callback: (value: any, index: number) -> ()): Connection.Connection
	return observe_array(self, "removed", path, callback)
end

--[=[
	@within ServerPage
	@method atom
	@param path Path
	@return Atom<any>
	@server

	returns an Atom that follows the committed value at `path`. setting it sets the value and commits
]=]
function ServerPage.atom(self: ServerPage, path: any): any
	check_open(self, 2)

	const keys = paths.normalize(path, "atom", 2)
	const atom = Atom.new(paths.deep_copy(paths.get(self._committed, keys)))
	local syncing = false

	ServerPage.observe(self, keys, function(new)
		if not paths.deep_equals(atom:peek(), new) then
			syncing = true
			atom:set(paths.deep_copy(new))
			syncing = false
		end
	end)

	atom:observe(function(new)
		if syncing or not self._open or paths.deep_equals(new, paths.get(self._committed, keys)) then
			return
		end

		ServerPage.set(self, keys, new)
		ServerPage.commit(self, `atom {paths.to_string(keys)}`)
	end)

	return atom
end

--[ REPLICATION ]--

--[=[
	@within ServerPage
	@method replicate
	@param players Player | { Player }
	@return ServerPage
	@server

	sends the page to `players`, then each commit and undo. the page of a player goes to that player on its own
]=]
function ServerPage.replicate(self: ServerPage, players: Player | { Player }): ServerPage
	check_open(self, 2)
	const list = if type(players) == "table" then players else { players }

	if self._sync then
		self._sync:add_players(list)
	else
		self._sync = make_sync(self, list)
	end

	return self
end

--[=[
	@within ServerPage
	@method add_players
	@param players Player | { Player }
	@return ServerPage
	@server

	sends the page to more players
]=]
function ServerPage.add_players(self: ServerPage, players: Player | { Player }): ServerPage
	check_open(self, 2)

	if not self._sync then
		return ServerPage.replicate(self, players)
	end

	self._sync:add_players(players)
	return self
end

--[=[
	@within ServerPage
	@method remove_players
	@param players Player | { Player }
	@return ServerPage
	@server

	stops sending the page to `players`
]=]
function ServerPage.remove_players(self: ServerPage, players: Player | { Player }): ServerPage
	check_open(self, 2)

	if self._sync then
		self._sync:remove_players(players)
	end

	return self
end

--[=[
	@within ServerPage
	@method unreplicate
	@return ServerPage
	@server

	stops sending the page to anyone
]=]
function ServerPage.unreplicate(self: ServerPage): ServerPage
	if self._sync then
		self._sync:destroy()
		self._sync = nil
	end

	return self
end

--[=[
	@within ServerPage
	@method get_players
	@return { Player }
	@server

	returns the players the page is sent to
]=]
function ServerPage.get_players(self: ServerPage): { Player }
	return if self._sync then self._sync:get_players() else {}
end

--[=[
	@within ServerPage
	@method is_replicated_to
	@param player Player
	@return boolean
	@server

	returns whether the page is sent to `player`
]=]
function ServerPage.is_replicated_to(self: ServerPage, player: Player): boolean
	return self._sync ~= nil and self._sync:is_player_replicated(player)
end

--[ COMMITS ]--

--[=[
	@class Commit
	@server

	changes grouped by [ServerPage:commit]. until it is saved, it can be undone
]=]
--[=[
	@within Commit
	@method undo
	@return boolean
	@error "undo while it has changes not committed" -- commit or discard them first
	@server

	undoes this commit and every one after it, since they were made on top of it. returns false once it is saved, or while a save writes it
]=]
function CommitClass.undo(self: Commit): boolean
	const owner = self._page
	if self._state ~= "pending" or not owner._open then
		return false
	end

	if #owner._changes > 0 then
		error(`undo on the page "{owner._key}" while it has changes not committed, commit or discard them first`, 2)
	end

	const index = table.find(owner._commits, self) :: number
	for at = index, #owner._commits do
		if owner._commits[at]._saving then
			return false
		end
	end

	const before = owner._committed
	const after = self._before

	for at = #owner._commits, index, -1 do
		owner._commits[at]._state = "undone"
		owner._commits[at]._before = nil
		table.remove(owner._commits, at)
	end

	owner._committed = after
	notify(owner, before, after, nil)
	send_all(owner)

	return true
end

--[=[
	@within Commit
	@method get_name
	@return string?
	@server

	returns the name given to [ServerPage:commit]
]=]
function CommitClass.get_name(self: Commit): string?
	return self._name
end

--[=[
	@within Commit
	@method get_id
	@return string
	@server

	returns the id given to [ServerPage:commit], or the one made for it
]=]
function CommitClass.get_id(self: Commit): string
	return self._id
end

--[=[
	@within Commit
	@method get_changes
	@return { Change }
	@server

	returns a copy of the changes of the commit
]=]
function CommitClass.get_changes(self: Commit): { Change }
	return paths.deep_copy(self._changes)
end

--[=[
	@within Commit
	@method get_state
	@return CommitState
	@server

	returns `"pending"` until it is saved, then `"saved"`, or `"undone"`
]=]
function CommitClass.get_state(self: Commit): CommitState
	return self._state
end

page.ServerPage = ServerPage
page.Commit = CommitClass

return page

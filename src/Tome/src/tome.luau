--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)
const Void = require(script.Parent.Parent.Void)
const Connection = require(script.Parent.Parent.Connection)

const changes = require("./changes")
const clock = require("./clock")
const page = require("./page")
const paths = require("./paths")
const record = require("./record")
const store = require("./store")

type ServerPage = page.ServerPage
type Commit = page.Commit
type Future<T...> = Future.Future<T...>

const LOCK_EXPIRY = 600
const STEAL_AFTER = 20
const RETRY_WAIT = 5
const ASK_EVERY = 15
const OPEN_GIVE_UP = 300
const MAIL_MAX = 50
const MAX_PAGES = 20

const JOURNAL_STORE = "TomeJournal"

export type Reason = "refused" | "busy" | "newer" | "datastore" | "budget" | "closed" | "removed" | "applied"

type Observer = {
	key: string?,
	callback: (page: ServerPage) -> any,
	voids: { [ServerPage]: any },
}

type Tome = {
	_name: string,
	_scope: string?,
	_setup: record.Setup,
	_players: boolean,
	_private: { any },
	_shared: { any },
	_autosave: number,
	_kick: (reason: string) -> string,
	_store: store.Store,
	_journal: store.Store,
	_pages: { [string]: ServerPage },
	_opening: { [string]: any },
	_closing: { [string]: any },
	_saving: { [ServerPage]: any },
	_queued: { [ServerPage]: any },
	_last_save: { [ServerPage]: number },
	_observers: { Observer },
	_shutting: boolean,
	failed: Signal.Signal<string, string, string>,
}

type Builder = {
	_name: string,
	_scope: string?,
	_schema: any,
	_players: boolean,
	_version: number,
	_migrations: { [number]: (data: any) -> () },
	_private: { any },
	_shared: { any },
	_autosave: number,
	_ids_kept: number,
	_kick: (reason: string) -> string,
	_mock: boolean?,
	_built: boolean,
}

const TomeClass = {}
TomeClass.__index = TomeClass

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const DraftClass = {}
DraftClass.__index = DraftClass

const built: { [string]: true } = {}
const tome_of: { [ServerPage]: Tome } = setmetatable({}, { __mode = "k" }) :: any

--[ KEYS ]--

const function key_of(self: Tome, key: any, method: string, level: number): (string, Player?)
	if typeof(key) == "Instance" and (key :: Instance):IsA("Player") then
		return tostring((key :: Player).UserId), key :: Player
	elseif type(key) == "number" then
		if key % 1 ~= 0 then
			error(`{method} takes a whole number as a key, got {key}`, level + 1)
		end

		return string.format("%d", key), if self._players then Players:GetPlayerByUserId(key) else nil
	elseif type(key) == "string" then
		if #key == 0 or #key > 50 then
			error(`{method} takes a key of 1 to 50 characters, got "{key}"`, level + 1)
		end

		if self._players then
			const id = tonumber(key)
			if id == nil then
				error(`{method} takes a Player or a UserId in a tome of players, got "{key}"`, level + 1)
			end

			return key, Players:GetPlayerByUserId(id)
		end

		return key, nil
	end

	error(`{method} takes a Player, a UserId or a string key, got a {typeof(key)}`, level + 1)
end

const function user_ids_of(self: Tome, key: string): { number }
	return if self._players then { tonumber(key) :: number } else {}
end

const function wait_for(future: any)
	future:catch(function()
		return nil
	end):await()
end

const function report(self: Tome, key: string, reason: string, message: string)
	self.failed:fire(key, reason, message)
end

const function decide(self: Tome, tx: string): (boolean, boolean)
	const ok, value = self._journal:get(tx)
	if not ok then
		return false, false
	end

	return true, type(value) == "table" and value.committed == true
end

--[ SAVING AND CLOSING ]--

local run_save: (self: Tome, target: ServerPage, release: boolean) -> (boolean, string?)
local close: (self: Tome, target: ServerPage, reason: string) -> Future<boolean>

const function kick(self: Tome, target: ServerPage, reason: string)
	const player = target._player
	if player and player.Parent ~= nil then
		player:Kick(self._kick(reason))
	end
end

const function forget(self: Tome, target: ServerPage, reason: string)
	if self._pages[target._key] == target then
		self._pages[target._key] = nil
	end

	self._last_save[target] = nil
	for _, observer in self._observers do
		const void = observer.voids[target]
		if void then
			observer.voids[target] = nil
			void:destroy()
		end
	end

	page.shut(target, reason)
end

function run_save(self: Tome, target: ServerPage, release: boolean): (boolean, string?)
	const waited = os.clock()
	while target._held > 0 and os.clock() - waited < 30 do
		task.wait(0.1)
	end

	if not target._open then
		return false, "closed"
	end

	if target._trace and #target._changes > 0 then
		warn(`Tome: the page "{target._key}" saved with changes not committed, they are not saved\n{target._trace}`)
	end

	const data, list = page.snapshot(target)
	for _, commit in list do
		commit._saving = true
	end

	const given = page.given_ids(list)
	const setup = self._setup
	const session = target._session

	local outcome = "ok"
	local kept: { record.Mail } = {}
	local dropped: { { mail: record.Mail, reason: string } } = {}
	local ids: { string } = {}

	const ok, _, reason, message = self._store:update(target._key, function(stored: any): any
		outcome = "ok"

		if stored == nil then
			outcome = "removed"
			return nil
		end

		const now = clock.now()
		const current = record.read(setup, stored, now, user_ids_of(self, target._key))

		if current.lock == nil or current.lock.session ~= session then
			outcome = "lost"
			return nil
		end

		current.prepared = nil
		current.data = paths.deep_copy(data)
		current.meta.version = setup.version

		record.add_ids(current, given, setup.ids_kept)
		kept, dropped = record.open_mail(setup, current)

		current.lock = if release then nil else { job = game.JobId, session = session, at = now }
		ids = table.clone(current.ids)

		return current
	end, user_ids_of(self, target._key))

	for _, commit in list do
		commit._saving = nil
	end

	if not ok then
		report(self, target._key, reason :: string, message :: string)
		return false, reason
	elseif outcome == "removed" then
		report(self, target._key, "removed", "the page was removed from the DataStore")
		forget(self, target, "removed")

		return false, "removed"
	elseif outcome == "lost" then
		report(self, target._key, "busy", "another server took the page, this one let it go")
		kick(self, target, "busy")
		forget(self, target, "closed")

		return false, "busy"
	end

	self._last_save[target] = clock.now()
	page.after_save(target, list, kept, ids)

	for _, letter in dropped do
		report(self, target._key, "refused", `a letter from edit ({letter.mail.id}) was dropped: {letter.reason}`)
	end

	if target._close_after_save and not release then
		close(self, target, "closed")
	end

	return true, nil
end

const function save(self: Tome, target: ServerPage): Future<boolean>
	const closing = self._closing[target._key]
	if closing then
		return closing
	end

	const queued = self._queued[target]
	if queued then
		return queued
	end

	const current = self._saving[target]
	local started = false
	local future: any = nil

	future = Future.new(function(pass)
		if current then
			wait_for(current)
		end

		started = true

		if future then
			if self._queued[target] == future then
				self._queued[target] = nil
			end

			self._saving[target] = future
		end

		pass((run_save(self, target, false)))
	end)

	const made: any = future
	if made:get_status() == "pending" then
		if started then
			self._saving[target] = made
		else
			self._queued[target] = made
		end

		made:finally(function()
			if self._saving[target] == made then
				self._saving[target] = nil
			end

			if self._queued[target] == made then
				self._queued[target] = nil
			end
		end)
	end

	return made
end

function close(self: Tome, target: ServerPage, reason: string): Future<boolean>
	const key = target._key
	if self._closing[key] then
		return self._closing[key]
	end

	const current = self._queued[target] or self._saving[target]
	const future = Future.new(function(pass)
		if current then
			wait_for(current)
		end

		local saved = false

		if target._open then
			saved = run_save(self, target, true)
			forget(self, target, reason)
		end

		pass(saved)
	end)

	self._closing[key] = future
	future:finally(function()
		if self._closing[key] == future then
			self._closing[key] = nil
		end
	end)

	return future :: any
end

const function host_of(self: Tome): page.Host
	return {
		save = function(target: ServerPage)
			return save(self, target)
		end,
		close = function(target: ServerPage, reason: string)
			return close(self, target, reason)
		end,
		failed = function(target: ServerPage, reason: string, message: string)
			report(self, target._key, reason, message)
		end,
	}
end

--[ OPENING ]--

const function try_open(self: Tome, key: string, session: string, steal_at: number?, decided: { tx: string, committed: boolean }?): (string, any, string?)
	const setup = self._setup
	const user_ids = user_ids_of(self, key)

	local outcome: string, info: any = "ok", nil
	local opened: record.Record? = nil
	local dropped: { { mail: record.Mail, reason: string } } = {}

	const ok, _, reason, message = self._store:update(key, function(stored: any): any
		outcome, info, dropped = "ok", nil, {}
		const now = clock.now()
		const current = record.read(setup, stored, now, user_ids)

		if current.prepared then
			if decided and decided.tx == current.prepared.tx then
				record.settle(current, decided.tx, decided.committed)
			else
				outcome, info = "prepared", current.prepared.tx
				return nil
			end
		end

		if record.lock_state(current, session, now, LOCK_EXPIRY) == "held" then
			const lock = current.lock :: record.Lock
			if steal_at == nil or lock.at ~= steal_at then
				outcome, info = "busy", lock.at
				return nil
			end
		end

		const upgraded, fits, newer = pcall(record.upgrade, setup, current)
		if not upgraded then
			outcome, info = "datastore", `a migration errored: {fits}`
			return nil
		elseif not fits then
			outcome = newer :: string
			return nil
		end

		dropped = select(2, record.open_mail(setup, current))
		current.meta.opens += 1

		if #user_ids > 0 then
			current.meta.user_ids = user_ids
		end

		current.lock = { job = game.JobId, session = session, at = now }
		opened = current

		return current
	end, user_ids)

	if not ok then
		return reason :: string, nil, message
	end

	for _, letter in dropped do
		report(self, key, "refused", `a letter from edit ({letter.mail.id}) was dropped: {letter.reason}`)
	end

	if outcome ~= "ok" then
		return outcome, info, if outcome == "datastore" then info else nil
	end

	return "ok", opened, nil
end

const function register(self: Tome, target: ServerPage)
	self._pages[target._key] = target
	self._last_save[target] = clock.now()
	tome_of[target] = self

	for _, observer in self._observers do
		if observer.key == nil or observer.key == target._key then
			task.spawn(function()
				const item = observer.callback(target)
				if item ~= nil and target._open then
					const void = Void.new()
					void:add(item)
					observer.voids[target] = void
				elseif item ~= nil then
					const void = Void.new()
					void:add(item)
					void:destroy()
				end
			end)
		end
	end
end

const function run_open(self: Tome, key: string, player: Player?, pass: (ServerPage) -> (), fail: (any) -> ())
	const closing = self._closing[key]
	if closing then
		wait_for(closing)
	end

	const session = page.make_id()
	const started = clock.now()

	local watched_at: number? = nil
	local watched_since = 0
	local asked_at = -math.huge
	local decided: { tx: string, committed: boolean }? = nil

	while true do
		if self._shutting then
			fail("closed")
			return
		end

		const steal_at = if watched_at and clock.now() - watched_since >= STEAL_AFTER then watched_at else nil
		const outcome, value, message = try_open(self, key, session, steal_at, decided)

		if outcome == "ok" then
			const opened = value :: record.Record
			const target = page.new({
				key = key,
				player = player,
				host = host_of(self),
				setup = self._setup,
				replication = {
					name = `Tome/{self._name}`,
					private = self._private,
					shared = self._shared,
				},
				data = opened.data,
				ids = opened.ids,
				meta = opened.meta,
				session = session,
			})

			register(self, target)
			pass(target)

			return
		elseif outcome == "prepared" then
			const read, committed = decide(self, value)
			if not read then
				report(self, key, "datastore", "the journal of a transaction could not be read")
				fail("datastore")

				return
			end

			decided = { tx = value, committed = committed }
		elseif outcome == "busy" then
			if watched_at ~= value then
				watched_at = value
				watched_since = clock.now()
			end

			if clock.now() - asked_at >= ASK_EVERY then
				asked_at = clock.now()
				self._store:publish({ k = "release", key = key })
			end

			if clock.now() - started >= OPEN_GIVE_UP then
				report(self, key, "busy", `another server held the page for {OPEN_GIVE_UP} seconds`)
				fail("busy")

				return
			end

			task.wait(RETRY_WAIT)
		else
			report(self, key, outcome, message or `the page could not open: {outcome}`)
			fail(outcome)

			return
		end
	end
end

--[ TOME ]--

--[=[
	@within Tome
	@prop failed Signal<string, Reason, string>
	@server

	fires with the key, the [Reason] and a message at every failure of every page of the tome, for logs and analytics
]=]
--[=[
	@within Tome
	@method get_name
	@return string

	returns the name of the tome, which is the name of its DataStore
]=]
function TomeClass.get_name(self: Tome): string
	return self._name
end

--[=[
	@within Tome
	@method get_scope
	@return string?

	returns the scope given to [Tome.new]
]=]
function TomeClass.get_scope(self: Tome): string?
	return self._scope
end

--[=[
	@within Tome
	@method get_schema
	@return Schema

	returns the schema of the pages
]=]
function TomeClass.get_schema(self: Tome): any
	return self._setup.schema
end

--[=[
	@within Tome
	@method open
	@param key Key
	@return Future<ServerPage>
	@server

	returns the page `key` once this server holds it, or the one already open or opening. a page held by another server is asked for, and taken once that server lets it go or stops answering. the future rejects with a [Reason]: `"busy"` after 5 minutes held by a server that keeps it, `"newer"`, `"datastore"` or `"budget"`

	```lua
	local clan = Clans:open("clan_42"):timeout(10):await()
	```
]=]
function TomeClass.open(self: Tome, key: any): Future<ServerPage>
	const name, player = key_of(self, key, "open", 2)
	const existing = self._pages[name]

	if existing and existing._open and not self._closing[name] then
		return Future.resolve(existing) :: any
	end

	const opening = self._opening[name]
	if opening then
		return opening
	end

	if self._shutting then
		return Future.reject("closed") :: any
	end

	const future = Future.new(function(pass, fail)
		run_open(self, name, player, pass, fail)
	end)

	if future:get_status() == "pending" then
		self._opening[name] = future
		future:finally(function()
			if self._opening[name] == future then
				self._opening[name] = nil
			end
		end)
	end

	return future :: any
end

--[=[
	@within Tome
	@method observe
	@param key Key?
	@param callback (page: ServerPage) -> Item?
	@return Connection
	@server

	calls `callback` with the page `key` when it opens, right away if it is open, or with every page without a key. what `callback` returns is cleaned with Void when the page closes

	```lua
	PlayerData:observe(player, function(page)
		return page:observe("coins", function(coins)
			leaderstats.Coins.Value = coins
		end)
	end)
	```
]=]
function TomeClass.observe(self: Tome, key: any, callback: any): Connection.Connection
	local name: string? = nil

	if type(key) == "function" then
		callback = key
	else
		name = key_of(self, key, "observe", 2)
	end

	if type(callback) ~= "function" then
		error(`observe takes a function, got a {typeof(callback)}`, 2)
	end

	const observer: Observer = { key = name, callback = callback, voids = {} }
	table.insert(self._observers, observer)

	for key_name, target in self._pages do
		if target._open and (name == nil or name == key_name) then
			task.spawn(function()
				const item = callback(target)
				if item ~= nil then
					const void = Void.new()
					void:add(item)
					observer.voids[target] = void
				end
			end)
		end
	end

	return Connection.new(function()
		const index = table.find(self._observers, observer)
		if index then
			table.remove(self._observers, index)
		end

		for _, void in observer.voids do
			void:destroy()
		end

		table.clear(observer.voids)
	end)
end

const function read_record(self: Tome, key: string): (boolean, record.Record?, string?, string?)
	const ok, stored, reason, message = self._store:get(key)
	if not ok then
		return false, nil, reason, message
	end

	if stored == nil then
		return true, nil, nil, nil
	end

	const current = record.read(self._setup, stored, clock.now(), user_ids_of(self, key))
	if current.prepared then
		const read, committed = decide(self, current.prepared.tx)
		if not read then
			return false, nil, "datastore", "the journal of a transaction could not be read"
		end

		record.settle(current, current.prepared.tx, committed)
	end

	const upgraded, fits, why = pcall(record.upgrade, self._setup, current)
	if not upgraded then
		return false, nil, "datastore", `a migration errored: {fits}`
	elseif not fits then
		return false, nil, why, "the page was saved by a newer version of the game"
	end

	record.open_mail(self._setup, current)
	return true, current, nil, nil
end

--[=[
	@within Tome
	@method view
	@param key Key
	@return Future<Data?>
	@server

	returns the data of the page `key` from one read, open somewhere or not, or nil when nothing was saved
]=]
function TomeClass.view(self: Tome, key: any): Future<any>
	const name = key_of(self, key, "view", 2)
	return Future.new(function(pass, fail)
		const ok, current, reason, message = read_record(self, name)
		if not ok then
			report(self, name, reason :: string, message :: string)
			fail(reason)

			return
		end

		pass(if current then current.data else nil)
	end) :: any
end

--[=[
	@within Tome
	@method did_save
	@param key Key
	@param id string
	@return Future<boolean>
	@server

	returns whether a commit with `id` was saved in the page `key`
]=]
function TomeClass.did_save(self: Tome, key: any, id: string): Future<boolean>
	const name = key_of(self, key, "did_save", 2)

	if type(id) ~= "string" then
		error(`did_save takes an id, a string, got a {typeof(id)}`, 2)
	end

	return Future.new(function(pass, fail)
		const ok, stored, reason, message = self._store:get(name)
		if not ok then
			report(self, name, reason :: string, message :: string)
			fail(reason)

			return
		end

		if stored == nil then
			pass(false)
			return
		end

		const current = record.read(self._setup, stored, clock.now(), user_ids_of(self, name))
		pass(record.has_id(current, id))
	end) :: any
end

const function record_changes(self: Tome, key: string, data: any, callback: (ServerPage) -> ()): ({ changes.Change }, any)
	const scratch = page.new({
		key = key,
		player = nil,
		host = {
			save = function()
				error("save does not work inside edit, edit saves on its own", 3)
			end,
			close = function()
				error("close does not work inside edit", 3)
			end,
			failed = function() end,
		},
		setup = self._setup,
		replication = { name = "", private = {}, shared = {} },
		data = data,
		ids = {},
		meta = { created = 0, opens = 0, version = self._setup.version, user_ids = {} },
		session = "",
	})

	callback(scratch)
	const working = scratch._working

	return page.take_changes(scratch), working
end

--[=[
	@within Tome
	@method edit
	@param key Key
	@param callback (page: ServerPage) -> ()
	@param id string?
	@return Future<boolean, Reason?>
	@server

	changes the page `key` without opening it. on a page this server holds, `callback` runs on it, then it commits and saves. on a page another server holds, the changes are left in its mail, and that server commits them at its next save. on a page nobody holds, they are written right away. an `id` applies them once

	```lua
	PlayerData:edit(friend_id, function(page)
		page:increment("coins", 100)
	end, gift_id)
	```
]=]
function TomeClass.edit(self: Tome, key: any, callback: (ServerPage) -> (), id: string?): Future<boolean, string?>
	const name = key_of(self, key, "edit", 2)

	if type(callback) ~= "function" then
		error(`edit takes a function, got a {typeof(callback)}`, 2)
	end

	if id ~= nil and type(id) ~= "string" then
		error(`edit takes an id, a string, got a {typeof(id)}`, 2)
	end

	return Future.new(function(pass: any)
		const held = self._pages[name]
		if held and held._open then
			if page.ServerPage.has_changes(held) then
				error(`edit on the page "{name}" while it has changes not committed on this server`, 0)
			end

			callback(held)
			const commit, why = page.ServerPage.commit(held, "edit", id)

			if commit == nil and why ~= "applied" then
				pass(false, why)
				return
			end

			const saved = page.ServerPage.save(held):await()
			pass(saved, if saved then nil else "datastore")

			return
		end

		const ok, current, reason, message = read_record(self, name)
		if not ok then
			report(self, name, reason :: string, message :: string)
			pass(false, reason)

			return
		end

		const base = if current then current.data else self._setup.schema:reconcile(nil)
		const list, working = record_changes(self, name, base, callback)

		if working ~= nil then
			const fits, why = self._setup.schema:check(working)
			if not fits then
				report(self, name, "refused", `the edit breaks the schema: {why}`)
				pass(false, "refused")

				return
			end
		end

		const letter_id = id or page.make_id()
		const setup = self._setup
		const user_ids = user_ids_of(self, name)
		local outcome = "written"

		const written, _, failure, failure_message = self._store:update(name, function(stored: any): any
			outcome = "written"
			const now = clock.now()
			const latest = record.read(setup, stored, now, user_ids)

			if record.has_id(latest, letter_id) then
				outcome = "applied"
				return nil
			end

			if record.lock_state(latest, "", now, LOCK_EXPIRY) == "held" then
				if #latest.mail >= MAIL_MAX then
					outcome = "busy"
					return nil
				end

				table.insert(latest.mail, { id = letter_id, changes = list })
				outcome = "mailed"

				return latest
			end

			if latest.prepared then
				outcome = "prepared"
				return nil
			end

			const fits = pcall(record.upgrade, setup, latest)
			if not fits or latest.meta.version ~= setup.version then
				outcome = "newer"
				return nil
			end

			record.open_mail(setup, latest)
			const data = changes.apply_all(latest.data, list)

			if data == nil or not setup.schema:check(data) then
				outcome = "refused"
				return nil
			end

			latest.data = data
			record.add_ids(latest, { letter_id }, setup.ids_kept)

			return latest
		end, user_ids)

		if not written then
			report(self, name, failure :: string, failure_message :: string)
			pass(false, failure)
		elseif outcome == "written" or outcome == "applied" then
			pass(true, nil)
		elseif outcome == "mailed" then
			self._store:publish({ k = "mail", key = name })
			pass(true, nil)
		elseif outcome == "prepared" then
			pass(false, "busy")
		else
			report(self, name, outcome, `the edit could not be written: {outcome}`)
			pass(false, outcome)
		end
	end) :: any
end

--[=[
	@within Tome
	@method remove
	@param key Key
	@return Future<()>
	@server

	wipes the page `key`, and closes it with `"removed"` wherever it is open
]=]
function TomeClass.remove(self: Tome, key: any): Future<()>
	const name = key_of(self, key, "remove", 2)
	return Future.new(function(pass, fail)
		const held = self._pages[name]
		if held then
			forget(self, held, "removed")
		end

		const ok, reason, message = self._store:remove(name)
		if not ok then
			report(self, name, reason :: string, message :: string)
			fail(reason)

			return
		end

		self._store:publish({ k = "removed", key = name })
		pass()
	end) :: any
end

--[ MESSAGES ]--

const function on_message(self: Tome, message: { [string]: any })
	const key = message.key
	if type(key) ~= "string" then
		return
	end

	const held = self._pages[key]
	if not held or not held._open then
		return
	end

	if message.k == "release" then
		const in_use = held._held > 0 or not self._players or (held._player ~= nil and held._player.Parent ~= nil)
		if in_use then
			save(self, held)
		else
			close(self, held, "closed")
		end
	elseif message.k == "removed" then
		forget(self, held, "removed")
	elseif message.k == "mail" then
		save(self, held)
	end
end

--[ PLAYERS AND SHUTDOWN ]--

const function start(self: Tome)
	self._store:subscribe(function(message)
		on_message(self, message)
	end)

	RunService.Heartbeat:Connect(function()
		const now = clock.now()
		for target, last in self._last_save do
			if target._open and now - last >= self._autosave and not self._saving[target] then
				self._last_save[target] = now
				save(self, target)
			end
		end
	end)

	game:BindToClose(function()
		self._shutting = true
		const closes = {}

		for _, target in self._pages do
			table.insert(closes, close(self, target, "closed"))
		end

		for _, future in closes do
			wait_for(future)
		end
	end)

	if not self._players then
		return
	end

	const function join(player: Player)
		TomeClass.open(self, player)
			:after(function(target: ServerPage)
				if player.Parent == nil then
					close(self, target, "left")
				end
			end)
			:catch(function(reason)
				if player.Parent ~= nil then
					player:Kick(self._kick(tostring(reason)))
				end

				return nil :: any
			end)
	end

	Players.PlayerAdded:Connect(join)
	for _, player in Players:GetPlayers() do
		task.spawn(join, player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		const key = tostring(player.UserId)
		const held = self._pages[key]

		if held and held._open then
			close(self, held, "left")
		end
	end)
end

--[ TRANSACTIONS ]--

const function check_pages(pages: { ServerPage }, method: string, level: number): { [Tome]: true }
	if type(pages) ~= "table" or #pages == 0 then
		error(`{method} takes a list of pages`, level + 1)
	end

	if #pages > MAX_PAGES then
		error(`{method} takes at most {MAX_PAGES} pages, got {#pages}`, level + 1)
	end

	const seen = {}
	const tomes = {}

	for _, target in pages do
		const owner = tome_of[target]
		if owner == nil then
			error(`{method} takes pages of a tome`, level + 1)
		end

		if not target._open then
			error(`{method} got the page "{target._key}", which is closed`, level + 1)
		end

		if seen[target] then
			error(`{method} got the page "{target._key}" twice`, level + 1)
		end

		seen[target] = true
		tomes[owner] = true
	end

	return tomes
end

const function save_all(pages: { ServerPage }): (boolean, string?)
	const tx = page.make_id()
	const prepared: { { target: ServerPage, owner: Tome, list: { Commit }, ids: { string } } } = {}
	local journal: store.Store? = nil

	for _, target in pages do
		target._held += 1
	end

	const function finish()
		for _, target in pages do
			target._held -= 1
		end
	end

	local failure: string? = nil
	for _, target in pages do
		const owner = tome_of[target]
		journal = journal or owner._journal
		const data, list = page.snapshot(target)

		for _, commit in list do
			commit._saving = true
		end

		const given = page.given_ids(list)
		local outcome = "ok"
		local ids: { string } = {}

		const ok, _, reason, message = owner._store:update(target._key, function(stored: any): any
			outcome = "ok"

			if stored == nil then
				outcome = "removed"
				return nil
			end

			const now = clock.now()
			const current = record.read(owner._setup, stored, now, user_ids_of(owner, target._key))

			if current.lock == nil or current.lock.session ~= target._session then
				outcome = "busy"
				return nil
			end

			const merged = record.copy(current)
			record.add_ids(merged, given, owner._setup.ids_kept)
			ids = merged.ids

			current.prepared = { tx = tx, data = paths.deep_copy(data), ids = merged.ids }
			current.lock = { job = game.JobId, session = target._session, at = now }

			return current
		end, user_ids_of(owner, target._key))

		table.insert(prepared, { target = target, owner = owner, list = list, ids = ids })

		if not ok then
			report(owner, target._key, reason :: string, message :: string)
			failure = reason
			break
		elseif outcome ~= "ok" then
			report(owner, target._key, outcome, `the page could not be saved in a transaction: {outcome}`)
			failure = outcome
			break
		end
	end

	if failure == nil then
		const keys = {}
		for _, entry in prepared do
			table.insert(keys, `{entry.owner._name}/{entry.target._key}`)
		end

		const ok, _, reason = (journal :: store.Store):update(tx, function()
			return { committed = true, at = clock.now(), keys = keys }
		end)

		if not ok then
			failure = reason
		end
	end

	if failure then
		for _, entry in prepared do
			for _, commit in entry.list do
				commit._saving = nil
			end

			entry.owner._store:update(entry.target._key, function(stored: any): any
				if type(stored) == "table" and stored.prepared and stored.prepared.tx == tx then
					stored.prepared = nil
					return stored
				end

				return nil
			end)
		end

		finish()
		return false, failure
	end

	local all_settled = true
	for _, entry in prepared do
		const ok = entry.owner._store:update(entry.target._key, function(stored: any): any
			if type(stored) ~= "table" then
				return nil
			end

			record.settle(stored, tx, true)
			return stored
		end, user_ids_of(entry.owner, entry.target._key))

		all_settled = all_settled and ok
		for _, commit in entry.list do
			commit._saving = nil
		end

		entry.owner._last_save[entry.target] = clock.now()
		page.after_save(entry.target, entry.list, {}, entry.ids)
	end

	if all_settled then
		(journal :: store.Store):remove(tx)
	end

	finish()
	return true, nil
end

const tome = {}

function tome.save(pages: { ServerPage }): Future<boolean>
	check_pages(pages, "Tome.save", 2)
	return Future.new(function(pass)
		pass((save_all(pages)))
	end) :: any
end

function tome.transaction(pages: { ServerPage }, callback: () -> ...any, id: string?): Future<boolean, string?>
	check_pages(pages, "Tome.transaction", 2)

	if type(callback) ~= "function" then
		error(`Tome.transaction takes a function, got a {typeof(callback)}`, 2)
	end

	if id ~= nil and type(id) ~= "string" then
		error(`Tome.transaction takes an id, a string, got a {typeof(id)}`, 2)
	end

	for _, target in pages do
		if page.ServerPage.has_changes(target) then
			error(`Tome.transaction got the page "{target._key}" with changes not committed, commit or discard them first`, 2)
		end
	end

	return Future.new(function(pass)
		for _, target in pages do
			target._held += 1
		end

		const function finish(...: any)
			for _, target in pages do
				target._held -= 1
			end

			pass(...)
		end

		const ran, result, why = pcall(callback)
		if not ran or result == false then
			for _, target in pages do
				page.ServerPage.discard(target)
			end

			finish(false, if ran then (why or "the transaction returned false") else tostring(result))
			return
		end

		const made: { Commit } = {}
		for _, target in pages do
			if not page.ServerPage.has_changes(target) then
				continue
			end

			const commit, reason = page.ServerPage.commit(target, id or "transaction", id)
			if commit then
				table.insert(made, commit)
			elseif reason ~= "applied" then
				for index = #made, 1, -1 do
					page.Commit.undo(made[index])
				end

				for _, other in pages do
					page.ServerPage.discard(other)
				end

				finish(false, reason)
				return
			end
		end

		if #made == 0 then
			finish(true, nil)
			return
		end

		const saved, reason = save_all(pages)
		if not saved then
			for index = #made, 1, -1 do
				page.Commit.undo(made[index])
			end

			finish(false, reason)
			return
		end

		finish(true, nil)
	end) :: any
end

--[ BUILDER ]--

const function studio_without_access(): boolean
	if not RunService:IsStudio() then
		return false
	end

	const ok, err = pcall(function()
		return game:GetService("DataStoreService"):GetDataStore("__tome"):GetAsync("probe")
	end)

	if ok then
		return false
	end

	const message = string.lower(tostring(err))
	return string.find(message, "403", 1, true) ~= nil
		or string.find(message, "api", 1, true) ~= nil
		or string.find(message, "publish", 1, true) ~= nil
end

function tome.new(name: string, scope: string?): any
	if type(name) ~= "string" or #name == 0 or #name > 50 then
		error(`Tome.new takes a name of 1 to 50 characters, got {if type(name) == "string" then `"{name}"` else `a {typeof(name)}`}`, 3)
	end

	if scope ~= nil and (type(scope) ~= "string" or #scope == 0 or #scope > 50) then
		error("Tome.new takes a scope of 1 to 50 characters", 3)
	end

	return setmetatable({
		_name = name,
		_scope = scope,
		_schema = nil,
		_players = false,
		_version = 1,
		_migrations = {},
		_private = {},
		_shared = {},
		_autosave = 60,
		_ids_kept = 100,
		_kick = function(reason: string): string
			return `your data could not load ({reason}), rejoin in a moment`
		end,
		_mock = nil,
		_built = false,
	}, DraftClass)
end

--[=[
	@within ServerPage
	@interface Draft
	@server

	what [Tome.new] returns: a tome with no schema yet. the schema comes first, since it gives the type of the data
]=]
--[=[
	@within ServerPage
	@category Draft
	@method set_schema
	@param schema Schema
	@return Builder
	@error "set_schema takes a schema made with Schema" -- the schema is not one
	@server

	sets the schema of the pages: its defaults fill a new page, a load repairs what is missing or wrong, and a commit that breaks it is refused
]=]
function DraftClass.set_schema(self: Builder, schema: any): Builder
	if type(schema) ~= "table" or type(schema.check) ~= "function" or type(schema.reconcile) ~= "function" then
		error("set_schema takes a schema made with Schema", 2)
	end

	self._schema = schema
	return setmetatable(self :: any, BuilderClass) :: any
end

--[=[
	@within ServerPage
	@interface Builder
	@server

	what [Draft:set_schema] returns. the setters are on the builder only, so nothing changes once pages open
]=]
--[=[
	@within ServerPage
	@category Builder
	@method set_players
	@param players boolean
	@return Builder
	@server

	makes a page per player: opened when they join, closed when they leave, and the player is kicked when it cannot open
]=]
function BuilderClass.set_players(self: Builder, players: boolean): Builder
	if type(players) ~= "boolean" then
		error(`set_players takes a boolean, got a {typeof(players)}`, 2)
	end

	self._players = players
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method set_version
	@param version number
	@return Builder
	@server

	sets the version saved with the data, 1 by default
]=]
function BuilderClass.set_version(self: Builder, version: number): Builder
	if type(version) ~= "number" or version < 1 or version % 1 ~= 0 then
		error(`set_version takes a whole number of at least 1, got {tostring(version)}`, 2)
	end

	self._version = version
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method add_migration
	@param version number
	@param migrate (data: any) -> ()
	@return Builder
	@server

	adds a function that takes data saved at `version - 1` to `version`, by changing it in place
]=]
function BuilderClass.add_migration(self: Builder, version: number, migrate: (data: any) -> ()): Builder
	if type(version) ~= "number" or version < 2 or version % 1 ~= 0 then
		error(`add_migration takes the version it brings data to, a whole number of at least 2, got {tostring(version)}`, 2)
	end

	if type(migrate) ~= "function" then
		error(`add_migration takes a function, got a {typeof(migrate)}`, 2)
	end

	if self._migrations[version] then
		error(`add_migration got version {version} twice`, 2)
	end

	self._migrations[version] = migrate
	return self
end

const function set_keys(self: Builder, field: "_private" | "_shared", keys: { any }, method: string): Builder
	if type(keys) ~= "table" then
		error(`{method} takes a list of paths, got a {typeof(keys)}`, 3)
	end

	const list = {}
	for _, key in keys do
		table.insert(list, paths.normalize(key, method, 3))
	end

	(self :: any)[field] = list
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method set_private_keys
	@param keys { Path }
	@return Builder
	@server

	sets the keys that never leave the server
]=]
function BuilderClass.set_private_keys(self: Builder, keys: { any }): Builder
	return set_keys(self, "_private", keys, "set_private_keys")
end

--[=[
	@within ServerPage
	@category Builder
	@method set_shared_keys
	@param keys { Path }
	@return Builder
	@server

	sets the keys every player sees, not only the owner of the page
]=]
function BuilderClass.set_shared_keys(self: Builder, keys: { any }): Builder
	return set_keys(self, "_shared", keys, "set_shared_keys")
end

--[=[
	@within ServerPage
	@category Builder
	@method set_autosave
	@param seconds number
	@return Builder
	@server

	sets the seconds between two saves of a page, 60 by default and 10 at least
]=]
function BuilderClass.set_autosave(self: Builder, seconds: number): Builder
	if type(seconds) ~= "number" or seconds < 10 then
		error(`set_autosave takes at least 10 seconds, got {tostring(seconds)}`, 2)
	end

	self._autosave = seconds
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method set_ids_kept
	@param count number
	@return Builder
	@server

	sets how many commit ids a page keeps to apply each one once, 100 by default
]=]
function BuilderClass.set_ids_kept(self: Builder, count: number): Builder
	if type(count) ~= "number" or count < 0 or count % 1 ~= 0 then
		error(`set_ids_kept takes a whole number, got {tostring(count)}`, 2)
	end

	self._ids_kept = count
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method set_kick_message
	@param message (reason: Reason) -> string
	@return Builder
	@server

	sets what a player sees when their page cannot open
]=]
function BuilderClass.set_kick_message(self: Builder, message: (reason: string) -> string): Builder
	if type(message) ~= "function" then
		error(`set_kick_message takes a function, got a {typeof(message)}`, 2)
	end

	self._kick = message
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method set_mock
	@param mock boolean
	@return Builder
	@server

	keeps every page in memory instead of the DataStore. the default in Studio without API access
]=]
function BuilderClass.set_mock(self: Builder, mock: boolean): Builder
	if type(mock) ~= "boolean" then
		error(`set_mock takes a boolean, got a {typeof(mock)}`, 2)
	end

	self._mock = mock
	return self
end

--[=[
	@within ServerPage
	@category Builder
	@method build
	@return Tome
	@server
	@error "the builder already built its tome" -- build was called twice
	@error "the tome is built twice" -- another builder built a tome with the same name and scope
	@error "the migrations have a gap" -- a version between the first migration and the version has none
	@error "is a private or shared key, and it is not in the schema" -- a key is not a field of the schema

	checks the settings and returns the tome. a tome of players opens the page of each player as they join
]=]
function BuilderClass.build(self: Builder): Tome
	if self._built then
		error(`the builder of "{self._name}" already built its tome, a builder builds once`, 2)
	end

	if not RunService:IsServer() then
		error("Tome.new is for the server, clients use Tome.client", 2)
	end

	const id = `{self._name}/{self._scope or "global"}`
	if built[id] then
		error(`the tome "{id}" is built twice`, 2)
	end

	local lowest = math.huge
	for version in self._migrations do
		if version > self._version then
			error(`add_migration got version {version}, past the version of the tome ({self._version})`, 2)
		end

		lowest = math.min(lowest, version)
	end

	if lowest ~= math.huge then
		for version = lowest, self._version do
			if not self._migrations[version] then
				error(`the migrations have a gap: nothing brings data to version {version}`, 2)
			end
		end
	end

	for _, list in { self._private, self._shared } do
		for _, key in list do
			const _, known = changes.schema_at(self._schema, key)
			if not known then
				error(`"{paths.to_string(key)}" is a private or shared key, and it is not in the schema`, 2)
			end
		end
	end

	const ok, why = pcall(function()
		return self._schema:reconcile(nil)
	end)

	if not ok then
		error(`the schema needs a default for every field, to fill a new page: {why}`, 2)
	end

	const fits, broken = self._schema:check(why)
	if not fits then
		error(`the defaults of the schema break it, so a new page could never commit: {broken}`, 2)
	end

	local is_mock = self._mock
	if is_mock == nil then
		is_mock = studio_without_access()

		if is_mock then
			warn(`Tome: Studio has no DataStore access, "{self._name}" keeps its pages in memory`)
		end
	end

	self._built = true
	built[id] = true

	const result: Tome = setmetatable({
		_name = self._name,
		_scope = self._scope,
		_setup = {
			schema = self._schema,
			version = self._version,
			migrations = self._migrations,
			ids_kept = self._ids_kept,
		},
		_players = self._players,
		_private = self._private,
		_shared = self._shared,
		_autosave = self._autosave,
		_kick = self._kick,
		_store = store.new(self._name, self._scope, is_mock :: boolean),
		_journal = store.new(JOURNAL_STORE, nil, is_mock :: boolean),
		_pages = {},
		_opening = {},
		_closing = {},
		_saving = {},
		_queued = {},
		_last_save = {},
		_observers = {},
		_shutting = false,
		failed = Signal.new(),
	}, TomeClass) :: any

	start(result)
	return result
end

tome.is = function(value: any): boolean
	return type(value) == "table" and getmetatable(value) == TomeClass
end

tome._built = built

return tome

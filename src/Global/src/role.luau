--!strict
const HttpService = game:GetService("HttpService")

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)
const Thread = require(script.Parent.Parent.Thread)
const Void = require(script.Parent.Parent.Void)

const clock = require("./clock")

type Connection = Connection.Connection
type Future<T...> = Future.Future<T...>
type Signal<T...> = Signal.Signal<T...>
type Void = Void.Void

const EXPIRATION = 3_888_000

const MARGIN = 1

const MAX_BYTES = 30_000

export type Leader = {
	get_name: (self: Leader) -> string,
	is_leader: (self: Leader) -> boolean,
	get_leader: (self: Leader) -> string?,
	get_term: (self: Leader) -> number,
	lead: (self: Leader, callback: (void: Void, term: number) -> ()) -> Connection,
	observe: (self: Leader, callback: (leader: string?, is_local: boolean) -> ()) -> Connection,
	get_data: (self: Leader) -> Future<any>,
	set_data: (self: Leader, value: any) -> Future<()>,
	step_down: (self: Leader) -> (),
}

type Lease = { server: string, term: number, expires: number }

type Entry = { callback: (void: Void, term: number) -> (), void: Void? }

type Fields = {
	_name: string,
	_server: string,
	_lease: number,
	_map: () -> any,
	_alive: boolean,
	_leading: boolean,
	_term: number,
	_deadline: number,
	_resting_until: number,
	_leader: string?,
	_watchdog: thread?,
	_entries: { Entry },
	_changed: Signal<string?, boolean>,
}

const Leader = {}
Leader.__index = Leader

const function fields_of(self: Leader): Fields
	return self :: any
end

const function lease_of(value: any): Lease?
	if
		type(value) == "table"
		and type(value.server) == "string"
		and type(value.term) == "number"
		and type(value.expires) == "number"
	then
		return value
	end

	return nil
end

--[ STATE ]--

const function set_leader(fields: Fields, leader: string?)
	if fields._leader ~= leader then
		fields._leader = leader
		fields._changed:fire(leader, leader == fields._server)
	end
end

const function start(fields: Fields, entry: Entry)
	if entry.void == nil then
		const void = Void.new()
		entry.void = void
		Thread(entry.callback, void, fields._term)
	end
end

const function stop(entry: Entry)
	const void = entry.void
	if void then
		entry.void = nil
		void:clean()
	end
end

const function lose(fields: Fields, leader: string?)
	if fields._leading then
		fields._leading = false

		if fields._watchdog then
			task.cancel(fields._watchdog)
			fields._watchdog = nil
		end

		for _, entry in fields._entries do
			stop(entry)
		end
	end

	set_leader(fields, leader)
end

const function arm(fields: Fields, deadline: number)
	fields._deadline = deadline

	if fields._watchdog then
		task.cancel(fields._watchdog)
	end

	fields._watchdog = task.delay(math.max(0, deadline - clock.now()), function()
		fields._watchdog = nil

		if fields._leading and clock.now() >= fields._deadline then
			lose(fields, nil)
		end
	end)
end

const function become(fields: Fields, term: number, deadline: number)
	fields._leading = true
	fields._term = term

	arm(fields, deadline)
	set_leader(fields, fields._server)

	for _, entry in table.clone(fields._entries) do
		if fields._leading then
			start(fields, entry)
		end
	end
end

--[ STORE ]--

const function renew(fields: Fields)
	const map = fields._map()
	const term = fields._term
	const started = clock.now()
	local seen: Lease? = nil

	const ok = pcall(map.UpdateAsync, map, fields._name, function(old: any): any
		seen = lease_of(old)
		const lease = seen

		if lease and lease.server == fields._server and lease.term == term then
			return { server = fields._server, term = term, expires = clock.now() + fields._lease }
		end

		return nil
	end, EXPIRATION)

	if not ok or not fields._leading or fields._term ~= term then
		return
	end

	const lease = seen
	if lease and lease.server == fields._server and lease.term == term then
		arm(fields, started + fields._lease - MARGIN)
	else
		if lease then
			fields._term = math.max(fields._term, lease.term)
		end

		lose(fields, if lease and lease.expires > clock.now() then lease.server else nil)
	end
end

const function poll(fields: Fields)
	const map = fields._map()
	const ok, current = pcall(map.GetAsync, map, fields._name)

	if not ok or not fields._alive or fields._leading then
		return
	end

	const lease = lease_of(current)
	if lease then
		fields._term = math.max(fields._term, lease.term)

		if lease.expires > clock.now() and lease.server ~= fields._server then
			set_leader(fields, lease.server)
			return
		end
	end

	if clock.now() < fields._resting_until then
		set_leader(fields, nil)
		return
	end

	const started = clock.now()
	local seen: Lease? = nil
	local claimed: number? = nil

	const claim_ok = pcall(map.UpdateAsync, map, fields._name, function(old: any): any
		seen = lease_of(old)
		claimed = nil
		const previous = seen

		if previous == nil or previous.expires <= clock.now() or previous.server == fields._server then
			const term = math.max(if previous then previous.term else 0, fields._term) + 1
			claimed = term

			return { server = fields._server, term = term, expires = clock.now() + fields._lease }
		end

		return nil
	end, EXPIRATION)

	if not claim_ok or not fields._alive or fields._leading then
		return
	end

	const term = claimed
	const previous = seen

	if term then
		become(fields, term, started + fields._lease - MARGIN)
	elseif previous then
		fields._term = math.max(fields._term, previous.term)
		set_leader(fields, previous.server)
	end
end

const function release(fields: Fields, term: number)
	const map = fields._map()
	pcall(map.UpdateAsync, map, fields._name, function(old: any): any
		const lease = lease_of(old)
		if lease and lease.server == fields._server and lease.term == term then
			return { server = fields._server, term = term, expires = 0 }
		end

		return nil
	end, EXPIRATION)
end

const function run(fields: Fields)
	while fields._alive do
		if fields._leading then
			renew(fields)
		else
			poll(fields)
		end

		task.wait(if fields._leading then fields._lease / 3 else fields._lease / 2)
	end
end

--[=[
	@class Leader
	@server

	picks the one server of the game that leads a role, made with [Global.new]

	every server of the game builds the role with the same name. one of them
	leads it and runs what [Leader:lead] gives it; when that server closes,
	crashes or stops answering, another one takes over within seconds

	```lua
	local Events = Global.new("Events"):build()

	Events:lead(function(void, term)
		void:add(Loop(60, start_next_event))
	end)
	```
]=]

--[=[
	@within Leader
	@method get_name
	@return string

	returns the name the role was built with
]=]
function Leader.get_name(self: Leader): string
	return fields_of(self)._name
end

--[=[
	@within Leader
	@method is_leader
	@return boolean

	returns whether this server leads the role. it turns false on its own a
	second before the lease ends if the lease could not be renewed, so two
	servers never think they lead at once
]=]
function Leader.is_leader(self: Leader): boolean
	const fields = fields_of(self)
	return fields._leading and clock.now() < fields._deadline
end

--[=[
	@within Leader
	@method get_leader
	@return string?

	returns the `JobId` of the server that leads the role, or nil while none
	does or this server does not know yet
]=]
function Leader.get_leader(self: Leader): string?
	return fields_of(self)._leader
end

--[=[
	@within Leader
	@method get_term
	@return number

	returns the term of the role, as far as this server knows: it counts up by
	one each time a server takes the lead, 0 before any did
]=]
function Leader.get_term(self: Leader): number
	return fields_of(self)._term
end

--[=[
	@within Leader
	@method lead
	@param callback (void: Void, term: number) -> ()
	@return Connection

	calls `callback` each time this server starts leading the role, right away
	if it already does, with a `Void` and the term. the void is cleaned once
	the server stops leading: put in it everything the leader runs. disconnect
	the connection to stop, which cleans the void too

	```lua
	Events:lead(function(void, term)
		print(`leading the events, term {term}`)
		void:add(Loop(60, start_next_event))
		void:add(function()
			print("someone else leads the events now")
		end)
	end)
	```
]=]
function Leader.lead(self: Leader, callback: (void: Void, term: number) -> ()): Connection
	if type(callback) ~= "function" then
		error(`[Global] lead needs a function, got {typeof(callback)}`, 2)
	end

	const fields = fields_of(self)
	const entry: Entry = { callback = callback, void = nil }
	table.insert(fields._entries, entry)

	if fields._leading then
		start(fields, entry)
	end

	return Connection.new(function()
		const index = table.find(fields._entries, entry)
		if index then
			table.remove(fields._entries, index)
		end

		stop(entry)
	end)
end

--[=[
	@within Leader
	@method observe
	@param callback (leader: string?, is_local: boolean) -> ()
	@return Connection

	calls `callback` right away with the leader as [Leader:get_leader] gives it,
	then each time it changes, until the connection is disconnected.
	`is_local` says whether the leader is this server
]=]
function Leader.observe(self: Leader, callback: (leader: string?, is_local: boolean) -> ()): Connection
	if type(callback) ~= "function" then
		error(`[Global] observe needs a function, got {typeof(callback)}`, 2)
	end

	const fields = fields_of(self)
	const connection = fields._changed:connect(callback)
	Thread(callback, fields._leader, fields._leader ~= nil and fields._leader == fields._server)

	return connection
end

--[=[
	@within Leader
	@method get_data
	@return Future<any>

	returns a `Future` of the data the leaders of the role saved with
	[Leader:set_data], nil if none did. a new leader reads it to go on where the
	last one stopped

	```lua
	Events:lead(function(void)
		local saved = Events:get_data():await() or { next_event = os.time() }
		...
	end)
	```
]=]
function Leader.get_data(self: Leader): Future<any>
	const fields = fields_of(self)
	return Future.new(function(pass: (any) -> (), fail: (any) -> ())
		const map = fields._map()
		const ok, result = pcall(map.GetAsync, map, fields._name .. "/data")

		if not ok then
			fail(`[Global] could not read the data of {fields._name}: {result}`)
			return
		end

		pass(if type(result) == "table" then result.value else nil)
	end)
end

--[=[
	@within Leader
	@method set_data
	@param value any -- what MemoryStore can hold: no instances or functions, up to 30 kB as JSON
	@return Future<()>
	@error "set_data needs this server to lead" -- this server does not lead the role
	@error "set_data needs a value MemoryStore can hold" -- `value` is not JSON, or too big

	saves the data of the role for the leaders after this one. the write
	carries the term of this server, and a leader with an older term can never
	write over it: if a newer leader already wrote, the future fails and this
	server stops leading. the data stays 45 days after the last write

	```lua
	Events:set_data({ next_event = os.time() + 3600 })
	```
]=]
function Leader.set_data(self: Leader, value: any): Future<()>
	const fields = fields_of(self)

	if not Leader.is_leader(self) then
		error(`[Global] set_data needs this server to lead {fields._name}`, 2)
	end

	const ok, encoded = pcall(HttpService.JSONEncode, HttpService, value)
	if not ok then
		error(`[Global] set_data needs a value MemoryStore can hold: {encoded}`, 2)
	elseif #encoded > MAX_BYTES then
		error(`[Global] set_data needs a value MemoryStore can hold, this one takes {#encoded} bytes of {MAX_BYTES}`, 2)
	end

	const term = fields._term
	return Future.new(function(pass: () -> (), fail: (any) -> ())
		local stale = false
		const map = fields._map()
		const written, err = pcall(map.UpdateAsync, map, fields._name .. "/data", function(old: any): any
			stale = type(old) == "table" and type(old.term) == "number" and old.term > term

			if stale then
				return nil
			end

			return { term = term, value = value }
		end, EXPIRATION)

		if not written then
			fail(`[Global] could not save the data of {fields._name}: {err}`)
		elseif stale then
			if fields._term == term then
				lose(fields, nil)
			end

			fail(`[Global] a newer leader of {fields._name} saved its data, this server no longer leads it`)
		else
			pass()
		end
	end)
end

--[=[
	@within Leader
	@method step_down

	stops leading the role, if this server does, and ends the lease so another
	server takes over. this server does not try to lead it again for the length
	of a lease
]=]
function Leader.step_down(self: Leader)
	const fields = fields_of(self)
	if not fields._leading then
		return
	end

	const term = fields._term
	fields._resting_until = clock.now() + fields._lease
	lose(fields, nil)
	task.spawn(release, fields, term)
end

const function close(self: Leader)
	const fields = fields_of(self)
	fields._alive = false

	if fields._leading then
		const term = fields._term
		lose(fields, nil)
		release(fields, term)
	end
end

table.freeze(Leader)

export type Options = {
	name: string,
	server: string,
	lease: number,
	map: () -> any,
}

const function create(options: Options): Leader
	const fields: Fields = {
		_name = options.name,
		_server = options.server,
		_lease = options.lease,
		_map = options.map,
		_alive = true,
		_leading = false,
		_term = 0,
		_deadline = 0,
		_resting_until = 0,
		_leader = nil,
		_watchdog = nil,
		_entries = {},
		_changed = Signal.new(),
	}

	const self: Leader = setmetatable(fields, Leader) :: any
	task.spawn(run, fields)

	return self
end

const function crash(self: Leader)
	const fields = fields_of(self)
	fields._alive = false

	if fields._watchdog then
		task.cancel(fields._watchdog)
		fields._watchdog = nil
	end
end

return table.freeze({
	create = create,
	close = close,
	crash = crash,
})

--!strict

const Lync = require(script.Parent.Parent.Lync)
const Signal = require(script.Parent.Parent.Signal)

const recipients = require("./recipients")
const runtime = require("./runtime")
const types = require("./types")

type Delivery = "reliable" | "unreliable" | "newest"

type Draft = {
	_schema: any,
	_delivery: Delivery,
	_hz: number?,
	_timestamped: boolean,
}

type Event = {
	_id: string,
	_schema: any,
	_definition: any,
	_signal: any,
	_listening: boolean,
	_predicate: ((player: Player, value: any) -> boolean)?,
}

const DraftClass = {}
DraftClass.__index = DraftClass

const ClientEvent = {}
ClientEvent.__index = ClientEvent

const ServerEvent = {}
ServerEvent.__index = ServerEvent

const function build(draft: Draft, class: any): any
	local packet = Lync.packet(draft._schema:codec()) :: any

	if draft._delivery == "unreliable" then
		packet = packet:unreliable()
	elseif draft._delivery == "newest" then
		packet = packet:newest(draft._hz)
	end

	if draft._timestamped then
		packet = packet:timestamped()
	end

	const event: Event = {
		_id = "?",
		_schema = draft._schema,
		_definition = packet,
		_signal = Signal.new(),
		_listening = false,
		_predicate = nil,
	}

	return setmetatable(event, class)
end

--[=[
	@within Network
	@interface EventDraft

	what [Network.reliable], [Network.unreliable] and [Network.newest] return: an
	event with no direction yet. [EventDraft:client] or [EventDraft:server] gives
	it one
]=]

--[=[
	@within Network
	@category EventDraft
	@method timestamped
	@return EventDraft

	sends the time of each fire with it, given to the listeners as their last
	argument. it is on the clock of `workspace:GetServerTimeNow()`, so fires of different
	clients can be compared. what a client says is kept within the last moments, but it
	is still a claim
]=]
function DraftClass.timestamped(self: Draft): Draft
	self._timestamped = true
	return self
end

--[=[
	@within Network
	@category EventDraft
	@method client
	@return ClientEvent

	makes an event that clients fire and the server listens to
]=]
function DraftClass.client(self: Draft): any
	return build(self, ClientEvent)
end

--[=[
	@within Network
	@category EventDraft
	@method server
	@return ServerEvent

	makes an event that the server fires and clients listen to
]=]
function DraftClass.server(self: Draft): any
	return build(self, ServerEvent)
end

--[=[
	@class ClientEvent

	an event that clients fire and the server listens to, made with
	[EventDraft:client]

	```lua
	-- on the server
	Remotes.Settings.SetVolume:connect(function(player, volume)
		print(player, volume)
	end)

	-- on a client
	Remotes.Settings.SetVolume:fire(0.5)
	```
]=]

--[=[
	@within ClientEvent
	@method fire
	@param value T
	@error "cannot send this value" -- it does not fit the schema
	@error "comes after Network.start"
	@client

	sends `value` to the server, with the next frame
]=]
function ClientEvent.fire(self: Event, value: any)
	runtime.check_send(self._id, "fire", false, self._schema, value)
	self._definition:fireServer(value)
end

--[=[
	@within ClientEvent
	@method connect
	@param callback (player: Player, value: T, sent: number?) -> ()
	@return Connection
	@server

	calls `callback` with each value that fits the schema and passes the predicate.
	`sent` is only there after [EventDraft:timestamped]
]=]
function ClientEvent.connect(self: Event, callback: (player: Player, value: any, sent: number?) -> ()): types.Connection
	runtime.check_side(self._id, "connect", true)
	runtime.check_callback(self._id, "connect", callback)

	if not self._listening then
		self._listening = true
		self._definition:onServer(function(value, player, sent)
			if not runtime.accepts(self._id, self._schema, value, player) then
				return
			end

			const predicate = self._predicate
			if predicate and not predicate(player, value) then
				return
			end

			self._signal:fire(player, value, sent)
		end)
	end

	return self._signal:connect(callback)
end

--[=[
	@within ClientEvent
	@method set_predicate
	@param predicate (player: Player, value: T) -> boolean
	@server

	drops the values for which `predicate` returns false, before any listener. it
	replaces the last one

	```lua
	local can_fire = Ratelimit(5, 1)

	Remotes.Chat.Emote:set_predicate(function(player)
		return can_fire(player)
	end)
	```
]=]
function ClientEvent.set_predicate(self: Event, predicate: (player: Player, value: any) -> boolean)
	runtime.check_side(self._id, "set_predicate", true)
	runtime.check_callback(self._id, "set_predicate", predicate)
	self._predicate = predicate
end

--[=[
	@within ClientEvent
	@method get_id
	@return string

	returns the path of the event in its namespace, such as `"Settings/SetVolume"`
]=]
function ClientEvent.get_id(self: Event): string
	return self._id
end

--[=[
	@within ClientEvent
	@method get_schema
	@return Schema<T>

	returns the schema of its values
]=]
function ClientEvent.get_schema(self: Event): any
	return self._schema
end

--[=[
	@class ServerEvent

	an event that the server fires and clients listen to, made with
	[EventDraft:server]

	```lua
	-- on the server
	Remotes.Throw.Launched:fire_clients_except(player, launch)

	-- on a client
	Remotes.Throw.Launched:connect(function(launch)
		print(launch.distance)
	end)
	```

	:::caution
	a client that has not called [Network.start] yet does not get what is fired. for
	what it needs when it joins, let it ask with a [ClientQuery]
	:::
]=]

--[=[
	@within ServerEvent
	@method fire_client
	@param player Person | { Person } | Group
	@param value T
	@error "cannot send this value" -- it does not fit the schema
	@error "comes after Network.start"
	@server

	sends `value` to a player, to a list of players or to a [Network.group]. players
	who left are skipped
]=]
function ServerEvent.fire_client(self: Event, player: types.Recipient, value: any)
	runtime.check_send(self._id, "fire_client", true, self._schema, value)

	const found = recipients.resolve(player, "fire_client")
	if found ~= nil then
		self._definition:fireClient(found, value)
	end
end

--[=[
	@within ServerEvent
	@method fire_clients
	@param value T
	@server

	sends `value` to every client
]=]
function ServerEvent.fire_clients(self: Event, value: any)
	runtime.check_send(self._id, "fire_clients", true, self._schema, value)
	self._definition:fireClient(Lync.all, value)
end

--[=[
	@within ServerEvent
	@method fire_clients_except
	@param except Person | { Person } | Group
	@param value T
	@server

	sends `value` to every client but those
]=]
function ServerEvent.fire_clients_except(self: Event, except: types.Recipient, value: any)
	runtime.check_send(self._id, "fire_clients_except", true, self._schema, value)
	self._definition:fireClient(recipients.except(except, "fire_clients_except"), value)
end

--[=[
	@within ServerEvent
	@method fire_clients_in_range
	@param position Vector3
	@param range number
	@param value T
	@server

	sends `value` to the clients whose character is at most `range` studs from
	`position`
]=]
function ServerEvent.fire_clients_in_range(self: Event, position: Vector3, range: number, value: any)
	runtime.check_send(self._id, "fire_clients_in_range", true, self._schema, value)
	self._definition:fireClient(recipients.in_range(position, range), value)
end

--[=[
	@within ServerEvent
	@method fire_clients_where
	@param predicate (player: Player) -> boolean
	@param value T
	@server

	sends `value` to the clients for which `predicate` returns true

	```lua
	Remotes.Round.Started:fire_clients_where(function(player)
		return player.Team == red_team
	end, round)
	```
]=]
function ServerEvent.fire_clients_where(self: Event, predicate: (player: Player) -> boolean, value: any)
	runtime.check_send(self._id, "fire_clients_where", true, self._schema, value)
	runtime.check_callback(self._id, "fire_clients_where", predicate)
	self._definition:fireClient(recipients.where(predicate), value)
end

--[=[
	@within ServerEvent
	@method connect
	@param callback (value: T, sent: number?) -> ()
	@return Connection
	@client

	calls `callback` with each value. `sent` is only there after
	[EventDraft:timestamped]. an instance the client cannot see, such as one that is
	streamed out, does not fit, so the value is dropped with a warning unless it is
	optional in the schema
]=]
function ServerEvent.connect(self: Event, callback: (value: any, sent: number?) -> ()): types.Connection
	runtime.check_side(self._id, "connect", false)
	runtime.check_callback(self._id, "connect", callback)

	if not self._listening then
		self._listening = true
		self._definition:onClient(function(value, sent)
			if runtime.accepts(self._id, self._schema, value) then
				self._signal:fire(value, sent)
			end
		end)
	end

	return self._signal:connect(callback)
end

--[=[
	@within ServerEvent
	@method get_id
	@return string

	returns the path of the event in its namespace, such as `"Throw/Launched"`
]=]
function ServerEvent.get_id(self: Event): string
	return self._id
end

--[=[
	@within ServerEvent
	@method get_schema
	@return Schema<T>

	returns the schema of its values
]=]
function ServerEvent.get_schema(self: Event): any
	return self._schema
end

const event = {}

function event.draft(schema: any, delivery: Delivery, hz: number?): any
	const draft: Draft = { _schema = schema, _delivery = delivery, _hz = hz, _timestamped = false }
	return setmetatable(draft, DraftClass)
end

function event.is(value: any): boolean
	const class = getmetatable(value)
	return class == ClientEvent or class == ServerEvent
end

function event.is_draft(value: any): boolean
	return getmetatable(value) == DraftClass
end

return table.freeze(event)

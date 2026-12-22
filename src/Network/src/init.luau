--!strict
--[=[
	@class Network

	Network sends events and questions between the server and clients, checked and
	packed by a [Schema]

	describe every event and query once, in a module both sides require. each one has
	a schema and a direction: `:client()` when clients send it, `:server()` when the
	server does. then call [Network.start] once on each side

	```lua
	-- Remotes, required by the server and the clients
	local Network = require(path.to.Network)
	local Schema = require(path.to.Schema)

	return Network.define("Game", {
		Settings = {
			SetVolume = Network.reliable(Schema.number(0, 1, 0.01)):client(),
		},
		Throw = {
			Launched = Network.reliable(Schema.struct({
				player = Schema.player(),
				origin = Schema.vector3(),
			})):server(),
		},
		Axes = {
			Buy = Network.query(Schema.string(1, 30), Schema.boolean()):client(),
		},
	})
	```

	```lua
	-- on the server
	Remotes.Axes.Buy:on_invoke(function(player, axe) -- axe is a string
		return Shop.buy(player, axe)
	end)
	Network.start()

	-- on a client
	Network.start()
	local bought = Remotes.Axes.Buy:call("Golden"):await()
	```

	a value is checked when it is sent, where a mistake errors, and again when it
	arrives, where a value that does not fit is dropped

	:::info
	Network runs on [Lync](https://github.com/Axp3cter/Lync), which packs what is
	fired in a frame together. for data that clients keep up to date, use [Sync]
	:::
]=]

const Lync = require(script.Parent.Lync)
const Schema = require(script.Parent.Schema)

const event = require("@self/event")
const query = require("@self/query")
const runtime = require("@self/runtime")
const types = require("@self/types")

--[=[
	@within Network
	@type Person Player | User | number

	a player, the same as [Person.Person]
]=]
export type Person = types.Person
export type Connection = types.Connection
export type Future<T...> = types.Future<T...>
export type Group = types.Group
export type EventDraft<T> = types.EventDraft<T>
export type ClientEvent<T> = types.ClientEvent<T>
export type ServerEvent<T> = types.ServerEvent<T>
export type QueryDraft<Q, R> = types.QueryDraft<Q, R>
export type ClientQuery<Q, R> = types.ClientQuery<Q, R>
export type ServerQuery<Q, R> = types.ServerQuery<Q, R>

const Network = {}

const function schema_of(schema: any, said: string): any
	if schema == nil then
		return Schema.empty()
	elseif not Schema.is(schema) then
		error(`{said} needs a schema made with Schema, got a {typeof(schema)}`, 3)
	end

	return schema
end

--[=[
	@within Network
	@function reliable
	@param schema Schema<T>?
	@return EventDraft<T>

	an event that always arrives, in the order it was fired. without a schema it
	carries no value
]=]
function Network.reliable(schema: any): any
	return event.draft(schema_of(schema, "Network.reliable"), "reliable")
end

--[=[
	@within Network
	@function unreliable
	@param schema Schema<T>?
	@return EventDraft<T>

	an event that can get lost or arrive out of order, for effects that do not matter
	a moment later. its largest value has to fit in 1000 bytes, which
	[Network.start] checks, so give a maximum to its strings and arrays
]=]
function Network.unreliable(schema: any): any
	return event.draft(schema_of(schema, "Network.unreliable"), "unreliable")
end

--[=[
	@within Network
	@function newest
	@param schema Schema<T>
	@param hz number?
	@return EventDraft<T>

	an unreliable event where only the last value matters, such as where a player
	aims. of the values fired in a frame only the last is sent, not when it is the same
	as the one before, and at most `hz` times a second when given. it has the size limit
	of [Network.unreliable]
]=]
function Network.newest(schema: any, hz: number?): any
	if hz ~= nil and not (type(hz) == "number" and hz > 0 and hz < math.huge) then
		error(`Network.newest needs a rate above 0, got {hz}`, 2)
	end

	return event.draft(schema_of(schema, "Network.newest"), "newest", hz)
end

--[=[
	@within Network
	@function query
	@param request Schema<Q>?
	@param response Schema<R>?
	@return QueryDraft<Q, R>

	a question with an answer, like a RemoteFunction. without a schema for the answer it
	carries no value, and only says that the handler ran. for a request with no value,
	give `Schema.empty()`

	```lua
	Claim = Network.query(Schema.empty(), Schema.boolean()):client(),
	```
]=]
function Network.query(request: any, response: any): any
	if request == nil and response ~= nil then
		error("Network.query needs a request before the answer, Schema.empty() when it carries no value", 2)
	end

	return query.draft(schema_of(request, "Network.query"), schema_of(response, "Network.query"))
end

const function flatten(tree: any, prefix: string, flat: { [string]: any }, level: number): any
	const copy = {}
	for key, value in tree do
		if type(key) ~= "string" then
			error(`Network.define needs a name for everything, got the key {key} in "{prefix}"`, level)
		end

		const id = prefix .. key

		if event.is_draft(value) or query.is_draft(value) then
			error(`"{id}" has no direction, end it with :client() or :server()`, level)
		elseif event.is(value) or query.is(value) then
			if flat[id] then
				error(`"{id}" is defined twice`, level)
			elseif value._id ~= "?" then
				error(`"{id}" is already defined as "{value._id}"`, level)
			end

			value._id = id
			flat[id] = value._definition
			copy[key] = value
		elseif type(value) == "table" then
			copy[key] = flatten(value, `{id}/`, flat, level + 1)
		else
			error(`"{id}" is not an event, a query or a table of those, got a {typeof(value)}`, level)
		end
	end

	return table.freeze(copy)
end

--[=[
	@within Network
	@function define
	@param name string
	@param definitions T
	@return T
	@error "has no direction" -- an event or a query without `:client()` or `:server()`
	@error "comes before Network.start"

	names a table of events and queries, with tables in it to sort them, and returns it
	frozen. the server and the clients have to define the same names with the same
	schemas, so do it in a module they both require. each one gets its path as an id,
	such as `"Axes/Buy"`
]=]
function Network.define(name: string, definitions: any): any
	if runtime.is_started() then
		error("Network.define comes before Network.start", 2)
	elseif type(name) ~= "string" or name == "" then
		error("Network.define needs a name", 2)
	elseif type(definitions) ~= "table" then
		error(`Network.define needs a table of events and queries, got a {typeof(definitions)}`, 2)
	end

	const flat = {}
	const frozen = flatten(definitions, "", flat, 3)
	runtime.add_namespace(name, flat)

	return frozen
end

--[=[
	@within Network
	@function start
	@error "already started"

	starts the network, once on each side, after every module that calls
	[Network.define] is required. it calls `Lync.start` for the whole game, so do not
	call that one too, and require the libraries that use Lync, such as [Sync] and
	[Clock], before

	listeners and handlers can be set before or after, but nothing can be sent before

	it errors when the largest value of an event or a query could pass 1 MB, which an
	array of long strings does with the default maximums: give them smaller ones
]=]
function Network.start()
	if runtime.is_started() then
		error("Network.start: the network already started", 2)
	end

	runtime.start()
end

--[=[
	@within Network
	@function is_started
	@return boolean

	returns whether [Network.start] was called on this side
]=]
function Network.is_started(): boolean
	return runtime.is_started()
end

--[=[
	@within Network
	@function group
	@return Group
	@server

	a set of players to send to, for a team or a round, with `add(player)`,
	`remove(player)`, `has(player)`, `size()` and `destroy()`. players who leave are
	removed from it

	```lua
	local red = Network.group()
	red:add(player)
	Remotes.Round.Started:fire_client(red, round)
	```
]=]
function Network.group(): types.Group
	return Lync.group()
end

type Event = (() -> types.EventDraft<nil>) & (<S>(schema: S) -> types.EventDraft<Schema.Infer<S>>)
type Newest = <S>(schema: S, hz: number?) -> types.EventDraft<Schema.Infer<S>>
type Query =
	(() -> types.QueryDraft<nil, nil>)
	& (<Q>(request: Q) -> types.QueryDraft<Schema.Infer<Q>, nil>)
	& (<Q, R>(request: Q, response: R) -> types.QueryDraft<Schema.Infer<Q>, Schema.Infer<R>>)

return table.freeze({
	reliable = Network.reliable :: Event,
	unreliable = Network.unreliable :: Event,
	newest = Network.newest :: Newest,
	query = Network.query :: Query,
	define = Network.define :: <T>(name: string, definitions: T) -> T,
	start = Network.start,
	is_started = Network.is_started,
	group = Network.group,
})

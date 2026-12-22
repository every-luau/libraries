--!strict
--[=[
	@class Sync

	Sync sends data from the server to clients and keeps it up to date, with keys only some players see

	the server builds a sync with [Sync.server] and changes its data with
	[Server:set_value] and the other setters. with
	[ServerBuilder:replicate_on_change], each change goes out at the end of the
	frame; without it, changes wait for [Server:replicate] and go out together,
	like a commit. a client gets its copy with [Sync.client] and observes it.
	a path is `"stats/coins"` or `{ "stats", "coins" }`, the same thing

	```lua
	local Sync = require(path.to.Sync)

	-- server
	local stats = Sync.server("Stats")
		:set_data({ coins = 0, secret = "abc" })
		:set_tags({ user_id = player.UserId })
		:set_players(player)
		:set_private_keys({ "secret" })
		:replicate_on_change()
		:build()

	stats:increment_value("coins", 10)

	-- client
	local stats = Sync.client("Stats", { user_id = player.UserId }):await()
	stats:observe_value("coins", function(coins)
		print(coins)
	end)
	```

	:::info
	Sync runs on Lync. require it before `Lync.start`. a sync built before
	waits for it. what goes out in a frame is sent once, at the end of the frame
	:::
]=]

const client = require("@self/client")
const server = require("@self/server")
const types = require("@self/types")

export type Path = types.Path
export type ReplicationFilter = types.ReplicationFilter
export type ServerBuilder<Data = any, Tags = any, Actions = any> = types.ServerBuilder<Data, Tags, Actions>
export type Server<Data = any, Tags = any, Actions = any> = types.Server<Data, Tags, Actions>
export type Client<Data = any, Tags = any, Actions = any> = types.Client<Data, Tags, Actions>
export type Connection = types.Connection
export type Future<T...> = types.Future<T...>

--[=[
	@within Sync
	@type Path string | { any }

	where a value is in the data: `"stats/coins"` or `{ "stats", "coins" }`.
	nil, `""` or `{}` is the whole data
]=]

--[=[
	@within Sync
	@type ReplicationFilter "Whitelist" | "Blacklist"

	"Whitelist" sends the main view to the players of the list and the shared
	view to the others. "Blacklist" is the other way around
]=]

const Sync = {}

--[=[
	@within Sync
	@function server
	@param name string
	@return ServerBuilder
	@server
	@error "Sync.server takes a name of 1 to 100 characters" -- the name is not a string, or is empty or too long

	returns a builder for a sync named `name`. set what it holds and who sees
	it, then [ServerBuilder:build] it

	```lua
	local round = Sync.server("Round"):set_data({ time = 0 }):replicate_on_change():build()
	```
]=]
function Sync.server<Data, Tags, Actions>(name: string): ServerBuilder<Data, Tags, Actions>
	return server.new(name) :: any
end

--[=[
	@within Sync
	@function client
	@param name string
	@param tags { [any]: any }?
	@return Future<Client>
	@client
	@error "Sync.client is for clients" -- called on the server

	returns a `Future` of the copy of a sync named `name` with every tag of
	`tags`, resolved once this client has it and its data

	```lua
	local round = Sync.client("Round"):await()
	```
]=]
function Sync.client<Data, Tags, Actions>(name: string, tags: { [any]: any }?): Future<Client<Data, Tags, Actions>>
	return client.find(name, tags) :: any
end

--[=[
	@within Sync
	@function is
	@param value any
	@return boolean

	returns whether `value` is a sync of the server
]=]
function Sync.is(value: any): boolean
	return server.is(value)
end

return table.freeze(Sync)

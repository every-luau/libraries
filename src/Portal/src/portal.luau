--!strict

const HttpService = game:GetService("HttpService")

const data_check = require("./data")
const people = require("./people")
const registry = require("./registry")
const trips = require("./trips")
const types = require("./types")

type People = types.People
type Future<T...> = types.Future<T...>
type Result = types.Result
type Server = types.Server

type Self = {
	_place: number,
	_schema: types.SchemaLike<any>?,
	_attempts: number,
	_private_server: ("keep" | "leave")?,
}

type ReservedSelf = {
	_portal: Self,
	_id: string,
}

const Portal = {}
Portal.__index = Portal

const ReservedPortal = {}
ReservedPortal.__index = ReservedPortal

const function check_data(self: Self, data: any, said: string)
	if self._schema then
		const ok, reason = self._schema:check(data)
		if not ok then
			error(`{said} got data that does not fit the schema: {reason}`, 3)
		end
	end

	const problem = data_check.check(data)
	if problem then
		error(`{said} cannot send this data: {problem}`, 3)
	end
end

--[=[
	@within Portal
	@method get_place_id
	@return number

	returns the id of the place the portal leads to
]=]
function Portal.get_place_id(self: Self): number
	return self._place
end

--[=[
	@within Portal
	@method send
	@param players People -- a player, or a list
	@param data T? -- what they carry, read there with [Portal:get_arrival]
	@return Future<Result>
	@server
	@error "Portal:send needs a Player" -- `players` is something else
	@error "got data that does not fit the schema" -- the schema refuses `data`
	@error "cannot send this data" -- Roblox would remove a part of `data`

	teleports players to the place, in a server Roblox chooses. a list goes
	together, up to 50 players; more than that go in groups of 50, each in its
	own server

	the `Future` resolves once every player left or failed for good, after up
	to 5 attempts each. it never rejects: the [Result] says who was sent, and
	why each of the others was not. a player already being sent is refused as
	`busy`, so a part touched many times sends once

	```lua
	local result = Dungeon:send({ player, friend }, { level = 3 }):await()
	for _, failure in result.failed do
		print(failure.player, failure.reason)
	end
	```

	:::caution
	the data goes through the client, which can change it. send a level or a
	mode, and keep coins and items in a DataStore
	:::
]=]
function Portal.send(self: Self, players: People, data: any): Future<Result>
	const list = people.list_of(players, "Portal:send", 2)
	check_data(self, data, "Portal:send")

	return trips.send(list, data, self._attempts, function(): (number?, registry.Route?, types.Reason?, string?)
		const mode = self._private_server
		if mode == "keep" and registry.get_kind() == "private" then
			return self._place, { kind = "private", id = game.PrivateServerId }, nil, nil
		elseif mode == "leave" then
			return self._place, { kind = "public", id = "" }, nil, nil
		end

		return self._place, { kind = "any", id = "" }, nil, nil
	end)
end

--[=[
	@within Portal
	@method send_to
	@param server Server | string -- a server of the list, or its `id`
	@param players People
	@param data T?
	@return Future<Result>
	@server
	@error "Portal:send_to needs a Server or the id of one" -- `server` is something else
	@error "got data that does not fit the schema" -- the schema refuses `data`
	@error "cannot send this data" -- Roblox would remove a part of `data`

	teleports players to one server of the place, the same way as
	[Portal:send]. it works for reserved and private servers too. a server that
	filled up or closed since gives `full` or `ended`

	an `id` alone is enough, so a client can send back the `id` of the server
	a player picked in a list. it also works when [Portal.set_open] closed the
	server, to bring back a player who lost their connection

	```lua
	local server = Arena:find_server(#team):await()
	if server then
		Arena:send_to(server, team)
	end
	```
]=]
function Portal.send_to(self: Self, server: Server | string, players: People, data: any): Future<Result>
	const id: any = if type(server) == "table" then server.id else server
	if type(id) ~= "string" or id == "" then
		error(`Portal:send_to needs a Server or the id of one, got {typeof(server)}`, 2)
	end

	const list = people.list_of(players, "Portal:send_to", 2)
	check_data(self, data, "Portal:send_to")

	return trips.send(list, data, self._attempts, function(): (number?, registry.Route?, types.Reason?, string?)
		local route = if type(server) == "table" then registry.route_of(server) else nil
		if route == nil then
			const listed, found = pcall(registry.find, self._place, id)
			route = (if listed and found then registry.route_of(found) else nil) or { kind = "server", id = id }
		end

		return self._place, route, nil, nil
	end)
end

--[=[
	@within Portal
	@method reserve
	@param id string? -- the id of a server reserved before, a new one by default
	@return ReservedPortal
	@server
	@error "Portal:reserve needs the id of a reserved server" -- `id` is not a string, or is empty

	returns a server of the place that only the players sent through it can
	join. it asks Roblox nothing: the server starts with the first players sent

	the id from [ReservedPortal:get_id] leads to the same server again, from any
	server and even after it closed. save it to let players come back

	```lua
	local match = Arena:reserve()
	match:send(red_team, { team = "red" })
	match:send(blue_team, { team = "blue" })
	```
]=]
function Portal.reserve(self: Self, id: string?): any
	if id ~= nil and (type(id) ~= "string" or id == "") then
		error(`Portal:reserve needs the id of a reserved server, got {if id == "" then "an empty string" else typeof(id)}`, 2)
	end

	return setmetatable({ _portal = self, _id = id or HttpService:GenerateGUID(false) }, ReservedPortal)
end

--[=[
	@within Portal
	@method get_servers
	@return Future<{ Server }>
	@server

	returns a `Future` of every server of the place that runs Portal, oldest
	first. reserved and private servers are in the list, see the `kind` of the
	[Server]. a server writes what it shows every 30 seconds, and 5 seconds at
	most after its players or its info change. one that crashed stays up to 90
	seconds

	the `Future` rejects when MemoryStore cannot be read

	```lua
	for _, server in Arena:get_servers():await() do
		if server.kind == "public" then
			print(server.id, `{server.players}/{server.max_players}`, server.info)
		end
	end
	```
]=]
function Portal.get_servers(self: Self): Future<{ Server }>
	return registry.list(self._place)
end

--[=[
	@within Portal
	@method find_server
	@param slots number? -- how many players must fit, 1 by default
	@param filter ((server: Server) -> boolean)? -- return false to skip a server
	@return Future<Server?>
	@server
	@error "Portal:find_server needs a whole number of slots above 0"
	@error "Portal:find_server needs a function as its filter"

	returns a `Future` of the fullest public server of the place with room for
	`slots` players, or of nil. it skips this server, and the ones closed with
	[Portal.set_open]. the `Future` rejects when MemoryStore cannot be read

	```lua
	local server = Arena:find_server(2, function(server)
		return server.info ~= nil and server.info.mode == "duel"
	end):await()
	```

	:::info
	the list is a few seconds old, so a server can fill up before the players
	arrive. the send then fails as `full`
	:::
]=]
function Portal.find_server(self: Self, slots: number?, filter: ((server: Server) -> boolean)?): Future<Server?>
	const wanted = if slots == nil then 1 else slots
	if type(wanted) ~= "number" or wanted < 1 or wanted % 1 ~= 0 then
		error(`Portal:find_server needs a whole number of slots above 0, got {tostring(slots)}`, 2)
	elseif filter ~= nil and type(filter) ~= "function" then
		error(`Portal:find_server needs a function as its filter, got {typeof(filter)}`, 2)
	end

	const accepts = filter or function(_: Server): boolean
		return true
	end

	return registry.list(self._place):and_then(function(list: { Server }): Server?
		local best: Server? = nil
		for _, server in list do
			const fits = server.kind == "public"
				and server.open
				and not server.is_local
				and server.max_players - server.players >= wanted
			if fits and (best == nil or server.players > best.players) and accepts(server) then
				best = server
			end
		end

		return best
	end)
end

--[=[
	@within Portal
	@method get_arrival
	@param player Player
	@return (Arrival<T>?, string?)
	@server
	@error "Portal:get_arrival needs a Player" -- `player` is something else

	returns how `player` came to this server: the data they carry, the place
	they left and who was sent with them. returns nil and why when they did not
	come from a teleport of this game, or when the data does not fit the schema.
	call it on the portal of this place, built with the same schema on both
	sides

	```lua
	Players.PlayerAdded:Connect(function(player)
		local arrival, why = Dungeon:get_arrival(player)
		if arrival then
			start_level(player, arrival.data.level)
		else
			print(player.Name, why)
		end
	end)
	```

	:::caution
	Roblox checks that a server of this game sent the player, but the data
	itself goes through the client. the schema refuses what has the wrong
	shape, not a level the player did not reach
	:::
]=]
function Portal.get_arrival(self: Self, player: Player): (types.Arrival<any>?, string?)
	if typeof(player) ~= "Instance" or not (player :: any):IsA("Player") then
		error(`Portal:get_arrival needs a Player, got {typeof(player)}`, 2)
	end

	const join: any = player:GetJoinData()
	if join.SourcePlaceId == nil then
		return nil, "the player did not come from a teleport"
	elseif join.SourceGameId ~= game.GameId then
		return nil, `the player came from another game, {tostring(join.SourceGameId)}`
	end

	const data = join.TeleportData

	if self._schema then
		const ok, reason = self._schema:check(data)
		if not ok then
			return nil, `the data does not fit the schema: {reason}`
		end
	end

	const arrival: types.Arrival<any> = table.freeze({
		data = data,
		place_id = join.SourcePlaceId,
		members = join.Members or { player.UserId },
	}) :: any

	return arrival, nil
end

function Portal.__tostring(self: Self): string
	return `Portal({self._place})`
end

--[=[
	@class ReservedPortal
	@server

	a server of a place that only the players sent through it can join, from
	[Portal:reserve]. Roblox starts it when the first players arrive, and stops
	it when the last one leaves. sending players later starts it again, with
	the same id

	```lua
	local match = Arena:reserve()
	match:send({ player_a, player_b }, { mode = "duel" })
	save_match(match:get_id())

	-- later, from any server
	Arena:reserve(load_match()):send(player_a, { mode = "duel" })
	```
]=]

--[=[
	@within ReservedPortal
	@method get_id
	@return string

	returns the id that leads to this server, to save it and give it back to
	[Portal:reserve]. it is the `PrivateServerId` of the server once it runs
]=]
function ReservedPortal.get_id(self: ReservedSelf): string
	return self._id
end

--[=[
	@within ReservedPortal
	@method send
	@param players People
	@param data T?
	@return Future<Result>
	@error "ReservedPortal:send needs a Player" -- `players` is something else
	@error "got data that does not fit the schema" -- the schema refuses `data`
	@error "cannot send this data" -- Roblox would remove a part of `data`

	teleports players to this server, the same way as [Portal:send]. everyone
	sent here meets, whatever their number and the server they come from, as
	long as the place has room
]=]
function ReservedPortal.send(self: ReservedSelf, players: People, data: any): Future<Result>
	const portal = self._portal
	const list = people.list_of(players, "ReservedPortal:send", 2)
	check_data(portal, data, "ReservedPortal:send")

	return trips.send(list, data, portal._attempts, function(): (number?, registry.Route?, types.Reason?, string?)
		return portal._place, { kind = "reserved", id = self._id }, nil, nil
	end)
end

--[=[
	@within ReservedPortal
	@method get_server
	@return Future<Server?>

	returns a `Future` of the [Server] while it runs, or of nil before the
	first players arrive and after the last one left. it reads the list of the
	place, so it is a few seconds old

	the `Future` rejects when MemoryStore cannot be read
]=]
function ReservedPortal.get_server(self: ReservedSelf): Future<Server?>
	return registry.list(self._portal._place):and_then(function(list: { Server }): Server?
		for _, server in list do
			const route = registry.route_of(server)
			if route and route.kind == "reserved" and route.id == self._id then
				return server
			end
		end

		return nil
	end)
end

function ReservedPortal.__tostring(self: ReservedSelf): string
	return `ReservedPortal({self._portal._place})`
end

export type Settings = {
	place: number,
	schema: types.SchemaLike<any>?,
	attempts: number,
	private_server: ("keep" | "leave")?,
}

const function new(settings: Settings): any
	return setmetatable({
		_place = settings.place,
		_schema = settings.schema,
		_attempts = settings.attempts,
		_private_server = settings.private_server,
	}, Portal)
end

const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == Portal
end

return table.freeze({
	new = new,
	is = is,
})

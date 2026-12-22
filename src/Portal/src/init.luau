--!strict
--[=[
	@class Portal

	Portal sends players between the places and the servers of a game, with retries, checked data, reserved servers and a list of every server

	a portal leads to one place. [Portal:send] teleports a player or a group
	there and follows each one: it tries again when Roblox fails, and says who
	left and why the others did not. [Portal:reserve] gives a server only the
	players you send can join, and [Portal:get_servers] lists the servers of
	the place, with what each one says about itself

	```lua
	local Portal = require(path.to.Portal)
	local Schema = require(path.to.Schema)

	local Arena = Portal.new(ARENA_PLACE)
		:set_schema(Schema.struct({ mode = Schema.string(1, 20) }))
		:build()

	-- to any server of the arena
	Arena:send(player, { mode = "casual" })

	-- two teams in a server of their own
	local match = Arena:reserve()
	match:send(red_team, { mode = "ranked" })
	match:send(blue_team, { mode = "ranked" })

	-- in the arena, what the player came with
	local arrival = Arena:get_arrival(player)
	if arrival then
		print(arrival.data.mode)
	end
	```

	:::info
	a server is in the list from the moment it requires Portal, so require it
	in every place. the list takes one MemoryStore request every 30 seconds per
	server, and one at most every 5 seconds while players come and go. in Studio
	without access to MemoryStore it only has this server
	:::

	:::info
	teleports run in the Test and Team Test modes of Studio, between the places
	of one game. Roblox does not support private servers and [Portal.follow]
	there
	:::
]=]

const RunService = game:GetService("RunService")
const SocialService = game:GetService("SocialService")
const TeleportService = game:GetService("TeleportService")

const Person = require(script.Parent.Person)

const builder = require("@self/builder")
const data_check = require("@self/data")
const portal = require("@self/portal")
const registry = require("@self/registry")
const trips = require("@self/trips")
const types = require("@self/types")

export type Arrival<T> = types.Arrival<T>
export type Builder<T> = types.Builder<T>
export type Draft = types.Draft
export type Failure = types.Failure
export type Future<T...> = types.Future<T...>
export type Kind = types.Kind
export type People = types.People
export type Person = types.Person
export type Portal<T> = types.Portal<T>
export type Reason = types.Reason
export type ReservedPortal<T> = types.ReservedPortal<T>
export type Result = types.Result
export type Server = types.Server

--[=[
	@within Portal
	@type Person Player | User | number

	a player in the server, their `User`, or their `UserId`, the same as
	`Person.Person`
]=]

--[=[
	@within Portal
	@type People Person | { Person }

	who to send: one player, or a list of them like `Players:GetPlayers()`
]=]

--[=[
	@within Portal
	@type Kind "public" | "reserved" | "private"

	who can join a server: anyone, only the players sent to it with
	[Portal:reserve], or the guests of a private server a player bought
]=]

--[=[
	@within Portal
	@type Reason "full" | "ended" | "not_found" | "refused" | "flooded" | "failed" | "timeout" | "left" | "busy" | "closed" | "offline" | "here"

	why a player was not sent:

	- `full`: the server has no room
	- `ended`: the server closed
	- `not_found`: the place or the server does not exist
	- `refused`: Roblox does not let the player in, like a private server they are not invited to
	- `flooded`: too many teleports were asked at once
	- `failed`: any other error, after every attempt
	- `timeout`: nothing happened for 60 seconds
	- `left`: the player left before being sent
	- `busy`: the player is already being sent
	- `closed`: [Portal.follow] found a server closed with [Portal.set_open]
	- `offline`: [Portal.follow] did not find who to follow in this game
	- `here`: [Portal.follow] found them in this server

	`not_found`, `flooded`, `failed` and `timeout` also warn in the console
]=]

--[=[
	@within Portal
	@interface Failure
	.player Person -- as it was given to the send
	.reason Reason -- for code to compare
	.message string -- for logs, with what Roblox said

	a player who was not sent
]=]

--[=[
	@within Portal
	@interface Result
	.sent { Player } -- the players who left for the other server
	.failed { Failure } -- the others, and why

	what a send gives once every player left or failed. Roblox does not tell
	where a player went, so one who quits the game during the teleport counts
	as sent
]=]

--[=[
	@within Portal
	@interface Server
	.id string -- its `JobId`, for [Portal:send_to]
	.place_id number
	.players number -- how many players it had at its last write
	.max_players number
	.place_version number
	.kind Kind
	.open boolean -- false when it called [Portal.set_open] with false
	.info any -- what it gave to [Portal.set_info]
	.started number -- when it started, in seconds since 1970
	.is_local boolean -- whether it is this server

	a server of a place, from [Portal:get_servers]. it holds no id that leads
	into a reserved server, so the list can be sent to clients
]=]

--[=[
	@within Portal
	@interface Arrival
	.data T -- what the players were sent with, nil without any
	.place_id number -- the place they come from
	.members { number } -- the UserIds of everyone sent together, this player included

	how a player came here, from [Portal:get_arrival]
]=]

const function server_only(said: string)
	if not RunService:IsServer() then
		error(`{said} is for the server`, 3)
	end
end

const function client_only(said: string)
	if not RunService:IsClient() then
		error(`{said} is for clients`, 3)
	end
end

const Portal = {}

--[=[
	@within Portal
	@function new
	@param place_id number
	@return Draft
	@server
	@error "Portal.new is for the server" -- called on a client
	@error "Portal.new needs the id of a place" -- it is not a whole number above 0

	returns the settings of a portal to a place, to [Builder:build]. give
	`game.PlaceId` to move players between the servers of this place

	```lua
	local Lobby = Portal.new(LOBBY_PLACE):set_private_server("keep"):build()
	```
]=]
function Portal.new(place_id: number): Draft
	server_only("Portal.new")
	const is_this_place = place_id == game.PlaceId

	if not is_this_place and (type(place_id) ~= "number" or place_id < 1 or place_id % 1 ~= 0) then
		error(`Portal.new needs the id of a place, a whole number above 0, got {tostring(place_id)}`, 2)
	end

	return builder.new(place_id)
end

--[=[
	@within Portal
	@function is
	@param value any
	@return boolean

	returns whether `value` is a portal
]=]
function Portal.is(value: any): boolean
	return portal.is(value)
end

--[=[
	@within Portal
	@function follow
	@param player Person -- who to send, a player of this server
	@param target Person -- who to join, in any server of the game
	@param data any -- what the player carries
	@return Future<Result>
	@server
	@error "Portal.follow is for the server" -- called on a client
	@error "Portal.follow needs a Player" -- `player` or `target` is something else
	@error "Portal.follow cannot send this data" -- Roblox would remove a part of `data`

	teleports `player` to the server `target` is in, whatever its place. it
	also works when that server is reserved, as long as it runs Portal. the
	reason is `offline` when `target` is not in the game, `here` when they are
	in this server, and `closed` when their server called [Portal.set_open]
	with false

	```lua
	JoinFriend.OnServerEvent:Connect(function(player, friend_id)
		if typeof(friend_id) == "number" and player:IsFriendsWithAsync(friend_id) then
			Portal.follow(player, friend_id)
		end
	end)
	```

	:::caution
	it follows anyone, into reserved servers too. check that `player` may join
	`target` first, as above
	:::
]=]
function Portal.follow(player: Person, target: Person, data: any): Future<types.Result>
	server_only("Portal.follow")
	Person.check(player, "Portal.follow")
	Person.check(target, "Portal.follow")

	const problem = data_check.check(data)
	if problem then
		error(`Portal.follow cannot send this data: {problem}`, 2)
	end

	return trips.send({ player }, data, builder.DEFAULT_ATTEMPTS, function(): (number?, registry.Route?, Reason?, string?)
		if Person.is_in_server(target) then
			return nil, nil, "here", "the one to follow is in this server"
		end

		const ok, current, said, place, id = pcall(function(): ...any
			return TeleportService:GetPlayerPlaceInstanceAsync(Person.for_engine(target) :: any)
		end)

		if not ok or type(place) ~= "number" or place <= 0 or type(id) ~= "string" or id == "" then
			const why = if ok then said else current
			return nil, nil, "offline", `the one to follow was not found in this game: {tostring(why)}`
		end

		const listed, server = pcall(registry.find, place, id)
		if not listed or server == nil then
			return place, { kind = "server", id = id }, nil, nil
		elseif not server.open then
			return nil, nil, "closed", "the server of the one to follow is closed to new players"
		end

		return place, registry.route_of(server), nil, nil
	end)
end

--[=[
	@within Portal
	@function get_party
	@param player Player
	@return { Player }
	@server
	@error "Portal.get_party is for the server" -- called on a client
	@error "Portal.get_party needs a Player" -- `player` is something else

	returns the players of this server in the same Roblox party as `player`,
	them included, or only them without a party. send them together so they
	stay in the same server

	```lua
	Dungeon:send(Portal.get_party(player), { level = 3 })
	```
]=]
function Portal.get_party(player: Player): { Player }
	server_only("Portal.get_party")

	if typeof(player) ~= "Instance" or not (player :: any):IsA("Player") then
		error(`Portal.get_party needs a Player, got {typeof(player)}`, 2)
	end

	const id = player.PartyId
	if id == "" then
		return { player }
	end

	const members = SocialService:GetPlayersByPartyId(id) :: { Player }
	if not table.find(members, player) then
		table.insert(members, player)
	end

	return members
end

--[=[
	@within Portal
	@function get_server_id
	@return string
	@server
	@error "Portal.get_server_id is for the server" -- called on a client

	returns the id of this server in the lists: its `JobId`, or a made up one
	in Studio, where the `JobId` can be empty
]=]
function Portal.get_server_id(): string
	server_only("Portal.get_server_id")
	return registry.get_server_id()
end

--[=[
	@within Portal
	@function get_kind
	@return Kind
	@server
	@error "Portal.get_kind is for the server" -- called on a client

	returns who can join this server: `public`, `reserved` or `private`

	:::info
	in a Team Test of Studio every server is `reserved`, since Roblox makes
	them all private with no owner
	:::
]=]
function Portal.get_kind(): Kind
	server_only("Portal.get_kind")
	return registry.get_kind()
end

--[=[
	@within Portal
	@function set_info
	@param info any -- what JSON can hold, up to 2000 characters of it
	@server
	@error "Portal.set_info is for the server" -- called on a client
	@error "Portal.set_info cannot publish this" -- it is too long, or JSON cannot hold it

	sets what this server says about itself in the lists, as `server.info`: its
	mode, its map, the round it is at. it is published within 5 seconds. the
	table is copied, so call this again after changing it

	```lua
	Portal.set_info({ mode = "duel", map = "Castle", round = 2 })
	```
]=]
function Portal.set_info(info: any)
	server_only("Portal.set_info")
	const problem = registry.set_info(info)

	if problem then
		error(`Portal.set_info cannot publish this: {problem}`, 2)
	end
end

--[=[
	@within Portal
	@function get_info
	@return any
	@server
	@error "Portal.get_info is for the server" -- called on a client

	returns a copy of what this server last gave to [Portal.set_info], or nil
]=]
function Portal.get_info(): any
	server_only("Portal.get_info")
	return registry.get_info()
end

--[=[
	@within Portal
	@function set_open
	@param open boolean -- true at the start of a server
	@server
	@error "Portal.set_open is for the server" -- called on a client
	@error "Portal.set_open needs a boolean" -- `open` is something else

	sets whether this server wants more players. [Portal:find_server] and
	[Portal.follow] leave a closed server alone, like a match that started

	:::info
	Roblox knows nothing of it: the players it sends to a public server still
	come. use [Portal:reserve] for a server nobody else can join
	:::
]=]
function Portal.set_open(open: boolean)
	server_only("Portal.set_open")

	if type(open) ~= "boolean" then
		error(`Portal.set_open needs a boolean, got {typeof(open)}`, 2)
	end

	registry.set_open(open)
end

--[=[
	@within Portal
	@function is_open
	@return boolean
	@server
	@error "Portal.is_open is for the server" -- called on a client

	returns whether this server wants more players, see [Portal.set_open]
]=]
function Portal.is_open(): boolean
	server_only("Portal.is_open")
	return registry.is_open()
end

--[=[
	@within Portal
	@function set_screen
	@param screen ScreenGui
	@client
	@error "Portal.set_screen is for clients" -- called on the server
	@error "Portal.set_screen needs a ScreenGui" -- `screen` is something else

	sets what this player sees while they are teleported. call it before the
	server sends them. its scripts do not run, and it does not show in another
	game

	```lua
	Portal.set_screen(ReplicatedStorage.DungeonScreen)
	```
]=]
function Portal.set_screen(screen: ScreenGui)
	client_only("Portal.set_screen")

	if typeof(screen) ~= "Instance" or not (screen :: any):IsA("ScreenGui") then
		error(`Portal.set_screen needs a ScreenGui, got {typeof(screen)}`, 2)
	end

	TeleportService:SetTeleportGui(screen :: any)
end

--[=[
	@within Portal
	@function get_screen
	@return ScreenGui?
	@client
	@error "Portal.get_screen is for clients" -- called on the server

	returns the screen this player arrived with, or nil. Roblox removes it once
	the place loads, so parent it to the `PlayerGui` to fade it out

	```lua
	local screen = Portal.get_screen()
	if screen then
		ReplicatedFirst:RemoveDefaultLoadingScreen()
		screen.Parent = player.PlayerGui
	end
	```
]=]
function Portal.get_screen(): ScreenGui?
	client_only("Portal.get_screen")
	return TeleportService:GetArrivingTeleportGui() :: any
end

if RunService:IsServer() then
	trips.start()
	registry.start()
end

return table.freeze(Portal)

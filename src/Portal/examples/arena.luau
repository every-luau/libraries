--!strict
-- arena.luau is the place the lobby sends players to. It reads the mode they
-- came with, shows it in the list of servers, closes the server once the round
-- starts, and brings everyone back to the lobby at the end.

local Players = game:GetService("Players")

local Portal = require("../src")

local LOBBY_PLACE = 1234567891
local MODES = { casual = 10, duel = 2 }

-- The portal to this place reads the arrivals, the other one leads back.
local Arena = Portal.new(game.PlaceId):build()
local Lobby = Portal.new(LOBBY_PLACE):set_private_server("leave"):build()

local mode: string? = nil

local function play(name: string)
	Portal.set_open(false)
	task.wait(180)

	local result = Lobby:send(Players:GetPlayers(), { played = name }):await()
	for _, failure in result.failed do
		warn(failure.player, failure.message)
	end
	-- The ones who could not leave play another round with who comes next.
	mode = nil
	Portal.set_open(true)
end

local function on_player(player: Player)
	local arrival = Arena:get_arrival(player)
	local wanted = if arrival and type(arrival.data) == "table" then arrival.data.mode else nil

	-- The first player decides the mode. The data went through their client, so
	-- only a mode of the list counts.
	if mode == nil then
		mode = if type(wanted) == "string" and MODES[wanted] then wanted else "casual"
		Portal.set_info({ mode = mode })
	end

	local name = mode :: string
	if Portal.is_open() and #Players:GetPlayers() >= MODES[name] then
		play(name)
	end
end

Players.PlayerAdded:Connect(on_player)
for _, player in Players:GetPlayers() do
	task.spawn(on_player, player)
end

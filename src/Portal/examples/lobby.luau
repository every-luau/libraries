--!strict
-- lobby.luau is a lobby with two ways into the arena: a pad anyone steps on
-- for a casual game, and a duel between two players in a server of their own.
-- It also answers the Join button of the friends list.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Portal = require("../src")

local ARENA_PLACE = 1234567890

local Arena = Portal.new(ARENA_PLACE):build()

-- The fullest casual server with room for the whole party, or any server.
local function join_casual(player: Player)
	local party = Portal.get_party(player)
	local server = Arena:find_server(#party, function(server)
		return server.info ~= nil and server.info.mode == "casual"
	end):catch(function(err)
		-- Without the list, Roblox can still choose a server.
		warn(err)
		return nil
	end):await()

	local result = if server
		then Arena:send_to(server, party, { mode = "casual" }):await()
		else Arena:send(party, { mode = "casual" }):await()

	for _, failure in result.failed do
		-- The server filled up since the list was read: let Roblox choose.
		if failure.reason == "full" then
			Arena:send(failure.player, { mode = "casual" })
		end
	end
end

-- A part touched many times sends once: the next sends are refused as "busy".
workspace.CasualPad.Touched:Connect(function(part)
	local player = Players:GetPlayerFromCharacter(part.Parent)
	if player then
		join_casual(player)
	end
end)

-- The duel starts with the two players, and nobody else can join it.
ReplicatedStorage.DuelAccepted.Event:Connect(function(challenger: Player, rival: Player)
	local match = Arena:reserve()
	local result = match:send({ challenger, rival }, { mode = "duel" }):await()
	print(`{#result.sent} of 2 players left for {match}`)
end)

ReplicatedStorage.JoinFriend.OnServerEvent:Connect(function(player: Player, friend_id: unknown)
	-- A client can send any id, so the friendship is checked here.
	if type(friend_id) ~= "number" or not player:IsFriendsWithAsync(friend_id) then
		return
	end
	local result = Portal.follow(player, friend_id):await()
	local failure = result.failed[1]
	if failure then
		ReplicatedStorage.JoinFriend:FireClient(player, failure.reason)
	end
end)

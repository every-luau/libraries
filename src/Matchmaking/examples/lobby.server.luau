--!strict
-- The lobby: a button puts a player in the ranked queue, and takes them out.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Portal = require("../../Portal/src")
local Matchmaking = require("../src")

local ARENA_PLACE = 1234567890

local queue_remote = ReplicatedStorage:WaitForChild("Queue") :: RemoteEvent

local ranked = Matchmaking.new("Ranked")
	:set_teams(2, 4)
	:set_range(100, 5, 600)
	:set_minimum(4, 60)
	:set_portal(Portal.new(ARENA_PLACE):build())
	:build()

queue_remote.OnServerEvent:Connect(function(player)
	local waiting = Matchmaking.find_ticket(player)
	if waiting then
		if not waiting:cancel():await() then
			queue_remote:FireClient(player, "too late, the match is starting")
		end
		return
	end

	local rating = (player:GetAttribute("Rating") or 1000) :: number
	local ticket = ranked:join(player, rating)
	queue_remote:FireClient(player, "searching")
	ticket.changed:connect(function(status, why)
		queue_remote:FireClient(player, why or status)
	end)
end)

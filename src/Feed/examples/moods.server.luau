--!strict
-- The game reacts to how each player feels: easier bots for who loses, an event for who is bored.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local Feed = require("../src")

local meter = Feed.meter()
	:set_event("kill", 0.4)
	:set_event("death", -0.3)
	:set_event("shot", 0) -- only shows that they play
	:set_store(DataStoreService:GetDataStore("Feed"))
	:build()

meter.mood_changed:connect(function(player, mood)
	local level = (player:GetAttribute("BotLevel") or 3) :: number
	if mood == "frustrated" then
		player:SetAttribute("BotLevel", math.max(level - 1, 1))
	elseif mood == "bored" then
		player:SetAttribute("BotLevel", math.min(level + 1, 10))
	end
end)

-- A quest for those who are about to leave, once for each visit.
local offered: { [Player]: boolean } = {}
Players.PlayerRemoving:Connect(function(player)
	offered[player] = nil
end)

while true do
	task.wait(20)
	for _, player in Players:GetPlayers() do
		if not offered[player] and meter:get_mood(player) ~= "away" and meter:get_risk(player) > 0.5 then
			offered[player] = true
			player:SetAttribute("Quest", "win one duel for 200 coins")
		end
	end
end

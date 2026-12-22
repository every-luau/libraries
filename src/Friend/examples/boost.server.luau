--!strict
-- Coins for friends: a boost for each one in the server, and a reward for an invite.

local Players = game:GetService("Players")

local Friend = require("../src")

local REWARD = 500
local BOOST = 0.1
local MOST = 5 -- friends that count

local function welcome(player: Player)
	Friend.observe_count(player, function(count)
		player:SetAttribute("CoinBoost", 1 + BOOST * math.min(count, MOST))
	end)
end

Players.PlayerAdded:Connect(welcome)
for _, player in Players:GetPlayers() do
	task.spawn(welcome, player)
end

-- Once for each pair, or two friends could leave and join for coins all day. A game saves this.
local rewarded: { [string]: boolean } = {}

Friend.joined:connect(function(friend, player, invited)
	local pair = `{player.UserId}/{friend.UserId}`
	if invited and not rewarded[pair] then
		rewarded[pair] = true
		local coins = (player:GetAttribute("Coins") or 0) :: number
		player:SetAttribute("Coins", coins + REWARD)
	end
end)

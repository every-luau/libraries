--!strict
-- A module the bootstrapper runs: it gives coins every minute, once the data is there.

local Players = game:GetService("Players")

local Rewards = {
	-- by its name, so this file does not require it
	dependencies = { "Data" },
}

local amounts: { [string]: number } = {}

-- One module at a time, after Data. It can yield.
function Rewards.init()
	amounts = { minute = 10 }
end

-- Every module is ready here, and each start has a thread of its own.
function Rewards.start()
	while true do
		task.wait(60)
		for _, player in Players:GetPlayers() do
			local coins = (player:GetAttribute("Coins") or 0) :: number
			player:SetAttribute("Coins", coins + amounts.minute)
		end
	end
end

return Rewards

--!strict
-- Badges given on the server: one when a player joins, one for a first win, and
-- a door only the owners of a badge can walk through.

local Players = game:GetService("Players")

local Badge = require("../src")

local WELCOME = Badge.new(2124567890)
local FIRST_WIN = Badge.new(2124567891)
local VIP = Badge.new(2124567893)

Players.PlayerAdded:Connect(function(player)
	-- Asks once whether they own it, and awards only when they do not.
	WELCOME:give(player):catch(warn)

	-- The answer is kept until they leave, so the door asks nothing after this.
	VIP:is_owned(player):after(function(owned)
		player:SetAttribute("VIP", owned)
	end)
end)

local function on_win(player: Player)
	FIRST_WIN:give(player):after(function(given)
		if given then
			print(`{player.Name} won for the first time`)
		end
	end):catch(function(err)
		-- Roblox refused after the retries: a disabled badge, or the player left.
		warn(err)
	end)
end

return on_win

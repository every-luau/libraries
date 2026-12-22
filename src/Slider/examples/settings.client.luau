--!strict
-- A settings menu: one slider for each volume, saved when the player lets go.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Slider = require("../src")

local save_remote = ReplicatedStorage:WaitForChild("SaveSetting") :: RemoteEvent
local menu = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Settings")

for _, name in { "Music", "Effects" } do
	local row = menu:WaitForChild(name)
	local track = row:WaitForChild("Track") :: Frame
	local group = SoundService:WaitForChild(name) :: SoundGroup

	local volume = Slider.new(track)
		:set_handle(track:WaitForChild("Handle") :: Frame)
		:set_fill(track:WaitForChild("Fill") :: Frame)
		:set_label(row:WaitForChild("Amount") :: TextLabel, function(value)
			return `{value}%`
		end)
		:set_range(0, 100)
		:set_step(5)
		:set_value(group.Volume * 100)
		:build()

	-- The player hears it while they drag.
	volume:observe(function(value)
		group.Volume = value / 100
	end)
	-- One message for each drag, not for each pixel.
	volume.released:connect(function(value)
		save_remote:FireServer(name, value)
	end)
end

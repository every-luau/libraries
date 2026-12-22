--!strict
-- The sound of a world: music for the town and a tavern inside it, wind everywhere, footsteps that
-- change pitch, and a settings menu that sets the volume of each group.

local Players = game:GetService("Players")

local Audio = require("../src")

local TownMusic = Audio.new(1001):set_group("music"):set_loop(true):build()
local TavernMusic = Audio.new(1002):set_group("music"):set_loop(true):build()
local Wind = Audio.new({ 2001, 2002, 2003 }):set_group("ambience"):set_volume(0.4):set_loop(true):build()
local Step = Audio.new({ 3001, 3002, 3003 }):set_speed(0.9, 1.1):set_rolloff(4, 40):build()

Audio.zone(workspace.Zones.Town):set_sound(TownMusic):set_fade(3):build()
Audio.zone(workspace.Zones.Tavern):set_sound(TavernMusic):set_priority(1):set_fade(1):build()
Audio.zone():set_sound(Wind):build() -- everywhere, under the other ambience zones

-- A footstep each time the humanoid of a character lands a step, heard from its feet.
local function on_character(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart
	local last = 0
	humanoid.Running:Connect(function(speed)
		if speed > 1 and os.clock() - last > 0.35 then
			last = os.clock()
			Step:play_at(root)
		end
	end)
end

local player = Players.LocalPlayer
if player.Character then
	on_character(player.Character)
end
player.CharacterAdded:Connect(on_character)

-- The settings menu.
local function on_setting(group: string, volume: number)
	Audio.set_volume(group, volume)
end

on_setting("music", 0.6)
on_setting("ambience", 1)

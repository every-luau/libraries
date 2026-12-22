--!strict
-- Shakes for a fight: a hit on the player, explosions around, and the steps of a giant.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Shake = require("../src")

-- Stronger when the hit took more health.
local function follow_health(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	local health = humanoid.Health
	humanoid.HealthChanged:Connect(function(now)
		local lost = health - now
		health = now
		if lost > 0 then
			Shake.preset("hit"):play(math.clamp(lost / 30, 0.3, 1.5))
		end
	end)
end

local player = Players.LocalPlayer
player.CharacterAdded:Connect(follow_health)
if player.Character then
	follow_health(player.Character)
end

CollectionService:GetInstanceAddedSignal("Explosion"):Connect(function(part)
	Shake.preset("explosion"):play_at(part :: BasePart)
end)

-- Built once, played at each step.
local Step = Shake.new():set_rotation(1.5, 0, 1):set_frequency(6):set_fade_out(0.5):set_rolloff(15, 90):build()

CollectionService:GetInstanceAddedSignal("GiantFoot"):Connect(function(foot)
	(foot :: BasePart).Touched:Connect(function(ground)
		if ground.Name == "Ground" then
			Step:play_at(foot :: BasePart)
		end
	end)
end)

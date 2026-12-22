--!strict
-- Button prompts that follow what the player holds, on the client, and aim
-- assist for gamepad players, on the server.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Device = require("../src")

if RunService:IsClient() then
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Prompt") :: ScreenGui
	local key = gui:WaitForChild("Key") :: TextLabel
	local button = gui:WaitForChild("Button") :: ImageLabel
	local tap = gui:WaitForChild("Tap") :: TextButton

	Device.observe(function(info)
		key.Visible = info.input == "keyboard"
		button.Visible = info.input == "gamepad"
		tap.Visible = info.input == "touch"
		-- X on an Xbox gamepad, square on a PlayStation one
		if info.gamepad then
			button.Image = UserInputService:GetImageForKeyCode(Enum.KeyCode.ButtonX)
		end

		-- a bigger button on a phone, where fingers cover more
		tap.Size = if info.size == "small" then UDim2.fromOffset(96, 96) else UDim2.fromOffset(64, 64)
	end)
end

if RunService:IsServer() then
	Players.PlayerAdded:Connect(function(player)
		-- set as the player switches, disconnected when they leave
		Device.observe_player(player, function(info)
			player:SetAttribute("AimAssist", info.input == "gamepad")
		end)
	end)
end

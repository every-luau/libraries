--!strict
-- The friends menu: who plays now, a button to invite them, and the avatar of one of them.

local Players = game:GetService("Players")

local Friend = require("../src")

local player = Players.LocalPlayer
local menu = player:WaitForChild("PlayerGui"):WaitForChild("Friends")
local count = menu:WaitForChild("Count") :: TextLabel
local invite_button = menu:WaitForChild("Invite") :: TextButton

Friend.observe_count(player, function(here)
	count.Text = `{here} friends in this server`
end)

invite_button.Activated:Connect(function()
	Friend.invite()
		:set_message("bring your friends for more coins!")
		:set_data({ from = "menu" })
		:prompt(player)
		:catch(function(why)
			warn(why) -- this player cannot invite anyone
			return false
		end)
end)

-- A statue of a friend, another one each time. Nothing for those who have no friend.
local model, friend = Friend.create_random_character(player):await()
if model and friend then
	model.Name = friend.display_name
	model:PivotTo(CFrame.new(0, 5, -20))
	model.Parent = workspace
end

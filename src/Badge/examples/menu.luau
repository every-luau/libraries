--!strict
-- A badge menu on the client: every badge of the game with its icon, its rarity,
-- and the date the player got it, in two requests for the whole list.

local Players = game:GetService("Players")

local Badge = require("../src")

local BADGES = {
	Badge.new(2124567890), -- welcome
	Badge.new(2124567891), -- first win
	Badge.new(2124567892), -- secret room
}

local player = Players.LocalPlayer
local list = player:WaitForChild("PlayerGui"):WaitForChild("Badges"):WaitForChild("List")
local template = list:WaitForChild("Template") :: Frame

-- Owned badges with their dates, one request for up to 100 badges.
local owned = Badge.get_owned(player, BADGES):await()

for order, badge in BADGES do
	-- Each info is kept for a minute, so opening the menu again asks nothing.
	badge:get_info():after(function(info)
		local row = template:Clone()
		row.Name = info.name
		row.LayoutOrder = order
		row.Visible = true

		local icon = row:FindFirstChild("Icon") :: ImageLabel
		local title = row:FindFirstChild("Title") :: TextLabel
		local description = row:FindFirstChild("Description") :: TextLabel
		local rarity = row:FindFirstChild("Rarity") :: TextLabel
		local earned = row:FindFirstChild("Date") :: TextLabel

		icon.Image = info.icon
		title.Text = info.name
		description.Text = info.description
		rarity.Text = string.format("%.1f%% (%s), %d awarded", info.rarity * 100, info.difficulty, info.awarded)

		local date = owned[badge]
		earned.Text = if date then `earned {date:FormatLocalTime("LL", "en-us")}` else "not earned yet"

		row.Parent = list
	end):catch(warn)
end

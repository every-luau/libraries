--!strict
-- The build menu: a button for each item, and buttons to turn and place on a touch screen.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Placement = require("../src")
local make_area = require("./area")

local player = Players.LocalPlayer
local items = ReplicatedStorage:WaitForChild("Items")
local place_remote = ReplicatedStorage:WaitForChild("Place") :: RemoteEvent
local menu = player:WaitForChild("PlayerGui"):WaitForChild("Build")
local template = menu:WaitForChild("Item") :: TextButton
local controls = menu:WaitForChild("Controls") :: Frame

while not player:GetAttribute("Plot") do
	player:GetAttributeChangedSignal("Plot"):Wait()
end
local area = make_area(workspace:WaitForChild("Plots"):WaitForChild(player:GetAttribute("Plot") :: string))

local current: Placement.PlacementPreview? = nil

for _, item in items:GetChildren() do
	local button = template:Clone()
	button.Text = item.Name
	button.Visible = true
	button.Parent = menu
	button.Activated:Connect(function()
		local preview: Placement.PlacementPreview = area:start(item :: Model)
		preview:set_repeat(true)
		preview.confirmed:connect(function(spot)
			place_remote:FireServer(item.Name, spot)
		end)
		preview.ended:connect(function()
			-- another item may have taken its place already
			if current == preview then
				current = nil
				controls.Visible = false
			end
		end)
		current = preview
		controls.Visible = true
	end)
end

local function on_press(name: string, act: (preview: Placement.PlacementPreview) -> ())
	local button = controls:WaitForChild(name) :: TextButton
	button.Activated:Connect(function()
		if current then
			act(current)
		end
	end)
end
on_press("Turn", function(preview)
	preview:rotate()
end)
on_press("Place", function(preview)
	preview:confirm()
end)
on_press("Stop", function(preview)
	preview:cancel()
end)

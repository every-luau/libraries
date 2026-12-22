--!strict
-- The server decides: the client only sends a name and a spot.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local make_area = require("./area")

local items = ReplicatedStorage:WaitForChild("Items")
local place_remote = ReplicatedStorage:WaitForChild("Place") :: RemoteEvent
local remove_remote = ReplicatedStorage:WaitForChild("Remove") :: RemoteEvent

local areas: { [Player]: any } = {}

-- The first plot that has no owner. The client reads the attribute to make the same area.
local function claim(player: Player)
	for _, plot in workspace:WaitForChild("Plots"):GetChildren() do
		if not plot:GetAttribute("Owner") then
			plot:SetAttribute("Owner", player.UserId)
			areas[player] = make_area(plot)
			player:SetAttribute("Plot", plot.Name)
			return
		end
	end
end

Players.PlayerAdded:Connect(claim)
for _, player in Players:GetPlayers() do
	claim(player)
end

Players.PlayerRemoving:Connect(function(player)
	local area = areas[player]
	areas[player] = nil
	if area then
		area:get_container():ClearAllChildren()
		area:get_surface().Parent:SetAttribute("Owner", nil)
	end
end)

place_remote.OnServerEvent:Connect(function(player: Player, name: any, spot: any)
	local area = areas[player]
	local template = if type(name) == "string" then items:FindFirstChild(name) else nil
	if not area or not template then
		return
	end
	local model = template:Clone() :: Model
	-- A spot outside of the plot, off the grid or in a wall is refused here.
	if not area:place(model, spot) then
		model:Destroy()
	end
end)

remove_remote.OnServerEvent:Connect(function(player: Player, model: any)
	local area = areas[player]
	if area and typeof(model) == "Instance" and (model :: Instance):IsA("Model") then
		area:remove(model) -- false when it is not on this plot
	end
end)

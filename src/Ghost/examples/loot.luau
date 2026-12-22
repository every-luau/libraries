--!strict
-- loot.luau gives each player a chest of their own when a boss dies. The other
-- clients never receive it, so nobody sees or takes the loot of someone else.
-- The chest is opened with a ProximityPrompt the client makes, and the server
-- checks the distance, because what a client says cannot be trusted.

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Ghost = require(ReplicatedStorage.Packages.Ghost)

const REACH = 12 -- studs a player can open a chest from
const open_chest = ReplicatedStorage:WaitForChild("OpenChest") :: RemoteEvent

-- starts the client side: puts each chest in the world with its prompt
const function start_client()
	Ghost.observe("chest"):subscribe(function(brio)
		const chest = brio:get_value() :: Model

		const prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Open"
		prompt.MaxActivationDistance = REACH
		prompt.Parent = chest.PrimaryPart
		prompt.Triggered:Connect(function()
			open_chest:FireServer()
		end)

		chest.Parent = Ghost.get_folder()
	end)
end

-- starts the server side, and returns what to call when a boss dies at `position`
const function start_server(): (position: Vector3) -> ()
	open_chest.OnServerEvent:Connect(function(player: Player)
		const chest = Ghost.get(player, "chest") :: Model?
		const character = player.Character
		if chest == nil or character == nil then
			return
		end
		if (character:GetPivot().Position - chest:GetPivot().Position).Magnitude <= REACH then
			chest:Destroy() -- their client loses it too
			print(`{player.Name} opened their chest`)
		end
	end)

	return function(position: Vector3)
		for _, player in Players:GetPlayers() do
			if Ghost.get(player, "chest") == nil then
				const chest = (ReplicatedStorage :: any).Chest:Clone() :: Model
				chest:PivotTo(CFrame.new(position))
				Ghost.give(player, "chest", chest)
			end
		end
	end
end

if RunService:IsServer() then
	const drop_loot = start_server()
	const boss = workspace:WaitForChild("Boss") :: any
	boss.Humanoid.Died:Once(function()
		drop_loot(boss:GetPivot().Position)
	end)
else
	start_client()
end

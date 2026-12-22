--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const NAME = "EveryChat"

local event: RemoteEvent? = nil

const remote = {}

function remote.server(): RemoteEvent
	if event == nil then
		const made = Instance.new("RemoteEvent")
		made.Name = NAME
		made.Parent = ReplicatedStorage

		event = made
	end

	return event :: RemoteEvent
end

function remote.listen(callback: (...any) -> ())
	task.spawn(function()
		const found = if RunService:IsServer() then remote.server() else ReplicatedStorage:WaitForChild(NAME)
		;(found :: RemoteEvent).OnClientEvent:Connect(callback)
	end)
end

return remote

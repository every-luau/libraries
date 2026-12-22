--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Ratelimit = require(script.Parent.Parent.Ratelimit)

const NAME = "EveryTransaction"

const REQUESTS = 30
const INTERVAL = 10

const remote = {}

local event: RemoteEvent? = nil
const topics: { [string]: (...any) -> () } = {}

function remote.on_client(topic: string, callback: (...any) -> ())
	topics[topic] = callback
end

function remote.on_server(topic: string, callback: (player: Player, ...any) -> ())
	topics[topic] = callback :: any
end

function remote.tell(player: Player, topic: string, ...: any)
	if event and player.Parent == Players then
		event:FireClient(player, topic, ...)
	end
end

function remote.ask(topic: string, ...: any)
	const args = table.pack(...)
	task.spawn(function()
		const found = event or ReplicatedStorage:WaitForChild(NAME) :: RemoteEvent
		found:FireServer(topic, table.unpack(args, 1, args.n))
	end)
end

function remote.start()
	if RunService:IsServer() then
		const made = Instance.new("RemoteEvent")
		made.Name = NAME
		made.Parent = ReplicatedStorage

		event = made

		const allow = Ratelimit.new(REQUESTS, INTERVAL)
		made.OnServerEvent:Connect(function(player: Player, topic: any, ...: any)
			const callback = if type(topic) == "string" then topics[topic] else nil
			if callback and allow(player) then
				callback(player, ...)
			end
		end)
	else
		task.spawn(function()
			const found = ReplicatedStorage:WaitForChild(NAME) :: RemoteEvent
			event = found
			found.OnClientEvent:Connect(function(topic: string, ...: any)
				const callback = topics[topic]
				if callback then
					callback(...)
				end
			end)
		end)
	end
end

return remote

--!strict

const topics: { [string]: { (packet: any) -> () } } = {}

local failures = 0

const function attempt()
	if failures > 0 then
		failures -= 1
		error("mock MessagingService: this request failed on purpose", 0)
	end
end

const mock = {}

mock.MessagingService = {
	SubscribeAsync = function(_: any, topic: string, callback: (packet: any) -> ()): any
		attempt()
		const listeners = topics[topic] or {}

		topics[topic] = listeners
		table.insert(listeners, callback)

		return {
			Disconnect = function()
				const index = table.find(listeners, callback)
				if index then
					table.remove(listeners, index)
				end
			end,
		}
	end,
	PublishAsync = function(_: any, topic: string, data: any)
		attempt()
		for _, callback in table.clone(topics[topic] or {}) do
			task.spawn(callback, { Data = data, Sent = os.time() })
		end
	end,
}

function mock.count(topic: string): number
	return #(topics[topic] or {})
end

function mock.fail(count: number)
	failures = count
end

function mock.clear()
	table.clear(topics)
	failures = 0
end

return mock

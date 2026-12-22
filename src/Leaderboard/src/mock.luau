--!strict

const stores: { [string]: { [string]: any } } = {}
const topics: { [string]: { (message: any) -> () } } = {}

local failures = 0
local conflicts = 0
local between: ((value: any) -> any)? = nil

const function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const result = {}
	for key, inner in value do
		result[copy(key)] = copy(inner)
	end

	return result
end

const function attempt()
	if failures > 0 then
		failures -= 1
		error("mock DataStore: this request failed on purpose", 0)
	end
end

const function store_of(name: string, scope: string): { [string]: any }
	const id = `{name}/{scope}`
	local entries = stores[id]

	if not entries then
		entries = {}
		stores[id] = entries
	end

	return entries
end

const function new_store(name: string, scope: string): any
	const entries = store_of(name, scope)
	const store = {}

	function store.GetAsync(_: any, key: string): any
		attempt()
		return copy(entries[key])
	end

	function store.UpdateAsync(_: any, key: string, transform: (any, any) -> any): any
		attempt()

		if conflicts > 0 then
			conflicts -= 1
			transform(copy(entries[key]), nil)

			if between then
				entries[key] = copy(between(copy(entries[key])))
			end
		end

		const new = transform(copy(entries[key]), nil)
		if new == nil then
			return nil
		end

		entries[key] = copy(new)
		return copy(new)
	end

	function store.RemoveAsync(_: any, key: string): any
		attempt()
		const old = entries[key]
		entries[key] = nil

		return old
	end

	return store
end

const mock = {}

mock.DataStoreService = {
	GetDataStore = function(_: any, name: string, scope: string?): any
		return new_store(name, scope or "global")
	end,
	GetRequestBudgetForRequestType = function(): number
		return 1000
	end,
}

mock.MessagingService = {
	SubscribeAsync = function(_: any, topic: string, callback: (message: any) -> ()): any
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
		for _, callback in table.clone(topics[topic] or {}) do
			task.spawn(callback, { Data = copy(data), Sent = os.time() })
		end
	end,
}

function mock.read(scope: string, key: string): any
	return copy(store_of("Leaderboards", scope)[key])
end

function mock.write(scope: string, key: string, value: any)
	store_of("Leaderboards", scope)[key] = copy(value)
end

function mock.fail(count: number)
	failures = count
end

function mock.conflict(count: number, change: ((value: any) -> any)?)
	conflicts = count
	between = change
end

function mock.clear()
	table.clear(stores)
	failures = 0
	conflicts = 0
	between = nil
end

return mock

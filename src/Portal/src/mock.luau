--!strict

type Item = {
	value: any,
	expires: number,
	sort_key: number,
}

const maps: { [string]: { [string]: Item } } = {}
local failures = 0

const function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const result = {}
	for key, inner in value do
		result[key] = copy(inner)
	end

	return result
end

const function now(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

const function attempt()
	if failures > 0 then
		failures -= 1
		error("mock MemoryStoreService: this request failed on purpose", 0)
	end
end

const function is_before(key_a: string, sort_a: number, key_b: string, sort_b: number): boolean
	if sort_a ~= sort_b then
		return sort_a < sort_b
	end

	return key_a < key_b
end

const mock = {}

function mock.GetSortedMap(_: any, name: string): any
	const items = maps[name] or {}
	maps[name] = items

	const map = {}

	function map.GetAsync(_: any, key: string): (any, number?)
		attempt()
		const item = items[key]

		if item == nil or item.expires <= now() then
			return nil, nil
		end

		return copy(item.value), item.sort_key
	end

	function map.SetAsync(_: any, key: string, value: any, expiration: number, sort_key: number): boolean
		attempt()
		const replaced = items[key] ~= nil
		items[key] = { value = copy(value), expires = now() + expiration, sort_key = sort_key }

		return replaced
	end

	function map.RemoveAsync(_: any, key: string)
		attempt()
		items[key] = nil
	end

	function map.GetRangeAsync(_: any, _direction: any, count: number, lower: any?): { any }
		attempt()
		const list = {}

		for key, item in items do
			const past = lower == nil or is_before(lower.key, lower.sortKey, key, item.sort_key)
			if item.expires > now() and past then
				table.insert(list, { key = key, value = copy(item.value), sortKey = item.sort_key })
			end
		end

		table.sort(list, function(a, b)
			return is_before(a.key, a.sortKey, b.key, b.sortKey)
		end)

		return table.move(list, 1, math.min(count, #list), 1, {})
	end

	return map
end

function mock.fail(count: number)
	failures = count
end

function mock.clear()
	failures = 0
	for _, items in maps do
		table.clear(items)
	end
end

return mock

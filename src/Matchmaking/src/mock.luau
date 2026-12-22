--!strict

const clock = require("./clock")

type Item = { value: any, expires: number, sort_key: any }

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

export type Mock = {
	GetHashMap: (self: Mock, name: string) -> any,
	GetSortedMap: (self: Mock, name: string) -> any,
	fail: (self: Mock, count: number) -> (),
}

const function new(): Mock
	const structures: { [string]: { [string]: Item } } = {}
	local failures = 0

	const function attempt()
		if failures > 0 then
			failures -= 1
			error("mock MemoryStoreService: this request failed on purpose", 0)
		end
	end

	const function items_of(name: string): { [string]: Item }
		const items = structures[name] or {}
		structures[name] = items

		return items
	end

	const function live(items: { [string]: Item }, key: string): Item?
		const item = items[key]
		if item and item.expires <= clock.now() then
			items[key] = nil
			return nil
		end

		return item
	end

	const function hash_map(name: string): any
		const items = items_of("hash/" .. name)
		return {
			GetAsync = function(_: any, key: string): any
				attempt()
				const item = live(items, key)

				return if item then copy(item.value) else nil
			end,
			SetAsync = function(_: any, key: string, value: any, expiration: number): boolean
				attempt()
				items[key] = { value = copy(value), expires = clock.now() + expiration, sort_key = nil }

				return true
			end,
			UpdateAsync = function(_: any, key: string, transform: (any) -> any, expiration: number): any
				attempt()
				const item = live(items, key)
				const result = transform(if item then copy(item.value) else nil)

				if result == nil then
					return nil
				end

				items[key] = { value = copy(result), expires = clock.now() + expiration, sort_key = nil }
				return copy(result)
			end,
			RemoveAsync = function(_: any, key: string)
				attempt()
				items[key] = nil
			end,
		}
	end

	const function before(a: any, b: any): boolean
		if a.sort_key ~= b.sort_key then
			if type(a.sort_key) ~= type(b.sort_key) then
				return type(a.sort_key) == "number"
			end

			return a.sort_key < b.sort_key
		end

		return a.key < b.key
	end

	const function sorted_map(name: string): any
		const items = items_of("sorted/" .. name)
		return {
			GetAsync = function(_: any, key: string): (any, any)
				attempt()
				const item = live(items, key)

				if item then
					return copy(item.value), item.sort_key
				end

				return nil, nil
			end,
			SetAsync = function(_: any, key: string, value: any, expiration: number, sort_key: any): boolean
				attempt()
				items[key] = { value = copy(value), expires = clock.now() + expiration, sort_key = sort_key }

				return true
			end,
			UpdateAsync = function(_: any, key: string, transform: (any, any) -> (any, any), expiration: number): (any, any)
				attempt()
				const item = live(items, key)
				const value, sort_key = transform(if item then copy(item.value) else nil, if item then item.sort_key else nil)

				if value == nil then
					return nil, nil
				end

				items[key] = { value = copy(value), expires = clock.now() + expiration, sort_key = sort_key }
				return copy(value), sort_key
			end,
			RemoveAsync = function(_: any, key: string)
				attempt()
				items[key] = nil
			end,
			GetRangeAsync = function(_: any, direction: any, count: number, lower: any?, upper: any?): { any }
				attempt()
				const list = {}

				for key in table.clone(items) do
					const item = live(items, key)
					if item then
						table.insert(list, { key = key, value = copy(item.value), sort_key = item.sort_key })
					end
				end

				assert(direction == Enum.SortDirection.Ascending, "mock MemoryStoreService: only ascending ranges")
				table.sort(list, before)

				const result = {}
				for _, entry in list do
					const bound = { key = entry.key, sort_key = entry.sort_key }
					const after_lower = lower == nil or before({ key = lower.key, sort_key = lower.sortKey }, bound)
					const before_upper = upper == nil or before(bound, { key = upper.key, sort_key = upper.sortKey })

					if after_lower and before_upper then
						table.insert(result, { key = entry.key, value = entry.value, sortKey = entry.sort_key })

						if #result >= count then
							break
						end
					end
				end

				return result
			end,
		}
	end

	const self = {}
	function self.GetHashMap(_: any, name: string): any
		return hash_map(name)
	end

	function self.GetSortedMap(_: any, name: string): any
		return sorted_map(name)
	end

	function self.fail(_: any, count: number)
		failures = count
	end

	return self :: any
end

return table.freeze({
	new = new,
	shared = new(),
})

--!strict
--!optimize 2

const repr = require("./repr")
const weak = require("./weak")

--[=[
	@within Table
	@type Entry<K, V> { key: K, value: V }

	a key and its value, as [Table.entries] gives them
]=]
export type Entry<K, V> = { key: K, value: V }

--[=[
	@within Table
	@interface ReprOptions
	.pretty boolean? -- one entry per line, true by default
	.indent string? -- what each level is indented with, 4 spaces by default
	.sort_keys boolean? -- sorts dictionary keys, numbers then strings, true by default
	.depth number? -- how deep to go before writing `{...}`, no limit by default

	how [Table.repr] writes a value
]=]
export type ReprOptions = repr.Options

--[=[
	@within Table
	@type WeakMode "keys" | "values" | "both"

	what a weak table lets the garbage collector take, see [Table.weak]
]=]
export type WeakMode = weak.Mode

local default_random: Random? = nil

const function random_of(random: Random?): Random
	if random then
		return random
	end

	if not default_random then
		default_random = Random.new()
	end

	return default_random :: Random
end

const function copy_deep(value: any, copies: { [any]: any }): any
	if type(value) ~= "table" then
		return value
	end

	const existing = copies[value]
	if existing then
		return existing
	end

	const result = table.clone(value)
	copies[value] = result

	for key, item in value do
		if type(item) == "table" then
			result[key] = copy_deep(item, copies)
		end
	end

	return result
end

const function equals(a: any, b: any, deep: boolean, seen: { [any]: { [any]: true } }): boolean
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" then
		return false
	end

	const pairs_of_a = seen[a]
	if pairs_of_a and pairs_of_a[b] then
		return true
	end

	if deep then
		seen[a] = pairs_of_a or {}
		seen[a][b] = true
	end

	for key, value in a do
		const other = b[key]
		if other == nil or (value ~= other and not (deep and equals(value, other, true, seen))) then
			return false
		end
	end

	for key in b do
		if a[key] == nil then
			return false
		end
	end

	return true
end

const function fill(data: { [any]: any }, template: { [any]: any })
	for key, default in template do
		const value = data[key]
		if value == nil then
			data[key] = copy_deep(default, {})
		elseif type(value) == "table" and type(default) == "table" then
			fill(value, default)
		end
	end
end

const function match(data: { [any]: any }, template: { [any]: any })
	for key, value in data do
		const default = template[key]
		if default == nil then
			data[key] = nil
		elseif type(value) ~= type(default) then
			data[key] = copy_deep(default, {})
		elseif type(value) == "table" then
			match(value, default)
		end
	end

	for key, default in template do
		if data[key] == nil then
			data[key] = copy_deep(default, {})
		end
	end
end

const function is_array(t: { [any]: any }): boolean
	const length = #t
	local count = 0

	for _ in t do
		count += 1

		if count > length then
			return false
		end
	end

	if count ~= length then
		return false
	end

	for index = 1, length do
		if t[index] == nil then
			return false
		end
	end

	return true
end

const function flatten_into(result: { any }, array: { any }, depth: number)
	for _, value in array do
		if type(value) == "table" and depth > 0 then
			flatten_into(result, value, depth - 1)
		else
			table.insert(result, value)
		end
	end
end

const function check_table(value: any, name: string, level: number)
	if type(value) ~= "table" then
		error(`Table.{name} needs a table, got {typeof(value)}`, level + 1)
	end
end

const Table = {}

--[=[
	@within Table
	@function copy
	@param t T
	@param deep boolean?
	@return T

	returns a copy of `t`. a deep copy copies the tables inside it too, and
	handles tables that hold themselves. metatables are kept, and the copy is
	never frozen

	```lua
	local data = { coins = 10, items = { "sword" } }

	local shallow = Table.copy(data)
	print(shallow.items == data.items) --> true

	local deep = Table.copy(data, true)
	print(deep.items == data.items) --> false
	```
]=]
function Table.copy<T>(t: T, deep: boolean?): T
	if type(t) ~= "table" then
		return t :: any
	elseif deep then
		return copy_deep(t, {})
	end

	return table.clone(t :: any) :: any
end

--[=[
	@within Table
	@function equals
	@param a any
	@param b any
	@param deep boolean?
	@return boolean

	returns whether `a` and `b` have the same keys and values. a shallow
	comparison compares the values with `==`, a deep one compares the tables
	inside them the same way

	```lua
	print(Table.equals({ a = 1 }, { a = 1 })) --> true
	print(Table.equals({ a = {} }, { a = {} })) --> false
	print(Table.equals({ a = {} }, { a = {} }, true)) --> true
	```
]=]
function Table.equals(a: any, b: any, deep: boolean?): boolean
	return equals(a, b, deep == true, {})
end

--[=[
	@within Table
	@function deep_freeze
	@param t T
	@return T

	freezes `t` and every table inside it with `table.freeze`, so none of them
	can change, and returns `t`. tables already frozen are skipped

	```lua
	local config = Table.deep_freeze({ speeds = { walk = 16 } })
	config.speeds.walk = 20 -- errors
	```
]=]
function Table.deep_freeze<T>(t: T): T
	check_table(t, "deep_freeze", 2)

	const visited: { [any]: true } = {}
	const function freeze(value: { [any]: any })
		if visited[value] then
			return
		end

		visited[value] = true
		for _, item in value do
			if type(item) == "table" then
				freeze(item)
			end
		end

		if not table.isfrozen(value) then
			table.freeze(value)
		end
	end

	freeze(t :: any)
	return t
end

--[=[
	@within Table
	@function reconcile
	@param data D
	@param template T
	@return D & T

	returns a deep copy of `data` with every key of `template` it lacks, taken
	from the template, and goes into the tables both have. keys that only `data`
	has are kept, so it fits saved player data when the template gains keys

	```lua
	local template = { coins = 0, settings = { music = true, sfx = true } }
	local saved = { coins = 50, settings = { music = false }, pet = "cat" }

	print(Table.reconcile(saved, template))
	--> { coins = 50, pet = "cat", settings = { music = false, sfx = true } }
	```
]=]
function Table.reconcile<D, T>(data: D, template: T): D & T
	check_table(data, "reconcile", 2)
	check_table(template, "reconcile", 2)

	const result = copy_deep(data, {})
	fill(result, template :: any)

	return result
end

--[=[
	@within Table
	@function sync
	@param data any
	@param template T
	@return T

	returns a deep copy of `data` shaped exactly like `template`: keys the
	template lacks are removed, keys it has are added, and a value of another
	type than in the template is replaced by the template one

	```lua
	local template = { kills = 0, deaths = 0 }
	print(Table.sync({ kills = 10, deaths = "?", old = true }, template))
	--> { deaths = 0, kills = 10 }
	```

	:::caution
	it removes data, so use [Table.reconcile] for saved player data, where a key
	missing from the template may still be needed
	:::
]=]
function Table.sync<T>(data: any, template: T): T
	check_table(data, "sync", 2)
	check_table(template, "sync", 2)

	const result = copy_deep(data, {})
	match(result, template :: any)

	return result
end

--[=[
	@within Table
	@function is_array
	@param t { [any]: any }
	@return boolean

	returns whether the keys of `t` are exactly 1 to its length, with no holes.
	an empty table is an array

	```lua
	print(Table.is_array({ "a", "b" })) --> true
	print(Table.is_array({ "a", name = "b" })) --> false
	print(Table.is_array({})) --> true
	```
]=]
function Table.is_array(t: { [any]: any }): boolean
	return is_array(t)
end

--[=[
	@within Table
	@function is_empty
	@param t { [any]: any }
	@return boolean

	returns whether `t` has no keys at all, array or dictionary
]=]
function Table.is_empty(t: { [any]: any }): boolean
	return next(t) == nil
end

--[=[
	@within Table
	@function count
	@param t { [K]: V }
	@param predicate ((value: V, key: K) -> boolean)?
	@return number

	returns how many keys `t` has, where `#` only counts the array part, or how
	many of its values `predicate` returns true for

	```lua
	local scores = { alice = 12, bob = 30, carl = 7 }
	print(Table.count(scores)) --> 3
	print(Table.count(scores, function(score)
		return score >= 10
	end)) --> 2
	```
]=]
function Table.count<K, V>(t: { [K]: V }, predicate: ((value: V, key: K) -> boolean)?): number
	local count = 0
	for key, value in t do
		if predicate == nil or predicate(value, key) then
			count += 1
		end
	end

	return count
end

--[=[
	@within Table
	@function keys
	@param t { [K]: V }
	@return { K }

	returns the keys of `t` in an array, in no set order. sort it with
	[Table.sort] when the order matters
]=]
function Table.keys<K, V>(t: { [K]: V }): { K }
	const keys = {}
	for key in t do
		table.insert(keys, key)
	end

	return keys
end

--[=[
	@within Table
	@function values
	@param t { [K]: V }
	@return { V }

	returns the values of `t` in an array, in no set order
]=]
function Table.values<K, V>(t: { [K]: V }): { V }
	const values = {}
	for _, value in t do
		table.insert(values, value)
	end

	return values
end

--[=[
	@within Table
	@function entries
	@param t { [K]: V }
	@return { Entry<K, V> }

	returns every key and value of `t` as `{ key, value }` in an array, in no
	set order. sort it with [Table.sort] to go through a dictionary in order

	```lua
	local scores = { alice = 12, bob = 30, carl = 7 }

	local ranking = Table.sort(Table.entries(scores), function(a, b)
		return a.value > b.value
	end)

	for place, entry in ranking do
		print(place, entry.key, entry.value) --> 1 bob 30, 2 alice 12, 3 carl 7
	end
	```
]=]
function Table.entries<K, V>(t: { [K]: V }): { Entry<K, V> }
	const entries: { Entry<K, V> } = {}
	for key, value in t do
		table.insert(entries, { key = key, value = value })
	end

	return entries
end

--[=[
	@within Table
	@function map
	@param t { [K]: V }
	@param transform (value: V, key: K) -> M
	@return { [K]: M }

	returns a table with the same keys as `t`, each holding what `transform`
	returns for its value

	```lua
	print(Table.map({ 1, 2, 3 }, function(value)
		return value * 2
	end)) --> { 2, 4, 6 }

	print(Table.map({ alice = 12 }, function(score, name)
		return `{name}: {score}`
	end)) --> { alice = "alice: 12" }
	```
]=]
function Table.map<K, V, M>(t: { [K]: V }, transform: (value: V, key: K) -> M): { [K]: M }
	const result = {}
	for key, value in t do
		result[key] = transform(value, key)
	end

	return result
end

--[=[
	@within Table
	@function filter
	@param t { [K]: V }
	@param predicate (value: V, key: K) -> boolean
	@return { [K]: V }

	returns the values of `t` that `predicate` returns true for. an array comes
	back as an array without holes, in the same order, and a dictionary keeps its
	keys, see [Table.is_array]

	```lua
	print(Table.filter({ 5, 12, 30 }, function(value)
		return value > 10
	end)) --> { 12, 30 }

	print(Table.filter({ alice = 12, carl = 7 }, function(score)
		return score > 10
	end)) --> { alice = 12 }
	```
]=]
function Table.filter<K, V>(t: { [K]: V }, predicate: (value: V, key: K) -> boolean): { [K]: V }
	const result: { [any]: V } = {}

	if is_array(t) then
		for index, value in t :: any do
			if predicate(value, index) then
				table.insert(result, value)
			end
		end
	else
		for key, value in t do
			if predicate(value, key) then
				result[key] = value
			end
		end
	end

	return result
end

--[=[
	@within Table
	@function reduce
	@param t { [K]: V }
	@param reducer (accumulator: R, value: V, key: K) -> R
	@param initial R
	@return R

	returns what `reducer` gives once it went through every value of `t`, in
	order for an array, starting from `initial`

	```lua
	local total = Table.reduce({ 10, 20, 30 }, function(sum, value)
		return sum + value
	end, 0)
	print(total) --> 60
	```
]=]
function Table.reduce<K, V, R>(t: { [K]: V }, reducer: (accumulator: R, value: V, key: K) -> R, initial: R): R
	local result = initial
	for key, value in t do
		result = reducer(result, value, key)
	end

	return result
end

--[=[
	@within Table
	@function find
	@param t { [K]: V }
	@param predicate (value: V, key: K) -> boolean
	@return (V?, K?)

	returns the first value of `t` that `predicate` returns true for, and its
	key, or nil. an array is searched in order, a dictionary in no set order

	```lua
	local players = { { name = "Bob", age = 20 }, { name = "Jill", age = 30 } }

	local jill, index = Table.find(players, function(player)
		return player.name == "Jill"
	end)

	print(index) --> 2
	```
]=]
function Table.find<K, V>(t: { [K]: V }, predicate: (value: V, key: K) -> boolean): (V?, K?)
	for key, value in t do
		if predicate(value, key) then
			return value, key
		end
	end

	return nil, nil
end

--[=[
	@within Table
	@function every
	@param t { [K]: V }
	@param predicate (value: V, key: K) -> boolean
	@return boolean

	returns whether `predicate` returns true for every value of `t`, which is
	true for an empty table
]=]
function Table.every<K, V>(t: { [K]: V }, predicate: (value: V, key: K) -> boolean): boolean
	for key, value in t do
		if not predicate(value, key) then
			return false
		end
	end

	return true
end

--[=[
	@within Table
	@function some
	@param t { [K]: V }
	@param predicate (value: V, key: K) -> boolean
	@return boolean

	returns whether `predicate` returns true for at least one value of `t`
]=]
function Table.some<K, V>(t: { [K]: V }, predicate: (value: V, key: K) -> boolean): boolean
	for key, value in t do
		if predicate(value, key) then
			return true
		end
	end

	return false
end

--[=[
	@within Table
	@function merge
	@param ... { [any]: any }
	@return { [any]: any }

	returns a table with the keys and values of every table given, where a later
	table wins over an earlier one

	```lua
	local defaults = { volume = 1, music = true }
	print(Table.merge(defaults, { volume = 0.5 })) --> { music = true, volume = 0.5 }
	```
]=]
function Table.merge(...: { [any]: any }): { [any]: any }
	const result = {}
	for _, t in { ... } do
		for key, value in t do
			result[key] = value
		end
	end

	return result
end

--[=[
	@within Table
	@function difference
	@param a { [K]: V }
	@param b { [K]: V }
	@return { [K]: V }

	returns the keys of `a` whose value `b` lacks or holds differently, with the
	value `a` has. tables inside are compared deeply, like with [Table.equals]

	```lua
	local before = { coins = 10, level = 2, items = { "sword" } }
	local after = { coins = 25, level = 2, items = { "sword" } }

	print(Table.difference(after, before)) --> { coins = 25 }
	```
]=]
function Table.difference<K, V>(a: { [K]: V }, b: { [K]: V }): { [K]: V }
	const result = {}
	for key, value in a do
		if not equals(value, b[key], true, {}) then
			result[key] = value
		end
	end

	return result
end

--[=[
	@within Table
	@function extend
	@param array { T }
	@param ... { T }
	@return { T }

	returns an array with the values of `array`, then those of every other array
	given

	```lua
	print(Table.extend({ 1, 2 }, { 3 }, { 4, 5 })) --> { 1, 2, 3, 4, 5 }
	```
]=]
function Table.extend<T>(array: { T }, ...: { T }): { T }
	const result = table.clone(array)
	for _, other in { ... } do
		table.move(other, 1, #other, #result + 1, result)
	end

	return result
end

--[=[
	@within Table
	@function slice
	@param array { T }
	@param first number?
	@param last number?
	@return { T }

	returns the values of `array` from index `first` to index `last`, both
	included. they default to the first and the last index, and a negative one
	counts from the end, so -1 is the last value

	```lua
	local letters = { "a", "b", "c", "d", "e" }
	print(Table.slice(letters, 2, 3)) --> { "b", "c" }
	print(Table.slice(letters, 1, 3)) --> { "a", "b", "c" }, the first three
	print(Table.slice(letters, -2)) --> { "d", "e" }, the last two
	```
]=]
function Table.slice<T>(array: { T }, first: number?, last: number?): { T }
	const length = #array
	local from = first or 1
	local to = last or length

	if from < 0 then
		from = length + from + 1
	end

	if to < 0 then
		to = length + to + 1
	end

	from = math.max(from, 1)
	to = math.min(to, length)

	if from > to then
		return {}
	end

	return table.move(array, from, to, 1, table.create(to - from + 1))
end

--[=[
	@within Table
	@function reverse
	@param array { T }
	@return { T }

	returns the values of `array` from last to first
]=]
function Table.reverse<T>(array: { T }): { T }
	const length = #array
	const result = table.create(length)

	for index = 1, length do
		result[index] = array[length - index + 1]
	end

	return result
end

--[=[
	@within Table
	@function sort
	@param array { T }
	@param compare ((a: T, b: T) -> boolean)?
	@return { T }

	returns a sorted copy of `array`, where `table.sort` sorts the array itself.
	`compare` returns whether `a` goes before `b`, and defaults to `<`

	```lua
	print(Table.sort({ 3, 1, 2 })) --> { 1, 2, 3 }
	print(Table.sort({ 3, 1, 2 }, function(a, b)
		return a > b
	end)) --> { 3, 2, 1 }
	```
]=]
function Table.sort<T>(array: { T }, compare: ((a: T, b: T) -> boolean)?): { T }
	const result = table.clone(array)
	table.sort(result, compare)

	return result
end

--[=[
	@within Table
	@function shuffle
	@param array { T }
	@param random Random?
	@return { T }

	returns the values of `array` in a random order. give a `Random` with a seed
	to get the same order every time, like on every server with `Clock.period`

	```lua
	print(Table.shuffle({ 1, 2, 3, 4, 5 })) --> { 4, 1, 5, 3, 2 }

	-- the same order on every server, changing every hour
	local maps = Table.shuffle(MAPS, Random.new(Clock.period(Clock.HOUR)))
	```
]=]
function Table.shuffle<T>(array: { T }, random: Random?): { T }
	const generator = random_of(random)
	const result = table.clone(array)

	for index = #result, 2, -1 do
		const other = generator:NextInteger(1, index)
		result[index], result[other] = result[other], result[index]
	end

	return result
end

--[=[
	@within Table
	@function sample
	@param array { T }
	@param count number
	@param random Random?
	@return { T }

	returns `count` values of `array` picked at random, each index at most once,
	or every value in a random order when `count` is more than the array holds

	```lua
	-- three different rewards
	local rewards = Table.sample(REWARDS, 3)
	```
]=]
function Table.sample<T>(array: { T }, count: number, random: Random?): { T }
	const generator = random_of(random)
	const length = #array
	const size = math.clamp(math.floor(count), 0, length)

	const pool = table.clone(array)
	for index = 1, size do
		const other = generator:NextInteger(index, length)
		pool[index], pool[other] = pool[other], pool[index]
	end

	return table.move(pool, 1, size, 1, table.create(size))
end

--[=[
	@within Table
	@function choice
	@param array { T }
	@param random Random?
	@return T?

	returns one value of `array` picked at random, or nil when it is empty

	```lua
	local map = Table.choice({ "Desert", "Forest", "City" })
	```
]=]
function Table.choice<T>(array: { T }, random: Random?): T?
	const length = #array
	if length == 0 then
		return nil
	end

	return array[random_of(random):NextInteger(1, length)]
end

--[=[
	@within Table
	@function flatten
	@param array { any }
	@param depth number?
	@return { any }

	returns the values of `array` with the tables inside it opened into it,
	`depth` levels deep, 1 by default

	```lua
	print(Table.flatten({ 1, { 2, 3 }, { 4, { 5 } } })) --> { 1, 2, 3, 4, { 5 } }
	print(Table.flatten({ 1, { 2, 3 }, { 4, { 5 } } }, math.huge)) --> { 1, 2, 3, 4, 5 }
	```
]=]
function Table.flatten(array: { any }, depth: number?): { any }
	const result = {}
	flatten_into(result, array, depth or 1)

	return result
end

--[=[
	@within Table
	@function flat_map
	@param array { T }
	@param transform (value: T, index: number) -> { M } | M
	@return { M }

	maps `array` with `transform`, then opens the arrays it returned into the
	result, one level deep

	```lua
	print(Table.flat_map({ 1, 2 }, function(value)
		return { value, value * 10 }
	end)) --> { 1, 10, 2, 20 }
	```
]=]
function Table.flat_map<T, M>(array: { T }, transform: (value: T, index: number) -> { M } | M): { M }
	const result = {}
	for index, value in array do
		const mapped = transform(value, index)
		if type(mapped) == "table" then
			table.move(mapped :: { any }, 1, #(mapped :: { any }), #result + 1, result)
		else
			table.insert(result, mapped)
		end
	end

	return result :: any
end

--[=[
	@within Table
	@function zip
	@param ... { any }
	@return { { any } }

	returns the values at each index of every array given, together, as long as
	the shortest array

	```lua
	local names = { "alice", "bob" }
	local scores = { 12, 30 }

	for _, pair in Table.zip(names, scores) do
		print(pair[1], pair[2]) --> alice 12, bob 30
	end
	```
]=]
function Table.zip(...: { any }): { { any } }
	const arrays = { ... }
	if #arrays == 0 then
		return {}
	end

	local length = math.huge
	for _, array in arrays do
		length = math.min(length, #array)
	end

	const result: { { any } } = {}
	for index = 1, length do
		const row: { any } = {}
		for position, array in arrays do
			row[position] = array[index]
		end

		result[index] = row
	end

	return result
end

--[=[
	@within Table
	@function to_set
	@param array { T }
	@return { [T]: true }

	returns a table with each value of `array` as a key set to true, to check
	whether it holds a value without going through it

	```lua
	local admins = Table.to_set({ 123, 456 })
	local id = player.UserId

	if admins[id] then
		print("admin")
	end
	```
]=]
function Table.to_set<T>(array: { T }): { [T]: true }
	const set: { [T]: true } = {}
	for _, value in array do
		set[value] = true
	end

	return set
end

--[=[
	@within Table
	@function unique
	@param array { T }
	@return { T }

	returns the values of `array` without the repeated ones, in the order they
	first appear

	```lua
	print(Table.unique({ "a", "b", "a", "c", "b" })) --> { "a", "b", "c" }
	```
]=]
function Table.unique<T>(array: { T }): { T }
	const seen: { [T]: true } = {}
	const result = {}

	for _, value in array do
		if not seen[value] then
			seen[value] = true
			table.insert(result, value)
		end
	end

	return result
end

--[=[
	@within Table
	@function group_by
	@param array { T }
	@param key_of (value: T, index: number) -> K
	@return { [K]: { T } }

	returns the values of `array` in arrays, under the key `key_of` gives for
	each, in the order they come

	```lua
	local players = { { name = "a", team = "red" }, { name = "b", team = "blue" }, { name = "c", team = "red" } }

	local teams = Table.group_by(players, function(player)
		return player.team
	end)

	print(#teams.red) --> 2
	```
]=]
function Table.group_by<T, K>(array: { T }, key_of: (value: T, index: number) -> K): { [K]: { T } }
	const groups: { [K]: { T } } = {}
	for index, value in array do
		const key = key_of(value, index)
		const group = groups[key]

		if group then
			table.insert(group, value)
		else
			groups[key] = { value }
		end
	end

	return groups
end

--[=[
	@within Table
	@function swap_remove
	@param array { T }
	@param index number
	@return T?

	removes the value at `index` from `array` by moving the last value in its
	place, and returns it, or nil when there is none. it takes the same time
	whatever the length, where `table.remove` moves every value after `index`,
	but the order of the array changes

	```lua
	local letters = { "a", "b", "c", "d" }
	Table.swap_remove(letters, 2)
	print(letters) --> { "a", "d", "c" }
	```
]=]
function Table.swap_remove<T>(array: { T }, index: number): T?
	const length = #array
	if index < 1 or index > length then
		return nil
	end

	const value = array[index]
	array[index] = array[length]
	array[length] = nil

	return value
end

--[=[
	@within Table
	@function swap_remove_value
	@param array { T }
	@param value T
	@return number?

	removes the first `value` from `array` like [Table.swap_remove], and returns
	the index it was at, or nil when the array lacks it
]=]
function Table.swap_remove_value<T>(array: { T }, value: T): number?
	const index = table.find(array, value)
	if index then
		Table.swap_remove(array, index)
	end

	return index
end

--[=[
	@within Table
	@function remove_if
	@param array { T }
	@param predicate (value: T, index: number) -> boolean
	@return number

	removes from `array` every value `predicate` returns true for, keeping the
	order of the rest, and returns how many were removed. it goes through the
	array once, so it is safe where removing in a loop is not

	```lua
	local bullets = { a, b, c }
	Table.remove_if(bullets, function(bullet)
		return bullet.dead
	end)
	```
]=]
function Table.remove_if<T>(array: { T }, predicate: (value: T, index: number) -> boolean): number
	const length = #array
	local kept = 0

	for index = 1, length do
		const value = array[index]
		if not predicate(value, index) then
			kept += 1
			array[kept] = value
		end
	end

	for index = kept + 1, length do
		array[index] = nil
	end

	return length - kept
end

--[=[
	@within Table
	@function weak
	@param mode WeakMode
	@return { [K]: V }
	@error "Table.weak needs keys, values or both" -- `mode` is something else

	makes an empty weak table: an entry leaves once nothing else holds its key,
	its value, or either with `both`. it attaches data to an object without
	keeping the object alive

	```lua
	-- the opener of each door, forgotten with the door
	local openers = Table.weak("keys")
	openers[door] = player.Name
	```

	only tables, functions, threads, buffers and instances are ever taken. an
	entry whose weak part is a string, a number or a boolean stays, and so does
	one whose value holds its own key

	:::caution
	an `Instance` can leave the table while it is still in the game, because
	Luau takes its reference and not the instance. use weak tables for instances
	as a cache you can fill again, and clear what must last with `Destroying` or
	`PlayerRemoving`
	:::

	:::info
	nothing says when an entry leaves, so do not count on it being gone, nor on
	the length of a weak table
	:::
]=]
function Table.weak(mode: WeakMode): { [any]: any }
	return setmetatable({}, weak.meta_of(mode, "Table.weak", 2) :: any) :: any
end

--[=[
	@within Table
	@function weaken
	@param t T
	@param mode WeakMode
	@return T
	@error "Table.weaken needs a table without a metatable" -- `t` already has a metatable

	makes `t` weak and returns it, with the same rules as [Table.weak], which
	makes a new one

	```lua
	local names = Table.weaken({ [door] = "front" }, "keys")
	```
]=]
function Table.weaken<T>(t: T, mode: WeakMode): T
	check_table(t, "weaken", 2)
	const meta = weak.meta_of(mode, "Table.weaken", 2)

	if getmetatable(t :: any) ~= nil then
		error("Table.weaken needs a table without a metatable", 2)
	end

	return setmetatable(t :: any, meta :: any) :: any
end

--[=[
	@within Table
	@function repr
	@param value any
	@param options ReprOptions?
	@return string

	returns `value` written as Luau, to print it. dictionaries come out with
	their keys sorted, tables that hold themselves as `<cycle>`, and Roblox
	types as the constructor that makes them, like `Vector3.new(1, 2, 3)`. it
	never calls `__tostring`, so it works inside one

	```lua
	print(Table.repr({ name = "Bob", stats = { 1, 2 } }))
	--> {
	-->     name = "Bob",
	-->     stats = {
	-->         1,
	-->         2
	-->     }
	--> }

	print(Table.repr({ name = "Bob", stats = { 1, 2 } }, { pretty = false }))
	--> { name = "Bob", stats = { 1, 2 } }
	```
]=]
function Table.repr(value: any, options: ReprOptions?): string
	return repr.repr(value, options)
end

return table.freeze(Table)

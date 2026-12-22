--!strict
--!optimize 2

--[=[
	@class Array

	an Array is a list of values with methods, made with [Table.array]

	it is a plain table with a metatable, so `array[1]`, `#array` and
	`for index, value in array` work as on any table. methods that change the
	array return it to chain them, the others return a new Array or a value

	```lua
	local queue = Table.array({ "alice", "bob" })

	queue:push("carl", "dana"):remove_value("bob")
	print(queue[1], #queue) --> alice 3

	local names: Table.Array<string> = queue:map(string.upper)
	print(names) --> Array { "ALICE", "CARL", "DANA" }
	```
]=]

const classes = require("./classes")
const functions = require("./functions")
const repr = require("./repr")

type Array<T> = classes.Array<T>
type Set<T> = classes.Set<T>

const Array = classes.Array

--[=[
	@within Table
	@function array
	@param values { T }?
	@return Array<T>

	makes an [Array] from a copy of `values`, or an empty one

	```lua
	local queue = Table.array({ "alice", "bob" })
	local empty: Table.Array<number> = Table.array()
	```
]=]
const function new<T>(values: { T }?): Array<T>
	return classes.array(if values then classes.plain(values) else {})
end

--[=[
	@within Array
	@method push
	@param ... T
	@return Array<T>

	adds the values at the end, in order
]=]
function Array.push<T>(self: Array<T>, ...: T): Array<T>
	for index = 1, select("#", ...) do
		table.insert(self :: any, (select(index, ...)))
	end

	return self
end

--[=[
	@within Array
	@method pop
	@return T?

	removes the last value and returns it, or nil when the array is empty
]=]
function Array.pop<T>(self: Array<T>): T?
	const length = #self
	if length == 0 then
		return nil
	end

	return table.remove(self :: any, length)
end

--[=[
	@within Array
	@method insert
	@param index number
	@param value T
	@return Array<T>

	puts `value` at `index`, moving the values from there one up
]=]
function Array.insert<T>(self: Array<T>, index: number, value: T): Array<T>
	table.insert(self :: any, index, value)
	return self
end

--[=[
	@within Array
	@method remove
	@param index number
	@return T?

	removes the value at `index` and returns it, moving the values after it one
	down. see [Array:swap_remove] for a faster one that changes the order
]=]
function Array.remove<T>(self: Array<T>, index: number): T?
	if index < 1 or index > #self then
		return nil
	end

	return table.remove(self :: any, index)
end

--[=[
	@within Array
	@method swap_remove
	@param index number
	@return T?

	removes the value at `index` by moving the last value in its place, and
	returns it. it takes the same time whatever the length, but changes the order
]=]
function Array.swap_remove<T>(self: Array<T>, index: number): T?
	return functions.swap_remove(self :: any, index)
end

--[=[
	@within Array
	@method remove_value
	@param value T
	@return boolean

	removes the first `value`, keeping the order, and returns whether there was one
]=]
function Array.remove_value<T>(self: Array<T>, value: T): boolean
	const index = table.find(self :: any, value)
	if index then
		table.remove(self :: any, index)
	end

	return index ~= nil
end

--[=[
	@within Array
	@method remove_if
	@param predicate (value: T, index: number) -> boolean
	@return number

	removes every value `predicate` returns true for, keeping the order of the
	rest, and returns how many were removed

	```lua
	local removed = bullets:remove_if(function(bullet)
		return bullet.dead
	end)
	```
]=]
function Array.remove_if<T>(self: Array<T>, predicate: (value: T, index: number) -> boolean): number
	return functions.remove_if(self :: any, predicate)
end

--[=[
	@within Array
	@method remove_duplicates
	@return Array<T>

	removes the values seen before, keeping the first of each in its place
]=]
function Array.remove_duplicates<T>(self: Array<T>): Array<T>
	const seen: { [any]: true } = {}

	functions.remove_if(
		self :: any,
		function(value: T): boolean
			if seen[value] then
				return true
			end

			seen[value] = true
			return false
		end
	)

	return self
end

--[=[
	@within Array
	@method clear
	@return Array<T>

	removes every value
]=]
function Array.clear<T>(self: Array<T>): Array<T>
	table.clear(self :: any)
	return self
end

--[=[
	@within Array
	@method sort
	@param compare ((a: T, b: T) -> boolean)?
	@return Array<T>

	sorts the array itself. `compare` returns whether `a` goes before `b`, and
	defaults to `<`. [Table.sort] gives a sorted copy instead
]=]
function Array.sort<T>(self: Array<T>, compare: ((a: T, b: T) -> boolean)?): Array<T>
	table.sort(self :: any, compare)
	return self
end

--[=[
	@within Array
	@method reverse
	@return Array<T>

	puts the values of the array itself from last to first
]=]
function Array.reverse<T>(self: Array<T>): Array<T>
	const values = self :: any
	const length = #values

	for index = 1, length // 2 do
		const other = length - index + 1
		values[index], values[other] = values[other], values[index]
	end

	return self
end

--[=[
	@within Array
	@method shuffle
	@param random Random?
	@return Array<T>

	puts the values of the array itself in a random order, the same one for the
	same seed when a `Random` is given
]=]
function Array.shuffle<T>(self: Array<T>, random: Random?): Array<T>
	const shuffled = functions.shuffle(self :: any, random)
	table.move(shuffled, 1, #shuffled, 1, self :: any)

	return self
end

--[=[
	@within Array
	@method first
	@return T?

	returns the first value, or nil when the array is empty
]=]
function Array.first<T>(self: Array<T>): T?
	return self[1]
end

--[=[
	@within Array
	@method last
	@return T?

	returns the last value, or nil when the array is empty
]=]
function Array.last<T>(self: Array<T>): T?
	return self[#self]
end

--[=[
	@within Array
	@method index_of
	@param value T
	@return number?

	returns the index of the first `value`, or nil
]=]
function Array.index_of<T>(self: Array<T>, value: T): number?
	return table.find(self :: any, value)
end

--[=[
	@within Array
	@method has
	@param value T
	@return boolean

	returns whether the array holds `value`. it goes through the array, so use a
	[Set] to check often
]=]
function Array.has<T>(self: Array<T>, value: T): boolean
	return table.find(self :: any, value) ~= nil
end

--[=[
	@within Array
	@method find
	@param predicate (value: T, index: number) -> boolean
	@return (T?, number?)

	returns the first value `predicate` returns true for and its index, or nil
]=]
function Array.find<T>(self: Array<T>, predicate: (value: T, index: number) -> boolean): (T?, number?)
	return functions.find(self :: any, predicate)
end

--[=[
	@within Array
	@method every
	@param predicate (value: T, index: number) -> boolean
	@return boolean

	returns whether `predicate` returns true for every value
]=]
function Array.every<T>(self: Array<T>, predicate: (value: T, index: number) -> boolean): boolean
	return functions.every(self :: any, predicate)
end

--[=[
	@within Array
	@method some
	@param predicate (value: T, index: number) -> boolean
	@return boolean

	returns whether `predicate` returns true for at least one value
]=]
function Array.some<T>(self: Array<T>, predicate: (value: T, index: number) -> boolean): boolean
	return functions.some(self :: any, predicate)
end

--[=[
	@within Array
	@method count
	@param predicate ((value: T, index: number) -> boolean)?
	@return number

	returns how many values `predicate` returns true for, or the length without one
]=]
function Array.count<T>(self: Array<T>, predicate: ((value: T, index: number) -> boolean)?): number
	if predicate == nil then
		return #self
	end

	return functions.count(self :: any, predicate)
end

--[=[
	@within Array
	@method is_empty
	@return boolean

	returns whether the array has no values
]=]
function Array.is_empty<T>(self: Array<T>): boolean
	return #self == 0
end

--[=[
	@within Array
	@method for_each
	@param callback (value: T, index: number) -> ()

	calls `callback` with each value, in order
]=]
function Array.for_each<T>(self: Array<T>, callback: (value: T, index: number) -> ())
	for index, value in ipairs(self :: any) do
		callback(value, index)
	end
end

--[=[
	@within Array
	@method reduce
	@param reducer (accumulator: R, value: T, index: number) -> R
	@param initial R
	@return R

	returns what `reducer` gives once it went through every value in order,
	starting from `initial`

	```lua
	local total = Table.array({ 10, 20, 30 }):reduce(function(sum, value)
		return sum + value
	end, 0)
	```
]=]
function Array.reduce<T, R>(self: Array<T>, reducer: (accumulator: R, value: T, index: number) -> R, initial: R): R
	return functions.reduce(self :: any, reducer, initial)
end

--[=[
	@within Array
	@method choice
	@param random Random?
	@return T?

	returns one value picked at random, or nil when the array is empty
]=]
function Array.choice<T>(self: Array<T>, random: Random?): T?
	return functions.choice(self :: any, random)
end

--[=[
	@within Array
	@method equals
	@param other { T }
	@param deep boolean?
	@return boolean

	returns whether `other` holds the same values at the same indices, like
	[Table.equals]
]=]
function Array.equals<T>(self: Array<T>, other: { T }, deep: boolean?): boolean
	return functions.equals(self, other, deep)
end

--[=[
	@within Array
	@method map
	@param transform (value: T, index: number) -> U
	@return Array<U>

	returns a new Array of what `transform` returns for each value. annotate the
	result to keep its type, like `local names: Table.Array<string> = players:map(get_name)`
]=]
function Array.map<T>(self: Array<T>, transform: (value: T, index: number) -> any): any
	const result = table.create(#self)
	for index, value in ipairs(self :: any) do
		result[index] = transform(value, index)
	end

	return classes.array(result)
end

--[=[
	@within Array
	@method filter
	@param predicate (value: T, index: number) -> boolean
	@return Array<T>

	returns a new Array of the values `predicate` returns true for, in order
]=]
function Array.filter<T>(self: Array<T>, predicate: (value: T, index: number) -> boolean): Array<T>
	const result = {}
	for index, value in ipairs(self :: any) do
		if predicate(value, index) then
			table.insert(result, value)
		end
	end

	return classes.array(result)
end

--[=[
	@within Array
	@method slice
	@param first number?
	@param last number?
	@return Array<T>

	returns a new Array of the values from `first` to `last`, both included,
	where a negative index counts from the end, like [Table.slice]
]=]
function Array.slice<T>(self: Array<T>, first: number?, last: number?): Array<T>
	return classes.array(functions.slice(self :: any, first, last))
end

--[=[
	@within Array
	@method sample
	@param count number
	@param random Random?
	@return Array<T>

	returns a new Array of `count` values picked at random, each index at most once
]=]
function Array.sample<T>(self: Array<T>, count: number, random: Random?): Array<T>
	return classes.array(functions.sample(self :: any, count, random))
end

--[=[
	@within Array
	@method copy
	@param deep boolean?
	@return Array<T>

	returns a new Array with the same values, and copies of the tables inside
	when `deep` is true
]=]
function Array.copy<T>(self: Array<T>, deep: boolean?): Array<T>
	return classes.array(functions.copy(classes.plain(self), deep))
end

--[=[
	@within Array
	@method to_table
	@return { T }

	returns the values in a plain table, without methods
]=]
function Array.to_table<T>(self: Array<T>): { T }
	return classes.plain(self)
end

--[=[
	@within Array
	@method to_set
	@return Set<T>

	returns a [Set] of the values, without the repeated ones
]=]
function Array.to_set<T>(self: Array<T>): Set<T>
	return classes.set(classes.members_of(self))
end

function Array.__tostring<T>(self: Array<T>): string
	return `Array {repr.repr(classes.plain(self), { pretty = false })}`
end

return new

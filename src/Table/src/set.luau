--!strict
--!optimize 2

--[=[
	@class Set

	a Set holds values once each, with no order, made with [Table.set]. checking
	whether it holds a value takes the same time whatever its size

	go through the values with `for value in set`, and `#set` counts them.
	methods that take another set also take an array of values

	```lua
	local owned = Table.set({ "sword", "shield" })
	owned:add("bow")

	print(owned:has("sword")) --> true

	local missing = Table.set(SHOP_ITEMS):difference(owned)
	print(missing) --> Set { "potion" }
	```
]=]

const classes = require("./classes")
const functions = require("./functions")
const repr = require("./repr")
const weak = require("./weak")

type Array<T> = classes.Array<T>
type Set<T> = classes.Set<T>

const Set = classes.Set

--[=[
	@within Table
	@function set
	@param values { T }?
	@return Set<T>

	makes a [Set] of `values`, an array or another Set, or an empty one

	```lua
	local owned = Table.set({ "sword", "shield" })
	local touching: Table.Set<BasePart> = Table.set()
	```
]=]
const function new<T>(values: ({ T } | Set<T>)?): Set<T>
	if values == nil then
		return classes.set({})
	end

	return classes.set(weak.strengthen(table.clone(classes.members_of(values))))
end

--[=[
	@within Set
	@method add
	@param ... T
	@return Set<T>

	adds the values, which does nothing for those it already holds
]=]
function Set.add<T>(self: Set<T>, ...: T): Set<T>
	for index = 1, select("#", ...) do
		self._data[(select(index, ...))] = true
	end

	return self
end

--[=[
	@within Set
	@method remove
	@param value T
	@return boolean

	removes `value` and returns whether it held it
]=]
function Set.remove<T>(self: Set<T>, value: T): boolean
	const held = self._data[value] ~= nil
	self._data[value] = nil

	return held
end

--[=[
	@within Set
	@method clear
	@return Set<T>

	removes every value
]=]
function Set.clear<T>(self: Set<T>): Set<T>
	table.clear(self._data)
	return self
end

--[=[
	@within Set
	@method weaken
	@return Set<T>

	lets the garbage collector take a value once nothing else holds it.
	[Table.weak_set] makes one that is weak from the start, and [Table.weak] has
	the rules, with a warning about instances

	[Set:copy] gives a weak Set too. every other method that returns a new one
	gives a strong one, so `to_array` is a way to hold the values while you work
	on them
]=]
function Set.weaken<T>(self: Set<T>): Set<T>
	functions.weaken(self._data, "keys")
	return self
end

--[=[
	@within Set
	@method has
	@param value T
	@return boolean

	returns whether it holds `value`
]=]
function Set.has<T>(self: Set<T>, value: T): boolean
	return self._data[value] == true
end

--[=[
	@within Set
	@method every
	@param predicate (value: T) -> boolean
	@return boolean

	returns whether `predicate` returns true for every value
]=]
function Set.every<T>(self: Set<T>, predicate: (value: T) -> boolean): boolean
	for value in self._data do
		if not predicate(value) then
			return false
		end
	end

	return true
end

--[=[
	@within Set
	@method some
	@param predicate (value: T) -> boolean
	@return boolean

	returns whether `predicate` returns true for at least one value
]=]
function Set.some<T>(self: Set<T>, predicate: (value: T) -> boolean): boolean
	for value in self._data do
		if predicate(value) then
			return true
		end
	end

	return false
end

--[=[
	@within Set
	@method count
	@param predicate ((value: T) -> boolean)?
	@return number

	returns how many values `predicate` returns true for, or how many it holds
	without one, like `#set`
]=]
function Set.count<T>(self: Set<T>, predicate: ((value: T) -> boolean)?): number
	local count = 0
	for value in self._data do
		if predicate == nil or predicate(value) then
			count += 1
		end
	end

	return count
end

--[=[
	@within Set
	@method is_empty
	@return boolean

	returns whether it holds no values
]=]
function Set.is_empty<T>(self: Set<T>): boolean
	return next(self._data) == nil
end

--[=[
	@within Set
	@method for_each
	@param callback (value: T) -> ()

	calls `callback` with each value, in no set order
]=]
function Set.for_each<T>(self: Set<T>, callback: (value: T) -> ())
	for value in self._data do
		callback(value)
	end
end

--[=[
	@within Set
	@method is_subset_of
	@param other { T } | Set<T>
	@return boolean

	returns whether `other` holds every value of this set
]=]
function Set.is_subset_of<T>(self: Set<T>, other: { T } | Set<T>): boolean
	const members = classes.members_of(other)
	for value in self._data do
		if not members[value] then
			return false
		end
	end

	return true
end

--[=[
	@within Set
	@method equals
	@param other { T } | Set<T>
	@return boolean

	returns whether `other` holds exactly the same values
]=]
function Set.equals<T>(self: Set<T>, other: { T } | Set<T>): boolean
	const members = classes.members_of(other)
	if functions.count(members) ~= functions.count(self._data) then
		return false
	end

	for value in self._data do
		if not members[value] then
			return false
		end
	end

	return true
end

--[=[
	@within Set
	@method map
	@param transform (value: T) -> U
	@return Set<U>

	returns a new Set of what `transform` returns for each value. annotate the
	result to keep its type
]=]
function Set.map<T>(self: Set<T>, transform: (value: T) -> any): any
	const result = {}
	for value in self._data do
		const mapped = transform(value)
		if mapped ~= nil then
			result[mapped] = true
		end
	end

	return classes.set(result)
end

--[=[
	@within Set
	@method filter
	@param predicate (value: T) -> boolean
	@return Set<T>

	returns a new Set of the values `predicate` returns true for
]=]
function Set.filter<T>(self: Set<T>, predicate: (value: T) -> boolean): Set<T>
	const result: { [T]: true } = {}
	for value in self._data do
		if predicate(value) then
			result[value] = true
		end
	end

	return classes.set(result)
end

--[=[
	@within Set
	@method union
	@param other { T } | Set<T>
	@return Set<T>

	returns a new Set of the values in this set, in `other`, or in both
]=]
function Set.union<T>(self: Set<T>, other: { T } | Set<T>): Set<T>
	const result = weak.strengthen(table.clone(self._data))
	for value in classes.members_of(other) do
		result[value] = true
	end

	return classes.set(result)
end

--[=[
	@within Set
	@method intersection
	@param other { T } | Set<T>
	@return Set<T>

	returns a new Set of the values in both this set and `other`
]=]
function Set.intersection<T>(self: Set<T>, other: { T } | Set<T>): Set<T>
	const members = classes.members_of(other)
	return self:filter(function(value: T): boolean
		return members[value] == true
	end)
end

--[=[
	@within Set
	@method difference
	@param other { T } | Set<T>
	@return Set<T>

	returns a new Set of the values in this set that `other` lacks
]=]
function Set.difference<T>(self: Set<T>, other: { T } | Set<T>): Set<T>
	const members = classes.members_of(other)
	return self:filter(function(value: T): boolean
		return members[value] == nil
	end)
end

--[=[
	@within Set
	@method copy
	@return Set<T>

	returns a new Set with the same values
]=]
function Set.copy<T>(self: Set<T>): Set<T>
	return classes.set(table.clone(self._data))
end

--[=[
	@within Set
	@method to_array
	@return Array<T>

	returns the values in an [Array], in no set order
]=]
function Set.to_array<T>(self: Set<T>): Array<T>
	return classes.array(functions.keys(self._data))
end

--[=[
	@within Set
	@method to_table
	@return { [T]: true }

	returns the values as the keys of a plain table, each set to true
]=]
function Set.to_table<T>(self: Set<T>): { [T]: true }
	return weak.strengthen(table.clone(self._data))
end

function Set.__iter<T>(self: Set<T>)
	return next, self._data
end

function Set.__len<T>(self: Set<T>): number
	return functions.count(self._data)
end

function Set.__tostring<T>(self: Set<T>): string
	return `Set {repr.repr(repr.sort(functions.keys(self._data)), { pretty = false })}`
end

return new

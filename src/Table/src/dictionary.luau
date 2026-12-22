--!strict
--!optimize 2

--[=[
	@class Dictionary

	a Dictionary is a table of keys to values with methods, made with
	[Table.dictionary]

	the keys are kept apart from the methods, so a key named `get` or `count`
	never hides one. read and write them with [Dictionary:get] and
	[Dictionary:set], go through them with `for key, value in dictionary`, and
	`#dictionary` counts them. methods that change it return it to chain them

	```lua
	local stats = Table.dictionary({ kills = 0, deaths = 0 })

	stats:set("kills", stats:get("kills") + 1)

	for name, value in stats do
		print(name, value)
	end

	local saved = stats:reconcile({ kills = 0, deaths = 0, wins = 0 })
	print(saved) --> Dictionary { deaths = 0, kills = 1, wins = 0 }
	```
]=]

const classes = require("./classes")
const functions = require("./functions")
const repr = require("./repr")
const weak = require("./weak")

type Array<T> = classes.Array<T>
type Dictionary<K, V> = classes.Dictionary<K, V>
type Entry<K, V> = classes.Entry<K, V>
type Set<T> = classes.Set<T>

const Dictionary = classes.Dictionary

--[=[
	@within Table
	@function dictionary
	@param entries { [K]: V }?
	@return Dictionary<K, V>

	makes a [Dictionary] from a copy of `entries`, or an empty one

	```lua
	local stats = Table.dictionary({ kills = 0, deaths = 0 })
	local cache: Table.Dictionary<Player, number> = Table.dictionary()
	```
]=]
const function new<K, V>(entries: { [K]: V }?): Dictionary<K, V>
	return classes.dictionary(if entries then weak.strengthen(table.clone(classes.entries_of(entries))) else {})
end

--[=[
	@within Dictionary
	@method set
	@param key K
	@param value V
	@return Dictionary<K, V>

	sets the value of `key`, where nil removes it
]=]
function Dictionary.set<K, V>(self: Dictionary<K, V>, key: K, value: V): Dictionary<K, V>
	self._data[key] = value
	return self
end

--[=[
	@within Dictionary
	@method get
	@param key K
	@param default V?
	@return V?

	returns the value of `key`, or `default` when it has none

	```lua
	local kills = stats:get("kills", 0)
	```
]=]
function Dictionary.get<K, V>(self: Dictionary<K, V>, key: K, default: V?): V?
	const value = self._data[key]
	if value == nil then
		return default
	end

	return value
end

--[=[
	@within Dictionary
	@method remove
	@param key K
	@return V?

	removes `key` and returns the value it had, or nil
]=]
function Dictionary.remove<K, V>(self: Dictionary<K, V>, key: K): V?
	const value = self._data[key]
	self._data[key] = nil

	return value
end

--[=[
	@within Dictionary
	@method clear
	@return Dictionary<K, V>

	removes every key
]=]
function Dictionary.clear<K, V>(self: Dictionary<K, V>): Dictionary<K, V>
	table.clear(self._data)
	return self
end

--[=[
	@within Dictionary
	@method weaken
	@param mode WeakMode
	@return Dictionary<K, V>

	lets the garbage collector take its keys, its values or both once nothing
	else holds them. [Table.weak_dictionary] makes one that is weak from the
	start, and [Table.weak] has the rules, with a warning about instances

	[Dictionary:copy] gives a weak Dictionary too. every other method that
	returns a new one gives a strong one, so `to_table` is a way to hold the
	entries while you work on them
]=]
function Dictionary.weaken<K, V>(self: Dictionary<K, V>, mode: classes.WeakMode): Dictionary<K, V>
	functions.weaken(self._data, mode)
	return self
end

--[=[
	@within Dictionary
	@method has
	@param key K
	@return boolean

	returns whether `key` has a value
]=]
function Dictionary.has<K, V>(self: Dictionary<K, V>, key: K): boolean
	return self._data[key] ~= nil
end

--[=[
	@within Dictionary
	@method has_value
	@param value V
	@return boolean

	returns whether a key holds `value`, going through every key
]=]
function Dictionary.has_value<K, V>(self: Dictionary<K, V>, value: V): boolean
	for _, item in self._data do
		if item == value then
			return true
		end
	end

	return false
end

--[=[
	@within Dictionary
	@method find
	@param predicate (value: V, key: K) -> boolean
	@return (V?, K?)

	returns a value `predicate` returns true for and its key, or nil. keys come
	in no set order
]=]
function Dictionary.find<K, V>(self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean): (V?, K?)
	return functions.find(self._data, predicate)
end

--[=[
	@within Dictionary
	@method every
	@param predicate (value: V, key: K) -> boolean
	@return boolean

	returns whether `predicate` returns true for every value
]=]
function Dictionary.every<K, V>(self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean): boolean
	return functions.every(self._data, predicate)
end

--[=[
	@within Dictionary
	@method some
	@param predicate (value: V, key: K) -> boolean
	@return boolean

	returns whether `predicate` returns true for at least one value
]=]
function Dictionary.some<K, V>(self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean): boolean
	return functions.some(self._data, predicate)
end

--[=[
	@within Dictionary
	@method count
	@param predicate ((value: V, key: K) -> boolean)?
	@return number

	returns how many values `predicate` returns true for, or how many keys there
	are without one, like `#dictionary`
]=]
function Dictionary.count<K, V>(self: Dictionary<K, V>, predicate: ((value: V, key: K) -> boolean)?): number
	return functions.count(self._data, predicate)
end

--[=[
	@within Dictionary
	@method is_empty
	@return boolean

	returns whether it has no keys
]=]
function Dictionary.is_empty<K, V>(self: Dictionary<K, V>): boolean
	return next(self._data) == nil
end

--[=[
	@within Dictionary
	@method for_each
	@param callback (value: V, key: K) -> ()

	calls `callback` with each value and its key, in no set order
]=]
function Dictionary.for_each<K, V>(self: Dictionary<K, V>, callback: (value: V, key: K) -> ())
	for key, value in self._data do
		callback(value, key)
	end
end

--[=[
	@within Dictionary
	@method reduce
	@param reducer (accumulator: R, value: V, key: K) -> R
	@param initial R
	@return R

	returns what `reducer` gives once it went through every value, starting from
	`initial`
]=]
function Dictionary.reduce<K, V, R>(
	self: Dictionary<K, V>,
	reducer: (accumulator: R, value: V, key: K) -> R,
	initial: R
): R
	return functions.reduce(self._data, reducer, initial)
end

--[=[
	@within Dictionary
	@method equals
	@param other { [K]: V } | Dictionary<K, V>
	@param deep boolean?
	@return boolean

	returns whether `other` has the same keys and values, like [Table.equals]
]=]
function Dictionary.equals<K, V>(self: Dictionary<K, V>, other: { [K]: V } | Dictionary<K, V>, deep: boolean?): boolean
	return functions.equals(self._data, classes.entries_of(other), deep)
end

--[=[
	@within Dictionary
	@method keys
	@return Array<K>

	returns the keys in an [Array], in no set order
]=]
function Dictionary.keys<K, V>(self: Dictionary<K, V>): Array<K>
	return classes.array(functions.keys(self._data))
end

--[=[
	@within Dictionary
	@method values
	@return Array<V>

	returns the values in an [Array], in no set order
]=]
function Dictionary.values<K, V>(self: Dictionary<K, V>): Array<V>
	return classes.array(functions.values(self._data))
end

--[=[
	@within Dictionary
	@method entries
	@return Array<Entry<K, V>>

	returns every key and value as `{ key, value }` in an [Array], to sort them

	```lua
	local ranking = scores:entries():sort(function(a, b)
		return a.value > b.value
	end)
	print(ranking[1].key)
	```
]=]
function Dictionary.entries<K, V>(self: Dictionary<K, V>): Array<Entry<K, V>>
	return classes.array(functions.entries(self._data))
end

--[=[
	@within Dictionary
	@method map
	@param transform (value: V, key: K) -> U
	@return Dictionary<K, U>

	returns a new Dictionary with the same keys, each holding what `transform`
	returns for its value. annotate the result to keep its type
]=]
function Dictionary.map<K, V>(self: Dictionary<K, V>, transform: (value: V, key: K) -> any): any
	return classes.dictionary(functions.map(self._data, transform))
end

--[=[
	@within Dictionary
	@method filter
	@param predicate (value: V, key: K) -> boolean
	@return Dictionary<K, V>

	returns a new Dictionary of the keys whose value `predicate` returns true for
]=]
function Dictionary.filter<K, V>(self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean): Dictionary<K, V>
	const result: { [K]: V } = {}
	for key, value in self._data do
		if predicate(value, key) then
			result[key] = value
		end
	end

	return classes.dictionary(result)
end

--[=[
	@within Dictionary
	@method merge
	@param ... { [K]: V } | Dictionary<K, V>
	@return Dictionary<K, V>

	returns a new Dictionary with its keys and those of every table given, where
	a later one wins

	```lua
	local settings = defaults:merge(saved_settings)
	```
]=]
function Dictionary.merge<K, V>(self: Dictionary<K, V>, ...: { [K]: V } | Dictionary<K, V>): Dictionary<K, V>
	const sources = { self._data }
	for index = 1, select("#", ...) do
		table.insert(sources, classes.entries_of((select(index, ...))))
	end

	return classes.dictionary(functions.merge(table.unpack(sources)))
end

--[=[
	@within Dictionary
	@method reconcile
	@param template { [K]: V } | Dictionary<K, V>
	@return Dictionary<K, V>

	returns a new Dictionary with every key of `template` it lacks, keeping its
	own, like [Table.reconcile]
]=]
function Dictionary.reconcile<K, V>(self: Dictionary<K, V>, template: { [K]: V } | Dictionary<K, V>): Dictionary<K, V>
	return classes.dictionary(weak.strengthen(functions.reconcile(self._data, classes.entries_of(template))))
end

--[=[
	@within Dictionary
	@method sync
	@param template { [K]: V } | Dictionary<K, V>
	@return Dictionary<K, V>

	returns a new Dictionary shaped exactly like `template`, like [Table.sync]
]=]
function Dictionary.sync<K, V>(self: Dictionary<K, V>, template: { [K]: V } | Dictionary<K, V>): Dictionary<K, V>
	return classes.dictionary(weak.strengthen(functions.sync(self._data, classes.entries_of(template))))
end

--[=[
	@within Dictionary
	@method difference
	@param other { [K]: V } | Dictionary<K, V>
	@return Dictionary<K, V>

	returns a new Dictionary of the keys whose value `other` lacks or holds
	differently, like [Table.difference]
]=]
function Dictionary.difference<K, V>(self: Dictionary<K, V>, other: { [K]: V } | Dictionary<K, V>): Dictionary<K, V>
	return classes.dictionary(functions.difference(self._data, classes.entries_of(other)))
end

--[=[
	@within Dictionary
	@method copy
	@param deep boolean?
	@return Dictionary<K, V>

	returns a new Dictionary with the same keys, and copies of the tables inside
	when `deep` is true
]=]
function Dictionary.copy<K, V>(self: Dictionary<K, V>, deep: boolean?): Dictionary<K, V>
	return classes.dictionary(functions.copy(table.clone(self._data), deep))
end

--[=[
	@within Dictionary
	@method to_table
	@return { [K]: V }

	returns the keys and values in a plain table, without methods
]=]
function Dictionary.to_table<K, V>(self: Dictionary<K, V>): { [K]: V }
	return weak.strengthen(table.clone(self._data))
end

--[=[
	@within Dictionary
	@method to_set
	@return Set<V>

	returns a [Set] of the values, without the keys
]=]
function Dictionary.to_set<K, V>(self: Dictionary<K, V>): Set<V>
	return classes.set(classes.members_of(self._data))
end

function Dictionary.__iter<K, V>(self: Dictionary<K, V>)
	return next, self._data
end

function Dictionary.__len<K, V>(self: Dictionary<K, V>): number
	return functions.count(self._data)
end

function Dictionary.__tostring<K, V>(self: Dictionary<K, V>): string
	return `Dictionary {repr.repr(self._data, { pretty = false })}`
end

return new

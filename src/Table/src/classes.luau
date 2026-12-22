--!strict

const functions = require("./functions")

export type Entry<K, V> = functions.Entry<K, V>
export type WeakMode = functions.WeakMode

export type Array<T> = setmetatable<{
	[number]: T,
	push: (self: Array<T>, ...T) -> Array<T>,
	pop: (self: Array<T>) -> T?,
	insert: (self: Array<T>, index: number, value: T) -> Array<T>,
	remove: (self: Array<T>, index: number) -> T?,
	swap_remove: (self: Array<T>, index: number) -> T?,
	remove_value: (self: Array<T>, value: T) -> boolean,
	remove_if: (self: Array<T>, predicate: (value: T, index: number) -> boolean) -> number,
	remove_duplicates: (self: Array<T>) -> Array<T>,
	clear: (self: Array<T>) -> Array<T>,
	sort: (self: Array<T>, compare: ((a: T, b: T) -> boolean)?) -> Array<T>,
	reverse: (self: Array<T>) -> Array<T>,
	shuffle: (self: Array<T>, random: Random?) -> Array<T>,
	first: (self: Array<T>) -> T?,
	last: (self: Array<T>) -> T?,
	index_of: (self: Array<T>, value: T) -> number?,
	has: (self: Array<T>, value: T) -> boolean,
	find: (self: Array<T>, predicate: (value: T, index: number) -> boolean) -> (T?, number?),
	every: (self: Array<T>, predicate: (value: T, index: number) -> boolean) -> boolean,
	some: (self: Array<T>, predicate: (value: T, index: number) -> boolean) -> boolean,
	count: (self: Array<T>, predicate: ((value: T, index: number) -> boolean)?) -> number,
	is_empty: (self: Array<T>) -> boolean,
	for_each: (self: Array<T>, callback: (value: T, index: number) -> ()) -> (),
	reduce: <R>(self: Array<T>, reducer: (accumulator: R, value: T, index: number) -> R, initial: R) -> R,
	choice: (self: Array<T>, random: Random?) -> T?,
	equals: (self: Array<T>, other: { T }, deep: boolean?) -> boolean,
	map: (self: Array<T>, transform: (value: T, index: number) -> any) -> any,
	filter: (self: Array<T>, predicate: (value: T, index: number) -> boolean) -> Array<T>,
	slice: (self: Array<T>, first: number?, last: number?) -> Array<T>,
	sample: (self: Array<T>, count: number, random: Random?) -> Array<T>,
	copy: (self: Array<T>, deep: boolean?) -> Array<T>,
	to_table: (self: Array<T>) -> { T },
	to_set: (self: Array<T>) -> Set<T>,
}, { __index: any, __tostring: (self: Array<T>) -> string }>

export type Dictionary<K, V> = setmetatable<{
	_data: { [K]: V },
	set: (self: Dictionary<K, V>, key: K, value: V) -> Dictionary<K, V>,
	get: (self: Dictionary<K, V>, key: K, default: V?) -> V?,
	remove: (self: Dictionary<K, V>, key: K) -> V?,
	clear: (self: Dictionary<K, V>) -> Dictionary<K, V>,
	weaken: (self: Dictionary<K, V>, mode: WeakMode) -> Dictionary<K, V>,
	has: (self: Dictionary<K, V>, key: K) -> boolean,
	has_value: (self: Dictionary<K, V>, value: V) -> boolean,
	find: (self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean) -> (V?, K?),
	every: (self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean) -> boolean,
	some: (self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean) -> boolean,
	count: (self: Dictionary<K, V>, predicate: ((value: V, key: K) -> boolean)?) -> number,
	is_empty: (self: Dictionary<K, V>) -> boolean,
	for_each: (self: Dictionary<K, V>, callback: (value: V, key: K) -> ()) -> (),
	reduce: <R>(self: Dictionary<K, V>, reducer: (accumulator: R, value: V, key: K) -> R, initial: R) -> R,
	equals: (self: Dictionary<K, V>, other: { [K]: V } | Dictionary<K, V>, deep: boolean?) -> boolean,
	keys: (self: Dictionary<K, V>) -> Array<K>,
	values: (self: Dictionary<K, V>) -> Array<V>,
	entries: (self: Dictionary<K, V>) -> Array<Entry<K, V>>,
	map: (self: Dictionary<K, V>, transform: (value: V, key: K) -> any) -> any,
	filter: (self: Dictionary<K, V>, predicate: (value: V, key: K) -> boolean) -> Dictionary<K, V>,
	merge: (self: Dictionary<K, V>, ...({ [K]: V } | Dictionary<K, V>)) -> Dictionary<K, V>,
	reconcile: (self: Dictionary<K, V>, template: { [K]: V } | Dictionary<K, V>) -> Dictionary<K, V>,
	sync: (self: Dictionary<K, V>, template: { [K]: V } | Dictionary<K, V>) -> Dictionary<K, V>,
	difference: (self: Dictionary<K, V>, other: { [K]: V } | Dictionary<K, V>) -> Dictionary<K, V>,
	copy: (self: Dictionary<K, V>, deep: boolean?) -> Dictionary<K, V>,
	to_table: (self: Dictionary<K, V>) -> { [K]: V },
	to_set: (self: Dictionary<K, V>) -> Set<V>,
}, {
	__index: any,
	__iter: (self: Dictionary<K, V>) -> (({ [K]: V }, K?) -> (K, V), { [K]: V }),
	__len: (self: Dictionary<K, V>) -> number,
	__tostring: (self: Dictionary<K, V>) -> string,
}>

export type Set<T> = setmetatable<{
	_data: { [T]: true },
	add: (self: Set<T>, ...T) -> Set<T>,
	remove: (self: Set<T>, value: T) -> boolean,
	clear: (self: Set<T>) -> Set<T>,
	weaken: (self: Set<T>) -> Set<T>,
	has: (self: Set<T>, value: T) -> boolean,
	every: (self: Set<T>, predicate: (value: T) -> boolean) -> boolean,
	some: (self: Set<T>, predicate: (value: T) -> boolean) -> boolean,
	count: (self: Set<T>, predicate: ((value: T) -> boolean)?) -> number,
	is_empty: (self: Set<T>) -> boolean,
	for_each: (self: Set<T>, callback: (value: T) -> ()) -> (),
	is_subset_of: (self: Set<T>, other: { T } | Set<T>) -> boolean,
	equals: (self: Set<T>, other: { T } | Set<T>) -> boolean,
	map: (self: Set<T>, transform: (value: T) -> any) -> any,
	filter: (self: Set<T>, predicate: (value: T) -> boolean) -> Set<T>,
	union: (self: Set<T>, other: { T } | Set<T>) -> Set<T>,
	intersection: (self: Set<T>, other: { T } | Set<T>) -> Set<T>,
	difference: (self: Set<T>, other: { T } | Set<T>) -> Set<T>,
	copy: (self: Set<T>) -> Set<T>,
	to_array: (self: Set<T>) -> Array<T>,
	to_table: (self: Set<T>) -> { [T]: true },
}, {
	__index: any,
	__iter: (self: Set<T>) -> (({ [T]: true }, T?) -> (T, true), { [T]: true }),
	__len: (self: Set<T>) -> number,
	__tostring: (self: Set<T>) -> string,
}>

export type Kind = "array" | "dictionary" | "set"

const Array: any = {}
Array.__index = Array

const Dictionary: any = {}
Dictionary.__index = Dictionary

const Set: any = {}
Set.__index = Set

const function array<T>(values: { T }): Array<T>
	return setmetatable(values, Array) :: any
end

const function dictionary<K, V>(data: { [K]: V }): Dictionary<K, V>
	return setmetatable({ _data = data }, Dictionary) :: any
end

const function set<T>(data: { [T]: true }): Set<T>
	return setmetatable({ _data = data }, Set) :: any
end

const function kind(value: any): Kind?
	if type(value) ~= "table" then
		return nil
	end

	const meta = getmetatable(value)
	if meta == Array then
		return "array"
	elseif meta == Dictionary then
		return "dictionary"
	elseif meta == Set then
		return "set"
	end

	return nil
end

const function entries_of(value: any): { [any]: any }
	return if getmetatable(value) == Dictionary then value._data else value
end

const function members_of(value: any): { [any]: true }
	if getmetatable(value) == Set then
		return value._data
	end

	const members: { [any]: true } = {}
	for _, item in value do
		members[item] = true
	end

	return members
end

const function plain<T>(values: { T }): { T }
	return table.move(values, 1, #values, 1, table.create(#values))
end

return {
	Array = Array,
	Dictionary = Dictionary,
	Set = Set,
	array = array,
	dictionary = dictionary,
	set = set,
	kind = kind,
	entries_of = entries_of,
	members_of = members_of,
	plain = plain,
}

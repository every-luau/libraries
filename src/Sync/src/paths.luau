--!strict

export type Path = string | { any }
export type Keys = { { any } }

export type View = "main" | "shared"

type Visibility = "all" | "none" | "some"

const paths = {}

function paths.normalize(path: Path?): { any }
	if path == nil or path == "" then
		return {}
	elseif type(path) == "string" then
		return string.split(path, "/")
	elseif type(path) == "table" then
		return path
	end

	error(`a path is a string or a table, got a {typeof(path)}`, 3)
end

function paths.to_string(path: { any }): string
	const parts = table.create(#path, "")
	for index, key in path do
		parts[index] = tostring(key)
	end

	return table.concat(parts, "/")
end

function paths.equals(a: { any }, b: { any }): boolean
	if #a ~= #b then
		return false
	end

	for index, key in a do
		if b[index] ~= key then
			return false
		end
	end

	return true
end

function paths.is_under(path: { any }, key: { any }): boolean
	if #path < #key then
		return false
	end

	for index, part in key do
		if path[index] ~= part then
			return false
		end
	end

	return true
end

function paths.is_above(path: { any }, key: { any }): boolean
	return #key > #path and paths.is_under(key, path)
end

const function under_any(path: { any }, keys: Keys): boolean
	for _, key in keys do
		if paths.is_under(path, key) then
			return true
		end
	end

	return false
end

const function above_any(path: { any }, keys: Keys): boolean
	for _, key in keys do
		if paths.is_above(path, key) then
			return true
		end
	end

	return false
end

const function visibility(path: { any }, view: View, shared: Keys, private: Keys): Visibility
	if under_any(path, private) then
		return "none"
	end

	if view == "main" then
		return if above_any(path, private) then "some" else "all"
	end

	if under_any(path, shared) then
		return if above_any(path, private) then "some" else "all"
	end

	return if above_any(path, shared) then "some" else "none"
end

function paths.deep_copy<T>(value: T): T
	const source: any = value
	if type(source) ~= "table" then
		return source
	end

	const copy = {}
	for key, item in source do
		copy[key] = paths.deep_copy(item)
	end

	return copy :: any
end

function paths.deep_equals(a: any, b: any): boolean
	if a == b then
		return true
	elseif type(a) ~= "table" or type(b) ~= "table" then
		return false
	end

	for key, item in a do
		if not paths.deep_equals(item, b[key]) then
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

function paths.filter(value: any, path: { any }, view: View, shared: Keys, private: Keys): (any, boolean)
	const seen = visibility(path, view, shared, private)
	if seen == "none" then
		return nil, false
	elseif seen == "all" or type(value) ~= "table" then
		return paths.deep_copy(value), true
	end

	const copy = {}
	for key, item in value do
		const child = table.clone(path)
		table.insert(child, key)

		const kept, sent = paths.filter(item, child, view, shared, private)
		if sent then
			copy[key] = kept
		end
	end

	return copy, true
end

function paths.sends_whole(path: { any }, view: View, shared: Keys, private: Keys): boolean
	return visibility(path, view, shared, private) == "all"
end

function paths.get(data: any, path: { any }): any
	local pointer = data
	for _, key in path do
		if type(pointer) ~= "table" then
			return nil
		end

		pointer = pointer[key]
	end

	return pointer
end

function paths.parent_of(data: any, path: { any }, level: number): any
	local pointer = data
	for index = 1, #path - 1 do
		pointer = pointer[path[index]]

		if type(pointer) ~= "table" then
			error(`there is no table at "{paths.to_string(table.move(path, 1, index, 1, {}))}"`, level)
		end
	end

	return pointer
end

function paths.table_at(data: any, path: { any }, level: number): any
	const value = paths.get(data, path)
	if type(value) ~= "table" then
		error(`there is no table at "{paths.to_string(path)}"`, level)
	end

	return value
end

return paths

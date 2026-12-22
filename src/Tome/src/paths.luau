--!strict

const paths = {}

function paths.normalize(path: any, method: string, level: number): { any }
	if type(path) == "string" then
		if path == "" then
			error(`{method} takes a path, got an empty string`, level + 1)
		end

		return string.split(path, "/")
	elseif type(path) == "table" then
		if #path == 0 then
			error(`{method} takes a path, got an empty table`, level + 1)
		end

		return table.clone(path)
	end

	error(`{method} takes a path, a string or a table, got a {typeof(path)}`, level + 1)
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

function paths.parent(data: any, path: { any }): (any, string?)
	local pointer = data
	for index = 1, #path - 1 do
		pointer = pointer[path[index]]

		if type(pointer) ~= "table" then
			return nil, paths.to_string(table.move(path, 1, index, 1, {}))
		end
	end

	return pointer, nil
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

return paths

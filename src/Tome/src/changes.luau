--!strict

const paths = require("./paths")

export type Kind = "set" | "update" | "increment" | "decrement" | "insert" | "remove" | "reset"

export type Change = {
	kind: Kind,
	path: { any },
	value: any,
	index: number?,
}

const changes = {}

function changes.apply(data: any, change: Change): (boolean, string?, number?)
	const path = change.path
	const kind = change.kind

	if kind == "set" or kind == "update" or kind == "reset" then
		const parent, missing = paths.parent(data, path)
		if parent == nil then
			return false, `there is no table at "{missing}"`, nil
		end

		parent[path[#path]] = paths.deep_copy(change.value)
		return true, nil, nil
	elseif kind == "increment" or kind == "decrement" then
		const parent, missing = paths.parent(data, path)
		if parent == nil then
			return false, `there is no table at "{missing}"`, nil
		end

		const current = parent[path[#path]]
		if type(current) ~= "number" then
			return false, `{kind} needs a number at "{paths.to_string(path)}", there is a {typeof(current)}`, nil
		end

		parent[path[#path]] = if kind == "increment" then current + change.value else current - change.value
		return true, nil, nil
	end

	const array = paths.get(data, path)
	if type(array) ~= "table" then
		return false, `there is no array at "{paths.to_string(path)}"`, nil
	end

	if kind == "insert" then
		const index = change.index or #array + 1
		if index < 1 or index > #array + 1 or index % 1 ~= 0 then
			return false, `insert takes an index from 1 to {#array + 1}, got {index}`, nil
		end

		table.insert(array, index, paths.deep_copy(change.value))
		return true, nil, index
	end

	const index = change.index :: number
	if index < 1 or index > #array or index % 1 ~= 0 then
		return false, `remove takes an index from 1 to {#array}, got {index}`, nil
	end

	table.remove(array, index)
	return true, nil, nil
end

function changes.apply_all(data: any, list: { Change }): (any, string?)
	const copy = paths.deep_copy(data)
	for _, change in list do
		const ok, reason = changes.apply(copy, change)
		if not ok then
			return nil, reason
		end
	end

	return copy, nil
end

function changes.schema_at(schema: any, path: { any }): (any, boolean)
	local node = schema
	for _, key in path do
		const fields = node._fields
		if fields == nil then
			return nil, true
		end

		node = fields[key]

		if node == nil then
			return nil, false
		end
	end

	return node, true
end

return changes

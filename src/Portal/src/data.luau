--!strict

const UNSENDABLE: { [string]: true } = {
	["function"] = true,
	thread = true,
	Instance = true,
	RBXScriptSignal = true,
	RBXScriptConnection = true,
	SharedTable = true,
	InputObject = true,
	RaycastParams = true,
	RaycastResult = true,
	userdata = true,
}

const function problem_of(value: any, path: string, parents: { [any]: true }): string?
	const kind = typeof(value)
	if UNSENDABLE[kind] then
		return `{path} is a {kind}, Roblox removes it from the data`
	elseif type(value) ~= "table" then
		return nil
	end

	if parents[value] then
		return `{path} is a table that contains itself`
	end

	parents[value] = true

	const length = #value
	local numbers = 0

	for key, inner in value do
		const name = `{path}/{tostring(key)}`

		if type(key) == "number" then
			if key < 1 or key > length or key % 1 ~= 0 then
				return `{name} has a number key outside of a list, use tostring on the key`
			end

			numbers += 1
		elseif type(key) ~= "string" then
			return `{name} has a {typeof(key)} as its key, only strings and lists can be sent`
		elseif length > 0 then
			return `{path} mixes a list and string keys, Roblox only keeps the list`
		end

		const problem = problem_of(inner, name, parents)
		if problem then
			return problem
		end
	end

	if numbers < length then
		return `{path} is a list with a nil in it`
	end

	parents[value] = nil
	return nil
end

const function check(value: any): string?
	return problem_of(value, "data", {})
end

return table.freeze({
	check = check,
})

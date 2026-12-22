--!strict

export type Entry = {
	name: string,
	path: string,
	module: any,
	priority: number,
	dependencies: { any },
}

const order = {}

const function find(entries: { Entry }, dependency: any): Entry?
	for _, entry in entries do
		if entry.module == dependency or entry.name == dependency then
			return entry
		end
	end

	return nil
end

function order.resolve(entries: { Entry }, entry: Entry): { Entry }
	const found = {}
	for _, dependency in entry.dependencies do
		const other = find(entries, dependency)
		if other then
			table.insert(found, other)
		end
	end

	return found
end

function order.sort(entries: { Entry }): ({ Entry }?, string?)
	const places: { [Entry]: number } = {}
	for index, entry in entries do
		places[entry] = index
		for _, dependency in entry.dependencies do
			if not find(entries, dependency) then
				const said = if type(dependency) == "string" then `"{dependency}"` else "a module"
				return nil, `{entry.path} depends on {said}, which is not added`
			end
		end
	end

	const queue = table.clone(entries)
	table.sort(queue, function(a: any, b: any): boolean
		if a.priority ~= b.priority then
			return a.priority > b.priority
		end

		return places[a] < places[b]
	end)

	const sorted: { Entry } = {}
	const placed: { [Entry]: boolean } = {}
	const trail: { Entry } = {}

	local function place(entry: Entry): string?
		if placed[entry] then
			return nil
		end

		const start = table.find(trail, entry)
		if start then
			const names = {}
			for index = start, #trail do
				table.insert(names, trail[index].name)
			end

			table.insert(names, entry.name)
			return `modules depend on each other: {table.concat(names, " -> ")}`
		end

		table.insert(trail, entry)
		for _, dependency in order.resolve(entries, entry) do
			const problem = place(dependency)
			if problem then
				return problem
			end
		end

		table.remove(trail)

		placed[entry] = true
		table.insert(sorted, entry)

		return nil
	end

	for _, entry in queue do
		const problem = place(entry)
		if problem then
			return nil, problem
		end
	end

	return sorted, nil
end

return order

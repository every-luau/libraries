--!strict

const Connection = require(script.Parent.Parent.Connection)
const Thread = require(script.Parent.Parent.Thread)

const paths = require("./paths")

export type Op = {
	k: "set" | "values" | "insert" | "remove" | "reset",
	p: { any }?,
	v: any,
	i: number?,
}

type Kind = "value" | "values" | "inserted" | "removed"

type Watcher = { kind: Kind, path: { any }, callback: (...any) -> () }

export type Store = {
	data: any,
	watchers: { Watcher },
	data_watchers: { (new: any, old: any) -> () },
}

const store = {}

function store.new(data: any): Store
	return {
		data = data,
		watchers = {},
		data_watchers = {},
	}
end

function store.observe(self: Store, kind: Kind, path: { any }, callback: (...any) -> ()): Connection.Connection
	const watcher: Watcher = { kind = kind, path = path, callback = callback }
	table.insert(self.watchers, watcher)

	return Connection.new(function()
		const index = table.find(self.watchers, watcher)
		if index then
			table.remove(self.watchers, index)
		end
	end)
end

function store.observe_data(self: Store, callback: (new: any, old: any) -> ()): Connection.Connection
	table.insert(self.data_watchers, callback)

	return Connection.new(function()
		const index = table.find(self.data_watchers, callback)
		if index then
			table.remove(self.data_watchers, index)
		end
	end)
end

const function make_table(self: Store, path: { any }): { [any]: any }
	if type(self.data) ~= "table" then
		self.data = {}
	end

	local pointer = self.data
	for _, key in path do
		local next_pointer = pointer[key]
		if type(next_pointer) ~= "table" then
			next_pointer = {}
			pointer[key] = next_pointer
		end

		pointer = next_pointer
	end

	return pointer
end

function store.apply(self: Store, op: Op): any
	const path = op.p or {}

	const before: { [Watcher]: any } = {}
	const copies: { [string]: any } = {}

	for _, watcher in self.watchers do
		if watcher.kind ~= "value" and watcher.kind ~= "values" then
			continue
		end

		if not (paths.is_under(watcher.path, path) or paths.is_under(path, watcher.path)) then
			continue
		end

		const key = paths.to_string(watcher.path)
		if copies[key] == nil then
			copies[key] = { paths.deep_copy(paths.get(self.data, watcher.path)) }
		end

		before[watcher] = copies[key][1]
	end

	const old_data = if #self.data_watchers > 0 then paths.deep_copy(self.data) else nil
	local result: any = nil

	if op.k == "reset" or (op.k == "set" and #path == 0) then
		self.data = op.v
	elseif op.k == "set" then
		const parent = make_table(self, table.move(path, 1, #path - 1, 1, {}))
		parent[path[#path]] = op.v
	elseif op.k == "values" then
		const target = make_table(self, path)
		for key, value in op.v do
			target[key] = value
		end
	elseif op.k == "insert" then
		const target = make_table(self, path)
		result = op.i or #target + 1

		table.insert(target, result, op.v)
	elseif op.k == "remove" then
		const target = make_table(self, path)
		result = table.remove(target, op.i)
	end

	for _, watcher in table.clone(self.watchers) do
		if watcher.kind == "value" or watcher.kind == "values" then
			if before[watcher] == nil and not (paths.is_under(watcher.path, path) or paths.is_under(path, watcher.path)) then
				continue
			end

			const old = before[watcher]
			const new = paths.get(self.data, watcher.path)

			if not paths.deep_equals(old, new) then
				Thread(watcher.callback, new, old)
			end
		elseif (op.k == "insert" and watcher.kind == "inserted") or (op.k == "remove" and watcher.kind == "removed") then
			if paths.equals(watcher.path, path) then
				Thread(watcher.callback, op.i or result, if op.k == "insert" then op.v else result)
			end
		end
	end

	for _, callback in table.clone(self.data_watchers) do
		Thread(callback, self.data, old_data)
	end

	return result
end

return store

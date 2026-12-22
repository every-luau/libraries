--!strict

const Atom = require(script.Parent.Parent.Atom)
const Stream = require(script.Parent.Parent.Stream)
const Void = require(script.Parent.Parent.Void)

const apply = require("./apply")

type Atom<T> = Atom.Atom<T>
type Stream<T> = Stream.Stream<T>
type Void = Void.Void

export type Child = Instance | Stream<any> | nil

const function owned(render: (void: Void) -> Child): Stream<any>
	return Stream.new(function(emit: (any) -> (), void: Void)
		const made = render(void)
		if typeof(made) == "Instance" then
			void:add(made)
		end

		emit(made)
	end)
end

const function check_render(render: any, said: string)
	if type(render) ~= "function" then
		error(`[Design] {said} needs a function that makes the child, got {typeof(render)}`, 0)
	end
end

const function show(condition: any, render: (void: Void) -> Child, fallback: ((void: Void) -> Child)?): Stream<any>
	check_render(render, "Design.show")

	if fallback ~= nil then
		check_render(fallback, "Design.show")
	end

	return apply
		.stream_of(condition)
		:map(function(value: any): boolean
			return not not value
		end)
		:changed()
		:switch(function(shown: boolean)
			const pick = if shown then render else fallback
			return if pick then owned(pick) else Stream.of(nil)
		end)
end

const function switch(source: any, cases: { [any]: (void: Void) -> Child }, fallback: ((void: Void) -> Child)?): Stream<any>
	if type(cases) ~= "table" then
		error(`[Design] Design.switch needs a table of cases, got {typeof(cases)}`, 0)
	end

	return apply.stream_of(source):changed():switch(function(value: any)
		const pick = (if value ~= nil then cases[value] else nil) or fallback
		return if pick then owned(pick) else Stream.of(nil)
	end)
end

const function single(source: any): Stream<any>
	return apply.stream_of(source):switch(function(value: any)
		return Stream.new(function(emit: (any) -> (), void: Void)
			if typeof(value) == "Instance" then
				void:add(value)
			end

			emit(value)
		end)
	end)
end

type Row = {
	void: Void,
	instance: Instance,
	item: Atom<any>,
	index: Atom<number>,
}

const function make_row(render: (item: Atom<any>, index: Atom<number>, void: Void) -> Instance, item: any, position: number, said: string): Row
	const row_void = Void.new()
	const item_atom = Atom.new(item)
	const index_atom = Atom.new(position)

	const instance = render(item_atom, index_atom, row_void)
	if typeof(instance) ~= "Instance" then
		row_void:clean()
		error(`[Design] the row of {said} must return an Instance, got a {typeof(instance)}`, 0)
	end

	row_void:add(instance)
	return { void = row_void, instance = instance, item = item_atom, index = index_atom }
end

const function check_list(list: any, said: string)
	if type(list) ~= "table" then
		error(`[Design] {said} needs lists, got a {typeof(list)}`, 0)
	end
end

const function keyed<T>(
	items: any,
	key_of: (item: T) -> any,
	render: (item: Atom<T>, index: Atom<number>, void: Void) -> Instance
): Stream<{ Instance }>
	if type(key_of) ~= "function" or type(render) ~= "function" then
		error("[Design] Design.keyed needs a function for the key and one for the row", 0)
	end

	const source = apply.stream_of(items)
	return Stream.new(function(emit: ({ Instance }) -> (), void: Void)
		const rows: { [any]: Row } = {}
		void:add(function()
			for _, row in rows do
				row.void:clean()
			end

			table.clear(rows)
		end)

		void:add(source:listen(function(list: { T })
			check_list(list, "Design.keyed")

			const order: { any } = {}
			const values: { [any]: T } = {}

			for _, item in list do
				const key = key_of(item)
				if key == nil then
					error("[Design] Design.keyed got nil as the key of an item", 0)
				elseif values[key] ~= nil then
					warn(`[Design] Design.keyed got the key {tostring(key)} twice, only the first row is kept`)
					continue
				end

				values[key] = item
				table.insert(order, key)
			end

			for key, row in rows do
				if values[key] == nil then
					rows[key] = nil
					row.void:clean()
				end
			end

			const instances: { Instance } = {}
			for position, key in order do
				local row = rows[key]
				if row then
					row.item:set(values[key])
					row.index:set(position)
				else
					row = make_row(render :: any, values[key], position, "Design.keyed")
					rows[key] = row
				end

				table.insert(instances, (row :: Row).instance)
			end

			emit(instances)
		end))
	end)
end

const function each<T>(items: any, render: (item: Atom<T>, index: Atom<number>, void: Void) -> Instance): Stream<{ Instance }>
	if type(render) ~= "function" then
		error("[Design] Design.each needs a function for the row", 0)
	end

	const source = apply.stream_of(items)
	return Stream.new(function(emit: ({ Instance }) -> (), void: Void)
		const rows: { Row } = {}
		void:add(function()
			for _, row in rows do
				row.void:clean()
			end

			table.clear(rows)
		end)

		void:add(source:listen(function(list: { T })
			check_list(list, "Design.each")
			const count = #list

			for position = #rows, count + 1, -1 do
				rows[position].void:clean()
				rows[position] = nil
			end

			const instances: { Instance } = {}
			for position = 1, count do
				local row = rows[position]
				if row then
					row.item:set(list[position])
				else
					row = make_row(render :: any, list[position], position, "Design.each")
					rows[position] = row
				end

				table.insert(instances, row.instance)
			end

			emit(instances)
		end))
	end)
end

return table.freeze({
	show = show,
	switch = switch,
	single = single,
	keyed = keyed,
	each = each,
	owned = owned,
})

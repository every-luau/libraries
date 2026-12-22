--!strict

const Future = require(script.Parent.Parent.Future)
const Stream = require(script.Parent.Parent.Stream)
const Void = require(script.Parent.Parent.Void)

const keys = require("./keys")

type Stream<T> = Stream.Stream<T>
type Void = Void.Void

export type Props = { [any]: any }

export type Action = {
	read callback: (instance: Instance, void: Void) -> any,
	read priority: number,
}

const ActionClass = {}
ActionClass.__index = ActionClass
table.freeze(ActionClass)

const function action(callback: (instance: Instance, void: Void) -> any, priority: number?): Action
	if type(callback) ~= "function" then
		error(`[Design] Design.action needs a function, got {typeof(callback)}`, 0)
	elseif priority ~= nil and type(priority) ~= "number" then
		error(`[Design] Design.action needs a number as its priority, got {typeof(priority)}`, 0)
	end

	return table.freeze(setmetatable({ callback = callback, priority = priority or 0 }, ActionClass)) :: any
end

const function is_action(value: any): boolean
	return type(value) == "table" and getmetatable(value) == ActionClass
end

const UNSET = newproxy()

const function is_instance_of(value: any, class_name: string): boolean
	return typeof(value) == "Instance" and (value :: Instance):IsA(class_name)
end

const function to_handler(target: any, what: string): (...any) -> ()
	if type(target) == "function" then
		return target
	elseif is_instance_of(target, "ValueBase") then
		return function(value: any)
			target.Value = value
		end
	elseif type(target) == "table" and type(target.set) == "function" then
		return function(value: any)
			(target :: any):set(value)
		end
	elseif type(target) == "table" and type(target.fire) == "function" then
		return function(...: any)
			(target :: any):fire(...)
		end
	end

	error(`[Design] {what} needs a function, an Atom, a Signal or a ValueBase, got a {typeof(target)}`, 0)
end

const function is_dynamic(value: any): boolean
	return Stream.is(value) or is_instance_of(value, "ValueBase") or Future.is(value)
end

const function stream_of(source: any): Stream<any>
	if Future.is(source) then
		return Stream.new(function(emit: (any) -> (), void: Void)
			local alive = true
			void:add(function()
				alive = false
			end)

			source:after(function(value: any)
				if alive then
					emit(value)
				end
			end)
		end)
	end

	return Stream.from(source)
end

const function follow(stream: Stream<any>, listener: (...any) -> (), void: Void)
	void:add(stream:listen(listener))
end

const function bind_property(instance: Instance, name: string, value: any, void: Void)
	const target = instance :: any

	if not is_dynamic(value) then
		target[name] = value
		return
	end

	local last: any = UNSET
	follow(stream_of(value), function(new: any)
		if new ~= last then
			last = new
			target[name] = new
		end
	end, void)
end

--[ CHILDREN ]--

local function children_of(source: any): Stream<{ Instance }>
	if source == nil or source == false then
		return Stream.of({})
	elseif is_instance_of(source, "ObjectValue") then
		return Stream.property(source, "Value"):map(function(value: Instance?)
			return if value then { value } else {}
		end)
	elseif typeof(source) == "Instance" then
		return Stream.of({ source })
	elseif Stream.is(source) or Future.is(source) then
		return stream_of(source):switch(children_of)
	elseif type(source) == "table" and getmetatable(source) == nil then
		const parts: { Stream<{ Instance }> } = {}
		for _, child in source do
			table.insert(parts, children_of(child))
		end

		if #parts == 0 then
			return Stream.of({})
		end

		table.insert(parts, function(...: { Instance }): { Instance }
			const all: { Instance } = {}
			for index = 1, select("#", ...) do
				for _, child in (select(index, ...)) :: { Instance } do
					table.insert(all, child)
				end
			end

			return all
		end :: any)

		return Stream.combine(table.unpack(parts :: { any }))
	end

	error(`[Design] a child must be an Instance, a stream, a future or a list of them, got a {typeof(source)}`, 0)
end

const function bind_children(instance: Instance, source: any, void: Void)
	local current: { Instance } = {}
	follow(children_of(source), function(children: { Instance })
		const ordered = #children > 1

		for _, old in current do
			if old.Parent == instance and not table.find(children, old) then
				old.Parent = nil
			end
		end

		for position, child in children do
			if ordered and child:IsA("GuiObject") then
				(child :: any).LayoutOrder = position
			end

			child.Parent = instance
		end

		current = children
	end, void)

	void:add(function()
		for _, old in current do
			if old.Parent == instance then
				old.Parent = nil
			end
		end
	end)
end

--[ TAGS ]--

const function tag_list(value: any): { string }
	if value == nil then
		return {}
	elseif type(value) == "string" then
		return { value }
	elseif type(value) == "table" then
		for _, tag in value do
			if type(tag) ~= "string" then
				error(`[Design] Design.tags needs strings, got a {typeof(tag)}`, 0)
			end
		end

		return value
	end

	error(`[Design] Design.tags needs a string or a list of them, got a {typeof(value)}`, 0)
end

const function bind_tags(instance: Instance, value: any, void: Void)
	local added: { string } = {}
	const function set(tags: { string })
		for _, tag in added do
			if not table.find(tags, tag) then
				instance:RemoveTag(tag)
			end
		end

		const kept = {}
		for _, tag in tags do
			if not instance:HasTag(tag) or table.find(added, tag) then
				instance:AddTag(tag)
				table.insert(kept, tag)
			end
		end

		added = kept
	end

	if is_dynamic(value) then
		follow(stream_of(value), function(new: any)
			set(tag_list(new))
		end, void)
	else
		set(tag_list(value))
	end

	void:add(function()
		set({})
	end)
end

--[ APPLYING ]--

local apply_to: (instance: Instance, props: Props, void: Void, actions: { Action }) -> ()

const function add_child(instance: Instance, value: any, void: Void, actions: { Action })
	if value == nil or value == false then
		return
	elseif typeof(value) == "Instance" and not is_instance_of(value, "ObjectValue") then
		value.Parent = instance
		void:add(value)
	elseif is_action(value) then
		table.insert(actions, value)
	elseif type(value) == "function" then
		table.insert(actions, action(value))
	elseif type(value) == "table" and getmetatable(value) == nil then
		(apply_to :: any)(instance, value, void, actions)
	else
		bind_children(instance, value, void)
	end
end

const function apply_key(instance: Instance, key: any, value: any, void: Void, actions: { Action })
	const kind = key.kind
	const target = instance :: any

	if kind == "event" then
		const ok, signal = pcall(function()
			return target[key.name]
		end)

		if not ok or typeof(signal) ~= "RBXScriptSignal" then
			error(`[Design] {instance.ClassName} has no event {key.name}`, 0)
		end

		void:add(signal:Connect(to_handler(value, tostring(key))))
	elseif kind == "change" then
		follow(Stream.property(instance, key.name), to_handler(value, tostring(key)), void)
	elseif kind == "attribute" then
		if is_dynamic(value) then
			follow(stream_of(value), function(new: any)
				instance:SetAttribute(key.name, new)
			end, void)
		else
			instance:SetAttribute(key.name, value)
		end
	elseif kind == "tags" then
		bind_tags(instance, value, void)
	elseif kind == "children" then
		add_child(instance, value, void, actions)
	elseif kind == "ref" then
		const result = (to_handler(value, "Design.ref") :: any)(instance)
		if result ~= nil and type(value) == "function" then
			void:add(result)
		end
	elseif kind == "cleanup" then
		if type(value) == "table" and getmetatable(value) == nil then
			for _, each in value do
				void:add(each)
			end
		else
			void:add(value)
		end
	end
end

apply_to = function(instance: Instance, props: Props, void: Void, actions: { Action })
	const target = instance :: any
	local parent: any = nil
	local has_parent = false

	for key, value in props do
		if key == "Parent" then
			parent = value
			has_parent = true
		elseif type(key) == "string" then
			if typeof(target[key]) == "RBXScriptSignal" then
				void:add(target[key]:Connect(to_handler(value, `{instance.ClassName}.{key}`)))
			else
				bind_property(instance, key, value, void)
			end
		elseif type(key) == "number" then
			add_child(instance, value, void, actions)
		elseif keys.is(key) then
			apply_key(instance, key, value, void, actions)
		elseif type(key) == "function" then
			follow(Stream.from((key :: any)(instance)), to_handler(value, "a function key"), void)
		elseif Stream.is(key) or typeof(key) == "RBXScriptSignal" or type(key) == "table" then
			follow(Stream.from(key), to_handler(value, "a stream or signal key"), void)
		else
			error(`[Design] a key of props must be a name, a number, a Design key, a stream or a signal, got a {typeof(key)}`, 0)
		end
	end

	if has_parent then
		table.insert(actions, action(function(_: Instance, own: Void)
			if typeof(parent) == "Instance" and not is_instance_of(parent, "ObjectValue") then
				instance.Parent = parent
			elseif parent ~= nil then
				follow(children_of(parent), function(list: { Instance })
					instance.Parent = list[1]
				end, own)
			else
				instance.Parent = nil
			end

			return nil
		end, -math.huge))
	end
end

const function apply(instance: Instance, props: Props, void: Void)
	const actions: { Action } = {}
	apply_to(instance, props, void, actions)
	const order: { [Action]: number } = {}

	for index, each in actions do
		order[each] = index
	end

	table.sort(actions, function(a: Action, b: Action): boolean
		if a.priority ~= b.priority then
			return a.priority > b.priority
		end

		return order[a] < order[b]
	end)

	for _, each in actions do
		const result = each.callback(instance, void)
		if result ~= nil then
			void:add(result)
		end
	end
end

return table.freeze({
	apply = apply,
	action = action,
	is_action = is_action,
	stream_of = stream_of,
	children_of = children_of,
	to_handler = to_handler,
})

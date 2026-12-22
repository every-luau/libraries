--!strict
--[=[
	@class Design

	Design builds reactive UI out of props, with streams, atoms, special keys, actions, control flow, keyed lists, springs and tweens

	[Design.create] makes an instance out of props, and calling the module
	applies props to one you already have. a property given an [Atom], a
	[Stream], a Future or a ValueBase follows it, and only that property is
	written when it changes. everything an instance starts goes away with it

	```lua
	local Design = require(path.to.Design)

	local count = Design.atom(0)
	local hovered = Design.atom(false)

	local button = Design.create "TextButton" {
		Size = Design.spring(Design.computed(hovered, function(is_hovered)
			return if is_hovered then UDim2.fromOffset(220, 55) else UDim2.fromOffset(200, 50)
		end)),
		Text = Design.computed(count, function(clicks)
			return `clicked {clicks} times`
		end),

		[Design.event "MouseEnter"] = function()
			hovered:set(true)
		end,
		[Design.event "MouseLeave"] = function()
			hovered:set(false)
		end,
		Activated = function()
			count:increment(1)
		end,
		[Design.attribute "Clicks"] = count,
		[Design.tags] = { "Button" },

		Design.create "UICorner" { CornerRadius = UDim.new(0, 8) },
		Design.show(Design.computed(count, function(clicks)
			return clicks >= 10
		end), function()
			return Design.make("TextLabel", { Text = "10 clicks!" })
		end),

		Parent = screen_gui,
	}

	-- a stream: nothing is made until something listens
	local connection = button:listen(function(instance) end)
	connection:disconnect()
	```

	## What props hold

	| key | value | does |
	| --- | --- | --- |
	| a property name | a value, [Atom], [Stream], Future or ValueBase | sets the property, and follows a value that changes |
	| an event name, or [Design.event] | a function, [Atom], Signal or ValueBase | connects the event: calls, sets or fires the value |
	| [Design.change] | a function, [Atom], Signal or ValueBase | gets every value of a property, for two way bindings |
	| [Design.attribute] | a value or one that changes | sets an attribute |
	| [Design.tags] | a tag, a list, or one that changes | adds tags, and removes the ones that leave |
	| a number, or [Design.children] | a child | parents it, see below |
	| [Design.ref] | a function, [Atom] or ValueBase | gets the instance |
	| [Design.cleanup] | anything a Void takes, or a list | cleans it with the instance |
	| a stream, a signal, or a function of the instance giving one | a handler | calls the handler with what it gives |
	| `Parent` | an instance, or one that changes | set last, after the actions |

	a child is an instance, a stream of instances or of lists of them like
	[Design.create], [Design.show] or [Design.keyed] give, a Future, an action
	(a function, or [Design.action]), a table of more props, or nil and false
	which are skipped. an instance given as is goes with the props, and one
	that leaves a stream is taken out. the children of a list get their
	`LayoutOrder` from their place in it

	children under number keys share their table with the properties, which
	the MixedTable lint warns about. `[Design.children] = { ... }` keeps them
	apart

	instances Design makes start with [Design.set_defaults]: no borders, a
	ScreenGui that does not reset on spawn, buttons that do not darken on their
	own, and labels with no background
]=]

const Atom = require(script.Parent.Atom)
const Connection = require(script.Parent.Connection)
const Stream = require(script.Parent.Stream)
const Void = require(script.Parent.Void)

const animate = require("@self/animate")
const apply_module = require("@self/apply")
const defaults = require("@self/defaults")
const flow = require("@self/flow")
const keys = require("@self/keys")

export type Connection = Connection.Connection
export type Void = Void.Void
export type Stream<T> = Stream.Stream<T>
export type Atom<T> = Atom.Atom<T>
export type Props = apply_module.Props
export type Action = apply_module.Action
export type Key = keys.Key
export type Child = flow.Child

--[ INSTANCES ]--

--[=[
	@within Design
	@function apply
	@param instance Instance
	@param props { [any]: any }
	@return Connection

	applies `props` to an instance you already have, and returns a
	[Connection] that undoes them: it disconnects what they connected, and
	destroys the children they made. calling the module does the same

	```lua
	local connection = Design(workspace.Door, {
		Transparency = Design.spring(Design.computed(open, function(is_open)
			return if is_open then 1 else 0
		end)),
		[Design.tags] = "Door",
	})
	```
]=]
const function apply(instance: Instance, props: Props): Connection
	if typeof(instance) ~= "Instance" then
		error(`[Design] Design.apply needs an Instance, got a {typeof(instance)}`, 0)
	elseif type(props) ~= "table" then
		error(`[Design] Design.apply needs a table of props, got a {typeof(props)}`, 0)
	end

	const void = Void.new()
	apply_module.apply(instance, props, void)

	return Connection.new(void)
end

const function create_stream(class_name: string, props: Props): Stream<Instance>
	if type(props) ~= "table" then
		error(`[Design] Design.create needs a table of props, got a {typeof(props)}`, 0)
	end

	return Stream.new(function(emit: (Instance) -> (), void: Void)
		const instance = Instance.new(class_name)
		void:add(instance)

		defaults.apply(instance, class_name)
		apply_module.apply(instance, props, void)

		emit(instance)
	end)
end

--[=[
	@within Design
	@function create
	@param class_name string
	@param props { [any]: any }?
	@return Stream<Instance> | ({ [any]: any }) -> Stream<Instance>

	a stream that makes a `class_name` instance each time something listens,
	applies `props` to it and gives it. once the listener leaves, the props
	are undone and the instance destroyed. as a child, it is made with its
	parent and destroyed with it

	without `props`, returns a function that takes them, so it reads like the
	tree it makes

	```lua
	local panel = Design.create "Frame" {
		Size = UDim2.fromScale(1, 1),
		Design.create "TextLabel" { Text = "hi" },
		Parent = screen_gui,
	}
	panel:listen(function(frame) end)
	```
]=]
const function create(class_name: string, props: Props?): any
	if type(class_name) ~= "string" then
		error(`[Design] Design.create needs a class name, got {typeof(class_name)}`, 0)
	end

	if props == nil then
		return function(later: Props): Stream<Instance>
			return create_stream(class_name, later)
		end
	end

	return create_stream(class_name, props)
end

--[=[
	@within Design
	@function make
	@param class_name string
	@param props { [any]: any }
	@param void Void?
	@return Instance

	makes a `class_name` instance with `props` applied, right away. with a
	[Void], the props are undone and the instance destroyed when it is
	cleaned, so it fits the rows of [Design.keyed] and the callbacks of
	[Design.show]. without one, the instance lives as long as it is not
	destroyed

	```lua
	local label = Design.make("TextLabel", { Text = "hi", Parent = frame })
	```
]=]
const function make(class_name: string, props: Props, void: Void?): Instance
	if type(class_name) ~= "string" then
		error(`[Design] Design.make needs a class name, got {typeof(class_name)}`, 0)
	end

	const instance = Instance.new(class_name)
	const own = if void then void:extend() else Void.new()

	defaults.apply(instance, class_name)
	apply_module.apply(instance, props or {}, own)

	if void then
		own:add(instance)
	else
		own:add(instance.Destroying:Connect(function()
			own:clean()
		end))
	end

	return instance
end

--[=[
	@within Design
	@function find
	@param name string
	@param class_name string?
	@return ({ [any]: any }) -> Action

	an action that applies props to the child named `name` of the instance,
	while it is there, for children made somewhere else like in Studio

	```lua
	Design(template:Clone(), {
		Design.find "Title" { Text = title },
		Design.find("Icon", "ImageLabel") { Image = icon },
	})
	```
]=]
const function find(name: string, class_name: string?): (props: Props) -> Action
	if type(name) ~= "string" then
		error(`[Design] Design.find needs a name, got {typeof(name)}`, 0)
	end

	return function(props: Props): Action
		if type(props) ~= "table" then
			error(`[Design] Design.find needs a table of props, got {typeof(props)}`, 0)
		end

		return apply_module.action(function(instance: Instance, void: Void)
			local current: Void? = nil
			void:add(Stream.child(instance, name, class_name):listen(function(found: Instance?)
				if current then
					current:clean()
					current = nil
				end

				if found then
					const own = Void.new()
					current = own
					apply_module.apply(found, props, own)
				end
			end))

			void:add(function()
				if current then
					current:clean()
				end
			end)

			return nil
		end)
	end
end

--[=[
	@within Design
	@function root
	@param callback (void: Void) -> ()
	@return Connection

	calls `callback` with a [Void] and returns a [Connection] that cleans it,
	to tie a whole screen to one lifetime

	```lua
	local hud = Design.root(function(void)
		void:add(Design.create "ScreenGui" { Parent = player_gui }:listen(function() end))
		void:add(Design(workspace.Sign, { [Design.tags] = "Sign" }))
	end)
	hud:disconnect()
	```
]=]
const function root(callback: (void: Void) -> ()): Connection
	if type(callback) ~= "function" then
		error(`[Design] Design.root needs a function, got {typeof(callback)}`, 0)
	end

	const void = Void.new()
	callback(void)

	return Connection.new(void)
end

--[ KEYS ]--

--[=[
	@within Design
	@function event
	@param name string
	@return Key

	a key that connects its value to the event `name`: a function is called,
	an [Atom] or a ValueBase is set, a Signal is fired. an event name as a
	plain key does the same, this one makes it plain

	```lua
	Design.create "TextButton" {
		[Design.event "Activated"] = function()
			print("clicked")
		end,
	}
	```
]=]
const function event(name: string): Key
	return keys.with_name("event", name)
end

--[=[
	@within Design
	@function change
	@param name string
	@return Key

	a key that gives every value of the property `name` to its value, starting
	with the one it has: a function is called, an [Atom] or a ValueBase is set

	```lua
	local text = Design.atom("")
	Design.create "TextBox" {
		Text = text,
		[Design.change "Text"] = text,
		[Design.change "AbsoluteSize"] = function(size)
			print(size)
		end,
	}
	```
]=]
const function change(name: string): Key
	return keys.with_name("change", name)
end

--[=[
	@within Design
	@function attribute
	@param name string
	@return Key

	a key that sets the attribute `name` to its value, or to every value of
	one that changes

	```lua
	Design(part, { [Design.attribute "Owner"] = owner_id })
	```
]=]
const function attribute(name: string): Key
	return keys.with_name("attribute", name)
end

--[=[
	@within Design
	@prop tags Key

	a key that adds the tags of its value: a tag, a list of them, or one of
	those that changes. a tag that leaves is removed, and so are the ones
	Design added once the props are undone

	```lua
	Design(part, { [Design.tags] = { "Lava", "Hazard" } })
	```
]=]

--[=[
	@within Design
	@prop children Key

	a key whose value is a child, the same as a number key. for a list of
	children kept apart from the properties

	```lua
	Design.create "Frame" {
		[Design.children] = {
			Design.create "UIListLayout" {},
			rows,
		},
	}
	```
]=]

--[=[
	@within Design
	@prop ref Key

	a key that gives the instance to its value once it is made: a function is
	called with it, and what it returns is cleaned with the instance. an
	[Atom] or an ObjectValue is set to it

	```lua
	local frame = Design.atom(nil :: Frame?)
	Design.create "Frame" { [Design.ref] = frame }
	```
]=]

--[=[
	@within Design
	@prop cleanup Key

	a key whose value is cleaned with the instance: anything a [Void] takes,
	or a list of them

	```lua
	Design.create "Frame" {
		[Design.cleanup] = RunService.Heartbeat:Connect(update),
	}
	```
]=]

--[=[
	@within Design
	@function action
	@param callback (instance: Instance, void: Void) -> any
	@param priority number? -- 0 unless given
	@return Action

	a child that runs `callback` with the instance once its properties and
	children are set, before its Parent. what it returns, and what it adds to
	the [Void], is cleaned with the instance. actions run from the highest
	priority, in the order of the props for the same one. a plain function as
	a child is an action with priority 0

	```lua
	Design.create "TextBox" {
		Design.action(function(box)
			box:CaptureFocus()
		end),
		function(frame, void)
			void:add(make_draggable(frame))
		end,
	}
	```
]=]
const function action(callback: (instance: Instance, void: Void) -> any, priority: number?): Action
	return apply_module.action(callback, priority)
end

--[ CONTROL FLOW ]--

--[=[
	@within Design
	@function show
	@param condition Atom<any> | Stream<any> | any
	@param render (void: Void) -> Child
	@param fallback ((void: Void) -> Child)?
	@return Stream<Instance?>

	a child made by `render` while `condition` is truthy, and by `fallback`
	while it is not. each switch cleans the [Void] of the last one and destroys
	the instance it made

	```lua
	Design.show(is_open, function(void)
		return Design.make("Frame", { Size = UDim2.fromScale(1, 1) }, void)
	end, function()
		return Design.make("TextLabel", { Text = "closed" })
	end)
	```
]=]
const function show(condition: any, render: (void: Void) -> Child, fallback: ((void: Void) -> Child)?): Stream<any>
	return flow.show(condition, render, fallback)
end

--[=[
	@within Design
	@function switch
	@param source Atom<any> | Stream<any> | any
	@param cases { [any]: (void: Void) -> Child }
	@param fallback ((void: Void) -> Child)?
	@return Stream<Instance?>

	a child made by the case of the value of `source`, or by `fallback` for a
	value with no case. the child is made again only when the value changes

	```lua
	Design.switch(tab, {
		shop = function()
			return Design.make("Frame", { Name = "Shop" })
		end,
		inventory = function()
			return Design.make("Frame", { Name = "Inventory" })
		end,
	})
	```
]=]
const function switch(source: any, cases: { [any]: (void: Void) -> Child }, fallback: ((void: Void) -> Child)?): Stream<any>
	return flow.switch(source, cases, fallback)
end

--[=[
	@within Design
	@function single
	@param source Stream<Instance?>
	@return Stream<Instance?>

	a child that is the latest instance of `source`. each one replaces the one
	before, which is destroyed

	```lua
	Design.single(Design.computed(item, function(value)
		return Design.make("ImageLabel", { Image = value.icon })
	end))
	```
]=]
const function single(source: any): Stream<any>
	return flow.single(source)
end

--[=[
	@within Design
	@function keyed
	@param items Atom<{ T }> | Stream<{ T }> | { T }
	@param key_of (item: T) -> any
	@param render (item: Atom<T>, index: Atom<number>, void: Void) -> Instance
	@return Stream<{ Instance }>

	children made one per key of a list. `key_of` gives what tells an item
	apart, like an id. when a key shows up, `render` makes its row with an
	[Atom] of the item and one of its place, both kept up to date while the
	key stays. when the key leaves, its [Void] is cleaned and its row
	destroyed. rows that stay keep their instance, so sorting the list or
	adding to it makes nothing again, and the rows keep the order of the list

	a key given twice keeps the first row and warns. every listener builds its
	own rows

	```lua
	Design.create "Frame" {
		Design.create "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },
		Design.keyed(players, function(player)
			return player.UserId
		end, function(player, index, void)
			return Design.make("TextLabel", {
				Text = Design.computed(player, index, function(value, place)
					return `{place}. {value.DisplayName}`
				end),
			}, void)
		end),
	}
	```
]=]
const function keyed<T>(items: any, key_of: (item: T) -> any, render: (item: Atom<T>, index: Atom<number>, void: Void) -> Instance): Stream<{ Instance }>
	return flow.keyed(items, key_of, render)
end

--[=[
	@within Design
	@function each
	@param items Atom<{ T }> | Stream<{ T }> | { T }
	@param render (item: Atom<T>, index: Atom<number>, void: Void) -> Instance
	@return Stream<{ Instance }>

	children made one per place of a list: the row at a place stays and its
	item [Atom] changes, and rows past the end of the list are destroyed. for
	lists whose items have no id, like slots or lines of text. use
	[Design.keyed] when the items move around

	```lua
	Design.each(hotbar, function(slot, index, void)
		return Design.make("ImageButton", {
			Image = Design.computed(slot, function(value)
				return value.icon
			end),
		}, void)
	end)
	```
]=]
const function each<T>(items: any, render: (item: Atom<T>, index: Atom<number>, void: Void) -> Instance): Stream<{ Instance }>
	return flow.each(items, render)
end

--[ STATE ]--

--[=[
	@within Design
	@function atom
	@param value T
	@return Atom<T>

	makes an [Atom] holding `value`: a value you set that props follow

	```lua
	local open = Design.atom(false)
	open:set(true)
	```
]=]
const function atom<T>(value: T): Atom<T>
	return Atom.new(value)
end

const function sources_and_compute(said: string, ...: any): ({ Stream<any> }, (...any) -> any)
	const count = select("#", ...)
	const compute = select(count, ...)

	if type(compute) ~= "function" then
		error(`[Design] {said} needs a function last, got {typeof(compute)}`, 0)
	end

	const sources: { Stream<any> } = {}
	for index = 1, count - 1 do
		sources[index] = apply_module.stream_of((select(index, ...)))
	end

	return sources, compute
end

--[=[
	@within Design
	@function computed
	@param ... any -- atoms, streams, futures or plain values, then a function
	@return Stream<any>

	a stream of the last argument called with the latest value of every other
	one, each time one of them changes. plain values are constants

	```lua
	local label = Design.computed(first_name, last_name, function(first, last)
		return `{first} {last}`
	end)
	```
]=]
const function computed(...: any): Stream<any>
	const sources, compute = sources_and_compute("Design.computed", ...)
	if #sources == 0 then
		return Stream.new(function(emit: (any) -> ())
			emit(compute())
		end)
	end

	const args: { any } = table.clone(sources)
	table.insert(args, compute)

	return Stream.combine(table.unpack(args))
end

--[=[
	@within Design
	@function dynamic
	@param ... any -- atoms, streams, futures or plain values, then a function
	@return Stream<any>

	like [Design.computed], but the function can return a stream, an [Atom] or
	a Future, and the result follows it, dropping the one before

	```lua
	local name = Design.dynamic(user_id, function(id)
		return Future.try(Players.GetNameFromUserIdAsync, Players, id)
	end)
	```
]=]
const function dynamic(...: any): Stream<any>
	return computed(...):switch(apply_module.stream_of)
end

--[=[
	@within Design
	@function effect
	@param ... any -- atoms, streams, futures or plain values, then a callback
	@return Connection

	calls the last argument with the latest value of every other one, then a
	[Void], each time one of them changes. the [Void] is cleaned before the
	next call and when the [Connection] is disconnected, so what the callback
	starts stops with it

	```lua
	local connection = Design.effect(selected, function(item, void)
		highlight.Adornee = item
		void:add(item.AncestryChanged:Connect(function()
			selected:set(nil)
		end))
	end)
	```
]=]
const function effect(...: any): Connection
	const sources, callback = sources_and_compute("Design.effect", ...)
	const void = Void.new()
	const current = void:extend()

	if #sources == 0 then
		callback(current)
		return Connection.new(void)
	end

	const args: { any } = table.clone(sources)
	table.insert(args, function(...: any)
		return table.pack(...)
	end)

	void:add(Stream.combine(table.unpack(args)):listen(function(values: any)
		current:clean()
		callback(table.unpack(values, 1, values.n), current)
	end))

	return Connection.new(void)
end

--[=[
	@within Design
	@interface Context
	.provide (self, value: T, callback: () -> ...any) -> ...any -- calls `callback`, during which `get` gives `value`
	.get (self) -> T -- the value of the closest `provide` under way, or the default

	a value handed down to the code that builds a tree, without passing it
	through every function. made with [Design.context]
]=]
export type Context<T> = {
	provide: <R...>(self: Context<T>, value: T, callback: () -> R...) -> R...,
	get: (self: Context<T>) -> T,
}

--[=[
	@within Design
	@function context
	@param default T
	@return Context<T>

	makes a [Context]: `provide` hands a value to the code it calls, and `get`
	reads it from there, or `default` outside of it. it is read while the
	callback runs, so read it in the functions that build the props, not in
	callbacks called later like events

	```lua
	local Theme = Design.context({ text = Color3.new(1, 1, 1) })

	local function Title(text: string)
		return Design.create "TextLabel" { Text = text, TextColor3 = Theme:get().text }
	end

	local tree = Theme:provide({ text = Color3.new(1, 0.8, 0.2) }, function()
		return Design.create "Frame" { Title("Shop") }
	end)
	```
]=]
const function context<T>(default: T): Context<T>
	const stack: { any } = {}
	const made = {}

	function made.provide(_: any, value: T, callback: () -> ...any): ...any
		if type(callback) ~= "function" then
			error(`[Design] Context:provide needs a function, got {typeof(callback)}`, 0)
		end

		table.insert(stack, value)
		const results = table.pack(pcall(callback))
		table.remove(stack)

		if not results[1] then
			error(results[2], 0)
		end

		return table.unpack(results, 2, results.n)
	end

	function made.get(_: any): T
		const count = #stack
		if count == 0 then
			return default
		end

		return stack[count]
	end

	return table.freeze(made) :: any
end

--[ ANIMATION ]--

--[=[
	@within Design
	@function spring
	@param goal Atom<T> | Stream<T> | ValueBase
	@param speed number? -- 20 unless given
	@param damping number? -- 1 unless given
	@param clock Stream<number>? -- Heartbeat unless given
	@return Stream<T>

	a stream that moves toward the latest value of `goal`, starting at the first
	one. when the goal moves, the spring keeps its speed, so a goal that moves
	again mid way turns smoothly. it moves numbers, Vector2, Vector3, UDim,
	UDim2, Color3, CFrame, Rect and NumberRange, colors through Oklab so a fade
	stays even

	`speed` is how fast it reaches the goal, and `damping` how much it bounces:
	1 stops right on the goal, below 1 bounces past it, above 1 slows down
	before it. every listener sees the same motion, and the clock only runs
	while something listens and the spring moves

	`clock` is a stream of the seconds since the last frame, the Heartbeat of
	RunService unless given. tests can give their own to move time by hand

	```lua
	Design.create "Frame" {
		Position = Design.spring(Design.computed(open, function(is_open)
			return if is_open then UDim2.fromScale(0.5, 0.5) else UDim2.fromScale(0.5, 1.5)
		end), 25, 0.8),
	}
	```
]=]
const function spring<T>(goal: any, speed: number?, damping: number?, clock: Stream<number>?): Stream<T>
	return animate.spring(goal, speed, damping, clock)
end

--[=[
	@within Design
	@function tween
	@param goal Atom<T> | Stream<T> | ValueBase
	@param info (TweenInfo | number)? -- 0.25 seconds unless given
	@param clock Stream<number>? -- Heartbeat unless given
	@return Stream<T>

	a stream that tweens toward the latest value of `goal`, starting at the
	first one. each new goal starts a tween from where the value is, with the
	time, the easing and the delay of `info`, or over `info` seconds with an
	ease out. it moves the same types as [Design.spring]

	```lua
	Design.create "Frame" {
		BackgroundTransparency = Design.tween(Design.computed(hidden, function(is_hidden)
			return if is_hidden then 1 else 0
		end), TweenInfo.new(0.3, Enum.EasingStyle.Sine)),
	}
	```
]=]
const function tween<T>(goal: any, info: (TweenInfo | number)?, clock: Stream<number>?): Stream<T>
	return animate.tween(goal, info, clock)
end

--[ DEFAULTS ]--

--[=[
	@within Design
	@function set_defaults
	@param class_name string
	@param props { [string]: any }?

	sets the properties every `class_name` instance Design makes starts with,
	before its props. nil makes them start with the Roblox defaults

	```lua
	Design.set_defaults("TextLabel", { Font = Enum.Font.GothamMedium, TextSize = 18, BackgroundTransparency = 1 })
	```
]=]
const function set_defaults(class_name: string, props: { [string]: any }?)
	defaults.set(class_name, props)
end

--[=[
	@within Design
	@function get_defaults
	@param class_name string
	@return { [string]: any }?

	returns the properties every `class_name` instance Design makes starts with
]=]
const function get_defaults(class_name: string): { [string]: any }?
	return defaults.get(class_name)
end

return table.freeze(setmetatable({
	apply = apply,
	create = create,
	make = make,
	find = find,
	root = root,
	event = event,
	change = change,
	attribute = attribute,
	tags = keys.TAGS,
	children = keys.CHILDREN,
	ref = keys.REF,
	cleanup = keys.CLEANUP,
	action = action,
	show = show,
	switch = switch,
	single = single,
	keyed = keyed,
	each = each,
	atom = atom,
	computed = computed,
	dynamic = dynamic,
	effect = effect,
	context = context,
	spring = spring,
	tween = tween,
	set_defaults = set_defaults,
	get_defaults = get_defaults,
}, {
	__call = function(_, instance: Instance, props: Props): Connection
		return apply(instance, props)
	end,
}))

--!strict

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)

const bindings = require("./binding")
const keys = require("./keys")

type Slot = keys.Slot
type KeyBinding = bindings.KeyBinding
type Connection = Connection.Connection
type Signal<T...> = Signal.Signal<T...>

type State = {
	binding: KeyBinding,
	index: number,
	at: number,
	held: { Slot }?,
	active: boolean,
	timer: thread?,
}

--[=[
	@within KeyAction
	@type Processed "unprocessed" | "processed" | "any"

	which key presses an action takes, by whether the game already used them,
	the `gameProcessedEvent` of `UserInputService.InputBegan`: a key typed in a
	text box, a click on a button, or a key the Roblox menus or chat took

	| value | takes |
	| --- | --- |
	| `"unprocessed"` | only the keys the game did not use, the default |
	| `"processed"` | only the keys the game used |
	| `"any"` | every key |
]=]
export type Processed = "unprocessed" | "processed" | "any"

export type KeyContext = {
	read _engine: Engine,
	read _name: string,
	read _order: number,
	_priority: number,
	_sink: boolean,
	_enabled: boolean,
	get_name: (self: KeyContext) -> string,
	get_priority: (self: KeyContext) -> number,
	set_priority: (self: KeyContext, priority: number) -> KeyContext,
	set_sink: (self: KeyContext, sink: boolean) -> KeyContext,
	is_sink: (self: KeyContext) -> boolean,
	set_enabled: (self: KeyContext, enabled: boolean) -> KeyContext,
	is_enabled: (self: KeyContext) -> boolean,
}

export type KeyAction = {
	read _engine: Engine,
	_context: KeyContext,
	_enabled: boolean,
	_states: { State },
	_manual: boolean,
	_sources: number,
	_processed: Processed,
	_down_at: number,
	read pressed: Signal<>,
	read released: Signal<>,
	read holding: Signal<number, number>,
	add_binding: (self: KeyAction, value: any) -> KeyAction,
	remove_binding: (self: KeyAction, value: any) -> KeyAction,
	set_bindings: (self: KeyAction, list: { any }) -> KeyAction,
	get_bindings: (self: KeyAction) -> { KeyBinding },
	set_context: (self: KeyAction, context: KeyContext | string) -> KeyAction,
	get_context: (self: KeyAction) -> KeyContext,
	set_enabled: (self: KeyAction, enabled: boolean) -> KeyAction,
	is_enabled: (self: KeyAction) -> boolean,
	set_processed: (self: KeyAction, processed: Processed) -> KeyAction,
	get_processed: (self: KeyAction) -> Processed,
	is_down: (self: KeyAction) -> boolean,
	get_progress: (self: KeyAction) -> number,
	get_hold_time: (self: KeyAction) -> number,
	press: (self: KeyAction) -> (),
	release: (self: KeyAction) -> (),
	destroy: (self: KeyAction) -> (),
}

type Capture = {
	future: any,
	pass: (KeyBinding) -> (),
}

export type Engine = {
	now: () -> number,
	down: { [string]: number },
	actions: { KeyAction },
	contexts: { [string]: KeyContext },
	contexts_made: number,
	captures: { Capture },
	capture_modifiers: { string },
}

--[ CONTEXTS ]--

const KeyContext = {}
KeyContext.__index = KeyContext

--[=[
	@class KeyContext

	a group of actions that turns on and off together, like the keys of a
	vehicle or of a menu, and that can take keys before other groups. made with
	[Input.context]

	when a key goes down, the contexts with the highest priority look at it
	first. a context that sinks keeps the keys its actions use from the
	contexts below it, so a menu that sinks takes Escape from the game while
	the game keeps the keys the menu leaves alone

	```lua
	local vehicle = Input.context("Vehicle"):set_priority(10):set_sink(true)
	local honk = Input.new("H"):set_context(vehicle)

	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		vehicle:set_enabled(seat.Occupant == humanoid)
	end)
	```

	every action starts in the `"Default"` context, with priority 0, no sink
	and enabled
]=]

--[=[
	@within KeyContext
	@method get_name
	@return string

	returns the name the context was made with
]=]
function KeyContext.get_name(self: KeyContext): string
	return self._name
end

--[=[
	@within KeyContext
	@method get_priority
	@return number

	returns the priority of the context, 0 unless set
]=]
function KeyContext.get_priority(self: KeyContext): number
	return self._priority
end

--[=[
	@within KeyContext
	@method set_priority
	@param priority number
	@return KeyContext

	sets which contexts look at a key first: the highest priority first. two
	contexts with the same priority look at it together, so one of them that
	sinks takes the key from neither
]=]
function KeyContext.set_priority(self: KeyContext, priority: number): KeyContext
	if type(priority) ~= "number" or priority ~= priority then
		error(`[Input] set_priority needs a number, got {typeof(priority)}`, 0)
	end

	self._priority = priority
	return self
end

--[=[
	@within KeyContext
	@method set_sink
	@param sink boolean
	@return KeyContext

	sets whether a key that one of its actions uses stays out of the contexts
	with a lower priority
]=]
function KeyContext.set_sink(self: KeyContext, sink: boolean): KeyContext
	self._sink = sink == true
	return self
end

--[=[
	@within KeyContext
	@method is_sink
	@return boolean

	returns whether the context keeps the keys it uses from the contexts below
]=]
function KeyContext.is_sink(self: KeyContext): boolean
	return self._sink
end

local release_action: (action: KeyAction) -> ()

--[=[
	@within KeyContext
	@method set_enabled
	@param enabled boolean
	@return KeyContext

	turns the context on or off. turning it off lets go of every action in it
	that is down, and its actions ignore keys until it is on again
]=]
function KeyContext.set_enabled(self: KeyContext, enabled: boolean): KeyContext
	enabled = enabled == true

	if self._enabled == enabled then
		return self
	end

	self._enabled = enabled

	if not enabled then
		for _, action in self._engine.actions do
			if action._context == self then
				release_action(action)
			end
		end
	end

	return self
end

--[=[
	@within KeyContext
	@method is_enabled
	@return boolean

	returns whether the context is on
]=]
function KeyContext.is_enabled(self: KeyContext): boolean
	return self._enabled
end

table.freeze(KeyContext)

const function context_of(engine: Engine, name: string): KeyContext
	if type(name) ~= "string" or name == "" then
		error(`[Input] Input.context needs a name, got {typeof(name)}`, 0)
	end

	const found = engine.contexts[name]
	if found then
		return found
	end

	engine.contexts_made += 1
	const made: KeyContext = setmetatable({
		_engine = engine,
		_name = name,
		_order = engine.contexts_made,
		_priority = 0,
		_sink = false,
		_enabled = true,
	}, KeyContext) :: any

	engine.contexts[name] = made
	return made
end

--[ ACTIONS ]--

const KeyAction = {}
KeyAction.__index = KeyAction

--[=[
	@class KeyAction

	something the player does, like Jump or Reload, that one or more bindings
	press. made with [Input.new]

	an action is down while any of its bindings holds it down, or while
	[KeyAction:press] holds it for a button on the screen. [KeyAction.pressed] fires
	when it goes down and [KeyAction.released] when it goes up, once each, however
	many bindings hold it. [KeyAction.holding] fires every frame in between

	```lua
	local sprint = Input.new():add_binding("LeftShift"):add_binding(Enum.KeyCode.ButtonL3)

	sprint.pressed:connect(function()
		humanoid.WalkSpeed = 24
	end)
	sprint.holding:connect(function(dt, held)
		stamina -= dt * 10
	end)
	sprint.released:connect(function()
		humanoid.WalkSpeed = 16
	end)
	```
]=]

--[=[
	@within KeyAction
	@prop pressed Signal<>

	fires when the action goes down
]=]

--[=[
	@within KeyAction
	@prop released Signal<>

	fires when the action goes up. an action that is turned off, or whose
	context is, goes up too
]=]

--[=[
	@within KeyAction
	@prop holding Signal<number, number>

	fires every frame while the action is down, before the frame renders, with
	the seconds since the last frame and the seconds the action has been down.
	it does not fire on the frame the action goes down, which [KeyAction.pressed]
	covers

	```lua
	local charge = Input.new("F")
	charge.holding:connect(function(dt, held)
		bar.Size = UDim2.fromScale(math.min(held / 2, 1), 1)
	end)
	```
]=]

const function add_source(action: KeyAction)
	action._sources += 1

	if action._sources == 1 then
		action._down_at = action._engine.now()
		action.pressed:fire()
	end
end

const function remove_source(action: KeyAction)
	if action._sources == 0 then
		return
	end

	action._sources -= 1

	if action._sources == 0 then
		action.released:fire()
	end
end

const function reset(action: KeyAction, state: State)
	if state.timer then
		task.cancel(state.timer)
		state.timer = nil
	end

	state.index = 1
	state.held = nil

	if state.active then
		state.active = false
		remove_source(action)
	end
end

release_action = function(action: KeyAction)
	for _, state in action._states do
		reset(action, state)
	end

	if action._manual then
		action._manual = false
		remove_source(action)
	end
end

const function is_live(action: KeyAction): boolean
	return action._enabled and action._context._enabled and table.find(action._engine.actions, action) ~= nil
end

--[=[
	@within KeyAction
	@method add_binding
	@param binding KeyBinding | string | Enum.KeyCode | Enum.UserInputType
	@return KeyAction

	adds a way to press the action: a [KeyBinding], a key or a chord as text like
	`"Ctrl+C"`, or a key as an enum item

	```lua
	local copy = Input.new():add_binding("Ctrl+C"):add_binding("Cmd+C")
	local dash = Input.new():add_binding(Input.double_tap("W"))
	```
]=]
function KeyAction.add_binding(self: KeyAction, binding: any): KeyAction
	table.insert(self._states, {
		binding = bindings.from(binding, "add_binding"),
		index = 1,
		at = 0,
		active = false,
	})

	return self
end

--[=[
	@within KeyAction
	@method remove_binding
	@param binding KeyBinding | string | Enum.KeyCode | Enum.UserInputType
	@return KeyAction

	removes the bindings that read the same as `binding`, letting go of the
	action if they held it
]=]
function KeyAction.remove_binding(self: KeyAction, binding: any): KeyAction
	const target = bindings.from(binding, "remove_binding")
	const text = target:describe()

	for index = #self._states, 1, -1 do
		const state = self._states[index]
		if state.binding.kind == target.kind and state.binding:describe() == text then
			reset(self, state)
			table.remove(self._states, index)
		end
	end

	return self
end

--[=[
	@within KeyAction
	@method set_bindings
	@param list { KeyBinding | string | Enum.KeyCode | Enum.UserInputType }
	@return KeyAction

	replaces every binding of the action, like after the player changes the
	keys in the settings
]=]
function KeyAction.set_bindings(self: KeyAction, list: { any }): KeyAction
	if type(list) ~= "table" then
		error(`[Input] set_bindings needs a list, got {typeof(list)}`, 0)
	end

	const made = {}
	for _, value in list do
		table.insert(made, bindings.from(value, "set_bindings"))
	end

	for _, state in self._states do
		reset(self, state)
	end

	table.clear(self._states)
	for _, each in made do
		table.insert(self._states, { binding = each, index = 1, at = 0, active = false })
	end

	return self
end

--[=[
	@within KeyAction
	@method get_bindings
	@return { KeyBinding }

	returns the bindings of the action, in the order they were added
]=]
function KeyAction.get_bindings(self: KeyAction): { KeyBinding }
	const result = {}
	for _, state in self._states do
		table.insert(result, state.binding)
	end

	return result
end

--[=[
	@within KeyAction
	@method set_context
	@param context KeyContext | string
	@return KeyAction

	moves the action to a [KeyContext], given as one or by its name, letting go
	of the action if it was down
]=]
function KeyAction.set_context(self: KeyAction, context: KeyContext | string): KeyAction
	const target = if type(context) == "string" then context_of(self._engine, context) else context
	if type(target) ~= "table" or getmetatable(target :: any) ~= KeyContext then
		error(`[Input] set_context needs a context or its name, got {typeof(context)}`, 0)
	end

	if target ~= self._context then
		release_action(self)
		self._context = target
	end

	return self
end

--[=[
	@within KeyAction
	@method get_context
	@return KeyContext

	returns the context of the action
]=]
function KeyAction.get_context(self: KeyAction): KeyContext
	return self._context
end

--[=[
	@within KeyAction
	@method set_enabled
	@param enabled boolean
	@return KeyAction

	turns the action on or off. turning it off lets go of it if it was down
]=]
function KeyAction.set_enabled(self: KeyAction, enabled: boolean): KeyAction
	enabled = enabled == true

	if self._enabled ~= enabled then
		self._enabled = enabled

		if not enabled then
			release_action(self)
		end
	end

	return self
end

--[=[
	@within KeyAction
	@method is_enabled
	@return boolean

	returns whether the action is on. an action that is on still ignores keys
	while its context is off
]=]
function KeyAction.is_enabled(self: KeyAction): boolean
	return self._enabled
end

--[=[
	@within KeyAction
	@method set_processed
	@param processed Processed
	@return KeyAction

	sets which key presses the action takes, by whether the game already used
	them: `"unprocessed"` by default, so typing in the chat presses nothing,
	`"processed"` for only those, or `"any"` for every key. the keys go down
	for it either way, so a chord or a hold can start under a text box and end
	out of it

	```lua
	-- Escape closes the menu even with a text box focused
	local close = Input.new("Escape"):set_processed("any")
	```
]=]
function KeyAction.set_processed(self: KeyAction, processed: Processed): KeyAction
	if processed ~= "unprocessed" and processed ~= "processed" and processed ~= "any" then
		error(`[Input] set_processed needs "unprocessed", "processed" or "any", got {tostring(processed)}`, 0)
	end

	self._processed = processed :: any
	return self
end

--[=[
	@within KeyAction
	@method get_processed
	@return Processed

	returns which key presses the action takes, by whether the game used them
]=]
function KeyAction.get_processed(self: KeyAction): Processed
	return self._processed
end

--[=[
	@within KeyAction
	@method is_down
	@return boolean

	returns whether the action is down
]=]
function KeyAction.is_down(self: KeyAction): boolean
	return self._sources > 0
end

--[=[
	@within KeyAction
	@method get_progress
	@return number

	returns how far the action is from going down by a [Input.hold], from 0 to
	1: 1 while the action is down, 0 while no hold is under way. to fill a ring
	on the screen while the player holds a key

	```lua
	RunService.RenderStepped:Connect(function()
		ring.Size = UDim2.fromScale(revive:get_progress(), 1)
	end)
	```
]=]
function KeyAction.get_progress(self: KeyAction): number
	if self._sources > 0 then
		return 1
	end

	const now = self._engine.now()
	local best = 0

	for _, state in self._states do
		if state.binding.kind == "hold" and state.timer then
			best = math.max(best, math.clamp((now - state.at) / state.binding.seconds, 0, 1))
		end
	end

	return best
end

--[=[
	@within KeyAction
	@method get_hold_time
	@return number

	returns the seconds the action has been down, 0 while it is up
]=]
function KeyAction.get_hold_time(self: KeyAction): number
	if self._sources == 0 then
		return 0
	end

	return self._engine.now() - self._down_at
end

--[=[
	@within KeyAction
	@method press

	holds the action down until [KeyAction:release], like a key would, for a
	button on the screen. does nothing while the action or its context is off

	```lua
	button.InputBegan:Connect(function()
		jump:press()
	end)
	button.InputEnded:Connect(function()
		jump:release()
	end)
	```
]=]
function KeyAction.press(self: KeyAction)
	if self._manual or not is_live(self) then
		return
	end

	self._manual = true
	add_source(self)
end

--[=[
	@within KeyAction
	@method release

	lets go of what [KeyAction:press] held. the action stays down if a key still
	holds it
]=]
function KeyAction.release(self: KeyAction)
	if not self._manual then
		return
	end

	self._manual = false
	remove_source(self)
end

--[=[
	@within KeyAction
	@method destroy

	lets go of the action and stops it for good. its signals lose their
	handlers
]=]
function KeyAction.destroy(self: KeyAction)
	release_action(self)
	const index = table.find(self._engine.actions, self)

	if index then
		table.remove(self._engine.actions, index)
	end

	self.pressed:destroy()
	self.released:destroy()
	self.holding:destroy()
end

table.freeze(KeyAction)

const function action(engine: Engine): KeyAction
	const made: KeyAction = setmetatable({
		_engine = engine,
		_context = context_of(engine, "Default"),
		_enabled = true,
		_states = {},
		_manual = false,
		_sources = 0,
		_processed = "unprocessed",
		_down_at = 0,
		pressed = Signal.new(),
		released = Signal.new(),
		holding = Signal.new(),
	}, KeyAction) :: any

	table.insert(engine.actions, made)
	return made
end

--[ MATCHING ]--

const function is_held(engine: Engine, target: Slot): boolean
	for _, name in target.names do
		if engine.down[name] then
			return true
		end
	end

	return false
end

const function all_held(engine: Engine, step: { Slot }): boolean
	for _, each in step do
		if not is_held(engine, each) then
			return false
		end
	end

	return true
end

const function completes(engine: Engine, step: { Slot }, name: string): boolean
	return keys.contains(step[#step], name) and all_held(engine, step)
end

const function pressed_at(engine: Engine, target: Slot): number
	local latest = -math.huge
	for _, name in target.names do
		const at = engine.down[name]
		if at and at > latest then
			latest = at
		end
	end

	return latest
end

const function is_strict_superset(big: { Slot }, small: { Slot }): boolean
	if #big <= #small then
		return false
	end

	for _, each in small do
		local found = false
		for _, other in big do
			if other.id == each.id then
				found = true
				break
			end
		end

		if not found then
			return false
		end
	end

	return true
end

type Candidate = {
	action: KeyAction,
	state: State,
	step: { Slot },
}

const function match(engine: Engine, owner: KeyAction, state: State, name: string, now: number): Candidate | boolean
	const this = state.binding
	const kind = this.kind

	if state.held then
		return false
	end

	if kind == "sequence" then
		const steps = this.steps

		if state.index > 1 and now - state.at > this.seconds then
			state.index = 1
		end

		const expected = steps[state.index]
		if completes(engine, expected, name) then
			if state.index == #steps then
				state.index = 1
				return { action = owner, state = state, step = expected }
			end

			state.index += 1
			state.at = now

			return true
		end

		if keys.MODIFIERS[name] then
			return false
		end

		for _, each in expected do
			if keys.contains(each, name) then
				return false
			end
		end

		const restarted = state.index > 1
		state.index = 1

		if restarted and completes(engine, steps[1], name) then
			state.index = 2
			state.at = now

			return true
		end

		return false
	end

	const step = this.steps[1]

	if kind == "together" then
		local fills = false
		for _, each in step do
			if keys.contains(each, name) then
				fills = true
			end
		end

		if not fills or not all_held(engine, step) then
			return false
		end

		for _, each in step do
			if now - pressed_at(engine, each) > this.seconds then
				return false
			end
		end

		return { action = owner, state = state, step = step }
	end

	if completes(engine, step, name) then
		return { action = owner, state = state, step = step }
	end

	return false
end

const function commit(engine: Engine, candidate: Candidate, now: number)
	const owner = candidate.action
	const state = candidate.state
	const this = state.binding

	state.held = candidate.step
	state.at = now

	if this.kind == "hold" then
		state.timer = task.delay(this.seconds, function()
			state.timer = nil

			if state.held and not state.active and is_live(owner) then
				state.active = true
				add_source(owner)
			end
		end)
	elseif this.kind ~= "tap" then
		state.active = true
		add_source(owner)
	end
end

const function sorted_contexts(engine: Engine): { { KeyContext } }
	const list: { KeyContext } = {}
	for _, each in engine.contexts do
		if each._enabled then
			table.insert(list, each)
		end
	end

	table.sort(list, function(a: KeyContext, b: KeyContext): boolean
		if a._priority ~= b._priority then
			return a._priority > b._priority
		end

		return a._order < b._order
	end)

	const levels: { { KeyContext } } = {}
	for _, each in list do
		const last = levels[#levels]
		if last and last[1]._priority == each._priority then
			table.insert(last, each)
		else
			table.insert(levels, { each })
		end
	end

	return levels
end

--[ CAPTURE ]--

const MODIFIER_ORDER = { "ctrl", "shift", "alt", "cmd" }

const function is_capturing(engine: Engine): boolean
	for index = #engine.captures, 1, -1 do
		if engine.captures[index].future:get_status() ~= "pending" then
			table.remove(engine.captures, index)
		end
	end

	if #engine.captures == 0 then
		table.clear(engine.capture_modifiers)
		return false
	end

	return true
end

const function finish_capture(engine: Engine, also: string?, last: string?)
	const parts: { string } = {}
	for _, alias in MODIFIER_ORDER do
		if alias == also or is_held(engine, keys.slot(alias, "Input.capture")) then
			table.insert(parts, alias)
		end
	end

	if last then
		table.insert(parts, last)
	end

	const made = bindings.chord(table.unpack(parts))

	const waiting = engine.captures
	engine.captures = {}
	table.clear(engine.capture_modifiers)

	for _, each in waiting do
		each.pass(made)
	end
end

const function capture(engine: Engine): any
	local resolve: (KeyBinding) -> () = function() end
	const future = Future.new(function(pass: (KeyBinding) -> ())
		resolve = pass
	end)

	table.insert(engine.captures, { future = future, pass = resolve })
	return future
end

--[ KEYS ]--

const function key_down(engine: Engine, name: string, processed: boolean?)
	if engine.down[name] then
		return
	end

	const now = engine.now()
	engine.down[name] = now
	const used_by = if processed then "processed" else "unprocessed"

	if is_capturing(engine) then
		if processed then
			return
		end

		const alias = keys.MODIFIERS[name]
		if alias then
			if not table.find(engine.capture_modifiers, alias) then
				table.insert(engine.capture_modifiers, alias)
			end
		else
			finish_capture(engine, nil, name)
		end

		return
	end

	const candidates: { Candidate } = {}
	for _, level in sorted_contexts(engine) do
		local sinks = false
		for _, owner in engine.actions do
			if not table.find(level, owner._context) or not owner._enabled then
				continue
			end

			if owner._processed ~= "any" and owner._processed ~= used_by then
				continue
			end

			local used = false
			for _, state in owner._states do
				const result = match(engine, owner, state, name, now)
				if result == true then
					used = true
				elseif type(result) == "table" then
					used = true
					table.insert(candidates, result :: Candidate)
				end
			end

			if used and owner._context._sink then
				sinks = true
			end
		end

		if sinks then
			break
		end
	end

	for _, candidate in candidates do
		local beaten = false
		for _, other in candidates do
			if is_strict_superset(other.step, candidate.step) then
				beaten = true
				break
			end
		end

		if not beaten then
			commit(engine, candidate, now)
		end
	end
end

const function key_up(engine: Engine, name: string)
	if not engine.down[name] then
		return
	end

	const now = engine.now()
	engine.down[name] = nil

	if is_capturing(engine) then
		const alias = keys.MODIFIERS[name]
		if alias and table.find(engine.capture_modifiers, alias) then
			finish_capture(engine, alias, nil)
		end
	end

	for _, owner in engine.actions do
		for _, state in owner._states do
			const held = state.held
			if not held or all_held(engine, held) then
				continue
			end

			if state.binding.kind == "tap" and now - state.at <= state.binding.seconds and is_live(owner) then
				state.held = nil
				add_source(owner)
				remove_source(owner)
			else
				reset(owner, state)
			end
		end
	end
end

const function release_all(engine: Engine)
	table.clear(engine.down)
	table.clear(engine.capture_modifiers)

	for _, owner in engine.actions do
		for _, state in owner._states do
			reset(owner, state)
		end
	end
end

const function step(engine: Engine, dt: number)
	const now = engine.now()
	for _, owner in table.clone(engine.actions) do
		if owner._sources > 0 then
			owner.holding:fire(dt, now - owner._down_at)
		end
	end
end

const function is_key_down(engine: Engine, value: any): boolean
	return is_held(engine, keys.slot(value, "Input.is_key_down"))
end

const function new(options: { now: () -> number }): Engine
	return {
		now = options.now,
		down = {},
		actions = {},
		contexts = {},
		contexts_made = 0,
		captures = {},
		capture_modifiers = {},
	}
end

return table.freeze({
	new = new,
	action = action,
	context = context_of,
	capture = capture,
	key_down = key_down,
	key_up = key_up,
	release_all = release_all,
	step = step,
	is_key_down = is_key_down,
	is_action = function(value: any): boolean
		return type(value) == "table" and getmetatable(value) == KeyAction
	end,
	is_context = function(value: any): boolean
		return type(value) == "table" and getmetatable(value) == KeyContext
	end,
})

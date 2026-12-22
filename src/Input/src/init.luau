--!strict
--[=[
	@class Input

	Input turns keys, mouse buttons and gamepad buttons into actions, with
	chords like Ctrl+C, keys pressed together, sequences, double taps, holds
	and taps

	make a [KeyAction] for what the player does, give it bindings, and listen to
	it: when it goes down, every frame while it stays down, and when it goes
	up. the player can change the bindings in the settings, and a button on the
	screen can press the same action

	```lua
	local Input = require(path.to.Input)

	local jump = Input.new("Space", Enum.KeyCode.ButtonA)
	jump.pressed:connect(function()
		humanoid.Jump = true
	end)

	local sprint = Input.new():add_binding("LeftShift")
	sprint.holding:connect(function(dt, held)
		stamina -= dt * 10
	end)

	local copy = Input.new("Ctrl+C")
	local dash = Input.new(Input.double_tap("W"))
	local revive = Input.new(Input.hold("E", 1.5))
	local hadoken = Input.new(Input.sequence({ "S", "D", "J" }))
	local super = Input.new(Input.together({ "J", "K" }))
	```

	## Which action a key goes to

	when a key goes down, every action it completes goes down, but a binding
	loses to another that needed the same keys and more. with `"C"` on one
	action and `"Ctrl+C"` on another, Ctrl+C presses only the second, while C
	alone presses the first. a double tap of W still lets the first W through,
	so the player walks and then dashes

	a chord fires when its last key goes down while the others are held, so
	Ctrl then C is Ctrl+C but C then Ctrl is not. a binding of C also fires
	while Shift is held, unless an action is bound to Shift+C

	[KeyContext]s set which actions look at a key first and which take it from
	the others, for a vehicle or a menu

	## What Input ignores

	a key typed in a text box, a click on a button, or a key the Roblox menus
	or chat took counts as held but presses nothing, unless the action takes
	them with [KeyAction:set_processed]. a key that repeats while held presses nothing again.
	when the window loses focus, every action goes up

	Input reads keys on the client only. bindings can be made and read on the
	server too, to check the keys a player saved
]=]

const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const binding = require("@self/binding")
const engine = require("@self/engine")
const keys = require("@self/keys")

export type KeyBinding = binding.KeyBinding
export type Kind = binding.Kind
export type KeyAction = engine.KeyAction
export type KeyContext = engine.KeyContext
export type Processed = engine.Processed

const is_client = RunService:IsClient()

local default: engine.Engine? = nil

const function name_of(input: InputObject): string?
	const kind = input.UserInputType
	if
		kind == Enum.UserInputType.MouseButton1
		or kind == Enum.UserInputType.MouseButton2
		or kind == Enum.UserInputType.MouseButton3
	then
		return kind.Name
	end

	const name = input.KeyCode.Name
	if name == "Unknown" then
		return nil
	end

	return name
end

const function get(said: string): engine.Engine
	if default then
		return default
	end

	if not is_client then
		error(`[Input] {said} runs on the client only`, 0)
	end

	const made = engine.new({ now = os.clock })
	default = made

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		const name = name_of(input)
		if name then
			engine.key_down(made, name, processed)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject)
		const name = name_of(input)
		if name then
			engine.key_up(made, name)
		end
	end)

	UserInputService.WindowFocusReleased:Connect(function()
		engine.release_all(made)
	end)

	RunService.PreRender:Connect(function(dt: number)
		engine.step(made, dt)
	end)

	return made
end

--[=[
	@within Input
	@function new
	@client
	@param ... KeyBinding | string | Enum.KeyCode | Enum.UserInputType
	@return KeyAction

	makes an action, with the bindings given added like [KeyAction:add_binding]
	would. keep it to listen to it, or to change its bindings later

	```lua
	local reload = Input.new("R", Enum.KeyCode.ButtonX)
	local zoom = Input.new():add_binding("Mouse2"):add_binding(Enum.KeyCode.ButtonL2)
	```
]=]
const function new(...: any): KeyAction
	const made = engine.action(get("Input.new"))
	for index = 1, select("#", ...) do
		made:add_binding((select(index, ...)))
	end

	return made
end

--[=[
	@within Input
	@function context
	@client
	@param name string
	@return KeyContext

	returns the context with this name, made the first time it is asked for
]=]
const function context(name: string): KeyContext
	return engine.context(get("Input.context"), name)
end

--[=[
	@within Input
	@function capture
	@client
	@return Future<KeyBinding>

	waits for the next key the player presses and resolves with it as a chord,
	with the Ctrl, Shift, Alt or Cmd keys held with it. a modifier pressed and
	let go alone resolves with that modifier. while it waits, keys press no
	action. cancel the future to stop waiting

	```lua
	rebind.Activated:Connect(function()
		rebind.Text = "Press a key..."
		local chosen = Input.capture():await()
		jump:set_bindings({ chosen })
		rebind.Text = chosen:describe()
	end)
	```
]=]
const function capture(): any
	return engine.capture(get("Input.capture"))
end

--[=[
	@within Input
	@function is_key_down
	@client
	@param key string | Enum.KeyCode | Enum.UserInputType
	@return boolean

	returns whether a key is held, given as a name, an alias like `"Ctrl"` or an
	enum item. a key held in a text box counts
]=]
const function is_key_down(key: any): boolean
	return engine.is_key_down(get("Input.is_key_down"), key)
end

--[=[
	@within Input
	@function chord
	@param ... string | Enum.KeyCode | Enum.UserInputType
	@return KeyBinding

	makes a binding that fires when its last key goes down while the others
	are held. the same as giving `"Ctrl+Shift+K"` as text

	keys are named like the `Enum.KeyCode` items, or `MouseButton1` to `3`,
	with the aliases `Ctrl`, `Shift`, `Alt` and `Cmd` for either key of the
	pair, `Mouse1` to `3`, `Enter`, `Esc` and the digits `0` to `9`. names
	are read with any case for their first letter

	```lua
	local save = Input.new(Input.chord("Ctrl", Enum.KeyCode.S))
	```
]=]
const function chord(...: any): KeyBinding
	return binding.chord(...)
end

--[=[
	@within Input
	@function together
	@param keys { string | Enum.KeyCode | Enum.UserInputType }
	@param window number? -- 0.1 seconds unless given
	@return KeyBinding

	makes a binding that fires once all its keys are down, pressed in any
	order within `window` seconds of each other. each key alone still presses
	what it is bound to

	```lua
	local super = Input.new(Input.together({ "J", "K" }))
	```
]=]
const function together(list: { any }, window: number?): KeyBinding
	return binding.together(list, window)
end

--[=[
	@within Input
	@function sequence
	@param steps { string | Enum.KeyCode | KeyBinding }
	@param gap number? -- 0.3 seconds unless given
	@return KeyBinding

	makes a binding that fires when its steps are pressed one after the other,
	each within `gap` seconds of the one before. a step is a key or a chord,
	and another key in between starts the sequence again, except the
	modifiers. the action goes up when the last step is let go

	```lua
	local hadoken = Input.new(Input.sequence({ "S", "D", "J" }))
	local go_to = Input.new(Input.sequence({ "Ctrl+K", "Ctrl+G" }, 1))
	```
]=]
const function sequence(steps: { any }, gap: number?): KeyBinding
	return binding.sequence(steps, gap)
end

--[=[
	@within Input
	@function double_tap
	@param key string | Enum.KeyCode | Enum.UserInputType | KeyBinding
	@param gap number? -- 0.25 seconds unless given
	@return KeyBinding

	makes a binding that fires when a key or a chord is pressed twice within
	`gap` seconds. a sequence of the same step twice
]=]
const function double_tap(key: any, gap: number?): KeyBinding
	return binding.double_tap(key, gap)
end

--[=[
	@within Input
	@function hold
	@param key string | Enum.KeyCode | Enum.UserInputType | KeyBinding
	@param seconds number? -- 0.5 seconds unless given
	@return KeyBinding

	makes a binding that holds the action down once a key or a chord has been
	held for `seconds`, until it is let go. [KeyAction:get_progress] tells how
	far along the hold is

	```lua
	local revive = Input.new(Input.hold("E", 1.5))
	```
]=]
const function hold(key: any, seconds: number?): KeyBinding
	return binding.hold(key, seconds)
end

--[=[
	@within Input
	@function tap
	@param key string | Enum.KeyCode | Enum.UserInputType | KeyBinding
	@param longest number? -- 0.2 seconds unless given
	@return KeyBinding

	makes a binding that presses and lets go of the action when a key or a
	chord is let go within `longest` seconds of going down. with a hold on the
	same key, a quick press does one thing and a long press another

	```lua
	local interact = Input.new(Input.tap("E"))
	local inspect = Input.new(Input.hold("E"))
	```
]=]
const function tap(key: any, longest: number?): KeyBinding
	return binding.tap(key, longest)
end

--[=[
	@within Input
	@function parse
	@param text string
	@return KeyBinding

	reads a binding written like [KeyBinding:describe] gives it, to load the keys
	a player saved: `"Ctrl+C"`, `"J & K"`, `"S, D, J"`, `"Double tap W"`,
	`"Hold E"` or `"Tap E"`. the times are the defaults, so save a binding with
	other times some other way

	```lua
	local saved = jump:get_bindings()[1]:describe()
	jump:set_bindings({ Input.parse(saved) })
	```
]=]
const function parse(text: string): KeyBinding
	return binding.parse(text)
end

--[=[
	@within Input
	@function is_binding
	@param value any
	@return boolean

	returns whether `value` is a [KeyBinding]
]=]
const function is_binding(value: any): boolean
	return binding.is(value)
end

--[=[
	@within Input
	@function is_key
	@param name string
	@return boolean

	returns whether `name` names a key Input reads, alias or not
]=]
const function is_key(name: string): boolean
	return (pcall(keys.slot, name, "Input.is_key"))
end

return table.freeze({
	new = new,
	context = context,
	capture = capture,
	is_key_down = is_key_down,
	chord = chord,
	together = together,
	sequence = sequence,
	double_tap = double_tap,
	hold = hold,
	tap = tap,
	parse = parse,
	is_binding = is_binding,
	is_key = is_key,
})

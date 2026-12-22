--!strict
--[=[
	@class Slider
	@client

	Slider turns a frame into a slider players drag, for a volume, a sensitivity or any number

	give it the track, the handle and the fill you made in Studio, or nothing
	at all and it makes plain ones. it works with a mouse, a finger, a gamepad
	and the arrow keys

	```lua
	local Slider = require(path.to.Slider)

	local Music = Slider.new(menu.Music.Track)
		:set_handle(menu.Music.Track.Handle)
		:set_fill(menu.Music.Track.Fill)
		:set_label(menu.Music.Amount, function(value)
			return `{value}%`
		end)
		:set_range(0, 100)
		:set_step(5)
		:set_value(50)
		:build()

	Music:observe(function(value)
		Audio.set_volume("music", value / 100)
	end)

	Music.released:connect(function(value)
		save_remote:FireServer("music", value)
	end)
	```

	:::info
	`changed` fires many times during a drag, and `released` once at its end.
	follow the first to hear the volume move, and send to the server or save on
	the second
	:::

	:::info
	a slider works in a ScreenGui. in a SurfaceGui, the mouse is on the screen
	and not on the surface, so a drag would be wrong
	:::
]=]

const GuiService = game:GetService("GuiService")
const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const Connection = require(script.Parent.Connection)
const Signal = require(script.Parent.Signal)
const Void = require(script.Parent.Void)

const plain = require("@self/plain")
const range = require("@self/range")

export type Connection = Connection.Connection
export type Signal<T...> = Signal.Signal<T...>

export type Slider = {
	changed: Signal<number, boolean>,
	grabbed: Signal<number>,
	released: Signal<number>,
	get_value: (self: Slider) -> number,
	set_value: (self: Slider, value: number) -> Slider,
	get_alpha: (self: Slider) -> number,
	get_track: (self: Slider) -> GuiObject,
	observe: (self: Slider, callback: (value: number) -> ()) -> Connection,
	is_held: (self: Slider) -> boolean,
	is_enabled: (self: Slider) -> boolean,
	set_enabled: (self: Slider, enabled: boolean) -> Slider,
	destroy: (self: Slider) -> (),
}

export type Builder = {
	set_handle: (self: Builder, handle: GuiObject) -> Builder,
	set_fill: (self: Builder, fill: GuiObject) -> Builder,
	set_label: (self: Builder, label: TextLabel | TextButton | TextBox, format: ((value: number) -> string)?) -> Builder,
	set_range: (self: Builder, min: number, max: number) -> Builder,
	set_step: (self: Builder, step: number) -> Builder,
	set_value: (self: Builder, value: number) -> Builder,
	set_vertical: (self: Builder, vertical: boolean) -> Builder,
	set_parent: (self: Builder, parent: Instance) -> Builder,
	build: (self: Builder) -> Slider,
}

type Self = {
	changed: Signal<number, boolean>,
	grabbed: Signal<number>,
	released: Signal<number>,
	_range: range.Range,
	_value: number,
	_track: GuiObject,
	_handle: GuiObject?,
	_fill: GuiObject?,
	_label: any,
	_format: (value: number) -> string,
	_vertical: boolean,
	_enabled: boolean,
	_input: InputObject?,
	_offset: number,
	_key: Enum.KeyCode?,
	_pushed: number,
	_scrolling: { ScrollingFrame },
	_void: Void.Void,
}

const REPEAT_AFTER = 0.35
const REPEAT_EVERY = 0.06

const STICK_ON = 0.6
const STICK_OFF = 0.3

const KEYS: { [boolean]: { [Enum.KeyCode]: number } } = {
	[false] = {
		[Enum.KeyCode.DPadLeft] = -1,
		[Enum.KeyCode.DPadRight] = 1,
		[Enum.KeyCode.Left] = -1,
		[Enum.KeyCode.Right] = 1,
	},
	[true] = {
		[Enum.KeyCode.DPadDown] = -1,
		[Enum.KeyCode.DPadUp] = 1,
		[Enum.KeyCode.Down] = -1,
		[Enum.KeyCode.Up] = 1,
	},
}

const Slider = {}
Slider.__index = Slider

--[=[
	@within Slider
	@prop changed Signal<number, boolean>
	@readonly

	fires with the new value each time it changes, and whether the player moved
	it, false when [Slider:set_value] did
]=]

--[=[
	@within Slider
	@prop grabbed Signal<number>
	@readonly

	fires with the value when the player starts to move the slider
]=]

--[=[
	@within Slider
	@prop released Signal<number>
	@readonly

	fires with the value when the player lets go of the slider
]=]

const function draw(self: Self)
	const alpha = range.alpha_of(self._range, self._value)
	const handle, fill = self._handle, self._fill

	if self._vertical then
		if handle then
			handle.Position = UDim2.new(handle.Position.X.Scale, handle.Position.X.Offset, 1 - alpha, 0)
		end

		if fill then
			fill.Size = UDim2.new(fill.Size.X.Scale, fill.Size.X.Offset, alpha, 0)
		end
	else
		if handle then
			handle.Position = UDim2.new(alpha, 0, handle.Position.Y.Scale, handle.Position.Y.Offset)
		end

		if fill then
			fill.Size = UDim2.new(alpha, 0, fill.Size.Y.Scale, fill.Size.Y.Offset)
		end
	end

	if self._label then
		self._label.Text = self._format(self._value)
	end
end

const function change(self: Self, value: number, by_player: boolean)
	if value ~= self._value then
		self._value = value
		draw(self)
		self.changed:fire(value, by_player)
	end
end

--[ POINTER ]--

const function pointer_alpha(self: Self, input: InputObject): number
	const track = self._track
	return range.place(
		Vector2.new(input.Position.X, input.Position.Y),
		track.AbsolutePosition,
		track.AbsoluteSize,
		track.AbsoluteRotation,
		self._vertical
	)
end

const function is_on_handle(self: Self, alpha: number): boolean
	const handle = self._handle
	if not handle then
		return false
	end

	const size = handle.AbsoluteSize
	const track = self._track.AbsoluteSize
	const half = if self._vertical then size.Y / track.Y / 2 else size.X / track.X / 2

	return math.abs(alpha - range.alpha_of(self._range, self._value)) <= half
end

const function stop_scrolling(self: Self)
	local frame = self._track:FindFirstAncestorWhichIsA("ScrollingFrame") :: ScrollingFrame?
	while frame do
		if frame.ScrollingEnabled then
			frame.ScrollingEnabled = false
			table.insert(self._scrolling, frame)
		end

		frame = frame:FindFirstAncestorWhichIsA("ScrollingFrame") :: ScrollingFrame?
	end
end

const function let_go(self: Self)
	const held = self._input ~= nil or self._key ~= nil or self._pushed ~= 0

	self._input = nil
	self._key = nil
	self._pushed = 0

	for _, frame in self._scrolling do
		frame.ScrollingEnabled = true
	end

	table.clear(self._scrolling)

	if held then
		self.released:fire(self._value)
	end
end

const function press(self: Self, input: InputObject)
	const kind = input.UserInputType
	const is_press = kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch

	if not is_press or not self._enabled or self._input then
		return
	end

	const alpha = pointer_alpha(self, input)
	self._offset = if is_on_handle(self, alpha) then range.alpha_of(self._range, self._value) - alpha else 0

	self._input = input
	stop_scrolling(self)

	self.grabbed:fire(self._value)

	if self._input == input then
		change(self, range.value_at(self._range, alpha + self._offset), true)
	end
end

const function move(self: Self, input: InputObject)
	const held = self._input
	if not held then
		return
	end

	const is_mouse = held.UserInputType == Enum.UserInputType.MouseButton1
	if input == held or (is_mouse and input.UserInputType == Enum.UserInputType.MouseMovement) then
		change(self, range.value_at(self._range, pointer_alpha(self, input) + self._offset), true)
	end
end

--[ KEYS ]--

const function nudge(self: Self, direction: number)
	change(self, range.nudge(self._range, self._value, direction), true)
end

const function hold(self: Self, direction: number, is_held: () -> boolean)
	self.grabbed:fire(self._value)
	nudge(self, direction)
	task.delay(REPEAT_AFTER, function()
		while is_held() do
			nudge(self, direction)
			task.wait(REPEAT_EVERY)
		end
	end)
end

const function key_down(self: Self, input: InputObject)
	const key = input.KeyCode
	const direction = KEYS[self._vertical][key]

	if not direction or not self._enabled or self._key or GuiService.SelectedObject ~= self._track then
		return
	end

	const token = {}
	self._key = key;
	(self :: any)._hold = token

	hold(self, direction, function()
		return self._key == key and (self :: any)._hold == token
	end)
end

const function stick(self: Self, input: InputObject)
	if input.KeyCode ~= Enum.KeyCode.Thumbstick1 then
		return
	end

	const push = if self._vertical then input.Position.Y else input.Position.X

	if self._pushed ~= 0 then
		if push * self._pushed < STICK_OFF then
			let_go(self)
		end
	elseif math.abs(push) > STICK_ON and self._enabled and GuiService.SelectedObject == self._track then
		const direction = math.sign(push)
		const token = {}

		self._pushed = direction;
		(self :: any)._hold = token
		hold(self, direction, function()
			return self._pushed == direction and (self :: any)._hold == token
		end)
	end
end

--[ SLIDER ]--

--[=[
	@within Slider
	@method get_value
	@return number

	returns the value
]=]
function Slider.get_value(self: Self): number
	return self._value
end

--[=[
	@within Slider
	@method set_value
	@param value number
	@return Slider
	@error "set_value needs a number"

	moves the slider to the closest value it can have, like a saved setting
	that loads. `changed` fires when it is a new one
]=]
function Slider.set_value(self: Self, value: number): any
	if type(value) ~= "number" or value ~= value then
		error(`[Slider] set_value needs a number, got {tostring(value)}`, 2)
	end

	change(self, range.snap(self._range, value), false)
	return self
end

--[=[
	@within Slider
	@method get_alpha
	@return number

	returns where the value is in the range, from 0 to 1
]=]
function Slider.get_alpha(self: Self): number
	return range.alpha_of(self._range, self._value)
end

--[=[
	@within Slider
	@method get_track
	@return GuiObject

	returns the track, the one given to [Slider.new] or the one it made
]=]
function Slider.get_track(self: Self): GuiObject
	return self._track
end

--[=[
	@within Slider
	@method observe
	@param callback (value: number) -> ()
	@return Connection

	calls `callback` right away with the value, then each time it changes
]=]
function Slider.observe(self: Self, callback: (value: number) -> ()): Connection
	const connection = self.changed:connect(function(value: number)
		callback(value)
	end)

	callback(self._value)
	return connection
end

--[=[
	@within Slider
	@method is_held
	@return boolean

	returns whether the player is moving the slider
]=]
function Slider.is_held(self: Self): boolean
	return self._input ~= nil or self._key ~= nil or self._pushed ~= 0
end

--[=[
	@within Slider
	@method is_enabled
	@return boolean

	returns whether the player can move the slider
]=]
function Slider.is_enabled(self: Self): boolean
	return self._enabled
end

--[=[
	@within Slider
	@method set_enabled
	@param enabled boolean
	@return Slider

	lets the player move the slider or not. turning it off lets go of it, and
	[Slider:set_value] still works
]=]
function Slider.set_enabled(self: Self, enabled: boolean): any
	self._enabled = enabled == true

	if not self._enabled then
		let_go(self)
	end

	return self
end

--[=[
	@within Slider
	@method destroy

	stops the slider. the gui you gave stays as it is, the one Slider made is
	destroyed. it happens on its own when the track is destroyed
]=]
function Slider.destroy(self: Self)
	let_go(self)
	self._void:clean()

	self.changed:destroy()
	self.grabbed:destroy()
	self.released:destroy()
end

--[ BUILDER ]--

--[=[
	@within Slider
	@interface Builder

	the settings of a slider, from [Slider.new], made into one with
	[Builder:build]
]=]
const BuilderClass = {}
BuilderClass.__index = BuilderClass

type BuilderSelf = {
	_track: GuiObject?,
	_handle: GuiObject?,
	_fill: GuiObject?,
	_label: any,
	_format: (value: number) -> string,
	_min: number,
	_max: number,
	_step: number,
	_value: number?,
	_vertical: boolean,
	_parent: Instance?,
}

const function check_gui(value: any, said: string)
	if typeof(value) ~= "Instance" or not (value :: any):IsA("GuiObject") then
		error(`[Slider] {said} needs a GuiObject, like a Frame, got {typeof(value)}`, 3)
	end
end

--[=[
	@within Slider
	@category Builder
	@method set_handle
	@param handle GuiObject
	@return Builder
	@error "set_handle needs a GuiObject"

	sets what follows the value along the track. put it in the track, with an
	AnchorPoint of 0.5, 0.5
]=]
function BuilderClass.set_handle(self: BuilderSelf, handle: GuiObject): any
	check_gui(handle, "set_handle")
	self._handle = handle

	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_fill
	@param fill GuiObject
	@return Builder
	@error "set_fill needs a GuiObject"

	sets what grows with the value, from the start of the track. put it in the
	track. in a vertical slider, give it an AnchorPoint of 0, 1 and a Position
	at the bottom, so it grows up
]=]
function BuilderClass.set_fill(self: BuilderSelf, fill: GuiObject): any
	check_gui(fill, "set_fill")
	self._fill = fill

	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_label
	@param label TextLabel | TextButton | TextBox
	@param format ((value: number) -> string)? -- the number as it is by default
	@return Builder
	@error "set_label needs a GuiObject"

	writes the value in the text of `label`, through `format`
]=]
function BuilderClass.set_label(self: BuilderSelf, label: any, format: ((value: number) -> string)?): any
	check_gui(label, "set_label")
	self._label = label
	self._format = format or tostring

	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_range
	@param min number
	@param max number
	@return Builder
	@error "set_range needs two numbers, the lowest first"

	sets the lowest and the highest value. 0 and 1 by default
]=]
function BuilderClass.set_range(self: BuilderSelf, min: number, max: number): any
	if type(min) ~= "number" or type(max) ~= "number" or not (min < max) then
		error(`[Slider] set_range needs two numbers, the lowest first, got {tostring(min)} and {tostring(max)}`, 2)
	end

	self._min = min
	self._max = max

	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_step
	@param step number -- 0 for every value, the default
	@return Builder
	@error "set_step needs a number from 0"

	sets the gap between two values: with 5, a slider from 0 to 100 stops on 0,
	5, 10... it is also how much one press of a key moves it, which is a
	twentieth of the range without a step
]=]
function BuilderClass.set_step(self: BuilderSelf, step: number): any
	if type(step) ~= "number" or not (step >= 0) then
		error(`[Slider] set_step needs a number from 0, got {tostring(step)}`, 2)
	end

	self._step = step
	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_value
	@param value number -- the lowest one by default
	@return Builder
	@error "set_value needs a number"

	sets the value the slider starts with
]=]
function BuilderClass.set_value(self: BuilderSelf, value: number): any
	if type(value) ~= "number" or value ~= value then
		error(`[Slider] set_value needs a number, got {tostring(value)}`, 2)
	end

	self._value = value
	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_vertical
	@param vertical boolean
	@return Builder

	makes the slider go from the bottom to the top instead of left to right
]=]
function BuilderClass.set_vertical(self: BuilderSelf, vertical: boolean): any
	self._vertical = vertical == true
	return self
end

--[=[
	@within Slider
	@category Builder
	@method set_parent
	@param parent Instance
	@return Builder
	@error "set_parent needs an Instance"

	sets the parent of the track
]=]
function BuilderClass.set_parent(self: BuilderSelf, parent: Instance): any
	if typeof(parent) ~= "Instance" then
		error(`[Slider] set_parent needs an Instance, got {typeof(parent)}`, 2)
	end

	self._parent = parent
	return self
end

--[=[
	@within Slider
	@category Builder
	@method build
	@return Slider
	@error "a slider is made on a client" -- called on the server

	makes the slider
]=]
function BuilderClass.build(self: BuilderSelf): Slider
	if not RunService:IsClient() then
		error("[Slider] a slider is made on a client", 2)
	end

	const void = Void.new()
	local track, handle, fill = self._track, self._handle, self._fill

	if not track then
		const made = plain.new(self._vertical)
		track = void:add(made.track)

		handle = handle or made.handle
		fill = fill or made.fill
	end

	const bar = track :: GuiObject

	const slider: Self = setmetatable({
		changed = Signal.new(),
		grabbed = Signal.new(),
		released = Signal.new(),
		_range = { min = self._min, max = self._max, step = self._step },
		_value = 0,
		_track = bar,
		_handle = handle,
		_fill = fill,
		_label = self._label,
		_format = self._format,
		_vertical = self._vertical,
		_enabled = true,
		_input = nil,
		_offset = 0,
		_key = nil,
		_pushed = 0,
		_scrolling = {},
		_void = void,
	}, Slider) :: any

	slider._value = range.snap(slider._range, self._value or self._min)

	bar.Active = true
	bar.Selectable = true

	if self._vertical then
		bar.NextSelectionUp = bar
		bar.NextSelectionDown = bar
	else
		bar.NextSelectionLeft = bar
		bar.NextSelectionRight = bar
	end

	const function on_press(input: InputObject)
		press(slider, input)
	end

	void:add(bar.InputBegan:Connect(on_press))

	if handle then
		void:add(handle.InputBegan:Connect(on_press))
	end

	void:add(UserInputService.InputBegan:Connect(function(input)
		key_down(slider, input)
	end))

	void:add(UserInputService.InputChanged:Connect(function(input)
		move(slider, input)
		stick(slider, input)
	end))

	void:add(UserInputService.InputEnded:Connect(function(input)
		if input == slider._input or (slider._key and input.KeyCode == slider._key) then
			let_go(slider)
		end
	end))

	void:add(UserInputService.WindowFocusReleased:Connect(function()
		let_go(slider)
	end))

	void:add(bar.Destroying:Connect(function()
		Slider.destroy(slider)
	end))

	draw(slider)

	if self._parent then
		bar.Parent = self._parent
	end

	return slider :: any
end

--[ MODULE ]--

--[=[
	@within Slider
	@function new
	@param track GuiObject?
	@return Builder
	@error "Slider.new needs a GuiObject" -- `track` is something else

	makes a slider out of `track`, the bar the handle moves along. without one,
	it makes a plain track, a fill and a handle, whose look you can change
	through [Slider:get_track]

	```lua
	-- a slider in one line, to try something
	Slider.new():set_range(16, 100):set_parent(screen_gui):build():observe(function(speed)
		humanoid.WalkSpeed = speed
	end)
	```
]=]
const function new(track: GuiObject?): Builder
	if track ~= nil then
		check_gui(track, "Slider.new")
	end

	return setmetatable({
		_track = track,
		_handle = nil,
		_fill = nil,
		_label = nil,
		_format = tostring,
		_min = 0,
		_max = 1,
		_step = 0,
		_value = nil,
		_vertical = false,
		_parent = nil,
	}, BuilderClass) :: any
end

--[=[
	@within Slider
	@function is
	@param value any
	@return boolean

	returns whether `value` is a Slider
]=]
const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == Slider
end

return table.freeze({
	new = new,
	is = is,
})

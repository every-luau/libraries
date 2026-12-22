--!strict
--[=[
	@class Shake
	@client

	Shake shakes the camera with smooth noise, from presets or your own settings, and never makes it drift

	play a preset, or build a shake once and play it as many times as needed.
	shakes add up, fade on their own, and can come from a place in the world,
	so an explosion is strong up close and nothing far away

	```lua
	local Shake = require(path.to.Shake)

	Shake.preset("hit"):play()
	Shake.preset("explosion"):play_at(bomb.Position)

	local Stomp = Shake.new()
		:set_rotation(2, 1, 3)
		:set_frequency(8)
		:set_fade_out(0.6)
		:set_rolloff(10, 80)
		:build()

	Stomp:play_at(giant.LeftFoot)
	```

	:::info
	the camera scripts of Roblox read the CFrame of the last frame to know
	where the player looks. a shake left in it would be read as a move of the
	mouse, and the view would slowly turn. so Shake takes its offset off the
	camera before they run, and puts the next one on after. a camera you move
	yourself works the same
	:::

	:::info
	players can ask Roblox for less motion in their settings. Shake reads it,
	and does not shake for them or in VR, unless [Shake.set_reduced_motion]
	says otherwise. give the others a slider with [Shake.set_intensity]
	:::
]=]

const GuiService = game:GetService("GuiService")
const RunService = game:GetService("RunService")
const VRService = game:GetService("VRService")

const Signal = require(script.Parent.Signal)

const motion = require("@self/motion")
const presets = require("@self/presets")

export type Signal<T...> = Signal.Signal<T...>

--[=[
	@within Shake
	@type Preset "bump" | "hit" | "recoil" | "landing" | "explosion" | "rumble" | "earthquake" | "handheld"

	the ready shakes. `rumble`, `earthquake` and `handheld` go on until they
	are stopped
]=]
export type Preset = presets.Preset

--[=[
	@within Shake
	@type Target Vector3 | BasePart | Attachment | Model

	where a shake comes from. it follows anything but a Vector3
]=]
export type Target = Vector3 | BasePart | Attachment | Model

export type ShakePlayback = {
	ended: Signal<()>,
	is_playing: (self: ShakePlayback) -> boolean,
	set_intensity: (self: ShakePlayback, intensity: number) -> ShakePlayback,
	stop: (self: ShakePlayback, fade: number?) -> (),
}

export type Shake = {
	play: (self: Shake, intensity: number?) -> ShakePlayback,
	play_at: (self: Shake, target: Target, intensity: number?) -> ShakePlayback,
}

export type Builder = {
	set_position: (self: Builder, x: number, y: number?, z: number?) -> Builder,
	set_rotation: (self: Builder, pitch: number, yaw: number?, roll: number?) -> Builder,
	set_kick: (self: Builder, rotation: Vector3, position: Vector3?) -> Builder,
	set_frequency: (self: Builder, frequency: number) -> Builder,
	set_fade_in: (self: Builder, seconds: number) -> Builder,
	set_fade_out: (self: Builder, seconds: number) -> Builder,
	set_duration: (self: Builder, seconds: number) -> Builder,
	set_loop: (self: Builder, loop: boolean) -> Builder,
	set_rolloff: (self: Builder, near: number, far: number) -> Builder,
	build: (self: Builder) -> Shake,
	play: (self: Builder, intensity: number?) -> ShakePlayback,
	play_at: (self: Builder, target: Target, intensity: number?) -> ShakePlayback,
}

type Settings = motion.Settings & { near: number, far: number }

type Playback = {
	ended: Signal<()>,
	_voice: motion.Voice,
	_settings: Settings,
	_target: Target?,
	_intensity: number,
	_playing: boolean,
}

const BEFORE = "EveryShakeBefore"
const AFTER = "EveryShakeAfter"

const SEEDS = 1000

const playing: { Playback } = {}
local bound = false

local intensity_of_all = 1
local reduced_motion = 0
local most_studs = 3
local most_degrees = 15

local shaken: Camera? = nil
local clean = CFrame.identity
local applied = CFrame.identity

--[ FRAMES ]--

const function restore()
	const camera = shaken
	if camera then
		shaken = nil

		if camera.CFrame == applied then
			camera.CFrame = clean
		end
	end
end

const function position_of(target: Target): Vector3?
	if typeof(target) == "Vector3" then
		return target
	elseif not (target :: Instance).Parent then
		return nil
	elseif (target :: Instance):IsA("Attachment") then
		return (target :: Attachment).WorldPosition
	elseif (target :: Instance):IsA("BasePart") then
		return (target :: BasePart).Position
	end

	return (target :: Model):GetPivot().Position
end

const function comfort(): number
	const calm = GuiService.ReducedMotionEnabled or VRService.VREnabled
	return intensity_of_all * (if calm then reduced_motion else 1)
end

local unbind: () -> ()

const function update(dt: number)
	restore()
	const camera = workspace.CurrentCamera
	local moved, turned = Vector3.zero, Vector3.zero

	for index = #playing, 1, -1 do
		const playback = playing[index]
		const alive = motion.step(playback._voice, dt)

		local felt = playback._intensity
		const target = playback._target

		if target and camera then
			const from = position_of(target)
			if from then
				const distance = vector.magnitude((camera.CFrame.Position - from) :: any)
				felt *= motion.rolloff(distance, playback._settings.near, playback._settings.far)
			else
				playback._target = nil
				motion.release(playback._voice, playback._settings.fade_out)
			end
		end

		if alive then
			const position, rotation = motion.sample(playback._voice)
			moved += position * felt
			turned += rotation * felt
		else
			table.remove(playing, index)
			playback._playing = false
			playback.ended:fire()
		end
	end

	if #playing == 0 then
		unbind()
		return
	end

	const scale = comfort()
	if not camera or scale <= 0 then
		return
	end

	moved = motion.limit(moved, most_studs) * scale
	turned = motion.limit(turned, most_degrees) * scale

	clean = camera.CFrame
	camera.CFrame = clean
		* CFrame.new(moved)
		* CFrame.Angles(math.rad(turned.X), math.rad(turned.Y), math.rad(turned.Z))
	applied = camera.CFrame
	shaken = camera
end

const function bind()
	if not bound then
		bound = true
		RunService:BindToRenderStep(BEFORE, Enum.RenderPriority.Camera.Value - 1, restore)
		RunService:BindToRenderStep(AFTER, Enum.RenderPriority.Camera.Value + 1, update)
	end
end

unbind = function()
	if bound then
		bound = false
		RunService:UnbindFromRenderStep(BEFORE)
		RunService:UnbindFromRenderStep(AFTER)
	end
end

--[ CHECKS ]--

const function check_number(value: any, least: number, said: string)
	if type(value) ~= "number" or value ~= value or value < least then
		error(`[Shake] {said} needs a number from {least}, got {tostring(value)}`, 3)
	end
end

--[ PLAYBACK ]--

--[=[
	@class ShakePlayback
	@client

	a shake that plays, from [Shake:play] and [Shake:play_at]

	```lua
	local quake = Shake.preset("earthquake"):play()
	task.wait(10)
	quake:stop()
	```
]=]
const PlaybackClass = {}
PlaybackClass.__index = PlaybackClass

--[=[
	@within ShakePlayback
	@prop ended Signal<()>
	@readonly

	fires once the shake is over, faded out or stopped
]=]

--[=[
	@within ShakePlayback
	@method is_playing
	@return boolean

	returns whether the shake still moves the camera
]=]
function PlaybackClass.is_playing(self: Playback): boolean
	return self._playing
end

--[=[
	@within ShakePlayback
	@method set_intensity
	@param intensity number -- 1 is the shake as it was built, 2 is twice as strong
	@return ShakePlayback
	@error "set_intensity needs a number from 0"

	makes the shake stronger or weaker while it plays, like an engine that
	speeds up
]=]
function PlaybackClass.set_intensity(self: Playback, intensity: number): any
	check_number(intensity, 0, "set_intensity")
	self._intensity = intensity

	return self
end

--[=[
	@within ShakePlayback
	@method stop
	@param fade number? -- seconds, the fade out of the shake by default
	@error "stop needs a number from 0"

	fades the shake out, from where it is now. a fade of 0 stops it on the next
	frame
]=]
function PlaybackClass.stop(self: Playback, fade: number?)
	const seconds = if fade == nil then self._settings.fade_out else fade
	check_number(seconds, 0, "stop")

	if self._playing then
		motion.release(self._voice, seconds)
	end
end

const function start(settings: Settings, target: Target?, intensity: number?): ShakePlayback
	if not RunService:IsClient() then
		error("[Shake] a shake plays on a client, the server has no camera", 3)
	end

	const strength = if intensity == nil then 1 else intensity
	check_number(strength, 0, "play")

	const playback = setmetatable({
		ended = Signal.new(),
		_voice = motion.new(settings, math.random() * SEEDS),
		_settings = settings,
		_target = target,
		_intensity = strength,
		_playing = true,
	}, PlaybackClass) :: any

	table.insert(playing, playback)
	bind()

	return playback
end

--[ SHAKE ]--

const function check_target(target: any)
	const kind = typeof(target)
	const fits = kind == "Vector3"
		or (kind == "Instance" and (target:IsA("PVInstance") or target:IsA("Attachment")))
	if not fits then
		error(`[Shake] play_at needs a Vector3, a part, an attachment or a model, got {kind}`, 3)
	end
end

const ShakeClass = {}
ShakeClass.__index = ShakeClass

--[=[
	@within Shake
	@method play
	@param intensity number? -- 1 by default
	@return ShakePlayback
	@error "a shake plays on a client" -- called on the server

	shakes the camera, as much wherever it is
]=]
function ShakeClass.play(self: { _settings: Settings }, intensity: number?): ShakePlayback
	return start(self._settings, nil, intensity)
end

--[=[
	@within Shake
	@method play_at
	@param target Target
	@param intensity number? -- 1 by default
	@return ShakePlayback
	@error "a shake plays on a client" -- called on the server
	@error "play_at needs a Vector3, a part, an attachment or a model"

	shakes the camera from a place, weaker as it gets farther, as set by
	[Builder:set_rolloff]. a part, an attachment or a model is followed, and
	the shake fades out once it leaves the game
]=]
function ShakeClass.play_at(self: { _settings: Settings }, target: Target, intensity: number?): ShakePlayback
	check_target(target)
	return start(self._settings, target, intensity)
end

--[ BUILDER ]--

--[=[
	@within Shake
	@interface Builder

	the settings of a shake, from [Shake.new] or [Shake.preset]. it plays as it
	is, or makes a shake to keep with [Builder:build]
]=]
const BuilderClass = {}
BuilderClass.__index = BuilderClass

type BuilderSelf = { _settings: Settings }

const function vector_of(x: number, y: number?, z: number?, said: string): Vector3
	for _, value in { x, y or x, z or x } do
		if type(value) ~= "number" or value ~= value then
			error(`[Shake] {said} needs 1 or 3 numbers, got {tostring(value)}`, 3)
		end
	end

	return Vector3.new(x, y or x, z or x)
end

--[=[
	@within Shake
	@category Builder
	@method set_position
	@param x number
	@param y number? -- the same as x by default
	@param z number? -- the same as x by default
	@return Builder
	@error "set_position needs 1 or 3 numbers"

	sets how many studs the camera moves at most to the side, up and forward.
	0 by default. it shows on what is close, like the walls of a corridor
]=]
function BuilderClass.set_position(self: BuilderSelf, x: number, y: number?, z: number?): any
	self._settings.position = vector_of(x, y, z, "set_position")
	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_rotation
	@param pitch number -- up and down
	@param yaw number? -- left and right, the same as pitch by default
	@param roll number? -- tilts the view, the same as pitch by default
	@return Builder
	@error "set_rotation needs 1 or 3 numbers"

	sets how many degrees the camera turns at most. 1 by default. the roll can
	be higher than the others: it feels strong and does not move the aim
]=]
function BuilderClass.set_rotation(self: BuilderSelf, pitch: number, yaw: number?, roll: number?): any
	self._settings.rotation = vector_of(pitch, yaw, roll, "set_rotation")
	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_kick
	@param rotation Vector3 -- degrees, the pitch, the yaw and the roll
	@param position Vector3? -- studs, none by default
	@return Builder
	@error "set_kick needs a Vector3"

	adds one push in a direction, that comes back over the fade out: a recoil,
	a punch, a landing. the noise goes on top of it

	```lua
	Shake.new():set_rotation(0.3):set_kick(Vector3.new(2, 0, 0)):set_fade_out(0.2):play()
	```
]=]
function BuilderClass.set_kick(self: BuilderSelf, rotation: Vector3, position: Vector3?): any
	const studs = position or Vector3.zero
	if typeof(rotation) ~= "Vector3" or typeof(studs) ~= "Vector3" then
		error("[Shake] set_kick needs a Vector3 of degrees, then a Vector3 of studs or nothing", 2)
	end

	self._settings.kick_rotation = rotation
	self._settings.kick_position = studs

	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_frequency
	@param frequency number
	@return Builder
	@error "set_frequency needs a number from 0"

	sets about how many times a second the camera sways. 10 by default. 1 is a
	hand holding a camera, 5 an earthquake, 20 a machine
]=]
function BuilderClass.set_frequency(self: BuilderSelf, frequency: number): any
	check_number(frequency, 0, "set_frequency")
	self._settings.frequency = frequency

	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_fade_in
	@param seconds number
	@return Builder
	@error "set_fade_in needs a number from 0"

	sets how long the shake takes to reach its full strength. 0 by default
]=]
function BuilderClass.set_fade_in(self: BuilderSelf, seconds: number): any
	check_number(seconds, 0, "set_fade_in")
	self._settings.fade_in = seconds

	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_fade_out
	@param seconds number
	@return Builder
	@error "set_fade_out needs a number from 0"

	sets how long the shake takes to calm down. 0.5 by default
]=]
function BuilderClass.set_fade_out(self: BuilderSelf, seconds: number): any
	check_number(seconds, 0, "set_fade_out")
	self._settings.fade_out = seconds

	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_duration
	@param seconds number
	@return Builder
	@error "set_duration needs a number from 0"

	sets how long the shake stays at full strength between its fades. 0 by
	default
]=]
function BuilderClass.set_duration(self: BuilderSelf, seconds: number): any
	check_number(seconds, 0, "set_duration")
	self._settings.duration = seconds

	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_loop
	@param loop boolean
	@return Builder

	keeps the shake at full strength until [ShakePlayback:stop]
]=]
function BuilderClass.set_loop(self: BuilderSelf, loop: boolean): any
	self._settings.duration = if loop then math.huge else 0
	return self
end

--[=[
	@within Shake
	@category Builder
	@method set_rolloff
	@param near number
	@param far number
	@return Builder
	@error "set_rolloff needs far above near"

	sets how far [Shake:play_at] is felt: at full strength up to `near` studs
	from the camera, not at all past `far`. 10 and 60 by default
]=]
function BuilderClass.set_rolloff(self: BuilderSelf, near: number, far: number): any
	check_number(near, 0, "set_rolloff")
	check_number(far, 0, "set_rolloff")

	if far <= near then
		error(`[Shake] set_rolloff needs far above near, got {near} and {far}`, 2)
	end

	self._settings.near = near
	self._settings.far = far

	return self
end

--[=[
	@within Shake
	@category Builder
	@method build
	@return Shake

	makes the shake, to play many times. the builder can still change and build
	another one
]=]
function BuilderClass.build(self: BuilderSelf): Shake
	return setmetatable({ _settings = table.freeze(table.clone(self._settings)) }, ShakeClass) :: any
end

--[=[
	@within Shake
	@category Builder
	@method play
	@param intensity number? -- 1 by default
	@return ShakePlayback

	builds the shake and plays it once, like [Shake:play]
]=]
function BuilderClass.play(self: BuilderSelf, intensity: number?): ShakePlayback
	return start(table.clone(self._settings), nil, intensity)
end

--[=[
	@within Shake
	@category Builder
	@method play_at
	@param target Target
	@param intensity number? -- 1 by default
	@return ShakePlayback

	builds the shake and plays it once from a place, like [Shake:play_at]
]=]
function BuilderClass.play_at(self: BuilderSelf, target: Target, intensity: number?): ShakePlayback
	check_target(target)
	return start(table.clone(self._settings), target, intensity)
end

--[ MODULE ]--

--[=[
	@within Shake
	@function new
	@return Builder

	makes a shake to set up: 1 degree on every axis, 10 times a second, gone in
	half a second
]=]
const function new(): Builder
	return setmetatable({
		_settings = {
			position = Vector3.zero,
			rotation = Vector3.new(1, 1, 1),
			frequency = 10,
			fade_in = 0,
			duration = 0,
			fade_out = 0.5,
			kick_position = Vector3.zero,
			kick_rotation = Vector3.zero,
			near = 10,
			far = 60,
		},
	}, BuilderClass) :: any
end

--[=[
	@within Shake
	@function preset
	@param name Preset
	@return Builder
	@error "there is no preset named"

	returns the settings of a ready shake, to play as they are or to change

	```lua
	Shake.preset("explosion"):play_at(bomb.Position)

	-- an explosion felt from farther
	local Nuke = Shake.preset("explosion"):set_fade_out(4):set_rolloff(200, 2000):build()
	```
]=]
const function preset(name: Preset): Builder
	const values = (presets :: any)[name]
	if not values then
		error(`[Shake] there is no preset named {tostring(name)}`, 2)
	end

	const builder = new()
	for key, value in values do
		(builder :: any)._settings[key] = value
	end

	return builder
end

--[=[
	@within Shake
	@function set_intensity
	@param intensity number -- 0 turns every shake off, 1 by default
	@error "set_intensity needs a number from 0"

	scales every shake, playing or not: the camera shake setting of a game
]=]
const function set_intensity(intensity: number)
	check_number(intensity, 0, "set_intensity")
	intensity_of_all = intensity
end

--[=[
	@within Shake
	@function get_intensity
	@return number

	returns what [Shake.set_intensity] was given, 1 by default
]=]
const function get_intensity(): number
	return intensity_of_all
end

--[=[
	@within Shake
	@function set_reduced_motion
	@param intensity number -- 0 by default
	@error "set_reduced_motion needs a number from 0"

	sets how much shakes are felt by players who turned on reduced motion in
	the settings of Roblox, or who play in VR. shakes make some of them sick,
	so keep it low
]=]
const function set_reduced_motion(intensity: number)
	check_number(intensity, 0, "set_reduced_motion")
	reduced_motion = intensity
end

--[=[
	@within Shake
	@function set_limit
	@param studs number -- 3 by default
	@param degrees number -- 15 by default
	@error "set_limit needs a number from 0"

	sets how far all the shakes together can move and turn the camera. they
	bend toward the limit, so many explosions at once stay readable
]=]
const function set_limit(studs: number, degrees: number)
	check_number(studs, 0, "set_limit")
	check_number(degrees, 0, "set_limit")

	most_studs = studs
	most_degrees = degrees
end

--[=[
	@within Shake
	@function stop_all
	@param fade number? -- seconds, the fade out of each shake by default

	fades out every shake that plays, when a cutscene starts for example
]=]
const function stop_all(fade: number?)
	for _, playback in table.clone(playing) do
		PlaybackClass.stop(playback, fade)
	end
end

--[=[
	@within Shake
	@function get_cframe
	@return CFrame

	returns where the camera is without the shake, to aim or to cast a ray that
	the shakes do not move

	```lua
	local origin = Shake.get_cframe()
	workspace:Raycast(origin.Position, origin.LookVector * 500)
	```
]=]
const function get_cframe(): CFrame
	const camera = workspace.CurrentCamera
	if shaken and camera == shaken and camera.CFrame == applied then
		return clean
	end

	return if camera then camera.CFrame else CFrame.identity
end

--[=[
	@within Shake
	@function is
	@param value any
	@return boolean

	returns whether `value` is a Shake made by [Builder:build]
]=]
const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == ShakeClass
end

return table.freeze({
	new = new,
	preset = preset,
	set_intensity = set_intensity,
	get_intensity = get_intensity,
	set_reduced_motion = set_reduced_motion,
	set_limit = set_limit,
	stop_all = stop_all,
	get_cframe = get_cframe,
	is = is,
})

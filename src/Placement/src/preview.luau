--!strict

const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const Input = require(script.Parent.Parent.Input)
const Signal = require(script.Parent.Parent.Signal)
const Void = require(script.Parent.Parent.Void)

const geometry = require("./geometry")

type Signal<T...> = Signal.Signal<T...>
type Spot = geometry.Spot

export type PlacementPreview = {
	confirmed: Signal<Spot>,
	denied: Signal<string>,
	changed: Signal<Spot, boolean, string?>,
	ended: Signal<boolean>,
	rotate: (self: PlacementPreview, degrees: number?) -> (),
	confirm: (self: PlacementPreview) -> boolean,
	cancel: (self: PlacementPreview) -> (),
	set_repeat: (self: PlacementPreview, again: boolean) -> PlacementPreview,
	set_smoothness: (self: PlacementPreview, seconds: number) -> PlacementPreview,
	get_spot: (self: PlacementPreview) -> (Spot?, boolean, string?),
	get_ghost: (self: PlacementPreview) -> Model | BasePart,
	is_active: (self: PlacementPreview) -> boolean,
}

export type Actions = { rotate: Input.KeyAction, confirm: Input.KeyAction, cancel: Input.KeyAction }

export type Config = {
	model: any,
	moved: Instance?,
	rotation: number,
	step: number,
	surface: BasePart,
	container: Instance?,
	valid: Color3,
	invalid: Color3,
	spot_at: (x: number, z: number, rotation: number) -> Spot,
	judge: (spot: Spot) -> (boolean, string?),
	pivot_at: (spot: Spot) -> CFrame,
}

type Self = {
	confirmed: Signal<Spot>,
	denied: Signal<string>,
	changed: Signal<Spot, boolean, string?>,
	ended: Signal<boolean>,
	_config: Config,
	_ghost: any,
	_highlight: Highlight,
	_void: Void.Void,
	_rotation: number,
	_spot: Spot?,
	_ok: boolean,
	_why: string?,
	_checked: number,
	_repeat: boolean,
	_smoothness: number,
	_active: boolean,
	_confirmed: boolean,
}

const FREE_TURN = 15

const RECHECK = 0.25

const SMOOTHNESS = 0.05
const RAY_LENGTH = 2000

const PRIORITY = 1000

local current: Self? = nil

local touch: Vector3? = nil

local actions: Actions? = nil
local context: any = nil

const PlacementPreview = {}
PlacementPreview.__index = PlacementPreview

--[=[
	@class PlacementPreview

	the ghost of an object that a player is placing, from
	[PlacementArea:start]. it is green where the object can go, and red where it
	cannot

	a click places, `R` turns, and `X` or the right mouse button cancels. a
	gamepad uses `A`, `R1` and `B`. on a touch screen a finger moves the ghost,
	and the game shows its own buttons, which call [PlacementPreview:confirm],
	[PlacementPreview:rotate] and [PlacementPreview:cancel]. change the keys with
	[Placement.get_actions]
]=]

--[=[
	@within PlacementPreview
	@prop confirmed Signal<Spot>
	@readonly

	fires when the player places the object, with where. send it to the server,
	which checks it again
]=]

--[=[
	@within PlacementPreview
	@prop denied Signal<string>
	@readonly

	fires with the [Reason] when the player tries to place it where it cannot go
]=]

--[=[
	@within PlacementPreview
	@prop changed Signal<Spot, boolean, string?>
	@readonly

	fires with each new spot, whether the object can go there, and the [Reason]
	when it cannot
]=]

--[=[
	@within PlacementPreview
	@prop ended Signal<boolean>
	@readonly

	fires once when it is over, with whether something was placed
]=]

const function finish(self: Self)
	if not self._active then
		return
	end

	self._active = false

	if current == self then
		current = nil
		context:set_enabled(false)
	end

	self._void:destroy()
	self.ended:fire(self._confirmed)
end

--[=[
	@within PlacementPreview
	@method rotate
	@param degrees number? -- the rotation step of the area by default

	turns the object
]=]
function PlacementPreview.rotate(self: Self, degrees: number?)
	const step = self._config.step
	const turned = self._rotation + (degrees or (if step > 0 then step else FREE_TURN))
	self._rotation = (if step > 0 then math.round(turned / step) * step else turned) % 360
end

--[=[
	@within PlacementPreview
	@method confirm
	@return boolean

	places the object where the ghost is: fires [PlacementPreview.confirmed] and
	ends. returns false, and fires [PlacementPreview.denied], when it cannot go
	there
]=]
function PlacementPreview.confirm(self: Self): boolean
	const spot = self._spot
	if not self._active or not spot then
		return false
	end

	const ok, why = self._config.judge(spot)
	self._ok, self._why = ok, why

	if not ok then
		self._highlight.FillColor = self._config.invalid
		self.denied:fire(why or "refused")

		return false
	end

	self._confirmed = true
	self.confirmed:fire(table.clone(spot))

	if not self._repeat then
		finish(self)
	end

	return true
end

--[=[
	@within PlacementPreview
	@method cancel

	ends it without placing anything
]=]
function PlacementPreview.cancel(self: Self)
	finish(self)
end

--[=[
	@within PlacementPreview
	@method set_repeat
	@param again boolean
	@return PlacementPreview

	keeps going after each object placed, to make a wall without opening the menu
	again. false by default
]=]
function PlacementPreview.set_repeat(self: Self, again: boolean): any
	self._repeat = again == true
	return self
end

--[=[
	@within PlacementPreview
	@method set_smoothness
	@param seconds number -- 0.05 by default, 0 to jump
	@return PlacementPreview
	@error "set_smoothness needs a number from 0"

	sets how long the ghost takes to slide most of the way to its spot
]=]
function PlacementPreview.set_smoothness(self: Self, seconds: number): any
	if type(seconds) ~= "number" or not (seconds >= 0) then
		error(`[Placement] set_smoothness needs a number from 0, got {tostring(seconds)}`, 2)
	end

	self._smoothness = seconds
	return self
end

--[=[
	@within PlacementPreview
	@method get_spot
	@return (Spot?, boolean, string?)

	returns where the object would go now, whether it can, and the [Reason] when
	it cannot. the spot is nil until the player points at the area
]=]
function PlacementPreview.get_spot(self: Self): (Spot?, boolean, string?)
	const spot = self._spot
	return if spot then table.clone(spot) else nil, self._ok, self._why
end

--[=[
	@within PlacementPreview
	@method get_ghost
	@return Model | BasePart

	returns the ghost, to change how it looks. it is destroyed at the end
]=]
function PlacementPreview.get_ghost(self: Self): Model | BasePart
	return self._ghost
end

--[=[
	@within PlacementPreview
	@method is_active
	@return boolean

	returns whether it is still going
]=]
function PlacementPreview.is_active(self: Self): boolean
	return self._active
end

function PlacementPreview.__tostring(self: Self): string
	return `PlacementPreview({self._config.model.Name})`
end

const function aim(): Ray?
	const camera = workspace.CurrentCamera
	if not camera then
		return nil
	end

	const preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Gamepad then
		const size = camera.ViewportSize
		return camera:ViewportPointToRay(size.X / 2, size.Y / 2)
	elseif preferred == Enum.PreferredInput.Touch then
		const finger = touch
		return if finger then camera:ScreenPointToRay(finger.X, finger.Y) else nil
	end

	const mouse = UserInputService:GetMouseLocation()
	return camera:ViewportPointToRay(mouse.X, mouse.Y)
end

const function pointed(config: Config): Vector3?
	const ray = aim()
	if not ray then
		return nil
	end

	const frame = config.surface.CFrame

	if config.container then
		const params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { config.container }

		const hit = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
		if hit then
			return (frame:PointToObjectSpace(hit.Position))
		end
	end

	const origin = frame:PointToObjectSpace(ray.Origin)
	const direction = frame:VectorToObjectSpace(ray.Direction)

	if math.abs(direction.Y) < 1e-4 then
		return nil
	end

	const distance = (config.surface.Size.Y / 2 - origin.Y) / direction.Y
	return if distance > 0 then origin + direction * distance else nil
end

const function is_same(a: Spot?, b: Spot): boolean
	return a ~= nil and a.x == b.x and a.y == b.y and a.z == b.z and a.rotation == b.rotation
end

const function step(self: Self, dt: number)
	const config = self._config
	const before = self._spot
	const point = pointed(config)
	local spot = before

	if point then
		spot = config.spot_at(point.X, point.Z, self._rotation)
	elseif before and before.rotation ~= self._rotation then
		spot = config.spot_at(before.x, before.z, self._rotation)
	end

	if not spot then
		return
	end

	const moved = not is_same(before, spot)
	if moved or os.clock() - self._checked >= RECHECK then
		const was, reason = self._ok, self._why

		self._spot = spot
		self._checked = os.clock()

		self._ok, self._why = config.judge(spot)
		self._highlight.FillColor = if self._ok then config.valid else config.invalid

		if moved or was ~= self._ok or reason ~= self._why then
			self.changed:fire(table.clone(spot), self._ok, self._why)
		end

		if not self._active then
			return
		end
	end

	const goal = config.pivot_at(spot)

	if not before then
		self._ghost.Parent = workspace
		self._ghost:PivotTo(goal)
	else
		const alpha = if self._smoothness > 0 then 1 - math.exp(-dt / self._smoothness) else 1
		self._ghost:PivotTo(self._ghost:GetPivot():Lerp(goal, alpha))
	end
end

const function parts_of(model: any): { any }
	const list: { any } = if model:IsA("BasePart") then { model } else {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(list, part)
		end
	end

	return list
end

const function make_ghost(model: any): any
	const archivable = model.Archivable
	model.Archivable = true
	const ghost = model:Clone()

	model.Archivable = archivable

	for _, part in parts_of(ghost) do
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
	end

	for _, inner in ghost:GetDescendants() do
		if inner:IsA("BaseScript") then
			inner.Enabled = false
		end
	end

	return ghost
end

const preview = {}

function preview.get_actions(): Actions
	if actions then
		return actions
	end

	if not RunService:IsClient() then
		error("[Placement] get_actions runs on a client only", 3)
	end

	context = Input.context("Placement"):set_priority(PRIORITY):set_sink(true):set_enabled(false)
	const made: Actions = {
		rotate = Input.new("R", Enum.KeyCode.ButtonR1):set_context(context),
		confirm = Input.new("Mouse1", Enum.KeyCode.ButtonA):set_context(context),
		cancel = Input.new("X", "Mouse2", Enum.KeyCode.ButtonB):set_context(context),
	}

	made.rotate.pressed:connect(function()
		if current then
			PlacementPreview.rotate(current)
		end
	end)

	made.confirm.pressed:connect(function()
		if current then
			PlacementPreview.confirm(current)
		end
	end)

	made.cancel.pressed:connect(function()
		if current then
			finish(current)
		end
	end)

	const function follow(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.Touch and not processed then
			touch = input.Position
		end
	end

	UserInputService.InputBegan:Connect(follow)
	UserInputService.InputChanged:Connect(follow)
	actions = made

	return made
end

function preview.new(config: Config): PlacementPreview
	if not RunService:IsClient() then
		error("[Placement] start runs on a client only", 3)
	end

	preview.get_actions()

	if current then
		finish(current)
	end

	const ghost = make_ghost(config.model)
	const highlight = Instance.new("Highlight")

	highlight.FillColor = config.invalid
	highlight.FillTransparency = 0.6
	highlight.OutlineTransparency = 1
	highlight.Adornee = ghost
	highlight.Parent = ghost

	const void = Void.new()
	void:add(ghost)

	if config.moved then
		const hidden = parts_of(config.moved)
		for _, part in hidden do
			part.LocalTransparencyModifier = 1
		end

		void:add(function()
			for _, part in hidden do
				part.LocalTransparencyModifier = 0
			end
		end)
	end

	const self: Self = setmetatable({
		confirmed = Signal.new(),
		denied = Signal.new(),
		changed = Signal.new(),
		ended = Signal.new(),
		_config = config,
		_ghost = ghost,
		_highlight = highlight,
		_void = void,
		_rotation = config.rotation,
		_ok = false,
		_checked = 0,
		_repeat = false,
		_smoothness = SMOOTHNESS,
		_active = true,
		_confirmed = false,
	}, PlacementPreview) :: any

	current = self
	touch = nil

	context:set_enabled(true)
	void:add(RunService.PreRender:Connect(function(dt: number)
		step(self, dt)
	end))

	return self :: any
end

return preview

--!strict

const Signal = require(script.Parent.Parent.Signal)

const geometry = require("./geometry")
const previews = require("./preview")

type Signal<T...> = Signal.Signal<T...>
type Box = geometry.Box
type Spot = geometry.Spot

export type Reason =
	"invalid"
	| "missing"
	| "outside"
	| "too_high"
	| "off_grid"
	| "overlap"
	| "floating"
	| "supports"
	| "refused"

export type Rule = (model: Model | BasePart, spot: Spot) -> (boolean, string?)

export type PlacementArea = {
	placed: Signal<Model | BasePart, Spot>,
	removed: Signal<Model | BasePart>,
	check: (self: PlacementArea, model: Model | BasePart, spot: any) -> (boolean, string?),
	place: (self: PlacementArea, model: Model | BasePart, spot: any) -> (boolean, string?),
	move: (self: PlacementArea, model: Model | BasePart, spot: any) -> (boolean, string?),
	remove: (self: PlacementArea, model: Model | BasePart) -> (boolean, string?),
	start: (self: PlacementArea, model: Model | BasePart) -> previews.PlacementPreview,
	snap: (self: PlacementArea, model: Model | BasePart, position: Vector3, rotation: number?) -> Spot,
	get_items: (self: PlacementArea) -> { Model | BasePart },
	get_spot: (self: PlacementArea, model: Model | BasePart) -> Spot?,
	get_cframe: (self: PlacementArea, model: Model | BasePart, spot: Spot) -> CFrame,
	get_surface: (self: PlacementArea) -> BasePart,
	get_container: (self: PlacementArea) -> Instance,
}

export type Config = {
	surface: BasePart,
	container: Instance,
	grid: number,
	step: number,
	stacking: boolean,
	height: number,
	rule: Rule?,
	valid: Color3,
	invalid: Color3,
}

type Self = {
	placed: Signal<any, Spot>,
	removed: Signal<any>,
	_config: Config,
}

const POSITION = "PlacementPosition"
const ROTATION = "PlacementRotation"
const SIZE = "PlacementSize"

const TOLERANCE = geometry.TOLERANCE

const PlacementArea = {}
PlacementArea.__index = PlacementArea

--[=[
	@class PlacementArea

	a surface to place objects on, from [Placement.new]. make the same one on
	the server and on the client, with the same settings

	```lua
	-- server: never trust the spot of a client, place checks it again
	place_remote.OnServerEvent:Connect(function(player, name, spot)
		local template = items[name]
		if template and owns(player, name) then
			local model = template:Clone()
			if plots[player]:place(model, spot) then
				take(player, name)
			else
				model:Destroy()
			end
		end
	end)
	```
]=]

--[=[
	@within PlacementArea
	@prop placed Signal<Model | BasePart, Spot>
	@readonly

	fires with an object [PlacementArea:place] or [PlacementArea:move] put
	somewhere, on the side that called it
]=]

--[=[
	@within PlacementArea
	@prop removed Signal<Model | BasePart>
	@readonly

	fires with an object just before [PlacementArea:remove] destroys it
]=]

const function check_model(value: any, said: string)
	if typeof(value) ~= "Instance" or not ((value :: any):IsA("Model") or (value :: any):IsA("BasePart")) then
		error(`[Placement] {said} needs a Model or a BasePart, got {typeof(value)}`, 3)
	end
end

const function measure(model: any): (Vector3, Vector3)
	const pivot: CFrame = model:GetPivot()
	local low_x, low_y, low_z = math.huge, math.huge, math.huge
	local high_x, high_y, high_z = -math.huge, -math.huge, -math.huge

	const function add(part: any)
		const here = pivot:ToObjectSpace(part.CFrame)
		const right, up, look = here.RightVector, here.UpVector, here.LookVector
		const w, h, d = part.Size.X / 2, part.Size.Y / 2, part.Size.Z / 2

		const x = math.abs(right.X) * w + math.abs(up.X) * h + math.abs(look.X) * d
		const y = math.abs(right.Y) * w + math.abs(up.Y) * h + math.abs(look.Y) * d
		const z = math.abs(right.Z) * w + math.abs(up.Z) * h + math.abs(look.Z) * d

		const center = here.Position
		low_x, high_x = math.min(low_x, center.X - x), math.max(high_x, center.X + x)
		low_y, high_y = math.min(low_y, center.Y - y), math.max(high_y, center.Y + y)
		low_z, high_z = math.min(low_z, center.Z - z), math.max(high_z, center.Z + z)
	end

	if model:IsA("BasePart") then
		add(model)
	end

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			add(part)
		end
	end

	if low_x > high_x then
		error(`[Placement] {model:GetFullName()} has no part, so it has no size`, 3)
	end

	return Vector3.new(high_x - low_x, high_y - low_y, high_z - low_z),
		Vector3.new((low_x + high_x) / 2, (low_y + high_y) / 2, (low_z + high_z) / 2)
end

const function read_item(model: Instance): Box?
	const position: any, size: any = model:GetAttribute(POSITION), model:GetAttribute(SIZE)
	if typeof(position) ~= "Vector3" or typeof(size) ~= "Vector3" then
		return nil
	end

	const rotation: any = model:GetAttribute(ROTATION)
	const turn = if type(rotation) == "number" then rotation else 0

	return { spot = geometry.spot(position.X, position.Y, position.Z, turn), size = size }
end

const function boxes(self: Self, ignored: Instance?): { [Instance]: Box }
	const list: { [Instance]: Box } = {}
	for _, child in self._config.container:GetChildren() do
		const box = if child == ignored then nil else read_item(child)
		if box then
			list[child] = box
		end
	end

	return list
end

const function top_at(list: { [Instance]: Box }, x: number, z: number): number
	local top = 0
	for _, box in list do
		if geometry.covers(box, x, z) then
			top = math.max(top, box.spot.y + box.size.Y)
		end
	end

	return top
end

const function judge(self: Self, model: any, box: Box, ignored: Instance?): (boolean, string?)
	const config = self._config
	const spot, surface = box.spot, config.surface.Size

	if not geometry.is_inside(box, surface) then
		return false, "outside"
	elseif spot.y + box.size.Y > config.height + TOLERANCE then
		return false, "too_high"
	end

	if config.step > 0 then
		const off = (spot.rotation + config.step / 2) % config.step - config.step / 2
		if math.abs(off) > TOLERANCE then
			return false, "off_grid"
		end
	end

	if config.grid > 0 then
		const x, z = geometry.snap(spot.x, spot.z, box.size, spot.rotation, surface, config.grid)
		if math.abs(x - spot.x) > TOLERANCE or math.abs(z - spot.z) > TOLERANCE then
			return false, "off_grid"
		end
	end

	local grounded = math.abs(spot.y) <= TOLERANCE
	for _, other in boxes(self, ignored) do
		if geometry.overlaps(box, other) then
			return false, "overlap"
		elseif config.stacking and geometry.rests_on(box, other) then
			grounded = true
		end
	end

	if not grounded then
		return false, "floating"
	end

	if config.rule then
		const ok, why = config.rule(model, table.clone(spot))
		if ok ~= true then
			return false, why or "refused"
		end
	end

	return true, nil
end

const function supports(self: Self, model: Instance): boolean
	const box = read_item(model)
	if box and self._config.stacking then
		for _, other in boxes(self, model) do
			if other.spot.y > TOLERANCE and geometry.rests_on(other, box) then
				return true
			end
		end
	end

	return false
end

const function pivot_at(self: Self, spot: Spot, size: Vector3, middle: Vector3): CFrame
	const surface = self._config.surface
	return surface.CFrame
		* CFrame.new(spot.x, surface.Size.Y / 2 + spot.y + size.Y / 2, spot.z)
		* CFrame.Angles(0, math.rad(spot.rotation), 0)
		* CFrame.new(-middle.X, -middle.Y, -middle.Z)
end

const function put(self: Self, model: any, spot: Spot, size: Vector3, middle: Vector3)
	model:PivotTo(pivot_at(self, spot, size, middle))

	model:SetAttribute(POSITION, Vector3.new(spot.x, spot.y, spot.z))
	model:SetAttribute(ROTATION, spot.rotation)
	model:SetAttribute(SIZE, size)

	model.Parent = self._config.container
	self.placed:fire(model, table.clone(spot))
end

const function is_item(self: Self, model: Instance): boolean
	return model.Parent == self._config.container and read_item(model) ~= nil
end

--[=[
	@within PlacementArea
	@method check
	@param model Model | BasePart -- a template or a placed object, which does not block itself
	@param spot any -- a [Spot]. anything else is `"invalid"`, so it can come from a client
	@return (boolean, string?)
	@error "check needs a Model or a BasePart"

	returns whether `model` can be at `spot`, and the [Reason] when it cannot
]=]
function PlacementArea.check(self: Self, model: Model | BasePart, spot: any): (boolean, string?)
	check_model(model, "check")
	const clean = geometry.read(spot)

	if not clean then
		return false, "invalid"
	end

	const size = measure(model)
	return judge(self, model, { spot = clean, size = size }, model)
end

--[=[
	@within PlacementArea
	@method place
	@param model Model | BasePart -- a clone of the template
	@param spot any -- a [Spot], which can come from a client
	@return (boolean, string?)
	@error "place needs a Model or a BasePart"
	@error "is already placed"

	checks `spot`, then puts `model` there and in the container of the area.
	returns false and the [Reason] when it cannot, with nothing changed. anchor
	the parts of the template, it does not do it

	```lua
	-- load a saved base. the ones at the bottom first, when they are stacked
	table.sort(saved, function(a, b)
		return a.spot.y < b.spot.y
	end)
	for _, item in saved do
		local template = items:FindFirstChild(item.name)
		if template then
			area:place(template:Clone(), item.spot)
		end
	end
	```
]=]
function PlacementArea.place(self: Self, model: Model | BasePart, spot: any): (boolean, string?)
	check_model(model, "place")

	if is_item(self, model) then
		error(`[Placement] {model.Name} is already placed, use move`, 2)
	end

	const clean = geometry.read(spot)
	if not clean then
		return false, "invalid"
	end

	const size, middle = measure(model)
	const ok, why = judge(self, model, { spot = clean, size = size }, model)

	if ok then
		put(self, model, clean, size, middle)
	end

	return ok, why
end

--[=[
	@within PlacementArea
	@method move
	@param model Model | BasePart
	@param spot any -- a [Spot], which can come from a client
	@return (boolean, string?)
	@error "move needs a Model or a BasePart"

	moves a placed object. returns false and the [Reason] when it cannot:
	`"missing"` when it is not placed here, `"supports"` when another one stands
	on it
]=]
function PlacementArea.move(self: Self, model: Model | BasePart, spot: any): (boolean, string?)
	check_model(model, "move")
	const clean = geometry.read(spot)

	if not clean then
		return false, "invalid"
	elseif not is_item(self, model) then
		return false, "missing"
	elseif supports(self, model) then
		return false, "supports"
	end

	const size, middle = measure(model)
	const ok, why = judge(self, model, { spot = clean, size = size }, model)

	if ok then
		put(self, model, clean, size, middle)
	end

	return ok, why
end

--[=[
	@within PlacementArea
	@method remove
	@param model Model | BasePart
	@return (boolean, string?)
	@error "remove needs a Model or a BasePart"

	destroys a placed object. returns false and the [Reason] when it cannot:
	`"missing"` when it is not placed here, `"supports"` when another one stands
	on it
]=]
function PlacementArea.remove(self: Self, model: Model | BasePart): (boolean, string?)
	check_model(model, "remove")

	if not is_item(self, model) then
		return false, "missing"
	elseif supports(self, model) then
		return false, "supports"
	end

	self.removed:fire(model)
	model:Destroy()

	return true, nil
end

--[=[
	@within PlacementArea
	@method start
	@client
	@param model Model | BasePart -- a template, or a placed object to move it
	@return PlacementPreview
	@error "start needs a Model or a BasePart"
	@error "start runs on a client only"

	shows a ghost of `model` that follows the mouse, the finger or the middle of
	the screen with a gamepad, until the player confirms or cancels. there is one
	preview at a time, so it cancels the one before

	a placed object is hidden while it is moved, and shown again at the end

	```lua
	local preview = area:start(items.Chair)
	preview.confirmed:connect(function(spot)
		place_remote:FireServer("Chair", spot)
	end)
	```
]=]
function PlacementArea.start(self: Self, model: Model | BasePart): previews.PlacementPreview
	check_model(model, "start")

	const config = self._config
	const moved: Instance? = if is_item(self, model) then model else nil
	const size, middle = measure(model)
	const box = read_item(model)

	return previews.new({
		model = model,
		moved = moved,
		rotation = if box then box.spot.rotation else 0,
		step = config.step,
		surface = config.surface,
		container = if config.stacking then config.container else nil,
		valid = config.valid,
		invalid = config.invalid,
		spot_at = function(x: number, z: number, rotation: number): Spot
			const snapped_x, snapped_z = geometry.snap(x, z, size, rotation, config.surface.Size, config.grid)
			const y = if config.stacking then top_at(boxes(self, moved), snapped_x, snapped_z) else 0

			return geometry.spot(snapped_x, y, snapped_z, rotation)
		end,
		judge = function(spot: Spot): (boolean, string?)
			if moved and supports(self, moved) then
				return false, "supports"
			end

			return judge(self, model, { spot = spot, size = size }, moved)
		end,
		pivot_at = function(spot: Spot): CFrame
			return pivot_at(self, spot, size, middle)
		end,
	})
end

--[=[
	@within PlacementArea
	@method snap
	@param model Model | BasePart
	@param position Vector3 -- in the world
	@param rotation number? -- degrees, 0 by default
	@return Spot
	@error "snap needs a Model or a BasePart"

	returns the spot of `model` closest to a point of the world, on the grid and
	inside of the area. it may still be taken, see [PlacementArea:check]. for a
	game that does its own preview, or an NPC that builds
]=]
function PlacementArea.snap(self: Self, model: Model | BasePart, position: Vector3, rotation: number?): Spot
	check_model(model, "snap")
	const config = self._config
	local turn = rotation or 0

	if config.step > 0 then
		turn = math.round(turn / config.step) * config.step
	end

	const here = config.surface.CFrame:PointToObjectSpace(position)
	const size = measure(model)
	const x, z = geometry.snap(here.X, here.Z, size, turn, config.surface.Size, config.grid)

	return geometry.spot(x, if config.stacking then top_at(boxes(self, model), x, z) else 0, z, turn)
end

--[=[
	@within PlacementArea
	@method get_items
	@return { Model | BasePart }

	returns every object placed here

	```lua
	-- what to save
	local saved = {}
	for _, model in area:get_items() do
		table.insert(saved, { name = model.Name, spot = area:get_spot(model) })
	end
	```
]=]
function PlacementArea.get_items(self: Self): { any }
	const list: { any } = {}
	for _, child in self._config.container:GetChildren() do
		if read_item(child) then
			table.insert(list, child)
		end
	end

	return list
end

--[=[
	@within PlacementArea
	@method get_spot
	@param model Model | BasePart
	@return Spot?
	@error "get_spot needs a Model or a BasePart"

	returns where `model` is placed, or nil when it is not placed here
]=]
function PlacementArea.get_spot(self: Self, model: Model | BasePart): Spot?
	check_model(model, "get_spot")
	const box = if model.Parent == self._config.container then read_item(model) else nil

	return if box then box.spot else nil
end

--[=[
	@within PlacementArea
	@method get_cframe
	@param model Model | BasePart
	@param spot Spot
	@return CFrame
	@error "get_cframe needs a Model or a BasePart"
	@error "get_cframe needs a Spot"

	returns the CFrame to give to `PivotTo` for `model` to be at `spot`
]=]
function PlacementArea.get_cframe(self: Self, model: Model | BasePart, spot: Spot): CFrame
	check_model(model, "get_cframe")
	const clean = geometry.read(spot)

	if not clean then
		error(`[Placement] get_cframe needs a Spot, got {typeof(spot)}`, 2)
	end

	return pivot_at(self, clean, measure(model))
end

--[=[
	@within PlacementArea
	@method get_surface
	@return BasePart

	returns the part it was made with
]=]
function PlacementArea.get_surface(self: Self): BasePart
	return self._config.surface
end

--[=[
	@within PlacementArea
	@method get_container
	@return Instance

	returns the instance that holds what is placed
]=]
function PlacementArea.get_container(self: Self): Instance
	return self._config.container
end

function PlacementArea.__tostring(self: Self): string
	return `PlacementArea({self._config.surface:GetFullName()})`
end

const area = {}

function area.new(config: Config): PlacementArea
	return setmetatable({ placed = Signal.new(), removed = Signal.new(), _config = config }, PlacementArea) :: any
end

return area

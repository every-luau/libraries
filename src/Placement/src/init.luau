--!strict
--[=[
	@class Placement

	Placement lets players place objects on a surface with the mouse, touch or a gamepad, on a grid or freely, with a preview on the client and the same check on the server

	make the same area on both sides. the client shows a ghost that snaps to the
	grid and turns red where the object cannot go. the server runs the same
	check on what the client sends, so an exploiter cannot place outside of their
	plot, inside of another object or in the air

	```lua
	local Placement = require(path.to.Placement)

	local area = Placement.new(plot.Floor)
		:set_grid(4)
		:set_container(plot.Objects)
		:build()

	-- client
	area:start(items.Chair).confirmed:connect(function(spot)
		place_remote:FireServer("Chair", spot)
	end)

	-- server
	place_remote.OnServerEvent:Connect(function(player, name, spot)
		local ok, reason = area:place(items[name]:Clone(), spot)
	end)
	```

	a [Spot] is from the center of the surface, so it can be saved as it is and
	loaded on another plot of the same size

	:::info
	an object is the box around its parts, upright on its pivot. two boxes can
	touch, and cannot overlap
	:::
]=]

const areas = require("@self/area")
const geometry = require("@self/geometry")
const previews = require("@self/preview")

export type PlacementArea = areas.PlacementArea
export type PlacementPreview = previews.PlacementPreview

--[=[
	@within Placement
	@interface Spot
	.x number -- from the center of the surface, in studs
	.y number -- from its top. 0 unless it is stacked
	.z number
	.rotation number -- in degrees, from 0 to 360

	where an object is on its area, in a plain table that can go through a remote
	and in a DataStore
]=]
export type Spot = geometry.Spot

--[=[
	@within Placement
	@type Reason "invalid" | "missing" | "outside" | "too_high" | "off_grid" | "overlap" | "floating" | "supports" | "refused"

	why an object cannot go somewhere. `"invalid"`: the spot is not one.
	`"missing"`: the object is not placed here. `"off_grid"`: only a client that
	cheats sends it, or a base saved with another grid. `"floating"`: nothing is
	under it. `"supports"`: another object stands on it. `"refused"`: the rule
	said no without a reason of its own
]=]
export type Reason = areas.Reason

export type Builder = {
	set_grid: (self: Builder, studs: number) -> Builder,
	set_rotation_step: (self: Builder, degrees: number) -> Builder,
	set_container: (self: Builder, container: Instance) -> Builder,
	set_stacking: (self: Builder, stacking: boolean) -> Builder,
	set_height: (self: Builder, studs: number) -> Builder,
	set_rule: (self: Builder, rule: areas.Rule) -> Builder,
	set_colors: (self: Builder, valid: Color3, invalid: Color3) -> Builder,
	build: (self: Builder) -> PlacementArea,
}

type Fields = {
	_surface: BasePart,
	_grid: number,
	_step: number,
	_container: Instance?,
	_stacking: boolean,
	_height: number,
	_rule: areas.Rule?,
	_valid: Color3,
	_invalid: Color3,
}

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const function check_positive(value: any, said: string)
	if type(value) ~= "number" or not (value >= 0) then
		error(`[Placement] {said} needs a number from 0, got {tostring(value)}`, 3)
	end
end

--[=[
	@within PlacementArea
	@interface Builder

	the settings of an area, from [Placement.new], made into a [PlacementArea]
	with [Builder:build]
]=]

--[=[
	@within PlacementArea
	@category Builder
	@method set_grid
	@param studs number -- the side of a cell, 0 for no grid
	@return Builder
	@error "set_grid needs a number from 0"

	makes objects take whole cells, counted from the edge of the surface. without
	it, they go anywhere
]=]
function BuilderClass.set_grid(self: Fields, studs: number): any
	check_positive(studs, "set_grid")
	self._grid = studs

	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_rotation_step
	@param degrees number -- 90 by default, 0 for any rotation
	@return Builder
	@error "set_rotation_step needs a number from 0"

	sets how much one turn is
]=]
function BuilderClass.set_rotation_step(self: Fields, degrees: number): any
	check_positive(degrees, "set_rotation_step")
	self._step = degrees

	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_container
	@param container Instance -- a Folder or a Model, the same on both sides
	@return Builder
	@error "set_container needs an Instance"

	sets what holds the placed objects. every area needs its own
]=]
function BuilderClass.set_container(self: Fields, container: Instance): any
	if typeof(container) ~= "Instance" then
		error(`[Placement] set_container needs an Instance, got {typeof(container)}`, 2)
	end

	self._container = container
	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_stacking
	@param stacking boolean
	@return Builder

	lets objects stand on others, with their center over the one below. false by
	default
]=]
function BuilderClass.set_stacking(self: Fields, stacking: boolean): any
	self._stacking = stacking == true
	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_height
	@param studs number
	@return Builder
	@error "set_height needs a number from 0"

	sets how high over the surface objects can go, no limit by default
]=]
function BuilderClass.set_height(self: Fields, studs: number): any
	check_positive(studs, "set_height")
	self._height = studs

	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_rule
	@param rule (model: Model | BasePart, spot: Spot) -> (boolean, string?)
	@return Builder
	@error "set_rule needs a function"

	adds a check of the game, after the others. it returns true, or false and a
	reason of its own. it runs often on the client, so it cannot yield

	```lua
	:set_rule(function(model, spot)
		if model:GetAttribute("Kind") == "Window" and spot.y < 4 then
			return false, "too_low"
		end
		return true
	end)
	```
]=]
function BuilderClass.set_rule(self: Fields, rule: areas.Rule): any
	if type(rule) ~= "function" then
		error(`[Placement] set_rule needs a function, got {typeof(rule)}`, 2)
	end

	self._rule = rule
	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method set_colors
	@param valid Color3 -- where the object can go, green by default
	@param invalid Color3 -- where it cannot, red by default
	@return Builder

	sets the colors of the ghost
]=]
function BuilderClass.set_colors(self: Fields, valid: Color3, invalid: Color3): any
	self._valid = valid
	self._invalid = invalid

	return self
end

--[=[
	@within PlacementArea
	@category Builder
	@method build
	@return PlacementArea
	@error "an area needs set_container"

	makes the area
]=]
function BuilderClass.build(self: Fields): PlacementArea
	const container = self._container
	if not container then
		error("[Placement] an area needs set_container, for what is placed on it", 2)
	end

	return areas.new({
		surface = self._surface,
		container = container,
		grid = self._grid,
		step = self._step,
		stacking = self._stacking,
		height = self._height,
		rule = self._rule,
		valid = self._valid,
		invalid = self._invalid,
	})
end

--[=[
	@within Placement
	@function new
	@param surface BasePart -- objects go on its top, whichever way it is turned
	@return Builder
	@error "new needs a BasePart"

	starts an area, to set up then to make with `build`
]=]
const function new(surface: BasePart): Builder
	if typeof(surface) ~= "Instance" or not surface:IsA("BasePart") then
		error(`[Placement] new needs a BasePart, got {typeof(surface)}`, 2)
	end

	return setmetatable({
		_surface = surface,
		_grid = 0,
		_step = 90,
		_stacking = false,
		_height = math.huge,
		_valid = Color3.fromRGB(90, 220, 120),
		_invalid = Color3.fromRGB(240, 80, 80),
	}, BuilderClass) :: any
end

--[=[
	@within Placement
	@function get_actions
	@client
	@return { rotate: KeyAction, confirm: KeyAction, cancel: KeyAction }
	@error "get_actions runs on a client only"

	returns the actions of the previews, from the Input library, to change their
	keys or to show them

	```lua
	Placement.get_actions().rotate:set_bindings({ "T", Enum.KeyCode.ButtonL1 })
	```
]=]
const function get_actions(): previews.Actions
	return previews.get_actions()
end

return table.freeze({
	new = new,
	get_actions = get_actions,
})

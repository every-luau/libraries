--[=[
	@class PlayerFunnel
	@server

	steps that players go through, to see where they stop

	the onboarding funnel is the first run of a player, once per player:
	[Analystic.onboarding]. other funnels repeat, like a shop or a match:
	[Analystic.funnel], where each pass is a [FunnelRun] with its own id. steps are
	named once when the funnel is made, and a step is given by its name or its
	number

	```lua
	local Onboarding = Analystic.onboarding({ "Joined", "Took a quest", "Finished it" })
	Onboarding:step(player, "Joined")

	local Shop = Analystic.funnel("Shop", { "Opened", "Viewed item", "Bought" })
	local run = Shop:start(player)
	run:step("Viewed item")
	```

	:::info
	the dashboard counts a step once per player (onboarding) or once per run,
	so a step logged again is not sent. a step logged before the ones under it
	counts them as done
	:::
]=]

const HttpService = game:GetService("HttpService")

const core = require("./core")

export type Person = core.Person
export type Fields = core.Fields
export type Step = string | number

export type PlayerFunnel = setmetatable<{
	_name: string?,
	_steps: { string },
	_fields: { string },
	_used: boolean,
	_done: { [Player]: { [number]: true } },
	get_name: (self: PlayerFunnel) -> string?,
	get_steps: (self: PlayerFunnel) -> { string },
	set_fields: (self: PlayerFunnel, names: { string }) -> PlayerFunnel,
	step: (self: PlayerFunnel, player: Person, step: Step, fields: Fields?) -> (),
	start: (self: PlayerFunnel, player: Person, id: string?, fields: Fields?) -> FunnelRun,
}, { __index: PlayerFunnel, __tostring: (self: PlayerFunnel) -> string }>

export type FunnelRun = setmetatable<{
	_funnel: PlayerFunnel,
	_player: Player,
	_id: string,
	_done: { [number]: true },
	get_id: (self: FunnelRun) -> string,
	get_player: (self: FunnelRun) -> Player,
	step: (self: FunnelRun, step: Step, fields: Fields?) -> (),
}, { __index: FunnelRun }>

const PlayerFunnel = {}
PlayerFunnel.__index = PlayerFunnel

const FunnelRun = {}
FunnelRun.__index = FunnelRun

local onboarding_made = false
const funnels: { PlayerFunnel } = {}

const function step_number(self: PlayerFunnel, step: Step, said: string): number
	if type(step) == "number" then
		if step < 1 or step > #self._steps or step % 1 ~= 0 then
			error(`{said}: the steps go from 1 to {#self._steps}, got {step}`, 3)
		end

		return step
	elseif type(step) == "string" then
		const index = table.find(self._steps, step)
		if not index then
			error(`{said}: "{step}" is not a step, the steps are "{table.concat(self._steps, `", "`)}"`, 3)
		end

		return index
	end

	error(`{said} needs a step name or number, got {typeof(step)}`, 3)
end

const function check_steps(steps: { string }, said: string)
	if type(steps) ~= "table" or #steps == 0 then
		error(`{said} needs a list of step names, got {typeof(steps)}`, 3)
	end

	if #steps > core.MAX_STEPS then
		error(`{said}: Roblox keeps {core.MAX_STEPS} steps per funnel at most, got {#steps}`, 3)
	end

	for index, step in steps do
		if type(step) ~= "string" or step == "" then
			error(`{said}: step {index} needs a name, got {typeof(step)}`, 3)
		end

		if table.find(steps, step) ~= index then
			error(`{said}: the step "{step}" is there twice`, 3)
		end
	end
end

const function make(name: string?, steps: { string }): PlayerFunnel
	const self = setmetatable({
		_name = name,
		_steps = table.clone(steps),
		_fields = {},
		_used = false,
		_done = {},
	}, PlayerFunnel) :: any

	table.insert(funnels, self)
	return self
end

const funnel = {}

function funnel.onboarding(steps: { string }): PlayerFunnel
	if onboarding_made then
		error("Analystic.onboarding: a game has one onboarding funnel, it is made already", 3)
	end

	check_steps(steps, "Analystic.onboarding")
	core.claim("funnel", "\0onboarding", "Analystic.onboarding", 3)
	onboarding_made = true

	return make(nil, steps)
end

function funnel.new(name: string, steps: { string }): PlayerFunnel
	core.claim("funnel", name, "Analystic.funnel", 3)
	check_steps(steps, "Analystic.funnel")

	return make(name, steps)
end

function funnel.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == PlayerFunnel
end

function funnel.forget(player: Player)
	for _, each in funnels do
		each._done[player] = nil
	end
end

--[=[
	@within PlayerFunnel
	@method get_name
	@return string?

	returns the name of the funnel, nil for the onboarding funnel
]=]
function PlayerFunnel.get_name(self: PlayerFunnel): string?
	return self._name
end

--[=[
	@within PlayerFunnel
	@method get_steps
	@return { string }

	returns the names of the steps, in order
]=]
function PlayerFunnel.get_steps(self: PlayerFunnel): { string }
	return table.clone(self._steps)
end

--[=[
	@within PlayerFunnel
	@method set_fields
	@param names { string }
	@return PlayerFunnel
	@error "set_fields comes before the first step" -- the funnel logged already

	declares the custom fields of the funnel, 3 at most. the dashboard splits a
	funnel by the fields of its first step, so give them there
]=]
function PlayerFunnel.set_fields(self: PlayerFunnel, names: { string }): PlayerFunnel
	if self._used then
		error("set_fields comes before the first step of a funnel, so every run has the same fields", 2)
	end

	core.check_field_names(names, "PlayerFunnel:set_fields", 2)
	self._fields = table.clone(names)

	return self
end

--[=[
	@within PlayerFunnel
	@method step
	@server
	@param player Person
	@param step string | number
	@param fields { [string]: any }?
	@error "is for the onboarding funnel" -- the funnel repeats, use PlayerFunnel:start
	@error "is not a step" -- `step` is not a step of the funnel
	@error "logs from the server only" -- called on a client

	logs a step of the onboarding funnel for `player`. a step logged already in
	this server is not sent again

	```lua
	Players.PlayerAdded:Connect(function(player)
		Onboarding:step(player, "Joined")
	end)
	```
]=]
function PlayerFunnel.step(self: PlayerFunnel, player: Person, step: Step, fields: Fields?)
	if self._name ~= nil then
		error(`PlayerFunnel:step is for the onboarding funnel, "{self._name}" repeats: use PlayerFunnel:start and FunnelRun:step`, 2)
	end

	const found = core.player(player, "PlayerFunnel:step", 2)
	const number = step_number(self, step, "PlayerFunnel:step")
	const mapped = core.fields(self._fields, fields, "PlayerFunnel:step", 2)

	local done = self._done[found]
	if not done then
		done = {}
		self._done[found] = done
	end

	if done[number] then
		return
	end

	done[number] = true
	self._used = true

	core.send("LogOnboardingFunnelStepEvent", found, number, self._steps[number], mapped)
end

--[=[
	@within PlayerFunnel
	@method start
	@server
	@param player Person
	@param id string? -- the id of the run, a new GUID when left out
	@param fields { [string]: any }? -- the custom fields of the first step
	@return FunnelRun
	@error "is for funnels that repeat" -- the onboarding funnel, use PlayerFunnel:step
	@error "logs from the server only" -- called on a client

	starts a run of the funnel for `player` and logs its first step. give an
	`id` for a run that lasts across sessions, like the upgrade of one item:
	`` `{player.UserId}:{item_id}` ``

	```lua
	local run = Shop:start(player, nil, { Shop = "Armory" })
	```
]=]
function PlayerFunnel.start(self: PlayerFunnel, player: Person, id: string?, fields: Fields?): FunnelRun
	if self._name == nil then
		error("PlayerFunnel:start is for funnels that repeat, the onboarding funnel uses PlayerFunnel:step", 2)
	end

	const found = core.player(player, "PlayerFunnel:start", 2)

	if id ~= nil and (type(id) ~= "string" or id == "") then
		error(`PlayerFunnel:start takes the id of the run as a string, got {typeof(id)}`, 2)
	end

	const mapped = core.fields(self._fields, fields, "PlayerFunnel:start", 2)
	self._used = true

	const run: FunnelRun = setmetatable({
		_funnel = self,
		_player = found,
		_id = id or HttpService:GenerateGUID(false),
		_done = { [1] = true },
	}, FunnelRun) :: any

	core.send("LogFunnelStepEvent", found, self._name, run._id, 1, self._steps[1], mapped)
	return run
end

function PlayerFunnel.__tostring(self: PlayerFunnel): string
	return `PlayerFunnel({self._name or "onboarding"})`
end

--[=[
	@class FunnelRun
	@server

	one pass of a player through a funnel that repeats, from [PlayerFunnel:start]
]=]

--[=[
	@within FunnelRun
	@method get_id
	@return string

	returns the id of the run, the funnel session id of the dashboard
]=]
function FunnelRun.get_id(self: FunnelRun): string
	return self._id
end

--[=[
	@within FunnelRun
	@method get_player
	@return Player

	returns the player of the run
]=]
function FunnelRun.get_player(self: FunnelRun): Player
	return self._player
end

--[=[
	@within FunnelRun
	@method step
	@server
	@param step string | number
	@param fields { [string]: any }?
	@error "is not a step" -- `step` is not a step of the funnel

	logs a step of the run. a step logged already in this run is not sent again

	```lua
	run:step("Viewed item")
	run:step(3)
	```
]=]
function FunnelRun.step(self: FunnelRun, step: Step, fields: Fields?)
	const owner = self._funnel
	const number = step_number(owner, step, "FunnelRun:step")
	const mapped = core.fields(owner._fields, fields, "FunnelRun:step", 2)

	if self._done[number] then
		return
	end

	self._done[number] = true

	core.send("LogFunnelStepEvent", self._player, owner._name, self._id, number, owner._steps[number], mapped)
end

return funnel

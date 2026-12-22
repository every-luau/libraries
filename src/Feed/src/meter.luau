--!strict

const Players = game:GetService("Players")

const Signal = require(script.Parent.Parent.Signal)

const fun = require("./fun")
const risk = require("./risk")
const sync = require("./sync")

type Signal<T...> = Signal.Signal<T...>

export type Mood = fun.Mood
export type FunSignals = fun.Signals

export type FunMeter = {
	mood_changed: Signal<Player, Mood, Mood>,
	log: (self: FunMeter, player: Player, event: string) -> (),
	log_match: (self: FunMeter, player: Player, won: boolean) -> (),
	touch: (self: FunMeter, player: Player) -> (),
	forget: (self: FunMeter, player: Player) -> (),
	get_fun: (self: FunMeter, player: Player) -> number,
	get_mood: (self: FunMeter, player: Player) -> Mood,
	get_risk: (self: FunMeter, player: Player) -> number,
	get_signals: (self: FunMeter, player: Player) -> FunSignals,
}

type Watched = {
	state: fun.State,
	moments: { risk.Moment },
	next_moment: number,
	position: Vector3?,
	total: number,
}

export type Config = {
	events: { [string]: number },
	fun: fun.Config,
	store: any,
	key: string,
}

export type Self = {
	mood_changed: Signal<Player, Mood, Mood>,
	_config: Config,
	_watched: { [Player]: Watched },
	_model: risk.Model,
	_base: risk.Model,
	_closing: boolean,
}

const TICK = 2

const MOMENT = 15
const HORIZON = 300

const MOVED = 1

const FunMeter = {}
FunMeter.__index = FunMeter

--[=[
	@class FunMeter

	follows how much fun each player of the server has, from [Feed.meter]

	it reads four things: whether they still do something, how much they do
	against their own usual, whether what happens to them is good or bad, and how
	often they win. it forgets, so the last minutes are what counts

	```lua
	local meter = Feed.meter()
		:set_event("kill", 0.4)
		:set_event("death", -0.3)
		:set_event("chest", 0.6)
		:build()

	meter:log(player, "kill")
	meter:log_match(player, true)

	meter.mood_changed:connect(function(player, mood)
		if mood == "frustrated" then
			give_easier_opponents(player)
		elseif mood == "bored" then
			start_surprise_event(player)
		end
	end)
	```

	:::info
	it is a guess, as good as the events it gets: log what players do often, with
	a few good and a few bad things. compare it with how long players stay before
	you trust it with a decision
	:::
]=]

--[=[
	@within FunMeter
	@prop mood_changed Signal<Player, Mood, Mood>
	@readonly

	fires with a player, their new [Mood] and the one before. a mood must last 10
	seconds first, so it does not flicker
]=]

const function check_player(value: any, said: string)
	if typeof(value) ~= "Instance" or not (value :: any):IsA("Player") then
		error(`[Feed] {said} needs a Player, got {typeof(value)}`, 3)
	end
end

const function add(self: Self, player: Player): Watched
	const now = os.clock()
	const watched: Watched = {
		state = fun.new(now),
		moments = {},
		next_moment = now + MOMENT,
		total = 0,
	}

	if player.Parent == Players then
		self._watched[player] = watched
	end

	return watched
end

const function get(self: Self, player: Player): Watched
	return self._watched[player] or add(self, player)
end

const function has_moved(watched: Watched, player: Player): boolean
	const character = player.Character
	if not character then
		return false
	end

	const position = character:GetPivot().Position
	const old = watched.position
	watched.position = position

	return old ~= nil and vector.magnitude((position - old) :: any) > MOVED
end

const function settle(self: Self, watched: Watched, now: number, left: boolean)
	const moments = watched.moments
	while #moments > 0 and (left or now - moments[1].at > HORIZON) do
		const moment = table.remove(moments, 1) :: risk.Moment
		risk.learn(self._model, moment.features, left and now - moment.at <= HORIZON)
	end
end

const function look(self: Self)
	const now = os.clock()
	const config = self._config.fun

	for player, watched in table.clone(self._watched) do
		const state = watched.state

		if has_moved(watched, player) then
			fun.touch(state, now)
		end

		const old, updated = state.mood, state.updated
		const changed = fun.update(state, config, now)
		watched.total += state.fun * (now - updated)

		if now >= watched.next_moment then
			watched.next_moment = now + MOMENT
			table.insert(watched.moments, { at = now, features = risk.features(state, config, now) })
			settle(self, watched, now, false)
		end

		if changed then
			self.mood_changed:fire(player, state.mood, old)
		end
	end
end

--[=[
	@within FunMeter
	@method log
	@param player Player
	@param event string -- one of [Builder:set_event]
	@error "log needs a Player"
	@error "is not an event of this meter"

	says that something happened to `player`. log small things too, with a
	feeling of 0: how much a player does is half of the guess
]=]
function FunMeter.log(self: Self, player: Player, event: string)
	check_player(player, "log")
	const feeling = self._config.events[event]

	if not feeling then
		error(`[Feed] {tostring(event)} is not an event of this meter, add it with set_event`, 2)
	end

	fun.log(get(self, player).state, feeling, os.clock())
end

--[=[
	@within FunMeter
	@method log_match
	@param player Player
	@param won boolean
	@error "log_match needs a Player"

	says that a match, a round or a duel ended, and whether `player` won it. it
	gives how hard the game is for them
]=]
function FunMeter.log_match(self: Self, player: Player, won: boolean)
	check_player(player, "log_match")
	fun.log_match(get(self, player).state, won == true, os.clock())
end

--[=[
	@within FunMeter
	@method touch
	@param player Player
	@error "touch needs a Player"

	says that `player` is here, without saying what they do, for a game where
	characters do not move much. a character that moves does it on its own
]=]
function FunMeter.touch(self: Self, player: Player)
	check_player(player, "touch")
	fun.touch(get(self, player).state, os.clock())
end

--[=[
	@within FunMeter
	@method forget
	@param player Player
	@error "forget needs a Player"

	stops following `player` until something else happens to them. call it before
	the game teleports or kicks them: they leave the server, not because they had
	enough, and [FunMeter:get_risk] would learn the wrong thing
]=]
function FunMeter.forget(self: Self, player: Player)
	check_player(player, "forget")
	self._watched[player] = nil
end

--[=[
	@within FunMeter
	@method get_fun
	@param player Player
	@return number
	@error "get_fun needs a Player"

	returns how much fun `player` seems to have, from 0 to 1. around 0.55 is
	someone who plays as usual, with nothing special
]=]
function FunMeter.get_fun(self: Self, player: Player): number
	check_player(player, "get_fun")
	return get(self, player).state.fun
end

--[=[
	@within FunMeter
	@method get_mood
	@param player Player
	@return Mood
	@error "get_mood needs a Player"

	returns the [Mood] of `player`
]=]
function FunMeter.get_mood(self: Self, player: Player): Mood
	check_player(player, "get_mood")
	return get(self, player).state.mood
end

--[=[
	@within FunMeter
	@method get_risk
	@param player Player
	@return number
	@error "get_risk needs a Player"

	returns the chance that `player` leaves in the next 5 minutes, from 0 to 1.
	it starts from a guess, then learns from every player who leaves or stays.
	with [Builder:set_store], all the servers learn together

	```lua
	if meter:get_risk(player) > 0.5 and meter:get_mood(player) ~= "away" then
		offer_quest(player)
	end
	```
]=]
function FunMeter.get_risk(self: Self, player: Player): number
	check_player(player, "get_risk")
	const config, now = self._config.fun, os.clock()

	return risk.predict(self._model, risk.features(get(self, player).state, config, now))
end

--[=[
	@within FunMeter
	@method get_signals
	@param player Player
	@return FunSignals
	@error "get_signals needs a Player"

	returns what the guess is made of, to understand it or to show it in a debug
	panel
]=]
function FunMeter.get_signals(self: Self, player: Player): FunSignals
	check_player(player, "get_signals")
	return table.freeze(fun.read(get(self, player).state, self._config.fun, os.clock())) :: any
end

function FunMeter.__tostring(_self: Self): string
	return "FunMeter"
end

const meter = {}

function meter.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == FunMeter
end

function meter.total(self: Self, player: Player): number
	const watched = get(self, player)
	return watched.total + watched.state.fun * (os.clock() - watched.state.updated)
end

const function new_key(key: string): string
	return `{key}/risk{risk.FEATURES}`
end

function meter.new(config: Config): FunMeter
	const self: Self = setmetatable({
		mood_changed = Signal.new(),
		_config = config,
		_watched = {},
		_model = risk.new(),
		_base = risk.new(),
		_closing = false,
	}, FunMeter) :: any

	Players.PlayerAdded:Connect(function(player: Player)
		get(self, player)
	end)

	for _, player in Players:GetPlayers() do
		get(self, player)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		const watched = self._watched[player]
		self._watched[player] = nil

		if watched and not self._closing then
			const now = os.clock()
			table.insert(watched.moments, { at = now, features = risk.features(watched.state, config.fun, now) })
			settle(self, watched, now, true)
		end
	end)

	game:BindToClose(function()
		self._closing = true
	end)

	task.spawn(function()
		while true do
			task.wait(TICK)
			look(self)
		end
	end)

	if config.store then
		sync.start({
			name = "the model of a meter",
			store = config.store,
			key = new_key(config.key),
			take = function(): any
				const model, base = self._model, self._base
				if model.seen == base.seen then
					return nil
				end

				const change = { weights = {} :: { number }, seen = model.seen - base.seen }
				for index, weight in model.weights do
					change.weights[index] = weight - base.weights[index]
				end

				self._base = { weights = table.clone(model.weights), seen = model.seen }
				return change
			end,
			put_back = function(change: any)
				for index, weight in change.weights do
					self._base.weights[index] -= weight
				end

				self._base.seen -= change.seen
			end,
			merge = function(saved: any, change: any): any
				const model = risk.read(saved) or risk.new()
				for index, weight in change.weights do
					model.weights[index] += weight
				end

				model.seen += change.seen
				return model
			end,
			accept = function(saved: any)
				const model = risk.read(saved)
				if model then
					const now, base = self._model, self._base
					const next_model = { weights = table.clone(model.weights), seen = model.seen + now.seen - base.seen }

					for index, weight in now.weights do
						next_model.weights[index] += weight - base.weights[index]
					end

					self._model = next_model
					self._base = model
				end
			end,
		})
	end

	return self :: any
end

return meter

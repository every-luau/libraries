--!strict
--[=[
	@class Feed

	Feed tells how much fun each player has and who is about to leave, and ranks modes, maps or quests by what each player enjoys

	it has two parts that work alone or together. [Feed.meter] follows the fun of
	each player from what happens to them. [Feed.new] makes a list for each
	player, and learns from what they try

	```lua
	local Feed = require(path.to.Feed)

	local meter = Feed.meter()
		:set_event("kill", 0.4)
		:set_event("death", -0.3)
		:build()

	meter.mood_changed:connect(function(player, mood)
		if mood == "bored" then
			start_surprise_event(player)
		end
	end)

	local modes = Feed.new("Modes"):set_meter(meter):build()
	modes:set_item("Duel", { "pvp", "short" })
	modes:set_item("Tower", { "obby", "hard" })

	show_modes(player, modes:rank(player, 3))
	modes:start(player, "Duel") -- learns from it once they stop
	```

	:::info
	it runs on the server only, and never looks at what players spend: it is made
	to find what they like, not what they pay for
	:::
]=]

const RunService = game:GetService("RunService")

const Person = require(script.Parent.Person)
const Signal = require(script.Parent.Signal)

const feeds = require("@self/feed")
const meters = require("@self/meter")

export type Person = Person.Person
export type Signal<T...> = Signal.Signal<T...>

export type FunMeter = meters.FunMeter
export type ItemFeed = feeds.ItemFeed

--[=[
	@within Feed
	@type Mood "new" | "away" | "bored" | "frustrated" | "flow" | "calm"

	how a player seems to feel. `"new"`: too early to say. `"away"`: they do
	nothing. `"bored"`: they do less than usual, win too easily, or have little
	fun. `"frustrated"`: they lose again and again, or bad things keep happening.
	`"flow"`: they have a lot of fun, so leave them alone. `"calm"`: the rest
]=]
export type Mood = meters.Mood

--[=[
	@within Feed
	@interface FunSignals
	.activity number -- 1 while they do something, down to 0 once they are away
	.pace number -- how much they do now, 0.65 for their own usual
	.feeling number -- 0.5 when good and bad things even out
	.challenge number? -- 1 when they win as often as they should. nil before a match

	what the fun of a player is made of, each from 0 to 1
]=]
export type FunSignals = meters.FunSignals

--[=[
	@within Feed
	@interface Reasons
	.score number -- what the list is sorted by
	.quality number -- what everyone made of it, from 0 to 1
	.taste number -- what its tags add for this player
	.kin number -- what the players who enjoy the same items add
	.own number? -- what this player made of it, nil when they never tried it
	.curiosity number -- added because little is known of it
	.fatigue number -- taken off because they just played it, or saw it a lot

	why an item is where it is in a list
]=]
export type Reasons = feeds.Reasons

export type MeterBuilder = {
	set_event: (self: MeterBuilder, name: string, feeling: number) -> MeterBuilder,
	set_win_rate: (self: MeterBuilder, rate: number) -> MeterBuilder,
	set_away: (self: MeterBuilder, seconds: number) -> MeterBuilder,
	set_store: (self: MeterBuilder, store: any, key: string?) -> MeterBuilder,
	build: (self: MeterBuilder) -> FunMeter,
}

export type FeedBuilder = {
	set_meter: (self: FeedBuilder, meter: FunMeter) -> FeedBuilder,
	set_exploration: (self: FeedBuilder, amount: number) -> FeedBuilder,
	set_variety: (self: FeedBuilder, amount: number) -> FeedBuilder,
	set_memory: (self: FeedBuilder, days: number) -> FeedBuilder,
	set_store: (self: FeedBuilder, store: any) -> FeedBuilder,
	build: (self: FeedBuilder) -> ItemFeed,
}

type MeterFields = {
	_events: { [string]: number },
	_win_rate: number,
	_away: number,
	_store: any,
	_key: string,
}

type FeedFields = {
	_name: string,
	_meter: any,
	_exploration: number,
	_variety: number,
	_memory: number,
	_store: any,
}

const DAY = 86400

const function server_only(said: string)
	if not RunService:IsServer() then
		error(`[Feed] {said} runs on the server only`, 3)
	end
end

const function check_between(value: any, low: number, high: number, said: string)
	if type(value) ~= "number" or not (value >= low and value <= high) then
		error(`[Feed] {said} needs a number from {low} to {high}, got {tostring(value)}`, 3)
	end
end

const function check_store(store: any)
	const ok, update = pcall(function(): any
		return store.UpdateAsync
	end)

	if not ok or update == nil then
		error(`[Feed] set_store needs a DataStore, got {typeof(store)}`, 3)
	end
end

const MeterClass = {}
MeterClass.__index = MeterClass

--[=[
	@within FunMeter
	@interface Builder

	the settings of a meter, from [Feed.meter], made into a [FunMeter] with
	[Builder:build]
]=]

--[=[
	@within FunMeter
	@category Builder
	@method set_event
	@param name string
	@param feeling number -- from -1, very bad, to 1, very good. 0 for something that only shows they play
	@return Builder
	@error "set_event needs a name"
	@error "set_event needs a number from -1 to 1"

	adds something that happens to players, to log with [FunMeter:log]. keep 1
	and -1 for what they will tell their friends about
]=]
function MeterClass.set_event(self: MeterFields, name: string, feeling: number): any
	if type(name) ~= "string" or name == "" then
		error(`[Feed] set_event needs a name, got {tostring(name)}`, 2)
	end

	check_between(feeling, -1, 1, "set_event")
	self._events[name] = feeling

	return self
end

--[=[
	@within FunMeter
	@category Builder
	@method set_win_rate
	@param rate number -- 0.6 by default
	@return Builder
	@error "set_win_rate needs a number from 0.05 to 0.95"

	sets how often a player should win, from 0 to 1. for a match with 10 players
	and one winner, it is closer to 0.15
]=]
function MeterClass.set_win_rate(self: MeterFields, rate: number): any
	check_between(rate, 0.05, 0.95, "set_win_rate")
	self._win_rate = rate

	return self
end

--[=[
	@within FunMeter
	@category Builder
	@method set_away
	@param seconds number -- 120 by default
	@return Builder
	@error "set_away needs a number from 20 to 1200"

	sets how long a player does nothing before they are `"away"`
]=]
function MeterClass.set_away(self: MeterFields, seconds: number): any
	check_between(seconds, 20, 1200, "set_away")
	self._away = seconds

	return self
end

--[=[
	@within FunMeter
	@category Builder
	@method set_store
	@param store DataStore
	@param key string? -- `"Meter"` by default
	@return Builder
	@error "set_store needs a DataStore"

	makes every server learn together who is about to leave, through one key
	written every 5 minutes. without it, each server starts again from the first
	guess
]=]
function MeterClass.set_store(self: MeterFields, store: any, key: string?): any
	check_store(store)
	self._store = store
	self._key = key or self._key

	return self
end

--[=[
	@within FunMeter
	@category Builder
	@method build
	@return FunMeter

	starts the meter, for the players here and those who come
]=]
function MeterClass.build(self: MeterFields): FunMeter
	return meters.new({
		events = table.clone(self._events),
		fun = { away = self._away, win_rate = self._win_rate },
		store = self._store,
		key = self._key,
	})
end

const FeedClass = {}
FeedClass.__index = FeedClass

--[=[
	@within ItemFeed
	@interface Builder

	the settings of a feed, from [Feed.new], made into an [ItemFeed] with
	[Builder:build]
]=]

--[=[
	@within ItemFeed
	@category Builder
	@method set_meter
	@param meter FunMeter
	@return Builder
	@error "set_meter needs a FunMeter"

	learns from the fun players have, rather than from how long they stay
]=]
function FeedClass.set_meter(self: FeedFields, meter: FunMeter): any
	if not meters.is(meter) then
		error(`[Feed] set_meter needs a FunMeter, got {typeof(meter)}`, 2)
	end

	self._meter = meter
	return self
end

--[=[
	@within ItemFeed
	@category Builder
	@method set_exploration
	@param amount number -- from 0 to 1, 0.25 by default
	@return Builder
	@error "set_exploration needs a number from 0 to 1"

	sets how much it favors items little is known of. at 0 a new mode may never
	show up, at 1 the lists are mostly a survey
]=]
function FeedClass.set_exploration(self: FeedFields, amount: number): any
	check_between(amount, 0, 1, "set_exploration")
	self._exploration = amount

	return self
end

--[=[
	@within ItemFeed
	@category Builder
	@method set_variety
	@param amount number -- from 0 to 1, 0.2 by default
	@return Builder
	@error "set_variety needs a number from 0 to 1"

	sets how much it avoids items with the same tags next to each other
]=]
function FeedClass.set_variety(self: FeedFields, amount: number): any
	check_between(amount, 0, 1, "set_variety")
	self._variety = amount

	return self
end

--[=[
	@within ItemFeed
	@category Builder
	@method set_memory
	@param days number -- 7 by default
	@return Builder
	@error "set_memory needs a number from 0.01 to 365"

	sets how long tastes last: what a player did that long ago counts half as
	much as today
]=]
function FeedClass.set_memory(self: FeedFields, days: number): any
	check_between(days, 0.01, 365, "set_memory")
	self._memory = days * DAY

	return self
end

--[=[
	@within ItemFeed
	@category Builder
	@method set_store
	@param store DataStore
	@return Builder
	@error "set_store needs a DataStore"

	shares what everyone makes of the items between servers, through the key with
	the name of the feed, written every 5 minutes. the tastes of each player go
	with their own data, see [ItemFeed:get_profile]
]=]
function FeedClass.set_store(self: FeedFields, store: any): any
	check_store(store)
	self._store = store

	return self
end

--[=[
	@within ItemFeed
	@category Builder
	@method build
	@return ItemFeed

	makes the feed, then add what it ranks with [ItemFeed:set_item]
]=]
function FeedClass.build(self: FeedFields): ItemFeed
	return feeds.new({
		name = self._name,
		ranker = {
			exploration = self._exploration,
			variety = self._variety,
			memory = self._memory,
		},
		meter = self._meter,
		store = self._store,
	})
end

--[=[
	@within Feed
	@function meter
	@return Builder
	@error "meter runs on the server only"

	starts a [FunMeter], to set up then to start with `build`. a game needs one
]=]
const function meter(): MeterBuilder
	server_only("meter")
	return setmetatable({ _events = {}, _win_rate = 0.6, _away = 120, _key = "Meter" }, MeterClass) :: any
end

--[=[
	@within Feed
	@function new
	@param name string
	@return Builder
	@error "new runs on the server only"
	@error "new needs a name"

	starts an [ItemFeed], to set up then to make with `build`. one feed is for
	things that stand in the same list: modes in one, quests in another
]=]
const function new(name: string): FeedBuilder
	server_only("new")

	if type(name) ~= "string" or name == "" or #name > 50 then
		error(`[Feed] new needs a name of 1 to 50 characters, got {tostring(name)}`, 2)
	end

	return setmetatable({
		_name = name,
		_exploration = 0.25,
		_variety = 0.2,
		_memory = 7 * DAY,
	}, FeedClass) :: any
end

return table.freeze({
	new = new,
	meter = meter,
})

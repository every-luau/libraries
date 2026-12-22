--!strict

const DataStoreService = game:GetService("DataStoreService")
const RunService = game:GetService("RunService")

const board = require("./board")

type Score = board.Score
type Order = board.Order
type Keep = board.Keep
type Leaderboard = board.Leaderboard

export type Builder = setmetatable<{
	_name: string,
	_scope: string?,
	_order: Order,
	_keep: Keep,
	_min_value: number?,
	_max_value: number?,
	_before_save: ((score: Score) -> boolean?)?,
	_max_scores: number,
	_countries: boolean,
	_save_delay: number,
	_refresh: number,
	_mock: boolean?,
	_built: boolean,
}, { __index: any }>

const Builder = {}
Builder.__index = Builder

const MAX_SCORES = 200_000

const built: { [string]: true } = {}

const function check_open(self: Builder, said: string)
	if self._built then
		error(`{said} comes before build, the leaderboard "{self._name}" is built already`, 3)
	end
end

const function check_seconds(value: any, said: string)
	if type(value) ~= "number" or value ~= value or value < 0 or value == math.huge then
		error(`{said} takes a time in seconds, 0 or more, got {tostring(value)}`, 3)
	end
end

const function studio_without_access(): boolean
	if not RunService:IsStudio() then
		return false
	end

	const ok, err = pcall(function()
		return DataStoreService:GetDataStore("Leaderboards"):GetAsync("__probe")
	end)

	if ok then
		return false
	end

	const message = string.lower(tostring(err))
	return string.find(message, "403", 1, true) ~= nil
		or string.find(message, "api", 1, true) ~= nil
		or string.find(message, "publish", 1, true) ~= nil
end

const builder = {}

function builder.new(name: string, scope: string?): Builder
	if not RunService:IsServer() then
		error("Leaderboard.new is for the server, which reads and writes the DataStore", 3)
	end

	if type(name) ~= "string" or #name == 0 or #name > 50 then
		error(`Leaderboard.new takes a name of 1 to 50 characters, got {if type(name) == "string" then `"{name}"` else `a {typeof(name)}`}`, 3)
	end

	if scope ~= nil and (type(scope) ~= "string" or #scope == 0 or #scope > 50) then
		error(`Leaderboard.new takes a scope of 1 to 50 characters, got {tostring(scope)}`, 3)
	end

	return setmetatable({
		_name = name,
		_scope = scope,
		_order = "descending",
		_keep = "best",
		_min_value = nil,
		_max_value = nil,
		_before_save = nil,
		_max_scores = 1000,
		_countries = false,
		_save_delay = 0,
		_refresh = 60,
		_mock = nil,
		_built = false,
	}, Builder) :: any
end

--[=[
	@within Leaderboard
	@interface Builder
	@server

	what [Leaderboard.new] returns. the setters are on the builder only, so
	nothing changes once scores are written. [Builder:build] checks them and
	gives the leaderboard
]=]

--[=[
	@within Leaderboard
	@category Builder
	@method set_order
	@param order "ascending" | "descending" | (a: Score, b: Score) -> boolean
	@return Builder
	@error "set_order takes" -- something other than the two names or a function

	how scores rank. `"descending"`, the default, puts the highest value
	first, like coins. `"ascending"` puts the lowest first, like a time. a
	function takes two scores and returns true when the first one ranks
	before, so a value can be anything that can be saved: a table with a time
	and a number of deaths, a string. two scores that rank the same are
	ordered by who got there first

	```lua
	-- the fewest deaths first, then the fastest time
	:set_order(function(a, b)
		if a.value.deaths ~= b.value.deaths then
			return a.value.deaths < b.value.deaths
		end
		return a.value.time < b.value.time
	end)
	```
]=]
function Builder.set_order(self: Builder, order: Order): Builder
	check_open(self, "set_order")

	if order ~= "ascending" and order ~= "descending" and type(order) ~= "function" then
		error(`set_order takes "ascending", "descending" or a function, got {tostring(order)}`, 2)
	end

	self._order = order :: Order
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_keep
	@param keep "best" | "latest"
	@return Builder

	which score of a player stays. `"best"`, the default, keeps the one that
	ranks first, so a worse run changes nothing. `"latest"` keeps the last one
	submitted, for a value that can go down, like the coins a player holds
]=]
function Builder.set_keep(self: Builder, keep: Keep): Builder
	check_open(self, "set_keep")

	if keep ~= "best" and keep ~= "latest" then
		error(`set_keep takes "best" or "latest", got {tostring(keep)}`, 2)
	end

	self._keep = keep
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_min_value
	@param min number?
	@return Builder

	a number under `min` is not submitted, like a time too fast to be true.
	nil takes the limit off
]=]
function Builder.set_min_value(self: Builder, min: number?): Builder
	check_open(self, "set_min_value")

	if min ~= nil and (type(min) ~= "number" or min ~= min) then
		error(`set_min_value takes a number or nil, got {tostring(min)}`, 2)
	end

	self._min_value = min
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_max_value
	@param max number?
	@return Builder

	a number over `max` is not submitted, like more coins than a player can
	get. nil takes the limit off
]=]
function Builder.set_max_value(self: Builder, max: number?): Builder
	check_open(self, "set_max_value")

	if max ~= nil and (type(max) ~= "number" or max ~= max) then
		error(`set_max_value takes a number or nil, got {tostring(max)}`, 2)
	end

	self._max_value = max
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_before_save
	@param callback ((score: Score) -> boolean?)?
	@return Builder

	calls `callback` with each score submitted, before it waits to be written.
	it can change the value, the country or the data, and returns false to
	drop the score. it can yield. nil takes it off

	```lua
	:set_before_save(function(score)
		if is_banned(score.user_id) then
			return false
		end
		score.data = { level = level_of(score.user_id) }
		return true
	end)
	```
]=]
function Builder.set_before_save(self: Builder, callback: ((score: Score) -> boolean?)?): Builder
	check_open(self, "set_before_save")

	if callback ~= nil and type(callback) ~= "function" then
		error(`set_before_save takes a function or nil, got {typeof(callback)}`, 2)
	end

	self._before_save = callback
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_max_scores
	@param count number
	@return Builder

	how many scores the board keeps, 1000 by default and 200 000 at most. the
	ones past it are cut at each write

	the whole board is one DataStore key of 4 MiB, compressed to about 20 bytes
	a score, a bit more with data. a board that would not fit is cut from the
	bottom. a key takes 4 MB of writes a minute from every server together, so
	a big board needs a longer [Builder:set_save_delay]: 200 000 scores weigh
	about 4 MB, one write a minute
]=]
function Builder.set_max_scores(self: Builder, count: number): Builder
	check_open(self, "set_max_scores")

	if type(count) ~= "number" or count < 1 or count > MAX_SCORES or count % 1 ~= 0 then
		error(`set_max_scores takes a whole number from 1 to {MAX_SCORES}, got {tostring(count)}`, 2)
	end

	self._max_scores = count
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_countries
	@param countries boolean
	@return Builder

	saves the country of each player with their score, as an ISO code like
	`"FR"`. only a player in the server has one: a submit for someone who is
	not here keeps the country they had
]=]
function Builder.set_countries(self: Builder, countries: boolean): Builder
	check_open(self, "set_countries")

	if type(countries) ~= "boolean" then
		error(`set_countries takes a boolean, got {typeof(countries)}`, 2)
	end

	self._countries = countries
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_save_delay
	@param seconds number
	@return Builder

	how long a submit waits before it is written, with every other submit made
	meanwhile in one request. 0 by default: the submits of one frame go
	together. a board that gets many submits, like coins, saves requests with
	a longer delay. [Leaderboard:save] writes them now
]=]
function Builder.set_save_delay(self: Builder, seconds: number): Builder
	check_open(self, "set_save_delay")
	check_seconds(seconds, "set_save_delay")
	self._save_delay = seconds

	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_refresh
	@param seconds number
	@return Builder

	how often a board that was read reads its key again, for the writes of the
	other servers, 60 by default. a server also reads it a few seconds after
	another server writes
]=]
function Builder.set_refresh(self: Builder, seconds: number): Builder
	check_open(self, "set_refresh")
	check_seconds(seconds, "set_refresh")

	if seconds < 5 then
		error(`set_refresh takes 5 seconds or more, the DataStore would run out of requests, got {seconds}`, 2)
	end

	self._refresh = seconds
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method set_mock
	@param mock boolean
	@return Builder

	keeps the board in memory instead of the DataStore, for tests. it is the
	default in Studio without API access
]=]
function Builder.set_mock(self: Builder, mock: boolean): Builder
	check_open(self, "set_mock")

	if type(mock) ~= "boolean" then
		error(`set_mock takes a boolean, got {typeof(mock)}`, 2)
	end

	self._mock = mock
	return self
end

--[=[
	@within Leaderboard
	@category Builder
	@method build
	@return Leaderboard
	@error "is built already" -- a leaderboard with this name and scope was built before
	@error "is over the max value" -- the min value is over the max value

	checks the settings and gives the leaderboard
]=]
function Builder.build(self: Builder): Leaderboard
	check_open(self, "build")
	const id = `{self._scope or "global"}/{self._name}`

	if built[id] then
		error(`the leaderboard "{self._name}" is built already, build it once and share it`, 2)
	end

	if self._min_value and self._max_value and self._min_value > self._max_value then
		error(`the min value {self._min_value} is over the max value {self._max_value}`, 2)
	end

	local mock = self._mock
	if mock == nil then
		mock = studio_without_access()

		if mock then
			warn(`Leaderboard: Studio has no DataStore access, "{self._name}" is kept in memory`)
		end
	end

	self._built = true
	built[id] = true

	return board.new({
		name = self._name,
		scope = self._scope,
		order = self._order,
		keep = self._keep,
		min_value = self._min_value,
		max_value = self._max_value,
		before_save = self._before_save,
		max_scores = self._max_scores,
		countries = self._countries,
		save_delay = self._save_delay,
		refresh = self._refresh,
		mock = mock :: boolean,
	})
end

return builder

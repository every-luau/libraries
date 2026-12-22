--!strict

const Players = game:GetService("Players")

const Person = require(script.Parent.Parent.Person)

const meters = require("./meter")
const ranker = require("./ranker")
const sync = require("./sync")

type Person = Person.Person

export type Reasons = ranker.Reasons
export type Tags = { string } | { [string]: number }

export type ItemFeed = {
	set_item: (self: ItemFeed, id: string, tags: Tags?) -> ItemFeed,
	remove_item: (self: ItemFeed, id: string) -> ItemFeed,
	rank: (self: ItemFeed, player: Person, count: number?) -> { string },
	log: (self: ItemFeed, player: Person, id: string, reward: number) -> (),
	log_shown: (self: ItemFeed, player: Person, ids: { string }) -> (),
	start: (self: ItemFeed, player: Player, id: string) -> (),
	stop: (self: ItemFeed, player: Player) -> number?,
	explain: (self: ItemFeed, player: Person, id: string) -> Reasons,
	get_profile: (self: ItemFeed, player: Person) -> any,
	set_profile: (self: ItemFeed, player: Person, profile: any) -> (),
}

export type Config = {
	name: string,
	ranker: ranker.Config,
	meter: any,
	store: any,
}

type Session = { id: string, at: number, total: number }

type Self = {
	_config: Config,
	_items: { [string]: ranker.Tags },
	_stats: ranker.Stats,
	_new: ranker.Stats,
	_learned: boolean,
	_profiles: { [string]: ranker.Profile },
	_sessions: { [Player]: Session },
}

const KEPT = 60

const SHORT = 30

const ItemFeed = {}
ItemFeed.__index = ItemFeed

--[=[
	@class ItemFeed

	ranks things a player can do, such as modes, maps, quests or shops, by what
	they enjoy, from [Feed.new]

	a new player gets what everyone enjoys. then it learns from each thing they
	try: their tastes by tag, the items enjoyed by the same players, and the item
	itself. it keeps some room for what few tried, lowers what they just played,
	and mixes the list

	```lua
	local modes = Feed.new("Modes"):set_meter(meter):build()
	modes:set_item("Duel", { "pvp", "short" })
	modes:set_item("Tower", { "obby", "hard" })
	modes:set_item("Tycoon", { "calm", "long" })

	show_modes(player, modes:rank(player, 3))
	```
]=]

const function check_item(self: Self, id: any): ranker.Tags
	const tags = self._items[id]
	if not tags then
		error(`[Feed] {tostring(id)} is not an item of {self._config.name}, add it with set_item`, 3)
	end

	return tags
end

const function profile_of(self: Self, player: Person): ranker.Profile
	const key = Person.get_key(player)
	local profile = self._profiles[key]

	if not profile then
		profile = ranker.new_profile(os.time())
		self._profiles[key] = profile

		if not Person.is_in_server(player) then
			task.delay(KEPT, function()
				if not Person.is_in_server(player) then
					self._profiles[key] = nil
				end
			end)
		end
	end

	return profile
end

--[=[
	@within ItemFeed
	@method set_item
	@param id string
	@param tags { string } | { [string]: number }? -- what it is like, with how much when it is a map
	@return ItemFeed
	@error "set_item needs an id"
	@error "set_item needs tags"

	adds an item, or changes its tags. a few tags that several items share are
	what lets it guess: a tag that one item has says nothing

	```lua
	modes:set_item("Siege", { pvp = 1, team = 1, long = 0.5 })
	```
]=]
function ItemFeed.set_item(self: Self, id: string, tags: Tags?): any
	if type(id) ~= "string" or id == "" or string.find(id, "|", 1, true) then
		error(`[Feed] set_item needs an id, a string without |, got {tostring(id)}`, 2)
	elseif tags ~= nil and type(tags) ~= "table" then
		error(`[Feed] set_item needs tags in a table, got {typeof(tags)}`, 2)
	end

	const read: ranker.Tags = {}
	for key, value in (tags or {}) :: { [any]: any } do
		if type(key) == "number" and type(value) == "string" then
			read[value] = 1
		elseif type(key) == "string" and type(value) == "number" and value >= 0 and value < math.huge then
			read[key] = value
		else
			error("[Feed] set_item needs tags as a list of strings, or a map of strings to numbers", 2)
		end
	end

	self._items[id] = read
	return self
end

--[=[
	@within ItemFeed
	@method remove_item
	@param id string
	@return ItemFeed

	takes an item out of the lists. what is known of it stays, in case it comes
	back, like a mode of the weekend
]=]
function ItemFeed.remove_item(self: Self, id: string): any
	self._items[id] = nil
	return self
end

--[=[
	@within ItemFeed
	@method rank
	@param player Person
	@param count number? -- every item by default
	@return { string }
	@error "rank needs a Player, a User or a UserId"

	returns the ids of the items for `player`, best first
]=]
function ItemFeed.rank(self: Self, player: Person, count: number?): { string }
	Person.check(player, "[Feed] rank", 2)
	return ranker.rank(
		profile_of(self, player),
		self._stats,
		self._items,
		count or math.huge,
		self._config.ranker,
		os.time()
	)
end

const function learn(self: Self, player: Person, id: string, tags: ranker.Tags, reward: number)
	self._learned = true
	const known = { self._stats, self._new }
	ranker.log(profile_of(self, player), known, id, tags, reward, self._config.ranker, os.time())
end

--[=[
	@within ItemFeed
	@method log
	@param player Person
	@param id string
	@param reward number -- from 0, hated it, to 1, loved it
	@error "log needs a Player, a User or a UserId"
	@error "is not an item of"
	@error "log needs a reward from 0 to 1"

	says what `player` made of an item, when the game knows it better than
	[ItemFeed:stop]: a vote, a map finished, a quest given up. 0.5 says nothing
	either way
]=]
function ItemFeed.log(self: Self, player: Person, id: string, reward: number)
	Person.check(player, "[Feed] log", 2)
	const tags = check_item(self, id)

	if type(reward) ~= "number" or not (reward >= 0 and reward <= 1) then
		error(`[Feed] log needs a reward from 0 to 1, got {tostring(reward)}`, 2)
	end

	learn(self, player, id, tags, reward)
end

--[=[
	@within ItemFeed
	@method log_shown
	@param player Person
	@param ids { string } -- what they saw and did not take
	@error "log_shown needs a Player, a User or a UserId"
	@error "log_shown needs a list of ids"

	says that `player` saw items and took none of these. they go down for a while,
	so the list changes instead of insisting
]=]
function ItemFeed.log_shown(self: Self, player: Person, ids: { string })
	Person.check(player, "[Feed] log_shown", 2)

	if type(ids) ~= "table" then
		error(`[Feed] log_shown needs a list of ids, got {typeof(ids)}`, 2)
	end

	const profile = profile_of(self, player)
	for _, id in ids do
		if self._items[id] then
			ranker.log_shown(profile, id, os.time())
		end
	end
end

--[=[
	@within ItemFeed
	@method start
	@param player Player
	@param id string
	@error "start needs a Player"
	@error "is not an item of"

	says that `player` starts an item. call [ItemFeed:stop] when they are done. a
	start stops the one before, and leaving the server stops it too
]=]
function ItemFeed.start(self: Self, player: Player, id: string)
	if typeof(player) ~= "Instance" or not player:IsA("Player") then
		error(`[Feed] start needs a Player, got {typeof(player)}`, 2)
	end

	check_item(self, id)
	ItemFeed.stop(self, player)
	const meter = self._config.meter
	self._sessions[player] = {
		id = id,
		at = os.clock(),
		total = if meter then meters.total(meter, player) else 0,
	}
end

--[=[
	@within ItemFeed
	@method stop
	@param player Player
	@return number?

	says that `player` is done with what they started, learns from it, and
	returns what they made of it, from 0 to 1, or nil when they started nothing

	with [Builder:set_meter] it is the fun they had meanwhile. without it, it is
	how long they stayed, against the others on the same item: 0.5 for the usual
	time. less than 30 seconds is never good
]=]
function ItemFeed.stop(self: Self, player: Player): number?
	const session = self._sessions[player]
	if not session then
		return nil
	end

	self._sessions[player] = nil

	const seconds = os.clock() - session.at
	const tags = self._items[session.id]

	if seconds <= 0 or not tags then
		return nil
	end

	local reward = ranker.log_time({ self._stats, self._new }, session.id, seconds, os.time())
	const meter = self._config.meter

	if meter then
		reward = (meters.total(meter, player) - session.total) / seconds
	end

	reward = math.clamp(reward * math.min(seconds / SHORT, 1), 0, 1)
	learn(self, player, session.id, tags, reward)

	return reward
end

--[=[
	@within ItemFeed
	@method explain
	@param player Person
	@param id string
	@return Reasons
	@error "explain needs a Player, a User or a UserId"
	@error "is not an item of"

	returns the score of an item for `player` and where it comes from, to
	understand a list that looks odd
]=]
function ItemFeed.explain(self: Self, player: Person, id: string): Reasons
	Person.check(player, "[Feed] explain", 2)
	const tags = check_item(self, id)
	const profile = profile_of(self, player)

	return table.freeze(ranker.explain(profile, self._stats, id, tags, self._config.ranker, os.time())) :: any
end

const function copy(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const result = {}
	for key, inner in value do
		result[key] = copy(inner)
	end

	return result
end

--[=[
	@within ItemFeed
	@method get_profile
	@param player Person
	@return any
	@error "get_profile needs a Player, a User or a UserId"

	returns what it knows of `player`, a table of strings and numbers to save
	with their data. it is kept for a minute after they left

	```lua
	Players.PlayerRemoving:Connect(function(player)
		save(player, "tastes", modes:get_profile(player))
	end)
	```
]=]
function ItemFeed.get_profile(self: Self, player: Person): any
	Person.check(player, "[Feed] get_profile", 2)
	return copy(profile_of(self, player))
end

--[=[
	@within ItemFeed
	@method set_profile
	@param player Person
	@param profile any -- from [ItemFeed:get_profile], or nil for a new player
	@error "set_profile needs a Player, a User or a UserId"

	gives back what was saved. what does not fit is left out, so an old save is
	never an error
]=]
function ItemFeed.set_profile(self: Self, player: Person, profile: any)
	Person.check(player, "[Feed] set_profile", 2)
	profile_of(self, player)
	self._profiles[Person.get_key(player)] = ranker.read_profile(profile, os.time())
end

function ItemFeed.__tostring(self: Self): string
	return `ItemFeed({self._config.name})`
end

const feed = {}

function feed.new(config: Config): ItemFeed
	const self: Self = setmetatable({
		_config = config,
		_items = {},
		_stats = ranker.new_stats(),
		_new = ranker.new_stats(),
		_learned = false,
		_profiles = {},
		_sessions = {},
	}, ItemFeed) :: any

	Players.PlayerRemoving:Connect(function(player: Player)
		ItemFeed.stop(self, player)
		const key = Person.get_key(player)
		task.delay(KEPT, function()
			if not Players:GetPlayerByUserId(player.UserId) then
				self._profiles[key] = nil
			end
		end)
	end)

	if config.store then
		sync.start({
			name = `the feed {config.name}`,
			store = config.store,
			key = config.name,
			take = function(): any
				if not self._learned then
					return nil
				end

				const new = self._new
				self._new = ranker.new_stats()
				self._learned = false

				return new
			end,
			put_back = function(new: any)
				ranker.add_stats(self._new, new, os.time())
				self._learned = true
			end,
			merge = function(saved: any, new: any): any
				const stats = ranker.new_stats()
				ranker.add_stats(stats, saved, os.time())
				ranker.add_stats(stats, new, os.time())

				return stats
			end,
			accept = function(saved: any)
				const stats = ranker.new_stats()
				ranker.add_stats(stats, saved, os.time())
				ranker.add_stats(stats, self._new, os.time())

				self._stats = stats
			end,
		})
	end

	return self :: any
end

return feed

--[=[
	@class Badge

	Badge gives badges, checks who owns them and reads their info, with retries and a cache

	a badge is made once per id, so every `Badge.new` with the same id gives the
	same object and shares what it already knows. every call that asks Roblox
	returns a `Future` and retries a few times before it fails

	```lua
	local Badge = require(path.to.Badge)

	local WELCOME = Badge.new(2124567890)

	Players.PlayerAdded:Connect(function(player)
		WELCOME:give(player):after(function(given)
			if given then
				print(`{player.Name} got the welcome badge`)
			end
		end)
	end)

	local info = WELCOME:get_info():await()
	print(info.name, info.description, info.rarity, info.difficulty)
	```

	:::info
	what a player owns is kept while they are in the server, so a second check
	asks nothing. it is forgotten when they leave. users that are not in the
	server are asked every time

	a player can be a `Player`, their `User` or a `UserId`, see `Person`
	:::
]=]

const BadgeService = game:GetService("BadgeService")
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Future)
const Person = require(script.Parent.Person)
const Retryer = require(script.Parent.Retryer)

export type Future<T...> = Future.Future<T...>

--[=[
	@within Badge
	@type Person Player | User | number

	a player in the server, the `User` of anyone, or a `UserId`, the same as
	`Person.Person`
]=]
export type Person = Person.Person

const ATTEMPTS = 4
const RETRY_BASE = 1.5
const BATCH_SIZE = 100

const INFO_LIFETIME = 60

--[=[
	@within Badge
	@type Difficulty "Freebie" | "Cake Walk" | "Easy" | "Moderate" | "Challenging" | "Hard" | "Extreme" | "Insane" | "Impossible"

	the name the Roblox website gives a badge for its rarity, from `Freebie`
	(90% or more of the players of the past day earned it) to `Impossible`
	(under 0.1%)
]=]
export type Difficulty = "Freebie" | "Cake Walk" | "Easy" | "Moderate" | "Challenging" | "Hard" | "Extreme" | "Insane" | "Impossible"

--[=[
	@within Badge
	@interface Info
	.id number -- the id of the badge
	.name string
	.description string
	.icon string -- the icon as a content id, ready for `ImageLabel.Image`
	.icon_id number -- the asset id of the icon
	.enabled boolean -- false when the badge is disabled and cannot be given
	.awarded number -- how many times it was given, ever
	.awarded_today number -- how many times it was given in the past day
	.rarity number -- from 0 to 1, the share of the players of the past day that earned it
	.difficulty Difficulty -- the rarity as the Roblox website names it

	what Roblox says about a badge, from [Badge:get_info]
]=]
export type Info = {
	id: number,
	name: string,
	description: string,
	icon: string,
	icon_id: number,
	enabled: boolean,
	awarded: number,
	awarded_today: number,
	rarity: number,
	difficulty: Difficulty,
}

export type Badge = setmetatable<{
	_id: number,
	_owned: { [string]: boolean },
	_dates: { [string]: DateTime },
	_checks: { [string]: Future<boolean> },
	_gives: { [string]: Future<boolean> },
	_info: Future<Info>?,
	_info_at: number,
	get_id: (self: Badge) -> number,
	get_info: (self: Badge) -> Future<Info>,
	is_owned: (self: Badge, player: Person) -> Future<boolean>,
	get_award_date: (self: Badge, player: Person) -> Future<DateTime?>,
	give: (self: Badge, player: Player) -> Future<boolean>,
}, { __index: Badge, __tostring: (self: Badge) -> string }>

const Badge = {}
Badge.__index = Badge

const badges: { [number]: Badge } = {}

const DIFFICULTIES: { { at: number, name: Difficulty } } = {
	{ at = 0.9, name = "Freebie" },
	{ at = 0.8, name = "Cake Walk" },
	{ at = 0.5, name = "Easy" },
	{ at = 0.2, name = "Moderate" },
	{ at = 0.1, name = "Challenging" },
	{ at = 0.05, name = "Hard" },
	{ at = 0.01, name = "Extreme" },
	{ at = 0.001, name = "Insane" },
}

const function difficulty_of(rarity: number): Difficulty
	for _, step in DIFFICULTIES do
		if rarity >= step.at then
			return step.name
		end
	end

	return "Impossible"
end

const function key_of(player: Person, said: string): string
	Person.check(player, said, 3)

	if not RunService:IsServer() and not Person.is_local(player) then
		error(`{said} on a client only works for the local player`, 3)
	end

	return Person.get_key(player)
end

const function label(player: Person): string
	const found = Person.get_player(player)
	return if found then found.Name else Person.get_key(player)
end

const function remember(self: Badge, player: Person, key: string, owned: boolean, date: DateTime?)
	if not Person.is_in_server(player) then
		return
	end

	self._owned[key] = owned

	if date then
		self._dates[key] = date
	elseif not owned then
		self._dates[key] = nil
	end
end

const function ask(method: any, ...: any): (boolean, any)
	return Retryer.exp(0, RETRY_BASE, ATTEMPTS, method, BadgeService, ...)
end

const function read_info(id: number, raw: any): Info
	const rarity: number = raw.Rarity or 0
	const icon_id: number = raw.IconImageId or 0

	const info: Info = {
		id = id,
		name = raw.Name or "",
		description = raw.Description or "",
		icon = `rbxassetid://{icon_id}`,
		icon_id = icon_id,
		enabled = raw.IsEnabled == true,
		awarded = raw.AwardCount or 0,
		awarded_today = raw.PastDayAwardCount or 0,
		rarity = rarity,
		difficulty = difficulty_of(rarity),
	}

	return table.freeze(info) :: any
end

--[=[
	@within Badge
	@function new
	@param id number
	@return Badge
	@error "Badge needs a badge id, a whole number above 0" -- `id` is not a whole number above 0

	returns the badge with this id, made the first time and the same object
	after that. it asks Roblox nothing until it is used

	```lua
	local WELCOME = Badge.new(2124567890)
	print(Badge.new(2124567890) == WELCOME) --> true
	```
]=]
function Badge.new(id: number): Badge
	if type(id) ~= "number" or id < 1 or id % 1 ~= 0 then
		error(`Badge needs a badge id, a whole number above 0, got {id}`, 2)
	end

	const found = badges[id]
	if found then
		return found
	end

	const self = setmetatable(
		{
			_id = id,
			_owned = {},
			_dates = {},
			_checks = {},
			_gives = {},
			_info = nil,
			_info_at = 0,
		},
		Badge
	) :: any

	badges[id] = self

	return self
end

--[=[
	@within Badge
	@function is
	@param value any
	@return boolean

	returns whether `value` is a Badge
]=]
function Badge.is(value: unknown): boolean
	return type(value) == "table" and getmetatable(value :: any) == Badge
end

--[=[
	@within Badge
	@function get_owned
	@param player Person
	@param list { Badge }
	@return Future<{ [Badge]: DateTime }>
	@yields
	@error "Badge.get_owned needs a Player, a User or a UserId" -- `player` is something else
	@error "Badge.get_owned on a client only works for the local player" -- a client asked about someone else

	returns a `Future` of the badges of `list` that `player` owns, each with the
	date they got it. one request checks up to 100 badges, so it is the way to
	fill a list of badges in a menu. badges already known are not asked again

	```lua
	local list = {
		Badge.new(2124567890),
		Badge.new(2124567891),
		Badge.new(2124567892)
	}

	local owned = Badge.get_owned(player, list):await()
	for _, badge in list do
		local date = owned[badge]
		print(badge:get_id(), if date then date:ToIsoDate() else "not owned")
	end
	```

	:::info
	for a user who has not been in the server lately, Roblox only answers for
	the badges of this experience and says the others are not owned
	:::
]=]
function Badge.get_owned(player: Person, list: { Badge }): Future<{ [Badge]: DateTime }>
	const key = key_of(player, "Badge.get_owned")

	for index, badge in list do
		if not Badge.is(badge) then
			error(`Badge.get_owned needs a list of badges, item {index} is a {typeof(badge)}`, 2)
		end
	end

	return Future.new(function(pass, fail)
		const owned: { [Badge]: DateTime } = {}
		const missing: { number } = {}
		const seen: { [Badge]: true } = {}

		for _, badge in list do
			if seen[badge] then
				continue
			end

			seen[badge] = true

			const date = badge._dates[key]
			if date then
				owned[badge] = date
			elseif badge._owned[key] ~= false then
				table.insert(missing, badge._id)
			end
		end

		for start = 1, #missing, BATCH_SIZE do
			const batch = table.move(missing, start, math.min(start + BATCH_SIZE - 1, #missing), 1, {})
			const ok, result = ask(BadgeService.GetUserBadgesAsync, Person.for_engine(player), batch)

			if not ok then
				fail(`failed to check the badges of {label(player)}: {result}`)
				return
			end

			const found: { [number]: DateTime } = {}
			for _, entry in result do
				found[entry.BadgeId] = entry.AwardedDate
			end

			for _, id in batch do
				const badge = badges[id]
				const date = found[id]

				remember(badge, player, key, date ~= nil, date)

				if date then
					owned[badge] = date
				end
			end
		end

		pass(owned)
	end)
end

--[=[
	@within Badge
	@method get_id
	@return number

	returns the id of the badge
]=]
function Badge.get_id(self: Badge): number
	return self._id
end

--[=[
	@within Badge
	@method get_info
	@return Future<Info>
	@yields

	returns a `Future` of the [Info] of the badge: its name, description, icon,
	whether it is enabled, how many times it was given and how rare it is. the
	info is kept for a minute, so calls close together ask once

	```lua
	local info = WELCOME:get_info():await()

	title.Text = info.name
	icon.Image = info.icon
	rarity.Text = string.format("%.1f%% (%s)", info.rarity * 100, info.difficulty)
	```
]=]
function Badge.get_info(self: Badge): Future<Info>
	const cached = self._info
	if cached and os.clock() - self._info_at < INFO_LIFETIME then
		return cached
	end

	local future: Future<Info>
	future = Future.new(function(pass, fail)
		const ok, result = ask(BadgeService.GetBadgeInfoAsync, self._id)
		if ok then
			pass(read_info(self._id, result))
		else
			if self._info == future then
				self._info = nil
			end

			fail(`failed to get the info of badge {self._id}: {result}`)
		end
	end)

	if future:get_status() ~= "rejected" then
		self._info = future
		self._info_at = os.clock()
	end

	return future
end

--[=[
	@within Badge
	@method is_owned
	@param player Person
	@return Future<boolean>
	@yields
	@error "Badge:is_owned needs a Player, a User or a UserId" -- `player` is something else
	@error "Badge:is_owned on a client only works for the local player" -- a client asked about someone else

	returns a `Future` of whether `player` owns the badge. a player in the server
	is asked once, and the answer is kept until they leave

	```lua
	if VIP_DOOR:is_owned(player):await() then
		door.CanCollide = false
	end
	```
]=]
function Badge.is_owned(self: Badge, player: Person): Future<boolean>
	const key = key_of(player, "Badge:is_owned")

	const known = self._owned[key]
	if known ~= nil then
		return Future.resolve(known)
	end

	const running = self._checks[key]
	if running then
		return running
	end

	const future = Future.new(function(pass, fail)
		const ok, result = ask(BadgeService.UserHasBadgeAsync, Person.for_engine(player), self._id)
		self._checks[key] = nil

		if ok then
			remember(self, player, key, result, nil)
			pass(result)
		else
			fail(`failed to check if {label(player)} owns badge {self._id}: {result}`)
		end
	end)

	if future:is_pending() then
		self._checks[key] = future
	end

	return future
end

--[=[
	@within Badge
	@method get_award_date
	@param player Person
	@return Future<DateTime?>
	@yields
	@error "Badge:get_award_date needs a Player, a User or a UserId" -- `player` is something else
	@error "Badge:get_award_date on a client only works for the local player" -- a client asked about someone else

	returns a `Future` of when `player` got the badge, or nil if they do not own it

	```lua
	local date = WELCOME:get_award_date(player):await()
	if date then
		print(`joined on {date:FormatLocalTime("LL", "en-us")}`)
	end
	```
]=]
function Badge.get_award_date(self: Badge, player: Person): Future<DateTime?>
	const key = key_of(player, "Badge:get_award_date")

	const date = self._dates[key]
	if date or self._owned[key] == false then
		return Future.resolve(date) :: any
	end

	return Badge.get_owned(player, { self }):and_then(function(owned)
		return owned[self]
	end) :: any
end

--[=[
	@within Badge
	@method give
	@param player Player
	@return Future<boolean>
	@yields
	@server
	@error "only the server can give a badge" -- called on a client
	@error "Badge:give needs a Player" -- `player` is not a Player

	gives the badge to `player`, and returns a `Future` of whether they got it
	now: false if they already owned it. it checks ownership first, so giving a
	badge again costs no award request. two calls at once for the same player
	give once

	the badge must belong to this experience and be enabled, and the player
	must be in the server, or the future fails with what Roblox said

	```lua
	WELCOME:give(player):after(function(given)
		if given then
			notify(player, "you got the welcome badge")
		end
	end):catch(warn)
	```
]=]
function Badge.give(self: Badge, player: Player): Future<boolean>
	if not RunService:IsServer() then
		error("only the server can give a badge", 2)
	end

	if typeof(player) ~= "Instance" or not (player :: any):IsA("Player") then
		error(`Badge:give needs a Player, got {typeof(player)}`, 2)
	end

	const key = Person.get_key(player)

	const running = self._gives[key]
	if running then
		return running
	end

	const future = Future.new(function(pass, fail)
		const checked, owned = pcall(function()
			return self:is_owned(player):await()
		end)

		if not checked or owned then
			self._gives[key] = nil

			if checked then
				pass(false)
			else
				fail(owned)
			end

			return
		end

		const ok, result = ask(BadgeService.AwardBadgeAsync, Person.for_engine(player), self._id)
		self._gives[key] = nil

		if not ok then
			fail(`failed to give badge {self._id} to {player.Name}: {result}`)
		elseif result then
			remember(self, player, key, true, DateTime.now())
			pass(true)
		else
			pass(false)
		end
	end)

	if future:is_pending() then
		self._gives[key] = future
	end

	return future
end

function Badge.__tostring(self: Badge): string
	return `Badge({self._id})`
end

Players.PlayerRemoving:Connect(function(player: Player)
	const key = Person.get_key(player)
	for _, badge in badges do
		badge._owned[key] = nil
		badge._dates[key] = nil
	end
end)

return table.freeze({
	new = Badge.new,
	is = Badge.is,
	get_owned = Badge.get_owned,
})

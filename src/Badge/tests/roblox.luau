--!nonstrict
-- Minimal stand-in for the Roblox engine Badge and its dependencies use, since
-- lest's native backend has none: Players, RunService, DateTime, task, the User
-- datatype, and a BadgeService that keeps badges and owners in tables and counts
-- its calls.
--
-- like the engine, each read of `player.User` is a new value equal by `==`, and
-- its `Id` is the id of the user in this experience, not the `UserId`. engine
-- functions take a User, a UserId or a User.Id.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local is_server = true

-- Signals

local function signal()
	local listeners = {}
	local self = {}

	function self:Connect(listener)
		listeners[listener] = true
		return {
			Disconnect = function()
				listeners[listener] = nil
			end,
		}
	end

	function self:fire(...)
		for listener in table.clone(listeners) do
			listener(...)
		end
	end

	return self
end

-- User

local DOMAIN_OFFSET = 1_000_000_000_000

local User = {}
User.__index = User

function User.__eq(a, b)
	return a.Id == b.Id
end

function User:ToString()
	return `U1.{self.Id}`
end

local function new_user(id)
	return setmetatable({ Id = id }, User)
end

-- the global UserId behind a User, a UserId or a User.Id
local function user_id_of(user)
	local id = if getmetatable(user) == User then user.Id else user
	return if id >= DOMAIN_OFFSET then id - DOMAIN_OFFSET else id
end

-- Players

local PlayerRemoving = signal()

local Players = {
	PlayerRemoving = PlayerRemoving,
	LocalPlayer = nil,
}

local Player = {}

function Player:__index(key)
	if key == "User" then
		return new_user(DOMAIN_OFFSET + rawget(self, "UserId"))
	end
	return Player[key]
end

function Player:IsA(class_name)
	return class_name == "Player"
end

local players = {}

function Players:GetPlayerByUserId(user)
	return players[user_id_of(user)]
end

-- adds a player to the server
local function join(user_id, name)
	local player = setmetatable({ UserId = user_id, Name = name or `Player{user_id}`, Parent = Players }, Player)
	players[user_id] = player
	return player
end

local function leave(player)
	PlayerRemoving:fire(player)
	players[player.UserId] = nil
	player.Parent = nil
end

-- DateTime

local DateTime = {}
DateTime.__index = DateTime

local now = 1_800_000_000

local function date(seconds)
	return setmetatable({ UnixTimestamp = seconds }, DateTime)
end

-- BadgeService

local infos = {}
local owners = {}
local calls = { UserHasBadgeAsync = 0, AwardBadgeAsync = 0, GetBadgeInfoAsync = 0, GetUserBadgesAsync = 0 }
-- the number of calls left that error, by method name
local failures = {}
-- while set, every call yields until `release` runs
local held = nil

local function call(name)
	calls[name] += 1

	if held then
		table.insert(held, coroutine.running())
		coroutine.yield()
	end

	if (failures[name] or 0) > 0 then
		failures[name] -= 1
		error(`{name} failed`, 0)
	end
end

local function owner_list(badge_id)
	local list = owners[badge_id]
	if not list then
		list = {}
		owners[badge_id] = list
	end
	return list
end

local BadgeService = {}

function BadgeService:GetBadgeInfoAsync(badge_id)
	call("GetBadgeInfoAsync")
	local info = infos[badge_id]
	if not info then
		error(`badge {badge_id} does not exist`, 0)
	end
	return table.clone(info)
end

function BadgeService:UserHasBadgeAsync(user, badge_id)
	call("UserHasBadgeAsync")
	local user_id = user_id_of(user)
	return owner_list(badge_id)[user_id] ~= nil
end

function BadgeService:GetUserBadgesAsync(user, badge_ids)
	call("GetUserBadgesAsync")
	local user_id = user_id_of(user)
	assert(#badge_ids <= 100, "at most 100 badges")
	local result = {}
	for _, badge_id in badge_ids do
		local at = owner_list(badge_id)[user_id]
		if at then
			table.insert(result, { BadgeId = badge_id, AwardedDate = at })
		end
	end
	return result
end

function BadgeService:AwardBadgeAsync(user, badge_id)
	call("AwardBadgeAsync")
	local user_id = user_id_of(user)
	local info = infos[badge_id]
	if not info or not info.IsEnabled then
		error(`badge {badge_id} cannot be awarded`, 0)
	end
	if owner_list(badge_id)[user_id] then
		return false
	end
	owner_list(badge_id)[user_id] = date(now)
	return true
end

-- RunService

local RunService = {
	IsServer = function()
		return is_server
	end,
	IsClient = function()
		return not is_server
	end,
}

local services = {
	BadgeService = BadgeService,
	Players = Players,
	RunService = RunService,
}

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return services[name]
	end,
}
globals.DateTime = {
	now = function()
		return date(now)
	end,
}
globals.task = {
	spawn = function(callback, ...)
		local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
		local ok, message = coroutine.resume(thread, ...)
		if not ok then
			error(message, 0)
		end
		return thread
	end,
	wait = function()
		return 0
	end,
}
local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" then
		local meta = getmetatable(value)
		if meta == Player then
			return "Instance"
		elseif meta == User then
			return "User"
		end
	end
	return builtin_typeof(value)
end
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return `../../{name}/src`
	end,
})
globals.script = { Parent = parent }

return {
	new_user = new_user,
	domain_id = function(user_id)
		return DOMAIN_OFFSET + user_id
	end,
	join = join,
	leave = leave,
	date = date,
	calls = calls,
	-- makes a badge exist, enabled unless told otherwise
	add_badge = function(badge_id, info)
		infos[badge_id] = info
	end,
	-- gives a badge to a user without asking the library
	own = function(badge_id, user_id, at)
		owner_list(badge_id)[user_id] = date(at or now)
	end,
	disown = function(badge_id, user_id)
		owner_list(badge_id)[user_id] = nil
	end,
	-- makes the next `count` calls of `name` error
	fail = function(name, count)
		failures[name] = count
	end,
	-- makes calls yield until `release`
	hold = function()
		held = {}
	end,
	release = function()
		local threads = held
		held = nil
		for _, thread in threads do
			globals.task.spawn(thread)
		end
	end,
	reset_calls = function()
		for name in calls do
			calls[name] = 0
		end
	end,
	set_server = function(value: boolean)
		is_server = value
	end,
	set_local_player = function(player)
		Players.LocalPlayer = player
	end,
}

--!nonstrict
-- Minimal stand-in for the Roblox engine Person and its dependencies use,
-- since lest's native backend has none: Players, the User datatype and task.
--
-- like the engine, a User compares equal by value with `==`, but each read of
-- `player.User` is a new value, and its `Id` is not the `UserId`: it is the id
-- of the user in this experience. `GetPlayerByUserId` and
-- `GetNameFromUserIdAsync` take a User, a UserId or a User.Id.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

-- User

local User = {}
User.__index = User

function User.__eq(a, b)
	return a.Id == b.Id
end

function User:ToString()
	return `U1.{self.Id}`
end

User.__tostring = User.ToString

local function new_user(id)
	return setmetatable({ Id = id }, User)
end

-- the id of a user in this experience, far from the global UserIds like the real ones
local function domain_id(user_id)
	return 1_000_000_000_000 + user_id
end

-- Players

local Players = { LocalPlayer = nil }

local Player = {}

function Player:__index(key)
	if key == "User" then
		return new_user(domain_id(rawget(self, "UserId")))
	end
	return Player[key]
end

function Player:IsA(class_name)
	return class_name == "Player"
end

local players = {}

local function id_of(user)
	if getmetatable(user) == User then
		return user.Id
	end
	return user
end

function Players:GetPlayerByUserId(user)
	local wanted = id_of(user)
	for _, player in players do
		if player.UserId == wanted or domain_id(player.UserId) == wanted then
			return player
		end
	end
	return nil
end

local usernames = {}
local name_calls = 0
local name_failures = 0

function Players:GetNameFromUserIdAsync(user)
	name_calls += 1
	if name_failures > 0 then
		name_failures -= 1
		error("GetNameFromUserIdAsync failed", 0)
	end

	local wanted = id_of(user)
	for user_id, username in usernames do
		if user_id == wanted or domain_id(user_id) == wanted then
			return username
		end
	end
	error(`no user {wanted}`, 0)
end

local function join(user_id, name)
	local player = setmetatable({ UserId = user_id, Name = name or `Player{user_id}`, Parent = Players }, Player)
	players[user_id] = player
	usernames[user_id] = player.Name
	return player
end

local function leave(player)
	players[player.UserId] = nil
	player.Parent = nil
end

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		assert(name == "Players", `no stand-in for {name}`)
		return Players
	end,
}
globals.User = {
	fromId = new_user,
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
globals.script = {
	Parent = setmetatable({}, {
		__index = function(_, name: string)
			return `../../{name}/src`
		end,
	}),
}

return {
	join = join,
	leave = leave,
	domain_id = domain_id,
	new_user = new_user,
	-- a user who is not in the server, with a name Roblox knows
	add_user = function(user_id, username)
		usernames[user_id] = username
	end,
	name_calls = function()
		return name_calls
	end,
	fail_names = function(count)
		name_failures = count
	end,
	set_local_player = function(player)
		Players.LocalPlayer = player
	end,
}

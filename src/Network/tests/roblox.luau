--!nonstrict
-- Minimal stand-in for the Roblox engine Network and its dependencies use, since
-- lest's native backend has none: Players, characters, a RunService whose side
-- `set_server` changes, Heartbeat, and `warn` kept in a list.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this one,
-- the same way package managers put dependencies next to each other.

local server = true
local studio = true
local heartbeats = {}

local RunService = {
	IsServer = function()
		return server
	end,
	IsClient = function()
		return not server
	end,
	IsStudio = function()
		return studio
	end,
	Heartbeat = {
		Connect = function(_, callback)
			table.insert(heartbeats, callback)
		end,
	},
}

local vector = {}
vector.__index = function(self, key)
	return if key == "Magnitude" then math.sqrt(self.X ^ 2 + self.Y ^ 2 + self.Z ^ 2) else nil
end
local function vector3(x, y, z)
	return setmetatable({ X = x, Y = y, Z = z }, vector)
end
vector.__sub = function(a, b)
	return vector3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end

local Players = {}
local players = {}

local Player = {}
Player.__index = Player

function Player:IsA(class)
	return class == "Player"
end

function Players:GetPlayers()
	return table.clone(players)
end

function Players:GetPlayerByUserId(user_id)
	for _, player in players do
		if player.UserId == user_id then
			return player
		end
	end
	return nil
end

local function join(user_id, x)
	local player = setmetatable({
		UserId = user_id,
		Name = `Player{user_id}`,
		Parent = Players,
		Character = {
			GetPivot = function()
				return { Position = vector3(x, 0, 0) }
			end,
		},
	}, Player)
	table.insert(players, player)
	return player
end

local function leave(player)
	table.remove(players, table.find(players, player))
	player.Parent = nil
end

local services = { RunService = RunService, Players = Players }
local warnings = {}

local function spawn(callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		error(message, 0)
	end
	return thread
end

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return services[name]
	end,
}
globals.Vector3 = { new = vector3, zero = vector3(0, 0, 0) }
globals.task = {
	spawn = spawn,
	defer = spawn,
	delay = function() end,
	cancel = function() end,
	wait = function()
		return 0
	end,
}
globals.warn = function(message)
	table.insert(warnings, message)
end

local builtin_typeof = typeof
globals.typeof = function(value)
	local class = if type(value) == "table" then getmetatable(value) else nil
	if class == Player then
		return "Instance"
	elseif class == vector then
		return "Vector3"
	end
	return builtin_typeof(value)
end

-- `script.Parent.Parent` is the same, for the modules one folder deeper. Lync is the
-- stand-in next to the library asking
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return if name == "Lync" then "../tests/lync" else `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

return {
	join = join,
	leave = leave,
	warnings = warnings,
	Vector3 = globals.Vector3,
	is_server = RunService.IsServer,
	set_server = function(value)
		server = value
	end,
	set_studio = function(value)
		studio = value
	end,
	frame = function()
		for _, callback in heartbeats do
			callback()
		end
	end,
}

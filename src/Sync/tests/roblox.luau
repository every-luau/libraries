--!nonstrict
-- Minimal stand-in for the Roblox engine Sync and its dependencies use, since
-- lest's native backend has none: a time moved by `advance`, delays that run
-- when that time reaches them, Heartbeat, instances with Destroying, and the
-- Players service.
--
-- the server and a client share one process here, so RunService says both
-- IsServer and IsClient, as Studio did with one DataModel. what the server
-- sends reaches the client through the stand-in Lync in `tests/lync.luau`.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local now = 1000

-- Signals

local rbx_connections = setmetatable({}, { __mode = "k" })

local function signal()
	local listeners = {}
	local self = {}

	function self:Connect(listener)
		listeners[listener] = true
		local connection = {
			Disconnect = function()
				listeners[listener] = nil
			end,
		}
		rbx_connections[connection] = true
		return connection
	end

	function self:fire(...)
		for listener in table.clone(listeners) do
			listener(...)
		end
	end

	return self
end

-- Tasks

local delayed = {}
local deferred = {}

local function resume(thread, ...)
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		error(message, 0)
	end
end

local function spawn(callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	resume(thread, ...)
	return thread
end

local function defer(callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	table.insert(deferred, { thread = thread, args = table.pack(...) })
	return thread
end

local function delay(seconds, callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	table.insert(delayed, { at = now + (seconds or 0), thread = thread, args = table.pack(...) })
	return thread
end

local function cancel(thread)
	for index, entry in delayed do
		if entry.thread == thread then
			table.remove(delayed, index)
			break
		end
	end
	for index, entry in deferred do
		if entry.thread == thread then
			table.remove(deferred, index)
			break
		end
	end
	if coroutine.status(thread) == "suspended" then
		coroutine.close(thread)
	end
end

local function flush()
	while #deferred > 0 do
		local entry = table.remove(deferred, 1)
		resume(entry.thread, table.unpack(entry.args, 1, entry.args.n))
	end
end

local Heartbeat = signal()

-- moves the time by `seconds`, running the delays it passes in order, then
-- fires Heartbeat once
local function advance(seconds)
	local target = now + seconds

	while true do
		local earliest, index = nil, nil
		for i, entry in delayed do
			if entry.at <= target and (earliest == nil or entry.at < earliest.at) then
				earliest, index = entry, i
			end
		end

		if not earliest then
			break
		end

		table.remove(delayed, index)
		now = math.max(now, earliest.at)
		resume(earliest.thread, table.unpack(earliest.args, 1, earliest.args.n))
		flush()
	end

	now = target
	Heartbeat:fire(seconds)
	flush()
end

-- Instances

local Instance = {}

local function new_instance(class_name)
	local self = setmetatable({
		ClassName = class_name,
		Name = class_name,
		_parent = nil,
		_children = {},
		AncestryChanged = signal(),
		Destroying = signal(),
	}, Instance)
	return self
end

function Instance:__index(key)
	if key == "Parent" then
		return rawget(self, "_parent")
	end
	return Instance[key]
end

function Instance:__newindex(key, value)
	if key == "Parent" then
		local old = rawget(self, "_parent")
		if old then
			old._children[self] = nil
		end
		rawset(self, "_parent", value)
		if value then
			value._children[self] = true
		end
		self.AncestryChanged:fire(self, value)
		return
	end
	rawset(self, key, value)
end

function Instance:IsA(class_name)
	return self.ClassName == class_name
end

function Instance:GetChildren()
	local children = {}
	for child in self._children do
		table.insert(children, child)
	end
	return children
end

function Instance:Destroy()
	self.Destroying:fire()
	for child in table.clone(self._children) do
		child:Destroy()
	end
	self.Parent = nil
end

local game = new_instance("DataModel")

local Players = new_instance("Players")
Players.Name = "Players"
Players.Parent = game
Players.PlayerRemoving = signal()

function Players:GetPlayers()
	local players = {}
	for child in self._children do
		if child.ClassName == "Player" then
			table.insert(players, child)
		end
	end
	table.sort(players, function(a, b)
		return a.Name < b.Name
	end)
	return players
end

local RunService = {
	Heartbeat = Heartbeat,
	IsServer = function()
		return true
	end,
	IsClient = function()
		return true
	end,
}

local services = {
	Players = Players,
	RunService = RunService,
}

function game:GetService(name)
	return services[name]
end

local globals = _G :: any
globals.game = game
globals.Instance = {
	new = function(class_name)
		return new_instance(class_name)
	end,
}
globals.task = {
	spawn = spawn,
	defer = defer,
	delay = delay,
	cancel = cancel,
	wait = function()
		return 0
	end,
}
local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" and getmetatable(value) == Instance then
		return "Instance"
	end
	if rbx_connections[value] then
		return "RBXScriptConnection"
	end
	return builtin_typeof(value)
end

-- `script.Parent.Parent` is the same, for the modules of Sync that require
-- their dependencies one folder deeper
local parent = setmetatable({}, {
	-- Lync needs the engine, so it is the stand-in in `tests/lync.luau`
	__index = function(_, name: string)
		return if name == "Lync" then "../tests/lync" else `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

local players_made = 0

return {
	advance = advance,
	flush = flush,
	delays = function()
		return #delayed
	end,

	-- a player in the game, named so `GetPlayers` keeps the order they joined
	player = function()
		players_made += 1
		local player = new_instance("Player")
		player.Name = string.format("Player%03d", players_made)
		player.Parent = Players
		return player
	end,

	-- the player leaves the game
	leave = function(player)
		player.Parent = nil
		Players.PlayerRemoving:fire(player)
	end,
}

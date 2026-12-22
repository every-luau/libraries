--!nonstrict
-- Minimal stand-in for the Roblox engine Leaderboard and its dependencies use,
-- since lest's native backend has none: a time moved by `advance`, `task.wait`
-- and delays that run when that time reaches them, Heartbeat, players that join
-- and leave, `game:BindToClose`, a LocalizationService that gives each player
-- the country set with `roblox.player`, and an HttpService whose JSONDecode
-- gives the tables `roblox.json` was given for each text.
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
	if coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		error(debug.traceback(thread, tostring(message)), 0)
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

local function wait(seconds)
	local thread = coroutine.running()
	if not coroutine.isyieldable() then
		error("task.wait outside of a thread that can yield", 2)
	end
	local started = now
	table.insert(delayed, { at = now + (seconds or 0), thread = thread, args = table.pack() })
	coroutine.yield()
	return now - started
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
game.JobId = "test-job"

local closing = {}
function game:BindToClose(callback)
	table.insert(closing, callback)
end

local Players = new_instance("Players")
Players.Name = "Players"
Players.Parent = game
Players.PlayerAdded = signal()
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

function Players:GetPlayerByUserId(user_id)
	for child in self._children do
		if child.ClassName == "Player" and child.UserId == user_id then
			return child
		end
	end
	return nil
end

local RunService = {
	Heartbeat = Heartbeat,
	IsServer = function()
		return true
	end,
	IsClient = function()
		return true
	end,
	IsStudio = function()
		return false
	end,
}

local country_calls = 0

local LocalizationService = {
	GetCountryRegionForPlayerAsync = function(_, player)
		country_calls += 1
		return player.Country or "US"
	end,
}

-- JSON as a table kept by the text it was turned into: JSONEncode gives a
-- new text for each value, and JSONDecode gives a copy of the value back
local json = {}
local encoded = 0

local function copy(value)
	if type(value) ~= "table" then
		return value
	end
	local result = {}
	for key, inner in value do
		result[key] = copy(inner)
	end
	return result
end

local HttpService = {
	JSONEncode = function(_, value)
		encoded += 1
		local text = `json {encoded}`
		json[text] = copy(value)
		return text
	end,
	JSONDecode = function(_, text)
		local value = json[text]
		if value == nil then
			error("roblox stand-in: no JSON for this text, give it with roblox.json", 0)
		end
		return copy(value)
	end,
}

-- Zstd as a "zstd:" prefix, so a buffer that was not compressed fails to
-- decompress, like a real one would
local EncodingService = {
	CompressBuffer = function(_, input, _algorithm, _level)
		return buffer.fromstring("zstd:" .. buffer.tostring(input))
	end,
	DecompressBuffer = function(_, input, _algorithm)
		local text = buffer.tostring(input)
		if string.sub(text, 1, 5) ~= "zstd:" then
			error("roblox stand-in: this buffer is not compressed", 0)
		end
		return buffer.fromstring(string.sub(text, 6))
	end,
}

local services = {
	Players = Players,
	RunService = RunService,
	LocalizationService = LocalizationService,
	HttpService = HttpService,
	EncodingService = EncodingService,
	DataStoreService = {},
	MessagingService = {},
}

function game:GetService(name)
	return services[name]
end

local warnings = {}

local globals = _G :: any
globals.game = game
globals.Instance = {
	new = function(class_name)
		return new_instance(class_name)
	end,
}
globals.Enum = {
	CompressionAlgorithm = { Zstd = "Zstd" },
}
globals.task = {
	spawn = spawn,
	defer = defer,
	delay = delay,
	cancel = cancel,
	wait = wait,
}
globals.warn = function(...)
	local parts = {}
	for index = 1, select("#", ...) do
		table.insert(parts, tostring((select(index, ...))))
	end
	table.insert(warnings, table.concat(parts, " "))
end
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

-- `script.Parent.Parent` is the same, for the modules that require their
-- dependencies one folder deeper
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

local players_made = 0

local roblox = {}

roblox.advance = advance
roblox.flush = flush
roblox.warnings = warnings

function roblox.now()
	return now
end

-- the text JSONDecode turns into `value`
function roblox.json(text: string, value: any)
	json[text] = value
end

-- what a board saved under a key holds: { v = version, s = rows }
function roblox.unpack(stored)
	return HttpService:JSONDecode(buffer.tostring(EncodingService:DecompressBuffer(stored)))
end

-- a key as a board saves it, from rows { user_id, value, at, country, data }
function roblox.pack(rows)
	return EncodingService:CompressBuffer(buffer.fromstring(HttpService:JSONEncode({ v = 2, s = rows })))
end

-- how many times LocalizationService was asked for a country
function roblox.country_calls()
	return country_calls
end

-- a player joins the game, named so `GetPlayers` keeps the order they joined
function roblox.player(user_id: number?, country: string?)
	players_made += 1
	local player = new_instance("Player")
	player.Name = string.format("Player%03d", players_made)
	player.UserId = user_id or players_made
	player.Country = country
	player.Kick = function(self, message)
		self.kicked = message or ""
		roblox.leave(self)
	end
	player.Parent = Players
	Players.PlayerAdded:fire(player)
	return player
end

-- the player leaves the game
function roblox.leave(player)
	if player.Parent == nil then
		return
	end
	player.Parent = nil
	Players.PlayerRemoving:fire(player)
end

-- the server shuts down: runs what `BindToClose` was given
function roblox.shutdown()
	for _, callback in closing do
		spawn(callback)
	end
end

return roblox

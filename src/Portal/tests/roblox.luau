--!nonstrict
-- roblox.luau stands in for the Roblox engine that Portal and its dependencies
-- use, since lest's native backend has none. It has a time moved by `advance`
-- that `task`, `os.clock` and `DateTime.now` follow, players, and a
-- MemoryStoreService that refuses like an unpublished place, so Portal keeps
-- its servers in memory.
--
-- TeleportAsync only writes the request down. A test then says what happens to
-- each player: `depart` makes them leave, `fail` fires TeleportInitFailed with
-- the options Roblox documents for a retry, and `refuse` makes the next
-- requests error. Like the engine, it errors when two routing options are set.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

-- the time, in seconds since 1970, moved by the tests
local now = 1_000_000

-- Tasks

-- the threads waiting for the time to come
local delayed = {}

-- resume continues `thread` and raises its error in the test.
local function resume(thread, ...)
	if coroutine.status(thread) ~= "suspended" then
		return
	end
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		error(debug.traceback(thread, tostring(message)), 0)
	end
end

-- spawn runs `callback` now, as task.spawn does.
local function spawn(callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	resume(thread, ...)
	return thread
end

-- delay runs `callback` once `seconds` passed.
local function delay(seconds, callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	table.insert(delayed, { at = now + (seconds or 0), thread = thread, args = table.pack(...) })
	return thread
end

-- wait yields the running thread for `seconds`.
local function wait(seconds)
	local before = now
	table.insert(delayed, { at = now + (seconds or 0), thread = coroutine.running(), args = table.pack() })
	coroutine.yield()
	return now - before
end

-- advance moves the time by `seconds`, running what it passes in order.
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
	end
	now = target
end

-- Signals

-- new_signal returns an RBXScriptSignal with `Connect`, and `Fire` for tests.
local function new_signal()
	local callbacks = {}
	return {
		Connect = function(_, callback)
			table.insert(callbacks, callback)
		end,
		Fire = function(_, ...)
			for _, callback in callbacks do
				spawn(callback, ...)
			end
		end,
	}
end

-- Instances

local Player = {}
Player.__index = Player

function Player:IsA(class_name)
	return class_name == "Player"
end

function Player:GetJoinData()
	return self.join_data
end

-- the routing properties, of which a teleport takes one at most
local ROUTES = { "ReservedServerId", "VipServerId", "ServerInstanceId" }

local Options = {}
Options.__index = Options

function Options:SetTeleportData(value)
	self.data = value
end

function Options:GetTeleportData()
	return self.data
end

-- new_options returns TeleportOptions with the defaults of the engine.
local function new_options()
	return setmetatable(
		{ ReservedServerId = "", VipServerId = "", ServerInstanceId = "", ForcePublicServer = false },
		Options
	)
end

local Screen = {}
Screen.__index = Screen

function Screen:IsA(class_name)
	return class_name == "ScreenGui"
end

-- Services

local players = {}
local Players = {
	MaxPlayers = 20,
	PlayerAdded = new_signal(),
	PlayerRemoving = new_signal(),
}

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

-- requests holds what TeleportAsync took or refused, `refusals` the errors of
-- the next ones, and `places` where the players of other servers are.
local requests = {}
local refusals = {}
local places = {}

local TeleportService = {
	TeleportInitFailed = new_signal(),
	screen = nil,
}

function TeleportService:TeleportAsync(place, list, options)
	assert(#list > 0 and #list <= 50, "TeleportAsync takes 1 to 50 players")
	local routes = if options.ForcePublicServer then 1 else 0
	for _, name in ROUTES do
		if options[name] ~= "" then
			routes += 1
		end
	end
	assert(routes <= 1, "Incompatible Parameters")
	for _, player in list do
		assert(player.Parent == Players, "List of players instances is incorrect")
	end

	table.insert(requests, { place = place, players = table.clone(list), options = options })
	if #refusals > 0 then
		error(table.remove(refusals, 1), 0)
	end
end

function TeleportService:GetPlayerPlaceInstanceAsync(user)
	local found = places[user]
	if not found then
		error("user is offline", 0)
	end
	return false, nil, found.place, found.id
end

function TeleportService:SetTeleportGui(gui)
	self.screen = gui
end

function TeleportService:GetArrivingTeleportGui()
	return self.screen
end

local SocialService = {}

function SocialService:GetPlayersByPartyId(id)
	local found = {}
	for _, player in players do
		if player.PartyId == id then
			table.insert(found, player)
		end
	end
	return found
end

local guids = 0
local decoded = {}

-- copy returns `value` with its tables copied, as a trip through JSON does.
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

-- encode returns the JSON of `value`, enough to measure it.
local function encode(value)
	if type(value) == "table" then
		local parts = {}
		for key, inner in value do
			table.insert(parts, `"{key}":{encode(inner)}`)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	elseif type(value) == "string" then
		return `"{value}"`
	elseif type(value) == "function" then
		error("Can't convert to JSON", 0)
	end
	return tostring(value)
end

local HttpService = {
	JSONEncode = function(_, value)
		local json = encode(value)
		decoded[json] = copy(value)
		return json
	end,
	JSONDecode = function(_, json)
		return copy(decoded[json])
	end,
	GenerateGUID = function()
		guids += 1
		return `guid-{guids}`
	end,
}

-- the side the code runs on, changed by `set_side`
local is_server = true

local services = {
	HttpService = HttpService,
	Players = Players,
	SocialService = SocialService,
	TeleportService = TeleportService,
	MemoryStoreService = {
		GetSortedMap = function()
			return {
				GetAsync = function()
					error("You must publish this place to use MemoryStoreService", 0)
				end,
			}
		end,
	},
	RunService = {
		IsServer = function()
			return is_server
		end,
		IsClient = function()
			return not is_server
		end,
		IsStudio = function()
			return true
		end,
	},
}

local closing = {}
local warnings = {}

local globals = _G :: any
local game = {
	JobId = "here",
	PlaceId = 100,
	GameId = 7,
	PlaceVersion = 42,
	PrivateServerId = "",
	PrivateServerOwnerId = 0,
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
	BindToClose = function(_, callback)
		table.insert(closing, callback)
	end,
}
globals.game = game
globals.task = { spawn = spawn, delay = delay, wait = wait }
globals.os = setmetatable({
	clock = function()
		return now
	end,
}, { __index = os })
globals.DateTime = {
	now = function()
		return { UnixTimestampMillis = now * 1000 }
	end,
}
globals.Enum = { SortDirection = { Ascending = "Ascending" } }
globals.Instance = {
	new = function(class_name)
		assert(class_name == "TeleportOptions", `roblox stand-in: no class {class_name}`)
		return new_options()
	end,
}
globals.warn = function(message)
	table.insert(warnings, message)
end

local builtin_typeof = typeof
globals.typeof = function(value)
	local meta = if type(value) == "table" then getmetatable(value) else nil
	if meta == Player or meta == Screen or meta == Options then
		return "Instance"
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

local roblox = {
	advance = advance,
	game = game,
	requests = requests,
	warnings = warnings,
	places = places,
}

local user_ids = 0

-- join adds a player to the server, with a party and join data if given.
function roblox.join(party, join_data)
	user_ids += 1
	local player = setmetatable({
		UserId = user_ids,
		Name = `Player{user_ids}`,
		Parent = Players,
		PartyId = party or "",
		join_data = join_data or {},
	}, Player)
	table.insert(players, player)
	Players.PlayerAdded:Fire(player)
	return player
end

-- depart takes players out of the server, as a teleport that worked does.
function roblox.depart(...)
	for _, player in { ... } do
		Players.PlayerRemoving:Fire(player)
		table.remove(players, table.find(players, player))
		player.Parent = nil
	end
end

-- fail fires TeleportInitFailed for a player of the last request. `server` is
-- the one Roblox chose for a group, which its retry options then lead to.
function roblox.fail(player, name, server)
	local last = requests[#requests]
	local options = new_options()
	for _, route in ROUTES do
		options[route] = last.options[route]
	end
	options.ForcePublicServer = last.options.ForcePublicServer and server == nil
	if server then
		options.ServerInstanceId = server
	end
	options.data = last.options.data
	TeleportService.TeleportInitFailed:Fire(player, { Name = name }, `said {name}`, last.place, options)
end

-- refuse makes the next `count` teleport requests error with `message`.
function roblox.refuse(count, message)
	for _ = 1, count do
		table.insert(refusals, message or "HTTP 500")
	end
end

-- new_screen returns a ScreenGui.
function roblox.new_screen()
	return setmetatable({}, Screen)
end

-- set_side runs what follows as the "server" or the "client".
function roblox.set_side(side)
	is_server = side == "server"
end

-- close runs what the game gave to BindToClose.
function roblox.close()
	for _, callback in closing do
		spawn(callback)
	end
end

-- reset empties the server and forgets what the last test did. the time moves
-- past every wait, so nothing of that test is left running.
function roblox.reset()
	for _, player in table.clone(players) do
		roblox.depart(player)
	end
	table.clear(refusals)
	advance(600)
	table.clear(requests)
	table.clear(warnings)
	table.clear(places)
	game.PrivateServerId = ""
	game.PrivateServerOwnerId = 0
	is_server = true
end

return roblox

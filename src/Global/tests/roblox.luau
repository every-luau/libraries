--!nonstrict
-- Minimal stand-in for the Roblox engine Global and its dependencies use,
-- since lest's native backend has none: a time moved by `advance` that
-- `DateTime.now`, `task.wait` and `task.delay` follow, a RunService in Studio
-- on the server, a MemoryStoreService that refuses like an unpublished place,
-- Players, HttpService, `game:BindToClose`, and `warn` kept in a list.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local now = 1_000_000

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

-- moves the time by `seconds`, running the delays it passes in order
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
	flush()
end

-- Services

local closing = {}
local warnings = {}
local player_count = 0

local function encode(value, seen)
	local kind = type(value)
	if kind == "string" then
		return string.format("%q", value)
	elseif kind == "number" or kind == "boolean" then
		return tostring(value)
	elseif kind == "nil" then
		return "null"
	elseif kind == "table" then
		seen = seen or {}
		assert(not seen[value], "Can't convert a table with a cycle to JSON")
		seen[value] = true
		local parts = {}
		for key, inner in value do
			table.insert(parts, `{encode(tostring(key))}:{encode(inner, seen)}`)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	error(`Can't convert to JSON: {kind}`, 0)
end

local guids = 0

local services = {
	RunService = {
		IsServer = function()
			return true
		end,
		IsClient = function()
			return false
		end,
		IsStudio = function()
			return true
		end,
	},
	HttpService = {
		JSONEncode = function(_, value)
			return encode(value)
		end,
		GenerateGUID = function()
			guids += 1
			return `guid-{guids}`
		end,
	},
	MemoryStoreService = {
		GetHashMap = function()
			return {
				GetAsync = function()
					error("You must publish this place to use MemoryStoreService", 0)
				end,
			}
		end,
	},
	Players = {
		MaxPlayers = 20,
		GetPlayers = function()
			local list = {}
			for index = 1, player_count do
				list[index] = index
			end
			return list
		end,
	},
}

local globals = _G :: any
globals.game = {
	JobId = "",
	PlaceVersion = 42,
	PrivateServerId = "",
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
	BindToClose = function(_, callback)
		table.insert(closing, callback)
	end,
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
globals.DateTime = {
	now = function()
		return { UnixTimestampMillis = math.floor(now * 1000) }
	end,
}
globals.Enum = {
	SortDirection = { Ascending = "Ascending", Descending = "Descending" },
}

-- `script.Parent.Parent` is the same, for the modules that require their
-- dependencies one folder deeper
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

local roblox = {}

roblox.advance = advance
roblox.flush = flush
roblox.warnings = warnings

function roblox.now()
	return now
end

-- runs what the game gave to BindToClose, like a server that closes
function roblox.close()
	for _, callback in closing do
		spawn(callback)
	end
end

function roblox.set_players(count)
	player_count = count
end

return roblox

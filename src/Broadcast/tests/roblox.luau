--!nonstrict
-- Minimal stand-in for the Roblox engine Broadcast and its dependencies use,
-- since lest's native backend has none: a time moved by `advance`, `task.wait`
-- and delays that run when that time reaches them, a RunService on the server,
-- an EncodingService with a real base64, and `warn` kept in a list.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local now = 1000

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

-- Base64, the way EncodingService does it: buffers in, buffers out

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local VALUES = {}
for index = 1, #ALPHABET do
	VALUES[string.byte(ALPHABET, index)] = index - 1
end

local function base64_encode(input)
	local bytes = buffer.tostring(input)
	local out = {}
	for index = 1, #bytes, 3 do
		local a, b, c = string.byte(bytes, index, index + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local chars = {}
		for shift = 3, 0, -1 do
			local value = math.floor(n / 64 ^ shift) % 64
			table.insert(chars, string.sub(ALPHABET, value + 1, value + 1))
		end
		if c == nil then
			chars[4] = "="
		end
		if b == nil then
			chars[3] = "="
		end
		table.insert(out, table.concat(chars))
	end
	return buffer.fromstring(table.concat(out))
end

local function base64_decode(input)
	local text = buffer.tostring(input)
	if #text % 4 ~= 0 then
		error("roblox stand-in: this is not base64", 0)
	end
	local out = {}
	for index = 1, #text, 4 do
		local n, pad = 0, 0
		for offset = 0, 3 do
			local byte = string.byte(text, index + offset)
			local value = VALUES[byte]
			if byte == string.byte("=") then
				pad += 1
				value = 0
			elseif value == nil then
				error("roblox stand-in: this is not base64", 0)
			end
			n = n * 64 + value
		end
		local chunk = string.char(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
		table.insert(out, string.sub(chunk, 1, 3 - pad))
	end
	return buffer.fromstring(table.concat(out))
end

local services = {
	RunService = {
		IsServer = function()
			return true
		end,
		IsClient = function()
			return false
		end,
		IsStudio = function()
			return false
		end,
	},
	EncodingService = {
		Base64Encode = function(_, input)
			return base64_encode(input)
		end,
		Base64Decode = function(_, input)
			return base64_decode(input)
		end,
	},
	MessagingService = {},
}

local warnings = {}

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return services[name]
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

-- `script.Parent.Parent` is the same, for the modules that require their
-- dependencies one folder deeper. Lync needs the engine, so it is the stand-in
-- next to the library asking
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return if name == "Lync" then "../tests/lync" else `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

local roblox = {}

roblox.advance = advance
roblox.flush = flush
roblox.warnings = warnings
roblox.base64_encode = base64_encode

function roblox.now()
	return now
end

return roblox

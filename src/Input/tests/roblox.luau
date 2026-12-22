--!nonstrict
-- Minimal stand-in for the Roblox engine Input and its dependencies use,
-- since lest's native backend has none: a time moved by `advance` that
-- `task.delay` follows, a client RunService with frames the tests fire, a UserInputService whose events
-- the tests fire, and the `Enum` items Input reads.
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

-- Enums

local function enum(names)
	local items = {}
	for _, name in names do
		items[name] = table.freeze({ Name = name })
	end
	return setmetatable({}, {
		__index = function(_, name)
			local item = items[name]
			if not item then
				error(`{name} is not a valid member of Enum`, 2)
			end
			return item
		end,
	})
end

local key_names = {
	"Unknown",
	"Space",
	"Return",
	"Escape",
	"Tab",
	"LeftControl",
	"RightControl",
	"LeftShift",
	"RightShift",
	"LeftAlt",
	"RightAlt",
	"LeftSuper",
	"RightSuper",
	"ButtonA",
	"ButtonB",
	"ButtonX",
	"ButtonY",
	"ButtonL3",
	"F1",
	"Zero",
	"One",
	"Two",
	"Three",
	"Four",
	"Five",
	"Six",
	"Seven",
	"Eight",
	"Nine",
}
for code = string.byte("A"), string.byte("Z") do
	table.insert(key_names, string.char(code))
end

local globals = _G :: any
globals.Enum = {
	KeyCode = enum(key_names),
	UserInputType = enum({ "Keyboard", "Gamepad1", "MouseButton1", "MouseButton2", "MouseButton3", "MouseMovement", "Touch" }),
}

-- Services

local function event()
	local handlers = {}
	return {
		Connect = function(_, callback)
			table.insert(handlers, callback)
			return {
				Disconnect = function()
					table.remove(handlers, table.find(handlers, callback))
				end,
			}
		end,
		fire = function(...)
			for _, handler in table.clone(handlers) do
				handler(...)
			end
		end,
	}
end

local input_began = event()
local input_ended = event()
local focus_released = event()
local pre_render = event()

local services = {
	RunService = {
		IsServer = function()
			return false
		end,
		IsClient = function()
			return true
		end,
		IsStudio = function()
			return true
		end,
		PreRender = pre_render,
	},
	UserInputService = {
		InputBegan = input_began,
		InputEnded = input_ended,
		WindowFocusReleased = focus_released,
	},
}

globals.game = {
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
}
globals.task = {
	spawn = spawn,
	defer = defer,
	delay = delay,
	cancel = cancel,
	wait = wait,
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

function roblox.now()
	return now
end

-- an InputObject for a key name, or a mouse button
local function input_of(name)
	if string.match(name, "^MouseButton") then
		return { UserInputType = Enum.UserInputType[name], KeyCode = Enum.KeyCode.Unknown }
	end
	return { UserInputType = Enum.UserInputType.Keyboard, KeyCode = Enum.KeyCode[name] }
end

-- fires InputBegan for a key, as UserInputService would
function roblox.begin(name, processed)
	input_began.fire(input_of(name), processed == true)
end

-- fires InputEnded for a key
function roblox.finish(name)
	input_ended.fire(input_of(name), false)
end

-- fires PreRender, like a frame that starts
function roblox.frame(dt)
	pre_render.fire(dt)
end

function roblox.lose_focus()
	focus_released.fire()
end

return roblox

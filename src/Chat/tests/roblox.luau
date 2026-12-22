--!nonstrict
-- Minimal stand-in for the Roblox engine Chat and its dependencies use, since
-- lest's native backend has none: instances with a parent, children,
-- attributes and DescendantAdded, Players, TextChatService with RBXGeneral and
-- RBXSystem, a RemoteEvent whose messages reach this same process as the one
-- client, Color3 and ColorSequence, a time moved by `advance`, and `warn` kept
-- in a list.
--
-- RunService says both server and client, like Studio in edit mode, so one
-- process runs both sides. `set_side` changes it, to check what errors on the
-- wrong side.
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

-- Signals, which run each callback in a thread of its own like the engine

local Signal = {}
Signal.__index = Signal

local function new_signal()
	return setmetatable({ _callbacks = {} }, Signal)
end

function Signal:Connect(callback)
	local entry = { callback = callback }
	table.insert(self._callbacks, entry)
	local signal = self
	return {
		Connected = true,
		Disconnect = function(connection)
			connection.Connected = false
			local index = table.find(signal._callbacks, entry)
			if index then
				table.remove(signal._callbacks, index)
			end
		end,
	}
end

function Signal:Fire(...)
	for _, entry in table.clone(self._callbacks) do
		spawn(entry.callback, ...)
	end
end

-- Color3 and ColorSequence

local Color3 = {}
Color3.__index = Color3
Color3.__eq = function(a, b)
	return a.R == b.R and a.G == b.G and a.B == b.B
end
Color3.__tostring = function(color)
	return `{color.R}, {color.G}, {color.B}`
end

function Color3.new(r, g, b)
	return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, Color3)
end

function Color3.fromRGB(r, g, b)
	return Color3.new(r / 255, g / 255, b / 255)
end

function Color3:ToHex()
	local function channel(value)
		return string.format("%02X", math.floor(value * 255 + 0.5))
	end
	return channel(self.R) .. channel(self.G) .. channel(self.B)
end

local Keypoint = {}
local function keypoint(time, value)
	return setmetatable({ Time = time, Value = value }, Keypoint)
end

local ColorSequence = {}
ColorSequence.__index = ColorSequence

local function color_sequence(first, last)
	local keypoints
	if getmetatable(first) == Color3 then
		keypoints = { keypoint(0, first), keypoint(1, last or first) }
	else
		keypoints = first
	end
	return setmetatable({ Keypoints = keypoints }, ColorSequence)
end

-- Instances

local Instance = {}

-- the properties and the signals each class starts with
local CLASSES = {
	Folder = {},
	Player = {},
	RemoteEvent = { signals = { "OnClientEvent", "OnServerEvent" } },
	TextChannel = {},
	TextSource = { props = { CanSend = true, UserId = 0 } },
	TextChatCommand = { props = { PrimaryAlias = "", SecondaryAlias = "" }, signals = { "Triggered" } },
	UIGradient = {},
	ChatWindowConfiguration = {},
	ChatWindowMessageProperties = { props = { PrefixText = "", Text = "" } },
	ChatInputBarConfiguration = {},
	TextChatService = {},
	ReplicatedStorage = {},
	Players = { signals = { "PlayerAdded", "PlayerRemoving" } },
}

local function new_instance(class_name)
	local class = CLASSES[class_name]
	assert(class, `roblox stand-in: no class {class_name}`)
	local self = setmetatable({}, Instance)
	local state = {
		ClassName = class_name,
		Name = class_name,
		Parent = nil,
		children = {},
		attributes = {},
		props = {},
		destroyed = false,
	}
	rawset(self, "_state", state)
	state.props.DescendantAdded = new_signal()
	state.props.AttributeChanged = new_signal()
	for name, value in class.props or {} do
		state.props[name] = value
	end
	for _, name in class.signals or {} do
		state.props[name] = new_signal()
	end
	return self
end

local Methods = {}

function Methods:IsA(class_name)
	return class_name == "Instance" or class_name == rawget(self, "_state").ClassName
end

function Methods:GetChildren()
	return table.clone(rawget(self, "_state").children)
end

function Methods:GetDescendants()
	local found = {}
	local function walk(instance)
		for _, child in rawget(instance, "_state").children do
			table.insert(found, child)
			walk(child)
		end
	end
	walk(self)
	return found
end

function Methods:FindFirstChild(name)
	for _, child in rawget(self, "_state").children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

function Methods:FindFirstChildOfClass(class_name)
	for _, child in rawget(self, "_state").children do
		if child.ClassName == class_name then
			return child
		end
	end
	return nil
end

function Methods:WaitForChild(name)
	local found = self:FindFirstChild(name)
	assert(found, `roblox stand-in: WaitForChild would wait forever for {name}`)
	return found
end

function Methods:SetAttribute(name, value)
	rawget(self, "_state").attributes[name] = value
	rawget(self, "_state").props.AttributeChanged:Fire(name)
end

function Methods:GetAttribute(name)
	return rawget(self, "_state").attributes[name]
end

function Methods:Destroy()
	self.Parent = nil
	rawget(self, "_state").destroyed = true
	for _, child in self:GetChildren() do
		child:Destroy()
	end
end

-- class methods

local fired = {}
local shown = {}
local add_failures = 0

function Methods:FireClient(player, ...)
	table.insert(fired, { to = player, args = table.pack(...) })
	rawget(self, "_state").props.OnClientEvent:Fire(...)
end

function Methods:FireAllClients(...)
	table.insert(fired, { to = "all", args = table.pack(...) })
	rawget(self, "_state").props.OnClientEvent:Fire(...)
end

function Methods:DisplaySystemMessage(text)
	table.insert(shown, { channel = self.Name, text = text })
end

local Players

function Methods:AddUserAsync(user_id)
	if add_failures > 0 then
		add_failures -= 1
		error("AddUserAsync failed", 0)
	end
	if Players:GetPlayerByUserId(user_id) == nil then
		return nil, false
	end
	local source = new_instance("TextSource")
	source.Name = tostring(user_id)
	source.UserId = user_id
	source.Parent = self
	return source, true
end

function Methods:DeriveNewMessageProperties()
	return new_instance("ChatWindowMessageProperties")
end

function Methods:GetPlayers()
	local found = {}
	for _, child in rawget(self, "_state").children do
		if child.ClassName == "Player" then
			table.insert(found, child)
		end
	end
	return found
end

function Methods:GetPlayerByUserId(user_id)
	for _, player in self:GetPlayers() do
		if player.UserId == user_id then
			return player
		end
	end
	return nil
end

local function fire_added(parent, instance)
	local ancestor = parent
	while ancestor do
		rawget(ancestor, "_state").props.DescendantAdded:Fire(instance)
		ancestor = rawget(ancestor, "_state").Parent
	end
	for _, child in rawget(instance, "_state").children do
		fire_added(parent, child)
	end
end

local function set_parent(self, parent)
	local state = rawget(self, "_state")
	assert(not state.destroyed, `roblox stand-in: the {state.ClassName} {state.Name} is destroyed`)
	if state.Parent then
		local siblings = rawget(state.Parent, "_state").children
		table.remove(siblings, table.find(siblings, self))
	end
	state.Parent = parent
	if parent then
		table.insert(rawget(parent, "_state").children, self)
		fire_added(parent, self)
	end
end

function Instance:__index(key)
	local state = rawget(self, "_state")
	if key == "Name" or key == "ClassName" or key == "Parent" then
		return state[key]
	end
	local value = state.props[key]
	if value ~= nil then
		return value
	end
	return Methods[key]
end

function Instance:__newindex(key, value)
	local state = rawget(self, "_state")
	if key == "Parent" then
		set_parent(self, value)
	elseif key == "Name" then
		state.Name = value
	else
		state.props[key] = value
	end
end

function Instance:__tostring()
	return rawget(self, "_state").Name
end

-- Services

Players = new_instance("Players")
local ReplicatedStorage = new_instance("ReplicatedStorage")
local TextChatService = new_instance("TextChatService")

local function child(parent, class_name, name)
	local instance = new_instance(class_name)
	instance.Name = name or class_name
	instance.Parent = parent
	return instance
end

child(TextChatService, "ChatWindowConfiguration")
child(TextChatService, "ChatInputBarConfiguration")
local channels = child(TextChatService, "Folder", "TextChannels")
local general = child(channels, "TextChannel", "RBXGeneral")
child(channels, "TextChannel", "RBXSystem")

local side = { server = true, client = true }

local services = {
	Players = Players,
	ReplicatedStorage = ReplicatedStorage,
	TextChatService = TextChatService,
	RunService = {
		Heartbeat = new_signal(),
		IsServer = function()
			return side.server
		end,
		IsClient = function()
			return side.client
		end,
		IsStudio = function()
			return true
		end,
	},
	EncodingService = {
		Base64Encode = function(_, input)
			return input
		end,
		Base64Decode = function(_, input)
			return input
		end,
	},
	MessagingService = {},
}

local warnings = {}

local globals = _G :: any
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
globals.warn = function(...)
	local parts = {}
	for index = 1, select("#", ...) do
		table.insert(parts, tostring((select(index, ...))))
	end
	table.insert(warnings, table.concat(parts, " "))
end
globals.Instance = { new = new_instance }
globals.Color3 = Color3
globals.ColorSequenceKeypoint = { new = keypoint }
globals.ColorSequence = { new = color_sequence }
globals.NumberSequenceKeypoint = { new = keypoint }
globals.NumberSequence = { new = color_sequence }

local builtin_typeof = typeof
globals.typeof = function(value)
	local meta = if type(value) == "table" then getmetatable(value) else nil
	if meta == Instance then
		return "Instance"
	elseif meta == Color3 then
		return "Color3"
	elseif meta == ColorSequence then
		return "ColorSequence"
	end
	return builtin_typeof(value)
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
roblox.fired = fired
roblox.shown = shown
roblox.Players = Players
roblox.TextChatService = TextChatService
roblox.ReplicatedStorage = ReplicatedStorage
roblox.general = general
roblox.Color3 = Color3

local user_ids = 0

-- a player who joins the server, firing PlayerAdded
function roblox.join(name, display_name)
	user_ids += 1
	local player = new_instance("Player")
	player.Name = name
	player.DisplayName = display_name or name
	player.UserId = user_ids
	player.Parent = Players
	Players.PlayerAdded:Fire(player)
	return player
end

function roblox.leave(player)
	player.Parent = nil
end

-- "server", "client" or "both"
function roblox.set_side(value)
	side.server = value ~= "client"
	side.client = value ~= "server"
end

-- the next `count` calls of AddUserAsync fail
function roblox.fail_add(count)
	add_failures = count
end

-- a message a player writes in a channel, as TextChatService gives it to OnChatWindowAdded
function roblox.message(player, channel, prefix)
	local source = nil
	if player then
		source = new_instance("TextSource")
		source.UserId = player.UserId
	end
	return {
		TextSource = source,
		TextChannel = channel or general,
		PrefixText = prefix or (if player then player.Name else ""),
		Text = "hello",
	}
end

function roblox.new_instance(class_name)
	return new_instance(class_name)
end

return roblox

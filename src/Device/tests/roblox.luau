--!nonstrict
-- Minimal stand-in for the Roblox engine Device and its dependencies use, since
-- lest's native backend has none: UserInputService, GuiService, VRService and
-- a camera whose properties `set` changes and announces, Players with a local
-- player, ReplicatedStorage, a RemoteEvent whose messages from the client reach
-- the server in this same process, and enums and Vector2 enough to read them.
--
-- RunService says both server and client, like Studio in edit mode, so one
-- process runs both sides. `set_side` changes it, to check what errors on the
-- wrong side.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

-- Tasks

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

-- runs what was deferred, like the end of a frame
local function flush()
	while #deferred > 0 do
		local entry = table.remove(deferred, 1)
		resume(entry.thread, table.unpack(entry.args, 1, entry.args.n))
	end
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

-- Enums and Vector2

local enum_items = {}

local function enum_item(enum_name, item_name)
	local key = `{enum_name}.{item_name}`
	local item = enum_items[key]
	if item == nil then
		item = { Name = item_name, EnumType = enum_name }
		enum_items[key] = item
	end
	return item
end

local Enum = setmetatable({}, {
	__index = function(_, enum_name)
		return setmetatable({}, {
			__index = function(_, item_name)
				return enum_item(enum_name, item_name)
			end,
		})
	end,
})

local Vector2 = {
	new = function(x, y)
		return { X = x or 0, Y = y or 0 }
	end,
}

-- Objects: services and instances, with properties, methods, signals and a
-- changed signal for each property

local Object = {}

local function new_object(class_name, props, methods, signals)
	local state = {
		ClassName = class_name,
		props = props or {},
		methods = methods or {},
		changed = {},
		children = {},
	}
	for _, name in signals or {} do
		state.props[name] = new_signal()
	end
	return setmetatable({ _state = state }, Object)
end

local function state_of(object)
	return rawget(object, "_state")
end

local Shared = {}

function Shared:GetPropertyChangedSignal(name)
	local changed = state_of(self).changed
	changed[name] = changed[name] or new_signal()
	return changed[name]
end

function Shared:IsA(class_name)
	return class_name == "Instance" or class_name == state_of(self).ClassName
end

function Shared:FindFirstChild(name)
	for _, child in state_of(self).children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

function Shared:WaitForChild(name)
	local found = self:FindFirstChild(name)
	assert(found, `roblox stand-in: WaitForChild would wait forever for {name}`)
	return found
end

function Object:__index(key)
	local state = state_of(self)
	if key == "ClassName" then
		return state.ClassName
	end
	local value = state.props[key]
	if value ~= nil then
		return value
	end
	return state.methods[key] or Shared[key]
end

function Object:__newindex(key, value)
	local state = state_of(self)
	local old = state.props[key]
	if key == "Parent" then
		if old then
			local siblings = state_of(old).children
			table.remove(siblings, table.find(siblings, self))
		end
		if value then
			table.insert(state_of(value).children, self)
		end
	end
	state.props[key] = value
	if old ~= value and state.changed[key] then
		state.changed[key]:Fire()
	end
end

function Object:__tostring()
	return state_of(self).props.Name or state_of(self).ClassName
end

-- Services

local engine = {
	ten_foot = false,
	gamepads = 0,
	button_a = "ButtonA",
	last_input = "Keyboard",
}

local UserInputService = new_object("UserInputService", {
	TouchEnabled = false,
	KeyboardEnabled = true,
	MouseEnabled = true,
	PreferredInput = Enum.PreferredInput.KeyboardAndMouse,
}, {
	GetLastInputType = function()
		return Enum.UserInputType[engine.last_input]
	end,
	GetConnectedGamepads = function()
		local list = {}
		for index = 1, engine.gamepads do
			table.insert(list, Enum.UserInputType[`Gamepad{index}`])
		end
		return list
	end,
	GetStringForKeyCode = function(_, key_code)
		assert(key_code == Enum.KeyCode.ButtonA, "roblox stand-in: only ButtonA has a string")
		return engine.button_a
	end,
}, { "LastInputTypeChanged", "GamepadConnected", "GamepadDisconnected" })

local GuiService = new_object("GuiService", {
	ViewportDisplaySize = Enum.DisplaySize.Large,
}, {
	IsTenFootInterface = function()
		return engine.ten_foot
	end,
})

local VRService = new_object("VRService", { VREnabled = false })

local camera = new_object("Camera", { ViewportSize = Vector2.new(1920, 1080) })
local workspace = new_object("Workspace", { CurrentCamera = camera })

local Players = new_object("Players", {}, {
	GetPlayerByUserId = function(self, user_id)
		for _, child in state_of(self).children do
			if child.UserId == user_id then
				return child
			end
		end
		return nil
	end,
}, { "PlayerAdded", "PlayerRemoving" })

local ReplicatedStorage = new_object("ReplicatedStorage")

local user_ids = 0

local function new_player(name)
	user_ids += 1
	local player = new_object("Player", { Name = name, UserId = user_ids })
	player.Parent = Players
	return player
end

local local_player = new_player("Local")
Players.LocalPlayer = local_player

-- what the client sent to the server
local sent = {}

local function new_instance(class_name)
	assert(class_name == "RemoteEvent", `roblox stand-in: no class {class_name}`)
	return new_object("RemoteEvent", { Name = "RemoteEvent" }, {
		FireServer = function(self, ...)
			table.insert(sent, table.pack(...))
			self.OnServerEvent:Fire(local_player, ...)
		end,
	}, { "OnServerEvent" })
end

local side = { server = true, client = true }

local services = {
	UserInputService = UserInputService,
	GuiService = GuiService,
	VRService = VRService,
	Players = Players,
	ReplicatedStorage = ReplicatedStorage,
	RunService = {
		IsServer = function()
			return side.server
		end,
		IsClient = function()
			return side.client
		end,
	},
}

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
}
globals.workspace = workspace
globals.task = {
	spawn = spawn,
	defer = defer,
	delay = function()
		error("roblox stand-in: no task.delay")
	end,
	cancel = function() end,
	wait = function()
		error("roblox stand-in: no task.wait")
	end,
}
globals.Enum = Enum
globals.Vector2 = Vector2
globals.Instance = { new = new_instance }

local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" and getmetatable(value) == Object then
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

local roblox = {}

roblox.flush = flush
roblox.sent = sent
roblox.engine = engine
roblox.Enum = Enum
roblox.Vector2 = Vector2
roblox.UserInputService = UserInputService
roblox.GuiService = GuiService
roblox.VRService = VRService
roblox.workspace = workspace
roblox.camera = camera
roblox.Players = Players
roblox.ReplicatedStorage = ReplicatedStorage
roblox.local_player = local_player
roblox.new_object = new_object

-- sets a property, firing its changed signal like the engine
function roblox.set(object, property, value)
	object[property] = value
end

-- a player who joins the server, firing PlayerAdded
function roblox.join(name)
	local player = new_player(name)
	Players.PlayerAdded:Fire(player)
	return player
end

-- a player who leaves, firing PlayerRemoving first like the engine
function roblox.leave(player)
	Players.PlayerRemoving:Fire(player)
	player.Parent = nil
end

-- what a client sends to the server, as `player`
function roblox.send(player, ...)
	ReplicatedStorage:FindFirstChild("EveryDevice").OnServerEvent:Fire(player, ...)
end

-- "server", "client" or "both"
function roblox.set_side(value)
	side.server = value ~= "client"
	side.client = value ~= "server"
end

return roblox

--!nonstrict
-- Minimal stand-in for the Roblox engine Audio and its dependencies use, since
-- lest's native backend has none: an instance tree with property changed
-- signals, AudioPlayers that load and end when a test says so, a time moved by
-- `advance` that runs delays and fires Heartbeat, a camera, a local player,
-- and parts with a position, a size and a shape.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local now = 0

-- Signals

local function signal()
	local listeners = {}
	local self = {}

	function self:Connect(listener)
		local connection
		connection = {
			Connected = true,
			Disconnect = function()
				connection.Connected = false
				listeners[connection] = nil
			end,
		}
		listeners[connection] = listener
		return connection
	end

	function self:fire(...)
		for connection, listener in table.clone(listeners) do
			if connection.Connected then
				listener(...)
			end
		end
	end

	function self:count()
		local count = 0
		for _ in listeners do
			count += 1
		end
		return count
	end

	return self
end

-- Tasks

local delayed = {}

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

local Heartbeat = signal()

-- moves the time by `seconds` in frames of 1/20 of a second, running the
-- delays each frame passes and firing Heartbeat once a frame
local FRAME = 0.05
local function advance(seconds)
	local target = now + seconds
	while now < target - 1e-9 do
		local delta = math.min(FRAME, target - now)
		now += delta
		local index = 1
		while index <= #delayed do
			local entry = delayed[index]
			if entry.at <= now + 1e-9 then
				table.remove(delayed, index)
				resume(entry.thread, table.unpack(entry.args, 1, entry.args.n))
			else
				index += 1
			end
		end
		Heartbeat:fire(delta)
	end
end

-- Values

local Vector3 = {
	new = function(x, y, z)
		return vector.create(x or 0, y or 0, z or 0)
	end,
	zero = vector.create(0, 0, 0),
	one = vector.create(1, 1, 1),
}

-- a CFrame with no rotation, which is all the tests need
local CFrameMeta = {}
CFrameMeta.__index = CFrameMeta
function CFrameMeta:PointToObjectSpace(point)
	return point - self.Position
end
local CFrame = {
	new = function(x, y, z)
		local position = if type(x) == "number" then vector.create(x, y, z) else (x or vector.create(0, 0, 0))
		return setmetatable({ Position = position }, CFrameMeta)
	end,
}
CFrame.identity = CFrame.new(0, 0, 0)

local NumberRange = {
	new = function(min, max)
		return { Min = min, Max = max or min }
	end,
}

local Enum = {
	PartType = { Block = "Block", Ball = "Ball", Cylinder = "Cylinder" },
}

-- Instances

local bases = {
	Part = { "BasePart" },
	MeshPart = { "BasePart" },
}

local made = {}
local auto_load = true

local Methods = {}
local InstanceMeta = {}

local function new_instance(class_name)
	local self = setmetatable({
		_props = { ClassName = class_name, Name = class_name, Parent = nil },
		_children = {},
		_changed = {},
		_destroyed = false,
		Destroying = signal(),
		DescendantAdded = signal(),
		DescendantRemoving = signal(),
	}, InstanceMeta)

	if class_name == "AudioPlayer" then
		self._props.IsReady = false
		self._props.IsPlaying = false
		self._props.Volume = 1
		self._props.Looping = false
		self._props.PlaybackSpeed = 1
		self._props.Asset = ""
		rawset(self, "Ended", signal())
		rawset(self, "_plays", 0)
	elseif class_name == "AudioPitchShifter" then
		self._props.Pitch = 1
		self._props.Bypass = false
	elseif class_name == "Part" then
		self._props.Shape = Enum.PartType.Block
		self._props.Size = vector.create(4, 1, 2)
		self._props.CFrame = CFrame.identity
	elseif class_name == "Attachment" then
		self._props.Position = vector.create(0, 0, 0)
	elseif class_name == "AudioEmitter" or class_name == "AudioListener" then
		self._props.AudioInteractionGroup = ""
	end

	table.insert(made, self)
	return self
end

local function changed_signal(self, key)
	local changed = rawget(self, "_changed")
	local found = changed[key]
	if not found then
		found = signal()
		changed[key] = found
	end
	return found
end

local function ancestors(self)
	local list = {}
	local parent = self._props.Parent
	while parent do
		table.insert(list, parent)
		parent = parent._props.Parent
	end
	return list
end

local function descendants_of(self, list)
	list = list or {}
	for child in self._children do
		table.insert(list, child)
		descendants_of(child, list)
	end
	return list
end

function InstanceMeta:__index(key)
	local method = Methods[key]
	if method then
		return method
	end
	if key == "Position" and self._props.CFrame then
		return self._props.CFrame.Position
	end
	return rawget(self, "_props")[key]
end

function InstanceMeta:__newindex(key, value)
	local props = rawget(self, "_props")
	if key == "Parent" then
		local old = props.Parent
		if old == value then
			return
		end
		local moved = { self }
		descendants_of(self, moved)
		if old then
			old._children[self] = nil
			for _, ancestor in { old, table.unpack(ancestors(old)) } do
				for _, instance in moved do
					ancestor.DescendantRemoving:fire(instance)
				end
			end
		end
		props.Parent = value
		if value then
			value._children[self] = true
			for _, ancestor in { value, table.unpack(ancestors(value)) } do
				for _, instance in moved do
					ancestor.DescendantAdded:fire(instance)
				end
			end
		end
		changed_signal(self, "Parent"):fire()
		return
	end
	if key == "Position" and props.CFrame then
		key, value = "CFrame", CFrame.new(value)
	end
	props[key] = value
	changed_signal(self, key):fire()

	if key == "Asset" and props.ClassName == "AudioPlayer" and auto_load then
		props.IsReady = true
		changed_signal(self, "IsReady"):fire()
	end
end

function Methods:IsA(class_name)
	local class = self._props.ClassName
	if class == class_name or class_name == "Instance" then
		return true
	end
	return table.find(bases[class] or {}, class_name) ~= nil
end

function Methods:GetPropertyChangedSignal(key)
	return changed_signal(self, key)
end

function Methods:GetChildren()
	local list = {}
	for child in self._children do
		table.insert(list, child)
	end
	return list
end

function Methods:GetDescendants()
	return descendants_of(self)
end

function Methods:FindFirstChild(name)
	for child in self._children do
		if child._props.Name == name then
			return child
		end
	end
	return nil
end

function Methods:FindFirstChildOfClass(class_name)
	for child in self._children do
		if child._props.ClassName == class_name then
			return child
		end
	end
	return nil
end

function Methods:Destroy()
	if self._destroyed then
		return
	end
	rawset(self, "_destroyed", true)
	self.Destroying:fire()
	for child in table.clone(self._children) do
		child:Destroy()
	end
	self.Parent = nil
end

function Methods:Play()
	if not self._props.IsReady then
		return
	end
	rawset(self, "_plays", self._plays + 1)
	self._props.IsPlaying = true
end

function Methods:Stop()
	self._props.IsPlaying = false
end

function Methods:SetDistanceAttenuation(curve)
	rawset(self, "_curve", curve)
end

function Methods:GetDistanceAttenuation()
	return self._curve
end

-- The world

local game = new_instance("DataModel")
local workspace = new_instance("Workspace")
workspace.Parent = game
local Terrain = new_instance("Terrain")
Terrain.Parent = workspace
workspace.Terrain = Terrain
local camera = new_instance("Camera")
camera.CFrame = CFrame.new(0, 1000, 0)
camera.Parent = workspace
workspace.CurrentCamera = camera

local SoundService = new_instance("SoundService")
SoundService.Parent = game

local client = true
local local_player = { Character = nil }

local services = {
	RunService = {
		Heartbeat = Heartbeat,
		IsClient = function()
			return client
		end,
		IsServer = function()
			return not client
		end,
		IsStudio = function()
			return false
		end,
	},
	SoundService = SoundService,
	Players = { LocalPlayer = local_player },
}

function game:GetService(name)
	return services[name]
end

local warnings = {}

local globals = _G :: any
globals.game = game
globals.workspace = workspace
globals.Instance = { new = new_instance }
globals.Vector3 = Vector3
globals.CFrame = CFrame
globals.NumberRange = NumberRange
globals.Enum = Enum
globals.task = { spawn = spawn, delay = delay, wait = wait, defer = spawn }
globals.warn = function(...)
	local parts = {}
	for index = 1, select("#", ...) do
		table.insert(parts, tostring((select(index, ...))))
	end
	table.insert(warnings, table.concat(parts, " "))
end
local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" and getmetatable(value) == InstanceMeta then
		return "Instance"
	end
	if type(value) == "vector" then
		return "Vector3"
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

roblox.advance = advance
roblox.warnings = warnings
roblox.camera = camera
roblox.Heartbeat = Heartbeat

function roblox.now()
	return now
end

-- every instance of `class_name` made and not destroyed
function roblox.alive(class_name)
	local list = {}
	for _, instance in made do
		if instance._props.ClassName == class_name and not instance._destroyed then
			table.insert(list, instance)
		end
	end
	return list
end

-- an AudioPlayer reaches the end of its asset
function roblox.finish(player)
	player._props.IsPlaying = false
	player.Ended:fire()
end

-- whether a new asset is ready right away, or waits for `roblox.load`
function roblox.set_auto_load(value)
	auto_load = value
end

function roblox.load(player)
	player._props.IsReady = true
	changed_signal(player, "IsReady"):fire()
end

-- the local player stands at `position`, or has no character with nil
function roblox.stand(position)
	if position == nil then
		local_player.Character = nil
		return
	end
	local root = new_instance("Part")
	root.Name = "HumanoidRootPart"
	root.CFrame = CFrame.new(position)
	local character = new_instance("Model")
	root.Parent = character
	local_player.Character = character
end

function roblox.set_client(value)
	client = value
end

function roblox.part(position, size, shape)
	local part = new_instance("Part")
	part.CFrame = CFrame.new(position)
	part.Size = size
	if shape then
		part.Shape = shape
	end
	part.Parent = workspace
	return part
end

roblox.new = new_instance
roblox.Enum = Enum

return roblox

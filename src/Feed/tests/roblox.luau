--!nonstrict
-- Minimal stand-in for the Roblox engine, since lest's native backend has none:
-- a time moved by `advance` that `task`, `os` and `DateTime` follow, signals,
-- an instance tree with properties, attributes and methods, CFrames, Vector2s,
-- UDim2s and enums. A spec adds the services its library asks for with
-- `service`, before it requires the library.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local roblox = {}
local globals = _G :: any

-- Tasks

local now = 1_000_000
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

local function thread_of(callback)
	return if type(callback) == "thread" then callback else coroutine.create(callback)
end

local function spawn(callback, ...)
	local thread = thread_of(callback)
	resume(thread, ...)
	return thread
end

local function defer(callback, ...)
	local thread = thread_of(callback)
	table.insert(deferred, { thread = thread, args = table.pack(...) })
	return thread
end

local function delay(seconds, callback, ...)
	local thread = thread_of(callback)
	table.insert(delayed, { at = now + (seconds or 0), thread = thread, args = table.pack(...) })
	return thread
end

local function wait(seconds)
	local started = now
	table.insert(delayed, { at = now + (seconds or 0), thread = coroutine.running(), args = table.pack() })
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

-- runs what was deferred, like the end of a frame
function roblox.flush()
	while #deferred > 0 do
		local entry = table.remove(deferred, 1)
		resume(entry.thread, table.unpack(entry.args, 1, entry.args.n))
	end
end

-- moves the time by `seconds`, running the delays it passes in order
function roblox.advance(seconds)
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
		roblox.flush()
	end
	now = target
	roblox.flush()
end

function roblox.now()
	return now
end

globals.task = { spawn = spawn, defer = defer, delay = delay, wait = wait, cancel = cancel }
globals.os = {
	clock = function()
		return now
	end,
	time = function()
		return math.floor(now)
	end,
}
globals.DateTime = {
	now = function()
		return { UnixTimestamp = math.floor(now), UnixTimestampMillis = math.floor(now * 1000) }
	end,
}

roblox.warnings = {}
globals.warn = function(...)
	local parts = {}
	for index = 1, select("#", ...) do
		table.insert(parts, tostring((select(index, ...))))
	end
	table.insert(roblox.warnings, table.concat(parts, " "))
end

-- Signals, which run each callback in a thread of its own like the engine

local RBXSignal = {}
RBXSignal.__index = RBXSignal
local RBXConnection = {}
RBXConnection.__index = RBXConnection

local function new_signal()
	return setmetatable({ _entries = {} }, RBXSignal)
end

function RBXConnection:Disconnect()
	self.Connected = false
	local index = table.find(self._signal._entries, self)
	if index then
		table.remove(self._signal._entries, index)
	end
end

function RBXSignal:Connect(callback)
	local connection = setmetatable({ Connected = true, _signal = self, _callback = callback }, RBXConnection)
	table.insert(self._entries, connection)
	return connection
end

function RBXSignal:Once(callback)
	local connection
	connection = self:Connect(function(...)
		connection:Disconnect()
		callback(...)
	end)
	return connection
end

function RBXSignal:Wait()
	local thread = coroutine.running()
	self:Once(function(...)
		resume(thread, ...)
	end)
	return coroutine.yield()
end

function RBXSignal:Fire(...)
	for _, connection in table.clone(self._entries) do
		if connection.Connected then
			spawn(connection._callback, ...)
		end
	end
end

roblox.signal = new_signal

-- Enums, made the first time they are read, equal by identity

local EnumItem = {}
EnumItem.__tostring = function(self)
	return `Enum.{self.EnumType}.{self.Name}`
end
local enums = {}

globals.Enum = setmetatable({}, {
	__index = function(_, enum_name)
		local items = enums[enum_name]
		if not items then
			items = setmetatable({}, {
				__index = function(self, item_name)
					local item = setmetatable({ Name = item_name, EnumType = enum_name, Value = 200 }, EnumItem)
					rawset(self, item_name, item)
					return item
				end,
			})
			enums[enum_name] = items
		end
		return items
	end,
})

-- Datatypes. Vector3 is the native vector

local Vector2 = {}
local Vector2Meta = {}
Vector2Meta.__index = function(self, key)
	if key == "Magnitude" then
		return math.sqrt(self.X ^ 2 + self.Y ^ 2)
	end
	return nil
end
function Vector2.new(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, Vector2Meta)
end
Vector2Meta.__add = function(a, b)
	return Vector2.new(a.X + b.X, a.Y + b.Y)
end
Vector2Meta.__sub = function(a, b)
	return Vector2.new(a.X - b.X, a.Y - b.Y)
end
Vector2Meta.__mul = function(a, b)
	return Vector2.new(a.X * b, a.Y * b)
end
Vector2Meta.__div = function(a, b)
	return Vector2.new(a.X / b, a.Y / b)
end
Vector2Meta.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
Vector2.zero = Vector2.new()

local UDimMeta = {}
UDimMeta.__eq = function(a, b)
	return a.Scale == b.Scale and a.Offset == b.Offset
end
local function udim(scale, offset)
	return setmetatable({ Scale = scale or 0, Offset = offset or 0 }, UDimMeta)
end
local UDim2Meta = {}
UDim2Meta.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
local function udim2(x_scale, x_offset, y_scale, y_offset)
	return setmetatable({ X = udim(x_scale, x_offset), Y = udim(y_scale, y_offset) }, UDim2Meta)
end

local CFrame = {}
local CFrameMeta = {}

-- a position and the right, up and back vectors of the rotation
local function make(position, x, y, z)
	return setmetatable({ _p = position, _x = x, _y = y, _z = z }, CFrameMeta)
end

local function rotate(self, v)
	return self._x * v.x + self._y * v.y + self._z * v.z
end

local X, Y, Z = vector.create(1, 0, 0), vector.create(0, 1, 0), vector.create(0, 0, 1)

function CFrame.new(x, y, z)
	local position = if type(x) == "number" then vector.create(x, y, z) else x or vector.zero
	return make(position, X, Y, Z)
end

-- rotates around X, then Y, then Z, like Roblox
function CFrame.Angles(rx, ry, rz)
	local cx, sx = math.cos(rx), math.sin(rx)
	local cy, sy = math.cos(ry), math.sin(ry)
	local cz, sz = math.cos(rz), math.sin(rz)
	local around_x = make(vector.zero, X, vector.create(0, cx, sx), vector.create(0, -sx, cx))
	local around_y = make(vector.zero, vector.create(cy, 0, -sy), Y, vector.create(sy, 0, cy))
	local around_z = make(vector.zero, vector.create(cz, sz, 0), vector.create(-sz, cz, 0), Z)
	return around_x * around_y * around_z
end

function CFrame.VectorToWorldSpace(self, v)
	return rotate(self, v)
end

function CFrame.VectorToObjectSpace(self, v)
	return vector.create(vector.dot(v, self._x), vector.dot(v, self._y), vector.dot(v, self._z))
end

function CFrame.PointToWorldSpace(self, point)
	return self._p + rotate(self, point)
end

function CFrame.PointToObjectSpace(self, point)
	return CFrame.VectorToObjectSpace(self, point - self._p)
end

function CFrame.Inverse(self)
	local x, y, z = self._x, self._y, self._z
	local inverse = make(vector.zero, vector.create(x.x, y.x, z.x), vector.create(x.y, y.y, z.y), vector.create(x.z, y.z, z.z))
	inverse._p = -rotate(inverse, self._p)
	return inverse
end

function CFrame.ToObjectSpace(self, other)
	return self:Inverse() * other
end

-- moves the position and takes the rotation of the goal, enough for a test
function CFrame.Lerp(self, goal, alpha)
	return make(self._p + (goal._p - self._p) * alpha, goal._x, goal._y, goal._z)
end

function CFrameMeta.__index(self, key)
	if key == "Position" then
		return self._p
	elseif key == "Rotation" then
		return make(vector.zero, self._x, self._y, self._z)
	elseif key == "RightVector" or key == "XVector" then
		return self._x
	elseif key == "UpVector" or key == "YVector" then
		return self._y
	elseif key == "ZVector" then
		return self._z
	elseif key == "LookVector" then
		return -self._z
	end
	return CFrame[key]
end

function CFrameMeta.__mul(self, other)
	if type(other) == "vector" then
		return self._p + rotate(self, other)
	end
	return make(self._p + rotate(self, other._p), rotate(self, other._x), rotate(self, other._y), rotate(self, other._z))
end

function CFrameMeta.__add(self, offset)
	return make(self._p + offset, self._x, self._y, self._z)
end

function CFrameMeta.__eq(a, b)
	return a._p == b._p and a._x == b._x and a._y == b._y and a._z == b._z
end

CFrame.identity = CFrame.new()

globals.Vector3 = { new = vector.create, zero = vector.zero, one = vector.one, yAxis = Y }
globals.Vector2 = Vector2
globals.UDim = { new = udim }
globals.UDim2 = {
	new = udim2,
	fromScale = function(x, y)
		return udim2(x, 0, y, 0)
	end,
	fromOffset = function(x, y)
		return udim2(0, x, 0, y)
	end,
}
globals.CFrame = CFrame
globals.Color3 = {
	new = function(r, g, b)
		return { R = r, G = g, B = b }
	end,
	fromRGB = function(r, g, b)
		return { R = r / 255, G = g / 255, B = b / 255 }
	end,
}

-- Instances

local ANCESTORS = {
	Part = { "BasePart", "PVInstance" },
	MeshPart = { "BasePart", "PVInstance" },
	Model = { "PVInstance" },
	Frame = { "GuiObject" },
	ImageButton = { "GuiObject", "GuiButton" },
	TextButton = { "GuiObject", "GuiButton" },
	TextLabel = { "GuiObject" },
	ScrollingFrame = { "GuiObject" },
}
local SIGNALS = {
	GuiObject = { "InputBegan", "InputChanged", "InputEnded" },
	RemoteEvent = { "OnServerEvent", "OnClientEvent" },
}

local Object = {}
local Methods = {}

local function state_of(object)
	return rawget(object, "_state")
end

local function is_a(class_name, wanted)
	return wanted == "Instance" or wanted == class_name or table.find(ANCESTORS[class_name] or {}, wanted) ~= nil
end

local function new(class_name, props, methods)
	local state = {
		class = class_name,
		props = { Name = class_name },
		methods = methods or {},
		changed = {},
		attributes = {},
		children = {},
		destroyed = false,
	}
	local object = setmetatable({ _state = state }, Object)
	for _, name in { "ChildAdded", "ChildRemoved", "AncestryChanged", "Destroying" } do
		state.props[name] = new_signal()
	end
	for kind, names in SIGNALS do
		if is_a(class_name, kind) then
			for _, name in names do
				state.props[name] = new_signal()
			end
		end
	end
	if is_a(class_name, "BasePart") then
		state.props.Size = vector.one
		state.props.CFrame = CFrame.identity
	end
	for key, value in props or {} do
		object[key] = value
	end
	return object
end

function Object:__index(key)
	local state = state_of(self)
	if key == "ClassName" then
		return state.class
	elseif key == "Position" and is_a(state.class, "BasePart") then
		return state.props.CFrame.Position
	end
	local value = state.props[key]
	if value ~= nil then
		return value
	end
	local method = state.methods[key] or Methods[key]
	if method then
		return method
	end
	for _, child in state.children do
		if child.Name == key then
			return child
		end
	end
	return nil
end

function Object:__newindex(key, value)
	local state = state_of(self)
	local old = state.props[key]
	if key == "Parent" and old ~= value then
		if old then
			local siblings = state_of(old).children
			table.remove(siblings, table.find(siblings, self))
		end
		state.props.Parent = value
		if old then
			old.ChildRemoved:Fire(self)
		end
		if value then
			table.insert(state_of(value).children, self)
			value.ChildAdded:Fire(self)
		end
		self.AncestryChanged:Fire(self, value)
	end
	state.props[key] = value
	if old ~= value and state.changed[key] then
		state.changed[key]:Fire()
	end
end

function Object:__tostring()
	return state_of(self).props.Name
end

function Methods:GetPropertyChangedSignal(name)
	local changed = state_of(self).changed
	changed[name] = changed[name] or new_signal()
	return changed[name]
end

function Methods:IsA(class_name)
	return is_a(state_of(self).class, class_name)
end

function Methods:GetChildren()
	return table.clone(state_of(self).children)
end

function Methods:GetDescendants()
	local list = {}
	for _, child in state_of(self).children do
		table.insert(list, child)
		for _, inner in child:GetDescendants() do
			table.insert(list, inner)
		end
	end
	return list
end

function Methods:FindFirstChild(name)
	for _, child in state_of(self).children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

function Methods:WaitForChild(name)
	while not self:FindFirstChild(name) do
		self.ChildAdded:Wait()
	end
	return self:FindFirstChild(name)
end

function Methods:FindFirstAncestorWhichIsA(class_name)
	local parent = self.Parent
	while parent and not parent:IsA(class_name) do
		parent = parent.Parent
	end
	return parent
end

function Methods:IsDescendantOf(other)
	local parent = self.Parent
	while parent do
		if parent == other then
			return true
		end
		parent = parent.Parent
	end
	return false
end

function Methods:GetFullName()
	return if self.Parent then `{self.Parent:GetFullName()}.{self.Name}` else self.Name
end

function Methods:SetAttribute(name, value)
	state_of(self).attributes[name] = value
end

function Methods:GetAttribute(name)
	return state_of(self).attributes[name]
end

function Methods:Destroy()
	local state = state_of(self)
	if state.destroyed then
		return
	end
	state.destroyed = true
	self.Destroying:Fire()
	self.Parent = nil
	for _, child in self:GetChildren() do
		child:Destroy()
	end
end

function Methods:Clone()
	local state = state_of(self)
	local copy = new(state.class, nil, state.methods)
	for key, value in state.props do
		if key ~= "Parent" and getmetatable(value) ~= RBXSignal then
			state_of(copy).props[key] = value
		end
	end
	state_of(copy).attributes = table.clone(state.attributes)
	for _, child in state.children do
		child:Clone().Parent = copy
	end
	return copy
end

-- a part is its own box, and a model is the box of its part named Root
function Methods:GetPivot()
	return if self:IsA("BasePart") then self.CFrame else self:FindFirstChild("Root").CFrame
end

function Methods:PivotTo(cframe)
	local part = if self:IsA("BasePart") then self else self:FindFirstChild("Root")
	part.CFrame = cframe
end

function Methods:GetBoundingBox()
	local root = self:FindFirstChild("Root")
	return root.CFrame, root.Size
end

roblox.new = new
globals.Instance = {
	new = function(class_name, parent)
		local object = new(class_name)
		if parent then
			object.Parent = parent
		end
		return object
	end,
}

local builtin_typeof = typeof
local TYPES = {
	[Object] = "Instance",
	[CFrameMeta] = "CFrame",
	[Vector2Meta] = "Vector2",
	[UDim2Meta] = "UDim2",
	[RBXSignal] = "RBXScriptSignal",
	[RBXConnection] = "RBXScriptConnection",
	[EnumItem] = "EnumItem",
}
globals.typeof = function(value)
	if type(value) == "vector" then
		return "Vector3"
	end
	return (type(value) == "table" and TYPES[getmetatable(value)]) or builtin_typeof(value)
end

-- Services

local services = {}
local side = "server"

-- adds a service, with its properties and its methods, and returns it
function roblox.service(name, props, methods)
	services[name] = new(name, props, methods)
	return services[name]
end

-- "server" or "client"
function roblox.set_side(value)
	side = value
end

roblox.service("RunService", {
	Heartbeat = new_signal(),
	PreRender = new_signal(),
}, {
	IsServer = function()
		return side == "server"
	end,
	IsClient = function()
		return side == "client"
	end,
	IsStudio = function()
		return true
	end,
})
roblox.service("ReplicatedStorage")

local user_ids = 0
local Players = roblox.service("Players", { PlayerAdded = new_signal(), PlayerRemoving = new_signal() }, {
	GetPlayers = function(self)
		return self:GetChildren()
	end,
	GetPlayerByUserId = function(self, user_id)
		for _, player in self:GetChildren() do
			if player.UserId == user_id then
				return player
			end
		end
		return nil
	end,
})
roblox.Players = Players

-- a player who joins the server. the User of a player is their UserId here
function roblox.join(name, props, methods)
	user_ids += 1
	local player = new("Player", { Name = name or `Player{user_ids}`, UserId = user_ids, User = user_ids }, methods)
	for key, value in props or {} do
		player[key] = value
	end
	player.Parent = Players
	Players.PlayerAdded:Fire(player)
	return player
end

-- a player who leaves, firing PlayerRemoving first like the engine
function roblox.leave(player)
	Players.PlayerRemoving:Fire(player)
	player.Parent = nil
end

globals.workspace = new("Workspace")
globals.game = {
	JobId = "job",
	PlaceId = 1,
	PrivateServerId = "",
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
	BindToClose = function() end,
	-- Void destroys the instances it holds with it
	Destroy = Methods.Destroy,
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

-- the message `callback` threw, without the position `error` puts in front
function roblox.throws(callback)
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	local message = tostring(err)
	return string.match(message, "^[^\n]-:%d+: (.*)$") or message
end

-- why a future was rejected, or nil when it resolved
function roblox.rejection(future)
	local ok, err = pcall(future.await, future)
	return if ok then nil else tostring(err)
end

return roblox

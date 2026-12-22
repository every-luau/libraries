--!nonstrict
-- Minimal stand-in for the Roblox engine Ghost and its dependencies use, since
-- lest's native backend has none: an instance tree with ChildAdded and
-- ChildRemoved, Players, workspace and deferred tasks.
--
-- RunService says both server and client, so one process runs both sides, but
-- they do not share their instances. `roblox.player` is the player the server
-- sees and `Players.LocalPlayer` is the same one on the client, each with a
-- PlayerGui of its own. `replicate` copies what changed from the first to the
-- second, in the order it was added, and never sends a Camera, as Roblox was seen
-- to do in Studio. `replicate(n)` sends n instances only, to stop in the middle
-- of one that is large.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

-- Tasks

local deferred = {}

-- starts or resumes a thread at once, throwing what it throws
local function spawn(callback, ...)
	local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
	local ok, message = coroutine.resume(thread, ...)
	if not ok then
		error(debug.traceback(thread, tostring(message)), 0)
	end
	return thread
end

-- keeps `callback` for the next flush
local function defer(callback, ...)
	table.insert(deferred, { callback = callback, args = table.pack(...) })
end

-- runs what was deferred, like the end of a frame
local function flush()
	while #deferred > 0 do
		local entry = table.remove(deferred, 1)
		spawn(entry.callback, table.unpack(entry.args, 1, entry.args.n))
	end
end

-- Signals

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
		Disconnect = function()
			local index = table.find(signal._callbacks, entry)
			if index then
				table.remove(signal._callbacks, index)
			end
		end,
	}
end

function Signal:Once(callback)
	local connection
	connection = self:Connect(function(...)
		connection.Disconnect()
		callback(...)
	end)
	return connection
end

function Signal:Fire(...)
	for _, entry in table.clone(self._callbacks) do
		spawn(entry.callback, ...)
	end
end

-- Instances

local Object = {}

-- counts every instance parented, so replicate can send them in that order
local added = 0

Object.__index = function(self, key)
	if key == "Parent" then
		return rawget(self, "_parent")
	end
	return Object[key]
end

Object.__newindex = function(self, key, value)
	if key ~= "Parent" then
		rawset(self, key, value)
		return
	end

	if self._destroyed then
		error(`The Parent property of {self.Name} is locked`, 0)
	end
	local old = self._parent
	if old == value then
		return
	end
	if old then
		table.remove(old._children, table.find(old._children, self))
	end
	rawset(self, "_parent", value)
	added += 1
	rawset(self, "_order", added)
	if old then
		old.ChildRemoved:Fire(self)
	end
	if value then
		table.insert(value._children, self)
		value.ChildAdded:Fire(self)
	end
	self.AncestryChanged:Fire(self, value)
end

Object.__tostring = function(self)
	return self.Name
end

local function new(class_name, name, parent)
	local object = setmetatable({
		ClassName = class_name,
		Name = name or class_name,
		ChildAdded = new_signal(),
		ChildRemoved = new_signal(),
		AncestryChanged = new_signal(),
		Destroying = new_signal(),
		_children = {},
		_order = 0,
		_destroyed = false,
	}, Object)
	if parent then
		object.Parent = parent
	end
	return object
end

function Object:IsA(class_name)
	return self.ClassName == class_name
end

function Object:GetChildren()
	return table.clone(self._children)
end

function Object:GetDescendants()
	local list = {}
	for _, child in self._children do
		table.insert(list, child)
		for _, descendant in child:GetDescendants() do
			table.insert(list, descendant)
		end
	end
	return list
end

function Object:FindFirstChild(name)
	for _, child in self._children do
		if child.Name == name then
			return child
		end
	end
	return nil
end

function Object:WaitForChild(name)
	return assert(self:FindFirstChild(name), `roblox stand-in: no {name} to wait for`)
end

function Object:Destroy()
	if not self._destroyed then
		self.Destroying:Fire()
		self.Parent = nil
		rawset(self, "_destroyed", true)
		for _, child in self:GetChildren() do
			child:Destroy()
		end
	end
end

-- Services

local Players = new("Players")
local workspace = new("Workspace")
local client_workspace = new("Workspace")
workspace.StreamingEnabled = false

-- what Ghost warned, newest last
local warnings = {}

-- the player as the server sees it, and as their client does
local player = new("Player", "Alice", Players)
player.UserId = 1
local server_gui = new("PlayerGui", "PlayerGui", player)

local local_player = new("Player", "Alice")
local_player.UserId = 1
local client_gui = new("PlayerGui", "PlayerGui", local_player)
Players.LocalPlayer = local_player

function Players:GetPlayerByUserId(user_id)
	return if user_id == player.UserId and player.Parent == Players then player else nil
end

local side = { server = true, client = true }

local services = {
	Players = Players,
	RunService = {
		IsServer = function()
			return side.server
		end,
		IsClient = function()
			return side.client
		end,
	},
}

-- Replication

-- the client copy of each server instance that was sent
local copies = { [server_gui] = client_gui, [workspace] = client_workspace }

-- whether the server still has `object` somewhere this client receives
local function is_sent(object)
	local ancestor = object
	while ancestor do
		if ancestor.ClassName == "Camera" then
			return false
		elseif ancestor == server_gui or ancestor == workspace then
			return true
		end
		ancestor = ancestor.Parent
	end
	return false
end

-- when `object` was sent: an instance goes with its descendants, so it is the last
-- time it or one of its ancestors was parented
local function get_order(object)
	local order = 0
	while object ~= server_gui and object ~= workspace do
		order = math.max(order, object._order)
		object = object.Parent
	end
	return order
end

-- removals first, then new instances and moves in the order they happened,
-- `limit` of them at most
local function replicate(limit)
	-- taken out of a parent that may be destroyed below, as Roblox moves an
	-- instance before it removes the old parent
	for object, copy in copies do
		if is_sent(object) and copy._server_parent and copy._server_parent ~= object.Parent then
			copy.Parent = nil
		end
	end
	for object, copy in table.clone(copies) do
		if not is_sent(object) then
			copies[object] = nil
			copy:Destroy()
		end
	end

	local list = {}
	for _, root in { server_gui, workspace } do
		for _, object in root:GetDescendants() do
			if is_sent(object) and (copies[object] == nil or copies[object]._server_parent ~= object.Parent) then
				table.insert(list, object)
			end
		end
	end
	local ranks = {}
	for index, object in list do
		ranks[object] = { order = get_order(object), index = index }
	end
	table.sort(list, function(a, b)
		local left, right = ranks[a], ranks[b]
		if left.order ~= right.order then
			return left.order < right.order
		end
		return left.index < right.index
	end)

	for index, object in list do
		if limit and index > limit then
			return
		end
		local copy = copies[object] or new(object.ClassName, object.Name)
		copies[object] = copy
		rawset(copy, "_server_parent", object.Parent)
		copy.Parent = copies[object.Parent]
	end
end

-- Globals

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return assert(services[name], `roblox stand-in: no service {name}`)
	end,
}
globals.workspace = workspace
globals.warn = function(message)
	table.insert(warnings, message)
end
globals.task = {
	spawn = spawn,
	defer = defer,
	cancel = function() end,
	delay = function()
		error("roblox stand-in: no task.delay")
	end,
	wait = function()
		error("roblox stand-in: no task.wait")
	end,
}
globals.Instance = { new = new }

local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" and getmetatable(value) == Object then
		return "Instance"
	end
	return builtin_typeof(value)
end

local parent = setmetatable({}, {
	__index = function(_, name: string)
		return `../../{name}/src`
	end,
}) :: any
parent.Parent = parent
globals.script = { Parent = parent }

return {
	new = new,
	player = player,
	workspace = workspace,
	client_workspace = client_workspace,
	server_gui = server_gui,
	client_gui = client_gui,
	flush = flush,
	replicate = replicate,
	warnings = warnings,
	-- the end of a server frame, then what it sends
	step = function()
		flush()
		replicate()
	end,
	-- the client copy of a server instance, or nil when it was not sent
	copy_of = function(object)
		return copies[object]
	end,
	-- "server", "client" or "both"
	set_side = function(value)
		side.server = value ~= "client"
		side.client = value ~= "server"
	end,
}

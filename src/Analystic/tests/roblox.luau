--!nonstrict
-- Minimal stand-in for the Roblox engine Analystic and its dependencies use,
-- since lest's native backend has none: an AnalyticsService that keeps what it
-- gets, Players with the User datatype, RunService, HttpService, Enum, task, a
-- RemoteEvent in ReplicatedStorage and a ScrollingFrame.
--
-- the server and a client share one process: `FireServer` reaches the server
-- handlers at once, from `Players.LocalPlayer`.
--
-- `script.Parent.Name` resolves to the path of the `Name` library next to this
-- one, the same way package managers put dependencies next to each other.

local is_server = true

local function signal()
	local listeners = {}
	local self = {}

	function self:Connect(listener)
		listeners[listener] = true
		return {
			Disconnect = function()
				listeners[listener] = nil
			end,
		}
	end

	function self:fire(...)
		for listener in table.clone(listeners) do
			listener(...)
		end
	end

	return self
end

-- User

local User = {}
User.__index = User

function User.__eq(a, b)
	return a.Id == b.Id
end

function User:ToString()
	return `U1.{self.Id}`
end

-- Players

local PlayerRemoving = signal()
local Players = { PlayerRemoving = PlayerRemoving, LocalPlayer = nil }

local Player = {}

function Player:__index(key)
	if key == "User" then
		return setmetatable({ Id = 1_000_000_000_000 + rawget(self, "UserId") }, User)
	end
	return Player[key]
end

function Player:IsA(class_name)
	return class_name == "Player"
end

local players = {}

function Players:GetPlayerByUserId(user)
	local id = if getmetatable(user) == User then user.Id - 1_000_000_000_000 else user
	return players[id]
end

local function join(user_id)
	local player = setmetatable({ UserId = user_id, Name = `Player{user_id}`, Parent = Players }, Player)
	players[user_id] = player
	return player
end

local function leave(player)
	PlayerRemoving:fire(player)
	players[player.UserId] = nil
	player.Parent = nil
end

-- AnalyticsService

local sent = {}
local AnalyticsService = {}

for _, method in { "LogEconomyEvent", "LogCustomEvent", "LogOnboardingFunnelStepEvent", "LogFunnelStepEvent", "LogJourneyEvent" } do
	AnalyticsService[method] = function(_, player, ...)
		table.insert(sent, { method = method, player = player, args = table.pack(...) })
	end
end

-- HttpService

local guids = 0
local HttpService = {}
function HttpService:GenerateGUID()
	guids += 1
	return `guid-{guids}`
end

-- Instances

local ReplicatedStorage = { _children = {} }

function ReplicatedStorage:WaitForChild(name)
	return assert(self._children[name], `{name} is not in ReplicatedStorage`)
end

local remotes = {}

local function remote_event()
	local handlers = {}
	local self = { Name = "RemoteEvent" }
	self.OnServerEvent = {
		Connect = function(_, handler)
			table.insert(handlers, handler)
		end,
	}
	function self:FireServer(...)
		table.insert(remotes, table.pack(...))
		for _, handler in handlers do
			handler(Players.LocalPlayer, ...)
		end
	end
	-- a message as a cheater would send it, from any player
	function self:fire_as(player, ...)
		for _, handler in handlers do
			handler(player, ...)
		end
	end
	return setmetatable(self, {
		__newindex = function(t, key, value)
			if key == "Parent" then
				value._children[t.Name] = t
			end
			rawset(t, key, value)
		end,
	})
end

-- a ScrollingFrame with a canvas of `canvas` pixels in a window of `window`, down its height
local function scrolling_frame(canvas, window)
	local changed = {}
	local frame = {
		AbsoluteCanvasSize = { X = 0, Y = canvas },
		AbsoluteWindowSize = { X = 0, Y = window },
		CanvasPosition = { X = 0, Y = 0 },
		ScrollingDirection = "Y",
	}
	function frame:IsA(class_name)
		return class_name == "ScrollingFrame"
	end
	function frame:GetPropertyChangedSignal()
		return {
			Connect = function(_, callback)
				table.insert(changed, callback)
				return {
					Disconnect = function()
						table.clear(changed)
					end,
				}
			end,
		}
	end
	function frame:scroll_to(y)
		self.CanvasPosition = { X = 0, Y = y }
		for _, callback in table.clone(changed) do
			callback()
		end
	end
	function frame:listeners()
		return #changed
	end
	return frame
end

local services = {
	ReplicatedStorage = ReplicatedStorage,
	AnalyticsService = AnalyticsService,
	Players = Players,
	HttpService = HttpService,
	RunService = {
		IsServer = function()
			return is_server
		end,
		IsClient = function()
			return not is_server
		end,
	},
}

local close_callbacks = {}
local delayed = {}

local globals = _G :: any
globals.game = {
	GetService = function(_, name)
		return assert(services[name], `no stand-in for {name}`)
	end,
	BindToClose = function(_, callback)
		table.insert(close_callbacks, callback)
	end,
}
globals.Instance = {
	new = function(class_name)
		assert(class_name == "RemoteEvent", `no stand-in for {class_name}`)
		return remote_event()
	end,
}
globals.Enum = {
	ScrollingDirection = { X = "X", Y = "Y", XY = "XY" },
	AnalyticsEconomyFlowType = {
		Source = "Source",
		Sink = "Sink",
	},
}
globals.task = {
	spawn = function(callback, ...)
		local thread = if type(callback) == "thread" then callback else coroutine.create(callback)
		local ok, message = coroutine.resume(thread, ...)
		if not ok then
			error(message, 0)
		end
		return thread
	end,
	delay = function(seconds, callback)
		table.insert(delayed, { seconds = seconds, callback = callback })
	end,
	wait = function()
		return 0
	end,
}
local builtin_typeof = typeof
globals.typeof = function(value)
	if type(value) == "table" then
		local meta = getmetatable(value)
		if meta == Player or (rawget(value, "IsA") ~= nil) then
			return "Instance"
		elseif meta == User then
			return "User"
		end
	end
	return builtin_typeof(value)
end
local parent = setmetatable({}, {
	__index = function(_, name: string)
		return `../../{name}/src`
	end,
})
rawset(parent, "Parent", parent)
globals.script = { Parent = parent }

return {
	join = join,
	leave = leave,
	-- what AnalyticsService got since the last call, and forgets it
	take = function()
		local list = sent
		sent = {}
		return list
	end,
	-- runs the task.delay callbacks waiting
	run_delays = function()
		local list = delayed
		delayed = {}
		for _, entry in list do
			entry.callback()
		end
		return #list
	end,
	close = function()
		for _, callback in close_callbacks do
			callback()
		end
	end,
	set_server = function(value: boolean)
		is_server = value
	end,
	set_local_player = function(player)
		Players.LocalPlayer = player
	end,
	remote = function()
		return ReplicatedStorage._children.Analystic
	end,
	-- what clients sent since the last call, and forgets it
	take_remotes = function()
		local list = remotes
		remotes = {}
		return list
	end,
	scrolling_frame = scrolling_frame,
}

--[=[
	@class PlayerProgress

	how far a player got in something before they stopped: a shop scrolled to
	40%, a video watched to 75%, a level crossed to 60%

	the client reports the share it reached, from 0 to 1, as often as it wants. the
	server keeps the furthest one, and logs it once when the view ends, at
	[PlayerProgress:finish] or when the player leaves: a custom event whose
	value is the percent, with a `Reached` field in steps of 10%, so the dashboard
	shows the average and how many players stopped at each step

	```lua
	-- a module both sides require
	local ShopScroll = Analystic.progress("ShopScroll")

	-- client: follows the scroll while the shop is open
	local following = ShopScroll:follow(shop.ScrollingFrame)
	closeButton.Activated:Connect(function()
		following:disconnect() -- the view ended: the server logs the furthest point
	end)
	```

	:::info
	the client says how far it got, so a cheater can send any share. it only
	changes analytics: the server takes numbers from 0 to 1 and nothing else
	:::
]=]

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Parent.Connection)

const core = require("./core")

export type Person = core.Person
export type Connection = Connection.Connection

export type PlayerProgress = setmetatable<{
	_name: string,
	_step: number,
	_used: boolean,
	_reached: { [Player]: number },
	_local: number?,
	_sent: number?,
	_scheduled: boolean,
	get_name: (self: PlayerProgress) -> string,
	set_step: (self: PlayerProgress, percent: number) -> PlayerProgress,
	report: (self: PlayerProgress, player_or_share: Person | number, share: number?) -> (),
	finish: (self: PlayerProgress, player: Person?) -> (),
	follow: (self: PlayerProgress, frame: ScrollingFrame) -> Connection,
}, { __index: PlayerProgress, __tostring: (self: PlayerProgress) -> string }>

const PlayerProgress = {}
PlayerProgress.__index = PlayerProgress

const REMOTE_NAME = "Analystic"
const SEND_EVERY = 0.25
const MAX_PER_SECOND = 20

const progresses: { [string]: PlayerProgress } = {}
local remote: RemoteEvent? = nil
const budget: { [Player]: { at: number, count: number } } = {}

const function is_share(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value <= 1
end

const function send(self: PlayerProgress, player: Player)
	const share = self._reached[player]
	if share == nil then
		return
	end

	self._reached[player] = nil

	const percent = math.floor(share * 100 + 0.5)
	const reached = math.floor(percent / self._step) * self._step
	core.send("LogCustomEvent", player, self._name, percent, { CustomField01 = `Reached - {reached}%` })
end

const function reach(self: PlayerProgress, player: Player, share: number)
	self._used = true
	const current = self._reached[player]

	if current == nil or share > current then
		self._reached[player] = share
	end
end

const function listen()
	const created = Instance.new("RemoteEvent")
	created.Name = REMOTE_NAME
	created.OnServerEvent:Connect(function(player: Player, name: any, share: any, finished: any)
		const now = os.clock()
		local spent = budget[player]

		if not spent or now - spent.at >= 1 then
			spent = { at = now, count = 0 }
			budget[player] = spent
		end

		spent.count += 1

		if spent.count > MAX_PER_SECOND then
			return
		end

		if type(name) ~= "string" then
			return
		end

		const self = progresses[name]
		if not self then
			return
		end

		if share ~= nil and is_share(share) then
			reach(self, player, share)
		end

		if finished == true then
			send(self, player)
		end
	end)

	created.Parent = ReplicatedStorage
	remote = created
end

const function client_remote(): RemoteEvent
	if not remote then
		remote = ReplicatedStorage:WaitForChild(REMOTE_NAME) :: RemoteEvent
	end

	return remote :: RemoteEvent
end

const function push(self: PlayerProgress, finished: boolean)
	const share = self._local
	const fresh = share ~= nil and share ~= self._sent

	if not fresh and not finished then
		return
	end

	self._sent = share

	if finished then
		self._local = nil
		self._sent = nil
	end

	task.spawn(function()
		client_remote():FireServer(self._name, if fresh then share else nil, finished)
	end)
end

const progress = {}

function progress.new(name: string): PlayerProgress
	core.claim("event", name, "Analystic.progress", 3)

	if RunService:IsServer() and not remote then
		listen()
	end

	const self: PlayerProgress = setmetatable({
		_name = name,
		_step = 10,
		_used = false,
		_reached = {},
		_local = nil,
		_sent = nil,
		_scheduled = false,
	}, PlayerProgress) :: any

	progresses[name] = self
	return self
end

function progress.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == PlayerProgress
end

function progress.forget(player: Player)
	for _, self in progresses do
		send(self, player)
	end

	budget[player] = nil
end

function progress.flush()
	for _, self in progresses do
		for player in self._reached do
			send(self, player)
		end
	end
end

--[=[
	@within PlayerProgress
	@method get_name
	@return string

	returns the name of the event, as the dashboard shows it
]=]
function PlayerProgress.get_name(self: PlayerProgress): string
	return self._name
end

--[=[
	@within PlayerProgress
	@method set_step
	@param percent number -- the size of a step of the `Reached` field, 10 by default
	@return PlayerProgress
	@error "set_step comes before the first report" -- the progress reported already

	sets the steps the dashboard splits players by: with 25, a player who
	stopped at 60% counts in `Reached - 50%`. the value of the event stays the
	exact percent
]=]
function PlayerProgress.set_step(self: PlayerProgress, percent: number): PlayerProgress
	if self._used then
		error(`set_step comes before the first report of "{self._name}", so every view has the same steps`, 2)
	end

	if type(percent) ~= "number" or percent < 1 or percent > 100 or percent % 1 ~= 0 then
		error(`PlayerProgress:set_step needs a whole percent from 1 to 100, got {percent}`, 2)
	end

	self._step = percent
	return self
end

--[=[
	@within PlayerProgress
	@method report
	@param player_or_share Person | number -- on the server the player, on a client the share
	@param share number? -- on the server, the share
	@error "needs a share from 0 to 1" -- the share is not a number from 0 to 1

	says how far the player got, from 0 to 1: 0.4 is 40%. only the furthest
	share of the view counts, so call it as often as it changes. a client calls
	it with the share alone and the server hears it within a quarter second

	```lua
	-- client
	ShopScroll:report(0.4)

	-- server
	LevelProgress:report(player, distance / length)
	```
]=]
function PlayerProgress.report(self: PlayerProgress, player_or_share: Person | number, share: number?)
	if RunService:IsServer() then
		const player = core.player(player_or_share, "PlayerProgress:report", 2)

		if not is_share(share) then
			error(`PlayerProgress:report needs a share from 0 to 1, got {share}`, 2)
		end

		reach(self, player, share :: number)
		return
	end

	const value = player_or_share
	if not is_share(value) then
		error(`PlayerProgress:report needs a share from 0 to 1, got {value}`, 2)
	end

	self._used = true

	if self._local == nil or (value :: number) > self._local then
		self._local = value :: number
	end

	if not self._scheduled then
		self._scheduled = true
		task.delay(SEND_EVERY, function()
			self._scheduled = false
			push(self, false)
		end)
	end
end

--[=[
	@within PlayerProgress
	@method finish
	@param player Person? -- on the server, the player whose view ended
	@error "needs the player" -- called on the server without a player

	ends the view and logs the furthest share it reached. nothing is logged for
	a view with no report. a player who leaves ends their views

	```lua
	-- client, when the shop closes
	ShopScroll:finish()
	```
]=]
function PlayerProgress.finish(self: PlayerProgress, player: Person?)
	if RunService:IsServer() then
		if player == nil then
			error("PlayerProgress:finish needs the player on the server, a client calls it with nothing", 2)
		end

		send(self, core.player(player, "PlayerProgress:finish", 2))
		return
	end

	push(self, true)
end

--[=[
	@within PlayerProgress
	@method follow
	@param frame ScrollingFrame
	@return Connection
	@client
	@error "follow is for clients" -- called on the server

	reports how far `frame` is scrolled each time it moves, down its height,
	or across its width when it scrolls sideways. disconnecting ends the view,
	like [PlayerProgress:finish]

	```lua
	local following = ShopScroll:follow(shop.Items)
	shop.Close.Activated:Connect(function()
		following:disconnect()
	end)
	```
]=]
function PlayerProgress.follow(self: PlayerProgress, frame: ScrollingFrame): Connection
	if RunService:IsServer() then
		error("follow is for clients, the server has no scrolling frame to read", 2)
	end

	if typeof(frame) ~= "Instance" or not frame:IsA("ScrollingFrame") then
		error(`PlayerProgress:follow needs a ScrollingFrame, got {typeof(frame)}`, 2)
	end

	const function measure()
		const canvas = frame.AbsoluteCanvasSize
		const window = frame.AbsoluteWindowSize

		const sideways = frame.ScrollingDirection == Enum.ScrollingDirection.X
		const room = if sideways then canvas.X - window.X else canvas.Y - window.Y

		if room <= 0 then
			PlayerProgress.report(self, 1)
			return
		end

		const position = if sideways then frame.CanvasPosition.X else frame.CanvasPosition.Y
		PlayerProgress.report(self, math.clamp(position / room, 0, 1))
	end

	measure()
	const moved = frame:GetPropertyChangedSignal("CanvasPosition"):Connect(measure)

	return Connection.new(function()
		moved:Disconnect()
		push(self, true)
	end)
end

function PlayerProgress.__tostring(self: PlayerProgress): string
	return `PlayerProgress({self._name})`
end

return progress

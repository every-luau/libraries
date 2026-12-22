--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)
const Signal = require(script.Parent.Parent.Signal)
const Void = require(script.Parent.Parent.Void)

const info = require("./info")
const prompts = require("./prompts")

type Connection = Connection.Connection
type Future<T...> = Future.Future<T...>
type Person = Person.Person
type Signal<T...> = Signal.Signal<T...>
type Void = Void.Void

export type Callback = (player: Player, void: Void) -> ()

export type SubscriptionStatus = {
	is_subscribed: boolean,
	is_renewing: boolean,
}

export type Driver = {
	kind: "pass" | "subscription" | "plus",
	id: any,
	name: string,
	read: (person: any) -> boolean,
	reads_absent: boolean,
	refresh: number?,
	show: (player: Player) -> (),
}

export type Ownership = {
	changed: Signal<Player, boolean>,
	is_owned: (self: Ownership, player: Person?) -> Future<boolean>,
	find_owned: (self: Ownership, player: Player?) -> boolean?,
	observe: (self: Ownership, callback: Callback) -> Connection,
	prompt: (self: Ownership, player: Player?) -> Future<boolean>,
	prompt_cancel: (self: Ownership, player: Player?) -> (),
	get_status: (self: Ownership, player: Player) -> Future<SubscriptionStatus>,
	get_info: (self: Ownership) -> Future<info.TransactionInfo>,
	get_id: (self: Ownership) -> any,
}

type Watcher = { callback: Callback, voids: { [Player]: Void } }

export type Self = {
	changed: Signal<Player, boolean>,
	_known: Signal<Player, boolean>,
	_driver: Driver,
	_states: { [Player]: boolean },
	_watchers: { [Watcher]: boolean },
	_prompts: prompts.Prompts,
}

const FIRST_PAUSE = 2
const LONGEST_PAUSE = 60

const CONFIRM_PAUSES = { 0, 1, 2, 4, 8, 15 }

const Ownership = {}
Ownership.__index = Ownership

--[=[
	@class Ownership

	something a player owns: a pass, a subscription or Roblox Plus, from
	[Transaction.pass], [Transaction.subscription] or [Transaction.plus]

	it follows every player on the server, and its own player on a client. what
	a client reads is for its screen, the server decides with its own copy

	```lua
	local vip = Transaction.pass(123456)

	vip:observe(function(player, void)
		void:add(give_tag(player, "VIP"))
	end)
	```
]=]

--[=[
	@within Ownership
	@prop changed Signal<Player, boolean>
	@readonly

	fires when a player starts or stops owning it while they are in the server,
	with whether they own it. it does not fire for what they owned when they
	joined, [Ownership:observe] covers both
]=]

const function followed(): { Player }
	return if RunService:IsServer() then Players:GetPlayers() else { Players.LocalPlayer }
end

const function pick_player(player: any, said: string): Player
	if player == nil and not RunService:IsServer() then
		return Players.LocalPlayer
	elseif typeof(player) ~= "Instance" or not (player :: any):IsA("Player") then
		error(`[Transaction] {said} needs a Player, got {typeof(player)}`, 3)
	elseif not RunService:IsServer() and player ~= Players.LocalPlayer then
		error(`[Transaction] {said} on a client only works for the local player`, 3)
	end

	return player
end

const function start(self: Self, watcher: Watcher, player: Player)
	if watcher.voids[player] then
		return
	end

	const void = Void.new()
	watcher.voids[player] = void
	task.spawn(watcher.callback, player, void)
end

const function stop(watcher: Watcher, player: Player)
	const void = watcher.voids[player]
	if void then
		watcher.voids[player] = nil
		void:destroy()
	end
end

const function set_state(self: Self, player: Player, owned: boolean)
	if player.Parent ~= Players then
		return
	end

	const old = self._states[player]
	if old == owned then
		return
	end

	self._states[player] = owned
	for watcher in table.clone(self._watchers) do
		if owned then
			start(self, watcher, player)
		else
			stop(watcher, player)
		end
	end

	self._known:fire(player, owned)

	if owned then
		prompts.settle(self._prompts, player, true)
	end

	if old ~= nil then
		self.changed:fire(player, owned)
	end
end

const function learn(self: Self, player: Player)
	local pause = FIRST_PAUSE
	local tries = 0

	while player.Parent == Players and self._states[player] == nil do
		const ok, result = pcall(self._driver.read, player)
		if ok then
			set_state(self, player, result)
			return
		end

		tries += 1

		if tries == 3 then
			warn(`[Transaction] still asking whether {player.Name} owns {self._driver.name}: {result}`)
		end

		task.wait(pause)
		pause = math.min(pause * 2, LONGEST_PAUSE)
	end
end

const function check_again(self: Self, player: Player): boolean
	const ok, result = pcall(self._driver.read, player)
	if ok then
		set_state(self, player, result)
	end

	return self._states[player] == true
end

const function closed(self: Self, player: Player, bought: boolean)
	if bought then
		for _, pause in CONFIRM_PAUSES do
			if pause > 0 then
				task.wait(pause)
			end

			if player.Parent ~= Players or check_again(self, player) then
				return
			end
		end
	end

	prompts.settle(self._prompts, player, self._states[player] == true)
end

--[=[
	@within Ownership
	@method is_owned
	@param player Person? -- the local player by default, on a client
	@return Future<boolean>
	@yields
	@error "is_owned needs a Player"
	@error "is_owned on a client only works for the local player"
	@error "is_owned of a subscription or of Roblox Plus needs a player of this server"

	returns a `Future` of whether `player` owns it. a pass can be asked about
	for someone who is not in the server

	```lua
	if vip:is_owned(player):await() then
		open_door(player)
	end
	```
]=]
function Ownership.is_owned(self: Self, player: Person?): Future<boolean>
	local found: Player

	if player ~= nil and RunService:IsServer() then
		Person.check(player, "[Transaction] is_owned", 2)
		const here = Person.get_player(player :: Person)

		if not here then
			if not self._driver.reads_absent then
				error("[Transaction] is_owned of a subscription or of Roblox Plus needs a player of this server", 2)
			end

			return Future.new(function(pass: (boolean) -> ())
				pass(self._driver.read(player))
			end) :: any
		end

		found = here
	else
		found = pick_player(player, "is_owned")
	end

	const state = self._states[found]
	if state ~= nil then
		return Future.resolve(state) :: any
	end

	return Future.new(function(pass: (boolean) -> (), fail: (any) -> ())
		local answer: Connection, left: RBXScriptConnection
		answer = self._known:connect(function(who: Player, owned: boolean)
			if who == found then
				answer:disconnect()
				left:Disconnect()
				pass(owned)
			end
		end)

		left = Players.PlayerRemoving:Connect(function(who: Player)
			if who == found then
				answer:disconnect()
				left:Disconnect()
				fail(`[Transaction] {found.Name} left before Roblox answered`)
			end
		end)
	end) :: any
end

--[=[
	@within Ownership
	@method find_owned
	@param player Player? -- the local player by default, on a client
	@return boolean?
	@error "find_owned needs a Player"
	@error "find_owned on a client only works for the local player"

	returns whether `player` owns it as far as it knows now, without yielding,
	or nil when Roblox has not answered yet
]=]
function Ownership.find_owned(self: Self, player: Player?): boolean?
	return self._states[pick_player(player, "find_owned")]
end

--[=[
	@within Ownership
	@method observe
	@param callback (player: Player, void: Void) -> ()
	@return Connection
	@error "observe needs a function"

	calls `callback` for each player who owns it, now and later, with a `Void`
	cleaned when they leave or stop owning it. a purchase in the game calls it
	too, so this is all it takes to give a perk

	```lua
	double_coins:observe(function(player, void)
		player:SetAttribute("CoinBoost", 2)
		void:add(function()
			player:SetAttribute("CoinBoost", 1)
		end)
	end)
	```
]=]
function Ownership.observe(self: Self, callback: Callback): Connection
	if type(callback) ~= "function" then
		error(`[Transaction] observe needs a function, got {typeof(callback)}`, 2)
	end

	const watcher: Watcher = { callback = callback, voids = {} }
	self._watchers[watcher] = true

	for player, owned in table.clone(self._states) do
		if owned then
			start(self, watcher, player)
		end
	end

	return Connection.new(function()
		self._watchers[watcher] = nil
		for player in table.clone(watcher.voids) do
			stop(watcher, player)
		end
	end)
end

--[=[
	@within Ownership
	@method prompt
	@param player Player? -- the local player by default, on a client
	@return Future<boolean>
	@yields
	@error "prompt needs a Player"
	@error "prompt on a client only works for the local player"

	asks `player` to buy it, and returns a `Future` of whether they own it once
	the prompt closed. it is true right away, without a prompt, when they own
	it already. a first payment of a subscription can take longer than the
	prompt: the `Future` is then false, and [Ownership.changed] fires once it
	went through

	```lua
	button.Activated:Connect(function()
		if vip:prompt():await() then
			button.Visible = false
		end
	end)
	```
]=]
function Ownership.prompt(self: Self, player: Player?): Future<boolean>
	const found = pick_player(player, "prompt")
	if self._states[found] == true then
		return Future.resolve(true) :: any
	end

	return prompts.open(self._prompts, found, function()
		self._driver.show(found)
	end)
end

--[=[
	@within Ownership
	@method prompt_cancel
	@param player Player? -- the local player by default, on a client
	@error "only a subscription can be cancelled from the game"
	@error "prompt_cancel needs a Player"
	@error "prompt_cancel on a client only works for the local player"

	asks `player` to cancel a subscription. they keep it until the end of what
	they paid for, see [Ownership:get_status]
]=]
function Ownership.prompt_cancel(self: Self, player: Player?)
	if self._driver.kind ~= "subscription" then
		error("[Transaction] only a subscription can be cancelled from the game", 2)
	end

	const found = pick_player(player, "prompt_cancel")
	const service = game:GetService("MarketplaceService") :: any
	service:PromptCancelSubscription(found, self._driver.id)
end

--[=[
	@within Ownership
	@method get_status
	@server
	@param player Player
	@return Future<SubscriptionStatus>
	@yields
	@error "get_status is for a subscription, on the server only"
	@error "get_status needs a Player"

	returns a `Future` of the state of a subscription: whether it is active, and
	whether it renews or ends with the current period
]=]
function Ownership.get_status(self: Self, player: Player): Future<SubscriptionStatus>
	if self._driver.kind ~= "subscription" or not RunService:IsServer() then
		error("[Transaction] get_status is for a subscription, on the server only", 2)
	end

	const found = pick_player(player, "get_status")
	return Future.new(function(pass: (SubscriptionStatus) -> ())
		const service = game:GetService("MarketplaceService") :: any
		const status = service:GetUserSubscriptionStatusAsync(found, self._driver.id)
		pass(table.freeze({
			is_subscribed = status.IsSubscribed == true,
			is_renewing = status.IsRenewing == true,
		}) :: any)
	end) :: any
end

--[=[
	@within Ownership
	@method get_info
	@return Future<TransactionInfo>
	@yields
	@error "Roblox Plus has no info to read"
	@error "get_info of a subscription runs on a client only"

	returns a `Future` of its name, its description, its icon and its price,
	kept for 5 minutes. ask for it on the client to show a price, since Roblox
	gives players different ones
]=]
function Ownership.get_info(self: Self): Future<info.TransactionInfo>
	const kind = self._driver.kind
	if kind == "plus" then
		error("[Transaction] Roblox Plus has no info to read", 2)
	end

	return info.get(kind :: any, self._driver.id)
end

--[=[
	@within Ownership
	@method get_id
	@return any -- a number for a pass, a string for a subscription, nil for Roblox Plus

	returns its id on Roblox
]=]
function Ownership.get_id(self: Self): any
	return self._driver.id
end

function Ownership.__tostring(self: Self): string
	return `Ownership({self._driver.name})`
end

const ownership = {}

function ownership.new(driver: Driver): Self
	const self = setmetatable({
		changed = Signal.new(),
		_known = Signal.new(),
		_driver = driver,
		_states = {},
		_watchers = {},
		_prompts = prompts.new(),
	}, Ownership) :: any

	if RunService:IsServer() then
		Players.PlayerAdded:Connect(function(player: Player)
			learn(self, player)
		end)
	end

	Players.PlayerRemoving:Connect(function(player: Player)
		self._states[player] = nil
		for watcher in table.clone(self._watchers) do
			stop(watcher, player)
		end
	end)

	for _, player in followed() do
		task.spawn(learn, self, player)
	end

	if driver.refresh then
		task.spawn(function()
			while true do
				task.wait(driver.refresh)
				for _, player in followed() do
					if self._states[player] == false then
						task.spawn(check_again, self, player)
					end
				end
			end
		end)
	end

	return self
end

function ownership.on_known(self: Self, callback: (player: Player, owned: boolean) -> ())
	self._known:connect(callback)
end

ownership.set_state = set_state
ownership.check_again = check_again
ownership.closed = closed

return ownership

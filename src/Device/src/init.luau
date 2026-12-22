--!strict
--[=[
	@class Device

	Device tells what each player plays on and with, live on the client and on the server

	on a client, Device reads the platform (computer, phone, tablet, console or
	VR), the input in use (keyboard, gamepad or touch), the buttons of the
	gamepad, the orientation and the size of the screen, and follows every
	change: a player who picks up a gamepad, turns a tablet or resizes the
	window. each client sends what it reads to the server, so the server knows
	it too

	```lua
	local Device = require(path.to.Device)

	-- client
	if Device.is_mobile() then
		show_touch_buttons()
	end

	Device.observe(function(info, old)
		prompt.Image = if info.gamepad == "playstation" then CROSS else BUTTON_A
		hints.Visible = info.input ~= "touch"
	end)

	-- server
	local info = Device.client(player):await()
	if info.input == "gamepad" then
		give_aim_assist(player)
	end
	```

	:::info
	what a client sends cannot be trusted: an exploiter can say they play on a
	phone. the server checks every field and drops anything else, but use what
	it reads for comfort, like aim assist, layouts or analytics, never for
	something worth cheating for
	:::

	:::info
	a client starts reading and sending once it requires Device, so require it
	on every client, early, for the server to know each player. the server
	makes a RemoteEvent named `EveryDevice` in ReplicatedStorage for it
	:::
]=]

const GuiService = game:GetService("GuiService")
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")
const VRService = game:GetService("VRService")

const Atom = require(script.Parent.Atom)
const Connection = require(script.Parent.Connection)
const Future = require(script.Parent.Future)
const Person = require(script.Parent.Person)
const Signal = require(script.Parent.Signal)
const Thread = require(script.Parent.Thread)

const detect = require("@self/detect")

export type Atom<T> = Atom.Atom<T>
export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type Person = Person.Person

export type Platform = detect.Platform
export type Input = detect.Input
export type Gamepad = detect.Gamepad
export type Orientation = detect.Orientation
export type Size = detect.Size
export type Info = detect.Info

const NAME = "EveryDevice"

const function client_only(said: string)
	if not RunService:IsClient() then
		error(`[Device] {said} is for clients, the server reads a player with Device.find`, 3)
	end
end

const function server_only(said: string)
	if not RunService:IsServer() then
		error(`[Device] {said} is for the server, a client reads itself with Device.get_info`, 3)
	end
end

const function try<T>(default: T, callback: () -> T): T
	const ok, value = pcall(callback)
	return if ok then value else default
end

--[ CLIENT ]--

const function read(): detect.Facts
	const camera = workspace.CurrentCamera
	const viewport = if camera then camera.ViewportSize else Vector2.new(1920, 1080)

	return {
		vr = try(false, function()
			return VRService.VREnabled
		end),
		ten_foot = try(false, function()
			return GuiService:IsTenFootInterface()
		end),
		touch = UserInputService.TouchEnabled,
		keyboard = UserInputService.KeyboardEnabled,
		mouse = UserInputService.MouseEnabled,
		preferred = try(nil, function(): string?
			return UserInputService.PreferredInput.Name
		end),
		last_input = try(nil, function(): string?
			return UserInputService:GetLastInputType().Name
		end),
		display = try(nil, function(): string?
			return GuiService.ViewportDisplaySize.Name
		end),
		width = viewport.X,
		height = viewport.Y,
		gamepads = #UserInputService:GetConnectedGamepads(),
		button_a = try(nil, function(): string?
			return UserInputService:GetStringForKeyCode(Enum.KeyCode.ButtonA)
		end),
	}
end

local state: Atom<Info>? = nil

const function start_client()
	const atom = Atom.new(detect.classify(read(), nil))
	state = atom

	local pending = false
	const function refresh()
		if pending then
			return
		end

		pending = true
		task.defer(function()
			pending = false
			atom:set(detect.classify(read(), atom:peek().input))
		end)
	end

	const function on_change(instance: Instance, property: string)
		const ok, signal = pcall(instance.GetPropertyChangedSignal, instance, property)
		if ok then
			signal:Connect(refresh)
		end
	end

	on_change(UserInputService, "PreferredInput")
	on_change(UserInputService, "TouchEnabled")
	on_change(UserInputService, "KeyboardEnabled")
	on_change(UserInputService, "MouseEnabled")
	on_change(GuiService, "ViewportDisplaySize")
	on_change(VRService, "VREnabled")

	UserInputService.LastInputTypeChanged:Connect(refresh)
	UserInputService.GamepadConnected:Connect(refresh)
	UserInputService.GamepadDisconnected:Connect(refresh)

	local viewport: RBXScriptConnection? = nil
	const function follow_camera()
		if viewport then
			viewport:Disconnect()
			viewport = nil
		end

		const camera = workspace.CurrentCamera
		if camera then
			viewport = camera:GetPropertyChangedSignal("ViewportSize"):Connect(refresh)
		end

		refresh()
	end

	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(follow_camera)
	follow_camera()

	task.spawn(function()
		const remote = ReplicatedStorage:WaitForChild(NAME) :: RemoteEvent
		atom:observe(function(info: Info)
			remote:FireServer(info)
		end)
	end)
end

const function current(): Info
	return (state :: Atom<Info>):peek()
end

--[=[
	@within Device
	@function get_info
	@client
	@return Info
	@error "Device.get_info is for clients" -- called on the server

	returns everything Device knows about this client

	```lua
	local info = Device.get_info()
	print(info.platform, info.input, info.size) --> phone touch small
	```
]=]
const function get_info(): Info
	client_only("Device.get_info")
	return table.freeze(table.clone(current()))
end

--[=[
	@within Device
	@function get_platform
	@client
	@return Platform
	@error "Device.get_platform is for clients" -- called on the server

	returns what this client plays on: `"computer"`, `"phone"`, `"tablet"`,
	`"console"` or `"vr"`. a phone is a touch screen that Roblox says is small,
	so it stays a phone when a keyboard is plugged in, and a touch laptop with
	a mouse stays a computer
]=]
const function get_platform(): Platform
	client_only("Device.get_platform")
	return current().platform
end

--[=[
	@within Device
	@function get_input
	@client
	@return Input
	@error "Device.get_input is for clients" -- called on the server

	returns what this client uses right now, from
	`UserInputService.PreferredInput`: `"keyboard"`, `"gamepad"` or `"touch"`.
	it changes as the player switches, like picking up a gamepad on a computer
]=]
const function get_input(): Input
	client_only("Device.get_input")
	return current().input
end

--[=[
	@within Device
	@function get_gamepad
	@client
	@return Gamepad?
	@error "Device.get_gamepad is for clients" -- called on the server

	returns which buttons the gamepad of this client has, `"xbox"`,
	`"playstation"` or `"generic"`, or nil while none is connected
]=]
const function get_gamepad(): Gamepad?
	client_only("Device.get_gamepad")
	return current().gamepad
end

--[=[
	@within Device
	@function get_orientation
	@client
	@return Orientation
	@error "Device.get_orientation is for clients" -- called on the server

	returns `"portrait"` when the screen is taller than wide, `"landscape"`
	otherwise, on every platform: a tall window on a computer is portrait too
]=]
const function get_orientation(): Orientation
	client_only("Device.get_orientation")
	return current().orientation
end

--[=[
	@within Device
	@function get_size
	@client
	@return Size
	@error "Device.get_size is for clients" -- called on the server

	returns how big the screen of this client is: `"small"`, `"medium"` or
	`"large"`
]=]
const function get_size(): Size
	client_only("Device.get_size")
	return current().size
end

--[=[
	@within Device
	@function is_mobile
	@client
	@return boolean
	@error "Device.is_mobile is for clients" -- called on the server

	returns whether this client plays on a phone or a tablet
]=]
const function is_mobile(): boolean
	client_only("Device.is_mobile")
	const platform = current().platform

	return platform == "phone" or platform == "tablet"
end

--[=[
	@within Device
	@function is_console
	@client
	@return boolean
	@error "Device.is_console is for clients" -- called on the server

	returns whether this client plays on a console, on a TV
]=]
const function is_console(): boolean
	client_only("Device.is_console")
	return current().platform == "console"
end

--[=[
	@within Device
	@function is_vr
	@client
	@return boolean
	@error "Device.is_vr is for clients" -- called on the server

	returns whether this client plays in a VR headset
]=]
const function is_vr(): boolean
	client_only("Device.is_vr")
	return current().platform == "vr"
end

--[=[
	@within Device
	@function is_computer
	@client
	@return boolean
	@error "Device.is_computer is for clients" -- called on the server

	returns whether this client plays on a computer, whatever it holds: a
	computer player with a gamepad is still on a computer, see
	[Device.get_input]
]=]
const function is_computer(): boolean
	client_only("Device.is_computer")
	return current().platform == "computer"
end

--[=[
	@within Device
	@function observe
	@client
	@param callback (info: Info, old: Info?) -> ()
	@return Connection
	@error "Device.observe is for clients" -- called on the server

	calls `callback` right away with the info of this client, then each time
	something in it changes, with the old one, until the connection is
	disconnected

	```lua
	Device.observe(function(info, old)
		if old == nil or info.input ~= old.input then
			show_prompts_for(info.input)
		end
	end)
	```
]=]
const function observe(callback: (info: Info, old: Info?) -> ()): Connection
	client_only("Device.observe")
	return (state :: Atom<Info>):observe(callback)
end

--[=[
	@within Device
	@function atom
	@client
	@return Atom<Info>
	@error "Device.atom is for clients" -- called on the server

	returns the `Atom` that holds the info of this client, to derive streams
	from it. the same atom is returned each time. derive from it rather than
	setting it, since Device sets it again on the next change

	```lua
	-- notifies only when the input changes
	local input = Device.atom()
		:map(function(info)
			return info.input
		end)
		:changed()

	input:listen(function(value)
		hints.Visible = value ~= "touch"
	end)
	```
]=]
const function atom(): Atom<Info>
	client_only("Device.atom")
	return state :: Atom<Info>
end

--[ SERVER ]--

const infos: { [Player]: Info } = {}
const waiting: { [Player]: { { pass: (Info) -> (), fail: (any) -> () } } } = {}
const reported: Signal.Signal<Player, Info, Info?> = Signal.new()
const observers: { [Player]: { Connection } } = {}

const function start_server()
	local remote = ReplicatedStorage:FindFirstChild(NAME) :: RemoteEvent?
	if remote == nil then
		const made = Instance.new("RemoteEvent")
		made.Name = NAME
		made.Parent = ReplicatedStorage

		remote = made
	end

	(remote :: RemoteEvent).OnServerEvent:Connect(function(player: Player, value: unknown)
		const info = detect.check(value)
		if info == nil or player.Parent == nil then
			return
		end

		const old = infos[player]
		if detect.same(old, info) then
			return
		end

		infos[player] = info
		reported:fire(player, info, old)

		const list = waiting[player]
		if list then
			waiting[player] = nil
			for _, entry in list do
				entry.pass(info)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		infos[player] = nil
		const connections = observers[player]
		observers[player] = nil

		for _, connection in connections or {} do
			connection:disconnect()
		end

		const list = waiting[player]
		if list then
			waiting[player] = nil
			for _, entry in list do
				entry.fail(`[Device] {player.Name} left before their client sent their device`)
			end
		end
	end)
end

--[=[
	@within Device
	@function find
	@server
	@param player Person
	@return Info?
	@error "Device.find is for the server" -- called on a client
	@error "Device.find needs a Player, a User or a UserId" -- `player` is something else

	returns what the client of `player` sent, without yielding, or nil until it
	did and once they left
]=]
const function find(player: Person): Info?
	server_only("Device.find")
	Person.check(player, "Device.find", 2)
	const found = Person.get_player(player)

	return if found then infos[found] else nil
end

--[=[
	@within Device
	@function client
	@server
	@param player Person
	@return Future<Info>
	@error "Device.client is for the server" -- called on a client
	@error "Device.client needs a Player, a User or a UserId" -- `player` is something else

	returns a `Future` of what the client of `player` sent, resolved once it
	arrives, or right away if it already has. it fails if `player` is not in
	the server or leaves first. use `Future:timeout` to stop waiting

	```lua
	Players.PlayerAdded:Connect(function(player)
		local info = Device.client(player):timeout(30):await()
		analytics.log(player, "platform", info.platform)
	end)
	```
]=]
const function client(player: Person): Future<Info>
	server_only("Device.client")
	Person.check(player, "Device.client", 2)

	const found = Person.get_player(player)
	if found == nil then
		return Future.reject(`[Device] {tostring(player)} is not in the server`) :: any
	end

	const known = infos[found]
	if known then
		return Future.resolve(known)
	end

	return Future.new(function(pass: (Info) -> (), fail: (any) -> ())
		const list = waiting[found] or {}
		waiting[found] = list
		table.insert(list, { pass = pass, fail = fail })
	end)
end

--[=[
	@within Device
	@function observe_player
	@server
	@param player Person
	@param callback (info: Info, old: Info?) -> ()
	@return Connection
	@error "Device.observe_player is for the server" -- called on a client
	@error "Device.observe_player needs a Player, a User or a UserId" -- `player` is something else
	@error "Device.observe_player needs a player in the server" -- `player` is not in the server

	calls `callback` with what the client of `player` sent, right away if it
	already did, then each time it changes, until the connection is
	disconnected or `player` leaves

	```lua
	Device.observe_player(player, function(info)
		player:SetAttribute("UsesGamepad", info.input == "gamepad")
	end)
	```
]=]
const function observe_player(player: Person, callback: (info: Info, old: Info?) -> ()): Connection
	server_only("Device.observe_player")
	Person.check(player, "Device.observe_player", 2)

	const found = Person.get_player(player)
	if found == nil then
		error(`[Device] Device.observe_player needs a player in the server, got {tostring(player)}`, 2)
	end

	const connection = reported:connect(function(who: Player, info: Info, old: Info?)
		if who == found then
			callback(info, old)
		end
	end)

	const list = observers[found] or {}
	observers[found] = list
	table.insert(list, connection)

	const known = infos[found]
	if known then
		Thread(callback, known, nil)
	end

	return connection
end

if RunService:IsServer() then
	start_server()
end

if RunService:IsClient() then
	start_client()
end

return table.freeze({
	get_info = get_info,
	get_platform = get_platform,
	get_input = get_input,
	get_gamepad = get_gamepad,
	get_orientation = get_orientation,
	get_size = get_size,
	is_mobile = is_mobile,
	is_console = is_console,
	is_vr = is_vr,
	is_computer = is_computer,
	observe = observe,
	atom = atom,
	find = find,
	client = client,
	observe_player = observe_player,
})

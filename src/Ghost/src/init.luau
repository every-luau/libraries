--!strict
--[=[
	@class Ghost

	Ghost keeps an instance on the server, or sends it to one player only, where their client gets it by name

	Roblox sends everything in `workspace` to every client. a hitbox hidden
	with [Ghost.hide] never leaves the server, so no exploiter can read it, and
	an instance given with [Ghost.give] reaches one client, which takes it with
	[Ghost.client] and puts it where it belongs. [Ghost.reveal] puts either one
	back where it was, for everyone

	```lua
	local Ghost = require(path.to.Ghost)

	-- server
	Ghost.hide(hitbox)
	local marker = Ghost.give(player, "quest_marker", QuestMarker:Clone())

	-- client
	Ghost.client("quest_marker"):and_then(function(marker)
		marker.Parent = Ghost.get_folder()
	end)

	-- server: both calls give the instance back, so it is used as usual
	marker.Color = Color3.new(1, 0, 0) -- the client sees it
	marker:Destroy() -- gone for the client too
	```

	:::info
	what the client does to its copy stays on that client. on the server the
	instance stays in the `PlayerGui` of the player, out of `workspace`: it
	does not fall, and raycasts and `Touched` do not find it there
	:::

	:::caution
	with StreamingEnabled, an instance the client puts right in `workspace` is
	streamed out for good once the player walks away. put it in
	[Ghost.get_folder] instead, Ghost warns when it happens
	:::

	:::info
	a `Camera` inside an instance, like the one of a `ViewportFrame`, is never
	sent by Roblox. make it on the client
	:::
]=]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Future)
const Observable = require(script.Parent.Observable)
const Person = require(script.Parent.Person)
const Signal = require(script.Parent.Signal)

export type Future<T...> = Future.Future<T...>
export type Observable<T> = Observable.Observable<T>
export type Person = Person.Person

type Arrival = {
	slot: Instance,
	instance: Instance,
	watch: RBXScriptConnection,
}

const HIDDEN = "GhostedInstances"
const NAME = "EveryGhost"
const END = "EveryGhostEnd"

const function server_only(said: string)
	if not RunService:IsServer() then
		error(`[Ghost] {said} is for the server, a client gets an instance with Ghost.client`, 3)
	end
end

const function client_only(said: string)
	if not RunService:IsClient() then
		error(`[Ghost] {said} is for clients, the server finds an instance with Ghost.get`, 3)
	end
end

const function check_name(said: string, name: unknown)
	if type(name) ~= "string" or name == "" then
		error(`[Ghost] {said} needs a name, got {if name == "" then "an empty string" else typeof(name)}`, 3)
	end
end

const function check_instance(said: string, instance: unknown)
	if typeof(instance) ~= "Instance" then
		error(`[Ghost] {said} needs an Instance, got {typeof(instance)}`, 3)
	end
end

const function move(said: string, instance: Instance, parent: Instance)
	const ok, err = pcall(function()
		(instance :: any).Parent = parent
	end)

	if not ok then
		error(`[Ghost] {said} cannot move {instance.Name}: {err}`, 3)
	end
end

const function content(slot: Instance): Instance?
	for _, child in slot:GetChildren() do
		if child.Name ~= END then
			return child
		end
	end

	return nil
end

--[ SERVER ]--

const function get_hidden(): Instance
	const found = workspace:FindFirstChild(HIDDEN)
	if found then
		return found
	end

	const camera = Instance.new("Camera")
	camera.Name = HIDDEN
	camera.Parent = workspace

	return camera
end

const function get_slots(player: Player): Instance
	const player_gui = player:WaitForChild("PlayerGui")
	const found = player_gui:FindFirstChild(NAME)

	if found then
		return found
	end

	const gui = Instance.new("ScreenGui")
	gui.Name = NAME
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = player_gui

	return gui
end

const origins: { [Instance]: Instance } = setmetatable({}, { __mode = "k" }) :: any

const function is_ghosted(instance: Instance): boolean
	const parent = instance.Parent
	if parent == nil then
		return false
	elseif parent.Name == HIDDEN and parent:IsA("Camera") and parent.Parent == workspace then
		return true
	end

	const gui = parent.Parent
	return gui ~= nil and gui.Name == NAME and gui.Parent ~= nil and gui.Parent:IsA("PlayerGui")
end

const function remember(instance: Instance)
	if not is_ghosted(instance) then
		origins[instance] = instance.Parent
	end
end

--[=[
	@within Ghost
	@function hide
	@server
	@param instance T
	@return T
	@error "Ghost.hide is for the server" -- called on a client
	@error "Ghost.hide needs an Instance" -- `instance` is something else
	@error "Ghost.hide cannot move" -- `instance` is destroyed, or a service

	hides `instance` from every client and returns it. clients that already had
	it lose it. it stays in `workspace` on the server, so physics, raycasts and
	`Touched` work there. [Ghost.reveal] shows it again where it was

	```lua
	local hitbox = Ghost.hide(Instance.new("Part"))
	hitbox.Anchored = true
	hitbox.Touched:Connect(on_hit)
	```

	:::info
	a client moves its own character, and does not know about what is hidden:
	players walk through it. use it for hitboxes and triggers, not for walls
	:::
]=]
const function hide<T>(instance: T & Instance): T
	server_only("Ghost.hide")
	check_instance("Ghost.hide", instance)

	remember(instance)
	move("Ghost.hide", instance, get_hidden())

	return instance
end

--[=[
	@within Ghost
	@function give
	@server
	@param player Person
	@param name string
	@param instance T
	@return T
	@error "Ghost.give is for the server" -- called on a client
	@error "Ghost.give needs a Player, a User or a UserId" -- `player` is something else
	@error "Ghost.give needs a player in the server" -- `player` is not in the server
	@error "Ghost.give needs a name" -- `name` is empty, or not a string
	@error "Ghost.give needs an Instance" -- `instance` is something else
	@error "already has an instance named" -- `player` has another instance with this name
	@error "Ghost.give cannot move" -- `instance` is destroyed, or a service

	sends `instance` to `player` only, who gets it by `name`, and returns it.
	what the server changes on it keeps reaching them, and it stays when they
	respawn. giving it to another player takes it from the first one

	it ends once the server destroys it, reveals it with [Ghost.reveal], or
	parents it anywhere else. `name` is then free again

	```lua
	for _, player in Players:GetPlayers() do
		Ghost.give(player, "loot", Chest:Clone()) -- a chest each
	end
	```
]=]
const function give<T>(player: Person, name: string, instance: T & Instance): T
	server_only("Ghost.give")
	Person.check(player, "[Ghost] Ghost.give", 2)
	check_name("Ghost.give", name)
	check_instance("Ghost.give", instance)

	const found = Person.get_player(player)
	if found == nil then
		error(`[Ghost] Ghost.give needs a player in the server, got {tostring(player)}`, 2)
	end

	const slots = get_slots(found)
	const old = slots:FindFirstChild(name)

	if old then
		const held = content(old)
		if held == instance then
			return instance
		elseif held then
			error(`[Ghost] {found.Name} already has an instance named {name}`, 2)
		end

		old:Destroy()
	end

	remember(instance)
	const slot = Instance.new("Folder")

	slot.Name = name
	move("Ghost.give", instance, slot)
	slot.Parent = slots

	const mark = Instance.new("Folder")
	mark.Name = END
	mark.Parent = slot

	slot.ChildRemoved:Connect(function()
		task.defer(function()
			if content(slot) == nil then
				slot:Destroy()
			end
		end)
	end)

	return instance
end

--[=[
	@within Ghost
	@function reveal
	@server
	@param instance T
	@param parent Instance? -- where to put it, instead of where it was
	@return T
	@error "Ghost.reveal is for the server" -- called on a client
	@error "Ghost.reveal needs an Instance" -- `instance` or `parent` is something else
	@error "Ghost.reveal needs an instance that Ghost has" -- `instance` is not hidden or given
	@error "Ghost.reveal needs a parent" -- `instance` had no parent before Ghost, and none is given
	@error "Ghost.reveal cannot move" -- the parent it goes back to was destroyed

	puts back an instance that [Ghost.hide] or [Ghost.give] took, where it was
	before, or in `parent`, and returns it. every client gets it again, like
	any instance there. one hidden then given goes back where it was first

	```lua
	Ghost.hide(door) -- door was in workspace.Map
	Ghost.reveal(door) -- back in workspace.Map, everyone sees it

	local chest = Ghost.give(player, "chest", Instance.new("Model"))
	Ghost.reveal(chest, workspace) -- it had no parent, so it needs one
	```
]=]
const function reveal<T>(instance: T & Instance, parent: Instance?): T
	server_only("Ghost.reveal")
	check_instance("Ghost.reveal", instance)

	if parent ~= nil then
		check_instance("Ghost.reveal", parent)
	end

	if not is_ghosted(instance) then
		error(`[Ghost] Ghost.reveal needs an instance that Ghost has, {instance.Name} is not hidden or given`, 2)
	end

	const target = parent or origins[instance]
	if target == nil then
		error(`[Ghost] Ghost.reveal needs a parent for {instance.Name}, it had none before Ghost took it`, 2)
	end

	origins[instance] = nil
	move("Ghost.reveal", instance, target)

	return instance
end

--[=[
	@within Ghost
	@function get
	@server
	@param player Person
	@param name string
	@return Instance?
	@error "Ghost.get is for the server" -- called on a client
	@error "Ghost.get needs a Player, a User or a UserId" -- `player` is something else
	@error "Ghost.get needs a name" -- `name` is empty, or not a string

	returns what [Ghost.give] gave `player` as `name`, or nil when they have
	nothing under that name or are not in the server

	```lua
	local chest = Ghost.get(player, "chest")
	if chest then
		chest:Destroy()
	end
	```
]=]
const function get(player: Person, name: string): Instance?
	server_only("Ghost.get")
	Person.check(player, "[Ghost] Ghost.get", 2)
	check_name("Ghost.get", name)

	const found = Person.get_player(player)
	const player_gui = found and found:FindFirstChild("PlayerGui")
	const slots = player_gui and player_gui:FindFirstChild(NAME)
	const slot = slots and slots:FindFirstChild(name)

	return if slot then content(slot) else nil
end

--[ CLIENT ]--

const arrivals: { [string]: Arrival } = {}
const waiting: { [string]: { (Instance) -> () } } = {}
const arrived: Signal.Signal<string, Instance> = Signal.new()
const left: Signal.Signal<string, Instance> = Signal.new()

const function drop(slot: Instance)
	const arrival = arrivals[slot.Name]
	if arrival and arrival.slot == slot then
		arrivals[slot.Name] = nil
		arrival.watch:Disconnect()
		left:fire(slot.Name, arrival.instance)
	end
end

const function watch_streaming(name: string, slot: Instance, instance: Instance): RBXScriptConnection
	local parent = instance.Parent
	local destroying = false
	instance.Destroying:Once(function()
		destroying = true
	end)

	return instance.AncestryChanged:Connect(function(child: Instance, new: Instance?)
		if child ~= instance then
			return
		end

		if new == nil and parent == workspace and not destroying and slot.Parent ~= nil and workspace.StreamingEnabled then
			warn(
				`[Ghost] {name} was streamed out of workspace and will not come back: parent it to Ghost.get_folder() instead`
			)
		end

		parent = new
	end)
end

const function follow(slot: Instance)
	const name = slot.Name
	local connection: RBXScriptConnection? = nil

	const function stop()
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	const function check()
		const old = arrivals[name]
		if slot.Parent == nil or (old and old.slot == slot) then
			stop()
			return
		end

		const instance = content(slot)
		if instance == nil or slot:FindFirstChild(END) == nil then
			return
		end

		stop()

		if old then
			drop(old.slot)
		end

		arrivals[name] = { slot = slot, instance = instance, watch = watch_streaming(name, slot, instance) }

		const list = waiting[name]
		waiting[name] = nil

		for _, pass in list or {} do
			pass(instance)
		end

		arrived:fire(name, instance)
	end

	connection = slot.ChildAdded:Connect(check)
	check()
end

const function start_client()
	const player_gui = Players.LocalPlayer:WaitForChild("PlayerGui")

	const function watch(gui: Instance)
		if gui.Name ~= NAME then
			return
		end

		gui.ChildAdded:Connect(follow)
		gui.ChildRemoved:Connect(drop)

		for _, slot in gui:GetChildren() do
			follow(slot)
		end
	end

	player_gui.ChildAdded:Connect(watch)
	player_gui.ChildRemoved:Connect(function(gui: Instance)
		if gui.Name == NAME then
			for _, arrival in table.clone(arrivals) do
				drop(arrival.slot)
			end
		end
	end)

	for _, gui in player_gui:GetChildren() do
		watch(gui)
	end
end

--[=[
	@within Ghost
	@function get_folder
	@client
	@return Folder
	@error "Ghost.get_folder is for clients" -- called on the server

	returns the Folder this client keeps what it gets in, named
	`GhostedInstances` in `workspace`, made the first time and again if it was
	removed. the same Folder is returned each time

	with StreamingEnabled, a client streams out what is right in `workspace`,
	and an instance the server gave is never streamed back, since the server
	does not have it there. this Folder is made by the client, so streaming
	leaves what it holds alone

	```lua
	Ghost.client("quest_marker"):and_then(function(marker)
		marker.Parent = Ghost.get_folder()
	end)
	```
]=]
const function get_folder(): Folder
	client_only("Ghost.get_folder")
	for _, child in workspace:GetChildren() do
		if child.Name == HIDDEN and child:IsA("Folder") then
			return child :: Folder
		end
	end

	const folder = Instance.new("Folder")
	folder.Name = HIDDEN
	folder.Parent = workspace

	return folder
end

--[=[
	@within Ghost
	@function find
	@client
	@param name string
	@return Instance?
	@error "Ghost.find is for clients" -- called on the server
	@error "Ghost.find needs a name" -- `name` is empty, or not a string

	returns the instance the server gave this client as `name`, without
	yielding, or nil until it is here with all its descendants and once the
	server took it back
]=]
const function find(name: string): Instance?
	client_only("Ghost.find")
	check_name("Ghost.find", name)
	const arrival = arrivals[name]

	return if arrival then arrival.instance else nil
end

--[=[
	@within Ghost
	@function client
	@client
	@param name string
	@return Future<Instance>
	@error "Ghost.client is for clients" -- called on the server
	@error "Ghost.client needs a name" -- `name` is empty, or not a string

	returns a `Future` of the instance the server gives this client as `name`.
	it resolves once the instance is here with all its descendants, so they
	need no `WaitForChild`, or right away if it already is. it waits for as
	long as the server gives nothing, use `Future:timeout` to stop

	the instance is not in the world until you parent it there, in
	[Ghost.get_folder] for what goes in `workspace`

	```lua
	local marker = Ghost.client("quest_marker"):timeout(10):await()
	marker.Parent = Ghost.get_folder()
	```
]=]
const function client(name: string): Future<Instance>
	client_only("Ghost.client")
	check_name("Ghost.client", name)

	const arrival = arrivals[name]
	if arrival then
		return Future.resolve(arrival.instance)
	end

	return Future.new(function(pass: (Instance) -> ())
		const list = waiting[name] or {}
		waiting[name] = list
		table.insert(list, pass)
	end)
end

--[=[
	@within Ghost
	@function observe
	@client
	@param name string
	@return Observable<Instance>
	@error "Ghost.observe is for clients" -- called on the server
	@error "Ghost.observe needs a name" -- `name` is empty, or not a string

	observes what the server gives this client as `name`: a brio for the
	instance here now and for each one given later, killed when the server
	takes it back. for something that comes and goes, like the marker of each
	quest

	```lua
	Ghost.observe("quest_marker"):subscribe(function(brio)
		local void, marker = brio:to_void_and_value()
		marker.Parent = Ghost.get_folder()
		void:add(spin(marker))
	end)
	```
]=]
const function observe(name: string): Observable<Instance>
	client_only("Ghost.observe")
	check_name("Ghost.observe", name)

	return Observable.new(function(emit, void)
		void:add(arrived:connect(function(which: string, instance: Instance)
			if which == name then
				emit(instance, true)
			end
		end))

		void:add(left:connect(function(which: string, instance: Instance)
			if which == name then
				emit(instance, false)
			end
		end))

		const arrival = arrivals[name]
		if arrival then
			emit(arrival.instance, true)
		end
	end)
end

if RunService:IsClient() then
	task.spawn(start_client)
end

return table.freeze({
	hide = hide,
	give = give,
	reveal = reveal,
	get = get,
	get_folder = get_folder,
	find = find,
	client = client,
	observe = observe,
})

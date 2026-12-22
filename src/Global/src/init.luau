--!strict
--[=[
	@class Global
	@server

	Global picks one server of the game to lead each role, hands the role over when it closes or crashes, and lists every server

	every server builds a role with the same name. one of them holds a lease
	in MemoryStore and leads it: it runs what [Leader:lead] gives it, like a
	timer for events every server shows, a global shop rotation, or a cleanup
	that must run once. when it closes it hands the lease over, and when it
	crashes the lease runs out, so another server takes over within seconds.
	[Leader:set_data] keeps what the next leader needs to go on

	```lua
	local Global = require(path.to.Global)

	local Events = Global.new("Events"):build()

	Events:lead(function(void, term)
		local saved = Events:get_data():await() or { next = os.time() }
		void:add(Loop(10, function()
			if os.time() >= saved.next then
				saved.next = os.time() + 3600
				Events:set_data(saved)
				start_event_everywhere()
			end
		end))
	end)

	print(#Global.get_servers():await(), "servers")
	```

	:::info
	the leader renews its lease every third of it, 5 seconds by default, and
	the others read it every half, so a role costs MemoryStore one write every
	5 seconds and one read per server every 7.5 seconds. each lease carries a
	term that counts up: a leader that could not renew in time stops on its
	own, and its writes to the data never pass over a newer leader
	:::

	:::info
	in Studio without access to MemoryStore, like a place that is not
	published, Global keeps everything in memory, so the server leads every
	role alone
	:::
]=]

const HttpService = game:GetService("HttpService")
const MemoryStoreService = game:GetService("MemoryStoreService")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Future)

const mock = require("@self/mock")
const role = require("@self/role")
const servers = require("@self/servers")

export type Leader = role.Leader
export type Server = servers.Server
export type Future<T...> = Future.Future<T...>

const MAP = "EveryGlobal"

const function server_only(said: string)
	if not RunService:IsServer() then
		error(`[Global] {said} is for the server`, 3)
	end
end

--[ STORE ]--

local deciding: any = nil

const function studio_without_access(): boolean
	if not RunService:IsStudio() then
		return false
	end

	const ok, err = pcall(function()
		return MemoryStoreService:GetHashMap(MAP):GetAsync("probe")
	end)

	if ok then
		return false
	end

	const message = string.lower(tostring(err))
	return string.find(message, "publish", 1, true) ~= nil
		or string.find(message, "403", 1, true) ~= nil
		or string.find(message, "api", 1, true) ~= nil
		or string.find(message, "access", 1, true) ~= nil
end

const function service(): any
	if deciding == nil then
		deciding = Future.new(function(pass: (any) -> ())
			if studio_without_access() then
				warn("[Global] Studio has no MemoryStore access, roles and servers are kept in memory")
				pass(mock.shared)
			else
				pass(MemoryStoreService)
			end
		end)
	end

	return deciding:await()
end

const server_id = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)

--[ ROLES ]--

const built: { [string]: Leader } = {}
local closing = false

export type Builder = {
	set_lease: (self: Builder, seconds: number) -> Builder,
	set_mock: (self: Builder, mock: boolean) -> Builder,
	build: (self: Builder) -> Leader,
}

type BuilderFields = {
	_name: string,
	_lease: number,
	_mock: boolean?,
	_built: boolean,
}

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const function check_open(self: Builder, said: string)
	if (self :: any)._built then
		error(`[Global] {said} was called after build`, 3)
	end
end

--[=[
	@within Leader
	@interface Builder

	the settings of a role, from [Global.new], made into a [Leader] with
	[Builder:build]
]=]

--[=[
	@within Leader
	@category Builder
	@method set_lease
	@param seconds number -- from 6 to 120, 15 by default
	@return Builder
	@error "set_lease needs a number of seconds from 6 to 120"

	sets how long a lease lasts without a renewal: the longest a crashed
	leader keeps the role. shorter takes over faster and costs more requests
]=]
function BuilderClass.set_lease(self: Builder, seconds: number): Builder
	check_open(self, "set_lease")

	if type(seconds) ~= "number" or seconds < 6 or seconds > 120 then
		error(`[Global] set_lease needs a number of seconds from 6 to 120, got {tostring(seconds)}`, 2)
	end

	(self :: any)._lease = seconds
	return self
end

--[=[
	@within Leader
	@category Builder
	@method set_mock
	@param use_mock boolean
	@return Builder

	keeps the role in memory instead of MemoryStore, so this server leads it
	alone. by default Global does so only in Studio without MemoryStore access
]=]
function BuilderClass.set_mock(self: Builder, use_mock: boolean): Builder
	check_open(self, "set_mock")

	if type(use_mock) ~= "boolean" then
		error(`[Global] set_mock needs a boolean, got {typeof(use_mock)}`, 2)
	end

	(self :: any)._mock = use_mock
	return self
end

--[=[
	@within Leader
	@category Builder
	@method build
	@return Leader
	@error "a role named ... is already built" -- another role has this name on this server

	makes the role and starts taking part in its election, right away
]=]
function BuilderClass.build(self: Builder): Leader
	check_open(self, "build")
	const fields = self :: any

	if built[fields._name] then
		error(`[Global] a role named "{fields._name}" is already built, use that one`, 2)
	end

	fields._built = true

	const use_mock = fields._mock
	const result = role.create({
		name = fields._name,
		server = server_id,
		lease = fields._lease,
		map = function(): any
			const store = if use_mock == true then mock.shared elseif use_mock == false then MemoryStoreService else service()
			return store:GetHashMap(MAP)
		end,
	})

	built[fields._name] = result
	return result
end

table.freeze(BuilderClass)

--[=[
	@within Global
	@function new
	@param name string -- 1 to 100 characters, without `/`
	@return Builder
	@error "Global.new is for the server" -- called on a client
	@error "Global.new needs a name of 1 to 100 characters without /"

	returns the settings of the role named `name`, to [Builder:build]. every
	server builds it with the same name

	```lua
	local Rotation = Global.new("ShopRotation"):set_lease(30):build()
	```
]=]
const function new(name: string): Builder
	server_only("Global.new")

	if type(name) ~= "string" or #name == 0 or #name > 100 or string.find(name, "/", 1, true) then
		error(`[Global] Global.new needs a name of 1 to 100 characters without /, got {tostring(name)}`, 2)
	end

	const fields: BuilderFields = {
		_name = name,
		_lease = 15,
		_mock = nil,
		_built = false,
	}

	return setmetatable(fields, BuilderClass) :: any
end

--[=[
	@within Global
	@function find
	@param name string
	@return Leader?
	@error "Global.find is for the server" -- called on a client

	returns the role built as `name` on this server, or nil
]=]
const function find(name: string): Leader?
	server_only("Global.find")
	return built[name]
end

--[ SERVERS ]--

--[=[
	@within Global
	@function get_server_id
	@return string
	@error "Global.get_server_id is for the server" -- called on a client

	returns the id of this server as Global names it: its `JobId`, or a made up
	one in Studio, where the `JobId` is empty
]=]
const function get_server_id(): string
	server_only("Global.get_server_id")
	return server_id
end

--[=[
	@within Global
	@function get_servers
	@return Future<{ Server }>
	@error "Global.get_servers is for the server" -- called on a client

	returns a `Future` of every server of the game that runs Global, oldest
	first, this one included. each server writes its entry every 30 seconds,
	and an entry ends 90 seconds after its last write, so a server that
	crashed stays listed up to 90 seconds

	```lua
	local list = Global.get_servers():await()
	table.sort(list, function(a, b)
		return a.players > b.players
	end)
	for _, server in list do
		print(server.id, `{server.players}/{server.max_players}`)
	end
	```
]=]
const function get_servers(): Future<{ Server }>
	server_only("Global.get_servers")
	return servers.list(service, server_id)
end

if RunService:IsServer() then
	servers.start(service, server_id, function(): boolean
		return not closing
	end)

	game:BindToClose(function()
		closing = true
		for _, each in built do
			role.close(each)
		end

		servers.remove(service, server_id)
	end)
end

return table.freeze({
	new = new,
	find = find,
	get_server_id = get_server_id,
	get_servers = get_servers,
})

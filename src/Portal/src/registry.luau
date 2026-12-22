--!strict

const HttpService = game:GetService("HttpService")
const MemoryStoreService = game:GetService("MemoryStoreService")
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)

const mock = require("./mock")
const types = require("./types")

type Future<T...> = types.Future<T...>
type Server = types.Server
type Kind = types.Kind

export type Route = {
	kind: "any" | "public" | "server" | "reserved" | "private",
	id: string,
}

const REFRESH = 30
const LIFETIME = 90
const SOON = 5

const PAGE = 100
const MAX_INFO = 2000

const server_id = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false)
const started = DateTime.now().UnixTimestampMillis / 1000
local info: any = nil
local open = true

local written_at = -math.huge
local scheduled = false
local closing = false

const routes: { [Server]: Route } = setmetatable({}, { __mode = "k" }) :: any

local deciding: any = nil

const registry = {}

const function is_out_of_reach(): boolean
	if not RunService:IsStudio() then
		return false
	end

	const ok, err = pcall(function()
		return MemoryStoreService:GetSortedMap("EveryPortal"):GetAsync("probe")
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

const function map_of(place: number): any
	if deciding == nil then
		deciding = Future.new(function(pass: (any) -> ())
			if is_out_of_reach() then
				warn("[Portal] Studio has no MemoryStore access, the servers are kept in memory")
				pass(mock)
			else
				pass(MemoryStoreService)
			end
		end)
	end

	return deciding:await():GetSortedMap(`EveryPortal_{place}`)
end

function registry.get_kind(): Kind
	if game.PrivateServerId == "" then
		return "public"
	end

	return if game.PrivateServerOwnerId == 0 then "reserved" else "private"
end

const function write()
	written_at = os.clock()
	const entry = {
		players = #Players:GetPlayers(),
		max_players = Players.MaxPlayers,
		place_version = game.PlaceVersion,
		kind = registry.get_kind(),
		private_id = game.PrivateServerId,
		open = open,
		info = info,
	}

	pcall(function()
		map_of(game.PlaceId):SetAsync(server_id, entry, LIFETIME, started)
	end)
end

const function touch()
	if scheduled or closing then
		return
	end

	scheduled = true
	task.delay(math.max(0, written_at + SOON - os.clock()), function()
		scheduled = false

		if not closing then
			write()
		end
	end)
end

const function server_of(place: number, key: any, value: any, sort_key: any): Server?
	if
		type(key) ~= "string"
		or type(value) ~= "table"
		or type(sort_key) ~= "number"
		or type(value.players) ~= "number"
		or type(value.max_players) ~= "number"
		or type(value.place_version) ~= "number"
		or type(value.private_id) ~= "string"
		or type(value.open) ~= "boolean"
		or not (value.kind == "public" or value.kind == "reserved" or value.kind == "private")
	then
		return nil
	end

	const server: Server = table.freeze({
		id = key,
		place_id = place,
		players = value.players,
		max_players = value.max_players,
		place_version = value.place_version,
		kind = value.kind,
		open = value.open,
		info = value.info,
		started = sort_key,
		is_local = key == server_id,
	}) :: any

	routes[server] = if value.kind == "public"
		then { kind = "server", id = key }
		else { kind = value.kind, id = value.private_id }
	return server
end

function registry.route_of(server: Server): Route?
	return routes[server]
end

function registry.find(place: number, id: string): Server?
	const value, sort_key = map_of(place):GetAsync(id)
	return server_of(place, id, value, sort_key)
end

function registry.list(place: number): Future<{ Server }>
	return Future.new(function(pass: ({ Server }) -> (), fail: (any) -> ())
		const result: { Server } = {}
		local lower: any = nil

		while true do
			const ok, items = pcall(function()
				return map_of(place):GetRangeAsync(Enum.SortDirection.Ascending, PAGE, lower)
			end)

			if not ok then
				fail(`[Portal] could not read the servers of place {place}: {items}`)
				return
			end

			for _, item in items do
				const server = server_of(place, item.key, item.value, item.sortKey)
				if server then
					table.insert(result, server)
				end
			end

			if #items < PAGE then
				break
			end

			const last = items[#items]
			lower = { key = last.key, sortKey = last.sortKey }
		end

		pass(table.freeze(result))
	end)
end

function registry.get_server_id(): string
	return server_id
end

function registry.set_info(value: any): string?
	const ok, json = pcall(HttpService.JSONEncode, HttpService, value)
	if not ok then
		return `it cannot be turned into JSON: {json}`
	elseif #json > MAX_INFO then
		return `it takes {#json} characters of JSON, and {MAX_INFO} is the most`
	end

	info = HttpService:JSONDecode(json)
	touch()

	return nil
end

function registry.get_info(): any
	return info
end

function registry.set_open(value: boolean)
	if open ~= value then
		open = value
		touch()
	end
end

function registry.is_open(): boolean
	return open
end

function registry.start()
	touch()
	Players.PlayerAdded:Connect(touch)
	Players.PlayerRemoving:Connect(touch)

	task.spawn(function()
		while not closing do
			task.wait(REFRESH)

			if not closing then
				write()
			end
		end
	end)

	game:BindToClose(function()
		closing = true
		pcall(function()
			map_of(game.PlaceId):RemoveAsync(server_id)
		end)
	end)
end

return registry

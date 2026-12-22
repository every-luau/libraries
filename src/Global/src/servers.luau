--!strict

const Players = game:GetService("Players")

const Future = require(script.Parent.Parent.Future)

const clock = require("./clock")

type Future<T...> = Future.Future<T...>

const MAP = "EveryGlobalServers"
const REFRESH = 30
const LIFETIME = 90
const PAGE = 100

--[=[
	@within Global
	@interface Server
	.id string -- the `JobId` of the server
	.players number -- how many players it had at its last write, up to 30 seconds ago
	.max_players number
	.place_version number
	.private boolean -- whether it is a private server
	.started number -- when it started, in seconds since 1970
	.is_local boolean -- whether it is this server

	a server of the game, as [Global.get_servers] gives it
]=]
export type Server = {
	read id: string,
	read players: number,
	read max_players: number,
	read place_version: number,
	read private: boolean,
	read started: number,
	read is_local: boolean,
}

const started = clock.now()

const function entry(): any
	return {
		players = #Players:GetPlayers(),
		max_players = Players.MaxPlayers,
		place_version = game.PlaceVersion,
		private = game.PrivateServerId ~= "",
	}
end

const function start(service: () -> any, id: string, alive: () -> boolean)
	task.spawn(function()
		while alive() do
			const map = service():GetSortedMap(MAP)
			pcall(map.SetAsync, map, id, entry(), LIFETIME, started)
			task.wait(REFRESH)
		end
	end)
end

const function remove(service: () -> any, id: string)
	const map = service():GetSortedMap(MAP)
	pcall(map.RemoveAsync, map, id)
end

const function server_of(item: any, id: string): Server?
	const value = item.value
	if
		type(item.key) ~= "string"
		or type(value) ~= "table"
		or type(value.players) ~= "number"
		or type(value.max_players) ~= "number"
		or type(value.place_version) ~= "number"
		or type(value.private) ~= "boolean"
		or type(item.sortKey) ~= "number"
	then
		return nil
	end

	return table.freeze({
		id = item.key,
		players = value.players,
		max_players = value.max_players,
		place_version = value.place_version,
		private = value.private,
		started = item.sortKey,
		is_local = item.key == id,
	}) :: Server
end

const function list(service: () -> any, id: string): Future<{ Server }>
	return Future.new(function(pass: ({ Server }) -> (), fail: (any) -> ())
		const map = service():GetSortedMap(MAP)
		const result: { Server } = {}
		local lower: any = nil

		while true do
			const ok, items = pcall(map.GetRangeAsync, map, Enum.SortDirection.Ascending, PAGE, lower)
			if not ok then
				fail(`[Global] could not read the servers: {items}`)
				return
			end

			for _, item in items do
				const server = server_of(item, id)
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

return table.freeze({
	start = start,
	remove = remove,
	list = list,
})

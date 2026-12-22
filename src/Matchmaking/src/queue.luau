--!strict

const HttpService = game:GetService("HttpService")

const Future = require(script.Parent.Parent.Future)
const Global = require(script.Parent.Parent.Global)

const boards = require("./board")
const clock = require("./clock")
const matcher = require("./matcher")
const tickets = require("./ticket")

type Future<T...> = Future.Future<T...>

export type QueueInfo = { players: number, wait: number }

export type MatchQueue = {
	join: (self: MatchQueue, players: Player | { Player }, rating: number?) -> tickets.QueueTicket,
	get_info: (self: MatchQueue) -> Future<QueueInfo>,
	get_name: (self: MatchQueue) -> string,
}

export type Config = {
	name: string,
	settings: matcher.Settings,
	portal: any,
	data: ((match: tickets.MatchInfo) -> any)?,
	mock: boolean?,
}

type Self = {
	_config: Config,
	_board: boards.Board,
}

const ROUND = 3

const WAIT_WEIGHT = 0.2

const MatchQueue = {}
MatchQueue.__index = MatchQueue

--[=[
	@class MatchQueue

	a queue that players of every server wait in, from [Matchmaking.new]
]=]

const function run_round(self: Self): { number }
	const now = clock.now()
	const free = boards.list(self._board)

	const entries: { [string]: boards.Entry } = {}
	const list: { matcher.Ticket } = {}
	local players = 0

	for _, item in free do
		entries[item.id] = item.entry
		players += #item.entry.users
		table.insert(list, {
			id = item.id,
			joined = item.entry.joined,
			rating = item.entry.rating,
			size = #item.entry.users,
		})
	end

	const waits: { number } = {}
	const making = {}

	for _, group in matcher.find(list, self._config.settings, now) do
		const ids, teams = {}, {}
		local sum, count = 0, 0

		for index, team in group do
			teams[index] = {}
			for _, ticket in team do
				table.insert(ids, ticket.id)
				sum += ticket.rating * ticket.size
				count += ticket.size

				for _, user in entries[ticket.id].users do
					table.insert(teams[index], user)
				end
			end
		end

		const match: boards.Match = {
			id = HttpService:GenerateGUID(false),
			queue = self._config.name,
			teams = teams,
			rating = sum / count,
			created = now,
		}

		table.insert(making, Future.new(function(pass: () -> ())
			if boards.take(self._board, ids, match) then
				players -= count
				for _, id in ids do
					table.insert(waits, now - entries[id].joined)
				end
			end

			pass()
		end))
	end

	for _, one in making :: { any } do
		one:await()
	end

	const before = boards.read_stats(self._board)
	local wait = if before then before.wait else 0

	for _, waited in waits do
		wait = if wait == 0 then waited else wait + (waited - wait) * WAIT_WEIGHT
	end

	boards.write_stats(self._board, { players = players, wait = wait })
	return waits
end

--[=[
	@within MatchQueue
	@method join
	@param players Player | { Player } -- a party stays in the same team
	@param rating number? -- 0 by default
	@return QueueTicket
	@error "join needs a Player or a list of them"
	@error "is already in a queue"
	@error "a team takes" -- the party is bigger than a team

	puts a player or a party in the queue, and returns their [QueueTicket]. they
	are sent to the server of their match as soon as there is one. it ends on
	its own if one of them leaves

	the rating of a party is up to the game: their average, or a bit more since
	they play together. when every match is fine, leave it out

	```lua
	local ticket = ranked:join({ player, friend }, 1250)
	```
]=]
function MatchQueue.join(self: Self, players: Player | { Player }, rating: number?): any
	const list: { Player } = if typeof(players) == "Instance"
		then { players :: Player }
		elseif type(players) == "table" then table.clone(players :: any)
		else {}
	if #list == 0 then
		error(`[Matchmaking] join needs a Player or a list of them, got {typeof(players)}`, 2)
	end

	for index, player in list :: { any } do
		if typeof(player) ~= "Instance" or not (player :: any):IsA("Player") then
			error(`[Matchmaking] join needs a Player or a list of them, got {typeof(player)}`, 2)
		elseif tickets.find(player) then
			error(`[Matchmaking] {player.Name} is already in a queue`, 2)
		elseif table.find(list, player) ~= index then
			error(`[Matchmaking] {player.Name} is twice in the party`, 2)
		end
	end

	const size = self._config.settings.size
	if #list > size then
		error(`[Matchmaking] a team takes {size} players, the party has {#list}`, 2)
	elseif rating ~= nil and (type(rating) ~= "number" or rating ~= rating or math.abs(rating) == math.huge) then
		error(`[Matchmaking] join needs a rating that is a number, got {tostring(rating)}`, 2)
	end

	const portal = self._config.portal
	local send = nil

	if portal then
		send = function(match: tickets.MatchInfo, sent: { Player }): (boolean, string?)
			const data = if self._config.data then self._config.data(match) else nil
			const result = portal:reserve(match.id):send(sent, data):await()
			const failure = result.failed[1]

			return failure == nil, if failure then failure.message else nil
		end
	end

	return tickets.new(self._board, HttpService:GenerateGUID(false), list, rating or 0, send)
end

--[=[
	@within MatchQueue
	@method get_info
	@return Future<QueueInfo>
	@yields

	returns a `Future` of how many players wait in every server, and how many
	seconds the last ones waited on average, to show next to the button. it is
	a few seconds old
]=]
function MatchQueue.get_info(self: Self): Future<QueueInfo>
	return Future.new(function(pass: (QueueInfo) -> ())
		const stats = boards.read_stats(self._board)
		pass(table.freeze({
			players = if stats then stats.players else 0,
			wait = if stats then stats.wait else 0,
		}) :: any)
	end) :: any
end

--[=[
	@within MatchQueue
	@method get_name
	@return string

	returns the name it was built with
]=]
function MatchQueue.get_name(self: Self): string
	return self._config.name
end

function MatchQueue.__tostring(self: Self): string
	return `MatchQueue({self._config.name})`
end

const queue = {}

function queue.new(config: Config, service: () -> any): Self
	const self: Self = setmetatable({ _config = config, _board = boards.new(service, config.name) }, MatchQueue) :: any

	local role = Global.new(`Matchmaking {config.name}`)

	if config.mock ~= nil then
		role = role:set_mock(config.mock)
	end

	role:build():lead(function(void: any)
		local leading = true
		void:add(function()
			leading = false
		end)

		local quiet = false
		while leading do
			const ok, why = pcall(run_round, self)
			if not ok and not quiet then
				warn(`[Matchmaking] the queue {config.name} cannot be reached, still trying: {why}`)
			end

			quiet = not ok
			task.wait(ROUND)
		end
	end)

	return self
end

queue.run_round = run_round

return queue

--!strict

const clock = require("./clock")

export type Entry = {
	server: string,
	joined: number,
	seen: number,
	rating: number,
	users: { number },
	cancelled: boolean?,
	match: string?,
	held: number?,
}

export type Match = {
	id: string,
	queue: string,
	teams: { { number } },
	rating: number,
	created: number,
}

export type Stats = { players: number, wait: number }

type Maps = { tickets: any, matches: any, stats: any }

export type Board = {
	name: string,
	_service: () -> any,
	_maps: Maps?,
}

const TICKET_LIFETIME = 45
const STATS_LIFETIME = 60

const MATCH_LIFETIME = 6 * 3600

const HOLD_TIME = 15

const HOLD_LIMIT = 8

const STALE = 30

const PAGE = 200
const PAGES = 5

const board = {}

function board.new(service: () -> any, name: string): Board
	return { name = name, _service = service, _maps = nil }
end

const function maps_of(self: Board): Maps
	const known = self._maps
	if known then
		return known
	end

	const service = self._service()
	const maps: Maps = {
		tickets = service:GetSortedMap(`EveryMatchmaking/{self.name}`),
		matches = service:GetHashMap("EveryMatches"),
		stats = service:GetHashMap("EveryMatchmakingStats"),
	}

	self._maps = maps
	return maps
end

const function is_held(entry: Entry, now: number): boolean
	return entry.match ~= nil and now - (entry.held or 0) < HOLD_TIME
end

function board.renew(self: Board, id: string, fresh: Entry): Entry
	return (maps_of(self).tickets:UpdateAsync(id, function(entry: Entry?): (Entry, number)
		const kept = entry or fresh
		kept.seen = clock.now()

		return kept, kept.joined
	end, TICKET_LIFETIME))
end

function board.read(self: Board, id: string): Entry?
	return (maps_of(self).tickets:GetAsync(id))
end

function board.remove(self: Board, id: string)
	maps_of(self).tickets:RemoveAsync(id)
end

function board.cancel(self: Board, id: string): boolean
	local cancelled = true
	maps_of(self).tickets:UpdateAsync(id, function(entry: Entry?): (Entry?, number?)
		cancelled = true

		if not entry then
			return nil, nil
		elseif is_held(entry, clock.now()) then
			cancelled = false
			return nil, nil
		end

		entry.cancelled = true
		return entry, entry.joined
	end, TICKET_LIFETIME)

	return cancelled
end

function board.list(self: Board): { { id: string, entry: Entry } }
	const now = clock.now()
	const free = {}
	local after: any = nil

	for _ = 1, PAGES do
		const page = maps_of(self).tickets:GetRangeAsync(Enum.SortDirection.Ascending, PAGE, after)
		for _, item in page do
			const entry: Entry = item.value
			if not entry.cancelled and not is_held(entry, now) and now - entry.seen < STALE then
				table.insert(free, { id = item.key, entry = entry })
			end
		end

		if #page < PAGE then
			break
		end

		const last = page[#page]
		after = { key = last.key, sortKey = last.sortKey }
	end

	return free
end

const function hold(self: Board, id: string, match_id: string): boolean
	local held = false
	maps_of(self).tickets:UpdateAsync(id, function(entry: Entry?): (Entry?, number?)
		held = false
		const now = clock.now()

		if not entry or entry.cancelled or is_held(entry, now) then
			return nil, nil
		end

		held = true
		entry.match = match_id
		entry.held = now

		return entry, entry.joined
	end, TICKET_LIFETIME)

	return held
end

const function release(self: Board, id: string, match_id: string)
	maps_of(self).tickets:UpdateAsync(id, function(entry: Entry?): (Entry?, number?)
		if not entry or entry.match ~= match_id then
			return nil, nil
		end

		entry.match = nil
		entry.held = nil

		return entry, entry.joined
	end, TICKET_LIFETIME)
end

function board.take(self: Board, ids: { string }, match: Match): boolean
	const started = clock.now()
	const held = {}
	const ok, taken = pcall(function(): boolean
		for _, id in ids do
			if not hold(self, id, match.id) then
				return false
			end

			table.insert(held, id)
		end

		if clock.now() - started > HOLD_LIMIT then
			return false
		end

		maps_of(self).matches:SetAsync(match.id, match, MATCH_LIFETIME)
		return true
	end)

	if ok and taken then
		return true
	elseif not ok and #held == #ids then
		return false
	end

	for _, id in held do
		pcall(release, self, id, match.id)
	end

	return false
end

function board.read_match(self: Board, id: string): Match?
	return maps_of(self).matches:GetAsync(id)
end

function board.write_stats(self: Board, stats: Stats)
	maps_of(self).stats:SetAsync(self.name, stats, STATS_LIFETIME)
end

function board.read_stats(self: Board): Stats?
	return maps_of(self).stats:GetAsync(self.name)
end

return board

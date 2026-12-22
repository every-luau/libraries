--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local ids = 0
roblox.service("HttpService", nil, {
	GenerateGUID = function()
		ids += 1
		return `id{ids}`
	end,
})
local mock = require("../src/mock")
-- the queues here use set_mock, and Global and the arena the service itself
local store, real = mock.shared, mock.new()
roblox.service("MemoryStoreService", nil, { GetHashMap = real.GetHashMap, GetSortedMap = real.GetSortedMap })
local boards = require("../src/board")
local Matchmaking = require("../src")

-- a portal that keeps who it sent where
local function new_portal(fails)
	local portal = { sent = {} }
	function portal:reserve(id)
		return {
			send = function(_, players, data)
				for _, player in players do
					table.insert(portal.sent, `{player.Name} {id}`)
				end
				portal.data = data
				return {
					await = function()
						return { sent = players, failed = if fails then { { message = "full" } } else {} }
					end,
				}
			end,
		}
	end
	return portal
end

-- a ticket of another server
local function elsewhere(queue, id, users, rating)
	boards.renew(
		boards.new(function()
			return store
		end, queue),
		id,
		{ server = "other", joined = roblox.now(), seen = 0, rating = rating or 0, users = users }
	)
end

describe("a queue", function()
	it("matches two players and sends them to the same server", function()
		local portal = new_portal()
		local queue = Matchmaking.new("Duel"):set_teams(2, 1):set_portal(portal):set_mock(true):build()
		local ann, bob = roblox.join("Ann"), roblox.join("Bob")
		local log = {}
		local one = queue:join(ann, 1000)
		one.changed:connect(function(status)
			table.insert(log, status)
		end)
		expect(Matchmaking.find_ticket(ann)).toBe(one)
		roblox.advance(8)
		expect(queue:get_info():await().players).toBe(1)
		local two = queue:join(bob, 1100)
		roblox.advance(10)
		expect(table.concat(log, " ")).toBe("matched sent")
		expect(two:get_status()).toBe("sent")
		expect(one:get_match().id).toBe(two:get_match().id)
		expect(#portal.sent).toBe(2)
		expect(Matchmaking.find_ticket(ann)).toBe(nil)
		expect(queue:get_info():await().players).toBe(0)
		expect(queue:get_info():await().wait > 0).toBe(true)
		roblox.leave(ann)
		roblox.leave(bob)
	end)

	it("matches with a ticket of another server", function()
		local queue = Matchmaking.new("Cross"):set_teams(2, 1):set_mock(true):build()
		local ann = roblox.join("Ann")
		elsewhere("Cross", "far", { 777 })
		local ticket = queue:join(ann)
		local got
		ticket.matched:connect(function(match)
			got = match
		end)
		roblox.advance(10)
		expect(ticket:get_status()).toBe("matched")
		expect(got.queue).toBe("Cross")
		expect(got.teams[1][1] + got.teams[2][1]).toBe(777 + ann.UserId)
		-- the other server finds the same match
		local board = boards.new(function()
			return store
		end, "Cross")
		expect(boards.read(board, "far").match).toBe(got.id)
		roblox.leave(ann)
	end)

	it("cancels, or says it is too late", function()
		local queue = Matchmaking.new("Cancel"):set_teams(2, 1):set_mock(true):build()
		local ann = roblox.join("Ann")
		local ticket = queue:join(ann)
		roblox.advance(4)
		expect(ticket:cancel():await()).toBe(true)
		expect(ticket:get_status()).toBe("cancelled")
		elsewhere("Cancel", "far", { 777 })
		roblox.advance(10)
		expect(ticket:get_match()).toBe(nil)

		local again = queue:join(ann)
		roblox.flush() -- its ticket is written, and the leader takes it
		roblox.advance(2.9)
		if again:get_status() == "searching" then
			expect(again:cancel():await()).toBe(false)
		end
		roblox.advance(5)
		expect(again:get_status()).toBe("matched")
		expect(again:cancel():await()).toBe(false)
		roblox.leave(ann)
	end)

	it("drops a party when one of them leaves", function()
		local queue = Matchmaking.new("Party"):set_teams(2, 2):set_mock(true):build()
		local ann, bob = roblox.join("Ann"), roblox.join("Bob")
		local ticket = queue:join({ ann, bob }, 10)
		roblox.advance(4)
		roblox.leave(bob)
		local status, why = ticket:get_status()
		expect(`{status}: {why}`).toBe("cancelled: Bob left")
		expect(Matchmaking.find_ticket(ann)).toBe(nil)
		roblox.leave(ann)
	end)

	it("keeps its ticket alive for as long as it waits", function()
		local queue = Matchmaking.new("Long"):set_teams(2, 1):set_mock(true):build()
		local ann = roblox.join("Ann")
		local ticket = queue:join(ann)
		roblox.advance(300)
		expect(ticket:get_status()).toBe("searching")
		expect(ticket:get_wait()).toBe(300)
		elsewhere("Long", "far", { 777 })
		roblox.advance(10)
		expect(ticket:get_status()).toBe("matched")
		roblox.leave(ann)
	end)

	it("leaves out the tickets of a server that crashed", function()
		local queue = Matchmaking.new("Crash"):set_teams(2, 1):set_mock(true):build()
		elsewhere("Crash", "dead", { 777 })
		roblox.advance(32)
		local ann = roblox.join("Ann")
		local ticket = queue:join(ann)
		roblox.advance(8)
		expect(ticket:get_status()).toBe("searching")
		roblox.leave(ann)
	end)

	it("goes on after MemoryStore fails", function()
		local queue = Matchmaking.new("Down"):set_teams(1, 1):set_mock(true):build()
		local ann = roblox.join("Ann")
		store:fail(4)
		local ticket = queue:join(ann)
		roblox.advance(30)
		expect(ticket:get_status()).toBe("matched")
		roblox.leave(ann)
	end)

	it("says when a player could not be sent", function()
		local portal = new_portal(true)
		local queue = Matchmaking.new("Full")
			:set_teams(1, 1)
			:set_portal(portal)
			:set_data(function(match)
				return { mode = match.queue }
			end)
			:set_mock(true)
			:build()
		local ann = roblox.join("Ann")
		local ticket = queue:join(ann)
		roblox.advance(10)
		expect(table.concat({ ticket:get_status() }, ": ")).toBe("failed: full")
		expect(portal.data.mode).toBe("Full")
		expect(Matchmaking.find_ticket(ann)).toBe(nil)
		roblox.leave(ann)
	end)

	it("says what is wrong", function()
		local queue = Matchmaking.new("Wrong"):set_teams(2, 1):set_mock(true):build()
		local ann, bob = roblox.join("Ann"), roblox.join("Bob")
		local function message(callback)
			return roblox.throws(callback)
		end
		expect(message(function()
			queue:join({ ann, bob })
		end)).toBe("[Matchmaking] a team takes 1 players, the party has 2")
		expect(message(function()
			queue:join(5)
		end)).toBe("[Matchmaking] join needs a Player or a list of them, got number")
		expect(message(function()
			queue:join(ann, 0 / 0)
		end)).toBe("[Matchmaking] join needs a rating that is a number, got nan")
		queue:join(ann)
		expect(message(function()
			queue:join(ann)
		end)).toBe("[Matchmaking] Ann is already in a queue")
		expect(message(function()
			Matchmaking.new("Other"):build()
		end)).toBe("[Matchmaking] the queue Other needs set_teams")
		expect(message(function()
			Matchmaking.new("Wrong"):set_teams(1, 1):build()
		end)).toBe("[Matchmaking] the queue Wrong is already built, use that one")
		roblox.leave(ann)
		roblox.leave(bob)
	end)
end)

describe("two leaders at once", function()
	it("never give a ticket to two matches", function()
		local board = boards.new(function()
			return store
		end, "Race")
		elsewhere("Race", "a", { 1 })
		elsewhere("Race", "b", { 2 })
		elsewhere("Race", "c", { 3 })
		local function match(id)
			return { id = id, queue = "Race", teams = {}, rating = 0, created = 0 }
		end
		expect(boards.take(board, { "a", "b" }, match("m1"))).toBe(true)
		expect(boards.take(board, { "c", "b" }, match("m2"))).toBe(false)
		expect(boards.read_match(board, "m2")).toBe(nil)
		-- c is free again
		expect(boards.read(board, "c").match).toBe(nil)
		expect(boards.cancel(board, "b")).toBe(false)
		expect(boards.cancel(board, "c")).toBe(true)
		expect(boards.take(board, { "c" }, match("m3"))).toBe(false)
	end)
end)

describe("in the arena", function()
	it("is nil in a public server", function()
		expect(Matchmaking.get_match():await()).toBe(nil)
	end)

	it("reads the match and the team of each player", function()
		game.PrivateServerId = "arena"
		real:GetHashMap("EveryMatches"):SetAsync("arena", { id = "arena", teams = { { 5 }, { 6, 7 } } }, 100)
		expect(Matchmaking.get_match():await().id).toBe("arena")
		expect(Matchmaking.get_team(7):await()).toBe(2)
		expect(Matchmaking.get_team(8):await()).toBe(nil)
	end)
end)

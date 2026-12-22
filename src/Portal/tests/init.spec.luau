--!nonstrict
-- init.spec.luau checks Portal against the stand-in engine of roblox.luau.
-- Each test sends players, then plays what Roblox does with them, and reads
-- the result. The servers of other places are entries written straight into
-- the memory store Portal falls back to.

local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Portal = require("../src")
local mock = require("../src/mock")

-- the place the tests send players to
local ARENA = 200

-- throws returns the message `callback` errors with, without its position.
local function throws(callback: () -> ()): string?
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	return (string.gsub(tostring(err), "^[^\n]-:%d+: ", ""))
end

-- result returns what a future resolved with, or its status before that.
local function result(future: any): any
	if future:get_status() ~= "resolved" then
		return future:get_status()
	end
	return future:unwrap()
end

-- reasons lists why the players of a result were not sent.
local function reasons(future: any): string
	local found = {}
	for _, failure in result(future).failed do
		table.insert(found, failure.reason)
	end
	return table.concat(found, " ")
end

-- list_server writes the entry of a server of `place`, as Portal does there.
local function list_server(place: number, id: string, entry: any?)
	local value = {
		players = 5,
		max_players = 20,
		place_version = 1,
		kind = "public",
		private_id = "",
		open = true,
	}
	for key, inner in entry or {} do
		value[key] = inner
	end
	mock:GetSortedMap(`EveryPortal_{place}`):SetAsync(id, value, 90, value.started or 0)
end

-- fresh resets the engine and the store, and returns a portal to the arena.
local function fresh(): any
	roblox.reset()
	mock.clear()
	return Portal.new(ARENA):build()
end

-- level_schema is a schema with the one method Portal needs.
local level_schema = {
	check = function(_, value)
		if type(value) == "table" and type(value.level) == "number" then
			return true
		end
		return false, "level must be a number"
	end,
}

describe("Portal:send", function()
	-- the result must wait for the player to leave: TeleportAsync returning only
	-- means that Roblox took the request.
	it("resolves once the player left", function()
		local arena = fresh()
		local player = roblox.join()
		local sending = arena:send(player, { level = 3 })

		expect(result(sending)).toBe("pending")
		expect(#roblox.requests).toBe(1)
		expect(roblox.requests[1].place).toBe(ARENA)
		expect(roblox.requests[1].options:GetTeleportData().level).toBe(3)

		roblox.depart(player)
		expect(result(sending).sent[1]).toBe(player)
		expect(#result(sending).failed).toBe(0)
	end)

	-- a group goes in one request, or Roblox would spread it over servers. the
	-- same player given twice, or by UserId, must not be sent twice.
	it("sends a group together, each player once", function()
		local arena = fresh()
		local a, b = roblox.join(), roblox.join()
		local sending = arena:send({ a, b, a, b.UserId })

		expect(#roblox.requests).toBe(1)
		expect(#roblox.requests[1].players).toBe(2)
		roblox.depart(a)
		expect(result(sending)).toBe("pending")
		roblox.depart(b)
		expect(#result(sending).sent).toBe(2)
	end)

	-- TeleportAsync refuses more than 50 players, so a full server of 120 must
	-- go in three requests and still give one result.
	it("splits more than 50 players", function()
		local arena = fresh()
		local list = {}
		for index = 1, 120 do
			list[index] = roblox.join()
		end
		local sending = arena:send(list)
		expect(#roblox.requests).toBe(3)
		expect(#roblox.requests[3].players).toBe(20)
		roblox.depart(table.unpack(list))
		expect(#result(sending).sent).toBe(120)
	end)

	-- a part is touched many times a second. the second send must not teleport
	-- again, and the player is free again after the first one ends.
	it("refuses a player already being sent", function()
		local arena = fresh()
		local player = roblox.join()
		local first = arena:send(player)
		expect(reasons(arena:send(player))).toBe("busy")
		expect(#roblox.requests).toBe(1)

		roblox.fail(player, "Unauthorized")
		expect(reasons(first)).toBe("refused")
		arena:send(player)
		expect(#roblox.requests).toBe(2)
	end)

	-- lists can be empty or hold players who just left, and neither is a
	-- mistake of the game: both resolve at once without a request.
	it("takes an empty list and players who left", function()
		local arena = fresh()
		local player = roblox.join()
		roblox.depart(player)
		expect(#result(arena:send({})).sent).toBe(0)
		expect(reasons(arena:send({ player, 999_999 }))).toBe("left left")
		expect(#roblox.requests).toBe(0)
	end)

	-- a wrong argument must error at the call, before anyone is on a trip, and
	-- say which item of the list is wrong.
	it("throws on what is not a player", function()
		local arena = fresh()
		expect(throws(function()
			arena:send("Bob")
		end)).toBe("Portal:send needs a Player, a User, a UserId or a list of them, got string")
		expect(throws(function()
			arena:send({ roblox.join(), "Bob" })
		end)).toBe("Portal:send needs a list of players, item 2 is a string")
	end)
end)

describe("failures", function()
	-- the request itself can error, for the whole group. it is asked again with
	-- waits of 1 then 2 seconds, without the player who left in between.
	it("asks again when the request errors", function()
		local arena = fresh()
		local a, b = roblox.join(), roblox.join()
		roblox.refuse(2)
		local sending = arena:send({ a, b })
		expect(#roblox.requests).toBe(1)

		roblox.advance(1)
		expect(#roblox.requests).toBe(2)
		roblox.depart(b)
		roblox.advance(1)
		expect(#roblox.requests).toBe(2)
		roblox.advance(1)
		expect(#roblox.requests).toBe(3)
		expect(#roblox.requests[3].players).toBe(1)

		roblox.depart(a)
		expect(result(sending).sent[1]).toBe(a)
		expect(reasons(sending)).toBe("left")
	end)

	-- once the attempts are used the player must be told apart from one still
	-- waiting, and the console must say what Roblox answered.
	it("gives up after the attempts, and warns", function()
		fresh()
		local arena = Portal.new(ARENA):set_attempts(2):build()
		local player = roblox.join()
		roblox.refuse(2, "HTTP 503")
		local sending = arena:send(player)
		roblox.advance(1)

		expect(reasons(sending)).toBe("failed")
		expect(result(sending).failed[1].message).toBe("HTTP 503")
		expect(roblox.warnings[1]).toBe(`[Portal] could not send {player.Name} to place 200: HTTP 503 (failed)`)
		roblox.advance(60)
		expect(#roblox.requests).toBe(2)
	end)

	-- one player of a group can fail alone. the retry uses the options Roblox
	-- gives, which lead to the server the rest of the group joined.
	it("sends a player who failed to the server of the group", function()
		local arena = fresh()
		local a, b = roblox.join(), roblox.join()
		local sending = arena:send({ a, b }, { level = 1 })
		roblox.depart(a)
		roblox.fail(b, "Failure", "job-of-a")
		expect(result(sending)).toBe("pending")

		roblox.advance(1)
		expect(#roblox.requests).toBe(2)
		expect(roblox.requests[2].options.ServerInstanceId).toBe("job-of-a")
		expect(roblox.requests[2].options:GetTeleportData().level).toBe(1)
		roblox.depart(b)
		expect(#result(sending).sent).toBe(2)
	end)

	-- Roblox chose the server, so a full one is not the end: the same options
	-- would fail again, and the player must go to any other server.
	it("looks for another server when the chosen one is full", function()
		local arena = fresh()
		local a, b = roblox.join(), roblox.join()
		arena:send({ a, b })
		roblox.depart(a)
		roblox.fail(b, "GameFull", "job-of-a")
		roblox.advance(1)
		expect(roblox.requests[2].options.ServerInstanceId).toBe("")
	end)

	-- asking again during a flood keeps it going, so the wait is 15 seconds and
	-- not the short one of the other failures.
	it("waits longer when Roblox is flooded", function()
		local arena = fresh()
		local player = roblox.join()
		arena:send(player)
		roblox.fail(player, "Flooded")
		roblox.advance(14)
		expect(#roblox.requests).toBe(1)
		roblox.advance(1)
		expect(#roblox.requests).toBe(2)
	end)

	-- Roblox can lose a request without any event. the player must not stay
	-- busy, and a retry that started later must get its own 60 seconds.
	it("times out a player who neither leaves nor fails", function()
		local arena = fresh()
		local player = roblox.join()
		local sending = arena:send(player)
		roblox.advance(50)
		roblox.fail(player, "Failure")
		roblox.advance(1)
		roblox.advance(58)
		expect(result(sending)).toBe("pending")
		roblox.advance(2)
		expect(reasons(sending)).toBe("timeout")
	end)

	-- other code can teleport players too. its failures are not ours, and must
	-- not start a teleport nobody asked Portal for.
	it("ignores the failures of other teleports", function()
		local arena = fresh()
		local player = roblox.join()
		arena:send(player)
		roblox.fail(player, "GameNotFound")
		roblox.fail(player, "Failure")
		roblox.advance(30)
		expect(#roblox.requests).toBe(1)
	end)
end)

describe("data", function()
	-- the schema runs on both sides: the send throws on a mistake of the game,
	-- and the arrival refuses what a client changed on the way.
	it("is checked by the schema", function()
		fresh()
		local arena = Portal.new(ARENA):set_schema(level_schema):build()
		expect(throws(function()
			arena:send(roblox.join(), { level = "3" })
		end)).toBe("Portal:send got data that does not fit the schema: level must be a number")

		local join = { SourcePlaceId = 100, SourceGameId = 7, TeleportData = { level = "3" } }
		local arrival, why = arena:get_arrival(roblox.join(nil, join))
		expect(arrival).toBe(nil)
		expect(why).toBe("the data does not fit the schema: level must be a number")
	end)

	-- Roblox drops these without an error, so the game would find holes in its
	-- data in another server. each one must name the value that is wrong.
	it("refuses what Roblox would drop", function()
		local arena = fresh()
		local player = roblox.join()
		local loop = {}
		loop.again = loop
		local cases = {
			{ { call = print }, "data/call is a function, Roblox removes it from the data" },
			{ { who = { player } }, "data/who/1 is a Instance, Roblox removes it from the data" },
			{ { scores = { [123] = 4 } }, "data/scores/123 has a number key outside of a list, use tostring on the key" },
			{ { 1, 2, x = 3 }, "data mixes a list and string keys, Roblox only keeps the list" },
			{ { [player] = 1 }, `data/{tostring(player)} has a Instance as its key, only strings and lists can be sent` },
			{ loop, "data/again is a table that contains itself" },
		}
		for _, case in cases do
			expect(throws(function()
				arena:send(player, case[1])
			end)).toBe(`Portal:send cannot send this data: {case[2]}`)
		end
		expect(#roblox.requests).toBe(0)
	end)

	-- one table used in two places is not a loop, and a list in a table with
	-- string keys is fine, so neither must be refused.
	it("takes shared tables and nested lists", function()
		local arena = fresh()
		local shared = { 1, 2, 3 }
		arena:send(roblox.join(), { a = shared, b = { c = shared } })
		expect(#roblox.requests).toBe(1)
	end)
end)

describe("Portal:get_arrival", function()
	-- the match server needs who came together, to wait for the whole team
	-- before it starts. a lone player is their own group.
	it("gives the data, the place and the group", function()
		local arena = fresh()
		local join = { SourcePlaceId = 100, SourceGameId = 7, TeleportData = { level = 3 }, Members = { 1, 2 } }
		local arrival = arena:get_arrival(roblox.join(nil, join))
		expect(arrival.data.level).toBe(3)
		expect(arrival.place_id).toBe(100)
		expect(#arrival.members).toBe(2)

		local lone = roblox.join(nil, { SourcePlaceId = 100, SourceGameId = 7 })
		expect(arena:get_arrival(lone).members[1]).toBe(lone.UserId)
	end)

	-- anyone can make a game that teleports players here with the data they
	-- like, so only the teleports of this game count.
	it("refuses another game and players who did not teleport", function()
		local arena = fresh()
		local _, plain = arena:get_arrival(roblox.join())
		expect(plain).toBe("the player did not come from a teleport")
		local _, foreign = arena:get_arrival(roblox.join(nil, { SourcePlaceId = 9, SourceGameId = 8 }))
		expect(foreign).toBe("the player came from another game, 8")
	end)
end)

describe("Portal:reserve", function()
	-- two sends to one reserved server must use the same id, and the id alone
	-- must lead back there from a server that saved it.
	it("keeps one id for every send", function()
		local arena = fresh()
		local match = arena:reserve()
		match:send(roblox.join())
		match:send(roblox.join())
		arena:reserve(match:get_id()):send(roblox.join())
		expect(#roblox.requests).toBe(3)
		for _, request in roblox.requests do
			expect(request.options.ReservedServerId).toBe(match:get_id())
		end
		expect(arena:reserve():get_id() ~= match:get_id()).toBe(true)
	end)

	-- a reserved server the game chose can be full. another server would split
	-- the match, so the failure is final here, unlike for any server.
	it("fails when it is full", function()
		local arena = fresh()
		local player = roblox.join()
		local sending = arena:reserve():send(player)
		roblox.fail(player, "GameFull")
		expect(reasons(sending)).toBe("full")
		expect(#roblox.warnings).toBe(0)
	end)

	-- the game watches its match from the lobby. before the first player
	-- arrives there is no server, which is nil and not an error.
	it("finds its server in the list", function()
		local arena = fresh()
		local match = arena:reserve()
		expect(result(match:get_server())).toBe(nil)
		list_server(ARENA, "other", { kind = "reserved", private_id = "not it" })
		list_server(ARENA, "job", { kind = "reserved", private_id = match:get_id(), players = 2 })
		expect(result(match:get_server()).id).toBe("job")
		expect(tostring(match)).toBe("ReservedPortal(200)")
	end)
end)

describe("set_private_server", function()
	-- "keep" only matters in a private server a player bought. a reserved one
	-- also has a PrivateServerId, which VipServerId would refuse.
	it("keeps the players of a private server together", function()
		fresh()
		local arena = Portal.new(ARENA):set_private_server("keep"):build()
		arena:send(roblox.join())
		expect(roblox.requests[1].options.VipServerId).toBe("")

		roblox.game.PrivateServerId = "vip"
		arena:send(roblox.join())
		expect(roblox.requests[2].options.VipServerId).toBe("")

		roblox.game.PrivateServerOwnerId = 55
		arena:send(roblox.join())
		expect(roblox.requests[3].options.VipServerId).toBe("vip")
	end)

	-- without this option Roblox can bring a lone player back to the private
	-- server they first joined, when the game wants a public one.
	it("leaves for a public server", function()
		fresh()
		Portal.new(ARENA):set_private_server("leave"):build():send(roblox.join())
		expect(roblox.requests[1].options.ForcePublicServer).toBe(true)
	end)
end)

describe("servers", function()
	-- the list goes to clients in a server browser, so it must not hold the
	-- private id that leads into a reserved server.
	it("lists every server of the place, oldest first", function()
		local arena = fresh()
		list_server(ARENA, "young", { started = 20, info = { mode = "duel" } })
		list_server(ARENA, "old", { started = 10, kind = "reserved", private_id = "secret" })
		list_server(300, "elsewhere")

		local list = result(arena:get_servers())
		expect(#list).toBe(2)
		expect(list[1].id).toBe("old")
		expect(list[2].info.mode).toBe("duel")
		for _, value in list[1] do
			expect(value ~= "secret").toBe(true)
		end
	end)

	-- one request reads 100 entries, so a big game needs the next pages, and no
	-- server must be lost or counted twice between two of them.
	it("reads more than one page", function()
		local arena = fresh()
		for index = 1, 250 do
			list_server(ARENA, `job-{index}`, { started = index // 7 })
		end
		local seen = {}
		for _, server in result(arena:get_servers()) do
			seen[server.id] = (seen[server.id] or 0) + 1
		end
		local count = 0
		for _, times in seen do
			expect(times).toBe(1)
			count += 1
		end
		expect(count).toBe(250)
	end)

	-- a broken MemoryStore must not look like a game with no server, which
	-- would send players to the wrong place.
	it("rejects when MemoryStore fails", function()
		local arena = fresh()
		mock.fail(1)
		local future = arena:get_servers()
		expect(future:get_status()).toBe("rejected")
	end)

	-- a reserved server cannot be joined with its JobId. the id of the list
	-- must lead there anyway, from a Server, a copy of it or its id.
	it("sends to a server by what joins it", function()
		local arena = fresh()
		list_server(ARENA, "job", { kind = "reserved", private_id = "secret" })
		local server = result(arena:get_servers())[1]
		arena:send_to(server, roblox.join())
		arena:send_to(table.clone(server), roblox.join())
		arena:send_to("job", roblox.join())
		for index = 1, 3 do
			expect(roblox.requests[index].options.ReservedServerId).toBe("secret")
		end

		arena:send_to("not listed", roblox.join())
		expect(roblox.requests[4].options.ServerInstanceId).toBe("not listed")
		mock.fail(1)
		arena:send_to("unreadable", roblox.join())
		expect(roblox.requests[5].options.ServerInstanceId).toBe("unreadable")
	end)

	-- matchmaking fills the servers one after the other. it must skip the ones
	-- without room for the group, closed, reserved or refused by the game.
	it("finds the fullest server that fits", function()
		local arena = fresh()
		list_server(ARENA, "empty", { players = 1 })
		list_server(ARENA, "best", { players = 17 })
		list_server(ARENA, "tight", { players = 19 })
		list_server(ARENA, "closed", { players = 18, open = false })
		list_server(ARENA, "match", { players = 18, kind = "reserved", private_id = "x" })

		expect(result(arena:find_server(2)).id).toBe("best")
		expect(result(arena:find_server()).id).toBe("tight")
		expect(result(arena:find_server(1, function(server)
			return server.players < 10
		end)).id).toBe("empty")
		expect(result(arena:find_server(20))).toBe(nil)
	end)
end)

describe("this server", function()
	-- entry returns this server as the others see it.
	local function entry(): any
		for _, server in result(Portal.new(roblox.game.PlaceId):build():get_servers()) do
			if server.id == "here" then
				return server
			end
		end
		return nil
	end

	-- the others choose by what the entry says, so a change must reach it
	-- within 5 seconds, and changes close together in one write.
	it("publishes its players and its info", function()
		fresh()
		roblox.advance(30)
		Portal.set_info({ mode = "duel" })
		Portal.set_open(false)
		roblox.join()
		roblox.advance(5)
		expect(entry().info.mode).toBe("duel")
		expect(entry().open).toBe(false)
		expect(entry().players).toBe(1)
		expect(entry().is_local).toBe(true)
		Portal.set_open(true)
	end)

	-- the entry lasts 90 seconds, so a server nothing happens to must write it
	-- again or it would leave the list while it runs.
	it("stays in the list", function()
		fresh()
		roblox.advance(1000)
		expect(entry() ~= nil).toBe(true)
	end)

	-- the game keeps its table and can change it later. the copy protects the
	-- size limit, which is only checked when the info is set.
	it("copies its info and limits its size", function()
		fresh()
		local info = { round = 1 }
		Portal.set_info(info)
		info.round = 2
		expect(Portal.get_info().round).toBe(1)
		expect(throws(function()
			Portal.set_info({ text = string.rep("a", 3000) })
		end)).toBe("Portal.set_info cannot publish this: it takes 3011 characters of JSON, and 2000 is the most")
		expect(Portal.get_info().round).toBe(1)
		Portal.set_info(nil)
	end)
end)

describe("Portal.follow", function()
	-- the JobId of Roblox does not lead into a reserved server, only the entry
	-- of that server does. a server that is not listed is tried as it is.
	it("joins the server of the target, reserved or not", function()
		fresh()
		roblox.places[5000] = { place = ARENA, id = "job" }
		list_server(ARENA, "job", { kind = "reserved", private_id = "secret" })
		Portal.follow(roblox.join(), 5000)
		expect(roblox.requests[1].place).toBe(ARENA)
		expect(roblox.requests[1].options.ReservedServerId).toBe("secret")

		roblox.places[5001] = { place = 300, id = "plain" }
		Portal.follow(roblox.join(), 5001)
		expect(roblox.requests[2].options.ServerInstanceId).toBe("plain")
	end)

	-- these are answers for a Join button, not errors: no request, no warning,
	-- and the player can be sent again right after.
	it("says why it cannot", function()
		fresh()
		local player = roblox.join()
		expect(reasons(Portal.follow(player, roblox.join()))).toBe("here")
		expect(reasons(Portal.follow(player, 5000))).toBe("offline")
		roblox.places[5000] = { place = ARENA, id = "job" }
		list_server(ARENA, "job", { open = false })
		expect(reasons(Portal.follow(player, 5000))).toBe("closed")
		expect(#roblox.requests).toBe(0)
		expect(#roblox.warnings).toBe(0)
	end)
end)

describe("Portal.get_party", function()
	-- a party must go in one send to stay together. a player without a party has
	-- an empty id, which every other one shares and must not group them.
	it("gives the party, or the player alone", function()
		fresh()
		local a, b, lone = roblox.join("p1"), roblox.join("p1"), roblox.join()
		roblox.join()
		expect(#Portal.get_party(a)).toBe(2)
		expect(table.find(Portal.get_party(a), b) ~= nil).toBe(true)
		expect(#Portal.get_party(lone)).toBe(1)
	end)
end)

describe("settings and sides", function()
	-- a wrong setting must stop the server when it starts, not the first player
	-- who touches the portal an hour later.
	it("throws on bad settings", function()
		fresh()
		expect(throws(function()
			Portal.new(1.5)
		end)).toBe("Portal.new needs the id of a place, a whole number above 0, got 1.5")
		expect(throws(function()
			Portal.new(ARENA):set_attempts(0)
		end)).toBe("set_attempts takes a whole number from 1 to 10, got 0")
		expect(throws(function()
			Portal.new(ARENA):set_private_server("stay" :: any)
		end)).toBe("set_private_server takes keep or leave, got stay")
		expect(throws(function()
			Portal.new(ARENA):set_schema({} :: any)
		end)).toBe("set_schema takes a schema made with Schema")

		local draft = Portal.new(ARENA)
		expect(Portal.is(draft)).toBe(false)
		expect(Portal.is(draft:build())).toBe(true)
		expect(throws(function()
			draft:set_attempts(3)
		end)).toBe("set_attempts comes before build, this portal to place 200 is built already")
	end)

	-- clients can require the module for the loading screen only. the rest must
	-- name its side instead of failing inside a service.
	it("tells the sides apart", function()
		fresh()
		expect(throws(function()
			Portal.get_screen()
		end)).toBe("Portal.get_screen is for clients")

		roblox.set_side("client")
		expect(throws(function()
			Portal.new(ARENA)
		end)).toBe("Portal.new is for the server")
		local screen = roblox.new_screen()
		Portal.set_screen(screen)
		expect(Portal.get_screen()).toBe(screen)
		roblox.set_side("server")
	end)
end)

describe("closing", function()
	-- last, since nothing is published after it. players would be sent to a
	-- closed server until its entry ends, and a write that was waiting must not
	-- bring the entry back.
	it("leaves the list for good", function()
		local here = Portal.new(roblox.game.PlaceId):build()
		fresh()
		roblox.advance(30)
		expect(#result(here:get_servers())).toBe(1)
		Portal.set_info({ last = true })
		roblox.close()
		roblox.advance(60)
		expect(#result(here:get_servers())).toBe(0)
	end)
end)

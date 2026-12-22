--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local clock = require("../src/clock")
local mock = require("../src/mock")
local Leaderboard = require("../src")

clock.now = function()
	return roblox.now() * 1000
end

-- the rows a board saved under its key
local function stored(name: string)
	return roblox.unpack(mock.read("global", name)).s
end

local names = 0
local function unique(): string
	names += 1
	return `Board{names}`
end

local function builder(name: string?)
	return Leaderboard.new(name or unique()):set_mock(true)
end

-- what a future resolved with, or its status while it is not resolved
local function result(future: any): any
	if future:get_status() ~= "resolved" then
		return future:get_status()
	end
	return future:unwrap()
end

local function step(seconds: number?)
	roblox.advance(seconds or 0.1)
	roblox.flush()
end

-- the message `callback` threw, without the position `error` puts in front
local function throws(callback: () -> ()): string?
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	local message = tostring(err)
	return string.match(message, "^[^\n]-:%d+: (.*)$") or message
end

-- the user ids on the board, in order
local function ranking(board): { number }
	local ids = {}
	for _, score in result(board:get_scores()) do
		table.insert(ids, score.user_id)
	end
	return ids
end

local users = 100
local function player(country: string?)
	users += 1
	return roblox.player(users, country)
end

describe("submit", function()
	it("ranks the highest first by default, one score per player, the best one", function()
		local board = builder():build()
		local a, b, c = player(), player(), player()
		board:submit(a, 10)
		board:submit(b, 30)
		board:submit(c, 20)
		step()
		local worse = board:submit(b, 5)
		local better = board:submit(a, 40)
		step()

		expect(result(worse)).toBe(false)
		expect(result(better)).toBe(true)
		local ids = ranking(board)
		expect(#ids).toBe(3)
		expect(ids[1]).toBe(a.UserId)
		expect(ids[2]).toBe(b.UserId)
		expect(ids[3]).toBe(c.UserId)
		expect(result(board:get_score(b)).value).toBe(30)
	end)

	it("ranks the lowest first with ascending, and equal values by who got there first", function()
		local board = builder():set_order("ascending"):build()
		local a, b, c = player(), player(), player()
		board:submit(a, 50)
		step(1)
		board:submit(b, 50)
		step(1)
		board:submit(c, 20)
		step()

		local ids = ranking(board)
		expect(ids[1]).toBe(c.UserId)
		expect(ids[2]).toBe(a.UserId)
		expect(ids[3]).toBe(b.UserId)
	end)

	it("drops a number under the min or over the max", function()
		local board = builder():set_min_value(10):set_max_value(100):build()
		local a = player()
		expect(result(board:submit(a, 5))).toBe(false)
		expect(result(board:submit(a, 500))).toBe(false)
		local kept = board:submit(a, 50)
		step()
		expect(result(kept)).toBe(true)
	end)

	it("keeps the latest with set_keep", function()
		local board = builder():set_keep("latest"):build()
		local a = player()
		board:submit(a, 100)
		step()
		local lower = board:submit(a, 20)
		step()
		expect(result(lower)).toBe(true)
		expect(result(board:get_score(a)).value).toBe(20)
	end)

	it("ranks anything with an order function, and saves the data given", function()
		local board = builder()
			:set_order(function(x, y)
				if x.value.deaths ~= y.value.deaths then
					return x.value.deaths < y.value.deaths
				end
				return x.value.time < y.value.time
			end)
			:build()
		local a, b = player(), player()
		board:submit(a, { deaths = 2, time = 60 }, { map = "IceCave" })
		board:submit(b, { deaths = 0, time = 90 })
		step()

		local scores = result(board:get_scores())
		expect(scores[1].user_id).toBe(b.UserId)
		expect(scores[2].data.map).toBe("IceCave")
		expect(table.isfrozen(scores[2])).toBe(true)
		local row = stored(board:get_name())[2]
		expect(row[1]).toBe(scores[2].user_id)
		expect(row[4]).toBe("")
		expect(row[5].map).toBe("IceCave")
	end)

	it("throws on a value the order cannot compare or a DataStore cannot hold", function()
		local board = builder():build()
		local a = player()
		expect(throws(function()
			board:submit(a, "fast")
		end)).toBe(`submit needs a number, the order "descending" compares numbers, got string`)
		expect(throws(function()
			board:submit(a, 0 / 0)
		end)).toBe("submit got a value that cannot be saved in a DataStore: nan")
		expect(throws(function()
			board:submit(a, 1, { callback = print })
		end)).toBe("submit takes data as a table that can be saved in a DataStore, got table")
		expect(throws(function()
			board:submit("someone", 1)
		end)).toBe("submit needs a Player, a User or a UserId, got string")
	end)

	it("takes a UserId of someone who is not in the server", function()
		local board = builder():build()
		local kept = board:submit(999_999, 10)
		step()
		expect(result(kept)).toBe(true)
		expect(result(board:get_rank(999_999))).toBe(1)
	end)
end)

describe("writes", function()
	it("writes the submits of one frame in one request", function()
		local board = builder():build()
		local first = board:submit(player(), 1)
		local second = board:submit(player(), 2)
		expect(result(first)).toBe("pending")
		expect(mock.read("global", board:get_name())).toBe(nil)
		step()
		expect(result(first)).toBe(true)
		expect(result(second)).toBe(true)
		expect(#stored(board:get_name())).toBe(2)
	end)

	it("waits for the save delay, unless save writes now", function()
		local board = builder():set_save_delay(60):build()
		local submitted = board:submit(player(), 1)
		step(30)
		expect(result(submitted)).toBe("pending")
		step(31)
		expect(result(submitted)).toBe(true)

		local later = board:submit(player(), 2)
		local saved = board:save()
		step()
		expect(result(later)).toBe(true)
		expect(result(saved)).toBe(true)
	end)

	it("cuts past the max scores, and says the cut submit was not kept", function()
		local board = builder():set_max_scores(2):build()
		board:submit(player(), 30)
		board:submit(player(), 20)
		step()
		local cut = board:submit(player(), 10)
		local kept = board:submit(player(), 40)
		step()
		expect(result(cut)).toBe(false)
		expect(result(kept)).toBe(true)
		expect(#ranking(board)).toBe(2)
	end)

	it("folds in what another server wrote during a conflict", function()
		local board = builder():build()
		local name = board:get_name()
		local mine = player()
		mock.conflict(1, function()
			return roblox.pack({ { 5, 99, 0, "" } })
		end)
		board:submit(mine, 10)
		step()
		local ids = ranking(board)
		expect(#ids).toBe(2)
		expect(ids[1]).toBe(5)
		expect(#stored(name)).toBe(2)
	end)

	it("does not write a score that cannot get on the board", function()
		local board = builder():set_max_scores(2):build()
		local a, b, c = player(), player(), player()
		board:submit(a, 10)
		board:submit(b, 20)
		step()

		-- every request would fail: a write would reject
		mock.fail(100)
		local worse = board:submit(a, 5)
		local last = board:submit(c, 10)
		step(10)
		mock.fail(0)
		expect(result(worse)).toBe(false)
		expect(result(last)).toBe(false)
		expect(ranking(board)).toEqual({ b.UserId, a.UserId })
	end)

	it("rejects with the reason when the DataStore fails, and fires failed", function()
		local board = builder():build()
		local reasons = {}
		board.failed:connect(function(reason)
			table.insert(reasons, reason)
		end)
		mock.fail(4)
		local submitted = board:submit(player(), 1)
		step()
		step(10)
		expect(submitted:get_status()).toBe("rejected")
		expect(reasons[1]).toBe("datastore")
	end)
end)

describe("countries and before_save", function()
	it("saves the country, asked once per player, and keeps it for a submit from outside", function()
		local board = builder():set_countries(true):build()
		local a = player("FR")
		local before = roblox.country_calls()
		board:submit(a, 1)
		board:submit(a, 2)
		step()
		expect(roblox.country_calls() - before).toBe(1)
		expect(result(board:get_score(a)).country).toBe("FR")

		local user_id = a.UserId
		roblox.leave(a)
		board:submit(user_id, 3)
		step()
		local score = result(board:get_score(user_id))
		expect(score.value).toBe(3)
		expect(score.country).toBe("FR")
	end)

	it("lets before_save change a score or drop it", function()
		local banned = player()
		local board = builder()
			:set_before_save(function(score)
				if score.user_id == banned.UserId then
					return false
				end
				score.data = { level = 7 }
				return true
			end)
			:build()
		local a = player()
		local dropped = board:submit(banned, 100)
		board:submit(a, 1)
		step()
		expect(result(dropped)).toBe(false)
		expect(#ranking(board)).toBe(1)
		expect(result(board:get_score(a)).data.level).toBe(7)
	end)
end)

describe("reads", function()
	it("gives the top, the rank and the score of a player", function()
		local board = builder():build()
		local a, b, c = player(), player(), player()
		board:submit(a, 3)
		board:submit(b, 2)
		board:submit(c, 1)
		step()
		local top = result(board:get_top(2))
		expect(#top).toBe(2)
		expect(top[2].user_id).toBe(b.UserId)
		expect(result(board:get_rank(c))).toBe(3)
		expect(result(board:get_rank(player()))).toBe(nil)
		expect(#result(board:get_top(10))).toBe(3)
	end)

	it("observes right away, then at each change", function()
		local board = builder():build()
		local seen = {}
		board:observe(function(scores)
			table.insert(seen, #scores)
		end)
		step()
		board:submit(player(), 1)
		step()
		expect(#seen).toBe(2)
		expect(seen[1]).toBe(0)
		expect(seen[2]).toBe(1)
	end)

	it("reads what other servers wrote on refresh, and after the refresh time", function()
		local board = builder():set_refresh(30):build()
		local name = board:get_name()
		result(board:get_scores())
		step()

		mock.write("global", name, roblox.pack({ { 7, 5, 0, "" } }))
		board:refresh()
		step()
		expect(ranking(board)[1]).toBe(7)

		mock.write("global", name, roblox.pack({ { 8, 9, 0, "" } }))
		step(31)
		expect(ranking(board)[1]).toBe(8)
	end)

	it("fires record when the first place changes, not on the first read", function()
		local name = unique()
		mock.write("global", name, roblox.pack({ { 1, 50, 0, "" } }))
		local board = builder(name):build()
		local records = {}
		board.record:connect(function(score)
			table.insert(records, score.user_id)
		end)
		result(board:get_scores())
		step()
		local a = player()
		board:submit(a, 10)
		step()
		board:submit(a, 60)
		step()
		expect(#records).toBe(1)
		expect(records[1]).toBe(a.UserId)
	end)

	it("reads a key saved as a JSON buffer with UserId, Value and Country", function()
		local name = unique()
		local text = "legacy board"
		roblox.json(text, {
			{ UserId = 3, Value = 12, Country = "DE", Level = 4 },
			{ UserId = 4, Value = 30, Country = "" },
		})
		mock.write("global", name, buffer.fromstring(text))
		local board = builder(name):build()
		local scores = result(board:get_scores())
		expect(scores[1].user_id).toBe(4)
		expect(scores[1].country).toBe(nil)
		expect(scores[2].country).toBe("DE")
		expect(scores[2].data.Level).toBe(4)

		board:submit(player(), 1)
		step()
		expect(#stored(name)).toBe(3)
		expect(stored(name)[2][4]).toBe("DE")
	end)
end)

describe("remove and clear", function()
	it("removes the score of a player, and the submits waiting", function()
		local board = builder():set_save_delay(60):build()
		local a, b = player(), player()
		board:submit(a, 1)
		board:submit(b, 2)
		board:save()
		step()
		local waiting = board:submit(a, 5)
		local removed = board:remove(a)
		step()
		expect(result(waiting)).toBe(false)
		expect(result(removed)).toBe(true)
		expect(#ranking(board)).toBe(1)
		expect(result(board:remove(a))).toBe(false)
	end)

	it("clears the board", function()
		local board = builder():build()
		board:submit(player(), 1)
		step()
		local cleared = board:clear()
		step()
		expect(result(cleared)).toBe(true)
		expect(#ranking(board)).toBe(0)
		expect(mock.read("global", board:get_name())).toBe(nil)
	end)
end)

-- a tome with what follow uses: pages of players, the committed value of a
-- path, commits, undo and saves
local function fake_tome()
	local observers = {}
	local tome = {}

	function tome.observe(_, callback)
		table.insert(observers, callback)
		return { disconnect = function() end }
	end

	function tome.open(player, values)
		local committed = table.clone(values)
		local before = nil
		local watchers = {}
		local saves = {}
		local page = {}

		function page.get_player()
			return player
		end
		function page.observe(_, path, callback)
			table.insert(watchers, { path = path, callback = callback })
			callback(committed[path], nil)
			return { disconnect = function() end }
		end
		page.saved = {
			connect = function(_, callback)
				table.insert(saves, callback)
				return { disconnect = function() end }
			end,
		}
		function page.commit(path, value)
			before = table.clone(committed)
			committed[path] = value
			for _, watcher in watchers do
				watcher.callback(committed[watcher.path])
			end
		end
		function page.undo()
			committed = before
			for _, watcher in watchers do
				watcher.callback(committed[watcher.path])
			end
		end
		function page.save()
			for _, callback in saves do
				callback({})
			end
		end

		for _, callback in observers do
			callback(page)
		end
		return page
	end

	return tome
end

describe("follow", function()
	it("submits the value of a page when it opens, then after each save that changed it", function()
		local board = builder():build()
		local tome = fake_tome()
		board:follow(tome, "coins")
		step()

		local a = player()
		local page = tome.open(a, { coins = 10 })
		step()
		expect(result(board:get_score(a)).value).toBe(10)

		page.commit("coins", 50)
		step()
		expect(result(board:get_score(a)).value).toBe(10)
		page.save()
		step()
		expect(result(board:get_score(a)).value).toBe(50)

		-- undone before the save, never ranked
		page.commit("coins", 90)
		page.undo()
		page.save()
		step()
		expect(result(board:get_score(a)).value).toBe(50)
	end)

	it("skips a page without a value, and gives data from the page", function()
		local board = builder():set_order("ascending"):build()
		local tome = fake_tome()
		board:follow(tome, "best_time", function()
			return { map = "IceCave" }
		end)
		step()

		local a = player()
		local page = tome.open(a, {})
		step()
		expect(result(board:get_score(a))).toBe(nil)

		page.commit("best_time", 83.4)
		page.save()
		step()
		local score = result(board:get_score(a))
		expect(score.value).toBe(83.4)
		expect(score.data.map).toBe("IceCave")
	end)

	it("throws on something that is not a tome", function()
		expect(throws(function()
			builder():build():follow({}, "coins")
		end)).toBe("follow takes a tome, got table")
	end)
end)

describe("Builder", function()
	it("throws on bad settings and on a second build", function()
		local name = unique()
		builder(name):build()
		expect(throws(function()
			builder(name):build()
		end)).toBe(`the leaderboard "{name}" is built already, build it once and share it`)
		expect(throws(function()
			builder():set_order("biggest")
		end)).toBe(`set_order takes "ascending", "descending" or a function, got biggest`)
		expect(throws(function()
			builder():set_min_value(10):set_max_value(5):build()
		end)).toBe("the min value 10 is over the max value 5")
		expect(throws(function()
			builder():set_refresh(1)
		end)).toBe("set_refresh takes 5 seconds or more, the DataStore would run out of requests, got 1")
		expect(throws(function()
			Leaderboard.new("")
		end)).toBe(`Leaderboard.new takes a name of 1 to 50 characters, got ""`)

		local built = builder()
		built:build()
		expect(throws(function()
			built:set_keep("latest")
		end)).toBe(`set_keep comes before build, the leaderboard "{built._name}" is built already`)
		expect(Leaderboard.is(builder():build())).toBe(true)
	end)
end)

return nil

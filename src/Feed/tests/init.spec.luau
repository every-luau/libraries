--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local closers = {}
game.BindToClose = function(_, callback)
	table.insert(closers, callback)
end

local Feed = require("../src")
local fun = require("../src/fun")
local ranker = require("../src/ranker")
local risk = require("../src/risk")

local CONFIG = { away = 120, win_rate = 0.6 }

-- plays `seconds` of a game, with `each` called every second
local function play(state, from, seconds, each)
	for second = from, from + seconds - 1 do
		if each then
			each(second)
		end
		fun.update(state, CONFIG, second)
	end
	return from + seconds
end

describe("fun", function()
	it("grows with good things, and falls with bad ones", function()
		local good, bad = fun.new(0), fun.new(0)
		play(good, 0, 300, function(second)
			if second % 5 == 0 then
				fun.log(good, 0.5, second)
			end
		end)
		play(bad, 0, 300, function(second)
			if second % 5 == 0 then
				fun.log(bad, -0.5, second)
			end
		end)
		expect(good.fun > 0.75).toBe(true)
		expect(good.mood).toBe("flow")
		expect(bad.fun < 0.4).toBe(true)
		expect(bad.mood).toBe("frustrated")
	end)

	it("compares a player to their own pace", function()
		local calm, busy = fun.new(0), fun.new(0)
		local now = play(calm, 0, 900, function(second)
			if second % 20 == 0 then
				fun.log(calm, 0, second)
			end
		end)
		play(busy, 0, 900, function(second)
			fun.log(busy, 0, second)
		end)
		-- one does 20 times less than the other, and both as usual
		local one, two = fun.read(calm, CONFIG, now).pace, fun.read(busy, CONFIG, now).pace
		expect(math.abs(one - two) < 0.05).toBe(true)
		expect(calm.mood).toBe("calm")

		-- then the busy one does as little as the calm one
		play(busy, now, 150, function(second)
			if second % 20 == 0 then
				fun.log(busy, 0, second)
			end
		end)
		expect(busy.mood).toBe("bored")
	end)

	it("sees someone who does nothing, and who is back", function()
		local state = fun.new(0)
		local now = play(state, 0, 200, function(second)
			fun.log(state, 0.2, second)
		end)
		now = play(state, now, 60)
		expect(state.mood == "away").toBe(false)
		now = play(state, now, 65)
		expect(state.mood).toBe("away")
		expect(state.fun < 0.25).toBe(true)
		fun.log(state, 0, now)
		play(state, now, 1)
		expect(state.mood == "away").toBe(false)
	end)

	it("reads losing streaks, and wins that are too easy", function()
		local function after(results)
			local state = fun.new(0)
			local now = 0
			for _, won in results do
				now = play(state, now, 30, function(second)
					fun.log(state, 0, second)
				end)
				fun.log_match(state, won, now)
			end
			play(state, now, 12, function(second)
				fun.log(state, 0, second)
			end)
			return state.mood
		end
		expect(after({ true, false, true, true, false })).toBe("calm")
		expect(after({ true, true, false, false, false })).toBe("frustrated")
		local wins = table.create(25, true)
		expect(after(wins)).toBe("bored")
	end)
end)

describe("the risk to leave", function()
	it("makes sense before it learned anything", function()
		local model = risk.new()
		local happy, sad = fun.new(0), fun.new(0)
		local now = play(happy, 0, 600, function(second)
			fun.log(happy, 0.5, second)
		end)
		play(sad, 0, 500, function(second)
			fun.log(sad, -0.5, second)
		end)
		play(sad, 500, 100)
		local low = risk.predict(model, risk.features(happy, CONFIG, now))
		local high = risk.predict(model, risk.features(sad, CONFIG, now))
		expect(low < 0.2).toBe(true)
		expect(high > 0.6).toBe(true)
	end)

	it("learns who leaves in this game", function()
		local model = risk.new()
		math.randomseed(1)
		-- here, only losses in a row make players leave
		local function sample()
			local losses = math.random()
			local features = { 1, math.random(), 0, math.random(), losses, math.random(), math.random() }
			return features, losses > 0.6
		end
		local function errors()
			local wrong = 0
			for _ = 1, 500 do
				local features, left = sample()
				if (risk.predict(model, features) > 0.5) ~= left then
					wrong += 1
				end
			end
			return wrong / 500
		end
		local before = errors()
		for _ = 1, 20000 do
			risk.learn(model, sample())
		end
		expect(before > 0.3).toBe(true)
		expect(errors() < 0.15).toBe(true)
	end)

	it("drops a model that is broken", function()
		expect(risk.read({ weights = { 1, 2 }, seen = 3 })).toBe(nil)
		expect(risk.read("x")).toBe(nil)
		expect(risk.read(risk.new()).seen).toBe(0)
	end)
end)

describe("a meter", function()
	local meter = Feed.meter():set_event("kill", 0.5):set_event("death", -0.6):build()

	it("follows players and says when their mood changes", function()
		local ann = roblox.join("Ann")
		local moods = {}
		meter.mood_changed:connect(function(player, mood, old)
			table.insert(moods, `{player.Name} {old} {mood}`)
		end)
		expect(meter:get_mood(ann)).toBe("new")
		for _ = 1, 60 do
			meter:log(ann, "kill")
			roblox.advance(5)
		end
		expect(meter:get_fun(ann) > 0.7).toBe(true)
		expect(meter:get_signals(ann).feeling > 0.8).toBe(true)
		expect(meter:get_risk(ann) < 0.3).toBe(true)
		roblox.advance(150)
		expect(meter:get_mood(ann)).toBe("away")
		expect(moods[1]).toBe("Ann new flow")
		expect(string.find(moods[#moods], "away", 1, true) ~= nil).toBe(true)
		roblox.leave(ann)
	end)

	it("sees a character that moves", function()
		local ann = roblox.join("Ann")
		ann.Character = roblox.new("Part")
		for step = 1, 100 do
			ann.Character.CFrame = CFrame.new(step * 5, 0, 0)
			roblox.advance(2)
		end
		expect(meter:get_mood(ann) == "away").toBe(false)
		roblox.leave(ann)
	end)

	it("says what is wrong", function()
		local ann = roblox.join("Ann")
		expect(roblox.throws(function()
			meter:log(ann, "dance")
		end)).toBe("[Feed] dance is not an event of this meter, add it with set_event")
		expect(roblox.throws(function()
			Feed.meter():set_event("x", 5)
		end)).toBe("[Feed] set_event needs a number from -1 to 1, got 5")
		roblox.leave(ann)
	end)
end)

local RANKER = { exploration = 0.25, variety = 0.2, memory = 7 * 86400 }

describe("the ranking", function()
	local ITEMS = {
		Duel = { pvp = 1, short = 1 },
		Arena = { pvp = 1, team = 1 },
		Tower = { obby = 1, hard = 1 },
		Climb = { obby = 1, short = 1 },
		Farm = { calm = 1, long = 1 },
	}

	local function learn(profile, stats, id, reward, now, times)
		for _ = 1, times or 1 do
			ranker.log(profile, { stats }, id, ITEMS[id], reward, RANKER, now)
		end
	end

	it("gives a new player what everyone enjoys", function()
		local stats = ranker.new_stats()
		for user = 1, 60 do
			local profile = ranker.new_profile(0)
			learn(profile, stats, "Farm", 0.9, user)
			learn(profile, stats, "Duel", 0.5, user)
			learn(profile, stats, "Tower", 0.2, user)
		end
		local new = ranker.new_profile(100)
		local quiet = { exploration = 0, variety = 0, memory = RANKER.memory }
		local items = { Farm = ITEMS.Farm, Duel = ITEMS.Duel, Tower = ITEMS.Tower }
		expect(table.concat(ranker.rank(new, stats, items, 3, quiet, 100), " ")).toBe("Farm Duel Tower")
	end)

	it("learns tastes from tags", function()
		local stats, profile = ranker.new_stats(), ranker.new_profile(0)
		learn(profile, stats, "Tower", 0.95, 0, 3)
		learn(profile, stats, "Farm", 0.1, 0, 3)
		-- never tried, and like the one they enjoy
		local climb = ranker.explain(profile, stats, "Climb", ITEMS.Climb, RANKER, 0)
		local duel = ranker.explain(profile, stats, "Duel", ITEMS.Duel, RANKER, 0)
		expect(climb.taste > 0.05).toBe(true)
		expect(duel.taste).toBe(0)
		expect(climb.score > duel.score).toBe(true)
	end)

	it("finds what the same players enjoy, without a tag", function()
		local stats = ranker.new_stats()
		-- those who love A love B and hate C, the others the other way around
		for user = 1, 40 do
			local fan = user % 2 == 0
			local profile = ranker.new_profile(0)
			for _, entry in { { "A", fan }, { "B", fan }, { "C", not fan } } do
				ranker.log(profile, { stats }, entry[1], {}, if entry[2] then 0.9 else 0.1, RANKER, user)
			end
		end
		local profile = ranker.new_profile(50)
		ranker.log(profile, { stats }, "A", {}, 0.95, RANKER, 50)
		local b = ranker.explain(profile, stats, "B", {}, RANKER, 50)
		local c = ranker.explain(profile, stats, "C", {}, RANKER, 50)
		expect(b.kin > 0.03).toBe(true)
		expect(c.kin < -0.03).toBe(true)
	end)

	it("tires of what was just played, and forgets it", function()
		local stats, profile = ranker.new_stats(), ranker.new_profile(0)
		learn(profile, stats, "Duel", 0.8, 0, 3)
		expect(ranker.explain(profile, stats, "Duel", ITEMS.Duel, RANKER, 0).fatigue > 0.4).toBe(true)
		expect(ranker.explain(profile, stats, "Duel", ITEMS.Duel, RANKER, 3 * 3600).fatigue < 0.02).toBe(true)
		ranker.log_shown(profile, "Farm", 0)
		local shown = ranker.explain(profile, stats, "Farm", ITEMS.Farm, RANKER, 0)
		expect(shown.fatigue > 0.05 and shown.fatigue < 0.2).toBe(true)
		expect(shown.own).toBe(nil)
	end)

	it("is curious about a new item, and mixes the list", function()
		local stats = ranker.new_stats()
		for user = 1, 50 do
			learn(ranker.new_profile(0), stats, "Duel", 0.6, user)
			learn(ranker.new_profile(0), stats, "Arena", 0.59, user)
		end
		local items = { Duel = ITEMS.Duel, Arena = ITEMS.Arena, Farm = ITEMS.Farm }
		local profile = ranker.new_profile(60)
		expect(ranker.rank(profile, stats, items, 1, RANKER, 60)[1]).toBe("Farm")
		-- without curiosity, the two pvp modes still do not follow each other
		local mixed = { exploration = 0, variety = 0.3, memory = RANKER.memory }
		expect(table.concat(ranker.rank(profile, stats, items, 3, mixed, 60), " ")).toBe("Duel Farm Arena")
	end)

	it("beats a fixed list, with players who have tastes", function()
		math.randomseed(7)
		local tags = { "pvp", "obby", "calm" }
		local items = {}
		for index = 1, 12 do
			items[`mode{index}`] = { [tags[index % 3 + 1]] = 1 }
		end
		local stats = ranker.new_stats()
		local ranked, fixed, count = 0, 0, 0
		for user = 1, 60 do
			local loved = tags[math.random(3)]
			local profile = ranker.new_profile(user * 3600)
			local function enjoys(id)
				return if items[id][loved] then 0.85 else 0.25
			end
			for round = 1, 12 do
				local now = user * 3600 + round * 300
				local id = ranker.rank(profile, stats, items, 1, RANKER, now)[1]
				ranker.log(profile, { stats }, id, items[id], enjoys(id), RANKER, now)
				ranked += enjoys(id)
				fixed += enjoys(`mode{round}`)
				count += 1
			end
		end
		-- 0.45 for a list that ignores the player, 0.85 at the very best
		expect(math.abs(fixed / count - 0.45) < 0.01).toBe(true)
		expect(ranked / count > 0.6).toBe(true)
	end)
end)

describe("a feed", function()
	it("learns from how long players stay", function()
		local feed = Feed.new("Stay"):build()
		feed:set_item("Duel", { "pvp" }):set_item("Farm", { "calm" })
		local ann = roblox.join("Ann")
		expect(feed:stop(ann)).toBe(nil)
		feed:start(ann, "Farm")
		roblox.advance(900)
		expect(feed:stop(ann) > 0.7).toBe(true)
		feed:start(ann, "Duel")
		roblox.advance(10)
		feed:start(ann, "Farm") -- stops the duel
		expect(feed:explain(ann, "Duel").own < 0.05).toBe(true)
		roblox.leave(ann)
	end)

	it("learns from the fun of a meter", function()
		local meter = Feed.meter():set_event("good", 1):set_event("bad", -1):build()
		local feed = Feed.new("Fun"):set_meter(meter):build()
		feed:set_item("Duel"):set_item("Farm")
		local ann = roblox.join("Ann")
		local function play_one(id, event)
			feed:start(ann, id)
			for _ = 1, 60 do
				meter:log(ann, event)
				roblox.advance(5)
			end
			return feed:stop(ann)
		end
		local bad, good = play_one("Duel", "bad"), play_one("Farm", "good")
		expect(good > bad + 0.2).toBe(true)
		roblox.leave(ann)
	end)

	it("saves and loads the tastes of a player", function()
		local feed = Feed.new("Save"):build()
		feed:set_item("Duel", { "pvp" }):set_item("Arena", { "pvp" }):set_item("Farm", { "calm" })
		local ann = roblox.join("Ann")
		feed:log(ann, "Duel", 1)
		feed:log(ann, "Duel", 1)
		local saved = feed:get_profile(ann)
		roblox.leave(ann)
		expect(feed:get_profile(ann.UserId).items.Duel ~= nil).toBe(true)
		roblox.advance(61)

		local again = roblox.join("Ann")
		expect(feed:explain(again, "Arena").taste).toBe(0)
		feed:set_profile(again, saved)
		expect(feed:explain(again, "Arena").taste > 0).toBe(true)
		feed:set_profile(again, { tags = { pvp = "x" }, items = 5, all = {} })
		expect(feed:explain(again, "Arena").taste).toBe(0)
		roblox.leave(again)
	end)

	it("shares what servers learn, without counting it twice", function()
		local saved = {}
		local down = false
		local store = {
			GetAsync = function(_, key)
				return saved[key]
			end,
			UpdateAsync = function(_, key, transform)
				if down then
					error("no data today", 0)
				end
				saved[key] = transform(saved[key])
				return saved[key]
			end,
		}
		local one = Feed.new("Shared"):set_store(store):build():set_item("Duel")
		local two = Feed.new("Shared"):set_store(store):build():set_item("Duel")
		one:log(1, "Duel", 1)
		two:log(2, "Duel", 1)
		roblox.advance(800)
		expect(math.abs(saved.Shared.items.Duel.weight - 2) < 0.01).toBe(true)
		roblox.advance(2000)
		expect(math.abs(saved.Shared.items.Duel.weight - 2) < 0.01).toBe(true)

		down = true
		one:log(3, "Duel", 1)
		roblox.advance(500)
		expect(math.abs(saved.Shared.items.Duel.weight - 2) < 0.01).toBe(true)
		down = false
		for _, close in closers do
			close()
		end
		expect(math.abs(saved.Shared.items.Duel.weight - 3) < 0.02).toBe(true)
	end)

	it("says what is wrong", function()
		local feed = Feed.new("Wrong"):build():set_item("Duel")
		expect(roblox.throws(function()
			feed:log(1, "Nope", 1)
		end)).toBe("[Feed] Nope is not an item of Wrong, add it with set_item")
		expect(roblox.throws(function()
			feed:log(1, "Duel", 2)
		end)).toBe("[Feed] log needs a reward from 0 to 1, got 2")
		expect(roblox.throws(function()
			Feed.new("x"):set_store(5)
		end)).toBe("[Feed] set_store needs a DataStore, got number")
	end)
end)

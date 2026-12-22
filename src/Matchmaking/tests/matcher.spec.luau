--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

require("./roblox")
local matcher = require("../src/matcher")

local function settings(teams, size, extra)
	local made = { teams = teams, size = size, range = 100, growth = 10, most = 500, patience = 0 }
	for key, value in extra or {} do
		made[key] = value
	end
	return made
end

local function ticket(id, rating, size, joined)
	return { id = id, rating = rating, size = size or 1, joined = joined or 0 }
end

-- "a b | c d", sorted, for a match
local function show(group)
	local teams = {}
	for index, team in group do
		local ids = {}
		for _, each in team do
			table.insert(ids, each.id)
		end
		table.sort(ids)
		teams[index] = table.concat(ids, " ")
	end
	table.sort(teams)
	return table.concat(teams, " | ")
end

describe("matches", function()
	it("takes the closest ratings around the oldest ticket", function()
		local found = matcher.find({
			ticket("a", 1000, 1, 0),
			ticket("b", 1090, 1, 1),
			ticket("c", 1010, 1, 2),
			ticket("d", 1080, 1, 3),
		}, settings(2, 1), 3)
		expect(#found).toBe(2)
		expect(show(found[1])).toBe("a | c")
		expect(show(found[2])).toBe("b | d")
	end)

	it("widens the range with time", function()
		local list = { ticket("a", 1000), ticket("b", 1300) }
		expect(#matcher.find(list, settings(2, 1), 10)).toBe(0)
		expect(#matcher.find(list, settings(2, 1), 20)).toBe(1)
		-- never over the most
		local far = { ticket("a", 1000), ticket("b", 1600) }
		expect(#matcher.find(far, settings(2, 1), 10000)).toBe(0)
	end)

	it("evens the teams out", function()
		local found = matcher.find({
			ticket("a", 1000),
			ticket("b", 1010),
			ticket("c", 1080),
			ticket("d", 1090),
		}, settings(2, 2), 0)
		expect(show(found[1])).toBe("a d | b c")
		expect(matcher.spread_of(found[1])).toBe(0)
	end)

	it("never splits a party, and tries other ways to fit them", function()
		local found = matcher.find({
			ticket("ab", 1000, 2),
			ticket("cd", 1000, 2),
			ticket("ef", 1000, 2),
			ticket("g", 1050),
			ticket("h", 1050),
		}, settings(2, 3), 0)
		expect(#found).toBe(1)
		expect(show(found[1])).toBe("ab g | cd h")
	end)

	it("waits for a full match, unless a minimum is set", function()
		local list = { ticket("a", 0), ticket("b", 0), ticket("c", 0), ticket("d", 0), ticket("e", 0) }
		expect(#matcher.find(list, settings(2, 4), 100)).toBe(0)
		local small = settings(2, 4, { minimum = 4, patience = 30 })
		expect(#matcher.find(list, small, 29)).toBe(0)
		local found = matcher.find(list, small, 30)
		expect(#found[1][1] + #found[1][2]).toBe(5)
		expect(math.abs(#found[1][1] - #found[1][2])).toBe(1)
	end)

	it("does not make a lone team of two parties that should face each other", function()
		local small = settings(2, 4, { minimum = 4, patience = 0 })
		local found = matcher.find({ ticket("abc", 0, 3), ticket("d", 0) }, small, 0)
		expect(#found).toBe(0) -- 3 against 1
	end)

	it("makes free for alls and groups", function()
		local list = {}
		for index = 1, 12 do
			table.insert(list, ticket(`p{index}`, index))
		end
		expect(#matcher.find(list, settings(12, 1), 0)).toBe(1)
		expect(#matcher.find(list, settings(1, 4), 0)).toBe(3)
	end)

	it("stays quick with a queue that does not fit", function()
		local list = {}
		for index = 1, 300 do
			table.insert(list, ticket(`p{index}`, 0, 2))
		end
		-- parties of 2 never fill teams of 3
		expect(#matcher.find(list, settings(2, 3), 0)).toBe(0)
	end)
end)

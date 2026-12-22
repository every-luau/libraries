--!strict
-- Scores in a Dictionary turned into a ranking, with the teams and a random pick.

local Table = require("../src")

local scores = Table.dictionary({ alice = 12, bob = 30, carl = 7, dana = 30 })
scores:set("carl", scores:get("carl", 0) :: number + 10)

-- Entries turn the dictionary into an Array that can be sorted, best score first, then by name.
local ranking = scores:entries():sort(function(a, b)
	if a.value ~= b.value then
		return a.value > b.value
	end
	return a.key < b.key
end)

for place, entry in ranking:slice(1, 3) do
	print(place, entry.key, entry.value) --> 1 bob 30, 2 dana 30, 3 carl 17
end

print(scores:count(function(score)
	return score >= 15
end)) --> 3

-- Plain tables work with the functions on Table.
local players = {
	{ name = "alice", team = "red" },
	{ name = "bob", team = "blue" },
	{ name = "carl", team = "red" },
}

local teams = Table.group_by(players, function(player)
	return player.team
end)
print(#teams.red, #teams.blue) --> 2 1

-- The same pick with the same seed, on every server.
local mvp = Table.choice(players, Random.new(42))
print(mvp and mvp.name)

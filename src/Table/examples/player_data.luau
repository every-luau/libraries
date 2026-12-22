--!strict
-- Saved data brought up to date with a template, then only what changed sent to the client.

local Table = require("../src")

local TEMPLATE = Table.deep_freeze({
	coins = 0,
	level = 1,
	settings = { music = true, sfx = true },
	inventory = {},
})

-- What the data store gave back, saved before `sfx` and `inventory` existed.
local saved = { coins = 120, level = 4, settings = { music = false }, pet = "cat" }

-- New keys come from the template, the keys the player already had are kept.
local data = Table.reconcile(saved, TEMPLATE)
print(Table.repr(data))

-- Only the keys that changed, to replicate as little as possible.
local before = Table.copy(data, true)
data.coins += 30
table.insert(data.inventory, "sword")
print(Table.repr(Table.difference(data, before), { pretty = false }))
--> { coins = 150, inventory = { "sword" } }

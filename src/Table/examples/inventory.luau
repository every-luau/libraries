--!strict
-- An inventory kept in an Array, with a Set to know what the player owns and what the shop still has.

local Table = require("../src")

local SHOP = { "sword", "shield", "bow", "potion" }

local inventory = Table.array({ "sword", "potion", "potion" })

-- Methods that change the array return it, so they chain.
inventory:push("shield"):remove_value("potion")
print(inventory) --> Array { "sword", "potion", "shield" }

-- A Set has every item once, and checks one without going through the list.
local owned = inventory:to_set()
print(owned:has("shield"), owned:has("bow")) --> true false

local missing = Table.set(SHOP):difference(owned)
print(missing) --> Set { "bow" }

-- A method that changes the type of the values returns any, so annotate it.
local labels: Table.Array<string> = inventory:map(function(item, slot)
	return `{slot}. {item}`
end)
print(labels) --> Array { "1. sword", "2. potion", "3. shield" }

-- Drop what breaks, keeping the order of the rest.
inventory:remove_if(function(item)
	return item == "potion"
end)
print(#inventory, inventory[1]) --> 2 sword

--!strict
-- The store as a journey that branches: the player views a sword or an armor before buying,
-- and each visit is a trip with its own id. The tutorial is a journey each player goes through once.

local Players = game:GetService("Players")

local Analystic = require("../src")

-- The same stages as on the Creator Hub, in Analytics > Journeys.
local Store = Analystic.journey("StoreCheckout", {
	"OpenedStore",
	{ "ViewedSword", "ViewedArmor" }, -- either one is the same progress
	"PurchasedItem",
}):set_fields({ "Store" })

local Tutorial = Analystic.journey("Tutorial", {
	"Spawned",
	{ "PickedSword", "PickedBow" },
	"BeatFirstEnemy",
})

Players.PlayerAdded:Connect(function(player)
	Tutorial:step(player, "Spawned")
end)

local function on_weapon_picked(player: Player, weapon: "Sword" | "Bow")
	-- Sent once per player, even if they pick a weapon again later.
	Tutorial:step(player, if weapon == "Sword" then "PickedSword" else "PickedBow")
end

-- One trip each time the store opens, kept until it closes.
local trips: { [Player]: Analystic.JourneyTrip } = {}

local function on_store_opened(player: Player, store: string)
	local trip = Store:start(player)
	trip:step("OpenedStore", { Store = store })
	trips[player] = trip
end

local function on_item_viewed(player: Player, item: "Sword" | "Armor")
	local trip = trips[player]
	if trip then
		trip:step(if item == "Sword" then "ViewedSword" else "ViewedArmor")
	end
end

local function on_bought(player: Player)
	local trip = trips[player]
	if trip then
		-- Bought without viewing anything: Roblox counts the middle stage as skipped.
		trip:step("PurchasedItem")
	end
end

local function on_store_closed(player: Player)
	trips[player] = nil
end

Players.PlayerRemoving:Connect(on_store_closed)

return {
	on_weapon_picked = on_weapon_picked,
	on_store_opened = on_store_opened,
	on_item_viewed = on_item_viewed,
	on_bought = on_bought,
	on_store_closed = on_store_closed,
}

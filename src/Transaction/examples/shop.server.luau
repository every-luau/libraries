--!strict
-- What the shop sells, on the server. Everything is set up before the first player joins.

local Schema = require("../../Schema/src")
local Tome = require("../../Tome/src")
local Transaction = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({ coins = Schema.int(0):default(0) }))
	:set_players(true)
	:build()

-- Coins are saved, so they go through the tome: one purchase gives once, whatever happens.
local COINS: { [number]: number } = {
	[1234567] = 100,
	[1234568] = 1000,
}
for id, amount in COINS do
	Transaction.product(id):set_tome(PlayerData, function(page)
		page:increment("coins", amount)
	end)
end

-- A revive lasts for this life, so there is nothing to save.
Transaction.product(1234569):set_handler(function(purchase)
	local player = purchase.player
	if not player then
		return false
	end
	player:LoadCharacterAsync()
	return true
end)

-- An ad gives 100 coins too, 3 times for each visit.
local watched: { [number]: number } = {}
Transaction.ad(1234567):set_rule(function(player)
	return (watched[player.UserId] or 0) < 3
end)

Transaction.purchased:connect(function(purchase)
	if purchase.source == "ad" then
		watched[purchase.user_id] = (watched[purchase.user_id] or 0) + 1
	end
end)

-- For as long as they own the pass, bought before or right now.
Transaction.pass(7654321):observe(function(player, void)
	player:SetAttribute("CoinBoost", 2)
	void:add(function()
		player:SetAttribute("CoinBoost", nil)
	end)
end)

-- The client asks the server about subscriptions, so it must be here too.
Transaction.subscription("EXP-1234567890")

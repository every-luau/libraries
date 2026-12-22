--!strict
-- A trade between two players: both pages change, or neither does, even if the server dies during the save.

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		inventory = Schema.array(Schema.string(), 0, 20),
	}))
	:set_players(true)
	:build()

local function trade(seller: Player, buyer: Player, item: string, price: number): (boolean, string?)
	local seller_page = PlayerData:open(seller):await()
	local buyer_page = PlayerData:open(buyer):await()

	-- The changes made here are committed on both pages, then saved together. A false, an error,
	-- a commit the schema refuses or a failed save undoes all of them, and no autosave runs in between.
	return Tome.transaction({ seller_page, buyer_page }, function()
		if not table.find(seller_page:get_value("inventory"), item) then
			return false, "the seller no longer has it"
		end

		buyer_page:decrement("coins", price):insert("inventory", item) -- refused under 0 coins or past 20 items
		seller_page:remove("inventory", item):increment("coins", price)
		return true
	end):await()
end

-- The same trade with an offline player: their page is opened here until it closes.
local function buy_from_offline(buyer: Player, seller_id: number, item: string, price: number)
	local seller_page = PlayerData:open(seller_id):await()
	local buyer_page = PlayerData:open(buyer):await()

	local ok, reason = Tome.transaction({ seller_page, buyer_page }, function()
		buyer_page:decrement("coins", price):insert("inventory", item)
		seller_page:remove("inventory", item):increment("coins", price)
		return true
	end):await()

	seller_page:close()
	print(ok, reason)
end

return { trade = trade, buy_from_offline = buy_from_offline }

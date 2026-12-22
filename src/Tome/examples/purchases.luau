--!strict
-- Developer products: the PurchaseId is the id of the commit, so a receipt sent twice gives the coins once.

local MarketplaceService = game:GetService("MarketplaceService")

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({ coins = Schema.int(0):default(0) }))
	:set_players(true)
	:build()

local PRODUCTS: { [number]: number } = {
	[1234567] = 100, -- 100 coins
	[1234568] = 1000, -- 1000 coins
}

type Receipt = { PlayerId: number, ProductId: number, PurchaseId: string }

MarketplaceService.ProcessReceipt = function(receipt: Receipt)
	-- open works for a player who already left too: the coins wait on their page.
	local opened, page = pcall(function()
		return PlayerData:open(receipt.PlayerId):await()
	end)
	if not opened then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	page:increment("coins", PRODUCTS[receipt.ProductId]):commit("coins", receipt.PurchaseId)

	-- The player left: this server would hold their page, so the server they join next could not open it.
	if not page:get_player() then
		page:close_after_save()
	end

	local saved = page:save():await()
	return if saved then Enum.ProductPurchaseDecision.PurchaseGranted else Enum.ProductPurchaseDecision.NotProcessedYet
end

-- For support: whether a purchase reached the data.
local function check(user_id: number, purchase_id: string)
	print(PlayerData:did_save(user_id, purchase_id):await())
end

return { check = check }

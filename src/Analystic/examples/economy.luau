--!strict
-- The economy of a game saved with Tome: coins and gems followed in each page, a shop, a daily
-- reward and a developer product. Every flow reaches the dashboard once it is in the DataStore.

local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")

local Schema = require("../../Schema/src")
local Tome = require("../../Tome/src")
local Analystic = require("../src")

Analystic.set_verbose(RunService:IsStudio())

local Coins = Analystic.currency("Coins")
local Gems = Analystic.currency("Gems")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		gems = Schema.int(0):default(0),
		inventory = Schema.array(Schema.string(), 0, 50),
		last_reward = Schema.number():default(0),
	}))
	:set_players(true)
	:build()

-- Each page is followed while it is open, and let go when it closes.
PlayerData:observe(function(page)
	Coins:track(page, "coins")
	Gems:track(page, "gems")
	return nil
end)

local PRICES = { sword = 100, shield = 150 }

local function buy(player: Player, item: string): boolean
	local page = PlayerData:open(player):await()
	local bought = page:decrement("coins", PRICES[item]):insert("inventory", item):commit(`buy {item}`)
	if not bought then
		return false
	end
	-- A sink of Coins in the Shop, sent at the next save. An undo before it sends nothing.
	Analystic.tag(bought, "Shop", item)
	return true
end

local function claim_daily(player: Player)
	local page = PlayerData:open(player):await()
	if os.time() - page:get_value("last_reward") < 86400 then
		return
	end
	local claimed = page:increment("gems", 5):set("last_reward", os.time()):commit("daily reward")
	if claimed then
		Analystic.tag(claimed, "TimedReward", "daily_gems")
	end
end

local PRODUCTS = { [123456] = { coins = 1000, sku = "1000CoinBundle" } }

MarketplaceService.ProcessReceipt = function(receipt: { ProductId: number, PlayerId: number, PurchaseId: string })
	local product = PRODUCTS[receipt.ProductId]
	local opened, page = pcall(function()
		return PlayerData:open(receipt.PlayerId):await()
	end)
	page = if opened then page else nil
	if not page or not product then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local granted = page:increment("coins", product.coins):commit(product.sku, receipt.PurchaseId)
	if granted then
		Analystic.tag(granted, "IAP", product.sku)
	end
	if not page:get_player() then
		page:close_after_save()
	end

	-- The IAP source is sent by this save, the one that makes the purchase real.
	return if page:save():await()
		then Enum.ProductPurchaseDecision.PurchaseGranted
		else Enum.ProductPurchaseDecision.NotProcessedYet
end

return { buy = buy, claim_daily = claim_daily }

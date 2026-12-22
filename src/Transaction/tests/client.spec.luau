--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Players = roblox.Players

roblox.set_side("client")
local me = roblox.join("Me", { HasRobloxSubscription = true })
local other = roblox.join("Other")
Players.LocalPlayer = me

local asked = {}
local remote = roblox.new("RemoteEvent", { Name = "EveryTransaction" }, {
	FireServer = function(_, ...)
		table.insert(asked, table.concat({ ... }, " "))
	end,
})
remote.Parent = game:GetService("ReplicatedStorage")

local owns = false
local Market = roblox.service("MarketplaceService", {
	PromptProductPurchaseFinished = roblox.signal(),
	PromptGamePassPurchaseFinished = roblox.signal(),
	PromptSubscriptionPurchaseFinished = roblox.signal(),
	PromptRobloxSubscriptionPurchaseFinished = roblox.signal(),
}, {
	PromptProductPurchase = function() end,
	PromptGamePassPurchase = function() end,
	PromptSubscriptionPurchase = function() end,
	UserOwnsGamePassAsync = function()
		return owns
	end,
	GetSubscriptionProductInfoAsync = function()
		return {
			Name = "Club",
			DisplayPrice = "$4.99",
			DisplaySubscriptionPeriod = "/month",
			PriceInRobux = 0,
			IsForSale = true,
		}
	end,
})
local available = "IsAvailable"
roblox.service("AdService", nil, {
	GetAdAvailabilityNowAsync = function()
		return { AdAvailabilityResult = Enum.AdAvailabilityResult[available] }
	end,
})

local Transaction = require("../src")

local function state(future)
	return if future:is_pending() then "pending" else tostring(future:unwrap_or_else(function(err)
		return err
	end))
end

describe("on a client", function()
	it("waits for the server to say a product was given", function()
		local got = {}
		Transaction.purchased:connect(function(purchase)
			table.insert(got, purchase.id)
		end)
		local prompt = Transaction.product(1):prompt()
		Market.PromptProductPurchaseFinished:Fire(me.UserId, 1, true)
		expect(state(prompt)).toBe("pending")
		remote.OnClientEvent:Fire("purchase", { id = "a", product_id = 1, player = me })
		expect(state(prompt)).toBe("true")
		expect(table.concat(got)).toBe("a")
	end)

	it("cannot say what a product gives", function()
		expect(roblox.throws(function()
			Transaction.product(1):set_handler(function()
				return true
			end)
		end)).toBe("[Transaction] set_handler runs on the server only")
		expect(roblox.throws(function()
			Transaction.product(1):prompt(other)
		end)).toBe("[Transaction] prompt on a client only works for the local player")
	end)

	it("reads its own pass and Roblox Plus", function()
		local pass = Transaction.pass(5)
		expect(pass:find_owned()).toBe(false)
		local prompt = pass:prompt()
		owns = true
		Market.PromptGamePassPurchaseFinished:Fire(me, 5, true)
		expect(state(prompt)).toBe("true")
		expect(Transaction.plus():is_owned():await()).toBe(true)
	end)

	it("asks the server about a subscription, until it answers", function()
		table.clear(asked)
		local club = Transaction.subscription("EXP-1")
		local owned = club:is_owned()
		expect(asked[1]).toBe("subscription EXP-1")
		roblox.advance(20)
		expect(#asked).toBe(2)
		expect(state(owned)).toBe("pending")
		remote.OnClientEvent:Fire("subscription", "EXP-1", false)
		expect(state(owned)).toBe("false")

		local prompt = club:prompt()
		Market.PromptSubscriptionPurchaseFinished:Fire(me, "EXP-1", true)
		remote.OnClientEvent:Fire("subscription", "EXP-1", false) -- not paid yet
		expect(state(prompt)).toBe("pending")
		remote.OnClientEvent:Fire("subscription", "EXP-1", true)
		expect(state(prompt)).toBe("true")
		expect(club:get_info():await().display_price).toBe("$4.99")
	end)

	it("asks to watch an ad", function()
		table.clear(asked)
		local ad = Transaction.ad(7)
		local watched = ad:show()
		expect(asked[1]).toBe("ad 7/")
		remote.OnClientEvent:Fire("ad", "7/", true)
		expect(state(watched)).toBe("true")

		local refused = ad:show()
		remote.OnClientEvent:Fire("ad", "7/", nil, "the rule of the ad refused")
		expect(state(refused)).toBe("[Transaction] the rule of the ad refused")

		available = "NoFill"
		expect(state(ad:show())).toBe("[Transaction] there is no ad to show: NoFill")
		expect(select(2, ad:is_available():await())).toBe("NoFill")
		expect(#asked).toBe(2)
	end)
end)

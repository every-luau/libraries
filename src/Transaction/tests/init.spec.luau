--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Players = roblox.Players
Players.UserSubscriptionStatusChanged = roblox.signal()

-- what the client gets, since the remote has no client here
local sent = {}
local remote
globals = _G :: any
globals.Instance = {
	new = function(class_name)
		local object = roblox.new(class_name, nil, {
			FireClient = function(_, player, ...)
				table.insert(sent, { player = player, args = { ... } })
			end,
		})
		if class_name == "RemoteEvent" then
			remote = object
		end
		return object
	end,
}

local handlers, prompted, owns, subscribed, broken = {}, {}, {}, {}, {}
local pass_reads = 0

local Market = roblox.service("MarketplaceService", {
	PromptProductPurchaseFinished = roblox.signal(),
	PromptGamePassPurchaseFinished = roblox.signal(),
	PromptSubscriptionPurchaseFinished = roblox.signal(),
	PromptRobloxSubscriptionPurchaseFinished = roblox.signal(),
}, {
	BindReceiptHandler = function(_, _, handler, filter)
		assert(not handlers[filter[1]], "already bound")
		handlers[filter[1]] = handler
	end,
	PromptProductPurchase = function(_, player, id)
		table.insert(prompted, `product {id} {player.Name}`)
	end,
	PromptGamePassPurchase = function(_, player, id)
		table.insert(prompted, `pass {id} {player.Name}`)
	end,
	PromptSubscriptionPurchase = function(_, player, id)
		table.insert(prompted, `subscription {id} {player.Name}`)
	end,
	PromptRobloxSubscriptionPurchase = function(_, player)
		table.insert(prompted, `plus {player.Name}`)
	end,
	PromptCancelSubscription = function(_, player, id)
		table.insert(prompted, `cancel {id} {player.Name}`)
	end,
	UserOwnsGamePassAsync = function(_, user, id)
		pass_reads += 1
		if broken.pass then
			error("no passes today", 0)
		end
		return owns[`{user}/{id}`] == true
	end,
	GetUserSubscriptionStatusAsync = function(_, player, id)
		return { IsSubscribed = subscribed[`{player.UserId}/{id}`] == true, IsRenewing = false }
	end,
	GetProductInfoAsync = function(_, id)
		return { Name = `item {id}`, Description = "good", PriceInRobux = 25, IconImageAssetId = 7, IsForSale = true }
	end,
})

local ad_result = "ShowCompleted"
local shows = 0
roblox.service("AdService", nil, {
	CreateAdRewardFromDevProductId = function(_, id)
		return id
	end,
	ShowRewardedVideoAdAsync = function()
		shows += 1
		task.wait(5)
		return Enum.ShowAdResult[ad_result]
	end,
})

local Transaction = require("../src")

local receipt_count = 0
local function receipt(player, product_id, extra)
	receipt_count += 1
	local made = {
		PurchaseId = `purchase{receipt_count}`,
		PlayerId = if type(player) == "number" then player else player.UserId,
		ProductId = product_id,
		CurrencySpent = 25,
	}
	for key, value in extra or {} do
		made[key] = value
	end
	return made
end

local function send(made)
	return handlers[made.ProductId](made).Name
end

-- how a future ended, without yielding
local function state(future)
	return if future:is_pending() then "pending" else tostring(future:unwrap_or_else(function(err)
		return err
	end))
end

-- enough of a Tome: pages with a commit by id, and saves that can fail
local function new_tome()
	local tome = { coins = {}, ids = {}, opened = 0, closed = 0, save_ok = true, refuse = false, yields = false }
	function tome:open(user_id)
		tome.opened += 1
		local draft = 0
		local page = {}
		function page:increment(_, amount)
			draft += amount
		end
		function page:has_changes()
			return draft ~= 0
		end
		function page:discard()
			draft = 0
		end
		function page:commit(_, id)
			if id and tome.ids[id] then
				draft = 0
				return nil, "applied"
			elseif tome.refuse then
				draft = 0
				return nil, "refused"
			end
			tome.coins[user_id] = (tome.coins[user_id] or 0) + draft
			draft = 0
			tome.ids[id or ""] = true
			return {}
		end
		function page:get_player()
			return Players:GetPlayerByUserId(user_id)
		end
		function page:close_after_save()
			tome.closed += 1
		end
		function page:save()
			return {
				await = function()
					return tome.save_ok
				end,
			}
		end
		return {
			await = function()
				return page
			end,
		}
	end
	return tome
end

describe("products", function()
	it("gives once, however many times the receipt comes", function()
		local ann = roblox.join("Ann")
		local given = {}
		Transaction.product(1):set_handler(function(purchase)
			table.insert(given, `{purchase.player.Name} {purchase.robux} {purchase.source}`)
			return true
		end)
		local made = receipt(ann, 1)
		expect(send(made)).toBe("Processed")
		expect(send(made)).toBe("Processed")
		expect(table.concat(given, ", ")).toBe("Ann 25 game")
		roblox.leave(ann)
	end)

	it("shares one run between two calls at the same time", function()
		local ann = roblox.join("Ann")
		local runs = 0
		Transaction.product(2):set_handler(function()
			runs += 1
			task.wait(3)
			return true
		end)
		local made = receipt(ann, 2)
		local answers = {}
		for _ = 1, 2 do
			task.spawn(function()
				table.insert(answers, send(made))
			end)
		end
		roblox.advance(5)
		expect(table.concat(answers, " ")).toBe("Processed Processed")
		expect(runs).toBe(1)
		roblox.leave(ann)
	end)

	it("asks for the receipt again when the handler fails, then gives", function()
		local ann = roblox.join("Ann")
		local answer = nil
		local reasons = {}
		local connection = Transaction.failed:connect(function(_, why)
			table.insert(reasons, why)
		end)
		Transaction.product(3):set_handler(function()
			if answer == "error" then
				error("broken", 0)
			end
			return answer
		end)
		local made = receipt(ann, 3)
		expect(send(made)).toBe("NotProcessedYet")
		answer = "error"
		expect(send(made)).toBe("NotProcessedYet")
		answer = true
		expect(send(made)).toBe("Processed")
		expect(table.concat(reasons, ", ")).toBe("the handler did not return true, broken")

		-- a player who left gets it when they come back
		expect(send(receipt(9999, 3))).toBe("NotProcessedYet")
		connection:disconnect()
		roblox.leave(ann)
	end)

	it("commits to a tome with the id of the purchase", function()
		local ann = roblox.join("Ann")
		local tome = new_tome()
		Transaction.product(4):set_tome(tome, function(page)
			page:increment("coins", 100)
		end)
		local made = receipt(ann, 4)
		tome.save_ok = false
		expect(send(made)).toBe("NotProcessedYet")
		tome.save_ok = true
		expect(send(made)).toBe("Processed") -- committed the first time: not given twice
		expect(tome.coins[ann.UserId]).toBe(100)
		expect(tome.closed).toBe(0)

		expect(send(receipt(9999, 4))).toBe("Processed")
		expect(tome.coins[9999]).toBe(100)
		expect(tome.closed).toBe(1)

		tome.refuse = true
		expect(send(receipt(ann, 4))).toBe("NotProcessedYet")
		expect(tome.coins[ann.UserId]).toBe(100)
		roblox.leave(ann)
	end)

	it("refuses a tome function that yields", function()
		local ann = roblox.join("Ann")
		local tome = new_tome()
		Transaction.product(5):set_tome(tome, function(page)
			page:increment("coins", 100)
			task.wait(1)
			page:increment("coins", 100)
		end)
		expect(send(receipt(ann, 5))).toBe("NotProcessedYet")
		roblox.advance(2)
		expect(tome.coins[ann.UserId] or 0).toBe(0)
		roblox.leave(ann)
	end)

	it("answers a prompt from the receipt, not from the event", function()
		local ann = roblox.join("Ann")
		local product = Transaction.product(1)
		local prompt = product:prompt(ann)
		Market.PromptProductPurchaseFinished:Fire(ann.UserId, 1, true)
		expect(state(prompt)).toBe("pending")
		send(receipt(ann, 1))
		expect(state(prompt)).toBe("true")

		local refused = product:prompt(ann)
		Market.PromptProductPurchaseFinished:Fire(ann.UserId, 1, false)
		expect(state(refused)).toBe("false")

		local lost = product:prompt(ann)
		Market.PromptProductPurchaseFinished:Fire(ann.UserId, 1, true)
		roblox.advance(61)
		expect(state(lost)).toBe("[Transaction] the product 1 is not given yet, Roblox will send the receipt again")

		local gone = product:prompt(ann)
		roblox.leave(ann)
		expect(state(gone)).toBe("[Transaction] Ann left before the end")
	end)

	it("tells the client what it was given", function()
		local ann = roblox.join("Ann")
		table.clear(sent)
		send(receipt(ann, 1))
		expect(#sent).toBe(1)
		expect(sent[1].player).toBe(ann)
		expect(sent[1].args[1]).toBe("purchase")
		roblox.leave(ann)
	end)

	it("reads the info once", function()
		local info = Transaction.product(1):get_info():await()
		expect(info.name).toBe("item 1")
		expect(info.price).toBe(25)
		expect(info.icon).toBe("rbxassetid://7")
		expect(Transaction.product(1):get_info():await()).toBe(info)
	end)

	it("says what is wrong", function()
		local ann = roblox.join("Ann")
		expect(roblox.throws(function()
			Transaction.product("x")
		end)).toBe("[Transaction] product needs an id, a whole number, got string")
		expect(roblox.throws(function()
			Transaction.product(1):set_handler(function() end)
		end)).toBe("[Transaction] the product 1 already has something to give")
		expect(roblox.throws(function()
			Transaction.product(77):prompt(ann)
		end)).toBe("[Transaction] the product 77 has nothing to give yet, use set_tome or set_handler first")
		expect(roblox.throws(function()
			Transaction.product(77):set_tome({}, function() end)
		end)).toBe("[Transaction] set_tome needs a Tome, got table")
		roblox.leave(ann)
	end)
end)

describe("ownership", function()
	it("follows who owns a pass, from before and from a prompt", function()
		local ann = roblox.join("Ann")
		local bob = roblox.join("Bob")
		owns[`{ann.UserId}/10`] = true
		local log = {}
		local pass = Transaction.pass(10)
		pass.changed:connect(function(player, owned)
			table.insert(log, `{player.Name} {owned}`)
		end)
		local connection = pass:observe(function(player, void)
			table.insert(log, `+{player.Name}`)
			void:add(function()
				table.insert(log, `-{player.Name}`)
			end)
		end)
		expect(pass:is_owned(ann):await()).toBe(true)
		expect(pass:find_owned(bob)).toBe(false)

		local prompt = pass:prompt(bob)
		-- the cache of Roblox takes a moment
		Market.PromptGamePassPurchaseFinished:Fire(bob, 10, true)
		expect(state(prompt)).toBe("pending")
		owns[`{bob.UserId}/10`] = true
		roblox.advance(4)
		expect(state(prompt)).toBe("true")
		roblox.leave(ann)
		connection:disconnect()
		expect(table.concat(log, ", ")).toBe("+Ann, +Bob, Bob true, -Ann, -Bob")
		roblox.leave(bob)
	end)

	it("does not believe an event that says a pass was bought", function()
		local ann = roblox.join("Ann")
		local pass = Transaction.pass(11)
		local prompt = pass:prompt(ann)
		Market.PromptGamePassPurchaseFinished:Fire(ann, 11, true)
		roblox.advance(60)
		expect(state(prompt)).toBe("false")
		expect(pass:find_owned(ann)).toBe(false)
		roblox.leave(ann)
	end)

	it("finds a pass bought on the website", function()
		local ann = roblox.join("Ann")
		local pass = Transaction.pass(12)
		expect(pass:find_owned(ann)).toBe(false)
		owns[`{ann.UserId}/12`] = true
		roblox.advance(121)
		expect(pass:find_owned(ann)).toBe(true)
		roblox.leave(ann)
	end)

	it("keeps asking when Roblox is down", function()
		broken.pass = true
		local ann = roblox.join("Ann")
		owns[`{ann.UserId}/13`] = true
		local pass = Transaction.pass(13)
		local owned = pass:is_owned(ann)
		roblox.advance(10)
		expect(pass:find_owned(ann)).toBe(nil)
		expect(state(owned)).toBe("pending")
		broken.pass = false
		roblox.advance(60)
		expect(state(owned)).toBe("true")
		roblox.leave(ann)
	end)

	it("asks about someone who is not in the server, for a pass only", function()
		owns["5000/10"] = true
		expect(Transaction.pass(10):is_owned(5000):await()).toBe(true)
		expect(roblox.throws(function()
			Transaction.plus():is_owned(5000)
		end)).toBe("[Transaction] is_owned of a subscription or of Roblox Plus needs a player of this server")
	end)

	it("follows a subscription that starts and ends", function()
		local ann = roblox.join("Ann")
		local log = {}
		local subscription = Transaction.subscription("EXP-1")
		subscription.changed:connect(function(_, owned)
			table.insert(log, tostring(owned))
		end)
		subscribed[`{ann.UserId}/EXP-1`] = true
		Players.UserSubscriptionStatusChanged:Fire(ann, "EXP-1")
		expect(subscription:get_status(ann):await().is_subscribed).toBe(true)
		expect(subscription:get_status(ann):await().is_renewing).toBe(false)
		subscribed[`{ann.UserId}/EXP-1`] = false
		Players.UserSubscriptionStatusChanged:Fire(ann, "EXP-1")
		expect(table.concat(log, " ")).toBe("true false")
		roblox.leave(ann)
	end)

	it("tells a client about the subscriptions it asked for, now and later", function()
		local ann = roblox.join("Ann")
		table.clear(sent)
		remote.OnServerEvent:Fire(ann, "subscription", "EXP-2") -- before the server has it
		expect(#sent).toBe(0)
		Transaction.subscription("EXP-2")
		expect(sent[1].args[2]).toBe("EXP-2")
		expect(sent[1].args[3]).toBe(false)
		subscribed[`{ann.UserId}/EXP-2`] = true
		Players.UserSubscriptionStatusChanged:Fire(ann, "EXP-2")
		expect(sent[2].args[3]).toBe(true)
		roblox.leave(ann)
	end)

	it("follows Roblox Plus", function()
		local ann = roblox.join("Ann", { HasRobloxSubscription = false })
		local plus = Transaction.plus()
		expect(plus:find_owned(ann)).toBe(false)
		local prompt = plus:prompt(ann)
		ann.HasRobloxSubscription = true
		expect(state(prompt)).toBe("true")
		expect(plus:find_owned(ann)).toBe(true)
		roblox.leave(ann)
	end)
end)

describe("ads", function()
	it("gives the product by its receipt", function()
		local ann = roblox.join("Ann")
		local sources = {}
		local product = Transaction.product(20):set_handler(function(purchase)
			table.insert(sources, purchase.source)
			return true
		end)
		local watched = Transaction.ad(product):show(ann)
		roblox.advance(5)
		expect(state(watched)).toBe("pending")
		send(receipt(ann, 20, { CurrencySpent = 0 }))
		expect(state(watched)).toBe("true")
		send(receipt(ann, 20))
		expect(table.concat(sources, " ")).toBe("ad game")
		roblox.advance(100)
		roblox.leave(ann)
	end)

	it("says when the ad was not watched", function()
		local ann = roblox.join("Ann")
		ad_result = "ShowInterrupted"
		local closed = Transaction.ad(20):show(ann)
		roblox.advance(5)
		expect(state(closed)).toBe("false")
		ad_result = "AdNotReady"
		local failed = Transaction.ad(20):show(ann)
		roblox.advance(5)
		expect(state(failed)).toBe("[Transaction] the ad could not be shown: AdNotReady")
		ad_result = "ShowCompleted"
		roblox.leave(ann)
	end)

	it("lets a client ask, under the rule of the server", function()
		local ann = roblox.join("Ann")
		table.clear(sent)
		shows = 0
		local allowed = false
		Transaction.ad(20, 900):set_rule(function()
			return allowed
		end)
		remote.OnServerEvent:Fire(ann, "ad", "20/900")
		expect(sent[1].args[4]).toBe("could not show the prompt to Ann: the rule of the ad refused")
		allowed = true
		remote.OnServerEvent:Fire(ann, "ad", "20/900")
		remote.OnServerEvent:Fire(ann, "ad", "20/900")
		expect(shows).toBe(1)
		remote.OnServerEvent:Fire(ann, "ad", "20/")
		expect(sent[2].args[4]).toBe("could not show the prompt to Ann: they already watch an ad")
		remote.OnServerEvent:Fire(ann, "ad", "999/")
		expect(sent[3].args[3]).toBe(nil)
		roblox.leave(ann)
	end)

	it("drops what an exploiter sends", function()
		local ann = roblox.join("Ann")
		table.clear(sent)
		for _, value in { 5, {}, true, string.rep("x", 1000) } do
			remote.OnServerEvent:Fire(ann, value, value)
			remote.OnServerEvent:Fire(ann, "subscription", value)
			remote.OnServerEvent:Fire(ann, "ad", value)
			remote.OnServerEvent:Fire(ann, "purchase", value)
		end
		expect(#sent).toBe(0)
		for _ = 1, 100 do
			remote.OnServerEvent:Fire(ann, "ad", "999/")
		end
		expect(#sent < 30).toBe(true)
		roblox.leave(ann)
	end)
end)

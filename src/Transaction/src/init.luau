--!strict
--[=[
	@class Transaction

	Transaction sells developer products, passes, subscriptions and Roblox Plus, and gives rewards for ads, with the server deciding everything

	the same calls work on both sides. the server says what each product gives
	and who owns what, from the receipts and the answers of Roblox. a client
	shows prompts and prices, and cannot claim that anything was bought

	```lua
	local Transaction = require(path.to.Transaction)

	-- server: what 100 coins give, saved once even if the receipt comes twice
	local coins = Transaction.product(123456):set_tome(PlayerData, function(page)
		page:increment("coins", 100)
	end)

	-- server: a perk for as long as they own the pass
	Transaction.pass(654321):observe(function(player, void)
		void:add(give_tag(player, "VIP"))
	end)

	-- client
	buy_button.Activated:Connect(function()
		Transaction.product(123456):prompt()
	end)
	```

	:::info
	require Transaction on the server as soon as it starts, and set up every
	product then: Roblox sends the receipts of past purchases when a player
	joins. it makes a RemoteEvent named `EveryTransaction` in ReplicatedStorage
	:::

	:::info
	a product set up here takes its own receipts only. the others still go to
	the `ProcessReceipt` of the game, if it has one
	:::
]=]

const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Connection)
const Future = require(script.Parent.Future)
const Person = require(script.Parent.Person)
const Signal = require(script.Parent.Signal)
const Void = require(script.Parent.Void)

const ads = require("@self/ad")
const info = require("@self/info")
const ownership = require("@self/ownership")
const perks = require("@self/perks")
const products = require("@self/product")
const receipts = require("@self/receipts")
const remote = require("@self/remote")

export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type Person = Person.Person
export type Signal<T...> = Signal.Signal<T...>
export type Void = Void.Void

export type DevProduct = products.DevProduct
export type Ownership = ownership.Ownership
export type RewardedAd = ads.RewardedAd

--[=[
	@within Transaction
	@interface Purchase
	.id string -- the PurchaseId, unique to this purchase
	.product_id number
	.user_id number
	.player Player? -- nil when they left the server
	.robux number -- what they paid, 0 for an ad
	.source "game" | "ad" | "page" | "commerce" -- bought in the game, earned with an ad, bought on the page of the game, or with merchandise

	a developer product that was paid
]=]
export type Purchase = receipts.Purchase

--[=[
	@within Transaction
	@interface TransactionInfo
	.name string
	.description string
	.price number? -- in Robux, nil when it has none
	.display_price string -- ready to show: the Robux icon and the price, or the money of the player for a subscription
	.period string? -- of a subscription, such as "/month"
	.icon string? -- an asset id, ready for an ImageLabel
	.for_sale boolean

	what Roblox says about something to sell
]=]
export type TransactionInfo = info.TransactionInfo

--[=[
	@within Transaction
	@interface SubscriptionStatus
	.is_subscribed boolean -- whether it is active
	.is_renewing boolean -- false when it ends with the current period

	the state of the subscription of a player
]=]
export type SubscriptionStatus = ownership.SubscriptionStatus

const function check_number(id: any, said: string)
	if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then
		error(`[Transaction] {said} needs an id, a whole number, got {if type(id) == "number" then id else typeof(id)}`, 3)
	end
end

--[=[
	@within Transaction
	@prop purchased Signal<Purchase>
	@readonly

	fires with each purchase of a developer product once it is given, ads
	included. on the server it fires for everyone, and on a client for its own
	player

	```lua
	-- client: a thank you, wherever it was bought from
	Transaction.purchased:connect(function(purchase)
		show_thanks(purchase.product_id)
	end)
	```
]=]

--[=[
	@within Transaction
	@prop failed Signal<Purchase, string>
	@readonly
	@server

	fires with a purchase that could not be given this time, and why. Roblox
	sends its receipt again later, so nothing is lost
]=]

--[=[
	@within Transaction
	@function product
	@param id number
	@return DevProduct
	@error "product needs an id"

	returns the developer product `id`. the same id always gives the same object
]=]
const function product(id: number): DevProduct
	check_number(id, "product")
	return products.get(id) :: any
end

--[=[
	@within Transaction
	@function pass
	@param id number
	@return Ownership
	@error "pass needs an id"

	returns the pass `id`, which a player buys once and keeps. a pass bought on
	the website while they play is found within a few minutes
]=]
const function pass(id: number): Ownership
	check_number(id, "pass")
	return perks.pass(id) :: any
end

--[=[
	@within Transaction
	@function subscription
	@param id string -- starts with `EXP-`
	@return Ownership
	@error "subscription needs an id"

	returns the subscription `id`. only the server can read who is subscribed,
	and it tells the clients, so call this on the server too
]=]
const function subscription(id: string): Ownership
	if type(id) ~= "string" or id == "" then
		error(`[Transaction] subscription needs an id, a string, got {if id == "" then "an empty one" else typeof(id)}`, 2)
	end

	return perks.subscription(id) :: any
end

--[=[
	@within Transaction
	@function plus
	@return Ownership

	returns Roblox Plus, the subscription of Roblox itself, to give a perk to
	its members or to offer it

	```lua
	Transaction.plus():observe(function(player, void)
		void:add(give_tag(player, "PLUS"))
	end)
	```
]=]
const function plus(): Ownership
	return perks.plus() :: any
end

--[=[
	@within Transaction
	@function ad
	@param reward DevProduct | number -- the product it gives, or its id
	@param placement number? -- the id of a placement, to tell ads apart in the analytics of Roblox
	@return RewardedAd
	@error "ad needs a DevProduct or its id"

	returns an ad that gives `reward` once watched. the product goes through the
	same receipt as a purchase, with `source` at `"ad"`
]=]
const function ad(reward: DevProduct | number, placement: number?): RewardedAd
	if not products.is(reward) and type(reward) ~= "number" then
		error(`[Transaction] ad needs a DevProduct or its id, got {typeof(reward)}`, 2)
	end

	if placement ~= nil then
		check_number(placement, "the placement of ad")
	end

	const found: any = if type(reward) == "number" then product(reward) else reward
	return ads.get(found, placement) :: any
end

remote.start()
products.start()
perks.start()
ads.start()

if RunService:IsServer() then
	receipts.granted:connect(function(purchase: Purchase)
		if purchase.player then
			remote.tell(purchase.player, "purchase", purchase)
		end
	end)
else
	remote.on_client("purchase", function(purchase: Purchase)
		receipts.granted:fire(table.freeze(purchase) :: any)
	end)
end

return table.freeze({
	purchased = receipts.granted,
	failed = receipts.failed,
	product = product,
	pass = pass,
	subscription = subscription,
	plus = plus,
	ad = ad,
})

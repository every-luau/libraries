--[=[
	@class Analystic

	Analystic logs economy, funnel, journey and custom events to AnalyticsService, and follows currencies saved with Tome

	the hard part of the Economy dashboard is the DataStore: a flow is only true
	once it is saved, and it needs the balance right after it.
	[AnalysticCurrency:track] follows a currency in a Tome page, holds each change
	until the save that writes it, drops it when it is undone, and sends it with
	its balance. the rest checks what Roblox would drop without a word: more than
	10 currencies, 100 event names or 10 funnels, a negative amount, an unknown
	step, a field that is not declared

	```lua
	local Analystic = require(path.to.Analystic)

	local Coins = Analystic.currency("Coins")
	local Onboarding = Analystic.onboarding({ "Joined", "First quest", "First win" })
	local Shop = Analystic.funnel("Shop", { "Opened", "Viewed item", "Bought" })
	local ZombiesKilled = Analystic.event("ZombiesKilled")
	local ShopScroll = Analystic.progress("ShopScroll") -- how far players scroll the shop

	PlayerData:observe(function(page)
		return Coins:track(page, "coins")
	end)

	Players.PlayerAdded:Connect(function(player)
		Onboarding:step(player, "Joined")
	end)
	```

	:::info
	AnalyticsService only takes events from the server of a published game, so
	nothing reaches the dashboard from Studio. [Analystic.set_verbose] prints
	each event instead, to check them while testing
	:::
]=]

const Players = game:GetService("Players")

const core = require("@self/core")
const currency = require("@self/currency")
const event = require("@self/event")
const funnel = require("@self/funnel")
const journey = require("@self/journey")
const progress = require("@self/progress")

export type Person = core.Person
export type Fields = core.Fields
export type AnalysticCurrency = currency.AnalysticCurrency
export type TransactionType = currency.TransactionType
export type Page = currency.Page
export type CustomEvent = event.CustomEvent
export type PlayerFunnel = funnel.PlayerFunnel
export type FunnelRun = funnel.FunnelRun
export type Step = funnel.Step
export type PlayerJourney = journey.PlayerJourney
export type JourneyTrip = journey.JourneyTrip
export type Stage = journey.Stage
export type PlayerProgress = progress.PlayerProgress

--[=[
	@within Analystic
	@function currency
	@param name string -- `"Coins"`, `"Gems"`: a renamed currency starts a new chart
	@return AnalysticCurrency
	@error "is declared already" -- another currency has this name
	@error "Roblox keeps 10 currency names at most" -- this is the eleventh

	declares a currency. Roblox keeps 10, so split one with custom fields rather
	than making `WarriorXP` and `MageXP`: `XP` with a `Class` field
]=]
const function new_currency(name: string): AnalysticCurrency
	return currency.new(name)
end

--[=[
	@within Analystic
	@function event
	@param name string
	@return CustomEvent
	@error "is declared already" -- another event has this name
	@error "Roblox keeps 100 event names at most" -- this is the 101st

	declares a custom event. skip what the dashboards count already: joins,
	session length, retention, Robux revenue, product and pass sales, errors
]=]
const function new_event(name: string): CustomEvent
	return event.new(name)
end

--[=[
	@within Analystic
	@function onboarding
	@param steps { string } -- the names of the steps, in order, 100 at most
	@return PlayerFunnel
	@error "a game has one onboarding funnel" -- it is made already

	makes the onboarding funnel: the first run of a player, counted once per
	player. start it at `Players.PlayerAdded`, then one step per thing the
	player chooses to do, not per thing the engine does (spawning, loading)
]=]
const function onboarding(steps: { string }): PlayerFunnel
	return funnel.onboarding(steps)
end

--[=[
	@within Analystic
	@function funnel
	@param name string
	@param steps { string } -- the names of the steps, in order, 100 at most
	@return PlayerFunnel
	@error "Roblox keeps 10 funnel names at most" -- the onboarding funnel counts as one

	makes a funnel that repeats, like a shop, an upgrade or a match. each pass
	is a [FunnelRun], from [PlayerFunnel:start]
]=]
const function new_funnel(name: string, steps: { string }): PlayerFunnel
	return funnel.new(name, steps)
end

--[=[
	@within Analystic
	@function journey
	@param name string -- the name of the journey on the Creator Hub
	@param stages { string | { string } } -- the stages in order, each a node or a list of nodes
	@return PlayerJourney
	@error "is declared already" -- another journey has this name
	@error "a journey has 2 to 10 stages" -- too few or too many stages

	declares a journey, with the stages it has on the Creator Hub, in
	Analytics > Journeys. a stage is a node, or a list of the nodes that count
	as the same progress

	```lua
	local Store = Analystic.journey("StoreCheckout", {
		"OpenedStore",
		{ "ViewedSword", "ViewedArmor" },
		"PurchasedItem",
	})
	```
]=]
const function new_journey(name: string, stages: { Stage }): PlayerJourney
	return journey.new(name, stages)
end

--[=[
	@within Analystic
	@function progress
	@param name string
	@return PlayerProgress
	@error "is declared already" -- another event has this name

	declares how far players get in something, like a shop they scroll: a
	custom event logged once per view with the furthest percent reached.
	require it on both sides, the client reports and the server logs

	```lua
	local ShopScroll = Analystic.progress("ShopScroll")
	```
]=]
const function new_progress(name: string): PlayerProgress
	return progress.new(name)
end

--[=[
	@within Analystic
	@function tag
	@param target Page | Commit -- a commit not saved yet, or a page for its next commit
	@param transaction_type TransactionType
	@param sku string? -- the item, the product or the quest
	@param fields { [string]: any }? -- custom fields some currency declares
	@error "needs a commit not saved yet" -- the commit is saved or undone
	@error "needs a currency to track it first" -- no currency follows the page

	says what the flows of a commit are for, in a page an [AnalysticCurrency:track]
	follows. a commit with no tag is `"Gameplay"`, with its name as the sku.
	tag a page when the commit is made for you, like in `Tome.transaction`: the
	next commit of the page takes the tag

	```lua
	-- a commit you make
	local bought = page:decrement("coins", 80):insert("inventory", "sword"):commit("buy sword")
	Analystic.tag(bought, "Shop", "Sword")

	-- a commit Tome.transaction makes
	Tome.transaction({ seller, buyer }, function()
		Analystic.tag(buyer, "Shop", item)
		Analystic.tag(seller, "Shop", item)
		buyer:decrement("coins", price):insert("inventory", item)
		seller:remove("inventory", item):increment("coins", price)
	end)

	-- a developer product, in ProcessReceipt
	page:increment("coins", 1000)
	Analystic.tag(page:commit("1000 coins", receipt.PurchaseId), "IAP", "1000CoinBundle")
	```
]=]
const function tag(target: any, transaction_type: TransactionType, sku: string?, fields: Fields?)
	currency.tag(target, transaction_type, sku, fields)
end

--[=[
	@within Analystic
	@function flush
	@server
	@param player Person? -- only the counts of this player

	sends the counts of [CustomEvent:count] now instead of within 30 seconds. a
	player who leaves and a server that closes are flushed already
]=]
const function flush(player: Person?)
	if player == nil then
		event.flush(nil)
		return
	end

	const found = core.player(player, "Analystic.flush", 2)
	event.flush(found)
end

--[=[
	@within Analystic
	@function set_verbose
	@param verbose boolean

	prints each event sent, with its player and its values, to check them in
	Studio where AnalyticsService records nothing

	```lua
	Analystic.set_verbose(RunService:IsStudio())
	```
]=]
const function set_verbose(verbose: boolean)
	core.set_verbose(verbose == true)
end

--[=[
	@within Analystic
	@function is_currency
	@param value any
	@return boolean

	returns whether `value` is an [AnalysticCurrency]
]=]
const function is_currency(value: any): boolean
	return currency.is(value)
end

--[=[
	@within Analystic
	@function is_event
	@param value any
	@return boolean

	returns whether `value` is a [CustomEvent]
]=]
const function is_event(value: any): boolean
	return event.is(value)
end

--[=[
	@within Analystic
	@function is_journey
	@param value any
	@return boolean

	returns whether `value` is a [PlayerJourney]
]=]
const function is_journey(value: any): boolean
	return journey.is(value)
end

--[=[
	@within Analystic
	@function is_progress
	@param value any
	@return boolean

	returns whether `value` is a [PlayerProgress]
]=]
const function is_progress(value: any): boolean
	return progress.is(value)
end

--[=[
	@within Analystic
	@function is_funnel
	@param value any
	@return boolean

	returns whether `value` is a [PlayerFunnel]
]=]
const function is_funnel(value: any): boolean
	return funnel.is(value)
end

if core.is_server() then
	Players.PlayerRemoving:Connect(function(player: Player)
		event.flush(player)
		funnel.forget(player)
		journey.forget(player)
		progress.forget(player)
	end)

	game:BindToClose(function()
		event.flush(nil)
		progress.flush()
	end)
end

return table.freeze({
	currency = new_currency,
	event = new_event,
	onboarding = onboarding,
	funnel = new_funnel,
	journey = new_journey,
	progress = new_progress,
	tag = tag,
	flush = flush,
	set_verbose = set_verbose,
	is_currency = is_currency,
	is_event = is_event,
	is_funnel = is_funnel,
	is_journey = is_journey,
	is_progress = is_progress,
})

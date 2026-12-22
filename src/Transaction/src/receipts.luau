--!strict

const MarketplaceService = game:GetService("MarketplaceService")
const Players = game:GetService("Players")

const Future = require(script.Parent.Parent.Future)
const Signal = require(script.Parent.Parent.Signal)

type Future<T...> = Future.Future<T...>

export type Purchase = {
	id: string,
	product_id: number,
	user_id: number,
	player: Player?,
	robux: number,
	source: "game" | "ad" | "page" | "commerce",
}

export type Give = (purchase: Purchase) -> (boolean, string?)

const SOURCES: { [string]: any } = {
	InExperience = "game",
	ExperienceDetailsPage = "page",
	AdReward = "ad",
	CommerceProduct = "commerce",
}

const given: { [string]: boolean } = {}
const running: { [string]: Future<boolean> } = {}

const watching: { [number]: number } = {}

const receipts = {
	granted = (Signal.new() :: any) :: Signal.Signal<Purchase>,
	failed = (Signal.new() :: any) :: Signal.Signal<Purchase, string>,
}

function receipts.watch(user_id: number, product_id: number?)
	watching[user_id] = product_id :: any
end

const function source_of(receipt: any): any
	const channel = receipt.ProductPurchaseChannel
	if typeof(channel) == "EnumItem" and SOURCES[channel.Name] then
		return SOURCES[channel.Name]
	elseif watching[receipt.PlayerId] == receipt.ProductId then
		return "ad"
	end

	return "game"
end

const function run(receipt: any, name: string, give: Give): boolean
	const purchase: Purchase = table.freeze({
		id = receipt.PurchaseId,
		product_id = receipt.ProductId,
		user_id = receipt.PlayerId,
		player = Players:GetPlayerByUserId(receipt.PlayerId),
		robux = receipt.CurrencySpent or 0,
		source = source_of(receipt),
	}) :: any

	const ok, done, why = pcall(give, purchase)
	if ok and done == true then
		given[purchase.id] = true
		receipts.granted:fire(purchase)

		return true
	end

	const reason = if ok then why or "the handler did not return true" else tostring(done)
	warn(`[Transaction] {name} was not given to {purchase.user_id}, Roblox will send the receipt again: {reason}`)
	receipts.failed:fire(purchase, reason)

	return false
end

const function handle(receipt: any, name: string, give: Give): boolean
	const id = receipt.PurchaseId
	if given[id] then
		return true
	end

	local future = running[id]
	if not future then
		future = Future.new(function(pass: (boolean) -> ())
			pass(run(receipt, name, give))
		end) :: any

		if future:is_pending() then
			running[id] = future
		end
	end

	const ok, done = pcall(future.await, future)
	running[id] = nil

	return ok and done
end

function receipts.bind(product_id: number, name: string, give: Give): RBXScriptConnection
	const service = MarketplaceService :: any
	return service:BindReceiptHandler((Enum :: any).ReceiptType.DeveloperProduct, function(receipt: any): any
		const decision = (Enum :: any).ReceiptDecision
		return if handle(receipt, name, give) then decision.Processed else decision.NotProcessedYet
	end, { product_id })
end

return receipts

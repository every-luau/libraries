--!strict

const MarketplaceService = game:GetService("MarketplaceService")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)
const Retryer = require(script.Parent.Parent.Retryer)

type Future<T...> = Future.Future<T...>

export type TransactionInfo = {
	name: string,
	description: string,
	price: number?,
	display_price: string,
	period: string?,
	icon: string?,
	for_sale: boolean,
}

export type Kind = "product" | "pass" | "subscription"

const ATTEMPTS = 4
const RETRY_BASE = 1.5
const LIFETIME = 300

const ROBUX = utf8.char(0xE002)

const cache: { [string]: { future: Future<TransactionInfo>, at: number } } = {}

const function icon_of(id: any): string?
	return if type(id) == "number" and id ~= 0 then `rbxassetid://{id}` else nil
end

const function read(kind: Kind, id: any): TransactionInfo
	const service = MarketplaceService :: any

	if kind == "subscription" then
		const raw = service:GetSubscriptionProductInfoAsync(id)
		return table.freeze({
			name = raw.Name,
			description = raw.Description or "",
			price = if raw.PriceInRobux and raw.PriceInRobux > 0 then raw.PriceInRobux else nil,
			display_price = raw.DisplayPrice,
			period = raw.DisplaySubscriptionPeriod,
			icon = icon_of(raw.IconImageAssetId),
			for_sale = raw.IsForSale == true,
		}) :: any
	end

	const raw = service:GetProductInfoAsync(id, if kind == "pass" then Enum.InfoType.GamePass else Enum.InfoType.Product)
	return table.freeze({
		name = raw.Name,
		description = raw.Description or "",
		price = raw.PriceInRobux,
		display_price = if raw.PriceInRobux then `{ROBUX}{raw.PriceInRobux}` else "",
		icon = icon_of(raw.IconImageAssetId),
		for_sale = raw.IsForSale == true,
	}) :: any
end

const function get(kind: Kind, id: any): Future<TransactionInfo>
	if kind == "subscription" and RunService:IsServer() then
		error("[Transaction] get_info of a subscription runs on a client only, its price is in the money of the player", 3)
	end

	const key = `{kind}/{id}`
	const kept = cache[key]

	if kept and os.clock() - kept.at < LIFETIME then
		return kept.future
	end

	const future = Future.new(function(pass: (TransactionInfo) -> (), fail: (any) -> ())
		const ok, result = Retryer.exp(0, RETRY_BASE, ATTEMPTS, read, kind, id)
		if ok then
			pass(result :: any)
		else
			cache[key] = nil
			fail(`[Transaction] could not read the info of the {kind} {id}: {result}`)
		end
	end) :: any

	if future:get_status() ~= "rejected" then
		cache[key] = { future = future, at = os.clock() }
	end

	return future
end

return table.freeze({ get = get })

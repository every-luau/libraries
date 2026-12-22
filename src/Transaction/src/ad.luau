--!strict

const AdService = game:GetService("AdService") :: any
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)

const products = require("./product")
const prompts = require("./prompts")
const receipts = require("./receipts")
const remote = require("./remote")

type Future<T...> = Future.Future<T...>

export type RewardedAd = {
	set_rule: (self: RewardedAd, rule: (player: Player) -> boolean) -> RewardedAd,
	is_available: (self: RewardedAd) -> Future<(boolean, string)>,
	show: (self: RewardedAd, player: Player?) -> Future<boolean>,
	get_product: (self: RewardedAd) -> products.DevProduct,
}

type Self = {
	_key: string,
	_product: products.Self,
	_placement: number?,
	_rule: ((player: Player) -> boolean)?,
	_prompts: prompts.Prompts,
}

const RECEIPT_PATIENCE = 60

const ads: { [string]: Self } = {}

const showing: { [Player]: Self } = {}

const RewardedAd = {}
RewardedAd.__index = RewardedAd

--[=[
	@class RewardedAd

	a video a player can watch for a developer product, from [Transaction.ad]

	the product gives its reward by the same path as when it is bought, so set
	it up once with [DevProduct:set_tome] or [DevProduct:set_handler]. the
	server must make the ad too, with the same product and placement

	```lua
	-- server
	Transaction.ad(coins):set_rule(function(player)
		return not in_round(player)
	end)

	-- client
	local ad = Transaction.ad(coins)
	button.Visible = ad:is_available():await()
	button.Activated:Connect(function()
		ad:show()
	end)
	```
]=]

--[=[
	@within RewardedAd
	@method set_rule
	@server
	@param rule (player: Player) -> boolean
	@return RewardedAd
	@error "set_rule runs on the server only"
	@error "set_rule needs a function"

	sets when a player can watch it, like not during a round. the ad is refused
	when `rule` returns anything but true. it runs on the server, so a client
	cannot go around it
]=]
function RewardedAd.set_rule(self: Self, rule: (player: Player) -> boolean): any
	if not RunService:IsServer() then
		error("[Transaction] set_rule runs on the server only", 2)
	elseif type(rule) ~= "function" then
		error(`[Transaction] set_rule needs a function, got {typeof(rule)}`, 2)
	end

	self._rule = rule
	return self
end

--[=[
	@within RewardedAd
	@method is_available
	@client
	@return Future<(boolean, string)>
	@yields
	@error "is_available runs on a client only"

	returns a `Future` of whether Roblox has an ad for this player now, and the
	name of the `Enum.AdAvailabilityResult`, such as `"NoFill"` or
	`"PlayerIneligible"`. ask right before you show the button, and hide it when
	there is none
]=]
function RewardedAd.is_available(_self: Self): Future<(boolean, string)>
	if RunService:IsServer() then
		error("[Transaction] is_available runs on a client only", 2)
	end

	return Future.new(function(pass: (boolean, string) -> ())
		const format = (Enum :: any).AdFormat.RewardedVideo
		const result = AdService:GetAdAvailabilityNowAsync(format).AdAvailabilityResult
		pass(result.Name == "IsAvailable", result.Name)
	end) :: any
end

const function play(self: Self, player: Player)
	const product = self._product

	if showing[player] then
		error("they already watch an ad", 0)
	elseif self._rule and self._rule(player) ~= true then
		error("the rule of the ad refused", 0)
	end

	const prompt = self._prompts[player]
	showing[player] = self
	receipts.watch(player.UserId, product._id)

	task.spawn(function()
		const ok, result = pcall(function(): any
			const reward = AdService:CreateAdRewardFromDevProductId(product._id)

			if self._placement then
				return AdService:ShowRewardedVideoAdAsync(player, reward, self._placement)
			end

			return AdService:ShowRewardedVideoAdAsync(player, reward)
		end)

		showing[player] = nil

		if ok and result.Name == "ShowCompleted" then
			task.wait(RECEIPT_PATIENCE)

			if self._prompts[player] == prompt then
				prompts.fail(self._prompts, player, `the ad was watched but the product {product._id} is not given yet`)
			end
		elseif ok and result.Name == "ShowInterrupted" then
			prompts.settle(self._prompts, player, false)
		else
			prompts.fail(self._prompts, player, `the ad could not be shown: {if ok then result.Name else result}`)
		end

		if not showing[player] then
			receipts.watch(player.UserId, nil)
		end
	end)
end

--[=[
	@within RewardedAd
	@method show
	@param player Player? -- the local player by default, on a client
	@return Future<boolean>
	@yields
	@error "show needs a Player"
	@error "show on a client only works for the local player"
	@error "has nothing to give yet" -- on the server, when its product has no set_tome or set_handler

	shows the ad, and returns a `Future`: true once the server gave the product,
	false when the player closed the ad before its end. it rejects, saying why,
	when there is no ad to show or when the rule of the server refused

	on a client, it checks [RewardedAd:is_available] first
]=]
function RewardedAd.show(self: Self, player: Player?): Future<boolean>
	if RunService:IsServer() then
		if typeof(player) ~= "Instance" or not (player :: Player):IsA("Player") then
			error(`[Transaction] show needs a Player, got {typeof(player)}`, 2)
		elseif not self._product._bound then
			error(
				`[Transaction] the product {self._product._id} has nothing to give yet, use set_tome or set_handler first`,
				2
			)
		end

		return prompts.open(self._prompts, player :: Player, function()
			if showing[player :: Player] ~= self then
				play(self, player :: Player)
			end
		end)
	end

	const me = Players.LocalPlayer
	if player ~= nil and player ~= me then
		error("[Transaction] show on a client only works for the local player", 2)
	end

	return Future.new(function(pass: (boolean) -> ())
		const available, why = RewardedAd.is_available(self):await()
		if not available then
			error(`[Transaction] there is no ad to show: {why}`, 0)
		end

		const answer = prompts.open(self._prompts, me, function()
			remote.ask("ad", self._key)
		end)

		pass(answer:await())
	end) :: any
end

--[=[
	@within RewardedAd
	@method get_product
	@return DevProduct

	returns the product it gives
]=]
function RewardedAd.get_product(self: Self): any
	return self._product
end

function RewardedAd.__tostring(self: Self): string
	return `RewardedAd({self._key})`
end

const ad = {}

function ad.get(product: products.Self, placement: number?): Self
	const key = `{product._id}/{placement or ""}`
	local found = ads[key]

	if not found then
		found = setmetatable({
			_key = key,
			_product = product,
			_placement = placement,
			_prompts = prompts.new(),
		}, RewardedAd) :: any

		ads[key] = found
	end

	return found
end

function ad.start()
	if not RunService:IsServer() then
		remote.on_client("ad", function(key: string, result: boolean?, why: string)
			const found = ads[key]
			if found and result ~= nil then
				prompts.settle(found._prompts, Players.LocalPlayer, result)
			elseif found then
				prompts.fail(found._prompts, Players.LocalPlayer, why)
			end
		end)

		return
	end

	receipts.granted:connect(function(purchase: receipts.Purchase)
		const player = purchase.player
		if player and purchase.source == "ad" then
			receipts.watch(purchase.user_id, nil)
			for _, found in ads do
				if found._product._id == purchase.product_id then
					prompts.settle(found._prompts, player, true)
				end
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		showing[player] = nil
	end)

	remote.on_server("ad", function(player: Player, key: any)
		const found = if type(key) == "string" then ads[key] else nil
		if not found then
			if type(key) == "string" and #key < 50 then
				remote.tell(player, "ad", key, nil, "the server has no such ad, make it there too with Transaction.ad")
			end

			return
		end

		const ok, result = pcall(function(): boolean
			return (RewardedAd.show(found, player) :: any):await()
		end)

		if ok then
			remote.tell(player, "ad", key, result)
		else
			remote.tell(player, "ad", key, nil, (string.gsub(tostring(result), "^%[Transaction%] ", "")))
		end
	end)
end

return ad

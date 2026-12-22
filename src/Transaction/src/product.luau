--!strict

const MarketplaceService = game:GetService("MarketplaceService") :: any
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)

const info = require("./info")
const prompts = require("./prompts")
const receipts = require("./receipts")

type Future<T...> = Future.Future<T...>
export type Purchase = receipts.Purchase

export type DevProduct = {
	set_handler: (self: DevProduct, handler: (purchase: Purchase) -> boolean) -> DevProduct,
	set_tome: (self: DevProduct, tome: any, give: (page: any, purchase: Purchase) -> ()) -> DevProduct,
	prompt: (self: DevProduct, player: Player?) -> Future<boolean>,
	get_info: (self: DevProduct) -> Future<info.TransactionInfo>,
	get_id: (self: DevProduct) -> number,
}

export type Self = {
	_id: number,
	_bound: boolean,
	_prompts: prompts.Prompts,
}

const RECEIPT_PATIENCE = 60

const products: { [number]: Self } = {}

const DevProduct = {}
DevProduct.__index = DevProduct

--[=[
	@class DevProduct

	a developer product, what a player can buy many times, from
	[Transaction.product]

	the server says what it gives, with [DevProduct:set_tome] for what is saved
	or [DevProduct:set_handler] for what only lasts in this server. it runs when
	the receipt of Roblox comes, never because a client said so

	```lua
	local coins = Transaction.product(123456):set_tome(PlayerData, function(page)
		page:increment("coins", 100)
	end)
	```
]=]

const function bind(self: Self, said: string, give: receipts.Give)
	if not RunService:IsServer() then
		error(`[Transaction] {said} runs on the server only`, 3)
	elseif self._bound then
		error(`[Transaction] the product {self._id} already has something to give`, 3)
	end

	const ok, why = pcall(receipts.bind, self._id, `the product {self._id}`, give)
	if not ok then
		error(`[Transaction] could not take the receipts of the product {self._id}: {why}`, 3)
	end

	self._bound = true
end

--[=[
	@within DevProduct
	@method set_handler
	@server
	@param handler (purchase: Purchase) -> boolean
	@return DevProduct
	@error "set_handler runs on the server only"
	@error "set_handler needs a function"
	@error "already has something to give"

	sets what the product gives when it only lasts in this server, like a
	revive or a boost for the round. `handler` returns true once it is given.
	with anything else, or an error, Roblox sends the receipt again later

	`handler` runs once for each purchase in this server. it does not run for a
	player who left: Roblox sends the receipt again when they come back

	for anything saved, use [DevProduct:set_tome]: a handler that writes data
	on its own can give twice, when the server closes between the save and the
	answer

	```lua
	Transaction.product(123456):set_handler(function(purchase)
		return revive(purchase.player)
	end)
	```
]=]
function DevProduct.set_handler(self: Self, handler: (purchase: Purchase) -> boolean): any
	if type(handler) ~= "function" then
		error(`[Transaction] set_handler needs a function, got {typeof(handler)}`, 2)
	end

	bind(self, "set_handler", function(purchase: Purchase): (boolean, string?)
		if not purchase.player then
			return false, "they left the server"
		end

		return handler(purchase) == true, "the handler did not return true"
	end)

	return self
end

const function change(give: (page: any, purchase: Purchase) -> (), page: any, purchase: Purchase)
	const thread = coroutine.create(give)
	const ok, why = coroutine.resume(thread, page, purchase)

	if not ok then
		error(why, 0)
	elseif coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		error("the function of set_tome cannot yield", 0)
	end
end

--[=[
	@within DevProduct
	@method set_tome
	@server
	@param tome Tome -- a tome of players, from the Tome library
	@param give (page: ServerPage, purchase: Purchase) -> ()
	@return DevProduct
	@error "set_tome runs on the server only"
	@error "set_tome needs a Tome"
	@error "set_tome needs a function"
	@error "already has something to give"

	sets what the product changes in the saved data of the player. `give` makes
	its changes on their page without committing: Transaction commits them with
	the id of the purchase, saves, and only then tells Roblox that it is done

	the id is saved with the data, so a receipt sent twice, or to two servers,
	gives once. it also works for a player who left right after they paid.
	`give` cannot yield

	```lua
	Transaction.product(123456):set_tome(PlayerData, function(page, purchase)
		page:increment("coins", 100)
	end)
	```
]=]
function DevProduct.set_tome(self: Self, tome: any, give: (page: any, purchase: Purchase) -> ()): any
	if type(tome) ~= "table" or type(tome.open) ~= "function" then
		error(`[Transaction] set_tome needs a Tome, got {typeof(tome)}`, 2)
	elseif type(give) ~= "function" then
		error(`[Transaction] set_tome needs a function, got {typeof(give)}`, 2)
	end

	bind(self, "set_tome", function(purchase: Purchase): (boolean, string?)
		const page = (tome :: any):open(purchase.user_id):await()
		if page:has_changes() then
			page:commit()
		end

		const ok, why = pcall(change, give, page, purchase)
		local done, reason = ok, why

		if ok then
			const commit, refused = page:commit(`product {self._id}`, purchase.id)
			done = commit ~= nil or refused == "applied"
			reason = `the commit was {refused}`
		else
			page:discard()
		end

		if not page:get_player() then
			page:close_after_save()
		end

		if page:save():await() ~= true and done then
			return false, "the data could not be saved"
		end

		return done, if done then nil else tostring(reason)
	end)

	return self
end

--[=[
	@within DevProduct
	@method prompt
	@param player Player? -- the local player by default, on a client
	@return Future<boolean>
	@yields
	@error "prompt needs a Player"
	@error "prompt on a client only works for the local player"
	@error "has nothing to give yet" -- on the server, without set_tome or set_handler

	asks `player` to buy it, and returns a `Future`: true once the server gave
	it, false when they closed the prompt without buying. it rejects when they
	paid and the server has not given it after a minute

	use it for the screen only, like a thank you. what is bought is given by
	[DevProduct:set_tome] or [DevProduct:set_handler]

	```lua
	button.Activated:Connect(function()
		if coins:prompt():await() then
			play_confetti()
		end
	end)
	```
]=]
function DevProduct.prompt(self: Self, player: Player?): Future<boolean>
	local found = player

	if RunService:IsServer() then
		if not self._bound then
			error(`[Transaction] the product {self._id} has nothing to give yet, use set_tome or set_handler first`, 2)
		end
	else
		found = found or Players.LocalPlayer

		if found ~= Players.LocalPlayer then
			error("[Transaction] prompt on a client only works for the local player", 2)
		end
	end

	if typeof(found) ~= "Instance" or not (found :: Player):IsA("Player") then
		error(`[Transaction] prompt needs a Player, got {typeof(found)}`, 2)
	end

	return prompts.open(self._prompts, found :: Player, function()
		MarketplaceService:PromptProductPurchase(found, self._id)
	end)
end

--[=[
	@within DevProduct
	@method get_info
	@return Future<TransactionInfo>
	@yields

	returns a `Future` of its name, its description, its icon and its price,
	kept for 5 minutes. ask for it on the client to show a price, since Roblox
	gives players different ones
]=]
function DevProduct.get_info(self: Self): Future<info.TransactionInfo>
	return info.get("product", self._id)
end

--[=[
	@within DevProduct
	@method get_id
	@return number

	returns its id on Roblox
]=]
function DevProduct.get_id(self: Self): number
	return self._id
end

function DevProduct.__tostring(self: Self): string
	return `DevProduct({self._id})`
end

const product = {}

function product.get(id: number): Self
	local found = products[id]
	if not found then
		found = setmetatable({ _id = id, _bound = false, _prompts = prompts.new() }, DevProduct) :: any
		products[id] = found
	end

	return found
end

function product.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == DevProduct
end

function product.start()
	receipts.granted:connect(function(purchase: Purchase)
		const found = products[purchase.product_id]
		if found and purchase.player then
			prompts.settle(found._prompts, purchase.player, true)
		end
	end)

	MarketplaceService.PromptProductPurchaseFinished:Connect(function(user_id: number, id: number, bought: boolean)
		const found = products[id]
		const player = Players:GetPlayerByUserId(user_id)
		const prompt = if found and player then found._prompts[player] else nil

		if not prompt then
			return
		elseif not bought then
			prompts.settle(found._prompts, player :: Player, false)
			return
		end

		task.delay(RECEIPT_PATIENCE, function()
			if found._prompts[player :: Player] == prompt then
				prompts.fail(found._prompts, player :: Player, `the product {id} is not given yet, Roblox will send the receipt again`)
			end
		end)
	end)
end

return product

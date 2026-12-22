--!strict

const MarketplaceService = game:GetService("MarketplaceService") :: any
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)
const Signal = require(script.Parent.Parent.Signal)

const ownership = require("./ownership")
const remote = require("./remote")

type Ownership = ownership.Self

const PASS_REFRESH = 120

const PATIENCE = 15

const MOST_ASKED = 50
const LONGEST_ID = 100

const passes: { [number]: Ownership } = {}
const subscriptions: { [string]: Ownership } = {}
local plus: Ownership? = nil

const asked: { [Player]: { [string]: boolean } } = {}

const answers = (Signal.new() :: any) :: Signal.Signal<string, boolean>

const perks = {}

function perks.pass(id: number): Ownership
	local pass = passes[id]
	if not pass then
		pass = ownership.new({
			kind = "pass",
			id = id,
			name = `the pass {id}`,
			read = function(person: any): boolean
				return MarketplaceService:UserOwnsGamePassAsync(Person.for_engine(person), id)
			end,
			reads_absent = true,
			refresh = PASS_REFRESH,
			show = function(player: Player)
				MarketplaceService:PromptGamePassPurchase(player, id)
			end,
		})

		passes[id] = pass
	end

	return pass
end

const function answer(player: Player, id: string, owned: boolean)
	remote.tell(player, "subscription", id, owned)
end

const function ask_server(id: string): boolean
	local connection: Connection.Connection
	const reply: Future.Future<boolean> = Future.new(function(pass: (boolean) -> ())
		connection = answers:connect(function(about: string, owned: boolean)
			if about == id then
				pass(owned)
			end
		end)

		remote.ask("subscription", id)
	end) :: any

	const limited = reply:timeout(PATIENCE, "the server has not answered, it needs Transaction.subscription with the same id")
	const ok, result = pcall(limited.await, limited)
	connection:disconnect()

	if not ok then
		error(result, 0)
	end

	return result
end

function perks.subscription(id: string): Ownership
	local subscription = subscriptions[id]
	if subscription then
		return subscription
	end

	const is_server = RunService:IsServer()
	subscription = ownership.new({
		kind = "subscription",
		id = id,
		name = `the subscription {id}`,
		read = function(player: any): boolean
			if is_server then
				return MarketplaceService:GetUserSubscriptionStatusAsync(player, id).IsSubscribed == true
			end

			return ask_server(id)
		end,
		reads_absent = false,
		show = function(player: Player)
			MarketplaceService:PromptSubscriptionPurchase(player, id)
		end,
	})

	subscriptions[id] = subscription

	if is_server then
		ownership.on_known(subscription, function(player: Player, owned: boolean)
			if asked[player] and asked[player][id] then
				answer(player, id, owned)
			end
		end)

		for player, owned in subscription._states do
			if asked[player] and asked[player][id] then
				answer(player, id, owned)
			end
		end
	end

	return subscription
end

function perks.plus(): Ownership
	if plus then
		return plus
	end

	const made = ownership.new({
		kind = "plus",
		name = "Roblox Plus",
		id = nil,
		read = function(player: any): boolean
			return player.HasRobloxSubscription == true
		end,
		reads_absent = false,
		show = function(player: Player)
			MarketplaceService:PromptRobloxSubscriptionPurchase(player)
		end,
	})

	plus = made

	const function follow(player: Player)
		(player :: any):GetPropertyChangedSignal("HasRobloxSubscription"):Connect(function()
			ownership.check_again(made, player)
		end)
	end

	if RunService:IsServer() then
		Players.PlayerAdded:Connect(follow)
		for _, player in Players:GetPlayers() do
			follow(player)
		end
	else
		follow(Players.LocalPlayer)
	end

	return made
end

function perks.start()
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, id: number, bought: boolean)
		if passes[id] then
			ownership.closed(passes[id], player, bought)
		end
	end)

	MarketplaceService.PromptSubscriptionPurchaseFinished:Connect(function(player: Player, id: string, tried: boolean)
		if subscriptions[id] then
			ownership.closed(subscriptions[id], player, tried)
		end
	end)

	MarketplaceService.PromptRobloxSubscriptionPurchaseFinished:Connect(function(player: Player, tried: boolean)
		if plus then
			ownership.closed(plus, player, tried)
		end
	end)

	if not RunService:IsServer() then
		remote.on_client("subscription", function(id: string, owned: boolean)
			if subscriptions[id] then
				ownership.set_state(subscriptions[id], Players.LocalPlayer, owned)
				answers:fire(id, owned)
			end
		end)

		return
	end

	(Players :: any).UserSubscriptionStatusChanged:Connect(function(player: Player, id: string)
		if subscriptions[id] then
			ownership.check_again(subscriptions[id], player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		asked[player] = nil
	end)

	remote.on_server("subscription", function(player: Player, id: any)
		if type(id) ~= "string" or #id > LONGEST_ID then
			return
		end

		const ids = asked[player] or {}
		asked[player] = ids

		if not ids[id] then
			local count = 0
			for _ in ids do
				count += 1
			end

			if count >= MOST_ASKED then
				return
			end

			ids[id] = true
		end

		const subscription = subscriptions[id]
		const owned = if subscription then subscription._states[player] else nil

		if owned ~= nil then
			answer(player, id, owned)
		end
	end)
end

return perks

--!strict

const Players = game:GetService("Players")
const TeleportService = game:GetService("TeleportService")

const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)

const registry = require("./registry")
const types = require("./types")

type Future<T...> = types.Future<T...>
type Person = types.Person
type Reason = types.Reason
type Result = types.Result
type Route = registry.Route

const GROUP = 50

const FLOODED = 15
const TIMEOUT = 60

const FINAL: { [string]: Reason } = {
	GameNotFound = "not_found",
	Unauthorized = "refused",
	IsTeleporting = "busy",
}

const GONE: { [string]: Reason } = {
	GameFull = "full",
	GameEnded = "ended",
}

const WARNED: { [string]: true } = {
	not_found = true,
	flooded = true,
	failed = true,
	timeout = true,
}

type Trip = {
	place: number,
	route: Route,
	data: any,
	attempts: number,
	pending: number,
	sent: { Player },
	failed: { types.Failure },
	finish: () -> (),
}

type Traveler = {
	player: Player,
	given: Person,
	trip: Trip,
	tries: number,
	turn: number,
	flying: boolean,
	done: boolean,
}

export type Destination = () -> (number?, Route?, Reason?, string?)

const travelers: { [Player]: Traveler } = {}

const function settle(traveler: Traveler, reason: Reason?, message: string?)
	if traveler.done then
		return
	end

	traveler.done = true
	travelers[traveler.player] = nil

	const trip = traveler.trip

	if reason then
		const said = message or reason
		table.insert(trip.failed, table.freeze({ player = traveler.given, reason = reason, message = said }))

		if WARNED[reason] then
			warn(`[Portal] could not send {traveler.player.Name} to place {trip.place}: {said} ({reason})`)
		end
	else
		table.insert(trip.sent, traveler.player)
	end

	trip.pending -= 1

	if trip.pending == 0 then
		trip.finish()
	end
end

const function options_of(trip: Trip): TeleportOptions
	const options = Instance.new("TeleportOptions")
	const route = trip.route

	if route.kind == "public" then
		options.ForcePublicServer = true
	elseif route.kind == "server" then
		options.ServerInstanceId = route.id
	elseif route.kind == "reserved" then
		options.ReservedServerId = route.id
	elseif route.kind == "private" then
		options.VipServerId = route.id
	end

	if trip.data ~= nil then
		options:SetTeleportData(trip.data)
	end

	return options
end

const function backoff(tries: number): number
	return 2 ^ (tries - 1)
end

const function launch(trip: Trip, group: { Traveler }, options: TeleportOptions)
	while true do
		const batch: { Traveler } = {}
		const players: { Player } = {}
		const turns: { number } = {}

		for _, traveler in group do
			if not traveler.done then
				traveler.tries += 1
				traveler.turn += 1
				traveler.flying = true

				table.insert(batch, traveler)
				table.insert(players, traveler.player)
				table.insert(turns, traveler.turn)
			end
		end

		if #batch == 0 then
			return
		end

		const ok, err = pcall(function()
			TeleportService:TeleportAsync(trip.place, players, options)
		end)

		if ok then
			task.delay(TIMEOUT, function()
				for index, traveler in batch do
					if traveler.turn == turns[index] then
						settle(traveler, "timeout", `nothing happened for {TIMEOUT} seconds`)
					end
				end
			end)

			return
		end

		const again: { Traveler } = {}
		for index, traveler in batch do
			if traveler.done or traveler.turn ~= turns[index] then
				continue
			end

			traveler.flying = false

			if traveler.tries >= trip.attempts then
				settle(traveler, "failed", tostring(err))
			else
				table.insert(again, traveler)
			end
		end

		if #again == 0 then
			return
		end

		task.wait(backoff(again[1].tries))
		group = again
	end
end

const function on_failed(player: Player, result: Enum.TeleportResult, said: string, _place: number, options: TeleportOptions)
	const traveler = travelers[player]
	if traveler == nil or not traveler.flying then
		return
	end

	traveler.flying = false
	traveler.turn += 1

	const trip = traveler.trip
	const name = result.Name
	const message = if said ~= "" then said else name

	const final = FINAL[name]
	if final then
		settle(traveler, final, message)
		return
	end

	const gone = GONE[name]
	const chosen_by_roblox = trip.route.kind == "any" or trip.route.kind == "public"

	if gone and not chosen_by_roblox then
		settle(traveler, gone, message)
		return
	end

	if traveler.tries >= trip.attempts then
		settle(traveler, gone or (if name == "Flooded" then "flooded" else "failed"), message)
		return
	end

	task.wait(if name == "Flooded" then FLOODED else backoff(traveler.tries))
	launch(trip, { traveler }, if gone then options_of(trip) else options)
end

const function on_removing(player: Player)
	const traveler = travelers[player]
	if traveler == nil then
		return
	end

	if traveler.flying then
		settle(traveler)
	else
		settle(traveler, "left", "the player left before being sent")
	end
end

const trips = {}

function trips.send(people: { Person }, data: any, attempts: number, destination: Destination): Future<Result>
	return Future.new(function(pass: (Result) -> ())
		const trip: Trip
			= { place = 0, route = { kind = "any", id = "" }, data = data, attempts = attempts, pending = 0, sent = {}, failed = {} } :: any
		function trip.finish()
			pass(table.freeze({ sent = trip.sent, failed = trip.failed }) :: any)
		end

		const group: { Traveler } = {}
		for _, given in people do
			const player = Person.get_player(given)
			if player == nil then
				table.insert(trip.failed, { player = given, reason = "left", message = "the player is not in this server" } :: any)
				continue
			end

			const current = travelers[player]
			if current and current.trip == trip then
				continue
			elseif current then
				table.insert(trip.failed, { player = given, reason = "busy", message = "the player is already being sent" } :: any)
				continue
			end

			const traveler: Traveler =
				{ player = player, given = given, trip = trip, tries = 0, turn = 0, flying = false, done = false }
			travelers[player] = traveler
			table.insert(group, traveler)
		end

		trip.pending = #group

		if #group == 0 then
			trip.finish()
			return
		end

		const ok, place, route, reason, message = pcall(destination)
		if not ok or place == nil or route == nil then
			for _, traveler in group do
				settle(traveler, if ok then reason or "failed" else "failed", if ok then message else tostring(place))
			end

			return
		end

		trip.place = place
		trip.route = route

		const made, options = pcall(options_of, trip)
		if not made then
			for _, traveler in group do
				settle(traveler, "failed", tostring(options))
			end

			return
		end

		for first = 1, #group, GROUP do
			const batch = table.move(group, first, math.min(first + GROUP - 1, #group), 1, {})
			task.spawn(launch, trip, batch, options)
		end
	end)
end

function trips.start()
	TeleportService.TeleportInitFailed:Connect(on_failed :: any)
	Players.PlayerRemoving:Connect(on_removing)
end

return trips

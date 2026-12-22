--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Parent.Connection)
const Retryer = require(script.Parent.Parent.Retryer)
const Signal = require(script.Parent.Parent.Signal)
const Thread = require(script.Parent.Parent.Thread)
const Void = require(script.Parent.Parent.Void)

type Connection = Connection.Connection
type Void = Void.Void

export type Callback = (friend: Player, void: Void, invited: boolean) -> ()

type Link = {
	a: Player,
	b: Player,
	voids: { [Watcher]: Void },
}

type Watcher = {
	player: Player,
	callback: Callback,
}

const REFRESH = 60

const ATTEMPTS = 3

const links: { [Player]: { [Player]: Link } } = {}
const watchers: { [Watcher]: boolean } = {}

const arrivals: { [Player]: number } = {}
local arrived = 0

const circle = {
	joined = (Signal.new() :: any) :: Signal.Signal<Player, Player, boolean>,
	changed = (Signal.new() :: any) :: Signal.Signal<Player, number>,
}

function circle.inviter_of(player: Player): number?
	const ok, data = pcall(function(): any
		return player:GetJoinData()
	end)

	const id = if ok and type(data) == "table" then data.ReferredByPlayerId else nil
	return if type(id) == "number" and id ~= 0 then id else nil
end

const function was_invited(friend: Player, player: Player): boolean
	return circle.inviter_of(friend) == player.UserId
end

function circle.friends_of(player: Player): { Player }
	const list = {}
	for friend in links[player] or {} do
		table.insert(list, friend)
	end

	return list
end

function circle.count(player: Player): number
	local total = 0
	for _ in links[player] or {} do
		total += 1
	end

	return total
end

const function show(link: Link, watcher: Watcher)
	const friend = if link.a == watcher.player then link.b else link.a
	const void = Void.new()

	link.voids[watcher] = void
	Thread(watcher.callback, friend, void, was_invited(friend, watcher.player))
end

const function connect(a: Player, b: Player)
	if (links[a] and links[a][b]) or a.Parent ~= Players or b.Parent ~= Players then
		return
	end

	const link: Link = { a = a, b = b, voids = {} }

	links[a] = links[a] or {}
	links[b] = links[b] or {}

	links[a][b] = link
	links[b][a] = link

	for watcher in table.clone(watchers) do
		if watcher.player == a or watcher.player == b then
			show(link, watcher)
		end
	end

	circle.changed:fire(a, circle.count(a))
	circle.changed:fire(b, circle.count(b))
end

const function disconnect(link: Link)
	const a, b = link.a, link.b
	links[a][b] = nil
	links[b][a] = nil

	for _, void in link.voids do
		void:clean()
	end

	circle.changed:fire(a, circle.count(a))
	circle.changed:fire(b, circle.count(b))
end

const function ask_one_by_one(player: Player): { Player }?
	const list = {}
	for _, other in Players:GetPlayers() do
		if other ~= player then
			const ok, is_friend = Retryer.exp(0, 1.5, ATTEMPTS, player.IsFriendsWithAsync, player, other.User)
			if not ok then
				return nil
			elseif is_friend then
				table.insert(list, other)
			end
		end
	end

	return list
end

function circle.refresh(player: Player): boolean
	const before = Players:GetPlayers()
	const ok, found = Retryer.exp(0, 1.5, ATTEMPTS, function(): { Player }
		return (player :: any):GetFriendsInServerAsync()
	end)

	const list: { Player }? = if ok then found else ask_one_by_one(player)
	if not list then
		return false
	end

	for _, friend in list do
		connect(player, friend)
	end

	for friend, link in table.clone(links[player] or {}) do
		if not table.find(list, friend) and table.find(before, friend) then
			disconnect(link)
		end
	end

	return true
end

const function on_added(player: Player)
	if arrivals[player] then
		return
	end

	arrived += 1
	arrivals[player] = arrived

	if not circle.refresh(player) then
		warn(`[Friend] could not read the friends of {player.Name}, it tries again in {REFRESH} seconds`)
		return
	end

	for friend in table.clone(links[player] or {}) do
		if arrivals[friend] and arrivals[friend] < arrivals[player] then
			circle.joined:fire(player, friend, was_invited(player, friend))
		end
	end
end

const function on_removing(player: Player)
	arrivals[player] = nil
	for _, link in table.clone(links[player] or {}) do
		disconnect(link)
	end

	links[player] = nil
	for watcher in table.clone(watchers) do
		if watcher.player == player then
			watchers[watcher] = nil
		end
	end
end

function circle.watch(player: Player, callback: Callback): Connection
	const watcher: Watcher = { player = player, callback = callback }
	watchers[watcher] = true

	for _, link in table.clone(links[player] or {}) do
		show(link, watcher)
	end

	return Connection.new(function()
		watchers[watcher] = nil
		for _, link in links[player] or {} do
			const void = link.voids[watcher]
			if void then
				link.voids[watcher] = nil
				void:clean()
			end
		end
	end)
end

function circle.start()
	Players.PlayerRemoving:Connect(on_removing)

	if RunService:IsServer() then
		Players.PlayerAdded:Connect(on_added)
		for _, player in Players:GetPlayers() do
			task.spawn(on_added, player)
		end
	else
		const me = Players.LocalPlayer
		task.spawn(on_added, me)
		Players.PlayerAdded:Connect(function(other: Player)
			arrived += 1
			arrivals[other] = arrived

			if circle.refresh(me) and links[me] and links[me][other] then
				circle.joined:fire(other, me, was_invited(other, me))
			end
		end)
	end

	task.spawn(function()
		while true do
			task.wait(REFRESH)
			const list = if RunService:IsServer() then Players:GetPlayers() else { Players.LocalPlayer }

			for _, player in list do
				task.spawn(circle.refresh, player)
			end
		end
	end)
end

return circle

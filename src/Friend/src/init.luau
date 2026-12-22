--!strict
--[=[
	@class Friend

	Friend tells which players are friends, says when a friend joins and who invited them, sends invites, and makes the avatar of a friend

	every friend of a player in the server is followed, now and later, so a
	friend boost or a tag over their head takes a few lines

	```lua
	local Friend = require(path.to.Friend)

	-- 10% more coins for each friend in the server
	Friend.observe_count(player, function(count)
		player:SetAttribute("CoinBoost", 1 + 0.1 * count)
	end)

	-- a reward for the player whose friend came from their invite
	Friend.joined:connect(function(friend, player, invited)
		if invited then
			give_coins(player, 500)
		end
	end)
	```

	:::info
	require Friend on the server to follow every player. a client only follows
	the friends of its own player, and does not know who invited whom
	:::

	:::info
	two players who become friends while they play are found within a minute, or
	right away with [Friend.refresh]
	:::
]=]

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Connection = require(script.Parent.Connection)
const Future = require(script.Parent.Future)
const Person = require(script.Parent.Person)
const Retryer = require(script.Parent.Retryer)
const Signal = require(script.Parent.Signal)
const Void = require(script.Parent.Void)

const circle = require("@self/circle")
const invites = require("@self/invite")

export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type FriendInvite = invites.FriendInvite
export type Person = Person.Person
export type Signal<T...> = Signal.Signal<T...>
export type Void = Void.Void

--[=[
	@within Friend
	@interface FriendInfo
	.user_id number
	.name string -- the username
	.display_name string

	a friend, in this experience or not
]=]
export type FriendInfo = {
	user_id: number,
	name: string,
	display_name: string,
}

--[=[
	@within Friend
	@interface FriendPlace
	.user User -- who it is
	.player Player? -- their Player, when they are in this server
	.place_id number -- the place of the experience they are in
	.server_id string -- the JobId of their server

	a friend who plays this experience right now, in any server
]=]
export type FriendPlace = {
	user: User,
	player: Player?,
	place_id: number,
	server_id: string,
}

const ATTEMPTS = 4
const RETRY_BASE = 1.5

const LIST_LIFETIME = 300

const AVATAR_TRIES = 5

type List = { future: Future<{ FriendInfo }>, at: number }
const lists: { [string]: List } = {}

const function check_player(value: any, said: string)
	if typeof(value) ~= "Instance" or not (value :: any):IsA("Player") then
		error(`[Friend] {said} needs a Player, got {typeof(value)}`, 3)
	end

	if not RunService:IsServer() and value ~= Players.LocalPlayer then
		error(`[Friend] {said} on a client only works for the local player`, 3)
	end
end

const function ask<T>(said: string, callback: () -> T): Future<T>
	return Future.new(function(pass: (T) -> (), fail: (any) -> ())
		const ok, result = Retryer.exp(0, RETRY_BASE, ATTEMPTS, callback)
		if ok then
			pass(result :: any)
		else
			fail(`[Friend] could not {said}: {result}`)
		end
	end) :: any
end

--[=[
	@within Friend
	@prop joined Signal<Player, Player, boolean>
	@readonly

	fires with a friend who joins the server, the player they are a friend of,
	and whether they came through an invite of that player. it fires once for
	each of their friends in the server

	```lua
	Friend.joined:connect(function(friend, player, invited)
		notify(player, `{friend.DisplayName} {if invited then "took your invite" else "joined"}!`)
	end)
	```
]=]

--[=[
	@within Friend
	@function are_friends
	@param player Player
	@param other Person
	@return Future<boolean>
	@yields
	@error "are_friends needs a Player"
	@error "are_friends on a client only works for the local player"

	returns a `Future` of whether `player` is a friend of `other`, who can be in
	the server or not
]=]
const function are_friends(player: Player, other: Person): Future<boolean>
	check_player(player, "are_friends")
	Person.check(other, "are_friends", 3)

	const found = Person.get_player(other)
	if found and table.find(circle.friends_of(player), found) then
		return Future.resolve(true) :: any
	end

	return ask(`check the friends of {player.Name}`, function(): boolean
		return player:IsFriendsWithAsync(Person.for_engine(other) :: any)
	end)
end

--[=[
	@within Friend
	@function get_here
	@param player Player
	@return { Player }
	@error "get_here needs a Player"
	@error "get_here on a client only works for the local player"

	returns the friends of `player` in this server, as far as it knows now. it
	is empty for the moment it takes to ask Roblox after they join, so follow
	them with [Friend.observe] when it matters
]=]
const function get_here(player: Player): { Player }
	check_player(player, "get_here")
	return circle.friends_of(player)
end

--[=[
	@within Friend
	@function observe
	@param player Player
	@param callback (friend: Player, void: Void, invited: boolean) -> ()
	@return Connection
	@error "observe needs a Player"
	@error "observe on a client only works for the local player"

	calls `callback` for each friend of `player` in the server, now and later,
	with a `Void` cleaned when the friend leaves, and whether `player` invited
	them

	```lua
	Friend.observe(Players.LocalPlayer, function(friend, void)
		void:add(show_friend_icon(friend))
	end)
	```
]=]
const function observe(player: Player, callback: (friend: Player, void: Void, invited: boolean) -> ()): Connection
	check_player(player, "observe")

	if type(callback) ~= "function" then
		error(`[Friend] observe needs a function, got {typeof(callback)}`, 2)
	end

	return circle.watch(player, callback)
end

--[=[
	@within Friend
	@function observe_count
	@param player Player
	@param callback (count: number) -> ()
	@return Connection
	@error "observe_count needs a Player"
	@error "observe_count on a client only works for the local player"

	calls `callback` with how many friends of `player` are in the server, right
	away then each time it changes
]=]
const function observe_count(player: Player, callback: (count: number) -> ()): Connection
	check_player(player, "observe_count")

	if type(callback) ~= "function" then
		error(`[Friend] observe_count needs a function, got {typeof(callback)}`, 2)
	end

	const connection = circle.changed:connect(function(who: Player, count: number)
		if who == player then
			callback(count)
		end
	end)

	callback(circle.count(player))
	return connection
end

--[=[
	@within Friend
	@function refresh
	@param player Player
	@return Future<{ Player }>
	@yields
	@error "refresh needs a Player"
	@error "refresh on a client only works for the local player"

	asks Roblox again for the friends of `player` in the server, and returns a
	`Future` of them
]=]
const function refresh(player: Player): Future<{ Player }>
	check_player(player, "refresh")
	return Future.new(function(pass: ({ Player }) -> (), fail: (any) -> ())
		if circle.refresh(player) then
			pass(circle.friends_of(player))
		else
			fail(`[Friend] could not read the friends of {player.Name}`)
		end
	end) :: any
end

--[=[
	@within Friend
	@function get_in_game
	@param player Player
	@return Future<{ FriendPlace }>
	@yields
	@error "get_in_game needs a Player"
	@error "get_in_game on a client only works for the local player"

	returns a `Future` of the friends of `player` who play this experience right
	now, in every server and every place

	```lua
	local friends = Friend.get_in_game(player):await()
	label.Text = `{#friends} friends are playing`

	-- go to the first one, with the Portal library
	Portal.follow(player, friends[1].user)
	```
]=]
const function get_in_game(player: Player): Future<{ FriendPlace }>
	check_player(player, "get_in_game")
	return ask(`find the friends of {player.Name} in the game`, function(): { FriendPlace }
		const list = {}
		for _, entry in (player :: any):GetFriendsInUniverseAsync() do
			table.insert(list, {
				user = entry.User,
				player = Person.get_player(entry.User),
				place_id = entry.PlaceId,
				server_id = entry.GameId,
			})
		end

		return list
	end)
end

--[=[
	@within Friend
	@function get_played
	@param player Player
	@return Future<{ number }>
	@yields
	@error "get_played needs a Player"
	@error "get_played on a client only works for the local player"

	returns a `Future` of the UserIds of the friends of `player` who played this
	experience before: the ones to show in a leaderboard of friends
]=]
const function get_played(player: Player): Future<{ number }>
	check_player(player, "get_played")
	return ask(`find which friends of {player.Name} played`, function(): { number }
		return (player :: any):GetFriendsWhoPlayedAsync()
	end)
end

const function read_friends(player: Person): { FriendInfo }
	const pages = Players:GetFriendsAsync(Person.for_engine(player) :: any)
	const list = {}

	while true do
		for _, entry in pages:GetCurrentPage() :: { any } do
			table.insert(list, {
				user_id = entry.Id,
				name = entry.Username,
				display_name = entry.DisplayName,
			})
		end

		if pages.IsFinished then
			return list
		end

		pages:AdvanceToNextPageAsync()
	end
end

--[=[
	@within Friend
	@function get_all
	@param player Person
	@return Future<{ FriendInfo }>
	@yields
	@error "get_all needs a Player, a User or a UserId"

	returns a `Future` of every friend of `player`, in the game or not. the list
	is kept for 5 minutes. do not change it, every call gives the same one
]=]
const function get_all(player: Person): Future<{ FriendInfo }>
	Person.check(player, "get_all", 3)
	const key = Person.get_key(player)
	const kept = lists[key]

	if kept and os.clock() - kept.at < LIST_LIFETIME and kept.future:get_status() ~= "rejected" then
		return kept.future
	end

	const future = ask(`read the friends of {key}`, function(): { FriendInfo }
		return read_friends(player)
	end)

	lists[key] = { future = future, at = os.clock() }
	return future
end

--[=[
	@within Friend
	@function pick
	@param player Person
	@param count number? -- 1 by default
	@return Future<{ FriendInfo }>
	@yields
	@error "pick needs a Player, a User or a UserId"
	@error "pick needs a whole number above 0"

	returns a `Future` of friends of `player` taken at random, never the same
	one twice. there are fewer than `count` when they have fewer friends
]=]
const function pick(player: Person, count: number?): Future<{ FriendInfo }>
	Person.check(player, "pick", 3)
	const wanted = count or 1

	if type(wanted) ~= "number" or wanted < 1 or wanted % 1 ~= 0 then
		error(`[Friend] pick needs a whole number above 0, got {tostring(wanted)}`, 2)
	end

	return get_all(player):and_then(function(list: { FriendInfo })
		const pool = table.clone(list)
		const picked = {}

		for index = 1, math.min(wanted, #pool) do
			table.insert(picked, table.remove(pool, math.random(#pool)) :: FriendInfo)
		end

		return picked
	end) :: any
end

--[=[
	@within Friend
	@function create_character
	@param player Person
	@return Future<Model>
	@yields
	@error "create_character needs a Player, a User or a UserId"

	returns a `Future` of a character that looks like `player`, with their
	clothes and accessories, not in the workspace yet
]=]
const function create_character(player: Person): Future<Model>
	Person.check(player, "create_character", 3)
	return ask(`make the character of {Person.get_key(player)}`, function(): Model
		return Players:CreateHumanoidModelFromUserIdAsync(Person.for_engine(player) :: any)
	end)
end

--[=[
	@within Friend
	@function create_random_character
	@param player Person
	@return Future<Model?, FriendInfo?>
	@yields
	@error "create_random_character needs a Player, a User or a UserId"

	returns a `Future` of a character that looks like a friend of `player` taken
	at random, and who it is, or nil when they have no friend. it tries another
	friend when the avatar of one does not load

	```lua
	-- the shopkeeper is one of your friends
	local model, friend = Friend.create_random_character(player):await()
	if model then
		model.Name = friend.display_name
		model:PivotTo(workspace.Shop.Counter.CFrame)
		model.Parent = workspace
	end
	```
]=]
const function create_random_character(player: Person): Future<Model?, FriendInfo?>
	Person.check(player, "create_random_character", 3)
	return Future.new(function(pass: (Model?, FriendInfo?) -> (), fail: (any) -> ())
		const ok, friends = pcall(function(): { FriendInfo }
			return pick(player, AVATAR_TRIES):await()
		end)

		if not ok then
			fail(friends)
			return
		elseif #friends == 0 then
			pass(nil, nil)
			return
		end

		local last: any = nil
		for _, friend in friends do
			const made, model = pcall(function(): Model
				return Players:CreateHumanoidModelFromUserIdAsync(friend.user_id)
			end)

			if made then
				pass(model, friend)
				return
			end

			last = model
		end

		fail(`[Friend] could not make the character of a friend of {Person.get_key(player)}: {last}`)
	end) :: any
end

--[=[
	@within Friend
	@function invite
	@return FriendInvite

	makes an invite, to show with [FriendInvite:prompt] or to send as a link
	with [FriendInvite:share]

	```lua
	Friend.invite():prompt(player)
	```
]=]
const function invite(): FriendInvite
	return invites.new()
end

--[=[
	@within Friend
	@function get_inviter
	@server
	@param player Player
	@return number?
	@error "get_inviter runs on the server only" -- called on a client
	@error "get_inviter needs a Player"

	returns the UserId of who invited `player`, or nil when they came on their
	own. Roblox says it, so it is safe to give a reward for it
]=]
const function get_inviter(player: Player): number?
	if not RunService:IsServer() then
		error("[Friend] get_inviter runs on the server only", 2)
	end

	check_player(player, "get_inviter")
	return circle.inviter_of(player)
end

--[=[
	@within Friend
	@function get_invite_data
	@param player Player
	@return any
	@error "get_invite_data needs a Player"

	returns the data of the invite `player` joined with, from
	[FriendInvite:set_data], or nil. the player can change it, so check it and
	never give a reward for it

	```lua
	local data = Friend.get_invite_data(player)
	local room = if type(data) == "table" then data.room else nil
	if rooms[room] then
		spawn_in(player, room)
	end
	```
]=]
const function get_invite_data(player: Player): any
	check_player(player, "get_invite_data")
	return invites.data_of(player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	lists[Person.get_key(player)] = nil
end)

circle.start()

return table.freeze({
	joined = circle.joined,
	are_friends = are_friends,
	get_here = get_here,
	observe = observe,
	observe_count = observe_count,
	refresh = refresh,
	get_in_game = get_in_game,
	get_played = get_played,
	get_all = get_all,
	pick = pick,
	create_character = create_character,
	create_random_character = create_random_character,
	invite = invite,
	get_inviter = get_inviter,
	get_invite_data = get_invite_data,
})

--[=[
	@class Person

	Person takes a player as a Player, a User or a UserId, and tells who it is

	Roblox now names users with the `User` datatype (`player.User`), and every
	engine function that took a UserId also takes a `User`. a `User` holds an
	id of its own for each experience, which is not the `UserId`, and each read
	of `player.User` is a new value, so it cannot be a table key. Person lets
	a library take any of the three, gives one key for all of them, and finds
	the `Player`, the `User`, the `UserId` and the name behind each

	```lua
	local Person = require(path.to.Person)

	local function give_coins(player: Person.Person, amount: number)
		local key = Person.get_key(player) -- the same for a Player, its User and its UserId
		coins[key] = (coins[key] or 0) + amount
	end

	give_coins(player, 10)
	give_coins(player.User, 10)
	give_coins(player.UserId, 10)
	```

	:::info
	a `User` only meets the other forms while its player is in the server,
	where Person finds the `Player` behind it. the `User` of someone who is
	not in the server keeps a key of its own, since it cannot be turned into a
	`UserId`
	:::
]=]

const Players = game:GetService("Players")

const Future = require(script.Parent.Future)
const Retryer = require(script.Parent.Retryer)

export type Future<T...> = Future.Future<T...>

--[=[
	@within Person
	@type Person Player | User | number

	a player, the `User` of anyone, or a `UserId`. Studio test players have
	negative UserIds, so any whole number but 0 is taken. the `User.Id` of a
	player in the server works as well, the engine takes both
]=]
export type Person = Player | User | number

const ATTEMPTS = 4
const RETRY_BASE = 1.5

const names: { [string]: Future<string> } = {}

const function is_player(value: unknown): boolean
	return typeof(value) == "Instance" and (value :: Instance):IsA("Player")
end

const function is_user_id(value: unknown): boolean
	return type(value) == "number" and value ~= 0 and value % 1 == 0
end

const function describe(value: unknown): string
	if type(value) == "number" then
		return `the number {value}`
	end

	return typeof(value)
end

const function find(player: Person): Player?
	if typeof(player) == "Instance" then
		const found = player :: Player
		return if found.Parent == Players then found else nil
	end

	return Players:GetPlayerByUserId(player :: any)
end

const function find_any(player: Person): Player?
	if typeof(player) == "Instance" then
		return player :: Player
	end

	return find(player)
end

const function key_of(player: Person): string
	const found = find_any(player)
	if found then
		return tostring(found.UserId)
	elseif typeof(player) == "User" then
		return (player :: User):ToString()
	end

	return tostring(player)
end

--[=[
	@within Person
	@function is
	@param value any
	@return boolean

	returns whether `value` is a [Person.Person]: a Player, a User, or a whole
	number other than 0
]=]
const function is(value: unknown): boolean
	return is_player(value) or typeof(value) == "User" or is_user_id(value)
end

--[=[
	@within Person
	@function check
	@param value any
	@param said string? -- the function to name in the error
	@param level number? -- who to blame, counted like `error` from the function that calls `check`. 2 by default: its caller
	@return Person
	@error "needs a Player, a User or a UserId" -- `value` is something else

	returns `value` if it is a [Person.Person], and errors otherwise, naming `said`.
	for libraries that take a player

	```lua
	function Shop.buy(player: Person.Person, item: string)
		Person.check(player, "Shop.buy") -- blames the code that called Shop.buy
		...
	end
	```
]=]
const function check(value: unknown, said: string?, level: number?): Person
	if not is(value) then
		error(`{said or "Person"} needs a Player, a User or a UserId, got {describe(value)}`, (level or 2) + 1)
	end

	return value :: any
end

--[=[
	@within Person
	@function get_key
	@param player Person
	@return string
	@error "Person.get_key needs a Player, a User or a UserId" -- `player` is something else

	returns a string that names `player` in a table: their `UserId` as a
	string. a Player and a UserId always give it, a User gives it while its
	player is in the server. the `User` of someone who is not in the server
	gives the string of the `User`

	the key of a UserId does not change when the player joins or leaves, so it
	can be saved

	```lua
	print(Person.get_key(player) == Person.get_key(player.UserId)) --> true
	```
]=]
const function get_key(player: Person): string
	check(player, "Person.get_key")
	return key_of(player)
end

--[=[
	@within Person
	@function is_same
	@param a Person
	@param b Person
	@return boolean
	@error "Person.is_same needs a Player, a User or a UserId" -- `a` or `b` is something else

	returns whether `a` and `b` are the same person, whatever their form, with
	the same rule as [Person.get_key]

	```lua
	print(Person.is_same(player, player.User)) --> true
	print(Person.is_same(player, other.UserId)) --> false
	```
]=]
const function is_same(a: Person, b: Person): boolean
	check(a, "Person.is_same")
	check(b, "Person.is_same")

	return key_of(a) == key_of(b)
end

--[=[
	@within Person
	@function get_player
	@param player Person
	@return Player?
	@error "Person.get_player needs a Player, a User or a UserId" -- `player` is something else

	returns the Player of `player` while they are in the server, or nil once
	they left or if they never joined

	```lua
	local found = Person.get_player(data.owner)
	if found then
		found:LoadCharacter()
	end
	```
]=]
const function get_player(player: Person): Player?
	check(player, "Person.get_player")
	return find(player)
end

--[=[
	@within Person
	@function get_user
	@param player Person
	@return User?
	@error "Person.get_user needs a Player, a User or a UserId" -- `player` is something else

	returns the `User` of `player`: the User itself, or the `User` of the
	Player. a UserId gives the `User` of a player in the server, and nil for
	anyone else, since a UserId cannot be turned into the `User` of this
	experience
]=]
const function get_user(player: Person): User?
	check(player, "Person.get_user")

	if typeof(player) == "User" then
		return player :: User
	end

	const found = find_any(player)
	return if found then found.User else nil
end

--[=[
	@within Person
	@function get_user_id
	@param player Person
	@return number?
	@error "Person.get_user_id needs a Player, a User or a UserId" -- `player` is something else

	returns the `UserId` of `player`: the UserId of the Player, or the number
	given. a User gives the UserId of a player in the server, and nil for anyone
	else, since a `User` cannot be turned into a UserId
]=]
const function get_user_id(player: Person): number?
	check(player, "Person.get_user_id")

	const found = find_any(player)
	if found then
		return found.UserId
	elseif typeof(player) == "User" then
		return nil
	end

	return player :: number
end

--[=[
	@within Person
	@function for_engine
	@param player Person
	@return User | number
	@error "Person.for_engine needs a Player, a User or a UserId" -- `player` is something else

	returns what to give an engine function that takes a user: the `User` of a
	Player, a User as it is, and a number as it is

	```lua
	BadgeService:UserHasBadgeAsync(Person.for_engine(player), BADGE_ID)
	```
]=]
const function for_engine(player: Person): User | number
	check(player, "Person.for_engine")

	if typeof(player) == "Instance" then
		return (player :: Player).User
	end

	return player :: any
end

--[=[
	@within Person
	@function is_in_server
	@param player Person
	@return boolean
	@error "Person.is_in_server needs a Player, a User or a UserId" -- `player` is something else

	returns whether `player` is a player in this server
]=]
const function is_in_server(player: Person): boolean
	check(player, "Person.is_in_server")
	return find(player) ~= nil
end

--[=[
	@within Person
	@function is_local
	@param player Person
	@return boolean
	@error "Person.is_local needs a Player, a User or a UserId" -- `player` is something else

	returns whether `player` is the player of this client. always false on the
	server, which has no local player

	```lua
	if Person.is_local(data.owner) then
		print("that is me")
	end
	```
]=]
const function is_local(player: Person): boolean
	check(player, "Person.is_local")
	const me = Players.LocalPlayer

	return me ~= nil and key_of(player) == key_of(me)
end

--[=[
	@within Person
	@function get_name
	@param player Person
	@return Future<string>
	@error "Person.get_name needs a Player, a User or a UserId" -- `player` is something else

	returns a `Future` of the username of `player`. a Player gives their
	`Name` right away, anyone else is asked once to Roblox with retries and
	kept for the life of the server

	```lua
	Person.get_name(data.best_player):after(function(name)
		label.Text = `record by {name}`
	end)
	```
]=]
const function get_name(player: Person): Future<string>
	check(player, "Person.get_name")

	const found = find_any(player)
	if found then
		return Future.resolve(found.Name)
	end

	const key = key_of(player)
	const cached = names[key]

	if cached then
		return cached
	end

	const target = player :: User | number

	const future = Future.new(function(pass, fail)
		const ok, result = Retryer.exp(0, RETRY_BASE, ATTEMPTS, Players.GetNameFromUserIdAsync, Players, target)
		if ok then
			pass(result)
		else
			names[key] = nil
			fail(`failed to get the name of user {key}: {result}`)
		end
	end)

	if future:get_status() ~= "rejected" then
		names[key] = future
	end

	return future
end

return table.freeze({
	is = is,
	check = check,
	get_key = get_key,
	is_same = is_same,
	get_player = get_player,
	get_user = get_user,
	get_user_id = get_user_id,
	for_engine = for_engine,
	is_in_server = is_in_server,
	is_local = is_local,
	get_name = get_name,
})

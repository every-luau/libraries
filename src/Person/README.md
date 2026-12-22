# Person

Person takes a player as a Player, a User or a UserId, and tells who it is

Roblox now names users with the `User` datatype (`player.User`), and every engine function that took a UserId also takes a `User`. a `User` holds an id of its own for each experience, which is not the `UserId`, and each read of `player.User` is a new value, so it cannot be a table key. Person lets a library take any of the three, gives one key for all of them, and finds the `Player`, the `User`, the `UserId` and the name behind each

**[Documentation](https://every-luau.github.io/person)**

## Installation

```toml
[dependencies]
Person = { name = "every/person", version = "^0.0.1" }
```

```sh
embr install
```

installs [Future](https://every-luau.github.io/future) and [Retryer](https://every-luau.github.io/retryer) with it

## Usage

```lua
local Person = require(ReplicatedStorage.Packages.Person)

-- take a player in any form
local function give_coins(player: Person.Person, amount: number)
	Person.check(player, "give_coins") -- errors on anything else

	local key = Person.get_key(player) -- the UserId, the same for a Player, its User and its UserId
	coins[key] = (coins[key] or 0) + amount
end

give_coins(player, 10)
give_coins(player.User, 10)
give_coins(player.UserId, 10)

Person.is_same(player, player.User) --> true
Person.get_player(player.UserId) --> the Player, or nil once they left
Person.get_user(player.UserId) --> their User, while they are in the server
Person.get_user_id(player.User) --> their UserId, while they are in the server
Person.is_in_server(player) --> false once they left
Person.is_local(player) --> true on the client of this player

BadgeService:UserHasBadgeAsync(Person.for_engine(player), BADGE_ID) -- player.User

-- the username of anyone, asked once and kept
print(Person.get_name(156):await()) --> builderman
```

the key of a Player or a UserId is the `UserId` as a string, so it does not change when the player joins or leaves and can be saved. a `User` only meets the other forms while its player is in the server: the `User` of someone who is not in the server keeps a key of its own, since it cannot be turned into a `UserId`. Studio test players have negative UserIds, which Person takes

## License

MIT

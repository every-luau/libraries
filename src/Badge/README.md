# Badge

Badge gives badges, checks who owns them and reads their info, with retries and a cache

a badge is made once per id, so every `Badge.new` with the same id shares what it already knows. every call that asks Roblox returns a `Future` and retries a few times before it fails with what Roblox said

**[Documentation](https://every-luau.github.io/badge)**

## Installation

```toml
[dependencies]
Badge = { name = "every/badge", version = "^0.0.1" }
```

```sh
embr install
```

installs [Future](https://every-luau.github.io/future), [Person](https://every-luau.github.io/person) and [Retryer](https://every-luau.github.io/retryer) with it

## Server

only the server gives badges. it reads the info of any badge and what any player owns

```lua
local Badge = require(ReplicatedStorage.Packages.Badge)

local WELCOME = Badge.new(2124567890)

-- true if they got it now, false if they already had it
WELCOME:give(player):after(function(given)
	if given then
		print(`{player.Name} got the welcome badge`)
	end
end):catch(warn)

-- what Roblox says about it
local info = WELCOME:get_info():await()
print(info.name, info.description, info.icon)
print(info.awarded, info.awarded_today, info.rarity, info.difficulty) --> 1500 30 0.35 Moderate

-- who owns it, and since when. a player can be a Player, their User or a UserId
if WELCOME:is_owned(player.User):await() then
	local date = WELCOME:get_award_date(player):await()
	print(date:ToIsoDate())
end

-- a whole list in one request, for a menu
local owned = Badge.get_owned(player, { WELCOME, VETERAN, SECRET }):await()
print(owned[VETERAN]) --> a DateTime, or nil
```

what a player owns is kept while they are in the server and forgotten when they leave, whatever form they were given in

## Client

a client reads the info of any badge, and what its own player owns. it cannot give one, nor ask about another player

```lua
local Badge = require(ReplicatedStorage.Packages.Badge)

local VETERAN = Badge.new(2124567891)

icon.Image = VETERAN:get_info():await().icon
lock.Visible = not VETERAN:is_owned(Players.LocalPlayer):await()
```

## License

MIT

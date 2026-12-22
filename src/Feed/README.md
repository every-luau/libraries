# Feed

Feed tells how much fun each player has and who is about to leave, and ranks modes, maps or quests by what each player enjoys

it has two parts that work alone or together. a meter follows the fun of each player from what happens to them, and learns who is about to leave. a feed makes a list for each player, and learns from what they try. it never looks at what players spend

**[Documentation](https://every-luau.github.io/feed)**

## Installation

```toml
[dependencies]
Feed = { name = "every/feed", version = "^0.0.1" }
```

```sh
embr install
```

installs [Person](https://every-luau.github.io/person), [Retryer](https://every-luau.github.io/retryer) and [Signal](https://every-luau.github.io/signal) with it

it runs on the server

## Fun

```lua
local Feed = require(ReplicatedStorage.Packages.Feed)

-- from -1, very bad, to 1, very good. 0 only shows that they play
local meter = Feed.meter()
	:set_event("kill", 0.4)
	:set_event("death", -0.3)
	:set_event("chest", 0.6)
	:set_event("jump_pad", 0)
	:set_store(DataStoreService:GetDataStore("Feed")) -- servers learn together
	:build()

meter:log(player, "kill")
meter:log_match(player, true) -- won

print(meter:get_fun(player)) --> 0.72
print(meter:get_mood(player)) --> flow

meter.mood_changed:connect(function(player, mood)
	if mood == "frustrated" then
		give_easier_opponents(player)
	elseif mood == "bored" then
		start_surprise_event(player)
	end
end)

-- the chance that they leave in the next 5 minutes
if meter:get_risk(player) > 0.5 then
	offer_quest(player)
end
```

it compares a player to their own pace, so someone calm is not seen as bored. it looks at good and bad events, at how close their win rate is to 60%, and at losses in a row. the chance to leave starts from a guess, then follows who really leaves

call `meter:forget(player)` before you teleport or kick someone: they did not leave because they had enough

## Lists

```lua
local modes = Feed.new("Modes")
	:set_meter(meter) -- without it, it learns from how long they stay
	:set_store(DataStoreService:GetDataStore("Feed"))
	:build()

-- a few tags that several items share
modes:set_item("Duel", { "pvp", "short" })
modes:set_item("Arena", { "pvp", "team" })
modes:set_item("Tower", { "obby", "hard" })
modes:set_item("Tycoon", { "calm", "long" })

local best = modes:rank(player, 3) --> { "Tower", "Duel", "Tycoon" }

modes:start(player, "Tower")
-- later, when they leave the mode
modes:stop(player)

-- or say it yourself, from 0 to 1
modes:log(player, "Tower", 0.9)
-- they saw these and took none
modes:log_shown(player, { "Duel", "Tycoon" })
```

an item goes up when everyone enjoys it, when the player enjoys its tags, and when they enjoy what the same players enjoy. new items get a push, what was just played goes down for a while, and the list avoids three times the same thing. `modes:explain(player, "Duel")` gives each part of the score

save the tastes of a player with their data

```lua
modes:set_profile(player, data.tastes)
data.tastes = modes:get_profile(player) -- also in the minute after they left
```

## License

MIT

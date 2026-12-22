# Leaderboard

Leaderboard ranks players on any value saved in a DataStore, with the order you choose, extra data and countries

a leaderboard is one DataStore key holding its scores, sorted. a value can be a number, ranked high or low first, or anything a DataStore holds, ranked by your own function: a table with a time and a number of deaths, a string. each player has one score, the best they submitted or the latest, with the data you give and their country. submits made close together are written in one request, and each server reads what the others wrote

**[Documentation](https://every-luau.github.io/leaderboard)**

## Installation

```toml
[dependencies]
Leaderboard = { name = "every/leaderboard", version = "^0.0.1" }
```

```sh
embr install
```

installs [Future](https://every-luau.github.io/future), [Person](https://every-luau.github.io/person) and [Signal](https://every-luau.github.io/signal) with it

## Server

a leaderboard is set up once with a builder, then built. everything has a default: the highest value first, the best score of each player, 1000 scores

```lua
local Leaderboard = require(ServerStorage.Packages.Leaderboard)

local Speedrun = Leaderboard.new("Speedrun")
	:set_order("ascending") -- the lowest time first
	:set_min_value(10) -- a run under 10 seconds is not real
	:set_max_scores(500)
	:set_countries(true)
	:build()

-- true once written if it is on the board: a slower run than the one they have gives false
Speedrun:submit(player, 83.4, { map = "IceCave" }):after(function(kept)
	if kept then
		print(`{player.Name} is on the board`)
	end
end)

Speedrun:observe(function(scores)
	for rank, score in scores do
		print(rank, score.user_id, score.value, score.country, score.data and score.data.map)
	end
end)

Speedrun.record:connect(function(score)
	print(`new record by {score.user_id}: {score.value}`)
end)
```

the order can be a function, so a value can be anything a DataStore holds. `set_before_save` sees each score before it is written, to change it or drop it

```lua
local Hardcore = Leaderboard.new("Hardcore")
	:set_order(function(a, b) -- the fewest deaths first, then the fastest
		if a.value.deaths ~= b.value.deaths then
			return a.value.deaths < b.value.deaths
		end
		return a.value.time < b.value.time
	end)
	:set_before_save(function(score)
		return not is_banned(score.user_id) -- false drops it
	end)
	:build()

Hardcore:submit(player, { deaths = 0, time = 312 })
```

`get_top`, `get_score` and `get_rank` return a `Future`, `remove` takes one player off and `clear` wipes the board. a server that shuts down writes what waits

## With Tome

`follow` ranks a value of the [Tome](https://every-luau.github.io/tome) pages of players: it is submitted when a page opens, then after each save that changed it. only saved values reach the board, so a commit undone before the save, like a step of a failed transaction, is never ranked

```lua
local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		best_time = Schema.optional(Schema.number()),
		map = Schema.string():default("IceCave"),
	}))
	:set_players(true)
	:build()

-- coins go down, so the latest one stays. a long save delay groups the submits of a minute in one request
local Richest = Leaderboard.new("Coins"):set_keep("latest"):set_save_delay(60):build()
Richest:follow(PlayerData, "coins")

-- the data of the score comes from the page
local Speedrun = Leaderboard.new("Speedrun"):set_order("ascending"):build()
Speedrun:follow(PlayerData, "best_time", function(page)
	return { map = page:get_value("map") }
end)
```

the page keeps the value of every player and the board the best ones, so a player past the max scores still has their own in their page. a value that cannot get on the board, no better than the one the player has or under the last place of a full board, is not written: players joining far down the board cost no write

## How many scores

1000 by default, and up to 200 000 with `set_max_scores`. the board is one DataStore key of 4 MiB, saved as compact JSON compressed with Zstd: about 20 bytes a score, 25 with a little data like a map and a weapon. a board that would not fit is cut from the bottom. with [Tome](#with-tome), the players cut keep their value in their page

a key also takes 4 MB of writes a minute, from every server together, so a big board writes less often: about 200 000 scores weigh 4 MB, one write a minute. give a big board a `set_save_delay` that keeps every server under it. for the rank of millions of players, use an OrderedDataStore next to it

## Across servers

each server keeps the scores it read, and folds its submits into the key with `UpdateAsync`, so no server writes over another. after a write, it tells the other servers through MessagingService, and they read the key a few seconds later. a lost message only delays it: a board that was read reads its key again every minute (`set_refresh`)

a key saved as a plain JSON buffer of `UserId`, `Value`, `Country` and `Timestamp`, with other fields, is read too: the other fields become the score's `data`, and the next write saves it compressed

in Studio without API access, boards are kept in memory

## License

MIT

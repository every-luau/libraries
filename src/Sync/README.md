# Sync

Sync sends data from the server to clients and keeps it up to date, with keys only some players see

the server builds a sync and changes its data with `set_value` and the other setters. with `replicate_on_change`, each change goes out at the end of the frame; without it, changes wait for `replicate` and go out together, like a commit. a client gets its copy with `Sync.client` and observes it. private keys never leave the server, and shared keys go to the players outside the list. a path is `"stats/coins"` or `{ "stats", "coins" }`, the same thing

**[Documentation](https://every-luau.github.io/sync)**

## Installation

```toml
[dependencies]
Sync = { name = "every/sync", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Lync](https://github.com/Axp3cter/Lync), [Signal](https://every-luau.github.io/signal) and [Thread](https://every-luau.github.io/thread) with it

## Server

the server builds a sync, changes its data and picks who gets it

```lua
local Sync = require(ReplicatedStorage.Packages.Sync)

local stats = Sync.server("Stats")
	:set_data({ coins = 0, level = 1, secret = "abc" })
	:set_tags({ user_id = player.UserId })
	:set_players(player)
	:set_shared_keys({ "level" })
	:set_private_keys({ "secret" })
	:replicate_on_change()
	:build()

stats:increment_value("coins", 10)
stats:fire_client(player, "LevelUp")
```

`player` gets `coins` and `level`, every other player only `level`, and nobody gets `secret`. what changes in a frame goes out once, at the end of the frame, and an event always comes after the changes made before it

```lua
-- by hand: nothing goes out until replicate, and a player that comes gets the data of the last replicate
local page = Sync.server("Page"):set_data(data):set_players(player):build()

page:set_value("coins", 10)
page:table_insert("inventory", "Sword")
page:replicate()
```

## Client

a client finds a sync by its name and tags, and gets a `Future` of its copy. it reads and observes the data, and talks to the server with events, but never changes the data

```lua
local Sync = require(ReplicatedStorage.Packages.Sync)

local stats = Sync.client("Stats", { user_id = Players.LocalPlayer.UserId }):await()

stats:observe_value("coins", function(coins)
	label.Text = `{coins} coins`
end)
stats:observe_server(function(message)
	print(message)
end)
stats:fire_server("Claim")
```

Sync defines a Lync namespace, so require it before `Lync.start` runs, on both sides. a sync built before waits for it

## From Replica

the API is the one of Replica in snake_case: `SetValue` is `set_value`, `ObserveTableInserted` is `observe_table_inserted`, and so on. what changes:

- paths are `"stats/coins"` or `{ "stats", "coins" }`
- setting a table above a private key no longer sends the key, and setting a table above a shared key reaches the players of the shared view
- a client that moves from the shared view to the main one keeps the same copy
- `set_data` replaces the whole data and tells every observer
- `replicate` sends what changed since the last call, and `replicate_on_change` in the builder sends each change on its own. in Replica, `Replicate` starts sending every change
- `extend_to` is left out

## License

MIT

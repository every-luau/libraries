# Network

Network sends events and questions between the server and clients, checked and packed by a Schema

describe every event and query once, with a [Schema](https://every-luau.github.io/schema) and a direction. a value is checked when it is sent and again when it arrives, so a listener never gets one of the wrong shape. [Lync](https://github.com/Axp3cter/Lync) packs what is fired in a frame together

**[Documentation](https://every-luau.github.io/network)**

## Installation

```toml
[dependencies]
Network = { name = "every/network", version = "^0.0.1" }
Schema = { name = "every/schema", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Lync](https://github.com/Axp3cter/Lync), [Person](https://every-luau.github.io/person) and [Signal](https://every-luau.github.io/signal) with it

## Usage

```lua
-- Remotes, required by the server and the clients
local Network = require(ReplicatedStorage.Packages.Network)
local Schema = require(ReplicatedStorage.Packages.Schema)

return Network.define("Game", {
	Settings = {
		SetVolume = Network.reliable(Schema.number(0, 1, 0.01)):client(), -- clients fire it
	},
	Throw = {
		Launched = Network.reliable(Schema.vector3()):server(), -- the server fires it
	},
	Axes = {
		Buy = Network.query(Schema.string(1, 30), Schema.boolean()):client(), -- clients call it
	},
})
```

```lua
-- on the server
Remotes.Settings.SetVolume:connect(function(player, volume)
	print(player, volume)
end)

Remotes.Axes.Buy:on_invoke(function(player, axe)
	return Shop.buy(player, axe)
end)

Network.start()

Remotes.Throw.Launched:fire_clients_except(player, origin)
```

```lua
-- on a client
Network.start()

Remotes.Settings.SetVolume:fire(0.5)

Remotes.Axes.Buy:call("Golden"):and_then(function(bought)
	print(bought)
end):catch(warn)
```

`Network.start` runs once on each side, after everything is defined. it starts Lync for the whole game, so it replaces `Lync.start`, and libraries that use Lync, like Sync and Clock, have to be required before

| | |
| --- | --- |
| `Network.reliable` | always arrives, in order |
| `Network.unreliable` | can get lost, for effects |
| `Network.newest` | only the last value matters, at most so many times a second |
| `Network.query` | a question with an answer, as a Future |

## License

MIT

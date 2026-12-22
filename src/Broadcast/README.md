# Broadcast

Broadcast sends messages between the servers of a game through MessagingService, checked and packed by a Schema

a broadcast is a MessagingService topic with a schema. `publish` checks the message, packs it with the Lync codec of the schema and sends it to every server. `subscribe` gets it back checked again, with the type the schema gives. a message can hold a Vector3, a CFrame or a Color3, which the JSON of MessagingService refuses, and takes fewer bytes than JSON

**[Documentation](https://every-luau.github.io/broadcast)**

## Installation

```toml
[dependencies]
Broadcast = { name = "every/broadcast", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Schema](https://every-luau.github.io/schema), [Table](https://every-luau.github.io/table) and [Thread](https://every-luau.github.io/thread) with it

## Usage

a broadcast takes its schema first, then the settings, then is built once per server. every server builds it with the same name and schema

```lua
local Broadcast = require(ServerStorage.Packages.Broadcast)
local Schema = require(ServerStorage.Packages.Schema)

local Announcements = Broadcast.new("Announcements")
	:set_schema(Schema.struct({
		text = Schema.string(1, 200),
		seconds = Schema.int(0, 3600),
	}))
	:build()

-- message is a { text: string, seconds: number }, checked and frozen
Announcements:subscribe(function(message, info)
	print(message.text, message.seconds, info.sent, info.is_local)
end)

-- true once MessagingService took it, false and the error after 4 attempts
local sent, err = Announcements:publish({ text = "double coins!", seconds = 600 }):await()
```

`set_echo(false)` skips the messages a server publishes itself, for a server that already did what it tells the others. a message that does not fit the schema errors in `publish`, and one that arrives without fitting it, from a server running an older version, is dropped with a warning

```lua
local Kicks = Broadcast.new("Kicks")
	:set_schema(Schema.struct({ user_id = Schema.int(), reason = Schema.string(0, 100) }))
	:set_echo(false)
	:build()

Kicks:subscribe(function(message)
	local player = Players:GetPlayerByUserId(message.user_id)
	if player then
		player:Kick(message.reason)
	end
end)
```

`set_mock(true)` sends the messages in memory, to this server only, for tests and places that are not published

## Limits

MessagingService delivers on a best effort: a message can be late, come after a later one, or be lost. it takes 1 kB a message, which leaves about 700 bytes once packed by Lync, and `publish` errors past it. an instance cannot be sent, since another server cannot see it. a server subscribes to a topic once, however many callbacks it has, and unsubscribes once the last one is disconnected

## License

MIT

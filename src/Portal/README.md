# Portal

Portal sends players between the places and the servers of a game, with retries, checked data, reserved servers and a list of every server

a portal leads to one place. `send` teleports a player or a group there and follows each one: it tries again when Roblox fails, and says who left and why the others did not. `reserve` gives a server only the players you send can join, and `get_servers` lists the servers of the place, with what each one says about itself

**[Documentation](https://every-luau.github.io/portal)**

## Installation

```toml
[dependencies]
Portal = { name = "every/portal", version = "^0.0.1" }
```

```sh
embr install
```

installs [Future](https://every-luau.github.io/future) and [Person](https://every-luau.github.io/person) with it. the data can be checked by a [Schema](https://every-luau.github.io/schema), which you install yourself

## Usage

### Sending players

```lua
local Portal = require(ServerScriptService.Packages.Portal)

local Dungeon = Portal.new(DUNGEON_PLACE)
	:set_schema(Schema.struct({ level = Schema.int(1, 50) }))
	:build()

-- the whole party, in the same server
local result = Dungeon:send(Portal.get_party(player), { level = 3 }):await()
for _, failure in result.failed do
	print(failure.player, failure.reason) -- "full", "refused", "timeout"...
end

-- in the dungeon, built with the same schema
Players.PlayerAdded:Connect(function(player)
	local arrival, why = Dungeon:get_arrival(player)
	if arrival then
		start_level(player, arrival.data.level)
	end
end)
```

the data goes through the client, which can change it: send a level or a mode, and keep coins and items in a DataStore

### Reserved servers

```lua
local match = Arena:reserve()
match:send(red_team)
match:send(blue_team)

-- the id leads to the same server later, from any server
save_match(match:get_id())
Arena:reserve(load_match()):send(player)
```

### Servers

```lua
-- what this server says about itself
Portal.set_info({ mode = "duel", map = "Castle" })
Portal.set_open(false) -- the match started, no more players

-- every server of a place
for _, server in Arena:get_servers():await() do
	print(server.id, server.kind, `{server.players}/{server.max_players}`, server.info)
end

-- the fullest one with room for 2
local server = Arena:find_server(2):await()
if server then
	Arena:send_to(server, { player, friend })
end

-- the server a friend is in, reserved or not
Portal.follow(player, friend_id)
```

a server is in the list from the moment it requires Portal, so require it in every place

## License

MIT

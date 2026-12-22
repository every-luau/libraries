# Global

Global picks one server of the game to lead each role, hands the role over when it closes or crashes, and lists every server

every server builds a role with the same name, and one of them leads it through a lease in MemoryStore: a timer for events every server shows, a shop rotation, a cleanup that must run once. when the leader closes it hands the lease over, and when it crashes the lease runs out, so another server takes over within seconds. `Leader:set_data` keeps what the next leader needs to go on

**[Documentation](https://every-luau.github.io/global)**

## Installation

```toml
[dependencies]
Global = { name = "every/global", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Global = require(ServerScriptService.Packages.Global)

local Events = Global.new("Events"):build()

-- runs on the one server that leads, and is cleaned when it stops leading
Events:lead(function(void, term)
	local saved = Events:get_data():await() or { next = os.time() }

	void:add(Loop(10, function()
		if os.time() >= saved.next then
			saved.next = os.time() + 3600
			Events:set_data(saved)
			start_event_everywhere()
		end
	end))
end)

Events:observe(function(leader, is_local)
	print("events led by", leader, if is_local then "(here)" else "")
end)

-- every server of the game
for _, server in Global.get_servers():await() do
	print(server.id, `{server.players}/{server.max_players}`)
end
```

## Compared to a master server module

- one leader per role, so events and the shop rotation can run on different servers
- MemoryStore is the only judge: the leader renews its lease and the others read it, with no heartbeats through MessagingService that can be lost or come late
- each lease carries a term that counts up. a leader that could not renew in time stops on its own a second before its lease ends, and its writes to the data never pass over a newer leader, so two servers never act as the leader at once
- reads for the followers and writes for the leader only, to stay under the limits of MemoryStore on one key with hundreds of servers
- a leader that closes ends its lease, so the next one takes over at its next read instead of waiting for the lease to run out
- what the leader runs goes in a `Void`, cleaned the moment it stops leading
- every server listed, with its players, its version and whether it is private, not only the first 10
- kept in memory in Studio without MemoryStore access, so it runs without publishing

## License

MIT

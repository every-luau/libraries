# Ghost

Ghost keeps an instance on the server, or sends it to one player only, where their client gets it by name

Roblox sends everything in `workspace` to every client. Ghost hides a hitbox so no exploiter can read it, and gives each player a chest, a quest marker or a door of their own that the others never receive

**[Documentation](https://every-luau.github.io/ghost)**

## Installation

```toml
[dependencies]
Ghost = { name = "every/ghost", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Ghost = require(ReplicatedStorage.Packages.Ghost)

-- server: no client gets it
Ghost.hide(hitbox)

-- server: only this player gets it
local marker = Ghost.give(player, "quest_marker", QuestMarker:Clone())
marker.Color = Color3.new(1, 0, 0) -- their client sees it
marker:Destroy() -- gone for them too

-- server: back where it was, for everyone
Ghost.reveal(hitbox)
Ghost.get(player, "quest_marker") -- what this player was given

-- client: once it is here with all its descendants
Ghost.client("quest_marker"):and_then(function(marker)
	marker.Parent = Ghost.get_folder()
end)

-- client: each time one comes, until it goes
Ghost.observe("quest_marker"):subscribe(function(brio)
	local void, marker = brio:to_void_and_value()
	marker.Parent = Ghost.get_folder()
	void:add(spin(marker))
end)
```

`hide` and `give` return the instance, to use as usual. `reveal` puts it back where it was before Ghost took it

## Good to know

- players walk through what `Ghost.hide` hides, since a client moves its own character and does not know about it: use it for hitboxes and triggers, not for walls
- an instance given to a player is in their `PlayerGui` on the server, so raycasts, physics and `Touched` do not find it there
- with StreamingEnabled, an instance the client puts right in `workspace` is streamed out for good once the player walks away, since the server does not have it there. `Ghost.get_folder()` is a Folder the client makes, which streaming leaves alone, and Ghost warns when it happens
- what a client does to its copy stays on that client
- a name holds one instance per player, and is free again once the instance is destroyed, revealed or moved
- a `Camera` inside an instance, like the one of a `ViewportFrame`, is never sent by Roblox: make it on the client

## License

MIT

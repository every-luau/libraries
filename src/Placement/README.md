# Placement

Placement lets players place objects on a surface with the mouse, touch or a gamepad, on a grid or freely, with a preview on the client and the same check on the server

make the same area on both sides. the client shows a ghost that snaps to the grid and turns red where the object cannot go. the server runs the same check on what the client sends, so nobody builds outside of their plot, inside of another object or in the air

**[Documentation](https://every-luau.github.io/placement)**

## Installation

```toml
[dependencies]
Placement = { name = "every/placement", version = "^0.0.1" }
```

```sh
embr install
```

installs [Input](https://every-luau.github.io/input), [Signal](https://every-luau.github.io/signal) and [Void](https://every-luau.github.io/void) with it

## Usage

```lua
-- shared
local Placement = require(ReplicatedStorage.Packages.Placement)

local area = Placement.new(plot.Floor) -- objects go on the top of this part
	:set_container(plot.Objects) -- what holds them, replicated by Roblox
	:set_grid(4) -- without it, anywhere
	:set_rotation_step(90) -- 0 for any rotation
	:set_stacking(true) -- a lamp on a table
	:set_height(40)
	:build()
```

```lua
-- client
local preview = area:start(items.Chair)
preview.confirmed:connect(function(spot)
	place_remote:FireServer("Chair", spot)
end)
preview.denied:connect(function(reason)
	notify(reason) -- overlap, outside, floating...
end)

-- keeps going after each one, to make a wall
area:start(items.Wall):set_repeat(true)
-- moves an object already placed
area:start(placed_chair)
```

a click places, `R` turns, `X` or the right mouse button cancels. a gamepad uses `A`, `R1` and `B`. on a touch screen a finger moves the ghost, and your buttons call `preview:confirm()`, `preview:rotate()` and `preview:cancel()`. change the keys with `Placement.get_actions()`

```lua
-- server: the spot can be anything, place checks it
place_remote.OnServerEvent:Connect(function(player, name, spot)
	local template = items:FindFirstChild(tostring(name))
	if template and owns(player, name) then
		local model = template:Clone()
		local ok, reason = area:place(model, spot)
		if not ok then
			model:Destroy()
		end
	end
end)
```

`area:move(model, spot)` and `area:remove(model)` work the same way

## Save a base

a spot is a plain table from the center of the surface, so it loads on any plot of the same size

```lua
local saved = {}
for _, model in area:get_items() do
	table.insert(saved, { name = model.Name, spot = area:get_spot(model) })
end

-- the ones at the bottom first
table.sort(saved, function(a, b)
	return a.spot.y < b.spot.y
end)
for _, item in saved do
	area:place(items[item.name]:Clone(), item.spot)
end
```

## License

MIT

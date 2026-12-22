# Slider

Slider turns a frame into a slider players drag, for a volume, a sensitivity or any number

give it the track, the handle and the fill you made in Studio, or nothing at all and it makes plain ones. it works with a mouse, a finger, a gamepad and the arrow keys, in a ScreenGui

**[Documentation](https://every-luau.github.io/slider)**

## Installation

```toml
[dependencies]
Slider = { name = "every/slider", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Signal](https://every-luau.github.io/signal) and [Void](https://every-luau.github.io/void) with it

## Usage

```lua
local Slider = require(ReplicatedStorage.Packages.Slider)

local Music = Slider.new(menu.Music.Track)
	:set_handle(menu.Music.Track.Handle)
	:set_fill(menu.Music.Track.Fill)
	:set_label(menu.Music.Amount, function(value)
		return `{value}%`
	end)
	:set_range(0, 100)
	:set_step(5)
	:set_value(50)
	:build()

-- right away, then each time it changes, many times during a drag
Music:observe(function(value)
	Audio.set_volume("music", value / 100)
end)

-- once, when the player lets go: the moment to save
Music.released:connect(function(value)
	save_remote:FireServer("music", value)
end)
```

```lua
-- a plain one, made for you
local Speed = Slider.new():set_parent(panel):set_range(1, 10):set_step(1):build()

-- a vertical one, with the top as its highest value
local Zoom = Slider.new(track):set_vertical(true):build()

Speed:set_value(3)
Speed.changed:connect(function(value, by_player)
	print(value, by_player) --> 3 false
end)
Speed:set_enabled(false)
```

## License

MIT

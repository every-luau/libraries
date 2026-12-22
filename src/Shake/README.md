# Shake

Shake shakes the camera with smooth noise, from presets or your own settings, and never makes it drift

play a preset, or build a shake and play it as many times as needed. shakes add up, fade on their own, and can come from a place in the world. the camera scripts of Roblox never see the shake, so the view does not turn slowly on its own

**[Documentation](https://every-luau.github.io/shake)**

## Installation

```toml
[dependencies]
Shake = { name = "every/shake", version = "^0.0.1" }
```

```sh
embr install
```

installs [Signal](https://every-luau.github.io/signal) with it

## Usage

it runs on the client

```lua
local Shake = require(ReplicatedStorage.Packages.Shake)

-- bump, hit, recoil, landing, explosion, rumble, earthquake, handheld
Shake.preset("hit"):play()
Shake.preset("hit"):play(0.5) -- half as strong

-- strong up close, nothing far away. it follows a part or a model
Shake.preset("explosion"):play_at(bomb.Position)

-- a preset that goes on until it is stopped
local quake = Shake.preset("earthquake"):play()
task.wait(10)
quake:stop(2) -- fades out in 2 seconds
```

a shake of your own

```lua
local Stomp = Shake.new()
	:set_rotation(2, 1, 3) -- degrees: up and down, left and right, tilt
	:set_position(0.3) -- studs
	:set_kick(Vector3.new(4, 0, 0)) -- a punch in one direction, then back
	:set_frequency(8)
	:set_fade_out(0.6)
	:set_rolloff(10, 80) -- full up to 10 studs, nothing past 80
	:build()

Stomp:play_at(giant.LeftFoot)
```

for the settings of the game

```lua
Shake.set_intensity(0.5) -- every shake, from a slider
Shake.set_reduced_motion(true) -- by default, what the player asked Roblox for
```

## License

MIT

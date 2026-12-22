# Audio

Audio plays sounds in 2D or 3D with the audio objects of Roblox, with volume groups, fades and zones

build a sound once, then play it as many times as needed, in 2D or from a part. each sound is in a group, like `"music"` or `"sfx"`, with its own volume for the settings of a game. a zone plays a sound while the local player is in a place, and fades from one place to the next

**[Documentation](https://every-luau.github.io/audio)**

## Installation

```toml
[dependencies]
Audio = { name = "every/audio", version = "^0.0.1" }
```

```sh
embr install
```

installs [Signal](https://every-luau.github.io/signal) with it

## Sounds

a sound is set up with a builder. it plays on the client

a sound played in one place plays straight from the builder, once

```lua
local Audio = require(ReplicatedStorage.Packages.Audio)

Audio.new(123):play()
Audio.new(123):set_pitch(1.5):set_volume(0.5):play() -- higher, at half volume
Audio.new(456):set_pitch(0.8, 1.2):play_at(workspace.Door) -- a pitch at random, in 3D from a part
Audio.new(789):set_reverb(3):play_at(Vector3.new(0, 10, 0)) -- in 3D from a point in the world
```

every setter is optional

| setter | what it does |
| --- | --- |
| `set_volume(min, max?)` | the volume, 0 to 10, at random in the range when given a max |
| `set_pitch(min, max?)` | the pitch alone, 0.5 to 2: 2 is an octave up. at random in the range when given a max |
| `set_speed(min, max?)` | faster or slower, which moves the pitch with it |
| `set_loop(true)` | plays until stopped. a list of assets plays like a playlist |
| `set_region(start, finish?)` | plays only that part of the asset, in seconds |
| `set_loop_region(start, finish)` | loops that part, so an intro plays once and the chorus loops |
| `set_delay(seconds)` | waits before playing |
| `set_fade_in(seconds)` / `set_fade_out(seconds)` | fades when `play` and `stop` are not given one |
| `set_max_playing(count)` | the most plays of a built sound at once, the oldest stops |
| `set_group(name)` | the volume group, `"sfx"` by default |
| `set_rolloff(min, max)` | in 3D, full volume up to `min` studs, silent at `max` |
| `set_echo(delay, feedback)` | repeats the sound |
| `set_reverb(decay)` | rings like a room or a cave |
| `set_distortion(level)` | a radio or a broken speaker |
| `set_equalizer(low, mid, high)` | raises or lowers the low, mid and high frequencies, in decibels |
| `set_tremolo(frequency, depth?)` | the volume rises and falls |
| `set_chorus(depth, rate)` / `set_flanger(depth, rate)` | doubled voices, a jet sweep |

a sound played again and again is built once

```lua
local Click = Audio.new("rbxassetid://123"):set_group("ui"):build()

-- a list of assets: each play takes one at random, at a pitch from 0.9 to 1.1
local Step = Audio.new({ 456, 457, 458 })
	:set_pitch(0.9, 1.1)
	:set_rolloff(5, 60) -- full volume up to 5 studs, silent at 60
	:build()

Click:play() -- 2D
Step:play_at(character.LeftFoot) -- 3D, follows the foot
Step:play_at(Vector3.new(0, 10, 0))

local Theme = Audio.new(789):set_group("music"):set_loop(true):build()
local theme = Theme:play(2) -- fades in over 2 seconds
theme.ended:connect(function()
	print("the theme stopped")
end)
theme:stop(2) -- fades out over 2 seconds
```

## Volume

`set_volume` sets the volume of a group, playing or not. `"master"` multiplies every group

```lua
Audio.set_volume("music", 0.5)
Audio.set_volume("master", 0) -- mutes everything
```

## Zones

a zone plays its sound while the local player is in its area: a part, with its shape, the parts of a model or a folder, or anything with a `contains_point` method, like a `Region`. in each group, the zone with the highest priority plays, and changing zones fades from one sound to the other. zones of different groups play together, like music and wind

```lua
local TownMusic = Audio.new(1001):set_group("music"):set_loop(true):build()
local TavernMusic = Audio.new(1002):set_group("music"):set_loop(true):build()
local Wind = Audio.new({ 2001, 2002 }):set_group("ambience"):set_loop(true):build()

Audio.zone(workspace.Zones.Town):set_sound(TownMusic):set_fade(2):build()

-- inside the town, the tavern plays over it
local tavern = Audio.zone(workspace.Zones.Tavern)
	:set_sound(TavernMusic)
	:set_priority(1)
	:build()

-- a zone with no area is everywhere
Audio.zone():set_sound(Wind):build()

tavern.entered:connect(function()
	print("welcome to the tavern")
end)
```

## How it plays

Audio plays through `AudioPlayer`, `AudioEmitter`, `AudioListener` and `AudioDeviceOutput`, which Roblox recommends over `Sound` and `SoundGroup`. it makes one output and one listener on the camera, in an `AudioInteractionGroup` of its own, so 3D sounds play whatever `SoundService.DefaultListenerLocation` is, and no other listener hears them twice. a zone is checked against the character of the local player, or the camera without one

## License

MIT

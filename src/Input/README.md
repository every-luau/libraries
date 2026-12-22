# Input

Input turns keys, mouse buttons and gamepad buttons into actions, with chords like Ctrl+C, keys pressed together, sequences, double taps, holds and taps

make an action for what the player does, give it bindings, and listen to it when it goes down, every frame while it stays down, and when it goes up. a key can be bound to several actions and an action to several keys, and when two bindings want the same key press, the one that needed more keys wins: Ctrl+C copies, C alone crouches. contexts turn groups of actions on and off and let a menu take Escape from the game

**[Documentation](https://every-luau.github.io/input)**

## Installation

```toml
[dependencies]
Input = { name = "every/input", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Input = require(ReplicatedStorage.Packages.Input)

local jump = Input.new("Space", Enum.KeyCode.ButtonA)
jump.pressed:connect(function()
	humanoid.Jump = true
end)

-- every frame while it stays down
local sprint = Input.new():add_binding("LeftShift"):add_binding(Enum.KeyCode.ButtonL3)
sprint.holding:connect(function(dt, held)
	stamina -= dt * 10
end)
sprint.released:connect(function()
	print("ran for", sprint:get_hold_time())
end)

local crouch = Input.new("C")
local copy = Input.new("Ctrl+C", "Cmd+C")

-- 2 keys at once, in any order
local super = Input.new(Input.together({ "J", "K" }))
-- one after the other
local hadoken = Input.new(Input.sequence({ "S", "D", "J" }))
local dash = Input.new(Input.double_tap("W"))
-- a quick press and a long press of the same key
local interact = Input.new(Input.tap("E"))
local revive = Input.new(Input.hold("E", 1.5))

-- a menu that takes Escape from the game while it is open
local menu = Input.context("Menu"):set_priority(10):set_sink(true):set_enabled(false)
local close = Input.new("Escape"):set_context(menu)

-- the player picks a key in the settings
local chosen = Input.capture():await()
jump:set_bindings({ chosen })
print(chosen:describe()) --> Ctrl+K
```

## How two bindings share a key

- a chord fires when its last key goes down while the others are held: Ctrl then C is Ctrl+C, C then Ctrl is not
- every action a key press completes goes down, except the bindings that needed fewer of the same keys: Ctrl+C beats C, J & K beats K, and C still fires while Shift is held if nothing wants Shift+C
- a double tap lets its first tap through, so W walks and W W dashes
- a sequence starts again on a wrong key, but not on Ctrl, Shift, Alt or Cmd
- contexts with a higher priority look at a key first, and one that sinks keeps the keys it uses from the contexts below

## Compared to the Input Action System of Roblox

- sequences, double taps, keys pressed together, holds with their progress, and taps, where Roblox has a key with up to 2 modifiers
- a written rule for which binding wins a key, the one that needed more keys
- `Input.capture` to let players choose their keys, `describe` to show them and `Input.parse` to load them back
- `holding` every frame while an action is down, with the time it has been down
- set up in code, without instances in the game
- touch buttons press the same actions with `press` and `release`
- `set_processed` chooses per action whether keys the game already used count: never, only them, or always

## License

MIT

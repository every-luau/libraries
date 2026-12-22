# Design

Design builds reactive UI out of props, with streams, atoms, special keys, actions, control flow, keyed lists, springs and tweens

a property given an atom, a [Stream](https://every-luau.github.io/stream), a Future or a ValueBase follows it, and only that property is written when it changes. special keys connect events, read properties back, set attributes and tags, and hand out the instance. children can be instances, streams, lists, futures and actions, shown on a condition, picked by a value or made one per key of a list. springs and tweens move any value toward a goal. everything goes away with the instance

**[Documentation](https://every-luau.github.io/design)**

## Installation

```toml
[dependencies]
Design = { name = "every/design", version = "^0.0.1" }
```

```sh
embr install
```

installs [Atom](https://every-luau.github.io/atom), [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Stream](https://every-luau.github.io/stream) and [Void](https://every-luau.github.io/void) with it

## Usage

```lua
local Design = require(ReplicatedStorage.Packages.Design)

local count = Design.atom(0)
local hovered = Design.atom(false)
local open = Design.atom(true)

local window = Design.create "ScreenGui" {
	Parent = player_gui,
	[Design.children] = Design.create "TextButton" {
		-- springs toward the size of the moment, and keeps its speed if it changes mid way
		Size = Design.spring(Design.computed(hovered, function(is_hovered)
			return if is_hovered then UDim2.fromOffset(220, 55) else UDim2.fromOffset(200, 50)
		end), 25, 0.8),
		Text = Design.computed(count, function(clicks)
			return `clicked {clicks} times`
		end),

		[Design.event "MouseEnter"] = function()
			hovered:set(true)
		end,
		[Design.event "MouseLeave"] = function()
			hovered:set(false)
		end,
		Activated = function()
			count:increment(1)
		end,
		[Design.change "AbsoluteSize"] = function(size)
			print(size)
		end,
		[Design.attribute "Clicks"] = count,
		[Design.tags] = { "Button" },

		[Design.children] = {
			Design.create "UICorner" { CornerRadius = UDim.new(0, 8) },
			Design.show(open, function()
				return Design.make("TextLabel", { Text = "open" })
			end),
			Design.action(function(button)
				print("built", button)
			end),
		},
	},
}

-- nothing is made until something listens, and it all goes once it stops
local connection = window:listen(function() end)
connection:disconnect()
```

## Everything in it

| | |
| --- | --- |
| instances | `Design.create "Class" { props }`, `Design(instance, props)` for one you already have, `Design.make(class, props, void)` right away, `Design.find "Name" { props }` for a child made in Studio, `Design.root(fn)` |
| keys | `Design.event`, `Design.change`, `Design.attribute`, `Design.tags`, `Design.children`, `Design.ref`, `Design.cleanup`, and plain property and event names |
| actions | `Design.action(fn, priority)` or a plain function as a child, run once the instance is built, before its Parent |
| control flow | `Design.show(condition, render, fallback)`, `Design.switch(value, cases, fallback)`, `Design.single(stream)` |
| lists | `Design.keyed(items, key_of, render)` keeps a row per key and the order of the list, `Design.each(items, render)` keeps a row per place |
| state | `Design.atom(value)`, `Design.computed(..., fn)`, `Design.dynamic(..., fn)` for results that are streams or futures, `Design.effect(..., fn)`, `Design.context(default)` |
| animation | `Design.spring(goal, speed, damping, clock)`, `Design.tween(goal, info, clock)`, for numbers, Vector2, Vector3, UDim, UDim2, Color3 through Oklab, CFrame, Rect and NumberRange |
| defaults | `Design.set_defaults(class, props)`: no borders, ScreenGuis that do not reset on spawn, buttons that do not darken on their own |

### Lists

```lua
local players = Design.atom({})

Design(list_frame, {
	[Design.children] = {
		Design.create "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },

		-- a row per key: made when the key shows up, destroyed when it leaves, and
		-- kept as is when the list is sorted again
		Design.keyed(players, function(player)
			return player.UserId
		end, function(player, index, void)
			return Design.make("TextLabel", {
				Text = Design.computed(player, index, function(value, place)
					return `{place}. {value.DisplayName}`
				end),
			}, void)
		end),
	},
})
```

## Where the ideas come from

the API was built after going through [Blend](https://github.com/Quenty/NevermoreEngine/tree/main/src/blend), [Fusion](https://elttob.uk/Fusion/0.3/), [Vide](https://github.com/centau/vide), [Fluid](https://github.com/ffrostfall/fluid), [ink](https://github.com/teamfireworks/ink) and [React-Luau](https://github.com/Roblox/react-luau)

- streams and atoms as props, `Design.find`, `Design.single`, `Design.dynamic` and default properties come from Blend, which is built on observables like Design
- the special keys come from Fusion and Blend, actions with a priority from Vide and Fluid
- `Design.show` and `Design.switch` come from Vide and Fluid, keyed lists from Fusion's `ForPairs`, Vide's `values` and ink's keys. unlike Vide and Fluid, the rows keep the order of the list
- springs that keep their speed when the goal moves come from ink, Vide and Fusion, colors through Oklab from ink and Fluid. the clock is a stream given to each animation, so tests move time by hand
- a property is written only when its value changes, like ink
- atom writes stay right away, with no frame queue, so reading an atom after setting it is never stale

## License

MIT

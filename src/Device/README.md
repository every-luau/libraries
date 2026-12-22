# Device

Device tells what each player plays on and with, live on the client and on the server

on a client, Device reads the platform (computer, phone, tablet, console or VR), the input in use (keyboard, gamepad or touch), the buttons of the gamepad, the orientation and the size of the screen, and follows every change. each client sends what it reads to the server, which checks it, so the server knows each player too

**[Documentation](https://every-luau.github.io/device)**

## Installation

```toml
[dependencies]
Device = { name = "every/device", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Device = require(ReplicatedStorage.Packages.Device)

-- client
print(Device.get_platform()) --> phone
print(Device.get_input()) --> touch

Device.observe(function(info, old)
	-- a player who picks up a gamepad, turns a tablet or resizes the window
	prompt.Image = if info.gamepad == "playstation" then CROSS else BUTTON_A
	hints.Visible = info.input ~= "touch"
end)

-- server
local info = Device.client(player):timeout(30):await()
if info.input == "gamepad" then
	give_aim_assist(player)
end

Device.observe_player(player, function(info)
	player:SetAttribute("Platform", info.platform)
end)
```

require Device early on every client: a client sends its device once it requires it

what a client sends cannot be trusted, an exploiter can say they play on a phone. the server drops anything that is not a valid info, but use it for comfort, like aim assist, layouts or analytics, never for something worth cheating for

## Compared to the usual device modules

- live: every change is followed, where most modules read the screen once when they load
- the input apart from the platform, so a computer player with a gamepad is on a computer using a gamepad
- the APIs Roblox made for it: `UserInputService.PreferredInput` for the input and `GuiService.ViewportDisplaySize` for phones and tablets, instead of guessing from pixels
- a phone with a keyboard stays a phone, and a touch laptop with a mouse stays a computer
- the buttons of the gamepad (`xbox`, `playstation` or `generic`) on every platform, to show the right prompts
- the server knows each player, with a `Future` to wait for them

## License

MIT

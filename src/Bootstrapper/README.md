# Bootstrapper

Bootstrapper requires the modules of a game, inits them in order, then starts them all

every ModuleScript of a folder is required, the `init` of each runs one at a time, then every `start` runs at once. a module can say which ones it needs first. one that fails is warned with its trace and does not stop the others

**[Documentation](https://every-luau.github.io/bootstrapper)**

## Installation

```toml
[dependencies]
Bootstrapper = { name = "every/bootstrapper", version = "^0.0.1" }
```

```sh
embr install
```

installs [Future](https://every-luau.github.io/future) with it

## Usage

```lua
-- a Script in ServerScriptService
local Bootstrapper = require(ReplicatedStorage.Packages.Bootstrapper)

local game_modules = Bootstrapper.new():add(ServerScriptService.Services)

-- fails with the list of what went wrong
game_modules:start():catch(warn):await()
```

a module returns a table. every field is optional

```lua
-- ServerScriptService.Services.Shop
local Data = require(script.Parent.Data)

local Shop = {
	dependencies = { Data }, -- their table or their name, they init before
	priority = 5, -- then the highest goes first, 0 by default
}

function Shop:init()
	self.prices = Data:load_prices() -- it can yield
end

function Shop:start()
	open_remote.OnServerEvent:Connect(open)
end

return Shop
```

`init` is where a module prepares itself, and `start` is where it can use the others. a [Lifecycle](https://every-luau.github.io/lifecycle) works as it is

```lua
Bootstrapper.new()
	:add(ServerScriptService.Services)
	:set_filter(function(module)
		return not string.find(module.Name, "Test")
	end)
	:set_slow(5) -- warns about an init that takes longer, 10 seconds by default
	:start()
```

## License

MIT

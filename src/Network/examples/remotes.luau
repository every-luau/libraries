--!strict
-- The events and queries of a game in one module, then each side using them.

local Network = require("../src")
local Schema = require("../../Schema/src")

local BuyResult = Schema.struct({
	success = Schema.boolean(),
	reason = Schema.optional(Schema.string(1, 50)),
})

local Remotes = Network.define("Game", {
	Settings = {
		SetVolume = Network.reliable(Schema.number(0, 1, 0.01)):client(),
	},
	Throw = {
		-- only where the player aims now matters, 20 times a second at most
		Aim = Network.newest(Schema.vector3(), 20):client(),
		Launched = Network.reliable(Schema.struct({
			player = Schema.player(),
			origin = Schema.vector3(),
			material = Schema.enum_item(Enum.Material),
		})):server(),
	},
	Axes = {
		Buy = Network.query(Schema.string(1, 30), BuyResult):client(),
	},
	Rewards = {
		-- a request with no value
		Claim = Network.query(Schema.empty(), Schema.boolean()):client(),
	},
	Camera = {
		GetViewport = Network.query(Schema.empty(), Schema.vector2()):server(),
	},
})

local function start_server()
	Remotes.Axes.Buy:set_predicate(function(player, axe)
		return player.Character ~= nil and axe ~= "Admin"
	end)
	Remotes.Axes.Buy:on_invoke(function(_player, axe)
		if axe == "Golden" then
			return { success = true }
		end
		return { success = false, reason = "NotForSale" }
	end)

	Remotes.Throw.Aim:connect(function(player, target)
		print(player.Name, "aims at", target)
	end)

	Network.start()
end

local function launch(player: Player, origin: Vector3)
	local value = { player = player, origin = origin, material = Enum.Material.Neon }
	Remotes.Throw.Launched:fire_clients_except(player, value)
end

local function start_client()
	Remotes.Throw.Launched:connect(function(value)
		print(value.player.Name, value.material)
	end)
	Remotes.Camera.GetViewport:on_invoke(function()
		return (workspace.CurrentCamera :: Camera).ViewportSize
	end)

	Network.start()

	Remotes.Settings.SetVolume:fire(0.5)
	Remotes.Axes.Buy
		:call("Golden")
		:after(function(result)
			print(result.success, result.reason)
		end)
		:catch(warn)
end

return { start_server = start_server, start_client = start_client, launch = launch }

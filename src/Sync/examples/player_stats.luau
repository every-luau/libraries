--!strict
-- The stats of each player: the player sees all of them but the secret, the others only the level.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Sync = require("../src")

-- what each side defines, returned so nothing is unused
local exports: { [string]: any } = {}

type Stats = {
	coins: number,
	level: number,
	inventory: { string },
	secret: string,
}

if RunService:IsServer() then
	local syncs: { [Player]: Sync.Server<Stats> } = {}

	Players.PlayerAdded:Connect(function(player)
		local data: Stats = { coins = 0, level = 1, inventory = {}, secret = "only the server" }
		syncs[player] = Sync.server("Stats")
			:set_data(data)
			:set_tags({ user_id = player.UserId })
			:set_players(player)
			:set_shared_keys({ "level" })
			:set_private_keys({ "secret" })
			:replicate_on_change()
			:build()
	end)

	Players.PlayerRemoving:Connect(function(player)
		local stats = syncs[player]
		if stats then
			stats:destroy()
			syncs[player] = nil
		end
	end)

	-- A coin pickup: the player sees the new total at the end of the frame.
	local function pick_up(player: Player, amount: number)
		local stats = syncs[player]
		stats:increment_value("coins", amount)
		if stats:get_value("coins") >= 100 then
			stats:decrement_value("coins", 100)
			stats:increment_value("level", 1)
			stats:fire_client(player, "LevelUp")
		end
	end

	local function give(player: Player, item: string)
		syncs[player]:table_insert("inventory", item)
	end

	-- Whoever asks for their inventory to be sorted gets it sorted.
	local function listen(stats: Sync.Server<Stats>)
		stats:observe_client(function(player, request)
			if request == "SortInventory" and stats:is_player_replicated(player) then
				stats:update_value("inventory", function(inventory: { string })
					table.sort(inventory)
					return inventory
				end)
			end
		end)
	end

	exports = { pick_up = pick_up, give = give, listen = listen }
else
	local player = Players.LocalPlayer
	local mine = Sync.client("Stats", { user_id = player.UserId }):await()

	mine:observe_value("coins", function(coins)
		print(`{coins} coins`)
	end)

	mine:observe_table_inserted("inventory", function(index, item)
		print(`got {item} in slot {index}`)
	end)

	mine:observe_server(function(message)
		if message == "LevelUp" then
			print(`level {mine:get_value("level")}`)
		end
	end)

	mine:fire_server("SortInventory")

	-- Another player: only the shared key arrives.
	local function watch(other: Player)
		Sync.client("Stats", { user_id = other.UserId }):after(function(stats)
			stats:observe_value("level", function(level)
				print(`{other.Name} is level {level}`)
			end)
		end)
	end

	exports = { watch = watch }
end

return exports

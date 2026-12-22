--!strict
-- On the client: the page of the local player, read and followed, never written, and the level of the others.

local Players = game:GetService("Players")

local Tome = require("../src")

local data = Tome.client("PlayerData"):await()

print(data:get_value("coins"), data:get_data().level)

-- Called right away, then once per commit on the server.
data:observe("coins", function(coins, old)
	print(`coins {old} -> {coins}`)
end)

-- An inventory UI: one slot added or taken away, not the whole list redrawn.
data:observe_inserted("inventory", function(item, index)
	print("new slot", index, item)
end)
data:observe_removed("inventory", function(item, index)
	print("slot gone", index, item)
end)

-- An Atom to bind the UI to, read only.
local music = data:atom("settings/music")
print(music:get())

-- Another player: only the shared keys, here the level shown above their head.
Players.PlayerAdded:Connect(function(player)
	Tome.client("PlayerData", player):after(function(other)
		other:observe("level", function(level)
			print(player.Name, "level", level)
		end)
	end)
end)

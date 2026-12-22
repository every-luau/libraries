--!strict
-- A menu of modes in the order each player would pick, better with each mode they play.

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Feed = require("../src")

local menu_remote = ReplicatedStorage:WaitForChild("ModeMenu") :: RemoteEvent
local pick_remote = ReplicatedStorage:WaitForChild("PickMode") :: RemoteEvent

local modes = Feed.new("Modes"):set_store(DataStoreService:GetDataStore("Feed")):build()
modes:set_item("Duel", { "pvp", "short" })
modes:set_item("Arena", { "pvp", "team" })
modes:set_item("Tower", { "obby", "hard" })
modes:set_item("Tycoon", { "calm", "long" })

local KNOWN = { Duel = true, Arena = true, Tower = true, Tycoon = true }

local shown: { [Player]: { string } } = {}

menu_remote.OnServerEvent:Connect(function(player: Player)
	modes:stop(player) -- they are back in the menu
	local list = modes:rank(player, 3)
	shown[player] = list
	menu_remote:FireClient(player, list)
end)

pick_remote.OnServerEvent:Connect(function(player: Player, picked: any)
	if type(picked) ~= "string" or not KNOWN[picked] then
		return
	end
	-- What they left aside goes down for a while.
	local others = {}
	for _, id in shown[player] or {} do
		if id ~= picked then
			table.insert(others, id)
		end
	end
	shown[player] = nil
	modes:log_shown(player, others)
	modes:start(player, picked)
end)

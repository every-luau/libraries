--!strict
-- A page per player: leaderstats follow the coins, the client gets the data but the private keys, and a reward is one commit.

local Players = game:GetService("Players")

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerSchema = Schema.struct({
	coins = Schema.int(0):default(0),
	level = Schema.int(1, 100):default(1),
	inventory = Schema.array(Schema.string(), 0, 50),
	settings = Schema.struct({ music = Schema.boolean():default(true) }),
	banned_until = Schema.int():default(0),
})

-- A scope keeps the data of the test place apart from the real one.
local scope = if game.PlaceId == 1234567 then "test" else nil

local PlayerData = Tome.new("PlayerData", scope)
	:set_schema(PlayerSchema)
	:set_players(true) -- opened when they join, closed and saved when they leave, sent to them without the private keys
	:set_version(2)
	:add_migration(2, function(data) -- version 1 called the coins gold
		data.coins = data.gold
		data.gold = nil
	end)
	:set_private_keys({ "banned_until" }) -- never sent to a client
	:set_shared_keys({ "level" }) -- every player sees it, to show it above the head
	:build() -- checks it all: a missing schema, a gap in the migrations, a private key not in the schema

-- Every failure, for the logs.
PlayerData.failed:connect(function(key, reason, message)
	warn(`PlayerData {key}: {reason}, {message}`)
end)

-- Called for each page when it opens, the players already there included.
-- What it returns is cleaned when the page closes.
PlayerData:observe(function(page)
	local player = page:get_player() :: Player

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = leaderstats
	leaderstats.Parent = player

	return {
		leaderstats,
		page:observe("coins", function(value)
			coins.Value = value
		end),
	}
end)

-- Changes, then one commit: the leaderstats and the client update once, and the autosave writes it.
-- At level 100 the schema refuses the commit, and nothing changes.
local function level_up(player: Player)
	PlayerData:open(player):after(function(page)
		local ok, reason = page:increment("level", 1):increment("coins", 250):commit("level up")
		print(ok ~= nil, reason)
	end)
end

-- The page of one player only, followed from the moment they join.
Players.PlayerAdded:Connect(function(player)
	PlayerData:observe(player, function(page)
		return page:observe("settings/music", function(music)
			print(player.Name, "music", music)
		end)
	end)

	level_up(player)
end)

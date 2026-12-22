--!strict
-- Clans in their own tome, by key: a player pays into the clan bank in one transaction across both tomes.

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		clan = Schema.optional(Schema.string()),
	}))
	:set_players(true)
	:build()

-- No players: a page is opened by hand, by key, and closed when done.
local Clans = Tome.new("Clans")
	:set_schema(Schema.struct({
		name = Schema.string(3, 20):default("New clan"),
		bank = Schema.int(0):default(0),
		members = Schema.array(Schema.int(), 0, 20), -- a full clan refuses the commit
	}))
	:build()

local function donate(player: Player, amount: number): (boolean, string?)
	local page = PlayerData:open(player):await()
	local clan_id = page:get_value("clan")
	if not clan_id then
		return false, "not in a clan"
	end
	local clan = Clans:open(clan_id):await()

	local ok, reason = Tome.transaction({ page, clan }, function()
		page:decrement("coins", amount)
		clan:increment("bank", amount)
		return true
	end):await()

	clan:close()
	return ok, reason
end

local function join(player: Player, clan_id: string): (boolean, string?)
	local page = PlayerData:open(player):await()
	local clan = Clans:open(clan_id):await()

	-- No check for a full clan here: past 20 members, the schema refuses the commit and the transaction undoes both pages.
	local ok, reason = Tome.transaction({ page, clan }, function()
		clan:insert("members", player.UserId)
		page:set("clan", clan_id)
		return true
	end):await()

	clan:close()
	return ok, reason
end

return { donate = donate, join = join }

--!strict
-- A gift to any player, online on another server or offline, without writing over the server that holds the page.

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		gifts = Schema.array(Schema.string(), 0, 100), -- who sent them, 100 at most
	}))
	:set_players(true)
	:build()

local function gift(from: Player, to_id: number, amount: number)
	-- The id makes it safe to send again: the gift is applied once.
	local id = `gift {from.UserId} {to_id} {os.time()}`

	-- Where the page is held, the commit waits in its mail until that server saves.
	-- Where no server holds it, edit opens it, commits, saves and closes.
	local ok, reason = PlayerData:edit(to_id, function(page)
		page:increment("coins", amount):insert("gifts", from.Name)
	end, id):await()

	print(ok, reason)
end

-- A look at the data of someone, without holding their page.
local function inspect(user_id: number)
	local data = PlayerData:view(user_id):await()
	if data then
		print(data.coins, #data.gifts)
	end
end

return { gift = gift, inspect = inspect }

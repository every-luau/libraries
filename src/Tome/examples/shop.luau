--!strict
-- A shop: the schema refuses a purchase the player can not pay or carry, and an undo takes back one that fails after.

local ServerStorage = game:GetService("ServerStorage")
local Tools = ServerStorage:WaitForChild("Tools")

local Schema = require("../../Schema/src")
local Tome = require("../src")

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0), -- never under 0
		inventory = Schema.array(Schema.string(), 0, 20), -- 20 items at most
	}))
	:set_players(true)
	:build()

local PRICES = { sword = 100, shield = 150, bow = 200 }

local function buy(player: Player, item: string): (boolean, string?)
	local page = PlayerData:open(player):await()

	-- Not enough coins or a full inventory: the commit is refused, nothing changes, and it says why.
	local bought, reason = page:decrement("coins", PRICES[item]):insert("inventory", item):commit(`buy {item}`)
	if not bought then
		return false, reason
	end

	-- The tool is given after the commit. If that fails, the purchase is undone: nothing was saved yet.
	local tool = Tools:FindFirstChild(item)
	if not tool then
		bought:undo()
		return false, "this item is not in the game anymore"
	end
	tool:Clone().Parent = player:FindFirstChild("Backpack")

	return true, nil
end

-- What is not saved yet, oldest first.
local function pending(player: Player)
	PlayerData:open(player):after(function(page)
		for _, commit in page:commits() do
			print(commit:get_name(), commit:get_state(), #commit:get_changes())
		end
	end)
end

return { buy = buy, pending = pending }

--!strict
-- A shop that changes its items every hour, the same on every server: the
-- leader picks the next items and saves them, and every server reads them.

local Global = require("../src")

local ITEMS = { "Sword", "Shield", "Bow", "Staff", "Axe", "Spear" }
local HOUR = 3600

type Rotation = { items: { string }, ends: number }

local Rotation = Global.new("ShopRotation"):build()

local function pick(): { string }
	local shuffled = table.clone(ITEMS)
	for index = #shuffled, 2, -1 do
		local other = math.random(index)
		shuffled[index], shuffled[other] = shuffled[other], shuffled[index]
	end
	return { shuffled[1], shuffled[2], shuffled[3] }
end

-- the leader starts a new rotation once the saved one ends
Rotation:lead(function(void)
	local running = true
	void:add(function()
		running = false
	end)

	while running do
		local saved: Rotation? = Rotation:get_data():await()
		-- the lead can end while waiting for the store
		if Rotation:is_leader() and (saved == nil or os.time() >= saved.ends) then
			local now = os.time()
			Rotation:set_data({ items = pick(), ends = now - now % HOUR + HOUR })
		end
		task.wait(10)
	end
end)

-- every server reads the items, the leader included
task.spawn(function()
	while true do
		local saved: Rotation? = Rotation:get_data():await()
		if saved then
			workspace:SetAttribute("ShopItems", table.concat(saved.items, ","))
			workspace:SetAttribute("ShopEnds", saved.ends)
		end
		task.wait(15)
	end
end)

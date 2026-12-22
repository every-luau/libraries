--!strict
-- The first session of a player as an onboarding funnel, the shop as a funnel that repeats,
-- how far players scroll the shop, and kills counted on the server and sent in batches.

local Players = game:GetService("Players")

local Analystic = require("../src")

local Onboarding = Analystic.onboarding({ "Joined", "Took a quest", "Finished it", "Bought something" })
local Shop = Analystic.funnel("Shop", { "Opened", "Viewed item", "Bought" }):set_fields({ "Shop" })
local Kills = Analystic.event("Kills"):set_fields({ "Weapon" })
-- Required on both sides: the client reports how far it scrolled, the server logs it.
local ShopScroll = Analystic.progress("ShopScroll")

Players.PlayerAdded:Connect(function(player)
	Onboarding:step(player, "Joined")
end)

local function on_quest_taken(player: Player)
	Onboarding:step(player, "Took a quest")
end

local function on_quest_finished(player: Player)
	-- Sent once per player, even if they finish many quests.
	Onboarding:step(player, "Finished it")
end

-- One run each time the shop opens, kept until it closes.
local runs: { [Player]: Analystic.FunnelRun } = {}

local function on_shop_opened(player: Player, shop: string)
	runs[player] = Shop:start(player, nil, { Shop = shop })
end

local function on_item_viewed(player: Player)
	local run = runs[player]
	if run then
		run:step("Viewed item")
	end
end

local function on_bought(player: Player)
	local run = runs[player]
	if run then
		run:step("Bought")
	end
	Onboarding:step(player, "Bought something")
end

local function on_shop_closed(player: Player)
	runs[player] = nil
end

Players.PlayerRemoving:Connect(on_shop_closed)

-- On the client: while the shop is open, how far down the list the player went.
local function follow_shop_scroll(items: ScrollingFrame, close: GuiButton)
	local following = ShopScroll:follow(items)
	close.Activated:Once(function()
		-- The view ended: the server logs the furthest point, like 40 with "Reached - 40%".
		following:disconnect()
	end)
end

-- Counted many times a minute, sent as one event per player and weapon every 30 seconds.
local function on_kill(killer: Player, weapon: string)
	Kills:count(killer, 1, { Weapon = weapon })
end

return {
	on_quest_taken = on_quest_taken,
	on_quest_finished = on_quest_finished,
	on_shop_opened = on_shop_opened,
	on_item_viewed = on_item_viewed,
	on_bought = on_bought,
	on_shop_closed = on_shop_closed,
	on_kill = on_kill,
	follow_shop_scroll = follow_shop_scroll,
}

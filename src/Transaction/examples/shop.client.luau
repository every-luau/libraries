--!strict
-- The shop on the client: prices and prompts. Nothing here gives anything.

local Players = game:GetService("Players")

local Transaction = require("../src")

local shop = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Shop") :: ScreenGui

local coins_button = shop:WaitForChild("Coins") :: TextButton
local coins = Transaction.product(1234567)
coins:get_info():after(function(info)
	coins_button.Text = `{info.name} {info.display_price}`
end):catch(warn)
coins_button.Activated:Connect(function()
	coins:prompt()
end)

-- Hidden for those who own it, from the start or after they bought it.
local vip_button = shop:WaitForChild("VIP") :: TextButton
local vip = Transaction.pass(7654321)
vip:observe(function()
	vip_button.Visible = false
end)
vip_button.Activated:Connect(function()
	vip:prompt()
end)

-- Roblox does not always have an ad, so ask each time the shop opens.
local ad_button = shop:WaitForChild("Ad") :: TextButton
local ad = Transaction.ad(1234567)
shop:GetPropertyChangedSignal("Enabled"):Connect(function()
	ad:is_available():after(function(available)
		ad_button.Visible = available
	end):catch(warn)
end)
ad_button.Activated:Connect(function()
	ad_button.Visible = false
	ad:show():catch(function(why)
		warn(why)
		return false
	end)
end)

-- From the prompt, an ad or the page of the game.
Transaction.purchased:connect(function(purchase)
	print("thank you!", purchase.product_id)
end)

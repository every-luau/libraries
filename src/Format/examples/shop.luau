--!strict
-- A shop on the client: a balance, a price and a sale that ends, each written
-- in the language of the player.

local Players = game:GetService("Players")

local Format = require("../src")

local player = Players.LocalPlayer
local gui = player:WaitForChild("PlayerGui"):WaitForChild("Shop") :: ScreenGui

-- Down, so a player with 999,999 coins does not read 1M and expect to afford
-- a 1M item.
local coins = Format.new():set_rounding("down"):set_suffix(" 🪙")

local balance = gui:WaitForChild("Balance") :: TextLabel
local price = gui:WaitForChild("Price") :: TextLabel
local timer = gui:WaitForChild("Timer") :: TextLabel
local amount = gui:WaitForChild("Amount") :: TextBox

local function on_coins_changed()
	local value: number = player:GetAttribute("Coins") :: any or 0
	balance.Text = coins:abbreviate(value)
end

player:GetAttributeChangedSignal("Coins"):Connect(on_coins_changed)
on_coins_changed()

price.Text = coins:abbreviate(1_250_000) --> 1.25M 🪙

-- The sale ends at a time the server sets, shown as 47:15:00, then 3:05, then 45.
task.spawn(function()
	local ends_at: number = workspace:GetAttribute("SaleEnd") :: any or 0
	while true do
		local left = ends_at - workspace:GetServerTimeNow()
		timer.Text = Format.countdown(left)
		if left <= 0 then
			break
		end
		task.wait(0.1)
	end
end)

-- What a player types, like "1.5k" or "2,500".
amount.FocusLost:Connect(function()
	local value = Format.parse(amount.Text)
	amount.Text = if value then Format.number(value) else ""
end)

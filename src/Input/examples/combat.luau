--!strict
-- A fighter on the client: moves bound to keys and the gamepad, combos,
-- a charged attack with a ring that fills, a button on the screen for phones,
-- and a menu that takes Escape and rebinds keys.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Input = require(ReplicatedStorage.Packages.Input)

local gui = Players.LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Fight") :: ScreenGui
local ring = gui:WaitForChild("Charge") :: Frame
local punch_button = gui:WaitForChild("Punch") :: TextButton
local settings = gui:WaitForChild("Settings") :: Frame
local rebind = settings:WaitForChild("RebindPunch") :: TextButton

local attack = ReplicatedStorage:WaitForChild("Attack") :: RemoteEvent

-- Moves

local punch = Input.new("J", Enum.KeyCode.ButtonX)
local kick = Input.new("K", Enum.KeyCode.ButtonA)
-- J & K together beats J and K alone
local grab = Input.new(Input.together({ "J", "K" }))
local hadoken = Input.new(Input.sequence({ "S", "D", "J" }))
local dash = Input.new(Input.double_tap("D"), Input.double_tap("A"))
local charge = Input.new(Input.hold("L", 1))
local block = Input.new("B", Enum.KeyCode.ButtonL2)

for name, move in { Punch = punch, Kick = kick, Grab = grab, Hadoken = hadoken, Dash = dash, Charge = charge } do
	move.pressed:connect(function()
		attack:FireServer(name)
	end)
end

-- the ring fills while L is held, before the charge goes off
RunService.PreRender:Connect(function()
	ring.Size = UDim2.fromScale(charge:get_progress(), 1)
end)

-- the guard wears down every frame the block stays up, and once it breaks
-- the player cannot block for 2 seconds
local guard = 100
block.holding:connect(function(dt)
	guard = math.max(guard - dt * 20, 0)
	if guard == 0 then
		block:set_enabled(false)
		task.delay(2, function()
			block:set_enabled(true)
		end)
	end
end)
block.released:connect(function()
	guard = 100
end)

-- phones press the same action
punch_button.InputBegan:Connect(function()
	punch:press()
end)
punch_button.InputEnded:Connect(function()
	punch:release()
end)

-- Menu

-- the fight stops while the menu is open, and Escape only closes the menu
local fight = Input.context("Fight")
for _, move in { punch, kick, grab, hadoken, dash, charge, block } do
	move:set_context(fight)
end

local menu = Input.context("Menu"):set_priority(10):set_sink(true):set_enabled(false)
Input.new("Escape").pressed:connect(function()
	settings.Visible = true
	fight:set_enabled(false)
	menu:set_enabled(true)
end)
Input.new("Escape"):set_context(menu).pressed:connect(function()
	settings.Visible = false
	menu:set_enabled(false)
	fight:set_enabled(true)
end)

rebind.Text = punch:get_bindings()[1]:describe()
rebind.Activated:Connect(function()
	rebind.Text = "Press a key..."
	local chosen = Input.capture():await()
	punch:set_bindings({ chosen, Enum.KeyCode.ButtonX })
	rebind.Text = chosen:describe()
end)

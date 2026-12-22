--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Device = require("../src")
local detect = require("../src/detect")

local Enum = roblox.Enum
local Vector2 = roblox.Vector2
local UserInputService = roblox.UserInputService

-- stands for nil in `overrides`, which a table cannot hold
local NONE = {}

-- what the engine says on a computer, changed by `overrides`
local function facts(overrides: { [string]: any }?): any
	local result = {
		vr = false,
		ten_foot = false,
		touch = false,
		keyboard = true,
		mouse = true,
		preferred = "KeyboardAndMouse",
		last_input = "Keyboard",
		display = "Large",
		width = 1920,
		height = 1080,
		gamepads = 0,
		button_a = "ButtonA",
	}
	for key, value in overrides or {} do
		result[key] = if value == NONE then nil else value
	end
	return result
end

local PHONE = { touch = true, keyboard = false, mouse = false, preferred = "Touch", display = "Small", width = 844, height = 390 }

-- the message `callback` threw, without the position `error` puts in front
local function throws(callback: () -> ()): string?
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	return (string.gsub(tostring(err), "^[^\n]-:%d+: ", ""))
end

-- what a future resolved with, or its status while it is not resolved
local function result(future: any): any
	if future:get_status() ~= "resolved" then
		return future:get_status()
	end
	return future:unwrap()
end

-- puts the engine back to a computer with a keyboard and a mouse
local function reset()
	roblox.engine.ten_foot = false
	roblox.engine.gamepads = 0
	roblox.engine.button_a = "ButtonA"
	roblox.engine.last_input = "Keyboard"
	roblox.set(UserInputService, "TouchEnabled", false)
	roblox.set(UserInputService, "KeyboardEnabled", true)
	roblox.set(UserInputService, "MouseEnabled", true)
	roblox.set(UserInputService, "PreferredInput", Enum.PreferredInput.KeyboardAndMouse)
	roblox.set(roblox.GuiService, "ViewportDisplaySize", Enum.DisplaySize.Large)
	roblox.set(roblox.VRService, "VREnabled", false)
	roblox.set(roblox.camera, "ViewportSize", Vector2.new(1920, 1080))
	roblox.set(roblox.workspace, "CurrentCamera", roblox.camera)
	roblox.set_side("both")
	roblox.flush()
end

describe("classify", function()
	it("reads a computer", function()
		local info = detect.classify(facts(), nil)
		expect(info.platform).toBe("computer")
		expect(info.input).toBe("keyboard")
		expect(info.gamepad).toBe(nil)
		expect(info.orientation).toBe("landscape")
		expect(info.size).toBe("large")
		expect(info.has_keyboard and info.has_mouse and not info.has_touch).toBe(true)
		expect(table.isfrozen(info)).toBe(true)
	end)

	it("tells a phone from a tablet by the size Roblox gives", function()
		expect(detect.classify(facts(PHONE), nil).platform).toBe("phone")

		local tablet = table.clone(PHONE)
		tablet.display = "Medium"
		expect(detect.classify(facts(tablet), nil).platform).toBe("tablet")
	end)

	it("keeps a phone with a keyboard a phone, and a touch laptop a computer", function()
		local phone = table.clone(PHONE)
		phone.keyboard = true
		expect(detect.classify(facts(phone), nil).platform).toBe("phone")

		expect(detect.classify(facts({ touch = true }), nil).platform).toBe("computer")
	end)

	it("reads a console and a headset", function()
		local console = detect.classify(facts({ ten_foot = true, preferred = "Gamepad", gamepads = 1 }), nil)
		expect(console.platform).toBe("console")
		expect(console.input).toBe("gamepad")
		expect(console.gamepad).toBe("xbox")

		expect(detect.classify(facts({ vr = true }), nil).platform).toBe("vr")
	end)

	it("tells the input apart from the platform", function()
		local info = detect.classify(facts({ preferred = "Gamepad", gamepads = 1, button_a = "ButtonCross" }), nil)
		expect(info.platform).toBe("computer")
		expect(info.input).toBe("gamepad")
		expect(info.gamepad).toBe("playstation")

		expect(detect.classify(facts({ gamepads = 1, button_a = "Cross" }), nil).gamepad).toBe("generic")
		expect(detect.classify(facts({ preferred = "MicroGamepad" }), nil).input).toBe("gamepad")
	end)

	it("reads the orientation from the viewport", function()
		expect(detect.classify(facts({ width = 390, height = 844 }), nil).orientation).toBe("portrait")
	end)

	it("falls back when the engine has no preferred input or display size", function()
		expect(detect.classify(facts({ preferred = NONE, last_input = "Gamepad3" }), nil).input).toBe("gamepad")
		expect(detect.classify(facts({ preferred = NONE, last_input = "MouseMovement" }), nil).input).toBe("keyboard")
		expect(detect.classify(facts({ preferred = NONE, last_input = "Focus" }), "touch").input).toBe("touch")
		expect(detect.classify(facts({ preferred = NONE, last_input = NONE, ten_foot = true }), nil).input).toBe("gamepad")

		expect(detect.classify(facts({ display = NONE, width = 844, height = 390 }), nil).size).toBe("small")
		expect(detect.classify(facts({ display = NONE, width = 1180, height = 820 }), nil).size).toBe("medium")
	end)
end)

describe("check", function()
	local valid = detect.classify(facts(), nil)

	it("keeps a valid info and nothing else of it", function()
		local sent = table.clone(valid)
		sent.extra = string.rep("x", 1000)
		local info = detect.check(sent)
		expect(info ~= nil).toBe(true)
		expect(info.extra).toBe(nil)
		expect(detect.same(info, valid)).toBe(true)
	end)

	it("drops anything with a wrong field", function()
		expect(detect.check("phone")).toBe(nil)
		expect(detect.check({})).toBe(nil)

		for key, value in { platform = "fridge", input = 5, gamepad = "nes", orientation = "up", size = "huge", has_touch = "yes" } do
			local sent = table.clone(valid)
			sent[key] = value
			expect(detect.check(sent)).toBe(nil)
		end
	end)
end)

describe("client", function()
	it("reads this client", function()
		reset()
		expect(Device.get_platform()).toBe("computer")
		expect(Device.get_input()).toBe("keyboard")
		expect(Device.get_gamepad()).toBe(nil)
		expect(Device.get_orientation()).toBe("landscape")
		expect(Device.get_size()).toBe("large")
		expect(Device.is_computer()).toBe(true)
		expect(Device.is_mobile() or Device.is_console() or Device.is_vr()).toBe(false)
		expect(Device.get_info().platform).toBe("computer")
	end)

	it("follows a gamepad picked up, once per frame", function()
		reset()
		local seen = {}
		local connection = Device.observe(function(info, old)
			table.insert(seen, { info = info, old = old })
		end)
		expect(#seen).toBe(1)

		roblox.engine.gamepads = 1
		roblox.engine.button_a = "ButtonCross"
		UserInputService.GamepadConnected:Fire(Enum.UserInputType.Gamepad1)
		roblox.set(UserInputService, "PreferredInput", Enum.PreferredInput.Gamepad)
		expect(#seen).toBe(1)

		roblox.flush()
		expect(#seen).toBe(2)
		expect(seen[2].info.input).toBe("gamepad")
		expect(seen[2].info.gamepad).toBe("playstation")
		expect(seen[2].old.input).toBe("keyboard")
		expect(Device.get_platform()).toBe("computer")

		connection:disconnect()
	end)

	it("follows the window and a new camera", function()
		reset()
		roblox.set(roblox.camera, "ViewportSize", Vector2.new(600, 900))
		roblox.flush()
		expect(Device.get_orientation()).toBe("portrait")

		local other = roblox.new_object("Camera", { ViewportSize = Vector2.new(900, 600) })
		roblox.set(roblox.workspace, "CurrentCamera", other)
		roblox.flush()
		expect(Device.get_orientation()).toBe("landscape")

		roblox.set(other, "ViewportSize", Vector2.new(500, 1000))
		roblox.flush()
		expect(Device.get_orientation()).toBe("portrait")
	end)

	it("follows a tablet that turns into a phone layout", function()
		reset()
		roblox.set(UserInputService, "TouchEnabled", true)
		roblox.set(UserInputService, "KeyboardEnabled", false)
		roblox.set(UserInputService, "MouseEnabled", false)
		roblox.set(roblox.GuiService, "ViewportDisplaySize", Enum.DisplaySize.Medium)
		roblox.flush()
		expect(Device.get_platform()).toBe("tablet")
		expect(Device.is_mobile()).toBe(true)

		roblox.set(roblox.GuiService, "ViewportDisplaySize", Enum.DisplaySize.Small)
		roblox.flush()
		expect(Device.get_platform()).toBe("phone")
	end)

	it("derives streams from its atom", function()
		reset()
		local inputs = {}
		Device.atom()
			:map(function(info)
				return info.input
			end)
			:changed()
			:listen(function(input)
				table.insert(inputs, input)
			end)
		roblox.set(roblox.camera, "ViewportSize", Vector2.new(1000, 1000))
		roblox.flush()
		roblox.set(UserInputService, "PreferredInput", Enum.PreferredInput.Touch)
		roblox.flush()
		-- the resize changed the info but not the input
		expect(table.concat(inputs, " ")).toBe("keyboard touch")
		expect(Device.atom()).toBe(Device.atom())
	end)
end)

describe("server", function()
	it("knows what the client sent, and its changes", function()
		reset()
		local player = roblox.local_player
		expect(Device.find(player).input).toBe("keyboard")
		expect(Device.find(player.UserId).input).toBe("keyboard")

		local seen = {}
		local connection = Device.observe_player(player, function(info, old)
			table.insert(seen, info.input)
		end)
		expect(seen[1]).toBe("keyboard")

		roblox.set(UserInputService, "PreferredInput", Enum.PreferredInput.Touch)
		roblox.flush()
		expect(Device.find(player).input).toBe("touch")
		expect(seen[2]).toBe("touch")
		expect(result(Device.client(player)).input).toBe("touch")
		connection:disconnect()
	end)

	it("sends nothing when nothing changed", function()
		reset()
		local count = #roblox.sent
		UserInputService.LastInputTypeChanged:Fire(Enum.UserInputType.Keyboard)
		roblox.flush()
		expect(#roblox.sent).toBe(count)
	end)

	it("waits for a client that has not sent yet", function()
		reset()
		local player = roblox.join("Waiting")
		expect(Device.find(player)).toBe(nil)

		local future = Device.client(player)
		expect(result(future)).toBe("pending")

		roblox.send(player, detect.classify(facts(PHONE), nil))
		expect(result(future).platform).toBe("phone")
		expect(Device.find(player).platform).toBe("phone")

		local connection = Device.observe_player(player, function() end)
		roblox.leave(player)
		expect(Device.find(player)).toBe(nil)
		expect(connection.connected).toBe(false)
	end)

	it("fails the wait of a player who leaves", function()
		reset()
		local player = roblox.join("Leaving")
		local future = Device.client(player)
		roblox.leave(player)
		expect(future:get_status()).toBe("rejected")
		expect(Device.client(player):get_status()).toBe("rejected")
	end)

	it("drops what a client sends wrong", function()
		reset()
		local player = roblox.join("Exploiter")
		roblox.send(player, { platform = "phone" })
		roblox.send(player, "phone")
		roblox.send(player)
		expect(Device.find(player)).toBe(nil)
		roblox.leave(player)
	end)

	it("errors on a bad player", function()
		reset()
		expect(throws(function()
			Device.find("Bob")
		end)).toBe("Device.find needs a Player, a User or a UserId, got string")
		expect(throws(function()
			Device.observe_player(123456, function() end)
		end)).toBe("[Device] Device.observe_player needs a player in the server, got 123456")
	end)
end)

describe("sides", function()
	it("errors on the wrong side", function()
		roblox.set_side("server")
		expect(throws(function()
			Device.get_platform()
		end)).toBe("[Device] Device.get_platform is for clients, the server reads a player with Device.find")

		roblox.set_side("client")
		expect(throws(function()
			Device.find(roblox.local_player)
		end)).toBe("[Device] Device.find is for the server, a client reads itself with Device.get_info")
		reset()
	end)
end)

return nil

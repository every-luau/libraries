--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
roblox.set_side("client")
local GuiService = roblox.service("GuiService")
local UserInputService = roblox.service("UserInputService", {
	InputBegan = roblox.signal(),
	InputChanged = roblox.signal(),
	InputEnded = roblox.signal(),
	WindowFocusReleased = roblox.signal(),
})

local Slider = require("../src")
local range = require("../src/range")

local KeyCode, InputType = Enum.KeyCode, Enum.UserInputType

-- a track 200 pixels long at 100, 50, with a handle of 20 pixels
local function gui(parent)
	local track = roblox.new("Frame", {
		AbsolutePosition = Vector2.new(100, 50),
		AbsoluteSize = Vector2.new(200, 10),
		AbsoluteRotation = 0,
		Parent = parent,
	})
	local handle = roblox.new("Frame", {
		AbsoluteSize = Vector2.new(20, 20),
		Position = UDim2.new(0, 0, 0.5, 3),
		Parent = track,
	})
	local fill = roblox.new("Frame", { Size = UDim2.fromScale(1, 1), Parent = track })
	return track, handle, fill
end

local function input(kind, x, y, key)
	return { UserInputType = kind, KeyCode = key or KeyCode.Unknown, Position = vector.create(x or 0, y or 55, 0) }
end

local function key(code)
	return input(InputType.Keyboard, 0, 0, code)
end

describe("Slider", function()
	it("follows the mouse, stays in its range and lets go", function()
		local track, handle, fill = gui()
		local slider = Slider.new(track):set_handle(handle):set_fill(fill):set_range(0, 100):set_step(10):build()
		local log = {}
		slider.grabbed:connect(function()
			table.insert(log, "grabbed")
		end)
		slider.changed:connect(function(value, by_player)
			table.insert(log, `{value} {by_player}`)
		end)
		slider.released:connect(function(value)
			table.insert(log, `released {value}`)
		end)

		local press = input(InputType.MouseButton1, 200)
		track.InputBegan:Fire(press)
		expect(slider:is_held()).toBe(true)
		UserInputService.InputChanged:Fire(input(InputType.MouseMovement, 244))
		UserInputService.InputChanged:Fire(input(InputType.MouseMovement, 246))
		UserInputService.InputChanged:Fire(input(InputType.MouseMovement, 900))
		UserInputService.InputEnded:Fire(press)
		UserInputService.InputChanged:Fire(input(InputType.MouseMovement, 100))

		expect(table.concat(log, ", ")).toBe("grabbed, 50 true, 70 true, 100 true, released 100")
		expect(handle.Position == UDim2.new(1, 0, 0.5, 3)).toBe(true)
		expect(fill.Size == UDim2.new(1, 0, 1, 0)).toBe(true)
		expect(slider:is_held()).toBe(false)
	end)

	it("keeps the handle where it was grabbed", function()
		local track, handle = gui()
		local slider = Slider.new(track):set_handle(handle):set_range(0, 200):set_value(100):build()
		handle.InputBegan:Fire(input(InputType.MouseButton1, 208))
		expect(slider:get_value()).toBe(100)
		UserInputService.InputChanged:Fire(input(InputType.MouseMovement, 218))
		expect(math.abs(slider:get_value() - 110) < 1e-9).toBe(true)
		slider:destroy()
	end)

	it("follows only the finger that grabbed it", function()
		local track = gui()
		local slider = Slider.new(track):set_range(0, 200):build()
		local finger = input(InputType.Touch, 150)
		track.InputBegan:Fire(finger)
		UserInputService.InputChanged:Fire(input(InputType.Touch, 290))
		expect(slider:get_value()).toBe(50)
		finger.Position = vector.create(160, 0, 0)
		UserInputService.InputChanged:Fire(finger)
		expect(slider:get_value()).toBe(60)
		UserInputService.InputEnded:Fire(input(InputType.Touch, 290))
		expect(slider:is_held()).toBe(true)
		slider:destroy()
	end)

	it("stops the lists it is in from scrolling during a drag", function()
		local outer = roblox.new("ScrollingFrame", { ScrollingEnabled = true })
		local locked = roblox.new("ScrollingFrame", { ScrollingEnabled = false, Parent = outer })
		local track = gui(locked)
		Slider.new(track):build()
		local finger = input(InputType.Touch, 150)
		track.InputBegan:Fire(finger)
		expect(outer.ScrollingEnabled).toBe(false)
		UserInputService.InputEnded:Fire(finger)
		expect(outer.ScrollingEnabled).toBe(true)
		expect(locked.ScrollingEnabled).toBe(false)
	end)

	it("moves with keys while it is selected, and repeats", function()
		local track = gui()
		local slider = Slider.new(track):set_range(0, 100):set_step(1):set_value(50):build()
		local released = 0
		slider.released:connect(function()
			released += 1
		end)

		UserInputService.InputBegan:Fire(key(KeyCode.DPadRight))
		expect(slider:get_value()).toBe(50)

		GuiService.SelectedObject = track
		UserInputService.InputBegan:Fire(key(KeyCode.DPadRight))
		expect(slider:get_value()).toBe(51)
		roblox.advance(0.3)
		expect(slider:get_value()).toBe(51)
		roblox.advance(0.3)
		expect(slider:get_value() > 53).toBe(true)
		UserInputService.InputEnded:Fire(key(KeyCode.DPadRight))
		local value = slider:get_value()
		roblox.advance(1)
		expect(slider:get_value()).toBe(value)
		expect(released).toBe(1)

		UserInputService.InputBegan:Fire(key(KeyCode.DPadUp))
		expect(slider:get_value()).toBe(value)
		GuiService.SelectedObject = nil
		slider:destroy()
	end)

	it("moves with the thumbstick while it is selected", function()
		local track = gui()
		local slider = Slider.new(track):set_range(0, 10):set_step(1):set_value(5):build()
		GuiService.SelectedObject = track
		local thumb = input(InputType.Gamepad1, -1, 0, KeyCode.Thumbstick1)
		UserInputService.InputChanged:Fire(thumb)
		UserInputService.InputChanged:Fire(thumb)
		expect(slider:get_value()).toBe(4)
		thumb.Position = vector.create(0, 0, 0)
		UserInputService.InputChanged:Fire(thumb)
		expect(slider:is_held()).toBe(false)
		GuiService.SelectedObject = nil
	end)

	it("goes up when vertical", function()
		local track = roblox.new("Frame", {
			AbsolutePosition = Vector2.new(0, 100),
			AbsoluteSize = Vector2.new(10, 200),
			AbsoluteRotation = 0,
		})
		local slider = Slider.new(track):set_vertical(true):set_range(0, 100):build()
		track.InputBegan:Fire(input(InputType.MouseButton1, 5, 150))
		expect(slider:get_value()).toBe(75)
	end)

	it("sets a value from code, writes the label and observes", function()
		local track = gui()
		local label = roblox.new("TextLabel")
		local slider = Slider.new(track)
			:set_range(0, 1)
			:set_step(0.1)
			:set_label(label, function(value)
				return `{math.round(value * 100)}%`
			end)
			:build()
		local seen, by_player = {}, nil
		slider:observe(function(value)
			table.insert(seen, value)
		end)
		slider.changed:connect(function(_, player)
			by_player = player
		end)
		slider:set_value(0.31)
		slider:set_value(0.29)
		expect(label.Text).toBe("30%")
		expect(table.concat(seen, " ")).toBe("0 0.3")
		expect(by_player).toBe(false)
		expect(slider:get_alpha()).toBe(0.3)
	end)

	it("does not move while it is off", function()
		local track = gui()
		local slider = Slider.new(track):build()
		track.InputBegan:Fire(input(InputType.MouseButton1, 150))
		slider:set_enabled(false)
		expect(slider:is_held()).toBe(false)
		track.InputBegan:Fire(input(InputType.MouseButton1, 250))
		expect(slider:get_value()).toBe(0.25)
	end)

	it("makes its own gui, and goes with it", function()
		local screen = roblox.new("ScreenGui")
		local slider = Slider.new():set_parent(screen):set_value(0.5):build()
		local track = slider:get_track()
		expect(track.Parent).toBe(screen)
		expect(track.Handle.Position == UDim2.new(0.5, 0, 0.5, 0)).toBe(true)
		track:Destroy()
		expect(#screen:GetChildren()).toBe(0)
	end)

	it("throws on misuse", function()
		expect(roblox.throws(function()
			Slider.new("track")
		end)).toBe("[Slider] Slider.new needs a GuiObject, like a Frame, got string")
		expect(roblox.throws(function()
			Slider.new():set_range(1, 1)
		end)).toBe("[Slider] set_range needs two numbers, the lowest first, got 1 and 1")
	end)
end)

describe("range", function()
	it("snaps without leaving digits behind, and reaches the highest value", function()
		local tenths = { min = 0, max = 1, step = 0.1 }
		expect(range.snap(tenths, 0.301)).toBe(0.3)
		expect(tostring(range.snap(tenths, 0.7))).toBe("0.7")
		local threes = { min = 0, max = 10, step = 3 }
		expect(range.snap(threes, 9.4)).toBe(9)
		expect(range.snap(threes, 9.8)).toBe(10)
		expect(range.nudge(threes, 9, 1)).toBe(10)
		expect(range.nudge(threes, 10, -1)).toBe(9)
		expect(range.nudge({ min = 0, max = 10, step = 5 }, 10, -1)).toBe(5)
		expect(range.nudge({ min = 0, max = 10, step = 0 }, 5, -1)).toBe(4.5)
	end)

	it("reads a turned track", function()
		local position, size = Vector2.new(0, 0), Vector2.new(100, 10)
		local function place(x, y, rotation)
			return math.round(range.place(Vector2.new(x, y), position, size, rotation, false) * 100)
		end
		expect(place(75, 5, 0)).toBe(75)
		expect(place(50, 30, 90)).toBe(75)
		expect(place(25, 5, 180)).toBe(75)
	end)
end)

return nil

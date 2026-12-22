--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
roblox.set_side("client")

local globals = _G :: any
globals.RaycastParams = {
	new = function()
		return {}
	end,
}

-- Input tells an enum item from a list of keys by its type, so the keys are
-- userdata here, like in the engine
for _, name in { "R", "X", "ButtonR1", "ButtonA", "ButtonB", "Unknown" } do
	local key = newproxy(true)
	getmetatable(key).__index = { Name = name }
	rawset(Enum.KeyCode, name, key)
end

-- the mouse points straight down at this x and z of the world
local mouse = { x = 0, z = 0 }
local UserInputService = roblox.service("UserInputService", {
	InputBegan = roblox.signal(),
	InputChanged = roblox.signal(),
	InputEnded = roblox.signal(),
	WindowFocusReleased = roblox.signal(),
	PreferredInput = Enum.PreferredInput.KeyboardAndMouse,
}, {
	GetMouseLocation = function()
		return Vector2.new(mouse.x, mouse.z)
	end,
	IsKeyDown = function()
		return false
	end,
})
workspace.CurrentCamera = roblox.new("Camera", { ViewportSize = Vector2.new(0, 0) }, {
	ViewportPointToRay = function(_, x, y)
		return { Origin = Vector3.new(x, 100, y), Direction = Vector3.new(0, -1, 0) }
	end,
	ScreenPointToRay = function(_, x, y)
		return { Origin = Vector3.new(x, 100, y), Direction = Vector3.new(0, -1, 0) }
	end,
})
workspace.Raycast = function()
	return nil
end

local Placement = require("../src")
local PreRender = game:GetService("RunService").PreRender

local function frame()
	roblox.advance(1 / 60)
	PreRender:Fire(1 / 60)
end

local function press(key)
	local input = if string.sub(key, 1, 5) == "Mouse"
		then { UserInputType = Enum.UserInputType[key], KeyCode = Enum.KeyCode.Unknown }
		else { UserInputType = Enum.UserInputType.Keyboard, KeyCode = Enum.KeyCode[key] }
	UserInputService.InputBegan:Fire(input, false)
	UserInputService.InputEnded:Fire(input, false)
end

local function surface(size, cframe)
	return roblox.new("Part", { Size = size or Vector3.new(16, 2, 16), CFrame = cframe or CFrame.new(0, 0, 0) })
end

local function part(x, y, z)
	return roblox.new("Part", { Size = Vector3.new(x, y, z) })
end

local function spot(x, y, z, rotation)
	return { x = x, y = y, z = z, rotation = rotation or 0 }
end

local function area(floor)
	return Placement.new(floor or surface()):set_container(roblox.new("Folder"))
end

local function why(_, reason)
	return reason
end

local function show(value)
	return `{value.x} {value.y} {value.z} {value.rotation}`
end

describe("an area", function()
	it("places on the top of the surface, whichever way it is turned", function()
		local floor = surface(nil, CFrame.new(100, 10, 0) * CFrame.Angles(0, math.rad(90), 0))
		local plot = area(floor):set_grid(4):build()
		local chair = part(4, 6, 4)
		expect(plot:place(chair, spot(2, 0, 6))).toBe(true)
		-- x of the surface is -z of the world once turned by 90 degrees
		expect(vector.magnitude(chair.Position - Vector3.new(106, 14, -2)) < 0.01).toBe(true)
		expect(chair.Parent).toBe(plot:get_container())
		expect(show(plot:get_spot(chair))).toBe("2 0 6 0")
		expect(show(plot:snap(chair, chair.Position))).toBe("2 0 6 0")
	end)

	it("uses the whole model, from any pivot", function()
		local plot = area():build()
		local model = roblox.new("Model")
		-- the pivot is in a corner: the model goes from it to 4, 2 and 8
		local root = part(2, 2, 2)
		root.Name = "Root"
		root.Parent = model
		local other = part(2, 4, 2)
		other.CFrame = CFrame.new(4, 1, 0)
		other.Parent = model
		-- from -1 to 5 in x, from -1 to 3 in y
		local cframe = plot:get_cframe(model, spot(0, 0, 0))
		expect(cframe.Position.x).toBe(-2)
		expect(cframe.Position.y).toBe(2)
	end)

	it("says why an object cannot go somewhere", function()
		local plot = area():set_grid(4):set_height(8):build()
		expect(plot:place(part(4, 4, 4), spot(2, 0, 2))).toBe(true)
		local chair = part(4, 4, 4)
		expect(why(plot:check(chair, spot(2, 0, 2)))).toBe("overlap")
		expect(why(plot:check(chair, spot(10, 0, 2)))).toBe("outside")
		expect(why(plot:check(chair, spot(3, 0, 6)))).toBe("off_grid")
		expect(why(plot:check(chair, spot(6, 0, 2, 45)))).toBe("outside")
		expect(why(plot:check(chair, spot(-2, 0, 2, 30)))).toBe("off_grid")
		expect(why(plot:check(chair, spot(6, 4, 2)))).toBe("floating")
		expect(why(plot:check(part(4, 9, 4), spot(6, 0, 2)))).toBe("too_high")
		expect(why(plot:check(chair, { x = "6" }))).toBe("invalid")
		expect(why(plot:check(chair, spot(6, 0, 0 / 0)))).toBe("invalid")
		expect(plot:check(chair, spot(6, 0, 2, 270))).toBe(true)
	end)

	it("stacks, and keeps what is under", function()
		local plot = area():set_stacking(true):build()
		local table_, lamp = part(6, 3, 6), part(1, 2, 1)
		expect(plot:place(table_, spot(0, 0, 0))).toBe(true)
		expect(plot:snap(lamp, Vector3.new(1, 50, 1)).y).toBe(3)
		expect(plot:place(lamp, spot(1, 3, 1))).toBe(true)
		expect(why(plot:check(part(1, 1, 1), spot(7, 3, 7)))).toBe("floating")
		expect(why(plot:move(table_, spot(1, 0, 0)))).toBe("supports")
		expect(why(plot:remove(table_))).toBe("supports")
		expect(plot:move(lamp, spot(2, 3, 2))).toBe(true)
		expect(plot:remove(lamp)).toBe(true)
		expect(plot:remove(table_)).toBe(true)
		expect(#plot:get_items()).toBe(0)
		expect(why(plot:remove(table_))).toBe("missing")
	end)

	it("follows the rule of the game", function()
		local plot = area()
			:set_rule(function(model, where)
				return model.Name ~= "Bomb", if where.x > 0 then "no bombs" else nil
			end)
			:build()
		local bomb = part(1, 1, 1)
		bomb.Name = "Bomb"
		expect(why(plot:place(bomb, spot(1, 0, 0)))).toBe("no bombs")
		expect(why(plot:place(bomb, spot(-1, 0, 0)))).toBe("refused")
		expect(bomb.Parent).toBe(nil)
	end)

	it("says what is wrong", function()
		expect(roblox.throws(function()
			Placement.new(roblox.new("Folder"))
		end)).toBe("[Placement] new needs a BasePart, got Instance")
		expect(roblox.throws(function()
			Placement.new(surface()):build()
		end)).toBe("[Placement] an area needs set_container, for what is placed on it")
		local plot = area():build()
		expect(roblox.throws(function()
			plot:place(roblox.new("Model", nil, {
				GetPivot = function()
					return CFrame.identity
				end,
			}), spot(0, 0, 0))
		end)).toBe("[Placement] Model has no part, so it has no size")
	end)
end)

describe("a preview", function()
	it("follows the mouse on the grid, and gives the spot on a click", function()
		local plot = area():set_grid(4):build()
		local preview = plot:start(part(4, 4, 4))
		local log = {}
		preview.confirmed:connect(function(where)
			table.insert(log, show(where))
		end)
		preview.ended:connect(function(placed)
			table.insert(log, `ended {placed}`)
		end)
		mouse.x, mouse.z = 1, 3
		frame()
		expect(preview:get_ghost().Position).toBe(Vector3.new(2, 3, 2))
		expect(preview:get_ghost().CanCollide).toBe(false)
		mouse.x = 100 -- past the edge
		frame()
		local where, ok = preview:get_spot()
		expect(show(where)).toBe("6 0 2 0")
		expect(ok).toBe(true)
		-- the ghost is still on its way
		expect(preview:get_ghost().Position.x < 6).toBe(true)
		press("R")
		frame()
		press("MouseButton1")
		expect(table.concat(log, ", ")).toBe("6 0 2 90, ended true")
		expect(preview:is_active()).toBe(false)
		press("MouseButton1")
		expect(#log).toBe(2)
	end)

	it("says no over another object, and sees one placed meanwhile", function()
		local plot = area():set_grid(4):build()
		plot:place(part(4, 4, 4), spot(2, 0, 2))
		local preview = plot:start(part(4, 4, 4))
		local reasons = {}
		preview.denied:connect(function(reason)
			table.insert(reasons, reason)
		end)
		mouse.x, mouse.z = 2, 2
		frame()
		expect(preview:confirm()).toBe(false)
		mouse.x = -2
		frame()
		expect(select(2, preview:get_spot())).toBe(true)
		plot:place(part(4, 4, 4), spot(-2, 0, 2))
		roblox.advance(0.3)
		frame()
		expect(select(3, preview:get_spot())).toBe("overlap")
		press("X")
		expect(preview:is_active()).toBe(false)
		expect(table.concat(reasons, " ")).toBe("overlap")
	end)

	it("moves a placed object, which hides and does not block itself", function()
		local plot = area():set_grid(4):build()
		local chair = part(4, 4, 4)
		plot:place(chair, spot(2, 0, 2, 180))
		local preview = plot:start(chair)
		mouse.x, mouse.z = 2, 2
		frame()
		expect(chair.LocalTransparencyModifier).toBe(1)
		local where, ok = preview:get_spot()
		expect(show(where)).toBe("2 0 2 180")
		expect(ok).toBe(true)
		preview:cancel()
		expect(chair.LocalTransparencyModifier).toBe(0)
	end)

	it("repeats, and there is one at a time", function()
		local plot = area():set_grid(4):build()
		local first = plot:start(part(4, 4, 4)):set_repeat(true):set_smoothness(0)
		mouse.x, mouse.z = 2, 2
		frame()
		expect(first:confirm()).toBe(true)
		expect(first:is_active()).toBe(true)
		local second = plot:start(part(4, 4, 4))
		expect(first:is_active()).toBe(false)
		expect(second:is_active()).toBe(true)
		second:cancel()
	end)

	it("follows a finger, and waits for one", function()
		UserInputService.PreferredInput = Enum.PreferredInput.Touch
		local plot = area():set_grid(4):build()
		local preview = plot:start(part(4, 4, 4))
		frame()
		expect(preview:get_spot()).toBe(nil)
		UserInputService.InputChanged:Fire(
			{ UserInputType = Enum.UserInputType.Touch, KeyCode = Enum.KeyCode.Unknown, Position = Vector3.new(-5, -5, 0) },
			false
		)
		frame()
		expect(show((preview:get_spot()))).toBe("-6 0 -6 0")
		preview:cancel()
		UserInputService.PreferredInput = Enum.PreferredInput.KeyboardAndMouse
	end)
end)

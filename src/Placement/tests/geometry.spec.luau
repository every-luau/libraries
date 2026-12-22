--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

require("./roblox")
local geometry = require("../src/geometry")

local function v(x, y, z)
	return Vector3.new(x, y, z)
end
-- the engine has X and x, and the stand-in only x
local Size = {}
Size.__index = function(self, key)
	return rawget(self, "_v")[string.lower(key)]
end
local function size(x, y, z)
	return setmetatable({ _v = v(x, y, z) }, Size)
end

local function box(x, y, z, rotation, w, h, d)
	return { spot = geometry.spot(x, y, z, rotation), size = size(w, h, d) }
end

describe("the grid", function()
	local surface = size(16, 1, 16)

	it("puts an object on whole cells", function()
		-- 1 cell: in the middle of it. 2 cells: on a line
		expect(geometry.snap(0.5, 0.5, size(4, 1, 4), 0, surface, 4)).toBe(2)
		expect(geometry.snap(0.5, 0.5, size(8, 1, 4), 0, surface, 4)).toBe(0)
		-- a bit smaller than its cell
		expect(geometry.snap(0.5, 0.5, size(3.7, 1, 4), 0, surface, 4)).toBe(2)
	end)

	it("swaps its cells when it turns", function()
		local x, z = geometry.snap(0.5, 0.5, size(8, 1, 4), 90, surface, 4)
		expect(x).toBe(2)
		expect(z).toBe(0)
	end)

	it("stays on the surface", function()
		local x, z = geometry.snap(100, -100, size(4, 1, 4), 0, surface, 4)
		expect(x).toBe(6)
		expect(z).toBe(-6)
		x, z = geometry.snap(100, 3.3, size(2, 1, 2), 0, surface, 0)
		expect(x).toBe(7)
		expect(z).toBe(3.3)
	end)
end)

describe("boxes", function()
	it("overlap or only touch", function()
		local a = box(0, 0, 0, 0, 4, 4, 4)
		expect(geometry.overlaps(a, box(4, 0, 0, 0, 4, 4, 4))).toBe(false)
		expect(geometry.overlaps(a, box(3.9, 0, 0, 0, 4, 4, 4))).toBe(true)
		expect(geometry.overlaps(a, box(0, 4, 0, 0, 4, 4, 4))).toBe(false)
		expect(geometry.overlaps(a, box(0, 3, 0, 0, 4, 4, 4))).toBe(true)
	end)

	it("overlap by their turned shape, not by their bounds", function()
		local a = box(0, 0, 0, 0, 4, 1, 4)
		-- the corner of the turned one is 2.83 from its center
		expect(geometry.overlaps(a, box(4.7, 0, 0, 45, 4, 1, 4))).toBe(true)
		expect(geometry.overlaps(a, box(4.9, 0, 0, 45, 4, 1, 4))).toBe(false)
		expect(geometry.overlaps(a, box(3.9, 0, 3.9, 45, 4, 1, 4))).toBe(false)
		-- a long one, turned a quarter
		expect(geometry.overlaps(a, box(3, 0, 0, 90, 8, 1, 1))).toBe(false)
		expect(geometry.overlaps(a, box(3, 0, 0, 0, 8, 1, 1))).toBe(true)
	end)

	it("turn the same way as the CFrames of the engine", function()
		-- a long box turned by 30 degrees covers a point along its right vector
		local right = CFrame.Angles(0, math.rad(30), 0).RightVector
		local long = box(0, 0, 0, 30, 10, 1, 1)
		expect(geometry.covers(long, right.x * 4.5, right.z * 4.5)).toBe(true)
		expect(geometry.covers(long, right.x * 4.5, -right.z * 4.5)).toBe(false)
	end)
end)

describe("spots", function()
	it("are short and clean", function()
		local spot = geometry.spot(1.00049, 0, -0.0001, -90)
		expect(spot.x).toBe(1)
		expect(spot.rotation).toBe(270)
		expect(tostring(spot.z)).toBe("0")
		expect(geometry.spot(0, 0, 0, 359.9999).rotation).toBe(0)
	end)

	it("come from anything without harm", function()
		for _, bad in { 5, "x", {}, { x = 1, y = 1, z = 1 }, { x = 0 / 0, y = 0, z = 0, rotation = 0 } } do
			expect(geometry.read(bad)).toBe(nil)
		end
		expect(geometry.read({ x = math.huge, y = 0, z = 0, rotation = 0 })).toBe(nil)
		expect(geometry.read({ x = 1, y = 0, z = 0, rotation = 0, more = {} }).more).toBe(nil)
	end)
end)

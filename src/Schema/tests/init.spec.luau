--!strict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local engine = require("./roblox")
local Schema = require("../src")

local function reason(schema: any, value: any): string?
	local _, why = schema:check(value)
	return why
end

describe("Schema", function()
	describe("check", function()
		it("checks scalars", function()
			expect(Schema.boolean():check(true)).toBe(true)
			expect(reason(Schema.boolean(), 1)).toBe("expected a boolean, got 1")

			expect(Schema.int(1, 10):check(5)).toBe(true)
			expect(Schema.int(1, 10):check(5.5)).toBe(false)
			expect(reason(Schema.int(1, 10), 11)).toBe("expected an integer of 1 to 10, got 11")
			expect(Schema.int(0):check(-1)).toBe(false)

			expect(Schema.number():check(0 / 0)).toBe(false)
			expect(Schema.number(0, 1):check(0.5)).toBe(true)

			expect(Schema.string(1, 3):check("")).toBe(false)
			expect(Schema.string():check(string.rep("a", 1001))).toBe(false)

			expect(Schema.enum({ "a", "b" }):check("b")).toBe(true)
			expect(reason(Schema.enum({ "a", "b" }), "c")).toBe('expected one of "a", "b", got "c"')
		end)

		it("reports the path to the part that failed", function()
			local Profile = Schema.struct({
				name = Schema.string(1, 20),
				items = Schema.array(Schema.struct({ id = Schema.int(0) })),
				stats = Schema.map(Schema.string(), Schema.number()),
			})

			expect(Profile:check({ name = "a", items = {}, stats = {} })).toBe(true)
			expect(reason(Profile, { name = "a", items = { { id = 1 }, { id = -1 } }, stats = {} })).toBe(
				"items[2].id: expected an integer of at least 0, got -1"
			)
			expect(reason(Profile, { name = "a", items = {}, stats = { speed = "fast" } })).toBe(
				'stats.speed: expected a number, got "fast"'
			)
			expect(reason(Profile, { name = "a", items = {}, stats = {}, extra = 1 })).toBe("extra: is not a field")
			expect(reason(Profile, { items = {}, stats = {} })).toBe("name: expected a string of 1 to 20 bytes, got nil")
		end)

		it("lets optional fields be missing", function()
			local Pet = Schema.struct({ name = Schema.optional(Schema.string()) })
			expect(Pet:check({})).toBe(true)
			expect(Pet:check({ name = "rex" })).toBe(true)
			expect(Pet:check({ name = 1 })).toBe(false)
		end)

		it("refuses arrays with holes or too many items", function()
			local List = Schema.array(Schema.int(), 1, 2)
			expect(List:check({ 1, 2 })).toBe(true)
			expect(List:check({})).toBe(false)
			expect(List:check({ 1, 2, 3 })).toBe(false)
			expect(List:check({ [1] = 1, [3] = 3 })).toBe(false)
		end)

		it("tells tagged variants apart", function()
			local Outcome = Schema.tagged({
				kind = {
					hit = Schema.struct({ target = Schema.int(0, 255) }),
					miss = Schema.struct({}),
				},
			})

			expect(Outcome:check({ kind = "hit", target = 4 })).toBe(true)
			expect(Outcome:check({ kind = "miss" })).toBe(true)
			expect(reason(Outcome, { kind = "hit" })).toBe("target: expected an integer of 0 to 255, got nil")
			expect(reason(Outcome, { kind = "crit" })).toBe('kind: expected one of "hit", "miss", got "crit"')
			expect(function()
				Schema.tagged({ kind = { hit = Schema.int() } } :: any)
			end).toThrow("struct")
			expect(function()
				Schema.tagged({ kind = {}, type = {} } :: any)
			end).toThrow("kind = {")
		end)

		it("refuses what is not a schema or a name", function()
			expect(function()
				Schema.struct({ coins = 5 } :: any)
			end).toThrow("schema")
			expect(function()
				Schema.enum({ 1, 2 })
			end).toThrow("strings")
		end)

		it("runs refines after the rest fits", function()
			local Even = Schema.int(0, 10):refine(function(value)
				return if value % 2 == 0 then nil else "expected an even number"
			end)

			expect(Even:check(4)).toBe(true)
			expect(reason(Even, 3)).toBe("expected an even number")
			expect(reason(Even, 12)).toBe("expected an integer of 0 to 10, got 12")
		end)

		it("asserts", function()
			expect(Schema.int():assert(3)).toBe(3)
			expect(function()
				Schema.int():assert("3")
			end).toThrow("expected an integer")
		end)
	end)

	describe("reconcile", function()
		it("fills missing fields and drops unknown ones", function()
			local Data = Schema.struct({
				coins = Schema.int(0),
				music = Schema.boolean():default(true),
				pet = Schema.optional(Schema.enum({ "cat", "dog" })),
				name = Schema.string(),
			})

			expect(Data:reconcile({ coins = 5, old = 1 })).toEqual({ coins = 5, music = true, name = "" })
			expect(Data:reconcile(nil)).toEqual({ coins = 0, music = true, name = "" })
			expect(Data:reconcile({ coins = -5, music = false, pet = "fish" })).toEqual({ coins = 0, music = false, name = "" })
		end)

		it("clamps numbers and cuts strings", function()
			expect(Schema.int(0, 10):reconcile(12.4)).toBe(10)
			expect(Schema.int(0, 10):reconcile(3.6)).toBe(4)
			expect(Schema.number(-1, 1):reconcile(-5)).toBe(-1)
			expect(Schema.string(0, 3):reconcile("abcdef")).toBe("abc")
		end)

		it("keeps the array items that fit or can be repaired", function()
			local List = Schema.array(Schema.struct({ id = Schema.int(0), tag = Schema.string() }), 0, 2)
			expect(List:reconcile({ { id = 1 }, "bad", { id = 2, tag = "x" }, { id = 3 } })).toEqual({
				{ id = 1, tag = "" },
				{ id = 2, tag = "x" },
			})
		end)

		it("drops map pairs whose key does not fit", function()
			local Scores = Schema.map(Schema.string(), Schema.int(0))
			expect(Scores:reconcile({ a = 1, [2] = 3, b = -1 })).toEqual({ a = 1, b = 0 })
		end)

		it("returns a copy, never the value itself", function()
			local List = Schema.array(Schema.int())
			local value = { 1, 2 }
			local result = List:reconcile(value)
			expect(result).toEqual(value)
			expect(result).toNotBe(value)
		end)

		it("needs a default where none can be made", function()
			expect(function()
				Schema.string(1):reconcile(nil)
			end).toThrow("default")
			expect(Schema.string(1):default("guest"):reconcile(nil)).toBe("guest")
			expect(function()
				Schema.string(1):default("")
			end).toThrow("does not fit")
		end)

		it("leaves the schema it came from unchanged", function()
			local base = Schema.boolean()
			local on = base:default(true)
			expect(base:reconcile(nil)).toBe(false)
			expect(on:reconcile(nil)).toBe(true)
		end)
	end)

	describe("codec", function()
		it("builds the matching Lync codec", function()
			expect(Schema.int(0, 10):codec().kind).toBe("int")
			expect(Schema.int(0):codec().kind).toBe("vlq")
			expect(Schema.int():codec().kind).toBe("vli")
			expect(Schema.number():codec().kind).toBe("f64")
			expect(Schema.number(0, 1, 0.1):codec().kind).toBe("quant")
			expect(Schema.string():codec().args[2]).toBe(1000)

			local codec = Schema.struct({
				hp = Schema.int(0, 100),
				tags = Schema.array(Schema.string(0, 8), 0, 4),
				pet = Schema.optional(Schema.enum({ "cat" })),
			}):codec()

			expect(codec.kind).toBe("struct")
			local fields = codec.args[1]
			expect(fields.hp.kind).toBe("int")
			expect(fields.tags.kind).toBe("array")
			expect(fields.tags.args[1].kind).toBe("str")
			expect(fields.pet.kind).toBe("optional")
			expect(fields.pet.args[1].kind).toBe("enum")

			local tagged: any = Schema.tagged({
				kind = { hit = Schema.struct({ target = Schema.int(0, 255) }) },
			}):codec()

			expect(tagged.kind).toBe("tagged")
			expect(tagged.args[1]).toBe("kind")
			expect(tagged.args[2].hit.kind).toBe("struct")
		end)

		it("builds a codec once", function()
			local schema = Schema.int(0, 10)
			expect(schema:codec()).toBe(schema:codec())
		end)

		it("turns refines into validates", function()
			local Even = Schema.int(0, 10):refine(function(value)
				return if value % 2 == 0 then nil else "odd"
			end)
			expect(#Even:codec().validates).toBe(1)
		end)

		it("encodes and decodes through Lync", function()
			local Point = Schema.struct({ x = Schema.int(), y = Schema.int() })
			local bytes = Point:encode({ x = 1, y = 2 })
			expect(Point:decode(bytes)).toEqual({ x = 1, y = 2 })
			expect(function()
				Point:encode({ x = 1 } :: any)
			end).toThrow("y: expected an integer")
		end)
	end)

	describe("datatypes", function()
		local Enum, Vector3, Color3 = engine.Enum, engine.Vector3, engine.Color3

		local cases = {
			udim = engine.UDim.new(0.5, -10),
			udim2 = engine.UDim2.new(0.5, 10, 1, -20),
			rect = engine.Rect.new(1, 2, 3, 4),
			font = engine.Font.new("rbxasset://a.json", Enum.FontWeight.Bold, Enum.FontStyle.Italic),
			brick_color = engine.BrickColor.new(21),
			number_range = engine.NumberRange.new(1, 5),
			number_sequence = engine.NumberSequence.new({
				engine.NumberSequenceKeypoint.new(0, 1, 0.5),
				engine.NumberSequenceKeypoint.new(1, 0, 0),
			}),
			color_sequence = engine.ColorSequence.new(Color3.new(1, 0.5, 0)),
			tween_info = engine.TweenInfo.new(2, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1, true, 0.5),
			date_time = engine.DateTime.fromUnixTimestampMillis(1_800_000_000_123),
			vector2int16 = engine.Vector2int16.new(-5, 7),
			vector3int16 = engine.Vector3int16.new(-5, 7, 9),
			ray = engine.Ray.new(Vector3.new(1, 2, 3), Vector3.new(0, 1, 0)),
			region3 = engine.Region3.new(Vector3.new(-2, 0, 2), Vector3.new(4, 6, 8)),
			region3int16 = engine.Region3int16.new(engine.Vector3int16.new(1, 2, 3), engine.Vector3int16.new(4, 5, 6)),
			physical_properties = engine.PhysicalProperties.new(1, 0.5, 0.25, 2, 3, 0.75),
			axes = engine.Axes.new(Enum.Axis.X, Enum.Axis.Z),
			faces = engine.Faces.new(Enum.NormalId.Top, Enum.NormalId.Front),
		}

		for name, value in cases do
			it(`takes {name} apart and builds it again`, function()
				local schema = (Schema :: any)[name]()
				expect(schema:check(value)).toBe(true)
				expect(schema:check("no")).toBe(false)
				expect(schema:decode(schema:encode(value))).toEqual(value)
				expect(schema:check(schema:reconcile(nil))).toBe(true)

				-- the same value where the type is not known
				local anything = Schema.unknown()
				expect(anything:decode(anything:encode(value))).toEqual(value)
			end)
		end

		it("sends enum items by value", function()
			local Material = Schema.enum_item(Enum.Material) :: any
			expect(Material:check(Enum.Material.Wood)).toBe(true)
			expect(Material:check(Enum.Axis.X)).toBe(false)
			expect(Material:codec().lower(Enum.Material.Wood)).toBe(20)
			expect(Material:decode(Material:encode(Enum.Material.Wood))).toBe(Enum.Material.Wood)
			expect(function()
				Material:codec().lift(999)
			end).toThrow("no item of value 999")
			expect(function()
				Schema.enum_item("Material")
			end).toThrow("needs an enum")
		end)

		it("rounds rgba to 256 steps", function()
			local Tint = Schema.rgba() :: any
			local value = { color = Color3.new(1, 0, 0.2), alpha = 0.6 }
			expect(Tint:check(value)).toBe(true)
			expect(Tint:decode(Tint:encode(value))).toEqual(value)
			expect(Tint:check({ color = Color3.new(1, 0, 0), alpha = 2 })).toBe(false)
			expect(Tint:check({ color = Color3.new(1, 0, 0), alpha = 1, extra = 1 })).toBe(false)
		end)

		it("tells instances apart by class", function()
			local part = engine.Instance.new("Part")
			expect(Schema.instance("BasePart"):check(part)).toBe(true)
			expect(Schema.exact_instance("BasePart"):check(part)).toBe(false)
			expect(Schema.exact_instance("Part"):check(part)).toBe(true)
			expect(Schema.player():check(part)).toBe(false)
			expect(Schema.player():check(engine.Instance.new("Player"))).toBe(true)
		end)
	end)

	describe("empty and floats", function()
		it("takes nothing", function()
			expect(Schema.empty():check(nil)).toBe(true)
			expect(Schema.empty():check(1)).toBe(false)
			expect(Schema.empty():codec().kind).toBe("empty")
		end)

		it("sends 32 bit floats", function()
			expect(Schema.float32():check(0.5)).toBe(true)
			expect(Schema.float32():check(0 / 0)).toBe(false)
			expect(Schema.float32():codec().kind).toBe("f32")
		end)

		it("sends 16 bit floats", function()
			local Half = Schema.float16() :: any
			for _, value in { 0, 1, -2, 0.5, 65504, -65504, 2 ^ -14, 2 ^ -24, 1023 * 2 ^ -24 } do
				expect(Half:decode(Half:encode(value))).toBe(value)
			end
			expect(Half:codec().lower(1)).toBe(0x3C00)
			expect(math.abs(Half:decode(Half:encode(0.1)) - 0.1) < 0.0001).toBe(true)
			-- a fraction that rounds up into the next power of two
			expect(Half:decode(Half:encode(1.9999))).toBe(2)
			expect(Half:check(65505)).toBe(false)
			expect(Half:reconcile(1e6)).toBe(65504)
			expect(function()
				Half:codec().lift(0x7C00)
			end).toThrow("infinity")
		end)
	end)

	describe("set", function()
		it("checks and sends the keys", function()
			local Owned = Schema.set(Schema.string(1, 5), 0, 2) :: any
			expect(Owned:check({ sword = true, bow = true })).toBe(true)
			expect(reason(Owned, { sword = 1 })).toBe("sword: expected true, got 1")
			expect(Owned:check({ toolong = true })).toBe(false)
			expect(Owned:check({ a = true, b = true, c = true })).toBe(false)
			expect(Owned:decode(Owned:encode({ sword = true, bow = true }))).toEqual({ sword = true, bow = true })
			expect(Owned:reconcile({ sword = true, toolong = true, bow = false })).toEqual({ sword = true })
		end)
	end)

	describe("union", function()
		it("takes either and gives it back", function()
			local Id = Schema.union(Schema.int(0), Schema.string(1, 5)) :: any
			expect(Id:check(4)).toBe(true)
			expect(Id:check("a")).toBe(true)
			expect(reason(Id, true)).toBe(
				"expected an integer of at least 0 or a string of 1 to 5 bytes, got true"
			)
			expect(Id:decode(Id:encode(4))).toBe(4)
			expect(Id:decode(Id:encode("a"))).toBe("a")
			expect(Id:reconcile("abcdefgh")).toBe("abcde")
			expect(Id:reconcile(nil)).toBe(0)
		end)
	end)

	describe("unknown", function()
		local Anything = Schema.unknown() :: any

		it("sends any value", function()
			local value = {
				1, -300, 0.5, "two", true, false, math.huge, 2 ^ 60,
				nested = { [5] = "five", list = { {}, { 1 } } },
			}
			expect(Anything:decode(Anything:encode(value))).toEqual(value)
			expect(Anything:decode(Anything:encode(nil))).toBeNil()
			expect(buffer.tostring(Anything:decode(Anything:encode(buffer.fromstring("abc"))))).toBe("abc")
		end)

		it("sends the datatypes Lync has codecs for", function()
			for _, value in {
				engine.Vector2.new(1, 2),
				engine.Vector3.new(1, 2, 3),
				engine.Color3.new(1, 0.5, 0),
				engine.Enum.Material.Wood,
			} do
				expect(Anything:decode(Anything:encode(value))).toEqual(value)
			end
			local cframe = engine.CFrame.new(1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1)
			expect(Anything:decode(Anything:encode(cframe)).components).toEqual(cframe.components)
		end)

		it("says what does not fit", function()
			local loop: any = {}
			loop.self = loop
			expect(reason(Anything, loop)).toBe("cannot hold a table that contains itself")
			expect(reason(Anything, print)).toBe("cannot hold a value of type function")
			expect(reason(Anything, engine.Instance.new("Part"))).toBe("cannot hold a value of type Instance")
			expect(Schema.unknown(10):check(string.rep("a", 20))).toBe(false)
		end)

		it("refuses bytes that lie about their length", function()
			local lift = Anything:codec().lift
			for _, bytes in {
				{ 7, 255, 255, 255, 127 }, -- a buffer of 256 MB
				{ 6, 100, 1 }, -- a string longer than the bytes
				{ 8, 255, 127 }, -- a table with no pairs in it
				{ 200 }, -- no such type
				{ 0, 0 }, -- more than one value
				{},
			} do
				local packed = buffer.create(#bytes)
				for index, byte in bytes do
					buffer.writeu8(packed, index - 1, byte)
				end
				expect(function()
					lift(packed)
				end).toThrow("Schema.unknown got")
			end
		end)
	end)

	it("tells schemas apart", function()
		expect(Schema.is(Schema.int())).toBe(true)
		expect(Schema.is({})).toBe(false)
	end)
end)

return nil

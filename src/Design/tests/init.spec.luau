--!strict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Future = require("../../Future/src")
local Signal = require("../../Signal/src")
local Stream = require("../../Stream/src")
local Void = require("../../Void/src")
local Design = require("../src")

-- the instance a create stream makes, kept until `connection` is disconnected
local function made(stream: any): (any, any)
	local instance: any = nil
	local connection = stream:listen(function(value)
		instance = value
	end)
	return instance, connection
end

-- a clock moved by hand, with how many listen to it
local function manual_clock()
	local emits = {}
	local clock = Stream.new(function(emit, void)
		emits[emit] = true
		void:add(function()
			emits[emit] = nil
		end)
	end)
	local function tick(dt: number, times: number?)
		for _ = 1, times or 1 do
			for emit in table.clone(emits) do
				emit(dt)
			end
		end
	end
	local function listening(): number
		local count = 0
		for _ in emits do
			count += 1
		end
		return count
	end
	return clock, tick, listening
end

describe("props", function()
	it("sets properties, follows atoms and streams, and connects events", function()
		local hovered = Design.atom(false)
		local parent = roblox.new("Folder")
		local entered = 0

		local frame = roblox.new("Frame")
		local connection = Design(frame, {
			Name = "Panel",
			BackgroundTransparency = Design.computed(hovered, function(is_hovered)
				return if is_hovered then 0 else 0.5
			end),
			MouseEnter = function()
				entered += 1
				hovered:set(true)
			end,
			Parent = parent,
		})

		expect(frame.Name).toBe("Panel")
		expect(frame.BackgroundTransparency).toBe(0.5)
		expect(frame.Parent).toBe(parent)
		frame.MouseEnter.fire()
		expect(entered).toBe(1)
		expect(frame.BackgroundTransparency).toBe(0)

		connection:disconnect()
		hovered:set(false)
		frame.MouseEnter.fire()
		expect(frame.BackgroundTransparency).toBe(0)
		expect(entered).toBe(1)
	end)

	it("handles event, change, attribute, ref and cleanup keys", function()
		local log = {}
		local fired = Signal.new()
		local clicks = 0
		fired:connect(function()
			clicks += 1
		end)
		local size = Design.atom(nil :: any)
		local ref = Design.atom(nil :: any)
		local owner = Design.atom("ann")

		local button = roblox.new("TextButton")
		local connection = Design(button, {
			[Design.event "Activated"] = fired,
			[Design.change "Size"] = size,
			[Design.attribute "Owner"] = owner,
			[Design.ref] = ref,
			[Design.cleanup] = function()
				table.insert(log, "cleaned")
			end,
		})
		button.Activated.fire()
		expect(clicks).toBe(1)
		expect(size:get()).toBe("0,0")
		button.Size = "1,1"
		expect(size:get()).toBe("1,1")
		expect(button:GetAttribute("Owner")).toBe("ann")
		owner:set("bob")
		expect(button:GetAttribute("Owner")).toBe("bob")
		expect(ref:get()).toBe(button)

		connection:disconnect()
		expect(log).toEqual({ "cleaned" })
		button.Activated.fire()
		expect(clicks).toBe(1)
	end)

	it("adds tags, removes those that leave, and only its own when undone", function()
		local part = roblox.new("Part")
		part:AddTag("Mine")
		local tags = Design.atom({ "Lava", "Mine" })
		local connection = Design(part, { [Design.tags] = tags })
		expect(part:HasTag("Lava")).toBe(true)
		tags:set({ "Hazard" })
		expect(part:HasTag("Lava")).toBe(false)
		expect(part:HasTag("Hazard")).toBe(true)
		connection:disconnect()
		expect(part:HasTag("Hazard")).toBe(false)
		expect(part:HasTag("Mine")).toBe(true)
	end)

	it("follows a parent given as a stream or an ObjectValue", function()
		local first, second = roblox.new("Folder"), roblox.new("Folder")
		local parent = Design.atom(first)
		local frame = roblox.new("Frame")
		Design(frame, { Parent = parent })
		expect(frame.Parent).toBe(first)
		parent:set(second)
		expect(frame.Parent).toBe(second)

		local holder = roblox.new("ObjectValue")
		holder.Value = first
		local other = roblox.new("Frame")
		Design(other, { Parent = holder })
		expect(other.Parent).toBe(first)
	end)

	it("sets a property from a future once it resolves", function()
		local resolve: any = nil
		local future = Future.new(function(pass)
			resolve = pass
		end)
		local frame = roblox.new("Frame")
		Design(frame, { Name = future })
		expect(frame.Name).toBe("Frame")
		resolve("Loaded")
		expect(frame.Name).toBe("Loaded")
	end)

	it("errors on what it can't use", function()
		expect(function()
			Design(roblox.new("Frame"), { 5 })
		end).toThrow("a child must be")
		expect(function()
			Design(roblox.new("Frame"), { MouseEnter = 5 })
		end).toThrow("needs a function")
		expect(function()
			Design(roblox.new("Frame"), { [Design.event "Nope"] = function() end })
		end).toThrow("Frame has no event Nope")
	end)
end)

describe("create", function()
	it("makes an instance per listener with its defaults, and destroys it after", function()
		local parent = roblox.new("Folder")
		local label, connection = made(Design.create "TextLabel" {
			Text = "hello",
			Parent = parent,
		})
		expect(label.Text).toBe("hello")
		expect(label.Parent).toBe(parent)
		expect(label.BorderSizePixel).toBe(0)
		expect(label.BackgroundTransparency).toBe(1)
		connection:disconnect()
		expect(label.destroyed).toBe(true)
	end)

	it("makes children with their parent, and changes the defaults", function()
		Design.set_defaults("TextButton", { AutoButtonColor = false, BorderSizePixel = 3 })
		expect(Design.get_defaults("TextButton")).toEqual({ AutoButtonColor = false, BorderSizePixel = 3 })
		local frame, connection = made(Design.create("Frame", {
			Design.create "TextButton" { Name = "Ok" },
			{ Design.create "TextLabel" { Name = "Title" } },
			false,
		}))
		local ok = frame:FindFirstChild("Ok")
		expect(ok.BorderSizePixel).toBe(3)
		expect(frame:FindFirstChild("Title") ~= nil).toBe(true)
		connection:disconnect()
		expect(ok.destroyed).toBe(true)
		Design.set_defaults("TextButton", { AutoButtonColor = false, BorderSizePixel = 0 })
	end)

	it("makes an instance right away with make, tied to a void", function()
		local void = Void.new()
		local label = Design.make("TextLabel", { Text = Design.atom("now") }, void)
		expect(label.Text).toBe("now")
		void:clean()
		expect(label.destroyed).toBe(true)
	end)

	it("applies props to a child found by name while it is there", function()
		local frame = roblox.new("Frame")
		local title = roblox.new("TextLabel")
		title.Name = "Title"
		Design(frame, { Design.find "Title" { Text = "found" } })
		title.Parent = frame
		expect(title.Text).toBe("found")
	end)
end)

describe("actions", function()
	it("run after props and children, by priority, before Parent", function()
		local log = {}
		local parent = roblox.new("Folder")
		local frame = roblox.new("Frame")
		local connection = Design(frame, {
			function(instance)
				table.insert(log, `plain {instance.Name} {tostring(instance.Parent)}`)
			end,
			Design.action(function()
				table.insert(log, "first")
				return function()
					table.insert(log, "undone")
				end
			end, 10),
			Name = "Box",
			Parent = parent,
		})
		expect(log).toEqual({ "first", "plain Box nil" })
		expect(frame.Parent).toBe(parent)
		connection:disconnect()
		expect(log[3]).toBe("undone")
	end)
end)

describe("children", function()
	it("parents a stream of lists in order, and takes out what leaves", function()
		local a, b, c = roblox.new("Frame"), roblox.new("Frame"), roblox.new("Frame")
		local list = Design.atom({ a, b })
		local frame = roblox.new("Frame")
		local connection = Design(frame, { [Design.children] = list })
		expect(a.Parent).toBe(frame)
		expect(b.LayoutOrder).toBe(2)

		list:set({ c, a })
		expect(b.Parent).toBe(nil)
		expect(c.LayoutOrder).toBe(1)
		expect(a.LayoutOrder).toBe(2)

		connection:disconnect()
		expect(a.Parent).toBe(nil)
		expect(a.destroyed).toBe(false)
	end)

	it("shows a child on a condition, and destroys it when hidden", function()
		local open = Design.atom(false :: any)
		local frame = roblox.new("Frame")
		Design(frame, {
			Design.show(open, function()
				return Design.make("TextLabel", { Name = "Open" })
			end, function()
				return Design.make("TextLabel", { Name = "Closed" })
			end),
		})
		local closed = frame:FindFirstChild("Closed")
		expect(closed ~= nil).toBe(true)
		open:set(true)
		expect(closed.destroyed).toBe(true)
		local shown = frame:FindFirstChild("Open")
		expect(shown ~= nil).toBe(true)
		-- the same truthiness makes nothing again
		open:set(1)
		expect(frame:FindFirstChild("Open")).toBe(shown)
		expect(shown.destroyed).toBe(false)
	end)

	it("picks a child by value with switch, and replaces with single", function()
		local tab = Design.atom("shop")
		local frame = roblox.new("Frame")
		Design(frame, {
			Design.switch(tab, {
				shop = function()
					return Design.make("Frame", { Name = "Shop" })
				end,
			}, function()
				return Design.make("Frame", { Name = "Other" })
			end),
		})
		local shop = frame:FindFirstChild("Shop")
		tab:set("bag")
		expect(shop.destroyed).toBe(true)
		expect(frame:FindFirstChild("Other") ~= nil).toBe(true)

		local icon = Design.atom(1)
		local holder = roblox.new("Frame")
		Design(holder, {
			Design.single(Design.computed(icon, function(id)
				return Design.make("TextLabel", { Name = `Icon{id}` })
			end)),
		})
		local first = holder:FindFirstChild("Icon1")
		icon:set(2)
		expect(first.destroyed).toBe(true)
		expect(holder:FindFirstChild("Icon2") ~= nil).toBe(true)
	end)

	it("keeps a row per key while the list changes", function()
		local list = Design.atom({ { id = "a", name = "Ann" }, { id = "b", name = "Bob" } })
		local rows = 0
		local frame = roblox.new("Frame")
		local connection = Design(frame, {
			Design.keyed(list, function(person)
				return person.id
			end, function(person, index, void)
				rows += 1
				return Design.make("TextLabel", {
					Text = Design.computed(person, index, function(value, place)
						return `{place}. {value.name}`
					end),
				}, void)
			end),
		})
		local children = frame:GetChildren()
		local ann, bob = children[1], children[2]
		expect(ann.Text).toBe("1. Ann")

		list:set({ { id = "c", name = "Cid" }, { id = "b", name = "Bobby" }, { id = "a", name = "Ann" } })
		expect(rows).toBe(3)
		expect(bob.Text).toBe("2. Bobby")
		expect(ann.Text).toBe("3. Ann")
		expect(ann.LayoutOrder).toBe(3)

		list:set({ { id = "a", name = "Ann" } })
		expect(bob.destroyed).toBe(true)
		expect(ann.destroyed).toBe(false)

		Design(roblox.new("Frame"), {
			Design.keyed({ { id = 1 }, { id = 1 } }, function(item)
				return item.id
			end, function(_, _, void)
				return Design.make("Frame", {}, void)
			end),
		})
		expect(roblox.warnings[#roblox.warnings]).toBe("[Design] Design.keyed got the key 1 twice, only the first row is kept")

		connection:disconnect()
		expect(ann.destroyed).toBe(true)
	end)

	it("keeps a row per place with each", function()
		local slots = Design.atom({ "sword", "bow", "axe" })
		local frame = roblox.new("Frame")
		Design(frame, {
			Design.each(slots, function(slot, _, void)
				return Design.make("TextLabel", { Text = slot }, void)
			end),
		})
		local first = frame:GetChildren()[1]
		local last = frame:GetChildren()[3]
		slots:set({ "shield", "bow" })
		expect(first.Text).toBe("shield")
		expect(last.destroyed).toBe(true)
		expect(#frame:GetChildren()).toBe(2)
	end)
end)

describe("state", function()
	it("computes from atoms and plain values, and follows streams with dynamic", function()
		local first = Design.atom("Ann")
		local values = {}
		Design.computed(first, "Lee", function(a, b)
			return `{a} {b}`
		end):listen(function(value)
			table.insert(values, value)
		end)
		first:set("Bob")
		expect(values).toEqual({ "Ann Lee", "Bob Lee" })

		local constant = nil
		Design.computed(function()
			return 5
		end):listen(function(value)
			constant = value
		end)
		expect(constant).toBe(5)

		local inner = Design.atom(1)
		local pick = Design.atom(true)
		local last = nil
		Design.dynamic(pick, function(use_inner)
			return if use_inner then inner else 0
		end):listen(function(value)
			last = value
		end)
		inner:set(2)
		expect(last).toBe(2)
		pick:set(false)
		inner:set(3)
		expect(last).toBe(0)
	end)
end)

describe("effects and context", function()
	it("runs an effect on each change, cleaning what the last run started", function()
		local selected = Design.atom("a")
		local log = {}
		local connection = Design.effect(selected, function(value, void)
			table.insert(log, `start {value}`)
			void:add(function()
				table.insert(log, `stop {value}`)
			end)
		end)
		selected:set("b")
		connection:disconnect()
		selected:set("c")
		expect(log).toEqual({ "start a", "stop a", "start b", "stop b" })
	end)

	it("hands a value down while provide runs", function()
		local Theme = Design.context("dark")
		expect(Theme:get()).toBe("dark")
		local inner, outer = nil, nil
		local result = Theme:provide("light", function()
			outer = Theme:get()
			Theme:provide("blue", function()
				inner = Theme:get()
			end)
			return "built"
		end)
		expect(result).toBe("built")
		expect(outer).toBe("light")
		expect(inner).toBe("blue")
		expect(Theme:get()).toBe("dark")
		expect(function()
			Theme:provide("x", function()
				error("boom", 0)
			end)
		end).toThrow("boom")
		expect(Theme:get()).toBe("dark")
	end)
end)

describe("animation", function()
	it("springs toward the goal and rests there", function()
		local clock, tick, listening = manual_clock()
		local goal = Design.atom(0)
		local values = {}
		local connection = Design.spring(goal, 20, 1, clock):listen(function(value)
			table.insert(values, value)
		end)
		expect(values).toEqual({ 0 })
		expect(listening()).toBe(0)

		goal:set(100)
		expect(listening()).toBe(1)
		tick(1 / 60)
		local first = values[#values]
		expect(first > 0 and first < 100).toBe(true)
		tick(1 / 60, 120)
		expect(values[#values]).toBe(100)
		expect(listening()).toBe(0)
		for _, value in values do
			expect(value <= 100).toBe(true)
		end
		connection:disconnect()
	end)

	it("keeps its speed when the goal moves, and bounces below damping 1", function()
		local clock, tick = manual_clock()
		local goal = Design.atom(0)
		local last, highest = 0, 0
		Design.spring(goal, 20, 0.3, clock):listen(function(value)
			last = value
			highest = math.max(highest, value)
		end)
		goal:set(10)
		tick(1 / 60, 10)
		local moving = last
		goal:set(20)
		expect(last).toBe(moving)
		tick(1 / 60, 300)
		expect(highest > 20).toBe(true)
		expect(last).toBe(20)
	end)

	it("shares one spring between listeners", function()
		local clock, tick, listening = manual_clock()
		local goal = Design.atom(0)
		local spring = Design.spring(goal, 20, 1, clock)
		local a, b = 0, 0
		local first = spring:listen(function(value)
			a = value
		end)
		goal:set(50)
		tick(1 / 60)
		local second = spring:listen(function(value)
			b = value
		end)
		expect(b).toBe(a)
		tick(1 / 60)
		expect(b).toBe(a)
		first:disconnect()
		second:disconnect()
		expect(listening()).toBe(0)
	end)

	it("tweens from where it is to each new goal", function()
		local clock, tick, listening = manual_clock()
		local goal = Design.atom(0)
		local last = 0
		Design.tween(goal, 1, clock):listen(function(value)
			last = value
		end)
		goal:set(100)
		tick(1 / 30, 15)
		-- ease out: past half way at half the time
		expect(last > 50 and last < 100).toBe(true)
		local midway = last
		goal:set(0)
		tick(1 / 60)
		expect(last < midway).toBe(true)
		tick(1 / 30, 40)
		expect(last).toBe(0)
		expect(listening()).toBe(0)
	end)

	it("moves a property, and refuses what it can't move", function()
		local clock, tick = manual_clock()
		local goal = Design.atom(1)
		local frame = roblox.new("Frame")
		Design(frame, { BackgroundTransparency = Design.spring(goal, 30, 1, clock) })
		goal:set(0)
		tick(1 / 60, 120)
		expect(frame.BackgroundTransparency).toBe(0)
		expect(function()
			Design.spring(goal, -1)
		end).toThrow("needs a speed above 0")
		expect(function()
			Design.spring(Design.atom("text"), 20, 1, clock):listen(function() end)
		end).toThrow("can't move a string")
	end)
end)

describe("root", function()
	it("cleans everything given to its void", function()
		local frame = roblox.new("Frame")
		local hud = Design.root(function(void)
			void:add(Design(frame, { [Design.tags] = "Hud" }))
		end)
		expect(frame:HasTag("Hud")).toBe(true)
		hud:disconnect()
		expect(frame:HasTag("Hud")).toBe(false)
	end)
end)

return nil

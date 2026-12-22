--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Bootstrapper = require("../src")
local Lifecycle = require("../../Lifecycle/src")

-- the engine requires a ModuleScript: here it gives its Source, or calls it
local globals = _G :: any
globals.require = function(instance)
	local source = instance.Source
	return if type(source) == "function" then source() else source
end

local log = {}

local function module(name, source, parent)
	return roblox.new("ModuleScript", { Name = name, Source = source, Parent = parent })
end

-- a module that logs its init and its start
local function logged(name, fields)
	local self = fields or {}
	function self.init()
		table.insert(log, `init {name}`)
	end
	function self.start()
		table.insert(log, `start {name}`)
	end
	return self
end

local function folder()
	table.clear(log)
	table.clear(roblox.warnings)
	return roblox.new("Folder", { Name = "Services" })
end

local function has(text, part)
	return string.find(text, part, 1, true) ~= nil
end

describe("Bootstrapper", function()
	it("inits every module, then starts them all", function()
		local services = folder()
		module("A", logged("A"), services)
		module("B", logged("B"), services)

		Bootstrapper.new():add(services):start():await()
		expect(table.concat(log, ", ")).toBe("init A, init B, start A, start B")
	end)

	it("inits by dependencies, then priority, then order", function()
		local services = folder()
		local data = logged("Data")
		module("Shop", logged("Shop", { dependencies = { data, "Coins" }, priority = 100 }), services)
		module("Late", logged("Late"), services)
		module("Early", logged("Early", { priority = 5 }), services)
		module("Coins", logged("Coins"), services)
		module("Data", data, services)

		local boot = Bootstrapper.new():add(services)
		boot:start():await()
		expect(table.concat(boot:get_order(), " ")).toBe("Data Coins Shop Early Late")
	end)

	it("takes a Lifecycle with its priority", function()
		local services = folder()
		module("First", logged("First"), services)
		local second = Lifecycle.new(10):on_init(function()
			table.insert(log, "init Second")
		end)
		module("Second", second, services)
		Bootstrapper.new():add(services):start():await()
		expect(log[1]).toBe("init Second")
	end)

	it("goes through folders, but not inside a module", function()
		local services = folder()
		local inner = roblox.new("Folder", { Name = "Inner", Parent = services })
		local deep = module("Deep", logged("Deep"), inner)
		module("Private", logged("Private"), deep)
		module("Other", logged("Other"), services)

		local boot = Bootstrapper.new():add(services):add(deep):set_filter(function(instance)
			return instance.Name ~= "Other"
		end)
		boot:start():await()
		expect(table.concat(boot:get_order(), " ")).toBe("Deep")
		expect(boot:get("Deep").init ~= nil).toBe(true)
		expect(has(
			roblox.throws(function()
				boot:get("Private")
			end),
			"there is no module named"
		)).toBe(true)
	end)

	it("waits for an init that yields, and warns when it is slow", function()
		local services = folder()
		module("Slow", {
			init = function()
				task.wait(12)
				table.insert(log, "slow done")
			end,
		}, services)
		module("Next", logged("Next"), services)

		local future = Bootstrapper.new():add(services):start()
		expect(#log).toBe(0)
		roblox.advance(11)
		expect(#roblox.warnings).toBe(1)
		expect(has(roblox.warnings[1], "Services.Slow")).toBe(true)
		roblox.advance(2)
		expect(table.concat(log, ", ")).toBe("slow done, init Next, start Next")
		expect(future:get_status()).toBe("resolved")
	end)

	it("goes on without the modules that fail and the ones that depend on them", function()
		local services = folder()
		module("Broken", {
			init = function()
				error("no data")
			end,
		}, services)
		module("Needs", logged("Needs", { dependencies = { "Broken" } }), services)
		module("Unrequired", function()
			error("syntax")
		end, services)
		module("Fine", logged("Fine"), services)

		local err = roblox.rejection(Bootstrapper.new():add(services):start())
		expect(table.concat(log, ", ")).toBe("init Fine, start Fine")
		expect(has(err, "3 modules failed")).toBe(true)
		expect(has(err, "Services.Broken failed in init")).toBe(true)
		expect(has(err, "Services.Needs was left out, it depends on Services.Broken")).toBe(true)
		expect(has(err, "Services.Unrequired could not be required")).toBe(true)
		expect(#roblox.warnings).toBe(3)
	end)

	it("refuses a loop, naming the modules in it", function()
		local services = folder()
		module("A", logged("A", { dependencies = { "B" } }), services)
		module("B", logged("B", { dependencies = { "C" } }), services)
		module("C", logged("C", { dependencies = { "A" } }), services)
		expect(has(roblox.rejection(Bootstrapper.new():add(services):start()), "A -> B -> C -> A")).toBe(true)
		expect(#log).toBe(0)
	end)

	it("refuses a dependency that is not added", function()
		local services = folder()
		module("A", logged("A", { dependencies = { "Ghost" } }), services)
		local err = roblox.rejection(Bootstrapper.new():add(services):start())
		expect(has(err, 'depends on "Ghost", which is not added')).toBe(true)
	end)

	it("throws on misuse", function()
		local boot = Bootstrapper.new()
		expect(roblox.throws(function()
			boot:add("Services")
		end)).toBe("[Bootstrapper] add needs a ModuleScript or a folder of them, got string")
		boot:start():await()
		expect(roblox.throws(function()
			boot:start()
		end)).toBe("[Bootstrapper] a second start comes before start")
	end)
end)

return nil

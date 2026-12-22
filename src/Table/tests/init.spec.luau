--!strict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

require("./roblox")
local Table = require("../src")

describe("copying and comparing", function()
	it("copies shallow or deep", function()
		local data = { coins = 10, items = { "sword" } }

		local shallow = Table.copy(data)
		expect(shallow).toNotBe(data)
		expect(shallow.items).toBe(data.items)

		local deep = Table.copy(data, true)
		expect(deep.items).toNotBe(data.items)
		expect(deep).toEqual(data)
	end)

	it("copies a table that holds itself", function()
		local data: any = { name = "loop" }
		data.self = data
		data.list = { data }

		local copy = Table.copy(data, true)
		expect(copy).toNotBe(data)
		expect(copy.self).toBe(copy)
		expect(copy.list[1]).toBe(copy)
	end)

	it("keeps the metatable and leaves a copy unfrozen", function()
		local meta = {}
		local frozen = table.freeze(setmetatable({ a = 1 }, meta))
		local copy = Table.copy(frozen, true)
		expect(getmetatable(copy)).toBe(meta)
		expect(table.isfrozen(copy)).toBe(false)
	end)

	it("returns values that are not tables as they are", function()
		expect(Table.copy(5)).toBe(5)
		expect(Table.copy("a", true)).toBe("a")
	end)

	it("compares shallow or deep", function()
		expect(Table.equals({ a = 1, b = 2 }, { b = 2, a = 1 })).toBe(true)
		expect(Table.equals({ a = 1 }, { a = 1, b = 2 })).toBe(false)
		expect(Table.equals({ a = 1, b = 2 }, { a = 1 })).toBe(false)
		expect(Table.equals({ a = {} }, { a = {} })).toBe(false)
		expect(Table.equals({ a = { b = { 1 } } }, { a = { b = { 1 } } }, true)).toBe(true)
		expect(Table.equals({ a = { b = { 1 } } }, { a = { b = { 2 } } }, true)).toBe(false)
		expect(Table.equals(1, 1)).toBe(true)
		expect(Table.equals({}, 1)).toBe(false)
	end)

	it("compares tables that hold themselves", function()
		local a: any, b: any = { n = 1 }, { n = 1 }
		a.self, b.self = a, b
		expect(Table.equals(a, b, true)).toBe(true)
	end)

	it("freezes every table inside", function()
		local shared = { 1 }
		local config: any = table.freeze({ speeds = { walk = 16 }, shared = shared })
		config.speeds.loop = config.speeds

		expect(Table.deep_freeze(config)).toBe(config)
		expect(table.isfrozen(config.speeds)).toBe(true)
		expect(table.isfrozen(shared)).toBe(true)
		expect(function()
			config.speeds.walk = 20
		end).toThrow()
	end)
end)

describe("templates", function()
	it("reconciles data with a template, keeping its own keys", function()
		local template = { coins = 0, settings = { music = true, sfx = true }, items = {} }
		local saved = { coins = 50, settings = { music = false }, pet = "cat" }

		local result = Table.reconcile(saved, template)
		expect(result).toEqual({ coins = 50, settings = { music = false, sfx = true }, items = {}, pet = "cat" })

		expect(saved.settings).toEqual({ music = false })
		expect(result.items).toNotBe(template.items)
		expect(result.settings).toNotBe(saved.settings)
	end)

	it("keeps a value of another type when reconciling", function()
		expect(Table.reconcile({ coins = "a lot" }, { coins = 0 })).toEqual({ coins = "a lot" })
	end)

	it("syncs data to the exact shape of a template", function()
		local template = { kills = 0, deaths = 0, stats = { best = 0 } }
		local result = Table.sync({ kills = 10, deaths = "?", old = true, stats = { best = 3, worst = 1 } }, template)
		expect(result).toEqual({ kills = 10, deaths = 0, stats = { best = 3 } })
	end)

	it("refuses what is not a table", function()
		expect(function()
			Table.reconcile(5 :: any, {})
		end).toThrow("Table.reconcile needs a table, got number")
	end)
end)

describe("dictionaries", function()
	it("tells arrays from dictionaries", function()
		expect(Table.is_array({ "a", "b" })).toBe(true)
		expect(Table.is_array({})).toBe(true)
		local mixed: any = { "a" }
		mixed.name = "b"
		expect(Table.is_array(mixed)).toBe(false)
		expect(Table.is_array({ [1] = "a", [3] = "c" })).toBe(false)
		expect(Table.is_array({ [2] = "b" })).toBe(false)
	end)

	it("counts every key or the ones that match", function()
		local scores = { alice = 12, bob = 30, carl = 7 }
		expect(Table.count(scores)).toBe(3)
		expect(Table.count(scores, function(score)
			return score >= 10
		end)).toBe(2)
		expect(Table.is_empty({})).toBe(true)
		expect(Table.is_empty({ a = 1 })).toBe(false)
	end)

	it("gives keys, values and entries", function()
		local scores = { alice = 12, bob = 30 }
		expect(Table.sort(Table.keys(scores))).toEqual({ "alice", "bob" })
		expect(Table.sort(Table.values(scores))).toEqual({ 12, 30 })

		local ranking = Table.sort(Table.entries(scores), function(a, b)
			return a.value > b.value
		end)
		expect(ranking).toEqual({ { key = "bob", value = 30 }, { key = "alice", value = 12 } })
	end)

	it("maps values and keeps keys", function()
		expect(Table.map({ 1, 2, 3 }, function(value)
			return value * 2
		end)).toEqual({ 2, 4, 6 })
		expect(Table.map({ alice = 12 }, function(score, name)
			return `{name}: {score}`
		end)).toEqual({ alice = "alice: 12" })
	end)

	it("filters an array into an array and a dictionary into a dictionary", function()
		expect(Table.filter({ 5, 12, 30, 2 }, function(value)
			return value > 10
		end)).toEqual({ 12, 30 })
		expect(Table.filter({ alice = 12, carl = 7 }, function(score)
			return score > 10
		end)).toEqual({ alice = 12 })
		local mixed: any = { 5, 12 }
		mixed.name = "x"
		expect(Table.filter(mixed, function(value)
			return value ~= 5
		end)).toEqual({ [2] = 12, name = "x" })
	end)

	it("reduces, finds and checks values", function()
		local values = { 10, 20, 30 }
		expect(Table.reduce(values, function(sum, value)
			return sum + value
		end, 0)).toBe(60)

		local found, index = Table.find(values, function(value)
			return value > 15
		end)
		expect(found).toBe(20)
		expect(index).toBe(2)
		expect(Table.find(values, function(value)
			return value > 100
		end)).toBeNil()

		local function positive(value: number)
			return value > 0
		end
		expect(Table.every(values, positive)).toBe(true)
		expect(Table.every({ 1, -1 }, positive)).toBe(false)
		expect(Table.some({ -1, 1 }, positive)).toBe(true)
		expect(Table.some({ -1 }, positive)).toBe(false)
	end)

	it("merges tables, the later one winning", function()
		expect(Table.merge({ volume = 1, music = true }, { volume = 0.5 }, { sfx = false })).toEqual({
			volume = 0.5,
			music = true,
			sfx = false,
		})
	end)

	it("gives the difference with tables compared deeply", function()
		local before = { coins = 10, level = 2, items = { "sword" }, old = 1 }
		local after = { coins = 25, level = 2, items = { "sword" }, new = 1 }
		expect(Table.difference(after, before)).toEqual({ coins = 25, new = 1 })
	end)
end)

describe("arrays", function()
	it("extends, slices and reverses", function()
		expect(Table.extend({ 1, 2 }, { 3 }, { 4, 5 })).toEqual({ 1, 2, 3, 4, 5 })

		local letters = { "a", "b", "c", "d", "e" }
		expect(Table.slice(letters, 2, 3)).toEqual({ "b", "c" })
		expect(Table.slice(letters, -2)).toEqual({ "d", "e" })
		expect(Table.slice(letters, 1, -2)).toEqual({ "a", "b", "c", "d" })
		expect(Table.slice(letters, 4, 2)).toEqual({})
		expect(Table.slice(letters, 0, 100)).toEqual(letters)
		expect(Table.slice(letters)).toNotBe(letters)

		expect(Table.reverse({ 1, 5, 10 })).toEqual({ 10, 5, 1 })
	end)

	it("sorts a copy", function()
		local values = { 3, 1, 2 }
		expect(Table.sort(values)).toEqual({ 1, 2, 3 })
		expect(values).toEqual({ 3, 1, 2 })
		expect(Table.sort(values, function(a, b)
			return a > b
		end)).toEqual({ 3, 2, 1 })
	end)

	it("shuffles, samples and picks the same way with the same seed", function()
		local values = { 1, 2, 3, 4, 5, 6, 7, 8 }

		local shuffled = Table.shuffle(values, Random.new(42))
		expect(shuffled).toEqual(Table.shuffle(values, Random.new(42)))
		expect(Table.sort(shuffled)).toEqual(values)

		local sample = Table.sample(values, 3, Random.new(7))
		expect(#sample).toBe(3)
		expect(#Table.unique(sample)).toBe(3)
		expect(sample).toEqual(Table.sample(values, 3, Random.new(7)))

		expect(Table.sample(values, 0)).toEqual({})
		expect(#Table.sample(values, 100)).toBe(8)
		expect(Table.sample({}, 3)).toEqual({})

		expect(table.find(values, Table.choice(values))).toNotBeNil()
		expect(Table.choice({})).toBeNil()
	end)

	it("flattens to a depth", function()
		local nested = { 1, { 2, 3 }, { 4, { 5 } } }
		expect(Table.flatten(nested)).toEqual({ 1, 2, 3, 4, { 5 } })
		expect(Table.flatten(nested, math.huge)).toEqual({ 1, 2, 3, 4, 5 })
		expect(Table.flat_map({ 1, 2 }, function(value)
			return { value, value * 10 }
		end)).toEqual({ 1, 10, 2, 20 })
		expect(Table.flat_map({ 1, 2 }, function(value): any
			return if value == 1 then value else { value, value }
		end)).toEqual({ 1, 2, 2 })
	end)

	it("zips arrays as long as the shortest", function()
		expect(Table.zip({ "a", "b", "c" }, { 1, 2 })).toEqual({ { "a", 1 }, { "b", 2 } })
		expect(Table.zip()).toEqual({})
	end)

	it("makes sets, unique arrays and groups", function()
		expect(Table.to_set({ "a", "b", "a" })).toEqual({ a = true, b = true })
		expect(Table.unique({ "a", "b", "a", "c", "b" })).toEqual({ "a", "b", "c" })

		local players = { { name = "a", team = "red" }, { name = "b", team = "blue" }, { name = "c", team = "red" } }
		local teams = Table.group_by(players, function(player)
			return player.team
		end)
		expect(teams.red).toEqual({ players[1], players[3] })
		expect(teams.blue).toEqual({ players[2] })
	end)

	it("swap removes by index or value", function()
		local letters = { "a", "b", "c", "d" }
		expect(Table.swap_remove(letters, 2)).toBe("b")
		expect(letters).toEqual({ "a", "d", "c" })
		expect(Table.swap_remove(letters, 10)).toBeNil()

		expect(Table.swap_remove_value(letters, "a")).toBe(1)
		expect(letters).toEqual({ "c", "d" })
		expect(Table.swap_remove_value(letters, "z")).toBeNil()
	end)

	it("removes in place and keeps the order", function()
		local values = { 1, 2, 3, 4, 5, 6 }
		expect(Table.remove_if(values, function(value)
			return value % 2 == 0
		end)).toBe(3)
		expect(values).toEqual({ 1, 3, 5 })
	end)
end)

describe("weak tables", function()
	it("sets the mode", function()
		expect((getmetatable(Table.weaken({}, "keys")) :: any).__mode).toBe("k")
		expect((getmetatable(Table.weaken({}, "values")) :: any).__mode).toBe("v")
		expect((getmetatable(Table.weaken({}, "both")) :: any).__mode).toBe("kv")
	end)

	-- fill adds `count` keys and values nothing else holds. it is a function of
	-- its own, so that no local of the test keeps the last one alive.
	local function fill(add: (key: any, value: any) -> (), count: number)
		for _ = 1, count do
			add({}, {})
		end
	end

	-- size counts what is left in `t` after the garbage collector ran.
	local function size(t: any): number
		for _ = 1, 3 do
			(collectgarbage :: any)("collect")
		end
		local count = 0
		for _ in t do
			count += 1
		end
		return count
	end

	-- the modes must really let go of what they say, and only of that: a value
	-- held by a strong key would stay for the life of the server.
	it("lets the collector take what is weak", function()
		local keys, values, strong = Table.weak("keys"), Table.weak("values"), {}
		local index = 0
		fill(function(key, value)
			keys[key] = value
			index += 1
			values[index] = value
			strong[key] = value
		end, 5)
		expect(size(keys)).toBe(5)
		expect(size(values)).toBe(5)
		table.clear(strong)
		expect(size(keys)).toBe(0)
		expect(size(values)).toBe(0)
	end)

	-- the docs of Table.weak promise these two stay. a game relying on either
	-- leaving has a leak, so a change of Luau here must be seen.
	it("keeps strings, and values that hold their key", function()
		local names, loops = Table.weak("keys"), Table.weak("keys")
		fill(function(key)
			names.name = {}
			loops[key] = { owner = key }
		end, 5)
		expect(size(names)).toBe(1)
		expect(size(loops)).toBe(5)
	end)

	-- the constructors give the same objects as the others, with their content,
	-- and a wrong mode must name the function the game called.
	it("makes weak dictionaries and sets", function()
		local door = {}
		local names = Table.weak_dictionary("keys", { [door] = "front" })
		fill(function(key)
			names:set(key, "other")
		end, 5)
		expect(size(names)).toBe(1)
		expect(names:get(door)).toBe("front")
		expect(Table.kind(names)).toBe("dictionary")

		local seen = Table.weak_set({ door })
		fill(function(key)
			seen:add(key)
		end, 5)
		expect(size(seen)).toBe(1)
		expect(seen:has(door)).toBe(true)

		expect(function()
			Table.weak("nope" :: any)
		end).toThrow("Table.weak needs")
		expect(function()
			Table.weak_dictionary("nope" :: any)
		end).toThrow("Table.weak_dictionary needs")
	end)

	-- table.clone copies the metatable. a snapshot taken to hold the entries
	-- would empty itself, so only `copy` stays weak.
	it("gives strong tables, except for a copy", function()
		local names = Table.weak_dictionary("keys", { a = 1 } :: { [any]: any })
		expect(getmetatable(names:copy()._data :: any)).toNotBe(nil)
		for _, result in
			{ names:reconcile({ b = 1 }), names:sync({ b = 1 }), names:merge({ b = 1 }), Table.dictionary(names) }
		do
			expect(getmetatable(result._data :: any)).toBeNil()
		end
		expect(getmetatable(names:to_table() :: any)).toBeNil()

		local seen = Table.weak_set({ "a" })
		expect(getmetatable(seen:copy()._data :: any)).toNotBe(nil)
		expect(getmetatable(seen:union({ "b" })._data :: any)).toBeNil()
		expect(getmetatable(Table.set(seen)._data :: any)).toBeNil()
		expect(getmetatable(seen:to_table() :: any)).toBeNil()

		-- a metatable of the game is not ours to remove
		local meta = {}
		local own = Table.dictionary(setmetatable({ a = 1 }, meta) :: any)
		expect(getmetatable(own._data :: any)).toBe(meta)
	end)

	it("refuses a table with a metatable or an unknown mode", function()
		expect(function()
			Table.weaken(setmetatable({}, {}), "keys")
		end).toThrow("Table.weaken needs a table without a metatable")
		expect(function()
			Table.weaken({}, "nope" :: any)
		end).toThrow()
	end)
end)

describe("repr", function()
	it("writes values as Luau", function()
		expect(Table.repr("a\n\"b\"")).toBe("\"a\\n\\\"b\\\"\"")
		expect(Table.repr(1.5)).toBe("1.5")
		expect(Table.repr(math.huge)).toBe("math.huge")
		expect(Table.repr(0 / 0)).toBe("0/0")
		expect(Table.repr(true)).toBe("true")
		expect(Table.repr(nil)).toBe("nil")
		expect(Table.repr(print)).toBe("<function>")
		expect(Table.repr({})).toBe("{}")
	end)

	it("writes tables on one line or pretty", function()
		local value = { name = "Bob", stats = { 1, 2 } }
		expect(Table.repr(value, { pretty = false })).toBe("{ name = \"Bob\", stats = { 1, 2 } }")
		expect(Table.repr(value)).toBe("{\n    name = \"Bob\",\n    stats = {\n        1,\n        2\n    }\n}")
		expect(Table.repr({ a = { b = 1 } }, { indent = "\t" })).toBe("{\n\ta = {\n\t\tb = 1\n\t}\n}")
	end)

	it("sorts keys, numbers first, and brackets keys that are not names", function()
		local value = { b = 1, a = 2, [10] = 3, [2] = 4, ["two words"] = 5, ["end"] = 6 }
		expect(Table.repr(value, { pretty = false })).toBe(
			"{ [2] = 4, [10] = 3, a = 2, b = 1, [\"end\"] = 6, [\"two words\"] = 5 }"
		)
	end)

	it("writes an array with holes as a dictionary", function()
		expect(Table.repr({ [1] = "a", [3] = "c" }, { pretty = false })).toBe("{ [1] = \"a\", [3] = \"c\" }")
	end)

	it("stops at cycles and at the depth", function()
		local value: any = { name = "loop" }
		value.self = value
		expect(Table.repr(value, { pretty = false })).toBe("{ name = \"loop\", self = <cycle> }")

		local shared = { 1 }
		expect(Table.repr({ shared, shared }, { pretty = false })).toBe("{ { 1 }, { 1 } }")

		expect(Table.repr({ a = { b = { c = 1 } } }, { pretty = false, depth = 1 })).toBe("{ a = {...} }")
	end)

	it("ignores __tostring", function()
		local object = setmetatable({ id = 1 }, {
			__tostring = function(self: any)
				return Table.repr(self, { pretty = false })
			end,
		})
		expect(tostring(object)).toBe("{ id = 1 }")
	end)
end)

describe("Array", function()
	it("copies what it is made from and reads like a table", function()
		local source = { "a", "b" }
		local array = Table.array(source)
		array:push("c", "d")

		expect(source).toEqual({ "a", "b" })
		expect(array[1]).toBe("a")
		expect(#array).toBe(4)

		local seen = {}
		for index, value in array do
			seen[index] = value
		end
		expect(seen).toEqual({ "a", "b", "c", "d" })
		expect(#Table.array()).toBe(0)
	end)

	it("changes in place and chains", function()
		local array = Table.array({ 3, 1, 2 })
		expect(array:sort()).toBe(array)
		expect(array:to_table()).toEqual({ 1, 2, 3 })
		expect(array:reverse():to_table()).toEqual({ 3, 2, 1 })

		array:insert(1, 9):push(1)
		expect(array:to_table()).toEqual({ 9, 3, 2, 1, 1 })
		expect(array:remove_duplicates():to_table()).toEqual({ 9, 3, 2, 1 })
		expect(array:remove(1)).toBe(9)
		expect(array:remove(10)).toBeNil()
		expect(array:pop()).toBe(1)
		expect(array:remove_value(3)).toBe(true)
		expect(array:remove_value(3)).toBe(false)
		expect(array:to_table()).toEqual({ 2 })
		expect(array:clear():is_empty()).toBe(true)
		expect(array:pop()).toBeNil()
	end)

	it("removes by swap or by predicate", function()
		local array = Table.array({ "a", "b", "c", "d" })
		expect(array:swap_remove(2)).toBe("b")
		expect(array:to_table()).toEqual({ "a", "d", "c" })
		expect(array:remove_if(function(value)
			return value ~= "d"
		end)).toBe(2)
		expect(array:to_table()).toEqual({ "d" })
	end)

	it("reads values", function()
		local array = Table.array({ 10, 20, 30 })
		expect(array:first()).toBe(10)
		expect(array:last()).toBe(30)
		expect(array:index_of(20)).toBe(2)
		expect(array:has(30)).toBe(true)
		expect(array:has(40)).toBe(false)

		local value, index = array:find(function(item)
			return item > 15
		end)
		expect(value).toBe(20)
		expect(index).toBe(2)

		expect(array:every(function(item)
			return item > 0
		end)).toBe(true)
		expect(array:some(function(item)
			return item > 25
		end)).toBe(true)
		expect(array:count()).toBe(3)
		expect(array:count(function(item)
			return item >= 20
		end)).toBe(2)
		expect(array:reduce(function(sum, item)
			return sum + item
		end, 0)).toBe(60)
		expect(array:equals({ 10, 20, 30 })).toBe(true)

		local visited = {}
		array:for_each(function(item, at)
			visited[at] = item
		end)
		expect(visited).toEqual({ 10, 20, 30 })
	end)

	it("gives new arrays", function()
		local array = Table.array({ 1, 2, 3, 4 })

		local doubled = array:map(function(value)
			return value * 2
		end)
		expect(Table.kind(doubled)).toBe("array")
		expect(doubled:to_table()).toEqual({ 2, 4, 6, 8 })

		local even = array:filter(function(value)
			return value % 2 == 0
		end)
		expect(even:to_table()).toEqual({ 2, 4 })
		expect(array:slice(-2):to_table()).toEqual({ 3, 4 })
		expect(#array:sample(2, Random.new(1))).toBe(2)
		expect(array:has(array:choice() :: number)).toBe(true)

		local nested = Table.array({ { 1 } })
		local copy = nested:copy(true)
		expect(copy[1]).toNotBe(nested[1])
		expect(copy:equals(nested, true)).toBe(true)
		expect(getmetatable(array:to_table())).toBeNil()
		expect(array:to_table()).toNotBe(array)
	end)

	it("shuffles itself the same way with the same seed", function()
		local a = Table.array({ 1, 2, 3, 4, 5, 6 }):shuffle(Random.new(3))
		local b = Table.array({ 1, 2, 3, 4, 5, 6 }):shuffle(Random.new(3))
		expect(a:to_table()).toEqual(b:to_table())
		expect(a:copy():sort():to_table()).toEqual({ 1, 2, 3, 4, 5, 6 })
	end)

	it("turns into a set and prints", function()
		local set = Table.array({ "a", "b", "a" }):to_set()
		expect(Table.kind(set)).toBe("set")
		expect(#set).toBe(2)
		expect(tostring(Table.array({ 1, "a" }))).toBe("Array { 1, \"a\" }")
		expect(tostring(Table.array())).toBe("Array {}")
	end)
end)

describe("Dictionary", function()
	it("keeps keys apart from methods", function()
		local dictionary = Table.dictionary({ get = 1, count = 2 })
		expect(dictionary:get("get")).toBe(1)
		expect(dictionary:count()).toBe(2)
		expect(#dictionary).toBe(2)
	end)

	it("copies what it is made from, and sets, gets and removes", function()
		local source = { kills = 0 }
		local stats = Table.dictionary(source)
		stats:set("kills", 3):set("wins", 1)

		expect(source).toEqual({ kills = 0 })
		expect(stats:get("kills")).toBe(3)
		expect(stats:get("deaths", 0)).toBe(0)
		expect(stats:has("wins")).toBe(true)
		expect(stats:has_value(3)).toBe(true)
		expect(stats:has_value(99)).toBe(false)
		expect(stats:remove("wins")).toBe(1)
		expect(stats:has("wins")).toBe(false)
		expect(stats:set("kills", nil :: any):is_empty()).toBe(true)
		expect(Table.dictionary(stats :: any):is_empty()).toBe(true)
	end)

	it("goes through its keys with for", function()
		local stats = Table.dictionary({ a = 1, b = 2 })
		local seen = {}
		for key, value in stats do
			seen[key] = value
		end
		expect(seen).toEqual({ a = 1, b = 2 })

		local called = {}
		stats:for_each(function(value, key)
			called[key] = value
		end)
		expect(called).toEqual({ a = 1, b = 2 })
	end)

	it("reads and gives arrays", function()
		local scores = Table.dictionary({ alice = 12, bob = 30 })
		expect(scores:keys():sort():to_table()).toEqual({ "alice", "bob" })
		expect(scores:values():sort():to_table()).toEqual({ 12, 30 })

		local ranking = scores:entries():sort(function(a, b)
			return a.value > b.value
		end)
		expect(ranking[1].key).toBe("bob")

		local value, key = scores:find(function(score)
			return score > 20
		end)
		expect(value).toBe(30)
		expect(key).toBe("bob")
		expect(scores:every(function(score)
			return score > 10
		end)).toBe(true)
		expect(scores:some(function(score)
			return score > 100
		end)).toBe(false)
		expect(scores:count(function(score)
			return score > 20
		end)).toBe(1)
		expect(scores:reduce(function(sum, score)
			return sum + score
		end, 0)).toBe(42)
	end)

	it("gives new dictionaries", function()
		local scores = Table.dictionary({ alice = 12, carl = 7 })

		local doubled = scores:map(function(score)
			return score * 2
		end)
		expect(Table.kind(doubled)).toBe("dictionary")
		expect(doubled:to_table()).toEqual({ alice = 24, carl = 14 })
		expect(scores:filter(function(score)
			return score > 10
		end):to_table()).toEqual({ alice = 12 })
		expect(scores:merge({ carl = 8 }, Table.dictionary({ dana = 1 })):to_table()).toEqual({
			alice = 12,
			carl = 8,
			dana = 1,
		})
		expect(scores:to_table()).toEqual({ alice = 12, carl = 7 })
	end)

	it("reconciles, syncs, compares and diffs", function()
		local saved = Table.dictionary({ coins = 5, settings = { music = false }, old = true } :: any)
		local template = { coins = 0, settings = { music = true, sfx = true } }

		expect(saved:reconcile(template):to_table()).toEqual({
			coins = 5,
			settings = { music = false, sfx = true },
			old = true,
		})
		expect(saved:sync(Table.dictionary(template :: any)):to_table()).toEqual({
			coins = 5,
			settings = { music = false, sfx = true },
		})
		expect(saved:difference({ coins = 5, settings = { music = false } }):to_table()).toEqual({ old = true })
		expect(saved:equals(saved:copy(true), true)).toBe(true)
		expect(saved:equals({ coins = 5 })).toBe(false)

		local copy = saved:copy(true)
		expect(copy:get("settings")).toNotBe(saved:get("settings"))
	end)

	it("weakens, turns into a set and prints", function()
		local cache = Table.dictionary():weaken("keys")
		expect((getmetatable(cache._data) :: any).__mode).toBe("k")
		expect(#Table.dictionary({ a = 1, b = 1 }):to_set()).toBe(1)
		expect(tostring(Table.dictionary({ b = 2, a = 1 }))).toBe("Dictionary { a = 1, b = 2 }")
	end)
end)

describe("Set", function()
	it("holds values once each", function()
		local source = { "sword", "shield", "sword" }
		local owned = Table.set(source)
		expect(#owned).toBe(2)
		expect(owned:has("sword")).toBe(true)
		expect(owned:has("bow")).toBe(false)

		owned:add("bow", "sword")
		expect(owned:count()).toBe(3)
		expect(owned:remove("bow")).toBe(true)
		expect(owned:remove("bow")).toBe(false)
		expect(source).toEqual({ "sword", "shield", "sword" })
		expect(Table.set():is_empty()).toBe(true)
		expect(Table.set(owned)).toNotBe(owned)
		expect(Table.set(owned):equals(owned)).toBe(true)
	end)

	it("keeps values apart from methods", function()
		local words = Table.set({ "has", "add" })
		expect(words:has("has")).toBe(true)
		expect(words:has("count")).toBe(false)
	end)

	it("goes through its values with for", function()
		local seen = {}
		for value in Table.set({ "a", "b" }) do
			table.insert(seen, value)
		end
		table.sort(seen)
		expect(seen).toEqual({ "a", "b" })
	end)

	it("combines with other sets and arrays", function()
		local a = Table.set({ 1, 2, 3 })
		local b = Table.set({ 2, 3, 4 })

		expect(a:union(b):to_array():sort():to_table()).toEqual({ 1, 2, 3, 4 })
		expect(a:intersection({ 2, 3, 4 }):to_array():sort():to_table()).toEqual({ 2, 3 })
		expect(a:difference(b):to_array():to_table()).toEqual({ 1 })
		expect(Table.set({ 2, 3 }):is_subset_of(a)).toBe(true)
		expect(a:is_subset_of({ 1, 2 })).toBe(false)
		expect(a:equals({ 3, 2, 1 })).toBe(true)
		expect(a:equals({ 1, 2 })).toBe(false)
		expect(a:equals({ 1, 2, 4 })).toBe(false)
	end)

	it("checks, maps and filters", function()
		local numbers = Table.set({ 1, 2, 3, 4 })
		expect(numbers:every(function(value)
			return value > 0
		end)).toBe(true)
		expect(numbers:some(function(value)
			return value > 3
		end)).toBe(true)
		expect(numbers:count(function(value)
			return value % 2 == 0
		end)).toBe(2)

		local parity = numbers:map(function(value)
			return value % 2
		end)
		expect(Table.kind(parity)).toBe("set")
		expect(#parity).toBe(2)
		expect(numbers:filter(function(value)
			return value > 2
		end):equals({ 3, 4 })).toBe(true)

		local total = 0
		numbers:for_each(function(value)
			total += value
		end)
		expect(total).toBe(10)
	end)

	it("copies, weakens and prints in order", function()
		local set = Table.set({ "b", "a" })
		local copy = set:copy()
		copy:add("c")
		expect(set:has("c")).toBe(false)
		expect(set:clear():is_empty()).toBe(true)

		expect(Table.set({ "x" }):to_table()).toEqual({ x = true })
		expect((getmetatable(Table.set():weaken()._data) :: any).__mode).toBe("k")
		expect(tostring(Table.set({ "b", 2, "a", 1 } :: { any }))).toBe("Set { 1, 2, \"a\", \"b\" }")
	end)
end)

describe("kind", function()
	it("tells the objects apart from plain tables", function()
		expect(Table.kind(Table.array())).toBe("array")
		expect(Table.kind(Table.dictionary())).toBe("dictionary")
		expect(Table.kind(Table.set())).toBe("set")
		expect(Table.kind({})).toBeNil()
		expect(Table.kind(5)).toBeNil()
	end)
end)

return nil

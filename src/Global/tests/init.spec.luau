--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Global = require("../src")
local mock = require("../src/mock")
local role = require("../src/role")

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

-- servers that share one store, each with a role named "Events"
local function cluster(...: string)
	local store = mock.new()
	local map = store:GetHashMap("EveryGlobal")
	local roles = {}
	for _, server in { ... } do
		roles[server] = role.create({
			name = "Events",
			server = server,
			lease = 15,
			map = function()
				return map
			end,
		})
	end
	return roles, store, map
end

-- the servers that think they lead
local function leaders(roles): string
	local found = {}
	for server, each in roles do
		if each:is_leader() then
			table.insert(found, server)
		end
	end
	table.sort(found)
	return table.concat(found, " ")
end

describe("election", function()
	it("has one server lead and the others follow it", function()
		local roles = cluster("A", "B", "C")
		expect(leaders(roles)).toBe("A")
		expect(roles.A:get_term()).toBe(1)
		expect(roles.B:get_leader()).toBe("A")
		expect(roles.C:get_leader()).toBe("A")

		roblox.advance(60)
		expect(leaders(roles)).toBe("A")
		expect(roles.B:get_term()).toBe(1)
	end)

	it("runs what lead gives while leading, and cleans it after", function()
		local roles = cluster("A", "B")
		local calls, cleaned = {}, 0
		roles.A:lead(function(void, term)
			table.insert(calls, term)
			void:add(function()
				cleaned += 1
			end)
		end)
		expect(calls[1]).toBe(1)

		roles.A:step_down()
		expect(cleaned).toBe(1)
		expect(roles.A:is_leader()).toBe(false)

		roblox.advance(8)
		expect(leaders(roles)).toBe("B")
		expect(roles.B:get_term()).toBe(2)

		-- A reads the lease at its next poll
		roblox.advance(8)
		expect(roles.A:get_leader()).toBe("B")
	end)

	it("does not take back a role it stepped down from right away", function()
		local roles = cluster("A")
		roles.A:step_down()
		roblox.advance(8)
		expect(roles.A:is_leader()).toBe(false)
		roblox.advance(20)
		expect(roles.A:is_leader()).toBe(true)
		expect(roles.A:get_term()).toBe(2)
	end)

	it("replaces a leader that crashed once its lease ends", function()
		local roles = cluster("A", "B", "C")
		role.crash(roles.A)
		roles.A = nil

		roblox.advance(10)
		expect(leaders(roles)).toBe("")
		roblox.advance(15)
		local now = leaders(roles)
		expect(now == "B" or now == "C").toBe(true)
		expect(roles[now]:get_term()).toBe(2)
	end)

	it("stops leading on its own when it cannot renew", function()
		local roles, store = cluster("A", "B")
		local cleaned = false
		roles.A:lead(function(void)
			void:add(function()
				cleaned = true
			end)
		end)

		store:fail(1_000_000)
		roblox.advance(13)
		expect(roles.A:is_leader()).toBe(true)
		roblox.advance(2)
		expect(roles.A:is_leader()).toBe(false)
		expect(cleaned).toBe(true)

		store:fail(0)
		roblox.advance(20)
		expect(leaders(roles) ~= "").toBe(true)
		expect(roles.B:get_term()).toBe(2)
	end)

	it("tells who leads as it changes", function()
		local roles = cluster("A", "B")
		local seen = {}
		roles.B:observe(function(leader, is_local)
			table.insert(seen, `{leader}:{is_local}`)
		end)
		roles.A:step_down()
		roblox.advance(8)
		expect(table.concat(seen, " ")).toBe("A:false B:true")
	end)

	it("errors on a bad callback", function()
		local roles = cluster("A")
		expect(throws(function()
			roles.A:lead(5 :: any)
		end)).toBe("[Global] lead needs a function, got number")
	end)
end)

describe("data", function()
	it("passes the data to the next leader", function()
		local roles = cluster("A", "B")
		expect(result(roles.A:get_data())).toBe(nil)
		expect(roles.A:set_data({ next = 5 }):get_status()).toBe("resolved")

		roles.A:step_down()
		roblox.advance(8)
		expect(roles.B:is_leader()).toBe(true)
		expect(result(roles.B:get_data()).next).toBe(5)
	end)

	it("never lets an old leader write over a newer one", function()
		local roles, _, map = cluster("A")
		-- another server took the role while A was too slow to notice
		map:SetAsync("Events", { server = "B", term = 2, expires = roblox.now() + 15 }, 60)
		map:SetAsync("Events/data", { term = 2, value = "from B" }, 60)

		local future = roles.A:set_data("from A")
		expect(future:get_status()).toBe("rejected")
		expect(roles.A:is_leader()).toBe(false)
		expect(result(roles.A:get_data())).toBe("from B")
	end)

	it("errors when it does not lead or cannot store the value", function()
		local roles = cluster("A", "B")
		expect(throws(function()
			roles.B:set_data(1)
		end)).toBe("[Global] set_data needs this server to lead Events")
		expect(throws(function()
			roles.A:set_data({ callback = print })
		end)).toBe("[Global] set_data needs a value MemoryStore can hold: Can't convert to JSON: function")
		expect(throws(function()
			roles.A:set_data(string.rep("x", 40_000))
		end)).toBe("[Global] set_data needs a value MemoryStore can hold, this one takes 40002 bytes of 30000")
	end)
end)

describe("Global", function()
	local Events = Global.new("Events"):set_lease(10):build()

	it("leads alone in memory in Studio without MemoryStore access", function()
		expect(Events:is_leader()).toBe(true)
		expect(Events:get_leader()).toBe(Global.get_server_id())
		expect(Global.find("Events")).toBe(Events)
		expect(Global.find("Nothing")).toBe(nil)
		expect(roblox.warnings[1]).toBe("[Global] Studio has no MemoryStore access, roles and servers are kept in memory")
	end)

	it("lists the servers", function()
		roblox.set_players(3)
		roblox.advance(31)
		local list = result(Global.get_servers())
		expect(#list).toBe(1)
		expect(list[1].id).toBe(Global.get_server_id())
		expect(list[1].players).toBe(3)
		expect(list[1].max_players).toBe(20)
		expect(list[1].place_version).toBe(42)
		expect(list[1].is_local).toBe(true)
		expect(list[1].private).toBe(false)
	end)

	it("errors on bad settings", function()
		expect(throws(function()
			Global.new("Events"):build()
		end)).toBe('[Global] a role named "Events" is already built, use that one')
		expect(throws(function()
			Global.new("a/b")
		end)).toBe("[Global] Global.new needs a name of 1 to 100 characters without /, got a/b")
		expect(throws(function()
			Global.new("Other"):set_lease(2)
		end)).toBe("[Global] set_lease needs a number of seconds from 6 to 120, got 2")
		local draft = Global.new("Built")
		draft:build()
		expect(throws(function()
			draft:set_lease(10)
		end)).toBe("[Global] set_lease was called after build")
	end)

	it("hands the roles over and leaves the list when the server closes", function()
		roblox.close()
		expect(Events:is_leader()).toBe(false)
		expect(#result(Global.get_servers())).toBe(0)
	end)
end)

return nil

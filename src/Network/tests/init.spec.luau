--!nonstrict
local Lest = require("@lest")
local describe, it, expect, beforeEach = Lest.describe, Lest.it, Lest.expect, Lest.beforeEach

local roblox = require("./roblox")
local Lync = require("./lync")
local Network = require("../src")
local Schema = require("../../Schema/src")

local near = roblox.join(1, 0)
local far = roblox.join(2, 100)
Lync.player = near

local function remotes()
	return Network.define("Game", {
		Throw = {
			Start = Network.reliable():client(),
			Power = Network.reliable(Schema.int(5)):client(),
			Launched = Network.reliable(Schema.string(1, 10)):server(),
			Aim = Network.newest(Schema.number(), 20):timestamped():client(),
			Spark = Network.unreliable(Schema.number()):timestamped():server(),
		},
		Buy = Network.query(Schema.string(1, 10), Schema.int(0)):set_timeout(3):client(),
		Claim = Network.query():client(),
		View = Network.query(Schema.empty(), Schema.int(0)):server(),
	})
end

-- the same module, required by the server and by a client
roblox.set_server(true)
local before_start = pcall(function()
	Network.define("Early", { Ping = Network.reliable():server() }).Ping:fire_clients()
end)
-- define closes at start, so its errors are caught before
local function refusal(name, definitions)
	local _, err = pcall(Network.define, name, definitions)
	return err
end
local shared = Network.reliable():client()
Network.define("Shared", { First = shared })
local refusals = {
	name = refusal("", {}),
	definitions = refusal("Bad", 5),
	direction = refusal("Bad", { Shop = { Buy = Network.query() } }),
	value = refusal("Bad", { Shop = { Buy = 5 } }),
	key = refusal("Bad", { Shop = { Network.reliable():client() } }),
	twice = refusal("Bad", { ["A/B"] = Network.reliable():client(), A = { B = Network.reliable():client() } }),
	again = refusal("Bad", { Second = shared }),
}

local server = remotes()
roblox.set_server(false)
local client = remotes()

for _, name in { "Launched", "Spark" } do
	Lync.from_server(server.Throw[name]._definition)
end

local function on_server(callback)
	roblox.set_server(true)
	local ok, err = pcall(callback)
	roblox.set_server(false)
	if not ok then
		error(err, 0)
	end
end

-- sends a value as a client that skips the checks would
local function cheat(event, value)
	event._definition:fireServer(value)
	roblox.frame()
end

describe("Network", function()
	local started = Network.is_started()
	Network.start()

	beforeEach(function()
		roblox.set_server(false)
		roblox.set_studio(true)
		table.clear(roblox.warnings)
		table.clear(Lync.sent)
		Lync.fails_with = nil
	end)

	describe("define", function()
		it("starts once, and sends nothing before", function()
			expect(started).toBe(false)
			expect(Network.is_started()).toBe(true)
			expect(before_start).toBe(false)
			expect(Network.start).toThrow("already started")
			expect(function()
				Network.define("Late", {})
			end).toThrow("before Network.start")
		end)

		it("says what is wrong with a definition", function()
			expect(refusals.name).toContain("needs a name")
			expect(refusals.definitions).toContain("got a number")
			expect(refusals.direction).toContain('"Shop/Buy" has no direction')
			expect(refusals.value).toContain('"Shop/Buy" is not an event')
			expect(refusals.key).toContain("the key 1")
			expect(refusals.twice).toContain('"A/B" is defined twice')
			expect(refusals.again).toContain('already defined as "First"')
		end)

		it("gives each one its path and freezes the table", function()
			expect(client.Throw.Launched:get_id()).toBe("Throw/Launched")
			expect(client.Buy:get_id()).toBe("Buy")
			expect(client.View:get_id()).toBe("View")
			expect(client.Throw.Start:get_id()).toBe("Throw/Start")
			expect(table.isfrozen(client)).toBe(true)
			expect(table.isfrozen(client.Throw)).toBe(true)
		end)

		it("picks the lane of each event", function()
			expect(client.Throw.Start._definition.lane).toBe("reliable")
			expect(client.Throw.Spark._definition.lane).toBe("unreliable")
			expect(client.Throw.Aim._definition.lane).toBe("newest")
			expect(client.Throw.Aim._definition.hz).toBe(20)
		end)

		it("refuses what is not a schema, a rate or a timeout", function()
			expect(function()
				Network.reliable("string")
			end).toThrow("needs a schema")
			expect(function()
				Network.newest(Schema.int(), 0)
			end).toThrow("rate above 0")
			expect(function()
				Network.query():set_timeout(-1)
			end).toThrow("seconds above 0")
			expect(function()
				Network.query(nil, Schema.int())
			end).toThrow("Schema.empty()")
		end)

		it("gives the schemas back", function()
			expect(Schema.is(client.Throw.Power:get_schema())).toBe(true)
			expect(Schema.is(client.Throw.Launched:get_schema())).toBe(true)
			for _, query in { client.Buy, client.View } do
				local request, response = query:get_schemas()
				expect(Schema.is(request) and Schema.is(response)).toBe(true)
			end
		end)
	end)

	describe("ClientEvent", function()
		it("goes from a client to the listeners of the server", function()
			local got = {}
			local connection
			on_server(function()
				connection = server.Throw.Power:connect(function(player, value, sent)
					table.insert(got, { player = player.Name, value = value, sent = sent })
				end)
			end)

			client.Throw.Power:fire(7)
			expect(#got).toBe(0) -- it leaves with the frame
			roblox.frame()
			expect(got).toEqual({ { player = "Player1", value = 7 } })

			connection:disconnect()
			client.Throw.Power:fire(8)
			roblox.frame()
			expect(#got).toBe(1)
		end)

		it("carries no value without a schema", function()
			local count = 0
			on_server(function()
				server.Throw.Start:connect(function(_, value)
					expect(value).toBeNil()
					count += 1
				end)
			end)
			client.Throw.Start:fire()
			roblox.frame()
			expect(count).toBe(1)
			expect(function()
				client.Throw.Start:fire(5)
			end).toThrow("expected nothing")
		end)

		it("gives the time of the fire when timestamped", function()
			local time
			on_server(function()
				server.Throw.Aim:connect(function(_, _, sent)
					time = sent
				end)
			end)
			client.Throw.Aim:fire(0.5)
			roblox.frame()
			expect(time).toBe(123)
		end)

		it("errors on a value that does not fit, and drops one that arrives", function()
			local got = {}
			on_server(function()
				server.Throw.Power:connect(function(_, value)
					table.insert(got, value)
				end)
			end)

			expect(function()
				client.Throw.Power:fire(1)
			end).toThrow('"Throw/Power" cannot send this value, expected an integer of at least 5, got 1')

			cheat(client.Throw.Power, 1)
			expect(#got).toBe(0)
			expect(#roblox.warnings).toBe(1)
			expect(roblox.warnings[1]).toContain("Player1")

			-- a client could fill the output of a live server
			roblox.set_studio(false)
			cheat(client.Throw.Power, 1)
			expect(#roblox.warnings).toBe(1)
		end)

		it("drops what the predicate refuses", function()
			local got = {}
			on_server(function()
				server.Throw.Power:connect(function(_, value)
					table.insert(got, value)
				end)
				server.Throw.Power:set_predicate(function(player, value)
					return player == near and value < 10
				end)
			end)
			client.Throw.Power:fire(20)
			client.Throw.Power:fire(9)
			roblox.frame()
			expect(got).toEqual({ 9 })
		end)

		it("is only used from its side", function()
			expect(function()
				client.Throw.Power:connect(print)
			end).toThrow('connect of "Throw/Power" is for the server')
			expect(function()
				client.Throw.Power:set_predicate(print)
			end).toThrow("for the server")
			on_server(function()
				expect(function()
					server.Throw.Power:fire(7)
				end).toThrow("for the client")
				expect(function()
					server.Throw.Power:connect(5)
				end).toThrow("needs a function")
			end)
		end)
	end)

	describe("ServerEvent", function()
		local Launched = server.Throw.Launched

		it("goes from the server to the listeners of a client", function()
			local got = {}
			client.Throw.Launched:connect(function(value)
				table.insert(got, value)
			end)
			on_server(function()
				Launched:fire_client(near, "a")
				Launched:fire_client(near.UserId, "b")
				Launched:fire_client({ near, far }, "c")
				Launched:fire_client(far, "d")
				Launched:fire_clients("e")
				Launched:fire_clients_except(near, "f")
				Launched:fire_clients_except({ far }, "g")
			end)
			roblox.frame()
			expect(got).toEqual({ "a", "b", "c", "e", "g" })
		end)

		it("sends to who is in range or passes a predicate", function()
			on_server(function()
				Launched:fire_clients_in_range(roblox.Vector3.zero, 50, "a")
				Launched:fire_clients_in_range(roblox.Vector3.zero, 100, "b")
				Launched:fire_clients_where(function(player)
					return player == far
				end, "c")
			end)
			expect(Lync.sent[1].to).toEqual({ near })
			expect(#Lync.sent[2].to).toBe(2)
			expect(Lync.sent[3].to).toEqual({ far })
		end)

		it("sends to a group", function()
			on_server(function()
				local group = Network.group()
				group:add(far)
				Launched:fire_client(group, "a")
				expect(Lync.sent[1].to).toBe(group)
			end)
		end)

		it("skips a player who left, and refuses what is not a player", function()
			local gone = roblox.join(3, 0)
			roblox.leave(gone)
			on_server(function()
				Launched:fire_client(gone, "a")
				expect(#Lync.sent).toBe(0)
				Launched:fire_client({ gone, far }, "b")
				expect(Lync.sent[1].to).toEqual({ far })
				Launched:fire_clients_except(gone, "c")
				expect(Lync.sent[2].to).toBe(Lync.all)
				expect(function()
					Launched:fire_client("near", "a")
				end).toThrow("needs a Player")
			end)
		end)

		it("is only used from its side", function()
			expect(function()
				client.Throw.Launched:fire_clients("a")
			end).toThrow("for the server")
			on_server(function()
				expect(function()
					Launched:connect(print)
				end).toThrow("for the client")
			end)
		end)
	end)

	describe("ClientQuery", function()
		it("fails while nothing answers it", function()
			local future = client.Buy:call("axe")
			expect(future:get_status()).toBe("rejected")
			expect(future._error).toContain("on_invoke")
			expect(#roblox.warnings).toBe(1)
		end)

		it("gives the answer of the server", function()
			on_server(function()
				server.Buy:on_invoke(function(player, item)
					return #item + player.UserId
				end)
			end)
			expect(client.Buy:call("axe"):unwrap()).toBe(4)
			expect(client.Buy._definition.timeout).toBe(3)
		end)

		it("can answer nothing", function()
			on_server(function()
				server.Claim:on_invoke(function() end)
			end)
			expect(client.Claim:call():get_status()).toBe("resolved")
			expect(next(server.Claim._definition.reply.variants.passed.fields)).toBeNil()
		end)

		it("keeps the error of a handler on the server", function()
			on_server(function()
				server.Buy:on_invoke(function()
					error("secret")
				end)
			end)
			local future = client.Buy:call("axe")
			expect(future:get_status()).toBe("rejected")
			expect(string.find(future._error, "secret") == nil).toBe(true)
			expect(roblox.warnings[1]).toContain("secret")

			on_server(function()
				server.Buy:on_invoke(function()
					return -1
				end)
			end)
			expect(client.Buy:call("axe"):get_status()).toBe("rejected")
			expect(roblox.warnings[2]).toContain("does not fit")
		end)

		it("refuses a bad request and what the predicate refuses", function()
			local calls = 0
			on_server(function()
				server.Buy:on_invoke(function()
					calls += 1
					return 1
				end)
				server.Buy:set_predicate(function(_, item)
					return item ~= "bomb"
				end)
			end)
			expect(function()
				client.Buy:call("")
			end).toThrow("cannot send")
			expect(client.Buy:call("bomb")._error).toContain("refused")
			local _, answer = client.Buy._definition:request(5)
			expect(answer.status).toBe("refused")
			expect(calls).toBe(0)
			expect(client.Buy:call("axe"):unwrap()).toBe(1)
		end)

		it("fails when Lync gives no answer", function()
			Lync.fails_with = "timeout"
			expect(client.Buy:call("axe")._error).toContain("took too long")
		end)
	end)

	describe("ServerQuery", function()
		it("asks one client", function()
			client.View:on_invoke(function()
				return 42
			end)
			on_server(function()
				expect(server.View:call_client(near):unwrap()).toBe(42)
			end)
		end)

		it("does not trust the answer", function()
			client.View._definition.responder = function()
				return { status = "passed", value = -5 }
			end
			on_server(function()
				expect(server.View:call_client(near)._error).toContain("does not fit")
			end)
		end)

		it("fails when the player left", function()
			local gone = roblox.join(4, 0)
			roblox.leave(gone)
			on_server(function()
				expect(server.View:call_client(gone)._error).toContain("not in the server")
				Lync.fails_with = "leave"
				expect(server.View:call_client(near)._error).toContain("the player left")
			end)
		end)
	end)
end)

return nil

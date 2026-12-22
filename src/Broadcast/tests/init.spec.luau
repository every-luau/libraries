--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Schema = require("../../Schema/src")
local envelope = require("../src/envelope")
local mock = require("../src/mock")
local Broadcast = require("../src")

local Message = Schema.struct({
	text = Schema.string(1, 50),
	at = Schema.optional(Schema.vector3()),
})

local names = 0
local function unique(): string
	names += 1
	return `Topic{names}`
end

local function builder(name: string?)
	return Broadcast.new(name or unique()):set_schema(Message):set_mock(true)
end

-- what a future resolved with, or its status while it is not resolved
local function result(future: any): any
	if future:get_status() ~= "resolved" then
		return future:get_status()
	end
	return future:unwrap()
end

-- the message `callback` threw, without the position `error` puts in front
local function throws(callback: () -> ()): string?
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	local message = tostring(err)
	return string.match(message, "^[^\n]-:%d+: (.*)$") or message
end

-- publishes `value` on the topic of `broadcast` as another server would
local function from_other(broadcast, value)
	local bytes = Message:encode(value)
	local data = "OTHERSRV" .. buffer.tostring(roblox.base64_encode(bytes))
	mock.MessagingService:PublishAsync(`Broadcast_{broadcast:get_name()}`, data)
end

-- a schema whose bytes are `size` long and hold `refs`, to test what a real
-- Lync codec would give
local function fake_schema(size: number, refs: { any }?)
	return {
		check = function()
			return true, nil
		end,
		assert = function(_, value)
			return value
		end,
		encode = function()
			return buffer.create(size), refs
		end,
		decode = function()
			return {}
		end,
	}
end

describe("Broadcast.new", function()
	it("takes a name of 1 to 70 characters", function()
		expect(throws(function()
			Broadcast.new("")
		end)).toBe(`Broadcast.new takes a name of 1 to 70 characters, got ""`)
		expect(throws(function()
			Broadcast.new(string.rep("a", 71))
		end) ~= nil).toBe(true)
		expect(throws(function()
			Broadcast.new(5 :: any)
		end)).toBe("Broadcast.new takes a name of 1 to 70 characters, got a number")
	end)

	it("takes a schema first", function()
		expect(throws(function()
			Broadcast.new(unique()):set_schema({} :: any)
		end)).toBe("set_schema takes a schema made with Schema")
	end)

	it("builds a name once", function()
		local name = unique()
		builder(name):build()
		expect(throws(function()
			builder(name):build()
		end)).toBe(`the broadcast "{name}" is built already, build it once and share it`)
	end)

	it("refuses a setter once built", function()
		local draft = builder()
		local broadcast = draft:build()
		expect(Broadcast.is(broadcast)).toBe(true)
		expect(Broadcast.is({})).toBe(false)
		expect(throws(function()
			draft:set_echo(false)
		end) ~= nil).toBe(true)
	end)
end)

describe("publish and subscribe", function()
	it("gives each message to every callback, checked and frozen", function()
		local broadcast = builder():build()
		local got = {}
		broadcast:subscribe(function(message, info)
			table.insert(got, { message = message, info = info })
		end)

		local future = broadcast:publish({ text = "hello" })

		expect(result(future)).toBe(true)
		expect(#got).toBe(1)
		expect(got[1].message.text).toBe("hello")
		expect(got[1].info.is_local).toBe(true)
		expect(type(got[1].info.sent)).toBe("number")
		expect(table.isfrozen(got[1].message)).toBe(true)
	end)

	it("tells the messages of other servers apart", function()
		local broadcast = builder():build()
		local locals = {}
		broadcast:subscribe(function(message, info)
			table.insert(locals, info.is_local)
		end)

		from_other(broadcast, { text = "from far" })
		broadcast:publish({ text = "from here" })

		expect(locals[1]).toBe(false)
		expect(locals[2]).toBe(true)
		expect(envelope.tag ~= "OTHERSRV").toBe(true)
	end)

	it("skips its own messages without echo", function()
		local broadcast = builder():set_echo(false):build()
		local texts = {}
		broadcast:subscribe(function(message)
			table.insert(texts, message.text)
		end)

		broadcast:publish({ text = "mine" })
		from_other(broadcast, { text = "theirs" })

		expect(#texts).toBe(1)
		expect(texts[1]).toBe("theirs")
	end)

	it("subscribes once for every callback and unsubscribes after the last", function()
		local broadcast = builder():build()
		local topic = `Broadcast_{broadcast:get_name()}`
		expect(mock.count(topic)).toBe(0)
		expect(broadcast:is_subscribed()).toBe(false)

		local a = broadcast:subscribe(function() end)
		local b = broadcast:subscribe(function() end)
		expect(mock.count(topic)).toBe(1)
		expect(broadcast:is_subscribed()).toBe(true)

		a:disconnect()
		expect(mock.count(topic)).toBe(1)
		b:disconnect()
		expect(mock.count(topic)).toBe(0)
		expect(broadcast:is_subscribed()).toBe(false)
	end)

	it("calls a once callback for the next message only", function()
		local broadcast = builder():build()
		local count = 0
		broadcast:once(function()
			count += 1
		end)

		broadcast:publish({ text = "one" })
		broadcast:publish({ text = "two" })

		expect(count).toBe(1)
		expect(broadcast:is_subscribed()).toBe(false)
	end)

	it("waits for the next message", function()
		local broadcast = builder():build()
		local got = nil
		task.spawn(function()
			got = broadcast:wait()
		end)
		expect(got).toBe(nil)

		broadcast:publish({ text = "waited" })

		expect(got.text).toBe("waited")
	end)

	it("drops a message that does not fit, with a warning", function()
		local broadcast = builder():build()
		local count = 0
		broadcast:subscribe(function()
			count += 1
		end)
		local before = #roblox.warnings

		mock.MessagingService:PublishAsync(`Broadcast_{broadcast:get_name()}`, { text = "raw" })

		expect(count).toBe(0)
		expect(#roblox.warnings).toBe(before + 1)
		expect(string.find(roblox.warnings[#roblox.warnings], "dropped a message", 1, true) ~= nil).toBe(true)
	end)
end)

describe("publish", function()
	it("refuses a message that does not fit the schema", function()
		local broadcast = builder():build()
		local message = throws(function()
			broadcast:publish({ text = "" })
		end)
		expect(string.find(message, "does not fit the schema", 1, true) ~= nil).toBe(true)
	end)

	it("refuses a message too big for MessagingService", function()
		local broadcast = Broadcast.new(unique()):set_schema(fake_schema(800)):set_mock(true):build()
		expect(throws(function()
			broadcast:publish({})
		end)).toBe("publish got a message of 1076 bytes once packed, MessagingService takes 950 at most")
	end)

	it("refuses a message holding an instance", function()
		local broadcast = Broadcast.new(unique()):set_schema(fake_schema(4, { {} })):set_mock(true):build()
		expect(throws(function()
			broadcast:publish({})
		end)).toBe("publish got a message that holds an Instance, which another server cannot see")
	end)

	it("tries again when MessagingService fails", function()
		local broadcast = builder():build()
		mock.fail(2)
		local future = broadcast:publish({ text = "late" })
		expect(result(future)).toBe("pending")

		roblox.advance(1)
		expect(result(future)).toBe("pending")
		roblox.advance(2)
		expect(result(future)).toBe(true)
	end)

	it("gives false and the error after its attempts", function()
		local broadcast = builder():build()
		mock.fail(4)
		local future = broadcast:publish({ text = "lost" })
		roblox.advance(7)

		local sent, err = future:unwrap()
		expect(sent).toBe(false)
		expect(err).toBe("mock MessagingService: this request failed on purpose")
	end)
end)

describe("subscribe", function()
	it("tries again until MessagingService takes it", function()
		local broadcast = builder():build()
		local before = #roblox.warnings
		mock.fail(2)
		broadcast:subscribe(function() end)

		expect(broadcast:is_subscribed()).toBe(false)
		expect(#roblox.warnings).toBe(before + 1)
		roblox.advance(1)
		expect(broadcast:is_subscribed()).toBe(false)
		roblox.advance(2)
		expect(broadcast:is_subscribed()).toBe(true)
	end)

	it("takes a function", function()
		local broadcast = builder():build()
		expect(throws(function()
			broadcast:subscribe(5 :: any)
		end)).toBe("subscribe takes a function, got a number")
	end)
end)

return nil

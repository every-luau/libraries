--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Person = require("../src")

local users = 0
local function join()
	users += 1
	return roblox.join(users)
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

describe("Person.is and Person.check", function()
	it("takes a Player, a User or a whole number other than 0", function()
		local player = join()
		expect(Person.is(player)).toBe(true)
		expect(Person.is(player.User)).toBe(true)
		expect(Person.is(player.UserId)).toBe(true)
		expect(Person.is(-1)).toBe(true)

		expect(Person.is(0)).toBe(false)
		expect(Person.is(1.5)).toBe(false)
		expect(Person.is(math.huge)).toBe(false)
		expect(Person.is("1")).toBe(false)
		expect(Person.is({})).toBe(false)
		expect(Person.is(nil)).toBe(false)
	end)

	it("throws naming the function that got it wrong", function()
		expect(throws(function()
			Person.check("bob", "Shop.buy")
		end)).toBe("Shop.buy needs a Player, a User or a UserId, got string")
		expect(throws(function()
			Person.get_key(0 :: any)
		end)).toBe("Person.get_key needs a Player, a User or a UserId, got the number 0")
	end)

	it("blames the caller it is told to", function()
		local function inner(value)
			Person.check(value, "Shop.buy", 3)
		end
		local function buy(value)
			inner(value)
		end

		local line = debug.info(1, "l") + 2
		local ok, err = pcall(function()
			buy("bob")
		end)
		expect(ok).toBe(false)
		expect(string.match(tostring(err), ":(%d+):")).toBe(tostring(line))
	end)

	it("returns what it checked", function()
		local player = join()
		expect(Person.check(player)).toBe(player)
	end)
end)

describe("Person.get_key", function()
	it("is the UserId for every form of a player in the server", function()
		local player = join()
		local key = Person.get_key(player)

		expect(key).toBe(tostring(player.UserId))
		expect(Person.get_key(player.User)).toBe(key)
		expect(Person.get_key(player.UserId)).toBe(key)
		expect(Person.get_key(player.User.Id)).toBe(key)
	end)

	it("differs between players", function()
		expect(Person.get_key(join()) ~= Person.get_key(join())).toBe(true)
	end)

	it("does not change when a player joins or leaves", function()
		users += 1
		local user_id = users
		local before = Person.get_key(user_id)

		local player = roblox.join(user_id)
		expect(Person.get_key(user_id)).toBe(before)
		expect(Person.get_key(player)).toBe(before)

		roblox.leave(player)
		expect(Person.get_key(user_id)).toBe(before)
		expect(Person.get_key(player)).toBe(before)
	end)

	it("gives the User its own key when its player is not in the server", function()
		local user = roblox.new_user(roblox.domain_id(999_999))
		expect(Person.get_key(user)).toBe(user:ToString())
		expect(Person.get_key(999_999)).toBe("999999")
	end)

	it("takes the negative UserIds of Studio test players", function()
		local player = roblox.join(-1)
		expect(Person.get_key(player.UserId)).toBe("-1")
		expect(Person.is_same(player, -1)).toBe(true)
		roblox.leave(player)
	end)
end)

describe("Person.is_same", function()
	it("compares people, whatever their form", function()
		local player = join()
		local other = join()
		expect(Person.is_same(player, player.UserId)).toBe(true)
		expect(Person.is_same(player.User, player)).toBe(true)
		expect(Person.is_same(player.User, player.User)).toBe(true)
		expect(Person.is_same(player, other)).toBe(false)
		expect(Person.is_same(player.User, other.UserId)).toBe(false)
	end)

	it("throws on something else", function()
		expect(throws(function()
			Person.is_same(join(), nil :: any)
		end)).toBe("Person.is_same needs a Player, a User or a UserId, got nil")
	end)
end)

describe("Person.get_player, get_user, get_user_id and for_engine", function()
	it("finds the Player of a User or a number", function()
		local player = join()
		expect(Person.get_player(player)).toBe(player)
		expect(Person.get_player(player.User)).toBe(player)
		expect(Person.get_player(player.UserId)).toBe(player)
		expect(Person.get_player(999_998)).toBe(nil)
		expect(Person.is_in_server(player.User)).toBe(true)
		expect(Person.is_in_server(999_998)).toBe(false)
	end)

	it("does not find a player who left", function()
		local player = join()
		roblox.leave(player)
		expect(Person.get_player(player)).toBe(nil)
		expect(Person.get_player(player.UserId)).toBe(nil)
		expect(Person.is_in_server(player)).toBe(false)
	end)

	it("gives the User when it can", function()
		local player = join()
		expect(Person.get_user(player) == player.User).toBe(true)
		expect(Person.get_user(player.UserId) == player.User).toBe(true)
		expect(Person.get_user(999_997)).toBe(nil)

		local user = roblox.new_user(5)
		expect(Person.get_user(user)).toBe(user)
	end)

	it("gives the UserId when it can", function()
		local player = join()
		expect(Person.get_user_id(player)).toBe(player.UserId)
		expect(Person.get_user_id(player.User)).toBe(player.UserId)
		expect(Person.get_user_id(player.User.Id)).toBe(player.UserId)
		expect(Person.get_user_id(999_996)).toBe(999_996)
		expect(Person.get_user_id(roblox.new_user(roblox.domain_id(999_996)))).toBe(nil)

		roblox.leave(player)
		expect(Person.get_user_id(player)).toBe(player.UserId)
	end)

	it("gives the engine the User of a Player and the rest as it is", function()
		local player = join()
		expect(Person.for_engine(player) == player.User).toBe(true)
		expect(Person.for_engine(player.UserId)).toBe(player.UserId)
		local user = player.User
		expect(Person.for_engine(user)).toBe(user)
	end)
end)

describe("Person.is_local", function()
	it("is true for the local player in any form", function()
		local me = join()
		local other = join()
		roblox.set_local_player(me)

		local results = { Person.is_local(me), Person.is_local(me.UserId), Person.is_local(me.User), Person.is_local(other) }
		roblox.set_local_player(nil)

		expect(results[1]).toBe(true)
		expect(results[2]).toBe(true)
		expect(results[3]).toBe(true)
		expect(results[4]).toBe(false)
		expect(Person.is_local(me)).toBe(false)
	end)
end)

describe("Person.get_name", function()
	it("gives the Name of a player in the server without asking", function()
		local player = join()
		local before = roblox.name_calls()
		expect(Person.get_name(player.User):await()).toBe(player.Name)
		expect(roblox.name_calls()).toBe(before)
	end)

	it("gives the Name of a Player who left without asking", function()
		local player = join()
		roblox.leave(player)
		local before = roblox.name_calls()
		expect(Person.get_name(player):await()).toBe(player.Name)
		expect(roblox.name_calls()).toBe(before)
	end)

	it("asks once for a user not in the server", function()
		roblox.add_user(500_000, "Builderman")
		local before = roblox.name_calls()

		expect(Person.get_name(500_000):await()).toBe("Builderman")
		expect(Person.get_name(500_000):await()).toBe("Builderman")
		expect(roblox.name_calls() - before).toBe(1)
	end)

	it("retries, then fails and asks again next time", function()
		roblox.add_user(500_001, "Stickmasterluke")
		roblox.fail_names(4)

		local ok, err = pcall(function()
			return Person.get_name(500_001):await()
		end)
		expect(ok).toBe(false)
		expect(tostring(err)).toBe("failed to get the name of user 500001: GetNameFromUserIdAsync failed")
		expect(Person.get_name(500_001):await()).toBe("Stickmasterluke")
	end)
end)

return nil

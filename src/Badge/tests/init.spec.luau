--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Badge = require("../src")

-- every test gets its own badge id, so caches never leak between tests
local ids = 1000
local function new_badge(info: { [string]: any }?)
	ids += 1
	roblox.add_badge(
		ids,
		info
			or {
				Name = "Welcome",
				Description = "joined the game",
				IconImageId = 42,
				IsEnabled = true,
				AwardCount = 1500,
				PastDayAwardCount = 30,
				Rarity = 0.35,
			}
	)
	return Badge.new(ids), ids
end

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

describe("Badge.new", function()
	it("gives the same badge for the same id", function()
		local badge, id = new_badge()
		expect(Badge.new(id)).toBe(badge)
		expect(badge:get_id()).toBe(id)
		expect(tostring(badge)).toBe(`Badge({id})`)
	end)

	it("throws on an id that is not a whole number above 0", function()
		expect(throws(function()
			Badge.new(0)
		end) ~= nil).toBe(true)
		expect(throws(function()
			Badge.new(1.5)
		end) ~= nil).toBe(true)
		expect(throws(function()
			Badge.new("12" :: any)
		end) ~= nil).toBe(true)
	end)

	it("tells badges apart from other values", function()
		local badge = new_badge()
		expect(Badge.is(badge)).toBe(true)
		expect(Badge.is({})).toBe(false)
		expect(Badge.is(nil)).toBe(false)
	end)
end)

describe("Badge:get_info", function()
	it("reads what Roblox says in snake case", function()
		local badge, id = new_badge()
		local info = badge:get_info():await()

		expect(info.id).toBe(id)
		expect(info.name).toBe("Welcome")
		expect(info.description).toBe("joined the game")
		expect(info.icon).toBe("rbxassetid://42")
		expect(info.icon_id).toBe(42)
		expect(info.enabled).toBe(true)
		expect(info.awarded).toBe(1500)
		expect(info.awarded_today).toBe(30)
		expect(info.rarity).toBe(0.35)
		expect(info.difficulty).toBe("Moderate")
		expect(table.isfrozen(info)).toBe(true)
	end)

	it("names the difficulty from the rarity", function()
		local function difficulty(rarity: number): string
			return new_badge({ Rarity = rarity }):get_info():await().difficulty
		end

		expect(difficulty(1)).toBe("Freebie")
		expect(difficulty(0.85)).toBe("Cake Walk")
		expect(difficulty(0.5)).toBe("Easy")
		expect(difficulty(0.15)).toBe("Challenging")
		expect(difficulty(0.07)).toBe("Hard")
		expect(difficulty(0.02)).toBe("Extreme")
		expect(difficulty(0.005)).toBe("Insane")
		expect(difficulty(0.0001)).toBe("Impossible")
	end)

	it("asks once while the info is fresh", function()
		local badge = new_badge()
		roblox.reset_calls()

		badge:get_info():await()
		badge:get_info():await()
		expect(roblox.calls.GetBadgeInfoAsync).toBe(1)
	end)

	it("retries, then fails with what Roblox said and asks again next time", function()
		local badge, id = new_badge()
		roblox.reset_calls()
		roblox.fail("GetBadgeInfoAsync", 4)

		local ok, err = pcall(function()
			return badge:get_info():await()
		end)
		expect(ok).toBe(false)
		expect(tostring(err)).toBe(`failed to get the info of badge {id}: GetBadgeInfoAsync failed`)
		expect(roblox.calls.GetBadgeInfoAsync).toBe(4)

		expect(badge:get_info():await().name).toBe("Welcome")
		expect(roblox.calls.GetBadgeInfoAsync).toBe(5)
	end)

	it("gets through a few failed attempts", function()
		local badge = new_badge()
		roblox.fail("GetBadgeInfoAsync", 2)
		expect(badge:get_info():await().name).toBe("Welcome")
	end)
end)

describe("Badge:is_owned", function()
	it("asks once for a player in the server", function()
		local badge, id = new_badge()
		local player = join()
		roblox.own(id, player.UserId)
		roblox.reset_calls()

		expect(badge:is_owned(player):await()).toBe(true)
		expect(badge:is_owned(player.UserId):await()).toBe(true)
		expect(roblox.calls.UserHasBadgeAsync).toBe(1)
	end)

	it("shares the answer between a Player, its User and its ids", function()
		local badge, id = new_badge()
		local player = join()
		roblox.own(id, player.UserId)
		roblox.reset_calls()

		expect(badge:is_owned(player.User):await()).toBe(true)
		expect(badge:is_owned(player):await()).toBe(true)
		expect(badge:is_owned(player.UserId):await()).toBe(true)
		expect(badge:is_owned(player.User.Id):await()).toBe(true)
		expect(roblox.calls.UserHasBadgeAsync).toBe(1)
	end)

	it("asks every time for a user not in the server", function()
		local badge, id = new_badge()
		roblox.own(id, 999_999)
		roblox.reset_calls()

		expect(badge:is_owned(999_999):await()).toBe(true)
		expect(badge:is_owned(999_999):await()).toBe(true)
		expect(roblox.calls.UserHasBadgeAsync).toBe(2)
	end)

	it("forgets a player who leaves", function()
		local badge, id = new_badge()
		local player = join()
		roblox.own(id, player.UserId)
		expect(badge:is_owned(player):await()).toBe(true)

		roblox.leave(player)
		roblox.disown(id, player.UserId)
		roblox.reset_calls()

		expect(badge:is_owned(player.UserId):await()).toBe(false)
		expect(roblox.calls.UserHasBadgeAsync).toBe(1)
	end)

	it("shares one request between calls made at once", function()
		local badge = new_badge()
		local player = join()
		roblox.reset_calls()

		roblox.hold()
		local first = badge:is_owned(player)
		local second = badge:is_owned(player)
		expect(second).toBe(first)
		roblox.release()

		expect(first:await()).toBe(false)
		expect(roblox.calls.UserHasBadgeAsync).toBe(1)
	end)

	it("fails after its retries", function()
		local badge, id = new_badge()
		local player = join()
		roblox.fail("UserHasBadgeAsync", 4)

		local ok, err = pcall(function()
			return badge:is_owned(player):await()
		end)
		expect(ok).toBe(false)
		expect(tostring(err)).toBe(`failed to check if {player.Name} owns badge {id}: UserHasBadgeAsync failed`)
	end)

	it("throws on something that is not a user", function()
		local badge = new_badge()
		expect(throws(function()
			badge:is_owned("bob" :: any)
		end)).toBe("Badge:is_owned needs a Player, a User or a UserId, got string")
	end)

	it("only works for the local player on a client", function()
		local badge, id = new_badge()
		local me = join()
		local other = join()
		roblox.own(id, me.UserId)
		roblox.set_local_player(me)
		roblox.set_server(false)

		local err = throws(function()
			badge:is_owned(other)
		end)
		local owned = badge:is_owned(me):await()

		roblox.set_server(true)
		roblox.set_local_player(nil)

		expect(err).toBe("Badge:is_owned on a client only works for the local player")
		expect(owned).toBe(true)
	end)
end)

describe("Badge:give", function()
	it("gives the badge once and remembers it", function()
		local badge, id = new_badge()
		local player = join()
		roblox.reset_calls()

		expect(badge:give(player):await()).toBe(true)
		expect(badge:give(player):await()).toBe(false)
		expect(roblox.calls.AwardBadgeAsync).toBe(1)
		expect(roblox.calls.UserHasBadgeAsync).toBe(1)
		expect(badge:is_owned(player):await()).toBe(true)
		expect(badge:get_award_date(player):await() ~= nil).toBe(true)
		expect(roblox.calls.GetUserBadgesAsync).toBe(0)

		local _ = id
	end)

	it("asks nothing to award a badge the player already owns", function()
		local badge, id = new_badge()
		local player = join()
		roblox.own(id, player.UserId)
		roblox.reset_calls()

		expect(badge:give(player):await()).toBe(false)
		expect(roblox.calls.AwardBadgeAsync).toBe(0)
	end)

	it("shares one give between calls made at once", function()
		local badge = new_badge()
		local player = join()
		roblox.reset_calls()

		roblox.hold()
		local first = badge:give(player)
		local second = badge:give(player)
		expect(second).toBe(first)
		roblox.release()

		expect(first:await()).toBe(true)
		expect(roblox.calls.AwardBadgeAsync).toBe(1)
	end)

	it("fails with what Roblox said", function()
		local badge, id = new_badge({ Name = "Off", IsEnabled = false })
		local player = join()

		local ok, err = pcall(function()
			return badge:give(player):await()
		end)
		expect(ok).toBe(false)
		expect(tostring(err)).toBe(`failed to give badge {id} to {player.Name}: badge {id} cannot be awarded`)
		expect(badge:is_owned(player):await()).toBe(false)
	end)

	it("fails when the ownership check fails", function()
		local badge = new_badge()
		local player = join()
		roblox.reset_calls()
		roblox.fail("UserHasBadgeAsync", 4)

		local ok = pcall(function()
			return badge:give(player):await()
		end)
		expect(ok).toBe(false)
		expect(roblox.calls.AwardBadgeAsync).toBe(0)
	end)

	it("only runs on the server, and only for a Player", function()
		local badge = new_badge()
		local player = join()

		expect(throws(function()
			badge:give(player.UserId :: any)
		end)).toBe("Badge:give needs a Player, got number")

		roblox.set_server(false)
		local err = throws(function()
			badge:give(player)
		end)
		roblox.set_server(true)
		expect(err).toBe("only the server can give a badge")
	end)
end)

describe("Badge:get_award_date", function()
	it("gives the date a user got the badge, or nil", function()
		local badge, id = new_badge()
		local player = join()
		local other = join()
		roblox.own(id, player.UserId, 1_700_000_000)

		expect(badge:get_award_date(player):await().UnixTimestamp).toBe(1_700_000_000)
		expect(badge:get_award_date(other):await()).toBe(nil)
	end)

	it("keeps the dates of players in the server", function()
		local badge, id = new_badge()
		local player = join()
		roblox.own(id, player.UserId)
		roblox.reset_calls()

		badge:get_award_date(player):await()
		badge:get_award_date(player):await()
		expect(badge:is_owned(player):await()).toBe(true)
		expect(roblox.calls.GetUserBadgesAsync).toBe(1)
		expect(roblox.calls.UserHasBadgeAsync).toBe(0)
	end)
end)

describe("Badge.get_owned", function()
	it("gives the owned badges of a list with their dates", function()
		local first, first_id = new_badge()
		local second = new_badge()
		local third, third_id = new_badge()
		local player = join()
		roblox.own(first_id, player.UserId, 1)
		roblox.own(third_id, player.UserId, 3)

		local owned = Badge.get_owned(player, { first, second, third, first }):await()
		expect(owned[first].UnixTimestamp).toBe(1)
		expect(owned[second]).toBe(nil)
		expect(owned[third].UnixTimestamp).toBe(3)
	end)

	it("asks only for badges it does not know yet", function()
		local first, first_id = new_badge()
		local second = new_badge()
		local player = join()
		roblox.own(first_id, player.UserId)

		Badge.get_owned(player, { first, second }):await()
		roblox.reset_calls()

		local owned = Badge.get_owned(player, { first, second }):await()
		expect(owned[first] ~= nil).toBe(true)
		expect(roblox.calls.GetUserBadgesAsync).toBe(0)
		expect(second:is_owned(player):await()).toBe(false)
		expect(roblox.calls.UserHasBadgeAsync).toBe(0)
	end)

	it("splits long lists in batches of 100", function()
		local list = {}
		for _ = 1, 250 do
			table.insert(list, (new_badge()))
		end
		local player = join()
		roblox.own(list[250]:get_id(), player.UserId)
		roblox.reset_calls()

		local owned = Badge.get_owned(player, list):await()
		expect(roblox.calls.GetUserBadgesAsync).toBe(3)
		expect(owned[list[250]] ~= nil).toBe(true)
	end)

	it("throws on a list with something that is not a badge", function()
		local player = join()
		expect(throws(function()
			Badge.get_owned(player, { new_badge(), 12 :: any })
		end)).toBe("Badge.get_owned needs a list of badges, item 2 is a number")
	end)
end)

return nil

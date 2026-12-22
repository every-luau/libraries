--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Players = roblox.Players

-- text stands for JSON: each encoded value is kept, and its text names it
local encoded = {}
roblox.service("HttpService", nil, {
	JSONEncode = function(_, value)
		local text = if type(value) == "string" then value else `json-{#encoded + 1}`
		table.insert(encoded, value)
		encoded[text] = value
		return text
	end,
	JSONDecode = function(_, text)
		assert(encoded[text] ~= nil, "not JSON")
		return encoded[text]
	end,
})

local invites = {}
local can_invite = true
local SocialService = roblox.service("SocialService", { GameInvitePromptClosed = roblox.signal() }, {
	CanSendGameInviteAsync = function()
		return can_invite
	end,
	PromptGameInvite = function(_, player, options)
		table.insert(invites, { player = player, options = options })
	end,
	PromptLinkSharingAsync = function(_, player, options)
		table.insert(invites, { player = player, options = options })
		return Enum.PromptLinkSharingResult.Success
	end,
})

-- who is friends with whom, by UserId, and what breaks
local friends = {}
local broken = {}
local requests = 0

local function befriend(a, b, value)
	friends[`{a.UserId}-{b.UserId}`] = value ~= false
	friends[`{b.UserId}-{a.UserId}`] = value ~= false
end

local player_methods = {
	GetFriendsInServerAsync = function(self)
		requests += 1
		if broken.server then
			error("no friends today", 0)
		end
		local list = {}
		for _, other in Players:GetPlayers() do
			if friends[`{self.UserId}-{other.UserId}`] then
				table.insert(list, other)
			end
		end
		return list
	end,
	IsFriendsWithAsync = function(self, user)
		if broken.pair then
			error("no pairs today", 0)
		end
		return friends[`{self.UserId}-{user}`] == true
	end,
	GetFriendsInUniverseAsync = function()
		return { { User = 1, PlaceId = 5, GameId = "here" }, { User = 999, PlaceId = 6, GameId = "there" } }
	end,
	GetFriendsWhoPlayedAsync = function()
		return { 7, 8 }
	end,
	GetJoinData = function(self)
		return self.JoinData or {}
	end,
}

-- a player about to join, so a test can make friends before they do
local next_id = 0
local function join(name, friends_here, props)
	next_id += 1
	for _, friend in friends_here or {} do
		befriend({ UserId = next_id }, friend)
	end
	return roblox.join(name, props, player_methods)
end

local function leave_all()
	for _, player in Players:GetPlayers() do
		roblox.leave(player)
	end
	table.clear(broken)
end

-- pages of 2 friends, and the avatars that load
local all_friends = {
	{ Id = 101, Username = "a", DisplayName = "A" },
	{ Id = 102, Username = "b", DisplayName = "B" },
	{ Id = 103, Username = "c", DisplayName = "C" },
}
local list_requests = 0
Players.GetFriendsAsync = function(_, user)
	list_requests += 1
	local index = 1
	local pages = { IsFinished = false }
	function pages:GetCurrentPage()
		return if user == 404 then {} else { all_friends[index], all_friends[index + 1] }
	end
	function pages:AdvanceToNextPageAsync()
		index += 2
		self.IsFinished = index + 2 > #all_friends
	end
	pages.IsFinished = user == 404
	return pages
end
local avatars = { [101] = true, [102] = true, [103] = true }
Players.CreateHumanoidModelFromUserIdAsync = function(_, user)
	if not avatars[user] then
		error("deleted account", 0)
	end
	return roblox.new("Model", { Name = `avatar{user}` })
end

local Friend = require("../src")

describe("friends in the server", function()
	it("says when a friend joins, and who invited them", function()
		local ann = join("Ann")
		local bob = join("Bob")
		local log = {}
		local connection = Friend.joined:connect(function(friend, player, invited)
			table.insert(log, `{friend.Name} to {player.Name} {invited}`)
		end)

		join("Cat", { ann, bob }, { JoinData = { ReferredByPlayerId = bob.UserId } })
		join("Dan")
		table.sort(log)
		expect(table.concat(log, ", ")).toBe("Cat to Ann false, Cat to Bob true")
		connection:disconnect()
		leave_all()
	end)

	it("observes friends now and later, until they leave", function()
		local ann = join("Ann")
		local log = {}
		join("Bob", { ann })
		local connection = Friend.observe(ann, function(friend, void, invited)
			table.insert(log, `+{friend.Name} {invited}`)
			void:add(function()
				table.insert(log, `-{friend.Name}`)
			end)
		end)
		local cat = join("Cat", { ann }, { JoinData = { ReferredByPlayerId = ann.UserId } })
		roblox.leave(cat)
		connection:disconnect()
		join("Dan", { ann })
		expect(table.concat(log, ", ")).toBe("+Bob false, +Cat true, -Cat, -Bob")
		leave_all()
	end)

	it("counts friends, both ways", function()
		local ann = join("Ann")
		local counts = {}
		Friend.observe_count(ann, function(count)
			table.insert(counts, count)
		end)
		local bob = join("Bob", { ann })
		expect(#Friend.get_here(bob)).toBe(1)
		expect(Friend.get_here(bob)[1]).toBe(ann)
		roblox.leave(bob)
		expect(table.concat(counts, " ")).toBe("0 1 0")
		leave_all()
	end)

	it("finds players who become friends, and who stop", function()
		local ann = join("Ann")
		local bob = join("Bob")
		expect(#Friend.get_here(ann)).toBe(0)
		befriend(ann, bob)
		roblox.advance(61)
		expect(#Friend.get_here(ann)).toBe(1)
		befriend(ann, bob, false)
		expect(#Friend.refresh(ann):await()).toBe(0)
		expect(#Friend.get_here(bob)).toBe(0)
		leave_all()
	end)

	it("checks one by one when Roblox does not answer for the server", function()
		broken.server = true
		local ann = join("Ann")
		join("Bob", { ann })
		roblox.advance(30)
		expect(#Friend.get_here(ann)).toBe(1)
		leave_all()
	end)

	it("keeps what it knows when nothing answers", function()
		local ann = join("Ann")
		join("Bob", { ann })
		broken.server, broken.pair = true, true
		local future = Friend.refresh(ann)
		roblox.advance(60)
		expect(future:get_status()).toBe("rejected")
		expect(#Friend.get_here(ann)).toBe(1)
		leave_all()
	end)
end)

describe("friends anywhere", function()
	it("checks two people", function()
		local ann = join("Ann")
		friends[`{ann.UserId}-5000`] = true
		expect(Friend.are_friends(ann, 5000):await()).toBe(true)
		expect(Friend.are_friends(ann, 5001):await()).toBe(false)
		leave_all()
	end)

	it("lists the ones in the game and the ones who played", function()
		local ann = join("Ann")
		local list = Friend.get_in_game(ann):await()
		expect(#list).toBe(2)
		expect(list[2].server_id).toBe("there")
		expect(list[2].player).toBe(nil)
		expect(#Friend.get_played(ann):await()).toBe(2)
		leave_all()
	end)

	it("reads every page once, and picks without taking one twice", function()
		expect(#Friend.get_all(55):await()).toBe(3)
		local before = list_requests
		local picked = Friend.pick(55, 10):await()
		expect(list_requests).toBe(before)
		expect(#picked).toBe(3)
		expect(picked[1].user_id ~= picked[2].user_id and picked[2].user_id ~= picked[3].user_id).toBe(true)
		expect(#Friend.get_all(55):await()).toBe(3)
		roblox.advance(301)
		Friend.get_all(55):await()
		expect(list_requests).toBe(before + 1)
	end)

	it("makes the avatar of a friend, and tries another when one does not load", function()
		avatars[101], avatars[103] = nil, nil
		for _ = 1, 5 do
			local model, friend = Friend.create_random_character(56):await()
			expect(model.Name).toBe("avatar102")
			expect(friend.display_name).toBe("B")
		end
		avatars[102] = nil
		expect(string.find(roblox.rejection(Friend.create_random_character(56)), "deleted account", 1, true) ~= nil).toBe(true)
		avatars[101] = true
		expect(Friend.create_character(101):await().Name).toBe("avatar101")
		local model = Friend.create_random_character(404):await()
		expect(model).toBe(nil)
	end)
end)

describe("invites", function()
	it("opens the prompt with its options, and waits until it closes", function()
		table.clear(invites)
		local ann = join("Ann")
		local other = join("Bob")
		local future = Friend.invite():set_message("come"):set_data({ room = "castle" }):set_friend(77):prompt(ann)
		expect(invites[1].player).toBe(ann)
		expect(invites[1].options.PromptMessage).toBe("come")
		expect(invites[1].options.InviteUser).toBe(77)
		SocialService.GameInvitePromptClosed:Fire(other)
		expect(future:is_pending()).toBe(true)
		SocialService.GameInvitePromptClosed:Fire(ann)
		expect(future:await()).toBe(true)

		local cat = join("Cat", nil, { JoinData = { LaunchData = invites[1].options.LaunchData } })
		expect(Friend.get_invite_data(cat).room).toBe("castle")
		local liar = join("Liar", nil, { JoinData = { LaunchData = "{{{", ReferredByPlayerId = 0 } })
		expect(Friend.get_invite_data(liar)).toBe(nil)
		expect(Friend.get_inviter(liar)).toBe(nil)
		leave_all()
	end)

	it("says no when the player cannot invite, and stops waiting when they leave", function()
		local ann = join("Ann")
		can_invite = false
		expect(Friend.invite():prompt(ann):await()).toBe(false)
		can_invite = true
		local future = Friend.invite():prompt(ann)
		roblox.leave(ann)
		expect(future:is_pending()).toBe(false)
	end)

	it("shares a link", function()
		table.clear(invites)
		local ann = join("Ann")
		expect(Friend.invite():set_preview("Castle"):set_expiration(60):share(ann):await()).toBe("Success")
		expect(invites[1].options.PreviewTitle).toBe("Castle")
		expect(invites[1].options.ExpirationSeconds).toBe(60)
		leave_all()
	end)

	it("throws on misuse", function()
		expect(roblox.throws(function()
			Friend.invite():set_data(string.rep("x", 201))
		end)).toBe("[Friend] set_data got 201 characters, Roblox takes 200 at most")
		expect(roblox.throws(function()
			Friend.get_here(5)
		end)).toBe("[Friend] get_here needs a Player, got number")
	end)
end)

return nil

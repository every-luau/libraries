--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Gradient = require("../../Gradient/src")
local Chat = require("../src")

local Color3 = roblox.Color3
local TextChatService = roblox.TextChatService

local names = 0
local function unique(prefix: string): string
	names += 1
	return `{prefix}{names}`
end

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

-- the text of the last system message the client showed
local function last_shown(): string?
	local entry = roblox.shown[#roblox.shown]
	return if entry then entry.text else nil
end

-- how a command answers, in grey
local function reply(text: string): string
	return `<font color="#C8C8C8">{text}</font>`
end

-- what OnChatWindowAdded gives for a message of `player`
local function compose(player: any, channel: any?): any
	return TextChatService.OnChatWindowAdded(roblox.message(player, channel))
end

-- the TextChatCommand of `alias`
local function command_instance(alias: string): any
	local folder = TextChatService:FindFirstChild("EveryChatCommands")
	return folder and folder:FindFirstChild(alias)
end

-- `player` writes `message`, which starts with the alias of a command
local function write(player: any, message: string)
	local alias = string.match(message, "^/(%S+)")
	local source = roblox.new_instance("TextSource")
	source.UserId = player.UserId
	command_instance(alias).Triggered:Fire(source, message)
end

describe("Chat.tag", function()
	it("takes a name of 1 to 30 characters without a comma", function()
		expect(throws(function()
			Chat.tag("")
		end)).toContain("Chat.tag takes a name")
		expect(throws(function()
			Chat.tag("a,b")
		end)).toContain("without a comma")
		expect(throws(function()
			Chat.tag(string.rep("a", 31))
		end)).toContain("1 to 30 characters")
	end)

	it("builds a name once", function()
		local name = unique("Tag")
		Chat.tag(name):build()
		expect(throws(function()
			Chat.tag(name):build()
		end)).toContain("is built already")
	end)

	it("refuses a setter once built", function()
		local builder = Chat.tag(unique("Tag"))
		builder:build()
		expect(throws(function()
			builder:set_text("[X]")
		end)).toContain("set_text comes before build")
	end)

	it("checks what the setters take", function()
		local builder = Chat.tag(unique("Tag"))
		expect(throws(function()
			builder:set_color("red" :: any)
		end)).toContain("set_color takes a Color3, got a string")
		expect(throws(function()
			builder:set_gradient(5 :: any)
		end)).toContain("set_gradient takes a ColorSequence")
		expect(throws(function()
			builder:set_gradient("Nope" :: any)
		end)).toContain("no colors named Nope")
		expect(throws(function()
			builder:set_priority(0 / 0)
		end)).toContain("set_priority takes a number")
		expect(throws(function()
			builder:set_text("")
		end)).toContain("set_text takes a text of 1 to 100 bytes")
	end)

	it("gives and takes a tag through an attribute of the player", function()
		local player = roblox.join(unique("Player"))
		local first = Chat.tag(unique("B")):build()
		local second = Chat.tag(unique("A")):build()

		first:give(player)
		second:give(player)
		expect(first:has(player)).toBe(true)
		expect(player:GetAttribute("ChatTags")).toBe(`{second:get_name()},{first:get_name()}`)

		first:take(player)
		expect(first:has(player)).toBe(false)
		expect(player:GetAttribute("ChatTags")).toBe(second:get_name())

		second:take(player)
		expect(player:GetAttribute("ChatTags")).toBe(nil)
	end)

	it("takes a player, a UserId and nothing else", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.tag(unique("Tag")):build()
		made:give(player.UserId)
		expect(made:has(player)).toBe(true)
		expect(throws(function()
			made:give("bob" :: any)
		end)).toContain("give needs a Player, a User or a UserId")
	end)

	it("gives a tag to players in the server only", function()
		local player = roblox.join(unique("Player"))
		roblox.leave(player)
		local made = Chat.tag(unique("Tag")):build()
		expect(throws(function()
			made:give(player)
		end)).toContain("give needs a player in the server")
		expect(made:has(player)).toBe(false)
	end)

	it("gives and takes on the server only", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.tag(unique("Tag")):build()
		roblox.set_side("client")
		local message = throws(function()
			made:give(player)
		end)
		roblox.set_side("both")
		expect(message).toContain("give is for the server")
	end)

	it("runs its rule for the players here and the ones who join", function()
		local here = roblox.join("Here" .. unique(""))
		local other = roblox.join("Other" .. unique(""))
		local made = Chat.tag(unique("Tag"))
			:set_rule(function(player)
				return string.sub(player.Name, 1, 4) == "Here" or string.sub(player.Name, 1, 6) == "Joined"
			end)
			:build()
		expect(made:has(here)).toBe(true)
		expect(made:has(other)).toBe(false)

		local joined = roblox.join("Joined" .. unique(""))
		expect(made:has(joined)).toBe(true)
	end)

	it("runs the rules again on refresh", function()
		local player = roblox.join(unique("Player"))
		local allowed = false
		local made = Chat.tag(unique("Tag"))
			:set_rule(function(other)
				return allowed and other == player
			end)
			:build()
		expect(made:has(player)).toBe(false)

		allowed = true
		Chat.refresh(player)
		expect(made:has(player)).toBe(true)
	end)

	it("warns when a rule fails, and keeps the tag as it was", function()
		local player = roblox.join(unique("Player"))
		local name = unique("Tag")
		Chat.tag(name)
			:set_rule(function(other)
				if other == player then
					error("no group service")
				end
				return false
			end)
			:build()
		expect(roblox.warnings[#roblox.warnings]).toContain(`the rule of the tag "{name}" failed for {player.Name}`)
		expect(player:GetAttribute("ChatTags")).toBe(nil)
	end)

	it("shows the tags before the name, the highest priority first", function()
		local player = roblox.join(unique("Player"))
		local low = Chat.tag(unique("Low")):set_text("[Low]"):build()
		local high = Chat.tag(unique("High"))
			:set_text("[High]")
			:set_color(Color3.fromRGB(255, 0, 0))
			:set_name_color(Color3.fromRGB(0, 255, 0))
			:set_text_color(Color3.fromRGB(0, 0, 255))
			:set_priority(5)
			:build()
		low:give(player)
		high:give(player)

		local properties = compose(player)
		expect(properties.PrefixText).toBe(
			`<font color="#FF0000">[High]</font> [Low] <font color="#00FF00">{player.Name}</font>`
		)
		expect(properties.TextColor3).toEqual(Color3.fromRGB(0, 0, 255))
	end)

	it("escapes the text of a tag", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.tag(unique("Tag")):set_text("<3 & co"):build()
		made:give(player)
		expect(compose(player).PrefixText).toBe(`&lt;3 &amp; co {player.Name}`)
	end)

	it("leaves the message of a player without a tag as it is", function()
		local player = roblox.join(unique("Player"))
		expect(compose(player)).toBe(nil)
	end)

	it("paints the prefix with the gradient of a palette", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.tag(unique("Tag")):set_gradient("Gold"):set_priority(100):build()
		made:give(player)

		local prefix = compose(player).PrefixTextProperties
		local painted = prefix:FindFirstChildOfClass("UIGradient")
		expect(painted.Color).toBe(Gradient.colors("Gold"))
	end)

	it("makes a gradient of two colors", function()
		local player = roblox.join(unique("Player"))
		local from, to = Color3.fromRGB(255, 255, 255), Color3.fromRGB(0, 0, 0)
		local made = Chat.tag(unique("Tag")):set_gradient(from, to):set_priority(200):build()
		made:give(player)

		local keypoints = compose(player).PrefixTextProperties:FindFirstChildOfClass("UIGradient").Color.Keypoints
		expect(keypoints[1].Value).toEqual(from)
		expect(keypoints[2].Value).toEqual(to)
	end)
end)

describe("Chat.command", function()
	it("takes a name of letters, digits or _", function()
		expect(throws(function()
			Chat.command("/kick")
		end)).toContain("Chat.command takes a name")
		expect(throws(function()
			Chat.command("two words")
		end)).toContain("letters, digits or _")
	end)

	it("needs a callback", function()
		expect(throws(function()
			Chat.command(unique("cmd")):build()
		end)).toContain("build needs a callback")
	end)

	it("makes a TextChatCommand for its name and each alias", function()
		local name = unique("cmd")
		Chat.command(name)
			:set_aliases({ `{name}a`, `{name}B` })
			:set_callback(function() end)
			:build()
		expect(command_instance(name).PrimaryAlias).toBe(`/{name}`)
		expect(command_instance(`{name}a`).PrimaryAlias).toBe(`/{name}a`)
		expect(command_instance(`{name}b`).PrimaryAlias).toBe(`/{name}b`)
	end)

	it("refuses an alias another command has", function()
		local name = unique("cmd")
		Chat.command(name):set_callback(function() end):build()
		expect(throws(function()
			Chat.command(unique("cmd")):set_aliases({ name }):set_callback(function() end):build()
		end)).toContain(`/{name} is taken by another command`)
	end)

	it("frees its aliases once destroyed", function()
		local name = unique("cmd")
		local made = Chat.command(name):set_callback(function() end):build()
		made:destroy()
		expect(command_instance(name)).toBe(nil)
		Chat.command(name):set_callback(function() end):build()
		expect(command_instance(name)).toBeTruthy()
	end)

	it("checks the order of the arguments", function()
		expect(throws(function()
			Chat.command(unique("cmd")):add_arg("rest", "text"):add_arg("more", "string")
		end)).toContain("a text takes the rest of the message")
		expect(throws(function()
			Chat.command(unique("cmd")):add_arg("a", "string", true):add_arg("b", "string")
		end)).toContain("a required argument comes before the optional ones")
		expect(throws(function()
			Chat.command(unique("cmd")):add_arg("a", "vector" :: any)
		end)).toContain("add_arg takes a kind of")
	end)

	it("reads each kind of argument", function()
		local player = roblox.join(unique("Reader"))
		local name = unique("cmd")
		local got = nil
		Chat.command(name)
			:add_arg("word", "string")
			:add_arg("amount", "number")
			:add_arg("count", "integer")
			:add_arg("flag", "boolean")
			:add_arg("who", "player")
			:add_arg("rest", "text", true)
			:set_callback(function(_, args)
				got = args
				return nil
			end)
			:build()

		write(player, `/{name} hi 2.5 3 yes me the rest of it`)
		expect(got).toEqual({
			word = "hi",
			amount = 2.5,
			count = 3,
			flag = true,
			who = player,
			rest = "the rest of it",
		})
	end)

	it("leaves out the optional arguments not given", function()
		local player = roblox.join(unique("Player"))
		local name = unique("cmd")
		local got = nil
		Chat.command(name)
			:add_arg("amount", "integer")
			:add_arg("reason", "text", true)
			:set_callback(function(_, args)
				got = args
				return nil
			end)
			:build()

		write(player, `/{name} 4`)
		expect(got).toEqual({ amount = 4 })
	end)

	it("answers with what the callback returns", function()
		local player = roblox.join(unique("Player"))
		local name = unique("cmd")
		Chat.command(name)
			:set_callback(function(sender)
				return `hi <{sender.Name}>`
			end)
			:build()

		write(player, `/{name}`)
		expect(last_shown()).toBe(reply(`hi &lt;{player.Name}&gt;`))
		local sent = roblox.fired[#roblox.fired]
		expect(sent.to).toBe(player)
	end)

	it("tells how to use it when an argument is missing or wrong", function()
		local player = roblox.join(unique("Player"))
		local name = unique("cmd")
		local calls = 0
		Chat.command(name)
			:add_arg("target", "player")
			:add_arg("amount", "integer")
			:add_arg("reason", "text", true)
			:set_callback(function()
				calls += 1
				return nil
			end)
			:build()

		write(player, `/{name} me`)
		expect(last_shown()).toBe(reply(`missing amount, use /{name} &lt;target&gt; &lt;amount&gt; [reason]`))
		write(player, `/{name} me 1.5`)
		expect(last_shown()).toBe(reply(`amount takes a whole number, got &quot;1.5&quot;`))
		write(player, `/{name} nobody 1`)
		expect(last_shown()).toBe(reply(`no player is named &quot;nobody&quot;`))
		expect(calls).toBe(0)
	end)

	it("finds a player by the start of their name, and says when it is not one", function()
		local sender = roblox.join(unique("Sender"))
		local target = roblox.join("Zorglub", "Zed")
		roblox.join("Zorgon")
		local name = unique("cmd")
		local got = nil
		Chat.command(name)
			:add_arg("who", "player")
			:set_callback(function(_, args)
				got = args.who
				return nil
			end)
			:build()

		write(sender, `/{name} zed`)
		expect(got).toBe(target)
		write(sender, `/{name} zorgl`)
		expect(got).toBe(target)
		got = nil
		write(sender, `/{name} zorg`)
		expect(got).toBe(nil)
		expect(last_shown()).toBe(reply(`more than one player is named &quot;zorg&quot;`))
	end)

	it("refuses too many words", function()
		local player = roblox.join(unique("Player"))
		local name = unique("cmd")
		Chat.command(name):add_arg("a", "string"):set_callback(function() end):build()
		write(player, `/{name} one two`)
		expect(last_shown()).toBe(reply(`too many words, use /{name} &lt;a&gt;`))
	end)

	it("runs for the players its permission allows only", function()
		local allowed = roblox.join(unique("Admin"))
		local other = roblox.join(unique("Guest"))
		local name = unique("cmd")
		local calls = 0
		Chat.command(name)
			:set_permission(function(player)
				return player == allowed
			end)
			:set_callback(function()
				calls += 1
				return nil
			end)
			:build()

		write(other, `/{name}`)
		expect(calls).toBe(0)
		expect(last_shown()).toBe(reply(`you cannot use /{name}`))
		write(allowed, `/{name}`)
		expect(calls).toBe(1)
	end)

	it("warns and tells the player when the callback fails", function()
		local player = roblox.join(unique("Player"))
		local name = unique("cmd")
		Chat.command(name)
			:set_callback(function()
				error("oops")
			end)
			:build()

		write(player, `/{name}`)
		expect(last_shown()).toBe(reply(`/{name} failed`))
		expect(roblox.warnings[#roblox.warnings]).toContain(`the command /{name} failed for {player.Name}`)
	end)

	it("is built on the server only", function()
		roblox.set_side("client")
		local message = throws(function()
			Chat.command(unique("cmd")):set_callback(function() end):build()
		end)
		roblox.set_side("both")
		expect(message).toContain("build is for the server")
	end)
end)

describe("Chat.channel", function()
	it("takes a name that does not start with RBX", function()
		expect(throws(function()
			Chat.channel("RBXMine")
		end)).toContain("not starting with RBX")
		expect(throws(function()
			Chat.channel("")
		end)).toContain("Chat.channel takes a name")
	end)

	it("makes a TextChannel in TextChatService", function()
		local name = unique("Channel")
		local made = Chat.channel(name):build()
		local instance = TextChatService:FindFirstChild("EveryChannels"):FindFirstChild(name)
		expect(instance.ClassName).toBe("TextChannel")
		expect(made:get_name()).toBe(name)
	end)

	it("adds and removes players", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.channel(unique("Channel")):build()
		expect(made:has(player)).toBe(false)

		expect(result(made:add(player))).toBe(true)
		expect(made:has(player)).toBe(true)
		expect(made:get_players()).toEqual({ player })

		made:remove(player)
		expect(made:has(player)).toBe(false)
		expect(made:get_players()).toEqual({})
	end)

	it("gives false for a player not in the server, or when Roblox fails", function()
		local made = Chat.channel(unique("Channel")):build()
		local gone = roblox.join(unique("Gone"))
		roblox.leave(gone)
		expect(result(made:add(gone))).toBe(false)

		local player = roblox.join(unique("Player"))
		roblox.fail_add(1)
		expect(result(made:add(player))).toBe(false)
		expect(result(made:add(player))).toBe(true)
	end)

	it("shows its prefix before the messages sent in it", function()
		local player = roblox.join(unique("Player"))
		local name = unique("Channel")
		Chat.channel(name):set_prefix("[Party]"):set_color(Color3.fromRGB(0, 0, 255)):build()
		local instance = TextChatService:FindFirstChild("EveryChannels"):FindFirstChild(name)

		local properties = compose(player, instance)
		expect(properties.PrefixText).toBe(`<font color="#0000FF">[Party]</font> {player.Name}`)
		expect(compose(player)).toBe(nil)
	end)

	it("sends the messages of this client to a channel", function()
		local input = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
		local made = Chat.channel(unique("Channel")):build()

		expect(made:focus()).toBe(true)
		expect(input.TargetTextChannel.Name).toBe(made:get_name())
		expect(Chat.focus()).toBe(true)
		expect(input.TargetTextChannel).toBe(roblox.general)
		expect(Chat.focus("Nowhere")).toBe(false)
		expect(input.TargetTextChannel).toBe(roblox.general)
	end)

	it("removes its TextChannel once destroyed, and its name is free again", function()
		local name = unique("Channel")
		local made = Chat.channel(name):build()
		made:destroy()
		expect(TextChatService:FindFirstChild("EveryChannels"):FindFirstChild(name)).toBe(nil)
		Chat.channel(name):build()
	end)

	it("adds players on the server only", function()
		local player = roblox.join(unique("Player"))
		local made = Chat.channel(unique("Channel")):build()
		roblox.set_side("client")
		local message = throws(function()
			made:add(player)
		end)
		roblox.set_side("both")
		expect(message).toContain("add is for the server")
	end)
end)

describe("Chat.system", function()
	it("takes a text of 1 to 1000 bytes", function()
		expect(throws(function()
			Chat.system("")
		end)).toContain("Chat.system takes a text of 1 to 1000 bytes, got 0 bytes")
		expect(throws(function()
			Chat.system(string.rep("a", 1001))
		end)).toContain("got 1001 bytes")
	end)

	it("sends a message to one player, shown in RBXSystem", function()
		local player = roblox.join(unique("Player"))
		Chat.system("a <b> & c"):send(player)

		expect(roblox.fired[#roblox.fired].to).toBe(player)
		local entry = roblox.shown[#roblox.shown]
		expect(entry.channel).toBe("RBXSystem")
		expect(entry.text).toBe("a &lt;b&gt; &amp; c")
	end)

	it("sends a message to a list of players, and skips who left", function()
		local first = roblox.join(unique("Player"))
		local second = roblox.join(unique("Player"))
		local gone = roblox.join(unique("Player"))
		roblox.leave(gone)
		local before = #roblox.fired
		Chat.system("hi"):send({ first, gone, second.UserId })

		expect(#roblox.fired - before).toBe(2)
		expect(roblox.fired[before + 1].to).toBe(first)
		expect(roblox.fired[before + 2].to).toBe(second)
	end)

	it("sends a message to every player of the server", function()
		Chat.system("hi all"):send()
		expect(roblox.fired[#roblox.fired].to).toBe("all")
	end)

	it("paints the prefix and the text", function()
		Chat.system("starts soon"):set_prefix("[Event]"):set_color(Color3.fromRGB(255, 0, 0)):send()
		expect(last_shown()).toBe(`<font color="#FF0000">[Event] starts soon</font>`)
	end)

	it("keeps rich text when asked", function()
		Chat.system("<b>bold</b>"):set_rich(true):send()
		expect(last_shown()).toBe("<b>bold</b>")
	end)

	it("shows a message in a channel", function()
		local made = Chat.channel(unique("Channel")):build()
		Chat.system("in the channel"):set_channel(made):send()
		expect(roblox.shown[#roblox.shown].channel).toBe(made:get_name())

		Chat.system("in general"):set_channel("RBXGeneral"):show()
		expect(roblox.shown[#roblox.shown].channel).toBe("RBXGeneral")
	end)

	it("warns when the channel is not there", function()
		local before = #roblox.shown
		Chat.system("lost"):set_channel("Nowhere"):show()
		expect(#roblox.shown).toBe(before)
		expect(roblox.warnings[#roblox.warnings]).toContain("there is no TextChannel named Nowhere")
	end)

	it("sends a message to every server", function()
		Chat.system("to every server"):set_prefix("[Global]"):send_global()
		roblox.advance(0)
		expect(roblox.fired[#roblox.fired].to).toBe("all")
		expect(last_shown()).toBe("[Global] to every server")
	end)

	it("sends from the server and shows on a client", function()
		roblox.set_side("client")
		local message = throws(function()
			Chat.system("hi"):send()
		end)
		roblox.set_side("server")
		local other = throws(function()
			Chat.system("hi"):show()
		end)
		roblox.set_side("both")
		expect(message).toContain("send is for the server")
		expect(other).toContain("show is for a client")
	end)
end)

describe("Chat.mute", function()
	-- the TextSource of `player` in a new channel
	local function source_of(player: any): any
		local made = Chat.channel(unique("Channel")):build()
		made:add(player)
		local instance = TextChatService:FindFirstChild("EveryChannels"):FindFirstChild(made:get_name())
		return instance:GetChildren()[1]
	end

	it("stops a player from sending, in their channels now and later", function()
		local player = roblox.join(unique("Player"))
		local before = source_of(player)

		Chat.mute(player)
		expect(Chat.is_muted(player)).toBe(true)
		expect(before.CanSend).toBe(false)
		local after = source_of(player)
		expect(after.CanSend).toBe(false)

		Chat.unmute(player)
		expect(Chat.is_muted(player)).toBe(false)
		expect(before.CanSend).toBe(true)
		expect(after.CanSend).toBe(true)
	end)

	it("unmutes after the time given", function()
		local player = roblox.join(unique("Player"))
		local source = source_of(player)
		Chat.mute(player, 10)
		roblox.advance(9)
		expect(Chat.is_muted(player)).toBe(true)
		roblox.advance(1)
		expect(Chat.is_muted(player)).toBe(false)
		expect(source.CanSend).toBe(true)
	end)

	it("keeps a newer mute when an older one ends", function()
		local player = roblox.join(unique("Player"))
		Chat.mute(player, 5)
		Chat.mute(player, 20)
		roblox.advance(10)
		expect(Chat.is_muted(player)).toBe(true)
		roblox.advance(10)
		expect(Chat.is_muted(player)).toBe(false)
	end)

	it("takes a time over 0 seconds", function()
		local player = roblox.join(unique("Player"))
		expect(throws(function()
			Chat.mute(player, 0)
		end)).toContain("Chat.mute takes a time over 0 seconds")
		expect(throws(function()
			Chat.mute("bob" :: any)
		end)).toContain("Chat.mute needs a Player, a User or a UserId")
	end)

	it("mutes on the server only", function()
		local player = roblox.join(unique("Player"))
		roblox.set_side("client")
		local message = throws(function()
			Chat.mute(player)
		end)
		roblox.set_side("both")
		expect(message).toContain("Chat.mute is for the server")
	end)
end)

return nil

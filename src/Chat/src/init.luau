--!strict
--[=[
	@class Chat

	Chat adds tags with gradients, commands, channels, system messages and mutes to the TextChatService chat

	everything is set up with a builder. tags and channels are built in a
	module both the server and the clients require: the server decides who has
	a tag and who is in a channel, and each client draws them. commands run on
	the server. a system message goes to one player, the server, or every
	server of the game

	```lua
	-- shared module
	local Chat = require(path.to.Chat)

	Chat.tag("VIP"):set_gradient("Gold"):set_priority(1):set_rule(owns_vip):build()
	Chat.tag("Admin"):set_color(Color3.fromRGB(255, 80, 80)):set_priority(2):set_rule(is_admin):build()
	local Party = Chat.channel("Party"):set_prefix("[Party]"):set_color(Color3.fromRGB(120, 200, 255)):build()

	-- server
	Chat.command("kick")
		:set_permission(is_admin)
		:add_arg("target", "player")
		:add_arg("reason", "text", true)
		:set_callback(function(player, args)
			args.target:Kick(args.reason or "kicked")
			return `kicked {args.target.DisplayName}`
		end)
		:build()

	Party:add(player)
	Chat.system("the event starts in 5 minutes!"):set_prefix("[Event]"):send_global()
	```

	:::info
	Chat sets `TextChatService.OnChatWindowAdded` on each client once a tag or a
	channel is built there: Roblox keeps one such callback for the game, so do
	not set it elsewhere. the server makes a RemoteEvent named `EveryChat` in
	ReplicatedStorage for system messages, and subscribes to a MessagingService
	topic for the messages of [ChatMessage:send_global], in memory in Studio
	:::
]=]

const RunService = game:GetService("RunService")

const channel = require("@self/channel")
const command = require("@self/command")
const mute = require("@self/mute")
const system = require("@self/system")
const tag = require("@self/tag")
const types = require("@self/types")

const Person = require(script.Parent.Person)

export type Person = types.Person
export type Palette = types.Palette
export type ArgKind = types.ArgKind
export type ChatTag = types.ChatTag
export type TagBuilder = types.TagBuilder
export type ChatCommand = types.ChatCommand
export type CommandBuilder = types.CommandBuilder
export type ChatChannel = types.ChatChannel
export type ChannelBuilder = types.ChannelBuilder
export type ChatMessage = types.ChatMessage

--[=[
	@within Chat
	@type Person Player | User | number

	a player, as [Person](https://every-luau.github.io/person) takes it
]=]

--[=[
	@within Chat
	@type ArgKind "string" | "text" | "number" | "integer" | "boolean" | "player"

	what an argument of a command reads, see [CommandBuilder:add_arg]
]=]

--[=[
	@within Chat
	@function tag
	@param name string -- 1 to 30 characters, without a comma
	@return TagBuilder
	@error "Chat.tag takes a name" -- the name is not one

	returns a builder for the tag `name`, shown as `[name]` before the name
	of the players who have it until [TagBuilder:set_text] changes it

	```lua
	Chat.tag("VIP")
		:set_gradient("Gold")
		:set_text_color(Color3.fromRGB(255, 240, 200))
		:set_rule(function(player)
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, VIP_PASS)
		end)
		:build()
	```
]=]
const function new_tag(name: string): TagBuilder
	return tag.new(name)
end

--[=[
	@within Chat
	@function command
	@param name string -- without the `/`
	@return CommandBuilder
	@error "Chat.command takes a name" -- the name is not letters, digits or _

	returns a builder for the command `/name`, for the server
]=]
const function new_command(name: string): CommandBuilder
	return command.new(name)
end

--[=[
	@within Chat
	@function channel
	@param name string -- 1 to 50 characters, not starting with RBX
	@return ChannelBuilder
	@error "Chat.channel takes a name" -- the name is not one

	returns a builder for the channel `name`, whose messages only its players
	see
]=]
const function new_channel(name: string): ChannelBuilder
	return channel.new(name)
end

--[=[
	@within Chat
	@function system
	@param text string -- 1 to 1000 bytes
	@return ChatMessage
	@error "Chat.system takes a text" -- the text is empty or too long

	returns a message from the game, to show on a client or send from the
	server. the text shows as it is, a `<` included, unless
	[ChatMessage:set_rich] is on

	```lua
	Chat.system("welcome!"):set_color(Color3.fromRGB(120, 255, 120)):send(player)
	```
]=]
const function new_system(value: string): ChatMessage
	return system.new(value)
end

--[=[
	@within Chat
	@function focus
	@param channel (string | ChatChannel)?
	@return boolean
	@client
	@error "focus is for a client" -- called on the server

	sends what this player writes to `channel`, a [ChatChannel] or the name of a
	TextChannel, or back to `RBXGeneral` without one. returns false when the
	channel is not there
]=]
const function focus(target: (string | ChatChannel)?): boolean
	if target == nil then
		return channel.focus("RBXGeneral")
	elseif type(target) == "string" then
		return channel.focus(target)
	end

	return (target :: ChatChannel):focus()
end

--[=[
	@within Chat
	@function refresh
	@param player Person
	@server
	@error "Chat.refresh is for the server" -- called on a client

	runs the rule of every tag again for `player`, after what the rules check
	changed, like a rank

	```lua
	promote(player)
	Chat.refresh(player)
	```
]=]
const function refresh(player: Person)
	if not RunService:IsServer() then
		error("Chat.refresh is for the server, which runs the rules of the tags", 2)
	end

	Person.check(player, "Chat.refresh", 2)
	const found = Person.get_player(player)

	if found then
		tag.refresh(found)
	end
end

--[=[
	@within Chat
	@function mute
	@param player Person
	@param seconds number? -- until [Chat.unmute] without
	@server
	@error "Chat.mute is for the server" -- called on a client

	stops `player` from sending messages in every channel for `seconds`. they
	still read the chat. a mute does not last after they leave

	```lua
	Chat.mute(player, 60)
	```
]=]
const function mute_player(player: Person, seconds: number?)
	mute.mute(player, seconds)
end

--[=[
	@within Chat
	@function unmute
	@param player Person
	@server
	@error "Chat.unmute is for the server" -- called on a client

	lets `player` send messages again
]=]
const function unmute(player: Person)
	mute.unmute(player)
end

--[=[
	@within Chat
	@function is_muted
	@param player Person
	@return boolean
	@server
	@error "Chat.is_muted is for the server" -- called on a client

	returns whether `player` is muted
]=]
const function is_muted(player: Person): boolean
	return mute.is_muted(player)
end

return table.freeze({
	tag = new_tag,
	command = new_command,
	channel = new_channel,
	system = new_system,
	focus = focus,
	refresh = refresh,
	mute = mute_player,
	unmute = unmute,
	is_muted = is_muted,
})

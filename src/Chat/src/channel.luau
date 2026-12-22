--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const TextChatService = game:GetService("TextChatService")

const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)

const lookup = require("./lookup")
const text = require("./text")
const types = require("./types")
const window = require("./window")

const FOLDER = "EveryChannels"
const MAX_NAME = 50

type ChannelBuilder = {
	_name: string,
	_look: window.ChannelLook,
	_built: boolean,
}

type ChannelSelf = {
	_name: string,
	_instance: TextChannel?,
	_destroyed: boolean,
}

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const ChannelClass = {}
ChannelClass.__index = ChannelClass

const built: { [string]: true } = {}

const function check_open(self: ChannelBuilder, said: string)
	if self._built then
		error(`{said} comes before build, the channel "{self._name}" is built already`, 3)
	end
end

const function check_server(said: string)
	if not RunService:IsServer() then
		error(`{said} is for the server, which adds and removes the players of a channel`, 3)
	end
end

const function instance_of(self: ChannelSelf): TextChannel?
	const instance = self._instance
	if instance and instance.Parent then
		return instance
	end

	const found = lookup.channel(self._name)
	self._instance = found

	return found
end

const function source_of(self: ChannelSelf, player: any): TextSource?
	const instance = instance_of(self)
	const user_id = Person.get_user_id(player)

	if instance == nil or user_id == nil then
		return nil
	end

	for _, child in instance:GetChildren() do
		if child:IsA("TextSource") and (child :: TextSource).UserId == user_id then
			return child :: TextSource
		end
	end

	return nil
end

const channel = {}

function channel.new(name: string): types.ChannelBuilder
	if not text.is_name(name, MAX_NAME) or string.sub(name, 1, 3) == "RBX" then
		error(`Chat.channel takes a name of 1 to {MAX_NAME} characters, without a comma and not starting with RBX, got {tostring(name)}`, 3)
	end

	return setmetatable({
		_name = name,
		_look = { prefix = nil, color = nil },
		_built = false,
	}, BuilderClass) :: any
end

function channel.focus(name: string): boolean
	if not RunService:IsClient() then
		error("focus is for a client, it picks where its messages go", 3)
	end

	const found = lookup.channel(name)
	const input = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")

	if found == nil or input == nil then
		return false
	end

	input.TargetTextChannel = found
	return true
end

--[=[
	@within ChatChannel
	@interface ChannelBuilder

	what [Chat.channel] returns. build the channel in a module both the server
	and the clients require, with the same settings
]=]

--[=[
	@within ChatChannel
	@category ChannelBuilder
	@method set_prefix
	@param prefix string
	@return ChannelBuilder

	what shows before the messages of the channel, like `"[Party]"`. none by
	default
]=]
function BuilderClass.set_prefix(self: ChannelBuilder, prefix: string): ChannelBuilder
	check_open(self, "set_prefix")

	if type(prefix) ~= "string" or #prefix == 0 or #prefix > 100 then
		error(`set_prefix takes a text of 1 to 100 bytes, got {tostring(prefix)}`, 2)
	end

	self._look.prefix = prefix
	return self
end

--[=[
	@within ChatChannel
	@category ChannelBuilder
	@method set_color
	@param color Color3
	@return ChannelBuilder

	the color of the prefix
]=]
function BuilderClass.set_color(self: ChannelBuilder, color: Color3): ChannelBuilder
	check_open(self, "set_color")

	if typeof(color) ~= "Color3" then
		error(`set_color takes a Color3, got a {typeof(color)}`, 2)
	end

	self._look.color = color
	return self
end

--[=[
	@within ChatChannel
	@category ChannelBuilder
	@method build
	@return ChatChannel
	@error "is built already" -- a channel with this name was built on this side before

	gives the channel. the server makes its TextChannel, a client shows its
	prefix
]=]
function BuilderClass.build(self: ChannelBuilder): types.ChatChannel
	check_open(self, "build")

	if built[self._name] then
		error(`the channel "{self._name}" is built already, build it once in a module and share it`, 2)
	end

	self._built = true
	built[self._name] = true

	local instance: TextChannel? = nil

	if RunService:IsServer() then
		const made = Instance.new("TextChannel")
		made.Name = self._name
		made.Parent = lookup.folder(FOLDER)

		instance = made
	end

	if RunService:IsClient() then
		window.add_channel(self._name, table.clone(self._look))
	end

	const made: ChannelSelf = { _name = self._name, _instance = instance, _destroyed = false }
	return setmetatable(made, ChannelClass) :: any
end

--[=[
	@class ChatChannel

	what [ChannelBuilder:build] gives: a TextChannel whose messages only its
	players see
]=]

--[=[
	@within ChatChannel
	@method get_name
	@return string

	returns the name of the channel, the name of its TextChannel
]=]
function ChannelClass.get_name(self: ChannelSelf): string
	return self._name
end

--[=[
	@within ChatChannel
	@method add
	@param player Person
	@return Future<boolean>
	@server
	@error "add is for the server" -- called on a client

	adds `player` to the channel. resolves with false when they cannot chat,
	or are not in the server. add a player again after they rejoin
]=]
function ChannelClass.add(self: ChannelSelf, player: Person.Person): types.Future<boolean>
	check_server("add")
	Person.check(player, "add", 2)

	return Future.new(function(pass: (boolean) -> ())
		const instance = instance_of(self)
		if instance == nil or not Person.is_in_server(player) then
			pass(false)
			return
		end

		const ok, source = pcall(instance.AddUserAsync, instance, Person.get_user_id(player) :: number)
		pass(ok and source ~= nil)
	end) :: any
end

--[=[
	@within ChatChannel
	@method remove
	@param player Person
	@server
	@error "remove is for the server" -- called on a client

	removes `player` from the channel
]=]
function ChannelClass.remove(self: ChannelSelf, player: Person.Person)
	check_server("remove")
	Person.check(player, "remove", 2)
	const source = source_of(self, player)

	if source then
		source:Destroy()
	end
end

--[=[
	@within ChatChannel
	@method has
	@param player Person
	@return boolean

	returns whether `player` is in the channel
]=]
function ChannelClass.has(self: ChannelSelf, player: Person.Person): boolean
	Person.check(player, "has", 2)
	return source_of(self, player) ~= nil
end

--[=[
	@within ChatChannel
	@method get_players
	@return { Player }

	returns the players in the channel who are in the server
]=]
function ChannelClass.get_players(self: ChannelSelf): { Player }
	const instance = instance_of(self)
	const found: { Player } = {}

	if instance == nil then
		return found
	end

	for _, child in instance:GetChildren() do
		if child:IsA("TextSource") then
			const player = Players:GetPlayerByUserId((child :: TextSource).UserId)
			if player then
				table.insert(found, player)
			end
		end
	end

	return found
end

--[=[
	@within ChatChannel
	@method focus
	@return boolean
	@client
	@error "focus is for a client" -- called on the server

	sends what this player writes to the channel, until [Chat.focus] picks
	another. returns false while the channel has not replicated yet

	```lua
	party_button.Activated:Connect(function()
		Party:focus()
	end)
	```
]=]
function ChannelClass.focus(self: ChannelSelf): boolean
	return channel.focus(self._name)
end

--[=[
	@within ChatChannel
	@method destroy

	removes the channel: the server removes its TextChannel, a client stops
	showing its prefix
]=]
function ChannelClass.destroy(self: ChannelSelf)
	if self._destroyed then
		return
	end

	self._destroyed = true
	built[self._name] = nil

	if RunService:IsClient() then
		window.remove_channel(self._name)
	end

	if RunService:IsServer() then
		const instance = instance_of(self)
		if instance then
			instance:Destroy()
		end
	end
end

return channel

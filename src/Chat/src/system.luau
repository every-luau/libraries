--!strict

const RunService = game:GetService("RunService")

const Broadcast = require(script.Parent.Parent.Broadcast)
const Person = require(script.Parent.Parent.Person)
const Schema = require(script.Parent.Parent.Schema)

const lookup = require("./lookup")
const remote = require("./remote")
const text = require("./text")
const types = require("./types")

const MAX_TEXT = 1000
const DEFAULT_CHANNEL = "RBXSystem"

const PAYLOAD = Schema.struct({
	text = Schema.string(1, MAX_TEXT),
	prefix = Schema.optional(Schema.string(1, 100)),
	color = Schema.optional(Schema.color3()),
	channel = Schema.optional(Schema.string(1, 50)),
	rich = Schema.boolean(),
})

type Payload = Schema.Infer<typeof(PAYLOAD)>

type MessageSelf = {
	_payload: Payload,
}

const MessageClass = {}
MessageClass.__index = MessageClass

const system = {}

const function render(payload: Payload): string
	const body = if payload.rich then payload.text else text.escape(payload.text)
	const prefix = payload.prefix

	if prefix == nil then
		return text.paint(body, payload.color)
	end

	const shown = if payload.rich then prefix else text.escape(prefix)
	return text.paint(`{shown} {body}`, payload.color)
end

function system.display(payload: Payload)
	const name = payload.channel or DEFAULT_CHANNEL
	const channel = lookup.channel(name)

	if channel == nil then
		warn(`Chat could not show a system message, there is no TextChannel named {name}`)
		return
	end

	channel:DisplaySystemMessage(render(payload))
end

function system.deliver(payload: Payload, players: { Player }?)
	const event = remote.server()

	if players == nil then
		event:FireAllClients(payload)
		return
	end

	for _, player in players do
		event:FireClient(player, payload)
	end
end

local global: Broadcast.Broadcast<Payload>? = nil
if RunService:IsServer() then
	const made: Broadcast.Broadcast<Payload> =
		Broadcast.new("EveryChat"):set_schema(PAYLOAD):set_mock(RunService:IsStudio()):build()
	made:subscribe(function(payload: Payload)
		system.deliver(payload)
	end)

	global = made
end

if RunService:IsClient() then
	remote.listen(function(payload: Payload)
		system.display(payload)
	end)
end

const function check_side(said: string, server: boolean)
	if server and not RunService:IsServer() then
		error(`{said} is for the server, a client shows a message with show`, 3)
	elseif not server and not RunService:IsClient() then
		error(`{said} is for a client, the server sends a message with send`, 3)
	end
end

function system.new(message: string): types.ChatMessage
	if type(message) ~= "string" or #message == 0 or #message > MAX_TEXT then
		error(`Chat.system takes a text of 1 to {MAX_TEXT} bytes, got {if type(message) == "string" then `{#message} bytes` else `a {typeof(message)}`}`, 3)
	end

	const self: MessageSelf = {
		_payload = { text = message, prefix = nil, color = nil, channel = nil, rich = false },
	}

	return setmetatable(self, MessageClass) :: any
end

--[=[
	@class ChatMessage

	what [Chat.system] returns: a message from the game, set up with the
	setters, then shown on a client, or sent by the server to players or to
	every server. sending it does not use it up, it can be sent again
]=]

--[=[
	@within ChatMessage
	@method set_prefix
	@param prefix string
	@return ChatMessage

	a prefix before the text, like `"[Server]"`
]=]
function MessageClass.set_prefix(self: MessageSelf, prefix: string): MessageSelf
	if type(prefix) ~= "string" or #prefix == 0 or #prefix > 100 then
		error(`set_prefix takes a text of 1 to 100 bytes, got {tostring(prefix)}`, 2)
	end

	self._payload.prefix = prefix
	return self
end

--[=[
	@within ChatMessage
	@method set_color
	@param color Color3
	@return ChatMessage

	the color of the message
]=]
function MessageClass.set_color(self: MessageSelf, color: Color3): MessageSelf
	if typeof(color) ~= "Color3" then
		error(`set_color takes a Color3, got a {typeof(color)}`, 2)
	end

	self._payload.color = color
	return self
end

--[=[
	@within ChatMessage
	@method set_channel
	@param channel string | ChatChannel
	@return ChatMessage

	the TextChannel the message shows in, `RBXSystem` by default, like a
	[ChatChannel] so only its players see it
]=]
function MessageClass.set_channel(self: MessageSelf, channel: string | types.ChatChannel): MessageSelf
	const name = if type(channel) == "table" and type((channel :: any).get_name) == "function"
		then (channel :: any):get_name()
		else channel
	if type(name) ~= "string" or #name == 0 or #name > 50 then
		error(`set_channel takes a channel or the name of a TextChannel, got {tostring(channel)}`, 2)
	end

	self._payload.channel = name
	return self
end

--[=[
	@within ChatMessage
	@method set_rich
	@param rich boolean
	@return ChatMessage

	reads the text as rich text, for tags like `<b>`. off by default, so a
	`<` shows as it is. never turn it on for text a player wrote
]=]
function MessageClass.set_rich(self: MessageSelf, rich: boolean): MessageSelf
	if type(rich) ~= "boolean" then
		error(`set_rich takes a boolean, got a {typeof(rich)}`, 2)
	end

	self._payload.rich = rich
	return self
end

--[=[
	@within ChatMessage
	@method show
	@client
	@error "show is for a client" -- called on the server

	shows the message in the chat of this client only
]=]
function MessageClass.show(self: MessageSelf)
	check_side("show", false)
	system.display(self._payload)
end

--[=[
	@within ChatMessage
	@method send
	@param players (Person | { Person })?
	@server
	@error "send is for the server" -- called on a client

	sends the message to `players`, or to every player of the server without.
	a player who is not in the server is skipped

	```lua
	Chat.system(`{player.DisplayName} found a legendary sword!`):set_color(Color3.fromRGB(255, 200, 0)):send()
	Chat.system("you are on the red team"):send(player)
	```
]=]
function MessageClass.send(self: MessageSelf, players: (Person.Person | { Person.Person })?)
	check_side("send", true)

	if players == nil then
		system.deliver(self._payload)
		return
	end

	const list: { any } = if Person.is(players) then { players } else players :: any
	const found: { Player } = {}

	for _, player in list do
		Person.check(player, "send", 2)
		const in_server = Person.get_player(player)

		if in_server then
			table.insert(found, in_server)
		end
	end

	system.deliver(self._payload, found)
end

--[=[
	@within ChatMessage
	@method send_global
	@server
	@error "send_global is for the server" -- called on a client
	@error "MessagingService takes" -- the message is too big for MessagingService

	sends the message to every player of every server of the game, through
	MessagingService. it can come late or be lost, like any message of
	MessagingService, and holds about 700 bytes

	```lua
	Chat.system("the event starts in 5 minutes!"):set_prefix("[Event]"):send_global()
	```
]=]
function MessageClass.send_global(self: MessageSelf)
	check_side("send_global", true)
	;(global :: Broadcast.Broadcast<Payload>):publish(self._payload)
end

function system.reply(player: Player, message: string)
	system.deliver({ text = message, prefix = nil, color = Color3.fromRGB(200, 200, 200), channel = nil, rich = false }, { player })
end

return system

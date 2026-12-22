--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Thread = require(script.Parent.Parent.Thread)

const lookup = require("./lookup")
const system = require("./system")
const types = require("./types")

const FOLDER = "EveryChatCommands"
const MAX_NAME = 30

const KINDS: { [string]: string } = {
	string = "a word",
	text = "a text",
	number = "a number",
	integer = "a whole number",
	boolean = "yes or no",
	player = "a player",
}

type Arg = {
	name: string,
	kind: types.ArgKind,
	optional: boolean,
}

type CommandBuilder = {
	_name: string,
	_aliases: { string },
	_permission: ((player: Player) -> boolean)?,
	_args: { Arg },
	_callback: ((player: Player, args: { [string]: any }) -> string?)?,
	_built: boolean,
}

type CommandSelf = {
	_name: string,
	_instances: { TextChatCommand },
	_connections: { RBXScriptConnection },
}

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const CommandClass = {}
CommandClass.__index = CommandClass

const taken: { [string]: true } = {}

const function check_open(self: CommandBuilder, said: string)
	if self._built then
		error(`{said} comes before build, the command "{self._name}" is built already`, 3)
	end
end

const function is_alias(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_NAME and string.match(value, "^[%w_]+$") ~= nil
end

const function usage(self: CommandBuilder): string
	const parts = { `/{self._name}` }
	for _, arg in self._args do
		table.insert(parts, if arg.optional then `[{arg.name}]` else `<{arg.name}>`)
	end

	return table.concat(parts, " ")
end

const function find_player(word: string, sender: Player): (Player?, string?)
	const lowered = string.lower(word)
	if lowered == "me" then
		return sender, nil
	end

	local found: Player? = nil
	for _, player in Players:GetPlayers() do
		const name, display = string.lower(player.Name), string.lower(player.DisplayName)
		if name == lowered or display == lowered then
			return player, nil
		end

		if string.sub(name, 1, #lowered) == lowered or string.sub(display, 1, #lowered) == lowered then
			if found and found ~= player then
				return nil, `more than one player is named "{word}"`
			end

			found = player
		end
	end

	if found == nil then
		return nil, `no player is named "{word}"`
	end

	return found, nil
end

const function read(arg: Arg, word: string, sender: Player): (any, string?)
	const kind = arg.kind
	if kind == "string" or kind == "text" then
		return word, nil
	elseif kind == "number" or kind == "integer" then
		const number = tonumber(word)
		if number == nil or number ~= number or (kind == "integer" and number % 1 ~= 0) then
			return nil, `{arg.name} takes {KINDS[kind]}, got "{word}"`
		end

		return number, nil
	elseif kind == "boolean" then
		const lowered = string.lower(word)
		if lowered == "true" or lowered == "yes" or lowered == "on" then
			return true, nil
		elseif lowered == "false" or lowered == "no" or lowered == "off" then
			return false, nil
		end

		return nil, `{arg.name} takes yes or no, got "{word}"`
	end

	const player, reason = find_player(word, sender)
	return player, reason
end

const function parse(self: CommandBuilder, message: string, sender: Player): ({ [string]: any }?, string?)
	const words: { string } = {}
	for word in string.gmatch(message, "%S+") do
		table.insert(words, word)
	end

	table.remove(words, 1)

	const args: { [string]: any } = {}
	for index, arg in self._args do
		const word = words[index]
		if word == nil then
			if arg.optional then
				break
			end

			return nil, `missing {arg.name}, use {usage(self)}`
		end

		if arg.kind == "text" then
			args[arg.name] = table.concat(words, " ", index)
			return args, nil
		end

		const value, reason = read(arg, word, sender)
		if reason then
			return nil, reason
		end

		args[arg.name] = value
	end

	if #words > #self._args then
		return nil, `too many words, use {usage(self)}`
	end

	return args, nil
end

const function run(self: CommandBuilder, source: TextSource, message: string)
	const player = Players:GetPlayerByUserId(source.UserId)
	if player == nil then
		return
	end

	const permission = self._permission
	if permission then
		const ok, allowed = pcall(permission, player)
		if not ok or allowed ~= true then
			system.reply(player, `you cannot use /{self._name}`)
			return
		end
	end

	const args, reason = parse(self, message, player)
	if args == nil then
		system.reply(player, reason :: string)
		return
	end

	const callback = self._callback :: (Player, { [string]: any }) -> string?
	Thread.spawn(function()
		const ok, answer = pcall(callback, player, args)
		if not ok then
			warn(`Chat: the command /{self._name} failed for {player.Name}: {answer}`)
			system.reply(player, `/{self._name} failed`)
		elseif type(answer) == "string" and #answer > 0 then
			system.reply(player, answer)
		end
	end)
end

const command = {}

function command.new(name: string): types.CommandBuilder
	if not is_alias(name) then
		error(`Chat.command takes a name of 1 to {MAX_NAME} letters, digits or _, without the /, got {tostring(name)}`, 3)
	end

	return setmetatable({
		_name = string.lower(name),
		_aliases = {},
		_permission = nil,
		_args = {},
		_callback = nil,
		_built = false,
	}, BuilderClass) :: any
end

--[=[
	@within ChatCommand
	@interface CommandBuilder
	@server

	what [Chat.command] returns. it needs a callback, then [CommandBuilder:build]
	makes the command
]=]

--[=[
	@within ChatCommand
	@category CommandBuilder
	@method set_aliases
	@param aliases { string }
	@return CommandBuilder

	other names of the command, without the `/`, like `{ "g" }` for `/g`
]=]
function BuilderClass.set_aliases(self: CommandBuilder, aliases: { string }): CommandBuilder
	check_open(self, "set_aliases")

	if type(aliases) ~= "table" then
		error(`set_aliases takes a list of names, got a {typeof(aliases)}`, 2)
	end

	const list: { string } = {}
	for _, alias in aliases do
		if not is_alias(alias) then
			error(`set_aliases takes names of 1 to {MAX_NAME} letters, digits or _, without the /, got {tostring(alias)}`, 2)
		end

		table.insert(list, string.lower(alias))
	end

	self._aliases = list
	return self
end

--[=[
	@within ChatCommand
	@category CommandBuilder
	@method set_permission
	@param allowed (player: Player) -> boolean
	@return CommandBuilder

	who may use the command: `allowed` returns true for them. everyone by
	default. the others are told they cannot

	```lua
	:set_permission(function(player)
		return player:GetRankInGroupAsync(GROUP_ID) >= 250
	end)
	```
]=]
function BuilderClass.set_permission(self: CommandBuilder, allowed: (player: Player) -> boolean): CommandBuilder
	check_open(self, "set_permission")

	if type(allowed) ~= "function" then
		error(`set_permission takes a function, got a {typeof(allowed)}`, 2)
	end

	self._permission = allowed
	return self
end

--[=[
	@within ChatCommand
	@category CommandBuilder
	@method add_arg
	@param name string
	@param kind "string" | "text" | "number" | "integer" | "boolean" | "player"
	@param optional boolean? -- false by default
	@return CommandBuilder
	@error "add_arg takes a kind" -- not one of the kinds
	@error "optional" -- a required argument after an optional one

	adds an argument, read from the words after the command, in order.
	`"string"` is one word, `"text"` the rest of the message and comes last,
	`"number"` and `"integer"` numbers, `"boolean"` yes or no, and `"player"`
	the start of a name or display name, or `me`. a word that does not fit
	tells the player how to use the command
]=]
function BuilderClass.add_arg(self: CommandBuilder, name: string, kind: types.ArgKind, optional: boolean?): CommandBuilder
	check_open(self, "add_arg")

	if not is_alias(name) then
		error(`add_arg takes a name of 1 to {MAX_NAME} letters, digits or _, got {tostring(name)}`, 2)
	end

	if KINDS[kind :: string] == nil then
		error(`add_arg takes a kind of "string", "text", "number", "integer", "boolean" or "player", got {tostring(kind)}`, 2)
	end

	const last = self._args[#self._args]
	if last and last.kind == "text" then
		error(`add_arg cannot add "{name}" after "{last.name}", a text takes the rest of the message`, 2)
	end

	if last and last.optional and not optional then
		error(`add_arg cannot add "{name}" after "{last.name}": a required argument comes before the optional ones`, 2)
	end

	table.insert(self._args, { name = name, kind = kind, optional = optional == true })
	return self
end

--[=[
	@within ChatCommand
	@category CommandBuilder
	@method set_callback
	@param callback (player: Player, args: { [string]: any }) -> string?
	@return CommandBuilder

	what the command does, with the player who used it and the arguments by
	name. it can yield. a text it returns is shown to the player, and an error
	tells them the command failed

	```lua
	Chat.command("give")
		:add_arg("target", "player")
		:add_arg("amount", "integer")
		:set_callback(function(player, args)
			give_coins(args.target, args.amount)
			return `gave {args.amount} coins to {args.target.DisplayName}`
		end)
		:build()
	```
]=]
function BuilderClass.set_callback(self: CommandBuilder, callback: (player: Player, args: { [string]: any }) -> string?): CommandBuilder
	check_open(self, "set_callback")

	if type(callback) ~= "function" then
		error(`set_callback takes a function, got a {typeof(callback)}`, 2)
	end

	self._callback = callback
	return self
end

--[=[
	@within ChatCommand
	@category CommandBuilder
	@method build
	@return ChatCommand
	@server
	@error "build is for the server" -- called on a client
	@error "build needs a callback" -- set_callback was not called
	@error "is taken" -- another command has this name or alias

	makes the command, with a TextChatCommand for its name and each alias
]=]
function BuilderClass.build(self: CommandBuilder): types.ChatCommand
	check_open(self, "build")

	if not RunService:IsServer() then
		error("build is for the server, commands run on the server", 2)
	end

	if self._callback == nil then
		error(`build needs a callback, give /{self._name} one with set_callback`, 2)
	end

	const aliases = { self._name, table.unpack(self._aliases) }
	for _, alias in aliases do
		if taken[alias] then
			error(`/{alias} is taken by another command`, 2)
		end
	end

	self._built = true

	const folder = lookup.folder(FOLDER)
	const made: CommandSelf = { _name = self._name, _instances = {}, _connections = {} }

	for _, alias in aliases do
		taken[alias] = true
		const instance = Instance.new("TextChatCommand")

		instance.Name = alias
		instance.PrimaryAlias = `/{alias}`
		instance.Parent = folder

		table.insert(made._instances, instance)
		table.insert(
			made._connections,
			instance.Triggered:Connect(function(source: TextSource, message: string)
				run(self, source, message)
			end)
		)
	end

	return setmetatable(made, CommandClass) :: any
end

--[=[
	@class ChatCommand
	@server

	what [CommandBuilder:build] gives
]=]

--[=[
	@within ChatCommand
	@method get_name
	@return string

	returns the name of the command, without the `/`
]=]
function CommandClass.get_name(self: CommandSelf): string
	return self._name
end

--[=[
	@within ChatCommand
	@method destroy
	@server

	removes the command and frees its name and aliases
]=]
function CommandClass.destroy(self: CommandSelf)
	for _, connection in self._connections do
		connection:Disconnect()
	end

	for _, instance in self._instances do
		taken[instance.Name] = nil
		instance:Destroy()
	end

	table.clear(self._instances)
end

return command

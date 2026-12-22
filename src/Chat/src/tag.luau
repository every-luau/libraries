--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Gradient = require(script.Parent.Parent.Gradient)
const Person = require(script.Parent.Parent.Person)

const rich = require("./text")
const types = require("./types")
const window = require("./window")

const MAX_NAME = 30

type TagBuilder = {
	_name: string,
	_look: window.TagLook,
	_rule: ((player: Player) -> boolean)?,
	_built: boolean,
}

type TagSelf = {
	_name: string,
	_look: window.TagLook,
}

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const TagClass = {}
TagClass.__index = TagClass

const built: { [string]: true } = {}

const rules: { [string]: (player: Player) -> boolean } = {}
local watching = false

const function check_open(self: TagBuilder, said: string)
	if self._built then
		error(`{said} comes before build, the tag "{self._name}" is built already`, 3)
	end
end

const function check_color(color: any, said: string)
	if typeof(color) ~= "Color3" then
		error(`{said} takes a Color3, got a {typeof(color)}`, 3)
	end
end

const function names_of(player: Player): { string }
	const value = player:GetAttribute(window.ATTRIBUTE)
	const names: { string } = {}

	if type(value) == "string" then
		for name in string.gmatch(value, "[^,]+") do
			table.insert(names, name)
		end
	end

	return names
end

const function set_has(player: Player, name: string, has: boolean)
	const names = names_of(player)
	const index = table.find(names, name)

	if has == (index ~= nil) then
		return
	end

	if has then
		table.insert(names, name)
		table.sort(names)
	else
		table.remove(names, index :: number)
	end

	player:SetAttribute(window.ATTRIBUTE, if #names > 0 then table.concat(names, ",") else nil)
end

const function run_rule(name: string, player: Player)
	const rule = rules[name]
	task.spawn(function()
		const ok, result = pcall(rule, player)
		if not ok then
			warn(`Chat: the rule of the tag "{name}" failed for {player.Name}: {result}`)
			return
		end

		if player.Parent == Players then
			set_has(player, name, result == true)
		end
	end)
end

const function watch()
	if watching then
		return
	end

	watching = true
	Players.PlayerAdded:Connect(function(player)
		for name in rules do
			run_rule(name, player)
		end
	end)
end

const function in_server(player: any, said: string): Player
	Person.check(player, said, 3)
	const found = Person.get_player(player)

	if found == nil then
		error(`{said} needs a player in the server`, 3)
	end

	return found
end

const tag = {}

function tag.new(name: string): types.TagBuilder
	if not rich.is_name(name, MAX_NAME) then
		error(`Chat.tag takes a name of 1 to {MAX_NAME} characters without a comma, got {tostring(name)}`, 3)
	end

	return setmetatable({
		_name = name,
		_look = {
			text = `[{name}]`,
			color = nil,
			gradient = nil,
			name_color = nil,
			text_color = nil,
			priority = 0,
		},
		_rule = nil,
		_built = false,
	}, BuilderClass) :: any
end

function tag.refresh(player: Player)
	for name in rules do
		run_rule(name, player)
	end
end

--[=[
	@within ChatTag
	@interface TagBuilder

	what [Chat.tag] returns. build the tag in a module both the server and the
	clients require, with the same settings: the server uses the rule, the
	clients the look
]=]

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_text
	@param text string
	@return TagBuilder

	what shows before the name, the name of the tag in brackets by default
]=]
function BuilderClass.set_text(self: TagBuilder, text: string): TagBuilder
	check_open(self, "set_text")

	if type(text) ~= "string" or #text == 0 or #text > 100 then
		error(`set_text takes a text of 1 to 100 bytes, got {tostring(text)}`, 2)
	end

	self._look.text = text
	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_color
	@param color Color3
	@return TagBuilder

	the color of the tag
]=]
function BuilderClass.set_color(self: TagBuilder, color: Color3): TagBuilder
	check_open(self, "set_color")
	check_color(color, "set_color")
	self._look.color = color

	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_gradient
	@param colors ColorSequence | Palette | Color3
	@param to Color3? -- with a Color3 first, the color the gradient goes to
	@return TagBuilder
	@error "set_gradient takes" -- not a ColorSequence, a palette or two colors
	@error "no colors named" -- not a palette of Gradient

	paints the tags and the name with a gradient: a ColorSequence, the colors
	of a preset of [Gradient](https://every-luau.github.io/gradient) like
	`"Gold"` or `"Rainbow"`, or from one Color3 to another. the gradient of the
	tag with the highest priority wins. the colors set with
	[TagBuilder:set_color] and [TagBuilder:set_name_color] are multiplied by
	it, so leave them white to see it as it is

	```lua
	Chat.tag("Legend"):set_gradient("Rainbow"):build()
	Chat.tag("Ice"):set_gradient(Color3.fromRGB(150, 220, 255), Color3.fromRGB(40, 90, 255)):build()
	```
]=]
function BuilderClass.set_gradient(self: TagBuilder, colors: ColorSequence | types.Palette | Color3, to: Color3?): TagBuilder
	check_open(self, "set_gradient")
	local sequence: ColorSequence

	if typeof(colors) == "ColorSequence" then
		sequence = colors :: ColorSequence
	elseif typeof(colors) == "Color3" and typeof(to) == "Color3" then
		sequence = ColorSequence.new(colors :: Color3, to :: Color3)
	elseif type(colors) == "string" then
		sequence = Gradient.colors(colors :: any)
	else
		error(`set_gradient takes a ColorSequence, the name of a palette, or two Color3, got a {typeof(colors)}`, 2)
	end

	self._look.gradient = sequence
	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_name_color
	@param color Color3
	@return TagBuilder

	the color of the name of the player. the one of the tag with the highest
	priority wins
]=]
function BuilderClass.set_name_color(self: TagBuilder, color: Color3): TagBuilder
	check_open(self, "set_name_color")
	check_color(color, "set_name_color")
	self._look.name_color = color

	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_text_color
	@param color Color3
	@return TagBuilder

	the color of the messages of the player. the one of the tag with the
	highest priority wins
]=]
function BuilderClass.set_text_color(self: TagBuilder, color: Color3): TagBuilder
	check_open(self, "set_text_color")
	check_color(color, "set_text_color")
	self._look.text_color = color

	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_priority
	@param priority number
	@return TagBuilder

	the order of the tags of a player, the highest first, 0 by default. the
	gradient and colors of the highest one win
]=]
function BuilderClass.set_priority(self: TagBuilder, priority: number): TagBuilder
	check_open(self, "set_priority")

	if type(priority) ~= "number" or priority ~= priority then
		error(`set_priority takes a number, got {tostring(priority)}`, 2)
	end

	self._look.priority = priority
	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method set_rule
	@param rule (player: Player) -> boolean
	@return TagBuilder

	gives the tag to each player for whom `rule` returns true, run by the
	server when they join. it can yield, like a group check. [Chat.refresh]
	runs it again, when what it checks changed. a tag with a rule is given by
	the rule only, [ChatTag:give] lasts until it runs again

	```lua
	Chat.tag("Staff"):set_rule(function(player)
		return player:GetRankInGroupAsync(GROUP_ID) >= 200
	end):build()
	```
]=]
function BuilderClass.set_rule(self: TagBuilder, rule: (player: Player) -> boolean): TagBuilder
	check_open(self, "set_rule")

	if type(rule) ~= "function" then
		error(`set_rule takes a function, got a {typeof(rule)}`, 2)
	end

	self._rule = rule
	return self
end

--[=[
	@within ChatTag
	@category TagBuilder
	@method build
	@return ChatTag
	@error "is built already" -- a tag with this name was built on this side before

	gives the tag. on the server it runs the rule for every player, on a client
	it shows the tag in the chat
]=]
function BuilderClass.build(self: TagBuilder): types.ChatTag
	check_open(self, "build")

	if built[self._name] then
		error(`the tag "{self._name}" is built already, build it once in a module and share it`, 2)
	end

	self._built = true
	built[self._name] = true

	const look = table.clone(self._look)

	if RunService:IsClient() then
		window.add_tag(self._name, look)
	end

	const rule = self._rule
	if RunService:IsServer() and rule then
		rules[self._name] = rule
		watch()

		for _, player in Players:GetPlayers() do
			run_rule(self._name, player)
		end
	end

	const made: TagSelf = { _name = self._name, _look = look }
	return setmetatable(made, TagClass) :: any
end

--[=[
	@class ChatTag

	what [TagBuilder:build] gives
]=]

--[=[
	@within ChatTag
	@method get_name
	@return string

	returns the name the tag was made with
]=]
function TagClass.get_name(self: TagSelf): string
	return self._name
end

--[=[
	@within ChatTag
	@method give
	@param player Person
	@server
	@error "give is for the server" -- called on a client
	@error "give needs a player in the server" -- the player is not here

	gives the tag to `player`, like after they bought a pass
]=]
function TagClass.give(self: TagSelf, player: Person.Person)
	if not RunService:IsServer() then
		error("give is for the server, which writes the tags of the players", 2)
	end

	set_has(in_server(player, "give"), self._name, true)
end

--[=[
	@within ChatTag
	@method take
	@param player Person
	@server
	@error "take is for the server" -- called on a client
	@error "take needs a player in the server" -- the player is not here

	takes the tag from `player`
]=]
function TagClass.take(self: TagSelf, player: Person.Person)
	if not RunService:IsServer() then
		error("take is for the server, which writes the tags of the players", 2)
	end

	set_has(in_server(player, "take"), self._name, false)
end

--[=[
	@within ChatTag
	@method has
	@param player Person
	@return boolean

	returns whether `player` has the tag, on the server or a client. false for
	a player who is not in the server
]=]
function TagClass.has(self: TagSelf, player: Person.Person): boolean
	Person.check(player, "has", 2)
	const found = Person.get_player(player)

	return found ~= nil and table.find(names_of(found), self._name) ~= nil
end

return tag

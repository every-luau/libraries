--!strict

const RunService = game:GetService("RunService")

const broadcast = require("./broadcast")
const memory = require("./mock")
const types = require("./types")

const MAX_NAME = 70

type Builder = {
	_name: string,
	_schema: any,
	_echo: boolean,
	_mock: boolean,
	_built: boolean,
}

const DraftClass = {}
DraftClass.__index = DraftClass

const BuilderClass = {}
BuilderClass.__index = BuilderClass

const built: { [string]: true } = {}

const function check_open(self: Builder, said: string)
	if self._built then
		error(`{said} comes before build, the broadcast "{self._name}" is built already`, 3)
	end
end

const builder = {}

function builder.new(name: string): types.Draft
	if not RunService:IsServer() then
		error("Broadcast.new is for the server, MessagingService is not on clients", 3)
	end

	if type(name) ~= "string" or #name == 0 or #name > MAX_NAME then
		error(`Broadcast.new takes a name of 1 to {MAX_NAME} characters, got {if type(name) == "string" then `"{name}"` else `a {typeof(name)}`}`, 3)
	end

	return setmetatable({
		_name = name,
		_schema = nil,
		_echo = true,
		_mock = false,
		_built = false,
	}, DraftClass) :: any
end

--[=[
	@within Broadcast
	@interface Draft
	@server

	what [Broadcast.new] returns: a broadcast with no schema yet. the schema
	comes first, since it gives the type of the messages
]=]
--[=[
	@within Broadcast
	@category Draft
	@method set_schema
	@param schema Schema
	@return Builder
	@error "set_schema takes a schema made with Schema" -- the schema is not one
	@server

	sets the schema of the messages: [Broadcast:publish] refuses a message that
	does not fit it, and packs the others with its Lync codec. a message that
	arrives is checked again, so a server running an older schema cannot send
	what this one does not expect
]=]
function DraftClass.set_schema(self: Builder, schema: any): any
	if
		type(schema) ~= "table"
		or type(schema.check) ~= "function"
		or type(schema.encode) ~= "function"
		or type(schema.decode) ~= "function"
	then
		error("set_schema takes a schema made with Schema", 2)
	end

	self._schema = schema
	return setmetatable(self :: any, BuilderClass)
end

--[=[
	@within Broadcast
	@interface Builder
	@server

	what [Draft:set_schema] returns. the setters are on the builder only, so
	nothing changes once messages go. [Builder:build] gives the broadcast
]=]

--[=[
	@within Broadcast
	@category Builder
	@method set_echo
	@param echo boolean
	@return Builder
	@server

	whether this server gets the messages it publishes, true by default like
	MessagingService. false skips them, for a server that already did what it
	tells the others
]=]
function BuilderClass.set_echo(self: Builder, echo: boolean): Builder
	check_open(self, "set_echo")

	if type(echo) ~= "boolean" then
		error(`set_echo takes a boolean, got a {typeof(echo)}`, 2)
	end

	self._echo = echo
	return self
end

--[=[
	@within Broadcast
	@category Builder
	@method set_mock
	@param mock boolean
	@return Builder
	@server

	sends the messages in memory instead of through MessagingService, to this
	server only, for tests and places that are not published
]=]
function BuilderClass.set_mock(self: Builder, mock: boolean): Builder
	check_open(self, "set_mock")

	if type(mock) ~= "boolean" then
		error(`set_mock takes a boolean, got a {typeof(mock)}`, 2)
	end

	self._mock = mock
	return self
end

--[=[
	@within Broadcast
	@category Builder
	@method build
	@return Broadcast
	@server
	@error "is built already" -- a broadcast with this name was built before

	gives the broadcast. a name is built once per server: share the broadcast
	from a module
]=]
function BuilderClass.build(self: Builder): types.Broadcast<any>
	check_open(self, "build")

	if built[self._name] then
		error(`the broadcast "{self._name}" is built already, build it once and share it`, 2)
	end

	self._built = true
	built[self._name] = true

	return broadcast.new({
		name = self._name,
		schema = self._schema,
		echo = self._echo,
		service = if self._mock then memory.MessagingService else game:GetService("MessagingService"),
	})
end

return builder

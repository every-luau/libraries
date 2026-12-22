--!strict

const portal = require("./portal")
const types = require("./types")

const DEFAULT_ATTEMPTS = 5
const MAX_ATTEMPTS = 10

type Self = {
	_place: number,
	_schema: any,
	_attempts: number,
	_private_server: ("keep" | "leave")?,
	_built: boolean,
}

const Class = {}
Class.__index = Class

const function check_open(self: Self, said: string)
	if self._built then
		error(`{said} comes before build, this portal to place {self._place} is built already`, 3)
	end
end

--[=[
	@within Portal
	@interface Draft
	@server

	what [Portal.new] returns: a portal with no schema yet. the setters of the
	[Builder] work here too, for a portal whose data needs no check
]=]

--[=[
	@within Portal
	@category Draft
	@method set_schema
	@param schema Schema<T>
	@return Builder<T>
	@server
	@error "set_schema takes a schema made with Schema" -- the schema is not one

	sets the schema of the data. the sends refuse data that does not fit it,
	and [Portal:get_arrival] checks it again, since a client can change it. it
	also gives the data its type

	```lua
	local Dungeon = Portal.new(DUNGEON_PLACE)
		:set_schema(Schema.struct({ level = Schema.int(1, 50) }))
		:build()
	```
]=]
function Class.set_schema(self: Self, schema: any): any
	check_open(self, "set_schema")

	if type(schema) ~= "table" or type(schema.check) ~= "function" then
		error("set_schema takes a schema made with Schema", 2)
	end

	self._schema = schema
	return self
end

--[=[
	@within Portal
	@interface Builder
	@server

	what [Draft:set_schema] returns. the setters are on the builder only, so
	a portal does not change once players go through it
]=]

--[=[
	@within Portal
	@category Builder
	@method set_attempts
	@param attempts number -- from 1 to 10, 5 by default
	@return Builder<T>
	@server
	@error "set_attempts takes a whole number from 1 to 10"

	sets how many times a player is sent before they fail for good. the waits
	between the attempts double: 1, 2, 4 then 8 seconds, and 15 when Roblox says
	there are too many requests
]=]
function Class.set_attempts(self: Self, attempts: number): any
	check_open(self, "set_attempts")

	if type(attempts) ~= "number" or attempts < 1 or attempts > MAX_ATTEMPTS or attempts % 1 ~= 0 then
		error(`set_attempts takes a whole number from 1 to {MAX_ATTEMPTS}, got {tostring(attempts)}`, 2)
	end

	self._attempts = attempts
	return self
end

--[=[
	@within Portal
	@category Builder
	@method set_private_server
	@param mode "keep" | "leave"
	@return Builder<T>
	@server
	@error "set_private_server takes keep or leave"

	sets what [Portal:send] does with the private servers players buy. `keep`
	sends the players of a private server to the same private server in the
	other place, so a group stays alone. `leave` always sends to a public server

	by default Roblox decides: a lone player can be brought back to the private
	server they first joined, and a group goes to a public one
]=]
function Class.set_private_server(self: Self, mode: "keep" | "leave"): any
	check_open(self, "set_private_server")

	if mode ~= "keep" and mode ~= "leave" then
		error(`set_private_server takes keep or leave, got {tostring(mode)}`, 2)
	end

	self._private_server = mode
	return self
end

--[=[
	@within Portal
	@category Builder
	@method build
	@return Portal<T>
	@server
	@error "comes before build" -- it is built already

	gives the portal
]=]
function Class.build(self: Self): any
	check_open(self, "a second build")
	self._built = true

	return portal.new({
		place = self._place,
		schema = self._schema,
		attempts = self._attempts,
		private_server = self._private_server,
	})
end

const function new(place: number): types.Draft
	return setmetatable({
		_place = place,
		_schema = nil,
		_attempts = DEFAULT_ATTEMPTS,
		_private_server = nil,
		_built = false,
	}, Class) :: any
end

return table.freeze({
	new = new,
	DEFAULT_ATTEMPTS = DEFAULT_ATTEMPTS,
})

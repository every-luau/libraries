--!strict
--[=[
	@class Broadcast
	@server

	Broadcast sends messages between the servers of a game through MessagingService, checked and packed by a Schema

	a broadcast is a MessagingService topic with a schema. [Broadcast:publish]
	checks the message, packs it with the Lync codec of the schema and sends it
	to every server. [Broadcast:subscribe] gets it back checked again, with the
	type the schema gives. a message can hold a Vector3, a CFrame or a Color3,
	which the JSON of MessagingService refuses, and takes fewer bytes than JSON

	```lua
	local Broadcast = require(path.to.Broadcast)
	local Schema = require(path.to.Schema)

	local Announcements = Broadcast.new("Announcements")
		:set_schema(Schema.struct({
			text = Schema.string(1, 200),
			seconds = Schema.int(0, 3600),
		}))
		:build()

	Announcements:subscribe(function(message, info)
		print(message.text, message.seconds, info.sent)
	end)

	Announcements:publish({ text = "double coins!", seconds = 600 })
	```

	:::info
	MessagingService delivers on a best effort: a message can be late, come
	after a later one, or be lost. it takes 1 kB a message, which leaves about
	700 bytes once packed by Lync. a server subscribes to a topic once, however
	many callbacks it has
	:::
]=]

const broadcast = require("@self/broadcast")
const builder = require("@self/builder")
const types = require("@self/types")

export type Info = types.Info
export type Draft = types.Draft
export type Builder<T> = types.Builder<T>
export type Broadcast<T> = types.Broadcast<T>

--[=[
	@within Broadcast
	@interface Info
	.sent number -- when it was sent, in seconds since 1970, as MessagingService gives it
	.is_local boolean -- whether this server sent it

	what a callback gets with each message
]=]

--[=[
	@within Broadcast
	@function new
	@param name string -- 1 to 70 characters, the topic is `Broadcast_` and the name
	@return Draft
	@server
	@error "Broadcast.new is for the server" -- called on a client
	@error "takes a name of 1 to 70 characters" -- the name is not a string, or is empty or too long

	returns a draft for the broadcast named `name`. give it a schema with
	[Draft:set_schema], then [Builder:build] it. every server builds it with
	the same name and schema

	```lua
	local Kicks = Broadcast.new("Kicks")
		:set_schema(Schema.struct({ user_id = Schema.int(), reason = Schema.string(0, 100) }))
		:set_echo(false)
		:build()
	```
]=]
const function new(name: string): Draft
	return builder.new(name)
end

--[=[
	@within Broadcast
	@function is
	@param value any
	@return boolean

	returns whether `value` is a broadcast
]=]
const function is(value: any): boolean
	return broadcast.is(value)
end

return table.freeze({
	new = new,
	is = is,
})

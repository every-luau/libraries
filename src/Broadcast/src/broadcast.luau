--!strict

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Table = require(script.Parent.Parent.Table)
const Thread = require(script.Parent.Parent.Thread)

const envelope = require("./envelope")
const types = require("./types")

type Info = types.Info

const RETRY_WAITS = { 1, 2, 4 }

const MAX_SUBSCRIBE_WAIT = 30

const MAX_SIZE = 950

type Listener = {
	callback: (message: any, info: Info) -> (),
	once: boolean,
}

export type Config = { name: string, schema: any, echo: boolean, service: any }

type Self = {
	_name: string,
	_schema: any,
	_topic: string,
	_echo: boolean,
	_service: any,
	_listeners: { Listener },
	_subscription: any?,
	_subscribing: boolean,
}

const Class = {}
Class.__index = Class

const function remove(self: Self, listener: Listener)
	const index = table.find(self._listeners, listener)
	if index == nil then
		return
	end

	table.remove(self._listeners, index)

	const subscription = self._subscription
	if #self._listeners == 0 and subscription ~= nil then
		self._subscription = nil
		subscription:Disconnect()
	end
end

const function deliver(self: Self, packet: any)
	const data = if type(packet) == "table" then packet.Data else nil
	const tag, message, reason = envelope.unpack(self._schema, data)

	if tag == nil then
		warn(
			`Broadcast "{self._name}" dropped a message that does not fit its schema, maybe from a server running another version: {reason}`
		)

		return
	end

	const is_local = tag == envelope.tag
	if is_local and not self._echo then
		return
	end

	const frozen = if type(message) == "table" then Table.deep_freeze(message) else message
	const sent = if type(packet.Sent) == "number" then packet.Sent else os.time()
	const info: Info = table.freeze({ sent = sent, is_local = is_local })

	for _, listener in table.clone(self._listeners) do
		if table.find(self._listeners, listener) == nil then
			continue
		end

		if listener.once then
			remove(self, listener)
		end

		Thread.spawn(listener.callback, frozen, info)
	end
end

const function start(self: Self)
	if self._subscription ~= nil or self._subscribing then
		return
	end

	self._subscribing = true

	Thread.spawn(
		function()
			local attempt = 0
			while #self._listeners > 0 do
				const ok, result = pcall(
					self._service.SubscribeAsync,
					self._service,
					self._topic,
					function(packet: any)
						deliver(self, packet)
					end
				)

				if ok then
					if #self._listeners > 0 then
						self._subscription = result
					else
						result:Disconnect()
					end

					break
				end

				attempt += 1

				if attempt == 1 then
					warn(`Broadcast "{self._name}" could not subscribe and tries again: {result}`)
				end

				task.wait(math.min(2 ^ (attempt - 1), MAX_SUBSCRIBE_WAIT))
			end

			self._subscribing = false
		end
	)
end

const function listen(self: Self, callback: any, once: boolean, said: string, level: number): Connection.Connection
	if type(callback) ~= "function" then
		error(`{said} takes a function, got a {typeof(callback)}`, level)
	end

	const listener: Listener = { callback = callback, once = once }
	table.insert(self._listeners, listener)
	start(self)

	return Connection.new(function()
		remove(self, listener)
	end)
end

--[=[
	@within Broadcast
	@method get_name
	@return string
	@server

	returns the name the broadcast was made with
]=]
function Class.get_name(self: Self): string
	return self._name
end

--[=[
	@within Broadcast
	@method get_schema
	@return Schema
	@server

	returns the schema the messages fit
]=]
function Class.get_schema(self: Self): any
	return self._schema
end

--[=[
	@within Broadcast
	@method is_subscribed
	@return boolean
	@server

	returns whether this server gets the messages: true once MessagingService
	took the subscription of the first callback, false again once every
	callback is disconnected
]=]
function Class.is_subscribed(self: Self): boolean
	return self._subscription ~= nil
end

--[=[
	@within Broadcast
	@method publish
	@param message T
	@return Future<boolean, string?>
	@server
	@error "does not fit the schema" -- the message is not what the schema describes
	@error "holds an Instance" -- another server cannot see an instance of this one
	@error "MessagingService takes" -- the message is too big once packed

	sends `message` to every server subscribed, this one too. the future
	resolves with true once MessagingService took it, or with false and the
	error after 4 attempts. a message that cannot be sent errors right away

	```lua
	local sent, err = Announcements:publish({ text = "double coins!", seconds = 600 }):await()
	if not sent then
		warn(err)
	end
	```
]=]
function Class.publish(self: Self, message: any): types.Future<boolean, string?>
	const fits, reason = self._schema:check(message)
	if not fits then
		error(`publish got a message that does not fit the schema of "{self._name}", {reason}`, 2)
	end

	const data, refused = envelope.pack(self._schema, message)
	if data == nil then
		error(`publish got a message that {refused}`, 2)
	end

	if #data > MAX_SIZE then
		error(`publish got a message of {#data} bytes once packed, MessagingService takes {MAX_SIZE} at most`, 2)
	end

	return Future.new(function(pass: (boolean, string?) -> ())
		local last = ""
		for attempt = 1, #RETRY_WAITS + 1 do
			const ok, err = pcall(self._service.PublishAsync, self._service, self._topic, data)
			if ok then
				pass(true, nil)
				return
			end

			last = tostring(err)
			const wait = RETRY_WAITS[attempt]

			if wait then
				task.wait(wait)
			end
		end

		pass(false, last)
	end) :: any
end

--[=[
	@within Broadcast
	@method subscribe
	@param callback (message: T, info: Info) -> ()
	@return Connection
	@server
	@error "subscribe takes a function" -- the callback is not one

	calls `callback` with each message from any server, this one too unless
	[Builder:set_echo] is false. the message is checked against the schema and
	frozen, since every callback gets the same table. the first callback
	subscribes the server to the topic, and the last one disconnected
	unsubscribes it

	```lua
	local connection = Announcements:subscribe(function(message, info)
		print(message.text, if info.is_local then "from here" else "from another server")
	end)

	connection:disconnect()
	```
]=]
function Class.subscribe(self: Self, callback: (message: any, info: Info) -> ()): Connection.Connection
	return listen(self, callback, false, "subscribe", 3)
end

--[=[
	@within Broadcast
	@method once
	@param callback (message: T, info: Info) -> ()
	@return Connection
	@server
	@error "once takes a function" -- the callback is not one

	like [Broadcast:subscribe], for the next message only
]=]
function Class.once(self: Self, callback: (message: any, info: Info) -> ()): Connection.Connection
	return listen(self, callback, true, "once", 3)
end

--[=[
	@within Broadcast
	@method wait
	@return T
	@return Info
	@server
	@yields

	waits for the next message and returns it with its [Info]
]=]
function Class.wait(self: Self): (any, Info)
	const thread = coroutine.running()
	listen(
		self,
		function(message, info)
			task.spawn(thread, message, info)
		end,
		true,
		"wait",
		3
	)

	return coroutine.yield()
end

const broadcast = {}

function broadcast.new(config: Config): types.Broadcast<any>
	const self: Self = {
		_name = config.name,
		_schema = config.schema,
		_topic = `Broadcast_{config.name}`,
		_echo = config.echo,
		_service = config.service,
		_listeners = {},
		_subscription = nil,
		_subscribing = false,
	}

	return setmetatable(self, Class) :: any
end

function broadcast.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == Class
end

return broadcast

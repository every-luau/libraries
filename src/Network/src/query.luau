--!strict

const Future = require(script.Parent.Parent.Future)
const Lync = require(script.Parent.Parent.Lync)
const Person = require(script.Parent.Parent.Person)

const runtime = require("./runtime")
const types = require("./types")

type Status = "passed" | "refused" | "unhandled" | "failed"

type Draft = {
	_request: any,
	_response: any,
	_timeout: number?,
}

type Query = {
	_id: string,
	_request: any,
	_response: any,
	_timeout: number?,
	_definition: any,
	_handler: any,
	_predicate: ((player: Player, request: any) -> boolean)?,
}

const REASONS: { [string]: string } = {
	refused = "the request was refused",
	unhandled = "nothing answers it, set a handler with on_invoke",
	failed = "the handler failed, the other side says why",

	timeout = "the answer took too long",
	unanswered = "the other side did not answer",
	leave = "the player left",
	shutdown = "Lync was closed",
}

const DraftClass = {}
DraftClass.__index = DraftClass

const ClientQuery = {}
ClientQuery.__index = ClientQuery

const ServerQuery = {}
ServerQuery.__index = ServerQuery

const function answer_codec(response: any): any
	const codec = response:codec()
	const passed = if codec.kind == "empty" then {} else { value = codec }

	return Lync.tagged(
		"status",
		{
			passed = Lync.struct(passed),
			refused = Lync.struct({}),
			unhandled = Lync.struct({}),
			failed = Lync.struct({}),
		}
	)
end

const function traced(err: unknown): string
	return debug.traceback(tostring(err), 2)
end

const function answer(self: Query, request: any, player: Player?): { status: Status, value: any }
	if not runtime.accepts(self._id, self._request, request, player) then
		return { status = "refused", value = nil }
	end

	const predicate = self._predicate
	if player and predicate and not predicate(player, request) then
		return { status = "refused", value = nil }
	end

	const handler = self._handler
	if handler == nil then
		warn(`[Network] "{self._id}" was called and has no handler, set one with on_invoke`)
		return { status = "unhandled", value = nil }
	end

	local ok, response

	if player then
		ok, response = xpcall(handler, traced, player, request)
	else
		ok, response = xpcall(handler, traced, request)
	end

	if not ok then
		warn(`[Network] the handler of "{self._id}" failed, {response}`)
		return { status = "failed", value = nil }
	end

	const fits, reason = self._response:check(response)
	if not fits then
		warn(`[Network] the handler of "{self._id}" returned a value that does not fit, {reason}`)
		return { status = "failed", value = nil }
	end

	return { status = "passed", value = response }
end

const function settle(self: Query, pass: (any) -> (), fail: (any) -> (), ok: boolean, result: any)
	const status = if ok then result.status else result
	if status ~= "passed" then
		fail(`"{self._id}" failed, {REASONS[status] or status}`)
		return
	end

	const fits, reason = self._response:check(result.value)
	if fits then
		pass(result.value)
	else
		fail(`"{self._id}" got an answer that does not fit, {reason}`)
	end
end

const function build(draft: Draft, class: any): any
	const query: Query = {
		_id = "?",
		_request = draft._request,
		_response = draft._response,
		_timeout = draft._timeout,
		_definition = Lync.query(draft._request:codec(), answer_codec(draft._response)),
		_handler = nil,
		_predicate = nil,
	}

	return setmetatable(query, class)
end

--[=[
	@within Network
	@interface QueryDraft

	what [Network.query] returns: a query with no direction yet.
	[QueryDraft:client] or [QueryDraft:server] gives it one
]=]

--[=[
	@within Network
	@category QueryDraft
	@method set_timeout
	@param seconds number
	@return QueryDraft

	how long a call waits for its answer before it fails, 10 seconds when not set
]=]
function DraftClass.set_timeout(self: Draft, seconds: number): Draft
	if type(seconds) ~= "number" or not (seconds > 0 and seconds < math.huge) then
		error(`set_timeout needs a number of seconds above 0, got {seconds}`, 2)
	end

	self._timeout = seconds
	return self
end

--[=[
	@within Network
	@category QueryDraft
	@method client
	@return ClientQuery

	makes a query that clients call and the server answers
]=]
function DraftClass.client(self: Draft): any
	const query = build(self, ClientQuery)

	if runtime.is_server() then
		query._definition:onServer(function(request, player)
			return answer(query, request, player)
		end)
	end

	return query
end

--[=[
	@within Network
	@category QueryDraft
	@method server
	@return ServerQuery

	makes a query that the server calls and a client answers
]=]
function DraftClass.server(self: Draft): any
	const query = build(self, ServerQuery)

	if not runtime.is_server() then
		query._definition:onClient(function(request)
			return answer(query, request)
		end)
	end

	return query
end

--[=[
	@class ClientQuery

	a query that clients call and the server answers, made with [QueryDraft:client]

	```lua
	-- on the server
	Remotes.Axes.Buy:on_invoke(function(player, axe)
		return { success = Shop.buy(player, axe) }
	end)

	-- on a client
	Remotes.Axes.Buy:call("Golden"):and_then(function(result)
		print(result.success)
	end):catch(warn)
	```
]=]

--[=[
	@within ClientQuery
	@method call
	@param request Q
	@return Future<R>
	@error "cannot send this value" -- the request does not fit its schema
	@error "comes after Network.start"
	@client

	asks the server, and returns a [Future] with the answer. the future fails when the
	request is refused, when the handler errors or is missing, and when the answer
	takes too long
]=]
function ClientQuery.call(self: Query, request: any): types.Future<any>
	runtime.check_send(self._id, "call", false, self._request, request)

	return Future.new(function(pass, fail)
		const ok, result = self._definition:request(request, self._timeout)
		settle(self, pass, fail, ok, result)
	end)
end

--[=[
	@within ClientQuery
	@method on_invoke
	@param handler (player: Player, request: Q) -> R
	@server

	sets what answers the query, in place of the last handler. it can yield. an error
	in it is printed on the server, and the client only knows that the call failed
]=]
function ClientQuery.on_invoke(self: Query, handler: (player: Player, request: any) -> any)
	runtime.check_side(self._id, "on_invoke", true)
	runtime.check_callback(self._id, "on_invoke", handler)
	self._handler = handler
end

--[=[
	@within ClientQuery
	@method set_predicate
	@param predicate (player: Player, request: Q) -> boolean
	@server

	refuses the requests for which `predicate` returns false, before the handler. it
	replaces the last one
]=]
function ClientQuery.set_predicate(self: Query, predicate: (player: Player, request: any) -> boolean)
	runtime.check_side(self._id, "set_predicate", true)
	runtime.check_callback(self._id, "set_predicate", predicate)
	self._predicate = predicate
end

--[=[
	@within ClientQuery
	@method get_id
	@return string

	returns the path of the query in its namespace, such as `"Axes/Buy"`
]=]
function ClientQuery.get_id(self: Query): string
	return self._id
end

--[=[
	@within ClientQuery
	@method get_schemas
	@return Schema<Q>
	@return Schema<R>

	returns the schema of the request and the one of the answer
]=]
function ClientQuery.get_schemas(self: Query): (any, any)
	return self._request, self._response
end

--[=[
	@class ServerQuery

	a query that the server calls and a client answers, made with
	[QueryDraft:server]

	```lua
	-- on a client
	Remotes.Camera.GetViewport:on_invoke(function()
		return workspace.CurrentCamera.ViewportSize
	end)

	-- on the server
	Remotes.Camera.GetViewport:call_client(player):and_then(print):catch(warn)
	```

	:::caution
	the answer comes from a client, which can send any value that fits the schema
	:::
]=]

--[=[
	@within ServerQuery
	@method call_client
	@param player Person
	@param request Q
	@return Future<R>
	@error "cannot send this value" -- the request does not fit its schema
	@error "comes after Network.start"
	@server

	asks one client, and returns a [Future] with the answer. the future also fails when
	the player leaves or is not in the server
]=]
function ServerQuery.call_client(self: Query, player: types.Person, request: any): types.Future<any>
	runtime.check_send(self._id, "call_client", true, self._request, request)

	const found = Person.get_player(Person.check(player, "call_client"))
	if found == nil then
		return Future.reject(`"{self._id}" failed, the player is not in the server`)
	end

	return Future.new(function(pass, fail)
		self._definition:request(
			found,
			request,
			function(ok, result)
				settle(self, pass, fail, ok, result)
			end,
			self._timeout
		)
	end)
end

--[=[
	@within ServerQuery
	@method on_invoke
	@param handler (request: Q) -> R
	@client

	sets what answers the query, in place of the last handler. it can yield
]=]
function ServerQuery.on_invoke(self: Query, handler: (request: any) -> any)
	runtime.check_side(self._id, "on_invoke", false)
	runtime.check_callback(self._id, "on_invoke", handler)
	self._handler = handler
end

--[=[
	@within ServerQuery
	@method get_id
	@return string

	returns the path of the query in its namespace, such as `"Camera/GetViewport"`
]=]
function ServerQuery.get_id(self: Query): string
	return self._id
end

--[=[
	@within ServerQuery
	@method get_schemas
	@return Schema<Q>
	@return Schema<R>

	returns the schema of the request and the one of the answer
]=]
function ServerQuery.get_schemas(self: Query): (any, any)
	return self._request, self._response
end

const query = {}

function query.draft(request: any, response: any): any
	const draft: Draft = { _request = request, _response = response, _timeout = nil }
	return setmetatable(draft, DraftClass)
end

function query.is(value: any): boolean
	const class = getmetatable(value)
	return class == ClientQuery or class == ServerQuery
end

function query.is_draft(value: any): boolean
	return getmetatable(value) == DraftClass
end

return table.freeze(query)

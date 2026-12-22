--!strict

const Players = game:GetService("Players")
const RunService = game:GetService("RunService")

const Atom = require(script.Parent.Parent.Atom)
const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Sync = require(script.Parent.Parent.Sync)

export type ClientPage = {
	_copy: any,
	_key: string,
}

const ClientPage = {}
ClientPage.__index = ClientPage

const function key_of(key: any, level: number): string
	if key == nil then
		const player = Players.LocalPlayer
		if player == nil then
			error("Tome.client without a key needs a local player", level + 1)
		end

		return tostring(player.UserId)
	elseif typeof(key) == "Instance" and (key :: Instance):IsA("Player") then
		return tostring((key :: Player).UserId)
	elseif type(key) == "number" then
		return string.format("%d", key)
	elseif type(key) == "string" then
		return key
	end

	error(`Tome.client takes a Player, a UserId or a string key, got a {typeof(key)}`, level + 1)
end

const client = {}

function client.find(name: string, key: any): Future.Future<ClientPage>
	if type(name) ~= "string" then
		error(`Tome.client takes the name of a tome, got a {typeof(name)}`, 3)
	end

	if not RunService:IsClient() then
		error("Tome.client is for clients, the server opens pages with open", 3)
	end

	const page_key = key_of(key, 3)
	return Sync.client(`Tome/{name}`, { key = page_key }):and_then(function(copy)
		return setmetatable({ _copy = copy, _key = page_key }, ClientPage) :: any
	end) :: any
end

--[=[
	@class ClientPage
	@client

	a page the server sent to this client, from [Tome.client]: it reads and follows, and writes nothing
]=]
--[=[
	@within ClientPage
	@method get_key
	@return string
	@client

	returns the key of the page
]=]
function ClientPage.get_key(self: ClientPage): string
	return self._key
end

--[=[
	@within ClientPage
	@method get_value
	@param path Path
	@return any
	@client

	returns the value at `path`
]=]
function ClientPage.get_value(self: ClientPage, path: any): any
	return self._copy:get_value(path)
end

--[=[
	@within ClientPage
	@method get_data
	@return Data
	@client

	returns the data this client sees
]=]
function ClientPage.get_data(self: ClientPage): any
	return self._copy:get_data()
end

--[=[
	@within ClientPage
	@method observe
	@param path Path
	@param callback (new: any, old: any?) -> ()
	@return Connection
	@client

	calls `callback` with the value at `path` now, then each time it changes
]=]
function ClientPage.observe(self: ClientPage, path: any, callback: (new: any, old: any) -> ()): Connection.Connection
	return self._copy:observe_value(path, callback)
end

--[=[
	@within ClientPage
	@method observe_data
	@param callback (new: Data, old: Data?) -> ()
	@return Connection
	@client

	calls `callback` with the data now, then each time it changes
]=]
function ClientPage.observe_data(self: ClientPage, callback: (new: any, old: any) -> ()): Connection.Connection
	return self._copy:observe_data(callback)
end

--[=[
	@within ClientPage
	@method observe_inserted
	@param path Path
	@param callback (value: any, index: number) -> ()
	@return Connection
	@client

	calls `callback` at each insert in the array at `path`
]=]
function ClientPage.observe_inserted(self: ClientPage, path: any, callback: (value: any, index: number) -> ()): Connection.Connection
	return self._copy:observe_table_inserted(path, function(index: number, value: any)
		callback(value, index)
	end)
end

--[=[
	@within ClientPage
	@method observe_removed
	@param path Path
	@param callback (value: any, index: number) -> ()
	@return Connection
	@client

	calls `callback` at each remove from the array at `path`
]=]
function ClientPage.observe_removed(self: ClientPage, path: any, callback: (value: any, index: number) -> ()): Connection.Connection
	return self._copy:observe_table_removed(path, function(index: number, value: any)
		callback(value, index)
	end)
end

--[=[
	@within ClientPage
	@method atom
	@param path Path
	@return Atom<any>
	@client

	returns an Atom that follows the value at `path`. setting it changes nothing on the server
]=]
function ClientPage.atom(self: ClientPage, path: any): any
	const atom = Atom.new(self._copy:get_value(path))
	self._copy:observe_value(path, function(new)
		atom:set(new)
	end)

	return atom
end

--[=[
	@within ClientPage
	@method is_destroyed
	@return boolean
	@client

	returns whether the server stopped sending the page
]=]
function ClientPage.is_destroyed(self: ClientPage): boolean
	return self._copy:is_destroyed()
end

client.ClientPage = ClientPage

return client

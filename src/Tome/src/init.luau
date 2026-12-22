--!strict
--[=[
	@class Tome

	Tome saves data in a DataStore the way git saves code, with commits, undo, transactions and a session lock

	a tome is a book, one page per player or per key. make changes on a page,
	[ServerPage:commit] them, and [ServerPage:save] writes the commits. until the save, a
	commit can be undone, which makes a transaction easy: commit each step, and
	undo the ones before when one fails

	a page is held by one server at a time with a session lock, so nothing writes
	over it. a server that crashed is detected and its pages taken back. the
	schema fills a new page, repairs a loaded one, and refuses a commit that
	breaks it. pages go to their players through Sync: a client gets its page
	with [Tome.client], without the private keys, and reads it but never writes

	```lua
	local Tome = require(path.to.Tome)

	-- server
	local PlayerData = Tome.new("PlayerData")
		:set_schema(PlayerSchema)
		:set_players(true)
		:set_private_keys({ "purchases" })
		:build()

	PlayerData:observe(function(page)
		page:decrement("coins", 50):insert("inventory", "sword")
		local bought = page:commit("buy sword")
		bought:undo()
	end)

	-- client
	local data = Tome.client("PlayerData"):await()
	data:observe("coins", function(coins)
		print(coins)
	end)
	```

	:::info
	the session lock is written with the data: a server that holds a page saves
	the time with each save, and a page not saved for 10 minutes is free. another
	server asks the holder through MessagingService to let go, and takes a page
	whose lock does not move for 20 seconds after it asked
	:::
]=]

const client = require("@self/client")
const tome = require("@self/tome")
const types = require("@self/types")

export type Path = types.Path
export type Key = types.Key
export type CommitState = types.CommitState
export type CloseReason = types.CloseReason
export type Reason = types.Reason
export type Change = types.Change
export type Metadata = types.Metadata
export type Commit = types.Commit
export type Draft = types.Draft
export type Builder<T> = types.Builder<T>
export type Tome<T> = types.Tome<T>
export type ServerPage<T> = types.ServerPage<T>
export type ClientPage<T> = types.ClientPage<T>

--[=[
	@within Tome
	@type Path string | { any }

	where a value is in the data: `"settings/music"` or `{ "settings", "music" }`,
	the same thing. the table form takes a key with a `/` in it
]=]

--[=[
	@within Tome
	@type Key Player | number | string

	what a page is opened by: a `Player`, a `UserId`, or a key in a tome without
	players
]=]

--[=[
	@within Tome
	@type Reason "refused" | "busy" | "newer" | "datastore" | "budget" | "closed" | "removed" | "applied"

	why a call failed. `"refused"`: a commit breaks the schema. `"busy"`: another
	server holds the page. `"newer"`: a newer version of the game saved it.
	`"datastore"`: the DataStore failed after its retries. `"budget"`: the
	request budget ran out. `"closed"`: the page closed first. `"removed"`: the
	page was wiped. `"applied"`: a commit with this id was applied already
]=]

--[=[
	@within Tome
	@type CloseReason "left" | "removed" | "closed"

	why a page closed: its player left, it was wiped with [Tome:remove], or it
	was closed by [ServerPage:close], the shutdown, or another server
]=]

--[=[
	@within Tome
	@interface Metadata
	.created number -- the time of the first save
	.opens number -- how many times the page was opened
	.version number -- the version the data is at
	.user_ids { number } -- the players the data belongs to

	what a page knows about itself
]=]

--[=[
	@within Tome
	@interface Change
	.kind "set" | "update" | "increment" | "decrement" | "insert" | "remove" | "reset"
	.path { any }
	.value any
	.index number?

	one change of a commit
]=]

const Tome = {}

--[=[
	@within Tome
	@function new
	@param name string
	@param scope string?
	@return Draft
	@server
	@error "Tome.new takes a name of 1 to 50 characters" -- the name is not a string, or is empty or too long

	returns a draft of the tome named `name`, which is the name of its
	DataStore. `scope` keeps a test place apart from the real one. give it a
	schema with [Draft:set_schema], then [Builder:build] it

	```lua
	local Clans = Tome.new("Clans"):set_schema(ClanSchema):build()
	```
]=]
function Tome.new(name: string, scope: string?): Draft
	return tome.new(name, scope)
end

--[=[
	@within Tome
	@function save
	@param pages { ServerPage }
	@return Future<boolean>
	@server
	@error "Tome.save takes at most 20 pages" -- more than 20 pages
	@error "Tome.save got the page, which is closed" -- a page is closed

	saves the commits of every page, or of none: each page gets what it will
	hold, then a journal says the save happened, then each page takes it. a
	server that dies on the way is finished by the next open of any of the pages
]=]
function Tome.save(pages: { ServerPage<any> }): types.Future<boolean>
	return tome.save(pages :: any)
end

--[=[
	@within Tome
	@function transaction
	@param pages { ServerPage }
	@param callback () -> (boolean?, string?)
	@param id string?
	@return Future<boolean, string?>
	@server
	@error "Tome.transaction got the page with changes not committed" -- commit or discard them first

	runs `callback`, commits what it changed on each page, and saves the pages
	together with [Tome.save]. an error, a `false`, a refused commit or a failed
	save undoes all of it. while it runs, its pages are not saved, so an
	autosave or a player leaving cannot keep half of it. an `id` applies it once

	```lua
	local ok, reason = Tome.transaction({ seller, buyer }, function()
		if not table.find(seller:get_value("inventory"), item) then
			return false, "the seller no longer has it"
		end
		buyer:decrement("coins", price):insert("inventory", item)
		seller:remove("inventory", item):increment("coins", price)
		return true
	end):await()
	```
]=]
function Tome.transaction(pages: { ServerPage<any> }, callback: () -> ...any, id: string?): types.Future<boolean, string?>
	return tome.transaction(pages :: any, callback, id)
end

--[=[
	@within Tome
	@function client
	@param name string
	@param key Key?
	@return Future<ClientPage>
	@client
	@error "Tome.client is for clients" -- called on the server

	returns the page `key` of the tome `name` once the server sent it: the page
	of the local player without a key, the shared keys of another player, or a
	page the server replicated to this player

	```lua
	local data = Tome.client("PlayerData"):await()
	data:observe("coins", function(coins)
		print(coins)
	end)
	```
]=]
function Tome.client(name: string, key: Key?): types.Future<ClientPage<any>>
	return client.find(name, key) :: any
end

--[=[
	@within Tome
	@function is
	@param value any
	@return boolean

	returns whether `value` is a tome
]=]
function Tome.is(value: any): boolean
	return tome.is(value)
end

return Tome

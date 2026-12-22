# Tome, API proposal

draft to edit. delete this file once the API is settled

Tome saves data in a DataStore the way git saves code. a tome is a book, one page per player or per key: you
make changes on a page, `commit` them, and `save` pushes the commits. until the save, any commit can be
undone, which is what makes a transaction easy: commit each step, and if one fails, undo the ones before it

one server holds a page at a time, so nothing can overwrite it: what you commit is what is saved, with no
conflict to handle. a page is opened with a `Future`, or followed with an observer

```lua
local PlayerData = Tome.new("PlayerData")
	:set_schema(PlayerSchema)
	:set_players(true)
	:build()

PlayerData:observe(player, function(page)
	page:decrement("coins", 50):insert("inventory", "sword")
	local bought = page:commit("buy sword")   -- a Commit, or nil and why

	bought:undo()                             -- back to before it, as long as it isn't saved
	page:save()                               -- the commits left are final
end)
```

## Tome

the schema is the shape of the data and its rules, written once: its defaults fill a new page, a load repairs
what is missing or wrong, a commit that breaks it is refused, and replication encodes it with Lync

```lua
local Tome = require(ReplicatedStorage.Packages.Tome)

local PlayerSchema = Schema.struct({
	coins = Schema.int(0):default(0),                    -- a commit that takes it under 0 is refused
	level = Schema.int(1, 100):default(1),
	inventory = Schema.array(Schema.string(), 0, 50),    -- 50 items at most
	settings = Schema.struct({ music = Schema.boolean():default(true) }),
	purchases = Schema.array(Schema.string()),
})

-- the name of the DataStore, and a scope to keep a test place apart from the real one
local PlayerData = Tome.new("PlayerData", scope?)
	:set_schema(PlayerSchema)       -- first and required: it gives the type of the data
	:set_players(true)              -- a page per player: opened when they join, closed when they leave, kicked if it fails
	:set_version(2)                 -- saved with the data
	:add_migration(2, function(data) -- takes data saved at version 1 to version 2
		data.coins = data.gold
		data.gold = nil
	end)
	:set_private_keys({ "purchases" })          -- never leaves the server
	:set_shared_keys({ "level" })               -- every player sees it, not only the owner
	:set_autosave(60)               -- seconds between saves, default 60
	:set_ids_kept(100)              -- commit ids kept to apply each one once, default 100
	:set_kick_message(function(reason) -- what a player sees when their page can't open
		return `your data could not load ({reason}), rejoin in a moment`
	end)
	:set_mock(true)                 -- keeps everything in memory, the default when Studio has no API access
	:build()                        -- the Tome

local Clans = Tome.new("Clans"):set_schema(ClanSchema):build()   -- no players: pages by key, opened by hand
```

`Tome.new` gives a builder, and `build` gives the tome: the setters are on the builder only, so nothing changes
once pages open. `build` checks it all and throws at start: no schema, a gap in the migrations, a private or
shared key that is not in the schema, a name built twice

## Pages

a page is opened by a `Player`, a `UserId` or a key, the same way. two calls, nothing else:

```lua
-- a Future: the page once it is open on this server. gives the one already open or opening
PlayerData:open(player)               -- Future<ServerPage>
PlayerData:open(123456)               -- the player is offline: this server holds the page until it closes
Clans:open("clan_42")

-- held by another server: the Future waits until that server closes it. Future:timeout stops waiting
Clans:open("clan_42"):timeout(10):await()

-- an observer: called with the page when it opens, right away if it already is. what the
-- callback returns is cleaned when the page closes, with Void
PlayerData:observe(player, function(page)
	return page:observe("coins", function(coins)
		leaderstats.Coins.Value = coins
	end)
end)

PlayerData:observe(function(page) end) -- every page, the ones of every player
```

a page is closed by its tome when its player leaves, or by `page:close()` for the others. closing saves it and
lets another server open it. `page:close_after_save()` closes it at its next save instead, for a page opened
for someone who is not here

a page saved by a newer version of the game does not open on an older server: it fails with `"newer"`, and
in a tome with players, the player is kicked. an old server never writes over data it doesn't know

## Changes

```lua
-- a path is "settings/music" or { "settings", "music" }, the same thing. one level is
-- "coins" or { "coins" }. the table form takes a key that has a / in it
page:get_value("settings/music")      -- the value at the path
page:get_data()                       -- the whole data, typed: page:get_data().settings.music is a boolean

-- every write returns the page, so they chain. get_value sees them, nothing else does yet
page:set(path, value)
page:update(path, function(value) return value end)
page:increment(path, amount)
page:decrement(path, amount)
page:insert(path, value, index?)
page:remove(path, index_or_value)
page:reset(path)                      -- back to the default of the schema

page:has_changes()                    -- true while there are changes not committed
page:discard()                        -- drops them
```

## Commits

```lua
local commit, reason = page:commit(name?, id?)
```

`commit` checks the changes against the schema. when they pass, it groups them in a `Commit`, and observers
and replication run once for the whole group. when they don't, the changes are dropped and it returns nil and why

```lua
commit:undo()                         -- undoes this commit and every one after it. false once saved
commit:get_name()                     -- "buy sword", or nil
commit:get_id()                       -- given, or made up: the same id is never applied twice
commit:get_changes()                  -- { { kind = "decrement", path = { "coins" }, value = 50 }, ... }
commit:get_state()                    -- "pending" | "saved" | "undone"

page:commits()                        -- { Commit }, the ones not saved yet, oldest first
page:undo()                           -- undoes the last one, same as page:commits()[n]:undo()
```

- undoing a commit undoes the ones after it too, since they were made on top of it
- an `id` makes a commit safe to send again: pass `receipt.PurchaseId` for anything paid with Robux. a page
  keeps the last `set_ids_kept` ids

## Save

```lua
page:save()                           -- Future<boolean>: writes the commits, the changes not committed stay
Tome.save({ seller, buyer })          -- Future<boolean>: the commits of every page are saved, or none are
```

- changes not committed when `save` runs are not saved. Studio warns with the trace of the first one
- the autosave, the close and the server shutdown are the same `save`

## Transactions

```lua
local ok, reason = Tome.transaction({ seller, buyer }, function()
	if not table.find(seller:get_value("inventory"), item) then
		return false, "the seller no longer has it"
	end
	buyer:decrement("coins", price):insert("inventory", item)   -- the schema refuses coins under 0, or a full inventory
	seller:remove("inventory", item):increment("coins", price)
end, id?):await()                     -- (boolean, string?)
```

the changes made in the callback are committed on each page, then saved together. an error, a `false`, a
refused commit or a failed save undoes all of them. while it runs, its pages are not saved, so an autosave
or a player leaving can't keep half of it

the pages must be open on this server. a player on another server can't trade, an offline one can: open
their page first

a server that dies in the middle of the save is finished by the next open of any of the pages: the save
writes a journal first, then each key

## Without opening

```lua
PlayerData:view(key)                  -- Future<Data?>, one read, the page open somewhere or not
PlayerData:edit(key, function(page)   -- Future<boolean, string?>, changes on a page this server doesn't hold
	page:increment("coins", 100)
end, id?)
PlayerData:did_save(key, id)          -- Future<boolean>, whether a commit with this id was saved
PlayerData:remove(key)                -- Future<()>, wipes it, and closes the page wherever it is open
```

`edit` never writes over the server that holds the page: the commit is left in the page's mail, and that
server commits it at its next save. when no server holds it, `edit` opens it, commits, saves and closes

## Replication

done by our own replica library, made from the one in Studio. a tome only says what goes where:

- in a tome with players, a page goes to its player on its own: everything but the private keys
- the shared keys go to every player, so others can show your level
- the private keys never leave the server
- the rest of the pages, clans for example, go to the players you pick

```lua
clan:replicate(members)               -- sends the page to these players, then each commit and undo
clan:add_players(player)
clan:remove_players(player)
clan:unreplicate()
clan:get_players()                    -- { Player }
clan:is_replicated_to(player)
```

## Errors

every call that can fail says why with a reason, never a silent nil:

| reason | when |
| --- | --- |
| `"refused"` | a commit breaks the schema: coins under 0, an array past its max, a wrong type |
| `"busy"` | the page is held by another server, and the wait ran out |
| `"newer"` | the page was saved by a newer version of the game |
| `"datastore"` | the DataStore failed, after its retries |
| `"budget"` | the DataStore request budget ran out |
| `"closed"` | the page closed before the call ended |
| `"removed"` | the page was wiped with `remove` |
| `"applied"` | a commit with this id was applied already |

```lua
-- every failure of every page of the tome, for logs and analytics
PlayerData.failed:connect(function(key, reason, message)
	warn(`PlayerData {key}: {reason}, {message}`)
end)
```

a mistake in the code throws right away instead: a write on a closed page, a setter after the first page
opened, a path that is not in the schema, `Tome.client` on the server, `open` on the client

## Purchases

```lua
MarketplaceService.ProcessReceipt = function(receipt)
	local page = PlayerData:open(receipt.PlayerId):catch(function() end):await()
	if not page then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	page:increment("coins", 100):commit("100 coins", receipt.PurchaseId)
	if not page:get_player() then
		page:close_after_save()       -- they left: let the server they join open it
	end
	return if page:save():await()
		then Enum.ProductPurchaseDecision.PurchaseGranted
		else Enum.ProductPurchaseDecision.NotProcessedYet
end
```

## ServerPage

```lua
page:get_key()                        -- "123456"
page:get_player()                     -- Player? the player of the page, in a tome with players
page:get_metadata()                   -- { created, opens, version, user_ids }
page:close()                          -- Future<boolean>: saves and lets another server open it
page:close_after_save()               -- closes it at its next save
page:is_open()                        -- false once closed

page:observe(path, function(new, old) end)            -- Connection, called right away, then on every commit and undo
page:observe_data(function(new, old) end)             -- the whole data
page:observe_inserted(path, function(value, index) end) -- an array, each insert
page:observe_removed(path, function(value, index) end)  -- an array, each remove
page:atom(path)                       -- Atom bound to the path: setting it changes and commits

page.saved                            -- Signal<{ Commit }>
page.closed                           -- Signal<"left" | "removed" | "closed">
```

## Client

```lua
local data = Tome.client("PlayerData"):await()             -- the page of the local player
local other = Tome.client("PlayerData", player):await()    -- the shared keys of another player
local clan = Tome.client("Clans", "clan_42"):await()       -- a page replicated to this player

data:get_value("coins")
data:get_data()
data:observe("settings/music", function(music) end)
data:observe_inserted("inventory", function(item, index) end)
data:atom("coins")                    -- read only
```

## Built on

nothing but the DataStore and MessagingService: Tome holds its own session lock. the lock is saved in the record,
with the time of the last save. a lock not saved for 10 minutes is free. else the opener asks the holder through
MessagingService to let go: a live holder closes the page or saves it, which moves the time of its lock. a lock
that does not move for 20 seconds after asking belongs to a server that is gone, and is taken. a holder that lost
its lock finds out at its next save, and closes the page

the DataStore layer, one pcall per request, retries, the request budget, reads that skip the cache and user ids
on writes, follows Ledger by XoifaiI (MIT, https://github.com/XoifaiI/Ledger)

## Questions

- typed paths, `get_value("settings/music")` as a `boolean`: a type function gives it when the data type is known,
  but with a generic `ServerPage<T>`, luau-lsp 1.69 widens the string to `string` first. `get_data()` is typed meanwhile

settled: the scope is the scope of the DataStore, `Tome.save` takes 20 pages at most, and replication is Sync

## Types

```lua
export type Path = string | { string }   -- "settings/music" or { "settings", "music" }
export type Key = Player | number | string
export type CommitState = "pending" | "saved" | "undone"
export type CloseReason = "left" | "removed" | "closed"
export type Reason = "refused" | "busy" | "newer" | "datastore" | "budget" | "closed" | "removed" | "applied"

export type Change = {
	kind: "set" | "update" | "increment" | "decrement" | "insert" | "remove" | "reset",
	path: { string },
	value: any,
}

export type Metadata = {
	created: number,                  -- os.time of the first save
	opens: number,                    -- how many times it was opened
	version: number,                  -- the version the data is at
	user_ids: { number },             -- the players the data belongs to, for GDPR
}

export type Commit = {
	undo: (self: Commit) -> boolean,
	get_name: (self: Commit) -> string?,
	get_id: (self: Commit) -> string,
	get_changes: (self: Commit) -> { Change },
	get_state: (self: Commit) -> CommitState,
}

-- what Tome.new gives: set_schema comes first, it decides the type of the data. one type can't
-- turn Builder<T> into Builder<S>, Luau refuses a recursive type used with other parameters
export type Draft = {
	set_schema: <T>(self: Draft, schema: Schema<T>) -> Builder<T>,
}

export type Builder<T> = {
	set_players: (self: Builder<T>, players: boolean) -> Builder<T>,
	set_version: (self: Builder<T>, version: number) -> Builder<T>,
	add_migration: (self: Builder<T>, version: number, migrate: (data: any) -> ()) -> Builder<T>,
	set_private_keys: (self: Builder<T>, paths: { Path }) -> Builder<T>,
	set_shared_keys: (self: Builder<T>, paths: { Path }) -> Builder<T>,
	set_autosave: (self: Builder<T>, seconds: number) -> Builder<T>,
	set_ids_kept: (self: Builder<T>, count: number) -> Builder<T>,
	set_kick_message: (self: Builder<T>, message: (reason: Reason) -> string) -> Builder<T>,
	set_mock: (self: Builder<T>, mock: boolean) -> Builder<T>,
	build: (self: Builder<T>) -> Tome<T>,
}

export type Tome<T> = {
	failed: Signal<string, Reason, string>,

	get_name: (self: Tome<T>) -> string,
	get_scope: (self: Tome<T>) -> string?,
	get_schema: (self: Tome<T>) -> Schema<T>,

	-- pages
	open: (self: Tome<T>, key: Key) -> Future<ServerPage<T>>,
	observe: ((self: Tome<T>, key: Key, callback: (page: ServerPage<T>) -> Void.Item?) -> Connection)
		& ((self: Tome<T>, callback: (page: ServerPage<T>) -> Void.Item?) -> Connection),

	-- without opening
	view: (self: Tome<T>, key: Key) -> Future<T?>,
	edit: (self: Tome<T>, key: Key, callback: (page: ServerPage<T>) -> (), id: string?) -> Future<boolean, Reason?>,
	did_save: (self: Tome<T>, key: Key, id: string) -> Future<boolean>,
	remove: (self: Tome<T>, key: Key) -> Future<()>,
}

export type ServerPage<T> = {
	saved: Signal<{ Commit }>,
	closed: Signal<CloseReason>,

	-- reads
	get_value: (self: ServerPage<T>, path: Path) -> any,
	get_data: (self: ServerPage<T>) -> T,

	-- changes
	set: (self: ServerPage<T>, path: Path, value: any) -> ServerPage<T>,
	update: (self: ServerPage<T>, path: Path, callback: (value: any) -> any) -> ServerPage<T>,
	increment: (self: ServerPage<T>, path: Path, amount: number) -> ServerPage<T>,
	decrement: (self: ServerPage<T>, path: Path, amount: number) -> ServerPage<T>,
	insert: (self: ServerPage<T>, path: Path, value: any, index: number?) -> ServerPage<T>,
	remove: (self: ServerPage<T>, path: Path, index_or_value: any) -> ServerPage<T>,
	reset: (self: ServerPage<T>, path: Path) -> ServerPage<T>,
	has_changes: (self: ServerPage<T>) -> boolean,
	discard: (self: ServerPage<T>) -> (),

	-- commits
	commit: (self: ServerPage<T>, name: string?, id: string?) -> (Commit?, Reason?),
	commits: (self: ServerPage<T>) -> { Commit },
	undo: (self: ServerPage<T>) -> boolean,

	-- the DataStore
	save: (self: ServerPage<T>) -> Future<boolean>,
	close: (self: ServerPage<T>) -> Future<boolean>,
	close_after_save: (self: ServerPage<T>) -> ServerPage<T>,
	is_open: (self: ServerPage<T>) -> boolean,
	get_key: (self: ServerPage<T>) -> string,
	get_player: (self: ServerPage<T>) -> Player?,
	get_metadata: (self: ServerPage<T>) -> Metadata,

	-- following
	observe: (self: ServerPage<T>, path: Path, callback: (new: any, old: any?) -> ()) -> Connection,
	observe_data: (self: ServerPage<T>, callback: (new: T, old: T?) -> ()) -> Connection,
	observe_inserted: (self: ServerPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	observe_removed: (self: ServerPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	atom: (self: ServerPage<T>, path: Path) -> Atom<any>,

	-- replication, for a page without a player
	replicate: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	add_players: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	remove_players: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	unreplicate: (self: ServerPage<T>) -> ServerPage<T>,
	get_players: (self: ServerPage<T>) -> { Player },
	is_replicated_to: (self: ServerPage<T>, player: Player) -> boolean,
}

-- what the client gets: reads and follows, writes nothing
export type ClientPage<T> = {
	get_value: (self: ClientPage<T>, path: Path) -> any,
	get_data: (self: ClientPage<T>) -> T,
	observe: (self: ClientPage<T>, path: Path, callback: (new: any, old: any?) -> ()) -> Connection,
	observe_data: (self: ClientPage<T>, callback: (new: T, old: T?) -> ()) -> Connection,
	observe_inserted: (self: ClientPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	observe_removed: (self: ClientPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	atom: (self: ClientPage<T>, path: Path) -> Atom<any>,
}

-- the module
return {
	new: (name: string, scope: string?) -> Draft,
	save: (pages: { ServerPage<any> }) -> Future<boolean>,
	transaction: (pages: { ServerPage<any> }, callback: () -> (boolean?, string?), id: string?) -> Future<boolean, string?>,
	client: <T>(name: string, key: Key?) -> Future<ClientPage<T>>,   -- client
	is: (value: any) -> boolean,
}
```

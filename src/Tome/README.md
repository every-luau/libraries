# Tome

Tome saves data in a DataStore the way git saves code, with commits, undo, transactions and a session lock

a tome is a book, one page per player or per key. you make changes on a page, `commit` them, and `save` writes the commits. until the save, a commit can be undone, which makes a transaction easy: commit each step, and undo the ones before when one fails. one server holds a page at a time, so nothing writes over it. the schema fills a new page, repairs a loaded one, and refuses a commit that breaks it

**[Documentation](https://every-luau.github.io/tome)**

## Installation

```toml
[dependencies]
Tome = { name = "every/tome", version = "^0.0.1" }
```

```sh
embr install
```

installs [Atom](https://every-luau.github.io/atom), [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Schema](https://every-luau.github.io/schema), [Signal](https://every-luau.github.io/signal), [Sync](https://every-luau.github.io/sync), [Thread](https://every-luau.github.io/thread) and [Void](https://every-luau.github.io/void) with it

## Server

a tome is made once, at start, with a builder. the schema comes first: it gives the type of the data, fills a new page, repairs a loaded one, and refuses a commit that breaks it. `build` checks it all and throws on a mistake

```lua
local Tome = require(ReplicatedStorage.Packages.Tome)

local PlayerData = Tome.new("PlayerData")
	:set_schema(Schema.struct({
		coins = Schema.int(0):default(0),
		level = Schema.int(1, 100):default(1),
		inventory = Schema.array(Schema.string(), 0, 50),
		purchases = Schema.array(Schema.string()),
	}))
	:set_players(true) -- a page per player
	:set_private_keys({ "purchases" }) -- never sent to a client
	:set_shared_keys({ "level" }) -- sent to every player
	:build()
```

with `set_players`, a page opens when its player joins and closes when they leave, and the player is kicked when it cannot open. `observe` calls back with each page, and what it returns is cleaned when the page closes

```lua
PlayerData:observe(function(page)
	page:decrement("coins", 50):insert("inventory", "sword")
	local bought, reason = page:commit("buy sword") -- nil and "refused" under 0 coins or past 50 items

	bought:undo() -- back to before it, as long as it is not saved
	page:save() -- the autosave, a player leaving and the shutdown save too
end)
```

other pages open by key with `open`, which returns a `Future`. a transaction changes several pages at once

```lua
local seller, buyer = PlayerData:open(seller):await(), PlayerData:open(buyer):await()

-- both pages change, or neither does, even when the server dies during the save
local ok, reason = Tome.transaction({ seller, buyer }, function()
	buyer:decrement("coins", price):insert("inventory", item)
	seller:remove("inventory", item):increment("coins", price)
end):await()

-- a page another server holds or nobody holds: the changes wait in its mail, or are written right away
PlayerData:edit(friend_id, function(page)
	page:increment("coins", 100)
end, gift_id)
```

an `id` given to `commit`, `edit` or `transaction` applies it once, so a receipt sent twice gives the coins once: pass `receipt.PurchaseId`

## Client

a client never writes: it reads the pages the server sends and follows each commit. `Tome.client` returns a `Future` of the page

```lua
local Tome = require(ReplicatedStorage.Packages.Tome)

-- the page of the local player, without the private keys
local data = Tome.client("PlayerData"):await()

print(data:get_value("coins"), data:get_data().level)
data:observe("coins", function(coins)
	label.Text = `{coins} coins`
end)
data:observe_inserted("inventory", function(item, index) end)

-- another player: only the shared keys
local other = Tome.client("PlayerData", player):await()
other:observe("level", function(level) end)

-- a page without a player, sent with page:replicate(players) on the server
local clan = Tome.client("Clans", "clan_42"):await()
```

clients only see committed data: a change that is not committed, or a commit refused by the schema, never reaches them, and an undo before the save sends the old values back

## The session lock

Tome holds its own lock, with nothing but the DataStore and MessagingService. the lock is saved with the data, with the time of the last save, and a lock not saved for 10 minutes is free. another server asks the holder to let go: a live holder closes the page or saves it, and a lock that does not move for 20 seconds after asking belongs to a server that is gone, so it is taken. a holder that lost its lock finds out at its next save, and closes the page

in Studio without API access, pages are kept in memory

## Credits

the DataStore layer, one pcall per request, retries, the request budget, reads that skip the cache and user ids on writes, follows [Ledger](https://github.com/XoifaiI/Ledger) by XoifaiI, under the MIT license

## License

MIT

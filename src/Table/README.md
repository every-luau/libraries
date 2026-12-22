# Table

Table has Array, Dictionary and Set objects, and functions that copy, compare, reconcile, sort and print plain tables

`Table.array`, `Table.dictionary` and `Table.set` make objects whose methods change them in place and chain. the functions on `Table` itself work on plain tables, return a new table and leave the one they get as it is. callbacks get `(value, key)`, where the key of an array is its index. built on [TableUtil](https://github.com/Sleitnick/RbxUtil) by Stephen Leitnick and repr by Ozzypig

**[Documentation](https://every-luau.github.io/table)**

## Installation

```toml
[dependencies]
Table = { name = "every/table", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Table = require(ReplicatedStorage.Packages.Table)

-- an Array reads like a table: array[1], #array, for index, value in array
local queue = Table.array({ "alice", "bob" })
queue:push("carl", "dana"):remove_value("bob")
print(queue) --> Array { "alice", "carl", "dana" }

-- a method that changes the type returns any, annotate it
local names: Table.Array<string> = queue:map(string.upper)

-- keys of a Dictionary never hide its methods, even one named get
local stats = Table.dictionary({ kills = 0, deaths = 0 })
stats:set("kills", stats:get("kills") + 1)

for name, value in stats do
	print(name, value)
end

local ranking = Table.dictionary(scores):entries():sort(function(a, b)
	return a.value > b.value
end)

-- a Set checks a value in the same time whatever its size
local owned = Table.set({ "sword", "shield" })
local missing = Table.set(SHOP_ITEMS):difference(owned)

-- weak tables: an entry leaves once nothing else holds its key
local openers: { [Door]: string } = Table.weak("keys")
local names = Table.weak_dictionary("keys") :: Table.Dictionary<Door, string>
local seen = Table.weak_set() :: Table.Set<Door>

-- plain tables: saved data that gains the keys the template got since
local data = Table.reconcile(saved, { coins = 0, settings = { music = true } })

-- only what changed, to send as little as possible
local changes = Table.difference(data, before)

-- the same maps on every server, changing every hour
local maps = Table.sample(MAPS, 3, Random.new(Clock.period(Clock.HOUR)))

print(Table.repr(data))
--> {
-->     coins = 50,
-->     settings = {
-->         music = false
-->     }
--> }
```

## License

MIT

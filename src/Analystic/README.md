# Analystic

Analystic logs economy, funnel, journey and custom events to AnalyticsService, and follows currencies saved with Tome

the hard part of the Economy dashboard is the DataStore: a flow is only true once it is saved, and it needs the balance right after it. `AnalysticCurrency:track` follows a currency in a Tome page, holds each change until the save that writes it, drops it when it is undone, and sends it with its balance. the rest checks what Roblox would drop without a word: more than 10 currencies, 100 event names or 10 funnels, a negative amount, an unknown step, a field that is not declared

**[Documentation](https://every-luau.github.io/analystic)**

## Installation

```toml
[dependencies]
Analystic = { name = "every/analystic", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection) and [Person](https://every-luau.github.io/person) with it. Tome is not needed: `track` takes any page that works like a Tome page

## Server

AnalyticsService only takes events from the server, so everything but the client half of a progress runs there

### Economy

```lua
local Analystic = require(ReplicatedStorage.Packages.Analystic)

local Coins = Analystic.currency("Coins"):set_fields({ "Map" })

-- each commit that changes coins is sent once saved, with the balance after it
PlayerData:observe(function(page)
	return Coins:track(page, "coins")
end)

-- a sink of 80 Coins in the Shop, sent at the next save, dropped if undone first
local bought = page:decrement("coins", 80):insert("inventory", "sword"):commit("buy sword")
Analystic.tag(bought, "Shop", "Sword", { Map = "IceCave" })

-- a commit made for you: the next commit of the page takes the tag
Tome.transaction({ seller, buyer }, function()
	Analystic.tag(buyer, "Shop", item)
	Analystic.tag(seller, "Shop", item)
	buyer:decrement("coins", price):insert("inventory", item)
	seller:remove("inventory", item):increment("coins", price)
end)

-- without Tome: log once it is saved, with the balance after
Coins:source(player, 50, data.coins, "Gameplay", "daily_quest")
Coins:sink(player, 80, data.coins, "Shop", "Sword")
```

a commit with no tag is `"Gameplay"`, with the name of the commit as the item sku. changes the mail of `Tome:edit` brings are sent with the save that opens them

### Funnels and events

```lua
local Onboarding = Analystic.onboarding({ "Joined", "First quest", "First win" })
Onboarding:step(player, "Joined") -- once per player

local Shop = Analystic.funnel("Shop", { "Opened", "Viewed item", "Bought" })
local run = Shop:start(player) -- logs "Opened", with a new id
run:step("Viewed item")

local PlantSeed = Analystic.event("PlantSeed"):set_fields({ "Plant" })
PlantSeed:log(player, 1, { Plant = "Cabbage" })

local ZombiesKilled = Analystic.event("ZombiesKilled")
ZombiesKilled:count(player) -- summed and sent as one event every 30 seconds
```

### Journeys

a journey is a funnel that branches: each stage holds the nodes that count as the same progress. set it up on the Creator Hub, in Analytics > Journeys, and give the same stages here, so a node with a typo throws

```lua
local Store = Analystic.journey("StoreCheckout", {
	"OpenedStore",
	{ "ViewedSword", "ViewedArmor" }, -- either one is the same progress
	"PurchasedItem",
})

-- a journey that repeats: each visit is a trip with its own id
local trip = Store:start(player)
trip:step("OpenedStore")
trip:step("ViewedArmor")

-- a journey a player goes through once
Tutorial:step(player, "PickedSword")
```

### How far players get

```lua
-- what the server knows itself, like how far a player went in a level
LevelProgress:report(player, distance / length)
LevelProgress:finish(player)
```

the server keeps the furthest share of each view and logs it once, when it ends or the player leaves: a custom event whose value is the percent, with a `Reached - 40%` field in steps of 10 (`set_step` changes it). the dashboard gives the average, and how many players stopped at each step

## Client

a client reports how far its player gets in a progress, and the server logs it. declare the progress in a module both sides require

```lua
local ShopScroll = Analystic.progress("ShopScroll")

-- follows the scroll while the shop is open
local following = ShopScroll:follow(shop.Items)
shop.Close.Activated:Connect(function()
	following:disconnect() -- the view ended: the server logs the furthest point, like 40
end)

-- or by hand, with the share alone: the server hears it within a quarter second
ShopScroll:report(0.4)
ShopScroll:finish()
```

## Studio

AnalyticsService records nothing in Studio, only on the servers of a published game. `Analystic.set_verbose(true)` prints each event instead, to check them while testing

## License

MIT

# Transaction

Transaction sells developer products, passes, subscriptions and Roblox Plus, and gives rewards for ads, with the server deciding everything

the same calls work on both sides. the server says what each product gives and who owns what, from the receipts and the answers of Roblox. a client shows prompts and prices, and cannot claim that anything was bought

**[Documentation](https://every-luau.github.io/transaction)**

## Installation

```toml
[dependencies]
Transaction = { name = "every/transaction", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Person](https://every-luau.github.io/person), [Ratelimit](https://every-luau.github.io/ratelimit), [Retryer](https://every-luau.github.io/retryer), [Signal](https://every-luau.github.io/signal) and [Void](https://every-luau.github.io/void) with it

## Products

set every product up on the server as soon as it starts: Roblox sends the receipts of past purchases when a player joins

```lua
local Transaction = require(ReplicatedStorage.Packages.Transaction)

-- saved data, with the Tome library. the id of the purchase is saved with it,
-- so a receipt sent twice, or to two servers, gives once
Transaction.product(123456):set_tome(PlayerData, function(page, purchase)
	page:increment("coins", 100)
end)

-- something that only lasts in this server
Transaction.product(123457):set_handler(function(purchase)
	return revive(purchase.player) -- true once it is given
end)

Transaction.failed:connect(function(purchase, why)
	warn(purchase.id, why) -- Roblox sends it again later
end)
```

```lua
-- client
local coins = Transaction.product(123456)

price.Text = coins:get_info():await().display_price
button.Activated:Connect(function()
	-- true once the server gave it, false when the prompt is closed
	if coins:prompt():await() then
		play_confetti()
	end
end)
```

a product set up here takes its own receipts only. the others still go to the `ProcessReceipt` of the game

## Passes, subscriptions and Roblox Plus

they work the same way. the callback runs for who owns it already and for who buys it now

```lua
local vip = Transaction.pass(654321)
local club = Transaction.subscription("EXP-11111111")
local plus = Transaction.plus()

vip:observe(function(player, void)
	void:add(give_tag(player, "VIP"))
end)

print(club:is_owned(player):await())
print(club:get_status(player):await().is_renewing) -- server only
```

```lua
-- client
lock.Visible = not vip:is_owned():await()
vip:prompt()
club:prompt_cancel()
```

call `Transaction.subscription` on the server too: only the server can read it, and it tells the clients

## Ads

an ad gives a product, by the same receipt as when it is bought

```lua
-- server
Transaction.ad(123456):set_rule(function(player)
	return not in_round(player)
end)

-- client
local ad = Transaction.ad(123456)
ad_button.Visible = ad:is_available():await()
ad_button.Activated:Connect(function()
	ad:show():catch(warn)
end)
```

## License

MIT

# Chat

Chat adds tags with gradients, commands, channels, system messages and mutes to the TextChatService chat

tags show before the name of a player, in a color or a gradient, with the name and the text of their messages in a color. commands read typed arguments and answer the player. channels are TextChannels of their own, like a party, with a prefix before their messages. system messages go to a player, the server or every server. a mute stops a player from sending in every channel

**[Documentation](https://every-luau.github.io/chat)**

## Installation

```toml
[dependencies]
Chat = { name = "every/chat", version = "^0.0.1" }
```

```sh
embr install
```

installs [Broadcast](https://every-luau.github.io/broadcast), [Future](https://every-luau.github.io/future), [Gradient](https://every-luau.github.io/gradient), [Person](https://every-luau.github.io/person), [Schema](https://every-luau.github.io/schema) and [Thread](https://every-luau.github.io/thread) with it

## Usage

### Tags and channels

build them in a module the server and the clients both require: the server decides who has a tag and who is in a channel, each client draws them

```lua
-- ReplicatedStorage/ChatSetup
local Chat = require(ReplicatedStorage.Packages.Chat)

Chat.tag("VIP")
	:set_gradient("Gold")
	:set_priority(1)
	:set_rule(function(player)
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, VIP_PASS)
	end)
	:build()

Chat.tag("Staff")
	:set_text("[Staff]")
	:set_color(Color3.fromRGB(255, 80, 80))
	:set_name_color(Color3.fromRGB(255, 200, 200))
	:set_priority(2)
	:set_rule(function(player)
		return player:GetRankInGroupAsync(GROUP_ID) >= 200
	end)
	:build()

return {
	Party = Chat.channel("Party"):set_prefix("[Party]"):set_color(Color3.fromRGB(120, 200, 255)):build(),
}
```

a rule runs on the server when a player joins, and again with `Chat.refresh(player)`. without a rule, `give` and `take` hand out the tag, like after a purchase. `set_gradient` takes a palette of [Gradient](https://every-luau.github.io/gradient) such as `"Gold"` or `"Rainbow"`, a ColorSequence, or two Color3

```lua
-- server
Party:add(player)
Party:remove(player)

-- client
Party:focus() -- what this player writes goes to the party
Chat.focus() -- back to the general channel
```

### Commands

commands are built on the server. an argument is a `"string"`, a `"text"` that takes the rest of the message, a `"number"`, an `"integer"`, a `"boolean"` or a `"player"`, found by the start of their name or display name, or `me`

```lua
Chat.command("give")
	:set_aliases({ "g" })
	:set_permission(is_admin)
	:add_arg("target", "player")
	:add_arg("amount", "integer")
	:add_arg("reason", "text", true)
	:set_callback(function(player, args)
		give_coins(args.target, args.amount)
		return `gave {args.amount} coins to {args.target.DisplayName}`
	end)
	:build()
```

the player gets the text the callback returns. a missing or wrong argument, a refused permission or a callback that errors gets them an answer too, like `missing amount, use /give <target> <amount> [reason]`

### System messages

```lua
Chat.system("welcome!"):set_color(Color3.fromRGB(120, 255, 120)):send(player)
Chat.system("double coins for an hour"):set_prefix("[Event]"):send() -- every player here
Chat.system("an update is coming"):set_prefix("[Server]"):send_global() -- every server
```

the text shows as it is unless `set_rich(true)`. `set_channel` shows it in a channel instead of `RBXSystem`, and `show` shows it on a client only

### Mutes

```lua
Chat.mute(player, 60)
Chat.is_muted(player) --> true
Chat.unmute(player)
```

## Limits

Chat sets `TextChatService.OnChatWindowAdded` on each client, a callback Roblox keeps one of for the whole game, so do not set it elsewhere. a gradient paints the whole prefix, tags and name, and does not move. `send_global` goes through MessagingService, which delivers on a best effort, and through memory in Studio

## License

MIT

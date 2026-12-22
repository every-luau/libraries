# Friend

Friend tells which players are friends, says when a friend joins and who invited them, sends invites, and makes the avatar of a friend

every friend of a player in the server is followed, now and later. it knows who came from whose invite, opens the invite prompt of Roblox or makes a link, and lists the friends who play in other servers

**[Documentation](https://every-luau.github.io/friend)**

## Installation

```toml
[dependencies]
Friend = { name = "every/friend", version = "^0.0.1" }
```

```sh
embr install
```

installs [Connection](https://every-luau.github.io/connection), [Future](https://every-luau.github.io/future), [Person](https://every-luau.github.io/person), [Retryer](https://every-luau.github.io/retryer), [Signal](https://every-luau.github.io/signal), [Thread](https://every-luau.github.io/thread) and [Void](https://every-luau.github.io/void) with it

## Usage

```lua
local Friend = require(ReplicatedStorage.Packages.Friend)

-- 10% more coins for each friend in the server
Friend.observe_count(player, function(count)
	player:SetAttribute("CoinBoost", 1 + 0.1 * count)
end)

-- someone came, and whether it is thanks to this player
Friend.joined:connect(function(friend, player, invited)
	if invited then
		give_coins(player, 500)
	end
end)

-- each friend here, with a Void cleaned when they leave
Friend.observe(player, function(friend, void)
	void:add(show_friend_tag(friend, player))
end)

print(Friend.are_friends(player, other):await()) --> true
```

## Invites

```lua
local invite = Friend.invite()
	:set_message("play with your friends for a coin boost!")
	:set_data({ room = "castle" })

-- the prompt of Roblox, to pick friends
invite:prompt(player)
-- or a link to share anywhere
invite:share(player)

-- where the friend arrives. they can change the data, so never give a reward for it
local data = Friend.get_invite_data(player)
-- Roblox says who invited them, so this one can be trusted
local inviter = Friend.get_inviter(player)
```

## Every friend, here or not

```lua
-- in every server of the game, now
for _, friend in Friend.get_in_game(player):await() do
	print(friend.user, friend.server_id)
end

-- the UserIds of those who played it one day, for a leaderboard of friends
local ids = Friend.get_played(player):await()

-- an NPC with the avatar of a random friend, nil when they have none
local model, friend = Friend.create_random_character(player):await()
if model then
	model.Name = friend.display_name
	model.Parent = workspace
end
```

## License

MIT

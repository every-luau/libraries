# Every

Small Luau libraries for Roblox, each published on its own as `every/<name>` to [ember](https://luaupm.com).

Documentation: https://every-luau.github.io

| Library | |
| --- | --- |
| [AlphaTween](src/AlphaTween) | AlphaTween plays a tween that hands an eased alpha to a callback, to animate anything. |
| [Analystic](src/Analystic) | Analystic logs economy, funnel, journey and custom events to AnalyticsService, and follows currencies saved with Tome. |
| [Atom](src/Atom) | Atom is a value you set and follow like a stream. |
| [Audio](src/Audio) | Audio plays sounds in 2D or 3D with the audio objects of Roblox, with volume groups, fades and zones. |
| [Badge](src/Badge) | Badge gives badges, checks who owns them and reads their info, with retries and a cache. |
| [BetterScale](src/BetterScale) | BetterScale scales a UIScale with the size of its gui, configured with attributes. |
| [Bootstrapper](src/Bootstrapper) | Bootstrapper requires the modules of a game, inits them in order, then starts them all. |
| [Brio](src/Brio) | Brio holds a value while it is alive, and cleans what was made for it once it dies. |
| [Broadcast](src/Broadcast) | Broadcast sends messages between the servers of a game through MessagingService, checked and packed by a Schema. |
| [Caffeine](src/Caffeine) | Caffeine keeps unanchored parts from falling asleep in Roblox physics. |
| [Chat](src/Chat) | Chat adds tags with gradients, commands, channels, system messages and mutes to the TextChatService chat. |
| [Cieluv](src/Cieluv) | Cieluv converts Color3 to and from CIELUV, and blends colors through it. |
| [Clock](src/Clock) | Clock is a time that moves at a speed, the same on the server and every client. |
| [Connection](src/Connection) | Connection is like Roblox's RBXScriptConnection, but for your own code. |
| [Design](src/Design) | Design builds reactive UI out of props, with streams, atoms, special keys, actions, control flow, keyed lists, springs and tweens. |
| [Device](src/Device) | Device tells what each player plays on and with, live on the client and on the server. |
| [Elo](src/Elo) | Elo rates players from the matches they play against each other. |
| [Feed](src/Feed) | Feed tells how much fun each player has and who is about to leave, and ranks modes, maps or quests by what each player enjoys. |
| [Format](src/Format) | Format writes numbers and times in the language of each player, from 1.5K and 22nd to 3:05 and 5 minutes ago. |
| [Friend](src/Friend) | Friend tells which players are friends, says when a friend joins and who invited them, sends invites, and makes the avatar of a friend. |
| [Future](src/Future) | Future is a value available later, with chaining, combinators and cancellation. |
| [Ghost](src/Ghost) | Ghost keeps an instance on the server, or sends it to one player only, where their client gets it by name. |
| [Global](src/Global) | Global picks one server of the game to lead each role, hands the role over when it closes or crashes, and lists every server. |
| [Gradient](src/Gradient) | Gradient animates UIGradients, with ready presets for text, frames and strokes. |
| [Input](src/Input) | Input turns keys, mouse buttons and gamepad buttons into actions, with chords like Ctrl+C, keys pressed together, sequences, double taps, holds and taps. |
| [Kernel](src/Kernel) | Kernel adds roles, commands and a log on top of the Konsole command console. |
| [Leaderboard](src/Leaderboard) | Leaderboard ranks players on any value saved in a DataStore, with the order you choose, extra data and countries. |
| [Lifecycle](src/Lifecycle) | Lifecycle builds objects whose lifecycle hooks are registered with chainable calls. |
| [Loop](src/Loop) | Loop calls a callback every few seconds, driven by Heartbeat. |
| [Matchmaking](src/Matchmaking) | Matchmaking puts players of every server in a queue, makes fair teams by rating, and sends each match to a server of its own. |
| [Network](src/Network) | Network sends events and questions between the server and clients, checked and packed by a Schema. |
| [Observable](src/Observable) | Observable follows a set of things that come and go, and hands out a Brio for each while it is there. |
| [Observe](src/Observe) | Observe hands out a Brio for every player, character, instance, tag or value, now and later. |
| [Person](src/Person) | Person takes a player as a Player, a User or a UserId, and tells who it is. |
| [Placement](src/Placement) | Placement lets players place objects on a surface with the mouse, touch or a gamepad, on a grid or freely, with a preview on the client and the same check on the server. |
| [Portal](src/Portal) | Portal sends players between the places and the servers of a game, with retries, checked data, reserved servers and a list of every server. |
| [Ratelimit](src/Ratelimit) | Ratelimit limits how many times something can happen per key within an interval. |
| [Region](src/Region) | Region is a box that reports what enters and leaves it, every frame, without physics queries. |
| [Retryer](src/Retryer) | Retryer calls a function again until it stops erroring, with different waits. |
| [Schema](src/Schema) | Schema describes the shape of a value once, to check it, repair it, and turn it into bytes with Lync. |
| [Shake](src/Shake) | Shake shakes the camera with smooth noise, from presets or your own settings, and never makes it drift. |
| [Signal](src/Signal) | Signal is a yield-safe signal whose handlers run on a recycled thread. |
| [Slider](src/Slider) | Slider turns a frame into a slider players drag, for a volume, a sensitivity or any number. |
| [Stream](src/Stream) | Stream follows values over time and builds reactive code out of them. |
| [Sync](src/Sync) | Sync sends data from the server to clients and keeps it up to date, with keys only some players see. |
| [Table](src/Table) | Table has Array, Dictionary and Set objects, and functions that copy, compare, reconcile, sort and print plain tables. |
| [Thread](src/Thread) | Thread runs callbacks on a recycled thread instead of creating a new one per call. |
| [Tome](src/Tome) | Tome saves data in a DataStore the way git saves code, with commits, undo, transactions and a session lock. |
| [Transaction](src/Transaction) | Transaction sells developer products, passes, subscriptions and Roblox Plus, and gives rewards for ads, with the server deciding everything. |
| [Void](src/Void) | Void keeps track of things to clean up, and cleans them all at once. |
| [Weight](src/Weight) | Weight picks random keys from a table of weights, with an optional luck factor. |

## Layout

```
src/<Name>/         one package: src, tests, examples and its ember manifest
template/           what `just new <Name>` copies
scripts/lib.luau    versions, scaffolding and sourcemap, run by the justfile
```

Each library's `fumablox.toml` holds the `title` and `description` shown on the documentation site and in the table above.

Libraries require each other as siblings (`script.Parent.Thread`), the way package managers install them. `just sourcemap` writes a `sourcemap.json` with every library side by side so luau-lsp resolves those requires.

## Commands

Needs [lune](https://github.com/lune-org/lune) (pinned in `ember.toml`) and [just](https://github.com/casey/just).

```sh
just new Name              # scaffold src/Name from the template
just test Signal           # run a library's tests
just test-all              # run every library's tests
just docs Signal           # check its Moonwave docs
just versions              # every library's version
just bump Signal minor     # bump its version
just release Signal patch  # bump, test and publish to ember
```

CI tests and checks the docs of every library on each push, then rebuilds the [documentation site](https://github.com/every-luau/every-luau.github.io).

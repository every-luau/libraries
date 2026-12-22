# Format

Format writes numbers and times in the language of each player, from 1.5K and 22nd to 3:05 and 5 minutes ago

the functions of `Format` write for the locale of the player on a client, and in english on the server. `Format.new` makes a `CustomFormat` with its own settings: a locale, a prefix or suffix, a rounding, decimals, scales. 18 locales are built in, and any Roblox locale id lands on the closest one

**[Documentation](https://every-luau.github.io/format)**

## Installation

```toml
[dependencies]
Format = { name = "every/format", version = "^0.0.1" }
```

```sh
embr install
```

## Usage

```lua
local Format = require(ReplicatedStorage.Packages.Format)

-- numbers
Format.number(1234567.891) --> 1,234,567.89
Format.abbreviate(15300000) --> 15.3M
Format.abbreviate(4.2e19) --> 42Qi, up to Vg (1e63)
Format.percent(0.256) --> 25.6%
Format.ordinal(22) --> 22nd
Format.roman(14) --> XIV
Format.list({ "Alice", "Bob", "Carl" }) --> Alice, Bob and Carl

-- times
Format.clock(3725) --> 1:02:05
Format.countdown(185) --> 3:05
Format.duration(90061) --> 1d 1h
Format.duration_long(90061) --> 1 day 1 hour
Format.relative(last_online - os.time()) --> 3 days ago

-- and back, for what players type
Format.parse("1.5K") --> 1500

-- a formatter with its own settings
local coins = Format.new():set_suffix(" coins"):set_rounding("down")
coins:abbreviate(1999999) --> 1.99M coins

-- on the server, for one player
Format.new(player.LocaleId):abbreviate(2500000) --> 2,5 M in french, 250万 in japanese
```

## Compared to Nevermore

- the locale of the player by default on a client, instead of one to pass on every call
- abbreviations past billions, up to Vg (1e63), then scientific notation, where `tostring` would write `1e+20`
- no `1000K`: a number that rounds up to the next scale takes it
- a `down` rounding for balances, so 999,999 coins never read 1M
- the lakh and the crore of India (`12,34,567`), and no group in a 4 digit number in spanish and polish
- numbers, ordinals, durations and relative times in one package, with the same settings
- `Format.parse`, to read back what the formatter wrote or what a player typed

## Credits

follows NumberLocalizationUtils, the ordinals and the time words of [Nevermore](https://github.com/Quenty/NevermoreEngine) by Quenty

## License

MIT

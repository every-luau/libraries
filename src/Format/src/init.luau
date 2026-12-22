--!strict
--[=[
	@class Format

	Format writes numbers and times in the language of each player, from 1.5K and 22nd to 3:05 and 5 minutes ago

	the functions of `Format` write for the locale of the player on a client,
	and in english on the server. for other settings, a currency or another
	player, make a [CustomFormat] with [Format.new]

	```lua
	local Format = require(path.to.Format)

	Format.number(1234567.891) --> 1,234,567.89
	Format.abbreviate(15300000) --> 15.3M
	Format.percent(0.256) --> 25.6%
	Format.ordinal(22) --> 22nd
	Format.clock(3725) --> 1:02:05
	Format.countdown(185) --> 3:05
	Format.duration(90061) --> 1d 1h
	Format.relative(-300) --> 5 minutes ago
	Format.parse("1.5K") --> 1500

	local coins = Format.new():set_suffix(" coins"):set_rounding("down")
	coins:abbreviate(1999999) --> 1.99M coins

	-- on the server, for one player
	local text = Format.new(player.LocaleId):abbreviate(2500000) --> 2,5 M in french
	```

	the locales are `ar`, `de`, `en`, `en-in`, `es`, `fr`, `id`, `it`,
	`ja`, `ko`, `pl`, `pt`, `ru`, `th`, `tr`, `vi`, `zh-cn` and `zh-tw`. any
	Roblox locale id works: `es-mx` writes like `es`, `zh-cjv` like `zh-cn`,
	and a language Format does not know like `en`

	:::info
	the numbers keep the separators of each language, with a no-break space
	(`"\u{A0}"`) where a language puts a space, so a TextLabel never cuts a
	number in two
	:::

	Credits: [Nevermore](https://github.com/Quenty/NevermoreEngine) by Quenty,
	whose NumberLocalizationUtils, ordinals and time words this one follows
]=]

const formatter = require("@self/formatter")
const locales = require("@self/locales")

export type CustomFormat = formatter.CustomFormat
export type Rounding = formatter.Rounding

local detected: string? = nil

const function detect(): string
	if detected then
		return detected
	end

	local found = "en-us"

	if typeof(game) == "Instance" then
		const ok, id = pcall(function(): string?
			if game:GetService("RunService"):IsClient() then
				return game:GetService("LocalizationService").RobloxLocaleId
			end

			return nil
		end)

		if ok and type(id) == "string" and id ~= "" then
			found = id
		end
	end

	detected = found
	return found
end

--[=[
	@within Format
	@function new
	@param locale string? -- a locale id, the one of the player by default on a client and english on the server
	@return CustomFormat
	@error "new needs a locale id" -- `locale` is not a string or nil

	creates a formatter, changed with its `set_` methods:

	| setting | default | method |
	| --- | --- | --- |
	| locale | the player on a client, english on the server | `set_locale` |
	| most decimals | 2 | `set_decimals` |
	| significant digits | 3 | `set_digits` |
	| rounding | `"nearest"` | `set_rounding` |
	| zeros at the end | dropped | `set_fixed` |
	| text before and after | none | `set_prefix`, `set_suffix` |
	| `+` on gains | no | `set_sign` |
	| scales | the locale ones | `set_scales` |
	| separators | the locale ones | `set_separators` |
	| units of a duration | 2 | `set_units` |

	```lua
	local cash = Format.new():set_prefix("$"):set_decimals(0)
	local french = Format.new("fr-fr")
	```
]=]
const function new(locale: string?): CustomFormat
	if locale ~= nil and type(locale) ~= "string" then
		error(`[Format] new needs a locale id, got {typeof(locale)}`, 2)
	end

	return formatter.create(locale or detect())
end

--[=[
	@within Format
	@function is
	@param value any
	@return boolean

	returns whether `value` is a formatter from [Format.new]
]=]
const is = formatter.is

local default: CustomFormat? = nil

const function get_default(): CustomFormat
	if default == nil then
		default = new()
	end

	return default :: CustomFormat
end

--[=[
	@within Format
	@function get_locale
	@return string

	returns the locale the functions of Format write for, as
	[CustomFormat:get_locale] gives it: the one of the player on a client, `"en"`
	on the server
]=]
const function get_locale(): string
	return get_default():get_locale()
end

--[=[
	@within Format
	@function get_locales
	@return { string }

	returns every locale Format knows, sorted
]=]
const function get_locales(): { string }
	return locales.keys()
end

--[=[
	@within Format
	@function number
	@param value number
	@return string

	writes a number with separators and up to 2 decimals. see
	[CustomFormat:number]

	```lua
	Format.number(1234567.891) --> 1,234,567.89
	Format.number(1e20) --> 100,000,000,000,000,000,000
	```
]=]
const function number(value: number): string
	return get_default():number(value)
end

--[=[
	@within Format
	@function abbreviate
	@param value number
	@return string

	writes a number short, with 3 significant digits and a scale up to Vg
	(1e63). see [CustomFormat:abbreviate]

	```lua
	Format.abbreviate(1520) --> 1.52K
	Format.abbreviate(999999) --> 1M
	Format.abbreviate(4.2e19) --> 42Qi
	```
]=]
const function abbreviate(value: number): string
	return get_default():abbreviate(value)
end

--[=[
	@within Format
	@function percent
	@param ratio number -- 1 is 100%
	@return string

	writes a ratio as a percentage. see [CustomFormat:percent]

	```lua
	Format.percent(0.256) --> 25.6%
	```
]=]
const function percent(ratio: number): string
	return get_default():percent(ratio)
end

--[=[
	@within Format
	@function ordinal
	@param value number -- a whole number
	@return string

	writes a rank. see [CustomFormat:ordinal]

	```lua
	Format.ordinal(1) --> 1st
	Format.ordinal(112) --> 112th
	```
]=]
const function ordinal(value: number): string
	return get_default():ordinal(value)
end

--[=[
	@within Format
	@function list
	@param items { string }
	@return string

	joins words into a list. see [CustomFormat:list]

	```lua
	Format.list({ "Alice", "Bob", "Carl" }) --> Alice, Bob and Carl
	```
]=]
const function list(items: { string }): string
	return get_default():list(items)
end

--[=[
	@within Format
	@function clock
	@param seconds number
	@param places number? -- decimals of the seconds, from 0 to 3
	@return string

	writes a time like a stopwatch. see [CustomFormat:clock]

	```lua
	Format.clock(3725) --> 1:02:05
	Format.clock(62.537, 2) --> 1:02.53
	```
]=]
const function clock(seconds: number, places: number?): string
	return get_default():clock(seconds, places)
end

--[=[
	@within Format
	@function countdown
	@param seconds number -- the time left
	@return string

	writes the time left with as few units as it needs. see
	[CustomFormat:countdown]

	```lua
	Format.countdown(45) --> 45
	Format.countdown(185) --> 3:05
	Format.countdown(90000) --> 25:00:00
	```
]=]
const function countdown(seconds: number): string
	return get_default():countdown(seconds)
end

--[=[
	@within Format
	@function duration
	@param seconds number
	@return string

	writes a length of time short, with its 2 largest units. see
	[CustomFormat:duration]

	```lua
	Format.duration(90061) --> 1d 1h
	```
]=]
const function duration(seconds: number): string
	return get_default():duration(seconds)
end

--[=[
	@within Format
	@function duration_long
	@param seconds number
	@return string

	writes a length of time in words. see [CustomFormat:duration_long]

	```lua
	Format.duration_long(90061) --> 1 day 1 hour
	```
]=]
const function duration_long(seconds: number): string
	return get_default():duration_long(seconds)
end

--[=[
	@within Format
	@function relative
	@param offset number -- seconds from now: below zero is in the past
	@return string

	writes how far a moment is from now. see [CustomFormat:relative]

	```lua
	Format.relative(-300) --> 5 minutes ago
	Format.relative(last_online - os.time()) --> 3 days ago
	```
]=]
const function relative(offset: number): string
	return get_default():relative(offset)
end

--[=[
	@within Format
	@function parse
	@param text string
	@return number? -- nil when the text is not a number

	reads a number back from text, scales and separators included. see
	[CustomFormat:parse]

	```lua
	Format.parse("1.5K") --> 1500
	Format.parse("2,500,000") --> 2500000
	Format.parse("hello") --> nil
	```
]=]
const function parse(text: string): number?
	return get_default():parse(text)
end

const ROMAN = {
	{ 1000, "M" },
	{ 900, "CM" },
	{ 500, "D" },
	{ 400, "CD" },
	{ 100, "C" },
	{ 90, "XC" },
	{ 50, "L" },
	{ 40, "XL" },
	{ 10, "X" },
	{ 9, "IX" },
	{ 5, "V" },
	{ 4, "IV" },
	{ 1, "I" },
}

--[=[
	@within Format
	@function roman
	@param value number -- a whole number from 1 to 3999
	@return string
	@error "roman needs a whole number from 1 to 3999"

	writes a number in roman numerals, for prestiges, tiers and sequels

	```lua
	Format.roman(14) --> XIV
	Format.roman(2026) --> MMXXVI
	```
]=]
const function roman(value: number): string
	if type(value) ~= "number" or value ~= math.floor(value) or value < 1 or value > 3999 then
		error(`[Format] roman needs a whole number from 1 to 3999, got {tostring(value)}`, 2)
	end

	const parts = {}
	local left = value

	for _, pair in ROMAN do
		const size, letters = pair[1] :: number, pair[2] :: string
		while left >= size do
			table.insert(parts, letters)
			left -= size
		end
	end

	return table.concat(parts)
end

return table.freeze({
	new = new,
	is = is,
	get_locale = get_locale,
	get_locales = get_locales,
	number = number,
	abbreviate = abbreviate,
	percent = percent,
	ordinal = ordinal,
	list = list,
	clock = clock,
	countdown = countdown,
	duration = duration,
	duration_long = duration_long,
	relative = relative,
	parse = parse,
	roman = roman,
})

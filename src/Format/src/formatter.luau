--!strict
const locales = require("./locales")

type Locale = locales.Locale
type Phrase = locales.Phrase
type Scale = locales.Scale

const NBSP = locales.NBSP

--[=[
	@within CustomFormat
	@type Rounding "nearest" | "down" | "up"

	how a number loses its last digits: `nearest` rounds half away from zero,
	`down` cuts toward zero, so 999,999 coins never read as 1M, and `up` goes
	away from zero
]=]
export type Rounding = "nearest" | "down" | "up"

export type CustomFormat = {
	set_locale: (self: CustomFormat, locale: string) -> CustomFormat,
	set_decimals: (self: CustomFormat, places: number) -> CustomFormat,
	set_digits: (self: CustomFormat, count: number) -> CustomFormat,
	set_rounding: (self: CustomFormat, rounding: Rounding) -> CustomFormat,
	set_fixed: (self: CustomFormat, fixed: boolean) -> CustomFormat,
	set_prefix: (self: CustomFormat, prefix: string) -> CustomFormat,
	set_suffix: (self: CustomFormat, suffix: string) -> CustomFormat,
	set_sign: (self: CustomFormat, sign: boolean) -> CustomFormat,
	set_scales: (self: CustomFormat, scales: { [number]: string }?) -> CustomFormat,
	set_separators: (self: CustomFormat, decimal: string, group: string) -> CustomFormat,
	set_units: (self: CustomFormat, count: number) -> CustomFormat,
	get_locale: (self: CustomFormat) -> string,
	number: (self: CustomFormat, value: number) -> string,
	abbreviate: (self: CustomFormat, value: number) -> string,
	percent: (self: CustomFormat, ratio: number) -> string,
	ordinal: (self: CustomFormat, value: number) -> string,
	list: (self: CustomFormat, items: { string }) -> string,
	clock: (self: CustomFormat, seconds: number, places: number?) -> string,
	countdown: (self: CustomFormat, seconds: number) -> string,
	duration: (self: CustomFormat, seconds: number) -> string,
	duration_long: (self: CustomFormat, seconds: number) -> string,
	relative: (self: CustomFormat, offset: number) -> string,
	parse: (self: CustomFormat, text: string) -> number?,
}

type Fields = {
	_key: string,
	_locale: Locale,
	_decimals: number,
	_digits: number,
	_rounding: Rounding,
	_fixed: boolean,
	_prefix: string,
	_suffix: string,
	_sign: boolean,
	_units: number,
	_custom: { Scale }?,
	_scales: { Scale }?,
	_decimal: string?,
	_group: string?,
}

const CustomFormat = {}
CustomFormat.__index = CustomFormat

const ROUNDINGS = { nearest = true, down = true, up = true }

--[ ERRORS ]--

const function fail(message: string): never
	error(`[Format] {message}`, 3)
end

const function check_number(said: string, value: any)
	if type(value) ~= "number" then
		fail(`{said} needs a number, got {typeof(value)}`)
	end
end

const function check_whole(said: string, value: any, low: number, high: number)
	if type(value) ~= "number" or value ~= math.floor(value) or value < low or value > high then
		fail(`{said} needs a whole number from {low} to {high}, got {tostring(value)}`)
	end
end

const function check_string(said: string, value: any)
	if type(value) ~= "string" then
		fail(`{said} needs a string, got {typeof(value)}`)
	end
end

--[ DIGITS ]--

const function clean(value: number): number
	return tonumber(string.format("%.15g", value)) :: number
end

const function whole(value: number, rounding: Rounding): number
	const cleaned = clean(value)

	if rounding == "down" then
		return math.floor(cleaned)
	elseif rounding == "up" then
		return math.ceil(cleaned)
	end

	return math.floor(cleaned + 0.5)
end

const function exponent_of(value: number): number
	local exponent = math.floor(math.log10(value))
	if 10 ^ exponent > value then
		exponent -= 1
	elseif 10 ^ (exponent + 1) <= value then
		exponent += 1
	end

	return exponent
end

const function significant(value: number, digits: number, rounding: Rounding): number
	const step = 10 ^ (exponent_of(value) - digits + 1)
	return clean(whole(value / step, rounding) * step)
end

const function split_digits(value: number, places: number, rounding: Rounding): (string, string)
	const kept = if value >= 1e15 then 0 else places
	local digits = string.format("%.0f", whole(value * 10 ^ kept, rounding))

	if kept == 0 then
		return digits, string.rep("0", places)
	end

	if #digits <= kept then
		digits = string.rep("0", kept - #digits + 1) .. digits
	end

	return string.sub(digits, 1, #digits - kept), string.sub(digits, #digits - kept + 1)
end

const function group_digits(digits: string, separator: string, locale: Locale): string
	if separator == "" or #digits < 3 + locale.min_group then
		return digits
	end

	const parts = {}
	local stop = #digits
	local size = 3

	while stop > size do
		table.insert(parts, 1, string.sub(digits, stop - size + 1, stop))
		stop -= size

		if locale.indian then
			size = 2
		end
	end

	table.insert(parts, 1, string.sub(digits, 1, stop))
	return table.concat(parts, separator)
end

--[ TEXT ]--

const function replace(text: string, find: string, with: string): string
	if find == "" then
		return text
	end

	return (string.gsub(text, (string.gsub(find, "%W", "%%%0")), function()
		return with
	end))
end

const function trim(text: string): string
	local start, stop = 1, #text
	while true do
		if string.sub(text, start, start) == " " then
			start += 1
		elseif string.sub(text, start, start + #NBSP - 1) == NBSP then
			start += #NBSP
		else
			break
		end
	end

	while stop >= start do
		if string.sub(text, stop, stop) == " " then
			stop -= 1
		elseif stop - #NBSP + 1 >= start and string.sub(text, stop - #NBSP + 1, stop) == NBSP then
			stop -= #NBSP
		else
			break
		end
	end

	return string.sub(text, start, stop)
end

const function starts_with(text: string, start: string): boolean
	return start ~= "" and string.sub(text, 1, #start) == start
end

const function ends_with(text: string, stop: string): boolean
	return stop ~= "" and #text >= #stop and string.sub(text, -#stop) == stop
end

const function say(phrase: Phrase, amount: number, text: string): string
	const any_phrase = phrase :: any
	if type(any_phrase) == "function" then
		return (any_phrase :: (number, string) -> string)(amount, text)
	end

	const template: string = if type(any_phrase) == "table"
		then (if math.abs(amount) == 1 then any_phrase.one else any_phrase.other)
		else any_phrase
	return (string.gsub(template, "%%d", function()
		return text
	end))
end

const function wrap(template: string, text: string): string
	return (string.gsub(template, "%%s", function()
		return text
	end))
end

--[ FIELDS ]--

const function fields_of(self: CustomFormat): Fields
	return self :: any
end

const function separators(fields: Fields): (string, string)
	return fields._decimal or fields._locale.decimal, fields._group or fields._locale.group
end

const function scales_of(fields: Fields): { Scale }
	if fields._scales then
		return fields._scales
	end

	local result: { Scale }

	if fields._custom then
		result = fields._custom
	else
		const locale = fields._locale
		result = table.clone(locale.scales)

		if locale.extend then
			const last = locale.scales[#locale.scales].base
			for _, scale in locales.ENGLISH_SCALES do
				if scale.base > last then
					table.insert(result, { base = scale.base, symbol = locale.space .. scale.symbol })
				end
			end
		end
	end

	fields._scales = result
	return result
end

const function decimal_text(
	fields: Fields,
	value: number,
	places: number,
	rounding: Rounding,
	short: boolean?
): (string, boolean)
	const decimal, group_separator = separators(fields)
	const integer, fraction = split_digits(value, places, rounding)

	const zero = string.find(integer, "[1-9]") == nil and string.find(fraction, "[1-9]") == nil
	const shown = if fields._fixed then fraction else (string.gsub(fraction, "0+$", ""))
	const text = if short then integer else group_digits(integer, group_separator, fields._locale)

	if shown == "" then
		return text, zero
	end

	return text .. decimal .. shown, zero
end

const function count_text(fields: Fields, value: number): string
	const _, group_separator = separators(fields)
	return group_digits(string.format("%.0f", value), group_separator, fields._locale)
end

const function compose(fields: Fields, value: number, body: (size: number) -> (string, boolean)): string
	if value ~= value then
		return "NaN"
	end

	const negative = value < 0
	const size = math.abs(value)
	local text, zero

	if size == math.huge then
		text, zero = "∞", false
	else
		text, zero = body(size)
	end

	const sign = if zero then "" elseif negative then "-" elseif fields._sign then "+" else ""
	return sign .. fields._prefix .. text .. fields._suffix
end

--[=[
	@class CustomFormat

	writes numbers and times for one locale, with its own settings. make one
	with [Format.new], change it with its `set_` methods, then use it as often
	as needed

	```lua
	local coins = Format.new():set_suffix(" coins"):set_rounding("down")
	print(coins:abbreviate(1_999_999)) --> 1.99M coins

	local gems = Format.new():set_locale(player.LocaleId):set_prefix("💎")
	```
]=]

--[=[
	@within CustomFormat
	@method set_locale
	@param locale string -- a locale id like `"fr-fr"`, `"pt-br"` or `"zh-cjv"`
	@return CustomFormat
	@error "set_locale needs a string" -- `locale` is not a string

	sets the language and region the text is written for. a locale Format does
	not know falls back to its language (`"es-mx"` writes like `"es"`), then
	to english. [CustomFormat:get_locale] tells which one was picked

	on the server, give the locale of the player who reads the text

	```lua
	local formatter = Format.new():set_locale(player.LocaleId)
	```
]=]
function CustomFormat.set_locale(self: CustomFormat, locale: string): CustomFormat
	check_string("set_locale", locale)
	const fields = fields_of(self)

	fields._key = locales.resolve(locale)
	fields._locale = locales.LOCALES[fields._key]
	fields._scales = nil

	return self
end

--[=[
	@within CustomFormat
	@method set_decimals
	@param places number -- from 0 to 10, 2 by default
	@return CustomFormat
	@error "set_decimals needs a whole number from 0 to 10"

	sets how many decimals [CustomFormat:number] and [CustomFormat:percent] keep at
	most. zeros at the end are dropped unless [CustomFormat:set_fixed] says
	otherwise

	```lua
	Format.new():set_decimals(0):number(1234.5) --> 1,235
	```
]=]
function CustomFormat.set_decimals(self: CustomFormat, places: number): CustomFormat
	check_whole("set_decimals", places, 0, 10)
	fields_of(self)._decimals = places

	return self
end

--[=[
	@within CustomFormat
	@method set_digits
	@param count number -- from 1 to 15, 3 by default
	@return CustomFormat
	@error "set_digits needs a whole number from 1 to 15"

	sets how many significant digits [CustomFormat:abbreviate] keeps

	```lua
	Format.new():set_digits(4):abbreviate(1234567) --> 1.235M
	```
]=]
function CustomFormat.set_digits(self: CustomFormat, count: number): CustomFormat
	check_whole("set_digits", count, 1, 15)
	fields_of(self)._digits = count

	return self
end

--[=[
	@within CustomFormat
	@method set_rounding
	@param rounding Rounding -- `"nearest"` by default
	@return CustomFormat
	@error "set_rounding needs nearest, down or up"

	sets how numbers lose their last digits. `"down"` suits a balance: a player
	with 999,999 coins does not read 1M and think they can buy a 1M item

	```lua
	Format.new():set_rounding("down"):abbreviate(999_999) --> 999K
	```
]=]
function CustomFormat.set_rounding(self: CustomFormat, rounding: Rounding): CustomFormat
	if not ROUNDINGS[rounding :: any] then
		fail(`set_rounding needs nearest, down or up, got {tostring(rounding)}`)
	end

	fields_of(self)._rounding = rounding
	return self
end

--[=[
	@within CustomFormat
	@method set_fixed
	@param fixed boolean -- false by default
	@return CustomFormat

	keeps the zeros at the end of the decimals, so the text keeps its width
	while the number changes

	```lua
	Format.new():set_fixed(true):abbreviate(1000) --> 1.00K
	```
]=]
function CustomFormat.set_fixed(self: CustomFormat, fixed: boolean): CustomFormat
	if type(fixed) ~= "boolean" then
		fail(`set_fixed needs a boolean, got {typeof(fixed)}`)
	end

	fields_of(self)._fixed = fixed
	return self
end

--[=[
	@within CustomFormat
	@method set_prefix
	@param prefix string
	@return CustomFormat
	@error "set_prefix needs a string"

	puts text before every number, after its sign

	```lua
	Format.new():set_prefix("$"):number(-5) --> -$5
	```
]=]
function CustomFormat.set_prefix(self: CustomFormat, prefix: string): CustomFormat
	check_string("set_prefix", prefix)
	fields_of(self)._prefix = prefix

	return self
end

--[=[
	@within CustomFormat
	@method set_suffix
	@param suffix string
	@return CustomFormat
	@error "set_suffix needs a string"

	puts text after every number

	```lua
	Format.new():set_suffix(" XP"):abbreviate(15300) --> 15.3K XP
	```
]=]
function CustomFormat.set_suffix(self: CustomFormat, suffix: string): CustomFormat
	check_string("set_suffix", suffix)
	fields_of(self)._suffix = suffix

	return self
end

--[=[
	@within CustomFormat
	@method set_sign
	@param sign boolean -- false by default
	@return CustomFormat

	writes a `+` before numbers above zero, for gains and changes

	```lua
	Format.new():set_sign(true):number(25) --> +25
	```
]=]
function CustomFormat.set_sign(self: CustomFormat, sign: boolean): CustomFormat
	if type(sign) ~= "boolean" then
		fail(`set_sign needs a boolean, got {typeof(sign)}`)
	end

	fields_of(self)._sign = sign
	return self
end

--[=[
	@within CustomFormat
	@method set_scales
	@param scales { [number]: string }? -- each power and its symbol, or nil to go back to the locale ones
	@return CustomFormat
	@error "set_scales needs a symbol for each power above 1"

	replaces the scales [CustomFormat:abbreviate] uses. past the largest one, a
	number is written in scientific notation

	```lua
	local formatter = Format.new():set_scales({ [1e3] = "k", [1e6] = "m" })
	formatter:abbreviate(2500) --> 2.5k
	```
]=]
function CustomFormat.set_scales(self: CustomFormat, scales: { [number]: string }?): CustomFormat
	const fields = fields_of(self)
	fields._scales = nil

	if scales == nil then
		fields._custom = nil
		return self
	end

	if type(scales) ~= "table" then
		fail(`set_scales needs a table, got {typeof(scales)}`)
	end

	const list: { Scale } = {}
	for base, symbol in scales :: any do
		if type(base) ~= "number" or base <= 1 or base == math.huge or type(symbol) ~= "string" then
			fail("set_scales needs a symbol for each power above 1")
		end

		table.insert(list, { base = base, symbol = symbol })
	end

	table.sort(list, function(a: Scale, b: Scale): boolean
		return a.base < b.base
	end)

	fields._custom = list
	return self
end

--[=[
	@within CustomFormat
	@method set_separators
	@param decimal string -- between the whole part and the decimals
	@param group string -- between groups of digits, `""` for none
	@return CustomFormat
	@error "set_separators needs a decimal separator that is not the group one"

	replaces the separators of the locale

	```lua
	Format.new():set_separators(".", "'"):number(1234567.5) --> 1'234'567.5
	```
]=]
function CustomFormat.set_separators(self: CustomFormat, decimal: string, group: string): CustomFormat
	check_string("set_separators", decimal)
	check_string("set_separators", group)

	if decimal == "" or decimal == group then
		fail("set_separators needs a decimal separator that is not the group one")
	end

	const fields = fields_of(self)
	fields._decimal = decimal
	fields._group = group

	return self
end

--[=[
	@within CustomFormat
	@method set_units
	@param count number -- from 1 to 4, 2 by default
	@return CustomFormat
	@error "set_units needs a whole number from 1 to 4"

	sets how many units [CustomFormat:duration] and [CustomFormat:duration_long]
	show, from the largest one that is not zero

	```lua
	Format.new():set_units(3):duration(90061) --> 1d 1h 1m
	```
]=]
function CustomFormat.set_units(self: CustomFormat, count: number): CustomFormat
	check_whole("set_units", count, 1, 4)
	fields_of(self)._units = count

	return self
end

--[=[
	@within CustomFormat
	@method get_locale
	@return string

	returns the locale the formatter writes for, as Format knows it: `"fr"`
	for `"fr-ca"`, `"zh-cn"` for `"zh-cjv"`, `"en"` for a locale it does not
	know
]=]
function CustomFormat.get_locale(self: CustomFormat): string
	return fields_of(self)._key
end

--[=[
	@within CustomFormat
	@method number
	@param value number
	@return string
	@error "number needs a number"

	writes a number with the separators of the locale and up to
	[CustomFormat:set_decimals] decimals. any size works, where `tostring` would
	switch to `1e+20`

	```lua
	Format.number(1234567.891) --> 1,234,567.89
	Format.new():set_locale("de-de"):number(1234567.891) --> 1.234.567,89
	Format.new():set_locale("en-in"):number(1234567) --> 12,34,567
	```
]=]
function CustomFormat.number(self: CustomFormat, value: number): string
	check_number("number", value)
	const fields = fields_of(self)

	return compose(fields, value, function(size)
		return decimal_text(fields, size, fields._decimals, fields._rounding)
	end)
end

--[=[
	@within CustomFormat
	@method abbreviate
	@param value number
	@return string
	@error "abbreviate needs a number"

	writes a number short, with [CustomFormat:set_digits] significant digits and
	the scale of the locale: K, M, B, then the scales of incremental games up
	to Vg (1e63), then scientific notation. a number that rounds up to the
	next scale takes it, so 999,999 reads 1M and never 1000K

	```lua
	Format.abbreviate(1520) --> 1.52K
	Format.abbreviate(4.2e19) --> 42Qi
	Format.abbreviate(1e70) --> 1e70
	Format.new():set_locale("fr-fr"):abbreviate(2500000) --> 2,5 M
	Format.new():set_locale("ja-jp"):abbreviate(123456789) --> 1.23億
	```
]=]
function CustomFormat.abbreviate(self: CustomFormat, value: number): string
	check_number("abbreviate", value)
	const fields = fields_of(self)
	const digits = fields._digits

	return compose(fields, value, function(size)
		if size == 0 then
			return decimal_text(fields, 0, digits - 1, "nearest", true)
		end

		const rounded = significant(size, digits, fields._rounding)
		if rounded == 0 then
			return "0", true
		end

		const scales = scales_of(fields)
		local base, symbol = 1, ""

		for index, scale in scales do
			if scale.base > rounded then
				break
			end

			base, symbol = scale.base, scale.symbol

			const previous = if index > 1 then scales[index - 1].base else 1
			if index == #scales and rounded / base >= math.max(1000, base / previous) then
				const exponent = exponent_of(rounded)
				const mantissa = clean(rounded / 10 ^ exponent)
				const text = decimal_text(fields, mantissa, digits - 1, "nearest", true)

				return `{text}e{exponent}`, false
			end
		end

		const quotient = clean(rounded / base)
		const places = math.max(0, digits - 1 - exponent_of(quotient))
		const text = decimal_text(fields, quotient, places, "nearest", true)

		return text .. symbol, false
	end)
end

--[=[
	@within CustomFormat
	@method percent
	@param ratio number -- 1 is 100%
	@return string
	@error "percent needs a number"

	writes a ratio as a percentage, with up to [CustomFormat:set_decimals]
	decimals and the percent sign where the locale puts it

	```lua
	Format.percent(0.256) --> 25.6%
	Format.new():set_locale("fr-fr"):percent(0.5) --> 50 %
	Format.new():set_locale("tr-tr"):percent(0.5) --> %50
	```
]=]
function CustomFormat.percent(self: CustomFormat, ratio: number): string
	check_number("percent", ratio)
	const fields = fields_of(self)
	const locale = fields._locale

	return compose(fields, ratio * 100, function(size)
		const text, zero = decimal_text(fields, size, fields._decimals, fields._rounding)
		return locale.percent_before .. text .. locale.percent_after, zero
	end)
end

--[=[
	@within CustomFormat
	@method ordinal
	@param value number -- a whole number
	@return string
	@error "ordinal needs a whole number"

	writes a rank: 1st, 2nd, 3rd in english, 1er and 2e in french, 第3 in
	chinese. the prefix, suffix and sign of the formatter are left out

	```lua
	Format.ordinal(22) --> 22nd
	Format.new():set_locale("fr-fr"):ordinal(1) --> 1er
	```
]=]
function CustomFormat.ordinal(self: CustomFormat, value: number): string
	if type(value) ~= "number" or value ~= math.floor(value) or math.abs(value) == math.huge then
		fail(`ordinal needs a whole number, got {tostring(value)}`)
	end

	const fields = fields_of(self)
	const size = math.abs(value)
	const text = fields._locale.ordinal(size, count_text(fields, size))

	return if value < 0 then "-" .. text else text
end

--[=[
	@within CustomFormat
	@method list
	@param items { string }
	@return string
	@error "list needs an array of strings"

	joins words the way the locale writes a list

	```lua
	Format.list({ "Alice", "Bob", "Carl" }) --> Alice, Bob and Carl
	Format.new():set_locale("es-es"):list({ "Ana", "Luis" }) --> Ana y Luis
	```
]=]
function CustomFormat.list(self: CustomFormat, items: { string }): string
	if type(items) ~= "table" then
		fail(`list needs an array of strings, got {typeof(items)}`)
	end

	for _, item in items do
		if type(item) ~= "string" then
			fail(`list needs an array of strings, got a {typeof(item)} in it`)
		end
	end

	const locale = fields_of(self)._locale
	const count = #items

	if count == 0 then
		return ""
	elseif count == 1 then
		return items[1]
	end

	return table.concat(items, locale.list_separator, 1, count - 1) .. locale.list_last .. items[count]
end

const function two(value: number): string
	return string.format("%02d", value)
end

--[=[
	@within CustomFormat
	@method clock
	@param seconds number
	@param places number? -- decimals of the seconds, from 0 to 3, none by default
	@return string
	@error "clock needs a number"

	writes a time like a stopwatch: `m:ss`, then `h:mm:ss` from an hour. the
	decimals are cut, never rounded, so the time never shows more than it is

	```lua
	Format.clock(65) --> 1:05
	Format.clock(3725) --> 1:02:05
	Format.clock(62.537, 2) --> 1:02.53
	```
]=]
function CustomFormat.clock(self: CustomFormat, seconds: number, places: number?): string
	check_number("clock", seconds)
	const decimals = places or 0
	check_whole("clock", decimals, 0, 3)

	if seconds ~= seconds or math.abs(seconds) == math.huge then
		fail(`clock needs a finite number, got {tostring(seconds)}`)
	end

	const fields = fields_of(self)
	const size = math.abs(seconds)
	const total = math.floor(clean(size))

	const hours = total // 3600
	const minutes = total % 3600 // 60
	local text = if hours > 0
		then `{hours}:{two(minutes)}:{two(total % 60)}`
		else `{minutes}:{two(total % 60)}`

	if decimals > 0 then
		const fraction = math.floor(clean((size - total) * 10 ^ decimals))
		text ..= separators(fields) .. string.format("%0" .. decimals .. "d", fraction)
	end

	return if seconds < 0 and size >= 10 ^ -decimals then "-" .. text else text
end

--[=[
	@within CustomFormat
	@method countdown
	@param seconds number -- the time left
	@return string
	@error "countdown needs a number"

	writes the time left with as few units as it needs: `45`, then `3:05`, then
	`1:02:03`, and `2 days 1:02:03` from two days. each unit counts up to a round
	number before the next one is used, so a one minute countdown starts at
	`60` and a one hour one at `60:00`. the seconds are rounded up, so the last
	second shows `1`, and `0` only once the time is up

	```lua
	Format.countdown(185) --> 3:05
	Format.countdown(0.2) --> 1
	Format.countdown(3 * 86400 + 5) --> 3 days 0:00:05
	```
]=]
function CustomFormat.countdown(self: CustomFormat, seconds: number): string
	check_number("countdown", seconds)

	if seconds ~= seconds or seconds == math.huge then
		fail(`countdown needs a finite number, got {tostring(seconds)}`)
	end

	if seconds <= 0 then
		return "0"
	end

	const fields = fields_of(self)
	const total = math.ceil(clean(seconds))

	if total <= 60 then
		return tostring(total)
	elseif total <= 3600 then
		return `{total // 60}:{two(total % 60)}`
	end

	const rest = `{two(total % 3600 // 60)}:{two(total % 60)}`

	if total < 48 * 3600 then
		return `{total // 3600}:{rest}`
	end

	const days = total // 86400
	return `{say(fields._locale.long.days, days, count_text(fields, days))} {total % 86400 // 3600}:{rest}`
end

const UNIT_NAMES = { "days", "hours", "minutes", "seconds" }
const UNIT_SECONDS = { 86400, 3600, 60, 1 }

const function span(self: CustomFormat, said: string, seconds: number, long: boolean): string
	check_number(said, seconds)

	if seconds ~= seconds or math.abs(seconds) == math.huge then
		fail(`{said} needs a finite number, got {tostring(seconds)}`)
	end

	const fields = fields_of(self)
	const phrases: any = if long then fields._locale.long else fields._locale.short
	local left = math.floor(clean(math.abs(seconds)))

	const amounts = {}
	local first = nil

	for index, size in UNIT_SECONDS do
		amounts[index] = left // size
		left %= size

		if first == nil and amounts[index] > 0 then
			first = index
		end
	end

	if first == nil then
		return say(phrases.seconds, 0, "0")
	end

	const parts = {}
	for index = first, math.min(first + fields._units - 1, #UNIT_NAMES) do
		const amount = amounts[index]
		if amount > 0 then
			table.insert(parts, say(phrases[UNIT_NAMES[index]], amount, count_text(fields, amount)))
		end
	end

	const text = table.concat(parts, " ")
	return if seconds < 0 then "-" .. text else text
end

--[=[
	@within CustomFormat
	@method duration
	@param seconds number
	@return string
	@error "duration needs a number"

	writes a length of time short, with the [CustomFormat:set_units] largest units
	that are not zero. the rest is cut, never rounded

	```lua
	Format.duration(90061) --> 1d 1h
	Format.duration(3605) --> 1h
	Format.new():set_locale("fr-fr"):duration(90061) --> 1j 1h
	```
]=]
function CustomFormat.duration(self: CustomFormat, seconds: number): string
	return span(self, "duration", seconds, false)
end

--[=[
	@within CustomFormat
	@method duration_long
	@param seconds number
	@return string
	@error "duration_long needs a number"

	writes a length of time in words, like [CustomFormat:duration]

	```lua
	Format.duration_long(90061) --> 1 day 1 hour
	Format.new():set_locale("ru-ru"):duration_long(7320) --> 2 часа 2 минуты
	```
]=]
function CustomFormat.duration_long(self: CustomFormat, seconds: number): string
	return span(self, "duration_long", seconds, true)
end

--[=[
	@within CustomFormat
	@method relative
	@param offset number -- seconds from now: below zero is in the past
	@return string
	@error "relative needs a number"

	writes how far a moment is from now, in the largest unit that fits:
	`a few seconds`, minutes, hours, days, months, years

	```lua
	Format.relative(-300) --> 5 minutes ago
	Format.relative(7200) --> in 2 hours
	Format.relative(last_online - os.time()) --> 3 days ago
	```
]=]
function CustomFormat.relative(self: CustomFormat, offset: number): string
	check_number("relative", offset)

	if offset ~= offset or math.abs(offset) == math.huge then
		fail(`relative needs a finite number, got {tostring(offset)}`)
	end

	const fields = fields_of(self)
	const words = fields._locale.relative
	const size = math.abs(offset)
	const day = 86400

	local text
	const function many(phrase: Phrase, unit: number): string
		const amount = math.max(2, math.floor(size / unit + 0.5))
		return say(phrase, amount, count_text(fields, amount))
	end

	if size < 45 then
		text = words.seconds
	elseif size < 90 then
		text = words.minute
	elseif size < 45 * 60 then
		text = many(words.minutes, 60)
	elseif size < 90 * 60 then
		text = words.hour
	elseif size < 22 * 3600 then
		text = many(words.hours, 3600)
	elseif size < 36 * 3600 then
		text = words.day
	elseif size < 26 * day then
		text = many(words.days, day)
	elseif size < 45 * day then
		text = words.month
	elseif size < 320 * day then
		text = many(words.months, 30.4375 * day)
	elseif size < 548 * day then
		text = words.year
	else
		text = many(words.years, 365.25 * day)
	end

	return wrap(if offset > 0 then words.future else words.past, text)
end

--[=[
	@within CustomFormat
	@method parse
	@param text string
	@return number? -- nil when the text is not a number
	@error "parse needs a string"

	reads a number back from text a player typed or that the formatter wrote:
	separators of the locale, a scale of the locale or an english one (any
	case), a percent sign, scientific notation, and the prefix and suffix of
	the formatter

	```lua
	Format.parse("1.5K") --> 1500
	Format.parse("2,500,000") --> 2500000
	Format.parse("25%") --> 0.25
	Format.parse("12qa") --> 1.2e16
	Format.new():set_locale("fr-fr"):parse("1,5 M") --> 1500000
	Format.parse("hello") --> nil
	```
]=]
function CustomFormat.parse(self: CustomFormat, text: string): number?
	check_string("parse", text)
	const fields = fields_of(self)
	const decimal, group_separator = separators(fields)

	local rest = trim(text)
	if starts_with(rest, fields._prefix) then
		rest = trim(string.sub(rest, #fields._prefix + 1))
	end

	if ends_with(rest, fields._suffix) then
		rest = trim(string.sub(rest, 1, #rest - #fields._suffix))
	end

	local negative = false
	const sign = string.sub(rest, 1, 1)

	if sign == "-" or sign == "+" then
		negative = sign == "-"
		rest = trim(string.sub(rest, 2))
	end

	if starts_with(rest, fields._prefix) then
		rest = trim(string.sub(rest, #fields._prefix + 1))
	end

	local percent = false

	if string.sub(rest, 1, 1) == "%" then
		percent = true
		rest = trim(string.sub(rest, 2))
	end

	local index = 1
	while index <= #rest do
		if string.find(rest, "^[%d _]", index) then
			index += 1
		elseif string.sub(rest, index, index + #decimal - 1) == decimal then
			index += #decimal
		elseif group_separator ~= "" and string.sub(rest, index, index + #group_separator - 1) == group_separator then
			index += #group_separator
		elseif string.sub(rest, index, index + #NBSP - 1) == NBSP then
			index += #NBSP
		else
			break
		end
	end

	local digits = string.sub(rest, 1, index - 1)
	if not string.find(digits, "%d") then
		return nil
	end

	digits = replace(digits, group_separator, "")
	digits = replace(digits, NBSP, "")
	digits = string.gsub(digits, "[ _]", "")
	digits = replace(digits, decimal, ".")

	if not string.find(digits, "^%d*%.?%d*$") then
		return nil
	end

	local value = tonumber(digits)
	if value == nil then
		return nil
	end

	const symbol = string.lower(trim(string.sub(rest, index)))
	const exponent = string.match(symbol, "^e([+-]?%d+)$")

	if symbol == "" then
		value = if percent then value / 100 else value
	elseif percent then
		return nil
	elseif symbol == "%" then
		value /= 100
	elseif exponent then
		value *= 10 ^ (tonumber(exponent) :: number)
	else
		local found = nil
		for _, list in { scales_of(fields), locales.ENGLISH_SCALES } do
			for _, scale in list do
				if string.lower(trim(scale.symbol)) == symbol then
					found = scale.base
					break
				end
			end

			if found then
				break
			end
		end

		if found == nil then
			return nil
		end

		value = clean(value * found)
	end

	return if negative then -value else value
end

table.freeze(CustomFormat)

const function create(locale: string): CustomFormat
	const key = locales.resolve(locale)
	const fields: Fields = {
		_key = key,
		_locale = locales.LOCALES[key],
		_decimals = 2,
		_digits = 3,
		_rounding = "nearest",
		_fixed = false,
		_prefix = "",
		_suffix = "",
		_sign = false,
		_units = 2,
		_custom = nil,
		_scales = nil,
		_decimal = nil,
		_group = nil,
	}

	return setmetatable(fields, CustomFormat) :: any
end

const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == CustomFormat
end

return table.freeze({
	create = create,
	is = is,
})

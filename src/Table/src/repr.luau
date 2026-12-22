--!strict
-- turns any value into Luau source text, for Table.repr. rewritten from repr by
-- Ozzypig (https://devforum.roblox.com/t/repr-function-for-printing-tables/276575)

export type Options = {
	pretty: boolean?,
	indent: string?,
	sort_keys: boolean?,
	depth: number?,
}

type Settings = {
	pretty: boolean,
	indent: string,
	sort_keys: boolean,
	depth: number,
}

const KEYWORDS = {
	["and"] = true,
	["break"] = true,
	["do"] = true,
	["else"] = true,
	["elseif"] = true,
	["end"] = true,
	["false"] = true,
	["for"] = true,
	["function"] = true,
	["if"] = true,
	["in"] = true,
	["local"] = true,
	["nil"] = true,
	["not"] = true,
	["or"] = true,
	["repeat"] = true,
	["return"] = true,
	["then"] = true,
	["true"] = true,
	["until"] = true,
	["while"] = true,
}

const ESCAPES = {
	["\\"] = "\\\\",
	["\""] = "\\\"",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

const KEY_RANKS = { number = 1, string = 2, boolean = 3 }

const function is_identifier(key: any): boolean
	return type(key) == "string" and string.find(key, "^[%a_][%w_]*$") ~= nil and not KEYWORDS[key]
end

const function quote(text: string): string
	const escaped = string.gsub(
		text,
		"[%c\\\"]",
		function(char: string): string
			return ESCAPES[char] or string.format("\\%03d", string.byte(char))
		end
	)

	return `"{escaped}"`
end

const function number(value: number): string
	if value ~= value then
		return "0/0"
	elseif value == math.huge then
		return "math.huge"
	elseif value == -math.huge then
		return "-math.huge"
	end

	return tostring(value)
end

const function numbers(...: number): string
	const list = { ... }
	for index, value in list do
		list[index] = number(value) :: any
	end

	return table.concat(list :: any, ", ")
end

const function path(instance: Instance): string
	const name = instance.Name
	const parent = instance.Parent

	if parent == nil or parent == game then
		return if is_identifier(name) then name else `game[{quote(name)}]`
	end

	const prefix = path(parent)
	return if is_identifier(name) then `{prefix}.{name}` else `{prefix}[{quote(name)}]`
end

const function color(value: Color3): string
	const r, g, b = value.R * 255, value.G * 255, value.B * 255
	const function whole(channel: number): boolean
		return math.abs(channel - math.round(channel)) < 1e-4
	end

	if whole(r) and whole(g) and whole(b) then
		return `Color3.fromRGB({math.round(r)}, {math.round(g)}, {math.round(b)})`
	end

	return `Color3.new({numbers(value.R, value.G, value.B)})`
end

local write: (value: any, settings: Settings, level: number, stack: { [any]: true }) -> string

const function datatype(value: any, kind: string, settings: Settings, level: number, stack: { [any]: true }): string
	if kind == "Instance" then
		return path(value)
	elseif kind == "EnumItem" then
		return `Enum.{tostring(value.EnumType)}.{value.Name}`
	elseif kind == "Enum" then
		return `Enum.{tostring(value)}`
	elseif kind == "Vector3" then
		return `Vector3.new({numbers(value.X, value.Y, value.Z)})`
	elseif kind == "Vector2" then
		return `Vector2.new({numbers(value.X, value.Y)})`
	elseif kind == "Vector3int16" then
		return `Vector3int16.new({numbers(value.X, value.Y, value.Z)})`
	elseif kind == "Vector2int16" then
		return `Vector2int16.new({numbers(value.X, value.Y)})`
	elseif kind == "CFrame" then
		const x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = value:GetComponents()
		if r00 == 1
			and r01 == 0
			and r02 == 0
			and r10 == 0
			and r11 == 1
			and r12 == 0
			and r20 == 0
			and r21 == 0
			and r22 == 1 then
			return `CFrame.new({numbers(x, y, z)})`
		end

		return `CFrame.new({numbers(x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22)})`
	elseif kind == "Color3" then
		return color(value)
	elseif kind == "BrickColor" then
		return `BrickColor.new({quote(value.Name)})`
	elseif kind == "UDim" then
		return `UDim.new({numbers(value.Scale, value.Offset)})`
	elseif kind == "UDim2" then
		return `UDim2.new({numbers(value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset)})`
	elseif kind == "NumberRange" then
		if value.Min == value.Max then
			return `NumberRange.new({number(value.Min)})`
		end

		return `NumberRange.new({numbers(value.Min, value.Max)})`
	elseif kind == "Rect" then
		return `Rect.new({numbers(value.Min.X, value.Min.Y, value.Max.X, value.Max.Y)})`
	elseif kind == "ColorSequenceKeypoint" then
		return `ColorSequenceKeypoint.new({number(value.Time)}, {color(value.Value)})`
	elseif kind == "NumberSequenceKeypoint" then
		if value.Envelope ~= 0 then
			return `NumberSequenceKeypoint.new({numbers(value.Time, value.Value, value.Envelope)})`
		end

		return `NumberSequenceKeypoint.new({numbers(value.Time, value.Value)})`
	elseif kind == "ColorSequence" or kind == "NumberSequence" then
		const keypoints = {}
		for index, keypoint in value.Keypoints do
			keypoints[index] = datatype(keypoint, `{kind}Keypoint`, settings, level, stack)
		end

		return `{kind}.new(\{ {table.concat(keypoints, ", ")} \})`
	elseif kind == "TweenInfo" then
		return `TweenInfo.new({number(value.Time)}, Enum.EasingStyle.{value.EasingStyle.Name}, Enum.EasingDirection.{value.EasingDirection.Name}, {number(value.RepeatCount)}, {tostring(value.Reverses)}, {number(value.DelayTime)})`
	elseif kind == "Ray" then
		return `Ray.new({write(value.Origin, settings, level, stack)}, {write(value.Direction, settings, level, stack)})`
	end

	const text = tostring(value)
	return if text == kind or text == "" then `<{kind}>` else `<{kind} {text}>`
end

const function key_before(a: any, b: any): boolean
	const rank_a, rank_b = KEY_RANKS[type(a)] or 4, KEY_RANKS[type(b)] or 4
	if rank_a ~= rank_b then
		return rank_a < rank_b
	elseif rank_a == 4 then
		return tostring(a) < tostring(b)
	elseif rank_a == 3 then
		return a == false and b == true
	end

	return a < b
end

const function is_sequence(value: { [any]: any }): boolean
	const length = #value
	local count = 0

	for _ in value do
		count += 1
	end

	if count ~= length then
		return false
	end

	for index = 1, length do
		if value[index] == nil then
			return false
		end
	end

	return true
end

const function write_table(value: { [any]: any }, settings: Settings, level: number, stack: { [any]: true }): string
	if next(value) == nil then
		return "{}"
	elseif stack[value] then
		return "<cycle>"
	elseif level >= settings.depth then
		return "{...}"
	end

	stack[value] = true
	const items: { string } = {}

	if is_sequence(value) then
		for index, item in ipairs(value) do
			items[index] = write(item, settings, level + 1, stack)
		end
	else
		const keys = {}
		for key in value do
			table.insert(keys, key)
		end

		if settings.sort_keys then
			table.sort(keys, key_before)
		end

		for _, key in keys do
			const name = if is_identifier(key) then key else `[{write(key, settings, level + 1, stack)}]`
			table.insert(items, `{name} = {write(value[key], settings, level + 1, stack)}`)
		end
	end

	stack[value] = nil

	if settings.pretty then
		const inner = string.rep(settings.indent, level + 1)
		const outer = string.rep(settings.indent, level)

		return `\{\n{inner}{table.concat(items, `,\n{inner}`)}\n{outer}\}`
	end

	return `\{ {table.concat(items, ", ")} \}`
end

function write(value: any, settings: Settings, level: number, stack: { [any]: true }): string
	const kind = typeof(value)
	if kind == "string" then
		return quote(value)
	elseif kind == "number" then
		return number(value)
	elseif kind == "boolean" or kind == "nil" then
		return tostring(value)
	elseif kind == "table" then
		return write_table(value, settings, level, stack)
	elseif kind == "function" or kind == "thread" or kind == "userdata" or kind == "buffer" then
		return `<{kind}>`
	elseif kind == "vector" then
		return `vector.create({numbers(value.x, value.y, value.z)})`
	end

	return datatype(value, kind, settings, level, stack)
end

const function sort(keys: { any }): { any }
	table.sort(keys, key_before)
	return keys
end

const function repr(value: any, options: Options?): string
	const given: Options = options or {}
	const settings: Settings = {
		pretty = if given.pretty == nil then true else given.pretty,
		indent = given.indent or "    ",
		sort_keys = if given.sort_keys == nil then true else given.sort_keys,
		depth = given.depth or math.huge,
	}

	return write(value, settings, 0, {})
end

return {
	repr = repr,
	sort = sort,
}

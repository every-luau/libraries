--!strict

--[=[
	@within Device
	@type Platform "computer" | "phone" | "tablet" | "console" | "vr"

	what the player plays on
]=]
export type Platform = "computer" | "phone" | "tablet" | "console" | "vr"

--[=[
	@within Device
	@type Input "keyboard" | "gamepad" | "touch"

	what the player is using right now: a player on a computer can pick up a
	gamepad, and a tablet can get a keyboard
]=]
export type Input = "keyboard" | "gamepad" | "touch"

--[=[
	@within Device
	@type Gamepad "xbox" | "playstation" | "generic"

	which buttons the gamepad has, to show the right prompts: A and B, or cross
	and circle
]=]
export type Gamepad = "xbox" | "playstation" | "generic"

--[=[
	@within Device
	@type Orientation "landscape" | "portrait"

	`portrait` when the screen is taller than wide, on every platform
]=]
export type Orientation = "landscape" | "portrait"

--[=[
	@within Device
	@type Size "small" | "medium" | "large"

	how big the screen is in the hand: small for a phone, medium for a tablet,
	large for a computer or a TV, as Roblox measures it with
	`GuiService.ViewportDisplaySize`
]=]
export type Size = "small" | "medium" | "large"

--[=[
	@within Device
	@interface Info
	.platform Platform
	.input Input
	.gamepad Gamepad? -- nil while no gamepad is connected
	.orientation Orientation
	.size Size
	.has_touch boolean
	.has_keyboard boolean
	.has_mouse boolean

	everything Device knows about a player, frozen
]=]
export type Info = {
	read platform: Platform,
	read input: Input,
	read gamepad: Gamepad?,
	read orientation: Orientation,
	read size: Size,
	read has_touch: boolean,
	read has_keyboard: boolean,
	read has_mouse: boolean,
}

export type Facts = {
	vr: boolean,
	ten_foot: boolean,
	touch: boolean,
	keyboard: boolean,
	mouse: boolean,
	preferred: string?,
	last_input: string?,
	display: string?,
	width: number,
	height: number,
	gamepads: number,
	button_a: string?,
}

const PREFERRED: { [string]: Input } = {
	KeyboardAndMouse = "keyboard",
	Gamepad = "gamepad",
	MicroGamepad = "gamepad",
	Touch = "touch",
}

const DISPLAY: { [string]: Size } = {
	Small = "small",
	Medium = "medium",
	Large = "large",
}

const function from_last_input(name: string?): Input?
	if name == nil then
		return nil
	elseif string.sub(name, 1, 7) == "Gamepad" then
		return "gamepad"
	elseif name == "Touch" then
		return "touch"
	elseif name == "Keyboard" or name == "TextInput" or string.sub(name, 1, 5) == "Mouse" then
		return "keyboard"
	end

	return nil
end

const function size_of(facts: Facts): Size
	const named = if facts.display then DISPLAY[facts.display] else nil
	if named then
		return named
	end

	const shortest = math.min(facts.width, facts.height)
	return if shortest < 500 then "small" elseif shortest < 900 then "medium" else "large"
end

const function input_of(facts: Facts, previous: Input?): Input
	const preferred = if facts.preferred then PREFERRED[facts.preferred] else nil
	if preferred then
		return preferred
	end

	const last = from_last_input(facts.last_input)
	if last then
		return last
	elseif previous then
		return previous
	elseif facts.ten_foot then
		return "gamepad"
	elseif facts.touch and not facts.keyboard and not facts.mouse then
		return "touch"
	end

	return "keyboard"
end

const function platform_of(facts: Facts, size: Size): Platform
	if facts.vr then
		return "vr"
	elseif facts.ten_foot then
		return "console"
	elseif facts.touch and (not facts.mouse or size == "small") then
		return if size == "small" then "phone" else "tablet"
	end

	return "computer"
end

const function gamepad_of(facts: Facts, input: Input): Gamepad?
	if facts.gamepads == 0 and input ~= "gamepad" then
		return nil
	elseif facts.button_a == "ButtonCross" then
		return "playstation"
	elseif facts.button_a == "ButtonA" then
		return "xbox"
	end

	return "generic"
end

const function classify(facts: Facts, previous: Input?): Info
	const size = size_of(facts)
	const input = input_of(facts, previous)

	return table.freeze({
		platform = platform_of(facts, size),
		input = input,
		gamepad = gamepad_of(facts, input),
		orientation = if facts.height > facts.width then "portrait" else "landscape",
		size = size,
		has_touch = facts.touch,
		has_keyboard = facts.keyboard,
		has_mouse = facts.mouse,
	}) :: Info
end

const PLATFORMS = { computer = true, phone = true, tablet = true, console = true, vr = true }
const INPUTS = { keyboard = true, gamepad = true, touch = true }
const GAMEPADS = { xbox = true, playstation = true, generic = true }
const ORIENTATIONS = { landscape = true, portrait = true }
const SIZES = { small = true, medium = true, large = true }

const function check(value: unknown): Info?
	if type(value) ~= "table" then
		return nil
	end

	const raw = value :: any
	if
		type(raw.platform) ~= "string"
		or not PLATFORMS[raw.platform]
		or type(raw.input) ~= "string"
		or not INPUTS[raw.input]
		or (raw.gamepad ~= nil and (type(raw.gamepad) ~= "string" or not GAMEPADS[raw.gamepad]))
		or type(raw.orientation) ~= "string"
		or not ORIENTATIONS[raw.orientation]
		or type(raw.size) ~= "string"
		or not SIZES[raw.size]
		or type(raw.has_touch) ~= "boolean"
		or type(raw.has_keyboard) ~= "boolean"
		or type(raw.has_mouse) ~= "boolean"
	then
		return nil
	end

	return table.freeze({
		platform = raw.platform,
		input = raw.input,
		gamepad = raw.gamepad,
		orientation = raw.orientation,
		size = raw.size,
		has_touch = raw.has_touch,
		has_keyboard = raw.has_keyboard,
		has_mouse = raw.has_mouse,
	}) :: Info
end

const function same(a: Info?, b: Info?): boolean
	if a == nil or b == nil then
		return a == b
	end

	return a.platform == b.platform
		and a.input == b.input
		and a.gamepad == b.gamepad
		and a.orientation == b.orientation
		and a.size == b.size
		and a.has_touch == b.has_touch
		and a.has_keyboard == b.has_keyboard
		and a.has_mouse == b.has_mouse
end

return table.freeze({
	classify = classify,
	check = check,
	same = same,
})

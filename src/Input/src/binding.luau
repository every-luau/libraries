--!strict
const keys = require("./keys")

type Slot = keys.Slot

--[=[
	@within KeyBinding
	@type Kind "chord" | "together" | "sequence" | "hold" | "tap"

	what a binding waits for:

	| kind | made with | fires |
	| --- | --- | --- |
	| `chord` | a key, `"Ctrl+C"`, [Input.chord] | when its last key goes down while the others are held |
	| `together` | [Input.together] | when all its keys are down, pressed in any order within a window |
	| `sequence` | [Input.sequence], [Input.double_tap] | when its steps are pressed one after the other, each soon enough |
	| `hold` | [Input.hold] | once its keys are held long enough |
	| `tap` | [Input.tap] | when its keys are pressed and let go quickly |
]=]
export type Kind = "chord" | "together" | "sequence" | "hold" | "tap"

export type KeyBinding = {
	read kind: Kind,
	read steps: { { Slot } },
	read seconds: number,
	describe: (self: KeyBinding) -> string,
}

const KeyBinding = {}
KeyBinding.__index = KeyBinding

const function label(step: { Slot }): string
	const parts = {}
	for _, each in step do
		table.insert(parts, each.label)
	end

	return table.concat(parts, "+")
end

--[=[
	@class KeyBinding

	what makes an action go down, made with the functions of [Input] or given
	as text like `"Ctrl+C"`. a binding never changes
]=]

--[=[
	@within KeyBinding
	@method describe
	@return string

	returns the binding as a player reads it, for a settings menu or a hint

	```lua
	print(Input.chord("Ctrl", "Shift", "K"):describe()) --> Ctrl+Shift+K
	print(Input.double_tap("W"):describe()) --> Double tap W
	print(Input.sequence({ "S", "D", "J" }):describe()) --> S, D, J
	```
]=]
function KeyBinding.describe(self: KeyBinding): string
	const kind = self.kind
	const steps = self.steps

	if kind == "chord" then
		return label(steps[1])
	elseif kind == "together" then
		const parts = {}
		for _, each in steps[1] do
			table.insert(parts, each.label)
		end

		return table.concat(parts, " & ")
	elseif kind == "hold" then
		return `Hold {label(steps[1])}`
	elseif kind == "tap" then
		return `Tap {label(steps[1])}`
	end

	const parts = {}
	for _, step in steps do
		table.insert(parts, label(step))
	end

	if #parts == 2 and parts[1] == parts[2] then
		return `Double tap {parts[1]}`
	end

	return table.concat(parts, ", ")
end

KeyBinding.__tostring = KeyBinding.describe

table.freeze(KeyBinding)

const function create(kind: Kind, steps: { { Slot } }, seconds: number): KeyBinding
	for _, step in steps do
		table.freeze(step)
	end

	return table.freeze(setmetatable({
		kind = kind,
		steps = table.freeze(steps),
		seconds = seconds,
	}, KeyBinding)) :: any
end

const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == KeyBinding
end

const function step_of(value: any, said: string): { Slot }
	if type(value) == "string" then
		return keys.chord(value, said)
	elseif type(value) == "table" and not is(value) then
		const result = {}
		for _, each in value do
			table.insert(result, keys.slot(each, said))
		end

		if #result == 0 then
			error(`[Input] {said} needs at least one key`, 0)
		end

		return result
	elseif is(value) then
		if value.kind ~= "chord" then
			error(`[Input] {said} needs a key or a chord, got a {value.kind}`, 0)
		end

		return table.clone(value.steps[1])
	end

	return { keys.slot(value, said) }
end

const function from(value: any, said: string): KeyBinding
	if is(value) then
		return value
	end

	return create("chord", { step_of(value, said) }, 0)
end

const function check_seconds(seconds: any, said: string, default: number): number
	if seconds == nil then
		return default
	elseif type(seconds) ~= "number" or seconds <= 0 or seconds ~= seconds or seconds == math.huge then
		error(`[Input] {said} needs a number of seconds above 0, got {tostring(seconds)}`, 0)
	end

	return seconds
end

const function chord(...: any): KeyBinding
	const parts = { ... }
	if #parts == 0 then
		error("[Input] Input.chord needs at least one key", 0)
	end

	const slots = {}
	for _, part in parts do
		for _, each in step_of(part, "Input.chord") do
			table.insert(slots, each)
		end
	end

	return create("chord", { slots }, 0)
end

const function together(list: { any }, window: number?): KeyBinding
	if type(list) ~= "table" or #list < 2 then
		error("[Input] Input.together needs a list of at least 2 keys", 0)
	end

	const slots = {}
	for _, each in list do
		table.insert(slots, keys.slot(each, "Input.together"))
	end

	return create("together", { slots }, check_seconds(window, "Input.together", 0.1))
end

const function sequence(list: { any }, gap: number?): KeyBinding
	if type(list) ~= "table" or #list < 2 then
		error("[Input] Input.sequence needs a list of at least 2 steps", 0)
	end

	const steps = {}
	for _, each in list do
		table.insert(steps, step_of(each, "Input.sequence"))
	end

	return create("sequence", steps, check_seconds(gap, "Input.sequence", 0.3))
end

const function double_tap(key: any, gap: number?): KeyBinding
	const step = step_of(key, "Input.double_tap")
	return create("sequence", { step, table.clone(step) }, check_seconds(gap, "Input.double_tap", 0.25))
end

const function hold(key: any, seconds: number?): KeyBinding
	return create("hold", { step_of(key, "Input.hold") }, check_seconds(seconds, "Input.hold", 0.5))
end

const function tap(key: any, longest: number?): KeyBinding
	return create("tap", { step_of(key, "Input.tap") }, check_seconds(longest, "Input.tap", 0.2))
end

const function parse(text: string): KeyBinding
	if type(text) ~= "string" then
		error(`[Input] Input.parse needs a text, got {typeof(text)}`, 0)
	end

	const trimmed = string.match(text, "^%s*(.-)%s*$") :: string
	const lower = string.lower(trimmed)

	if string.sub(lower, 1, 11) == "double tap " then
		return double_tap(string.sub(trimmed, 12))
	elseif string.sub(lower, 1, 5) == "hold " then
		return hold(string.sub(trimmed, 6))
	elseif string.sub(lower, 1, 4) == "tap " then
		return tap(string.sub(trimmed, 5))
	elseif string.find(trimmed, ",", 1, true) then
		const steps = {}
		for part in string.gmatch(trimmed, "[^,]+") do
			table.insert(steps, part)
		end

		return sequence(steps)
	elseif string.find(trimmed, "&", 1, true) then
		const parts = {}
		for part in string.gmatch(trimmed, "[^&]+") do
			table.insert(parts, part)
		end

		return together(parts)
	end

	return create("chord", { keys.chord(trimmed, "Input.parse") }, 0)
end

return table.freeze({
	parse = parse,
	from = from,
	is = is,
	create = create,
	chord = chord,
	together = together,
	sequence = sequence,
	double_tap = double_tap,
	hold = hold,
	tap = tap,
})

--!strict

export type Slot = {
	read names: { string },
	read label: string,
	read id: string,
}

const ALIASES: { [string]: { string } } = {
	ctrl = { "LeftControl", "RightControl" },
	control = { "LeftControl", "RightControl" },
	shift = { "LeftShift", "RightShift" },
	alt = { "LeftAlt", "RightAlt" },
	cmd = { "LeftSuper", "RightSuper" },
	super = { "LeftSuper", "RightSuper" },
	meta = { "LeftSuper", "RightSuper" },
	mouse1 = { "MouseButton1" },
	lmb = { "MouseButton1" },
	mouse2 = { "MouseButton2" },
	rmb = { "MouseButton2" },
	mouse3 = { "MouseButton3" },
	mmb = { "MouseButton3" },
	enter = { "Return" },
	esc = { "Escape" },
	["0"] = { "Zero" },
	["1"] = { "One" },
	["2"] = { "Two" },
	["3"] = { "Three" },
	["4"] = { "Four" },
	["5"] = { "Five" },
	["6"] = { "Six" },
	["7"] = { "Seven" },
	["8"] = { "Eight" },
	["9"] = { "Nine" },
}

const ALIAS_LABELS: { [string]: string } = {
	["LeftControl RightControl"] = "Ctrl",
	["LeftShift RightShift"] = "Shift",
	["LeftAlt RightAlt"] = "Alt",
	["LeftSuper RightSuper"] = "Cmd",
}

const MODIFIERS: { [string]: string } = {
	LeftControl = "ctrl",
	RightControl = "ctrl",
	LeftShift = "shift",
	RightShift = "shift",
	LeftAlt = "alt",
	RightAlt = "alt",
	LeftSuper = "cmd",
	RightSuper = "cmd",
}

const MOUSE = { MouseButton1 = true, MouseButton2 = true, MouseButton3 = true }

const LABELS: { [string]: string } = {
	MouseButton1 = "Mouse1",
	MouseButton2 = "Mouse2",
	MouseButton3 = "Mouse3",
	Return = "Enter",
	Zero = "0",
	One = "1",
	Two = "2",
	Three = "3",
	Four = "4",
	Five = "5",
	Six = "6",
	Seven = "7",
	Eight = "8",
	Nine = "9",
}

const function is_key_name(name: string): boolean
	if MOUSE[name] then
		return true
	end

	const ok, item = pcall(function()
		return (Enum.KeyCode :: any)[name]
	end)

	return ok and item ~= nil and name ~= "Unknown"
end

const function slot_of(names: { string }): Slot
	table.sort(names)
	const id = table.concat(names, " ")

	return table.freeze({
		names = table.freeze(names),
		label = ALIAS_LABELS[id] or LABELS[names[1]] or names[1],
		id = id,
	})
end

const function slot(value: any, said: string): Slot
	if type(value) ~= "string" then
		const ok, name = pcall(function()
			return value.Name
		end)

		if not ok or type(name) ~= "string" or not is_key_name(name) then
			error(`[Input] {said} needs a key, got {typeof(value)}`, 0)
		end

		return slot_of({ name })
	end

	const trimmed = string.match(value, "^%s*(.-)%s*$") :: string
	const alias = ALIASES[string.lower(trimmed)]

	if alias then
		return slot_of(table.clone(alias))
	end

	if is_key_name(trimmed) then
		return slot_of({ trimmed })
	end

	const capital = string.upper(string.sub(trimmed, 1, 1)) .. string.sub(trimmed, 2)
	if is_key_name(capital) then
		return slot_of({ capital })
	end

	error(`[Input] {said} needs a key, "{value}" is not one`, 0)
end

const function chord(text: string, said: string): { Slot }
	const result = {}
	for part in string.gmatch(text, "[^+]+") do
		table.insert(result, slot(part, said))
	end

	if #result == 0 then
		error(`[Input] {said} needs a key, got an empty text`, 0)
	end

	return result
end

const function contains(target: Slot, name: string): boolean
	return table.find(target.names, name) ~= nil
end

return table.freeze({
	MODIFIERS = MODIFIERS,
	slot = slot,
	slot_of = slot_of,
	chord = chord,
	contains = contains,
	is_key_name = is_key_name,
})

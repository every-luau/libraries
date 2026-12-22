const AnalyticsService = game:GetService("AnalyticsService")
const RunService = game:GetService("RunService")

const Person = require(script.Parent.Parent.Person)

export type Person = Person.Person
export type Fields = { [string]: any }

const core = {}

core.MAX_CURRENCIES = 10
core.MAX_FUNNELS = 10
core.MAX_JOURNEYS = math.huge
core.MAX_EVENTS = 100
core.MAX_STEPS = 100
core.MAX_FIELDS = 3

const FIELD_KEYS = { "CustomField01", "CustomField02", "CustomField03" }

local verbose = false

const taken: { [string]: { [string]: true } } = { currency = {}, event = {}, funnel = {}, journey = {} }
const counts: { [string]: number } = { currency = 0, event = 0, funnel = 0, journey = 0 }
const limits: { [string]: number } = {
	currency = core.MAX_CURRENCIES,
	event = core.MAX_EVENTS,
	funnel = core.MAX_FUNNELS,
	journey = core.MAX_JOURNEYS,
}

function core.set_verbose(value: boolean)
	verbose = value
end

function core.claim(kind: string, name: string, said: string, level: number)
	if type(name) ~= "string" or name == "" then
		error(`{said} needs a name, got {typeof(name)}`, level + 1)
	end

	if taken[kind][name] then
		error(`{said}: the {kind} "{name}" is declared already, keep the first one`, level + 1)
	end

	if counts[kind] >= limits[kind] then
		error(`{said}: Roblox keeps {limits[kind]} {kind} names at most, "{name}" would go past it`, level + 1)
	end

	taken[kind][name] = true
	counts[kind] += 1
end

function core.check_field_names(names: { string }, said: string, level: number)
	if type(names) ~= "table" then
		error(`{said} needs a list of field names, got {typeof(names)}`, level + 1)
	end

	if #names > core.MAX_FIELDS then
		error(`{said}: Roblox reads {core.MAX_FIELDS} custom fields at most, got {#names}`, level + 1)
	end

	for index, name in names do
		if type(name) ~= "string" or name == "" then
			error(`{said}: field {index} needs a name, got {typeof(name)}`, level + 1)
		end

		if table.find(names, name) ~= index then
			error(`{said}: the field "{name}" is there twice`, level + 1)
		end
	end
end

function core.fields(names: { string }, given: Fields?, said: string, level: number): { [string]: string }?
	if given == nil then
		return nil
	end

	if type(given) ~= "table" then
		error(`{said} takes custom fields as a table, got {typeof(given)}`, level + 1)
	end

	for key in given do
		if not table.find(names, key) then
			const known = if #names > 0 then `"{table.concat(names, `", "`)}"` else "none, declare them with set_fields"
			error(`{said}: "{tostring(key)}" is not a declared field, the fields are {known}`, level + 1)
		end
	end

	const result: { [string]: string } = {}
	local any = false

	for index, name in names do
		const value = given[name]
		if value ~= nil then
			result[FIELD_KEYS[index]] = `{name} - {tostring(value)}`
			any = true
		end
	end

	return if any then result else nil
end

function core.fields_loose(names: { string }, given: Fields?): { [string]: string }?
	if given == nil then
		return nil
	end

	const result: { [string]: string } = {}
	local any = false

	for index, name in names do
		const value = given[name]
		if value ~= nil then
			result[FIELD_KEYS[index]] = `{name} - {tostring(value)}`
			any = true
		end
	end

	return if any then result else nil
end

function core.player(player: Person, said: string, level: number): Player
	if not RunService:IsServer() then
		error(`{said} logs from the server only, AnalyticsService ignores clients`, level + 1)
	end

	Person.check(player, said, level + 1)

	const found = Person.get_player(player)
	if not found then
		error(`{said} needs a player in this server, AnalyticsService logs for a Player`, level + 1)
	end

	return found
end

function core.is_server(): boolean
	return RunService:IsServer()
end

function core.send(method: string, player: Player, ...: any)
	if verbose then
		const parts: { string } = {}
		local last = select("#", ...)

		while last > 0 and select(last, ...) == nil do
			last -= 1
		end

		for index = 1, last do
			const value = select(index, ...)
			if type(value) == "table" then
				const list: { string } = {}
				for _, field in value do
					table.insert(list, tostring(field))
				end

				table.sort(list)
				table.insert(parts, `\{{table.concat(list, ", ")}\}`)
			else
				table.insert(parts, tostring(value))
			end
		end

		print(`[Analystic] {method} {player.Name} {table.concat(parts, " ")}`)
	end

	const ok, err = pcall((AnalyticsService :: any)[method], AnalyticsService, player, ...)
	if not ok then
		warn(`[Analystic] {method} failed for {player.Name}: {err}`)
	end
end

return core

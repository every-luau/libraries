--!strict

export type Kind = "event" | "change" | "attribute" | "tags" | "children" | "ref" | "cleanup"

export type Key = {
	read kind: Kind,
	read name: string?,
}

const Key = {}
Key.__index = Key
Key.__tostring = function(self: Key): string
	return if self.name then `Design.{self.kind} "{self.name}"` else `Design.{self.kind}`
end

table.freeze(Key)

const function make(kind: Kind, name: string?): Key
	return table.freeze(setmetatable({ kind = kind, name = name }, Key)) :: any
end

const function is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == Key
end

const named: { [string]: Key } = {}

const function with_name(kind: Kind, name: string): Key
	if type(name) ~= "string" or name == "" then
		error(`[Design] Design.{kind} needs a name, got {typeof(name)}`, 0)
	end

	const id = `{kind} {name}`
	local found = named[id]

	if not found then
		found = make(kind, name)
		named[id] = found
	end

	return found
end

return table.freeze({
	is = is,
	with_name = with_name,
	TAGS = make("tags"),
	CHILDREN = make("children"),
	REF = make("ref"),
	CLEANUP = make("cleanup"),
})

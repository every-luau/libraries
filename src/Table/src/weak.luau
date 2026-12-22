--!strict

export type Mode = "keys" | "values" | "both"

const METAS: { [string]: any } = {
	keys = table.freeze({ __mode = "k" }),
	values = table.freeze({ __mode = "v" }),
	both = table.freeze({ __mode = "kv" }),
}

const function meta_of(mode: Mode, said: string, level: number): { __mode: string }
	const meta = METAS[mode]
	if meta == nil then
		error(`{said} needs "keys", "values" or "both", got {tostring(mode)}`, level + 1)
	end

	return meta
end

const function strengthen<T>(data: T): T
	const meta = getmetatable(data :: any)
	if meta ~= nil and (meta == METAS.keys or meta == METAS.values or meta == METAS.both) then
		setmetatable(data :: any, nil)
	end

	return data
end

return table.freeze({
	meta_of = meta_of,
	strengthen = strengthen,
})

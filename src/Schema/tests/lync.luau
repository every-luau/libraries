--!nonstrict
-- A stand-in for Lync, which needs the Roblox engine. its codecs only remember
-- how they were built, so tests can check which Lync codec a schema makes, and
-- `encode` keeps a copy of the value behind an id that `decode` gives back,
-- running the codec's validates like Lync does. what is kept is the value each
-- `as` lowers to, so a round trip goes through both of its functions.

local Codec = {}
Codec.__index = Codec

local function make(kind, ...)
	return setmetatable({ kind = kind, args = table.pack(...), validates = {} }, Codec)
end

function Codec:validate(check)
	local copy = setmetatable(table.clone(self), Codec)
	copy.validates = table.clone(self.validates)
	table.insert(copy.validates, check)
	return copy
end

function Codec:as(lift, lower)
	local copy = setmetatable(table.clone(self), Codec)
	copy.lift = lift
	copy.lower = lower
	return copy
end

local function constructor(kind)
	return function(...)
		return make(kind, ...)
	end
end

-- walks a value along its codec, through `lower` on the way out and `lift` on
-- the way back in
local function walk(codec, value, sending)
	if sending and codec.lower then
		value = codec.lower(value)
	end

	local kind, args = codec.kind, codec.args
	local out = value
	if value == nil then
		assert(kind == "optional" or kind == "empty" or kind == "inst", `a {kind} got nil`)
	elseif kind == "struct" then
		out = {}
		for key, field in args[1] do
			out[key] = walk(field, value[key], sending)
		end
	elseif kind == "array" then
		out = {}
		for index, item in value do
			out[index] = walk(args[1], item, sending)
		end
	elseif kind == "map" then
		out = {}
		for key, item in value do
			out[walk(args[1], key, sending)] = walk(args[2], item, sending)
		end
	elseif kind == "optional" then
		out = walk(args[1], value, sending)
	elseif kind == "tagged" then
		local field = args[1]
		out = walk(args[2][value[field]], value, sending)
		out[field] = value[field]
	end

	if not sending and codec.lift then
		out = codec.lift(out)
	end
	return out
end

local stored = {}

local Lync = {
	empty = constructor("empty"),
	bool = constructor("bool"),
	f32 = constructor("f32"),
	bitfield = constructor("bitfield"),
	int = constructor("int"),
	quant = constructor("quant"),
	f64 = constructor("f64"),
	vlq = constructor("vlq"),
	vli = constructor("vli"),
	str = constructor("str"),
	buffer = constructor("buffer"),
	enum = constructor("enum"),
	struct = constructor("struct"),
	array = constructor("array"),
	map = constructor("map"),
	optional = constructor("optional"),
	tagged = constructor("tagged"),
	vec2 = constructor("vec2"),
	vec3 = constructor("vec3"),
	cframe = constructor("cframe"),
	color3 = constructor("color3"),
	inst = constructor("inst"),
	rotation = { quat = constructor("quat") },
}

function Lync.encode(codec, value)
	table.insert(stored, { value = walk(codec, value, true) })
	local bytes = buffer.create(4)
	buffer.writeu32(bytes, 0, #stored)
	return bytes, nil
end

function Lync.decode(codec, bytes)
	local value = walk(codec, stored[buffer.readu32(bytes, 0)].value, false)
	for _, check in codec.validates do
		local reason = check(value, { player = nil, now = 0, last = nil })
		if reason then
			error(`decode refused the bytes: {reason}`, 2)
		end
	end
	return value
end

return Lync

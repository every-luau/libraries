--!strict

const datatypes = require("./datatypes")

const TAG_NIL = 0
const TAG_FALSE = 1
const TAG_TRUE = 2
const TAG_UINT = 3
const TAG_NINT = 4
const TAG_FLOAT = 5
const TAG_STRING = 6
const TAG_BUFFER = 7
const TAG_TABLE = 8
const TAG_DATATYPE = 9

const MAX_UINT = 2 ^ 53

type Writer = { bytes: buffer, size: number, seen: { [any]: true } }
type Reader = { bytes: buffer, at: number }

const function reserve(writer: Writer, count: number): number
	const at = writer.size
	const needed = at + count

	if needed > buffer.len(writer.bytes) then
		const grown = buffer.create(math.max(needed, buffer.len(writer.bytes) * 2))
		buffer.copy(grown, 0, writer.bytes, 0, at)
		writer.bytes = grown
	end

	writer.size = needed
	return at
end

const function write_u8(writer: Writer, value: number)
	const at = reserve(writer, 1)
	buffer.writeu8(writer.bytes, at, value)
end

const function write_varint(writer: Writer, value: number)
	local rest = value
	while rest >= 128 do
		write_u8(writer, rest % 128 + 128)
		rest //= 128
	end

	write_u8(writer, rest)
end

const function write_string(writer: Writer, value: string)
	write_varint(writer, #value)
	const at = reserve(writer, #value)
	buffer.writestring(writer.bytes, at, value)
end

const function write_value(writer: Writer, value: any)
	const kind = typeof(value)

	if value == nil then
		write_u8(writer, TAG_NIL)
	elseif kind == "boolean" then
		write_u8(writer, if value then TAG_TRUE else TAG_FALSE)
	elseif kind == "number" then
		if value % 1 == 0 and math.abs(value) < MAX_UINT then
			write_u8(writer, if value >= 0 then TAG_UINT else TAG_NINT)
			write_varint(writer, math.abs(value))
		else
			write_u8(writer, TAG_FLOAT)
			const at = reserve(writer, 8)
			buffer.writef64(writer.bytes, at, value)
		end
	elseif kind == "string" then
		write_u8(writer, TAG_STRING)
		write_string(writer, value)
	elseif kind == "buffer" then
		const length = buffer.len(value)
		write_u8(writer, TAG_BUFFER)
		write_varint(writer, length)

		const at = reserve(writer, length)

		buffer.copy(writer.bytes, at, value, 0, length)
	elseif datatypes[kind] then
		write_u8(writer, TAG_DATATYPE)
		write_string(writer, kind)
		write_value(writer, datatypes[kind].lower(value))
	elseif kind == "table" then
		if writer.seen[value] then
			error("a table that contains itself", 0)
		end

		writer.seen[value] = true

		local count = 0
		for _ in value do
			count += 1
		end

		write_u8(writer, TAG_TABLE)
		write_varint(writer, count)

		for key, item in value do
			write_value(writer, key)
			write_value(writer, item)
		end

		writer.seen[value] = nil
	else
		error(`a value of type {kind}`, 0)
	end
end

const function take(reader: Reader, count: number): number
	const at = reader.at
	if at + count > buffer.len(reader.bytes) then
		error("Schema.unknown got bytes that end too early", 0)
	end

	reader.at = at + count
	return at
end

const function read_u8(reader: Reader): number
	return buffer.readu8(reader.bytes, take(reader, 1))
end

const function read_varint(reader: Reader): number
	local value, scale = 0, 1
	while true do
		const byte = read_u8(reader)
		if byte < 128 then
			return value + byte * scale
		end

		value += (byte - 128) * scale
		scale *= 128
	end
end

const function read_string(reader: Reader): string
	const length = read_varint(reader)
	return buffer.readstring(reader.bytes, take(reader, length), length)
end

const function read_value(reader: Reader): any
	const tag = read_u8(reader)
	if tag == TAG_NIL then
		return nil
	elseif tag == TAG_FALSE then
		return false
	elseif tag == TAG_TRUE then
		return true
	elseif tag == TAG_UINT then
		return read_varint(reader)
	elseif tag == TAG_NINT then
		return -read_varint(reader)
	elseif tag == TAG_FLOAT then
		return buffer.readf64(reader.bytes, take(reader, 8))
	elseif tag == TAG_STRING then
		return read_string(reader)
	elseif tag == TAG_BUFFER then
		const length = read_varint(reader)
		const at = take(reader, length)
		const value = buffer.create(length)

		buffer.copy(value, 0, reader.bytes, at, length)

		return value
	elseif tag == TAG_TABLE then
		const value = {}
		for _ = 1, read_varint(reader) do
			const key = read_value(reader)
			value[key] = read_value(reader)
		end

		return value
	elseif tag == TAG_DATATYPE then
		const kind = read_string(reader)
		const datatype = datatypes[kind]

		if datatype == nil then
			error("Schema.unknown got a datatype it does not know", 0)
		end

		return datatype.lift(read_value(reader))
	end

	error(`Schema.unknown got bytes it cannot read, tag {tag}`, 0)
end

const pack = {}

function pack.encode(value: any): buffer
	const writer: Writer = { bytes = buffer.create(64), size = 0, seen = {} }
	write_value(writer, value)

	const bytes = buffer.create(writer.size)
	buffer.copy(bytes, 0, writer.bytes, 0, writer.size)

	return bytes
end

function pack.decode(bytes: buffer): any
	const reader: Reader = { bytes = bytes, at = 0 }
	const value = read_value(reader)

	if reader.at ~= buffer.len(bytes) then
		error("Schema.unknown got more bytes than one value", 0)
	end

	return value
end

return table.freeze(pack)

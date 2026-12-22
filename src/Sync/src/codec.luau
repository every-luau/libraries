--!strict

const TAG_NIL = 0
const TAG_FALSE = 1
const TAG_TRUE = 2
const TAG_UINT = 3
const TAG_NINT = 4
const TAG_FLOAT = 5
const TAG_STRING = 6
const TAG_TABLE = 7
const TAG_BUFFER = 8
const TAG_INSTANCE = 9
const TAG_VECTOR2 = 10
const TAG_VECTOR3 = 11
const TAG_CFRAME = 12
const TAG_COLOR3 = 13
const TAG_ENUM = 14
const TAG_UDIM = 15
const TAG_UDIM2 = 16

const MAX_UINT = 2 ^ 53

type Writer = {
	bytes: buffer,
	size: number,
	refs: { Instance },
	seen: { [any]: true },
}

type Reader = { bytes: buffer, at: number, refs: { Instance? } }

const function reserve(writer: Writer, count: number)
	const needed = writer.size + count
	const capacity = buffer.len(writer.bytes)

	if needed <= capacity then
		return
	end

	local grown = capacity * 2
	while grown < needed do
		grown *= 2
	end

	const bytes = buffer.create(grown)
	buffer.copy(bytes, 0, writer.bytes, 0, writer.size)
	writer.bytes = bytes
end

const function write_u8(writer: Writer, value: number)
	reserve(writer, 1)
	buffer.writeu8(writer.bytes, writer.size, value)

	writer.size += 1
end

const function write_f64(writer: Writer, value: number)
	reserve(writer, 8)
	buffer.writef64(writer.bytes, writer.size, value)

	writer.size += 8
end

const function write_f32(writer: Writer, value: number)
	reserve(writer, 4)
	buffer.writef32(writer.bytes, writer.size, value)

	writer.size += 4
end

const function write_varint(writer: Writer, value: number)
	while value >= 128 do
		write_u8(writer, value % 128 + 128)
		value = value // 128
	end

	write_u8(writer, value)
end

const function write_string(writer: Writer, value: string)
	const length = #value
	write_varint(writer, length)
	reserve(writer, length)

	buffer.writestring(writer.bytes, writer.size, value)

	writer.size += length
end

local write_value: (writer: Writer, value: any) -> ()

const function write_table(writer: Writer, value: { [any]: any })
	if writer.seen[value] then
		error("Sync can not send a table that contains itself", 0)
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
end

function write_value(writer: Writer, value: any)
	const kind = typeof(value)

	if value == nil then
		write_u8(writer, TAG_NIL)
	elseif kind == "boolean" then
		write_u8(writer, if value then TAG_TRUE else TAG_FALSE)
	elseif kind == "number" then
		if value == math.floor(value) and math.abs(value) < MAX_UINT then
			write_u8(writer, if value >= 0 then TAG_UINT else TAG_NINT)
			write_varint(writer, math.abs(value))
		else
			write_u8(writer, TAG_FLOAT)
			write_f64(writer, value)
		end
	elseif kind == "string" then
		write_u8(writer, TAG_STRING)
		write_string(writer, value)
	elseif kind == "table" then
		write_table(writer, value)
	elseif kind == "buffer" then
		write_u8(writer, TAG_BUFFER)
		const length = buffer.len(value)

		write_varint(writer, length)
		reserve(writer, length)

		buffer.copy(writer.bytes, writer.size, value, 0, length)
		writer.size += length
	elseif kind == "Instance" then
		write_u8(writer, TAG_INSTANCE)
		table.insert(writer.refs, value)
		write_varint(writer, #writer.refs)
	elseif kind == "Vector2" then
		write_u8(writer, TAG_VECTOR2)
		write_f64(writer, value.X)
		write_f64(writer, value.Y)
	elseif kind == "Vector3" then
		write_u8(writer, TAG_VECTOR3)
		write_f64(writer, value.X)
		write_f64(writer, value.Y)
		write_f64(writer, value.Z)
	elseif kind == "CFrame" then
		write_u8(writer, TAG_CFRAME)

		for _, component in { value:GetComponents() } do
			write_f64(writer, component)
		end
	elseif kind == "Color3" then
		write_u8(writer, TAG_COLOR3)
		write_f32(writer, value.R)
		write_f32(writer, value.G)
		write_f32(writer, value.B)
	elseif kind == "EnumItem" then
		write_u8(writer, TAG_ENUM)
		write_string(writer, tostring(value.EnumType))
		write_string(writer, value.Name)
	elseif kind == "UDim" then
		write_u8(writer, TAG_UDIM)
		write_f64(writer, value.Scale)
		write_f64(writer, value.Offset)
	elseif kind == "UDim2" then
		write_u8(writer, TAG_UDIM2)
		write_f64(writer, value.X.Scale)
		write_f64(writer, value.X.Offset)
		write_f64(writer, value.Y.Scale)
		write_f64(writer, value.Y.Offset)
	else
		error(`Sync can not send a {kind}`, 0)
	end
end

const function read_u8(reader: Reader): number
	const value = buffer.readu8(reader.bytes, reader.at)
	reader.at += 1

	return value
end

const function read_f64(reader: Reader): number
	const value = buffer.readf64(reader.bytes, reader.at)
	reader.at += 8

	return value
end

const function read_f32(reader: Reader): number
	const value = buffer.readf32(reader.bytes, reader.at)
	reader.at += 4

	return value
end

const function read_varint(reader: Reader): number
	local value = 0
	local scale = 1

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
	const value = buffer.readstring(reader.bytes, reader.at, length)

	reader.at += length

	return value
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
		return read_f64(reader)
	elseif tag == TAG_STRING then
		return read_string(reader)
	elseif tag == TAG_TABLE then
		const value = {}
		for _ = 1, read_varint(reader) do
			const key = read_value(reader)
			const item = read_value(reader)

			if key ~= nil then
				value[key] = item
			end
		end

		return value
	elseif tag == TAG_BUFFER then
		const length = read_varint(reader)
		const value = buffer.create(length)

		buffer.copy(value, 0, reader.bytes, reader.at, length)
		reader.at += length

		return value
	elseif tag == TAG_INSTANCE then
		return reader.refs[read_varint(reader)]
	elseif tag == TAG_VECTOR2 then
		return Vector2.new(read_f64(reader), read_f64(reader))
	elseif tag == TAG_VECTOR3 then
		return Vector3.new(read_f64(reader), read_f64(reader), read_f64(reader))
	elseif tag == TAG_CFRAME then
		const components = table.create(12, 0)
		for index = 1, 12 do
			components[index] = read_f64(reader)
		end

		return (CFrame.new :: any)(table.unpack(components))
	elseif tag == TAG_COLOR3 then
		return Color3.new(read_f32(reader), read_f32(reader), read_f32(reader))
	elseif tag == TAG_ENUM then
		const enum_name = read_string(reader)
		const item_name = read_string(reader)

		return (Enum :: any)[enum_name][item_name]
	elseif tag == TAG_UDIM then
		return UDim.new(read_f64(reader), read_f64(reader))
	elseif tag == TAG_UDIM2 then
		return UDim2.new(read_f64(reader), read_f64(reader), read_f64(reader), read_f64(reader))
	end

	error(`Sync got bytes it can not read (tag {tag})`, 0)
end

const codec = {}

function codec.encode(value: any): (buffer, { Instance })
	const writer: Writer = { bytes = buffer.create(64), size = 0, refs = {}, seen = {} }
	write_value(writer, value)

	const bytes = buffer.create(writer.size)
	buffer.copy(bytes, 0, writer.bytes, 0, writer.size)

	return bytes, writer.refs
end

function codec.decode(bytes: buffer, refs: { Instance? }): any
	const reader: Reader = { bytes = bytes, at = 0, refs = refs }
	return read_value(reader)
end

return codec

--!strict

const EncodingService = game:GetService("EncodingService")

const TAG_LENGTH = 8
const ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

const function new_tag(): string
	const chars = table.create(TAG_LENGTH)
	for index = 1, TAG_LENGTH do
		const at = math.random(1, #ALPHABET)
		chars[index] = string.sub(ALPHABET, at, at)
	end

	return table.concat(chars)
end

const envelope = {
	tag = new_tag(),
}

function envelope.pack(schema: any, message: any): (string?, string?)
	const bytes, refs = schema:encode(message)
	if refs ~= nil and #refs > 0 then
		return nil, "holds an Instance, which another server cannot see"
	end

	return envelope.tag .. buffer.tostring(EncodingService:Base64Encode(bytes)), nil
end

function envelope.unpack(schema: any, data: unknown): (string?, any, string?)
	if type(data) ~= "string" or #data < TAG_LENGTH then
		return nil, nil, `expected a message sent by Broadcast, got a {typeof(data)}`
	end

	const ok, result = pcall(function()
		const bytes = EncodingService:Base64Decode(buffer.fromstring(string.sub(data, TAG_LENGTH + 1)))
		return schema:assert(schema:decode(bytes))
	end)

	if not ok then
		return nil, nil, tostring(result)
	end

	return string.sub(data, 1, TAG_LENGTH), result, nil
end

return envelope

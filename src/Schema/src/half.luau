--!strict

const SIGN = 0x8000
const STEPS = 1024
const SMALLEST_NORMAL = 2 ^ -14
const SMALLEST = 2 ^ -24

const half = {}

half.MAX = 65504

function half.encode(value: number): number
	const sign = if value < 0 then SIGN else 0
	const size = math.abs(value)

	if size < SMALLEST_NORMAL then
		return sign + math.round(size / SMALLEST)
	end

	const fraction, exponent = math.frexp(size)
	return sign + (exponent + 14) * STEPS + math.round((fraction * 2 - 1) * STEPS)
end

function half.decode(bits: number): number
	const sign = if bits >= SIGN then -1 else 1
	const rest = bits % SIGN
	const exponent, fraction = rest // STEPS, rest % STEPS

	if exponent == 0 then
		return sign * fraction * SMALLEST
	elseif exponent == 31 then
		error("Schema.float16 got an infinity or a NaN", 0)
	end

	return sign * (1 + fraction / STEPS) * 2 ^ (exponent - 15)
end

return table.freeze(half)

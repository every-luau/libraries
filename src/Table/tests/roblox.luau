--!strict
-- Minimal stand-in for the Roblox globals Table uses, since lest's native
-- backend has none: `Random`, seeded with a small linear congruential generator
-- so the same seed gives the same numbers.

local globals = _G :: any

local Random = {}
Random.__index = Random

function Random.new(seed: number?)
	return setmetatable({ _state = math.floor(seed or os.clock() * 1e6) % 2147483646 + 1 }, Random)
end

function Random.NextInteger(self: any, min: number, max: number): number
	self._state = (self._state * 48271) % 2147483647
	return min + self._state % (max - min + 1)
end

globals.Random = Random

return nil

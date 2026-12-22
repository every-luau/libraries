--!strict

export type Decayed = {
	sum: number,
	weight: number,
	at: number,
}

const decay = {}

function decay.new(now: number): Decayed
	return { sum = 0, weight = 0, at = now }
end

function decay.fade(self: Decayed, now: number, half_life: number)
	const passed = now - self.at
	if passed > 0 then
		const kept = 0.5 ^ (passed / half_life)
		self.sum *= kept
		self.weight *= kept
		self.at = now
	end
end

function decay.add(self: Decayed, value: number, weight: number, now: number, half_life: number)
	decay.fade(self, now, half_life)
	self.sum += value * weight
	self.weight += weight
end

function decay.mean(self: Decayed, prior: number, strength: number): number
	return (self.sum + prior * strength) / (self.weight + strength)
end

function decay.read(value: any): Decayed?
	if type(value) ~= "table" then
		return nil
	end

	for _, name in { "sum", "weight", "at" } do
		const number = value[name]
		if type(number) ~= "number" or number ~= number or math.abs(number) == math.huge then
			return nil
		end
	end

	return { sum = value.sum, weight = math.max(value.weight, 0), at = value.at }
end

return decay

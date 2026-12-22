--!strict

export type Range = {
	min: number,
	max: number,
	step: number,
}

const range = {}

const function clean(value: number): number
	return tonumber(string.format("%.12g", value)) :: number
end

function range.snap(self: Range, value: number): number
	const inside = math.clamp(value, self.min, self.max)

	if self.step <= 0 then
		return inside
	end

	const stepped = self.min + math.round((inside - self.min) / self.step) * self.step
	if stepped > self.max or self.max - inside < math.abs(stepped - inside) then
		return self.max
	end

	return clean(stepped)
end

function range.value_at(self: Range, alpha: number): number
	return range.snap(self, self.min + (self.max - self.min) * math.clamp(alpha, 0, 1))
end

function range.alpha_of(self: Range, value: number): number
	return math.clamp((value - self.min) / (self.max - self.min), 0, 1)
end

function range.nudge(self: Range, value: number, direction: number): number
	const step = if self.step > 0 then self.step else (self.max - self.min) / 20
	const target = value + step * direction

	if self.step > 0 and direction < 0 and value == self.max then
		const last = self.min + math.ceil((self.max - self.min) / self.step - 1e-9) * self.step - self.step
		return clean(math.max(last, self.min))
	end

	return range.snap(self, target)
end

function range.place(point: Vector2, position: Vector2, size: Vector2, rotation: number, vertical: boolean): number
	const length = if vertical then size.Y else size.X
	if length <= 0 then
		return 0
	end

	const x = point.X - position.X - size.X / 2
	const y = point.Y - position.Y - size.Y / 2
	const angle = math.rad(-rotation)

	if vertical then
		return 0.5 - (x * math.sin(angle) + y * math.cos(angle)) / length
	end

	return 0.5 + (x * math.cos(angle) - y * math.sin(angle)) / length
end

return range

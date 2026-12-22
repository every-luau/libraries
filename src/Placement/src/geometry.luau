--!strict

export type Spot = {
	x: number,
	y: number,
	z: number,
	rotation: number,
}

export type Box = {
	spot: Spot,
	size: Vector3,
}

const TOLERANCE = 0.02

const geometry = { TOLERANCE = TOLERANCE }

const function tidy(value: number): number
	const rounded = math.round(value * 1000) / 1000
	return if rounded == 0 then 0 else rounded
end

function geometry.spot(x: number, y: number, z: number, rotation: number): Spot
	return { x = tidy(x), y = tidy(y), z = tidy(z), rotation = tidy(rotation % 360) % 360 }
end

const function is_number(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < 1e6
end

function geometry.read(value: any): Spot?
	if type(value) ~= "table" then
		return nil
	end

	const x, y, z, rotation = value.x, value.y, value.z, value.rotation
	if is_number(x) and is_number(y) and is_number(z) and is_number(rotation) then
		return geometry.spot(x, y, z, rotation)
	end

	return nil
end

function geometry.extents(size: Vector3, rotation: number): (number, number)
	const angle = math.rad(rotation)
	const cos, sin = math.abs(math.cos(angle)), math.abs(math.sin(angle))

	return size.X * cos + size.Z * sin, size.X * sin + size.Z * cos
end

const function snap_axis(position: number, extent: number, surface: number, grid: number): number
	const cells = math.max(math.round(extent / grid), 1)
	const edge = -surface / 2
	const first = math.round((position - edge) / grid - cells / 2)
	const last = math.max(math.floor((surface + TOLERANCE) / grid) - cells, 0)

	return edge + (math.clamp(first, 0, last) + cells / 2) * grid
end

const function clamp_axis(position: number, extent: number, surface: number): number
	const room = math.max((surface - extent) / 2, 0)
	return math.clamp(position, -room, room)
end

function geometry.snap(x: number, z: number, size: Vector3, rotation: number, surface: Vector3, grid: number): (number, number)
	const width, depth = geometry.extents(size, rotation)

	if grid > 0 then
		return snap_axis(x, width, surface.X, grid), snap_axis(z, depth, surface.Z, grid)
	end

	return clamp_axis(x, width, surface.X), clamp_axis(z, depth, surface.Z)
end

function geometry.is_inside(box: Box, surface: Vector3): boolean
	const width, depth = geometry.extents(box.size, box.spot.rotation)
	return math.abs(box.spot.x) + width / 2 <= surface.X / 2 + TOLERANCE
		and math.abs(box.spot.z) + depth / 2 <= surface.Z / 2 + TOLERANCE
end

const function reach(box: Box, x: number, z: number): number
	const angle = math.rad(box.spot.rotation)
	const cos, sin = math.cos(angle), math.sin(angle)

	return math.abs(x * cos - z * sin) * box.size.X / 2 + math.abs(x * sin + z * cos) * box.size.Z / 2
end

const function is_apart(a: Box, b: Box, x: number, z: number): boolean
	const distance = math.abs((b.spot.x - a.spot.x) * x + (b.spot.z - a.spot.z) * z)
	return distance >= reach(a, x, z) + reach(b, x, z) - TOLERANCE
end

function geometry.overlaps(a: Box, b: Box): boolean
	if
		a.spot.y + a.size.Y <= b.spot.y + TOLERANCE
		or b.spot.y + b.size.Y <= a.spot.y + TOLERANCE
	then
		return false
	end

	for _, box in { a, b } do
		const angle = math.rad(box.spot.rotation)
		const cos, sin = math.cos(angle), math.sin(angle)

		if is_apart(a, b, cos, -sin) or is_apart(a, b, sin, cos) then
			return false
		end
	end

	return true
end

function geometry.covers(box: Box, x: number, z: number): boolean
	const angle = math.rad(box.spot.rotation)
	const cos, sin = math.cos(angle), math.sin(angle)
	const dx, dz = x - box.spot.x, z - box.spot.z

	return math.abs(dx * cos - dz * sin) <= box.size.X / 2 + TOLERANCE
		and math.abs(dx * sin + dz * cos) <= box.size.Z / 2 + TOLERANCE
end

function geometry.rests_on(box: Box, other: Box): boolean
	return math.abs(other.spot.y + other.size.Y - box.spot.y) <= TOLERANCE
		and geometry.covers(other, box.spot.x, box.spot.z)
end

return geometry

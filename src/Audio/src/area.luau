--!strict

export type Area = {
	contains: (point: Vector3) -> boolean,
	destroy: () -> (),
}

const function in_part(part: BasePart, point: Vector3): boolean
	const relative = part.CFrame:PointToObjectSpace(point)
	const size = part.Size
	const shape = if part:IsA("Part") then (part :: Part).Shape else nil

	if shape == Enum.PartType.Ball then
		const radius = math.min(size.X, size.Y, size.Z) / 2
		return relative.X * relative.X + relative.Y * relative.Y + relative.Z * relative.Z <= radius * radius
	elseif shape == Enum.PartType.Cylinder then
		const radius = math.min(size.Y, size.Z) / 2
		return math.abs(relative.X) <= size.X / 2 and relative.Y * relative.Y + relative.Z * relative.Z <= radius * radius
	end

	return math.abs(relative.X) <= size.X / 2 and math.abs(relative.Y) <= size.Y / 2 and math.abs(relative.Z) <= size.Z / 2
end

const area = {}

function area.is(value: any): boolean
	if typeof(value) == "Instance" then
		const instance = value :: Instance
		return instance:IsA("BasePart") or instance:IsA("Model") or instance:IsA("Folder")
	end

	return type(value) == "table" and type(value.contains_point) == "function"
end

function area.new(value: any): Area
	if typeof(value) ~= "Instance" then
		return {
			contains = function(point: Vector3): boolean
				return value:contains_point(point)
			end,
			destroy = function() end,
		}
	end

	const instance = value :: Instance
	if instance:IsA("BasePart") then
		const part = instance :: BasePart
		return {
			contains = function(point: Vector3): boolean
				return in_part(part, point)
			end,
			destroy = function() end,
		}
	end

	const parts: { [BasePart]: true } = {}
	const function add(instance: Instance)
		if instance:IsA("BasePart") then
			parts[instance] = true
		end
	end

	for _, descendant in instance:GetDescendants() do
		add(descendant)
	end

	const added = instance.DescendantAdded:Connect(add)
	const removing = instance.DescendantRemoving:Connect(function(instance: Instance)
		parts[instance :: BasePart] = nil
	end)

	return {
		contains = function(point: Vector3): boolean
			for part in parts do
				if in_part(part, point) then
					return true
				end
			end

			return false
		end,
		destroy = function()
			added:Disconnect()
			removing:Disconnect()
		end,
	}
end

return area

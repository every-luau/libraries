--!strict

const Lync = require(script.Parent.Parent.Lync)

export type Datatype = {
	lower: (value: any) -> any,
	lift: (plain: any) -> any,
	codec: (() -> any)?,
	fallback: (() -> any)?,
}

const MAX_KEYPOINTS = 20
const MAX_FONT_FAMILY = 200
const INT16 = 32768

const AXES = { "X", "Y", "Z" }
const FACES = { "Top", "Bottom", "Left", "Right", "Back", "Front" }

const function int16(): any
	return Lync.int(-INT16, INT16 - 1)
end

const function floats(names: { string }): any
	const fields = {}
	for _, name in names do
		fields[name] = Lync.f32()
	end

	return Lync.struct(fields)
end

const function flags(names: { string }): (value: any) -> any
	return function(value)
		const plain = {}
		for _, name in names do
			plain[name] = value[name]
		end

		return plain
	end
end

const function items(names: { string }, plain: any, enum: any): { any }
	const chosen = {}
	for _, name in names do
		if plain[name] then
			table.insert(chosen, enum[name])
		end
	end

	return chosen
end

const datatypes: { [string]: Datatype } = {
	EnumItem = {
		lower = function(value)
			return { enum = tostring(value.EnumType), value = value.Value }
		end,
		lift = function(plain: any)
			return (Enum :: any)[plain.enum]:FromValue(plain.value)
		end,
	},

	Vector2 = {
		lower = function(value)
			return { value.X, value.Y }
		end,
		lift = function(plain: any)
			return Vector2.new(plain[1], plain[2])
		end,
	},

	Vector3 = {
		lower = function(value)
			return { value.X, value.Y, value.Z }
		end,
		lift = function(plain: any)
			return Vector3.new(plain[1], plain[2], plain[3])
		end,
	},

	CFrame = {
		lower = function(value)
			return { value:GetComponents() }
		end,
		lift = function(plain: any)
			return (CFrame.new :: any)(table.unpack(plain, 1, 12))
		end,
	},

	Color3 = {
		lower = function(value)
			return { value.R, value.G, value.B }
		end,
		lift = function(plain: any)
			return Color3.new(plain[1], plain[2], plain[3])
		end,
	},

	UDim = {
		lower = function(value)
			return { scale = value.Scale, offset = value.Offset }
		end,
		lift = function(plain: any)
			return UDim.new(plain.scale, plain.offset)
		end,
		codec = function()
			return Lync.struct({ scale = Lync.f32(), offset = Lync.vli() })
		end,
		fallback = function()
			return UDim.new(0, 0)
		end,
	},

	UDim2 = {
		lower = function(value)
			return {
				x_scale = value.X.Scale,
				x_offset = value.X.Offset,
				y_scale = value.Y.Scale,
				y_offset = value.Y.Offset,
			}
		end,
		lift = function(plain: any)
			return UDim2.new(plain.x_scale, plain.x_offset, plain.y_scale, plain.y_offset)
		end,
		codec = function()
			return Lync.struct({
				x_scale = Lync.f32(),
				x_offset = Lync.vli(),
				y_scale = Lync.f32(),
				y_offset = Lync.vli(),
			})
		end,
		fallback = function()
			return UDim2.new(0, 0, 0, 0)
		end,
	},

	Rect = {
		lower = function(value)
			return { min_x = value.Min.X, min_y = value.Min.Y, max_x = value.Max.X, max_y = value.Max.Y }
		end,
		lift = function(plain: any)
			return Rect.new(plain.min_x, plain.min_y, plain.max_x, plain.max_y)
		end,
		codec = function()
			return floats({ "min_x", "min_y", "max_x", "max_y" })
		end,
		fallback = function()
			return Rect.new(0, 0, 0, 0)
		end,
	},

	Font = {
		lower = function(value)
			return { family = value.Family, weight = value.Weight.Value, style = value.Style.Value }
		end,
		lift = function(plain: any)
			const enums = Enum :: any
			return Font.new(
				plain.family,
				enums.FontWeight:FromValue(plain.weight),
				enums.FontStyle:FromValue(plain.style)
			)
		end,
		codec = function()
			return Lync.struct({ family = Lync.str(0, MAX_FONT_FAMILY), weight = Lync.vlq(), style = Lync.vlq() })
		end,
		fallback = function()
			return Font.new("rbxasset://fonts/families/SourceSansPro.json")
		end,
	},

	BrickColor = {
		lower = function(value)
			return value.Number
		end,
		lift = function(plain: any)
			return (BrickColor.new :: any)(plain)
		end,
		codec = function()
			return Lync.vlq()
		end,
		fallback = function()
			return BrickColor.new("Medium stone grey")
		end,
	},

	NumberRange = {
		lower = function(value)
			return { min = value.Min, max = value.Max }
		end,
		lift = function(plain: any)
			return NumberRange.new(plain.min, plain.max)
		end,
		codec = function()
			return floats({ "min", "max" })
		end,
		fallback = function()
			return NumberRange.new(0, 0)
		end,
	},

	NumberSequence = {
		lower = function(value)
			const plain = {}
			for index, keypoint in value.Keypoints do
				plain[index] = { time = keypoint.Time, value = keypoint.Value, envelope = keypoint.Envelope }
			end

			return plain
		end,
		lift = function(plain: any)
			const keypoints: { NumberSequenceKeypoint } = {}
			for index, keypoint in plain do
				keypoints[index] = NumberSequenceKeypoint.new(keypoint.time, keypoint.value, keypoint.envelope)
			end

			return NumberSequence.new(keypoints)
		end,
		codec = function()
			return Lync.array(floats({ "time", "value", "envelope" }), 2, MAX_KEYPOINTS)
		end,
		fallback = function()
			return NumberSequence.new(0)
		end,
	},

	ColorSequence = {
		lower = function(value)
			const plain = {}
			for index, keypoint in value.Keypoints do
				plain[index] = { time = keypoint.Time, color = keypoint.Value }
			end

			return plain
		end,
		lift = function(plain: any)
			const keypoints: { ColorSequenceKeypoint } = {}
			for index, keypoint in plain do
				keypoints[index] = ColorSequenceKeypoint.new(keypoint.time, keypoint.color)
			end

			return ColorSequence.new(keypoints)
		end,
		codec = function()
			return Lync.array(Lync.struct({ time = Lync.f32(), color = Lync.color3() }), 2, MAX_KEYPOINTS)
		end,
		fallback = function()
			return ColorSequence.new(Color3.new(0, 0, 0))
		end,
	},

	TweenInfo = {
		lower = function(value)
			return {
				time = value.Time,
				style = value.EasingStyle.Value,
				direction = value.EasingDirection.Value,
				repeats = value.RepeatCount,
				reverses = value.Reverses,
				delay = value.DelayTime,
			}
		end,
		lift = function(plain: any)
			const enums = Enum :: any
			return TweenInfo.new(
				plain.time,
				enums.EasingStyle:FromValue(plain.style),
				enums.EasingDirection:FromValue(plain.direction),
				plain.repeats,
				plain.reverses,
				plain.delay
			)
		end,
		codec = function()
			return Lync.struct({
				time = Lync.f32(),
				style = Lync.vlq(),
				direction = Lync.vlq(),
				repeats = Lync.vli(),
				reverses = Lync.bool(),
				delay = Lync.f32(),
			})
		end,
		fallback = function()
			return TweenInfo.new()
		end,
	},

	DateTime = {
		lower = function(value)
			return value.UnixTimestampMillis
		end,
		lift = function(plain: any)
			return DateTime.fromUnixTimestampMillis(plain)
		end,
		codec = function()
			return Lync.vli()
		end,
		fallback = function()
			return DateTime.fromUnixTimestampMillis(0)
		end,
	},

	Vector2int16 = {
		lower = function(value)
			return { x = value.X, y = value.Y }
		end,
		lift = function(plain: any)
			return Vector2int16.new(plain.x, plain.y)
		end,
		codec = function()
			return Lync.struct({ x = int16(), y = int16() })
		end,
		fallback = function()
			return Vector2int16.new(0, 0)
		end,
	},

	Vector3int16 = {
		lower = function(value)
			return { x = value.X, y = value.Y, z = value.Z }
		end,
		lift = function(plain: any)
			return Vector3int16.new(plain.x, plain.y, plain.z)
		end,
		codec = function()
			return Lync.struct({ x = int16(), y = int16(), z = int16() })
		end,
		fallback = function()
			return Vector3int16.new(0, 0, 0)
		end,
	},

	Ray = {
		lower = function(value)
			return { origin = value.Origin, direction = value.Direction }
		end,
		lift = function(plain: any)
			return Ray.new(plain.origin, plain.direction)
		end,
		codec = function()
			return Lync.struct({ origin = Lync.vec3(), direction = Lync.vec3() })
		end,
		fallback = function()
			return Ray.new(Vector3.zero, Vector3.zero)
		end,
	},

	Region3 = {
		lower = function(value)
			const center, half = value.CFrame.Position, value.Size / 2
			return { min = center - half, max = center + half }
		end,
		lift = function(plain: any)
			return Region3.new(plain.min, plain.max)
		end,
		codec = function()
			return Lync.struct({ min = Lync.vec3(), max = Lync.vec3() })
		end,
		fallback = function()
			return Region3.new(Vector3.zero, Vector3.zero)
		end,
	},

	Region3int16 = {
		lower = function(value)
			const min, max = value.Min, value.Max
			return { min_x = min.X, min_y = min.Y, min_z = min.Z, max_x = max.X, max_y = max.Y, max_z = max.Z }
		end,
		lift = function(plain: any)
			return Region3int16.new(
				Vector3int16.new(plain.min_x, plain.min_y, plain.min_z),
				Vector3int16.new(plain.max_x, plain.max_y, plain.max_z)
			)
		end,
		codec = function()
			return Lync.struct({
				min_x = int16(),
				min_y = int16(),
				min_z = int16(),
				max_x = int16(),
				max_y = int16(),
				max_z = int16(),
			})
		end,
		fallback = function()
			return Region3int16.new(Vector3int16.new(0, 0, 0), Vector3int16.new(0, 0, 0))
		end,
	},

	PhysicalProperties = {
		lower = function(value)
			return {
				density = value.Density,
				friction = value.Friction,
				elasticity = value.Elasticity,
				friction_weight = value.FrictionWeight,
				elasticity_weight = value.ElasticityWeight,
				absorption = value.AcousticAbsorption,
			}
		end,
		lift = function(plain: any)
			return (PhysicalProperties.new :: any)(
				plain.density,
				plain.friction,
				plain.elasticity,
				plain.friction_weight,
				plain.elasticity_weight,
				plain.absorption
			)
		end,
		codec = function()
			return floats({ "density", "friction", "elasticity", "friction_weight", "elasticity_weight", "absorption" })
		end,
		fallback = function()
			return PhysicalProperties.new(Enum.Material.Plastic)
		end,
	},

	Axes = {
		lower = flags(AXES),
		lift = function(plain: any)
			return (Axes.new :: any)(table.unpack(items(AXES, plain, Enum.Axis)))
		end,
		codec = function()
			return Lync.bitfield(AXES)
		end,
		fallback = function()
			return Axes.new()
		end,
	},

	Faces = {
		lower = flags(FACES),
		lift = function(plain: any)
			return (Faces.new :: any)(table.unpack(items(FACES, plain, Enum.NormalId)))
		end,
		codec = function()
			return Lync.bitfield(FACES)
		end,
		fallback = function()
			return Faces.new()
		end,
	},
}

return table.freeze(datatypes)

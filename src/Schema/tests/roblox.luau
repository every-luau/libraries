--!nonstrict
-- Points `script.Parent.Lync` at the stand-in in `tests/lync.luau`, since the
-- real Lync needs the Roblox engine that lest's native backend does not have,
-- and `script.Parent.Table` at the Table library next to this one.
--
-- it also makes the Roblox datatypes Schema takes apart and builds again: records
-- with the same constructors and properties, that `typeof` calls by their name.

local globals = _G :: any

local function named(kind, fields)
	fields.__kind = kind
	return fields
end

-- a constructor for a datatype whose properties are its arguments
local function datatype(kind, properties, defaults)
	return {
		new = function(...)
			local fields = {}
			for index, property in properties do
				local value = (select(index, ...))
				fields[property] = if value == nil and defaults then defaults[index] else value
			end
			return named(kind, fields)
		end,
	}
end

-- Enums

local function enum(name, items)
	local self = setmetatable({ __kind = "Enum", items = {} }, {
		__tostring = function()
			return name
		end,
	})
	for index, item_name in items do
		local item = named("EnumItem", { Name = item_name, Value = index * 10, EnumType = self })
		self[item_name] = item
		self.items[index] = item
	end
	function self:FromValue(value)
		for _, item in self.items do
			if item.Value == value then
				return item
			end
		end
		return nil
	end
	function self:GetEnumItems()
		return self.items
	end
	return self
end

globals.Enum = {
	Material = enum("Material", { "Plastic", "Wood" }),
	Axis = enum("Axis", { "X", "Y", "Z" }),
	NormalId = enum("NormalId", { "Top", "Bottom", "Left", "Right", "Back", "Front" }),
	FontWeight = enum("FontWeight", { "Regular", "Bold" }),
	FontStyle = enum("FontStyle", { "Normal", "Italic" }),
	EasingStyle = enum("EasingStyle", { "Linear", "Quad" }),
	EasingDirection = enum("EasingDirection", { "In", "Out" }),
}

-- Datatypes

local vector3 = {
	__add = function(a, b)
		return globals.Vector3.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
	end,
	__sub = function(a, b)
		return globals.Vector3.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
	end,
	__div = function(a, by)
		return globals.Vector3.new(a.X / by, a.Y / by, a.Z / by)
	end,
}
globals.Vector3 = {
	new = function(x, y, z)
		return setmetatable(named("Vector3", { X = x, Y = y, Z = z }), vector3)
	end,
}
globals.Vector3.zero = globals.Vector3.new(0, 0, 0)

globals.Vector2 = datatype("Vector2", { "X", "Y" })
globals.Color3 = datatype("Color3", { "R", "G", "B" })
globals.Color3.fromRGB = function(r, g, b)
	return globals.Color3.new(r / 255, g / 255, b / 255)
end
globals.CFrame = {
	new = function(...)
		local components = { ... }
		return named("CFrame", {
			components = components,
			GetComponents = function()
				return table.unpack(components)
			end,
		})
	end,
}

globals.UDim = datatype("UDim", { "Scale", "Offset" })
globals.UDim2 = {
	new = function(x_scale, x_offset, y_scale, y_offset)
		return named("UDim2", { X = globals.UDim.new(x_scale, x_offset), Y = globals.UDim.new(y_scale, y_offset) })
	end,
}
globals.Rect = {
	new = function(min_x, min_y, max_x, max_y)
		return named("Rect", { Min = globals.Vector2.new(min_x, min_y), Max = globals.Vector2.new(max_x, max_y) })
	end,
}
globals.Font = datatype(
	"Font",
	{ "Family", "Weight", "Style" },
	{ nil, globals.Enum.FontWeight.Regular, globals.Enum.FontStyle.Normal }
)
globals.BrickColor = {
	new = function(number)
		return named("BrickColor", { Number = if type(number) == "string" then 194 else number })
	end,
}
globals.NumberRange = datatype("NumberRange", { "Min", "Max" })
globals.NumberSequenceKeypoint = datatype("NumberSequenceKeypoint", { "Time", "Value", "Envelope" }, { nil, nil, 0 })
globals.NumberSequence = {
	new = function(value)
		local keypoint = globals.NumberSequenceKeypoint.new
		return named("NumberSequence", {
			Keypoints = if type(value) == "table" then value else { keypoint(0, value), keypoint(1, value) },
		})
	end,
}
globals.ColorSequenceKeypoint = datatype("ColorSequenceKeypoint", { "Time", "Value" })
globals.ColorSequence = {
	new = function(value)
		local keypoint = globals.ColorSequenceKeypoint.new
		return named("ColorSequence", {
			Keypoints = if value.__kind == "Color3" then { keypoint(0, value), keypoint(1, value) } else value,
		})
	end,
}
globals.TweenInfo = datatype(
	"TweenInfo",
	{ "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime" },
	{ 1, globals.Enum.EasingStyle.Quad, globals.Enum.EasingDirection.Out, 0, false, 0 }
)
globals.DateTime = {
	fromUnixTimestampMillis = function(millis)
		return named("DateTime", { UnixTimestampMillis = millis })
	end,
}
globals.Vector2int16 = datatype("Vector2int16", { "X", "Y" })
globals.Vector3int16 = datatype("Vector3int16", { "X", "Y", "Z" })
globals.Ray = datatype("Ray", { "Origin", "Direction" })
globals.Region3 = {
	new = function(min, max)
		return named("Region3", { CFrame = { Position = (min + max) / 2 }, Size = max - min })
	end,
}
globals.Region3int16 = datatype("Region3int16", { "Min", "Max" })
globals.PhysicalProperties = datatype(
	"PhysicalProperties",
	{ "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight", "AcousticAbsorption" }
)

local function flags(kind, names)
	return {
		new = function(...)
			local fields = {}
			for _, name in names do
				fields[name] = false
			end
			for _, item in { ... } do
				fields[item.Name] = true
			end
			return named(kind, fields)
		end,
	}
end
globals.Axes = flags("Axes", { "X", "Y", "Z" })
globals.Faces = flags("Faces", { "Top", "Bottom", "Left", "Right", "Back", "Front" })

-- Instances

local PARENTS = { Part = "BasePart", Player = "Instance" }
globals.Instance = {
	new = function(class)
		return named("Instance", {
			ClassName = class,
			IsA = function(_, wanted)
				return class == wanted or PARENTS[class] == wanted
			end,
		})
	end,
}

local builtin_typeof = typeof
globals.typeof = function(value)
	return if type(value) == "table" and rawget(value, "__kind") then value.__kind else builtin_typeof(value)
end

-- `script.Parent.Parent` is the same, for the modules of Schema that require Lync
-- one folder deeper
local parent = {
	Lync = "../tests/lync",
	Table = "../../Table/src",
} :: any
parent.Parent = parent
globals.script = { Parent = parent }

return globals

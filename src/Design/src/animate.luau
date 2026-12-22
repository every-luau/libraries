--!strict

const Stream = require(script.Parent.Parent.Stream)

const apply = require("./apply")

type Stream<T> = Stream.Stream<T>
type Void = Stream.Void

const REST = 0.001
const STEP = 1 / 120
const LONGEST = 1 / 30

--[ PACKING ]--

const function to_linear(channel: number): number
	return if channel <= 0.04045 then channel / 12.92 else ((channel + 0.055) / 1.055) ^ 2.4
end

const function to_srgb(channel: number): number
	return if channel <= 0.0031308 then channel * 12.92 else 1.055 * channel ^ (1 / 2.4) - 0.055
end

const function cbrt(value: number): number
	return math.sign(value) * math.abs(value) ^ (1 / 3)
end

const function to_oklab(color: Color3): { number }
	const r, g, b = to_linear(color.R), to_linear(color.G), to_linear(color.B)
	const l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
	const m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
	const s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)

	return {
		0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
		1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
		0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
	}
end

const function from_oklab(lab: { number }): Color3
	const l = (lab[1] + 0.3963377774 * lab[2] + 0.2158037573 * lab[3]) ^ 3
	const m = (lab[1] - 0.1055613458 * lab[2] - 0.0638541728 * lab[3]) ^ 3
	const s = (lab[1] - 0.0894841775 * lab[2] - 1.2914855480 * lab[3]) ^ 3

	const r = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
	const g = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
	const b = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s

	return Color3.new(
		math.clamp(to_srgb(math.max(r, 0)), 0, 1),
		math.clamp(to_srgb(math.max(g, 0)), 0, 1),
		math.clamp(to_srgb(math.max(b, 0)), 0, 1)
	)
end

type Packer = {
	pack: (value: any) -> { number },
	unpack: (numbers: { number }) -> any,
}

const PACKERS: { [string]: Packer } = {
	number = {
		pack = function(value: number)
			return { value }
		end,
		unpack = function(numbers)
			return numbers[1]
		end,
	},
	Vector2 = {
		pack = function(value: Vector2)
			return { value.X, value.Y }
		end,
		unpack = function(numbers)
			return Vector2.new(numbers[1], numbers[2])
		end,
	},
	Vector3 = {
		pack = function(value: Vector3)
			return { value.X, value.Y, value.Z }
		end,
		unpack = function(numbers)
			return Vector3.new(numbers[1], numbers[2], numbers[3])
		end,
	},
	UDim = {
		pack = function(value: UDim)
			return { value.Scale, value.Offset }
		end,
		unpack = function(numbers)
			return UDim.new(numbers[1], numbers[2])
		end,
	},
	UDim2 = {
		pack = function(value: UDim2)
			return { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
		end,
		unpack = function(numbers)
			return UDim2.new(numbers[1], numbers[2], numbers[3], numbers[4])
		end,
	},
	Color3 = {
		pack = to_oklab,
		unpack = from_oklab,
	},
	CFrame = {
		pack = function(value: CFrame)
			return { value:GetComponents() }
		end,
		unpack = function(numbers)
			return ((CFrame.new :: any)(table.unpack(numbers)) :: CFrame):Orthonormalize()
		end,
	},
	Rect = {
		pack = function(value: Rect)
			return { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
		end,
		unpack = function(numbers)
			return Rect.new(numbers[1], numbers[2], numbers[3], numbers[4])
		end,
	},
	NumberRange = {
		pack = function(value: NumberRange)
			return { value.Min, value.Max }
		end,
		unpack = function(numbers)
			return NumberRange.new(math.min(numbers[1], numbers[2]), math.max(numbers[1], numbers[2]))
		end,
	},
}

local heartbeat: Stream<number>? = nil

const function default_clock(): Stream<number>
	if not heartbeat then
		heartbeat = Stream.signal(game:GetService("RunService").Heartbeat)
	end

	return heartbeat :: Stream<number>
end

const function check(value: any, said: string, name: string, default: number): number
	if value == nil then
		return default
	elseif type(value) ~= "number" or value <= 0 or value ~= value or value == math.huge then
		error(`[Design] {said} needs a {name} above 0, got {tostring(value)}`, 0)
	end

	return value
end

type Model = {
	retarget: (position: { number }, target: { number }) -> (),
	step: (position: { number }, target: { number }, dt: number) -> boolean,
}

const function motion(goal: any, clock: Stream<number>?, said: string, model: Model): Stream<any>
	const source = apply.stream_of(goal)

	if clock ~= nil and not Stream.is(clock) then
		error(`[Design] {said} needs a stream of seconds as its clock, got a {typeof(clock)}`, 0)
	end

	local packer: Packer? = nil
	local kind: string? = nil
	local position: { number }? = nil
	local target: { number } = {}
	local moving = false

	const listeners: { [{ (any) -> () }]: true } = {}
	local count = 0

	local goal_connection: any = nil
	local ticking: any = nil

	const function emit_all()
		const value = (packer :: Packer).unpack(table.clone(position :: { number }))
		for entry in table.clone(listeners) do
			if listeners[entry] then
				entry[1](value)
			end
		end
	end

	const function stop_ticking()
		if ticking then
			ticking:disconnect()
			ticking = nil
		end
	end

	const function step(dt: number)
		if type(dt) ~= "number" or dt <= 0 or not position then
			return
		end

		if model.step(position :: { number }, target, math.min(dt, LONGEST)) then
			moving = false
			stop_ticking()
		end

		emit_all()
	end

	const function start_ticking()
		if moving and not ticking and count > 0 then
			ticking = (clock or default_clock()):listen(step)
		end
	end

	const function retarget(value: any)
		const value_kind = typeof(value)
		const found = PACKERS[value_kind]

		if not found then
			error(`[Design] {said} can't move a {value_kind}`, 0)
		elseif kind and kind ~= value_kind then
			error(`[Design] {said} moved from a {kind} to a {value_kind}`, 0)
		end

		kind = value_kind
		packer = found
		target = found.pack(value)

		if not position then
			const start = table.clone(target)
			position = start
			model.retarget(start, target)
			emit_all()

			return
		end

		model.retarget(position :: { number }, target)
		moving = true
		start_ticking()
	end

	return Stream.new(function(emit: (any) -> (), void: Void)
		count += 1

		if count == 1 then
			goal_connection = source:listen(retarget)
			start_ticking()
		end

		const entry = { emit }
		listeners[entry] = true
		void:add(function()
			listeners[entry] = nil
			count -= 1

			if count == 0 then
				stop_ticking()

				if goal_connection then
					goal_connection:disconnect()
					goal_connection = nil
				end
			end
		end)

		if position then
			emit((packer :: Packer).unpack(table.clone(position :: { number })))
		end
	end)
end

const function spring(goal: any, speed: number?, damping: number?, clock: Stream<number>?): Stream<any>
	const angular = check(speed, "Design.spring", "speed", 20)
	const ratio = check(damping, "Design.spring", "damping", 1)
	local velocity: { number } = {}

	return motion(goal, clock, "Design.spring", {
		retarget = function(position: { number })
			for index = 1, #position do
				velocity[index] = velocity[index] or 0
			end
		end,
		step = function(position: { number }, target: { number }, dt: number): boolean
			local left = dt
			while left > 0 do
				const h = math.min(STEP, left)
				left -= h

				for index, x in position do
					const v = velocity[index]
					const acceleration = angular * angular * (target[index] - x) - 2 * ratio * angular * v

					velocity[index] = v + acceleration * h
					position[index] = x + velocity[index] * h
				end
			end

			for index, x in position do
				if math.abs(x - target[index]) > REST or math.abs(velocity[index]) > REST then
					return false
				end
			end

			for index in position do
				position[index] = target[index]
				velocity[index] = 0
			end

			return true
		end,
	})
end

const function ease_out(alpha: number): number
	return 1 - (1 - alpha) ^ 3
end

const function tween(goal: any, info: TweenInfo | number | nil, clock: Stream<number>?): Stream<any>
	local duration: number
	local delay = 0
	local ease: (alpha: number) -> number = ease_out

	if typeof(info) == "TweenInfo" then
		const tween_info = info :: TweenInfo
		duration = tween_info.Time
		delay = tween_info.DelayTime

		const TweenService = game:GetService("TweenService")

		ease = function(alpha: number): number
			return TweenService:GetValue(alpha, tween_info.EasingStyle, tween_info.EasingDirection)
		end
	else
		duration = check(info, "Design.tween", "duration", 0.25)
	end

	local from: { number } = {}
	local elapsed = 0

	return motion(goal, clock, "Design.tween", {
		retarget = function(position: { number })
			from = table.clone(position)
			elapsed = -delay
		end,
		step = function(position: { number }, target: { number }, dt: number): boolean
			elapsed += dt

			if elapsed <= 0 then
				return false
			end

			const alpha = if duration <= 0 then 1 else math.min(elapsed / duration, 1)
			const eased = ease(alpha)

			for index in position do
				position[index] = from[index] + (target[index] - from[index]) * eased
			end

			if alpha >= 1 then
				for index in position do
					position[index] = target[index]
				end

				return true
			end

			return false
		end,
	})
end

return table.freeze({
	spring = spring,
	tween = tween,
})

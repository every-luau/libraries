--!strict

export type Settings = {
	position: Vector3,
	rotation: Vector3,
	frequency: number,
	fade_in: number,
	duration: number,
	fade_out: number,
	kick_position: Vector3,
	kick_rotation: Vector3,
}

export type Voice = {
	settings: Settings,
	seed: number,
	time: number,
	level: number,
	falling: number?,
	fall_from: number,
	fall_time: number,
}

const NOISE_GAIN = 1.6

const LINE = 17.37

const motion = {}

function motion.new(settings: Settings, seed: number): Voice
	return {
		settings = settings,
		seed = seed,
		time = 0,
		level = if settings.fade_in > 0 then 0 else 1,
		falling = nil,
		fall_from = 1,
		fall_time = settings.fade_out,
	}
end

function motion.release(voice: Voice, seconds: number)
	const falling = voice.falling
	if falling and voice.fall_time - falling <= seconds then
		return
	end

	voice.falling = 0
	voice.fall_from = voice.level
	voice.fall_time = seconds
end

function motion.step(voice: Voice, dt: number): boolean
	const settings = voice.settings
	voice.time += dt

	if voice.falling == nil then
		const left = voice.time - settings.fade_in - settings.duration
		if left < 0 then
			voice.level = if voice.time < settings.fade_in then voice.time / settings.fade_in else 1
			return true
		end

		voice.level = 1
		voice.fall_from = 1
		voice.fall_time = settings.fade_out
		voice.falling = left
	else
		voice.falling += dt
	end

	const falling = voice.falling :: number
	if falling >= voice.fall_time then
		voice.level = 0
		return false
	end

	voice.level = voice.fall_from * (1 - falling / voice.fall_time) ^ 2
	return true
end

const function sway(voice: Voice, axis: number): number
	const value = math.noise(voice.time * voice.settings.frequency, voice.seed + axis * LINE)
	return math.clamp(value * NOISE_GAIN, -1, 1)
end

function motion.sample(voice: Voice): (Vector3, Vector3)
	const settings = voice.settings
	const level = voice.level

	const position = settings.position
	const rotation = settings.rotation

	const moved = Vector3.new(
		position.X * sway(voice, 1),
		position.Y * sway(voice, 2),
		position.Z * sway(voice, 3)
	) + settings.kick_position

	const turned = Vector3.new(
		rotation.X * sway(voice, 4),
		rotation.Y * sway(voice, 5),
		rotation.Z * sway(voice, 6)
	) + settings.kick_rotation

	return moved * level, turned * level
end

function motion.limit(offset: Vector3, most: number): Vector3
	const length = vector.magnitude(offset :: any)
	if length < 1e-6 then
		return offset
	elseif most <= 0 then
		return Vector3.zero
	end

	return offset * (most * math.tanh(length / most) / length)
end

function motion.rolloff(distance: number, near: number, far: number): number
	if distance <= near then
		return 1
	elseif distance >= far then
		return 0
	end

	return (1 - (distance - near) / (far - near)) ^ 2
end

return motion

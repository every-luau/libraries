--!strict

export type Preset =
	"bump"
	| "hit"
	| "recoil"
	| "landing"
	| "explosion"
	| "rumble"
	| "earthquake"
	| "handheld"

return table.freeze({
	bump = {
		position = Vector3.new(0.1, 0.1, 0.1),
		rotation = Vector3.new(0.8, 0.8, 0.8),
		frequency = 9,
		fade_in = 0.03,
		fade_out = 0.3,
	},
	hit = {
		position = Vector3.new(0.2, 0.1, 0),
		rotation = Vector3.new(1.5, 1, 3),
		frequency = 14,
		fade_out = 0.35,
	},
	recoil = {
		rotation = Vector3.new(0.3, 0.5, 0.4),
		frequency = 20,
		fade_out = 0.2,
		kick_rotation = Vector3.new(1.6, 0, 0),
		kick_position = Vector3.new(0, 0, 0.15),
	},
	landing = {
		rotation = Vector3.new(0.4, 0.2, 0.4),
		frequency = 8,
		fade_in = 0.05,
		fade_out = 0.3,
		kick_position = Vector3.new(0, -0.5, 0),
		kick_rotation = Vector3.new(-1.2, 0, 0),
	},
	explosion = {
		position = Vector3.new(0.6, 0.6, 0.4),
		rotation = Vector3.new(4, 3, 4),
		frequency = 12,
		duration = 0.1,
		fade_out = 1.3,
		near = 15,
		far = 120,
	},
	rumble = {
		position = Vector3.new(0.05, 0.05, 0),
		rotation = Vector3.new(0.25, 0.15, 0.25),
		frequency = 18,
		fade_in = 0.3,
		duration = math.huge,
		fade_out = 0.5,
		near = 8,
		far = 50,
	},
	earthquake = {
		position = Vector3.new(0.5, 0.35, 0.5),
		rotation = Vector3.new(1.2, 1, 2),
		frequency = 5,
		fade_in = 1.5,
		duration = math.huge,
		fade_out = 3,
	},
	handheld = {
		position = Vector3.new(0.08, 0.08, 0.04),
		rotation = Vector3.new(0.7, 0.7, 0.35),
		frequency = 0.6,
		fade_in = 1,
		duration = math.huge,
		fade_out = 1,
	},
})

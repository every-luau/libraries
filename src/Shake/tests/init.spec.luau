--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
roblox.set_side("client")
local GuiService = roblox.service("GuiService", { ReducedMotionEnabled = false })
roblox.service("VRService", { VREnabled = false })

-- the render steps by priority, run by `frame`
local steps = {}
local RunService = game:GetService("RunService") :: any
RunService.BindToRenderStep = function(_, name, priority, callback)
	table.insert(steps, { name = name, priority = priority, callback = callback })
	table.sort(steps, function(a, b)
		return a.priority < b.priority
	end)
end
RunService.UnbindFromRenderStep = function(_, name)
	for index, step in steps do
		if step.name == name then
			table.remove(steps, index)
			break
		end
	end
end

local camera = roblox.new("Camera", { CFrame = CFrame.new(0, 10, 0) })
workspace.CurrentCamera = camera

local Shake = require("../src")
local motion = require("../src/motion")

-- one frame. `control` stands for the camera script of Roblox, between ours
local function frame(dt, control)
	local ran = false
	for _, step in table.clone(steps) do
		if step.priority > Enum.RenderPriority.Camera.Value and not ran then
			ran = true
			if control then
				control()
			end
		end
		step.callback(dt)
	end
end

local function finish()
	Shake.stop_all(0)
	frame(1 / 60)
	frame(1 / 60)
	camera.CFrame = CFrame.new(0, 10, 0)
	Shake.set_intensity(1)
	Shake.set_reduced_motion(0)
	Shake.set_limit(3, 15)
end

local function moved()
	return vector.magnitude(camera.CFrame.Position - vector.create(0, 10, 0))
end

local function turned()
	return vector.magnitude(camera.CFrame.LookVector - vector.create(0, 0, -1))
end

describe("Shake", function()
	it("shakes the camera, then puts it back exactly and lets go of the frames", function()
		local playback = Shake.new():set_position(1):set_rotation(3):set_fade_out(0.5):play()
		local ended = 0
		playback.ended:connect(function()
			ended += 1
		end)

		frame(0.05)
		expect(moved() > 0).toBe(true)
		expect(turned() > 0).toBe(true)
		for _ = 1, 10 do
			frame(0.05)
		end

		expect(playback:is_playing()).toBe(false)
		expect(ended).toBe(1)
		expect(camera.CFrame == CFrame.new(0, 10, 0)).toBe(true)
		expect(#steps).toBe(0)
	end)

	it("does not drift with a camera script that reads the last CFrame", function()
		local quake = Shake.preset("earthquake"):play()
		local most = 0 -- the noise goes through 0, so one frame alone may show nothing
		for _ = 1, 600 do
			frame(1 / 60, function()
				-- turns nothing, but starts from what the camera has
				camera.CFrame = camera.CFrame.Rotation + vector.create(0, 10, 0)
				expect(turned()).toBe(0)
			end)
			most = math.max(most, turned())
		end
		expect(most > 0).toBe(true)
		quake:stop(0)
		finish()
	end)

	it("keeps the move of something that set the camera in between", function()
		Shake.preset("earthquake"):play()
		frame(0.5)
		camera.CFrame = CFrame.new(50, 0, 0)
		Shake.stop_all(0)
		frame(0.1)
		expect(camera.CFrame == CFrame.new(50, 0, 0)).toBe(true)
		finish()
	end)

	it("gives the CFrame without the shake", function()
		Shake.preset("explosion"):play()
		frame(0.05)
		expect(camera.CFrame == CFrame.new(0, 10, 0)).toBe(false)
		expect(Shake.get_cframe() == CFrame.new(0, 10, 0)).toBe(true)
		finish()
		expect(Shake.get_cframe() == CFrame.new(0, 10, 0)).toBe(true)
	end)

	it("is weaker from afar, and gone past the rolloff", function()
		local kick = Shake.new():set_rotation(0):set_kick(Vector3.new(0, 0, 0), Vector3.new(0, 1, 0)):set_loop(true)
		kick:set_rolloff(10, 30)

		kick:play_at(Vector3.new(0, 10, 5))
		frame(0.1)
		local near = moved()
		finish()
		kick:play_at(Vector3.new(0, 10, 20))
		frame(0.1)
		local middle = moved()
		finish()
		kick:play_at(Vector3.new(0, 10, 40))
		frame(0.1)
		local far = moved()
		finish()

		expect(near > middle and middle > 0).toBe(true)
		expect(far).toBe(0)
	end)

	it("follows a part, and fades out once it is gone", function()
		local part = roblox.new("Part", { CFrame = CFrame.new(0, 10, 5), Parent = workspace })
		local playback = Shake.new():set_loop(true):set_fade_out(0.2):play_at(part)
		frame(1)
		expect(playback:is_playing()).toBe(true)
		part.Parent = nil
		frame(0.1)
		expect(playback:is_playing()).toBe(true)
		frame(0.3)
		expect(playback:is_playing()).toBe(false)
	end)

	it("follows the settings of the player", function()
		Shake.new():set_position(1):set_loop(true):play()
		Shake.set_intensity(0)
		frame(0.11)
		expect(moved()).toBe(0)
		Shake.set_intensity(1)
		frame(0.11)
		expect(moved() > 0).toBe(true)

		GuiService.ReducedMotionEnabled = true
		frame(0.11)
		expect(moved()).toBe(0)
		Shake.set_reduced_motion(0.5)
		frame(0.11)
		expect(moved() > 0).toBe(true)
		GuiService.ReducedMotionEnabled = false
		finish()
	end)

	it("keeps many shakes under the limit", function()
		Shake.set_limit(2, 10)
		for _ = 1, 50 do
			Shake.new():set_kick(Vector3.zero, Vector3.new(0, 3, 0)):set_loop(true):play()
		end
		frame(0.1)
		expect(moved() <= 2.0001 and moved() > 1.9).toBe(true)
		finish()
	end)

	it("changes a builder without changing what it built", function()
		local builder = Shake.new():set_rotation(0):set_kick(Vector3.zero, Vector3.new(0, 1, 0)):set_loop(true)
		local built = builder:build()
		builder:set_kick(Vector3.zero, Vector3.zero)
		expect(Shake.is(built)).toBe(true)
		built:play()
		frame(0.1)
		expect(moved() > 0).toBe(true)
		finish()
	end)

	it("plays every preset", function()
		for _, name in { "bump", "hit", "recoil", "landing", "explosion", "rumble", "earthquake", "handheld" } do
			local playback = Shake.preset(name):play()
			frame(0.05)
			expect(turned() > 0).toBe(true)
			playback:stop(0)
			finish()
		end
	end)

	it("throws on misuse", function()
		expect(roblox.throws(function()
			Shake.preset("boom")
		end)).toBe("[Shake] there is no preset named boom")
		expect(roblox.throws(function()
			Shake.new():set_rolloff(20, 10)
		end)).toBe("[Shake] set_rolloff needs far above near, got 20 and 10")
		expect(roblox.throws(function()
			Shake.new():play_at("bomb")
		end)).toBe("[Shake] play_at needs a Vector3, a part, an attachment or a model, got string")
		roblox.set_side("server")
		expect(roblox.throws(function()
			Shake.new():play()
		end)).toBe("[Shake] a shake plays on a client, the server has no camera")
		roblox.set_side("client")
	end)
end)

describe("motion", function()
	local settings = {
		position = Vector3.one,
		rotation = Vector3.one,
		frequency = 10,
		fade_in = 1,
		duration = 1,
		fade_out = 1,
		kick_position = Vector3.zero,
		kick_rotation = Vector3.zero,
	}

	it("rises, holds and falls", function()
		local voice = motion.new(settings, 0)
		motion.step(voice, 0.5)
		expect(voice.level).toBe(0.5)
		motion.step(voice, 1)
		expect(voice.level).toBe(1)
		motion.step(voice, 1)
		expect(voice.level).toBe(0.25)
		expect(motion.step(voice, 0.5)).toBe(false)
	end)

	it("ends at the same time whatever the frame rate", function()
		for _, dt in { 1 / 8, 1 / 64, 1 / 256 } do
			local voice, time = motion.new(settings, 0), 0
			while motion.step(voice, dt) do
				time += dt
			end
			expect(math.abs(time + dt - 3) < 1e-9).toBe(true)
		end
	end)

	it("stops from the level it has, and never later than it was going to", function()
		local voice = motion.new(settings, 0)
		motion.step(voice, 0.5)
		motion.release(voice, 2)
		motion.step(voice, 1)
		expect(voice.level).toBe(0.125)
		motion.release(voice, 5)
		expect(motion.step(voice, 1)).toBe(false)
	end)
end)

return nil

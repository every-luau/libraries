--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Audio = require("../src")

-- the message `callback` threw, without the position `error` puts in front
local function throws(callback: () -> ()): string?
	local ok, err = pcall(callback)
	if ok then
		return nil
	end
	local message = tostring(err)
	return string.match(message, "^[^\n]-:%d+: (.*)$") or message
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

-- the AudioPlayer of a playback
local function player_of(playback)
	return playback._player
end

-- the AudioPlayers playing `asset`
local function playing(asset: string): { any }
	local list = {}
	for _, player in roblox.alive("AudioPlayer") do
		if player.Asset == asset then
			table.insert(list, player)
		end
	end
	return list
end

describe("Audio.new", function()
	it("takes asset ids as strings or numbers", function()
		local sound = Audio.new(123):build()
		expect(Audio.is(sound)).toBe(true)
		expect(player_of(sound:play()).Asset).toBe("rbxassetid://123")
		expect(throws(function()
			Audio.new({})
		end)).toBe("Audio.new takes an asset id or a list of them, got an empty list")
		expect(throws(function()
			Audio.new(true :: any)
		end) ~= nil).toBe(true)
	end)

	it("checks its settings", function()
		expect(throws(function()
			Audio.new(1):set_volume(-1)
		end)).toBe("set_volume takes a value from 0 to 10, and a max not under it, got -1 and nil")
		expect(throws(function()
			Audio.new(1):set_speed(2, 1)
		end) ~= nil).toBe(true)
		expect(throws(function()
			Audio.new(1):set_group("master")
		end) ~= nil).toBe(true)
		expect(throws(function()
			Audio.new(1):set_rolloff(10, 5)
		end) ~= nil).toBe(true)

		local builder = Audio.new(1)
		builder:build()
		expect(throws(function()
			builder:set_volume(1)
		end)).toBe("set_volume comes before build, the sound is built already")
	end)

	it("plays on the client only", function()
		local sound = Audio.new(1):build()
		roblox.set_client(false)
		local message = throws(function()
			sound:play()
		end)
		roblox.set_client(true)
		expect(message).toBe("play plays on the client, call it from a LocalScript")
	end)
end)

describe("play", function()
	it("plays in 2D through the output, and ends with its asset", function()
		local sound = Audio.new(2):build()
		local playback = sound:play()
		local player = player_of(playback)
		local ended = 0
		playback.ended:connect(function()
			ended += 1
		end)

		expect(player._plays).toBe(1)
		expect(playback:is_playing()).toBe(true)
		expect(player:FindFirstChildOfClass("Wire").TargetInstance.ClassName).toBe("AudioDeviceOutput")

		roblox.finish(player)
		expect(playback:is_playing()).toBe(false)
		expect(ended).toBe(1)
		expect(player._destroyed).toBe(true)
	end)

	it("waits for its asset to load", function()
		roblox.set_auto_load(false)
		local playback = Audio.new(3):build():play()
		roblox.set_auto_load(true)
		local player = player_of(playback)
		expect(player._plays).toBe(0)

		roblox.load(player)
		expect(player._plays).toBe(1)
	end)

	it("gives up on an asset that does not load", function()
		roblox.set_auto_load(false)
		local playback = Audio.new(4):build():play()
		roblox.set_auto_load(true)
		local before = #roblox.warnings

		roblox.advance(11)
		expect(playback:is_playing()).toBe(false)
		expect(#roblox.warnings).toBe(before + 1)
	end)

	it("takes a speed at random in its range", function()
		local sound = Audio.new(5):set_speed(0.5, 0.6):build()
		for _ = 1, 20 do
			local speed = player_of(sound:play()).PlaybackSpeed
			expect(speed >= 0.5 and speed <= 0.6).toBe(true)
		end
	end)

	it("plays a list of assets in turn when looped, never the same twice", function()
		local sound = Audio.new({ 6, 7 }):set_loop(true):build()
		local playback = sound:play()
		local player = player_of(playback)
		local first = player.Asset
		expect(player.Looping).toBe(false)

		roblox.finish(player)
		expect(playback:is_playing()).toBe(true)
		expect(player.Asset ~= first).toBe(true)
		expect(player._plays).toBe(2)
		playback:stop()
	end)

	it("loops a single asset with the player", function()
		local player = player_of(Audio.new(8):set_loop(true):build():play())
		expect(player.Looping).toBe(true)
	end)
end)

describe("pitch", function()
	it("plays through a pitch shifter, with a pitch at random in its range", function()
		local sound = Audio.new(40):set_pitch(1.2, 1.4):build()
		local player = player_of(sound:play())
		local wire = nil
		for _, child in player:GetChildren() do
			if child.ClassName == "Wire" and child.SourceInstance == player then
				wire = child
			end
		end
		local shifter = player:FindFirstChildOfClass("AudioPitchShifter")

		expect(wire.SourceInstance).toBe(player)
		expect(wire.TargetInstance).toBe(shifter)
		expect(shifter.Pitch >= 1.2 and shifter.Pitch <= 1.4).toBe(true)
		expect(player.PlaybackSpeed).toBe(1)

		local targets = {}
		for _, child in player:GetChildren() do
			if child.ClassName == "Wire" and child.SourceInstance == shifter then
				table.insert(targets, child.TargetInstance.ClassName)
			end
		end
		expect(targets[1]).toBe("AudioDeviceOutput")
	end)

	it("plays from an emitter through a pitch shifter in 3D", function()
		local playback = Audio.new(41):set_pitch(0.5):build():play_at(Vector3.new(0, 0, 0))
		local emitter = player_of(playback).Parent
		local shifter = emitter:FindFirstChildOfClass("AudioPitchShifter")
		expect(shifter.Pitch).toBe(0.5)
	end)

	it("needs no shifter without a pitch", function()
		local player = player_of(Audio.new(42):build():play())
		expect(player:FindFirstChildOfClass("AudioPitchShifter")).toBe(nil)
	end)

	it("takes a pitch from 0.5 to 2", function()
		expect(throws(function()
			Audio.new(43):set_pitch(0)
		end)).toBe("set_pitch takes a value from 0.5 to 2, and a max not under it, got 0 and nil")
		expect(throws(function()
			Audio.new(43):set_pitch(1, 3)
		end) ~= nil).toBe(true)
	end)
end)

describe("one shot", function()
	it("plays from the builder without building", function()
		local builder = Audio.new(50):set_pitch(1.5):set_volume(0.5)
		local playback = builder:play()
		local player = player_of(playback)

		expect(player._plays).toBe(1)
		expect(near(player.Volume, 0.5)).toBe(true)
		expect(player:FindFirstChildOfClass("AudioPitchShifter").Pitch).toBe(1.5)

		-- the builder is still open, and plays the new settings
		builder:set_volume(1)
		expect(near(player_of(builder:play()).Volume, 1)).toBe(true)
		expect(near(player.Volume, 0.5)).toBe(true)
	end)

	it("plays once in 3D from the builder", function()
		local playback = Audio.new(51):set_speed(0.9, 1.1):play_at(Vector3.new(1, 2, 3))
		expect(player_of(playback).Parent.ClassName).toBe("AudioEmitter")
		roblox.finish(player_of(playback))
		expect(playback:is_playing()).toBe(false)
	end)

	it("points its errors at the caller", function()
		local ok, err = pcall(function()
			Audio.new(52):play_at("here" :: any)
		end)
		expect(ok).toBe(false)
		expect(string.find(tostring(err), "init.spec", 1, true) ~= nil).toBe(true)
	end)
end)

describe("settings", function()
	it("wires the effects in order, with their settings", function()
		local player = player_of(Audio.new(60)
			:set_reverb(2)
			:set_echo(0.3, 0.4)
			:set_pitch(1.5)
			:set_distortion(0.2)
			:set_equalizer(-80, 0, 5)
			:set_tremolo(4)
			:play())

		-- follow the wires from the player to the output
		local order = {}
		local source = player
		while true do
			local next_target = nil
			for _, child in player:GetChildren() do
				if child.ClassName == "Wire" and child.SourceInstance == source then
					next_target = child.TargetInstance
				end
			end
			table.insert(order, next_target.ClassName)
			if next_target.ClassName == "AudioDeviceOutput" then
				break
			end
			source = next_target
		end
		expect(table.concat(order, " ")).toBe(
			"AudioPitchShifter AudioDistortion AudioEqualizer AudioTremolo AudioEcho AudioReverb AudioDeviceOutput"
		)

		expect(player:FindFirstChildOfClass("AudioReverb").DecayTime).toBe(2)
		expect(player:FindFirstChildOfClass("AudioEcho").DelayTime).toBe(0.3)
		expect(player:FindFirstChildOfClass("AudioEcho").Feedback).toBe(0.4)
		expect(player:FindFirstChildOfClass("AudioEqualizer").LowGain).toBe(-80)
		expect(player:FindFirstChildOfClass("AudioTremolo").Depth).toBe(1)
	end)

	it("checks the ranges of the effects", function()
		expect(throws(function()
			Audio.new(61):set_echo(6, 0.5)
		end)).toBe("set_echo takes a delay from 0.001 to 5, got 6")
		expect(throws(function()
			Audio.new(61):set_reverb(0)
		end)).toBe("set_reverb takes a decay from 0.1 to 20, got 0")
		expect(throws(function()
			Audio.new(61):set_equalizer(0, 20, 0)
		end)).toBe("set_equalizer takes a mid gain from -80 to 10, got 20")
	end)

	it("plays a region of the asset, and loops a region of it", function()
		local player = player_of(Audio.new(62):set_region(2, 5):set_loop(true):set_loop_region(3, 4):play())
		expect(player.PlaybackRegion.Min).toBe(2)
		expect(player.PlaybackRegion.Max).toBe(5)
		expect(player.LoopRegion.Min).toBe(3)
		expect(player.Looping).toBe(true)

		local open_ended = player_of(Audio.new(63):set_region(1):play())
		expect(open_ended.PlaybackRegion.Max > 1000).toBe(true)
	end)

	it("waits its delay before playing, and stops at once while waiting", function()
		local playback = Audio.new(64):set_delay(1):play()
		local player = player_of(playback)
		expect(player._plays).toBe(0)
		expect(playback:is_playing()).toBe(true)
		roblox.advance(1)
		expect(player._plays).toBe(1)

		local waiting = Audio.new(65):set_delay(1):set_fade_out(5):play()
		waiting:stop()
		expect(waiting:is_playing()).toBe(false)
	end)

	it("fades in and out by default", function()
		local playback = Audio.new(66):set_fade_in(1):set_fade_out(1):play()
		local player = player_of(playback)
		expect(player.Volume).toBe(0)
		roblox.advance(1)
		expect(near(player.Volume, 1)).toBe(true)

		playback:stop()
		expect(playback:is_playing()).toBe(true)
		roblox.advance(1)
		expect(playback:is_playing()).toBe(false)
	end)

	it("stops the oldest play past the most at once", function()
		local sound = Audio.new(67):set_max_playing(2):build()
		local a, b = sound:play(), sound:play()
		local c = sound:play()
		expect(a:is_playing()).toBe(false)
		expect(b:is_playing()).toBe(true)
		expect(c:is_playing()).toBe(true)

		b:stop()
		local d = sound:play()
		expect(c:is_playing()).toBe(true)
		expect(d:is_playing()).toBe(true)
	end)

	it("takes a volume at random in its range, and caps it at 10", function()
		local sound = Audio.new(68):set_volume(0.2, 0.4):build()
		for _ = 1, 20 do
			local volume = player_of(sound:play()).Volume
			expect(volume >= 0.2 and volume <= 0.4).toBe(true)
		end

		local loud = player_of(Audio.new(69):set_group("loud"):set_volume(10):play())
		Audio.set_volume("loud", 3)
		expect(loud.Volume).toBe(10)
	end)
end)

describe("play_at", function()
	it("plays from a part through an emitter the listener hears", function()
		local part = roblox.part(Vector3.new(0, 0, 0), Vector3.new(1, 1, 1))
		local playback = Audio.new(10):set_rolloff(5, 50):build():play_at(part)
		local player = player_of(playback)
		local emitter = player.Parent

		expect(emitter.ClassName).toBe("AudioEmitter")
		expect(emitter.Parent).toBe(part)
		expect(emitter:GetDistanceAttenuation()[50]).toBe(0)
		expect(emitter:GetDistanceAttenuation()[0]).toBe(1)

		local listener = roblox.camera:FindFirstChildOfClass("AudioListener")
		expect(listener ~= nil).toBe(true)
		expect(listener.AudioInteractionGroup).toBe(emitter.AudioInteractionGroup)
	end)

	it("ends when its part is destroyed", function()
		local part = roblox.part(Vector3.new(0, 0, 0), Vector3.new(1, 1, 1))
		local playback = Audio.new(11):build():play_at(part)
		part:Destroy()
		expect(playback:is_playing()).toBe(false)
	end)

	it("plays from a position with an attachment it removes after", function()
		local playback = Audio.new(12):build():play_at(Vector3.new(5, 0, 0))
		local attachment = player_of(playback).Parent.Parent
		expect(attachment.ClassName).toBe("Attachment")
		expect(attachment.Parent).toBe(workspace.Terrain)

		playback:stop()
		expect(attachment._destroyed).toBe(true)
	end)

	it("takes a part, an attachment or a position", function()
		expect(throws(function()
			Audio.new(13):build():play_at("here" :: any)
		end)).toBe("play_at takes a BasePart, an Attachment or a Vector3, got a string")
	end)
end)

describe("volume", function()
	it("multiplies the sound, its group and master", function()
		local playback = Audio.new(20):set_group("music"):set_volume(0.5):build():play()
		local player = player_of(playback)
		expect(near(player.Volume, 0.5)).toBe(true)

		Audio.set_volume("music", 0.5)
		expect(near(player.Volume, 0.25)).toBe(true)
		Audio.set_volume("master", 0.5)
		expect(near(player.Volume, 0.125)).toBe(true)
		expect(Audio.get_volume("music")).toBe(0.5)

		Audio.set_volume("music", 1)
		Audio.set_volume("master", 1)
		expect(near(player.Volume, 0.5)).toBe(true)
		playback:stop()
	end)

	it("fades in and out", function()
		local playback = Audio.new(21):build():play(1)
		local player = player_of(playback)
		expect(player.Volume).toBe(0)

		roblox.advance(0.5)
		expect(near(player.Volume, 0.5)).toBe(true)
		roblox.advance(0.5)
		expect(near(player.Volume, 1)).toBe(true)

		playback:stop(2)
		roblox.advance(1)
		expect(near(player.Volume, 0.5)).toBe(true)
		expect(playback:is_playing()).toBe(true)
		roblox.advance(1)
		expect(playback:is_playing()).toBe(false)
	end)

	it("checks its arguments", function()
		expect(throws(function()
			Audio.set_volume("music", -1)
		end)).toBe("Audio.set_volume takes a volume of 0 or more, got -1")
	end)
end)

describe("zone", function()
	it("plays while the player is in its part, and fades out after", function()
		local part = roblox.part(Vector3.new(100, 0, 0), Vector3.new(10, 10, 10))
		local sound = Audio.new(30):set_group("zone1"):set_loop(true):build()
		roblox.stand(Vector3.new(0, 0, 0))
		local zone = Audio.zone(part):set_sound(sound):set_fade(1):build()

		expect(zone:is_inside()).toBe(false)
		expect(#playing("rbxassetid://30")).toBe(0)

		roblox.stand(Vector3.new(102, 0, 0))
		roblox.advance(0.2)
		expect(zone:is_inside()).toBe(true)
		expect(zone:is_playing()).toBe(true)
		expect(#playing("rbxassetid://30")).toBe(1)

		roblox.stand(Vector3.new(0, 0, 0))
		roblox.advance(0.2)
		expect(zone:is_playing()).toBe(false)
		roblox.advance(1.1)
		expect(#playing("rbxassetid://30")).toBe(0)
		zone:destroy()
	end)

	it("plays the highest priority of a group, and the one under it after", function()
		local town = roblox.part(Vector3.new(0, 0, 0), Vector3.new(100, 100, 100))
		local house = roblox.part(Vector3.new(10, 0, 0), Vector3.new(4, 4, 4))
		local town_sound = Audio.new(31):set_group("zone2"):set_loop(true):build()
		local house_sound = Audio.new(32):set_group("zone2"):set_loop(true):build()
		roblox.stand(Vector3.new(0, 0, 0))

		local town_zone = Audio.zone(town):set_sound(town_sound):set_fade(0):build()
		local house_zone = Audio.zone(house):set_sound(house_sound):set_priority(1):set_fade(0):build()
		expect(town_zone:is_playing()).toBe(true)

		roblox.stand(Vector3.new(10, 0, 0))
		roblox.advance(0.2)
		expect(house_zone:is_playing()).toBe(true)
		expect(town_zone:is_playing()).toBe(false)
		expect(town_zone:is_inside()).toBe(true)
		expect(#playing("rbxassetid://31")).toBe(0)

		house_zone:destroy()
		expect(town_zone:is_playing()).toBe(true)
		town_zone:destroy()
		expect(#playing("rbxassetid://31")).toBe(0)
	end)

	it("plays zones of different groups together", function()
		local music = Audio.zone():set_sound(Audio.new(33):set_group("zone3a"):set_loop(true):build()):build()
		local wind = Audio.zone():set_sound(Audio.new(34):set_group("zone3b"):set_loop(true):build()):build()
		expect(music:is_playing()).toBe(true)
		expect(wind:is_playing()).toBe(true)
		music:destroy()
		wind:destroy()
	end)

	it("knows a ball and a model of parts", function()
		local ball = roblox.part(Vector3.new(0, 0, 0), Vector3.new(10, 10, 10), roblox.Enum.PartType.Ball)
		roblox.stand(Vector3.new(4, 4, 0)) -- in its box, out of the ball
		local ball_zone = Audio.zone(ball):set_sound(Audio.new(35):set_group("zone4"):build()):build()
		expect(ball_zone:is_inside()).toBe(false)
		ball_zone:destroy()

		local model = roblox.new("Model")
		model.Parent = workspace
		local model_zone = Audio.zone(model):set_sound(Audio.new(36):set_group("zone5"):build()):build()
		expect(model_zone:is_inside()).toBe(false)

		local piece = roblox.part(Vector3.new(4, 4, 0), Vector3.new(2, 2, 2))
		piece.Parent = model
		roblox.advance(0.2)
		expect(model_zone:is_inside()).toBe(true)
		model_zone:destroy()
	end)

	it("takes anything with contains_point, like a Region", function()
		local inside = false
		local region = {
			contains_point = function(_, _point)
				return inside
			end,
		}
		local zone = Audio.zone(region):set_sound(Audio.new(37):set_group("zone6"):build()):build()
		local entered = 0
		zone.entered:connect(function()
			entered += 1
		end)

		inside = true
		roblox.advance(0.2)
		expect(entered).toBe(1)
		zone:destroy()
	end)

	it("needs a sound", function()
		expect(throws(function()
			Audio.zone():build()
		end)).toBe("build needs a sound, give it one with set_sound")
		expect(throws(function()
			Audio.zone("here" :: any)
		end) ~= nil).toBe(true)
	end)
end)

return nil

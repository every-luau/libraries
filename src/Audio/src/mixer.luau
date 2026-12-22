--!strict

const RunService = game:GetService("RunService")

export type Voice = {
	volume: number,
	group: string,
	fade: number,
	target: number,
	remaining: number,
	apply: (volume: number) -> (),
	faded: (() -> ())?,
}

const volumes: { [string]: number } = {}
const voices: { [Voice]: true } = {}
const fading: { [Voice]: true } = {}

local heartbeat: RBXScriptConnection? = nil

const function volume_of(group: string): number
	return volumes[group] or 1
end

const function apply(voice: Voice)
	voice.apply(math.min(voice.volume * volume_of(voice.group) * volume_of("master") * voice.fade, 10))
end

const function step(delta: number)
	for voice in fading do
		local fade = voice.fade

		if delta >= voice.remaining - 1e-6 then
			fade = voice.target
		else
			fade += (voice.target - fade) * delta / voice.remaining
		end

		voice.remaining -= delta
		voice.fade = fade
		apply(voice)

		if fade == voice.target then
			fading[voice] = nil
			const faded = voice.faded

			if faded and fade == 0 then
				voice.faded = nil
				faded()
			end
		end
	end

	if next(fading) == nil and heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

const mixer = {}

function mixer.get_volume(group: string): number
	return volume_of(group)
end

function mixer.set_volume(group: string, volume: number)
	volumes[group] = volume
	for voice in voices do
		if voice.group == group or group == "master" then
			apply(voice)
		end
	end
end

function mixer.add(voice: Voice)
	voices[voice] = true
	apply(voice)
end

function mixer.remove(voice: Voice)
	voices[voice] = nil
	fading[voice] = nil
end

function mixer.fade(voice: Voice, target: number, seconds: number, faded: (() -> ())?)
	voice.faded = faded

	if seconds <= 0 or voice.fade == target then
		voice.fade = target
		fading[voice] = nil
		apply(voice)

		if faded and target == 0 then
			voice.faded = nil
			faded()
		end

		return
	end

	voice.target = target
	voice.remaining = seconds
	fading[voice] = true

	if heartbeat == nil then
		heartbeat = RunService.Heartbeat:Connect(step)
	end
end

return mixer

--!strict

const RunService = game:GetService("RunService")
const SoundService = game:GetService("SoundService")

const effects = require("./effects")

const GROUP = "EveryAudio"

local folder: Folder? = nil
local output: AudioDeviceOutput? = nil
local listener: AudioListener? = nil

const function wire(source: Instance, target: Instance, parent: Instance): Wire
	const link = Instance.new("Wire")
	link.SourceInstance = source
	link.TargetInstance = target
	link.Parent = parent

	return link
end

const function follow_camera()
	const camera = workspace.CurrentCamera
	if listener and camera then
		listener.Parent = camera
	end
end

const function setup(): (Folder, AudioDeviceOutput)
	if folder and output then
		return folder, output
	end

	if not RunService:IsClient() then
		error("Audio plays on the client, call it from a LocalScript", 4)
	end

	const made = Instance.new("Folder")
	made.Name = "EveryAudio"
	made.Parent = SoundService

	const device = Instance.new("AudioDeviceOutput")
	device.Parent = made

	const ear = Instance.new("AudioListener")
	ear.AudioInteractionGroup = GROUP
	wire(ear, device, ear)

	folder, output, listener = made, device, ear
	follow_camera()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(follow_camera)

	return made, device
end

const graph = {}

const function connect(player: AudioPlayer, target: Instance, parent: Instance, chain: { effects.Effect }): { [string]: Instance }
	const made: { [string]: Instance } = {}
	local source: Instance = player

	for _, effect in chain do
		const instance = Instance.new(effect.class :: any)
		for property, value in effect.properties do
			(instance :: any)[property] = value
		end

		instance.Parent = parent
		wire(source, instance, parent)

		made[effect.class] = instance
		source = instance
	end

	wire(source, target, parent)
	return made
end

function graph.flat(chain: { effects.Effect }): (AudioPlayer, { [string]: Instance }, { Instance })
	const parent, device = setup()
	const player = Instance.new("AudioPlayer")
	const made = connect(player, device, player, chain)

	player.Parent = parent

	return player, made, { player }
end

function graph.spatial(
	where: any,
	curve: { [number]: number }?,
	chain: { effects.Effect }
): (AudioPlayer, { [string]: Instance }, { Instance })
	setup()
	const owned: { Instance } = {}

	local anchor: Instance

	if typeof(where) == "Vector3" then
		const attachment = Instance.new("Attachment")
		attachment.Position = where
		attachment.Parent = workspace.Terrain

		anchor = attachment
		table.insert(owned, attachment)
	else
		anchor = where
	end

	const emitter = Instance.new("AudioEmitter")
	emitter.AudioInteractionGroup = GROUP

	if curve then
		emitter:SetDistanceAttenuation(curve)
	end

	const player = Instance.new("AudioPlayer")
	player.Parent = emitter
	const made = connect(player, emitter, emitter, chain)

	emitter.Parent = anchor
	table.insert(owned, emitter)

	return player, made, owned
end

function graph.listener(): AudioListener?
	return listener
end

graph.GROUP = GROUP

return graph

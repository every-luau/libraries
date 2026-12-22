--!strict

export type Effect = {
	class: string,
	properties: { [string]: any },
}

const ORDER = {
	"AudioPitchShifter",
	"AudioDistortion",
	"AudioEqualizer",
	"AudioChorus",
	"AudioFlanger",
	"AudioTremolo",
	"AudioEcho",
	"AudioReverb",
}

const effects = {}

function effects.chain(set: { [string]: { [string]: any } }): { Effect }
	const chain: { Effect } = {}
	for _, class in ORDER do
		const properties = set[class]
		if properties then
			table.insert(chain, { class = class, properties = properties })
		end
	end

	return chain
end

function effects.check(value: any, min: number, max: number, said: string, name: string)
	if type(value) ~= "number" or value ~= value or value < min or value > max then
		error(`{said} takes a {name} from {min} to {max}, got {tostring(value)}`, 3)
	end
end

return effects

--!strict
--[=[
	@class Audio
	@client

	Audio plays sounds in 2D or 3D with the audio objects of Roblox, with volume groups, fades and zones

	play a sound once straight from [Audio.new] with [Builder:play], or build
	it and play it as many times as needed: in 2D with [AudioClip:play], or from a
	part or a position with [AudioClip:play_at]. each play can take a pitch and a
	speed at random in a range, so a sound played often does not repeat.
	each sound is in a group, like `"music"` or `"sfx"`, whose volume
	[Audio.set_volume] sets for the whole game. a zone plays a sound while the
	local player is in a place, and fades between places

	```lua
	local Audio = require(path.to.Audio)

	-- once, without building
	Audio.new(123):set_pitch(1.5):set_volume(0.5):play()

	-- built once, played again and again
	local Click = Audio.new("rbxassetid://123"):set_group("ui"):build()
	local Step = Audio.new({ 456, 789 }):set_pitch(0.9, 1.1):set_rolloff(5, 60):build()

	Click:play()
	Step:play_at(character.LeftFoot)

	local TownMusic = Audio.new(111):set_group("music"):set_loop(true):build()
	Audio.zone(workspace.Zones.Town):set_sound(TownMusic):set_fade(2):build()

	Audio.set_volume("music", 0.5)
	```

	:::info
	Audio plays through AudioPlayer, AudioEmitter, AudioListener and
	AudioDeviceOutput, which Roblox recommends over Sound and SoundGroup. it
	makes its own listener on the camera, in an AudioInteractionGroup of its
	own, so 3D sounds play whatever `SoundService.DefaultListenerLocation` is
	:::
]=]

const mixer = require("@self/mixer")
const sound = require("@self/sound")
const types = require("@self/types")
const zone = require("@self/zone")

export type Where = types.Where
export type Area = types.Area
export type AudioPlayback = types.AudioPlayback
export type AudioClip = types.AudioClip
export type Builder = types.Builder
export type AudioZone = types.AudioZone
export type ZoneBuilder = types.ZoneBuilder

--[=[
	@within Audio
	@type Where BasePart | Attachment | Vector3

	where [AudioClip:play_at] plays a sound from
]=]

--[=[
	@within Audio
	@type Area BasePart | Model | Folder | { contains_point: (self, point: Vector3) -> boolean }

	the place of a zone: a part, with its shape (block, ball or cylinder), the
	parts of a model or a folder, kept up to date as parts come and go, or
	anything with a `contains_point` method, like a `Region`
]=]

--[=[
	@within Audio
	@function new
	@param assets string | number | { string | number } -- `"rbxassetid://123"`, `123`, or a list of them
	@return Builder
	@error "Audio.new takes an asset id or a list of them" -- an asset is not one

	returns a builder for a sound. with a list of assets, each play takes one
	at random, never the one played last

	```lua
	local Hit = Audio.new({ 101, 102, 103 })
		:set_volume(0.8)
		:set_speed(0.95, 1.05)
		:build()
	```
]=]
const function new(assets: string | number | { string | number }): Builder
	return sound.new(assets)
end

--[=[
	@within Audio
	@function zone
	@param area Area? -- nothing for a zone everywhere
	@return ZoneBuilder
	@error "Audio.zone takes" -- the area is not one

	returns a builder for a zone that plays its sound while the local player
	is in `area`. in each group, only the zone with the highest priority
	plays, and changing zones fades from one sound to the other. a zone with no
	area is everywhere, for what plays outside the others

	```lua
	local Wind = Audio.new(201):set_group("ambience"):set_loop(true):build()
	local Cave = Audio.new(202):set_group("ambience"):set_loop(true):build()

	Audio.zone():set_sound(Wind):build() -- everywhere
	Audio.zone(workspace.Zones.Cave):set_sound(Cave):set_priority(1):set_fade(3):build()
	```
]=]
const function new_zone(area: Area?): ZoneBuilder
	return zone.new(area)
end

--[=[
	@within Audio
	@function set_volume
	@param group string -- a group, or `"master"` for every sound
	@param volume number
	@error "set_volume takes" -- the group is not a name, or the volume is under 0

	sets the volume of every sound of `group`, playing or not, 1 by default.
	`"master"` multiplies every group

	```lua
	Audio.set_volume("music", settings.music_volume)
	Audio.set_volume("master", 0) -- mutes everything
	```
]=]
const function set_volume(group: string, volume: number)
	if type(group) ~= "string" or #group == 0 then
		error(`Audio.set_volume takes the name of a group, got {tostring(group)}`, 2)
	end

	if type(volume) ~= "number" or volume ~= volume or volume < 0 or volume == math.huge then
		error(`Audio.set_volume takes a volume of 0 or more, got {tostring(volume)}`, 2)
	end

	mixer.set_volume(group, volume)
end

--[=[
	@within Audio
	@function get_volume
	@param group string -- a group, or `"master"`
	@return number

	returns the volume of `group`, 1 unless [Audio.set_volume] changed it
]=]
const function get_volume(group: string): number
	return mixer.get_volume(group)
end

--[=[
	@within Audio
	@function is
	@param value any
	@return boolean

	returns whether `value` is a sound built with [Audio.new]
]=]
const function is(value: any): boolean
	return sound.is(value)
end

return table.freeze({
	new = new,
	zone = new_zone,
	set_volume = set_volume,
	get_volume = get_volume,
	is = is,
})

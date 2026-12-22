--!strict

const Signal = require(script.Parent.Parent.Signal)

export type Signal<T...> = Signal.Signal<T...>

export type Where = BasePart | Attachment | Vector3

export type Area = BasePart | Model | Folder | { contains_point: (self: any, point: Vector3) -> boolean }

export type AudioPlayback = {
	ended: Signal<()>,

	get_sound: (self: AudioPlayback) -> AudioClip,
	is_playing: (self: AudioPlayback) -> boolean,
	stop: (self: AudioPlayback, fade: number?) -> (),
}

export type AudioClip = {
	get_group: (self: AudioClip) -> string,
	play: (self: AudioClip, fade: number?) -> AudioPlayback,
	play_at: (self: AudioClip, where: Where, fade: number?) -> AudioPlayback,
}

export type Builder = {
	set_group: (self: Builder, group: string) -> Builder,
	set_volume: (self: Builder, min: number, max: number?) -> Builder,
	set_pitch: (self: Builder, min: number, max: number?) -> Builder,
	set_speed: (self: Builder, min: number, max: number?) -> Builder,
	set_loop: (self: Builder, loop: boolean) -> Builder,
	set_region: (self: Builder, start: number, finish: number?) -> Builder,
	set_loop_region: (self: Builder, start: number, finish: number) -> Builder,
	set_delay: (self: Builder, seconds: number) -> Builder,
	set_fade_in: (self: Builder, seconds: number) -> Builder,
	set_fade_out: (self: Builder, seconds: number) -> Builder,
	set_max_playing: (self: Builder, count: number) -> Builder,
	set_rolloff: (self: Builder, min: number, max: number) -> Builder,
	set_echo: (self: Builder, delay: number, feedback: number) -> Builder,
	set_reverb: (self: Builder, decay: number) -> Builder,
	set_distortion: (self: Builder, level: number) -> Builder,
	set_equalizer: (self: Builder, low: number, mid: number, high: number) -> Builder,
	set_tremolo: (self: Builder, frequency: number, depth: number?) -> Builder,
	set_chorus: (self: Builder, depth: number, rate: number) -> Builder,
	set_flanger: (self: Builder, depth: number, rate: number) -> Builder,
	build: (self: Builder) -> AudioClip,
	play: (self: Builder, fade: number?) -> AudioPlayback,
	play_at: (self: Builder, where: Where, fade: number?) -> AudioPlayback,
}

export type AudioZone = {
	entered: Signal<()>,
	left: Signal<()>,

	is_inside: (self: AudioZone) -> boolean,
	is_playing: (self: AudioZone) -> boolean,
	destroy: (self: AudioZone) -> (),
}

export type ZoneBuilder = {
	set_sound: (self: ZoneBuilder, sound: AudioClip) -> ZoneBuilder,
	set_priority: (self: ZoneBuilder, priority: number) -> ZoneBuilder,
	set_fade: (self: ZoneBuilder, seconds: number) -> ZoneBuilder,
	build: (self: ZoneBuilder) -> AudioZone,
}

return nil

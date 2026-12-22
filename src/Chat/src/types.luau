--!strict

const Future = require(script.Parent.Parent.Future)
const Gradient = require(script.Parent.Parent.Gradient)
const Person = require(script.Parent.Parent.Person)

export type Future<T...> = Future.Future<T...>
export type Person = Person.Person
export type Palette = Gradient.Palette

export type ArgKind = "string" | "text" | "number" | "integer" | "boolean" | "player"

export type ChatTag = {
	get_name: (self: ChatTag) -> string,
	give: (self: ChatTag, player: Person) -> (),
	take: (self: ChatTag, player: Person) -> (),
	has: (self: ChatTag, player: Person) -> boolean,
}

export type TagBuilder = {
	set_text: (self: TagBuilder, text: string) -> TagBuilder,
	set_color: (self: TagBuilder, color: Color3) -> TagBuilder,
	set_gradient: (self: TagBuilder, colors: ColorSequence | Palette | Color3, to: Color3?) -> TagBuilder,
	set_name_color: (self: TagBuilder, color: Color3) -> TagBuilder,
	set_text_color: (self: TagBuilder, color: Color3) -> TagBuilder,
	set_priority: (self: TagBuilder, priority: number) -> TagBuilder,
	set_rule: (self: TagBuilder, rule: (player: Player) -> boolean) -> TagBuilder,
	build: (self: TagBuilder) -> ChatTag,
}

export type ChatCommand = {
	get_name: (self: ChatCommand) -> string,
	destroy: (self: ChatCommand) -> (),
}

export type CommandBuilder = {
	set_aliases: (self: CommandBuilder, aliases: { string }) -> CommandBuilder,
	set_permission: (self: CommandBuilder, allowed: (player: Player) -> boolean) -> CommandBuilder,
	add_arg: (self: CommandBuilder, name: string, kind: ArgKind, optional: boolean?) -> CommandBuilder,
	set_callback: (self: CommandBuilder, callback: (player: Player, args: { [string]: any }) -> string?) -> CommandBuilder,
	build: (self: CommandBuilder) -> ChatCommand,
}

export type ChatChannel = {
	get_name: (self: ChatChannel) -> string,
	add: (self: ChatChannel, player: Person) -> Future<boolean>,
	remove: (self: ChatChannel, player: Person) -> (),
	has: (self: ChatChannel, player: Person) -> boolean,
	get_players: (self: ChatChannel) -> { Player },
	focus: (self: ChatChannel) -> boolean,
	destroy: (self: ChatChannel) -> (),
}

export type ChannelBuilder = {
	set_prefix: (self: ChannelBuilder, prefix: string) -> ChannelBuilder,
	set_color: (self: ChannelBuilder, color: Color3) -> ChannelBuilder,
	build: (self: ChannelBuilder) -> ChatChannel,
}

export type ChatMessage = {
	set_prefix: (self: ChatMessage, prefix: string) -> ChatMessage,
	set_color: (self: ChatMessage, color: Color3) -> ChatMessage,
	set_channel: (self: ChatMessage, channel: string | ChatChannel) -> ChatMessage,
	set_rich: (self: ChatMessage, rich: boolean) -> ChatMessage,
	show: (self: ChatMessage) -> (),
	send: (self: ChatMessage, players: (Person | { Person })?) -> (),
	send_global: (self: ChatMessage) -> (),
}

return nil

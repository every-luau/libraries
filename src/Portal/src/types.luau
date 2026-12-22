--!strict

const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)

export type Future<T...> = Future.Future<T...>

export type Person = Person.Person

export type People = Person | { Player } | { User } | { number } | { Person }

export type SchemaLike<T> = {
	read _T: T,
	check: (self: any, value: unknown) -> (boolean, string?),
}

export type Kind = "public" | "reserved" | "private"

export type Reason =
	"full"
	| "ended"
	| "not_found"
	| "refused"
	| "flooded"
	| "failed"
	| "timeout"
	| "left"
	| "busy"
	| "closed"
	| "offline"
	| "here"

export type Failure = {
	read player: Person,
	read reason: Reason,
	read message: string,
}

export type Result = {
	read sent: { Player },
	read failed: { Failure },
}

export type Server = {
	read id: string,
	read place_id: number,
	read players: number,
	read max_players: number,
	read place_version: number,
	read kind: Kind,
	read open: boolean,
	read info: any,
	read started: number,
	read is_local: boolean,
}

export type Arrival<T> = {
	read data: T,
	read place_id: number,
	read members: { number },
}

export type Draft = {
	set_schema: <T>(self: Draft, schema: SchemaLike<T>) -> Builder<T>,
	set_attempts: (self: Draft, attempts: number) -> Draft,
	set_private_server: (self: Draft, mode: "keep" | "leave") -> Draft,
	build: (self: Draft) -> Portal<any>,
}

export type Builder<T> = {
	set_attempts: (self: Builder<T>, attempts: number) -> Builder<T>,
	set_private_server: (self: Builder<T>, mode: "keep" | "leave") -> Builder<T>,
	build: (self: Builder<T>) -> Portal<T>,
}

export type Portal<T> = {
	get_place_id: (self: Portal<T>) -> number,
	send: (self: Portal<T>, players: People, data: T?) -> Future<Result>,
	send_to: (self: Portal<T>, server: Server | string, players: People, data: T?) -> Future<Result>,
	reserve: (self: Portal<T>, id: string?) -> ReservedPortal<T>,
	get_servers: (self: Portal<T>) -> Future<{ Server }>,
	find_server: (self: Portal<T>, slots: number?, filter: ((server: Server) -> boolean)?) -> Future<Server?>,
	get_arrival: (self: Portal<T>, player: Player) -> (Arrival<T>?, string?),
}

export type ReservedPortal<T> = {
	get_id: (self: ReservedPortal<T>) -> string,
	send: (self: ReservedPortal<T>, players: People, data: T?) -> Future<Result>,
	get_server: (self: ReservedPortal<T>) -> Future<Server?>,
}

return nil

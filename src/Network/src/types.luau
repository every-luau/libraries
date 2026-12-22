--!strict

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Lync = require(script.Parent.Parent.Lync)
const Person = require(script.Parent.Parent.Person)
const Schema = require(script.Parent.Parent.Schema)

export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type Group = Lync.Group
export type Person = Person.Person
export type Schema<T> = Schema.Schema<T>
export type Recipient = Person | { Person } | Group

export type EventDraft<T> = {
	timestamped: (self: EventDraft<T>) -> EventDraft<T>,
	client: (self: EventDraft<T>) -> ClientEvent<T>,
	server: (self: EventDraft<T>) -> ServerEvent<T>,
}

export type ClientEvent<T> = {
	fire: (self: ClientEvent<T>, value: T) -> (),
	connect: (self: ClientEvent<T>, callback: (player: Player, value: T, sent: number?) -> ()) -> Connection,
	set_predicate: (self: ClientEvent<T>, predicate: (player: Player, value: T) -> boolean) -> (),
	get_id: (self: ClientEvent<T>) -> string,
	get_schema: (self: ClientEvent<T>) -> Schema<T>,
}

export type ServerEvent<T> = {
	fire_client: (self: ServerEvent<T>, player: Recipient, value: T) -> (),
	fire_clients: (self: ServerEvent<T>, value: T) -> (),
	fire_clients_except: (self: ServerEvent<T>, except: Recipient, value: T) -> (),
	fire_clients_in_range: (self: ServerEvent<T>, position: Vector3, range: number, value: T) -> (),
	fire_clients_where: (self: ServerEvent<T>, predicate: (player: Player) -> boolean, value: T) -> (),
	connect: (self: ServerEvent<T>, callback: (value: T, sent: number?) -> ()) -> Connection,
	get_id: (self: ServerEvent<T>) -> string,
	get_schema: (self: ServerEvent<T>) -> Schema<T>,
}

export type QueryDraft<Q, R> = {
	set_timeout: (self: QueryDraft<Q, R>, seconds: number) -> QueryDraft<Q, R>,
	client: (self: QueryDraft<Q, R>) -> ClientQuery<Q, R>,
	server: (self: QueryDraft<Q, R>) -> ServerQuery<Q, R>,
}

export type ClientQuery<Q, R> = {
	call: (self: ClientQuery<Q, R>, request: Q) -> Future<R>,
	on_invoke: (self: ClientQuery<Q, R>, handler: (player: Player, request: Q) -> R) -> (),
	set_predicate: (self: ClientQuery<Q, R>, predicate: (player: Player, request: Q) -> boolean) -> (),
	get_id: (self: ClientQuery<Q, R>) -> string,
	get_schemas: (self: ClientQuery<Q, R>) -> (Schema<Q>, Schema<R>),
}

export type ServerQuery<Q, R> = {
	call_client: (self: ServerQuery<Q, R>, player: Person, request: Q) -> Future<R>,
	on_invoke: (self: ServerQuery<Q, R>, handler: (request: Q) -> R) -> (),
	get_id: (self: ServerQuery<Q, R>) -> string,
	get_schemas: (self: ServerQuery<Q, R>) -> (Schema<Q>, Schema<R>),
}

return nil

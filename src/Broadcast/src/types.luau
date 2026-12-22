--!strict

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Schema = require(script.Parent.Parent.Schema)

export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type Schema<T> = Schema.Schema<T>

export type Info = {
	read sent: number,
	read is_local: boolean,
}

export type Draft = {
	set_schema: <S>(self: Draft, schema: S) -> Builder<Schema.Infer<S>>,
}

export type Builder<T> = {
	set_echo: (self: Builder<T>, echo: boolean) -> Builder<T>,
	set_mock: (self: Builder<T>, mock: boolean) -> Builder<T>,
	build: (self: Builder<T>) -> Broadcast<T>,
}

export type Broadcast<T> = {
	get_name: (self: Broadcast<T>) -> string,
	get_schema: (self: Broadcast<T>) -> Schema<T>,
	is_subscribed: (self: Broadcast<T>) -> boolean,

	publish: (self: Broadcast<T>, message: T) -> Future<boolean, string?>,
	subscribe: (self: Broadcast<T>, callback: (message: T, info: Info) -> ()) -> Connection,
	once: (self: Broadcast<T>, callback: (message: T, info: Info) -> ()) -> Connection,
	wait: (self: Broadcast<T>) -> (T, Info),
}

return nil

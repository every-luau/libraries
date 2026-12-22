--!strict

const Atom = require(script.Parent.Parent.Atom)
const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)
const Schema = require(script.Parent.Parent.Schema)
const Signal = require(script.Parent.Parent.Signal)

export type Atom<T> = Atom.Atom<T>
export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>
export type Schema<T> = Schema.Schema<T>
export type Signal<T...> = Signal.Signal<T...>

export type Path = string | { any }
export type Key = Player | number | string
export type CommitState = "pending" | "saved" | "undone"
export type CloseReason = "left" | "removed" | "closed"
export type Reason = "refused" | "busy" | "newer" | "datastore" | "budget" | "closed" | "removed" | "applied"

export type Change = {
	kind: "set" | "update" | "increment" | "decrement" | "insert" | "remove" | "reset",
	path: { any },
	value: any,
	index: number?,
}

export type Metadata = {
	created: number,
	opens: number,
	version: number,
	user_ids: { number },
}

export type Commit = {
	undo: (self: Commit) -> boolean,
	get_name: (self: Commit) -> string?,
	get_id: (self: Commit) -> string,
	get_changes: (self: Commit) -> { Change },
	get_state: (self: Commit) -> CommitState,
}

export type Draft = {
	set_schema: <S>(self: Draft, schema: S) -> Builder<Schema.Infer<S>>,
}

export type Builder<T> = {
	set_players: (self: Builder<T>, players: boolean) -> Builder<T>,
	set_version: (self: Builder<T>, version: number) -> Builder<T>,
	add_migration: (self: Builder<T>, version: number, migrate: (data: any) -> ()) -> Builder<T>,
	set_private_keys: (self: Builder<T>, paths: { Path }) -> Builder<T>,
	set_shared_keys: (self: Builder<T>, paths: { Path }) -> Builder<T>,
	set_autosave: (self: Builder<T>, seconds: number) -> Builder<T>,
	set_ids_kept: (self: Builder<T>, count: number) -> Builder<T>,
	set_kick_message: (self: Builder<T>, message: (reason: Reason) -> string) -> Builder<T>,
	set_mock: (self: Builder<T>, mock: boolean) -> Builder<T>,
	build: (self: Builder<T>) -> Tome<T>,
}

export type Tome<T> = {
	failed: Signal<string, Reason, string>,

	get_name: (self: Tome<T>) -> string,
	get_scope: (self: Tome<T>) -> string?,
	get_schema: (self: Tome<T>) -> Schema<T>,

	open: (self: Tome<T>, key: Key) -> Future<ServerPage<T>>,
	observe: (self: Tome<T>, key: Key | (page: ServerPage<T>) -> any, callback: ((page: ServerPage<T>) -> any)?) -> Connection,

	view: (self: Tome<T>, key: Key) -> Future<T?>,
	edit: (self: Tome<T>, key: Key, callback: (page: ServerPage<T>) -> (), id: string?) -> Future<boolean, Reason?>,
	did_save: (self: Tome<T>, key: Key, id: string) -> Future<boolean>,
	remove: (self: Tome<T>, key: Key) -> Future<()>,
}

export type ServerPage<T> = {
	saved: Signal<{ Commit }>,
	closed: Signal<CloseReason>,

	get_value: (self: ServerPage<T>, path: Path) -> any,
	get_data: (self: ServerPage<T>) -> T,
	get_key: (self: ServerPage<T>) -> string,
	get_player: (self: ServerPage<T>) -> Player?,
	get_metadata: (self: ServerPage<T>) -> Metadata,
	is_open: (self: ServerPage<T>) -> boolean,

	set: (self: ServerPage<T>, path: Path, value: any) -> ServerPage<T>,
	update: (self: ServerPage<T>, path: Path, callback: (value: any) -> any) -> ServerPage<T>,
	increment: (self: ServerPage<T>, path: Path, amount: number) -> ServerPage<T>,
	decrement: (self: ServerPage<T>, path: Path, amount: number) -> ServerPage<T>,
	insert: (self: ServerPage<T>, path: Path, value: any, index: number?) -> ServerPage<T>,
	remove: (self: ServerPage<T>, path: Path, index_or_value: any) -> ServerPage<T>,
	reset: (self: ServerPage<T>, path: Path) -> ServerPage<T>,
	has_changes: (self: ServerPage<T>) -> boolean,
	discard: (self: ServerPage<T>) -> (),

	commit: (self: ServerPage<T>, name: string?, id: string?) -> (Commit?, Reason?),
	commits: (self: ServerPage<T>) -> { Commit },
	undo: (self: ServerPage<T>) -> boolean,

	save: (self: ServerPage<T>) -> Future<boolean>,
	close: (self: ServerPage<T>) -> Future<boolean>,
	close_after_save: (self: ServerPage<T>) -> ServerPage<T>,

	observe: (self: ServerPage<T>, path: Path, callback: (new: any, old: any?) -> ()) -> Connection,
	observe_data: (self: ServerPage<T>, callback: (new: T, old: T?) -> ()) -> Connection,
	observe_inserted: (self: ServerPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	observe_removed: (self: ServerPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	atom: (self: ServerPage<T>, path: Path) -> Atom<any>,

	replicate: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	add_players: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	remove_players: (self: ServerPage<T>, players: Player | { Player }) -> ServerPage<T>,
	unreplicate: (self: ServerPage<T>) -> ServerPage<T>,
	get_players: (self: ServerPage<T>) -> { Player },
	is_replicated_to: (self: ServerPage<T>, player: Player) -> boolean,
}

export type ClientPage<T> = {
	get_key: (self: ClientPage<T>) -> string,
	get_value: (self: ClientPage<T>, path: Path) -> any,
	get_data: (self: ClientPage<T>) -> T,
	observe: (self: ClientPage<T>, path: Path, callback: (new: any, old: any?) -> ()) -> Connection,
	observe_data: (self: ClientPage<T>, callback: (new: T, old: T?) -> ()) -> Connection,
	observe_inserted: (self: ClientPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	observe_removed: (self: ClientPage<T>, path: Path, callback: (value: any, index: number) -> ()) -> Connection,
	atom: (self: ClientPage<T>, path: Path) -> Atom<any>,
	is_destroyed: (self: ClientPage<T>) -> boolean,
}

return nil

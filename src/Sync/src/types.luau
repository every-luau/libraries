--!strict

const Connection = require(script.Parent.Parent.Connection)
const Future = require(script.Parent.Parent.Future)

export type Connection = Connection.Connection
export type Future<T...> = Future.Future<T...>

export type Path = string | { any }
export type ReplicationFilter = "Whitelist" | "Blacklist"

export type ServerBuilder<Data, Tags, Actions> = {
	set_data: (self: ServerBuilder<Data, Tags, Actions>, data: Data) -> ServerBuilder<Data, Tags, Actions>,
	set_parent: (self: ServerBuilder<Data, Tags, Actions>, parent: any) -> ServerBuilder<Data, Tags, Actions>,
	set_tags: (self: ServerBuilder<Data, Tags, Actions>, tags: Tags) -> ServerBuilder<Data, Tags, Actions>,
	set_players: (self: ServerBuilder<Data, Tags, Actions>, players: Player | { Player }) -> ServerBuilder<Data, Tags, Actions>,
	set_replication_filter: (self: ServerBuilder<Data, Tags, Actions>, filter: ReplicationFilter) -> ServerBuilder<Data, Tags, Actions>,
	set_shared_keys: (self: ServerBuilder<Data, Tags, Actions>, keys: { Path }) -> ServerBuilder<Data, Tags, Actions>,
	set_private_keys: (self: ServerBuilder<Data, Tags, Actions>, keys: { Path }) -> ServerBuilder<Data, Tags, Actions>,
	replicate_on_change: (self: ServerBuilder<Data, Tags, Actions>) -> ServerBuilder<Data, Tags, Actions>,
	build: (self: ServerBuilder<Data, Tags, Actions>) -> Server<Data, Tags, Actions>,
}

export type Server<Data, Tags, Actions> = {
	get_data: (self: Server<Data, Tags, Actions>) -> Data,
	get_value: (self: Server<Data, Tags, Actions>, path: Path?) -> any,
	get_debug_info: (self: Server<Data, Tags, Actions>) -> string,
	is_destroyed: (self: Server<Data, Tags, Actions>) -> boolean,
	get_tags: (self: Server<Data, Tags, Actions>) -> Tags,
	get_tag_value: (self: Server<Data, Tags, Actions>, name: string) -> any,
	get_players: (self: Server<Data, Tags, Actions>) -> { Player },
	is_player_replicated: (self: Server<Data, Tags, Actions>, player: Player) -> boolean,
	has_player_access: (self: Server<Data, Tags, Actions>, player: Player) -> boolean,
	get_shared_keys: (self: Server<Data, Tags, Actions>) -> { string },
	get_private_keys: (self: Server<Data, Tags, Actions>) -> { string },
	get_replication_filter: (self: Server<Data, Tags, Actions>) -> ReplicationFilter,

	set_data: (self: Server<Data, Tags, Actions>, data: Data) -> Server<Data, Tags, Actions>,
	set_value: (self: Server<Data, Tags, Actions>, path: Path, value: any) -> Server<Data, Tags, Actions>,
	set_values: (self: Server<Data, Tags, Actions>, path: Path?, values: { [any]: any }) -> Server<Data, Tags, Actions>,
	update_value: <T>(self: Server<Data, Tags, Actions>, path: Path, callback: (value: T) -> T) -> Server<Data, Tags, Actions>,
	increment_value: (self: Server<Data, Tags, Actions>, path: Path, amount: number, max: number?) -> Server<Data, Tags, Actions>,
	decrement_value: (self: Server<Data, Tags, Actions>, path: Path, amount: number, min: number?) -> Server<Data, Tags, Actions>,
	table_insert: (self: Server<Data, Tags, Actions>, path: Path?, value: any, index: number?) -> number,
	table_remove: (self: Server<Data, Tags, Actions>, path: Path?, index: number) -> any,
	add_shared_key: (self: Server<Data, Tags, Actions>, key: Path) -> Server<Data, Tags, Actions>,
	remove_shared_key: (self: Server<Data, Tags, Actions>, key: Path) -> Server<Data, Tags, Actions>,
	add_private_key: (self: Server<Data, Tags, Actions>, key: Path) -> Server<Data, Tags, Actions>,
	remove_private_key: (self: Server<Data, Tags, Actions>, key: Path) -> Server<Data, Tags, Actions>,
	set_replication_filter: (self: Server<Data, Tags, Actions>, filter: ReplicationFilter) -> Server<Data, Tags, Actions>,

	observe_data: (self: Server<Data, Tags, Actions>, callback: (new: Data, old: Data?) -> ()) -> Connection,
	observe_value: (self: Server<Data, Tags, Actions>, path: Path?, callback: (new: any, old: any) -> ()) -> Connection,
	observe_values: (self: Server<Data, Tags, Actions>, path: Path?, callback: (new: { [any]: any }, old: { [any]: any }?) -> ()) -> Connection,
	observe_table_inserted: (self: Server<Data, Tags, Actions>, path: Path?, callback: (index: number, value: any) -> ()) -> Connection,
	observe_table_removed: (self: Server<Data, Tags, Actions>, path: Path?, callback: (index: number, value: any) -> ()) -> Connection,
	observe_action: (self: Server<Data, Tags, Actions>, name: string, callback: (...any) -> ()) -> Connection,
	observe_client: (self: Server<Data, Tags, Actions>, callback: (player: Player, ...any) -> ()) -> Connection,
	perform_action: (self: Server<Data, Tags, Actions>, name: string, ...any) -> (),

	add_players: (self: Server<Data, Tags, Actions>, players: Player | { Player }) -> Server<Data, Tags, Actions>,
	remove_players: (self: Server<Data, Tags, Actions>, players: Player | { Player }) -> Server<Data, Tags, Actions>,

	fire_client: (self: Server<Data, Tags, Actions>, player: Player, ...any) -> Server<Data, Tags, Actions>,
	fire_clients: (self: Server<Data, Tags, Actions>, ...any) -> Server<Data, Tags, Actions>,
	fire_clients_except: (self: Server<Data, Tags, Actions>, except: Player | { Player }, ...any) -> Server<Data, Tags, Actions>,
	fire_clients_predicate: (self: Server<Data, Tags, Actions>, predicate: (player: Player) -> boolean, ...any) -> Server<Data, Tags, Actions>,
	fire_clients_in_range: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, ...any) -> Server<Data, Tags, Actions>,
	fire_clients_in_range_except: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, except: Player | { Player }, ...any) -> Server<Data, Tags, Actions>,
	fire_clients_in_range_predicate: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, predicate: (player: Player) -> boolean, ...any) -> Server<Data, Tags, Actions>,

	unstable_fire_client: (self: Server<Data, Tags, Actions>, player: Player, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients: (self: Server<Data, Tags, Actions>, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients_except: (self: Server<Data, Tags, Actions>, except: Player | { Player }, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients_predicate: (self: Server<Data, Tags, Actions>, predicate: (player: Player) -> boolean, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients_in_range: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients_in_range_except: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, except: Player | { Player }, ...any) -> Server<Data, Tags, Actions>,
	unstable_fire_clients_in_range_predicate: (self: Server<Data, Tags, Actions>, position: Vector3, range: number, predicate: (player: Player) -> boolean, ...any) -> Server<Data, Tags, Actions>,

	set_parent: (self: Server<Data, Tags, Actions>, parent: any) -> Server<Data, Tags, Actions>,
	attach_to: (self: Server<Data, Tags, Actions>, instance: Instance) -> Server<Data, Tags, Actions>,

	replicate: (self: Server<Data, Tags, Actions>) -> Server<Data, Tags, Actions>,
	stop_replicate: (self: Server<Data, Tags, Actions>) -> Server<Data, Tags, Actions>,
	destroy: (self: Server<Data, Tags, Actions>) -> (),
}

export type Client<Data, Tags, Actions> = {
	get_data: (self: Client<Data, Tags, Actions>) -> Data,
	get_value: (self: Client<Data, Tags, Actions>, path: Path?) -> any,
	get_debug_info: (self: Client<Data, Tags, Actions>) -> string,
	is_destroyed: (self: Client<Data, Tags, Actions>) -> boolean,
	get_tags: (self: Client<Data, Tags, Actions>) -> Tags,
	get_tag_value: (self: Client<Data, Tags, Actions>, name: string) -> any,
	get_children: (self: Client<Data, Tags, Actions>) -> { any },
	get_parent: (self: Client<Data, Tags, Actions>) -> Future<boolean, any>,
	get_child: (self: Client<Data, Tags, Actions>, name: string) -> Future<boolean, any>,

	observe_data: (self: Client<Data, Tags, Actions>, callback: (new: Data, old: Data?) -> ()) -> Connection,
	observe_value: (self: Client<Data, Tags, Actions>, path: Path?, callback: (new: any, old: any) -> ()) -> Connection,
	observe_values: (self: Client<Data, Tags, Actions>, path: Path?, callback: (new: { [any]: any }, old: { [any]: any }?) -> ()) -> Connection,
	observe_table_inserted: (self: Client<Data, Tags, Actions>, path: Path?, callback: (index: number, value: any) -> ()) -> Connection,
	observe_table_removed: (self: Client<Data, Tags, Actions>, path: Path?, callback: (index: number, value: any) -> ()) -> Connection,
	observe_action: (self: Client<Data, Tags, Actions>, name: string, callback: (...any) -> ()) -> Connection,
	observe_server: (self: Client<Data, Tags, Actions>, callback: (...any) -> ()) -> Connection,

	fire_server: (self: Client<Data, Tags, Actions>, ...any) -> (),
	unstable_fire_server: (self: Client<Data, Tags, Actions>, ...any) -> (),
}

return nil

--[=[
	@class AnalysticCurrency
	@server

	a currency logged to the Economy dashboard: what players gain and spend,
	with the balance they end on

	log a flow yourself once it is saved with [AnalysticCurrency:source] and
	[AnalysticCurrency:sink], or let [AnalysticCurrency:track] follow the currency
	in a Tome page: each commit that changes it waits for the save that writes it,
	and is dropped if it is undone first

	```lua
	local Coins = Analystic.currency("Coins"):set_fields({ "Map" })

	PlayerData:observe(function(page)
		return Coins:track(page, "coins")
	end)
	```
]=]

const Connection = require(script.Parent.Parent.Connection)

const core = require("./core")

export type Person = core.Person
export type Fields = core.Fields
export type Connection = Connection.Connection

--[=[
	@within AnalysticCurrency
	@type TransactionType "IAP" | "TimedReward" | "Onboarding" | "Shop" | "Gameplay" | "ContextualPurchase" | string

	what a flow is for. the dashboard shows the 20 most used, so prefer the ones
	Roblox names, which match its own charts

	| type | flow | for |
	| --- | --- | --- |
	| `IAP` | source | a developer product or a pass that gives the currency |
	| `TimedReward` | source | a daily login, an hourly chest |
	| `Onboarding` | source | a welcome bonus |
	| `Shop` | both | buying or selling in a shop |
	| `Gameplay` | both | a quest reward, a match payout, an ability cost |
	| `ContextualPurchase` | sink | a revive, a skipped timer |
]=]
export type TransactionType = string

export type Tag = {
	transaction_type: string,
	sku: string?,
	fields: Fields?,
}

export type Page = {
	saved: { connect: (self: any, callback: ({ any }) -> ()) -> any },
	closed: { connect: (self: any, callback: (...any) -> ()) -> any },
	get_value: (self: any, path: any) -> any,
	get_player: (self: any) -> Player?,
	commits: (self: any) -> { any },
	observe_data: (self: any, callback: (new: any, old: any) -> ()) -> any,
}

type Commit = {
	get_state: (self: any) -> string,
	get_name: (self: any) -> string?,
}

type Flow = {
	currency: AnalysticCurrency,
	commit: Commit?,
	amount: number,
	balance: number,
}

type Tracker = {
	page: Page,
	paths: { [AnalysticCurrency]: { string } },
	last: { [AnalysticCurrency]: number },
	pending: { Commit },
	seen: { [Commit]: true },
	flows: { Flow },
	tag: Tag?,
	connections: { any },
}

export type AnalysticCurrency = setmetatable<{
	_name: string,
	_fields: { string },
	_used: boolean,
	get_name: (self: AnalysticCurrency) -> string,
	set_fields: (self: AnalysticCurrency, names: { string }) -> AnalysticCurrency,
	source: (
		self: AnalysticCurrency,
		player: Person,
		amount: number,
		balance: number,
		transaction_type: TransactionType,
		sku: string?,
		fields: Fields?
	) -> (),
	sink: (
		self: AnalysticCurrency,
		player: Person,
		amount: number,
		balance: number,
		transaction_type: TransactionType,
		sku: string?,
		fields: Fields?
	) -> (),
	track: (self: AnalysticCurrency, page: Page, path: string | { string }) -> Connection,
}, { __index: AnalysticCurrency, __tostring: (self: AnalysticCurrency) -> string }>

const AnalysticCurrency = {}
AnalysticCurrency.__index = AnalysticCurrency

const DEFAULT_TYPE = "Gameplay"

const all_fields: { [string]: true } = {}

const commit_tags: { [any]: Tag } = setmetatable({}, { __mode = "k" }) :: any
const trackers: { [any]: Tracker } = setmetatable({}, { __mode = "k" }) :: any

const function split(path: string | { string }, said: string): { string }
	if type(path) == "string" and path ~= "" then
		return string.split(path, "/")
	elseif type(path) == "table" and #path > 0 then
		return table.clone(path)
	end

	error(`{said} needs a path like "coins" or "wallet/coins", got {typeof(path)}`, 3)
end

const function get(data: any, path: { string }): any
	local value = data
	for _, key in path do
		if type(value) ~= "table" then
			return nil
		end

		value = value[key]
	end

	return value
end

const function check_flow(amount: number, balance: number, transaction_type: string, sku: string?, said: string)
	if type(amount) ~= "number" or amount <= 0 or amount ~= amount then
		error(`{said} needs an amount above 0, got {amount}. a sink is positive too`, 3)
	end

	if type(balance) ~= "number" or balance ~= balance then
		error(`{said} needs the balance after the flow, a number, got {typeof(balance)}`, 3)
	end

	if type(transaction_type) ~= "string" or transaction_type == "" then
		error(`{said} needs a transaction type like "Shop" or "Gameplay", got {typeof(transaction_type)}`, 3)
	end

	if sku ~= nil and type(sku) ~= "string" then
		error(`{said} takes an item sku as a string, got {typeof(sku)}`, 3)
	end
end

const function send(
	self: AnalysticCurrency,
	player: Player,
	source: boolean,
	amount: number,
	balance: number,
	transaction_type: string,
	sku: string?,
	fields: { [string]: string }?
)
	self._used = true
	core.send(
		"LogEconomyEvent",
		player,
		if source then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink,
		self._name,
		amount,
		balance,
		transaction_type,
		sku,
		fields
	)
end

const function send_flow(tracker: Tracker, flow: Flow)
	const player = tracker.page:get_player()
	if not player then
		return
	end

	const tag = if flow.commit then commit_tags[flow.commit] else nil
	const sku = if tag then tag.sku elseif flow.commit then flow.commit:get_name() else nil
	send(
		flow.currency,
		player,
		flow.amount > 0,
		math.abs(flow.amount),
		flow.balance,
		if tag then tag.transaction_type else DEFAULT_TYPE,
		sku,
		if tag then core.fields_loose(flow.currency._fields, tag.fields) else nil
	)
end

const function record(tracker: Tracker, data: any, commit: Commit?)
	for currency, path in tracker.paths do
		const value = get(data, path)
		if type(value) ~= "number" then
			continue
		end

		const last = tracker.last[currency]
		tracker.last[currency] = value

		if last ~= nil and value ~= last then
			table.insert(tracker.flows, {
				currency = currency,
				commit = commit,
				amount = value - last,
				balance = value,
			})
		end
	end
end

const function on_data(tracker: Tracker, data: any)
	local undone = false
	for index = #tracker.pending, 1, -1 do
		const commit = tracker.pending[index]
		if commit:get_state() == "undone" then
			undone = true
			table.remove(tracker.pending, index)
		end
	end

	if undone then
		for index = #tracker.flows, 1, -1 do
			const commit = tracker.flows[index].commit
			if commit and commit:get_state() == "undone" then
				table.remove(tracker.flows, index)
			end
		end

		for currency, path in tracker.paths do
			const value = get(data, path)
			if type(value) == "number" then
				tracker.last[currency] = value
			end
		end

		return
	end

	const commits = tracker.page:commits()
	const newest = commits[#commits]

	if newest and not tracker.seen[newest] then
		tracker.seen[newest] = true
		table.insert(tracker.pending, newest)

		if tracker.tag then
			commit_tags[newest] = tracker.tag
			tracker.tag = nil
		end

		record(tracker, data, newest)
	else
		record(tracker, data, nil)
	end
end

const function on_saved(tracker: Tracker)
	local index = 1
	while index <= #tracker.flows do
		const flow = tracker.flows[index]
		const state = if flow.commit then flow.commit:get_state() else "saved"

		if state == "saved" then
			table.remove(tracker.flows, index)
			send_flow(tracker, flow)
		elseif state == "undone" then
			table.remove(tracker.flows, index)
		else
			index += 1
		end
	end

	for at = #tracker.pending, 1, -1 do
		if tracker.pending[at]:get_state() ~= "pending" then
			table.remove(tracker.pending, at)
		end
	end
end

const function stop(tracker: Tracker)
	for _, connection in tracker.connections do
		connection:disconnect()
	end

	table.clear(tracker.connections)
	trackers[tracker.page] = nil
end

const function tracker_of(page: Page): Tracker
	const found = trackers[page]
	if found then
		return found
	end

	const tracker: Tracker = {
		page = page,
		paths = {},
		last = {},
		pending = page:commits(),
		seen = setmetatable({}, { __mode = "k" }) :: any,
		flows = {},
		tag = nil,
		connections = {},
	}

	for _, commit in tracker.pending do
		tracker.seen[commit] = true
	end

	trackers[page] = tracker

	local started = false
	table.insert(
		tracker.connections,
		page:observe_data(function(data)
			if not started then
				started = true
				return
			end

			on_data(tracker, data)
		end)
	)

	table.insert(
		tracker.connections,
		page.saved:connect(function()
			on_saved(tracker)
		end)
	)

	table.insert(
		tracker.connections,
		page.closed:connect(function()
			stop(tracker)
		end)
	)

	return tracker
end

const function is_page(value: any): boolean
	return type(value) == "table"
		and type(value.observe_data) == "function"
		and type(value.commits) == "function"
		and type(value.get_player) == "function"
		and type(value.saved) == "table"
end

const function is_commit(value: any): boolean
	return type(value) == "table" and type(value.get_state) == "function" and type(value.get_changes) == "function"
end

const currency = {}

function currency.new(name: string): AnalysticCurrency
	core.claim("currency", name, "Analystic.currency", 3)
	return setmetatable({
		_name = name,
		_fields = {},
		_used = false,
	}, AnalysticCurrency) :: any
end

function currency.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == AnalysticCurrency
end

function currency.tag(target: any, transaction_type: string, sku: string?, fields: Fields?)
	if type(transaction_type) ~= "string" or transaction_type == "" then
		error(`Analystic.tag needs a transaction type like "Shop" or "Gameplay", got {typeof(transaction_type)}`, 3)
	end

	if sku ~= nil and type(sku) ~= "string" then
		error(`Analystic.tag takes an item sku as a string, got {typeof(sku)}`, 3)
	end

	if fields ~= nil then
		if type(fields) ~= "table" then
			error(`Analystic.tag takes custom fields as a table, got {typeof(fields)}`, 3)
		end

		for key in fields do
			if not all_fields[key] then
				error(`Analystic.tag: no currency declares the field "{tostring(key)}"`, 3)
			end
		end
	end

	const tag: Tag = { transaction_type = transaction_type, sku = sku, fields = fields }

	if is_commit(target) then
		if target:get_state() ~= "pending" then
			error(`Analystic.tag needs a commit not saved yet, this one is {target:get_state()}`, 3)
		end

		commit_tags[target] = tag
	elseif is_page(target) then
		const tracker = trackers[target]
		if not tracker then
			error("Analystic.tag on a page needs a currency to track it first, see AnalysticCurrency:track", 3)
		end

		tracker.tag = tag
	else
		error(`Analystic.tag needs a Tome page or a commit, got {typeof(target)}`, 3)
	end
end

--[=[
	@within AnalysticCurrency
	@method get_name
	@return string

	returns the name of the currency, as the dashboard shows it
]=]
function AnalysticCurrency.get_name(self: AnalysticCurrency): string
	return self._name
end

--[=[
	@within AnalysticCurrency
	@method set_fields
	@param names { string }
	@return AnalysticCurrency
	@error "set_fields comes before the first flow" -- the currency logged already

	declares the custom fields of the currency, 3 at most, in the order the
	dashboard filters them. a flow gives them as `{ Map = "IceCave" }`, sent as
	`"Map - IceCave"`

	```lua
	local Coins = Analystic.currency("Coins"):set_fields({ "Map", "Level" })
	Coins:source(player, 50, 150, "Gameplay", "quest_1", { Map = "IceCave", Level = 12 })
	```
]=]
function AnalysticCurrency.set_fields(self: AnalysticCurrency, names: { string }): AnalysticCurrency
	if self._used then
		error(`set_fields comes before the first flow of "{self._name}", so every flow has the same fields`, 2)
	end

	core.check_field_names(names, "AnalysticCurrency:set_fields", 2)
	self._fields = table.clone(names)

	for _, name in names do
		all_fields[name] = true
	end

	return self
end

--[=[
	@within AnalysticCurrency
	@method source
	@server
	@param player Person
	@param amount number -- what the player gained, above 0
	@param balance number -- what they have after it
	@param transaction_type TransactionType
	@param sku string? -- the item, the quest or the product, shown in the top sources
	@param fields { [string]: any }? -- the custom fields declared with set_fields
	@error "logs from the server only" -- called on a client
	@error "needs a player in this server" -- `player` is not in the server

	logs that `player` gained `amount`. call it once the gain is saved, with
	the balance after it: a flow logged before the save is wrong when the save
	fails. a page followed with [AnalysticCurrency:track] needs none of this

	```lua
	Coins:source(player, 50, data.coins, "Gameplay", "daily_quest")
	```
]=]
function AnalysticCurrency.source(
	self: AnalysticCurrency,
	player: Person,
	amount: number,
	balance: number,
	transaction_type: TransactionType,
	sku: string?,
	fields: Fields?
)
	const found = core.player(player, "AnalysticCurrency:source", 2)
	check_flow(amount, balance, transaction_type, sku, "AnalysticCurrency:source")
	send(self, found, true, amount, balance, transaction_type, sku, core.fields(self._fields, fields, "AnalysticCurrency:source", 2))
end

--[=[
	@within AnalysticCurrency
	@method sink
	@server
	@param player Person
	@param amount number -- what the player spent, above 0
	@param balance number -- what they have after it
	@param transaction_type TransactionType
	@param sku string? -- the item or the feature, shown in the top sinks
	@param fields { [string]: any }? -- the custom fields declared with set_fields
	@error "logs from the server only" -- called on a client
	@error "needs a player in this server" -- `player` is not in the server

	logs that `player` spent `amount`, a positive number. call it once the
	spend is saved, with the balance after it

	```lua
	Coins:sink(player, 80, data.coins, "Shop", "Sword")
	```
]=]
function AnalysticCurrency.sink(
	self: AnalysticCurrency,
	player: Person,
	amount: number,
	balance: number,
	transaction_type: TransactionType,
	sku: string?,
	fields: Fields?
)
	const found = core.player(player, "AnalysticCurrency:sink", 2)
	check_flow(amount, balance, transaction_type, sku, "AnalysticCurrency:sink")
	send(self, found, false, amount, balance, transaction_type, sku, core.fields(self._fields, fields, "AnalysticCurrency:sink", 2))
end

--[=[
	@within AnalysticCurrency
	@method track
	@param page Page -- a Tome page with a player
	@param path string | { string } -- where the currency is in the data, `"coins"` or `"wallet/coins"`
	@return Connection
	@server
	@error "needs a Tome page" -- `page` is something else
	@error "is not a number" -- the value at `path` is not a number

	follows the currency at `path` in a Tome page. each commit that changes it
	is a flow, a source when it goes up and a sink when it goes down, with the
	balance right after that commit. the flow waits for the save that writes
	the commit, and is dropped if the commit is undone first, so the dashboard
	only sees what is in the DataStore. changes the mail of `Tome:edit` brings
	are sent with the save that opens them

	a flow has the type and the sku of [Analystic.tag], or else `"Gameplay"` and
	the name of the commit. disconnect the connection to stop, it stops on its
	own when the page closes. a page with no player logs nothing, since
	AnalyticsService logs for a Player

	```lua
	PlayerData:observe(function(page)
		return Coins:track(page, "coins")
	end)

	-- later: a sink of 80 Coins in the Shop, sent once saved
	page:decrement("coins", 80):insert("inventory", "sword")
	Analystic.tag(page:commit("buy sword"), "Shop", "Sword")
	```
]=]
function AnalysticCurrency.track(self: AnalysticCurrency, page: Page, path: string | { string }): Connection
	if not is_page(page) then
		error(`AnalysticCurrency:track needs a Tome page, got {typeof(page)}`, 2)
	end

	const parts = split(path, "AnalysticCurrency:track")
	const value = page:get_value(parts)

	if type(value) ~= "number" then
		error(`AnalysticCurrency:track: "{table.concat(parts, "/")}" is not a number in this page, it is {typeof(value)}`, 2)
	end

	const tracker = tracker_of(page)
	if tracker.paths[self] then
		error(`AnalysticCurrency:track: "{self._name}" is tracked in this page already`, 2)
	end

	tracker.paths[self] = parts
	tracker.last[self] = value
	self._used = true

	return Connection.new(function()
		tracker.paths[self] = nil
		tracker.last[self] = nil

		for index = #tracker.flows, 1, -1 do
			if tracker.flows[index].currency == self then
				table.remove(tracker.flows, index)
			end
		end

		if next(tracker.paths) == nil then
			stop(tracker)
		end
	end)
end

function AnalysticCurrency.__tostring(self: AnalysticCurrency): string
	return `AnalysticCurrency({self._name})`
end

return currency

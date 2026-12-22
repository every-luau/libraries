--!strict

const EncodingService = game:GetService("EncodingService")
const HttpService = game:GetService("HttpService")
const LocalizationService = game:GetService("LocalizationService")
const Players = game:GetService("Players")

const Future = require(script.Parent.Parent.Future)
const Person = require(script.Parent.Parent.Person)
const Signal = require(script.Parent.Parent.Signal)

const clock = require("./clock")
const store = require("./store")

type Future<T...> = Future.Future<T...>
type Signal<T...> = Signal.Signal<T...>
type Connection = Signal.Connection
type Store = store.Store

export type Score = {
	user_id: number,
	value: any,
	at: number,
	country: string?,
	data: { [string]: any }?,
}

export type Order = "ascending" | "descending" | (a: Score, b: Score) -> boolean
export type Keep = "best" | "latest"
export type Reason = "datastore" | "budget"

export type Setup = {
	name: string,
	scope: string?,
	order: Order,
	keep: Keep,
	min_value: number?,
	max_value: number?,
	before_save: ((score: Score) -> boolean?)?,
	max_scores: number,
	countries: boolean,
	save_delay: number,
	refresh: number,
	mock: boolean,
}

type Item = { score: Score, pass: (boolean) -> (), fail: (any) -> () }

export type Leaderboard = setmetatable<{
	changed: Signal<{ Score }>,
	record: Signal<Score>,
	failed: Signal<Reason, string>,
	_name: string,
	_scope: string?,
	_setup: Setup,
	_numbers: boolean,
	_before: (a: Score, b: Score) -> boolean,
	_store: Store,
	_scores: { Score }?,
	_loading: Future<{ Score }>?,
	_queue: { Item },
	_timer: thread?,
	_writing: boolean,
	_reading: thread?,
	_read_at: number,
}, { __index: any }>

const Board = {}
Board.__index = Board

const READ_AFTER_MESSAGE = 3

const MAX_STORED = 3_000_000

const FORMAT = 2

const countries: { [Player]: string | false } = setmetatable({}, { __mode = "k" }) :: any

Players.PlayerRemoving:Connect(function(player: Player)
	countries[player] = nil
end)

const function make_before(order: Order): (a: Score, b: Score) -> boolean
	const first: (a: Score, b: Score) -> boolean = if order == "ascending" then function(a, b)
			return a.value < b.value
		end
		elseif order == "descending" then function(a, b)
			return a.value > b.value
		end
		else order :: any

	return function(a: Score, b: Score): boolean
		if first(a, b) then
			return true
		elseif first(b, a) then
			return false
		elseif a.at ~= b.at then
			return a.at < b.at
		end

		return a.user_id < b.user_id
	end
end

const function savable(value: any, depth: number): boolean
	const kind = type(value)
	if kind == "number" then
		return value == value and value ~= math.huge and value ~= -math.huge
	elseif kind == "string" or kind == "boolean" then
		return true
	elseif kind == "table" and depth < 10 then
		for key, inner in value do
			if (type(key) ~= "string" and type(key) ~= "number") or not savable(inner, depth + 1) then
				return false
			end
		end

		return true
	end

	return false
end

const function freeze(value: any): any
	if type(value) == "table" and not table.isfrozen(value) then
		for _, inner in value do
			freeze(inner)
		end

		table.freeze(value)
	end

	return value
end

const function deep_copy(value: any): any
	if type(value) ~= "table" then
		return value
	end

	const result = {}
	for key, inner in value do
		result[key] = deep_copy(inner)
	end

	return result
end

const function read_score(raw: any): Score?
	if type(raw) ~= "table" then
		return nil
	end

	if raw[1] ~= nil then
		raw = { user_id = raw[1], value = raw[2], at = raw[3], country = raw[4], data = raw[5] }
	elseif raw.UserId ~= nil then
		local data: { [string]: any }? = nil
		for key, value in raw do
			if key ~= "UserId" and key ~= "Value" and key ~= "Country" and key ~= "Timestamp" then
				data = data or {}
				data[key] = value
			end
		end

		raw = { user_id = raw.UserId, value = raw.Value, at = raw.Timestamp or 0, country = raw.Country, data = data }
	end

	if type(raw.user_id) ~= "number" or raw.value == nil or type(raw.at) ~= "number" then
		return nil
	end

	return {
		user_id = raw.user_id,
		value = raw.value,
		at = raw.at,
		country = if type(raw.country) == "string" and raw.country ~= "" then raw.country else nil,
		data = if type(raw.data) == "table" then raw.data else nil,
	}
end

const function text_of(saved: buffer): string
	const ok, inflated = pcall(EncodingService.DecompressBuffer, EncodingService, saved, Enum.CompressionAlgorithm.Zstd)
	return buffer.tostring(if ok then inflated else saved)
end

const function decode(self: Leaderboard, saved: any): { Score }
	local list: any = nil

	if type(saved) == "buffer" then
		const ok, decoded = pcall(HttpService.JSONDecode, HttpService, text_of(saved))
		list = if ok then decoded else nil
	elseif type(saved) == "table" then
		list = saved
	end

	if type(list) == "table" and list.v ~= nil then
		list = list.s
	end

	const scores: { Score } = {}
	const seen: { [number]: boolean } = {}

	if type(list) == "table" then
		for _, raw in list do
			const score = read_score(raw)
			if score and not seen[score.user_id] then
				seen[score.user_id] = true
				table.insert(scores, score)
			end
		end
	end

	table.sort(scores, self._before)
	return scores
end

const function encode(scores: { Score }): buffer
	const rows = table.create(#scores)
	for index, score in scores do
		const row: { any } = { score.user_id, score.value, score.at, score.country or "" }

		if score.data then
			row[5] = score.data
		end

		rows[index] = row
	end

	const text = HttpService:JSONEncode({ v = FORMAT, s = rows })
	return EncodingService:CompressBuffer(buffer.fromstring(text), Enum.CompressionAlgorithm.Zstd, 1)
end

const function encode_fitting(scores: { Score }): buffer
	local stored = encode(scores)
	while buffer.len(stored) > MAX_STORED and #scores > 0 do
		const keep = math.floor(#scores * MAX_STORED / buffer.len(stored) * 0.95)
		for index = #scores, keep + 1, -1 do
			scores[index] = nil
		end

		stored = encode(scores)
	end

	return stored
end

const function same(a: { Score }?, b: { Score }): boolean
	if a == nil or #a ~= #b then
		return false
	end

	for index, score in a do
		const other = b[index]
		if score.user_id ~= other.user_id or score.at ~= other.at then
			return false
		end
	end

	return true
end

const function apply(self: Leaderboard, scores: { Score }, ours: { [Score]: boolean }?)
	const old = self._scores
	freeze(scores)
	self._scores = scores
	self._read_at = os.clock()

	if same(old, scores) then
		return
	end

	self.changed:fire(scores)

	const first = scores[1]
	if first then
		const old_first = if old then old[1] else nil
		const moved = if old_first then old_first.user_id ~= first.user_id or old_first.at ~= first.at else old == nil

		if moved and (old ~= nil or (ours ~= nil and ours[first])) then
			self.record:fire(first)
		end
	end
end

const function report(self: Leaderboard, reason: string, message: string)
	self.failed:fire(reason :: Reason, message)
end

local schedule_refresh: (self: Leaderboard, seconds: number) -> ()

const function load(self: Leaderboard): Future<{ Score }>
	const loading = self._loading
	if loading then
		return loading
	end

	const future = Future.new(function(pass, fail)
		const ok, saved, reason, message = self._store:get(self._name)
		self._loading = nil

		if not ok then
			report(self, reason :: string, message :: string)
			fail(reason)

			return
		end

		apply(self, decode(self, saved))
		schedule_refresh(self, self._setup.refresh)
		pass(self._scores :: { Score })
	end)

	if future:is_pending() then
		self._loading = future
	end

	return future
end

schedule_refresh = function(self: Leaderboard, seconds: number)
	if self._reading then
		task.cancel(self._reading)
	end

	self._reading = task.delay(
		seconds,
		function()
			self._reading = nil
			load(self)
		end
	)
end

const function one_per_player(self: Leaderboard, items: { Item }): { Item }
	const chosen: { [number]: Item } = {}
	const order: { number } = {}

	for _, item in items do
		const user_id = item.score.user_id
		const held = chosen[user_id]

		if not held then
			chosen[user_id] = item
			table.insert(order, user_id)
		elseif self._setup.keep == "latest" or self._before(item.score, held.score) then
			held.pass(false)
			chosen[user_id] = item
		else
			item.pass(false)
		end
	end

	const result = {}
	for _, user_id in order do
		table.insert(result, chosen[user_id])
	end

	return result
end

const function merge(self: Leaderboard, current: { Score }, items: { Item }, kept: { [Item]: Score }): { Score }
	const scores = table.clone(current)
	const placed: { [Score]: Item } = {}

	for _, item in items do
		const score = item.score
		local index: number? = nil

		for position, existing in scores do
			if existing.user_id == score.user_id then
				index = position
				break
			end
		end

		if index == nil then
			table.insert(scores, score)
			placed[score] = item
		else
			const existing = scores[index]
			if self._setup.keep == "latest" or self._before(score, existing) then
				const written = if score.country == nil and existing.country ~= nil then table.clone(score) else score
				if written ~= score then
					written.country = existing.country
				end

				scores[index] = written
				placed[written] = item
			end
		end
	end

	table.sort(scores, self._before)
	for index = #scores, self._setup.max_scores + 1, -1 do
		scores[index] = nil
	end

	for _, score in scores do
		const item = placed[score]
		if item then
			kept[item] = score
		end
	end

	return scores
end

const function write(self: Leaderboard)
	self._timer = nil

	if self._writing then
		return
	end

	self._writing = true

	while #self._queue > 0 do
		const items = one_per_player(self, self._queue)
		self._queue = {}

		local kept: { [Item]: Score } = {}
		local result: { Score }? = nil
		const ok, _, reason, message = self._store:update(
			self._name,
			function(saved: any)
				kept = {}

				const merged = merge(self, decode(self, saved), items, kept)
				const stored = encode_fitting(merged)
				const left: { [Score]: boolean } = {}

				for _, score in merged do
					left[score] = true
				end

				for item, score in kept do
					if not left[score] then
						kept[item] = nil
					end
				end

				result = merged
				return stored
			end
		)

		if not ok then
			report(self, reason :: string, message :: string)
			for _, item in items do
				item.fail(reason)
			end
		else
			const ours: { [Score]: boolean } = {}
			for _, score in kept do
				ours[score] = true
			end

			apply(self, result :: { Score }, ours)
			schedule_refresh(self, self._setup.refresh)
			self._store:publish({ key = self._name, job = game.JobId })

			for _, item in items do
				item.pass(kept[item] ~= nil)
			end
		end
	end

	self._writing = false
end

const function schedule_write(self: Leaderboard, seconds: number)
	if self._timer == nil and not self._writing then
		self._timer = task.delay(seconds, write, self)
	end
end

const function country_of(player: Player): string?
	local code = countries[player]
	if code == nil then
		code = false
		for _ = 1, 3 do
			const ok, result = pcall(LocalizationService.GetCountryRegionForPlayerAsync, LocalizationService, player)
			if ok and type(result) == "string" and result ~= "" then
				code = result
				break
			end
		end

		if player.Parent ~= nil then
			countries[player] = code
		end
	end

	return if code then code :: string else nil
end

const function user_id_of(player: any, said: string): number
	Person.check(player, said, 3)
	const user_id = Person.get_user_id(player)

	if user_id == nil then
		error(`{said} needs the UserId of the player: a User only gives it while its player is in the server`, 3)
	end

	return user_id :: number
end

const function left_off(self: Leaderboard, score: Score): boolean
	const scores = self._scores
	if scores == nil then
		return false
	end

	for _, existing in scores do
		if existing.user_id == score.user_id then
			return self._setup.keep == "best" and not self._before(score, existing)
		end
	end

	const last = scores[#scores]
	return #scores >= self._setup.max_scores and last ~= nil and not self._before(score, last)
end

const board = {}

function board.new(setup: Setup): Leaderboard
	const self: Leaderboard = setmetatable(
		{
			changed = Signal.new(),
			record = Signal.new(),
			failed = Signal.new(),
			_name = setup.name,
			_scope = setup.scope,
			_setup = setup,
			_numbers = setup.order == "ascending" or setup.order == "descending",
			_before = make_before(setup.order),
			_store = store.new(setup.scope, setup.mock),
			_scores = nil,
			_loading = nil,
			_queue = {},
			_timer = nil,
			_writing = false,
			_reading = nil,
			_read_at = 0,
		},
		Board
	) :: any

	self._store:subscribe(
		function(message: { [string]: any })
			if message.key ~= self._name or message.job == game.JobId or self._scores == nil then
				return
			end

			if os.clock() - self._read_at > READ_AFTER_MESSAGE then
				schedule_refresh(self, READ_AFTER_MESSAGE)
			end
		end
	)

	game:BindToClose(function()
		if self._timer then
			task.cancel(self._timer)
		end

		write(self)
	end)

	return self
end

function board.is(value: any): boolean
	return type(value) == "table" and getmetatable(value) == Board
end

--[=[
	@within Leaderboard
	@prop changed Signal<{ Score }>
	@server

	fires with the scores, in order, each time they change: a write of this
	server, or a read that finds what other servers wrote
]=]

--[=[
	@within Leaderboard
	@prop record Signal<Score>
	@server

	fires with the new first score when the first place changes, here or on
	another server. it does not fire for the first read
]=]

--[=[
	@within Leaderboard
	@prop failed Signal<Reason, string>
	@server

	fires with the [Reason] and a message at every DataStore request that
	failed after its retries, for logs
]=]

--[=[
	@within Leaderboard
	@method get_name
	@return string

	returns the name of the leaderboard, its key in the DataStore
]=]
function Board.get_name(self: Leaderboard): string
	return self._name
end

--[=[
	@within Leaderboard
	@method submit
	@server
	@param player Person -- a `Player`, their `User` or a `UserId`
	@param value any -- a number with `"ascending"` or `"descending"`, anything that can be saved with an order function
	@param data { [string]: any }? -- saved with the score, like the map or the weapon
	@return Future<boolean>
	@error "needs a number" -- the order compares numbers and `value` is something else
	@error "cannot be saved" -- `value` or `data` holds what a DataStore refuses, like a function or NaN

	puts `value` on the board for `player`, written with the other submits
	after the save delay. the future gives true when the score is on the board
	once written, and false when it was not kept: under the min or over the max
	value, refused by the before save callback, not better than the score the
	player has, or cut by the max scores. it rejects with a [Reason] when the
	DataStore fails

	```lua
	Speedrun:submit(player, time, { map = "IceCave" }):after(function(kept)
		if kept then
			print(`{player.Name} is on the board`)
		end
	end)
	```
]=]
function Board.submit(self: Leaderboard, player: Person.Person, value: any, data: { [string]: any }?): Future<boolean>
	const user_id = user_id_of(player, "submit")

	if self._numbers and type(value) ~= "number" then
		error(`submit needs a number, the order "{self._setup.order}" compares numbers, got {typeof(value)}`, 2)
	end

	if not savable(value, 0) then
		error(`submit got a value that cannot be saved in a DataStore: {tostring(value)}`, 2)
	end

	if data ~= nil and (type(data) ~= "table" or not savable(data, 0)) then
		error(`submit takes data as a table that can be saved in a DataStore, got {typeof(data)}`, 2)
	end

	const setup = self._setup

	if type(value) == "number" then
		if (setup.min_value and value < setup.min_value) or (setup.max_value and value > setup.max_value) then
			return Future.resolve(false)
		end
	end

	const found = Person.get_player(player)
	return Future.new(
		function(pass, fail)
			const score: Score = {
				user_id = user_id,
				value = value,
				at = clock.now(),
				country = if setup.countries and found then country_of(found) else nil,
				data = if data then deep_copy(data) else nil,
			}

			if setup.before_save then
				if setup.before_save(score) == false then
					pass(false)
					return
				end

				score.user_id = user_id

				if not savable(score.value, 0) or (self._numbers and type(score.value) ~= "number") then
					error(`before_save left a value that cannot be saved: {tostring(score.value)}`, 0)
				end
			end

			const loading = self._loading
			if self._scores == nil and loading then
				pcall(loading.await, loading)
			end

			if left_off(self, score) then
				pass(false)
				return
			end

			const item: Item = { score = score, pass = pass :: any, fail = fail }
			table.insert(self._queue, item)
			schedule_write(self, setup.save_delay)
		end
	)
end

--[=[
	@within Leaderboard
	@method save
	@server
	@return Future<boolean>

	writes the submits waiting for the save delay now. the future gives true
	once they are written, and rejects with a [Reason] when the DataStore fails.
	a server that shuts down saves on its own

	```lua
	Speedrun:submit(player, time)
	Speedrun:save():await()
	```
]=]
function Board.save(self: Leaderboard): Future<boolean>
	const waiting: { Future<boolean> } = {}
	for _, item in self._queue do
		table.insert(
			waiting,
			Future.new(function(pass, fail)
				const old_pass, old_fail = item.pass, item.fail
				item.pass = function(kept: boolean)
					old_pass(kept)
					pass(true)
				end

				item.fail = function(reason: any)
					old_fail(reason)
					fail(reason)
				end
			end)
		)
	end

	if self._timer then
		task.cancel(self._timer)
		self._timer = nil
	end

	task.spawn(write, self)
	return Future.all(waiting):and_then(function()
		return true
	end)
end

--[=[
	@within Leaderboard
	@method get_scores
	@server
	@return Future<{ Score }>

	returns every score, in order. the first call reads the key, the next ones
	give what this server knows, kept up to date with the writes of the others.
	the scores are frozen
]=]
function Board.get_scores(self: Leaderboard): Future<{ Score }>
	if self._scores then
		return Future.resolve(self._scores :: { Score })
	end

	return load(self)
end

--[=[
	@within Leaderboard
	@method get_top
	@server
	@param count number
	@return Future<{ Score }>

	returns the first `count` scores, in order

	```lua
	for rank, score in Speedrun:get_top(10):await() do
		print(rank, score.user_id, score.value)
	end
	```
]=]
function Board.get_top(self: Leaderboard, count: number): Future<{ Score }>
	if type(count) ~= "number" or count < 0 then
		error(`get_top takes a count of 0 or more, got {tostring(count)}`, 2)
	end

	return self:get_scores():and_then(function(scores: { Score })
		return table.move(scores, 1, math.min(math.floor(count), #scores), 1, {})
	end)
end

--[=[
	@within Leaderboard
	@method get_score
	@server
	@param player Person
	@return Future<Score?>

	returns the score of `player`, or nil when they are not on the board
]=]
function Board.get_score(self: Leaderboard, player: Person.Person): Future<Score?>
	const user_id = user_id_of(player, "get_score")
	return self:get_scores():and_then(function(scores: { Score }): Score?
		for _, score in scores do
			if score.user_id == user_id then
				return score
			end
		end

		return nil
	end)
end

--[=[
	@within Leaderboard
	@method get_rank
	@server
	@param player Person
	@return Future<number?>

	returns the rank of `player`, 1 for the first, or nil when they are not on
	the board
]=]
function Board.get_rank(self: Leaderboard, player: Person.Person): Future<number?>
	const user_id = user_id_of(player, "get_rank")
	return self:get_scores():and_then(function(scores: { Score }): number?
		for rank, score in scores do
			if score.user_id == user_id then
				return rank
			end
		end

		return nil
	end)
end

--[=[
	@within Leaderboard
	@method observe
	@server
	@param callback (scores: { Score }) -> ()
	@return Connection

	calls `callback` with the scores, in order, right away once they are read,
	then each time they change

	```lua
	Speedrun:observe(function(scores)
		for rank, score in scores do
			print(rank, score.user_id, score.value)
		end
	end)
	```
]=]
function Board.observe(self: Leaderboard, callback: (scores: { Score }) -> ()): Connection
	if type(callback) ~= "function" then
		error(`observe takes a function, got {typeof(callback)}`, 2)
	end

	const connection = self.changed:connect(callback)

	if self._scores then
		task.spawn(callback, self._scores :: { Score })
	else
		load(self)
	end

	return connection
end

--[=[
	@within Leaderboard
	@method follow
	@server
	@param tome Tome -- a [Tome](/tome) built with `set_players`
	@param path Path -- the value to rank in each page, like `"coins"` or `"stats/best_time"`
	@param data ((page: Page) -> { [string]: any }?)? -- saved with the score
	@return Connection
	@error "follow takes a tome" -- `tome` has no `observe`

	ranks the value at `path` in the page of each player: it is submitted when
	the page opens, then after each save that changed it. only saved values
	reach the board, so a commit undone before the save is never ranked. the
	page keeps the value of every player, the board the best ones: a player
	past the max scores still has their value in their page

	the board is read once at the start, and a value that cannot get on it,
	no better than what the player has or under the last place of a full
	board, is not written. disconnecting stops following

	```lua
	local PlayerData = Tome.new("PlayerData")
		:set_schema(Schema.struct({
			coins = Schema.int(0):default(0),
			best_time = Schema.optional(Schema.number()),
		}))
		:set_players(true)
		:build()

	local Richest = Leaderboard.new("Coins"):set_keep("latest"):set_save_delay(60):build()
	Richest:follow(PlayerData, "coins")

	local Speedrun = Leaderboard.new("Speedrun"):set_order("ascending"):build()
	Speedrun:follow(PlayerData, "best_time")
	```
]=]
function Board.follow(self: Leaderboard, tome: any, path: any, data: ((page: any) -> { [string]: any }?)?): any
	if type(tome) ~= "table" or type(tome.observe) ~= "function" then
		error(`follow takes a tome, got {typeof(tome)}`, 2)
	end

	if data ~= nil and type(data) ~= "function" then
		error(`follow takes data as a function or nil, got {typeof(data)}`, 2)
	end

	self:get_scores()

	const book: any = tome
	return book:observe(function(page: any): any
		const player = page:get_player()
		if player == nil then
			return nil
		end

		local value: any = nil
		local sent: any = nil
		const function send()
			if value == nil or value == sent then
				return
			end

			sent = value
			self:submit(player, value, if data then data(page) else nil)
		end

		local opened = false
		const watching = page:observe(
			path,
			function(new: any)
				value = new

				if not opened then
					opened = true
					send()
				end
			end
		)

		const saving = page.saved:connect(send)
		return function()
			watching:disconnect()
			saving:disconnect()
		end
	end)
end

--[=[
	@within Leaderboard
	@method refresh
	@server
	@return Future<{ Score }>

	reads the key now, for the writes of other servers. a leaderboard reads it
	on its own after the refresh time, and soon after another server writes
]=]
function Board.refresh(self: Leaderboard): Future<{ Score }>
	return load(self)
end

--[=[
	@within Leaderboard
	@method remove
	@server
	@param player Person
	@return Future<boolean>

	takes the score of `player` off the board, like for a cheater. the
	submits of `player` waiting for the save delay are dropped. the future
	gives whether there was a score
]=]
function Board.remove(self: Leaderboard, player: Person.Person): Future<boolean>
	const user_id = user_id_of(player, "remove")
	for index = #self._queue, 1, -1 do
		const item = self._queue[index]
		if item.score.user_id == user_id then
			table.remove(self._queue, index)
			item.pass(false)
		end
	end

	return Future.new(function(pass, fail)
		local removed = false
		local result: { Score }? = nil
		const ok, _, reason, message = self._store:update(
			self._name,
			function(saved: any)
				const scores = table.clone(decode(self, saved))
				removed = false

				for index, score in scores do
					if score.user_id == user_id then
						table.remove(scores, index)
						removed = true
						break
					end
				end

				result = scores
				return if removed then encode(scores) else nil
			end
		)

		if not ok then
			report(self, reason :: string, message :: string)
			fail(reason)

			return
		end

		apply(self, result :: { Score })

		if removed then
			self._store:publish({ key = self._name, job = game.JobId })
		end

		pass(removed)
	end)
end

--[=[
	@within Leaderboard
	@method clear
	@server
	@return Future<boolean>

	wipes the leaderboard. the submits waiting for the save delay are dropped
]=]
function Board.clear(self: Leaderboard): Future<boolean>
	if self._timer then
		task.cancel(self._timer)
		self._timer = nil
	end

	const dropped = self._queue
	self._queue = {}

	for _, item in dropped do
		item.pass(false)
	end

	return Future.new(function(pass, fail)
		const ok, reason, message = self._store:remove(self._name)
		if not ok then
			report(self, reason :: string, message :: string)
			fail(reason)

			return
		end

		apply(self, {})
		self._store:publish({ key = self._name, job = game.JobId })
		pass(true)
	end)
end

function Board.__tostring(self: Leaderboard): string
	return `Leaderboard({self._name})`
end

return board

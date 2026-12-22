--!strict
--[=[
	@class Bootstrapper

	Bootstrapper requires the modules of a game, inits them in order, then starts them all

	a module is a ModuleScript that returns a table, or a `Lifecycle`. it can
	have an `init` method, which runs one module at a time, and a `start`
	method, which runs once every `init` is done, each in a thread of its own.
	so `init` is where a module prepares itself, and `start` is where it can
	use the others

	```lua
	-- a Script in ServerScriptService
	local Bootstrapper = require(path.to.Bootstrapper)

	Bootstrapper.new()
		:add(ServerScriptService.Services)
		:start()
		:await()

	print("the game is ready")
	```

	```lua
	-- ServerScriptService.Services.Shop
	local Data = require(script.Parent.Data)

	local Shop = {
		dependencies = { Data }, -- Data inits before Shop
	}

	function Shop:init()
		self.prices = Data:load_prices()
	end

	function Shop:start()
		open_remote.OnServerEvent:Connect(open)
	end

	return Shop
	```

	:::info
	a module that fails does not stop the others: it is warned with its full
	name and the trace, the modules that depend on it are left out, and the
	future of [Bootstrapper:start] fails with the whole list
	:::
]=]

const Future = require(script.Parent.Future)

const order = require("@self/order")

export type Future<T...> = Future.Future<T...>

--[=[
	@within Bootstrapper
	@interface Module
	.init ((self: Module) -> ())? -- prepares the module, one module at a time. it can yield
	.start ((self: Module) -> ())? -- runs the module, once every init is done
	.dependencies { Module | string }? -- the modules to init first, as their table or their name
	.priority number? -- higher goes first, 0 by default, after the dependencies

	what a ModuleScript returns, every field optional. a `Lifecycle` works as
	it is, with the priority given to `Lifecycle.new`
]=]
export type Module = {
	init: ((self: any) -> ())?,
	start: ((self: any) -> ())?,
	dependencies: { any }?,
	priority: number?,
	[any]: any,
}

export type Bootstrapper = {
	add: (self: Bootstrapper, where: Instance) -> Bootstrapper,
	set_filter: (self: Bootstrapper, filter: (module: ModuleScript) -> boolean) -> Bootstrapper,
	set_slow: (self: Bootstrapper, seconds: number) -> Bootstrapper,
	start: (self: Bootstrapper) -> Future<()>,
	get: (self: Bootstrapper, name: string) -> any,
	get_order: (self: Bootstrapper) -> { string },
}

const SLOW = 10

type Entry = order.Entry

type Self = {
	_places: { Instance },
	_filter: ((module: ModuleScript) -> boolean)?,
	_slow: number,
	_started: boolean,
	_entries: { Entry },
	_failures: { string },
}

const Bootstrapper = {}
Bootstrapper.__index = Bootstrapper

const function check_open(self: Self, said: string)
	if self._started then
		error(`[Bootstrapper] {said} comes before start`, 3)
	end
end

const function traced(err: any): string
	return debug.traceback(tostring(err), 2)
end

const function collect(where: Instance, into: { ModuleScript })
	if where:IsA("ModuleScript") then
		table.insert(into, where :: ModuleScript)
		return
	end

	for _, child in where:GetChildren() do
		collect(child, into)
	end
end

const function fail(self: Self, message: string)
	warn(`[Bootstrapper] {message}`)
	table.insert(self._failures, message)
end

--[=[
	@within Bootstrapper
	@function new
	@return Bootstrapper

	makes a bootstrapper with no modules yet. the server and the client each
	make their own
]=]
function Bootstrapper.new(): Bootstrapper
	return setmetatable({
		_places = {},
		_filter = nil,
		_slow = SLOW,
		_started = false,
		_entries = {},
		_failures = {},
	}, Bootstrapper) :: any
end

--[=[
	@within Bootstrapper
	@method add
	@param where Instance
	@return Bootstrapper
	@error "add needs a ModuleScript or a folder of them" -- `where` is not an Instance
	@error "add comes before start"

	adds a ModuleScript, or every ModuleScript in a folder and the folders in
	it. a ModuleScript inside another one is left out: it belongs to its parent
]=]
function Bootstrapper.add(self: Self, where: Instance): any
	check_open(self, "add")

	if typeof(where) ~= "Instance" then
		error(`[Bootstrapper] add needs a ModuleScript or a folder of them, got {typeof(where)}`, 2)
	end

	table.insert(self._places, where)
	return self
end

--[=[
	@within Bootstrapper
	@method set_filter
	@param filter (module: ModuleScript) -> boolean
	@return Bootstrapper
	@error "set_filter needs a function"
	@error "set_filter comes before start"

	keeps only the modules `filter` says yes to, before they are required

	```lua
	-- only ShopService, DataService...
	boot:set_filter(function(module)
		return string.match(module.Name, "Service$") ~= nil
	end)
	```
]=]
function Bootstrapper.set_filter(self: Self, filter: (module: ModuleScript) -> boolean): any
	check_open(self, "set_filter")

	if type(filter) ~= "function" then
		error(`[Bootstrapper] set_filter needs a function, got {typeof(filter)}`, 2)
	end

	self._filter = filter
	return self
end

--[=[
	@within Bootstrapper
	@method set_slow
	@param seconds number -- 10 by default
	@return Bootstrapper
	@error "set_slow needs a number of seconds above 0"
	@error "set_slow comes before start"

	sets how long an `init` can run before it is warned. it goes on after the
	warning, which only says who holds the others back
]=]
function Bootstrapper.set_slow(self: Self, seconds: number): any
	check_open(self, "set_slow")

	if type(seconds) ~= "number" or not (seconds > 0) then
		error(`[Bootstrapper] set_slow needs a number of seconds above 0, got {tostring(seconds)}`, 2)
	end

	self._slow = seconds
	return self
end

const function load(self: Self): { Entry }
	const modules: { ModuleScript } = {}
	for _, where in self._places do
		collect(where, modules)
	end

	const entries: { Entry } = {}
	const seen: { [ModuleScript]: boolean } = {}

	for _, instance in modules do
		if seen[instance] or (self._filter and not self._filter(instance)) then
			continue
		end

		seen[instance] = true

		const ok, module = xpcall(function(): any
			return (require :: any)(instance)
		end, traced)

		if not ok then
			fail(self, `{instance:GetFullName()} could not be required: {module}`)
		elseif type(module) == "table" then
			table.insert(entries, {
				name = instance.Name,
				path = instance:GetFullName(),
				module = module,
				priority = module.priority or module._priority or 0,
				dependencies = module.dependencies or {},
			})
		end
	end

	return entries
end

const function call(self: Self, entry: Entry, method: string): boolean
	const callback = entry.module[method]
	if callback == nil then
		return true
	end

	const ok, err = xpcall(callback, traced, entry.module)
	if not ok then
		fail(self, `{entry.path} failed in {method}: {err}`)
	end

	return ok
end

const function init_all(self: Self): { Entry }
	const ready: { Entry } = {}
	for _, entry in self._entries do
		local missing: string? = nil
		for _, dependency in order.resolve(self._entries, entry) do
			if not table.find(ready, dependency) then
				missing = dependency.path
				break
			end
		end

		if missing then
			fail(self, `{entry.path} was left out, it depends on {missing}`)
			continue
		end

		const warning = task.delay(self._slow, function()
			warn(`[Bootstrapper] {entry.path} has been in init for {self._slow} seconds, the modules after it wait`)
		end)

		const ok = call(self, entry, "init")
		pcall(task.cancel, warning)

		if ok then
			table.insert(ready, entry)
		end
	end

	return ready
end

--[=[
	@within Bootstrapper
	@method start
	@return Future<()>
	@yields
	@error "a second start comes before start" -- it was started already

	requires every module, calls each `init` in order, then every `start`. the
	returned `Future` resolves once each `start` was called, without waiting
	for the ones that yield, and fails with the list of what failed

	a module inits after its `dependencies`, then by `priority`, the highest
	first, then in the order they were added. nothing inits when a dependency
	was not added or when modules depend on each other: the future fails with
	the names of the modules in the loop
]=]
function Bootstrapper.start(self: Self): Future<()>
	check_open(self, "a second start")
	self._started = true

	return Future.new(function(pass: () -> (), reject: (any) -> ())
		const sorted, problem = order.sort(load(self))
		if not sorted then
			reject(`[Bootstrapper] {problem}`)
			return
		end

		self._entries = sorted

		for _, entry in init_all(self) do
			task.spawn(call, self, entry, "start")
		end

		const count = #self._failures
		if count > 0 then
			reject(`[Bootstrapper] {count} modules failed:\n{table.concat(self._failures, "\n")}`)
		else
			pass()
		end
	end) :: any
end

--[=[
	@within Bootstrapper
	@method get
	@param name string
	@return any
	@error "there is no module named"

	returns what the ModuleScript named `name` returned, once started. it is
	for a console or a test, a module should `require` the ones it needs
]=]
function Bootstrapper.get(self: Self, name: string): any
	for _, entry in self._entries do
		if entry.name == name then
			return entry.module
		end
	end

	error(`[Bootstrapper] there is no module named "{name}"{if self._started then "" else ", start was not called"}`, 2)
end

--[=[
	@within Bootstrapper
	@method get_order
	@return { string }

	returns the names of the modules in the order they init, once started
]=]
function Bootstrapper.get_order(self: Self): { string }
	const names = {}
	for _, entry in self._entries do
		table.insert(names, entry.name)
	end

	return names
end

return table.freeze({
	new = Bootstrapper.new,
})

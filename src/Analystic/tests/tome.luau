--!nonstrict
-- A stand-in for a Tome page, with the parts Analystic reads and the order Tome
-- runs them in (see libraries/Tome/src/page.luau):
--
-- - `commit` adds the commit to `commits()`, then calls the data observers
-- - `undo` marks the commits undone and takes them out, then calls them
-- - `save` marks the commits saved and takes them out, then applies the mail
--   of other servers (calling the observers for each letter), then fires `saved`
-- - `close` saves, then fires `closed`

local Commit = {}
Commit.__index = Commit

function Commit:get_state()
	return self._state
end

function Commit:get_name()
	return self._name
end

function Commit:get_changes()
	return {}
end

function Commit:undo()
	local page = self._page
	if self._state ~= "pending" then
		return false
	end
	local index = table.find(page._commits, self)
	local before = page._data
	for at = #page._commits, index, -1 do
		page._commits[at]._state = "undone"
		table.remove(page._commits, at)
	end
	page._data = self._before
	page:_notify(before)
	return true
end

local function listeners()
	local list = {}
	return {
		connect = function(_, callback)
			table.insert(list, callback)
			return {
				disconnect = function()
					local index = table.find(list, callback)
					if index then
						table.remove(list, index)
					end
				end,
			}
		end,
		fire = function(_, ...)
			for _, callback in table.clone(list) do
				callback(...)
			end
		end,
		count = function()
			return #list
		end,
	}
end

local Page = {}
Page.__index = Page

local function new(player, data)
	return setmetatable({
		_player = player,
		_data = data,
		_working = nil,
		_commits = {},
		_watchers = {},
		_mail = {},
		saved = listeners(),
		closed = listeners(),
	}, Page)
end

function Page:_notify(before)
	for _, watcher in table.clone(self._watchers) do
		watcher(self._data, before)
	end
end

function Page:get_player()
	return self._player
end

function Page:get_value(path)
	local parts = if type(path) == "string" then string.split(path, "/") else path
	local value = self._working or self._data
	for _, key in parts do
		value = value[key]
	end
	return value
end

function Page:commits()
	return table.clone(self._commits)
end

function Page:observe_data(callback)
	table.insert(self._watchers, callback)
	callback(self._data, nil)
	return {
		disconnect = function()
			local index = table.find(self._watchers, callback)
			if index then
				table.remove(self._watchers, index)
			end
		end,
	}
end

-- changes a top level number, like `page:increment("coins", 50)`
function Page:increment(key, amount)
	self._working = self._working or table.clone(self._data)
	self._working[key] += amount
	return self
end

function Page:decrement(key, amount)
	return self:increment(key, -amount)
end

function Page:set(key, value)
	self._working = self._working or table.clone(self._data)
	self._working[key] = value
	return self
end

function Page:commit(name)
	local before = self._data
	self._data = self._working or table.clone(self._data)
	self._working = nil
	local commit = setmetatable({ _page = self, _before = before, _name = name, _state = "pending" }, Commit)
	table.insert(self._commits, commit)
	self:_notify(before)
	return commit
end

function Page:undo()
	local last = self._commits[#self._commits]
	return if last then last:undo() else false
end

-- a change another server left with Tome:edit, opened at the next save
function Page:mail(key, amount)
	table.insert(self._mail, { key = key, amount = amount })
end

-- `fail` keeps everything pending, like a save the DataStore refused
function Page:save(fail)
	if fail then
		return false
	end
	local list = {}
	for _, commit in self._commits do
		commit._state = "saved"
		table.insert(list, commit)
	end
	table.clear(self._commits)

	for _, letter in self._mail do
		local before = self._data
		self._data = table.clone(before)
		self._data[letter.key] += letter.amount
		local commit = setmetatable({ _page = self, _state = "saved" }, Commit)
		table.insert(list, commit)
		self:_notify(before)
	end
	table.clear(self._mail)

	if #list > 0 then
		self.saved:fire(list)
	end
	return true
end

function Page:close()
	self:save()
	self.closed:fire("closed")
end

function Page:watchers()
	return #self._watchers
end

return { new = new }

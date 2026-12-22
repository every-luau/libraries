--!nonstrict
-- A stand-in for Lync, which needs the Roblox engine. the server and the client
-- `Lync.player` share one process: `deliver` hands the client what the server
-- sent since the last time, packets first and then what changed in sets, the
-- order Lync keeps in one frame. `deliver_server` hands the server what the
-- client sent. a query is answered right away

local Lync = {}

-- the client things are delivered to
Lync.player = nil
Lync.all = table.freeze({ _all = true })

local function codec()
	return {}
end

Lync.vlq = codec
Lync.str = codec
Lync.f64 = codec
Lync.bool = codec
Lync.struct = codec
Lync.buffer = codec
Lync.array = codec
Lync.inst = codec

function Lync.define(_name, defs)
	return defs
end

Lync.flushes = 0
function Lync.flush()
	Lync.flushes += 1
end

-- Recipients

local Group = {}
Group.__index = Group

function Group:add(player)
	self.members[player] = true
end

function Group:remove(player)
	self.members[player] = nil
end

function Group:has(player)
	return self.members[player] == true
end

function Group:destroy()
	table.clear(self.members)
	self.destroyed = true
end

function Lync.group()
	return setmetatable({ _group = true, members = {}, destroyed = false }, Group)
end

function Lync.except(from)
	return table.freeze({ _except = true, from = from })
end

local function sees(to, player)
	if to == nil or player == nil then
		return false
	elseif typeof(to) == "Instance" then
		return to == player
	elseif to._all then
		return true
	elseif to._except then
		return not sees(to.from, player)
	elseif to._group then
		return to.members[player] == true
	end
	return table.find(to, player) ~= nil
end

-- Packets

local Packet = {}
Packet.__index = Packet

local packets = {}

function Lync.packet(_codec)
	local self = setmetatable({
		is_unreliable = false,
		to_client = {},
		to_server = {},
		client_listeners = {},
		server_listeners = {},
		sent = 0,
	}, Packet)
	table.insert(packets, self)
	return self
end

function Packet:unreliable()
	self.is_unreliable = true
	return self
end

function Packet:fireClient(to, value)
	self.sent += 1
	table.insert(self.to_client, { to = to, value = value })
end

function Packet:fireServer(value)
	table.insert(self.to_server, value)
end

function Packet:onClient(fn)
	table.insert(self.client_listeners, fn)
end

function Packet:onServer(fn)
	table.insert(self.server_listeners, fn)
end

-- Queries

local Query = {}
Query.__index = Query

function Lync.query(_request, _reply)
	return setmetatable({ responder = nil, asked = 0 }, Query)
end

function Query:onServer(fn)
	self.responder = fn
end

function Query:request(value)
	self.asked += 1
	if not self.responder then
		return false, "no responder"
	end
	return true, self.responder(value, Lync.player)
end

-- Sets

local function same(a, b)
	for key, value in a do
		if b[key] ~= value then
			return false
		end
	end
	return true
end

local Set = {}
Set.__index = Set

local sets = {}

function Lync.replicate(_codec)
	local self = setmetatable({
		key_field = nil,
		records = {},
		audiences = {},
		view = {},
		added = {},
		changed = {},
		removed = {},
	}, Set)
	table.insert(sets, self)
	return self
end

function Set:keyBy(field)
	self.key_field = field
	return self
end

function Set:add(id, record)
	assert(self.records[id] == nil, "the id is already held")
	self.records[id] = table.clone(record)
end

function Set:update(id, fields)
	local record = assert(self.records[id], "no record under the id")
	for key, value in fields do
		record[key] = value
	end
end

function Set:remove(id)
	assert(self.records[id] ~= nil, "no record under the id")
	self.records[id] = nil
end

function Set:audience(key, to)
	self.audiences[key] = to
end

function Set:onAdded(fn)
	table.insert(self.added, fn)
end

function Set:onChanged(fn)
	table.insert(self.changed, fn)
end

function Set:onRemoved(fn)
	table.insert(self.removed, fn)
end

function Set:count()
	local count = 0
	for _ in self.records do
		count += 1
	end
	return count
end

-- what the server sent the client since the last delivery: the packets it can
-- see, then the records it sees now compared with the last delivery
function Lync.deliver()
	for _, packet in packets do
		local queue = packet.to_client
		packet.to_client = {}
		for _, message in queue do
			if sees(message.to, Lync.player) then
				for _, fn in packet.client_listeners do
					fn(message.value)
				end
			end
		end
	end

	for _, set in sets do
		local visible = {}
		for id, record in set.records do
			if sees(set.audiences[record[set.key_field]], Lync.player) then
				visible[id] = record
			end
		end

		for id in set.view do
			if visible[id] == nil then
				set.view[id] = nil
				for _, fn in set.removed do
					fn(id, "removed")
				end
			end
		end

		for id, record in visible do
			local seen = set.view[id]
			if seen == nil then
				set.view[id] = table.clone(record)
				for _, fn in set.added do
					fn(id, table.clone(record))
				end
			elseif not same(record, seen) then
				set.view[id] = table.clone(record)
				for _, fn in set.changed do
					fn(id, table.clone(record), seen)
				end
			end
		end
	end
end

-- what the client sent the server since the last delivery
function Lync.deliver_server()
	for _, packet in packets do
		local queue = packet.to_server
		packet.to_server = {}
		for _, value in queue do
			for _, fn in packet.server_listeners do
				fn(value, Lync.player)
			end
		end
	end
end

-- drops what nobody received yet, between tests
function Lync.drop()
	for _, packet in packets do
		packet.to_client = {}
		packet.to_server = {}
	end
end

return Lync

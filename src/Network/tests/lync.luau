--!nonstrict
-- A stand-in for Lync, which needs the Roblox engine. the server and one client live
-- in the same process: each defines the namespace once, on its own side, and a flush
-- hands what was fired to the listeners of the other side

local roblox = require("./roblox")

local Lync = {}

-- the client on the other end
Lync.player = nil
-- while set, requests end with this code instead of an answer
Lync.fails_with = nil
Lync.started = false
Lync.sent = {} :: { any }

Lync.all = table.freeze({ _all = true })

function Lync.except(from)
	return { _except = true, from = from }
end

local Group = {}
Group.__index = Group

function Group:add(player)
	self.members[player] = true
end

function Group:has(player)
	return self.members[player] == true
end

function Lync.group()
	return setmetatable({ members = {} }, Group)
end

local function holds(to, player)
	if to == player or to._all then
		return true
	elseif to._except then
		return not holds(to.from, player)
	elseif to.has then
		return to:has(player)
	end
	return table.find(to, player) ~= nil
end

function Lync.struct(fields)
	return { kind = "struct", fields = fields }
end

function Lync.tagged(field, variants)
	return { kind = "tagged", field = field, variants = variants }
end

local Packet = {}
Packet.__index = Packet

function Lync.packet(codec)
	return setmetatable({ codec = codec, lane = "reliable", on = {} }, Packet)
end

function Packet:unreliable()
	self.lane = "unreliable"
	return self
end

function Packet:newest(hz)
	self.lane = "newest"
	self.hz = hz
	return self
end

function Packet:timestamped()
	self.is_timestamped = true
	return self
end

function Packet:onServer(callback)
	table.insert(self.on, callback)
end

function Packet:onClient(callback)
	table.insert(self.on, callback)
end

local queue = {}

function Packet:fireServer(value)
	table.insert(queue, { packet = self, value = value })
end

function Packet:fireClient(to, value)
	table.insert(Lync.sent, { to = to, value = value })
	if holds(to, Lync.player) then
		table.insert(queue, { packet = self, value = value })
	end
end

local Query = {}
Query.__index = Query

function Lync.query(codec, reply)
	return setmetatable({ codec = codec, reply = reply }, Query)
end

function Query:onServer(callback)
	assert(self.responder == nil and not Lync.started, "a query has one responder, set before start")
	self.responder = callback
end

Query.onClient = Query.onServer

function Query:request(first, second, third, fourth)
	if roblox.is_server() then
		self.timeout = fourth
		if Lync.fails_with then
			third(false, Lync.fails_with)
		else
			third(true, self.other.responder(second))
		end
		return
	end

	self.timeout = second
	if Lync.fails_with then
		return false, Lync.fails_with
	end
	return true, self.other.responder(first, Lync.player)
end

-- by namespace, what the side that defined it first holds
local spaces = {}

function Lync.define(name, definitions)
	local other = spaces[name]
	spaces[name] = definitions
	if other then
		for id, definition in definitions do
			definition.other = other[id]
			other[id].other = definition
		end
	end
	return definitions
end

function Lync.start()
	Lync.started = true
end

function Lync.flush(_name)
	local fired = queue
	queue = {}
	for _, entry in fired do
		local packet = entry.packet
		local sent = if packet.is_timestamped then 123 else nil
		for _, callback in packet.other.on do
			-- a client listener takes no player, which the side of the packet tells
			if packet.fired_by_server then
				callback(entry.value, sent)
			else
				callback(entry.value, Lync.player, sent)
			end
		end
	end
end

function Lync.from_server(packet)
	packet.fired_by_server = true
end

return Lync

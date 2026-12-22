--!strict
-- A message to every server: a countdown before an update, shown to every player of the game,
-- with where to meet after it as a Vector3, which the JSON of MessagingService could not send.

local Broadcast = require("../src")
local Schema = require("../../Schema/src")

local Restart = Broadcast.new("Restart")
	:set_schema(Schema.struct({
		seconds = Schema.int(10, 600),
		reason = Schema.string(0, 100),
		meet_at = Schema.optional(Schema.vector3()),
	}))
	:build()

Restart:subscribe(function(message, info)
	local late = math.max(0, os.time() - info.sent)
	print(`restart in {message.seconds - late} seconds: {message.reason}`)
	if message.meet_at then
		print(`meet at {message.meet_at} after the update`)
	end
end)

-- From an admin command on any server.
local function announce(seconds: number, reason: string)
	Restart:publish({ seconds = seconds, reason = reason, meet_at = Vector3.new(0, 10, 0) }):after(function(sent, err)
		if not sent then
			warn(`the restart was not announced: {err}`)
		end
	end)
end

announce(120, "a new map")

--!strict

const RunService = game:GetService("RunService")

const Lync = require(script.Parent.Parent.Lync)

const MAX_BYTES = 900_000
const MAX_REFS = 2_000

const MAX_UNSTABLE_BYTES = 800
const MAX_UNSTABLE_REFS = 4

const function payload(): { [string]: any }
	return {
		bytes = Lync.buffer(0, MAX_BYTES),
		refs = Lync.array(Lync.inst(), 0, MAX_REFS),
	}
end

const function with(fields: { [string]: any }, extra: { [string]: any }): { [string]: any }
	for key, value in extra do
		fields[key] = value
	end

	return fields
end

const Net = Lync.define(
	"Sync",
	{
		records = Lync.replicate(
			Lync.struct({
				key = Lync.vlq(),
				name = Lync.str(1, 100),
				tags = Lync.buffer(0, 10_000),
				tag_refs = Lync.array(Lync.inst(), 0, 100),
				parent = Lync.vlq(),
			})
		):keyBy("key"),
		changes = Lync.packet(
			Lync.struct(
				with(
					payload(),
					{
						key = Lync.vlq(),
						version = Lync.vlq(),
					}
				)
			)
		),
		events = Lync.packet(Lync.struct(with(payload(), { key = Lync.vlq() }))),
		unstable_events = Lync.packet(
			Lync.struct({
				key = Lync.vlq(),
				bytes = Lync.buffer(0, MAX_UNSTABLE_BYTES),
				refs = Lync.array(Lync.inst(), 0, MAX_UNSTABLE_REFS),
			})
		):unreliable(),
		fetch = Lync.query(
			Lync.struct({ key = Lync.vlq() }),
			Lync.struct(
				with(
					payload(),
					{
						found = Lync.bool(),
						version = Lync.vlq(),
					}
				)
			)
		),
	}
)

local flushing = false
local started = false
const befores: { () -> () } = {}

const function is_started(): boolean
	if not started then
		started = pcall(Lync.flush, "Sync", nil)
	end

	return started
end

const function start_flushing(before: (() -> ())?)
	if before and not table.find(befores, before) then
		table.insert(befores, before)
	end

	if flushing then
		return
	end

	flushing = true
	RunService.Heartbeat:Connect(function()
		if not is_started() then
			return
		end

		for _, callback in befores do
			callback()
		end

		Lync.flush("Sync")
	end)
end

return {
	Lync = Lync,
	Net = Net :: any,
	start_flushing = start_flushing,
	is_started = is_started,
}

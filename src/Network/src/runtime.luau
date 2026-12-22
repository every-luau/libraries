--!strict

const RunService = game:GetService("RunService")

const Lync = require(script.Parent.Parent.Lync)

const namespaces: { string } = {}
local started = false

const runtime = {}

function runtime.is_server(): boolean
	return RunService:IsServer()
end

function runtime.is_started(): boolean
	return started
end

function runtime.add_namespace(name: string, definitions: any)
	Lync.define(name, definitions)
	table.insert(namespaces, name)
end

function runtime.start()
	Lync.start()
	started = true

	RunService.Heartbeat:Connect(function()
		for _, name in namespaces do
			Lync.flush(name)
		end
	end)
end

const function wrong_side(id: string, said: string, server: boolean): string
	return `{said} of "{id}" is for the {if server then "server" else "client"}`
end

function runtime.check_side(id: string, said: string, server: boolean)
	if runtime.is_server() ~= server then
		error(wrong_side(id, said, server), 3)
	end
end

function runtime.check_send(id: string, said: string, server: boolean, schema: any, value: any)
	if runtime.is_server() ~= server then
		error(wrong_side(id, said, server), 3)
	elseif not started then
		error(`{said} of "{id}" comes after Network.start`, 3)
	end

	const ok, reason = schema:check(value)
	if not ok then
		error(`"{id}" cannot send this value, {reason}`, 3)
	end
end

function runtime.check_callback(id: string, said: string, callback: any)
	if type(callback) ~= "function" then
		error(`{said} of "{id}" needs a function, got a {typeof(callback)}`, 3)
	end
end

function runtime.accepts(id: string, schema: any, value: any, player: Player?): boolean
	const ok, reason = schema:check(value)
	if ok then
		return true
	end

	if player == nil then
		warn(`[Network] "{id}" got a value that does not fit, {reason}`)
	elseif RunService:IsStudio() then
		warn(`[Network] "{id}" got a value from {player.Name} that does not fit, {reason}`)
	end

	return false
end

return table.freeze(runtime)

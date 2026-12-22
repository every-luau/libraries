--!strict

const MemoryStoreService = game:GetService("MemoryStoreService")
const RunService = game:GetService("RunService")

const Future = require(script.Parent.Parent.Future)

const mock = require("./mock")

local deciding: any = nil

const function studio_without_access(): boolean
	if not RunService:IsStudio() then
		return false
	end

	const ok, err = pcall(function()
		return MemoryStoreService:GetHashMap("EveryMatches"):GetAsync("probe")
	end)

	if ok then
		return false
	end

	const message = string.lower(tostring(err))
	for _, word in { "publish", "403", "api", "access" } do
		if string.find(message, word, 1, true) then
			return true
		end
	end

	return false
end

const function pick(use_mock: boolean?): any
	if use_mock ~= nil then
		return if use_mock then mock.shared else MemoryStoreService
	end

	if deciding == nil then
		deciding = Future.new(function(pass: (any) -> ())
			if studio_without_access() then
				warn("[Matchmaking] Studio has no MemoryStore access, the queues are kept in memory")
				pass(mock.shared)
			else
				pass(MemoryStoreService)
			end
		end)
	end

	return deciding:await()
end

return table.freeze({ pick = pick })

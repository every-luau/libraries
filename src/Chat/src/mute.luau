--!strict

const RunService = game:GetService("RunService")
const TextChatService = game:GetService("TextChatService")

const Person = require(script.Parent.Parent.Person)

const muted: { [number]: number } = {}
local mutes = 0
local watching = false

const function apply(user_id: number, can_send: boolean)
	for _, instance in TextChatService:GetDescendants() do
		if instance:IsA("TextSource") and (instance :: TextSource).UserId == user_id then
			(instance :: TextSource).CanSend = can_send
		end
	end
end

const function watch()
	if watching then
		return
	end

	watching = true
	TextChatService.DescendantAdded:Connect(function(instance)
		if instance:IsA("TextSource") and muted[(instance :: TextSource).UserId] then
			(instance :: TextSource).CanSend = false
		end
	end)
end

const function user_id_of(player: any, said: string): number
	if not RunService:IsServer() then
		error(`{said} is for the server`, 4)
	end

	Person.check(player, said, 4)
	const user_id = Person.get_user_id(player)

	if user_id == nil then
		error(`{said} needs a Player or a UserId, a User of someone who is not here has no UserId`, 4)
	end

	return user_id
end

const mute = {}

function mute.mute(player: Person.Person, seconds: number?)
	const user_id = user_id_of(player, "Chat.mute")

	if seconds ~= nil and (type(seconds) ~= "number" or seconds ~= seconds or seconds <= 0) then
		error(`Chat.mute takes a time over 0 seconds, or none to mute until unmute, got {tostring(seconds)}`, 3)
	end

	watch()
	mutes += 1
	const id = mutes

	muted[user_id] = id
	apply(user_id, false)

	if seconds and seconds ~= math.huge then
		task.delay(seconds, function()
			if muted[user_id] == id then
				muted[user_id] = nil
				apply(user_id, true)
			end
		end)
	end
end

function mute.unmute(player: Person.Person)
	const user_id = user_id_of(player, "Chat.unmute")
	if muted[user_id] == nil then
		return
	end

	muted[user_id] = nil
	apply(user_id, true)
end

function mute.is_muted(player: Person.Person): boolean
	return muted[user_id_of(player, "Chat.is_muted")] ~= nil
end

return mute

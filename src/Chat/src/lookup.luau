--!strict

const TextChatService = game:GetService("TextChatService")

const lookup = {}

function lookup.channel(name: string): TextChannel?
	for _, instance in TextChatService:GetDescendants() do
		if instance:IsA("TextChannel") and instance.Name == name then
			return instance :: TextChannel
		end
	end

	return nil
end

function lookup.folder(name: string): Folder
	const found = TextChatService:FindFirstChild(name)
	if found then
		return found :: Folder
	end

	const made = Instance.new("Folder")
	made.Name = name
	made.Parent = TextChatService

	return made
end

return lookup

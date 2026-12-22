--!strict

const Players = game:GetService("Players")
const TextChatService = game:GetService("TextChatService")

const text = require("./text")

export type TagLook = {
	text: string,
	color: Color3?,
	gradient: ColorSequence?,
	name_color: Color3?,
	text_color: Color3?,
	priority: number,
}

export type ChannelLook = {
	prefix: string?,
	color: Color3?,
}

const ATTRIBUTE = "ChatTags"

const tags: { [string]: TagLook } = {}
const channels: { [string]: ChannelLook } = {}

local installed = false

const function tags_of(source: TextSource?): { TagLook }
	const found: { TagLook } = {}

	if source == nil then
		return found
	end

	const player = Players:GetPlayerByUserId(source.UserId)
	const value = if player then player:GetAttribute(ATTRIBUTE) else nil

	if type(value) ~= "string" then
		return found
	end

	for name in string.gmatch(value, "[^,]+") do
		const look = tags[name]
		if look then
			table.insert(found, look)
		end
	end

	table.sort(found, function(a: TagLook, b: TagLook)
		if a.priority ~= b.priority then
			return a.priority > b.priority
		end

		return a.text < b.text
	end)

	return found
end

const function first(list: { TagLook }, key: string): any
	for _, look in list do
		const value = (look :: any)[key]
		if value ~= nil then
			return value
		end
	end

	return nil
end

const function compose(message: TextChatMessage): ChatWindowMessageProperties?
	const list = tags_of(message.TextSource)
	const channel = if message.TextChannel then channels[message.TextChannel.Name] else nil

	if #list == 0 and channel == nil then
		return nil
	end

	const config = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
	if config == nil then
		return nil
	end

	const properties = config:DeriveNewMessageProperties()

	const parts: { string } = {}

	if channel and channel.prefix then
		table.insert(parts, text.paint(text.escape(channel.prefix), channel.color))
	end

	for _, look in list do
		table.insert(parts, text.paint(text.escape(look.text), look.color))
	end

	if message.PrefixText ~= "" then
		table.insert(parts, text.paint(message.PrefixText, first(list, "name_color")))
	end

	properties.PrefixText = table.concat(parts, " ")

	const text_color = first(list, "text_color")
	if text_color then
		properties.TextColor3 = text_color
	end

	const gradient = first(list, "gradient")
	if gradient then
		const prefix = config:DeriveNewMessageProperties()
		const painted = Instance.new("UIGradient")

		painted.Color = gradient
		painted.Parent = prefix
		properties.PrefixTextProperties = prefix
	end

	return properties
end

const function install()
	if installed then
		return
	end

	installed = true
	TextChatService.OnChatWindowAdded = compose
end

const window = {}

window.ATTRIBUTE = ATTRIBUTE
window.compose = compose

function window.add_tag(name: string, look: TagLook)
	tags[name] = look
	install()
end

function window.add_channel(name: string, look: ChannelLook)
	channels[name] = look
	install()
end

function window.remove_channel(name: string)
	channels[name] = nil
end

return window

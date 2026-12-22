--!strict
-- A staff tag given by a rank in a group, and the commands that go with it: mute a player for a
-- while, and tell every server about an event.

local Players = game:GetService("Players")

local Chat = require("../src")

local GROUP_ID = 0
local STAFF_RANK = 200

local function is_staff(player: Player): boolean
	return player:GetRankInGroupAsync(GROUP_ID) >= STAFF_RANK
end

Chat.tag("Staff")
	:set_gradient(Color3.fromRGB(255, 120, 120), Color3.fromRGB(255, 220, 120))
	:set_text_color(Color3.fromRGB(255, 235, 235))
	:set_priority(10)
	:set_rule(is_staff)
	:build()

Chat.command("mute")
	:set_permission(is_staff)
	:add_arg("target", "player")
	:add_arg("minutes", "number", true)
	:set_callback(function(_, args)
		local minutes = args.minutes or 5
		Chat.mute(args.target, minutes * 60)
		Chat.system(`you are muted for {minutes} minutes`):send(args.target)
		return `muted {args.target.DisplayName} for {minutes} minutes`
	end)
	:build()

Chat.command("unmute")
	:set_permission(is_staff)
	:add_arg("target", "player")
	:set_callback(function(_, args)
		Chat.unmute(args.target)
		return `unmuted {args.target.DisplayName}`
	end)
	:build()

Chat.command("announce")
	:set_aliases({ "a" })
	:set_permission(is_staff)
	:add_arg("message", "text")
	:set_callback(function(_, args)
		Chat.system(args.message):set_prefix("[Announcement]"):set_color(Color3.fromRGB(255, 210, 90)):send_global()
		return nil
	end)
	:build()

Players.PlayerAdded:Connect(function(player)
	Chat.system(`welcome {player.DisplayName}!`):send(player)
end)

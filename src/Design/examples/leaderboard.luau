--!strict
-- A live list of the players, sorted by score: one row per player that stays
-- while the list is sorted again, and a panel that springs open.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Design = require(ReplicatedStorage.Packages.Design)

type Entry = { id: number, name: string, score: number }

local entries = Design.atom({} :: { Entry })
local open = Design.atom(false)

local board = Design.create "ScreenGui" {
	Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	[Design.children] = Design.create "Frame" {
		Size = UDim2.fromOffset(260, 320),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = Design.spring(Design.computed(open, function(is_open: boolean)
			return if is_open then UDim2.new(1, -10, 0.5, 0) else UDim2.new(1, 270, 0.5, 0)
		end), 18, 0.85),

		[Design.children] = {
			Design.create "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) },

			Design.keyed(entries, function(entry: Entry)
				return entry.id
			end, function(entry, index, void)
				return Design.make("TextLabel", {
					Size = UDim2.new(1, 0, 0, 28),
					Text = Design.computed(entry, function(value: Entry)
						return `{value.name}  {value.score}`
					end),
					-- the top 3 in gold, fading when a player moves in or out of it
					TextColor3 = Design.tween(Design.computed(index, function(place: number)
						return if place <= 3 then Color3.fromRGB(255, 200, 60) else Color3.fromRGB(200, 200, 200)
					end), TweenInfo.new(0.4, Enum.EasingStyle.Sine)),
				}, void)
			end),
		},
	},
}

board:listen(function() end)

-- sorting the list moves the rows, nothing is made again
local function set_scores(scores: { [Player]: number })
	local list = {}
	for player, score in scores do
		table.insert(list, { id = player.UserId, name = player.DisplayName, score = score })
	end
	table.sort(list, function(a: Entry, b: Entry): boolean
		return a.score > b.score
	end)
	entries:set(list)
end

open:set(true)
set_scores({ [Players.LocalPlayer] = 10 })

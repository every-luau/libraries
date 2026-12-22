--!strict
-- A tour of Design: state, props, special keys, actions, control flow and
-- animation, on a shop window.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Design = require(ReplicatedStorage.Packages.Design)

type Item = { id: string, name: string, price: number }

-- State: atoms you set, and streams computed from them
local coins = Design.atom(120)
local open = Design.atom(false)
local tab = Design.atom("items")
local items = Design.atom({
	{ id = "sword", name = "Sword", price = 100 },
	{ id = "bow", name = "Bow", price = 80 },
} :: { Item })
local search = Design.atom("")

local shown = Design.computed(items, search, function(list: { Item }, text: string)
	local found = {}
	for _, item in list do
		if string.find(string.lower(item.name), string.lower(text), 1, true) then
			table.insert(found, item)
		end
	end
	return found
end)

-- Context: the colors, read by the functions that build the rows
local Theme = Design.context({ text = Color3.new(1, 1, 1), accent = Color3.fromRGB(255, 200, 60) })

local function Row(item: Design.Atom<Item>, index: Design.Atom<number>, void: Design.Void): Instance
	local hovered = Design.atom(false)
	local theme = Theme:get()
	return Design.make("TextButton", {
		Size = UDim2.new(1, 0, 0, 32),
		Text = Design.computed(item, index, function(value: Item, place: number)
			return `{place}. {value.name} - {value.price}`
		end),
		-- the text fades to the accent color while hovered, and red when too expensive
		TextColor3 = Design.spring(Design.computed(item, coins, hovered, function(value: Item, money: number, is_hovered: boolean)
			if value.price > money then
				return Color3.fromRGB(255, 80, 80)
			end
			return if is_hovered then theme.accent else theme.text
		end), 25),
		[Design.event "MouseEnter"] = function()
			hovered:set(true)
		end,
		[Design.event "MouseLeave"] = function()
			hovered:set(false)
		end,
		Activated = function()
			local value = item:get()
			if coins:get() >= value.price then
				coins:decrement(value.price)
			end
		end,
		[Design.attribute "ItemId"] = Design.computed(item, function(value: Item)
			return value.id
		end),
	}, void)
end

-- [Design.children] keeps the children apart from the properties, so the
-- tables stay clean for the MixedTable lint. number keys work too
local shop = Theme:provide(Theme:get(), function()
	return Design.create "ScreenGui" {
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Design.children] = Design.create "Frame" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(320, 400),
			-- slides in and out, and keeps its speed when toggled mid way
			Position = Design.spring(Design.computed(open, function(is_open: boolean)
				return if is_open then UDim2.fromScale(0.5, 0.5) else UDim2.fromScale(0.5, 1.6)
			end), 18, 0.85),
			[Design.tags] = { "Window" },

			[Design.children] = {
				Design.create "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },

				Design.create "TextLabel" {
					Size = UDim2.new(1, 0, 0, 30),
					Text = Design.computed(coins, function(value: number)
						return `{value} coins`
					end),
				},

				Design.create "TextBox" {
					Size = UDim2.new(1, 0, 0, 30),
					PlaceholderText = "search",
					-- two way: the box writes the atom
					[Design.change "Text"] = search,
					-- an action runs once the box is built
					[Design.children] = Design.action(function(box: Instance)
						(box :: TextBox):CaptureFocus()
					end),
				},

				-- one tab or the other, the old one destroyed
				Design.switch(tab, {
					items = function(void)
						return Design.make("Frame", {
							Size = UDim2.new(1, 0, 1, -60),
							[Design.children] = {
								Design.create "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },
								-- one row per item id, kept while the list is filtered or sorted
								Design.keyed(shown, function(item: Item)
									return item.id
								end, Row),
							},
						}, void)
					end,
					empty = function()
						return Design.make("TextLabel", { Text = "nothing here" })
					end,
				}),

				-- shown only while broke
				Design.show(Design.computed(coins, function(value: number)
					return value < 50
				end), function()
					return Design.make("TextLabel", { Text = "not enough coins", TextColor3 = Color3.fromRGB(255, 80, 80) })
				end),
			},
		},
	}
end)

-- nothing exists until something listens, and it all goes once it stops
local connection = shop:listen(function() end)

-- an effect follows state without making instances
local effect = Design.effect(coins, function(value: number)
	print("coins", value)
end)

open:set(true)

task.delay(10, function()
	effect:disconnect()
	connection:disconnect()
end)

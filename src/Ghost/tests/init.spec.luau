--!nonstrict
local Lest = require("@lest")
local describe, it, expect = Lest.describe, Lest.it, Lest.expect

local roblox = require("./roblox")
local Ghost = require("../src")

local player = roblox.player

-- the message `callback` threw, without the position `error` puts in front
local function throws(callback: () -> ()): string
	local ok, err = pcall(callback)
	expect(ok).toBe(false)
	return (string.gsub(tostring(err), "^[^\n]-:%d+: ", ""))
end

-- whether `callback` threw something that contains `expected`
local function says(callback: () -> (), expected: string): boolean
	return string.find(throws(callback), expected, 1, true) ~= nil
end

-- a Model with `count` parts in it
local function model(name: string, count: number?): any
	local made = roblox.new("Model", name)
	for index = 1, count or 1 do
		roblox.new("Part", `Part{index}`, made)
	end
	return made
end

-- destroys what a test gave, and lets the client hear about it
local function clean(...: any)
	for _, instance in { ... } do
		instance:Destroy()
	end
	roblox.step()
end

describe("hide", function()
	it("keeps an instance in workspace on the server, and off the client", function()
		local part = roblox.new("Part", "Hitbox", roblox.workspace)
		roblox.step()
		expect(roblox.client_workspace:FindFirstChild("Hitbox") ~= nil).toBe(true)

		expect(Ghost.hide(part)).toBe(part)
		roblox.step()
		expect(part.Parent.ClassName).toBe("Camera")
		expect(part.Parent.Name).toBe("GhostedInstances")
		expect(part.Parent.Parent).toBe(roblox.workspace)
		expect(#roblox.client_workspace:GetChildren()).toBe(0)
		clean(part)
	end)

	it("puts everything in one Camera, and makes it again when it is gone", function()
		local first, second = roblox.new("Part"), roblox.new("Part")
		Ghost.hide(first)
		Ghost.hide(second)
		expect(first.Parent).toBe(second.Parent)

		first.Parent:Destroy()
		local third = Ghost.hide(roblox.new("Part"))
		expect(third.Parent.Parent).toBe(roblox.workspace)
		clean(third)
	end)

	it("shows an instance again once it is parented elsewhere", function()
		local part = Ghost.hide(roblox.new("Part", "Door"))
		part.Parent = roblox.workspace
		roblox.step()
		expect(roblox.client_workspace:FindFirstChild("Door") ~= nil).toBe(true)
		clean(part)
	end)

	it("throws for what it cannot hide", function()
		local dead = roblox.new("Part")
		dead:Destroy()
		expect(says(function()
			Ghost.hide(dead)
		end, "Ghost.hide cannot move Part")).toBe(true)
		expect(says(function()
			Ghost.hide("part" :: any)
		end, "Ghost.hide needs an Instance, got string")).toBe(true)
	end)
end)

describe("give", function()
	it("gives an instance the client finds by name", function()
		local marker = model("Marker", 3)
		expect(Ghost.give(player, "marker", marker)).toBe(marker)
		expect(Ghost.find("marker")).toBe(nil)

		roblox.step()
		local found = Ghost.find("marker")
		expect(found).toBe(roblox.copy_of(marker))
		expect(#found:GetDescendants()).toBe(3)
		clean(marker)
	end)

	it("takes a UserId", function()
		local marker = Ghost.give(player.UserId, "marker", model("Marker"))
		roblox.step()
		expect(Ghost.find("marker") ~= nil).toBe(true)
		clean(marker)
	end)

	it("keeps the slots through a respawn, and out of sight", function()
		local marker = Ghost.give(player, "marker", model("Marker"))
		local gui = roblox.server_gui:GetChildren()[1]
		expect(gui.ClassName).toBe("ScreenGui")
		expect(gui.ResetOnSpawn).toBe(false)
		expect(gui.Enabled).toBe(false)
		clean(marker)
	end)

	it("still follows the server after the client moved the instance", function()
		local marker = Ghost.give(player, "marker", model("Marker"))
		roblox.step()
		local copy = Ghost.find("marker")
		copy.Parent = roblox.client_workspace
		expect(Ghost.find("marker")).toBe(copy)

		marker:Destroy()
		roblox.step()
		expect(Ghost.find("marker")).toBe(nil)
		expect(copy.Parent).toBe(nil)
	end)

	it("ends when the server makes the instance public", function()
		local marker = Ghost.give(player, "marker", model("Marker"))
		roblox.step()
		marker.Parent = roblox.workspace
		roblox.step()
		expect(Ghost.find("marker")).toBe(nil)
		expect(roblox.client_workspace:FindFirstChild("Marker") ~= nil).toBe(true)
		clean(marker)
	end)

	it("refuses a name in use, and frees it at once when its instance goes", function()
		local first = Ghost.give(player, "marker", model("First"))
		expect(Ghost.give(player, "marker", first)).toBe(first)
		expect(throws(function()
			Ghost.give(player, "marker", model("Second"))
		end)).toBe("[Ghost] Alice already has an instance named marker")

		roblox.step()
		first:Destroy()
		local second = Ghost.give(player, "marker", model("Second"))
		roblox.step()
		expect(Ghost.find("marker").Name).toBe("Second")
		clean(second)
	end)

	it("renames an instance given again under another name", function()
		local marker = Ghost.give(player, "old", model("Marker"))
		roblox.step()
		Ghost.give(player, "new", marker)
		roblox.step()
		expect(Ghost.find("old")).toBe(nil)
		expect(Ghost.find("new").Name).toBe("Marker")
		clean(marker)
	end)

	it("throws for bad arguments, and leaves nothing behind", function()
		local dead = roblox.new("Part")
		dead:Destroy()
		expect(says(function()
			Ghost.give(player, "dead", dead)
		end, "Ghost.give cannot move Part")).toBe(true)
		expect(says(function()
			Ghost.give(player, "", model("Marker"))
		end, "Ghost.give needs a name, got an empty string")).toBe(true)
		expect(says(function()
			Ghost.give(player, "marker", nil :: any)
		end, "Ghost.give needs an Instance, got nil")).toBe(true)
		expect(says(function()
			Ghost.give("bob" :: any, "marker", model("Marker"))
		end, "needs a Player, a User or a UserId")).toBe(true)
		expect(says(function()
			Ghost.give(999, "marker", model("Marker"))
		end, "Ghost.give needs a player in the server, got 999")).toBe(true)
		expect(#roblox.server_gui:FindFirstChild("EveryGhost"):GetChildren()).toBe(0)
	end)
end)

describe("reveal", function()
	it("puts a hidden instance back where it was, for everyone", function()
		local map = roblox.new("Folder", "Map", roblox.workspace)
		local door = roblox.new("Part", "Door", map)
		Ghost.hide(door)
		roblox.step()
		expect(roblox.copy_of(door)).toBe(nil)

		expect(Ghost.reveal(door)).toBe(door)
		roblox.step()
		expect(door.Parent).toBe(map)
		expect(roblox.copy_of(door).Parent).toBe(roblox.copy_of(map))
		clean(map)
	end)

	it("puts a given instance back, and ends it for the player", function()
		local map = roblox.new("Folder", "Map", roblox.workspace)
		local chest = Ghost.give(player, "chest", roblox.new("Model", "Chest", map))
		roblox.step()
		expect(Ghost.find("chest") ~= nil).toBe(true)

		Ghost.reveal(chest)
		roblox.step()
		expect(chest.Parent).toBe(map)
		expect(Ghost.find("chest")).toBe(nil)
		expect(Ghost.get(player, "chest")).toBe(nil)
		clean(map)
	end)

	it("goes back to the first parent after a hide then a give", function()
		local map = roblox.new("Folder", "Map", roblox.workspace)
		local door = roblox.new("Part", "Door", map)
		Ghost.hide(door)
		Ghost.give(player, "door", door)
		Ghost.reveal(door)
		expect(door.Parent).toBe(map)
		clean(map)
	end)

	it("takes a parent, and needs one for what had none", function()
		local chest = Ghost.give(player, "chest", model("Chest"))
		expect(throws(function()
			Ghost.reveal(chest)
		end)).toBe("[Ghost] Ghost.reveal needs a parent for Chest, it had none before Ghost took it")

		Ghost.reveal(chest, roblox.workspace)
		expect(chest.Parent).toBe(roblox.workspace)
		clean(chest)
	end)

	it("refuses what Ghost does not have", function()
		local part = roblox.new("Part", "Free", roblox.workspace)
		expect(throws(function()
			Ghost.reveal(part)
		end)).toBe("[Ghost] Ghost.reveal needs an instance that Ghost has, Free is not hidden or given")
		expect(says(function()
			Ghost.reveal(Ghost.hide(part), "workspace" :: any)
		end, "Ghost.reveal needs an Instance, got string")).toBe(true)
		clean(part)
	end)
end)

describe("get", function()
	it("returns what a player was given, by name", function()
		expect(Ghost.get(player, "chest")).toBe(nil)
		local chest = Ghost.give(player, "chest", model("Chest"))
		expect(Ghost.get(player, "chest")).toBe(chest)
		expect(Ghost.get(player.UserId, "chest")).toBe(chest)
		expect(Ghost.get(999, "chest")).toBe(nil)

		chest:Destroy()
		expect(Ghost.get(player, "chest")).toBe(nil)
		roblox.step()
	end)

	it("checks its arguments", function()
		expect(says(function()
			Ghost.get(player, "")
		end, "Ghost.get needs a name, got an empty string")).toBe(true)
		expect(says(function()
			Ghost.get("bob" :: any, "chest")
		end, "needs a Player, a User or a UserId")).toBe(true)
	end)
end)

describe("client", function()
	it("resolves once every descendant is here", function()
		local future = Ghost.client("large")
		local large = Ghost.give(player, "large", model("Large", 10))
		roblox.flush()

		-- the slot, the model and some of its parts
		roblox.replicate(6)
		expect(future:get_status()).toBe("pending")
		expect(Ghost.find("large")).toBe(nil)

		roblox.replicate()
		expect(future:get_status()).toBe("resolved")
		expect(#future:unwrap():GetDescendants()).toBe(10)
		clean(large)
	end)

	it("does not wait for a Camera, which is never sent", function()
		local view = roblox.new("ViewportFrame", "View")
		roblox.new("Camera", "Camera", view)
		Ghost.give(player, "view", view)
		roblox.step()
		expect(#Ghost.client("view"):unwrap():GetChildren()).toBe(0)
		clean(view)
	end)

	it("resolves right away, and for everyone who waits", function()
		local first, second = Ghost.client("marker"), Ghost.client("marker")
		local marker = Ghost.give(player, "marker", model("Marker"))
		roblox.step()
		local copy = roblox.copy_of(marker)
		expect(first:unwrap()).toBe(copy)
		expect(second:unwrap()).toBe(copy)
		expect(Ghost.client("marker"):unwrap()).toBe(copy)
		clean(marker)
	end)
end)

describe("get_folder", function()
	it("makes one Folder in workspace, and again once it is gone", function()
		local folder = Ghost.get_folder()
		expect(folder.ClassName).toBe("Folder")
		expect(folder.Name).toBe("GhostedInstances")
		expect(Ghost.get_folder()).toBe(folder)

		folder:Destroy()
		local again = Ghost.get_folder()
		expect(again ~= folder).toBe(true)
		expect(again.Parent).toBe(roblox.workspace)
		again:Destroy()
	end)

	it("is not the Camera that hides, which shares its name", function()
		local part = Ghost.hide(roblox.new("Part"))
		expect(Ghost.get_folder() ~= part.Parent).toBe(true)
		clean(part, Ghost.get_folder())
	end)
end)

describe("streaming", function()
	-- gives a marker, moves the client copy in `parent`, and returns both
	local function placed(parent: any): (any, any)
		local marker = Ghost.give(player, "marker", model("Marker"))
		roblox.step()
		local copy = Ghost.find("marker")
		copy.Parent = parent
		return marker, copy
	end

	it("warns when what was in workspace is taken out without a destroy", function()
		roblox.workspace.StreamingEnabled = true
		table.clear(roblox.warnings)
		local marker, copy = placed(roblox.workspace)
		copy.Parent = nil
		roblox.workspace.StreamingEnabled = false

		expect(#roblox.warnings).toBe(1)
		expect(roblox.warnings[1]).toBe(
			"[Ghost] marker was streamed out of workspace and will not come back: parent it to Ghost.get_folder() instead"
		)
		clean(marker)
	end)

	it("stays quiet when the server destroys it, or outside workspace", function()
		roblox.workspace.StreamingEnabled = true
		table.clear(roblox.warnings)
		local marker = placed(roblox.workspace)
		clean(marker)

		local folder = Ghost.get_folder()
		local other, copy = placed(folder)
		copy.Parent = nil
		roblox.workspace.StreamingEnabled = false

		expect(#roblox.warnings).toBe(0)
		clean(other, folder)
	end)

	it("stays quiet without StreamingEnabled", function()
		table.clear(roblox.warnings)
		local marker, copy = placed(roblox.workspace)
		copy.Parent = nil
		expect(#roblox.warnings).toBe(0)
		clean(marker)
	end)
end)

describe("observe", function()
	it("hands out a brio for each instance, killed when it leaves", function()
		local log = {}
		local first = Ghost.give(player, "quest", model("First"))
		local other = Ghost.give(player, "other", model("Other"))
		roblox.step()

		local connection = Ghost.observe("quest"):subscribe(function(brio)
			local void, marker = brio:to_void_and_value()
			local name = marker.Name
			table.insert(log, `+{name}`)
			void:add(function()
				table.insert(log, `-{name}`)
			end)
		end)
		expect(table.concat(log, " ")).toBe("+First")

		first:Destroy()
		local second = Ghost.give(player, "quest", model("Second"))
		roblox.step()
		expect(table.concat(log, " ")).toBe("+First -First +Second")

		connection:disconnect()
		expect(table.concat(log, " ")).toBe("+First -First +Second -Second")
		clean(second, other)
	end)

	it("ends everything when the ScreenGui goes away, then starts again", function()
		local marker = Ghost.give(player, "marker", model("Marker"))
		roblox.step()
		expect(Ghost.find("marker") ~= nil).toBe(true)

		roblox.server_gui:FindFirstChild("EveryGhost"):Destroy()
		roblox.step()
		expect(Ghost.find("marker")).toBe(nil)

		local again = Ghost.give(player, "marker", model("Again"))
		roblox.step()
		expect(Ghost.find("marker").Name).toBe("Again")
		clean(again)
		expect(marker.Parent).toBe(nil)
	end)
end)

describe("sides", function()
	it("throws on the wrong side", function()
		roblox.set_side("client")
		local on_client = throws(function()
			Ghost.hide(roblox.new("Part"))
		end)
		local on_client_too = throws(function()
			Ghost.give(player, "marker", roblox.new("Part"))
		end)
		roblox.set_side("server")
		local on_server = throws(function()
			Ghost.find("marker")
		end)
		roblox.set_side("client")
		local reveal_on_client = throws(function()
			Ghost.reveal(roblox.new("Part"))
		end)
		roblox.set_side("both")

		expect(on_client).toBe("[Ghost] Ghost.hide is for the server, a client gets an instance with Ghost.client")
		expect(on_client_too).toBe("[Ghost] Ghost.give is for the server, a client gets an instance with Ghost.client")
		expect(reveal_on_client).toBe("[Ghost] Ghost.reveal is for the server, a client gets an instance with Ghost.client")
		expect(on_server).toBe("[Ghost] Ghost.find is for clients, the server finds an instance with Ghost.get")
	end)

	it("checks the names the client asks for", function()
		for _, callback in { Ghost.find, Ghost.client, Ghost.observe } :: { any } do
			expect(says(function()
				callback(nil)
			end, "needs a name, got nil")).toBe(true)
		end
	end)
end)

return nil

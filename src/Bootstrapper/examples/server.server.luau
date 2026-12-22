--!strict
-- The only Script of the server: everything else is a module in Services.

local ServerScriptService = game:GetService("ServerScriptService")

local Bootstrapper = require("../src")

local services = Bootstrapper.new()
	:add(ServerScriptService:WaitForChild("Services"))
	-- specs live next to the modules, and are not part of the game
	:set_filter(function(module)
		return string.match(module.Name, "%.spec$") == nil
	end)

local ok, why = pcall(function()
	services:start():await()
end)
if ok then
	print("ready, in this order:", table.concat(services:get_order(), ", "))
else
	-- the modules that work are running, the others are in the message
	warn(why)
end

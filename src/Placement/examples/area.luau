--!strict
-- The area of a plot, required by the server and the client, so both check the same thing.

local Placement = require("../src")

return function(plot: Instance)
	return Placement.new(plot:WaitForChild("Floor") :: BasePart)
		:set_container(plot:WaitForChild("Objects"))
		:set_grid(4)
		:set_stacking(true)
		:set_height(40)
		:build()
end

--!strict
-- A speedrun board: the lowest time first, the map saved with each run, the country of each player,
-- a board on a wall that follows it, and a message for each new record.

local Players = game:GetService("Players")

local Leaderboard = require("../src")

local Speedrun = Leaderboard.new("Speedrun")
	:set_order("ascending")
	:set_min_value(10) -- under 10 seconds, the run was not real
	:set_max_scores(500)
	:set_countries(true)
	:build()

local function on_finished(player: Player, seconds: number, map: string)
	Speedrun:submit(player, seconds, { map = map }):after(function(kept)
		if not kept then
			return -- slower than their best: the board keeps the best
		end
		Speedrun:get_rank(player):after(function(rank)
			print(`{player.Name} is now #{rank}`)
		end)
	end)
end

-- The board on the wall: the first ten, redrawn when the board changes, here or on another server.
Speedrun:observe(function(scores)
	for rank = 1, math.min(10, #scores) do
		local score = scores[rank]
		print(rank, score.user_id, score.value, score.country, score.data and score.data.map)
	end
end)

-- Fires on every server when someone takes the first place.
Speedrun.record:connect(function(score)
	local player = Players:GetPlayerByUserId(score.user_id)
	print(`new record: {if player then player.Name else score.user_id} in {score.value} seconds`)
end)

Speedrun.failed:connect(function(reason, message)
	warn(`Speedrun: {reason}, {message}`)
end)

return {
	on_finished = on_finished,
}

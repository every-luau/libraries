--!strict
--[=[
	@class Leaderboard

	Leaderboard ranks players on any value saved in a DataStore, with the order you choose, extra data and countries

	a leaderboard is one DataStore key holding its scores, sorted. a value
	can be a number, ranked high or low first, or anything a DataStore holds,
	ranked by a function: a table with a time and a number of deaths, a
	string. each player has one score, the best they submitted or the latest,
	with the data you give and their country. submits made close together are
	written in one request, and each server reads what the others wrote

	```lua
	local Leaderboard = require(path.to.Leaderboard)

	local Speedrun = Leaderboard.new("Speedrun")
		:set_order("ascending")
		:set_min_value(10)
		:set_countries(true)
		:build()

	Speedrun:submit(player, 83.4, { map = "IceCave" })

	Speedrun:observe(function(scores)
		for rank, score in scores do
			print(rank, score.user_id, score.value, score.country)
		end
	end)
	```

	:::info
	OrderedDataStore ranks millions of players but holds positive integers
	only, with nothing else. a leaderboard here holds 1000 scores by default
	and up to 200 000, compressed in one key, of any value, each with its data,
	its country and when it was set
	:::
]=]

const board = require("@self/board")
const builder = require("@self/builder")

export type Score = board.Score
export type Order = board.Order
export type Keep = board.Keep
export type Reason = board.Reason
export type Leaderboard = board.Leaderboard
export type Builder = builder.Builder

--[=[
	@within Leaderboard
	@interface Score
	.user_id number -- the player
	.value any -- what they submitted
	.at number -- when, in milliseconds since 1970, to rank equal values
	.country string? -- an ISO code like `"FR"`, with [Builder:set_countries]
	.data { [string]: any }? -- what was given with the value

	one player on the board. the scores a leaderboard gives are frozen
]=]

--[=[
	@within Leaderboard
	@type Order "ascending" | "descending" | (a: Score, b: Score) -> boolean

	how scores rank, see [Builder:set_order]
]=]

--[=[
	@within Leaderboard
	@type Keep "best" | "latest"

	which score of a player stays, see [Builder:set_keep]
]=]

--[=[
	@within Leaderboard
	@type Reason "datastore" | "budget"

	why a request failed. `"datastore"`: the DataStore failed after its
	retries. `"budget"`: the request budget ran out
]=]

--[=[
	@within Leaderboard
	@function new
	@server
	@param name string -- the key of the leaderboard in the DataStore `Leaderboards`
	@param scope string? -- keeps a test place apart from the real one
	@return Builder
	@error "takes a name of 1 to 50 characters" -- the name is not a string, or is empty or too long

	returns a builder for the leaderboard named `name`. set it up, then
	[Builder:build] it

	```lua
	local Coins = Leaderboard.new("Coins"):set_keep("latest"):set_save_delay(60):build()
	```
]=]
const function new(name: string, scope: string?): Builder
	return builder.new(name, scope)
end

--[=[
	@within Leaderboard
	@function is
	@param value any
	@return boolean

	returns whether `value` is a leaderboard
]=]
const function is(value: any): boolean
	return board.is(value)
end

return table.freeze({
	new = new,
	is = is,
})

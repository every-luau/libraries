--!strict
-- The arena: puts each player in the team the queue chose, and starts without those who never came.

local Players = game:GetService("Players")
local Teams = game:GetService("Teams")

local Matchmaking = require("../src")

local PATIENCE = 45
local TEAMS = { Teams:WaitForChild("Red") :: Team, Teams:WaitForChild("Blue") :: Team }

local match = Matchmaking.get_match():await()
if not match then
	warn("this server was not made by the queue")
	return
end

local function join_team(player: Player)
	local team = Matchmaking.get_team(player):await()
	if team then
		player.Team = TEAMS[team]
		player:LoadCharacterAsync()
	end
end
Players.PlayerAdded:Connect(join_team)
for _, player in Players:GetPlayers() do
	task.spawn(join_team, player)
end

local expected = 0
for _, team in match.teams do
	expected += #team
end
local started = os.clock()
while #Players:GetPlayers() < expected and os.clock() - started < PATIENCE do
	task.wait(1)
end
print(`starting with {#Players:GetPlayers()} of {expected} players`)

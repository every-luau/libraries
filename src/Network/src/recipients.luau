--!strict

const Players = game:GetService("Players")

const Lync = require(script.Parent.Parent.Lync)
const Person = require(script.Parent.Parent.Person)

const types = require("./types")

const recipients = {}

function recipients.resolve(to: types.Recipient, said: string, level: number?): any
	const blamed = level or 3

	if typeof(to) ~= "table" then
		return Person.get_player(Person.check(to, said, blamed))
	elseif type((to :: any).has) == "function" then
		return to
	end

	const players = {}
	for _, player in to :: { types.Person } do
		const found = Person.get_player(Person.check(player, said, blamed))
		if found then
			table.insert(players, found)
		end
	end

	return players
end

function recipients.except(to: types.Recipient, said: string): any
	const excluded = recipients.resolve(to, said, 4)
	return if excluded == nil then Lync.all else Lync.except(excluded)
end

function recipients.where(predicate: (player: Player) -> boolean): { Player }
	const players = {}
	for _, player in Players:GetPlayers() do
		if predicate(player) then
			table.insert(players, player)
		end
	end

	return players
end

function recipients.in_range(position: Vector3, range: number): { Player }
	return recipients.where(function(player)
		const character = player.Character
		return character ~= nil and (character:GetPivot().Position - position).Magnitude <= range
	end)
end

return table.freeze(recipients)

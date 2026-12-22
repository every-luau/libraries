--!strict

const Person = require(script.Parent.Parent.Person)

const function list_of(players: any, said: string, level: number): { Person.Person }
	if Person.is(players) then
		return { players }
	elseif type(players) ~= "table" then
		error(`{said} needs a Player, a User, a UserId or a list of them, got {typeof(players)}`, level + 1)
	end

	const result = {}
	for index, player in players do
		if not Person.is(player) then
			error(`{said} needs a list of players, item {tostring(index)} is a {typeof(player)}`, level + 1)
		end

		table.insert(result, player)
	end

	return result
end

return table.freeze({
	list_of = list_of,
})

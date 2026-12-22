--!strict

const Players = game:GetService("Players")

const Future = require(script.Parent.Parent.Future)

type Future<T...> = Future.Future<T...>

type Prompt = {
	future: Future<boolean>,
	pass: (result: boolean) -> (),
	fail: (why: string) -> (),
}

export type Prompts = { [Player]: Prompt }

const lists: { Prompts } = {}

const prompts = {}

function prompts.new(): Prompts
	const list: Prompts = {}
	table.insert(lists, list)

	return list
end

function prompts.settle(list: Prompts, player: Player, result: boolean)
	const prompt = list[player]
	if prompt then
		list[player] = nil
		prompt.pass(result)
	end
end

function prompts.fail(list: Prompts, player: Player, why: string)
	const prompt = list[player]
	if prompt then
		list[player] = nil
		prompt.fail(`[Transaction] {why}`)
	end
end

function prompts.open(list: Prompts, player: Player, show: () -> ()): Future<boolean>
	local prompt = list[player]
	if not prompt then
		local pass, fail
		const future = Future.new(function(p: (boolean) -> (), f: (any) -> ())
			pass, fail = p, f
		end) :: any

		prompt = { future = future, pass = pass :: any, fail = fail :: any }
		list[player] = prompt
	end

	const ok, why = pcall(show)
	if not ok then
		prompts.fail(list, player, `could not show the prompt to {player.Name}: {why}`)
	end

	return Future.new(function(pass: (boolean) -> ())
		pass(prompt.future:await())
	end) :: any
end

Players.PlayerRemoving:Connect(function(player: Player)
	for _, list in lists do
		prompts.fail(list, player, `{player.Name} left before the end`)
	end
end)

return prompts

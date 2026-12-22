--!strict

const Retryer = require(script.Parent.Parent.Retryer)

export type Source = {
	name: string,
	store: any,
	key: string,
	take: () -> any,
	put_back: (new: any) -> (),
	merge: (saved: any, new: any) -> any,
	accept: (saved: any) -> (),
}

const INTERVAL = 300
const SPREAD = 60

const FIRST = 5

const function exchange(source: Source, attempts: number)
	const new = source.take()
	local result: any = nil
	const ok, why: any = Retryer.exp(0, 2, attempts, function(): any
		if new == nil then
			result = source.store:GetAsync(source.key)
			return nil
		end

		result = source.store:UpdateAsync(source.key, function(saved: any): any
			return source.merge(saved, new)
		end)

		return nil
	end)

	if ok then
		if result ~= nil then
			source.accept(result)
		end
	else
		if new ~= nil then
			source.put_back(new)
		end

		warn(`[Feed] {source.name} could not be shared, trying again later: {why}`)
	end
end

const function start(source: Source)
	task.spawn(function()
		task.wait(math.random() * FIRST)
		while true do
			exchange(source, 4)
			task.wait(INTERVAL + math.random() * SPREAD)
		end
	end)

	game:BindToClose(function()
		exchange(source, 2)
	end)
end

return table.freeze({ start = start, exchange = exchange })

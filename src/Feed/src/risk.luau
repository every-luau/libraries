--!strict

const fun = require("./fun")

export type Model = {
	weights: { number },
	seen: number,
}

export type Moment = { at: number, features: { number } }

const FEATURES = 7

const START = { -2.6, 2.2, 3, 2, 0.8, 0.9, 0.5 }

const RATE = 0.05
const SLOWEST_RATE = 0.005
const PULL = 0.0005

const risk = { FEATURES = FEATURES }

function risk.new(): Model
	return { weights = table.clone(START), seen = 0 }
end

function risk.features(state: fun.State, config: fun.Config, now: number): { number }
	const minutes = (now - state.started) / 60
	return {
		1,
		1 - state.fun,
		math.clamp(state.slow - state.fun, -0.5, 0.5),
		math.clamp((now - state.last) / config.away, 0, 1),
		math.min(state.losses, 5) / 5,
		math.exp(-minutes / 3),
		math.min(minutes / 60, 2) / 2,
	}
end

function risk.predict(model: Model, features: { number }): number
	local sum = 0
	for index, weight in model.weights do
		sum += weight * features[index]
	end

	return 1 / (1 + math.exp(-sum))
end

function risk.learn(model: Model, features: { number }, left: boolean)
	const off = (if left then 1 else 0) - risk.predict(model, features)
	const rate = math.max(RATE / math.sqrt(1 + model.seen / 500), SLOWEST_RATE)

	for index, weight in model.weights do
		model.weights[index] = weight + rate * (off * features[index] - PULL * (weight - START[index]))
	end

	model.seen += 1
end

function risk.read(value: any): Model?
	if type(value) ~= "table" or type(value.weights) ~= "table" or type(value.seen) ~= "number" then
		return nil
	end

	const weights = {}
	for index = 1, FEATURES do
		const weight = value.weights[index]
		if type(weight) ~= "number" or weight ~= weight or math.abs(weight) > 1000 then
			return nil
		end

		weights[index] = weight
	end

	return { weights = weights, seen = math.max(value.seen, 0) }
end

return risk

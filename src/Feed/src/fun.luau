--!strict

const decay = require("./decay")

type Decayed = decay.Decayed

export type Mood = "new" | "away" | "bored" | "frustrated" | "flow" | "calm"

export type Signals = {
	activity: number,
	pace: number,
	feeling: number,
	challenge: number?,
}

export type State = {
	started: number,
	last: number,
	recent: Decayed,
	usual: Decayed,
	feelings: Decayed,
	results: Decayed,
	events: number,
	matches: number,
	losses: number,
	fun: number,
	slow: number,
	updated: number,
	mood: Mood,
	wanted: Mood,
	since: number,
}

export type Config = {
	away: number,
	win_rate: number,
}

const RECENT = 45
const USUAL = 600
const FEELING = 120
const RESULTS = 900

const HALF_LIVES: { [string]: number } = { recent = RECENT, usual = USUAL, feelings = FEELING, results = RESULTS }

const WEIGHTS = { pace = 0.35, feeling = 0.4, challenge = 0.25 }

const IDLE_GRACE = 15

const NEW_TIME = 120
const NEW_EVENTS = 12

const SETTLE = 10

const FUN_HALF_LIFE = 15
const SLOW_HALF_LIFE = 120

const FLOW = 0.65
const BORED = 0.4
const SLOW_PACE = 0.3
const BAD_FEELING = 0.32
const LOSING = 3

const EASY = 0.88
const EASY_MATCHES = 6

const fun = {}

function fun.new(now: number): State
	return {
		started = now,
		last = now,
		recent = decay.new(now),
		usual = decay.new(now),
		feelings = decay.new(now),
		results = decay.new(now),
		events = 0,
		matches = 0,
		losses = 0,
		fun = 0.5,
		slow = 0.5,
		updated = now,
		mood = "new",
		wanted = "new",
		since = now,
	}
end

function fun.touch(state: State, now: number)
	state.last = math.max(state.last, now)
end

function fun.log(state: State, feeling: number, now: number)
	fun.touch(state, now)
	state.events += 1

	decay.add(state.recent, 1, 1, now, RECENT)
	decay.add(state.usual, 1, 1, now, USUAL)

	if feeling ~= 0 then
		decay.add(state.feelings, math.sign(feeling), math.abs(feeling), now, FEELING)
	end
end

function fun.log_match(state: State, won: boolean, now: number)
	fun.touch(state, now)
	state.matches += 1
	state.losses = if won then 0 else state.losses + 1

	decay.add(state.results, if won then 1 else 0, 1, now, RESULTS)
end

const function rate_of(count: Decayed, elapsed: number, half_life: number): number
	const window = half_life / math.log(2) * (1 - 0.5 ^ (math.max(elapsed, 1) / half_life))
	return count.weight / window
end

const function win_rate_of(state: State, config: Config): number
	return decay.mean(state.results, config.win_rate, 3)
end

function fun.read(state: State, config: Config, now: number): Signals
	for name, half_life in HALF_LIVES do
		decay.fade((state :: any)[name], now, half_life)
	end

	const idle = now - state.last
	const activity = 1 - math.clamp((idle - IDLE_GRACE) / math.max(config.away - IDLE_GRACE, 1), 0, 1)

	const elapsed = now - state.started
	const window = RECENT / math.log(2) * (1 - 0.5 ^ (math.max(elapsed, 1) / RECENT))
	const expected = rate_of(state.usual, elapsed, USUAL) * window
	const ratio = (state.recent.weight + 1) / (expected + 1)

	local challenge: number? = nil

	if state.matches > 0 then
		const target = config.win_rate
		const off = math.abs(win_rate_of(state, config) - target) / math.max(target, 1 - target)
		const streak = if state.losses >= 2 then 0.15 * (state.losses - 1) else 0

		challenge = math.clamp(1 - off - streak, 0, 1)
	end

	return {
		activity = activity,
		pace = 1 - math.exp(-1.05 * ratio),
		feeling = 0.5 + 0.5 * decay.mean(state.feelings, 0, 1),
		challenge = challenge,
	}
end

function fun.score(signals: Signals): number
	local sum = signals.pace * WEIGHTS.pace + signals.feeling * WEIGHTS.feeling
	local weight = WEIGHTS.pace + WEIGHTS.feeling

	if signals.challenge then
		sum += signals.challenge * WEIGHTS.challenge
		weight += WEIGHTS.challenge
	end

	return sum / weight * (0.2 + 0.8 * signals.activity)
end

const function mood_for(state: State, signals: Signals, config: Config, now: number): Mood
	if now - state.last >= config.away then
		return "away"
	elseif now - state.started < NEW_TIME and state.events < NEW_EVENTS then
		return "new"
	elseif state.losses >= LOSING or signals.feeling < BAD_FEELING then
		return "frustrated"
	elseif
		state.fun < BORED
		or signals.pace < SLOW_PACE
		or (state.matches >= EASY_MATCHES and win_rate_of(state, config) > EASY)
	then
		return "bored"
	elseif state.fun >= FLOW then
		return "flow"
	end

	return "calm"
end

function fun.update(state: State, config: Config, now: number): boolean
	const signals = fun.read(state, config, now)
	const raw = fun.score(signals)
	const passed = now - state.updated

	state.updated = now
	state.fun += (raw - state.fun) * (1 - 0.5 ^ (passed / FUN_HALF_LIFE))
	state.slow += (raw - state.slow) * (1 - 0.5 ^ (passed / SLOW_HALF_LIFE))

	const mood = mood_for(state, signals, config, now)
	if mood ~= state.wanted then
		state.wanted = mood
		state.since = now
	end

	if mood == state.mood then
		return false
	end

	if mood == "away" or state.mood == "away" or state.mood == "new" or now - state.since >= SETTLE then
		state.mood = mood
		return true
	end

	return false
end

return fun

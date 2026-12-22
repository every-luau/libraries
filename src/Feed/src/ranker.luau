--!strict

const decay = require("./decay")

type Decayed = decay.Decayed

export type Tags = { [string]: number }

export type Opinion = {
	enjoyed: Decayed,
	fatigue: Decayed,
}

export type Profile = {
	all: Decayed,
	tags: { [string]: Decayed },
	items: { [string]: Opinion },
}

export type Link = { both: number, first: number, second: number }

export type Stats = {
	items: { [string]: Decayed },
	links: { [string]: Link },
	times: { [string]: Decayed },
}

export type Config = {
	exploration: number,
	variety: number,
	memory: number,
}

export type Reasons = {
	score: number,
	quality: number,
	taste: number,
	kin: number,
	own: number?,
	curiosity: number,
	fatigue: number,
}

const STATS_MEMORY = 14 * 86400
const FATIGUE_MEMORY = 20 * 60

const NEUTRAL = 0.5

const QUALITY_STRENGTH = 10
const TASTE_STRENGTH = 3
const OWN_STRENGTH = 2
const LINK_STRENGTH = 0.2

const USUAL_TIME = 180
const TIME_STRENGTH = 3

const MOST_FATIGUE = 0.45

const SHOWN_FATIGUE = 0.25

const ranker = { STATS_MEMORY = STATS_MEMORY }

function ranker.new_profile(now: number): Profile
	return { all = decay.new(now), tags = {}, items = {} }
end

function ranker.new_stats(): Stats
	return { items = {}, links = {}, times = {} }
end

const function opinion_of(profile: Profile, id: string, now: number): Opinion
	const opinion = profile.items[id] or { enjoyed = decay.new(now), fatigue = decay.new(now) }
	profile.items[id] = opinion

	return opinion
end

const function fresh(list: { [string]: Decayed }, key: string, now: number): Decayed
	const found = list[key] or decay.new(now)
	list[key] = found

	return found
end

const function usual_of(profile: Profile): number
	return decay.mean(profile.all, NEUTRAL, TASTE_STRENGTH)
end

const function link_key(a: string, b: string): (string, boolean)
	if a < b then
		return `{a}|{b}`, true
	end

	return `{b}|{a}`, false
end

function ranker.log(profile: Profile, known: { Stats }, id: string, tags: Tags, reward: number, config: Config, now: number)
	const off = reward - usual_of(profile)
	for other, opinion in profile.items do
		if other ~= id and opinion.enjoyed.weight > 0.1 then
			const other_off = decay.mean(opinion.enjoyed, usual_of(profile), 1) - usual_of(profile)
			const key, first = link_key(id, other)

			for _, stats in known do
				const link = stats.links[key] or { both = 0, first = 0, second = 0 }
				stats.links[key] = link

				link.both += off * other_off
				link.first += (if first then off else other_off) ^ 2
				link.second += (if first then other_off else off) ^ 2
			end
		end
	end

	decay.add(profile.all, reward, 1, now, config.memory)
	for tag, weight in tags do
		decay.add(fresh(profile.tags, tag, now), reward, weight, now, config.memory)
	end

	const opinion = opinion_of(profile, id, now)
	decay.add(opinion.enjoyed, reward, 1, now, config.memory)
	decay.add(opinion.fatigue, 1, 1, now, FATIGUE_MEMORY)

	for _, stats in known do
		decay.add(fresh(stats.items, id, now), reward, 1, now, STATS_MEMORY)
	end
end

function ranker.log_time(known: { Stats }, id: string, seconds: number, now: number): number
	const times = known[1].times[id]
	const usual = if times then decay.mean(times, USUAL_TIME, TIME_STRENGTH) else USUAL_TIME

	for _, stats in known do
		decay.add(fresh(stats.times, id, now), seconds, 1, now, STATS_MEMORY)
	end

	return seconds / (seconds + math.max(usual, 1))
end

function ranker.log_shown(profile: Profile, id: string, now: number)
	decay.add(opinion_of(profile, id, now).fatigue, 1, SHOWN_FATIGUE, now, FATIGUE_MEMORY)
end

const function kin_of(profile: Profile, stats: Stats, id: string): number
	const usual = usual_of(profile)
	local sum, weight = 0, 0

	for other, opinion in profile.items do
		if other ~= id and opinion.enjoyed.weight > 0.1 then
			const link = stats.links[(link_key(id, other))]
			if link and link.first > 0 and link.second > 0 then
				const total = math.sqrt(link.first * link.second)
				const alike = link.both / (total + LINK_STRENGTH)

				sum += alike * (decay.mean(opinion.enjoyed, usual, 1) - usual)
				weight += math.abs(alike)
			end
		end
	end

	return if weight > 0 then sum / (weight + 0.5) else 0
end

function ranker.explain(profile: Profile, stats: Stats, id: string, tags: Tags, config: Config, now: number): Reasons
	const usual = usual_of(profile)

	local all_sum, all_weight = 0, 0
	for _, item in stats.items do
		all_sum += item.sum
		all_weight += item.weight
	end

	const average = (all_sum + NEUTRAL * QUALITY_STRENGTH) / (all_weight + QUALITY_STRENGTH)
	const known = stats.items[id]
	const quality = if known then decay.mean(known, average, QUALITY_STRENGTH) else average

	local taste, tag_weight = 0, 0
	for tag, weight in tags do
		const opinion = profile.tags[tag]
		if opinion then
			taste += (decay.mean(opinion, usual, TASTE_STRENGTH) - usual) * weight
		end

		tag_weight += weight
	end

	taste = if tag_weight > 0 then taste / tag_weight else 0

	const kin = kin_of(profile, stats, id)
	local expected = math.clamp(quality + taste + kin, 0, 1)

	const opinion = profile.items[id]
	local tried, own, fatigue = 0, nil :: number?, 0

	if opinion then
		const enjoyed = table.clone(opinion.enjoyed)
		decay.fade(enjoyed, now, config.memory)
		tried = enjoyed.weight

		if tried > 0.1 then
			own = enjoyed.sum / enjoyed.weight
			expected = decay.mean(enjoyed, expected, OWN_STRENGTH)
		end

		const tired = table.clone(opinion.fatigue)
		decay.fade(tired, now, FATIGUE_MEMORY)
		fatigue = MOST_FATIGUE * (1 - math.exp(-tired.weight))
	end

	const count = if known then known.weight else 0
	const unknown = math.min(math.sqrt(math.log(1 + all_weight) / (1 + count)), 1)
	const curiosity = config.exploration * (0.5 * unknown + 0.5 / math.sqrt(1 + tried))

	return {
		score = expected + curiosity - fatigue,
		quality = quality,
		taste = taste,
		kin = kin,
		own = own,
		curiosity = curiosity,
		fatigue = fatigue,
	}
end

function ranker.likeness(a: Tags, b: Tags): number
	local both, one, two = 0, 0, 0
	for tag, weight in a do
		both += weight * (b[tag] or 0)
		one += weight * weight
	end

	for _, weight in b do
		two += weight * weight
	end

	return if one > 0 and two > 0 then both / math.sqrt(one * two) else 0
end

function ranker.rank(
	profile: Profile,
	stats: Stats,
	items: { [string]: Tags },
	count: number,
	config: Config,
	now: number
): { string }
	const left = {}
	for id, tags in items do
		table.insert(left, {
			id = id,
			tags = tags,
			score = ranker.explain(profile, stats, id, tags, config, now).score,
			close = 0,
		})
	end

	table.sort(left, function(a: any, b: any): boolean
		return a.id < b.id
	end)

	const list = {}
	while #list < count and #left > 0 do
		local best, at = -math.huge, 1
		for index, item in left do
			const score = item.score - config.variety * item.close
			if score > best then
				best, at = score, index
			end
		end

		const chosen = table.remove(left, at) :: any
		table.insert(list, chosen.id)

		for _, item in left do
			item.close = math.max(item.close, ranker.likeness(item.tags, chosen.tags))
		end
	end

	return list
end

function ranker.read_profile(value: any, now: number): Profile
	const profile = ranker.new_profile(now)

	if type(value) ~= "table" then
		return profile
	end

	profile.all = decay.read(value.all) or profile.all
	for tag, opinion in (if type(value.tags) == "table" then value.tags else {}) :: { [any]: any } do
		profile.tags[tag] = decay.read(opinion) :: any
	end

	for id, saved in (if type(value.items) == "table" then value.items else {}) :: { [any]: any } do
		const enjoyed = if type(saved) == "table" then decay.read(saved.enjoyed) else nil
		const fatigue = if type(saved) == "table" then decay.read(saved.fatigue) else nil

		if enjoyed and fatigue then
			profile.items[id] = { enjoyed = enjoyed, fatigue = fatigue }
		end
	end

	return profile
end

function ranker.add_stats(stats: Stats, value: any, now: number)
	if type(value) ~= "table" then
		return
	end

	for _, name in { "items", "times" } do
		for id, saved in (if type(value[name]) == "table" then value[name] else {}) :: { [any]: any } do
			const other = decay.read(saved)
			if other then
				const mine = fresh((stats :: any)[name], id, other.at)
				decay.fade(mine, now, STATS_MEMORY)
				decay.fade(other, now, STATS_MEMORY)

				mine.sum += other.sum
				mine.weight += other.weight
			end
		end
	end

	for key, saved in (if type(value.links) == "table" then value.links else {}) :: { [any]: any } do
		if
			type(saved) == "table"
			and type(saved.both) == "number"
			and type(saved.first) == "number"
			and type(saved.second) == "number"
		then
			const mine = stats.links[key] or { both = 0, first = 0, second = 0 }
			stats.links[key] = mine

			mine.both += saved.both
			mine.first += saved.first
			mine.second += saved.second
		end
	end
end

return ranker

--!strict
-- The words and separators of every locale Format knows.
--
-- Separators, compact scales and percent signs follow CLDR. Ordinals, time
-- words and plural rules come from the clienttranslator and time packages of
-- Nevermore (https://github.com/Quenty/NevermoreEngine), under its license:
--
--   MIT License, Copyright (c) 2014-2026 James Onnen (Quenty)
--
--   Permission is hereby granted, free of charge, to any person obtaining a
--   copy of this software and associated documentation files (the "Software"),
--   to deal in the Software without restriction, including without limitation
--   the rights to use, copy, modify, merge, publish, distribute, sublicense,
--   and/or sell copies of the Software, and to permit persons to whom the
--   Software is furnished to do so, subject to the following conditions: the
--   above copyright notice and this permission notice shall be included in all
--   copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED
--   "AS IS", WITHOUT WARRANTY OF ANY KIND.

const NBSP = "\u{A0}"

export type Phrase = string | { read one: string, read other: string } | (amount: number, text: string) -> string

export type Scale = { read base: number, read symbol: string }

export type Units = {
	days: Phrase,
	hours: Phrase,
	minutes: Phrase,
	seconds: Phrase,
}

export type Relative = {
	future: string,
	past: string,
	seconds: string,
	minute: string,
	minutes: Phrase,
	hour: string,
	hours: Phrase,
	day: string,
	days: Phrase,
	month: string,
	months: Phrase,
	year: string,
	years: Phrase,
}

export type Locale = {
	decimal: string,
	group: string,
	min_group: number,
	indian: boolean,
	scales: { Scale },
	extend: boolean,
	space: string,
	percent_before: string,
	percent_after: string,
	ordinal: (amount: number, text: string) -> string,
	list_separator: string,
	list_last: string,
	short: Units,
	long: Units,
	relative: Relative,
}

const function scales(list: { { any } }): { Scale }
	const result: { Scale } = {}
	for _, pair in list do
		table.insert(result, table.freeze({ base = pair[1] :: number, symbol = pair[2] :: string }))
	end

	return table.freeze(result)
end

const ENGLISH_SCALES = scales({
	{ 1e3, "K" },
	{ 1e6, "M" },
	{ 1e9, "B" },
	{ 1e12, "T" },
	{ 1e15, "Qa" },
	{ 1e18, "Qi" },
	{ 1e21, "Sx" },
	{ 1e24, "Sp" },
	{ 1e27, "Oc" },
	{ 1e30, "No" },
	{ 1e33, "Dc" },
	{ 1e36, "Ud" },
	{ 1e39, "Dd" },
	{ 1e42, "Td" },
	{ 1e45, "Qad" },
	{ 1e48, "Qid" },
	{ 1e51, "Sxd" },
	{ 1e54, "Spd" },
	{ 1e57, "Ocd" },
	{ 1e60, "Nod" },
	{ 1e63, "Vg" },
})

const function prefixed(prefix: string): (number, string) -> string
	return function(_amount: number, text: string): string
		return prefix .. text
	end
end

const function suffixed(suffix: string): (number, string) -> string
	return function(_amount: number, text: string): string
		return text .. suffix
	end
end

const function english_ordinal(amount: number, text: string): string
	const hundreds = amount % 100
	if hundreds >= 11 and hundreds <= 13 then
		return text .. "th"
	end

	const ones = amount % 10
	if ones == 1 then
		return text .. "st"
	elseif ones == 2 then
		return text .. "nd"
	elseif ones == 3 then
		return text .. "rd"
	end

	return text .. "th"
end

const function french_ordinal(amount: number, text: string): string
	return text .. (if amount == 1 then "er" else "e")
end

const function russian(one: string, few: string, many: string): Phrase
	return function(amount: number, text: string): string
		const tens = amount % 100
		const ones = amount % 10

		if ones == 1 and tens ~= 11 then
			return text .. NBSP .. one
		elseif ones >= 2 and ones <= 4 and (tens < 10 or tens >= 20) then
			return text .. NBSP .. few
		end

		return text .. NBSP .. many
	end
end

const function polish(one: string, few: string, many: string): Phrase
	return function(amount: number, text: string): string
		if amount == 1 then
			return text .. NBSP .. one
		end

		const tens = amount % 100
		const ones = amount % 10

		if ones >= 2 and ones <= 4 and (tens < 10 or tens >= 20) then
			return text .. NBSP .. few
		end

		return text .. NBSP .. many
	end
end

const function pair(one: string, other: string): Phrase
	return table.freeze({ one = one, other = other })
end

const ENGLISH_SHORT: Units = { days = "%dd", hours = "%dh", minutes = "%dm", seconds = "%ds" }

const ENGLISH: Locale = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = ENGLISH_SCALES,
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = english_ordinal,
	list_separator = ", ",
	list_last = " and ",
	short = ENGLISH_SHORT,
	long = {
		days = pair("%d day", "%d days"),
		hours = pair("%d hour", "%d hours"),
		minutes = pair("%d minute", "%d minutes"),
		seconds = pair("%d second", "%d seconds"),
	},
	relative = {
		future = "in %s",
		past = "%s ago",
		seconds = "a few seconds",
		minute = "a minute",
		minutes = "%d minutes",
		hour = "an hour",
		hours = "%d hours",
		day = "a day",
		days = "%d days",
		month = "a month",
		months = "%d months",
		year = "a year",
		years = "%d years",
	},
}

const LOCALES: { [string]: Locale } = {}

LOCALES.en = ENGLISH

const INDIAN = table.clone(ENGLISH)
INDIAN.indian = true
INDIAN.scales = scales({ { 1e3, "K" }, { 1e5, "L" }, { 1e7, "Cr" } })
INDIAN.extend = true
LOCALES["en-in"] = INDIAN

LOCALES.es = {
	decimal = ",",
	group = ".",
	min_group = 2,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "mil" }, { 1e6, NBSP .. "M" }, { 1e9, NBSP .. "mil" .. NBSP .. "M" }, { 1e12, NBSP .. "B" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = NBSP .. "%",
	ordinal = suffixed("º"),
	list_separator = ", ",
	list_last = " y ",
	short = { days = "%dd", hours = "%dh", minutes = "%dmin", seconds = "%ds" },
	long = {
		days = pair("%d día", "%d días"),
		hours = pair("%d hora", "%d horas"),
		minutes = pair("%d minuto", "%d minutos"),
		seconds = pair("%d segundo", "%d segundos"),
	},
	relative = {
		future = "en %s",
		past = "hace %s",
		seconds = "unos segundos",
		minute = "un minuto",
		minutes = "%d minutos",
		hour = "una hora",
		hours = "%d horas",
		day = "un día",
		days = "%d días",
		month = "un mes",
		months = "%d meses",
		year = "un año",
		years = "%d años",
	},
}

LOCALES.fr = {
	decimal = ",",
	group = NBSP,
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "k" }, { 1e6, NBSP .. "M" }, { 1e9, NBSP .. "Md" }, { 1e12, NBSP .. "Bn" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = NBSP .. "%",
	ordinal = french_ordinal,
	list_separator = ", ",
	list_last = " et ",
	short = { days = "%dj", hours = "%dh", minutes = "%dmin", seconds = "%ds" },
	long = {
		days = pair("%d jour", "%d jours"),
		hours = pair("%d heure", "%d heures"),
		minutes = pair("%d minute", "%d minutes"),
		seconds = pair("%d seconde", "%d secondes"),
	},
	relative = {
		future = "dans %s",
		past = "il y a %s",
		seconds = "quelques secondes",
		minute = "une minute",
		minutes = "%d minutes",
		hour = "une heure",
		hours = "%d heures",
		day = "un jour",
		days = "%d jours",
		month = "un mois",
		months = "%d mois",
		year = "un an",
		years = "%d ans",
	},
}

LOCALES.de = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "Tsd." }, { 1e6, NBSP .. "Mio." }, { 1e9, NBSP .. "Mrd." }, { 1e12, NBSP .. "Bio." } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = NBSP .. "%",
	ordinal = suffixed("."),
	list_separator = ", ",
	list_last = " und ",
	short = ENGLISH_SHORT,
	long = {
		days = pair("%d Tag", "%d Tage"),
		hours = pair("%d Stunde", "%d Stunden"),
		minutes = pair("%d Minute", "%d Minuten"),
		seconds = pair("%d Sekunde", "%d Sekunden"),
	},
	relative = {
		future = "in %s",
		past = "vor %s",
		seconds = "ein paar Sekunden",
		minute = "einer Minute",
		minutes = "%d Minuten",
		hour = "einer Stunde",
		hours = "%d Stunden",
		day = "einem Tag",
		days = "%d Tagen",
		month = "einem Monat",
		months = "%d Monaten",
		year = "einem Jahr",
		years = "%d Jahren",
	},
}

LOCALES.pt = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "mil" }, { 1e6, NBSP .. "mi" }, { 1e9, NBSP .. "bi" }, { 1e12, NBSP .. "tri" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = suffixed("º"),
	list_separator = ", ",
	list_last = " e ",
	short = { days = "%dd", hours = "%dh", minutes = "%dmin", seconds = "%ds" },
	long = {
		days = pair("%d dia", "%d dias"),
		hours = pair("%d hora", "%d horas"),
		minutes = pair("%d minuto", "%d minutos"),
		seconds = pair("%d segundo", "%d segundos"),
	},
	relative = {
		future = "em %s",
		past = "há %s",
		seconds = "poucos segundos",
		minute = "um minuto",
		minutes = "%d minutos",
		hour = "uma hora",
		hours = "%d horas",
		day = "um dia",
		days = "%d dias",
		month = "um mês",
		months = "%d meses",
		year = "um ano",
		years = "%d anos",
	},
}

LOCALES.it = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "mila" }, { 1e6, NBSP .. "Mln" }, { 1e9, NBSP .. "Mrd" }, { 1e12, NBSP .. "Bln" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = suffixed("º"),
	list_separator = ", ",
	list_last = " e ",
	short = { days = "%dg", hours = "%dh", minutes = "%dmin", seconds = "%ds" },
	long = {
		days = pair("%d giorno", "%d giorni"),
		hours = pair("%d ora", "%d ore"),
		minutes = pair("%d minuto", "%d minuti"),
		seconds = pair("%d secondo", "%d secondi"),
	},
	relative = {
		future = "tra %s",
		past = "%s fa",
		seconds = "qualche secondo",
		minute = "un minuto",
		minutes = "%d minuti",
		hour = "un’ora",
		hours = "%d ore",
		day = "un giorno",
		days = "%d giorni",
		month = "un mese",
		months = "%d mesi",
		year = "un anno",
		years = "%d anni",
	},
}

LOCALES.ru = {
	decimal = ",",
	group = NBSP,
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "тыс." }, { 1e6, NBSP .. "млн" }, { 1e9, NBSP .. "млрд" }, { 1e12, NBSP .. "трлн" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = NBSP .. "%",
	ordinal = suffixed("-й"),
	list_separator = ", ",
	list_last = " и ",
	short = { days = "%d" .. NBSP .. "д", hours = "%d" .. NBSP .. "ч", minutes = "%d" .. NBSP .. "мин", seconds = "%d" .. NBSP .. "с" },
	long = {
		days = russian("день", "дня", "дней"),
		hours = russian("час", "часа", "часов"),
		minutes = russian("минута", "минуты", "минут"),
		seconds = russian("секунда", "секунды", "секунд"),
	},
	relative = {
		future = "через %s",
		past = "%s назад",
		seconds = "несколько секунд",
		minute = "минуту",
		minutes = russian("минуту", "минуты", "минут"),
		hour = "час",
		hours = russian("час", "часа", "часов"),
		day = "день",
		days = russian("день", "дня", "дней"),
		month = "месяц",
		months = russian("месяц", "месяца", "месяцев"),
		year = "год",
		years = russian("год", "года", "лет"),
	},
}

LOCALES.pl = {
	decimal = ",",
	group = NBSP,
	min_group = 2,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "tys." }, { 1e6, NBSP .. "mln" }, { 1e9, NBSP .. "mld" }, { 1e12, NBSP .. "bln" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = suffixed("."),
	list_separator = ", ",
	list_last = " i ",
	short = ENGLISH_SHORT,
	long = {
		days = polish("dzień", "dni", "dni"),
		hours = polish("godzina", "godziny", "godzin"),
		minutes = polish("minuta", "minuty", "minut"),
		seconds = polish("sekunda", "sekundy", "sekund"),
	},
	relative = {
		future = "za %s",
		past = "%s temu",
		seconds = "kilka sekund",
		minute = "minutę",
		minutes = polish("minutę", "minuty", "minut"),
		hour = "godzinę",
		hours = polish("godzinę", "godziny", "godzin"),
		day = "1 dzień",
		days = "%d dni",
		month = "miesiąc",
		months = polish("miesiąc", "miesiące", "miesięcy"),
		year = "rok",
		years = polish("rok", "lata", "lat"),
	},
}

LOCALES.tr = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "B" }, { 1e6, NBSP .. "Mn" }, { 1e9, NBSP .. "Mr" }, { 1e12, NBSP .. "Tn" } }),
	extend = true,
	space = NBSP,
	percent_before = "%",
	percent_after = "",
	ordinal = suffixed("."),
	list_separator = ", ",
	list_last = " ve ",
	short = ENGLISH_SHORT,
	long = { days = "%d gün", hours = "%d saat", minutes = "%d dakika", seconds = "%d saniye" },
	relative = {
		future = "%s sonra",
		past = "%s önce",
		seconds = "birkaç saniye",
		minute = "bir dakika",
		minutes = "%d dakika",
		hour = "bir saat",
		hours = "%d saat",
		day = "bir gün",
		days = "%d gün",
		month = "bir ay",
		months = "%d ay",
		year = "bir yıl",
		years = "%d yıl",
	},
}

LOCALES.id = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "rb" }, { 1e6, NBSP .. "jt" }, { 1e9, NBSP .. "M" }, { 1e12, NBSP .. "T" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("ke-"),
	list_separator = ", ",
	list_last = " dan ",
	short = ENGLISH_SHORT,
	long = { days = "%d hari", hours = "%d jam", minutes = "%d menit", seconds = "%d detik" },
	relative = {
		future = "dalam %s",
		past = "%s yang lalu",
		seconds = "beberapa detik",
		minute = "semenit",
		minutes = "%d menit",
		hour = "sejam",
		hours = "%d jam",
		day = "sehari",
		days = "%d hari",
		month = "sebulan",
		months = "%d bulan",
		year = "setahun",
		years = "%d tahun",
	},
}

LOCALES.vi = {
	decimal = ",",
	group = ".",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "N" }, { 1e6, NBSP .. "Tr" }, { 1e9, NBSP .. "T" }, { 1e12, NBSP .. "NT" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("thứ "),
	list_separator = ", ",
	list_last = " và ",
	short = ENGLISH_SHORT,
	long = { days = "%d ngày", hours = "%d giờ", minutes = "%d phút", seconds = "%d giây" },
	relative = {
		future = "%s tới",
		past = "%s trước",
		seconds = "vài giây",
		minute = "một phút",
		minutes = "%d phút",
		hour = "một giờ",
		hours = "%d giờ",
		day = "một ngày",
		days = "%d ngày",
		month = "một tháng",
		months = "%d tháng",
		year = "một năm",
		years = "%d năm",
	},
}

LOCALES.th = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = ENGLISH_SCALES,
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("ที่ "),
	list_separator = " ",
	list_last = " และ",
	short = ENGLISH_SHORT,
	long = { days = "%d วัน", hours = "%d ชั่วโมง", minutes = "%d นาที", seconds = "%d วินาที" },
	relative = {
		future = "อีก %s",
		past = "%sที่แล้ว",
		seconds = "ไม่กี่วินาที",
		minute = "1 นาที",
		minutes = "%d นาที",
		hour = "1 ชั่วโมง",
		hours = "%d ชั่วโมง",
		day = "1 วัน",
		days = "%d วัน",
		month = "1 เดือน",
		months = "%d เดือน",
		year = "1 ปี",
		years = "%d ปี",
	},
}

LOCALES.ar = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, NBSP .. "ألف" }, { 1e6, NBSP .. "مليون" }, { 1e9, NBSP .. "مليار" }, { 1e12, NBSP .. "ترليون" } }),
	extend = true,
	space = NBSP,
	percent_before = "",
	percent_after = "%",
	ordinal = suffixed(""),
	list_separator = "، ",
	list_last = " و",
	short = ENGLISH_SHORT,
	long = {
		days = pair("%d يوم", "%d أيام"),
		hours = pair("%d ساعة", "%d ساعات"),
		minutes = pair("%d دقيقة", "%d دقائق"),
		seconds = pair("%d ثانية", "%d ثوان"),
	},
	relative = {
		future = "بعد %s",
		past = "منذ %s",
		seconds = "ثانية واحدة",
		minute = "دقيقة واحدة",
		minutes = "%d دقائق",
		hour = "ساعة واحدة",
		hours = "%d ساعات",
		day = "يوم واحد",
		days = "%d أيام",
		month = "شهر واحد",
		months = "%d أشهر",
		year = "عام واحد",
		years = "%d أعوام",
	},
}

LOCALES["zh-cn"] = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, "千" }, { 1e4, "万" }, { 1e8, "亿" }, { 1e12, "万亿" } }),
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("第"),
	list_separator = "、",
	list_last = "和",
	short = { days = "%d天", hours = "%d小时", minutes = "%d分", seconds = "%d秒" },
	long = { days = "%d 天", hours = "%d 小时", minutes = "%d 分钟", seconds = "%d 秒" },
	relative = {
		future = "%s内",
		past = "%s前",
		seconds = "几秒",
		minute = "1 分钟",
		minutes = "%d 分钟",
		hour = "1 小时",
		hours = "%d 小时",
		day = "1 天",
		days = "%d 天",
		month = "1 个月",
		months = "%d 个月",
		year = "1 年",
		years = "%d 年",
	},
}

LOCALES["zh-tw"] = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, "千" }, { 1e4, "萬" }, { 1e8, "億" }, { 1e12, "兆" } }),
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("第"),
	list_separator = "、",
	list_last = "和",
	short = { days = "%d天", hours = "%d小時", minutes = "%d分", seconds = "%d秒" },
	long = { days = "%d 天", hours = "%d 小時", minutes = "%d 分鐘", seconds = "%d 秒" },
	relative = {
		future = "%s後",
		past = "%s前",
		seconds = "幾秒",
		minute = "1 分鐘",
		minutes = "%d 分鐘",
		hour = "1 小時",
		hours = "%d 小時",
		day = "1 天",
		days = "%d 天",
		month = "1 個月",
		months = "%d 個月",
		year = "1 年",
		years = "%d 年",
	},
}

LOCALES.ja = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, "千" }, { 1e4, "万" }, { 1e8, "億" }, { 1e12, "兆" }, { 1e16, "京" } }),
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("第"),
	list_separator = "、",
	list_last = "、",
	short = { days = "%d日", hours = "%d時間", minutes = "%d分", seconds = "%d秒" },
	long = { days = "%d日", hours = "%d時間", minutes = "%d分", seconds = "%d秒" },
	relative = {
		future = "%s後",
		past = "%s前",
		seconds = "数秒",
		minute = "1分",
		minutes = "%d分",
		hour = "1時間",
		hours = "%d時間",
		day = "1日",
		days = "%d日",
		month = "1ヶ月",
		months = "%dヶ月",
		year = "1年",
		years = "%d年",
	},
}

LOCALES.ko = {
	decimal = ".",
	group = ",",
	min_group = 1,
	indian = false,
	scales = scales({ { 1e3, "천" }, { 1e4, "만" }, { 1e8, "억" }, { 1e12, "조" }, { 1e16, "경" } }),
	extend = false,
	space = "",
	percent_before = "",
	percent_after = "%",
	ordinal = prefixed("제"),
	list_separator = ", ",
	list_last = " 및 ",
	short = { days = "%d일", hours = "%d시간", minutes = "%d분", seconds = "%d초" },
	long = { days = "%d일", hours = "%d시간", minutes = "%d분", seconds = "%d초" },
	relative = {
		future = "%s 후",
		past = "%s 전",
		seconds = "몇 초",
		minute = "1분",
		minutes = "%d분",
		hour = "한 시간",
		hours = "%d시간",
		day = "하루",
		days = "%d일",
		month = "한 달",
		months = "%d달",
		year = "일 년",
		years = "%d년",
	},
}

const function freeze(value: any)
	if not table.isfrozen(value) then
		table.freeze(value)
	end
end

for _, locale in LOCALES do
	freeze(locale.short)
	freeze(locale.long)
	freeze(locale.relative)
	freeze(locale)
end

const ALIASES: { [string]: string } = {
	zh = "zh-cn",
	["zh-cjv"] = "zh-cn",
	["zh-hans"] = "zh-cn",
	["zh-sg"] = "zh-cn",
	["zh-hant"] = "zh-tw",
	["zh-hk"] = "zh-tw",
	["zh-mo"] = "zh-tw",
}

const function resolve(id: string): string
	const key = string.lower((string.gsub(id, "_", "-")))
	if LOCALES[key] then
		return key
	elseif ALIASES[key] then
		return ALIASES[key]
	end

	const language = string.match(key, "^%a+") or ""
	if LOCALES[language] then
		return language
	elseif ALIASES[language] then
		return ALIASES[language]
	end

	return "en"
end

const function keys(): { string }
	const result = {}
	for key in LOCALES do
		table.insert(result, key)
	end

	table.sort(result)
	return result
end

return table.freeze({
	NBSP = NBSP,
	ENGLISH_SCALES = ENGLISH_SCALES,
	LOCALES = table.freeze(LOCALES),
	resolve = resolve,
	keys = keys,
})

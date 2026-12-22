--!strict

const function now(): number
	return DateTime.now().UnixTimestampMillis / 1000
end

return table.freeze({
	now = now,
})

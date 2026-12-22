--!strict

const clock = {}

function clock.now(): number
	return DateTime.now().UnixTimestampMillis
end

return clock

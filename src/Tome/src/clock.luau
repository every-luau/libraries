--!strict

const clock = { offset = 0 }

function clock.now(): number
	return os.time() + clock.offset
end

return clock

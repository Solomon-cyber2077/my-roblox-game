--!strict
--[[
	Runs a function and reports any error with a traceback instead of letting it
	kill the caller's loop. Every long-lived loop in the game ticks through this.

	Safe.retry runs a yielding fetch (a mesh or asset load) up to `tries` times, waiting a little longer
	before each new try: live servers lost Hollow and train meshes to a single failed fetch.
]]

local Safe = {}

function Safe.call(label: string, fn: (...any) -> ...any, ...: any): boolean
	local ok, err = (xpcall :: any)(fn, debug.traceback, ...)
	if not ok then
		warn(`[{label}] {err}`)
	end
	return ok
end

-- (ok, result) of the first try that returns a non-nil result; the last error after `tries` failures.
function Safe.retry(tries: number, fn: () -> any): (boolean, any)
	local ok, result = false, nil
	for attempt = 1, math.max(tries, 1) do
		ok, result = pcall(fn)
		if ok and result ~= nil then
			return true, result
		end
		if attempt < tries then
			task.wait(attempt)
		end
	end
	return false, result
end

return table.freeze(Safe)

--!strict
-- Only optional station decoration draws from this budget. Measure raw frame times,
-- including pauses which the movement clock would normally smooth away.
local StationBudget = {}
export type State = { slow: number, stable: number, limit: number }

function StationBudget.new(): State
	return { slow = 0, stable = 0, limit = 12 }
end

function StationBudget.step(state: State, dt: number): number
	if dt >= 0.25 then
		state.limit = 0
		state.slow = 0
		state.stable = 0
	elseif dt > 1 / 24 then
		state.stable = 0
		state.slow += dt
		if state.slow >= 0.3 then
			state.limit = math.min(2, state.limit)
		end
	else
		state.slow = 0
		state.stable += dt
		if state.stable >= 3 then
			state.stable = 0
			state.limit = if dt <= 1 / 45 then 24 else 8
		end
	end
	if dt > 1 / 15 then
		return 0
	end
	return state.limit
end
return StationBudget

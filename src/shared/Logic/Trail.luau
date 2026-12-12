--!strict
--[[
	A player's movement and dead time, for the session recorder (Services/TelemetryService). Pure: the
	service samples the character once a second and turns what this returns into records.

	  window   every `windowSeconds`: studs moved and seconds spent standing still in that window
	  still    a stretch of standing still at least `stillMin` seconds long, reported when it ends
	  lull     seconds with no action from the player, ended by an action, a game beat (a phase change,
	           a leak) or leaving; only gaps of at least `lullMin` seconds are reported
]]

local Trail = {}

export type State = {
	windowStart: number,
	distance: number, -- studs moved this window
	stillSeconds: number, -- seconds standing still this window
	lastX: number?,
	lastY: number?,
	lastZ: number?,
	lastAt: number?,
	stillSince: number?, -- start of the current stretch of standing still
	markAt: number, -- the last action or beat
	markName: string,
}

function Trail.new(now: number): State
	return {
		windowStart = now,
		distance = 0,
		stillSeconds = 0,
		markAt = now,
		markName = "join",
	}
end

-- One position sample (nil while the player has no character). Returns the length of a stretch of
-- standing still that has just ended, when it was at least `stillMin` long.
function Trail.step(
	state: State,
	x: number?,
	y: number?,
	z: number?,
	now: number,
	stillStuds: number,
	stillMin: number
): number?
	if x == nil or y == nil or z == nil then
		state.lastX, state.lastY, state.lastZ, state.lastAt = nil, nil, nil, nil
		return Trail.endStill(state, now, stillMin)
	end
	local ended: number? = nil
	local lx, ly, lz, lastAt = state.lastX, state.lastY, state.lastZ, state.lastAt
	if lx and ly and lz and lastAt then
		local dx, dy, dz = x - lx, y - ly, z - lz
		local moved = math.sqrt(dx * dx + dy * dy + dz * dz)
		local dt = now - lastAt
		-- the train carries players: a big jump in one sample is a ride or a teleport, not walking
		if moved < stillStuds then
			state.stillSeconds += dt
			if state.stillSince == nil then
				state.stillSince = lastAt
			end
		else
			if moved <= 40 * math.max(dt, 0.1) then
				state.distance += moved
			end
			ended = Trail.endStill(state, now, stillMin)
		end
	end
	state.lastX, state.lastY, state.lastZ, state.lastAt = x, y, z, now
	return ended
end

-- Seconds the player has been standing still so far (0 when moving).
function Trail.stillFor(state: State, now: number): number
	return if state.stillSince then now - state.stillSince else 0
end

-- Ends the current stretch of standing still; returns its length when it was at least `stillMin`.
function Trail.endStill(state: State, now: number, stillMin: number): number?
	local since = state.stillSince
	state.stillSince = nil
	if since and now - since >= stillMin then
		return now - since
	end
	return nil
end

-- Closes the window when it is `windowSeconds` old (or `force`): studs moved and seconds still.
function Trail.window(state: State, now: number, windowSeconds: number, force: boolean?): (number?, number?)
	if not force and now - state.windowStart < windowSeconds then
		return nil, nil
	end
	local distance, still = state.distance, math.min(state.stillSeconds, now - state.windowStart)
	state.windowStart, state.distance, state.stillSeconds = now, 0, 0
	return distance, still
end

-- An action, a beat or leaving at `now`: returns the gap since the last action or beat, and what
-- that was, when the gap was at least `lullMin`. The new mark becomes `name`.
function Trail.mark(state: State, now: number, name: string, lullMin: number): (number?, string?)
	local gap, since = now - state.markAt, state.markName
	state.markAt, state.markName = now, name
	if gap >= lullMin then
		return gap, since
	end
	return nil, nil
end

return Trail

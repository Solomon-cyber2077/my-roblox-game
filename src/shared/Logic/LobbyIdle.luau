--!strict

-- Pure quiet-time policy. A controller owns input observation and eligibility;
-- this module only tracks one continuous quiet interval and its one-shot attempt.
local LobbyIdle = {}

export type State = {
	startedAt: number,
	delay: number,
	attempted: boolean,
	lastNow: number,
	wasEligible: boolean,
	hasSample: boolean,
}

local function finite(value: number): boolean
	return value == value and value ~= math.huge and value ~= -math.huge
end

function LobbyIdle.new(now: number, delay: number): State
	assert(finite(now), "LobbyIdle.new requires a finite time")
	assert(finite(delay) and delay >= 0, "LobbyIdle.new requires a finite non-negative delay")
	return {
		startedAt = now,
		delay = delay,
		attempted = false,
		lastNow = now,
		wasEligible = false,
		hasSample = false,
	}
end

function LobbyIdle.reset(state: State, now: number): State
	assert(finite(now), "LobbyIdle.reset requires a finite time")
	state.startedAt = now
	state.attempted = false
	state.lastNow = now
	state.wasEligible = false
	state.hasSample = true
	return state
end

function LobbyIdle.step(state: State, now: number, eligible: boolean, activeInput: boolean): boolean
	assert(finite(now), "LobbyIdle.step requires a finite time")
	if
		now < state.lastNow
		or not eligible
		or activeInput
		or (state.hasSample and eligible and not state.wasEligible)
	then
		LobbyIdle.reset(state, now)
		state.wasEligible = eligible
		state.lastNow = now
		return false
	end
	if not state.hasSample then
		state.hasSample = true
		state.startedAt = now
		state.wasEligible = eligible
		state.lastNow = now
		return false
	end
	state.lastNow = now
	state.wasEligible = eligible
	if state.attempted or now - state.startedAt < state.delay then
		return false
	end
	state.attempted = true
	return true
end

export type Hall = { HalfX: number, MinZ: number, MaxZ: number, MinY: number, MaxY: number }

-- True when a point (studs from the hall's origin) is on the Depot Hall floor: not out on the
-- track or the display road, not outside the walls.
function LobbyIdle.inHall(x: number, y: number, z: number, hall: Hall): boolean
	if not (finite(x) and finite(y) and finite(z)) then
		return false
	end
	return math.abs(x) < hall.HalfX and z > hall.MinZ and z < hall.MaxZ and y > hall.MinY and y < hall.MaxY
end

-- Moves a 0..1 envelope toward `target` linearly: a full rise takes `rise` seconds and a
-- full fall `fall` seconds; a change of direction starts from where it is.
function LobbyIdle.approach(current: number, target: number, rise: number, fall: number, dt: number): number
	if not (finite(current) and finite(target) and finite(dt)) or dt <= 0 then
		return if finite(current) then current else 0
	end
	local span = if target > current then rise else fall
	if not finite(span) or span <= 0 then
		return target
	end
	local step = dt / span
	if target > current then
		return math.min(current + step, target)
	end
	return math.max(current - step, target)
end

-- Radians the idle view has turned after `elapsed` seconds: angular speed ramps linearly
-- from still to `speed` degrees per second over `ramp` seconds, then holds.
function LobbyIdle.orbitAngle(elapsed: number, speed: number, ramp: number): number
	if not (finite(elapsed) and finite(speed) and finite(ramp)) or elapsed <= 0 then
		return 0
	end
	local rate = math.rad(speed)
	if ramp <= 0 then
		return rate * elapsed
	end
	if elapsed < ramp then
		return rate * elapsed * elapsed / (2 * ramp)
	end
	return rate * (elapsed - ramp / 2)
end

-- Radians the idle drift has turned after `elapsed` seconds. Unlike orbitAngle's linear ramp,
-- the angular speed eases in (smoothstep) over `ramp` seconds, so the view leaves rest like a
-- camera operator starting a slow pan rather than a turntable switching on. Once up to speed it
-- breathes: the speed swells and settles by +-`sway` (a share, 0 to 0.9) over `period` seconds,
-- never stopping or reversing. sway = 0 gives a steady turn at `speed` degrees per second.
function LobbyIdle.driftAngle(
	elapsed: number,
	speed: number,
	ramp: number,
	sway: number,
	period: number
): number
	if
		not (finite(elapsed) and finite(speed) and finite(ramp) and finite(sway) and finite(period))
		or elapsed <= 0
	then
		return 0
	end
	local rate = math.rad(speed)
	ramp = math.max(ramp, 0)
	if elapsed < ramp then
		local u = elapsed / ramp
		return rate * ramp * (u * u * u - u * u * u * u / 2)
	end
	local held = elapsed - ramp
	local angle = rate * (elapsed - ramp / 2)
	sway = math.clamp(sway, 0, 0.9)
	if sway > 0 and period > 0 then
		local w = 2 * math.pi / period
		angle += rate * sway * (1 - math.cos(w * held)) / w
	end
	return angle
end

-- Which way the drift turns: +1 or -1 (the sign of the yaw passed to CFrame.Angles). It picks the
-- way that first carries the camera towards the open middle of the hall (cx, cz), so the view
-- sweeps across the room instead of into the nearest wall. Camera and focus are on the same
-- plane as the centre; ties and degenerate input turn +1.
function LobbyIdle.driftSign(
	camX: number,
	camZ: number,
	focusX: number,
	focusZ: number,
	cx: number,
	cz: number
): number
	local dx, dz = camX - focusX, camZ - focusZ
	-- a positive yaw moves the camera along (dz, -dx)
	local toward = dz * (cx - camX) - dx * (cz - camZ)
	if finite(toward) and toward < 0 then
		return -1
	end
	return 1
end

return LobbyIdle

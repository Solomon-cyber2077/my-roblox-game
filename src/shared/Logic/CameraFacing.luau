--!strict

-- Pure turning for the Locked camera's body facing: the body turns to the camera's heading
-- (CameraController). Yaw is in radians about +Y, 0 looking down -Z, as CFrame.Angles(0, yaw, 0).
local CameraFacing = {}

local TAU = 2 * math.pi

-- The heading of a look vector, or nil when it points too nearly straight up or down to have one.
function CameraFacing.yaw(lookX: number, lookZ: number): number?
	if lookX * lookX + lookZ * lookZ < 1e-6 then
		return nil
	end
	return math.atan2(-lookX, -lookZ)
end

-- The signed shortest turn from `from` to `to`, in (-pi, pi].
function CameraFacing.delta(from: number, to: number): number
	local d = (to - from) % TAU
	if d > math.pi then
		d -= TAU
	end
	return d
end

-- One frame of turning toward `target`: the gap closes by 1 - e^(-rate * dt), so it is quick
-- but never snaps, and the same at any frame rate.
function CameraFacing.turn(current: number, target: number, dt: number, rate: number): number
	if dt <= 0 or rate <= 0 then
		return current
	end
	return current + CameraFacing.delta(current, target) * (1 - math.exp(-rate * dt))
end

-- One frame of a woven twin's soft pull toward the train (Config/Woven Nudge): the view's yaw eases toward
-- `target` (time constant cfg.Ease s, at most cfg.MaxRate degrees a second) only while the player moves
-- and only while the train lies more than cfg.Behind degrees off the view; inside that cone it is left
-- alone, so it never points the way home exactly and never snaps.
function CameraFacing.nudge(current: number, target: number, dt: number, moving: boolean, cfg: any): number
	if not moving or dt <= 0 then
		return current
	end
	local gap = CameraFacing.delta(current, target)
	if math.abs(gap) <= math.rad(cfg.Behind) then
		return current
	end
	local step = gap * (1 - math.exp(-dt / cfg.Ease))
	local most = math.rad(cfg.MaxRate) * dt
	return current + math.clamp(step, -most, most)
end

-- How far your own body is faded (0 solid .. 1 gone) with the view `distance` studs from your head.
function CameraFacing.bodyThin(distance: number, near: number, far: number): number
	return math.clamp((far - distance) / (far - near), 0, 1)
end

-- Whether the line a..b touches a box centred on the origin with half-size `half` (all in the box's space).
function CameraFacing.crosses(a: Vector3, b: Vector3, half: Vector3): boolean
	local enter, leave = 0, 1
	for _, axis in { "X", "Y", "Z" } do
		local from, span, h = (a :: any)[axis], (b :: any)[axis] - (a :: any)[axis], (half :: any)[axis]
		if math.abs(span) < 1e-6 then
			if math.abs(from) > h then
				return false
			end
		else
			local t0, t1 = (-h - from) / span, (h - from) / span
			enter, leave = math.max(enter, math.min(t0, t1)), math.min(leave, math.max(t0, t1))
			if enter > leave then
				return false
			end
		end
	end
	return true
end

return CameraFacing

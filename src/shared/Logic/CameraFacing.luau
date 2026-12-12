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

return CameraFacing

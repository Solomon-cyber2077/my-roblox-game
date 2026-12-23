--!strict
--[[
	When a piece of the moving world has to be drawn somewhere new. Every part that moves costs a
	phone time each frame, though most of a landscape shifts far less than the eye can see: hills a
	long way off, the line far ahead, whatever stands behind the camera. A piece is due once its
	shift since it was last placed would show as more than Tuning.Motion.EyeStep radians.

	The world slides along x. A point `ahead` studs along the line and `off` studs away from it
	turns past the eye by off / (ahead^2 + off^2) radians for every stud it slides.
]]

local EyeMotion = {}

export type Eye = {
	x: number,
	y: number,
	z: number,
	lookX: number, -- level look direction, unit length
	lookZ: number,
	half: number, -- half the view's width in radians, margin included; math.pi sees everything
}

local STEEP = 0.7 -- looking further up or down than this (the look's y) counts as seeing all round
local CLOSE = 80 -- studs along the line: this near, a piece is placed as if seen (its light, its shadow)

function EyeMotion.eye(
	x: number,
	y: number,
	z: number,
	look: { X: number, Y: number, Z: number },
	fov: number, -- degrees, top to bottom
	aspect: number,
	margin: number -- radians past the edge of the view, for a turn between two frames
): Eye
	local level = math.sqrt(look.X * look.X + look.Z * look.Z)
	local half = math.pi
	if math.abs(look.Y) < STEEP and level > 0 then
		local tall = math.tan(math.rad(fov) / 2)
		-- a tilted view reaches further round at its corners
		half = math.min(
			math.atan(tall * aspect / math.max(level - math.abs(look.Y) * tall, 0.2)) + margin,
			math.pi
		)
	end
	return {
		x = x,
		y = y,
		z = z,
		lookX = if level > 0 then look.X / level else 1,
		lookZ = if level > 0 then look.Z / level else 0,
		half = half,
	}
end

-- Studs along the line from the eye to the nearest edge of [x0, x1]; 0 alongside it.
local function ahead(eye: Eye, x0: number, x1: number): number
	return if x0 > eye.x then x0 - eye.x elseif x1 < eye.x then eye.x - x1 else 0
end

-- The most a piece spanning [x0, x1] turns past the eye per stud, in radians. It stands `near` to
-- `far` studs from the middle of the line on either side, its highest point at `top`.
function EyeMotion.turn(eye: Eye, x0: number, x1: number, near: number, far: number, top: number): number
	local dx = ahead(eye, x0, x1)
	local side = math.max(near - math.abs(eye.z), 0)
	local under = math.max(eye.y - top, 0)
	local least = math.max(math.sqrt(side * side + under * under), 1)
	local off = math.clamp(dx, least, math.max(far + math.abs(eye.z), least))
	return off / (dx * dx + off * off)
end

-- Whether any of a piece reaching `far` studs to both sides could be in view.
function EyeMotion.seen(eye: Eye, x0: number, x1: number, far: number): boolean
	local dx = ahead(eye, x0, x1)
	if dx <= CLOSE or eye.half >= math.pi then
		return true
	end
	local toward = if x0 > eye.x then eye.lookX else -eye.lookX
	local away = math.acos(math.clamp(toward, -1, 1))
	return away <= math.atan2(far + math.abs(eye.z), dx) + eye.half
end

-- Whether a piece that has slid `shift` studs since it was placed must be placed again.
function EyeMotion.due(
	eye: Eye,
	x0: number,
	x1: number,
	near: number,
	far: number,
	top: number,
	shift: number,
	step: number,
	unseen: number -- studs a piece out of view may lag
): boolean
	if not EyeMotion.seen(eye, x0, x1, far) then
		return shift >= unseen
	end
	return shift * EyeMotion.turn(eye, x0, x1, near, far, top) >= step
end

return table.freeze(EyeMotion)

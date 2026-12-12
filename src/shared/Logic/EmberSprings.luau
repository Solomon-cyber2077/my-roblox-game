--!strict
--[[
	The Ember Watcher's coat skirt, collar, flame and wax as springs (Config/EmberRig's Skirt0-9 .1/.2/.3,
	Collar.F/B/L/R, FlameBase/FlameTip and Drip1-3). Pure: HollowAnimator steps it every frame with how his hips
	and head move; the turns go over the pose through Logic/EmberPoses.overlay. Bones a rig lacks are skipped by
	the overlay, so an older rig (two links, eight columns) still runs on this.

	  skirt   ten columns of three links round his hips (column 0 at the front, counting round to his left).
	          The coat opens below the belt at the front (its lapped edge, a little to his right) and at the back
	          vent: columns 0 and 8 are the two sides of the front opening, 4 and 9 the two sides of the vent, so
	          the panels part as his thighs drive through them and flare apart at a run. Each link swings two
	          ways like a pendulum: it lags when he speeds up, slows or turns, flares on a heavy step, trails back
	          as he runs, and the upper link is pushed aside by his thighs so the coat never passes through his
	          legs. Each lower link whips after the one above it.
	  collar  four stiff flaps on his chest that bounce on each footfall and press in or flop out as he speeds
	          up or stops.
	  flame   two links from the wick: it streams back as he runs, swings after his head when he turns or
	          jerks, and gutters on its own.
	  wax     three drips on the candle's sides: small, stiff, they shiver after his head.
]]

local EmberPoses = require(script.Parent.EmberPoses)

export type Link = { x: number, z: number, vx: number, vz: number, ax: number, az: number }
export type Column = { links: { Link } }
export type State = {
	skirt: { Column },
	collar: { { phi: number, v: number } },
	flame: { Link },
	drips: { Link },
	clock: number,
}
export type Drive = {
	accel: Vector3, -- his hips' acceleration in his own frame (studs/s^2): +X right, -Z ahead
	velocity: Vector3, -- his velocity in his own frame (studs/s)
	yawRate: number, -- radians a second (positive turning left)
	yawAccel: number,
	legs: EmberPoses.Legs,
	headAccel: Vector3?, -- his head's acceleration in his own frame (the hips' if not given)
	headVelocity: Vector3?,
}

local EmberSprings = {}

local G = 196.2 -- workspace gravity, studs/s^2
local RADIUS = 1.4 -- the skirt's spread round his hips
type Def = { omega: number, zeta: number, length: number }
local LINKS: { Def } = {
	{ omega = 6.5, zeta = 0.3, length = 2.5 },
	{ omega = 8.5, zeta = 0.26, length = 1.45 },
	{ omega = 10.5, zeta = 0.22, length = 1.05 },
}
local COLLAR = { omega = 11, zeta = 0.22, length = 1.0, gain = 0.25 }
local FLAME: { Def } = {
	{ omega = 9, zeta = 0.38, length = 0.5 },
	{ omega = 13, zeta = 0.3, length = 0.5 },
}
local DRIP: Def = { omega = 16, zeta = 0.14, length = 0.4 }
local LIMITS = { 0.85, 0.5, 0.35 } -- the furthest each skirt link swings from the one above (radians)
local WHIP_LENGTH = 2.5 -- the lower links feel his acceleration as a link this long would (a heavy wool hem)
local DRAG = 0.013 -- radians the hem trails back for each stud a second he moves
local PART = 0.28 -- how far a panel beside an opening swings aside for each radian its thigh drives at it
local OPEN_RUN = 0.0045 -- radians the two sides of an opening part for each stud a second he runs
local OPEN_MAX = 0.16 -- the most they part from running alone
local ROLL = 1.1 -- how far a panel beside an opening rolls its edge out for each radian it swings aside
local ROLL_MAX = 0.45

-- each column: its bone name, its outward direction (rig axes) and which side of an opening it is (+1 the
-- panel on his left of it, -1 on his right, 0 none)
type ColumnDef = { name: string, out: Vector3, panel: number }
local COLUMNS: { ColumnDef } = {}
for c = 0, 7 do
	local angle = c * math.pi / 4
	table.insert(COLUMNS, {
		name = `Skirt{c}`,
		out = Vector3.new(-math.sin(angle), 0, -math.cos(angle)),
		panel = if c == 0 or c == 4 then 1 else 0,
	})
end
table.insert(COLUMNS, { name = "Skirt8", out = Vector3.new(0, 0, -1), panel = -1 })
table.insert(COLUMNS, { name = "Skirt9", out = Vector3.new(0, 0, 1), panel = -1 })
local COLLARS = {
	{ name = "Collar.F", out = Vector3.new(0, 0, -1) },
	{ name = "Collar.B", out = Vector3.new(0, 0, 1) },
	{ name = "Collar.L", out = Vector3.new(-1, 0, 0) },
	{ name = "Collar.R", out = Vector3.new(1, 0, 0) },
}
local DRIPS = { "Drip1", "Drip2", "Drip3" }

local function link(): Link
	return { x = 0, z = 0, vx = 0, vz = 0, ax = 0, az = 0 }
end

function EmberSprings.new(): State
	local state: State = { skirt = {}, collar = {}, flame = { link(), link() }, drips = {}, clock = 0 }
	for _ = 1, #COLUMNS do
		table.insert(state.skirt, { links = { link(), link(), link() } })
	end
	for _ = 1, #COLLARS do
		table.insert(state.collar, { phi = 0, v = 0 })
	end
	for _ = 1, #DRIPS do
		table.insert(state.drips, link())
	end
	return state
end

local function spring(
	l: Link,
	def: Def,
	tx: number,
	tz: number,
	fx: number,
	fz: number,
	dt: number,
	limit: number
)
	local w2 = def.omega * def.omega
	local d = 2 * def.zeta * def.omega
	local ax = -w2 * (l.x - tx) - d * l.vx + fx
	local az = -w2 * (l.z - tz) - d * l.vz + fz
	l.vx += ax * dt
	l.vz += az * dt
	l.x = math.clamp(l.x + l.vx * dt, -limit, limit)
	l.z = math.clamp(l.z + l.vz * dt, -limit, limit)
	l.ax, l.az = ax, az
end

-- The swing of a hanging link (x toward +X, z toward +Z: where its lower end goes) as a turn in the rig's axes.
local function turn(x: number, z: number): CFrame
	return CFrame.Angles(-z, 0, x)
end

-- The same for a link that stands up from its root (the flame): where its tip goes.
local function lean(x: number, z: number): CFrame
	return CFrame.Angles(z, 0, -x)
end

-- Steps the springs `dt` seconds on; returns each bone's turn in the rig's axes.
function EmberSprings.step(state: State, dt: number, drive: Drive): { [string]: CFrame }
	local out: { [string]: CFrame } = {}
	local steps = math.clamp(math.ceil(dt / (1 / 90)), 1, 4)
	local h = math.min(dt, 0.1) / steps
	state.clock += math.min(dt, 0.1)
	local a = drive.accel
	local vel = Vector3.new(drive.velocity.X, 0, drive.velocity.Z)
	local speed = vel.Magnitude
	local legs = drive.legs
	-- each thigh's swing as a hem displacement (radians): forward is -Z, out is away from the middle
	local thighL = Vector3.new(-math.max(legs.outL, 0), 0, -legs.forwardL)
	local thighR = Vector3.new(math.max(legs.outR, 0), 0, -legs.forwardR)
	-- a heavy step lets the coat splay for a moment; a hard landing presses it in
	local flare = math.clamp(-a.Y / G * 0.5, -0.1, 0.15) + drive.yawRate * drive.yawRate * RADIUS / G
	for c, column in state.skirt do
		local def = COLUMNS[c]
		local dir = def.out
		local tangent = Vector3.new(dir.Z, 0, -dir.X)
		-- where it hangs: trailing back as he moves, out on a flare
		local target = -vel * DRAG + dir * (flare * 0.8)
		-- a panel beside an opening: driven aside by its own thigh, the two sides parting at a run
		local own: Vector3? = nil
		if def.panel ~= 0 then
			local aside = Vector3.new(-def.panel, 0, 0) -- toward his left for the panel on his left
			own = if def.panel > 0 then thighL else thighR
			local drivesAt = if dir.Z < 0
				then math.max(-(own :: Vector3).Z, 0)
				else math.max((own :: Vector3).Z, 0)
			target += aside * (PART * drivesAt + math.min(OPEN_RUN * speed, OPEN_MAX))
		end
		-- what it feels: his acceleration (it lags), and his turning (it swings round after him)
		local length = LINKS[1].length
		local force = -Vector3.new(a.X, 0, a.Z) / length - tangent * (drive.yawAccel * RADIUS / length)
		local links = column.links
		for _ = 1, steps do
			local upper = links[1]
			spring(upper, LINKS[1], target.X, target.Z, force.X, force.Z, h, LIMITS[1])
			-- the thighs push the upper link out of their way
			local swing = Vector3.new(upper.x, 0, upper.z)
			local push = 0
			for side, thigh in { thighL, thighR } do
				local near: number
				if own then
					near = if thigh == own then 1 else 0.2
				else
					near = math.clamp(0.55 + 0.45 * (if side == 1 then -dir.X else dir.X), 0, 1)
				end
				push = math.max(push, near * (thigh:Dot(dir) * 0.85 - 0.03))
			end
			local along = swing:Dot(dir)
			if along < push then
				local fix = dir * (push - along)
				upper.x += fix.X
				upper.z += fix.Z
				local into = upper.vx * dir.X + upper.vz * dir.Z
				if into < 0 then
					upper.vx -= into * dir.X
					upper.vz -= into * dir.Z
				end
			end
			-- each lower link whips after the one above
			for k = 2, #links do
				local above = links[k - 1]
				local def2 = LINKS[k]
				local share = if k == 2 then 0.4 else 0.2
				local follow = if k == 2 then 0.35 else 0.2
				local whipX = -above.ax * follow - a.X / WHIP_LENGTH * 0.4
				local whipZ = -above.az * follow - a.Z / WHIP_LENGTH * 0.4
				spring(links[k], def2, target.X * share, target.Z * share, whipX, whipZ, h, LIMITS[k])
			end
		end
		-- the panel beside an opening rolls as it swings aside: its free edge turns out, so the panel curves
		-- instead of swinging flat
		local roll = 0
		if def.panel ~= 0 then
			local u = links[1]
			local aside = math.max(0, -def.panel * u.x) + 0.5 * math.abs(u.z)
			roll = math.min(ROLL * aside, ROLL_MAX) * def.panel * -dir.Z
		end
		for k, l in links do
			local q = turn(l.x, l.z)
			if roll ~= 0 and k > 1 then
				q *= CFrame.Angles(0, roll * (if k == 2 then 0.6 else 1), 0)
			end
			out[`{def.name}.{k}`] = q
		end
	end
	for i, flap in state.collar do
		local def = COLLARS[i]
		local drive2 = (a.Y - Vector3.new(a.X, 0, a.Z):Dot(def.out)) / COLLAR.length * COLLAR.gain
		local w2 = COLLAR.omega * COLLAR.omega
		for _ = 1, steps do
			local acc = -w2 * flap.phi - 2 * COLLAR.zeta * COLLAR.omega * flap.v + drive2
			flap.v += acc * h
			flap.phi = math.clamp(flap.phi + flap.v * h, -0.25, 0.5)
		end
		local axis = Vector3.new(0, 1, 0):Cross(def.out)
		out[def.name] = CFrame.fromAxisAngle(axis, flap.phi)
	end
	-- the flame: streams back from the way he moves, swings after his head, gutters by itself
	local ha = drive.headAccel or a
	local hv = drive.headVelocity or vel
	local t = state.clock
	local gutter = math.sin(t * 9.1) * 0.5 + math.sin(t * 15.7 + 1.3) * 0.3 + math.sin(t * 27.3 + 2.1) * 0.2
	local stream = -Vector3.new(hv.X, 0, hv.Z) * 0.03
	local fx = stream.X + 0.05 * gutter
	local fz = stream.Z + 0.04 * math.sin(t * 11.3 + 0.7)
	local flame = state.flame
	for _ = 1, steps do
		spring(
			flame[1],
			FLAME[1],
			fx * 0.5,
			fz * 0.5,
			-ha.X / FLAME[1].length * 0.06,
			-ha.Z / FLAME[1].length * 0.06,
			h,
			0.6
		)
		spring(
			flame[2],
			FLAME[2],
			fx * 0.5,
			fz * 0.5,
			-flame[1].ax * 0.3 - ha.X / FLAME[2].length * 0.05,
			-flame[1].az * 0.3 - ha.Z / FLAME[2].length * 0.05,
			h,
			0.7
		)
	end
	out.FlameBase = lean(flame[1].x, flame[1].z)
	out.FlameTip = lean(flame[2].x, flame[2].z)
	-- the drips: a shiver after his head
	for i, drip in state.drips do
		local g = 0.04 + 0.015 * i
		for _ = 1, steps do
			spring(drip, DRIP, 0, 0, -ha.X / DRIP.length * g, -ha.Z / DRIP.length * g, h, 0.18)
		end
		out[DRIPS[i]] = turn(drip.x, drip.z)
	end
	return out
end

-- Settles every link back to rest (far away, or after a teleport).
function EmberSprings.reset(state: State)
	for _, column in state.skirt do
		column.links = { link(), link(), link() }
	end
	for _, flap in state.collar do
		flap.phi, flap.v = 0, 0
	end
	state.flame = { link(), link() }
	for i in state.drips do
		state.drips[i] = link()
	end
end

-- The links' fastest swing (radians a second): the checks wait for it to settle.
function EmberSprings.restless(state: State): number
	local worst = 0
	for _, column in state.skirt do
		for _, l in column.links do
			worst = math.max(worst, math.abs(l.vx), math.abs(l.vz))
		end
	end
	return worst
end

return EmberSprings

--!strict
--[[
	The Ember Watcher's body, bone by bone (Config/EmberRig). Pure: Controllers/HollowAnimator writes the
	result into each Bone.Transform on every client, and .lune/ember.luau runs the same maths for the
	Blender preview renders.

	How a pose is made
	  Each bone's turn is written in the rig's rest axes (he faces -Z, +X is his right, +Y up) and turned into
	  that bone's own Transform here, so the poses read the same whatever way a bone was rolled in the export.
	  Legs and arms are solved two-bone (hip-knee-ankle, shoulder-elbow-wrist) toward a point, with the knee or
	  elbow kept on the side of a pole, so a foot planted on the ground stays put while the body moves over it
	  and a claw closes on the spot its prey is held at.

	The layers, all blended by weights the animator eases (no hard switches)
	  stance   his resting stance: upright, hands crossed low behind his back (the bind pose), breathing, his
	           weight drifting from one leg to the other
	  gait     walk to run by speed: the feet travel with the ground (no sliding), the hips ride as high as the
	           planted foot allows, sway over it and sink a little on each heavy heel strike; the shoulders
	           turn against the hips; at a run he pitches forward and the hands leave his back
	  look     the head leads, the neck and chest follow: on his prey, or a search that holds and moves on
	  states   alert, coil, windup and lunge, the three Brute grabs (lift, pin, reach-in), the flinch from a
	           flash with a claw over his flame, the stagger, dormant and the three emerges
	  claws    each hand's fingers curl and splay with what the hand is doing: bound still at his back, hooked and
	           flexing while he hunts, open reaching forward and hooked shut on the back-swing at a run, closed
	           on whoever he holds, splayed flat pinning them, a fist for the crush, spread over his flame
	  toes     bend up under him as the heel lifts, and take his weight kneeling
	  helpers  the joint helpers (Shoulder, Elbow, Wrist, Hip and Knee .L/.R) take half their joint's turn, so the
	           skin over a bent elbow or knee keeps its volume (EmberPoses.helpers, after any blend)
	  coat     the skirt, collar, flame and wax bones come from Logic/EmberSprings (springs driven by how he moves)
	Bones a rig lacks are skipped: the fingers, toes and helpers only move where the rig has them.
]]

local EmberRig = require(script.Parent.Parent.Config.EmberRig)

export type Pose = { [string]: CFrame }

export type Limb = {
	key: string,
	upper: string,
	lower: string,
	tip: string,
	l1: number,
	l2: number,
	u0: Vector3, -- rest direction of the upper bone (rig axes)
	v0: Vector3, -- rest direction of the lower bone
	h0: Vector3, -- the hinge axis at rest
	pole0: Vector3, -- where the knee or elbow points at rest
	tipAt: Vector3, -- the wrist or ankle at rest
	soft: boolean, -- eases into full stretch (the arms)
}

export type Finger = {
	first: string, -- the knuckle bone (the thumb's: its root in the palm)
	second: string?, -- the middle joint
	third: string?, -- the last joint, to the claw's point (older rigs: the second runs to the point)
	curl: Vector3, -- the axis it curls about (rig axes, at rest): toward the palm
	splay: Vector3?, -- the axis it spreads about, away from the middle finger
	oppose: Vector3?, -- the thumb: the axis it swings across the palm about
	share: number, -- how far it curls against the middle finger (the little finger most)
	thumb: boolean,
	order: number, -- 1 the thumb .. 5 the little finger (a Grip's `each`)
}

-- What one hand's fingers do: how far they curl (0 as bound at his back, 1 a fist, below 0 spread open), how far
-- they splay (0 .. 1), how the curl sits along them (hook: 1 tips hooked over straight knuckles, a raking claw;
-- -1 knuckles bent with the fingers straight, a flat paddle) and each finger's own share on top (thumb first).
export type Grip = { curl: number, splay: number, hook: number, each: { number } }

export type Rig = {
	order: { string },
	parent: { [string]: string },
	rest: { [string]: CFrame }, -- each bone from its parent, at rest
	world: { [string]: CFrame }, -- each bone in the rig's frame (the RootPart), at rest
	rot: { [string]: CFrame }, -- the rotation of `world`
	limbs: { [string]: Limb },
	upperOf: { [string]: Limb },
	thighs: Legs, -- the thighs' swing at rest (the coat was skinned round them there)
	fingers: { L: { Finger }, R: { Finger } },
	toes: { L: string?, R: string? },
	helpers: { { name: string, source: string } }, -- each takes half its source bone's turn
	palms: { L: Vector3?, R: Vector3? }, -- each palm's facing at rest (rig axes)
	rootHeight: number, -- the Hollow's HumanoidRootPart centre above the floor (grab holds are given from it)
}

export type Input = {
	state: string,
	elapsed: number, -- seconds in the state
	now: number, -- a clock for breath, sway and tremble
	seed: number,
	speed: number, -- horizontal speed, studs a second (eased)
	phase: number, -- the gait phase: the left heel strikes at pi/2, the right at 3pi/2
	heading: Vector3?, -- the direction he moves in, in his own frame (default straight ahead)
	hunt: number, -- 0 on patrol .. 1 hunting (eased): the hands leave his back
	lookYaw: number, -- the look, radians: positive turns left
	lookPitch: number, -- positive looks up
	lean: number, -- forward lean into acceleration (radians)
	turn: number, -- his body's lag behind the way he faces as he turns (radians, positive left)
	yawRate: number?, -- how fast he is turning (radians a second, positive left): planted feet stay put
	alert: number?, -- seconds since he caught sight of prey
	searching: number?, -- seconds since he lost them
	emerge: string?,
	windup: number, -- seconds his windup lasts
	stunned: boolean,
	coil: boolean,
	grab: string?, -- the hold (Config/Grabs id) while he has someone
	hold: Vector3?, -- where they are held, from the HumanoidRootPart
	grabTime: number,
	squeeze: number, -- 0..1 on the hold's beat
	crush: number?, -- seconds into the crush swing
	strike: number?, -- seconds since his strike at crewmates coming
	recoverSeconds: number,
	stumbleFrom: number,
	emergeSeconds: number,
	staggerSeconds: number,
	prey: Vector3?, -- the prey he is after, from the HumanoidRootPart (its own axes): the claws reach as he closes
	held: Vector3?, -- where the victim's root actually is, from the HumanoidRootPart (the claws stay on them)
	escape: number?, -- 0..1 how far the victim has torn free (their struggle and the crew's prying)
	jolt: number?, -- seconds since a tear last landed: he flinches and takes a fresh grip
	strikeDir: Vector3?, -- the way to the crewmate he strikes at, flat, from the HumanoidRootPart
	tell: number?, -- seconds he has been at a door or window, about to reach in
	pinFade: number?, -- 0..1 through the pin's fade (the death begins at 1): his raised claw draws back
	slamSeconds: number?, -- the lift driven down into the pin (Tuning.Grab.Pin.SlamSeconds)
	crushSeconds: number?, -- the crush, raise to the blow landing (Tuning.Grab.Crush.Seconds)
}

-- What the coat springs read off the legs (Logic/EmberSprings): each thigh's swing in the rig's axes.
-- (`hips`: the Hips bone as posed, in the rig's frame.) The finger springs (Logic/EmberDrive) read each hand's
-- grip, where the hand is and which way its palm faces (rig frame).
export type Legs = {
	forwardL: number,
	forwardR: number,
	outL: number,
	outR: number,
	hips: Vector3,
	gripL: Grip?,
	gripR: Grip?,
	handL: Vector3?,
	handR: Vector3?,
	palmL: Vector3?,
	palmR: Vector3?,
}

local EmberPoses = {}

local I = CFrame.identity
local PI = math.pi
local TAU = 2 * math.pi

local function A(x: number, y: number, z: number): CFrame
	return CFrame.Angles(x, y, z)
end

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function smooth(t: number): number
	t = clamp01(t)
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function v3lerp(a: Vector3, b: Vector3, t: number): Vector3
	return a + (b - a) * t
end

-- the minimum-jerk ease a swinging foot follows
local function minjerk(s: number): number
	s = clamp01(s)
	return s * s * s * (10 - 15 * s + 6 * s * s)
end

local function softmin(a: number, b: number, k: number): number
	local m = math.min(a, b)
	return m - k * math.log(math.exp((m - a) / k) + math.exp((m - b) / k))
end

-- a cheap value noise for drift: smooth, -1..1, the same for the same seed
local function wander(t: number, seed: number): number
	return (
		math.sin(t * 0.71 + seed)
		+ math.sin(t * 1.37 + seed * 1.9) * 0.6
		+ math.sin(t * 2.13 + seed * 0.7) * 0.3
	) / 1.9
end

-- A rotation whose first column is `a` and second lies toward `b`.
local function frame(a: Vector3, b: Vector3): CFrame
	local y = b - a * b:Dot(a)
	if y.Magnitude < 1e-5 then
		y = if math.abs(a.Y) < 0.9 then Vector3.yAxis - a * a.Y else Vector3.xAxis - a * a.X
	end
	y = y.Unit
	return CFrame.fromMatrix(Vector3.zero, a, y, a:Cross(y))
end

-- Rig ------------------------------------------------------------------------------------------------

local LIMBS = {
	{ key = "ArmL", upper = "UpperArm.L", lower = "LowerArm.L", tip = "Hand.L", leg = false },
	{ key = "ArmR", upper = "UpperArm.R", lower = "LowerArm.R", tip = "Hand.R", leg = false },
	{ key = "LegL", upper = "UpperLeg.L", lower = "LowerLeg.L", tip = "Foot.L", leg = true },
	{ key = "LegR", upper = "UpperLeg.R", lower = "LowerLeg.R", tip = "Foot.R", leg = true },
}

local FINGERS = {
	{ name = "Thumb", share = 0.75 },
	{ name = "Index", share = 0.9 },
	{ name = "Middle", share = 1.0 },
	{ name = "Ring", share = 1.08 },
	{ name = "Little", share = 1.18 },
}
local HELPER_FADE = { 2.2, 3.1 } -- radians from the bind over which a joint helper lets go
local HELPERS = {
	{ "Shoulder", "UpperArm" },
	{ "Elbow", "LowerArm" },
	{ "Wrist", "Hand" },
	{ "Hip", "UpperLeg" },
	{ "Knee", "LowerLeg" },
}

-- The rig from a bone list (Config/EmberRig, or read off the Bone instances), standing on a Hollow root whose
-- centre is `rootHeight` above the floor.
function EmberPoses.rig(bones: { EmberRig.Bone }?, rootHeight: number?): Rig
	local list = bones or EmberRig.bones
	local rig: Rig = {
		order = {},
		parent = {},
		rest = {},
		world = {},
		rot = {},
		limbs = {},
		upperOf = {},
		thighs = { forwardL = 0, forwardR = 0, outL = 0, outR = 0, hips = Vector3.zero },
		fingers = { L = {}, R = {} },
		palms = {},
		toes = {},
		helpers = {},
		rootHeight = rootHeight or 7.2,
	}
	for _, bone in list do
		local c = bone.cframe
		local cf = CFrame.new(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12])
		table.insert(rig.order, bone.name)
		if bone.parent then
			rig.parent[bone.name] = bone.parent
		end
		rig.rest[bone.name] = cf
		local parent = if bone.parent then rig.world[bone.parent] else I
		rig.world[bone.name] = parent * cf
		rig.rot[bone.name] = rig.world[bone.name].Rotation
	end
	for _, def in LIMBS do
		local P = rig.world[def.upper].Position
		local J = rig.world[def.lower].Position
		local T = rig.world[def.tip].Position
		local u0 = (J - P).Unit
		local v0 = (T - J).Unit
		local dir = (T - P).Unit
		local bend = (J - P) - dir * (J - P):Dot(dir)
		local pole0: Vector3
		local h0: Vector3
		if def.leg then
			-- the knees point ahead (the rest legs are near straight, so their own bend is no guide)
			pole0 = Vector3.new(0, 0, -1)
			h0 = (pole0 - dir * pole0:Dot(dir)).Unit:Cross(dir).Unit
		else
			pole0 = bend.Unit
			h0 = u0:Cross(v0).Unit
		end
		local limb: Limb = {
			key = def.key,
			upper = def.upper,
			lower = def.lower,
			tip = def.tip,
			l1 = (J - P).Magnitude,
			l2 = (T - J).Magnitude,
			u0 = u0,
			v0 = v0,
			h0 = h0,
			pole0 = pole0,
			tipAt = T,
			soft = not def.leg,
		}
		rig.limbs[def.key] = limb
		rig.upperOf[def.upper] = limb
		if def.leg then
			local sign = if def.key == "LegL" then -1 else 1
			local f = math.atan2(-u0.Z, -u0.Y)
			local o = math.atan2(sign * u0.X, -u0.Y)
			if def.key == "LegL" then
				rig.thighs.forwardL, rig.thighs.outL = f, o
			else
				rig.thighs.forwardR, rig.thighs.outR = f, o
			end
		end
	end
	-- the claws: each finger's curl and splay axes from where its bones rest, the palms facing out (+Z) at rest
	for _, side in { "L", "R" } do
		local hand = rig.world["Hand." .. side]
		local middle = rig.world["Middle1." .. side]
		local index = rig.world["Index1." .. side]
		local little = rig.world["Little1." .. side]
		if hand and middle and index and little then
			local along = (middle.Position - hand.Position).Unit
			local across = (index.Position - little.Position).Unit
			local palm = along:Cross(across).Unit
			if palm.Z < 0 then
				palm = -palm
			end
			rig.palms[side] = palm
			for order, def in FINGERS do
				local first = def.name .. "1." .. side
				local second = def.name .. "2." .. side
				local third = def.name .. "3." .. side
				local p1 = rig.world[first]
				local p2 = rig.world[second]
				if p1 and p2 then
					local d = (p2.Position - p1.Position).Unit
					local splay: Vector3? = nil
					if def.name ~= "Middle" and def.name ~= "Thumb" then
						local off = p1.Position - middle.Position
						off -= d * off:Dot(d) + palm * off:Dot(palm)
						if off.Magnitude > 1e-3 then
							splay = d:Cross(off.Unit).Unit
						end
					end
					local oppose: Vector3? = nil
					if def.name == "Thumb" then
						-- it swings across the palm about the hand's length
						oppose = if along:Cross(d):Dot(palm) > 0 then along else -along
					end
					table.insert(rig.fingers[side], {
						first = first,
						second = second,
						third = if rig.world[third] then third else nil,
						curl = d:Cross(palm).Unit,
						splay = splay,
						oppose = oppose,
						share = def.share,
						thumb = def.name == "Thumb",
						order = order,
					})
				end
			end
		end
		if rig.world["Toe." .. side] then
			rig.toes[side] = "Toe." .. side
		end
	end
	for _, pair in HELPERS do
		for _, side in { "L", "R" } do
			local name, source = pair[1] .. "." .. side, pair[2] .. "." .. side
			if rig.world[name] and rig.world[source] then
				table.insert(rig.helpers, { name = name, source = source })
			end
		end
	end
	return rig
end

-- How much of its joint's turn a helper takes: half, easing to none as the joint nears a half turn from the
-- bind (there "half" has two answers a half turn apart, and the skin must not flip from one to the other).
function EmberPoses.helperShare(angle: number): number
	return 0.5 * (1 - smooth((angle - HELPER_FADE[1]) / (HELPER_FADE[2] - HELPER_FADE[1])))
end

-- Each joint helper beside its source bone (same parent, same rest): it takes about half the source's turn.
function EmberPoses.helpers(rig: Rig, pose: Pose)
	for _, h in rig.helpers do
		local t = pose[h.source]
		if t then
			local axis, angle = t:ToAxisAngle()
			if angle > PI then -- the same turn the short way round
				axis, angle = -axis, TAU - angle
			end
			local share = EmberPoses.helperShare(angle)
			pose[h.name] = CFrame.new(t.Position * share) * CFrame.fromAxisAngle(axis, angle * share)
		end
	end
end

-- Solving ------------------------------------------------------------------------------------------------

local ARM_SOFT = 0.93 -- an arm straightens softly past this share of its full reach

type Reach = {
	target: Vector3, -- the wrist or ankle, in the rig's frame (or the chest's, below)
	pole: Vector3, -- the way the elbow or knee points
	chest: boolean?, -- target and pole move with his chest (the hands at his back)
	tip: CFrame?, -- the hand or foot's own turn in the rig's axes (absolute), else `tipRel`
	tipRel: CFrame?, -- its turn from the forearm or shin
	weight: number?, -- 1 by default
	from: Reach?, -- on its way from this reach (any frame), `mix` of the way along, round the outside of him
	to: Reach?, -- ... to this one (itself a blend, maybe): target, pole and chest above are its own
	mix: number?,
	side: number?,
}

type Spec = {
	rel: { [string]: CFrame }, -- turns from the parent, rig axes
	move: { [string]: Vector3 }, -- shifts from the parent, rig axes
	reach: { [string]: Reach },
}

-- How far the last solve's wrists and ankles fell short of their targets (studs; the checks read it), by limb.
local shortfalls: { [string]: number } = {}

function EmberPoses.shortfall(limb: string?): number
	if limb then
		return shortfalls[limb] or 0
	end
	local worst = 0
	for _, value in shortfalls do
		worst = math.max(worst, value)
	end
	return worst
end

local function solveLimb(
	rig: Rig,
	limb: Limb,
	parentA: CFrame,
	chestA: CFrame?,
	reach: Reach,
	T: Pose,
	W: Pose
)
	local parentRot = rig.rot[rig.parent[limb.upper]]
	local gParent = parentA.Rotation * parentRot:Inverse()
	local P = (parentA * rig.rest[limb.upper]).Position
	local toChest = if chestA then chestA * rig.world.Chest:Inverse() else I
	local function place(r: Reach): (Vector3, Vector3)
		if r.chest then
			return toChest * r.target, toChest:VectorToWorldSpace(r.pole)
		end
		return r.target, r.pole
	end
	-- a blend of blends resolves all the way down, so a hand never jumps when one blend sits inside another
	local function resolve(r: Reach): (Vector3, Vector3)
		local to = r.to
		local from = r.from
		local mix = r.mix or 1
		local target, pole
		if to then
			target, pole = resolve(to)
		else
			target, pole = place(r)
		end
		if from == nil or mix >= 1 then
			return target, pole
		end
		local fromTarget, fromPole = resolve(from)
		local bulge = Vector3.new((r.side or 0) * 1.1, 0.2, -0.3) * math.sin(PI * mix)
		return fromTarget:Lerp(target, mix) + toChest:VectorToWorldSpace(bulge), fromPole:Lerp(pole, mix)
	end
	local target, pole = resolve(reach)
	local offset = target - P
	local dist = offset.Magnitude
	local dir = if dist > 1e-4 then offset / dist else Vector3.new(0, -1, 0)
	local reachMax = (limb.l1 + limb.l2) * 0.999
	local reachMin = math.abs(limb.l1 - limb.l2) * 1.05 + 0.05
	local d = math.clamp(dist, reachMin, reachMax)
	if limb.soft then
		-- an arm eases into full stretch instead of locking straight: a claw following a target that runs
		-- out of reach (a victim hauled in, a blow) never snaps the elbow straight or bent in one frame
		local knee = reachMax * ARM_SOFT
		if dist > knee then
			local span = reachMax - knee
			d = knee + span * (1 - math.exp(-(dist - knee) / span))
		end
	end
	shortfalls[limb.key] = math.max(dist - d, 0)
	local pp = pole - dir * pole:Dot(dir)
	if pp.Magnitude < 1e-4 then
		pp = limb.pole0 - dir * limb.pole0:Dot(dir)
	end
	pp = pp.Unit
	local cosA = math.clamp((limb.l1 * limb.l1 + d * d - limb.l2 * limb.l2) / (2 * limb.l1 * d), -1, 1)
	local sinA = math.sqrt(1 - cosA * cosA)
	local d1 = dir * cosA + pp * sinA
	local J = P + d1 * limb.l1
	local d2 = ((P + dir * d) - J).Unit
	local n = pp:Cross(dir).Unit
	local gUp = frame(d1, n) * frame(limb.u0, limb.h0):Inverse()
	local gLow = frame(d2, n) * frame(limb.v0, limb.h0):Inverse()
	local w = reach.weight or 1
	if w < 1 then
		gUp = gParent:Lerp(gUp, w)
		gLow = gUp:Lerp(gLow, w)
	end
	local qUp = gParent:Inverse() * gUp
	local rUp = rig.rot[limb.upper]
	T[limb.upper] = rUp:Inverse() * qUp * rUp
	W[limb.upper] = parentA * rig.rest[limb.upper] * T[limb.upper]
	local qLow = gUp:Inverse() * gLow
	local rLow = rig.rot[limb.lower]
	T[limb.lower] = rLow:Inverse() * qLow * rLow
	W[limb.lower] = W[limb.upper] * rig.rest[limb.lower] * T[limb.lower]
	local qTip = if reach.tip then gLow:Inverse() * reach.tip else reach.tipRel or I
	local rTip = rig.rot[limb.tip]
	T[limb.tip] = rTip:Inverse() * qTip * rTip
	W[limb.tip] = W[limb.lower] * rig.rest[limb.tip] * T[limb.tip]
end

-- Each bone's Transform from the spec, and each bone's frame in the rig as posed.
local function solve(rig: Rig, spec: Spec): (Pose, Pose)
	local T: Pose = {}
	local W: Pose = {}
	for _, name in rig.order do
		if T[name] then
			continue
		end
		local parent = rig.parent[name]
		local parentA = if parent then W[parent] else I
		local limb = rig.upperOf[name]
		local reach = limb and spec.reach[limb.key]
		if limb and reach then
			solveLimb(rig, limb, parentA, W.Chest, reach, T, W)
			continue
		end
		local r = rig.rot[name]
		local t = r:Inverse() * (spec.rel[name] or I) * r
		local m = spec.move[name]
		if m then
			t = CFrame.new(r:Inverse() * m) * t
		end
		T[name] = t
		W[name] = parentA * rig.rest[name] * t
	end
	return T, W
end

-- The gait --------------------------------------------------------------------------------------------------

local ANKLE = 0.683 -- the ankle's height over the floor, standing
local STANCE_X = 1.237 -- the feet at rest, either side
local WALK_X = 0.95 -- the track he walks on
local FOOT_Z = 0.36 -- the ankles sit this far back of the hips
local TOE = 1.15 -- ankle to the ball of the boot: the heel lifts round it

-- How far ahead each foot lands at `speed`: a long, deliberate patrol step, a longer run.
function EmberPoses.runWeight(speed: number): number
	return smooth((speed - 13) / 9)
end

function EmberPoses.stepLength(speed: number): number
	local r = EmberPoses.runWeight(speed)
	return math.min(lerp(4.6, 7.2, r), 1.4 + 0.42 * speed)
end

-- Radians a second the gait phase runs at `speed`: one step a half turn, feet never sliding.
function EmberPoses.cadence(speed: number): number
	return math.max(PI * speed / EmberPoses.stepLength(speed), 2.4)
end

-- share of a cycle a foot is on the ground
local function duty(r: number): number
	return lerp(0.6, 0.36, r)
end

type Foot = { at: Vector3, pitch: number, planted: boolean, strike: number }

-- One foot at `phase` (its own: the left's heel strikes at 0). `move` 0..1 how much he is walking at all.
local function foot(
	side: number,
	phase: number,
	speed: number,
	cadence: number,
	r: number,
	move: number,
	heading: Vector3,
	yawRate: number
): Foot
	local u = (phase % TAU) / TAU
	local du = duty(r)
	local contact = speed * (TAU / cadence) * du -- the ground it covers while down
	-- turning, a planted foot turns the other way under him, so it stays put on the ground
	local spin = math.clamp(yawRate * (TAU / cadence) * du / 2, -0.6, 0.6)
	local twist = 0
	local along, lift, pitch, heel = 0, 0, 0, 0
	local strike = 1
	if u < du then
		local k = u / du
		along = contact * (0.5 - k)
		twist = spin * (1 - 2 * k)
		strike = k
		-- toes up as the heel strikes, flat by a fifth of the stance, then the heel peels off round the toe
		pitch = 0.22 * (1 - smooth(k / 0.2)) - (0.42 + 0.15 * r) * smooth((k - 0.62) / 0.38)
	else
		local s = (u - du) / (1 - du)
		along = contact * (minjerk(s) - 0.5)
		twist = spin * (2 * minjerk(s) - 1)
		-- heavy boots: lifted early and high enough to clear, set down flat-footed
		lift = (0.55 + 1.25 * r) * math.sin(PI * math.pow(s, 0.8)) ^ 1.3
		pitch = lerp(-(0.42 + 0.15 * r), 0.22, smooth((s - 0.15) / 0.8))
	end
	if pitch < 0 then
		heel = TOE * math.sin(-pitch)
	end
	local x = side * lerp(STANCE_X, WALK_X, move)
	local base = Vector3.new(x, ANKLE, FOOT_Z)
	local at = base + heading * (along * move) + Vector3.new(0, (lift + heel) * move, 0)
	if twist ~= 0 then
		at = CFrame.Angles(0, twist * move, 0) * at
	end
	return { at = at, pitch = pitch * move, planted = lift < 0.05, strike = strike }
end

-- Building blocks for the states ---------------------------------------------------------------------------

-- the hands crossed low behind his back, as bound: chest frame
local function clasp(rig: Rig, side: string): Reach
	local limb = rig.limbs["Arm" .. side]
	return { target = limb.tipAt, pole = limb.pole0, chest = true }
end

-- a hand at `at` (chest frame, rig axes as at rest), elbow toward `pole`, the claw turned `tip` from the forearm
local function hand(at: Vector3, pole: Vector3, tip: CFrame?): Reach
	return { target = at, pole = pole, chest = true, tipRel = tip }
end

-- a hand at a spot in the rig's frame (a hold, the ground)
local function handAt(at: Vector3, pole: Vector3, tip: CFrame?): Reach
	return { target = at, pole = pole, tipRel = tip }
end

-- one hand on its way from `a` to `b` (`t` 0..1), round the outside of his body, never through it
local function blendHand(a: Reach, b: Reach, t: number, side: number): Reach
	if t <= 0 then
		return a
	elseif t >= 1 then
		return b
	end
	local s = smooth(t)
	return {
		target = b.target,
		pole = b.pole,
		chest = b.chest,
		tipRel = (a.tipRel or I):Lerp(b.tipRel or I, s),
		from = a,
		to = b,
		mix = s,
		side = side,
	}
end

local function mergeRel(spec: Spec, name: string, q: CFrame)
	spec.rel[name] = (spec.rel[name] or I) * q
end

local function mergeMove(spec: Spec, name: string, m: Vector3)
	spec.move[name] = (spec.move[name] or Vector3.zero) + m
end

-- One finger's three joints (rig axes) from its curl `c`, the hand's splay and hook. The curl spreads down the
-- finger knuckle-first; the hook moves it from the knuckle to the tips (a rake) or back (a flat paddle); a
-- finger only bends back a little at each joint. The thumb swings across the palm as the hand closes.
local function fingerTurns(f: Finger, c: number, splay: number, hook: number): (CFrame, CFrame, CFrame)
	local a1, a2, a3
	if f.thumb then
		a1, a2, a3 = c * 0.35, c * 0.6 + hook * 0.2, c * 0.7 + hook * 0.3
	else
		if c >= 0 then
			a1, a2, a3 = c * 0.8, c * 0.9, c * 0.65
		else
			a1, a2, a3 = c * 0.6, c * 0.3, c * 0.15
		end
		a1 -= 0.45 * hook
		a2 += 0.35 * hook
		a3 += 0.45 * hook
	end
	a1, a2, a3 = math.max(a1, -0.45), math.max(a2, -0.2), math.max(a3, -0.25)
	local q1 = CFrame.fromAxisAngle(f.curl, a1)
	if f.oppose then
		q1 = CFrame.fromAxisAngle(f.oppose :: Vector3, 0.55 * clamp01(c) - 0.3 * splay) * q1
	elseif f.splay then
		q1 = CFrame.fromAxisAngle(f.splay :: Vector3, splay * 0.32) * q1
	end
	return q1, CFrame.fromAxisAngle(f.curl, a2), CFrame.fromAxisAngle(f.curl, a3)
end

local function fingerList(rig: Rig, side: string): { Finger }
	return if side == "L" then rig.fingers.L else rig.fingers.R
end

-- Each finger's curl from a grip (thumb first): the hand's curl at the finger's share, plus its own.
function EmberPoses.curls(rig: Rig, side: string, grip: Grip): { number }
	local out = table.create(5, 0)
	for _, f in fingerList(rig, side) do
		out[f.order] = grip.curl * f.share + (grip.each[f.order] or 0)
	end
	return out
end

-- Lays one hand's fingers into `pose` (each bone's Transform) from per-finger curls: the finger springs.
function EmberPoses.fingers(rig: Rig, pose: Pose, side: string, grip: Grip, curls: { number })
	for _, f in fingerList(rig, side) do
		local q1, q2, q3 = fingerTurns(f, curls[f.order] or 0, grip.splay, grip.hook)
		local function put(name: string?, q: CFrame)
			local r = if name then rig.rot[name] else nil
			if name and r then
				pose[name] = r:Inverse() * q * r
			end
		end
		put(f.first, q1)
		if f.third then
			put(f.second, q2)
			put(f.third, q3)
		else
			put(f.second, q2 * q3)
		end
	end
end

-- The same, into a pose being built.
local function claws(rig: Rig, spec: Spec, side: string, grip: Grip)
	local curls = EmberPoses.curls(rig, side, grip)
	for _, f in fingerList(rig, side) do
		local q1, q2, q3 = fingerTurns(f, curls[f.order], grip.splay, grip.hook)
		mergeRel(spec, f.first, q1)
		if f.second and f.third then
			mergeRel(spec, f.second :: string, q2)
			mergeRel(spec, f.third :: string, q3)
		elseif f.second then
			mergeRel(spec, f.second :: string, q2 * q3)
		end
	end
end

-- Each finger's own motion on top of the hand's (thumb first): a ripple running across the fingers (`wave` at
-- `rate`), a fine shiver each at its own pace, a twitch now and then of one finger alone, and (`tap`) a drum of
-- the four fingers from the little finger in.
local function ripple(
	now: number,
	seed: number,
	side: number,
	wave: number,
	rate: number,
	tremble: number,
	twitch: number,
	tap: number
): { number }
	local each = table.create(5, 0)
	for i = 1, 5 do
		local v = wave * math.sin(now * rate - i * 0.9 + seed + side)
		v += tremble * math.sin(now * (17 + 4.3 * i) + seed * i + side * 2.1)
		v += twitch * 0.22 * math.max(0, math.sin(now * (0.43 + 0.17 * i) + seed * (1.3 + i) + side * 3.7)) ^ 40
		if tap > 0 and i > 1 then
			v += tap * 0.12 * math.max(0, math.sin(now * 13 + (5 - i) * 1.2)) ^ 2
		end
		each[i] = v
	end
	return each
end

-- The look: the head leads, the neck and chest take their shares (wider looks turn more of him).
local function look(spec: Spec, yaw: number, pitch: number)
	local wide = smooth((math.abs(yaw) - 0.6) / 0.8)
	local chest = lerp(0.12, 0.3, wide)
	mergeRel(spec, "Chest", A(pitch * 0.12, yaw * chest, 0))
	mergeRel(spec, "Neck", A(pitch * 0.38, yaw * (0.42 - chest * 0.4), 0))
	mergeRel(spec, "Head", A(pitch * 0.5, yaw * (0.58 - chest * 0.6), 0))
end

-- A search that holds a look and moves on: where his head turns now (yaw, pitch), wide when `wide` is 1.
function EmberPoses.scan(now: number, seed: number, wide: number): (number, number)
	local hold = 2.6
	local slot = math.floor((now + seed * 0.37) / hold)
	local function pick(n: number): (number, number)
		local h = math.sin(n * 12.9898 + seed * 78.233) * 43758.5453
		h -= math.floor(h)
		local g = math.sin(n * 39.346 + seed * 11.135) * 24634.6345
		g -= math.floor(g)
		local reach = lerp(0.35, 1.25, wide)
		return (h * 2 - 1) * reach, (g * 2 - 1) * 0.16 - 0.05 * wide
	end
	local y0, p0 = pick(slot - 1)
	local y1, p1 = pick(slot)
	local t = ((now + seed * 0.37) % hold) / 0.9 -- the turn takes the first 0.9 s of each hold
	local s = smooth(t)
	return lerp(y0, y1, s), lerp(p0, p1, s)
end

-- A jolt that rises over `rise` seconds and dies away at `decay` per second (0 before it starts).
local function kick(t: number?, rise: number, decay: number): number
	if t == nil or t < 0 then
		return 0
	elseif t < rise then
		return smooth(t / rise)
	end
	return math.exp(-(t - rise) * decay)
end

-- A single swell 0 -> 1 -> 0 between t0 and t1.
local function bump(t: number, t0: number, t1: number): number
	if t <= t0 or t >= t1 then
		return 0
	end
	return math.sin(PI * (t - t0) / (t1 - t0))
end

-- How far his head turns to look at `p` (the rig's frame), from where it stands at rest.
local function yawTo(p: Vector3): number
	local to = p - Vector3.new(0, 12.3, -0.3)
	return math.clamp(math.atan2(-to.X, -to.Z), -1.2, 1.2)
end

-- The pose ----------------------------------------------------------------------------------------------------

local PIN_SHOULDER = Vector3.new(1.7, 5.9, -3.3) -- his right shoulder, about, knelt in the pin
local HIP_JOINT = 5.915 -- the hip joints' height over the floor, standing (Hips 6.11 less 0.195)

-- The whole body for this moment: each bone's Transform, and how the thighs swing (for the coat springs).
function EmberPoses.pose(rig: Rig, input: Input): (Pose, Legs)
	table.clear(shortfalls)
	local spec: Spec = { rel = {}, move = {}, reach = {} }
	local state = input.state
	local now = input.now
	local seed = input.seed
	local hunt = clamp01(input.hunt)

	-- stance and gait -----------------------------------------------------------------------------------------
	local speed = math.max(input.speed, 0)
	local move = smooth(speed / 3)
	local r = EmberPoses.runWeight(speed)
	local cadence = EmberPoses.cadence(speed)
	local heading = input.heading or Vector3.new(0, 0, -1)
	heading = Vector3.new(heading.X, 0, heading.Z)
	heading = if heading.Magnitude > 1e-3 then heading.Unit else Vector3.new(0, 0, -1)
	local phase = input.phase
	local yawRate = input.yawRate or 0
	local left = foot(-1, phase - PI / 2, speed, cadence, r, move, heading, yawRate)
	local right = foot(1, phase - 3 * PI / 2, speed, cadence, r, move, heading, yawRate)
	local du = duty(r)

	-- breathing: slow and deep at rest, quicker hunting
	local breathRate = lerp(TAU / 4.6, TAU / 2.3, math.max(hunt, r))
	local breath = math.sin(now * breathRate + seed)
	-- his weight drifting from leg to leg while he stands
	local shift = wander(now * 0.75, seed) * (1 - move)

	-- hunting at a run he drops lower and pitches further over his prey
	local hipsY = lerp(-0.05, -0.12, move) - (0.5 + 0.12 * hunt) * r - 0.25 * hunt * (1 - r) + 0.025 * breath
	local hipsX = 0.2 * shift - 0.17 * move * (1 - 0.6 * r) * math.sin(phase - PI * du)
	local hipsZ = 0
	local pelvisYaw = -(0.11 + 0.07 * r) * move * math.sin(phase)
	local pelvisRoll = 0.035 * shift - 0.045 * move * (1 - 0.5 * r) * math.sin(phase - PI * du)
	local pelvisPitch = -0.12 * r
	-- each heel strike sinks him a little
	local impact = 0
	for _, f in { left, right } do
		if f.planted and f.strike < 0.3 then
			impact += math.sin(PI * f.strike / 0.3)
		end
	end
	hipsY -= impact * (0.11 - 0.04 * r) * move

	local spinePitch = -0.03 * move - (0.26 + 0.12 * hunt) * r - 0.1 * hunt * (1 - r) - input.lean
	-- into a turn at speed he banks like a runner: the hips and back lean in, the head stays level
	local bank = math.clamp(yawRate * speed * 0.011, -0.2, 0.2) * move
	local chestPitch = -0.08 * r + 0.018 * breath
	-- the shoulders turn against the hips, and nod after each step (follow-through)
	local counter = -1.35 * pelvisYaw
	local nod = 0.035 * move * math.sin(2 * phase - 1.1)
	local chestRoll = -0.5 * pelvisRoll

	local legReach: { [string]: { at: Vector3, pitch: number } } = {
		L = { at = left.at, pitch = left.pitch },
		R = { at = right.at, pitch = right.pitch },
	}
	local hipsTurn = I
	-- hunting: the hands leave his back, claws ready low ahead; at a run they pump
	local readyL = hand(Vector3.new(-2.05, 7.25, -0.95), Vector3.new(-0.5, -0.1, 1), A(-0.35, 0.25, 0))
	local readyR = hand(Vector3.new(2.05, 7.25, -0.95), Vector3.new(0.5, -0.1, 1), A(-0.35, -0.25, 0))
	if r > 0 then
		local swingL = -math.sin(phase - 0.3) -- the left arm forward as the right leg reaches
		local swingR = -swingL
		local function pump(x: number, swing: number): Vector3
			return Vector3.new(
				x,
				7.35 + 0.9 * math.max(swing, 0) - 0.15 * math.max(-swing, 0),
				-0.55 - 1.75 * swing
			)
		end
		readyL.target = v3lerp(readyL.target, pump(-1.95, swingL), r)
		readyR.target = v3lerp(readyR.target, pump(1.95, swingR), r)
		-- the claws open reaching forward and hook shut on the back-swing
		readyL.tipRel = A(-0.35 - 0.35 * r * math.max(-swingL, 0) + 0.2 * r * math.max(swingL, 0), 0.25, 0)
		readyR.tipRel = A(-0.35 - 0.35 * r * math.max(-swingR, 0) + 0.2 * r * math.max(swingR, 0), -0.25, 0)
		-- the shoulders drive the arms
		mergeRel(spec, "Clavicle.L", A(0, -0.1 * r * swingL, 0))
		mergeRel(spec, "Clavicle.R", A(0, 0.1 * r * swingR, 0))
	end
	-- what the hands do once free of his back (the states below change it), and how free they are
	local handL: Reach = readyL
	local handR: Reach = readyR
	local handsFree = hunt

	-- breath and alertness in the shoulders
	local shrug = 0.022 * breath
	if input.alert and input.alert < 1.2 then
		local t = input.alert
		local e = if t < 0.12 then smooth(t / 0.12) else 1 - smooth((t - 0.12) / 0.9)
		shrug += 0.14 * e
		hipsY -= 0.38 * e
		chestPitch += 0.12 * e
		spinePitch += 0.05 * e
		-- the hands come free at once and, if he is not hunting by then, ease back as the start passes
		handsFree = math.max(handsFree, smooth(t / 0.25) * (1 - smooth((t - 0.75) / 0.45)))
	end
	if input.searching and input.searching < 6 then
		-- peering: a little lower and forward while the head sweeps (the look comes from scan)
		local e = smooth(input.searching / 0.6) * (1 - smooth((input.searching - 5) / 1))
		spinePitch -= 0.08 * e
		hipsY -= 0.15 * e
	end

	-- the states that take the body over -------------------------------------------------------------------------
	local over = false -- the state set the legs itself
	local lookYaw, lookPitch = input.lookYaw, input.lookPitch
	local rootMove = Vector3.zero
	local rootTurn = A(0, input.turn, 0)
	local grabbing = state == "Grab" and input.grab ~= nil and input.hold ~= nil
	-- a spot on the victim: where they actually are (hauled in, slammed down), else where they are held
	local function holdAt(offset: Vector3): Vector3
		return (input.held or input.hold :: Vector3) + Vector3.new(0, rig.rootHeight, 0) + offset
	end

	if state == "Dormant" or (state == "Emerge" and input.emerge == "Wake") then
		-- knelt, sat back on his heels, head bowed over the flame; waking, he rises out of it
		local t = if state == "Emerge" then smooth(input.elapsed / input.emergeSeconds) else 0
		local k = 1 - t
		hipsY = lerp(hipsY, -2.62 + 0.02 * breath, k)
		hipsZ = lerp(0, 0.45, k)
		spinePitch = lerp(spinePitch, -0.18, k)
		chestPitch = lerp(chestPitch, -0.12, k)
		lookPitch = lerp(lookPitch, -0.85, k)
		lookYaw *= t
		if k > 0 then
			local kneel = {
				L = Vector3.new(-1.0, 0.42, 2.85),
				R = Vector3.new(1.0, 0.42, 2.85),
			}
			legReach.L = { at = v3lerp(left.at, kneel.L, k), pitch = lerp(left.pitch, -1.35, k) }
			legReach.R = { at = v3lerp(right.at, kneel.R, k), pitch = lerp(right.pitch, -1.35, k) }
			over = true
		end
	elseif state == "Emerge" then
		-- up out of the ground (Rise) or over the edge (Climb): the claws find the ground and haul him up
		local t = clamp01(input.elapsed / input.emergeSeconds)
		local under = math.pow(1 - t, 1.6)
		local depth = 12.5
		local claw = math.sin(now * 11 + seed) * 0.25 * under
		if input.emerge == "Climb" then
			rootMove = Vector3.new(0, -depth * under, 3.6 * under)
			mergeRel(spec, "Spine", A(-0.7 * under, 0, 0))
			mergeRel(spec, "Chest", A(-0.3 * under, 0, 0))
			handL = handAt(Vector3.new(-1.7, 0.55, -2.4 - claw), Vector3.new(-1, 0.5, 0.3), A(-0.8, 0, 0))
			handR = handAt(Vector3.new(1.7, 0.55, -2.4 + claw), Vector3.new(1, 0.5, 0.3), A(-0.8, 0, 0))
			handsFree = 1
		else
			rootMove = Vector3.new(0, -depth * under, 0)
			mergeRel(spec, "Spine", A(-0.45 * under, 0, 0))
			handL = handAt(Vector3.new(-2.0, 0.7 + claw, -1.6), Vector3.new(-1, 0.3, 0.6), A(-0.7, 0, 0))
			handR = handAt(Vector3.new(2.0, 0.7 - claw, -1.6), Vector3.new(1, 0.3, 0.6), A(-0.7, 0, 0))
			handsFree = 1
		end
		-- once he is out, the claws let go of the ground and he straightens
		if t > 0.62 then
			local u = (t - 0.62) / 0.38
			handL = blendHand(handL, readyL, u, -1)
			handR = blendHand(handR, readyR, u, 1)
		end
		lookPitch = lerp(-0.6, lookPitch, smooth(t / 0.7))
	elseif input.stunned or state == "Stunned" or state == "Repelled" then
		-- the flash: he turns from it and covers his flame with his right claw, backing off a step
		local stunned = input.stunned or state == "Stunned"
		local shiver = math.sin(now * 37 + seed) * 0.03
		-- (repelled after a flash he is already covering: the drive eases him across, nothing restarts)
		local e = if stunned then smooth(input.elapsed / 0.18) else 1
		hipsZ += 0.5 * e
		hipsY -= (if stunned then 0.55 else 0.3) * e
		spinePitch = lerp(spinePitch, -0.25 + shiver, e)
		chestPitch = lerp(chestPitch, -0.15, e)
		hipsTurn = A(0, -0.25 * e, 0)
		mergeRel(spec, "Chest", A(0, -0.35 * e, 0.06 * e))
		lookYaw = lerp(lookYaw, -0.75, e)
		lookPitch = lerp(lookPitch, -0.35, e)
		-- the claw flies up to his flame (fast, but it travels there)
		local cover = if stunned then smooth(input.elapsed / 0.2) else 1
		handR = blendHand(
			readyR,
			hand(Vector3.new(0.5, 11.3, -1.55), Vector3.new(1, -0.3, 0.2), A(0.3, 0.6, 0.2)),
			cover,
			1
		)
		handL = blendHand(
			readyL,
			hand(Vector3.new(-2.5, 6.9, 0.35 + shiver * 4), Vector3.new(-0.6, 0, 1), A(-0.3, 0, 0)),
			cover,
			-1
		)
		handsFree = 1
	elseif state == "Reel" then
		-- shaken off his prey: he staggers back, claws snatching at the air
		local t = clamp01(input.elapsed / input.staggerSeconds)
		local e = 1 - smooth(t)
		hipsZ += 0.6 * e
		hipsY -= 0.4 * e
		spinePitch += 0.15 * e
		lookYaw += math.sin(now * 9) * 0.4 * e
		local grasp = math.sin(now * 8.5 + seed)
		handL = hand(Vector3.new(-2.4, 8.3 + 0.8 * grasp, -1.6), Vector3.new(-0.6, -0.3, 1), A(-0.4, 0, 0))
		handR = hand(Vector3.new(2.4, 8.3 - 0.8 * grasp, -1.6), Vector3.new(0.6, -0.3, 1), A(-0.4, 0, 0))
		handsFree = math.max(e, hunt)
	elseif grabbing then
		local k = input.squeeze
		local t = input.grabTime
		local heave = math.sin(now * 2.4 + seed) * 0.04
		local escape = clamp01(input.escape or 0)
		-- a tear landing: he flinches, then takes a fresh grip
		local jolt = kick(input.jolt, 0.05, 7)
		-- the strain in his shoulders grows as they work loose
		local strain = math.sin(now * 29 + seed) * (0.008 + 0.05 * escape)
		local slamFor = input.slamSeconds or 0.35
		-- the swing at crewmates coming: the way to them (he turns his shoulders and his look that way)
		local dir = input.strikeDir or Vector3.new(0.35, 0, -1).Unit
		local aimYaw = math.clamp(math.atan2(-dir.X, -dir.Z), -1.2, 0.7)
		local function strikeAt(from: Reach, raisedAt: Vector3, ground: Vector3): Reach
			local strike = input.strike
			if not (strike and strike >= 0 and strike <= 0.9) then
				return from
			end
			-- up and back over his shoulder, down into the ground, a beat there, then back to his hold
			local u = strike / 0.6
			local up = smooth(math.min(u / 0.45, 1)) -- (held up there while the blow comes down from it)
			local down = if u >= 0.45 then math.pow(clamp01((u - 0.45) / 0.21), 1.6) else 0
			local back = if u > 0.8 then smooth((u - 0.8) / 0.65) else 0
			local turn = smooth(math.min(u / 0.35, 1)) * (1 - back)
			local spin = CFrame.Angles(0, aimYaw * 0.75 * turn, 0)
			local raised = spin * raisedAt
			local slam = spin * ground
			-- the blow swings out and forward of his shoulder, never folding the arm through it
			local at = v3lerp(v3lerp(from.target, raised, up), slam, down)
				+ spin * Vector3.new(0.9, 0, -1.3) * math.sin(PI * down)
			at = v3lerp(at, from.target, back) + spin * Vector3.new(1.0, 0, -1.2) * math.sin(PI * back)
			mergeRel(spec, "Spine", A(0, aimYaw * 0.16 * turn, 0))
			mergeRel(spec, "Chest", A(0, aimYaw * 0.16 * turn, 0))
			lookYaw = lerp(lookYaw, aimYaw * 0.5, turn)
			lookPitch = lerp(lookPitch, -0.35, down * (1 - back))
			local hit = kick(strike - 0.37, 0.06, 9)
			spinePitch += 0.1 * up * (1 - down) - 0.4 * down * (1 - back) - 0.08 * hit
			hipsY -= 0.45 * down * (1 - back) + 0.12 * hit
			-- the elbow kept out and back, clear of the line the claw swings along
			local swing = smooth(math.min(u / 0.45, 1)) * (1 - back)
			local tip = (from.tipRel or I):Lerp(A(0.3 * up - 0.7 * down, 0, 0.3), swing)
			return handAt(at, from.pole:Lerp(spin * Vector3.new(0.5, 0.3, 1), swing), tip)
		end

		if input.grab == "Lift" or input.grab == "Fist" or input.grab == "Bearhug" then
			-- the snatch: they are hauled into his claws (the server's curve); he scoops low after them and
			-- rears up with his prize. Then held up before his flame in both claws, his weight back under it,
			-- looking them over; on each beat he squeezes, hunches over them and thrusts his flame at their face
			local scoop = bump(t, 0, 0.55)
			local rear = bump(t, 0.4, 1.1)
			hipsY -= 0.3 + 0.6 * scoop - 0.12 * rear + 0.12 * jolt
			hipsZ += 0.3 * escape - 0.25 * scoop + 0.15 * jolt
			spinePitch = -0.06 + heave - 0.38 * scoop + 0.1 * rear + 0.12 * escape + 0.1 * jolt
			chestPitch = 0.08 - 0.12 * k + 0.12 * jolt + strain
			shrug += 0.07 * k + strain
			local victim = holdAt(Vector3.zero)
			lookYaw = yawTo(victim) * 0.85 + wander(now * 0.3, seed + 7) * 0.12 + 0.25 * jolt
			lookPitch = -0.45 - 0.12 * k + 0.15 * scoop
			-- holding them he never stands stiff: the knees give under their weight (more on the squeeze), he
			-- curls down over them on each beat and rears back between, his weight rolls from foot to foot as he
			-- turns them to the light, and their struggle wrenches his shoulders about
			local held = smooth((t - 0.9) / 0.6)
			-- (quieter while he swings at a crewmate: the swing turns him itself)
			local strike = input.strike
			if strike and strike >= 0 then
				held *= 1 - 0.85 * smooth(strike / 0.25) * (1 - smooth((strike - 0.9) / 0.5))
			end
			local sway = wander(now * 0.55, seed + 3)
			local thrash = escape * (math.sin(now * 6.3 + seed) + 0.5 * math.sin(now * 9.7 + seed * 2))
			hipsY -= held * (0.32 + 0.18 * k)
			hipsZ += held * 0.22 -- his seat goes back to bear their weight
			hipsX += held * 0.18 * sway
			pelvisRoll += held * (0.07 * sway)
			spinePitch += held * (-0.16 - 0.26 * k - 0.05 * escape)
			chestPitch += held * (-0.12 - 0.14 * k)
			counter += held * (0.2 * sway + 0.12 * thrash)
			chestRoll += held * (-0.05 * sway + 0.09 * thrash)
			shrug += held * (0.05 * k + 0.03 * thrash)
			-- the head jutting at them on the beat, cocked as he looks them over
			mergeRel(spec, "Neck", A(-0.2 * k, 0, 0))
			mergeRel(spec, "Head", A(0.14 * k, 0, 0.16 * wander(now * 0.4, seed + 9)))
			local inward = 0.22 * k
			handL = handAt(
				holdAt(Vector3.new(-0.95 + inward, -0.35, 0.8)),
				Vector3.new(-1, -0.4, 0.3),
				A(0.25 * escape, 0, -0.5 - 0.15 * k)
			)
			handR = handAt(
				holdAt(Vector3.new(0.95 - inward, 0.3, 0.75)),
				Vector3.new(1, -0.4, 0.3),
				A(0.25 * escape, 0, 0.5 + 0.15 * k)
			)
			-- (standing, with them held up, the blow is a raking swipe down at the crewmate, not the ground)
			handR = strikeAt(handR, Vector3.new(2.0, 12.6, 0.2), Vector3.new(2.3, 5.2, -3.3))
		elseif input.grab == "Slam" or input.grab == "Shovel" then
			-- driven down: from the lift he drops onto his right knee and slams them face down under his left
			-- claw (the server's curve, accelerating into the ground), the landing jolting through him. Then the
			-- left claw grinds them down on each beat while the right climbs over his head; as the pin fades it
			-- draws further back, and when the clock runs out it comes down (crush)
			over = true
			local d = clamp01(t / slamFor)
			d *= d
			local land = kick(t - slamFor, 0.04, 6)
			local fade = clamp01(input.pinFade or 0)
			local kneelL = Vector3.new(-1.15, ANKLE, -2.0)
			local kneelR = Vector3.new(1.05, 0.45, 2.45)
			legReach.L = {
				at = v3lerp(left.at, kneelL, d) + Vector3.new(0, 0.9 * math.sin(PI * d), 0),
				pitch = left.pitch * (1 - d),
			}
			legReach.R = { at = v3lerp(right.at, kneelR, d), pitch = lerp(right.pitch, -1.3, d) }
			-- the crush: the claw cocks back over his head, then is driven down; the blow jars him
			local c = input.crush
			local crushFor = input.crushSeconds or 0.55
			local cock = if c then smooth(math.min(c / (crushFor * 0.38), 1)) else 0
			local drive = if c then math.pow(clamp01((c - crushFor * 0.38) / (crushFor * 0.62)), 1.7) else 0
			local blow = if c then kick(c - crushFor, 0.07, 4) else 0
			hipsY = lerp(hipsY - 0.3, -2.85 + heave, d) - 0.3 * land + 0.1 * cock * (1 - drive) - 0.3 * blow
			hipsZ = lerp(hipsZ, -0.9, d) - 0.12 * k - 0.6 * cock * (1 - drive)
			spinePitch = lerp(-0.06, -0.95 - 0.1 * k - 0.12 * jolt, d)
				- 0.14 * land
				+ 0.05 * cock * (1 - drive)
				- 0.3 * drive
				- 0.1 * blow
			chestPitch = lerp(0.08, -0.3, d) + 0.15 * cock * (1 - drive) - 0.12 * blow + strain
			shrug += strain - 0.06 * k
			local victim = holdAt(Vector3.zero)
			lookYaw = yawTo(victim) * 0.6 * d + wander(now * 0.3, seed + 7) * 0.1
			lookPitch = lerp(-0.45, -0.5 - 0.15 * fade, d) - 0.1 * k
			mergeRel(spec, "Neck", A(-0.15 * k - 0.12 * fade, 0, 0))
			mergeRel(spec, "Head", A(0.1 * k, 0, 0.14 * wander(now * 0.4, seed + 9)))
			-- the left claw: from its lift grip to their back, grinding on the beat
			handL = handAt(
				holdAt(
					v3lerp(
						Vector3.new(-0.95, -0.35, 0.8),
						Vector3.new(0, 1.7 - 0.25 * k - 0.1 * jolt, 0.15),
						d
					)
				),
				Vector3.new(-1, lerp(-0.4, 0.6, d), lerp(0.3, 0.2, d)),
				A(lerp(0, -1.0, d), 0, lerp(-0.5, 0.25 * k, d))
			)
			-- the right claw rides them down, lets go after the landing and climbs over his head
			local onThem = handAt(
				holdAt(v3lerp(Vector3.new(0.95, 0.3, 0.75), Vector3.new(0.7, 1.5, 0.35), d)),
				Vector3.new(1, -0.2, 0.4),
				A(-0.6 * d, 0, 0.5)
			)
			local after = math.max(t - slamFor, 0)
			local raised = smooth(math.min(after / 1.6, 1))
			local high = Vector3.new(1.85, 9.2, -2.4) + Vector3.new(-0.1, 0.3, 0.55) * smooth(fade)
			local side = Vector3.new(2.4, 4.6, -1.2)
			local at = v3lerp(side, high, raised)
			at += Vector3.new(0, 1, 0.4) * (math.sin(now * 23 + seed) * 0.06 * fade)
			if c then
				at = v3lerp(at, Vector3.new(2.6, 9.1, -1.9), cock)
				-- driven down in an arc out ahead of his shoulder (kneeling, about PIN_SHOULDER), never folding
				-- the arm through it
				at = v3lerp(at, holdAt(Vector3.new(1.0, 1.3, -0.5)), drive)
					+ Vector3.new(0.8, 0.3, -2.2) * math.sin(PI * drive)
				local out = at - PIN_SHOULDER
				if out.Magnitude < 3.0 then
					at = PIN_SHOULDER + out.Unit * 3.0
				end
			end
			local up = handAt(at, Vector3.new(1, 0.1, 0.5), A(-0.5 + 0.4 * cock - 1.0 * drive, 0, 0.2))
			handR = blendHand(onThem, up, smooth((after - 0.12) / 0.5), 1)
			if c == nil then
				handR = strikeAt(handR, Vector3.new(2.3, 8.6, -1.4), Vector3.new(2.4, 1.5, -2.3))
			end
		else
			-- reaching in through a door or window: bent at hips and back, the left claw in after them, the right
			-- braced high on the frame. He lunges in with the snatch, then hauls with his whole back on each
			-- beat, harder when they tear at his grip
			local lunge = bump(t, 0, 0.5)
			local haul = 0.3 * k + 0.2 * jolt
			hipsY -= 1.8 + 0.2 * lunge
			hipsZ += 0.55 + haul + 0.25 * escape - 0.45 * lunge
			spinePitch = -1.0 + 0.16 * k + heave - 0.15 * lunge + 0.1 * jolt
			chestPitch = -0.3 + strain
			shrug += 0.06 * k + strain
			lookYaw = yawTo(holdAt(Vector3.zero)) * 0.5 + wander(now * 0.35, seed + 7) * 0.1
			lookPitch = -0.15 - 0.1 * k
			mergeRel(spec, "Head", A(0, 0, 0.2 * wander(now * 0.4, seed + 9)))
			handL = handAt(
				holdAt(Vector3.new(-0.45, 0.65, 0.55)),
				Vector3.new(-1, -0.2, 0.4),
				A(-0.4 + 0.25 * escape, 0, -0.3)
			)
			handR = handAt(
				Vector3.new(1.95, 9.2, -3.1),
				Vector3.new(1, -0.6, 0.6),
				A(-1.1 - 0.25 * k - 0.2 * jolt, 0, 0)
			)
		end
		handsFree = 1
	elseif state == "Hunt" and input.tell then
		-- at a door or window, about to reach in: crouched at the frame, the right claw braced high on it,
		-- the left scraping at the sill, his head cocked, peering in
		local e = smooth(input.tell / 0.4)
		local scrape = math.sin(now * 6.5 + seed)
		hipsY -= 1.1 * e
		hipsZ += 0.25 * e
		spinePitch = lerp(spinePitch, -0.62, e)
		chestPitch = lerp(chestPitch, -0.18, e)
		lookPitch -= 0.1 * e
		mergeRel(spec, "Head", A(0, 0, 0.22 * e * math.sin(now * 0.7 + seed)))
		handR = handAt(Vector3.new(1.95, 8.9, -3.0), Vector3.new(1, -0.6, 0.6), A(-1.0, 0, 0))
		handL = handAt(
			Vector3.new(-0.9 + 0.35 * scrape, 6.3 + 0.18 * math.abs(math.sin(now * 13 + seed)), -3.1),
			Vector3.new(-1, -0.3, 0.5),
			A(-0.9 + 0.3 * math.max(scrape, 0), 0, -0.2)
		)
		handL = blendHand(readyL, handL, e, -1)
		handR = blendHand(readyR, handR, e, 1)
		handsFree = 1
	elseif state == "Hunt" and input.coil then
		-- gathered to spring: low, claws drawn back and out, his flame held dead still on them
		local tremble = math.sin(now * 23 + seed) * 0.02
		hipsY -= 0.85 * (1 - r)
		hipsZ += 0.3 * (1 - r)
		spinePitch = lerp(spinePitch, -0.38, 1 - r)
		chestPitch = -0.1 + tremble
		lookPitch += 0.25
		handL = hand(Vector3.new(-2.75, 6.6, 0.55), Vector3.new(-0.4, 0.3, 1), A(-0.6, 0.4, 0))
		handR = hand(Vector3.new(2.75, 6.6, 0.55), Vector3.new(0.4, 0.3, 1), A(-0.6, -0.4, 0))
		handsFree = 1
	elseif state == "Windup" then
		-- rears back and spreads his claws wide, so the tell reads from 25 studs
		local e = smooth(input.elapsed / input.windup)
		local shake = math.sin(now * 47) * 0.03 * e
		hipsZ += 0.4 * e
		hipsY -= 0.25 * e
		spinePitch = lerp(spinePitch, 0.18, e)
		chestPitch = lerp(chestPitch, 0.12 + shake, e)
		lookPitch += 0.2 * e
		local wideL = hand(Vector3.new(-3.3, 10.2, -0.5), Vector3.new(-0.3, -1, 0.5), A(0.4, 0.6, 0))
		local wideR = hand(Vector3.new(3.3, 10.2, -0.5), Vector3.new(0.3, -1, 0.5), A(0.4, -0.6, 0))
		handL = blendHand(readyL, wideL, e, -1)
		handR = blendHand(readyR, wideR, e, 1)
		handsFree = 1
	elseif state == "Recover" and input.elapsed < input.recoverSeconds then
		-- the lunge carries through, both claws snapping shut ahead of him, then he over-reaches and stumbles
		local s = smooth(input.elapsed / input.stumbleFrom)
		local u = clamp01((input.elapsed - input.stumbleFrom) / (input.recoverSeconds - input.stumbleFrom))
		local k = math.sin(u * PI)
		hipsZ -= 0.9 * s
		hipsY -= 0.45 * s + 0.3 * k
		spinePitch = lerp(0.18, -0.55, s) - 0.15 * k
		chestPitch = -0.15 * s
		local shutL = hand(Vector3.new(-0.85, 7.6, -3.3), Vector3.new(-1, -0.2, 0.3), A(-0.5, 0.5, 0))
		local shutR = hand(Vector3.new(0.85, 7.6, -3.3), Vector3.new(1, -0.2, 0.3), A(-0.5, -0.5, 0))
		local wideL = hand(Vector3.new(-3.3, 10.2, -0.5), Vector3.new(-0.3, -1, 0.5), A(0.4, 0.6, 0))
		local wideR = hand(Vector3.new(3.3, 10.2, -0.5), Vector3.new(0.3, -1, 0.5), A(0.4, -0.6, 0))
		handL = blendHand(wideL, shutL, s, -1)
		handR = blendHand(wideR, shutR, s, 1)
		pelvisRoll += 0.08 * k
		handsFree = 1
	end

	-- the claws: how far each hand's fingers curl (0 as bound at his back, 1 a fist, below 0 spread open), how far
	-- they splay, where the curl sits (hook) and what each finger does on its own; free, they hang hooked, flex
	-- in a slow ripple and twitch now and then
	local curlL = 0.42 + 0.07 * math.sin(now * 1.7 + seed)
	local curlR = 0.42 + 0.07 * math.sin(now * 1.9 + seed * 2)
	local splayL, splayR = 0.15, 0.15
	local hookL, hookR = 0.3, 0.3
	local waveL, waveR, rate = 0.06, 0.06, 2.2
	local trembleL, trembleR = 0.0, 0.0
	local twitch = 1
	if r > 0 then
		-- at a run: open and reaching forward, hooked shut on the back-swing
		local swingL = -math.sin(phase - 0.3)
		local function pumped(swing: number): (number, number, number)
			return 0.42 - 0.6 * math.max(swing, 0) + 0.45 * math.max(-swing, 0),
				0.15 + 0.3 * math.max(swing, 0),
				0.3 - 0.5 * math.max(swing, 0) + 0.3 * math.max(-swing, 0)
		end
		local cL, sL, hL = pumped(swingL)
		local cR, sR, hR = pumped(-swingL)
		curlL, splayL, hookL = lerp(curlL, cL, r), lerp(splayL, sL, r), lerp(hookL, hL, r)
		curlR, splayR, hookR = lerp(curlR, cR, r), lerp(splayR, sR, r), lerp(hookR, hR, r)
		waveL, waveR = waveL * (1 - r), waveR * (1 - r)
	end
	if input.alert and input.alert < 1.2 then
		-- startled: the claws fan open, then settle
		local t = input.alert
		local e = if t < 0.12 then smooth(t / 0.12) else 1 - smooth((t - 0.12) / 0.9)
		curlL, curlR = curlL - 0.4 * e, curlR - 0.4 * e
		splayL, splayR = splayL + 0.4 * e, splayR + 0.4 * e
		hookL, hookR = lerp(hookL, -0.4, e), lerp(hookR, -0.4, e)
		trembleL, trembleR = 0.04 * e, 0.04 * e
	end
	if state == "Emerge" then
		-- digging in: splayed, tips hooked into the ground, the fingers scrabbling one after another
		local scrabble = math.sin(now * 11 + seed)
		curlL, curlR = 0.55 + 0.25 * scrabble, 0.55 - 0.25 * scrabble
		splayL, splayR = 0.45, 0.45
		hookL, hookR = 0.7, 0.7
		waveL, waveR, rate = 0.22, 0.22, 11
	elseif input.stunned or state == "Stunned" or state == "Repelled" then
		-- the right claw spread round his flame, its fingers shaking; the left clenched and trembling
		local cover = if input.stunned or state == "Stunned" then smooth(input.elapsed / 0.2) else 1
		curlR, splayR = lerp(curlR, 0.25, cover), lerp(splayR, 0.6, cover)
		hookR = lerp(hookR, -0.25, cover)
		curlL = lerp(curlL, 0.8 + 0.06 * math.sin(now * 37 + seed), cover)
		hookL = lerp(hookL, 0.15, cover)
		trembleR, trembleL = 0.07 * cover, 0.04 * cover
		waveL, waveR = 0, 0
	elseif state == "Reel" then
		-- shaken off his prey: snatching at the air, the fingers raking shut one after another
		local grasp = math.sin(now * 8.5 + seed)
		curlL, curlR = 0.45 + 0.5 * grasp, 0.45 - 0.5 * grasp
		splayL, splayR = 0.3, 0.3
		hookL, hookR = 0.3 + 0.4 * grasp, 0.3 - 0.4 * grasp
		waveL, waveR, rate = 0.14, 0.14, 8.5
	elseif grabbing then
		local k = input.squeeze
		local escape = clamp01(input.escape or 0)
		local grip = 0.88 + 0.14 * k - 0.35 * escape - 0.45 * kick(input.jolt, 0.05, 7)
		curlL, curlR, splayL, splayR = grip, grip, 0.08, 0.08
		-- wrapped round them, the fingers working for a fresh hold in turn on the beat, straining as they fight
		hookL, hookR = 0.1, 0.1
		waveL, waveR, rate = 0.06 + 0.06 * k, 0.06 + 0.06 * k, 6
		trembleL, trembleR = 0.015 + 0.03 * escape, 0.015 + 0.03 * escape
		twitch = 0
		-- the strike at a crewmate: the claw opens as it rises and rakes hooked as it comes down
		local function striking(curl: number, splay: number, hook: number): (number, number, number)
			local strike = input.strike
			if not (strike and strike >= 0 and strike <= 0.9) then
				return curl, splay, hook
			end
			local u = strike / 0.6
			local up = smooth(math.min(u / 0.45, 1))
			local down = if u >= 0.45 then math.pow(clamp01((u - 0.45) / 0.21), 1.6) else 0
			local back = if u > 0.8 then smooth((u - 0.8) / 0.65) else 0
			local c = lerp(lerp(curl, -0.2, up), 0.8, down)
			local h = lerp(lerp(hook, -0.5, up), 0.9, down)
			return lerp(c, curl, back),
				lerp(lerp(splay, 0.55, up * (1 - down)), splay, back),
				lerp(h, hook, back)
		end
		if input.grab == "Lift" or input.grab == "Fist" or input.grab == "Bearhug" then
			curlR, splayR, hookR = striking(curlR, splayR, hookR)
		elseif input.grab == "Slam" or input.grab == "Shovel" then
			-- the left claw splays flat on their back, tips hooked in, kneading as it digs in on the beat; the right
			-- lets go, opens as it climbs, and closes into a fist for the crush
			local t = input.grabTime
			local slamFor = input.slamSeconds or 0.35
			local d = clamp01(t / slamFor)
			d *= d
			curlL = lerp(grip, 0.3 + 0.25 * k, d)
			splayL = lerp(0.08, 0.6, d)
			hookL = lerp(0.1, 0.8, d)
			waveL = lerp(waveL, 0.1, d)
			local release = smooth((math.max(t - slamFor, 0) - 0.12) / 0.5)
			curlR = lerp(grip, 0.1, release)
			splayR = lerp(0.08, 0.35, release)
			hookR = lerp(0.1, -0.3, release)
			local c = input.crush
			if c then
				local cock = smooth(math.min(c / ((input.crushSeconds or 0.55) * 0.38), 1))
				curlR, splayR, hookR = lerp(curlR, 1.08, cock), lerp(splayR, 0, cock), lerp(hookR, 0, cock)
				waveR, trembleR = waveR * (1 - cock), lerp(trembleR, 0.03, cock)
			else
				curlR, splayR, hookR = striking(curlR, splayR, hookR)
			end
		else
			-- reaching in: the left claw closed on them, the right hooked over the frame, its tips dug in
			curlR, splayR, hookR = 0.62 + 0.15 * k, 0.25, 1
		end
	elseif state == "Hunt" and input.tell then
		-- at the frame: the right claw hooks on, the left scrapes at it a finger at a time
		local e = smooth(input.tell / 0.4)
		local scrape = math.sin(now * 6.5 + seed)
		curlR, splayR, hookR = lerp(curlR, 0.62, e), lerp(splayR, 0.25, e), lerp(hookR, 0.6, e)
		curlL, splayL = lerp(curlL, 0.5 + 0.35 * math.max(scrape, 0), e), lerp(splayL, 0.4, e)
		hookL = lerp(hookL, 0.9, e)
		waveL, rate = lerp(waveL, 0.2, e), lerp(rate, 6.5, e)
	elseif state == "Hunt" and input.coil then
		-- gathered to spring: every finger trembling on its own
		local tremble = math.sin(now * 23 + seed) * 0.05
		curlL, curlR, splayL, splayR = 0.65 + tremble, 0.65 - tremble, 0.4, 0.4
		hookL, hookR = 0.45, 0.45
		trembleL, trembleR = 0.05, 0.05
		waveL, waveR = 0, 0
	elseif state == "Windup" then
		-- spread wide and bent back, quivering with the strain
		local e = smooth(input.elapsed / input.windup)
		curlL, curlR = lerp(curlL, -0.28, e), lerp(curlR, -0.28, e)
		splayL, splayR = lerp(splayL, 0.8, e), lerp(splayR, 0.8, e)
		hookL, hookR = lerp(hookL, -0.5, e), lerp(hookR, -0.5, e)
		trembleL, trembleR = 0.03 * e, 0.03 * e
		waveL, waveR = waveL * (1 - e), waveR * (1 - e)
	elseif state == "Recover" and input.elapsed < input.recoverSeconds then
		local s = smooth(input.elapsed / input.stumbleFrom)
		curlL, curlR = lerp(-0.28, 1.02, s), lerp(-0.28, 1.02, s)
		splayL, splayR = lerp(0.8, 0.05, s), lerp(0.8, 0.05, s)
		hookL, hookR = lerp(-0.5, 0.1, s), lerp(-0.5, 0.1, s)
		waveL, waveR = 0, 0
	end

	-- closing on his prey: the claw on their side reaches out for them, open, snatching at the air once they
	-- are near; the other keeps pumping
	local prey = input.prey
	if state == "Hunt" and prey and not input.coil and not input.tell and not input.stunned then
		local p = prey + Vector3.new(0, rig.rootHeight, 0)
		local gap = Vector3.new(p.X, 0, p.Z).Magnitude
		local near = smooth((13 - gap) / 7) * hunt * (if p.Z < 0 then 1 else 0)
		if near > 0 then
			local snatch = smooth((6 - gap) / 3) * math.max(0, math.sin(now * 13 + seed)) ^ 2
			local function out(sideName: string, sign: number): Reach
				local limb = rig.limbs["Arm" .. sideName]
				local shoulder = rig.world[limb.upper].Position
				local aim = Vector3.new(p.X, math.clamp(p.Y, 6, 10), math.min(p.Z, -1)) - shoulder
				local at = shoulder + aim.Unit * (limb.l1 + limb.l2) * (0.86 + 0.06 * snatch)
				return handAt(at, Vector3.new(sign, -0.5, 0.3), A(0.3 - 0.9 * snatch, 0, sign * 0.25))
			end
			local toRight = smooth((p.X + 1.5) / 3)
			handR = blendHand(handR, out("R", 1), near * toRight, 1)
			handL = blendHand(handL, out("L", -1), near * (1 - toRight), -1)
			-- the reaching claw opens wide, fingers straining, then snatches shut tips first
			local grasp = -0.2 + 1.15 * snatch
			local hook = -0.4 + 1.0 * snatch
			curlR = lerp(curlR, grasp, near * toRight)
			splayR = lerp(splayR, 0.6 * (1 - snatch), near * toRight)
			hookR = lerp(hookR, hook, near * toRight)
			curlL = lerp(curlL, grasp, near * (1 - toRight))
			splayL = lerp(splayL, 0.6 * (1 - snatch), near * (1 - toRight))
			hookL = lerp(hookL, hook, near * (1 - toRight))
			trembleR = math.max(trembleR, 0.03 * near * toRight * (1 - snatch))
			trembleL = math.max(trembleL, 0.03 * near * (1 - toRight) * (1 - snatch))
			spinePitch -= 0.08 * near
			shrug += 0.05 * near
		end
	end

	-- the hands: from his back to their place, round the outside; resting there, a squeeze now and then, and
	-- now and then the right drums its fingers on his back
	local backL, backR = clasp(rig, "L"), clasp(rig, "R")
	local fidget = math.max(0, math.sin(now * 0.9 + seed * 3)) ^ 12
	if handsFree <= 0 then
		backL.tipRel = A(0.06 * fidget, 0, 0.04 * fidget)
		backR.tipRel = A(-0.04 * fidget, 0, -0.05 * fidget)
	end
	local bound = 1 - handsFree
	local drum = bound * math.max(0, math.sin(now * 0.31 + seed * 5)) ^ 14
	curlL = lerp(0.12 * fidget, curlL, handsFree)
	curlR = lerp(0.1 * fidget, curlR, handsFree)
	splayL, splayR = splayL * handsFree, splayR * handsFree
	hookL, hookR = hookL * handsFree, hookR * handsFree
	local still = lerp(0.35, twitch, handsFree)
	local gripL: Grip = {
		curl = curlL,
		splay = splayL,
		hook = hookL,
		each = ripple(now, seed, -1, waveL * handsFree, rate, trembleL * handsFree, still, 0),
	}
	local gripR: Grip = {
		curl = curlR,
		splay = splayR,
		hook = hookR,
		each = ripple(now, seed, 1, waveR * handsFree, rate, trembleR * handsFree, still, drum),
	}
	claws(rig, spec, "L", gripL)
	claws(rig, spec, "R", gripR)
	spec.reach.ArmL = blendHand(backL, handL, handsFree, -1)
	spec.reach.ArmR = blendHand(backR, handR, handsFree, 1)

	-- the hips ride as high as the planted feet allow --------------------------------------------------------------
	if not over then
		local function limit(at: Vector3, side: number): number
			local hip = Vector3.new(side * 0.583 + hipsX, HIP_JOINT, hipsZ)
			local flat = Vector3.new(at.X - hip.X, 0, at.Z - hip.Z).Magnitude
			local legL = rig.limbs.LegL
			local reach = (legL.l1 + legL.l2) * 0.985
			return at.Y + math.sqrt(math.max(reach * reach - flat * flat, 0)) - HIP_JOINT
		end
		local high = softmin(limit(legReach.L.at, -1), limit(legReach.R.at, 1), 0.12)
		hipsY = softmin(hipsY, high, 0.1)
	end

	-- the trunk ---------------------------------------------------------------------------------------------------
	mergeMove(spec, "Root", rootMove)
	mergeRel(spec, "Root", rootTurn)
	mergeMove(spec, "Hips", Vector3.new(hipsX, hipsY, hipsZ))
	mergeRel(spec, "Hips", hipsTurn * A(pelvisPitch, pelvisYaw, pelvisRoll + bank * 0.55))
	mergeRel(spec, "Spine", A(spinePitch * 0.55, counter * 0.5, chestRoll * 0.5 + bank * 0.3))
	mergeRel(spec, "Chest", A(spinePitch * 0.45 + chestPitch + nod, counter * 0.5, chestRoll * 0.5))
	-- the head keeps level over the body's bob and lean (most of it), then looks
	local trunk = pelvisPitch + spinePitch + chestPitch + nod
	mergeRel(
		spec,
		"Neck",
		A(-trunk * 0.45 - 0.012 * breath, -counter * 0.55 - pelvisYaw * 0.6, chestRoll * 0.6)
	)
	mergeRel(spec, "Head", A(-trunk * 0.3 - nod * 0.4, -counter * 0.2, -pelvisRoll * 0.2 - bank * 0.6))
	local drift = wander(now * 0.5, seed + 4) * 0.035
	look(spec, lookYaw + drift, lookPitch + drift * 0.4)
	mergeRel(spec, "Clavicle.L", A(0, 0, -shrug))
	mergeRel(spec, "Clavicle.R", A(0, 0, shrug))

	-- the legs ----------------------------------------------------------------------------------------------------
	for side, leg in legReach do
		local sign = if side == "L" then -1 else 1
		spec.reach["Leg" .. side] = {
			target = leg.at + rootMove, -- rising out of the ground, the feet come up with him
			pole = Vector3.new(sign * 0.12, 0, -1),
			tip = A(leg.pitch, 0, 0),
		}
		-- the toes stay on the ground as the heel lifts (and take his weight kneeling); off the ground they ease
		local toe = rig.toes[side]
		if toe then
			local low = 1 - smooth((leg.at.Y - ANKLE - 0.5) / 0.8)
			mergeRel(spec, toe, A(math.clamp(-leg.pitch, 0, 1.3) * 0.92 * low, 0, 0))
		end
	end

	local T, W = solve(rig, spec)

	-- what the coat reads: each thigh's swing forward and out, from the hips
	local hipsRot = W.Hips.Rotation
	local function swing(name: string, sign: number): (number, number)
		local knee = W[rig.limbs["Leg" .. name].lower].Position
		local hip = W[rig.limbs["Leg" .. name].upper].Position
		local d = hipsRot:VectorToObjectSpace(knee - hip)
		return math.atan2(-d.Z, -d.Y), math.atan2(sign * d.X, -d.Y)
	end
	local fL, oL = swing("L", -1)
	local fR, oR = swing("R", 1)
	local rest = rig.thighs
	-- each palm's facing as posed
	local function palmOf(side: string): Vector3?
		local palm = rig.palms[side]
		local name = "Hand." .. side
		if palm and W[name] and rig.rot[name] then
			return W[name]:VectorToWorldSpace(rig.rot[name]:VectorToObjectSpace(palm))
		end
		return nil
	end
	return T,
		{
			forwardL = fL - rest.forwardL,
			forwardR = fR - rest.forwardR,
			outL = oL - rest.outL,
			outR = oR - rest.outR,
			hips = W.Hips.Position,
			gripL = gripL,
			gripR = gripR,
			handL = if W["Hand.L"] then W["Hand.L"].Position else nil,
			handR = if W["Hand.R"] then W["Hand.R"].Position else nil,
			palmL = palmOf("L"),
			palmR = palmOf("R"),
		}
end

-- A bone's frame in the rig (the RootPart's frame) under `pose`.
function EmberPoses.frameOf(rig: Rig, pose: Pose, name: string): CFrame
	local parent = rig.parent[name]
	local above = if parent then EmberPoses.frameOf(rig, pose, parent) else I
	return above * rig.rest[name] * (pose[name] or I)
end

-- The secondary bones (coat skirt, collar) from rotations in the rig's axes, laid over `pose`.
function EmberPoses.overlay(rig: Rig, pose: Pose, turns: { [string]: CFrame })
	for name, q in turns do
		local r = rig.rot[name]
		if r then
			pose[name] = (pose[name] or I) * (r:Inverse() * q * r)
		end
	end
end

-- The bones a Performance client skips at a distance (the coat, collar, flame and wax springs).
function EmberPoses.isSpring(name: string): boolean
	return string.sub(name, 1, 5) == "Skirt"
		or string.sub(name, 1, 6) == "Collar"
		or string.sub(name, 1, 5) == "Flame"
		or string.sub(name, 1, 4) == "Drip"
end

return EmberPoses

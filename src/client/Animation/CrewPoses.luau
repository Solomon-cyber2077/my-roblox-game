--!strict
--[[
	The crew's bodies in motion: blocky R6 characters animated procedurally, as pure CFrame
	math (CharacterAnimator plays it on every client). A pose maps the R6 joint names to
	Motor6D.Transform values.

	R6 joints and how their transforms turn (each rotation is in the joint's own frame):
	  RootJoint, Neck   Angles(forward, roll left, turn left); a RootJoint translation is
	                    (left, back, up)
	  Shoulders, hips   Angles(-out, -spread * side, forward * side), side 1 right, -1 left:
	                    forward swings the limb ahead of the body, out raises it sideways
	                    (while it hangs), spread opens it sideways (while it points ahead)

	The look is meant to be human and afraid, like the crew in a horror game: breath you
	can see in the shoulders, a nervous glance over the shoulder, a run that pitches
	forward and pumps the arms, a sprint flat out, a stumble on landing, hands on the
	knees when the breath runs out, arms wrapped round a load. In a Hollow's hands every
	grab (Config/Grabs) has the victim's own struggle, harder the more they mash and
	weaker as they fade.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Grabs = require(Shared.Config.Grabs)
local Grab = require(Shared.Logic.Grab)

export type Pose = { [string]: CFrame }

export type Input = {
	now: number,
	seed: number,
	speed: number, -- horizontal studs per second
	vertical: number, -- vertical velocity
	grounded: boolean,
	phase: number, -- stride phase, radians (CrewPoses.cadence)
	sitting: boolean,
	load: number, -- 0..1 how full their arms are
	sprinting: boolean,
	exhausted: boolean, -- run out of breath (the local player only)
	landing: number, -- 0..1 the jolt of a landing, fading
	lookYaw: number, -- radians the head turns from the body (left +)
	lookPitch: number, -- radians it looks down (+) or up (-)
	dread: number, -- 0..1 a Hollow close by
	turn: number, -- radians per second the body turns (left +)
}

local CrewPoses = {}

local RIGHT, LEFT = 1, -1

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

local function smoothstep(a: number, b: number, x: number): number
	local t = clamp01((x - a) / (b - a))
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- A shoulder or hip: forward swing, out to the side while it hangs, open while it points ahead.
local function limb(side: number, forward: number, out: number?, spread: number?): CFrame
	return CFrame.Angles(-(out or 0), -(spread or 0) * side, forward * side)
end

-- The torso on the root: lean forward, roll left, turn left; then lift it (up), push it back, move it left.
local function body(
	lean: number,
	roll: number,
	yaw: number,
	up: number?,
	back: number?,
	left: number?
): CFrame
	return CFrame.new(left or 0, back or 0, up or 0) * CFrame.Angles(lean, roll, yaw)
end

local function head(nod: number, roll: number, yaw: number): CFrame
	return CFrame.Angles(nod, roll, yaw)
end

local function set(out: Pose, rightArm: CFrame, leftArm: CFrame, rightLeg: CFrame, leftLeg: CFrame)
	out["Right Shoulder"] = rightArm
	out["Left Shoulder"] = leftArm
	out["Right Hip"] = rightLeg
	out["Left Hip"] = leftLeg
end

-- Radians per second the stride's phase runs at `speed`: longer strides as the pace picks up.
function CrewPoses.cadence(speed: number): number
	if speed < 0.5 then
		return 0
	end
	return speed / (3.2 + speed * 0.12) * math.pi
end

-- The brief, readable poses used while a player catches the train's railing.
function CrewPoses.hang(t: number, now: number, seed: number): Pose
	local sway = math.sin(now * 5 + seed) * 0.08
	local tremor = math.sin(t * 18 + seed) * 0.04
	local out: Pose = {}
	set(
		out,
		limb(RIGHT, 1.35 + tremor, 0.5 + sway, 0.08),
		limb(LEFT, 1.35 - tremor, 0.5 - sway, 0.08),
		limb(RIGHT, -0.35, 0.1),
		limb(LEFT, -0.35, 0.1)
	)
	out.RootJoint = body(-0.32, sway, 0, 0.08, -0.04)
	out.Neck = head(0.24, 0, sway * 1.5)
	return out
end

function CrewPoses.haul(t: number, now: number, seed: number): Pose
	local sway = math.sin(now * 6 + seed) * 0.05
	local pull = math.sin(math.clamp(t / 0.5, 0, 1) * math.pi) * 0.12
	local out: Pose = {}
	set(
		out,
		limb(RIGHT, 1.55, 0.48 + pull, 0.12),
		limb(LEFT, 1.55, 0.48 + pull, 0.12),
		limb(RIGHT, -0.65, 0.12),
		limb(LEFT, -0.65, 0.12)
	)
	out.RootJoint = body(-0.48, sway, 0, 0.12, -0.12)
	out.Neck = head(0.3, 0, sway)
	return out
end

function CrewPoses.fallShort(t: number, now: number, seed: number): Pose
	local kick = math.sin(t * 13 + seed) * 0.18
	local out: Pose = {}
	set(
		out,
		limb(RIGHT, 0.35 + kick, 0.35),
		limb(LEFT, 0.35 - kick, 0.35),
		limb(RIGHT, 0.9, 0.08),
		limb(LEFT, 0.55, 0.08)
	)
	out.RootJoint = body(0.65, 0.12 * math.sin(now * 8 + seed), 0, -0.12)
	out.Neck = head(-0.28, 0, 0.2 * math.sin(now * 7 + seed))
	return out
end

-- On foot, in the air or seated.
function CrewPoses.locomote(input: Input): Pose
	local out: Pose = {}
	local now = input.now
	local seed = input.seed
	local dread = input.dread
	local rate = 1.4 + 1.6 * dread + (if input.exhausted then 2.6 else 0)
	local breath = math.sin(now * rate + seed)
	local depth = 0.012 + 0.02 * dread + (if input.exhausted then 0.05 else 0)

	if input.sitting then
		-- seated: legs over the seat's edge, hands on the knees, gazing out of the window
		local gaze = math.noise(now * 0.12, seed % 97) * 1.4
		out.RootJoint = body(-0.06 + depth * breath, 0, 0, depth * breath)
		set(
			out,
			limb(RIGHT, 0.6 + 0.02 * breath, 0.06),
			limb(LEFT, 0.6 + 0.02 * breath, 0.06),
			limb(RIGHT, math.pi / 2, 0.05),
			limb(LEFT, math.pi / 2, 0.05)
		)
		out.Neck = head(0.06 + input.lookPitch, 0, math.clamp(gaze + input.lookYaw, -1.3, 1.3))
		return out
	end

	if not input.grounded then
		-- in the air: arms thrown up to jump, flailing out as they fall, legs reaching for the ground
		local rising = clamp01(input.vertical / 22)
		local falling = clamp01(-input.vertical / 45)
		local flail = math.sin(now * 13 + seed) * 0.35 * falling
		set(
			out,
			limb(RIGHT, 1.7 * rising + 0.5 * falling, 0.25 + 0.9 * falling + flail, 0),
			limb(LEFT, 1.4 * rising + 0.4 * falling, 0.25 + 0.9 * falling - flail, 0),
			limb(RIGHT, 0.55 * rising - 0.1 * falling, 0.08 + 0.25 * falling),
			limb(LEFT, -0.3 * rising + 0.25 * falling, 0.08 + 0.2 * falling)
		)
		out.RootJoint = body(0.08 * rising - 0.06 * falling, 0, 0)
		out.Neck = head(0.25 * falling - 0.1 * rising + input.lookPitch * 0.5, 0, input.lookYaw * 0.6)
		return out
	end

	local speed = input.speed
	local moving = smoothstep(0.5, 6, speed)
	local run = smoothstep(12, 21, speed)
	local sprint = math.max(smoothstep(23, 30, speed), if input.sprinting then run else 0)
	local carry = clamp01(input.load)
	local p = input.phase
	local s, c = math.sin(p), math.cos(p)

	-- legs: a walk's easy swing, a run's long stride, flat out in a sprint
	local legSwing = moving * (lerp(0.42, 0.8, run) + 0.22 * sprint)
	-- arms: swing opposite the legs, pumping hard in a sprint; a load holds them in front
	local armSwing = moving * (lerp(0.36, 0.95, run) + 0.3 * sprint) * (1 - 0.75 * carry)
	local armBias = moving * lerp(0.04, 0.35, run) + 0.12 * sprint + 0.8 * carry
	local armOut = 0.05 + 0.08 * run + 0.06 * carry + 0.04 * dread
	local exhausted = if input.exhausted then 1 else 0
	local lean = moving * (lerp(0.03, 0.18, run) + 0.14 * sprint) - 0.06 * carry + 0.15 * exhausted
	local bob = moving * math.abs(c) * lerp(0.07, 0.22, run)
	local twist = -s * moving * lerp(0.05, 0.13, run)
	local roll = c * moving * 0.035 + math.clamp(input.turn * 0.04, -0.14, 0.14) * run
	local crouch = 0.05 * run + 0.35 * input.landing + 0.06 * dread * (1 - moving)

	set(
		out,
		limb(RIGHT, armBias - armSwing * s, armOut, 0.1 * carry),
		limb(LEFT, armBias + armSwing * s, armOut, 0.1 * carry),
		limb(RIGHT, legSwing * s + 0.15 * input.landing, 0.02),
		limb(LEFT, -legSwing * s + 0.1 * input.landing, 0.02)
	)
	out.RootJoint = body(lean + 0.25 * input.landing, roll, twist, bob - crouch)
	-- the head steadies against the bob and twist, and looks where it is told
	out.Neck = head(-lean * 0.75 + input.lookPitch, 0, -twist * 0.9 + input.lookYaw)

	-- standing still: breath in the shoulders, weight shifting, glancing round at every sound
	local still = 1 - moving
	if still > 0.01 then
		local shift = math.noise(now * 0.25, seed % 89) * 0.06
		local glance = math.noise(now * (0.35 + 0.9 * dread), seed % 61 + 7) * (0.5 + 0.9 * dread)
		local winded = exhausted * still
		out.RootJoint = out.RootJoint
			* body((0.03 + depth * breath) * still + 0.45 * winded, shift * still, 0, depth * breath * still)
		local armRest = 0.05 + 0.02 * breath + 0.5 * winded
		out["Right Shoulder"] = out["Right Shoulder"]
			* limb(RIGHT, armRest * still, (0.04 + 0.03 * breath + 0.06 * dread) * still)
		out["Left Shoulder"] = out["Left Shoulder"]
			* limb(LEFT, armRest * still, (0.04 + 0.03 * breath + 0.06 * dread) * still)
		out["Right Hip"] = out["Right Hip"] * limb(RIGHT, 0.04 * still, (0.03 + shift) * still)
		out["Left Hip"] = out["Left Hip"] * limb(LEFT, -0.03 * still, (0.03 - shift) * still)
		out.Neck = out.Neck * head((-0.35 * winded - 0.02 * breath) * still, 0, glance * still * (1 - winded))
	end
	-- on the run with a Hollow behind: a look back over the shoulder, now and then
	if dread > 0.35 and run > 0.5 then
		local look = smoothstep(0.55, 0.75, math.noise(now * 0.6, seed % 53 + 3) + 0.5)
		out.Neck = out.Neck * head(-0.1 * look, 0, 1.15 * look * (if seed % 2 == 0 then 1 else -1))
	end
	return out
end

-- Gone limp: on the ground, or in a Hollow's hands.
-- Firing by hand (Config/Stoking.Swing), `t` seconds into the swing: turn left to the heap, bend and drive
-- the blade in, lift the load, swing back to the fire-hole and throw it in with a step of the weight forward,
-- then straighten. Keys: { at, turn, lean, drop, right arm, left arm, right spread, left spread, legs }
local STOKE_KEYS = {
	{ 0.0, 0, 0, 0, 0.1, 0.1, 0, 0, 0 },
	{ 0.22, 0.85, 0.25, -0.1, 0.7, 1.15, -0.25, -0.45, 0.15 },
	{ 0.45, 1.2, 0.7, -0.55, 0.85, 1.35, -0.3, -0.5, 0.45 }, -- the blade goes into the heap
	{ 0.68, 1.1, 0.4, -0.3, 1.1, 1.5, -0.3, -0.5, 0.3 }, -- the load comes up
	{ 0.95, 0.35, 0.3, -0.2, 1.05, 1.45, -0.3, -0.5, 0.25 }, -- round to the fire
	{ 1.12, 0.28, 0.55, -0.35, 1.45, 1.8, -0.25, -0.45, 0.4 }, -- in it goes
	{ 1.35, 0.18, 0.35, -0.15, 1.0, 1.3, -0.2, -0.35, 0.2 },
	{ 1.7, 0, 0, 0, 0.1, 0.1, 0, 0, 0 },
}
function CrewPoses.stoke(t: number, seed: number): Pose
	local a, b = STOKE_KEYS[1], STOKE_KEYS[#STOKE_KEYS]
	for i = 1, #STOKE_KEYS - 1 do
		if t >= STOKE_KEYS[i][1] and t < STOKE_KEYS[i + 1][1] then
			a, b = STOKE_KEYS[i], STOKE_KEYS[i + 1]
			break
		end
	end
	local u = if b[1] > a[1] then smoothstep(0, 1, (t - a[1]) / (b[1] - a[1])) else 1
	local function k(n: number): number
		return lerp(a[n], b[n], u)
	end
	local strain = math.sin(t * 23 + seed) * 0.015 * k(3)
	local out: Pose = {}
	set(
		out,
		limb(RIGHT, k(5), 0.05, k(7)),
		limb(LEFT, k(6), 0.05, k(8)),
		limb(RIGHT, k(9) * 0.6, 0.05),
		limb(LEFT, k(9), 0.08)
	)
	out.RootJoint = body(k(3) + strain, 0, k(2), k(4))
	out.Neck = head(0.25 * k(3), 0, -0.2 * k(2))
	return out
end

-- A wave over `base`: the right arm comes up high to the side, rocks a few times and comes down,
-- `t` seconds into a wave `length` long.
function CrewPoses.wave(base: Pose, t: number, length: number): Pose
	local up = smoothstep(0, 0.3, t) * (1 - smoothstep(length - 0.35, length, t))
	local out: Pose = table.clone(base)
	local raised = limb(RIGHT, 0.25, 2.55 + 0.3 * math.sin(t * 9))
	out["Right Shoulder"] = (base["Right Shoulder"] or CFrame.identity):Lerp(raised, up)
	out.Neck = (base.Neck or CFrame.identity) * CFrame.Angles(0, 0.12 * up, 0) -- a friendly tilt
	return out
end

function CrewPoses.limp(now: number, seed: number): Pose
	local out: Pose = {}
	local sway = math.sin(now * 1.1 + seed) * 0.05
	out.RootJoint = body(0.1, sway, 0)
	set(out, limb(RIGHT, 0.1, 0.18), limb(LEFT, 0.15, 0.22), limb(RIGHT, 0.05, 0.08), limb(LEFT, -0.04, 0.1))
	out.Neck = head(0.65, 0.35, 0.2)
	return out
end

--[[
	In a Hollow's hands. t: seconds into the hold. struggle: 0..1 how hard they are fighting
	(their own presses on this client; others get a steady fight). life: 0..1 their health.
]]
function CrewPoses.grabbed(
	style: string,
	t: number,
	struggle: number,
	life: number,
	now: number,
	seed: number
): Pose
	local def = Grabs.ById[style]
	if def == nil then
		return CrewPoses.limp(now, seed)
	end
	if life <= 0 then
		return CrewPoses.limp(now, seed)
	end
	local out: Pose = {}
	local k = Grab.squeeze(def, t)
	local amp = (0.45 + 0.55 * clamp01(struggle)) * (0.35 + 0.65 * clamp01(life))
	local a = math.sin(t * 9.5 + seed)
	local b = math.sin(t * 9.5 + seed + 1.3)
	local writhe = math.sin(t * 3.7 + seed) * amp
	if style == "Throttle" then
		-- dangling by the throat: both hands at the hand that holds it, legs kicking at nothing
		local pry = math.sin(t * 6.3) * 0.18 * amp
		set(
			out,
			limb(RIGHT, 2.45 + pry, -0.3, -0.25),
			limb(LEFT, 2.45 - pry, -0.3, -0.25),
			limb(RIGHT, 0.2 + 0.5 * a * amp, 0.05),
			limb(LEFT, 0.2 + 0.5 * b * amp, 0.05)
		)
		out.RootJoint = body(0.06 * writhe, 0.08 * writhe, 0.18 * writhe, 0.12 * k)
		out.Neck = head(-0.5 - 0.25 * k, 0, 0.15 * math.sin(t * 7))
	elseif style == "Embrace" or style == "Bearhug" then
		-- crushed to its chest: arms pinned and shoving, head turned away from its mouth
		local shove = math.sin(t * 5.1 + seed) * 0.25 * amp
		local away = math.sin(t * 1.4 + seed) * 0.95
		local bear = style == "Bearhug"
		set(
			out,
			limb(RIGHT, (if bear then 0.95 else 0.35) + shove, if bear then 0.15 else 0.5),
			limb(LEFT, (if bear then 0.95 else 0.35) - shove, if bear then 0.15 else 0.5),
			limb(RIGHT, 0.15 + 0.35 * a * amp, 0.06),
			limb(LEFT, 0.15 + 0.35 * b * amp, 0.06)
		)
		out.RootJoint = body((if bear then -0.14 else -0.05) - 0.1 * k, 0.12 * writhe, 0.25 * writhe)
		out.Neck = head(if bear then -0.7 - 0.2 * k else -0.2, 0, if bear then 0.2 * writhe else away)
	elseif style == "Drag" or style == "Latch" or style == "Slam" then
		-- face down, clawing at the ground ahead while it hauls them back by the legs
		local claw = math.sin(t * 5.5 + seed)
		local held = if style == "Latch" then -0.3 else -0.35
		set(
			out,
			limb(RIGHT, 2.75 + 0.4 * claw * amp, 0.15),
			limb(LEFT, 2.75 - 0.4 * claw * amp, 0.15),
			limb(RIGHT, held, 0.04),
			limb(LEFT, if style == "Latch" then held else -0.15 + 0.45 * b * amp, 0.12)
		)
		-- every yank pulls the body back toward the feet
		out.RootJoint = body(0, 0.08 * claw * amp, 0.1 * claw * amp, -0.55 * k)
		out.Neck = head(-0.6, 0, 0.7 * math.sin(t * 1.1 + seed))
	elseif style == "Pin" or style == "Shovel" then
		-- on their back: arms pushing up at what is on them, legs kicking, head thrashing
		local push = math.sin(t * 4.3 + seed) * 0.25 * amp
		local blade = style == "Shovel"
		set(
			out,
			limb(RIGHT, 1.5 + push - 0.3 * k, if blade then -0.25 else -0.1, if blade then -0.2 else 0),
			limb(LEFT, 1.5 - push - 0.3 * k, if blade then -0.25 else -0.1, if blade then -0.2 else 0),
			limb(RIGHT, 0.3 + 0.5 * a * amp, 0.1),
			limb(LEFT, 0.3 + 0.5 * b * amp, 0.1)
		)
		out.RootJoint = body(0, 0.1 * writhe, 0.2 * writhe, -0.15 * k)
		out.Neck = head(-0.15, 0, 0.8 * math.sin(t * 2.3 + seed))
	elseif style == "Ride" then
		-- forced to their knees, reaching back over their shoulders to tear it off
		local tear = math.sin(t * 4.7 + seed) * 0.3 * amp
		set(
			out,
			limb(RIGHT, 2.9 + tear, 0.35),
			limb(LEFT, 2.9 - tear, 0.35),
			limb(RIGHT, -1.4, 0.08),
			limb(LEFT, -1.4, 0.08)
		)
		out.RootJoint = body(0.45 + 0.12 * k + 0.08 * writhe, 0.1 * writhe, 0.15 * writhe)
		out.Neck = head(0.25, 0, -0.6 + 0.2 * math.sin(t * 3))
	elseif style == "Fist" or style == "Reach" or style == "Lift" then
		-- in its fist: pushing at its fingers, legs kicking high above the ground
		local shove = math.sin(t * 5.7 + seed) * 0.2 * amp
		set(
			out,
			limb(RIGHT, 0.55 + shove, 0.45),
			limb(LEFT, 0.55 - shove, 0.45),
			limb(RIGHT, 0.12 + 0.4 * a * amp, 0.05),
			limb(LEFT, 0.12 + 0.4 * b * amp, 0.05)
		)
		out.RootJoint = body(0.05 * writhe, 0.1 * writhe + 0.08 * k, 0.15 * writhe, 0.1 * k)
		out.Neck = head(-0.45 - 0.2 * k, 0, 0.2 * math.sin(t * 6.1))
	end
	return out
end

-- Presentation only: preserve the gait and all gameplay/root physics. Hidden arms stay
-- in the rig; the server owns visibility. The survivor carries the lantern clear of
-- the knees, with a small counter-roll instead of the normal two-arm swing.
--[[
	Downed (Config/Downed): face down on the Hollow's drag grab (tools/downed), `left` 1..0 of the bleed remaining.
	Crawling is a low crawl: flat to the ground, one arm reaching as the opposite knee draws up, the body rolling a
	little onto each pull. Not crawling, the arms trail after the body and the head turns to look for the crew. The
	leg a grip holds stays where the Hollow's hand is (Drag the right, Latch both), and a lone arm does all the
	reaching with the body rolled onto it.
]]
function CrewPoses.downed(
	style: string,
	t: number,
	crawling: boolean,
	left: number,
	missing: string?,
	now: number,
	seed: number
): Pose
	local out: Pose = {}
	local strength = 0.4 + 0.6 * clamp01(left)
	local pull = math.sin(t * 6 + seed) * strength
	local drift = math.sin(t * 2.1 + seed)
	local reach = if crawling then pull else 0
	local lone = if missing == "L" then RIGHT elseif missing == "R" then LEFT else nil
	-- flat on the ground a forward swing goes into the floor, so limbs open sideways: the arm hauling comes out from
	-- overhead towards the shoulder, the knee draws up beside the body
	local armPull = if lone then 0.8 else 0.6
	local function arm(side: number): CFrame
		local haul = math.max(-side * reach, 0)
		return limb(
			side,
			(if crawling then 3.05 + 0.15 * side * reach else 3 + 0.05 * drift),
			(if crawling then 0.15 else 0.3) + armPull * haul
		)
	end
	local function leg(side: number, gripped: boolean): CFrame
		if gripped then
			return limb(side, if style == "Latch" then -0.3 else -0.35, 0.04)
		end
		local knee = math.max(-side * reach, 0) -- the opposite knee to the reaching arm
		return limb(side, if crawling then 0.03 else -0.08 + 0.05 * drift, 0.1 + 0.6 * knee)
	end
	set(
		out,
		arm(RIGHT),
		arm(LEFT),
		leg(RIGHT, style == "Drag" or style == "Latch"),
		leg(LEFT, style == "Latch")
	)
	local onto = if lone == RIGHT then -0.14 elseif lone == LEFT then 0.14 else 0
	out.RootJoint = body(0, onto + 0.14 * reach, 0.08 * reach, 0.16 * math.abs(reach))
	local glance = if crawling then 0 else 0.7 * math.sin(now * 0.9 + seed)
	out.Neck = head(lerp(-0.1, -0.8, strength), 0, glance)
	return out
end

function CrewPoses.injured(
	base: Pose,
	missing: string,
	arm: string?,
	recoil: number,
	regrow: number,
	warning: number,
	healing: number,
	collapse: number
): Pose
	local out = table.clone(base)
	local side = if missing == "L" then LEFT elseif missing == "R" then RIGHT else 0
	local eventSide = if arm == "L" then LEFT elseif arm == "R" then RIGHT else 0
	local kick = if recoil > 0 and recoil < 1 then math.sin(math.pi * recoil) * (1 - recoil) else 0
	local grow = if regrow > 0 and regrow < 1 then math.sin(math.pi * regrow) else 0
	local bend = (if missing ~= "" then 0.08 else grow * 0.08) + warning * 0.32 + healing * 0.10
	local roll = side * 0.06 - eventSide * kick * 0.22
	if missing ~= "" or kick > 0 or grow > 0 then
		out.RootJoint = (out.RootJoint or CFrame.identity)
			* body(bend - kick * 0.2, roll, eventSide * kick * 0.12)
		out.Neck = (out.Neck or CFrame.identity) * head(warning * 0.22 + healing * 0.12, -roll * 0.6, 0)
		if missing == "L" then
			out["Right Shoulder"] = limb(RIGHT, 0.55 + kick * 0.25, 0.12, 0.08)
		elseif missing == "R" then
			out["Left Shoulder"] = limb(LEFT, 0.55 + kick * 0.25, 0.12, 0.08)
		end
		if grow > 0 and eventSide ~= 0 then
			local key = if eventSide == RIGHT then "Right Shoulder" else "Left Shoulder"
			out[key] = (out[key] or CFrame.identity):Lerp(limb(eventSide, 0.32, 0.48, 0.12), grow)
		end
	end
	if collapse > 0 then
		local down = smoothstep(0, 1, collapse)
		out.RootJoint = (out.RootJoint or CFrame.identity):Lerp(body(0.12, 1.4, 0, -1.6, 0.2), down)
		out.Neck = (out.Neck or CFrame.identity):Lerp(head(0.55, 0.18, 0), down)
		out["Right Hip"] = limb(RIGHT, 0.12 * down, 0.05)
		out["Left Hip"] = limb(LEFT, -0.08 * down, 0.05)
	end
	return out
end

--[[
	The rescuer braced to tear a crewmate free. side: where the victim's arm is as the rescuer
	sees it (LEFT/RIGHT). u: 0..1 across the sequence. tug: 0..1, rising and falling once a beat.
	A lean in to take hold, the weight back on the rear leg, a sharp tug each beat and a stagger
	back as it gives. Blends in from `base`; the RootJoint only turns.
]]
function CrewPoses.rescuePull(base: Pose, side: number, u: number, tug: number): Pose
	local out = table.clone(base)
	local w = smoothstep(0, 0.1, u)
	local reach = smoothstep(0, 0.3, u)
	local brace = smoothstep(0.2, 0.4, u)
	local recoil = smoothstep(0.85, 1, u)
	local pull = clamp01(tug) * (1 - recoil)
	-- forward to take hold, then back on the heels, further back on every tug and as it gives
	local lean = 0.18 * reach * (1 - brace) - 0.28 * brace - 0.14 * pull - 0.12 * recoil
	local yaw = -side * 0.22 * reach * (1 - 0.4 * recoil)
	-- both hands ahead and a little up at the arm; each tug draws them down and in
	local lift = 1.7 - 0.35 * pull - 0.5 * recoil
	local near = limb(side, lift, 0.1, 0.25 * reach)
	local far = limb(-side, lift - 0.1, 0.1, -0.3 * reach)
	-- the hips follow the lean so the feet stay planted: the arm's side leads, the other braces
	local front = limb(side, lean + 0.45 * brace, 0.06)
	local rear = limb(-side, lean - 0.3 * brace - 0.1 * pull - 0.15 * recoil, 0.08)
	local rightArm, leftArm = near, far
	local rightLeg, leftLeg = front, rear
	if side == LEFT then
		rightArm, leftArm = far, near
		rightLeg, leftLeg = rear, front
	end
	local id = CFrame.identity
	set(
		out,
		(base["Right Shoulder"] or id):Lerp(rightArm, w),
		(base["Left Shoulder"] or id):Lerp(leftArm, w),
		(base["Right Hip"] or id):Lerp(rightLeg, w),
		(base["Left Hip"] or id):Lerp(leftLeg, w)
	)
	out.RootJoint = (base.RootJoint or id):Lerp(body(lean, side * 0.06 * brace, yaw), w)
	local nod = 0.12 * reach + 0.1 * pull - 0.2 * recoil
	out.Neck = (base.Neck or id):Lerp(head(nod, 0, -side * 0.1 * reach), w)
	return out
end

--[[
	The held victim's counter-pull: the arm on `side` (LEFT/RIGHT, their own) stretched to the
	rescuer, the shoulder hauled up tighter as u (0..1) rises, the torso turned to lead with it.
	The legs and the RootJoint's position stay the Hollow's hold.
]]
function CrewPoses.rescueReach(base: Pose, side: number, u: number): Pose
	local out = table.clone(base)
	local w = smoothstep(0, 0.15, u)
	local tension = smoothstep(0.1, 1, u)
	local tremor = math.sin(u * 40) * 0.04 * tension
	local key = if side == LEFT then "Left Shoulder" else "Right Shoulder"
	local arm = limb(side, 1.45 + 0.3 * tension + tremor, 0.08 + 0.12 * tension, 0.05)
	out[key] = (base[key] or CFrame.identity):Lerp(arm, w)
	-- turned so the reaching shoulder leads (the head turns back to the rescuer); rotation only,
	-- so the root stays where the hold put it
	out.RootJoint = (base.RootJoint or CFrame.identity)
		* body(0.08 * tension * w, -side * 0.05 * tension * w, side * 0.2 * w)
	out.Neck = (base.Neck or CFrame.identity):Lerp(head(-0.1 * tension, 0, -side * 0.25), w)
	return out
end

return CrewPoses

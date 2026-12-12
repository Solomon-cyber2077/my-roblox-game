--[[
	The Ember Watcher's animation, run headless (Logic/EmberDrive, EmberPoses, EmberSprings).

	  lune run ember                      checks (part of `lune run check`)
	  lune run ember --dump=<file.json>   also writes every preview clip, frame by frame, for
	                                      tools/ember/preview_blender.py

	The checks: the rig in src/server/EmberWatcher matches Config/EmberRig; at rest the clasped arms keep their
	bind; a planted foot never slides (walk, patrol and run); the claws reach every grab's hold; no bone snaps
	from one frame to the next (60 a second); every bone stays finite through every clip; the coat springs settle
	back to rest once he stops.
]]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Loader = require("./lib/Loader")
require("./lib/Shim").install()

local CFrame, Vector3 = roblox.CFrame, roblox.Vector3
local Shared = Loader.roots.Shared
local EmberRig = Loader.requireNode(Shared.Config.EmberRig)
local EmberPoses = Loader.requireNode(Shared.Logic.EmberPoses)
local EmberDrive = Loader.requireNode(Shared.Logic.EmberDrive)
local EmberSprings = Loader.requireNode(Shared.Logic.EmberSprings)

local dumpPath: string? = nil
for _, arg in process.args do
	local path = string.match(arg, "^%-%-dump=(.+)$")
	if path then
		dumpPath = path
	end
end

local failures = 0
local function check(ok: boolean, message: string)
	if not ok then
		failures += 1
		print("FAIL  " .. message)
	end
end

local ROOT_HEIGHT = 7.2 -- the Brute's root over the floor (Config/BruteBody: hip 5.2 + 4.0 / 2)
local rig = EmberPoses.rig(EmberRig.bones, ROOT_HEIGHT)

-- 1. the uploaded rig ---------------------------------------------------------------------------------------
do
	local folder = "src/server/EmberWatcher"
	for _, file in { "EmberWatcher.rbxmx", "EmberWatcher_perf.rbxmx" } do
		local path = `{folder}/{file}`
		if not fs.isFile(path) then
			check(false, `{path} is missing`)
			continue
		end
		local model = roblox.deserializeModel(fs.readFile(path))[1]
		local bones = {}
		for _, d in model:GetDescendants() do
			if d.ClassName == "Bone" then
				bones[d.Name] = d
			end
		end
		for _, bone in EmberRig.bones do
			local found = bones[bone.name]
			check(found ~= nil, `{file}: no bone {bone.name}`)
			if found then
				local c = bone.cframe
				local want =
					CFrame.new(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12])
				local off = (found.CFrame.Position - want.Position).Magnitude
				check(
					off < 0.01,
					`{file}: {bone.name} has moved ({off} studs) since Config/EmberRig was written`
				)
			end
		end
		local meshes = 0
		for _, d in model:GetChildren() do
			if d.ClassName == "MeshPart" then
				meshes += 1
			end
		end
		check(meshes == 7, `{file}: {meshes} meshes, expected 7`)
	end
end

-- FK: every bone in the rig's frame under a pose
local function posed(pose): { [string]: any }
	local W = {}
	for _, name in rig.order do
		local parent = rig.parent[name]
		W[name] = (if parent then W[parent] else CFrame.identity)
			* rig.rest[name]
			* (pose[name] or CFrame.identity)
	end
	return W
end

local function angle(cf): number
	local _, a = cf:ToAxisAngle()
	a = math.abs(a)
	return if a > math.pi then 2 * math.pi - a else a -- the same turn the short way round
end

-- 2. at rest the clasp is the bind --------------------------------------------------------------------------------
local restInput: { [string]: any }
do
	local input = {
		state = "Prowl",
		elapsed = 1,
		now = 0,
		seed = 0,
		speed = 0,
		phase = 0,
		hunt = 0,
		lookYaw = 0,
		lookPitch = 0,
		lean = 0,
		turn = 0,
		windup = 0.42,
		stunned = false,
		coil = false,
		grabTime = 0,
		squeeze = 0,
		recoverSeconds = 0.4,
		stumbleFrom = 0.18,
		emergeSeconds = 1.7,
		staggerSeconds = 1.5,
	}
	restInput = input
	local pose = EmberPoses.pose(rig, input)
	local W = posed(pose)
	for _, side in { "L", "R" } do
		for _, f in rig.fingers[side] do
			for _, name in { f.first, f.second, f.third } do
				check(
					angle(pose[name] or CFrame.identity) < 0.15,
					`{name} curls {angle(pose[name])} rad at rest`
				)
			end
		end
		local limb = rig.limbs["Arm" .. side]
		local chestDelta = W.Chest * rig.world.Chest:Inverse()
		local bound = chestDelta * limb.tipAt
		local off = (W[limb.tip].Position - bound).Magnitude
		check(off < 0.05, `the {side} hand leaves the clasp at rest by {off} studs`)
		for _, name in { limb.upper, limb.lower } do
			check(angle(pose[name]) < 0.08, `{name} turns {angle(pose[name])} rad from the bind at rest`)
		end
	end
	for _, foot in { "Foot.L", "Foot.R" } do
		local off = (W[foot].Position - rig.world[foot].Position).Magnitude
		check(off < 0.25, `{foot} stands {off} studs off its rest spot`)
	end
end

-- Clips ----------------------------------------------------------------------------------------------------------

type Event = { at: number, set: { [string]: any } }
type Clip = {
	name: string,
	seconds: number,
	-- the root's speed (studs/s, along its facing) and turn rate (rad/s) at time t
	path: (t: number) -> (number, number),
	-- what the server would set at time t (state, target, grab ...)
	script: (t: number, root: any) -> { [string]: any },
}

local GRAB_HOLDS = {
	Lift = Vector3.new(-1.2, 1.6, -3.4),
	Slam = Vector3.new(-0.9, -6.4, -4.6),
	Reach = Vector3.new(0.3, -2.6, -5.0),
}

local function ramp(t: number, t0: number, t1: number, a: number, b: number): number
	if t <= t0 then
		return a
	elseif t >= t1 then
		return b
	end
	return a + (b - a) * (t - t0) / (t1 - t0)
end

local CHASE = 21 * 0.98 -- the crew's walk times the Brute's chase (Tuning.Crew.WalkSpeed, HollowKinds.Brute)
local SLAM = 0.35 -- Tuning.Grab.Pin.SlamSeconds
local CRUSH = 0.55 -- Tuning.Grab.Crush.Seconds

-- the victim hauled from `from` into the hold over SLAM seconds, on the server's curve (u squared)
local function hauled(from: Vector3, to: Vector3, g: number): Vector3
	local u = math.clamp(g / SLAM, 0, 1)
	return from:Lerp(to, u * u)
end

-- Logic/Grab.squeeze: a beat every `bite` seconds once the snatch settles
local function squeeze(g: number, bite: number): number
	if g < 0.3 then
		return 0
	end
	local u = ((g - 0.3) % bite) / bite
	local tense = math.clamp((u - 0.8) / 0.2, 0, 1)
	return math.max(math.exp(-u * 7), tense * tense * (3 - 2 * tense) * 0.55)
end

-- how far they have torn free at t (each tear lands at `at[i]`, taking them to `to[i]`), and seconds since
-- the last one landed
local function struggle(t: number, at: { number }, to: { number }): (number, number?)
	local escape, since = 0, nil
	for i, when in at do
		if t >= when then
			escape, since = to[i], t - when
		end
	end
	return escape, since
end

local function base(state: string, since: number, t: number): { [string]: any }
	return { state = state, elapsed = t - since }
end

local CLIPS: { Clip } = {
	{
		name = "idle",
		seconds = 9,
		path = function()
			return 0, 0
		end,
		script = function(t)
			return base("Prowl", -5, t)
		end,
	},
	{
		name = "patrol",
		seconds = 7,
		path = function(t)
			return ramp(t, 0.3, 1.3, 0, 11), if t > 4 and t < 5.2 then 0.5 else 0
		end,
		script = function(t)
			return base("Prowl", -5, t)
		end,
	},
	{
		name = "search",
		seconds = 7,
		path = function(t)
			return ramp(t, 0, 0.8, 8, 0), 0
		end,
		script = function(t, root)
			-- he had them, then lost them at 0.5 s
			local s = base("Prowl", 0.5, t)
			if t < 0.5 then
				s.state = "Hunt"
				s.target = root.Position + root.LookVector * 30
			end
			return s
		end,
	},
	{
		name = "alert",
		seconds = 6,
		path = function(t)
			local speed = if t < 1.5
				then 11
				elseif t < 2.1 then ramp(t, 1.5, 2.1, 11, 3)
				else ramp(t, 2.3, 3.3, 3, 25)
			local turn = if t > 1.6 and t < 2.2 then 3.5 else 0
			return speed, turn
		end,
		script = function(t, _root)
			local s = base(if t < 1.5 then "Prowl" else "Hunt", if t < 1.5 then -5 else 1.5, t)
			if t >= 1.5 then
				-- someone to his right, behind: he turns on them and runs
				s.target = Vector3.new(60, 0, 20)
			end
			return s
		end,
	},
	{
		name = "chase",
		seconds = 7,
		path = function(t)
			-- his chase speed (Tuning.HollowKinds.Brute.chase of the crew's walk), weaving after them
			return ramp(t, 0, 0.8, 12, CHASE), math.sin(t * 1.3) * 1.0
		end,
		script = function(t, root)
			-- they run ahead of him; from 4 s he closes on them, the last few studs within his reach
			local s = base("Hunt", -3, t)
			local gap = if t < 4 then 16 else ramp(t, 4, 6.5, 16, 3)
			s.target = root.Position
				+ root.LookVector * gap
				+ root.RightVector * (1.6 * math.sin(t * 0.7))
				+ Vector3.new(0, -4.2, 0)
			return s
		end,
	},
	{
		name = "attack_lift",
		seconds = 8,
		path = function(t)
			return if t < 1.2 then CHASE elseif t < 1.85 then ramp(t, 1.2, 1.6, CHASE, 0) else 0, 0
		end,
		script = function(t, root)
			local s
			if t < 1.4 then
				s = base("Hunt", -3, t)
				s.coil = t > 1.0
			elseif t < 1.82 then
				s = base("Windup", 1.4, t)
			elseif t < 2.22 then
				s = base("Recover", 1.82, t)
			elseif t < 6.6 then
				local g = t - 2.22
				s = base("Grab", 2.22, t)
				s.grab = "Lift"
				s.hold = GRAB_HOLDS.Lift
				-- snatched from where they stood, hauled up into his claws
				s.held = hauled(Vector3.new(-0.6, -4.2, -5.2), GRAB_HOLDS.Lift, g)
				s.grabTime = g
				s.squeeze = squeeze(g, 1.2)
				-- they tear at his grip three times
				s.escape, s.jolt = struggle(t, { 3.0, 3.7, 5.3 }, { 0.12, 0.3, 0.45 })
				if t > 4.2 then
					-- a crewmate coming in on his left
					s.strike = t - 4.2
					s.strikeDir = Vector3.new(-0.75, 0, -0.66).Unit
				end
			else
				-- the train is leaving: he drops them and staggers
				s = base("Reel", 6.6, t)
			end
			if t < 6.6 then
				s.target = root.Position
					+ root.LookVector * (if t < 1 then 7 else 5)
					+ Vector3.new(0, -4.2, 0)
			end
			return s
		end,
	},
	{
		name = "pin_crush",
		seconds = 7,
		path = function()
			return 0, 0
		end,
		script = function(t)
			-- lifted; a missed press and he drives them down under his claw; the pin fades; the crush
			local s = base("Grab", 0, t)
			if t < 1.6 then
				s.grab = "Lift"
				s.hold = GRAB_HOLDS.Lift
				s.grabTime = t + 2
				s.squeeze = squeeze(t + 2, 1.2)
				return s
			end
			local g = t - 1.6
			s.grab = "Slam"
			s.hold = GRAB_HOLDS.Slam
			s.held = hauled(GRAB_HOLDS.Lift, GRAB_HOLDS.Slam, g)
			s.grabTime = g
			s.squeeze = squeeze(g, 1.0)
			s.escape, s.jolt = struggle(t, { 2.8 }, { 0.2 })
			s.pinFade = ramp(t, 2.4, 5.2, 0, 1)
			if t > 3.3 and t < 4.4 then
				s.strike = t - 3.3
				s.strikeDir = Vector3.new(0.8, 0, -0.6).Unit
			end
			if t > 5.2 then
				s.crush = t - 5.2
			end
			return s
		end,
	},
	{
		name = "reach_in",
		seconds = 6,
		path = function()
			return 0, 0
		end,
		script = function(t, root)
			if t < 1.4 then
				-- at the window: the tell
				local s = base("Hunt", -3, t)
				s.tell = "Window"
				s.target = root.Position + root.LookVector * 7 + Vector3.new(0, -2.6, 0)
				return s
			end
			local g = t - 1.4
			local s = base("Grab", 1.4, t)
			s.grab = "Reach"
			s.hold = GRAB_HOLDS.Reach
			s.held = hauled(Vector3.new(0.3, -2.6, -7.4), GRAB_HOLDS.Reach, g)
				+ Vector3.new(0, 0, math.min(math.max(g - 0.35, 0) / 4, 1) * 1.2)
			s.grabTime = g
			s.squeeze = squeeze(g, 1.1)
			s.escape, s.jolt = struggle(t, { 3.2, 4.4 }, { 0.15, 0.35 })
			return s
		end,
	},
	{
		name = "flash",
		seconds = 4.5,
		path = function(t)
			return if t < 1 then 10 elseif t < 3 then 0 else ramp(t, 3, 4, 0, 8), 0
		end,
		script = function(t, root)
			if t < 1 then
				local s = base("Hunt", -2, t)
				s.target = root.Position + root.LookVector * 20
				return s
			elseif t < 2.6 then
				local s = base("Stunned", 1, t)
				s.stunned = true
				return s
			end
			return base("Repelled", 2.6, t)
		end,
	},
	{
		name = "emerge_rise",
		seconds = 3.2,
		path = function()
			return 0, 0
		end,
		script = function(t)
			local s = base(if t < 1.7 then "Emerge" else "Prowl", if t < 1.7 then 0 else 1.7, t)
			s.emerge = "Rise"
			return s
		end,
	},
	{
		name = "emerge_climb",
		seconds = 3.2,
		path = function()
			return 0, 0
		end,
		script = function(t)
			local s = base(if t < 1.7 then "Emerge" else "Prowl", if t < 1.7 then 0 else 1.7, t)
			s.emerge = "Climb"
			return s
		end,
	},
	{
		name = "dormant_wake",
		seconds = 5,
		path = function()
			return 0, 0
		end,
		script = function(t)
			if t < 2.5 then
				return base("Dormant", 0, t)
			end
			local s = base(if t < 4.2 then "Emerge" else "Prowl", if t < 4.2 then 2.5 else 4.2, t)
			s.emerge = "Wake"
			return s
		end,
	},
	{
		name = "withdraw",
		seconds = 6,
		path = function(t)
			return if t < 1.5 then 0 else ramp(t, 1.5, 2.5, 0, 11), if t > 1.2 and t < 2.0 then 3.9 else 0
		end,
		script = function(t)
			-- the train has gone: he turns his back on the platform and walks off into the dark
			return base("Prowl", -5, t)
		end,
	},
}

local FPS = 24
local SIM = 60

local clipsOut = {}
local worstTurn = { value = 0, where = "" }
local fingerLag, fingerOwn = 0, 0 -- the most a hand's fingers part from moving as one (springs, own motion)
local worstShift = { value = 0, where = "" }
local maxSlide = { walk = 0, run = 0 }
for _, clip in CLIPS do
	local drive = EmberDrive.new(rig, 17)
	local root = CFrame.new(0, ROOT_HEIGHT, 0)
	local yaw = 0
	local frames = {}
	local steps = math.floor(clip.seconds * SIM)
	local recordEvery = SIM / FPS
	local nextRecord = 0
	local planted: { [string]: any } = {}
	local finite = true
	local stoppedFor = 0
	local prev: { [string]: any }? = nil
	for i = 0, steps do
		local t = i / SIM
		local dt = 1 / SIM
		local speed, turnRate = clip.path(t)
		yaw += turnRate * dt
		local facing = CFrame.Angles(0, yaw, 0)
		local velocity = facing.LookVector * speed
		root = CFrame.new(root.Position + velocity * dt) * facing
		local s = clip.script(t, root)
		local frame = {
			clock = t,
			now = t,
			root = root,
			velocity = velocity,
			state = s.state,
			elapsed = s.elapsed,
			target = s.target,
			emerge = s.emerge,
			windup = 0.42,
			stunned = s.stunned or false,
			coil = s.coil or false,
			grab = s.grab,
			hold = s.hold,
			grabTime = s.grabTime or 0,
			squeeze = s.squeeze or 0,
			crush = s.crush,
			strike = s.strike,
			coat = true,
			recoverSeconds = 0.4,
			stumbleFrom = 0.18,
			emergeSeconds = 1.7,
			staggerSeconds = 1.5,
			held = s.held,
			escape = s.escape,
			jolt = s.jolt,
			strikeDir = s.strikeDir,
			tell = s.tell,
			pinFade = s.pinFade,
			slamSeconds = SLAM,
			crushSeconds = CRUSH,
		}
		local pose = EmberDrive.step(drive, dt, frame)
		-- each claw's fingers move on their own: they trail and roll after the hand (springs) and ripple, drum
		-- and twitch on top of its grip
		for _, side in { "L", "R" } do
			local spring = drive.fingers[side]
			local legs = drive.legs
			local grip = if legs then (if side == "L" then legs.gripL else legs.gripR) else nil
			if spring and grip and i > 3 then
				local goal = EmberPoses.curls(rig, side, grip)
				local lo, hi, elo, ehi = math.huge, -math.huge, math.huge, -math.huge
				for k = 1, #goal do
					lo, hi = math.min(lo, spring.x[k] - goal[k]), math.max(hi, spring.x[k] - goal[k])
					elo, ehi = math.min(elo, grip.each[k]), math.max(ehi, grip.each[k])
				end
				fingerLag, fingerOwn = math.max(fingerLag, hi - lo), math.max(fingerOwn, ehi - elo)
			end
		end
		-- no bone snaps from one frame to the next (a change of state or hold eases or is driven): the lunge,
		-- the fastest thing he does, turns about 0.5 rad in a frame; a snap is 0.8 rad or more
		if prev and i > 3 then
			for name, cf in pose do
				local was = prev[name]
				if was then
					local turn = angle(was:Inverse() * cf)
					local shift = (cf.Position - was.Position).Magnitude
					if turn > worstTurn.value then
						worstTurn.value, worstTurn.where =
							turn, `{clip.name} {name} at {string.format("%.2f", t)} s`
					end
					if shift > worstShift.value then
						worstShift.value, worstShift.where =
							shift, `{clip.name} {name} at {string.format("%.2f", t)} s`
					end
				end
			end
		end
		prev = pose
		local W = posed(pose)
		local rigRoot = root * CFrame.new(0, -ROOT_HEIGHT, 0)
		for _, cf in pose do
			local p = cf.Position
			local x, y, z = cf:ToEulerAnglesXYZ()
			if p.X ~= p.X or x ~= x or y ~= y or z ~= z or math.abs(p.Magnitude) > 50 then
				finite = false
			end
		end
		-- planted feet stay put in the world (walk and run clips, once at speed)
		if (clip.name == "patrol" or clip.name == "chase") and t > 2 and s.state ~= "Grab" then
			local legs = if clip.name == "chase" then "run" else "walk"
			for _, foot in { "Foot.L", "Foot.R" } do
				local at = rigRoot * W[foot].Position
				local low = W[foot].Position.Y < 0.72 -- flat on the ground
				local was = planted[foot]
				if low and was then
					local slide = (Vector3.new(at.X, 0, at.Z) - Vector3.new(was.X, 0, was.Z)).Magnitude
					maxSlide[legs] = math.max(maxSlide[legs], slide)
				elseif low then
					planted[foot] = at
				else
					planted[foot] = nil
				end
			end
		end
		-- the holding claw reaches its prey once the grab has settled (the free claw may stretch to strike)
		-- (the snatch and the slam take SLAM seconds to bring them in; the pin's body lands just after)
		if s.grab and (s.grabTime or 0) > SLAM + 0.1 then
			local short = EmberPoses.shortfall("ArmL")
			check(
				short < 0.35,
				`{clip.name}: the left claw falls {short} studs short of the {s.grab} hold at {t}`
			)
			if not s.strike and not s.crush then
				local other = EmberPoses.shortfall("ArmR")
				check(other < 0.35, `{clip.name}: the right claw falls {other} studs short ({s.grab}) at {t}`)
			end
		end
		if clip.name == "patrol" and t > 6.9 then
			stoppedFor += 1
		end
		if i >= nextRecord then
			nextRecord += recordEvery
			local bones = {}
			for name, cf in W do
				bones[name] = { cf:GetComponents() }
			end
			table.insert(frames, { root = { rigRoot:GetComponents() }, bones = bones })
		end
	end
	check(finite, `{clip.name}: a bone went non-finite or flew off`)
	table.insert(clipsOut, { name = clip.name, fps = FPS, frames = frames })
	print(string.format("%-14s %3d frames", clip.name, #frames))
end
check(maxSlide.walk < 0.35, `a planted foot slides {maxSlide.walk} studs on the patrol walk`)
check(maxSlide.run < 0.5, `a planted foot slides {maxSlide.run} studs at a run`)
print(string.format("planted-foot slide: walk %.2f, run %.2f studs", maxSlide.walk, maxSlide.run))
check(fingerLag > 0.15, `the fingers never part from moving as one (spring spread {fingerLag} rad)`)
check(fingerOwn > 0.1, `no finger ever moves on its own (spread {fingerOwn} rad)`)
check(fingerLag < 1.0, `a finger strays {fingerLag} rad from its hand's grip`)
print(
	string.format(
		"fingers: springs part them by up to %.2f rad, their own motion by %.2f rad",
		fingerLag,
		fingerOwn
	)
)
check(worstTurn.value < 0.6, `a bone snaps {worstTurn.value} rad in one frame ({worstTurn.where})`)
check(worstShift.value < 0.6, `a bone jumps {worstShift.value} studs in one frame ({worstShift.where})`)
print(
	string.format(
		"fastest bone: %.2f rad/frame (%s), %.2f studs/frame (%s)",
		worstTurn.value,
		worstTurn.where,
		worstShift.value,
		worstShift.where
	)
)

-- the claws grip, the toes take the kneel, the joint helpers take half their joint (where the rig has them)
if #rig.fingers.L > 0 then
	local function at(over: { [string]: any })
		local input = table.clone(restInput)
		for k, v in over do
			input[k] = v
		end
		local pose = EmberPoses.pose(rig, input)
		EmberPoses.helpers(rig, pose)
		return pose
	end
	local hold = Vector3.new(0, 2.5, -2.6)
	local lift = at({
		state = "Grab",
		grab = "Lift",
		hold = hold,
		held = hold,
		grabTime = 1.5,
		squeeze = 0.5,
		hunt = 1,
	})
	for _, side in { "L", "R" } do
		for _, f in rig.fingers[side] do
			if not f.thumb then
				local a = angle(lift[f.second :: string] or CFrame.identity)
					+ (if f.third then angle(lift[f.third :: string] or CFrame.identity) else 0)
				check(a > 1.2, `{f.second} and on curl only {a} rad round a held victim`)
			end
		end
	end
	local pin =
		at({ state = "Grab", grab = "Slam", hold = hold, held = hold, grabTime = 2, squeeze = 0.5, hunt = 1 })
	local toe = angle(pin["Toe.R"] or CFrame.identity)
	check(toe > 0.8, `kneeling, the right toes bend only {toe} rad`)
	for _, h in rig.helpers do
		local whole = angle(pin[h.source] or CFrame.identity)
		local half = angle(pin[h.name] or CFrame.identity)
		check(
			math.abs(half - whole * EmberPoses.helperShare(whole)) < 0.02,
			`{h.name} turns {half} rad, its share of {h.source} ({whole} rad) is {whole * EmberPoses.helperShare(
				whole
			)}`
		)
	end
	local windup = at({ state = "Windup", elapsed = 0.42, hunt = 1 })
	local open = angle(windup["Index1.R"] or CFrame.identity)
	check(open > 0.15, `the claws spread only {open} rad in the windup`)
	print(
		string.format(
			"claws: lift curl %.2f rad past the knuckle, kneeling toes %.2f rad, %d helpers",
			angle(lift["Middle2.R"]) + angle(lift["Middle3.R"] or CFrame.identity),
			toe,
			#rig.helpers
		)
	)
end

-- the coat settles once he stands still
do
	local drive = EmberDrive.new(rig, 3)
	local root = CFrame.new(0, ROOT_HEIGHT, 0)
	for i = 1, 600 do
		local t = i / 60
		local speed = if t < 4 then 24 else 0
		root = CFrame.new(root.Position + Vector3.new(0, 0, -speed / 60))
		EmberDrive.step(drive, 1 / 60, {
			clock = t,
			now = t,
			root = root,
			velocity = Vector3.new(0, 0, -speed),
			state = "Hunt",
			elapsed = t,
			windup = 0.42,
			stunned = false,
			coil = false,
			grabTime = 0,
			squeeze = 0,
			coat = true,
			recoverSeconds = 0.4,
			stumbleFrom = 0.18,
			emergeSeconds = 1.7,
			staggerSeconds = 1.5,
		})
	end
	local worst = EmberSprings.restless(drive.springs)
	check(worst < 0.05, `the coat is still swinging ({worst} rad/s) six seconds after he stopped`)
end

-- the builder: the Brute is built as him from the rig files -----------------------------------------------------------
do
	local HollowBuilder = Loader.requireNode(Loader.roots.Server.Builders.HollowBuilder)
	local folder = roblox.Instance.new("Folder")
	for _, file in { "EmberWatcher.rbxmx", "EmberWatcher_perf.rbxmx" } do
		roblox.deserializeModel(fs.readFile("src/server/EmberWatcher/" .. file))[1].Parent = folder
	end
	HollowBuilder.EmberRigs = folder
	local ok, model = pcall(HollowBuilder.build, CFrame.new(0, ROOT_HEIGHT, 0), "Brute")
	check(ok, `the builder failed: {model}`)
	if ok then
		check(model:GetAttribute("Body") == "Ember", "the Brute was not built as the Ember Watcher")
		local rigRoot = model:FindFirstChild("EmberRoot")
		local bones, quality, perf, flames = 0, 0, 0, 0
		for _, d in model:GetDescendants() do
			if d.ClassName == "Bone" then
				bones += 1
			elseif d.ClassName == "MeshPart" then
				local tags = d:GetTags()
				if string.sub(d.Name, 1, 8) == "EW_Flame" then
					flames += 1
					check(d.Material == roblox.Enum.Material.Neon, "the flame is not Neon")
				elseif table.find(tags, "Detail") then
					quality += 1
				elseif table.find(tags, "DetailFallback") then
					perf += 1
				end
				check(d.CanCollide == false and d.CanQuery == false, `{d.Name} can be hit`)
				local weld = d:FindFirstChildOfClass("Weld")
				check(weld ~= nil and weld.Part0 == rigRoot, `{d.Name} is not welded to his rig`)
			end
		end
		check(bones == #EmberRig.bones, `{bones} bones built, expected {#EmberRig.bones}`)
		check(
			quality == 6 and perf == 6 and flames == 1,
			`meshes: {quality} Quality, {perf} Performance, {flames} flame`
		)
		local coat = model:FindFirstChild("EW_Coat")
		check(coat ~= nil and coat.DoubleSided == true, "the coat is not double-sided")
		local wick = rigRoot and rigRoot:FindFirstChild("Wick")
		if wick then
			local at = wick.CFrame.Position
			check(
				math.abs(at.Y - 12.65) < 0.05 and math.abs(at.Z + 0.057) < 0.05,
				`the wick light sits at {at}`
			)
			local light = wick:FindFirstChildOfClass("PointLight")
			check(
				light ~= nil and light.Range >= 18 and light.Range <= 20,
				"the flame light's range is not 18-20"
			)
		else
			check(false, "no Wick attachment")
		end
		check(model:FindFirstChild("Head") ~= nil, "no Head part for the grab camera")
		print(`builder: {bones} bones, {quality} Quality + {perf} Performance meshes, {flames} flame`)
	end
end

if dumpPath then
	local rest = {}
	for name, cf in rig.world do
		rest[name] = { cf:GetComponents() }
	end
	fs.writeFile(
		dumpPath,
		serde.encode("json", { rig = rig.order, parent = rig.parent, rest = rest, clips = clipsOut })
	)
	print("wrote " .. dumpPath)
end

if failures > 0 then
	print(`{failures} Ember Watcher check(s) failed`)
	process.exit(1)
end
print("Ember Watcher animation: all checks passed")

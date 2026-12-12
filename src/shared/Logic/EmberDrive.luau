--!strict
--[[
	The Ember Watcher's animation, frame to frame (Logic/EmberPoses for the body, Logic/EmberSprings for the
	coat). Pure: Controllers/HollowAnimator feeds it what the server set on the Hollow (state, target, grab)
	and where its root is; .lune/ember.luau feeds it a scripted path for the Blender preview. Both
	get the same body.

	What it keeps between frames
	  gait     the phase, run on the eased speed so a foot planted stays planted
	  hunt     0 on patrol .. 1 hunting, eased both ways: the hands leave his back and come back
	  look     the head following its prey, or a search that holds and moves on; on first sight it snaps
	  turn     as his root swings round, his body comes round after it on a spring, the head first
	  alert    seconds since he caught sight of someone; searching: since he lost them
	  coat     the springs, driven by how his hips actually move through the world
	  blend    a change of state (coil, windup, lunge, a grab, a flinch) eases from the body he had; the lift
	           driven down into the pin is the pose's own motion, on the server's curve
	  tell     seconds at a door or window before he reaches in
	  fingers  each finger on a spring after its pose, the little finger slowest, so a claw closes and opens in a
	           roll rather than all at once; they trail when the hand swings toward its palm and flick on past
	           when it stops (near and on screen, with the coat)
]]

local EmberPoses = require(script.Parent.EmberPoses)
local EmberSprings = require(script.Parent.EmberSprings)

export type Frame = {
	clock: number, -- os.clock(): frame timing
	now: number, -- the shared clock the server stamps (StateAt, GrabAt)
	root: CFrame, -- the HumanoidRootPart
	velocity: Vector3, -- its velocity (world)
	state: string,
	elapsed: number, -- seconds in the state
	target: Vector3?, -- the prey he is after (world), if any
	emerge: string?,
	windup: number,
	stunned: boolean,
	coil: boolean,
	grab: string?,
	hold: Vector3?,
	grabTime: number,
	squeeze: number,
	crush: number?,
	strike: number?,
	coat: boolean, -- step the coat springs (near and on screen)
	recoverSeconds: number,
	stumbleFrom: number,
	emergeSeconds: number,
	staggerSeconds: number,
	held: Vector3?, -- the victim's root, from the HumanoidRootPart (where they really are)
	escape: number?, -- 0..1 how far they have torn free
	jolt: number?, -- clock seconds since a tear last landed
	strikeDir: Vector3?, -- flat, from the HumanoidRootPart: the crewmate he swings at
	tell: string?, -- the door or window he is about to reach in through
	pinFade: number?, -- 0..1 through the pin's fade
	slamSeconds: number?,
	crushSeconds: number?,
}

export type Drive = {
	rig: EmberPoses.Rig,
	seed: number,
	springs: EmberSprings.State,
	coatTurns: { [string]: CFrame },
	phase: number,
	speed: number,
	hunt: number,
	lookYaw: number,
	lookPitch: number,
	turn: number,
	turnVel: number,
	yaw: number?,
	yawRate: number,
	yawAccel: number,
	alertAt: number?,
	lostAt: number?,
	hadTarget: boolean,
	hips: Vector3?,
	hipsVel: Vector3?,
	accel: Vector3,
	head: Vector3?, -- his head in the world, last frame (the flame and wax read how it moves)
	headVel: Vector3?,
	headAccel: Vector3, -- in his own frame, eased
	lean: number,
	pose: EmberPoses.Pose,
	poseKey: string,
	blendFrom: EmberPoses.Pose?,
	blendAt: number,
	blendFor: number,
	legs: EmberPoses.Legs?,
	tellAt: number?,
	fingers: { [string]: { x: { number }, v: { number } } }, -- each finger's curl, then the hand's hook and splay
	hand: { [string]: Vector3 }, -- each hand in the world, last frame
	handVel: { [string]: Vector3 },
	handAccel: { [string]: Vector3 }, -- eased
}

local EmberDrive = {}

local SPEED_RESPONSE = 9 -- 1/s: how fast the gait takes up a change of speed
local HUNT_UP, HUNT_DOWN = 3.5, 0.9 -- 1/s: the hands leave his back quickly and come back slowly
local TURN_OMEGA = 8 -- the body coming round after the root
local TURN_MAX = 1.1
local LOOK_CAP = 1.45 -- radians either way, head, neck and chest together

-- poses a change of state eases out of (seconds), by what it changes to
local BLEND: { [string]: number } = {
	Tell = 0.25,
	Coil = 0.14,
	Windup = 0.1,
	Recover = 0.06,
	["Grab:Lift"] = 0.16,
	["Grab:Reach"] = 0.12,
	["Grab:Slam"] = 0.12, -- the pose drives him down from the lift itself (the server's curve); the held crouch eases out
	Stunned = 0.14, -- a flinch: fast, but a claw still travels to his flame rather than appearing there
	Repelled = 0.2,
	Reel = 0.12,
	Emerge = 0,
	Dormant = 0.3,
}
local DEFAULT_BLEND = 0.3
local FINGER_OMEGA = { 20, 19, 17, 15, 13 } -- thumb .. little finger: the little finger comes last
local FINGER_ZETA = 0.5 -- a little overshoot: they snap and settle
local FINGER_LAG = 0.5 -- radians a finger trails per 100 studs/s^2 the hand moves toward its palm, near settled
local FINGER_SLACK = 1.2 -- the most a finger strays from its pose (radians)
local HAND_OMEGA = 16 -- the hook and splay follow a little slower than the fingers
local FROM_GRAB = 0.2 -- letting go: his claws leave the victim this gently whatever comes next

local function wrap(a: number): number
	return (a + math.pi) % (2 * math.pi) - math.pi
end

local function yawOf(cf: CFrame): number
	local look = cf.LookVector
	return math.atan2(-look.X, -look.Z)
end

-- quick out of the old body, settling into the new (not so front-loaded that a bone jumps on the first frame)
local function ease(t: number): number
	t = math.clamp(t, 0, 1)
	return 1 - (1 - t) * (1 - t)
end

function EmberDrive.new(rig: EmberPoses.Rig, seed: number): Drive
	return {
		rig = rig,
		seed = seed,
		springs = EmberSprings.new(),
		coatTurns = {},
		phase = seed % 7,
		speed = 0,
		hunt = 0,
		lookYaw = 0,
		lookPitch = 0,
		turn = 0,
		turnVel = 0,
		yaw = nil,
		yawRate = 0,
		yawAccel = 0,
		alertAt = nil,
		lostAt = nil,
		hadTarget = false,
		hips = nil,
		hipsVel = nil,
		accel = Vector3.zero,
		head = nil,
		headVel = nil,
		headAccel = Vector3.zero,
		lean = 0,
		pose = {},
		poseKey = "",
		blendFrom = nil,
		blendAt = 0,
		blendFor = 0,
		legs = nil,
		tellAt = nil,
		fingers = {},
		hand = {},
		handVel = {},
		handAccel = {},
	}
end

local HUNTING = { Hunt = true, Windup = true, Recover = true, Grab = true }

-- One frame: each bone's Transform.
function EmberDrive.step(d: Drive, dt: number, f: Frame): EmberPoses.Pose
	dt = math.clamp(dt, 1e-4, 0.1)
	local rig = d.rig
	local root = f.root
	local flat = Vector3.new(f.velocity.X, 0, f.velocity.Z)
	local speed = flat.Magnitude
	d.speed += (speed - d.speed) * (1 - math.exp(-SPEED_RESPONSE * dt))
	if d.speed < 0.05 then
		d.speed = 0
	end
	d.phase += dt * EmberPoses.cadence(d.speed) -- never wrapped: footfalls are read off it (HollowMotion.plants)

	-- the way he faces: the body comes round after the root on a spring
	local yaw = yawOf(root)
	if d.yaw then
		local delta = wrap(yaw - (d.yaw :: number))
		local rate = delta / dt
		d.yawAccel = (rate - d.yawRate) / dt
		d.yawRate += (rate - d.yawRate) * (1 - math.exp(-12 * dt))
		d.turn = math.clamp(d.turn - delta, -TURN_MAX, TURN_MAX)
	end
	d.yaw = yaw
	local accelTurn = -TURN_OMEGA * TURN_OMEGA * d.turn - 2 * TURN_OMEGA * d.turnVel
	d.turnVel += accelTurn * dt
	d.turn += d.turnVel * dt
	local body = root * CFrame.Angles(0, d.turn, 0)

	-- prey: first sight snaps him to attention; losing them, he searches
	local hasTarget = f.target ~= nil
	if hasTarget and not d.hadTarget then
		d.alertAt = f.clock
		d.lostAt = nil
	elseif not hasTarget and d.hadTarget and HUNTING[f.state] == nil then
		d.lostAt = f.clock
	end
	d.hadTarget = hasTarget
	local alert = if d.alertAt and f.clock - d.alertAt < 1.3 then f.clock - d.alertAt else nil
	local searching = if d.lostAt
			and f.clock - d.lostAt < 6
			and not hasTarget
		then f.clock - d.lostAt
		else nil

	local hunting = HUNTING[f.state] == true or hasTarget or f.stunned
	local huntGoal = if hunting then 1 else 0
	local rate = if huntGoal > d.hunt then HUNT_UP else HUNT_DOWN
	d.hunt += (huntGoal - d.hunt) * (1 - math.exp(-rate * dt))

	-- the look
	local goalYaw, goalPitch
	local follow = 3.2
	if f.target then
		local at = body:PointToObjectSpace(f.target)
		local head = Vector3.new(0, 12.3 - rig.rootHeight, 0)
		local to = at - head
		goalYaw = math.clamp(math.atan2(-to.X, -to.Z), -LOOK_CAP, LOOK_CAP)
		goalPitch = math.clamp(math.atan2(to.Y, Vector3.new(to.X, 0, to.Z).Magnitude), -0.7, 0.35)
		local near = Vector3.new(to.X, 0, to.Z).Magnitude < 12
		follow = if alert and alert < 0.35 then 16 elseif near then 11 else 6
	else
		local wide = if searching then 1 elseif d.speed < 2 then 0.55 else 0.12
		goalYaw, goalPitch = EmberPoses.scan(f.now, d.seed, wide)
		follow = if searching then 4.5 else 2.6
	end
	-- a turn of the body the head leads: the look keeps the way he is turning to
	goalYaw = math.clamp(goalYaw - d.turn * 0.6, -LOOK_CAP, LOOK_CAP)
	local k = 1 - math.exp(-follow * dt)
	d.lookYaw += (goalYaw - d.lookYaw) * k
	d.lookPitch += (goalPitch - d.lookPitch) * k

	-- the coat and the lean read how his hips move through the world
	local hipsWorld = (root * CFrame.new(0, -rig.rootHeight, 0))
		* (if d.legs then d.legs.hips else Vector3.zero)
	if d.hips then
		local vel = (hipsWorld - (d.hips :: Vector3)) / dt
		if d.hipsVel then
			local acc = (vel - (d.hipsVel :: Vector3)) / dt
			d.accel += (root:VectorToObjectSpace(acc) - d.accel) * (1 - math.exp(-25 * dt))
		end
		d.hipsVel = vel
	end
	d.hips = hipsWorld
	local forward = -math.clamp(d.accel.Z, -60, 60)
	d.lean += (math.clamp(forward * 0.004, -0.12, 0.12) - d.lean) * (1 - math.exp(-6 * dt))

	-- the reach-in tell: how long he has been at the frame
	if f.tell and f.state == "Hunt" then
		d.tellAt = d.tellAt or f.clock
	else
		d.tellAt = nil
	end

	local heading = root:VectorToObjectSpace(flat)
	local input: EmberPoses.Input = {
		state = f.state,
		elapsed = f.elapsed,
		now = f.now,
		seed = d.seed,
		speed = d.speed,
		phase = d.phase,
		heading = if speed > 0.5 then heading else nil,
		hunt = d.hunt,
		lookYaw = d.lookYaw,
		lookPitch = d.lookPitch,
		lean = d.lean,
		turn = d.turn,
		yawRate = d.yawRate,
		alert = alert,
		searching = searching,
		emerge = f.emerge,
		windup = f.windup,
		stunned = f.stunned,
		coil = f.coil,
		grab = f.grab,
		hold = f.hold,
		grabTime = f.grabTime,
		squeeze = f.squeeze,
		crush = f.crush,
		strike = f.strike,
		recoverSeconds = f.recoverSeconds,
		stumbleFrom = f.stumbleFrom,
		emergeSeconds = f.emergeSeconds,
		staggerSeconds = f.staggerSeconds,
		prey = if f.target then root:PointToObjectSpace(f.target) else nil,
		held = f.held,
		escape = f.escape,
		jolt = f.jolt,
		strikeDir = f.strikeDir,
		tell = if d.tellAt then f.clock - (d.tellAt :: number) else nil,
		pinFade = f.pinFade,
		slamSeconds = f.slamSeconds,
		crushSeconds = f.crushSeconds,
	}
	local target, legs = EmberPoses.pose(rig, input)
	d.legs = legs

	-- his head through the world: the flame streams back from it and swings after it
	local headWorld = (root * CFrame.new(0, -rig.rootHeight, 0))
		* EmberPoses.frameOf(rig, target, "Head").Position
	local headVel = if d.head then (headWorld - (d.head :: Vector3)) / dt else Vector3.zero
	if d.headVel then
		local acc = root:VectorToObjectSpace((headVel - (d.headVel :: Vector3)) / dt)
		local cap = 400
		acc = Vector3.new(
			math.clamp(acc.X, -cap, cap),
			math.clamp(acc.Y, -cap, cap),
			math.clamp(acc.Z, -cap, cap)
		)
		d.headAccel += (acc - d.headAccel) * (1 - math.exp(-25 * dt))
	end
	d.head, d.headVel = headWorld, headVel

	if f.coat then
		d.coatTurns = EmberSprings.step(d.springs, dt, {
			accel = d.accel,
			velocity = root:VectorToObjectSpace(flat),
			yawRate = d.yawRate,
			yawAccel = math.clamp(d.yawAccel, -40, 40),
			legs = legs,
			headAccel = d.headAccel,
			headVelocity = root:VectorToObjectSpace(headVel),
		})
	elseif next(d.coatTurns) ~= nil then
		EmberSprings.reset(d.springs)
		d.coatTurns = {}
	end
	EmberPoses.overlay(rig, target, d.coatTurns)

	-- a change of state eases out of the body he had
	local key = f.state
	if f.state == "Hunt" and d.tellAt then
		key = "Tell"
	elseif f.state == "Hunt" and f.coil then
		key = "Coil"
	elseif f.state == "Grab" and f.grab then
		key = "Grab:" .. (f.grab :: string)
	end
	if key ~= d.poseKey then
		local seconds = BLEND[key] or DEFAULT_BLEND
		if string.sub(d.poseKey, 1, 5) == "Grab:" and string.sub(key, 1, 5) ~= "Grab:" then
			seconds = math.max(seconds, FROM_GRAB)
		end
		if seconds > 0 and next(d.pose) ~= nil then
			d.blendFrom = table.clone(d.pose)
			d.blendAt = f.clock
			d.blendFor = seconds
		else
			d.blendFrom = nil
		end
		d.poseKey = key
	end
	local from = d.blendFrom
	if from then
		local t = (f.clock - d.blendAt) / d.blendFor
		if t >= 1 then
			d.blendFrom = nil
		else
			local e = ease(t)
			for name, value in target do
				local was = from[name]
				if was then
					target[name] = was:Lerp(value, e)
				end
			end
		end
	end
	-- the fingers on their springs, after the hand
	if f.coat and legs.gripL and legs.gripR then
		local base = root * CFrame.new(0, -rig.rootHeight, 0)
		for _, side in { "L", "R" } do
			local grip = (if side == "L" then legs.gripL else legs.gripR) :: EmberPoses.Grip
			local at = if side == "L" then legs.handL else legs.handR
			local palm = if side == "L" then legs.palmL else legs.palmR
			local push = 0
			if at and palm then
				local world = base * at
				local was = d.hand[side]
				local vel = if was then (world - was) / dt else Vector3.zero
				local wasVel = d.handVel[side]
				local acc = d.handAccel[side] or Vector3.zero
				if wasVel then
					local raw = (vel - wasVel) / dt
					if raw.Magnitude > 400 then
						raw = raw.Unit * 400
					end
					acc += (raw - acc) * (1 - math.exp(-25 * dt))
				end
				d.hand[side], d.handVel[side], d.handAccel[side] = world, vel, acc
				push = -acc:Dot(base:VectorToWorldSpace(palm)) * FINGER_LAG / 100
			end
			local goal = EmberPoses.curls(rig, side, grip)
			table.insert(goal, grip.hook)
			table.insert(goal, grip.splay)
			local spring = d.fingers[side]
			if not spring then
				spring = { x = table.clone(goal), v = table.create(#goal, 0) }
				d.fingers[side] = spring
			end
			local steps = math.clamp(math.ceil(dt * 120), 1, 12)
			local h = dt / steps
			for i, g in goal do
				local w = FINGER_OMEGA[i] or HAND_OMEGA
				local force = if i <= 5 then push * w * w else 0
				local x, v = spring.x[i] or g, spring.v[i] or 0
				for _ = 1, steps do
					v += (-w * w * (x - g) - 2 * FINGER_ZETA * w * v + force) * h
					x += v * h
				end
				spring.x[i] = math.clamp(x, g - FINGER_SLACK, g + FINGER_SLACK)
				spring.v[i] = v
			end
			local x = spring.x
			EmberPoses.fingers(rig, target, side, {
				curl = grip.curl,
				hook = x[6],
				splay = math.max(x[7], 0),
				each = grip.each,
			}, x)
		end
	elseif next(d.fingers) ~= nil then
		d.fingers, d.hand, d.handVel, d.handAccel = {}, {}, {}, {}
	end
	EmberPoses.helpers(rig, target)
	d.pose = target
	return target
end

return EmberDrive

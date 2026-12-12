--!strict
--[[
	Procedural animation for the Hollows. Every client writes each joint's
	Motor6D.Transform from the creature's state (the State, StateAt, Emerge and Grab
	attributes the server sets) and its velocity; Animation/HollowPoses does the body
	math. No animation assets.

	  Stalker  a limp when it prowls (one leg strides, the other drags), head lolling;
	           on the hunt it pitches forward and runs with its arms flung back
	  Crawler  a spider's walk on planted hands and feet, elbows and knees high over its
	           back; it rears like a mantis, then pounces
	  Brute    a heavy, rolling stomp that shakes the ground

	Body language (Design step 3, Logic/HollowMotion): the head follows its target (attribute Target)
	with a lag and a per-kind cap, or scans while it prowls; the torso leans into acceleration; feet
	sound on their plants, every other plant while stalking and none while frozen under a look; a
	hunter with Intent or an unmet first-strike warning (WarningCoil) holds the coil. Ordinary
	changes blend over BlendSeconds; coil, windup and lunge snap. Only the nearest FullMotion
	Hollows within SimpleBeyond get the look-at and lean.

	Spawning is a show too: Hollows claw up out of the ground, haul themselves over the
	station's edge out of the dark, or wake in jerks from a slump in a building. A strike
	that lands is a grab (Config/Grabs): the Hollow holds its victim in one of three ways
	and squeezes, bites or yanks on the grab's rhythm. Heads twitch at random, held for a
	beat and released. Poses are smoothed so a state change never pops, and the effects
	(dust, trails, sounds) hang off state changes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local HollowMotion = require(Shared.Logic.HollowMotion)
local Footsteps = require(Shared.Logic.Footsteps)
local BruteSound = require(Shared.Logic.BruteSound)
local Audio = require(Shared.Config.Audio)
local AudioPriority = require(Shared.Config.AudioPriority)
local Foley = require(Shared.Config.Foley)
local Grabs = require(Shared.Config.Grabs)
local Grab = require(Shared.Logic.Grab)
local Difficulty = require(Shared.Config.Difficulty)
local BruteBody = require(Shared.Config.BruteBody)
local EmberWatcher = require(Shared.Config.EmberWatcher)
local EmberRig = require(Shared.Config.EmberRig)
local EmberPoses = require(Shared.Logic.EmberPoses)
local EmberDrive = require(Shared.Logic.EmberDrive)
local Tuning = require(Shared.Config.Tuning)
local Safe = require(Shared.Util.Safe)
local GrimeLevel = require(Shared.Logic.GrimeLevel)

local Registry = require(script.Parent.Parent.Registry)
local HollowPoses = require(script.Parent.Parent.Animation.HollowPoses)
local HollowCosmetics = require(script.Parent.Parent.Visual.HollowCosmetics)
local NightPorter = require(script.Parent.Parent.Visual.NightPorter)
local cosmetics: { [Model]: HollowCosmetics.Handle } = {}

type Pose = HollowPoses.Pose

-- the Ember Watcher's rig on this client (Config/EmberWatcher): his bones, how they move, his flame
type Ember = {
	rigRoot: BasePart,
	bones: { [string]: Bone },
	drive: EmberDrive.Drive,
	wick: Attachment?,
	light: PointLight?,
	flame: BasePart?,
	faceWeld: Weld?,
	wait: number, -- seconds since his bones last moved (far away they move FarRate times a second)
	grabAt: number?, -- the hold he has (a pin restarts its clock)
	escape: number, -- the victim's GrabEscape last frame
	joltAt: number?, -- when a tear last landed (the clock)
	strikeAt: number?, -- the swing at crewmates he last aimed
	strikeDir: Vector3?,
}

type Rig = {
	model: Model,
	root: BasePart,
	kind: string,
	skeleton: HollowPoses.Rig,
	motors: { [string]: Motor6D },
	pose: Pose,
	phase: number,
	smoothedSpeed: number,
	seed: number,
	state: string,
	stateAt: number,
	emerge: string,
	twitch: CFrame,
	twitchUntil: number,
	twitchNext: number,
	trails: { Trail },
	stepSide: number,
	slammed: boolean,
	lungeAt: number,
	bites: number, -- bites of the current hold already sounded
	quietStep: boolean, -- a stalking Hollow sounds every other footfall
	breath: Sound?, -- its stalk breath
	stepCount: number, -- the Brute's footfalls so far (his takes in turn)
	heardEpoch: number, -- HealthController.StopEpoch when its breath was last counted
	frozenAt: number?, -- clock when a look froze it, nil while it moves
	intent: boolean, -- its replicated Intent last frame (the hush starts on the rising edge)
	aim: number, -- the head's yaw now (Logic/HollowMotion)
	lean: number, -- the torso's lean now
	lastVelocity: Vector3,
	poseKey: string, -- the pose it is in: a state, or Coil / Lunge
	blendFrom: Pose?, -- the body a blended change started from
	blendAt: number,
	blendFor: number,
	snap: boolean, -- the next frame jumps straight to the target
	ember: Ember?, -- the Ember Watcher's rig, once it has arrived
	emberTry: number, -- clock when his rig was last looked for
}

local HollowAnimator = {}

local H = Tuning.Hollow
local I = CFrame.identity
local rigs: { [Model]: Rig } = {}
local fxFolder: Folder

local function A(x: number, y: number, z: number): CFrame
	return CFrame.Angles(x, y, z)
end

-- Effects ---------------------------------------------------------------------------------

local function audio(cue: string, position: Vector3, gain: number?, pitch: number?)
	if Registry.AudioController then
		Registry.AudioController.Play(cue, position, gain, pitch)
	end
end

local function shakeNear(position: Vector3, radius: number, amount: number)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and Registry.CameraController then
		local distance = (root.Position - position).Magnitude
		if distance < radius then
			Registry.CameraController.Shake(amount * (1 - distance / radius))
		end
	end
end

local function burst(position: Vector3, color: Color3, count: number, speed: number, size: number, up: number)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(3, 0.2, 3)
	part.CFrame = CFrame.new(position)
	part.Parent = fxFolder
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(color)
	emitter.Lifetime = NumberRange.new(0.8, 1.6)
	emitter.Speed = NumberRange.new(speed * 0.5, speed)
	emitter.SpreadAngle = Vector2.new(70, 70)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Acceleration = Vector3.new(0, up, 0)
	emitter.Drag = 2
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.5), NumberSequenceKeypoint.new(1, size) })
	emitter.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	emitter.RotSpeed = NumberRange.new(-40, 40)
	emitter.Rate = 0
	emitter.Parent = part
	local debris = emitter:Clone()
	debris.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	debris.Color = ColorSequence.new(Color3.fromRGB(40, 34, 30))
	debris.Size = NumberSequence.new(0.25)
	debris.Transparency = NumberSequence.new(0)
	debris.Acceleration = Vector3.new(0, -50, 0)
	debris.Speed = NumberRange.new(speed, speed * 1.8)
	debris.Lifetime = NumberRange.new(0.5, 0.9)
	debris.Parent = part
	emitter:Emit(count)
	debris:Emit(math.floor(count * 0.6))
	task.delay(2.5, function()
		part:Destroy()
	end)
end

local function setTrails(rig: Rig, on: boolean)
	for _, trail in rig.trails do
		trail.Enabled = on
	end
end

local function makeTrails(rig: Rig)
	if rig.kind == "Stalker" then
		return -- no streak behind its claws (owner, 11-11)
	end
	local hands: { string } = if rig.kind == "Brute" then { "RHand" } else { "LHand", "RHand" }
	for _, name in hands do
		local hand = rig.model:FindFirstChild(name) :: BasePart?
		if hand then
			local a0 = Instance.new("Attachment")
			a0.Position = Vector3.new(0, 0.2, 0)
			a0.Parent = hand
			local a1 = Instance.new("Attachment")
			a1.Position = Vector3.new(0, if rig.kind == "Brute" then -2.4 else -1.3, 0)
			a1.Parent = hand
			local trail = Instance.new("Trail")
			trail.Attachment0 = a0
			trail.Attachment1 = a1
			trail.Lifetime = 0.16
			trail.MinLength = 0.05
			trail.FaceCamera = true
			trail.LightInfluence = 1
			trail.Color = ColorSequence.new(Color3.fromRGB(60, 12, 14), Color3.fromRGB(20, 8, 10))
			trail.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.25),
				NumberSequenceKeypoint.new(1, 1),
			})
			trail.Enabled = false
			trail.Parent = hand
			table.insert(rig.trails, trail)
		end
	end
end

local function ground(rig: Rig): Vector3
	return rig.root.Position + Vector3.new(0, rig.skeleton.ground, 0)
end

-- A stalking or coiling Hollow's breath: full within 0.5r, gone past 1.0r (r = 30, Logic/Tells).
-- Frozen under a look it swells and carries further, eased in and out (Tuning.Stalk).
local function breathe(rig: Rig, on: boolean, frozen: boolean, dt: number)
	local sound = rig.breath
	if on and sound == nil then
		local made = Instance.new("Sound")
		made.Name = "StalkBreath"
		made.SoundId = `rbxassetid://{Audio.HollowBreath.id}`
		made.Looped = true
		made.Volume = Audio.HollowBreath.volume
		-- each kind breathes in its own register (Config/Foley), each Hollow a little apart
		made.PlaybackSpeed = (Foley.BreathPitch[rig.kind] or 0.85) * (0.95 + (rig.seed % 10) / 100)
		made.RollOffMode = Enum.RollOffMode.Linear
		made.RollOffMinDistance = Tuning.Stalk.BreathNear * Tuning.Stalk.ReferenceRadius
		made.RollOffMaxDistance = Tuning.Stalk.BreathFar * Tuning.Stalk.ReferenceRadius
		-- a threat cue in the priority table: it ducks feedback and ambience, under the warnings
		made.SoundGroup = if Registry.AudioController then Registry.AudioController.Group("Cues") else nil
		made.Parent = rig.root
		rig.breath = made
		sound = made
	end
	if sound then
		local S = Tuning.Stalk
		local ease = 1 - math.exp(-S.FrozenBreathResponse * dt)
		local volume = Audio.HollowBreath.volume * (if frozen then S.FrozenBreathGain else 1)
		local reach = S.BreathFar * S.ReferenceRadius * (if frozen then S.FrozenBreathReach else 1)
		sound.Volume += (volume - sound.Volume) * ease
		sound.RollOffMaxDistance += (reach - sound.RollOffMaxDistance) * ease
	end
	if sound and sound.IsPlaying ~= on then
		if on then
			sound:Play()
		else
			sound:Stop()
		end
	end
	-- the stop's warning-sound tally (telemetry): this Hollow's breath, once per stop, when it first
	-- comes within earshot of the local character
	local health = Registry.HealthController
	if on and sound and health and rig.heardEpoch ~= health.StopEpoch() then
		local character = Players.LocalPlayer.Character
		local mine = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if mine and (mine.Position - rig.root.Position).Magnitude <= sound.RollOffMaxDistance then
			rig.heardEpoch = health.StopEpoch()
			health.Heard("breath")
		end
	end
end

-- Called when a rig's state changes: sounds and effects that go with the new state.
local function onState(rig: Rig, state: string)
	local position = rig.root.Position
	local pitch = 0.9 + (rig.seed % 30) / 100
	setTrails(rig, false)
	rig.slammed = false
	if state == "Emerge" then
		if rig.emerge == "Wake" then
			audio("HollowWake", position, 1, pitch)
		else
			local at = if rig.emerge == "Climb"
				then position + rig.root.CFrame.LookVector * -3
				else ground(rig)
			burst(at, Color3.fromRGB(46, 40, 36), 30, 9, 3, 3)
			audio("HollowScrabble", position, 1, pitch)
			audio("HollowSpawn", position, 0.9, pitch)
		end
	elseif state == "Windup" then
		if rig.kind == "Brute" then
			audio("HollowWake", position, 1.1, 0.62)
		else
			audio("HollowScream", position, 1, if rig.kind == "Crawler" then 1.35 else pitch)
		end
	elseif state == "Recover" then
		setTrails(rig, true)
		task.delay(0.28, function()
			setTrails(rig, false)
		end)
		if rig.kind ~= "Brute" then
			audio("HollowSwipe", position, 1, pitch)
		end
	elseif state == "Grab" then
		-- the snatch: a scream in the victim's face and the ground jolting
		rig.bites = 0
		audio("HollowScream", position, 1.15, if rig.kind == "Brute" then 0.7 else pitch * 1.1)
		audio("HollowScrabble", position, 0.9, 1.4)
		shakeNear(position, 24, 0.6)
		if rig.kind == "Brute" then
			burst(ground(rig) + rig.root.CFrame.LookVector * 4, Color3.fromRGB(64, 58, 52), 18, 10, 3, 2)
		end
	elseif state == "Reel" then
		audio("HollowWake", position, 0.9, pitch * 1.25)
	end
end

-- A bite, squeeze or yank of a hold: the sound of it.
local function onBite(rig: Rig, def: Grabs.Def)
	local position = rig.root.Position
	if rig.kind == "Brute" then
		audio("HollowSlam", position, 0.55, 1.15)
	elseif def.lying then
		audio("HollowScrabble", position, 0.8, 0.9)
	else
		audio("HollowSwipe", position, 0.8, 0.75)
	end
end

-- The ground under the Brute's feet, as the crew's steps read it (Logic/Footsteps): gravel when
-- nothing is found.
local groundRay = RaycastParams.new()
groundRay.FilterType = Enum.RaycastFilterType.Exclude
local function surfaceUnder(rig: Rig): Footsteps.Surface
	local skip: { Instance } = { rig.model }
	local hollows = Workspace:FindFirstChild("Hollows")
	if hollows then
		table.insert(skip, hollows)
	end
	groundRay.FilterDescendantsInstances = skip
	local hit = Workspace:Raycast(rig.root.Position, Vector3.new(0, rig.skeleton.ground - 3, 0), groundRay)
	if hit == nil then
		return "Gravel"
	end
	local train = Workspace:FindFirstChild("Train")
	return Footsteps.surface({
		material = hit.Material.Name,
		onTrain = train ~= nil and hit.Instance:IsDescendantOf(train),
		slabKind = if hit.Instance.Name == "Top"
			then hit.Instance:GetAttribute("SlabKind") :: string?
			else nil,
		snowy = false,
	})
end

local STALK_NOISE = 0.25 -- share of a stalking Hollow's footfalls that also creak or skip a pebble
-- A foot comes down (Logic/HollowMotion.plants): the Brute shakes the ground, the Stalker's step is
-- soft, the Crawler's a skitter.
local function plantStep(rig: Rig, speed: number, foot: string)
	local position = rig.root.Position
	if rig.kind == "Brute" then
		-- the Brute's own steps (Logic/BruteSound): a heel and its thud over the ground's crunch, the
		-- left leg heavier
		rig.stepCount += 1
		local at = ground(rig)
		local step = BruteSound.step(foot, surfaceUnder(rig), rig.stepCount, math.random())
		audio(step.heel, at, step.gain, step.pitch)
		audio("BruteThud", at, step.thud, step.pitch)
		audio(step.ground, at, 1, step.pitch)
		shakeNear(position, 16, 0.25 * step.gain)
	elseif rig.kind == "Crawler" then
		audio(if speed > 10 then "HollowScrabble" else "HollowStep", position, 0.3, 1.9)
	else
		audio("HollowStep", position, 0.5, 1.15 + rig.stepSide * 0.05)
		-- the Stalker's dragging leg pulls its torn coat along the ground
		if rig.kind == "Stalker" and rig.stepSide > 0 then
			audio("StalkCoat", position, 1, 0.8 + math.random() * 0.1)
		end
	end
	-- stalking between cover, now and then a board creaks or a pebble skips under it (Design step 7)
	if rig.state == "Stalk" and math.random() < STALK_NOISE then
		audio(
			if math.random() < 0.5 then "StalkCreak" else "StalkPebble",
			position,
			1,
			0.9 + math.random() * 0.2
		)
	end
	rig.stepSide = -rig.stepSide
end

local LOOKS = { Stalk = true, Hunt = true, Windup = true }
local SECONDARY = { Prowl = true, Stalk = true, Hunt = true, Windup = true, Recover = true, Repelled = true }

-- Frame ------------------------------------------------------------------------------------------

-- The Ember Watcher ---------------------------------------------------------------------------------------

local emberRig: EmberPoses.Rig? = nil -- the same skeleton for every Ember Watcher (Config/EmberRig)
local function emberSkeleton(): EmberPoses.Rig
	if emberRig == nil then
		local body = BruteBody.current
		emberRig = EmberPoses.rig(EmberRig.bones, body.hip + body.root[2] / 2)
	end
	return emberRig :: EmberPoses.Rig
end

-- His rig, once every bone has arrived on this client; nil until then.
local function emberAttach(rig: Rig): Ember?
	local model = rig.model
	local rigRoot = model:FindFirstChild("EmberRoot")
	if not (rigRoot and rigRoot:IsA("BasePart")) then
		return nil
	end
	local bones: { [string]: Bone } = {}
	for _, d in rigRoot:GetDescendants() do
		if d:IsA("Bone") then
			bones[d.Name] = d
		end
	end
	for _, bone in EmberRig.bones do
		if not bones[bone.name] then
			return nil
		end
	end
	local wick = rigRoot:FindFirstChild("Wick") :: Attachment?
	local face = model:FindFirstChild("Head")
	return {
		rigRoot = rigRoot,
		bones = bones,
		drive = EmberDrive.new(emberSkeleton(), rig.seed),
		wick = wick,
		light = if wick then wick:FindFirstChildOfClass("PointLight") else nil,
		flame = model:FindFirstChild("EW_Flame") :: BasePart?,
		faceWeld = if face then face:FindFirstChild("FaceWeld") :: Weld? else nil,
		wait = 0,
		grabAt = nil,
		escape = 0,
		joltAt = nil,
		strikeAt = nil,
		strikeDir = nil,
	}
end

local WICK = CFrame.new(EmberWatcher.Flame.Wick[1], EmberWatcher.Flame.Wick[2], EmberWatcher.Flame.Wick[3])
local FACE = CFrame.new(0, 1, 0)

-- One frame of the Ember Watcher: his body from Logic/EmberDrive written into his bones, his footfalls, the
-- sounds of his hold, and his flame kept at the wick of his animated head, flickering.
local function animateEmber(
	rig: Rig,
	ember: Ember,
	dt: number,
	now: number,
	clock: number,
	state: string,
	elapsed: number,
	stunned: boolean,
	coiled: boolean,
	windup: number,
	full: boolean,
	distance: number
)
	local model = rig.model
	local performance = Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
	ember.wait += dt
	local rate = if distance > EmberWatcher.FarBeyond
		then EmberWatcher.FarRate
		elseif performance and distance > EmberWatcher.MidBeyond then EmberWatcher.MidRate
		else nil
	if rate and ember.wait < 1 / rate then
		return
	end
	local step = ember.wait
	ember.wait = 0

	-- a hold: its id, how long it has gone on, its squeeze, and a sound on every bite
	local grabId = if state == "Grab" then model:GetAttribute("GrabStyle") :: string? else nil
	local grabAt = (model:GetAttribute("GrabAt") :: number?) or now
	local grabTime = now - grabAt
	local def = if grabId then Grabs.ById[grabId] else nil
	local squeeze = 0
	local hold: Vector3? = nil
	-- the victim: where they really are (hauled in, slammed down), how far they have torn free, their pin
	local held: Vector3? = nil
	local escape = 0
	local pinFade: number? = nil
	if def then
		local victimId = model:GetAttribute("GrabVictim")
		local victim = if typeof(victimId) == "number" then Players:GetPlayerByUserId(victimId) else nil
		local character = victim and victim.Character
		local victimRoot = character and character:FindFirstChild("HumanoidRootPart")
		if victimRoot and victimRoot:IsA("BasePart") then
			held = rig.root.CFrame:PointToObjectSpace(victimRoot.Position)
		end
		if character then
			escape = (character:GetAttribute("GrabEscape") :: number?) or 0
			local from = character:GetAttribute("PinFadeFrom") :: number?
			local to = character:GetAttribute("PinFadeTo") :: number?
			if from and to and to > from then
				pinFade = math.clamp((now - from) / (to - from), 0, 1)
			end
		end
		if escape > ember.escape + 1e-3 and (ember.joltAt == nil or clock - ember.joltAt > 0.3) then
			ember.joltAt = clock
		end
		-- a pin restarts the hold's clock: its bites count again from there
		if ember.grabAt ~= grabAt then
			ember.grabAt = grabAt
			rig.bites = 0
		end
	else
		ember.grabAt = nil
		ember.joltAt = nil
	end
	ember.escape = escape
	if def then
		squeeze = Grab.squeeze(def, grabTime)
		hold = Vector3.new(def.hold.pos[1], def.hold.pos[2], def.hold.pos[3])
		if grabTime > Tuning.Grab.Settle then
			local bites = math.floor((grabTime - Tuning.Grab.Settle) / def.bite)
			if bites > rig.bites then
				rig.bites = bites
				onBite(rig, def)
			end
		end
	end

	local targetId = model:GetAttribute("Target")
	local prey = if typeof(targetId) == "number" then Players:GetPlayerByUserId(targetId) else nil
	local preyRoot = prey and prey.Character and prey.Character:FindFirstChild("HumanoidRootPart")
	local target = if preyRoot and preyRoot:IsA("BasePart") then preyRoot.Position else nil
	local coatBeyond = if performance
		then EmberWatcher.CoatBeyond.Performance
		else EmberWatcher.CoatBeyond.Quality
	local crushAt = model:GetAttribute("Crush") :: number?
	local strikeAt = model:GetAttribute("ShovelStrike") :: number?
	-- his swing at crewmates coming: aimed at the nearest of them (other than the one he holds) when it begins
	if strikeAt and strikeAt ~= ember.strikeAt then
		ember.strikeAt = strikeAt
		ember.strikeDir = nil
		local victimId = model:GetAttribute("GrabVictim")
		local best = math.huge
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local other = character and character:FindFirstChild("HumanoidRootPart")
			if player.UserId ~= victimId and other and other:IsA("BasePart") then
				local at = rig.root.CFrame:PointToObjectSpace(other.Position)
				local flat = Vector3.new(at.X, 0, at.Z)
				if flat.Magnitude > 0.5 and flat.Magnitude < best then
					best = flat.Magnitude
					ember.strikeDir = flat.Unit
				end
			end
		end
	end

	local drive = ember.drive
	local before = drive.phase
	local pose = EmberDrive.step(drive, step, {
		clock = clock,
		now = now,
		root = rig.root.CFrame,
		velocity = rig.root.AssemblyLinearVelocity,
		state = state,
		elapsed = elapsed,
		target = target,
		emerge = model:GetAttribute("Emerge") :: string?,
		windup = windup,
		stunned = stunned,
		coil = coiled,
		grab = grabId,
		hold = hold,
		grabTime = grabTime,
		squeeze = squeeze,
		crush = if grabId and crushAt then now - crushAt else nil,
		strike = if grabId and strikeAt then now - strikeAt else nil,
		coat = full and distance <= coatBeyond,
		recoverSeconds = H.RecoverSeconds,
		stumbleFrom = Tuning.HollowMotion.StumbleFrom,
		emergeSeconds = H.EmergeSeconds,
		staggerSeconds = Difficulty.PostGrab.StaggerSeconds,
		held = held,
		escape = escape,
		jolt = if ember.joltAt then clock - ember.joltAt else nil,
		strikeDir = ember.strikeDir,
		tell = model:GetAttribute("ReachTell") :: string?,
		pinFade = pinFade,
		slamSeconds = Tuning.Grab.Pin.SlamSeconds,
		crushSeconds = Tuning.Grab.Crush.Seconds,
	})
	-- his feet on the ground: on each heel strike, his heavy steps (Logic/BruteSound)
	if drive.speed > 1.5 and state ~= "Grab" and state ~= "Emerge" and state ~= "Dormant" then
		for _, foot in HollowMotion.plants("Brute", before, drive.phase) do
			plantStep(rig, drive.speed, foot)
		end
	end
	for name, bone in ember.bones do
		local value = pose[name]
		if value then
			bone.Transform = value
		end
	end

	-- the flame: its light and the grab camera's face follow his animated head; a little flicker
	local head = EmberPoses.frameOf(drive.rig, pose, "Head")
	if ember.wick then
		ember.wick.CFrame = head * WICK
	end
	if ember.faceWeld then
		ember.faceWeld.C0 = head * FACE
	end
	local F = EmberWatcher.Flame
	local flicker = math.sin(clock * 7.3 + rig.seed) * 0.5
		+ math.sin(clock * 13.7 + rig.seed * 2) * 0.3
		+ math.sin(clock * 23.1 + rig.seed * 3) * 0.2
	if ember.light then
		ember.light.Brightness = F.Brightness * (1 + F.Flicker * flicker)
		ember.light.Range = F.Range * (1 + F.Flicker * 0.35 * flicker)
	end
	if ember.flame then
		local k = 0.85 + 0.15 * flicker
		ember.flame.Color = Color3.fromRGB(F.Neon[1], F.Neon[2] * k, F.Neon[3] * k * k)
	end
end

local function animate(
	rig: Rig,
	dt: number,
	now: number,
	clock: number,
	position: Vector3?,
	grime: number,
	full: boolean
)
	local model = rig.model
	local state = (model:GetAttribute("State") :: string?) or "Prowl"
	local stateAt = (model:GetAttribute("StateAt") :: number?) or now
	if state ~= rig.state or stateAt ~= rig.stateAt then
		rig.state = state
		rig.stateAt = stateAt
		rig.emerge = (model:GetAttribute("Emerge") :: string?) or "Rise"
		onState(rig, state)
	end
	local lungeAt = (model:GetAttribute("LungeAt") :: number?) or 0
	local lunging = state == "Hunt" and now - lungeAt < 0.55
	if lungeAt ~= rig.lungeAt then
		rig.lungeAt = lungeAt
		audio("HollowScrabble", rig.root.Position, 0.8, 1.2)
	end
	local elapsed = now - stateAt
	local stunned = ((model:GetAttribute("StunnedUntil") :: number?) or 0) > now
	local stalking = state == "Stalk"
	local frozen = stalking and model:GetAttribute("Frozen") == true
	local intent = model:GetAttribute("Intent") == true
	local coiled = state == "Hunt" and (model:GetAttribute("WarningCoil") == true or intent)
	-- the Intent hush (Config/AudioPriority): on Intent's rising edge while still hunting (never from a
	-- Windup under way), for a Hollow after this player or near them
	if intent and not rig.intent and state == "Hunt" and Registry.AudioController then
		local character = Players.LocalPlayer.Character
		local mine = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if
			model:GetAttribute("Target") == Players.LocalPlayer.UserId
			or (mine and (mine.Position - rig.root.Position).Magnitude <= AudioPriority.IntentHush.Range)
		then
			Registry.AudioController.IntentHush()
		end
	end
	rig.intent = intent
	local kindDef = (Tuning.HollowKinds :: any)[rig.kind]
	local windup = H.WindupSeconds * (if kindDef then kindDef.windup else 1)
	breathe(rig, stalking or coiled, frozen, dt)
	if frozen then
		rig.frozenAt = rig.frozenAt or clock
	else
		rig.frozenAt = nil
	end
	-- ordinary changes blend; the coil, the windup and the lunge snap
	local poseKey = if coiled then "Coil" elseif lunging then "Lunge" else state
	if poseKey ~= rig.poseKey then
		local blend = HollowMotion.blendSeconds(rig.poseKey, poseKey)
		if blend > 0 and next(rig.pose) ~= nil then
			rig.blendFrom = table.clone(rig.pose)
			rig.blendAt = clock
			rig.blendFor = blend
		else
			rig.blendFrom = nil
			rig.snap = poseKey == "Coil" or poseKey == "Windup" or poseKey == "Lunge"
		end
		rig.poseKey = poseKey
	end

	local velocity = rig.root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	rig.smoothedSpeed += (speed - rig.smoothedSpeed) * (1 - math.exp(-Tuning.HollowMotion.SpeedResponse * dt))
	local animationSpeed = rig.smoothedSpeed
	local dressing = cosmetics[model]
	local neckOffset, jawOffset = I, I
	if dressing then
		HollowCosmetics.update(dressing, position, grime, state, animationSpeed)
		neckOffset, jawOffset = HollowCosmetics.offsets(dressing, clock, state, animationSpeed, stunned)
	end
	-- the Ember Watcher has his own body (Logic/EmberDrive); until his rig arrives he stands as bound
	if model:GetAttribute("Body") == "Ember" then
		if rig.ember == nil and clock - rig.emberTry > 0.5 then
			rig.emberTry = clock
			rig.ember = emberAttach(rig)
		end
		local ember = rig.ember
		if ember then
			local eye = Workspace.CurrentCamera
			local distance = (rig.root.Position - (if eye then eye.CFrame.Position else rig.root.Position)).Magnitude
			animateEmber(rig, ember, dt, now, clock, state, elapsed, stunned, coiled, windup, full, distance)
		end
		return
	end
	local before = rig.phase
	rig.phase += dt * HollowPoses.cadence(rig.kind, animationSpeed)
	-- steps sound on the plants (no timer): every other plant while stalking, none while frozen
	if animationSpeed > 1.5 and not frozen and state ~= "Grab" then
		for _, foot in HollowMotion.plants(rig.kind, before, rig.phase) do
			local sounds = true
			if stalking then
				rig.quietStep = not rig.quietStep
				sounds = rig.quietStep
			end
			if sounds then
				plantStep(rig, animationSpeed, foot)
			end
		end
	end
	if rig.kind == "Crawler" and not dressing then
		local dust = rig.root:FindFirstChild("Dust") :: ParticleEmitter?
		if dust then
			dust.Rate = if animationSpeed > 6 then 14 else 0
		end
	end

	-- a hold: its id and how long it has gone on, and a sound on every bite
	local grabId = if state == "Grab" then model:GetAttribute("GrabStyle") :: string? else nil
	local grabAt = (model:GetAttribute("GrabAt") :: number?) or now
	local grabTime = now - grabAt
	if grabId then
		local def = Grabs.ById[grabId]
		if def and grabTime > Tuning.Grab.Settle then
			local bites = math.floor((grabTime - Tuning.Grab.Settle) / def.bite)
			if bites > rig.bites then
				rig.bites = bites
				onBite(rig, def)
			end
		end
	end

	-- random head twitches: snap, hold, release
	if not dressing and clock >= rig.twitchNext then
		local twitchAngle = Tuning.HollowMotion.TwitchAngle
		rig.twitch = A(
			(math.random() - 0.5) * twitchAngle,
			(math.random() - 0.5) * twitchAngle * 1.4,
			(math.random() - 0.5) * twitchAngle * 1.2
		)
		rig.twitchUntil = clock + 0.15 + math.random() * 0.45
		rig.twitchNext = clock + (if state == "Dormant" then 3 else 1.2) + math.random() * 3
	end
	local twitching = not dressing and clock < rig.twitchUntil and state ~= "Emerge" and state ~= "Grab"

	local target = HollowPoses.pose(rig.skeleton, {
		state = state,
		elapsed = elapsed,
		speed = animationSpeed,
		phase = rig.phase,
		now = now,
		seed = rig.seed,
		emerge = rig.emerge,
		stunned = stunned,
		windup = windup,
		grab = grabId,
		grabTime = grabTime,
		grime = grime,
		coil = coiled,
		frozen = frozen,
		tilt = if rig.frozenAt
			then HollowMotion.frozenTilt(rig.kind, clock - rig.frozenAt, rig.seed)
			else nil,
	})
	if twitching then
		target.Neck = (target.Neck or I) * rig.twitch
	end
	-- attention and weight: the head follows its prey (or scans), the torso leans into its speed
	if full and SECONDARY[state] and not stunned then
		local goal = 0
		local targetId = model:GetAttribute("Target")
		local prey = if LOOKS[state] and typeof(targetId) == "number"
			then Players:GetPlayerByUserId(targetId)
			else nil
		local preyRoot = prey and prey.Character and prey.Character:FindFirstChild("HumanoidRootPart")
		if preyRoot and preyRoot:IsA("BasePart") then
			local at = rig.root.CFrame:PointToObjectSpace(preyRoot.Position)
			goal = HollowMotion.yawTo(rig.kind, at.X, at.Z)
		elseif state == "Prowl" then
			goal = HollowMotion.scan(rig.kind, clock, rig.seed)
		end
		rig.aim = HollowMotion.follow(rig.aim, goal, dt)
		target.Neck = A(0, rig.aim, 0) * (target.Neck or I)
		local accel = if dt > 0 then (velocity - rig.lastVelocity) / dt else Vector3.zero
		local forward = accel:Dot(rig.root.CFrame.LookVector)
		local response = 1 - math.exp(-Tuning.HollowMotion.LeanResponse * dt)
		rig.lean += (HollowMotion.lean(forward) - rig.lean) * response
		target.Waist = A(rig.lean, 0, 0) * (target.Waist or I)
	else
		rig.aim = HollowMotion.follow(rig.aim, 0, dt)
		rig.lean = 0
	end
	rig.lastVelocity = velocity

	-- a blended change eases out over its BlendSeconds; a snap jumps; otherwise smooth toward the
	-- target, fast through strikes and grabs
	local rate = if poseKey == "Coil"
			or poseKey == "Windup"
			or poseKey == "Lunge"
			or poseKey == "Recover"
		then 26
		elseif state == "Grab" then 26
		elseif state == "Emerge" then 22
		elseif rig.kind == "Crawler" then 18
		else 12
	local alpha = 1 - math.exp(-rate * dt)
	local from = rig.blendFrom
	local blendT = if from then (clock - rig.blendAt) / rig.blendFor else 1
	if from and blendT >= 1 then
		rig.blendFrom = nil
		from = nil
	end
	local snap = rig.snap
	rig.snap = false
	for name, motor in rig.motors do
		local goal = target[name] or I
		local current = rig.pose[name] or I
		local value = if snap
			then goal
			elseif from then (from[name] or I):Lerp(goal, HollowMotion.easeOut(blendT))
			else current:Lerp(goal, alpha)
		rig.pose[name] = value
		motor.Transform = value
			* (if name == "Neck" then neckOffset elseif name == "Jaw" then jawOffset else I)
	end
end

local function register(model: Instance)
	if not model:IsA("Model") or rigs[model] then
		return
	end
	local root = model:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	model:WaitForChild("Humanoid", 5)
	if root == nil then
		return
	end
	local motors: { [string]: Motor6D } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Motor6D") then
			motors[descendant.Name] = descendant
		end
	end
	local seed = (model:GetAttribute("Seed") :: number?) or math.random(1, 1e6)
	local rig: Rig = {
		model = model,
		root = root,
		kind = (model:GetAttribute("Kind") :: string?) or "Stalker",
		skeleton = HollowPoses.rigOf(model),
		motors = motors,
		pose = {},
		phase = seed % 7,
		smoothedSpeed = 0,
		heardEpoch = 0,
		seed = seed % 1000,
		state = "",
		stateAt = 0,
		emerge = "Rise",
		twitch = I,
		twitchUntil = 0,
		twitchNext = os.clock() + 1 + (seed % 30) / 10,
		trails = {},
		stepSide = 1,
		slammed = false,
		lungeAt = (model:GetAttribute("LungeAt") :: number?) or 0,
		bites = 0,
		quietStep = false,
		breath = nil,
		stepCount = 0,
		frozenAt = nil,
		intent = false,
		aim = 0,
		lean = 0,
		lastVelocity = Vector3.zero,
		poseKey = "",
		blendFrom = nil,
		blendAt = 0,
		blendFor = 0,
		snap = true,
		ember = nil,
		emberTry = 0,
	}
	makeTrails(rig)
	rigs[model] = rig
	if rig.kind == "Stalker" or rig.kind == "Crawler" then
		cosmetics[model] = HollowCosmetics.attach(model, root)
	end
	local removeOutfit = if rig.kind == "Stalker" then NightPorter.attach(model) else nil
	local ancestry: RBXScriptConnection? = nil
	ancestry = model.AncestryChanged:Connect(function()
		if model.Parent == nil then
			if removeOutfit then
				removeOutfit()
			end
			local dressing = cosmetics[model]
			if dressing then
				HollowCosmetics.destroy(dressing)
				cosmetics[model] = nil
				for _, name in { "Neck", "Jaw" } do
					local motor = rig.motors[name]
					if motor and motor.Parent then
						motor.Transform = rig.pose[name] or I
					end
				end
			end
			rigs[model] = nil
			if ancestry then
				ancestry:Disconnect()
			end
		end
	end)
end

function HollowAnimator.Init()
	fxFolder = Instance.new("Folder")
	fxFolder.Name = "HollowFx"
	fxFolder.Parent = Workspace
end

function HollowAnimator.Start()
	task.spawn(function()
		local folder = Workspace:WaitForChild("Hollows", 60)
		if folder == nil then
			return
		end
		folder.ChildAdded:Connect(function(child)
			task.spawn(register, child)
		end)
		for _, child in folder:GetChildren() do
			task.spawn(register, child)
		end
	end)
	-- Studio: the /photo lineup (Tools/PhotoCommand) is posed like any Hollow
	if RunService:IsStudio() then
		Workspace.ChildAdded:Connect(function(child)
			if child.Name == "PhotoRig" then
				child.ChildAdded:Connect(function(model)
					task.spawn(register, model)
				end)
				for _, model in child:GetChildren() do
					task.spawn(register, model)
				end
			end
		end)
	end

	RunService.Stepped:Connect(function(_, dt: number)
		local now = Workspace:GetServerTimeNow()
		local clock = os.clock()
		local character = Players.LocalPlayer.Character
		local playerRoot = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local position = if playerRoot and playerRoot:IsA("BasePart") then playerRoot.Position else nil
		local run = Registry.StateController.Get({ "run" })
		local grime = if run
			then GrimeLevel.forStop(run.nextStop or 1, run.stopCount or Tuning.Run.StationCount)
			else 0
		-- secondary motion (look-at, lean) for the nearest FullMotion Hollows within SimpleBeyond
		local camera = Workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else (position or Vector3.zero)
		local order: { { rig: Rig, distance: number } } = {}
		for _, rig in rigs do
			table.insert(order, { rig = rig, distance = (rig.root.Position - eye).Magnitude })
		end
		table.sort(order, function(a, b)
			return a.distance < b.distance
		end)
		local M = Tuning.HollowMotion
		for i, entry in order do
			local full = i <= M.FullMotion and entry.distance <= M.SimpleBeyond
			Safe.call("HollowAnimator", animate, entry.rig, dt, now, clock, position, grime, full)
		end
	end)
end

-- Distance from `position` to the nearest Hollow, or math.huge when there is none.
function HollowAnimator.Nearest(position: Vector3): number
	local best = math.huge
	for _, rig in rigs do
		best = math.min(best, (rig.root.Position - position).Magnitude)
	end
	return best
end

return HollowAnimator

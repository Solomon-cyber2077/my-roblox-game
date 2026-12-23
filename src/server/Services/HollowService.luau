--!strict
--[[
	Hollows: what claws up out of the ground at the fog front, climbs over a station's
	edge from the dark beneath it, or sits slumped in an abandoned building waiting for
	someone to come close. One think loop drives them all at ThinkHz. They cannot be
	killed, only outrun, stunned or kept out with light: they never enter the lit band
	beside the train, nor a building whose power is back on, nor (in the tutorial) the radius
	of a part tagged SafeLight (attribute Radius, scaled by the tier's safeLightScale).

	Tutorial (Config/Tutorial, by HazardParams.tutorial): nobody is hunted until they have been
	off the train the tier's `grace` seconds at this stop. A first run (Design step 5): at stop 1 a
	harmless scripted Stalker is sighted at the edge of the light and withdraws (Logic/Sighting);
	at stop 2 a scripted Stalker comes for one player to teach the skill check (an oversized zone,
	the first-strike guard, and its hold cannot kill); at stop 3 one Stalker wanders and stalks
	only a player 20+ studs from the train.

	States (mirrored to the model's State and StateAt attributes; HollowAnimator plays them)
	  Emerge    rising, climbing or waking (attribute Emerge): no moving, no striking yet
	  Dormant   a sleeper in a building, until crew come close or the dwell runs on
	  Prowl     no target: drift between the light and the fog
	  Stalk     a crew member sensed (Logic/Stalk): hold the 24-33-stud shadow band, freeze while
	            faced, slip between cover while not; commit to Hunt on Surge, proximity, a seized
	            target, the maximum stalk or a turned back. Only the nearest Hollow stalks a target;
	            one stalk per Hollow per target per stop
	  Hunt      chase the nearest crew member it senses, pathing around walls, lunging close.
	            The first-strike guard: until a target has had 1.5 s of warning in sight within 36
	            studs from this Hollow, it coils (WarningCoil), will not close inside 16 on its own
	            and cannot wind up, lunge or strike. A shut locked door in the way can be forced
	            on a forcing stop (BuildingService owns the timer)
	  Windup    the tell: it rears back, and seizes the target if it is still in reach
	  Grab      holding its prey (Config/Grabs): it bites on the grab's rhythm until the
	            victim wins their skill checks (Logic/SkillCheck), the crew pry them loose,
	            a flash makes it let go, or its clock runs out and it finishes them
	  Recover   after a strike that missed
	  Reel      thrown off by a victim who broke free
	  Repelled  the target stands in light: hold at its edge
	  Stunned   frozen by a Flashbulb

	Every Hollow moves at its own pace: its kind's (the Crawler creeps, then bolts; the
	Brute plods) and a little of its own on top. Hunters closing on the same crew member
	fan out around them and keep their bodies apart, so a pack surrounds its prey instead
	of piling into one shape.

	Hollows never collide with crew (WorldService), so a chase can't end with one
	standing on someone's head; they stop StopShort studs from their target instead.
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local HollowSpeed = require(Shared.Logic.HollowSpeed)
local Buildings = require(Shared.Config.Buildings)
local Difficulty = require(Shared.Config.Difficulty)
local Grabs = require(Shared.Config.Grabs)
local Stations = require(Shared.Config.Stations)
local WovenConfig = require(Shared.Config.Woven)
local Tuning = require(Shared.Config.Tuning)
local Grab = require(Shared.Logic.Grab)
local Injury = require(Shared.Logic.Injury)
local InjuryConfig = require(Shared.Config.Injury)
local Downed = require(Shared.Logic.Downed)
local DownedConfig = require(Shared.Config.Downed)
local ReachIn = require(Shared.Logic.ReachIn)
local BruteFlank = require(Shared.Logic.BruteFlank)
local EmberWatcher = require(Shared.Config.EmberWatcher)
local EmberDirector = require(Shared.Logic.EmberDirector)
local Rescue = require(Shared.Logic.Rescue)
local SkillCheck = require(Shared.Logic.SkillCheck)
local Sighting = require(Shared.Logic.Sighting)
local Stalk = require(Shared.Logic.Stalk)
local Threat = require(Shared.Logic.Threat)
local Tutorial = require(Shared.Logic.Tutorial)
local HazardSchedule = require(Shared.Logic.HazardSchedule)
local HollowBudget = require(Shared.Logic.HollowBudget)
local LayoutGen = require(Shared.Logic.LayoutGen)
local MathX = require(Shared.Util.MathX)
local Rng = require(Shared.Util.Rng)
local Safe = require(Shared.Util.Safe)
local Types = require(Shared.Types)
local Weather = require(Shared.Logic.Weather)

local HollowBuilder = require(script.Parent.Parent.Builders.HollowBuilder)
local Wounds = require(script.Parent.Parent.Builders.Wounds)
local Registry = require(script.Parent.Parent.Registry)
local NetService = require(script.Parent.NetService)
local StationService = require(script.Parent.StationService)

-- Keep one active slot available until this station's delayed wanderer arrives.
local wandererPending = false

type KindDef = {
	walk: number,
	chase: number,
	reach: number,
	windup: number,
	radius: number,
	grip: number,
	crush: number,
}

type Hold = {
	def: Grabs.Def,
	victim: Player,
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	frame: CFrame, -- where the victim's root is held
	base: CFrame, -- the Hollow's frame when it seized them (a grab that turns into another is placed from it)
	slamAt: number?, -- os.clock() a later grab began driving the body from `slamFrom` (the Ember Watcher's pin)
	crushAt: number?, -- os.clock() the Ember Watcher's shovel lands and finishes them
	pinnedAt: number?, -- server time he pinned them: the skill check's fast, fading second stage
	pinMisses: number?, -- misses since the pin
	struck: boolean?, -- his one shovel strike for crewmates at a distance has been made
	slamFrom: CFrame?, -- a pin drives the body from here down to `frame` (Tuning.Grab.Pin)
	progress: number, -- skill-check progress toward SkillCheck.Required (crewmates' pries add to it)
	zone: number, -- skill-check zone width in degrees
	check: SkillCheck.Check?, -- the check on the victim's screen now
	judged: boolean, -- its one press has been judged (a second one is a replay)
	checkSeq: number,
	nextCheckAt: number, -- server time the next check appears
	lastPressAt: number, -- server time of the last press the server looked at
	finishAt: number, -- server time the grab's clock runs out and it finishes them
	startedAt: number, -- os.clock()
	elapsed: number, -- seconds into the hold at the last tick
	shownEscape: number,
	diedAt: number?,
	prompt: ProximityPrompt?,
	link: ObjectValue,
	pryAt: { [Player]: number },
	lethal: boolean, -- the clock running out kills (not the tutorial's teaching grab)
	rescue: Rescue.Session?, -- limb loss: the crew rescue opened when the clock ran out (Logic/Rescue)
	rescueSettled: boolean?, -- its outcome has been acted on (a press can resolve it before a tick sees it)
	downed: Downed.Session?, -- the clock ran out and the crew has a bleed-out's time to tear them free (Logic/Downed)
	crawling: boolean?, -- the victim is pushing against the drag
	dragAt: number?, -- os.clock() of the last drag step
	settle: { at: number, base: CFrame, hollowFrom: CFrame, victimFrom: CFrame }?, -- thrown down into the drag grip
}

type Hollow = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	kind: string,
	def: KindDef,
	pace: number,
	order: { Grabs.Def },
	state: string,
	stateAt: number, -- os.clock() when the state began
	target: Player?,
	lastSeen: Vector3?,
	lastSeenAt: number,
	lastStrike: number,
	stunnedUntil: number,
	reelUntil: number,
	wanderUntil: number,
	prowlGoal: Vector3?, -- the patrol leg it is walking, followed every think (prowl)
	home: Vector3, -- where it spawned: a Surge's patrol widens out from here
	lastPosition: Vector3,
	stuckSince: number,
	pathFailed: boolean?, -- the last path asked for found no way (prowl then picks another leg, not a wall)
	homing: boolean?, -- a wanderer on its way to someone it has never seen
	noWaySince: number?, -- while homing: since when no path has been found
	gainAt: Vector3?, -- while homing: where it last gained ground, and when
	gainSince: number?,
	surfaceNext: number?, -- os.clock() from which it may look for another spot (surface)
	surfaceAt: CFrame?, -- set by surface: it sinks where it is and comes up here
	stallAt: Vector3, -- where the stall window began
	stallSince: number,
	climbTo: Vector3?, -- set by think: the dark takes it and it climbs up here (climbBack)
	climbFace: Vector3?,
	edgeClimbAt: number?, -- the last time prey at an open edge made it climb round to them
	forcePathUntil: number, -- os.clock() until which it paths even with the target in sight
	lungeUntil: number,
	lastLunge: number,
	path: { Vector3 }?,
	pathIndex: number,
	pathAt: number,
	pathing: boolean,
	sleeper: boolean,
	stirAt: number, -- seconds into the dwell when a sleeper wakes by itself
	checkAt: number,
	hold: Hold?,
	scripted: Player?, -- the tutorial's teaching Hollow: it hunts only this player
	stalk: StalkRun?, -- the stalk under way
	exposure: { [Player]: number }, -- warning seconds each target has had from this Hollow
	stalked: { [Player]: number }, -- os.clock() it stalked each target this stop (the budget)
	lostUntil: { [Player]: number }, -- os.clock() until which it can't sense someone it lost, unseen
	met: { [Player]: boolean }, -- who it has laid eyes on (until then a wanderer keeps coming)
	noStalkUntil: number, -- after a stun or stagger
	lastThink: number,
	door: BasePart?, -- the shut door it is forcing
	sighting: SightingRun?, -- stop 1's scripted sighting: never hunts, strikes or grabs
	reach: ReachRun?, -- the giant Brute's reach-in at the building its prey is in (Logic/ReachIn)
	platformGone: number?, -- os.clock() the Ember Watcher gives up on prey on the platform and vanishes
	flank: BruteFlank.Flank?, -- the Ember Watcher coming round to their side or back, shovel lifted (Logic/BruteFlank)
	flankTried: { [Player]: number }, -- when he last tried coming round on each prey
}

type ReachRun = {
	building: number,
	openings: { ReachIn.Opening },
	track: ReachIn.Track,
	telling: boolean, -- it has turned to the frame for this tell
}

type SightingRun = {
	track: Sighting.State,
	lastAt: number,
	withdrawAt: number?, -- os.clock() it began to walk away
	away: Vector3?, -- where it walks to
}

type StalkRun = {
	target: Player,
	track: Stalk.Track,
	point: Vector3?, -- the shadow point it is making for
	searchAt: number, -- os.clock() of the last shadow-point search
	unseenSince: number?, -- os.clock() line of sight was lost
}

local H = Tuning.Hollow
local A = Difficulty.Aggression
local G = Tuning.Grab

local HollowService = {}

local hollows: { Hollow } = {}
local params: Types.HazardParams? = nil
local woundRng = Random.new() -- where a bite marks the body: looks only, so not from the run seed
local folder: Folder
local rng = Random.new()
local rescueSeq = 0
local openEdgeBeside: (position: Vector3) -> Vector3?
local roomToStand: (ground: Vector3) -> boolean
local EDGE_CLIMB_GAP = 8 -- seconds between one Hollow's climbs round to prey at an edge
-- the crew rescue's steps, defined beside finishHold (they call each other)
local openRescue: (hollow: any) -> boolean
local joinRescue: (hollow: any, ally: Player) -> ()
local rescueTick: (hollow: any) -> ()
local finishHold: (hollow: any) -> ()
local openDowned: (hollow: any) -> boolean
local closeDowned: (hold: any, outcome: Downed.Outcome) -> ()
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
-- a Hollow's eyes: the same rays, cast in their own collision group, which alone also stops at sight-only
-- cover (overgrowth players walk through: Tuning.SightCover, Builders/VillageDress). The floor, room and
-- reach checks keep sightParams, so a Hollow never stands on a hedge or is held off by one.
local eyeParams = RaycastParams.new()
eyeParams.FilterType = Enum.RaycastFilterType.Exclude
eyeParams.CollisionGroup = Tuning.SightCover.Eyes
local roomParams = OverlapParams.new()
roomParams.FilterType = Enum.RaycastFilterType.Exclude
roomParams.RespectCanCollide = true
local graceUntil: { [Player]: number } = {}
local budgetAt: { [Player]: number } = {} -- when a target's post-grab immunity ends: stalk budgets reset
local alertUntil = 0 -- os.clock() until which a Surge runs: Hollows hunt crew they see, patrol for the rest
local alertAt = 0 -- os.clock() when the Surge began (its patrol widens from then)
local T = Difficulty.Tutorial
local safeLights: { BasePart } = {} -- parts tagged SafeLight
local lightScale = 0 -- the tutorial tier's safeLightScale; 0 past the tutorial
local bruteDue = false -- this stop rolled the giant Brute's late return and it hasn't come yet
local emberSpawned = 0 -- successful Director spawns this stop, even if a Hollow later leaves
local bruteStop = false -- this stop rolled it at all (stays true after he comes: the Flashbulb boost)
local offTrainAt: { [Player]: number } = {} -- os.clock() each player first stood off the train this stop
-- the first run's teaching grab at its stop: pending until the teaching Hollow has come and gone
local scripted: { pending: boolean, hollow: Hollow? } = { pending = false, hollow = nil }
-- stop 1's scripted sighting on a first run (E2's treatment arm): pending until it appears
local sightingPending = false
local sightingTryAt = 0 -- os.clock() of the next try at placing the sighting
local AGENT = {
	AgentRadius = 2.2,
	AgentHeight = 7,
	AgentCanJump = false,
	AgentCanClimb = false,
	WaypointSpacing = 6,
}
-- tried when AGENT finds no way: tight spots a body still fits, such as a ramp foot by a wall
local NARROW_AGENT = table.clone(AGENT)
NARROW_AGENT.AgentRadius = H.NarrowRadius
-- the victim's upper body, from its root: the part of them a hold must find room for
local BODY_OFFSET = CFrame.new(0, 0.5, 0)
local BODY_SIZE = Vector3.new(1.8, 2.8, 0.8)

local function serverNow(): number
	return Workspace:GetServerTimeNow()
end

-- How far a Hollow sees crew now: a storm or thick fog at the stop cuts it (Logic/Weather), the same
-- weather every client draws. Worked out at most once a second.
local sightNow = A.SightRange
local sightAt = -math.huge
local function sightRange(clock: number): number
	if not Tuning.Weather.Enabled then
		return A.SightRange
	end
	if clock - sightAt >= 1 then
		sightAt = clock
		-- no state service (a headless harness without one): no stop, so no weather cut
		local state = Registry.StateService
		local info = if state then state.Get({ "run", "station" }) :: Types.StationInfo? else nil
		local share = if info then select(3, Weather.at(info, serverNow())) else 1
		sightNow = A.SightRange * share
	end
	return sightNow
end

local function characterRoot(player: Player): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function refreshSightFilter()
	local filter: { Instance } = { folder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(filter, player.Character)
		end
	end
	sightParams.FilterDescendantsInstances = filter
	eyeParams.FilterDescendantsInstances = filter
	roomParams.FilterDescendantsInstances = filter
end

-- True when a Hollow at `from` can see `to`: nothing solid between and no sight-only cover either
-- (walls, doors, crates, a hedge).
local function clearBetween(from: Vector3, to: Vector3): boolean
	local origin = from + Vector3.new(0, 1.5, 0)
	return Workspace:Raycast(origin, (to + Vector3.new(0, 1, 0)) - origin, eyeParams) == nil
end

-- True when nothing solid stands between the two points: whether a strike can land. A hedge does not
-- stop an arm.
local function reachBetween(from: Vector3, to: Vector3): boolean
	local origin = from + Vector3.new(0, 1.5, 0)
	return Workspace:Raycast(origin, (to + Vector3.new(0, 1, 0)) - origin, sightParams) == nil
end

local CHASING = { Hunt = true, Windup = true, Grab = true }
local EMBER: string = "Brute" -- the Ember Watcher's code id

-- Whether `hollow` may start a chase now (Logic/EmberDirector: one chase at a time while the Ember Watcher is in it).
local function grabFeedName(kind: string): string
	return if kind == EMBER then "the " .. EmberWatcher.displayName(kind) else EmberWatcher.withArticle(kind)
end

local function mayChase(hollow: Hollow): boolean
	local others: { EmberDirector.Chaser } = {}
	for _, other in hollows do
		if other ~= hollow then
			table.insert(others, { kind = other.kind, chasing = CHASING[other.state] == true })
		end
	end
	return EmberDirector.mayChase({ kind = hollow.kind, chasing = CHASING[hollow.state] == true }, others)
end

local function setState(hollow: Hollow, state: string): boolean
	if hollow.state == state then
		return true
	end
	if state == "Hunt" and not mayChase(hollow) then
		return false -- another chase is on and the Ember Watcher is part of it: this one waits
	end
	hollow.state = state
	hollow.stateAt = os.clock()
	if state ~= "Hunt" then
		hollow.model:SetAttribute("Intent", nil) -- the committed approach ends with the hunt
		-- and so does the Ember Watcher's coming round (Logic/BruteFlank): the shovel goes back down
		hollow.flank = nil
		hollow.model:SetAttribute("ShovelUp", nil)
	end
	hollow.model:SetAttribute("State", state)
	hollow.model:SetAttribute("StateAt", serverNow())
	return true
end

local function safeEdge(): number
	local p = params :: Types.HazardParams
	return p.safeBand + H.SafeMargin
end

-- The tutorial's safe light whose radius covers `position`, if any.
local function safeLightAt(position: Vector3, scale: number?): BasePart?
	local s = scale or lightScale
	if s <= 0 then
		return nil
	end
	for _, part in safeLights do
		local radius = ((part:GetAttribute("Radius") :: number?) or 0) * s
		if radius > 0 and part.Parent then
			local d = part.Position - position
			if Vector3.new(d.X, 0, d.Z).Magnitude < radius then
				return part
			end
		end
	end
	return nil
end

local function isLit(position: Vector3, scale: number?): boolean
	local buildings = Registry.BuildingService
	return (buildings ~= nil and buildings.IsLitAt(position)) or safeLightAt(position, scale) ~= nil
end

-- The remade giant Brute (Tuning.BruteRemake): it can't fit a door, so it reaches in (Logic/ReachIn).
local function giant(hollow: Hollow): boolean
	return Tuning.BruteRemake.Enabled and hollow.kind == "Brute"
end

-- The share of a SafeLight's radius that holds `hollow` off: the giant is held in every run, the rest only
-- in the tutorial runs (Config/Tutorial safeLightScale).
local function lightFor(hollow: Hollow): number
	return if giant(hollow) then Tuning.BruteRemake.Return.LightScale else lightScale
end

local function tutorialTier(): Tutorial.Def?
	return Tutorial.def(if params then params.tutorial else nil)
end

local function speeds(hollow: Hollow): (number, number, number, number)
	local p = params :: Types.HazardParams
	local chase, lunge, duration = HollowSpeed.resolve(
		p.hollowChase,
		hollow.kind,
		hollow.pace,
		hollow.scripted ~= nil,
		p.tutorial,
		p.stop
	)
	return p.hollowWalk * hollow.def.walk * hollow.pace, chase, lunge, duration
end

-- The Hollow holding `player`, if any.
local function holderOf(player: Player): Hollow?
	for _, hollow in hollows do
		if hollow.hold and hollow.hold.victim == player then
			return hollow
		end
	end
	return nil
end

local function wanderPoint(): Vector3?
	local plan = StationService.Plan()
	local info = StationService.Info()
	if plan == nil or info == nil then
		return nil
	end
	local p = params :: Types.HazardParams
	local geo = { depth = plan.depth, safe = Tuning.World.SafeStrip }
	local fog = HazardSchedule.fogFront(p, geo, serverNow() - info.startedAt)
	local nearZ = safeEdge() + 8
	local farZ = math.max(nearZ + 6, math.min(plan.depth - 4, fog + 12))
	-- a point out in the open: one inside a building or a wall left the Hollow walking into it (owner
	-- 2026-12-16: the Stalker "ran into walls to often")
	local point: Vector3? = nil
	for _ = 1, 6 do
		local x = rng:NextNumber(-plan.length / 2 + 10, plan.length / 2 - 10)
		local z = rng:NextNumber(nearZ, farZ)
		local at = StationService.ToWorld(x, 3 + StationService.Ground(x, z), z)
		point = at
		if #Workspace:GetPartBoundsInRadius(at, 2.5, roomParams) == 0 then
			return at
		end
	end
	return point
end

-- Walks toward `goal`: straight when the way is clear, otherwise along a computed path.
local function moveToward(hollow: Hollow, goal: Vector3, direct: boolean)
	if direct then
		hollow.path = nil
		hollow.humanoid:MoveTo(goal)
		return
	end
	local clock = os.clock()
	if not hollow.pathing and (hollow.path == nil or clock - hollow.pathAt > H.PathEvery) then
		hollow.pathing = true
		hollow.pathAt = clock
		local start = hollow.root.Position
		task.spawn(function()
			local path = PathfindingService:CreatePath(AGENT)
			local ok = pcall(function()
				path:ComputeAsync(start, goal)
			end)
			if not ok or path.Status ~= Enum.PathStatus.Success then
				path = PathfindingService:CreatePath(NARROW_AGENT)
				ok = pcall(function()
					path:ComputeAsync(start, goal)
				end)
			end
			hollow.pathing = false
			hollow.pathFailed = not (ok and path.Status == Enum.PathStatus.Success)
			hollow.noWaySince = if hollow.homing and hollow.pathFailed
				then hollow.noWaySince or os.clock()
				else nil
			if ok and path.Status == Enum.PathStatus.Success then
				local points: { Vector3 } = {}
				for _, waypoint in path:GetWaypoints() do
					table.insert(points, waypoint.Position)
				end
				hollow.path = points
				hollow.pathIndex = 2
			else
				hollow.path = nil
			end
		end)
	end
	local points = hollow.path
	if points then
		local position = hollow.root.Position
		local waypoint = points[hollow.pathIndex]
		while waypoint and Vector3.new(waypoint.X - position.X, 0, waypoint.Z - position.Z).Magnitude < 3 do
			hollow.pathIndex += 1
			waypoint = points[hollow.pathIndex]
		end
		if waypoint then
			hollow.humanoid:MoveTo(waypoint)
			return
		end
	end
	hollow.humanoid:MoveTo(goal)
end

-- A point StopShort studs short of the target, so hunters crowd but never climb.
local function shortOf(from: Vector3, to: Vector3): Vector3
	local flat = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	if flat.Magnitude <= H.StopShort then
		return from
	end
	return to - flat.Unit * H.StopShort
end

-- Pushes `goal` out of the way of every other Hollow's body, so none walks into another.
local function spaced(hollow: Hollow, goal: Vector3): Vector3
	local position = hollow.root.Position
	local push = Vector3.zero
	for _, other in hollows do
		if other ~= hollow and other.state ~= "Dormant" then
			local gap = hollow.def.radius + other.def.radius + H.Spacing
			local offset = position - other.root.Position
			local flat = Vector3.new(offset.X, 0, offset.Z)
			local distance = flat.Magnitude
			if distance < gap then
				local away = if distance > 0.05
					then flat / distance
					else hollow.root.CFrame.RightVector * (if hollow.pace > other.pace then 1 else -1)
				push += away * (gap - distance) * 1.6
			end
		end
	end
	return goal + push
end

--[[
	Where a hunter heads for: straight at its prey once close, but from further off each
	hunter on the same prey takes its own place in a ring around them, one to either side
	of the first, so the pack closes in from several sides at once.
]]
local function approach(hollow: Hollow, prey: Player, preyAt: Vector3, distance: number): Vector3
	local position = hollow.root.Position
	if distance <= H.FlankUntil then
		return spaced(hollow, shortOf(position, preyAt))
	end
	local rank, count = 0, 0
	for _, other in hollows do
		if other.target == prey and (other.state == "Hunt" or other.state == "Windup") then
			count += 1
			if other == hollow then
				rank = count
			end
		end
	end
	if count <= 1 or rank <= 1 then
		return spaced(hollow, shortOf(position, preyAt))
	end
	-- 2 goes left, 3 right, 4 further left...
	local step = math.ceil((rank - 1) / 2)
	local sign = if rank % 2 == 0 then 1 else -1
	local angle = math.rad(H.FlankAngle * step * sign)
	local from = Vector3.new(position.X - preyAt.X, 0, position.Z - preyAt.Z)
	if from.Magnitude < 0.1 then
		return spaced(hollow, shortOf(position, preyAt))
	end
	local around = CFrame.Angles(0, angle, 0):VectorToWorldSpace(from.Unit)
	local ring = math.min(distance * 0.75, 18)
	return spaced(hollow, preyAt + around * ring)
end

-- Grabs ---------------------------------------------------------------------------------------

local function vec(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

-- The Hollow's root, stood upright, facing where it faces.
local function level(root: BasePart): CFrame
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(root.Position, root.Position + flat.Unit)
end

-- Where `def` holds its victim's root, for a Hollow standing at `base`.
local function holdFrame(base: CFrame, def: Grabs.Def): CFrame
	local hold = def.hold
	local up = vec(hold.up).Unit
	local back = -vec(hold.face).Unit
	local right = up:Cross(back).Unit
	return base * CFrame.fromMatrix(vec(hold.pos), right, up, back)
end

-- True when a hold has room: nothing solid where the victim's body goes, nor between.
local function roomFor(base: CFrame, frame: CFrame): boolean
	if #Workspace:GetPartBoundsInBox(frame * BODY_OFFSET, BODY_SIZE, roomParams) > 0 then
		return false
	end
	local from = base.Position
	local to = (frame * BODY_OFFSET).Position
	return Workspace:Raycast(from, to - from, sightParams) == nil
end

-- True when a swung-round hold leaves its victim over ground, outside the light by the train.
local function standsClear(at: Vector3): boolean
	return StationService.ToLocal(at).Z >= safeEdge()
		and Workspace:Raycast(at, Vector3.new(0, -12, 0), sightParams) ~= nil
end

-- each Pull free prompt's own label (the victim), before the share freed is added to it
local pryLabel: { [any]: string } = setmetatable({}, { __mode = "k" }) :: any

local function publishEscape(hold: Hold)
	local shown = math.floor(SkillCheck.fraction(hold.progress) * 50 + 0.5) / 50
	if shown ~= hold.shownEscape then
		hold.shownEscape = shown
		hold.character:SetAttribute("GrabEscape", shown)
		-- the helpers see each tear land: how free the victim is, on the Pull free prompt
		local prompt = hold.prompt
		if prompt and not hold.rescue and not hold.downed then
			local name = pryLabel[prompt]
			prompt.ObjectText = if shown > 0
				then `{name or ""}  ·  {math.floor(shown * 100 + 0.5)}% free`
				else name or ""
		end
	end
end

-- Lets go of the victim: they fall free (and, if they fought free, are thrown clear).
local function release(hollow: Hollow, why: string)
	local hold = hollow.hold
	if hold == nil then
		return
	end
	hollow.hold = nil
	-- anything that frees the hold ends the session; a settled one is left alone
	closeDowned(hold, if hold.victim.Parent == nil then "Disconnect" else "Reset")
	if hold.prompt then
		hold.prompt:Destroy()
	end
	hold.link:Destroy()
	local character = hold.character
	if character.Parent then
		-- Publish the outcome before clearing the attribute the client watches.
		character:SetAttribute("GrabOutcome", why)
		character:SetAttribute("GrabFreeAt", serverNow())
		for _, name in { "GrabStyle", "GrabAt", "GrabKind", "GrabEscape", "GrabFinishAt" } do
			character:SetAttribute(name, nil)
		end
		if hold.root.Parent then
			hold.root.Anchored = false
		end
		if hold.root.Parent and hold.humanoid.Health > 0 then
			-- A prone hold must release an upright body above the floor, not inside it.
			local position = hold.root.Position
			local floor = Workspace:Raycast(position + Vector3.yAxis * 3, -Vector3.yAxis * 12, sightParams)
			if floor and floor.Normal.Y > 0.5 then
				local leg = character:FindFirstChild("Left Leg") :: BasePart?
				local height = hold.humanoid.HipHeight
					+ hold.root.Size.Y / 2
					+ (if leg then leg.Size.Y else 0)
				position =
					Vector3.new(position.X, math.max(position.Y, floor.Position.Y + height), position.Z)
			end
			local facing = level(hollow.root).LookVector
			hold.root.CFrame = CFrame.lookAt(position, position + facing)
			pcall(function()
				hold.root:SetNetworkOwner(hold.victim)
			end)
			if why == "Escaped" or why == "Flash" or why == "Timeout" or why == "Rescued" then
				local away = hold.root.Position - hollow.root.Position
				local flat = Vector3.new(away.X, 0, away.Z)
				local direction = if flat.Magnitude > 0.1 then flat.Unit else -hollow.root.CFrame.LookVector
				if hold.def.reach then
					-- hauled out through a door or window, they hang between him and the wall: straight away
					-- from him is back into the frame they came through, where they wedge. Fling them along
					-- the wall instead, to whichever side has more room
					local side = level(hollow.root).RightVector
					local function room(d: Vector3): number
						local hit = Workspace:Raycast(hold.root.Position, d * 12, sightParams)
						return if hit then hit.Distance else 12
					end
					direction = if room(side) >= room(-side) then side else -side
				end
				NetService.Fire("Fx", hold.victim, "Escaped", {
					why = why,
					kind = hollow.kind,
					knockback = direction * G.Throw + Vector3.new(0, G.Throw * 0.35, 0),
				})
			end
		end
	end
	-- post-grab protection (Logic/Threat): no Hollow may grab them for a while, and early on
	-- the one that held them is staggered and shoved away
	local p = params
	local protection =
		Threat.protection(if p then p.level or p.stop or 1 else 1, if p then p.tutorial else nil)
	graceUntil[hold.victim] = os.clock() + protection.immunity
	budgetAt[hold.victim] = graceUntil[hold.victim]
	if why == "Escaped" and protection.stagger then
		hollow.noStalkUntil = os.clock() + Difficulty.PostGrab.StaggerSeconds + Tuning.Stalk.StunExclusion
	end
	character:SetAttribute("GrabImmuneUntil", serverNow() + protection.immunity)
	for _, name in { "GrabStyle", "GrabAt", "GrabVictim", "DownedMiss" } do
		hollow.model:SetAttribute(name, nil)
	end
	hollow.root.Anchored = false
	pcall(function()
		hollow.root:SetNetworkOwner(nil)
	end)
	hollow.lastStrike = os.clock()
	if hollow.scripted then
		scripted.pending = false
		local model = hollow.model
		task.delay(Difficulty.PostGrab.StaggerSeconds + 0.5, function()
			HollowService.Dismiss(model)
		end)
	end
	if why == "Escaped" then
		Registry.TelemetryService.Escaped(hold.victim)
	end
	if why == "Escaped" and protection.stagger then
		-- staggered: it reels back, shoved hard at first, and cannot strike until it recovers
		hollow.reelUntil = os.clock() + Difficulty.PostGrab.StaggerSeconds
		setState(hollow, "Reel")
		NetService.FireAll(
			"Notify",
			"Crew",
			`{hold.victim.DisplayName} fought free of {grabFeedName(hollow.kind)}!`
		)
	elseif why == "Escaped" then
		setState(hollow, "Recover")
		NetService.FireAll(
			"Notify",
			"Crew",
			`{hold.victim.DisplayName} fought free of {grabFeedName(hollow.kind)}!`
		)
	elseif why == "Rescued" then
		-- the crew tore them loose: it reels with what it kept
		hollow.reelUntil = os.clock() + InjuryConfig.Rescue.Stagger
		hollow.noStalkUntil = os.clock() + InjuryConfig.Rescue.Stagger + Tuning.Stalk.StunExclusion
		setState(hollow, "Reel")
	elseif why == "Flash" or why == "Stunned" then
		setState(hollow, "Stunned")
	else
		setState(hollow, "Recover")
	end
end

-- Seizes `target` with the first of this Hollow's grabs that has room. False on a miss.
local function seize(hollow: Hollow, target: Player, through: { def: Grabs.Def, base: CFrame }?): boolean
	local character = target.Character
	local root = characterRoot(target)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or root == nil or humanoid == nil or humanoid.Health <= 0 then
		return false
	end
	if holderOf(target) or (graceUntil[target] or 0) > os.clock() or Registry.DevService.IsGod(target) then
		return false
	end
	-- face the prey, then find a hold that fits the room around it
	local position = hollow.root.Position
	local toward = Vector3.new(root.Position.X - position.X, 0, root.Position.Z - position.Z)
	local base = if toward.Magnitude > 0.1
		then CFrame.lookAt(position, position + toward.Unit)
		else level(hollow.root)
	local chosen: Grabs.Def? = nil
	local frame = base
	if through then
		-- a reach-in: it stands outside the opening and hauls them out to the spot before it, where it stands
		base = through.base
		position = base.Position
		chosen, frame = through.def, holdFrame(base, through.def)
	end
	local tries: { Grabs.Def } = if through then {} else hollow.order
	-- straight at them first; prey backed against a wall leaves no room there, so it swings round with
	-- them to the nearest clear side (it used to strike at them forever and never take hold)
	for index, turn in Grab.Turns do
		local turned = base * CFrame.Angles(0, math.rad(turn), 0)
		for _, def in tries do
			local candidate = holdFrame(turned, def)
			if roomFor(turned, candidate) and (index == 1 or standsClear(candidate.Position)) then
				chosen, frame, base = def, candidate, turned
				break
			end
		end
		if chosen then
			break
		end
	end
	if chosen == nil then
		return false
	end
	local def = chosen :: Grabs.Def
	-- Cycle the successful hold to the back, so all three styles get used where they fit.
	local used = table.find(hollow.order, def)
	if used then
		table.remove(hollow.order, used)
		table.insert(hollow.order, def)
	end

	hollow.humanoid:MoveTo(position)
	pcall(function()
		hollow.root:SetNetworkOwner(nil)
	end)
	hollow.root.Anchored = true
	hollow.root.CFrame = base
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	humanoid.Sit = false
	root.Anchored = true
	-- a pin starts from where they stood and is slammed down over the first ticks
	local slamFrom = if def.pin or def.reach or def.opens then root.CFrame else nil
	root.CFrame = slamFrom or frame
	root.AssemblyLinearVelocity = Vector3.zero

	local now = serverNow()
	local hazards = params :: Types.HazardParams
	local stop = hazards.level or hazards.stop or 1 -- the skill check reads the Long Line level
	local tier = tutorialTier()
	local zone = if hollow.scripted
		then T.ScriptedGrab.ZoneDegrees
		else SkillCheck.zoneWidth(stop, tier and tier.zoneDegrees)
	local finishAt = now + SkillCheck.finishSeconds(stop, zone)
	local link = Instance.new("ObjectValue")
	link.Name = "GrabbedBy"
	link.Value = hollow.model
	link.Parent = character
	character:SetAttribute("GrabOutcome", nil)
	character:SetAttribute("GrabKind", hollow.kind)
	character:SetAttribute("GrabAt", now)
	character:SetAttribute("GrabEscape", 0)
	character:SetAttribute("GrabFinishAt", finishAt)
	character:SetAttribute("GrabStyle", def.id)
	character:SetAttribute("PinFadeFrom", nil)
	character:SetAttribute("PinFadeTo", nil)
	Registry.CrewService.TagDamage(character, "Hollow")
	hollow.model:SetAttribute("GrabStyle", def.id)
	hollow.model:SetAttribute("GrabAt", now)
	hollow.model:SetAttribute("GrabVictim", target.UserId)

	-- the crew can tear at it to pull them free
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Pull free"
	prompt.ObjectText = if def.pin
		then `{target.DisplayName} (pinned by the {EmberWatcher.displayName("Brute")})`
		else target.DisplayName
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 11
	prompt.RequiresLineOfSight = false
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt:SetAttribute("Action", "Pry")
	pryLabel[prompt] = prompt.ObjectText
	prompt.Parent = root

	local hold: Hold = {
		def = def,
		victim = target,
		character = character,
		root = root,
		humanoid = humanoid,
		frame = frame,
		base = base,
		slamFrom = slamFrom,
		progress = 0,
		zone = zone,
		check = nil,
		judged = false,
		checkSeq = 0,
		nextCheckAt = now + Difficulty.SkillCheck.FirstDelay,
		lastPressAt = -math.huge,
		finishAt = finishAt,
		startedAt = os.clock(),
		elapsed = 0,
		shownEscape = 0,
		diedAt = nil,
		prompt = prompt,
		link = link,
		pryAt = {},
		lethal = hollow.scripted == nil,
		rescue = nil,
	}
	hollow.hold = hold
	prompt.Triggered:Connect(function(ally)
		local allyRoot = characterRoot(ally)
		local clock = os.clock()
		if hold.rescue or hold.downed then
			if hollow.hold == hold then
				Safe.call("HollowService.joinRescue", joinRescue, hollow, ally)
			end
			return
		end
		if
			ally ~= target
			and hollow.hold == hold
			and hold.diedAt == nil
			and Registry.CrewService.IsAlive(ally)
			and holderOf(ally) == nil
			and hold.humanoid.Health > 0
			and allyRoot ~= nil
			and (allyRoot.Position - root.Position).Magnitude <= prompt.MaxActivationDistance
			and clock - (hold.pryAt[ally] or -math.huge) >= G.PryInterval
		then
			hold.pryAt[ally] = clock
			hold.progress = SkillCheck.pry(hold.progress)
			publishEscape(hold)
			NetService.Fire("Fx", target, "Pried", { by = ally.UserId })
			Registry.TelemetryService.Pried(ally)
		end
	end)
	setState(hollow, "Grab")
	-- the first strike on this target has landed: the guard is for first strikes only
	hollow.exposure[target] = math.max(hollow.exposure[target] or 0, Tuning.Stalk.WarnSeconds)
	hollow.model:SetAttribute("WarningCoil", nil)
	hollow.model:SetAttribute("WarningTarget", nil)
	NetService.Fire("Fx", target, "Grabbed", { style = def.id, kind = hollow.kind })
	Registry.TelemetryService.Grabbed(target, hollow.kind)
	if Registry.RunDirector.IsIntro() then
		Registry.TutorialService.Step(target, "grabbed")
	end
	return true
end

-- Applies one skill-check result to the hold: progress, the clock, the next check.
-- The Ember Watcher's lift turns into his pin on the first missed press: slammed down under his claw, and
-- the victim's screen starts to bleed in at the edges (UI/Veins; no blood in the world).
-- Nobody else alive in the crew: the Ember Watcher's shovel finishes a lone player (black at the impact); with
-- crewmates it is the ordinary kill, like every other Hollow.
local function soloHold(hold: Hold): boolean
	for _, ally in Registry.CrewService.AlivePlayers() do
		if ally ~= hold.victim then
			return false
		end
	end
	return true
end

local function pinHold(hollow: Hollow, final: boolean?)
	local hold = hollow.hold :: Hold
	local def = Grabs.ById[hold.def.onMiss :: string]
	if def == nil then
		return
	end
	hold.def = def
	hold.slamFrom = hold.root.CFrame
	hold.slamAt = os.clock()
	hold.frame = holdFrame(hold.base, def)
	hold.character:SetAttribute("GrabStyle", def.id)
	hollow.model:SetAttribute("GrabStyle", def.id)
	hollow.model:SetAttribute("GrabAt", serverNow())
	if hold.prompt then
		hold.prompt.ObjectText =
			`{hold.victim.DisplayName} (pinned by the {EmberWatcher.displayName("Brute")})`
	end
	NetService.Fire("Fx", hold.victim, "Veins", { at = serverNow() })
	if not final then
		-- the check runs faster, then fades out; when it is gone the death begins (Logic/Grab.pinStage)
		local now = serverNow()
		local from, to = Grab.pinStage(now)
		hold.pinnedAt = now
		hold.pinMisses = 0
		hold.finishAt = to
		hold.character:SetAttribute("GrabFinishAt", to)
		hold.character:SetAttribute("PinFadeFrom", from)
		hold.character:SetAttribute("PinFadeTo", to)
	end
	NetService.FireAll("Fx", "Pinned", { victim = hold.victim.UserId })
end

local function judgeCheck(hollow: Hollow, result: SkillCheck.Result)
	local hold = hollow.hold
	local check = hold and hold.check
	if hold == nil or check == nil then
		return
	end
	hold.judged = true
	local progress, penalty = SkillCheck.apply(hold.progress, result)
	hold.progress = progress
	hold.finishAt -= penalty
	hold.check = nil
	hold.nextCheckAt = serverNow()
		+ SkillCheck.gap(function(lo, hi)
				return rng:NextNumber(lo, hi)
			end)
			* (if hold.pinnedAt then G.PinStage.Gap else 1)
	hold.character:SetAttribute("GrabFinishAt", hold.finishAt)
	publishEscape(hold)
	NetService.Fire("Fx", hold.victim, "SkillResult", {
		id = check.id,
		result = result,
		progress = SkillCheck.fraction(progress),
	})
	if SkillCheck.freed(progress) then
		release(hollow, "Escaped")
	elseif result == "Miss" and hold.def.onMiss then
		pinHold(hollow)
	elseif result == "Miss" and hold.pinnedAt then
		hold.pinMisses = (hold.pinMisses or 0) + 1
		if (hold.pinMisses :: number) >= G.PinStage.MaxMisses then
			hold.finishAt = serverNow() -- too many misses: the death begins now
			hold.character:SetAttribute("GrabFinishAt", hold.finishAt)
		end
	end
end

-- The crew rescue (limb loss, Config/Injury) --------------------------------------------------

-- Whether `ally` may rescue the held victim: alive, free, armed, within `reach`, in line of sight.
local function canRescue(hold: Hold, ally: Player?, reach: number): boolean
	if ally == nil or ally == hold.victim or ally.Parent == nil then
		return false
	end
	local allyRoot = characterRoot(ally)
	if
		allyRoot == nil
		or not Registry.CrewService.IsAlive(ally)
		or holderOf(ally) ~= nil
		or not Registry.InjuryService.CanUseItems(ally)
	then
		return false
	end
	local offset = hold.root.Position - allyRoot.Position
	if offset.Magnitude > reach then
		return false
	end
	local hit = Workspace:Raycast(allyRoot.Position, offset, sightParams)
	local blocker = hit and hit.Instance
	if blocker == nil or blocker:IsDescendantOf(hold.character) then
		return true
	end
	local holder = holderOf(hold.victim)
	return (ally.Character ~= nil and blocker:IsDescendantOf(ally.Character))
		or (holder ~= nil and blocker:IsDescendantOf(holder.model))
end

local function roundTrip(player: Player): number
	local value = 0
	pcall(function()
		value = player:GetNetworkPing() -- round trip, in seconds (as SkillCheck.tolerance reads it)
	end)
	return value
end

local function endRescue(hold: Hold, session: Rescue.Session)
	hold.character:SetAttribute("RescueId", nil)
	NetService.FireAll("Fx", "RescueEnd", {
		id = session.id,
		victim = hold.victim.UserId,
		phase = session.phase,
		why = session.why,
	})
end

--[[
	The clock ran out on someone who still has an arm, with a crewmate close enough to reach them
	in the invitation: open one rescue instead of finishing them. False leaves the finish to run.
]]
function openRescue(hollow: Hollow): boolean
	local hold = hollow.hold :: Hold
	local victim = hold.victim
	if not Registry.InjuryService.Enabled() or hollow.scripted then
		return false
	end
	local side = hold.root.CFrame:PointToObjectSpace(hollow.root.Position).X
	if Injury.targetArm(Registry.InjuryService.Get(victim), side) == nil then
		return false -- already armless: the existing lethal rules
	end
	-- only crewmates who could still arrive inside the invitation are offered it (Rescue.arrivalRadius)
	local outer = InjuryConfig.Rescue.Reach + Tuning.Crew.WalkSpeed * InjuryConfig.Rescue.InviteMax
	local candidates = {}
	local slowest = 0
	for _, ally in Registry.CrewService.AlivePlayers() do
		if ally ~= victim and canRescue(hold, ally, outer) then
			local rtt = roundTrip(ally)
			table.insert(candidates, { ally = ally, rtt = rtt })
			slowest = math.max(slowest, rtt)
		end
	end
	local invite = Rescue.inviteSeconds(slowest)
	local any = false
	for _, c in candidates do
		if canRescue(hold, c.ally, Rescue.arrivalRadius(Tuning.Crew.WalkSpeed, invite, c.rtt)) then
			any = true
		end
	end
	if not any then
		return false -- nobody can get there: the existing death
	end
	rescueSeq += 1
	local session = Rescue.new(rescueSeq, serverNow(), slowest)
	hold.rescue = session
	hold.check = nil
	hold.character:SetAttribute("RescueId", session.id)
	if hold.prompt then
		hold.prompt.ActionText = "Rescue"
		hold.prompt.MaxActivationDistance = InjuryConfig.Rescue.Reach
	end
	NetService.FireAll("Fx", "RescueOpen", {
		id = session.id,
		victim = victim.UserId,
		endsAt = session.inviteEndsAt,
	})
	return true
end

-- A crewmate answered the invitation (the hold's prompt): the first valid one is the rescuer.
function joinRescue(hollow: Hollow, ally: Player)
	local hold = hollow.hold :: Hold
	if not canRescue(hold, ally, InjuryConfig.Rescue.Reach) then
		return
	end
	local downed = hold.downed
	if downed then
		-- each attempt is its own sequence on the Downed rules; a spent or too-late join changes nothing
		if hold.rescue ~= nil or not Downed.join(downed, ally.UserId, serverNow()) then
			return
		end
		rescueSeq += 1
		hold.rescue = Rescue.new(rescueSeq, serverNow(), roundTrip(ally), DownedConfig.Rescue)
		hold.rescueSettled = nil
	end
	local session = hold.rescue
	if session == nil or not Rescue.join(session, ally.UserId, serverNow(), roundTrip(ally)) then
		return
	end
	if hold.prompt then
		hold.prompt.Enabled = false
	end
	if downed then
		-- the whole crew reads who has them: nobody else runs in, and the victim knows help has arrived
		hold.character:SetAttribute("DownedRescuer", ally.DisplayName)
	end
	NetService.FireAll("Fx", "RescueStart", {
		id = session.id,
		victim = hold.victim.UserId,
		rescuer = ally.UserId,
		startsAt = session.startsAt,
		beats = session.rules.Beats,
		window = session.rules.Window,
		endsAt = Rescue.endsAt(session),
	})
end

-- One step of an open rescue: the rescuer must stay able, and it resolves exactly once.
function rescueTick(hollow: Hollow)
	local hold = hollow.hold
	local session = hold and hold.rescue
	if hold == nil or session == nil or hold.rescueSettled then
		return
	end
	if session.rescuer and not Rescue.resolved(session) then
		-- a little slack on reach while they pull: they are braced against it
		if
			not canRescue(hold, Players:GetPlayerByUserId(session.rescuer), InjuryConfig.Rescue.Reach * 1.5)
		then
			Rescue.abandon(session)
		end
	end
	local phase = Rescue.tick(session, serverNow())
	if phase == "Rescued" or phase == "Failed" then
		hold.rescueSettled = true
	end
	if phase == "Rescued" then
		endRescue(hold, session)
		local side = hold.root.CFrame:PointToObjectSpace(hollow.root.Position).X
		local victim = hold.victim
		local arm = Injury.targetArm(Registry.InjuryService.Get(victim), side)
		local rescuer = Players:GetPlayerByUserId(session.rescuer :: number)
		if hold.downed then
			closeDowned(hold, "Rescued")
			local untilAt = serverNow() + DownedConfig.Adrenaline.Seconds
			hold.character:SetAttribute("AdrenalineUntil", untilAt)
			if rescuer and rescuer.Character then
				rescuer.Character:SetAttribute("AdrenalineUntil", untilAt)
			end
		end
		release(hollow, "Rescued")
		if arm then
			Registry.InjuryService.Tear(victim, arm)
		end
		NetService.FireAll(
			"Notify",
			"Crew",
			`{if rescuer then rescuer.DisplayName else "The crew"} tore {victim.DisplayName} free of {grabFeedName(
				hollow.kind
			)}!`
		)
	elseif phase == "Failed" then
		endRescue(hold, session)
		local downed = hold.downed
		if downed and Downed.miss(downed, serverNow()) then
			-- the slot reopens for anyone, once, and the Hollow knows it nearly lost them
			hold.rescue = nil
			hold.rescueSettled = nil
			hold.character:SetAttribute("DownedRescuer", nil)
			hold.character:SetAttribute("DownedRetry", true)
			hollow.model:SetAttribute("DownedMiss", true)
			NetService.FireAll("Fx", "DownedRetry", { id = downed.id, victim = hold.victim.UserId })
			return
		end
		closeDowned(hold, "RescueFailed")
		finishHold(hollow)
	end
end

-- Downed (Config/Downed) ---------------------------------------------------------------------------

-- Station-local +Z is away from the train, whichever way the station lies in the world.
local function awayFromTrain(position: Vector3): Vector3
	local origin = StationService.ToLocal(position).Z
	local x = StationService.ToLocal(position + Vector3.xAxis).Z - origin
	local z = StationService.ToLocal(position + Vector3.zAxis).Z - origin
	local flat = Vector3.new(x, 0, z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zAxis
end

-- Whether the drag can carry the body `step` further: open air ahead and floor under it, or it stays put.
local function dragClear(position: Vector3, step: Vector3): boolean
	local chest = position + Vector3.yAxis * 1.5
	if Workspace:Raycast(chest, step.Unit * (step.Magnitude + 2), sightParams) then
		return false
	end
	local ahead = position + step + step.Unit * 2
	local floor = Workspace:Raycast(ahead + Vector3.yAxis * 3, -Vector3.yAxis * 9, sightParams)
	return floor ~= nil and floor.Normal.Y > 0.7
end

-- One step of the tug-of-war: the Hollow and its victim move together, never through a wall or off an edge.
local function dragStep(hollow: Hollow, hold: Hold, session: Downed.Session)
	local clock = os.clock()
	local dt = clock - (hold.dragAt or clock)
	hold.dragAt = clock
	local speed = Downed.drag(session, hold.crawling == true)
	if speed <= 0 or dt <= 0 then
		return
	end
	local step = awayFromTrain(hold.root.Position) * speed * math.min(dt, 0.25)
	if dragClear(hold.root.Position, step) and dragClear(hollow.root.Position, step) then
		hold.frame += step
		hollow.root.CFrame += step
	end
end

-- The Hollow throws the body down in its kind's drag grip and turns for the fog, head toward the train: the first
-- way round with room. With no room it keeps the grip it has, and the grabbed pose with it.
local function layDown(hollow: Hollow, hold: Hold)
	local def = Grabs.ById[DownedConfig.DragGrab[hollow.kind]]
	if def == nil then
		return
	end
	local position = hollow.root.Position
	local facing = CFrame.lookAt(position, position - awayFromTrain(hold.root.Position))
	for _, turn in { 0, math.pi / 2, -math.pi / 2, math.pi } do
		local base = facing * CFrame.Angles(0, turn, 0)
		local frame = holdFrame(base, def)
		if roomFor(base, frame) then
			local now = serverNow()
			hold.settle = {
				at = os.clock(),
				base = base,
				hollowFrom = hollow.root.CFrame,
				victimFrom = hold.root.CFrame,
			}
			hold.def = def
			hold.frame = frame
			hold.slamFrom = nil
			hold.character:SetAttribute("DownedAt", now)
			hold.character:SetAttribute("GrabAt", now)
			hold.character:SetAttribute("GrabStyle", def.id)
			hollow.model:SetAttribute("GrabAt", now)
			hollow.model:SetAttribute("GrabStyle", def.id)
			return
		end
	end
	hold.character:SetAttribute("DownedAt", serverNow())
end

--[[
	The clock ran out on someone with an arm left and a crewmate who could reach them: the Hollow drags them off
	while the bleed runs (Logic/Downed). False leaves the ordinary rescue and finish to run. Straight-line arrival
	decides at once; a path check follows without holding up the tick, and a crew walled off ends it early.
	Everything the crew reads is an attribute on the victim's character, so a late joiner sees the same thing:
	DownedUntil (the deadline), DownedJoinBy (the last moment a rescue still fits), DownedRescuer (who is pulling)
	and DownedRetry (a miss reopened it once).
]]
function openDowned(hollow: Hollow): boolean
	local hold = hollow.hold :: Hold
	local victim = hold.victim
	if hollow.scripted then
		return false
	end
	local p = params
	local side = hold.root.CFrame:PointToObjectSpace(hollow.root.Position).X
	local rescuers: { Downed.Rescuer } = {}
	local allies: { Player } = {}
	for _, ally in Registry.CrewService.AlivePlayers() do
		local allyRoot = characterRoot(ally)
		if ally ~= victim and allyRoot then
			local gap = (allyRoot.Position - hold.root.Position).Magnitude
			table.insert(rescuers, {
				id = ally.UserId,
				alive = true,
				free = holderOf(ally) == nil,
				hasArm = Registry.InjuryService.CanUseItems(ally),
				arriveIn = math.max(gap - InjuryConfig.Rescue.Reach, 0) / Tuning.Crew.WalkSpeed,
			})
			table.insert(allies, ally)
		end
	end
	local ok = Downed.eligible({
		-- the flag, or the Studio-only dev toggle (DevService `downed`)
		downed = DownedConfig.Enabled
			or (RunService:IsStudio() and ReplicatedStorage:GetAttribute("DownedDev") == true),
		injury = Registry.InjuryService.Enabled(),
		tutorial = p ~= nil and p.tutorial ~= nil,
	}, { hasArm = Injury.targetArm(Registry.InjuryService.Get(victim), side) ~= nil }, rescuers)
	if not ok then
		return false
	end
	rescueSeq += 1
	local session = Downed.new(rescueSeq, victim.UserId, serverNow())
	hold.downed = session
	hold.check = nil
	hold.dragAt = os.clock()
	hold.character:SetAttribute("DownedUntil", session.deadline)
	hold.character:SetAttribute("DownedJoinBy", Downed.joinBy(session))
	hold.character:SetAttribute("GrabFinishAt", session.deadline)
	layDown(hollow, hold)
	if hold.prompt then
		hold.prompt.ActionText = "Rescue"
		hold.prompt.MaxActivationDistance = InjuryConfig.Rescue.Reach
	end
	NetService.FireAll(
		"Fx",
		"RescueOpen",
		{ id = session.id, victim = victim.UserId, endsAt = session.deadline, downed = true }
	)
	task.spawn(function()
		local victimAt = hold.frame.Position
		local window = session.deadline - serverNow() - DownedConfig.Rescue.Length
		for _, ally in allies do
			local allyRoot = characterRoot(ally)
			local path = PathfindingService:CreatePath()
			-- aim for where a rescuer would stand: the anchored pair can block their own spot on the navmesh
			local offset = if allyRoot then allyRoot.Position - victimAt else Vector3.zero
			local goal = victimAt
				+ offset * math.min((InjuryConfig.Rescue.Reach - 1) / math.max(offset.Magnitude, 1), 1)
			local computed = allyRoot ~= nil and pcall(path.ComputeAsync, path, allyRoot.Position, goal)
			if not computed or path.Status ~= Enum.PathStatus.NoPath then
				local length = 0
				if allyRoot and computed and path.Status == Enum.PathStatus.Success then
					local last = allyRoot.Position
					for _, point in path:GetWaypoints() do
						length += (point.Position - last).Magnitude
						last = point.Position
					end
				end
				if length / Tuning.Crew.WalkSpeed <= window then
					return -- someone can get there (or the check itself failed: never kill on its say-so)
				end
			end
		end
		if hollow.hold == hold and hold.rescue == nil and session.phase == "Downed" then
			closeDowned(hold, "Taken")
			finishHold(hollow)
		end
	end)
	return true
end

function closeDowned(hold: Hold, outcome: Downed.Outcome)
	local session = hold.downed
	if session and Downed.settle(session, outcome, serverNow()) then
		for _, name in
			{ "DownedUntil", "DownedAt", "DownedCrawling", "DownedJoinBy", "DownedRescuer", "DownedRetry" }
		do
			hold.character:SetAttribute(name, nil)
		end
		NetService.FireAll(
			"Fx",
			"DownedEnd",
			{ id = session.id, victim = hold.victim.UserId, outcome = outcome }
		)
	end
end

-- One tick of a Downed hold: no bites and no skill checks, only the drag, the rescue and the bleed.
local function downedTick(hollow: Hollow, session: Downed.Session)
	local hold = hollow.hold :: Hold
	hold.root.Anchored = true
	local settle = hold.settle
	if settle then
		local u = math.min((os.clock() - settle.at) / DownedConfig.Settle, 1)
		local eased = u * u * (3 - 2 * u)
		hollow.root.CFrame = settle.hollowFrom:Lerp(settle.base, eased)
		hold.root.CFrame = settle.victimFrom:Lerp(hold.frame, eased)
		if u >= 1 then
			hold.settle = nil
			hold.dragAt = os.clock()
		end
	else
		dragStep(hollow, hold, session)
		hold.root.CFrame = hold.frame
	end
	local now = serverNow()
	if hold.prompt then
		-- offered only while a whole rescue still fits: nobody is sent running for a rescue that cannot land
		hold.prompt.Enabled = hold.rescue == nil and Downed.canJoin(session, now)
	end
	if hold.rescue then
		rescueTick(hollow)
	elseif now >= session.deadline or #Registry.CrewService.AlivePlayers() <= 1 then
		closeDowned(hold, "Taken")
		finishHold(hollow)
	end
end

-- The grab's clock ran out: it finishes them, unless the crew get one rescue first.
function finishHold(hollow: Hollow)
	local hold = hollow.hold :: Hold
	if Registry.DevService.IsGod(hold.victim) or not hold.lethal then
		release(hollow, "Timeout")
		return
	end
	if hold.def.onMiss then
		pinHold(hollow, true) -- still lifted: down under his hand first, so a crewmate can reach them
	end
	if hold.downed == nil and hold.rescue == nil and (openDowned(hollow) or openRescue(hollow)) then
		return
	end
	if hold.def.crush and soloHold(hold) then
		-- the shovel comes down: the client plays the swing, the crunch and the camera; the body goes still
		-- when it lands. Implied only: nothing is torn away (moderation, the 10-28 pass)
		if hold.crushAt == nil then
			hold.crushAt = os.clock() + Tuning.Grab.Crush.Seconds
			hollow.model:SetAttribute("Crush", serverNow())
			NetService.FireAll(
				"Fx",
				"Crush",
				{ victim = hold.victim.UserId, landsIn = Tuning.Grab.Crush.Seconds }
			)
		end
		return
	end
	Registry.CrewService.TagDamage(hold.character, "Hollow")
	-- what it was working on comes away (Builders/Wounds keeps it short of gore)
	Safe.call("HollowService.sever", Wounds.sever, hold.character, hold.def.area)
	hold.humanoid.Health = 0
end

-- One tick of a hold: the grip tightens, the bites land, and the victim may be free.
local function holdTick(hollow: Hollow)
	local hold = hollow.hold :: Hold
	local p = params :: Types.HazardParams
	local clock = os.clock()
	local character = hold.character
	if
		character.Parent == nil
		or hold.root.Parent == nil
		or hold.victim.Parent == nil
		or hold.victim.Character ~= character
	then
		release(hollow, "Gone")
		return
	end
	if hold.diedAt then
		-- it keeps what it caught until the dark takes the body
		if clock - (hold.diedAt :: number) > 2.6 then
			release(hollow, "Gone")
		end
		return
	end
	-- the ground under it gave way: everything falls
	local plan = StationService.Plan()
	if plan then
		local at = StationService.ToLocal(hollow.root.Position)
		local under = LayoutGen.slabAt(plan, at.X, at.Z)
		if under and StationService.IsCollapsed(under.id) then
			closeDowned(hold, "Hazard")
			release(hollow, "Timeout")
			return
		end
	end
	if hold.humanoid.Health <= 0 then
		hold.diedAt = clock
		closeDowned(hold, "Hazard")
		if hold.prompt then
			hold.prompt:Destroy()
			hold.prompt = nil
		end
		return
	end
	local downed = hold.downed
	if downed then
		downedTick(hollow, downed)
		return
	end
	local elapsed = clock - hold.startedAt
	-- keep the victim where the Hollow holds them (a pin slams them there first)
	hold.root.Anchored = true
	if
		not hold.struck
		and hold.def.id ~= "Reach"
		and hollow.kind == "Brute"
		and Tuning.BruteRemake.Enabled
	then
		-- crewmates coming at a distance: one strike of the blade flat into the ground, like a firebox door
		local heat = Tuning.BruteRemake.Heat
		for _, ally in Registry.CrewService.AlivePlayers() do
			local allyRoot = if ally ~= hold.victim then characterRoot(ally) else nil
			local gap = if allyRoot then allyRoot.Position - hollow.root.Position else nil
			local d = if gap then Vector3.new(gap.X, 0, gap.Z).Magnitude else math.huge
			if d <= heat.Strike and d > heat.Pull then
				hold.struck = true
				hollow.model:SetAttribute("ShovelStrike", serverNow())
				NetService.FireAll(
					"Fx",
					"ShovelStrike",
					{ position = hollow.root.Position, radius = heat.Strike }
				)
				break
			end
		end
	end
	if hold.crushAt then
		if clock >= (hold.crushAt :: number) then
			Registry.CrewService.TagDamage(character, "Hollow")
			hold.humanoid.Health = 0
		end
		return
	end
	local slamFrom = hold.slamFrom
	local since = clock - (hold.slamAt or hold.startedAt)
	if slamFrom and since < G.Pin.SlamSeconds then
		local u = since / G.Pin.SlamSeconds
		hold.root.CFrame = slamFrom:Lerp(hold.frame, u * u)
	else
		hold.root.CFrame = hold.frame
	end
	-- bites hurt, but never take the last of you: only the clock running out does
	local damage =
		Grab.survivable(Grab.damage(hold.def, p, hollow.def, hold.elapsed, elapsed), hold.humanoid.Health)
	hold.elapsed = elapsed
	if damage > 0 and not Registry.DevService.IsGod(hold.victim) then
		Registry.CrewService.TagDamage(character, "Hollow")
		hold.humanoid:TakeDamage(damage)
		NetService.Fire("Fx", hold.victim, "Bite", { style = hold.def.id, damage = damage })
		if Tuning.Trauma.WoundMarks then
			Safe.call("HollowService.wound", Wounds.mark, character, hold.def.area, woundRng)
		end
	end
	local now = serverNow()
	-- an unpressed check runs out after its turn: a miss
	local check = hold.check
	if check and not hold.judged and now > SkillCheck.endsAt(check) then
		judgeCheck(hollow, "Miss")
		if hollow.hold ~= hold then
			return
		end
	end
	if hold.check == nil and now >= hold.nextCheckAt and now < hold.finishAt then
		hold.checkSeq += 1
		local fresh = SkillCheck.new(hold.checkSeq, now, hold.zone, function(lo, hi)
			return rng:NextNumber(lo, hi)
		end)
		if hold.pinnedAt then
			fresh.sweep *= G.PinStage.Speed -- the second stage: faster
		end
		hold.check = fresh
		hold.judged = false
		NetService.Fire("Fx", hold.victim, "SkillCheck", fresh)
	end
	publishEscape(hold)
	if SkillCheck.freed(hold.progress) then
		release(hollow, "Escaped")
	elseif hold.rescue then
		rescueTick(hollow)
	elseif now >= hold.finishAt then
		finishHold(hollow)
	end
end

-- Thinking ----------------------------------------------------------------------------------------

local function resolveStrike(hollow: Hollow)
	local target = hollow.target
	hollow.lastStrike = os.clock()
	local function miss()
		setState(hollow, "Recover")
	end
	if target == nil or not Registry.CrewService.IsAlive(target) or Registry.CrewService.IsAboard(target) then
		return miss()
	end
	local root = characterRoot(target)
	if root == nil then
		return miss()
	end
	local offset = root.Position - hollow.root.Position
	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude > H.HitRange * hollow.def.reach or math.abs(offset.Y) > 8 then
		return miss()
	end
	-- facing matters only past its feet: a hunter stops StopShort from its prey without turning, so
	-- someone standing at its feet (beside it, or just behind) is in reach whichever way it faces
	if flat.Magnitude > H.StopShort + 1 and hollow.root.CFrame.LookVector:Dot(flat.Unit) < 0.1 then
		return miss()
	end
	if not reachBetween(hollow.root.Position, root.Position) then
		return miss()
	end
	if not seize(hollow, target) then
		return miss()
	end
end

local function wake(hollow: Hollow)
	-- sleepers already count toward the stop's budget, so waking never adds one
	if hollow.state ~= "Dormant" or params == nil then
		return
	end
	hollow.sleeper = false
	hollow.model:SetAttribute("Emerge", "Wake")
	setState(hollow, "Emerge")
	-- one waking stirs the others nearby
	for _, other in hollows do
		if other.state == "Dormant" and (other.root.Position - hollow.root.Position).Magnitude < 26 then
			local delay = rng:NextNumber(0.4, 1.4)
			task.delay(delay, function()
				if other.model.Parent then
					wake(other)
				end
			end)
		end
	end
end

local function shouldWake(hollow: Hollow): boolean
	local info = StationService.Info()
	if info and serverNow() - info.startedAt >= hollow.stirAt then
		return true
	end
	local position = hollow.root.Position
	for _, player in Registry.CrewService.AlivePlayers() do
		if not Registry.CrewService.IsAboard(player) then
			local root = characterRoot(player)
			if root then
				local distance = (root.Position - position).Magnitude
				if
					distance <= H.WakeRange
					or (distance <= H.WakeSight and clearBetween(position, root.Position))
				then
					return true
				end
			end
		end
	end
	return false
end

local sightingThink: (Hollow, number) -> ()

-- Stalking (Logic/Stalk) ------------------------------------------------------------------------

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function endStalk(hollow: Hollow)
	if hollow.stalk then
		hollow.stalk = nil
		hollow.model:SetAttribute("StalkTarget", nil)
	end
	hollow.model:SetAttribute("Frozen", nil)
end

-- A Surge's patrol: slow, starting round where the Hollow spawned and widening out over the surge
local SURGE_PATROL_START = 14 -- studs from home at the surge's start
local SURGE_PATROL_GROW = 2.5 -- studs added each second
local SURGE_PATROL_PACE = 0.7 -- of its walk speed

local function surgePatrolPoint(hollow: Hollow, clock: number): Vector3?
	local plan = StationService.Plan()
	if plan == nil then
		return nil
	end
	local reach = SURGE_PATROL_START + SURGE_PATROL_GROW * math.max(0, clock - alertAt)
	local home = StationService.ToLocal(hollow.home)
	local angle = rng:NextNumber(0, 2 * math.pi)
	local radius = rng:NextNumber(reach * 0.5, reach)
	local x = math.clamp(home.X + math.sin(angle) * radius, -plan.length / 2 + 10, plan.length / 2 - 10)
	local z = math.clamp(home.Z + math.cos(angle) * radius, safeEdge() + 8, plan.depth - 4)
	return StationService.ToWorld(x, 3 + StationService.Ground(x, z), z)
end

-- A patrol leg is walked to its end: the leg's path is followed on every think. It was set once per
-- leg, while the path was still being worked out, so the Hollow walked straight at the point (into a
-- wall) or only to the path's first bend and stood there till the next leg: the Stalker "being idle"
-- (owner's runs, 12-08 and 12-09).
local function prowl(hollow: Hollow, clock: number)
	if clock >= hollow.wanderUntil then
		local surge = clock < alertUntil
		local point = if surge then surgePatrolPoint(hollow, clock) else wanderPoint()
		local hold = rng:NextNumber(3, 6)
		if point then
			hollow.prowlGoal = spaced(hollow, point)
			hollow.path = nil -- a fresh path to the new leg, not the old chase's
			hollow.pathAt = 0
			-- walk the whole leg before turning (a surge's patrol widens; a wander doesn't stop short)
			local speed = math.max(1, hollow.humanoid.WalkSpeed)
			hold = math.clamp((point - hollow.root.Position).Magnitude / speed, 3, if surge then 14 else 12)
		else
			hollow.prowlGoal = nil
			hold = 1 -- no point found: try again soon rather than stand
		end
		hollow.wanderUntil = clock + hold
	end
	local goal = hollow.prowlGoal
	if goal then
		local position = hollow.root.Position
		if Vector3.new(goal.X - position.X, 0, goal.Z - position.Z).Magnitude < 3 then
			hollow.prowlGoal = nil
			-- arrived: a short look round, then the next leg
			hollow.wanderUntil = math.min(hollow.wanderUntil, clock + rng:NextNumber(0.8, 2))
		elseif hollow.pathFailed then
			-- no way there (behind a wall, inside a yard): turn to another leg rather than walk at the wall
			hollow.pathFailed = false
			hollow.prowlGoal = nil
			hollow.wanderUntil = clock
		else
			moveToward(hollow, goal, false)
		end
	end
end

-- Inside a light's pool: the lit band by the train, a SafeLight or a working building lamp. Red
-- edge danger lamps make no pool.
local function inLampPool(position: Vector3): boolean
	if isLit(position) or StationService.ToLocal(position).Z < safeEdge() then
		return true
	end
	for _, light in CollectionService:GetTagged("LTO_BuildingLamp") do
		local bulb = light.Parent
		if
			light:IsA("Light")
			and light.Enabled
			and bulb
			and bulb:IsA("BasePart")
			and (bulb.Position - position).Magnitude < Tuning.Stalk.LampPool
		then
			return true
		end
	end
	return false
end

-- Whether the crew member at `root` faces `at`: their root's look, never the camera, so a glance
-- never freezes a Hollow.
local function facedBy(root: BasePart, at: Vector3): boolean
	local look = root.CFrame.LookVector
	local to = at - root.Position
	return Stalk.facing(look.X, look.Z, to.X, to.Z)
end

local function nearestCrewmate(player: Player, at: Vector3): number
	local best = math.huge
	for _, other in Registry.CrewService.AlivePlayers() do
		local root = if other ~= player then characterRoot(other) else nil
		if root then
			best = math.min(best, (root.Position - at).Magnitude)
		end
	end
	return best
end

-- A shadow point for a stalk: in the 24-33-stud band around the prey, in sight of them, on open
-- ground outside every light's pool, and the nearest such to the Hollow. Nil when none is legal.
local function shadowPoint(hollow: Hollow, preyAt: Vector3): Vector3?
	local near, far = Stalk.band()
	local away = flat(hollow.root.Position - preyAt)
	local bearing = if away.Magnitude > 0.1
		then math.atan2(away.X, away.Z)
		else rng:NextNumber(0, 2 * math.pi)
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _ = 1, Tuning.Stalk.ShadowSamples do
		local angle = bearing + math.rad(rng:NextNumber(-80, 80))
		local guess = preyAt + Vector3.new(math.sin(angle), 0, math.cos(angle)) * rng:NextNumber(near, far)
		local ground = Workspace:Raycast(guess + Vector3.yAxis * 12, -Vector3.yAxis * 40, sightParams)
		if ground and ground.Normal.Y > 0.6 and math.abs(ground.Position.Y - preyAt.Y) < 8 then
			local point = ground.Position
			if not inLampPool(point) and clearBetween(point, preyAt) then
				local distance = (point - hollow.root.Position).Magnitude
				if distance < bestDistance then
					best, bestDistance = point, distance
				end
			end
		end
	end
	return best
end

-- A remade stop (Tuning.StationRemake): cover all round, so the stalk is more patient and waits at cover.
local function remadeStop(): boolean
	local cfg = Tuning.StationRemake
	local plan = StationService.Plan()
	-- a woven twin turns the grounds on for itself (Config/Woven Parts)
	local grounds = cfg.Parts.Grounds
		or (plan ~= nil and plan.base ~= nil and WovenConfig.Parts.Grounds == true)
	if not (cfg.Enabled and grounds) then
		return false
	end
	return plan ~= nil and cfg.Archetypes[Stations.baseOf(plan.archetype)] == true
end

-- The corners of the remade stop's sight-only cover (Tuning.SightCover: thickets, hedges, the grounds'
-- sheds, walls and trunks): a stalker waits at the edge of one, in the band, out of the lamps, where it
-- still sees its prey, before it tries open ground.
local LURK = { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
local function lurkPoint(hollow: Hollow, preyAt: Vector3): Vector3?
	local near, far = Stalk.band()
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, box in CollectionService:GetTagged(Tuning.SightCover.Group) do
		if box:IsA("BasePart") then
			local size = box.Size
			local reach = math.max(size.X, size.Z) / 2 + 1.5
			local d = flat(box.Position - preyAt).Magnitude
			if d >= near - reach and d <= far + reach then
				for _, c in LURK do
					local q = (box.CFrame * CFrame.new(
						c[1] * (size.X / 2 + 1.5),
						0,
						c[2] * (size.Z / 2 + 1.5)
					)).Position
					local qd = flat(q - preyAt).Magnitude
					if qd >= near and qd <= far then
						local ground =
							Workspace:Raycast(q + Vector3.yAxis * 10, -Vector3.yAxis * 30, sightParams)
						if
							ground
							and ground.Normal.Y > 0.6
							and math.abs(ground.Position.Y - preyAt.Y) < 8
						then
							local point = ground.Position
							if not inLampPool(point) and clearBetween(point, preyAt) then
								local distance = (point - hollow.root.Position).Magnitude
								if distance < bestDistance then
									best, bestDistance = point, distance
								end
							end
						end
					end
				end
			end
		end
	end
	return best
end

-- One stalk per Hollow per target per stop; a target's budgets come back when their post-grab
-- immunity ends.
local function stalkBudget(hollow: Hollow, player: Player): boolean
	local at = hollow.stalked[player]
	if at == nil then
		return true
	end
	local reset = budgetAt[player]
	return reset ~= nil and at < reset and os.clock() >= reset
end

local function huntedByOther(player: Player, except: Hollow): boolean
	for _, other in hollows do
		if
			other ~= except
			and other.target == player
			and (other.state == "Hunt" or other.state == "Windup" or other.state == "Grab")
		then
			return true
		end
	end
	return false
end

-- Whether this Hollow is the one to stalk `player`: nobody stalks them yet and no other prowler
-- sensing them is nearer.
local function nearestFor(hollow: Hollow, player: Player, distance: number): boolean
	local root = characterRoot(player)
	for _, other in hollows do
		if other ~= hollow and other.target == player then
			if other.state == "Stalk" then
				return false
			end
			if
				other.state == "Prowl"
				and root
				and (other.root.Position - root.Position).Magnitude < distance
			then
				return false
			end
		end
	end
	return true
end

-- A shut locked door this hunter faces on its way to its prey, close enough to force.
local function doorInWay(hollow: Hollow, preyAt: Vector3): BasePart?
	local origin = hollow.root.Position
	local hit = Workspace:Raycast(origin, preyAt - origin, sightParams)
	if hit == nil or hit.Distance > Tuning.DoorForce.Reach then
		return nil
	end
	local part = hit.Instance
	if part.Name == "LockedDoor" and part:IsA("BasePart") then
		return part
	end
	local parent = part.Parent
	if parent and parent.Name == "LockedDoor" and parent:IsA("BasePart") then
		return parent
	end
	return nil
end

local function leaveDoor(hollow: Hollow)
	local door = hollow.door
	if door then
		hollow.door = nil
		Registry.BuildingService.LeaveForce(door, hollow)
	end
end

-- The guard is met and the prey is in reach: the strike begins. Telemetry records the warning
-- this target had from this Hollow (an opportunity, not proof it was seen).
local function strikeAttempt(hollow: Hollow, target: Player, targetRoot: BasePart)
	local near = 0
	for _, other in Registry.CrewService.AlivePlayers() do
		local root = if other ~= target then characterRoot(other) else nil
		if root and (root.Position - targetRoot.Position).Magnitude <= 20 then
			near += 1
		end
	end
	Registry.TelemetryService.Tell(target, hollow.exposure[target] or 0, near)
	setState(hollow, "Windup")
end

-- The Ember Watcher's flank is over: the shovel comes down onto the ground again.
local function endFlank(hollow: Hollow)
	if hollow.flank then
		hollow.flank = nil
		hollow.model:SetAttribute("ShovelUp", nil)
	end
end

--[[
	The Ember Watcher, having seen prey in the open, sometimes swings wide and comes round to their side or back with
	the shovel lifted (Logic/BruteFlank): true while he is doing that, false when he comes on as usual.
]]
local function flank(
	hollow: Hollow,
	prey: Player,
	preyRoot: BasePart,
	distance: number,
	visible: boolean,
	chase: number
): boolean
	local clock = os.clock()
	local run = hollow.flank
	if run == nil then
		if
			clock - (hollow.flankTried[prey] or -math.huge) < Tuning.BruteRemake.Flank.Cooldown
			or not visible
		then
			return false
		end
		hollow.flankTried[prey] = clock
		if not BruteFlank.tries(distance, rng:NextNumber()) then
			return false
		end
		run = BruteFlank.plan(clock, rng:NextNumber())
		hollow.flank = run
		hollow.model:SetAttribute("ShovelUp", true)
	end
	local current = run :: BruteFlank.Flank
	local position = hollow.root.Position
	local own = { x = position.X, z = position.Z }
	local at = { x = preyRoot.Position.X, z = preyRoot.Position.Z }
	local look = preyRoot.CFrame.LookVector
	local facing = { x = look.X, z = look.Z }
	if BruteFlank.ends(current, clock, own, at, facing, visible) then
		endFlank(hollow)
		return false
	end
	if BruteFlank.advance(current, own, BruteFlank.goal(current, own, at, facing)) == "Round" then
		endFlank(hollow)
		return false
	end
	if hollow.pathFailed then
		-- no way round (walls, a yard): he gives up the flank and comes on, rather than walk at a wall
		hollow.pathFailed = false
		endFlank(hollow)
		return false
	end
	local goal = BruteFlank.goal(current, own, at, facing)
	hollow.humanoid.WalkSpeed = chase * Tuning.BruteRemake.Flank.Pace
	moveToward(hollow, spaced(hollow, Vector3.new(goal.x, position.Y, goal.z)), false)
	return true
end

--[[
	The giant Brute's prey is inside a building: it can't follow, so it makes for a door or window near
	them (Logic/ReachIn), holds the tell at the frame and reaches in. True while it is doing that; false
	when the prey isn't inside, so the ordinary hunt goes on.
]]
local FEET = 3 -- a crew member's root above their feet (R6)
local function reachIn(hollow: Hollow, prey: Player, preyRoot: BasePart, dt: number, chase: number): boolean
	local buildings = Registry.BuildingService
	local found = if buildings and buildings.BuildingAt then buildings.BuildingAt(preyRoot.Position) else nil
	if found == nil then
		hollow.reach = nil
		hollow.model:SetAttribute("ReachTell", nil)
		return false
	end
	local building = found :: any
	local run = hollow.reach
	if run == nil or run.building ~= building.id then
		run = {
			building = building.id,
			openings = ReachIn.openings(building.plan),
			track = ReachIn.newTrack(),
			telling = false,
		}
		hollow.reach = run
	end
	local reach = run :: ReachRun
	local position = hollow.root.Position
	local own = StationService.ToLocal(position)
	local preyLocal = StationService.ToLocal(preyRoot.Position)
	-- in the building's own plan axes (a building turned to face its lane is turned back) and floor height
	local px, pz = LayoutGen.turn(-building.rot, preyLocal.X - building.x, preyLocal.Z - building.z)
	local ox, oz = LayoutGen.turn(-building.rot, own.X - building.x, own.Z - building.z)
	local floor = StationService.Ground(building.x, building.z)
	local opening, covered =
		ReachIn.choose(reach.openings, px, preyLocal.Y - FEET - floor, pz, ox, oz, reach.track.cooldown)
	reach.track = ReachIn.aim(reach.track, opening)
	if opening == nil then
		-- no way in from anywhere near them: it waits outside
		hollow.model:SetAttribute("ReachTell", nil)
		hollow.humanoid.WalkSpeed = 0
		hollow.humanoid:MoveTo(position)
		return true
	end
	local o = opening :: ReachIn.Opening
	local sx, sz = ReachIn.stand(o)
	local standX, standZ = LayoutGen.toStation(building, sx, sz)
	local frameX, frameZ = LayoutGen.toStation(building, o.x, o.z)
	local standAt = StationService.ToWorld(standX, own.Y, standZ)
	local frameAt = StationService.ToWorld(frameX, o.sill + 2 + floor, frameZ)
	local there = flat(standAt - position).Magnitude <= ReachIn.Config.Arrive
	local before = reach.track.phase
	local fired
	reach.track, fired = ReachIn.step(reach.track, {
		dt = dt,
		covered = covered,
		there = there,
		lit = isLit(frameAt, lightFor(hollow)) or isLit(preyRoot.Position, lightFor(hollow)),
	})
	local phase = reach.track.phase
	local telling = phase == "Tell"
	hollow.model:SetAttribute("ReachTell", if telling then o.kind else nil)
	if fired == "Reach" then
		hollow.model:SetAttribute("ReachTell", nil)
		local face = Vector3.new(frameAt.X, position.Y, frameAt.Z)
		local base = CFrame.lookAt(Vector3.new(standAt.X, position.Y, standAt.Z), face)
		hollow.lastStrike = os.clock()
		-- the tell is the warning this target had (an opportunity, not proof it was seen)
		Registry.TelemetryService.Tell(prey, ReachIn.Config.Tell, 0)
		seize(hollow, prey, { def = Grabs.ById.Reach, base = base })
		return true
	end
	if telling or phase == "Lurk" then
		-- at the frame: still, turned to the opening (the client bends it over and puts its hands on it)
		hollow.humanoid.WalkSpeed = 0
		hollow.humanoid:MoveTo(position)
		if telling and (before ~= "Tell" or not reach.telling) then
			hollow.root.CFrame = CFrame.lookAt(position, Vector3.new(frameAt.X, position.Y, frameAt.Z))
		end
		reach.telling = telling
		return true
	end
	reach.telling = false
	hollow.humanoid.WalkSpeed = chase
	moveToward(hollow, standAt, false)
	return true
end

-- A wanderer shut in where it came up (a yard, the gap behind a row of houses) can reach nobody:
-- if there is no way from it to the platform, or it is snagged on one, find an unseen spot that has
-- a way (surfaceAt).
local function surface(hollow: Hollow, prey: Vector3, snagged: boolean)
	local plan = StationService.Plan()
	if plan == nil then
		return
	end
	hollow.surfaceNext = os.clock() + H.SurfaceRetry
	task.spawn(function()
		local edge = safeEdge() + 8
		local function open(from: Vector3): boolean
			for _, x in { 0, -40, 40 } do
				local path = PathfindingService:CreatePath(NARROW_AGENT)
				local ok = pcall(function()
					path:ComputeAsync(
						from,
						StationService.ToWorld(x, 3 + StationService.Ground(x, edge), edge)
					)
				end)
				if ok and path.Status == Enum.PathStatus.Success then
					return true
				end
			end
			return false
		end
		local from = hollow.root.Position
		if not snagged and open(from) then
			return -- not shut in: it is the prey that can't be reached
		end
		local function unseen(at: Vector3): boolean
			for _, player in Registry.CrewService.AlivePlayers() do
				local root = characterRoot(player)
				if
					root
					and ((root.Position - at).Magnitude < H.SurfaceStuds or clearBetween(at, root.Position))
				then
					return false
				end
			end
			return true
		end
		local height = HollowBuilder.rootHeight(hollow.kind)
		local spots: { Vector3 } = {}
		for _, slab in plan.slabs do
			if
				slab.kind == "Floor"
				and slab.z >= safeEdge() + 10
				and not StationService.IsCollapsed(slab.id)
				and not LayoutGen.sealedAt(plan, slab.x, slab.z)
			then
				table.insert(
					spots,
					StationService.ToWorld(slab.x, height + StationService.Ground(slab.x, slab.z), slab.z)
				)
			end
		end
		table.sort(spots, function(a, b)
			return (a - prey).Magnitude < (b - prey).Magnitude
		end)
		local tries = 0
		for _, spot in spots do
			if
				(spot - from).Magnitude >= H.SurfaceApart
				and unseen(spot)
				and not safeLightAt(spot)
				and roomToStand(spot - Vector3.yAxis * height)
			then
				tries += 1
				if open(spot) then
					-- the stop may have ended, or it may have met someone, while the paths were worked out
					if
						hollow.homing
						and hollow.model.Parent
						and StationService.Plan() == plan
						and unseen(spot)
					then
						hollow.surfaceAt = CFrame.lookAt(spot, Vector3.new(prey.X, spot.Y, prey.Z))
					end
					return
				elseif tries >= H.SurfaceTries then
					return
				end
			end
		end
	end)
end

local function think(hollow: Hollow)
	local clock = os.clock()
	local position = hollow.root.Position
	-- seconds since its last think, kept current through every early return (emerging, sleeping,
	-- holding) so warning time never counts a gap it was not watching (Logic/Stalk)
	local dt = math.clamp(clock - hollow.lastThink, 0, 0.5)
	hollow.lastThink = clock

	if hollow.state == "Dormant" then
		if clock >= hollow.checkAt then
			hollow.checkAt = clock + 0.25
			if shouldWake(hollow) then
				wake(hollow)
			end
		end
		return
	end
	if hollow.state == "Emerge" then
		if clock - hollow.stateAt < H.EmergeSeconds then
			return
		end
		hollow.root.Anchored = false
		pcall(function()
			hollow.root:SetNetworkOwner(nil)
		end)
		setState(hollow, "Prowl")
	end
	if hollow.hold then
		holdTick(hollow)
		return
	end

	if hollow.sighting then
		sightingThink(hollow, dt)
		return
	end
	local walk, chase, lungeSpeed, lungeSeconds = speeds(hollow)
	if clock < hollow.stunnedUntil then
		endStalk(hollow)
		setState(hollow, "Stunned")
		hollow.humanoid.WalkSpeed = 0
		hollow.humanoid:MoveTo(position)
		return
	end
	if clock < hollow.reelUntil then
		-- thrown off: it is shoved back, slowing, before it comes again
		endStalk(hollow)
		local left = (hollow.reelUntil - clock) / Difficulty.PostGrab.StaggerSeconds
		hollow.humanoid.WalkSpeed = math.max(Difficulty.PostGrab.StaggerPush * left, walk * 0.4)
		hollow.humanoid:MoveTo(position - hollow.root.CFrame.LookVector * 4)
		return
	end

	-- caught inside a building as its lights come on: cower, then get out
	local scale = lightFor(hollow)
	if isLit(position, scale) then
		endStalk(hollow)
		leaveDoor(hollow)
		if hollow.state ~= "Repelled" then
			setState(hollow, "Repelled")
		end
		if clock - hollow.stateAt < H.LitFlee then
			hollow.humanoid.WalkSpeed = 0
			hollow.humanoid:MoveTo(position)
		else
			hollow.humanoid.WalkSpeed = walk
			local light = safeLightAt(position, scale)
			local exit = if light then nil else Registry.BuildingService.ExitPoint(position)
			if light then
				local away = Vector3.new(position.X - light.Position.X, 0, position.Z - light.Position.Z)
				local radius = ((light:GetAttribute("Radius") :: number?) or 0) * scale
				local out = if away.Magnitude > 0.1 then away.Unit else Vector3.zAxis
				exit = Vector3.new(light.Position.X, position.Y, light.Position.Z) + out * (radius + 4)
			end
			moveToward(hollow, exit or position, false)
		end
		return
	end

	if hollow.state == "Windup" then
		local target = hollow.target
		local root = target and characterRoot(target)
		hollow.humanoid.WalkSpeed = chase * 0.3
		if root then
			hollow.humanoid:MoveTo(shortOf(position, root.Position))
		end
		if clock - hollow.stateAt >= H.WindupSeconds * hollow.def.windup then
			resolveStrike(hollow)
		end
		return
	end
	if hollow.state == "Recover" then
		hollow.humanoid.WalkSpeed = walk * 0.5
		if clock - hollow.stateAt < H.RecoverSeconds then
			return
		end
		setState(hollow, "Hunt")
	end

	-- every crew member it can sense who is not already in another Hollow's hands
	-- a Surge chases only crew it can see; everyone else it patrols for, outward from where it spawned
	local surge = clock < alertUntil
	local wanderer = hollow.model:GetAttribute("Wanderer") == true
	local sight = sightRange(clock)
	local tier = tutorialTier()
	local grace = if tier then tier.grace else 0
	local best: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDistance = math.huge
	local bestVisible = false
	local current: Player? = hollow.target
	local currentRoot: BasePart? = nil
	local currentDistance = math.huge
	local currentVisible = false
	for _, player in Registry.CrewService.AlivePlayers() do
		local offAt = offTrainAt[player]
		if
			not Registry.CrewService.IsAboard(player)
			and holderOf(player) == nil
			and offAt ~= nil
			and clock - offAt >= grace
			and (hollow.scripted == nil or hollow.scripted == player)
		then
			local root = characterRoot(player)
			local away = hollow.model:GetAttribute("AwayStuds")
			if root and typeof(away) == "number" and StationService.ToLocal(root.Position).Z < away then
				root = nil -- a first run's stop-3 Stalker leaves anyone near the train alone
			end
			if root then
				local distance = (root.Position - position).Magnitude
				if wanderer or distance < sight then
					local visible = clearBetween(position, root.Position)
					if visible then
						Registry.TelemetryService.HollowSeen(player) -- first_hollow_seen (A.4)
					end
					-- unseen, it senses only someone close it isn't already hunting and hasn't just lost;
					-- its own prey out of sight is tracked only within CloseSense (the search covers the rest)
					-- (a stalk in progress keeps its own unseen timer, Persistence, so its prey isn't dropped the
					-- instant it slips behind cover)
					local stalkingThem = hollow.stalk ~= nil and hollow.stalk.target == player
					-- a wanderer comes looking until it has seen them (Logic/Stalk senses)
					if visible then
						hollow.met[player] = true
					end
					local sensed = Stalk.senses({
						visible = visible,
						distance = distance,
						surge = surge,
						wanderer = wanderer,
						met = hollow.met[player] == true,
						hunting = player == current and not stalkingThem,
						lost = clock < (hollow.lostUntil[player] or 0),
					})
					if sensed then
						if player == current then
							currentRoot, currentDistance, currentVisible = root, distance, visible
						end
						if distance < bestDistance then
							best, bestRoot, bestDistance, bestVisible = player, root, distance, visible
						end
					end
				end
			end
		end
	end
	-- keep the target it has unless someone else is much nearer (the new one's warning is its own)
	if currentRoot and best ~= current and not Stalk.switches(currentDistance, bestDistance) then
		best, bestRoot, bestDistance, bestVisible = current, currentRoot, currentDistance, currentVisible
	end
	local stalking = hollow.stalk
	if stalking and (best ~= stalking.target or stalking.target.Parent == nil) then
		-- its prey was seized by another, left, or was given up for someone much nearer
		local seized = holderOf(stalking.target) ~= nil
		endStalk(hollow)
		if seized then
			setState(hollow, "Hunt")
		end
	end

	local edge = safeEdge()
	local ownLocal = StationService.ToLocal(position)
	if ownLocal.Z < edge then
		-- pushed into the light somehow: back out first
		endStalk(hollow)
		hollow.humanoid.WalkSpeed = walk
		hollow.humanoid:MoveTo(
			StationService.ToWorld(ownLocal.X, 3 + StationService.Ground(ownLocal.X, edge + 8), edge + 8)
		)
		setState(hollow, "Repelled")
		return
	end

	hollow.homing = wanderer and best ~= nil and not hollow.met[best]
	if not hollow.homing then
		hollow.noWaySince = nil
		hollow.gainAt = nil
	elseif bestRoot then
		local gainAt = hollow.gainAt
		if
			gainAt == nil
			or (hollow.state ~= "Hunt" and hollow.state ~= "Stalk") -- held off by a light, not snagged
			or hollow.door ~= nil -- busy forcing it
			or bestDistance < H.SnagRange
			or (position - gainAt).Magnitude >= H.SnagStuds
		then
			hollow.gainAt = position
			hollow.gainSince = clock
		end
		local snagged = clock - (hollow.gainSince or clock) >= H.SnagSeconds
		local walledIn = hollow.noWaySince ~= nil and clock - hollow.noWaySince >= H.WalledInSeconds
		if (snagged or walledIn) and clock >= (hollow.surfaceNext or 0) then
			surface(hollow, bestRoot.Position, snagged)
		end
	end

	local platformGone = hollow.platformGone
	hollow.platformGone = nil
	if best and bestRoot then
		hollow.target = best
		hollow.model:SetAttribute("Target", best.UserId) -- who its head follows (HollowAnimator)
		hollow.lastSeen = bestRoot.Position
		hollow.lastSeenAt = clock
		local targetLocal = StationService.ToLocal(bestRoot.Position)
		if targetLocal.Z < edge or isLit(bestRoot.Position, scale) then
			endStalk(hollow)
			setState(hollow, "Repelled")
			hollow.humanoid.WalkSpeed = walk
			if targetLocal.Z < edge and hollow.kind == EMBER then
				-- the Ember Watcher at the platform: he walks to the edge once and stands there, never
				-- pacing after prey along it, then leaves after a few seconds (owner 12-17)
				local gone = platformGone or clock + rng:NextNumber(4, 7)
				hollow.platformGone = gone
				if clock >= gone then
					hollow.model.Parent = nil -- the think loop releases and removes him
					return
				end
				if platformGone == nil then
					local stand = 3 + StationService.Ground(targetLocal.X, edge + 6)
					hollow.humanoid:MoveTo(StationService.ToWorld(ownLocal.X, stand, edge + 6))
				elseif hollow.humanoid.MoveDirection.Magnitude < 0.05 then
					hollow.humanoid.WalkSpeed = 0
				end
			elseif targetLocal.Z < edge then
				local stand = 3 + StationService.Ground(targetLocal.X, edge + 2)
				hollow.humanoid:MoveTo(spaced(hollow, StationService.ToWorld(targetLocal.X, stand, edge + 2)))
			else
				hollow.humanoid:MoveTo(position)
			end
			return
		end

		-- Prowl -> Stalk, or straight to Hunt (Logic/Stalk)
		local remade = remadeStop()
		local settings = Stalk.settings((params :: Types.HazardParams).difficulty, remade)
		if hollow.state ~= "Stalk" and hollow.state ~= "Hunt" then
			local stalker = hollow.model:GetAttribute("StalkWanderer") == true
			-- the giant Brute never stalks: watching it does nothing (B8)
			local commitsDirectly = (wanderer and not stalker) or hollow.scripted ~= nil or giant(hollow)
			-- straight to Hunt: wanderers, alerts and the scripted teacher, prey already close, a stun's
			-- after-effect, a spent budget, or prey another Hollow already hunts (the pack fans out)
			if
				commitsDirectly
				or bestDistance <= settings.commitRange
				or clock < alertUntil
				or clock < hollow.noStalkUntil
				or not stalkBudget(hollow, best)
				or huntedByOther(best, hollow)
			then
				setState(hollow, "Hunt")
			elseif nearestFor(hollow, best, bestDistance) then
				hollow.stalked[best] = clock
				hollow.stalk = {
					target = best,
					track = Stalk.newTrack(),
					point = nil,
					searchAt = 0,
					unseenSince = nil,
				}
				hollow.model:SetAttribute("StalkTarget", best.UserId)
				setState(hollow, "Stalk")
			else
				-- another Hollow is nearer this prey: it stalks, this one keeps prowling
				setState(hollow, "Prowl")
				hollow.humanoid.WalkSpeed = walk
				prowl(hollow, clock)
				return
			end
		end

		if hollow.state == "Stalk" then
			local run = hollow.stalk :: StalkRun
			hollow.exposure[best] = Stalk.expose(hollow.exposure[best] or 0, dt, bestVisible, bestDistance)
			if bestVisible or (wanderer and not hollow.met[best]) then
				run.unseenSince = nil -- in sight, or still on its way to someone it has never seen
			elseif run.unseenSince == nil then
				run.unseenSince = clock
			end
			if run.unseenSince and clock - run.unseenSince >= A.Persistence then
				endStalk(hollow) -- lost: back to prowling, its stalk spent
				hollow.lostUntil[best] = clock + A.LostGrace
				setState(hollow, "Prowl")
				hollow.target = nil
				hollow.model:SetAttribute("Target", nil)
				return
			end
			local faced = facedBy(bestRoot, position)
			local reason
			run.track, reason = Stalk.step(run.track, {
				dt = dt,
				faced = faced,
				alone = nearestCrewmate(best, bestRoot.Position) > settings.aloneRadius,
				lit = inLampPool(bestRoot.Position),
				distance = bestDistance,
				surge = clock < alertUntil,
				seized = false,
			}, settings)
			-- prey that walks right into a frozen Stalker is taken, not stood inside: held by the look, it
			-- stood with its body through the player's for 10 s and more (owner's PC run, 12-05)
			if reason == nil and faced and bestDistance < H.StopShort then
				reason = "touched"
			end
			if reason then
				endStalk(hollow)
				setState(hollow, "Hunt")
			else
				hollow.model:SetAttribute("Frozen", faced or nil)
				if faced then
					-- held by a look: no step, no sound, only the breath and the head following
					hollow.humanoid.WalkSpeed = 0
					hollow.humanoid:MoveTo(position)
					return
				end
				if clock - run.searchAt >= Tuning.Stalk.ShadowRetry then
					run.searchAt = clock
					local point = run.point
					-- on a remade stop, prey that slipped behind cover is looked for again from a new corner
					if
						point == nil
						or not Stalk.inBand((point - bestRoot.Position).Magnitude)
						or (remade and not bestVisible)
					then
						run.point = (if remade then lurkPoint(hollow, bestRoot.Position) else nil)
							or shadowPoint(hollow, bestRoot.Position)
					end
				end
				local point = run.point
				if point == nil then
					-- no legal shadow: hold, and look again next second (the stalk clock runs on)
					hollow.humanoid.WalkSpeed = 0
					hollow.humanoid:MoveTo(position)
				else
					hollow.humanoid.WalkSpeed = walk
					moveToward(hollow, spaced(hollow, point), false)
				end
				return
			end
		end

		if not setState(hollow, "Hunt") then
			hollow.humanoid:MoveTo(position)
			return
		end
		if giant(hollow) and reachIn(hollow, best, bestRoot, dt, chase) then
			endFlank(hollow)
			return
		end
		if
			giant(hollow)
			and Tuning.BruteRemake.Enabled
			and flank(hollow, best, bestRoot, bestDistance, bestVisible, chase)
		then
			return
		end
		local exposure = hollow.exposure[best] or 0
		local guarded = Stalk.guarded(exposure)
		if guarded then
			-- the first-strike guard: coil where it can be seen, and earn the warning first
			hollow.exposure[best] = Stalk.expose(exposure, dt, bestVisible, bestDistance)
			guarded = Stalk.guarded(hollow.exposure[best])
		end
		hollow.model:SetAttribute("WarningCoil", guarded or nil)
		hollow.model:SetAttribute("WarningTarget", if guarded then best.UserId else nil)
		-- Intent (Design step 3): the committed approach, in sight within LungeRange once the guard is met.
		-- It drives the coil on every client; it never delays an attack.
		local intent = not guarded and bestVisible and bestDistance <= H.LungeRange
		if intent ~= (hollow.model:GetAttribute("Intent") == true) then
			hollow.model:SetAttribute("Intent", intent or nil)
			if intent then
				hollow.model:SetAttribute("IntentAt", serverNow())
			end
		end

		-- a shut door between it and its prey: force it, if this stop's Hollows can
		local door = if bestVisible then nil else doorInWay(hollow, bestRoot.Position)
		if door and Registry.BuildingService.RequestForce(door, hollow) then
			hollow.door = door
			hollow.humanoid.WalkSpeed = 0
			hollow.humanoid:MoveTo(position)
			return
		end
		leaveDoor(hollow)

		local lunging = lungeSpeed > 0 and clock < hollow.lungeUntil
		if
			not guarded
			and not lunging
			and lungeSpeed > 0
			and bestVisible
			and bestDistance <= H.LungeRange
			and bestDistance > H.StrikeRange
			and clock - hollow.lastLunge >= H.LungeCooldown
		then
			hollow.lungeUntil = clock + lungeSeconds
			hollow.lastLunge = clock
			lunging = true
			hollow.model:SetAttribute("LungeAt", serverNow())
		end
		hollow.humanoid.WalkSpeed = if lunging then lungeSpeed else chase
		-- straight only on its own floor: prey seen up a stairwell is reached by the ramp
		local direct = bestVisible
			and math.abs(bestRoot.Position.Y - position.Y) < H.SameFloor
			and clock >= hollow.forcePathUntil
		if guarded then
			-- never deliberately inside GuardDistance: pace the prey from there, or hold and coil
			local away = flat(position - bestRoot.Position)
			if bestDistance > Tuning.Stalk.GuardDistance + 0.5 and away.Magnitude > 0.1 then
				moveToward(hollow, bestRoot.Position + away.Unit * Tuning.Stalk.GuardDistance, direct)
			else
				hollow.humanoid.WalkSpeed = 0
				hollow.humanoid:MoveTo(position)
			end
		else
			moveToward(hollow, approach(hollow, best, bestRoot.Position, bestDistance), direct)
			if
				bestDistance <= H.StrikeRange * hollow.def.reach
				and math.abs(bestRoot.Position.Y - position.Y) < 8
				and clock - hollow.lastStrike >= A.StrikeCooldown
				and (graceUntil[best] or 0) <= clock
			then
				strikeAttempt(hollow, best, bestRoot)
			end
		end
	elseif hollow.lastSeen and clock - hollow.lastSeenAt < A.Persistence and hollow.state ~= "Stalk" then
		-- lost sight: search where it saw them last
		if not setState(hollow, "Hunt") then
			hollow.humanoid:MoveTo(position)
			return
		end
		endFlank(hollow)
		hollow.model:SetAttribute("WarningCoil", nil)
		hollow.humanoid.WalkSpeed = chase * H.SearchPace
		moveToward(hollow, spaced(hollow, hollow.lastSeen :: Vector3), false)
		if (position - (hollow.lastSeen :: Vector3)).Magnitude < 4 then
			hollow.lastSeen = nil
		end
	else
		if hollow.target then
			hollow.lostUntil[hollow.target] = clock + A.LostGrace -- shaken off: it can't feel them out again
		end
		endStalk(hollow)
		leaveDoor(hollow)
		setState(hollow, "Prowl")
		hollow.target = nil
		hollow.model:SetAttribute("Target", nil)
		hollow.model:SetAttribute("WarningCoil", nil)
		hollow.humanoid.WalkSpeed = if clock < alertUntil then walk * SURGE_PATROL_PACE else walk
		prowl(hollow, clock)
	end

	-- stuck on a corner (or wedged against another Hollow): sidestep, hunting or walking a patrol leg
	if
		(position - hollow.lastPosition).Magnitude < 0.4
		and (hollow.state == "Hunt" or (hollow.state == "Prowl" and hollow.prowlGoal ~= nil))
	then
		if clock - hollow.stuckSince > 1.2 then
			local side = hollow.root.CFrame.RightVector * (if rng:NextNumber() > 0.5 then 8 else -8)
			hollow.humanoid:MoveTo(position + side)
			hollow.path = nil
			hollow.stuckSince = clock
			if hollow.state == "Prowl" then
				-- stuck on its leg: give it up for another, so it doesn't walk back into the same wall
				hollow.prowlGoal = nil
				hollow.wanderUntil = clock + 1
			end
		end
	else
		hollow.stuckSince = clock
	end
	hollow.lastPosition = position

	-- milling in one spot while hunting (pressed against a ramp's side): drop the path and
	-- follow a fresh one for a while, even with the target in sight
	if hollow.state == "Hunt" and (position - hollow.stallAt).Magnitude < H.StallRadius then
		if clock - hollow.stallSince > H.StallSeconds then
			hollow.path = nil
			hollow.pathAt = 0
			hollow.forcePathUntil = clock + H.StallRepath
			hollow.stallAt = position
			hollow.stallSince = clock
			-- prey holding it off at an open edge (the railing gone with the collapse): it drops over
			-- the edge and climbs up beside them, so an edge is never a place to wait Hollows out
			local target = hollow.target
			local preyRoot = target and characterRoot(target)
			if
				preyRoot
				and (preyRoot.Position - position).Magnitude <= H.LungeRange
				and clock - (hollow.edgeClimbAt or -math.huge) >= EDGE_CLIMB_GAP
			then
				local side = openEdgeBeside(preyRoot.Position)
				if side then
					hollow.edgeClimbAt = clock
					hollow.climbTo = preyRoot.Position + side * 2.5
					hollow.climbFace = preyRoot.Position
				end
			end
		end
	else
		hollow.stallAt = position
		hollow.stallSince = clock
	end
end

-- The direction (station space turned to world) from `position` toward an open edge within a tile:
-- no floor there, or floor that has collapsed. The train's side is never an edge.
function openEdgeBeside(position: Vector3): Vector3?
	local plan = StationService.Plan()
	if plan == nil then
		return nil
	end
	local at = StationService.ToLocal(position)
	local reach = plan.tile * 0.75
	for _, d in { Vector3.new(0, 0, 1), Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, -1) } do
		local x, z = at.X + d.X * reach, at.Z + d.Z * reach
		if z > safeEdge() then
			local slab = LayoutGen.slabAt(plan, x, z)
			if slab == nil or StationService.IsCollapsed(slab.id) then
				local here = StationService.ToWorld(at.X, at.Y, at.Z)
				local there = StationService.ToWorld(x, at.Y, z)
				local outward = flat(there - here)
				if outward.Magnitude > 1e-3 then
					return outward.Unit
				end
			end
		end
	end
	return nil
end

local function pickKind(): string
	local p = params :: Types.HazardParams
	if bruteDue then
		-- this stop's late Brute (Tuning.BruteRemake.Returns): the first Hollow to come is it, and only one
		bruteDue = false
		return "Brute"
	end
	local options: { { kind: string, weight: number } } = {}
	local total = 0
	-- the Ember Watcher's own place in the roll (Logic/EmberDirector): the Stalker's weight, one at a time
	local alive = 0
	for _, other in hollows do
		if other.kind == "Brute" then
			alive += 1
		end
	end
	if
		EmberDirector.rolls({ tutorial = p.tutorial, stop = p.stop, alive = math.max(alive, emberSpawned) })
	then
		local weight = EmberDirector.weight((Difficulty.HollowKinds :: any).Stalker, p.difficulty)
		total += weight
		table.insert(options, { kind = EMBER, weight = weight })
	end
	for kind, pair in Difficulty.HollowKinds :: { [string]: { number } } do
		if Tuning.HollowBenched[kind] or (kind == "Brute" and EmberDirector.enabled()) then
			continue
		end
		local weight = MathX.lerp(pair[1], pair[2], p.difficulty)
		total += weight
		table.insert(options, { kind = kind :: string, weight = weight })
	end
	table.sort(options, function(a, b)
		return a.kind < b.kind
	end)
	local roll = rng:NextNumber() * total
	for _, option in options do
		roll -= option.weight
		if roll <= 0 then
			return option.kind
		end
	end
	return "Stalker"
end

local function add(at: CFrame, kind: string, state: string, emerge: string?): Hollow
	local model, humanoid = HollowBuilder.build(at, kind)
	local root = model.PrimaryPart :: BasePart
	root.Anchored = true
	local seed = rng:NextInteger(1, 1e6)
	model:SetAttribute("Seed", seed)
	model:SetAttribute("State", state)
	model:SetAttribute("StateAt", serverNow())
	if emerge then
		model:SetAttribute("Emerge", emerge)
	end
	-- its own pace, a little quicker or slower than the rest of its kind
	local pace = 1 + (rng:NextNumber() * 2 - 1) * H.PaceSpread
	model:SetAttribute("Pace", pace)
	model.Parent = folder
	humanoid.WalkSpeed = 0
	local hollow: Hollow = {
		model = model,
		humanoid = humanoid,
		root = root,
		kind = kind,
		def = (Tuning.HollowKinds :: any)[kind] :: KindDef,
		pace = pace,
		order = Grab.order(kind, seed),
		state = state,
		stateAt = os.clock(),
		target = nil,
		lastSeen = nil,
		lastSeenAt = 0,
		lastStrike = 0,
		stunnedUntil = 0,
		reelUntil = 0,
		wanderUntil = 0,
		prowlGoal = nil,
		home = at.Position,
		lastPosition = at.Position,
		stuckSince = os.clock(),
		stallAt = at.Position,
		stallSince = os.clock(),
		forcePathUntil = 0,
		lungeUntil = 0,
		lastLunge = 0,
		path = nil,
		pathIndex = 1,
		pathAt = 0,
		pathing = false,
		sleeper = state == "Dormant",
		stirAt = math.huge,
		checkAt = 0,
		hold = nil,
		stalk = nil,
		exposure = {},
		stalked = {},
		lostUntil = {},
		met = {},
		flankTried = {},
		noStalkUntil = 0,
		lastThink = os.clock(),
		door = nil,
		sighting = nil,
	}
	table.insert(hollows, hollow)
	return hollow
end

-- A Hollow the dark took (its floor gave way, or it was led off an open edge) is not killed: Hollows
-- cannot be, only outrun, stunned or kept out with light. It climbs back up over the nearest standing
-- floor from `near`, working in toward the train, facing `face` (or the train). Nil if no floor holds.
local function climbBack(kind: string, wanderer: boolean, near: Vector3, face: Vector3?): Hollow?
	local plan = StationService.Plan()
	if plan == nil or params == nil then
		return nil
	end
	local starts = { near }
	if face then
		table.insert(starts, face) -- prey at an edge: up beside them if the edge side has no floor
	end
	for _, start in starts do
		local at = StationService.ToLocal(start)
		local x = math.clamp(at.X, -plan.length / 2 + plan.tile / 2, plan.length / 2 - plan.tile / 2)
		local z = math.min(at.Z, plan.depth - 3)
		for _ = 1, 12 do
			if z < safeEdge() + 10 then
				break
			end
			local slab = LayoutGen.slabAt(plan, x, z)
			if slab and slab.kind == "Floor" and not StationService.IsCollapsed(slab.id) then
				local height = HollowBuilder.rootHeight(kind) + StationService.Ground(x, z)
				local position = StationService.ToWorld(x, height, z)
				if safeLightAt(position) then
					return nil
				end
				local toward = face or StationService.ToWorld(x, height, 0)
				local look = Vector3.new(toward.X, position.Y, toward.Z)
				local hollow = add(
					if (look - position).Magnitude > 1e-3
						then CFrame.lookAt(position, look)
						else CFrame.new(position),
					kind,
					"Emerge",
					"Climb"
				)
				if wanderer then
					hollow.model:SetAttribute("Wanderer", true)
				end
				return hollow
			end
			z -= plan.tile / 2
		end
	end
	-- no standing floor near: it rises at the fog front like any other, past the cap (it was counted)
	local at = StationService.ToLocal(near)
	HollowService.TrySpawn(at.X, plan.depth / 2, kind, wanderer, true)
	return nil
end

-- Tutorial ------------------------------------------------------------------------------------

-- Open ground of the stop for the teaching Hollow: the yard's own floor (not a roof, not a
-- building, not a fallen slab), inside the edge's hazard rail and clear of the platform.
-- Room for a body standing on `ground`: nothing a Hollow collides with overlaps the space it would
-- fill. Slabs only say the floor is open; a house, a wall or a walk-in room built on a Floor slab
-- once put a Stalker inside the brickwork at the doors (owner, 12-04).
local standParams = OverlapParams.new()
standParams.CollisionGroup = "Hollows" -- the crew, the edge rail and sight-only cover do not count
standParams.RespectCanCollide = true
standParams.MaxParts = 1
function roomToStand(ground: Vector3): boolean
	local exclude: { Instance } = { Workspace.Terrain }
	if folder then
		table.insert(exclude, folder)
	end
	standParams.FilterDescendantsInstances = exclude
	standParams.FilterType = Enum.RaycastFilterType.Exclude
	local box = CFrame.new(ground + Vector3.yAxis * 3.1)
	return #Workspace:GetPartBoundsInBox(box, Vector3.new(3, 5.4, 3), standParams) == 0
end

local function openGround(position: Vector3): boolean
	local plan = StationService.Plan()
	if plan == nil then
		return false
	end
	local p = StationService.ToLocal(position)
	local margin = Stations.Edge.TapeBack + 1
	if
		math.abs(p.Y) > 2.5
		or math.abs(p.X) > plan.length / 2 - margin
		or p.Z < Tuning.World.SafeStrip + 4
		or p.Z > plan.depth - margin
	then
		return false
	end
	local slab = LayoutGen.slabAt(plan, p.X, p.Z)
	return slab ~= nil
		and slab.kind == "Floor"
		and not StationService.IsCollapsed(slab.id)
		and roomToStand(position)
end

-- Brings the teaching Hollow (a Stalker) up behind `player` to teach the skill check (Config/Tutorial ScriptedGrab),
-- out of the dark on the stop's open ground: behind first, then the sides, then ahead.
local function spawnScripted(player: Player): Hollow?
	local root = characterRoot(player)
	if root == nil then
		return nil
	end
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	local forward = if look.Magnitude > 0.1 then look.Unit else Vector3.zAxis
	local right = forward:Cross(Vector3.yAxis)
	local height = HollowBuilder.rootHeight(T.ScriptedGrab.Kind)
	local sides = {
		-forward,
		(-forward + right).Unit,
		(-forward - right).Unit,
		right,
		-right,
		(forward + right).Unit,
		(forward - right).Unit,
		forward,
	}
	for _, scale in { 1, 0.7, 1.3 } do
		for _, side in sides do
			local guess = root.Position + side * T.ScriptedGrab.Distance * scale
			local ground = Workspace:Raycast(guess + Vector3.yAxis * 12, -Vector3.yAxis * 40, sightParams)
			if
				ground
				and ground.Normal.Y > 0.6
				and openGround(ground.Position)
				and not safeLightAt(ground.Position)
			then
				local at = ground.Position + Vector3.yAxis * height
				local face = Vector3.new(root.Position.X, at.Y, root.Position.Z)
				local hollow = add(CFrame.lookAt(at, face), T.ScriptedGrab.Kind, "Emerge", "Rise")
				hollow.scripted = player
				hollow.model:SetAttribute("Scripted", true)
				return hollow
			end
		end
	end
	return nil
end

-- Stop 1's sighting -------------------------------------------------------------------------

-- Clear of every light's pool by Sighting.LampMargin: the point and four around it are all dark.
local function darkAround(point: Vector3): boolean
	local margin = T.Sighting.LampMargin
	for _, offset in
		{
			Vector3.zero,
			Vector3.xAxis * margin,
			-Vector3.xAxis * margin,
			Vector3.zAxis * margin,
			-Vector3.zAxis * margin,
		}
	do
		if inLampPool(point + offset) then
			return false
		end
	end
	return true
end

-- A spot for the sighting: in sight of `root`, dark around, on the ground. 15-17 studs if any fits,
-- else the nearest legal spot up to 24.
local function sightingSpot(root: BasePart): Vector3?
	local look = flat(root.CFrame.LookVector)
	local base = if look.Magnitude > 0.1 then math.atan2(look.X, look.Z) else 0
	local function search(distances: { number }): Vector3?
		for _, distance in distances do
			-- ahead first, sweeping out to the sides, never further round than SpawnDegrees (not behind)
			local steps = 2 * math.floor(T.Sighting.SpawnDegrees / 10)
			for i = 0, steps do
				local turn = (if i % 2 == 0 then 1 else -1) * math.ceil(i / 2) * math.rad(10)
				local angle = base + turn
				local guess = root.Position + Vector3.new(math.sin(angle), 0, math.cos(angle)) * distance
				local ground = Workspace:Raycast(guess + Vector3.yAxis * 12, -Vector3.yAxis * 40, sightParams)
				if ground and ground.Normal.Y > 0.6 and math.abs(ground.Position.Y - root.Position.Y) < 6 then
					local point = ground.Position
					if darkAround(point) and clearBetween(point, root.Position) and roomToStand(point) then
						return point
					end
				end
			end
		end
		return nil
	end
	local near, far, fallback = T.Sighting.Near, T.Sighting.Far, T.Sighting.Fallback
	local preferred = search({ (near + far) / 2, near, far })
	if preferred then
		return preferred
	end
	local outward: { number } = {}
	for distance = far + 1, fallback do
		table.insert(outward, distance)
	end
	for distance = near - 1, 4, -1 do
		table.insert(outward, distance)
	end
	table.sort(outward, function(a, b)
		return math.abs(a - (near + far) / 2) < math.abs(b - (near + far) / 2)
	end)
	return search(outward)
end

local function spawnSighting(player: Player): Hollow?
	local root = characterRoot(player)
	if root == nil then
		return nil
	end
	local spot = sightingSpot(root)
	if spot == nil then
		return nil
	end
	local kind = T.Sighting.Kind
	local at = spot + Vector3.yAxis * HollowBuilder.rootHeight(kind)
	local hollow =
		add(CFrame.lookAt(at, Vector3.new(root.Position.X, at.Y, root.Position.Z)), kind, "Stalk", nil)
	hollow.sighting = { track = Sighting.new(), lastAt = os.clock(), withdrawAt = nil, away = nil }
	hollow.model:SetAttribute("Sighting", true)
	hollow.model:SetAttribute("Frozen", true)
	hollow.model:SetAttribute("Target", player.UserId)
	hollow.humanoid.WalkSpeed = 0
	return hollow
end

-- The sighting holds its Stalk freeze until Logic/Sighting lets it go, then walks into the dark and
-- is gone. It never hunts, strikes or grabs. Each crew member's line-of-sight seconds go to
-- telemetry (sighting_exposure: an opportunity to see it, not proof they noticed).
sightingThink = function(hollow: Hollow, dt: number)
	local run = hollow.sighting :: SightingRun
	local position = hollow.root.Position
	if run.withdrawAt then
		if os.clock() - run.withdrawAt >= T.Sighting.WithdrawSeconds then
			HollowService.Dismiss(hollow.model)
		end
		return
	end
	local watchers: { Sighting.Watcher } = {}
	local nearest: Player? = nil
	local nearestDistance = math.huge
	for _, player in Registry.CrewService.AlivePlayers() do
		local root = characterRoot(player)
		if root then
			-- seen only while on their screen: line of sight and within ViewDegrees of where they face
			local look, to = flat(root.CFrame.LookVector), flat(position - root.Position)
			local inView = look.Magnitude > 0.1
				and to.Magnitude > 0.1
				and look.Unit:Dot(to.Unit) >= math.cos(math.rad(T.Sighting.ViewDegrees))
			local sight = inView and clearBetween(position, root.Position)
			local distance = (root.Position - position).Magnitude
			if sight then
				Registry.TelemetryService.HollowSeen(player)
			end
			table.insert(watchers, {
				id = player.UserId,
				offTrain = not Registry.CrewService.IsAboard(player),
				sight = sight,
				facing = sight and facedBy(root, position),
			})
			if distance < nearestDistance then
				nearest, nearestDistance = player, distance
			end
		end
	end
	if nearest then
		hollow.model:SetAttribute("Target", nearest.UserId) -- the head follows the nearest watcher
	end
	local reason
	run.track, reason = Sighting.step(run.track, dt, watchers)
	if reason == nil then
		return
	end
	-- withdraw: back into the dark at walking pace, away from the train
	for _, player in Registry.CrewService.AlivePlayers() do
		Registry.TelemetryService.Sighting(player, run.track.seen[player.UserId] or 0)
	end
	run.withdrawAt = os.clock()
	local here = StationService.ToLocal(position)
	run.away = StationService.ToWorld(here.X, 3 + StationService.Ground(here.X, here.Z + 60), here.Z + 60)
	hollow.model:SetAttribute("Frozen", nil)
	hollow.model:SetAttribute("Target", nil)
	setState(hollow, "Prowl")
	hollow.humanoid.WalkSpeed = (params :: Types.HazardParams).hollowWalk * hollow.def.walk
	moveToward(hollow, run.away :: Vector3, false)
end

-- Notes who has stepped off the train at this stop, and sends the teaching Hollow when due.
local function tutorialStep()
	local clock = os.clock()
	for _, player in Registry.CrewService.AlivePlayers() do
		if not Registry.CrewService.IsAboard(player) then
			if offTrainAt[player] == nil then
				offTrainAt[player] = clock
			end
			if sightingPending and clock >= sightingTryAt then
				-- a crew member off the train: the sighting appears in their sight, looking again
				-- every RetrySeconds while no dark spot is in view (lamps, walls)
				sightingTryAt = clock + T.Sighting.RetrySeconds
				if spawnSighting(player) then
					sightingPending = false
				end
			end
		end
	end
	if not scripted.pending or scripted.hollow ~= nil then
		return
	end
	local tier = tutorialTier()
	local due = (if tier then tier.grace else 0) + T.ScriptedGrab.AfterGrace
	for player, offAt in offTrainAt do
		local root = characterRoot(player)
		if
			clock - offAt >= due
			and root
			and Registry.CrewService.IsAlive(player)
			and not Registry.CrewService.IsAboard(player)
			and holderOf(player) == nil
			and not safeLightAt(root.Position)
		then
			scripted.hollow = spawnScripted(player)
			return
		end
	end
end

-- Lifecycle -----------------------------------------------------------------------------------

function HollowService.Init()
	folder = Instance.new("Folder")
	folder.Name = "Hollows"
	folder.Parent = Workspace
end

function HollowService.Start()
	StationService.Cleared:Connect(HollowService.Clear)
	-- One press for the victim's current check, with the bounded window they pressed in.
	NetService.Handle("SkillCheck", function(player, id: number, pressedAt: number, window: number?)
		local hollow = holderOf(player)
		if hollow == nil or params == nil then
			return
		end
		local hold = hollow.hold :: Hold
		if hold.diedAt then
			return
		end
		local now = serverNow()
		local ok = SkillCheck.accept(hold.check, hold.judged, id, now, hold.lastPressAt)
		hold.lastPressAt = now
		if not ok then
			return
		end
		local ping = 0
		pcall(function()
			ping = player:GetNetworkPing()
		end)
		judgeCheck(
			hollow,
			SkillCheck.judgePress(
				hold.check :: SkillCheck.Check,
				pressedAt,
				now,
				SkillCheck.tolerance(ping),
				window
			)
		)
	end)
	-- A rescuer's press for one beat, made at server time `pressedAt` on their screen (Logic/Rescue).
	NetService.Handle("Rescue", function(player, id: number, beat: number, pressedAt: number)
		for _, hollow in hollows do
			local session = hollow.hold and hollow.hold.rescue
			if session and session.id == id then
				local result = Rescue.press(session, player.UserId, beat, pressedAt, serverNow())
				NetService.Fire("Fx", player, "RescueBeat", { id = id, beat = beat, result = result })
				Safe.call("HollowService.rescueTick", rescueTick, hollow)
				return
			end
		end
	end, function(player)
		return Registry.CrewService.IsAlive(player)
	end)
	-- the victim pushing against the drag (their move input, read on their client)
	NetService.Handle("DownedCrawl", function(player, crawling: boolean)
		local holder = holderOf(player)
		local hold = holder and holder.hold
		if hold and hold.downed then
			hold.crawling = crawling
			hold.character:SetAttribute("DownedCrawling", crawling or nil)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		graceUntil[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(1 / H.ThinkHz)
			if params then
				refreshSightFilter()
				Safe.call("HollowService.tutorial", tutorialStep)
				for i = #hollows, 1, -1 do
					local hollow = hollows[i]
					local fell = hollow.model.Parent ~= nil
						and hollow.root.Position.Y < Tuning.World.FloorY - 60
					if hollow.surfaceAt and hollow.homing and hollow.model.Parent ~= nil then
						-- the ground takes it, unseen, and gives it back where there is a way through
						local again = add(hollow.surfaceAt, hollow.kind, "Emerge", "Rise")
						for _, name in { "Wanderer", "StalkWanderer", "AwayStuds" } do
							again.model:SetAttribute(name, hollow.model:GetAttribute(name))
						end
						release(hollow, "Gone")
						hollow.model:Destroy()
						table.remove(hollows, i)
					elseif hollow.model.Parent == nil or fell or hollow.climbTo then
						local near = hollow.climbTo or hollow.root.Position
						local face = hollow.climbFace
						local wanderer = hollow.model:GetAttribute("Wanderer") == true
						local climbs = fell or hollow.climbTo ~= nil
						release(hollow, "Gone")
						hollow.model:Destroy()
						table.remove(hollows, i)
						if climbs then
							Safe.call("HollowService.climbBack", climbBack, hollow.kind, wanderer, near, face)
						end
					else
						Safe.call("HollowService.think", think, hollow)
					end
				end
			end
		end
	end)
end

function HollowService.Configure(hazards: Types.HazardParams)
	params = hazards
	emberSpawned = 0
	wandererPending = hazards.hollowCap > 0 and not hazards.dormantStart
	local tier = Tutorial.def(hazards.tutorial)
	lightScale = if tier then tier.safeLightScale else 0
	safeLights = {}
	for _, part in CollectionService:GetTagged(T.SafeLight.Tag) do
		if part:IsA("BasePart") then
			table.insert(safeLights, part)
		end
	end
	if Registry.TrainService then
		Registry.TrainService.SetSafeGlow(lightScale > 0)
	end
	table.clear(offTrainAt)
	scripted = {
		-- never on the tutorial ride: it has no Hollow at all (owner 12-20); the skill check is taught on a real run
		pending = tier ~= nil
			and tier.scriptedGrab
			and not Registry.RunDirector.IsIntro()
			and (hazards.stop or 1) == T.ScriptedGrab.Stop,
		hollow = nil,
	}
	-- E2's arm when it runs (hazards.sighting), else the Config/Tutorial flag
	local sightingOn = if hazards.sighting ~= nil then hazards.sighting else T.Sighting.Enabled
	sightingPending = tier ~= nil and tier.sighting and sightingOn and (hazards.stop or 1) == 1
	local info = StationService.Info()
	-- the old late return, only while Logic/EmberDirector is off (with it on, pickKind rolls him)
	bruteDue = not EmberDirector.enabled()
		and Tuning.BruteRemake.Enabled
		and Tuning.BruteRemake.Returns
		and info ~= nil
		and info.emergency == nil
		and not hazards.dormantStart
		and not hazards.scriptedOnly
		-- the Long Line level, like every stop-indexed input: Short Line stops 4 and 5 read levels 6 and 8
		and ReachIn.returns(
			info.layoutSeed,
			hazards.level or hazards.stop,
			hazards.tutorial,
			hazards.difficulty
		)
	bruteStop = bruteDue
end

-- Retain planned sleepers and fill larger buildings with distinct, clear interior spots.
function HollowService.Prepare(plan: LayoutGen.Plan)
	local p = params
	if p == nil or p.hollowCap <= 0 or p.scriptedOnly then
		return
	end
	local sleepers = table.clone(plan.sleepers)
	local info = StationService.Info()
	local placement = Rng.new(Rng.derive(if info then info.layoutSeed else 0, "extraSleepers"))
	local tuning = Difficulty.Sleepers
	local clearance = tuning.Clearance
	for _, building in plan.buildings do
		local def = Buildings.Defs[building.plan.kind]
		local target = math.ceil(def.size[1] * def.size[2] / tuning.TilesPerSleeper)
		local count = 0
		for _, sleeper in sleepers do
			if sleeper.building == building.id then
				count += 1
			end
		end
		local rooms = building.plan.rooms
		for attempt = 1, target * tuning.AttemptsPerSleeper do
			if count >= target or #rooms == 0 then
				break
			end
			local room = rooms[(attempt - 1) % #rooms + 1]
			local rect = room.rect
			if rect.x1 - rect.x0 <= clearance * 2 or rect.z1 - rect.z0 <= clearance * 2 then
				continue
			end
			local x = placement:range(rect.x0 + clearance, rect.x1 - clearance)
			local z = placement:range(rect.z0 + clearance, rect.z1 - clearance)
			local clear = true
			for _, item in building.plan.items do
				local furniture = Buildings.Furniture[item.kind]
				local turned = item.rot % 180 ~= 0
				local halfX = (if turned then furniture.d else furniture.w) / 2
				local halfZ = (if turned then furniture.w else furniture.d) / 2
				if math.abs(x - item.x) < halfX + clearance and math.abs(z - item.z) < halfZ + clearance then
					clear = false
					break
				end
			end
			for _, door in room.doors do
				local dx, dz
				if door.side == "N" or door.side == "S" then
					dx, dz = door.at, if door.side == "N" then rect.z1 else rect.z0
				else
					dx, dz = if door.side == "E" then rect.x1 else rect.x0, door.at
				end
				if (x - dx) ^ 2 + (z - dz) ^ 2 < (clearance * 2) ^ 2 then
					clear = false
				end
			end
			local worldX, worldZ = LayoutGen.toStation(building, x, z)
			for _, sleeper in sleepers do
				if
					math.abs(worldX - sleeper.x) < clearance * 2
					and math.abs(worldZ - sleeper.z) < clearance * 2
				then
					clear = false
					break
				end
			end
			if clear then
				local roomDef = Buildings.Rooms[room.kind]
				local kind = (if roomDef then roomDef.sleeperKind else nil)
					or (if placement:chance(0.25) then "Crawler" else "Stalker")
				table.insert(
					sleepers,
					{ x = worldX, y = 0, z = worldZ, rot = 0, kind = kind, building = building.id }
				)
				count += 1
			end
		end
	end
	-- sleepers share the stop's budget with the fog spawns and the wanderer
	placement:shuffle(sleepers)
	for i, sleeper in sleepers do
		if i > (if p.dormantStart then p.hollowCap else HollowBudget.sleepers(p.hollowCap)) then
			break
		end
		local kind = if Tuning.HollowBenched[sleeper.kind] then "Stalker" else sleeper.kind
		local height = HollowBuilder.rootHeight(kind) + StationService.Ground(sleeper.x, sleeper.z)
		local position = StationService.ToWorld(sleeper.x, sleeper.y + height, sleeper.z)
		local facing = StationService.ToWorld(
			sleeper.x - math.sin(math.rad(sleeper.rot)),
			sleeper.y + height,
			sleeper.z - math.cos(math.rad(sleeper.rot))
		)
		local hollow = add(CFrame.lookAt(position, facing), kind, "Dormant", nil)
		hollow.stirAt = if p.dormantStart then math.huge else p.dwell * H.SleeperStir * rng:NextNumber(1, 1.6)
	end
end

-- Every Hollow at the stop, sleepers included: the stop's budget covers them all.
function HollowService.Count(): number
	return #hollows
end

-- Spawns one Hollow near station-local (x, z) if the cap allows and the ground holds.
-- Some climb up over the far edge out of the dark instead. `kind` forces its kind (Studio).
-- An `extra` (a timed event's) ignores the cap. Returns the new Hollow's model too.
function HollowService.TrySpawn(
	x: number,
	z: number,
	kind: string?,
	wanderer: boolean?,
	extra: boolean?
): (boolean, Model?)
	local p = params
	local plan = StationService.Plan()
	if
		p == nil
		or plan == nil
		or (
			not extra
			and HollowService.Count() >= p.hollowCap - (if wandererPending and not wanderer then 1 else 0)
		)
	then
		return false, nil
	end
	local fromEdge = rng:NextNumber() < 0.35
	if fromEdge then
		z = plan.depth - plan.tile / 2
	end
	local slab = LayoutGen.slabAt(plan, x, z)
	local tries = 0
	-- (a woven twin's shut yards hold no one: step toward the train out of them too)
	while
		(
			slab == nil
			or slab.kind ~= "Floor"
			or StationService.IsCollapsed(slab.id)
			or LayoutGen.sealedAt(plan, x, z)
		) and tries < 8
	do
		tries += 1
		fromEdge = false
		z -= plan.tile
		x += rng:NextNumber(-6, 6)
		slab = LayoutGen.slabAt(plan, x, z)
	end
	if
		slab == nil
		or slab.kind ~= "Floor"
		or StationService.IsCollapsed(slab.id)
		or LayoutGen.sealedAt(plan, x, z)
		or z < safeEdge() + 10
	then
		return false, nil
	end
	local forced = if kind and (Tuning.HollowKinds :: any)[kind] then kind else nil
	local chosen = forced or pickKind()
	local localZ = if fromEdge then plan.depth - 3 else slab.z
	local height = HollowBuilder.rootHeight(chosen) + StationService.Ground(slab.x, localZ)
	local position = StationService.ToWorld(slab.x, height, localZ)
	if safeLightAt(position) then
		return false, nil
	end
	if not fromEdge and not roomToStand(position - Vector3.yAxis * HollowBuilder.rootHeight(chosen)) then
		return false, nil -- a building stands on this slab (one climbing over the edge is in the open air)
	end
	local facing = StationService.ToWorld(slab.x, height, 0)
	local hollow =
		add(CFrame.lookAt(position, facing), chosen, "Emerge", if fromEdge then "Climb" else "Rise")
	if chosen == EMBER and not forced and EmberDirector.enabled() then
		emberSpawned += 1
	end
	if wanderer then
		hollow.model:SetAttribute("Wanderer", true)
		wandererPending = false
	end
	return true, hollow.model
end

-- A Surge: every Hollow at the stop wakes for `seconds`, hunts any crew member it sees, and patrols
-- slowly outward from where it spawned for the rest.
function HollowService.Alert(seconds: number)
	alertUntil = os.clock() + seconds
	alertAt = os.clock()
	for _, hollow in hollows do
		hollow.wanderUntil = 0 -- start the patrol now, from home
		if hollow.state == "Dormant" then
			wake(hollow)
		end
	end
end

function HollowService.EndAlert()
	alertUntil = 0
end

-- Removes the Hollow `model` unless it is mid-attack (winding up or holding someone),
-- in which case it stays and carries on as an ordinary Hollow. True if it was removed.
function HollowService.Dismiss(model: Model): boolean
	for i, hollow in hollows do
		if hollow.model == model then
			if hollow.hold or hollow.state == "Windup" then
				return false
			end
			model:Destroy()
			table.remove(hollows, i)
			return true
		end
	end
	return false
end

-- Freezes every Hollow within `radius` studs; any it was holding drops free. Returns how many.
function HollowService.Stun(position: Vector3, radius: number, seconds: number): number
	local count = 0
	local freed: { [Player]: boolean } = {}
	for _, hollow in hollows do
		if hollow.state ~= "Dormant" and (hollow.root.Position - position).Magnitude <= radius then
			hollow.stunnedUntil = os.clock() + seconds
			hollow.noStalkUntil = hollow.stunnedUntil + Tuning.Stalk.StunExclusion
			hollow.model:SetAttribute("StunnedUntil", serverNow() + seconds)
			if hollow.hold then
				-- two holds on one victim let go together: only the first throws them clear
				local victim = hollow.hold.victim
				release(hollow, if freed[victim] then "Stunned" else "Flash")
				freed[victim] = true
			end
			count += 1
		end
	end
	return count
end

-- The train is leaving: every Hollow drops what it holds (one last chance to run for it).
function HollowService.LetGo()
	for _, hollow in hollows do
		if hollow.hold then
			closeDowned(hollow.hold, "Departure")
			release(hollow, "Timeout")
		end
	end
end

-- Studio: a Hollow of `kind` appears in front of `player` and seizes them at once.
-- Whether the Ember Watcher comes to this stop (his late return was rolled for it): LootService drops more
-- Flashbulbs then.
function HollowService.BruteDue(): boolean
	return bruteStop
end

function HollowService.DevGrab(player: Player, kind: string?): boolean
	local root = characterRoot(player)
	if params == nil or root == nil or StationService.Plan() == nil then
		return false
	end
	local chosen = if kind and (Tuning.HollowKinds :: any)[kind] then kind else pickKind()
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	local ground = root.Position.Y - 3
	local position = Vector3.new(root.Position.X, ground + HollowBuilder.rootHeight(chosen), root.Position.Z)
		+ look * 4
	local hollow = add(CFrame.lookAt(position, position - look), chosen, "Hunt", nil)
	hollow.root.Anchored = false
	graceUntil[player] = nil
	hollow.target = player
	return seize(hollow, player)
end

-- Studio: an ordinary (not wandering) Hollow of `kind` on the ground `distance` studs from `player`
-- (ahead if there is ground there, else to a side or behind), prowling, so stalks and the first-strike guard can be checked at a known range.
function HollowService.DevSpawnAt(player: Player, kind: string?, distance: number): boolean
	local root = characterRoot(player)
	if params == nil or root == nil or StationService.Plan() == nil then
		return false
	end
	local chosen = if kind and (Tuning.HollowKinds :: any)[kind] then kind else pickKind()
	local look = flat(root.CFrame.LookVector)
	local forward = if look.Magnitude > 0.1 then look.Unit else Vector3.zAxis
	local right = forward:Cross(Vector3.yAxis)
	local ground: RaycastResult? = nil
	for _, side in { forward, right, -right, -forward } do
		local guess = root.Position + side * distance
		local hit = Workspace:Raycast(guess + Vector3.yAxis * 12, -Vector3.yAxis * 40, sightParams)
		if hit and hit.Normal.Y > 0.6 and math.abs(hit.Position.Y - root.Position.Y) < 8 then
			ground = hit
			break
		end
	end
	if ground == nil then
		return false
	end
	local at = ground.Position + Vector3.yAxis * HollowBuilder.rootHeight(chosen)
	local hollow =
		add(CFrame.lookAt(at, Vector3.new(root.Position.X, at.Y, root.Position.Z)), chosen, "Prowl", nil)
	hollow.root.Anchored = false
	hollow.model:SetAttribute("DevSpawn", true)
	return true
end

-- A first run's stop 3 (Design step 5): one Stalker that wanders and stalks, and only goes for a player
-- Stop3.AwayStuds or more from the train.
function HollowService.SpawnStalkingWanderer(plan: LayoutGen.Plan)
	for _, lane in plan.spawnLanes do
		local ok, model = HollowService.TrySpawn(lane, plan.depth / 2, T.Stop3.Kind, true)
		if ok and model then
			model:SetAttribute("StalkWanderer", true)
			model:SetAttribute("AwayStuds", T.Stop3.AwayStuds)
			return
		end
	end
end

-- Whether light keeps Hollows off `position` (a lit building, a tutorial SafeLight).
function HollowService.IsLit(position: Vector3): boolean
	return isLit(position)
end

-- True while a Hollow has `player` in its hands.
function HollowService.IsHeld(player: Player): boolean
	return holderOf(player) ~= nil
end

-- Wakes every sleeper within `radius` of a point (a slammed door, a forced lock).
function HollowService.Disturb(position: Vector3, radius: number)
	for _, hollow in hollows do
		if hollow.state == "Dormant" and (hollow.root.Position - position).Magnitude <= radius then
			wake(hollow)
		end
	end
end

function HollowService.Clear()
	for _, hollow in hollows do
		release(hollow, "Gone")
		hollow.model:Destroy()
	end
	table.clear(hollows)
	bruteDue = false
	table.clear(graceUntil)
	table.clear(budgetAt)
	table.clear(offTrainAt)
	alertUntil = 0
	params = nil
	wandererPending = false
	lightScale = 0
	scripted = { pending = false, hollow = nil }
	sightingPending = false
	if Registry.TrainService then
		Registry.TrainService.SetSafeGlow(false)
	end
end

return HollowService

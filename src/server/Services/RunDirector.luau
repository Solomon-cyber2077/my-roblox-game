--!strict
--[[
	Owns the run clock and is the only writer of run.phase.
	Rules come from Logic/RunRules; this module performs the side effects of
	entering and leaving each phase and publishes the timestamps clients count
	down from. Each Heartbeat: global guards first, then timer expiry.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Difficulty = require(Shared.Config.Difficulty)
local ExperimentsConfig = require(Shared.Config.Experiments)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local DifficultyModel = require(Shared.Logic.DifficultyModel)
local Experiments = require(Shared.Logic.Experiments)
local LayoutGen = require(Shared.Logic.LayoutGen)
local Woven = require(Shared.Logic.Woven)
local Ledger = require(Shared.Logic.Ledger)
local Mystery = require(Shared.Logic.Mystery)
local RouteGen = require(Shared.Logic.RouteGen)
local Routes = require(Shared.Logic.Routes)
local RunLog = require(Shared.Logic.RunLog)
local RunRules = require(Shared.Logic.RunRules)
local DepartureBell = require(Shared.Logic.DepartureBell)
local Format = require(Shared.Util.Format)
local Rng = require(Shared.Util.Rng)
local Safe = require(Shared.Util.Safe)
local CashOut = require(Shared.Logic.CashOut)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

local NetService = require(script.Parent.NetService)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)

type Phase = Types.Phase

local RunDirector = {
	PhaseChanged = Signal.new() :: Signal.Signal<string, string>,
}

type RunState = {
	phase: Phase,
	startedAt: number,
	endsAt: number?,
	runId: string,
	seed: number,
	nextStop: number,
	stationsCleared: number,
	runTier: number,
	cashOut: Types.CashOutOffer?, -- the stop-five cash-out while the junction after it runs
	cashOutStop: number?, -- the stop of the last cash-out taken this run (first-run ones are stop 1)
	intro: boolean, -- the first visit's one-stop tutorial ride (Tuning.Run.Intro)
	cashedOut: { [string]: string }, -- user id -> display name of everyone who cashed out this run
	lastArchetype: string?,
	chosen: Types.RouteOption?,
	cruiseSeconds: number,
	params: Types.HazardParams?,
	info: Types.StationInfo?,
	plan: LayoutGen.Plan?,
	-- the next stop's plan, made when the ride to it starts so its station is built during the ride
	ahead: { seed: number, archetype: string, lootMul: number, plan: LayoutGen.Plan }?,
	outcome: Types.Outcome?,
	lineEnd: boolean, -- the route's last stop is departing: the run ends a Victory
	departed: boolean, -- false only during the Last Call grace, while the station is still docked
	chaseStart: number?,
	chaseEnd: number?,
	resolutionEndsAt: number?,
	mystery: Mystery.History, -- junctions since the last mystery ticket
	sealed: boolean, -- this leg's destination is a mystery not yet revealed
	forceMystery: boolean, -- Dev `mystery`: the next ballot has one
	forceArchetype: string?, -- Dev `station <id>`: every option on the next ballot is this archetype
	pending: Types.LogEntry?, -- this stop's run.log entry, appended when the stop resolves
	mark: Types.StopHaul, -- the run's loot and downs when the previous stop resolved
	tutorial: number, -- the crew's tutorial tier for this run (Services/TutorialService), 0 past it
	quickStart: boolean, -- the hurried opening: a crew with someone who has never seen a stop
	route: Routes.Route, -- the run's line (Logic/Routes), fixed at Boarding
	stopCount: number, -- its stops (run.stopCount)
	arms: { [string]: string }, -- this run's experiment arms by id (Logic/Experiments), absent when off
	forcedArms: { [string]: string }, -- Dev `experiment`: arms the next runs use
	-- the Emergency Village after a breakdown: the trip it interrupted, to resume after it
	village: { resume: number, params: Types.HazardParams, partsAt: number?, needed: number }?,
}

local state: RunState = {
	phase = "Lobby",
	startedAt = 0,
	endsAt = nil,
	runId = "",
	seed = 0,
	nextStop = 1,
	stationsCleared = 0,
	runTier = 1,
	cashOut = nil,
	intro = false,
	cashedOut = {},
	lastArchetype = nil,
	chosen = nil,
	cruiseSeconds = 30,
	params = nil,
	info = nil,
	plan = nil,
	outcome = nil,
	lineEnd = false,
	departed = true,
	chaseStart = nil,
	chaseEnd = nil,
	resolutionEndsAt = nil,
	mystery = Mystery.newHistory(),
	sealed = false,
	forceMystery = false,
	forceArchetype = nil,
	pending = nil,
	mark = { coal = 0, parts = 0, relics = 0, downs = 0 },
	tutorial = 0,
	quickStart = false,
	route = "Long",
	stopCount = Tuning.Run.Routes.Long,
	arms = {},
	forcedArms = {},
	village = nil,
}

local rng = Random.new()

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function publish()
	StateService.Set({ "run", "phase" }, state.phase)
	StateService.Set({ "run", "phaseStartedAt" }, state.startedAt)
	StateService.Set({ "run", "phaseEndsAt" }, state.endsAt)
	StateService.Set({ "run", "runId" }, state.runId)
	StateService.Set({ "run", "seed" }, state.seed)
	StateService.Set({ "run", "nextStop" }, state.nextStop)
	StateService.Set({ "run", "stationsCleared" }, state.stationsCleared)
	StateService.Set({ "run", "stopCount" }, state.stopCount)
	StateService.Set({ "run", "outcome" }, state.outcome)
end

local function context(): RunRules.Context
	return {
		nextStop = state.nextStop,
		stopCount = state.stopCount,
		readyCount = Registry.LobbyService.ReadyCount(),
		lobbyCount = Registry.LobbyService.LobbyCount(),
		crewAlive = Registry.CrewService.AliveCount(),
		integrity = Registry.TrainService.Integrity(),
		playerCount = #Players:GetPlayers(),
		cruiseSeconds = state.cruiseSeconds,
		dwellSeconds = if state.params then state.params.dwell else 60,
		-- the Steam Whistle's hold rides on the grace; the phase covers both
		chaseSeconds = if state.params then state.params.chaseWindow + state.params.whistleHold else 6,
		holdCountdown = Registry.LobbyService.HoldCountdown(),
		firstJunction = state.quickStart and state.nextStop == 1,
		intro = state.intro,
	}
end

-- The run's loot banked and crew downed so far; a stop's haul is the change since the last stop.
local function counters(): Types.StopHaul
	local stats = StateService.Get({ "stats" }) :: Types.RunStats?
	return {
		coal = if stats then stats.coalDelivered else 0,
		parts = if stats then stats.partsDelivered else 0,
		relics = if stats then stats.relics else 0,
		downs = Registry.CrewService.Downs(),
		relicIds = if stats and stats.relicIds then table.clone(stats.relicIds) else nil,
		valuableIds = if stats and stats.valuableIds then table.clone(stats.valuableIds) else nil,
	}
end

-- The stop has resolved: its entry joins run.log (Logic/RunLog).
local function logStop(outcome: Types.StopOutcome, closeCalls: { string }?)
	local current = counters()
	local haul = RunLog.haul(state.mark, current)
	state.mark = current
	local pending = state.pending
	if pending == nil then
		return
	end
	if state.info then
		pending.bell = state.info.bell
	end
	state.pending = nil
	local log = StateService.Get({ "run", "log" }) :: { Types.LogEntry }?
	StateService.Set({ "run", "log" }, RunLog.append(log, RunLog.resolve(pending, outcome, closeCalls, haul)))
end

local function cleanupRun()
	Registry.HazardDirector.Stop()
	Registry.HollowService.Clear()
	Registry.StationService.Clear()
	Registry.RouteService.Clear()
	Registry.TrainService.ClearBreaches()
	Registry.TrainService.SetDoors(false)
	Registry.CrewService.EndRun()
	state.info, state.plan, state.params, state.chosen = nil, nil, nil, nil
	state.ahead = nil
	Registry.StationService.DiscardPrepared()
	state.village = nil
	state.cashOut = nil
	StateService.Set({ "run", "cashOut" }, nil)
	state.cashOutStop = nil
	StateService.Set({ "run", "cashOutStop" }, nil)
	state.intro = false
	StateService.Set({ "run", "intro" }, nil)
	state.cashedOut = {}
	StateService.Set({ "run", "cashedOut" }, nil)
	StateService.Set({ "run", "station" }, nil)
	StateService.Set({ "run", "destination" }, nil)
end

-- Each eligible player's first exposure to `def`'s arm this run is stored and logged once.
local function exposeArm(def: ExperimentsConfig.Def, eligible: { Player })
	local arm = state.arms[def.id]
	if arm == nil then
		return
	end
	for _, player in eligible do
		Registry.TelemetryService.CohortAssigned(player, def, arm)
	end
end

-- Boarding: the run's line (Logic/Routes) and its experiment arms (Logic/Experiments). A crew with a
-- new Hand rides a fixed length (E1's arm while E1 runs, else Short); otherwise the hall's vote.
local function chooseRoute(crew: { Player })
	local newHands = Registry.TutorialService.NewHands(crew)
	local e1, e2 = ExperimentsConfig.E1, ExperimentsConfig.E2
	table.clear(state.arms)
	state.arms[e1.id] = Experiments.pick(state.seed, e1, #newHands > 0, state.forcedArms[e1.id]) :: any
	local firstRun = state.tutorial == 1
	state.arms[e2.id] = Experiments.pick(state.seed, e2, firstRun, state.forcedArms[e2.id]) :: any
	local short, long = Registry.LobbyService.LineVotes(crew)
	local forced = state.forcedArms[e1.id] ~= nil
	-- a mostly brand-new crew rides the 3-stop First Line (Config/Endings.FirstLine, off by default)
	local firstLine = Routes.firstLine(Registry.TutorialService.BrandNewCount(crew), #crew)
	state.route = Routes.decide(#newHands > 0 or forced, state.arms[e1.id], short, long, firstLine)
	state.stopCount = Routes.length(state.route)
	if state.intro then
		state.route, state.stopCount = "Short", Tuning.Run.Intro.Stops
	end
	StateService.Set({ "run", "stopCount" }, state.stopCount)
	exposeArm(e1, newHands)
end

-- Phase entry ---------------------------------------------------------------------------

local Enter: { [string]: (previous: Phase, outcome: Types.Outcome?) -> () } = {}
local Exit: { [string]: (nextPhase: Phase) -> () } = {}

Enter.Lobby = function(previous)
	if RunRules.isRunPhase(previous) or previous == "RunEnd" then
		cleanupRun()
	end
	state.outcome = nil
	Registry.LobbyService.ResetReady()
	Registry.LobbyService.ApplyAgain() -- AGAIN pressed on the run card: ready again now
	Registry.CosmeticService.RefreshLivery()
end

Enter.Boarding = function()
	state.runId = HttpService:GenerateGUID(false)
	state.seed = rng:NextInteger(1, 2147483646)
	state.nextStop = 1
	state.lineEnd = false
	state.stationsCleared = 0
	state.lastArchetype = nil
	state.outcome = nil
	state.cashedOut = {}
	StateService.Set({ "run", "cashedOut" }, nil)
	state.mystery = Mystery.newHistory()
	state.sealed = false
	state.pending = nil
	state.mark = { coal = 0, parts = 0, relics = 0, downs = 0 }
	StateService.Set({ "run", "log" }, {})
	StateService.Set({ "stats" }, { coalDelivered = 0, partsDelivered = 0, relics = 0, stationsCleared = 0 })
	local crew = Registry.LobbyService.TakeCrew()
	state.runTier = Registry.LobbyService.TierFor(crew)
	StateService.Set({ "run", "tier" }, state.runTier)
	Registry.TrainService.ResetForRun()
	Registry.TrainService.SetDoors(false)
	Registry.CrewService.BeginRun(crew)
	-- the tutorial ride always goes at the first run's pace, a replay from the tea room included
	state.tutorial = if state.intro then 1 else Registry.TutorialService.CrewTier(crew)
	-- the hurried opening (short vote, short first leg, capped first stop) gets someone who has not seen a stop
	-- to one fast; a newcomer back from the tutorial ride has, and keeps the full vote and stop
	state.quickStart = state.tutorial == 1 and (state.intro or Registry.TutorialService.AnyFirstEver(crew))
	StateService.Set({ "run", "tutorial" }, state.tutorial)
	if not state.intro then
		Registry.TutorialService.AnnouncePace(crew, state.tutorial)
	end
	chooseRoute(crew)
	Registry.CosmeticService.RefreshLivery()
	Registry.LobbyService.ResetReady()
end

-- The ballot, with a sealed mystery ticket when Logic/Mystery says so. Its real station comes from a
-- seed only the server holds and is handed to RouteService alone; state sees the stand-in.
local function openBallot()
	local leg, stops = state.nextStop, state.stopCount
	-- a first run's first leg is short (Design step 10: its cruise within 25 s)
	local firstLegKm = if state.quickStart then Tuning.Run.FirstLegKm else nil
	local options = RouteGen.options(state.seed, leg, stops, state.lastArchetype, firstLegKm)
	if state.intro then
		-- the tutorial ride's route is set: one ticket to its own small stop, no sealed mystery
		options = { options[1] }
		options[1].archetype = "Tutorial"
		state.forceMystery = false
	end
	local forced = state.forceArchetype
	if forced and leg <= stops then
		for _, option in options do
			option.archetype = forced
		end
	end
	state.forceArchetype = nil
	local roll = Rng.new(Rng.derive(state.seed, "mystery", leg)):next()
	local offered = not state.intro
		and (state.forceMystery and leg <= stops or Mystery.offers(state.mystery, leg, stops, roll))
	local sealed: { [number]: Types.RouteOption } = {}
	local real = if offered
		then Mystery.pick(rng:NextInteger(1, 2147483646), leg, stops, state.lastArchetype, options)
		else nil
	if real then
		local index = Mystery.place(options)
		options[index] = Mystery.redact(real)
		sealed[index] = real
	end
	state.forceMystery = false
	state.mystery = Mystery.record(state.mystery, real ~= nil)
	Registry.RouteService.Open(options, sealed)
end

-- What a stop on `option` would be: its hazards (a sealed ticket's haul included) and its level.
local function stopParams(option: Types.RouteOption, sealed: boolean): (Types.HazardParams, number, number)
	-- the Long Line stop this stop's difficulty reads (Logic/Routes: Short stop k reads m(k))
	local level = Routes.level(state.route, state.nextStop)
	local d = DifficultyModel.forStop(level, Tuning.Run.StationCount, option.tier, state.runTier)
	local params = DifficultyModel.params(
		d,
		Stations.List[option.archetype],
		Registry.CrewService.AliveCount(),
		Registry.TrainService.Get().upgrades,
		state.nextStop
	)
	if sealed then
		params.lootMul = Mystery.lootMul(params.lootMul)
	end
	return params, d, level
end

-- The layout of the stop ahead on `option`; the one already made, when nothing about it changed.
local function planAhead(option: Types.RouteOption, lootMul: number): LayoutGen.Plan
	local seed = Rng.derive(state.seed, "station", state.nextStop)
	-- the woven twin at the half of the stops it replaces (Config/Woven, off by default)
	local layoutId = Woven.pick(state.seed, state.nextStop, option.archetype)
	local ahead = state.ahead
	if ahead and ahead.seed == seed and ahead.archetype == layoutId and ahead.lootMul == lootMul then
		return ahead.plan
	end
	local plan = LayoutGen.generate(layoutId, seed, lootMul)
	state.ahead = { seed = seed, archetype = layoutId, lootMul = lootMul, plan = plan }
	return plan
end

-- While the crew votes, the server builds the stop that leads (StationService.Foresee), so the ride
-- after it need not wait for the building. A few changes of mind are followed, then the ride does it.
local function foresee()
	local runId, stop = state.runId, state.nextStop
	local built: LayoutGen.Plan? = nil
	local tries = 0
	task.wait(Tuning.Run.ForeseeAfterSeconds)
	while
		state.phase == "Junction"
		and state.runId == runId
		and state.nextStop == stop
		and tries < Tuning.Run.ForeseeTries
	do
		local option, sealed = Registry.RouteService.Leading()
		if option then
			local plan = planAhead(option, stopParams(option, sealed).lootMul)
			if plan ~= built then
				built = plan
				tries += 1
				local seed = Rng.derive(state.seed, "station", stop)
				Registry.StationService.Foresee(plan, Stations.List[option.archetype].name, seed)
			end
		end
		task.wait(0.5)
	end
end

Enter.Junction = function()
	openBallot()
	if not state.intro and state.nextStop <= state.stopCount then
		task.spawn(foresee)
	end
	-- the stop-five cash-out: offered to each living crew member aboard as the stop departed
	local departed = state.nextStop - 1
	local firstRun = CashOut.firstRunOffered(state.stopCount, departed)
	if firstRun or CashOut.offered(state.stopCount, departed) then
		local ids: { number } = {}
		for _, player in Registry.CrewService.AlivePlayers() do
			local profile = if firstRun then Registry.DataService.GetProfile(player) else nil
			local eligible = not firstRun or (profile ~= nil and (profile.stats.runs or 0) == 0)
			if eligible and Registry.CrewService.IsAboard(player) then
				table.insert(ids, player.UserId)
				Registry.TelemetryService.Feature(player, "cashout", "offered")
			end
		end
		local seconds = RunRules.duration("Junction", context()) or Tuning.Run.JunctionSeconds
		if #ids > 0 then
			state.cashOut = CashOut.open(departed, ids, now() + seconds)
			StateService.Set({ "run", "cashOut" }, state.cashOut)
		end
	end
end

Exit.Junction = function()
	-- no answer by the end of the junction means ride on
	state.cashOut = nil
	StateService.Set({ "run", "cashOut" }, nil)
end

Enter.Cruise = function()
	local village = state.village
	if village then
		-- back on the line after the Emergency Village: the same trip, the time it had left
		state.village = nil
		state.params = village.params
		state.cruiseSeconds = village.resume
		return
	end
	local index, ticket, option = Registry.RouteService.Close()
	local arch = Stations.List[option.archetype]
	state.sealed = Mystery.isSealed(ticket)
	local params, d, level = stopParams(option, state.sealed)
	local train = Registry.TrainService.Get()
	state.chosen = option
	state.lastArchetype = option.archetype
	state.params = params
	params.stop = state.nextStop
	params.level = level
	params.tutorial = state.tutorial
	if state.quickStart and state.nextStop == 1 then
		params.dwell = math.min(params.dwell, Tuning.Run.FirstStopMaxDwell)
	end
	local sightingArm = state.arms[ExperimentsConfig.E2.id]
	params.sighting = if sightingArm then sightingArm == "Sighting" else nil
	state.cruiseSeconds = if state.intro and state.nextStop == 1
		then Tuning.Run.Intro.CruiseSeconds or DifficultyModel.cruiseSeconds(option.distanceKm)
		else DifficultyModel.cruiseSeconds(option.distanceKm)
	do
		-- the stop is known now: build its station during the ride, so arriving only slides it in
		-- (or send the one built while they voted)
		local seed = Rng.derive(state.seed, "station", state.nextStop)
		Registry.StationService.Prepare(planAhead(option, params.lootMul), arch.name, seed)
	end
	local scripted = state.intro and state.nextStop == 1 -- the tutorial ride: one leak, in the newcomer's car
	Registry.TrainService.BeginLeg(option.distanceKm, state.cruiseSeconds, level, d, state.tutorial, scripted)
	local coalCost = Ledger.legCoalCost(train, option.distanceKm)
	local destination: Types.Destination = if state.sealed
		then Mystery.sealed(option.distanceKm, coalCost, option.archetype)
		else {
			archetype = option.archetype,
			name = arch.name,
			tier = option.tier,
			distanceKm = option.distanceKm,
			difficulty = d,
			coalCost = coalCost,
		}
	StateService.Set({ "run", "destination" }, destination)
	local ballot =
		StateService.Get({ "run", "route" }) :: { options: { Types.RouteOption }, votes: { [string]: number }? }?
	state.pending = RunLog.entry({
		stop = state.nextStop,
		ticket = ticket,
		name = arch.name,
		difficulty = d,
		coalBurned = coalCost,
		votes = ballot and ballot.votes,
		optionCount = if ballot then #ballot.options else index,
		chosen = index,
	})
end

-- The Emergency Village: built and braked in like a stop, but not one of them (no leg ends, no
-- log entry, the destination stays the trip's).
local function arriveAtVillage()
	local params = state.params :: Types.HazardParams
	local arch = Stations.List.EmergencyVillage
	local layoutSeed = Rng.derive(state.seed, "village", state.nextStop)
	local plan = LayoutGen.generate(arch.id, layoutSeed, params.lootMul)
	local startedAt = now() + Tuning.Run.ArrivalSeconds
	local info: Types.StationInfo = {
		archetype = arch.id,
		name = arch.name,
		tier = 1,
		difficulty = params.difficulty,
		dwell = params.dwell,
		lastCall = Tuning.Run.LastCallSeconds,
		length = plan.length,
		depth = plan.depth,
		startedAt = startedAt,
		departAt = startedAt + params.dwell,
		layoutSeed = layoutSeed,
		hazards = params,
		emergency = { needed = (state.village :: any).needed, found = 0 },
	}
	state.info = info
	state.plan = plan
	Registry.StationService.Spawn(plan, info)
	if state.phase ~= "Arrival" or state.info ~= info then
		return
	end
	info.startedAt = now() + Tuning.Run.ArrivalSeconds
	info.departAt = info.startedAt + info.dwell
	StateService.Set({ "run", "station" }, info)
end

Enter.Arrival = function()
	if state.village then
		arriveAtVillage()
		return
	end
	local burned = Registry.TrainService.EndLeg()
	-- the ticket records what the leg really burned (less when the crew fired by hand: Logic/Stoking)
	local pending = state.pending
	if burned and pending then
		pending.coalBurned = math.floor(burned * 10 + 0.5) / 10
	end
	local option = state.chosen :: Types.RouteOption
	local params = state.params :: Types.HazardParams
	local arch = Stations.List[option.archetype]
	local layoutSeed = Rng.derive(state.seed, "station", state.nextStop)
	local layoutId = Woven.pick(state.seed, state.nextStop, option.archetype)
	local ahead = state.ahead
	state.ahead = nil
	local same = ahead ~= nil
		and ahead.seed == layoutSeed
		and ahead.archetype == layoutId
		and ahead.lootMul == params.lootMul
	local plan = if same and ahead
		then ahead.plan
		else LayoutGen.generate(layoutId, layoutSeed, params.lootMul)
	local startedAt = now() + Tuning.Run.ArrivalSeconds
	local info: Types.StationInfo = {
		-- the layout built (a woven twin's own id; `base` names the stop it is a twin of)
		archetype = layoutId,
		base = plan.base,
		name = arch.name,
		tier = option.tier,
		difficulty = params.difficulty,
		dwell = params.dwell,
		lastCall = Tuning.Run.LastCallSeconds,
		length = plan.length,
		depth = plan.depth,
		startedAt = startedAt,
		departAt = startedAt + params.dwell,
		layoutSeed = layoutSeed,
		hazards = params,
	}
	state.info = info
	state.plan = plan
	Registry.StationService.Spawn(plan, info, if same then layoutSeed else nil)
	if state.phase ~= "Arrival" or state.info ~= info then
		return
	end
	info.startedAt = now() + Tuning.Run.ArrivalSeconds
	info.departAt = info.startedAt + info.dwell
	StateService.Set({ "run", "station" }, info)
	if state.sealed then
		-- the reveal: the full destination replaces the sealed one (UI/Unseal plays it)
		state.sealed = false
		local destination: Types.Destination = {
			archetype = option.archetype,
			name = arch.name,
			tier = option.tier,
			distanceKm = option.distanceKm,
			difficulty = params.difficulty,
			coalCost = (StateService.Get({ "run", "destination", "coalCost" }) :: number?) or 0,
			mystery = true,
			sealed = false,
		}
		StateService.Set({ "run", "destination" }, destination)
		if state.pending then
			state.pending =
				RunLog.reveal(state.pending, option.archetype, arch.name, option.tier, params.difficulty)
		end
	end
end

Enter.Dwell = function()
	local info = state.info :: Types.StationInfo
	local plan = state.plan :: LayoutGen.Plan
	Registry.StationService.Dock()
	-- The doors open now: re-anchor the station clock to this exact moment.
	info.dwell = math.max(info.dwell, Tuning.Run.MinDwellSeconds)
	info.startedAt = now()
	info.departAt = info.startedAt + info.dwell
	info.originalDwell = info.dwell
	info.bell = "none"
	Registry.StationService.SetInfo(info)
	StateService.Set({ "run", "station" }, info)
	Registry.TrainService.SetDoors(true)
	local built = Registry.StationService.Built()
	if built then
		Registry.LootService.Activate(built, plan)
		Registry.BuildingService.Activate(built, plan)
	end
	Registry.HazardDirector.Begin(plan, info)
	Registry.CrewService.SpawnPendingJoiners()
	if info.emergency == nil then
		Registry.CrewService.MarkStopReached(state.nextStop)
	end
	if state.nextStop == 1 and info.emergency == nil then
		-- E2's exposure: the players present as stop 1's doors open, in either arm (A.4)
		exposeArm(
			ExperimentsConfig.E2,
			Registry.TutorialService.FirstRunPlayers(Registry.CrewService.MemberPlayers())
		)
	end
	local village = state.village
	if village and info.emergency then
		village.partsAt = Registry.TrainService.PartsBroughtIn()
		NetService.FireAll(
			"Notify",
			"Alarm",
			`Emergency stop. Bring {info.emergency.needed} repair parts aboard. The train leaves in {Format.clock(
				info.dwell
			)}.`
		)
		return
	end
end

Enter.LastCall = function()
	-- the big LAST CALL alert and the whistle say it (FxController); no feed line (clutter list A1)
end

-- The actual departure: the end of the Last Call grace (at once when there is none).
local function depart()
	state.departed = true
	local chaseStart = now()
	local chaseEnd = chaseStart + (state.params :: Types.HazardParams).chaseWindow
	state.chaseStart = chaseStart
	state.chaseEnd = chaseEnd
	state.endsAt = chaseEnd
	state.resolutionEndsAt = chaseEnd + Tuning.Grasp.ResolutionBuffer
	StateService.Set({ "run", "phaseEndsAt" }, state.endsAt)
	local params = state.params :: Types.HazardParams
	Registry.HazardDirector.Freeze()
	Registry.HollowService.LetGo()
	Registry.StationService.BeginDeparture(params.departureAccel)
end

-- T-0: the whistle blows. The station stays docked through the grace, then departs (tick).
Enter.Departure = function()
	state.chaseStart = nil
	state.chaseEnd = nil
	state.resolutionEndsAt = nil
	Registry.CrewService.MarkLastCall()
	local info = state.info
	local grace = RunRules.graceSeconds() + (if state.params then state.params.whistleHold else 0)
	if info and grace > 0 then
		state.departed = false
		info.lastCallEndsAt = now() + grace
		Registry.StationService.SetInfo(info)
		StateService.Set({ "run", "station" }, info)
	else
		depart()
	end
end

Exit.Departure = function(nextPhase)
	state.departed = true
	local village = state.village
	if village then
		-- left behind at the village is left behind; the stop does not count and logs nothing
		Registry.CrewService.ResolveDeparture()
		local found = RunDirector.VillageFound()
		local ok = found >= village.needed
		if ok then
			Registry.TrainService.SpendParts(village.needed)
			Registry.TrainService.SetIntegrity(Difficulty.Breakdown.VillageRestore)
		else
			local hull = math.floor(Registry.TrainService.Get().integrity + 0.5)
			NetService.FireAll(
				"Notify",
				"Alarm",
				`Hull not repaired: {found} of {village.needed} parts brought aboard. She's still at {hull}%.`
			)
		end
		Registry.BreakdownService.VillageDone(found, village.needed)
	elseif nextPhase == "Junction" or state.lineEnd then
		local closeCalls = Registry.CrewService.ResolveDeparture()
		-- the last of the crew left behind: the run ends at this stop, not the next, and it does
		-- not count as cleared
		local cleared = Registry.CrewService.AliveCount() > 0
		logStop(if cleared then "Cleared" else "Wiped", closeCalls)
		-- the stop's rewards are banked now, so leaving later keeps them (Logic/StopBank)
		Safe.call(
			"RunDirector.bankStop",
			Registry.ProgressionService.BankStop,
			state.runId,
			state.nextStop,
			Registry.CrewService.Tallies()
		)
		if cleared then
			state.stationsCleared += 1
		end
		if state.lineEnd then
			-- the route's last stop: whoever is still aboard rode the line to its end
			Registry.CrewService.MarkLineEnd()
		else
			state.nextStop += 1
		end
		StateService.Update({ "stats" }, function(stats)
			local s = stats or { coalDelivered = 0, partsDelivered = 0, relics = 0, stationsCleared = 0 }
			s.stationsCleared = state.stationsCleared
			return s
		end)
	end
	Registry.TrainService.SetDoors(false)
	Registry.HazardDirector.Stop()
	Registry.StationService.ReleaseAfter(Tuning.Motion.DepartureLingerSeconds)
end

Enter.RunEnd = function(previous, outcome)
	-- the last stop departed with someone aboard is a Victory; the strongbox settles in PayRun
	local finished = previous == "Departure" and state.lineEnd and Registry.CrewService.AliveCount() > 0
	state.lineEnd = false
	state.outcome = outcome or (if finished then "Victory" else "Wiped")
	Registry.HazardDirector.Stop()
	Registry.HollowService.Clear()
	local finalOutcome = state.outcome :: Types.Outcome
	-- the run card's AGAIN/DEPOT: every present member of this run, alive or not
	Registry.LobbyService.OpenCard(Registry.CrewService.MemberPlayers(), finalOutcome)
	if finalOutcome == "Derailed" then
		Registry.CrewService.MarkWrecked()
	end
	logStop(finalOutcome :: any, nil) -- Outcome is a subset of StopOutcome
	Registry.ProgressionService.PayRun(
		finalOutcome,
		Registry.CrewService.Tallies(),
		state.stationsCleared,
		state.runTier,
		state.route,
		state.runId
	)
end

-- Transitions --------------------------------------------------------------------------------

local function transition(nextPhase: any, outcome: any)
	local previous = state.phase
	local exitFn = Exit[previous]
	if exitFn then
		Safe.call(`RunDirector.exit {previous}`, exitFn, nextPhase)
	end
	state.phase = nextPhase
	state.endsAt = nil -- the previous deadline must not fire again while a station is staging
	state.startedAt = now()
	state.resolutionEndsAt = nil
	local enterFn = Enter[nextPhase]
	if enterFn then
		Safe.call(`RunDirector.enter {nextPhase}`, enterFn, previous, outcome)
	end
	if state.phase ~= nextPhase then
		return
	end
	if nextPhase == "Arrival" then
		state.startedAt = now()
	end
	local duration = RunRules.duration(nextPhase, context())
	state.endsAt = if duration then state.startedAt + duration else nil
	if nextPhase == "Departure" and state.chaseEnd then
		state.endsAt = state.chaseEnd
	end
	if nextPhase == "LastCall" and state.info then
		-- Anchor to the published departure so the clock and the phase can never disagree.
		state.endsAt = state.info.departAt
	end
	publish()
	RunDirector.PhaseChanged:Fire(nextPhase, previous)
end

local function tick()
	local ctx = context()
	local guardPhase, outcome = RunRules.guard(state.phase, ctx)
	if guardPhase and guardPhase ~= state.phase then
		transition(guardPhase, outcome)
		return
	end
	if state.phase == "Departure" and not state.departed then
		local info = state.info
		if RunRules.hasDeparted(info and info.lastCallEndsAt, now()) then
			Safe.call("RunDirector.depart", depart)
		end
	end
	local deadline = if state.phase == "Departure"
		then state.resolutionEndsAt or state.endsAt
		else state.endsAt
	if deadline and now() >= deadline then
		if state.phase == "Arrival" and Registry.StationService.IsApproaching() then
			return
		end
		local nextPhase = RunRules.next(state.phase, ctx)
		if state.phase == "Departure" and state.village then
			nextPhase = "Cruise" -- the Emergency Village: back on the interrupted trip
		end
		if state.phase == "Departure" and nextPhase == "RunEnd" then
			state.lineEnd = true -- Exit.Departure resolves the last stop, Enter.RunEnd pays it out
		end
		transition(nextPhase, nil)
	end
end

function RunDirector.Init() end

function RunDirector.Start()
	state.startedAt = now()
	publish()
	RunService.Heartbeat:Connect(function()
		Safe.call("RunDirector.tick", tick)
	end)
	-- A Workshop upgrade bought after this stop's params were made works at once
	-- (Logic/DifficultyModel.refit). Each params table is refitted once, however many hold it.
	Registry.TrainService.UpgradeBought:Connect(function(upgradeId: string)
		Safe.call("RunDirector.refit", function()
			local done: { [Types.HazardParams]: boolean } = {}
			local function refit(params: Types.HazardParams?)
				if params and not done[params] then
					done[params] = true
					DifficultyModel.refit(params, upgradeId, 1)
				end
			end
			refit(state.params)
			refit(if state.village then state.village.params else nil)
			Registry.HazardDirector.Refit(refit)
			publish()
		end)
	end)
end

-- Pushes the current phase's end back by `seconds` (a broken-down train: BreakdownService).
function RunDirector.ExtendPhase(seconds: number)
	if state.endsAt and seconds > 0 then
		state.endsAt += seconds
		StateService.Set({ "run", "phaseEndsAt" }, state.endsAt)
	end
end

function RunDirector.ShortenStop(_player: Player): (boolean, string?)
	local info = state.info
	if state.phase ~= "Dwell" or info == nil or state.village ~= nil then
		return false, "not_dwell"
	end
	local original = info.originalDwell or info.dwell
	local alive = Registry.CrewService.AlivePlayers()
	local aboard = 0
	for _, member in alive do
		if Registry.CrewService.IsAboard(member) then
			aboard += 1
		end
	end
	local branch: DepartureBell.Branch? =
		DepartureBell.branch(aboard, #alive, now() - info.startedAt, original)
	if branch == nil then
		return false, "ineligible"
	end
	local proposed = DepartureBell.proposed(info.departAt, now(), info.startedAt + Tuning.Run.MinDwellSeconds)
	if proposed == nil then
		return false, "already_shortened"
	end
	info.departAt = proposed
	info.bell = branch
	state.endsAt = proposed - Tuning.Run.LastCallSeconds
	Registry.StationService.SetInfo(info)
	StateService.Set({ "run", "station" }, info)
	StateService.Set({ "run", "phaseEndsAt" }, state.endsAt)
	Registry.HazardDirector.CancelTimedEvents()
	return true, branch
end

function RunDirector.ChaseWindow(): (number?, number?)
	return state.chaseStart, state.chaseEnd
end

-- Ends the run now with `outcome` (the train lost to a second breakdown).
function RunDirector.EndRun(outcome: Types.Outcome)
	if RunRules.isRunPhase(state.phase) then
		transition("RunEnd", outcome)
	end
end

-- Studio developer console: end the current phase on the next tick.
function RunDirector.ForceAdvance()
	if state.phase == "Arrival" and state.endsAt then
		Registry.StationService.Dock()
	end
	if state.endsAt then
		state.endsAt = now()
	end
end

-- Studio developer console: move the station clock forward by `seconds`.
function RunDirector.DevWarp(seconds: number)
	local info = state.info
	if info then
		info.startedAt -= seconds
		info.departAt -= seconds
		if info.lastCallEndsAt then
			info.lastCallEndsAt -= seconds
		end
		Registry.StationService.SetInfo(info)
		StateService.Set({ "run", "station" }, info)
	end
	if state.endsAt then
		state.endsAt -= seconds
		StateService.Set({ "run", "phaseEndsAt" }, state.endsAt)
	end
end

-- Dev `station <id>`: the next ballot offers only that archetype (Studio checks of a stop).
function RunDirector.DevForceArchetype(id: string)
	state.forceArchetype = id
end

--[[
	The Emergency Village (Services/BreakdownService, at the run's first breakdown): the trip is
	interrupted where it is, the village braked in, a stop's phases run (Arrival, Dwell, Last
	Call, Departure) with the village's window as the clock, then the trip resumes with the time
	it had left. Its threat is the stop the train was heading for (difficulty, stop index and the
	tutorial tier). False when it cannot start (not cruising, or already at one).
]]
function RunDirector.BeginVillageStop(): boolean
	local base = state.params
	if state.phase ~= "Cruise" or state.village or base == nil then
		return false
	end
	local C = Difficulty.Breakdown
	local arch = Stations.List.EmergencyVillage
	local train = Registry.TrainService.Get()
	local params = DifficultyModel.params(
		base.difficulty,
		arch,
		Registry.CrewService.AliveCount(),
		train.upgrades,
		state.nextStop
	)
	params.dwell = C.VillageSeconds
	params.stop = state.nextStop
	params.tutorial = state.tutorial
	state.village = {
		resume = math.max((state.endsAt or now()) - now(), 1),
		params = base,
		partsAt = nil,
		needed = C.VillageParts,
	}
	state.params = params
	transition("Arrival", nil)
	return true
end

-- True while the run is at (or braking into, or leaving) the Emergency Village.
function RunDirector.IsVillageStop(): boolean
	return state.village ~= nil
end

-- Repair parts brought aboard since the village's doors opened.
function RunDirector.VillageFound(): number
	local village = state.village
	if village == nil or village.partsAt == nil then
		return 0
	end
	-- parts carried aboard since the halt (owner's phone run, 12-08: parts spent patching the hull here made
	-- the village fail while the crew had brought enough)
	return math.max(Registry.TrainService.PartsBroughtIn() - village.partsAt, 0)
end

-- Studio only (DevService `mystery`): the next ballot carries a mystery ticket; at a junction, now.
function RunDirector.DevForceMystery()
	state.forceMystery = true
	if state.phase == "Junction" then
		openBallot()
	end
end

-- Starts a run at once for `crew`: a departing boarding car (Studio), or a car's reserved server.
function RunDirector.Launch(crew: { Player }): boolean
	if state.phase ~= "Lobby" and state.phase ~= "Countdown" then
		return false
	end
	Registry.LobbyService.SetCrew(crew)
	transition("Boarding", nil)
	return true
end

-- The first visit's tutorial ride (Tuning.Run.Intro) for one new player: a solo run of
-- Intro.Stops stops, started at once in this server. False when a run is already under way.
function RunDirector.LaunchIntro(player: Player): boolean
	if state.phase ~= "Lobby" and state.phase ~= "Countdown" then
		return false
	end
	state.intro = true
	StateService.Set({ "run", "intro" }, true)
	if not RunDirector.Launch({ player }) then
		state.intro = false
		StateService.Set({ "run", "intro" }, nil)
		return false
	end
	return true
end

function RunDirector.IsIntro(): boolean
	return state.intro
end

function RunDirector.Phase(): Phase
	return state.phase
end

function RunDirector.PhaseEndsAt(): number?
	return state.endsAt
end

function RunDirector.NextStop(): number
	return state.nextStop
end

-- The run's stops (Short or Long Line).
function RunDirector.StopCount(): number
	return state.stopCount
end

function RunDirector.Route(): Routes.Route
	return state.route
end

-- Dev `experiment <id> <arm|auto>`: the arm later runs use (nil: back to the hash).
function RunDirector.DevForceArm(id: string, arm: string?)
	state.forcedArms[id] = arm :: any -- nil clears it
end

function RunDirector.RunTier(): number
	return state.runTier
end

function RunDirector.RunId(): string
	return state.runId
end

-- The stop the open (or last taken) cash-out belongs to: Tuning.Run.CashOutStop unless a first-run one.
function RunDirector.CashOutStop(): number
	return if state.cashOut then state.cashOut.stop else (state.cashOutStop or Tuning.Run.CashOutStop)
end

-- The stop-five cash-out: nil when `player` may take it now (and it is recorded), else why not.
function RunDirector.ClaimCashOut(player: Player, aboard: boolean): string?
	local offer = state.cashOut
	local why = CashOut.check(offer, player.UserId, aboard, now())
	if why == nil and offer then
		CashOut.take(offer, player.UserId)
		state.cashOutStop = offer.stop
		StateService.Set({ "run", "cashOut" }, offer)
		StateService.Set({ "run", "cashOutStop" }, offer.stop)
		-- kept to the run's end: the run ticket tells them apart from the crew who were lost
		state.cashedOut[tostring(player.UserId)] = player.DisplayName
		StateService.Set({ "run", "cashedOut" }, table.clone(state.cashedOut))
	end
	return why
end

-- The crew's tutorial tier this run was played at (fixed at Boarding), 0 past the tutorial.
function RunDirector.TutorialTier(): number
	return state.tutorial
end

function RunDirector.StationsCleared(): number
	return state.stationsCleared
end

return RunDirector

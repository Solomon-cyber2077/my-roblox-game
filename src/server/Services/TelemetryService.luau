--!strict
--[[
	Telemetry (docs/FINAL-DESIGN.md Design step 0, A.4). The only caller of AnalyticsService.

	  Event(player, name, value, fields)                 a custom event (Config/Telemetry Events)
	  Funnel(player, funnel, sessionId, step, name, fields)
	                                                     onboarding through LogOnboardingFunnelStepEvent
	                                                     (no session id); other funnels through
	                                                     LogFunnelStepEvent with a server-made id
	  Brass(player, flow, amount, balance, sku)          Brass sources and sinks, LogEconomyEvent

	Every call is checked against the frozen vocabularies (Logic/Telemetry) and attributed to a
	connected Player. Crew events go once per run or stop to the first connected run member; player
	events once per player occurrence; identity (run, stop, player) only dedupes, never fills a field.
	The run is watched through RunDirector.PhaseChanged, state and a few hooks (CrewService,
	HollowService, ProgressionService, ShopService); bell, grasp, tell and AGAIN events come with
	Design steps 2, 4 and 5.

	Every call is also kept in the durable playtest sink (Logic/TelemetrySink): buffered per player,
	flushed to a DataStore every SinkFlushSeconds, on leaving and at shutdown, never in the way of the
	AnalyticsService call. Dev `telemetry dump [serverId]` reads it back as CSV. In Studio each call
	prints one diagnostic line; that output does not prove the event reached the dashboard.
]]

local AnalyticsService = game:GetService("AnalyticsService")
local BadgeService = game:GetService("BadgeService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ScriptContext = game:GetService("ScriptContext")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config.Telemetry)
local Cosmetics = require(Shared.Config.Cosmetics)
local SettingsConfig = require(Shared.Config.Settings)
local Tuning = require(Shared.Config.Tuning)
local Experiments = require(Shared.Logic.Experiments)
local Retry = require(Shared.Logic.Retry)
local Telemetry = require(Shared.Logic.Telemetry)
local TelemetrySink = require(Shared.Logic.TelemetrySink)
local Signals = require(Shared.Logic.Signals)
local Trail = require(Shared.Logic.Trail)
local Woven = require(Shared.Logic.Woven)
local Safe = require(Shared.Util.Safe)
local Types = require(Shared.Types)

local DataService = require(script.Parent.DataService)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)

local T = Tuning.Telemetry
local S = Config.Signals
-- Brass list prices of everything the shop sells for Brass (the wallet record's "can buy" test)
local BRASS_PRICES: { [string]: number } = {}
for _, def in Cosmetics.List do
	if def.brass then
		BRASS_PRICES[def.id] = def.brass
	end
end
local FIELD_KEYS = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}
local IS_CAR_SERVER = game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0
local STOP_PHASES = { Dwell = true, LastCall = true, Departure = true }

type Fields = Telemetry.Fields

type Visitor = {
	joinedAt: number, -- os.clock()
	device: string,
	deviceReported: boolean,
	firstVisit: boolean?, -- nil until the profile has loaded
	visitOffset: number, -- seconds the first visit had already run before this server (Telemetry.visitOffset)
	healthReports: number, -- client health reports kept from this server
	timings: { [string]: number }, -- first_session_timing milestones waiting for the profile and device
	buffer: TelemetrySink.Buffer,
	session: string, -- this connection's sink session id (a rejoin to the same server gets a new one)
	seq: number, -- sink records kept this session
	flushing: boolean,
	again: boolean, -- records arrived for a flush while one was running; run it once more after
	left: boolean, -- the player has left; unsent records wait in `departed`
	lastOutcome: string?,
	lastOutcomeAt: number?,
	lastGrab: { kind: string, at: number, escaped: boolean }?,
	steps: { [string]: boolean }, -- boarding and run-card signals already kept
	acts: number, -- act records kept this session (capped at ACT_CAP)
	trail: Trail.State, -- movement and dead time (Logic/Trail)
	trailRows: number, -- trail, still, lull and input records kept this session (capped at TRAIL_CAP)
	stillSpot: { string }?, -- where the current stand-still began: spot and nearest prompt
	inputAt: number?, -- last input summary taken
	seenCounts: { [string]: number }, -- client Seen reports kept this session, per kind (Logic/Signals)
	seenKeys: { [string]: boolean }, -- client Seen reports already kept (kind|detail)
	preferences: { [string]: string }, -- latest audio and graphics values seen this session
	preferenceRows: number,
	posX: number?, -- the last kept position sample (pos records: the heatmaps)
	posZ: number?,
	posAt: number?,
	posTick: number, -- the last position check
	posRows: number, -- pos and at records kept this session (capped at Signals PositionCap)
	zone: string?, -- the hall zone the player is in (nearest prompt, or "floor")
	zoneAt: number?, -- when they entered it
}

type Participant = {
	player: Player,
	experience: string,
	entry: string, -- hall / car / join_in_progress
	joinedAt: number,
	deepest: number, -- deepest stop whose doors opened while they were in the run
	terminal: boolean, -- player_progress sent
	eliminations: number,
	cashedOut: boolean, -- took the stop-five cash-out: their run ended there, not at run end
	lootAt: number?, -- their last loot at the open stop (LootService)
	aboard: boolean, -- aboard at the last poll
	firstStopOff: boolean, -- observed off the train at the first stop
	firstStopBack: boolean, -- observed back aboard after firstStopOff
	lootToBoard: number?, -- seconds from that loot to their latest boarding after it
	bonusDay: number?, -- the profile's daily-bonus day at run start (a change at payout = bonus claimed)
}

type Run = {
	id: string,
	startedAt: number,
	crewSize: number,
	order: { Participant },
	byPlayer: { [Player]: Participant },
	stop: number?, -- the regular stop whose doors opened last, until it resolves
	openAt: number?,
	closedAt: number?,
	dwell: number?,
	woven: string?, -- the open stop is in the woven split (Config/Woven): its base stop's id
	split: string?, -- and which half: "woven" (a twin) or "old" (a stop kept old)
	villageAt: number?, -- the Emergency Village's doors, while it is open
	logged: number,
	stopsReached: number,
	cueStop: string?, -- the stop (or village) whose doors opened last: stop_cues reports land on it
	cueOpenings: number, -- doors opened this run, so a second village visit is its own report
}

local TelemetryService = {}

local visitors: { [Player]: Visitor } = {}
local departed: { [Player]: Visitor } = {} -- left with records the sink has not taken yet
local early: { [Player]: any } = {} -- device reports that came in before the player's visit began
local sent: { [string]: boolean } = {}
local run: Run? = nil
local countdownAt: number? = nil
local serverId = ""
local sinkStore: DataStore? = nil
local inFlight = 0 -- sink flushes under way, which shutdown waits for

local function once(key: string): boolean
	if sent[key] then
		return false
	end
	sent[key] = true
	return true
end

local function connected(player: Player): boolean
	return player.Parent == Players
end

local function custom(fields: Fields?): { [string]: string }
	local out: { [string]: string } = {}
	if fields then
		for i = 1, 3 do
			local value = fields[i]
			if type(value) == "string" then
				out[FIELD_KEYS[i]] = value
			end
		end
	end
	return out
end

local function stamp(visitor: Visitor, name: string, value: number, fields: Fields?)
	if sinkStore then
		visitor.seq += 1
		TelemetrySink.add(
			visitor.buffer,
			TelemetrySink.record(
				os.clock() - visitor.joinedAt,
				name,
				value,
				fields,
				visitor.session,
				visitor.seq
			)
		)
	end
end

local function keep(player: Player, name: string, value: number, fields: Fields?)
	local visitor = visitors[player]
	if visitor then
		stamp(visitor, name, value, fields)
	end
end

local function diagnose(player: Player, kind: string, name: string, value: number, fields: Fields?)
	if T.StudioPrint and RunService:IsStudio() then
		local f = fields or {}
		local function show(i: number): string
			local v = f[i]
			return if type(v) == "string" then v else "-"
		end
		print(`[Telemetry] {kind} {name} {value} [{show(1)}, {show(2)}, {show(3)}] {player.Name}`)
	end
end

local function round(x: number, digits: number): number
	local m = 10 ^ digits
	return math.floor(x * m + 0.5) / m
end

-- where a player stands when something happens (downs, grabs, loot, sightings): set further down,
-- beside the movement sampler it shares its helpers with
local markSpot: (player: Player, what: string) -> () = function() end

-- Public API -------------------------------------------------------------------------------

function TelemetryService.Event(player: Player, name: string, value: number, fields: Fields)
	local ok, why = Telemetry.check(name, fields)
	if not ok then
		warn(`[Telemetry] dropped: {why}`)
		return
	end
	if not connected(player) then
		return
	end
	keep(player, name, value, fields)
	diagnose(player, "event", name, value, fields)
	Safe.call("Telemetry.Event", function()
		AnalyticsService:LogCustomEvent(player, name, value, custom(fields))
	end)
end

function TelemetryService.Funnel(
	player: Player,
	funnel: string,
	sessionId: string?,
	step: number,
	name: string,
	fields: Fields?
)
	local ok, why = Telemetry.checkFunnel(funnel, step, name)
	if not ok then
		warn(`[Telemetry] dropped: {why}`)
		return
	end
	if not connected(player) then
		return
	end
	keep(player, `{funnel}/{name}`, step, fields)
	diagnose(player, "funnel", `{funnel}/{name}`, step, fields)
	-- a first-session step with a Roblox badge (Tuning.Badges): shown on the player's profile
	local badgeId = Tuning.Badges[name]
	if badgeId and badgeId > 0 and player.UserId > 0 then
		task.spawn(Safe.call, "Telemetry.badge", function()
			if not BadgeService:UserHasBadgeAsync(player.UserId, badgeId) then
				BadgeService:AwardBadge(player.UserId, badgeId)
			end
		end)
	end
	Safe.call("Telemetry.Funnel", function()
		if funnel == "onboarding" then
			AnalyticsService:LogOnboardingFunnelStepEvent(player, step, name, custom(fields))
		else
			assert(sessionId and sessionId ~= "", `{funnel} needs a session id`)
			AnalyticsService:LogFunnelStepEvent(player, funnel, sessionId, step, name, custom(fields))
		end
	end)
end

-- Brass in (`flow` "Source", sku a Config/Telemetry Economy.Sources key) or out ("Sink", sku the item).
function TelemetryService.Brass(player: Player, flow: string, amount: number, balance: number, sku: string)
	local transaction = if flow == "Source"
		then (Config.Economy.Sources :: any)[sku]
		else Config.Economy.SinkType
	if amount <= 0 or transaction == nil or not connected(player) then
		return
	end
	keep(player, `brass_{string.lower(flow)}`, amount, { transaction, sku, false })
	if sku == "run_payout" then
		-- the daily first-run bonus: the profile's bonus day moved during this run's payout
		local current = run
		local participant = current and current.byPlayer[player]
		local profile: any = DataService.GetProfile(player)
		if participant and profile and profile.daily then
			local before = participant.bonusDay or 0
			local now = profile.daily.lastBonusDay or 0
			if now ~= before then
				keep(player, "daily_bonus", amount, { "claimed", `gap{now - before}`, "-" })
				participant.bonusDay = now
			end
		end
	end
	diagnose(player, "economy", `{flow} {sku}`, amount, { transaction, false, false })
	Safe.call("Telemetry.Brass", function()
		AnalyticsService:LogEconomyEvent(
			player,
			(Enum.AnalyticsEconomyFlowType :: any)[flow],
			Config.Economy.Currency,
			amount,
			balance,
			(Enum.AnalyticsEconomyTransactionType :: any)[transaction].Name,
			sku
		)
	end)
end

function TelemetryService.Device(player: Player): string
	local visitor = visitors[player]
	return if visitor then visitor.device else "unknown"
end

-- Persistent funnels ---------------------------------------------------------------------------

-- Sends funnel step `step` once per player, ever: persisted in profile.telemetry, in order, with the
-- funnel's session id kept in the profile so a later visit finishes the same funnel.
local function milestone(player: Player, funnel: string, step: number)
	local profile = DataService.GetProfile(player)
	if profile == nil or (not DataService.IsLoaded(player) and not RunService:IsStudio()) then
		return -- a stand-in profile cannot remember the step
	end
	local record = profile.telemetry
	local key = `{funnel}/{step}`
	if record.steps[key] or (step > 1 and not record.steps[`{funnel}/{step - 1}`]) then
		return
	end
	if funnel == "onboarding" and not record.onboarding then
		return
	end
	local sessionId: string? = nil
	if funnel ~= "onboarding" then
		sessionId = record.funnels[funnel] or HttpService:GenerateGUID(false)
	end
	DataService.Update(player, function(p)
		p.telemetry.steps[key] = true
		if sessionId then
			p.telemetry.funnels[funnel] = sessionId
		end
	end)
	TelemetryService.Funnel(player, funnel, sessionId, step, Config.Funnels[funnel][step], nil)
end

function TelemetryService.TutorialStep(player: Player, name: string)
	local step = table.find(Config.Funnels.tutorial, name)
	if step == nil then
		return
	end
	keep(player, "tutorial_step", 1, { name, TelemetryService.Device(player) })
	if name == "ride_along" then
		TelemetryService.Event(player, "tutorial_choice", 1, { name, TelemetryService.Device(player) })
	end
	milestone(player, "tutorial", step)
end

function TelemetryService.TutorialSkipped(player: Player)
	keep(player, "tutorial_skipped", 1, { "welcome", TelemetryService.Device(player) })
	TelemetryService.Event(player, "tutorial_choice", 1, { "skipped", TelemetryService.Device(player) })
end

-- A team test account (Tuning.Telemetry.TeamUserIds) or any Studio session.
local function isTeam(player: Player): boolean
	return RunService:IsStudio() or table.find(T.TeamUserIds, player.UserId) ~= nil
end

local function experienceOf(player: Player): string
	if isTeam(player) then
		return "team"
	end
	local profile = DataService.GetProfile(player)
	local runs = if profile then profile.stats.runs or 0 else 0
	return if runs > 0 then "returning" else "first_run"
end

-- How this player reached this server, for the events that care.
local function entryOf(player: Player): string
	local current = run
	local participant = current and current.byPlayer[player]
	if participant then
		return participant.entry
	end
	return if IS_CAR_SERVER then "car" else "hall"
end

-- Each checkpoint is independent: the hall can ready a player without a Start click.
function TelemetryService.BoardingProgress(player: Player, step: string)
	local visitor = visitors[player]
	local key = `boarding:{step}`
	if visitor == nil or visitor.steps[key] then
		return
	end
	visitor.steps[key] = true
	TelemetryService.Event(
		player,
		"boarding_progress",
		round(os.clock() - visitor.joinedAt, 2),
		{ step, visitor.device, entryOf(player) }
	)
end

-- First-session timing (first visit only), sent once the profile and the device report are in.
local function sendTimings(player: Player)
	local visitor = visitors[player]
	if visitor == nil or visitor.firstVisit == nil then
		return
	end
	if not visitor.deviceReported and os.clock() - visitor.joinedAt < 10 then
		return
	end
	local timings = visitor.timings
	visitor.timings = {}
	if not visitor.firstVisit then
		return
	end
	local entry = entryOf(player)
	for name, seconds in timings do
		if once(`timing|{player.UserId}|{name}`) then
			TelemetryService.Event(
				player,
				"first_session_timing",
				round(seconds + visitor.visitOffset, 2),
				{ name, visitor.device, entry }
			)
		end
	end
end

local function timing(player: Player, name: string)
	local visitor = visitors[player]
	if visitor and visitor.timings[name] == nil then
		visitor.timings[name] = os.clock() - visitor.joinedAt
		sendTimings(player)
	end
end

-- The run ----------------------------------------------------------------------------------

local function representative(current: Run): Player?
	for _, p in current.order do
		if connected(p.player) then
			return p.player
		end
	end
	for _, player in Registry.CrewService.MemberPlayers() do
		if connected(player) then
			return player
		end
	end
	return nil
end

local function crewEvent(current: Run, name: string, value: number, fields: Fields)
	local rep = representative(current)
	if rep then
		TelemetryService.Event(rep, name, value, fields)
	end
end

local function playerFields(participant: Participant, first: string): Fields
	return { first, TelemetryService.Device(participant.player), participant.experience }
end

local function firstStopProgress(participant: Participant, step: string, seconds: number)
	TelemetryService.Event(
		participant.player,
		"first_stop_progress",
		round(seconds, 2),
		playerFields(participant, step)
	)
end

local function participate(current: Run, player: Player, entry: string): Participant?
	if current.byPlayer[player] or not connected(player) then
		return nil
	end
	local participant: Participant = {
		player = player,
		experience = experienceOf(player),
		entry = entry,
		joinedAt = os.clock(),
		deepest = 0,
		terminal = false,
		eliminations = 0,
		cashedOut = false,
		aboard = false,
		firstStopOff = false,
		firstStopBack = false,
	}
	current.byPlayer[player] = participant
	table.insert(current.order, participant)
	TelemetryService.Event(player, "run_joined", 1, {
		TelemetryService.Device(player),
		participant.experience,
		Telemetry.crewSize(current.crewSize),
	})
	milestone(player, "onboarding", 2) -- first_board
	milestone(player, "replay", 2) -- second_run_started, once the first run has ended
	return participant
end

-- Run-start signals, kept in the recorder: what each rider wears, whether a livery buyer's own livery
-- is the one on the train, crew members carried over from this server's last run, and Roblox friends
-- in the crew.
local lastCrew: { [number]: boolean }? = nil
local function runStartSignals(current: Run)
	local ids: { number } = {}
	for _, participant in current.order do
		table.insert(ids, participant.player.UserId)
	end
	local repeats = Signals.repeatCrew(lastCrew, ids)
	local nextCrew: { [number]: boolean } = {}
	for _, id in ids do
		nextCrew[id] = true
	end
	lastCrew = nextCrew
	local chosen: any = nil
	local cosmetic = Registry.CosmeticService
	if cosmetic then
		local ok, def = pcall(cosmetic.ChooseLivery)
		if ok then
			chosen = def
		end
	end
	for _, participant in current.order do
		local player = participant.player
		local profile: any = DataService.GetProfile(player)
		if profile then
			participant.bonusDay = if profile.daily then profile.daily.lastBonusDay else nil
			local equipped = profile.equipped or {}
			keep(player, "wearing", 0, {
				tostring(equipped.Lantern or "-"),
				tostring(equipped.Livery or "-"),
				tostring(equipped.Uniform or "-"),
			})
			local mine = equipped.Livery
			local def = if type(mine) == "string" then Cosmetics.ById[mine] else nil
			if def and not def.default and chosen then
				keep(player, "livery", 0, {
					if chosen.id == mine then "mine_shown" else "mine_hidden",
					tostring(chosen.id),
					"-",
				})
			end
		end
		keep(player, "crew", repeats, { tostring(current.crewSize), "repeat_from_last_run", "-" })
	end
	if #current.order > 1 then
		-- IsFriendsWith asks Roblox, so it runs off the run's own thread
		task.spawn(function()
			for _, participant in current.order do
				local player = participant.player
				local friends = 0
				for _, other in current.order do
					if other ~= participant and connected(player) then
						local ok, yes = pcall(player.IsFriendsWithAsync, player, other.player.UserId)
						if ok and yes then
							friends += 1
						end
					end
				end
				if connected(player) then
					keep(player, "crew_friends", friends, { tostring(current.crewSize), "-", "-" })
				end
			end
		end)
	end
end

local function beginRun()
	local crew = Registry.CrewService.MemberPlayers()
	table.sort(crew, function(a, b)
		return a.UserId < b.UserId
	end)
	local current: Run = {
		id = (StateService.Get({ "run", "runId" }) :: string?) or HttpService:GenerateGUID(false),
		startedAt = countdownAt or os.clock(),
		crewSize = math.max(#crew, 1),
		order = {},
		byPlayer = {},
		logged = 0,
		cueOpenings = 0,
		stopsReached = 0,
	}
	run = current
	local tier = (StateService.Get({ "run", "tier" }) :: number?) or 1
	local tutorial = (StateService.Get({ "run", "tutorial" }) :: number?) or 0
	local entry = if IS_CAR_SERVER then "car" else "hall"
	for _, player in crew do
		participate(current, player, entry)
	end
	Safe.call("Telemetry.runStartSignals", runStartSignals, current)
	crewEvent(current, "run_started", 1, {
		Telemetry.crewSize(current.crewSize),
		tostring(tier),
		tostring(tutorial),
	})
	for _, participant in current.order do
		local visitor = visitors[participant.player]
		if visitor and visitor.timings.run_start == nil then
			visitor.timings.run_start = current.startedAt - visitor.joinedAt
			sendTimings(participant.player)
		end
	end
	countdownAt = nil
end

local function openStop(current: Run)
	for _, participant in current.order do
		participant.lootAt, participant.lootToBoard = nil, nil
	end
	current.cueOpenings += 1
	if Registry.RunDirector.IsVillageStop() then
		current.villageAt = os.clock()
		current.cueStop = "village"
		return
	end
	local stop = Registry.RunDirector.NextStop()
	current.cueStop = Telemetry.stop(stop)
	local info = StateService.Get({ "run", "station" }) :: Types.StationInfo?
	current.stop, current.openAt, current.closedAt = stop, os.clock(), nil
	current.dwell = if info then info.dwell else nil
	current.split, current.woven = nil, nil
	if info then
		local group, base = Woven.group(info.archetype)
		current.split, current.woven = group, if group then base else nil
	end
	current.stopsReached = math.max(current.stopsReached, stop)
	for _, participant in current.order do
		local player = participant.player
		if connected(player) and Registry.CrewService.IsAlive(player) then
			participant.deepest = math.max(participant.deepest, stop)
			timing(player, "first_stop")
			if stop == 1 then
				firstStopProgress(participant, "doors_open", 0)
			end
			if stop == 3 and participant.entry ~= "join_in_progress" then
				milestone(player, "onboarding", 5) -- reached_stop3
			end
		end
	end
end

-- T-0, the whistle: the doors-open time of the stop ends here.
local function closeStop(current: Run)
	if current.villageAt then
		current.villageAt = nil
	elseif current.openAt and current.closedAt == nil then
		current.closedAt = os.clock()
	end
end

local function stopResolved(current: Run, entry: Types.LogEntry)
	local openAt = current.openAt
	if current.stop ~= entry.stop or openAt == nil or not once(`stop|{current.id}|{entry.stop}`) then
		return -- a stop whose doors never opened is not reported as one
	end
	local doors = (current.closedAt or os.clock()) - openAt
	local stop = Telemetry.stop(entry.stop)
	local share = if current.dwell and current.dwell > 0 then doors / current.dwell * 100 else 0
	local crewSize = Telemetry.crewSize(current.crewSize)
	local outcome = string.lower(entry.outcome)
	crewEvent(current, "stop_resolved", round(share, 1), { stop, outcome, entry.bell or "none" })
	crewEvent(current, "stop_archetype", 1, { stop, entry.archetype, crewSize })
	crewEvent(current, "stop_timing", round(doors, 1), { stop, Telemetry.doorsOpen(doors), crewSize })
	-- the woven split (Config/Woven): a twin's rows (`woven_*`) and a kept-old stop's (`old_*`), tagged
	-- with the base stop, so the two halves set side by side: doors-open share, downs, close calls,
	-- loot to boarding and players left behind
	local woven = current.woven
	local split = current.split
	if woven and split then
		crewEvent(current, `{split}_stop`, round(share, 1), { stop, woven, outcome })
		crewEvent(
			current,
			`{split}_downs`,
			if entry.haul then entry.haul.downs else 0,
			{ stop, woven, crewSize }
		)
		crewEvent(current, `{split}_close_calls`, if entry.closeCalls then #entry.closeCalls else 0, {
			stop,
			woven,
			crewSize,
		})
	end
	for _, participant in current.order do
		local player = participant.player
		if connected(player) and Registry.CrewService.IsMember(player) then
			TelemetryService.Event(
				player,
				"player_stop_resolved",
				round(doors, 1),
				playerFields(participant, stop)
			)
			-- boarded since the last poll: the last second before the train left still counts
			if participant.lootAt and not participant.aboard and Registry.CrewService.IsAboard(player) then
				participant.lootToBoard = os.clock() - participant.lootAt
			end
			local lootToBoard = participant.lootToBoard
			if lootToBoard and Registry.CrewService.IsAlive(player) then
				TelemetryService.Event(
					player,
					"loot_to_board",
					round(lootToBoard, 1),
					playerFields(participant, stop)
				)
				if woven and split then
					TelemetryService.Event(
						player,
						`{split}_loot_to_board`,
						round(lootToBoard, 1),
						{ stop, woven, TelemetryService.Device(player) }
					)
				end
			end
			participant.lootAt, participant.lootToBoard = nil, nil
			if
				entry.stop == 1
				and outcome == "cleared"
				and participant.entry ~= "join_in_progress"
				and Registry.CrewService.IsAlive(player)
			then
				milestone(player, "onboarding", 4) -- survived_stop1
			end
		end
	end
	current.stop, current.openAt, current.closedAt, current.dwell = nil, nil, nil, nil
	current.woven, current.split = nil, nil
end

-- New run.log entries are resolved stops.
local function resolveLog(current: Run)
	local log = StateService.Get({ "run", "log" }) :: { Types.LogEntry }?
	local count = if log then #log else 0
	for i = current.logged + 1, count do
		stopResolved(current, (log :: { Types.LogEntry })[i])
	end
	current.logged = count
end

local function sendProgress(current: Run, participant: Participant)
	if participant.terminal then
		return
	end
	participant.terminal = true
	TelemetryService.Event(participant.player, "player_progress", participant.deepest, {
		TelemetryService.Device(participant.player),
		participant.experience,
		Telemetry.crewSize(current.crewSize),
	})
	if participant.experience == "first_run" then
		milestone(participant.player, "replay", 1) -- first_run_ended
	end
end

local function setOutcome(player: Player, outcome: string)
	local visitor = visitors[player]
	if visitor then
		visitor.lastOutcome = outcome
		visitor.lastOutcomeAt = os.clock()
	end
end

-- the last run that ended on this server: who rode it and how long, for the run card's "good run?"
local lastEnded: { id: string, members: { [Player]: boolean }, minutes: number }? = nil
local rated: { [Player]: string } = {}

local function endRun(current: Run)
	closeStop(current)
	local outcome = string.lower((StateService.Get({ "run", "outcome" }) :: string?) or "aborted")
	if not once(`end|{current.id}`) then
		return
	end
	local minutes = (os.clock() - current.startedAt) / 60
	local members: { [Player]: boolean } = {}
	for _, participant in current.order do
		members[participant.player] = true
	end
	lastEnded = { id = current.id, members = members, minutes = minutes }
	local crewSize = Telemetry.crewSize(current.crewSize)
	crewEvent(current, "run_ended", round(minutes, 2), { outcome, crewSize, Telemetry.runDuration(minutes) })
	crewEvent(current, "run_progress", current.stopsReached, {
		outcome,
		crewSize,
		Telemetry.routeLength(Registry.RunDirector.StopCount()),
	})
	for _, participant in current.order do
		local player = participant.player
		if connected(player) and not participant.cashedOut then
			local alive = Registry.CrewService.IsAlive(player)
			local mine = if outcome == "victory" and alive
				then "victory"
				elseif not alive then "eliminated"
				elseif outcome == "derailed" then "derailed"
				else "aborted"
			local minutesIn = (os.clock() - participant.joinedAt) / 60
			TelemetryService.Event(
				player,
				"player_run_outcome",
				round(minutesIn, 2),
				playerFields(participant, mine)
			)
			setOutcome(player, mine)
			sendProgress(current, participant)
		end
	end
end

-- What the train carries away from a stop (Logic/Ledger stores), once the departure is over and late
-- boarders have unloaded: once per run and stop, never for the Emergency Village.
local function stopSupply(current: Run)
	if
		current.stop == nil
		or current.cueStop == "village"
		or not once(`supply|{current.id}|{current.stop}`)
	then
		return
	end
	local train = Registry.TrainService.Get()
	local stop = Telemetry.stop(current.stop)
	local crewSize = Telemetry.crewSize(current.crewSize)
	crewEvent(current, "stop_supply", round(train.coal, 1), { stop, "coal", crewSize })
	crewEvent(current, "stop_supply", train.parts, { stop, "parts", crewSize })
end

local function onPhase(phase: string, previous: string)
	TelemetryService.Beat(string.lower(phase))
	if phase == "Countdown" then
		countdownAt = os.clock()
		return
	end
	if phase == "Boarding" then
		beginRun()
	end
	local current = run
	if current == nil then
		return
	end
	if previous == "Departure" then
		stopSupply(current)
	end
	if phase == "Dwell" then
		openStop(current)
	elseif phase == "Departure" then
		closeStop(current)
	end
	resolveLog(current)
	if phase == "RunEnd" then
		endRun(current)
	elseif phase == "Lobby" then
		if previous ~= "RunEnd" then
			endRun(current) -- the run stopped without an ending: reported as aborted
		end
		run = nil
	end
end

local function heldBy(player: Player, cause: string): string
	local visitor = visitors[player]
	local grab = visitor and visitor.lastGrab
	if cause == "Taken" and grab and not grab.escaped and os.clock() - grab.at <= T.TakenGrabSeconds then
		return grab.kind
	end
	local character = player.Character
	local kind = character and character:GetAttribute("GrabKind")
	return if type(kind) == "string" and table.find(Config.Vocab.HeldBy, kind) then kind else "none"
end

-- Where the run is, as a stop field, and the seconds since that stop's (or village's) doors opened.
local function stopNow(current: Run): (string, number)
	if current.villageAt then
		return "village", os.clock() - current.villageAt
	elseif current.openAt and STOP_PHASES[Registry.RunDirector.Phase()] then
		return Telemetry.stop(current.stop), os.clock() - current.openAt
	elseif current.stop then
		return Telemetry.stop(current.stop), 0
	end
	return if current.stopsReached > 0 then "between" else "pre", 0
end

-- Hooks ------------------------------------------------------------------------------------

-- The first run's stop-1 sighting withdrew: `seconds` of line of sight this player had of it (an
-- opportunity to see it; G1's think-aloud says whether they noticed).
function TelemetryService.Sighting(player: Player, seconds: number)
	local current = run
	local participant = current and current.byPlayer[player]
	if participant == nil or not once(`sighting|{current and current.id}|{player.UserId}`) then
		return
	end
	TelemetryService.Event(
		player,
		"sighting_exposure",
		round(seconds, 2),
		playerFields(participant, Telemetry.tell(seconds))
	)
end

-- A junction ballot with a real choice closed (RouteService): seconds to the last counted vote, how
-- it was decided and the turnout, for the stop it leads to. Once per run and stop.
function TelemetryService.RouteVote(stop: number, seconds: number, result: string, turnout: string)
	local current = run
	if current == nil or not once(`vote|{current.id}|{stop}`) then
		return
	end
	local field = Telemetry.stop(stop, Registry.RunDirector.StopCount())
	crewEvent(current, "route_vote", round(seconds, 1), { field, result, turnout })
end

-- A player took loot at the open stop: a search that found something, or a pickup (LootService).
function TelemetryService.Looted(player: Player)
	local current = run
	local participant = current and current.byPlayer[player]
	if current and participant and current.stop and current.openAt and current.villageAt == nil then
		local now = os.clock()
		if current.stop == 1 and current.closedAt == nil and participant.lootAt == nil then
			firstStopProgress(participant, "looted", now - current.openAt)
		end
		participant.lootAt = now
		markSpot(player, "loot")
	end
end

-- Every action a player takes, kept in the session recorder only (no analytics event, so no field
-- limits): act {verb, what, where}. Verbs: picked, dropped, used, deposited, opened, interacted (any
-- prompt), clicked (any UI remote), upgraded, fixed, completed. `where` is stopN, or the phase.
local function whereNow(): string
	local current = run
	if current and current.stop then
		return `stop{current.stop}`
	end
	local director = Registry.RunDirector
	local phase = director and director.Phase()
	return if type(phase) == "string" then string.lower(phase) else "unknown"
end

-- Movement and dead time (Logic/Trail), kept in the session recorder only:
--   trail {where, spot, "still<s> x<x> z<z> on|off"}  value = studs moved in the last TrailWindowSeconds
--   still {where, spot, nearest prompt}               value = seconds standing still (>= StillSeconds)
--   lull  {where, what came before, "ended:<what>"}    value = seconds with no action (>= LullSeconds)
--   input {where, "j<jumps> t<taps> k<keys>", "away<s>"} value = degrees the camera turned (client report)
-- `spot` is the model under the player's feet (two levels below Workspace); the nearest prompt is the
-- closest enabled ProximityPrompt within StillPromptStuds, or "-".
local TRAIL_CAP = 1500 -- per server session, on top of ACT_CAP
local spotParams = RaycastParams.new()
spotParams.FilterType = Enum.RaycastFilterType.Exclude
local nearParams = OverlapParams.new()
nearParams.FilterType = Enum.RaycastFilterType.Exclude
nearParams.MaxParts = 80

local function keepTrail(player: Player, visitor: Visitor, name: string, value: number, fields: Fields)
	if visitor.trailRows >= TRAIL_CAP then
		return
	end
	visitor.trailRows += 1
	keep(player, name, round(value, 1), fields)
	diagnose(player, "trail", name, round(value, 1), fields)
end

local function characters(): { Instance }
	local list: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(list, p.Character)
		end
	end
	return list
end

local function spotOf(root: BasePart): string
	spotParams.FilterDescendantsInstances = characters()
	local hit = Workspace:Raycast(root.Position, Vector3.new(0, -8, 0), spotParams)
	if hit == nil then
		return "air"
	end
	local chain: { string } = {}
	local node: Instance? = hit.Instance
	while node and node ~= Workspace do
		table.insert(chain, 1, node.Name)
		node = node.Parent
	end
	return string.sub(table.concat(chain, "/", 1, math.min(#chain, 2)), 1, 40)
end

local function nearestPrompt(root: BasePart, radius: number?): string
	nearParams.FilterDescendantsInstances = characters()
	local best, bestDist = "-", math.huge
	for _, part in Workspace:GetPartBoundsInRadius(root.Position, radius or T.StillPromptStuds, nearParams) do
		for _, child in part:GetDescendants() do
			if child:IsA("ProximityPrompt") and child.Enabled then
				local d = (part.Position - root.Position).Magnitude
				if d < bestDist then
					bestDist = d
					best = `{child.ActionText}|{child.ObjectText}`
				end
			end
		end
	end
	return string.sub(best, 1, 50)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function aboardOf(player: Player): string
	local crew = Registry.CrewService
	return if crew and crew.IsAboard(player) then "on" else "off"
end

-- One sample per player: called every PollSeconds.
local function trailTick(player: Player, visitor: Visitor, now: number)
	local root = rootOf(player)
	local pos = root and root.Position
	local ended = Trail.step(
		visitor.trail,
		pos and pos.X,
		pos and pos.Y,
		pos and pos.Z,
		now,
		T.StillStuds,
		T.StillSeconds
	)
	if ended then
		local where = visitor.stillSpot or { "-", "-" }
		keepTrail(player, visitor, "still", ended, { whereNow(), where[1], where[2] })
		visitor.stillSpot = nil
	elseif root and visitor.stillSpot == nil and Trail.stillFor(visitor.trail, now) >= T.StillSeconds then
		visitor.stillSpot = { spotOf(root), nearestPrompt(root) }
	end
	local distance, still = Trail.window(visitor.trail, now, T.TrailWindowSeconds)
	if distance and still then
		local at = if pos then `x{math.round(pos.X)} z{math.round(pos.Z)}` else "nochar"
		keepTrail(player, visitor, "trail", distance, {
			whereNow(),
			if root then spotOf(root) else "-",
			`still{math.round(still)} {at} {aboardOf(player)}`,
		})
	end
end

-- Heatmaps (recorder only): where a player is, every PositionEverySeconds, in the hall and when off the
-- train at a stop. A sample is kept when they moved PositionMinStuds or PositionMaxSeconds went by:
--   pos  {where, "x<x> z<z>", zone}          value = height (y), so stairs and levels read apart
--   zone {new zone, old zone, where}         value = seconds spent in the old zone (hall only)
-- The hall zone is the nearest prompt within ZoneStuds (Board, Outfitter, Ledger, Supplies, a seat...) or
-- "floor"; leaving the hall closes it as "left_hall".
local function posTick(player: Player, visitor: Visitor, now: number)
	if now - visitor.posTick < S.PositionEverySeconds then
		return
	end
	visitor.posTick = now
	local root = rootOf(player)
	if root == nil then
		return
	end
	local current = run
	local inRun = current ~= nil and current.byPlayer[player] ~= nil
	local phase = Registry.RunDirector.Phase()
	local hall = not inRun or phase == "Lobby" or phase == "Countdown"
	local atStop = inRun and STOP_PHASES[phase] == true and not Registry.CrewService.IsAboard(player)
	local zone = "-"
	if hall then
		local label = nearestPrompt(root, S.ZoneStuds)
		zone = if label == "-" then "floor" else label
		if zone ~= visitor.zone then
			if visitor.zone and visitor.zoneAt then
				keep(player, "zone", round(now - visitor.zoneAt, 1), { zone, visitor.zone, whereNow() })
			end
			visitor.zone, visitor.zoneAt = zone, now
		end
	elseif visitor.zone and visitor.zoneAt then
		keep(player, "zone", round(now - visitor.zoneAt, 1), { "left_hall", visitor.zone, whereNow() })
		visitor.zone, visitor.zoneAt = nil, nil
	end
	if not hall and not atStop then
		return
	end
	local pos = root.Position
	if
		visitor.posRows < S.PositionCap
		and Signals.keepPosition(
			visitor.posX,
			visitor.posZ,
			visitor.posAt,
			pos.X,
			pos.Z,
			now,
			S.PositionMinStuds,
			S.PositionMaxSeconds
		)
	then
		visitor.posRows += 1
		visitor.posX, visitor.posZ, visitor.posAt = pos.X, pos.Z, now
		keep(
			player,
			"pos",
			round(pos.Y, 0),
			{ whereNow(), `x{math.round(pos.X)} z{math.round(pos.Z)}`, zone }
		)
	end
end

--   at {what, where, "x<x> z<z>"}   value 1: a down, a grab, a loot or a Hollow first seen, where it happened
markSpot = function(player: Player, what: string)
	local visitor = visitors[player]
	local root = rootOf(player)
	if visitor == nil or root == nil or visitor.posRows >= S.PositionCap then
		return
	end
	visitor.posRows += 1
	local pos = root.Position
	keep(player, "at", 1, { what, whereNow(), `x{math.round(pos.X)} z{math.round(pos.Z)}` })
end

-- The player is leaving: close the open window, stand-still and lull.
local function trailLeave(player: Player, visitor: Visitor)
	local now = os.clock()
	if visitor.zone and visitor.zoneAt then
		-- the last place they were in the hall before they left the game
		keep(player, "zone_last", round(now - visitor.zoneAt, 1), { visitor.zone, whereNow(), "-" })
	end
	local root = rootOf(player)
	local ended = Trail.endStill(visitor.trail, now, T.StillSeconds)
	if ended then
		local where = visitor.stillSpot or { "-", "-" }
		keepTrail(player, visitor, "still", ended, { whereNow(), where[1], where[2] })
	end
	local distance, still = Trail.window(visitor.trail, now, T.TrailWindowSeconds, true)
	if distance and still then
		keepTrail(player, visitor, "trail", distance, {
			whereNow(),
			if root then spotOf(root) else "-",
			`still{math.round(still)} left {aboardOf(player)}`,
		})
	end
	local gap, since = Trail.mark(visitor.trail, now, "left", T.LullSeconds)
	if gap then
		keepTrail(player, visitor, "lull", gap, { whereNow(), since or "-", "ended:left" })
	end
end

-- A game beat everyone can see (a phase change, a leak): ends every player's lull.
function TelemetryService.Beat(name: string)
	local now = os.clock()
	for player, visitor in visitors do
		if not visitor.left then
			local gap, since = Trail.mark(visitor.trail, now, name, T.LullSeconds)
			if gap then
				keepTrail(player, visitor, "lull", gap, { whereNow(), since or "-", `ended:{name}` })
			end
		end
	end
end

-- The client's input summary (Controllers/InputController), at most one per TrailWindowSeconds.
function TelemetryService.InputSummary(
	player: Player,
	turn: number,
	jumps: number,
	taps: number,
	keys: number,
	away: number
)
	local visitor = visitors[player]
	local now = os.clock()
	if visitor == nil or (visitor.inputAt and now - visitor.inputAt < T.TrailWindowSeconds * 0.8) then
		return
	end
	visitor.inputAt = now
	local function n(v: number, max: number): number
		return math.clamp(math.floor(v), 0, max)
	end
	keepTrail(player, visitor, "input", math.clamp(turn, 0, 36000), {
		whereNow(),
		`j{n(jumps, 999)} t{n(taps, 9999)} k{n(keys, 9999)}`,
		`away{n(away, 600)}`,
	})
end

local ACT_CAP = 2500 -- per server session; leaves half of SinkMaxRecords for every other record
local QUIET_REMOTES: { [string]: boolean } = {
	-- telemetry, and remotes fired many times a second by minigames
	ClientReady = true,
	ClientHealth = true,
	StopCues = true,
	FeatureSeen = true,
	BoardStep = true,
	InputSummary = true,
	Seen = true,
	RateRun = true,
	SkillCheck = true,
	Rescue = true,
	Grasp = true,
}

local function short(v: any): string
	if type(v) == "string" then
		return if v == "" then "-" else string.sub(v, 1, 60)
	elseif type(v) == "number" or type(v) == "boolean" then
		return tostring(v)
	end
	return "-"
end

function TelemetryService.Act(player: Player, verb: string, what: any, where: string?)
	local visitor = visitors[player]
	if visitor == nil or visitor.acts >= ACT_CAP then
		return
	end
	visitor.acts += 1
	local gap, since = Trail.mark(visitor.trail, os.clock(), verb, T.LullSeconds)
	if gap then
		keepTrail(player, visitor, "lull", gap, { whereNow(), since or "-", `ended:{verb}` })
	end
	keep(player, "act", 1, { verb, short(what), where or whereNow() })
end

local AMBIENCE_LEVELS = SettingsConfig.AmbienceLevels :: { [string]: number }
local PREFERENCE_CAP = 120 -- per session, shared by the three tracked settings

-- The first observation is the session baseline. Repeated values do not become changes.
function TelemetryService.Preference(player: Player, key: string, value: string)
	local visitor = visitors[player]
	if visitor == nil or visitor.preferenceRows >= PREFERENCE_CAP then
		return
	end
	if key == "Ambience" then
		local gain = AMBIENCE_LEVELS[value]
		if gain == nil then
			return
		end
		value = `{value} ({math.round(gain * 100)}%)`
	elseif key ~= "GraphicsQuality" and key ~= "RobloxGraphics" then
		return
	end
	local previous = visitor.preferences[key]
	if previous == value then
		return
	end
	visitor.preferences[key] = value
	visitor.preferenceRows += 1

	local director = Registry.RunDirector
	local phase = if director then director.Phase() else "unknown"
	local stop = if run and run.stop then `stop {run.stop}` else "-"
	local root = rootOf(player)
	local location = if root then spotOf(root) else "character unavailable"
	local riding = if root then (if aboardOf(player) == "on" then "aboard" else "off train") else "-"
	local context = `{phase} / {stop} / {location} / {riding}`
	local fields: Fields = { key, `{previous or "start"}>{value}`, (string.gsub(context, "[,\r\n]", " ")) }
	keep(player, "preference", 1, fields)
	diagnose(player, "trail", "preference", 1, fields)
end

-- Something the client saw or did that the server can't see (remote Seen; Logic/Signals ClientKinds):
-- seen {kind, detail, where}. Kinds the list doesn't name, repeats of a once-kind and anything past
-- a kind's cap are dropped.
function TelemetryService.Seen(player: Player, kind: string, detail: string, value: number)
	local visitor = visitors[player]
	if visitor == nil then
		return
	end
	if kind == "gfx" then
		if detail == "level" and value >= 0 and value <= 10 and value % 1 == 0 then
			local selected = if value == 0 then "Automatic" else tostring(value)
			if
				visitor.preferences.RobloxGraphics ~= selected
				and Signals.accept(visitor.seenCounts, visitor.seenKeys, kind, detail)
			then
				TelemetryService.Preference(player, "RobloxGraphics", selected)
			end
		end
		return
	end
	if Signals.accept(visitor.seenCounts, visitor.seenKeys, kind, detail) == nil then
		return
	end
	keep(player, "seen", round(value, 1), { kind, detail, whereNow() })
end

-- The run card's "good run?" (remote RateRun): once per player per ended run, only from its riders.
function TelemetryService.RateRun(player: Player, good: boolean)
	local ended = lastEnded
	if ended == nil or not ended.members[player] or rated[player] == ended.id then
		return
	end
	rated[player] = ended.id
	local rating = if good then "up" else "down"
	TelemetryService.Event(
		player,
		"run_rating",
		round(ended.minutes, 1),
		{ rating, TelemetryService.Device(player), experienceOf(player) }
	)
	keep(player, "rating", if good then 1 else 0, { rating, string.sub(ended.id, 1, 12), "-" })
end

-- The warning sounds a player's client played at the stop that just left (Controllers/HealthController):
-- one stop_cues event per cue, once per player and stop. Counts are the client's own, so capped.
function TelemetryService.StopCues(player: Player, bells: number, whistles: number, breaths: number)
	local current = run
	local participant = current and current.byPlayer[player]
	local stop = current and current.cueStop
	if
		current == nil
		or participant == nil
		or stop == nil
		or not once(`cues|{current.id}|{current.cueOpenings}|{player.UserId}`)
	then
		return
	end
	local device = TelemetryService.Device(player)
	local counts = { bell = bells, whistle = whistles, breath = breaths }
	for _, cue in Config.Vocab.Cue do
		local count = math.clamp(math.floor(counts[cue] or 0), 0, T.CueMaxCount)
		TelemetryService.Event(player, "stop_cues", count, { stop, cue, device })
	end
end

-- A profile load or save failed (DataService.SaveFailed). A player who has already left is counted
-- through anyone still in the server (the fields name no one); with nobody left it goes in their own
-- sink buffer if that is still open, and is otherwise lost.
function TelemetryService.SaveFailed(player: Player, kind: string, reason: string, value: number)
	local fields: Fields = { kind, reason, TelemetryService.Device(player) }
	if connected(player) then
		TelemetryService.Event(player, "save_failed", round(value, 1), fields)
		return
	end
	for _, other in Players:GetPlayers() do
		TelemetryService.Event(other, "save_failed", round(value, 1), fields)
		return
	end
	local ok, why = Telemetry.check("save_failed", fields)
	if ok then
		local visitor = visitors[player] or departed[player]
		if visitor then
			stamp(visitor, "save_failed", round(value, 1), fields)
		end
		diagnose(player, "event", "save_failed", value, fields)
	else
		warn(`[Telemetry] dropped: {why}`)
	end
end

local function runCardAction(player: Player, action: string)
	local visitor = visitors[player]
	if visitor == nil then
		return
	end
	local key = `card:{visitor.lastOutcomeAt or 0}:{action}`
	if visitor.steps[key] then
		return
	end
	visitor.steps[key] = true
	TelemetryService.Event(player, "run_card_action", 1, { action, visitor.device, experienceOf(player) })
end

-- AGAIN accepted on the run card (LobbyService), once per player per card: seconds after the card
-- opened, and the run it followed.
function TelemetryService.AgainPressed(player: Player, secondsAfterCard: number, outcome: string)
	runCardAction(player, "accepted")
	TelemetryService.Feature(player, "again", "used")
	TelemetryService.Event(player, "again_pressed", round(secondsAfterCard, 2), {
		string.lower(outcome),
		TelemetryService.Device(player),
		experienceOf(player),
	})
end

-- A Hollow had a clear line to this player (HollowService): first_hollow_seen, the A.4 timing
-- "join to first Hollow in line of sight" (an unobstructed line, not proof they looked).
local hollowSeen: { [Player]: boolean } = {}
function TelemetryService.HollowSeen(player: Player)
	-- fear (recorder only): once per player and stop, how far they moved in the FearSeconds after seeing
	-- a Hollow, and whether they ended up aboard: fleeing, freezing or ignoring it
	local current = run
	local root = rootOf(player)
	if current and current.stop and root and once(`fear|{current.id}|{current.stop}|{player.UserId}`) then
		local from = root.Position
		markSpot(player, "hollow_seen")
		task.delay(S.FearSeconds, function()
			local after = rootOf(player)
			if after and connected(player) then
				keep(player, "fear", round((after.Position - from).Magnitude, 1), {
					whereNow(),
					aboardOf(player),
					`in{S.FearSeconds}s`,
				})
			end
		end)
	end
	if hollowSeen[player] then
		return
	end
	hollowSeen[player] = true
	timing(player, "first_hollow_seen")
end

-- An experiment's exposure (RunDirector): the player's first exposed arm is stored for good and
-- logged once (cohort_assigned: experiment, arm A/B as actually run, device). A profile that did not
-- load keeps it for this session only.
local sessionCohorts: { [Player]: { [string]: string } } = {}
function TelemetryService.CohortAssigned(player: Player, def: Experiments.Def, arm: string)
	local first = false
	if DataService.GetProfile(player) and DataService.IsLoaded(player) then
		DataService.Update(player, function(p)
			p.telemetry.cohorts = p.telemetry.cohorts or {}
			first = Experiments.expose(p.telemetry.cohorts, def, arm)
		end)
	else
		local cohorts = sessionCohorts[player] or {}
		sessionCohorts[player] = cohorts
		first = Experiments.expose(cohorts, def, arm)
	end
	if first then
		TelemetryService.Event(player, "cohort_assigned", 1, {
			def.id,
			Experiments.label(def, arm),
			TelemetryService.Device(player),
		})
	end
end

-- Optional features -------------------------------------------------------------------------

-- A feature's first use ever, kept in profile.telemetry.steps ("feature/<name>", plus
-- "feature_day0/<name>" when it fell on the first visit's UTC day) and logged as feature_first.
-- A profile from before firstSeenAt was kept has no first day, so it is marked but not logged.
local function firstUse(player: Player, feature: string)
	local profile = DataService.GetProfile(player)
	if profile == nil or (not DataService.IsLoaded(player) and not RunService:IsStudio()) then
		return
	end
	local key = `feature/{feature}`
	if profile.telemetry.steps[key] then
		return
	end
	local firstSeenAt = profile.telemetry.firstSeenAt
	local days = if firstSeenAt then Telemetry.day(os.time()) - Telemetry.day(firstSeenAt) else nil
	DataService.Update(player, function(p)
		p.telemetry.steps[key] = true
		if days == 0 then
			p.telemetry.steps[`feature_day0/{feature}`] = true
		end
	end)
	if days ~= nil then
		TelemetryService.Event(player, "feature_first", profile.stats.runs or 0, {
			feature,
			TelemetryService.Device(player),
			Telemetry.sinceFirstVisit(days),
		})
	end
end

-- A player used an optional feature (Config/Telemetry Vocab.Feature): feature_use at most once per
-- player, feature and action every FeatureCooldown seconds, and feature_first on the first use ever.
local featureAt: { [Player]: { [string]: number } } = {}
function TelemetryService.Feature(player: Player, feature: string, action: string)
	local fields: Fields = { feature, action, TelemetryService.Device(player) }
	local ok, why = Telemetry.check("feature_use", fields)
	if not ok then
		warn(`[Telemetry] dropped: {why}`)
		return
	end
	if not connected(player) then
		return
	end
	local now = os.clock()
	local seen = featureAt[player] or {}
	featureAt[player] = seen
	local key = `{feature}|{action}`
	if now - (seen[key] or -math.huge) < T.FeatureCooldown then
		return
	end
	seen[key] = now
	TelemetryService.Event(player, "feature_use", 1, fields)
	task.spawn(firstUse, player, feature)
end

-- The first visit on a later UTC day than the first: came_back once per feature, used on the first
-- day or not, so next-day return can be compared between users and non-users.
local function cameBack(player: Player)
	local profile = DataService.GetProfile(player)
	if profile == nil then
		return
	end
	local firstSeenAt = profile.telemetry.firstSeenAt
	if firstSeenAt == nil or profile.telemetry.steps.came_back then
		return
	end
	if not DataService.IsLoaded(player) and not RunService:IsStudio() then
		return
	end
	local days = Telemetry.day(os.time()) - Telemetry.day(firstSeenAt)
	if days < 1 then
		return
	end
	DataService.Update(player, function(p)
		p.telemetry.steps.came_back = true
	end)
	local gap = Telemetry.returnGap(days)
	local steps = profile.telemetry.steps
	for _, feature in Config.Vocab.Feature do
		local used = if steps[`feature_day0/{feature}`] then "yes" else "no"
		TelemetryService.Event(player, "came_back", 1, { feature, used, gap })
	end
end

-- An INVITE button opened Roblox's invite prompt (UI/Lobby "depot", UI/RunCard "runcard").
function TelemetryService.InvitePrompted(player: Player, source: string)
	TelemetryService.Feature(player, "invite", "used")
	TelemetryService.Event(player, "invite_prompted", 1, {
		source,
		TelemetryService.Device(player),
		experienceOf(player),
	})
end

-- A Hollow's strike attempt on `player` (HollowService): the warning it gave them first, its
-- Stalk/coil time in sight within 36 studs. An opportunity to see it, not proof they did.
function TelemetryService.Tell(player: Player, seconds: number, crewmatesNear: number)
	local current = run
	local participant = current and current.byPlayer[player]
	if current == nil or participant == nil then
		return
	end
	local bucket = Telemetry.tell(seconds)
	local stop = stopNow(current)
	TelemetryService.Event(player, "tell_exposure", round(seconds, 2), {
		bucket,
		Telemetry.crewNear(crewmatesNear),
		stop,
	})
	TelemetryService.Event(player, "tell_cohort", round(seconds, 2), playerFields(participant, bucket))
end

-- The void mist caught a fall past the sinkhole rail (MistService): each one is a bug to chase.
function TelemetryService.MistRescue(player: Player, pingMs: number)
	local current = run
	if current == nil or current.byPlayer[player] == nil then
		return
	end
	local stop = stopNow(current)
	TelemetryService.Event(
		player,
		"mist_rescue",
		round(pingMs, 0),
		{ stop, TelemetryService.Device(player), false }
	)
end

-- A late joiner is on the line (CrewService.SpawnPendingJoiners).
function TelemetryService.RunJoined(player: Player)
	local current = run
	if current then
		participate(current, player, "join_in_progress")
	end
end

-- A crew member went down (CrewService.Eliminate), or left the game while still in the run.
function TelemetryService.Eliminated(player: Player, cause: string)
	local current = run
	local participant = current and current.byPlayer[player]
	if current == nil or participant == nil then
		return
	end
	participant.eliminations += 1
	markSpot(player, `down_{string.lower(cause)}`)
	local stop, since = stopNow(current)
	TelemetryService.Event(
		player,
		"player_eliminated",
		round(since, 1),
		{ cause, stop, heldBy(player, cause) }
	)
	if current.woven and current.split then
		TelemetryService.Event(
			player,
			`{current.split}_eliminated`,
			round(since, 1),
			{ cause, stop, current.woven }
		)
	end
	setOutcome(player, "eliminated")
end

-- A crew member took the stop-five cash-out (CrewService.CashOut, before it forgets them).
function TelemetryService.CashedOut(player: Player)
	TelemetryService.Feature(player, "cashout", "taken")
	local current = run
	local participant = current and current.byPlayer[player]
	if current == nil or participant == nil then
		return
	end
	participant.cashedOut = true
	local minutesIn = (os.clock() - participant.joinedAt) / 60
	TelemetryService.Event(
		player,
		"player_cashed_out",
		round(minutesIn, 2),
		playerFields(participant, tostring(Registry.RunDirector.CashOutStop()))
	)
	setOutcome(player, "cashed_out")
	sendProgress(current, participant)
end

-- A crew member is leaving the game (CrewService's PlayerRemoving, before it forgets them).
function TelemetryService.Left(player: Player, wasAlive: boolean)
	local current = run
	local participant = current and current.byPlayer[player]
	if current == nil or participant == nil then
		return
	end
	if wasAlive then
		TelemetryService.Eliminated(player, "Disconnected")
	end
	sendProgress(current, participant)
end

-- Grabs (HollowService): the grab funnel, and what held a Taken player.
function TelemetryService.Grabbed(player: Player, kind: string)
	local visitor = visitors[player]
	if visitor then
		visitor.lastGrab = { kind = kind, at = os.clock(), escaped = false }
	end
	markSpot(player, `grab_{string.lower(kind)}`)
	milestone(player, "grab", 1)
end

function TelemetryService.Escaped(player: Player)
	local visitor = visitors[player]
	local grab = visitor and visitor.lastGrab
	if grab then
		grab.escaped = true
	end
	milestone(player, "grab", 2)
end

function TelemetryService.Pried(player: Player)
	milestone(player, "pry", 1)
end

-- The client's one-time device report (the ClientReady payload, StateService). Later reports
-- (snapshot resyncs) cannot change it.
function TelemetryService.ReportDevice(player: Player, report: any)
	local visitor = visitors[player]
	if visitor == nil then
		if early[player] == nil and player.Parent == Players then
			early[player] = report or "unknown"
		end
	elseif not visitor.deviceReported then
		visitor.deviceReported = true
		visitor.device = Telemetry.device(report)
		sendTimings(player)
	end
end

-- One client health report (Controllers/HealthController): its own numbers, bucketed here and capped
-- per server, so a bad client costs a few events and nothing else.
function TelemetryService.ClientHealth(
	player: Player,
	fps: number,
	lowFps: number,
	memoryMb: number,
	loadSeconds: number
)
	local visitor = visitors[player]
	if visitor == nil or visitor.healthReports >= T.HealthMaxReports then
		return
	end
	visitor.healthReports += 1
	local device = visitor.device
	local scene = Telemetry.scene(Registry.RunDirector.Phase())
	-- network ping in every scene (recorder only); value in milliseconds
	keep(player, "ping", round(player:GetNetworkPing() * 1000, 0), { scene, device, "-" })
	TelemetryService.Event(player, "client_fps", round(fps, 1), { Telemetry.fps(fps), device, scene })
	TelemetryService.Event(
		player,
		"client_fps_low",
		round(lowFps, 1),
		{ Telemetry.fps(lowFps), device, scene }
	)
	TelemetryService.Event(
		player,
		"client_memory",
		round(memoryMb, 0),
		{ Telemetry.memory(memoryMb), device, scene }
	)
	if loadSeconds > 0 and once(`load|{player.UserId}`) then
		TelemetryService.Event(
			player,
			"client_load",
			round(loadSeconds, 1),
			{ Telemetry.load(loadSeconds), device, entryOf(player) }
		)
	end
end

-- The sink ---------------------------------------------------------------------------------

-- A player who has left keeps their unsent records here until a later flush (the timer or
-- shutdown) lands them, so a leave flush that fails every retry loses nothing.
local function settle(player: Player, visitor: Visitor)
	if not visitor.left then
		return
	end
	if #visitor.buffer.pending > 0 then
		departed[player] = visitor
	else
		departed[player] = nil
	end
end

local function flush(player: Player, visitor: Visitor): boolean
	local store = sinkStore
	if store == nil then
		return true
	end
	if #visitor.buffer.pending == 0 then
		settle(player, visitor)
		return true
	end
	if visitor.flushing then
		-- A flush is already under way (the timer, or shutdown) and a player may be leaving: records
		-- added since its snapshot are flushed by that same call once it ends, so none are stranded.
		visitor.again = true
		return true
	end
	visitor.flushing = true
	inFlight += 1
	local started = os.clock()
	local count = #visitor.buffer.pending
	local snapshot = table.move(visitor.buffer.pending, 1, count, 1, {})
	local key = TelemetrySink.key(serverId, player.UserId)
	if not TelemetrySink.fits(key) then
		-- cannot happen with a checked server id; a bad key would fail every retry, so stop here
		visitor.flushing = false
		inFlight -= 1
		warn(`[Telemetry] sink key too long, records kept in memory: {key}`)
		return false
	end
	local dropped = visitor.buffer.dropped
	local total = dropped
	local ok, err = Retry.run(function()
		return store:UpdateAsync(key, function(old: any)
			local merged, newTotal = TelemetrySink.merge(
				if type(old) == "table" then old else nil,
				snapshot,
				dropped,
				T.SinkMaxRecords
			)
			total = newTotal
			return merged
		end)
	end, T.SinkRetries, T.SinkRetryDelay, task.wait)
	visitor.flushing = false
	inFlight -= 1
	if RunService:IsStudio() and T.StudioPrint then
		print(`[Telemetry] sink flush {count} records in {math.floor((os.clock() - started) * 1000)} ms`)
	end
	if ok then
		TelemetrySink.flushed(visitor.buffer, count, total)
	else
		warn(`[Telemetry] sink flush failed for {key}: {err}`)
	end
	if visitor.again then
		visitor.again = false
		return flush(player, visitor) and ok
	end
	settle(player, visitor)
	return ok
end

function TelemetryService.FlushAll()
	for player, visitor in visitors do
		task.spawn(flush, player, visitor)
	end
	for player, visitor in departed do
		task.spawn(flush, player, visitor)
	end
end

-- Dev `telemetry dump [serverId]`: every sink key of this place (or of one server) as CSV.
-- `telemetry dump v1 [serverId]` reads the schema 1 store (only Studio's short keys ever landed there).
function TelemetryService.Dump(server: string?, legacyServer: string?)
	local legacy = server == "v1"
	local store = sinkStore
	if legacy and store then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(T.SinkLegacyStore)
		end)
		store = if ok then result else nil
	end
	if store == nil then
		print("[Telemetry] the sink is off or its DataStore is unavailable")
		return
	end
	local prefix = if legacy
		then TelemetrySink.legacyPrefix(game.PlaceId, legacyServer)
		else TelemetrySink.prefix(server)
	local pages = store:ListKeysAsync(prefix, 50)
	local keys = 0
	print(TelemetrySink.csvHeader())
	while keys < T.DumpMaxKeys do
		for _, item in pages:GetCurrentPage() do
			local name = (item :: DataStoreKey).KeyName
			local value = store:GetAsync(name)
			if type(value) == "table" then
				for _, row in TelemetrySink.csv(name, value) do
					print(row)
				end
			end
			keys += 1
		end
		if pages.IsFinished then
			break
		end
		pages:AdvanceToNextPageAsync()
	end
	print(`[Telemetry] dumped {keys} key(s); this server is {serverId}`)
end

-- A teleport is about to take these players to another server (CarService: hall to car, car back to
-- the hall), so the export reads the session_ended that follows as a transfer, not a quit. `trace` is
-- the short token sent in the teleport data; the destination keeps it in transfer_in, so the two legs join.
function TelemetryService.Transferring(players: { Player }, to: string, matchId: string?, trace: string?)
	for _, player in players do
		keep(player, "transfer_out", #players, { to, matchId or "none", trace or "none" })
		TelemetryService.Event(player, "train_transfer", 1, { "requested", to })
	end
end

function TelemetryService.TransferFailed(
	player: Player,
	to: string,
	matchId: string?,
	trace: string,
	reason: string
)
	keep(player, "transfer_failed", 1, { to, matchId or "none", trace, reason })
	local stage = if reason == "request_error" then "request_failed" else "init_failed"
	TelemetryService.Event(player, "train_transfer", 1, { stage, to })
end

-- A short opaque token for one teleport (no user id in it).
function TelemetryService.NewTrace(): string
	return string.sub(string.lower((string.gsub(HttpService:GenerateGUID(false), "-", ""))), 1, 10)
end

function TelemetryService.ServerId(): string
	return serverId
end

-- Players ----------------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	local visitor: Visitor = {
		joinedAt = os.clock(),
		device = "unknown",
		deviceReported = false,
		firstVisit = nil,
		visitOffset = 0,
		healthReports = 0,
		timings = {},
		buffer = TelemetrySink.newBuffer(),
		session = string.sub(string.lower((string.gsub(HttpService:GenerateGUID(false), "-", ""))), 1, 12),
		seq = 0,
		flushing = false,
		again = false,
		left = false,
		lastOutcome = nil,
		lastOutcomeAt = nil,
		lastGrab = nil,
		steps = {},
		acts = 0,
		trail = Trail.new(os.clock()),
		trailRows = 0,
		seenCounts = {},
		seenKeys = {},
		preferences = {},
		preferenceRows = 0,
		posTick = 0,
		posRows = 0,
	}
	visitors[player] = visitor
	player:SetAttribute("TelemetryReady", true)
	-- server arrival, before any wait on the profile or device: value is the UTC start (os.time),
	-- fields the place version, this server's role and whether the player came by teleport
	local joinData = player:GetJoinData()
	keep(player, "session_started", os.time(), {
		tostring(game.PlaceVersion),
		if IS_CAR_SERVER then "car" else "hall",
		if joinData and joinData.SourcePlaceId then "teleport" else "direct",
	})
	-- a campaign's launch tag (Ads Manager's advanced join options): which ad brought a direct join
	local launch: any = joinData and joinData.LaunchData
	if type(launch) == "string" and launch ~= "" then
		local tag = string.sub(string.gsub(launch, "[^%w_%-]", ""), 1, 32)
		if tag ~= "" then
			keep(player, "launch_tag", 1, { tag })
		end
	end
	-- how they came and who with (recorder only): followed a friend in, came by an invite, voice chat
	local referred: any = joinData and (joinData :: any).ReferredByPlayerId
	local followed = player.FollowUserId ~= 0
	task.spawn(function()
		local voice = "unknown"
		local found, service = pcall(game.GetService, game, "VoiceChatService")
		if found and service then
			local fine, enabled = pcall(function(): any
				return (service :: any):IsVoiceEnabledForUserIdAsync(player.UserId)
			end)
			if fine then
				voice = if enabled then "voice_on" else "voice_off"
			end
		end
		if connected(player) then
			keep(player, "social", 1, {
				if followed then "followed_friend" else "not_followed",
				if type(referred) == "number" and referred ~= 0 then "invited" else "not_invited",
				voice,
			})
		end
	end)
	-- the arriving end of a CarService teleport: the token its transfer_out kept on the other server
	local data: any = joinData and joinData.TeleportData
	if type(data) == "table" and type(data.trace) == "string" then
		local destination = if IS_CAR_SERVER then "car" else "hall"
		keep(player, "transfer_in", 1, {
			string.sub(data.trace, 1, 16),
			destination,
			if type(data.matchId) == "string" then string.sub(data.matchId, 1, 40) else "none",
		})
		TelemetryService.Event(player, "train_transfer", 1, { "arrived", destination })
	end
	if isTeam(player) then
		keep(player, "team_session", 1, { if RunService:IsStudio() then "studio" else "roster" })
	end
	if early[player] ~= nil then
		TelemetryService.ReportDevice(player, early[player])
		early[player] = nil
	end
	if player.Character then
		timing(player, "control")
	else
		player.CharacterAdded:Once(function()
			timing(player, "control")
		end)
	end
	local profile = DataService.WaitForProfile(player)
	if profile == nil or not connected(player) then
		return
	end
	local first = Telemetry.firstSession(profile.telemetry.visits, profile.stats.runs or 0, IS_CAR_SERVER)
	local joinedAt = os.time() - (os.clock() - visitor.joinedAt)
	if first then
		visitor.visitOffset =
			Telemetry.visitOffset(profile.telemetry.firstSeenAt, joinedAt, T.FirstVisitMaxSeconds)
	end
	visitor.firstVisit = first
	DataService.Update(player, function(p)
		if p.telemetry.visits == 0 then
			p.telemetry.onboarding = first
			p.telemetry.firstSeenAt = math.floor(joinedAt)
		end
		p.telemetry.visits += 1
	end)
	milestone(player, "onboarding", 1) -- joined
	cameBack(player)
	sendTimings(player)
end

local function onPlayerRemoving(player: Player, reason: Enum.PlayerExitReason?)
	early[player] = nil
	sessionCohorts[player] = nil
	hollowSeen[player] = nil
	featureAt[player] = nil
	rated[player] = nil
	local visitor = visitors[player]
	if visitor == nil then
		return
	end
	local experience = experienceOf(player)
	local phase = Registry.RunDirector.Phase()
	local minutes = round((os.clock() - visitor.joinedAt) / 60, 2)
	TelemetryService.Event(player, "session_ended", minutes, { phase, visitor.device, experience })
	local reasonName = if reason then reason.Name else "Unknown"
	if not table.find(Config.Vocab.ExitReason, reasonName) then
		reasonName = "Unknown"
	end
	TelemetryService.Event(player, "session_exit_reason", minutes, { reasonName, phase, visitor.device })
	if visitor.lastOutcome and visitor.lastOutcomeAt then
		TelemetryService.Event(
			player,
			"quit_after_outcome",
			round(os.clock() - visitor.lastOutcomeAt, 1),
			{ visitor.lastOutcome, visitor.device, experience }
		)
	end
	-- the Brass wallet on leaving (recorder only): balance, whether it could buy the cheapest item
	-- not owned yet (saving, or nothing tempts), and how many items are owned
	local profile: any = DataService.GetProfile(player)
	if profile then
		local owned = profile.owned or {}
		local count = 0
		for _ in owned do
			count += 1
		end
		local brass = profile.brass or 0
		keep(player, "wallet", brass, {
			Signals.brass(brass),
			Signals.wallet(brass, Signals.cheapestUnowned(BRASS_PRICES, owned)),
			`owned{count}`,
		})
	end
	trailLeave(player, visitor)
	-- after CrewService's own PlayerRemoving hook has had its turn, keep the records and let go
	visitor.left = true
	task.defer(function()
		flush(player, visitor)
		visitors[player] = nil
	end)
end

-- Crew members off the train for the first time, and timings waiting on a slow device report.
local function poll()
	local current = run
	local phase = Registry.RunDirector.Phase()
	if current then
		-- loot_to_board: the latest boarding after a stop's last loot
		local firstStopOpened = if current.stop == 1
				and current.villageAt == nil
				and current.closedAt == nil
			then current.openAt
			else nil
		for _, participant in current.order do
			local player = participant.player
			local aboard = connected(player) and Registry.CrewService.IsAboard(player)
			if firstStopOpened then
				if aboard and participant.firstStopOff and not participant.firstStopBack then
					participant.firstStopBack = true
					firstStopProgress(participant, "back_aboard", os.clock() - firstStopOpened)
				elseif not participant.firstStopOff and Registry.CrewService.Status(player) == "Afield" then
					participant.firstStopOff = true
					firstStopProgress(participant, "stepped_off", os.clock() - firstStopOpened)
				end
			end
			if aboard and not participant.aboard and participant.lootAt then
				participant.lootToBoard = os.clock() - participant.lootAt
			end
			participant.aboard = aboard
		end
	end
	if current and STOP_PHASES[phase] then
		for _, participant in current.order do
			local player = participant.player
			if
				connected(player)
				and Registry.CrewService.IsAlive(player)
				and not Registry.CrewService.IsAboard(player)
			then
				milestone(player, "onboarding", 3) -- first_off_train
			end
		end
	end
	local now = os.clock()
	for player, visitor in visitors do
		if next(visitor.timings) ~= nil then
			sendTimings(player)
		end
		if not visitor.left and connected(player) then
			trailTick(player, visitor, now)
			posTick(player, visitor, now)
		end
	end
end

function TelemetryService.Init()
	serverId = TelemetrySink.serverId(game.JobId, TelemetrySink.studioId(HttpService:GenerateGUID(false)))
	local wanted = T.SinkEnabled or RunService:IsStudio() or game.PrivateServerId ~= ""
	if wanted then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(T.SinkStore, TelemetrySink.scope(game.PlaceId))
		end)
		if ok then
			sinkStore = result
		else
			warn(`[Telemetry] sink DataStore unavailable: {result}`)
		end
	end
end

function TelemetryService.Start()
	Registry.NetService.Handle("ClientHealth", function(player, fps, lowFps, memoryMb, loadSeconds)
		TelemetryService.ClientHealth(player, fps, lowFps, memoryMb, loadSeconds)
	end)
	Registry.NetService.Handle("FeatureSeen", function(player, feature: string)
		local action = Config.ClientFeatures[feature]
		if action then
			TelemetryService.Feature(player, feature, action)
		end
		if feature == "roblox_menu" then
			TelemetryService.Act(player, "menu_open", "roblox")
		end
	end)
	Registry.NetService.Handle("BoardStep", function(player, step: string)
		local oncePerSession = Config.BoardSteps[step]
		local visitor = visitors[player]
		if oncePerSession == nil or visitor == nil or (oncePerSession and visitor.steps[step]) then
			return
		end
		visitor.steps[step] = true
		keep(player, "board_step", 1, { step, TelemetryService.Device(player) })
		if table.find(Config.Vocab.BoardingProgress, step) then
			TelemetryService.BoardingProgress(player, step)
		elseif table.find(Config.Vocab.RunCardAction, step) then
			runCardAction(player, step)
		end
		if step == "playable" then
			Safe.call("TelemetryService.playable", Registry.LobbyService.Playable, player)
		end
	end)
	-- every prompt anyone triggers (search, pick up, force, repair, talk, ring, board...): one hook
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local action = prompt:GetAttribute("Action")
		local object = if prompt.ObjectText ~= ""
			then prompt.ObjectText
			else (if prompt.Parent then prompt.Parent.Name else "-")
		local name = if type(action) == "string" then action else prompt.ActionText
		TelemetryService.Act(player, "interacted", `{name}|{object}`)
	end)
	-- every UI action that reaches the server (use, drop, buy, upgrade, chest, vote, settings...)
	Registry.NetService.Observe(function(player: Player, remote: string, first: any)
		if not QUIET_REMOTES[remote] then
			TelemetryService.Act(
				player,
				"clicked",
				if first == nil then remote else `{remote}|{short(first)}`
			)
		end
	end)
	Registry.NetService.Handle("Seen", function(player, kind: string, detail: string, value: number)
		TelemetryService.Seen(player, kind, detail, value)
	end)
	Registry.NetService.Handle("RateRun", function(player, good: boolean)
		TelemetryService.RateRun(player, good)
	end)
	-- every Roblox purchase prompt that closes, bought or cancelled (robux_prompt; recorder "robux":
	-- item, result, runs played and minutes into the session)
	local productItem: { [number]: string } = {}
	local productPrice: { [number]: number } = {}
	local passItem: { [number]: string } = {}
	local passPrice: { [number]: number } = {}
	for _, def in Cosmetics.List do
		if def.robux and def.robux.productId then
			productItem[def.robux.productId] = def.id
			productPrice[def.robux.productId] = def.robux.price
		end
		if def.gamePass and def.gamePass.id then
			passItem[def.gamePass.id] = def.id
			passPrice[def.gamePass.id] = def.gamePass.price
		end
	end
	for _, pack in Cosmetics.Packs do
		if pack.robux.productId then
			productItem[pack.robux.productId] = pack.id
			productPrice[pack.robux.productId] = pack.robux.price
		end
	end
	local function robuxClosed(player: Player, item: string?, price: number?, bought: boolean)
		if not connected(player) then
			return
		end
		local id = if item and table.find(Config.Vocab.ShopItem, item) then item else "other"
		local result = if bought then "bought" else "cancelled"
		local profile: any = DataService.GetProfile(player)
		local runs = if profile and profile.stats then profile.stats.runs or 0 else 0
		local visitor = visitors[player]
		local minutes = if visitor then round((os.clock() - visitor.joinedAt) / 60, 1) else 0
		TelemetryService.Event(
			player,
			"robux_prompt",
			price or 0,
			{ id, result, TelemetryService.Device(player) }
		)
		keep(player, "robux", price or 0, { id, result, `runs{runs} min{minutes}` })
	end
	local market = MarketplaceService :: any
	market.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, bought: boolean)
		local player = Players:GetPlayerByUserId(userId)
		if player then
			robuxClosed(player, productItem[productId], productPrice[productId], bought)
		end
	end)
	market.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, bought: boolean)
		robuxClosed(player, passItem[passId], passPrice[passId], bought)
	end)
	-- server script errors (recorder only, on the first player in the server, capped per server)
	local serverErrors = 0
	ScriptContext.Error:Connect(function(message: string, _trace: string, source: Instance?)
		local player = next(visitors)
		if player == nil or serverErrors >= S.ServerErrorCap then
			return
		end
		serverErrors += 1
		keep(player, "server_error", 1, {
			if source then Signals.id(source.Name) else "none",
			Signals.id(string.sub(message, 1, 120)),
			whereNow(),
		})
	end)
	Registry.NetService.Handle("InputSummary", function(player, turn, jumps, taps, keys, away)
		TelemetryService.InputSummary(player, turn, jumps, taps, keys, away)
	end)
	Registry.NetService.Handle("StopCues", function(player, bells, whistles, breaths)
		TelemetryService.StopCues(player, bells, whistles, breaths)
	end)
	DataService.SaveFailed:Connect(function(player: Player, kind: string, reason: string, value: number)
		Safe.call("Telemetry.SaveFailed", TelemetryService.SaveFailed, player, kind, reason, value)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Registry.RunDirector.PhaseChanged:Connect(function(phase: string, previous: string)
		Safe.call("Telemetry.phase", onPhase, phase, previous)
	end)
	task.spawn(function()
		while true do
			task.wait(T.PollSeconds)
			Safe.call("Telemetry.poll", poll)
		end
	end)
	task.spawn(function()
		while true do
			task.wait(T.SinkFlushSeconds)
			Safe.call("Telemetry.flush", TelemetryService.FlushAll)
		end
	end)
	game:BindToClose(function()
		TelemetryService.FlushAll()
		task.wait() -- let every flush start
		local deadline = os.clock() + T.ShutdownWaitSeconds
		local retried = false
		while os.clock() < deadline do
			if inFlight == 0 then
				if retried or next(departed) == nil then
					break
				end
				-- one more try for players whose leave flush failed while shutdown began
				retried = true
				TelemetryService.FlushAll()
				task.wait()
			end
			task.wait(0.1)
		end
	end)
	if RunService:IsStudio() then
		print(`[Telemetry] server {serverId}; sink {if sinkStore then "on" else "off"}`)
	end
end

return TelemetryService

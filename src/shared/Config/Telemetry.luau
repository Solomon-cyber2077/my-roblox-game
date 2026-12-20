--!strict
--[[
	Telemetry vocabulary (docs/FINAL-DESIGN.md Design step 0). Services/TelemetryService is the only caller
	of AnalyticsService; Logic/Telemetry checks every custom field against these lists before a call.
	Each event has three string slots (CustomField01..03); `false` leaves a slot unused. Every list is
	frozen and bounded, so each event stays under Roblox's 8,000 field combinations
	(tests/Telemetry.spec). Event and funnel names are fixed here: none is built at run time.
]]

local Config = script.Parent
local Cosmetics = require(Config.Cosmetics)
local Stations = require(Config.Stations)
local Tuning = require(Config.Tuning)

local function list(values: { string }): { string }
	return table.freeze(values)
end

local function stops(): { string }
	local out = { "pre" } -- before the first stop opens: never a made-up stop number
	for n = 1, Tuning.Run.StationCount do
		table.insert(out, tostring(n))
	end
	table.insert(out, "between") -- on the line after a stop resolved, before the next one opens
	table.insert(out, "village") -- the Emergency Village: between stops, not one of them
	return table.freeze(out)
end

-- every cosmetic and pack id, Roblox Plus, and "other" (an id the catalog no longer lists)
local function shopItems(): { string }
	local out = {}
	for _, def in Cosmetics.List do
		table.insert(out, def.id)
	end
	for _, pack in Cosmetics.Packs do
		table.insert(out, pack.id)
	end
	table.insert(out, "plus")
	table.insert(out, "other")
	return table.freeze(out)
end

local Vocab = table.freeze({
	Device = list({ "phone", "tablet", "desktop", "console", "unknown" }),
	Experience = list({ "first_run", "returning", "team" }),
	CrewSize = list({ "1", "2", "3", "4" }),
	RunTier = list({ "1", "2", "3", "4", "5" }), -- Difficulty.RunTier.Max
	TutorialTier = list({ "0", "1", "2", "3" }),
	RouteLength = list({ "short", "long", "first" }),
	Stop = stops(),
	Archetype = Stations.Order,
	StopOutcome = list({ "cleared", "wiped", "derailed", "aborted", "cashedout" }),
	RunOutcome = list({ "victory", "wiped", "derailed", "aborted", "cashedout" }),
	-- a player's own end of a run: rode the line to its last stop, went down (any cause), or the run ended
	-- around them still standing (derailed, aborted)
	PlayerOutcome = list({ "victory", "eliminated", "derailed", "aborted", "cashed_out" }),
	Bell = list({ "none", "all", "half" }),
	Cause = list({
		"LeftBehind",
		"Taken",
		"Smothered",
		"Fell",
		"Wrecked",
		"Stranded",
		"Disconnected",
		"Other",
	}),
	HeldBy = list({ "Stalker", "Crawler", "Brute", "none" }),
	TellBucket = list({ "0", "0-1.5", "1.5-3", "3+" }),
	CrewNear = list({ "0", "1", "2+" }),
	GraspResult = list({ "caught", "missed", "window", "state", "occupied" }),
	SecondsLeft = list({ "<1", "1-2", "2+" }),
	RunDuration = list({ "<20", "20-30", "30-40", "40-50", "50+" }), -- minutes
	DoorsOpen = list({ "<90", "90-150", "150-210", "210+" }), -- seconds
	Phase = list({
		"Lobby",
		"Countdown",
		"Boarding",
		"Junction",
		"Cruise",
		"Arrival",
		"Dwell",
		"LastCall",
		"Departure",
		"RunEnd",
	}),
	Milestone = list({ "control", "run_start", "first_stop", "first_hollow_seen" }),
	Entry = list({ "hall", "car", "join_in_progress" }),
	BoardingProgress = list({ "playable", "door_seen", "start_pressed", "start_accepted", "car_boarded" }),
	TransferStage = list({ "requested", "arrived", "request_failed", "init_failed" }),
	TransferDestination = list({ "hall", "car" }),
	FirstStopProgress = list({ "doors_open", "stepped_off", "looted", "back_aboard" }),
	RunCardAction = list({ "card_seen", "again_tap", "again_tap_early", "again_tap_ineligible", "accepted" }),
	TutorialChoice = list({ "ride_along", "skipped" }),
	ExitReason = list({ "Unknown", "PlatformKick", "CreatorKick" }),
	InviteSource = list({ "depot", "runcard" }),
	Scene = list({ "hall", "train", "stop" }), -- where a client health report was taken
	VoteResult = list({ "majority", "tie", "none" }), -- how a junction ballot was decided (Logic/Vote.result)
	Turnout = list({ "none", "some", "all" }), -- valid votes against crew able to vote at the close
	FpsBucket = list({ "<15", "15-25", "25-30", "30-45", "45-58", "58+" }),
	MemoryBucket = list({ "<800", "800-1200", "1200-1600", "1600-2200", "2200-3000", "3000+" }), -- MB
	LoadBucket = list({ "<5", "5-10", "10-20", "20-30", "30-60", "60+" }), -- seconds
	ExperimentId = list({ "E1", "E2" }), -- Config/Experiments
	Arm = list({ "A", "B" }), -- an experiment's arms[1], arms[2]
	-- which save went wrong (Services/DataService): the profile load, the two-minute autosave, a save
	-- asked for now, the save on leaving, the save at server shutdown
	SaveKind = list({ "load", "autosave", "now", "leave", "shutdown" }),
	-- error: every retry failed; refused: a newer session owns the profile; takeover: the load took
	-- over a lock an earlier session never released (its last save may not have landed)
	SaveReason = list({ "error", "refused", "takeover" }),
	-- warning and threat sounds a player's own client played at a stop (Controllers/HealthController):
	-- the departure bell (the T-30 warning or a rung bell), the T-10 whistle, a stalking Hollow's breath
	Cue = list({ "bell", "whistle", "breath" }),
	Supply = list({ "coal", "parts" }), -- the train's shared stores (Logic/Ledger)
	-- optional features a player can use or ignore (feature_use, feature_first, came_back): the
	-- to-do ranking reads reach, repeat use and next-day return of users against non-users from these
	Feature = list({
		"quest", -- NPC errands (NpcService)
		"npc_talk", -- talking to a resident
		"outfitter", -- the Outfitter screen
		"shop", -- a Brass purchase
		"cosmetics", -- a cosmetic equipped
		"workbench", -- the Workbench screen and its upgrades
		"hull_repair", -- Workbench "Repair hull"
		"crew_chest", -- stowing in or taking from the crew chest
		"cashout", -- the stop-five cash-out (offered minus taken = rode on)
		"route_vote", -- a junction ballot vote
		"line_vote", -- the hall's Short/Long line vote
		"run_tier", -- the host picked a run tier
		"seat", -- sat on a hall or train seat
		"spectate", -- switched who to watch after going down
		"train_cam", -- the train camera
		"settings", -- changed a setting
		"invite", -- opened the invite prompt
		"ping", -- the crew ping
		"ticket_book", -- the ticket book screen
		"ledger", -- the ledger screen
		"again", -- AGAIN on the run card
		"stoking", -- a shovelful on the firebox (Logic/Stoking)
		"fall_rescue", -- a tutorial-run fall put back on solid ground (CrewService)
		"auto_start", -- a first visit readied by the hall after sitting idle (LobbyService)
		"tutorial_replay", -- asked Mrs. Pell at the tea room for the tutorial ride (TutorialService.Replay)
		"roblox_menu", -- the Roblox menu, where Leave is (Controllers/HealthController)
	}),
	FeatureAction = list({
		"opened",
		"accepted",
		"finished",
		"abandoned",
		"bought",
		"equipped",
		"used",
		"offered",
		"taken",
		"changed",
	}),
	SinceFirstVisit = list({ "0", "1-6", "7+" }), -- days from a player's first visit to a first use
	UsedFirstDay = list({ "yes", "no" }),
	ReturnGap = list({ "1", "2-6", "7+" }), -- days from the first visit to the first visit on a later day
	ShopItem = shopItems(),
	PromptResult = list({ "bought", "cancelled" }), -- how a Roblox purchase prompt closed
	Rating = list({ "up", "down" }), -- the run card's "good run?"
})

export type EventDef = { fields: { string | false } }

local function event(f1: string | false, f2: string | false, f3: string | false): EventDef
	return table.freeze({ fields = table.freeze({ f1, f2, f3 }) })
end

-- Event name -> the vocabulary of each custom field (Design step 0's table, then A.4's additions).
local Events: { [string]: EventDef } = table.freeze({
	run_started = event("CrewSize", "RunTier", "TutorialTier"),
	run_joined = event("Device", "Experience", "CrewSize"),
	stop_resolved = event("Stop", "StopOutcome", "Bell"),
	stop_archetype = event("Stop", "Archetype", "CrewSize"),
	stop_timing = event("Stop", "DoorsOpen", "CrewSize"),
	-- the woven split (Config/Woven): a twin's rows, tagged with the base stop it replaces ...
	woven_stop = event("Stop", "Archetype", "StopOutcome"),
	woven_downs = event("Stop", "Archetype", "CrewSize"),
	woven_close_calls = event("Stop", "Archetype", "CrewSize"),
	woven_loot_to_board = event("Stop", "Archetype", "Device"),
	woven_eliminated = event("Cause", "Stop", "Archetype"),
	-- ... and the same rows for the half kept old, to set beside them
	old_stop = event("Stop", "Archetype", "StopOutcome"),
	old_downs = event("Stop", "Archetype", "CrewSize"),
	old_close_calls = event("Stop", "Archetype", "CrewSize"),
	old_loot_to_board = event("Stop", "Archetype", "Device"),
	old_eliminated = event("Cause", "Stop", "Archetype"),
	player_stop_resolved = event("Stop", "Device", "Experience"),
	player_eliminated = event("Cause", "Stop", "HeldBy"),
	tell_exposure = event("TellBucket", "CrewNear", "Stop"),
	tell_cohort = event("TellBucket", "Device", "Experience"),
	grasp = event("GraspResult", "SecondsLeft", "Device"),
	grasp_shortfall = event("GraspResult", "SecondsLeft", "Device"),
	grasp_reach = event("GraspResult", "SecondsLeft", "Device"),
	grasp_press_offset = event("GraspResult", "SecondsLeft", "Device"),
	mist_rescue = event("Stop", "Device", false), -- value: ping in ms (MistService)
	run_ended = event("RunOutcome", "CrewSize", "RunDuration"),
	run_progress = event("RunOutcome", "CrewSize", "RouteLength"),
	player_run_outcome = event("PlayerOutcome", "Device", "Experience"),
	player_progress = event("Device", "Experience", "CrewSize"),
	again_pressed = event("RunOutcome", "Device", "Experience"),
	boarding_progress = event("BoardingProgress", "Device", "Entry"), -- seconds since this server's join
	train_transfer = event("TransferStage", "TransferDestination", false), -- one count per rider and stage
	first_stop_progress = event("FirstStopProgress", "Device", "Experience"), -- seconds since doors opened
	run_card_action = event("RunCardAction", "Device", "Experience"),
	tutorial_choice = event("TutorialChoice", "Device", false),
	session_ended = event("Phase", "Device", "Experience"),
	session_exit_reason = event("ExitReason", "Phase", "Device"), -- same duration as session_ended
	quit_after_outcome = event("PlayerOutcome", "Device", "Experience"),
	first_session_timing = event("Milestone", "Device", "Entry"),
	cohort_assigned = event("ExperimentId", "Arm", "Device"),
	invite_prompted = event("InviteSource", "Device", "Experience"),
	-- stop 1's scripted sighting on a first run: each player's line-of-sight seconds (Design step 5, E2)
	sighting_exposure = event("TellBucket", "Device", "Experience"),
	-- a player took the stop-five cash-out (Logic/CashOut); value: minutes in the run
	player_cashed_out = event("Stop", "Device", "Experience"),
	-- the client health report (Controllers/HealthController); values: frames a second, MB, seconds
	client_fps = event("FpsBucket", "Device", "Scene"), -- average over the report's window
	client_fps_low = event("FpsBucket", "Device", "Scene"), -- the window's worst whole second
	client_memory = event("MemoryBucket", "Device", "Scene"),
	client_load = event("LoadBucket", "Device", "Entry"), -- once per server
	-- a junction ballot with a real choice closed (RouteService); value: seconds from opening to the last
	-- counted vote (0 with none); the stop is the one the ballot leads to
	route_vote = event("Stop", "VoteResult", "Turnout"),
	-- a profile load or save failed (DataService); value: the attempts it made (lock age in seconds for
	-- a takeover)
	save_failed = event("SaveKind", "SaveReason", "Device"),
	-- once per player, cue and stop, sent when the stop's departure ends; value: times it played
	-- (breath: Hollows heard)
	stop_cues = event("Stop", "Cue", "Device"),
	-- seconds from a player's last loot at a stop to their last boarding before it left
	loot_to_board = event("Stop", "Device", "Experience"),
	-- once per run and stop, as the train pulls away: value is the coal or parts it carries on
	stop_supply = event("Stop", "Supply", "CrewSize"),
	-- a player used an optional feature (TelemetryService.Feature, one per player, feature and action
	-- every FeatureCooldown seconds)
	feature_use = event("Feature", "FeatureAction", "Device"),
	-- the first time ever a player used a feature; value: runs they had played before it
	feature_first = event("Feature", "Device", "SinceFirstVisit"),
	-- once per player, on their first visit on a later UTC day than their first: one per feature,
	-- saying whether they used it on that first day
	came_back = event("Feature", "UsedFirstDay", "ReturnGap"),
	-- a Roblox purchase prompt closed (product, pass or Plus); value: the item's listed Robux price.
	-- Bought against cancelled per item is the shop's clearest "too dear" signal.
	robux_prompt = event("ShopItem", "PromptResult", "Device"),
	-- the run card's "good run?" (Logic/Signals.askRating); value: the run's minutes
	run_rating = event("Rating", "Device", "Experience"),
})

-- Boarding and run-card signals reported by the client (remote BoardStep).
-- Step -> true when the raw board_step record is kept once per server session.
local BoardSteps: { [string]: boolean } = table.freeze({
	door_seen = true, -- a car's Board prompt came into range
	start_pressed = true, -- START (ready) pressed in the hall
	playable = true, -- the loading screen lifted: the player can move (its time against the join row)
	card_seen = false, -- the run card showed
	again_tap = false, -- AGAIN tapped and sent
	again_tap_early = false, -- AGAIN tapped before the card settled (ignored)
	again_tap_ineligible = false, -- AGAIN tapped by a player not on the ended run (ignored)
})

-- Features the client reports itself (remote FeatureSeen): only screens and cameras the server never
-- sees open. Feature -> its action.
local ClientFeatures: { [string]: string } = table.freeze({
	outfitter = "opened",
	workbench = "opened",
	spectate = "used",
	train_cam = "used",
	ticket_book = "opened",
	ledger = "opened",
	-- the Roblox menu (Leave lives there): every open is also an act, to tell a quit from a lost connection
	roblox_menu = "opened",
})

-- Funnel name -> its step names, in order. `onboarding` goes through LogOnboardingFunnelStepEvent;
-- the rest through LogFunnelStepEvent with a server-made session id kept in the profile. A player
-- may pry without ever being grabbed, so grab and pry are separate funnels.
local Funnels: { [string]: { string } } = table.freeze({
	onboarding = list({ "joined", "first_board", "first_off_train", "survived_stop1", "reached_stop3" }),
	grab = list({ "first_grab", "first_escape" }),
	pry = list({ "first_pry" }),
	replay = list({ "first_run_ended", "second_run_started" }),
	tutorial = list({
		"welcome_shown",
		"ride_along",
		"leak_sealed",
		"stepped_off",
		"tip_Loot",
		"tip_Light",
		"tip_Edge",
		"bell_rung",
		"finished",
	}),
})

-- Brass through LogEconomyEvent: transaction types (Enum.AnalyticsEconomyTransactionType names) and SKUs.
local Economy = table.freeze({
	Currency = "Brass",
	Sources = table.freeze({ run_payout = "Gameplay", stop_payout = "Gameplay", milestone = "Gameplay" }),
	SinkType = "Shop", -- a Brass purchase; its SKU is the catalog item id (Config/Cosmetics)
})

-- Upper edges of the duration buckets, matching the Vocab lists above (a value on an edge goes up).
local Buckets = table.freeze({
	RunMinutes = table.freeze({ 20, 30, 40, 50 }),
	DoorsOpenSeconds = table.freeze({ 90, 150, 210 }),
	TellSeconds = table.freeze({ 1.5, 3 }), -- 0 exactly is its own bucket
	SecondsLeft = table.freeze({ 1, 2 }),
	Fps = table.freeze({ 15, 25, 30, 45, 58 }),
	MemoryMb = table.freeze({ 800, 1200, 1600, 2200, 3000 }),
	LoadSeconds = table.freeze({ 5, 10, 20, 30, 60 }),
	SinceFirstVisitDays = table.freeze({ 1, 7 }),
	ReturnGapDays = table.freeze({ 2, 7 }),
	CrewNearStuds = 20,
})

return table.freeze({
	Vocab = Vocab,
	Events = Events,
	Funnels = Funnels,
	ClientFeatures = ClientFeatures,
	BoardSteps = BoardSteps,
	Economy = Economy,
	Buckets = Buckets,
	MaxCombinations = 8000, -- Roblox's limit per custom event
	-- player signals kept in the recorder only (Services/TelemetryService, Logic/Signals)
	Signals = table.freeze({
		PositionEverySeconds = 3, -- hall and stop position samples (the heatmaps)
		PositionMinStuds = 2, -- kept when moved this far since the last kept sample ...
		PositionMaxSeconds = 15, -- ... or this long went by
		PositionCap = 600, -- per server session (with downs, grabs and loot spots); keeps room under SinkMaxRecords
		ZoneStuds = 14, -- the hall zone is the nearest prompt within this range, else "floor"
		FearSeconds = 5, -- after a Hollow is first seen: how far the player moved in this long
		ServerErrorCap = 30, -- server script errors kept per server
		SignStuds = 45, -- a tracked sign counts as seen within this range, on screen, unblocked ...
		SignSeconds = 1, -- ... for this long
		ChatWindowSeconds = 30, -- the client's chat count goes up once per window (only if it sent any)
		-- the Roblox notification opt-in after a "good run" yes: off until notifications can be sent
		-- (a template on Creator Hub and a sender); Controllers/SeenController
		NotifyOptIn = false,
		-- what the client watches for on screen (Controllers/SeenController): instance names
		Signs = table.freeze({
			"DepartureBoard",
			"OutfitterPrompt",
			"LedgerPrompt",
			"SuppliesPrompt",
			"RouteBoard",
			"DisplayTrain",
			"StormWindow",
		}),
	}),
})

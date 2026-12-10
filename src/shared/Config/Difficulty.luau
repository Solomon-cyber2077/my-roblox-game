--!strict
--[[
	Difficulty curve constants. Each pair is { atD0, atD1 } and is interpolated
	linearly by the station difficulty D in [0, 1]. Logic/DifficultyModel is the
	only reader; the production blueprint quotes these numbers.

	Base curve:  R(n) = Start + Span * ((n - 1) / (N - 1)) ^ Exponent
	Station D:   D = clamp(R(n) + TierOffset[tier] + RunTier offset, 0, 1)

	RunTier is the opt-in run difficulty the host picks in the lobby (Logic/RunTier).
	Tier 1 adds nothing; each tier above 1 adds OffsetPerTier to every stop's D and
	BrassBonusPerTier to the run's Brass. Winning at tier N unlocks N + 1, up to Max.
]]

local Tutorial = require(script.Parent.Tutorial)

return table.freeze({
	Base = table.freeze({ Start = 0.08, Span = 0.80, Exponent = 1.4 }),
	TierOffset = table.freeze({ -0.08, 0, 0.10 }),
	RunTier = table.freeze({
		Default = 1,
		Max = 5,
		OffsetPerTier = 0.06,
		BrassBonusPerTier = 0.20,
		LobbyRefreshSeconds = 1,
	}),

	--[[
		The stop's clock (fix pass part 3): the doors stay open for
		  (Search(D) + PerBuildingTile x building tiles, capped) x the archetype's dwellMultiplier
		  + the walk to the far corner and back at a jog x WalkMargin
		  + PerStop for every stop after the first.
		The far corner is (half the length - Stations.Reach.DoorHalfSpan + the depth) x Detour,
		so a bigger stop gets more time; tests/StationReach.spec checks the real farthest loot
		of every layout fits in it.
	]]
	StopClock = table.freeze({
		WalkReference = 30,
		Search = table.freeze({ 80, 60 }), -- seconds, D0 -> D1
		PerBuildingTile = 0.5,
		BuildingTileCap = 90,
		WalkMargin = 1.4,
		Detour = 1.2,
		PerStop = 3,
	}),

	FogStartU = table.freeze({ 0.45, 0.15 }), -- share of the dwell before the fog front moves
	FogEndFraction = table.freeze({ 0.45, 0.10 }), -- clear depth left past the safe strip at departure
	FogGamma = table.freeze({ 1.6, 1.2 }), -- >1 means the fog accelerates toward Last Call
	FogDps = table.freeze({ 6, 14 }),

	CollapseLag = table.freeze({ 14, 8 }), -- seconds the collapse front trails the fog front
	CollapseWarn = table.freeze({ 2.2, 1.2 }), -- telegraph length before a slab falls
	CollapseJitter = 8, -- studs of per-slab noise on the collapse line

	SpawnInterval = table.freeze({ 14, 6 }), -- seconds between Hollow spawns at the start of the ramp
	SpawnRamp = 2.5, -- spawn rate multiplier reached at departure: 1 + SpawnRamp
	FirstSpawnU = table.freeze({ 0.40, 0.15 }),
	-- Feeds HazardParams.hollowCap's "any Hollows here at all" test; the count itself is Threat below.
	HollowCap = table.freeze({ Base = 1, PerDifficulty = 5, PerExtraCrew = 0.6, Max = 16 }),
	-- Sleeping Hollow target is ceil(actual building tiles / TilesPerSleeper), with clearance and retry budget.
	Sleepers = table.freeze({ TilesPerSleeper = 6, Clearance = 2, AttemptsPerSleeper = 24 }),
	-- Wanderer delay in seconds after doors open, interpolated from easiest to hardest stop.
	WandererDelay = table.freeze({ 18, 10 }),
	HollowWalk = table.freeze({ 11, 14 }),
	HollowChase = table.freeze({ 25, 26 }), -- between the crew's walk (21) and sprint (31)
	HollowDamage = table.freeze({ 25, 40 }), -- was { 20, 32 } (+25%)
	-- how often each kind of Hollow comes
	HollowKinds = table.freeze({
		Stalker = table.freeze({ 1, 0.55 }),
		Crawler = table.freeze({ 0.18, 0.32 }),
		Brute = table.freeze({ 0.04, 0.2 }),
	}),
	-- the giant Brute's late return (Tuning.BruteRemake.Returns): the first Long Line level of the run it can come at
	-- (Logic/ReachIn.returns reads the level, so the Short Line's stops 4 and 5 count as levels 6 and 8). Level 5
	-- at every difficulty: owner 2026-11-18 ("yes" to an earlier stop and a Short Line rule for the Test Launch);
	-- in the playtest simulator [sim] about 28% of Long and 43% of Short runs then meet him (stop 6: 11% and 0%)
	BruteReturn = table.freeze({
		FirstStop = table.freeze({ 5, 5 }),
	}),
	-- bigger stops take longer and hold more Hollows: per tile of enterable building
	SizeCapPerTile = 0.025, -- Hollow cap multiplier added per building tile
	SizeCapTiles = 48, -- at most this many tiles count toward the cap

	DepartureAccel = table.freeze({ 4, 6 }), -- studs per second squared
	ChaseWindow = table.freeze({ 7, 5 }), -- seconds the boarding volume stays live while pulling out

	LootMultiplier = table.freeze({ 1.0, 1.35 }), -- container count scaling

	--[[
		Fix pass part 2: the one table for grabs, the threat curve, the tutorial, post-grab
		protection, skill checks, the hull and its leaks. Every number here is a first draft
		for the owner to tune; the specs (tests/Part2Config.spec and the per-system specs)
		check the rules they must keep.
	]]

	-- How hard Hollows press, not how fast they run (HollowChase above stays between the
	-- crew's jog and sprint): how far they notice you, how long they keep after you once
	-- they lose sight of you, and how soon they strike again.
	Aggression = table.freeze({
		SightRange = 118.75, -- studs a Hollow can see crew (was 95: +25%)
		AwarenessRange = 37.5, -- studs it senses crew without line of sight (was 30: +25%)
		Persistence = 5.2, -- seconds it keeps hunting where it last saw you (was 4: +30%)
		StrikeCooldown = 0.72, -- seconds from one strike's start to the next (was 0.9: -20%)
		-- Breaking sight shakes it off (owner, 11-10: "players should be able to escape for a bit if
		-- they break line of sight"). The one it hunts is sensed through walls only this close; out
		-- of sight beyond it, it searches where it saw them last and then gives up.
		CloseSense = 10, -- studs: it hears its own prey through a wall only this near
		LostGrace = 10, -- seconds after it loses someone before it can sense them again unseen
	}),

	-- The Stalk state's commit rules (Logic/Stalk, docs/FINAL-DESIGN.md Design step 2, FIXED), D0 -> D1.
	-- Distances fixed by the design (the band, facing, the guard) live in Tuning.Stalk.
	Stalk = table.freeze({
		MinStalkSeconds = table.freeze({ 4, 1.5 }), -- before any timed commit
		MaxStalkSeconds = table.freeze({ 12, 6 }), -- runs while faced and overrides facing
		BackTurnedSeconds = table.freeze({ 2.5, 1 }), -- uninterrupted not-facing time that commits
		CommitRange = table.freeze({ 12, 16 }), -- studs: closer than this commits at once
		AloneRadius = table.freeze({ 14, 14 }), -- studs: no crewmate this near counts as alone
	}),

	-- What a hold does to you (Logic/Grab), carried over from round 2.
	GrabDamage = table.freeze({
		DpsShare = 0.6, -- damage per second held, as a share of the stop's hollowDamage
		MaxBiteShare = 0.35, -- no single bite takes more than this share of MaxHealth
		PinDpsShare = 0.5, -- a Brute pin's damage per second, as a share of hollowDamage
		BruteCrush = 1.2, -- the Brute's damage scale (Tuning.HollowKinds.Brute.crush)
	}),

	-- How many Hollows a stop holds (Logic/HollowBudget, Logic/Threat): sleepers, fog spawns
	-- and the wanderer all count. The full count by players in the run, reached at
	-- FullAtStop; stop 1 gets StartShare of it, rising in even steps, never below Minimum.
	-- The crew rides at its least experienced player's tutorial tier (Config/Tutorial).
	Threat = table.freeze({
		FullByCrew = table.freeze({ 3, 4, 5, 6 }), -- 1, 2, 3, 4 players
		SleeperShare = 0.5, -- at most this share may start asleep in buildings
		StartShare = 0.35,
		FullAtStop = 7,
		Minimum = 1,
	}),

	-- After you break free (Logic/Threat.protection): no Hollow can grab you for `immunity`
	-- seconds, and with `stagger` the one that held you is stunned and shoved away. The row
	-- with the highest fromStop at or below the stop applies.
	PostGrab = table.freeze({
		Schedule = table.freeze({
			table.freeze({ fromStop = 1, immunity = 5, stagger = true }),
			table.freeze({ fromStop = 3, immunity = 4, stagger = true }),
			table.freeze({ fromStop = 5, immunity = 3, stagger = true }),
			table.freeze({ fromStop = 7, immunity = 2, stagger = false }),
		}),
		StaggerSeconds = 1.5,
		StaggerPush = 16, -- studs per second the staggered Hollow is shoved back at first, easing off
	}),

	-- Breaking a hold (Logic/SkillCheck): a marker crosses a bar past a sliding zone; Space (gamepad A, or the
	-- on-screen button) with the needle in the zone is a hit. The server picks every check
	-- and judges every press.
	SkillCheck = table.freeze({
		Required = 3, -- progress that frees you: a good hit is 1
		GreatBonus = 0.5, -- a great hit adds this on top
		MissCost = 0.5, -- a miss (early, late or no press) takes this much back
		MissClock = 1.5, -- and brings the grab's finish this many seconds closer
		FirstDelay = 1.1, -- no check appears sooner than this after the grab
		Gap = table.freeze({ 0.45, 0.9 }), -- seconds from one check's end to the next one
		SweepSeconds = 1.25, -- one turn of the needle; a check nobody presses ends after one turn
		LeadDegrees = table.freeze({ 110, 230 }), -- the zone starts this far ahead of the needle
		ZoneByStop = table.freeze({ 70, 64, 58, 52, 47, 42, 38 }), -- zone width by stop, the last for later stops
		ZoneDrift = 85, -- degrees a second the zone slides along the bar (bouncing off its ends)
		GreatShare = 0.2, -- the great zone (the white block): this share of the zone, at its centre
		LatencyBase = 0.05, -- seconds of press tolerance on top of half the player's round-trip ping
		LatencyMax = 0.2, -- never more tolerance than this
		-- a touch press is stamped this much earlier: the screen reports a tap late (digitiser and
		-- frame), so the marker the player saw was already past it. The server still clamps the
		-- stamp within LatencyMax of arrival, so this cannot buy more than the tolerance allows.
		-- 0.04 still left phone players tapping before the marker reached the zone (owner's phone run,
		-- 12-04: "i have to click before it reaches the bar"); phone touch-to-engine is ~80-120 ms.
		-- 0.1 (with two frames of FrameLead) moved every phone tap ~0.17 s back, about 50 degrees of the marker:
		-- once PressReach trusted the whole stamp (12-04), a tap with the marker in the zone was judged before it
		-- and missed every time (owner's phone run, 12-05: "i clearly hit the press button right, every time, and
		-- it missed"). The grab check now stamps the frame the player saw, so this is the digitiser alone
		TouchLead = 0.03,
		-- every press is also stamped one frame earlier: the marker the player timed it against was
		-- drawn a frame ago, which is ~7 ms at 144 fps and ~36 ms on a 28 fps phone (the bot playtests'
		-- phone grab gap). Capped; the server's LatencyMax clamp still bounds any stamp
		FrameLead = 1, -- frames: the drawn marker is a frame old and the screen shows it a frame later
		FrameLeadMax = 0.04, -- seconds
		-- a claimed press time is trusted this far back from its arrival, whatever the ping reads. A ping
		-- based reach swung with every phone Wi-Fi spike, so the same perfect tap landed Good one time and
		-- Miss the next (owner's phone run, 12-04: "skill check fluctuates in accuracy")
		PressReach = 0.45,
		-- a slow frame (under 30 fps) hides where the marker was between two drawn frames: a press made while
		-- one picture stayed up is judged over that frame's span, up to this (owner's runs, 12-08 and 12-09:
		-- frame drops made the skill check miss). A smooth frame gets nothing extra.
		FrameSpanFrom = 1 / 30,
		FrameSpanMax = 0.15,
		MinPressGap = 0.12, -- presses closer together than this are ignored
		FinishByStop = table.freeze({ 12, 11.5, 11, 10.5, 10, 9.5, 9 }), -- the grab clock by stop
		FinishMargin = 1, -- the clock always exceeds the time the minimum checks need by this
		-- one crewmate's tear at the Hollow: ~3 s to free a victim alone at a real mash (~4 presses a second).
		-- Was 0.14 (22 presses), which a held victim's missed checks undid faster than one helper could pry
		PryProgress = 0.25,
	}),

	-- The hull (Logic/Ledger, Logic/Leaks, Services/BreakdownService).
	Hull = table.freeze({
		Floor = 1, -- it never drains below this by itself: reaching it is a breakdown
		StarvingPerSecond = 3, -- an empty firebox, while the train is moving
		RepairParts = 2, -- Workbench "Repair hull": parts per repair
		RepairAmount = 10, -- hull per repair
		Tiers = table.freeze({ Creak = 75, Flicker = 50, Emergency = 25 }), -- hull % effects start at
		MarkersOffBoost = 1.4, -- hull-tier and leak world cues this much stronger with markers off
	}),

	-- Steam leaks (Logic/Leaks). A leak drains hull only while the train is moving; its rate
	-- is set so one left alone costs OneLeakTrip % over a trip, whatever the trip's length.
	Leaks = table.freeze({
		OneLeakTrip = 14, -- % hull one unattended leak costs over its trip (three cost ~39%)
		Growth = 0.5, -- severity added per trip-length of travel it is ignored (1 to 1.5 in one trip)
		MaxSeverity = 2,
		FirstShare = 0.1, -- the first leak bursts this far into a trip
		Spacing = 0.05, -- each further one this much later
		Jitter = 0.02, -- plus or minus, per leak
		ExpectedPerTrip = table.freeze({ 0.8, 2.2 }), -- leaks per trip by station difficulty
		EarlyCap = 1, -- stops 1 to EarlyUntilStop: at most one leak
		EarlyUntilStop = 3,
		FirstCruiseCap = 0, -- a first run (tutorial tier 1): no leak on the way to stop 1 (Design step 5)
		Cap = 3,
		PatchParts = 1,
		PatchHold = 1.5,
		HissRange = 40, -- studs the hiss carries with markers on
		HissRangeOff = 95, -- and off: into the neighbouring cars
		SteamRate = 40, -- particles per second at severity 1, markers on
		SteamRateOff = 90,
		StudsToMetres = 0.28, -- the leak arrow's distance readout
	}),

	-- Reaching the hull floor (Services/BreakdownService).
	Breakdown = table.freeze({
		StopSeconds = 4, -- the train grinds to a halt
		LimpShare = 0.5, -- speed share for the rest of the trip in limp mode
		RallySeconds = 45, -- the crew's window to make the repairs
		RallyRepairs = 3, -- repair interactions the crew must complete
		RallyHold = 1.5, -- seconds each repair takes
		RallyRestore = 15, -- hull % after a successful rally
		-- after a successful repair (village or rally) the open leaks hold the hull this long (no
		-- drain, no new bursts) so the crew can patch them; shown in the timed-event toast
		RepairGraceSeconds = 30,
		GraceTitle = "REPAIRED",
		GraceText = "Hull holding: %d s to patch the leaks",
		-- the Emergency Village (fix pass part 3): the train halts at its edge and the crew has
		-- VillageSeconds to bring VillageParts repair parts aboard; done, they go into the hull,
		-- which goes back to VillageRestore %. Not done, the train falls back on the rally.
		VillageParts = 3,
		VillageSeconds = 150,
		VillageRestore = 40,
	}),

	Tutorial = Tutorial,
})

--!strict
--[[
	Every gameplay constant that is not part of a curve lives here.
	Curves that scale with difficulty live in Config/Difficulty.
	Units: seconds, studs, studs per second, and resource units.
]]

local Difficulty = require(script.Parent.Difficulty)

local Tuning = {
	Run = {
		StationCount = 10, -- the Long Line's stops: the most any run has
		-- route lengths (Logic/Routes, Design step 10 FIXED); a run's own is run.stopCount
		Routes = table.freeze({ Short = 5, Long = 10 }),
		-- Short Line stop k reads the Long Line's stop m(k) for every stop-indexed difficulty input
		ShortLevels = table.freeze({ 1, 2, 4, 6, 8 }),
		NewHandRuns = 2, -- a player is new until this many of their runs reached RunEnd (route policy)
		FirstLegKm = 1, -- a first run's first leg: cruise 22 + 2 x 1 = 24 s (A.4: 25 s or less)
		MaxCrew = 4,
		CountdownSeconds = 10,
		BoardingSeconds = 4,
		JunctionSeconds = 20,
		-- a first run's first junction (tutorial tier 1, leg 1): the route there is a fixed short leg and
		-- new players waited ~60 s from boarding to the first stop (newcomer audit 12-08)
		FirstJunctionSeconds = 6,
		-- a first run's first stop stays open at most this long: 9 of 25 newcomers who stepped off quit
		-- during that stop, a median 68 s in, while it ran ~2.5-3 min (newcomer audit 12-08)
		FirstStopMaxDwell = 80, -- owner 12-19: 100 -> 80
		-- the stop that leads the vote is built on the server from this long into the junction, and again
		-- for each change of lead up to ForeseeTries
		ForeseeAfterSeconds = 1.5,
		ForeseeTries = 3,
		-- owner 12-22: shorter rides, the same distances (was 18 + 6 a km: 36-66 s). A stop is built and sent
		-- within about 15 s of the vote closing; 28 s at 3 km, 38 s at 8 km. Hand firing needs 21 s (Config/Stoking)
		CruiseBaseSeconds = 22,
		CruiseSecondsPerKm = 2,
		ArrivalSeconds = 10,
		LastCallSeconds = 15,
		-- the doors never close sooner than this after they open, whatever rings the bell
		-- (launch hardening step 3; provisional, tune in playtest)
		MinDwellSeconds = 30,
		-- after this stop departs, on a line that runs past it, each living crew member aboard may cash
		-- out through the junction (Logic/CashOut; launch hardening step 4)
		CashOutStop = 5,
		-- a player's first run also offers the cash-out after this stop, to that player alone: the 12-09
		-- audit had 87% of newcomers end their first visit before any payout (sessions ~4 min, runs
		-- 20-50 min). nil: off
		FirstRunCashOutStop = 1,
		-- the first visit's tutorial ride (owner, 12-10): a brand-new player alone in the hall is put
		-- straight on the train for a one-stop scripted run, offered once (profile.seenHints IntroOffered),
		-- and once more if they left before it ended (IntroOfferedAgain). Enabled false: the hall as before
		-- NoticeSeconds: the tutorial notice stays this long while the train pulls out
		-- BoardingSeconds / JunctionSeconds: the ride leaves once the player is aboard and skips the vote
		-- CruiseSeconds: the ride's one cruise, fixed (the scripted leak opens a third of the way in)
		Intro = table.freeze({
			Enabled = true,
			Stops = 1,
			NoticeSeconds = 6,
			BoardingSeconds = 1.5,
			JunctionSeconds = 0.5,
			CruiseSeconds = 15,
			CountsAsRun = false, -- true: the ride uses up the first run's settings (Config/Tutorial tier 1), as before 12-23
		}),
		RunEndSeconds = 12,
		JoinInProgressMaxStation = 6,
		RouteOptionCount = 2,
		WideJunctions = { [4] = true, [8] = true }, -- legs that offer three options
	},

	-- Departure warnings at a stop (Logic/DepartureSchedule, Controllers/DepartureClock).
	-- Seconds are counted down to run.station.departAt.
	Departure = {
		WarningSeconds = 30, -- the watch starts ticking, the bell and a low whistle
		EscalatedSeconds = 10, -- the tick doubles, the long whistle
		HalfwayMinSeconds = 60, -- shorter stops get no halfway reminder
		ReminderGapSeconds = 15, -- a start or halfway reminder this close to another is dropped
		CatchUpSeconds = 2, -- a milestone this recently passed still fires when a stop is first seen
		DuckShare = 0.2, -- the rest of the mix dips this much under the bell and whistles
		DuckSeconds = 0.3,
		FogDensity = 0.08, -- extra Atmosphere density at full warning
	},

	-- The hunted cue (Logic/HuntedCue, UI/HuntedCue): a Hollow hunting you from off-screen shows as a pair of
	-- eyes glinting at the screen's edge, toward it. Phones only: a small screen shows less around you, which the
	-- bot playtests measured as the mobile chase gap (`lune run phone-report`).
	HuntedCue = {
		Enabled = true,
		CompactOnly = true, -- phones (the Compact layout); tablets and PCs see enough around them
		Range = 70, -- studs: no cue past this
		FullAt = 14, -- studs: full strength this close
		Inset = 0.06, -- share of the screen kept clear at the edge; a Hollow inside it counts as seen
		Size = 72, -- px, the eyes' mark
	},

	-- The train's door threshold, per player (Logic/Threshold, Controllers/ThresholdController).
	-- Crossing it never blocks controls or darkens the screen: light and sound only crossfade.
	Threshold = {
		FadeOut = 1.2, -- seconds for the station's cold light and sound to come in off the train (<= 1.5)
		FadeIn = 0.9, -- seconds for the train's warmth to come back aboard
		MuffleIn = 0.08, -- seconds for the walls to close over the outside sound on boarding
		Margin = 0.6, -- studs either side of the door before a crossing counts (no flicker on the sill)
		Teleport = 12, -- studs moved in one frame that count as a teleport, not a step (no thud)
	},

	-- The Last Call grace after T-0 (Logic/RunRules): the whistle blows and the station stays docked this
	-- long before it actually departs (run.station.lastCallEndsAt). Off: it departs at T-0 as before.
	LastCallGrace = {
		Enabled = true,
		Seconds = 3,
		PulseRate = 2.5, -- pulses per second of the lanterns at the train's platform doors
		LanternBrightness = 1.6,
		LanternRange = 12,
	},

	-- Boarding cars on the Depot Hall's display train: a full car, or a car whose countdown runs out,
	-- leaves for its own server.
	Cars = {
		MinPlayers = 2, -- the countdown starts once this many are aboard
		MaxPlayers = 4, -- a full car leaves at once
		CountdownSeconds = 20, -- PROVISIONAL (Design step 10: was 40)
		ExitWindowSeconds = 10, -- after the countdown starts, the door lets people out this long
		HoldSeconds = 0.6, -- hold E to board or leave (touch players tap)
		FadeSeconds = 1, -- the screen goes black this long before the teleport
		ArrivalWaitSeconds = 20, -- a car's server waits this long for the whole car to arrive
		PromptDistance = 8,
		CameraZoom = 4.5, -- the camera's distance cap aboard: a car is narrower than the default zoom
		-- The cross-server crew queue (Services/MatchmakingService, Logic/CrewQueue, Logic/Matchmaking;
		-- chosen in the server simulation, `lune run servers`): every occupied car is a party in one
		-- queue across all hall servers, so a lone rider finds a crew from another hall and two part cars couple.
		CrossServer = true,
		QueueTtl = 45, -- seconds a ticket lives in MemoryStore without a refresh (a dead server's car drops out)
		QueueRefresh = 4, -- seconds between a hall's ticket refreshes
		QueueRead = 200, -- tickets the matcher reads per pass
		LockSeconds = 6, -- the matcher's lease; one hall matches at a time
		MatchTick = 2, -- seconds between matcher passes
		MatchTtl = 60, -- seconds a crew's match record waits for its halls to send their cars
		StaleClaim = 10, -- seconds after which a claim with no match record (a pass that failed) is released
		TeleportTries = 3, -- attempts at a matched teleport before the car opens again
		FallbackAfter = 12, -- seconds past a car's countdown with no match before it leaves on its own
		HealthySeconds = 15, -- the queue counts as working this long after its last good MemoryStore call
		StoreTries = 3, -- attempts per MemoryStore call: a passing InternalError is retried inside the same pass
		StoreRetryDelay = 0.2, -- seconds before the 2nd attempt, doubled before the 3rd (0.6 s at most)
	},

	Motion = {
		CruiseSpeed = 110, -- studs per second, the speed the world scrolls past the train
		--[[
			The stop waits, whole and still, under the world while it brakes in; each client slides a light
			copy of its largest pieces (ArrivalController) and the stop itself takes their place as the
			train stands. Moving all ~10,500 parts held a phone at 14-16 fps for the whole approach.
			Pieces: how many the copy has on each graphics setting. Lamps: how many of those carry a light.
			false: the stop itself slides in.
		]]
		StillArrival = {
			Enabled = true,
			Pieces = { Performance = 1100, Quality = 2500 },
			Lamps = 16,
			Depth = 170, -- studs from the platform edge: further back is left out
		},
		--[[
			Performance: a piece of the passing world is placed again only once its shift would show as more
			than EyeStep radians (Logic/EyeMotion), or after UnseenStuds while the camera looks elsewhere.
			Placing all of it every frame took a third of a phone's frame. EyeStep is the largest jump the
			old every 2nd / 4th frame rule showed. ViewMargin: radians past the edge of the view, for a turn
			between two frames.
		]]
		EyeStep = 0.005,
		UnseenStuds = 40,
		ViewMargin = 0.2,
		DepartureLingerSeconds = 12, -- after the chase window the station keeps sliding, then despawns
		SpinUp = 9, -- studs/s² the scenery gains toward cruise while boarding or at a junction
		DepartureSpinUp = 6, -- studs/s² when no departing station is there to follow
		RunEndBrake = 12, -- studs/s² the scenery loses when a run ends on the line
	},

	Train = {
		StartCoal = 40,
		CoalMax = 100,
		StartParts = 4,
		IntegrityMax = 100,
		BurnPerKm = 2.0,
		-- each coal an item carries (Config/Items `coal`) fills this many units of the bunker and
		-- its gauge when loaded (Logic/Ledger.deposit); the items and their stacks are unchanged
		CoalGaugePerCoal = 2,
		-- leaks, hull drain and repair: Config/Difficulty Leaks and Hull
		TickSeconds = 0.25,
	},

	-- The crew chest in the stores car (Logic/CrewChest): consumables the whole crew shares.
	CrewChest = {
		Capacity = 12, -- items it holds
		Reach = 10, -- studs from the chest a player may stow or take
	},

	-- Leak guidance (Controllers/LeakController): the Last Light's leak anchor and the line that fades in at the
	-- top of the screen when it starts leaking. The "!" and the HUD plate do the rest.
	LeakArrows = {
		CabAnchor = "CAB", -- the Last Light's leak anchor: reached from the platform, not the cars
		-- the notice at the top of the screen when the Last Light starts leaking
		NoticeText = "Steam leak in the Last Light car",
		NoticeIn = 0.25, -- seconds to fade in
		NoticeHold = 1.6, -- seconds fully shown
		NoticeOut = 0.9, -- seconds to fade out
	},

	-- Footsteps (Logic/Footsteps): one step every Stride studs walked, never faster than
	-- MinInterval nor slower than MaxInterval; none below MinSpeed. Takes per surface.
	Footsteps = {
		Stride = 6.2,
		MinInterval = 0.2,
		MaxInterval = 0.7,
		MinSpeed = 2,
		PitchJitter = 0.08,
		Takes = { Plank = 2, TrainFloor = 2, Stone = 2, Gravel = 2, Snow = 3 },
		BreathFade = 1.5, -- seconds the breathing takes to swell or die away
		-- four boot timbres by crew slot (Design step 7): the same takes played at a base pitch and level
		-- of their own, each step still jittered by PitchJitter around it
		Boots = {
			{ name = "Hobnail", pitch = 1.12, gain = 1.0 },
			{ name = "SoftLeather", pitch = 0.86, gain = 0.7 },
			{ name = "Clog", pitch = 0.7, gain = 1.1 },
			{ name = "Heel", pitch = 1.36, gain = 0.85 },
		},
		CrewRollOff = 40, -- studs: a crewmate's steps fall silent past this
		ArrivalHushSeconds = 2, -- after the arrival brakes: near-silence (ambience -12 dB, no drone)
		ArrivalHushLevel = 0.25, -- -12 dB
		OwnMuffle = -10, -- dB off the high end of your own steps (low-passed)
	},
	-- The co-op ping (Design step 7): the pinger's lantern flares and the crew's watches point at them.
	Ping = {
		GlowSeconds = 1.5,
		GlowBrightness = 4,
		GlowRange = 18,
		CompassSeconds = 2,
	},
	-- What a grab does to the screen (UI/Trauma) and the body (Builders/Wounds)
	Trauma = {
		AdrenalineSeconds = 9, -- the rush after tearing free, racing heart settling
		VeinSeconds = 1.4, -- a bite's vein cracks fade over this
		StressBlur = 3, -- BlurEffect.Size while held
		HitBlur = 12, -- and added at a bite's instant
		TornBlur = 16, -- an arm coming away: this at its white-out instant, a third of it through the shock
		-- dying in a grip: the tunnel shuts over DeathShut, stays shut to DeathHold (the elimination
		-- card is up until about 4 s), then opens over DeathOpen so a dead player watches the crew
		-- with a clear view instead of under the dark until the run ends
		DeathShutSeconds = 1.2,
		DeathHoldSeconds = 3.6,
		DeathOpenSeconds = 1.4,
		WoundMarks = false, -- bite marks on the body: off, they read badly on blocky bodies (owner, 12-04)
		WoundsPerLimb = 3, -- marks a limb can carry before new ones replace the oldest
		SeverImpulse = 18, -- studs/s a severed limb is thrown at
	},
	Grasp = {
		RailOutside = 0.56,
		RailHeight = 4.6,
		RailWidth = 0.35,
		RailJamb = 0.1, -- gap between a door's opening and its handhold
		RailHeightSize = 1.2,
		RailDepth = 0.18,
		BellDistance = 6, -- close enough to reach the cord; the route board (about 8 studs off) stays out of range
		BellHold = 0.4,
		Reach = 3,
		BaseTolerance = 0.5,
		ReplicationLagSeconds = 0.1,
		MaxClosingTolerance = 1,
		ResolutionBuffer = 0.2,
		HangSeconds = 0.6,
		HaulSeconds = 0.5,
		MissSeconds = 0.5,
		CameraKickSeconds = 0.35,
		AttemptRate = 2,
		AttemptBurst = 1,
		HangDrop = 2.1,
		HangOutside = 1.2,
		HaulDrop = 1.6,
		HaulInside = 2.2,
	},
	Crew = {
		MaxHealth = 100,
		WalkSpeed = 21, -- carry speeds: duo 17.85, solo 13.65; sprint still costs stamina
		SprintSpeed = 31, -- and a sprint outruns them, while the breath lasts
		StaminaMax = 100,
		StaminaDrainPerSecond = 18, -- about five and a half seconds of sprint
		StaminaRegenPerSecond = 22,
		StaminaRegenDelay = 0.9,
		ExhaustedResume = 0.35, -- run dry and you cannot sprint again until this share is back
		-- a tapped sprint (touch RUN, gamepad stick click) survives running dry and resumes at
		-- ExhaustedResume, as a held Shift does; false: it switches off and must be tapped again
		ToggleSprintResumes = true,
		SprintMinPush = 0.5, -- a tapped sprint with the stick pushed this far or more is a full sprint
		WindedSeconds = 1.6, -- running dry leaves you winded: slower for this long
		WindedMultiplier = 0.85,
		SprintFov = 9, -- degrees the camera widens at full sprint
		BackpackSlots = 6,
		HeavySpeedMultiplier = 0.86, -- per heavy item, stacking
		-- lowered 2026-12-16 (owner: "reduce player jumps by enough so that they cannot jump walls"): was 7.2 / 5.0
		JumpHeight = 3.6,
		HeavyJumpHeight = 2.6,
		HitSlowMultiplier = 0.7,
		HitSlowSeconds = 0.6,
		PositionTickHz = 10,
		FallDepth = 40, -- below platform height, in studs
		-- tutorial tiers 1..this put a fallen player back on solid ground (CrewService) instead of
		-- killing them; nil: every fall kills. Newcomer audit 12-08: 6 of 58 first visits ended in a fall
		FallRescueTutorialTiers = 3,
		FallRescueDamage = 15, -- what the rescue costs (the void mist's rescue costs the same)
		StragglerDepthMin = 0.6, -- share of the clear depth where stragglers spawn
		StragglerDepthMax = 0.8,
		ClutchBoardSeconds = 2, -- boarding this close to the chase deadline counts as a clutch
	},

	World = {
		FloorY = 0,
		TrainHalfWidth = 6.5,
		PlatformEdgeZ = 7,
		SafeStrip = 24,
		TileSize = 12,
		LobbyOrigin = { 0, 0, -12000 }, -- far enough that the landscape (|z| up to 4000) never reaches it
		AbyssY = -220,
	},

	-- The landscape the train rides through (client-only scenery, planned by Logic/Journey).
	Journey = {
		BlendAt = 0.35, -- share of a leg where the next biome starts to take over
		BlendLength = 600, -- studs over which two biomes mix
		PieceStart = 2400, -- the first set piece of a leg sits past the near window at the leg start
		PieceGap = { 700, 1300 }, -- clear track between one set piece and the next
		PlanLength = 9000, -- set pieces are planned this far past the leg start, then trimmed at the dock
		DockClearance = 400, -- no set piece ends closer than this to a station's sinkhole
		DockTolerance = 30, -- re-cut the sinkhole when the station lands further than this from the prediction
		SinkholeMarginX = 70, -- void past each end of the station
		SinkholeMarginZ = 60, -- void past the station's far edge
		-- Past a sinkhole's far rim (Scenery/Features backdrop): a treeline, rolling hills and a
		-- mountain massif, on ground the landscape leaves to it. Reaches in studs past the rim;
		-- Margin past each end.
		Backdrop = {
			Margin = 160,
			Reach = 1300,
			TreeLine = { 30, 130 },
			Hills = { 280, 620 },
			Peaks = { 800, 1150 },
			PeakHeight = { 170, 290 }, -- under the moon's path seen from the platform
		},
		GorgeHalfWidth = 1100, -- a gorge's void reaches this far out on both sides of the track
		TunnelCutting = 70, -- open rock cutting before each tunnel portal
		TypicalLeg = 5250, -- leg length the sky assumes before the route is chosen
		UnknownShareCap = 0.36, -- and how far through the leg it lets the sky run on that guess
		BuiltAhead = 2200, -- the near landscape is built this far ahead; later changes start beyond it
		PruneBehind = 3000, -- set pieces and sinkholes this far behind the train are forgotten
		StopHours = 0.15, -- share of a leg's night that passes while the train stands at its stop
		-- Time of day by run progress (legs travelled). Hours keep counting past 24 so the
		-- night interpolates forward. mode: Stop = after `at` legs, Share = at that share of
		-- the run, End = `at` legs before the last stop.
		Sky = {
			{ mode = "Stop", at = 0, hour = 18.3 }, -- the lobby: the sun just touching the horizon
			{ mode = "Stop", at = 1, hour = 18.9 }, -- first stop: sunset embers
			{ mode = "Stop", at = 2, hour = 19.6 }, -- second stop: the last blue light
			{ mode = "Share", at = 0.4, hour = 22 },
			{ mode = "Share", at = 0.65, hour = 26 }, -- two in the morning
			{ mode = "End", at = 0, hour = 28.9 }, -- the last stop: the small hours, the moon pale and low
		},
		-- Set pieces. length in studs along the track; reach is the |z| band kept clear of
		-- ordinary props (sided pieces use one side, the others both); pad extends it along x.
		Pieces = {
			{
				kind = "Tunnel",
				weight = 1.2,
				length = { 380, 560 },
				sided = false,
				reach = { 0, 300 },
				pad = 40,
			},
			{
				kind = "Gorge",
				weight = 1.0,
				length = { 240, 340 },
				sided = false,
				reach = { 0, 1100 },
				pad = 30,
			},
			{
				kind = "BurningTown",
				weight = 1.0,
				length = { 360, 480 },
				sided = true,
				reach = { 24, 380 },
				pad = 30,
			},
			{
				kind = "Halt",
				weight = 0.8,
				length = { 120, 150 },
				sided = true,
				reach = { 8, 120 },
				pad = 20,
			},
			{
				kind = "Wreck",
				weight = 0.8,
				length = { 160, 220 },
				sided = true,
				reach = { 10, 140 },
				pad = 20,
			},
			{
				kind = "Gantry",
				weight = 0.7,
				length = { 16, 16 },
				sided = false,
				reach = { 0, 30 },
				pad = 20,
			},
			{
				kind = "HollowField",
				weight = 0.7,
				length = { 260, 360 },
				sided = true,
				reach = { 30, 420 },
				pad = 20,
			},
			{
				kind = "Graveyard",
				weight = 0.6,
				length = { 140, 180 },
				sided = true,
				reach = { 24, 200 },
				pad = 20,
			},
			{
				kind = "Lake",
				weight = 0.6,
				length = { 300, 420 },
				sided = true,
				reach = { 36, 420 },
				pad = 20,
			},
			{
				kind = "Crossing",
				weight = 0.6,
				length = { 30, 30 },
				sided = false,
				reach = { 0, 420 },
				pad = 20,
			},
		},
	},

	-- Weather kinds at the stops (Logic/Weather; the kinds and each country's odds in Config/Weather):
	-- snow falling and settling, snowstorms, snow already lying, light and heavy rain, thunderstorms,
	-- light and thick fog, ground mist, freezing fog. Each stop's weather comes from its layout seed,
	-- so every client sees the same. Storms and thick fog cut a Hollow's sight too. Off keeps today's
	-- showers and the snowy countries' thin snow sheet.
	Weather = {
		Enabled = true,
		Force = nil :: string?, -- a Config/Weather kind every stop gets (Studio looks); nil rolls it
		RampIn = 12, -- seconds before the doors open that the weather starts rolling in (full as they open)
		CoverStep = 0.04, -- settled snow redraws when its cover has moved this much
		SightFloor = 0.5, -- a Hollow never sees less than this share of its sight range
		-- the weather's haze stops adding at this Atmosphere.Haze, so fog plus a Hollow's dread never goes
		-- back to the flat, low-contrast look (owner 11-16: "tune down the effects that appear when one is
		-- near, especially the low contrast"); fog's depth comes from its banks and mist instead
		HazeCap = 3.2,
		-- the Performance setting draws the same weather with less: what changes play (the air's
		-- thickness, the storm, a Hollow's sight) stays whole
		PhoneRate = 0.4, -- share of the falling particles
		PhoneBanks = 3, -- fog banks (Quality: Banks)
		-- built-in textures that are solid enough to show small: a square stretched into a rain streak,
		-- a hard white dot for a snowflake (the sparkle and smoke textures draw nearly nothing that small)
		Streak = "rbxasset://textures/particles/SquareParticle.png",
		Flake = "rbxasset://textures/smallWhiteCircle.png",
		RainNear = 50, -- studs: the square the near rain falls in round the camera
		RainRate = 3000, -- near drops a second at full rain
		LensGap = 2.5, -- studs: the rain's hole on the path that falls onto the camera, so no drop crosses the lens
		SnowGap = 4, -- studs: the near snow's hole (a flake this near would fill the screen)
		FarGap = 10, -- studs: the far snow's hole (its flakes are bigger)
		Banks = 8,
		-- sounds (Scenery/WeatherSound): what the rain falls on, the ground soaking and drying, the snow
		WetRise = 12, -- seconds for the ground to soak through once it rains hard
		WetDry = 70, -- seconds for soaked ground to dry once the rain stops
		WetStep = 0.7, -- gain of the splash under a step on soaked ground
		Hush = 8, -- dB lying snow takes off the outdoor sounds' top end at full cover
		WallReach = 14, -- studs: a wall this near drips off its eaves in the rain and sheds snow
		OneShotGap = 3.5, -- seconds between weather one-shots (drips aside), so they never pile up
		DripGap = { 0.7, 2.8 }, -- seconds between drips off an eave, soaked to just damp
		SlideGap = { 35, 80 }, -- seconds between snow sliding off a roof
		CreakGap = { 40, 95 }, -- seconds between a tree creaking under snow or in a gale
		WhisperGap = { 24, 50 }, -- seconds between the fog's whispers
		WhisperRange = { 55, 95 }, -- studs out in the fog they come from
		IceGap = { 30, 70 }, -- seconds between the ice on a pond cracking as it sets
		IceReach = 45, -- studs: ice this near is heard
	},

	-- Omens and storms in the night sky (Logic/Omens). Every client rolls the same schedule
	-- from the run seed and the server clock. `dark` is how deep into the night the run is:
	-- 0 at dusk and dawn, 1 at the darkest hour (Scenery/Sky).
	Sky = {
		-- the Depot Hall's base light (Scenery/Sky's LOBBY), also written into Lighting by the
		-- server at boot (WorldService) so a joining client and the server's view start warm
		-- before AtmosphereController runs; default.project.json carries the same numbers
		Hall = {
			Ambient = { 38, 29, 19 }, -- one soft warm level everywhere, so no corner falls to black
			Outdoor = { 38, 29, 22 },
			Brightness = 0,
			Exposure = -0.1,
			Clock = 19,
		},
		OmenSlot = 45, -- seconds of server time per omen roll; an omen never crosses its slot
		OmenChance = { 0.2, 0.6 }, -- chance of an omen per slot at the edge of night, and at its depth
		OmenMinDark = 0.25, -- none in the dusk or the dawn
		Omens = {
			{ kind = "Hush", weight = 1.0, duration = 6, minDark = 0.25 }, -- every sound dies away
			{ kind = "TallOnes", weight = 1.0, duration = 6, minDark = 0.35 }, -- lightning shows figures
			{ kind = "Blink", weight = 1.1, duration = 2.4, minDark = 0.5 }, -- the moon closes, and opens
			{ kind = "Bleed", weight = 0.8, duration = 10, minDark = 0.55 }, -- the sky floods red
			{ kind = "Eye", weight = 0.5, duration = 8, minDark = 0.8 }, -- the moon looks down
		},
		RevealAt = { 0.08, 0.42, 0.74 }, -- TallOnes: lightning at these shares of the omen
		StrikeSlot = 3, -- seconds per lightning roll
		StrikeChance = 0.55, -- chance of a strike per slot in a full storm
		StrikeSeconds = 1.1, -- a strike's flicker
		StrikeRange = { 1500, 6500 }, -- studs from the train
		ThunderSpeed = 1200, -- studs per second
		DryLightning = 0.2, -- storm level every biome reaches at the darkest hour: far-off flickers
	},

	Camera = {
		MinZoom = 0.5, -- first person
		MaxZoom = 30,
		StartZoom = 11, -- close third person on every spawn
		LockZoom = 10, -- the Camera setting's Locked resting distance (both PC and touch)
		-- Locked still zooms, between these (owner, 12-01: "while in third person locked, players should be able to
		-- zoom in and out"; 12-04: zoom all the way into first person too)
		LockZoomMin = 0.5,
		LockZoomMax = 18,
		StartPitch = 12, -- degrees the view looks down on a spawn, set behind the body so play starts facing forward
		-- your own body fades out as a wall pushes the view in: gone at BodyNear studs from your head, solid at BodyFar
		BodyNear = 2.5,
		BodyFar = 6,
		FaceTurnRate = 18, -- Locked: how fast the body turns to the view (gap closes by 1 - e^(-rate*dt))
		SwayRoll = 0.35, -- degrees of roll at cruise while aboard
		RailLength = 48, -- a joint kick every rail length (about 0.45 s at cruise)
		BogieGap = 13, -- the second, softer kick follows after this many studs
		JointKick = 0.22, -- degrees of pitch per kick at cruise
		GlanceDegrees = 180, -- LOOK: straight back, level
		GlanceEyeHeight = 1.6, -- studs above the root the look-back view sits (about the eyes)
		GlanceForward = 0.9, -- studs behind the head, so the head is not in the view
		GlanceSeconds = 0.18,
		GlanceTouchGap = 8,
	},

	-- What the lobby piano plays, in turn, with a short silence between pieces (Builders/LobbyBuilder).
	-- Only uploaded recordings go here; one piece alone just repeats (Config/Audio.LobbyPiano).
	LobbyPiano = {
		Pieces = {
			118676662376743, -- Satie, Gnossienne No. 3 (own recording)
			112646339025158, -- Chopin, Prelude in E minor, Op. 28 No. 4 (own recording, same loudness)
		},
		Gap = 10, -- seconds of quiet between two different pieces
	},

	-- The Depot Hall idle view (docs/direction/2026-10-23_lobby-idle-final.md). Provisional.
	LobbyIdle = {
		Enabled = true,
		Delay = 12, -- seconds of continuous quiet before the view drifts
		YawSpeed = 2, -- degrees per second once up to speed (180 s a turn)
		Ramp = 6, -- seconds the turn eases in over (smoothstep speed, no start jolt); was a 1.5 s linear ramp
		Sway = 0.3, -- once up to speed the turn breathes: speed swells and settles by this share
		SwayPeriod = 28, -- seconds per breath, so it reads as a hand on the camera, not a turntable
		-- the soft fade while idle (Camera/IdleHush): edges darken, the hall dims a touch; never black
		HushIn = 3, -- seconds to come up
		HushOut = 0.8, -- seconds to clear on input, eased; input works at once (owner 12-15: not instant, never a wait)
		HushVignette = 0.55, -- opacity of the dark edges at full hush
		HushDim = 0.06, -- brightness taken off at full hush
		HushDesaturate = 0.12, -- colour taken out at full hush
		StickDeadzone = 0.15,
		MouseThreshold = 4, -- pixels of mouse travel in one event that count as intent
		PianoIn = 1.5, -- seconds for the hall piano to come up while idle
		PianoOut = 1, -- seconds for it to go back down on input
		BedGain = 0.35, -- the DepotHall room tone's share while the piano is up
		BedRestore = 1.2, -- seconds for the room tone to come back
		-- The Depot Hall floor the crew can stand on, from World.LobbyOrigin (Builders/LobbyBuilder:
		-- end walls at x = +-112, back wall at z = 72, platform edge at z = -21), kept a stud inside.
		Hall = { HalfX = 111, MinZ = -21, MaxZ = 71, MinY = -4, MaxY = 30 },
		ClearanceMargin = 0.6, -- studs kept between the near plane's corners and any geometry
		ClearanceMinDistance = 2, -- closer than this the orbit is unavailable, never forced
		ClearanceEaseOut = 6, -- studs per second the view may move back out after a pull-in
	},

	TrainCamera = {
		OrbitNear = 45,
		OrbitFar = 260,
		GamepadYaw = 1.8, -- radians per second at full stick
		GamepadPitch = 1.2,
		GamepadDeadzone = 0.12,
		ZoomSpeed = 90,
		MoonDistance = 240,
		MoonHeight = 4,
		MoonMargin = 6, -- degrees of space around the train and moon
		TrainRadius = 105, -- covers the whole consist in the moon shot
		TrainHalfHeight = 10,
		TrainHalfWidth = 8,
	},

	Hollow = {
		StrikeRange = 6.5, -- a strike starts when the target is this close to the Hollow's root
		HitRange = 8, -- and lands if the target is still this close when the windup ends
		WindupSeconds = 0.3, -- the tell: the Hollow rears back before it strikes
		RecoverSeconds = 0.4,
		LungeRange = 16, -- a hunter this close bursts forward
		LungeBoost = 1.45, -- its speed multiplier while lunging
		LungeSeconds = 0.55,
		LungeCooldown = 3.5,
		SearchPace = 0.7, -- share of its chase speed while it searches where it lost you (was 0.85)
		SafeMargin = 3,
		ThinkHz = 12,
		RetreatSeconds = 6,
		StopShort = 2.4, -- hunters aim this far short of the target, so they never stand on it
		PathEvery = 0.6, -- seconds between path recomputes when the target is out of sight
		SameFloor = 4, -- a seen target this close in height is walked at straight; higher or lower, it paths
		StallSeconds = 2, -- a hunter that stays within StallRadius this long has stalled
		StallRadius = 2,
		NarrowRadius = 1, -- path agent radius tried when the full-size one finds no way
		-- one on its way to someone it has never seen that finds no way for WalledInSeconds, or gains
		-- under SnagStuds in SnagSeconds (a route cut too close to a corner), sinks and comes up again
		-- out of everyone's sight, at least SurfaceStuds from the crew
		WalledInSeconds = 2,
		SnagSeconds = 4,
		SnagStuds = 8,
		SnagRange = 40, -- closer to its prey than this it is left to the usual sidesteps
		SurfaceStuds = 90,
		SurfaceTries = 6, -- spots tried each time
		SurfaceApart = 60, -- studs between a new spot and the one it was stuck at
		SurfaceRetry = 10, -- seconds before it looks again
		StallRepath = 3, -- seconds a stalled hunter follows a computed path, even with the target in sight
		EmergeSeconds = 1.7, -- a spawn or a wake: it cannot move or strike yet
		WakeRange = 16, -- a sleeper wakes when crew come this close
		WakeSight = 30, -- or into its line of sight this close
		SleeperStir = 0.5, -- share of the dwell after which sleepers wake on their own
		LitFlee = 1.2, -- seconds a Hollow caught in a lit building cowers before it flees
		PaceSpread = 0.06, -- each Hollow keeps its own pace, up to this share off its kind's
		FlankAngle = 58, -- degrees between hunters closing on the same crew member
		FlankUntil = 11, -- hunters fan out around a target until this close, then go straight in
		Spacing = 1.5, -- studs Hollows keep between their bodies (on top of their kinds' radii)
	},

	--[[
		The kinds of Hollow (Config/Difficulty holds how often each comes). walk and chase
		scale the hazard's speeds by body: the Crawler creeps, then bolts; the Brute is slow
		but never stops. reach scales the strike and hit ranges, radius is the body's
		footprint (they keep apart by it). A strike that lands becomes a grab
		(Config/Grabs): grip scales how hard it is to break free, crush the damage.
	]]
	-- Client-only dressing; never feeds Hollow pace, damage or rig dimensions.
	HollowCosmetics = {
		ProgressStart = 0.3,
		Distance = 120,
		DustSpeed = 6,
		IdleSpeed = 0.5,
		StepTime = 0.16,
		NeckAngle = 0.035,
		JawAngle = 0.045,
		MaxParts = 40,
		ShedCount = 3,
		ShedPeriod = 3.2,
		ShedFall = 0.8,
		ShedDrop = 1.8,
		LightRange = 5,
		EyeDim = 0.12,
		EyeAlert = 0.8,
		DripClean = 0.15,
		DripDirty = 1.1,
		BreathRate = 1.3,
		DustRate = 4,
		SmokeRate = 0.5,
		Lifetime = 1.2,
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Colors = {
			Bone = { 205, 201, 178 },
			Grime = { 67, 51, 35 },
			Blood = { 72, 20, 19 },
			Hair = { 28, 25, 24 },
			Coat = { 44, 58, 50 },
			Crack = { 38, 34, 29 },
			Brass = { 115, 91, 47 },
			Iron = { 70, 65, 58 },
			Paper = { 159, 145, 109 },
			Eye = { 188, 191, 137 },
			Mist = { 176, 180, 186 },
		},
	},
	HollowMotion = {
		SpeedResponse = 8,
		TwitchAngle = 0.12,
		-- body language (Logic/HollowMotion, docs/FINAL-DESIGN.md Design step 3)
		LookLag = 0.25, -- seconds the head lags its target (FIXED)
		LookCap = { Stalker = 70, Crawler = 50, Brute = 35 }, -- degrees the head may turn (FIXED)
		ScanDegrees = 25, -- a prowling head's slow scan
		ScanRate = 0.35, -- scans per second
		LeanPerAccel = 0.012, -- radians of torso lean per stud/s^2 of acceleration
		LeanMax = 0.3, -- radians
		LeanResponse = 6, -- how quickly the lean follows
		BlendSeconds = 0.28, -- Prowl, Stalk, Hunt, Recover and Repelled blend over this (0.2-0.35, FIXED range)
		FullMotion = 6, -- the nearest this many Hollows get look-at, lean and coat motion
		SimpleBeyond = 60, -- studs: further than this, no secondary motion
		-- a Stalker held by a look (Stalk, Frozen): after FrozenTiltDelay seconds still, its head rolls
		-- FrozenTilt radians to one side over FrozenTiltSeconds and holds there, a slow, curious tilt
		FrozenTilt = 0.38,
		FrozenTiltDelay = 0.8,
		FrozenTiltSeconds = 2.4,
		StumbleFrom = 0.18, -- seconds into Recover the strike ends and the stumble begins
		StripCount = { 3, 5 }, -- the Stalker's coat strips, by stop progression
	},
	HollowContortion = {
		StalkerLean = 0.5,
		StalkerTwist = 0.45,
		StalkerRoll = 0.42,
		StalkerNeck = 0.65,
		CrawlerDrop = 0.35,
		CrawlerTwist = 0.32,
		CrawlerRoll = 0.3,
		CrawlerNeck = 0.75,
		Jaw = 0.35,
	},
	-- Kinds kept out of play: never rolled, and a sleeper of that kind wakes as a Stalker instead (owner,
	-- 2026-11-09: the Brute sits out the Test Launch until its remake). Studio dev commands still spawn them.
	-- Test Launch (owner 2026-11-18): the Crawler is put off to the Official Release; the Ember Watcher comes only by his return
	HollowBenched = { Brute = true, Crawler = true } :: { [string]: boolean },
	-- the screen while a Hollow holds you (owner 2026-11-18): the HUD fades back to HudTransparency, phones get
	-- no dark vignette (it hides the game), and the veins reach PhoneVeins as far in on a phone
	GrabScreen = { Enabled = true, HudTransparency = 0.85, PhoneVeins = 0.78 },
	-- The grab remake (owner 2026-11-22, Logic/GrabLook): each Hollow its own screen (Stalker cold, Ember Watcher heat),
	-- each hold its own camera move, the world muffled under the Hollow's own sound, no heartbeat, and a small
	-- variation each grab that never repeats the last. Off: today's tunnel for every grab. The Crawler keeps
	-- today's look either way.
	GrabLook = {
		Enabled = true,
		FirstPerson = true, -- every grab is seen through your own eyes (owner 2026-12-04); your body is hidden on your screen only
		Muffle = { MidDb = -14, HighDb = -30, AmbienceShare = 0.3, ChokedDb = -8 }, -- the world under a grab
		CloseVolume = 0.55, -- the Hollow's own sound, in your ear, at this share of its cue volume
		-- the Stalker's seeping colour: the edge haze and the inner ring textures (uploaded image ids); empty: plain fog patches instead
		Images = { Haze = "rbxassetid://109439365709736", Ring = "rbxassetid://124009012663870" },
		-- each setting: specks of fog or soot on screen, blur and camera sway scale (scaled, never removed)
		Tiers = {
			Quality = { specks = 25, fog = 10, blur = 1, sway = 1 },
			Balanced = { specks = 15, fog = 6, blur = 0.6, sway = 1 },
			Performance = { specks = 8, fog = 4, blur = 0, sway = 0.85 },
		},
	},
	-- what players read for each kind (the code keeps its ids): the Brute is the Ember Watcher (owner
	-- 2026-12-11, "Ember Watcher is our new brute"; Config/EmberWatcher)
	HollowNames = { Stalker = "Stalker", Crawler = "Crawler", Brute = "Ember Watcher" } :: { [string]: string },
	-- The Brute's behaviour (its body is the Ember Watcher, Config/EmberWatcher): the late-run return, the reach-in,
	-- the flank and the heat. Off: it stays benched above.
	BruteRemake = {
		Enabled = true,
		-- The giant's late-run return (Logic/ReachIn.returns): with Enabled on, the Brute leaves the bench only at
		-- late stops past the tutorial runs, at most one a stop. Off: benched as above.
		Returns = true,
		-- Flashbulbs (a flash makes a Hollow let go) turn up this much more often at a stop he comes to
		FlashbulbBoost = 2.5,
		-- with a crewmate to save the held player: one shovel strike for crewmates at a distance (within Strike,
		-- beyond Pull); closer, his heat pulls their lantern flames (Pull); at rescue distance they go out (Snuff,
		-- the rescue reach of Config/Injury plus 2); a snuffed lantern relights Relight seconds after leaving
		Heat = { Strike = 34, Pull = 18, Snuff = 8, Relight = 3 },
		-- his light habits at a stop (owner 2026-12-16: "i didnt see it switching lamps on or off but nothing in
		-- the air changed to signal that it was coming"): station lamps within Out studs of him go dark, within
		-- Flicker they stutter, more often the nearer he is; they relight by themselves once he has gone.
		-- Ash drifts in the air round you within Air studs of him, thicker as he nears (AshRate a second at
		-- his closest; Performance draws AshPhone of it, never none)
		Lamps = { Out = 20, Flicker = 55, Air = 80, AshRate = 26, AshPhone = 0.45 },
		-- cunning, not snapping (owner 2026-11-19: "he might see someone but will take another path and catch them
		-- off guard (in these moments only his footsteps sound because he lifts his shovel slightly off the
		-- ground)"): having seen prey Min-Max studs off, he sometimes (Chance) swings wide and comes at them from
		-- the side or behind (Logic/BruteFlank), at Pace of his chase.
		-- It ends when he is round (Arrive), when they turn and see him (Seen, the cosine of their view cone)
		-- inside SeenRange, or after Seconds; then he comes on as usual. One try per prey per Cooldown seconds
		Flank = {
			Enabled = true,
			Chance = 0.6,
			Min = 18,
			Max = 70,
			Swing = 0.55, -- how far out the first leg bows, as a share of the distance to the prey
			Behind = 2.2, -- radians off their facing that he comes round to (about 125 degrees: side-behind)
			Radius = 9, -- studs from them, where he comes round to
			Pace = 0.8,
			Arrive = 4,
			Seen = 0.75,
			SeenRange = 40,
			Seconds = 12,
			Cooldown = 25,
		},
		-- his footfalls (Logic/BruteSound, Config/Audio Brute*): the left leg lands harder and lower than
		-- the right, with more of the deep thud under it (gain and pitch on the heel, gain on the thud)
		Sound = {
			Left = { gain = 1.15, pitch = 0.92, thud = 1 },
			Right = { gain = 0.9, pitch = 1.04, thud = 0.45 },
			Jitter = 0.05, -- +- share of pitch on every heel, so no two land alike
		},
		Return = {
			Chance = 0.35, -- of an eligible stop (from Difficulty.BruteReturn.FirstStop) rolling one
			LightScale = 1, -- share of a SafeLight's Radius that holds it, in every run (not Config/Tutorial's)
		},
		-- Reaching in at doors and windows (Logic/ReachIn, Config/Grabs "Reach"), while Enabled is on
		Reach = {
			Depth = 4, -- studs inside an opening's inner face a player can be taken from
			Slack = 0.5, -- studs past each side of the opening still in reach
			MaxFloor = 1, -- only openings on the ground floor (studs above its lowest room)
			Stand = 5.4, -- studs out from the wall's face where it stands (its Reach hold sits 5 in front)
			Arrive = 2, -- within this of the stand point counts as there
			Tell = 1.2, -- seconds at the frame (bent, hands on it, looking in) before it reaches
			Cooldown = 6, -- seconds before the same opening is used again
			Search = 2, -- openings nearest the prey it waits at when none reaches them
			Lurk = 8, -- seconds it waits at one before going round to the next
			Through = { Door = true, Broken = true, Glass = true, Boarded = false } :: { [string]: boolean },
		},
	},
	HollowKinds = {
		Stalker = {
			walk = 1,
			chase = 1,
			lunge = 1.45,
			reach = 1,
			windup = 1,
			radius = 1.6,
			grip = 1,
			crush = 1,
		},
		Crawler = {
			walk = 0.8,
			chase = 1,
			lunge = 1.6,
			reach = 0.9,
			windup = 0.7,
			radius = 2.6,
			grip = 0.8,
			crush = 0.85,
		},
		Brute = {
			walk = 0.9,
			chase = 0.98, -- was 0.82: every Hollow on the hunt outpaces a jog (tests/HollowSpeed.spec)
			lunge = 0,
			reach = 1.25,
			windup = 1.4,
			radius = 2.2,
			grip = 1.2,
			crush = Difficulty.GrabDamage.BruteCrush,
		},
	},

	--[[
		Grabs (Logic/Grab). The victim breaks free with skill checks (Logic/SkillCheck,
		Difficulty.SkillCheck) before the grab's clock runs out. Meanwhile the Hollow bites,
		squeezes or yanks once per its grab's rhythm.
	]]
	Grab = {
		Throw = 42, -- studs per second the victim is flung clear when they break free
		Settle = 0.3, -- seconds the snatch takes before the hold begins to hurt
		PryInterval = 0.15, -- server limit per helper, matching a deliberate button mash
		-- A Brute's strike slams its victim face down and pins them (Config/Grabs "Slam").
		Pin = {
			Tick = 1, -- seconds between damage ticks while pinned (damage: Difficulty.GrabDamage)
			SlamSeconds = 0.35, -- the body is driven from standing to the ground over this long
		},
		-- the Ember Watcher's finish (Config/Grabs crush): the shovel's swing, from the raise to the blow landing
		Crush = {
			Seconds = 0.55,
			-- solo, the screen goes black this long before the blow lands, so it is never seen (owner 2026-11-18:
			-- "screen goes black just before impact, solo players know they were hit and where they were hit but
			-- they never see it")
			BlackLead = 0.12,
		},
		-- the Ember Watcher's pin is the skill check's second stage (owner 2026-11-18): faster checks, then the check
		-- fades out; fully faded, or MaxMisses more misses, and the death begins (Logic/Grab.pinStage)
		PinStage = {
			-- softened 2026-12-16 (owner: "the skill check's speed near tripled"): was 0.62 / 0.55 / 2.4 / 4.0
			Speed = 0.85, -- each turn of the marker takes this share of an ordinary turn
			Gap = 0.85, -- and the next one comes this much sooner
			FadeDelay = 3.5, -- seconds of fast checks before the check starts to fade
			FadeSeconds = 5.5, -- from the first fade to gone
			MaxMisses = 3, -- misses after the pin that end it at once
		},
	},

	Tools = {
		FlashRadius = 18,
		FlashStunSeconds = 3,
		TonicHeal = 50,
	},

	-- Roblox badges for first-session steps (Config/Telemetry Funnels step names -> badge id), awarded
	-- once by Services/TelemetryService. 0: off until the badge is made on the Creator Hub.
	Badges = table.freeze({
		first_board = 3574196658012337, -- "All Aboard": boarded a train
		survived_stop1 = 699845703193427, -- "Back Aboard": survived the first stop
		first_escape = 4432699696244322, -- "Slipped the Grip": broke free of a Hollow
		reached_stop3 = 1994560161369829, -- "Third Platform": reached stop 3
	} :: { [string]: number }),

	Economy = {
		BrassPerStation = 6,
		BrassPerTenCoal = 2,
		BrassPerFiveParts = 2,
		BrassPerRescue = 10,
		BrassVictoryAlive = 80,
		BrassVictoryCrew = 40,
		XpPerRun = 25,
		DailyFirstRunMultiplier = 2,
		DailyBonusCap = 400,
		CharterSoloMultiplier = 0.6,
		CharterDailyBrassCap = 1500,
		CharterStampMinCrew = 3,
		CharterStampMinStations = 5,
	},

	Data = {
		StoreName = "LTO_Profiles_v1",
		AutosaveSeconds = 120,
		LockTimeoutSeconds = 300,
		LoadRetries = 5,
		SaveRetries = 3, -- attempts per save; a save that still fails stays dirty for the next autosave
		SaveRetryDelay = 1, -- seconds before the second attempt, doubling after
		ReceiptHistory = 50,
	},

	-- Stalking (Logic/Stalk, Logic/Tells; docs/FINAL-DESIGN.md Design step 2, FIXED). Server-owned: no NPC
	-- distance or cue threshold reads the Visibility slider. r = ReferenceRadius.
	Stalk = {
		ReferenceRadius = 30,
		BandNear = 0.8, -- shadow points between 0.8r and 1.1r (24-33 studs)
		BandFar = 1.1,
		ExposureScale = 1.2, -- warning time counts with line of sight within 1.2r (36)
		WarnSeconds = 1.5, -- the first-strike guard: warning before a new target's first strike
		GuardDistance = 16, -- studs a guarded Hollow will not close inside on its own
		FacingDegrees = 25, -- the target's root looks within this of the Hollow...
		FacingRange = 40, -- ...from no further than this: it freezes
		SwitchShare = 0.6, -- another crew member this much nearer than the target takes over
		StunExclusion = 6, -- seconds after a stun or stagger with no stalking
		ShadowRetry = 1, -- seconds between searches when no shadow point is legal
		ShadowSamples = 12, -- candidate points per search
		LampPool = 22, -- studs: a station lamp's pool a shadow point stays out of
		BreathNear = 0.5, -- stalk breath full at 0.5r, gone at 1.0r
		BreathFar = 1.0,
		FrozenBreathGain = 1.35, -- frozen under a look, the breath swells by this...
		FrozenBreathReach = 1.3, -- ...and carries this much further, eased in at FrozenBreathResponse
		FrozenBreathResponse = 2,
		LeanRadius = 1.0, -- lantern lean and flicker within 1.0r
		WatchRadius = 1.2, -- watch stutter within 1.2r
		FlickerMax = 0.15, -- at most this share off the lantern's brightness
		LeanDegrees = 18, -- the lantern's light leans this far away at most
		TellClearSeconds = 1, -- tells fade out within this of leaving range
	},

	-- Door-forcing (Logic/Doors, Services/BuildingService; Design step 2, FIXED).
	DoorForce = {
		Chance = 0.4, -- of a stop forcing doors, from FromStop on, every tutorial tier
		FromStop = 3,
		BaseSeconds = 3,
		HoldSeconds = 4, -- holding the door adds this once per episode, shared by every attacker
		OpenSeconds = 6, -- a forced door stays open at least this long
		Reach = 6, -- studs from a shut door's leaf a hunter must be to start on it
		HoldDistance = 8, -- studs a crew member may hold the door from
	},

	-- Telemetry (Services/TelemetryService, Config/Telemetry) and its durable playtest sink
	-- (Logic/TelemetrySink). The sink always runs in Studio and private servers; SinkEnabled turns it
	-- on for public servers. PROVISIONAL: store name, flush interval, cap; SinkEnabled goes false after G1.
	Telemetry = {
		SinkStore = "TelemetryLog_v2", -- schema 2: scoped by place, `<serverId>:<userId>` keys (Logic/TelemetrySink)
		SinkLegacyStore = "TelemetryLog_v1", -- schema 1, read only by `telemetry dump v1`
		SinkFlushSeconds = 30,
		SinkMaxRecords = 5000, -- per player per server (~0.6 MB at ~120 B a record), under the 4 MB DataStore value limit; room for the act log
		SinkEnabled = true,
		SinkRetries = 3,
		SinkRetryDelay = 1,
		-- Team test accounts: their events carry the experience "team" (not first_run/returning) and their
		-- sink sessions a team_session record, so test visits drop out of player counts. Studio is always team.
		TeamUserIds = table.freeze({ 11744048795 }),
		ShutdownWaitSeconds = 20, -- BindToClose waits this long for the last flushes
		DumpMaxKeys = 200, -- Dev `telemetry dump` reads at most this many keys
		PollSeconds = 1, -- crew status checks (off the train, late joiners); also the movement sample
		-- movement and dead time in the session recorder (Logic/Trail, TelemetryService trail/still/lull/input)
		TrailWindowSeconds = 10, -- one trail record and one client input summary per window
		StillStuds = 1, -- moving less than this between samples counts as standing still
		StillSeconds = 5, -- a stand-still at least this long gets its own record
		StillPromptStuds = 12, -- the nearest prompt a still player could have used, within this range
		LullSeconds = 10, -- a gap this long with no action (ended by an action, a beat or leaving) is kept
		StudioPrint = true, -- Studio diagnostic output: one line per call
		TabletShortSide = 600, -- touch-only screens this many pixels or more on the short side are tablets
		DeviceWaitSeconds = 5, -- the first device report waits at most this long (a phone can read 1x1 for over 2 s)
		TakenGrabSeconds = 30, -- a Taken death this soon after a grab is that kind's (heldBy)
		FeatureCooldown = 5, -- feature_use: at most one per player, feature and action this often (seconds)
		FirstVisitMaxSeconds = 1800, -- a car server counts first-visit time from the hall join within this long
		HealthFirstSeconds = 60, -- first client_health report, after this long in the server
		HealthEverySeconds = 300, -- then one report this often
		HealthMaxReports = 12, -- reports the server keeps per player per server
		HealthMinSeconds = 10, -- a shorter frame sample is not reported (the window lost focus)
		CueMaxCount = 99, -- stop_cues: a client's count above this is capped
	},

	-- The train's residents (Config/Npcs) and their errands (Config/NpcQuests).
	Npc = {
		PromptDistance = 8,
		TalkCooldown = 1.2, -- seconds between one player's talks with one NPC
		HelperBrass = 10, -- "Lent a hand": finishing an errand you are already past
		LowCoalFraction = 0.25, -- coal below this share of the bunker: LowSupplies
		ItemOffset = 3, -- studs from the container the errand item is left beside
		ScanSeconds = 1, -- how often the crew's backpacks are checked for errand items
		-- Ahead errands (Logic/NpcAhead: a resident asks each cruise for a haul from the stop ahead).
		-- Off: no Ahead errand starts, whatever the resident's own switch says.
		AheadErrands = false,
	},
	Lobby = {
		SeatRetouchDelay = 1.5, -- seconds a lobby seat ignores touches after someone stands up
		-- a player who has never finished a tutorial run and has not pressed START, CANCEL or boarded a car
		-- this many seconds after joining is readied by the hall, once per visit (the countdown still shows
		-- and CANCEL still works). nil: off. Newcomer audit 12-08: 24 of 58 left the hall unboarded,
		-- 18 of them with no action, median 35 s
		FirstVisitAutoStart = 15,
		-- ...or this many seconds after their loading screen lifts, whichever comes first. The 12-09
		-- audit: 99 of 200 newcomers left the hall unboarded, 55 with no action, 79 within a minute;
		-- the 15 s above counts from the join, loading included, so a phone could stand idle well past it
		FirstVisitPlayableStart = 3,
	},
	-- The landscape's density (Scenery/World.density) under Settings' Performance, the phone default:
	-- trees, hedges, mid-distance buildings and crows built at this share. Quality follows the
	-- engine's graphics level as before.
	Landscape = {
		PerformanceDensity = 0.5,
		-- Performance also hides (Detail, Controllers/DetailController) the small pieces of far props, those
		-- under this many studs on their longest side (windows, fence rails, branches), and every other
		-- weed and small rock in the near bands; nothing that lights, smokes or burns
		FarDetailUnder = 2,
		NearWeeds = { grass = true, reeds = true, boulder = true },
	},
	-- The crew's carried lantern: one PointLight whose reach is the readability floor
	-- (Visibility.Radius) for every cosmetic, plus the bearer's own forward cone (client only).
	-- A lantern's look changes only its colour, glow style and flicker (Config/Cosmetics,
	-- Visual/CosmeticModels)
	CarriedLantern = {
		LightBrightness = 1.1, -- the pool's strength, the same for every lantern (owner 12-15)
		ConeRange = 34, -- studs the forward cone reaches ahead of the bearer
		ConeAngle = 62, -- degrees across the cone
		ConeBrightness = 1.6,
		ConeHeight = 1.2, -- studs above the root it shines from
	},
	--[[
		The readability floor (Logic/Visibility): however dark the night, the fog or a chase gets,
		ground and obstacles stay readable this far round a player in every direction, on a dim
		screen in a dark room. Radius is the one value a Settings "Visibility" slider moves
		(RadiusMin..RadiusMax); the ambient floors scale with it.
	]]
	-- A stop on a phone (the Performance setting): small decor left out, lit lamps capped near the camera.
	-- The station remake (B12, Jan 1 build): dead villages dressed in the Blender village kit
	-- (Config/VillageKit, Builders/VillageDress, Logic/VillageGround) over the layout as it is. Nothing
	-- players touch moves; off, the stops are exactly as before.
	StationRemake = {
		Enabled = true,
		-- which parts of the remake are on. The test release opens with the trees and the cover; the
		-- buildings, the yard (surfaces, weeds, canopy trim) and the stalking grounds follow later.
		Parts = {
			Trees = true, -- the layout's trees drawn as the kit's dead and dying ones
			Cover = true, -- hedges, thickets and saplings, with their sight-only boxes
			Grounds = true, -- the stalking grounds (ruins, well yards, copses, wall and fence runs) and the patient stalk
			Buildings = true, -- the kit over every building (windows, roofs, chimneys, landmarks)
			Yard = true, -- yard surfaces, seam plates, verge weeds and the canopy's valance
			Ground = true, -- levels, banks, retaining walls and stairs (Config/Stations terrain), cobbled lanes, dead gas posts, tree belts
			Facing = true, -- every building and structure turned to front its nearest lane (the platform row faces the train)
			Plan = true, -- each stop laid out as a place (Config/StationPlans): streets, frontage, signature pieces, planted trees; no name boards (needs Ground and Facing)
			Full = true, -- the town plan built out (Config/StationPlans full): back plots behind the closed houses, back land, each stop's landmarks; lighter boundary walls and fences (needs Plan)
		} :: { [string]: boolean },
		-- stops kept on the plain town plan: built out they pass the phone triangle budget (lune run audit)
		FullSkip = { RailwayHotel = true, Schoolhouse = true } :: { [string]: boolean },
		-- the Ground part: what goes with the levels (the same on both graphics settings: it all changes play)
		Ground = {
			StairSteps = 6, -- treads in a flight (the tile in front of a wall)
			BankTreeDrop = 0.8, -- studs a tree on a bank (the full build's hedgerows) is sunk into the slope
			SideFlights = 0.2, -- a wall without a flight of its own gets one where the lane crosses and one this far in from each side
			FlightGap = 6, -- tiles at least between two flights in one wall
			WallThick = 1.2, -- the retaining wall, standing on the lower tile against the upper one
			LaneColor = { 96, 90, 84 }, -- the cobbled lanes (the routes' slab tops)
			BankColor = { 74, 78, 52 }, -- the grass banks between levels (smooth: the Performance ground)
			StoneColor = { 112, 104, 94 }, -- the retaining wall and the stairs
			PostSpacing = 30, -- studs at least between dead gas posts along the lanes
			PostInset = 1.2, -- studs a post stands in from its lane tile's edge
			TreeKind = "Snag", -- the prop they are laid out as
			Trees = 150, -- extra trees at most, in belts down the sides and across the far end and copses in open ground
			TreeBelt = 3, -- tiles in from each side, and from the far edge, that make the belts
			Copses = 14, -- copse seeds; each takes the open tiles round it
			CopseChance = 0.75, -- the chance each tile round a seed gets a tree
			TreeJitter = 2.5, -- studs a tree stands off its tile's middle
			OpenRows = 3, -- tile rows past the platform kept free of the new trees
			GapReach = 3, -- tiles: the town plan plants a tree where nothing in the crossing stands this near
		},
		-- the stops remade so far: all eleven since step 5 (the Halt in full; the others' landmark buildings
		-- still to get pieces of their own)
		Archetypes = {
			Halt = true,
			CoalYard = true,
			EmergencyVillage = true,
			Infirmary = true,
			Market = true,
			Minehead = true,
			PostTown = true,
			RailwayHotel = true,
			Schoolhouse = true,
			SignalWorks = true,
			Viaduct = true,
		} :: { [string]: boolean },
		MudSeeds = 0.05, -- chance a grass tile is a wet hollow (its neighbours go to mud with it)
		WeedSpacing = 5, -- studs between weed clumps along a path's edge or a wall's foot
		WallWeeds = 0.55, -- chance of a clump at each step along a wall's foot
		WeedClear = 4, -- studs kept clear of every container's search spot
		WeedCap = 160, -- clumps at most a stop (Quality only; Performance hides them)
		IvyCorner = 0.4, -- the chance of ivy at each corner of a building (Quality only)
		IvyFoot = 0.45, -- the chance of ivy along the foot of a front or back wall, for each 20 studs of it
		-- the layout's trees, dressed as the kit's dead and dying ones (their trunks still collide as before)
		Trees = {
			Oak = { "OakDeadA", "OakDeadB", "OakStag" },
			Poplar = { "PoplarDead" },
			Elm = { "OakStag", "OakDeadA" },
			Pine = { "PineDead", "PineDying" },
			Birch = { "BirchDead" },
			DeadTree = { "Snag", "Snag", "OakDeadB" },
			-- the Ground part's tree belts and copses (Builders/StationDressing Snag), as the passed layout drew them
			Snag = {
				"OakDeadB",
				"OakDeadA",
				"PoplarDead",
				"Snag",
				"BirchDead",
				"PineDead",
				"PineDying",
				"OakStag",
			},
		} :: { [string]: { string } },
		-- overgrowth players push through and Hollows cannot see through (Tuning.SightCover)
		GardenHedge = 0.3, -- the chance of a hedge along each edge where rough grass meets a path or cobbles
		HedgeCap = 12,
		HedgeIn = 2.1, -- studs in from the grass tile's edge to the hedge's middle
		Thickets = 0.25, -- the chance of a bramble thicket on each rough-grass tile
		ThicketCap = 8,
		Saplings = 0.8, -- the chance of saplings (one to three) on each rough-grass tile (Quality only)
		SaplingCap = 16, -- was 40: the grounds' copses stand where the saplings did (Quality triangles for them)
		CoverClear = 6, -- studs kept clear between cover and every search spot, door and loose item
		PropClear = 5, -- studs kept clear between cover and any other prop's middle
		-- the stalking grounds (owner 11-18, 11-21: "abundant rather than one tree here and another there"):
		-- clusters of cover on the rough grass, placed so each yard tile has cover in the Stalker's band in as
		-- many directions as the layout allows (Logic/VillageGround.grounds); sight boxes as the hedges'
		Grounds = {
			-- one per cluster, in a seeded order (36 a stop, about 150 to 175 pieces): copses most, ranges of
			-- outbuildings, walls and fences gone over; the ruin and the well yard once each (landmarks). Fewer
			-- entries thin the grounds out (the phone cost scales with the count)
			Kinds = {
				"Ruin",
				"WellYard",
				"Copse",
				"WallRun",
				"Copse",
				"Range",
				"Copse",
				"FenceRun",
				"Copse",
				"WallRun",
				"Copse",
				"WallRun",
				"Copse",
				"Range",
				"Copse",
				"FenceRun",
				"Copse",
				"WallRun",
				"Copse",
				"WallRun",
				"Copse",
				"Range",
				"Copse",
				"FenceRun",
				"Copse",
				"WallRun",
				"Copse",
				"WallRun",
				"Copse",
				"Range",
				"Copse",
				"FenceRun",
				"Copse",
				"WallRun",
				"Copse",
				"WallRun",
			},
			ExtraCopses = 30, -- copses at most past Kinds on the full plan, added only while cover is under CoverFloor
			CoverFloor = 0.66, -- share of route tiles with cover in the Stalker band the full plan tops up to
			Clear = 2, -- studs between one cluster's pieces and another's
			WallClear = 4, -- studs between any piece and a building's walls
			YardLamp = 14, -- studs: a yard gas lamp's pool (a ceiling lamp's is Tuning.Stalk.LampPool)
			EdgeClear = 12, -- studs a cluster's middle keeps from the sinkhole edge's stops (it stays in view)
			Sectors = 8, -- directions round a tile the cover is spread over
		},
		-- a more patient stalk while the stop is remade (Logic/Stalk.settings), D0 -> D1 as Difficulty.Stalk:
		-- with cover all round, the Stalker waits and follows longer before it commits
		Stalk = {
			MinStalkSeconds = { 7, 3 }, -- was 4, 1.5
			MaxStalkSeconds = { 20, 10 }, -- was 12, 6
			BackTurnedSeconds = { 4, 1.8 }, -- was 2.5, 1
		},
	},
	-- Sight-only cover (the station remake's hedges and thickets): non-colliding parts in their own
	-- collision group, which every ray in the game passes through except a Hollow's eyes (HollowService).
	SightCover = {
		Group = "SightCover",
		Eyes = "HollowEyes",
		-- what your character can't see, your camera doesn't show (owner 2026-12-16: players looked over the
		-- stalking cover with the camera): a Hollow hidden from your head by cover or a wall fades out on your
		-- screen only, unless it is this close; its lights still glow. Checked every Every seconds per Hollow
		Hide = { Enabled = true, Near = 7, Fade = 0.25, Every = 0.12 },
	},
	StationPhone = {
		DetailUnder = 1, -- studs: plain, non-colliding station parts smaller than this become Detail
		LightCap = 14, -- lit station lamps kept on, the nearest to the camera
		LightAlways = 25, -- studs: lamps this near always stay lit, whatever the cap
		LightPeriod = 0.5, -- seconds between re-picks as the camera moves
	},
	-- Life at the remade stops (Logic/StationLife, Builders/StationLife, Controllers/StationLifeController):
	-- crows that take off when a crewmate or a Hollow comes near, and what the wind moves (hanging signs,
	-- loose shutters, torn tarps, gates, dripping gutters) with their sounds. Only at stops Tuning.StationRemake
	-- has remade. The server adds marker attachments only: nothing anyone collides with or sees through.
	StationLife = {
		Enabled = true,
		-- the remade stops it has been checked at (each needs a look first: roofs, windows, piers differ)
		Archetypes = { Halt = true } :: { [string]: boolean },
		Crows = 16, -- perched at a stop at most (Quality)
		PhoneCrows = 8, -- under Performance: fewer, no idle head turns, but they still take off (a warning)
		CrowScale = 1.2, -- the kit's crow is life size (1.3 studs); a raven's size reads on a roof 40 studs off
		PerRoost = 4, -- on any one roof, stack, pier or tree
		TreeCrows = 6, -- of Crows, at most this many on the remade trees' branch tips (the rest on roofs, stacks, piers)
		Spacing = 2.2, -- studs between two crows
		CrewStartle = 20, -- studs: a crewmate this near puts a crow up
		HollowStartle = 42, -- studs: a Hollow this near does (crows know it sooner: the warning)
		Follow = 0.6, -- seconds: the rest of a roost follows the first crow up within this
		Chain = 26, -- studs: a roost this near one that went up goes up too, a moment later
		ChainDelay = 0.5,
		Away = 8, -- seconds flying before a crow is out of sight
		Return = { 35, 70 }, -- seconds before it comes back to its perch, if nothing is near it then
		-- seconds between a roost's idle calls, and only from a roost CallFrom studs or more away: a caw close by
		-- always means the crows went up (idle calls near would teach players to tune the warning out)
		CallEvery = { 40, 90 },
		CallFrom = 30,
		Range = 140, -- studs from the camera within which things move (Quality)
		PhoneRange = 50, -- the same under Performance
		Gust = { Every = 11, Calm = 0.15 }, -- seconds between gusts; the wind's floor between them
		Shutters = 0.22, -- chance a window has a loose shutter
		ShutterCap = 6,
		Tarps = 3, -- broken windows with a torn tarp nailed over them, at most
		Gates = 0.5, -- chance a gate pier still has its gate
		GateCap = 3,
		Drips = 6, -- gutters dripping, at most
		Panes = 4, -- broken panes the wind whistles through, at most
		-- what a phone keeps (Performance; owner 12-14: "Crows are the only feature staying in both quality
		-- and performance"): the crows (a warning). Signs, shutters, tarps, gates, gutters, panes and creaks,
		-- with their sounds, are Quality only. None of them collides or blocks sight, so play is the same.
		PhoneKinds = { Crow = true } :: { [string]: boolean },
	},
	Visibility = {
		Radius = 18, -- studs readable all round
		Setting = "Visibility", -- the player attribute a Settings slider writes (studs; nil = Radius)
		RadiusMin = 18,
		RadiusMax = 30,
		-- the slider's starting point, tuned for a dim phone: the top of the measured-safe range, the
		-- nearest it comes to the 31-stud sprint reaction distance and under the 38-stud mood
		-- ceiling (tools/visibility, HANDOFF visibility parts 2-3). Bright screens can turn it down.
		Default = 30,
		AmbientFloor = { 54, 58, 66 }, -- Lighting.Ambient never darker than this (per channel)
		OutdoorFloor = { 88, 96, 110 }, -- Lighting.OutdoorAmbient never darker than this
		ExposureFloor = 0.26, -- Lighting.ExposureCompensation never lower
		DensityCap = 0.62, -- Atmosphere.Density never thicker: 0.78 hid the ground inside 18 studs
		-- phones held sideways (the Compact layout): the floors above rise a little, so only the darkest
		-- areas lift and lit areas keep their contrast (owner 11-29: brighter on phones, keep the dread)
		Phone = {
			AmbientLift = 1.3, -- AmbientFloor x this (1.15 to 12-06: owner "tone it down a bit")
			OutdoorLift = 1.25, -- OutdoorFloor x this (1.12 to 12-06)
			ExposureLift = 0.2, -- added to ExposureFloor (0.1 to 12-06)
			LobbyExposure = 0.06, -- added to the lamp-lit lobby's exposure
		},
		-- the Performance graphics setting lifts the night again, on top of Phone (owner 12-15: mobile
		-- players choose Performance "and they might not be able to see well"); Quality keeps its mood
		Performance = {
			AmbientLift = 1.3, -- AmbientFloor x this
			OutdoorLift = 1.3, -- OutdoorFloor x this
			ExposureLift = 0.15, -- added to ExposureFloor
			-- no shadows under Performance, so the scene reads flat and bright: take some of the direct
			-- light and lift the contrast a touch, a lighter stand-in for shadows (owner 12-17). The floors
			-- above still hold, so the dark never gets harder to see in.
			Direct = 0.78, -- Lighting.Brightness x this
			Contrast = 0.05, -- added to the grade's contrast
			Lift = -0.02, -- added to the grade's brightness (the lamp-lit lobby too)
		},
		-- a cold moonlit edge on the nearest obstacles and tall structures, so silhouettes read
		-- (Highlights: a fixed pool whose Adornee moves, never created per frame)
		Rim = {
			Kinds = {
				"Canopy",
				"GatePier",
				"Chimney",
				"Elm",
				"Statue",
				"Obelisk",
				"DrinkingFountain",
				"NoticeBoard",
			}, -- station props; every station building is rimmed too
			Range = 90, -- studs: nothing further is rimmed
			Max = 8, -- Highlights at once (Performance: MaxPerformance)
			MaxPerformance = 4,
			Color = { 168, 194, 228 }, -- moonlight
			Outline = 0.55, -- outline transparency
			Fill = 0.94, -- fill transparency: the faintest cold wash
			Every = 0.75, -- seconds between choosing the nearest
		},
		-- each station's own cold grade, off cyan (Design step 6, B.3): moon green-grey and blue-grey,
		-- with less desaturation so brick and oxblood still read as materials; weighed in as the
		-- camera steps off the train onto the platform; the train and the lobby stay warm amber.
		-- tint is the ColorCorrection tint, saturation is taken off on top of the night's.
		-- saturation PROVISIONAL 0.10 (0.08..0.14)
		Grades = {
			Default = { tint = { 216, 224, 218 }, saturation = 0.1 }, -- moon green-grey
			Halt = { tint = { 212, 220, 226 }, saturation = 0.1 }, -- plain blue-grey
			CoalYard = { tint = { 216, 218, 208 }, saturation = 0.12 }, -- soot olive
			SignalWorks = { tint = { 210, 218, 226 }, saturation = 0.1 }, -- steel blue-grey
			Market = { tint = { 220, 222, 210 }, saturation = 0.1 }, -- olive-grey
			Viaduct = { tint = { 210, 218, 228 }, saturation = 0.1 }, -- high cold air
			Minehead = { tint = { 210, 220, 212 }, saturation = 0.12 }, -- damp green-grey
			Schoolhouse = { tint = { 218, 222, 216 }, saturation = 0.1 }, -- chalk grey
			Infirmary = { tint = { 212, 222, 212 }, saturation = 0.12 }, -- gaslit green-grey (was carbolic cyan)
			RailwayHotel = { tint = { 222, 222, 212 }, saturation = 0.08 }, -- faded olive
			PostTown = { tint = { 214, 220, 224 }, saturation = 0.1 }, -- slate
			EmergencyVillage = { tint = { 218, 220, 206 }, saturation = 0.12 }, -- mud olive
		},
		GradeRamp = 8, -- studs past the platform edge over which the grade comes in
		-- what all this may cost: one light per player (their lantern), one shadow-casting
		-- light (your own cone, Quality only), and under Performance simpler variants
		Budget = {
			Shadows = 1, -- shadow-casting lights this adds (Performance: none)
			LanternCull = 90, -- Performance: crewmates' lanterns further than this switch off
			ConeRangePerformance = 26, -- Performance: the forward cone's shorter reach
		},
		--[[
			The chase (the only chase effect; Logic/Visibility.chaseStep): a Hollow on the hunt
			whose nearest crew member is you, within Detect. A sudden black flicker, then the dark
			stays: the ambient dims, the remaining lights dim but reach a little further, the dread
			vignette all but goes. Escaped Hold seconds, it snaps back a shade brighter than
			normal, and the night settles back over ReliefFade. The floor still holds throughout.
		]]
		Chase = {
			Detect = 60, -- studs: a hunting Hollow this close, nearest to you, is chasing you
			Hold = 4, -- seconds out of detection before the relief
			ReliefFade = 10, -- seconds the relief takes to settle back to the normal dark
			Ambient = 0.5, -- the ambient and outdoor ambient's share while chased
			Brightness = 0.6, -- Lighting.Brightness's share while chased
			Exposure = 0.18, -- exposure taken off while chased
			LightBrightness = 0.65, -- the station's own lamps: dimmer
			LightRange = 1.15, -- but reaching a little further
			Vignette = 0.08, -- the dread vignette's share while chased
			ReliefExposure = 0.1, -- exposure added at the relief's start, easing away
			-- the flicker: black opacity from each time (seconds after it starts) to the next
			Flicker = { { 0, 0.94 }, { 0.05, 0 }, { 0.11, 0.85 }, { 0.17, 0.1 }, { 0.24, 0.92 }, { 0.36, 0 } },
		},
	},

	--[[
		The void mist along the sinkhole edge (prompts/VM1-VM7, Logic/VoidMist). The edge zone is
		the BufferDepth strip on the train side of each EdgeRail: it damages after EntryGrace and
		its current takes away outward speed above CurrentMaxOut x (1 - depth), so you wade to a
		stop at the rail. Every value is a starting point to tune in playtest.
	]]
	VoidMist = {
		BufferDepth = 6, -- studs of edge zone in front of the rail
		DamagePerSecond = 8, -- in the edge zone, after the grace (fog damage is its own)
		TickInterval = 0.25,
		EntryGrace = 0.5, -- seconds in the zone before the first tick
		-- outward studs/s allowed at the zone's inner face, 0 at the rail: the crew's walk (Crew.WalkSpeed),
		-- so a walk slows from the face on (the design's 12 assumed a 16 walk; at 21 it was a jolt)
		CurrentMaxOut = 21,
		ProximityRange = 8, -- studs over which the tint and hum come in
		TintSaturation = -0.15, -- saturation added at full proximity
		IdleSeconds = 12, -- no input this long, within IdleRange of the edge mist: it thickens
		IdleRange = 10,
		IdleFadeIn = 3, -- seconds the idle reaction takes to come in
		IdleFadeOut = 0.5, -- and to go on any input
		HumSmoothing = 1, -- per second: how fast the hum follows its target volume
		IdleOpacityBoost = 0.15, -- transparency taken off the mist while idle near it
		IdleHumMult = 1.5,
		HumVolume = 0.3,
		RescueDamage = 15,
		SafeSampleInterval = 0.5, -- seconds between last-safe-spot samples
		KillDrop = 40, -- studs under the station ground that count as fallen
		WallHeight = 50, -- the EdgeRail's height: no jump clears it
		Presets = {
			Teal = { mist = { 58, 90, 94 }, tint = { 200, 222, 223 } },
			Slate = { mist = { 74, 85, 96 }, tint = { 208, 214, 220 } },
			Amber = { mist = { 107, 90, 58 }, tint = { 230, 220, 200 } },
		},
		DefaultPreset = "Teal",
		Debug = false,
	},

	-- Two Outfitter cards a row, with lamplight, card stock and interaction cues.
	ShopTiles = {
		Enabled = true,
		Columns = 2,
		Gap = 10,
		CardHeight = 180,
		LabelHeight = 80,
		Punch = 10,
	},
	-- The remade lanterns: every lantern a real lamp with its own outline (Visual/LanternForms), glass
	-- and light in flame colours only (each lantern's `remake` in Config/Cosmetics). On from 2026-12-08.
	-- Off keeps the part-built lanterns. Reach and brightness rules are unchanged either way.
	LanternForms = {
		Enabled = true,
	},
	-- The stations' lamp look and sinkhole edge (owner, 11-16: no white or modern light; no glow
	-- along the edge). Off: everything as before.
	StationLook = {
		Enabled = true,
		-- every lamp, lantern and lit window burns as a gas or oil flame: a light whose blue runs above
		-- FlameBlue[1] of its red is pulled toward Flame, fully by FlameBlue[2]. White and electric
		-- light becomes Flame; moonlight keeps its colour (Logic/LampTone). The edge's red danger
		-- lamps go with the edge below.
		Flame = { 255, 160, 72 },
		FlameBlue = { 0.3, 0.6 },
		Glass = 0.82, -- the lamp glass glows at this share of its light: amber, not a white tube
		-- The two settings (owner 12-14), the same lamps in the same places and the same flame colour on both.
		-- Performance: a steady, even pool (no flicker, no guttering fit), no shadows; only the lamps nearest
		-- the camera are lit (Tuning.StationPhone LightCap/LightAlways), the far ones glow in their glass only.
		-- Quality: the same pools of light (owner 12-15: the Performance lighting looked better than every lamp
		-- lit, which filled the dark in), plus a gentle flicker and shadows from the ShadowCap lamps nearest the
		-- camera within ShadowReach (a shadow-casting light is the dearest kind).
		Tiers = {
			Steady = 0.96, -- Performance: each lamp at this share of its brightness (Quality's mean)
			Flicker = 0.04, -- Quality: the breathing's depth either way of Steady
			ShadowCap = 6,
			ShadowReach = 60, -- studs from the camera
			PhoneLift = 1.38, -- Performance: every station lamp this much brighter (owner 12-15: "about 15%", then "20% more")
			-- both settings: every station lamp's reach x this, so each throws a clear pool on the ground
			-- under it (owner 12-15: the heads read as small orange squares and barely lit the platform)
			PoolRange = 1.5,
		},
		-- The edge (owner 11-17: no glow anywhere, nothing people placed there): the ground itself is
		-- the barrier. Every edge tile is one torn piece of ground (Config/StationKit EdgeLipA-C:
		-- paved and sheer, turf crumbling, paved and slumped with flags thrown up), no rope, stakes,
		-- danger lamps or glowing seams. The unseen stop (EdgeRail) is unchanged.
		EdgeLips = { "EdgeLipA", "EdgeLipB", "EdgeLipC" },
		EdgeTile = 12.6, -- the pieces' length along the edge (a tile is 12; they overlap their neighbours)
		EdgeOverlap = 0.7, -- studs each piece reaches past its tile, shared between both ends
		EdgeYaw = 3, -- degrees a piece turns off the rail's line, either way
		EdgeShift = 0.25, -- studs a piece may sit back from the rail, toward the hole
		Tint = 0.3, -- how far a piece is tinted toward the stop's own ground colour
		-- Per stop type: the odds of each piece (A, B, C), and the stop's own things that can be seen
		-- going over the lip (StationDressing builders; Quality only, never colliding)
		EdgeBy = {
			Default = { lips = { 2, 2, 1 }, slips = {} },
			Halt = { lips = { 2, 3, 1 }, slips = { "FencePicket" } },
			Tutorial = { lips = { 2, 3, 1 }, slips = { "FencePicket" } }, -- the half-size Halt of the tutorial ride
			CoalYard = { lips = { 2, 0, 3 }, slips = { "Siding", "MineCart" } },
			SignalWorks = { lips = { 2, 1, 2 }, slips = { "Siding", "FenceIron" } },
			Market = { lips = { 3, 1, 2 }, slips = { "Barrels", "Cart" } },
			Viaduct = { lips = { 1, 0, 3 }, slips = { "FenceIron" } },
			Minehead = { lips = { 1, 2, 2 }, slips = { "MineCart", "Wheelbarrow" } },
			Schoolhouse = { lips = { 1, 2, 1 }, slips = {} }, -- no fence slips: keeps the stop under the phone triangle budget
			Infirmary = { lips = { 2, 2, 1 }, slips = { "FenceIron", "Planter" } },
			RailwayHotel = { lips = { 2, 1, 1 }, slips = { "Planter", "FenceIron" } },
			PostTown = { lips = { 3, 1, 2 }, slips = { "PillarBox", "FenceRail" } },
			EmergencyVillage = { lips = { 1, 3, 1 }, slips = { "FenceRail", "Haystack" } },
		} :: { [string]: { lips: { number }, slips: { string } } },
		SlipEvery = 9, -- about one edge tile in this many has something going in
		SlipWidth = 8, -- tiles narrower than this have none; nothing slipping is wider
		SlipTilt = { 18, 34 }, -- degrees it has tipped toward the hole
		SlipSink = 0.6, -- studs its foot has gone under the lip
		-- Near the lip (Controllers/MistController): a cold draught rising out of the hole and grit now
		-- and then trickling over, louder the nearer you stand. No earth groan: the game's only deep
		-- rumbles are the collapse warning and the omens, and an idle one here would teach players to
		-- tune them out.
		Lip = {
			Range = 14, -- studs from the rail's line where it starts
			DraughtVolume = 0.9, -- the draught's loudness at the rail
			Smoothing = 4, -- how quickly the draught follows (per second)
			GritEvery = { 3.5, 9 }, -- seconds between trickles
			GritGain = 0.35, -- the gravel take's share of its own loudness, at the rail
			GritPitch = { 0.55, 0.8 }, -- pitched down: small stones going a long way down
			GritBits = { 4, 9 }, -- dust puffs falling with it (Quality only)
			Dust = { 92, 78, 64 },
		},
		-- The hole past the edge (Scenery/Features): no embers or glow of its own. Cold mist rises out of
		-- the open void (not under the station), lit only by the lamps and the moon, in place of the
		-- dark smoke column; dead trees lean out over the far rim.
		Hole = {
			RiseFrom = -70, -- studs: where the mist starts, under the fog sea
			Rate = 1.2, -- puffs a second per 10,000 square studs of open void
			Life = { 12, 16 }, -- seconds
			Speed = { 2, 3 }, -- studs a second: the mist stays down in the hole, thinning out 20-45 under the lip
			FogSea = -46, -- studs: the fog sea under the lip sits this deep (30 when off), so the torn face shows
			Mist = { { 112, 118, 126 }, { 84, 90, 98 } }, -- cold grey, darker as it rises
			Leaners = { 2, 3 }, -- dead trees leaning out over the far rim (more breaks the hole's part budget)
			Lean = { 12, 28 }, -- degrees out over the hole
		},
		-- the void mist along the edge (Scenery/EdgeMist) with the torn edge on: it no longer has to hide
		-- the yard's straight cut, so it starts past the torn lip, rises less and its sea lies deeper
		Mist = {
			Out = 3, -- studs further out than the rail's line + RailBack
			VeilTop = { 1, 3 }, -- studs over the yard the veil reaches (3..9 off)
			SeaDrop = 12, -- studs under the yard the sea lies, a second layer twice as deep (4 off)
		},
	},
}

return table.freeze(Tuning)

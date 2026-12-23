--!strict
--[[
	The tutorial: a player's first Runs runs (profile.tutorialRuns counts them; Logic/Tutorial).
	A ROUGH DRAFT for the owner to tune: every stage and value lives here, no logic.

	The crew rides at its least experienced player's tier (the NPC errands' lowest-stage rule).
	Tier 1 is a first run, 2 the second, 3 the third; past them, none of this applies.

	stop1Cap        at most this many Hollows at stop 1 (nil: the threat curve alone)
	stop1Dormant    and they all start asleep (no wanderer, no fog spawns there)
	safeLightScale  SafeLight radii (parts tagged SafeLight, attribute Radius) scale by this;
	                Hollows never enter a lit radius. 0 or nil: the lights are only lamps
	grace           seconds after you step off the train before any Hollow comes for you
	zoneDegrees     skill-check zone width for the whole run (nil: Difficulty.SkillCheck.ZoneByStop)
	postGrab        immunity and stagger after breaking free, at every stop
	scriptedGrab    the scripted Hollow (ScriptedGrab.Kind) at ScriptedGrab.Stop, to teach the skill check
	quietUntilStop  stops 1..this: no wanderer and no timed events (no Surge), so only the
	                planned first-run encounters happen (docs/FINAL-DESIGN.md Design step 5)
	sighting        stop 1's scripted Stalker sighting (Sighting below; E2's treatment arm)
	stop3Stalker    stop 3 holds one awake Stalker, a wanderer that stalks the first player
	                Stop3.AwayStuds or more from the train, and nothing else

	First run (tier 1, Design step 5): stop 1 no attacks and the sighting, no leak on the first cruise;
	stop 2 the scripted Stalker (pursuit 24, lunge 40, the first-strike guard); stop 3 the
	stalking wanderer. Tier 2 keeps zone 100 and grace 15 without a scripted grab.
]]

export type PostGrab = { immunity: number, stagger: boolean }

--[[
	A tutorial prompt: shown once per run, on runs of tier `tier`, when `when` first happens
	(Controllers/TutorialController). {KEY} becomes SPACE, A or TAP for the input device.
	  RunStart    the run begins (boarding, or the first junction)
	  OffTrain    you first step off the train
	  AwayFromTrain  you have been off the train AwaySeconds
	  NearEdge    you come within EdgeDistance of a sinkhole-edge marker (tag SinkholeEdge)
	  Grabbed     a Hollow seizes you
	  Cruise      the train is running between stops
	  Leak        a steam leak opens aboard
	  LastLightLeak  a steam leak opens in the Last Light car
	  Junction    the vote for the next stop opens
	  Full        your backpack is full
	  Seated      you have sat down
	  Stoke       a cruise, while firing by hand is on (Config/Stoking)
	  (Exhausted, the old stamina prompt's moment, was cut: the bar and the panting say it)
]]
-- touch: the wording on a phone or tablet (the keys in `text` mean nothing there)
-- anyRun: also shown outside the tutorial runs, the first time it happens (still once ever)
-- inline: drawn on its own screen from tier 1 up to `tier`, because the HUD slot is out of sight at that moment
-- intro / skipIntro: shown only on, or never on, the tutorial ride
export type Prompt = {
	id: string,
	tier: number,
	when: string,
	text: string,
	touch: string?,
	inline: boolean?,
	anyRun: boolean?,
	intro: boolean?, -- only on the first visit's tutorial ride (run.intro, Tuning.Run.Intro)
	skipIntro: boolean?, -- never on the tutorial ride (another prompt covers that moment there)
}

export type Tier = {
	stop1Cap: number?,
	stop1Dormant: boolean,
	safeLightScale: number,
	grace: number,
	zoneDegrees: number?,
	postGrab: PostGrab?,
	scriptedGrab: boolean,
	quietUntilStop: number?,
	sighting: boolean,
	stop3Stalker: boolean,
}

local POST_GRAB: PostGrab = table.freeze({ immunity = 5, stagger = true })

local Tiers: { Tier } = {
	table.freeze({
		stop1Cap = 0, -- no attacks at all on a first run's stop 1: only the sighting
		stop1Dormant = true,
		safeLightScale = 1,
		grace = 25,
		zoneDegrees = 100,
		postGrab = POST_GRAB,
		scriptedGrab = true,
		quietUntilStop = 2,
		sighting = true,
		stop3Stalker = true,
	}),
	table.freeze({
		stop1Cap = 1,
		stop1Dormant = true,
		safeLightScale = 0.7,
		grace = 15,
		zoneDegrees = 100,
		postGrab = POST_GRAB,
		scriptedGrab = false,
		quietUntilStop = nil,
		sighting = false,
		stop3Stalker = false,
	}),
	table.freeze({
		stop1Cap = nil,
		stop1Dormant = false,
		safeLightScale = 0.45,
		grace = 10,
		zoneDegrees = nil,
		postGrab = POST_GRAB,
		scriptedGrab = false,
		quietUntilStop = nil,
		sighting = false,
		stop3Stalker = false,
	}),
}

return table.freeze({
	Runs = 3,
	Tiers = table.freeze(Tiers),

	-- SafeLight radii before the tier's scale (studs). The train's lights sit along the
	-- platform side of the train; the lamps are the platform's lamp posts.
	SafeLight = table.freeze({
		Tag = "SafeLight",
		TrainRadius = 34,
		LampRadius = 16,
		-- where the teaching Hollow comes (ScriptedGrab.Stop) the yard's lamp pools are SafeLights
		-- too: a lit way out across the bigger stop, darkness between the pools (StationService)
		YardLampsAtStop = 2,
	}),

	-- Design step 5 installs this tier-1 stop-2 encounter; absolute speeds ignore normal scaling. The id keeps
	-- its old name; the encounter is ScriptedGrab.Kind's (a Stalker since 2026-11-18).
	FirstCrawler = table.freeze({
		Tier = 1,
		Stop = 2,
		ChaseSpeed = 24,
		LungeSpeed = 40,
		LungeSeconds = 0.55,
		WarningSeconds = 1.5,
	}),

	-- The first run's teaching Hollow (tier 1, stop 2): it comes for the first player who is off
	-- the train once their grace is over, at FirstCrawler's absolute speeds behind the
	-- first-strike guard; its hold has the oversized zone and cannot kill. Sprinting away works.
	ScriptedGrab = table.freeze({
		Stop = 2,
		-- a Stalker (owner, 2026-11-18: "switch to stalker"): the Crawler is put off to the Official Release
		Kind = "Stalker",
		AfterGrace = 4, -- seconds after the player's grace ends
		Distance = 18, -- studs from the player it claws up
		ChaseScale = 0.55, -- only if a scripted Hollow ever runs outside FirstCrawler's stop
		ZoneDegrees = 100,
	}),

	-- Stop 1's scripted sighting (Design step 5, FIXED; E2's treatment arm). `Enabled` decides while E2
	-- is off (Config/Experiments); E2's arm decides while it runs. A harmless Stalker appears in
	-- sight of a crew member off the train, holds the Stalk freeze, then withdraws at walking pace.
	Sighting = table.freeze({
		Enabled = false, -- owner 12-19: removed from the first run
		Kind = "Stalker",
		Near = 15, -- studs from that player: inside Visibility RadiusMin 18 at every setting
		Far = 17,
		Fallback = 24, -- the nearest legal point up to this when none fits 15-17
		LampMargin = 4, -- studs outside every lamp pool, at the light's edge
		MinSeconds = 3, -- held at least this long after anyone first sees it
		FacedSeconds = 1, -- faced this long (after the minimum): it withdraws
		SeenSeconds = 1.5, -- every living off-train member has seen it this long: it withdraws
		MaxSeconds = 12, -- it withdraws by now whatever happens
		WithdrawSeconds = 8, -- walking away, then it is gone
		RetrySeconds = 1, -- no spot in view yet: look again this often while someone is off the train
		-- it only appears ahead of the player, and only time with it on screen counts as seen: placed anywhere
		-- in line of sight (behind too) and counted by line of sight alone, it could come and go behind a
		-- player who never saw it (owner's phone run, 12-05: "at the very first stop ... i didnt see the stalker once")
		SpawnDegrees = 40, -- placed within this of where the player faces (the camera, in the Locked view)
		ViewDegrees = 55, -- seen: in line of sight and within this of where a player faces
	}),

	-- Stop 3 of a first run: one Stalker, a wanderer-with-stalk (Design step 5, FIXED).
	Stop3 = table.freeze({
		Stop = 3,
		Kind = "Stalker",
		AwayStuds = 20, -- it targets only a player this far from the train
	}),

	-- Shown to a crew member riding below their own tier (Logic/Tutorial.crewTier).
	NewHandPace = "The train is keeping to a new Hand's pace for this run.",

	-- ROUGH DRAFT: the owner rewrites these freely. Order is the order they queue in.
	Prompts = table.freeze({
		-- run 1: moving, looting, the light, the edge
		{
			id = "Move",
			tier = 1,
			when = "RunStart",
			text = "Hold Shift to run.",
			touch = "Tap RUN to run, and tap it again to walk.",
		},
		{
			id = "Loot",
			tier = 1,
			when = "OffTrain",
			text = "Search crates and bags with E, and carry any coal and parts back to the train.",
			touch = "Tap crates and bags to search them, and carry any coal and parts back to the train.",
		},
		{
			id = "Drop",
			tier = 1,
			when = "Full", -- the first time the backpack is full (clutter list E2)
			text = "Your backpack is full, so take it back to the train or drop what you do not need.",
			touch = "Your backpack is full, so take it back to the train or drop what you do not need.",
		},
		{
			id = "Light",
			tier = 1,
			when = "AwayFromTrain",
			-- the SafeLights are the platform lamps and the train's lights, on tutorial runs only
			text = "The train's lights always keep Hollows back, and on your first runs so do platform lamps.",
		},
		{
			id = "Edge",
			tier = 1,
			when = "NearEdge",
			text = "The far edge falls into a sinkhole. The mist that comes from it will harm you.",
		},
		{
			id = "Face",
			tier = 1,
			when = "Stalked",
			skipIntro = true, -- owner 12-10: a tutorial-only rule, cut from the tutorial ride
			text = "A Hollow stands still while you face it, though a passing glance will not hold it long.",
		},
		{
			id = "Bell",
			tier = 1,
			when = "BackAboard",
			text = "When you are ready to leave, ring the bell beside the saloon's platform door.",
			touch = "When you are ready to leave, tap the bell beside the saloon's platform door.",
		},
		{
			id = "Firebox",
			tier = 1,
			when = "Stoke",
			skipIntro = true, -- one short stop: the fire needs no tending on the tutorial ride
			text = "On a long ride, stoke the fire on the footplate by clicking wherever it burns dull.",
			touch = "On a long ride, stoke the fire on the footplate by tapping wherever it burns dull.",
		},
		-- run 2: the skill check
		{
			id = "SkillCheck",
			tier = 2,
			when = "Grabbed",
			text = "Press {KEY} as the marker crosses the amber.",
			touch = "Tap as the marker crosses the amber.",
			inline = true,
		},
		-- run 3: the hull, leaks, stamina, voting
		{
			id = "Hull",
			tier = 3,
			when = "Cruise",
			text = "Keep an eye on the hull, and repair it with parts at the Workbench.",
		},
		{
			id = "Leaks",
			-- first run (owner 12-09: drill leaks in; 1 of 58 newcomers patched one, newcomer audit 12-08)
			tier = 1,
			when = "Leak",
			skipIntro = true,
			text = "A steam leak has opened aboard, so follow the red mark and seal it with a part.",
		},
		{
			id = "LastLightLeak",
			tier = 1,
			when = "LastLightLeak",
			text = "The Last Light car is leaking and needs parts brought to the Workshop's workbench.",
			anyRun = true,
			skipIntro = true,
		},
		-- the first visit's tutorial ride (owner wording pass, 12-10)
		{
			id = "IntroLeak",
			tier = 1,
			when = "Leak",
			intro = true,
			text = "Steam is wearing down the hull here. Hold E on the red mark to seal it with a spare part.",
			touch = "Steam is wearing down the hull here. Press and hold the red mark to seal it with a part.",
		},
		-- a bench sits you down when you step on it, and only a jump gets you up
		{
			id = "Seated",
			tier = 1,
			when = "Seated",
			text = "Press {KEY} to stand up.",
			touch = "Tap the jump button to stand up.",
			anyRun = true,
		},
		{
			id = "Voting",
			tier = 3,
			when = "Junction",
			text = "Choose a ticket to vote for the next stop. The more dangerous stops hold the better loot.",
			inline = true,
		},
	} :: { Prompt }),
	PromptSeconds = 7, -- each prompt stays this long (time behind another screen does not count)
	PromptGap = 1.2, -- seconds between one prompt and the next
	AwaySeconds = 8,
	EdgeDistance = 30,
	-- the tutorial ride is scripted, not left to where the player wanders: its edge tip also comes this many
	-- seconds after stepping off, near a sinkhole edge or not (Controllers/TutorialController)
	IntroEdgeSeconds = 18,
	EdgeTag = "SinkholeEdge",

	-- The owner's account: the only one the `/tutorial` chat command answers.
	OwnerUserId = 11744048795,
})

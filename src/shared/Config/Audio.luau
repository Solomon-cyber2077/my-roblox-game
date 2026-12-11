--!strict
--[[
	Sound cues. Every id is from Roblox's licensed audio library (Pro Sound
	Effects and Roblox's own uploads), so they are cleared for use in any
	experience without uploading anything.

	volume     0..1 base volume
	maxSeconds stop a long recording early
	spatial    true plays at a world position (3D falloff)
	loop       for beds and machinery
	group      a SoundGroup of its own (beside the main one, so ducking the mix leaves it alone)
	rollOff    studs a spatial cue carries before it falls silent (default 220)
	with       another cue played together with this one (a layered sound)
	start      seconds into the recording where its sound begins (measured; many library takes open on
	           silence or room tone, which a short maxSeconds would otherwise play instead of the sound)
	gap        seconds before the same cue may play again (a burst of the same event is one sound)
	voices     the most copies of this cue playing at once, inside its tier's cap (so one busy
	           source, a pack of Hollows or a collapsing yard, cannot fill the tier by itself)
	mix        where it sits in the mix (AudioController; tiers in Config/AudioPriority): "Ambience"
	           (the beds the Settings volume turns down), "Outdoor" (ambience out in the night,
	           muffled by the carriage walls), "Cues" (threat: everything below ducks hard under
	           it), "Steps" and "Feedback" (footsteps and the player's own sounds), "Piano" (the
	           lobby piano, under everything). The Warnings group sits above them all.
]]

export type Cue = {
	id: number,
	volume: number,
	maxSeconds: number?,
	spatial: boolean?,
	loop: boolean?,
	pitch: number?,
	group: string?,
	rollOff: number?,
	mix: string?,
	with: string?,
	start: number?,
	gap: number?,
	voices: number?,
	loopRegion: { number }?, -- seconds { from, to } a loop keeps to
}

local Cues: { [string]: Cue } = {
	Whistle = { id = 9119628070, start = 0.23, volume = 6.96, maxSeconds = 4 }, -- 30% under 9.94 (owner, 12-04)
	-- the co-op ping: two soft knocks from the pinger ("Window Knocks 5", light and short)
	Ping = {
		id = 9120758253,
		volume = 3.2,
		maxSeconds = 0.45,
		pitch = 1.15,
		spatial = true,
		rollOff = 180,
		mix = "Feedback",
		with = "LanternRattle", -- the lantern's brass rattles as it goes up
	},
	-- a stalking Hollow between cover: now and then a board creaks or a pebble skips (Design step 7)
	-- the Stalker's torn coat dragging on its limping step (HollowAnimator): the same "Cloth Flap 19"
	-- take as Jump, low and quiet, cut short
	StalkCoat = {
		id = 9113820125,
		volume = 0.9,
		spatial = true,
		rollOff = 30,
		maxSeconds = 0.35,
		pitch = 0.75,
		mix = "Steps",
	},
	StalkCreak = {
		id = 9114129572,
		start = 0.08,
		volume = 1.96,
		maxSeconds = 0.9,
		pitch = 0.55,
		spatial = true,
		rollOff = 40,
		mix = "Cues",
	},
	StalkPebble = {
		id = 15675059323,
		volume = 1.77,
		maxSeconds = 0.4,
		pitch = 2.1,
		spatial = true,
		rollOff = 35,
		mix = "Cues",
	},
	Departure = { id = 9119628064, volume = 7.07, maxSeconds = 5 },
	Brakes = { id = 9114659986, volume = 1.55 },
	DoorsOpen = { id = 9120301474, volume = 2.37 },
	-- crossing the carriage door (Controllers/ThresholdController): a heavy door, muffled (ProSoundEffects
	-- "Door Bang Rattle 8", heavy double doors, Creator Store)
	DoorThud = { id = 9114129572, start = 0.08, volume = 1.96, maxSeconds = 1.2, pitch = 0.78 },
	Alarm = { id = 9113085203, start = 1.21, volume = 3.18, maxSeconds = 2.5, mix = "Cues" },
	Deposit = { id = 9113849492, volume = 4.64, mix = "Feedback" },
	Loot = { id = 17208319162, volume = 1.99, mix = "Feedback" },
	Heal = { id = 9114171855, volume = 7.35, mix = "Feedback" },
	-- a Hollow's blow landing on you ("Punch Some Crack And Thud 2")
	Hit = { id = 9117971636, start = 0.18, volume = 2.51, maxSeconds = 0.6, mix = "Feedback" },
	HollowSpawn = { id = 9125475729, volume = 4.98, spatial = true, mix = "Cues" },
	HollowStrike = { id = 9125471724, volume = 1.14, spatial = true, mix = "Cues" },
	Flash = { id = 9113024908, volume = 2.84, spatial = true, mix = "Feedback" },
	FlareLaunch = { id = 12222095, start = 0.1, volume = 0.91, spatial = true, maxSeconds = 3 },
	FlareBurst = { id = 9114361763, volume = 0.94, spatial = true, maxSeconds = 3 },
	Toll = { id = 9113804436, start = 0.07, volume = 2.46, maxSeconds = 4 },
	Eliminated = { id = 9126213744, volume = 1.71, mix = "Feedback" },
	-- A low, mournful loss cue (the same cleared library recording as Eliminated,
	-- slowed into a dark bell-like fall; the client adds the character's position).
	Death = {
		id = 9126213744,
		volume = 1.62,
		maxSeconds = 4.5,
		pitch = 0.62,
		spatial = true,
		rollOff = 90,
		mix = "Cues",
	},
	Rumble = { id = 9113218938, volume = 1.83, spatial = true, maxSeconds = 2.5, gap = 1, voices = 2 },
	-- deep booms rolling far off ("Artillery Distant 2", listed for thunder), not the slam's rumble
	Thunder = { id = 9113169432, start = 0.35, volume = 4.91, maxSeconds = 5, pitch = 0.9 },
	Collapse = {
		id = 9118582680,
		start = 0.9,
		volume = 1.97,
		spatial = true,
		maxSeconds = 3,
		gap = 0.6,
		voices = 3,
	},
	SteamLeak = { id = 9116496074, volume = 1.5, spatial = true, loop = true },
	-- the display engine in the hall blowing its drain cocks at rest (Controllers/TrainVisualsController):
	-- the steam leak, short and a little higher
	DrainCocks = {
		id = 9116496074,
		volume = 1.1,
		spatial = true,
		rollOff = 90,
		maxSeconds = 1.6,
		pitch = 1.15,
		mix = "Ambience",
	},
	-- A line's end (Config/Endings, Controllers/EndingController): only the engine's own sounds, all
	-- from takes already in the game. The air-brake hiss settling the train
	EndBrakes = { id = 9114659986, volume = 1.4, maxSeconds = 3, pitch = 0.92 },
	-- a second, short crow of the whistle after the first (the same "Single Blows Airy 2" take, cut short)
	EndWhistleCrow = { id = 9119628070, start = 0.23, volume = 8.5, maxSeconds = 0.9, pitch = 1.04 },
	-- the buffers closing up as she stops ("Door Bang Rattle 8", far lower: iron on iron)
	EndBuffers = { id = 9114129572, start = 0.08, volume = 2.2, maxSeconds = 1.3, pitch = 0.52 },
	-- the firebox door shut for the last time ("Stove Doors 8", the Stoker's take, low and close)
	EndFirebox = { id = 9119645362, start = 1.36, volume = 1.2, maxSeconds = 1, pitch = 0.7 },
	-- the safety valve lifting: the steam release, long and lower
	EndBlowOff = { id = 9116496074, volume = 1.7, maxSeconds = 3.2, pitch = 0.82 },
	-- the long whistle that closes the Long Line, held and a little lower
	EndWhistleLong = { id = 9119628070, start = 0.23, volume = 9.5, maxSeconds = 5.5, pitch = 0.86 },
	Victory = { id = 9112766203, volume = 3.62, maxSeconds = 6 },
	Purchase = { id = 9113728042, volume = 0.95, mix = "Feedback" },
	-- a stop's Brass banked (FxController): the same till, shorter and a touch brighter
	BrassPop = { id = 9113728042, volume = 0.8, maxSeconds = 0.9, pitch = 1.08, mix = "Feedback" },
	Clutch = { id = 9125573009, start = 0.61, volume = 5.97, maxSeconds = 2, mix = "Feedback" },
	Click = { id = 15675059323, volume = 1.76, mix = "Feedback" },
	-- UI sounds, Creator Store (ProSoundEffects), chosen 2026-10-17 for audition (HANDOFF.md lists them)
	MenuClick = { id = 9120300134, volume = 1.01, maxSeconds = 0.25, pitch = 0.9, mix = "Feedback" }, -- "Typewriter Key 2"
	-- a vote lands: heavy paper, then the brass clip ("Paper Tear Heavy Paper Bag Slow Rustle 5")
	TicketStamp = {
		id = 9125725195,
		start = 0.61,
		volume = 1.54,
		maxSeconds = 0.7,
		with = "BrassClick",
		mix = "Feedback",
	},
	BrassClick = { id = 9117028601, volume = 2.52, maxSeconds = 0.3, pitch = 0.85, mix = "Feedback" }, -- "Moviola Toggle Switch 6"
	-- a skill-check hit in a grab: the warning bell's recording, pitched up and cut to its first
	-- strike, so it lands as a small hand-bell tick rather than a toll
	SkillHit = {
		id = 9113804436,
		start = 0.07,
		volume = 1.21, -- +10% (owner, 11-10)
		maxSeconds = 0.3,
		pitch = 2.6,
		mix = "Feedback",
	},
	-- the ticket's stamp coming down ("Table Hit Hand Smacks On Wood Table 14")
	TicketPunch = { id = 9119909448, volume = 0.87, maxSeconds = 0.6, pitch = 0.8, mix = "Feedback" },

	-- the hull's Emergency bell (Controllers/HullController): a brass hand bell, not the electric
	-- alarm bell (owner, 11-10: "historical"): the tolling bell's recording, high and cut to one
	-- bright strike with its ring
	HullBell = {
		id = 9113804436,
		start = 0.07,
		volume = 1.6,
		maxSeconds = 1.4,
		pitch = 1.9,
		mix = "Cues",
	},

	-- Departure warnings (Controllers/DepartureClock), from the recordings above
	WarnTick = { id = 15675059323, volume = 1.76, maxSeconds = 0.4, pitch = 1.7, group = "Warnings" },
	WarnBell = {
		id = 9113804436,
		start = 0.07,
		volume = 2.45,
		maxSeconds = 4,
		pitch = 1.15,
		group = "Warnings",
	},
	-- the locomotive's long whistle, heard across the whole stop
	WarnWhistleLong = {
		id = 9119628070,
		start = 0.23,
		volume = 7, -- 30% under 10, with the train whistle (owner, 12-04)
		maxSeconds = 6,
		pitch = 0.9,
		spatial = true,
		group = "Warnings",
		rollOff = 1600,
	},

	-- Beds
	TrainRun = { id = 9120247081, volume = 1.74, loop = true, mix = "Ambience" },
	Wind = { id = 9113286969, volume = 7.95, loop = true, mix = "Outdoor" },
	StationEerie = { id = 9125440141, volume = 10, loop = true, mix = "Outdoor" },
	DepotHall = { id = 9114872503, volume = 3.29, loop = true, mix = "Ambience" },
	-- people waiting in the hall, under the hall's own bed and the piano (owner 11-07, life pass): a large,
	-- reverberant crowd with footsteps and a far door (Pro Sound Effects, asset 9112823809)
	HallMurmur = { id = 9112823809, volume = 0.55, loop = true, mix = "Ambience" },
	-- the saloon's crockery rattling on its saucers at speed, now and then over a rail joint
	-- ("Dishes Shaking 6", Pro Sound Effects; Controllers/TrainVisualsController)
	SaloonCrockery = {
		id = 9114118300,
		volume = 0.45,
		spatial = true,
		rollOff = 30,
		maxSeconds = 2.5,
		gap = 5,
		mix = "Ambience",
	},
	-- a failing gas lamp sputtering as it gutters at a stop: the game's own fire hiss, short and higher
	-- (Controllers/StationVisualsController)
	GasSputter = {
		id = 9112780743,
		volume = 0.35,
		spatial = true,
		rollOff = 26,
		maxSeconds = 0.6,
		pitch = 1.6,
		gap = 1.5,
		mix = "Ambience",
	},
	-- Satie, Gnossienne No. 3 (own recording, tools/piano), from the lobby piano (Builders/LobbyBuilder)
	LobbyPiano = { id = 118676662376743, volume = 0.67, loop = true, spatial = true, mix = "Piano" },

	-- The stops' soundscape: the same recordings slowed and shaped (AudioController
	-- adds the filters and reverb), so nothing new needs clearing.
	-- the stop's drone (ProSoundEffects "Hollow Rumble 1", Creator Store): measured in Studio (AudioAnalyzer)
	-- at 86% of its energy in 60-120 Hz, 6% below. The same recording at 4x is its harmonic layer
	-- (77% in 250-500 Hz), so phone and laptop speakers that cannot play the body still hear the drone.
	Drone = { id = 9112795295, volume = 1.48, loop = true, mix = "Outdoor" },
	DroneHarmonic = { id = 9112795295, volume = 0.58, loop = true, pitch = 4, mix = "Outdoor" },
	-- the void mist's hum (Controllers/MistController): the drone's recording at 2x, between its body
	-- and its harmonic; MistController sets the volume (proximity, idle) every frame
	MistHum = { id = 9112795295, volume = 0, loop = true, pitch = 2, mix = "Outdoor" },
	Howl = { id = 9113286969, volume = 9.42, loop = true, pitch = 0.6, mix = "Outdoor" }, -- gusts that come and go
	-- the cold draught out of a sinkhole, from the lip in front of you (MistController, Tuning.StationLook):
	-- the same wind take, low and close
	LipDraught = {
		id = 9113286969,
		volume = 0,
		loop = true,
		pitch = 0.42,
		spatial = true,
		rollOff = 40,
		mix = "Outdoor",
	},
	DistantCry = {
		id = 9125475729,
		volume = 1.39,
		maxSeconds = 4,
		pitch = 0.48,
		spatial = true,
		mix = "Outdoor",
	},
	Heartbeat = { id = 9113570506, volume = 1.83, maxSeconds = 1, pitch = 0.42, mix = "Cues" },
	-- Reuses the licensed heartbeat recording for one cue per armless return deadline.
	InjuryWarning = { id = 9113570506, volume = 1.82, maxSeconds = 1, pitch = 0.55, mix = "Feedback" },
	-- an arm coming away (Config/Injury Tear; Pro Sound Effects "Gore - Rips & Tears" and "Voices -
	-- Screams", checked loading 2026-10-29). Spatial, so crewmates hear it where it happened; the
	-- victim hears them flat (no position). The ring sits in the Warnings group, beside the main
	-- mix: the shock's muffle (AudioController.Shock) dulls everything else and leaves it ringing.
	LimbRip = { -- Squishy Bone Cracks 10: wet, ligament, scraping cracks (2.2 s)
		id = 9119560180,
		start = 0.18,
		volume = 2.66,
		maxSeconds = 1.7,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
		with = "LimbSnap",
	},
	LimbSnap = { id = 9113542363, volume = 1.45, spatial = true, rollOff = 110, mix = "Cues" }, -- Bone Cracks 10
	LimbThud = { id = 9113570506, volume = 1.82, maxSeconds = 0.5, pitch = 0.55, mix = "Feedback" },
	-- the Stoker's shovel coming down (Config/Grabs crush): the Bone Cracks 10 take low and short over a
	-- deep wood-and-ground blow; the same licensed takes as LimbSnap and HollowSlam, nothing new uploaded
	StokerCrunch = {
		id = 9113542363,
		start = 0.09,
		volume = 1.9,
		pitch = 0.72,
		maxSeconds = 0.9,
		spatial = true,
		rollOff = 120,
		mix = "Cues",
		with = "StokerCrunchBlow",
	},
	StokerCrunchBlow = {
		id = 9120900308,
		start = 0.45,
		volume = 1.4,
		pitch = 0.6,
		spatial = true,
		rollOff = 160,
		mix = "Cues",
		with = "StokerCrunchBlade",
	},
	-- the blade biting into the ground under it ("Rock Impacts Deep Crunchy Hits 9", Pro Sound Effects)
	StokerCrunchBlade = {
		id = 9118633682,
		volume = 1.2,
		pitch = 0.7,
		maxSeconds = 1.2,
		spatial = true,
		rollOff = 140,
		mix = "Cues",
	},
	-- Male Screams In Pain Injury Yells Agony 1, 3, 6; each player keeps one, at a pitch of their own
	PainCry1 = {
		id = 9116454870,
		start = 0.18,
		volume = 3.48,
		maxSeconds = 2.1,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
	},
	PainCry2 = {
		id = 9116454961,
		start = 0.57,
		volume = 3.74,
		maxSeconds = 2.1,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
	},
	PainCry3 = {
		id = 9116455270,
		start = 0.85,
		volume = 2.52,
		maxSeconds = 2.1,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
	},
	-- the panting after it: the Breath recording, once, cut short with a fade. Measured in Studio
	-- (2026-10-30): at 0.6 it peaked about 30x under the cry and below the rain bed, then the shock's
	-- muffle dulled it further; 2.4 (+12 dB) puts it level with the bed as the muffle lets go.
	TornBreath = { id = 77836944589790, volume = 2.4, maxSeconds = 2.4, mix = "Feedback" },
	-- A Tonic restoring an arm (Controllers/InjuryController, numbers in Config/Injury Restore): the same
	-- three voices held to a low, short groan through the teeth, and the torn-arm panting heard from the
	-- body, so crewmates nearby hear it too
	RestoreGroan1 = {
		id = 9116454870,
		start = 0.18,
		volume = 1.4,
		maxSeconds = 1.1,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
	},
	RestoreGroan2 = {
		id = 9116454961,
		start = 0.57,
		volume = 1.5,
		maxSeconds = 1.1,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
	},
	RestoreGroan3 = {
		id = 9116455270,
		start = 0.85,
		volume = 1.0,
		maxSeconds = 1.1,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
	},
	-- In a Hollow's grip (Controllers/GrabController): the same three voices cut to a short strained
	-- cry on each struggle press and on the crush, heard only by the one held. One at a time.
	GrabPain1 = {
		id = 9116454870,
		start = 0.18,
		volume = 2.2,
		maxSeconds = 0.55,
		mix = "Feedback",
		voices = 1,
	},
	GrabPain2 = {
		id = 9116454961,
		start = 0.57,
		volume = 2.4,
		maxSeconds = 0.55,
		mix = "Feedback",
		voices = 1,
	},
	GrabPain3 = {
		id = 9116455270,
		start = 0.85,
		volume = 1.6,
		maxSeconds = 0.55,
		mix = "Feedback",
		voices = 1,
	},
	RestoreBreath = {
		id = 77836944589790,
		volume = 2.0,
		maxSeconds = 2.6,
		spatial = true,
		rollOff = 50,
		mix = "Feedback",
	},
	-- Accelerating Tone Piercing High Pitch Ring 1: its rising first seconds, shaped by the shock
	ShockRing = { id = 9113031196, volume = 8.49, maxSeconds = 4, group = "Warnings" },
	-- a rail joint under the wheels: one metal hit, low and short ("Prison Bar Hits 8"), not the UI click
	RailClack = { id = 9117905219, volume = 8.13, maxSeconds = 0.45, pitch = 0.55 },

	-- The sky's omens (Logic/Omens), from the same recordings again
	SkyToll = { id = 9113804436, start = 0.07, volume = 2.43, maxSeconds = 9, pitch = 0.36 }, -- a bell the size of the sky
	SkyGroan = { id = 9113218938, volume = 1.84, maxSeconds = 6, pitch = 0.3 }, -- the sky groans
	SkyHeart = { id = 9113570506, volume = 1.82, maxSeconds = 1.5, pitch = 0.28 }, -- the Eye's pulse

	-- weather
	Rain = { id = 9116496074, volume = 1.5, loop = true, pitch = 0.55, mix = "Outdoor" }, -- the steam hiss slowed into rain
	-- a downpour's roar at a stop, on top of the near rain (Scenery/WeatherFx; Tuning.Weather): the Depot Hall's
	-- rain-on-water take (ProSoundEffects library) a little lower, unplaced so it is all round
	WeatherRoar = { id = 9112855439, volume = 1.1, loop = true, pitch = 0.84, mix = "Outdoor" },
	-- the stop's weather, heard by what it falls on (Scenery/WeatherSound; Tuning.Weather), all ProSoundEffects
	-- library takes: rain on the roof over your head (slate and brick, iron, wood), drips off eaves, splashes
	-- under a step on soaked ground, snow sliding off a roof, a tree creaking, a storm's gusts, and the thick
	-- fog's far whispers, kept almost too faint to hear
	RainRoofSlate = { id = 9112853554, volume = 1.2, loop = true, mix = "Outdoor" }, -- Rain Hitting Roof 1
	RainRoofTin = { id = 9118033647, volume = 1.0, loop = true, mix = "Outdoor" }, -- Rain On Vehicle Roof Interior 1
	-- rain on a wooden roof: three takes, one picked each time it fades in (owner's picks 11-19)
	RainRoofWood = { id = 9112852469, volume = 1.1, loop = true, mix = "Outdoor" }, -- Rain Continuous Drizzle 3
	RainRoofWood2 = { id = 9112853287, volume = 1.1, loop = true, mix = "Outdoor" }, -- Rain Heavy 1
	RainRoofWood3 = { id = 9112854225, volume = 1.1, loop = true, mix = "Outdoor" }, -- Rain On Canvas 1
	Drip1 = { id = 9126181980, volume = 0.6, spatial = true, rollOff = 40, maxSeconds = 1.2, mix = "Outdoor" },
	Drip2 = { id = 9126179016, volume = 0.6, spatial = true, rollOff = 40, maxSeconds = 1.2, mix = "Outdoor" },
	Drip3 = { id = 9126183559, volume = 0.6, spatial = true, rollOff = 40, maxSeconds = 1.2, mix = "Outdoor" },
	StepWet1 = {
		id = 9125702439,
		volume = 0.45,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		pitch = 0.9,
		mix = "Steps",
	}, -- Mud Puddle Splash Shallow Water Impacts Hits (owner's pick 11-19, with 4 and 5)
	StepWet2 = {
		id = 9125703162,
		volume = 0.45,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		pitch = 0.9, -- a touch lower (owner's listen 11-18)
		mix = "Steps",
	}, -- Mud Puddle Splash
	StepWet3 = {
		id = 9125702803,
		volume = 0.45,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		pitch = 0.9, -- a touch lower (owner's listen 11-18)
		mix = "Steps",
	},
	StepWet4 = {
		id = 9125703168,
		volume = 0.45,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		pitch = 0.9,
		mix = "Steps",
	},
	StepWet5 = {
		id = 9125702687,
		volume = 0.45,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		pitch = 0.9,
		mix = "Steps",
	},
	SnowSlide1 = {
		id = 9125964822,
		volume = 0.9,
		spatial = true,
		rollOff = 120,
		maxSeconds = 2,
		mix = "Outdoor",
	}, -- Snow Falls Breaks Into Powder Pile
	SnowSlide2 = {
		id = 9119316414,
		volume = 0.9,
		spatial = true,
		rollOff = 120,
		maxSeconds = 2,
		mix = "Outdoor",
	}, -- Snow Impact Big Hits Semi-Deep 1 (owner's pick 11-19)
	SnowSlide3 = {
		id = 9119316823,
		volume = 0.9,
		spatial = true,
		rollOff = 120,
		maxSeconds = 2,
		mix = "Outdoor",
	}, -- Snow Impact Big Hits Semi-Deep 2
	TreeCreak = {
		id = 9120261928,
		volume = 0.7,
		spatial = true,
		rollOff = 150,
		maxSeconds = 6,
		pitch = 0.85,
		mix = "Outdoor",
	}, -- Tree Creak 1
	-- a storm's gusts: three takes, one picked each time they fade in (owner's picks 11-19)
	StormGusts = { id = 9114625414, volume = 1.2, loop = true, mix = "Outdoor" }, -- Gods Wind Spooky Eerie 1
	StormGusts2 = { id = 9114574159, volume = 1.2, loop = true, mix = "Outdoor" }, -- Ghost Wind Slow Build And Decay Swirling 2
	StormGusts3 = { id = 9118747525, volume = 1.2, loop = true, mix = "Outdoor" }, -- Rumble Ambience Interior Wind Turbo Shaft 1
	WeatherWhisper1 = {
		id = 9126214616,
		volume = 0.14, -- fainter and further off (owner's listen 11-18; AudioController shapes it)
		spatial = true,
		rollOff = 260,
		maxSeconds = 4,
		pitch = 0.8,
		mix = "Outdoor",
	}, -- Whisper Bursts Unintelligible Reverberant
	WeatherWhisper2 = {
		id = 9126213744,
		volume = 0.14, -- fainter and further off (owner's listen 11-18; AudioController shapes it)
		spatial = true,
		rollOff = 260,
		maxSeconds = 4,
		pitch = 0.75,
		mix = "Outdoor",
	}, -- Whisper Bursts Eerie Unintelligible Phrases
	-- the storm outside the Depot Hall's back windows (Controllers/LobbyStorm); ProSoundEffects library
	LobbyRain = { id = 9112855439, volume = 1.34, loop = true, spatial = true, rollOff = 170, pitch = 0.92 },
	LobbyThunder = {
		id = 9116282646,
		volume = 1.38,
		spatial = true,
		rollOff = 420,
		maxSeconds = 10,
		pitch = 0.82,
	},
	LobbyThunderFar = {
		id = 9113218938,
		volume = 1.83,
		spatial = true,
		rollOff = 420,
		maxSeconds = 5,
		pitch = 0.5,
	},

	-- the fog: a scream slowed until it is many voices whispering, out where the fog lies
	FogWhisper = {
		id = 9125475729,
		volume = 1.18,
		loop = true,
		spatial = true,
		pitch = 0.36,
		mix = "Outdoor",
	},

	-- the Hollows, layered from the same few recordings at other speeds
	HollowScream = {
		id = 9125475729,
		volume = 5.02,
		spatial = true,
		pitch = 1.3,
		maxSeconds = 2.2,
		mix = "Cues",
	},
	HollowWake = {
		id = 9125475729,
		volume = 5.07,
		spatial = true,
		pitch = 0.72,
		maxSeconds = 3,
		mix = "Cues",
	},
	HollowSwipe = {
		id = 9125471724,
		volume = 1.14,
		spatial = true,
		pitch = 1.35,
		maxSeconds = 1,
		mix = "Cues",
	},
	-- a heavy blow on wood or ground ("Wood Impact 4", hollow and powerful)
	HollowSlam = {
		id = 9120900308,
		start = 0.45,
		volume = 0.87,
		spatial = true,
		pitch = 0.8,
		maxSeconds = 2,
		mix = "Cues",
	},
	HollowScrabble = {
		id = 9118582680,
		start = 0.9,
		volume = 1.97,
		spatial = true,
		pitch = 1.7,
		maxSeconds = 1.2,
		mix = "Cues",
		-- a running Hollow's every stride scrabbles (HollowAnimator): measured at 27 a second with a
		-- pack near, all in the Threat tier, which ducks everything under it; a few at once say it
		voices = 3,
		gap = 0.1,
	},
	HollowStep = {
		id = 9113218938,
		start = 0.95,
		volume = 0.84,
		spatial = true,
		pitch = 1.6,
		maxSeconds = 0.5,
		mix = "Steps",
		voices = 3, -- a pack's steps never crowd out the player's own (Feedback cap 10)
	},

	-- building interactions
	DoorForce = {
		id = 9118582680,
		start = 0.9,
		volume = 1.97,
		spatial = true,
		pitch = 1.25,
		maxSeconds = 1.5,
		mix = "Cues",
	},
	-- out of breath ("Gasp Trouble Breathing 4"); one at a time, so a quick run of presses in a grab
	-- never stacks gasps on top of each other (owner 12-02: the grab gasps were the most faulty sound)
	Winded = { id = 9114555843, volume = 3.41, maxSeconds = 0.9, mix = "Feedback", voices = 1 },

	-- Footsteps by surface (Logic/Footsteps, Controllers/FootstepController): our own recordings,
	-- made with tools/sfx/make_sfx.py.
	-- Two or three takes a surface; the controller picks one and nudges the pitch per step.
	StepPlank1 = {
		id = 95006401323602,
		volume = 0.5,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	StepPlank2 = {
		id = 117687701949582,
		volume = 0.5,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	-- the carriage floor: the same boards, lower, hollow over the underframe
	StepTrain1 = {
		id = 95006401323602,
		volume = 0.45,
		spatial = true,
		rollOff = 50,
		maxSeconds = 0.9,
		pitch = 0.8,
		mix = "Steps",
	},
	StepTrain2 = {
		id = 117687701949582,
		volume = 0.45,
		spatial = true,
		rollOff = 50,
		maxSeconds = 0.9,
		pitch = 0.76,
		mix = "Steps",
	},
	StepGravel1 = {
		id = 123584170083299,
		volume = 0.67,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	-- The Stoker (code id Brute) while Tuning.BruteRemake is on: his own steps, shovel, breath and embers
	-- (Logic/StokerSound picks them, HollowAnimator plays them). Every take is Pro Sound Effects from Roblox's
	-- licensed library, cut and pitched here; nothing of our own is uploaded for him.
	-- Start offsets measured in Studio (an AudioAnalyzer over each take, 2026-11-18): drag, bellows, wheeze,
	-- snow, sear, pin, strike and crunch open on silence, so each starts just before its sound does.
	-- A heel on every footfall: the stiff burnt left leg lands lower and harder than the right ("Foot Stomp
	-- 3" and "4", hard floor), with the deep thud under it ("Boomy Footsteps Giant", short and low)
	StokerHeelL = {
		id = 9114523345,
		volume = 1.7,
		pitch = 0.6,
		maxSeconds = 0.6,
		spatial = true,
		rollOff = 110,
		mix = "Cues",
		voices = 2,
	},
	StokerHeelR = {
		id = 9114523358,
		volume = 1.35,
		pitch = 0.7,
		maxSeconds = 0.5,
		spatial = true,
		rollOff = 110,
		mix = "Cues",
		voices = 2,
	},
	StokerThud = {
		id = 9125404769,
		volume = 0.8,
		pitch = 0.8,
		maxSeconds = 0.7,
		spatial = true,
		rollOff = 160,
		mix = "Cues",
		voices = 2,
	},
	-- the ground under the heel (Logic/Footsteps surfaces): gravel crunch ("Rocks Dirt Impacts In Ground"
	-- 46, 34), boards ("Body Fall Wood 1"), grit on stone (the same set, 35), deep snow under a heavy
	-- two-legged walker ("Dragon Footsteps" 18, 5)
	StokerGroundGravel1 = {
		id = 9118688017,
		volume = 1.2,
		pitch = 0.8,
		maxSeconds = 0.6,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
		voices = 2,
	},
	StokerGroundGravel2 = {
		id = 9118687051,
		volume = 1.2,
		pitch = 0.8,
		maxSeconds = 0.6,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
		voices = 2,
	},
	StokerGroundPlank = {
		id = 9113481039,
		volume = 0.9,
		pitch = 0.75,
		maxSeconds = 0.5,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
		voices = 2,
	},
	StokerGroundStone = {
		id = 9118687058,
		volume = 0.7,
		maxSeconds = 0.4,
		spatial = true,
		rollOff = 60,
		mix = "Cues",
		voices = 2,
	},
	StokerGroundSnow1 = {
		id = 9114166137,
		start = 0.15,
		volume = 3,
		pitch = 0.85,
		maxSeconds = 0.9,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
		voices = 2,
	},
	StokerGroundSnow2 = {
		id = 9114165461,
		start = 0.15,
		volume = 3,
		pitch = 0.85,
		maxSeconds = 0.9,
		spatial = true,
		rollOff = 70,
		mix = "Cues",
		voices = 2,
	},
	-- the shovel blade dragged on his right (shovel-arm) step: iron over ground ("Metal Scrape Dragging
	-- Drain Pipe Concrete" 1, 3, 2), low and heavy, over the grit it pushes ("Gravel Shovel And Scrape 1");
	-- it carries further than his steps, so he is heard before he is seen
	StokerDrag1 = {
		id = 9116816549,
		start = 0.28,
		volume = 1.1,
		pitch = 0.62,
		maxSeconds = 1.3,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
		voices = 2,
		with = "StokerDragGrit",
	},
	StokerDrag2 = {
		id = 9116816810,
		start = 0.28,
		volume = 1.1,
		pitch = 0.62,
		maxSeconds = 1.3,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
		voices = 2,
		with = "StokerDragGrit",
	},
	StokerDrag3 = {
		id = 9116816796,
		start = 0.21,
		volume = 1.1,
		pitch = 0.62,
		maxSeconds = 1.3,
		spatial = true,
		rollOff = 150,
		mix = "Cues",
		voices = 2,
		with = "StokerDragGrit",
	},
	StokerDragGrit = {
		id = 9114657970,
		start = 0.07,
		volume = 0.9,
		pitch = 0.7,
		maxSeconds = 1,
		spatial = true,
		rollOff = 60,
		mix = "Cues",
		voices = 2,
	},
	-- now and then dry rust cracks off the blade ("Rust Crumbles" 6, 7, 8: heavily rusted sheet metal
	-- breaking apart); a close detail, it does not carry
	StokerRust1 = {
		id = 9118760944,
		volume = 1.4,
		maxSeconds = 1.6,
		spatial = true,
		rollOff = 45,
		mix = "Cues",
		voices = 1,
		gap = 0.8,
	},
	StokerRust2 = {
		id = 9118760943,
		volume = 1.4,
		maxSeconds = 1.6,
		spatial = true,
		rollOff = 45,
		mix = "Cues",
		voices = 1,
		gap = 0.8,
	},
	StokerRust3 = {
		id = 9118761068,
		volume = 1.4,
		maxSeconds = 1.6,
		spatial = true,
		rollOff = 45,
		mix = "Cues",
		voices = 1,
		gap = 0.8,
	},
	-- his breath is a bellows working a firebox: a leather bellows pumps ("Bellows Mechanical Pumping" 1
	-- out, 15 in), the out-stroke on the embers' brightest with a slowed, strained wheeze under it
	-- ("Wheezing Strained Breathing 1"); faster on the hunt (Tuning.BruteRemake.Sound.BreathRate)
	StokerBellowsOut = {
		id = 9113419331,
		start = 0.66,
		volume = 1.5,
		pitch = 0.7,
		maxSeconds = 1.4,
		spatial = true,
		rollOff = 60,
		mix = "Cues",
		voices = 2,
		with = "StokerWheeze",
	},
	StokerBellowsIn = {
		id = 9113420116,
		volume = 1,
		pitch = 0.7,
		maxSeconds = 1.2,
		spatial = true,
		rollOff = 50,
		mix = "Cues",
		voices = 2,
	},
	StokerWheeze = {
		id = 9120658787,
		start = 0.11,
		volume = 0.8,
		pitch = 0.5,
		maxSeconds = 1.6,
		spatial = true,
		rollOff = 50,
		mix = "Cues",
		voices = 2,
	},
	-- the embers in his burns crackle close to him, a loop on his body ("Fireplace Constant Burning Flame
	-- 4"); in the Steps group so it never ducks the mix, heard only within Tuning.BruteRemake.Sound.EmberReach
	StokerEmbers = { id = 9112780462, volume = 0.55, loop = true, mix = "Steps" },
	-- the shovel strike at a crewmate (FxController ShovelStrike): the blade driven flat into the ground
	-- lands like a firebox door slammed ("Stove Doors 8", a 1920s stove's iron door), over the ground
	-- breaking ("Rock Impacts Deep Crunchy Hits 11", chopping into earth) and the old slam under it
	StokerStrike = {
		id = 9119645362,
		start = 1.36,
		volume = 1.8,
		pitch = 0.7,
		maxSeconds = 0.8,
		spatial = true,
		rollOff = 180,
		mix = "Cues",
		with = "StokerStrikeGround",
	},
	StokerStrikeGround = {
		id = 9118633669,
		volume = 1.5,
		pitch = 0.75,
		maxSeconds = 1.5,
		spatial = true,
		rollOff = 140,
		mix = "Cues",
		with = "HollowSlam",
	},
	-- a lantern snuffed by his heat (VisibilityController): the flame pulled out in one breath ("Candles
	-- Blow Out 1", low) with a short sear of the hot wick ("Sizzle Short And Explosive Sear 4", quiet)
	StokerSnuff = {
		id = 9113702967,
		volume = 1.6,
		pitch = 0.6,
		maxSeconds = 0.8,
		spatial = true,
		rollOff = 40,
		mix = "Cues",
		gap = 0.3,
		with = "StokerSnuffSear",
	},
	StokerSnuffSear = {
		id = 9119165650,
		start = 0.19,
		volume = 0.7,
		pitch = 0.8,
		maxSeconds = 0.6,
		spatial = true,
		rollOff = 40,
		mix = "Cues",
	},
	-- his pin lands (FxController Pinned): a body slammed into dirt ("Body Fall Dirt 1") over the old slam
	StokerPin = {
		id = 9113469691,
		start = 0.47,
		volume = 1.7,
		pitch = 0.75,
		maxSeconds = 1,
		spatial = true,
		rollOff = 120,
		mix = "Cues",
		with = "HollowSlam",
	},
	StepGravel2 = {
		id = 83205563296407,
		volume = 0.67,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	-- cobbles and paving
	StepStone1 = {
		id = 91129526194977,
		volume = 0.63,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	StepStone2 = {
		id = 83057869421371,
		volume = 0.63,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.8,
		mix = "Steps",
	},
	StepSnow1 = {
		id = 99404852760970,
		volume = 0.75,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.7,
		mix = "Steps",
	},
	StepSnow2 = {
		id = 121172019626438,
		volume = 0.75,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.7,
		mix = "Steps",
	},
	StepSnow3 = {
		id = 70383952285263,
		volume = 0.75,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.7,
		mix = "Steps",
	},
	-- heavy breathing while stamina is spent (MovementController.IsExhausted), not tied to combat
	-- Owner, 11-10: the deep breath that catches, its long "hooo" and the pause after it sounded like
	-- someone filling their lungs to go underwater. The loop keeps to the quick pants between them
	-- (3.85-6.4 s of the recording, both ends on a quiet gap) and plays softer.
	Breath = {
		id = 125586910891305,
		volume = 0.3,
		loop = true,
		loopRegion = { 3.85, 6.4 },
		mix = "Feedback",
	},
	-- Jumping and landing (Controllers/FootstepController, numbers in Config/Foley). A landing is the
	-- surface's own step takes, both feet; a hard one adds the thud. ProSoundEffects, Creator Store.
	Jump = { -- "Cloth Flap 19": a coat's heavy whump as you push off
		id = 9113820125,
		volume = 2.21,
		spatial = true,
		rollOff = 45,
		maxSeconds = 0.45,
		pitch = 1.1,
		mix = "Steps",
	},
	LandHard = { -- "Body Fall Master 12": its first impact only
		id = 9113472109,
		volume = 1.8,
		spatial = true,
		rollOff = 70,
		maxSeconds = 0.4,
		mix = "Steps",
	},
	-- an item put down at a stop (Services/InventoryService.Drop): "Bag Dull Sprinkling Impact 3", the drop
	ItemDrop = {
		id = 9113246398,
		start = 0.74,
		volume = 2.19,
		spatial = true,
		rollOff = 50,
		maxSeconds = 0.5,
		mix = "Feedback",
	},
	-- Picking anything up (Logic/Foley): one soft sound for every item, the bag's dull settle
	-- ("Bag Dull Sprinkling Impact 3", the ItemDrop recording) lifted a little and cut short. Owner, 11-10:
	-- the lumps, clanks and bell didn't fit; it should be simple and never wear on you.
	Pickup = {
		id = 9113246398,
		start = 0.74,
		volume = 1.3,
		maxSeconds = 0.28,
		pitch = 1.18,
		mix = "Feedback",
		gap = 0.15,
	},
	-- delivering to the train: coal poured into the bunker (the lumps, slower and longer), parts tipped
	-- into the bin ("Ammo Shell Drop 2", a run of metal clinks); either joins the Deposit chime
	DepositCoal = {
		id = 9117273725,
		start = 0.58,
		volume = 3.83,
		maxSeconds = 1.4,
		pitch = 0.78,
		mix = "Feedback",
		gap = 0.3,
	},
	DepositParts = {
		id = 9113106424,
		start = 0.4,
		volume = 1.29,
		maxSeconds = 1.1,
		mix = "Feedback",
		gap = 0.3,
	},
	-- a use the server turned down (full health, nothing to do): one dull knock ("Window Knocks 5")
	Deny = { id = 9120758253, volume = 10, maxSeconds = 0.3, pitch = 0.75, mix = "Feedback", gap = 0.25 },
	-- an interact prompt coming into reach (UI/Prompts): a small metal tick ("Toggle Switch Metal 81")
	PromptShow = {
		id = 9120099510,
		volume = 10,
		maxSeconds = 0.25,
		pitch = 1.2,
		mix = "Feedback",
		gap = 0.25,
	},
	-- a window opening and closing (UI/Modal): card handled ("Paper Movement Cu Handling 14")
	ModalOpen = {
		id = 9125722939,
		start = 0.44,
		volume = 3.08,
		maxSeconds = 0.35,
		mix = "Feedback",
		gap = 0.2,
	},
	-- the tool in hand (UI/Hud): leather and a light metal clink ("Briefcase Handling 11")
	ItemEquip = { id = 9113590176, volume = 7, maxSeconds = 0.35, mix = "Feedback", gap = 0.1 },
	ItemStow = { id = 9113590176, volume = 7.04, maxSeconds = 0.3, pitch = 0.82, mix = "Feedback", gap = 0.1 },
	-- the lantern raised to ping: its brass and glass rattle ("Metal Lid Small Incense Burner 4")
	LanternRattle = {
		id = 9116739536,
		volume = 4.55,
		spatial = true,
		rollOff = 60,
		maxSeconds = 0.6,
		mix = "Feedback",
	},
	-- the crew pass counting up XP (UI/Lobby): a brass tick a share, and a bell on a new rank ("Bell Rings 6")
	XpTick = { id = 9117028601, volume = 2.54, maxSeconds = 0.2, pitch = 1.4, mix = "Feedback" },
	RankUp = { id = 9113421863, volume = 5.22, maxSeconds = 2.5, mix = "Feedback", gap = 1 },
	-- Life aboard and at the stops (AudioController, timing in Config/Foley). Aboard: the car's boards
	-- ("Floor Creaks Short Med Wood Creaks 24", "Floor Creaks 2") and the saloon's cups ("Tea Cup Detach 6");
	-- out at a stop: a sign's chain ("Swing Set Swing 11") and a crow ("Raven 5", "Raven 13")
	CarCreak1 = {
		id = 9114496277,
		start = 0.33,
		volume = 3.95,
		spatial = true,
		rollOff = 40,
		maxSeconds = 1.6,
		mix = "Ambience",
	},
	CarCreak2 = {
		id = 9114493393,
		volume = 10,
		spatial = true,
		rollOff = 40,
		maxSeconds = 1.4,
		mix = "Ambience",
	},
	CupRattle = {
		id = 9119922594,
		start = 0.13,
		volume = 1.01,
		spatial = true,
		rollOff = 30,
		maxSeconds = 1.2,
		mix = "Ambience",
		gap = 8,
	},
	ChainCreak = {
		id = 9119688363,
		start = 0.2,
		volume = 2.06,
		spatial = true,
		rollOff = 90,
		maxSeconds = 1.3,
		pitch = 0.8,
		mix = "Outdoor",
	},
	CrowCall = {
		id = 9118066003,
		start = 0.07,
		volume = 0.68,
		spatial = true,
		rollOff = 120,
		maxSeconds = 1,
		mix = "Outdoor",
	},
	CrowCall2 = {
		id = 9118067220,
		volume = 0.67,
		spatial = true,
		rollOff = 120,
		maxSeconds = 1,
		mix = "Outdoor",
	},
	-- firing by hand (Config/Stoking): the blade dug into the coal ("Gravel Shovel And Scrape 1"), the
	-- lumps thrown in, heavy and rough ("Rocks Tumble 1" over "Shale Break Low End Crackling Rock 9", both
	-- lower; the pebbles take before it sounded like coins: owner, 12-08), and the blade's edge knocking
	-- the fire-hole ring ("Stove Doors 8"), the good shovel's own mark. A roaring fire smothered: the coal
	-- lands dead ("Door Bang Rattle 8", low and muffled) and the wet coal hisses loud and plain ("Medium
	-- Pressure Air Release 6", low), the failed shovel's mark. Both sit with Loot and DepositCoal, the
	-- loudest Feedback cues, so a crew learns them
	StokeScrape = {
		id = 9114657970,
		start = 0.07,
		volume = 0.8,
		pitch = 0.85,
		maxSeconds = 0.8,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
	},
	StokeCoal = {
		id = 9118693444,
		start = 0.35,
		volume = 0.3,
		pitch = 0.8,
		maxSeconds = 0.9,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
		with = "StokeCoalRock",
	},
	StokeCoalRock = {
		id = 9119050286,
		start = 0.03,
		volume = 0.8,
		pitch = 0.8,
		maxSeconds = 0.9,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
	},
	StokeSmother = {
		id = 9114129572,
		start = 0.08,
		volume = 1.1,
		pitch = 0.5,
		maxSeconds = 0.7,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
	},
	StokeHiss = {
		id = 9116496074,
		volume = 2.5,
		pitch = 0.7,
		maxSeconds = 1.6,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
	},
	StokeDoor = {
		id = 9119645362,
		start = 1.36,
		volume = 1.4,
		pitch = 1.1,
		maxSeconds = 0.4,
		spatial = true,
		rollOff = 40,
		mix = "Feedback",
		gap = 0.3,
	},
	-- fire ("Fireworks Hiss 2", a burning crackle): slowed into the firebox's roar on the footplate, and
	-- quickened into the lantern's flame, which gutters louder as a Hollow comes near (a tell)
	FireboxRoar = {
		id = 9112780743,
		volume = 1.48,
		loop = true,
		spatial = true,
		rollOff = 35,
		pitch = 0.5,
		mix = "Ambience",
	},
	LanternFlame = { id = 9112780743, volume = 2.41, loop = true, pitch = 1.6, mix = "Feedback" },
	-- Life at a remade stop (Controllers/StationLifeController, Tuning.StationLife), all Pro Sound Effects:
	-- crows going up ("Hawk Bird Wings Flap Flutter 1", its first beats) with an alarm call ("Raven 8",
	-- "Raven 11"); the wind through a broken pane ("Attic Wind Whistley Cold Hollow 1"); timber groaning in
	-- an empty house ("Wood Groan Creak Opening Wood Chest Coffin 1", "... 9"); a gate on its pier ("Wood
	-- Gate Creaking Heavy Clunky Shaking 1", "Wood Gate Rattling Creaking Clicking 2"); a loose shutter
	-- ("Shutter Bangs Single Wood Hits Knocks 7", "Shutter Bangs Rattle Shaking Wood Hits 29"); a gutter
	-- dripping ("Water Drip Distant Single Splattering Drops", two takes); a torn tarp ("Flag Flap Pitched
	-- Down 4"); a hanging sign's iron hinge ("Hinge Creaks 1")
	CrowWings = {
		id = 9114787449,
		volume = 1.2,
		spatial = true,
		rollOff = 90,
		maxSeconds = 1.3,
		pitch = 0.92,
		mix = "Outdoor",
		voices = 3,
	},
	CrowAlarm = {
		id = 9118066673,
		volume = 0.8,
		spatial = true,
		rollOff = 160,
		maxSeconds = 1.5,
		mix = "Outdoor",
	},
	CrowAlarm2 = {
		id = 9118066964,
		volume = 0.8,
		spatial = true,
		rollOff = 160,
		maxSeconds = 1.1,
		mix = "Outdoor",
	},
	PaneWind = { id = 9113203785, volume = 0.9, loop = true, spatial = true, rollOff = 34, mix = "Outdoor" },
	TimberGroan = {
		id = 9126263691,
		volume = 1.1,
		spatial = true,
		rollOff = 45,
		maxSeconds = 1.9,
		pitch = 0.85,
		mix = "Outdoor",
		voices = 2,
	},
	TimberGroan2 = {
		id = 9120881979,
		volume = 1.1,
		spatial = true,
		rollOff = 45,
		maxSeconds = 0.9,
		pitch = 0.8,
		mix = "Outdoor",
		voices = 2,
	},
	GateCreak = {
		id = 9116604401,
		volume = 1.0,
		spatial = true,
		rollOff = 55,
		maxSeconds = 2.2,
		mix = "Outdoor",
		voices = 2,
	}, -- Metal Door Creak 4 (owner's picks 11-19: this, 2 and 3)
	GateCreak2 = {
		id = 9116604192,
		volume = 1.0,
		spatial = true,
		rollOff = 55,
		maxSeconds = 2.2,
		mix = "Outdoor",
		voices = 2,
	}, -- Metal Door Creak 1
	GateCreak3 = {
		id = 9117341843,
		volume = 1.0,
		spatial = true,
		rollOff = 55,
		maxSeconds = 2.2,
		mix = "Outdoor",
		voices = 2,
	}, -- Pig Feeder Door 5
	GateRattle = {
		id = 9120878422,
		volume = 1.0,
		spatial = true,
		rollOff = 55,
		maxSeconds = 1.6,
		mix = "Outdoor",
		voices = 2,
	},
	ShutterBang = {
		id = 9119128908,
		volume = 1.3,
		spatial = true,
		rollOff = 80,
		maxSeconds = 0.9,
		mix = "Outdoor",
		voices = 2,
		gap = 0.4,
	},
	ShutterRattle = {
		id = 9119128490,
		volume = 1.1,
		spatial = true,
		rollOff = 70,
		maxSeconds = 1.4,
		mix = "Outdoor",
		voices = 2,
	},
	GutterDrip = {
		id = 9126181980,
		volume = 0.9,
		spatial = true,
		rollOff = 28,
		maxSeconds = 0.7,
		mix = "Outdoor",
		voices = 3,
	},
	GutterDrip2 = {
		id = 9126179016,
		volume = 0.9,
		spatial = true,
		rollOff = 28,
		maxSeconds = 0.9,
		mix = "Outdoor",
		voices = 3,
	},
	TarpFlap = { id = 9114461977, volume = 0.7, loop = true, spatial = true, rollOff = 40, mix = "Outdoor" },
	SignHinge = {
		id = 9114807512,
		volume = 0.8,
		spatial = true,
		rollOff = 50,
		maxSeconds = 1.4,
		pitch = 0.85,
		mix = "Outdoor",
		voices = 2,
	},
	-- a stalking Hollow's breath (HollowAnimator; pitch by kind in Config/Foley): deep, throaty
	-- ("Creature Growls Lion 2")
	HollowBreath = { id = 9113971433, volume = 1.31, loop = true, mix = "Cues" },
	ModalClose = {
		id = 9125722939,
		start = 0.44,
		volume = 5.73,
		maxSeconds = 0.25,
		pitch = 0.82,
		mix = "Feedback",
		gap = 0.2,
	},
	-- the Outfitter with Tuning.ShopTiles on (UI/Outfitter), all from recordings already in the game:
	-- a card brushed under the finger as it is hovered or reached with the stick (the window's card,
	-- quick and light), laid on the counter when picked (the stamp's hand on wood, soft), a ledger
	-- page for a tab (the ballot's heavy paper), and the conductor's clippers on a new card (the
	-- brass toggle, low) after the till
	ShopHover = {
		id = 9125722939,
		start = 0.44,
		volume = 1.4,
		maxSeconds = 0.12,
		pitch = 1.4,
		mix = "Feedback",
		gap = 0.06,
	},
	ShopPick = { id = 9119909448, volume = 0.6, maxSeconds = 0.3, pitch = 1.15, mix = "Feedback", gap = 0.1 },
	ShopTab = {
		id = 9125725195,
		start = 0.61,
		volume = 1.3,
		maxSeconds = 0.35,
		pitch = 1.1,
		mix = "Feedback",
		gap = 0.15,
	},
	ShopPunch = { id = 9117028601, volume = 2.6, maxSeconds = 0.25, pitch = 0.7, mix = "Feedback", gap = 0.3 },
	-- putting a piece on from the Outfitter: the lantern's own brass-and-glass rattle, played whole and
	-- up front so the choice is heard (owner 11-21: the leather clink was too quiet)
	ShopEquip = { id = 9116739536, volume = 6, maxSeconds = 0.7, pitch = 1.05, mix = "Feedback", gap = 0.2 },
}

for _, cue in Cues do
	table.freeze(cue)
end

return table.freeze(Cues)

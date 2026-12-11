--!strict
--[[
	The weather at a stop, as data (Logic/Weather picks and times it; the client draws it in
	Scenery/WeatherFx and Controllers/AtmosphereController; HollowService reads `sight`).
	Switched by Tuning.Weather.Enabled.

	Every kind's fields (missing means none):
	  fall      "Snow" or "Rain": what comes down
	  rate      0..1 how hard it comes down
	  heavy     0..1 the heavy rain's extra sheets and roar on top of the near rain
	  wind      studs/s it is driven sideways (storms gust round this)
	  gust      0..1 how much the wind swings, and how much louder the wind's howl gets
	  drift     0..1 spindrift: snow blown along the ground
	  cover     { at the doors, by departure }: snow (or frost) lying on the yard and roofs, 0..1
	  frost     true: the cover is hoarfrost (thin, grey-white), not snow
	  density   added to Atmosphere.Density (still capped by Tuning.Visibility.DensityCap)
	  haze      added to Atmosphere.Haze
	  air       { r, g, b, share }: the air's tint and how far it is pulled toward it
	  dim       0..1 the moon and sky light lost (the readability floor still holds)
	  banks     0..1 fog banks rolling past round the camera
	  mist      0..1 a mist lying on the ground, knee deep
	  rime      0..1 ice glints hanging in the air
	  storm     0..1 lightning (Logic/Omens), on top of the biome's own
	  moon      0..1 how much of the moon the weather hides (a storm's cloud, thick fog); 0 leaves it
	  whisper   true: far, faint whispers out in the fog now and then (fog past light fog)
	  sight     share of a Hollow's sight range left at full strength (1 = no change). Storms and
	            thick fog cut it (owner, 11-16: "yes it should also affect hollows")
]]

export type Kind = string -- one of Order below

export type Def = {
	fall: ("Snow" | "Rain")?,
	rate: number?,
	heavy: number?,
	wind: number?,
	gust: number?,
	drift: number?,
	cover: { number }?,
	frost: boolean?,
	density: number?,
	haze: number?,
	air: { number }?,
	dim: number?,
	banks: number?,
	mist: number?,
	rime: number?,
	storm: number?,
	whisper: boolean?,
	moon: number?,
	sight: number?,
}

local SNOW_AIR = { 196, 204, 216, 0.35 } -- the cold blue-white of falling snow
local FOG_AIR = { 150, 158, 156, 0.55 } -- moonlit grey-green, the stops' own grade
local FROST_AIR = { 186, 198, 212, 0.6 }

local Kinds: { [Kind]: Def } = {
	Clear = {},

	-- snow
	LightSnow = {
		moon = 0.35,
		fall = "Snow",
		rate = 0.3,
		wind = 3,
		gust = 0.15,
		cover = { 0.08, 0.5 },
		density = 0.04,
		haze = 0.4,
		air = SNOW_AIR,
		sight = 0.95,
	},
	Snow = {
		moon = 0.6,
		fall = "Snow",
		rate = 0.7,
		wind = 6,
		gust = 0.35,
		cover = { 0.3, 0.95 },
		density = 0.1,
		haze = 1,
		air = SNOW_AIR,
		dim = 0.05,
		sight = 0.82,
	},
	Snowstorm = {
		moon = 0.95,
		fall = "Snow",
		rate = 1,
		wind = 30,
		gust = 1,
		drift = 1,
		cover = { 0.55, 1 },
		density = 0.22,
		haze = 2.4,
		air = { 184, 192, 204, 0.55 },
		dim = 0.15,
		sight = 0.6,
	},
	LyingSnow = { -- fell before the train came: none falling, the yard already white, the air still
		cover = { 0.85, 0.85 },
		density = 0.02,
		haze = 0.3,
		air = { 200, 206, 214, 0.15 },
	},

	-- rain
	LightRain = {
		moon = 0.45,
		fall = "Rain",
		rate = 0.35,
		wind = 2,
		gust = 0.1,
		density = 0.03,
		haze = 0.3,
		sight = 0.95,
	},
	Rain = {
		moon = 0.75,
		fall = "Rain",
		rate = 0.85,
		heavy = 0.55,
		wind = 7,
		gust = 0.35,
		density = 0.09,
		haze = 0.9,
		air = { 138, 146, 150, 0.25 },
		dim = 0.08,
		sight = 0.82,
	},
	Thunderstorm = {
		moon = 0.95,
		fall = "Rain",
		rate = 1,
		heavy = 1,
		wind = 16,
		gust = 0.9,
		density = 0.15,
		haze = 1.6,
		air = { 126, 132, 140, 0.35 },
		dim = 0.15,
		storm = 1,
		sight = 0.7,
	},

	-- fog
	LightFog = {
		moon = 0.45,
		density = 0.12,
		haze = 1.4,
		air = FOG_AIR,
		banks = 0.4,
		mist = 0.3,
		sight = 0.85,
	},
	ThickFog = {
		moon = 0.85,
		density = 0.26,
		haze = 3,
		air = FOG_AIR,
		dim = 0.05,
		banks = 1,
		mist = 0.6,
		whisper = true,
		sight = 0.55,
	},
	GroundMist = { -- low and lying: a standing figure shows over it, a crouching one does not
		density = 0.03,
		haze = 0.6,
		air = { 156, 164, 164, 0.2 },
		mist = 1,
		sight = 0.95,
	},
	FreezingFog = {
		moon = 0.8,
		density = 0.2,
		haze = 2.6,
		air = FROST_AIR,
		dim = 0.05,
		banks = 0.7,
		mist = 0.4,
		rime = 1,
		cover = { 0.15, 0.3 },
		frost = true,
		whisper = true,
		sight = 0.62,
	},
}

-- What each country's stops get, by weight. Snow only where the land itself has snow on its peaks
-- (Scenery/Biomes `snowcap`: Highland, Mountain), so a white yard never sits in green fields;
-- hoarfrost (freezing fog) can come anywhere it is cold and wet.
local Climates: { [string]: { { value: Kind, weight: number } } } = {
	Mountain = {
		{ value = "LyingSnow", weight = 3 },
		{ value = "LightSnow", weight = 3 },
		{ value = "Snow", weight = 3 },
		{ value = "Snowstorm", weight = 2 },
		{ value = "FreezingFog", weight = 2 },
		{ value = "Clear", weight = 1 },
	},
	Highland = {
		{ value = "LightRain", weight = 2 },
		{ value = "Rain", weight = 2 },
		{ value = "Thunderstorm", weight = 2 },
		{ value = "ThickFog", weight = 2 },
		{ value = "LightSnow", weight = 1 },
		{ value = "Snowstorm", weight = 1 },
		{ value = "LyingSnow", weight = 1 },
		{ value = "FreezingFog", weight = 1 },
	},
	Farmland = {
		{ value = "Clear", weight = 3 },
		{ value = "GroundMist", weight = 3 },
		{ value = "LightRain", weight = 3 },
		{ value = "Rain", weight = 2 },
		{ value = "LightFog", weight = 2 },
		{ value = "Thunderstorm", weight = 1 },
		{ value = "ThickFog", weight = 1 },
		{ value = "FreezingFog", weight = 1 },
	},
	Corridor = {
		{ value = "Clear", weight = 3 },
		{ value = "LightRain", weight = 3 },
		{ value = "Rain", weight = 2 },
		{ value = "LightFog", weight = 2 },
		{ value = "ThickFog", weight = 2 },
		{ value = "Thunderstorm", weight = 1 },
		{ value = "GroundMist", weight = 1 },
	},
	Coalfield = {
		{ value = "Clear", weight = 3 },
		{ value = "LightFog", weight = 3 },
		{ value = "LightRain", weight = 2 },
		{ value = "Rain", weight = 1 },
		{ value = "ThickFog", weight = 1 },
		{ value = "GroundMist", weight = 1 },
	},
	BurningTown = {
		{ value = "Clear", weight = 4 },
		{ value = "LightRain", weight = 2 },
		{ value = "LightFog", weight = 2 },
		{ value = "Thunderstorm", weight = 1 },
	},
	Coast = {
		{ value = "Clear", weight = 2 },
		{ value = "LightFog", weight = 3 },
		{ value = "ThickFog", weight = 3 },
		{ value = "GroundMist", weight = 2 },
		{ value = "Rain", weight = 2 },
		{ value = "Thunderstorm", weight = 1 },
	},
}

return table.freeze({
	Kinds = table.freeze(Kinds),
	Climates = table.freeze(Climates),
	Order = table.freeze({
		"Clear",
		"LightSnow",
		"Snow",
		"Snowstorm",
		"LyingSnow",
		"LightRain",
		"Rain",
		"Thunderstorm",
		"LightFog",
		"ThickFog",
		"GroundMist",
		"FreezingFog",
	}),
})

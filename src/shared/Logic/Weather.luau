--!strict
--[[
	The weather at a stop as pure rules (Config/Weather, Tuning.Weather). The server and every
	client ask with the same stop (its layout seed, archetype, start and departure) and the
	same server time, so they agree without any network traffic.

	  pick(seed, archetype)      the stop's kind: Tuning.Weather.Force, else a roll on its country's odds
	  def(kind)                  the kind's look (Config/Weather), never nil
	  strength(stop, now)        0..1: rolls in over the arrival (RampIn seconds, full as the doors
	                             open), holds while the stop is docked, and thins away behind the
	                             train as it pulls out (twice RampIn after the last call ends)
	  cover(kind, stop, now)     0..1 snow (or frost) lying: what fell before the train came, then
	                             building through the dwell to its departure value
	  wind(kind, seed, now)      studs/s sideways, gusting round the kind's wind
	  sight(kind, strength)      the share of a Hollow's sight range left (SightFloor..1)
	  at(stop, now)              kind, strength and sight in one call (the server's)
	  wet(prev, rain, dt)        0..1 how soaked the ground is: soaks in as it rains, dries slowly after
	  roof(material)             which rain-on-a-roof sound a roof's material makes: Slate, Tin or Wood
	  hush(kind, cover)          0..1 how much lying snow deadens the outdoor sounds
	  whispers(kind)             whether the fog is thick enough to whisper
]]

local Rng = require(script.Parent.Parent.Util.Rng)
local Journey = require(script.Parent.Journey)
local Tuning = require(script.Parent.Parent.Config.Tuning)
local WeatherConfig = require(script.Parent.Parent.Config.Weather)

export type Kind = WeatherConfig.Kind
export type Def = WeatherConfig.Def
export type Stop = {
	archetype: string,
	layoutSeed: number,
	startedAt: number,
	departAt: number,
	lastCallEndsAt: number?, -- set at T-0: the station stays docked until then
}

local T = Tuning.Weather
local Kinds = WeatherConfig.Kinds

local Weather = {}

function Weather.pick(seed: number, archetype: string): Kind
	local forced = T.Force
	if type(forced) == "string" and Kinds[forced] then
		return forced
	end
	local climate = WeatherConfig.Climates[Journey.biomeFor(archetype)]
	if climate == nil then
		return "Clear"
	end
	return Rng.new(Rng.derive(seed, "weather")):weighted(climate)
end

function Weather.def(kind: string): Def
	return Kinds[kind] or Kinds.Clear
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function Weather.strength(stop: Stop, now: number): number
	local ramp = math.max(T.RampIn, 1e-3)
	local leave = stop.lastCallEndsAt or stop.departAt
	return smooth((now - stop.startedAt + ramp) / ramp) * (1 - smooth((now - leave) / (2 * ramp)))
end

function Weather.cover(kind: string, stop: Stop, now: number): number
	local cover = Weather.def(kind).cover
	if cover == nil then
		return 0
	end
	local dwell = math.max(stop.departAt - stop.startedAt, 1)
	local t = math.clamp((now - stop.startedAt) / dwell, 0, 1)
	-- fast at first, then thickening slowly: a dusting that turns white
	local eased = 1 - (1 - t) * (1 - t)
	return math.clamp(cover[1] + (cover[2] - cover[1]) * eased, 0, 1)
end

-- Two slow swells and a quick gust, never below a third of the kind's wind.
function Weather.wind(kind: string, seed: number, now: number): number
	local def = Weather.def(kind)
	local base = def.wind or 0
	if base <= 0 then
		return 0
	end
	local gust = def.gust or 0
	local phase = (seed % 1000) * 0.01
	local swell = math.sin(now * 0.21 + phase) * 0.6 + math.sin(now * 0.53 + phase * 2.3) * 0.4
	local quick = math.max(math.sin(now * 1.7 + phase * 5.1), 0) ^ 3
	return base * math.max(1 + gust * (0.45 * swell + 0.8 * quick), 1 / 3)
end

function Weather.sight(kind: string, strength: number): number
	local share = Weather.def(kind).sight or 1
	local s = math.clamp(strength, 0, 1)
	return math.max(1 + (share - 1) * s, T.SightFloor)
end

function Weather.at(stop: Stop, now: number): (Kind, number, number)
	local kind = Weather.pick(stop.layoutSeed, stop.archetype)
	local strength = Weather.strength(stop, now)
	return kind, strength, Weather.sight(kind, strength)
end

function Weather.wet(prev: number, rain: number, dt: number): number
	local target = math.clamp(rain, 0, 1)
	local tau = if target > prev then T.WetRise else T.WetDry
	return prev + (target - prev) * (1 - math.exp(-dt / math.max(tau, 1e-3)))
end

local TIN = { Metal = true, CorrodedMetal = true, DiamondPlate = true, Foil = true, Glass = true }
local WOOD = { Wood = true, WoodPlanks = true, Fabric = true, Plastic = true }

function Weather.roof(material: string): "Slate" | "Tin" | "Wood"
	return if TIN[material] then "Tin" elseif WOOD[material] then "Wood" else "Slate"
end

function Weather.hush(kind: string, cover: number): number
	local def = Weather.def(kind)
	if def.cover == nil or def.frost then
		return 0
	end
	return math.clamp(cover, 0, 1)
end

function Weather.whispers(kind: string): boolean
	return Weather.def(kind).whisper == true
end

return Weather

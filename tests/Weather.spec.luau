local Weather = require(Shared.Logic.Weather)
local WeatherConfig = require(Shared.Config.Weather)
local Tuning = require(Shared.Config.Tuning)
local Journey = require(Shared.Logic.Journey)
local Stations = require(Shared.Config.Stations)

local SNOWY = { Highland = true, Mountain = true } -- Scenery/Biomes `snowcap`

local function stop(archetype: string, seed: number): Weather.Stop
	return { archetype = archetype, layoutSeed = seed, startedAt = 1000, departAt = 1120 }
end

describe("Weather", function()
	it("gives every stop the same kind for the same seed, and a known kind", function()
		for seed = 1, 200 do
			local a = Weather.pick(seed * 7919, "Minehead")
			expect(Weather.pick(seed * 7919, "Minehead")).toBe(a)
			expect(WeatherConfig.Kinds[a] ~= nil).toBe(true)
		end
	end)

	it("has odds for every station's country, and only known kinds in them", function()
		for id in Stations.List do
			expect(WeatherConfig.Climates[Journey.biomeFor(id)] ~= nil).toBe(true)
		end
		for _, climate in WeatherConfig.Climates do
			for _, entry in climate do
				expect(WeatherConfig.Kinds[entry.value] ~= nil).toBe(true)
				expect(entry.weight > 0).toBe(true)
			end
		end
	end)

	it("snows only where the land has snow on its peaks", function()
		for country, climate in WeatherConfig.Climates do
			for _, entry in climate do
				local def = WeatherConfig.Kinds[entry.value]
				local snowy = def.fall == "Snow" or (def.cover ~= nil and not def.frost)
				if snowy then
					expect(SNOWY[country] == true).toBe(true)
				end
			end
		end
	end)

	it("rolls a spread of kinds across a run's worth of stops", function()
		local seen: { [string]: boolean } = {}
		for seed = 1, 400 do
			seen[Weather.pick(seed * 104729, "Viaduct")] = true
			seen[Weather.pick(seed * 104729, "Halt")] = true
			seen[Weather.pick(seed * 104729, "Minehead")] = true
		end
		local count = 0
		for _ in seen do
			count += 1
		end
		expect(count >= 10).toBe(true)
	end)

	it("rolls in over the arrival, is whole as the doors open and holds", function()
		local s = stop("Halt", 5)
		expect(Weather.strength(s, s.startedAt - Tuning.Weather.RampIn - 1)).toBe(0)
		local mid = Weather.strength(s, s.startedAt - Tuning.Weather.RampIn / 2)
		expect(mid > 0 and mid < 1).toBe(true)
		expect(Weather.strength(s, s.startedAt)).toBe(1)
		expect(Weather.strength(s, s.departAt)).toBe(1)
	end)

	it("thins away behind the train once the last call has ended", function()
		local s = stop("Halt", 5)
		s.lastCallEndsAt = s.departAt + 8
		local ramp = Tuning.Weather.RampIn
		expect(Weather.strength(s, s.departAt + 8)).toBe(1)
		local mid = Weather.strength(s, s.departAt + 8 + ramp)
		expect(mid > 0 and mid < 1).toBe(true)
		expect(Weather.strength(s, s.departAt + 8 + 2 * ramp)).toBe(0)
		-- and a Hollow sees as far as ever once it has gone
		local kind = Weather.pick(5, "Halt")
		expect(select(3, Weather.at(s, s.departAt + 60))).toBe(Weather.sight(kind, 0))
	end)

	it("lays snow that builds over the dwell and never thins", function()
		local s = stop("Minehead", 5)
		local start = Weather.cover("Snow", s, s.startedAt)
		local last = start
		for t = s.startedAt, s.departAt + 30, 5 do
			local c = Weather.cover("Snow", s, t)
			expect(c >= last - 1e-9).toBe(true)
			expect(c <= 1).toBe(true)
			last = c
		end
		expect(start).toBe(WeatherConfig.Kinds.Snow.cover[1])
		expect(math.abs(last - WeatherConfig.Kinds.Snow.cover[2]) < 1e-6).toBe(true)
		-- already lying: white from the start; rain lays nothing
		expect(Weather.cover("LyingSnow", s, s.startedAt) >= 0.8).toBe(true)
		expect(Weather.cover("Rain", s, s.departAt)).toBe(0)
	end)

	it("cuts a Hollow's sight in storms and thick fog, never below the floor, never in clear air", function()
		expect(Weather.sight("Clear", 1)).toBe(1)
		expect(Weather.sight("LyingSnow", 1)).toBe(1)
		expect(Weather.sight("ThickFog", 0)).toBe(1)
		expect(Weather.sight("ThickFog", 1) < 0.7).toBe(true)
		expect(Weather.sight("Snowstorm", 1) < 0.7).toBe(true)
		expect(Weather.sight("Thunderstorm", 1) < 0.85).toBe(true)
		expect(Weather.sight("LightRain", 1) > Weather.sight("Rain", 1)).toBe(true)
		expect(Weather.sight("LightFog", 1) > Weather.sight("ThickFog", 1)).toBe(true)
		for _, kind in WeatherConfig.Order do
			expect(Weather.sight(kind, 1) >= Tuning.Weather.SightFloor).toBe(true)
		end
		-- even at its thinnest a Hollow still sees past its no-sight sense
		local A = require(Shared.Config.Difficulty).Aggression
		for _, kind in WeatherConfig.Order do
			expect(A.SightRange * Weather.sight(kind, 1) > A.AwarenessRange).toBe(true)
		end
	end)

	it("gusts round the storm's wind and is still in still air", function()
		expect(Weather.wind("ThickFog", 3, 50)).toBe(0)
		local lo, hi = math.huge, 0
		for t = 0, 300, 0.25 do
			local w = Weather.wind("Snowstorm", 3, t)
			lo, hi = math.min(lo, w), math.max(hi, w)
		end
		local base = WeatherConfig.Kinds.Snowstorm.wind :: number
		expect(lo >= base / 3 - 1e-6).toBe(true)
		expect(hi > base * 1.3).toBe(true)
	end)

	it("answers the server's question in one call", function()
		local s = stop("Viaduct", 77)
		local kind, strength, sight = Weather.at(s, s.startedAt + 5)
		expect(kind).toBe(Weather.pick(77, "Viaduct"))
		expect(strength).toBe(1)
		expect(sight).toBe(Weather.sight(kind, 1))
	end)

	it("soaks the ground as it rains and dries it slowly after", function()
		local wet = 0
		for _ = 1, 10 do
			wet = Weather.wet(wet, 1, 1)
		end
		expect(wet > 0.5).toBe(true)
		local soaked = wet
		wet = Weather.wet(wet, 0, 10)
		expect(wet < soaked and wet > soaked * 0.8).toBe(true) -- 10 s later it is still wet
		for _ = 1, 600 do
			wet = Weather.wet(wet, 0, 1)
		end
		expect(wet < 0.01).toBe(true)
	end)

	it("hears rain on slate, iron and wood roofs", function()
		expect(Weather.roof("Slate")).toBe("Slate")
		expect(Weather.roof("Brick")).toBe("Slate")
		expect(Weather.roof("CorrodedMetal")).toBe("Tin")
		expect(Weather.roof("WoodPlanks")).toBe("Wood")
	end)

	it("deadens sound under lying snow only, and whispers only in thick fogs", function()
		expect(Weather.hush("Snow", 0.8)).toBe(0.8)
		expect(Weather.hush("LyingSnow", 0.85)).toBe(0.85)
		expect(Weather.hush("FreezingFog", 0.3)).toBe(0)
		expect(Weather.hush("Rain", 1)).toBe(0)
		expect(Weather.whispers("ThickFog")).toBe(true)
		expect(Weather.whispers("FreezingFog")).toBe(true)
		expect(Weather.whispers("LightFog")).toBe(false)
		expect(Weather.whispers("GroundMist")).toBe(false)
		expect(Weather.whispers("Clear")).toBe(false)
	end)

	it("knows every kind it lists", function()
		for _, kind in WeatherConfig.Order do
			expect(WeatherConfig.Kinds[kind] ~= nil).toBe(true)
		end
		expect(Weather.def("NoSuchKind")).toBe(WeatherConfig.Kinds.Clear)
	end)
end)

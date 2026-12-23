local Tuning = require(Shared.Config.Tuning)
local DifficultyModel = require(Shared.Logic.DifficultyModel)
local RouteGen = require(Shared.Logic.RouteGen)
local RouteModel = require(Shared.Logic.RouteModel)
local Routes = require(Shared.Logic.Routes)

local N = Tuning.Run.StationCount

describe("Routes", function()
	it("has a 5-stop Short Line and a 10-stop Long Line", function()
		expect(Routes.length("Short")).toBe(5)
		expect(Routes.length("Long")).toBe(10)
		expect(Routes.length(nil)).toBe(10)
		expect(Routes.of(5)).toBe("Short")
		expect(Routes.of(10)).toBe("Long")
		expect(Routes.of(nil)).toBe("Long")
	end)

	it("maps Short Line stop k to Long Line stop m(k) = 1, 2, 4, 6, 8", function()
		local expected = { 1, 2, 4, 6, 8 }
		for k = 1, 5 do
			expect(Routes.level("Short", k)).toBe(expected[k])
		end
		for k = 1, 10 do
			expect(Routes.level("Long", k)).toBe(k)
		end
	end)

	it("gives the Short Line the design's D at tier offset 0, below the Long Line's peak", function()
		local expected = { 0.080, 0.117, 0.252, 0.431, 0.643 }
		for k = 1, 5 do
			local d = DifficultyModel.forStop(Routes.level("Short", k), N, 2)
			expect(d).toBeCloseTo(expected[k], 3)
		end
		-- stops 1-2 match on both lines (the tutorial is intact), and the climax stays under the Long peak
		for k = 1, 2 do
			expect(DifficultyModel.forStop(Routes.level("Short", k), N, 2)).toBe(
				DifficultyModel.forStop(k, N, 2)
			)
		end
		expect(DifficultyModel.forStop(Routes.level("Short", 5), N, 2)).toBeLessThan(
			DifficultyModel.forStop(N, N, 2)
		)
		expect(DifficultyModel.forStop(N, N, 2)).toBeCloseTo(0.880, 3)
	end)

	it("treats a player as new until two runs reached RunEnd", function()
		expect(Routes.isNew(nil)).toBe(true)
		expect(Routes.isNew(0)).toBe(true)
		expect(Routes.isNew(1)).toBe(true)
		expect(Routes.isNew(2)).toBe(false)
	end)

	it("fixes the line for a crew with a new Hand and otherwise follows the vote", function()
		local route, fixed = Routes.decide(true, nil, 0, 3)
		expect(route).toBe("Short")
		expect(fixed).toBe(true)
		route, fixed = Routes.decide(true, "Long", 3, 0) -- E1's arm wins while E1 runs
		expect(route).toBe("Long")
		expect(fixed).toBe(true)
		route, fixed = Routes.decide(false, nil, 2, 1)
		expect(route).toBe("Short")
		expect(fixed).toBe(false)
		route = Routes.decide(false, nil, 1, 1) -- a tie goes Long
		expect(route).toBe("Long")
		route = Routes.decide(false, "Short", 0, 0) -- no votes: Long; E1 never applies to veterans
		expect(route).toBe("Long")
	end)
end)

describe("The first run's first leg", function()
	it("is FirstLegKm on every option, so its cruise is 25 s or less", function()
		for seed = 1, 50 do
			for _, option in RouteGen.options(seed, 1, 5, nil, Tuning.Run.FirstLegKm) do
				expect(option.distanceKm).toBe(Tuning.Run.FirstLegKm)
				expect(DifficultyModel.cruiseSeconds(option.distanceKm)).toBeAtMost(25)
			end
		end
	end)

	it("keeps the stations, tiers and later legs the same", function()
		for seed = 1, 50 do
			local plain = RouteGen.options(seed, 1, 5, nil)
			local short = RouteGen.options(seed, 1, 5, nil, Tuning.Run.FirstLegKm)
			expect(#short).toBe(#plain)
			for i, option in plain do
				expect(short[i].archetype).toBe(option.archetype)
				expect(short[i].tier).toBe(option.tier)
			end
			local later = RouteGen.options(seed, 2, 5, plain[1].archetype, Tuning.Run.FirstLegKm)
			local laterPlain = RouteGen.options(seed, 2, 5, plain[1].archetype)
			for i, option in laterPlain do
				expect(later[i].distanceKm).toBe(option.distanceKm)
			end
		end
	end)
end)

describe("Route durations (the report's model)", function()
	local function mean(route: Routes.Route, bell: RouteModel.Bell?): number
		local sum = 0
		for seed = 1, 100 do
			sum += RouteModel.seconds(seed, route, 1, bell)
		end
		return sum / 100 / 60
	end

	it("puts the Long Line at about 42-45 min with no bell and the Short Line at 20-23", function()
		expect(mean("Long")).toBeBetween(42, 45)
		expect(mean("Short")).toBeBetween(20, 24)
	end)

	-- rides shortened 12-22 (36-66 s to 28-38 s); 21-23 before the run ended at the last stop; without the extra closing leg it models about 20
	it("puts mixed bell use on the Short Line at about 17-20 min", function()
		expect(mean("Short", { share = 0.5, fraction = 0.6 })).toBeBetween(17, 20)
		expect(mean("Short", { share = 0.4, fraction = 1 })).toBeLessThan(mean("Short"))
	end)

	it("pays a Short Line for the stops it covers", function()
		local e = Tuning.Economy
		expect(RouteModel.brass("Short", true)).toBe(5 * e.BrassPerStation + e.BrassVictoryAlive)
		expect(RouteModel.brass("Long", true)).toBe(10 * e.BrassPerStation + e.BrassVictoryAlive)
		expect(RouteModel.brass("Short", false)).toBe(5 * e.BrassPerStation)
	end)
end)

describe("The First Line (Config/Endings.FirstLine)", function()
	local Endings = require(Shared.Config.Endings)

	it("is 3 stops whose difficulty climbs 1, 2, 3, never above the Short Line's", function()
		expect(Routes.length("First")).toBe(3)
		expect(Routes.of(3)).toBe("First")
		for k = 1, 3 do
			expect(Routes.level("First", k)).toBe(k)
			expect(DifficultyModel.forStop(Routes.level("First", k), N, 2)).toBeAtMost(
				DifficultyModel.forStop(Routes.level("Short", k), N, 2)
			)
		end
		expect(Routes.level("First", 9)).toBe(3) -- clamped to its last stop
	end)

	it("ships on", function()
		expect(Endings.FirstLine.Enabled).toBe(true)
		expect(Routes.firstLine(1, 1)).toBe(true) -- the shipped switch
	end)

	it("counts a player brand-new until a line's end is reached, on any line", function()
		expect(Routes.isBrandNew({ runs = 0 })).toBe(true)
		expect(Routes.isBrandNew({ runs = 4, victories = 0 })).toBe(true) -- wiped four times: still new
		expect(Routes.isBrandNew({ runs = 1, firstLines = 1 })).toBe(false)
		expect(Routes.isBrandNew({ runs = 3, victories = 1 })).toBe(false)
		expect(Routes.isBrandNew(nil)).toBe(false) -- a profile that did not load rides as a veteran
	end)

	it("is the crew's line when at least half the crew is brand-new", function()
		expect(Routes.firstLine(1, 1, true)).toBe(true) -- solo first-timer
		expect(Routes.firstLine(1, 2, true)).toBe(true) -- a first-timer and a friend
		expect(Routes.firstLine(2, 4, true)).toBe(true)
		expect(Routes.firstLine(1, 3, true)).toBe(false) -- outnumbered: today's new-Hand rule (Short)
		expect(Routes.firstLine(1, 4, true)).toBe(false)
		expect(Routes.firstLine(0, 2, true)).toBe(false)
		expect(Routes.firstLine(0, 0, true)).toBe(false)
	end)

	it("fixes the First Line over E1 and the vote, and leaves the rest of the policy as it was", function()
		local route, fixed = Routes.decide(true, "Long", 0, 4, true)
		expect(route).toBe("First")
		expect(fixed).toBe(true)
		expect(Routes.length(route)).toBe(3)
		route, fixed = Routes.decide(true, nil, 0, 3, false)
		expect(route).toBe("Short")
		expect(fixed).toBe(true)
		route, fixed = Routes.decide(false, nil, 0, 2, nil)
		expect(route).toBe("Long")
		expect(fixed).toBe(false)
	end)

	-- the model counts countdown to RunEnd's close; the stop dwell (about 3 min at levels 1-3) is most of it
	it(
		"runs about 12 minutes with the usual bell use (14 if every stop waits for the whistle), with no cash-out",
		function()
			local CashOut = require(Shared.Logic.CashOut)
			local plain, rung = 0, 0
			for seed = 1, 100 do
				plain += RouteModel.seconds(seed, "First", 1)
				rung += RouteModel.seconds(seed, "First", 1, { share = 0.5, fraction = 0.6 })
			end
			expect(plain / 100 / 60).toBeBetween(12.5, 15)
			expect(rung / 100 / 60).toBeBetween(10.5, 13)
			for departed = 1, 3 do
				expect(CashOut.offered(Routes.length("First"), departed)).toBe(false)
			end
		end
	)
end)

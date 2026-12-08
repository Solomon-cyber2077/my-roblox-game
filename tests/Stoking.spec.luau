local Config = require(Shared.Config.Stoking)
local DifficultyModel = require(Shared.Logic.DifficultyModel)
local Ledger = require(Shared.Logic.Ledger)
local Stoking = require(Shared.Logic.Stoking)
local Tuning = require(Shared.Config.Tuning)

-- A crew of `hands` each holding at the firebox every `every` seconds through a cruise of `seconds`;
-- returns the shovelfuls the fire took.
local function crew(hands: number, every: number, seconds: number): number
	local fire = Stoking.newFire()
	local t = 0
	while t <= seconds do
		for h = 1, hands do
			-- hands arrive a little apart, as people do
			fire = Stoking.shovel(fire, t + (h - 1) * 0.3)
		end
		t += every
	end
	return fire.taken
end

describe("Firing by hand ships off", function()
	it("keeps stoking behind its own switch, off", function()
		expect(Config.Enabled).toBe(false)
		expect(Stoking.on()).toBe(false)
	end)
end)

describe("A shovelful on the fire", function()
	it("takes the first shovelful of a leg at once", function()
		local fire, result = Stoking.shovel(Stoking.newFire(), 0)
		expect(result).toBe("Taken")
		expect(fire.taken).toBe(1)
	end)

	it("lets an early shovelful scrape without restarting the wait", function()
		local fire = Stoking.shovel(Stoking.newFire(), 0)
		local early, result = Stoking.shovel(fire, Config.GapSeconds - 1)
		expect(result).toBe("Early")
		expect(early.taken).toBe(1)
		local _, later = Stoking.shovel(early, Config.GapSeconds)
		expect(later).toBe("Taken")
	end)

	it("stops at the leg's limit", function()
		local fire = Stoking.newFire()
		for i = 0, Config.MaxShovels - 1 do
			fire = Stoking.shovel(fire, i * Config.GapSeconds)
		end
		expect(fire.taken).toBe(Config.MaxShovels)
		local _, result = Stoking.shovel(fire, 1000)
		expect(result).toBe("Full")
	end)
end)

describe("Fair for a solo player and a crew of four", function()
	it("lands no more shovelfuls for four hands than for one", function()
		for _, seconds in { 24, 36, 60 } do
			expect(crew(4, 1, seconds)).toBe(crew(1, Config.GapSeconds, seconds))
		end
	end)

	it("lets a solo player reach the limit even on a first run's first cruise", function()
		local seconds = DifficultyModel.cruiseSeconds(Tuning.Run.FirstLegKm)
		expect(Stoking.fits(seconds)).toBe(Config.MaxShovels)
		expect(crew(1, Config.GapSeconds, seconds)).toBe(Config.MaxShovels)
	end)
end)

describe("The coal it saves", function()
	it("saves a small share of each leg, never more than is left to burn", function()
		expect(Stoking.saving(10, 10)).toBeCloseTo(10 * Config.SavingPerShovel)
		expect(Stoking.saving(10, 0.05)).toBeCloseTo(0.05)
		expect(Stoking.saving(10, -2)).toBe(0)
	end)

	it("keeps a full leg of stoking modest: under one Firebox Baffles level", function()
		expect(Stoking.most()).toBeCloseTo(Config.MaxShovels * Config.SavingPerShovel)
		expect(Stoking.most() < 0.15).toBe(true)
		local cost = Ledger.legCoalCost(Ledger.newTrain(), 4)
		local left = cost
		for _ = 1, Config.MaxShovels do
			left -= Stoking.saving(cost, left)
		end
		expect(left).toBeCloseTo(cost * (1 - Stoking.most()))
	end)
end)

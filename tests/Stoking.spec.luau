local Config = require(Shared.Config.Stoking)
local DifficultyModel = require(Shared.Logic.DifficultyModel)
local Ledger = require(Shared.Logic.Ledger)
local Stoking = require(Shared.Logic.Stoking)
local Tuning = require(Shared.Config.Tuning)

local GAP, SETTLE, SMOTHER = Config.GapSeconds, Config.SettleSeconds, Config.SmotherSeconds

-- A crew of `hands` each holding at the firebox every `every` seconds through a cruise of `seconds`;
-- returns the full shovelfuls' worth the fire took (a Hot one counts its share).
local function crew(hands: number, every: number, seconds: number): number
	local fire = Stoking.newFire()
	local worth = 0
	local t = 0
	while t <= seconds do
		for h = 1, hands do
			-- hands arrive a little apart, as people do
			local result, saves
			fire, result, saves = Stoking.shovel(fire, t + (h - 1) * 0.3)
			if saves then
				worth += Stoking.share(result)
			end
		end
		t += every
	end
	return worth
end

describe("Firing by hand ships on", function()
	it("keeps stoking behind its own switch, on", function()
		expect(Config.Enabled).toBe(true)
		expect(Stoking.on()).toBe(true)
	end)
end)

describe("Reading the fire", function()
	it("takes the leg's first shovelful in full", function()
		local fire, result = Stoking.shovel(Stoking.newFire(), 0)
		expect(result).toBe("Clean")
		expect(fire.taken).toBe(1)
	end)

	it("smothers a roaring fire: nothing saved and a longer wait", function()
		local fire = Stoking.shovel(Stoking.newFire(), 0)
		local smothered, result = Stoking.shovel(fire, SETTLE - 1)
		expect(result).toBe("Smothered")
		expect(smothered.taken).toBe(1)
		expect(Stoking.share(result)).toBe(0)
		local _, still = Stoking.shovel(smothered, GAP)
		expect(still).toBe("Damped")
		expect(SMOTHER > GAP).toBe(true)
		local _, ready = Stoking.shovel(smothered, SETTLE - 1 + SMOTHER)
		expect(ready).toBe("Clean")
	end)

	it("takes a settling fire's shovelful at a smaller share", function()
		local fire = Stoking.shovel(Stoking.newFire(), 0)
		local hot, result = Stoking.shovel(fire, SETTLE + 0.5)
		expect(result).toBe("Hot")
		expect(hot.taken).toBe(2)
		expect(Stoking.share(result)).toBe(Config.HotShare)
		expect(Config.HotShare > 0 and Config.HotShare < 1).toBe(true)
	end)

	it("lets nobody keep the fire down: one smother per wait", function()
		local fire = Stoking.shovel(Stoking.newFire(), 0)
		fire = Stoking.shovel(fire, 1) -- smothered at 1 s
		for t = 2, SMOTHER do
			local result
			fire, result = Stoking.shovel(fire, t)
			expect(result).toBe("Damped")
		end
		local _, result = Stoking.shovel(fire, 1 + SMOTHER)
		expect(result).toBe("Clean")
	end)

	it("stops saving at the leg's limit, but the fire keeps burning and smothering", function()
		local fire = Stoking.newFire()
		for i = 0, Config.MaxShovels - 1 do
			fire = Stoking.shovel(fire, i * GAP)
		end
		expect(fire.taken).toBe(Config.MaxShovels)
		local burning, result, saves = Stoking.shovel(fire, 1000)
		expect(result).toBe("Clean")
		expect(saves).toBe(false)
		expect(burning.taken).toBe(Config.MaxShovels)
		local _, hot, hotSaves = Stoking.shovel(burning, 1000 + SETTLE + 0.5)
		expect(hot).toBe("Hot")
		expect(hotSaves).toBe(false)
		local _, smothered = Stoking.shovel(burning, 1001)
		expect(smothered).toBe("Smothered")
	end)
end)

describe("Fair for a solo player and a crew of four", function()
	it("lands no more for four hands than for one who reads the fire", function()
		for _, seconds in { 24, 36, 60 } do
			local solo = crew(1, GAP, seconds)
			expect(crew(4, 1, seconds) <= solo).toBe(true)
			expect(crew(4, GAP, seconds) <= solo).toBe(true)
		end
	end)

	it("costs a hand that keeps shovelling", function()
		local seconds = DifficultyModel.cruiseSeconds(Tuning.Run.FirstLegKm)
		expect(crew(1, 1, seconds) < crew(1, GAP, seconds)).toBe(true)
	end)

	it("lets a solo player reach the limit even on a first run's first cruise", function()
		local seconds = DifficultyModel.cruiseSeconds(Tuning.Run.FirstLegKm)
		expect(Stoking.fits(seconds)).toBe(Config.MaxShovels)
		expect(crew(1, GAP, seconds)).toBe(Config.MaxShovels)
	end)
end)

describe("The fire as the crew sees it", function()
	it("is steady when ready, and before any shovelful", function()
		expect(Stoking.look(GAP, "Burn")).toBe(0)
		expect(Stoking.look(0, nil)).toBe(0)
	end)

	it("roars high, then drops a clear step into the settling burn", function()
		local roaring = Stoking.look(SETTLE - 0.01, "Burn")
		local settling = Stoking.look(SETTLE, "Burn")
		expect(Stoking.look(0, "Burn")).toBe(1)
		expect(roaring > 0.6).toBe(true)
		expect(roaring - settling > 0.2).toBe(true)
		expect(settling > Stoking.look(GAP - 0.5, "Burn")).toBe(true)
	end)

	it("goes dark and smokes when smothered, clearing as it comes back", function()
		local glow, smoke = Stoking.look(0, "Smother")
		expect(glow).toBe(-1)
		expect(smoke).toBe(1)
		local later, thinner = Stoking.look(SMOTHER / 2, "Smother")
		expect(later > glow and later < 0).toBe(true)
		expect(thinner < smoke and thinner > 0).toBe(true)
	end)

	it("keeps the smoke on every graphics setting, cheaper as it goes down", function()
		local q, b, p = Config.Smoke.Quality, Config.Smoke.Balanced, Config.Smoke.Performance
		expect(p.puff > 0 and p.curl > 0).toBe(true)
		expect(q.puff > b.puff and b.puff > p.puff).toBe(true)
		expect(q.curl > b.curl and b.curl > p.curl).toBe(true)
	end)
end)

describe("The coal it saves", function()
	it("saves a small share of each leg, never more than is left to burn", function()
		expect(Stoking.saving(10, 10)).toBeCloseTo(10 * Config.SavingPerShovel)
		expect(Stoking.saving(10, 10, Config.HotShare)).toBeCloseTo(
			10 * Config.SavingPerShovel * Config.HotShare
		)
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

describe("Firing from the stance", function()
	it("takes a ready fire's coal in full only on the thin bed", function()
		expect(Stoking.aim("Clean", true)).toBe("Clean")
		expect(Stoking.aim("Clean", false)).toBe("Hot")
	end)
	it("leaves settling, smothered and damped shovelfuls as they were", function()
		for _, result in { "Hot", "Smothered", "Damped" } do
			expect(Stoking.aim(result :: any, true)).toBe(result)
			expect(Stoking.aim(result :: any, false)).toBe(result)
		end
	end)
	it("moves the thin bed after every shovelful, within the grate", function()
		local beds = Config.Stance.Beds
		for previous = 1, beds do
			for _, roll in { 0, 0.3, 0.5, 0.7, 0.999 } do
				local bed = Stoking.nextThin(previous, roll)
				expect(bed >= 1 and bed <= beds).toBe(true)
				expect(bed ~= previous).toBe(true)
			end
		end
		for _, roll in { 0, 0.5, 0.999 } do
			local bed = Stoking.nextThin(nil, roll)
			expect(bed >= 1 and bed <= beds).toBe(true)
		end
	end)
end)

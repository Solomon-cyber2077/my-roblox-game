local Difficulty = require(Shared.Config.Difficulty)
local Leaks = require(Shared.Logic.Leaks)
local Ledger = require(Shared.Logic.Ledger)
local Tuning = require(Shared.Config.Tuning)

describe("Ledger", function()
	it("starts a run with the configured stores", function()
		local train = Ledger.newTrain()
		expect(train.coal).toBe(Tuning.Train.StartCoal)
		expect(train.parts).toBe(Tuning.Train.StartParts)
		expect(train.integrity).toBe(Tuning.Train.IntegrityMax)
	end)

	it("deposits coal, parts and relic Brass with a receipt", function()
		local train, receipt =
			Ledger.deposit(Ledger.newTrain(), { "CoalSack", "Scrap", "GearCrate", "SignalLamp" })
		expect(train.coal).toBe(Tuning.Train.StartCoal + 8 * Tuning.Train.CoalGaugePerCoal)
		expect(train.parts).toBe(Tuning.Train.StartParts + 6)
		expect(receipt.relicBrass).toBe(20)
		expect(receipt.relics).toBe(1)
		expect(#receipt.relicIds).toBe(1)
		expect(receipt.coalWasted).toBe(0)
	end)

	it("caps coal at the bunker size and reports waste", function()
		local train = Ledger.newTrain()
		train.coal = 96
		local after, receipt = Ledger.deposit(train, { "CoalSack" })
		expect(after.coal).toBe(100)
		expect(receipt.coal).toBe(4)
		expect(receipt.coalWasted).toBe(8 * Tuning.Train.CoalGaugePerCoal - 4)
	end)

	it("burns coal and flags starving at zero", function()
		local train = Ledger.newTrain()
		train = Ledger.burn(train, 12.5)
		expect(train.coal).toBeCloseTo(Tuning.Train.StartCoal - 12.5)
		expect(train.starving).toBe(false)
		train = Ledger.burn(train, 100)
		expect(train.coal).toBe(0)
		expect(train.starving).toBe(true)
		local refuelled = Ledger.deposit(train, { "CoalLump" })
		expect(refuelled.starving).toBe(false)
	end)

	it("drains integrity from leaks and starvation, never below the hull floor", function()
		local trip = 60
		local train = Ledger.openBreach(Ledger.newTrain(), "b1", "Car2", 0)
		train = Ledger.drain(train, 1, trip)
		expect(train.integrity).toBeCloseTo(100 - Leaks.rate(1, trip))
		expect(train.breaches.b1.age).toBe(1)
		train.starving = true
		local starving = Ledger.drain(train, 1, trip)
		expect(starving.integrity).toBeCloseTo(
			train.integrity - Leaks.rate(Leaks.severity(1, trip), trip) - Difficulty.Hull.StarvingPerSecond
		)
		-- a long drain stops at the floor: that is a breakdown, not a wreck
		local drained = Ledger.drain(starving, 10000, trip)
		expect(drained.integrity).toBe(Difficulty.Hull.Floor)
		expect(Ledger.atFloor(drained)).toBe(true)
		expect(Ledger.atFloor(train)).toBe(false)
		-- nothing open, nothing lost
		local sound = Ledger.newTrain()
		expect(Ledger.drain(sound, 5, trip)).toBe(sound)
	end)

	it("patches breaches for one part", function()
		local train = Ledger.openBreach(Ledger.newTrain(), "b1", "Car2", 0)
		local patched, ok = Ledger.patchBreach(train, "b1")
		expect(ok).toBe(true)
		expect(patched.parts).toBe(train.parts - 1)
		expect(Ledger.breachCount(patched)).toBe(0)
	end)

	it("buys upgrades level by level and refuses when short or maxed", function()
		local train = Ledger.newTrain()
		train.parts = 40
		local ok, reason
		train, ok = Ledger.buyUpgrade(train, "CoalBunker")
		expect(ok).toBe(true)
		expect(train.coalMax).toBe(125)
		expect(train.parts).toBe(36)
		train, ok = Ledger.buyUpgrade(train, "CoalBunker")
		expect(train.coalMax).toBe(150)
		train, ok, reason = Ledger.buyUpgrade(train, "CoalBunker")
		expect(ok).toBe(false)
		expect(reason).toBe("Maxed")
		train.parts = 2
		train, ok, reason = Ledger.buyUpgrade(train, "FireboxBaffles")
		expect(ok).toBe(false)
		expect(reason).toBe("Parts")
	end)

	it("prices legs with the firebox upgrade", function()
		local train = Ledger.newTrain()
		expect(Ledger.legCoalCost(train, 5)).toBe(10)
		train.upgrades.FireboxBaffles = 2
		expect(Ledger.legCoalCost(train, 5)).toBeCloseTo(7.2)
	end)

	it("repairs the hull: 2 parts for +10%, refused when short of parts or already sound", function()
		local hull = Difficulty.Hull
		local train = Ledger.newTrain()
		train.integrity = 50
		train.parts = 3
		local repaired, ok = Ledger.repairHull(train)
		expect(ok).toBe(true)
		expect(hull.RepairParts).toBe(2)
		expect(hull.RepairAmount).toBe(10)
		expect(repaired.integrity).toBe(50 + hull.RepairAmount)
		expect(repaired.parts).toBe(3 - hull.RepairParts)
		local again, ok2, why = Ledger.repairHull(repaired)
		expect(ok2).toBe(false)
		expect(why).toBe("Parts")
		expect(again).toBe(repaired)
		local full = Ledger.newTrain()
		full.parts = 10
		local _, ok3, why3 = Ledger.repairHull(full)
		expect(ok3).toBe(false)
		expect(why3).toBe("Full")
		-- never past the max
		local nearly = Ledger.newTrain()
		nearly.integrity = 95
		nearly.parts = 2
		expect((Ledger.repairHull(nearly)).integrity).toBe(nearly.integrityMax)
	end)
end)

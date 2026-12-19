local Difficulty = require(Shared.Config.Difficulty)
local NpcQuest = require(Shared.Logic.NpcQuest)
local Tutorial = require(Shared.Logic.Tutorial)

describe("Tutorial tiers", function()
	it("teaches the grab and the vote on their own screens from the first run", function()
		for tier = 1, 2 do
			expect(Tutorial.inline("SkillCheck", tier) ~= nil).toBe(true)
		end
		expect(Tutorial.inline("SkillCheck", 3)).toBe(nil)
		for tier = 1, 3 do
			expect(Tutorial.inline("Voting", tier) ~= nil).toBe(true)
		end
		expect(Tutorial.inline("Voting", 0)).toBe(nil)
		expect(Tutorial.inline("Voting", nil)).toBe(nil)
		expect(Tutorial.inline("Move", 1)).toBe(nil)
	end)

	it("is tier 1, 2, 3 on a player's first three runs, then over", function()
		expect(Tutorial.tier(0)).toBe(1)
		expect(Tutorial.tier(1)).toBe(2)
		expect(Tutorial.tier(2)).toBe(3)
		expect(Tutorial.tier(3)).toBe(0)
		expect(Tutorial.tier(40)).toBe(0)
	end)

	it("treats an unreadable count as a finished tutorial", function()
		expect(Tutorial.tier(0 / 0)).toBe(0)
		expect(Tutorial.tier(math.huge)).toBe(0)
		expect(Tutorial.tier(nil :: any)).toBe(0)
		expect(Tutorial.tier(-1)).toBe(0)
	end)

	it("rides at the crew's least experienced player's tier", function()
		expect(Tutorial.crewTier({ 0, 5, 2 })).toBe(1)
		expect(Tutorial.crewTier({ 2, 1 })).toBe(2)
		expect(Tutorial.crewTier({ 2, 9 })).toBe(3)
		expect(Tutorial.crewTier({ 3, 9 })).toBe(0)
		expect(Tutorial.crewTier({})).toBe(0)
	end)

	it("is the NPC errands' lowest-stage rule", function()
		local crews = { { 0, 5, 2 }, { 1, 2 }, { 3, 4 }, { 2 }, { 7, 0 } }
		for _, crew in crews do
			local lowest = NpcQuest.runStage(crew, Difficulty.Tutorial.Runs - 1)
			expect(Tutorial.crewTier(crew)).toBe(if lowest then lowest + 1 else 0)
		end
	end)

	it("hands out each tier's settings, none past the tutorial", function()
		expect(Tutorial.def(0)).toBe(nil)
		expect(Tutorial.def(nil)).toBe(nil)
		expect(Tutorial.def(1)).toBe(Difficulty.Tutorial.Tiers[1])
		expect(Tutorial.def(3)).toBe(Difficulty.Tutorial.Tiers[3])
	end)

	it("counts a run for a player who stepped off the train, once it ends", function()
		expect(Tutorial.afterRun(true, 0, true, 1)).toBe(1)
		expect(Tutorial.afterRun(true, 2, true, 3)).toBe(3)
		-- never off the train: the run does not count
		expect(Tutorial.afterRun(true, 0, false, 1)).toBe(nil)
		-- the tutorial is behind them: nothing to write
		expect(Tutorial.afterRun(true, 3, true, 0)).toBe(nil)
	end)

	it("keeps a newcomer's tier when they joined a run under way at a harder tier", function()
		-- a first-timer who joined a veterans' run, or a tier-2 run: their first run is still ahead
		expect(Tutorial.afterRun(true, 0, true, 0)).toBe(nil)
		expect(Tutorial.afterRun(true, 0, true, 2)).toBe(nil)
		expect(Tutorial.afterRun(true, 1, true, 3)).toBe(nil)
		-- riding at a newer Hand's (easier) tier still counts, as it always has
		expect(Tutorial.afterRun(true, 1, true, 1)).toBe(2)
		expect(Tutorial.afterRun(true, 2, true, 1)).toBe(3)
		expect(Tutorial.counts(0, 1)).toBe(true)
		expect(Tutorial.counts(3, 1)).toBe(false)
	end)

	it("plays a profile that failed to load as a finished tutorial and writes nothing", function()
		expect(Tutorial.runs(false, 0, nil)).toBe(Difficulty.Tutorial.Runs)
		expect(Tutorial.tier(Tutorial.runs(false, 0, nil))).toBe(0)
		expect(Tutorial.afterRun(false, 0, true, 1)).toBe(nil)
		expect(Tutorial.afterRun(false, nil, true, 1)).toBe(nil)
		-- a loaded profile plays by its count; the owner's dev setting wins over both
		expect(Tutorial.runs(true, 1, nil)).toBe(1)
		expect(Tutorial.runs(true, nil, nil)).toBe(Difficulty.Tutorial.Runs)
		expect(Tutorial.runs(false, 0, 0)).toBe(0)
	end)
end)

describe("Tutorial stop 1 in the bigger stations", function()
	local LayoutGen = require(Shared.Logic.LayoutGen)
	local Stations = require(Shared.Config.Stations)
	local T = Difficulty.Tutorial

	it("lights the way out in safe pools at the stop the teaching Hollow comes", function()
		expect(T.SafeLight.YardLampsAtStop).toBe(T.ScriptedGrab.Stop)
		for _, id in Stations.Order do
			local arch = Stations.List[id]
			if arch.minStation <= T.ScriptedGrab.Stop then
				for seed = 1, 4 do
					local plan = LayoutGen.generate(id, seed * 17, 1)
					local pools, rails = 0, 0
					for _, prop in plan.props do
						if prop.kind == "YardLamp" then
							pools += 1
						elseif prop.kind == "EdgeMark" then
							rails += 1
						end
					end
					-- pools across the yard, and the dark between them for the teaching Hollow
					expect(pools).toBeAtLeast(if id == "Tutorial" then 2 else 6) -- the ride's stop, half depth since 12-19
					expect(pools).toBeAtMost(Stations.Lamps.YardMax)
					expect(rails).toBeGreaterThan(20)
				end
			end
		end
	end)
end)

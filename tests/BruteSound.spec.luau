local Audio = require(Shared.Config.Audio)
local Tuning = require(Shared.Config.Tuning)
local BruteSound = require(Shared.Logic.BruteSound)

local S = Tuning.BruteRemake.Sound

-- every Brute cue
local function bruteCues(): { string }
	local names = {}
	for name in Audio do
		if string.sub(name, 1, 5) == "Brute" then
			table.insert(names, name)
		end
	end
	return names
end

describe("The Brute's sound set", function()
	it("has a cue for everything it can pick, each layer included", function()
		local picks = { "BruteHeelL", "BruteHeelR", "BruteThud", "BruteDrag1", "BruteDragGrit" }
		for _, list in BruteSound.Ground do
			for _, name in list do
				table.insert(picks, name)
			end
		end
		for _, name in { "BruteStrike", "BruteSnuff", "BrutePin", "BruteCrunch" } do
			table.insert(picks, name)
		end
		for _, name in picks do
			local cue = Audio[name]
			expect(cue ~= nil).toBe(true)
			while cue and cue.with do
				expect(Audio[cue.with] ~= nil).toBe(true)
				cue = Audio[cue.with]
			end
		end
	end)

	it("plays every one-shot where it happens, and only Pro Sound Effects library ids", function()
		for _, name in bruteCues() do
			local cue = Audio[name]
			if not cue.loop then
				expect(cue.spatial).toBe(true)
			end
			-- the licensed library's ids (9.1e9 range), never an upload of our own (15 digits)
			expect(cue.id > 9.1e9 and cue.id < 9.2e9).toBe(true)
		end
	end)

	it("lands the left leg harder and lower than the right", function()
		local left = BruteSound.step("L", "Gravel", 1, 0.5)
		local right = BruteSound.step("R", "Gravel", 1, 0.5)
		expect(left.heel).toBe("BruteHeelL")
		expect(right.heel).toBe("BruteHeelR")
		expect(left.gain > right.gain).toBe(true)
		expect(left.pitch < right.pitch).toBe(true)
		expect(left.thud > right.thud).toBe(true)
	end)

	it("steps on the ground under him, taking turns, gravel when the surface is unknown", function()
		expect(BruteSound.step("L", "Gravel", 1, 0.5).ground).toBe("BruteGroundGravel1")
		expect(BruteSound.step("L", "Gravel", 2, 0.5).ground).toBe("BruteGroundGravel2")
		expect(BruteSound.step("L", "Snow", 3, 0.5).ground).toBe("BruteGroundSnow1")
		expect(BruteSound.step("R", "Plank", 1, 0.5).ground).toBe("BruteGroundPlank")
		expect(BruteSound.step("R", "TrainFloor", 1, 0.5).ground).toBe("BruteGroundPlank")
		expect(BruteSound.step("R", "Stone", 1, 0.5).ground).toBe("BruteGroundStone")
		expect(BruteSound.step("R", "Mud", 1, 0.5).ground).toBe("BruteGroundGravel1")
		for _, roll in { 0, 1 } do
			local pitch = BruteSound.step("R", "Gravel", 1, roll).pitch
			expect(math.abs(pitch / S.Right.pitch - 1) <= S.Jitter + 1e-9).toBe(true)
		end
	end)

	it("goes black just before the solo crush lands, never after it", function()
		local crush = Tuning.Grab.Crush
		expect(crush.BlackLead > 0).toBe(true)
		expect(crush.BlackLead < crush.Seconds).toBe(true)
	end)
end)

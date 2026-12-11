local Audio = require(Shared.Config.Audio)
local Cosmetics = require(Shared.Config.Cosmetics)
local Endings = require(Shared.Config.Endings)
local EndingLogic = require(Shared.Logic.Endings)
local Progression = require(Shared.Config.Progression)

local ORDER = EndingLogic.Order

local function lastAt(tier): number
	local beats = EndingLogic.beats(tier)
	return beats[#beats].at
end

describe("Line's-end endings", function()
	it("ship off, and the prestige livery and First Line record stay out until switched on", function()
		expect(Endings.Tiers.Enabled).toBe(false)
		expect(EndingLogic.cardDelay("Long")).toBe(0)
		expect(EndingLogic.keepsake("Long")).toBe(nil)
		expect(Cosmetics.ById[Endings.Livery.id]).toBe(nil)
		expect(Progression.ById[Endings.Livery.milestone]).toBe(nil)
		expect(Progression.ById.FirstLine).toBe(nil)
	end)

	it("picks the ending from the line ridden, and only for a win", function()
		expect(EndingLogic.tier("Victory", 3)).toBe("First")
		expect(EndingLogic.tier("Victory", 5)).toBe("Short")
		expect(EndingLogic.tier("Victory", 10)).toBe("Long")
		expect(EndingLogic.tier("Victory", nil)).toBe("Long")
		expect(EndingLogic.tier("Wiped", 10)).toBe(nil)
		expect(EndingLogic.tier("Derailed", 5)).toBe(nil)
		expect(EndingLogic.tier("CashedOut", 10)).toBe(nil)
	end)

	it("keeps a First Line end out of the victories, so Last Stop Gold stays with 5 and 10", function()
		expect(EndingLogic.countsAsVictory("First")).toBe(false)
		expect(EndingLogic.countsAsVictory("Short")).toBe(true)
		expect(EndingLogic.countsAsVictory("Long")).toBe(true)
		expect(EndingLogic.countsAsVictory(nil)).toBe(true)
	end)

	it("makes each ending bigger than the last: more beats, longer, brighter, wider", function()
		for i = 2, #ORDER do
			local lo, hi = ORDER[i - 1], ORDER[i]
			expect(#EndingLogic.beats(hi)).toBeGreaterThan(#EndingLogic.beats(lo))
			expect(lastAt(hi)).toBeGreaterThan(lastAt(lo))
			expect(EndingLogic.cardDelay(hi, true)).toBeGreaterThan(EndingLogic.cardDelay(lo, true))
			expect(EndingLogic.light(hi).scale).toBeGreaterThan(EndingLogic.light(lo).scale)
			expect(EndingLogic.light(hi).sweep).toBeAtLeast(EndingLogic.light(lo).sweep)
			expect(EndingLogic.light(hi).brightness).toBeGreaterThan(EndingLogic.light(lo).brightness)
			-- every sound of the smaller ending is heard again in the bigger one
			local higher = EndingLogic.cues(hi)
			for cue in EndingLogic.cues(lo) do
				expect(higher[cue]).toBe(true)
			end
		end
	end)

	it("plays every ending's beats, light included, before the run ticket comes up", function()
		for _, tier in ORDER do
			local beats = EndingLogic.beats(tier)
			local lit = false
			for i, beat in beats do
				if i > 1 then
					expect(beat.at).toBeAtLeast(beats[i - 1].at)
				end
				lit = lit or beat.light == true
				expect(beat.at).toBeLessThan(EndingLogic.cardDelay(tier, true))
			end
			expect(lit).toBe(true)
		end
	end)

	it("uses only machine sounds that exist: no cheer, bell or fanfare", function()
		local banned: { [string]: boolean } = {}
		for _, name in Endings.Tiers.BannedCues do
			banned[name] = true
		end
		local bannedIds: { [number]: boolean } = {}
		for name in banned do
			local cue = Audio[name]
			if cue then
				bannedIds[cue.id] = true
			end
		end
		for _, tier in ORDER do
			for cue in EndingLogic.cues(tier) do
				local def = Audio[cue]
				expect(def ~= nil).toBe(true)
				expect(banned[cue] == nil).toBe(true)
				expect(bannedIds[def.id] == nil).toBe(true)
				local lower = string.lower(cue)
				for _, word in { "fanfare", "horn", "trumpet", "brass", "bell", "cheer", "crowd" } do
					expect(string.find(lower, word, 1, true) == nil).toBe(true)
				end
				expect(def.loop == true).toBe(false)
			end
		end
	end)

	it("keeps the warm first-run light near 2600 K amber", function()
		local c = EndingLogic.light("First").color
		expect(c[1]).toBe(255)
		expect(c[2]).toBeBetween(150, 175)
		expect(c[3]).toBeBetween(65, 95)
	end)

	it("turns the lamps up front car first, eased, reaching full", function()
		local light = EndingLogic.light("Long")
		expect(EndingLogic.lampAt(light, 0, 0)).toBe(0)
		expect(EndingLogic.lampAt(light, light.rise, 0)).toBe(1)
		expect(EndingLogic.lampAt(light, light.sweep, 1)).toBe(0) -- the last car has only just begun
		expect(EndingLogic.lampAt(light, light.sweep + light.rise, 1)).toBe(1)
		expect(EndingLogic.lampAt(light, light.rise / 2, 0)).toBeBetween(0.45, 0.55)
		local first = EndingLogic.light("First") -- no sweep: every lamp together
		expect(EndingLogic.lampAt(first, 1, 1)).toBe(EndingLogic.lampAt(first, 1, 0))
	end)

	it("gives each ending its keepsake line, and the Long Line a status livery that is never sold", function()
		for _, tier in ORDER do
			expect(type(EndingLogic.keepsake(tier, true))).toBe("string")
		end
		local livery = Endings.Livery
		expect(livery.record[1].stat).toBe("longVictories")
		expect(livery.record[1].goal).toBe(1)
		for _, key in { "body", "trim", "roof", "accent", "lamp" } do
			expect(#livery.look[key]).toBe(3)
		end
		-- its own paint, not a copy of another livery's body colour
		for _, def in Cosmetics.List do
			if def.category == "Livery" and def.id ~= livery.id then
				local same = true
				for i = 1, 3 do
					same = same and def.look.body[i] == livery.look.body[i]
				end
				expect(same).toBe(false)
			end
		end
	end)
end)

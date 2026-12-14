local EmberWatcher = require(Shared.Config.EmberWatcher)
local Difficulty = require(Shared.Config.Difficulty)
local EmberDirector = require(Shared.Logic.EmberDirector)

local D = EmberWatcher.Director
local stalker = Difficulty.HollowKinds.Stalker

describe("The Ember Watcher's director", function()
	it("is on, one at a time, as common as the Stalker", function()
		expect(D.Enabled).toBe(true)
		expect(D.MaxAlive).toBe(1)
		expect(D.Share).toBe(1)
		for _, difficulty in { 0, 0.5, 1 } do
			local own = stalker[1] + (stalker[2] - stalker[1]) * difficulty
			expect(math.abs(EmberDirector.weight(stalker, difficulty) - own) < 1e-9).toBe(true)
		end
	end)

	it("never comes in the first run's Stalker lessons", function()
		for stop = 1, D.FirstRunFrom - 1 do
			expect(EmberDirector.rolls({ tutorial = 1, stop = stop, alive = 0 })).toBe(false)
		end
		expect(EmberDirector.rolls({ tutorial = 1, stop = D.FirstRunFrom, alive = 0 })).toBe(true)
		expect(EmberDirector.rolls({ tutorial = nil, stop = 1, alive = 0 })).toBe(true)
	end)

	it("never brings a second one to a stop", function()
		expect(EmberDirector.rolls({ stop = 5, alive = D.MaxAlive })).toBe(false)
	end)

	it("lets him chase only alone", function()
		local idleStalker = { kind = "Stalker", chasing = false }
		local huntingStalker = { kind = "Stalker", chasing = true }
		local huntingHim = { kind = "Brute", chasing = true }
		expect(EmberDirector.mayChase({ kind = "Brute", chasing = false }, { idleStalker })).toBe(true)
		expect(EmberDirector.mayChase({ kind = "Brute", chasing = false }, { huntingStalker })).toBe(false)
		expect(EmberDirector.mayChase({ kind = "Stalker", chasing = false }, { huntingHim })).toBe(false)
		-- a chase already running is never cut short, and Stalkers alone keep their old rules
		expect(EmberDirector.mayChase({ kind = "Brute", chasing = true }, { huntingStalker })).toBe(true)
		expect(EmberDirector.mayChase({ kind = "Stalker", chasing = false }, { huntingStalker })).toBe(true)
	end)

	it("falls back to the old late return when off", function()
		local saved = D.Enabled
		D.Enabled = false
		local ok, err = pcall(function()
			expect(EmberDirector.enabled()).toBe(false)
			expect(EmberDirector.rolls({ stop = 6, alive = 0 })).toBe(false)
			expect(
				EmberDirector.mayChase(
					{ kind = "Brute", chasing = false },
					{ { kind = "Stalker", chasing = true } }
				)
			).toBe(true)
		end)
		D.Enabled = saved
		assert(ok, err)
	end)
end)

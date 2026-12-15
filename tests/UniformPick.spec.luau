--!strict
-- The first-join uniform pick (owner 12-15): two free spawn uniforms, nobody dressed before choosing,
-- and no card while wearing is off.

local Config = require(Shared.Config.CrewClothing)
local Rules = require(Shared.Logic.CrewClothing)

describe("Uniform pick", function()
	it("offers Smokebox Black then Charter Crimson, both free", function()
		expect(#Config.Spawn).toBe(2)
		expect(Config.Spawn[1]).toBe("uniform_smokebox")
		expect(Config.Spawn[2]).toBe("uniform_crimson")
		for _, id in Config.Spawn do
			local recipe = Config.ById[id]
			assert(recipe ~= nil, id)
			expect(recipe.starter).toBe(true)
			expect(recipe.price == nil).toBe(true)
		end
	end)

	it("counts a profile as picked only once the hint is saved", function()
		expect(Rules.picked(nil)).toBe(false)
		expect(Rules.picked({ seenHints = {} })).toBe(false)
		expect(Rules.picked({ seenHints = { [Config.PickHint] = true } })).toBe(true)
	end)

	it("shows no card while wearing is off or the uniforms are not uploaded", function()
		expect(Config.Enabled and Config.WearEnabled).toBe(false)
		expect(Rules.mustPick({ seenHints = {} })).toBe(false)
	end)
end)

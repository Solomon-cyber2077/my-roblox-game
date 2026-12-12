local Config = require(Shared.Config.TrainTextures)
local Rules = require(Shared.Logic.TrainTextures)

describe("Train textures", function()
	it("enables the glass and pairs the British engine paint and shape", function()
		expect(Config.Enabled).toBe(true)
		expect(Config.Fanlights).toBe(true)
		expect(Config.EnginePaint).toBe(true)
		expect(Config.EngineReshape).toBe(true)
		expect((Config.glass.fanlight.image or 0) > 0).toBe(true)
		expect((Config.glass.clerestory.image or 0) > 0).toBe(true)
		for _, v in Config.variants do
			expect(v.uploaded).toBe(true)
		end
	end)

	it("gives every surface a known variant on its own base material", function()
		for _, s in Config.surfaces do
			local v = Config.variants[s.variant]
			expect(v ~= nil).toBe(true)
			expect(v.base).toBe(s.material)
		end
	end)

	it("keeps every surface's average colour: tint x mean = old colour, within one step", function()
		for _, s in Config.surfaces do
			local v = Config.variants[s.variant]
			local t = Rules.tint(s.color, v.mean)
			for i = 1, 3 do
				expect(t[i] <= 255).toBe(true)
				expect(math.abs(t[i] * v.mean[i] / 255 - s.color[i]) <= 1).toBe(true)
			end
		end
	end)

	it("matches an uploaded variant by its exact material and colour", function()
		local p = Rules.pick("Fabric", { 46, 70, 62 }, true)
		expect(p ~= nil and p.variant).toBe("TrainLincrusta")
		expect(Rules.pick("Wood", { 46, 70, 62 }, true)).toBe(nil)
		expect(Rules.pick("Fabric", { 46, 70, 63 }, true)).toBe(nil)
		expect(Rules.pick("Fabric", { 46, 70, 63 }, false)).toBe(nil)
	end)
end)

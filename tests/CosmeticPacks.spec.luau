--!strict
-- Packs: one livery, one outfit and one lantern for one developer product (owner 2026-12-14).

local Cosmetics = require(Shared.Config.Cosmetics)

describe("Cosmetic packs", function()
	it("holds one livery, one outfit and one lantern, none of them a status item", function()
		expect(#Cosmetics.Packs >= 1).toBe(true)
		local seen: { [string]: boolean } = {}
		for _, pack in Cosmetics.Packs do
			expect(seen[pack.id]).toBe(nil)
			seen[pack.id] = true
			expect(Cosmetics.ById[pack.id]).toBe(nil) -- a pack is not itself a locker item
			for field, category in { livery = "Livery", uniform = "Uniform", lantern = "Lantern" } do
				local def = Cosmetics.ById[(pack :: any)[field]]
				expect(def ~= nil).toBe(true)
				expect(def.category).toBe(category)
				expect(def.record).toBe(nil)
			end
			expect(#pack.description > 0).toBe(true)
		end
	end)

	it("costs less than its parts bought apart", function()
		for _, pack in Cosmetics.Packs do
			local livery = Cosmetics.ById[pack.livery]
			local lantern = Cosmetics.ById[pack.lantern]
			local liveryPrice = if livery.robux then livery.robux.price else 249
			local lanternPrice = if lantern.robux then lantern.robux.price else 50
			local parts = liveryPrice + Cosmetics.OutfitEstimate + lanternPrice
			expect(pack.robux.price < parts).toBe(true)
			expect(pack.robux.price >= math.floor(parts * 0.6)).toBe(true)
		end
	end)

	it("stays off sale while the uniforms are off", function()
		expect(Cosmetics.PacksOnSale).toBe(false)
		for _, pack in Cosmetics.Packs do
			expect(pack.robux.productId).toBe(nil)
		end
	end)
end)

--!strict
-- The Robux items are on sale (Config/Cosmetics PAID_ITEMS_SHOWN): every one is in the shop list
-- and carries the product or pass id the purchase prompt needs.

local Cosmetics = require(Shared.Config.Cosmetics)

-- made paid on 2026-12-14 (owner "Yes, make them paid"); their developer products are made on Roblox
-- after the owner's yes, and until then the Outfitter shows them as COMING SOON
local AWAITING_PRODUCT: { [string]: boolean } = {
	uniform_brakeman = true,
	uniform_conductor = true,
	uniform_wayfarer = true,
	uniform_stoker = true,
	uniform_trackwalker = true,
}

describe("Robux items on sale", function()
	it("are in the shop list, each with an id to prompt", function()
		expect(Cosmetics.PaidItemsShown).toBe(true)
		expect(#Cosmetics.All).toBe(#Cosmetics.List)
		for _, def in Cosmetics.All do
			if def.robux then
				expect((def.robux.productId ~= nil) ~= (AWAITING_PRODUCT[def.id] == true)).toBe(true)
			elseif def.gamePass then
				expect(def.gamePass.id ~= nil).toBe(true)
			end
		end
	end)

	it("keep their prices", function()
		local prices: { [string]: number } = {}
		for _, def in Cosmetics.All do
			if def.robux then
				prices[def.id] = def.robux.price
			elseif def.gamePass then
				prices[def.id] = def.gamePass.price
			end
		end
		expect(prices.lantern_signal).toBe(49)
		expect(prices.lantern_ember).toBe(49)
		expect(prices.lantern_curio).toBe(99)
		expect(prices.lantern_aurora).toBe(99)
		expect(prices.lantern_founder).toBe(99)
		expect(prices.livery_midnight).toBe(249)
		expect(prices.livery_smokebox).toBe(199)
		expect(prices.livery_crimson).toBe(199)
		expect(prices.uniform_brakeman).toBe(99)
		expect(prices.uniform_conductor).toBe(99)
		expect(prices.uniform_wayfarer).toBe(99)
		expect(prices.uniform_stoker).toBe(99)
		expect(prices.uniform_trackwalker).toBe(99)
	end)
end)

--!strict
-- The Robux items are on sale (Config/Cosmetics PAID_ITEMS_SHOWN): every one is in the shop list
-- and carries the product or pass id the purchase prompt needs.

local Cosmetics = require(Shared.Config.Cosmetics)

describe("Robux items on sale", function()
	it("are in the shop list, each with an id to prompt", function()
		expect(Cosmetics.PaidItemsShown).toBe(true)
		expect(#Cosmetics.All).toBe(#Cosmetics.List)
		for _, def in Cosmetics.All do
			if def.robux then
				expect(def.robux.productId ~= nil).toBe(true)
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
		expect(prices.lantern_signal).toBe(50)
		expect(prices.lantern_ember).toBe(60)
		expect(prices.lantern_curio).toBe(70)
		expect(prices.lantern_aurora).toBe(80)
		expect(prices.lantern_founder).toBe(249)
		expect(prices.livery_midnight).toBe(299)
	end)
end)

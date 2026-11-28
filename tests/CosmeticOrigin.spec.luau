--!strict
-- Every cosmetic is labelled by where it comes from (Config/Cosmetics origin), not a rarity tier.

local Cosmetics = require(Shared.Config.Cosmetics)

describe("Cosmetic origin labels", function()
	it("follow each item's unlock path", function()
		for _, def in Cosmetics.All do
			local want = if def.default
				then "Issued"
				elseif def.robux or def.gamePass then "Founder"
				elseif def.milestone or def.record or def.npc or def.charterStamps then "Earned"
				else "Bought"
			expect(def.origin).toBe(want)
			expect(Cosmetics.OriginOrder[def.origin :: string] ~= nil).toBe(true)
		end
	end)

	it("marks a bought item only when it has a Brass price", function()
		for _, def in Cosmetics.All do
			if def.origin == "Bought" then
				expect(def.brass ~= nil).toBe(true)
			end
		end
	end)
end)

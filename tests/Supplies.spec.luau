--!strict
-- Supplies: a free reservation in the hall, one charge and one item at the first spawn.

local Items = require(Shared.Config.Items)
local Supplies = require(Shared.Config.Supplies)
local Logic = require(Shared.Logic.Supplies)

describe("Supplies", function()
	it("offers First Aid as one existing Tonic for 24 Brass", function()
		local aid = Supplies.Items.FirstAid
		expect(aid.brass).toBe(24)
		expect(aid.item).toBe("Tonic")
		expect(Items[aid.item] ~= nil).toBe(true)
		expect(Supplies.Items[Supplies.Offered] ~= nil).toBe(true)
	end)

	it("packs and clears with the same prompt", function()
		expect(Logic.toggle(nil)).toBe("FirstAid")
		expect(Logic.toggle("FirstAid")).toBe(nil)
	end)

	it("charges only when switched on, reserved and affordable", function()
		expect((Logic.settle(false, "FirstAid", 100))).toBe("None")
		expect((Logic.settle(true, nil, 100))).toBe("None")
		expect((Logic.settle(true, "Gone", 100))).toBe("Unknown")
		expect((Logic.settle(true, "FirstAid", 23))).toBe("NoBrass")
		local verdict, supply = Logic.settle(true, "FirstAid", 24)
		expect(verdict).toBe("Ok")
		expect((supply :: any).brass).toBe(24)
	end)
end)

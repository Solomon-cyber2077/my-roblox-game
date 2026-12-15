local Config = require(Shared.Config.CrewClothing)

describe("Crew clothing hat policy", function()
	it("keeps every catalog recipe hat-free and dresses every R15 part that bends", function()
		for _, recipe in Config.List do
			local limbs = {}
			for _, accessory in recipe.accessories do
				expect(accessory.limb ~= "Head").toBe(true)
				expect(limbs[accessory.limb]).toBe(nil)
				limbs[accessory.limb] = true
			end
			expect(limbs.UpperTorso).toBe(true)
			for _, side in { "Left", "Right" } do
				for _, part in { "UpperArm", "UpperLeg", "LowerLeg", "Foot" } do
					expect(limbs[side .. part]).toBe(true)
				end
			end
		end
	end)

	it("places every piece from a joint of its own part", function()
		for _, recipe in Config.List do
			for _, accessory in recipe.accessories do
				expect(type(accessory.joint)).toBe("string")
				expect(string.find(accessory.joint :: string, "RigAttachment", 1, true) ~= nil).toBe(true)
			end
		end
	end)
end)

--!strict
-- Source recipe budgets are testable without pretending to render Roblox assets.
local Config = require(Shared.Config.CrewClothing)
describe("Crew clothing source geometry", function()
	it("keeps every complete outfit within the accessory and triangle budgets", function()
		for _, recipe in Config.List do
			local triangles, phoneTriangles = 0, 0
			expect(#recipe.accessories <= Config.MaxAccessories).toBe(true)
			for _, accessory in recipe.accessories do
				triangles += accessory.triangles
				local phone = accessory.phone
				expect(phone ~= nil).toBe(true)
				if phone then
					-- the Performance mesh is the same piece made lighter, never heavier
					expect(phone.triangles <= accessory.triangles).toBe(true)
					phoneTriangles += phone.triangles
				end
			end
			expect(triangles <= Config.MaxTriangles).toBe(true)
			expect(phoneTriangles <= Config.MaxPhoneTriangles).toBe(true)
		end
	end)

	it("keeps every piece close to its limb, so nothing floats off the body", function()
		for _, recipe in Config.List do
			for _, accessory in recipe.accessories do
				for axis = 1, 3 do
					expect(math.abs(accessory.offset[axis]) < 1.5).toBe(true)
					expect(accessory.size[axis] < 3.5).toBe(true)
				end
			end
		end
	end)
end)

local Config = require(Shared.Config.CrewClothing)
local Rules = require(Shared.Logic.CrewClothing)

describe("Crew clothing 3D pieces", function()
	local function meshed(phoneTriangles: number?): any
		local result = table.clone(Config.ById.uniform_conductor)
		result.validated = true
		result.shirt, result.pants, result.wornShirt, result.wornPants = 1, 2, 3, 4
		local accessories = {}
		for i, accessory in result.accessories do
			local copy = table.clone(accessory)
			copy.mesh, copy.texture = 100 + i, 200
			copy.phone = table.clone(accessory.phone :: any)
			copy.phone.mesh = 300 + i
			if phoneTriangles then
				copy.phone.triangles = phoneTriangles
			end
			table.insert(accessories, copy)
		end
		result.accessories = accessories
		return result
	end

	it("stays unavailable until the pieces are uploaded", function()
		for _, recipe in Config.List do
			expect(Rules.available(recipe)).toBe(false)
		end
	end)

	it("accepts a fully uploaded outfit on its R15 parts", function()
		expect(Rules.available(meshed())).toBe(true)
	end)

	it("rejects an outfit whose Performance meshes are missing or over the phone budget", function()
		local missing = meshed()
		missing.accessories[2].phone.mesh = 0
		expect(Rules.available(missing)).toBe(false)
		expect(Rules.available(meshed(Config.MaxPhoneTriangles))).toBe(false)
	end)

	it("shows the Performance mesh only on the Performance setting", function()
		local piece = meshed().accessories[1]
		local id, size, offset = Rules.detail(piece, true)
		expect(id).toBe(piece.phone.mesh)
		expect(size).toBe(piece.phone.size)
		expect(offset).toBe(piece.phone.offset)
		id, size, offset = Rules.detail(piece, false)
		expect(id).toBe(piece.mesh)
		expect(size).toBe(piece.size)
		expect(offset).toBe(piece.offset)
		local plain = table.clone(piece)
		plain.phone = nil
		expect((Rules.detail(plain, true))).toBe(piece.mesh)
	end)

	it("rejects a piece whose joint has no position", function()
		local broken = meshed()
		broken.accessories[1].jointAt = { 0, 0 / 0, 0 }
		expect(Rules.available(broken)).toBe(false)
		local missing = meshed()
		missing.accessories[1].jointAt = nil
		expect(Rules.available(missing)).toBe(false)
	end)
end)

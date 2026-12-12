local Stations = require(Shared.Config.Stations)
local StationKit = require(Shared.Config.StationKit)
local Tuning = require(Shared.Config.Tuning)

local L = Tuning.StationLook

describe("Station edge as torn ground", function()
	it("gives every stop type its own odds over pieces the kit has", function()
		for _, name in L.EdgeLips do
			local piece = StationKit.Pieces[name]
			expect(piece ~= nil).toBe(true)
			expect(piece.hangs).toBe(true)
			-- the foot is the rail's line: the piece reaches past the yard's cut, over the drop
			expect(piece.centre[3] + piece.size[3] / 2).toBeGreaterThan(Stations.Edge.RailBack)
		end
		for id in Stations.List do
			local by = L.EdgeBy[Stations.baseOf(id)] -- a woven twin takes its base's edge
			expect(by ~= nil).toBe(true)
			expect(#by.lips).toBe(#L.EdgeLips)
			local total = 0
			for _, w in by.lips do
				expect(w >= 0).toBe(true)
				total += w
			end
			expect(total).toBeGreaterThan(0)
		end
	end)

	it("can tell every stop apart by its ground colour", function()
		-- StationDressing finds the stop type from the palette its dressing context carries
		local seen = {}
		for id, arch in Stations.List do
			local key = table.concat(arch.palette.ground, ",")
			expect(seen[key]).toBe(nil)
			seen[key] = id
		end
	end)

	it("keeps the pieces cheap, with a lighter one for phones", function()
		for _, name in L.EdgeLips do
			expect(StationKit.Pieces[name].tris).toBeLessThan(800)
			local lite = StationKit.Pieces[name .. "Lite"]
			expect(lite ~= nil).toBe(true)
			expect(lite.tris).toBeLessThan(StationKit.Pieces[name].tris / 3)
		end
	end)

	it("draws the full pieces only in their painted maps", function()
		-- the full pieces have white vertex colours: without their SurfaceAppearance they would be bare
		for _, name in L.EdgeLips do
			expect(typeof(StationKit.Pieces[name].look)).toBe("boolean")
			expect(StationKit.Pieces[name .. "Lite"].look).toBe(nil)
		end
	end)
end)

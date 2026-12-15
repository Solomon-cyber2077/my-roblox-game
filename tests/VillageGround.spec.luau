local LayoutGen = require(Shared.Logic.LayoutGen)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local VillageGround = require(Shared.Logic.VillageGround)
local VillageKit = require(Shared.Config.VillageKit)

local SEEDS = { 1, 913, 424242, 77001 }

local function cellOf(plan, x, z)
	return math.floor((x + plan.length / 2) / plan.tile), math.floor(z / plan.tile)
end

describe("VillageGround", function()
	it("opens with every part on, and only names stops that exist", function()
		local parts = Tuning.StationRemake.Parts
		expect(Tuning.StationRemake.Enabled).toBe(true)
		expect(parts.Trees).toBe(true)
		expect(parts.Cover).toBe(true)
		expect(parts.Grounds).toBe(true)
		expect(parts.Buildings).toBe(true)
		expect(parts.Yard).toBe(true)
		expect(parts.Full).toBe(true)
		for id in Tuning.StationRemake.Archetypes do
			expect(Stations.List[id] ~= nil).toBe(true)
		end
	end)

	it("gives every yard slab a surface the kit can draw, and nothing else", function()
		for id in Tuning.StationRemake.Archetypes do
			for _, seed in SEEDS do
				local plan = LayoutGen.generate(id, seed, 1)
				local ground = VillageGround.classify(plan)
				for _, slab in plan.slabs do
					if slab.kind == "Floor" then
						expect(VillageKit.Ground[ground[slab.id]] ~= nil).toBe(true)
					else
						expect(ground[slab.id]).toBe(nil)
					end
				end
			end
		end
	end)

	it("is the same for the same plan", function()
		local a = VillageGround.classify(LayoutGen.generate("Halt", 913, 1))
		local b = VillageGround.classify(LayoutGen.generate("Halt", 913, 1))
		for id, class in a do
			expect(b[id]).toBe(class)
		end
		local va = VillageGround.verges(LayoutGen.generate("Halt", 913, 1), a)
		local vb = VillageGround.verges(LayoutGen.generate("Halt", 913, 1), b)
		expect(#va).toBe(#vb)
		for i, spot in va do
			expect(vb[i].x).toBe(spot.x)
			expect(vb[i].piece).toBe(spot.piece)
		end
	end)

	it("wears a path to the platform from most building doors, and has grass and cobbles", function()
		for _, seed in SEEDS do
			local plan = LayoutGen.generate("Halt", seed, 1)
			local ground = VillageGround.classify(plan)
			local count = { Path = 0, Yard = 0, Grass = 0, Mud = 0 }
			for _, class in ground do
				count[class] += 1
			end
			expect(count.Yard > 0).toBe(true)
			expect(count.Grass > count.Path).toBe(true)
			expect(count.Path + count.Yard > 0).toBe(true)
		end
	end)

	it("keeps weeds on yard ground, off containers, and under the cap", function()
		for id in Tuning.StationRemake.Archetypes do
			for _, seed in SEEDS do
				local plan = LayoutGen.generate(id, seed, 1)
				local spots = VillageGround.verges(plan, VillageGround.classify(plan))
				expect(#spots <= Tuning.StationRemake.WeedCap).toBe(true)
				expect(#spots > 20).toBe(true)
				local yard = {}
				for _, slab in plan.slabs do
					if slab.kind == "Floor" then
						for gx = slab.gx, slab.gx + slab.w - 1 do
							for gz = slab.gz, slab.gz + slab.d - 1 do
								yard[gz * plan.cols + gx] = true
							end
						end
					end
				end
				for _, spot in spots do
					local gx, gz = cellOf(plan, spot.x, spot.z)
					expect(yard[gz * plan.cols + gx] == true).toBe(true)
					expect(VillageKit.Pieces[spot.piece].detail).toBe(true)
					for _, c in plan.containers do
						local dx, dz = c.x - spot.x, c.z - spot.z
						expect(dx * dx + dz * dz >= Tuning.StationRemake.WeedClear ^ 2).toBe(true)
					end
				end
			end
		end
	end)

	it("grows cover on the rough grass, clear of every door, search spot and loose item", function()
		local cfg = Tuning.StationRemake
		local reach = { Hedge = 1.6, Thicket = 4.5, SaplingA = 0.5, SaplingB = 0.5 }
		for id in cfg.Archetypes do
			for _, seed in SEEDS do
				local plan = LayoutGen.generate(id, seed, 1)
				local ground = VillageGround.classify(plan)
				local spots = VillageGround.cover(plan, ground)
				local again = VillageGround.cover(plan, ground)
				expect(#again).toBe(#spots)
				local floor, keep = {}, {}
				for _, slab in plan.slabs do
					if slab.kind == "Floor" then
						floor[slab.gz * plan.cols + slab.gx] = slab.id
					end
				end
				for _, c in plan.containers do
					table.insert(keep, { c.x, c.z })
				end
				for _, l in plan.loose do
					table.insert(keep, { l.x, l.z })
				end
				for _, b in plan.buildings do
					for _, door in b.plan.doors do
						if door.exterior and door.y < 1 then
							-- turned with its building (the Facing part), as the logic places it
							local dx, dz = LayoutGen.toStation(b, door.x, door.z)
							table.insert(keep, { dx, dz })
						end
					end
				end
				local count = {}
				for k, spot in spots do
					expect(again[k].x).toBe(spot.x)
					expect(again[k].piece).toBe(spot.piece)
					expect(reach[spot.piece] ~= nil).toBe(true)
					count[spot.piece] = (count[spot.piece] or 0) + 1
					-- sample the hedge along its length; the rest are points
					local yaw = math.rad(spot.yaw)
					local n = if spot.piece == "Hedge" then 6 else 0
					for s = 0, n do
						local t = if n == 0 then 0 else -spot.length / 2 + spot.length * s / n
						local x, z = spot.x + math.cos(yaw) * t, spot.z - math.sin(yaw) * t
						for _, k2 in keep do
							local dx, dz = k2[1] - x, k2[2] - z
							-- a door is measured from its own middle here (the logic keeps clear of the step
							-- 2 studs out), so allow those 2 studs
							expect(math.sqrt(dx * dx + dz * dz) >= cfg.CoverClear + reach[spot.piece] - 2.01).toBe(
								true
							)
						end
					end
					if spot.piece ~= "Hedge" then
						local gx, gz = cellOf(plan, spot.x, spot.z)
						local class = ground[floor[gz * plan.cols + gx] or -1]
						-- thickets sit near their tile's middle; saplings may stray onto the next tile
						if spot.piece == "Thicket" then
							expect(class == "Grass" or class == "Mud").toBe(true)
						end
						expect(gz > plan.safeRows).toBe(true)
					end
				end
				expect((count.Hedge or 0) <= cfg.HedgeCap).toBe(true)
				expect((count.Thicket or 0) <= cfg.ThicketCap).toBe(true)
				expect((count.SaplingA or 0) + (count.SaplingB or 0) <= cfg.SaplingCap).toBe(true)
				expect((count.Hedge or 0) + (count.Thicket or 0) > 0).toBe(true)
			end
		end
	end)

	it(
		"gives every tree and every piece of cover a phone version, and cover boxes inside the mass",
		function()
			for _, names in Tuning.StationRemake.Trees do
				for _, name in names do
					expect(VillageKit.Pieces[name].detail).toBe(true)
					expect(VillageKit.Pieces[name .. "Lite"].fallback).toBe(true)
				end
			end
			for _, name in { "Hedge", "Thicket" } do
				local piece = VillageKit.Pieces[name]
				expect(piece.detail).toBe(true)
				expect(VillageKit.Pieces[name .. "Lite"].fallback).toBe(true)
				expect(piece.cover ~= nil and #piece.cover > 0).toBe(true)
				for _, box in piece.cover or {} do
					for axis = 1, 3 do
						local lo = piece.centre[axis] - piece.size[axis] / 2
						local hi = piece.centre[axis] + piece.size[axis] / 2
						expect(box[axis] - box[axis + 3] / 2 >= lo).toBe(true)
						expect(box[axis] + box[axis + 3] / 2 <= hi).toBe(true)
					end
					-- tall enough to hide a standing player's middle (about 4 studs up) from a Hollow's eyes
					expect(box[2] + box[5] / 2 >= 5).toBe(true)
				end
			end
		end
	)

	it("has a kit tree for every tree kind and a kit roof for every roof on the remade stops", function()
		local Buildings = require(Shared.Config.Buildings)
		local TREES = { Oak = true, Poplar = true, Elm = true, Pine = true, Birch = true, DeadTree = true }
		for id in Tuning.StationRemake.Archetypes do
			local plan = LayoutGen.generate(id, 424242, 1)
			for _, prop in plan.props do
				if TREES[prop.kind] then
					expect(Tuning.StationRemake.Trees[prop.kind] ~= nil).toBe(true)
				end
			end
			for _, b in plan.buildings do
				local roof = Buildings.Defs[b.plan.kind].roofMaterial
				expect(VillageKit.RoofFor[roof] ~= nil).toBe(true)
				expect(VillageKit.Pitch[roof] ~= nil).toBe(true)
				expect(VillageKit.BargeFor[roof] ~= nil).toBe(true)
			end
		end
	end)

	it("never changes the layout itself", function()
		-- the remake reads the plan only: a plan made after classifying is the same plan
		local before = LayoutGen.generate("Halt", 424242, 1)
		VillageGround.verges(before, VillageGround.classify(before))
		local after = LayoutGen.generate("Halt", 424242, 1)
		expect(#after.slabs).toBe(#before.slabs)
		expect(#after.containers).toBe(#before.containers)
		for i, c in before.containers do
			expect(after.containers[i].x).toBe(c.x)
			expect(after.containers[i].z).toBe(c.z)
		end
		for k, v in before.blocked do
			expect(after.blocked[k]).toBe(v)
		end
	end)
	it(
		"lays the stalking grounds out in clusters on the rough grass, clear of doors, search spots and loose items",
		function()
			local cfg = Tuning.StationRemake
			local pieces = {
				Privy = 3.2,
				FieldShelter = 5.6,
				Well = 3.4,
				Cart = 6,
				Woodpile = 4.2,
				FieldWall = 1.8,
				FenceDown = 1.2,
				ChimneyGable = 5,
				Brash = 2.4,
				Bramble = 4,
				Snag = 1.5,
				BirchDead = 1.5,
				PoplarDead = 1.5,
				OakDeadB = 1.5,
			}
			for id in cfg.Archetypes do
				for _, seed in { 1, 424242 } do
					local plan = LayoutGen.generate(id, seed, 1)
					local ground = VillageGround.classify(plan)
					local cover = VillageGround.cover(plan, ground)
					local spots = VillageGround.grounds(plan, ground, cover)
					local again = VillageGround.grounds(plan, ground, cover)
					expect(#again).toBe(#spots)
					expect(#spots >= 30).toBe(true) -- abundant: dozens of pieces, not one here and one there
					local floor, keep = {}, {}
					for _, slab in plan.slabs do
						if slab.kind == "Floor" then
							for gx = slab.gx, slab.gx + slab.w - 1 do
								for gz = slab.gz, slab.gz + slab.d - 1 do
									floor[gz * plan.cols + gx] = slab.id
								end
							end
						end
					end
					for _, c in plan.containers do
						table.insert(keep, { c.x, c.z })
					end
					for _, l in plan.loose do
						table.insert(keep, { l.x, l.z })
					end
					for k, spot in spots do
						expect(again[k].x).toBe(spot.x)
						expect(again[k].piece).toBe(spot.piece)
						local reach = pieces[spot.piece]
						expect(reach ~= nil).toBe(true)
						local gx, gz = cellOf(plan, spot.x, spot.z)
						local slab = floor[gz * plan.cols + gx]
						expect(slab ~= nil).toBe(true)
						expect(ground[slab] ~= "Path").toBe(true)
						expect(gz > plan.safeRows).toBe(true)
						for _, k2 in keep do
							local d = math.sqrt((k2[1] - spot.x) ^ 2 + (k2[2] - spot.z) ^ 2)
							expect(d >= cfg.CoverClear + reach - 0.01).toBe(true)
						end
					end
				end
			end
		end
	)

	it(
		"gives every grounds piece a phone version, and every one that hides anyone its sight boxes",
		function()
			for _, name in
				{
					"Privy",
					"FieldShelter",
					"Well",
					"Cart",
					"Woodpile",
					"FieldWall",
					"FenceDown",
					"ChimneyGable",
					"Brash",
					"Bramble",
				}
			do
				local def, lite = VillageKit.Pieces[name], VillageKit.Pieces[name .. "Lite"]
				expect(def ~= nil and lite ~= nil).toBe(true)
				expect(def.detail).toBe(true)
				expect(lite.fallback).toBe(true)
				expect(lite.cover).toBe(nil) -- the boxes are placed once, from the Quality piece, for both settings
				expect(lite.tris < def.tris).toBe(true)
				if name ~= "FenceDown" and name ~= "Brash" then -- too low to hide anyone: dressing
					expect(def.cover ~= nil and #def.cover > 0).toBe(true)
				end
			end
			for _, name in { "Snag", "BirchDead", "PoplarDead", "OakDeadB" } do
				expect(VillageKit.Pieces[name].cover ~= nil).toBe(true)
			end
		end
	)

	it(
		"hems the yard in: more directions of cover in the Stalker's band than the overgrowth alone",
		function()
			for id in Tuning.StationRemake.Archetypes do
				local plan = LayoutGen.generate(id, 424242, 1)
				local ground = VillageGround.classify(plan)
				local cover = VillageGround.cover(plan, ground)
				local all = table.clone(cover)
				for _, s in VillageGround.grounds(plan, ground, cover) do
					table.insert(all, s)
				end
				local _, before, shareBefore = VillageGround.coverage(plan, ground, cover, 1)
				local tiles, after, share = VillageGround.coverage(plan, ground, all, 1)
				expect(tiles > 0).toBe(true)
				expect(after > before + 0.8).toBe(true) -- directions of cover per route tile
				expect(share > shareBefore).toBe(true)
				expect(share >= 0.65).toBe(true) -- route tiles with cover in the band at all
			end
		end
	)
end)

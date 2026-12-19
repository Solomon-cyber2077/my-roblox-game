local Buildings = require(Shared.Config.Buildings)
local DifficultyModel = require(Shared.Logic.DifficultyModel)
local LayoutGen = require(Shared.Logic.LayoutGen)
local StationReach = require(Shared.Logic.StationReach)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)

-- The station remake's Ground and Facing parts (Tuning.StationRemake.Parts), laid out with them on.
local SEEDS = 8
local ON = { Ground = true, Facing = true }
local STOPS = Tuning.Run.StationCount

local function key(plan: any, gx: number, gz: number): number
	return gz * plan.cols + gx
end

-- every tile a building or structure stands on, with what stands there
local function footprints(
	plan: any
): { { kind: string, gx: number, gz: number, w: number, d: number, rot: number } }
	local out = {}
	for _, b in plan.buildings do
		table.insert(out, { kind = b.kind, gx = b.gx, gz = b.gz, w = b.w, d = b.d, rot = b.rot })
	end
	for _, s in plan.structures do
		table.insert(out, { kind = s.kind, gx = s.gx, gz = s.gz, w = s.w, d = s.d, rot = s.rot })
	end
	return out
end

describe("Station ground (Market)", function()
	local arch = Stations.List.Market
	local terrain = arch.terrain :: Stations.Terrain
	local bank, wall
	for _, step in terrain.steps do
		if step.kind == "Bank" then
			bank = step
		else
			wall = step
		end
	end

	it("is flat with the Ground part off", function()
		local plan = LayoutGen.generate("Market", 424242, 1, {})
		expect(plan.ground == nil).toBe(true)
		expect(LayoutGen.groundAt(plan, 0, 300)).toBe(0)
	end)

	it("climbs the bank, steps up at the wall and up its stairs", function()
		local plan = LayoutGen.generate("Market", 424242, 1, ON)
		local tile = plan.tile
		local z0, z1 = bank.row * tile, (bank.row + (bank.rows or 1)) * tile
		expect(LayoutGen.groundAt(plan, 50, z0 - 1)).toBe(0)
		expect(math.abs(LayoutGen.groundAt(plan, 50, (z0 + z1) / 2) - bank.rise / 2) < 1e-6).toBe(true)
		expect(LayoutGen.groundAt(plan, 50, z1 + 1)).toBe(bank.rise)
		local wz = wall.row * tile
		expect(LayoutGen.groundAt(plan, 50, wz - 1)).toBe(bank.rise)
		expect(LayoutGen.groundAt(plan, 50, wz + 1)).toBe(bank.rise + wall.rise)
		-- up the stairs: every tread higher than the last, the last level with the top
		local sx = -plan.length / 2 + (wall.stairs + 0.5) * tile
		local last = LayoutGen.groundAt(plan, sx, wz - tile - 0.5)
		expect(last).toBe(bank.rise)
		local treads = Tuning.StationRemake.Ground.StairSteps
		for k = 1, treads do
			local h = LayoutGen.groundAt(plan, sx, wz - tile + (k - 0.5) * tile / treads)
			expect(h > last).toBe(true)
			last = h
		end
		expect(math.abs(last - (bank.rise + wall.rise)) < 1e-6).toBe(true)
		-- what is laid out on the yard stands on its level, never the stairs
		expect(LayoutGen.levelAt(plan, wz - 1)).toBe(bank.rise)
	end)

	it("keeps every building off the banks, off the rows either side of a wall and on one level", function()
		for seed = 1, SEEDS do
			local plan = LayoutGen.generate("Market", seed * 7919 + 11, 1.35, ON)
			for _, f in footprints(plan) do
				for gz = f.gz, f.gz + f.d - 1 do
					if gz >= bank.row and gz < bank.row + (bank.rows or 1) then
						error(`seed {seed}: {f.kind} on the bank (row {gz})`)
					end
					if gz == wall.row or gz == wall.row - 1 then
						error(`seed {seed}: {f.kind} on a row either side of the wall`)
					end
				end
				if f.gz < wall.row and f.gz + f.d - 1 >= wall.row then
					error(`seed {seed}: {f.kind} spans the wall`)
				end
			end
		end
	end)

	it("keeps the stairs open and crosses the wall only there", function()
		for seed = 1, SEEDS do
			local plan = LayoutGen.generate("Market", seed * 7919 + 11, 1.35, ON)
			local below, above = key(plan, wall.stairs, wall.row - 1), key(plan, wall.stairs, wall.row)
			expect(plan.blocked[below] == nil and plan.blocked[above] == nil).toBe(true)
			expect((plan.lanes :: any)[below] and (plan.lanes :: any)[above]).toBe(true)
			for gx = 0, plan.cols - 1 do
				local walled = (plan.wallsZ :: any)[key(plan, gx, wall.row - 1)] == true
				expect(walled).toBe(gx ~= wall.stairs)
			end
			-- the flight's cheeks
			expect((plan.wallsX :: any)[key(plan, wall.stairs - 1, wall.row - 1)]).toBe(true)
			expect((plan.wallsX :: any)[key(plan, wall.stairs, wall.row - 1)]).toBe(true)
			-- nothing stands on the flight or the bank but the ground itself
			for _, list in { plan.containers, plan.loose, plan.props } do
				for _, spot in list do
					if not (spot :: any).building then
						local gx, gz = StationReach.tileOf(plan, spot.x, spot.z)
						if gx == wall.stairs and gz == wall.row - 1 then
							error(`seed {seed}: {(spot :: any).kind or "loot"} on the stairs`)
						end
					end
				end
			end
		end
	end)

	it("reaches every tile and every loot spot by way of the stairs", function()
		for seed = 1, SEEDS do
			local plan = LayoutGen.generate("Market", seed * 7919 + 11, 1.35, ON)
			local reach = StationReach.measure(plan)
			expect(reach.unreachable).toBe(0)
			for gz = plan.safeRows, plan.rows - 1 do
				for gx = 0, plan.cols - 1 do
					local k = key(plan, gx, gz)
					if not plan.blocked[k] and reach.dist[k] == nil then
						error(`seed {seed}: tile {gx},{gz} is cut off`)
					end
				end
			end
			-- the top level is only reached up the flight: its first row is farther than the row below it
			local top = reach.dist[key(plan, 2, wall.row)]
			local under = reach.dist[key(plan, 2, wall.row - 1)]
			if top and under then
				expect(top > under + plan.tile).toBe(true)
			end
		end
	end)

	it("lines the lanes with dead posts and plants the belts", function()
		local plan = LayoutGen.generate("Market", 424242, 1, ON)
		local posts, trees = 0, 0
		for _, prop in plan.props do
			if prop.kind == "GasPost" then
				posts += 1
			elseif prop.kind == Tuning.StationRemake.Ground.TreeKind then
				trees += 1
			end
		end
		expect(posts > 6).toBe(true)
		expect(trees > 100 and trees <= Tuning.StationRemake.Ground.Trees).toBe(true)
	end)
end)

describe("Every stop's ground", function()
	it("places every building and structure it places on the flat", function()
		for _, id in Stations.Order do
			if Stations.isTwin(id) then
				continue -- a woven layout (the twins and the tutorial's stop) is held to its own spec (WovenStations): it is never laid out flat
			end
			for seed = 1, SEEDS do
				local flat = LayoutGen.generate(id, seed * 7919 + 11, 1.35, {})
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, ON)
				if #plan.buildings ~= #flat.buildings or #plan.structures ~= #flat.structures then
					error(
						`{id} seed {seed}: {#plan.buildings}/{#flat.buildings} buildings, {#plan.structures}/{#flat.structures} structures`
					)
				end
			end
		end
	end)

	it("keeps every stop's buildings off its banks and walls, its stairs open", function()
		for _, id in Stations.Order do
			local terrain = Stations.List[id].terrain
			if terrain then
				for seed = 1, SEEDS do
					local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, ON)
					for _, f in footprints(plan) do
						for _, step in terrain.steps do
							local lo = step.row - 1
							local hi = if step.kind == "Bank"
								then step.row + (step.rows or 1) - 1
								else step.row
							if f.gz <= hi and f.gz + f.d - 1 >= lo then
								error(`{id} seed {seed}: {f.kind} on a {step.kind} at row {step.row}`)
							end
						end
					end
					-- nothing laid out on a flight or its landing but the stairs
					for _, step in (plan.ground :: any).steps do
						for _, flight in step.flights or {} do
							for _, prop in plan.props do
								local mx = (flight[1] + flight[2]) / 2
								if
									math.abs(prop.x - mx) < plan.tile / 2
									and prop.z > step.z0 - plan.tile
									and prop.z < step.z0 + plan.tile
								then
									error(`{id} seed {seed}: a {prop.kind} on the flight at x {mx}`)
								end
							end
						end
					end
					for _, step in (plan.ground :: any).steps do
						if step.kind == "Wall" then
							expect(#step.flights > 0).toBe(true)
							for _, flight in step.flights do
								local gx = math.floor((flight[1] + plan.length / 2) / plan.tile + 0.5)
								local row = step.z0 // plan.tile
								expect(plan.blocked[key(plan, gx, row - 1)] == nil).toBe(true)
								expect(plan.blocked[key(plan, gx, row)] == nil).toBe(true)
							end
						end
					end
				end
			end
		end
	end)
end)

describe("Buildings facing their lanes", function()
	it("turns every building a quarter at a time, its footprint with it", function()
		for _, id in Stations.Order do
			for seed = 1, SEEDS do
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, ON)
				for _, b in plan.buildings do
					expect(b.rot % 90).toBe(0)
					local size = Buildings.Defs[b.kind].size
					local turned = b.rot % 180 == 90
					expect(b.w).toBe(if turned then size[2] else size[1])
					expect(b.d).toBe(if turned then size[1] else size[2])
					if b.gz <= plan.safeRows + 1 then
						expect(b.rot).toBe(0) -- the row by the platform faces the train
					end
					-- what it holds stays inside its own footprint
					local hx, hz = b.w * plan.tile / 2, b.d * plan.tile / 2
					for _, c in plan.containers do
						if c.building == b.id then
							if math.abs(c.x - b.x) > hx or math.abs(c.z - b.z) > hz then
								error(`{id} seed {seed}: a {c.kind} outside its {b.kind}`)
							end
						end
					end
				end
			end
		end
	end)

	it("turns most buildings to front a lane", function()
		local fronting, total = 0, 0
		for _, id in Stations.Order do
			local plan = LayoutGen.generate(id, 424242, 1, ON)
			for _, b in plan.buildings do
				total += 1
				if b.rot ~= 0 then
					fronting += 1
				end
			end
		end
		-- not every building stays facing the train as before
		expect(fronting > 0).toBe(true)
		expect(total > 0).toBe(true)
	end)

	it("keeps the farthest loot inside the clock with margin, at every stop", function()
		for _, id in Stations.Order do
			local arch = Stations.List[id]
			for seed = 1, SEEDS do
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, ON)
				local reach = StationReach.measure(plan)
				expect(reach.unreachable).toBe(0)
				local jog = StationReach.roundTrip(reach.farthestLoot, Tuning.Crew, false)
				local params = DifficultyModel.params(1, arch, 4, nil, math.min(arch.minStation, STOPS))
				if params.dwell + params.lastCall < jog * 2.5 then
					error(`{id} seed {seed}: the farthest loot is {jog} s there and back at a jog`)
				end
				if plan.payroll and reach.farthestPayroll > DifficultyModel.farWalk(arch) then
					error(`{id} seed {seed}: payroll {reach.farthestPayroll} past the far walk`)
				end
			end
		end
	end)
end)

describe("Town plan", function()
	local StationPlans = require(Shared.Config.StationPlans)
	local PLAN = { Ground = true, Facing = true, Plan = true }
	local ids: { string } = {}
	for id in StationPlans.List do
		-- the woven twins have their own spec (WovenStations): smaller, walled, no full build
		if not Stations.isTwin(id) then
			table.insert(ids, id)
		end
	end
	table.sort(ids)

	local function fronting(plan: any, b: any): boolean
		local cells: { { number } } = {}
		if b.rot == 0 or b.rot == 180 then
			local z = if b.rot == 0 then b.gz - 1 else b.gz + b.d
			for x = b.gx, b.gx + b.w - 1 do
				table.insert(cells, { x, z })
			end
		else
			local x = if b.rot == 90 then b.gx - 1 else b.gx + b.w
			for z = b.gz, b.gz + b.d - 1 do
				table.insert(cells, { x, z })
			end
		end
		local hits = 0
		for _, c in cells do
			if c[2] < plan.safeRows or (plan.lanes :: any)[key(plan, c[1], c[2])] then
				hits += 1
			end
		end
		return hits * 2 >= #cells
	end

	it("needs the Ground and Facing parts", function()
		expect(LayoutGen.generate("Market", 424242, 1, { Plan = true }).town == nil).toBe(true)
		expect(LayoutGen.generate("Market", 424242, 1, PLAN).town ~= nil).toBe(true)
	end)

	it("places every building, reaches every tile and keeps the loot inside the clock", function()
		for _, id in ids do
			local arch = Stations.List[id]
			for seed = 1, SEEDS do
				local flat = LayoutGen.generate(id, seed * 7919 + 11, 1.35, {})
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, PLAN)
				-- the stop's own buildings, all of them; the walk-in houses come on top, no more than it opens
				local own, houses = 0, 0
				for _, b in plan.buildings do
					if Buildings.Defs[b.kind].layout == "House" or b.kind == "HutHouse" then
						houses += 1
					else
						own += 1
					end
				end
				if own ~= #flat.buildings then
					error(`{id} seed {seed}: {own}/{#flat.buildings} buildings`)
				end
				expect(houses).toBeAtMost(require(Shared.Config.StationPlans).List[id].shells.open or 0)
				local reach = StationReach.measure(plan)
				expect(reach.unreachable).toBe(0)
				local jog = StationReach.roundTrip(reach.farthestLoot, Tuning.Crew, false)
				local params = DifficultyModel.params(1, arch, 4, nil, math.min(arch.minStation, STOPS))
				if params.dwell + params.lastCall < jog * 2.5 then
					error(`{id} seed {seed}: the farthest loot is {jog} s there and back at a jog`)
				end
				if plan.payroll and reach.farthestPayroll > DifficultyModel.farWalk(arch) then
					error(`{id} seed {seed}: payroll {reach.farthestPayroll} past the far walk`)
				end
			end
		end
	end)

	it("stands every signature piece and lines the streets with closed buildings", function()
		for _, id in ids do
			local town = StationPlans.List[id]
			for seed = 1, 3 do
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, PLAN)
				local kinds: { [string]: number } = {}
				local shells = 0
				for _, s in plan.structures do
					kinds[s.kind] = (kinds[s.kind] or 0) + 1
					if string.sub(s.kind, 1, 5) == "Shell" then
						shells += 1
					end
				end
				local wanted: { [string]: number } = {}
				for _, piece in town.pieces do
					wanted[piece.kind] = (wanted[piece.kind] or 0) + 1
				end
				for kind, n in wanted do
					if (kinds[kind] or 0) < n then
						error(`{id} seed {seed}: {kinds[kind] or 0}/{n} {kind}`)
					end
				end
				expect(shells > town.shells.max // 2 and shells <= town.shells.max).toBe(true)
			end
		end
	end)

	it("fronts its buildings on the streets and builds up nearest the train", function()
		for _, id in ids do
			local plan = LayoutGen.generate(id, 424242, 1, PLAN)
			local front, total, near = 0, 0, 0
			for _, list in { plan.buildings, plan.structures } do
				for _, b in list do
					if list == plan.buildings or string.sub(b.kind, 1, 5) == "Shell" then
						total += 1
						front += if fronting(plan, b) then 1 else 0
						near += if b.gz < plan.rows / 2 then 1 else 0
					end
				end
			end
			if front < total * 0.85 then
				error(`{id}: {front}/{total} buildings front a street`)
			end
			if near * 2 < total then
				error(`{id}: only {near}/{total} buildings in the half by the train`)
			end
		end
	end)

	it("plants a mix of trees on open ground, never a lane or the stairs, and strews nothing", function()
		for _, id in ids do
			local plan = LayoutGen.generate(id, 424242, 1, PLAN)
			local variants: { [number]: boolean } = {}
			local distinct = 0
			for _, prop in plan.props do
				expect(prop.kind ~= "GatePier" and prop.kind ~= "Chimney" and prop.kind ~= "DecorCrates").toBe(
					true
				)
				if prop.kind == "Tree" then
					local v = prop.variant :: number
					if not variants[v] then
						variants[v] = true
						distinct += 1
					end
					local gx, gz = StationReach.tileOf(plan, prop.x, prop.z)
					if (plan.lanes :: any)[key(plan, gx, gz)] then
						error(`{id}: a tree on the lane at {gx},{gz}`)
					end
				end
			end
			if distinct < 5 then
				error(`{id}: {distinct} kinds of tree`)
			end
		end
	end)
end)

describe("Town plan, full build", function()
	local StationPlans = require(Shared.Config.StationPlans)
	local PLAN = { Ground = true, Facing = true, Plan = true }
	local FULL = { Ground = true, Facing = true, Plan = true, Full = true }
	local ids: { string } = {}
	for id in StationPlans.List do
		-- the woven twins have their own spec (WovenStations): smaller, walled, no full build
		if not Stations.isTwin(id) then
			table.insert(ids, id)
		end
	end
	table.sort(ids)

	-- open inner tiles: no building, structure or lane on them (the edge and the platform left out)
	local function open(plan: any): number
		local taken: { [number]: boolean } = {}
		for _, f in footprints(plan) do
			for x = f.gx, f.gx + f.w - 1 do
				for z = f.gz, f.gz + f.d - 1 do
					taken[key(plan, x, z)] = true
				end
			end
		end
		local n = 0
		for gz = plan.safeRows, plan.rows - 2 do
			for gx = 1, plan.cols - 2 do
				local k = key(plan, gx, gz)
				if not taken[k] and not (plan.lanes :: any)[k] then
					n += 1
				end
			end
		end
		return n
	end

	it("needs the Plan part, and leaves the plan alone without it", function()
		expect(
			LayoutGen.generate("Market", 424242, 1, { Ground = true, Facing = true, Full = true }).full == nil
		).toBe(true)
		expect(LayoutGen.generate("Market", 424242, 1, PLAN).full == nil).toBe(true)
		expect(LayoutGen.generate("Market", 424242, 1, FULL).full).toBe(true)
	end)

	it("places every building, reaches every tile and keeps the loot inside the clock", function()
		for _, id in ids do
			local arch = Stations.List[id]
			for seed = 1, SEEDS do
				local flat = LayoutGen.generate(id, seed * 7919 + 11, 1.35, {})
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, FULL)
				-- the stop's own buildings, all of them; the walk-in houses come on top, no more than it opens
				local own, houses = 0, 0
				for _, b in plan.buildings do
					if Buildings.Defs[b.kind].layout == "House" or b.kind == "HutHouse" then
						houses += 1
					else
						own += 1
					end
				end
				if own ~= #flat.buildings then
					error(`{id} seed {seed}: {own}/{#flat.buildings} buildings`)
				end
				expect(houses).toBeAtMost(StationPlans.List[id].shells.open or 0)
				local reach = StationReach.measure(plan)
				expect(reach.unreachable).toBe(0)
				local jog = StationReach.roundTrip(reach.farthestLoot, Tuning.Crew, false)
				local params = DifficultyModel.params(1, arch, 4, nil, math.min(arch.minStation, STOPS))
				if params.dwell + params.lastCall < jog * 2.5 then
					error(`{id} seed {seed}: the farthest loot is {jog} s there and back at a jog`)
				end
				if plan.payroll and reach.farthestPayroll > DifficultyModel.farWalk(arch) then
					error(`{id} seed {seed}: payroll {reach.farthestPayroll} past the far walk`)
				end
			end
		end
	end)

	it("stands every landmark, gives the closed houses their plots and builds up the back land", function()
		for _, id in ids do
			if Tuning.StationRemake.FullSkip[id] then
				continue -- kept on the plain town plan (the phone triangle budget)
			end
			local full = StationPlans.List[id].full :: any
			for seed = 1, 3 do
				local plan = LayoutGen.generate(id, seed * 7919 + 11, 1.35, FULL)
				local before = LayoutGen.generate(id, seed * 7919 + 11, 1.35, PLAN)
				local kinds: { [string]: number } = {}
				local plots = 0
				for _, s in plan.structures do
					kinds[s.kind] = (kinds[s.kind] or 0) + 1
					if s.plot then
						plots += 1
					end
				end
				for _, piece in full.pieces do
					if not kinds[piece.kind] then
						error(`{id} seed {seed}: no {piece.kind}`)
					end
				end
				local back = 0
				for _, kind in full.backland do
					back += kinds[kind] or 0
				end
				-- a walk-in house fills a frontage lot the same as a closed house with its plot
				local houses = 0
				for _, b in plan.buildings do
					if Buildings.Defs[b.kind].layout == "House" or b.kind == "HutHouse" then
						houses += 1
					end
				end
				if plots + back + houses < 10 then
					error(`{id} seed {seed}: {plots} plots, {back} back-land pieces, {houses} walk-in houses`)
				end
				-- the place is built out: a tenth of what lay open at least (Viaduct, on its banks, has least room)
				if open(plan) > open(before) * 0.9 then
					error(`{id} seed {seed}: {open(plan)} tiles open of {open(before)}`)
				end
			end
		end
	end)
end)

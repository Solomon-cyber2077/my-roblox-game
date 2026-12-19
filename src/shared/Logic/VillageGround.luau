--!strict
--[[
	The station remake's ground (B12, Tuning.StationRemake): how a dead village's yard reads, from the
	LayoutGen plan alone, without moving anything players touch.

	Every yard tile keeps its slab, its collision and its height; only its surface changes. Paths are
	worn where people once walked: from each building's ground-floor door, the shortest way over open
	tiles to the forecourt by the platform. The forecourt row and the tiles round each building are
	cobbled; the rest has gone back to rough grass, with mud where it lies wet. Weeds (the kit's
	WeedsGrass and WeedsDock) grow along the paths' edges and at the foot of the walls, clear of doors and
	of every container's search spot.

	Cover (step 4): old garden hedges gone wild beside the paths, bramble thickets on the rough grass
	and saplings come up through it, all clear of doors, search spots, loose items and props. The
	hedges and thickets are sight-only cover (Tuning.SightCover): players walk through them, Hollows
	cannot see through them.

	The stalking grounds (owner 11-18, 11-21: "abundant rather than one tree here and another there"):
	clusters of cover out on the rough grass, never singles. Copses of dead trees over bramble and brash, a
	range of outbuildings (privy, field shelter, woodpile), a fallen cottage's chimney gable, a well yard, a
	field wall or fence gone over with thickets along it. Each goes where it adds the most cover in the
	Stalker's band (Logic/Stalk, 24-33 studs) round the yard's tiles, spread over eight directions so the
	stop is hemmed in all round, out of the lamp pools and back from the sinkhole edge.

	Pure and seeded from the plan, so the server, the export and the specs agree.
]]

local Shared = script.Parent.Parent
local Buildings = require(Shared.Config.Buildings)
local Kit = require(Shared.Config.VillageKit)
local Tuning = require(Shared.Config.Tuning)
local Rng = require(Shared.Util.Rng)
local LayoutGen = require(script.Parent.LayoutGen)

-- A point in a building's own plan in station-local coordinates (turned to face its lane: Logic/LayoutGen)
local function toStation(building: any, lx: number, lz: number): (number, number)
	return LayoutGen.toStation(building, lx, lz)
end

export type Ground = "Path" | "Yard" | "Grass" | "Mud"
export type Spot = { x: number, z: number, yaw: number, piece: string, scale: number }
export type CoverSpot = { x: number, z: number, yaw: number, piece: string, length: number, scale: number }

type Plan = {
	archetype: string,
	seed: number,
	length: number,
	tile: number,
	cols: number,
	rows: number,
	safeRows: number,
	slabs: { { id: number, gx: number, gz: number, w: number, d: number, kind: string, building: number? } },
	buildings: { { id: number, x: number, z: number, slab: number, plan: any } },
	containers: { { x: number, z: number } },
	loose: { { x: number, z: number } }?,
	props: { { kind: string, x: number, z: number, rot: number, size: number? } }?,
	blocked: { [number]: boolean },
	-- the Ground part (Logic/LayoutGen): cobbled lanes and the walls crossed only up their stairs
	lanes: { [number]: boolean }?,
	ground: { steps: { { kind: string, z0: number, flights: { { number } }? } }, tile: number }?,
	wallsZ: { [number]: boolean }?,
	wallsX: { [number]: boolean }?,
}

local VillageGround = {}

local DIRECTIONS = { { 0, -1 }, { -1, 0 }, { 1, 0 }, { 0, 1 } } -- toward the platform first

local function cellOf(plan: Plan, x: number, z: number): (number, number)
	return math.floor((x + plan.length / 2) / plan.tile), math.floor(z / plan.tile)
end

-- The yard tiles (Floor slabs) by cell, and the cells under buildings.
local function cells(plan: Plan): ({ [number]: number }, { [number]: boolean })
	local floor: { [number]: number } = {}
	local built: { [number]: boolean } = {}
	for _, slab in plan.slabs do
		for gx = slab.gx, slab.gx + slab.w - 1 do
			for gz = slab.gz, slab.gz + slab.d - 1 do
				local i = gz * plan.cols + gx
				if slab.kind == "Floor" then
					floor[i] = slab.id
				elseif slab.kind == "Foundation" then
					built[i] = true
				end
			end
		end
	end
	return floor, built
end

-- The keys of a cell table in order, so seeded draws never depend on table order.
local function sorted(t: { [number]: any }): { number }
	local keys = {}
	for i in t do
		table.insert(keys, i)
	end
	table.sort(keys)
	return keys
end

-- The cell just outside each ground-floor exterior door, building by building.
local function doorCells(plan: Plan): { { number } }
	local found = {}
	for _, building in plan.buildings do
		for _, door in building.plan.doors do
			if door.exterior and door.y < 1 then
				local step = plan.tile * 0.75
				local x, z = toStation(
					building,
					door.x + (if door.axis == "Z" then door.outward * step else 0),
					door.z + (if door.axis == "X" then door.outward * step else 0)
				)
				local gx, gz = cellOf(plan, x, z)
				table.insert(found, { gx, gz })
			end
		end
	end
	return found
end

-- Slab id -> its surface, for every Floor slab (a slab larger than a tile takes its first tile's).
function VillageGround.classify(plan: Plan): { [number]: Ground }
	local cfg = Tuning.StationRemake
	local floor, built = cells(plan)
	local cols, rows = plan.cols, plan.rows
	local class: { [number]: Ground } = {}
	local function open(gx: number, gz: number): boolean
		if gx < 0 or gx >= cols or gz < plan.safeRows or gz >= rows then
			return false
		end
		local i = gz * cols + gx
		return floor[i] ~= nil and not plan.blocked[i]
	end

	-- worn paths: breadth first from each door to the forecourt row
	for _, start in doorCells(plan) do
		local sx, sz = start[1], start[2]
		if open(sx, sz) then
			local from: { [number]: number } = { [sz * cols + sx] = -1 }
			local queue = { sz * cols + sx }
			local head = 1
			local goal: number? = nil
			while head <= #queue do
				local i = queue[head]
				head += 1
				local gx, gz = i % cols, i // cols
				if gz == plan.safeRows then
					goal = i
					break
				end
				for _, d in DIRECTIONS do
					local nx, nz = gx + d[1], gz + d[2]
					local ni = nz * cols + nx
					local walls = if d[2] ~= 0 then plan.wallsZ else plan.wallsX
					local wallKey = if d[1] + d[2] > 0 then i else ni
					local walled = walls ~= nil and walls[wallKey] == true
					if open(nx, nz) and from[ni] == nil and not walled then
						from[ni] = i
						table.insert(queue, ni)
					end
				end
			end
			local i = goal
			while i ~= nil and i >= 0 do
				class[i] = "Path"
				i = from[i]
			end
		end
	end

	-- cobbles: the Ground part's lanes, the forecourt row, and every tile touching a building
	if plan.lanes then
		for i in plan.lanes do
			if floor[i] then
				class[i] = "Yard"
			end
		end
	end
	local rng = Rng.new(Rng.derive(plan.seed, "villageGround", plan.archetype))
	local order = sorted(floor)
	local wet = {} -- a few seeded wet hollows that spread to their neighbours
	for _, i in order do
		local gz = i // cols
		if gz > plan.safeRows and class[i] == nil and rng:chance(cfg.MudSeeds) then
			wet[i] = true
		end
	end
	for _, i in order do
		local gx, gz = i % cols, i // cols
		local near = gz == plan.safeRows
		local damp = false
		for dz = -1, 1 do
			for dx = -1, 1 do
				local nx, nz = gx + dx, gz + dz
				if nx >= 0 and nx < cols and nz >= 0 and nz < rows then
					local ni = nz * cols + nx
					if built[ni] then
						near = true
					end
					if wet[ni] then
						damp = true
					end
				end
			end
		end
		if near then
			class[i] = "Yard"
		elseif class[i] == nil then
			class[i] = if damp then "Mud" else "Grass"
		end
	end

	local bySlab: { [number]: Ground } = {}
	for _, slab in plan.slabs do
		if slab.kind == "Floor" then
			bySlab[slab.id] = class[slab.gz * cols + slab.gx] or "Grass"
		end
	end
	return bySlab
end

-- Where the weeds grow, in station-local studs on the ground (y 0): along the edges where a path or
-- the cobbles meet grass, on the grass side, and at the foot of every building's outer walls, clear of
-- doors and containers. At most Tuning.StationRemake.WeedCap, thinned evenly.
function VillageGround.verges(plan: Plan, ground: { [number]: Ground }): { Spot }
	local cfg = Tuning.StationRemake
	local rng = Rng.new(Rng.derive(plan.seed, "villageVerges", plan.archetype))
	local floor = cells(plan)
	local cols = plan.cols
	local tile = plan.tile
	local spots: { Spot } = {}
	local function clear(x: number, z: number): boolean
		for _, c in plan.containers do
			local dx, dz = c.x - x, c.z - z
			if dx * dx + dz * dz < cfg.WeedClear * cfg.WeedClear then
				return false
			end
		end
		return true
	end
	local function add(x: number, z: number)
		if clear(x, z) then
			table.insert(spots, {
				x = x,
				z = z,
				yaw = rng:range(0, 360),
				piece = if rng:chance(0.62) then "WeedsGrass" else "WeedsDock",
				scale = rng:range(0.75, 1.25),
			})
		end
	end
	local function surface(i: number): Ground?
		local slab = floor[i]
		return if slab then ground[slab] else nil
	end
	local worn = { Path = true, Yard = true }

	-- edges between worn ground and grass, walked cell by cell, on the grass side
	for _, i in sorted(floor) do
		local s = surface(i)
		if s == "Grass" or s == "Mud" then
			local gx, gz = i % cols, i // cols
			local cx = -plan.length / 2 + (gx + 0.5) * tile
			local cz = (gz + 0.5) * tile
			for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
				local nx, nz = gx + d[1], gz + d[2]
				local n = if nx >= 0 and nx < cols then surface(nz * cols + nx) else nil
				if n and worn[n] then
					local along = tile / cfg.WeedSpacing
					for k = 0, math.floor(along) - 1 do
						local t = (k + 0.5) / math.floor(along) - 0.5 + rng:range(-0.12, 0.12)
						local inset = tile / 2 - rng:range(0.6, 2.2)
						local x = cx + d[1] * inset + (if d[1] == 0 then t * tile else 0)
						local z = cz + d[2] * inset + (if d[2] == 0 then t * tile else 0)
						add(x, z)
					end
				end
			end
		end
	end

	-- the foot of the walls, a stud out, skipping each door's span
	local wall = Buildings.Wall
	for _, building in plan.buildings do
		local bp = building.plan
		local ox, oz = bp.outerX, bp.outerZ
		local sides = {
			{ axis = "X", fixed = -oz, outward = -1, span = ox },
			{ axis = "X", fixed = oz, outward = 1, span = ox },
			{ axis = "Z", fixed = -ox, outward = -1, span = oz },
			{ axis = "Z", fixed = ox, outward = 1, span = oz },
		}
		for _, side in sides do
			local a = -side.span + 1.5
			while a < side.span - 1.5 do
				local inDoor = false
				for _, door in bp.doors do
					if
						door.exterior
						and door.y < 1
						and door.axis == side.axis
						and door.outward == side.outward
					then
						local at = if side.axis == "X" then door.x else door.z
						if math.abs(a - at) < door.width / 2 + 1.5 then
							inDoor = true
						end
					end
				end
				if not inDoor and rng:chance(cfg.WallWeeds) then
					local off = side.fixed + side.outward * (wall / 2 + rng:range(0.5, 1.4))
					local x, z = toStation(
						building,
						if side.axis == "X" then a else off,
						if side.axis == "X" then off else a
					)
					local gx, gz = cellOf(plan, x, z)
					if gz >= plan.safeRows and floor[gz * cols + gx] then
						add(x, z)
					end
				end
				a += cfg.WeedSpacing * rng:range(0.6, 1.4)
			end
		end
	end

	if #spots > cfg.WeedCap then
		local kept = {}
		local step = #spots / cfg.WeedCap
		for k = 0, cfg.WeedCap - 1 do
			table.insert(kept, spots[math.floor(k * step) + 1])
		end
		spots = kept
	end
	return spots
end

-- The station-local spot just outside each ground-floor exterior door.
local function doorSpots(plan: Plan): { { number } }
	local found = {}
	for _, building in plan.buildings do
		for _, door in building.plan.doors do
			if door.exterior and door.y < 1 then
				local x, z = toStation(
					building,
					door.x + (if door.axis == "Z" then door.outward * 2 else 0),
					door.z + (if door.axis == "X" then door.outward * 2 else 0)
				)
				table.insert(found, { x, z })
			end
		end
	end
	return found
end

-- Points across every flight of stairs, its landing and the tile below it (the Ground part): cover and the
-- stalking grounds keep their clearance from these, so nothing stands on a way up.
local function stairSpots(plan: Plan): { { number } }
	local found = {}
	local ground = plan.ground
	if ground then
		for _, step in ground.steps do
			local flights: { { number } } = step.flights or {}
			for _, flight in flights do
				local x0, x1 = flight[1], flight[2]
				for _, dz in { -1.5, -0.5, 0.5 } do
					for _, fx in { 0, 0.5, 1 } do
						table.insert(found, { x0 + (x1 - x0) * fx, step.z0 + dz * ground.tile })
					end
				end
			end
		end
	end
	return found
end

-- the boundary and the sinkhole edge's stop: cover is never placed against these, so they are not props
-- to keep clear of here
local FENCES = {
	FencePicket = true,
	FenceIron = true,
	FenceRail = true,
	WallStone = true,
	Hedge = true,
	EdgeMark = true,
}
local TREES = { Oak = true, Poplar = true, Elm = true, Pine = true, Birch = true, DeadTree = true }

--[[
	Where the overgrowth grows, in station-local studs on the ground: overgrown hedges (piece "Hedge",
	`length` studs along its local X) on the grass beside the paths and cobbles, bramble thickets ("Thicket") on rough
	grass, and saplings ("SaplingA", "SaplingB") come up through the grass. Every one keeps clear of the
	doors, search spots and loose items (CoverClear plus its own reach) and of other props.
]]
function VillageGround.cover(plan: Plan, ground: { [number]: Ground }): { CoverSpot }
	local cfg = Tuning.StationRemake
	local rng = Rng.new(Rng.derive(plan.seed, "villageCover", plan.archetype))
	local floor = cells(plan)
	local cols, tile = plan.cols, plan.tile
	local keep: { { number } } = {} -- points cover must keep CoverClear from
	for _, c in plan.containers do
		table.insert(keep, { c.x, c.z })
	end
	if plan.loose then
		for _, l in plan.loose do
			table.insert(keep, { l.x, l.z })
		end
	end
	for _, d in doorSpots(plan) do
		table.insert(keep, d)
	end
	for _, d in stairSpots(plan) do
		table.insert(keep, d)
	end
	-- the props cover stands clear of: a tree by its trunk only (a hedge may grow round one, as hedgerow
	-- oaks stand in theirs), anything else by PropClear
	local others: { { x: number, z: number, tree: boolean } } = {}
	if plan.props then
		for _, prop in plan.props do
			if not FENCES[prop.kind] then
				table.insert(others, { x = prop.x, z = prop.z, tree = TREES[prop.kind] == true })
			end
		end
	end
	local spots: { CoverSpot } = {}
	-- trees: whether a tree's trunk may stand inside this cover (hedges only)
	local function clear(x: number, z: number, reach: number, trees: boolean): boolean
		for _, k in keep do
			local dx, dz = k[1] - x, k[2] - z
			if dx * dx + dz * dz < (cfg.CoverClear + reach) ^ 2 then
				return false
			end
		end
		for _, o in others do
			if not (o.tree and trees) then
				local dx, dz = o.x - x, o.z - z
				local r = if o.tree then 2.5 else cfg.PropClear
				if dx * dx + dz * dz < (r + reach) ^ 2 then
					return false
				end
			end
		end
		for _, s in spots do
			local dx, dz = s.x - x, s.z - z
			local gap = if s.piece == "Hedge" then 2 else if s.piece == "Thicket" then 5 else 1.5
			if s.piece ~= "Hedge" and dx * dx + dz * dz < (gap + reach) ^ 2 then
				return false
			end
			if s.piece == "Hedge" then -- the hedge is a line: measure to its nearest point
				local yaw = math.rad(s.yaw)
				local ax, az = math.cos(yaw), -math.sin(yaw)
				local t = math.clamp(-dx * ax - dz * az, -s.length / 2, s.length / 2)
				local px, pz = s.x + ax * t - x, s.z + az * t - z
				if px * px + pz * pz < (gap + reach) ^ 2 then
					return false
				end
			end
		end
		return true
	end
	local function lineClear(x: number, z: number, yaw: number, length: number): boolean
		local ax, az = math.cos(math.rad(yaw)), -math.sin(math.rad(yaw))
		local n = math.max(1, math.floor(length / 2))
		for k = 0, n do
			local t = -length / 2 + length * k / n
			if not clear(x + ax * t, z + az * t, 1.6, true) then
				return false
			end
		end
		return true
	end

	-- the rough-grass tiles past the forecourt, in a seeded order so cover spreads over the whole yard
	local half = plan.length / 2
	local rough: { number } = {}
	for _, i in sorted(floor) do
		local s = ground[floor[i]]
		if (s == "Grass" or s == "Mud") and not plan.blocked[i] and i // cols > plan.safeRows then
			table.insert(rough, i)
		end
	end
	rng:shuffle(rough)

	-- old garden hedges gone wild: along the edge of a rough-grass tile where it meets a path or the
	-- cobbles, on the grass side, a tile long (the paths stay open; the sinkhole edge stays in view)
	local worn = { Path = true, Yard = true }
	local hedges = 0
	for _, i in rough do
		local gx, gz = i % cols, i // cols
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			local nx, nz = gx + d[1], gz + d[2]
			local n = if nx >= 0 and nx < cols then floor[nz * cols + nx] else nil
			if n and worn[ground[n]] and hedges < cfg.HedgeCap and rng:chance(cfg.GardenHedge) then
				local inset = tile / 2 - cfg.HedgeIn
				local x = -half + (gx + 0.5) * tile + d[1] * inset
				local z = (gz + 0.5) * tile + d[2] * inset
				local yaw = (if d[1] ~= 0 then 90 else 0) + (if rng:chance(0.5) then 180 else 0)
				if lineClear(x, z, yaw, tile) then
					hedges += 1
					table.insert(
						spots,
						{ x = x, z = z, yaw = yaw, piece = "Hedge", length = tile, scale = 1 }
					)
				end
			end
		end
	end

	-- bramble thickets on the rough grass, then saplings come up through it
	local thickets = 0
	for _, i in rough do
		if thickets < cfg.ThicketCap and rng:chance(cfg.Thickets) then
			local x = -half + (i % cols + 0.5) * tile + rng:range(-1.5, 1.5)
			local z = (i // cols + 0.5) * tile + rng:range(-1.5, 1.5)
			if clear(x, z, 4.5, false) then
				thickets += 1
				table.insert(spots, {
					x = x,
					z = z,
					yaw = rng:range(0, 360),
					piece = "Thicket",
					length = 0,
					scale = rng:range(0.9, 1.1),
				})
			end
		end
	end
	local saplings = 0
	for _, i in rough do
		if saplings < cfg.SaplingCap and rng:chance(cfg.Saplings) then
			for _ = 1, rng:int(1, 3) do
				local x = -half + (i % cols + 0.5) * tile + rng:range(-5, 5)
				local z = (i // cols + 0.5) * tile + rng:range(-5, 5)
				if saplings < cfg.SaplingCap and clear(x, z, 0.5, false) then
					saplings += 1
					table.insert(spots, {
						x = x,
						z = z,
						yaw = rng:range(0, 360),
						piece = if rng:chance(0.6) then "SaplingA" else "SaplingB",
						length = 0,
						scale = rng:range(0.75, 1.3),
					})
				end
			end
		end
	end
	return spots
end

-- The stalking grounds -----------------------------------------------------------------------------------

-- the dead trees that stand out on the grounds (each has a trunk sight box in Config/VillageKit)
local GROUND_TREES = { "Snag", "BirchDead", "PoplarDead", "OakDeadB" }
-- pieces drawn as a line along their own X: half their length (their reach is measured along it)
local LINES: { [string]: number } = { FieldWall = 9.2, FenceDown = 7.6 }

type Element = { piece: string, x: number, z: number, yaw: number, scale: number, reach: number }

local function tree(rng: Rng.Rng, x: number, z: number): Element
	return {
		piece = GROUND_TREES[rng:int(1, #GROUND_TREES)],
		x = x,
		z = z,
		yaw = rng:range(0, 360),
		scale = rng:range(0.8, 1.1),
		reach = 1.5,
	}
end

local function element(name: string, x: number, z: number, yaw: number, scale: number, reach: number): Element
	return { piece = name, x = x, z = z, yaw = yaw, scale = scale, reach = reach }
end

-- Each cluster's pieces, in its own frame (X along, Z across, yaw in degrees), the first one its heart.
local CLUSTERS: { [string]: (Rng.Rng) -> { Element } } = {
	-- three to five dead trees over a bramble thicket, brash heaps at their feet
	Copse = function(rng)
		local list = {
			element(
				"Bramble",
				rng:range(-1.5, 1.5),
				rng:range(-1.5, 1.5),
				rng:range(0, 360),
				rng:range(0.7, 0.9),
				4
			),
		}
		local n = rng:int(3, 5)
		local a0 = rng:range(0, 2 * math.pi)
		for k = 1, n do
			local a = a0 + 2 * math.pi * k / n + rng:range(-0.4, 0.4)
			local r = rng:range(4.5, 7.5)
			table.insert(list, tree(rng, math.cos(a) * r, math.sin(a) * r))
		end
		for _ = 1, rng:int(1, 2) do
			local a = rng:range(0, 2 * math.pi)
			table.insert(
				list,
				element("Brash", math.cos(a) * 6.5, math.sin(a) * 6.5, rng:range(0, 360), 1, 2.4)
			)
		end
		return list
	end,
	-- a range of outbuildings: a privy and an open field shelter side by side, the woodpile in front
	Range = function(rng)
		return {
			element("FieldShelter", 2.5, 0.5, rng:range(-5, 5), 1, 5.6),
			element("Privy", -6, 0.3, rng:range(-8, 8), 1, 3.2),
			element("Woodpile", 2.8, -5.2, rng:range(-6, 6), 1, 4.2),
			element("Brash", -6, 5, rng:range(0, 360), 1, 2.4),
		}
	end,
	-- a cottage gone but for its chimney gable, bramble in its floor, a snag by it
	Ruin = function(rng)
		return {
			element("ChimneyGable", 0, 0, rng:range(-10, 10), 1, 5),
			element("Bramble", 1.5, 5.5, rng:range(0, 360), 0.8, 4),
			element("Brash", -3.5, 6.5, rng:range(0, 360), 1, 2.4),
			tree(rng, -7, -2.5),
		}
	end,
	-- the village well, a cart broken down by it and a woodpile
	WellYard = function(rng)
		return {
			element("Well", 0, 0, rng:range(0, 360), 1, 3.4),
			element("Cart", 7.5, 3, rng:range(15, 45), 1, 6),
			element("Woodpile", -7, 0.5, 90 + rng:range(-8, 8), 1, 4.2),
			element("Brash", 0, -6, rng:range(0, 360), 1, 2.4),
		}
	end,
	-- a field wall come down in the middle, bramble along it, brash in the breach, a tree at its end
	WallRun = function(rng)
		return {
			element("FieldWall", 0, 0, rng:range(-4, 4), 1, 1.8),
			element("Bramble", -6, 4, rng:range(0, 360), rng:range(0.7, 0.85), 4),
			element("Bramble", 6, -4, rng:range(0, 360), rng:range(0.7, 0.85), 4),
			element("Brash", 0.8, 2.8, rng:range(0, 360), 1, 2.4),
			tree(rng, 10.5, 2.5),
		}
	end,
	-- a post-and-rail fence gone over, with bramble and brash along it and a dead birch
	FenceRun = function(rng)
		return {
			element("FenceDown", 0, 0, rng:range(-6, 6), 1, 1.2),
			element("Bramble", 3.5, -4.5, rng:range(0, 360), rng:range(0.7, 0.85), 4),
			element("Brash", -2.5, 2.8, rng:range(0, 360), 1, 2.4),
			tree(rng, -8.5, -2.5),
		}
	end,
}

-- Where the lamps' light falls: working ceiling lamps (BuildingGen) and the yard's gas lamps.
local function lamps(plan: Plan): { { number } }
	local out = {}
	for _, building in plan.buildings do
		for _, lamp in building.plan.lamps do
			if lamp.works and lamp.kind == "Ceiling" then
				local x, z = toStation(building, lamp.x, lamp.z)
				table.insert(out, { x, z, Tuning.Stalk.LampPool })
			end
		end
	end
	if plan.props then
		for _, prop in plan.props do
			if prop.kind == "YardLamp" then
				table.insert(out, { prop.x, prop.z, Tuning.StationRemake.Grounds.YardLamp })
			end
		end
	end
	return out
end

local function lit(lights: { { number } }, x: number, z: number, margin: number): boolean
	for _, l in lights do
		local dx, dz = l[1] - x, l[2] - z
		if dx * dx + dz * dz < (l[3] + margin) ^ 2 then
			return true
		end
	end
	return false
end

-- The corners of every building, a step out: a Stalker waits at a wall's corner as it does at a thicket's.
local function corners(plan: Plan): { { number } }
	local out = {}
	for _, building in plan.buildings do
		local hx, hz = building.plan.outerX + 1.5, building.plan.outerZ + 1.5
		for _, c in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
			local x, z = toStation(building, c[1] * hx, c[2] * hz)
			table.insert(out, { x, z })
		end
	end
	return out
end

-- The middle of every tile of the players' routes past the forecourt (worn paths and cobbles), station-local.
local function walkable(plan: Plan, ground: { [number]: Ground }): { { number } }
	local floor = cells(plan)
	local out = {}
	for _, i in sorted(floor) do
		local s = ground[floor[i]]
		if i // plan.cols > plan.safeRows and not plan.blocked[i] and (s == "Path" or s == "Yard") then
			table.insert(
				out,
				{ -plan.length / 2 + (i % plan.cols + 0.5) * plan.tile, (i // plan.cols + 0.5) * plan.tile }
			)
		end
	end
	return out
end

local function sector(dx: number, dz: number, sectors: number): number
	local a = math.atan2(dx, dz) + math.pi
	return math.min(sectors - 1, math.floor(a / (2 * math.pi) * sectors))
end

--[[
	How well the cover serves the stalk: for each route tile, in how many of Grounds.Sectors directions some
	cover (a piece with a sight box, or a building's corner) stands in the Stalker's band out of the lamp pools. Returns the tiles
	counted, the mean directions per tile, and the share of tiles with cover in at least `atLeast`.
]]
function VillageGround.coverage(
	plan: Plan,
	ground: { [number]: Ground },
	spots: { CoverSpot },
	atLeast: number
): (number, number, number)
	local sectors = Tuning.StationRemake.Grounds.Sectors
	local near = Tuning.Stalk.BandNear * Tuning.Stalk.ReferenceRadius
	local far = Tuning.Stalk.BandFar * Tuning.Stalk.ReferenceRadius
	local lights = lamps(plan)
	local points: { { number } } = {}
	for _, s in spots do
		local def = Kit.Pieces[s.piece]
		if def and def.cover and not lit(lights, s.x, s.z, 1) then
			table.insert(points, { s.x, s.z })
		end
	end
	for _, c in corners(plan) do
		if not lit(lights, c[1], c[2], 1) then
			table.insert(points, c)
		end
	end
	local tiles = walkable(plan, ground)
	local total, enough = 0, 0
	for _, t in tiles do
		local seen = {}
		local n = 0
		for _, q in points do
			local dx, dz = q[1] - t[1], q[2] - t[2]
			local d = math.sqrt(dx * dx + dz * dz)
			if d >= near and d <= far then
				local k = sector(dx, dz, sectors)
				if not seen[k] then
					seen[k] = true
					n += 1
				end
			end
		end
		total += n
		if n >= atLeast then
			enough += 1
		end
	end
	if #tiles == 0 then
		return 0, 0, 0
	end
	return #tiles, total / #tiles, enough / #tiles
end

--[[
	The stalking grounds' pieces (Builders/VillageDress places each with its Lite and its sight boxes), in
	station-local studs, given the overgrowth already grown (VillageGround.cover), which they keep clear of.
]]
function VillageGround.grounds(
	plan: Plan,
	ground: { [number]: Ground },
	cover: { CoverSpot },
	breathe: (() -> ())?
): { CoverSpot }
	local cfg = Tuning.StationRemake
	local G = cfg.Grounds
	local rng = Rng.new(Rng.derive(plan.seed, "villageGrounds", plan.archetype))
	local floor = cells(plan)
	local cols, tile, half = plan.cols, plan.tile, plan.length / 2
	local near = Tuning.Stalk.BandNear * Tuning.Stalk.ReferenceRadius
	local far = Tuning.Stalk.BandFar * Tuning.Stalk.ReferenceRadius
	local lights = lamps(plan)

	local keep: { { number } } = {}
	for _, c in plan.containers do
		table.insert(keep, { c.x, c.z })
	end
	if plan.loose then
		for _, l in plan.loose do
			table.insert(keep, { l.x, l.z })
		end
	end
	for _, d in doorSpots(plan) do
		table.insert(keep, d)
	end
	for _, d in stairSpots(plan) do
		table.insert(keep, d)
	end
	local others: { { number } } = {} -- x, z, radius
	local edges: { { number } } = {}
	if plan.props then
		for _, prop in plan.props do
			if prop.kind == "EdgeMark" then
				table.insert(edges, { prop.x, prop.z })
			elseif not FENCES[prop.kind] then
				table.insert(others, { prop.x, prop.z, if TREES[prop.kind] then 2.5 else cfg.PropClear })
			end
		end
	end
	-- the overgrowth already there, as points (a hedge sampled along its length)
	for _, s in cover do
		if s.piece == "Hedge" then
			local ax, az = math.cos(math.rad(s.yaw)), -math.sin(math.rad(s.yaw))
			for k = -3, 3 do
				local t = s.length / 2 * k / 3
				table.insert(others, { s.x + ax * t, s.z + az * t, 2 })
			end
		else
			table.insert(others, { s.x, s.z, if s.piece == "Thicket" then 4.5 else 0.6 })
		end
	end
	local placed: { { number } } = {} -- the grounds' own pieces so far: x, z, reach

	local function rough(x: number, z: number): boolean
		local gx, gz = cellOf(plan, x, z)
		if gx < 0 or gx >= cols or gz <= plan.safeRows or gz >= plan.rows then
			return false
		end
		local i = gz * cols + gx
		local slab = floor[i]
		local s = if slab then ground[slab] else nil
		return (s == "Grass" or s == "Mud" or s == "Yard") and not plan.blocked[i]
	end
	-- (a cluster's own pieces are laid out apart in CLUSTERS, so they are not measured against each other)
	local function clearAt(x: number, z: number, reach: number): boolean
		if not rough(x, z) then
			return false
		end
		for _, b in plan.buildings do -- a step clear of every wall, so nothing stands against a house front
			local dx = math.max(0, math.abs(x - b.x) - b.plan.outerX)
			local dz = math.max(0, math.abs(z - b.z) - b.plan.outerZ)
			if dx * dx + dz * dz < (reach + G.WallClear) ^ 2 then
				return false
			end
		end
		for _, k in keep do
			local dx, dz = k[1] - x, k[2] - z
			if dx * dx + dz * dz < (cfg.CoverClear + reach) ^ 2 then
				return false
			end
		end
		for _, e in edges do
			local dx, dz = e[1] - x, e[2] - z
			if dx * dx + dz * dz < (G.EdgeClear * 0.6 + reach) ^ 2 then
				return false
			end
		end
		for _, o in others do
			local dx, dz = o[1] - x, o[2] - z
			if dx * dx + dz * dz < (o[3] + reach) ^ 2 then
				return false
			end
		end
		for _, o in placed do
			local dx, dz = o[1] - x, o[2] - z
			if dx * dx + dz * dz < (o[3] + reach + G.Clear) ^ 2 then
				return false
			end
		end
		return true
	end
	-- a cluster's pieces in the station's frame, or nil if its heart (or all but one piece) cannot stand
	local function build(kind: string, cx: number, cz: number, yaw: number, seed: number): { CoverSpot }?
		local r = Rng.new(seed)
		local c, s = math.cos(math.rad(yaw)), math.sin(math.rad(yaw))
		local own: { { number } } = {}
		local out: { CoverSpot } = {}
		for k, e in CLUSTERS[kind](r) do
			local x, z = cx + e.x * c + e.z * s, cz - e.x * s + e.z * c
			local py = (yaw + e.yaw) % 360
			local samples = { { x, z } }
			local line = LINES[e.piece]
			if line then
				local ax, az = math.cos(math.rad(py)), -math.sin(math.rad(py))
				samples = {}
				for step = -4, 4 do
					local t = line * step / 4
					table.insert(samples, { x + ax * t, z + az * t })
				end
			end
			local ok = true
			for _, q in samples do
				if not clearAt(q[1], q[2], e.reach) then
					ok = false
					break
				end
			end
			if ok then
				for _, q in samples do
					table.insert(own, { q[1], q[2], e.reach })
				end
				table.insert(out, { x = x, z = z, yaw = py, piece = e.piece, length = 0, scale = e.scale })
			elseif k == 1 then
				return nil
			end
		end
		if #out < 2 then
			return nil
		end
		for _, q in own do
			table.insert(placed, q)
		end
		return out
	end

	-- the candidates: every rough-grass tile past the forecourt, out of the lamps and back from the edge,
	-- its middle jittered once, with the (tile, direction) pairs a cluster there puts cover in the band for
	local tiles = walkable(plan, ground)
	local candidates = {}
	for _, i in sorted(floor) do
		if breathe then
			breathe()
		end
		local x = -half + (i % cols + 0.5) * tile + rng:range(-2, 2)
		local z = (i // cols + 0.5) * tile + rng:range(-2, 2)
		local edgeOk = true
		for _, e in edges do
			if (e[1] - x) ^ 2 + (e[2] - z) ^ 2 < G.EdgeClear ^ 2 then
				edgeOk = false
				break
			end
		end
		if edgeOk and rough(x, z) and not lit(lights, x, z, 2) then
			local keys = {}
			for t, p in tiles do
				local dx, dz = x - p[1], z - p[2]
				local d = math.sqrt(dx * dx + dz * dz)
				if d >= near - 1 and d <= far + 1 then
					table.insert(keys, (t - 1) * G.Sectors + sector(dx, dz, G.Sectors))
				end
			end
			table.insert(candidates, { i = i, x = x, z = z, keys = keys })
		end
	end
	-- the overgrowth already there counts, and so do the buildings' corners
	local covered: { [number]: boolean } = {}
	local already: { { number } } = corners(plan)
	for _, s in cover do
		local def = Kit.Pieces[s.piece]
		if def and def.cover then
			table.insert(already, { s.x, s.z })
		end
	end
	for _, q in already do
		if breathe then
			breathe()
		end
		if not lit(lights, q[1], q[2], 1) then
			for t, p in tiles do
				local dx, dz = q[1] - p[1], q[2] - p[2]
				local d = math.sqrt(dx * dx + dz * dz)
				if d >= near and d <= far then
					covered[(t - 1) * G.Sectors + sector(dx, dz, G.Sectors)] = true
				end
			end
		end
	end

	local kinds = table.clone(G.Kinds)
	rng:shuffle(kinds)
	local spots: { CoverSpot } = {}
	local centres: { { number } } = {}
	local function place(pick: number, kind: string, needGain: boolean)
		-- the most new cover first; with none left to add, the furthest from the clusters already placed
		local ranked = {}
		for _, cand in candidates do
			if breathe then
				breathe()
			end
			local gain = 0
			for _, key in cand.keys do
				if not covered[key] then
					gain += 1
				end
			end
			local spread = math.huge
			for _, c in centres do
				spread = math.min(spread, (c[1] - cand.x) ^ 2 + (c[2] - cand.z) ^ 2)
			end
			if not needGain or gain > 0 then
				table.insert(ranked, { cand = cand, gain = gain, spread = spread })
			end
		end
		table.sort(ranked, function(a, b)
			if a.gain ~= b.gain then
				return a.gain > b.gain
			elseif a.spread ~= b.spread then
				return a.spread > b.spread
			end
			return a.cand.i < b.cand.i
		end)
		for _, r in ranked do
			if breathe then
				breathe()
			end
			local cand = r.cand
			local seed = Rng.derive(plan.seed, "villageCluster", plan.archetype, pick, cand.i)
			local yaw0 = Rng.new(seed):range(0, 360)
			local list = nil
			for turn = 0, 3 do
				list = build(kind, cand.x, cand.z, yaw0 + 90 * turn, seed)
				if list then
					break
				end
			end
			if list then
				for _, s in list do
					table.insert(spots, s)
				end
				for _, key in cand.keys do
					covered[key] = true
				end
				table.insert(centres, { cand.x, cand.z })
				break
			end
		end
	end
	for pick, kind in kinds do
		place(pick, kind, false)
	end
	-- a packed town plan leaves little open ground: copses more, one at a time, only while the yard's
	-- route tiles with cover stay under the floor, and only where one adds cover still missing
	if (plan :: any).full then
		local coverFloor = G.CoverFloor or 0
		for extra = 1, G.ExtraCopses or 0 do
			local all = table.clone(cover)
			for _, sp in spots do
				table.insert(all, sp)
			end
			local _, _, share = VillageGround.coverage(plan, ground, all, 1)
			if share >= coverFloor then
				break
			end
			place(#kinds + extra, "Copse", true)
		end
	end
	return spots
end

return VillageGround

--!strict
--[[
	Procedural station layouts. Pure: the same archetype, seed and loot multiplier
	always produce the same plan, on the server, the client and in tests.

	The station is a grid of 12-stud tiles. x runs along the track (0 is the
	station centre), z runs away from the platform edge (0 is the edge).

	Each archetype's layout (Config/Stations) carves routes first, so buildings line a street,
	a square, a yard or a goods yard's sidings. Loot is laid out by depth: coal near the
	platform, scrap and stores toward the back, the best at the very back; the middle is cover
	(tall solid things stood in a rhythm, never two tiles apart) and route. The very back
	keeps a clear spot for the payroll crate.

	Collapse works on slabs: the safe strip is one slab that never falls, each
	building stands on one foundation slab that falls as a unit, and every other
	tile is its own slab. Props, containers and pickups are attached to the slab
	under them, so they fall with it.
]]

local Shared = script.Parent.Parent
local Buildings = require(Shared.Config.Buildings)
local Loot = require(Shared.Config.Loot)
local StationPlans = require(Shared.Config.StationPlans)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local Rng = require(Shared.Util.Rng)
local BuildingGen = require(script.Parent.BuildingGen)
local Woven = require(script.Parent.Woven)

export type Slab = {
	id: number,
	gx: number,
	gz: number,
	w: number,
	d: number,
	x: number,
	z: number,
	sizeX: number,
	sizeZ: number,
	kind: "Safe" | "Floor" | "Foundation",
	zone: string,
	structure: number?,
	building: number?,
}

-- An enterable building: its foundation slab and its own plan (Logic/BuildingGen), whose
-- building-local coordinates sit at station-local (x, z).
export type Building = {
	id: number,
	kind: string,
	slab: number,
	gx: number,
	gz: number,
	w: number,
	d: number,
	x: number,
	z: number,
	zone: string,
	plan: BuildingGen.Plan,
	rot: number, -- degrees (0, 90, 180, 270): the plan's front (its -z wall) turned to face this way
}

export type Sleeper = { x: number, y: number, z: number, rot: number, kind: string, building: number }

export type Structure = {
	id: number,
	kind: string,
	slab: number,
	gx: number,
	gz: number,
	w: number,
	d: number,
	x: number,
	z: number,
	rot: number,
	-- the town plan's full build: the tiles of yard or garden behind a closed house (its back, away from rot)
	plot: number?,
}

export type Container = {
	id: number,
	kind: string, -- the loot table (Config/Loot)
	look: string?, -- the furniture it is, inside a building (Config/Buildings)
	building: number?,
	zone: string,
	slab: number,
	x: number,
	z: number,
	rot: number,
	y: number?, -- floor height inside a building with an upper floor; nil on the ground
}
export type Loose = { id: number, item: string, slab: number, x: number, z: number }
-- size: a prop that spans a length (a fence along its tile, the platform canopy) is told how long.
-- variant: a planted tree's species and form (Config/StationPlans variant, Builders/TreeVariety)
export type Prop = {
	kind: string,
	slab: number,
	x: number,
	z: number,
	rot: number,
	size: number?,
	variant: number?,
	drop: number?, -- studs sunk below the ground at its spot (a tree on a bank, its roots in the slope)
}

-- The ground's steps in station-local studs (Logic/LayoutGen.groundAt): a bank slopes from z0 to z1; a
-- wall stands at z0 with the ground behind it `rise` higher, and each of its flights of stairs ({x0, x1})
-- fills the tile in front.
export type Step = { kind: string, z0: number, z1: number, rise: number, flights: { { number } }? }
export type Ground = { steps: { Step }, tile: number, treads: number }

-- Which parts of the station remake to lay out (Tuning.StationRemake.Parts names); nil reads Tuning.
export type Remake = { Ground: boolean?, Facing: boolean?, Plan: boolean?, Full: boolean? }

export type Plan = {
	archetype: string,
	base: string?, -- a woven twin (Config/Woven): the stop it is a twin of
	-- the main street's tiles, keyed gz * cols + gx: where an Ember Watcher teleport must never land
	-- (the woven twins' "only path" rule, for the Watcher's teleport update)
	noTeleport: { [number]: boolean }?,
	-- a woven twin's garden walls along its streets (each on the +z or +x edge of tile gx, gz), and the
	-- walled yards nobody needs to reach (keyed like blocked): Hollows never spawn in them
	yardWalls: { { gx: number, gz: number, axis: "X" | "Z" } }?,
	sealed: { [number]: boolean }?,
	seed: number,
	length: number,
	depth: number,
	tile: number,
	cols: number,
	rows: number,
	safeRows: number,
	slabs: { Slab },
	structures: { Structure },
	buildings: { Building },
	containers: { Container },
	loose: { Loose },
	props: { Prop },
	sleepers: { Sleeper },
	spawnLanes: { number },
	-- tiles nobody walks through (structures and barriers), keyed gz * cols + gx; enterable
	-- buildings are not in it (their doors let you through)
	blocked: { [number]: boolean },
	-- the clear spot at the very back kept for the payroll crate (nil at the
	-- Emergency Village)
	payroll: { x: number, z: number, slab: number }?,
	-- the station remake's ground (nil: flat, as before); lanes are the route tiles, cobbled
	ground: Ground?,
	lanes: { [number]: boolean }?,
	-- walls between tiles (keyed like blocked): wallsZ[k], none between tile k and the one at +z; wallsX[k],
	-- none between tile k and the one at +x
	wallsZ: { [number]: boolean }?,
	wallsX: { [number]: boolean }?,
	-- the town plan the stop was laid out by (Config/StationPlans theme; nil: the layout's own)
	town: string?,
	-- the town plan's full build (Tuning.StationRemake.Parts Full): back plots, back land, landmarks
	full: boolean?,
}

local CONTAINER_ORDER = { "Crate", "Locker", "CoalBin", "ToolChest", "Vault" }
local LANDMARK = 1000 -- occupancy ids at and above this are enterable buildings
local BARRIER = -1 -- the occupancy of a tile closed off (none today; the boundary fence reads it)
local EDGE_CLEAR = 2.2 -- a barrier stops this far in from the station's side, clear of its fence
local COAL_NEIGHBOURS = { CoalHeap = true, Hopper = true, CoalTower = true }
local TOOL_NEIGHBOURS = { Workshop = true, Shed = true, SignalBox = true, Headframe = true }
local NO_ROTATE = { TunnelMouth = true, Concourse = true }
local DIRECTIONS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local LayoutGen = {}

-- `village`: the depth of the village band at the far edge (0 or nil: none); the other zones
-- share out what is left.
function LayoutGen.zoneFor(z: number, depth: number, safe: number, village: number?): string
	local core = depth - (village or 0)
	if z < safe then
		return "Safe"
	elseif z >= core then
		return "Village"
	elseif z < 0.4 * core then
		return "Near"
	elseif z < 0.75 * core then
		return "Mid"
	end
	return "Far"
end

function LayoutGen.generate(archetypeId: string, seed: number, lootMul: number, remake: Remake?): Plan
	local arch = Stations.List[archetypeId]
	assert(arch, `unknown archetype {archetypeId}`)
	local remakeCfg = Tuning.StationRemake
	-- a woven twin (Config/Woven) takes its base's switches and turns the twin's own parts on
	local function remakePart(part: string): boolean
		return Woven.part(archetypeId, part, remake :: any)
	end
	local twin = Stations.isTwin(archetypeId)
	local terrain = if remakePart("Ground") then arch.terrain else nil
	local facing = remakePart("Facing")
	local G = remakeCfg.Ground
	-- the town plan (Config/StationPlans): it lays streets and lots on the remade ground, so it needs both
	local town: StationPlans.Plan? = if terrain
			and facing
			and remakePart("Plan")
		then StationPlans.List[archetypeId]
		else nil
	-- the full build over the town plan (Config/StationPlans full): back plots, back land and landmarks
	local full: StationPlans.Full? = if town
			and remakePart("Full")
			and not Tuning.StationRemake.FullSkip[archetypeId]
		then town.full
		else nil

	local tile = Tuning.World.TileSize
	local safe = Tuning.World.SafeStrip
	local cols = arch.length // tile
	local rows = arch.depth // tile
	local safeRows = math.ceil(safe / tile)
	local rng = Rng.new(Rng.derive(seed, "layout", archetypeId))

	local function tileX(gx: number): number
		return -arch.length / 2 + (gx + 0.5) * tile
	end
	local function tileZ(gz: number): number
		return (gz + 0.5) * tile
	end
	local village = arch.village
	local villageRows = if village then village.rows else 0
	local coreRows = rows - villageRows -- the rows before the village
	local function zoneOf(gz: number): string
		return LayoutGen.zoneFor(tileZ(gz), arch.depth, safe, villageRows * tile)
	end
	-- the edge tiles belong to the boundary and its hazard rail: nothing is put down there
	local function onEdge(gx: number, gz: number): boolean
		return gx == 0 or gx == cols - 1 or gz == rows - 1
	end
	local function index(gx: number, gz: number): number
		return gz * cols + gx + 1
	end

	-- The ground's steps (Config/Stations terrain): the rows a bank slopes over, and the walls with their stairs
	local bankRow: { [number]: boolean } = {}
	local walls: { { row: number, fixed: number?, given: { number }?, flights: { number } } } = {}
	if terrain then
		for _, step in terrain.steps do
			if step.kind == "Bank" then
				for gz = step.row, step.row + (step.rows or 1) - 1 do
					bankRow[gz] = true
				end
			else
				local given = town and town.flights and town.flights[step.row]
				table.insert(walls, {
					row = step.row,
					fixed = if given then nil else step.stairs,
					given = given,
					flights = {},
				})
			end
		end
	end
	-- Whether rows gz .. gz + d - 1 can carry a building: one level, off the banks and the row at a bank's
	-- foot (a door there would swing out over the slope), and off the rows either side of a wall (a door
	-- there would open over the drop, or into the wall)
	local function level(gz: number, d: number): boolean
		for z = gz, gz + d do
			if bankRow[z] then
				return false
			end
		end
		for _, wall in walls do
			if wall.row >= gz and wall.row - 1 <= gz + d - 1 then
				return false
			end
		end
		return true
	end
	-- The stairs' tile and the landing above it (kept open: a route)
	local function stairsAt(gx: number, gz: number): boolean
		for _, wall in walls do
			if table.find(wall.flights, gx) and (gz == wall.row - 1 or gz == wall.row) then
				return true
			end
		end
		return false
	end
	-- Whether a wall, or a flight's cheek, stands between tile (gx, gz) and its neighbour (nx, nz): a wall is
	-- crossed only up its stairs, and a flight is entered from below and left at the top
	local function walled(gx: number, gz: number, nx: number, nz: number): boolean
		for _, wall in walls do
			if
				gx == nx
				and math.min(gz, nz) == wall.row - 1
				and math.max(gz, nz) == wall.row
				and not table.find(wall.flights, gx)
			then
				return true
			end
			if
				gz == nz
				and gz == wall.row - 1
				and (table.find(wall.flights, gx) or table.find(wall.flights, nx))
			then
				return true
			end
		end
		return false
	end

	-- 0 = walkable, otherwise the id of the structure standing there.
	local occupancy: { number } = table.create(cols * rows, 0)
	local structureKind: { [number]: string } = {}

	local function canPlace(gx: number, gz: number, w: number, d: number): boolean
		if gx < 0 or gz < safeRows or gx + w > cols or gz + d > rows then
			return false
		end
		if terrain and not level(gz, d) then
			return false
		end
		-- a woven twin keeps its buildings off the edge ring (its yard walls shut the ring off)
		if twin and (gx < 2 or gx + w > cols - 2 or gz + d > rows - 2) then
			return false
		end
		-- One tile of margin keeps a walkable lane around every building.
		for x = gx - 1, gx + w do
			for z = gz - 1, gz + d do
				if x >= 0 and x < cols and z >= 0 and z < rows and occupancy[index(x, z)] ~= 0 then
					return false
				end
			end
		end
		return true
	end

	local function fill(gx: number, gz: number, w: number, d: number, value: number)
		for x = gx, gx + w - 1 do
			for z = gz, gz + d - 1 do
				occupancy[index(x, z)] = value
			end
		end
	end

	-- Every walkable tile must be reachable from the platform.
	local function connected(): boolean
		local walkable = 0
		for i = 1, cols * rows do
			if occupancy[i] == 0 then
				walkable += 1
			end
		end
		local seen: { [number]: boolean } = {}
		local queue: { { number } } = {}
		for gx = 0, cols - 1 do
			local i = index(gx, 0)
			if occupancy[i] == 0 then
				seen[i] = true
				table.insert(queue, { gx, 0 })
			end
		end
		local head = 1
		while head <= #queue do
			local cell = queue[head]
			head += 1
			for _, dir in DIRECTIONS do
				local nx, nz = cell[1] + dir[1], cell[2] + dir[2]
				if
					nx >= 0
					and nx < cols
					and nz >= 0
					and nz < rows
					and not walled(cell[1], cell[2], nx, nz)
				then
					local i = index(nx, nz)
					if occupancy[i] == 0 and not seen[i] then
						seen[i] = true
						table.insert(queue, { nx, nz })
					end
				end
			end
		end
		return #queue == walkable
	end

	-- Routes -----------------------------------------------------------------------------
	--[[
		The layout style carves the routes before anything is placed: a street, a square or a
		yard, or the sidings of a goods yard. Route tiles stay open, and buildings and
		structures prefer lots that front them (route holds each tile's frontage weight).
	]]
	local layout = arch.layout
	local route: { [number]: number } = {}
	local function reserve(gx: number, gz: number, weight: number)
		if gx >= 0 and gx < cols and gz >= safeRows and gz < rows then
			local i = index(gx, gz)
			route[i] = math.max(route[i] or 0, weight)
		end
	end
	-- A lane `width` tiles wide from row gz0 to gz1 that steps sideways now and then.
	local function lane(gx: number, gz0: number, gz1: number, width: number): number
		for gz = gz0, gz1 do
			for k = 0, width - 1 do
				reserve(gx + k, gz, 5)
			end
			if gz < gz1 and (gz - gz0) % 3 == 2 then
				local nx = math.clamp(gx + rng:int(-1, 1), 1, cols - 1 - width)
				for x = math.min(gx, nx), math.max(gx, nx) + width - 1 do
					reserve(x, gz, 5)
				end
				gx = nx
			end
		end
		return gx
	end
	local function middleRow(zone: string): number
		local found: { number } = {}
		for gz = safeRows, rows - 2 do
			if zoneOf(gz) == zone then
				table.insert(found, gz)
			end
		end
		return found[(#found + 1) // 2]
	end
	local square: { number }? = nil -- {gx, gz, w, d}
	-- the town plan's frontage style by route tile, and the open ground no building may take
	local routeStyle: { [number]: string } = {}
	local keepOpen: { [number]: boolean } = {}
	local noTeleport: { [number]: boolean } = {} -- the main street's tiles (StationPlans Street main)
	local keptGround: { [number]: boolean } = {} -- the plan's own kept ground (its closed alleys), not its plantings
	local function keepArea(x0: number, z0: number, w: number, d: number)
		for x = x0, x0 + w - 1 do
			for z = z0, z0 + d - 1 do
				if x >= 0 and x < cols and z >= 0 and z < rows then
					keepOpen[index(x, z)] = true
				end
			end
		end
	end
	if town then
		for _, street in town.streets do
			local w = street.w or 1
			local x1 = if street.along == "x" then street.to else street.x + w - 1
			local z1 = if street.along == "z" then street.to else street.z + w - 1
			for x = street.x, x1 do
				for z = street.z, z1 do
					if street.main and x >= 0 and x < cols and z >= 0 and z < rows then
						noTeleport[index(x, z)] = true
					end
					reserve(x, z, 5)
					if street.style and x >= 0 and x < cols and z >= 0 and z < rows then
						routeStyle[index(x, z)] = street.style
					end
				end
			end
		end
		local q = town.square
		if q then
			square = { q[1], q[2], q[3], q[4] }
			local onMain = next(noTeleport) ~= nil -- the main street runs through the square
			for x = q[1], q[1] + q[3] - 1 do
				for z = q[2], q[2] + q[4] - 1 do
					if onMain and x >= 0 and x < cols and z >= 0 and z < rows then
						noTeleport[index(x, z)] = true
					end
					reserve(x, z, 30)
				end
			end
		end
		for _, k in (town.keep or {}) :: { { number } } do
			keepArea(k[1], k[2], k[3], k[4])
			for x = k[1], k[1] + k[3] - 1 do
				for z = k[2], k[2] + k[4] - 1 do
					if x >= 0 and x < cols and z >= 0 and z < rows then
						keptGround[index(x, z)] = true
					end
				end
			end
		end
		-- every planted line, orchard and copse is ground no house is built on
		for _, p in town.planting do
			if p.kind == "Line" and p.x and p.z and p.to then
				if p.along == "x" then
					keepArea(p.x, p.z, p.to - p.x + 1, 1)
				else
					keepArea(p.x, p.z, 1, p.to - p.z + 1)
				end
			elseif (p.kind == "Rows" or p.kind == "Copse") and p.x and p.z and p.w and p.d then
				keepArea(p.x, p.z, p.w, p.d)
			elseif p.kind == "Single" and p.x and p.z then
				keepArea(p.x, p.z, 1, 1)
			end
		end
	elseif layout then
		local width = layout.lane
		if layout.style == "Street" then
			lane(rng:int(cols // 2 - cols // 6, cols // 2 + cols // 6 - width), safeRows, rows - 1, width)
			local cross = middleRow("Mid") + rng:int(-1, 1)
			for gx = 1, cols - 2 do
				reserve(gx, cross, 3)
			end
		elseif layout.style == "Plaza" or layout.style == "Yard" then
			local size = layout.square or { 5, 4 }
			local w, d = size[1], size[2]
			local gx = rng:int(2, cols - 2 - w)
			local gz = if layout.style == "Plaza"
				then math.clamp(middleRow("Mid") - d // 2, safeRows + 2, rows - 2 - d)
				else safeRows + rng:int(1, 2)
			if terrain then
				-- the square on one level, clear of the row before a wall (the lane to the stairs runs there)
				local function fits(at: number): boolean
					if at < safeRows + 2 or at > rows - 2 - d or not level(at, d) then
						return false
					end
					for _, wall in walls do
						if at < wall.row and at + d > wall.row - 2 then
							return false
						end
					end
					return true
				end
				for k = 0, rows do
					local at = if k % 2 == 0 then gz - k // 2 else gz + (k + 1) // 2
					if fits(at) then
						gz = at
						break
					end
				end
			end
			square = { gx, gz, w, d }
			for x = gx, gx + w - 1 do
				for z = gz, gz + d - 1 do
					reserve(x, z, if layout.style == "Plaza" then 30 else 12)
				end
			end
			lane(rng:int(gx, gx + w - width), safeRows, gz - 1, width)
			local wall = walls[1]
			if wall and wall.fixed and gz + d <= wall.row - 2 then
				-- the lane on runs to the row before the wall, along it to the stairs, and on up from the landing
				local stairs, row = wall.fixed :: number, wall.row
				local at = lane(rng:int(gx, gx + w - width), gz + d, row - 2, width)
				for x = math.min(at, stairs), math.max(at + width - 1, stairs) do
					reserve(x, row - 2, 5)
				end
				reserve(stairs, row - 1, 5)
				lane(math.clamp(stairs, 1, cols - 1 - width), row, rows - 1, width)
			else
				lane(rng:int(gx, gx + w - width), gz + d, rows - 1, width)
			end
		else
			lane(rng:int(3, cols - 3 - width), safeRows, rows - 1, width)
		end
	end

	--[[
		A wall with a flight of its own (Config/Stations terrain `stairs`) has that one. Any other gets one where
		the stop's main lane crosses it (a column the lane holds on both sides, the nearest the middle; with no
		lane, the middle) and one toward each side (Ground.SideFlights of the width in), so no corner is far
		from a way up. Every flight, its landing and the tile below it stay open.
	]]
	for _, wall in walls do
		if wall.fixed then
			table.insert(wall.flights, wall.fixed)
		elseif wall.given then
			for _, gx in wall.given do
				table.insert(wall.flights, gx)
			end
		else
			local best, bestGap = cols // 2, math.huge
			for gx = 1, cols - 2 do
				local crossing = route[index(gx, wall.row - 1)] ~= nil and route[index(gx, wall.row)] ~= nil
				if crossing and math.abs(gx - cols // 2) < bestGap then
					best, bestGap = gx, math.abs(gx - cols // 2)
				end
			end
			table.insert(wall.flights, best)
			for _, at in { G.SideFlights, 1 - G.SideFlights } do
				local gx = math.clamp(math.floor(cols * at + 0.5), 2, cols - 3)
				local apart = true
				for _, other in wall.flights do
					if math.abs(other - gx) < G.FlightGap then
						apart = false
					end
				end
				if apart then
					table.insert(wall.flights, gx)
				end
			end
		end
		for _, stairs in wall.flights do
			reserve(stairs, wall.row - 2, 5)
			reserve(stairs, wall.row - 1, 5)
			reserve(stairs, wall.row, 5)
		end
	end

	-- the village's own street, across its middle, so its cottages front a lane
	if village and villageRows >= 3 and not town then
		local row = coreRows + villageRows // 2
		for gx = 1, cols - 2 do
			reserve(gx, row, 3)
		end
	end

	-- The very back stays clear for the payroll crate: the middle tiles of the last row inside
	-- the edge. Nothing is built, dropped or stood there.
	local keepClear: { [number]: boolean } = {}
	local payrollCell: { number }? = nil
	if not arch.emergency then
		local mid = cols // 2
		payrollCell = { mid, rows - 2 }
		for gx = mid - Stations.Payroll.HalfTiles, mid + Stations.Payroll.HalfTiles do
			keepClear[index(gx, rows - 2)] = true
		end
	end

	-- Lots: every free footprint in the rows `rowOk` allows, weighted by the route it fronts.
	local function lots(w: number, d: number, rowOk: (number) -> boolean): { Rng.Weighted<{ number }> }
		local out: { Rng.Weighted<{ number }> } = {}
		for gz = safeRows, rows - d do
			if rowOk(gz) then
				for gx = 0, cols - w do
					if canPlace(gx, gz, w, d) then
						local free, front = true, 0
						for x = gx - 1, gx + w do
							for z = gz - 1, gz + d do
								local inside = x >= gx and x < gx + w and z >= gz and z < gz + d
								if x >= 0 and x < cols and z >= 0 and z < rows then
									local weight = route[index(x, z)]
									if inside and (weight or keepClear[index(x, z)]) then
										free = false
									elseif weight then
										front = math.max(front, weight)
									end
								end
							end
						end
						if free then
							table.insert(out, { weight = 1 + front, value = { gx, gz } })
						end
					end
				end
			end
		end
		return out
	end
	-- Fills a weighted pick from `candidates` with `value`, trying others while the pick would
	-- cut ground off from the platform. Returns the lot, or nil.
	local function settle(
		candidates: { Rng.Weighted<{ number }> },
		w: number,
		d: number,
		value: number
	): { number }?
		for _ = 1, 16 do
			if #candidates == 0 then
				return nil
			end
			local lot = rng:weighted(candidates)
			-- a lot tagged turned (lot[3] == 1) has its footprint the other way round
			local lw, ld = if lot[3] == 1 then d else w, if lot[3] == 1 then w else d
			fill(lot[1], lot[2], lw, ld, value)
			if connected() then
				return lot
			end
			fill(lot[1], lot[2], lw, ld, 0)
			for k, entry in candidates do
				if entry.value == lot then
					table.remove(candidates, k)
					break
				end
			end
		end
		return nil
	end
	local function inZones(zones: { string }, offset: number): (number) -> boolean
		local first = rng:pick(zones)
		return function(gz: number): boolean
			return zoneOf(gz + offset) == first
		end
	end
	local function anyZone(zones: { string }, offset: number): (number) -> boolean
		return function(gz: number): boolean
			return table.find(zones, zoneOf(gz + offset)) ~= nil
		end
	end

	--[[
		Facing (Tuning.StationRemake.Parts Facing): the turn (degrees) that fronts a footprint onto its
		nearest lane, from `allowed`. A front at rot 0 faces -z (the train), 90 faces -x, 180 +z, 270 +x.
		The platform counts as a lane, and the row by the platform always faces the train.
	]]
	local REACH = 6 -- tiles looked out from each side
	local function laneAt(x: number, z: number): boolean
		if x < 0 or x >= cols or z < 0 or z >= rows then
			return false
		end
		return z < safeRows or route[index(x, z)] ~= nil
	end
	local function facingOf(gx: number, gz: number, w: number, d: number, allowed: { number }): number
		if gz <= safeRows + 1 and table.find(allowed, 0) then
			return 0
		end
		local best, bestGap = allowed[1], math.huge
		for _, rot in allowed do
			local gap = math.huge
			for k = 0, REACH - 1 do
				local hit = false
				if rot == 0 or rot == 180 then
					local z = if rot == 0 then gz - 1 - k else gz + d + k
					for x = gx, gx + w - 1 do
						hit = hit or laneAt(x, z)
					end
				else
					local x = if rot == 90 then gx - 1 - k else gx + w + k
					for z = gz, gz + d - 1 do
						hit = hit or laneAt(x, z)
					end
				end
				if hit then
					gap = k
					break
				end
			end
			-- ties go to the train side first
			if gap < bestGap then
				best, bestGap = rot, gap
			end
		end
		return if bestGap == math.huge and table.find(allowed, 0) then 0 else best
	end
	local ALL_TURNS = { 0, 90, 270, 180 }
	local function turnsFor(swapped: boolean, even: boolean): { number }
		if even then
			return ALL_TURNS
		end
		return if swapped then { 90, 270 } else { 0, 180 }
	end

	--[[
		The town plan (Config/StationPlans): its signature pieces stand where it puts them (or the nearest free
		spot within 3 tiles), on one level, on the route if need be (it goes round them). Every lot after them
		fronts a street: its front's row (or column) in front is half a street at least, and the turn it gets
		faces that street. The nearer the train, the likelier, so the stop is built up where the crew arrive.
		A lot carries {gx, gz, turned (1) or 0, rot}.
	]]
	local structures: { Structure } = {}
	local function addStructure(
		kind: string,
		gx: number,
		gz: number,
		w: number,
		d: number,
		rot: number
	): number
		local id = #structures + 1
		structureKind[id] = kind
		table.insert(structures, {
			id = id,
			kind = kind,
			slab = 0,
			gx = gx,
			gz = gz,
			w = w,
			d = d,
			x = tileX(gx) + (w - 1) * tile / 2,
			z = tileZ(gz) + (d - 1) * tile / 2,
			rot = rot,
		})
		return id
	end
	local function oneLevel(gz: number, d: number): boolean
		for z = gz, gz + d - 1 do
			if bankRow[z] then
				return false
			end
		end
		for _, wall in walls do
			if gz < wall.row and gz + d > wall.row then
				return false
			end
		end
		return true
	end
	if town then
		local townPieces: { StationPlans.Piece } = table.clone(town.pieces)
		for _, piece in (if full then full.pieces else {}) :: { StationPlans.Piece } do
			table.insert(townPieces, piece)
		end
		for _, piece in townPieces do
			local placed = false
			for r = 0, 3 do
				for dz = -r, r do
					for dx = -r, r do
						local gx, gz = piece.x + dx, piece.z + dz
						local free = not placed
							and math.max(math.abs(dx), math.abs(dz)) == r
							and gx >= 1
							and gz >= safeRows
							and gx + piece.w <= cols - 1
							and gz + piece.d <= rows - 1
							and oneLevel(gz, piece.d)
						if free then
							for x = gx, gx + piece.w - 1 do
								for z = gz, gz + piece.d - 1 do
									local i = index(x, z)
									if occupancy[i] ~= 0 or keepClear[i] or stairsAt(x, z) then
										free = false
									end
								end
							end
						end
						if free then
							fill(gx, gz, piece.w, piece.d, #structures + 1)
							if connected() then
								addStructure(piece.kind, gx, gz, piece.w, piece.d, piece.rot or 0)
								for x = gx, gx + piece.w - 1 do
									for z = gz, gz + piece.d - 1 do
										route[index(x, z)] = nil
									end
								end
								placed = true
							else
								fill(gx, gz, piece.w, piece.d, 0)
							end
						end
					end
				end
				if placed then
					break
				end
			end
		end
	end
	local function fronts(gx: number, gz: number, w: number, d: number, rot: number): boolean
		local hits, need = 0, 0
		if rot == 0 or rot == 180 then
			local z = if rot == 0 then gz - 1 else gz + d
			for x = gx, gx + w - 1 do
				need += 1
				hits += if laneAt(x, z) then 1 else 0
			end
		else
			local x = if rot == 90 then gx - 1 else gx + w
			for z = gz, gz + d - 1 do
				need += 1
				hits += if laneAt(x, z) then 1 else 0
			end
		end
		return hits * 2 >= need
	end
	local function frontLots(
		w: number,
		d: number,
		home: { number }?,
		accept: ((number, number, number, number, number) -> number)?
	): { Rng.Weighted<{ number }> }
		local out: { Rng.Weighted<{ number }> } = {}
		local function add(entries: { Rng.Weighted<{ number }> }, turned: boolean)
			local lw, ld = if turned then d else w, if turned then w else d
			local turns: { number } = if w == d then ALL_TURNS elseif turned then { 90, 270 } else { 0, 180 }
			for _, entry in entries do
				local gx, gz = entry.value[1], entry.value[2]
				local open = true
				for x = gx, gx + lw - 1 do
					for z = gz, gz + ld - 1 do
						open = open and not keepOpen[index(x, z)]
					end
				end
				for _, rot in turns do
					if open and fronts(gx, gz, lw, ld, rot) then
						local weight = (1 + 6 * (rows - gz) / rows) ^ 2
						if accept then
							weight *= accept(gx, gz, lw, ld, rot)
						end
						if home and math.abs(gx - home[1]) + math.abs(gz - home[2]) <= 1 then
							weight *= 1e6
						end
						if weight > 0 then
							table.insert(
								out,
								{ weight = weight, value = { gx, gz, if turned then 1 else 0, rot } }
							)
						end
					end
				end
			end
		end
		local function always(_: number): boolean
			return true
		end
		add(lots(w, d, always), false)
		if w ~= d then
			add(lots(d, w, always), true)
		end
		return out
	end

	-- Enterable buildings first: they are the biggest, and the stop is built around them --
	local buildings: { Building } = {}
	local landmarks: { Stations.LandmarkRule } = table.clone(arch.landmarks or {})
	if village then
		for _, rule in village.landmarks do
			table.insert(landmarks, rule)
		end
	end
	if town then
		table.sort(landmarks, function(a: Stations.LandmarkRule, b: Stations.LandmarkRule): boolean
			local sa, sb = Buildings.Defs[a.kind].size, Buildings.Defs[b.kind].size
			if sa[1] * sa[2] ~= sb[1] * sb[2] then
				return sa[1] * sa[2] > sb[1] * sb[2]
			elseif a.kind ~= b.kind then
				return a.kind < b.kind
			end
			return (a.decor and 1 or 0) < (b.decor and 1 or 0)
		end)
	end
	for _, rule in landmarks do
		local def = Buildings.Defs[rule.kind]
		local w, d = def.size[1], def.size[2]
		local id = #buildings + 1
		local function both(rowOk: (number) -> boolean): { Rng.Weighted<{ number }> }
			local out = lots(w, d, rowOk)
			if facing and w ~= d then
				-- facing: the footprint may lie either way round (a turned lot carries a 1), except by the
				-- platform, where the row faces the train
				for _, entry in lots(d, w, rowOk) do
					if entry.value[2] > safeRows + 1 then
						table.insert(
							out,
							{ weight = entry.weight, value = { entry.value[1], entry.value[2], 1 } }
						)
					end
				end
			end
			return out
		end
		local lot = if town
			then settle(frontLots(w, d, town.homes and town.homes[rule.kind]), w, d, LANDMARK + id)
			else nil
		lot = lot
			or settle(both(inZones(rule.zones, d // 2)), w, d, LANDMARK + id)
			or settle(both(anyZone(rule.zones, d // 2)), w, d, LANDMARK + id)
		if lot then
			local gx, gz = lot[1], lot[2]
			local rot = 0
			if facing then
				local swapped = lot[3] == 1
				if swapped then
					w, d = d, w
				end
				rot = if lot[4] then lot[4] else facingOf(gx, gz, w, d, turnsFor(swapped, w == d))
			end
			table.insert(buildings, {
				id = id,
				kind = rule.kind,
				slab = 0,
				gx = gx,
				gz = gz,
				w = w,
				d = d,
				x = tileX(gx) + (w - 1) * tile / 2,
				z = tileZ(gz) + (d - 1) * tile / 2,
				zone = zoneOf(gz + d // 2),
				plan = BuildingGen.generate(rule.kind, Rng.derive(seed, "landmark", id)),
				rot = rot,
			})
		end
	end

	-- The sidings run round the buildings: along the emptiest rows near evenly spaced marks.
	local sidings: { number } = {}
	if layout and layout.style == "Sidings" then
		local count = layout.sidings or 2
		for k = 1, count do
			local mark = safeRows + math.floor((coreRows - safeRows) * k / (count + 1)) + rng:int(0, 1)
			local best, bestCost = nil, math.huge
			for gz = math.max(safeRows + 1, mark - 2), math.min(coreRows - 3, mark + 2) do
				local cost = math.abs(gz - mark) * 0.5
				for gx = 1, cols - 2 do
					if occupancy[index(gx, gz)] ~= 0 then
						cost += 1
					end
				end
				-- never along a wall's foot or its top (a track would cross the flights)
				local nearWall = false
				for _, wall in walls do
					nearWall = nearWall or (gz >= wall.row - 2 and gz <= wall.row)
				end
				local apart = not table.find(sidings, gz)
					and not table.find(sidings, gz - 1)
					and not bankRow[gz]
					and not nearWall
				if apart and cost < bestCost then
					best, bestCost = gz, cost
				end
			end
			if best then
				table.insert(sidings, best)
				for gx = 1, cols - 2 do
					reserve(gx, best, 4)
				end
			end
		end
	end

	-- Structures -------------------------------------------------------------------------
	local centred = false
	local planned: { Stations.StructureRule } = if town then {} else arch.structures
	for _, rule in planned do
		local footprint = Stations.Footprints[rule.kind]
		for _ = 1, rule.count do
			local w, d = footprint[1], footprint[2]
			local rot = 0
			local swapped = false
			if w ~= d and not NO_ROTATE[rule.kind] and rng:chance(0.5) then
				w, d = d, w
				rot = 90
				swapped = true
			end
			local id = #structures + 1
			local lot: { number }? = nil
			if square and layout and layout.centre == rule.kind and not centred then
				-- the centrepiece stands in the middle of the square
				centred = true
				local spot = { square[1] + (square[3] - w) // 2, square[2] + (square[4] - d) // 2 }
				lot = settle({ { weight = 1, value = spot } }, w, d, id)
			end
			if lot == nil then
				local rowOk = if rule.kind == "TunnelMouth"
					then function(gz: number): boolean
						return gz == rows - d
					end
					else inZones(rule.zones, 0)
				lot = settle(lots(w, d, rowOk), w, d, id)
				if lot == nil and rule.kind ~= "TunnelMouth" then
					lot = settle(lots(w, d, anyZone(rule.zones, 0)), w, d, id)
				end
			end
			if lot then
				local gx, gz = lot[1], lot[2]
				if facing and not NO_ROTATE[rule.kind] then
					rot = facingOf(gx, gz, w, d, turnsFor(swapped, w == d))
				end
				structureKind[id] = rule.kind
				table.insert(structures, {
					id = id,
					kind = rule.kind,
					slab = 0,
					gx = gx,
					gz = gz,
					w = w,
					d = d,
					x = tileX(gx) + (w - 1) * tile / 2,
					z = tileZ(gz) + (d - 1) * tile / 2,
					rot = rot,
				})
			end
		end
	end

	--[[
		The town plan's closed buildings: houses, shops and works lining the frontage left over, in the style of
		the street they front (or the stop's), up to shells.max. Each is joined wall to wall to a neighbour at
		shells.join, else it keeps an alley either side. They are the place, and its cover; the first
		shells.open of them as wide as a walk-in house are opened instead (Config/Buildings HouseFor, in the
		style of the street they front): enterable buildings of their own, placed with no draw of their own,
		so the street is laid as it was.
	]]
	if town then
		local cfg = town.shells
		local placed, tries, opened = 0, 0, 0
		local most = cfg.max + (if full then full.shells else 0)
		local houseFirst = Buildings.HouseFor[cfg.styles[1]] or Buildings.HouseFor.Brick
		local houseWidth = Buildings.Defs[houseFirst].size[1]
		while placed < most and tries < most * 3 do
			tries += 1
			local w, d = rng:pick(cfg.widths), cfg.depth
			-- a stop whose houses are all narrower than a walk-in one widens the lot it opens
			local open = opened < (cfg.open or 0)
				and (w == houseWidth or not table.find(cfg.widths, houseWidth))
			if open then
				w = houseWidth
			end
			local join = rng:chance(cfg.join)
			local function sides(gx: number, gz: number, lw: number, ld: number, rot: number): number
				local n = 0
				if rot == 0 or rot == 180 then
					for z = gz, gz + ld - 1 do
						for _, x in { gx - 1, gx + lw } do
							if x >= 0 and x < cols and occupancy[index(x, z)] ~= 0 then
								n += 1
							end
						end
					end
				else
					for x = gx, gx + lw - 1 do
						for _, z in { gz - 1, gz + ld } do
							if z >= 0 and z < rows and occupancy[index(x, z)] ~= 0 then
								n += 1
							end
						end
					end
				end
				if join then
					return if n > 0 then 4 else 1
				end
				return if n > 0 then 0 else 1
			end
			local lot = settle(
				frontLots(w, d, nil, sides),
				w,
				d,
				if open then LANDMARK + #buildings + 1 else #structures + 1
			)
			if lot then
				local gx, gz = lot[1], lot[2]
				local lw, ld = if lot[3] == 1 then d else w, if lot[3] == 1 then w else d
				local rot = lot[4]
				local style: string? = nil
				for k = 0, math.max(lw, ld) - 1 do
					local x, z
					if rot == 0 or rot == 180 then
						x, z = gx + math.min(k, lw - 1), if rot == 0 then gz - 1 else gz + ld
					else
						x, z = if rot == 90 then gx - 1 else gx + lw, gz + math.min(k, ld - 1)
					end
					if not style and x >= 0 and x < cols and z >= 0 and z < rows then
						style = routeStyle[index(x, z)]
					end
				end
				local shell = style or rng:pick(cfg.styles)
				if open then
					local kind = Buildings.HouseFor[shell] or houseFirst
					if Buildings.Defs[kind].size[1] ~= w then
						kind = houseFirst
					end
					local id = #buildings + 1
					table.insert(buildings, {
						id = id,
						kind = kind,
						slab = 0,
						gx = gx,
						gz = gz,
						w = lw,
						d = ld,
						x = tileX(gx) + (lw - 1) * tile / 2,
						z = tileZ(gz) + (ld - 1) * tile / 2,
						zone = zoneOf(gz + ld // 2),
						-- a twin's walk-in houses keep their upstairs shut (only its landmarks have one)
						plan = BuildingGen.generate(kind, Rng.derive(seed, "house", id), twin),
						rot = rot,
					})
					opened += 1
				else
					addStructure("Shell" .. shell, gx, gz, lw, ld, rot)
				end
				placed += 1
			end
		end
	end

	--[[
		The full build (Config/StationPlans full). Every closed house takes the ground behind it as its
		plot, up to full.plot tiles deep: a yard or a garden walled off from its neighbours, as town plots
		run back from their street. Then the ground left behind the frontage is built up with the stop's back
		land (yards, stables, stores, rick yards), each fronting its nearest lane with an alley round it.
		Nothing is put where it would cut ground off from the platform.
	]]
	if full then
		-- the tiles round the plan's own things (a mine cart on its rails) stay open
		local nearThing: { [number]: boolean } = {}
		for _, spot in ((town :: StationPlans.Plan).props or {}) :: { StationPlans.PropSpot } do
			local sx, sz = math.floor(spot.x + 0.5), math.floor(spot.z + 0.5)
			for x = sx - 1, sx + 1 do
				for z = sz - 1, sz + 1 do
					if x >= 0 and x < cols and z >= 0 and z < rows then
						nearThing[index(x, z)] = true
					end
				end
			end
		end
		local function openTile(x: number, z: number): boolean
			if x < 0 or x >= cols or z < safeRows or z >= rows or onEdge(x, z) then
				return false
			end
			local i = index(x, z)
			return occupancy[i] == 0
				and not nearThing[i]
				and route[i] == nil
				and not keepOpen[i]
				and not keepClear[i]
				and not stairsAt(x, z)
		end
		for _, s in structures do
			if string.sub(s.kind, 1, 5) == "Shell" then
				for k = full.plot, 1, -1 do
					-- the strip behind the house, k tiles deep
					local x0, z0, sw, sd
					if s.rot == 0 then
						x0, z0, sw, sd = s.gx, s.gz + s.d, s.w, k
					elseif s.rot == 180 then
						x0, z0, sw, sd = s.gx, s.gz - k, s.w, k
					elseif s.rot == 90 then
						x0, z0, sw, sd = s.gx + s.w, s.gz, k, s.d
					else
						x0, z0, sw, sd = s.gx - k, s.gz, k, s.d
					end
					local ok = true
					for x = x0, x0 + sw - 1 do
						for z = z0, z0 + sd - 1 do
							ok = ok and openTile(x, z)
						end
					end
					local gx, gz = math.min(s.gx, x0), math.min(s.gz, z0)
					local w = if s.rot % 180 == 0 then s.w else s.w + k
					local d = if s.rot % 180 == 0 then s.d + k else s.d
					if ok and terrain and not level(gz, d) then
						ok = false
					end
					if ok then
						fill(x0, z0, sw, sd, s.id)
						if connected() then
							s.gx, s.gz, s.w, s.d = gx, gz, w, d
							s.x = tileX(gx) + (w - 1) * tile / 2
							s.z = tileZ(gz) + (d - 1) * tile / 2
							s.plot = k
							break
						end
						fill(x0, z0, sw, sd, 0)
					end
				end
			end
		end
		local SIZES = { { 3, 3 }, { 3, 2 }, { 2, 3 }, { 2, 2 }, { 4, 3 }, { 3, 4 } }
		local backKind: { [number]: boolean } = {}
		for _ = 1, full.more do
			local size = rng:pick(SIZES)
			local w, d = size[1], size[2]
			local candidates: { Rng.Weighted<{ number }> } = {}
			for gz = safeRows, rows - d do
				for gx = 1, cols - 1 - w do
					local ok = not terrain or level(gz, d)
					for x = gx, gx + w - 1 do
						for z = gz, gz + d - 1 do
							ok = ok and openTile(x, z)
						end
					end
					-- back land may stand wall to wall with a closed house's plot or other back land, never
					-- against an enterable building (its doors) or a signature piece; it leans on what is built
					local touching = 0
					if ok then
						for x = gx - 1, gx + w do
							for z = gz - 1, gz + d do
								if x >= 0 and x < cols and z >= 0 and z < rows then
									local o = occupancy[index(x, z)]
									local kind = structureKind[o] or ""
									if
										o >= LANDMARK
										or (o > 0 and string.sub(kind, 1, 5) ~= "Shell" and not backKind[o])
									then
										ok = false
									elseif o > 0 then
										touching += 1
									end
								end
							end
						end
					end
					if ok then
						-- the nearer the train, the likelier: the stop is built up where the crew look
						table.insert(
							candidates,
							{ weight = (1 + 4 * (rows - gz) / rows) ^ 2 * (1 + touching), value = { gx, gz } }
						)
					end
				end
			end
			local lot = settle(candidates, w, d, #structures + 1)
			if lot then
				local rot = facingOf(lot[1], lot[2], w, d, ALL_TURNS)
				backKind[addStructure(rng:pick(full.backland), lot[1], lot[2], w, d, rot)] = true
			end
		end
	end

	--[[
		A woven twin's back land (StationPlans yards): the ground behind its streets lived in, as town back
		land is (yards, gardens, stables, stores), the middle of the stop most and the edges never. It stands
		off the enterable buildings' walls (their doors) and the signature pieces, and cuts nothing off.
	]]
	local yards: StationPlans.Yards? = if twin and town then town.yards else nil
	local yardBack: { [number]: boolean } = {}
	if yards then
		local SIZES = { { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 }, { 3, 2 }, { 2, 3 } }
		local midX, midZ = (cols - 1) / 2, (safeRows + rows - 1) / 2
		local edge = yards.edge
		for _ = 1, yards.more do
			local size = rng:pick(SIZES)
			local w, d = size[1], size[2]
			local candidates: { Rng.Weighted<{ number }> } = {}
			for gz = safeRows, rows - 1 - edge - d do
				for gx = edge, cols - edge - w do
					-- (a row clear before a bank or a wall: the ground's slabs split there)
					local ok = not terrain or (level(gz, d + 1) and (gz == safeRows or level(gz - 1, d + 1)))
					for x = gx, gx + w - 1 do
						for z = gz, gz + d - 1 do
							local i = index(x, z)
							ok = ok
								and occupancy[i] == 0
								and route[i] == nil
								and not keepOpen[i]
								and not keepClear[i]
								and not stairsAt(x, z)
						end
					end
					if ok then
						for x = gx - 1, gx + w do
							for z = gz - 1, gz + d do
								if x >= 0 and x < cols and z >= 0 and z < rows then
									local o = occupancy[index(x, z)]
									local kind = structureKind[o] or ""
									if
										o >= LANDMARK
										or (o > 0 and string.sub(kind, 1, 5) ~= "Shell" and not yardBack[o])
									then
										ok = false
									end
								end
							end
						end
					end
					if ok then
						local cx, cz = gx + (w - 1) / 2, gz + (d - 1) / 2
						local near = (1 - math.abs(cx - midX) / midX)
							* (1 - math.abs(cz - midZ) / (midZ - safeRows + 1))
						table.insert(
							candidates,
							{ weight = 0.05 + math.max(near, 0) ^ 2, value = { gx, gz } }
						)
					end
				end
			end
			local lot = settle(candidates, w, d, #structures + 1)
			if lot then
				local rot = facingOf(lot[1], lot[2], w, d, ALL_TURNS)
				-- a one-tile lot takes only what fits one (a store or a yard); the rest want two each way
				local kinds = yards.backland
				if w < 2 or d < 2 then
					kinds = {}
					for _, kind in yards.backland do
						if kind == "Store" or kind == "Yard" then
							table.insert(kinds, kind)
						end
					end
				end
				if #kinds > 0 then
					yardBack[addStructure(rng:pick(kinds), lot[1], lot[2], w, d, rot)] = true
				else
					fill(lot[1], lot[2], w, d, 0)
				end
			end
		end
	end

	-- Slabs -------------------------------------------------------------------------
	local slabs: { Slab } = {}
	local slabOfTile: { number } = table.create(cols * rows, 0)

	local safeSlab: Slab = {
		id = 1,
		gx = 0,
		gz = 0,
		w = cols,
		d = safeRows,
		x = 0,
		z = safeRows * tile / 2,
		sizeX = cols * tile,
		sizeZ = safeRows * tile,
		kind = "Safe",
		zone = "Safe",
		structure = nil,
	}
	table.insert(slabs, safeSlab)
	for gz = 0, safeRows - 1 do
		for gx = 0, cols - 1 do
			slabOfTile[index(gx, gz)] = 1
		end
	end

	for _, structure in structures do
		local id = #slabs + 1
		structure.slab = id
		table.insert(slabs, {
			id = id,
			gx = structure.gx,
			gz = structure.gz,
			w = structure.w,
			d = structure.d,
			x = structure.x,
			z = structure.z,
			sizeX = structure.w * tile,
			sizeZ = structure.d * tile,
			kind = "Foundation",
			zone = zoneOf(structure.gz + structure.d // 2),
			structure = structure.id,
		})
		for x = structure.gx, structure.gx + structure.w - 1 do
			for z = structure.gz, structure.gz + structure.d - 1 do
				slabOfTile[index(x, z)] = id
			end
		end
	end

	for _, building in buildings do
		local id = #slabs + 1
		building.slab = id
		table.insert(slabs, {
			id = id,
			gx = building.gx,
			gz = building.gz,
			w = building.w,
			d = building.d,
			x = building.x,
			z = building.z,
			sizeX = building.w * tile,
			sizeZ = building.d * tile,
			kind = "Foundation",
			zone = building.zone,
			structure = nil,
			building = building.id,
		})
		for x = building.gx, building.gx + building.w - 1 do
			for z = building.gz, building.gz + building.d - 1 do
				slabOfTile[index(x, z)] = id
			end
		end
	end

	for gz = safeRows, rows - 1 do
		for gx = 0, cols - 1 do
			local i = index(gx, gz)
			if slabOfTile[i] == 0 then
				local id = #slabs + 1
				slabOfTile[i] = id
				table.insert(slabs, {
					id = id,
					gx = gx,
					gz = gz,
					w = 1,
					d = 1,
					x = tileX(gx),
					z = tileZ(gz),
					sizeX = tile,
					sizeZ = tile,
					kind = "Floor",
					zone = zoneOf(gz),
					structure = nil,
				})
			end
		end
	end

	-- The sidings' track, one tile each ---------------------------------------------------
	local claimed: { [number]: boolean } = {}
	local groundProps: { Prop } = {}
	-- One tile of something that runs along x: joined end to end with its neighbours where
	-- `joined` says so, stopped short of the next tile (or the side fence) where not.
	local function along(gx: number, gz: number, kind: string, joined: (number) -> boolean)
		local x0, x1 = tileX(gx) - tile / 2, tileX(gx) + tile / 2
		if not joined(gx - 1) then
			x0 += if gx == 0 then EDGE_CLEAR else 0.5
		end
		if not joined(gx + 1) then
			x1 -= if gx == cols - 1 then EDGE_CLEAR else 0.5
		end
		local i = index(gx, gz)
		claimed[i] = true
		table.insert(groundProps, {
			kind = kind,
			slab = slabOfTile[i],
			x = (x0 + x1) / 2,
			z = tileZ(gz),
			rot = 0,
			size = x1 - x0,
		})
	end
	for _, gz in sidings do
		local function track(x: number): boolean
			return x >= 1 and x <= cols - 2 and occupancy[index(x, gz)] == 0
		end
		for gx = 1, cols - 2 do
			if track(gx) then
				along(gx, gz, "Siding", track)
			end
		end
	end
	-- The threshold: a pair of gate piers at the mouth of every route off the platform, so
	-- stepping off it is going in through a gateway. Each stands in the tile beside the
	-- route, against it, and claims that tile. (The town plan's station road is its own threshold.)
	if layout and not town then
		local gz = safeRows
		local gx = 0
		while gx < cols do
			if route[index(gx, gz)] then
				local first = gx
				while gx + 1 < cols and route[index(gx + 1, gz)] do
					gx += 1
				end
				for _, side in { { first - 1, 1 }, { gx + 1, -1 } } do
					local x, s = side[1], side[2]
					local i = index(x, gz)
					if
						x > 0
						and x < cols - 1
						and occupancy[i] == 0
						and route[i] == nil
						and not claimed[i]
					then
						claimed[i] = true
						table.insert(groundProps, {
							kind = "GatePier",
							slab = slabOfTile[i],
							x = tileX(x) + s * (tile / 2 - Stations.Cover.PierInset),
							z = tileZ(gz) - tile / 2 + Stations.Cover.PierInset + 0.6,
							rot = 0,
						})
					end
				end
			end
			gx += 1
		end
	end

	-- Containers ----------------------------------------------------------------------

	local function freeTiles(zone: string?): { { number } }
		local out: { { number } } = {}
		for gz = safeRows, rows - 1 do
			if zone == nil or zoneOf(gz) == zone then
				for gx = 0, cols - 1 do
					local i = index(gx, gz)
					if
						occupancy[i] == 0
						and not claimed[i]
						and not keepClear[i]
						and not onEdge(gx, gz)
						and not bankRow[gz]
						and not stairsAt(gx, gz)
					then
						table.insert(out, { gx, gz })
					end
				end
			end
		end
		return out
	end

	local function nextToKind(gx: number, gz: number, kinds: { [string]: boolean }): boolean
		for _, dir in DIRECTIONS do
			local nx, nz = gx + dir[1], gz + dir[2]
			if nx >= 0 and nx < cols and nz >= 0 and nz < rows then
				local id = occupancy[index(nx, nz)]
				if id ~= 0 and kinds[structureKind[id]] then
					return true
				end
			end
		end
		return false
	end

	-- Depth: rank 0 stands near the platform (the nearer the likelier), rank n at the back,
	-- weighted by how deep the tile is to the power n, so the best things lie deepest.
	local function depthWeight(gz: number, rank: number): number
		if rank == 0 then
			return (rows - gz) ^ 2
		end
		return (gz - safeRows + 1) ^ rank
	end
	local function band(rank: number): string
		return if rank == 0 then "Near" else "Far"
	end

	local containers: { Container } = {}
	-- the stop's own containers, then the village's extra ones in the village
	local passes: { { counts: { [string]: number }, zone: string? } } = { { counts = arch.containers } }
	if village then
		table.insert(passes, { counts = village.containers, zone = "Village" })
	end
	for _, pass in passes do
		for _, kind in CONTAINER_ORDER do
			local base = pass.counts[kind] or 0
			local def = Loot.Containers[kind]
			if base > 0 and def then
				local count = math.max(1, math.floor(base * lootMul + 0.5))
				for _ = 1, count do
					local rank = Stations.Depth[kind] or 1
					local candidates = freeTiles(pass.zone or band(rank))
					if #candidates == 0 and not def.farOnly and pass.zone == nil then
						candidates = freeTiles(nil)
					end
					if #candidates == 0 then
						break
					end
					local weighted = {}
					for _, cell in candidates do
						local favoured = (kind == "CoalBin" and nextToKind(cell[1], cell[2], COAL_NEIGHBOURS))
							or (kind == "ToolChest" and nextToKind(cell[1], cell[2], TOOL_NEIGHBOURS))
						local weight = (if favoured then 4 else 1) * depthWeight(cell[2], rank)
						table.insert(weighted, { weight = weight, value = cell })
					end
					local cell = rng:weighted(weighted)
					local i = index(cell[1], cell[2])
					claimed[i] = true
					table.insert(containers, {
						id = #containers + 1,
						kind = kind,
						zone = zoneOf(cell[2]),
						slab = slabOfTile[i],
						x = tileX(cell[1]) + rng:range(-2.5, 2.5),
						z = tileZ(cell[2]) + rng:range(-2.5, 2.5),
						rot = rng:int(0, 3) * 90 + rng:range(-8, 8),
					})
				end
			end
		end
	end

	-- What the buildings hold: their furniture you can search, and what sleeps inside --
	local sleepers: { Sleeper } = {}
	for _, building in buildings do
		for _, item in building.plan.items do
			if item.container then
				local def = Loot.Containers[item.container]
				local ix, iz = LayoutGen.toStation(building, item.x, item.z)
				table.insert(containers, {
					id = #containers + 1,
					kind = item.container,
					look = item.kind,
					building = building.id,
					zone = if def and def.farOnly then "Far" else building.zone,
					slab = building.slab,
					x = ix,
					z = iz,
					rot = item.rot + building.rot,
					y = if item.y and item.y > 0 then item.y else nil,
				})
			end
		end
		for _, spot in building.plan.sleepers do
			if spot.y and spot.y > 0 then
				continue -- nothing sleeps upstairs (yet)
			end
			local sx, sz = LayoutGen.toStation(building, spot.x, spot.z)
			table.insert(sleepers, {
				x = sx,
				y = 0,
				z = sz,
				rot = spot.rot + building.rot,
				kind = spot.kind,
				building = building.id,
			})
		end
	end

	-- Loose pickups -------------------------------------------------------------------
	local loose: { Loose } = {}
	for _ = 1, arch.looseItems do
		local item = rng:weighted({
			{ weight = 3 * arch.loot.coal, value = "CoalLump" },
			{ weight = 2 * arch.loot.parts, value = "Scrap" },
		})
		local rank = Stations.Depth[item] or 1
		local candidates = freeTiles(band(rank))
		if #candidates == 0 then
			candidates = freeTiles(nil)
		end
		if #candidates == 0 then
			break
		end
		local weighted: { Rng.Weighted<{ number }> } = {}
		for _, cell in candidates do
			table.insert(weighted, { weight = depthWeight(cell[2], rank), value = cell })
		end
		local cell = rng:weighted(weighted)
		local i = index(cell[1], cell[2])
		claimed[i] = true
		table.insert(loose, {
			id = #loose + 1,
			item = item,
			slab = slabOfTile[i],
			x = tileX(cell[1]) + rng:range(-3, 3),
			z = tileZ(cell[2]) + rng:range(-3, 3),
		})
	end

	-- The platform ----------------------------------------------------------------------
	--[[
		A canopy on iron columns over its middle (its own lanterns light it), lamp standards
		beyond, benches, the name boards, and the clutter of a country station kept clear of
		all of them. Both ends are railed off.
	]]
	local props: { Prop } = table.clone(groundProps)
	local half = arch.length / 2
	local taken: { { number } } = {} -- {x0, x1, z0, z1} on the platform
	local function room(x0: number, x1: number, z0: number, z1: number): boolean
		for _, r in taken do
			if x0 < r[2] and r[1] < x1 and z0 < r[4] and r[3] < z1 then
				return false
			end
		end
		return x0 > -half + 3 and x1 < half - 3
	end
	local function onPlatform(kind: string, x: number, z: number, hx: number, hz: number, rot: number?)
		table.insert(props, { kind = kind, slab = 1, x = x, z = z, rot = rot or 0 })
		table.insert(taken, { x - hx, x + hx, z - hz, z + hz })
	end
	-- the Emergency Village has no station: no canopy, lamps, benches, boards or clutter
	local canopy = if arch.emergency then 0 else math.clamp(half - 60, 30, Stations.CanopyHalfSpan)
	if canopy > 0 then
		table.insert(props, { kind = "Canopy", slab = 1, x = 0, z = 0, rot = 0, size = canopy * 2 })
		for _, x in Stations.canopyColumns(canopy) do
			table.insert(
				taken,
				{ x - 1.2, x + 1.2, Stations.CanopyColumnZ - 1.2, Stations.CanopyColumnZ + 1.2 }
			)
		end
	end
	if not arch.emergency then
		local spacing = arch.lampSpacing
		local lampCount = math.floor(arch.length / spacing)
		for i = 0, lampCount - 1 do
			local x = -half + spacing * (i + 0.5)
			if math.abs(x) > canopy + 2 then
				onPlatform("Lamp", x, safe - 3, 1, 1)
			end
			if i % 2 == 0 and i < lampCount - 1 then
				onPlatform("Bench", x + spacing / 2, 12, 2.8, 1.2)
			end
		end
		onPlatform("Sign", 0, safe - 6, 7.4, 0.6)
		if arch.length >= 280 then
			onPlatform("Sign", -arch.length / 3, safe - 6, 7.4, 0.6)
			onPlatform("Sign", arch.length / 3, safe - 6, 7.4, 0.6)
		end
		-- a luggage trolley, milk churns and the fire buckets, wherever they fit (the timetable bill is
		-- gone: it stood in view of the saloon door, owner's phone run 12-04: "remove that sign")
		for _, spot in
			{
				{ kind = "Trolley", x = canopy + 13, z = 15.5, hx = 3.2, hz = 1.8, rot = 8 },
				{ kind = "Churns", x = -(canopy + 10), z = 16.5, hx = 2.4, hz = 1.6, rot = 0 },
				{ kind = "FireBuckets", x = 9.5, z = 21.6, hx = 2.2, hz = 0.8, rot = 0 },
				{ kind = "Planter", x = canopy * 0.55, z = 16.2, hx = 2, hz = 1, rot = 0 },
				{ kind = "Planter", x = -canopy * 0.55, z = 16.2, hx = 2, hz = 1, rot = 0 },
			}
		do
			for _, dx in { 0, 6, -6, 12, -12 } do
				local x = spot.x + dx
				if room(x - spot.hx, x + spot.hx, spot.z - spot.hz, spot.z + spot.hz) then
					onPlatform(spot.kind, x, spot.z, spot.hx, spot.hz, spot.rot)
					break
				end
			end
		end
	end
	for _, side in { -1, 1 } do
		table.insert(props, {
			kind = "PlatformEnd",
			slab = 1,
			x = side * (half - 0.6),
			z = safe / 2,
			rot = if side > 0 then 0 else 180,
			size = safe - 2,
		})
	end

	-- The edge ------------------------------------------------------------------------
	--[[
		A boundary round the three open sides: fences, walls or a hedge along both ends and
		the far edge, and a treeline standing along them, so nobody walks off into the dark by
		accident. Each piece stands on the slab of the tile it is on and goes down with it when
		the ground collapses. Tiles a building or structure fills make their own boundary.
	]]
	local edge = arch.edge
	local function tree(gx: number, gz: number, x: number, z: number)
		local i = index(gx, gz)
		if #edge.trees > 0 and not claimed[i] then
			table.insert(props, {
				kind = rng:pick(edge.trees),
				slab = slabOfTile[i],
				x = x,
				z = z,
				rot = rng:range(0, 360),
			})
		end
	end
	for gx = 0, cols - 1 do
		local i = index(gx, rows - 1)
		if occupancy[i] == 0 then
			table.insert(props, {
				kind = edge.fence,
				slab = slabOfTile[i],
				x = tileX(gx),
				z = arch.depth - Stations.EdgeInset,
				rot = 0,
				size = tile,
			})
			if rng:chance(edge.treeChance) then
				tree(gx, rows - 1, tileX(gx) + rng:range(-3.5, 3.5), arch.depth - 2.8)
			end
		end
	end
	for _, gx in { 0, cols - 1 } do
		local s = if gx == 0 then -1 else 1
		for gz = safeRows, rows - 1 do
			local i = index(gx, gz)
			if occupancy[i] == 0 or occupancy[i] == BARRIER then
				-- the far corner belongs to the far fence
				local last = gz == rows - 1
				local cut = if last then 2 * Stations.EdgeInset + 1 else 0
				table.insert(props, {
					kind = edge.fence,
					slab = slabOfTile[i],
					x = s * (half - Stations.EdgeInset),
					z = tileZ(gz) - cut / 2,
					rot = 90,
					size = tile - cut,
				})
				if gz % 2 == 1 and rng:chance(edge.treeChance) then
					tree(gx, gz, s * (half - 2.8), tileZ(gz) + rng:range(-3, 3))
				end
			end
		end
	end

	--[[
		The sinkhole edge: on every open edge tile an unseen stop RailBack in from the edge
		(StationDressing EdgeMark). The far stop ends short of the side ones.
	]]
	do
		local E = Stations.Edge
		local marks: { Prop } = {}
		local cornerX = half - E.RailBack - 0.4
		for gx = 0, cols - 1 do
			local i = index(gx, rows - 1)
			if occupancy[i] == 0 then
				local x0 = math.max(tileX(gx) - tile / 2, -cornerX)
				local x1 = math.min(tileX(gx) + tile / 2, cornerX)
				table.insert(marks, {
					kind = "EdgeMark",
					slab = slabOfTile[i],
					x = (x0 + x1) / 2,
					z = arch.depth - E.RailBack,
					rot = 0,
					size = x1 - x0,
				})
			end
		end
		for _, gx in { 0, cols - 1 } do
			local s = if gx == 0 then -1 else 1
			for gz = safeRows, rows - 1 do
				local i = index(gx, gz)
				if occupancy[i] == 0 then
					local z0 = tileZ(gz) - tile / 2
					local z1 = math.min(tileZ(gz) + tile / 2, arch.depth - E.RailBack - 0.4)
					table.insert(marks, {
						kind = "EdgeMark",
						slab = slabOfTile[i],
						x = s * (half - E.RailBack),
						z = (z0 + z1) / 2,
						rot = if s > 0 then 90 else -90,
						size = z1 - z0,
					})
				end
			end
		end
		for _, mark in marks do
			table.insert(props, mark)
		end
	end

	-- The yard ---------------------------------------------------------------------------
	-- Inner tiles only: the edge strip belongs to the boundary, and the routes stay open
	-- unless `onRoutes`.
	local function innerTiles(onRoutes: boolean): { { number } }
		local out: { { number } } = {}
		for _, cell in freeTiles(nil) do
			local open = onRoutes or route[index(cell[1], cell[2])] == nil
			if open and cell[1] > 0 and cell[1] < cols - 1 and cell[2] < rows - 1 then
				table.insert(out, cell)
			end
		end
		return out
	end
	local function onTile(kind: string, jitter: number, corner: boolean?): boolean
		-- lamps stand at a tile's corner, so they may light a route
		local candidates = innerTiles(corner == true)
		if #candidates == 0 then
			return false
		end
		local cell = rng:pick(candidates)
		local i = index(cell[1], cell[2])
		claimed[i] = true
		local x, z = tileX(cell[1]), tileZ(cell[2])
		if corner then
			x, z = x + tile / 2 - 1, z + tile / 2 - 1
		end
		table.insert(props, {
			kind = kind,
			slab = slabOfTile[i],
			x = x + rng:range(-jitter, jitter),
			z = z + rng:range(-jitter, jitter),
			rot = if corner then 0 else rng:range(0, 360),
		})
		return true
	end
	-- Lamp pools along the routes, PoolGap tiles apart at least, so darkness lies between them.
	-- They stand at a tile's corner, so they light the route; a stop without routes is scattered.
	local pools: { { number } } = {}
	local routeCells: { { number } } = {}
	for _, cell in innerTiles(true) do
		if route[index(cell[1], cell[2])] then
			table.insert(routeCells, cell)
		end
	end
	rng:shuffle(routeCells)
	local gap = Stations.Lamps.PoolGap
	for _, cell in routeCells do
		if #pools >= (arch.yardLamps or Stations.Lamps.YardMax) then
			break
		end
		local apart = true
		for _, other in pools do
			if (other[1] - cell[1]) ^ 2 + (other[2] - cell[2]) ^ 2 < gap * gap then
				apart = false
				break
			end
		end
		if apart and full then
			-- the full build packs the lanes' sides: the lamp's corner keeps off anything standing there
			for _, d in { { 1, 0 }, { 0, 1 }, { 1, 1 } } do
				local nx, nz = cell[1] + d[1], cell[2] + d[2]
				if nx < cols and nz < rows and occupancy[index(nx, nz)] ~= 0 then
					apart = false
				end
			end
		end
		if apart then
			table.insert(pools, cell)
			local i = index(cell[1], cell[2])
			claimed[i] = true
			table.insert(props, {
				kind = "YardLamp",
				slab = slabOfTile[i],
				x = tileX(cell[1]) + tile / 2 - 1,
				z = tileZ(cell[2]) + tile / 2 - 1,
				rot = 0,
			})
		end
	end
	-- the full build's packed lanes can leave too few clear corners: top up to the floor, the gap still kept
	local limit = arch.yardLamps or Stations.Lamps.YardMax
	if full and #pools < math.min(6, limit) then
		for _, cell in routeCells do
			if #pools >= math.min(6, limit) then
				break
			end
			local i = index(cell[1], cell[2])
			local apart = not claimed[i]
			for _, other in pools do
				if (other[1] - cell[1]) ^ 2 + (other[2] - cell[2]) ^ 2 < gap * gap then
					apart = false
					break
				end
			end
			if apart then
				table.insert(pools, cell)
				claimed[i] = true
				table.insert(props, {
					kind = "YardLamp",
					slab = slabOfTile[i],
					x = tileX(cell[1]) + tile / 2 - 1,
					z = tileZ(cell[2]) + tile / 2 - 1,
					rot = 0,
				})
			end
		end
	end
	if #routeCells == 0 then
		for _ = 1, cols // 5 do
			onTile("Lamp", 0, true)
		end
	end
	-- (none of it under the town plan: its things are put where they belong, nothing is strewn)
	if not town then
		for _ = 1, cols // 4 do
			onTile("DecorCrates", 3)
		end
		-- the things that say what this place was: a haycart, a well, a swing in the school yard
		-- a big stop is littered in proportion to its ground
		for n = 1, math.max(Stations.DressingCount, (cols * rows) // 60) do
			if #arch.dressing == 0 or not onTile(arch.dressing[(n - 1) % #arch.dressing + 1], 2) then
				break
			end
		end
		for _ = 1, arch.yardTrees do
			if #edge.trees == 0 or not onTile(rng:pick(edge.trees), 2) then
				break
			end
		end
	end

	-- Broken ground: rubble and dug-in lines beside the routes (deeper in, more of it), and the road itself breaking up on them.
	if layout and not town then
		local function nextToRoute(gx: number, gz: number): boolean
			for _, dir in DIRECTIONS do
				local nx, nz = gx + dir[1], gz + dir[2]
				if nx >= 0 and nx < cols and nz >= 0 and nz < rows and route[index(nx, nz)] then
					return true
				end
			end
			return false
		end
		for n = 1, layout.groundCount do
			local kind = layout.ground[(n - 1) % #layout.ground + 1]
			local onRoute = kind == "BrokenRoad"
			local weighted: { Rng.Weighted<{ number }> } = {}
			for _, cell in innerTiles(true) do
				if (route[index(cell[1], cell[2])] ~= nil) == onRoute then
					local near = onRoute or nextToRoute(cell[1], cell[2])
					local deep = zoneOf(cell[2]) ~= "Near"
					local weight = (if near then 4 else 1) * (if deep then 2 else 1)
					table.insert(weighted, { weight = weight, value = cell })
				end
			end
			if #weighted > 0 then
				local cell = rng:weighted(weighted)
				local i = index(cell[1], cell[2])
				claimed[i] = true
				table.insert(props, {
					kind = kind,
					slab = slabOfTile[i],
					x = tileX(cell[1]) + rng:range(-0.6, 0.6),
					z = tileZ(cell[2]) + rng:range(-0.6, 0.6),
					rot = rng:int(0, 3) * 90 + rng:range(-5, 5),
				})
			end
		end
	end

	-- Cover: the rhythm of the crossing. Tall solid things (Config/Stations layout.cover, now
	-- and then a sight) stand on open tiles, Cover.Spacing apart, until no stretch of yard is
	-- far from something to run to. A cover tile's four neighbours are open ground and no two cover tiles touch, so a
	-- Hollow can always go round. The first yard row is left to the threshold. Under the town plan the
	-- buildings, walls and planted trees are the cover: nothing stands about without a reason.
	if layout and not town then
		local function feature(gx: number, gz: number): boolean
			if gx < 0 or gx >= cols or gz < 0 or gz >= rows then
				return false
			end
			local i = index(gx, gz)
			return occupancy[i] ~= 0 or claimed[i] == true or keepClear[i] == true
		end
		local function openAround(gx: number, gz: number): boolean
			for _, dir in DIRECTIONS do
				local i = index(gx + dir[1], gz + dir[2])
				if occupancy[i] ~= 0 or keepClear[i] then
					return false
				end
			end
			return true
		end
		local coverAt: { [number]: boolean } = {}
		local spacing = Stations.Cover.Spacing
		local function lonely(gx: number, gz: number): boolean
			for dx = -spacing, spacing do
				for dz = -spacing, spacing do
					local near = math.abs(dx) <= 1 and math.abs(dz) <= 1
					local x, z = gx + dx, gz + dz
					if (dx ~= 0 or dz ~= 0) and x >= 0 and x < cols and z >= 0 and z < rows then
						if coverAt[index(x, z)] or (near and feature(x, z)) then
							return false
						end
					end
				end
			end
			return true
		end
		local sights: { [string]: number } = {}
		local placedCover = 0
		local function coverKind(): string
			placedCover += 1
			if layout.sights and placedCover % Stations.Cover.SightEvery == 0 then
				local kind = rng:pick(layout.sights)
				if (sights[kind] or 0) < Stations.Cover.SightMax then
					sights[kind] = (sights[kind] or 0) + 1
					return kind
				end
			end
			return rng:pick(layout.cover)
		end
		local cells = innerTiles(false)
		rng:shuffle(cells)
		for _, cell in cells do
			local gx, gz = cell[1], cell[2]
			local i = index(gx, gz)
			if gz > safeRows and not claimed[i] and openAround(gx, gz) and lonely(gx, gz) then
				claimed[i] = true
				coverAt[i] = true
				local j = Stations.Cover.Jitter
				table.insert(props, {
					kind = coverKind(),
					slab = slabOfTile[i],
					x = tileX(gx) + rng:range(-j, j),
					z = tileZ(gz) + rng:range(-j, j),
					rot = rng:int(0, 3) * 90,
				})
			end
		end
	end

	-- The ground (the station remake's Ground part): dead gas posts along the lanes and belts of trees --
	if terrain then
		--[[
			Dead gas posts, unlit (owner: "Dead, unlit posts"): on lane tiles, at the edge against open ground
			(never against a building, so no door is blocked, and never over a wall), PostSpacing apart, the
			side tried first turning with each post so they alternate.
		]]
		local cells: { { number } } = {}
		for gz = safeRows, rows - 2 do
			for gx = 1, cols - 2 do
				local i = index(gx, gz)
				if route[i] and not claimed[i] and not bankRow[gz] and not stairsAt(gx, gz) then
					table.insert(cells, { gx, gz })
				end
			end
		end
		rng:shuffle(cells)
		local posts: { { number } } = {}
		for _, cell in cells do
			local gx, gz = cell[1], cell[2]
			for k = 0, 3 do
				local dir = DIRECTIONS[(#posts + k) % 4 + 1]
				local nx, nz = gx + dir[1], gz + dir[2]
				if
					nx > 0
					and nx < cols - 1
					and nz >= safeRows
					and nz < rows - 1
					and route[index(nx, nz)] == nil
					and occupancy[index(nx, nz)] == 0
					and not bankRow[nz]
					and not walled(gx, gz, nx, nz)
					and not keepClear[index(gx, gz)] -- a lane over the payroll's spot keeps it clear
				then
					local x = tileX(gx) + dir[1] * (tile / 2 - G.PostInset)
					local z = tileZ(gz) + dir[2] * (tile / 2 - G.PostInset)
					local apart = true
					for _, other in posts do
						if (other[1] - x) ^ 2 + (other[2] - z) ^ 2 < G.PostSpacing ^ 2 then
							apart = false
							break
						end
					end
					if apart then
						table.insert(posts, { x, z })
						table.insert(props, {
							kind = "GasPost",
							slab = slabOfTile[index(gx, gz)],
							x = x,
							z = z,
							rot = if dir[1] ~= 0 then 0 else 90,
						})
					end
					break
				end
			end
		end

		--[[
			More trees: copses in the open ground, then belts down both sides and across the far end. Never on
			a lane, a bank or the stairs, never beside a building or structure, and the rows by the platform
			stay open.
		]]
		local treeCount = if town then 0 else terrain.trees or G.Trees
		local function treeTile(gx: number, gz: number): boolean
			if gx < 1 or gx > cols - 2 or gz < safeRows + G.OpenRows or gz > rows - 2 then
				return false
			end
			local i = index(gx, gz)
			if
				occupancy[i] ~= 0
				or claimed[i]
				or keepClear[i]
				or route[i]
				or bankRow[gz]
				or stairsAt(gx, gz)
			then
				return false
			end
			for dx = -1, 1 do
				for dz = -1, 1 do
					local x, z = gx + dx, gz + dz
					if x >= 0 and x < cols and z >= 0 and z < rows and occupancy[index(x, z)] ~= 0 then
						return false
					end
				end
			end
			return true
		end
		local function belt(gx: number, gz: number): boolean
			return gx <= G.TreeBelt or gx >= cols - 1 - G.TreeBelt or gz >= rows - 1 - G.TreeBelt
		end
		local open: { { number } } = {}
		local edgeTiles: { { number } } = {}
		for gz = safeRows, rows - 1 do
			for gx = 0, cols - 1 do
				if treeTile(gx, gz) then
					table.insert(if belt(gx, gz) then edgeTiles else open, { gx, gz })
				end
			end
		end
		local order: { { number } } = {}
		rng:shuffle(open)
		for k = 1, math.min(G.Copses, #open) do
			local seed0 = open[k]
			for dx = -1, 1 do
				for dz = -1, 1 do
					if (dx == 0 and dz == 0) or rng:chance(G.CopseChance) then
						table.insert(order, { seed0[1] + dx, seed0[2] + dz })
					end
				end
			end
		end
		rng:shuffle(edgeTiles)
		for _, cell in edgeTiles do
			table.insert(order, cell)
		end
		local planted = 0
		for _, cell in order do
			if planted >= treeCount then
				break
			end
			local gx, gz = cell[1], cell[2]
			if treeTile(gx, gz) then
				local i = index(gx, gz)
				claimed[i] = true
				planted += 1
				local j = G.TreeJitter
				table.insert(props, {
					kind = G.TreeKind,
					slab = slabOfTile[i],
					x = tileX(gx) + rng:range(-j, j),
					z = tileZ(gz) + rng:range(-j, j),
					rot = rng:range(0, 360),
				})
			end
		end
	end

	--[[
		The town plan's planting and its things (Config/StationPlans): trees only on open ground (never a
		route, a bank, the stairs or the payroll's spot), each a species and form of Builders/TreeVariety;
		telegraph poles at a street's edge, each wired to the next.
	]]
	if town then
		local planted = 0
		local function plantable(gx: number, gz: number): boolean
			if gx < 1 or gx > cols - 2 or gz < safeRows or gz > rows - 2 then
				return false
			end
			local i = index(gx, gz)
			return occupancy[i] == 0
				and not claimed[i]
				and not keepClear[i]
				and not route[i]
				and not bankRow[gz]
				and not stairsAt(gx, gz)
		end
		local function treeAt(gx: number, gz: number, p: StationPlans.Planting, jitter: number)
			if planted >= G.Trees or not plantable(gx, gz) then
				return
			end
			local i = index(gx, gz)
			claimed[i] = true
			planted += 1
			local species = rng:pick(p.species or { "Oak" })
			table.insert(props, {
				kind = "Tree",
				slab = slabOfTile[i],
				x = tileX(gx) + rng:range(-jitter, jitter),
				z = tileZ(gz) + rng:range(-jitter, jitter),
				rot = rng:range(0, 360),
				variant = StationPlans.variant(species, rng:pick(p.forms or { 1, 2, 2, 3, 3, 4 })),
			})
		end
		local belts: { StationPlans.Planting } = {}
		for _, p in town.planting do
			local x0, z0, every = p.x or 0, p.z or 0, p.gap or 1
			if p.kind == "Line" and p.to then
				for k = 0, p.to - (if p.along == "x" then x0 else z0), every do
					local gx, gz =
						if p.along == "x" then x0 + k else x0, if p.along == "x" then z0 else z0 + k
					treeAt(gx, gz, p, 0.6)
				end
			elseif p.kind == "Rows" and p.w and p.d then
				for gx = x0, x0 + p.w - 1, every do
					for gz = z0, z0 + p.d - 1, every do
						treeAt(gx, gz, p, 1)
					end
				end
			elseif p.kind == "Copse" and p.w and p.d then
				for gz = z0, z0 + p.d - 1 do
					for gx = x0, x0 + p.w - 1 do
						if rng:chance(p.chance or 0.5) then
							treeAt(gx, gz, p, G.TreeJitter)
						end
					end
				end
			elseif p.kind == "Single" then
				treeAt(x0, z0, p, 0.4)
			elseif p.kind == "Belt" then
				table.insert(belts, p)
			elseif p.kind == "Poles" and p.to then
				-- along the street's -x (or -z) edge, PostInset in: dead lamp posts, no wires (owner 2026-12-04)
				local span = every * tile
				for k = 0, p.to - (if p.along == "x" then x0 else z0), every do
					local gx, gz =
						if p.along == "x" then x0 + k else x0, if p.along == "x" then z0 else z0 + k
					local i = index(gx, gz)
					local last = k + every > p.to - (if p.along == "x" then x0 else z0)
					if
						gx > 0
						and gx < cols - 1
						and gz < rows - 1
						and occupancy[i] == 0
						and not claimed[i]
					then
						claimed[i] = true
						table.insert(props, {
							kind = "LampPost",
							slab = slabOfTile[i],
							x = if p.along == "z" then tileX(gx) - tile / 2 + G.PostInset else tileX(gx),
							z = if p.along == "x" then tileZ(gz) - tile / 2 + G.PostInset else tileZ(gz),
							rot = if p.along == "z" then 0 else 90,
							size = if last then 0 else span,
						})
					end
				end
			end
		end
		-- the full build: a hedgerow of trees along the top of every bank, every other tile, roots in the slope
		if full and terrain then
			local hedge: StationPlans.Planting = { kind = "Line", species = { "Oak", "Ash", "Elm", "Lime" } }
			for _, p in town.planting do
				if p.kind == "Line" and p.species then
					hedge = { kind = "Line", species = p.species }
					break
				end
			end
			for _, step in terrain.steps do
				if step.kind == "Bank" then
					local gz = step.row + (step.rows or 1) - 1
					for gx = 1 + rng:int(0, 1), cols - 2, 2 do
						local i = index(gx, gz)
						if
							planted < G.Trees
							and occupancy[i] == 0
							and not claimed[i]
							and not route[i]
							and not keepClear[i]
						then
							claimed[i] = true
							planted += 1
							table.insert(props, {
								kind = "Tree",
								slab = slabOfTile[i],
								x = tileX(gx) + rng:range(-2, 2),
								z = tileZ(gz) + rng:range(-1.5, 1.5),
								rot = rng:range(0, 360),
								variant = StationPlans.variant(
									rng:pick(hedge.species or { "Oak" }),
									rng:pick({ 2, 3, 3, 4 })
								),
								drop = G.BankTreeDrop,
							})
						end
					end
				end
			end
		end
		-- the belts last, down the sides and across the far end, round what is already there
		for _, p in belts do
			for gz = safeRows + G.OpenRows, rows - 2 do
				for gx = 1, cols - 2 do
					local inBelt = gx <= G.TreeBelt
						or gx >= cols - 1 - G.TreeBelt
						or gz >= rows - 1 - G.TreeBelt
					if inBelt and rng:chance(p.chance or 0.4) then
						treeAt(gx, gz, p, G.TreeJitter)
					end
				end
			end
		end
		for _, spot in (town.props or {}) :: { StationPlans.PropSpot } do
			local gx, gz = math.floor(spot.x + 0.5), math.floor(spot.z + 0.5)
			if gx >= 0 and gx < cols and gz >= 0 and gz < rows then
				local i = index(gx, gz)
				if
					spot.free
					or (occupancy[i] == 0 and not claimed[i] and not keepClear[i] and not stairsAt(gx, gz))
				then
					claimed[i] = claimed[i] or not spot.free
					table.insert(props, {
						kind = spot.kind,
						slab = slabOfTile[i],
						x = -arch.length / 2 + (spot.x + 0.5) * tile,
						z = (spot.z + 0.5) * tile,
						rot = spot.rot or 0,
						size = if spot.size then spot.size * tile else nil,
					})
				end
			end
		end
		--[[
			No stretch of the crossing far from something to run to: where nothing stands within
			G.GapReach tiles (buildings, structures, walls, trees, props, containers, loose items), a tree
			goes on the nearest plantable tile. Fixed species, form and turn, no draws, so a stop with no
			gap comes out exactly as before.
		]]
		do
			local reach = G.GapReach
			local near: { [number]: boolean } = {}
			local function mark(gx: number, gz: number)
				if gx >= 0 and gx < cols and gz >= 0 and gz < rows then
					near[index(gx, gz)] = true
				end
			end
			for gz = 0, rows - 1 do
				for gx = 0, cols - 1 do
					local i = index(gx, gz)
					if
						occupancy[i] ~= 0
						or claimed[i]
						or (gz < rows - 1 and walled(gx, gz, gx, gz + 1))
						or (gx < cols - 1 and walled(gx, gz, gx + 1, gz))
					then
						mark(gx, gz)
					end
				end
			end
			for _, list in { props, containers, loose } :: { { any } } do
				for _, thing in list do
					if thing.slab ~= 1 then
						mark(
							math.clamp(math.floor((thing.x + arch.length / 2) / tile), 0, cols - 1),
							math.floor(thing.z / tile)
						)
					end
				end
			end
			local species = "Oak"
			for _, p in town.planting do
				if p.species and p.species[1] then
					species = p.species[1]
					break
				end
			end
			local function clear(gx: number, gz: number): boolean
				for dz = -reach, reach do
					for dx = -reach, reach do
						if near[index(gx + dx, gz + dz)] and gx + dx >= 0 and gx + dx < cols then
							return false
						end
					end
				end
				return true
			end
			for gz = safeRows + 1, rows - 2 do
				for gx = 1, cols - 2 do
					if clear(gx, gz) then
						-- the nearest plantable tile, rings outward, in a fixed order
						local done = false
						for r = 0, reach do
							for dz = -r, r do
								for dx = -r, r do
									if not done and math.max(math.abs(dx), math.abs(dz)) == r then
										local tx, tz = gx + dx, gz + dz
										if plantable(tx, tz) then
											local i = index(tx, tz)
											claimed[i] = true
											mark(tx, tz)
											table.insert(props, {
												kind = "Tree",
												slab = slabOfTile[i],
												x = tileX(tx),
												z = tileZ(tz),
												rot = (tx * 47 + tz * 29) % 360,
												variant = StationPlans.variant(species, 3),
											})
											done = true
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	local blocked: { [number]: boolean } = {}
	for i = 1, cols * rows do
		local id = occupancy[i]
		if id == BARRIER or (id > 0 and id < LANDMARK) then
			blocked[i - 1] = true
		end
	end

	-- Hollow spawn lanes along the far edge ---------------------------------------------
	local lanes: { number } = {}
	local laneCount = 8
	for i = 1, laneCount do
		table.insert(lanes, -arch.length / 2 + arch.length * (i - 0.5) / laneCount)
	end
	rng:shuffle(lanes)

	-- The ground as the builder and the services read it
	local ground: Ground? = nil
	local laneTiles: { [number]: boolean }? = nil
	local wallsZ: { [number]: boolean }? = nil
	local wallsX: { [number]: boolean }? = nil
	if terrain then
		local steps: { Step } = {}
		local wallCount = 0
		for _, step in terrain.steps do
			local z0 = step.row * tile
			if step.kind == "Bank" then
				table.insert(
					steps,
					{ kind = "Bank", z0 = z0, z1 = z0 + (step.rows or 1) * tile, rise = step.rise }
				)
			else
				-- its flights as laid out
				wallCount += 1
				local flights: { { number } } = {}
				for _, gx in walls[wallCount].flights do
					local x0 = tileX(gx) - tile / 2
					table.insert(flights, { x0, x0 + tile })
				end
				table.insert(steps, { kind = "Wall", z0 = z0, z1 = z0, rise = step.rise, flights = flights })
			end
		end
		ground = { steps = steps, tile = tile, treads = G.StairSteps }
		local laneSet: { [number]: boolean } = {}
		for i in route do
			laneSet[i - 1] = true
		end
		laneTiles = laneSet
		local zs: { [number]: boolean } = {}
		local xs: { [number]: boolean } = {}
		for gz = 0, rows - 2 do
			for gx = 0, cols - 1 do
				if walled(gx, gz, gx, gz + 1) then
					zs[gz * cols + gx] = true
				end
				if gx < cols - 1 and walled(gx, gz, gx + 1, gz) then
					xs[gz * cols + gx] = true
				end
			end
		end
		wallsZ, wallsX = zs, xs
	end

	--[[
		A woven twin's yard walls (Config/Woven): the streets are walled in. Every edge between a walkway
		(street, square, a kept alley, the platform rows) and the open ground behind the frontage gets a
		garden wall, so the ground behind each block is a walled yard and the streets are the only ways
		through: the loops, the dead ends and the fallen-wall alleys are real. A yard with loot in it, or
		with a walk-in building's back or side door onto it, keeps one gap to its nearest street; the rest
		are shut (no Hollow spawns in them: LayoutGen.sealedAt).
	]]
	local yardWalls: { { gx: number, gz: number, axis: "X" | "Z" } }? = nil
	local sealed: { [number]: boolean }? = nil
	if twin and wallsZ and wallsX then
		local zs, xs = wallsZ :: { [number]: boolean }, wallsX :: { [number]: boolean }
		local function walk(gx: number, gz: number): boolean
			local i = index(gx, gz)
			return gz < safeRows or route[i] ~= nil or keptGround[i] == true
		end
		local function back(gx: number, gz: number): boolean
			-- the edge ring is the boundary's: it would join every yard round the back into one
			return gx >= 0
				and gx < cols
				and gz >= safeRows
				and gz < rows
				and not onEdge(gx, gz)
				and not walk(gx, gz)
				and occupancy[index(gx, gz)] == 0
		end
		-- the yards: open ground behind the frontage, in pockets
		local pocketOf: { [number]: number } = {}
		local pockets: { { number } } = {}
		for gz = safeRows, rows - 1 do
			for gx = 0, cols - 1 do
				local k = gz * cols + gx
				if back(gx, gz) and not pocketOf[k] then
					local list = { k }
					pocketOf[k] = #pockets + 1
					local head = 1
					while head <= #list do
						local c = list[head]
						head += 1
						local cx, cz = c % cols, c // cols
						for _, dir in DIRECTIONS do
							local nx, nz = cx + dir[1], cz + dir[2]
							local n = nz * cols + nx
							-- a retaining wall parts two yards (the levels are not one yard)
							local wall = if dir[2] ~= 0 then zs[math.min(c, n)] else xs[math.min(c, n)]
							if back(nx, nz) and not pocketOf[n] and not wall then
								pocketOf[n] = #pockets + 1
								table.insert(list, n)
							end
						end
					end
					table.insert(pockets, list)
				end
			end
		end
		-- which yards need a way in: loot lies in them, or a walk-in building opens onto them
		local needs: { [number]: boolean } = {}
		local function mark(x: number, z: number)
			local gx = math.clamp(math.floor((x + arch.length / 2) / tile), 0, cols - 1)
			local gz = math.clamp(math.floor(z / tile), 0, rows - 1)
			local p = pocketOf[gz * cols + gx]
			if p then
				needs[p] = true
			end
		end
		for _, c in containers do
			mark(c.x, c.z)
		end
		for _, item in loose do
			mark(item.x, item.z)
		end
		for _, b in buildings do
			for x = b.gx - 1, b.gx + b.w do
				for z = b.gz - 1, b.gz + b.d do
					local p = pocketOf[z * cols + x]
					if p and x >= 0 and x < cols then
						needs[p] = true
					end
				end
			end
		end
		-- how far each walkway tile is from the platform along the streets (up the stairs only)
		local far: { [number]: number } = {}
		local queue: { number } = {}
		for gx = 0, cols - 1 do
			for gz = 0, safeRows - 1 do
				far[gz * cols + gx] = 0
				table.insert(queue, gz * cols + gx)
			end
		end
		local head = 1
		while head <= #queue do
			local c = queue[head]
			head += 1
			local cx, cz = c % cols, c // cols
			for _, dir in DIRECTIONS do
				local nx, nz = cx + dir[1], cz + dir[2]
				local n = nz * cols + nx
				local wall = if dir[2] ~= 0 then zs[math.min(c, n)] else xs[math.min(c, n)]
				if
					nx >= 0
					and nx < cols
					and nz >= 0
					and nz < rows
					and not far[n]
					and walk(nx, nz)
					and not wall
				then
					far[n] = far[c] + 1
					table.insert(queue, n)
				end
			end
		end
		-- each needed yard's gap: onto the street tile nearest the train, so the way out runs homeward
		local gaps: { [string]: boolean } = {}
		for p, list in pockets do
			if needs[p] then
				local best: string? = nil
				local bestFar = math.huge
				for _, c in list do
					local cx, cz = c % cols, c // cols
					for _, dir in DIRECTIONS do
						local nx, nz = cx + dir[1], cz + dir[2]
						local n = nz * cols + nx
						local wall = if dir[2] ~= 0 then zs[math.min(c, n)] else xs[math.min(c, n)]
						if far[n] and far[n] < bestFar and not wall then
							best, bestFar = `{c}:{n}`, far[n]
						end
					end
				end
				if best then
					gaps[best] = true
				end
			end
		end
		local edges: { { gx: number, gz: number, axis: "X" | "Z" } } = {}
		local shut: { [number]: boolean } = {}
		-- the edge ring is shut off the platform's ends too
		for _, gx in { 0, cols - 1 } do
			local key = (safeRows - 1) * cols + gx
			if not zs[key] then
				zs[key] = true
				table.insert(edges, { gx = gx, gz = safeRows - 1, axis = "Z" })
			end
		end
		for gz = safeRows, rows - 1 do
			for gx = 0, cols - 1 do
				local k = gz * cols + gx
				local p = pocketOf[k]
				if p and not needs[p] then
					shut[k] = true
				end
				-- a yard meets a street, or anything open meets the edge ring (the strip inside the boundary
				-- would otherwise be a way round the back of the whole town)
				local open = p ~= nil or (not onEdge(gx, gz) and occupancy[index(gx, gz)] == 0)
				if open then
					for _, dir in DIRECTIONS do
						local nx, nz = gx + dir[1], gz + dir[2]
						local n = nz * cols + nx
						local inside = nx >= 0 and nx < cols and nz >= safeRows and nz < rows
						local meets = inside
							and (
								(p ~= nil and walk(nx, nz) and not gaps[`{k}:{n}`])
								or (onEdge(nx, nz) and not onEdge(gx, gz))
							)
						if meets then
							-- keyed by the lower tile of the pair, as wallsZ / wallsX are
							if dir[2] ~= 0 then
								local key = math.min(k, n)
								if not zs[key] then
									zs[key] = true
									table.insert(edges, { gx = key % cols, gz = key // cols, axis = "Z" })
								end
							else
								local key = math.min(k, n)
								if not xs[key] then
									xs[key] = true
									table.insert(edges, { gx = key % cols, gz = key // cols, axis = "X" })
								end
							end
						end
					end
				end
			end
		end
		-- every needed yard must be reached on foot: where one is not (a flight's cheek took its gap, a
		-- shell closed it), open the wall between it and the nearest ground that is, and look again
		local mine: { [string]: boolean } = {}
		for _, wl in edges do
			mine[`{wl.axis}{wl.gz * cols + wl.gx}`] = true
		end
		for _ = 1, #pockets do
			local dist: { [number]: number } = {}
			local q: { number } = {}
			for gx = 0, cols - 1 do
				for gz = 0, safeRows - 1 do
					dist[gz * cols + gx] = 0
					table.insert(q, gz * cols + gx)
				end
			end
			local h = 1
			while h <= #q do
				local c = q[h]
				h += 1
				local cx, cz = c % cols, c // cols
				for _, dir in DIRECTIONS do
					local nx, nz = cx + dir[1], cz + dir[2]
					local n = nz * cols + nx
					local wall = if dir[2] ~= 0 then zs[math.min(c, n)] else xs[math.min(c, n)]
					if
						nx >= 0
						and nx < cols
						and nz >= 0
						and nz < rows
						and not dist[n]
						and not wall
						and occupancy[index(nx, nz)] == 0
					then
						dist[n] = dist[c] + 1
						table.insert(q, n)
					end
				end
			end
			local opened = false
			for p, list in pockets do
				if needs[p] and not opened and not dist[list[1]] then
					local bestKey: string? = nil
					local bestAxis, bestIndex, bestD = "X", 0, math.huge
					for _, c in list do
						local cx, cz = c % cols, c // cols
						for _, dir in DIRECTIONS do
							local nx, nz = cx + dir[1], cz + dir[2]
							local n = nz * cols + nx
							local key = math.min(c, n)
							local axis = if dir[2] ~= 0 then "Z" else "X"
							-- only a yard wall of ours comes down, never the terrain's
							if dist[n] and dist[n] < bestD and mine[`{axis}{key}`] then
								bestKey, bestAxis, bestIndex, bestD = `{axis}{key}`, axis, key, dist[n]
							end
						end
					end
					if bestKey then
						mine[bestKey] = nil
						if bestAxis == "Z" then
							zs[bestIndex] = nil
						else
							xs[bestIndex] = nil
						end
						opened = true
					end
				end
			end
			if not opened then
				break
			end
		end
		-- a yard no wall of ours can open (shut in by a flight's cheek and the retaining wall): what lies in
		-- it moves to the nearest ground that is reached, and the yard is shut
		do
			local dist: { [number]: boolean } = {}
			local q: { number } = {}
			for gx = 0, cols - 1 do
				for gz = 0, safeRows - 1 do
					dist[gz * cols + gx] = true
					table.insert(q, gz * cols + gx)
				end
			end
			local h = 1
			while h <= #q do
				local c = q[h]
				h += 1
				local cx, cz = c % cols, c // cols
				for _, dir in DIRECTIONS do
					local nx, nz = cx + dir[1], cz + dir[2]
					local n = nz * cols + nx
					local wall = if dir[2] ~= 0 then zs[math.min(c, n)] else xs[math.min(c, n)]
					if
						nx >= 0
						and nx < cols
						and nz >= 0
						and nz < rows
						and not dist[n]
						and not wall
						and occupancy[index(nx, nz)] == 0
					then
						dist[n] = true
						table.insert(q, n)
					end
				end
			end
			local function rehome(spot: any)
				local gx = math.clamp(math.floor((spot.x + arch.length / 2) / tile), 0, cols - 1)
				local gz = math.clamp(math.floor(spot.z / tile), 0, rows - 1)
				local k = gz * cols + gx
				local p = pocketOf[k]
				if p == nil or dist[k] then
					return
				end
				local best, bestD = nil :: number?, math.huge
				for n in dist do
					local nx, nz = n % cols, n // cols
					local d = math.abs(nx - gx) + math.abs(nz - gz)
					if
						nz >= safeRows
						and not onEdge(nx, nz)
						and route[index(nx, nz)] == nil
						and d < bestD
					then
						best, bestD = n, d
					end
				end
				if best then
					local nx, nz = best % cols, best // cols
					spot.x, spot.z = tileX(nx), tileZ(nz)
					spot.slab = slabOfTile[index(nx, nz)]
					for _, t in pockets[p] do
						shut[t] = true
					end
				end
			end
			for _, c in containers do
				rehome(c)
			end
			for _, item in loose do
				rehome(item)
			end
		end
		-- yard trees (StationPlans yards): in the walled yards, the middle most, off the edges, never on a
		-- gap, a door's step or a loot spot
		if yards and yards.trees > 0 then
			local busy: { [number]: boolean } = {}
			for key in gaps do
				local c = tonumber(string.match(key, "^(%d+):")) :: number
				busy[c] = true
			end
			for _, list in { containers, loose } :: { { any } } do
				for _, spot in list do
					local gx = math.clamp(math.floor((spot.x + arch.length / 2) / tile), 0, cols - 1)
					local gz = math.clamp(math.floor(spot.z / tile), 0, rows - 1)
					busy[gz * cols + gx] = true
				end
			end
			for _, b in buildings do
				for x = b.gx - 1, b.gx + b.w do
					for z = b.gz - 1, b.gz + b.d do
						busy[z * cols + x] = true
					end
				end
			end
			local midX, midZ = (cols - 1) / 2, (safeRows + rows - 1) / 2
			local spots: { Rng.Weighted<number> } = {}
			for k in pocketOf do
				local gx, gz = k % cols, k // cols
				local inside = gx >= yards.edge
					and gx <= cols - 1 - yards.edge
					and gz <= rows - 1 - yards.edge
				if inside and not busy[k] then
					local near = (1 - math.abs(gx - midX) / midX)
						* (1 - math.abs(gz - midZ) / (midZ - safeRows + 1))
					table.insert(spots, { weight = 0.05 + math.max(near, 0) ^ 2, value = k })
				end
			end
			for _ = 1, yards.trees do
				if #spots == 0 then
					break
				end
				local k = rng:weighted(spots)
				for i = #spots, 1, -1 do
					if spots[i].value == k then
						table.remove(spots, i)
					end
				end
				local gx, gz = k % cols, k // cols
				table.insert(props, {
					kind = "Tree",
					slab = slabOfTile[index(gx, gz)],
					x = tileX(gx) + rng:range(-1.5, 1.5),
					z = tileZ(gz) + rng:range(-1.5, 1.5),
					rot = rng:range(0, 360),
					variant = StationPlans.variant(rng:pick(yards.species), rng:pick({ 2, 3, 3, 4 })),
				})
			end
		end
		local kept: { { gx: number, gz: number, axis: "X" | "Z" } } = {}
		for _, wl in edges do
			if mine[`{wl.axis}{wl.gz * cols + wl.gx}`] then
				table.insert(kept, wl)
			end
		end
		yardWalls, sealed = kept, shut
	end

	return {
		archetype = archetypeId,
		base = if twin then Stations.baseOf(archetypeId) else nil,
		seed = seed,
		length = arch.length,
		depth = arch.depth,
		tile = tile,
		cols = cols,
		rows = rows,
		safeRows = safeRows,
		slabs = slabs,
		structures = structures,
		town = if town then town.theme else nil,
		full = if full then true else nil,
		buildings = buildings,
		containers = containers,
		loose = loose,
		props = props,
		sleepers = sleepers,
		spawnLanes = lanes,
		blocked = blocked,
		noTeleport = if next(noTeleport) then noTeleport else nil,
		yardWalls = yardWalls,
		sealed = sealed,
		payroll = if payrollCell
			then {
				x = tileX(payrollCell[1]),
				z = tileZ(payrollCell[2]),
				slab = slabOfTile[index(payrollCell[1], payrollCell[2])],
			}
			else nil,
		ground = ground,
		lanes = laneTiles,
		wallsZ = wallsZ,
		wallsX = wallsX,
	}
end

local function height(plan: Plan, x: number?, z: number): number
	local ground = plan.ground
	if ground == nil then
		return 0
	end
	local h = 0
	for _, step in ground.steps do
		if step.kind == "Bank" then
			h += step.rise * math.clamp((z - step.z0) / (step.z1 - step.z0), 0, 1)
		elseif z >= step.z0 then
			h += step.rise
		elseif x and step.flights and z >= step.z0 - ground.tile then
			for _, flight in step.flights do
				if x >= flight[1] and x <= flight[2] then
					-- up the stairs: each tread a step higher, the last level with the top
					local tread = ground.tile / ground.treads
					local k = math.min(math.floor((z - (step.z0 - ground.tile)) / tread) + 1, ground.treads)
					h += step.rise * k / ground.treads
					break
				end
			end
		end
	end
	return h
end

-- The ground's height (studs above the platform) where one stands at a station-local point, up the stairs
-- included: 0 on a flat stop.
function LayoutGen.groundAt(plan: Plan, x: number, z: number): number
	return height(plan, x, z)
end

-- The level of the yard at station-local z (the banks' slope, the walls' steps; not the stairs): what
-- everything laid out on the yard stands on.
function LayoutGen.levelAt(plan: Plan, z: number): number
	return height(plan, nil, z)
end

-- A point in a building's own plan (Logic/BuildingGen axes) in station-local coordinates, turned by its rot.
function LayoutGen.toStation(building: Building, lx: number, lz: number): (number, number)
	local dx, dz = LayoutGen.turn((building.rot :: number?) or 0, lx, lz)
	return building.x + dx, building.z + dz
end

-- A direction (or offset) in a building's plan turned by `rot` degrees into station axes, as
-- CFrame.Angles(0, rad(rot), 0) turns it.
function LayoutGen.turn(rot: number, dx: number, dz: number): (number, number)
	local r = rot % 360
	if r == 90 then
		return dz, -dx
	elseif r == 180 then
		return -dx, -dz
	elseif r == 270 then
		return -dz, dx
	end
	return dx, dz
end

-- Slab under a station-local point, or nil when the point is off the grid.
-- Whether a station-local point lies in a woven twin's shut yard (LayoutGen yardWalls).
function LayoutGen.sealedAt(plan: Plan, x: number, z: number): boolean
	local sealed = plan.sealed
	if not sealed then
		return false
	end
	local gx = math.clamp(math.floor((x + plan.length / 2) / plan.tile), 0, plan.cols - 1)
	local gz = math.clamp(math.floor(z / plan.tile), 0, plan.rows - 1)
	return sealed[gz * plan.cols + gx] == true
end

function LayoutGen.slabAt(plan: Plan, x: number, z: number): Slab?
	local gx = math.floor((x + plan.length / 2) / plan.tile)
	local gz = math.floor(z / plan.tile)
	if gx < 0 or gx >= plan.cols or gz < 0 or gz >= plan.rows then
		return nil
	end
	if gz < plan.safeRows then
		return plan.slabs[1]
	end
	for _, slab in plan.slabs do
		if gx >= slab.gx and gx < slab.gx + slab.w and gz >= slab.gz and gz < slab.gz + slab.d then
			return slab
		end
	end
	return nil
end

return table.freeze(LayoutGen)

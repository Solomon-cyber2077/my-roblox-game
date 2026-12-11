--!strict
--[[
	A thin sheet of snow over a docked station whose country has snow in it (a biome with
	snow-capped peaks: Mountain, Highland), client side only.

	  ground  every yard slab (Floor) gets a sheet a hair over its top, inset from its edges;
	          the platform (swept) and building foundations (indoors) stay bare
	  roofs   every pitched roof wedge gets a sheet along its slope

	Each sheet is welded to the part it lies on, so it goes down with a collapsing slab and
	away with the departing station. Under the Performance graphics setting nothing is laid.

	With Tuning.Weather on, the stop's weather (Logic/Weather) decides instead: dress only notes the
	station, and settle (AtmosphereController, every frame) lays the sheets once the weather has any
	cover, then thickens and whitens them as the snow builds through the dwell (a dusting that turns
	white), or keeps them a thin grey-white for hoarfrost. Rain lays a few puddles on the yard (Quality)
	that fill as the ground soaks and dry away after.
	Performance lays the yard only, no roofs.
	The yard reads as one blanket, not tiles: each slab's sheet reaches a hair over the seam to its
	neighbours, on one of four heights a few hundredths apart in a 2x2 pattern so no two overlapping
	faces ever share a plane; where the yard ends at the platform or the edge, the blanket ends in a
	rounded lip, and against a building's wall the snow banks up in a drift (Quality only).
]]

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").Shared
local Journey = require(Shared.Logic.Journey)
local Kit = require(Shared.Visual.Kit)
local Tuning = require(Shared.Config.Tuning)

local Biomes = require(script.Parent.Biomes)

local StationSnow = {}

local SNOW = Color3.fromRGB(226, 230, 236)
local THICK = 0.08
local LIFT = 0.03 -- the sheet's underside over the surface it lies on
local INSET = 0.05 -- studs short of a slab's edges, so neighbouring sheets never touch
local ROOF = {
	[Enum.Material.Slate] = true,
	[Enum.Material.WoodPlanks] = true,
	[Enum.Material.CorrodedMetal] = true,
	[Enum.Material.Metal] = true,
}
local MIN_ROOF = 4 -- studs: smaller wedges are trim, not roofs
local DEEP = 0.42 -- studs: a weather sheet's thickness under full cover (it grows down into what it lies on)
local FROST = Color3.fromRGB(206, 214, 224)
local TILE = Tuning.World.TileSize
local SLAB_GAP = 0.12 -- studs StationBuilder leaves between yard slabs
local OVERLAP = 0.04 -- studs a weather sheet reaches past its slab's seam on every side
local LEVEL = 0.006 -- studs between the four sheet heights
local DRIFT = { 0.5, 2.8 } -- studs of drift wedge at no cover and full cover (half of it shows: it sits sunk to its middle)
local DRIFT_DEPTH = 2.2 -- studs a drift reaches out from the wall

-- the weather's laying (Tuning.Weather): the stop noted by dress, and the sheets laid for it
local pending: { model: Model, archetype: string, parent: Instance, laid: boolean }? = nil
local laying = false
local yardOnly = false
local sheets: { BasePart } = {}
-- the blanket's ends: rounded lips and wall drifts, grown with the cover (kind, part)
local edges: { { kind: string, part: BasePart } } = {}
local frame = CFrame.identity -- the station's own frame while laying (x along the track, z away)
local grid: { [string]: string } = {} -- tile cell -> slab kind
local offX, offZ = 0, 0 -- where tile centres fall, station-local

local function cellOf(x: number, z: number): (number, number)
	return math.floor((x - offX) / TILE + 0.5), math.floor((z - offZ) / TILE + 0.5)
end
local coverNow, lookNow = 0, nil :: string?
local coverShown, lookShown = -1, nil :: string?
-- rain: puddles of see-through glass, each two or three overlapping pools of their own shape
local POOL = Color3.fromRGB(96, 104, 114)
local PUDDLES = 0.18 -- share of yard tiles with a puddle once soaked

local function sheet(parent: Instance, on: BasePart, size: Vector3, cf: CFrame)
	if laying and yardOnly and on:IsA("WedgePart") then
		return
	end
	if laying and not on:IsA("WedgePart") then
		-- one blanket: over the seam to the neighbours, on this tile's own height of four
		local here = frame:PointToObjectSpace(on.Position)
		local ix, iz = cellOf(here.X, here.Z)
		local reach = 2 * INSET + SLAB_GAP + 2 * OVERLAP
		size = Vector3.new(size.X + reach, size.Y, size.Z + reach)
		cf = cf * CFrame.new(0, (ix % 2 + 2 * (iz % 2)) * LEVEL, 0)
	end
	local part =
		Kit.block(parent, size, cf, SNOW, { material = Enum.Material.Snow, collide = false, shadow = false })
	part.Name = "Snow"
	part.Anchored = false
	part.Massless = true
	Kit.weld(part, on)
	if laying then
		part.Transparency = 1
		table.insert(sheets, part)
	end
end

function StationSnow.snowy(archetype: string): boolean
	if Tuning.Weather.Enabled then
		return coverNow >= 0.3 and lookNow == "Snow" -- the stop's weather has laid enough to crunch underfoot
	end
	return Biomes.get(Journey.biomeFor(archetype)).snowcap
end

function StationSnow.performance(): boolean
	return Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
end

-- Lays the snow over `model` (a Station_<archetype>) into `parent`; returns how many sheets.
function StationSnow.dress(model: Model, archetype: string, parent: Instance): number
	if Tuning.Weather.Enabled and not laying then
		pending = { model = model, archetype = archetype, parent = parent, laid = false }
		sheets, edges, coverNow, coverShown = {}, {}, 0, -1
		return 0
	end
	if not laying and (not StationSnow.snowy(archetype) or StationSnow.performance()) then
		return 0
	end
	local count = 0
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") or part.Transparency > 0.5 then
			continue
		end
		if part.Name == "Top" and part:GetAttribute("SlabId") then
			if part:GetAttribute("SlabKind") == "Floor" then
				local s = part.Size
				sheet(
					parent,
					part,
					Vector3.new(s.X - 2 * INSET, THICK, s.Z - 2 * INSET),
					part.CFrame * CFrame.new(0, s.Y / 2 + LIFT + THICK / 2, 0)
				)
				count += 1
			end
		elseif part:IsA("WedgePart") and ROOF[part.Material] then
			local s = part.Size
			local slope = math.sqrt(s.Y * s.Y + s.Z * s.Z)
			-- the slope faces local (0, Z, -Y): up, and toward the low edge at -Z
			local normal = part.CFrame:VectorToWorldSpace(Vector3.new(0, s.Z, -s.Y) / slope)
			if s.X >= MIN_ROOF and slope >= MIN_ROOF and normal.Y > 0.3 then
				local tilt = CFrame.Angles(-math.atan2(s.Y, s.Z), 0, 0)
				-- a remade roof (Builders/VillageDress) has its slates over the wedge: the snow goes on
				-- them, out to the verges
				local over = part:GetAttribute("SnowLift")
				local wide = part:GetAttribute("SnowWidth")
				local lift = if typeof(over) == "number" then over else 0
				local width = if typeof(wide) == "number" then wide else s.X
				sheet(
					parent,
					part,
					Vector3.new(width - 0.3, THICK, slope - 0.4),
					part.CFrame * tilt * CFrame.new(0, LIFT + lift + THICK / 2, 0)
				)
				count += 1
			end
		end
	end
	return count
end

-- Maps the stop's slabs onto the tile grid (station-local), for the blanket's ends.
local function mapGrid(model: Model)
	table.clear(grid)
	local tops: { BasePart } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name == "Top" and part:GetAttribute("SlabId") then
			table.insert(tops, part)
			if part:GetAttribute("SlabKind") == "Floor" then
				local here = frame:PointToObjectSpace(part.Position)
				offX, offZ = here.X % TILE, here.Z % TILE
			end
		end
	end
	for _, top in tops do
		local here = frame:PointToObjectSpace(top.Position)
		local size = top.Size
		local kind = top:GetAttribute("SlabKind")
		local x0, z0 = cellOf(here.X - size.X / 2 + TILE / 2, here.Z - size.Z / 2 + TILE / 2)
		local x1, z1 = cellOf(here.X + size.X / 2 - TILE / 2, here.Z + size.Z / 2 - TILE / 2)
		for ix = x0, math.max(x0, x1) do
			for iz = z0, math.max(z0, z1) do
				grid[`{ix},{iz}`] = if type(kind) == "string" then kind else "Floor"
			end
		end
	end
end

-- Where the yard's blanket meets something else: a drift against a building, a lip elsewhere.
local function layEdges(stop: { model: Model, parent: Instance })
	mapGrid(stop.model)
	local sides = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
	for _, sheetPart in sheets do
		local on = sheetPart:FindFirstChildOfClass("WeldConstraint")
		local slab = on and on.Part0
		if slab == nil or slab:IsA("WedgePart") or slab:GetAttribute("SlabKind") ~= "Floor" then
			continue
		end
		local here = frame:PointToObjectSpace(slab.Position)
		local ix, iz = cellOf(here.X, here.Z)
		local top = here.Y + slab.Size.Y / 2
		for _, d in sides do
			local beside = grid[`{ix + d[1]},{iz + d[2]}`]
			if beside == "Floor" then
				continue
			end
			-- along the edge (x), up (y), out of the yard toward the neighbour (z)
			local out = Vector3.new(d[1], 0, d[2])
			local along = Vector3.new(d[2], 0, -d[1]) -- so along x up = out (a right-handed frame)
			local half = TILE / 2
			local edgeAt = Vector3.new(ix * TILE + offX, top, iz * TILE + offZ) + out * half
			local kind = if beside == "Foundation" then "Drift" else "Lip"
			local part: BasePart
			if kind == "Drift" then
				-- a wedge whose high side leans on the wall (WedgePart: low edge at -Z, high at +Z)
				local cf = frame
					* CFrame.fromMatrix(edgeAt - out * (DRIFT_DEPTH / 2 + 0.05), along, Vector3.yAxis, out)
				part = Kit.wedge(
					stop.parent,
					Vector3.new(TILE, DRIFT[1], DRIFT_DEPTH),
					cf,
					SNOW,
					{ material = Enum.Material.Snow, collide = false, shadow = false }
				)
			else
				local cf = frame * CFrame.fromMatrix(edgeAt - out * 0.05, along, Vector3.yAxis, out)
				part = Kit.cylinder(
					stop.parent,
					TILE + 2 * OVERLAP,
					THICK * 2,
					cf,
					SNOW,
					{ material = Enum.Material.Snow, collide = false, shadow = false }
				)
			end
			part.Name = "Snow"
			part.Anchored = false
			part.Massless = true
			part.Transparency = 1
			Kit.weld(part, slab)
			table.insert(edges, { kind = kind, part = part })
		end
	end
end

-- Puddles in the soaked yard (Quality only): a few flat pools on some tiles, standing water that
-- catches the lamps. Placed by each tile's own id, so every client puts them in the same spots.
local function layPuddles(stop: { model: Model, parent: Instance })
	for _, sheetPart in sheets do
		local weld = sheetPart:FindFirstChildOfClass("WeldConstraint")
		local slab = weld and weld.Part0
		if slab == nil or slab:IsA("WedgePart") or slab:GetAttribute("SlabKind") ~= "Floor" then
			continue
		end
		local id = slab:GetAttribute("SlabId")
		local rng = Random.new(if type(id) == "number" then id * 7919 + 17 else 17)
		if rng:NextNumber() > PUDDLES then
			continue
		end
		local centre = Vector3.new(rng:NextNumber() * 6 - 3, 0, rng:NextNumber() * 6 - 3)
		for pool = 1, rng:NextInteger(2, 3) do
			-- each pool a little higher than the last, so overlapping pools never share a plane
			local width = 1.4 + rng:NextNumber() * 2.2
			local spot = centre
				+ Vector3.new(
					rng:NextNumber() * 2.4 - 1.2,
					slab.Size.Y / 2 + LIFT + 0.1 + pool * 0.006,
					rng:NextNumber() * 2.4 - 1.2
				)
			local part = Kit.cylinder(
				stop.parent,
				0.02,
				width,
				slab.CFrame * CFrame.new(spot) * CFrame.Angles(0, 0, math.rad(90)),
				POOL,
				{ material = Enum.Material.Glass, collide = false, shadow = false }
			)
			part.Name = "Puddle"
			part.Anchored = false
			part.Massless = true
			part.Transparency = 1
			part.Reflectance = 0.12
			Kit.weld(part, slab)
			table.insert(edges, { kind = "Puddle", part = part })
		end
	end
end

-- The weather on the docked stop's ground: `amount` 0..1 (Logic/Weather.cover, or how soaked the
-- ground is), `look` what lies: "Snow", "Frost" (hoarfrost) or "Wet" (a rain-dark sheen and puddles).
function StationSnow.settle(amount: number, look: string?)
	coverNow, lookNow = amount, look
	local stop = pending
	if stop == nil then
		return
	elseif stop.model.Parent == nil then
		pending, sheets, edges, coverNow = nil, {}, {}, 0
		return
	end
	if look == nil then
		return
	end
	local frost, wet = look == "Frost", look == "Wet"
	if not stop.laid then
		if amount <= 0 then
			return
		end
		stop.laid = true
		-- rain darkens the yard only; snow lies on the roofs too (not on Performance)
		laying, yardOnly = true, StationSnow.performance() or wet
		frame = stop.model:GetPivot()
		mapGrid(stop.model)
		StationSnow.dress(stop.model, stop.archetype, stop.parent)
		laying = false
		if wet then
			-- no film: a see-through layer over the paving never read as wet in Studio, so the sheets
			-- only find the yard tiles for the puddles and go (a wet look on the paving itself needs a
			-- material variant)
			if not StationSnow.performance() then
				layPuddles(stop)
			end
			for _, part in sheets do
				part:Destroy()
			end
			table.clear(sheets)
		elseif not StationSnow.performance() then
			layEdges(stop)
		end
	end
	if math.abs(amount - coverShown) < Tuning.Weather.CoverStep and look == lookShown then
		return
	end
	coverShown, lookShown = amount, look
	if wet then
		for _, edge in edges do
			if edge.part.Parent then
				edge.part.Transparency = 1 - 0.5 * math.clamp((amount - 0.3) / 0.5, 0, 1)
			end
		end
		return
	end
	local transparency = if frost
		then math.clamp(1 - 1.8 * amount, 0.35, 1)
		else math.clamp(0.8 - 1.4 * amount, 0, 1)
	local thick = if frost then THICK * 0.5 else THICK + (DEEP - THICK) * amount
	for _, part in sheets do
		if part.Parent then
			part.Transparency = transparency
			part.Color = if frost then FROST else SNOW
			part.Size = Vector3.new(part.Size.X, thick, part.Size.Z)
		end
	end
	-- the lips round off the blanket's edge at its own depth; drifts bank up against the walls
	for _, edge in edges do
		local part = edge.part
		if part.Parent then
			part.Transparency = transparency
			part.Color = if frost then FROST else SNOW
			if edge.kind == "Lip" then
				part.Size = Vector3.new(part.Size.X, thick * 1.6, thick * 1.6)
			else
				local rise = if frost then 0.05 else DRIFT[1] + (DRIFT[2] - DRIFT[1]) * amount
				part.Size = Vector3.new(part.Size.X, rise, part.Size.Z)
			end
		end
	end
end

return StationSnow

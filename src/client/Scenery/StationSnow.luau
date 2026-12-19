--!strict
--[[
	A thin sheet of snow over a docked station whose country has snow in it (a biome with
	snow-capped peaks: Mountain, Highland), client side only.

	  ground  every yard slab (Floor) gets a sheet a hair over its top, inset from its edges;
	          the platform (swept) and building foundations (indoors) stay bare
	  roofs   every pitched roof wedge gets a sheet along its slope

	Each sheet follows the part it lies on, so it goes down with a collapsing slab and
	away with the departing station. Under the Performance graphics setting nothing is laid.

	With Tuning.Weather on, the stop's weather (Logic/Weather) decides instead: dress only notes the
	station, and settle (AtmosphereController, every frame) lays the sheets once the weather has any
	cover, then thickens and whitens them as the snow builds through the dwell (a dusting that turns
	white), or keeps them a thin grey-white for hoarfrost. Rain lays a few puddles on the yard (Quality)
	that fill as the ground soaks and dry away after.
	Performance lays the yard only, no roofs.
	The yard reads as one blanket, not tiles: each slab's sheet reaches a hair over the seam to its
	neighbours, on one of four heights a few hundredths apart in a 2x2 pattern so no two overlapping
	faces ever share a plane, all one white. Low mounds lie across it along the wind, over the seams,
	so it reads as one uneven field; where the yard ends it ends in a chain of uneven rounded heaps,
	and against a building's wall the snow banks up in rounded drifts (Performance: fewer of each).

	How it settles (the weather's laying, 2026-12-14 pass):
	  patches   (switched off: PATCHES) the first snow in patches that spread and join; the blanket
	            fades in as a thin film instead until a real patch mesh is made
	  shelter   no snow under a roof or canopy: each tile, ledge and roof looks straight up first,
	            and a sheltered tile's neighbours end in a lip against it
	  ledges    snow lies on whatever is open to the sky and flat on top: walls' copings, fence
	            rails, benches, crates, sills, lamp heads. Narrow ones get a rounded bead (snow on a
	            rail mounds as high as it is wide), wide ones a flat cap. Performance keeps the
	            biggest few, Quality many more
	  eaves     on Quality a rounded cornice of snow along every roof's eave, and icicles under the
	            higher ones once the cover is deep (or in freezing fog)
	  water     still water (a pond, a trough) skins over with ice: grey-blue, the snow banked round
	            its edge and blown across it in drifts, a few white cracks (Quality); hoarfrost gives
	            a thinner, clearer skin with a white rime round the edge. Performance keeps the skin
	            and its rim. In rain, rings spread on the puddles and the water (Quality)
	Each piece grows in its own slab's frame.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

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
local DRIFT = { 0.25, 1.4 } -- studs a drift against a wall stands at no cover and full cover

-- settling detail (see the header)
local SKY = 90 -- studs a surface looks straight up for a roof over it
-- first-snow patches: off (2026-12-14 renders: discs read as scattered coins; the see-through film reads
-- better as a first dusting). Kept for a later pass with a real mesh.
local PATCHES = false
local PATCH_UNTIL = 0.55 -- cover past which the patches have become the blanket (and go)
-- a first dusting leaves the open yard bare (it settles on ledges, roofs and along the edges first);
-- the blanket comes in over this much cover (owner 12-15: the see-through film failed)
local BARE_UNTIL = { 0.22, 0.4 }
local SHEET_FROM = { 0.22, 0.48 } -- cover over which the blanket fades in under the patches (Quality)
local LEDGE_MAX = { Quality = 260, Performance = 50 } -- ledges that get snow, biggest first
local LEDGE_DEEP = 0.55 -- studs of snow a wide ledge holds at full cover
local BEAD_WIDE = 1.4 -- studs: ledges narrower than this get a rounded bead, wider a flat cap
local EAVE_D = { 0.22, 0.85 } -- studs: an eave's cornice at no cover and full cover
local ICICLE_MAX = 140
local ICICLE_LEN = { 0.5, 2.4 } -- studs: the longest icicles at the start of their growth and at full
local ICICLE_CLEAR = 6 -- studs an eave must stand over the yard to grow icicles (never at head height)
local ICE = Color3.fromRGB(150, 174, 190)
local CRACK = Color3.fromRGB(222, 232, 240)
local RIPPLE = Color3.fromRGB(198, 208, 220)
local NO_LEDGE = {
	[Enum.Material.Glass] = true,
	[Enum.Material.Neon] = true,
	[Enum.Material.ForceField] = true,
	[Enum.Material.Snow] = true,
	[Enum.Material.Ice] = true,
}

-- the weather's laying (Tuning.Weather): the stop noted by dress, and the sheets laid for it
type Stop = { model: Model, archetype: string, parent: Instance, laid: boolean }
local pending: Stop? = nil
local job: thread? = nil
local deadline = 0
local laying = false
local yardOnly = false
local sheets: { BasePart } = {}
-- every settled piece past the yard sheets, grown with the cover: `on` is what it lies on, `at` its
-- seat in `on`'s frame at no cover; w, l, h, d are the piece's own sizes (width, length, most rise, a
-- per-piece share for staggering)
type Piece = {
	kind: string,
	part: BasePart,
	on: BasePart?,
	at: CFrame?,
	w: number?,
	l: number?,
	h: number?,
	d: number?,
	emitter: ParticleEmitter?,
}
local edges: { Piece } = {}
local shadeOf: { [BasePart]: number } = {} -- each sheet's own tint, so the yard is not one flat white
local yardY = 0 -- the yard's height (world), for keeping icicles over heads
local roofs: { { wedge: WedgePart, width: number, slope: number, lift: number } } = {}
local iceSkins: { BasePart } = {}
-- An include filter expanded the entire station for every ray. Check only the hits.
local sky = RaycastParams.new()

local frame = CFrame.identity -- the station's own frame while laying (x along the track, z away)
-- Resume on the next weather frame, in the station's new position during braking.
local function checkpoint()
	if job and os.clock() >= deadline then
		coroutine.yield()
	end
end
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

-- Nothing over `at` for SKY studs (the station only: a roof, a canopy, a tree, a ledge above). Invisible
-- volumes (zones, hit boxes) are looked through.
local SOFT_SNOW = { material = Enum.Material.Snow, collide = false, shadow = false }

local function openSky(at: Vector3): boolean
	local stop = pending
	if not stop then
		return true
	end
	local from = at + Vector3.new(0, 0.05, 0)
	for _ = 1, 4 do
		local hit = Workspace:Raycast(from, Vector3.new(0, SKY - (from.Y - at.Y), 0), sky)
		if hit == nil then
			return true
		elseif hit.Instance.Transparency < 0.9 and hit.Instance:IsDescendantOf(stop.model) then
			return false
		end
		from = hit.Position + Vector3.new(0, 0.05, 0)
	end
	return true
end

-- A yard tile is under a roof when most of it is: a crate or a bench on it does not keep the snow off.
local function tileSheltered(top: BasePart): boolean
	local covered = 0
	local reach = top.Size.X * 0.3
	for i, o in
		{
			Vector3.zero,
			Vector3.new(reach, 0, 0),
			Vector3.new(-reach, 0, 0),
			Vector3.new(0, 0, reach),
			Vector3.new(0, 0, -reach),
		}
	do
		if not openSky((top.CFrame * CFrame.new(o + Vector3.new(0, top.Size.Y / 2, 0))).Position) then
			covered += 1
			if covered == 4 then
				return true
			end
		end
		if i - covered >= 2 then
			return false
		end
	end
	return covered >= 4
end

-- Group the weather by its supporting part. Never rebuild the moving assembly
-- to add snow or to change the depth of an existing drift.
local layers: { [BasePart]: Model } = {}
local support: { [BasePart]: BasePart? } = {}
local function follow()
	for base, layer in layers do
		if not base.Parent or not layer.Parent then
			layers[base] = nil
		elseif layer.WorldPivot ~= base.CFrame then
			layer:PivotTo(base.CFrame)
		end
	end
end

local function piece(part: BasePart, on: BasePart, name: string): BasePart
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	local layer = layers[on]
	if not layer then
		local model = Instance.new("Model")
		model.Name = "WeatherCover"
		model.WorldPivot = on.CFrame
		model.Parent = on
		layers[on] = model
		layer = model
	end
	part.Parent = layer
	return part
end

local function seat(p: Piece, cf: CFrame)
	if p.on then
		p.part.CFrame = p.on.CFrame * cf
	end
end

local function sheet(parent: Instance, on: BasePart, size: Vector3, cf: CFrame)
	if laying and yardOnly and on:IsA("WedgePart") then
		return
	end
	if laying and on:IsA("WedgePart") then
		local s = on.Size
		table.insert(roofs, {
			wedge = on :: WedgePart,
			width = size.X,
			slope = math.sqrt(s.Y * s.Y + s.Z * s.Z),
			lift = (cf.Position - on.Position).Magnitude, -- the sheet's seat over the slope's middle
		})
	end
	if laying and not on:IsA("WedgePart") then
		-- one blanket: over the seam to the neighbours, on this tile's own height of four
		local here = frame:PointToObjectSpace(on.Position)
		local ix, iz = cellOf(here.X, here.Z)
		-- under a roof the tile stays bare, and its neighbours end against it
		if tileSheltered(on) then
			grid[`{ix},{iz}`] = "Sheltered"
			return
		end
		local reach = 2 * INSET + SLAB_GAP + 2 * OVERLAP
		size = Vector3.new(size.X + reach, size.Y, size.Z + reach)
		cf = cf * CFrame.new(0, (ix % 2 + 2 * (iz % 2)) * LEVEL, 0)
	end
	local part =
		Kit.block(parent, size, cf, SNOW, { material = Enum.Material.Snow, collide = false, shadow = false })
	part.Name = "Snow"
	if not laying then
		part.Anchored = false
		part.Massless = true
		Kit.weld(part, on)
	else
		piece(part, on, "Snow")
		support[part] = on
		local id = on:GetAttribute("SlabId")
		shadeOf[part] = Random.new(if type(id) == "number" then id * 4111 + 3 else #sheets + 3):NextNumber()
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
local function dress(model: Model, archetype: string, parent: Instance): number
	if not laying and (not StationSnow.snowy(archetype) or StationSnow.performance()) then
		return 0
	end
	local count = 0
	for _, part in model:GetDescendants() do
		checkpoint()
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

function StationSnow.dress(model: Model, archetype: string, parent: Instance): number
	if Tuning.Weather.Enabled then
		job, laying = nil, false
		table.clear(layers)
		table.clear(support)
		table.clear(shadeOf)
		pending = { model = model, archetype = archetype, parent = parent, laid = false }
		sheets, edges, coverNow, coverShown = {}, {}, 0, -1
		return 0
	end
	return dress(model, archetype, parent)
end

-- Maps the stop's slabs onto the tile grid (station-local), for the blanket's ends.
-- the yard slab on each tile, so snow only runs on across a seam onto a slab at the same height: on a
-- stop built up a slope the slabs step and tilt, and a heap or mound carried over a step hung in the air
local cellSlab: { [string]: BasePart } = {}

local function level(slab: BasePart): boolean
	return slab.CFrame.UpVector.Y > 0.998
end

-- `a` and the yard slab on tile `key` lie in one flat plane (no step, neither tilted).
local function sameLevel(a: BasePart, key: string): boolean
	local b: BasePart? = cellSlab[key]
	if not b then
		return false
	end
	if b == a then
		return true
	end
	return level(a)
		and level(b)
		and math.abs((a.Position.Y + a.Size.Y / 2) - (b.Position.Y + b.Size.Y / 2)) < 0.15
end

local function mapGrid(model: Model)
	table.clear(grid)
	table.clear(cellSlab)
	local tops: { BasePart } = {}
	local sum, floors = 0, 0
	for _, part in model:GetDescendants() do
		checkpoint()
		if part:IsA("BasePart") and part.Name == "Top" and part:GetAttribute("SlabId") then
			table.insert(tops, part)
			if part:GetAttribute("SlabKind") == "Floor" then
				local here = frame:PointToObjectSpace(part.Position)
				offX, offZ = here.X % TILE, here.Z % TILE
				sum += part.Position.Y + part.Size.Y / 2
				floors += 1
			end
		end
	end
	yardY = if floors > 0 then sum / floors else frame.Y
	for _, top in tops do
		checkpoint()
		local here = frame:PointToObjectSpace(top.Position)
		local size = top.Size
		local kind = top:GetAttribute("SlabKind")
		local x0, z0 = cellOf(here.X - size.X / 2 + TILE / 2, here.Z - size.Z / 2 + TILE / 2)
		local x1, z1 = cellOf(here.X + size.X / 2 - TILE / 2, here.Z + size.Z / 2 - TILE / 2)
		for ix = x0, math.max(x0, x1) do
			for iz = z0, math.max(z0, z1) do
				grid[`{ix},{iz}`] = if type(kind) == "string" then kind else "Floor"
				if kind == nil or kind == "Floor" then
					cellSlab[`{ix},{iz}`] = top
				end
			end
		end
	end
end

-- A soft heap of snow: a flattened ellipsoid, laid half sunk so only its rounded top shows. Mounds,
-- the blanket's wavy ends and the drifts against walls are all made of these, so nothing reads as a tile.
local function blob(parent: Instance, on: BasePart): BasePart
	local part = Kit.block(parent, Vector3.new(1, 0.1, 1), on.CFrame, SNOW, SOFT_SNOW)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = part
	return part
end

-- Where the yard's blanket ends: a chain of uneven rounded heaps along the edge (a wavy end, never a
-- ruler line), and against a building's wall a run of drifts banked up on it.
local function layEdges(stop: { model: Model, parent: Instance }, quality: boolean)
	-- the grid is already mapped (settle), with the sheltered tiles marked by the laying
	local sides = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
	for _, sheetPart in sheets do
		checkpoint()
		local slab = support[sheetPart]
		if slab == nil or slab:IsA("WedgePart") or slab:GetAttribute("SlabKind") ~= "Floor" then
			continue
		end
		local here = frame:PointToObjectSpace(slab.Position)
		local ix, iz = cellOf(here.X, here.Z)
		local over = slab.CFrame:PointToObjectSpace(sheetPart.Position).Y
		local id = slab:GetAttribute("SlabId")
		local rng = Random.new(if type(id) == "number" then id * 7307 + 41 else 41)
		for _, d in sides do
			local key = `{ix + d[1]},{iz + d[2]}`
			local beside = grid[key]
			if beside == "Floor" and sameLevel(slab, key) then
				continue
			end
			-- a step up or down to the next slab (a yard built up a slope): the heaps stay on this slab
			local step = beside == "Floor"
			local wall = beside == "Foundation"
			-- along the edge (x), up (y), out of the yard toward the neighbour (z), in the station's frame
			local out = Vector3.new(d[1], 0, d[2])
			local along = Vector3.new(d[2], 0, -d[1])
			local edgeAt = Vector3.new(ix * TILE + offX, here.Y, iz * TILE + offZ) + out * (TILE / 2)
			local count = if quality then 3 else 2
			for k = 1, count do
				local t = ((k - 0.5) / count - 0.5) * TILE + (rng:NextNumber() - 0.5) * TILE / count * 0.6
				local length = if wall
					then 7 + rng:NextNumber() * 5
					else TILE / count * (1.8 + rng:NextNumber() * 1.0)
				-- never far past the edge's own ends (a corner heap would stick out into nothing)
				length = math.min(length, 2 * (TILE / 2 + 1 - math.abs(t)))
				local depth = if wall then 3 + rng:NextNumber() * 3 else 1.6 + rng:NextNumber() * 1.8
				local inset = if wall
					then 0
					elseif step then depth / 2 + 0.15
					else 0.2 + rng:NextNumber() * 0.4
				local spot = frame
					* CFrame.fromMatrix(edgeAt + along * t - out * inset, along, Vector3.yAxis, out)
				local part = blob(stop.parent, slab)
				piece(part, slab, "Snow")
				local at = slab.CFrame:ToObjectSpace(spot)
				at = CFrame.new(at.X, 0, at.Z) * (at - at.Position) -- the height is the cover's (settle)
				table.insert(
					edges,
					{
						kind = if wall then "DriftBlob" else "EdgeBlob",
						part = part,
						on = slab,
						at = at,
						w = length,
						l = depth,
						h = 0.45 + rng:NextNumber() * 0.8, -- this heap's share of the cover's height (uneven on purpose)
						d = over,
					} :: Piece
				)
			end
		end
	end
end

-- Low mounds over the blanket, long along the wind, straddling the tiles' seams so the yard reads as
-- one uneven field of snow (Quality four a tile, Performance one). Never over the yard's end.
local function layMounds(stop: { parent: Instance }, quality: boolean)
	local lean = (math.abs(frame.X * 0.37 + frame.Z * 0.11) % 6.283) -- the stop's own wind line
	for _, sheetPart in sheets do
		checkpoint()
		local slab = support[sheetPart]
		if slab == nil or slab:IsA("WedgePart") then
			continue
		end
		local here = frame:PointToObjectSpace(slab.Position)
		local ix, iz = cellOf(here.X, here.Z)
		local over = slab.CFrame:PointToObjectSpace(sheetPart.Position).Y
		local id = slab:GetAttribute("SlabId")
		local rng = Random.new(if type(id) == "number" then id * 3571 + 13 else 13)
		for _ = 1, if quality then 4 else 1 do
			local length = 8 + rng:NextNumber() * 8
			local width = 5 + rng:NextNumber() * 4
			local turn = lean + (rng:NextNumber() - 0.5) * 0.7
			local x = (rng:NextNumber() - 0.5) * TILE
			local z = (rng:NextNumber() - 0.5) * TILE
			-- the mound's reach on each side; it may cross a seam only onto more yard
			local reach = math.max(math.abs(math.cos(turn)) * length, math.abs(math.sin(turn)) * width) / 2
			local fits = true
			for _, d in { { 1, 0, x }, { -1, 0, -x }, { 0, 1, z }, { 0, -1, -z } } do
				local key = `{ix + d[1]},{iz + d[2]}`
				if d[3] + reach > TILE / 2 - 0.3 and (grid[key] ~= "Floor" or not sameLevel(slab, key)) then
					fits = false
				end
			end
			if not fits then
				continue
			end
			local part = blob(stop.parent, slab)
			piece(part, slab, "Snow")
			local spot = frame * CFrame.new(here.X + x, here.Y, here.Z + z) * CFrame.Angles(0, turn, 0)
			local at = slab.CFrame:ToObjectSpace(spot)
			at = CFrame.new(at.X, 0, at.Z) * (at - at.Position)
			table.insert(
				edges,
				{
					kind = "Mound",
					part = part,
					on = slab,
					at = at,
					w = length,
					l = width,
					h = 0.1 + rng:NextNumber() * 0.22, -- studs of rise at full cover (flat: a soft swell, no rim)
					d = over,
				} :: Piece
			)
		end
	end
end

-- Rings spreading where the rain lands on standing water (Quality): a soft dot that widens flat on the
-- surface and fades, driven by how hard it is raining (settle's `rain`).
local ripples: { ParticleEmitter } = {}
local function ripple(on: BasePart, face: Enum.NormalId)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Ripples"
	emitter.Texture = Tuning.Weather.Flake
	emitter.EmissionDirection = face
	emitter.Orientation = Enum.ParticleOrientation.VelocityPerpendicular
	emitter.Speed = NumberRange.new(0.01)
	emitter.Lifetime = NumberRange.new(0.55, 0.9)
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 0.8) })
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(0.6, 0.85),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Color = ColorSequence.new(RIPPLE)
	emitter.LightInfluence = 1
	emitter.LightEmission = 0.1
	emitter.Rate = 0
	emitter.Parent = on
	table.insert(ripples, emitter)
end

-- Puddles in the soaked yard (Quality only): a few flat pools on some tiles, standing water that
-- catches the lamps. Placed by each tile's own id, so every client puts them in the same spots.
local function layPuddles(stop: { model: Model, parent: Instance })
	for _, sheetPart in sheets do
		checkpoint()
		local slab = support[sheetPart]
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
			piece(part, slab, "Puddle")
			part.Reflectance = 0.12
			table.insert(edges, { kind = "Puddle", part = part } :: Piece)
			if pool == 1 then
				-- the pool lies on its side (its axis up): its +X face is the water's surface
				ripple(part, Enum.NormalId.Right)
			end
		end
	end
end

local SOFT = { material = Enum.Material.Snow, collide = false, shadow = false }
local GLASSY = { material = Enum.Material.Ice, collide = false, shadow = false }

local function saturate(x: number): number
	return math.clamp(x, 0, 1)
end

-- Still water at the stop: a part tagged Water, or a dark, flat, upturned pane of glass at the yard's
-- height (TownKit's pond, a trough), open to the sky.
local function findWater(model: Model): { BasePart }
	local found: { BasePart } = {}
	for _, part in model:GetDescendants() do
		checkpoint()
		if not part:IsA("Part") or part.Shape ~= Enum.PartType.Block or part.Name == "Puddle" then
			continue
		end
		if part:GetAttribute("Water") ~= true then
			local s, c = part.Size, part.Color
			if
				part.Material ~= Enum.Material.Glass
				or part.CFrame.UpVector.Y < 0.97
				or s.Y > 0.5
				or math.min(s.X, s.Z) < 1.5
				or (c.R + c.G + c.B) / 3 > 0.3
				or math.abs(part.Position.Y + s.Y / 2 - yardY) > 5
			then
				continue
			end
		end
		if openSky(part.Position + Vector3.new(0, part.Size.Y / 2, 0)) then
			table.insert(found, part)
		end
	end
	return found
end

-- The first snow on each yard tile (Quality): three patches that spread until they meet.
local function layPatches(stop: { parent: Instance })
	for _, sheetPart in sheets do
		checkpoint()
		local slab = support[sheetPart]
		if slab == nil or slab:IsA("WedgePart") then
			continue
		end
		local id = slab:GetAttribute("SlabId")
		local rng = Random.new(if type(id) == "number" then id * 6151 + 29 else 29)
		local over = slab.CFrame:PointToObjectSpace(sheetPart.Position).Y -- the sheet's middle over the slab's
		for i = 1, 3 do
			local x, z = (rng:NextNumber() - 0.5) * TILE * 0.55, (rng:NextNumber() - 0.5) * TILE * 0.55
			local room = 2 * (TILE / 2 - math.max(math.abs(x), math.abs(z))) + 0.6 -- kept on its own tile
			local d = math.min(TILE * (0.3 + rng:NextNumber() * 0.3), room)
			-- a patch is a blob, never a circle: a main pool of snow and two smaller ones run off its edge
			for k = 1, 3 do
				local size, ox, oz = d, 0, 0
				if k > 1 then
					local turn = rng:NextNumber() * math.pi * 2
					size = d * (0.4 + rng:NextNumber() * 0.3)
					ox, oz = math.cos(turn) * d * 0.42, math.sin(turn) * d * 0.42
				end
				local part = Kit.cylinder(stop.parent, 0.05, size, slab.CFrame, SNOW, SOFT)
				piece(part, slab, "Snow")
				table.insert(
					edges,
					{
						kind = "Patch",
						part = part,
						on = slab,
						at = CFrame.new(x + ox, 0, z + oz) * CFrame.Angles(0, 0, math.rad(90)),
						w = size,
						l = over,
						h = slab.Size.Y / 2,
						d = (i - 1) * 3 + k,
					} :: Piece
				)
			end
		end
	end
end

-- Snow on every ledge open to the sky: rounded beads on the narrow ones, caps on the wide ones.
local function layLedges(stop: { model: Model, parent: Instance }, quality: boolean)
	local found: { { part: Part, area: number } } = {}
	for _, part in stop.model:GetDescendants() do
		checkpoint()
		if not part:IsA("Part") or part.Name == "Trim" or part.Shape ~= Enum.PartType.Block then
			continue
		end
		if
			part.Transparency > 0.3
			or NO_LEDGE[part.Material]
			or part.Name == "Snow"
			or part.Name == "Puddle"
			or part:GetAttribute("SlabId") ~= nil
			or part.CFrame.UpVector.Y < 0.97
		then
			continue
		end
		local holder = part.Parent
		if
			holder
			and (
				holder:FindFirstChildOfClass("Humanoid")
				or holder:FindFirstChildOfClass("AnimationController")
			)
		then
			continue -- a body, not a ledge
		end
		local s = part.Size
		local w, l = math.min(s.X, s.Z), math.max(s.X, s.Z)
		if w < 0.25 or w * l < 0.6 or (s.Y < 0.35 and w > 3) then
			continue -- too small to hold snow, or a flat overlay on the ground the blanket covers
		end
		if part.Position.Y + s.Y / 2 < yardY + 0.5 then
			continue
		end
		table.insert(found, { part = part, area = w * l })
	end
	table.sort(found, function(a, b)
		return a.area > b.area
	end)
	local cap = if quality then LEDGE_MAX.Quality else LEDGE_MAX.Performance
	local count = 0
	for _, f in found do
		checkpoint()
		if count >= cap then
			break
		end
		local part = f.part
		local s = part.Size
		if not openSky(part.Position + part.CFrame.UpVector * (s.Y / 2)) then
			continue
		end
		count += 1
		local w, l = math.min(s.X, s.Z), math.max(s.X, s.Z)
		-- the seat: the ledge's top middle, x along its length
		local at = CFrame.new(0, s.Y / 2, 0)
			* (if s.X >= s.Z then CFrame.identity else CFrame.Angles(0, math.rad(90), 0))
		local bead = w < BEAD_WIDE and s.Y > 0.4 * w
		local h = math.min(LEDGE_DEEP, if bead then 0.8 * w else 0.6 * w + 0.1)
		local shape = if bead
			then Kit.cylinder(stop.parent, l - 0.04, w, part.CFrame, SNOW, SOFT)
			else Kit.block(stop.parent, Vector3.new(l - 0.1, 0.05, w - 0.1), part.CFrame, SNOW, SOFT)
		piece(shape, part, "Snow")
		table.insert(
			edges,
			{
				kind = if bead then "Bead" else "Cap",
				part = shape,
				on = part,
				at = at,
				w = w,
				l = l,
				h = h,
				d = s.Y,
			} :: Piece
		)
		if not bead and quality and l >= 2 then
			-- the cap's long edges round over, a soft roll each side
			for _, side in { -1, 1 } do
				local roll = Kit.cylinder(stop.parent, l - 0.16, 0.1, part.CFrame, SNOW, SOFT)
				piece(roll, part, "Snow")
				table.insert(
					edges,
					{
						kind = "CapRoll",
						part = roll,
						on = part,
						at = at * CFrame.new(0, 0, side * (w / 2 - 0.09)),
						w = w,
						l = l,
						h = h,
					} :: Piece
				)
			end
		end
	end
end

-- Along every roof's eave a rounded cornice of snow, and icicles under the high ones (Quality).
local function layEaves(stop: { parent: Instance })
	local icicles = 0
	for _, roof in roofs do
		checkpoint()
		local wedge = roof.wedge
		if wedge.Parent == nil then
			continue
		end
		local s = wedge.Size
		local tilt = CFrame.Angles(-math.atan2(s.Y, s.Z), 0, 0)
		-- the sheet's low end: the tilted frame's -Z runs down the slope
		local at = tilt * CFrame.new(0, roof.lift, -roof.slope / 2 + 0.2)
		local cornice = Kit.cylinder(stop.parent, roof.width - 0.3, EAVE_D[1], wedge.CFrame * at, SNOW, SOFT)
		piece(cornice, wedge, "Snow")
		table.insert(edges, { kind = "Eave", part = cornice, on = wedge, at = at } :: Piece)
		local eave = wedge.CFrame * at
		if eave.Y < yardY + ICICLE_CLEAR then
			continue
		end
		local rng = Random.new(math.floor(math.abs(eave.X * 13 + eave.Z * 7)) + 1)
		local n = math.min(math.floor(roof.width / 2.2), 9)
		for i = 1, n do
			if icicles >= ICICLE_MAX then
				break
			end
			if rng:NextNumber() < 0.3 then
				continue -- gaps: icicles hang in runs, not a comb
			end
			icicles += 1
			local x = (i - (n + 1) / 2) * (roof.width - 1) / n + rng:NextNumber() * 0.6 - 0.3
			local hang = (eave * CFrame.new(x, -EAVE_D[1] / 2, 0)).Position
			local thick = 0.14 + rng:NextNumber() * 0.14
			local part = Kit.block(stop.parent, Vector3.new(thick, 0.2, thick), CFrame.new(hang), ICE, GLASSY)
			part.Reflectance = 0.1
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere -- stretched long: a drop of ice, thick at the root
			mesh.Parent = part
			piece(part, wedge, "Icicle")
			table.insert(
				edges,
				{
					kind = "Icicle",
					part = part,
					on = wedge,
					at = wedge.CFrame:ToObjectSpace(CFrame.new(hang)), -- hangs plumb whatever the roof's turn
					w = thick,
					d = 0.35 + rng:NextNumber() * 0.65,
				} :: Piece
			)
		end
	end
end

-- Ice over still water: the skin, a rim of snow (or rime) round its edge, and on Quality snow blown
-- across it in drifts and a few white cracks.
local function layIce(stop: { model: Model, parent: Instance }, quality: boolean, snowing: boolean)
	for _, water in findWater(stop.model) do
		checkpoint()
		local s = water.Size
		local top = s.Y / 2
		local skin =
			Kit.block(stop.parent, Vector3.new(s.X - 0.04, 0.06, s.Z - 0.04), water.CFrame, ICE, GLASSY)
		skin.Reflectance = 0.18
		piece(skin, water, "Ice")
		local skinPiece: Piece = { kind = "Ice", part = skin, on = water }
		seat(skinPiece, CFrame.new(0, top + 0.042, 0))
		table.insert(edges, skinPiece)
		table.insert(iceSkins, skin)
		local turn = CFrame.Angles(0, math.rad(90), 0)
		local lengths = { s.X, s.X, s.Z, s.Z }
		local seats = {
			CFrame.new(0, top, s.Z / 2),
			CFrame.new(0, top, -s.Z / 2),
			CFrame.new(s.X / 2, top, 0) * turn,
			CFrame.new(-s.X / 2, top, 0) * turn,
		}
		for k, at in seats do
			local length = lengths[k] + 0.3
			local rim = Kit.cylinder(stop.parent, length, 0.3, water.CFrame * at, SNOW, SOFT)
			piece(rim, water, "Snow")
			table.insert(edges, { kind = "IceRim", part = rim, on = water, at = at, l = length } :: Piece)
		end
		if not quality then
			continue
		end
		local rng = Random.new(math.floor(math.abs(water.Position.X * 31 + water.Position.Z * 17)) + 5)
		local lean = rng:NextNumber() * math.pi * 2 -- the wind banks the snow toward one side of the ice
		local short = math.min(s.X, s.Z)
		if snowing then
			for i = 1, 5 do
				local d = short * (0.22 + rng:NextNumber() * 0.26)
				local x = math.clamp(
					math.cos(lean) * s.X * 0.22 + (rng:NextNumber() - 0.5) * s.X * 0.6,
					-s.X / 2 + d / 2,
					s.X / 2 - d / 2
				)
				local z = math.clamp(
					math.sin(lean) * s.Z * 0.22 + (rng:NextNumber() - 0.5) * s.Z * 0.6,
					-s.Z / 2 + d / 2,
					s.Z / 2 - d / 2
				)
				local drift = Kit.cylinder(stop.parent, 0.04, d, water.CFrame, SNOW, SOFT)
				piece(drift, water, "Snow")
				local p: Piece = { kind = "IceSnow", part = drift, on = water, w = d }
				seat(p, CFrame.new(x, top + 0.09 + i * 0.004, z) * CFrame.Angles(0, 0, math.rad(90)))
				table.insert(edges, p)
			end
		end
		for _ = 1, rng:NextInteger(4, 7) do
			local len = math.min(1 + rng:NextNumber() * 4, short * 0.8)
			local reach = math.max(math.min(s.X, s.Z) / 2 - len / 2, 0)
			local crack = Kit.block(stop.parent, Vector3.new(len, 0.03, 0.06), water.CFrame, CRACK, GLASSY)
			piece(crack, water, "Crack")
			local p: Piece = { kind = "Crack", part = crack, on = water }
			seat(
				p,
				CFrame.new(
					(rng:NextNumber() * 2 - 1) * reach,
					top + 0.074,
					(rng:NextNumber() * 2 - 1) * reach
				) * CFrame.Angles(0, rng:NextNumber() * math.pi, 0)
			)
			table.insert(edges, p)
		end
	end
end

-- Every still water at the stop ripples in the rain too (Quality).
local function rippleWater(stop: { model: Model })
	for _, water in findWater(stop.model) do
		checkpoint()
		ripple(water, Enum.NormalId.Top)
	end
end

-- The ice skins over still water at the docked stop (WeatherSound creaks them).
function StationSnow.ice(): { BasePart }
	return iceSkins
end

local function prepare(stop: Stop, wet: boolean, frost: boolean, quality: boolean)
	laying, yardOnly = true, wet
	table.clear(roofs)
	table.clear(iceSkins)
	table.clear(ripples)
	if wet and not quality then
		laying = false
		return
	end
	mapGrid(stop.model)

	dress(stop.model, stop.archetype, stop.parent)
	laying = false
	if wet then
		-- no film: a see-through layer over the paving never read as wet in Studio, so the sheets
		-- only find the yard tiles for the puddles and go (a wet look on the paving itself needs a
		-- material variant)
		if quality then
			layPuddles(stop)
			rippleWater(stop)
		end
		for _, part in sheets do
			checkpoint()
			part:Destroy()
		end
		table.clear(sheets)
	else
		layLedges(stop, quality)
		layIce(stop, quality, not frost)
		layEdges(stop, quality)
		layMounds(stop, quality)
		if quality then
			if PATCHES and not frost then
				layPatches(stop)
			end
			layEaves(stop)
		end
	end
end

local function display(amount: number, look: string)
	local frost, wet = look == "Frost", look == "Wet"
	local quality = not StationSnow.performance()
	coverShown, lookShown = amount, look
	if wet then
		local pools = 1 - 0.5 * saturate((amount - 0.3) / 0.5)
		for _, edge in edges do
			checkpoint()
			if edge.kind == "Puddle" and edge.part.Parent then
				edge.part.Transparency = pools
			end
		end
		return
	end
	local a = amount
	local transparency = if frost
		then math.clamp(1 - 1.8 * a, 0.35, 1)
		elseif quality and PATCHES then 1 - saturate(
			(a - SHEET_FROM[1]) / (SHEET_FROM[2] - SHEET_FROM[1])
		)
		else 1 - saturate((a - BARE_UNTIL[1]) / (BARE_UNTIL[2] - BARE_UNTIL[1]))
	local thick = if frost then THICK * 0.5 else THICK + (DEEP - THICK) * a
	local base = if frost then FROST else SNOW
	for _, part in sheets do
		checkpoint()
		if part.Parent then
			part.Transparency = transparency
			part.Color = base -- one white: a per-tile tint drew the tiles' squares
			part.Size = Vector3.new(part.Size.X, thick, part.Size.Z)
		end
	end
	-- what a ledge holds: snow mounds with the cover, frost is a white rime on top
	local rise = if frost then 0.03 else LEDGE_DEEP * saturate(a / 0.85) ^ 0.8
	local ledgeShow = if frost then 0.35 elseif a < 0.02 then 1 else 0
	local ice = if frost then 1 - 0.55 * saturate(a / 0.3) else 1 - 0.8 * saturate(a / 0.2)
	local icicleGrow = if frost then 0.35 * saturate(a / 0.6) else saturate((a - 0.35) / 0.5)
	for _, edge in edges do
		checkpoint()
		local part = edge.part
		if part.Parent == nil then
			continue
		end
		local kind = edge.kind
		if kind == "Mound" or kind == "EdgeBlob" or kind == "DriftBlob" then
			local share, over = edge.h or 1, edge.d or 0
			local heap = if kind == "Mound"
				then (if frost then 0 else share * a)
				elseif kind == "EdgeBlob" then thick * (if frost then 1.2 else 1.3 * share)
				else (if frost then 0.05 else (DRIFT[1] + (DRIFT[2] - DRIFT[1]) * a) * share)
			-- the heaps along the edges and walls are solid from the first flakes; mounds come with the blanket
			part.Transparency = if heap < 0.02 then 1 elseif kind == "Mound" or frost then transparency else 0
			part.Color = base
			part.Size = Vector3.new(edge.w or 4, math.max(2 * heap, 0.04), edge.l or 3)
			-- mounds sit on the blanket's top; heaps round its end from its middle
			local y = if kind == "Mound" then over + thick / 2 - 0.03 else over
			seat(edge, CFrame.new(0, y, 0) * (edge.at or CFrame.identity))
		elseif kind == "Patch" then
			if a >= PATCH_UNTIL then
				part:Destroy() -- the blanket has them now
				continue
			end
			local w, over, slabTop, i = edge.w or 1, edge.l or 0, edge.h or 0, edge.d or 1
			local d = w * (0.25 + 0.85 * saturate(a / 0.45))
			-- just under the blanket's top: shown while the blanket is see-through, then sunk into it
			local patchTop = over + thick / 2 - 0.004 - i * 0.002
			local len = patchTop - slabTop + 0.02
			-- a first dusting is thin: the paving shows through it, and it whitens as it builds
			part.Transparency = if a > 0.005 then 0.5 - 0.4 * saturate(a / 0.4) else 1
			part.Color = Kit.jitter(base, 0.03, (i * 0.37) % 1)
			part.Size = Vector3.new(len, d, d)
			seat(edge, CFrame.new(0, patchTop - len / 2, 0) * (edge.at or CFrame.identity))
		elseif kind == "Cap" or kind == "CapRoll" or kind == "Bead" then
			local h, w, l = edge.h or 0.2, edge.w or 1, edge.l or 1
			local r = math.min(rise, h)
			part.Transparency = ledgeShow
			part.Color = base
			if kind == "Cap" then
				r = math.max(r, 0.02)
				part.Size = Vector3.new(l - 0.1, r, w - 0.1)
				seat(edge, (edge.at or CFrame.identity) * CFrame.new(0, r / 2 + 0.01, 0))
			elseif kind == "CapRoll" then
				part.Transparency = if r < 0.06 then 1 else ledgeShow
				part.Size = Vector3.new(l - 0.16, math.max(r, 0.06), math.max(r, 0.06))
				seat(edge, (edge.at or CFrame.identity) * CFrame.new(0, r / 2 + 0.01, 0))
			else
				-- a bead as wide as the ledge, sunk so it never shows under it
				local d = math.min(w * 1.06, r + 0.92 * (edge.d or w))
				part.Size = Vector3.new(l - 0.04, d, d)
				seat(edge, (edge.at or CFrame.identity) * CFrame.new(0, r - d / 2 + 0.01, 0))
			end
		elseif kind == "Eave" then
			local d = if frost then 0.12 else EAVE_D[1] + (EAVE_D[2] - EAVE_D[1]) * a
			part.Transparency = if frost then 0.35 elseif a < 0.05 then 1 else 0
			part.Color = base
			part.Size = Vector3.new(part.Size.X, d, d)
			seat(edge, (edge.at or CFrame.identity) * CFrame.new(0, d * 0.15, 0))
		elseif kind == "Icicle" then
			local len = (ICICLE_LEN[1] + (ICICLE_LEN[2] - ICICLE_LEN[1]) * icicleGrow) * (edge.d or 1)
			part.Transparency = if icicleGrow <= 0 then 1 else 0.22
			part.Size = Vector3.new(edge.w or 0.2, len, edge.w or 0.2)
			seat(edge, (edge.at or CFrame.identity) * CFrame.new(0, -len / 2 + 0.1, 0))
		elseif kind == "Ice" then
			part.Transparency = ice
		elseif kind == "Crack" then
			part.Transparency = math.max(ice, 0.3)
		elseif kind == "IceRim" then
			local d = if frost then 0.12 + 0.18 * a else 0.3 + 0.7 * a
			part.Transparency = if frost then 0.25 elseif a < 0.03 then 1 else 0
			part.Color = base
			part.Size = Vector3.new(edge.l or part.Size.X, d, d)
		elseif kind == "IceSnow" then
			local d = (edge.w or 1) * saturate((a - 0.15) / 0.6)
			part.Transparency = if d < 0.2 then 1 else 0
			part.Size = Vector3.new(0.04, math.max(d, 0.2), math.max(d, 0.2))
		end
	end
end

-- The weather on the docked stop's ground: `amount` 0..1 (Logic/Weather.cover, or how soaked the
-- ground is), `look` what lies: "Snow", "Frost" (hoarfrost) or "Wet" (a rain-dark sheen and puddles);
-- `rain` 0..1 how hard it is raining now (rings on the water).
function StationSnow.settle(amount: number, look: string?, rain: number?)
	coverNow, lookNow = amount, look
	local stop = pending
	if stop == nil then
		return
	elseif stop.model.Parent == nil then
		job, laying = nil, false
		table.clear(layers)
		table.clear(support)
		table.clear(shadeOf)
		pending, sheets, edges, coverNow = nil, {}, {}, 0
		table.clear(roofs)
		table.clear(iceSkins)
		table.clear(ripples)
		return
	end
	follow()
	if look == nil then
		return
	end
	local frost, wet = look == "Frost", look == "Wet"
	local quality = not StationSnow.performance()
	if not stop.laid then
		if amount <= 0 then
			return
		end
		stop.laid = true
		-- rain lays nothing on the roofs; snow lies on them on every setting (Performance without eaves)
		local target = stop
		job = coroutine.create(function()
			prepare(target, wet, frost, quality)
			display(coverNow, lookNow or "Snow")
		end)
	elseif not job and (math.abs(amount - coverShown) >= Tuning.Weather.CoverStep or look ~= lookShown) then
		local kind = look
		job = coroutine.create(function()
			display(amount, kind)
		end)
	end
	local work = job
	if work then
		frame = stop.model:GetPivot()
		deadline = os.clock() + 0.002
		local ok, reason = coroutine.resume(work)
		if ok and coroutine.status(work) ~= "dead" then
			return
		end
		job, laying = nil, false
		if not ok then
			error(reason)
		end
	end
	if wet then
		local falling = math.clamp(rain or 0, 0, 1)
		for _, emitter in ripples do
			emitter.Rate = 7 * falling
		end
	end
end

return StationSnow

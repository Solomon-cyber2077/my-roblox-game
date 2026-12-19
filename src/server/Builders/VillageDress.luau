--!strict
--[[
	The station remake (B12): dresses a remade stop (Tuning.StationRemake) as a dead village in the
	Blender village kit (Config/VillageKit), over the station StationBuilder has already built.

	Nothing players touch moves. The yard's slabs keep their size and collision and only change surface
	(Logic/VillageGround: worn paths, cobbles round the buildings, rough grass, mud). Every kit piece is a
	non-colliding, non-queried MeshPart welded to its slab: sash windows, boarding, door cases and the
	roofs' slates or iron replace the primitives they cover (BuildingBuilder names them: Sill, Lintel,
	Mullion, Board, ChimneyPot), so both graphics settings draw about as many parts as before; quoins,
	gutters, downpipes and weeds are Detail (Quality only). No life anywhere: dark rooms, boarded
	windows, gardens gone to grass (intent I-1, I-2).

	Trees and cover (step 4): each layout tree keeps its trunk's collider exactly where it was (unseen) and is
	drawn as one of the kit's dead or dying trees fitted to that trunk. Garden hedges and bramble thickets
	are sight-only cover: their meshes and the boxes inside them never collide, so players walk through,
	but the boxes sit in Tuning.SightCover's collision group, which only a Hollow's eyes see
	(HollowService). Saplings are Quality only. Every tree, hedge and thicket has a lighter phone version
	drawn in its place under Performance, so what changes play shows on every device. The stalking grounds
	(Logic/VillageGround.grounds) add clusters of the same kind of cover out on the rough grass: dead trees,
	thickets, brash heaps and small ruined structures, each with its Lite and its sight boxes.

	Plugins cannot write MeshId, so the meshes are made here from their ids (AssetService), once, at
	server start (Preload). No mesh id, a failed load or a headless build (the Lune audit): `has` says no,
	nothing is placed and nothing is removed, so the stop is as it was.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Buildings = require(Shared.Config.Buildings)
local Config = require(Shared.Config.VillageKit)
local Tuning = require(Shared.Config.Tuning)
local Stations = require(Shared.Config.Stations)
local WovenConfig = require(Shared.Config.Woven)
local VillageGround = require(Shared.Logic.VillageGround)
local Kit = require(Shared.Visual.Kit)

local VillageDress = {}

-- set by the Lune export (.lune/visibility) to dress a stop with the switch off
VillageDress.force = false :: boolean

local templates: { [string]: MeshPart? } = {}

-- `part` (optional): one of Tuning.StationRemake.Parts, which must be on as well.
-- A woven twin (Config/Woven) takes its base's switch and turns its own parts on (Logic/Woven.part).
function VillageDress.enabled(archetype: string, part: string?): boolean
	local cfg = Tuning.StationRemake
	if not ((cfg.Enabled or VillageDress.force) and cfg.Archetypes[Stations.baseOf(archetype)] == true) then
		return false
	end
	return part == nil
		or cfg.Parts[part] == true
		or (Stations.isTwin(archetype) and WovenConfig.Parts[part] == true)
end

-- Whether a piece is needed by the parts that are on: with only the trees and cover on, only the
-- pieces on the tree atlas load. Woven twins (Config/Woven, when on) add their own parts.
local function needed(piece: any): boolean
	local parts = Tuning.StationRemake.Parts
	local twin = WovenConfig.Enabled and (WovenConfig.Parts.Yard == true or WovenConfig.Parts.Grounds == true)
	return parts.Buildings or parts.Yard or parts.Grounds or twin or piece.atlas == "Trees"
end

-- Loads every piece that has a mesh id. Yields; call it from a spawned thread.
function VillageDress.Preload()
	if not Tuning.StationRemake.Enabled then
		return
	end
	local ok, AssetService = pcall(function()
		return game:GetService("AssetService")
	end)
	if not ok or AssetService == nil then
		return
	end
	for name, piece in Config.Pieces do
		local id = piece.meshId
		if id and not templates[name] and needed(piece) then
			local loaded, mesh = pcall(function()
				return (AssetService :: any):CreateMeshPartAsync(`rbxassetid://{id}`)
			end)
			if loaded and mesh then
				mesh.Name = name
				mesh.Color = Color3.new(1, 1, 1)
				mesh.Material = Enum.Material.SmoothPlastic
				local atlas = if piece.atlas == "Trees" then Config.TreeAtlas else Config.Atlas
				mesh.TextureID = if atlas then `rbxassetid://{atlas}` else ""
				mesh.Anchored = false
				mesh.CanCollide = false
				mesh.CanQuery = false
				mesh.CanTouch = false
				mesh.CastShadow = name:sub(1, 5) ~= "Weeds"
				templates[name] = mesh
			else
				warn(`VillageDress: {name} ({id}) did not load: {mesh}`)
			end
		end
	end
end

-- Whether a piece can be placed (its mesh has loaded).
function VillageDress.has(name: string): boolean
	return templates[name] ~= nil
end

--[[
	Places a piece with its anchor at `anchor` (see Config/VillageKit), each axis scaled by `scale`
	(actual / drawn), welded to `base`. Returns the mesh, or nil when the piece is not loaded.
]]
function VillageDress.place(
	name: string,
	parent: Instance,
	anchor: CFrame,
	scale: Vector3,
	base: BasePart
): MeshPart?
	local template = templates[name]
	if not template then
		return nil
	end
	local def = Config.Pieces[name]
	local mesh = template:Clone()
	mesh.Size = Vector3.new(def.size[1] * scale.X, def.size[2] * scale.Y, def.size[3] * scale.Z)
	local cf = anchor * CFrame.new(def.centre[1] * scale.X, def.centre[2] * scale.Y, def.centre[3] * scale.Z)
	mesh.CFrame = if Config.ImportTurn then cf * CFrame.Angles(0, math.pi, 0) else cf
	if def.detail then
		mesh:AddTag("Detail")
	elseif def.fallback then
		mesh:AddTag("DetailFallback")
	end
	mesh.Parent = parent
	Kit.weld(mesh, base)
	return mesh
end

--[[
	One layout tree (its prop model `piece`, built at `frame` and welded to `base`), drawn as a kit tree:
	the quality tree and its phone version fitted to the trunk's own diameter and height, every collider
	left where it is (unseen), the rest of the old tree (limbs, roots, crown) gone. A tree whose kit pieces
	have not loaded is left as it is.
]]
function VillageDress.tree(kind: string, piece: Model, frame: CFrame, base: BasePart, seed: number)
	local choices = Tuning.StationRemake.Trees[kind]
	if choices == nil then
		return
	end
	local rng = Random.new(seed)
	local name = choices[rng:NextInteger(1, #choices)]
	local lite: string? = if Config.Pieces[name .. "Lite"] then name .. "Lite" else nil
	if not VillageDress.has(name) then
		return
	end
	-- the trunk: the widest upright cylinder (Kit.post lays a cylinder's axis along its X)
	local trunk: BasePart? = nil
	for _, part in piece:GetDescendants() do
		if
			part:IsA("Part")
			and part.Shape == Enum.PartType.Cylinder
			and math.abs(part.CFrame.RightVector.Y) > 0.9
			and (trunk == nil or part.Size.Y > (trunk :: BasePart).Size.Y)
		then
			trunk = part
		end
	end
	local axis: Vector3, diameter: number, height: number
	local kept: BasePart = nil :: any -- the trunk's collider, which stays (unseen) and carries the perches
	if trunk then
		axis = if trunk.CFrame.RightVector.Y > 0 then trunk.CFrame.RightVector else -trunk.CFrame.RightVector
		diameter, height = trunk.Size.Y, trunk.Size.X
		kept = trunk
	else
		-- a dead tree's trunk is a tall colliding block standing on its Y
		local block: BasePart? = nil
		for _, part in piece:GetDescendants() do
			if
				part:IsA("Part")
				and part.Shape == Enum.PartType.Block
				and part.CanCollide
				and math.abs(part.CFrame.UpVector.Y) > 0.9
				and part.Size.Y > 3 * part.Size.X
				and (block == nil or part.Size.Y > (block :: BasePart).Size.Y)
			then
				block = part
			end
		end
		if block == nil then
			return
		end
		axis = if block.CFrame.UpVector.Y > 0 then block.CFrame.UpVector else -block.CFrame.UpVector
		diameter, height = block.Size.X, block.Size.Y
		kept = block
	end
	for _, part in piece:GetDescendants() do
		if part:IsA("BasePart") then
			if part.CanCollide or part.CanQuery then
				part.Transparency = 1
			else
				part:Destroy() -- limbs, roots and the crown (a crown still loading finds its balls gone)
			end
		end
	end
	local def = Config.Pieces[name]
	local across = diameter / def.drawn[1]
	local up = math.clamp(height / def.drawn[2], across * 0.85, across * 1.2)
	-- at the trunk's foot, standing along its axis (a leaning trunk leans the whole tree), turned at random
	local side = (frame.RightVector - axis * frame.RightVector:Dot(axis)).Unit
	local anchor = CFrame.fromMatrix(frame.Position, side, axis)
		* CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0)
	local scale = Vector3.new(across, up, across)
	VillageDress.place(name, piece, anchor, scale, base)
	if lite then
		VillageDress.place(lite, piece, anchor, scale, base)
	end
	-- perches for the crows (StationLife): high branch tips, on the kept trunk so they move with the stop
	local centre = Vector3.new(def.centre[1], def.centre[2], def.centre[3]) * scale
	-- an Elm's visible trunk is not its collider and has gone: its perches hang on the slab instead
	local host: BasePart = if kept.Parent then kept else base
	local tips: { { number } } = def.perch or {}
	for _, q in tips do
		local at = Vector3.new(q[1], q[2], q[3]) * scale
		if Config.ImportTurn then -- the mesh is turned half round its centre; its tips with it
			at = Vector3.new(2 * centre.X - at.X, at.Y, 2 * centre.Z - at.Z)
		end
		local perch = Instance.new("Attachment")
		perch.Name = "Perch"
		perch.CFrame = host.CFrame:ToObjectSpace(anchor * CFrame.new(at))
		perch.Parent = host
	end
end

-- An invisible box that stops a Hollow's eyes and nothing else (Tuning.SightCover).
local function sightBox(parent: Instance, cf: CFrame, size: Vector3, base: BasePart)
	local box = Instance.new("Part")
	box.Name = "SightCover"
	box.Size = size
	box.CFrame = cf
	box.Transparency = 1
	box.CastShadow = false
	box.CanCollide = false
	box.CanTouch = false
	box.CanQuery = true
	box.Massless = true
	box.Anchored = false
	box.CollisionGroup = Tuning.SightCover.Group
	box:AddTag(Tuning.SightCover.Group)
	pcall(function() -- Hollows' paths go straight through it
		local modifier = Instance.new("PathfindingModifier")
		modifier.PassThrough = true
		modifier.Parent = box
	end)
	box.Parent = parent
	Kit.weld(box, base)
end

-- One piece of cover with its phone version and its sight boxes (identical on both), welded to its slab.
local function placeCover(
	folder: Instance,
	spot: any,
	slabAt: (number, number) -> BasePart?,
	L: (number, number, number) -> CFrame
)
	local base = slabAt(spot.x, spot.z)
	local def = Config.Pieces[spot.piece]
	if base and def and VillageDress.has(spot.piece) then
		local anchor = L(spot.x, 0, spot.z) * CFrame.Angles(0, math.rad(spot.yaw), 0)
		local scale = if spot.piece == "Hedge"
			then Vector3.new(spot.length / def.drawn[1], 1, 1)
			else Vector3.one * spot.scale
		VillageDress.place(spot.piece, folder, anchor, scale, base)
		local lite = spot.piece .. "Lite"
		if Config.Pieces[lite] then
			VillageDress.place(lite, folder, anchor, scale, base)
		end
		local boxes: { { number } } = def.cover or {}
		for _, b in boxes do
			sightBox(
				folder,
				anchor * CFrame.new(b[1] * scale.X, b[2] * scale.Y, b[3] * scale.Z),
				Vector3.new(b[4] * scale.X, b[5] * scale.Y, b[6] * scale.Z),
				base
			)
		end
	end
end

-- The yard's overgrowth (Logic/VillageGround.cover: hedges, thickets and saplings), then the stalking
-- grounds' clusters out on the rough grass (VillageGround.grounds), which keep clear of it.
local function cover(
	plan: any,
	model: Model,
	ground: any,
	slabAt: (number, number) -> BasePart?,
	L: (number, number, number) -> CFrame,
	withGrounds: boolean,
	breathe: (() -> ())?
)
	local folder = Kit.model("Overgrowth", model)
	local spots = VillageGround.cover(plan, ground)
	for _, spot in spots do
		placeCover(folder, spot, slabAt, L)
	end
	if not withGrounds then
		return
	end
	local grounds = Kit.model("Grounds", model)
	for _, spot in VillageGround.grounds(plan, ground, spots, breathe) do
		placeCover(grounds, spot, slabAt, L)
	end
end

-- Takes away the primitives a piece now covers. Anything players or Hollows could touch stays where it
-- is, only unseen, so collision is exactly as before; the rest goes, which keeps the part count down.
local function removeNamed(model: Instance, names: { [string]: boolean })
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and names[part.Name] then
			if part.CanCollide or part.CanQuery then
				part.Transparency = 1
			else
				part:Destroy()
			end
		end
	end
end

-- the frame on a wall's outer face at local (x, y, z) of a building, its +Z out of the wall
local function onWall(frame: CFrame, axis: string, outward: number, x: number, y: number, z: number): CFrame
	local yaw = if axis == "X"
		then (if outward > 0 then 0 else math.pi)
		else (if outward > 0 then math.pi / 2 else -math.pi / 2)
	local face = Buildings.Wall / 2
	local px = x + (if axis == "Z" then outward * face else 0)
	local pz = z + (if axis == "X" then outward * face else 0)
	return frame * CFrame.new(px, y, pz) * CFrame.Angles(0, yaw, 0)
end

-- One building: its plan, its model, its origin frame (floor level, -Z toward the platform) and the slab
-- part it stands on. Mirrors BuildingBuilder's own roof and chimney arithmetic.
function VillageDress.building(plan: any, model: Model, frame: CFrame, base: BasePart, seed: number)
	local def = Buildings.Defs[plan.kind]
	if def.layout == "House" then
		return -- the town plan's walk-in houses have no village dressing (their roof is not a station's)
	end
	local rng = Random.new((seed * 31 + 7) % 2147483647)
	local ox, oz, H = plan.outerX, plan.outerZ, plan.height
	local function at(x: number, y: number, z: number): CFrame
		return frame * CFrame.new(x, y, z)
	end

	-- the architecture pass (step 6): what this kind gets, if anything (Config/VillageKit.Style)
	local style: { [string]: any } = Config.Style[plan.kind] or {}

	-- windows: the sash over every one, boards over the boarded. The public buildings' sashes sit in
	-- dressed surrounds, the chapel's are lancets, the shop's front ones display windows (its boards nailed
	-- over the glass), and the signal cabin's upper ones are under its glazed screen (all but the escape).
	local sash = Config.SashFor[plan.kind]
		or (if style.chapel then "Lancet" elseif style.dressed then "SashDressed" else "Sash")
	if not VillageDress.has(sash) then
		sash = "Sash"
	end
	if VillageDress.has(sash) then
		removeNamed(model, { Sill = true, Lintel = true, Mullion = true })
		for _, window in plan.windows do
			local upper = window.y0 > H
			local piece = sash
			if style.shop and window.axis == "X" and window.outward < 0 and not upper then
				piece = if VillageDress.has("DisplayWindow") then "DisplayWindow" else sash
			end
			if style.cabin and upper and window.width < 4.5 and VillageDress.has("CabinScreen") then
				continue
			end
			local anchor = onWall(frame, window.axis, window.outward, window.x, window.y0, window.z)
			local d = Config.Pieces[piece].drawn
			local scale = Vector3.new(window.width / d[1], (window.y1 - window.y0) / d[2], 1)
			VillageDress.place(piece, model, anchor, scale, base)
			if window.glass == "Boarded" and VillageDress.has("Boards") then
				if piece == "DisplayWindow" then
					local over = Vector3.new(scale.X * 1.35, scale.Y * 1.12, 1)
					VillageDress.place("Boards", model, anchor * CFrame.new(0, 0, 0.25), over, base)
				else
					VillageDress.place("Boards", model, anchor, scale, base)
				end
			end
		end
		if VillageDress.has("Boards") then
			removeNamed(model, { Board = true })
		end
	end

	-- ground-floor doors to the outside: a stone case and a worn step. The front door (the -Z wall's) of a
	-- public building gets a pilastered case, the chapel's a pointed one, a works building's the timber
	-- frame and hanging doors; the shop's doors and a works building's other doors a plain timber frame.
	for _, door in plan.doors do
		if door.exterior and door.y < 1 then
			local front = door.axis == "X" and door.outward < 0
			local piece = "DoorCase"
			if style.shop then
				piece = "DoorTimber"
			elseif front and style.grand then
				piece = "DoorGrand"
			elseif front and style.chapel then
				piece = "DoorGothic"
			elseif style.shed then
				piece = if front then "ShedDoor" else "DoorTimber"
			end
			if not VillageDress.has(piece) then
				piece = "DoorCase"
			end
			if VillageDress.has(piece) then
				local d = Config.Pieces[piece].drawn
				local anchor = onWall(frame, door.axis, door.outward, door.x, door.y, door.z)
				VillageDress.place(
					piece,
					model,
					anchor,
					Vector3.new(door.width / d[1], Buildings.DoorHeight / d[2], 1),
					base
				)
			end
		end
	end

	-- quoins at a brick building's corners (the back ones up to the upper storey's eaves); rusticated ones,
	-- cut with deep V joints, at a stone or rendered building's that has them (Style.rustic)
	local quoin = if def.wallMaterial == "Brick" then "Quoin" elseif style.rustic then "QuoinRustic" else nil
	if quoin and VillageDress.has(quoin) then
		local upper = plan.upper
		for _, c in { { 1, 1, 0 }, { -1, -1, math.pi }, { 1, -1, math.pi / 2 }, { -1, 1, -math.pi / 2 } } do
			local height = if upper and c[2] > 0 then upper.top + 1 else H
			local anchor = at(c[1] * ox, 0, c[2] * oz) * CFrame.Angles(0, c[3], 0)
			VillageDress.place(
				quoin,
				model,
				anchor,
				Vector3.new(1, height / Config.Pieces[quoin].drawn[2], 1),
				base
			)
		end
	end

	-- along each wall's top, over the ceiling slab's pale edge (and the upper storey's): a stone band, or on
	-- the public buildings a moulded cornice (mitred round the corners), or on the works a brick eaves course
	local eaves = if style.cornice and VillageDress.has("Cornice")
		then "Cornice"
		elseif style.corbel and VillageDress.has("Corbel") then "Corbel"
		else "Band"
	if VillageDress.has(eaves) then
		local upper = plan.upper
		local run = Config.Pieces[eaves].drawn[1]
		-- how far a run sits below the wall's top, and how far a front or back run carries past the corner
		local drop = if eaves == "Cornice" then 0.85 elseif eaves == "Corbel" then 1.0 else 0
		local past = if eaves == "Cornice" then 0 elseif eaves == "Corbel" then 0.6 else 0.6
		local function band(axis: string, outward: number, fixed: number, a0: number, a1: number, y: number)
			if axis == "X" then
				a0, a1 = a0 + 0.6 - past, a1 - 0.6 + past
			end
			local n = math.max(1, math.floor((a1 - a0) / run + 0.5))
			local len = (a1 - a0) / n
			for i = 1, n do
				local mid = a0 + (i - 0.5) * len
				local anchor = if axis == "X"
					then onWall(frame, "X", outward, mid, y - drop, fixed - outward * Buildings.Wall / 2)
					else onWall(frame, "Z", outward, fixed - outward * Buildings.Wall / 2, y - drop, mid)
				VillageDress.place(eaves, model, anchor, Vector3.new(len / run, 1, 1), base)
				if eaves == "Cornice" then
					VillageDress.place("CorniceLite", model, anchor, Vector3.new(len / run, 1, 1), base)
				end
			end
		end
		if eaves == "Cornice" then
			-- the mitred corners: the front two at the front wall's top, the back two at the back wall's
			for _, c in { { 1, 1, 0 }, { -1, -1, math.pi }, { 1, -1, math.pi / 2 }, { -1, 1, -math.pi / 2 } } do
				local y = (if upper and c[2] > 0 then upper.top else H) - drop
				local anchor = at(c[1] * ox, y, c[2] * oz) * CFrame.Angles(0, c[3], 0)
				VillageDress.place("CorniceCorner", model, anchor, Vector3.one, base)
				VillageDress.place("CorniceCornerLite", model, anchor, Vector3.one, base)
			end
		end
		band("X", -1, -oz, -ox - 0.6, ox + 0.6, H)
		band("X", 1, oz, -ox - 0.6, ox + 0.6, if upper then upper.top else H)
		for _, side in { -1, 1 } do
			if upper then
				local back = upper.south - Buildings.Wall / 2
				band("Z", side, side * ox, -oz, back, H)
				band("Z", side, side * ox, back, oz, upper.top)
			else
				band("Z", side, side * ox, -oz, oz, H)
			end
		end
	end

	-- the stretches of a wall's length [a0, a1] clear of its ground-floor doors (and `margin` either side)
	local function clear(
		axis: string,
		outward: number,
		a0: number,
		a1: number,
		margin: number
	): { { number } }
		local cuts: { { number } } = {}
		for _, door in plan.doors do
			if door.exterior and door.y < 1 and door.axis == axis and door.outward == outward then
				local spot = if axis == "X" then door.x else door.z
				table.insert(cuts, { spot - door.width / 2 - margin, spot + door.width / 2 + margin })
			end
		end
		table.sort(cuts, function(a, b)
			return a[1] < b[1]
		end)
		local runs: { { number } } = {}
		local from = a0
		for _, c in cuts do
			if c[1] > from then
				table.insert(runs, { from, math.min(c[1], a1) })
			end
			from = math.max(from, c[2])
		end
		if a1 > from then
			table.insert(runs, { from, a1 })
		end
		return runs
	end
	-- a piece drawn `run` long laid along a wall's face from a0 to a1 at height y, cut into about that
	-- length; its phone version (`lite`) beside it
	local function lay(
		name: string,
		axis: string,
		outward: number,
		a0: number,
		a1: number,
		y: number,
		lite: string?
	)
		if a1 - a0 < 1 or not VillageDress.has(name) then
			return
		end
		local run = Config.Pieces[name].drawn[1]
		local n = math.max(1, math.floor((a1 - a0) / run + 0.5))
		local len = (a1 - a0) / n
		local inset = outward * ((if axis == "X" then oz else ox) - Buildings.Wall / 2)
		for i = 1, n do
			local mid = a0 + (i - 0.5) * len
			local anchor = if axis == "X"
				then onWall(frame, "X", outward, mid, y, inset)
				else onWall(frame, "Z", outward, inset, y, mid)
			VillageDress.place(name, model, anchor, Vector3.new(len / run, 1, 1), base)
			if lite then
				VillageDress.place(lite, model, anchor, Vector3.new(len / run, 1, 1), base)
			end
		end
	end
	local sides: { { axis: string, outward: number } } = {
		{ axis = "X", outward = -1 },
		{ axis = "X", outward = 1 },
		{ axis = "Z", outward = -1 },
		{ axis = "Z", outward = 1 },
	}

	-- a stone plinth along the walls' foot, stopping short of the door cases
	if style.plinth then
		for _, s in sides do
			local half = if s.axis == "X" then ox + 0.42 else oz
			for _, r in clear(s.axis, s.outward, -half, half, 1.5) do
				lay("Plinth", s.axis, s.outward, r[1], r[2], 0)
			end
		end
	end

	-- a parapet round a flat roof: on the front and back walls corner to corner, the sides between them
	if def.roofStyle ~= "Pitched" and style.parapet then
		local stone = style.parapet == "ParapetStone"
		local y = if stone then H + 1.1 else H + 1.05
		local reach = if stone then 0 else 0.5
		for _, s in sides do
			if s.axis == "X" then
				lay(style.parapet, "X", s.outward, -ox - reach, ox + reach, y)
			else
				lay(style.parapet, "Z", s.outward, -oz + 0.95, oz - 0.95, y)
			end
		end
	end

	-- the boiler house's stack, built from the ground against the back wall at one corner (not stood on the
	-- roof), drawn taller so its top stands where it did
	if style.stack and VillageDress.has("MillChimney") then
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local tall = Config.Pieces.MillChimney.size[2]
		VillageDress.place(
			"MillChimney",
			model,
			at(side * (ox - 2.6), 0, oz + 2.6),
			Vector3.new(1, (tall + H + 1) / tall, 1),
			base
		)
	end

	-- no shop consoles: they bracketed the name board over the door, which is gone (owner 2026-12-11)

	-- the signal cabin's operating floor: the glazed screen round the upper storey's sides and back,
	-- broken off round the escape window (which keeps its own sash)
	if style.cabin and plan.upper then
		local up = plan.upper
		local back = up.south - Buildings.Wall / 2
		for _, s in sides do
			if not (s.axis == "X" and s.outward < 0) then
				local a0, a1 =
					if s.axis == "X" then -ox - 0.2 else back, if s.axis == "X" then ox + 0.2 else oz
				local runs: { { number } } = { { a0, a1 } }
				for _, w in plan.windows do
					if w.y0 > H and w.width >= 4.5 and w.axis == s.axis and w.outward == s.outward then
						local spot = if s.axis == "X" then w.x else w.z
						local nextRuns: { { number } } = {}
						for _, r in runs do
							if spot - w.width / 2 - 0.4 > r[1] then
								table.insert(nextRuns, { r[1], math.min(r[2], spot - w.width / 2 - 0.4) })
							end
							if spot + w.width / 2 + 0.4 < r[2] then
								table.insert(nextRuns, { math.max(r[1], spot + w.width / 2 + 0.4), r[2] })
							end
						end
						runs = nextRuns
					end
				end
				for _, r in runs do
					lay("CabinScreen", s.axis, s.outward, r[1], r[2], H + 1, "CabinScreenLite")
				end
			end
		end
	end

	-- the chapel's buttresses: a pair at every corner, and one between each two openings of a long wall
	if style.chapel and VillageDress.has("Buttress") then
		for _, s in sides do
			local half = if s.axis == "X" then ox else oz
			local openings: { { number } } = {}
			for _, w in plan.windows do
				if w.axis == s.axis and w.outward == s.outward then
					table.insert(openings, { if s.axis == "X" then w.x else w.z, w.width / 2 + 1.0 })
				end
			end
			for _, d in plan.doors do
				if d.exterior and d.y < 1 and d.axis == s.axis and d.outward == s.outward then
					table.insert(openings, { if s.axis == "X" then d.x else d.z, d.width / 2 + 1.6 })
				end
			end
			table.sort(openings, function(a, b)
				return a[1] < b[1]
			end)
			local spots = { -half + 1.0, half - 1.0 }
			if s.axis == "X" then
				for i = 1, #openings - 1 do
					table.insert(spots, (openings[i][1] + openings[i + 1][1]) / 2)
				end
			end
			local inset = s.outward * (half - Buildings.Wall / 2)
			local placed: { number } = {}
			for _, spot in spots do
				local ok = true
				for _, o in openings do
					if math.abs(spot - o[1]) < o[2] + 0.8 then
						ok = false
					end
				end
				for _, q in placed do
					if math.abs(spot - q) < 4 then
						ok = false
					end
				end
				if ok then
					table.insert(placed, spot)
					local x = if s.axis == "X" then spot else inset
					local z = if s.axis == "X" then inset else spot
					local anchor = onWall(frame, s.axis, s.outward, x, 0, z)
					VillageDress.place("Buttress", model, anchor, Vector3.new(1, H / 12, 1), base)
				end
			end
		end
	end

	-- roofs, gutters and the downpipe (pitched roofs)
	if def.roofStyle ~= "Pitched" then
		return
	end
	local upper = plan.upper
	local top, z0, z1 = H + 1, -oz, oz
	local slopes: { { cf: CFrame, width: number, rise: number, depth: number, eave: number?, eaveY: number } } =
		{}
	if upper then
		local back = upper.south - Buildings.Wall / 2
		local leanDepth = back + oz + 1.2
		local leanRise = math.min(6, leanDepth * 0.3)
		table.insert(slopes, {
			cf = at(0, H + 1 + leanRise / 2, (back - oz - 1.2) / 2),
			width = 2 * ox + 2,
			rise = leanRise,
			depth = leanDepth,
			eave = -oz - 1.2,
			eaveY = H + 1,
		})
		top, z0, z1 = upper.top + 1, back, oz
	end
	local half = (z1 - z0) / 2
	local ridge = (z0 + z1) / 2
	local depth = half + 1.2
	local low = math.min(12, half * 0.45) -- BuildingBuilder's rise
	-- the remade pitch (a bellcote stays on the old ridge)
	local pitch = Config.Pitch[def.roofMaterial]
	local rise = if pitch and not def.bellcote
		then math.max(low, math.min(Config.MaxRise, depth * pitch))
		else low
	local steep = rise > low
	local function roofAt(dist: number): number -- the roof's height at a distance from the ridge
		return top + rise * (depth - math.clamp(dist, 0, depth)) / depth
	end
	table.insert(slopes, {
		cf = at(0, top + rise / 2, ridge - depth / 2),
		width = 2 * ox + 2,
		rise = rise,
		depth = depth,
		eave = if upper then nil else ridge - depth,
		eaveY = top,
	})
	table.insert(slopes, {
		cf = at(0, top + rise / 2, ridge + depth / 2) * CFrame.Angles(0, math.pi, 0),
		width = 2 * ox + 2,
		rise = rise,
		depth = depth,
		eave = ridge + depth,
		eaveY = top,
	})
	if steep then
		-- the steeper roof as plain wedges (all Performance draws), brick or board gables under it, and
		-- BuildingBuilder's low wedges left in place unseen (their collision is unchanged)
		removeNamed(model, { Roof = true })
		local function wedge(size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): BasePart
			local part =
				Kit.wedge(model, size, cf, color, { material = mat, collide = false, name = "RoofMass" })
			Kit.weld(part, base)
			return part
		end
		-- snow (Scenery/StationSnow) lies on the slates over a roof wedge, out to the verges
		-- (only once the slates are loaded; a bare wedge keeps its snow on itself)
		local slates = Config.RoofFor[def.roofMaterial]
		local function snowy(part: BasePart)
			if slates and VillageDress.has(slates) then
				part:SetAttribute("SnowLift", 0.32)
				part:SetAttribute("SnowWidth", 2 * ox + 2)
			end
		end
		local roofColor = Kit.rgb(def.roof)
		local roofMat = (Enum.Material :: any)[def.roofMaterial]
		local wallColor = Kit.rgb(def.wall)
		local wallMat = (Enum.Material :: any)[def.wallMaterial]
		-- the plain roof stops just inside the gables, whose brick covers its ends; the overhang at the
		-- verges comes with the slate (Quality)
		for k = #slopes - 1, #slopes do
			snowy(wedge(Vector3.new(2 * ox - 0.2, rise, depth), slopes[k].cf, roofColor, roofMat))
		end
		-- the lean-to over a two-storey front gets the same: a plain roof inside its brick cheeks
		if upper then
			removeNamed(model, { LeanTo = true })
			local lean = slopes[1]
			snowy(wedge(Vector3.new(2 * ox - 0.2, lean.rise, lean.depth), lean.cf, roofColor, roofMat))
			for _, side in { -1, 1 } do
				wedge(
					Vector3.new(0.8, lean.rise - 0.05, lean.depth),
					lean.cf * CFrame.new(side * (ox - 0.4), -0.025, 0),
					wallColor,
					wallMat
				)
			end
		end
		for _, side in { -1, 1 } do
			for _, turn in { 0, math.pi } do
				local dz = if turn == 0 then -depth / 2 else depth / 2
				wedge(
					Vector3.new(0.8, rise - 0.05, depth),
					at(side * (ox - 0.4), top + rise / 2 - 0.025, ridge + dz) * CFrame.Angles(0, turn, 0),
					wallColor,
					wallMat
				)
			end
		end
		-- bargeboards along each gable's verges
		-- (the chapel's gables are stone, crowned with its bellcote and cross instead)
		local barge = Config.BargeFor[def.roofMaterial]
		if barge and not style.chapel and VillageDress.has(barge) then
			local d = Config.Pieces[barge].drawn
			for _, side in { -1, 1 } do
				local anchor = onWall(frame, "Z", side, side * (ox - Buildings.Wall / 2), top, ridge)
				VillageDress.place(barge, model, anchor, Vector3.new(2 * depth / d[1], rise / d[2], 1), base)
			end
		end
	end
	local roof = Config.RoofFor[def.roofMaterial]
	local drawn = if roof then Config.Pieces[roof].drawn else nil
	for _, slope in slopes do
		local bays = math.max(1, math.floor(slope.width / 12 + 0.5))
		local bay = slope.width / bays
		if roof and drawn and VillageDress.has(roof) then
			for i = 1, bays do
				local anchor = slope.cf * CFrame.new(-slope.width / 2 + (i - 0.5) * bay, 0, 0)
				VillageDress.place(
					roof,
					model,
					anchor,
					Vector3.new(bay / drawn[1], slope.rise / drawn[2], slope.depth / drawn[3]),
					base
				)
			end
		end
		local eave = slope.eave
		if eave and VillageDress.has("Gutter") then
			local out = if eave < 0 then math.pi else 0
			for i = 1, bays do
				local x = -slope.width / 2 + (i - 0.5) * bay
				local anchor = at(x, slope.eaveY, eave) * CFrame.Angles(0, out, 0)
				VillageDress.place("Gutter", model, anchor, Vector3.new(bay / 12, 1, 1), base)
			end
		end
	end
	-- the downpipe from the front gutter, at one end of the front wall
	local frontEave = slopes[1].eaveY
	if VillageDress.has("DownPipe") then
		local side = if rng:NextNumber() < 0.5 then -1 else 1
		local anchor = at(side * (ox - 1.4), 0, -oz) * CFrame.Angles(0, math.pi, 0)
		VillageDress.place("DownPipe", model, anchor, Vector3.new(1, frontEave / 12, 1), base)
	end

	-- dormers in a cottage's front slope, their faces a stud behind the front wall
	if steep and not upper and Config.DormerFor[plan.kind] and VillageDress.has("Dormer") then
		local xs: { number } = if 2 * ox >= 30 then { -ox * 0.42, ox * 0.42 } else { 0 }
		local zf = -oz + 1
		for _, x in xs do
			local anchor = at(x, roofAt(ridge - zf) - 0.05, zf) * CFrame.Angles(0, math.pi, 0)
			VillageDress.place("Dormer", model, anchor, Vector3.one, base)
		end
	end

	-- the chapel's gables: the bellcote on one apex, a stone cross on the other
	if steep and style.chapel then
		for _, side in { -1, 1 } do
			local name = if side < 0 then "Bellcote" else "GableCross"
			if VillageDress.has(name) then
				local anchor = onWall(frame, "Z", side, side * (ox - Buildings.Wall / 2), top + rise, ridge)
				VillageDress.place(name, model, anchor, Vector3.one, base)
			end
		end
	end

	-- a hood on brackets over each front and back door of a house
	if Config.PorchFor[plan.kind] and VillageDress.has("PorchHood") then
		for _, door in plan.doors do
			if door.exterior and door.y < 1 and door.axis == "X" then
				local anchor =
					onWall(frame, door.axis, door.outward, door.x, Buildings.DoorHeight + 0.2, door.z)
				VillageDress.place("PorchHood", model, anchor, Vector3.one, base)
			end
		end
	end

	-- ivy up the walls: at some corners, and along the foot of some front and back walls, never over a door
	local cfg = Tuning.StationRemake
	local function nearDoor(axis: string, outward: number, along: number, reach: number): boolean
		for _, door in plan.doors do
			if door.exterior and door.axis == axis and door.outward == outward then
				local spot = if axis == "X" then door.x else door.z
				if math.abs(spot - along) < door.width / 2 + reach then
					return true
				end
			end
		end
		return false
	end
	local function ivy(name: string, axis: string, outward: number, along: number, reach: number)
		if not VillageDress.has(name) or nearDoor(axis, outward, along, reach) then
			return
		end
		local inset = outward * ((if axis == "X" then oz else ox) - Buildings.Wall / 2)
		local x = if axis == "X" then along else inset
		local z = if axis == "X" then inset else along
		local grow = math.clamp(H / 11, 0.75, 1.25)
		VillageDress.place(name, model, onWall(frame, axis, outward, x, 0, z), Vector3.new(1, grow, 1), base)
	end
	local walls: { { axis: string, outward: number } } = {
		{ axis = "X", outward = -1 },
		{ axis = "X", outward = 1 },
		{ axis = "Z", outward = -1 },
		{ axis = "Z", outward = 1 },
	}
	for _, wall in walls do
		local axis, outward = wall.axis, wall.outward
		local halfLen = if axis == "X" then ox else oz
		-- the piece's own +X along this wall: IvyCorner spreads that way from its root
		local plusX = if axis == "X" then outward else -outward
		for _, e in { -1, 1 } do
			if rng:NextNumber() < cfg.IvyCorner / 2 then
				if plusX * -e > 0 then
					ivy("IvyCorner", axis, outward, e * (halfLen - 0.4), 4)
				else
					ivy("IvyTall", axis, outward, e * (halfLen - 3.9), 4)
				end
			end
		end
		if axis == "X" and ox > 7 then
			-- one chance a 20 studs of wall, each in its own stretch, so a long front can get several
			local n = math.max(1, math.floor(2 * ox / 20))
			local stretch = (2 * ox - 10) / n
			for i = 1, n do
				if rng:NextNumber() < cfg.IvyFoot then
					local a = -ox + 5 + (i - 1) * stretch
					ivy("IvyFoot", axis, outward, rng:NextNumber(a, a + stretch), 5)
				end
			end
		end
	end

	-- chimneys: BuildingBuilder's stacks, carried up clear of the steeper roof, and their tops
	local tops = { "ChimneyA", "ChimneyB" }
	local stacks: { BasePart } = {}
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") and part.Name == "Chimney" then
			table.insert(stacks, part)
		end
	end
	local placed = false
	for _, part in stacks do
		local stack = part
		if steep then
			local here = frame:ToObjectSpace(part.CFrame)
			local oldTop = here.Y + part.Size.Y / 2
			local high = roofAt(math.abs(here.Z - ridge) - part.Size.Z / 2)
			-- clear of the slope beside it and of the ridge, as stacks are built to draw
			local stackTop = math.max(oldTop, high + 2.6, top + rise + 1.8)
			stack = Kit.block(
				model,
				Vector3.new(part.Size.X + 0.1, stackTop - top + 0.5, part.Size.Z + 0.1),
				at(here.X, (stackTop + top - 0.5) / 2, here.Z),
				part.Color,
				{ material = part.Material, collide = false, name = "Stack" }
			)
			Kit.weld(stack, base)
		end
		local name = tops[rng:NextInteger(1, 2)]
		if VillageDress.has(name) then
			local anchor = stack.CFrame * CFrame.new(0, stack.Size.Y / 2, 0)
			VillageDress.place(name, model, anchor, Vector3.one, base)
			placed = true
		end
	end
	if steep then
		removeNamed(model, { Chimney = true, ChimneyPot = true })
	elseif placed then
		removeNamed(model, { ChimneyPot = true })
	end
end

-- The platform canopy's valance: timber dagger boards in place of the painted strip.
function VillageDress.canopy(model: Model)
	if not VillageDress.has("Valance") then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Name == "Valance" then
			local n = math.max(1, math.floor(part.Size.X / 12 + 0.5))
			local bay = part.Size.X / n
			for i = 1, n do
				local anchor = part.CFrame
					* CFrame.new(-part.Size.X / 2 + (i - 0.5) * bay, part.Size.Y / 2, 0)
					* CFrame.Angles(0, math.pi, 0)
				VillageDress.place(
					"Valance",
					part.Parent :: Instance,
					anchor,
					Vector3.new(bay / 12, 1, 1),
					part
				)
			end
			for _, gui in part:GetChildren() do
				if gui:IsA("SurfaceGui") then
					gui:Destroy()
				end
			end
		end
	end
end

-- The yard: each Floor slab's surface, and the weeds along the paths and walls.
--[[
	The yard's seams. Each ground tile's top is 0.12 narrower than its pitch, so the seams between tiles read
	as lines across the yard: dark in clear air, bright where fog or the void shows through below. Inside
	every tile, just under its walking surface, a thin plate of the tile's own colour and material, a little
	wider than the tile, so neighbours' plates fill each seam a few hundredths of a stud down: the seam
	reads as more of the same ground. Neighbouring plates sit at different depths (none shares a plane with
	another or with a tile's top), never collide and are welded to their own tile, so each falls with it.
	Only every other tile carries one (a checkerboard), 0.15 wider than its pitch all round, so its plate fills
	all four of its seams and the corners: every seam borders a tile that has one, and the stop gets about
	half as many plates. Each is a thin wedge (fewer triangles than a block). Quality only (Detail): the
	Performance build stays inside the stop's part budget and keeps the yard exactly as the game has it today.
]]
local SEAM_LEVELS = 6
local function seams(plan: any, model: Model, slabParts: { [number]: BasePart }, breathe: (() -> ())?)
	local folder = Kit.model("Seams", model)
	local cols = plan.cols
	local owner: { [number]: any } = {}
	for _, slab in plan.slabs do
		if slab.kind == "Floor" or slab.kind == "Foundation" then
			for gx = slab.gx, slab.gx + slab.w - 1 do
				for gz = slab.gz, slab.gz + slab.d - 1 do
					owner[gz * cols + gx] = slab
				end
			end
		end
	end
	local level: { [number]: number } = {}
	for _, slab in plan.slabs do
		if breathe then
			breathe()
		end
		local top = slabParts[slab.id]
		-- a checkerboard of the floor tiles (every building's foundation has one too)
		local carries = slab.kind == "Foundation" or (slab.kind == "Floor" and (slab.gx + slab.gz) % 2 == 0)
		-- a bank's wedge (the Ground part) slopes: no flat plate over it
		if top and carries and not top:IsA("WedgePart") then
			-- the lowest depth no touching neighbour (edges or corners) has taken
			local taken: { [number]: boolean } = {}
			for gx = slab.gx - 1, slab.gx + slab.w do
				for gz = slab.gz - 1, slab.gz + slab.d do
					local other = if gx >= 0 and gx < cols then owner[gz * cols + gx] else nil
					if other and other ~= slab and level[other.id] then
						taken[level[other.id]] = true
					end
				end
			end
			local k = 0
			while taken[k] and k < SEAM_LEVELS - 1 do
				k += 1
			end
			level[slab.id] = k
			local plate = Kit.wedge(
				folder,
				Vector3.new(slab.sizeX + 0.3, 0.03, slab.sizeZ + 0.3),
				top.CFrame * CFrame.new(0, top.Size.Y / 2 - 0.045 - k * 0.05, 0),
				top.Color,
				{ material = top.Material, collide = false, shadow = false }
			)
			plate.Name = "Seam"
			plate:AddTag("Detail")
			Kit.weld(plate, top)
		end
	end
end

function VillageDress.ground(
	plan: any,
	model: Model,
	slabParts: { [number]: BasePart },
	L: (number, number, number) -> CFrame,
	breathe: (() -> ())?
)
	-- each part through enabled(), so a woven twin's own parts (Config/Woven Parts) count too
	local arch = plan.archetype
	local parts = {
		Yard = VillageDress.enabled(arch, "Yard"),
		Cover = VillageDress.enabled(arch, "Cover"),
		Grounds = VillageDress.enabled(arch, "Grounds"),
	}
	local ground = VillageGround.classify(plan)
	local tile = plan.tile
	local function slabAt(x: number, z: number): BasePart?
		if breathe then
			breathe()
		end
		local gx = math.floor((x + plan.length / 2) / tile)
		local gz = math.floor(z / tile)
		for _, slab in plan.slabs do
			if gx >= slab.gx and gx < slab.gx + slab.w and gz >= slab.gz and gz < slab.gz + slab.d then
				return slabParts[slab.id]
			end
		end
		return nil
	end
	if parts.Yard then
		VillageDress.canopy(model)
		local rng = Random.new((plan.seed * 13 + 5) % 2147483647)
		for _, slab in plan.slabs do
			local class = ground[slab.id]
			local part = slabParts[slab.id]
			if class and part then
				local look = Config.Ground[class]
				part.Material = (Enum.Material :: any)[look.material]
				part.Color = Kit.jitter(Kit.rgb(look.color), look.jitter, rng:NextNumber())
			end
		end
		seams(plan, model, slabParts, breathe) -- after the surfaces: each plate takes its tile's final look
		local folder = Kit.model("Verges", model)
		for _, spot in VillageGround.verges(plan, ground) do
			if breathe then
				breathe()
			end
			local base = slabAt(spot.x, spot.z)
			if base and VillageDress.has(spot.piece) then
				VillageDress.place(
					spot.piece,
					folder,
					L(spot.x, 0, spot.z) * CFrame.Angles(0, math.rad(spot.yaw), 0),
					Vector3.one * spot.scale,
					base
				)
			end
		end
	end
	if parts.Cover then
		cover(plan, model, ground, slabAt, L, parts.Grounds, breathe)
	end
end

return VillageDress

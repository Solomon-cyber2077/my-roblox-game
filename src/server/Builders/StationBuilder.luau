--!strict
--[[
	Turns a LayoutGen plan into a station: a floating island of slabs with its
	buildings, containers, pickups and props, plus the track bed under the train.

	Assembly rules (they are what makes collapse and motion work):
	  * Root is the only anchored part; the station moves and docks through it.
	  * Every slab top is welded to Root; everything standing on a slab is welded
	    to that slab, so breaking one slab's weld drops it with its contents.
	  * Station-local axes: +X along the track, +Z away from the train, y = 0 is
	    the platform surface, z = 0 is the platform edge.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Buildings = require(Shared.Config.Buildings)
local ItemModel = require(Shared.Visual.ItemModel)
local BuildingGen = require(Shared.Logic.BuildingGen)
local Kit = require(Shared.Visual.Kit)
local Tuning = require(Shared.Config.Tuning)
local LayoutGen = require(Shared.Logic.LayoutGen)
local Loot = require(Shared.Config.Loot)
local Premise = require(Shared.Config.Premise)
local Stations = require(Shared.Config.Stations)
local Surfaces = require(Shared.Config.Surfaces)

local BuildingBuilder = require(script.Parent.BuildingBuilder)
local PhoneSlim = require(script.Parent.PhoneSlim)
local FurnitureKit = require(script.Parent.FurnitureKit)
local RoomDecor = require(script.Parent.RoomDecor)
local SignArt = require(script.Parent.SignArt)
local StructureKit = require(script.Parent.StructureKit)
local Woven = require(ReplicatedStorage.Shared.Config.Woven)
local StationKit = require(script.Parent.StationKit)
local VillageDress = require(script.Parent.VillageDress)
local StationLife = require(script.Parent.StationLife)

type Plan = LayoutGen.Plan

export type ContainerHandle = { def: LayoutGen.Container, promptPart: BasePart, model: Model }
export type LooseHandle = { item: string, model: Model, slab: number }

export type Built = {
	model: Model,
	root: BasePart,
	slabParts: { [number]: BasePart },
	containers: { [number]: ContainerHandle },
	loose: { [number]: LooseHandle },
	buildings: { [number]: BuildingBuilder.Handle },
}

local StationBuilder = {}

local ROCK = Color3.fromRGB(58, 50, 44)
-- the edge stones, whitewashed as staff whitened them for fog, so the drop reads in the dark; a course
-- of blue brick behind them (Config/Surfaces)
local COPING = Kit.rgb(Surfaces.Coping.color)
local MARGIN = Kit.rgb(Surfaces.Margin.color)
local SLEEPER = Color3.fromRGB(74, 56, 40)
local RAIL = Color3.fromRGB(120, 116, 112)
local BALLAST = Color3.fromRGB(70, 66, 62)
local EARTH = Color3.fromRGB(78, 62, 48)
local DEEP_ROCK = Color3.fromRGB(46, 42, 40)
local ROOT = Color3.fromRGB(58, 44, 34)

local function material(name: string): Enum.Material
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and value then value else Enum.Material.Concrete
end

local function addSparkle(part: BasePart)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Rate = 2.5
	emitter.Lifetime = NumberRange.new(0.6, 1)
	emitter.Speed = NumberRange.new(0.3, 0.8)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	emitter.LightEmission = 1
	emitter.Color = ColorSequence.new(Color3.fromRGB(255, 226, 170))
	emitter.Parent = part
end

-- Builds the station at `docked` (its resting frame beside the train). Not parented.
function StationBuilder.build(plan: Plan, docked: CFrame, stationName: string): Built
	local arch = Stations.List[plan.archetype]
	local palette = {
		ground = Kit.rgb(arch.palette.ground),
		accent = Kit.rgb(arch.palette.accent),
		trim = Kit.rgb(arch.palette.trim),
		light = Kit.rgb(arch.palette.light),
	}
	local groundMaterial = material(arch.ground)
	local rng = Random.new(plan.seed % 2147483647)

	local model = Kit.model(`Station_{plan.archetype}`)
	-- Built over several frames when the caller can wait (the stop built ahead during the ride): one
	-- frame for a whole town stalled the server, the train slowed, then jumped into Gallowgate (owner's
	-- phone run, 12-08). The model is unparented until it is done, so nothing sees it half built.
	local sliceStart = os.clock()
	local function breathe()
		local tasks = task :: any -- absent where the offline audit builds stations
		if tasks ~= nil and os.clock() - sliceStart > 0.003 and coroutine.isyieldable() then
			tasks.wait()
			sliceStart = os.clock()
		end
	end
	-- y is above the yard's level there (the station remake's ground; 0 on a flat stop)
	local function L(x: number, y: number, z: number): CFrame
		return docked * CFrame.new(x, y + LayoutGen.levelAt(plan, z), z)
	end
	-- y above the platform, whatever the ground does
	local function flat(x: number, y: number, z: number): CFrame
		return docked * CFrame.new(x, y, z)
	end
	local G = Tuning.StationRemake.Ground

	local root = Kit.block(
		model,
		Vector3.new(4, 1, 4),
		L(0, -2, 6),
		Color3.new(),
		{ transparency = 1, collide = false, shadow = false }
	)
	root.Name = "Root"
	model.PrimaryPart = root

	-- Track bed under the train (station-local z < 0) ------------------------------------
	local trackZ = -7
	local track = Kit.model("Track", model)
	Kit.block(
		track,
		Vector3.new(plan.length, 1, 15),
		L(0, -6.75, trackZ),
		BALLAST,
		{ material = Enum.Material.Pebble }
	)
	Kit.block(
		track,
		Vector3.new(plan.length, 8, 15),
		L(0, -11.25, trackZ),
		ROCK,
		{ material = Enum.Material.Rock }
	)
	for x = -plan.length / 2 + 1.5, plan.length / 2 - 1.5, 3 do
		Kit.block(
			track,
			Vector3.new(1.3, 0.5, 9),
			L(x, -6.0, trackZ),
			SLEEPER,
			{ material = Enum.Material.Wood, collide = false }
		)
	end
	for _, side in { -1, 1 } do
		Kit.block(
			track,
			Vector3.new(plan.length, 0.55, 0.5),
			L(0, -5.475, trackZ + side * 2.6),
			RAIL,
			{ material = Enum.Material.Metal, collide = false }
		)
	end
	-- the embankment carries on down under the bed, tapering into the dark
	Kit.block(
		track,
		Vector3.new(plan.length - 2, 18, 13),
		L(0, -23.75, trackZ - 0.5) * Kit.angles(0, 0.3, 0),
		DEEP_ROCK,
		{ material = Enum.Material.Slate }
	)
	Kit.block(
		track,
		Vector3.new(plan.length - 18, 22, 8),
		L(0, -43.5, trackZ - 1) * Kit.angles(2, -0.4, 0),
		Kit.shade(DEEP_ROCK, 0.8),
		{ material = Enum.Material.Slate }
	)
	-- unseen stops round the track bed (collision group EdgeRail, set below: the train and Hollows pass):
	-- off a platform end or the far side of the bed is a fall nobody sees coming
	local railHeight = Tuning.VoidMist.WallHeight
	local bedFar, bedNear = trackZ - 7.5, 0.5
	local stops: { { size: Vector3, at: CFrame, crossesTrain: boolean? } } = {
		{ size = Vector3.new(plan.length, railHeight, 0.4), at = L(0, railHeight / 2 - 6.25, bedFar) },
	}
	-- the ends run on across the platform rows, which the yard's side rails (LayoutGen EdgeMark) leave open
	for _, slab in plan.slabs do
		breathe()
		if slab.kind == "Safe" then
			bedNear = math.max(bedNear, slab.z + slab.sizeZ / 2)
		end
	end
	local endX = plan.length / 2 - Stations.Edge.RailBack
	for _, side in { -1, 1 } do
		table.insert(stops, {
			size = Vector3.new(0.4, railHeight, bedNear - bedFar),
			at = flat(side * endX, railHeight / 2 - 6.25, (bedFar + bedNear) / 2),
			crossesTrain = true,
		})
	end
	for _, spec in stops do
		local stop = Kit.block(
			track,
			spec.size,
			spec.at,
			Color3.new(),
			{ name = "EdgeRail", transparency = 1, shadow = false }
		)
		stop.CanQuery = false
		if spec.crossesTrain then
			-- an end stop runs across the track, so it sweeps the length of the train as the stop slides in
			-- and out (Studio 12-19: it pushed the crew down the cars and off the back). It is solid only
			-- while the stop is docked (StationService END_STOP).
			stop:SetAttribute("EndStop", true)
			stop.CanCollide = false
		end
	end
	for _, part in track:GetChildren() do
		if part:IsA("BasePart") then
			Kit.weld(part, root)
		end
	end

	-- Slabs ---------------------------------------------------------------------------------
	local slabParts: { [number]: BasePart } = {}
	for _, slab in plan.slabs do
		breathe()
		local slabModel = Kit.model(`Slab_{slab.id}`, model)
		local top: BasePart
		if slab.kind == "Safe" then
			top = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX, 2, slab.sizeZ),
				L(slab.x, -1, slab.z),
				Kit.shade(palette.ground, 1.18),
				{ material = Enum.Material.Concrete }
			)
			-- the outer edge stays at z -0.15; the stones run back past the docked train's overhang
			local copingWidth = Surfaces.Coping.width
			local coping = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX, 0.3, copingWidth),
				L(slab.x, 0.15, copingWidth / 2 - 0.15),
				COPING,
				{ material = Enum.Material.Concrete }
			)
			local marginWidth = Surfaces.Margin.width
			local margin = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX, 0.06, marginWidth),
				L(slab.x, 0.03, copingWidth - 0.15 + marginWidth / 2),
				MARGIN,
				{ material = Enum.Material.Brick, collide = false }
			)
			local face = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX + 0.1, 6, 0.6),
				L(slab.x, -3, 0.25),
				Kit.shade(palette.trim, 1.1),
				{ material = Enum.Material.Brick }
			)
			local under = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX, 12, slab.sizeZ - 0.6),
				L(slab.x, -8, slab.z + 0.3),
				ROCK,
				{ material = Enum.Material.Rock }
			)
			-- the platform's own keel: it is a cliff top, not a tray
			local keel = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX - 6, 26, slab.sizeZ - 3),
				L(slab.x, -26.5, slab.z + 1) * Kit.angles(0, 0.4, 0),
				DEEP_ROCK,
				{ material = Enum.Material.Slate }
			)
			local root2 = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX - 30, 30, slab.sizeZ - 10),
				L(slab.x, -54, slab.z + 2) * Kit.angles(3, -0.6, 0),
				Kit.shade(DEEP_ROCK, 0.75),
				{ material = Enum.Material.Slate }
			)
			for _, part in { coping, margin, face, under, keel, root2 } do
				Kit.weld(part, top)
			end
		else
			local foundation = slab.kind == "Foundation"
			local building = if slab.building then plan.buildings[slab.building] else nil
			local floorDef = if building then Buildings.Defs[building.kind] else nil
			-- drawn for a plain tile only, as before the remake (the stop's other draws stay where they were)
			local roll = if floorDef or foundation then 0 else rng:NextNumber()
			-- the station remake's ground: a cobbled lane, or a bank sloping up across the tile
			local lane = slab.kind == "Floor"
				and plan.lanes ~= nil
				and plan.lanes[slab.gz * plan.cols + slab.gx] == true
			local low = LayoutGen.levelAt(plan, slab.z - slab.sizeZ / 2)
			local rise = LayoutGen.levelAt(plan, slab.z + slab.sizeZ / 2 - 0.001) - low
			local bank = slab.kind == "Floor" and rise > 0.01 and rise < 0.99 * slab.sizeZ
			local base = if bank then low else LayoutGen.levelAt(plan, slab.z)
			local function B(x: number, y: number, z: number): CFrame
				return flat(x, y + base, z)
			end
			local color = if floorDef
				then Kit.rgb(floorDef.floor)
				elseif foundation then Kit.shade(palette.ground, 0.82)
				elseif lane then Kit.jitter(Kit.rgb(G.LaneColor), 0.05, roll)
				elseif bank then Kit.jitter(Kit.rgb(G.BankColor), 0.05, roll)
				else Kit.jitter(palette.ground, 0.07, roll)
			local surface = if floorDef
				then material(floorDef.floorMaterial)
				elseif foundation then Enum.Material.Concrete
				elseif lane then Enum.Material.Cobblestone
				elseif bank then Enum.Material.Grass
				else groundMaterial
			if bank then
				-- the bank: one wedge, rising away from the train, its foot level with the tile in front
				top = Kit.wedge(
					slabModel,
					Vector3.new(slab.sizeX - 0.12, rise, slab.sizeZ - 0.12),
					B(slab.x, rise / 2, slab.z),
					color,
					{ material = surface }
				)
			else
				top = Kit.block(
					slabModel,
					Vector3.new(slab.sizeX - 0.12, 2, slab.sizeZ - 0.12),
					B(slab.x, -1, slab.z),
					color,
					{ material = surface }
				)
			end
			-- under a bank's wedge the earth starts at its foot; under a flat top, 2 below it
			local drop = if bank then 0 else -2
			-- earth under the ground, then a narrower keel of rock: the island reads as land
			-- torn out of the country, not a tray, and each slab takes its share down with it
			local depth = 8 + rng:NextNumber() * 8 + (slab.z / plan.depth) * 6
			local under = Kit.block(
				slabModel,
				Vector3.new(slab.sizeX - 0.8, depth, slab.sizeZ - 0.8),
				-- (long plots turn less, so their corners keep off the next slab's earth: the full build's
				-- back plots and a woven twin's back land, whose foundations stand side by side)
				B(slab.x, drop - depth / 2, slab.z)
					* Kit.angles(
						0,
						(rng:NextNumber() * 6 - 3)
							* (
								if plan.full or plan.base ~= nil
									then math.min(1, plan.tile / 2 / math.max(slab.sizeX, slab.sizeZ))
									else 1
							),
						0
					),
				Kit.jitter(EARTH, 0.12, rng:NextNumber()),
				{ material = Enum.Material.Ground }
			)
			Kit.weld(under, top)
			local edge = slab.gx == 0 or slab.gx + slab.w == plan.cols or slab.gz + slab.d == plan.rows
			-- a keel of rock under the edge and the buildings only: inside, nobody sees under
			-- the ground until it falls, and the earth alone reads at that distance
			local keelDepth = 12 + rng:NextNumber() * 18
			if edge or foundation then
				local keel = Kit.block(
					slabModel,
					Vector3.new((slab.sizeX - 0.8) * 0.7, keelDepth, (slab.sizeZ - 0.8) * 0.7),
					B(
						slab.x + rng:NextNumber() * 2 - 1,
						drop - depth + 0.6 - keelDepth / 2,
						slab.z + rng:NextNumber() * 2 - 1
					)
						* Kit.angles(
							rng:NextNumber() * 8 - 4,
							rng:NextNumber() * 40,
							rng:NextNumber() * 8 - 4
						),
					Kit.jitter(DEEP_ROCK, 0.12, rng:NextNumber()),
					{ material = Enum.Material.Slate }
				)
				Kit.weld(keel, top)
			end
			if edge then
				-- the torn edge shows: rock teeth and roots hanging into the drop
				if rng:NextNumber() < 0.7 then
					local s = 3 + rng:NextNumber() * 4
					local long = 10 + rng:NextNumber() * 16
					local tooth = Kit.wedge(
						slabModel,
						Vector3.new(s, long, s * 1.3),
						B(
							slab.x + rng:NextNumber() * 4 - 2,
							drop - depth - keelDepth * 0.6 - long / 2,
							slab.z + rng:NextNumber() * 4 - 2
						) * Kit.angles(180, rng:NextNumber() * 360, rng:NextNumber() * 10 - 5),
						Kit.jitter(DEEP_ROCK, 0.1, rng:NextNumber()),
						{ material = Enum.Material.Slate }
					)
					Kit.weld(tooth, top)
				end
				for _ = 1, rng:NextInteger(1, 3) do
					local long = 5 + rng:NextNumber() * 10
					local root3 = Kit.cylinder(
						slabModel,
						long,
						0.3 + rng:NextNumber() * 0.3,
						B(
							slab.x + rng:NextNumber() * 10 - 5,
							drop - rng:NextNumber() * depth * 0.6 - long / 2,
							slab.z + rng:NextNumber() * 10 - 5
						)
							* Kit.angles(0, rng:NextNumber() * 360, 0)
							* Kit.angles(0, 0, 90 + rng:NextNumber() * 30 - 15),
						ROOT,
						{ material = Enum.Material.Wood, collide = false }
					)
					Kit.weld(root3, top)
				end
			end
		end
		top.Name = "Top"
		top:SetAttribute("SlabId", slab.id)
		top:SetAttribute("SlabKind", slab.kind)
		slabModel.PrimaryPart = top
		Kit.weld(top, root)
		slabParts[slab.id] = top
	end

	-- The station remake's ground: a retaining wall along every wall step, standing on the lower tiles against
	-- the upper ones, and its flight of stairs (treads and cheeks) in the tile in front. They collide, and
	-- each piece is welded to the tile it stands on, so it falls with it.
	if plan.ground then
		local stone = Kit.rgb(G.StoneColor)
		local reach = plan.length / 2 - Stations.Edge.RailBack - 0.25
		for _, step in plan.ground.steps do
			if step.kind == "Wall" then
				local z0 = step.z0
				local level = LayoutGen.levelAt(plan, z0 - 0.001)
				for gx = 0, plan.cols - 1 do
					breathe()
					local x0 = -plan.length / 2 + gx * plan.tile
					local x1 = x0 + plan.tile
					local slab = LayoutGen.slabAt(plan, (x0 + x1) / 2, z0 - plan.tile / 2)
					local base = if slab then slabParts[slab.id] else nil
					if base and slab then
						local flightHere = false
						local flights: { { number } } = step.flights or {}
						for _, flight in flights do
							flightHere = flightHere or math.abs(flight[1] - x0) < 0.01
						end
						if flightHere then
							local flight = Kit.model("Stairs", model)
							local cheek, treads = 1, plan.ground.treads
							local tread = plan.tile / treads
							for k = 1, treads do
								local h = step.rise * k / treads
								Kit.block(
									flight,
									Vector3.new(plan.tile - 2 * cheek, h, tread),
									flat((x0 + x1) / 2, level + h / 2, z0 - plan.tile + (k - 0.5) * tread),
									Kit.shade(stone, 1.08),
									{ material = Enum.Material.Concrete, collide = true }
								)
							end
							for _, cx in { x0 + cheek / 2, x1 - cheek / 2 } do
								local h = step.rise + 0.6
								Kit.block(
									flight,
									Vector3.new(cheek, h, plan.tile),
									flat(cx, level + h / 2, z0 - plan.tile / 2),
									stone,
									{ material = Enum.Material.Cobblestone, collide = true }
								)
							end
							for _, part in flight:GetChildren() do
								Kit.weld(part :: BasePart, base)
							end
						else
							local a, b = math.max(x0, -reach), math.min(x1, reach)
							if b - a > 0.5 then
								local wall = Kit.block(
									model,
									Vector3.new(b - a, step.rise + Woven.Walls.Height, G.WallThick),
									flat(
										(a + b) / 2,
										level + (step.rise + Woven.Walls.Height) / 2,
										z0 - G.WallThick / 2
									),
									stone,
									{ material = Enum.Material.Cobblestone, collide = true }
								)
								wall.Name = "RetainingWall"
								wall:AddTag("StationBarrier")
								wall.Parent = base.Parent :: Instance
								Kit.weld(wall, base)
							end
						end
					end
				end
			end
		end
	end

	local function attachTo(container: Instance, slabId: number)
		local base = slabParts[slabId]
		for _, part in container:GetDescendants() do
			if
				part:IsA("BasePart")
				and part ~= base
				and part:FindFirstChildOfClass("WeldConstraint") == nil
			then
				Kit.weld(part, base)
			end
		end
	end

	-- Structures --------------------------------------------------------------------------------
	for _, structure in plan.structures do
		breathe()
		local piece = Kit.model(structure.kind, model)
		local turned = structure.rot % 180 == 90
		local width = (if turned then structure.d else structure.w) * plan.tile
		local depth = (if turned then structure.w else structure.d) * plan.tile
		StructureKit.building(structure.kind, {
			parent = piece,
			base = slabParts[structure.slab],
			frame = L(structure.x, 0, structure.z) * Kit.angles(0, structure.rot, 0),
			width = width,
			depth = depth,
			palette = palette,
			rng = Random.new(plan.seed % 1000003 + structure.id * 7919),
			plot = if structure.plot then structure.plot * plan.tile else nil,
		})
		attachTo(piece, structure.slab)
	end

	-- A woven twin's yard walls (LayoutGen yardWalls): brick garden walls along its streets, each straight
	-- run of tile edges one part (Performance), a coping on top (Quality, tagged Detail)
	if plan.yardWalls then
		local W = Woven.Walls
		local tile = plan.tile
		local brick = Color3.fromRGB(W.Color[1], W.Color[2], W.Color[3])
		local walls = Kit.model("YardWalls", model)
		local runs: { [string]: { number } } = {}
		for _, wall in plan.yardWalls do
			local key = if wall.axis == "Z" then `Z{wall.gz}` else `X{wall.gx}`
			local along = if wall.axis == "Z" then wall.gx else wall.gz
			runs[key] = runs[key] or {}
			table.insert(runs[key], along)
		end
		-- `openA`, `openB`: that end runs on into a crossing wall (it stops inside its thickness, so no two
		-- faces share a plane); a closed end meets the next run along the same line, end to end
		local function build(axis: string, line: number, a: number, b: number, openA: boolean, openB: boolean)
			breathe()
			local reach = W.Thick * 0.3
			-- (a closed end stops a hair short, off the plane of the retaining wall it meets)
			-- (and never past the station's own edge, where the boundary hedge or fence stands)
			local last = (if axis == "Z" then plan.cols else plan.rows) - 1
			local lead = if a == 0 then -0.12 elseif openA then reach else -0.05
			local tail = if b == last then -0.12 elseif openB then reach else -0.05
			local len = (b - a + 1) * tile + lead + tail
			local mid = (a + b + 1) / 2 * tile + (tail - lead) / 2
			local x, z, size
			if axis == "Z" then
				x = -plan.length / 2 + mid
				z = (line + 1) * tile
				size = Vector3.new(len, W.Height, W.Thick)
			else
				x = -plan.length / 2 + (line + 1) * tile
				z = mid
				size = Vector3.new(W.Thick, W.Height, len)
			end
			-- it stands on the lower side of any step it meets, tall enough to stand clear of the higher
			local lo, hi = math.huge, -math.huge
			for _, dz in { -tile / 2, 0, tile / 2 } do
				local zz = if axis == "Z" then z + dz * 0.02 else z + dz * (b - a + 1) * 0.98
				local level = LayoutGen.levelAt(plan, zz)
				lo, hi = math.min(lo, level), math.max(hi, level)
			end
			-- the runs along z stand a hair taller, so two tops never meet in one plane at a corner
			local height = W.Height + (hi - lo) + (if axis == "X" then 0.06 else 0)
			local sink = W.Sink + (if axis == "X" then 0.037 else 0) -- nor two feet
			local cf = docked * CFrame.new(x, lo + height / 2 - sink, z)
			local barrier = Kit.block(walls, Vector3.new(size.X, height, size.Z), cf, brick, {
				material = Enum.Material.Brick,
				collide = true,
			})
			barrier:AddTag("StationBarrier")
			local coping = Kit.block(
				walls,
				-- wider than the wall, never longer: two runs' copings never overlap
				if axis == "Z"
					then Vector3.new(size.X, 0.35, size.Z + 0.3)
					else Vector3.new(size.X + 0.3, 0.35, size.Z),
				cf * CFrame.new(0, height / 2 + 0.17, 0),
				Kit.shade(brick, 0.8),
				{ material = Enum.Material.Slate, collide = false }
			)
			coping:AddTag("Detail")
			local slab = LayoutGen.slabAt(plan, x, z)
			if slab and slabParts[slab.id] then
				Kit.weld(barrier, slabParts[slab.id])
				Kit.weld(coping, slabParts[slab.id])
			end
		end
		for key, list in runs do
			table.sort(list)
			local axis, line = string.sub(key, 1, 1), tonumber(string.sub(key, 2)) :: number
			-- a run along z breaks where the ground's level changes (a bank, a retaining wall)
			local function levelOf(k: number): number
				return if axis == "X" then LayoutGen.levelAt(plan, (k + 0.5) * tile) else 0
			end
			local a, openA = list[1], true
			for i = 2, #list + 1 do
				local nextOne = list[i]
				local gap = nextOne == nil or nextOne ~= list[i - 1] + 1
				if gap or math.abs(levelOf(nextOne) - levelOf(list[i - 1])) > 0.01 then
					build(axis, line, a, list[i - 1], openA, gap)
					a, openA = nextOne, gap
				end
			end
		end
	end

	-- Enterable buildings ---------------------------------------------------------------------------
	local buildings: { [number]: BuildingBuilder.Handle } = {}
	for _, building in plan.buildings do
		breathe()
		local piece = Kit.model(building.kind, model)
		-- the plan's front (its -z wall) turned to face building.rot (Tuning.StationRemake.Parts Facing)
		local frame = L(building.x, 0, building.z) * Kit.angles(0, building.rot, 0)
		-- a stop laid out by its town plan has its buildings remade: real stairs, finished rooms, glass a
		-- Hollow sees through (Builders/BuildingBuilder)
		buildings[building.id] = BuildingBuilder.build(
			building.plan,
			piece,
			frame,
			palette.accent,
			plan.seed + building.id * 7919,
			{ remade = plan.town ~= nil }
		)
		if plan.town then
			-- the town plan tells the place by its layout: no date stone (the name board is gone everywhere)
			for _, d in piece:GetDescendants() do
				if d:IsA("BasePart") and d.Name == "DateStone" then
					d:Destroy()
				end
			end
		end
		-- the stop's main building (its first landmark) has its walls dressed
		if building.id == 1 then
			local seed = plan.seed + building.id * 7919
			RoomDecor.build(piece, frame, building.plan, BuildingGen.decor(building.plan, seed), seed)
		end
		-- a ledge of land outside the ways out that open over the island's edge, one per wall
		local spans: { [string]: { alongZ: boolean, outward: number, at: number, lo: number, hi: number } } =
			{}
		for _, door in building.plan.doors do
			if door.exterior and door.y < 1 then
				-- the way the door faces, in station axes (the plan turned by building.rot)
				local ox, oz = LayoutGen.turn(
					building.rot,
					if door.axis == "Z" then door.outward else 0,
					if door.axis == "X" then door.outward else 0
				)
				local alongZ = oz ~= 0 -- the door faces along z
				local outward = if alongZ then oz else ox
				local x, z = LayoutGen.toStation(building, door.x, door.z)
				local edge = if alongZ then plan.depth else plan.length / 2
				local reach = if alongZ then z + outward * 12 else math.abs(x + outward * 12)
				if (not alongZ or outward > 0) and reach > edge then
					local key = `{if alongZ then "X" else "Z"}{outward}`
					local across = if alongZ then x else z
					local span = spans[key]
					if span then
						span.lo = math.min(span.lo, across - door.width / 2)
						span.hi = math.max(span.hi, across + door.width / 2)
					else
						spans[key] = {
							alongZ = alongZ,
							outward = outward,
							at = if alongZ then edge else outward * edge,
							lo = across - door.width / 2,
							hi = across + door.width / 2,
						}
					end
				end
			end
		end
		for _, span in spans do
			local out, wide = 14, span.hi - span.lo + 12
			local mid = span.at + span.outward * out / 2
			local across = (span.lo + span.hi) / 2
			local size = if span.alongZ then Vector3.new(wide, 2, out) else Vector3.new(out, 2, wide)
			local cx, cz = if span.alongZ then across else mid, if span.alongZ then mid else across
			local ledge = Kit.block(piece, size, L(cx, -1, cz), palette.ground, { material = groundMaterial })
			ledge.Name = "DoorLedge"
			Kit.block(
				piece,
				size - Vector3.new(1, -8, 1),
				L(cx, -6.5, cz),
				EARTH,
				{ material = Enum.Material.Ground }
			)
		end
		attachTo(piece, building.slab)
		-- the station remake (Tuning.StationRemake): the village kit over this building, welded to its slab
		if VillageDress.enabled(plan.archetype, "Buildings") then
			local base = slabParts[building.slab]
			if base then
				VillageDress.building(building.plan, piece, frame, base, plan.seed + building.id * 7919)
			end
		end
	end

	-- Containers ---------------------------------------------------------------------------------
	local containers: { [number]: ContainerHandle } = {}
	for _, def in plan.containers do
		breathe()
		local piece = Kit.model(`Container_{def.id}`, model)
		local frame = L(def.x, def.y or 0, def.z) * Kit.angles(0, def.rot, 0)
		local containerRng = Random.new(def.id * 104729 + plan.seed % 99991)
		local look = def.look
		local promptPart = if look
			then FurnitureKit.build(
				look,
				{ parent = piece, frame = frame, rng = containerRng, accent = palette.accent }
			)
			else StructureKit.container(def.kind, {
				parent = piece,
				base = slabParts[def.slab],
				frame = frame,
				width = 4,
				depth = 4,
				palette = palette,
				rng = containerRng,
			})
		promptPart.Name = "PromptPart"
		piece.PrimaryPart = promptPart
		piece:SetAttribute("ContainerKind", def.kind)
		piece:SetAttribute(
			"ContainerName",
			if look then Buildings.Furniture[look].name else Loot.Containers[def.kind].name
		)
		if def.building then
			piece:SetAttribute("Building", def.building)
		end
		piece:SetAttribute("Zone", def.zone)
		attachTo(piece, def.slab)
		containers[def.id] = { def = def, promptPart = promptPart, model = piece }
	end

	-- Loose pickups -----------------------------------------------------------------------------
	local loose: { [number]: LooseHandle } = {}
	for _, item in plan.loose do
		breathe()
		local piece = ItemModel.build(
			item.item,
			L(item.x, 0.75, item.z) * Kit.angles(0, rng:NextNumber() * 360, 0),
			1.25
		)
		piece.Name = `Loose_{item.id}`
		piece.Parent = model
		local body = piece.PrimaryPart :: BasePart
		addSparkle(body)
		attachTo(piece, item.slab)
		loose[item.id] = { item = item.item, model = piece, slab = item.slab }
	end

	-- Props -----------------------------------------------------------------------------------
	for _, prop in plan.props do
		breathe()
		local piece = Kit.model(prop.kind, model)
		local frame = L(prop.x, -(prop.drop or 0), prop.z) * Kit.angles(0, prop.rot, 0)
		StructureKit.prop(prop.kind, {
			parent = piece,
			base = slabParts[prop.slab],
			frame = frame,
			width = prop.size or 4,
			depth = 4,
			palette = palette,
			rng = Random.new(math.floor(prop.x * 31 + prop.z * 17) + plan.seed % 7907),
			label = stationName,
			variant = prop.variant,
			lean = plan.full,
		})
		StationKit.dress(prop.kind, piece, frame, prop.size) -- the Blender kit, once uploaded
		attachTo(piece, prop.slab)
		-- the station remake: a tree drawn as one of the village kit's, its trunk's collider kept
		if VillageDress.enabled(plan.archetype, "Trees") and slabParts[prop.slab] then
			VillageDress.tree(
				prop.kind,
				piece,
				frame,
				slabParts[prop.slab],
				plan.seed + math.floor(prop.x * 31 + prop.z * 17)
			)
		end
	end

	-- The lit budget holds for every seed: moonlit panes go dark first, then working room
	-- bulbs.
	local lit, spare = 0, { {}, {} } :: { { Light } }
	for i, d in model:GetDescendants() do
		if i % 128 == 0 then
			breathe()
		end
		if (d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight")) and (d :: Light).Enabled then
			lit += 1
			local name = (d.Parent :: Instance).Name
			if name == "Moonlight" then
				table.insert(spare[1], d)
			elseif name == "Bulb" then
				table.insert(spare[2], d)
			end
		end
	end
	for _, group in spare do
		for _, light in group do
			if lit <= Stations.Lamps.LitMax then
				break
			end
			-- nothing turns these on again, so they go rather than sit off against LightMax
			if (light.Parent :: Instance).Name == "Moonlight" then
				(light.Parent :: Instance):Destroy() -- the pane's glow part with it
			else
				light:Destroy() -- the room bulb stays, unlit
			end
			lit -= 1
		end
	end
	-- The danger lamps' red light, last, from what the budgets leave: evenly spaced along the edge
	-- (Config/Stations Danger). Visual warning only: no SafeLight tag, no lamp pool.
	local total = 0
	local glasses: { BasePart } = {}
	for i, d in model:GetDescendants() do
		if i % 128 == 0 then
			breathe()
		end
		if d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
			total += 1
		elseif d:IsA("BasePart") and d:HasTag("DangerLamp") then
			table.insert(glasses, d)
		end
	end
	-- along the edge: round from one side, across the far end, to the other
	table.sort(glasses, function(a, b)
		local pa, pb =
			docked:PointToObjectSpace(a.CFrame.Position), docked:PointToObjectSpace(b.CFrame.Position)
		return math.atan2(pa.X, pa.Z) < math.atan2(pb.X, pb.Z)
	end)
	local D = Stations.Danger
	local count = math.min(
		#glasses,
		D.MaxLit,
		math.max(0, D.LightMax - total),
		math.max(0, Stations.Lamps.LitMax - lit)
	)
	if count > 0 then
		local step = #glasses / count
		for i = 0, count - 1 do
			local glass = glasses[math.floor(i * step) + 1]
			local light = Kit.pointLight(glass, glass.Color, D.Brightness, D.Range, false)
			light.Name = "DangerLight"
		end
	end

	-- One brass plaque on the platform lamp post nearest the dock (Design step 8): the premise in the world.
	local plaqueLens: BasePart? = nil
	for i, d in model:GetDescendants() do
		if i % 128 == 0 then
			breathe()
		end
		if d:IsA("BasePart") and d:HasTag("SafeLight") then
			local lens = plaqueLens
			if
				lens == nil
				or docked:PointToObjectSpace(d.CFrame.Position).Magnitude
					< docked:PointToObjectSpace(lens.CFrame.Position).Magnitude
			then
				plaqueLens = d
			end
		end
	end
	if plaqueLens then
		local P = Stations.Plaque
		local plaque = Kit.block(
			model,
			Vector3.new(P.Width, P.Height, P.Depth),
			plaqueLens.CFrame * CFrame.new(0, -P.Drop, -P.Out - P.Depth / 2),
			Color3.fromRGB(150, 118, 62),
			{ material = Enum.Material.Metal, collide = false }
		)
		plaque.Name = "Plaque"
		-- held by its weld before the sign goes on: a sign on an anchored part gets no weld of its own
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = plaque
		weld.Part1 = plaqueLens
		weld.Parent = plaque
		plaque.Anchored = false
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.CanvasSize = Vector2.new(220, 120)
		gui.LightInfluence = 1
		gui.Parent = plaque
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(0.88, 0.8)
		label.Position = UDim2.fromScale(0.06, 0.1)
		label.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)
		label.Text = Premise.Plaque
		SignArt.dress(plaque, Enum.NormalId.Front, "plaque_kept_lit")
		label.TextColor3 = Color3.fromRGB(40, 30, 18)
		label.TextScaled = true
		label.TextWrapped = true
		label.Parent = gui
	end

	-- the station remake's yard: surfaces and weeds (the switch off: nothing changes)
	if VillageDress.enabled(plan.archetype) then
		breathe()
		VillageDress.ground(plan, model, slabParts, L, breathe)
	end
	-- life at a remade stop (Tuning.StationLife): marks only, the crows and moving pieces are the clients'
	if StationLife.enabled(plan.archetype) then
		breathe()
		StationLife.dress(plan, model, slabParts, L, breathe)
	end

	-- a stop laid out by its town plan: its Performance build slimmed for phones (Builders/PhoneSlim)
	if plan.town then
		breathe()
		PhoneSlim.apply(model, breathe)
	end

	-- Small decor a phone may leave out (the Performance setting; Controllers/DetailController hides
	-- Detail parts): plain and non-colliding, smaller than Tuning.StationPhone.DetailUnder on its longest
	-- side, carrying nothing (no tags or attributes, no sign, light, emitter or decal on it)
	local function carries(part: BasePart): boolean
		for _, child in part:GetChildren() do
			if
				not (
					child:IsA("JointInstance")
					or child:IsA("WeldConstraint")
					or child:IsA("NoCollisionConstraint")
				)
			then
				return true
			end
		end
		return false
	end
	for i, part in model:GetDescendants() do
		if i % 128 == 0 then
			breathe()
		end
		if
			part:IsA("BasePart")
			and not part.CanCollide
			and part.Transparency < 1
			and #part:GetTags() == 0
			and next(part:GetAttributes()) == nil
			and math.max(part.Size.X, part.Size.Y, part.Size.Z) < Tuning.StationPhone.DetailUnder
			and not carries(part)
		then
			part:AddTag("Detail")
		end
	end

	-- Everything except Root moves with physics; Root holds the assembly when anchored.
	for i, part in model:GetDescendants() do
		if i % 128 == 0 then
			breathe()
		end
		if part:IsA("BasePart") then
			part.CollisionGroup = if part.Name == "EdgeRail"
				then "EdgeRail"
				elseif part.CollisionGroup == Tuning.SightCover.Group then part.CollisionGroup
				else "Station"
			part.Anchored = part == root
		end
	end
	root.Anchored = true

	return {
		model = model,
		root = root,
		slabParts = slabParts,
		containers = containers,
		loose = loose,
		buildings = buildings,
	}
end

-- Builds a loose pickup welded to `base` at a world position (for drops and overflow).
function StationBuilder.pickup(itemId: string, model: Instance, base: BasePart, position: Vector3): Model
	local piece = ItemModel.build(itemId, CFrame.new(position) * Kit.angles(0, math.random() * 360, 0), 1.25)
	piece.Name = `Drop_{itemId}`
	addSparkle(piece.PrimaryPart :: BasePart)
	for _, part in piece:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = "Station"
			Kit.weld(part, base)
			part.Anchored = false
		end
	end
	piece.Parent = model
	return piece
end

return StationBuilder

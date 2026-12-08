--!strict
--[[
	Builds one enterable building from its LayoutGen entry: walls split around their
	doors and windows, the ceiling and roof, the front door under a painted name board,
	windows glazed, broken or boarded, ceiling lamps (most of them dead),
	locked doors and every piece of furniture that is not a container (StationBuilder
	builds those, so the search prompts hang from them). A building with an upper floor
	gets its slab, the stairwell ramp, a lean-to roof over the front and a pitched roof
	over the upper storey; moonlight comes in through some of the broken windows.

	On a stop laid out by its town plan (opts.remade) the building is remade: a real flight of
	steps with its string, handrail and newels instead of the ramp, the rooms finished inside
	(Builders/InteriorFinish, the same on every graphics setting) and glass a Hollow sees through
	(boards still hide). A House (Config/Buildings) has its upper storey over the whole footprint
	under one pitched roof.

	The frame is the building's origin on the floor; local -Z faces the platform.
	Returns a handle BuildingService uses at run time: the lamps, the glass and the locked
	doors.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Buildings = require(Shared.Config.Buildings)
local Kit = require(Shared.Visual.Kit)
local BuildingGen = require(Shared.Logic.BuildingGen)

local FurnitureKit = require(script.Parent.FurnitureKit)
local InteriorFinish = require(script.Parent.InteriorFinish)
local Lettering = require(script.Parent.Lettering)
local SignArt = require(script.Parent.SignArt)

export type Lamp = { light: PointLight?, bulb: BasePart, works: boolean }
export type Lock = { leaf: BasePart, door: BuildingGen.Door, open: CFrame }
export type Handle = {
	lamps: { Lamp },
	glass: { BasePart },
	locks: { Lock },
}
export type Options = { remade: boolean? }

local BuildingBuilder = {}

local rgb = Color3.fromRGB
local M = Enum.Material
local LAMP = rgb(255, 214, 160)
local DEAD = rgb(70, 66, 60)
local PLASTER = rgb(190, 180, 160)
-- the tint that brings the plaster variant's colour map (mean in Config/Buildings Surfaces) back to PLASTER
local PLASTER_TINT = (function()
	local m = Buildings.Surfaces.plaster.mean
	return rgb(
		math.min(255, 190 * 255 / m[1]),
		math.min(255, 180 * 255 / m[2]),
		math.min(255, 160 * 255 / m[3])
	)
end)()
local CEILING = rgb(150, 142, 128)
local GLASS = rgb(140, 160, 170)
local MOON = rgb(150, 172, 215)
local LOW_PITCH = 0.45 -- the station roofs' rise over half span, unless the building gives its own
local MAX_RISE = 12
-- a remade flight (opts.remade)
local STRING = 0.3 -- the closed string's thickness, on the open side
local STRING_OVER = 0.25 -- its top edge over the nosings
local RAIL_HEIGHT = 3 -- the handrail over the nosings
local RAIL = 0.35
local BALUSTER = 0.18
local NEWEL = 0.7
local NEWEL_OVER = 0.6 -- a newel stands this far over the rail
local BALUSTER_EVERY = 2 -- steps between balusters
local CLEAR = 0.05 -- faces kept apart so none lies flush with another
local WALL_RAIL = 0.3 -- a boxed flight's handrail off its wall
local NEWEL_WOOD = rgb(70, 46, 32)

local function material(name: string): Enum.Material
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and value then value else M.Concrete
end

-- Builds the shell and furniture into `parent` at `frame`. Not welded (StationBuilder welds).
function BuildingBuilder.build(
	plan: BuildingGen.Plan,
	parent: Model,
	frame: CFrame,
	accent: Color3,
	seed: number,
	opts: Options?
): Handle
	local remade = opts ~= nil and opts.remade == true
	local def = Buildings.Defs[plan.kind]
	local rng = Random.new(seed % 2147483647)
	local wallColor = Kit.rgb(def.wall)
	local trim = Kit.rgb(def.trim)
	local wallMaterial = material(def.wallMaterial)
	local H = plan.height
	local ox, oz = plan.outerX, plan.outerZ

	local function at(x: number, y: number, z: number): CFrame
		return frame * CFrame.new(x, y, z)
	end
	local function block(
		size: Vector3,
		cf: CFrame,
		color: Color3,
		mat: Enum.Material?,
		collide: boolean?
	): BasePart
		return Kit.block(parent, size, cf, color, { material = mat or M.SmoothPlastic, collide = collide })
	end
	-- Micro detail the Performance setting hides (Controllers/DetailController): trims, sills, frames, pots.
	-- Walls, doors, windows, boards, locks and anything that is cover or blocks a Hollow's sight never are.
	local function detail(part: BasePart): BasePart
		part:AddTag("Detail")
		return part
	end

	-- walls ------------------------------------------------------------------------------------
	for _, piece in plan.walls do
		local length = piece.b - piece.a
		local mid = (piece.a + piece.b) / 2
		local height = piece.y1 - piece.y0
		local y = (piece.y0 + piece.y1) / 2
		local color = if piece.exterior then wallColor else PLASTER
		local mat = if piece.exterior then wallMaterial else M.Plaster
		local wall = if piece.axis == "X"
			then block(Vector3.new(length, height, piece.thick), at(mid, y, piece.fixed), color, mat)
			else block(Vector3.new(piece.thick, height, length), at(piece.fixed, y, mid), color, mat)
		if not piece.exterior then
			-- inside plaster: the fine painted lime variant once its maps are uploaded; until then
			-- SmoothPlastic, since Roblox's Plaster tiles so large it reads as rock at arm's length
			local finish = Buildings.Surfaces.plaster
			if finish.uploaded then
				wall.MaterialVariant = finish.variant
				wall.Color = PLASTER_TINT
			else
				wall.Material = M.SmoothPlastic
			end
		end
	end

	-- ceiling, roof and chimneys -------------------------------------------------------------
	local roofColor = Kit.rgb(def.roof)
	local roofMaterial = material(def.roofMaterial)
	local upper = plan.upper
	-- the pitched roof spans [z0, z1] from its eaves at `top`
	local top, z0, z1 = H + 1, -oz, oz
	if upper and upper.full then
		-- a house: the upper floor over the rooms and the landing (the flight's void open), one
		-- ceiling over the whole storey and the roof over it all
		local slabs: { BuildingGen.Rect } = upper.slabs or { upper.slab }
		for i, slab in slabs do
			local floor = block(
				Vector3.new(slab.x1 - slab.x0, 1, slab.z1 - slab.z0),
				at((slab.x0 + slab.x1) / 2, H + 0.5, (slab.z0 + slab.z1) / 2),
				Kit.rgb(def.floor),
				material(def.floorMaterial)
			)
			floor.Name = if i == 1 then "UpperFloor" else "Landing"
		end
		block(Vector3.new(2 * ox + 1, 1, 2 * oz + 1), at(0, upper.top + 0.5, 0), CEILING, M.Plaster)
		top = upper.top + 1
	elseif upper then
		-- the ground floor's ceiling over the front, the upper floor's slab over the back
		local edge = upper.south + Buildings.Wall / 2
		block(
			Vector3.new(2 * ox + 1, 1, edge + oz + 0.5),
			at(0, H + 0.5, (edge - oz - 0.5) / 2),
			CEILING,
			M.Plaster
		)
		local slab = upper.slab
		local floor = block(
			Vector3.new(slab.x1 - slab.x0, 1, slab.z1 - slab.z0),
			at((slab.x0 + slab.x1) / 2, H + 0.5, (slab.z0 + slab.z1) / 2),
			Kit.rgb(def.floor),
			material(def.floorMaterial)
		)
		floor.Name = "UpperFloor"
		local back = upper.south - Buildings.Wall / 2
		block(
			Vector3.new(2 * ox + 1, 1, oz + 0.5 - back + 0.5),
			at(0, upper.top + 0.5, (oz + 0.5 + back - 0.5) / 2),
			CEILING,
			M.Plaster
		)
		-- a lean-to over the front, up against the upper storey
		local leanDepth = back + oz + 1.2
		local leanRise = math.min(6, leanDepth * 0.3)
		Kit.wedge(
			parent,
			Vector3.new(2 * ox + 2, leanRise, leanDepth),
			at(0, H + 1 + leanRise / 2, (back - oz - 1.2) / 2),
			roofColor,
			{ material = roofMaterial, name = "LeanTo" }
		)
		top, z0, z1 = upper.top + 1, back, oz
	else
		block(Vector3.new(2 * ox + 1, 1, 2 * oz + 1), at(0, H + 0.5, 0), CEILING, M.Plaster)
	end
	if def.roofStyle == "Pitched" then
		local half = (z1 - z0) / 2
		local ridge = (z0 + z1) / 2
		local rise = math.min(MAX_RISE, half * (def.pitch or LOW_PITCH))
		local depth = half + 1.2
		Kit.wedge(
			parent,
			Vector3.new(2 * ox + 2, rise, depth),
			at(0, top + rise / 2, ridge - depth / 2),
			roofColor,
			{ material = roofMaterial, name = "Roof" }
		)
		Kit.wedge(
			parent,
			Vector3.new(2 * ox + 2, rise, depth),
			at(0, top + rise / 2, ridge + depth / 2) * Kit.angles(0, 180, 0),
			roofColor,
			{ material = roofMaterial, name = "Roof" }
		)
		if def.bellcote then
			-- the school bell in an open timber turret astride the ridge, a slate spirelet over it
			local y = top + rise
			block(Vector3.new(3.0, 1.6, 3.0), at(0, y + 0.3, ridge), trim, wallMaterial, false)
			for _, cx in { -1.2, 1.2 } do
				for _, cz in { -1.2, 1.2 } do
					block(
						Vector3.new(0.4, 2.8, 0.4),
						at(cx, y + 2.5, ridge + cz),
						Kit.shade(trim, 0.9),
						M.Wood,
						false
					)
				end
			end
			block(Vector3.new(3.2, 0.4, 3.2), at(0, y + 4.05, ridge), Kit.shade(trim, 0.8), M.Wood, false)
			Kit.cylinder(parent, 0.3, 0.4, at(0, y + 3.6, ridge) * Kit.angles(0, 0, 90), rgb(40, 40, 42), {
				material = M.Metal,
				collide = false,
			})
			detail(
				block(Vector3.new(1.1, 1.2, 1.1), at(0, y + 2.9, ridge), rgb(150, 118, 60), M.Metal, false)
			) -- the bell
			for g = 0, 1 do
				local cf = at(0, y + 5.25 + g * 0.03, ridge) * Kit.angles(0, g * 90, 0)
				Kit.wedge(parent, Vector3.new(1.0, 2.0, 1.6), cf * CFrame.new(0, 0, -0.8), roofColor, {
					material = roofMaterial,
					collide = false,
				})
				Kit.wedge(
					parent,
					Vector3.new(1.0, 1.97, 1.6),
					cf * CFrame.new(0, -0.015, 0.8) * Kit.angles(0, 180, 0),
					roofColor,
					{ material = roofMaterial, collide = false }
				)
			end
		end
		for _, x in { -ox * 0.55, ox * 0.6 } do
			if rng:NextNumber() < 0.8 then
				block(
					Vector3.new(2.4, rise + 3, 2.4),
					at(x, top + (rise + 3) / 2, ridge + half * 0.3),
					Kit.shade(wallColor, 0.85),
					wallMaterial
				).Name =
					"Chimney"
				detail(
					Kit.post(
						parent,
						1.4,
						1,
						at(x, top + rise + 3.7, ridge + half * 0.3),
						rgb(150, 80, 60),
						{ material = M.Brick }
					)
				).Name =
					"ChimneyPot"
			end
		end
	else
		for _, side in { -1, 1 } do
			detail(
				block(
					Vector3.new(2 * ox + 1, 1.6, 0.8),
					at(0, top + 0.8, side * (oz + 0.1)),
					trim,
					wallMaterial
				)
			)
			detail(
				block(
					Vector3.new(0.8, 1.6, 2 * oz - 0.6),
					at(side * (ox + 0.1), top + 0.8, 0),
					trim,
					wallMaterial
				)
			)
		end
		block(Vector3.new(3, 2.6, 2.4), at(ox * 0.4, top + 1.3, oz * 0.4), rgb(110, 110, 112), M.Metal) -- a water tank
	end

	-- the name over the front door
	local sign = block(
		Vector3.new(math.min(2 * ox - 4, 26), 2.6, 0.3),
		at(0, Buildings.DoorHeight + 1.9, -oz - 0.15),
		Kit.shade(trim, 0.5),
		M.Wood,
		false
	)
	sign.Name = "NameBoard" -- left off a stop laid out by its town plan (StationBuilder)
	-- the name in sign-writer's cream on the fascia, worn by the weather and flaked to the wood
	Lettering.paint(sign, Enum.NormalId.Front, string.upper(def.name), {
		font = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold),
		canvas = Vector2.new(1000, 100),
		light = 0.6,
		color = rgb(236, 220, 180),
		ground = Kit.shade(trim, 0.5),
		bare = Kit.shade(trim, 0.25),
		wear = 0.45,
		box = { x = 0.03, y = 0.1, w = 0.94, h = 0.8 },
	})
	if def.dateStone then
		-- a dressed stone tablet beside the board, its lettering cut and darkened by the weather
		local tx = math.min(2 * ox - 4, 26) / 2 + 4.5
		local tablet: BasePart = block(
			Vector3.new(6.4, 2.4, 0.4),
			at(tx, Buildings.DoorHeight + 1.9, -oz - 0.2),
			rgb(176, 166, 146),
			M.Limestone,
			false
		)
		block(
			Vector3.new(6.9, 0.3, 0.6),
			at(tx, Buildings.DoorHeight + 3.25, -oz - 0.25),
			rgb(150, 142, 126),
			M.Limestone,
			false
		)
		tablet.Name = "DateStone" -- left off with the name board (StationBuilder)
		Lettering.engrave(tablet, Enum.NormalId.Front, def.dateStone, {
			font = Font.new(Font.fromEnum(Enum.Font.Bodoni).Family, Enum.FontWeight.Bold),
			canvas = Vector2.new(350, 110),
			light = 1,
			fill = rgb(70, 62, 54),
			surface = rgb(176, 166, 146),
			box = { x = 0.05, y = 0.1, w = 0.9, h = 0.8 },
		})
		SignArt.dress(tablet, Enum.NormalId.Front, "datestone_ashgrove") -- the one date stone (Config/Buildings)
	end

	-- A four-panel door leaf (two tall panels over two short), centred on `cf`: local X across the
	-- leaf, Z through it; `free` (+1/-1) is the side of its free edge. The frame (stiles, rails,
	-- muntin) and a thin backing between them are the door on every setting; the raised fields,
	-- knob and hinges are micro detail. Painted wear lies over both faces once uploaded.
	local function panelLeaf(cf: CFrame, lw: number, lh: number, free: number)
		local paint = Kit.shade(trim, 0.7)
		local T = 0.25
		-- stiles and muntin narrow with a narrow leaf (a half of a pair), so the muntin never lies over a stile
		local st, topRail, lock, bot, mun = math.min(0.9, lw * 0.2), 0.9, 1.1, 1.3, math.min(0.7, lw * 0.14)
		local function piece(sx: number, sy: number, sz: number, x: number, y: number): BasePart
			return block(Vector3.new(sx, sy, sz), cf * CFrame.new(x, y - lh / 2, 0), paint, M.Wood, false)
		end
		piece(st, lh, T, -lw / 2 + st / 2, lh / 2)
		piece(st, lh, T, lw / 2 - st / 2, lh / 2)
		local inner = lw - 2 * st
		local lz = 3.6
		piece(inner, topRail, T, 0, lh - topRail / 2)
		piece(inner, bot, T, 0, bot / 2)
		piece(inner, lock, T, 0, lz)
		local up0, up1, lo0, lo1 = lz + lock / 2, lh - topRail, bot, lz - lock / 2
		piece(mun, up1 - up0, T, 0, (up0 + up1) / 2)
		piece(mun, lo1 - lo0, T, 0, (lo0 + lo1) / 2)
		-- the sunk panels: one thin board behind the whole frame
		piece(lw - 0.1, lh - 0.1, 0.1, 0, lh / 2)
		local pw = (inner - mun) / 2
		for _, band in { { up0, up1 }, { lo0, lo1 } } do
			for _, px in { -(mun + pw) / 2, (mun + pw) / 2 } do
				detail(piece(pw - 0.35, band[2] - band[1] - 0.35, 0.2, px, (band[1] + band[2]) / 2))
			end
		end
		-- the knob: one round brass boss through the leaf, showing on both faces (a ball each side cost
		-- ten times the triangles)
		detail(
			Kit.cylinder(
				parent,
				T + 0.5,
				0.36,
				cf * CFrame.new(free * (lw / 2 - 0.45), lz - lh / 2, 0) * CFrame.Angles(0, math.rad(90), 0),
				rgb(150, 120, 70),
				{ material = M.Metal, collide = false }
			)
		)
		for _, y in { 1.2, lh - 1.2 } do
			detail(
				block(
					Vector3.new(0.12, 0.7, 0.3),
					cf * CFrame.new(-free * (lw / 2 + 0.02), y - lh / 2, 0),
					rgb(60, 58, 56),
					M.Metal,
					false
				)
			)
		end
		-- painted wear (scuffs low, hand grime by the knob, a few chips) on a clear card over each face
		local wear = Buildings.Surfaces.doorWear
		if wear then
			for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
				local card = detail(block(Vector3.new(lw, lh, T + 0.24), cf, paint, M.SmoothPlastic, false))
				card.Transparency = 1
				card.CastShadow = false
				local decal = Instance.new("Decal")
				decal.Texture = `rbxassetid://{wear}`
				decal.Face = face
				decal.Parent = card
			end
		end
	end

	-- doors ------------------------------------------------------------------------------------
	local locks: { Lock } = {}
	for _, door in plan.doors do
		local along = if door.axis == "X" then CFrame.identity else Kit.angles(0, 90, 0)
		local base = at(door.x, door.y, door.z) * along -- local X runs along the wall, Z through it
		local w = door.width
		if door.exterior then
			-- a frame proud of the outside face, and the leaves hung open against the wall
			local out = door.outward * (Buildings.Wall / 2 + 0.15)
			for _, side in { -1, 1 } do
				detail(
					block(
						Vector3.new(0.5, Buildings.DoorHeight, 0.3),
						base * CFrame.new(side * (w / 2 + 0.25), Buildings.DoorHeight / 2, out),
						trim,
						M.Wood,
						false
					)
				)
			end
			detail(
				block(
					Vector3.new(w + 1.0, 0.6, 0.3),
					base * CFrame.new(0, Buildings.DoorHeight + 0.3, out),
					trim,
					M.Wood,
					false
				)
			)
			local leaves: { number } = if door.front
				then { -1, 1 }
				else { (if rng:NextNumber() < 0.5 then -1 else 1) }
			local leafWidth = if door.front then w / 2 - 0.1 else w - 0.2
			for _, side in leaves do
				local hinge = base * CFrame.new(side * w / 2, 0, door.outward * (Buildings.Wall / 2 + 0.2))
				local swing = hinge * Kit.angles(0, side * door.outward * (60 + rng:NextNumber() * 20), 0)
				panelLeaf(
					swing
						* CFrame.new(
							-side * leafWidth / 2,
							(Buildings.DoorHeight - 0.3) / 2,
							door.outward * 0.15
						),
					leafWidth,
					Buildings.DoorHeight - 0.3,
					-side
				)
			end
		elseif door.locked then
			-- shut, chained and padlocked
			local leaf = block(
				Vector3.new(w - 0.2, Buildings.DoorHeight - 0.2, 0.4),
				base * CFrame.new(0, (Buildings.DoorHeight - 0.2) / 2, 0),
				rgb(86, 60, 42),
				M.WoodPlanks,
				true
			)
			leaf.Name = "LockedDoor"
			for _, face in { -1, 1 } do
				local chain = block(
					Vector3.new(w * 0.7, 0.18, 0.12),
					base * CFrame.new(0, 4.2, face * 0.28) * Kit.angles(0, 0, face * 8),
					rgb(60, 58, 56),
					M.Metal,
					false
				)
				local padlock = block(
					Vector3.new(0.5, 0.6, 0.2),
					base * CFrame.new(0.1, 3.9, face * 0.36),
					rgb(150, 120, 60),
					M.Metal,
					false
				)
				chain.Parent = leaf
				padlock.Parent = leaf
			end
			local hinge = base * CFrame.new(-w / 2 + 0.1, 0, 0)
			local open = hinge
				* Kit.angles(0, -100, 0)
				* CFrame.new(w / 2 - 0.1, (Buildings.DoorHeight - 0.2) / 2, 0)
			table.insert(locks, { leaf = leaf, door = door, open = frame:ToObjectSpace(open) })
		end
	end

	-- windows ----------------------------------------------------------------------------------
	local glass: { BasePart } = {}
	-- a room behind a locked door keeps its windows shut to bodies: players climbed in through them and
	-- skipped the part it costs to force the lock (owner's phone run, 12-08). Sight still passes.
	local lockedRooms: { [number]: boolean } = {}
	for _, r in plan.rooms do
		if r.locked then
			lockedRooms[r.id] = true
		end
	end
	for _, window in plan.windows do
		local sill, head = window.y0, window.y1
		local along = if window.axis == "X" then CFrame.identity else Kit.angles(0, 90, 0)
		local base = at(window.x, 0, window.z) * along
		local out = window.outward * (Buildings.Wall / 2 + 0.12)
		local w = window.width
		if lockedRooms[window.room] then
			local shut = block(
				Vector3.new(w + 0.4, head - sill + 0.4, Buildings.Wall),
				base * CFrame.new(0, (sill + head) / 2, 0),
				GLASS,
				M.Glass,
				true
			)
			shut.Name = "WindowShut"
			shut.Transparency = 1
			shut.CastShadow = false
			shut.CanQuery = false
		end
		detail(
			block(
				Vector3.new(w + 0.8, 0.35, 0.25),
				base * CFrame.new(0, sill - 0.17, out),
				trim,
				M.Concrete,
				false
			)
		).Name =
			"Sill"
		detail(
			block(
				Vector3.new(w + 0.8, 0.45, 0.25),
				base * CFrame.new(0, head + 0.22, out),
				trim,
				M.Concrete,
				false
			)
		).Name =
			"Lintel"
		if window.glass == "Glass" then
			local pane = block(
				Vector3.new(w, head - sill, 0.15),
				base * CFrame.new(0, (sill + head) / 2, 0),
				GLASS,
				M.Glass,
				false
			)
			pane.Transparency = 0.55
			-- remade: a Hollow outside sees whoever stands behind the glass (and a Stoker reaches in)
			pane.CanQuery = not remade
			table.insert(glass, pane)
			local mullion = detail(
				block(
					Vector3.new(0.15, head - sill, 0.25),
					base * CFrame.new(0, (sill + head) / 2, 0),
					Kit.shade(trim, 0.6),
					M.Wood,
					false
				)
			)
			mullion.Name = "Mullion"
			mullion.CanQuery = not remade
		elseif window.glass == "Boarded" then
			for i = 0, 2 do
				block(
					Vector3.new(w + 1, 0.7, 0.18),
					base
						* CFrame.new(
							0,
							sill + 0.9 + i * 1.5,
							window.outward * (Buildings.Wall / 2 + 0.3 + i * 0.05)
						)
						* Kit.angles(0, 0, (rng:NextNumber() - 0.5) * 18),
					rgb(102, 80, 58),
					M.WoodPlanks,
					false
				).Name =
					"Board"
			end
		else
			Kit.wedge(
				parent,
				Vector3.new(0.12, 1.2, 0.8),
				base * CFrame.new(-w / 2 + 0.5, sill + 0.6, 0) * Kit.angles(0, 90, 0),
				GLASS,
				{ material = M.Glass, collide = false, transparency = 0.5 }
			)
		end
	end

	-- lamps --------------------------------------------------------------------------------------
	local lamps: { Lamp } = {}
	for _, lamp in plan.lamps do
		if lamp.kind == "Moon" then
			-- no fixture: only the night coming in through the broken pane
			local glow =
				block(Vector3.new(0.2, 0.2, 0.2), at(lamp.x, lamp.y, lamp.z), MOON, M.SmoothPlastic, false)
			glow.Transparency = 1
			glow.CastShadow = false
			glow.Name = "Moonlight"
			Kit.pointLight(glow, MOON, 0.45, 18, false)
			continue
		elseif lamp.kind ~= "Ceiling" then
			continue -- the lantern is furniture
		end
		local ceiling = lamp.y
		Kit.post(
			parent,
			1.6,
			0.12,
			at(lamp.x, ceiling - 0.8, lamp.z),
			rgb(30, 30, 30),
			{ material = M.Metal, collide = false }
		)
		Kit.post(
			parent,
			0.5,
			1.6,
			at(lamp.x, ceiling - 1.85, lamp.z),
			rgb(48, 70, 58),
			{ material = M.Metal, collide = false }
		)
		local bulb =
			Kit.ball(parent, 0.6, at(lamp.x, ceiling - 2.25, lamp.z), if lamp.works then LAMP else DEAD, {
				material = if lamp.works then M.Neon else M.SmoothPlastic,
				collide = false,
				shadow = false,
			})
		bulb.Name = "Bulb"
		-- a dead lamp gets no light at all: nothing wakes one, and an off light still costs the stop's budget
		local light: PointLight? = nil
		if lamp.works then
			local on = Kit.pointLight(bulb, LAMP, 0.8, 22, false)
			on:SetAttribute("Base", 0.8)
			on:SetAttribute("Flicker", true)
			CollectionService:AddTag(on, "LTO_BuildingLamp")
			light = on
		end
		table.insert(lamps, { light = light, bulb = bulb, works = lamp.works })
	end

	-- remade: a real flight of steps, each solid to the floor (nothing to get caught under), no step
	-- higher than Buildings.StairRise; a closed string up its open side under a handrail on balusters,
	-- a newel at the foot and the head ----------------------------------------------------------
	for _, stair in (if remade then plan.stairs else {}) :: { BuildingGen.Stair } do
		local alongZ = stair.axis == "Z"
		local a0, a1 = if alongZ then stair.z0 else stair.x0, if alongZ then stair.z1 else stair.x1
		local c0, c1 = if alongZ then stair.x0 else stair.z0, if alongZ then stair.x1 else stair.z1
		local open = stair.open or -1
		local run, width = a1 - a0, c1 - c0
		local n = math.ceil(stair.rise / Buildings.StairRise)
		local r, t = stair.rise / n, run / n
		local mid = (c0 + c1) / 2
		local function point(along: number, cross: number, y: number): CFrame
			return if alongZ then at(cross, y, along) else at(along, y, cross)
		end
		local function size(along: number, cross: number, y: number): Vector3
			return if alongZ then Vector3.new(cross, y, along) else Vector3.new(along, y, cross)
		end
		local floorColor, floorMaterial = Kit.rgb(def.floor), material(def.floorMaterial)
		local flight = Kit.model("Stairs", parent)
		for k = 1, n do
			Kit.block(
				flight,
				size(t, width, k * r),
				point(a0 + (k - 0.5) * t, mid, k * r / 2),
				Kit.shade(floorColor, 0.95 + 0.05 * (k % 2)),
				{ material = floorMaterial, collide = true }
			)
		end
		if alongZ then
			-- a house's flight is boxed in between its walls: a handrail on the wall side, nothing more
			local side = if open > 0 then c0 + WALL_RAIL else c1 - WALL_RAIL
			local f0 = point(a0 + NEWEL, side, r + RAIL_HEIGHT + NEWEL / run * stair.rise).Position
			local f1 = point(a1 - NEWEL, side, r + RAIL_HEIGHT + (run - NEWEL) / run * stair.rise).Position
			Kit.block(flight, Vector3.new(RAIL, RAIL, (f1 - f0).Magnitude), Kit.between(f0, f1), NEWEL_WOOD, {
				material = M.Wood,
				collide = false,
			})
			for _, part in flight:GetChildren() do
				part.Parent = parent
			end
			flight:Destroy()
			continue
		end
		-- the closed string: a wedge along the flight over a strip at its foot
		local edge = (if open > 0 then c1 else c0) + open * STRING / 2
		local lift = r + STRING_OVER
		local turn = if alongZ then CFrame.identity else Kit.angles(0, 90, 0)
		Kit.block(flight, size(run, STRING, lift), point((a0 + a1) / 2, edge, lift / 2), trim, {
			material = M.Wood,
			collide = false,
		})
		Kit.wedge(
			flight,
			Vector3.new(STRING, stair.rise, run),
			point((a0 + a1) / 2, edge, lift + stair.rise / 2) * turn,
			trim,
			{ material = M.Wood, collide = false }
		)
		-- the handrail from newel to newel, balusters on the string between
		local railFoot, railHead = lift + RAIL_HEIGHT, lift + stair.rise + RAIL_HEIGHT
		local function railY(along: number): number
			return railFoot + (along - a0) / run * stair.rise
		end
		local footAt, headAt = a0 + NEWEL / 2 + CLEAR, a1 - NEWEL / 2 - CLEAR
		local p0 = point(footAt, edge, railY(footAt)).Position
		local p1 = point(headAt, edge, railY(headAt)).Position
		Kit.block(flight, Vector3.new(RAIL, RAIL, (p1 - p0).Magnitude), Kit.between(p0, p1), NEWEL_WOOD, {
			material = M.Wood,
			collide = false,
		})
		-- the open side is solid to rail height (owner's phone run, 12-04: "the railing has no collision"):
		-- an unseen panel from the string to the handrail, so no one walks off between the balusters. It
		-- takes no raycasts, so it never blocks a Hollow's sight or a camera.
		do
			local q0 = point(a0, edge, lift + RAIL_HEIGHT / 2 + 0.5).Position
			local q1 = point(a1, edge, lift + stair.rise + RAIL_HEIGHT / 2 + 0.5).Position
			local guard = Kit.block(
				flight,
				Vector3.new(STRING, RAIL_HEIGHT + 1, (q1 - q0).Magnitude),
				Kit.between(q0, q1),
				trim,
				{
					collide = true,
					transparency = 1,
				}
			)
			guard.Name = "RailGuard"
			guard.CanQuery = false
			guard.CanTouch = false
		end
		for k = BALUSTER_EVERY, n - 1, BALUSTER_EVERY do
			local along = a0 + (k - 0.5) * t
			local foot = lift + (along - a0) / run * stair.rise
			local h = railY(along) - foot
			Kit.block(flight, Vector3.new(BALUSTER, h, BALUSTER), point(along, edge, foot + h / 2), trim, {
				material = M.Wood,
				collide = false,
			})
		end
		for i, along in { footAt, headAt } do
			local h = (if i == 1 then railFoot else railHead) + NEWEL_OVER
			local y0 = if i == 1 then 0 else stair.rise - r -- the head newel let into the top step
			Kit.block(
				flight,
				Vector3.new(NEWEL, h - y0, NEWEL),
				point(along, edge + open * CLEAR, (y0 + h) / 2),
				NEWEL_WOOD,
				{ material = M.Wood, collide = false }
			)
		end
		for _, part in flight:GetChildren() do
			part.Parent = parent
		end
		flight:Destroy()
	end

	-- the stairwell's ramp: one solid wedge, nothing to get caught under ------------------------
	for _, stair in (if remade then {} else plan.stairs) :: { BuildingGen.Stair } do
		Kit.wedge(
			parent,
			Vector3.new(stair.z1 - stair.z0, stair.rise, stair.x1 - stair.x0),
			at((stair.x0 + stair.x1) / 2, stair.rise / 2, (stair.z0 + stair.z1) / 2) * Kit.angles(0, 90, 0),
			Kit.rgb(def.floor),
			{ material = material(def.floorMaterial) }
		)
	end

	-- rugs and the furniture that is only there to be looked at -------------------------------
	local rooms = table.clone(plan.rooms)
	if upper then
		for _, room in upper.rooms do
			table.insert(rooms, room)
		end
	end
	for _, room in rooms do
		local roomDef = Buildings.Rooms[room.kind]
		if roomDef and roomDef.rug then
			local r = room.rect
			local w, d = (r.x1 - r.x0) - 6, (r.z1 - r.z0) - 6
			if w > 3 and d > 3 then
				block(
					Vector3.new(w, 0.06, d),
					at((r.x0 + r.x1) / 2, room.y + 0.03, (r.z0 + r.z1) / 2),
					Kit.rgb(roomDef.rug),
					M.Fabric,
					false
				)
			end
		end
	end
	for _, item in plan.items do
		if item.container == nil and item.kind ~= "Stairs" then
			FurnitureKit.build(item.kind, {
				parent = parent,
				frame = at(item.x, item.y, item.z) * Kit.angles(0, item.rot, 0),
				rng = rng,
				accent = accent,
			})
		end
	end

	if remade then
		InteriorFinish.build(plan, parent, frame)
	end

	return { lamps = lamps, glass = glass, locks = locks }
end

return BuildingBuilder

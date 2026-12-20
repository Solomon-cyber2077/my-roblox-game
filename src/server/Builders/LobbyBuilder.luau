--!strict
--[[
	The Depot Hall: a Victorian train shed where players wait between runs.

	  * an arched roof on iron trusses: slate over the eaves, dirty glazing over
	    the middle on purlins and glazing bars, glazed gables at both ends
	  * the platform (stone flags, a quarry-tile walk and a rosette) and, across
	    the edge, the display train on its own road between the platform and a
	    tall-windowed far wall; the road runs out through dark portals
	  * the departure board (ready status), the Outfitter kiosk (shop), the
	    Ledger board (milestones), benches, luggage and a clock
	  * warm lamplight: platform lamp standards, wall sconces and pendants, a
	    few of them casting shadows

	Local axes: +X along the platform, +Z from the track toward the back wall,
	y = 0 is the platform surface. Parts that cross are given distinct
	thicknesses so no two visible faces ever share a plane (lune run audit).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Audio = require(ReplicatedStorage.Shared.Config.Audio)
local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)
local Kit = require(ReplicatedStorage.Shared.Visual.Kit)
local GasFlame = require(ReplicatedStorage.Shared.Visual.GasFlame)
local LobbyTiles = require(ReplicatedStorage.Shared.Logic.LobbyTiles)
local TileLooks = require(ReplicatedStorage.Shared.Config.LobbyTiles)
local InteriorLight = require(ReplicatedStorage.Shared.Config.InteriorLight)
local IL = InteriorLight
local Outfits = require(ReplicatedStorage.Shared.Config.Outfits)
local HallWear = require(script.Parent.HallWear)
local OutfitKit = require(script.Parent.OutfitKit)
local Passengers = require(ReplicatedStorage.Shared.Config.Passengers)
local Premise = require(ReplicatedStorage.Shared.Config.Premise)
local TrainBuilder = require(script.Parent.TrainBuilder)

export type Built = {
	model: Model,
	spawnPoints: { CFrame },
	board: BasePart,
	outfitter: BasePart,
	ledger: BasePart,
	booth: BasePart, -- the ticket booth's counter top (the Supplies counter)
	teaRoom: Model, -- Mrs. Pell behind the tea-room counter (she offers the tutorial ride, LobbyService)
	seats: { Seat },
	displayTrain: Model,
	displayCabins: { Cabin },
}

export type Cabin = TrainBuilder.Cabin

local LobbyBuilder = {}

local C = {
	-- Lobby shell palette: warm timber and stone are kept separate from protected fixture colours.
	SHELL_MAHOGANY = Color3.fromRGB(68, 35, 25),
	SHELL_MAHOGANY_DARK = Color3.fromRGB(42, 24, 19),
	SHELL_CREAM = Color3.fromRGB(214, 198, 164),
	SHELL_STONE = Color3.fromRGB(126, 120, 108),
	SHELL_GREEN = Color3.fromRGB(28, 68, 54),
	marble = Color3.fromRGB(176, 182, 184), -- grey-veined counter tops
	paving = Color3.fromRGB(94, 101, 110), -- the platform's blue-grey stone flags (cool, so the lamps cannot turn them buff)
	slateDark = Color3.fromRGB(38, 40, 44), -- borders, joints and the rosette's rings
	quarry = Color3.fromRGB(84, 38, 34), -- oxblood quarry tiles along the walk
	glazed = Color3.fromRGB(34, 76, 62), -- the green glazed-tile dado
	bullnose = Color3.fromRGB(92, 32, 30), -- the dado's capping tiles
	brick = Color3.fromRGB(104, 60, 48), -- sooty London stock
	brickDark = Color3.fromRGB(80, 46, 38),
	stone = Color3.fromRGB(138, 144, 148), -- coping and plinths: a cool grey the lamps cannot turn sandy
	iron = Color3.fromRGB(38, 44, 42),
	ironLight = Color3.fromRGB(58, 66, 62),
	slate = Color3.fromRGB(56, 58, 64),
	glass = Color3.fromRGB(150, 170, 168),
	night = Color3.fromRGB(46, 58, 80),
	warm = Color3.fromRGB(255, 206, 140),
	flame = Color3.fromRGB(206, 118, 54), -- lamp glass: neon blooms toward yellow-white, so it starts deep amber
	dusk = Color3.fromRGB(200, 128, 66), -- lit glass: amber, too dim to glare (paler reads as cream)
	fill = Color3.fromRGB(255, 236, 218), -- lamplight, but not orange: surfaces keep their colour
	board = Color3.fromRGB(22, 26, 34),
	brass = Color3.fromRGB(172, 138, 80), -- aged, not polished: the lamps warm it enough
	canvas = Color3.fromRGB(132, 46, 52),
	porcelain = Color3.fromRGB(220, 228, 232), -- cups, plates, piano keys, the clock face: a cold white
	gilt = Color3.fromRGB(204, 168, 104), -- gold-leaf lettering
	wood = Color3.fromRGB(110, 80, 54),
	slats = Color3.fromRGB(128, 92, 58),
	ballast = Color3.fromRGB(70, 66, 62),
	void = Color3.fromRGB(8, 8, 10),
}

-- Hall dimensions.
local HALF_X = 112 -- inner face of the end walls
local BACK_Z = 72 -- inner face of the back wall
local FRONT_Z = -46 -- inner face of the far wall across the display road
local EDGE_Z = -21 -- platform edge
local TRACK_Z = -28
-- the display train sits 2 studs toward -x so the column at x = 33 falls between TRAIN and OUT on the
-- tender's lettering as seen from the spawn, not in front of the R
local DISPLAY_X = -2
local SPRING = 22 -- height where the roof arch springs from the walls
local RISE = 24
local WALL_TOP = 36
local SEGMENTS = 12
local BAY = 22 -- truss spacing along the hall

-- A fixture from Config/InteriorLight (the lighting lock), lit on `part`.
local function fixtureLight(part: Instance, f: InteriorLight.Fixture, shadows: boolean?): PointLight
	return Kit.pointLight(
		part,
		Kit.rgb(f.color),
		f.brightness,
		f.range,
		if shadows ~= nil then shadows else f.shadows
	)
end
-- Smoked glass round a gas flame (Visual/GasFlame), as the station's yard lamps and hanging lanterns
-- since the 12-04 phone run: the hall's bare glowing globes and blocks read as out of date beside
-- them (owner, 12-04: "the lamps and lights aren't up to date"). Returns the glass, which carries
-- the light.
local function gasGlass(
	parent: Instance,
	size: Vector3,
	at: CFrame,
	color: Color3,
	flameHeight: number,
	round: boolean?
): BasePart
	local glass = Kit.block(
		parent,
		size,
		at,
		-- paler and thinner than the station glass: the hall is darker, and at 0.45 the panes read
		-- as dark smoke up close (12-05 check)
		Color3.fromRGB(196, 210, 206):Lerp(color, 0.18),
		-- SmoothPlastic, not Glass: Glass hides every see-through part behind it, so the flame's glow
		-- never showed through and only the bright core dots read; a touch of reflectance keeps the sheen
		{ material = Enum.Material.SmoothPlastic, transparency = 0.62, collide = false, shadow = false }
	)
	glass.Reflectance = 0.08
	if round then
		(glass :: Part).Shape = Enum.PartType.Ball
	end
	glass.Name = "HangingLantern"
	GasFlame.build(glass, at * CFrame.new(0, -size.Y * 0.32, 0), flameHeight, color, {
		halo = size * 0.62,
		haloAt = at,
		round = round,
		glass = glass,
	})
	-- a little more glow filling the panes so the lamp reads lit through the clearer glass
	local halo = glass:FindFirstChild("FlameHalo")
	if halo and halo:IsA("BasePart") then
		halo.Transparency = 0.8
	end
	return glass
end
local function label(part: BasePart, face: Enum.NormalId, text: string, color: Color3, canvas: Vector2?)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.CanvasSize = canvas or Vector2.new(800, 160)
	gui.LightInfluence = 0.55
	gui.Parent = part
	local textLabel = Instance.new("TextLabel")
	textLabel.BackgroundTransparency = 1
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.FontFace = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)
	textLabel.Text = text
	textLabel.TextColor3 = color
	textLabel.TextScaled = true
	textLabel.TextWrapped = true
	textLabel.Parent = gui
end

-- Height of the roof arch at z.
local function archY(z: number): number
	local t = (z - FRONT_Z) / (BACK_Z - FRONT_Z)
	return SPRING + RISE * math.sin(math.pi * math.clamp(t, 0, 1))
end

function LobbyBuilder.build(origin: CFrame, parent: Instance): Built
	local model = Kit.model("DepotHall")
	local function at(x: number, y: number, z: number): CFrame
		return origin * CFrame.new(x, y, z)
	end
	local function block(
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material?,
		options: Kit.Options?
	): BasePart
		local opts: Kit.Options = options or {}
		return Kit.block(model, size, cf, color, {
			material = material or opts.material,
			collide = opts.collide,
			shadow = opts.shadow,
			transparency = opts.transparency,
			reflectance = opts.reflectance,
		})
	end
	local function decor(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
		return block(size, cf, color, material, { collide = false, shadow = false })
	end
	-- The hall's tile surfaces take their look from Config/LobbyTiles: today's CeramicTiles until the
	-- painted maps are uploaded. Only material, variant and tint change.
	local tileLook = LobbyTiles.look()
	local function tiled(part: BasePart, key: string): BasePart
		if tileLook == "today" then
			return part
		end
		local c = part.Color
		local pick = LobbyTiles.pick(key, part.Material.Name, {
			math.floor(c.R * 255 + 0.5),
			math.floor(c.G * 255 + 0.5),
			math.floor(c.B * 255 + 0.5),
		})
		part.Material = (Enum.Material :: any)[pick.material]
		part.MaterialVariant = pick.variant or ""
		part.Color = Color3.fromRGB(pick.color[1], pick.color[2], pick.color[3])
		return part
	end
	-- Every chair and bench gets unseen Seats (the sitter faces the frame's -Z); LobbyService puts a
	-- Sit prompt on each, as TrainService does aboard
	local seats: { Seat } = {}
	local function seatAt(cf: CFrame, width: number, name: string)
		local seat =
			Kit.seat(model, Vector3.new(width, 0.3, 1.6), cf, C.wood, { collide = false, transparency = 1 })
		seat:SetAttribute("SeatName", name)
		table.insert(seats, seat)
	end
	-- A straight member between two points in hall space.
	local function member(
		a: Vector3,
		b: Vector3,
		width: number,
		depth: number,
		color: Color3,
		collide: boolean?,
		material: Enum.Material?
	)
		block(
			Vector3.new(width, depth, (b - a).Magnitude),
			origin * Kit.between(a, b),
			color,
			material or Enum.Material.Metal,
			{ collide = collide == true, shadow = true }
		)
	end

	-- Platform floor: stone flags laid in bays between granite joints under the columns, a slate
	-- border along the walls and an oxblood quarry-tile walk down the hall with the rosette in it
	local WALK0, WALK1 = 20, 28
	local floorX0, floorX1 = -HALF_X, HALF_X
	local BORDER = 3
	local backFloor = block(
		Vector3.new(floorX1 - floorX0, 1, BORDER),
		at(0, -0.5, BACK_Z - BORDER / 2),
		C.slateDark,
		Enum.Material.Slate
	)
	backFloor:SetAttribute("LobbySurface", "Stone")
	for _, side in { -1, 1 } do
		block(
			Vector3.new(BORDER, 1, BACK_Z - BORDER - EDGE_Z),
			at(side * (HALF_X - BORDER / 2), -0.5, (EDGE_Z + BACK_Z - BORDER) / 2),
			C.slateDark,
			Enum.Material.Slate
		)
	end
	local fx0, fx1 = floorX0 + BORDER, floorX1 - BORDER
	local walk = tiled(
		block(
			Vector3.new(fx1 - fx0, 1, WALK1 - WALK0),
			at(0, -0.5, (WALK0 + WALK1) / 2),
			C.quarry,
			Enum.Material.CeramicTiles
		),
		"quarry"
	)
	local pathImage = TileLooks.Path.image
	if tileLook == "painted" and pathImage then
		-- the worn path down the middle of the walk, dirt banked along both sides
		local path = Instance.new("Texture")
		path.Name = "WornPath"
		path.Face = Enum.NormalId.Top
		path.Texture = pathImage
		path.StudsPerTileU = TileLooks.Path.along
		path.StudsPerTileV = TileLooks.Path.across
		path.Parent = walk
	end
	local rosette = Vector3.new(0, 0, 24)
	-- the line's roundel, wordless: rails running away into a dark tunnel mouth.
	-- Each layer's top sits at its own height (top = 0.04 * ring).
	local rings = {
		{ diameter = 30, color = C.slateDark, material = Enum.Material.Slate },
		{ diameter = 26, color = C.brass, material = Enum.Material.Metal },
		{ diameter = 24.6, color = C.slateDark, material = Enum.Material.Slate },
	}
	for _, z in { WALK0 + 0.25, WALK1 - 0.25 } do
		local halfWidth = 0.15
		local nearestZ = math.max(math.abs(z - rosette.Z) - halfWidth, 0)
		local cutoff = math.sqrt((rings[1].diameter / 2) ^ 2 - nearestZ ^ 2)
		for _, bounds in { { fx0, rosette.X - cutoff }, { rosette.X + cutoff, fx1 } } do
			local x0, x1 = bounds[1], bounds[2]
			if x1 > x0 then
				decor(
					Vector3.new(x1 - x0, 0.04, 0.3),
					at((x0 + x1) / 2, 0.02, z),
					C.brass,
					Enum.Material.Metal
				)
			end
		end
	end
	local JOINT = 0.8
	local joints: { number } = {}
	for x = -99, 99, BAY do
		table.insert(joints, x)
	end
	for _, zone in { { EDGE_Z, WALK0 }, { WALK1, BACK_Z - BORDER } } do
		local za, zb = zone[1], zone[2]
		local from = fx0
		for k = 1, #joints + 1 do
			local to = if k <= #joints then joints[k] - JOINT / 2 else fx1
			local flag = block(
				Vector3.new(to - from, 1, zb - za),
				at((from + to) / 2, -0.5, (za + zb) / 2),
				Kit.jitter(C.SHELL_STONE, 0.05, ((k * 7) % 10) / 10),
				Enum.Material.Slate
			)
			flag:SetAttribute("LobbySurface", "Stone")
			if k <= #joints then
				block(
					Vector3.new(JOINT, 1, zb - za),
					at(joints[k], -0.5, (za + zb) / 2),
					C.slateDark,
					Enum.Material.Slate
				)
				from = joints[k] + JOINT / 2
			end
		end
	end
	-- the roundel's parts, from here to the rails, give way to its Blender mesh once uploaded
	-- (Config/HallProps emblem)
	local beforeEmblem: { [Instance]: boolean } = {}
	for _, child in model:GetChildren() do
		beforeEmblem[child] = true
	end
	for ring, spec in rings do
		local disc = Kit.cylinder(
			model,
			0.04 * ring,
			spec.diameter,
			at(rosette.X, 0.02 * ring, rosette.Z) * Kit.angles(0, 0, 90),
			spec.color,
			{
				material = spec.material,
				collide = false,
				shadow = false,
			}
		)
		disc.Name = "Rosette"
	end
	-- v runs away from the hall toward the train (-Z); every piece is a flat inlay at its own height
	local function inlay(u: number, v: number): CFrame
		return at(rosette.X + u, 0, rosette.Z - v)
	end
	local function roundel(
		diameter: number,
		top: number,
		u: number,
		v: number,
		color: Color3,
		material: Enum.Material
	)
		Kit.cylinder(
			model,
			top,
			diameter,
			inlay(u, v) * CFrame.new(0, top / 2, 0) * Kit.angles(0, 0, 90),
			color,
			{ material = material, collide = false, shadow = false }
		).Name =
			"Emblem"
	end
	local BORE_V = 4.6
	roundel(9.4, 0.16, 0, BORE_V, C.brass, Enum.Material.Metal) -- the portal's dressed ring
	roundel(8.4, 0.2, 0, BORE_V, C.void, Enum.Material.Slate) -- the dark bore
	-- sleepers, closing up as they recede, then the two rails converging into the bore
	local RAIL_FAR, RAIL_NEAR = 1.4, 5.8
	local V_NEAR, V_FAR = -10.6, 2.4
	for k = 0, 5 do
		local t = 1 - (1 - k / 6) ^ 1.6
		local v = V_NEAR + 0.6 + t * (V_FAR - V_NEAR - 1.4)
		local half = RAIL_NEAR + (RAIL_FAR - RAIL_NEAR) * (v - V_NEAR) / (V_FAR - V_NEAR)
		decor(
			Vector3.new(2 * half + 1.6 - k * 0.2, 0.12, 0.9 - k * 0.09),
			inlay(0, v) * CFrame.new(0, 0.16, 0),
			C.wood,
			Enum.Material.Wood
		)
	end
	for _, side in { -1, 1 } do
		local near = Vector3.new(rosette.X + side * RAIL_NEAR, 0.16, rosette.Z - V_NEAR)
		local far = Vector3.new(rosette.X + side * RAIL_FAR, 0.16, rosette.Z - V_FAR)
		decor(
			Vector3.new(0.5, 0.2, (far - near).Magnitude),
			origin * Kit.between(near, far),
			C.brass,
			Enum.Material.Metal
		)
	end

	local floorEmblem: Model? = nil
	do
		local emblem = Kit.model("FloorEmblem", model)
		for _, child in model:GetChildren() do
			if not beforeEmblem[child] and child:IsA("BasePart") then
				child.Parent = emblem
			end
		end
		floorEmblem = emblem
	end

	-- black ground far under the hall, so no gap or opening shows the grey void
	decor(Vector3.new(2 * HALF_X + 400, 1, 600), at(0, -20, 0), C.void, Enum.Material.SmoothPlastic)

	-- Platform edge: stone coping and the brick face. The decorative whitewashed line was removed.
	block(Vector3.new(2 * HALF_X, 0.3, 1.4), at(0, 0.15, EDGE_Z + 0.7), C.stone, Enum.Material.Concrete)
	block(Vector3.new(2 * HALF_X, 7.25, 0.6), at(0, -7.25 / 2, EDGE_Z - 0.3), C.brick, Enum.Material.Brick)

	-- The display road -----------------------------------------------------------------------------
	local roadDepth = (EDGE_Z - 0.6) - FRONT_Z
	block(
		Vector3.new(2 * HALF_X, 1.2, roadDepth),
		at(0, -7.85, FRONT_Z + roadDepth / 2),
		C.brickDark,
		Enum.Material.Brick
	)
	-- ballast up to the platform face, which it tucks under
	local ballastFar, ballastNear = TRACK_Z - 7, EDGE_Z - 0.6
	block(
		Vector3.new(2 * HALF_X, 1, ballastNear - ballastFar),
		at(0, -6.75, (ballastFar + ballastNear) / 2),
		C.ballast,
		Enum.Material.Pebble
	)
	for x = -HALF_X + 1.5, HALF_X - 1.5, 3 do
		decor(Vector3.new(1.3, 0.5, 9), at(x, -6.0, TRACK_Z), Color3.fromRGB(74, 56, 40), Enum.Material.Wood)
	end
	for _, side in { -1, 1 } do
		decor(
			Vector3.new(2 * HALF_X + 60, 0.55, 0.5),
			at(0, -5.475, TRACK_Z + side * 2.6),
			Color3.fromRGB(120, 116, 112),
			Enum.Material.Metal
		)
	end
	local display = TrainBuilder.build(at(DISPLAY_X, 0, TRACK_Z), model)
	display.model.Name = "DisplayTrain"
	-- seen from the platform, the display train's cabin lamps need no shadows, and its little
	-- table and desk lamps none at all: the ceiling globes light its windows
	-- (the headlamp's beam too: a long shadowed spot inside the hall costs frames for nothing)
	for _, descendant in display.model:GetDescendants() do
		if descendant:IsA("SpotLight") then
			descendant.Shadows = false
		elseif descendant:IsA("PointLight") then
			descendant.Shadows = false
			if descendant.Range <= 11 then
				descendant.Enabled = false
			end
		end
	end
	for _, blocker in display.doorBlockers do
		blocker.CanCollide = true
	end
	-- invisible barriers fill the open gaps between the display train's cars, from the ballast up
	-- to the roofline, so nobody walks or drops between them; their tops are flush with the roofs
	-- to walk across. Gangways are closed too: each car is its own boarding room, entered only by
	-- its door prompt (CarService), and the brake van's rear doorway is shut off its tail platform.
	local GAP_BOTTOM, GAP_TOP = -6, 9.8
	local function gapBarrier(x0: number, x1: number, z0: number, z1: number)
		local barrier = block(
			Vector3.new(x1 - x0, GAP_TOP - GAP_BOTTOM, z1 - z0),
			at(DISPLAY_X + (x0 + x1) / 2, (GAP_TOP + GAP_BOTTOM) / 2, TRACK_Z + (z0 + z1) / 2),
			Color3.new(),
			nil,
			{ transparency = 1, shadow = false }
		)
		barrier.Name = "GapBarrier"
		barrier.CanQuery = false
		barrier.CanTouch = false
	end
	for _, gap in { { -66, -63 }, { -44.5, -41.5 }, { -23, -20 }, { -1.5, 1.5 }, { 20, 23 }, { 49, 52 } } do
		gapBarrier(gap[1], gap[2], -6.5, 6.5)
	end
	gapBarrier(-90.6, -90, -2.5, 2.5)

	local function wallBlock(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): BasePart
		local part = block(size, cf, color, material)
		if material == Enum.Material.Brick then
			part:SetAttribute("LobbySurface", "Brick")
		end
		return part
	end
	-- Walls ----------------------------------------------------------------------------------------
	-- back wall with four glazed windows looking out on the storm (LobbyStorm draws it), the ticket
	-- office and the departure board; the wall is laid in courses around the openings, whose lintels
	-- stay under the roof's spring
	local WALL_LOW, WALL_HIGH = -8, WALL_TOP
	local WIN_XS, WIN_W, WIN_LOW, WIN_HIGH = { -90, -66, 66, 90 }, 10, 10.6, 20
	-- the ticket booth is set into the wall: an opening at its x span, floor to just over its roof
	local BOOTH_X0, BOOTH_X1, BOOTH_TOP = 36 - 8, 36 + 8, 11.5
	local function wallPiece(x0: number, x1: number, y0: number, y1: number)
		if x0 < BOOTH_X1 and x1 > BOOTH_X0 and y0 < BOOTH_TOP and y1 > 0 then
			-- split round the opening: below, above, left and right of it
			if y0 < 0 then
				wallPiece(x0, x1, y0, 0)
			end
			if y1 > BOOTH_TOP then
				wallPiece(x0, x1, BOOTH_TOP, y1)
			end
			local ya, yb = math.max(y0, 0), math.min(y1, BOOTH_TOP)
			if x0 < BOOTH_X0 then
				wallPiece(x0, BOOTH_X0, ya, yb)
			end
			if x1 > BOOTH_X1 then
				wallPiece(BOOTH_X1, x1, ya, yb)
			end
			return
		end
		local wall = wallBlock(
			Vector3.new(x1 - x0, y1 - y0, 2),
			at((x0 + x1) / 2, (y0 + y1) / 2, BACK_Z + 1),
			C.brick,
			Enum.Material.Brick
		)
		wall:SetAttribute("LobbySurface", "Brick")
	end
	local wallX0, wallX1 = -HALF_X - 2, HALF_X + 2
	wallPiece(wallX0, wallX1, WALL_LOW, WIN_LOW)
	wallPiece(wallX0, wallX1, WIN_HIGH, WALL_HIGH)
	local pierFrom = wallX0
	for _, x in WIN_XS do
		wallPiece(pierFrom, x - WIN_W / 2, WIN_LOW, WIN_HIGH)
		pierFrom = x + WIN_W / 2
	end
	wallPiece(pierFrom, wallX1, WIN_LOW, WIN_HIGH)
	-- a strip along the back wall, either side of the booth's opening
	local function backStrip(fn: (number, number) -> ())
		fn(-HALF_X, BOOTH_X0)
		fn(BOOTH_X1, HALF_X)
	end
	backStrip(function(x0, x1)
		local plinth = wallBlock(
			Vector3.new(x1 - x0, 1.2, 0.6),
			at((x0 + x1) / 2, 0.6, BACK_Z - 0.3),
			C.stone,
			Enum.Material.Concrete
		)
		plinth:SetAttribute("LobbySurface", "Stone")
	end)
	-- A dado of green glazed tiles above the plinth on the back wall and both end walls.
	-- The decorative cream bullnose caps were removed with the other white trim.
	local DADO_LOW, DADO_TOP = 1.2, 5.2
	backStrip(function(x0, x1)
		local dado = tiled(
			decor(
				Vector3.new(x1 - x0, DADO_TOP - DADO_LOW, 0.15),
				at((x0 + x1) / 2, (DADO_LOW + DADO_TOP) / 2, BACK_Z - 0.095),
				C.SHELL_GREEN,
				Enum.Material.CeramicTiles
			),
			"dado"
		)
		dado:SetAttribute("LobbySurface", "Tile")
	end)
	for _, side in { -1, 1 } do
		local dado = tiled(
			decor(
				Vector3.new(0.15, DADO_TOP - DADO_LOW, BACK_Z - 0.17 - EDGE_Z),
				at(side * (HALF_X - 0.095), (DADO_LOW + DADO_TOP) / 2, (EDGE_Z + BACK_Z - 0.17) / 2),
				C.SHELL_GREEN,
				Enum.Material.CeramicTiles
			),
			"dado"
		)
		dado:SetAttribute("LobbySurface", "Tile")
	end
	for _, x in WIN_XS do
		local midY, height = (WIN_LOW + WIN_HIGH) / 2, WIN_HIGH - WIN_LOW
		-- iron casement lining the opening, a pane of old glass, glazing bars in three by three lights,
		-- painted (Plastic, not Metal) so no bar glints white in the lamplight or the lightning
		for _, side in { -1, 1 } do
			decor(
				Vector3.new(0.4, height, 0.5),
				at(x + side * (WIN_W / 2 - 0.2), midY, BACK_Z + 0.45),
				C.iron,
				Enum.Material.Plastic
			)
		end
		for _, y in { WIN_LOW + 0.2, WIN_HIGH - 0.2 } do
			decor(Vector3.new(WIN_W - 0.8, 0.4, 0.5), at(x, y, BACK_Z + 0.45), C.iron, Enum.Material.Plastic)
		end
		local pane = decor(
			Vector3.new(WIN_W - 0.8, height - 0.8, 0.1),
			at(x, midY, BACK_Z + 0.6),
			Color3.fromRGB(96, 106, 124),
			Enum.Material.SmoothPlastic -- not Glass: the engine hides particles (the rain) behind Glass
		)
		pane.Transparency = 0.82
		pane.Reflectance = 0.06
		pane.Name = "StormWindow"
		pane:AddTag("StormWindow")
		for k = -1, 1, 2 do
			decor(
				Vector3.new(0.18, height - 0.8, 0.2),
				at(x + k * (WIN_W - 0.8) / 6, midY, BACK_Z + 0.42),
				C.iron,
				Enum.Material.Plastic
			)
			decor(
				Vector3.new(WIN_W - 0.8, 0.18, 0.22),
				at(x, midY + k * (height - 0.8) / 6, BACK_Z + 0.4),
				C.iron,
				Enum.Material.Plastic
			)
		end
		-- a stone sill and a lintel below the spring of the roof
		decor(
			Vector3.new(WIN_W + 1.6, 0.7, 1.2),
			at(x, WIN_LOW - 0.25, BACK_Z - 0.1),
			C.stone,
			Enum.Material.Limestone
		)
		decor(
			Vector3.new(WIN_W + 2, 1, 0.8),
			at(x, WIN_HIGH + 0.4, BACK_Z - 0.3),
			C.stone,
			Enum.Material.Limestone
		)
	end
	-- The mahogany pilasters that framed the posters came out after them: left on the bare brick they read
	-- as leftovers (owner, 12-04).
	-- the far wall across the road, its windows showing the night outside
	local farHeight = WALL_TOP + 12
	wallBlock(
		Vector3.new(2 * HALF_X + 4, farHeight, 2),
		at(0, farHeight / 2 - 12, FRONT_Z - 1),
		C.brick,
		Enum.Material.Brick
	)
	for x = -99, 99, BAY do
		decor(Vector3.new(9, 13, 0.3), at(x, 8.5, FRONT_Z + 0.15), C.iron, Enum.Material.Metal)
		decor(Vector3.new(8, 12, 0.3), at(x, 8.5, FRONT_Z + 0.4), C.night, Enum.Material.Neon).Transparency =
			0.35
		for k = -1, 1, 2 do
			decor(
				Vector3.new(0.25, 12, 0.2),
				at(x + k * 1.6, 8.5, FRONT_Z + 0.62),
				C.iron,
				Enum.Material.Metal
			)
		end
		decor(Vector3.new(10, 1.2, 0.8), at(x, 15.6, FRONT_Z + 0.4), C.stone, Enum.Material.Limestone)
	end
	-- end walls, with an arched portal where the display road runs out into the dark
	local portalLow, portalHigh = -7.25, 17
	local portalZ0, portalZ1 = TRACK_Z - 8, EDGE_Z - 0.6
	for _, side in { -1, 1 } do
		local x = side * (HALF_X + 1)
		-- platform part of the wall
		wallBlock(
			Vector3.new(2, WALL_TOP, BACK_Z - EDGE_Z),
			at(x, WALL_TOP / 2, (BACK_Z + EDGE_Z) / 2),
			C.brick,
			Enum.Material.Brick
		)
		-- road part: either side of the portal and over it
		wallBlock(
			Vector3.new(2, WALL_TOP + 12, portalZ0 - FRONT_Z),
			at(x, (WALL_TOP + 12) / 2 - 12, (portalZ0 + FRONT_Z) / 2),
			C.brick,
			Enum.Material.Brick
		)
		wallBlock(
			Vector3.new(2, 12 - 7.25, EDGE_Z - portalZ1),
			at(x, -12 + (12 - 7.25) / 2, (EDGE_Z + portalZ1) / 2),
			C.brick,
			Enum.Material.Brick
		)
		wallBlock(
			Vector3.new(2, 7.25 + WALL_TOP, EDGE_Z - portalZ1),
			at(x, (WALL_TOP - 7.25) / 2, (EDGE_Z + portalZ1) / 2),
			C.brick,
			Enum.Material.Brick
		)
		wallBlock(
			Vector3.new(2, WALL_TOP - portalHigh, portalZ1 - portalZ0),
			at(x, (WALL_TOP + portalHigh) / 2, (portalZ0 + portalZ1) / 2),
			C.brick,
			Enum.Material.Brick
		)
		decor(
			Vector3.new(2.6, 1.8, portalZ1 - portalZ0 + 3),
			at(x, portalHigh + 0.7, (portalZ0 + portalZ1) / 2),
			C.stone,
			Enum.Material.Limestone
		)
		-- the tunnel beyond: dark walls fading into nothing
		local depth = 50
		local tx = side * (HALF_X + 2 + depth / 2)
		local tunnelWidth = portalZ1 - portalZ0
		local tz = (portalZ0 + portalZ1) / 2
		decor(
			Vector3.new(depth, 1, tunnelWidth + 2),
			at(tx, portalLow - 0.5, tz),
			C.void,
			Enum.Material.Slate
		)
		decor(
			Vector3.new(depth, 1, tunnelWidth + 2),
			at(tx, portalHigh + 0.5, tz),
			C.void,
			Enum.Material.Slate
		)
		for _, wz in { portalZ0 - 0.5, portalZ1 + 0.5 } do
			decor(
				Vector3.new(depth, portalHigh - portalLow, 1),
				at(tx, (portalHigh + portalLow) / 2, wz),
				C.void,
				Enum.Material.Slate
			)
		end
		decor(
			Vector3.new(1, portalHigh - portalLow, tunnelWidth),
			at(side * (HALF_X + 2 + depth), (portalHigh + portalLow) / 2, tz),
			Color3.new(),
			Enum.Material.SmoothPlastic
		)
	end
	-- invisible bounds keep players on the platform and the road
	local bounds: { { size: Vector3, cframe: CFrame } } = {
		{ size = Vector3.new(2 * HALF_X + 10, 80, 2), cframe = at(0, 40, FRONT_Z - 0.5) },
		{ size = Vector3.new(2 * HALF_X + 10, 80, 2), cframe = at(0, 40, BACK_Z + 0.5) },
		{
			size = Vector3.new(2, 80, BACK_Z - FRONT_Z + 10),
			cframe = at(-HALF_X - 0.5, 40, (BACK_Z + FRONT_Z) / 2),
		},
		{
			size = Vector3.new(2, 80, BACK_Z - FRONT_Z + 10),
			cframe = at(HALF_X + 0.5, 40, (BACK_Z + FRONT_Z) / 2),
		},
		{
			size = Vector3.new(2 * HALF_X + 10, 2, BACK_Z - FRONT_Z + 10),
			cframe = at(0, archY(12) + 4, (BACK_Z + FRONT_Z) / 2),
		},
	}
	for _, bound in bounds do
		block(bound.size, bound.cframe, Color3.new(), nil, { transparency = 1, shadow = false })
	end

	-- Columns and trusses ------------------------------------------------------------------------
	local points: { Vector3 } = {}
	for i = 0, SEGMENTS do
		local z = FRONT_Z + (BACK_Z - FRONT_Z) * i / SEGMENTS
		table.insert(points, Vector3.new(0, archY(z), z))
	end
	for x = -99, 99, BAY do
		-- cast-iron columns on the platform: plinth, fluted shaft, collar and capital
		for _, z in { -14, 44 } do
			block(Vector3.new(2.6, 1.4, 2.6), at(x, 0.7, z), C.iron, Enum.Material.Metal)
			local shaft = Kit.post(
				model,
				SPRING - 2.6,
				1.3,
				at(x, 1.4 + (SPRING - 2.6) / 2, z),
				C.iron,
				{ material = Enum.Material.Metal }
			)
			shaft:SetAttribute("LobbyMesh", "FlutedCastIronShaft")
			shaft:SetAttribute("LobbyMeshSize", Vector3.new(1, SPRING - 2.6, 1))
			shaft:SetAttribute("LobbyMeshCFrame", at(x, 1.4 + (SPRING - 2.6) / 2, z))
			Kit.post(
				model,
				0.5,
				1.7,
				at(x, 5, z),
				C.brass,
				{ material = Enum.Material.Metal, collide = false }
			)
			local capital = Kit.post(
				model,
				1.2,
				2.2,
				at(x, SPRING - 0.6, z),
				C.ironLight,
				{ material = Enum.Material.Metal, collide = false }
			)
			capital:SetAttribute("LobbyMesh", "OrnateCastIronCapital")
			capital:SetAttribute("LobbyMeshSize", Vector3.new(1.7, 1.2, 1.7))
			capital:SetAttribute("LobbyMeshCFrame", at(x, SPRING - 0.6, z))
			-- curved brackets up into the truss
			for _, dz in { -1, 1 } do
				member(
					Vector3.new(x, SPRING - 6, z),
					Vector3.new(x, SPRING + 0.4, z + dz * 6),
					0.42,
					0.42,
					C.iron
				)
			end
		end
		-- a pendant lamp hanging from every other tie down the middle of the hall: chain, brass shade,
		-- amber globe and a soft shadowless light that fills the strip between the two column rows
		-- (one on every tie read as a ceiling full of lamps; every other tie still read as too many in the
		-- owner's two-account test, so four now, the inner two either side of the middle: at 33 the middle
		-- was left dark, round 2)
		local pendantZ = 15
		if math.abs(x) == 11 or math.abs(x) == 55 then
			decor(
				Vector3.new(0.12, SPRING + 0.3 - 19.5, 0.12),
				at(x, (SPRING + 0.3 + 19.5) / 2, pendantZ),
				C.iron,
				Enum.Material.Metal
			)
			Kit.cylinder(
				model,
				0.7,
				3,
				at(x, 19.2, pendantZ) * Kit.angles(0, 0, 90),
				C.brass,
				{ material = Enum.Material.Metal, collide = false }
			)
			local globe = gasGlass(
				model,
				Vector3.new(1.4, 1.4, 1.4),
				at(x, 18.4, pendantZ),
				Color3.fromRGB(236, 150, 72),
				0.5,
				true
			)
			fixtureLight(globe, IL.Hall.Overhead, false)
		end
		-- the truss: an arched rib, a lower chord and braces between them
		for i = 1, SEGMENTS do
			local a, b = points[i], points[i + 1]
			local thick = if i % 2 == 0 then 0.8 else 0.76
			member(Vector3.new(x, a.Y, a.Z), Vector3.new(x, b.Y, b.Z), thick, thick, C.iron)
		end
		member(
			Vector3.new(x, SPRING + 0.6, FRONT_Z + 1),
			Vector3.new(x, SPRING + 0.6, BACK_Z - 1),
			0.5,
			0.5,
			C.iron
		)
		for i = 2, SEGMENTS, 2 do
			local p = points[i]
			if p.Y > SPRING + 2 then
				member(
					Vector3.new(x, SPRING + 0.9, p.Z),
					Vector3.new(x, p.Y - 0.5, p.Z),
					0.3,
					0.3,
					C.ironLight
				)
			end
		end
	end
	-- purlins along the hall at every rib joint, carrying the roof
	for i = 2, SEGMENTS do
		local p = points[i]
		block(
			Vector3.new(2 * HALF_X, 0.5, 0.5),
			at(0, p.Y + 0.15, p.Z),
			C.iron,
			Enum.Material.Metal,
			{ collide = false, shadow = true }
		)
	end

	-- no fill lights: the hall is lit only by its lamps, pools of warm light in the dark
	-- Roof: slate over the eaves, dirty glass over the middle on glazing bars --------------------------
	for i = 1, SEGMENTS do
		local a, b = points[i], points[i + 1]
		local glazed = i > 2 and i <= SEGMENTS - 2
		local pa, pb = Vector3.new(0, a.Y + 0.65, a.Z), Vector3.new(0, b.Y + 0.65, b.Z)
		local panel = block(
			Vector3.new(2 * HALF_X + 2, 0.3, (pb - pa).Magnitude + 0.05),
			origin * Kit.between(pa, pb),
			if glazed then C.glass else C.slate,
			if glazed then Enum.Material.Glass else Enum.Material.RoofShingles,
			{ collide = false, shadow = not glazed, transparency = if glazed then 0.45 else 0 }
		)
		panel.Name = if glazed then "Glazing" else "Slates"
		if glazed then
			for x = -HALF_X + BAY / 4, HALF_X - BAY / 4, BAY / 2 do
				member(
					Vector3.new(x, a.Y + 0.42, a.Z),
					Vector3.new(x, b.Y + 0.42, b.Z),
					0.22,
					0.18,
					C.iron,
					false,
					Enum.Material.Plastic -- painted iron: Metal glints white against the lamps and the sky
				)
			end
		end
	end
	block(
		Vector3.new(2 * HALF_X + 2.4, 0.7, 2.2),
		at(0, SPRING + RISE + 1.1, (FRONT_Z + BACK_Z) / 2),
		C.slate,
		Enum.Material.Metal,
		{ collide = false }
	)
	-- brick gables close the end walls right up under the roof, so no sky shows round the arch,
	-- framed by an end truss
	for _, side in { -1, 1 } do
		local x = side * (HALF_X - 0.4)
		local wallX = side * (HALF_X + 1)
		for i = 1, SEGMENTS do
			local a, b = points[i], points[i + 1]
			local lo, hi = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
			if hi > WALL_TOP then
				-- where the bay crosses the wall top, only the part above it needs filling
				local z0, z1, base = a.Z, b.Z, lo
				if lo <= WALL_TOP then
					local cross = a.Z + (b.Z - a.Z) * (WALL_TOP - a.Y) / (b.Y - a.Y)
					if b.Y > a.Y then
						z0 = cross
					else
						z1 = cross
					end
					base = WALL_TOP
				end
				local width, zc = z1 - z0, (z0 + z1) / 2
				if base > WALL_TOP + 0.05 then
					block(
						Vector3.new(2, base - WALL_TOP, width),
						at(wallX, (base + WALL_TOP) / 2, zc),
						C.brick,
						Enum.Material.Brick,
						{ collide = false }
					)
				end
				local rise = hi - base
				if rise > 0.05 and width > 0.05 then
					-- the sloped top of the bay: a wedge whose tall side faces the higher end
					local yaw = if b.Y > a.Y then 0 else 180
					Kit.wedge(
						model,
						Vector3.new(2, rise, width),
						at(wallX, base + rise / 2, zc) * Kit.angles(0, yaw, 0),
						C.brick,
						{ material = Enum.Material.Brick, collide = false }
					)
				end
			end
		end
		for i = 1, SEGMENTS do
			local a, b = points[i], points[i + 1]
			local thick = if i % 2 == 0 then 0.9 else 0.86
			member(Vector3.new(x, a.Y, a.Z), Vector3.new(x, b.Y, b.Z), thick, thick, C.iron)
		end
		block(
			Vector3.new(0.94, 0.94, BACK_Z - FRONT_Z),
			at(x, WALL_TOP + 0.37, (FRONT_Z + BACK_Z) / 2),
			C.iron,
			Enum.Material.Metal,
			{ collide = false }
		)
	end

	-- Departure board, clock and ticket office -----------------------------------------------------------
	block(Vector3.new(44, 17, 1), at(0, 17, BACK_Z - 0.5), C.SHELL_MAHOGANY_DARK, Enum.Material.Wood)
	local board = block(Vector3.new(42, 15, 0.6), at(0, 17, BACK_Z - 1.3), C.board, nil, { collide = false })
	board.Name = "DepartureBoard"
	block(
		Vector3.new(16, 3, 0.8),
		at(0, 27.2, BACK_Z - 0.4),
		C.brass,
		Enum.Material.Metal,
		{ collide = false }
	)
	local plate =
		block(Vector3.new(15, 2.4, 0.4), at(0, 27.2, BACK_Z - 1.0), C.board, nil, { collide = false })
	label(plate, Enum.NormalId.Front, "DEPARTURES", C.porcelain)
	-- clock: brass rim, white enamel face, iron hands at ten to midnight
	local clockAt = at(0, 31.6, BACK_Z - 0.6) * Kit.angles(0, 90, 0)
	Kit.cylinder(model, 0.6, 5.4, clockAt, C.brass, { material = Enum.Material.Metal, collide = false })
	Kit.cylinder(
		model,
		0.7,
		4.8,
		clockAt * CFrame.new(-0.04, 0, 0),
		C.porcelain,
		{ material = Enum.Material.SmoothPlastic, collide = false }
	)
	-- the face points into the hall along the frame's +X
	local face = clockAt * CFrame.new(0.36, 0, 0)
	for hour = 0, 11 do
		local angle = math.rad(hour * 30)
		decor(
			Vector3.new(0.1, 0.42, 0.14),
			face * CFrame.new(0, math.cos(angle) * 2.0, math.sin(angle) * 2.0) * CFrame.Angles(-angle, 0, 0),
			C.iron,
			Enum.Material.Metal
		)
	end
	decor(
		Vector3.new(0.12, 1.5, 0.2),
		face * CFrame.new(0.04, 0, 0) * CFrame.Angles(math.rad(5), 0, 0) * CFrame.new(0, 0.75, 0),
		C.iron,
		Enum.Material.Metal
	)
	decor(
		Vector3.new(0.12, 2.0, 0.16),
		face * CFrame.new(0.1, 0, 0) * CFrame.Angles(math.rad(60), 0, 0) * CFrame.new(0, 1.0, 0),
		C.iron,
		Enum.Material.Metal
	)
	local boothCounter: BasePart? = nil -- its marble top: the Supplies counter (Services/LobbyService)
	-- the ticket office: one booth east of the board, as wide and tall as the old office front, open at
	-- the front over a brass-topped counter, with room behind it for the clerk: a ticket rack of
	-- Edmondson cards, a date press, a stool and an oil lamp
	do
		local tx, W, H, D = 36, 16, 11, 6.5
		-- the booth sits back in the wall: its open front is flush with the wall face
		local BZ = BACK_Z + D
		local front = BZ - D
		local panel = Kit.shade(C.wood, 0.9)
		-- back boarding, side walls and the roof, each panelled
		block(Vector3.new(W - 1.2, H, 0.7), at(tx, H / 2, BZ - 0.35), C.wood, Enum.Material.WoodPlanks)
		for _, side in { -1, 1 } do
			local x = tx + side * (W / 2 - 0.3)
			block(Vector3.new(0.6, H, D), at(x, H / 2, front + D / 2), C.wood, Enum.Material.WoodPlanks)
			decor(
				Vector3.new(0.08, 3.4, D - 2),
				at(x - side * 0.34, 2.2, front + D / 2 - 0.3),
				panel,
				Enum.Material.Wood
			)
			decor(
				Vector3.new(0.08, 4.6, D - 2),
				at(x - side * 0.34, 7.6, front + D / 2 - 0.3),
				panel,
				Enum.Material.Wood
			)
			-- a turned post at each front corner
			Kit.post(
				model,
				H,
				0.7,
				at(tx + side * (W / 2 - 0.35), H / 2, front + 0.35),
				Kit.shade(C.wood, 0.8),
				{
					material = Enum.Material.Wood,
				}
			)
		end
		block(
			Vector3.new(W + 0.6, 0.5, D + 0.4),
			at(tx, H + 0.25, front + D / 2 - 0.2),
			Kit.shade(C.wood, 0.8),
			Enum.Material.Wood
		)
		-- the fascia over the opening with the board on it
		decor(
			Vector3.new(W - 1.4, 1.8, 0.4),
			at(tx, H - 0.9, front + 0.2),
			Kit.shade(C.wood, 0.85),
			Enum.Material.Wood
		)
		-- counter: panelled front, marble-grey top with a brass edge, a brass grille rail on short posts
		block(Vector3.new(W - 1.4, 3.6, 1.2), at(tx, 1.8, front + 0.6), C.wood, Enum.Material.WoodPlanks)
		for k = -2, 2 do
			decor(Vector3.new(2.2, 2.2, 0.06), at(tx + k * 2.7, 1.9, front - 0.03), panel, Enum.Material.Wood)
		end
		boothCounter =
			block(Vector3.new(W - 1.2, 0.25, 1.6), at(tx, 3.725, front + 0.6), C.marble, Enum.Material.Marble)
		decor(Vector3.new(W - 1.2, 0.14, 0.14), at(tx, 3.62, front - 0.22), C.brass, Enum.Material.Metal)
		for k = -3, 3 do
			Kit.post(model, 1.3, 0.1, at(tx + k * 2, 4.5, front + 1.2), C.brass, {
				material = Enum.Material.Metal,
				collide = false,
			})
		end
		decor(Vector3.new(W - 2, 0.12, 0.12), at(tx, 5.2, front + 1.2), C.brass, Enum.Material.Metal)
		-- the clerk's side: the ticket rack (pigeonholes of card tickets), a date press, a stool, a lamp
		local rackAt = at(tx - 3, 6.4, BZ - 0.75)
		decor(Vector3.new(6, 3.6, 0.3), rackAt, Kit.shade(C.wood, 0.75), Enum.Material.Wood)
		local CARDS =
			{ Color3.fromRGB(196, 176, 120), Color3.fromRGB(150, 168, 186), Color3.fromRGB(176, 120, 110) }
		for row = 0, 3 do
			for col = 0, 7 do
				decor(
					Vector3.new(0.5, 0.55, 0.1),
					rackAt * CFrame.new(-2.45 + col * 0.7, -1.2 + row * 0.8, -0.2),
					CARDS[(row + col) % 3 + 1],
					Enum.Material.SmoothPlastic
				)
			end
		end
		decor(Vector3.new(1, 0.9, 0.8), at(tx + 4, 4.3, front + 0.8), C.iron, Enum.Material.Metal) -- date press
		decor(Vector3.new(0.3, 0.6, 0.3), at(tx + 4, 5.0, front + 0.8), C.brass, Enum.Material.Metal)
		decor(
			Vector3.new(1.6, 0.12, 1.1),
			at(tx - 4.5, 3.91, front + 0.7),
			Color3.fromRGB(62, 40, 34),
			Enum.Material.Leather
		) -- ledger
		Kit.cylinder(model, 0.2, 1.4, at(tx + 1.5, 2.6, BZ - 3) * Kit.angles(0, 0, 90), C.wood, {
			material = Enum.Material.Wood,
		})
		Kit.post(model, 2.5, 0.2, at(tx + 1.5, 1.25, BZ - 3), C.iron, { material = Enum.Material.Metal })
		seatAt(at(tx + 1.5, 2.6, BZ - 3), 1.2, "Stool")
		local lampGlass = Kit.neon(model, Vector3.new(0.5, 0.7, 0.5), at(tx + 6, 4.3, front + 1.1), C.flame)
		lampGlass.Transparency = 0.2
		decor(Vector3.new(0.7, 0.2, 0.7), at(tx + 6, 3.95, front + 1.1), C.brass, Enum.Material.Metal)
	end

	-- Outfitter kiosk -------------------------------------------------------------------------------------
	local kx, kz = 54, 36
	block(Vector3.new(14, 4, 4), at(kx, 2, kz), C.wood, Enum.Material.WoodPlanks)
	block(Vector3.new(14.6, 0.4, 4.6), at(kx, 4.2, kz), C.brass, Enum.Material.Metal)
	for _, x in { -6.5, 6.5 } do
		Kit.post(model, 11, 0.6, at(kx + x, 5.5, kz - 1.5), C.iron, { material = Enum.Material.Metal })
		-- the awning's back edge rests on a slim post standing on the floor (nothing is built under it)
		Kit.post(model, 11.8, 0.4, at(kx + x, 6.1, kz + 5.6), C.iron, { material = Enum.Material.Metal })
		Kit.post(model, 0.3, 0.7, at(kx + x, 0.15, kz + 5.6), C.iron, { material = Enum.Material.Metal })
	end
	for i = 0, 6 do
		decor(
			Vector3.new(2, 0.3 + (i % 2) * 0.04, 8),
			at(kx - 6 + i * 2, 11.2 + (i % 2) * 0.02, kz + 2) * Kit.angles(-12, 0, 0),
			if i % 2 == 0 then C.canvas else C.glazed,
			Enum.Material.Fabric
		)
	end
	local outfitterSign = decor(Vector3.new(13.4, 2.4, 0.4), at(kx, 13.2, kz - 1.8), C.board) -- its ends on the two posts
	label(outfitterSign, Enum.NormalId.Front, "OUTFITTER", C.gilt)
	local outfitter = block(
		Vector3.new(12, 6, 4),
		at(kx, 3, kz - 2.5),
		Color3.new(),
		nil,
		{ transparency = 1, collide = false, shadow = false }
	)
	outfitter.Name = "OutfitterPrompt"
	local kioskLamp = Kit.neon(model, Vector3.new(1, 1, 1), at(kx, 10, kz), C.warm, Enum.PartType.Ball)
	fixtureLight(kioskLamp, IL.Hall.Kiosk)

	-- The Company's lines: a route board in a carved frame, gilt on it ------------------------------------
	local lx, lz = -54, 36
	block(Vector3.new(18, 13, 1.2), at(lx, 8.5, lz + 4.2), C.SHELL_MAHOGANY, Enum.Material.Wood)
	block(
		Vector3.new(19.4, 1, 1.6),
		at(lx, 15.5, lz + 4.2),
		Kit.shade(C.SHELL_MAHOGANY, 0.8),
		Enum.Material.Wood
	)
	block(
		Vector3.new(12, 1.4, 1.4),
		at(lx, 16.7, lz + 4.2),
		Kit.shade(C.SHELL_MAHOGANY, 0.8),
		Enum.Material.Wood
	)
	Kit.ball(model, 1.2, at(lx, 18, lz + 4.2), C.brass, { material = Enum.Material.Metal, collide = false })
	for _, x in { -8.4, 8.4 } do
		Kit.post(
			model,
			15,
			0.7,
			at(lx + x, 7.5, lz + 4.4),
			C.SHELL_MAHOGANY_DARK,
			{ material = Enum.Material.Wood }
		)
	end
	local ledgerFace = decor(
		Vector3.new(16.6, 11.4, 0.3),
		at(lx, 8.5, lz + 3.45),
		Color3.fromRGB(28, 50, 42),
		Enum.Material.Fabric
	)
	for _, y in { -5.85, 5.85 } do
		decor(Vector3.new(16.9, 0.3, 0.2), at(lx, 8.5 + y, lz + 3.25), C.brass, Enum.Material.Metal)
	end
	for _, x in { -8.4, 8.4 } do
		decor(Vector3.new(0.3, 11.4, 0.24), at(lx + x, 8.5, lz + 3.23), C.brass, Enum.Material.Metal)
	end
	do
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.CanvasSize = Vector2.new(1000, 690)
		gui.LightInfluence = 0.85
		gui.Parent = ledgerFace
		local gold = Color3.fromRGB(232, 196, 118)
		local pale = C.porcelain
		local function text(content: string, font: Font, color: Color3, pos: UDim2, size: UDim2)
			local t = Instance.new("TextLabel")
			t.BackgroundTransparency = 1
			t.Position = pos
			t.Size = size
			t.FontFace = font
			t.Text = content
			t.TextColor3 = color
			t.TextScaled = true
			t.Parent = gui
			return t
		end
		text(
			Premise.Board,
			Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold),
			gold,
			UDim2.fromScale(0.08, 0.04),
			UDim2.fromScale(0.84, 0.17)
		)
		for i, line in Premise.BoardLines do
			text(
				line,
				Font.new("rbxasset://fonts/families/Oswald.json"),
				pale,
				UDim2.fromScale(0.07, 0.29 + (i - 1) * 0.22),
				UDim2.fromScale(0.86, 0.16)
			)
		end
	end
	-- two gooseneck lamps lean over the board
	for _, x in { -5, 5 } do
		decor(Vector3.new(0.3, 0.3, 2.2), at(lx + x, 15.2, lz + 2.6), C.brass, Enum.Material.Metal)
		decor(
			Vector3.new(1.4, 0.5, 0.9),
			at(lx + x, 14.95, lz + 1.6),
			Color3.fromRGB(40, 62, 52),
			Enum.Material.Metal
		)
		local bulb = Kit.neon(
			model,
			Vector3.new(0.6, 0.6, 0.6),
			at(lx + x, 14.5, lz + 1.6),
			C.warm,
			Enum.PartType.Ball
		)
		fixtureLight(bulb, IL.Hall.Bulb)
	end
	local ledger = block(
		Vector3.new(12, 6, 4),
		at(lx, 3, lz + 1),
		Color3.new(),
		nil,
		{ transparency = 1, collide = false, shadow = false }
	)
	ledger.Name = "LedgerPrompt"

	-- Benches: cast-iron ends, slatted seat and back -----------------------------------------------------------
	local function bench(x: number, z: number, facing: number)
		local frame = at(x, 0, z) * Kit.angles(0, if facing > 0 then 0 else 180, 0)
		local function part(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material)
			Kit.block(model, size, frame * cf, color, { material = material, collide = true, shadow = true })
		end
		for _, sx in { -4.75, 4.75 } do
			part(Vector3.new(0.3, 1.6, 0.3), CFrame.new(sx, 0.8, -0.75), C.iron, Enum.Material.Metal)
			part(
				Vector3.new(0.32, 3.7, 0.3),
				CFrame.new(sx, 1.85, 0.95) * Kit.angles(-12, 0, 0),
				C.iron,
				Enum.Material.Metal
			)
			part(Vector3.new(0.26, 0.24, 1.9), CFrame.new(sx, 1.47, 0), C.iron, Enum.Material.Metal)
			part(Vector3.new(0.36, 0.18, 1.7), CFrame.new(sx, 2.55, -0.25), C.iron, Enum.Material.Metal)
			part(Vector3.new(0.22, 0.95, 0.22), CFrame.new(sx, 2.0, -0.8), C.iron, Enum.Material.Metal)
		end
		for k = -1, 1 do
			part(
				Vector3.new(9.2, 0.15, 0.48),
				CFrame.new(0, 1.665, k * 0.56),
				Kit.shade(C.SHELL_MAHOGANY, 1 + k * 0.04),
				Enum.Material.WoodPlanks
			)
		end
		for k = 0, 2 do
			local y = 2.25 + k * 0.6
			part(
				Vector3.new(9.2, 0.42, 0.14),
				-- on the back of the uprights, leaning with them (they lean toward the seat)
				CFrame.new(0, y, 1.175 - (y - 1.85) * math.tan(math.rad(12))) * Kit.angles(-12, 0, 0),
				Kit.shade(C.SHELL_MAHOGANY, 0.96 + k * 0.04),
				Enum.Material.WoodPlanks
			)
		end
		for _, sx in { -3, 0, 3 } do
			seatAt(frame * CFrame.new(sx, 1.6, 0), 2.6, "Bench")
		end
	end
	for _, x in { -80, -30, 30, 80 } do
		bench(x, 8, 1)
		bench(x, 52, -1)
	end

	-- Books against the back wall: glazed-door bookcases of cloth-bound volumes under three of the
	-- windows, a railway bookstall where the second ticket office stood, a rack of fire buckets ----------
	local CLOTH = {
		Color3.fromRGB(92, 34, 32), -- oxblood
		Color3.fromRGB(38, 56, 44), -- bottle green
		Color3.fromRGB(34, 40, 62), -- navy
		Color3.fromRGB(96, 72, 44), -- tan calf
		Color3.fromRGB(58, 40, 52), -- plum
		Color3.fromRGB(124, 104, 70), -- worn buckram
	}
	-- A shelf of books standing between x0 and x1 (local to `frame`), each its own height and width.
	local function bookRow(frame: CFrame, x0: number, x1: number, y: number, depth: number, seed: number)
		local x, k = x0, seed
		while x < x1 - 0.3 do
			k += 1
			local w = 0.22 + (k * 7 % 5) * 0.05
			local h = 0.95 + (k * 11 % 7) * 0.06
			if x + w > x1 then
				break
			end
			-- now and then a book leans on its neighbour
			local lean = if k % 9 == 0 then 12 else 0
			decor(
				Vector3.new(w - 0.03, h, depth - (k % 3) * 0.08),
				frame * CFrame.new(x + w / 2, y + h / 2, 0) * Kit.angles(0, 0, lean),
				CLOTH[k % #CLOTH + 1],
				Enum.Material.Fabric
			)
			x += w + (if lean > 0 then 0.25 else 0)
		end
	end
	-- A bookcase standing on `frame` (its doors face the frame's -Z), with one unseen solid box
	local function bookcase(frame: CFrame, width: number, seed: number)
		local height, depth = 8.4, 1.6
		local solid = Kit.block(
			model,
			Vector3.new(width, height, depth),
			frame * CFrame.new(0, height / 2, 0),
			Color3.new(),
			{
				transparency = 1,
				shadow = false,
			}
		)
		solid.Name = "BookcaseCollider"
		solid.CanQuery = false
		local wood = Kit.shade(C.wood, 0.85)
		block(
			Vector3.new(width + 0.2, 0.6, depth + 0.2),
			frame * CFrame.new(0, 0.3, 0),
			wood,
			Enum.Material.Wood
		)
		for _, side in { -1, 1 } do
			block(
				Vector3.new(0.3, height, depth),
				frame * CFrame.new(side * (width / 2 - 0.15), height / 2, 0),
				wood,
				Enum.Material.Wood
			)
		end
		decor(
			Vector3.new(width - 0.6, height - 0.6, 0.12),
			frame * CFrame.new(0, height / 2 + 0.3, depth / 2 - 0.06),
			Kit.shade(wood, 0.8),
			Enum.Material.Wood
		)
		block(
			Vector3.new(width + 0.5, 0.4, depth + 0.4),
			frame * CFrame.new(0, height + 0.2, 0),
			wood,
			Enum.Material.Wood
		)
		decor(
			Vector3.new(width + 0.7, 0.2, depth + 0.55),
			frame * CFrame.new(0, height + 0.5, 0),
			Kit.shade(wood, 1.2),
			Enum.Material.Wood
		)
		for shelf = 0, 3 do
			local y = 0.6 + shelf * 1.95
			if shelf > 0 then
				decor(
					Vector3.new(width - 0.6, 0.14, depth - 0.15),
					frame * CFrame.new(0, y - 0.07, 0.07),
					wood,
					Enum.Material.Wood
				)
			end
			bookRow(frame, -width / 2 + 0.4, width / 2 - 0.4, y, depth - 0.45, seed + shelf * 13)
		end
		-- glazed doors on the upper half, a brass knob between them
		for _, side in { -1, 1 } do
			local door = decor(
				Vector3.new(width / 2 - 0.4, height / 2 - 0.3, 0.06),
				frame * CFrame.new(side * (width / 4 - 0.05), height * 0.73, -depth / 2 - 0.06),
				Color3.fromRGB(150, 170, 168),
				Enum.Material.SmoothPlastic
			)
			door.Transparency = 0.85
			decor(
				Vector3.new(0.12, height / 2 - 0.3, 0.1),
				frame * CFrame.new(side * (width / 2 - 0.42), height * 0.73, -depth / 2 - 0.12),
				wood,
				Enum.Material.Wood
			)
		end
		Kit.ball(model, 0.2, frame * CFrame.new(0, height * 0.6, -depth / 2 - 0.16), C.brass, {
			material = Enum.Material.Metal,
			collide = false,
		})
	end
	bookcase(at(-90, 0, BACK_Z - 1.2), 9, 3)
	bookcase(at(66, 0, BACK_Z - 1.2), 9, 41)
	bookcase(at(90, 0, BACK_Z - 1.2), 9, 77)

	-- the bookstall: back shelves of books and yellowbacks, a sloped counter of papers and periodicals
	do
		local bx = -36
		local frame = at(bx, 0, BACK_Z - 1.3)
		local wood = Kit.shade(C.wood, 0.95)
		block(Vector3.new(14, 9, 1.4), frame * CFrame.new(0, 4.5, 0.5), wood, Enum.Material.WoodPlanks)
		for row = 0, 3 do
			local y = 1.2 + row * 1.9
			decor(
				Vector3.new(13, 0.14, 1.1),
				frame * CFrame.new(0, y - 0.07, -0.65),
				Kit.shade(wood, 0.8),
				Enum.Material.Wood
			)
			bookRow(frame * CFrame.new(0, 0, -0.65), -6.3, 6.3, y, 0.9, 101 + row * 17)
		end
		block(Vector3.new(13, 2.6, 1.4), frame * CFrame.new(0, 1.3, -2.6), wood, Enum.Material.WoodPlanks)
		local slope = frame * CFrame.new(0, 2.85, -2.6) * Kit.angles(-18, 0, 0)
		block(Vector3.new(13.2, 0.2, 1.8), slope, Kit.shade(wood, 1.15), Enum.Material.Wood)
		local PAPERS =
			{ Color3.fromRGB(196, 186, 160), Color3.fromRGB(170, 160, 134), Color3.fromRGB(150, 160, 152) }
		for i = 0, 9 do
			decor(
				Vector3.new(1.1, 0.06, 1.4),
				slope * CFrame.new(-5.8 + i * 1.28, 0.13, 0) * Kit.angles(0, (i * 5 % 9) - 4, 0),
				PAPERS[i % 3 + 1],
				Enum.Material.SmoothPlastic
			)
		end
	end

	-- leather fire buckets on an iron rail, by the bookstall
	do
		local rail = at(-50, 6.6, BACK_Z - 0.45)
		decor(Vector3.new(6.6, 0.25, 0.25), rail, C.iron, Enum.Material.Metal)
		for i = 0, 3 do
			local hook = rail * CFrame.new(-2.4 + i * 1.6, 0, 0)
			decor(
				Vector3.new(0.12, 0.5, 0.12),
				hook * CFrame.new(0, -0.3, -0.25),
				C.iron,
				Enum.Material.Metal
			)
			Kit.post(model, 1.5, 1.1, hook * CFrame.new(0, -1.4, -0.7), Color3.fromRGB(122, 36, 30), {
				material = Enum.Material.Leather,
				collide = false,
			})
			Kit.cylinder(
				model,
				0.12,
				1.2,
				hook * CFrame.new(0, -0.62, -0.7) * Kit.angles(0, 0, 90),
				C.brass,
				{
					material = Enum.Material.Metal,
					collide = false,
				}
			)
		end
	end

	-- The end walls carry no posters (owner 11-29: posters and signs out); HallWear lays damp, spalled
	-- brick and ivy where they hung

	-- The waiting corner at the west end: a stove, armchairs on a rug, books and a palm ----------------
	local wx, wz = -98, 50
	decor(Vector3.new(16, 0.08, 18), at(wx, 0.04, wz), Color3.fromRGB(110, 36, 34), Enum.Material.Fabric)
	decor(Vector3.new(13, 0.1, 15), at(wx, 0.05, wz), Color3.fromRGB(150, 110, 60), Enum.Material.Fabric)
	-- the stove: squat cast iron with a glowing grate, its flue climbing into the dark
	local stoveAt = at(wx - 10, 0, wz)
	Kit.post(model, 3.6, 3.2, stoveAt * CFrame.new(0, 1.8, 0), C.iron, { material = Enum.Material.Metal })
	block(Vector3.new(3.8, 0.4, 3.8), stoveAt * CFrame.new(0, 3.8, 0), C.ironLight, Enum.Material.Metal)
	Kit.post(
		model,
		26,
		0.9,
		stoveAt * CFrame.new(0, 17, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	local grate = Kit.neon(
		model,
		Vector3.new(0.1, 0.8, 1.4),
		stoveAt * CFrame.new(1.62, 1.4, 0),
		Color3.fromRGB(255, 120, 50)
	)
	fixtureLight(grate, IL.Hall.Stove)
	local chairColor = Color3.fromRGB(70, 92, 76)
	local function armchair(x: number, z: number, yaw: number, wide: number)
		local f = at(x, 0, z) * Kit.angles(0, yaw, 0)
		block(Vector3.new(wide, 1.3, 2.8), f * CFrame.new(0, 0.95, 0), chairColor, Enum.Material.Fabric)
		block(
			Vector3.new(wide - 0.6, 0.35, 2.3),
			f * CFrame.new(0, 1.77, -0.1),
			Kit.shade(chairColor, 1.15),
			Enum.Material.Fabric
		)
		block(
			Vector3.new(wide + 0.2, 3.2, 0.7),
			f * CFrame.new(0, 2.0, 1.25),
			chairColor,
			Enum.Material.Fabric
		)
		for _, s in { -1, 1 } do
			block(
				Vector3.new(0.6, 1.0, 2.9),
				f * CFrame.new(s * (wide / 2 + 0.3), 2.0, -0.05),
				Kit.shade(chairColor, 0.9),
				Enum.Material.Fabric
			)
		end
		for _, s in { -1, 1 } do
			for _, t in { -1, 1 } do
				decor(
					Vector3.new(0.3, 0.3, 0.3),
					f * CFrame.new(s * (wide / 2 - 0.3), 0.15, t * 1.1),
					C.wood,
					Enum.Material.Wood
				)
			end
		end
	end
	-- the two armchairs turned in toward the stove from either side, so the settee looks between them at
	-- the fire rather than at their backs (owner, 12-04: "the couch is in an awkward position")
	for _, dz in { -5.5, 5.5 } do
		local cx, cz = wx - 3.5, wz + dz
		local yaw = math.deg(math.atan2(cx - (wx - 10), cz - wz)) -- the chair's front (-Z) toward the stove
		armchair(cx, cz, yaw, 3)
		seatAt(at(cx, 0, cz) * Kit.angles(0, yaw, 0) * CFrame.new(0, 1.75, -0.1), 2.2, "Armchair")
	end
	armchair(wx + 4, wz, 90, 7)
	for _, sx in { -1.6, 1.6 } do
		seatAt(at(wx + 4, 0, wz) * Kit.angles(0, 90, 0) * CFrame.new(sx, 1.75, -0.1), 3, "Settee")
	end
	-- a side table with a lamp between the chairs, and a pot of tea gone cold
	Kit.post(model, 2.4, 0.4, at(wx - 3, 1.2, wz), C.wood, { material = Enum.Material.Wood })
	Kit.cylinder(
		model,
		0.2,
		2.2,
		at(wx - 3, 2.5, wz) * Kit.angles(0, 0, 90),
		C.wood,
		{ material = Enum.Material.Wood }
	)
	Kit.post(
		model,
		1.6,
		0.2,
		at(wx - 3, 3.4, wz + 0.4),
		C.brass,
		{ material = Enum.Material.Metal, collide = false }
	)
	local shade = Kit.post(
		model,
		0.9,
		1.3,
		at(wx - 3, 4.45, wz + 0.4),
		Color3.fromRGB(34, 92, 70),
		{ material = Enum.Material.Glass, collide = false }
	)
	fixtureLight(shade, IL.Hall.TableLamp)
	Kit.ball(
		model,
		0.7,
		at(wx - 3, 2.95, wz - 0.5),
		C.porcelain,
		{ material = Enum.Material.SmoothPlastic, collide = false }
	)
	-- a bookcase against the end wall and a palm by the stove
	bookcase(at(-HALF_X + 1.2, 0, wz + 13) * Kit.angles(0, -90, 0), 9, 59)
	-- the palm: a glazed pot with a rolled rim and soil, a ringed trunk and fronds arching out and down
	local potAt = at(wx - 10, 0, wz + 10)
	local LEAF = Color3.fromRGB(56, 92, 52)
	Kit.post(model, 2.2, 2.4, potAt * CFrame.new(0, 1.1, 0), Color3.fromRGB(150, 84, 58), {
		material = Enum.Material.Plastic,
	})
	Kit.cylinder(
		model,
		0.4,
		2.8,
		potAt * CFrame.new(0, 2.2, 0) * Kit.angles(0, 0, 90),
		Color3.fromRGB(128, 70, 48),
		{
			material = Enum.Material.Plastic,
		}
	)
	Kit.cylinder(
		model,
		0.1,
		2.3,
		potAt * CFrame.new(0, 2.37, 0) * Kit.angles(0, 0, 90),
		Color3.fromRGB(44, 32, 24),
		{
			material = Enum.Material.Ground,
			collide = false,
		}
	)
	for k = 0, 3 do
		Kit.post(
			model,
			0.9,
			0.5 - k * 0.05,
			potAt * CFrame.new(0, 2.8 + k * 0.85, 0),
			Color3.fromRGB(96, 74, 50),
			{
				material = Enum.Material.Wood,
				collide = false,
			}
		)
	end
	local crown = potAt * CFrame.new(0, 6.0, 0)
	for f = 0, 7 do
		-- each frond: four lengths, narrowing and drooping further at each joint
		local cf = crown * Kit.angles(0, f * 45 + (f % 2) * 20, 0) * Kit.angles(-(35 - (f % 2) * 12), 0, 0)
		for seg = 0, 3 do
			local length = 1.3 - seg * 0.12
			local width = 1.3 - seg * 0.25
			Kit.block(
				model,
				Vector3.new(width, 0.08, length),
				cf * CFrame.new(0, 0, -length / 2),
				Kit.shade(LEAF, 1 - seg * 0.06),
				{
					material = Enum.Material.SmoothPlastic,
					collide = false,
					shadow = false,
				}
			)
			cf = cf * CFrame.new(0, 0, -length) * Kit.angles(-14, 0, 0)
		end
	end

	-- The tea room at the east end: soup on the stove, nobody leaves hungry -----------------------------
	local tx, tz = 100, 48
	block(Vector3.new(3, 3.6, 16), at(tx + 6, 1.8, tz), C.wood, Enum.Material.WoodPlanks)
	block(Vector3.new(3.6, 0.3, 16.6), at(tx + 6, 3.75, tz), C.marble, Enum.Material.Marble)
	block(Vector3.new(0.3, 2.6, 15), at(tx + 4.35, 1.6, tz), Kit.shade(C.wood, 0.8), Enum.Material.Wood)
	local urn = Kit.post(
		model,
		2.4,
		1.6,
		at(tx + 6, 5.1, tz - 4),
		C.brass,
		{ material = Enum.Material.Metal, collide = false }
	)
	Kit.ball(
		model,
		1.0,
		at(tx + 6, 6.5, tz - 4),
		C.brass,
		{ material = Enum.Material.Metal, collide = false }
	)
	local steam = Instance.new("ParticleEmitter")
	steam.Texture = "rbxasset://textures/particles/smoke_main.dds"
	steam.Color = ColorSequence.new(Color3.fromRGB(230, 230, 230))
	steam.Rate = 3
	steam.Lifetime = NumberRange.new(1.5, 2.5)
	steam.Speed = NumberRange.new(1, 2)
	steam.EmissionDirection = Enum.NormalId.Top
	steam.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 2) })
	steam.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
	steam.Parent = urn
	for k = 0, 3 do
		Kit.post(
			model,
			0.6,
			0.6,
			at(tx + 5.4, 4.2, tz - 1 + k * 1.1),
			C.porcelain,
			{ material = Enum.Material.SmoothPlastic, collide = false }
		)
	end
	for _, dz in { 3, 6 } do
		Kit.post(
			model,
			0.2,
			1.8,
			at(tx + 6, 4.0, tz + dz),
			C.porcelain,
			{ material = Enum.Material.Marble, collide = false }
		)
		Kit.ball(
			model,
			1.0,
			at(tx + 6, 4.4, tz + dz),
			Color3.fromRGB(150, 70, 60),
			{ material = Enum.Material.SmoothPlastic, collide = false }
		)
		Kit.ball(
			model,
			1.7,
			at(tx + 6, 4.6, tz + dz),
			C.glass,
			{ material = Enum.Material.Glass, collide = false, transparency = 0.6 }
		)
	end
	local pendant =
		Kit.neon(model, Vector3.new(0.8, 0.8, 0.8), at(tx + 4, 11, tz), C.warm, Enum.PartType.Ball)
	-- the rod reaches down to the lamp
	Kit.post(
		model,
		9,
		0.12,
		at(tx + 4, 15.85, tz),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	fixtureLight(pendant, IL.Hall.Pendant)
	for _, dz in { -6, 6 } do
		local tableAt = at(tx - 6, 0, tz + dz)
		Kit.post(model, 2.8, 0.5, tableAt * CFrame.new(0, 1.4, 0), C.iron, { material = Enum.Material.Metal })
		Kit.cylinder(
			model,
			0.25,
			3.6,
			tableAt * CFrame.new(0, 2.92, 0) * Kit.angles(0, 0, 90),
			C.marble,
			{ material = Enum.Material.Marble }
		)
		for _, s in { -1, 1 } do
			local seat = tableAt * CFrame.new(s * 2.8, 0, 0)
			Kit.post(
				model,
				1.9,
				0.3,
				seat * CFrame.new(0, 0.95, 0),
				C.iron,
				{ material = Enum.Material.Metal }
			)
			Kit.cylinder(
				model,
				0.25,
				1.6,
				seat * CFrame.new(0, 2.0, 0) * Kit.angles(0, 0, 90),
				C.SHELL_MAHOGANY,
				{ material = Enum.Material.Wood }
			)
			local back = block(
				Vector3.new(0.25, 2.2, 1.4),
				seat * CFrame.new(s * 0.75, 3.2, 0),
				C.SHELL_MAHOGANY,
				Enum.Material.Wood,
				{ collide = false }
			)
			back:SetAttribute("LobbyMesh", "BentwoodChairBack")
			back:SetAttribute("LobbyMeshSize", Vector3.new(1.4, 2.2, 0.25))
			back:SetAttribute("LobbyMeshCFrame", seat * CFrame.new(s * 0.75, 3.2, 0) * Kit.angles(0, 90, 0))
			seatAt(seat * CFrame.new(0, 2.05, 0) * Kit.angles(0, s * 90, 0), 1.4, "Chair")
		end
	end

	-- An upright piano under the departure board, its fallboard up as though someone just stopped
	-- playing: rosewood case on a toe plinth, panelled knee board, turned consoles under the key bed,
	-- red silk behind the fretwork, brass candle sconces, music on the desk; a buttoned piano chair
	-- before it and a candle stand at its left
	local pianoAt = at(0, 0, 67)
	local ROSE = Color3.fromRGB(46, 30, 24)
	local roseLight, roseDark = Kit.shade(ROSE, 1.3), Kit.shade(ROSE, 0.75)
	local SILK = Color3.fromRGB(110, 36, 34)
	local PAPER = Color3.fromRGB(214, 200, 168)
	local WOOD = { material = Enum.Material.Wood, collide = false }
	local function piece(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?)
		return decor(size, pianoAt * cf, color, material or Enum.Material.Wood)
	end
	block(Vector3.new(6.2, 0.35, 2.5), pianoAt * CFrame.new(0, 0.175, 0.4), roseDark, Enum.Material.Wood)
	block(Vector3.new(5.4, 1.9, 2.0), pianoAt * CFrame.new(0, 1.3, 0.5), ROSE, Enum.Material.Wood)
	for _, s in { -1, 1 } do
		-- knee-board panels, each with a sunk moulding
		piece(Vector3.new(2.3, 1.3, 0.06), CFrame.new(s * 1.3, 1.3, -0.53), roseLight)
		piece(Vector3.new(1.9, 0.95, 0.05), CFrame.new(s * 1.3, 1.3, -0.585), ROSE)
		-- case sides, the key bed's cheek blocks and the turned consoles under it
		block(Vector3.new(0.3, 4.4, 2.3), pianoAt * CFrame.new(s * 2.85, 2.55, 0.4), ROSE, Enum.Material.Wood)
		piece(Vector3.new(0.34, 0.6, 1.3), CFrame.new(s * 2.67, 2.75, -1.15), roseLight)
		Kit.post(model, 1.9, 0.36, pianoAt * CFrame.new(s * 2.62, 1.3, -1.55), ROSE, WOOD)
		for _, y in { 0.45, 1.3, 2.18 } do
			Kit.ball(model, 0.48, pianoAt * CFrame.new(s * 2.62, y, -1.55), roseLight, WOOD)
		end
		-- a swing-arm brass sconce with an unlit candle either side of the music desk
		piece(Vector3.new(0.12, 0.12, 0.7), CFrame.new(s * 2.45, 3.9, -0.45), C.brass, Enum.Material.Metal)
		Kit.cylinder(
			model,
			0.06,
			0.5,
			pianoAt * CFrame.new(s * 2.45, 3.98, -0.8) * Kit.angles(0, 0, 90),
			C.brass,
			{ material = Enum.Material.Metal, collide = false }
		)
		Kit.post(
			model,
			0.6,
			0.16,
			pianoAt * CFrame.new(s * 2.45, 4.31, -0.8),
			PAPER,
			{ material = Enum.Material.SmoothPlastic, collide = false }
		)
		-- brass pedals on the plinth
		piece(Vector3.new(0.26, 0.08, 0.6), CFrame.new(s * 0.32, 0.4, -0.95), C.brass, Enum.Material.Metal)
	end
	-- upper case: red silk behind fretwork, a carved rail top and bottom
	block(Vector3.new(5.4, 2.1, 1.6), pianoAt * CFrame.new(0, 3.8, 0.7), ROSE, Enum.Material.Wood)
	piece(Vector3.new(4.6, 1.5, 0.06), CFrame.new(0, 3.95, -0.13), SILK, Enum.Material.Fabric)
	for k = -4, 4 do
		piece(Vector3.new(0.09, 1.5, 0.06), CFrame.new(k * 0.52, 3.95, -0.19), roseLight)
	end
	for _, y in { 3.15, 4.75 } do
		piece(Vector3.new(5.0, 0.16, 0.12), CFrame.new(0, y, -0.2), roseLight)
	end
	Kit.ball(model, 0.42, pianoAt * CFrame.new(0, 3.95, -0.26), C.brass, {
		material = Enum.Material.Metal,
		collide = false,
	})
	-- lid with a moulded edge
	block(Vector3.new(6.0, 0.25, 2.6), pianoAt * CFrame.new(0, 4.92, 0.4), ROSE, Enum.Material.Wood)
	piece(Vector3.new(6.12, 0.1, 2.7), CFrame.new(0, 4.74, 0.4), roseDark)
	-- key bed, keyslip, the keys (52 white, 36 black) and the fallboard folded up
	block(Vector3.new(5.0, 0.35, 1.3), pianoAt * CFrame.new(0, 2.4, -1.15), ROSE, Enum.Material.Wood)
	piece(Vector3.new(5.0, 0.3, 0.1), CFrame.new(0, 2.35, -1.84), roseLight)
	piece(Vector3.new(4.96, 0.12, 0.9), CFrame.new(0, 2.635, -1.3), C.porcelain, Enum.Material.SmoothPlastic)
	local whiteW = 4.96 / 52
	local hasBlack = { true, false, true, true, false, true, true } -- after A B C D E F G
	for i = 0, 50 do
		if hasBlack[i % 7 + 1] then
			piece(
				Vector3.new(whiteW * 0.55, 0.1, 0.55),
				CFrame.new(-2.48 + (i + 1) * whiteW, 2.74, -1.05),
				Color3.fromRGB(20, 18, 18),
				Enum.Material.SmoothPlastic
			)
		end
	end
	piece(Vector3.new(5.0, 0.62, 0.08), CFrame.new(0, 3.0, -0.5), roseLight)
	piece(Vector3.new(0.3, 0.14, 0.03), CFrame.new(0, 2.95, -0.555), C.brass, Enum.Material.Metal)
	-- the music desk with an open book of music on it
	piece(Vector3.new(3.2, 0.9, 0.08), CFrame.new(0, 3.55, -0.32) * Kit.angles(-12, 0, 0), roseDark)
	for _, s in { -1, 1 } do
		piece(
			Vector3.new(0.78, 1.0, 0.03),
			CFrame.new(s * 0.41, 3.62, -0.4) * Kit.angles(-12, s * 6, 0),
			PAPER,
			Enum.Material.SmoothPlastic
		)
	end
	-- on the lid: a framed photograph and two volumes of music
	local photo = CFrame.new(1.7, 5.55, 0.9) * Kit.angles(-10, -15, 0)
	piece(Vector3.new(0.8, 1.0, 0.1), photo, C.brass, Enum.Material.Metal)
	piece(Vector3.new(0.6, 0.78, 0.04), photo * CFrame.new(0, 0, -0.06), Color3.fromRGB(122, 100, 74))
	piece(
		Vector3.new(1.3, 0.2, 1.0),
		CFrame.new(-1.6, 5.15, 0.6) * Kit.angles(0, 8, 0),
		Color3.fromRGB(62, 40, 34),
		Enum.Material.Leather
	)
	piece(
		Vector3.new(1.2, 0.18, 0.92),
		CFrame.new(-1.55, 5.34, 0.6) * Kit.angles(0, -5, 0),
		Color3.fromRGB(40, 50, 44),
		Enum.Material.Leather
	)

	-- the piano chair: turned legs on an H-stretcher, a buttoned velvet seat, a balloon back with a splat
	local chairAt = pianoAt * CFrame.new(0, 0, -3.4)
	local function chairPiece(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?)
		return decor(size, chairAt * cf, color, material or Enum.Material.Wood)
	end
	block(Vector3.new(2.2, 0.25, 1.9), chairAt * CFrame.new(0, 1.72, 0), ROSE, Enum.Material.Wood)
	chairPiece(Vector3.new(2.0, 0.3, 1.7), CFrame.new(0, 1.99, 0), SILK, Enum.Material.Fabric)
	Kit.ball(
		model,
		0.16,
		chairAt * CFrame.new(0, 2.15, 0),
		C.brass,
		{ material = Enum.Material.Metal, collide = false }
	)
	for _, sx in { -0.9, 0.9 } do
		for _, sz in { -0.75, 0.75 } do
			Kit.post(model, 1.6, 0.22, chairAt * CFrame.new(sx, 0.8, sz), ROSE, WOOD)
			Kit.ball(model, 0.32, chairAt * CFrame.new(sx, 1.25, sz), roseLight, WOOD)
		end
		chairPiece(Vector3.new(0.12, 0.12, 1.5), CFrame.new(sx, 0.5, 0), roseDark)
	end
	chairPiece(Vector3.new(1.6, 0.12, 0.12), CFrame.new(0, 0.5, 0), roseDark)
	seatAt(chairAt * CFrame.new(0, 2.05, 0) * Kit.angles(0, 180, 0), 1.8, "Piano chair")

	-- a candle stand at each end of the piano: round base, slim turned post, a top just big enough for one candle
	for _, sx in { 4.2, -4.2 } do
		local standAt = pianoAt * CFrame.new(sx, 0, -0.4)
		local function disc(
			thick: number,
			diameter: number,
			y: number,
			color: Color3,
			material: Enum.Material
		)
			Kit.cylinder(
				model,
				thick,
				diameter,
				standAt * CFrame.new(0, y, 0) * Kit.angles(0, 0, 90),
				color,
				{ material = material, collide = false }
			)
		end
		disc(0.18, 1.7, 0.09, roseDark, Enum.Material.Wood)
		disc(0.16, 1.1, 0.26, ROSE, Enum.Material.Wood)
		Kit.post(model, 3.9, 0.18, standAt * CFrame.new(0, 2.3, 0), ROSE, { material = Enum.Material.Wood })
		for _, y in { 0.5, 2.2, 4.15 } do
			Kit.ball(model, 0.32, standAt * CFrame.new(0, y, 0), roseLight, WOOD)
		end
		disc(0.12, 1.0, 4.31, ROSE, Enum.Material.Wood)
		disc(0.05, 0.5, 4.4, C.brass, Enum.Material.Metal)
		Kit.post(
			model,
			0.7,
			0.18,
			standAt * CFrame.new(0, 4.77, 0),
			PAPER,
			{ material = Enum.Material.SmoothPlastic, collide = false }
		)
		-- the flame: a tall amber teardrop round a short white-gold core, with a dark wick at its foot
		Kit.post(
			model,
			0.12,
			0.04,
			standAt * CFrame.new(0, 5.17, 0),
			Color3.fromRGB(30, 22, 16),
			{ collide = false }
		)
		local flame = Kit.neon(
			model,
			Vector3.new(0.2, 0.55, 0.2),
			standAt * CFrame.new(0, 5.47, 0),
			Color3.fromRGB(255, 150, 50),
			Enum.PartType.Ball
		)
		flame.Transparency = 0.25
		Kit.neon(
			model,
			Vector3.new(0.09, 0.22, 0.09),
			standAt * CFrame.new(0, 5.36, 0),
			Color3.fromRGB(255, 226, 160),
			Enum.PartType.Ball
		)
		-- firelight, kept to the piano itself: short and soft, so it never blots the board above
		fixtureLight(flame, IL.Hall.PianoFlame)
	end
	-- a soft pool over the floor before the piano, out from the wall so the board above stays dark,
	-- and no stronger than a hall lamp's pool so the corner sits level with the rest of the hall
	local pool = block(
		Vector3.one,
		pianoAt * CFrame.new(0, 12, -13),
		C.fill,
		nil,
		{ transparency = 1, collide = false, shadow = false }
	)
	pool.Name = "PianoPool"
	fixtureLight(pool, IL.Hall.PianoPool)
	-- Gnossienne No. 3 plays from inside the case; PianoNotes floats notes off the same spot
	local voice = block(
		Vector3.new(0.4, 0.4, 0.4),
		pianoAt * CFrame.new(0, 3.6, -0.2),
		C.porcelain,
		nil,
		{ collide = false, shadow = false, transparency = 1 }
	)
	voice.Name = "PianoVoice"
	voice.CanQuery = false
	voice:AddTag("PianoVoice")
	local cue = Audio.LobbyPiano
	local music = Instance.new("Sound")
	music.Name = "Gnossienne"
	music.SoundId = `rbxassetid://{cue.id}`
	music.Volume = cue.volume
	music.RollOffMode = Enum.RollOffMode.InverseTapered
	-- the same volume everywhere in the hall: the farthest corner is ~161 studs from the piano
	music.RollOffMinDistance = 170
	music.RollOffMaxDistance = 180
	music.Parent = voice
	-- the pieces take turns; with one piece it simply loops, as before
	local set = Tuning.LobbyPiano.Pieces
	if #set > 1 then
		local turn = 1
		music.SoundId = `rbxassetid://{set[turn]}`
		-- pcall: the offline build (lune run audit) has no Sound events; in a server this always connects
		pcall(function()
			music.Ended:Connect(function()
				turn = turn % #set + 1
				task.wait(Tuning.LobbyPiano.Gap)
				music.SoundId = `rbxassetid://{set[turn]}`
				music.TimePosition = 0
				music.Playing = true
			end)
		end)
	else
		music.Looped = true
	end
	music.Playing = true

	-- The crew's notice board on the back wall, left bare --
	local nbx = -66
	block(
		Vector3.new(9, 6, 0.4),
		at(nbx, 6.5, BACK_Z - 0.2),
		Color3.fromRGB(150, 112, 74),
		Enum.Material.Fabric
	)
	block(Vector3.new(9.6, 6.6, 0.25), at(nbx, 6.5, BACK_Z - 0.125 + 0.02), C.wood, Enum.Material.Wood)

	-- Lamplight: lanterns hung from both rows of columns, pendant globes overhead ----------------------------
	-- each column carries one on an iron arm that turns down at its tip, so the
	-- platform below stays clear for the boarding doors
	for x = -99, 99, BAY do
		-- every other column, set evenly about the middle: one on each still read as too many lamps along
		-- the front and back in the owner's two-account test
		if math.abs(x) % 44 ~= 11 then
			continue
		end
		for _, z in { -14, 44 } do
			-- one lantern per column, on the arm toward the board end: two on every column read as
			-- a wall of lamps along the front and back of the hall
			for _, side in { 1 } do
				local tip = at(x + side * 2.4, 0, z)
				Kit.block(
					model,
					Vector3.new(2.05, 0.25, 0.25),
					at(x + side * 1.475, 13.6, z),
					C.iron,
					{ material = Enum.Material.Metal, collide = false }
				)
				Kit.post(
					model,
					0.6,
					0.25,
					tip * CFrame.new(0, 13.25, 0),
					C.iron,
					{ material = Enum.Material.Metal, collide = false }
				)
				Kit.block(
					model,
					Vector3.new(1.3, 0.25, 1.3),
					tip * CFrame.new(0, 11.1, 0),
					C.iron,
					{ material = Enum.Material.Metal, collide = false }
				)
				local lantern =
					gasGlass(model, Vector3.new(1, 1.4, 1), tip * CFrame.new(0, 11.95, 0), C.flame, 0.5)
				Kit.block(
					model,
					Vector3.new(1.5, 0.3, 1.5),
					tip * CFrame.new(0, 12.8, 0),
					C.iron,
					{ material = Enum.Material.Metal, collide = false }
				)
				fixtureLight(lantern, IL.Hall.Lantern)
			end
		end
	end
	-- a pair of gas lamp standards framing the departure board, the only lamps on the back wall: plinth,
	-- fluted cast-iron shaft, ladder bar, square glazed lantern
	for _, x in { -24, 24 } do
		local foot = at(x, 0, 66)
		Kit.block(model, Vector3.new(1.3, 0.8, 1.3), foot * CFrame.new(0, 0.4, 0), C.iron, {
			material = Enum.Material.Metal,
		})
		Kit.post(model, 1.2, 0.95, foot * CFrame.new(0, 1.4, 0), C.iron, { material = Enum.Material.Metal })
		Kit.post(model, 8.6, 0.5, foot * CFrame.new(0, 6.3, 0), C.iron, { material = Enum.Material.Metal })
		for k = 0, 3 do
			local angle = k * 90 + 45
			Kit.block(
				model,
				Vector3.new(0.08, 8, 0.08),
				foot * Kit.angles(0, angle, 0) * CFrame.new(0, 6.3, 0.27),
				C.ironLight,
				{ material = Enum.Material.Metal, collide = false }
			)
		end
		Kit.ball(
			model,
			0.7,
			foot * CFrame.new(0, 10.6, 0),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
		Kit.block(model, Vector3.new(1.6, 0.14, 0.14), foot * CFrame.new(0, 10.1, 0), C.iron, {
			material = Enum.Material.Metal,
			collide = false,
		})
		Kit.block(model, Vector3.new(1.2, 0.25, 1.2), foot * CFrame.new(0, 11, 0), C.iron, {
			material = Enum.Material.Metal,
			collide = false,
		})
		local glass = gasGlass(model, Vector3.new(1, 1.5, 1), foot * CFrame.new(0, 11.88, 0), C.flame, 0.55)
		for _, cx in { -0.5, 0.5 } do
			for _, cz in { -0.5, 0.5 } do
				Kit.block(model, Vector3.new(0.1, 1.5, 0.1), foot * CFrame.new(cx, 11.88, cz), C.iron, {
					material = Enum.Material.Metal,
					collide = false,
				})
			end
		end
		Kit.wedge(model, Vector3.new(1.5, 0.5, 0.75), foot * CFrame.new(0, 12.88, -0.375), C.iron, {
			material = Enum.Material.Metal,
			collide = false,
		})
		Kit.wedge(
			model,
			Vector3.new(1.5, 0.5, 0.75),
			foot * Kit.angles(0, 180, 0) * CFrame.new(0, 12.88, -0.375),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
		Kit.ball(
			model,
			0.3,
			foot * CFrame.new(0, 13.2, 0),
			C.brass,
			{ material = Enum.Material.Metal, collide = false }
		)
		fixtureLight(glass, IL.Hall.Gooseneck)
	end

	-- The hall's people, dressed from one kit (Config/Outfits): Mrs. Pell behind the tea-room counter,
	-- Mr. Pyle in the outfitter's booth, the booking clerk at his counter, the Line Superintendent
	-- by the honours board, and the guard lying over his van's veranda rail on the display train
	local people = Kit.model("People", model)
	-- staff behind a counter stand on a step, as behind any shop counter
	-- A kit figure that keeps its pose but wears the passengers' kind of head (Config/Passengers KitHeads): a
	-- Roblox head with a painted face and the sculpted hair and hat; the kit's ball head, features and hat are
	-- hidden, before Builders/FaceKit's sculpted head arrives (it gives up on a hidden head)
	local function kitHead(figure: OutfitKit.Figure, spec: Passengers.KitHead)
		local scheduler: any = task
		local okAssets, service = pcall(game.GetService, game, "AssetService")
		if not scheduler or not okAssets then
			return -- headless: the kit head stays
		end
		local frame = figure.head.CFrame
		for _, d in figure.model:GetDescendants() do
			if d:IsA("BasePart") then
				local p = frame:PointToObjectSpace(d.Position)
				if p.Y > -0.45 and p.Magnitude < 1.25 then
					d.Transparency = 1
				end
			end
		end
		local head = Instance.new("Part")
		head.Name = "RobloxHead"
		head.Size = Vector3.new(2, 1, 1)
		head.Color = figure.head.Color
		head.Material = Enum.Material.Plastic
		head.Anchored = true
		head.CanCollide = false
		head.CanQuery = false
		head.CanTouch = false
		head.CastShadow = false
		head.CFrame = frame
		local shape = Instance.new("SpecialMesh")
		shape.MeshType = Enum.MeshType.Head
		shape.Scale = Vector3.new(1.25, 1.25, 1.25)
		shape.Parent = head
		local decal = Instance.new("Decal")
		decal.Name = "face"
		decal.Face = Enum.NormalId.Front
		decal.Texture = `rbxassetid://{spec.face}`
		decal.Parent = head
		head.Parent = figure.model
		scheduler.spawn(function()
			for _, wearPiece in spec.pieces do
				local loaded, mesh = pcall(function(): any
					return (service :: AssetService):CreateMeshPartAsync(
						Content.fromAssetId(wearPiece.mesh :: number)
					)
				end)
				if not loaded or mesh == nil then
					warn(`LobbyBuilder: kit head piece {wearPiece.name} did not load: {mesh}`)
					continue
				end
				local part = mesh :: MeshPart
				part.Name = wearPiece.name
				part.TextureID = `rbxassetid://{wearPiece.texture}`
				part.Size = Vector3.new(wearPiece.size[1], wearPiece.size[2], wearPiece.size[3])
				local o = wearPiece.offset
				part.CFrame = frame
					* CFrame.new(o[1], o[2], o[3])
					* CFrame.Angles(0, math.rad(wearPiece.yaw), 0)
				part.Anchored = true
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.CastShadow = false
				part.Parent = figure.model
			end
		end)
	end

	local function resident(id: string, x: number, z: number, yaw: number, step: number?): OutfitKit.Figure
		local who = Outfits.Lobby[id]
		local lift = step or 0
		if lift > 0 then
			block(
				Vector3.new(2.8, lift, 2.2),
				at(x, lift / 2, z) * Kit.angles(0, yaw, 0),
				Kit.shade(C.wood, 0.7),
				Enum.Material.WoodPlanks
			)
		end
		local stand = at(x, lift, z) * Kit.angles(0, yaw, 0)
		local figure = OutfitKit.figure(people, stand, who.look, who.pose)
		figure.model.Name = who.id
		-- the headless audit has no task scheduler (nor a body to build): it keeps the kit figure
		local scheduler: any = task
		if Passengers.wearReady(id) and scheduler then
			-- once their sheets are uploaded: the R6 body in them, rooted to the spot (it breathes and turns
			-- to you, CharacterAnimator); the kit figure stays, hidden, for collision and the speech card
			scheduler.spawn(function()
				-- loaded here: the headless audit has no Players service for its R6 body
				local PassengerFigure = require(script.Parent.PassengerFigure) :: any
				local rig = PassengerFigure.build({ id = id, look = who.look } :: any, stand, figure.model)
				if rig == nil then
					return
				end
				local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					root.Anchored = true
				end
				rig.Name = "Rig"
				rig:SetAttribute("Passenger", nil)
				rig:SetAttribute("Resident", id)
				rig:RemoveTag("Passenger")
				for _, d in figure.model:GetDescendants() do
					if not d:IsDescendantOf(rig) and (d:IsA("BasePart") or d:IsA("Decal")) then
						(d :: any).Transparency = 1
					end
				end
			end)
		end
		return figure
	end
	local teaRoom = resident("TeaRoom", 109.5, 50, 90, 1)
	resident("Outfitter", 52, 39.6, 0, 1)
	resident("TicketClerk", 34, 68.2 + 6.5, 0, 1)
	kitHead(resident("Guard", DISPLAY_X - 96 + 2.4, TRACK_Z + 1.5, 90), Passengers.KitHeads.Guard) -- over the end balustrade, looking down the line
	local superintendent = resident("LineMastery", -44.5, 37, 18)
	-- he says what the board is to anyone who comes close
	local card = Instance.new("BillboardGui")
	card.Name = "Speech"
	card.Size = UDim2.fromScale(9, 2.6)
	card.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	card.MaxDistance = 18
	card.LightInfluence = 0
	card.Adornee = superintendent.head
	card.Parent = superintendent.head
	local paper = Instance.new("Frame")
	paper.Size = UDim2.fromScale(1, 1)
	paper.BackgroundColor3 = Color3.fromRGB(186, 168, 128)
	paper.BackgroundTransparency = 0.08
	paper.BorderSizePixel = 0
	paper.Parent = card
	local line = Instance.new("TextLabel")
	line.BackgroundTransparency = 1
	line.Position = UDim2.fromScale(0.05, 0.08)
	line.Size = UDim2.fromScale(0.9, 0.84)
	line.FontFace = Font.new("rbxasset://fonts/families/Merriweather.json")
	line.TextScaled = true
	line.TextWrapped = true
	line.TextColor3 = Color3.fromRGB(30, 26, 22)
	line.Text = "That board shows the Company's lines, the short and the long. Stay with your crew and "
		.. "bring the haul home. The Ledger under it keeps your record."
	line.Parent = paper

	HallWear.build(model, origin) -- grime, wall wear, a puddle, luggage and litter (the life pass)
	if floorEmblem then -- after HallWear.build, which starts its list of placed meshes afresh
		HallWear.dress(floorEmblem, { { key = "emblem", cframe = at(rosette.X, 0, rosette.Z), scale = 1 } })
	end

	local spawnPoints: { CFrame } = {}
	for i = 0, 11 do
		local angle = i / 12 * math.pi * 2
		-- Give the first arrival a clear view of the tender lettering.
		local position = if i == 0
			then Vector3.new(-3, 3, 7)
			else Vector3.new(math.cos(angle) * 9, 3, 24 + math.sin(angle) * 9)
		-- facing the departure board: a first visit opens on its START prompt (Design step 10). Narrow enough
		-- that the columns at x = 11 land beyond the board's words (Lobby keeps them within 12 studs of centre)
		table.insert(spawnPoints, origin * CFrame.lookAt(position, Vector3.new(0, 3, BACK_Z)))
	end

	Kit.setCollisionGroup(model, "Default")
	Kit.setCollisionGroup(display.model, "Train")
	model.Parent = parent

	return {
		model = model,
		spawnPoints = spawnPoints,
		board = board,
		outfitter = outfitter,
		ledger = ledger,
		booth = boothCounter :: BasePart,
		teaRoom = teaRoom.model,
		seats = seats,
		displayTrain = display.model,
		displayCabins = display.cabins,
	}
end

return LobbyBuilder

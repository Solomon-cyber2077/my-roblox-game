--!strict
--[[
	Everything that makes a stop a place rather than a plot of ground, built from primitives
	on StructureKit's Context (the frame stands on the ground at the piece's centre; for
	pieces with a length, ctx.width is it, running along the frame's X).

	  Trees        Oak, Pine, Poplar, Birch, DeadTree: trunks you bump into, crowns overhead; Snag, a lean
	               one for a remade stop's tree belts
	  Boundaries   FencePicket, FenceIron, FenceRail, WallStone, Hedge: one tile long each,
	               the frame's +Z the outside
	  The platform Canopy (iron columns, a slate roof, a fretwork valance along its edge,
	               hanging lanterns and a station clock), PlatformEnd (a railing across the
	               platform's end and the old warning), Trolley, Churns, FireBuckets,
	               Timetable, Planter
	  The yard     Haystack, Cart, Pump, Wheelbarrow, Puddle, Barrels, Bonfire, Graves,
	               MineCart, Swings, Topiary, Well, PillarBox, SignalPost, Scarecrow, GasPost (dead)
	  The ground   Siding (one tile of track), Wreck, Rubble, BrokenRoad, Deck, Trench: what
	               LayoutGen lays along a stop's routes and across its zone boundaries

	Parts that touch or cross are given distinct planes, so no two visible faces ever share
	one (lune run audit).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Stations = require(Shared.Config.Stations)
local Crowns = require(Shared.Visual.Crowns)
local Kit = require(Shared.Visual.Kit)
local GasFlame = require(Shared.Visual.GasFlame)
local Lettering = require(script.Parent.Lettering)
local SignArt = require(script.Parent.SignArt)
local TreeCrowns = require(script.Parent.TreeCrowns)
local Tutorial = require(Shared.Config.Tutorial)
local Tuning = require(Shared.Config.Tuning)

export type Context = {
	parent: Model,
	base: BasePart,
	frame: CFrame,
	width: number,
	depth: number,
	palette: { ground: Color3, accent: Color3, trim: Color3, light: Color3 },
	rng: Random,
	label: string?,
	lean: boolean?, -- the full build: a boundary's small parts (stones, pickets, railings) Quality only
}

local StationDressing = {}

local rgb = Color3.fromRGB
local M = Enum.Material

local C = {
	bark = rgb(64, 50, 40),
	deadBark = rgb(44, 36, 30),
	birch = rgb(206, 202, 190),
	iron = rgb(36, 38, 42),
	wood = rgb(104, 78, 54),
	woodDark = rgb(70, 50, 36),
	weathered = rgb(126, 112, 96),
	paint = rgb(184, 190, 192), -- weathered white paint (fences, posts), cold not cream
	stone = rgb(132, 126, 116),
	straw = rgb(190, 160, 92),
	burlap = rgb(150, 124, 86),
	water = rgb(30, 36, 42),
	coal = rgb(30, 29, 28),
	red = rgb(168, 34, 30),
	ember = rgb(214, 70, 34), -- the danger lamps' glass and the cracks at the sinkhole lip
	enamel = rgb(204, 220, 232), -- enamel signs and lettering: a cold white that survives warm lamplight
	company = rgb(24, 58, 54), -- the line's teal-green enamel
	card = rgb(166, 192, 182), -- the line's grey-green card
	pad = rgb(186, 206, 224), -- blue-ruled notepaper
	brass = rgb(190, 150, 80),
	galvanised = rgb(150, 156, 160),
	slate = rgb(56, 58, 64),
	glass = rgb(200, 210, 210),
}
-- Leaves at night: muted, dark, a little cold
local FOLIAGE = { rgb(50, 64, 44), rgb(58, 70, 46), rgb(44, 56, 42), rgb(66, 72, 48) }
local PINE = { rgb(36, 52, 40), rgb(42, 58, 44), rgb(32, 48, 38) }

local function f(ctx: Context, x: number, y: number, z: number): CFrame
	return ctx.frame * CFrame.new(x, y, z)
end

local function block(
	ctx: Context,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?
): BasePart
	return Kit.block(
		ctx.parent,
		size,
		cf,
		color,
		{ material = material or M.SmoothPlastic, collide = collide == true }
	)
end

local function wedge(
	ctx: Context,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?
): BasePart
	return Kit.wedge(ctx.parent, size, cf, color, { material = material or M.SmoothPlastic, collide = false })
end

local function post(
	ctx: Context,
	height: number,
	diameter: number,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?
): BasePart
	return Kit.post(
		ctx.parent,
		height,
		diameter,
		cf,
		color,
		{ material = material, collide = collide == true }
	)
end

local function rod(
	ctx: Context,
	length: number,
	diameter: number,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?
): BasePart
	return Kit.cylinder(
		ctx.parent,
		length,
		diameter,
		cf,
		color,
		{ material = material, collide = collide == true }
	)
end

local function ball(
	ctx: Context,
	diameter: number,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?
): BasePart
	return Kit.ball(ctx.parent, diameter, cf, color, { material = material, collide = false })
end

-- A member between two points in the piece's frame.
local function member(
	ctx: Context,
	a: Vector3,
	b: Vector3,
	thick: number,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?
)
	block(
		ctx,
		Vector3.new(thick, thick, (b - a).Magnitude),
		ctx.frame * Kit.between(a, b),
		color,
		material,
		collide
	)
end

local function shade(ctx: Context, color: Color3, spread: number): Color3
	return Kit.jitter(color, spread, ctx.rng:NextNumber())
end

local function pick(ctx: Context, list: { Color3 }): Color3
	return shade(ctx, list[ctx.rng:NextInteger(1, #list)], 0.08)
end

local function letter(
	part: BasePart,
	face: Enum.NormalId,
	text: string,
	color: Color3,
	font: Font,
	canvas: Vector2
)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.CanvasSize = canvas
	gui.LightInfluence = 1
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.9, 0.8)
	label.Position = UDim2.fromScale(0.05, 0.1)
	label.FontFace = font
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = gui
end

--[[
	A spire that reads as a cone from every side: two thin gables crossed at right angles.
	The second stands a twentieth of a stud higher and each back half is a touch shorter, so
	no two faces ever share a plane.
]]
local function spire(ctx: Context, at: CFrame, height: number, width: number, color: Color3)
	local t = width / 3
	for g = 0, 1 do
		local cf = at * Kit.angles(0, g * 90, 0) * CFrame.new(0, g * 0.05, 0)
		wedge(
			ctx,
			Vector3.new(t, height, width / 2),
			cf * CFrame.new(0, height / 2, -width / 4),
			color,
			M.Grass
		)
		wedge(
			ctx,
			Vector3.new(t, height - 0.05, width / 2),
			cf * CFrame.new(0, (height - 0.05) / 2, width / 4) * Kit.angles(0, 180, 0),
			color,
			M.Grass
		)
	end
end

local Builders: { [string]: (Context) -> () } = {}

-- Trees -------------------------------------------------------------------------------------------

Builders.Oak = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(20, 27)
	local trunkH = h * 0.5
	local r = h * 0.045
	local base = ctx.frame * Kit.angles(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4))
	local bark = shade(ctx, C.bark, 0.1)
	-- the trunk runs a little into the ground, under its roots
	post(ctx, trunkH + 0.4, r * 2, base * CFrame.new(0, trunkH / 2 - 0.2, 0), bark, M.Wood, true)
	-- roots flaring into the ground
	for k = 0, 3 do
		wedge(
			ctx,
			Vector3.new(0.7, 1.4, 1.4),
			base * Kit.angles(0, k * 90 + 20, 0) * CFrame.new(0, 0.7, -(r + 0.6)),
			bark,
			M.Wood
		)
	end
	for k = 1, 3 do
		local len = h * rng:NextNumber(0.24, 0.34)
		local limb = base
			* CFrame.new(0, trunkH * rng:NextNumber(0.7, 0.95), 0)
			* Kit.angles(0, k * 120 + rng:NextNumber(-20, 20), rng:NextNumber(32, 52))
		block(ctx, Vector3.new(h * 0.04, len, h * 0.04), limb * CFrame.new(0, len / 2, 0), bark, M.Wood)
	end
	local crown = h * 0.5
	local color = pick(ctx, FOLIAGE)
	local balls = { ball(ctx, crown, base * CFrame.new(0, trunkH + crown * 0.3, 0), color, M.LeafyGrass) }
	for k = 1, rng:NextInteger(4, 5) do
		local a = k / 5 * math.pi * 2 + rng:NextNumber(0, 0.8)
		local d = crown * rng:NextNumber(0.6, 0.78)
		table.insert(
			balls,
			ball(
				ctx,
				d,
				base
					* CFrame.new(
						math.cos(a) * crown * 0.36,
						trunkH + crown * rng:NextNumber(0.05, 0.42),
						math.sin(a) * crown * 0.36
					),
				Kit.shade(color, rng:NextNumber(0.86, 1.1)),
				M.LeafyGrass
			)
		)
	end
	TreeCrowns.swap(balls, base, Crowns.oak(base))
end

Builders.Pine = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(24, 34)
	local base = ctx.frame * Kit.angles(0, rng:NextNumber(0, 90), 0)
	post(ctx, h * 0.36, h * 0.055, base * CFrame.new(0, h * 0.18, 0), shade(ctx, C.bark, 0.1), M.Wood, true)
	local color = pick(ctx, PINE)
	spire(ctx, base * CFrame.new(0, h * 0.16, 0), h * 0.46, h * 0.42, color)
	spire(
		ctx,
		base * CFrame.new(0, h * 0.4, 0) * Kit.angles(0, 45, 0),
		h * 0.4,
		h * 0.3,
		Kit.shade(color, 1.08)
	)
	spire(ctx, base * CFrame.new(0, h * 0.62, 0), h * 0.36, h * 0.18, Kit.shade(color, 1.14))
end

Builders.Poplar = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(26, 36)
	local base = ctx.frame
	post(ctx, h * 0.3, h * 0.05, base * CFrame.new(0, h * 0.15, 0), shade(ctx, C.bark, 0.1), M.Wood, true)
	local color = pick(ctx, FOLIAGE)
	local balls = {}
	for i = 0, 3 do
		table.insert(
			balls,
			ball(
				ctx,
				h * (0.26 - i * 0.04),
				base * CFrame.new(0, h * (0.32 + i * 0.17), 0),
				Kit.shade(color, 0.94 + i * 0.05),
				M.LeafyGrass
			)
		)
	end
	TreeCrowns.swap(balls, base, "crown_poplar")
end

Builders.Birch = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(16, 23)
	local trunk = ctx.frame * Kit.angles(0, 0, rng:NextNumber(-5, 5))
	post(ctx, h * 0.72, h * 0.05, trunk * CFrame.new(0, h * 0.36, 0), C.birch, M.SmoothPlastic, true)
	for i = 1, 3 do
		block(
			ctx,
			Vector3.new(h * 0.056, 0.25, h * 0.056),
			trunk * CFrame.new(0, h * (0.14 + i * 0.15), 0),
			rgb(36, 34, 32)
		)
	end
	local color = Kit.shade(pick(ctx, FOLIAGE), 1.2)
	TreeCrowns.swap({
		ball(ctx, h * 0.44, trunk * CFrame.new(0, h * 0.78, 0), color, M.LeafyGrass),
		ball(
			ctx,
			h * 0.3,
			trunk * CFrame.new(h * 0.12, h * 0.62, h * 0.06),
			Kit.shade(color, 0.9),
			M.LeafyGrass
		),
	}, trunk, "crown_birch")
end

-- A gnarled dead tree: a leaning trunk, crooked limbs, twigs like fingers against the moon.
Builders.DeadTree = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(16, 28)
	local color = shade(ctx, C.deadBark, 0.1)
	local trunk = ctx.frame * Kit.angles(rng:NextNumber(-5, 5), 0, rng:NextNumber(-8, 8))
	block(ctx, Vector3.new(h * 0.075, h, h * 0.075), trunk * CFrame.new(0, h / 2, 0), color, M.Wood, true)
	for i = 1, rng:NextInteger(3, 4) do
		local len = h * rng:NextNumber(0.28, 0.48)
		local side = if i % 2 == 0 then 1 else -1
		local limb = trunk
			* CFrame.new(0, h * (0.42 + i * 0.12), 0)
			* Kit.angles(0, rng:NextNumber(0, 360), side * rng:NextNumber(30, 60))
		block(ctx, Vector3.new(h * 0.04, len, h * 0.04), limb * CFrame.new(0, len / 2, 0), color, M.Wood)
		block(
			ctx,
			Vector3.new(h * 0.022, len * 0.5, h * 0.022),
			limb * CFrame.new(0, len * 0.8, 0) * Kit.angles(0, 0, -side * 35) * CFrame.new(0, len * 0.25, 0),
			color,
			M.Wood
		)
	end
end

-- Boundaries -------------------------------------------------------------------------------------------

-- Posts along a run of `length`, never more than `gap` apart. A run's last post is the next
-- run's first, so each run stands its posts from its own start and leaves its end open.
local function stations(length: number, gap: number): { number }
	local n = math.max(1, math.ceil(length / gap))
	local xs: { number } = {}
	for i = 0, n - 1 do
		table.insert(xs, -length / 2 + 0.25 + i * length / n)
	end
	return xs
end

Builders.FencePicket = function(ctx)
	local length = ctx.width
	local white = shade(ctx, C.paint, 0.06)
	local posts = stations(length, 3)
	for _, x in posts do
		block(ctx, Vector3.new(0.32, 3.4, 0.32), f(ctx, x, 1.7, 0), Kit.shade(white, 0.92), M.Wood, true)
	end
	for _, y in { 1.0, 2.6 } do
		block(ctx, Vector3.new(length, 0.24, 0.16), f(ctx, 0, y, 0.25), Kit.shade(white, 0.9), M.Wood, true)
	end
	local x = -length / 2 + 0.6
	while x < length / 2 - 0.4 do
		local nearPost = false
		for _, p in posts do
			if math.abs(p - x) < 0.36 then
				nearPost = true
			end
		end
		-- a few have fallen out; the rest lean a little
		if not nearPost and ctx.rng:NextNumber() > 0.15 then
			local tall = 2.8 + ctx.rng:NextNumber() * 0.25
			local picket = block(
				ctx,
				Vector3.new(0.42, tall, 0.1),
				f(ctx, x, tall / 2 + 0.08, 0.38) * Kit.angles(0, 0, ctx.rng:NextNumber(-5, 5)),
				white,
				M.Wood
			)
			if ctx.lean then
				picket:AddTag("Detail")
			end
		end
		x += 1.0
	end
end

Builders.FenceIron = function(ctx)
	local length = ctx.width
	for _, x in stations(length, 4) do
		block(ctx, Vector3.new(0.36, 4.0, 0.36), f(ctx, x, 2.0, 0), C.iron, M.Metal, true)
		-- a cap (a ball is 432 tris), tipped 2 degrees so its faces never lie level with a tree's parts
		block(ctx, Vector3.new(0.5, 0.36, 0.5), f(ctx, x, 4.18, 0) * Kit.angles(0, 0, 2), C.iron, M.Metal)
	end
	for _, y in { 0.6, 3.4 } do
		block(ctx, Vector3.new(length, 0.16, 0.16), f(ctx, 0, y, 0.24), C.iron, M.Metal, true)
	end
	-- railings every 2.25 studs: a stop's whole boundary in them is thousands of parts
	local x = -length / 2 + 1.0
	while x < length / 2 - 0.5 do
		if ctx.rng:NextNumber() > 0.08 then
			local bar = post(
				ctx,
				3.5,
				0.1,
				f(ctx, x, 1.95, 0.24) * Kit.angles(ctx.rng:NextNumber(-3, 3), 0, ctx.rng:NextNumber(-3, 3)),
				C.iron,
				M.Metal
			)
			if ctx.lean then
				bar:AddTag("Detail")
			end
		end
		x += 2.25
	end
end

Builders.FenceRail = function(ctx)
	local length = ctx.width
	local wood = shade(ctx, C.weathered, 0.1)
	for _, x in stations(length, 4) do
		block(
			ctx,
			Vector3.new(0.5, 3.6, 0.5),
			f(ctx, x, 1.8, 0) * Kit.angles(0, 0, ctx.rng:NextNumber(-3, 3)),
			Kit.shade(wood, 0.9),
			M.Wood,
			true
		)
	end
	for i, y in { 0.9, 2.0, 3.0 } do
		if i == 2 and ctx.rng:NextNumber() < 0.4 then
			-- this rail has broken and sags to the ground
			block(
				ctx,
				Vector3.new(length * 0.5, 0.3, 0.2),
				f(ctx, -length * 0.25, y - 0.5, 0.58) * Kit.angles(0, 0, -8),
				wood,
				M.Wood,
				true
			)
		else
			block(ctx, Vector3.new(length, 0.3, 0.22), f(ctx, 0, y, 0.37), wood, M.Wood, true)
		end
	end
end

-- A dry-stone wall: two courses of uneven stones and a line of copes.
Builders.WallStone = function(ctx)
	local length = ctx.width
	local height = 12.17
	local courses = {
		{ y0 = 0, h = 1.2, depth = 1.6 },
		{ y0 = 1.2, h = 1.05, depth = 1.42 },
	}
	for c, course in courses do
		local x = -length / 2
		local first = true
		while x < length / 2 - 0.05 do
			local long = math.min(ctx.rng:NextNumber(1.8, 3.2), length / 2 - x)
			if first and c == 2 then
				long = math.min(long * 0.5, length / 2 - x)
			end
			first = false
			local stone = block(
				ctx,
				Vector3.new(long - 0.04, course.h, course.depth + ctx.rng:NextNumber(-0.04, 0.04)),
				f(ctx, x + long / 2, course.y0 + course.h / 2, 0),
				shade(ctx, C.stone, 0.1),
				M.Slate,
				not ctx.lean
			)
			if ctx.lean then
				stone:AddTag("Detail")
			end
			x += long
		end
	end
	block(
		ctx,
		Vector3.new(length, 0.42, 1.7),
		f(ctx, 0, height + 0.21, 0),
		shade(ctx, C.stone, 0.06),
		M.Concrete,
		true
	)
	do
		-- the full build: one core the length of the tile carries the wall (and its collision) under the copes;
		-- the coursed stones over it are Quality only
		-- the cores of neighbouring tiles overlap a little; alternate ones a touch thinner and higher off
		-- the ground, so no two faces lie in one plane
		local start = (ctx.frame * CFrame.new(-length / 2, 0, 0)).Position -- a tile's start, so a short corner piece still alternates
		local odd = (math.floor(start.X / 12 + 0.25) + math.floor(start.Z / 12 + 0.25)) % 2
		local bottom = 0.1 + 0.04 * odd
		local core = block(
			ctx,
			Vector3.new(length + 0.3, height - bottom, 1.3 - 0.06 * odd),
			f(ctx, 0, (height + bottom) / 2, 0),
			if ctx.lean then shade(ctx, C.stone, 0.1) else C.stone,
			M.Slate,
			true
		)
		core:AddTag("StationBarrier")
	end
end

Builders.Hedge = function(ctx)
	local length = ctx.width
	local green = pick(ctx, FOLIAGE)
	block(ctx, Vector3.new(length, 3.8, 2.2), f(ctx, 0, 1.9, 0), green, M.LeafyGrass, true)
	-- one rounded top along the hedge (a cylinder is 88 tris, the three balls it replaced 1296)
	rod(ctx, length - 0.3, 2.4, f(ctx, 0, 3.8, 0), Kit.shade(green, 1.06), M.LeafyGrass)
end

-- The platform ------------------------------------------------------------------------------------------

--[[
	The platform clock: a double-faced drum in a cast-iron band and a brass bezel, hung on two
	drop rods from a scrolled bracket under the roof, a crest on top and a pendant below. Each
	enamel dial has Roman hours (IIII for four, as the clockmakers paint it), a minute track,
	the company's initials and the maker's name, and blued spade hands stopped at twenty to
	ten: the up train that never came. `at` is the point on the platform under its centre,
	the drum's axis along z (one face to the track, one to the buildings); `hangTop` the
	underside of the roof above it.
]]
local CLOCK_Y = 9.0 -- the drum's centre: its pendant clears a head, its crest the roof
local NUMERALS = { "XII", "I", "II", "III", "IIII", "V", "VI", "VII", "VIII", "IX", "X", "XI" }
local STOPPED = { hour = 9, minute = 40 }

local function dial(part: BasePart, face: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.CanvasSize = Vector2.new(400, 400)
	gui.LightInfluence = 0.35 -- the enamel holds what light there is
	gui.Brightness = 1.2
	gui.Parent = part
	local ink = rgb(26, 24, 26)
	local function at(radius: number, degrees: number): UDim2
		local a = math.rad(degrees)
		return UDim2.fromScale(0.5 + radius * math.sin(a), 0.5 - radius * math.cos(a))
	end
	local function piece(size: UDim2, position: UDim2, rotation: number, color: Color3, anchor: Vector2?)
		local frame = Instance.new("Frame")
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = color
		frame.AnchorPoint = anchor or Vector2.new(0.5, 0.5)
		frame.Size = size
		frame.Position = position
		frame.Rotation = rotation
		frame.Parent = gui
		return frame
	end
	-- the minute track: two fine rings of ticks, the hours heavier
	for m = 0, 59 do
		local hour = m % 5 == 0
		piece(
			UDim2.fromOffset(if hour then 7 else 3, if hour then 22 else 12),
			at(if hour then 0.432 else 0.445, m * 6),
			m * 6,
			ink
		)
	end
	for h = 1, 12 do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Size = UDim2.fromOffset(70, 46)
		label.Position = at(0.34, (h % 12) * 30)
		label.Rotation = (h % 12) * 30 -- radial, as on the old dials
		label.FontFace = Font.new(Font.fromEnum(Enum.Font.Bodoni).Family, Enum.FontWeight.Bold)
		label.Text = NUMERALS[h % 12 + 1]
		label.TextColor3 = ink
		label.TextScaled = true
		label.Parent = gui
	end
	for _, line in
		{
			{ text = "S. & W. C. R.", y = 0.3, h = 0.06 },
			{ text = "E. TOZER  BRISTOL", y = 0.68, h = 0.045 },
		}
	do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.AnchorPoint = Vector2.new(0.5, 0.5)
		label.Size = UDim2.fromScale(0.36, line.h)
		label.Position = UDim2.fromScale(0.5, line.y)
		label.FontFace = Font.new(Font.fromEnum(Enum.Font.Garamond).Family, Enum.FontWeight.Bold)
		label.Text = line.text
		label.TextColor3 = rgb(70, 60, 54)
		label.TextScaled = true
		label.Parent = gui
	end
	-- blued steel spade hands, stopped
	local blue = rgb(30, 36, 58)
	local minute = STOPPED.minute * 6
	local hour = (STOPPED.hour % 12 + STOPPED.minute / 60) * 30
	for _, hand in { { angle = hour, long = 0.24, wide = 12 }, { angle = minute, long = 0.37, wide = 8 } } do
		-- a frame turns about its own centre, so the shaft is centred halfway along the hand
		piece(UDim2.new(0, hand.wide, hand.long, 0), at(hand.long / 2, hand.angle), hand.angle, blue)
		-- the spade, two thirds of the way out
		piece(
			UDim2.fromOffset(hand.wide * 2.6, hand.wide * 2.6),
			at(hand.long * 0.68, hand.angle),
			hand.angle + 45,
			blue
		)
	end
	piece(UDim2.fromOffset(26, 26), UDim2.fromScale(0.5, 0.5), 0, rgb(150, 120, 60))
end

local function stationClock(ctx: Context, at: CFrame, hangTop: number)
	local iron, brass = C.iron, C.brass
	local axis = at * CFrame.new(0, CLOCK_Y, 0) * Kit.angles(0, 90, 0) -- the drum's axis along x here
	rod(ctx, 0.5, 3.62, axis, iron, M.Metal)
	rod(ctx, 0.78, 3.5, axis, brass, M.Metal)
	local enamel = rod(ctx, 0.82, 3.0, axis, rgb(232, 226, 210), M.SmoothPlastic)
	dial(enamel, Enum.NormalId.Right)
	dial(enamel, Enum.NormalId.Left)
	-- the crest: a cast-iron saddle on the drum, scrolls either side and a finial
	local top = CLOCK_Y + 1.81
	block(ctx, Vector3.new(1.3, 0.5, 0.56), at * CFrame.new(0, top + 0.2, 0), iron, M.Metal)
	for _, side in { -1, 1 } do
		Kit.wedge(
			ctx.parent,
			Vector3.new(0.4, 0.62, 0.9),
			at * CFrame.new(side * 1.0, top + 0.28, 0) * Kit.angles(0, side * 90, 0),
			iron,
			{ material = M.Metal, collide = false }
		)
	end
	block(
		ctx,
		Vector3.new(0.5, 0.5, 0.5),
		at * CFrame.new(0, top + 0.68, 0) * Kit.angles(0, 45, 0),
		brass,
		M.Metal
	)
	-- the pendant drop under the drum
	block(ctx, Vector3.new(0.6, 0.36, 0.42), at * CFrame.new(0, CLOCK_Y - 1.92, 0), iron, M.Metal)
	block(
		ctx,
		Vector3.new(0.3, 0.5, 0.3),
		at * CFrame.new(0, CLOCK_Y - 2.3, 0) * Kit.angles(0, 45, 0),
		brass,
		M.Metal
	)
	-- two drop rods to a scrolled bracket under the roof
	local rodTop = hangTop - 0.6
	for _, x in { -0.5, 0.5 } do
		block(
			ctx,
			Vector3.new(0.14, rodTop - (top + 0.4), 0.14),
			at * CFrame.new(x, (rodTop + top + 0.4) / 2, 0),
			iron,
			M.Metal
		)
	end
	block(ctx, Vector3.new(2.2, 0.3, 0.5), at * CFrame.new(0, rodTop + 0.15, 0), iron, M.Metal)
	for _, side in { -1, 1 } do
		Kit.wedge(
			ctx.parent,
			Vector3.new(0.3, 0.55, 0.7),
			at * CFrame.new(side * 0.85, rodTop - 0.25, 0) * Kit.angles(180, side * 90, 0),
			iron,
			{ material = M.Metal, collide = false }
		)
	end
	block(
		ctx,
		Vector3.new(0.6, hangTop - rodTop - 0.25, 0.4),
		at * CFrame.new(0, (hangTop + rodTop + 0.3) / 2, 0),
		iron,
		M.Metal
	)
end

--[[
	The canopy over the middle of the platform. Its frame is the station's own (x along the
	platform, z from the edge), ctx.width its span. Iron columns at the back carry a beam and a
	slate roof that falls toward the track; a fretwork valance of wooden teeth hangs along its
	front edge; lanterns hang between the columns and the station clock in the middle.
]]
Builders.Canopy = function(ctx)
	local span = ctx.width
	local half = span / 2
	local z = Stations.CanopyColumnZ
	local backZ, frontZ = z + 2.1, 2.2
	local backY, frontY = 14.2, 12.6
	local function roofY(atZ: number): number
		return frontY + (atZ - frontZ) / (backZ - frontZ) * (backY - frontY)
	end
	local columns = Stations.canopyColumns(half)
	for _, x in columns do
		block(ctx, Vector3.new(1.4, 0.8, 1.4), f(ctx, x, 0.4, z), C.stone, M.Slate, true)
		post(ctx, 11.6, 0.8, f(ctx, x, 6.6, z), C.iron, M.Metal, true)
		post(ctx, 0.6, 1.4, f(ctx, x, 12.7, z), C.iron, M.Metal)
		-- brackets up into the roof, either way
		member(ctx, Vector3.new(x, 10.2, z), Vector3.new(x, roofY(z - 6) - 0.5, z - 6), 0.32, C.iron, M.Metal)
		member(ctx, Vector3.new(x, 11.2, z), Vector3.new(x - 3.5, roofY(z) - 0.4, z), 0.28, C.iron, M.Metal)
		member(ctx, Vector3.new(x, 11.2, z), Vector3.new(x + 3.5, roofY(z) - 0.4, z), 0.28, C.iron, M.Metal)
	end
	block(ctx, Vector3.new(span, 1.0, 1.2), f(ctx, 0, 13.5, z), C.iron, M.Metal)
	-- rafters under the slates, every twelve studs
	local rafters = math.floor(span / 12)
	for i = 0, rafters do
		local x = -half + 0.6 + i * (span - 1.2) / rafters
		member(
			ctx,
			Vector3.new(x, backY - 0.55, backZ - 0.3),
			Vector3.new(x, frontY - 0.55, frontZ + 0.3),
			0.5,
			C.woodDark,
			M.Wood
		)
	end
	local roof = block(
		ctx,
		Vector3.new(span + 2, 0.45, (Vector3.new(0, backY, backZ) - Vector3.new(0, frontY, frontZ)).Magnitude),
		ctx.frame * Kit.between(Vector3.new(0, backY, backZ), Vector3.new(0, frontY, frontZ)),
		C.slate,
		M.Slate
	)
	roof.Name = "CanopyRoof"
	block(
		ctx,
		Vector3.new(span + 2, 0.9, 0.25),
		f(ctx, 0, frontY - 0.25, frontZ - 0.15),
		ctx.palette.accent,
		M.Wood
	)
	-- the valance: a row of pointed boards painted on an invisible board along the front edge
	local valance =
		block(ctx, Vector3.new(span + 2, 1.6, 0.06), f(ctx, 0, frontY - 1.4, frontZ - 0.3), C.enamel)
	valance.Transparency = 1
	valance.Name = "Valance"
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.LightInfluence = 1
		gui.Parent = valance
		local band = Instance.new("Frame")
		band.BorderSizePixel = 0
		band.BackgroundColor3 = ctx.palette.accent
		band.Size = UDim2.fromScale(1, 0.42)
		band.Parent = gui
		local teeth = math.floor((span + 2) / 1.6)
		for k = 0, teeth - 1 do
			local tooth = Instance.new("Frame")
			tooth.BorderSizePixel = 0
			tooth.BackgroundColor3 = ctx.palette.accent
			tooth.AnchorPoint = Vector2.new(0.5, 0.5)
			tooth.Size = UDim2.fromOffset(22, 22)
			tooth.Position = UDim2.new(0, 32 * k + 16, 0.42, 0)
			tooth.Rotation = 45
			tooth.Parent = gui
		end
	end
	-- lanterns hung between the columns, and over the middle
	table.sort(columns)
	local spots: { number } = { 0 }
	for i = 1, #columns - 1 do
		local mid = (columns[i] + columns[i + 1]) / 2
		if math.abs(mid) > 4 then
			table.insert(spots, mid)
		end
	end
	for _, x in spots do
		local lz = 11
		local top = roofY(lz) - 0.3
		post(ctx, top - 11.6, 0.08, f(ctx, x, (top + 11.6) / 2, lz), C.iron, M.Metal)
		post(ctx, 0.3, 0.9, f(ctx, x, 11.45, lz), C.iron, M.Metal)
		-- smoked glass round a burner and its flame (Visual/GasFlame), lit in the stop's lamp colour
		local glass = Kit.post(
			ctx.parent,
			1.1,
			0.78,
			f(ctx, x, 10.75, lz),
			C.glass:Lerp(ctx.palette.light, 0.3),
			{ material = M.Glass, transparency = 0.45, collide = false, shadow = false }
		)
		glass.Name = "HangingLantern" -- its gas flame breathes, or gutters (Controllers/StationVisualsController)
		post(ctx, 0.16, 0.1, f(ctx, x, 10.33, lz), C.iron, M.Metal)
		GasFlame.build(glass, f(ctx, x, 10.41, lz), 0.42, ctx.palette.light, {
			halo = Vector3.new(0.7, 1.0, 0.7),
			haloAt = f(ctx, x, 10.75, lz),
			round = true,
			glass = glass,
		})
		Kit.pointLight(glass, ctx.palette.light, 1.15, 24, false)
		post(ctx, 0.2, 0.84, f(ctx, x, 10.1, lz), C.iron, M.Metal)
	end
	-- the station clock, double-faced, hung from the roof over the middle of the platform
	stationClock(ctx, f(ctx, 0, 0, 7.5), roofY(7.5) - 0.3)
end

-- The end of the platform: an iron railing across it, a red lamp, and the old warning.
Builders.PlatformEnd = function(ctx)
	local length = ctx.width
	local n = math.max(2, math.ceil(length / 2.8))
	for i = 0, n do
		local z = -length / 2 + i * length / n
		block(ctx, Vector3.new(0.32, 3.6, 0.32), f(ctx, 0, 1.8, z), C.iron, M.Metal, true)
	end
	for _, y in { 1.9, 3.45 } do
		block(ctx, Vector3.new(0.2, 0.2, length), f(ctx, 0.27, y, 0), C.iron, M.Metal, true)
	end
	-- the warning, facing back along the platform
	for _, dz in { -1.4, 1.4 } do
		post(ctx, 5.2, 0.22, f(ctx, -1.3, 2.6, 5 + dz), C.iron, M.Metal, true)
	end
	-- a cast-iron notice: raised letters picked out in cream on black, dated, By Order
	local board = block(ctx, Vector3.new(0.14, 1.9, 3.6), f(ctx, -1.48, 4.4, 5), rgb(30, 30, 32), M.Metal)
	letter(
		board,
		Enum.NormalId.Left,
		"NOTICE.\nPASSENGERS MUST NOT\nCROSS THE LINE.\nBY ORDER  1884",
		rgb(214, 204, 176),
		Font.new(Font.fromEnum(Enum.Font.Bodoni).Family, Enum.FontWeight.Bold),
		Vector2.new(360, 190)
	)
	SignArt.dress(board, Enum.NormalId.Left, "notice_iron")
	post(ctx, 3.2, 0.3, f(ctx, -0.8, 1.6, -length / 2 + 1.6), C.iron, M.Metal, true)
	Kit.neon(ctx.parent, Vector3.new(0.5, 0.7, 0.5), f(ctx, -0.8, 3.55, -length / 2 + 1.6), rgb(200, 40, 34))
end

Builders.Trolley = function(ctx)
	local wood = shade(ctx, C.wood, 0.08)
	block(ctx, Vector3.new(5.6, 0.3, 2.6), f(ctx, 0, 1.6, 0), wood, M.WoodPlanks, true)
	for _, z in { -1.2, 1.2 } do
		block(ctx, Vector3.new(5.8, 0.24, 0.24), f(ctx, 0, 1.33, z), C.iron, M.Metal)
	end
	for _, z in { -1.45, 1.45 } do
		rod(ctx, 0.25, 2.2, f(ctx, 0.9, 1.1, z) * Kit.angles(0, 90, 0), C.iron, M.Metal)
		post(ctx, 1.25, 0.24, f(ctx, -2.3, 0.625, z * 0.8), C.iron, M.Metal)
	end
	for _, z in { -1.1, 1.1 } do
		member(ctx, Vector3.new(-2.8, 1.75, z), Vector3.new(-3.6, 3.6, z), 0.18, C.iron, M.Metal)
	end
	block(ctx, Vector3.new(0.18, 0.18, 2.4), f(ctx, -3.6, 3.6, 0), C.iron, M.Metal)
	-- trunks and a hatbox nobody came back for
	block(ctx, Vector3.new(2.6, 1.3, 1.8), f(ctx, 1.2, 2.4, 0.1), rgb(92, 56, 40), M.Leather, true)
	block(ctx, Vector3.new(2.7, 0.14, 1.9), f(ctx, 1.2, 2.8, 0.1), C.brass, M.Metal)
	block(ctx, Vector3.new(1.8, 0.9, 1.4), f(ctx, -0.9, 2.2, -0.3), rgb(70, 66, 58), M.Leather, true)
	post(ctx, 0.7, 1.1, f(ctx, 1.0, 3.4, 0.3), rgb(126, 96, 74), M.Fabric)
end

Builders.Churns = function(ctx)
	for i = 1, ctx.rng:NextInteger(3, 4) do
		local x = (i - 2.5) * 1.45 + ctx.rng:NextNumber(-0.15, 0.15)
		local z = (i % 2) * 0.6 - 0.3
		local grey = shade(ctx, C.galvanised, 0.08)
		post(ctx, 2.4, 1.3, f(ctx, x, 1.2, z), grey, M.Metal, true)
		post(ctx, 0.36, 1.0, f(ctx, x, 2.58, z), grey, M.Metal)
		post(ctx, 0.42, 0.62, f(ctx, x, 2.97, z), grey, M.Metal)
		post(ctx, 0.14, 0.8, f(ctx, x, 3.25, z), Kit.shade(grey, 0.85), M.Metal)
	end
end

Builders.FireBuckets = function(ctx)
	for _, x in { -1.8, 1.8 } do
		block(ctx, Vector3.new(0.3, 3.6, 0.32), f(ctx, x, 1.8, 0), C.red, M.Metal, true)
	end
	local bar = block(ctx, Vector3.new(4.0, 0.5, 0.25), f(ctx, 0, 3.5, 0), C.red, M.Metal)
	-- hand-painted on the red bar, chipped where the buckets have knocked it
	Lettering.paint(bar, Enum.NormalId.Front, "FIRE", {
		font = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold),
		canvas = Vector2.new(400, 50),
		light = 1,
		color = C.enamel,
		ground = C.red,
		bare = C.iron,
		wear = 0.6,
		box = { x = 0.05, y = 0.1, w = 0.9, h = 0.8 },
	})
	for _, x in { -1.1, 0, 1.1 } do
		post(ctx, 0.6, 0.06, f(ctx, x, 3.0, -0.3), C.iron, M.Metal)
		post(ctx, 0.95, 0.85, f(ctx, x, 2.2, -0.3), C.red, M.Metal)
	end
end

-- The timetable bill: the line's grey-green card under a teal header, ruled in three columns,
-- every service on it cancelled and the whole sheet stamped SUSPENDED; Ellie's appeal for Tom
-- (the same one that hangs in the Depot Hall) is pinned over its corner.
Builders.Timetable = function(ctx)
	for _, x in { -1.9, 1.9 } do
		post(ctx, 5.6, 0.26, f(ctx, x, 2.8, 0.1), C.woodDark, M.Wood, true)
	end
	block(ctx, Vector3.new(4.4, 3.2, 0.2), f(ctx, 0, 4.2, 0.1), C.woodDark, M.Wood)
	block(ctx, Vector3.new(4.6, 0.16, 0.42), f(ctx, 0, 5.88, 0.06), C.woodDark, M.Wood)
	local sheet = block(ctx, Vector3.new(4.0, 2.8, 0.06), f(ctx, 0, 4.2, -0.03), C.card)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(400, 280)
	gui.LightInfluence = 0.8
	gui.Parent = sheet
	local ink = rgb(30, 36, 40)
	local function frame(color: Color3, x: number, y: number, w: number, h: number): Frame
		local fr = Instance.new("Frame")
		fr.BorderSizePixel = 0
		fr.BackgroundColor3 = color
		fr.Position = UDim2.fromOffset(x, y)
		fr.Size = UDim2.fromOffset(w, h)
		fr.Parent = gui
		return fr
	end
	local function text(
		t: string,
		color: Color3,
		x: number,
		y: number,
		w: number,
		h: number,
		face: Font,
		align: Enum.TextXAlignment?
	)
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(x, y)
		label.Size = UDim2.fromOffset(w, h)
		label.FontFace = face
		label.Text = t
		label.TextColor3 = color
		label.TextScaled = true
		label.TextXAlignment = align or Enum.TextXAlignment.Left
		label.Parent = gui
		return label
	end
	-- letterpress, not typewriter (LORE.md section 5)
	local typed = Font.new(Font.fromEnum(Enum.Font.Garamond).Family, Enum.FontWeight.Bold)
	local heavy = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)
	frame(C.company, 0, 0, 400, 44)
	text("LAST TRAIN OUT", C.enamel, 14, 6, 220, 32, heavy)
	text("NIGHT SERVICE", rgb(206, 168, 92), 236, 12, 150, 22, heavy, Enum.TextXAlignment.Right)
	text("DEP.", ink, 14, 52, 60, 16, heavy)
	text("FOR", ink, 90, 52, 150, 16, heavy)
	text("REMARKS", ink, 250, 52, 136, 16, heavy, Enum.TextXAlignment.Right)
	frame(ink, 12, 72, 376, 2)
	local rows = {
		{ "18.20", "Stonebow", "CANCELLED" },
		{ "19.05", "Dogpole", "CANCELLED" },
		{ "20.40", "Butchery", "CANCELLED" },
		{ "22.15", "Gallowgate", "CANCELLED" },
		{ "02.00", "------------", "DO NOT WAIT" },
		{ "06.30", "Coldharbour Depot", "ON TIME" },
	}
	for i, row in rows do
		local y = 80 + (i - 1) * 31
		text(row[1], ink, 14, y, 64, 22, typed)
		text(row[2], ink, 90, y, 150, 22, typed)
		text(
			row[3],
			if i == #rows then rgb(36, 96, 66) else rgb(150, 30, 28),
			250,
			y,
			136,
			22,
			typed,
			Enum.TextXAlignment.Right
		)
		frame(rgb(120, 140, 134), 12, y + 27, 376, 1)
	end
	frame(ink, 80, 76, 1, 190)
	frame(ink, 244, 76, 1, 190)
	local stamp = frame(rgb(176, 36, 34), 60, 112, 230, 58)
	stamp.BackgroundTransparency = 1
	stamp.Rotation = -14
	local stroke = Instance.new("UIStroke")
	stroke.Color = rgb(176, 36, 34)
	stroke.Thickness = 4
	stroke.Transparency = 0.2
	stroke.Parent = stamp
	local word = text("SUSPENDED", rgb(176, 36, 34), 0, 0, 230, 58, heavy, Enum.TextXAlignment.Center)
	word.Parent = stamp
	word.Position = UDim2.fromOffset(8, 6)
	word.Size = UDim2.fromOffset(214, 46)
	word.TextTransparency = 0.2
	local poster =
		block(ctx, Vector3.new(1.3, 1.7, 0.04), f(ctx, 1.45, 4.8, -0.08) * Kit.angles(0, 0, -7), C.pad)
	letter(
		poster,
		Enum.NormalId.Front,
		"HAVE YOU SEEN TOM?",
		rgb(40, 52, 98),
		Font.new(Font.fromEnum(Enum.Font.Fondamento).Family), -- a private hand (LORE.md)
		Vector2.new(130, 170)
	)
	SignArt.dress(poster, Enum.NormalId.Front, "bill_tom")
	ball(ctx, 0.16, f(ctx, 1.4, 5.55, -0.14), C.red, M.SmoothPlastic)
end

-- A stone trough of flowers long dead.
Builders.Planter = function(ctx)
	block(ctx, Vector3.new(3.6, 1.2, 1.6), f(ctx, 0, 0.6, 0), shade(ctx, C.stone, 0.06), M.Concrete, true)
	block(ctx, Vector3.new(3.2, 0.1, 1.2), f(ctx, 0, 1.25, 0), rgb(44, 34, 28), M.Ground)
	for i = 1, 6 do
		local x = -1.3 + (i - 1) * 0.52
		local z = ctx.rng:NextNumber(-0.35, 0.35)
		local stem = f(ctx, x, 1.3, z)
			* Kit.angles(ctx.rng:NextNumber(-25, 25), 0, ctx.rng:NextNumber(-30, 30))
		block(ctx, Vector3.new(0.06, 1.2, 0.06), stem * CFrame.new(0, 0.6, 0), rgb(70, 66, 44))
		ball(ctx, 0.28, stem * CFrame.new(0, 1.15, 0), rgb(110, 44, 58), M.Fabric)
	end
end

-- The yard ------------------------------------------------------------------------------------------------

Builders.Haystack = function(ctx)
	local straw = shade(ctx, C.straw, 0.08)
	post(ctx, 3.2, 5.6, f(ctx, 0, 1.6, 0), straw, M.Grass, true)
	ball(ctx, 5.8, f(ctx, 0, 3.15, 0), Kit.shade(straw, 1.06), M.Grass)
	-- a pitchfork left leaning on it
	local fork = f(ctx, 2.4, 0, 1.2) * Kit.angles(0, 30, -22)
	block(ctx, Vector3.new(0.14, 5.0, 0.14), fork * CFrame.new(0, 2.5, 0), C.woodDark, M.Wood)
	for k = -1, 1 do
		block(ctx, Vector3.new(0.06, 0.8, 0.06), fork * CFrame.new(k * 0.18, 5.35, 0), C.iron, M.Metal)
	end
end

Builders.Cart = function(ctx)
	local wood = shade(ctx, C.weathered, 0.08)
	block(ctx, Vector3.new(6.4, 0.4, 3.6), f(ctx, 0, 2.6, 0), wood, M.WoodPlanks, true)
	for _, z in { -1.68, 1.68 } do
		block(ctx, Vector3.new(6.4, 1.1, 0.24), f(ctx, 0, 3.35, z), Kit.shade(wood, 0.92), M.WoodPlanks, true)
	end
	block(
		ctx,
		Vector3.new(0.24, 1.1, 3.12),
		f(ctx, -3.08, 3.35, 0),
		Kit.shade(wood, 0.92),
		M.WoodPlanks,
		true
	)
	for _, z in { -2.05, 2.05 } do
		rod(ctx, 0.36, 4.0, f(ctx, 0.6, 2.0, z) * Kit.angles(0, 90, 0), C.woodDark, M.Wood, true)
		rod(ctx, 0.5, 0.7, f(ctx, 0.6, 2.0, z) * Kit.angles(0, 90, 0), C.iron, M.Metal)
	end
	rod(ctx, 4.5, 0.3, f(ctx, 0.6, 2.0, 0) * Kit.angles(0, 90, 0), C.iron, M.Metal)
	-- the shafts rest on the ground where the horse once stood
	for _, z in { -1.0, 1.0 } do
		member(ctx, Vector3.new(3.1, 2.4, z), Vector3.new(7.6, 0.2, z), 0.25, C.woodDark, M.Wood)
	end
	ball(ctx, 1.3, f(ctx, -1.4, 3.4, -0.6), C.burlap, M.Fabric)
	ball(ctx, 1.1, f(ctx, -0.2, 3.3, 0.7), Kit.shade(C.burlap, 0.9), M.Fabric)
end

Builders.Pump = function(ctx)
	block(ctx, Vector3.new(3.6, 1.4, 1.8), f(ctx, 0, 0.7, 1.0), shade(ctx, C.stone, 0.06), M.Concrete, true)
	block(ctx, Vector3.new(3.2, 0.1, 1.4), f(ctx, 0, 1.32, 1.0), C.water, M.Glass).Reflectance = 0.2
	post(ctx, 4.4, 0.8, f(ctx, 0, 2.2, -0.4), C.iron, M.Metal, true)
	ball(ctx, 0.9, f(ctx, 0, 4.45, -0.4), C.iron, M.Metal)
	block(ctx, Vector3.new(0.25, 0.25, 1.1), f(ctx, 0, 3.0, 0.4), C.iron, M.Metal)
	member(ctx, Vector3.new(0, 4.2, -0.6), Vector3.new(0, 5.0, -2.8), 0.2, C.iron, M.Metal)
end

Builders.Wheelbarrow = function(ctx)
	local tray = shade(ctx, rgb(96, 72, 50), 0.08)
	block(ctx, Vector3.new(2.6, 0.8, 1.8), f(ctx, 0, 1.4, 0), tray, M.WoodPlanks, true)
	wedge(ctx, Vector3.new(1.8, 0.8, 0.9), f(ctx, 1.75, 1.4, 0) * Kit.angles(0, -90, 0), tray, M.WoodPlanks)
	rod(ctx, 0.3, 1.2, f(ctx, 2.0, 0.6, 0) * Kit.angles(0, 90, 0), C.iron, M.Metal)
	for _, z in { -0.7, 0.7 } do
		member(ctx, Vector3.new(1.9, 0.8, z), Vector3.new(-2.6, 1.6, z * 1.1), 0.16, C.woodDark, M.Wood)
		block(ctx, Vector3.new(0.14, 1.0, 0.14), f(ctx, -1.0, 0.5, z), C.woodDark, M.Wood)
	end
	ball(ctx, 0.8, f(ctx, -0.3, 2.0, 0.1), C.coal, M.Slate)
end

-- Standing water, black and still, catching the moon.
Builders.Puddle = function(ctx)
	for i = 1, ctx.rng:NextInteger(2, 3) do
		local thick = 0.04 + i * 0.012
		local part = post(
			ctx,
			thick,
			ctx.rng:NextNumber(3, 7),
			f(ctx, ctx.rng:NextNumber(-1.5, 1.5), i * 0.004 + thick / 2, ctx.rng:NextNumber(-1.5, 1.5)),
			C.water,
			M.SmoothPlastic
		)
		part.Reflectance = 0.28
	end
end

Builders.Barrels = function(ctx)
	for i = 1, 3 do
		local wood = shade(ctx, rgb(108, 74, 46), 0.1)
		if i == 3 then
			-- one on its side, rolled away
			local at = f(ctx, 1.4, 1.0, 2.0) * Kit.angles(0, ctx.rng:NextNumber(0, 60), 0)
			rod(ctx, 2.8, 2.0, at, wood, M.Wood, true)
			for _, dx in { -0.9, 0.9 } do
				rod(ctx, 0.18, 2.08, at * CFrame.new(dx, 0, 0), C.iron, M.Metal)
			end
		else
			local x = (i - 1.5) * 2.2
			post(ctx, 2.8, 2.0, f(ctx, x, 1.4, 0), wood, M.Wood, true)
			for _, y in { 0.6, 2.2 } do
				post(ctx, 0.18, 2.08, f(ctx, x, y, 0), C.iron, M.Metal)
			end
		end
	end
end

-- A dead fire: a ring of stones, charred logs, ash, and one ember that will not go out.
Builders.Bonfire = function(ctx)
	for k = 0, 7 do
		local a = k / 8 * math.pi * 2
		ball(
			ctx,
			0.8 + ctx.rng:NextNumber() * 0.3,
			f(ctx, math.cos(a) * 1.7, 0.25, math.sin(a) * 1.7),
			shade(ctx, C.stone, 0.1),
			M.Slate
		)
	end
	post(ctx, 0.06, 2.8, f(ctx, 0, 0.03, 0), rgb(54, 50, 48), M.Ground)
	for k = 0, 2 do
		rod(
			ctx,
			2.6,
			0.4,
			f(ctx, 0, 0.32 + k * 0.08, 0) * Kit.angles(0, k * 60, 0) * Kit.angles(0, 0, 8),
			rgb(26, 22, 20),
			M.Wood
		)
	end
	Kit.neon(ctx.parent, Vector3.one * 0.25, f(ctx, 0.2, 0.4, 0.1), rgb(255, 110, 40), Enum.PartType.Ball)
end

Builders.Graves = function(ctx)
	for i = 1, 4 do
		local x = (i - 2.5) * 2.4
		local tall = 2.0 + ctx.rng:NextNumber() * 1.0
		local stone = shade(ctx, C.stone, 0.12)
		local at = f(ctx, x, 0, ctx.rng:NextNumber(-0.4, 0.4))
			* Kit.angles(ctx.rng:NextNumber(-8, 8), ctx.rng:NextNumber(-10, 10), ctx.rng:NextNumber(-6, 6))
		block(ctx, Vector3.new(1.6, tall, 0.35), at * CFrame.new(0, tall / 2, 0), stone, M.Slate, true)
		rod(ctx, 0.3, 1.6, at * CFrame.new(0, tall, 0) * Kit.angles(0, 90, 0), stone, M.Slate)
		-- the mound in front, sunk into the ground
		ball(ctx, 2.6, at * CFrame.new(0, -0.85, -1.6), rgb(54, 46, 38), M.Ground)
	end
	block(
		ctx,
		Vector3.new(0.4, 3.6, 0.4),
		f(ctx, 5.0, 1.8, 1.2) * Kit.angles(0, 0, 6),
		C.stone,
		M.Slate,
		true
	)
	block(ctx, Vector3.new(1.8, 0.4, 0.32), f(ctx, 5.12, 2.8, 1.2) * Kit.angles(0, 0, 6), C.stone, M.Slate)
end

Builders.MineCart = function(ctx)
	for _, z in { -1.1, 1.1 } do
		block(ctx, Vector3.new(9, 0.3, 0.24), f(ctx, 0, 0.45, z), C.iron, M.Metal)
	end
	for k = -2, 2 do
		block(ctx, Vector3.new(0.8, 0.3, 3.0), f(ctx, k * 2, 0.15, 0), C.woodDark, M.Wood)
	end
	local rust = shade(ctx, rgb(116, 70, 44), 0.08)
	block(ctx, Vector3.new(3.2, 1.7, 2.1), f(ctx, 0.6, 1.95, 0), rust, M.CorrodedMetal, true)
	for _, dx in { -0.4, 1.6 } do
		for _, z in { -1.1, 1.1 } do
			rod(ctx, 0.2, 0.9, f(ctx, dx, 0.95, z) * Kit.angles(0, 90, 0), C.iron, M.Metal)
		end
	end
	for k = 1, 3 do
		ball(ctx, 1.0, f(ctx, -0.2 + k * 0.5, 2.85, (k % 2) * 0.4 - 0.2), C.coal, M.Slate)
	end
end

-- A swing frame in a yard where nobody plays; one swing still moving.
Builders.Swings = function(ctx)
	for _, x in { -3.4, 3.4 } do
		for _, z in { -1.6, 1.6 } do
			-- the two legs of each A differ a hair, so where they meet no faces coincide
			local thick = if z > 0 then 0.32 else 0.28
			member(ctx, Vector3.new(x, 0, z), Vector3.new(x, 8.0, 0), thick, C.iron, M.Metal, true)
		end
	end
	block(ctx, Vector3.new(7.2, 0.3, 0.3), f(ctx, 0, 8.1, 0), C.iron, M.Metal)
	for i, x in { -1.6, 1.6 } do
		local swing = f(ctx, x, 8.0, 0) * Kit.angles(if i == 2 then 22 else 0, 0, 0)
		for _, dx in { -0.65, 0.65 } do
			block(ctx, Vector3.new(0.05, 6.2, 0.05), swing * CFrame.new(dx, -3.1, 0), C.iron, M.Metal)
		end
		block(ctx, Vector3.new(1.5, 0.16, 0.7), swing * CFrame.new(0, -6.25, 0), C.woodDark, M.Wood)
	end
end

Builders.Topiary = function(ctx)
	block(ctx, Vector3.new(2.2, 2.0, 2.2), f(ctx, 0, 1.0, 0), shade(ctx, C.stone, 0.05), M.Concrete, true)
	local green = pick(ctx, FOLIAGE)
	ball(ctx, 3.2, f(ctx, 0, 3.4, 0), green, M.LeafyGrass)
	ball(ctx, 1.9, f(ctx, 0, 5.3, 0), Kit.shade(green, 1.06), M.LeafyGrass)
end

Builders.Well = function(ctx)
	local stone = shade(ctx, C.stone, 0.08)
	post(ctx, 2.4, 4.6, f(ctx, 0, 1.2, 0), stone, M.Slate, true)
	post(ctx, 0.04, 3.6, f(ctx, 0, 2.42, 0), C.water, M.SmoothPlastic).Reflectance = 0.3
	for _, x in { -2.5, 2.5 } do
		block(ctx, Vector3.new(0.4, 6.2, 0.4), f(ctx, x, 3.1, 0), C.woodDark, M.Wood, true)
	end
	Kit.wedge(
		ctx.parent,
		Vector3.new(6.2, 1.4, 1.8),
		f(ctx, 0, 6.9, -0.9),
		C.slate,
		{ material = M.Slate, collide = false }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(6.2, 1.38, 1.8),
		f(ctx, 0, 6.89, 0.9) * Kit.angles(0, 180, 0),
		C.slate,
		{ material = M.Slate, collide = false }
	)
	rod(ctx, 4.6, 0.5, f(ctx, 0, 4.4, 0), C.wood, M.Wood)
	block(ctx, Vector3.new(0.06, 1.6, 0.06), f(ctx, 0.4, 3.6, 0), C.burlap, M.Fabric)
	post(ctx, 0.7, 0.7, f(ctx, 0.4, 2.8, 0.1), C.woodDark, M.Wood)
end

Builders.PillarBox = function(ctx)
	post(ctx, 4.0, 1.7, f(ctx, 0, 2.0, 0), C.red, M.Metal, true)
	post(ctx, 0.4, 2.0, f(ctx, 0, 4.2, 0), C.red, M.Metal)
	ball(ctx, 1.9, f(ctx, 0, 4.42, 0), C.red, M.Metal)
	block(ctx, Vector3.new(0.9, 0.12, 0.2), f(ctx, 0, 3.4, -0.82), C.coal)
	block(ctx, Vector3.new(0.6, 0.6, 0.06), f(ctx, 0, 2.6, -0.86), C.enamel)
end

-- A semaphore signal, its arm stuck at danger.
Builders.SignalPost = function(ctx)
	block(ctx, Vector3.new(1.4, 0.8, 1.4), f(ctx, 0, 0.4, 0), C.stone, M.Concrete, true)
	post(ctx, 17, 0.6, f(ctx, 0, 9.3, 0), C.enamel, M.Wood, true)
	ball(ctx, 0.8, f(ctx, 0, 18.1, 0), C.iron, M.Metal)
	local arm = block(ctx, Vector3.new(3.8, 0.7, 0.15), f(ctx, 2.1, 15.5, -0.4), C.red, M.Wood)
	arm.Name = "SignalArm"
	block(ctx, Vector3.new(0.4, 0.72, 0.2), f(ctx, 3.3, 15.5, -0.4), C.enamel, M.Wood)
	block(ctx, Vector3.new(0.9, 1.4, 0.14), f(ctx, 0.2, 15.2, -0.5), C.iron, M.Metal)
	Kit.neon(ctx.parent, Vector3.new(0.4, 0.4, 0.06), f(ctx, 0.2, 15.5, -0.58), rgb(200, 40, 34))
	-- the ladder up the post
	for _, x in { -0.35, 0.35 } do
		block(ctx, Vector3.new(0.1, 14, 0.1), f(ctx, x, 7.4, 0.55), C.iron, M.Metal)
	end
	for y = 1.5, 14, 1.25 do
		block(ctx, Vector3.new(0.8, 0.08, 0.08), f(ctx, 0, y, 0.55), C.iron, M.Metal)
	end
end

-- Cover -------------------------------------------------------------------------------------------
--[[
	Tall, solid things to break the line of sight across the yard: GatePier, Chimney, Statue,
	Obelisk, Elm, and the sights DrinkingFountain and NoticeBoard. Each collides only through
	unseen "Cover" blocks, sheer and taller than a jump, so nothing can be climbed; what you
	see never collides. Footprints stay small enough that a Hollow (agent radius 2.2) always
	fits round them in a 12-stud tile.
]]
local GUARD = 9 -- the collision block is at least this tall: higher than any jump

local function guard(ctx: Context, sx: number, h: number, sz: number, z: number?)
	local tall = math.max(h, GUARD)
	Kit.block(
		ctx.parent,
		Vector3.new(sx, tall, sz),
		f(ctx, 0, tall / 2, z or 0),
		C.stone,
		{ name = "Cover", transparency = 1, shadow = false }
	)
end

local GARAMOND = Font.new(Font.fromEnum(Enum.Font.Garamond).Family, Enum.FontWeight.Bold)
local OSWALD = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)

local function piece(
	ctx: Context,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material
): BasePart
	return Kit.block(ctx.parent, size, cf, color, { material = material, collide = false })
end

-- A dressed-stone gate pier with a moulded cap and an urn, left standing where its gate went.
Builders.GatePier = function(ctx)
	local stone = shade(ctx, rgb(150, 142, 126), 0.08)
	local dark = Kit.shade(stone, 0.78)
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-4, 4), 0)
	local function at(y: number): CFrame
		return turn * CFrame.new(0, y, 0)
	end
	piece(ctx, Vector3.new(4.1, 0.6, 4.1), at(0.28), C.stone, M.Slate) -- plinth
	piece(ctx, Vector3.new(3.3, 10.4, 3.3), at(5.4), stone, M.Limestone)
	for _, y in { 3.1, 6.4 } do -- rusticated bands
		piece(ctx, Vector3.new(3.5, 0.32, 3.5), at(y), dark, M.Limestone)
	end
	piece(ctx, Vector3.new(3.9, 0.55, 3.9), at(10.75), dark, M.Limestone)
	piece(ctx, Vector3.new(2.7, 0.5, 2.7), at(11.2), stone, M.Limestone)
	piece(ctx, Vector3.new(1.0, 0.4, 1.0), at(11.62), dark, M.Limestone)
	piece(ctx, Vector3.new(1.5, 1.1, 1.5), at(12.3), stone, M.Limestone)
	piece(ctx, Vector3.new(0.8, 0.3, 0.8), at(13.0), dark, M.Limestone)
	guard(ctx, 3.4, 13, 3.4)
end

-- The chimney stack of a cottage that burned: the hearth still in it, two pots on the top.
Builders.Chimney = function(ctx)
	local brick = shade(ctx, rgb(122, 68, 52), 0.1)
	local soot = rgb(28, 26, 25)
	local h = ctx.rng:NextNumber(16, 19)
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-6, 6), 0)
	local function at(x: number, y: number, z: number): CFrame
		return turn * CFrame.new(x, y, z)
	end
	piece(ctx, Vector3.new(5.6, 0.5, 4.4), at(0, 0.2, -0.3), rgb(60, 54, 48), M.Slate)
	piece(ctx, Vector3.new(4.2, h, 3.0), at(0, h / 2, 0), brick, M.Brick)
	piece(ctx, Vector3.new(2.0, 2.4, 0.4), at(0, 1.45, -1.42), soot, M.Slate)
	piece(ctx, Vector3.new(2.8, 0.35, 0.6), at(0, 2.8, -1.6), rgb(84, 76, 66), M.Wood)
	piece(ctx, Vector3.new(4.6, 0.45, 3.4), at(0, h - 0.6, 0), Kit.shade(brick, 0.8), M.Brick)
	for _, x in { -0.95, 0.95 } do
		post(ctx, 1.5, 0.9, at(x, h + 0.7, 0), rgb(150, 82, 56), M.Concrete)
	end
	-- a charred joist still leaning on it
	piece(ctx, Vector3.new(0.5, 0.5, 7.5), at(1.4, 2.6, 2.6) * Kit.angles(38, 12, 0), rgb(36, 30, 26), M.Wood)
	guard(ctx, 4.2, h, 3.0)
end

-- A worthy in a frock coat on a granite pedestal, green with weather, a hand on his lapel.
Builders.Statue = function(ctx)
	local granite = shade(ctx, rgb(118, 116, 112), 0.06)
	local bronze = shade(ctx, rgb(74, 102, 90), 0.08)
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-10, 10), 0)
	local function at(x: number, y: number, z: number): CFrame
		return turn * CFrame.new(x, y, z)
	end
	piece(ctx, Vector3.new(4.5, 0.5, 4.5), at(0, 0.24, 0), Kit.shade(granite, 0.85), M.Granite)
	piece(ctx, Vector3.new(3.3, 8.2, 3.3), at(0, 4.45, 0), granite, M.Granite)
	piece(ctx, Vector3.new(3.7, 0.5, 3.7), at(0, 8.55, 0), Kit.shade(granite, 0.85), M.Granite)
	local plaque = piece(ctx, Vector3.new(2.2, 1.3, 0.1), at(0, 5.6, -1.68), rgb(96, 84, 52), M.Metal)
	letter(
		plaque,
		Enum.NormalId.Front,
		"ERECTED BY\nPUBLIC SUBSCRIPTION\nMDCCCLXXIX",
		rgb(206, 186, 120),
		GARAMOND,
		Vector2.new(220, 130)
	)
	SignArt.dress(plaque, Enum.NormalId.Front, "plaque_subscription")
	-- the figure: boots, trousers, the coat's skirts, body, arms, head and hat
	piece(ctx, Vector3.new(1.5, 0.4, 1.4), at(0, 9.0, 0), bronze, M.Metal)
	for _, x in { -0.32, 0.32 } do
		piece(ctx, Vector3.new(0.52, 2.4, 0.62), at(x, 10.4, 0), bronze, M.Metal)
	end
	piece(ctx, Vector3.new(1.55, 1.6, 0.95), at(0, 11.6, 0.05), Kit.shade(bronze, 0.92), M.Metal)
	piece(ctx, Vector3.new(1.4, 1.9, 0.82), at(0, 13.05, 0), bronze, M.Metal)
	piece(ctx, Vector3.new(0.4, 1.7, 0.42), at(0.9, 12.9, 0), Kit.shade(bronze, 0.92), M.Metal)
	piece(ctx, Vector3.new(0.4, 1.0, 0.42), at(-0.45, 13.4, -0.5) * Kit.angles(0, 0, 70), bronze, M.Metal)
	piece(ctx, Vector3.new(0.78, 0.9, 0.8), at(0, 14.45, 0), bronze, M.Metal)
	piece(ctx, Vector3.new(1.25, 0.12, 1.25), at(0, 14.94, 0), Kit.shade(bronze, 0.85), M.Metal)
	piece(ctx, Vector3.new(0.75, 0.75, 0.75), at(0, 15.37, 0), Kit.shade(bronze, 0.85), M.Metal)
	guard(ctx, 3.3, 9.0, 3.3)
end

-- A granite obelisk for the Queen's Jubilee, 1887, on a stepped base.
Builders.Obelisk = function(ctx)
	local granite = shade(ctx, rgb(104, 100, 98), 0.06)
	local dark = Kit.shade(granite, 0.82)
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-8, 8), 0)
	local function at(y: number): CFrame
		return turn * CFrame.new(0, y, 0)
	end
	piece(ctx, Vector3.new(4.6, 0.6, 4.6), at(0.28), dark, M.Granite)
	piece(ctx, Vector3.new(3.8, 0.6, 3.8), at(0.84), granite, M.Granite)
	local die = piece(ctx, Vector3.new(3.0, 2.8, 3.0), at(2.5), granite, M.Granite)
	letter(
		die,
		Enum.NormalId.Front,
		"V.R.\n1837 - 1887\nJUBILEE",
		rgb(214, 204, 184),
		GARAMOND,
		Vector2.new(160, 150)
	)
	SignArt.dress(die, Enum.NormalId.Front, "jubilee_die")
	piece(ctx, Vector3.new(3.3, 0.4, 3.3), at(4.05), dark, M.Granite)
	-- the shaft in three tapering drums
	local y = 4.2
	for k, w in { 2.3, 2.0, 1.7 } do
		local h = 4.2 - k * 0.3
		piece(ctx, Vector3.new(w, h, w), at(y + h / 2), granite, M.Granite)
		y += h - 0.04
	end
	-- the pyramidion: two crossed gables
	for g = 0, 1 do
		local cf = turn * Kit.angles(0, g * 90, 0) * CFrame.new(0, y + 0.8 + g * 0.03, 0)
		Kit.wedge(ctx.parent, Vector3.new(0.6, 1.6, 0.85), cf * CFrame.new(0, 0, -0.42), granite, {
			material = M.Granite,
			collide = false,
		})
		Kit.wedge(
			ctx.parent,
			Vector3.new(0.6, 1.57, 0.85),
			cf * CFrame.new(0, -0.015, 0.42) * Kit.angles(0, 180, 0),
			granite,
			{ material = M.Granite, collide = false }
		)
	end
	guard(ctx, 3.0, y, 3.0)
end

-- An old elm: a broad trunk you can stand behind, a high crown, no low limbs.
Builders.Elm = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(30, 38)
	local bark = shade(ctx, rgb(58, 48, 40), 0.1)
	local trunkH = h * 0.48
	local base = ctx.frame * Kit.angles(0, rng:NextNumber(0, 90), 0)
	post(ctx, trunkH + 0.4, 3.2, base * CFrame.new(0, trunkH / 2 - 0.2, 0), bark, M.Wood)
	for k = 0, 3 do -- buttress roots
		wedge(
			ctx,
			Vector3.new(0.9, 2.2, 1.6),
			base * Kit.angles(0, k * 90 + 45, 0) * CFrame.new(0, 1.05, -2.1),
			bark,
			M.Wood
		)
	end
	for k = 1, 3 do
		local len = h * rng:NextNumber(0.26, 0.34)
		local limb = base
			* CFrame.new(0, trunkH * rng:NextNumber(0.85, 0.98), 0)
			* Kit.angles(0, k * 120 + rng:NextNumber(-20, 20), rng:NextNumber(22, 38))
		block(ctx, Vector3.new(h * 0.035, len, h * 0.035), limb * CFrame.new(0, len / 2, 0), bark, M.Wood)
	end
	local color = pick(ctx, FOLIAGE)
	local balls = {}
	for k = 0, 1 do -- two broad clumps: balls are dear (432 tris each)
		local a = rng:NextNumber(0, math.pi * 2)
		local r = if k == 0 then 0 else h * 0.14
		table.insert(
			balls,
			ball(
				ctx,
				h * rng:NextNumber(0.34, 0.42),
				base * CFrame.new(math.cos(a) * r, trunkH + h * rng:NextNumber(0.2, 0.36), math.sin(a) * r),
				Kit.shade(color, rng:NextNumber(0.86, 1.08)),
				M.LeafyGrass
			)
		)
	end
	TreeCrowns.swap(balls, base, "crown_elm")
	guard(ctx, 2.9, trunkH, 2.9)
end

-- A cast-iron drinking fountain put up by the temperance society: a fluted column, a lion's
-- mask over a basin, the cup on its chain, and a trough for horses behind.
Builders.DrinkingFountain = function(ctx)
	local iron = shade(ctx, rgb(40, 54, 50), 0.06) -- painted deep green, gone dark
	local granite = rgb(110, 106, 102)
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-6, 6), 0)
	local function at(x: number, y: number, z: number): CFrame
		return turn * CFrame.new(x, y, z)
	end
	piece(ctx, Vector3.new(3.6, 0.5, 3.6), at(0, 0.22, 0), granite, M.Granite)
	piece(ctx, Vector3.new(2.2, 3.2, 2.2), at(0, 2.05, 0), iron, M.Metal)
	piece(ctx, Vector3.new(2.9, 0.5, 2.9), at(0, 3.85, -0.2), iron, M.Metal)
	piece(ctx, Vector3.new(2.5, 0.35, 2.5), at(0, 4.1, -0.2), C.water, M.Slate)
	piece(ctx, Vector3.new(0.6, 0.6, 0.3), at(0, 5.6, -0.5), C.brass, M.Metal) -- the lion's mask, worn bright
	post(ctx, 7.0, 0.9, at(0, 8.4, 0), iron, M.Metal)
	for _, y in { 5.2, 8.4, 11.6 } do
		piece(ctx, Vector3.new(1.1, 0.3, 1.1), at(0, y, 0), Kit.shade(iron, 0.8), M.Metal)
	end
	piece(ctx, Vector3.new(1.6, 0.4, 1.6), at(0, 12.05, 0), iron, M.Metal)
	piece(ctx, Vector3.new(0.6, 0.9, 0.6), at(0, 12.7, 0), C.brass, M.Metal)
	piece(ctx, Vector3.new(0.12, 0.9, 0.12), at(0.7, 4.6, -1.12), C.iron, M.Metal)
	piece(ctx, Vector3.new(0.35, 0.4, 0.35), at(0.7, 4.0, -1.12), C.brass, M.Metal)
	local sign = piece(ctx, Vector3.new(1.6, 0.7, 0.08), at(0, 2.7, -1.15), C.paint, M.SmoothPlastic)
	letter(
		sign,
		Enum.NormalId.Front,
		"TEMPERANCE\nSOCIETY 1868",
		rgb(30, 30, 30),
		GARAMOND,
		Vector2.new(160, 70)
	)
	SignArt.dress(sign, Enum.NormalId.Front, "plaque_temperance")
	-- the horse trough, low, behind it
	piece(ctx, Vector3.new(4.4, 1.6, 1.6), at(0, 0.8, 2.0), granite, M.Granite)
	piece(ctx, Vector3.new(4.0, 0.1, 1.2), at(0, 1.62, 2.0), C.water, M.Slate)
	guard(ctx, 2.2, 12, 2.2)
	guard(ctx, 4.4, GUARD, 1.6, 2.0)
end

-- The parish notice board: a gabled board on two posts, papered over and over. The notices
-- suggest; none explains.
local NOTICES = {
	{
		"MISSING",
		"Ellen Venn, aged 9.\nLast seen in Church Lane\non Tuesday evening.\nApply W. Venn, Butcher.",
	},
	{
		"ST. MICHAEL'S",
		"Evensong at Six.\nSermon: On the Thinning.\nAll are earnestly\nentreated to attend.",
	},
	{ "NOTICE", "The 9.40 up train\nwill not run until\nfurther notice.\nBy Order." },
	{ "LOST", "A grey mare, from\nthe Upper Field.\nShe would not\ncome to the bridle." },
	{ "NOTICE", "Persons are requested\nnot to walk the line\nafter dark.\nBy Order." },
}

Builders.NoticeBoard = function(ctx)
	local wood = shade(ctx, C.woodDark, 0.1)
	local paper = rgb(206, 190, 150) -- buff
	local turn = ctx.frame * Kit.angles(0, ctx.rng:NextNumber(-8, 8), 0)
	local function at(x: number, y: number, z: number): CFrame
		return turn * CFrame.new(x, y, z)
	end
	for _, x in { -2.1, 2.1 } do
		piece(ctx, Vector3.new(0.5, 9.2, 0.5), at(x, 4.6, 0), wood, M.Wood)
	end
	piece(ctx, Vector3.new(3.8, 3.4, 0.25), at(0, 6.0, 0.02), Kit.shade(wood, 1.2), M.WoodPlanks)
	for g = -1, 1, 2 do -- a little gabled roof
		piece(
			ctx,
			Vector3.new(2.6, 0.14, 1.1),
			at(g * 1.1, 8.55 + g * 0.02, -0.1) * Kit.angles(0, 0, -g * 24),
			C.slate,
			M.Slate
		)
	end
	local first = ctx.rng:NextInteger(1, #NOTICES)
	for k = 0, 1 do
		local index = (first + k * 2 - 1) % #NOTICES + 1
		local notice = NOTICES[index]
		local sheet = piece(
			ctx,
			Vector3.new(1.55, 2.3, 0.04),
			at(-0.85 + k * 1.7, 6.1 - k * 0.15, -0.14 - k * 0.03)
				* Kit.angles(0, 0, ctx.rng:NextNumber(-5, 5)),
			Kit.shade(paper, ctx.rng:NextNumber(0.75, 0.95)),
			M.SmoothPlastic
		)
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.CanvasSize = Vector2.new(155, 230)
		gui.LightInfluence = 1
		gui.Parent = sheet
		for i, line in { { text = notice[1], y = 0.04, h = 0.2 }, { text = notice[2], y = 0.27, h = 0.66 } } do
			local label = Instance.new("TextLabel")
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromScale(0.07, line.y)
			label.Size = UDim2.fromScale(0.86, line.h)
			label.FontFace = if i == 1 then OSWALD else GARAMOND
			label.Text = line.text
			label.TextColor3 = rgb(36, 30, 26)
			label.TextScaled = true
			label.TextWrapped = true
			label.TextTransparency = if i == 1 then 0.05 else 0.15
			label.Parent = gui
		end
		SignArt.dress(sheet, Enum.NormalId.Front, `bill_{index}`)
	end
	guard(ctx, 4.6, 9.2, 0.6)
end

-- The sinkhole edge ---------------------------------------------------------------------------
-- the edge's Blender pieces (Config/StationKit EdgeLip*), used when loaded (Tuning.StationLook)
local StationKit = require(script.Parent.StationKit)
local KitPieces = require(Shared.Config.StationKit).Pieces

-- The stop type a dressing context belongs to: the context carries the stop's palette, not its id.
local function stopOf(ctx: Context): string?
	local g = ctx.palette.ground
	for id, arch in Stations.List do
		local c = arch.palette.ground
		if
			math.abs(g.R * 255 - c[1]) < 0.5
			and math.abs(g.G * 255 - c[2]) < 0.5
			and math.abs(g.B * 255 - c[3]) < 0.5
		then
			return id
		end
	end
	return nil
end

--[[
	The edge as torn ground (Tuning.StationLook): the land itself is the barrier, nothing people put
	there. One piece of ground a tile (Config/StationKit EdgeLipA-C, by the stop's odds): a heaved crest
	over the stop with torn soil and roots on its face and hard rubble on it, the ground behind tilting
	toward the hole and ending in a jagged lip over the drop. Turned a few degrees off the rail's line
	and tinted toward the stop's ground, so no two tiles line up. Quality draws the piece in its painted
	maps (Server.EdgeLooks: setts, turf, crumbly soil with pebbles and roots, broken stone) once they are
	uploaded; phones (Performance) see its lighter, vertex-coloured version (<name>Lite), so the ground
	stays the barrier there too. Until the meshes load it is three plain parts in the same place. Now and then something of the stop's own is going over the lip
	(Quality only: tagged Detail, never collides).
]]
local function edgeGround(ctx: Context)
	local look = Tuning.StationLook
	local by = look.EdgeBy[Stations.baseOf(stopOf(ctx) or "")] or look.EdgeBy.Default
	local total = 0
	for _, w in by.lips do
		total += w
	end
	local roll = ctx.rng:NextNumber() * total
	local name = look.EdgeLips[#look.EdgeLips]
	for i, w in by.lips do
		if roll < w then
			name = look.EdgeLips[i]
			break
		end
		roll -= w
	end
	local yaw = math.rad(ctx.rng:NextNumber(-look.EdgeYaw, look.EdgeYaw))
	local at = f(ctx, 0, 0, ctx.rng:NextNumber(0, look.EdgeShift)) * CFrame.Angles(0, yaw, 0)
	local reach = (ctx.width + look.EdgeOverlap) / look.EdgeTile -- a little into each neighbour
	local scale = Vector3.new(reach, 1, 1)
	local g = ctx.palette.ground
	local top = math.max(g.R, g.G, g.B, 0.01)
	local tint = Color3.new(1, 1, 1):Lerp(Color3.new(g.R / top, g.G / top, g.B / top), look.Tint)
	-- the painted piece, only once its maps are there (it has no colour of its own)
	local looks = script.Parent.Parent:FindFirstChild("EdgeLooks")
	local skin = if KitPieces[name].look and looks then looks:FindFirstChild(name) else nil
	local mesh = if skin then StationKit.place(name, ctx.parent, at, scale) else nil
	-- phones (Performance) see the lighter version of the same ground; the barrier never goes
	local lite = StationKit.place(name .. "Lite", ctx.parent, at, scale)
	if mesh and skin and skin:IsA("SurfaceAppearance") then
		local coat = skin:Clone()
		coat.Color = tint
		coat.Parent = mesh
		if lite then
			mesh:AddTag("Detail")
			lite:AddTag("DetailFallback")
		end
	end
	if lite then
		lite.Color = tint
	end
	if not mesh and not lite then
		-- the part version: the heaved crest, the ground tipping over the lip, a broken slab on it
		local soil = shade(ctx, rgb(78, 64, 52), 0.1)
		local h = ctx.rng:NextNumber(1.2, 2)
		-- its foot under the yard's top, never level with a neighbour's (tiles are 12 apart)
		local p = ctx.frame.Position
		local foot = 0.15 + 0.12 * (math.floor((p.X + p.Z) / 12 + 0.5) % 3)
		local crest = wedge(
			ctx,
			Vector3.new(ctx.width - 0.1, h + foot, 3.6), -- short of its neighbours: no shared faces
			at * CFrame.new(0, (h - foot) / 2, 1.9) * CFrame.Angles(0, math.pi, 0),
			soil,
			M.Ground
		)
		local tipping = block(
			ctx,
			Vector3.new(ctx.width - 0.5, 0.9, 2.4),
			at * CFrame.new(0, -0.2, 4.6) * CFrame.Angles(-math.rad(ctx.rng:NextNumber(14, 26)), 0, 0),
			shade(ctx, rgb(92, 86, 80), 0.1),
			M.Slate
		)
		local slab = block(
			ctx,
			Vector3.new(ctx.rng:NextNumber(1, 1.6), 0.24, ctx.rng:NextNumber(0.8, 1.2)),
			at
				* CFrame.new(ctx.rng:NextNumber(-2, 2), h * 0.88, 0.4)
				* CFrame.Angles(math.rad(ctx.rng:NextNumber(40, 70)), ctx.rng:NextNumber(-0.3, 0.3), 0),
			shade(ctx, C.stone, 0.12),
			M.Slate
		)
		for _, standIn in { crest, tipping, slab } do
			standIn.Name = "EdgeFallback" -- the mesh's stand-in
		end
	end
	-- something of the stop's own going over the lip, the ground having taken it
	if #by.slips > 0 and ctx.width >= look.SlipWidth and ctx.rng:NextNumber() < 1 / look.SlipEvery then
		local kind = by.slips[ctx.rng:NextInteger(1, #by.slips)]
		local holder = Instance.new("Model")
		holder.Name = "Slipping"
		holder.Parent = ctx.parent
		local tilt = math.rad(ctx.rng:NextNumber(look.SlipTilt[1], look.SlipTilt[2]))
		local frame = f(ctx, ctx.rng:NextNumber(-1.5, 1.5), -look.SlipSink, Stations.Edge.RailBack - 0.2)
			* CFrame.Angles(tilt, ctx.rng:NextNumber(-0.35, 0.35), ctx.rng:NextNumber(-0.15, 0.15))
		Builders[kind]({
			parent = holder,
			base = ctx.base,
			frame = frame,
			width = math.min(ctx.width, look.SlipWidth),
			depth = 4,
			palette = ctx.palette,
			rng = ctx.rng,
			label = ctx.label,
		})
		for _, d in holder:GetDescendants() do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanQuery = false
				d:AddTag("Detail")
			end
		end
	end
end

--[[
	EdgeMark: one tile of the edge, the frame on the rail's line, -Z toward the train. An unseen
	stop the crew cannot walk or jump through (collision group EdgeRail: Hollows climb over it),
	Tuning.VoidMist.WallHeight tall, marked by a sagging rope on timber stakes so nobody walks into
	an invisible wall. The rope and stakes do not collide; the stop does. It carries the
	SinkholeEdge tag the tutorial's edge prompt and the void mist (MistService,
	VoidCurrentController, MistController) look for.
]]
Builders.EdgeMark = function(ctx)
	local height = Tuning.VoidMist.WallHeight
	local stop = Kit.block(
		ctx.parent,
		Vector3.new(ctx.width, height, 0.4),
		f(ctx, 0, height / 2, 0),
		rgb(26, 24, 22),
		{ name = "EdgeRail", transparency = 1, shadow = false }
	)
	stop.CanQuery = false -- tall and unseen: never in the way of the camera or a raycast
	stop:AddTag(Tutorial.EdgeTag)
	if Tuning.StationLook.Enabled then
		edgeGround(ctx) -- the ground is the barrier: no rope, stakes, lamps or glowing seams
		return
	end
	-- the marking: a stake at this tile's start and a rope along it at hip height
	local half = ctx.width / 2
	-- square timber: a round post per tile costs a stop thousands of triangles
	block(ctx, Vector3.new(0.3, 3.4, 0.3), f(ctx, -half + 0.2, 1.7, 0), C.woodDark, M.Wood)
	block(
		ctx,
		Vector3.new(math.max(ctx.width - 0.5, 0.5), 0.16, 0.16),
		f(ctx, 0.05, 2.75, 0),
		C.burlap,
		M.Fabric
	)
	-- no red glow at the edge: the ember seams and the red oil danger lamps are gone (owner's phone run,
	-- 12-04: "red glowing things on the edges of the platform which i do NOT want"). The rope and stakes
	-- still mark the edge.
end

-- A yard lamp: a gas lamp on a post, lighting a pool of the route round it. Not a SafeLight
-- (only the platform's lamps are): the dark between the pools is where Hollows wait.
Builders.YardLamp = function(ctx)
	block(ctx, Vector3.new(1.1, 0.6, 1.1), f(ctx, 0, 0.3, 0), C.iron, M.Metal, true)
	post(ctx, 9.4, 0.36, f(ctx, 0, 5, 0), C.iron, M.Metal, true)
	block(ctx, Vector3.new(1.6, 0.2, 0.2), f(ctx, 0, 8.6, 0), C.iron, M.Metal)
	block(ctx, Vector3.new(1.2, 0.3, 1.2), f(ctx, 0, 9.85, 0), C.iron, M.Metal)
	-- smoked glass round a burner and its flame (Visual/GasFlame), lit in the stop's lamp colour; the
	-- glass carries the light, so the kit's mesh (Builders/StationKit) leaves it showing
	local glass = Kit.block(
		ctx.parent,
		Vector3.new(0.8, 1.1, 0.8),
		f(ctx, 0, 10.55, 0),
		C.glass:Lerp(ctx.palette.light, 0.35),
		{ material = M.Glass, transparency = 0.5, collide = false, shadow = false }
	)
	glass.Name = "YardLamp" -- its gas flame breathes, or gutters (Controllers/StationVisualsController)
	local burner = post(ctx, 0.2, 0.12, f(ctx, 0, 10.1, 0), C.iron, M.Metal)
	burner:SetAttribute("KeepPrimitive", true)
	GasFlame.build(glass, f(ctx, 0, 10.2, 0), 0.52, ctx.palette.light, {
		halo = Vector3.new(0.72, 1.02, 0.72),
		haloAt = f(ctx, 0, 10.55, 0),
		glass = glass,
	})
	wedge(ctx, Vector3.new(1.3, 0.5, 0.65), f(ctx, 0, 11.35, -0.325), C.iron, M.Metal)
	wedge(ctx, Vector3.new(1.3, 0.5, 0.65), f(ctx, 0, 11.35, 0.325) * Kit.angles(0, 180, 0), C.iron, M.Metal)
	Kit.pointLight(glass, ctx.palette.light, 1.6, 30, false)
end

-- A lean dead tree for a remade stop's belts and copses (Tuning.StationRemake Ground): a leaning trunk and
-- two crooked limbs. With the remake's trees on, the village kit draws it as one of its dead or dying trees
-- fitted to the trunk (Tuning.StationRemake.Trees.Snag); the trunk collides as before.
Builders.Snag = function(ctx)
	local rng = ctx.rng
	local h = rng:NextNumber(16, 28)
	local color = shade(ctx, C.deadBark, 0.1)
	local trunk = ctx.frame * Kit.angles(rng:NextNumber(-5, 5), 0, rng:NextNumber(-8, 8))
	block(ctx, Vector3.new(h * 0.075, h, h * 0.075), trunk * CFrame.new(0, h / 2, 0), color, M.Wood, true)
	for i = 1, 2 do
		local len = h * rng:NextNumber(0.28, 0.44)
		local side = if i == 1 then 1 else -1
		local limb = trunk
			* CFrame.new(0, h * (0.5 + i * 0.14), 0)
			* Kit.angles(0, rng:NextNumber(0, 360), side * rng:NextNumber(30, 55))
		block(ctx, Vector3.new(h * 0.04, len, h * 0.04), limb * CFrame.new(0, len / 2, 0), color, M.Wood)
	end
end

-- A dead gas post along a remade stop's lanes (Tuning.StationRemake Ground; owner: "Dead, unlit posts"):
-- cast iron on a plinth, the lamplighter's ladder bar, an empty lantern gone dark and its cap, leaning a
-- little. No light, no flame: the lanes stay as dark as the yard. The shaft and lantern collide.
Builders.GasPost = function(ctx)
	local rng = ctx.rng
	local base = ctx.frame * Kit.angles(rng:NextNumber(-3.5, 3.5), 0, rng:NextNumber(-3, 3))
	local iron = shade(ctx, C.iron, 0.08)
	post(ctx, 1.6, 1.0, base * CFrame.new(0, 0.8, 0), iron, M.Metal, true)
	post(ctx, 7.6, 0.46, base * CFrame.new(0, 5.4, 0), iron, M.Metal, true)
	block(ctx, Vector3.new(1.9, 0.14, 0.14), base * CFrame.new(0, 8.6, 0), iron, M.Metal)
	block(
		ctx,
		Vector3.new(1.0, 1.25, 1.0),
		base * CFrame.new(0, 9.85, 0) * Kit.angles(0, 45, 0),
		rgb(18, 20, 19),
		M.Glass,
		true
	)
	wedge(ctx, Vector3.new(1.4, 0.5, 0.7), base * CFrame.new(0, 10.72, -0.35), iron, M.Metal)
	wedge(
		ctx,
		Vector3.new(1.4, 0.5, 0.7),
		base * CFrame.new(0, 10.72, 0.35) * Kit.angles(0, 180, 0),
		iron,
		M.Metal
	)
end

Builders.Scarecrow = function(ctx)
	post(ctx, 6.4, 0.3, f(ctx, 0, 3.2, 0), C.woodDark, M.Wood, true)
	block(ctx, Vector3.new(4.2, 0.25, 0.25), f(ctx, 0, 4.6, 0), C.woodDark, M.Wood)
	local coat = shade(ctx, rgb(70, 62, 52), 0.1)
	block(ctx, Vector3.new(2.0, 2.6, 0.7), f(ctx, 0, 3.6, 0), coat, M.Fabric)
	for _, s in { -1, 1 } do
		block(ctx, Vector3.new(1.6, 0.5, 0.5), f(ctx, s * 1.5, 4.55, 0), coat, M.Fabric)
		wedge(
			ctx,
			Vector3.new(0.4, 0.7, 0.44),
			f(ctx, s * 2.3, 4.25, 0) * Kit.angles(0, 0, s * 20),
			C.straw,
			M.Grass
		)
	end
	ball(ctx, 1.3, f(ctx, 0, 5.75, 0), C.burlap, M.Fabric)
	for _, x in { -0.22, 0.22 } do
		block(ctx, Vector3.new(0.18, 0.1, 0.05), f(ctx, x, 5.85, -0.63), C.coal)
	end
	block(ctx, Vector3.new(0.5, 0.06, 0.05), f(ctx, 0, 5.5, -0.63), C.coal)
	post(ctx, 0.08, 1.9, f(ctx, 0, 6.42, 0), C.coal, M.Fabric)
	post(ctx, 0.75, 1.0, f(ctx, 0, 6.82, 0), C.coal, M.Fabric)
end

-- Routes and broken ground -------------------------------------------------------------------

-- A tile of siding: two rails on sleepers, the rails joined end to end with the next tile's.
Builders.Siding = function(ctx)
	local length = ctx.width
	for _, x in { -4, 0, 4 } do
		if math.abs(x) < length / 2 - 0.6 then
			block(
				ctx,
				Vector3.new(1.0, 0.24, 6.4),
				f(ctx, x + ctx.rng:NextNumber(-0.15, 0.15), 0.1, 0)
					* Kit.angles(0, ctx.rng:NextNumber(-3, 3), 0),
				shade(ctx, C.woodDark, 0.08),
				M.Wood
			)
		end
	end
	for _, z in { -2.4, 2.4 } do
		block(ctx, Vector3.new(length, 0.36, 0.3), f(ctx, 0, 0.36, z), C.iron, M.CorrodedMetal)
	end
end

-- A goods wagon thrown on its side: the body, its underframe and wheels turned to the sky.
Builders.Wreck = function(ctx)
	local rust = shade(ctx, rgb(104, 64, 44), 0.1)
	local at = f(ctx, 0, 0, 0) * Kit.angles(0, ctx.rng:NextNumber(-5, 5), ctx.rng:NextNumber(-2, 2))
	block(ctx, Vector3.new(9.0, 3.4, 3.2), at * CFrame.new(0, 1.6, -0.4), rust, M.CorrodedMetal, true)
	for _, y in { 0.75, 2.45 } do
		block(ctx, Vector3.new(9.4, 0.5, 0.5), at * CFrame.new(0, y, 1.38), C.iron, M.Metal, true)
		for _, x in { -2.9, 2.9 } do
			rod(ctx, 0.36, 1.6, at * CFrame.new(x, y, 1.78) * Kit.angles(0, 90, 0), C.iron, M.Metal)
		end
	end
	-- a door torn off, lying in front
	block(
		ctx,
		Vector3.new(3.4, 0.24, 2.2),
		at
			* CFrame.new(ctx.rng:NextNumber(-2.5, 2.5), 0.1, -3.0)
			* Kit.angles(0, ctx.rng:NextNumber(-15, 15), 3),
		shade(ctx, rust, 0.08),
		M.CorrodedMetal
	)
end

-- A heap of fallen masonry on a spill of earth, a beam sticking out of it: cover to crouch behind.
Builders.Rubble = function(ctx)
	post(ctx, 0.5, 8.4, f(ctx, 0, 0.05, 0), shade(ctx, rgb(78, 68, 58), 0.08), M.Ground)
	for k = 1, 7 do
		local core = k <= 2
		local a = ctx.rng:NextNumber(0, math.pi * 2)
		local r = if core then ctx.rng:NextNumber(0, 0.8) else ctx.rng:NextNumber(1.4, 2.8)
		local size = Vector3.new(
			ctx.rng:NextNumber(1.4, 2.6),
			ctx.rng:NextNumber(0.8, 1.6),
			ctx.rng:NextNumber(1.0, 2.0)
		) * (if core then 1.4 else 1)
		local stone = k % 3 == 0
		block(
			ctx,
			size,
			f(ctx, math.cos(a) * r, size.Y / 2 + (if core then 0.1 else 0.05), math.sin(a) * r)
				* Kit.angles(
					ctx.rng:NextNumber(-14, 14),
					ctx.rng:NextNumber(0, 180),
					ctx.rng:NextNumber(-14, 14)
				),
			if stone then shade(ctx, C.stone, 0.1) else shade(ctx, rgb(122, 84, 66), 0.1),
			if stone then M.Slate else M.Brick,
			true
		)
	end
	block(
		ctx,
		Vector3.new(0.5, 0.5, 5.0),
		f(ctx, ctx.rng:NextNumber(-1, 1), 1.0, 0) * Kit.angles(22, ctx.rng:NextNumber(0, 180), 0),
		C.woodDark,
		M.Wood
	)
end

-- The road breaking up: tarmac plates cracked apart, one heaved up on edge, a kerbstone loose.
Builders.BrokenRoad = function(ctx)
	local tar = rgb(58, 56, 54)
	local heaved = ctx.rng:NextInteger(1, 4)
	for k = 1, 4 do
		local sx = if k % 2 == 1 then -1 else 1
		local sz = if k <= 2 then -1 else 1
		local size = Vector3.new(ctx.rng:NextNumber(3.4, 4.2), 0.3, ctx.rng:NextNumber(3.4, 4.2))
		local x = sx * (2.25 + ctx.rng:NextNumber(-0.2, 0.2))
		local z = sz * (2.25 + ctx.rng:NextNumber(-0.2, 0.2))
		if k == heaved then
			block(
				ctx,
				size + Vector3.new(0, 0.1, 0),
				f(ctx, x, 0.55, z)
					* Kit.angles(
						sz * ctx.rng:NextNumber(10, 16),
						ctx.rng:NextNumber(-10, 10),
						sx * ctx.rng:NextNumber(4, 8)
					),
				shade(ctx, tar, 0.06),
				M.Asphalt,
				true
			)
		else
			block(
				ctx,
				size,
				f(ctx, x, 0.06 + k * 0.03, z)
					* Kit.angles(
						ctx.rng:NextNumber(-2, 2),
						ctx.rng:NextNumber(-8, 8),
						ctx.rng:NextNumber(-2, 2)
					),
				shade(ctx, tar, 0.06),
				M.Asphalt
			)
		end
	end
	block(
		ctx,
		Vector3.new(2.4, 0.7, 0.9),
		f(ctx, ctx.rng:NextNumber(-2, 2), 0.3, ctx.rng:NextNumber(-2, 2))
			* Kit.angles(ctx.rng:NextNumber(-10, 10), ctx.rng:NextNumber(0, 180), ctx.rng:NextNumber(-8, 8)),
		C.stone,
		M.Concrete,
		true
	)
end

-- A raised timber stage on posts, a ramp up the front and a rail along the back: high ground.
Builders.Deck = function(ctx)
	local wood = shade(ctx, C.weathered, 0.1)
	local dark = Kit.shade(wood, 0.8)
	local h = 2.6
	block(ctx, Vector3.new(7.6, 0.4, 5.6), f(ctx, 0, h - 0.2, 1.2), wood, M.WoodPlanks, true)
	for _, x in { -3.4, 3.4 } do
		for _, z in { -1.2, 3.6 } do
			block(ctx, Vector3.new(0.5, h - 0.1, 0.5), f(ctx, x, (h - 0.1) / 2, z), dark, M.Wood, true)
		end
	end
	-- the ramp's tall end tucks under the front of the boards
	Kit.wedge(
		ctx.parent,
		Vector3.new(3.0, h - 0.05, 3.6),
		f(ctx, ctx.rng:NextNumber(-1.2, 1.2), (h - 0.05) / 2, -3.3),
		wood,
		{ material = M.WoodPlanks, collide = true }
	)
	for _, x in { -3.4, 0, 3.4 } do
		block(ctx, Vector3.new(0.3, 2.4, 0.3), f(ctx, x, h + 1.0, 3.72), dark, M.Wood, true)
	end
	block(ctx, Vector3.new(7.2, 0.25, 0.25), f(ctx, 0, h + 2.2, 3.72), dark, M.Wood, true)
	block(
		ctx,
		Vector3.new(2.0, 2.0, 2.0),
		f(ctx, ctx.rng:NextNumber(-2.4, 2.4), h + 0.95, 2.0) * Kit.angles(0, ctx.rng:NextNumber(-20, 20), 0),
		shade(ctx, C.wood, 0.1),
		M.WoodPlanks,
		true
	)
end

-- A dug-in line: two banks of sandbags either side of duckboards on dark, trodden earth.
Builders.Trench = function(ctx)
	block(ctx, Vector3.new(8.4, 0.1, 3.0), f(ctx, 0, 0.03, 0), rgb(46, 40, 34), M.Mud)
	block(ctx, Vector3.new(7.4, 0.12, 1.6), f(ctx, 0, 0.1, 0), C.woodDark, M.WoodPlanks)
	for _, z in { -2.3, 2.3 } do
		for k, x in { -3.0, -1.0, 1.0, 3.0 } do
			block(
				ctx,
				Vector3.new(1.8, 0.8, 1.1),
				f(ctx, x + ctx.rng:NextNumber(-0.06, 0.06), 0.38 + k * 0.015, z)
					* Kit.angles(0, ctx.rng:NextNumber(-4, 4), 0),
				shade(ctx, C.burlap, 0.1),
				M.Fabric,
				true
			)
		end
		for k, x in { -1.0, 1.0 } do
			block(
				ctx,
				Vector3.new(1.8, 0.7, 1.0),
				f(ctx, x, 1.1 + k * 0.015, z + ctx.rng:NextNumber(-0.1, 0.1))
					* Kit.angles(0, ctx.rng:NextNumber(-5, 5), 0),
				shade(ctx, C.burlap, 0.1),
				M.Fabric,
				true
			)
		end
	end
end

-- Builds `kind` if it is one of these; false otherwise.
function StationDressing.build(kind: string, ctx: Context): boolean
	local builder = Builders[kind]
	if builder == nil then
		return false
	end
	builder(ctx)
	return true
end

-- The platform clock's dial, for the clocks indoors (Builders/RoomDecor).
StationDressing.clockDial = dial

return StationDressing

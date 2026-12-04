--!strict
--[[
	Station buildings, containers and props, assembled from primitives.

	Every builder receives a Context: the model to build into, the slab part to
	weld to (so the piece falls with its ground), a frame at the piece's centre on
	the ground (local -Z faces the train), its footprint, the station palette and
	a Random for variation. Builders only create parts; StationBuilder welds them.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(ReplicatedStorage.Shared.Visual.Kit)
local GasFlame = require(ReplicatedStorage.Shared.Visual.GasFlame)
local Tutorial = require(ReplicatedStorage.Shared.Config.Tutorial)

local Lettering = require(script.Parent.Lettering)
local StationDressing = require(script.Parent.StationDressing)
local TownKit = require(script.Parent.TownKit)

export type Palette = { ground: Color3, accent: Color3, trim: Color3, light: Color3 }

export type Context = {
	parent: Model,
	base: BasePart,
	frame: CFrame,
	width: number, -- along local X
	depth: number, -- along local Z
	palette: Palette,
	rng: Random,
	label: string?,
	variant: number?, -- a planted tree's species and form (Builders/TreeVariety)
	plot: number?, -- studs of yard or garden behind a closed house, at its back (the full build)
	lean: boolean?, -- the full build's boundary: one wall or rail run per tile, its small parts Quality only
}

local StructureKit = {}

local C = {
	brick = Color3.fromRGB(122, 74, 58),
	brickDark = Color3.fromRGB(92, 56, 44),
	stone = Color3.fromRGB(176, 166, 150),
	slate = Color3.fromRGB(58, 60, 66),
	wood = Color3.fromRGB(110, 80, 54),
	woodDark = Color3.fromRGB(70, 50, 36),
	iron = Color3.fromRGB(52, 52, 56),
	rust = Color3.fromRGB(116, 70, 44),
	coal = Color3.fromRGB(28, 27, 26),
	glassWarm = Color3.fromRGB(222, 160, 98), -- lit from inside, too dim to glare
	glass = Color3.fromRGB(150, 170, 180),
	canvasA = Color3.fromRGB(150, 44, 48),
	canvasB = Color3.fromRGB(40, 70, 66), -- awnings: red and the line's teal
	enamel = Color3.fromRGB(204, 220, 232), -- clock faces and sign lettering: a cold white that survives warm light
	company = Color3.fromRGB(24, 58, 54), -- the line's teal-green enamel
	water = Color3.fromRGB(40, 48, 52),
}

local function f(ctx: Context, x: number, y: number, z: number): CFrame
	return ctx.frame * CFrame.new(x, y, z)
end

local function pitchedRoof(
	ctx: Context,
	width: number,
	depth: number,
	top: number,
	rise: number,
	color: Color3,
	material: Enum.Material
)
	Kit.wedge(
		ctx.parent,
		Vector3.new(width, rise, depth / 2),
		f(ctx, 0, top + rise / 2, -depth / 4),
		color,
		{ material = material }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(width, rise, depth / 2),
		f(ctx, 0, top + rise / 2, depth / 4) * Kit.angles(0, 180, 0),
		color,
		{ material = material }
	)
end

local function windowRow(ctx: Context, width: number, faceZ: number, y: number, count: number, lit: boolean)
	local pitch = width / count
	for i = 1, count do
		local x = -width / 2 + pitch * (i - 0.5)
		Kit.block(ctx.parent, Vector3.new(2.6, 3.4, 0.3), f(ctx, x, y, faceZ), C.stone, { collide = false })
		Kit.block(
			ctx.parent,
			Vector3.new(2.0, 2.8, 0.35),
			f(ctx, x, y, faceZ),
			if lit then C.glassWarm else C.glass,
			{
				material = if lit then Enum.Material.Neon else Enum.Material.Glass,
				transparency = if lit then 0.45 else 0.3,
				collide = false,
				shadow = false,
			}
		)
	end
end

-- Buildings -------------------------------------------------------------------------

local Builders: { [string]: (Context) -> () } = {}

Builders.StationHouse = function(ctx)
	local w, d, h = ctx.width - 3, ctx.depth - 4, 12
	Kit.block(
		ctx.parent,
		Vector3.new(w + 1, 1, d + 1),
		f(ctx, 0, 0.5, 0),
		C.stone,
		{ material = Enum.Material.Concrete }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w, h, d),
		f(ctx, 0, 1 + h / 2, 0),
		C.brick,
		{ material = Enum.Material.Brick }
	)
	for _, z in { -d / 2 - 0.15, d / 2 + 0.15 } do
		windowRow(ctx, w - 6, z, 7, 4, true)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(3.6, 6.5, 0.4),
		f(ctx, 0, 4.25, -d / 2 - 0.2),
		C.woodDark,
		{ material = Enum.Material.Wood, collide = false }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w + 4, 0.4, 5),
		f(ctx, 0, 8.4, -d / 2 - 2.4) * Kit.angles(-8, 0, 0),
		ctx.palette.accent,
		{ material = Enum.Material.Metal }
	)
	for _, x in { -w / 2 + 1, w / 2 - 1 } do
		Kit.post(
			ctx.parent,
			7.6,
			0.5,
			f(ctx, x, 4.4, -d / 2 - 4.6),
			C.iron,
			{ material = Enum.Material.Metal }
		)
	end
	pitchedRoof(ctx, w + 1.6, d + 1.6, 1 + h, 5, C.slate, Enum.Material.Slate)
	Kit.block(
		ctx.parent,
		Vector3.new(2, 6, 2),
		f(ctx, w / 3, h + 5, d / 6),
		C.brickDark,
		{ material = Enum.Material.Brick }
	)
	local clock = Kit.cylinder(
		ctx.parent,
		0.4,
		3.2,
		f(ctx, 0, h - 1.2, -d / 2 - 0.3) * Kit.angles(0, 90, 0),
		C.enamel,
		{ collide = false }
	)
	Kit.cylinder(ctx.parent, 0.3, 3.6, clock.CFrame * CFrame.new(-0.07, 0, 0), C.iron, { collide = false })
end

Builders.Shed = function(ctx)
	local w, d, h = ctx.width - 3, ctx.depth - 3, 8 + ctx.rng:NextNumber() * 2
	Kit.block(
		ctx.parent,
		Vector3.new(w, h, d),
		f(ctx, 0, h / 2, 0),
		C.rust,
		{ material = Enum.Material.CorrodedMetal }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w * 0.55, h * 0.75, 0.4),
		f(ctx, 0, h * 0.375, -d / 2 - 0.2),
		C.woodDark,
		{ material = Enum.Material.WoodPlanks, collide = false }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(w + 1, 2.5, d + 1),
		f(ctx, 0, h + 1.25, 0),
		C.iron,
		{ material = Enum.Material.CorrodedMetal }
	)
end

Builders.WaterTower = function(ctx)
	local legH = 13
	for _, x in { -4, 4 } do
		for _, z in { -4, 4 } do
			Kit.post(
				ctx.parent,
				legH,
				0.9,
				f(ctx, x, legH / 2, z),
				C.woodDark,
				{ material = Enum.Material.Wood }
			)
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(10, 0.6, 10),
		f(ctx, 0, legH, 0),
		C.woodDark,
		{ material = Enum.Material.WoodPlanks }
	)
	Kit.post(ctx.parent, 8, 11, f(ctx, 0, legH + 4.3, 0), C.wood, { material = Enum.Material.WoodPlanks })
	for _, y in { legH + 1.5, legH + 4.3, legH + 7.1 } do
		Kit.post(
			ctx.parent,
			0.3,
			11.3,
			f(ctx, 0, y, 0),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
	end
	Kit.post(ctx.parent, 0.8, 12, f(ctx, 0, legH + 8.7, 0), C.slate, { material = Enum.Material.Slate })
	Kit.block(
		ctx.parent,
		Vector3.new(0.8, 0.8, 7),
		f(ctx, 0, legH + 1, -6.5) * Kit.angles(-20, 0, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
end

-- A cattle dock: a brick-faced loading bank at the back with steps up, and the pens in front
-- of it, iron-railed on three sides with a gate gap toward the track.
Builders.CattleDock = function(ctx)
	local w, d = ctx.width - 4, ctx.depth - 4
	local bankD, bankH = d * 0.42, 1.6
	local bankZ = d / 2 - bankD / 2
	Kit.block(
		ctx.parent,
		Vector3.new(w, bankH, bankD),
		f(ctx, 0, bankH / 2, bankZ),
		C.brick,
		{ material = Enum.Material.Brick }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w + 0.4, 0.3, bankD + 0.4),
		f(ctx, 0, bankH + 0.15, bankZ),
		C.stone,
		{ material = Enum.Material.Slate }
	)
	-- steps up at one end: a long low step, a short high one on it, both tucked into the bank
	local front = bankZ - bankD / 2
	Kit.block(
		ctx.parent,
		Vector3.new(3, 0.75, 2.8),
		f(ctx, w / 2 - 2, 0.375, front - 1.3),
		C.stone,
		{ material = Enum.Material.Slate }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(2.7, 1.0, 1.5),
		f(ctx, w / 2 - 2, 1.1, front - 0.55),
		C.stone,
		{ material = Enum.Material.Slate }
	)
	-- the pens: posts every four studs round three sides, two rails, a gap for the gate
	local penD = d - bankD - 0.6
	local z0, z1 = -d / 2, -d / 2 + penD
	local function rail(a: Vector3, b: Vector3)
		for _, y in { 1.2, 2.6 } do
			local mid = (a + b) / 2
			local length = (b - a).Magnitude
			Kit.block(
				ctx.parent,
				Vector3.new(length, 0.2, 0.2),
				f(ctx, mid.X, y, mid.Z) * Kit.angles(0, math.deg(math.atan2(-(b - a).Z, (b - a).X)), 0),
				C.iron,
				{ material = Enum.Material.Metal }
			)
		end
	end
	local gate = 5
	for _, side in { -1, 1 } do
		local x = side * (w / 2 - 0.3)
		for z = z0, z1, 4 do
			Kit.post(ctx.parent, 3, 0.3, f(ctx, x, 1.5, z), C.iron, { material = Enum.Material.Metal })
		end
		rail(Vector3.new(x, 0, z0), Vector3.new(x, 0, z1))
		-- the front, either side of the gate
		local inner = side * gate / 2
		for xx = inner, x, side * 4 do
			Kit.post(ctx.parent, 3, 0.3, f(ctx, xx, 1.5, z0), C.iron, { material = Enum.Material.Metal })
		end
		rail(Vector3.new(inner, 0, z0), Vector3.new(x, 0, z0))
	end
	-- a divider down the middle of the pens
	rail(Vector3.new(0, 0, z0 + 4), Vector3.new(0, 0, z1))
	Kit.post(ctx.parent, 3, 0.3, f(ctx, 0, 1.5, z0 + 4), C.iron, { material = Enum.Material.Metal })
end

-- A brick chimney stack over a boiler or a winding engine: a plinth, a stack tapering in three
-- lifts with iron bands, a corbelled cap. The tallest thing on a stop after a headframe.
Builders.Chimney = function(ctx)
	local base = math.min(ctx.width, ctx.depth) - 6
	Kit.block(
		ctx.parent,
		Vector3.new(base, 4, base),
		f(ctx, 0, 2, 0),
		C.brickDark,
		{ material = Enum.Material.Brick }
	)
	local y, side = 4, base * 0.62
	for lift = 1, 3 do
		local h = 14 - lift * 2
		Kit.block(
			ctx.parent,
			Vector3.new(side, h, side),
			f(ctx, 0, y + h / 2, 0),
			if lift == 2 then C.brick else C.brickDark,
			{ material = Enum.Material.Brick }
		)
		Kit.block(
			ctx.parent,
			Vector3.new(side + 0.3, 0.4, side + 0.3),
			f(ctx, 0, y + h - 0.6, 0),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
		y += h
		side *= 0.86
	end
	Kit.block(
		ctx.parent,
		Vector3.new(side + 1.2, 1.2, side + 1.2),
		f(ctx, 0, y + 0.6, 0),
		C.brickDark,
		{ material = Enum.Material.Brick, collide = false }
	)
	-- the cold mouth: soot, no smoke (nobody has fired the boiler in years)
	Kit.block(
		ctx.parent,
		Vector3.new(side - 0.8, 0.3, side - 0.8),
		f(ctx, 0, y + 1.25, 0),
		C.coal,
		{ material = Enum.Material.Slate, collide = false }
	)
end

-- A signal gantry across the lane: lattice legs at both ends, a walkway beam overhead and
-- three dolls of semaphore signals on it, their lamps long out.
Builders.Gantry = function(ctx)
	local span, h = ctx.width - 4, 15
	for _, side in { -1, 1 } do
		local x = side * span / 2
		for _, z in { -0.9, 0.9 } do
			Kit.block(
				ctx.parent,
				Vector3.new(0.5, h, 0.5),
				f(ctx, x, h / 2, z),
				C.iron,
				{ material = Enum.Material.Metal }
			)
		end
		for y = 2, h - 2, 3.2 do
			Kit.block(
				ctx.parent,
				Vector3.new(0.2, 3.6, 0.2),
				f(ctx, x, y + 1.6, 0) * Kit.angles(48, 0, 0),
				C.iron,
				{ material = Enum.Material.Metal, collide = false }
			)
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(span + 1, 0.8, 2.6),
		f(ctx, 0, h + 0.4, 0),
		C.iron,
		{ material = Enum.Material.Metal }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(span + 1, 0.9, 0.12),
		f(ctx, 0, h + 1.25, -1.24),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	for k = -1, 1 do
		local x = k * span / 3.2
		Kit.post(ctx.parent, 7, 0.3, f(ctx, x, h + 4.3, 0.4), C.iron, { material = Enum.Material.Metal })
		Kit.block(
			ctx.parent,
			Vector3.new(0.18, 0.7, 3.4),
			f(ctx, x + 0.2, h + 6.4, -1.0) * Kit.angles(if k == 0 then -35 else 0, 0, 0),
			C.canvasA,
			{ collide = false }
		)
		Kit.block(
			ctx.parent,
			Vector3.new(0.5, 0.5, 0.5),
			f(ctx, x + 0.4, h + 6.4, 0.4),
			C.coal,
			{ material = Enum.Material.Glass, collide = false }
		)
	end
end

-- A clock tower: a stone base with an arched passage, a brick shaft, a clock face on every
-- side (stopped, each at its own hour), a slate pyramid and a weathervane.
Builders.ClockTower = function(ctx)
	local base = math.min(ctx.width, ctx.depth) - 8
	Kit.block(
		ctx.parent,
		Vector3.new(base, 6, base),
		f(ctx, 0, 3, 0),
		C.stone,
		{ material = Enum.Material.Limestone }
	)
	local shaft, top = base * 0.72, 26
	Kit.block(
		ctx.parent,
		Vector3.new(shaft, top - 6, shaft),
		f(ctx, 0, 6 + (top - 6) / 2, 0),
		C.brick,
		{ material = Enum.Material.Brick }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(shaft + 1, 1, shaft + 1),
		f(ctx, 0, top + 0.5, 0),
		C.stone,
		{ material = Enum.Material.Limestone }
	)
	for k = 0, 3 do
		local face = f(ctx, 0, top - 4, 0) * Kit.angles(0, k * 90, 0) * CFrame.new(0, 0, -shaft / 2 - 0.15)
		Kit.cylinder(ctx.parent, 0.3, 4.4, face * Kit.angles(0, 90, 0), C.enamel, { collide = false })
		Kit.cylinder(ctx.parent, 0.34, 4.9, face * CFrame.new(0, 0, 0.05) * Kit.angles(0, 90, 0), C.iron, {
			collide = false,
		})
		local hour = ctx.rng:NextNumber(0, 360)
		Kit.block(
			ctx.parent,
			Vector3.new(0.25, 1.5, 0.1),
			face * CFrame.new(0, 0, -0.25) * Kit.angles(0, 0, hour) * CFrame.new(0, 0.6, 0),
			C.iron,
			{ collide = false }
		)
		Kit.block(
			ctx.parent,
			Vector3.new(0.18, 2, 0.1),
			face * CFrame.new(0, 0, -0.3) * Kit.angles(0, 0, hour * 7) * CFrame.new(0, 0.85, 0),
			C.iron,
			{ collide = false }
		)
	end
	for _, side in { -1, 1 } do
		Kit.wedge(
			ctx.parent,
			Vector3.new(shaft + 1, 6, (shaft + 1) / 2),
			f(ctx, 0, top + 4, side * (shaft + 1) / 4) * Kit.angles(0, if side > 0 then 180 else 0, 0),
			C.slate,
			{ material = Enum.Material.Slate }
		)
	end
	Kit.post(
		ctx.parent,
		4,
		0.2,
		f(ctx, 0, top + 9, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(2.2, 0.6, 0.08),
		f(ctx, 0.6, top + 10.4, 0) * Kit.angles(0, ctx.rng:NextNumber(0, 360), 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
end

-- What is left of the old viaduct: stone piers with arched spans between them and a broken
-- deck high overhead, one span fallen. The dark under the arches is somewhere to hide.
Builders.Arches = function(ctx)
	local span = ctx.width - 4
	local piers, h = 3, 15
	local gap = span / (piers - 1)
	for k = 0, piers - 1 do
		local x = -span / 2 + k * gap
		Kit.block(
			ctx.parent,
			Vector3.new(3.4, h, 6),
			f(ctx, x, h / 2, 0),
			C.stone,
			{ material = Enum.Material.Limestone }
		)
	end
	for k = 0, piers - 2 do
		local x0 = -span / 2 + k * gap + 1.7
		local x1 = x0 + gap - 3.4
		local mid = (x0 + x1) / 2
		local half = (x1 - x0) / 2
		-- the arch's shoulders, rising to the crown
		Kit.wedge(
			ctx.parent,
			Vector3.new(5.6, 4.5, half),
			f(ctx, x0 + half / 2, h - 2.25, 0) * Kit.angles(0, 90, 0),
			C.stone,
			{ material = Enum.Material.Limestone }
		)
		Kit.wedge(
			ctx.parent,
			Vector3.new(5.6, 4.5, half),
			f(ctx, x1 - half / 2, h - 2.25, 0) * Kit.angles(0, -90, 0),
			C.stone,
			{ material = Enum.Material.Limestone }
		)
		if k == 0 then
			Kit.block(
				ctx.parent,
				Vector3.new(x1 - x0 + 3.4, 1.4, 6.6),
				f(ctx, mid, h + 0.7, 0),
				C.brickDark,
				{ material = Enum.Material.Brick }
			)
		else
			-- the fallen span lies broken at the foot of the piers
			Kit.block(
				ctx.parent,
				Vector3.new(half * 0.9, 1.4, 5.2),
				f(ctx, mid - half * 0.4, 0.9, -0.4) * Kit.angles(4, 12, 9),
				C.brickDark,
				{ material = Enum.Material.Brick }
			)
			Kit.block(
				ctx.parent,
				Vector3.new(half * 0.7, 1.2, 4.6),
				f(ctx, mid + half * 0.5, 0.7, 0.6) * Kit.angles(-6, -20, -7),
				C.stone,
				{ material = Enum.Material.Limestone }
			)
		end
	end
end

-- A bandstand: an octagon of iron columns on a stone plinth with steps, a lead roof rising
-- to a finial. Nobody has played in it for a long time.
Builders.Bandstand = function(ctx)
	local r = math.min(ctx.width, ctx.depth) / 2 - 3.5
	Kit.cylinder(ctx.parent, 1.6, r * 2 + 1, f(ctx, 0, 0.8, 0) * Kit.angles(0, 0, 90), C.stone, {
		material = Enum.Material.Limestone,
	})
	Kit.block(
		ctx.parent,
		Vector3.new(4, 0.8, 1.6),
		f(ctx, 0, 0.4, -r - 1.1),
		C.stone,
		{ material = Enum.Material.Limestone }
	)
	for k = 0, 7 do
		local a = math.rad(k * 45 + 22.5)
		Kit.post(
			ctx.parent,
			8,
			0.35,
			f(ctx, math.cos(a) * (r - 0.4), 5.6, math.sin(a) * (r - 0.4)),
			C.iron,
			{ material = Enum.Material.Metal }
		)
	end
	Kit.cylinder(ctx.parent, 0.6, r * 2 + 1.4, f(ctx, 0, 9.9, 0) * Kit.angles(0, 0, 90), C.company, {
		material = Enum.Material.Metal,
	})
	for _, side in { -1, 1 } do
		Kit.wedge(
			ctx.parent,
			Vector3.new(r * 1.7, 3.2, r * 0.85),
			f(ctx, 0, 11.8, side * r * 0.425) * Kit.angles(0, if side > 0 then 180 else 0, 0),
			C.slate,
			{ material = Enum.Material.Slate, collide = false }
		)
	end
	Kit.post(
		ctx.parent,
		2,
		0.25,
		f(ctx, 0, 14.2, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
end

Builders.CoalTower = function(ctx)
	local h = 20
	for _, x in { -8, 8 } do
		for _, z in { -8, 8 } do
			Kit.block(
				ctx.parent,
				Vector3.new(1.2, h, 1.2),
				f(ctx, x, h / 2, z),
				C.woodDark,
				{ material = Enum.Material.Wood }
			)
		end
		Kit.block(
			ctx.parent,
			Vector3.new(0.6, 0.6, 22),
			f(ctx, x, h * 0.45, 0) * Kit.angles(38, 0, 0),
			C.woodDark,
			{ material = Enum.Material.Wood, collide = false }
		)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(18, 9, 18),
		f(ctx, 0, h + 3.5, 0),
		C.wood,
		{ material = Enum.Material.WoodPlanks }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(18, 3, 18),
		f(ctx, 0, h + 9.5, 0),
		C.slate,
		{ material = Enum.Material.Slate }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(3, 1.4, 9),
		f(ctx, 0, h - 2.5, -11) * Kit.angles(-28, 0, 0),
		C.iron,
		{ material = Enum.Material.CorrodedMetal }
	)
	for i = 1, 6 do
		Kit.ball(
			ctx.parent,
			2 + ctx.rng:NextNumber() * 2,
			f(ctx, ctx.rng:NextNumber() * 6 - 3, 1, ctx.rng:NextNumber() * 6 - 3),
			C.coal,
			{ material = Enum.Material.Slate }
		)
		local _ = i
	end
end

Builders.CoalHeap = function(ctx)
	for i = 1, 13 do
		local radius = 1 - i / 16
		local x = (ctx.rng:NextNumber() - 0.5) * ctx.width * 0.7 * radius
		local z = (ctx.rng:NextNumber() - 0.5) * ctx.depth * 0.7 * radius
		local size = 4 + ctx.rng:NextNumber() * 4 * radius + 2
		Kit.ball(
			ctx.parent,
			size,
			f(ctx, x, size * 0.3 + (i / 13) * 3, z),
			Kit.shade(C.coal, 0.85 + ctx.rng:NextNumber() * 0.35),
			{ material = Enum.Material.Slate }
		)
	end
end

Builders.Hopper = function(ctx)
	local w, d = ctx.width - 3, ctx.depth - 4
	for _, x in { -w / 2 + 0.6, w / 2 - 0.6 } do
		for _, z in { -d / 2 + 0.6, d / 2 - 0.6 } do
			Kit.block(
				ctx.parent,
				Vector3.new(0.8, 7, 0.8),
				f(ctx, x, 3.5, z),
				C.iron,
				{ material = Enum.Material.Metal }
			)
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(w, 4, d),
		f(ctx, 0, 9, 0),
		C.rust,
		{ material = Enum.Material.CorrodedMetal }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(w, 2.5, d / 2),
		f(ctx, 0, 5.75, -d / 4) * Kit.angles(180, 180, 0),
		C.rust,
		{ material = Enum.Material.CorrodedMetal }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(w, 2.5, d / 2),
		f(ctx, 0, 5.75, d / 4) * Kit.angles(180, 0, 0),
		C.rust,
		{ material = Enum.Material.CorrodedMetal }
	)
	for i = 1, 4 do
		Kit.ball(
			ctx.parent,
			2.4,
			f(ctx, (i - 2.5) * 1.6, 11.2, 0),
			C.coal,
			{ material = Enum.Material.Slate, collide = false }
		)
	end
end

Builders.Workshop = function(ctx)
	local w, d, h = ctx.width - 3, ctx.depth - 3, 11
	Kit.block(
		ctx.parent,
		Vector3.new(w, h, d),
		f(ctx, 0, h / 2, 0),
		C.brickDark,
		{ material = Enum.Material.Brick }
	)
	windowRow(ctx, w - 4, -d / 2 - 0.15, 6.5, 5, ctx.rng:NextNumber() > 0.4)
	Kit.block(
		ctx.parent,
		Vector3.new(8, 8, 0.4),
		f(ctx, w / 2 - 7, 4, -d / 2 - 0.2),
		C.woodDark,
		{ material = Enum.Material.WoodPlanks, collide = false }
	)
	local teeth = 3
	for i = 1, teeth do
		local z = -d / 2 + d * (i - 0.5) / teeth
		Kit.wedge(
			ctx.parent,
			Vector3.new(w, 4, d / teeth),
			f(ctx, 0, h + 2, z) * Kit.angles(0, 180, 0),
			C.slate,
			{ material = Enum.Material.Slate }
		)
		Kit.block(
			ctx.parent,
			Vector3.new(w - 1, 3.4, 0.25),
			f(ctx, 0, h + 1.8, z - d / teeth / 2 + 0.2),
			C.glass,
			{
				material = Enum.Material.Glass,
				transparency = 0.4,
				collide = false,
			}
		)
	end
	Kit.post(
		ctx.parent,
		10,
		1.6,
		f(ctx, -w / 2 + 3, h + 5, d / 2 - 3),
		C.brick,
		{ material = Enum.Material.Brick }
	)
end

Builders.SignalBox = function(ctx)
	local w, d = ctx.width - 5, ctx.depth - 6
	Kit.block(
		ctx.parent,
		Vector3.new(w, 7, d),
		f(ctx, 0, 3.5, 0),
		C.brick,
		{ material = Enum.Material.Brick }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w + 1.4, 0.6, d + 1.4),
		f(ctx, 0, 7.3, 0),
		C.woodDark,
		{ material = Enum.Material.Wood }
	)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.block(
				ctx.parent,
				Vector3.new(0.6, 6, 0.6),
				f(ctx, sx * (w / 2 + 0.3), 10.6, sz * (d / 2 + 0.3)),
				ctx.palette.accent,
				{ collide = false }
			)
		end
	end
	-- the operating floor's glazing: real panes in a timber frame, solid, with the lamp burning inside.
	-- It was a glowing see-through box you could walk into (owner's phone run, 12-04)
	local frameColor = ctx.palette.accent
	local glass = C.glass:Lerp(C.glassWarm, 0.35)
	for _, side in
		{
			{ axis = "X", at = -d / 2 - 0.4, span = w },
			{ axis = "X", at = d / 2 + 0.4, span = w },
			{ axis = "Z", at = -w / 2 - 0.4, span = d },
			{ axis = "Z", at = w / 2 + 0.4, span = d },
		}
	do
		local alongX = side.axis == "X"
		local function place(along: number, y: number): CFrame
			return if alongX then f(ctx, along, y, side.at) else f(ctx, side.at, y, along)
		end
		local function size(along: number, y: number, thick: number): Vector3
			return if alongX then Vector3.new(along, y, thick) else Vector3.new(thick, y, along)
		end
		Kit.block(ctx.parent, size(side.span - 0.9, 3.9, 0.16), place(0, 10.6), glass, {
			material = Enum.Material.Glass,
			transparency = 0.55,
			collide = true,
			shadow = false,
		})
		-- sill, head and a glazing bar at mid height
		Kit.block(
			ctx.parent,
			size(side.span + 0.25, 0.32, 0.42),
			place(0, 8.53),
			frameColor,
			{ collide = false }
		)
		Kit.block(
			ctx.parent,
			size(side.span + 0.25, 0.34, 0.44),
			place(0, 12.62),
			frameColor,
			{ collide = false }
		)
		Kit.block(
			ctx.parent,
			size(side.span - 1.1, 0.12, 0.28),
			place(0, 10.6),
			frameColor,
			{ collide = false, shadow = false }
		):AddTag("Detail")
		-- mullions about every 2.6 studs
		local bays = math.max(math.floor(side.span / 2.6 + 0.5), 1)
		for i = 1, bays - 1 do
			Kit.block(
				ctx.parent,
				size(0.18, 3.7, 0.26),
				place(-side.span / 2 + i * side.span / bays, 10.6),
				frameColor,
				{ collide = false, shadow = false }
			):AddTag("Detail")
		end
	end
	-- the signalman's lamp, hung from the ceiling in the middle of the operating floor
	Kit.post(
		ctx.parent,
		1.2,
		0.08,
		f(ctx, 0, 12.3, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	local lantern = Kit.post(
		ctx.parent,
		0.9,
		0.64,
		f(ctx, 0, 11.3, 0),
		C.glass:Lerp(ctx.palette.light, 0.3),
		{ material = Enum.Material.Glass, transparency = 0.45, collide = false, shadow = false }
	)
	lantern.Name = "HangingLantern"
	GasFlame.build(lantern, f(ctx, 0, 10.95, 0), 0.36, ctx.palette.light, {
		halo = Vector3.new(0.56, 0.8, 0.56),
		haloAt = f(ctx, 0, 11.3, 0),
		round = true,
		glass = lantern,
	})
	Kit.pointLight(lantern, ctx.palette.light, 0.9, 16, false)
	Kit.block(
		ctx.parent,
		Vector3.new(w + 1.4, 1.4, d + 1.4),
		f(ctx, 0, 8.3, 0),
		ctx.palette.accent,
		{ material = Enum.Material.WoodPlanks }
	)
	pitchedRoof(ctx, w + 2.4, d + 2.4, 13.6, 3, C.slate, Enum.Material.Slate)
	Kit.block(
		ctx.parent,
		Vector3.new(2.4, 0.4, 8),
		f(ctx, w / 2 + 1.6, 3.7, -1) * Kit.angles(-42, 0, 0),
		C.woodDark,
		{ material = Enum.Material.Wood }
	)
end

Builders.CableDrums = function(ctx)
	-- two drums side by side, clear of each other (overlapping ones can share an end face)
	for i = 1, 2 do
		local x = (i - 1.5) * 5.1
		local drum = Kit.cylinder(
			ctx.parent,
			2.6,
			5,
			f(ctx, x, 2.5, (ctx.rng:NextNumber() - 0.5) * 3) * Kit.angles(0, 90, 0),
			C.wood,
			{ material = Enum.Material.WoodPlanks }
		)
		Kit.cylinder(
			ctx.parent,
			2.7,
			3.4,
			drum.CFrame,
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
	end
end

Builders.Stall = function(ctx)
	local w, d = ctx.width - 3, ctx.depth - 5
	Kit.block(
		ctx.parent,
		Vector3.new(w, 0.4, d),
		f(ctx, 0, 3, 0),
		C.wood,
		{ material = Enum.Material.WoodPlanks }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w - 0.4, 2.8, d - 0.4),
		f(ctx, 0, 1.4, 0),
		C.woodDark,
		{ material = Enum.Material.WoodPlanks }
	)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.post(
				ctx.parent,
				7.5,
				0.35,
				f(ctx, sx * (w / 2 - 0.3), 3.75, sz * (d / 2 - 0.3)),
				C.woodDark,
				{ material = Enum.Material.Wood, collide = false }
			)
		end
	end
	local stripes = 5
	for i = 1, stripes do
		local x = -w / 2 + w * (i - 0.5) / stripes
		Kit.block(
			ctx.parent,
			Vector3.new(w / stripes, 0.2, d + 1.6),
			f(ctx, x, 7.6, 0) * Kit.angles(-10, 0, 0),
			if i % 2 == 0 then C.canvasA else C.canvasB,
			{ material = Enum.Material.Fabric, collide = false }
		)
	end
	-- each good its own height band, so no two tops share a plane
	for i = 1, 5 do
		local good = Kit.block(
			ctx.parent,
			Vector3.new(
				0.6 + ctx.rng:NextNumber(),
				0.5 + (i - 1) * 0.16 + ctx.rng:NextNumber() * 0.12,
				0.6 + ctx.rng:NextNumber()
			),
			f(ctx, (ctx.rng:NextNumber() - 0.5) * (w - 1.5), 3.6, (ctx.rng:NextNumber() - 0.5) * (d - 1.5)),
			Color3.fromHSV(ctx.rng:NextNumber(), 0.35, 0.55),
			{ material = Enum.Material.Fabric, collide = false }
		)
		local _ = good
	end
end

Builders.Fountain = function(ctx)
	Kit.post(ctx.parent, 2, 18, f(ctx, 0, 1, 0), C.stone, { material = Enum.Material.Marble })
	Kit.post(
		ctx.parent,
		0.3,
		16,
		f(ctx, 0, 1.9, 0),
		C.water,
		{ material = Enum.Material.Glass, transparency = 0.3, collide = false }
	)
	Kit.post(ctx.parent, 6, 2, f(ctx, 0, 4, 0), C.stone, { material = Enum.Material.Marble })
	Kit.post(ctx.parent, 0.8, 6, f(ctx, 0, 7.2, 0), C.stone, { material = Enum.Material.Marble })
	Kit.ball(ctx.parent, 2, f(ctx, 0, 8.2, 0), ctx.palette.accent, { material = Enum.Material.Metal })
end

Builders.Headframe = function(ctx)
	local h = 30
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.block(
				ctx.parent,
				Vector3.new(1, h + 2, 1),
				f(ctx, sx * 7, h / 2, sz * 7) * Kit.angles(sz * 8, 0, -sx * 8),
				C.iron,
				{ material = Enum.Material.Metal }
			)
		end
		for y = 6, h - 4, 8 do
			Kit.block(
				ctx.parent,
				Vector3.new(0.4, 0.4, 14 - y * 0.25),
				f(ctx, sx * (7 - y * 0.13), y, 0),
				C.iron,
				{ material = Enum.Material.Metal, collide = false }
			)
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(8, 1, 8),
		f(ctx, 0, h, 0),
		C.iron,
		{ material = Enum.Material.DiamondPlate }
	)
	for _, z in { -1.8, 1.8 } do
		local wheel = Kit.cylinder(
			ctx.parent,
			0.6,
			9,
			f(ctx, 0, h + 4, z) * Kit.angles(0, 90, 0),
			C.rust,
			{ material = Enum.Material.CorrodedMetal, collide = false }
		)
		Kit.cylinder(
			ctx.parent,
			0.7,
			1.6,
			wheel.CFrame,
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(10, 8, 8),
		f(ctx, 0, 4, 10),
		C.brickDark,
		{ material = Enum.Material.Brick }
	)
	Kit.wedge(
		ctx.parent,
		Vector3.new(10, 3, 8),
		f(ctx, 0, 9.5, 10) * Kit.angles(0, 180, 0),
		C.slate,
		{ material = Enum.Material.Slate }
	)
end

Builders.TunnelMouth = function(ctx)
	local w, d = ctx.width, ctx.depth
	for i = 1, 9 do
		local x = -w / 2 + w * (i - 0.5) / 9
		local hgt = 16 + ctx.rng:NextNumber() * 10
		Kit.block(
			ctx.parent,
			Vector3.new(w / 9 + 2, hgt, d - 4),
			f(ctx, x, hgt / 2, 2) * Kit.angles(0, ctx.rng:NextNumber() * 10 - 5, ctx.rng:NextNumber() * 6 - 3),
			Kit.shade(Color3.fromRGB(70, 62, 56), 0.8 + ctx.rng:NextNumber() * 0.3),
			{ material = Enum.Material.Rock }
		)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(12, 11, 2),
		f(ctx, 0, 5.5, -d / 2 + 2.2),
		Color3.fromRGB(18, 17, 16), -- the bore's dark: as near black as the surface rule allows
		{ material = Enum.Material.SmoothPlastic, collide = false }
	)
	for _, x in { -6.5, 6.5 } do
		Kit.block(
			ctx.parent,
			Vector3.new(1.4, 12, 1.4),
			f(ctx, x, 6, -d / 2 + 1.2),
			C.woodDark,
			{ material = Enum.Material.Wood }
		)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(15, 1.6, 1.6),
		f(ctx, 0, 12, -d / 2 + 1.2),
		C.woodDark,
		{ material = Enum.Material.Wood }
	)
	local lamp =
		Kit.neon(ctx.parent, Vector3.new(0.8, 1, 0.8), f(ctx, 0, 10.6, -d / 2 + 0.2), ctx.palette.light)
	Kit.pointLight(lamp, ctx.palette.light, 1.2, 18, false)
end

Builders.Concourse = function(ctx)
	local w, d, h = ctx.width - 4, ctx.depth - 4, 16
	for x = -w / 2, w / 2, w / 6 do
		for _, z in { -d / 2, d / 2 } do
			Kit.post(ctx.parent, h, 1.4, f(ctx, x, h / 2, z), C.iron, { material = Enum.Material.Metal })
			Kit.post(ctx.parent, 1, 2.2, f(ctx, x, 0.5, z), C.stone, { material = Enum.Material.Marble })
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(w + 2, 1, d + 2),
		f(ctx, 0, h + 0.5, 0),
		C.iron,
		{ material = Enum.Material.Metal }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(w - 4, 0.4, d - 4),
		f(ctx, 0, h + 1.2, 0),
		C.glass,
		{ material = Enum.Material.Glass, transparency = 0.5, collide = false }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(8, 14, 8),
		f(ctx, 0, h + 8, d / 2 - 4),
		C.stone,
		{ material = Enum.Material.Marble }
	)
	local clock = Kit.cylinder(
		ctx.parent,
		0.4,
		5.4,
		f(ctx, 0, h + 11, d / 2 - 8.25) * Kit.angles(0, 90, 0),
		C.enamel,
		{ collide = false }
	)
	Kit.cylinder(
		ctx.parent,
		0.3,
		6,
		clock.CFrame * CFrame.new(-0.06, 0, 0),
		ctx.palette.accent,
		{ material = Enum.Material.Metal, collide = false }
	)
	for _, x in { -w / 3, 0, w / 3 } do
		local lamp =
			Kit.neon(ctx.parent, Vector3.new(1.4, 0.4, 1.4), f(ctx, x, h - 0.6, 0), ctx.palette.light)
		Kit.pointLight(lamp, ctx.palette.light, 1.6, 30, false)
	end
end

function StructureKit.building(kind: string, ctx: Context)
	local builder = Builders[kind]
	if builder then
		builder(ctx)
	elseif TownKit.has(kind) then
		TownKit.build(kind, ctx)
	end
end

-- Containers --------------------------------------------------------------------------

local ContainerBuilders: { [string]: (Context) -> BasePart } = {}

ContainerBuilders.Crate = function(ctx)
	local box = Kit.block(
		ctx.parent,
		Vector3.new(3, 2.4, 2.4),
		f(ctx, 0, 1.2, 0),
		Color3.fromRGB(134, 98, 62),
		{ material = Enum.Material.WoodPlanks }
	)
	for _, y in { 0.2, 2.2 } do
		Kit.block(
			ctx.parent,
			Vector3.new(3.06, 0.22, 2.46),
			f(ctx, 0, y, 0),
			C.woodDark,
			{ material = Enum.Material.Wood, collide = false }
		)
	end
	-- the upright slat is a touch deeper than the bands so their faces never share a plane
	Kit.block(
		ctx.parent,
		Vector3.new(0.22, 2.46, 2.5),
		f(ctx, 0, 1.2, 0),
		C.woodDark,
		{ material = Enum.Material.Wood, collide = false }
	)
	return box
end

ContainerBuilders.Locker = function(ctx)
	local body = Kit.block(
		ctx.parent,
		Vector3.new(2.6, 6, 1.8),
		f(ctx, 0, 3, 0),
		Color3.fromRGB(70, 92, 96),
		{ material = Enum.Material.Metal }
	)
	for i = 1, 3 do
		Kit.block(
			ctx.parent,
			Vector3.new(1.4, 0.12, 0.06),
			f(ctx, 0, 4.6 + i * 0.3, -0.92),
			C.iron,
			{ collide = false }
		)
	end
	Kit.block(
		ctx.parent,
		Vector3.new(0.12, 0.8, 0.12),
		f(ctx, 0.9, 3, -0.95),
		Color3.fromRGB(201, 160, 82),
		{ material = Enum.Material.Metal, collide = false }
	)
	return body
end

ContainerBuilders.CoalBin = function(ctx)
	local base = Kit.block(
		ctx.parent,
		Vector3.new(4.4, 0.4, 3.2),
		f(ctx, 0, 0.2, 0),
		C.iron,
		{ material = Enum.Material.CorrodedMetal }
	)
	for _, x in { -2.1, 2.1 } do
		Kit.block(
			ctx.parent,
			Vector3.new(0.3, 2.4, 3.1),
			f(ctx, x, 1.4, 0),
			C.rust,
			{ material = Enum.Material.CorrodedMetal }
		)
	end
	-- end walls sit between the side walls, a little lower, so the corners are clean
	for _, z in { -1.5, 1.5 } do
		Kit.block(
			ctx.parent,
			Vector3.new(3.9, 2.3, 0.3),
			f(ctx, 0, 1.35, z),
			C.rust,
			{ material = Enum.Material.CorrodedMetal }
		)
	end
	for i = 1, 5 do
		Kit.ball(
			ctx.parent,
			1.4 + ctx.rng:NextNumber() * 0.6,
			f(ctx, (i - 3) * 0.75, 2.1 + ctx.rng:NextNumber() * 0.3, (ctx.rng:NextNumber() - 0.5) * 1.4),
			C.coal,
			{ material = Enum.Material.Slate, collide = false }
		)
	end
	return base
end

ContainerBuilders.ToolChest = function(ctx)
	local body = Kit.block(
		ctx.parent,
		Vector3.new(3.2, 1.9, 1.9),
		f(ctx, 0, 0.95, 0),
		Color3.fromRGB(150, 44, 40),
		{ material = Enum.Material.Metal }
	)
	Kit.block(ctx.parent, Vector3.new(3.26, 0.1, 1.96), f(ctx, 0, 1.5, 0), C.iron, { collide = false })
	Kit.block(
		ctx.parent,
		Vector3.new(1.2, 0.16, 0.16),
		f(ctx, 0, 2.0, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	return body
end

ContainerBuilders.Vault = function(ctx)
	local body = Kit.block(
		ctx.parent,
		Vector3.new(3.4, 4.2, 3),
		f(ctx, 0, 2.1, 0),
		Color3.fromRGB(34, 36, 40),
		{ material = Enum.Material.Metal }
	)
	local dial = Kit.cylinder(
		ctx.parent,
		0.3,
		1.3,
		f(ctx, 0, 2.6, -1.55) * Kit.angles(0, 90, 0),
		Color3.fromRGB(201, 160, 82),
		{ material = Enum.Material.Metal, collide = false }
	)
	Kit.cylinder(ctx.parent, 0.32, 0.4, dial.CFrame, C.iron, { collide = false })
	for _, x in { -1.4, 1.4 } do
		for _, y in { 0.5, 3.7 } do
			Kit.ball(
				ctx.parent,
				0.25,
				f(ctx, x, y, -1.52),
				Color3.fromRGB(201, 160, 82),
				{ material = Enum.Material.Metal, collide = false }
			)
		end
	end
	Kit.block(ctx.parent, Vector3.new(0.2, 1.2, 0.2), f(ctx, 1.1, 1.8, -1.6), C.iron, { collide = false })
	return body
end

-- Returns the part the search prompt hangs from.
function StructureKit.container(kind: string, ctx: Context): BasePart
	local builder = ContainerBuilders[kind] or ContainerBuilders.Crate
	return builder(ctx)
end

-- Props ---------------------------------------------------------------------------------

local Props: { [string]: (Context) -> () } = {}

Props.Lamp = function(ctx)
	Kit.block(
		ctx.parent,
		Vector3.new(1.2, 0.6, 1.2),
		f(ctx, 0, 0.3, 0),
		C.iron,
		{ material = Enum.Material.Metal }
	)
	Kit.post(ctx.parent, 9, 0.4, f(ctx, 0, 4.8, 0), C.iron, { material = Enum.Material.Metal })
	Kit.block(
		ctx.parent,
		Vector3.new(1.3, 0.3, 1.3),
		f(ctx, 0, 9.4, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	-- smoked glass round a gas flame (Visual/GasFlame), as the yard lamps and hanging lanterns: a bare
	-- glowing block read as no flame at all (owner's phone run, 12-04: "most dont" have the right flame).
	-- Named HangingLantern so its flame breathes and gutters (Controllers/StationVisualsController)
	local lens = Kit.block(
		ctx.parent,
		Vector3.new(0.9, 1.2, 0.9),
		f(ctx, 0, 10.1, 0),
		C.glass:Lerp(ctx.palette.light, 0.3),
		{ material = Enum.Material.Glass, transparency = 0.45, collide = false, shadow = false }
	)
	lens.Name = "HangingLantern"
	GasFlame.build(lens, f(ctx, 0, 9.62, 0), 0.5, ctx.palette.light, {
		halo = Vector3.new(0.8, 1.1, 0.8),
		haloAt = f(ctx, 0, 10.1, 0),
		glass = lens,
	})
	for _, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		Kit.block(
			ctx.parent,
			Vector3.new(0.08, 1.2, 0.08),
			f(ctx, c[1] * 0.46, 10.1, c[2] * 0.46),
			C.iron,
			{ material = Enum.Material.Metal, collide = false, shadow = false }
		):AddTag("Detail")
	end
	Kit.block(
		ctx.parent,
		Vector3.new(1.4, 0.35, 1.4),
		f(ctx, 0, 10.85, 0),
		C.iron,
		{ material = Enum.Material.Metal, collide = false }
	)
	Kit.pointLight(lens, ctx.palette.light, 1.3, 24, false)
	-- a lamp keeps Hollows out of its pool of light in the tutorial (HollowService)
	lens:SetAttribute("Radius", Tutorial.SafeLight.LampRadius)
	lens:AddTag(Tutorial.SafeLight.Tag)
end

Props.Bench = function(ctx)
	Kit.block(
		ctx.parent,
		Vector3.new(5, 0.3, 1.6),
		f(ctx, 0, 1.6, 0),
		C.wood,
		{ material = Enum.Material.WoodPlanks }
	)
	Kit.block(
		ctx.parent,
		Vector3.new(5, 1.4, 0.25),
		f(ctx, 0, 2.6, 0.75) * Kit.angles(-8, 0, 0),
		C.wood,
		{ material = Enum.Material.WoodPlanks, collide = false }
	)
	for _, x in { -2.1, 2.1 } do
		Kit.block(
			ctx.parent,
			Vector3.new(0.3, 1.6, 1.5),
			f(ctx, x, 0.8, 0),
			C.iron,
			{ material = Enum.Material.Metal }
		)
	end
end

-- The running-in board: the stop's name in white on the line's teal enamel, a white keyline
-- inset from the edge, in a cast-iron frame on two posts with ball finials.
--[[
	The running-in board (LORE.md section 5): the station's name in white grotesque capitals on
	deep ultramarine vitreous enamel, in a timber frame, on two cast-iron posts with
	"mustard pot" caps. Sooted along the top and chipped to the iron here and there.
]]
local ENAMEL_BLUE = Color3.fromRGB(26, 38, 86)
local SIGN_WHITE = Color3.fromRGB(226, 228, 222)

Props.Sign = function(ctx)
	for _, x in { -6, 6 } do
		Kit.post(ctx.parent, 8, 0.44, f(ctx, x, 4, 0), C.iron, { material = Enum.Material.Metal })
		-- the mustard pot: a collar, the pot and its lid
		Kit.post(
			ctx.parent,
			0.3,
			0.62,
			f(ctx, x, 8.05, 0),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
		Kit.post(
			ctx.parent,
			0.5,
			0.52,
			f(ctx, x, 8.43, 0),
			C.iron,
			{ material = Enum.Material.Metal, collide = false }
		)
		Kit.block(ctx.parent, Vector3.new(0.3, 0.16, 0.3), f(ctx, x, 8.75, 0), C.iron, {
			material = Enum.Material.Metal,
			collide = false,
		})
	end
	local board = Kit.block(
		ctx.parent,
		Vector3.new(14, 2.6, 0.4),
		f(ctx, 0, 6.6, 0),
		ENAMEL_BLUE,
		{ material = Enum.Material.SmoothPlastic, reflectance = 0.04, collide = false }
	)
	Kit.block(ctx.parent, Vector3.new(14.5, 3.1, 0.3), f(ctx, 0, 6.6, 0), C.woodDark, {
		material = Enum.Material.Wood,
		collide = false,
	})
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		-- sign-writer's paint on the enamel, worn and flaked, the board's edge knocked to the iron
		local paint = Lettering.paint(board, face, string.upper(ctx.label or ""), {
			font = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold),
			canvas = Vector2.new(700, 130),
			light = 0.25,
			color = SIGN_WHITE,
			ground = ENAMEL_BLUE,
			bare = Color3.fromRGB(20, 18, 18),
			wear = 0.55,
			box = { x = 0.05, y = 0.14, w = 0.9, h = 0.74 },
		})
		-- soot from the engines, heaviest along the top edge
		local soot = Instance.new("Frame")
		soot.BorderSizePixel = 0
		soot.BackgroundColor3 = Color3.fromRGB(12, 10, 10)
		soot.Size = UDim2.fromScale(1, 0.5)
		soot.ZIndex = 4
		soot.Parent = paint.Parent
		local fade = Instance.new("UIGradient")
		fade.Rotation = 90
		fade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(1, 1),
		})
		fade.Parent = soot
	end
end

Props.DecorCrates = function(ctx)
	for i = 1, 2 + (if ctx.rng:NextNumber() > 0.5 then 1 else 0) do
		local s = 1.8 + ctx.rng:NextNumber() * 1.2
		-- the second ground crate stands a touch short, so two equal crates never share a top
		local h = if i == 2 then s - 0.03 else s
		Kit.block(
			ctx.parent,
			Vector3.new(s, h, s),
			f(ctx, (i - 2) * 2.4, h / 2 + (if i == 3 then 2.02 else 0), ctx.rng:NextNumber() - 0.5)
				* Kit.angles(0, ctx.rng:NextNumber() * 40, 0),
			Color3.fromRGB(118, 88, 58),
			{ material = Enum.Material.WoodPlanks }
		)
	end
end

Props.Railing = function(ctx)
	for _, x in { -5, 0, 5 } do
		if ctx.rng:NextNumber() > 0.2 then
			Kit.block(
				ctx.parent,
				Vector3.new(0.35, 3.4, 0.35),
				f(ctx, x, 1.7, 0) * Kit.angles(ctx.rng:NextNumber() * 14 - 7, 0, 0),
				C.iron,
				{ material = Enum.Material.Metal }
			)
		end
	end
	Kit.block(
		ctx.parent,
		Vector3.new(11 * (0.6 + ctx.rng:NextNumber() * 0.4), 0.25, 0.25),
		f(ctx, 0, 3.2, 0) * Kit.angles(0, 0, ctx.rng:NextNumber() * 10 - 5),
		C.iron,
		{ material = Enum.Material.Metal }
	)
end

-- Station props: the few here, and the trees, boundaries, platform and yard (StationDressing).
function StructureKit.prop(kind: string, ctx: Context)
	local builder = Props[kind]
	if builder then
		builder(ctx)
	elseif TownKit.has(kind) then
		TownKit.build(kind, ctx)
	else
		StationDressing.build(kind, ctx)
	end
end

return StructureKit

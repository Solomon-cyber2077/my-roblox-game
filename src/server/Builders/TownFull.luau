--!strict
--[[
	The town plan's full build (Tuning.StationRemake.Parts Full, Config/StationPlans full), Performance build:
	whole walls and roofs, no micro detail (what little there is is tagged Detail, Quality only).

	Plot<Style>: the yard or garden behind a closed house (TownKit Shell<Style>), the house's back at local -Z
	  and the plot's back wall at +Z: party walls between the houses' plots, a wash-house or a back wing, a
	  coal shed, beds and a fruit tree.

	Landmarks, each the stop's own:
	  CornExchange  a stone hall behind a portico of columns, its pediment to the street
	  Maltings      the malting floors, three storeys of small windows, and the kiln with its cowl
	  Windmill      a tower mill, its cap and sails (one sail gone), the gallery round it
	  Gasholder     the guide frame's columns and girder rings, the bell low in its tank
	  EngineShed    a long brick shed, three arched road doors, the smoke vent along its ridge
	  BottleKilns   two bottle kilns and the drying shed between them
	  Screens       the coal screens on iron legs, the conveyor climbing to them, coal below
	  Church        a west tower and spire, the nave and the lower chancel behind
	  Laundry       a long wash-house under a louvred vent, its chimney, the drying ground's posts
	  WinterGarden  a glass house on a brick plinth, the transept raised, palms inside
	  Mill          four storeys of windows, the stair tower and the engine house, the mill chimney
	  IronHall      a long half-round iron hall with brick ends and a porch

	Back land: Yard, Garden, Stables, Store, Ricks, Pens, Bins. None is entered: they are the place, and
	its cover.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Kit = require(Shared.Visual.Kit)
local TreeVariety = require(script.Parent.TreeVariety)

local rgb = Color3.fromRGB
local M = Enum.Material

export type Context = {
	parent: Model,
	base: BasePart,
	frame: CFrame,
	width: number,
	depth: number,
	palette: any,
	rng: Random,
	label: string?,
	variant: number?,
	plot: number?,
	lean: boolean?,
}

local C = {
	brick = rgb(122, 74, 58),
	brickDark = rgb(86, 52, 42),
	brickSoot = rgb(64, 44, 38),
	slate = rgb(56, 58, 64),
	stone = rgb(118, 114, 106),
	stoneLight = rgb(150, 142, 128),
	ashlar = rgb(164, 156, 138),
	timber = rgb(52, 40, 32),
	board = rgb(102, 80, 58),
	tar = rgb(34, 32, 30),
	iron = rgb(70, 72, 70),
	ironLight = rgb(104, 106, 102),
	rust = rgb(108, 64, 44),
	dark = rgb(18, 19, 21),
	soil = rgb(54, 44, 36),
	grass = rgb(62, 70, 46),
	cobble = rgb(84, 80, 74),
	coal = rgb(30, 29, 30),
	straw = rgb(150, 126, 76),
	glass = rgb(150, 168, 170),
	hedge = rgb(46, 60, 42),
}

-- The tree variants a back garden plants (Config/StationPlans order: Apple is species 10, Willow 9, Yew 8)
local FRUIT = { 37, 38, 39, 39, 38 } -- Apple young .. old
local SPECIES_FORMS = 4

local TownFull = {}
local Builders: { [string]: (Context) -> () } = {}

local function at(ctx: Context, x: number, y: number, z: number): CFrame
	return ctx.frame * CFrame.new(x, y, z)
end

local function part(
	ctx: Context,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	collide: boolean?,
	alpha: number?
): BasePart
	return Kit.block(ctx.parent, size, cf, color, {
		material = material or M.SmoothPlastic,
		collide = collide == true,
		transparency = alpha,
	})
end

local function detail(p: BasePart): BasePart
	p:AddTag("Detail")
	return p
end

-- A wedge `len` long, `height` high and `run` deep, descending toward local -Z turned by `facing` degrees.
local function slope(
	ctx: Context,
	len: number,
	height: number,
	run: number,
	x: number,
	y: number,
	z: number,
	facing: number,
	color: Color3,
	material: Enum.Material?,
	alpha: number?
)
	Kit.wedge(
		ctx.parent,
		Vector3.new(len, height, run),
		at(ctx, x, y + height / 2, z) * Kit.angles(0, facing, 0),
		color,
		{ material = material or M.Slate, collide = false, transparency = alpha }
	)
end

-- A pitched roof over a box `w` x `d` at height `y` centred on (x, z), ridge along X (or Z when `across`);
-- no overhang along the ridge, so two roofs end to end never share a face.
local function roof(
	ctx: Context,
	x: number,
	z: number,
	w: number,
	d: number,
	y: number,
	pitch: number,
	color: Color3,
	material: Enum.Material?,
	across: boolean?,
	alpha: number?
): number
	if across then
		local run = w / 2 + 0.5
		slope(ctx, d, run * pitch, run, x - run / 2, y, z, 90, color, material, alpha)
		slope(ctx, d, run * pitch, run, x + run / 2, y, z, 270, color, material, alpha)
		return run * pitch
	end
	local run = d / 2 + 0.5
	slope(ctx, w, run * pitch, run, x, y, z - run / 2, 0, color, material, alpha)
	slope(ctx, w, run * pitch, run, x, y, z + run / 2, 180, color, material, alpha)
	return run * pitch
end

-- A lean-to roof over a box `w` x `d`, high at +Z (against a wall), its eaves at -Z.
local function leanTo(
	ctx: Context,
	x: number,
	z: number,
	w: number,
	d: number,
	y: number,
	rise: number,
	color: Color3,
	material: Enum.Material?
)
	slope(ctx, w, rise, d + 0.6, x, y, z - 0.3, 0, color, material)
end

local function darkness(ctx: Context): (Color3, Enum.Material)
	local roll = ctx.rng:NextNumber()
	if roll < 0.4 then
		return C.board, M.WoodPlanks
	end
	return if roll < 0.85 then C.dark else rgb(8, 8, 8), M.Glass
end

-- A window or door on a face normal to Z at `z` (the opening stands out 0.3 from it, toward `out`)
local function opening(ctx: Context, w: number, h: number, x: number, y: number, z: number, out: number?)
	local color, material = darkness(ctx)
	part(ctx, Vector3.new(w, h, 0.3), at(ctx, x, y, z + 0.15 * (out or -1)), color, material)
end

-- The same on a face normal to X at `x`
local function sideOpening(ctx: Context, w: number, h: number, x: number, y: number, z: number, out: number)
	local color, material = darkness(ctx)
	part(ctx, Vector3.new(0.3, h, w), at(ctx, x + 0.15 * out, y, z), color, material)
end

-- A round thing narrowing from `d0` to `d1` over `h`, in `steps` drums that overlap a little (no shared face)
local function taper(
	ctx: Context,
	x: number,
	y0: number,
	z: number,
	h: number,
	d0: number,
	d1: number,
	steps: number,
	color: Color3,
	material: Enum.Material,
	collide: boolean?
)
	local each = h / steps
	for k = 0, steps - 1 do
		local dia = d0 + (d1 - d0) * k / math.max(1, steps - 1)
		Kit.post(
			ctx.parent,
			each + 0.12,
			dia,
			at(ctx, x, y0 + each * (k + 0.5), z),
			color,
			{ material = material, collide = collide == true }
		)
	end
end

-- A straight member from a to b (local points), `w` x `h` across
local function member(
	ctx: Context,
	a: Vector3,
	b: Vector3,
	w: number,
	h: number,
	color: Color3,
	material: Enum.Material
)
	local wa, wb = ctx.frame * a, ctx.frame * b
	return Kit.block(
		ctx.parent,
		Vector3.new(w, h, (wb - wa).Magnitude),
		Kit.between(wa, wb),
		color,
		{ material = material, collide = false }
	)
end

-- A wall around the footprint (inset `inset`), `h` high, a gate gap `gate` wide in the front (-Z) at `gx`
local function enclose(
	ctx: Context,
	w: number,
	d: number,
	h: number,
	thick: number,
	color: Color3,
	material: Enum.Material,
	gate: number,
	gx: number
)
	part(ctx, Vector3.new(w, h, thick), at(ctx, 0, h / 2, d / 2 - thick / 2), color, material, true)
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(thick, h + 0.2, d - thick * 2 - 0.04),
			at(ctx, s * (w / 2 - thick / 2), (h + 0.2) / 2, 0),
			color,
			material,
			true
		)
	end
	local left = (gx - gate / 2) - (-w / 2)
	local right = w / 2 - (gx + gate / 2)
	if left > 0.6 then
		part(
			ctx,
			Vector3.new(left, h, thick),
			at(ctx, -w / 2 + left / 2, h / 2, -d / 2 + thick / 2),
			color,
			material,
			true
		)
	end
	if right > 0.6 then
		part(
			ctx,
			Vector3.new(right, h, thick),
			at(ctx, w / 2 - right / 2, h / 2, -d / 2 + thick / 2),
			color,
			material,
			true
		)
	end
end

-- Plots ----------------------------------------------------------------------------------------------------

type PlotStyle = { unit: number, wall: Color3, material: Enum.Material, height: number, garden: number }
local PLOTS: { [string]: PlotStyle } = {
	Brick = { unit = 13, wall = C.brick, material = M.Brick, height = 6.5, garden = 0.35 },
	Shop = { unit = 14, wall = C.brickDark, material = M.Brick, height = 6.5, garden = 0.2 },
	Timber = { unit = 12, wall = C.stone, material = M.Slate, height = 6, garden = 0.45 },
	Cottage = { unit = 16, wall = C.stoneLight, material = M.Slate, height = 4, garden = 0.85 },
	Stone = { unit = 12, wall = C.stone, material = M.Slate, height = 5.5, garden = 0.4 },
	Works = { unit = 40, wall = C.brickDark, material = M.Brick, height = 8, garden = 0 },
	Villa = { unit = 40, wall = C.hedge, material = M.LeafyGrass, height = 6, garden = 1 },
	Pavilion = { unit = 40, wall = C.hedge, material = M.LeafyGrass, height = 4.5, garden = 1 },
	Hut = { unit = 40, wall = C.board, material = M.WoodPlanks, height = 3.6, garden = 0.7 },
}

--[[
	The plot behind a house: ctx covers the plot alone (its front, local -Z, against the house's back). Each
	house's share gets a yard or a garden: the party walls run back between them, the back wall closes them.
]]
local function plot(ctx: Context, styleName: string)
	local style = PLOTS[styleName] or PLOTS.Brick
	local rng = ctx.rng
	local w, d = ctx.width, ctx.depth
	local count = math.max(1, math.floor(w / style.unit + 0.5))
	local uw = w / count
	local h = style.height
	local thick = if style.material == M.LeafyGrass then 2 else 0.9
	-- the back wall and the two end walls, then a party wall between each pair of houses
	part(
		ctx,
		Vector3.new(w - 0.6, h, thick),
		at(ctx, 0, h / 2, d / 2 - 0.3 - thick / 2),
		style.wall,
		style.material,
		true
	)
	-- the end and party walls run forward to the house's back (2 in front of the plot), closing it off
	local zFront = -d / 2 + (if styleName == "Hut" then 1.4 else -1.9) -- a hut's pad reaches 1 into the plot
	local zBack = d / 2 - 0.32 - thick
	local run = zBack - zFront
	local mid = (zBack + zFront) / 2
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(thick, h + 0.15, run),
			at(ctx, s * (w / 2 - 0.3 - thick / 2), (h + 0.15) / 2, mid),
			style.wall,
			style.material,
			true
		)
	end
	for u = 1, count - 1 do
		local x = -w / 2 + uw * u
		local ph = h - 1.2 - rng:NextNumber() * 0.6
		part(ctx, Vector3.new(0.6, ph, run), at(ctx, x, ph / 2, mid), style.wall, style.material, true)
	end
	for u = 1, count do
		local x = -w / 2 + uw * (u - 0.5)
		local garden = rng:NextNumber() < style.garden
		local inner = uw - 1.6
		-- the ground: grass and a dug bed, or a yard's setts
		part(
			ctx,
			Vector3.new(inner, 0.2, d - 1.6 - thick),
			at(ctx, x, 0.1, -0.5 - thick / 2 + 0.3),
			if garden
				then Kit.jitter(C.grass, 0.08, rng:NextNumber())
				else Kit.jitter(C.cobble, 0.06, rng:NextNumber()),
			if garden then M.Grass else M.Cobblestone
		)
		local roll = rng:NextNumber()
		if styleName == "Works" then
			-- a works yard: a lean-to store against the back wall and a stack of timber
			local sw = math.min(inner - 2, 18)
			part(
				ctx,
				Vector3.new(sw, 7, 6),
				at(ctx, x - (inner - sw) / 2 + 0.2, 3.5, d / 2 - thick - 3.6),
				C.brickDark,
				M.Brick,
				true
			)
			leanTo(ctx, x - (inner - sw) / 2 + 0.2, d / 2 - thick - 3.6, sw + 0.6, 6, 7, 2, C.slate)
			detail(
				part(
					ctx,
					Vector3.new(6, 1.6, 2.4),
					at(ctx, x + inner / 4, 1.0, -d / 6),
					C.board,
					M.WoodPlanks
				)
			)
		elseif garden then
			if roll < 0.55 then
				local tree = FRUIT[rng:NextInteger(1, #FRUIT)]
				TreeVariety.build(
					ctx.parent,
					at(ctx, x + rng:NextNumber(-inner / 5, inner / 5), 0.2, rng:NextNumber(-d / 6, d / 6)),
					tree,
					rng
				)
			end
			-- a dug bed along one party wall
			part(
				ctx,
				Vector3.new(2.6, 0.5, d * 0.5),
				at(ctx, x - inner / 2 + 1.6, 0.35, d * 0.05),
				C.soil,
				M.Mud
			)
			if roll > 0.4 and styleName ~= "Hut" then
				-- a lean-to shed against the back wall
				part(
					ctx,
					Vector3.new(4.6, 6, 4),
					at(ctx, x + inner / 2 - 2.6, 3, d / 2 - thick - 2.5),
					C.board,
					M.WoodPlanks,
					true
				)
				leanTo(ctx, x + inner / 2 - 2.6, d / 2 - thick - 2.5, 5.2, 4, 6, 1.4, C.slate)
			end
		else
			-- a yard: the wash-house against the back wall, or a back wing off the house
			if roll < 0.6 then
				local ww = math.min(inner - 1.4, 6.5)
				part(
					ctx,
					Vector3.new(ww, 7.5, 5),
					at(ctx, x - inner / 2 + ww / 2 + 0.5, 3.75, d / 2 - thick - 3),
					style.wall,
					style.material,
					true
				)
				leanTo(ctx, x - inner / 2 + ww / 2 + 0.5, d / 2 - thick - 3, ww + 0.6, 5, 7.5, 1.6, C.slate)
				detail(
					part(
						ctx,
						Vector3.new(1.1, 3, 1.1),
						at(ctx, x - inner / 2 + 1.6, 9.6, d / 2 - thick - 1.6),
						C.brickDark,
						M.Brick
					)
				)
			else
				local ww = math.min(inner * 0.45, 6)
				local wd = math.min(d - thick - 2, 9)
				local hh = 8 + rng:NextNumber() * 4
				part(
					ctx,
					Vector3.new(ww, hh, wd),
					at(ctx, x + inner / 2 - ww / 2 - 0.4, hh / 2, -d / 2 - 1.9 + wd / 2),
					style.wall,
					style.material,
					true
				)
				roof(
					ctx,
					x + inner / 2 - ww / 2 - 0.4,
					-d / 2 - 1.9 + wd / 2,
					ww,
					wd,
					hh,
					0.7,
					C.slate,
					M.Slate,
					true
				)
			end
			-- the coal hole's bunker by the gate
			detail(
				part(
					ctx,
					Vector3.new(2.4, 2.2, 1.8),
					at(ctx, x + rng:NextNumber(-1, 1), 1.1, d / 2 - thick - 1.75),
					C.brickDark,
					M.Brick
				)
			)
		end
	end
end

-- Landmarks ------------------------------------------------------------------------------------------------

Builders.CornExchange = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local stone = Kit.jitter(C.ashlar, 0.04, rng:NextNumber())
	part(ctx, Vector3.new(W - 2, 1.6, D - 3), at(ctx, 0, 0.8, 0.5), C.stone, M.Slate, true)
	local bw, bd, bh = W - 6, D - 12, 22
	local bz = 4
	part(ctx, Vector3.new(bw, bh, bd), at(ctx, 0, 1.5 + bh / 2, bz), stone, M.Slate, true)
	roof(ctx, 0, bz, bw, bd, 1.5 + bh, 0.32, C.slate, M.Slate, true)
	-- the portico: six columns, the entablature and its pediment, the steps up to it
	local front = bz - bd / 2
	local pw = bw - 6
	for k = 0, 5 do
		local x = -pw / 2 + 2 + (pw - 4) * k / 5
		Kit.post(
			ctx.parent,
			16.4,
			2.1,
			at(ctx, x, 1.6 + 8.2, front - 4.2),
			stone,
			{ material = M.Slate, collide = true }
		)
	end
	part(ctx, Vector3.new(pw, 3, 7.4), at(ctx, 0, 1.5 + 16.4 + 1.5, front - 3.5), stone, M.Slate)
	roof(ctx, 0, front - 3.5, pw, 7.2, 1.5 + 16.4 + 3, 0.3, stone, M.Slate, true)
	-- the steps down from the podium's front (at front - 8), each lower one reaching further out
	for k = 1, 3 do
		local top = 1.6 - k * 0.4
		part(
			ctx,
			Vector3.new(pw - 2 + k * 0.8, top, 1.3 * k),
			at(ctx, 0, top / 2, front - 8 - 0.55 * k),
			C.stone,
			M.Slate,
			true
		)
	end
	-- the doors behind the columns, the tall windows down both sides
	for _, x in { -pw / 4, 0, pw / 4 } do
		opening(ctx, 4.4, 10, x, 1.5 + 5, front)
	end
	for _, s in { -1, 1 } do
		for k = 1, 4 do
			sideOpening(ctx, 4, 11, s * bw / 2, 1.5 + 11, bz - bd / 2 + bd * (k - 0.5) / 4, s)
		end
	end
	-- the lantern on the ridge that lit the trading floor
	local ridge = 1.5 + bh + (bw / 2 + 0.5) * 0.32
	part(ctx, Vector3.new(8, 5, 14), at(ctx, 0, ridge + 1.4, bz + 2), C.timber, M.Wood)
	roof(ctx, 0, bz + 2, 8, 14, ridge + 3.9, 0.5, C.slate, M.Slate, true)
end

Builders.Maltings = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local brick = Kit.jitter(C.brick, 0.05, rng:NextNumber())
	-- the malting floors behind, the kiln at the front end
	local fd = D - 18
	local fz = D / 2 - 1 - fd / 2
	local fh = 20
	part(ctx, Vector3.new(W - 4, fh, fd), at(ctx, 0, fh / 2, fz), brick, M.Brick, true)
	roof(ctx, 0, fz, W - 4, fd, fh, 0.5, C.slate, M.Slate, true)
	for _, s in { -1, 1 } do
		for row = 1, 3 do
			for k = 1, 5 do
				sideOpening(ctx, 1.8, 2, s * (W - 4) / 2, row * 6 - 1.4, fz - fd / 2 + fd * (k - 0.5) / 5, s)
			end
		end
	end
	local kw, kd, kh = W - 10, 13, 17
	local kz = fz - fd / 2 - kd / 2 + 0.4
	part(ctx, Vector3.new(kw, kh, kd), at(ctx, 0, kh / 2, kz), Kit.shade(brick, 0.9), M.Brick, true)
	-- the kiln's steep pyramid roof (two steep pitches) and the cowl that turned to the wind
	local rise = roof(ctx, 0, kz, kw, kd, kh, 1.3, C.slate, M.Slate)
	part(ctx, Vector3.new(3.4, 4, 3.4), at(ctx, 0, kh + rise + 1.4, kz), C.board, M.WoodPlanks)
	roof(ctx, 0, kz, 3.4, 3.4, kh + rise + 3.4, 1.1, C.slate, M.Slate)
	opening(ctx, 3.6, 7, rng:NextNumber(-3, 3), 3.5, kz - kd / 2)
	-- the loading door high in the gable end with its hoist
	opening(ctx, 3, 5, 0, fh - 6, fz + fd / 2, 1)
	detail(part(ctx, Vector3.new(0.7, 0.7, 3), at(ctx, 0, fh - 2.6, fz + fd / 2 + 1.5), C.timber, M.Wood))
end

Builders.Windmill = function(ctx)
	local rng = ctx.rng
	local tar = Kit.jitter(C.tar, 0.08, rng:NextNumber())
	local h = 34
	taper(ctx, 0, 0, 0, h, 22, 14, 7, tar, M.Concrete, true)
	-- the reefing gallery a third of the way up
	Kit.post(ctx.parent, 0.6, 24.5, at(ctx, 0, 12.3, 0), C.board, { material = M.WoodPlanks })
	-- the boat cap, its windshaft through the front, the stocks crossing on it
	part(ctx, Vector3.new(12, 3.4, 15), at(ctx, 0, h + 1.6, -0.6), C.board, M.WoodPlanks)
	roof(ctx, 0, -0.6, 12, 15, h + 3.3, 0.55, C.board, M.WoodPlanks, true)
	local hub = at(ctx, 0, h + 2.4, -9.6)
	Kit.cylinder(ctx.parent, 2.6, 2.2, hub * Kit.angles(0, 90, 0), C.iron, { material = M.Metal })
	local phase = rng:NextNumber(0, 90)
	local gone = rng:NextInteger(1, 4)
	for k = 1, 4 do
		local turn = hub * CFrame.new(0, 0, -0.9) * CFrame.Angles(0, 0, math.rad(phase + k * 90))
		local long = if k == gone then 7 else 19
		part(ctx, Vector3.new(0.7, long, 0.6), turn * CFrame.new(0, long / 2 + 0.8, 0), C.timber, M.Wood)
		if k ~= gone then
			-- the sail's frame, its bars standing off the stock
			part(ctx, Vector3.new(3.6, 15, 0.22), turn * CFrame.new(2.3, 11.5, 0.42), C.board, M.WoodPlanks)
		end
	end
	-- the fantail that kept the cap to the wind, behind
	detail(part(ctx, Vector3.new(0.4, 4, 0.4), at(ctx, 0, h + 4.4, 8.6), C.timber, M.Wood))
	detail(part(ctx, Vector3.new(4.2, 3.4, 0.2), at(ctx, 0, h + 6.6, 8.6), C.board, M.WoodPlanks))
	opening(ctx, 3, 6.4, 0, 3.2, -10.85)
	opening(ctx, 1.6, 2.4, 2.4, 20, -8.7)
end

Builders.Gasholder = function(ctx)
	local rng = ctx.rng
	local W = math.min(ctx.width, ctx.depth)
	local r = W / 2 - 2.6
	local tall = 38
	-- the tank's brick ring, the bell sunk low in it, the bell's crown
	Kit.post(
		ctx.parent,
		2.6,
		2 * r + 1.4,
		at(ctx, 0, 1.3, 0),
		C.brickDark,
		{ material = M.Brick, collide = true }
	)
	local bell = 9 + rng:NextNumber() * 8
	Kit.post(
		ctx.parent,
		bell,
		2 * r - 3.6,
		at(ctx, 0, bell / 2, 0),
		C.iron,
		{ material = M.Metal, collide = true }
	)
	Kit.post(ctx.parent, 1.2, 2 * r - 8, at(ctx, 0, bell + 0.5, 0), C.ironLight, { material = M.Metal })
	-- eight columns and two girder rings, the upper one a lattice
	local points: { Vector3 } = {}
	for k = 0, 7 do
		local a = math.rad(k * 45 + 22.5)
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		table.insert(points, p)
		Kit.post(
			ctx.parent,
			tall,
			1.3,
			at(ctx, p.X, tall / 2, p.Z),
			C.rust,
			{ material = M.Metal, collide = true }
		)
	end
	for _, y in { tall * 0.5, tall - 0.6 } do
		for k = 1, 8 do
			-- each girder runs between the columns' faces, its ends inside them
			local a, b = points[k], points[k % 8 + 1]
			local along = (b - a).Unit * 0.55
			member(
				ctx,
				a + along + Vector3.new(0, y, 0),
				b - along + Vector3.new(0, y, 0),
				0.5,
				if y > tall * 0.6 then 1.4 else 0.8,
				C.rust,
				M.Metal
			)
		end
	end
	-- the cross bracing between the columns: Quality only
	for k = 1, 8 do
		local a, b = points[k], points[k % 8 + 1]
		detail(
			member(
				ctx,
				a + Vector3.new(0, 2, 0),
				b + Vector3.new(0, tall * 0.5 - 1, 0),
				0.25,
				0.25,
				C.rust,
				M.Metal
			)
		)
	end
end

Builders.EngineShed = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local brick = Kit.jitter(C.brickSoot, 0.06, rng:NextNumber())
	local bw, bd, bh = W - 2, D - 3, 18
	part(ctx, Vector3.new(bw, bh, bd), at(ctx, 0, bh / 2, 0.5), brick, M.Brick, true)
	local rise = roof(ctx, 0, 0.5, bw, bd, bh, 0.42, C.slate, M.Slate)
	-- the smoke vent along the ridge, its own little roof
	part(ctx, Vector3.new(bw - 12, 3.4, 4.4), at(ctx, 0, bh + rise + 0.6, 0.5), C.timber, M.WoodPlanks)
	roof(ctx, 0, 0.5, bw - 12, 4.4, bh + rise + 2.3, 0.45, C.slate, M.Slate)
	local front = 0.5 - bd / 2
	for k = -1, 1 do
		local x = k * bw / 3
		opening(ctx, 9, 14, x, 7, front)
		part(ctx, Vector3.new(10.6, 1.2, 0.5), at(ctx, x, 14.6, front - 0.25), C.stoneLight, M.Slate)
	end
	for k = 1, 6 do
		opening(ctx, 2.6, 4, -bw / 2 + bw * (k - 0.5) / 6, 15.6, front, -1)
	end
	-- three smoke stacks along the vent
	for k = -1, 1 do
		part(
			ctx,
			Vector3.new(1.6, 4.6, 1.6),
			at(ctx, k * (bw / 3) + 4, bh + rise + 3.4, 0.5),
			C.iron,
			M.Metal
		)
	end
	-- the rails leading in: Quality only
	for k = -1, 1 do
		for _, s in { -1, 1 } do
			detail(
				part(
					ctx,
					Vector3.new(0.3, 0.3, 6),
					at(ctx, k * bw / 3 + s * 2.4, 0.15, front - 3),
					C.iron,
					M.Metal
				)
			)
		end
	end
end

local function bottle(ctx: Context, x: number, z: number, scale: number)
	local soot = Kit.jitter(C.brickSoot, 0.06, ctx.rng:NextNumber())
	taper(ctx, x, 0, z, 6 * scale, 15 * scale, 15.6 * scale, 2, soot, M.Brick, true)
	taper(ctx, x, 6 * scale, z, 18 * scale, 15.4 * scale, 5.6 * scale, 7, soot, M.Brick, true)
	Kit.post(ctx.parent, 5 * scale, 4.6 * scale, at(ctx, x, 26.4 * scale, z), soot, { material = M.Brick })
	Kit.post(ctx.parent, 0.8, 5.6 * scale, at(ctx, x, 29 * scale, z), C.brickDark, { material = M.Brick })
	opening(ctx, 3, 5.4, x, 2.7, z - 7.85 * scale)
end

Builders.BottleKilns = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	bottle(ctx, -W / 4, D / 6, 1)
	bottle(ctx, W / 4 - 1, -D / 6, 0.85 + rng:NextNumber() * 0.1)
	-- the drying shed between them, low and long
	part(ctx, Vector3.new(10, 8, 7), at(ctx, -2, 4, -D / 2 + 5), C.brick, M.Brick, true)
	roof(ctx, -2, -D / 2 + 5, 10, 7, 8, 0.6, C.slate, M.Slate)
	opening(ctx, 2.6, 5, -4, 2.5, -D / 2 + 1.5)
	-- spent saggars stacked by the door: Quality only
	for k = 0, 2 do
		detail(
			Kit.post(
				ctx.parent,
				1.4,
				2,
				at(ctx, 5 + k * 1.1, 0.7 + k * 0.05, -D / 2 + 3),
				C.stoneLight,
				{ material = M.Slate }
			)
		)
	end
end

Builders.Screens = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local bw, bd, bh = W - 8, D - 12, 14
	local y0 = 12
	local tin = Kit.jitter(C.ironLight, 0.06, rng:NextNumber())
	part(ctx, Vector3.new(bw, bh, bd), at(ctx, 0, y0 + bh / 2, 2), tin, M.Metal, true)
	roof(ctx, 0, 2, bw, bd, y0 + bh, 0.35, C.rust, M.Metal)
	for _, x in { -bw / 2 + 1.5, 0, bw / 2 - 1.5 } do
		for _, z in { 2 - bd / 2 + 1.5, 2 + bd / 2 - 1.5 } do
			Kit.post(
				ctx.parent,
				y0 + 0.2,
				1.4,
				at(ctx, x, y0 / 2, z),
				C.iron,
				{ material = M.Metal, collide = true }
			)
		end
	end
	-- the chutes below, the coal under them, the conveyor climbing up from the front
	for _, x in { -bw / 4, bw / 4 } do
		Kit.wedge(
			ctx.parent,
			Vector3.new(4, 4, 5),
			at(ctx, x, y0 - 2.1, 2) * Kit.angles(180, 0, 0),
			C.iron,
			{ material = M.Metal }
		)
		taper(ctx, x, 0, 2, 3.4, 9, 2.6, 4, C.coal, M.Slate)
	end
	local foot = Vector3.new(bw / 2 - 2, 0.6, -D / 2 + 1.6)
	local head = Vector3.new(bw / 2 - 8, y0 + 4, 2 - bd / 2 + 0.6)
	member(ctx, foot, head, 3.4, 2.2, C.rust, M.Metal)
	for _, x in { -bw / 3, 0, bw / 3 } do
		opening(ctx, 3, 2, x, y0 + bh - 3.4, 2 - bd / 2)
	end
	for _, s in { -1, 1 } do
		detail(part(ctx, Vector3.new(0.3, 0.3, D - 2), at(ctx, s * 2.2, 0.15, 0), C.iron, M.Metal))
	end
end

Builders.Church = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local stone = Kit.jitter(C.stone, 0.05, rng:NextNumber())
	local front = -D / 2 + 1
	-- the west tower, its belfry openings and the spire
	local tw, th = 11, 30
	local tz = front + tw / 2
	part(ctx, Vector3.new(tw, th, tw), at(ctx, 0, th / 2, tz), Kit.shade(stone, 0.95), M.Slate, true)
	part(ctx, Vector3.new(tw + 0.8, 1.4, tw + 0.8), at(ctx, 0, th + 0.5, tz), stone, M.Slate)
	taper(ctx, 0, th + 1.1, tz, 30, 9, 0.7, 12, C.slate, M.Slate)
	opening(ctx, 4.4, 10, 0, 9, front, -1)
	for _, s in { -1, 1 } do
		sideOpening(ctx, 2.4, 5, s * tw / 2, th - 5, tz, s)
	end
	opening(ctx, 2.4, 5, 0, th - 5, front, -1)
	-- the nave and its steep roof, the lower chancel behind
	local nw, nh = math.min(W - 16, 17), 16
	local nd = D - tw - 15
	local nz = front + tw + nd / 2 - 0.4
	part(ctx, Vector3.new(nw, nh, nd), at(ctx, 0, nh / 2, nz), stone, M.Slate, true)
	roof(ctx, 0, nz, nw, nd, nh, 1.0, C.slate, M.Slate, true)
	for _, s in { -1, 1 } do
		for k = 1, 4 do
			sideOpening(ctx, 2.6, 8.6, s * nw / 2, 7.4, nz - nd / 2 + nd * (k - 0.5) / 4, s)
			-- the buttresses between the windows: Quality only
			if k < 4 then
				detail(
					part(
						ctx,
						Vector3.new(1.4, 9, 1.6),
						at(ctx, s * (nw / 2 + 0.7), 4.5, nz - nd / 2 + nd * k / 4),
						stone,
						M.Slate
					)
				)
			end
		end
	end
	local cw, ch, cd = nw - 4, 12, 13
	local cz = nz + nd / 2 + cd / 2 - 0.4
	part(ctx, Vector3.new(cw, ch, cd), at(ctx, 0, ch / 2, cz), Kit.shade(stone, 1.04), M.Slate, true)
	roof(ctx, 0, cz, cw, cd, ch, 0.95, C.slate, M.Slate, true)
	opening(ctx, 4, 7.6, 0, 6.4, cz + cd / 2, 1)
	-- the south porch
	part(ctx, Vector3.new(6, 8, 6), at(ctx, -nw / 2 - 3, 4, nz - nd / 4), stone, M.Slate, true)
	roof(ctx, -nw / 2 - 3, nz - nd / 4, 6, 6, 8, 0.9, C.slate, M.Slate)
end

Builders.Laundry = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local brick = Kit.jitter(C.brick, 0.05, rng:NextNumber())
	local bw, bd, bh = W - 14, D - 10, 15
	local bx = -6
	part(ctx, Vector3.new(bw, bh, bd), at(ctx, bx, bh / 2, -1), brick, M.Brick, true)
	local rise = roof(ctx, bx, -1, bw, bd, bh, 0.5, C.slate, M.Slate)
	part(ctx, Vector3.new(bw - 10, 3.6, 5), at(ctx, bx, bh + rise + 0.4, -1), C.board, M.WoodPlanks)
	roof(ctx, bx, -1, bw - 10, 5, bh + rise + 2.2, 0.5, C.slate, M.Slate)
	for k = 1, 7 do
		opening(ctx, 2.6, 5.4, bx - bw / 2 + bw * (k - 0.5) / 7, 7.4, -1 - bd / 2)
	end
	-- the boiler house and its chimney at the east end
	part(ctx, Vector3.new(9, 10, 10), at(ctx, bx + bw / 2 + 4.3, 5, 2), Kit.shade(brick, 0.85), M.Brick, true)
	roof(ctx, bx + bw / 2 + 4.3, 2, 9, 10, 10, 0.5, C.slate, M.Slate, true)
	taper(ctx, W / 2 - 4, 0, D / 2 - 5, 44, 5, 3.4, 5, C.brickDark, M.Brick, true)
	-- the drying ground's posts along the front: Quality only lines, the posts stay
	for k = 0, 3 do
		Kit.post(
			ctx.parent,
			7,
			0.4,
			at(ctx, bx - bw / 2 + 4 + k * (bw - 8) / 3, 3.5, -D / 2 + 1),
			C.timber,
			{ material = M.Wood }
		)
	end
	detail(
		part(ctx, Vector3.new(bw - 8, 0.06, 0.06), at(ctx, bx, 6.6, -D / 2 + 1), rgb(160, 156, 146), M.Fabric)
	)
end

Builders.WinterGarden = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local bw, bd = W - 4, D - 6
	local glass = C.glass
	part(ctx, Vector3.new(bw, 2.4, bd), at(ctx, 0, 1.2, 0), C.brick, M.Brick, true)
	-- the glass walls (a few panes out), the roof, the raised transept over the middle
	local wh = 11
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(bw - 0.6, wh, 0.4),
			at(ctx, 0, 2.4 + wh / 2 - 0.05, s * (bd / 2 - 0.5)),
			glass,
			M.Glass,
			true,
			0.55
		)
		part(
			ctx,
			Vector3.new(0.4, wh, bd - 1.42),
			at(ctx, s * (bw / 2 - 0.5), 2.4 + wh / 2 - 0.05, 0),
			glass,
			M.Glass,
			true,
			0.55
		)
	end
	roof(ctx, -bw / 4 - 2, 0, bw / 2 - 5, bd - 0.6, 2.35 + wh, 0.55, glass, M.Glass, nil, 0.5)
	roof(ctx, bw / 4 + 2, 0, bw / 2 - 5, bd - 0.6, 2.35 + wh, 0.55, glass, M.Glass, nil, 0.5)
	local tw = 9
	part(ctx, Vector3.new(tw, 6, bd + 1.2), at(ctx, 0, 2.4 + wh + 2.6, 0), glass, M.Glass, false, 0.55)
	roof(ctx, 0, 0, tw, bd + 1.2, 2.4 + wh + 5.6, 0.9, glass, M.Glass, true, 0.5)
	-- the iron ribs every few feet: Quality only
	for k = 1, 9 do
		detail(
			part(
				ctx,
				Vector3.new(0.3, wh + 0.4, 0.6),
				at(ctx, -bw / 2 + bw * k / 10, 2.4 + wh / 2, -bd / 2 + 0.2),
				C.iron,
				M.Metal
			)
		)
	end
	-- palms and a willow grown up into the glass
	for k = 1, 3 do
		TreeVariety.build(
			ctx.parent,
			at(ctx, -bw / 3 + (k - 1) * bw / 3 + rng:NextNumber(-2, 2), 2.4, rng:NextNumber(-3, 3)),
			(rng:NextInteger(8, 9) - 1) * SPECIES_FORMS + rng:NextInteger(1, 2),
			rng
		)
	end
	opening(ctx, 4, 8, 0, 6.4, -bd / 2 - 0.5, -1)
end

Builders.Mill = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local brick = Kit.jitter(C.brick, 0.05, rng:NextNumber())
	local storeys = 4
	local bw, bd = W - 14, D - 6
	local bh = storeys * 9 + 1
	local bx = -5
	part(ctx, Vector3.new(bw, bh, bd), at(ctx, bx, bh / 2, 0), brick, M.Brick, true)
	roof(ctx, bx, 0, bw, bd, bh, 0.4, C.slate, M.Slate)
	local n = math.floor(bw / 6.5)
	for s = 1, storeys do
		for k = 1, n do
			opening(ctx, 2.8, 4.6, bx - bw / 2 + bw * (k - 0.5) / n, (s - 1) * 9 + 5.6, -bd / 2)
		end
	end
	-- the stair tower at the west end, a storey higher, and the engine house at the east
	part(
		ctx,
		Vector3.new(7, bh + 8, 7),
		at(ctx, bx - bw / 2 + 3.4, (bh + 8) / 2, -bd / 2 + 2),
		Kit.shade(brick, 0.92),
		M.Brick,
		true
	)
	roof(ctx, bx - bw / 2 + 3.4, -bd / 2 + 2, 7, 7, bh + 8, 0.8, C.slate, M.Slate, true)
	part(
		ctx,
		Vector3.new(10, 18, 12),
		at(ctx, bx + bw / 2 + 4.8, 9, 1),
		Kit.shade(brick, 0.86),
		M.Brick,
		true
	)
	roof(ctx, bx + bw / 2 + 4.8, 1, 10, 12, 18, 0.6, C.slate, M.Slate, true)
	opening(ctx, 2.6, 8, bx + bw / 2 + 4.8, 8, 1 - 6, -1)
	-- the mill chimney, free standing behind the engine house
	taper(ctx, W / 2 - 3.4, 0, D / 2 - 4, 64, 6, 4.2, 6, C.brickDark, M.Brick, true)
	Kit.post(ctx.parent, 1.4, 5.2, at(ctx, W / 2 - 3.4, 64.5, D / 2 - 4), C.brickSoot, { material = M.Brick })
end

Builders.IronHall = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local tin = Kit.jitter(C.iron, 0.08, rng:NextNumber())
	local len, dia = W - 4, D - 3
	Kit.cylinder(ctx.parent, len, dia, at(ctx, 0, 0, 0), tin, { material = M.Metal, collide = true })
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(0.6, dia / 2 - 1.4, dia - 5),
			at(ctx, s * (len / 2 - 0.5), (dia / 2 - 1.4) / 2, 0),
			C.brick,
			M.Brick,
			true
		)
		sideOpening(ctx, 3, 6.4, s * (len / 2 - 0.2), 3.2, 0, s)
	end
	-- the porch on the long side and its little roof
	part(ctx, Vector3.new(6, 7.4, 3.4), at(ctx, -len / 6, 3.7, -dia / 2 + 0.8), C.board, M.WoodPlanks, true)
	roof(ctx, -len / 6, -dia / 2 + 0.8, 6, 3.4, 7.4, 0.7, tin, M.Metal, true)
	for k = 1, 3 do
		opening(ctx, 2.4, 2.4, -len / 2 + len * k / 4 + 3, 6.6, -dia / 2 + 3.1)
	end
end

-- The lock-ups along the viaduct's face: a row of lean-to brick sheds, their backs against the piers (+Z),
-- each with its doors to the lane, one burnt out now and then
Builders.ArchSheds = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width, ctx.depth
	local n = math.max(2, math.floor(W / 13))
	local uw = W / n
	local front = -D / 2 + 1.4
	local back = D / 2 - 0.8
	local sd = back - front
	for u = 1, n do
		local x = -W / 2 + uw * (u - 0.5)
		local bw = uw - 0.4
		local h = 9 + rng:NextNumber() * 2
		local brick =
			Kit.jitter(if rng:NextNumber() < 0.6 then C.brick else C.brickSoot, 0.06, rng:NextNumber())
		if rng:NextNumber() < 0.12 then
			-- burnt out: the walls broken down, no roof
			part(ctx, Vector3.new(bw, h * 0.6, sd), at(ctx, x, h * 0.3, front + sd / 2), brick, M.Brick, true)
		else
			part(ctx, Vector3.new(bw, h, sd), at(ctx, x, h / 2, front + sd / 2), brick, M.Brick, true)
			leanTo(ctx, x, front + sd / 2, bw + 0.2, sd, h, 2.6, C.slate, M.Slate)
			opening(ctx, math.min(6, bw - 3), 6.4, x - bw / 6, 3.2, front)
			opening(ctx, 2.2, 2.6, x + bw / 3, 6, front)
		end
	end
end

-- Back land -------------------------------------------------------------------------------------------------

Builders.Yard = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	local wall = Kit.jitter(C.brickDark, 0.06, rng:NextNumber())
	enclose(ctx, W, D, 6.6, 0.9, wall, M.Brick, 7, rng:NextNumber(-W / 5, W / 5))
	part(
		ctx,
		Vector3.new(W - 2, 0.2, D - 2.8),
		at(ctx, 0, 0.1, -0.4),
		Kit.jitter(C.cobble, 0.06, rng:NextNumber()),
		M.Cobblestone
	)
	-- the cart shed open to the yard along the back wall, on its posts
	local sw = W - 4
	local sz = D / 2 - 4.8
	local sh = 8
	part(ctx, Vector3.new(sw, sh, 0.8), at(ctx, 0, sh / 2, D / 2 - 1.4), wall, M.Brick, true)
	for k = 0, 3 do
		Kit.post(
			ctx.parent,
			sh - 1.6,
			0.7,
			at(ctx, -sw / 2 + 0.6 + (sw - 1.2) * k / 3, (sh - 1.6) / 2, sz - 3),
			C.timber,
			{ material = M.Wood }
		)
	end
	slope(ctx, sw + 0.4, 1.8, 7.6, 0, sh - 1.6, sz - 0.1, 0, C.slate, M.Slate)
	-- a cart left in it, its shafts down, and timber stacked against the side wall
	part(
		ctx,
		Vector3.new(5, 1.6, 3.4),
		at(ctx, rng:NextNumber(-sw / 4, sw / 4), 2.2, sz),
		C.board,
		M.WoodPlanks,
		true
	)
	for _, s in { -1, 1 } do
		detail(
			Kit.cylinder(
				ctx.parent,
				0.4,
				3.6,
				at(ctx, s * 1.4, 1.8, sz - 1.9),
				C.timber,
				{ material = M.Wood }
			)
		)
	end
	part(ctx, Vector3.new(2.6, 2.4, D * 0.4), at(ctx, -W / 2 + 2.6, 1.2, -D / 8), C.board, M.WoodPlanks, true)
end

Builders.Garden = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	local stone = Kit.jitter(C.stoneLight, 0.06, rng:NextNumber())
	enclose(ctx, W, D, 3.6, 1.1, stone, M.Slate, 3.4, rng:NextNumber(-W / 4, W / 4))
	part(
		ctx,
		Vector3.new(W - 2.4, 0.2, D - 2.4),
		at(ctx, 0, 0.1, 0),
		Kit.jitter(C.grass, 0.08, rng:NextNumber()),
		M.Grass
	)
	-- beds either side of the path, fruit trees along the back, a glasshouse leaning on the wall
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(W / 2 - 4, 0.5, D / 2 - 3),
			at(ctx, s * (W / 4 + 0.5), 0.35, -D / 8),
			C.soil,
			M.Mud
		)
	end
	for k = 1, math.max(1, math.floor(W / 14)) do
		TreeVariety.build(
			ctx.parent,
			at(
				ctx,
				-W / 2 + W * (k - 0.5) / math.max(1, math.floor(W / 14)) + rng:NextNumber(-1.5, 1.5),
				0.2,
				D / 4 + rng:NextNumber(-1, 1)
			),
			FRUIT[rng:NextInteger(1, #FRUIT)],
			rng
		)
	end
	if rng:NextNumber() < 0.6 then
		part(ctx, Vector3.new(9, 1.6, 4), at(ctx, W / 2 - 6.3, 0.8, D / 2 - 3.5), C.brick, M.Brick, true)
		slope(ctx, 9, 4.4, 4, W / 2 - 6.3, 1.6, D / 2 - 3.5, 0, C.glass, M.Glass, 0.55)
	end
end

Builders.Stables = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	local brick = Kit.jitter(C.brick, 0.06, rng:NextNumber())
	local rd = math.min(11, D * 0.45)
	local rz = D / 2 - rd / 2
	local rh = 9
	part(ctx, Vector3.new(W - 1, rh, rd), at(ctx, 0, rh / 2, rz), brick, M.Brick, true)
	local rise = roof(ctx, 0, rz, W - 1, rd, rh, 0.7, C.slate, M.Slate)
	-- the half doors along the front, the hay loft's door over the middle
	local n = math.max(2, math.floor(W / 7))
	for k = 1, n do
		opening(ctx, 2.6, 6, -W / 2 + W * (k - 0.5) / n, 3, rz - rd / 2)
	end
	opening(ctx, 2.6, 3, 0, rh + rise * 0.3, rz - rd / 2 - 0.1)
	-- the yard in front: a wall, the gate, a trough
	local yd = D - rd
	local side = W / 2 - 0.5 - 2.2
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(side, 4.6, 0.9),
			at(ctx, s * (2.2 + side / 2), 2.3, -D / 2 + 0.45),
			brick,
			M.Brick,
			true
		)
	end
	for _, s in { -1, 1 } do
		part(
			ctx,
			Vector3.new(0.9, 4.8, yd - 1.4),
			at(ctx, s * (W / 2 - 0.95), 2.4, -D / 2 + 0.9 + (yd - 1.4) / 2),
			brick,
			M.Brick,
			true
		)
	end
	detail(part(ctx, Vector3.new(4.4, 1.6, 1.6), at(ctx, W / 4, 0.8, rz - rd / 2 - 2.4), C.stone, M.Slate))
end

Builders.Store = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 2.4, ctx.depth - 2.4
	local brick = Kit.jitter(if rng:NextNumber() < 0.5 then C.brick else C.brickDark, 0.06, rng:NextNumber())
	local storeys = rng:NextInteger(2, 3)
	local h = storeys * 8 + 2
	part(ctx, Vector3.new(W, h, D), at(ctx, 0, h / 2, 0), brick, M.Brick, true)
	roof(ctx, 0, 0, W, D, h, 0.5, C.slate, M.Slate, rng:NextNumber() < 0.5)
	-- the loading doors one over another, the hoist's beam over them
	for s = 1, storeys do
		opening(ctx, 3.4, 5.4, 0, (s - 1) * 8 + 3.4, -D / 2)
	end
	for k = 1, 2 do
		for s = 2, storeys do
			opening(ctx, 2, 2.6, (k == 1 and -1 or 1) * W / 3, (s - 1) * 8 + 4.4, -D / 2)
		end
	end
	detail(part(ctx, Vector3.new(0.8, 0.8, 3.4), at(ctx, 0, h - 1.2, -D / 2 - 1.7), C.timber, M.Wood))
end

Builders.Ricks = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	-- a post and rail fence round the rick yard
	for _, z in { -D / 2, D / 2 } do
		for _, y in { 1.2, 2.6 } do
			part(ctx, Vector3.new(W, 0.3, 0.24), at(ctx, 0, y, z), C.board, M.Wood, true)
		end
	end
	for _, x in { -W / 2, W / 2 } do
		for _, y in { 1.2, 2.6 } do
			part(ctx, Vector3.new(0.24, 0.3, D - 0.6), at(ctx, x, y + 0.02, 0), C.board, M.Wood, true)
		end
	end
	for _, x in { -W / 2, W / 2 } do
		for _, z in { -D / 2, D / 2 } do
			part(ctx, Vector3.new(0.5, 3.4, 0.5), at(ctx, x, 1.7, z), C.timber, M.Wood, true)
		end
	end
	-- the ricks: thatched round stacks on their staddle stones
	local n = if W * D > 900 then 3 else 2
	for k = 1, n do
		local x = -W / 2 + W * (k - 0.5) / n + rng:NextNumber(-0.5, 0.5)
		local z = rng:NextNumber(-D / 6, D / 6)
		local dia = math.min(8 + rng:NextNumber() * 2.4, W / n - 2.2, D - 4)
		part(ctx, Vector3.new(dia - 1, 1.2, dia - 1), at(ctx, x, 0.6, z), C.stone, M.Slate)
		taper(
			ctx,
			x,
			1.1,
			z,
			6.5,
			dia,
			dia + 0.6,
			2,
			Kit.jitter(C.straw, 0.06, rng:NextNumber()),
			M.Fabric,
			true
		)
		taper(
			ctx,
			x,
			7.5,
			z,
			4.6,
			dia + 0.3,
			1.2,
			5,
			Kit.jitter(rgb(110, 92, 62), 0.06, rng:NextNumber()),
			M.Fabric
		)
	end
end

Builders.Pens = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	local wood = Kit.jitter(C.board, 0.06, rng:NextNumber())
	local n = math.max(2, math.floor(W / 10))
	for k = 0, n do
		local x = -W / 2 + W * k / n
		part(ctx, Vector3.new(0.24, 0.3, D), at(ctx, x, 2.4, 0), wood, M.Wood, true)
		part(ctx, Vector3.new(0.24, 0.3, D), at(ctx, x, 1.1, 0), wood, M.Wood, true)
		for _, z in { -D / 2, 0, D / 2 } do
			part(ctx, Vector3.new(0.5, 3.2, 0.5), at(ctx, x, 1.6, z), C.timber, M.Wood, true)
		end
	end
	for _, z in { -D / 2, D / 2 } do
		for _, y in { 1.15, 2.45 } do
			part(
				ctx,
				Vector3.new(W, 0.3, 0.24),
				at(ctx, 0, y, z + (if z < 0 then 0.37 else -0.37)),
				wood,
				M.Wood,
				true
			)
		end
	end
	part(
		ctx,
		Vector3.new(W - 1, 0.16, D - 1),
		at(ctx, 0, 0.08, 0),
		Kit.jitter(C.soil, 0.06, rng:NextNumber()),
		M.Mud
	)
end

Builders.Bins = function(ctx)
	local rng = ctx.rng
	local W, D = ctx.width - 1.2, ctx.depth - 1.2
	local stone = Kit.jitter(C.stone, 0.06, rng:NextNumber())
	local h = 5.4
	part(ctx, Vector3.new(W, h, 1.2), at(ctx, 0, h / 2, D / 2 - 0.6), stone, M.Slate, true)
	local n = math.max(2, math.floor(W / 9))
	for k = 0, n do
		local x = -W / 2 + 0.6 + (W - 1.2) * k / n
		local dh = h - 0.6
		part(ctx, Vector3.new(1.2, dh, D - 1.4), at(ctx, x, dh / 2, -0.7), stone, M.Slate, true)
	end
	-- the coal or ash heaped in each bay
	for k = 1, n do
		local x = -W / 2 + 0.6 + (W - 1.2) * (k - 0.5) / n
		if rng:NextNumber() < 0.8 then
			taper(
				ctx,
				x,
				0,
				D / 8,
				2.4 + rng:NextNumber() * 1.6,
				W / n - 2.6,
				1.6,
				4,
				if rng:NextNumber() < 0.7 then C.coal else rgb(78, 76, 74),
				M.Slate
			)
		end
	end
end

function TownFull.has(kind: string): boolean
	return Builders[kind] ~= nil
end

function TownFull.build(kind: string, ctx: Context)
	local builder = Builders[kind]
	if builder then
		builder(ctx)
	end
end

-- The plot behind a closed house of `styleName`, ctx covering the plot alone
function TownFull.plot(styleName: string, ctx: Context)
	plot(ctx, styleName)
end

return TownFull

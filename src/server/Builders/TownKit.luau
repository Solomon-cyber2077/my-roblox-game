--!strict
--[[
	The town plan's buildings and signature pieces (Tuning.StationRemake.Parts Plan, Config/StationPlans),
	Performance build: whole walls and roofs, no micro detail, every one varied by its own rng.

	Shell<Style>: the closed buildings lining a street, split into houses along its front (local -Z):
	  Brick     two- and three-storey terraces, slate roofs, a chimney on every party wall
	  Shop      the same with a boarded shop front below (no name board: the street tells it)
	  Timber    jettied timber-framed houses, the upper floors stepping out over the street
	  Cottage   low limewashed or stone cottages behind front walls, thatch or slate
	  Stone     grey gritstone miners' rows, stone-slab roofs
	  Works     a brick shed under a north-light sawtooth roof, big doors
	  Villa     a detached stucco villa: hipped roof, bay window, porch
	  Pavilion  a long single-storey hospital ward with a veranda on the sunny side
	  Hut       a corrugated iron hut, half a cylinder, end on to its lane
	A house may stand roofless, burnt out. Doors and windows are boarded or dark: none is entered.

	Pieces: MarketCross, Churchyard, TitheBarn, Pond, Paddock, Staithes, Turntable, Viaduct, EngineHouse,
	SpoilHeap, Playground, Allotments, WalledGarden. Props: TelegraphPole, ViaductArch, Tree.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Kit = require(Shared.Visual.Kit)
local StationDressing = require(script.Parent.StationDressing)
local TreeVariety = require(script.Parent.TreeVariety)
local TownFull = require(script.Parent.TownFull)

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
	slate = rgb(56, 58, 64),
	stone = rgb(118, 114, 106),
	stoneLight = rgb(150, 142, 128),
	limewash = rgb(192, 186, 172),
	plaster = rgb(184, 172, 148),
	stucco = rgb(186, 180, 166),
	timber = rgb(52, 40, 32),
	thatch = rgb(108, 90, 60),
	tile = rgb(118, 62, 48),
	iron = rgb(92, 94, 90),
	board = rgb(102, 80, 58),
	dark = rgb(18, 19, 21),
	soil = rgb(54, 44, 36),
	coal = rgb(30, 29, 30),
	shale = rgb(52, 50, 52),
	water = rgb(34, 44, 42),
	reed = rgb(112, 104, 70),
	glass = rgb(150, 168, 170),
}

local TownKit = {}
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

-- A wedge `len` long, `height` high and `run` deep, descending toward local -Z turned by `facing` degrees
-- (0: -Z, 180: +Z, 90: -X, 270: +X), its foot's middle at (x, y, z).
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
	material: Enum.Material?
)
	Kit.wedge(
		ctx.parent,
		Vector3.new(len, height, run),
		at(ctx, x, y + height / 2, z) * Kit.angles(0, facing, 0),
		color,
		{ material = material or M.Slate, collide = false }
	)
end

-- A pitched roof over a box `w` x `d` at height `y`, centred on (x, z); `across` puts the ridge along Z.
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
	across: boolean?
)
	if across then
		local run = w / 2
		slope(ctx, d + 0.8, run * pitch, run, x - run / 2, y, z, 90, color, material)
		slope(ctx, d + 0.8, run * pitch, run, x + run / 2, y, z, 270, color, material)
	else
		local run = d / 2 + 0.5
		slope(ctx, w, run * pitch, run, x, y, z - run / 2, 0, color, material)
		slope(ctx, w, run * pitch, run, x, y, z + run / 2, 180, color, material)
	end
end

local function opening(ctx: Context, w: number, h: number, x: number, y: number, z: number)
	-- boarded, or dark glass, or gone to black
	local roll = ctx.rng:NextNumber()
	local color = if roll < 0.4 then C.board elseif roll < 0.85 then C.dark else rgb(8, 8, 8)
	part(ctx, Vector3.new(w, h, 0.3), at(ctx, x, y, z), color, if roll < 0.4 then M.WoodPlanks else M.Glass)
end

-- The windows and door on a house front at z (its face), the house `w` wide and `storeys` high.
local function facade(ctx: Context, x: number, w: number, storeys: number, z: number, shop: boolean?)
	local n = math.max(1, math.floor(w / 5.5))
	for s = 1, storeys do
		local y = (s - 1) * 9 + 5
		if s == 1 and shop then
			opening(ctx, w - 5, 5, x - 1.4, 4.2, z)
			part(ctx, Vector3.new(2.6, 6.6, 0.3), at(ctx, x + w / 2 - 2, 3.3, z), C.timber, M.WoodPlanks)
		elseif s == 1 then
			part(ctx, Vector3.new(2.8, 6.6, 0.3), at(ctx, x - w / 2 + 2.6, 3.3, z), C.timber, M.WoodPlanks)
			if w > 8 then
				opening(ctx, 2.6, 3.4, x + w / 4, y, z)
			end
		else
			for k = 1, n do
				opening(ctx, 2.4, 3.6, x - w / 2 + w * (k - 0.5) / n, y, z)
			end
		end
	end
end

type Style = {
	storeys: { number },
	wall: { Color3 },
	material: Enum.Material,
	roof: { Color3 },
	roofMaterial: Enum.Material,
	pitch: { number },
	unit: number, -- a house's width along the street
	setback: number, -- front garden
	ruin: number,
}

local STYLES: { [string]: Style } = {
	Brick = {
		storeys = { 2, 2, 3 },
		wall = { C.brick, C.brickDark, rgb(132, 86, 66) },
		material = M.Brick,
		roof = { C.slate },
		roofMaterial = M.Slate,
		pitch = { 0.55, 0.7 },
		unit = 13,
		setback = 0.8,
		ruin = 0.1,
	},
	Shop = {
		storeys = { 2, 3 },
		wall = { C.brick, C.plaster, rgb(160, 146, 124) },
		material = M.Brick,
		roof = { C.slate },
		roofMaterial = M.Slate,
		pitch = { 0.5, 0.75 },
		unit = 14,
		setback = 0.6,
		ruin = 0.08,
	},
	Timber = {
		storeys = { 2, 3, 3 },
		wall = { C.plaster, rgb(176, 160, 128), rgb(196, 186, 160) },
		material = M.Plaster,
		roof = { C.slate, C.tile },
		roofMaterial = M.Slate,
		pitch = { 0.9, 1.15 },
		unit = 12,
		setback = 1.6,
		ruin = 0.08,
	},
	Cottage = {
		storeys = { 1, 1, 2 },
		wall = { C.limewash, C.stoneLight, rgb(178, 170, 150) },
		material = M.Plaster,
		roof = { C.thatch, C.slate },
		roofMaterial = M.Fabric,
		pitch = { 1.0, 1.25 },
		unit = 16,
		setback = 4,
		ruin = 0.12,
	},
	Stone = {
		storeys = { 2 },
		wall = { C.stone, rgb(106, 102, 96), rgb(128, 122, 112) },
		material = M.Slate,
		roof = { rgb(78, 76, 72) },
		roofMaterial = M.Slate,
		pitch = { 0.5, 0.62 },
		unit = 12,
		setback = 0.8,
		ruin = 0.1,
	},
}

-- A row of houses in `style` along the footprint's front.
local function houses(ctx: Context, styleName: string)
	local style = STYLES[styleName]
	local rng = ctx.rng
	local w, d = ctx.width, ctx.depth
	local count = math.max(1, math.floor(w / style.unit + 0.5))
	local uw = w / count
	local front = -d / 2 + style.setback
	local bd = d - style.setback - 2
	local zc = front + bd / 2
	local wall = style.wall[rng:NextInteger(1, #style.wall)]
	for u = 1, count do
		local x = -w / 2 + uw * (u - 0.5)
		local storeys = style.storeys[rng:NextInteger(1, #style.storeys)]
		local h = storeys * 9 + 1
		local color = Kit.jitter(
			if rng:NextNumber() < 0.25 then style.wall[rng:NextInteger(1, #style.wall)] else wall,
			0.05,
			rng:NextNumber()
		)
		local bw = uw - 0.3
		local ruined = u > 1 and rng:NextNumber() < style.ruin
		if styleName == "Timber" then
			-- the ground floor in stone, the upper floors jettied out over the street, two dark studs
			part(ctx, Vector3.new(bw, 9, bd), at(ctx, x, 4.5, zc), C.stoneLight, M.Slate, true)
			local up = h - 9
			part(
				ctx,
				Vector3.new(bw, up, bd + 1.4),
				at(ctx, x, 9 + up / 2, zc - 0.7),
				color,
				style.material,
				true
			)
			for _, sx in { -bw / 3, bw / 3 } do
				part(
					ctx,
					Vector3.new(0.6, up, 0.2),
					at(ctx, x + sx, 9 + up / 2, front - 1.5),
					C.timber,
					M.Wood
				)
			end
			part(ctx, Vector3.new(bw - 0.4, 0.7, 0.3), at(ctx, x, 9.3, front - 1.5), C.timber, M.Wood)
		elseif ruined then
			-- burnt out: the walls broken down to different heights, the roof gone, two charred rafters
			part(ctx, Vector3.new(bw, h * 0.7, bd), at(ctx, x, h * 0.35, zc), color, style.material, true)
			part(
				ctx,
				Vector3.new(bw * 0.45, h * 0.25, bd - 0.5),
				at(ctx, x - bw * 0.27, h * 0.82, zc),
				color,
				style.material
			)
			for k = -1, 1, 2 do
				part(
					ctx,
					Vector3.new(0.5, 0.5, bd + 1.2),
					at(ctx, x + k * bw / 4, h * 0.72, zc) * Kit.angles(rng:NextNumber(-12, 12), 0, 0),
					rgb(30, 26, 24),
					M.Wood
				)
			end
		else
			part(ctx, Vector3.new(bw, h, bd), at(ctx, x, h / 2, zc), color, style.material, true)
		end
		local face = front - (if styleName == "Timber" then 1.55 else 0.15)
		if not ruined then
			local pitch = rng:NextNumber(style.pitch[1], style.pitch[2])
			local roofColor = style.roof[rng:NextInteger(1, #style.roof)]
			local across = (styleName == "Timber" or styleName == "Shop") and rng:NextNumber() < 0.45
			roof(
				ctx,
				x,
				zc,
				bw,
				bd + (if styleName == "Timber" then 1.4 else 0),
				h,
				pitch,
				roofColor,
				if roofColor == C.thatch then M.Fabric else style.roofMaterial,
				across
			)
			-- a chimney stack on the party wall
			if styleName ~= "Cottage" or rng:NextNumber() < 0.7 then
				local cx = x + (if rng:NextNumber() < 0.5 then -1 else 1) * (bw / 2 - 1.2)
				local ridge = (bd / 2 + 0.5) * pitch
				part(
					ctx,
					Vector3.new(1.8, ridge + 3.2, 2.6),
					at(ctx, cx, h + (ridge + 3.2) / 2, zc),
					C.brickDark,
					M.Brick
				)
			end
		end
		facade(ctx, x, bw, if ruined then 1 else storeys, face, styleName == "Shop")
	end
	if style.setback >= 3 then
		-- the low front wall along the garden
		part(ctx, Vector3.new(w - 1, 2.2, 0.9), at(ctx, 0, 1.1, -d / 2 + 0.6), C.stoneLight, M.Slate, true)
	end
end

for name in STYLES do
	Builders["Shell" .. name] = function(ctx)
		houses(ctx, name)
	end
end

Builders.ShellWorks = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1, ctx.depth - 2
	local h = rng:NextNumber(13, 16)
	part(
		ctx,
		Vector3.new(w, h, d),
		at(ctx, 0, h / 2, 0),
		Kit.jitter(C.brick, 0.05, rng:NextNumber()),
		M.Brick,
		true
	)
	-- the north-light sawtooth: every tooth's glazed face to the back
	local teeth = math.max(2, math.floor(d / 8))
	for k = 1, teeth do
		local run = d / teeth
		slope(ctx, w + 0.4, 4.4, run, 0, h, -d / 2 + run * (k - 0.5), 0, C.slate)
	end
	local doors: { number } = if w >= 22 then { -w / 4, w / 4 } else { 0 }
	for _, x in doors do
		part(
			ctx,
			Vector3.new(math.min(8, w / 2 - 2), 10, 0.3),
			at(ctx, x, 5, -d / 2 - 0.2),
			C.board,
			M.WoodPlanks
		)
	end
	part(ctx, Vector3.new(w - 4, 2.2, 0.3), at(ctx, 0, h - 2.6, -d / 2 - 0.12), C.dark, M.Glass)
	if rng:NextNumber() < 0.5 then
		part(ctx, Vector3.new(2.6, 9, 2.6), at(ctx, w / 2 - 3, h + 4.5, d / 2 - 3), C.brickDark, M.Brick)
	end
end

Builders.ShellVilla = function(ctx)
	-- a detached villa: a steep gabled main range, a front wing under its own gable to one side, the
	-- porch in the angle between them, tall chimneys on the gable ends
	local rng = ctx.rng
	local w, d = math.min(ctx.width - 5, 32), ctx.depth - 9
	local h = 17
	local z = 2.2
	local color = Kit.jitter(C.stucco, 0.05, rng:NextNumber())
	local roofColor = if rng:NextNumber() < 0.7 then C.slate else C.tile
	part(ctx, Vector3.new(w, h, d), at(ctx, 0, h / 2, z), color, M.Plaster, true)
	local pitch = rng:NextNumber(0.85, 1.05)
	roof(ctx, 0, z, w, d, h, pitch, roofColor, M.Slate)
	local ridge = (d / 2 + 0.5) * pitch
	for _, x in { -w / 2 + 1.4, w / 2 - 1.4 } do
		part(ctx, Vector3.new(2.2, ridge + 4, 2.8), at(ctx, x, h + (ridge + 4) / 2, z), C.brickDark, M.Brick)
	end
	local face = z - d / 2
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local ww, wd = math.min(10, w / 2.6), 3.6
	local wx = side * (w / 2 - ww / 2 - 1)
	part(ctx, Vector3.new(ww, h - 0.6, wd), at(ctx, wx, (h - 0.6) / 2, face - wd / 2), color, M.Plaster, true)
	roof(ctx, wx, face - wd / 2 - 0.3, ww, wd + 0.6, h - 0.6, pitch * 1.1, roofColor, M.Slate, true)
	opening(ctx, 4.2, 4.6, wx, 4.6, face - wd - 0.15)
	opening(ctx, 3.2, 4.2, wx, 12.4, face - wd - 0.15)
	local px = -side * 2.2
	part(ctx, Vector3.new(6, 0.6, 4), at(ctx, px, 8.4, face - 2), C.slate, M.Slate)
	for _, dx in { -2.6, 2.6 } do
		part(ctx, Vector3.new(0.5, 8, 0.5), at(ctx, px + dx, 4, face - 3.6), C.stucco, M.Plaster)
	end
	part(ctx, Vector3.new(2.8, 6.6, 0.3), at(ctx, px, 3.3, face - 0.15), C.timber, M.WoodPlanks)
	for _, x in { -side * (w / 2 - 3), px } do
		opening(ctx, 2.4, 3.8, x, 12.6, face - 0.15)
	end
	-- the back is seen from the street behind: a window up and down
	opening(ctx, 2.4, 3.8, -w / 4, 12.6, z + d / 2 + 0.15)
	opening(ctx, 2.6, 3.4, w / 4, 5, z + d / 2 + 0.15)
end

Builders.ShellPavilion = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1, ctx.depth - 7
	local z = 2.5
	local h = 11
	local color = Kit.jitter(C.plaster, 0.04, rng:NextNumber())
	part(ctx, Vector3.new(w, h, d), at(ctx, 0, h / 2, z), color, M.Plaster, true)
	roof(ctx, 0, z, w, d, h, 0.55, C.tile, M.Slate)
	local face = z - d / 2
	-- the veranda the beds were wheeled out onto: a lean-to on posts along the whole front
	slope(ctx, w, 1.8, 4.6, 0, 8.6, face - 2.3, 0, C.tile)
	local posts = math.max(2, math.floor(w / 12) + 1)
	for k = 0, posts - 1 do
		part(
			ctx,
			Vector3.new(0.5, 8.6, 0.5),
			at(ctx, -w / 2 + 0.6 + (w - 1.2) * k / (posts - 1), 4.3, face - 4.2),
			rgb(200, 196, 186),
			M.Wood
		)
	end
	local n = math.max(2, math.floor(w / 8))
	for k = 1, n do
		opening(ctx, 2.6, 5.6, -w / 2 + w * (k - 0.5) / n, 4.8, face - 0.15)
	end
end

Builders.ShellHut = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.6, ctx.depth - 3
	-- half a cylinder of corrugated iron, its axis along the hut, end on to the lane
	Kit.cylinder(
		ctx.parent,
		d,
		w,
		at(ctx, 0, 0, 0.5) * Kit.angles(0, 90, 0),
		Kit.jitter(C.iron, 0.06, rng:NextNumber()),
		{
			material = M.CorrodedMetal,
			collide = true,
		}
	)
	local face = 0.5 - d / 2 - 0.1
	part(
		ctx,
		Vector3.new(w - 3, w / 2 - 1, 0.4),
		at(ctx, 0, (w / 2 - 1) / 2, face),
		rgb(84, 70, 56),
		M.WoodPlanks
	)
	part(ctx, Vector3.new(2.6, 6.4, 0.3), at(ctx, 0, 3.2, face - 0.3), C.timber, M.WoodPlanks)
	for _, x in { -w / 4 - 0.6, w / 4 + 0.6 } do
		opening(ctx, 1.8, 1.8, x, 4, face - 0.3)
	end
	part(ctx, Vector3.new(w + 1, 0.4, d + 1), at(ctx, 0, 0.2, 0.5), rgb(110, 106, 98), M.Concrete)
end

-- Pieces -----------------------------------------------------------------------------------------

-- The market cross: an open stone shelter on a stepped plinth, a pyramid roof and a lantern on it.
Builders.MarketCross = function(ctx)
	local s = 15
	part(ctx, Vector3.new(s + 4, 0.8, s + 4), at(ctx, 0, 0.4, 0), C.stone, M.Slate, true)
	part(ctx, Vector3.new(s + 2, 0.8, s + 2), at(ctx, 0, 1.2, 0), C.stoneLight, M.Slate, true)
	for _, cx in { -1, 1 } do
		for _, cz in { -1, 1 } do
			part(
				ctx,
				Vector3.new(1.8, 9, 1.8),
				at(ctx, cx * s / 2, 6.1, cz * s / 2),
				C.stoneLight,
				M.Limestone,
				true
			)
		end
	end
	Kit.post(ctx.parent, 9, 2.2, at(ctx, 0, 6.1, 0), C.stoneLight, { material = M.Limestone })
	part(ctx, Vector3.new(s + 1.6, 1, s + 1.6), at(ctx, 0, 11.1, 0), C.stone, M.Slate)
	roof(ctx, 0, 0, s + 1, s + 1, 11.6, 0.6, rgb(64, 66, 70), M.Slate)
	roof(ctx, 0, 0, s + 1, s + 1, 11.6, 0.6, rgb(64, 66, 70), M.Slate, true)
	part(ctx, Vector3.new(3, 3.4, 3), at(ctx, 0, 18.4, 0), C.stoneLight, M.Limestone)
	roof(ctx, 0, 0, 3, 3, 20.1, 1.2, rgb(64, 66, 70), M.Slate)
	Kit.ball(ctx.parent, 1.4, at(ctx, 0, 22.8, 0), C.stoneLight, { material = M.Limestone, collide = false })
end

-- A churchyard: its low wall with a gap for the gate, leaning headstones, a table tomb and two old yews.
Builders.Churchyard = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	part(ctx, Vector3.new(w, 3, 1.2), at(ctx, 0, 1.5, d / 2), C.stone, M.Slate, true)
	for _, sx in { -1, 1 } do
		part(ctx, Vector3.new(1.2, 3.3, d), at(ctx, sx * w / 2, 1.65, 0), C.stone, M.Slate, true)
		part(
			ctx,
			Vector3.new(w / 2 - 3, 3, 1.2),
			at(ctx, sx * (w / 4 + 1.5), 1.5, -d / 2),
			C.stone,
			M.Slate,
			true
		)
	end
	local stones = math.floor(w * d / 90)
	for _ = 1, stones do
		local x, z = rng:NextNumber(-w / 2 + 3, w / 2 - 3), rng:NextNumber(-d / 2 + 4, d / 2 - 3)
		part(
			ctx,
			Vector3.new(rng:NextNumber(1.8, 2.8), rng:NextNumber(2.4, 3.8), 0.5),
			at(ctx, x, 1.2, z)
				* Kit.angles(rng:NextNumber(-16, 16), rng:NextNumber(-10, 10), rng:NextNumber(-8, 8)),
			Kit.jitter(C.stoneLight, 0.12, rng:NextNumber()),
			M.Slate
		)
	end
	part(ctx, Vector3.new(6, 2.6, 3), at(ctx, w / 6, 1.3, 0), C.stoneLight, M.Limestone, true)
	part(ctx, Vector3.new(6.6, 0.4, 3.6), at(ctx, w / 6, 2.8, 0), C.stone, M.Limestone)
	for k = -1, 1, 2 do
		TreeVariety.build(
			ctx.parent,
			at(ctx, k * w / 3, 0, d / 4 * k),
			(8 - 1) * 4 + (if k < 0 then 3 else 2),
			rng
		)
	end
end

-- The tithe barn: a long stone barn under a great steep roof, buttressed, the cart doors under a porch.
Builders.TitheBarn = function(ctx)
	local w, d = ctx.width - 2, ctx.depth - 4
	local h = 13
	part(ctx, Vector3.new(w, h, d), at(ctx, 0, h / 2, 0), C.stoneLight, M.Slate, true)
	roof(ctx, 0, 0, w, d, h, 1.05, rgb(70, 66, 62), M.Slate)
	local n = math.floor(w / 12)
	for k = 1, n do
		local x = -w / 2 + w * k / (n + 1)
		if math.abs(x) > 6 then
			slope(ctx, 1.8, 7, 2.4, x, 0, -d / 2 - 1.2, 0, C.stone, M.Slate)
		end
	end
	-- the porch over the cart doors
	part(ctx, Vector3.new(10, 11, 5), at(ctx, 0, 5.5, -d / 2 - 2.5), C.stoneLight, M.Slate, true)
	roof(ctx, 0, -d / 2 - 2.5, 10, 5, 11, 1, rgb(70, 66, 62), M.Slate, true)
	part(ctx, Vector3.new(7, 9, 0.3), at(ctx, 0, 4.5, -d / 2 - 5.15), C.board, M.WoodPlanks)
	for _, x in { -w / 3, w / 3 } do
		part(ctx, Vector3.new(0.6, 3, 0.3), at(ctx, x, 9, -d / 2 - 0.15), C.dark) -- a slit for the owls
	end
end

-- A duck pond: dark still water in a muddy margin, reeds in clumps.
Builders.Pond = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 3, ctx.depth - 3
	part(ctx, Vector3.new(w + 2, 0.3, d + 2), at(ctx, 0, 0.15, 0), rgb(70, 60, 46), M.Mud, true)
	local water = part(ctx, Vector3.new(w, 0.2, d), at(ctx, 0, 0.36, 0), C.water, M.Glass, true)
	water.Reflectance = 0.25
	for _ = 1, 6 do
		local x, z = rng:NextNumber(-w / 2, w / 2), if rng:NextNumber() < 0.5 then -d / 2 else d / 2
		for k = 1, 3 do
			part(
				ctx,
				Vector3.new(0.25, rng:NextNumber(2.5, 4), 0.25),
				at(ctx, x + k * 0.5, 1.6, z) * Kit.angles(rng:NextNumber(-12, 12), 0, rng:NextNumber(-12, 12)),
				C.reed,
				M.Grass
			)
		end
	end
end

-- A walled paddock: dry-stone walls round the field, a gate gap, haystacks and a trough inside.
Builders.Paddock = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	local wall = Kit.jitter(C.stone, 0.06, rng:NextNumber())
	part(ctx, Vector3.new(w, 3.4, 1.4), at(ctx, 0, 1.7, d / 2), wall, M.Slate, true)
	for _, sx in { -1, 1 } do
		part(ctx, Vector3.new(1.4, 3.7, d), at(ctx, sx * w / 2, 1.85, 0), wall, M.Slate, true)
	end
	local gap = rng:NextNumber(-w / 4, w / 4)
	part(
		ctx,
		Vector3.new(w / 2 + gap - 2.5, 3.4, 1.4),
		at(ctx, -w / 2 + (w / 2 + gap - 2.5) / 2, 1.7, -d / 2),
		wall,
		M.Slate,
		true
	)
	part(
		ctx,
		Vector3.new(w / 2 - gap - 2.5, 3.4, 1.4),
		at(ctx, w / 2 - (w / 2 - gap - 2.5) / 2, 1.7, -d / 2),
		wall,
		M.Slate,
		true
	)
	for k = 1, 2 do
		local sub = table.clone(ctx)
		sub.frame = at(ctx, (k - 1.5) * w / 2.4, 0, rng:NextNumber(-d / 6, d / 6))
		StationDressing.build("Haystack", sub :: any)
	end
	part(ctx, Vector3.new(6, 1.6, 2), at(ctx, w / 2 - 5, 0.8, d / 2 - 3), C.stone, M.Slate)
end

-- The staithes along the top of the wall: a timber trestle and its deck, wagons on it, and the chutes
-- that tipped them hanging out over the wall into the bays below.
Builders.Staithes = function(ctx)
	local rng = ctx.rng
	local w = ctx.width - 1
	local deck = 7
	local wood = rgb(58, 46, 36)
	local bays = math.floor(w / 12)
	for k = 0, bays do
		local x = -w / 2 + w * k / bays
		for _, z in { -3, 3 } do
			part(ctx, Vector3.new(1.2, deck, 1.2), at(ctx, x, deck / 2, z), wood, M.Wood, true)
		end
		part(ctx, Vector3.new(0.6, 0.6, 7), at(ctx, x, deck * 0.5, 0) * Kit.angles(48, 0, 0), wood, M.Wood)
	end
	part(ctx, Vector3.new(w + 1, 1, 8), at(ctx, 0, deck + 0.5, 0), wood, M.WoodPlanks, true)
	for _, z in { -1.2, 1.2 } do
		part(ctx, Vector3.new(w + 1, 0.4, 0.3), at(ctx, 0, deck + 1.2, z), C.iron, M.Metal)
	end
	for k = 1, bays, 2 do
		local x = -w / 2 + w * (k - 0.5) / bays
		part(
			ctx,
			Vector3.new(3.4, 0.4, 9),
			at(ctx, x, deck - 1.4, -8) * Kit.angles(-28, 0, 0),
			C.iron,
			M.CorrodedMetal
		)
		part(ctx, Vector3.new(4, 2.4, 3.6), at(ctx, x, deck - 0.4, -3.6), C.iron, M.CorrodedMetal)
	end
	for k = 1, 3 do
		local x = -w / 2 + w * (k + rng:NextNumber(-0.3, 0.3)) / 4
		part(ctx, Vector3.new(9, 3.4, 5.4), at(ctx, x, deck + 2.8, 0), rgb(70, 56, 44), M.WoodPlanks, true)
		part(ctx, Vector3.new(8.4, 1, 4.8), at(ctx, x, deck + 4.6, 0), C.coal, M.Slate)
	end
end

-- The turntable: its stone ring, the dark pit, the girder bridge across it and its rails.
Builders.Turntable = function(ctx)
	local rng = ctx.rng
	local s = math.min(ctx.width, ctx.depth) - 3
	Kit.post(ctx.parent, 0.8, s, at(ctx, 0, 0.4, 0), C.stone, { material = M.Slate })
	Kit.post(ctx.parent, 0.9, s - 2.4, at(ctx, 0, 0.45, 0), rgb(36, 32, 30), { material = M.Mud })
	local turn = rng:NextNumber(0, 180)
	for _, z in { -2.4, 2.4 } do
		part(
			ctx,
			Vector3.new(s - 1.6, 2, 1),
			at(ctx, 0, 1.6, 0) * Kit.angles(0, turn, 0) * CFrame.new(0, 0, z),
			C.iron,
			M.CorrodedMetal,
			true
		)
	end
	for _, z in { -0.75, 0.75 } do
		part(
			ctx,
			Vector3.new(s - 1.6, 0.3, 0.3),
			at(ctx, 0, 2.75, 0) * Kit.angles(0, turn, 0) * CFrame.new(0, 0, z),
			rgb(70, 66, 62),
			M.Metal
		)
	end
	Kit.post(ctx.parent, 1.4, 2.4, at(ctx, 0, 1.6, 0), C.iron, { material = M.Metal, collide = false })
end

-- One stretch of the viaduct: brick piers two tiles apart, arches between them, the deck and parapets.
local VIADUCT_H = 36
local VIADUCT_BRICK = rgb(118, 72, 56)
local function viaduct(ctx: Context, length: number, depth: number)
	local brick = VIADUCT_BRICK
	local bays = math.max(1, math.floor(length / 24 + 0.5))
	local pier = 4.4
	local bay = length / bays
	for k = 0, bays do
		local x = -length / 2 + bay * k
		part(
			ctx,
			Vector3.new(pier, VIADUCT_H - 1, depth),
			at(ctx, x, (VIADUCT_H + 1) / 2, 0),
			brick,
			M.Brick,
			true
		)
		part(ctx, Vector3.new(pier + 1.2, 3, depth + 1.2), at(ctx, x, 1.5, 0), C.stone, M.Slate, true)
	end
	-- each arch: two wedges from the deck down to the piers, the opening between them
	local rise = math.min(bay * 0.42, VIADUCT_H * 0.45)
	for k = 1, bays do
		local x0 = -length / 2 + bay * (k - 1) + pier / 2
		local half = (bay - pier) / 2
		for side = -1, 1, 2 do
			local cx = if side < 0 then x0 + half / 2 else x0 + half * 1.5
			local cf = at(ctx, cx, VIADUCT_H - rise / 2, 0)
				* CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, side), Vector3.new(0, -1, 0))
			Kit.wedge(
				ctx.parent,
				Vector3.new(depth, rise, half),
				cf,
				brick,
				{ material = M.Brick, collide = false }
			)
		end
	end
	-- the deck and parapets run 0.1 past the end piers, the string course 0.4: no face in a pier's plane
	part(
		ctx,
		Vector3.new(length + pier + 0.2, 3, depth + 0.6),
		at(ctx, 0, VIADUCT_H + 1.5, 0),
		Kit.shade(brick, 0.85),
		M.Brick,
		true
	)
	for _, z in { -depth / 2 + 0.4, depth / 2 - 0.4 } do
		part(
			ctx,
			Vector3.new(length + pier + 0.2, 3.2, 0.8),
			at(ctx, 0, VIADUCT_H + 4.6, z),
			brick,
			M.Brick,
			true
		)
	end
	part(
		ctx,
		Vector3.new(length + pier + 0.8, 0.6, depth + 1.4),
		at(ctx, 0, VIADUCT_H - 0.3, 0),
		C.stone,
		M.Slate
	)
end

Builders.Viaduct = function(ctx)
	viaduct(ctx, ctx.width - 2, math.min(ctx.depth - 4, 18))
end

-- The Cornish engine house beside the shaft: tall and narrow, the bob wall's great opening toward the
-- headframe, and its round stack.
Builders.EngineHouse = function(ctx)
	local w, d = ctx.width - 6, ctx.depth - 6
	local h = 28
	part(ctx, Vector3.new(w, h, d), at(ctx, 0, h / 2, 0), C.stone, M.Slate, true)
	roof(ctx, 0, 0, w, d, h, 0.7, rgb(70, 68, 66), M.Slate, true)
	part(ctx, Vector3.new(0.3, 9, 5), at(ctx, -w / 2 - 0.15, h - 9, 0), C.dark)
	for _, y in { 6, 15 } do
		part(ctx, Vector3.new(2.6, 4.2, 0.3), at(ctx, 0, y, -d / 2 - 0.15), C.dark)
	end
	Kit.post(
		ctx.parent,
		44,
		4,
		at(ctx, w / 2 + 1.2, 22, d / 2 - 2),
		C.stone,
		{ material = M.Slate, collide = true }
	)
	Kit.post(ctx.parent, 5, 4.4, at(ctx, w / 2 + 1.2, 42, d / 2 - 2), C.brickDark, { material = M.Brick })
end

-- A spoil heap: a long ridge of shale tipped from the tramway that climbs its side, ends sloping away.
Builders.SpoilHeap = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 2, ctx.depth - 2
	local long, short = math.max(w, d), math.min(w, d)
	local h = short * rng:NextNumber(0.42, 0.5)
	local across = d > w -- the ridge along Z
	local shale = Kit.jitter(C.shale, 0.05, rng:NextNumber())
	local run = short / 2
	local ridge = long - short * 0.7
	if across then
		slope(ctx, ridge, h, run, -run / 2, 0, 0, 90, shale, M.Slate)
		slope(ctx, ridge, h, run, run / 2, 0, 0, 270, shale, M.Slate)
		slope(
			ctx,
			short * 0.9,
			h,
			(long - ridge) / 2,
			0,
			0,
			-ridge / 2 - (long - ridge) / 4,
			0,
			shale,
			M.Slate
		)
		slope(
			ctx,
			short * 0.9,
			h,
			(long - ridge) / 2,
			0,
			0,
			ridge / 2 + (long - ridge) / 4,
			180,
			shale,
			M.Slate
		)
	else
		slope(ctx, ridge, h, run, 0, 0, -run / 2, 0, shale, M.Slate)
		slope(ctx, ridge, h, run, 0, 0, run / 2, 180, shale, M.Slate)
		slope(
			ctx,
			short * 0.9,
			h,
			(long - ridge) / 2,
			-ridge / 2 - (long - ridge) / 4,
			0,
			0,
			90,
			shale,
			M.Slate
		)
		slope(
			ctx,
			short * 0.9,
			h,
			(long - ridge) / 2,
			ridge / 2 + (long - ridge) / 4,
			0,
			0,
			270,
			shale,
			M.Slate
		)
	end
	-- the tramway incline up its flank and the last tub left at the top
	local foot = at(
		ctx,
		if across then short / 2 - 1 else -long / 2 + 2,
		0,
		if across then -long / 2 + 2 else short / 2 - 1
	)
	local top = at(ctx, 0, h - 0.6, 0)
	local a, b = foot.Position, top.Position
	Kit.block(ctx.parent, Vector3.new(2.6, 0.5, (b - a).Magnitude), Kit.between(a, b), rgb(58, 46, 36), {
		material = M.Wood,
		collide = false,
	})
	part(ctx, Vector3.new(3, 2.4, 4), top * CFrame.new(0, 1.4, 0), C.iron, M.CorrodedMetal)
end

-- The school's playground: a brick wall round it with railings on top, the gate gap, the swings.
Builders.Playground = function(ctx)
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	part(ctx, Vector3.new(w, 3.6, 1), at(ctx, 0, 1.8, d / 2), C.brick, M.Brick, true)
	for _, sx in { -1, 1 } do
		part(ctx, Vector3.new(1, 3.9, d), at(ctx, sx * w / 2, 1.95, 0), C.brick, M.Brick, true)
		part(
			ctx,
			Vector3.new(w / 2 - 3, 3.6, 1),
			at(ctx, sx * (w / 4 + 1.5), 1.8, -d / 2),
			C.brick,
			M.Brick,
			true
		)
	end
	part(ctx, Vector3.new(w, 2.4, 0.2), at(ctx, 0, 4.8, d / 2), rgb(30, 32, 32), M.Metal, false, 0.55)
	local sub = table.clone(ctx)
	sub.frame = at(ctx, -w / 5, 0, 2)
	StationDressing.build("Swings", sub :: any)
	part(ctx, Vector3.new(2, 0.3, 9), at(ctx, w / 4, 2.4, 0) * Kit.angles(-22, 0, 0), C.iron, M.Metal) -- the slide
	part(ctx, Vector3.new(0.4, 5.6, 0.4), at(ctx, w / 4, 2.8, 4.2), C.iron, M.Metal)
end

-- Allotments: a picket fence, strips of dug beds, bean poles and the shed.
Builders.Allotments = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	for _, z in { -d / 2, d / 2 } do
		part(ctx, Vector3.new(w, 2.6, 0.3), at(ctx, 0, 1.3, z), rgb(120, 110, 92), M.WoodPlanks, true)
	end
	for _, x in { -w / 2, w / 2 } do
		part(ctx, Vector3.new(0.3, 2.9, d), at(ctx, x, 1.45, 0), rgb(120, 110, 92), M.WoodPlanks, true)
	end
	local strips = math.max(2, math.floor(w / 18))
	for k = 1, strips do
		local x = -w / 2 + w * (k - 0.5) / strips
		part(ctx, Vector3.new(w / strips - 3, 0.5, d - 6), at(ctx, x, 0.25, 0), C.soil, M.Mud)
		for j = -1, 1, 2 do
			local p = at(ctx, x + j * 2, 0, rng:NextNumber(-d / 4, d / 4))
			for t = 0, 2 do
				part(
					ctx,
					Vector3.new(0.15, 6, 0.15),
					p * Kit.angles(0, t * 120, 0) * Kit.angles(10, 0, 0) * CFrame.new(0, 3, 0.5),
					rgb(110, 92, 64),
					M.Wood
				)
			end
		end
	end
	part(
		ctx,
		Vector3.new(6, 7, 5),
		at(ctx, w / 2 - 5.1, 3.5, d / 2 - 4.3),
		rgb(76, 72, 58),
		M.WoodPlanks,
		true
	)
	slope(ctx, 6.6, 1.4, 5.6, w / 2 - 5.1, 7, d / 2 - 4.3, 0, rgb(40, 40, 40), M.Fabric)
end

-- The walled kitchen garden: a high brick wall, the doorway, beds, and the lean-to glasshouse against the
-- back wall with its glass mostly gone.
Builders.WalledGarden = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.4, ctx.depth - 1.4
	local h = 9
	part(ctx, Vector3.new(w, h, 1.4), at(ctx, 0, h / 2, d / 2), C.brick, M.Brick, true)
	for _, sx in { -1, 1 } do
		part(ctx, Vector3.new(1.4, h + 0.4, d), at(ctx, sx * w / 2, (h + 0.4) / 2, 0), C.brick, M.Brick, true)
		part(
			ctx,
			Vector3.new(w / 2 - 2.5, h, 1.4),
			at(ctx, sx * (w / 4 + 1.25), h / 2, -d / 2),
			C.brick,
			M.Brick,
			true
		)
	end
	part(ctx, Vector3.new(w + 1.6, 0.6, 1.8), at(ctx, 0, h + 0.3, d / 2), C.stone, M.Slate)
	-- the glasshouse: a low wall, the glass slope, iron ribs
	local gw = w * 0.7
	part(ctx, Vector3.new(gw, 2.4, 1), at(ctx, 0, 1.2, d / 2 - 9), C.brick, M.Brick, true)
	Kit.wedge(
		ctx.parent,
		Vector3.new(gw, h - 2.6, 8),
		at(ctx, 0, 2.4 + (h - 2.6) / 2, d / 2 - 4.9),
		C.glass,
		{
			material = M.Glass,
			collide = false,
			transparency = 0.7,
		}
	)
	local ribs = math.floor(gw / 6)
	for k = 0, ribs do
		local x = -gw / 2 + gw * k / ribs
		local a, b = at(ctx, x, 2.4, d / 2 - 9).Position, at(ctx, x, h, d / 2 - 0.8).Position
		Kit.block(
			ctx.parent,
			Vector3.new(0.3, 0.3, (b - a).Magnitude),
			Kit.between(a, b),
			C.iron,
			{ material = M.Metal, collide = false }
		)
	end
	for k = -1, 1, 2 do
		part(ctx, Vector3.new(w / 2 - 6, 0.5, d / 2 - 6), at(ctx, k * w / 4, 0.25, -d / 6), C.soil, M.Mud)
	end
	TreeVariety.build(ctx.parent, at(ctx, -w / 2 + 6, 0, -d / 2 + 6), (10 - 1) * 4 + 3, rng)
end

-- Props ------------------------------------------------------------------------------------------

-- A telegraph pole at a street's edge, its arms across the street line, wired on to the next pole
-- `width` studs along (local +Z), the wires sagging.
Builders.TelegraphPole = function(ctx)
	local rng = ctx.rng
	local base = ctx.frame * Kit.angles(rng:NextNumber(-2, 2), 0, rng:NextNumber(-2, 2))
	local h = 24
	local wood = rgb(70, 58, 46)
	Kit.post(ctx.parent, h, 0.9, base * CFrame.new(0, h / 2, 0), wood, { material = M.Wood, collide = true })
	for k, y in { h - 1.2, h - 3.4 } do
		part(ctx, Vector3.new(4.4 - k * 0.8, 0.4, 0.4), base * CFrame.new(0, y, 0), wood, M.Wood)
	end
	local span = ctx.width
	if span > 0 then
		for _, x in { -1.8, 0, 1.8 } do
			local a = (base * CFrame.new(x, h - 1, 0)).Position
			local b = (ctx.frame * CFrame.new(x, h - 1, span)).Position
			local mid = (a + b) / 2 - Vector3.new(0, 1.4, 0)
			for _, seg in { { a, mid }, { mid, b } } do
				Kit.block(
					ctx.parent,
					Vector3.new(0.08, 0.08, (seg[2] - seg[1]).Magnitude),
					Kit.between(seg[1], seg[2]),
					rgb(20, 20, 20),
					{
						material = M.Metal,
						collide = false,
						shadow = false,
					}
				)
			end
		end
	end
end

-- The viaduct's arch over the street, sprung from the end piers of the stretches either side (their
-- centres `width` + 2 apart), the street left open under it. Its deck meets theirs end to end.
Builders.ViaductArch = function(ctx)
	local depth, pier = 18, 4.4
	local inner = ctx.width + 2 - pier
	local rise = math.min(inner * 0.42, VIADUCT_H * 0.45)
	local half = inner / 2
	for side = -1, 1, 2 do
		local cf = at(ctx, side * half / 2, VIADUCT_H - rise / 2, 0)
			* CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, side), Vector3.new(0, -1, 0))
		Kit.wedge(
			ctx.parent,
			Vector3.new(depth, rise, half),
			cf,
			VIADUCT_BRICK,
			{ material = M.Brick, collide = false }
		)
	end
	part(
		ctx,
		Vector3.new(inner - 0.2, 3, depth + 0.6),
		at(ctx, 0, VIADUCT_H + 1.5, 0),
		Kit.shade(VIADUCT_BRICK, 0.85),
		M.Brick,
		true
	)
	for _, z in { -depth / 2 + 0.4, depth / 2 - 0.4 } do
		part(
			ctx,
			Vector3.new(inner - 0.2, 3.2, 0.8),
			at(ctx, 0, VIADUCT_H + 4.6, z),
			VIADUCT_BRICK,
			M.Brick,
			true
		)
	end
	part(ctx, Vector3.new(inner - 0.8, 0.6, depth + 1.4), at(ctx, 0, VIADUCT_H - 0.3, 0), C.stone, M.Slate)
end

Builders.Tree = function(ctx)
	TreeVariety.build(ctx.parent, ctx.frame, ctx.variant or 1, ctx.rng)
end

function TownKit.has(kind: string): boolean
	return Builders[kind] ~= nil or TownFull.has(kind)
end

function TownKit.build(kind: string, ctx: Context)
	local builder = Builders[kind]
	if not builder then
		TownFull.build(kind, ctx)
		return
	end
	local plot = ctx.plot
	if plot and plot > 0 and string.sub(kind, 1, 5) == "Shell" then
		-- the full build: the house on the front of its footprint, its yard or garden behind it
		local house: Context = table.clone(ctx)
		house.depth = ctx.depth - plot
		house.frame = ctx.frame * CFrame.new(0, 0, -plot / 2)
		house.plot = nil
		builder(house)
		local back: Context = table.clone(ctx)
		back.depth = plot
		back.frame = ctx.frame * CFrame.new(0, 0, ctx.depth / 2 - plot / 2)
		back.plot = nil
		TownFull.plot(string.sub(kind, 6), back)
	else
		builder(ctx)
	end
end

return TownKit

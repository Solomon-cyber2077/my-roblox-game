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

	Pieces: MarketCross, AlleyFall, Churchyard, TitheBarn, Pond, Paddock, Staithes, Turntable, Viaduct, EngineHouse,
	SpoilHeap, Playground, Allotments, WalledGarden. Props: LampPost, ViaductArch, Tree.

	Quality build: every builder also hangs its fittings on (gutters, downpipes, sills, lintels, courses,
	door frames, chimney pots, ridge tiles, copings...) through Builders/TownDetail, tagged Detail and
	never colliding, drawn from their own rng: the Performance build above is untouched by them.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Kit = require(Shared.Visual.Kit)
local StationDressing = require(script.Parent.StationDressing)
local TownDetail = require(script.Parent.TownDetail)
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

-- A Quality-only part made outside TownDetail (a ball): tagged Detail like the rest.
local function tag(p: BasePart): BasePart
	p:AddTag("Detail")
	return p
end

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

-- The Quality fittings round a style's openings.
type Trim = {
	sill: Color3,
	sillMaterial: Enum.Material,
	lintel: Color3,
	lintelMaterial: Enum.Material,
	course: ("brick" | "stone")?, -- a band at every storey line
}
type TrimUse = { dd: TownDetail.D, spec: Trim, ground: boolean } -- ground: dress the ground floor too

local DRESSED: Trim = {
	sill = TownDetail.Color.dressing,
	sillMaterial = M.Limestone,
	lintel = TownDetail.Color.dressing,
	lintelMaterial = M.Limestone,
	course = "brick",
}
local TRIM: { [string]: Trim } = {
	Brick = DRESSED,
	Shop = DRESSED,
	Timber = { sill = C.timber, sillMaterial = M.Wood, lintel = C.timber, lintelMaterial = M.Wood },
	Cottage = { sill = rgb(72, 72, 76), sillMaterial = M.Slate, lintel = C.timber, lintelMaterial = M.Wood },
	Stone = {
		sill = C.stoneLight,
		sillMaterial = M.Slate,
		lintel = C.stoneLight,
		lintelMaterial = M.Slate,
		course = "stone",
	},
}

-- The Quality build's shop front on a wall face `wall`: the stall riser and cill under the window. No
-- fascia board over it (owner 2026-12-11: the dark board above every doorway comes off, "I dont want to
-- see it anywhere").
local function shopFront(dd: TownDetail.D, wall: CFrame, x: number, w: number)
	local paint = Kit.jitter(TownDetail.Color.paint, 0.08, dd.rng:NextNumber())
	local ww, wx = w - 5, x - 1.4 -- the shop window
	TownDetail.block(
		dd,
		Vector3.new(ww - 0.2, 1.55, 0.42),
		wall * CFrame.new(wx, 0.875, -0.21),
		paint,
		M.WoodPlanks
	)
	TownDetail.block(dd, Vector3.new(ww + 0.3, 0.24, 0.62), wall * CFrame.new(wx, 1.58, -0.31), paint, M.Wood)
end

-- The windows and door on a house front at z (its face), the house `w` wide and `storeys` high.
-- `trim`: the Quality fittings round them.
local function facade(
	ctx: Context,
	x: number,
	w: number,
	storeys: number,
	z: number,
	shop: boolean?,
	trim: TrimUse?
)
	local n = math.max(1, math.floor(w / 5.5))
	local wall = at(ctx, 0, 0, z + 0.15) -- the wall's face (openings stand 0.3 proud of it)
	local function dress(ow: number, oh: number, ox: number, oy: number)
		if trim then
			local t = trim.spec
			TownDetail.sill(trim.dd, wall, ox, oy - oh / 2, ow, t.sill, t.sillMaterial)
			TownDetail.lintel(trim.dd, wall, ox, oy + oh / 2, ow, t.lintel, t.lintelMaterial)
		end
	end
	local ground = trim ~= nil and trim.ground
	for s = 1, storeys do
		local y = (s - 1) * 9 + 5
		if s == 1 and shop then
			opening(ctx, w - 5, 5, x - 1.4, 4.2, z)
			part(ctx, Vector3.new(2.6, 6.6, 0.3), at(ctx, x + w / 2 - 2, 3.3, z), C.timber, M.WoodPlanks)
			if trim and ground then
				shopFront(trim.dd, wall, x, w)
				TownDetail.door(trim.dd, wall, x + w / 2 - 2, 2.6, 6.6, C.timber, C.stone)
			end
		elseif s == 1 then
			part(ctx, Vector3.new(2.8, 6.6, 0.3), at(ctx, x - w / 2 + 2.6, 3.3, z), C.timber, M.WoodPlanks)
			if trim and ground then
				TownDetail.door(trim.dd, wall, x - w / 2 + 2.6, 2.8, 6.6, C.timber, C.stone)
			end
			if w > 8 then
				opening(ctx, 2.6, 3.4, x + w / 4, y, z)
				if ground then
					dress(2.6, 3.4, x + w / 4, y)
				end
			end
		else
			for k = 1, n do
				opening(ctx, 2.4, 3.6, x - w / 2 + w * (k - 0.5) / n, y, z)
				dress(2.4, 3.6, x - w / 2 + w * (k - 0.5) / n, y)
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
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local trim = TRIM[styleName]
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
			-- Quality: the joist ends under the jetty and a curved brace at each end of it
			local joists = math.floor((bw - 1) / 1.15)
			for k = 0, joists do
				local jx = x - (bw - 1) / 2 + (bw - 1) * k / joists + TownDetail.jit(dd, 0.06)
				TownDetail.block(
					dd,
					Vector3.new(0.38, 0.38, 1.3),
					at(ctx, jx, 8.81, front - 0.7),
					C.timber,
					M.Wood
				)
			end
			for side = -1, 1, 2 do
				local bx = x + side * (bw / 2 - 0.9) + TownDetail.jit(dd, 0.08)
				TownDetail.bar(
					dd,
					at(ctx, bx, 6.3, front + 0.1).Position,
					at(ctx, bx, 8.75, front - 1.25).Position,
					0.34,
					C.timber,
					M.Wood
				)
			end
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
				TownDetail.chimneyTop(dd, at(ctx, cx, h + ridge + 3.2, zc), 1.8, 2.6, C.brickDark)
				local roofRun = (bd + (if styleName == "Timber" then 1.4 else 0)) / 2 + 0.5
				local low = if across then h + 0.3 * pitch else h + (roofRun - 1.3) * pitch
				TownDetail.flashing(dd, at(ctx, cx, 0, zc), 1.8, 2.6, low)
			end
			-- Quality: ridge tiles; bargeboards on a gable to the street; gutters and downpipes front and back
			local roofD = bd + (if styleName == "Timber" then 1.4 else 0)
			local thatch = roofColor == C.thatch
			if across then
				local ry = h + bw / 2 * pitch
				TownDetail.ridge(
					dd,
					at(ctx, x, ry, zc) * Kit.angles(0, 90, 0),
					roofD + 0.92,
					roofColor,
					thatch
				)
				local gz = math.min(zc - (roofD + 0.8) / 2, face + 0.15) - 0.12
				for side = -1, 1, 2 do
					local bz = gz - (side + 1) * 0.02 -- the two boards in their own planes where they cross
					local a = at(ctx, x + side * bw / 2, h - 0.3, bz).Position
					local b = at(ctx, x, ry - 0.3, bz).Position
					TownDetail.block(
						dd,
						Vector3.new(0.2, 0.7, (b - a).Magnitude + 0.2),
						Kit.between(a, b),
						C.timber,
						M.Wood
					)
				end
			else
				TownDetail.ridge(
					dd,
					at(ctx, x, h + (roofD / 2 + 0.5) * pitch, zc),
					bw + 0.12,
					roofColor,
					thatch
				)
				if styleName ~= "Timber" and not thatch then
					local fw = at(ctx, 0, 0, front)
					TownDetail.gutter(dd, fw, x - bw / 2 + 0.05, x + bw / 2 - 0.05, h, 0.5)
					TownDetail.downpipe(dd, fw, x - bw / 2 + 0.5, h - 0.42, 0.6)
					-- the back face's frame turns round: its x runs the other way
					local bk = at(ctx, 0, 0, front + bd) * Kit.angles(0, 180, 0)
					TownDetail.gutter(dd, bk, -x - bw / 2 + 0.05, -x + bw / 2 - 0.05, h, 0.5)
					TownDetail.downpipe(dd, bk, -x - bw / 2 + 0.5, h - 0.42, 0.6)
				end
			end
		end
		facade(
			ctx,
			x,
			bw,
			if ruined then 1 else storeys,
			face,
			styleName == "Shop",
			{ dd = dd, spec = trim, ground = styleName ~= "Timber" }
		)
		if trim.course and not ruined then
			local band = if trim.course == "stone" then C.stoneLight else Kit.shade(color, 0.8)
			for s = 2, storeys do
				TownDetail.course(
					dd,
					at(ctx, 0, 0, front),
					x - bw / 2 + 0.1,
					x + bw / 2 - 0.1,
					(s - 1) * 9,
					band,
					if trim.course == "stone" then M.Slate else M.Brick
				)
			end
		end
	end
	if style.setback >= 3 then
		-- the low front wall along the garden
		part(ctx, Vector3.new(w - 1, 2.2, 0.9), at(ctx, 0, 1.1, -d / 2 + 0.6), C.stoneLight, M.Slate, true)
		TownDetail.block(
			dd,
			Vector3.new(w - 1.06, 0.3, 1.15),
			at(ctx, 0, 2.25, -d / 2 + 0.6),
			C.stone,
			M.Slate
		)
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
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	if rng:NextNumber() < 0.5 then
		part(ctx, Vector3.new(2.6, 9, 2.6), at(ctx, w / 2 - 3, h + 4.5, d / 2 - 3), C.brickDark, M.Brick)
		TownDetail.chimneyTop(dd, at(ctx, w / 2 - 3, h + 9, d / 2 - 3), 2.6, 2.6, C.brickDark)
	end
	-- Quality: a blue-brick plinth, the eaves course, the gutter and its downpipes, the glazing bars of
	-- the clerestory, strap hinges and the meeting batten on the big doors
	local wall = at(ctx, 0, 0, -d / 2)
	local blue = rgb(62, 56, 60)
	TownDetail.block(dd, Vector3.new(w - 0.2, 1.3, 0.2), wall * CFrame.new(0, 0.75, -0.1), blue, M.Brick)
	TownDetail.course(dd, wall, -w / 2 + 0.1, w / 2 - 0.1, h - 0.7, blue, M.Brick)
	TownDetail.gutter(dd, wall, -w / 2 + 0.1, w / 2 - 0.1, h, 0)
	TownDetail.downpipe(dd, wall, -w / 2 + 0.6 + TownDetail.jit(dd, 0.1), h - 0.44, 0.45)
	if dd.rng:NextNumber() < 0.6 then
		TownDetail.downpipe(dd, wall, w / 2 - 0.6, h - 0.44, 0.45)
	end
	local bars = math.floor((w - 4) / 2.1)
	for k = 1, bars - 1 do
		TownDetail.block(
			dd,
			Vector3.new(0.18, 2.1, 0.06),
			wall * CFrame.new(-(w - 4) / 2 + (w - 4) * k / bars, h - 2.6, -0.3),
			C.iron,
			M.Metal
		)
	end
	for _, x in doors do
		TownDetail.straps(dd, wall, x, math.min(8, w / 2 - 2), 10, 0.35)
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

	-- Quality: moulded sills and heads, rusticated quoins, the door's frame and step, chimney pots, ridge
	-- tiles, gutters and downpipes round the eaves
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local moulding = Kit.shade(color, 1.06)
	local front = at(ctx, 0, 0, face)
	local wing = at(ctx, 0, 0, face - wd)
	local back = at(ctx, 0, 0, z + d / 2) * Kit.angles(0, 180, 0) -- its x runs the other way
	TownDetail.window(dd, wing, wx, 4.6, 4.2, 4.6, moulding, M.Plaster)
	TownDetail.window(dd, wing, wx, 12.4, 3.2, 4.2, moulding, M.Plaster)
	for _, x in { -side * (w / 2 - 3), px } do
		TownDetail.window(dd, front, x, 12.6, 2.4, 3.8, moulding, M.Plaster)
	end
	TownDetail.window(dd, back, w / 4, 12.6, 2.4, 3.8, moulding, M.Plaster)
	TownDetail.window(dd, back, -w / 4, 5, 2.6, 3.4, moulding, M.Plaster)
	TownDetail.door(dd, front, px, 2.8, 6.6, C.timber, C.stone)
	-- quoins: Kit.angles(0, 90, 0) turns a right-hand corner's frame into a left-hand one
	TownDetail.quoins(dd, at(ctx, w / 2, 0, face), h, moulding)
	TownDetail.quoins(dd, at(ctx, -w / 2, 0, face) * Kit.angles(0, 90, 0), h, moulding)
	for _, x in { -w / 2 + 1.4, w / 2 - 1.4 } do
		TownDetail.chimneyTop(dd, at(ctx, x, h + ridge + 4, z), 2.2, 2.8, C.brickDark)
		TownDetail.flashing(dd, at(ctx, x, 0, z), 2.2, 2.8, h + (d / 2 + 0.5 - 1.4) * pitch)
	end
	TownDetail.ridge(dd, at(ctx, 0, h + ridge, z), w + 0.12, roofColor)
	local wingRun = ww / 2 * pitch * 1.1
	TownDetail.ridge(
		dd,
		at(ctx, wx, h - 0.6 + wingRun, face - wd / 2 - 0.3) * Kit.angles(0, 90, 0),
		wd + 1.64,
		roofColor
	)
	-- the main front's gutter stops short of the wing; the back's runs the whole length
	local g0, g1 =
		if side > 0 then -w / 2 + 0.05 else -w / 2 + 1 + ww + 0.15,
		if side > 0 then w / 2 - 1 - ww - 0.15 else w / 2 - 0.05
	TownDetail.gutter(dd, front, g0, g1, h, 0.5)
	TownDetail.downpipe(dd, front, -side * (w / 2 - 0.5), h - 0.42, 0.6)
	TownDetail.gutter(dd, back, -w / 2 + 0.05, w / 2 - 0.05, h, 0.5)
	TownDetail.downpipe(dd, back, side * (w / 2 - 0.5), h - 0.42, 0.6)
	-- the wing's eaves run front to back on its sides: a side's frame has its x along the street's depth
	for s = -1, 1, 2 do
		local sideFace = at(ctx, wx + s * ww / 2, 0, 0) * Kit.angles(0, -90 * s, 0)
		local z0, z1 = face - wd - 0.95, face - 0.05
		local x0, x1 = if s > 0 then z0 else -z1, if s > 0 then z1 else -z0
		TownDetail.gutter(dd, sideFace, x0, x1, h - 0.6, 0)
		if s == side then
			-- behind the corner's quoins, against the wing's side wall
			local pz = face - wd + 1.8
			TownDetail.downpipe(dd, sideFace, if s > 0 then pz else -pz, h - 1.02, 0.25)
		end
	end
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

	-- Quality: sills and heads, the veranda's gutter and knee braces, the ward's gutters, ridge tiles and
	-- the two ridge ventilators that aired it
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local front = at(ctx, 0, 0, face)
	local back = at(ctx, 0, 0, z + d / 2) * Kit.angles(0, 180, 0)
	for k = 1, n do
		TownDetail.window(dd, front, -w / 2 + w * (k - 0.5) / n, 4.8, 2.6, 5.6, C.stoneLight, M.Limestone)
	end
	TownDetail.gutter(dd, front, -w / 2 + 0.1, w / 2 - 0.1, 8.6, 4.6)
	local end_ = if dd.rng:NextNumber() < 0.5 then -1 else 1
	TownDetail.downpipe(dd, front, end_ * (w / 2 - 0.25), 8.18, 4.825, true)
	TownDetail.gutter(dd, front, -w / 2 + 0.05, w / 2 - 0.05, h, 0.5)
	TownDetail.gutter(dd, back, -w / 2 + 0.05, w / 2 - 0.05, h, 0.5)
	TownDetail.downpipe(dd, back, end_ * (w / 2 - 0.5), h - 0.42, 0.6)
	for k = 0, posts - 1 do
		local px = -w / 2 + 0.6 + (w - 1.2) * k / (posts - 1)
		for s = -1, 1, 2 do
			if not (k == 0 and s < 0) and not (k == posts - 1 and s > 0) then
				TownDetail.bar(
					dd,
					front * Vector3.new(px + s * 0.1, 7.2, -4.2),
					front * Vector3.new(px + s * 1.15, 8.55, -4.2),
					0.22,
					rgb(200, 196, 186),
					M.Wood
				)
			end
		end
	end
	local ridgeY = h + (d / 2 + 0.5) * 0.55
	TownDetail.ridge(dd, at(ctx, 0, ridgeY, z), w + 0.12, C.tile)
	for _, vx in { -w / 4 + TownDetail.jit(dd, 2), w / 5 + TownDetail.jit(dd, 2) } do
		-- the box runs down into both slopes; its hat sits on it
		TownDetail.block(dd, Vector3.new(1.6, 2, 1.6), at(ctx, vx, ridgeY + 0.2, z), C.iron, M.Metal)
		TownDetail.block(dd, Vector3.new(2.1, 0.25, 2.1), at(ctx, vx, ridgeY + 1.325, z), C.iron, M.Metal)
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

	-- Quality: the sheets' laps running the length of the hut, the curved trim round both ends of the
	-- arch, the door frame, sills and heads, and the stove's flue through the roof with its hat
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local r = w / 2
	local sheet = Kit.shade(C.iron, 0.88)
	for _, a in { 24, 50, 76, 104, 129, 155 } do
		local t = math.rad(a + TownDetail.jit(dd, 3))
		TownDetail.block(
			dd,
			Vector3.new(0.38, 0.14, d + 0.12),
			at(ctx, (r + 0.03) * math.cos(t), (r + 0.03) * math.sin(t), 0.5)
				* Kit.angles(0, 0, math.deg(t) - 90),
			sheet,
			M.CorrodedMetal
		)
	end
	local segments = 12
	local chord = 2 * (r + 0.07) * math.sin(math.pi / (2 * segments)) + 0.06
	for _, e in { -1, 1 } do
		for k = 0, segments - 1 do
			local t = math.pi * (k + 0.5) / segments
			-- neighbours alternate in depth, so their end faces never share a plane where they overlap
			local depth = 0.5
			local zc = 0.5 + e * (d / 2 + (if k % 2 == 0 then 0.08 else 0.11) - depth / 2)
			TownDetail.block(
				dd,
				Vector3.new(chord, 0.2, depth),
				at(ctx, (r + 0.08) * math.cos(t), (r + 0.08) * math.sin(t), zc)
					* Kit.angles(0, 0, math.deg(t) - 90),
				sheet,
				M.Metal
			)
		end
	end
	local wall = at(ctx, 0, 0, face - 0.2)
	TownDetail.door(dd, wall, 0, 2.6, 6.4, C.timber)
	for _, x in { -w / 4 - 0.6, w / 4 + 0.6 } do
		TownDetail.window(dd, wall, x, 4, 1.8, 1.8, C.timber, M.Wood)
	end
	local fx = -r * 0.45
	local roofY = math.sqrt(r * r - fx * fx)
	local flue = at(ctx, fx, roofY + 1.6, 0.5 + d * 0.22)
	TownDetail.post(dd, 4.2, 0.5, flue, C.iron, M.Metal)
	TownDetail.block(dd, Vector3.new(0.85, 0.3, 0.85), flue * CFrame.new(0, 2.25, 0), C.iron, M.Metal)
end

-- Pieces -----------------------------------------------------------------------------------------

-- Quality: a coping along a wall `len` long and `thick` through, its top at `top`, centred on (x, z);
-- `across` runs it along Z. It sits 0.1 down into the wall, so nothing standing on the wall's top
-- shares its foot's plane, and stops 0.03 short of the wall's ends.
local function coping(
	dd: TownDetail.D,
	ctx: Context,
	x: number,
	z: number,
	len: number,
	thick: number,
	top: number,
	across: boolean?
)
	local size = if across
		then Vector3.new(thick + 0.3, 0.3, len - 0.06)
		else Vector3.new(len - 0.06, 0.3, thick + 0.3)
	TownDetail.block(dd, size, at(ctx, x, top + 0.05, z), Kit.shade(C.stone, 1.08), M.Slate)
end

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

	-- Quality: capitals and bases on the pillars and the centre column, ridge tiles on both roofs and the
	-- lantern's, louvres in the lantern's four faces
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local carved = Kit.shade(C.stoneLight, 1.05)
	for _, cx in { -1, 1 } do
		for _, cz in { -1, 1 } do
			local px, pz = cx * s / 2, cz * s / 2
			local cap = 2.3 + TownDetail.jit(dd, 0.04)
			TownDetail.block(dd, Vector3.new(cap, 0.55, cap), at(ctx, px, 10.325, pz), carved, M.Limestone)
			TownDetail.block(dd, Vector3.new(2.2, 0.45, 2.2), at(ctx, px, 1.825, pz), carved, M.Limestone)
		end
	end
	TownDetail.block(dd, Vector3.new(2.6, 0.5, 2.6), at(ctx, 0, 10.35, 0), carved, M.Limestone)
	TownDetail.block(dd, Vector3.new(2.6, 0.4, 2.6), at(ctx, 0, 1.8, 0), carved, M.Limestone)
	local slate = rgb(64, 66, 70)
	TownDetail.ridge(dd, at(ctx, 0, 11.6 + ((s + 1) / 2 + 0.5) * 0.6, 0), s + 1.12, slate)
	TownDetail.ridge(dd, at(ctx, 0, 11.6 + (s + 1) / 2 * 0.6, 0) * Kit.angles(0, 90, 0), s + 1.92, slate)
	TownDetail.ridge(dd, at(ctx, 0, 20.1 + 2 * 1.2, 0), 3.12, slate)
	for turn = 0, 270, 90 do
		local faceCf = at(ctx, 0, 0, 0) * Kit.angles(0, turn, 0)
		for k = -1, 1 do
			TownDetail.block(
				dd,
				Vector3.new(2.2, 0.16, 0.34),
				faceCf * CFrame.new(0, 18.4 + k * 0.8, -1.62) * Kit.angles(-30, 0, 0),
				C.stone,
				M.Slate
			)
		end
	end
end

-- A woven twin's closed alley (Config/Woven): the brick wall across it come down. A broken pier stands at
-- each side with a ragged stub of wall, the fallen brickwork lies heaped between them in slabs and loose
-- courses, a roof joist across the heap, bramble grown through it. Long fallen, not a barricade: nothing
-- stacked, nothing tied (QUALITY-RULES 3). Its own wall of air stops anyone climbing the heap.
Builders.AlleyFall = function(ctx)
	local rng = ctx.rng
	local w = ctx.width
	local half = w / 2 - 0.8
	local brick, dark = C.brick, C.brickDark
	local function jit(a: number): number
		return rng:NextNumber(-a, a)
	end
	-- the piers, one taller, their tops broken off in steps
	local tall = if rng:NextNumber() < 0.5 then -1 else 1
	for _, sx in { -1, 1 } do
		local h = if sx == tall then rng:NextNumber(8.5, 10) else rng:NextNumber(5.2, 6.6)
		part(ctx, Vector3.new(1.8, h, 1.8), at(ctx, sx * half, h / 2, 0), dark, M.Brick, true)
		part(
			ctx,
			Vector3.new(1.1, 1.2, 1.3),
			at(ctx, sx * (half - 0.25), h + 0.5, jit(0.2)) * Kit.angles(0, 0, sx * rng:NextNumber(4, 12)),
			dark,
			M.Brick
		)
		-- the stub of wall still standing against the pier, ragged in three steps toward the gap
		local top = h - rng:NextNumber(1, 2)
		local x = sx * (half - 0.9)
		for step = 1, 3 do
			local run = rng:NextNumber(0.9, 1.4)
			local sh = top * (1 - 0.27 * (step - 1)) - jit(0.3)
			part(ctx, Vector3.new(run, sh, 0.9), at(ctx, x - sx * run / 2, sh / 2, 0), brick, M.Brick, true)
			x -= sx * run
		end
	end
	-- the heap: a mound of broken masonry spilling both ways, highest a little off the middle, built of
	-- tilted chunks (never one smooth ramp)
	local peak = rng:NextNumber(3.8, 4.8)
	local mx = jit(1)
	local rubble = Kit.shade(C.stone, 0.78)
	part(ctx, Vector3.new(w - 5.4, peak * 0.55, 3.2), at(ctx, mx * 0.5, peak * 0.27, 0), rubble, M.Slate)
	for k = 1, 8 do
		local side = if k % 2 == 0 then 1 else -1
		local along = (k - 4.5) / 4 * (w / 2 - 3) + mx * 0.5
		local height = peak * (1 - (math.abs(along - mx * 0.5) / (w / 2)) ^ 2) * rng:NextNumber(0.55, 0.9)
		part(
			ctx,
			Vector3.new(rng:NextNumber(1.8, 3), rng:NextNumber(1.2, 2), rng:NextNumber(1.6, 2.6)),
			at(ctx, along, height * 0.55, side * rng:NextNumber(0.6, 2.2))
				* Kit.angles(jit(24), jit(40), jit(22)),
			if k % 3 == 0 then Kit.shade(brick, 0.85) else Kit.shade(rubble, rng:NextNumber(0.9, 1.1)),
			if k % 3 == 0 then M.Brick else M.Slate
		)
	end
	-- slabs of the wall that came down whole, lying tilted on the heap
	for k = 1, 3 do
		local sx = (k - 2) * rng:NextNumber(2.2, 2.8) + mx
		part(
			ctx,
			Vector3.new(rng:NextNumber(2.6, 3.6), 0.9, rng:NextNumber(1.8, 2.6)),
			at(ctx, sx, peak * rng:NextNumber(0.55, 0.8), jit(1.6))
				* Kit.angles(rng:NextNumber(14, 34) * (if k % 2 == 0 then 1 else -1), jit(25), jit(18)),
			brick,
			M.Brick
		)
	end
	-- a roof joist fallen across it, one end on the ground
	part(
		ctx,
		Vector3.new(w - 3.4, 0.6, 0.7),
		at(ctx, jit(0.6), peak * 0.62, rng:NextNumber(-1.8, -0.8))
			* Kit.angles(jit(6), rng:NextNumber(8, 18), rng:NextNumber(10, 16) * tall),
		C.timber,
		M.Wood
	)
	-- bramble through the heap and at a pier's foot (sight cover is not needed: the heap is low)
	local green = rgb(50, 60, 38)
	Kit.ball(ctx.parent, rng:NextNumber(3.2, 4), at(ctx, mx - 1.5, peak - 0.6, jit(0.8)), green, {
		material = M.Grass,
		collide = false,
	})
	Kit.ball(
		ctx.parent,
		rng:NextNumber(2.4, 3),
		at(ctx, -tall * (half - 1.6), 1.1, jit(1.5)),
		Kit.shade(green, 0.9),
		{
			material = M.Grass,
			collide = false,
		}
	)
	-- the wall of air: the heap cannot be climbed (crew or Hollows), and it is solid up past any jump
	part(ctx, Vector3.new(w, 12, 2.4), at(ctx, 0, 6, 0), C.stone, M.SmoothPlastic, true, 1):AddTag(
		"StationBarrier"
	)

	-- Quality: loose bricks and stones about the heap's foot, ivy down the taller pier, a second bramble
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for _ = 1, 9 do
		local bx, bz = jit(w / 2 - 2), (if rng:NextNumber() < 0.5 then -1 else 1) * rng:NextNumber(2.2, 4.4)
		TownDetail.block(
			dd,
			Vector3.new(0.9, 0.45, 0.45),
			at(ctx, bx, 0.22, bz) * Kit.angles(jit(20), jit(180), jit(20)),
			if rng:NextNumber() < 0.6 then brick else C.stone,
			M.Brick
		)
	end
	TownDetail.block(
		dd,
		Vector3.new(0.25, 5.5, 1.4),
		at(ctx, tall * (half - 0.95), 4.2, -0.4),
		Kit.shade(green, 1.1),
		M.Grass
	)
	tag(
		Kit.ball(
			ctx.parent,
			2.2,
			at(ctx, mx + 2, peak - 1.2, 1.2),
			green,
			{ material = M.Grass, collide = false }
		)
	)
end

local function barrier(ctx: Context, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material)
	part(ctx, size, cf, color, material, true):AddTag("StationBarrier")
end

-- A churchyard: its stone wall with a gap for the gate, leaning headstones, a table tomb and two old yews.
Builders.Churchyard = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	local h = 12
	barrier(ctx, Vector3.new(w, h, 1.2), at(ctx, 0, h / 2, d / 2), C.stone, M.Slate)
	for _, sx in { -1, 1 } do
		barrier(ctx, Vector3.new(1.2, h + 0.3, d), at(ctx, sx * w / 2, (h + 0.3) / 2, 0), C.stone, M.Slate)
		barrier(
			ctx,
			Vector3.new(w / 2 - 3, h, 1.2),
			at(ctx, sx * (w / 4 + 1.5), h / 2, -d / 2),
			C.stone,
			M.Slate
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

	-- Quality: copings along the walls, gate piers with ball finials at the gap, the table tomb's plinth
	-- and corner balusters
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	coping(dd, ctx, 0, d / 2, w, 1.2, h)
	for _, sx in { -1, 1 } do
		coping(dd, ctx, sx * w / 2, 0, d, 1.2, h + 0.3, true)
		coping(dd, ctx, sx * (w / 4 + 1.5), -d / 2, w / 2 - 3, 1.2, h)
		local px = sx * 3.9
		TownDetail.block(
			dd,
			Vector3.new(1.7, h + 1.2 + TownDetail.SINK, 1.7),
			at(ctx, px, (h + 1.2 - TownDetail.SINK) / 2, -d / 2),
			C.stoneLight,
			M.Limestone
		)
		TownDetail.block(dd, Vector3.new(2, 0.35, 2), at(ctx, px, h + 1.375, -d / 2), C.stone, M.Limestone)
		tag(
			Kit.ball(
				ctx.parent,
				1.1,
				at(ctx, px, h + 2.1, -d / 2),
				C.stoneLight,
				{ material = M.Limestone, collide = false }
			)
		)
	end
	TownDetail.block(dd, Vector3.new(6.5, 0.3, 3.5), at(ctx, w / 6, 0.17, 0), C.stone, M.Limestone)
	for _, bx in { -2.85, 2.85 } do
		for _, bz in { -1.35, 1.35 } do
			TownDetail.block(
				dd,
				Vector3.new(0.4, 2.28, 0.4),
				at(ctx, w / 6 + bx, 1.46, bz),
				C.stone,
				M.Limestone
			)
		end
	end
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

	-- Quality: ridge tiles, stone copings up the gables (each pair a hair apart where they meet), strap
	-- hinges on the cart doors, dressed surrounds round the owl slits
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local roofColor = rgb(70, 66, 62)
	local run = d / 2 + 0.5
	local ridgeY = h + run * 1.05
	TownDetail.ridge(dd, at(ctx, 0, ridgeY, 0), w + 0.12, roofColor)
	for _, gx in { -1, 1 } do
		for k, gz in { -1, 1 } do
			local x = gx * (w / 2 + 0.05 + (k - 1) * 0.04)
			TownDetail.gableCoping(
				dd,
				at(ctx, x, h, gz * run).Position,
				at(ctx, x, ridgeY, 0).Position,
				1,
				0.25,
				C.stone
			)
		end
	end
	local porchZ = -d / 2 - 5.4
	TownDetail.ridge(dd, at(ctx, 0, 16, -d / 2 - 2.5) * Kit.angles(0, 90, 0), 5.92, roofColor)
	for k, gx in { -1, 1 } do
		local cz = porchZ - 0.05 - (k - 1) * 0.04
		TownDetail.gableCoping(
			dd,
			at(ctx, gx * 5, 11, cz).Position,
			at(ctx, 0, 16, cz).Position,
			1,
			0.25,
			C.stone
		)
	end
	TownDetail.straps(dd, at(ctx, 0, 0, -d / 2 - 5), 0, 7, 9, 0.3)
	for _, x in { -w / 3, w / 3 } do
		TownDetail.block(
			dd,
			Vector3.new(1.3, 3.7, 0.22),
			at(ctx, x, 9, -d / 2 - 0.11),
			C.stoneLight,
			M.Limestone
		)
	end
end

-- A duck pond: dark still water in a muddy margin, reeds in clumps.
Builders.Pond = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 3, ctx.depth - 3
	part(ctx, Vector3.new(w + 2, 0.3, d + 2), at(ctx, 0, 0.15, 0), rgb(70, 60, 46), M.Mud, true)
	local water = part(ctx, Vector3.new(w, 0.2, d), at(ctx, 0, 0.36, 0), C.water, M.Glass, true)
	water.Reflectance = 0.25
	-- Quality: a bulrush head on some of the reeds, flat stones bedded in the margin
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for _ = 1, 6 do
		local x, z = rng:NextNumber(-w / 2, w / 2), if rng:NextNumber() < 0.5 then -d / 2 else d / 2
		for k = 1, 3 do
			local reed = part(
				ctx,
				Vector3.new(0.25, rng:NextNumber(2.5, 4), 0.25),
				at(ctx, x + k * 0.5, 1.6, z) * Kit.angles(rng:NextNumber(-12, 12), 0, rng:NextNumber(-12, 12)),
				C.reed,
				M.Grass
			)
			if dd.rng:NextNumber() < 0.45 then
				TownDetail.block(
					dd,
					Vector3.new(0.32, 0.9, 0.32),
					reed.CFrame * CFrame.new(0, reed.Size.Y / 2 + 0.3, 0),
					rgb(70, 52, 38),
					M.Fabric
				)
			end
		end
	end
	for _ = 1, 5 do
		local z = (if dd.rng:NextNumber() < 0.5 then -1 else 1) * (d / 2 + 0.5)
		TownDetail.block(
			dd,
			Vector3.new(dd.rng:NextNumber(1.4, 2.2), 0.55, dd.rng:NextNumber(0.9, 1.4)),
			at(ctx, dd.rng:NextNumber(-w / 2 + 1, w / 2 - 1), 0.25, z)
				* Kit.angles(0, dd.rng:NextNumber(-25, 25), 0),
			C.stone,
			M.Slate
		)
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

	-- Quality: the cock-and-hen coping of upright stones along every wall top, gateposts, and the gate
	-- swung open into the field
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local function combers(from: CFrame, len: number)
		local t = 0.5
		local tall = dd.rng:NextNumber() < 0.5
		while t < len - 0.4 do
			local hh = (if tall then 0.82 else 0.55) + TownDetail.jit(dd, 0.06)
			TownDetail.block(
				dd,
				Vector3.new(0.5 + TownDetail.jit(dd, 0.08), hh, 1.3 + TownDetail.jit(dd, 0.1)),
				from
					* CFrame.new(t, hh / 2 - 0.12, 0)
					* Kit.angles(TownDetail.jit(dd, 4), TownDetail.jit(dd, 5), TownDetail.jit(dd, 7)),
				Kit.jitter(wall, 0.08, dd.rng:NextNumber()),
				M.Slate
			)
			t += 1.3 + TownDetail.jit(dd, 0.1)
			tall = not tall
		end
	end
	combers(at(ctx, -w / 2 + 0.4, 3.4, d / 2), w - 0.8)
	for _, sx in { -1, 1 } do
		combers(at(ctx, sx * w / 2, 3.7, -d / 2) * Kit.angles(0, -90, 0), d)
	end
	combers(at(ctx, -w / 2 + 0.4, 3.4, -d / 2), w / 2 + gap - 2.9)
	combers(at(ctx, gap + 2.5, 3.4, -d / 2), w / 2 - gap - 2.9)
	local wood = rgb(84, 70, 54)
	for _, gx in { gap - 2.18, gap + 2.18 } do
		TownDetail.block(
			dd,
			Vector3.new(0.6, 4.6 + TownDetail.SINK, 0.6),
			at(ctx, gx, (4.6 - TownDetail.SINK) / 2, -d / 2),
			wood,
			M.Wood
		)
	end
	local open = dd.rng:NextNumber(96, 112)
	local hinge = at(ctx, gap - 1.88, 0, -d / 2) * Kit.angles(0, -open, 0)
	for k = 0, 4 do
		TownDetail.block(
			dd,
			Vector3.new(3.68, 0.22, 0.14),
			hinge * CFrame.new(1.9, 0.8 + k * 0.62, 0),
			wood,
			M.Wood
		)
	end
	for _, sx in { 0.15, 3.65 } do
		TownDetail.block(dd, Vector3.new(0.3, 3, 0.2), hinge * CFrame.new(sx, 2.05, 0), wood, M.Wood)
	end
	TownDetail.bar(
		dd,
		(hinge * CFrame.new(0.3, 0.8, 0)).Position,
		(hinge * CFrame.new(3.5, 3.3, 0)).Position,
		0.1,
		wood,
		M.Wood
	)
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
	-- Quality: walings along both sides of the trestle, sleepers under the rails, lips along the chutes,
	-- iron bands and a top rim on the wagons
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for k = 1, bays, 2 do
		local x = -w / 2 + w * (k - 0.5) / bays
		local chute = part(
			ctx,
			Vector3.new(3.4, 0.4, 9),
			at(ctx, x, deck - 1.4, -8) * Kit.angles(-28, 0, 0),
			C.iron,
			M.CorrodedMetal
		)
		part(ctx, Vector3.new(4, 2.4, 3.6), at(ctx, x, deck - 0.4, -3.6), C.iron, M.CorrodedMetal)
		for _, lx in { -1.62, 1.62 } do
			TownDetail.block(
				dd,
				Vector3.new(0.2, 0.8, 8.9),
				chute.CFrame * CFrame.new(lx, 0.6, 0),
				C.iron,
				M.CorrodedMetal
			)
		end
	end
	for k = 1, 3 do
		local x = -w / 2 + w * (k + rng:NextNumber(-0.3, 0.3)) / 4
		part(ctx, Vector3.new(9, 3.4, 5.4), at(ctx, x, deck + 2.8, 0), rgb(70, 56, 44), M.WoodPlanks, true)
		part(ctx, Vector3.new(8.4, 1, 4.8), at(ctx, x, deck + 4.6, 0), C.coal, M.Slate)
		TownDetail.block(dd, Vector3.new(9.2, 0.25, 5.6), at(ctx, x, deck + 4.475, 0), C.iron, M.Metal)
		for _, bz in { -2.74, 2.74 } do
			for _, bx in { -3, 0, 3 } do
				TownDetail.block(
					dd,
					Vector3.new(0.3, 3.2, 0.08),
					at(ctx, x + bx + TownDetail.jit(dd, 0.15), deck + 2.8, bz),
					C.iron,
					M.Metal
				)
			end
		end
	end
	for _, z in { -3.8, 3.8 } do
		for _, y in { 2.4, 5.2 } do
			TownDetail.block(dd, Vector3.new(w + 0.6, 0.6, 0.4), at(ctx, 0, y, z), wood, M.Wood)
		end
	end
	local t = -w / 2 + 0.5
	while t < w / 2 - 0.5 do
		TownDetail.block(dd, Vector3.new(0.55, 0.22, 3.6), at(ctx, t, deck + 1.13, 0), wood, M.Wood)
		t += 1.6 + TownDetail.jit(dd, 0.1)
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

	-- Quality: the girders' top flanges and stiffeners, sleepers across the bridge, the timber push bar
	-- at one end, the race the wheels ran on round the pit
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local bridge = at(ctx, 0, 0, 0) * Kit.angles(0, turn, 0)
	local len = s - 1.6
	for _, z in { -2.4, 2.4 } do
		TownDetail.block(
			dd,
			Vector3.new(len - 0.2, 0.2, 1.4),
			bridge * CFrame.new(0, 2.7, z),
			C.iron,
			M.Metal
		)
		local n = math.floor(len / 2.5)
		for k = 1, n - 1 do
			TownDetail.block(
				dd,
				Vector3.new(0.2, 1.8, 0.12),
				bridge * CFrame.new(-len / 2 + len * k / n, 1.6, z + math.sign(z) * 0.56),
				C.iron,
				M.Metal
			)
		end
	end
	local t = -len / 2 + 0.6
	while t < len / 2 - 0.4 do
		TownDetail.block(
			dd,
			Vector3.new(0.5, 0.18, 4),
			bridge * CFrame.new(t, 2.59, 0),
			rgb(58, 46, 36),
			M.Wood
		)
		t += 1.5
	end
	TownDetail.bar(
		dd,
		(bridge * CFrame.new(s / 2 - 1.2, 2.2, 2.9)).Position,
		(bridge * CFrame.new(s / 2 + 3.2, 1.5, 3.4)).Position,
		0.4,
		rgb(70, 58, 46),
		M.Wood
	)
	local race = (s - 2.4) / 2 - 1.2
	local segments = 16
	for k = 0, segments - 1 do
		local a = 360 * k / segments
		TownDetail.block(
			dd,
			Vector3.new(2 * race * math.sin(math.pi / segments) * 0.97, 0.16, 0.3),
			at(ctx, 0, 0.98, 0) * Kit.angles(0, a, 0) * CFrame.new(0, 0, -race),
			C.iron,
			M.Metal
		)
	end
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

	-- Quality: stone imposts where the arches spring, a drain spout out of each pier under the deck,
	-- copings on the parapets (stopping short of the next stretch's)
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for k = 0, bays do
		local x = -length / 2 + bay * k
		TownDetail.block(
			dd,
			Vector3.new(pier + 0.4, 0.5, depth + 0.3),
			at(ctx, x, VIADUCT_H - rise - 0.25, 0),
			C.stone,
			M.Slate
		)
	end
	for k = 0, bays do
		local x = -length / 2 + bay * k
		for _, sz in { -1, 1 } do
			if dd.rng:NextNumber() < 0.7 then
				TownDetail.block(
					dd,
					Vector3.new(0.3, 0.3, 0.7),
					at(ctx, x + TownDetail.jit(dd, 0.6), VIADUCT_H - 1.4, sz * (depth / 2 + 0.3)),
					C.iron,
					M.Metal
				)
			end
		end
	end
	for _, z in { -depth / 2 + 0.4, depth / 2 - 0.4 } do
		TownDetail.block(
			dd,
			Vector3.new(length + pier, 0.35, 1.1),
			at(ctx, 0, VIADUCT_H + 6.375, z),
			C.stone,
			M.Slate
		)
	end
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

	-- Quality: granite quoins, sills and heads, a lintel over the bob wall's opening, ridge tiles and
	-- gable copings, the stack's two granite bands and its corbelled cap
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local granite = TownDetail.Color.dressing
	TownDetail.quoins(dd, at(ctx, w / 2, 0, -d / 2), h, granite)
	TownDetail.quoins(dd, at(ctx, -w / 2, 0, -d / 2) * Kit.angles(0, 90, 0), h, granite)
	for _, y in { 6, 15 } do
		TownDetail.window(dd, at(ctx, 0, 0, -d / 2), 0, y, 2.6, 4.2, granite, M.Limestone)
	end
	TownDetail.lintel(dd, at(ctx, -w / 2, 0, 0) * Kit.angles(0, 90, 0), 0, h - 4.5, 5, granite, M.Limestone)
	local ridgeY = h + w / 2 * 0.7
	TownDetail.ridge(dd, at(ctx, 0, ridgeY, 0) * Kit.angles(0, 90, 0), d + 0.92, rgb(70, 68, 66))
	for _, gz in { -1, 1 } do
		for k, gx in { -1, 1 } do
			local z = gz * (d / 2 + 0.4) + gz * (0.05 + (k - 1) * 0.04)
			TownDetail.gableCoping(
				dd,
				at(ctx, gx * w / 2, h, z).Position,
				at(ctx, 0, ridgeY, z).Position,
				1,
				0.25,
				granite
			)
		end
	end
	local stack = at(ctx, w / 2 + 1.2, 0, d / 2 - 2)
	for _, y in { 14, 28 } do
		TownDetail.post(dd, 0.5, 4.3, stack * CFrame.new(0, y, 0), granite, M.Limestone)
	end
	TownDetail.post(dd, 0.5, 4.8, stack * CFrame.new(0, 44.5, 0), C.brickDark, M.Brick)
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

	-- Quality: the incline's two rails and the tub's wheels
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local incline = Kit.between(a, b)
	for _, rx in { -0.75, 0.75 } do
		TownDetail.block(
			dd,
			Vector3.new(0.18, 0.22, (b - a).Magnitude - 0.4),
			incline * CFrame.new(rx, 0.36, 0),
			C.iron,
			M.Metal
		)
	end
	for _, wx in { -1.55, 1.55 } do
		for _, wz in { -1.2, 1.2 } do
			TownDetail.post(
				dd,
				0.2,
				0.9,
				top * CFrame.new(wx, 0.55, wz) * Kit.angles(0, 0, -90),
				C.iron,
				M.Metal
			)
		end
	end
end

-- The school's playground: a brick wall round it with railings on top, the gate gap, the swings.
Builders.Playground = function(ctx)
	local w, d = ctx.width - 1.2, ctx.depth - 1.2
	local h = 12
	barrier(ctx, Vector3.new(w, h, 1), at(ctx, 0, h / 2, d / 2), C.brick, M.Brick)
	for _, sx in { -1, 1 } do
		barrier(ctx, Vector3.new(1, h + 0.3, d), at(ctx, sx * w / 2, (h + 0.3) / 2, 0), C.brick, M.Brick)
		barrier(
			ctx,
			Vector3.new(w / 2 - 3, h, 1),
			at(ctx, sx * (w / 4 + 1.5), h / 2, -d / 2),
			C.brick,
			M.Brick
		)
	end
	part(ctx, Vector3.new(w, 2.4, 0.2), at(ctx, 0, h + 1.2, d / 2), rgb(30, 32, 32), M.Metal, false, 0.55)
	local sub = table.clone(ctx)
	sub.frame = at(ctx, -w / 5, 0, 2)
	StationDressing.build("Swings", sub :: any)
	part(ctx, Vector3.new(2, 0.3, 9), at(ctx, w / 4, 2.4, 0) * Kit.angles(-22, 0, 0), C.iron, M.Metal) -- the slide
	part(ctx, Vector3.new(0.4, 5.6, 0.4), at(ctx, w / 4, 2.8, 4.2), C.iron, M.Metal)

	-- Quality: copings on the walls, gate piers at the gap, the slide's side rails, rungs through the
	-- ladder post
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	coping(dd, ctx, 0, d / 2, w, 1, h)
	for _, sx in { -1, 1 } do
		coping(dd, ctx, sx * w / 2, 0, d, 1, h + 0.3, true)
		coping(dd, ctx, sx * (w / 4 + 1.5), -d / 2, w / 2 - 3, 1, h)
		local px = sx * 3.8
		TownDetail.block(
			dd,
			Vector3.new(1.5, h + 1 + TownDetail.SINK, 1.4),
			at(ctx, px, (h + 1 - TownDetail.SINK) / 2, -d / 2),
			C.brickDark,
			M.Brick
		)
		TownDetail.block(dd, Vector3.new(1.8, 0.3, 1.7), at(ctx, px, h + 1.15, -d / 2), C.stone, M.Slate)
	end
	local slide = at(ctx, w / 4, 2.4, 0) * Kit.angles(-22, 0, 0)
	for _, rx in { -0.95, 0.95 } do
		TownDetail.block(dd, Vector3.new(0.15, 0.5, 8.9), slide * CFrame.new(rx, 0.35, 0), C.iron, M.Metal)
	end
	for k = 1, 5 do
		TownDetail.block(dd, Vector3.new(1.4, 0.14, 0.14), at(ctx, w / 4, k * 0.9, 4.2), C.iron, M.Metal)
	end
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

	-- Quality: boards edging the beds, the shed's door and window, its gutter running into a water butt
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	local board = rgb(96, 84, 66)
	for k = 1, strips do
		local x = -w / 2 + w * (k - 0.5) / strips
		local bw, bd = w / strips - 3, d - 6
		for _, sx in { -1, 1 } do
			TownDetail.block(
				dd,
				Vector3.new(0.16, 0.6, bd - 0.1),
				at(ctx, x + sx * (bw / 2 + 0.08), 0.32, 0),
				board,
				M.Wood
			)
		end
		for _, sz in { -1, 1 } do
			TownDetail.block(
				dd,
				Vector3.new(bw + 0.32, 0.6, 0.16),
				at(ctx, x, 0.32, sz * (bd / 2 + 0.08)),
				board,
				M.Wood
			)
		end
	end
	local sx = w / 2 - 5.1
	local shed = at(ctx, 0, 0, d / 2 - 4.3 - 2.5)
	TownDetail.block(
		dd,
		Vector3.new(2.2, 5.6, 0.2),
		shed * CFrame.new(sx - 1.2, 2.8, -0.1),
		rgb(62, 58, 48),
		M.WoodPlanks
	)
	TownDetail.straps(dd, shed, sx - 1.2, 2.2, 5.6, 0.2)
	TownDetail.block(
		dd,
		Vector3.new(1.5, 1.3, 0.15),
		shed * CFrame.new(sx + 1.5, 4.4, -0.075),
		C.dark,
		M.Glass
	)
	TownDetail.sill(dd, shed, sx + 1.5, 3.75, 1.5, C.timber, M.Wood)
	TownDetail.gutter(dd, shed, sx - 3.1, sx + 3.1, 7, 0.3)
	local butt = shed * CFrame.new(sx + 2.2, 0, -0.9)
	TownDetail.post(
		dd,
		2.6 + TownDetail.SINK,
		1.5,
		butt * CFrame.new(0, (2.6 - TownDetail.SINK) / 2, 0),
		rgb(64, 52, 40),
		M.Wood
	)
	for _, y in { 0.6, 2 } do
		TownDetail.post(dd, 0.12, 1.54, butt * CFrame.new(0, y, 0), C.iron, M.Metal)
	end
	TownDetail.block(
		dd,
		Vector3.new(0.34, 4.2, 0.34),
		shed * CFrame.new(sx + 2.2, 4.5, -0.525),
		C.iron,
		M.Metal
	)
end

-- The walled kitchen garden: a high brick wall, the doorway, beds, and the lean-to glasshouse against the
-- back wall with its glass mostly gone.
Builders.WalledGarden = function(ctx)
	local rng = ctx.rng
	local w, d = ctx.width - 1.4, ctx.depth - 1.4
	local h = 12
	barrier(ctx, Vector3.new(w, h, 1.4), at(ctx, 0, h / 2, d / 2), C.brick, M.Brick)
	for _, sx in { -1, 1 } do
		barrier(ctx, Vector3.new(1.4, h + 0.4, d), at(ctx, sx * w / 2, (h + 0.4) / 2, 0), C.brick, M.Brick)
		barrier(
			ctx,
			Vector3.new(w / 2 - 2.5, h, 1.4),
			at(ctx, sx * (w / 4 + 1.25), h / 2, -d / 2),
			C.brick,
			M.Brick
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

	-- Quality: copings on the side and front walls, a brick head over the doorway, the glasshouse's
	-- purlins and the coping on its low wall
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for _, sx in { -1, 1 } do
		TownDetail.block(
			dd,
			Vector3.new(1.8, 0.35, d - 0.98),
			at(ctx, sx * w / 2, h + 0.475, -0.46),
			Kit.shade(C.stone, 1.08),
			M.Slate
		)
		coping(dd, ctx, sx * (w / 4 + 1.25), -d / 2, w / 2 - 2.5, 1.4, h)
	end
	TownDetail.block(
		dd,
		Vector3.new(6.2, 1.3, 1.6),
		at(ctx, 0, h - 0.7, -d / 2),
		Kit.shade(C.brick, 0.9),
		M.Brick
	)
	local lo, hi = at(ctx, 0, 2.4, d / 2 - 9).Position, at(ctx, 0, h, d / 2 - 0.8).Position
	for _, f in { 0.36, 0.7 } do
		local p = lo:Lerp(hi, f) + Vector3.new(0, 0.2, 0)
		TownDetail.block(
			dd,
			Vector3.new(gw - 0.1, 0.2, 0.2),
			CFrame.new(p) * ctx.frame.Rotation,
			C.iron,
			M.Metal
		)
	end
	TownDetail.block(
		dd,
		Vector3.new(gw + 0.2, 0.3, 1.2),
		at(ctx, 0, 2.45, d / 2 - 9),
		Kit.shade(C.brick, 0.85),
		M.Brick
	)
end

-- Props ------------------------------------------------------------------------------------------

-- A dead street lamp at a street's edge (owner 2026-12-04: "no powerlines, instead just make them lamp posts
-- with shattered lamps"): a cast-iron column on a plinth, a swan-neck arm over the street, the lantern's
-- frame hanging dark with its panes smashed out, a few shards left in the corners. No light, no wires.
-- The column collides.
Builders.LampPost = function(ctx)
	local rng = ctx.rng
	local base = ctx.frame * Kit.angles(rng:NextNumber(-2.5, 2.5), 0, rng:NextNumber(-2, 2))
	local iron = C.iron
	local h = 12
	Kit.post(ctx.parent, 1.4, 1.1, base * CFrame.new(0, 0.7, 0), iron, { material = M.Metal, collide = true })
	Kit.post(
		ctx.parent,
		h - 0.2,
		0.42,
		base * CFrame.new(0, (h + 0.2) / 2, 0), -- foot inside the base, not flush with its underside
		iron,
		{ material = M.Metal, collide = true }
	)
	-- the arm reaches out over the street (local +X), the lantern hangs from its end
	part(ctx, Vector3.new(2.2, 0.2, 0.2), base * CFrame.new(1.1, h - 0.3, 0), iron, M.Metal)
	part(
		ctx,
		Vector3.new(0.14, 0.9, 0.14),
		base * CFrame.new(1.2, h - 0.85, 0) * Kit.angles(0, 0, 40),
		iron,
		M.Metal
	)
	local lamp = base * CFrame.new(2.1, h - 1.25, 0)
	-- the lantern's cap and floor, its four corner bars; the panes between them are gone
	part(ctx, Vector3.new(1.0, 0.22, 1.0), lamp * CFrame.new(0, 0.62, 0), iron, M.Metal)
	part(ctx, Vector3.new(0.8, 0.14, 0.8), lamp * CFrame.new(0, -0.55, 0), iron, M.Metal)
	-- Quality: the corner bars, and a few shards of glass still caught in the frame
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for _, c in { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
		TownDetail.block(
			dd,
			Vector3.new(0.08, 1.1, 0.08),
			lamp * CFrame.new(c[1] * 0.38, 0.03, c[2] * 0.38),
			iron,
			M.Metal
		)
	end
	for k = 1, 2 do
		local sx = if rng:NextNumber() < 0.5 then -1 else 1
		TownDetail.block(
			dd,
			Vector3.new(0.04, rng:NextNumber(0.25, 0.45), rng:NextNumber(0.18, 0.3)),
			lamp
				* CFrame.new(sx * 0.38, (k - 1.5) * 0.5, rng:NextNumber(-0.15, 0.15))
				* Kit.angles(rng:NextNumber(-12, 12), 0, 0),
			rgb(52, 58, 56),
			M.Glass
		)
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
	-- Quality: the parapets' copings
	local dd = TownDetail.new(ctx.parent, ctx.frame)
	for _, z in { -depth / 2 + 0.4, depth / 2 - 0.4 } do
		TownDetail.block(
			dd,
			Vector3.new(inner - 0.4, 0.35, 1.1),
			at(ctx, 0, VIADUCT_H + 6.375, z),
			C.stone,
			M.Slate
		)
	end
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

--!strict
--[[
	The Quality build's fittings on the town plan's buildings, pieces and trees (Builders/TownKit,
	Builders/TreeVariety): gutters and downpipes, sills and lintels, string courses, door frames and
	steps, chimney pots, ridge tiles, lead flashing, copings, strap hinges, quoins.

	Every part made here is tagged "Detail" (Controllers/DetailController takes it out under the
	Performance setting) and never collides: the Performance build plays exactly the same.

	The fittings draw from their own Random, seeded by where the building stands, never from the
	builder's rng: the passed Performance layout takes the same draws with or without them.

	Most helpers work in a wall's face frame: its origin on the wall plane at ground level, local -Z
	pointing out of the wall, local X along it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(ReplicatedStorage.Shared.Visual.Kit)

local rgb = Color3.fromRGB
local M = Enum.Material

local TownDetail = {}

export type D = { parent: Instance, rng: Random }

TownDetail.Color = {
	iron = rgb(40, 42, 42), -- painted cast iron gone dull
	lead = rgb(84, 88, 92),
	dressing = rgb(156, 148, 134), -- dressed stone
	pot = rgb(146, 84, 58), -- terracotta
	potDark = rgb(110, 66, 50),
	timber = rgb(52, 40, 32),
	paint = rgb(46, 54, 50), -- old green shop paint
	porcelain = rgb(150, 142, 124),
}

-- A part taller than this casts a shadow; the small fittings under it do not.
local SHADOW_OVER = 1.2
-- Mortar joint left between stacked quoins: their faces never share an edge.
local JOINT = 0.08
-- Fittings standing on the ground sink this far into it: their feet never share the ground's plane with
-- another prop's foot.
TownDetail.SINK = 0.05
-- Seed spread: positions a few studs apart give unrelated draws.
local SEED_X, SEED_Y, SEED_Z = 7.31, 3.17, 13.73
local SEED_MOD = 2147483629

function TownDetail.new(parent: Instance, frame: CFrame): D
	local p = frame.Position
	local seed = math.floor(math.abs(p.X * SEED_X + p.Y * SEED_Y + p.Z * SEED_Z) * 100) % SEED_MOD
	return { parent = parent, rng = Random.new(seed) }
end

local function tag(p: BasePart): BasePart
	p:AddTag("Detail")
	return p
end

local function shadowFor(size: Vector3): boolean
	return math.max(size.X, size.Y, size.Z) > SHADOW_OVER
end

function TownDetail.block(d: D, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return tag(Kit.block(d.parent, size, cf, color, {
		material = material or M.SmoothPlastic,
		collide = false,
		shadow = shadowFor(size),
	}))
end

function TownDetail.wedge(d: D, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	return tag(Kit.wedge(d.parent, size, cf, color, {
		material = material or M.SmoothPlastic,
		collide = false,
		shadow = shadowFor(size),
	}))
end

-- An upright cylinder centred on `cf`.
function TownDetail.post(
	d: D,
	height: number,
	diameter: number,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?
): BasePart
	return tag(Kit.post(d.parent, height, diameter, cf, color, {
		material = material or M.SmoothPlastic,
		collide = false,
		shadow = false,
	}))
end

-- A square bar `thick` across from `a` to `b`.
function TownDetail.bar(
	d: D,
	a: Vector3,
	b: Vector3,
	thick: number,
	color: Color3,
	material: Enum.Material?
): BasePart
	return TownDetail.block(
		d,
		Vector3.new(thick, thick, (b - a).Magnitude),
		Kit.between(a, b),
		color,
		material
	)
end

-- A small signed wobble: no two fittings set out exactly alike.
function TownDetail.jit(d: D, amount: number): number
	return d.rng:NextNumber(-amount, amount)
end

-- Walls ------------------------------------------------------------------------------------------

-- A gutter along an eave `overhang` out from the wall, its top under the roof's edge at `eaveY`,
-- from x0 to x1, falling slightly toward its outlet.
function TownDetail.gutter(d: D, face: CFrame, x0: number, x1: number, eaveY: number, overhang: number)
	local len = x1 - x0
	if len < 1 then
		return
	end
	local fall = d.rng:NextNumber(0.25, 0.6) * (if d.rng:NextNumber() < 0.5 then -1 else 1)
	TownDetail.block(
		d,
		Vector3.new(len, 0.4, 0.45),
		face * CFrame.new((x0 + x1) / 2, eaveY - 0.22, -overhang - 0.225) * Kit.angles(0, 0, fall),
		TownDetail.Color.iron,
		M.Metal
	)
end

-- A downpipe from a gutter's outlet at `topY` to the ground, `standoff` out from the wall: the hopper
-- head, the brackets holding it to the wall (kept off the storey lines at multiples of 9) and the shoe.
-- `bare`: a pipe standing clear of any wall (a veranda's), no brackets.
function TownDetail.downpipe(d: D, face: CFrame, x: number, topY: number, standoff: number, bare: boolean?)
	local iron = TownDetail.Color.iron
	local bottom = 0.5
	local len = topY - 0.5 - bottom
	if len < 2 then
		return
	end
	TownDetail.block(
		d,
		Vector3.new(0.34, len, 0.34),
		face * CFrame.new(x, bottom + len / 2, -standoff),
		iron,
		M.Metal
	)
	TownDetail.block(
		d,
		Vector3.new(0.62 + TownDetail.jit(d, 0.04), 0.55, 0.58),
		face * CFrame.new(x, topY - 0.3, -standoff),
		iron,
		M.Metal
	)
	local y = 3.8 + TownDetail.jit(d, 0.4)
	while not bare and y < topY - 1.5 do
		TownDetail.block(
			d,
			Vector3.new(0.5, 0.12, standoff + 0.05),
			-- rolled a shade, so its faces never share a plane with the quoins it can reach past
			face * CFrame.new(x, y, -standoff / 2) * Kit.angles(0, 0, 2),
			iron,
			M.Metal
		)
		y += 9
	end
	TownDetail.block(
		d,
		Vector3.new(0.4, 0.34, 0.7), -- a shade wider than the pipe: no side shared with it
		-- turned a few degrees, so it shares no plane with a street prop beside it
		face * CFrame.new(x, bottom + 0.05, -standoff - 0.25) * Kit.angles(-32, TownDetail.jit(d, 4) + 3, 0),
		iron,
		M.Metal
	)
end

-- A sill under an opening `w` wide whose foot is at `y` (the opening stands 0.3 proud of the wall),
-- weathered to fall a few degrees outward.
function TownDetail.sill(
	d: D,
	face: CFrame,
	x: number,
	y: number,
	w: number,
	color: Color3,
	material: Enum.Material?
)
	local width = w + 0.5 + TownDetail.jit(d, 0.08)
	TownDetail.block(
		d,
		Vector3.new(width, 0.3, 0.66),
		face
			* CFrame.new(x + TownDetail.jit(d, 0.05), y - 0.16, -0.33)
			* Kit.angles(-d.rng:NextNumber(2, 5), 0, 0),
		color,
		material or M.Limestone
	)
end

-- A lintel over an opening `w` wide whose head is at `y`.
function TownDetail.lintel(
	d: D,
	face: CFrame,
	x: number,
	y: number,
	w: number,
	color: Color3,
	material: Enum.Material?
)
	TownDetail.block(
		d,
		Vector3.new(w + 0.6 + TownDetail.jit(d, 0.08), 0.46, 0.4),
		face * CFrame.new(x + TownDetail.jit(d, 0.04), y + 0.23, -0.2),
		color,
		material or M.Limestone
	)
end

-- A sill and lintel round one window.
function TownDetail.window(
	d: D,
	face: CFrame,
	x: number,
	y: number,
	w: number,
	h: number,
	color: Color3,
	material: Enum.Material?
)
	TownDetail.sill(d, face, x, y - h / 2, w, color, material)
	TownDetail.lintel(d, face, x, y + h / 2, w, color, material)
end

-- A band course across a wall from x0 to x1 at height `y`.
function TownDetail.course(
	d: D,
	face: CFrame,
	x0: number,
	x1: number,
	y: number,
	color: Color3,
	material: Enum.Material?
)
	TownDetail.block(
		d,
		Vector3.new(x1 - x0, 0.38, 0.22),
		face * CFrame.new((x0 + x1) / 2, y, -0.11),
		color,
		material or M.Brick
	)
end

-- The frame round a door `w` wide and `h` high (the door 0.3 proud of the wall): two jambs, the
-- head, and a worn stone step at its foot.
-- No `stone`: no step (the door stands on a slab already).
function TownDetail.door(d: D, face: CFrame, x: number, w: number, h: number, color: Color3, stone: Color3?)
	local jamb = 0.34
	local step = 0.4
	for side = -1, 1, 2 do
		TownDetail.block(
			d,
			Vector3.new(jamb, h - step, 0.46),
			face * CFrame.new(x + side * (w / 2 + jamb / 2), step + (h - step) / 2, -0.23),
			color,
			M.Wood
		)
	end
	TownDetail.block(
		d,
		Vector3.new(w + jamb * 2 + 0.2, 0.42, 0.52),
		face * CFrame.new(x, h + 0.21, -0.26),
		color,
		M.Wood
	)
	if not stone then
		return
	end
	TownDetail.block(
		d,
		Vector3.new(w + 0.8 + TownDetail.jit(d, 0.1), step + TownDetail.SINK, 0.95),
		face
			* CFrame.new(x + TownDetail.jit(d, 0.06), (step - TownDetail.SINK) / 2, -0.475)
			* Kit.angles(0, TownDetail.jit(d, 1.2), 0),
		stone,
		M.Slate
	)
end

-- Iron strap hinges across a plank door `w` wide and `h` high (its front `front` out from the wall),
-- hung from its left edge; a wide door gets a meeting batten down the middle.
function TownDetail.straps(d: D, face: CFrame, x: number, w: number, h: number, front: number)
	local iron = TownDetail.Color.iron
	local n = if h > 7 then 3 else 2
	for k = 1, n do
		local y = h * (k - 0.5) / n + TownDetail.jit(d, 0.15)
		local len = math.min(w * 0.42, 3.2) + TownDetail.jit(d, 0.15)
		TownDetail.block(
			d,
			Vector3.new(len, 0.24, 0.08),
			face * CFrame.new(x - w / 2 + 0.3 + len / 2, y, -front - 0.04),
			iron,
			M.Metal
		)
		if w > 5 then
			TownDetail.block(
				d,
				Vector3.new(len, 0.24, 0.08),
				face * CFrame.new(x + w / 2 - 0.3 - len / 2, y + TownDetail.jit(d, 0.1), -front - 0.04),
				iron,
				M.Metal
			)
		end
	end
	if w > 5 then
		TownDetail.block(
			d,
			Vector3.new(0.3, h - 0.4, 0.1),
			face * CFrame.new(x, h / 2, -front - 0.05),
			TownDetail.Color.timber,
			M.Wood
		)
	end
end

-- Dressed quoins up a wall's corner: `cf` at the corner's foot, local -Z out of the face, local +X
-- out of the side; long and short stones in turn, a mortar joint between them.
function TownDetail.quoins(d: D, cf: CFrame, height: number, color: Color3)
	local y = 0.3
	local long = d.rng:NextNumber() < 0.5
	while y < height - 1 do
		local h = 0.86 + TownDetail.jit(d, 0.05)
		local along = (if long then 1.5 else 0.95) + TownDetail.jit(d, 0.06)
		local proud = 0.12
		TownDetail.block(
			d,
			Vector3.new(along, h, along),
			cf * CFrame.new(proud - along / 2, y + h / 2, -proud + along / 2),
			color,
			M.Limestone
		)
		y += h + JOINT
		long = not long
	end
end

-- Roofs ------------------------------------------------------------------------------------------

-- Ridge tiles along a ridge: `cf` at the ridge's middle, local X along it. A thatched ridge gets a
-- thick rounded roll instead.
function TownDetail.ridge(d: D, cf: CFrame, length: number, color: Color3, thatch: boolean?)
	if thatch then
		TownDetail.block(
			d,
			Vector3.new(length, 0.9, 1.3),
			cf * CFrame.new(0, 0.2, 0),
			Kit.shade(color, 0.86),
			M.Fabric
		)
		return
	end
	TownDetail.block(
		d,
		Vector3.new(length, 0.52, 0.52),
		cf * CFrame.new(0, 0.05, 0) * Kit.angles(45, 0, 0),
		Kit.shade(color, 0.8),
		M.Slate
	)
end

-- The top of a chimney stack `sx` by `sz`, `cf` at the middle of its top face: the oversailing
-- course and a row of pots along its length, one now and then cracked short.
function TownDetail.chimneyTop(d: D, cf: CFrame, sx: number, sz: number, brick: Color3)
	TownDetail.block(
		d,
		Vector3.new(sx + 0.36, 0.34, sz + 0.36),
		cf * CFrame.new(0, -0.5, 0),
		Kit.shade(brick, 0.92),
		M.Brick
	)
	local along = if sz >= sx then Vector3.zAxis else Vector3.xAxis
	local span = math.max(sx, sz)
	local count = math.clamp(math.floor(span / 0.85), 1, 3)
	if count > 1 and d.rng:NextNumber() < 0.3 then
		count -= 1
	end
	for k = 1, count do
		local off = (k - (count + 1) / 2) * (span / (count + 0.4)) + TownDetail.jit(d, 0.05)
		local h = d.rng:NextNumber(1.1, 1.6)
		if d.rng:NextNumber() < 0.12 then
			h *= 0.45
		end
		local pos = cf
			* CFrame.new(along * off + Vector3.new(TownDetail.jit(d, 0.04), h / 2, TownDetail.jit(d, 0.04)))
		local color = if d.rng:NextNumber() < 0.3 then TownDetail.Color.potDark else TownDetail.Color.pot
		TownDetail.post(
			d,
			h,
			0.6 + TownDetail.jit(d, 0.05),
			pos * Kit.angles(0, d.rng:NextNumber(0, 30), 0),
			color,
			M.Slate
		)
	end
end

-- The lead apron where a stack `sx` by `sz` comes through the roof: a collar a little proud of the
-- stack, its foot just under the lowest roof line at `lowY` (`cf` at the stack's centre at ground).
function TownDetail.flashing(d: D, cf: CFrame, sx: number, sz: number, lowY: number)
	TownDetail.block(
		d,
		Vector3.new(sx + 0.14, 0.62, sz + 0.14),
		cf * CFrame.new(0, lowY + 0.16, 0),
		TownDetail.Color.lead,
		M.Metal
	)
end

-- A coping along a roof's sloping gable edge from the eave point `a` to the ridge point `b`, lifted
-- `lift` above the slope, `wide` across.
function TownDetail.gableCoping(d: D, a: Vector3, b: Vector3, wide: number, lift: number, color: Color3)
	local up = Vector3.new(0, lift, 0)
	local cf = Kit.between(a + up, b + up)
	TownDetail.block(d, Vector3.new(wide, 0.42, (b - a).Magnitude + 0.3), cf, color, M.Slate)
end

return TownDetail

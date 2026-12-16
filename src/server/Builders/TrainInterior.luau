--!strict
--[[
	What makes the train a place to ride in: TrainBuilder puts up the shell (walls,
	linings, windows, ceilings, racks), this furnishes it, in the same train space (x along
	the track, +X the locomotive, y = 0 the floor, +Z the platform side).

	  Crew saloon  bays of facing velvet window seats (one each, every one sittable)
	               round wall tables with lamps, paintings of the
	               line on the end walls
	  Guard's van  a pot-bellied stove, a wing chair on a rug, the guard's
	               cat asleep on a cushion, a bunk, the guard's desk and lamp, a lantern
	  Workshop     a lathe, a stool at the
	               bench and a lamp over it
	  Footplate    the furnace: a firebox front with its fire-hole doors swung open on the
	               fire, flames and sparks, the gauges, water glasses, regulator and
	               reverser, the crew's seats, spilt coal and a shovel

	Each car hangs its name from the ceiling; outside, each carries its name on a board
	along the cant rail and the engine carries hers on a brass plate.

	Seats are Seat parts (Kit.seat) that TrainService puts a Sit prompt on. Parts that
	touch or cross are given distinct planes, so no two visible faces ever share one.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(ReplicatedStorage.Shared.Visual.Kit)
local GasFlame = require(ReplicatedStorage.Shared.Visual.GasFlame)
local PropMeshes = require(script.Parent.PropMeshes)
local InteriorLight = require(ReplicatedStorage.Shared.Config.InteriorLight)
local Paintings = require(ReplicatedStorage.Shared.Config.Paintings)
local InteriorDress = require(script.Parent.InteriorDress)
local Lettering = require(script.Parent.Lettering)
local SignArt = require(script.Parent.SignArt)
local IL = InteriorLight

export type Dims = {
	lineIn: number, -- inner face of the side linings (|z|)
	ceiling: number, -- underside of the ceiling lining
	doorTop: number,
	ceilingAt: (x: number, z: number) -> number, -- what a hanging fitting hangs from: the ceiling or, under its opening, the clerestory roof
}

export type Furnished = {
	seats: { Seat },
	chest: BasePart, -- the crew chest's prompt volume (Services/TrainService)
	bell: BasePart,
}

local TrainInterior = {}

local rgb = Color3.fromRGB
local M = Enum.Material

local C = {
	woodDark = rgb(74, 46, 30),
	wood = rgb(110, 76, 50),
	polish = rgb(96, 58, 36),
	velvet = rgb(86, 24, 30), -- oxblood moquette
	velvetGreen = rgb(54, 86, 66),
	linen = rgb(36, 74, 70), -- teal antimacassars, plain
	brass = rgb(164, 130, 74), -- aged, matching the carriage trim
	iron = rgb(44, 44, 48),
	ironLight = rgb(70, 70, 74),
	shade = rgb(34, 92, 70), -- green glass, as on a banker's lamp
	warm = rgb(255, 206, 150),
	interiorWarm = rgb(255, 190, 120),
	fire = rgb(255, 120, 40),
	ember = rgb(255, 170, 70),
	coal = rgb(28, 27, 26),
	enamelWhite = rgb(208, 224, 234), -- enamel lettering and dial faces: a cold white, never cream
	card = rgb(182, 198, 192), -- the company's grey-green card stock (tickets, ledgers)
	pillow = rgb(176, 186, 192),
	ticking = rgb(126, 140, 152),
	gilt = rgb(206, 168, 92),
	board = rgb(30, 28, 28),
	leather = rgb(96, 58, 40),
	copper = rgb(176, 102, 62),
	brick = rgb(128, 52, 40),
	rug = rgb(120, 36, 34),
	rugGold = rgb(176, 132, 62),
	ginger = rgb(198, 122, 62),
	gingerDark = rgb(146, 82, 40),
	navy = rgb(36, 42, 64),
	teapot = rgb(84, 50, 34), -- a brown betty
	porcelain = rgb(206, 220, 228), -- cold white, as on the enamel
	darn = rgb(100, 32, 36), -- a near match for the moquette, a shade off
	worn = rgb(124, 64, 58), -- the runner trodden thin, its pile gone pale
}

local BOARD_FONT = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)
local PLATE_FONT = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold)

-- Lettering on one face of a part.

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
local function letter(
	part: BasePart,
	face: Enum.NormalId,
	text: string,
	color: Color3,
	font: Font,
	canvas: Vector2,
	light: number
)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.CanvasSize = canvas
	gui.LightInfluence = light
	gui.Parent = part
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(0.9, 0.74)
	label.Position = UDim2.fromScale(0.05, 0.13)
	label.FontFace = font
	label.Text = text
	label.TextColor3 = color
	label.TextScaled = true
	label.Parent = gui
end

-- A little oil painting of the line, laid out on a 240 x 180 grid and drawn at PAINT_SCALE: a
-- three-tone sky with streaked clouds and stars (or a skein of birds), the sun or a cratered moon
-- in its halo, two ranges of peaks (the far one snow-capped, the near one lit along a flank), a
-- lake with the orb's light broken on it, a stone viaduct with a train crossing it under its own
-- smoke, and in front pines, a semaphore signal and telegraph poles strung with sagging wires,
-- all under a warm varnish that darkens to the edges. Returns the painting's title.
local PAINT_SCALE = 2
local PAINTINGS = {
	{
		title = "DUSK AT THE VIADUCT",
		top = rgb(78, 48, 92),
		mid = rgb(226, 116, 78),
		horizon = rgb(252, 198, 124),
		peaks = rgb(116, 66, 90),
		land = rgb(32, 22, 30),
		water = rgb(140, 76, 88),
		orb = rgb(255, 224, 156),
		orbY = 96,
		orbSize = 28,
		moon = false,
		lamps = true,
	},
	{
		title = "THE HIGH LINE AT NOON",
		top = rgb(78, 132, 178),
		mid = rgb(150, 192, 214),
		horizon = rgb(240, 226, 192),
		peaks = rgb(108, 132, 158),
		land = rgb(38, 60, 44),
		water = rgb(86, 136, 162),
		orb = rgb(255, 246, 214),
		orbY = 30,
		orbSize = 18,
		moon = false,
		lamps = false,
	},
	{
		title = "UNDER THE AMBER MOON",
		top = rgb(10, 12, 30),
		mid = rgb(38, 32, 66),
		horizon = rgb(108, 58, 74),
		peaks = rgb(42, 36, 64),
		land = rgb(9, 9, 15),
		water = rgb(32, 28, 54),
		orb = rgb(240, 136, 76),
		orbY = 44,
		orbSize = 24,
		moon = true,
		lamps = true,
	},
	{
		title = "LAST LIGHT OVER THE PASS",
		top = rgb(36, 46, 78),
		mid = rgb(102, 100, 138),
		horizon = rgb(204, 166, 166),
		peaks = rgb(80, 82, 112),
		land = rgb(22, 26, 28),
		water = rgb(88, 88, 120),
		orb = rgb(244, 236, 218),
		orbY = 38,
		orbSize = 18,
		moon = true,
		lamps = true,
	},
}

local function paint(canvas: BasePart, face: Enum.NormalId, style: number): string
	local index = (style - 1) % #PAINTINGS + 1
	local spec = PAINTINGS[index]
	-- the rendered oil painting (Config/Paintings) once uploaded; the drawn one until then
	local image = Paintings.Train[index]
	if image and image ~= 0 then
		local decal = Instance.new("Decal")
		decal.Name = "Oil"
		decal.Face = face
		decal.Texture = `rbxassetid://{image}`
		decal.Parent = canvas
		return spec.title
	end
	local surface = Instance.new("SurfaceGui")
	surface.Face = face
	surface.CanvasSize = Vector2.new(240, 180) * PAINT_SCALE
	surface.LightInfluence = 1
	surface.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	surface.Parent = canvas
	-- a CanvasGroup clips everything to the canvas: turned peaks and wires ran past the frame (owner,
	-- stage 4 round 2), as rotated frames ignore ClipsDescendants
	local gui = Instance.new("CanvasGroup")
	gui.Name = "Canvas"
	gui.Size = UDim2.fromScale(1, 1)
	gui.BackgroundTransparency = 1
	gui.BorderSizePixel = 0
	gui.Parent = surface
	-- the same brushwork for the same style every time (Park-Miller)
	local seed = style * 48271 % 2147483647
	local function rand(): number
		seed = seed * 16807 % 2147483647
		return seed / 2147483647
	end
	local function shape(
		x: number,
		y: number,
		w: number,
		h: number,
		color: Color3,
		z: number,
		alpha: number?
	): Frame
		local f = Instance.new("Frame")
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Position = UDim2.fromOffset(x * PAINT_SCALE, y * PAINT_SCALE)
		f.Size = UDim2.fromOffset(w * PAINT_SCALE, h * PAINT_SCALE)
		f.BackgroundColor3 = color
		f.BackgroundTransparency = alpha or 0
		f.BorderSizePixel = 0
		f.ZIndex = z
		f.Parent = gui
		return f
	end
	local function round(f: Frame): Frame
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = f
		return f
	end
	local function dot(x: number, y: number, d: number, color: Color3, z: number, alpha: number?): Frame
		return round(shape(x, y, d, d, color, z, alpha))
	end
	local function line(
		x0: number,
		y0: number,
		x1: number,
		y1: number,
		thick: number,
		color: Color3,
		z: number,
		alpha: number?
	)
		local dx, dy = x1 - x0, y1 - y0
		local f = shape((x0 + x1) / 2, (y0 + y1) / 2, math.sqrt(dx * dx + dy * dy), thick, color, z, alpha)
		f.Rotation = math.deg(math.atan2(dy, dx))
	end
	-- a summit: a square turned on its corner, its top `size * 0.7071` above `y`
	local function peak(x: number, y: number, size: number, color: Color3, z: number, alpha: number?)
		shape(x, y, size, size, color, z, alpha).Rotation = 45
	end
	local function gradient(f: Frame, rotation: number, color: ColorSequence?, alpha: NumberSequence?)
		local g = Instance.new("UIGradient")
		g.Rotation = rotation
		if color then
			g.Color = color
		end
		if alpha then
			g.Transparency = alpha
		end
		g.Parent = f
	end
	local white = Color3.new(1, 1, 1)
	local black = Color3.new(0, 0, 0)
	local HORIZON = 112 -- the lake's far shore
	local DECK = 103 -- the viaduct's rail level

	-- the sky, the stars or the birds
	gradient(
		shape(120, 90, 240, 180, white, 1),
		90,
		ColorSequence.new({
			ColorSequenceKeypoint.new(0, spec.top),
			ColorSequenceKeypoint.new(0.4, spec.mid),
			ColorSequenceKeypoint.new(HORIZON / 180, spec.horizon),
			ColorSequenceKeypoint.new(1, spec.horizon),
		})
	)
	local ox, oy, od = 172, spec.orbY, spec.orbSize
	if spec.moon then
		for _ = 1, 24 do
			local x, y = 4 + rand() * 232, 4 + rand() * 70
			local d = if rand() > 0.82 then 1.6 else 1
			if (x - ox) ^ 2 + (y - oy) ^ 2 > (od * 1.3) ^ 2 then
				dot(x, y, d, white, 2, 0.15 + rand() * 0.5)
			end
		end
	else
		local ink = spec.land:Lerp(spec.mid, 0.25)
		for i = 1, 4 do
			local bx, by = 46 + i * 9 + rand() * 6, 34 + i * 3 + rand() * 4
			line(bx - 2.6, by - 1.4, bx, by, 0.8, ink, 6)
			line(bx, by, bx + 2.6, by - 1.4, 0.8, ink, 6)
		end
	end
	-- the orb in its halo; the moon gets her seas
	for i, k in { 2.8, 2.0, 1.45 } do
		dot(ox, oy, od * k, spec.orb, 3, ({ 0.9, 0.82, 0.68 })[i])
	end
	dot(ox, oy, od, spec.orb, 4)
	if spec.moon then
		local sea = spec.orb:Lerp(black, 0.22)
		for _, c in { { -0.2, -0.14, 0.24 }, { 0.17, 0.1, 0.18 }, { -0.06, 0.24, 0.13 }, { 0.22, -0.2, 0.1 } } do
			dot(ox + c[1] * od, oy + c[2] * od, c[3] * od, sea, 5, 0.45)
		end
	end
	-- clouds in long streaks, each with its lit underside
	for i = 1, 6 do
		local cx, cy = 10 + rand() * 220, 12 + rand() * 66
		local w, h = 28 + rand() * 52, 2.4 + rand() * 2.6
		local body = if spec.moon
			then spec.top:Lerp(spec.mid, 0.7)
			else spec.mid:Lerp(spec.orb, 0.25 + rand() * 0.3)
		round(shape(cx, cy, w, h, body, 6, 0.2 + rand() * 0.3))
		round(shape(cx + w * 0.06, cy + h * 0.55, w * 0.72, 1.1, spec.orb, 6, 0.55 + i * 0.03))
	end

	-- the far range with snow on its summits, the near range lit along one flank
	local haze = spec.peaks:Lerp(spec.horizon, 0.45)
	local snow = spec.orb:Lerp(white, 0.4):Lerp(spec.horizon, 0.3)
	for _, p in { { 10, 62 }, { 46, 80 }, { 84, 58 }, { 120, 86 }, { 158, 64 }, { 196, 82 }, { 234, 60 } } do
		local s = p[2]
		peak(p[1], HORIZON + 2, s, haze, 7)
		local cap = s * 0.26
		peak(p[1], HORIZON + 2 - (s - cap) * 0.7071, cap, snow, 8, 0.1)
	end
	local rim = spec.peaks:Lerp(spec.orb, 0.45)
	for _, p in { { 26, 46 }, { 70, 38 }, { 104, 50 }, { 142, 36 }, { 182, 48 }, { 222, 40 } } do
		local s = p[2]
		local top = HORIZON + 4 - s * 0.7071
		peak(p[1], HORIZON + 4, s, spec.peaks, 9)
		line(p[1] - s * 0.25, top + s * 0.25, p[1], top, 1, rim, 9, 0.35)
	end

	-- the lake: the far shore and its trees, the orb's light broken on the water, ripples
	gradient(
		shape(120, HORIZON + 10, 240, 20, white, 10),
		90,
		ColorSequence.new(spec.water:Lerp(spec.horizon, 0.35), spec.water:Lerp(black, 0.25))
	)
	local shore = spec.land:Lerp(spec.peaks, 0.45)
	shape(120, HORIZON + 0.6, 240, 2, shore, 11)
	for i = 0, 23 do
		local th = 1.5 + rand() * 2.5
		shape(i * 10 + rand() * 6, HORIZON - th / 2, 1.4, th, shore, 11)
	end
	for i = 0, 5 do
		shape(
			ox + (rand() - 0.5) * 2,
			HORIZON + 3 + i * 2.6,
			od * (1.1 - i * 0.15),
			0.9,
			spec.orb,
			11,
			0.3 + i * 0.1
		)
	end
	local ripple = spec.water:Lerp(spec.horizon, 0.55)
	for _ = 1, 10 do
		shape(rand() * 240, HORIZON + 3 + rand() * 16, 5 + rand() * 14, 0.6, ripple, 11, 0.45)
	end

	-- the viaduct: its deck and parapet, piers springing into arches, lit down one edge
	local stone = spec.land:Lerp(spec.peaks, 0.35)
	shape(120, DECK + 2, 240, 4, stone, 12)
	shape(120, DECK + 0.3, 240, 0.6, spec.orb, 12, 0.55)
	for i = 0, 9 do
		local px = 10 + i * 25
		shape(px, DECK + 16, 5, 28, stone, 12)
		peak(px - 3, DECK + 5.5, 6, stone, 12)
		peak(px + 3, DECK + 5.5, 6, stone, 12)
		shape(px - 2.1, DECK + 17, 0.8, 26, spec.orb, 12, 0.75)
	end

	-- the train crossing it, heading left: the engine, her tender and three coaches
	local iron = spec.land:Lerp(black, 0.35)
	local wheel = iron:Lerp(black, 0.4)
	local roof = spec.land:Lerp(spec.orb, 0.16)
	local glow = rgb(255, 210, 130)
	shape(78, DECK - 3.5, 18, 5, iron, 13) -- boiler
	shape(68.6, DECK - 3.6, 2.6, 5.6, iron:Lerp(black, 0.3), 13) -- smokebox
	shape(71.5, DECK - 7.6, 2.2, 3.6, iron, 13) -- chimney
	shape(71.5, DECK - 9.4, 3.2, 0.9, iron, 13) -- its cap
	round(shape(78.5, DECK - 6.4, 2.8, 2, iron, 13)) -- dome
	shape(89.5, DECK - 5, 6.4, 9, iron, 13) -- cab
	shape(89.5, DECK - 9.8, 7.8, 1, roof, 13)
	shape(90, DECK - 6.4, 2.4, 2.4, if spec.lamps then glow else roof, 14)
	shape(98.5, DECK - 3.2, 9.4, 5.6, iron, 13) -- tender
	for _, wx in { 72, 76, 80, 84, 88, 95, 101 } do
		dot(wx, DECK - 0.8, 2.4, wheel, 14)
	end
	line(64, DECK - 0.6, 67.6, DECK - 1.8, 0.8, iron, 13) -- the pilot
	if spec.lamps then
		dot(67, DECK - 4.6, 1.8, glow, 14)
		gradient(shape(54, DECK - 4.4, 24, 3.4, glow, 13, 0.5), 0, nil, NumberSequence.new(1, 0))
	end
	local coach = iron:Lerp(spec.land, 0.5)
	local pane = spec.water:Lerp(white, 0.3)
	for c = 0, 2 do
		local cx = 112.5 + c * 19
		shape(cx, DECK - 3.6, 17, 6.2, coach, 13)
		shape(cx, DECK - 7, 17.6, 1.2, roof, 13)
		for j = 0, 4 do
			local lit = spec.lamps and (j + c) % 4 ~= 0
			shape(
				cx - 6 + j * 3,
				DECK - 4.4,
				1.7,
				1.9,
				if lit then glow else pane,
				14,
				if lit then 0 else 0.35
			)
		end
		dot(cx - 5.5, DECK - 0.5, 2, wheel, 14)
		dot(cx + 5.5, DECK - 0.5, 2, wheel, 14)
		shape(cx - 9.6, DECK - 2.4, 2.2, 0.7, iron, 13) -- the coupling
	end
	-- her smoke, blown back along the train
	local smoke = if spec.moon then spec.peaks:Lerp(spec.orb, 0.25) else spec.mid:Lerp(spec.horizon, 0.5)
	for i = 1, 9 do
		dot(
			72 + i * 5.6 + (rand() - 0.5) * 2,
			DECK - 10 - i * 2 - i * i * 0.12,
			3 + i * 1.5,
			smoke,
			14,
			0.25 + i * 0.07
		)
	end

	-- pines standing behind the near banks
	local function pine(x: number, foot: number, h: number, color: Color3, z: number)
		shape(x, foot - h * 0.1, math.max(h * 0.06, 0.8), h * 0.2, color, z)
		for t = 0, 3 do
			peak(x, foot - h * 0.2 - t * h * 0.17, h * (0.36 - t * 0.065), color, z)
		end
	end
	local needles = spec.land:Lerp(spec.peaks, 0.15)
	for _, t in
		{
			{ 8, 128, 24 },
			{ 17, 129, 30 },
			{ 50, 134, 20 },
			{ 196, 137, 26 },
			{ 206, 136, 32 },
			{ 230, 133, 22 },
		}
	do
		pine(t[1], t[2], t[3], needles, 14)
	end
	-- the near banks, lit along their crests, and the grass in front
	local crest = spec.land:Lerp(spec.orb, 0.3)
	for _, b in { { 30, 146, 120, 8 }, { 120, 154, 130, -4 }, { 214, 150, 120, -6 } } do
		shape(b[1], b[2], b[3], 40, spec.land, 15).Rotation = b[4]
		local r = math.rad(b[4])
		shape(b[1] + math.sin(r) * 20, b[2] - math.cos(r) * 20, b[3], 1, crest, 15, 0.35).Rotation = b[4]
	end
	shape(120, 166, 240, 28, spec.land, 15)
	local blade = spec.land:Lerp(spec.peaks, 0.3)
	for _ = 1, 18 do
		local gx, gy = rand() * 240, 150 + rand() * 28
		line(gx, gy, gx + (rand() - 0.5) * 3, gy - 3 - rand() * 3, 0.7, blade, 16)
	end
	-- two big pines at the edges, cut by the frame
	pine(4, 194, 72, spec.land:Lerp(black, 0.2), 16)
	pine(237, 190, 60, spec.land:Lerp(black, 0.2), 16)

	-- the semaphore signal, its arm at danger and its lamp lit
	shape(34, 141, 1.6, 26, iron, 16)
	dot(34, 127.6, 1.8, iron, 16)
	shape(34, 154, 4, 1.2, iron, 16)
	shape(34, 136, 3.6, 4.6, iron, 16)
	local red = rgb(255, 70, 50)
	dot(34, 135.4, 1.6, if spec.lamps then red else red:Lerp(black, 0.4), 17)
	if spec.lamps then
		dot(34, 135.4, 5.5, red, 17, 0.72)
	end
	line(35, 131, 45, 128.5, 2, rgb(176, 40, 34), 16)
	line(41.2, 129.5, 43.4, 128.95, 2.05, rgb(236, 228, 210), 16)

	-- telegraph poles going away to the right, their wires sagging between them
	local poles = { { 146, 158, 36 }, { 180, 150, 28 }, { 208, 144, 22 } }
	local ends = {}
	for i, p in poles do
		local x, foot, h = p[1], p[2], p[3]
		local arm = h * 0.13
		shape(x, foot - h / 2, 0.6 + h * 0.03, h, iron, 16)
		shape(x, foot - h + 2.5, arm * 2, 1, iron, 16)
		dot(x - arm + 0.5, foot - h + 1.6, 1, iron, 16)
		dot(x + arm - 0.5, foot - h + 1.6, 1, iron, 16)
		ends[i] = { x - arm + 0.5, x + arm - 0.5, foot - h + 2 }
	end
	local wire = iron:Lerp(spec.orb, 0.2)
	for i = 1, #ends - 1 do
		local a, b = ends[i], ends[i + 1]
		for k = 1, 2 do
			local x0, x1 = a[k], b[k]
			local mx, my = (x0 + x1) / 2, (a[3] + b[3]) / 2 + 1.6
			line(x0, a[3], mx, my, 0.5, wire, 17, 0.2)
			line(mx, my, x1, b[3], 0.5, wire, 17, 0.2)
		end
	end
	for k = 1, 2 do
		line(ends[#ends][k], ends[#ends][3], 244, ends[#ends][3] + 1.5, 0.5, wire, 17, 0.2)
	end

	-- the varnish, warm all over and darkening to the edges
	shape(120, 90, 240, 180, rgb(255, 214, 150), 18, 0.88)
	local edge = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(0.16, 1),
		NumberSequenceKeypoint.new(0.84, 1),
		NumberSequenceKeypoint.new(1, 0.45),
	})
	gradient(shape(120, 90, 240, 180, black, 19), 0, nil, edge)
	gradient(shape(120, 90, 240, 180, black, 19), 90, nil, edge)
	return spec.title
end

function TrainInterior.furnish(model: Model, origin: CFrame, dims: Dims): Furnished
	local seats: { Seat } = {}
	local bell: BasePart
	type DressJob = { blocks: { BasePart }, list: { InteriorDress.Placement }, x: number?, side: number? }
	local jobs: { DressJob } = {}
	local LI = dims.lineIn
	local CEIL = dims.ceiling

	local function at(x: number, y: number, z: number): CFrame
		return origin * CFrame.new(x, y, z)
	end
	local function solid(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
		return Kit.block(model, size, cf, color, { material = material or M.SmoothPlastic })
	end
	local function decor(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
		return Kit.block(
			model,
			size,
			cf,
			color,
			{ material = material or M.SmoothPlastic, collide = false, shadow = false }
		)
	end
	local function post(
		height: number,
		diameter: number,
		cf: CFrame,
		color: Color3,
		material: Enum.Material?,
		collide: boolean?
	): BasePart
		return Kit.post(
			model,
			height,
			diameter,
			cf,
			color,
			{ material = material, collide = collide == true, shadow = false }
		)
	end
	local function disc(
		thick: number,
		diameter: number,
		cf: CFrame,
		color: Color3,
		material: Enum.Material?
	): BasePart
		-- a cylinder lying flat, its round faces up and down
		return Kit.post(
			model,
			thick,
			diameter,
			cf,
			color,
			{ material = material, collide = false, shadow = false }
		)
	end
	local function ball(diameter: number, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
		return Kit.ball(model, diameter, cf, color, { material = material, collide = false, shadow = false })
	end
	local function seat(size: Vector3, cf: CFrame, color: Color3, name: string, hidden: boolean?): Seat
		local s = Kit.seat(model, size, cf, color, {
			material = M.Fabric,
			transparency = if hidden then 1 else 0,
			shadow = not hidden,
		})
		s:SetAttribute("SeatName", name)
		table.insert(seats, s)
		return s
	end
	-- A plate or board facing along `normal` (horizontal), its lettering on the side that faces out.
	local function plate(
		center: Vector3,
		normal: Vector3,
		size: Vector3,
		color: Color3,
		material: Enum.Material,
		text: string,
		ink: Color3,
		font: Font,
		light: number
	): BasePart
		local part = decor(size, origin * CFrame.lookAt(center, center + normal), color, material)
		local canvas = Vector2.new(size.X * 100, size.Y * 100)
		if material == M.Metal then
			-- engraved brass: the cut filled with wax, the plate's edge bevelled
			Lettering.engrave(part, Enum.NormalId.Front, text, {
				font = font,
				canvas = canvas,
				light = light,
				fill = ink,
				surface = color,
				bevel = true,
			})
		elseif material == M.Wood then
			-- a gilded V-cut in the board
			Lettering.engrave(part, Enum.NormalId.Front, text, {
				font = font,
				canvas = canvas,
				light = light,
				fill = ink,
				surface = color,
				gilt = true,
			})
		else
			letter(part, Enum.NormalId.Front, text, ink, font, canvas, light)
		end
		return part
	end
	-- A car's name, hung across the aisle from the ceiling, readable from both ends.
	local function nameboard(x: number, text: string, low: number?)
		local y = low or 7.25
		local board = decor(Vector3.new(0.14, 0.72, 3.8), at(x, y, 0), C.board, M.Wood)
		board.Name = "Nameboard"
		for _, face in { Enum.NormalId.Right, Enum.NormalId.Left } do
			Lettering.engrave(board, face, text, {
				font = BOARD_FONT,
				canvas = Vector2.new(380, 72),
				light = 0.5,
				fill = C.gilt,
				surface = C.board,
				gilt = true,
			})
		end
		for _, z in { -1.5, 1.5 } do
			local top = dims.ceilingAt(x, z)
			decor(Vector3.new(0.06, top - y - 0.36, 0.06), at(x, (top + y + 0.36) / 2, z), C.brass, M.Metal)
		end
	end
	local function picture(x: number, z: number, inward: number, style: number)
		local frame = decor(Vector3.new(0.12, 1.9, 2.5), at(x + inward * 0.07, 5.55, z), C.woodDark, M.Wood)
		frame.Name = "PictureFrame"
		-- a gilt slip round the canvas, standing a hair off the frame's face
		local slip = decor(Vector3.new(0.07, 1.68, 2.28), at(x + inward * 0.12, 5.55, z), C.gilt, M.Metal)
		slip.Name = "PictureSlip"
		local canvas =
			decor(Vector3.new(0.05, 1.56, 2.16), at(x + inward * 0.155, 5.55, z), C.card, M.SmoothPlastic)
		canvas.Name = "Painting"
		local title = paint(canvas, if inward > 0 then Enum.NormalId.Right else Enum.NormalId.Left, style)
		-- its title on a brass plaque screwed to the lining under the frame
		local plaque = plate(
			Vector3.new(x + inward * 0.035, 4.42, z),
			Vector3.new(inward, 0, 0),
			Vector3.new(1.3, 0.2, 0.05),
			C.brass,
			M.Metal,
			title,
			C.board,
			PLATE_FONT,
			1
		)
		plaque.Name = "PicturePlaque"
	end

	-- Crew saloon ---------------------------------------------------------------------------------

	-- A velvet window seat for one against wall `side` (1 platform, -1 far), its sitter facing
	-- `facing` (1 = +X). The aisle side is left open for the runner and the crew walking it.
	-- The bench runs from a hand off the lining; its cushion sits toward the aisle end, so a
	-- seated R6's outer arm (2 studs from its middle) stays clear of the wall.
	local BENCH_W = 3.2
	local BENCH_Z = 5.62 - BENCH_W / 2 -- the bench's middle, its outer end a hand off the lining
	local SIT_Z = 3.42 -- the sitter's middle
	local function bench(x: number, side: number, facing: number)
		local yaw = if facing > 0 then -90 else 90
		local zc = side * BENCH_Z
		local sitOffset = side * (SIT_Z - BENCH_Z)
		local plinth =
			solid(Vector3.new(2.3, 1.25, BENCH_W), at(x - facing * 0.25, 0.625, zc), C.woodDark, M.Wood)
		local cushion = seat(
			Vector3.new(1.75, 0.45, 1.8),
			at(x, 1.475, side * SIT_Z) * Kit.angles(0, yaw, 0),
			C.velvet,
			"Saloon seat"
		)
		local back = at(x - facing * 1.15, 2.7, zc) * Kit.angles(0, 0, facing * 8)
		-- the back, its wooden capping rail left off (the train's parts slimmed, owner 12-09: "Seat rails
		-- and legs"); the velvet runs to the top
		local upholstery = solid(Vector3.new(0.5, 2.9, BENCH_W), back, C.velvet, M.Fabric)
		local cover = decor(
			Vector3.new(0.06, 0.78, 1.25),
			back * CFrame.new(facing * 0.28, 0.9, sitOffset),
			C.linen,
			M.Fabric
		)
		-- the arm at the aisle end: one panelled wooden end from the bench up to the armrest, where an
		-- armrest stood on a turned leg (one part for two, owner 12-09)
		local az = side * (BENCH_Z - BENCH_W / 2 + 0.15)
		local arm = solid(Vector3.new(1.8, 1.11, 0.28), at(x, 1.805, az), C.woodDark, M.Wood)
		local base = Vector3.new(x - facing * 0.25, 0, zc)
		table.insert(jobs, {
			blocks = { plinth, cushion, upholstery, cover, arm },
			list = {
				{ key = "bench", cframe = origin * CFrame.lookAt(base, base + Vector3.new(facing, 0, 0)) },
			},
			x = x,
			side = side,
		})
	end

	local function bay(x0: number, side: number)
		bench(x0 + 1.55, side, 1)
		bench(x0 + 5.75, side, -1)
		local tx = x0 + 3.65
		-- the table, wall-hung with a brass pedestal at the aisle end
		local blocks = {
			solid(Vector3.new(1.8, 0.16, 2.5), at(tx, 2.88, side * 4.3), C.polish, M.Wood),
			post(2.7, 0.3, at(tx, 1.35, side * 3.4), C.brass, M.Metal, true),
			disc(0.08, 1.0, at(tx, 0.04, side * 3.4), C.brass, M.Metal),
			disc(0.08, 0.6, at(tx, 3.0, side * 5.0), C.brass, M.Metal),
			post(0.8, 0.1, at(tx, 3.44, side * 5.0), C.brass, M.Metal),
		}
		-- its lamp: a brass column under a green glass shade
		-- an oil flame on the column's burner, under the shade (Visual/GasFlame); the shade carries the light
		local bulb = post(0.5, 0.95, at(tx, 4.05, side * 5.0), C.shade, M.Glass)
		GasFlame.build(bulb, at(tx, 3.66, side * 5.0), 0.3, C.interiorWarm, { lean = true })
		bulb.Name = "SaloonLamp" -- flickers and dips over the rail joints (Controllers/TrainVisualsController)
		fixtureLight(bulb, IL.Train.Bulb)
		table.insert(blocks, bulb)
		local aisle = Vector3.new(0, 0, -side)
		local foot = Vector3.new(tx, 0, side * 4.3)
		local lampFoot = Vector3.new(tx, 2.96, side * 5.0)
		table.insert(jobs, {
			blocks = blocks,
			list = {
				{ key = "table", cframe = origin * CFrame.lookAt(foot, foot + aisle) },
				{ key = "lamp", cframe = origin * CFrame.lookAt(lampFoot, lampFoot + aisle), shadow = false },
			},
		})
	end

	-- two bays on the far side of each saloon car; on the platform side a bay and the doors
	for _, spot in
		{
			{ x = -62.0, side = 1 },
			{ x = -62.0, side = -1 },
			{ x = -54.0, side = -1 },
			{ x = -40.0, side = -1 },
			{ x = -32.0, side = -1 },
		}
	do
		bay(spot.x, spot.side)
	end
	-- Signs that someone keeps the saloon: tea laid out on a table, a blanket folded on a seat
	-- and a darn in a seat back, mended rather than replaced. Decor only (no collision).
	local teaX, teaZ, teaTop = -58.35, -3.85, 2.96 -- the far table of the first bay, its aisle half
	decor(Vector3.new(0.95, 0.04, 0.62), at(teaX, teaTop + 0.02, teaZ), C.brass, M.Metal)
	local teapot = ball(0.44, at(teaX - 0.18, teaTop + 0.26, teaZ), C.teapot, M.SmoothPlastic)
	-- still warm: a thread of steam from the pot
	local steam = Instance.new("ParticleEmitter")
	steam.Name = "TeaSteam"
	steam.Texture = "rbxasset://textures/particles/smoke_main.dds"
	steam.Color = ColorSequence.new(Color3.fromRGB(236, 232, 226))
	steam.LightInfluence = 1
	steam.Rate = 2.5
	steam.Lifetime = NumberRange.new(1.6, 2.6)
	steam.Speed = NumberRange.new(0.5, 0.9)
	steam.SpreadAngle = Vector2.new(8, 8)
	steam.EmissionDirection = Enum.NormalId.Top
	steam.Acceleration = Vector3.new(0, 0.25, 0)
	steam.RotSpeed = NumberRange.new(-25, 25)
	steam.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.55) })
	steam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.82),
		NumberSequenceKeypoint.new(0.3, 0.7),
		NumberSequenceKeypoint.new(1, 1),
	})
	steam.Parent = teapot
	-- the runner worn thin where boots fall: by the gangway doors and between the bays (a hair
	-- above the pile, so no two faces share a plane)
	for _, wear in { { -60.6, 0.2, 7 }, { -47.4, -0.15, -5 }, { -38.6, 0.1, 4 }, { -25.4, -0.2, -8 } } do
		decor(
			Vector3.new(2.3, 0.006, 1.7),
			at(wear[1], 0.064, wear[2]) * Kit.angles(0, wear[3], 0),
			C.worn,
			M.Fabric
		).Transparency =
			0.4
	end
	for _, dx in { 0.2, 0.36 } do
		disc(0.14, 0.2, at(teaX + dx, teaTop + 0.11, teaZ + (if dx > 0.3 then 0.14 else -0.14)), C.porcelain)
	end
	-- the blanket, folded at the window end of a seat in the second car
	decor(Vector3.new(0.9, 0.16, 0.62), at(-38.45, 1.78, -5.0), C.linen, M.Fabric)
	decor(Vector3.new(0.92, 0.2, 0.08), at(-38.45, 1.79, -4.82), C.velvet, M.Fabric)

	-- Luggage up on the brass racks, a few papers and a hat left on the seats: the saloon in use. Each
	-- rack load is part-built until the hall's Blender props (Config/HallProps) are uploaded, then
	-- Builders/PropMeshes swaps them in (scaled to the rack: 0.9 deep, its top at y = 7.81).
	do
		local RACK_TOP = 7.81
		local leather, canvas = Color3.fromRGB(70, 40, 26), Color3.fromRGB(150, 134, 102)
		local brass = Color3.fromRGB(176, 140, 76)
		local function stand(x: number, side: number, yaw: number): CFrame
			return at(x, RACK_TOP, side * (LI - 0.975)) * Kit.angles(0, yaw, 0)
		end
		local function piece(
			cluster: Model,
			size: Vector3,
			cf: CFrame,
			color: Color3,
			material: Enum.Material
		)
			Kit.block(cluster, size, cf, color, { material = material, collide = false, shadow = true })
		end
		for i, load in
			{
				{ "trunk", -60.4, 1, 3, 0.4 },
				{ "hatbox", -58.6, 1, 0, 0.55 },
				{ "sack", -52.2, -1, -6, 0.5 },
				{ "trunk", -47.6, 1, -4, 0.38 },
				{ "trunk", -38.4, -1, 5, 0.42 },
				{ "hatbox", -36.8, -1, 0, 0.5 },
				{ "sack", -30.2, 1, 8, 0.5 },
				{ "hatbox", -25.9, -1, 0, 0.55 },
			} :: { { any } }
		do
			local key, x, side, yaw, k = load[1], load[2], load[3], load[4], load[5]
			local cluster = Kit.model(`RackLoad{i}`, model)
			local cf = stand(x, side, yaw)
			if key == "trunk" then
				piece(
					cluster,
					Vector3.new(2.32, 1.29, 1.37) * k,
					cf * CFrame.new(0, 0.645 * k, 0),
					leather,
					M.Leather
				)
				piece(
					cluster,
					Vector3.new(0.16 * k, 1.29 * k + 0.05, 1.37 * k + 0.05),
					cf * CFrame.new(0.55 * k, 0.645 * k, 0),
					brass,
					M.Metal
				)
			elseif key == "hatbox" then
				Kit.cylinder(
					cluster,
					0.74 * k,
					1.06 * k,
					cf * CFrame.new(0, 0.37 * k, 0) * Kit.angles(0, 0, 90),
					Color3.fromRGB(110, 48, 44),
					{ material = M.Fabric, collide = false, shadow = true }
				)
			else
				Kit.cylinder(
					cluster,
					1.5 * k,
					0.6 * k,
					cf * CFrame.new(0, 0.3 * k, 0),
					canvas,
					{ material = M.Fabric, collide = false, shadow = true }
				)
			end
			for _, part in cluster:GetChildren() do
				part:AddTag("Detail") -- clutter: the Performance setting leaves it out
			end
			PropMeshes.dress(cluster, { { key = key, cframe = cf, scale = k } })
		end
		-- the papers someone left, and a bowler on the next seat (seat tops at y = 1.7); all on the -Z
		-- bench side: the +Z side of the saloon is Mabel's aisle, with no seat (a paper floated there, 11-10)
		for _, paper in { { -60.45, -3.42, 18 }, { -38.45, -3.42, -27 }, { -26.25, -3.42, 64 } } do
			decor(
				Vector3.new(1.0, 0.03, 0.7),
				at(paper[1], 1.72, paper[2]) * Kit.angles(0, paper[3], 0),
				Color3.fromRGB(196, 190, 176),
				M.SmoothPlastic
			):AddTag("Detail")
			decor(
				Vector3.new(0.5, 0.03, 0.7),
				at(paper[1] + 0.2, 1.75, paper[2] + 0.05) * Kit.angles(0, paper[3] + 9, 0),
				Color3.fromRGB(186, 180, 166),
				M.SmoothPlastic
			):AddTag("Detail")
		end
		disc(0.06, 1.0, at(-34.25, 1.73, -3.42), Color3.fromRGB(28, 24, 22), M.Fabric):AddTag("Detail")
		disc(0.42, 0.72, at(-34.25, 1.97, -3.42), Color3.fromRGB(28, 24, 22), M.Fabric):AddTag("Detail")
	end
	-- the darn: a square of near-matching moquette on the seat back that faces the aisle (it goes with
	-- the block bench; the Blender bench's leather has none)
	local darn = decor(
		Vector3.new(0.04, 0.5, 0.56),
		at(-52.45 - 1.15, 2.7, -BENCH_Z) * Kit.angles(0, 0, 8) * CFrame.new(0.28, -0.25, 0.3),
		C.darn,
		M.Fabric
	)
	for _, job in jobs do
		if job.side == -1 and job.x ~= nil and math.abs(job.x - -52.45) < 0.01 then
			table.insert(job.blocks, darn)
		end
	end
	-- Clutter with no part-built version (Detail meshes: Performance leaves them out): the line's map left
	-- open on a table with a pencil and a ticket punch, two enamel mugs on another, and coal dust tracked
	-- in from the footplate end, on the runner by the workshop gangway.
	for _, item in
		{
			{ "map", Vector3.new(-36.35, 2.96, -3.75), 8 },
			{ "mugs", Vector3.new(-28.35, 2.96, -3.8), -20 },
			{ "coaldust", Vector3.new(-24.9, 0.068, 0.2), 4 },
		} :: { { any } }
	do
		local spot: Vector3 = item[2]
		table.insert(jobs, {
			blocks = {},
			list = {
				{
					key = item[1],
					cframe = origin * CFrame.new(spot) * Kit.angles(0, item[3], 0),
					shadow = item[1] ~= "coaldust",
				},
			},
		})
	end
	-- paintings of the line either side of each gangway door
	picture(-62.38, 4.0, 1, 1)
	picture(-62.38, -4.0, 1, 2)
	picture(-45.12, 4.0, -1, 3)
	picture(-45.12, -4.0, -1, 4)
	picture(-41.88, 4.0, 1, 1)
	picture(-41.88, -4.0, 1, 2)
	nameboard(-55.6, "CREW SALOON")
	nameboard(-30.0, "CREW SALOON")

	-- The errand board, on the end wall by the Workshop door (its far half, where a painting hung),
	-- opposite the route board: UI/QuestTracker writes the crew's errands on its clear face.
	do
		local XE, ZE = -23.62, -4.05
		local errands = Instance.new("Model")
		errands.Name = "ErrandBoard"
		errands.Parent = model
		local function piece(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, name: string)
			local part =
				Kit.block(errands, size, cf, color, { material = material, collide = false, shadow = false })
			part.Name = name
		end
		piece(Vector3.new(0.14, 3.2, 3.0), at(XE - 0.08, 5.4, ZE), C.woodDark, M.Wood, "Board")
		piece(Vector3.new(0.3, 0.16, 3.16), at(XE - 0.16, 7.08, ZE), C.polish, M.Wood, "BoardCap")
		local center = Vector3.new(XE - 0.18, 5.35, ZE)
		local face = Kit.block(
			errands,
			Vector3.new(2.7, 2.9, 0.02),
			origin * CFrame.lookAt(center, center - Vector3.xAxis),
			C.board,
			{ transparency = 1, collide = false, shadow = false }
		)
		face.Name = "ErrandFace"
	end

	-- The route board, on the end wall by the Workshop door (its platform half, where a painting
	-- hung): the junction's tickets hang under a brass rail with a lantern over each, the coal
	-- gauge and the station clock along its foot. UI/RouteBoard dresses it on the client: the
	-- tickets and dials are SurfaceGuis on the clear faces, the lanterns' light follows the vote.
	do
		local XB, ZB = -23.62, 4.05 -- the lining's face, and the board's middle across the car
		-- The departure bell hangs from an iron bracket on the solid pier beside the platform door,
		-- well clear of the route board so its prompt never sits over a ticket.
		do
			local BX, BZ = -32.0, LI - 0.85 -- the pier's middle, and the bell's axis out from the wall
			local metal = { material = M.Metal, collide = false }
			local function w(x: number, y: number, z: number): Vector3
				return (origin * CFrame.new(x, y, z)).Position
			end
			Kit.block(model, Vector3.new(0.8, 1.25, 0.14), at(BX, 6.75, LI - 0.1), C.polish, {
				material = M.Wood,
				collide = false,
			}).Name =
				"BellPlate"
			Kit.block(model, Vector3.new(0.1, 0.12, 0.82), at(BX, 7.2, LI - 0.54), C.iron, metal).Name =
				"BellBracket"
			local a, b = w(BX, 6.4, LI - 0.15), w(BX, 7.16, LI - 0.8)
			Kit.block(model, Vector3.new(0.07, 0.07, (b - a).Magnitude), Kit.between(a, b), C.iron, metal).Name =
				"BellBrace"
			Kit.ball(model, 0.14, at(BX, 7.2, LI - 0.97), C.iron, metal)
			Kit.block(model, Vector3.new(0.08, 0.14, 0.08), at(BX, 7.08, BZ), C.iron, metal)
			-- the bell's flare, crown to lip in fine steps
			Kit.ball(model, 0.22, at(BX, 7.0, BZ), C.brass, metal)
			for _, tier in
				{ { 6.94, 0.08, 0.3 }, { 6.86, 0.1, 0.38 }, { 6.76, 0.12, 0.45 }, { 6.65, 0.12, 0.53 } }
			do
				Kit.post(model, tier[2], tier[3], at(BX, tier[1], BZ), C.brass, metal)
			end
			bell = Kit.post(model, 0.08, 0.66, at(BX, 6.55, BZ), C.brass, metal)
			bell.Name = "DepartureBell"
			bell:SetAttribute("Bell", true)
			Kit.ball(model, 0.13, at(BX, 6.47, BZ), C.iron, metal)
			local rope = Kit.post(
				model,
				1.45,
				0.06,
				at(BX, 5.7, BZ),
				C.leather,
				{ material = M.Fabric, collide = false }
			)
			rope.Name = "DepartureBellRope"
			rope:SetAttribute("BellRope", true)
			Kit.post(model, 0.06, 0.15, at(BX, 4.97, BZ), C.brass, metal)
			Kit.post(model, 0.38, 0.13, at(BX, 4.76, BZ), C.polish, { material = M.Wood, collide = false })
			Kit.ball(model, 0.16, at(BX, 4.57, BZ), C.polish, { material = M.Wood, collide = false })
		end
		local board = Instance.new("Model")
		board.Name = "RouteBoard"
		board.Parent = model
		local function piece(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, name: string)
			local part =
				Kit.block(board, size, cf, color, { material = material, collide = false, shadow = false })
			part.Name = name
		end
		-- a clear part whose Front looks into the car (-X), to carry a SurfaceGui
		local function face(name: string, size: Vector3, x: number, y: number, z: number)
			local center = Vector3.new(x, y, z)
			local part = Kit.block(
				board,
				size,
				origin * CFrame.lookAt(center, center - Vector3.xAxis),
				C.board,
				{ transparency = 1, collide = false, shadow = false }
			)
			part.Name = name
		end
		piece(Vector3.new(0.14, 4.0, 3.3), at(XB - 0.08, 5.5, ZB), C.woodDark, M.Wood, "Board")
		piece(Vector3.new(0.3, 0.16, 3.46), at(XB - 0.16, 7.58, ZB), C.polish, M.Wood, "BoardCap")
		piece(Vector3.new(0.1, 0.1, 3.1), at(XB - 0.2, 6.45, ZB), C.brass, M.Metal, "BoardRail")
		-- two slots for a two-way ballot and three narrower ones for a three-way (UI/RouteBoard picks)
		for i, dz in { -0.8, 0.8 } do
			face(`TicketSlot{i}`, Vector3.new(1.3, 1.8, 0.02), XB - 0.18, 5.45, ZB + dz)
		end
		for i, dz in { -1.08, 0, 1.08 } do
			face(`WideSlot{i}`, Vector3.new(1.0, 1.384, 0.02), XB - 0.18, 5.45, ZB + dz)
		end
		-- a lantern over each two-way slot, and Lantern3 between them for a three-way's middle line
		for i, dz in { -0.8, 0.8, 0 } do
			local z = ZB + dz
			piece(Vector3.new(0.3, 0.05, 0.05), at(XB - 0.3, 7.22, z), C.iron, M.Metal, "LanternArm")
			piece(Vector3.new(0.36, 0.08, 0.36), at(XB - 0.45, 7.14, z), C.iron, M.Metal, "LanternCap")
			piece(Vector3.new(0.32, 0.06, 0.32), at(XB - 0.45, 6.71, z), C.iron, M.Metal, "LanternBase")
			local glass = Kit.neon(board, Vector3.new(0.26, 0.36, 0.26), at(XB - 0.45, 6.92, z), C.warm)
			glass.Name = `Lantern{i}`
			fixtureLight(glass, IL.Train.BoardLantern)
		end
		-- the coal gauge and the clock: brass rims round clear dial faces
		for _, dial in { { name = "CoalGauge", dz = -0.8 }, { name = "Clock", dz = 0.8 } } do
			local rim = Kit.cylinder(
				board,
				0.08,
				0.76,
				at(XB - 0.19, 4.02, ZB + dial.dz),
				C.brass,
				{ material = M.Metal, collide = false, shadow = false }
			)
			rim.Name = `{dial.name}Rim`
			face(dial.name, Vector3.new(0.64, 0.64, 0.02), XB - 0.26, 4.02, ZB + dial.dz)
		end
	end

	-- Guard's van ------------------------------------------------------------------------------------

	-- the pot-bellied stove in the corner
	local sx, sz = -68.7, -4.1
	decor(Vector3.new(3.6, 0.1, 3.4), at(sx, 0.05, sz), rgb(150, 70, 52), M.Brick)
	disc(0.25, 2.2, at(sx, 0.225, sz), C.iron, M.Metal)
	post(2.3, 2.0, at(sx, 1.5, sz), C.iron, M.Metal, true)
	disc(0.4, 2.3, at(sx, 1.35, sz), C.ironLight, M.Metal)
	disc(0.15, 2.25, at(sx, 2.725, sz), C.ironLight, M.Metal)
	local glow = Kit.neon(model, Vector3.new(0.9, 0.55, 0.1), at(sx, 1.0, sz + 0.98), C.fire)
	glow.Name = "StoveGlow"
	fixtureLight(glow, IL.Train.Firebox)
	post(6.03, 0.55, at(sx, 5.815, sz), C.iron, M.Metal)
	-- the fender in front of it, and the coal scuttle
	decor(Vector3.new(2.8, 0.1, 0.1), at(sx, 0.85, sz + 1.62), C.brass, M.Metal)
	for _, dx in { -1.35, 1.35 } do
		decor(Vector3.new(0.1, 0.8, 0.1), at(sx + dx, 0.45, sz + 1.62), C.brass, M.Metal)
	end
	solid(Vector3.new(1.0, 0.9, 1.2), at(sx - 2.3, 0.45, -5.15), C.iron, M.Metal)
	for i = 1, 3 do
		ball(0.42, at(sx - 2.55 + i * 0.22, 0.98, -5.15 + (i % 2) * 0.2), C.coal, M.Slate)
	end
	-- the rug and the wing chair drawn up to the fire
	-- (each layer a hair thicker than the carpet runner and the one under it)
	decor(Vector3.new(5.0, 0.07, 4.2), at(-73.0, 0.035, -2.4), C.rug, M.Fabric)
	decor(Vector3.new(4.2, 0.08, 3.4), at(-73.0, 0.04, -2.4), C.rugGold, M.Fabric)
	decor(Vector3.new(3.4, 0.09, 2.6), at(-73.0, 0.045, -2.4), C.rug, M.Fabric)
	-- the wing chair, built a size down (S) so it keeps to the corner
	local function armchair(cx: number, cz: number, yaw: number)
		local S = 0.88
		local f = at(cx, 0, cz) * Kit.angles(0, yaw, 0)
		local function o(x: number, y: number, z: number): CFrame
			return f * CFrame.new(x * S, y * S, z * S)
		end
		local back = o(0, 3.0, 1.0) * Kit.angles(8, 0, 0)
		local blocks: { BasePart } = {
			solid(Vector3.new(2.6, 1.3, 2.4) * S, o(0, 0.95, 0.1), C.velvetGreen, M.Fabric),
			-- a dark wooden plinth under the seat, where four turned feet stood (owner 12-09)
			solid(Vector3.new(2.4, 0.3, 2.3) * S, o(0, 0.15, 0.05), C.woodDark, M.Wood),
			seat(
				Vector3.new(2.0, 0.45, 2.0) * S,
				o(0, 1.825, -0.05),
				Kit.shade(C.velvetGreen, 1.12),
				"Armchair"
			),
			solid(Vector3.new(2.6, 2.6, 0.6) * S, back, C.velvetGreen, M.Fabric),
			decor(
				Vector3.new(1.4, 0.8, 0.06) * S,
				back * CFrame.new(0, 0.85 * S, -0.33 * S),
				C.linen,
				M.Fabric
			),
		}
		for _, side in { -1, 1 } do
			table.insert(
				blocks,
				solid(Vector3.new(0.5, 1.4, 1.0) * S, o(side * 1.02, 3.55, 0.55), C.velvetGreen, M.Fabric)
			)
			table.insert(
				blocks,
				solid(
					Vector3.new(0.55, 0.9, 2.3) * S,
					o(side * 1.3, 2.05, 0.05),
					Kit.shade(C.velvetGreen, 0.9),
					M.Fabric
				)
			)
		end
		table.insert(jobs, { blocks = blocks, list = { { key = "wingchair", cframe = f } } })
	end
	armchair(-72.6, -3.7, -90) -- 0.3 off the wall: a seated arm reached the lining
	-- the side table beside it
	post(2.3, 0.3, at(-71.4, 1.15, -1.7), C.woodDark, M.Wood, true)
	disc(0.14, 1.4, at(-71.4, 2.37, -1.7), C.polish, M.Wood)
	-- the guard's cat, asleep on her cushion by the fire
	local cat = Vector3.new(-71.0, 0, -3.25)
	disc(0.32, 1.5, at(cat.X, 0.24, cat.Z), rgb(150, 40, 46), M.Fabric)
	local body = Kit.cylinder(
		model,
		1.15,
		0.72,
		at(cat.X, 0.72, cat.Z) * Kit.angles(0, 20, 0),
		C.ginger,
		{ material = M.Fabric, collide = false, shadow = false }
	)
	body.Name = "Cat"
	for i = -1, 1 do
		Kit.cylinder(
			model,
			0.1,
			0.76,
			at(cat.X, 0.72, cat.Z) * Kit.angles(0, 20, 0) * CFrame.new(i * 0.3, 0, 0),
			C.gingerDark,
			{ material = M.Fabric, collide = false, shadow = false }
		)
	end
	local head = at(cat.X, 0.72, cat.Z) * Kit.angles(0, 20, 0) * CFrame.new(0.66, 0.08, 0.12)
	ball(0.56, head, C.ginger, M.Fabric)
	for _, ear in { -1, 1 } do
		Kit.wedge(
			model,
			Vector3.new(0.1, 0.2, 0.16),
			head * CFrame.new(0.02, 0.3, ear * 0.14) * Kit.angles(0, 90, 0),
			C.gingerDark,
			{ material = M.Fabric, collide = false, shadow = false }
		)
	end
	Kit.cylinder(
		model,
		0.95,
		0.16,
		at(cat.X, 0.72, cat.Z) * Kit.angles(0, 20, 0) * CFrame.new(-0.1, -0.24, 0.4) * Kit.angles(0, -12, 0),
		C.gingerDark,
		{ material = M.Fabric, collide = false, shadow = false }
	)
	-- the bunk along the far wall at the back, and the guard's desk across from it
	local bunk = Instance.new("Model")
	bunk.Name = "Bunk"
	bunk.Parent = model
	local bunkBase = solid(Vector3.new(8.0, 1.1, 2.26), at(-85.2, 0.55, -4.53), C.woodDark, M.Wood)
	bunkBase.Parent = bunk
	local bunkMattress = solid(Vector3.new(7.8, 0.5, 2.1), at(-85.2, 1.35, -4.53), C.ticking, M.Fabric)
	bunkMattress.Parent = bunk
	local bunkCover = decor(Vector3.new(5.2, 0.14, 2.16), at(-84.0, 1.67, -4.53), rgb(126, 46, 44), M.Fabric)
	bunkCover.Parent = bunk
	local bunkPillow = decor(Vector3.new(1.3, 0.4, 1.6), at(-88.25, 1.8, -4.5), C.pillow, M.Fabric)
	bunkPillow.Parent = bunk
	local reviveSpawn = Kit.block(
		bunk,
		Vector3.new(0.2, 0.2, 0.2),
		at(-86.5, 1.6, -4.53) * Kit.angles(0, 90, 0),
		Color3.new(),
		{ transparency = 1, collide = false, shadow = false, name = "ReviveSpawn" }
	)
	reviveSpawn.CanQuery = false
	reviveSpawn.CanTouch = false
	for _, x in { -84.4, -82.4 } do
		local bunkSeat = seat(
			Vector3.new(1.9, 0.3, 1.2),
			at(x, 1.75, -3.95) * Kit.angles(0, 180, 0),
			C.pillow,
			"Bunk",
			true
		)
		bunkSeat.Parent = bunk
	end
	solid(Vector3.new(4.0, 0.16, 1.76), at(-87.2, 3.0, 4.78), C.polish, M.Wood)
	solid(Vector3.new(1.6, 2.92, 1.6), at(-88.3, 1.46, 4.8), C.woodDark, M.Wood)
	post(2.92, 0.22, at(-85.5, 1.46, 4.8), C.woodDark, M.Wood, true)
	decor(Vector3.new(0.75, 0.1, 1.0), at(-87.75, 3.13, 4.7) * Kit.angles(0, 0, 6), C.card, M.SmoothPlastic)
	decor(Vector3.new(0.75, 0.1, 1.0), at(-87.0, 3.13, 4.7) * Kit.angles(0, 0, -6), C.card, M.SmoothPlastic)
	disc(0.08, 0.5, at(-86.0, 3.12, 5.2), C.brass, M.Metal)
	post(0.6, 0.08, at(-86.0, 3.46, 5.2), C.brass, M.Metal)
	-- green glass, as the saloon lamps' shades: a neon block flared bright green right by the camera
	local banker = decor(Vector3.new(0.9, 0.24, 0.5), at(-86.0, 3.86, 5.05), C.shade, M.Glass)
	banker.Name = "DeskLamp"
	fixtureLight(banker, IL.Train.Banker)
	post(2.05, 0.3, at(-87.0, 1.025, 2.6), C.woodDark, M.Wood, true)
	seat(Vector3.new(1.3, 0.25, 1.3), at(-87.0, 2.175, 2.6) * Kit.angles(0, 180, 0), C.leather, "Stool")
	-- the flags in their holder by the back door, the guard's coat on its peg
	for i, color in { rgb(196, 40, 36), rgb(52, 140, 72) } do
		post(3.2, 0.1, at(-88.8, 1.6, 2.7 + i * 0.35), C.wood, M.Wood)
		decor(Vector3.new(0.5, 0.9, 0.08), at(-88.8, 2.9, 2.95 + i * 0.35), color, M.Fabric)
	end
	decor(Vector3.new(0.16, 0.16, 2.4), at(-66.74, 6.1, 4.2), C.woodDark, M.Wood)
	decor(Vector3.new(0.5, 2.7, 1.2), at(-67.0, 4.55, 3.9), C.navy, M.Fabric)
	disc(0.4, 0.9, at(-67.0, 6.35, 4.9), C.navy, M.Fabric)
	decor(Vector3.new(0.5, 0.06, 1.0), at(-67.0, 6.2, 4.9), C.board, M.SmoothPlastic)
	-- a lantern hung over the chairs
	post(1.4, 0.06, at(-71.4, CEIL - 0.7, -2.4), C.iron, M.Metal)
	disc(0.22, 0.7, at(-71.4, CEIL - 1.51, -2.4), C.brass, M.Metal)
	-- smoked glass round a burner and its flame (Visual/GasFlame); the glass carries the light
	local flame = Kit.post(
		model,
		0.8,
		0.55,
		at(-71.4, CEIL - 2.02, -2.4),
		rgb(200, 210, 210):Lerp(C.ember, 0.3),
		{ material = M.Glass, transparency = 0.45, collide = false, shadow = false }
	)
	post(0.12, 0.08, at(-71.4, CEIL - 2.33, -2.4), C.brass, M.Metal):AddTag("Detail")
	GasFlame.build(flame, at(-71.4, CEIL - 2.27, -2.4), 0.3, C.ember, {
		halo = Vector3.new(0.5, 0.76, 0.5),
		haloAt = at(-71.4, CEIL - 2.02, -2.4),
		round = true,
		glass = flame,
		lean = true,
	})
	flame.Name = "LanternFlame"
	fixtureLight(flame, IL.Train.Flame)
	disc(0.12, 0.62, at(-71.4, CEIL - 2.48, -2.4), C.brass, M.Metal)
	nameboard(-78.6, "GUARD'S VAN", 6.95)

	-- Workshop -------------------------------------------------------------------------------------

	-- a lamp over the bench
	post(1.6, 0.06, at(-6.0, CEIL - 0.8, -4.0), C.iron, M.Metal)
	post(0.45, 1.3, at(-6.0, CEIL - 1.82, -4.0), rgb(46, 82, 62), M.Metal)
	-- a flame under the shade (Visual/GasFlame); the hidden part at its heart carries the light
	post(0.1, 0.1, at(-6.0, CEIL - 2.33, -4.0), C.brass, M.Metal):AddTag("Detail")
	local benchLamp = Kit.block(
		model,
		Vector3.one * 0.1,
		at(-6.0, CEIL - 2.12, -4.0),
		C.interiorWarm,
		{ transparency = 1, collide = false, shadow = false }
	)
	GasFlame.build(benchLamp, at(-6.0, CEIL - 2.28, -4.0), 0.28, C.interiorWarm, { lean = true })
	benchLamp.Name = "BenchLamp"
	fixtureLight(benchLamp, IL.Train.BenchLamp)
	-- the lathe
	for _, x in { -16.9, -12.1 } do
		solid(Vector3.new(1.2, 2.6, 1.4), at(x, 1.3, -4.7), C.ironLight, M.Metal)
	end
	solid(Vector3.new(6.0, 0.5, 1.2), at(-14.5, 2.85, -4.7), C.iron, M.Metal)
	solid(Vector3.new(1.6, 1.6, 1.3), at(-16.5, 3.9, -4.7), rgb(52, 80, 72), M.Metal)
	Kit.cylinder(
		model,
		0.5,
		1.0,
		at(-15.45, 3.9, -4.7),
		C.ironLight,
		{ material = M.Metal, collide = false, shadow = false }
	)
	Kit.cylinder(
		model,
		3.0,
		0.32,
		at(-13.7, 3.9, -4.7),
		C.brass,
		{ material = M.Metal, collide = false, shadow = false }
	)
	solid(Vector3.new(0.9, 1.1, 1.0), at(-11.9, 3.65, -4.7), rgb(52, 80, 72), M.Metal)
	decor(Vector3.new(1.0, 0.5, 1.1), at(-14.1, 3.35, -4.45), C.iron, M.Metal)
	Kit.cylinder(
		model,
		0.14,
		0.8,
		at(-14.1, 3.05, -3.85) * Kit.angles(0, 90, 0),
		C.ironLight,
		{ material = M.Metal, collide = false, shadow = false }
	)
	-- a stool at the bench
	post(2.2, 0.35, at(-5.2, 1.1, -2.3), C.woodDark, M.Wood, true)
	seat(Vector3.new(1.3, 0.25, 1.3), at(-5.2, 2.325, -2.3), C.leather, "Stool")
	plate(
		Vector3.new(-6.8, 7.85, -(LI - 0.09)),
		Vector3.new(0, 0, 1),
		Vector3.new(8.6, 0.6, 0.1),
		C.board,
		M.Wood,
		"WORKSHOP  ·  FIT UPGRADES HERE",
		C.gilt,
		BOARD_FONT,
		0.5
	)
	nameboard(-15.0, "WORKSHOP")
	nameboard(13.0, "STORES")
	-- the crew chest: a steamer trunk against the far wall, facing whoever comes in at the
	-- platform door, for the consumables the crew shares (Logic/CrewChest)
	local chestCf = at(6.25, 0, -4.75)
	solid(Vector3.new(3.0, 1.4, 1.5), chestCf * CFrame.new(0, 0.72, 0), C.woodDark, M.WoodPlanks)
	solid(Vector3.new(3.1, 0.3, 1.6), chestCf * CFrame.new(0, 1.57, 0), C.wood, M.Wood)
	for _, dx in { -0.85, 0.85 } do
		-- iron bands round the body and over the lid
		decor(Vector3.new(0.16, 1.46, 1.56), chestCf * CFrame.new(dx, 0.72, 0), C.iron, M.Metal)
		decor(Vector3.new(0.16, 0.34, 1.66), chestCf * CFrame.new(dx, 1.57, 0), C.iron, M.Metal)
	end
	for _, dx in { -1.47, 1.47 } do
		for _, dz in { -0.72, 0.72 } do
			-- brass corner caps on the lid
			decor(Vector3.new(0.24, 0.38, 0.24), chestCf * CFrame.new(dx, 1.57, dz), C.brass, M.Metal)
		end
	end
	-- the hasp, and a painted board naming it
	decor(Vector3.new(0.3, 0.42, 0.08), chestCf * CFrame.new(0, 1.38, 0.8), C.brass, M.Metal)
	local chestLabel =
		decor(Vector3.new(1.2, 0.34, 0.05), chestCf * CFrame.new(0, 0.7, 0.785), C.board, M.Wood)
	chestLabel.Name = "ChestLabel"
	Lettering.paint(chestLabel, Enum.NormalId.Back, "CREW STORES", {
		font = PLATE_FONT,
		canvas = Vector2.new(240, 68),
		light = 1,
		color = C.gilt,
		ground = C.board,
		wear = 0.5,
	})
	local chest = Kit.block(
		model,
		Vector3.new(3.1, 1.8, 1.7),
		chestCf * CFrame.new(0, 0.9, 0),
		Color3.new(),
		{ transparency = 1, collide = false, shadow = false }
	)
	chest.Name = "CrewChest"
	-- a map of the line on the blind front wall
	picture(19.38, 3.0, -1, 2)
	local noPassengers = plate(
		Vector3.new(19.3, 7.6, 0),
		Vector3.new(-1, 0, 0),
		Vector3.new(5.6, 0.62, 0.1),
		C.board,
		M.Wood,
		"NO PASSENGERS BEYOND THIS POINT",
		C.gilt,
		BOARD_FONT,
		0.5
	)
	SignArt.dress(noPassengers, Enum.NormalId.Front, "enamel_no_passengers")

	-- Footplate: the furnace ---------------------------------------------------------------------

	-- the firebox front, built round its fire-hole (z -1..1, y 1.5..3.1)
	local fx = 63.1
	solid(Vector3.new(0.6, 1.5, 5.8), at(fx, 0.75, 0), C.iron, M.Metal)
	solid(Vector3.new(0.6, 1.3, 5.8), at(fx, 3.75, 0), C.iron, M.Metal)
	for _, side in { -1, 1 } do
		solid(Vector3.new(0.6, 1.6, 1.9), at(fx, 2.3, side * 1.95), C.iron, M.Metal)
	end
	-- rivets round the plate, every other one (the train's parts slimmed, owner 12-09)
	for i = 0, 9, 2 do
		local z = -2.6 + i * 0.58 + 0.29
		ball(0.16, at(fx - 0.31, 4.22, z), C.ironLight, M.Metal)
		ball(0.16, at(fx - 0.31, 0.22, z), C.ironLight, M.Metal)
	end
	-- the fire inside: a bed of coals glowing behind the hole, the brick arch over it
	local fire = Kit.neon(model, Vector3.new(0.1, 1.5, 1.9), at(fx + 0.23, 2.3, 0), C.fire)
	fire.Name = "Firebox"
	fixtureLight(fire, IL.Train.Stove)
	decor(Vector3.new(0.5, 0.25, 1.96), at(fx + 0.02, 2.97, 0), C.brick, M.Brick)
	local flames = decor(Vector3.new(0.3, 0.3, 1.6), at(fx + 0.05, 1.7, 0), C.fire, M.SmoothPlastic)
	flames.Transparency = 1
	flames.Name = "FireFlame"
	local tongue = Instance.new("ParticleEmitter")
	tongue.Name = "Flames"
	tongue.Texture = "rbxasset://textures/particles/fire_main.dds"
	tongue.Color = ColorSequence.new(rgb(255, 196, 96), rgb(220, 60, 24))
	tongue.LightEmission = 1
	tongue.Rate = 18
	tongue.Lifetime = NumberRange.new(0.3, 0.55)
	tongue.Speed = NumberRange.new(1.2, 2.6)
	tongue.SpreadAngle = Vector2.new(18, 18)
	tongue.EmissionDirection = Enum.NormalId.Top
	tongue.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 0.1) })
	tongue.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	tongue.Parent = flames
	local sparks = Instance.new("ParticleEmitter")
	sparks.Name = "Sparks"
	sparks.Texture = "rbxasset://textures/particles/fire_sparks_main.dds"
	sparks.Color = ColorSequence.new(C.ember)
	sparks.LightEmission = 1
	sparks.Rate = 4
	sparks.Lifetime = NumberRange.new(0.4, 0.8)
	sparks.Speed = NumberRange.new(1.5, 3.5)
	sparks.SpreadAngle = Vector2.new(35, 35)
	sparks.EmissionDirection = Enum.NormalId.Left
	sparks.Acceleration = Vector3.new(0, 3, 0)
	sparks.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.14), NumberSequenceKeypoint.new(1, 0) })
	sparks.Parent = flames
	-- the fire-hole doors, swung open on the fire
	for _, side in { -1, 1 } do
		local angle = side * 100
		local hinge = Vector3.new(fx - 0.38, 2.3, side * 1.05)
		local open =
			Vector3.new(-math.sin(math.rad(math.abs(angle))), 0, side * -math.cos(math.rad(math.abs(angle))))
		local door = solid(
			Vector3.new(0.14, 1.5, 1.0),
			origin * CFrame.new(hinge + open * 0.52) * Kit.angles(0, angle, 0),
			C.ironLight,
			M.Metal
		)
		door.Name = "FireDoor"
		decor(
			Vector3.new(0.3, 0.12, 0.12),
			origin * CFrame.new(hinge + open * 0.9 + Vector3.new(0, 0.2, 0)) * Kit.angles(0, angle, 0),
			C.brass,
			M.Metal
		)
	end
	-- the deflector lip over the hole, and the brass ledge along the top of the plate
	decor(Vector3.new(0.5, 0.12, 2.2), at(fx - 0.46, 3.22, 0) * Kit.angles(0, 0, -25), C.ironLight, M.Metal)
	decor(Vector3.new(0.2, 0.15, 5.9), at(fx - 0.36, 4.47, 0), C.brass, M.Metal)
	-- the backhead over it: the boiler's gauges, glasses and regulator
	local bx = 63.25
	solid(Vector3.new(0.3, 3.8, 6.0), at(bx, 6.42, 0), C.iron, M.Metal)
	local function gauge(z: number, y: number, size: number, needle: number)
		Kit.cylinder(
			model,
			0.3,
			size,
			at(bx - 0.3, y, z),
			C.brass,
			{ material = M.Metal, collide = false, shadow = false }
		)
		Kit.cylinder(
			model,
			0.05,
			size - 0.2,
			at(bx - 0.475, y, z),
			C.enamelWhite,
			{ collide = false, shadow = false }
		)
		decor(
			Vector3.new(0.03, size * 0.36, 0.05),
			at(bx - 0.515, y, z) * CFrame.Angles(math.rad(needle), 0, 0) * CFrame.new(0, size * 0.18, 0),
			C.board
		)
	end
	gauge(-0.9, 7.4, 1.5, -40)
	gauge(0.95, 7.4, 1.0, 25)
	for _, side in { -1, 1 } do
		local z = side * 2.2
		disc(0.3, 0.4, at(bx - 0.32, 6.5, z), C.brass, M.Metal)
		disc(0.3, 0.4, at(bx - 0.32, 4.95, z), C.brass, M.Metal)
		Kit.post(
			model,
			1.25,
			0.22,
			at(bx - 0.32, 5.725, z),
			rgb(200, 220, 220),
			{ material = M.Glass, transparency = 0.4, collide = false, shadow = false }
		)
		post(0.6, 0.14, at(bx - 0.32, 5.4, z), rgb(110, 140, 156), M.Glass)
		-- the injector pipes running down beside the firebox
		post(4.4, 0.22, at(bx - 0.25, 2.2, side * 3.12), C.copper, M.Metal)
	end
	Kit.block(
		model,
		Vector3.new(0.14, 0.14, 2.4),
		origin * Kit.between(Vector3.new(bx - 0.4, 8.0, 0.1), Vector3.new(bx - 0.62, 7.0, 2.1)),
		C.brass,
		{ material = M.Metal, collide = false, shadow = false }
	)
	ball(0.26, at(bx - 0.62, 7.0, 2.1), C.brass, M.Metal)
	-- on the backhead's top edge (it floated above and in front of it)
	local gaugeLamp = Kit.neon(model, Vector3.new(0.3, 0.2, 0.5), at(bx - 0.3, 8.42, 0), C.warm)
	gaugeLamp.Name = "GaugeLamp"
	fixtureLight(gaugeLamp, IL.Train.GaugeLamp)
	-- brass labels on the backhead
	for _, label in
		{
			{ text = "FIREBOX", y = 4.8, z = 0, w = 1.8 },
			{ text = "BOILER", y = 6.45, z = -0.9, w = 1.1 },
			{ text = "WATER", y = 4.55, z = -2.2, w = 0.8 },
			{ text = "WATER", y = 4.55, z = 2.2, w = 0.8 },
			{ text = "REGULATOR", y = 8.35, z = 1.4, w = 1.3 },
		}
	do
		plate(
			Vector3.new(bx - 0.18, label.y, label.z),
			Vector3.new(-1, 0, 0),
			Vector3.new(label.w, 0.3, 0.05),
			C.brass,
			M.Metal,
			label.text,
			C.board,
			PLATE_FONT,
			1
		)
	end
	-- the reverser on its pedestal and the brake handle, on the driver's side
	solid(Vector3.new(0.8, 2.6, 0.8), at(61.2, 1.3, -4.7), C.iron, M.Metal)
	Kit.cylinder(
		model,
		0.14,
		1.4,
		at(60.75, 3.0, -4.7),
		C.ironLight,
		{ material = M.Metal, collide = false, shadow = false }
	)
	ball(0.2, at(60.65, 3.55, -4.7), C.brass, M.Metal)
	plate(
		Vector3.new(60.79, 2.2, -4.7),
		Vector3.new(-1, 0, 0),
		Vector3.new(0.7, 0.24, 0.05),
		C.brass,
		M.Metal,
		"REVERSER",
		C.board,
		PLATE_FONT,
		1
	)
	-- the brake handle, on its quadrant against the cab side (it hung a third of a stud off it)
	decor(Vector3.new(0.14, 1.4, 0.14), at(62.2, 4.1, -5.86) * Kit.angles(0, 0, 20), C.ironLight, M.Metal)
	-- the whistle chain from the roof
	post(1.7, 0.05, at(61.4, 8.45, -2.6), C.iron, M.Metal)
	post(0.4, 0.14, at(61.4, 7.4, -2.6), C.wood, M.Wood)
	-- the crew's tip-up seats on the cab sides, sat with your back to the side sheet: facing the boiler,
	-- the outer arm went through the cab wall (owner's run, 12-09)
	for _, side in { -1, 1 } do
		solid(Vector3.new(1.2, 0.5, 0.3), at(61.0, 1.95, side * 5.82), C.woodDark, M.Wood)
		seat(
			Vector3.new(1.3, 0.25, 1.2),
			at(61.0, 2.3, side * 5.15) * Kit.angles(0, if side > 0 then 0 else 180, 0),
			C.wood,
			if side < 0 then "Driver's seat" else "Fireman's seat"
		)
	end
	-- coal spilt from the tender, and the fireman's shovel against the firebox
	for i = 0, 7 do
		local size = 0.5 + (i % 3) * 0.25
		ball(size, at(52.9 + (i % 4) * 0.55, size * 0.35, -1.6 + i * 0.42), C.coal, M.Slate)
	end
	-- the fireman's heap, to the left of where he stands to fire (Config/Stoking.Swing), the coal he shovels
	-- from: broken angular lumps, big ones settled at the bottom, smaller ones slid down the slope
	local heap = Random.new(1606)
	for n = 1, 30 do
		local r = math.sqrt(heap:NextNumber()) * 1.1
		local angle = heap:NextNumber(0, math.pi * 2)
		local rise = (1 - r / 1.1) * 1.05
		local big = 0.42 + (1 - r / 1.1) * 0.25 + heap:NextNumber(0, 0.15)
		local size = Vector3.new(
			big * heap:NextNumber(0.8, 1.5),
			big * heap:NextNumber(0.6, 1),
			big * heap:NextNumber(0.8, 1.4)
		)
		decor(
			size,
			at(61.6 + math.cos(angle) * r * 0.85, rise + size.Y * 0.35, -2.6 + math.sin(angle) * r)
				* Kit.angles(heap:NextNumber(-35, 35), heap:NextNumber(0, 180), heap:NextNumber(-35, 35)),
			if n % 5 == 0 then rgb(40, 38, 36) else C.coal,
			M.Slate
		)
	end
	local shaft = Kit.cylinder(
		model,
		3.2,
		0.16,
		at(61.9, 1.9, 2.95) * Kit.angles(0, 0, 62),
		C.wood,
		{ material = M.Wood, collide = false, shadow = false }
	)
	shaft.Name = "ShovelShaft" -- taken up while someone fires (Controllers/CharacterAnimator)
	local blade =
		decor(Vector3.new(0.9, 0.08, 1.1), at(62.45, 0.42, 2.95) * Kit.angles(0, 0, 62), C.ironLight, M.Metal)
	blade.Name = "ShovelBlade"
	-- the footplate's lamp, hung on a short chain from the cab roof over where the fireman works: an iron
	-- hurricane lamp (cap, wire guard round the chimney glass, oil fount), its amber reaching the heap and
	-- the fire-hole but not the cab's corners
	do
		local lx, lz = 59.6, -1.3
		local roofY = dims.ceilingAt(lx, lz)
		local glassY = roofY - 1.85
		post(roofY - (glassY + 0.55), 0.05, at(lx, (roofY + glassY + 0.55) / 2, lz), C.iron, M.Metal)
		Kit.cylinder(model, 0.12, 0.42, at(lx, glassY + 0.5, lz) * Kit.angles(0, 0, 90), C.iron, {
			material = M.Metal,
			collide = false,
			shadow = false,
		})
		Kit.cylinder(model, 0.06, 0.5, at(lx, glassY + 0.43, lz) * Kit.angles(0, 0, 90), C.iron, {
			material = M.Metal,
			collide = false,
			shadow = false,
		})
		for i = 0, 3 do
			local a = i * math.pi / 2 + math.pi / 4
			post(
				0.62,
				0.03,
				at(lx + math.cos(a) * 0.19, glassY + 0.1, lz + math.sin(a) * 0.19),
				C.iron,
				M.Metal
			)
		end
		local glass = Kit.neon(model, Vector3.new(0.26, 0.46, 0.26), at(lx, glassY + 0.1, lz), C.warm)
		glass.Name = "CabLamp"
		glass.Transparency = 0.25
		Kit.cylinder(model, 0.16, 0.44, at(lx, glassY - 0.25, lz) * Kit.angles(0, 0, 90), C.brass, {
			material = M.Metal,
			collide = false,
			shadow = false,
		})
		fixtureLight(glass, IL.Train.CabLamp)
	end
	nameboard(55.6, "FOOTPLATE")

	-- Outside: boards along each car's cant rail, the engine's name on her cab ----------------------

	local function carBoard(x: number, length: number, text: string)
		for _, side in { -1, 1 } do
			local center = Vector3.new(x, 8.15, side * 6.64)
			plate(
				center,
				Vector3.new(0, 0, side),
				Vector3.new(length, 0.62, 0.12),
				C.board,
				M.Wood,
				text,
				C.gilt,
				BOARD_FONT,
				0.6
			)
		end
	end
	carBoard(-78, 11, "GUARD'S VAN")
	carBoard(-53.75, 14, "LAST TRAIN OUT")
	carBoard(-32.25, 14, "CREW SALOON")
	carBoard(-10.75, 12, "WORKSHOP")
	carBoard(10.75, 12, "STORES")
	for _, side in { -1, 1 } do
		-- the tender's lettering, gilt straight on the paint
		local lettering = decor(Vector3.new(16, 1.8, 0.05), at(36, 3.5, side * 6.53), C.gilt, M.SmoothPlastic)
		lettering.Transparency = 1
		lettering.Name = "TenderLettering"
		letter(
			lettering,
			if side > 0 then Enum.NormalId.Back else Enum.NormalId.Front,
			"LAST TRAIN OUT",
			C.gilt,
			BOARD_FONT,
			Vector2.new(1600, 180),
			0.7
		)
		-- the engine's brass nameplate on her cab side
		local namePlate = plate(
			Vector3.new(54.3, 4.8, side * 6.54),
			Vector3.new(0, 0, side),
			Vector3.new(3.0, 0.9, 0.08),
			C.brass,
			M.Metal,
			"LAST LIGHT  No. 1931",
			rgb(110, 26, 24),
			PLATE_FONT,
			1
		)
		namePlate.Name = "Nameplate"
	end

	for _, job in jobs do
		InteriorDress.dress(model, job.blocks, job.list)
	end
	return { seats = seats, chest = chest, bell = bell }
end

return TrainInterior

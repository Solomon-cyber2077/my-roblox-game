--!strict
--[[
	A paper railway ticket, drawn from a TicketModel.View. Host-agnostic: the junction ballot
	uses the full ticket, the station board and summary can use the read-only stub.

	  Ticket.full(view, opts)  card stock with an uneven edge, a perforated stub holding the
	                           serial, a punched string hole and the countdown dial; the station
	                           type and name (one line, shrinks to fit); a wax danger seal with
	                           chalk tallies on its own DANGER line; the vote button, the flap
	                           (unfolded, the leg's km and coal on one line, and a warning when
	                           the bunker is short) and a layer for stamps. Returns a handle.
	  Ticket.stub(view, opts)  the same ticket torn short: serial, type, name, seal, km, coal.

	A sealed mystery (view.mystery) prints only question marks (the soot smudge is frozen), and where the wax seal
	would be a small lantern flickers in a neutral lamp colour, never a danger colour. It has
	no flap: there is no dossier to unfold.

	It leans by its route id (TicketModel.tilt) so it sits the same way every redraw. Every
	button is at least 44 px and shows a brass ring under gamepad focus.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Aboard = require(ReplicatedStorage.Shared.Config.Aboard)
local TicketModel = require(ReplicatedStorage.Shared.Logic.TicketModel)

local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Ticket = {}

local HEAD = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)
local HEAD_LIGHT = Font.new("rbxasset://fonts/families/Merriweather.json")
local BODY = Theme.Font.type

local PAPER = Theme.Color.paper
local PAPER_SHADE = Theme.Color.paperShade
local INK = Theme.Color.ink
local INK_SOFT = Theme.Color.inkSoft
local WAX = Color3.fromRGB(146, 26, 30)
local WAX_DARK = Color3.fromRGB(92, 14, 18)
local HOLE = Color3.fromRGB(18, 16, 16)
local SOOT = Color3.fromRGB(58, 52, 48)
local LAMP = Color3.fromRGB(150, 36, 30) -- a mystery's lantern: lit by the blood moon, guttering
local LAMP_DIM = Color3.fromRGB(64, 12, 12)
local LAMP_INK = Color3.fromRGB(150, 110, 52) -- old-gold ink: a lit lamp stamped on the card (Config/Aboard)

local W, H = 224, 214 -- folded; open, the ticket drops DETAIL px more for the leg's line or two
local DETAIL = 34
local PAD = 14
local STUB = 38 -- height of the stub above the perforation
local HIT = 44 -- smallest hit target
local DIAL = 32
local PUNCH_SECONDS = 0.14
local SLACK_TILT = 5
local SLACK_DROP = 12

export type Opts = {
	routeId: string,
	buttonText: string?,
	selected: boolean?,
	onVote: (() -> ())?,
	onFlap: (() -> ())?,
	flapOpen: boolean?,
	-- the whole ticket face casts the vote (touch screens: the vote button alone is under a thumb's
	-- width at our UI scale; the flap and the button stay on top and keep their own taps)
	wholeTap: boolean?,
	LayoutOrder: number?,
}

export type Handle = {
	slot: Frame,
	body: Frame,
	stamps: Frame,
	button: TextButton,
	flap: TextButton,
	setSelected: (selected: boolean, text: string, inert: boolean?) -> (),
	setFlap: (open: boolean) -> (),
	setDial: (sweep: number, numeral: number?) -> (),
	punch: () -> (),
	slacken: () -> (),
}

-- A brass ring shown round whichever button the gamepad has selected.
local function focusRing(): Frame
	local ring = Ui.new("Frame", {
		Name = "Focus",
		Size = UDim2.new(1, 8, 1, 8),
		Position = UDim2.fromOffset(-4, -4),
		BackgroundTransparency = 1,
	})
	Ui.corner(4).Parent = ring
	Ui.stroke(Theme.Color.caution, 3, 0).Parent = ring
	return ring
end

local function circle(name: string, size: number, color: Color3, parent: Instance, z: number): Frame
	local frame = Ui.new("Frame", {
		Name = name,
		Size = UDim2.fromOffset(size, size),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	})
	Ui.corner(size // 2).Parent = frame
	return frame
end

local function label(
	parent: Instance,
	text: string,
	font: Font,
	size: number,
	color: Color3,
	z: number
): TextLabel
	local l = Ui.text({ Text = text, Font = font, TextSize = size, Color = color })
	l.ZIndex = z
	l.Parent = parent
	return l
end

-- Shrinks a one-line label to fit its box rather than clipping it.
local function shrink(l: TextLabel, max: number, min: number)
	l.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = max, MinTextSize = min, Parent = l })
end

-- Card stock: gradient, hairline, and a ragged edge top and bottom seeded by the route.
local function stock(parent: Instance, size: UDim2, routeId: string, z: number): Frame
	local paper = Ui.new("Frame", {
		Name = "Paper",
		Size = size,
		BackgroundColor3 = PAPER,
		BorderSizePixel = 0,
		ZIndex = z,
		Parent = parent,
	})
	Ui.corner(2).Parent = paper
	Ui.stroke(INK, 1, 0.5).Parent = paper
	-- lamp-lit from above: the foot of the card falls into the carriage's shadow
	Ui.new("UIGradient", {
		Rotation = 80,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(226, 218, 206)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(176, 160, 142)),
		}),
		Parent = paper,
	})
	-- smoke, foxing and a scorched rim, then fibre grain over the whole face
	Ui.new("ImageLabel", {
		Name = "Age",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = Theme.Image.card.id,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Theme.Image.card.slice,
		SliceScale = Theme.Slice.card,
		ZIndex = z,
		Parent = paper,
	})
	Ui.new("ImageLabel", {
		Name = "Grain",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = Theme.Image.paperGrain,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = UDim2.fromOffset(256, 256),
		ImageTransparency = 0.62,
		ZIndex = z,
		Parent = paper,
	})
	local nibs = 14
	for i = 1, nibs do
		for _, top in { true, false } do
			local depth = 1 + math.floor(TicketModel.hash(`{routeId}:{i}:{top}`) * 3)
			Ui.new("Frame", {
				Name = "Edge",
				Size = UDim2.new(1 / nibs, -2, 0, depth),
				Position = UDim2.new((i - 1) / nibs, 1, if top then 0 else 1, if top then -depth else 0),
				BackgroundColor3 = if top then PAPER else PAPER:Lerp(PAPER_SHADE, 0.4),
				BorderSizePixel = 0,
				ZIndex = z,
				Parent = paper,
			})
		end
	end
	return paper
end

-- How far the poured wax spreads past the seal's disc, as a share of the disc.
local WAX_SPREAD = 1.7

-- One hand-drawn tally centred on (x, y), `height` tall: two pulls of the pencil meeting at a
-- slight kink, pressed hard where it lands and thinning as it lifts off, with a dry skip in the
-- middle. Seeded by `key`, so a ticket's marks come out the same every time it is drawn.
local function tally(parent: Instance, key: string, x: number, y: number, height: number, z: number)
	local lean = 4 + (TicketModel.hash(`{key}:lean`) - 0.5) * 5 -- a right hand leans its marks a little
	local bend = lean + (TicketModel.hash(`{key}:bend`) - 0.5) * 7
	local skip = 0.3 + TicketModel.hash(`{key}:skip`) * 0.4
	local upper = math.floor(height * 0.55)
	local lower = height - upper + 1 -- overlaps the joint by a pixel so the kink never gaps
	local jx, jy = x, y - height / 2 + upper -- the joint
	-- Rotation turns a frame about its centre, so each pull is placed by its centre: the upper one
	-- reaches up from the joint along `lean`, the lower one down along `bend`
	local function pull(
		name: string,
		length: number,
		width: number,
		angle: number,
		up: boolean,
		fade: { number }
	)
		local r = math.rad(angle)
		local sign = if up then 1 else -1
		local stroke = Ui.new("Frame", {
			Name = name,
			Size = UDim2.fromOffset(width, length),
			Position = UDim2.fromOffset(
				jx + sign * math.sin(r) * length / 2,
				jy - sign * math.cos(r) * length / 2
			),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Rotation = angle,
			BackgroundColor3 = INK,
			BorderSizePixel = 0,
			ZIndex = z,
			Parent = parent,
		})
		Ui.corner(1).Parent = stroke
		local keys = {}
		for k = 1, #fade, 2 do
			table.insert(keys, NumberSequenceKeypoint.new(fade[k], fade[k + 1]))
		end
		Ui.new("UIGradient", { -- top to bottom along the pull
			Rotation = 90,
			Transparency = NumberSequence.new(keys),
			Parent = stroke,
		})
	end
	pull("Tally", upper, 3, lean, true, { 0, 0, skip - 0.12, 0.06, skip, 0.25, skip + 0.12, 0.08, 1, 0.1 })
	pull("TallyTail", lower, 3, bend, false, { 0, 0.1, 0.6, 0.18, 1, 0.45 })
end

-- The wax seal holding the danger number at (x, y); its chalk tallies start at (tallyX, y).
local function seal(
	parent: Instance,
	s: TicketModel.Seal,
	x: number,
	y: number,
	size: number,
	z: number,
	tallyX: number
)
	-- poured wax (a Blender render: sheen, ragged rim, the company wheel pressed in), turned so
	-- no two seals on the board sit alike
	Ui.new("ImageLabel", {
		Name = "Wax",
		Size = UDim2.fromOffset(math.floor(size * WAX_SPREAD), math.floor(size * WAX_SPREAD)),
		Position = UDim2.fromOffset(x + size / 2, y + size / 2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = math.floor(TicketModel.hash(`{s.number}:{s.strokes}:wax`) * 360),
		BackgroundTransparency = 1,
		Image = Theme.Image.wax,
		ZIndex = z,
		Parent = parent,
	})
	local disc = circle("Seal", size, WAX, parent, z + 1)
	disc.Position = UDim2.fromOffset(x + size / 2, y + size / 2)
	disc.BackgroundTransparency = 1 -- the render is the seal; the disc only carries the number
	local n = label(disc, tostring(s.number), HEAD, math.floor(size * 0.55), Theme.Color.white, z + 2)
	n.Size = UDim2.fromScale(1, 1)
	n.TextXAlignment = Enum.TextXAlignment.Center
	Ui.stroke(WAX_DARK, 1.5, 0).Parent = n -- pressed into the wax, not printed on it
	for i = 1, s.strokes do
		tally(parent, `{s.number}:{i}`, tallyX + 2 + (i - 1) * 8, y + size / 2, math.floor(size * 0.6), z)
	end
end

-- Soot rubbed over a mystery's name: a few thin smears seeded by the route, kept to the name's line
-- so the description below stays readable.
-- Frozen 11-10 (owner: low quality for now), kept for when it returns.
local function _smudge(parent: Instance, routeId: string, y: number, height: number, z: number): Frame
	local cover = Ui.new("Frame", {
		Name = "Smudge",
		Size = UDim2.new(1, -PAD, 0, height),
		Position = UDim2.fromOffset(PAD // 2, y),
		BackgroundTransparency = 1,
		ZIndex = z,
		Parent = parent,
	})
	for i = 1, 3 do
		local h = TicketModel.hash(`{routeId}:smudge:{i}`)
		local smear = Ui.new("Frame", {
			Name = "Smear",
			Size = UDim2.new(0.45 + h * 0.4, 0, 0, 8 + math.floor(h * 6)),
			Position = UDim2.fromScale(0.05 + (1 - h) * 0.3, 0.25 * i),
			AnchorPoint = Vector2.new(0, 0.5),
			Rotation = -1.5 + h * 3,
			BackgroundColor3 = SOOT,
			BackgroundTransparency = 0.3 + h * 0.2,
			BorderSizePixel = 0,
			ZIndex = z,
			Parent = cover,
		})
		Ui.corner(8).Parent = smear
	end
	return cover
end

-- Danger as lamps (Config/Aboard.DangerLamps): `count` stamped lamps left to right from (x, y),
-- the first `lit` of them alight. `unknown` (a sealed mystery) marks every lamp "?".
local function lampRow(
	parent: Instance,
	lit: number,
	count: number,
	x: number,
	y: number,
	size: number,
	z: number,
	unknown: boolean?
)
	-- Each lamp is rubber-stamped in the card's own inks (owner, 11-26: the glossy lenses pulled away
	-- from the cards; no red or green): a lamp's cap, glass ring and foot in ink, the glass filled with
	-- old-gold ink and four short rays when lit, left open when dark; the rubber's misses knocked out
	-- in paper over the top.
	local function bar(mark: Frame, w: number, h: number, px: number, py: number, rot: number?)
		Ui.new("Frame", {
			Size = UDim2.fromOffset(w, h),
			Position = UDim2.fromOffset(px, py),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Rotation = rot or 0,
			BackgroundColor3 = INK,
			BackgroundTransparency = 0.08,
			BorderSizePixel = 0,
			ZIndex = z + 1,
			Parent = mark,
		})
	end
	for i = 1, count do
		local on = i <= lit and not unknown
		local mark = Ui.new("Frame", {
			Name = if on then "LampLit" else "LampDark",
			Size = UDim2.fromOffset(size, size),
			Position = UDim2.fromOffset(x + (i - 1) * (size + 4), y),
			Rotation = (TicketModel.hash(`lamp{i}:{lit}:{count}`) * 2 - 1) * 6,
			BackgroundTransparency = 1,
			ZIndex = z,
			Parent = parent,
		}) :: Frame
		local c, glass = size / 2, math.floor(size * 0.56)
		bar(mark, size * 0.46, math.max(2, size * 0.11), c, size * 0.14) -- the cap
		bar(mark, size * 0.38, math.max(2, size * 0.1), c, size * 0.88) -- the foot
		local ring = circle("Glass", glass, LAMP_INK, mark, z + 1)
		ring.Position = UDim2.fromOffset(c, size * 0.52)
		ring.BackgroundTransparency = if on then 0.12 else 1
		Ui.stroke(INK, 2, 0.08).Parent = ring
		if on then
			local r = glass / 2 + size * 0.1
			for _, deg in { -150, -30, 150, 30 } do
				local a = math.rad(deg)
				bar(mark, size * 0.16, 2, c + math.cos(a) * r, size * 0.52 + math.sin(a) * r, deg)
			end
		end
		if unknown then
			local q = label(ring, "?", HEAD, math.floor(size * 0.42), INK, z + 2)
			q.Size = UDim2.fromScale(1, 1)
			q.TextXAlignment = Enum.TextXAlignment.Center
		end
		Ui.new("ImageLabel", { -- where the rubber missed
			Name = "Grunge",
			Size = UDim2.fromScale(1.2, 1.2),
			Position = UDim2.fromScale(-0.1, -0.1),
			BackgroundTransparency = 1,
			Image = Theme.Image.grunge,
			ImageColor3 = PAPER,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(60, 60),
			ImageTransparency = 0.3,
			ZIndex = z + 3,
			Parent = mark,
		})
	end
end

-- A mystery's lantern in place of the seal: a neutral glow that flickers.
local function lantern(parent: Instance, x: number, y: number, size: number, z: number)
	local halo = circle("LanternHalo", size + 10, LAMP, parent, z)
	halo.Position = UDim2.fromOffset(x + size / 2, y + size / 2)
	halo.BackgroundTransparency = 0.75
	local glass = circle("Lantern", size - 8, LAMP, parent, z + 1)
	glass.Position = halo.Position
	Ui.stroke(INK, 2, 0.1).Parent = glass
	local q = label(glass, "?", HEAD, math.floor(size * 0.5), Theme.Color.white, z + 2)
	q.Size = UDim2.fromScale(1, 1)
	q.TextXAlignment = Enum.TextXAlignment.Center
	local flicker = TweenInfo.new(0.23, Enum.EasingStyle.Bounce, Enum.EasingDirection.InOut, -1, true)
	Ui.tween(glass, { BackgroundColor3 = LAMP_DIM }, flicker)
	Ui.tween(
		halo,
		{ BackgroundTransparency = 0.95 },
		TweenInfo.new(0.37, Enum.EasingStyle.Bounce, Enum.EasingDirection.InOut, -1, true)
	)
end

function Ticket.full(view: TicketModel.View, opts: Opts): Handle
	local tilt = TicketModel.tilt(opts.routeId)
	local slot = Ui.new("Frame", {
		Name = "Ticket",
		Size = UDim2.fromOffset(W, H),
		Position = UDim2.fromScale(0.5, 0.5), -- centred on the route board's taller slots
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		LayoutOrder = opts.LayoutOrder or 0,
	})
	local body = Ui.new("Frame", {
		Name = "Body",
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = tilt,
		BackgroundTransparency = 1,
		Parent = slot,
	})
	-- its shadow on the table
	local shadow = Ui.new("Frame", {
		Name = "Shadow",
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromOffset(4, 6),
		BackgroundColor3 = Theme.Color.black,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = body,
	})
	Ui.corner(2).Parent = shadow
	local paper = stock(body, UDim2.fromScale(1, 1), opts.routeId, 2)
	local selectedRim = Ui.stroke(Theme.Color.ember, 3, 1) -- your pick glows like a lamp wick
	selectedRim.Name = "Selected"
	selectedRim.Parent = paper

	-- The stub: string hole, serial, dial; then the perforation
	local hole = circle("StringHole", 9, HOLE, paper, 4)
	hole.Position = UDim2.fromOffset(PAD + 2, STUB / 2)
	local serial = label(paper, view.serial, HEAD, 15, INK, 4)
	serial.Position = UDim2.fromOffset(PAD + 14, 8)
	serial.Size = UDim2.fromOffset(100, 22)
	-- the countdown dial: a little brass-cased watch like the conductor's, its red hand sweeping
	-- the vote; the seconds show in its face for the last ten
	local dial = circle("Dial", DIAL, PAPER, paper, 4)
	dial.Position = UDim2.new(1, -PAD - DIAL / 2, 0, STUB / 2 + 1)
	local bezel = Ui.stroke(Theme.Color.brass, 2, 0)
	bezel.Parent = dial
	Ui.new("UIGradient", {
		Rotation = 45,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(120, 110, 100)),
		Parent = bezel,
	})
	Ui.new("UIGradient", { -- the aged face
		Rotation = 70,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(214, 206, 190)),
			ColorSequenceKeypoint.new(0.45, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(196, 184, 166)),
		}),
		Parent = dial,
	})
	local crown = Ui.new("Frame", {
		Name = "Crown",
		Size = UDim2.fromOffset(6, 3),
		Position = UDim2.new(0.5, 0, 0, -4),
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundColor3 = Theme.Color.brass,
		BorderSizePixel = 0,
		ZIndex = 4,
		Parent = dial,
	})
	Ui.corner(1).Parent = crown
	for i = 0, 11 do
		local mark = Ui.new("Frame", {
			Size = UDim2.fromScale(1, 1),
			Rotation = i * 30,
			BackgroundTransparency = 1,
			ZIndex = 5,
			Parent = dial,
		})
		local major = i % 3 == 0
		Ui.new("Frame", {
			Size = UDim2.fromOffset(if major then 2 else 1, if major then 4 else 2),
			Position = UDim2.new(0.5, 0, 0, 1),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundColor3 = if major then INK else INK_SOFT,
			BackgroundTransparency = if major then 0 else 0.3,
			BorderSizePixel = 0,
			ZIndex = 5,
			Parent = mark,
		})
	end
	local spindle = Ui.new("Frame", {
		Name = "Hand",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = dial,
	})
	-- tapered: a fine tip, a broader root, and a short tail past the cap
	for _, piece in { { 1, 4, 6 }, { 2, 10, 6 }, { 1, DIAL / 2, 5 } } do
		Ui.new("Frame", {
			Size = UDim2.fromOffset(piece[1], piece[3]),
			Position = UDim2.new(0.5, 0, 0, piece[2]),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundColor3 = Theme.Color.signal,
			BorderSizePixel = 0,
			ZIndex = 6,
			Parent = spindle,
		})
	end
	circle("Cap", 4, Theme.Color.brass, dial, 7).Position = UDim2.fromScale(0.5, 0.5)
	local numeral = label(dial, "", HEAD, 14, Theme.Color.signal, 7)
	numeral.Size = UDim2.fromScale(1, 1)
	numeral.TextXAlignment = Enum.TextXAlignment.Center
	numeral.BackgroundColor3 = PAPER
	numeral.Visible = false
	local perforation = Ui.new("Frame", {
		Name = "Perforation",
		Size = UDim2.new(1, -16, 0, 4),
		Position = UDim2.fromOffset(8, STUB),
		BackgroundTransparency = 1,
		ZIndex = 4,
		Parent = paper,
	})
	Ui.list(Enum.FillDirection.Horizontal, 5, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center).Parent =
		perforation
	for i = 1, 22 do
		local dot = Ui.new("Frame", {
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = PAPER_SHADE,
			BorderSizePixel = 0,
			LayoutOrder = i,
			ZIndex = 4,
			Parent = perforation,
		})
		Ui.corner(2).Parent = dot
	end

	-- What the line is
	local y = STUB + 10
	local kind = label(paper, view.kind, BODY, 13, INK_SOFT, 4)
	kind.Position = UDim2.fromOffset(PAD, y)
	kind.Size = UDim2.new(1, -PAD * 2, 0, 16)
	shrink(kind, 13, 9)
	y += 15
	local name = label(paper, view.name, HEAD, 18, INK, 4)
	Ui.pressInk(name, Theme.Color.paper)
	name.Position = UDim2.fromOffset(PAD, y)
	name.Size = UDim2.new(1, -PAD * 2, 0, 22)
	shrink(name, 18, 9)
	y += 24
	y += 2
	-- the soot smudge over a mystery's name is frozen (owner, 11-10: low quality for now);
	-- the name is only question marks (Config/Mystery.Name)

	-- DANGER on its own line, then the seal
	local asLamps = Aboard.DangerLamps.Enabled
	local dangerTitle = label(
		paper,
		if asLamps
			then (if view.mystery then "LAMPS  UNKNOWN" else "LAMPS LIT")
			elseif view.mystery then "DANGER  UNKNOWN"
			else "DANGER",
		HEAD,
		13,
		INK_SOFT,
		4
	)
	-- The seal sits in the empty right of the danger rows, its poured wax kept inside the paper
	-- and clear of the name above, the title and tallies to its left and the button below.
	local SEAL = 32
	local waxHalf = math.ceil(SEAL * WAX_SPREAD / 2)
	local sealX = W - PAD // 2 - waxHalf - SEAL // 2 -- the wax's right edge stays PAD/2 inside the paper
	local waxLeft = sealX + SEAL // 2 - waxHalf
	dangerTitle.Position = UDim2.fromOffset(PAD, y)
	dangerTitle.Size = UDim2.fromOffset(waxLeft - PAD - 4, 14)
	shrink(dangerTitle, 11, 8)
	y += 16
	-- the seal centred on the tally row, nudged up so its wax never reaches the button
	if asLamps and (view.seal or view.mystery) then
		-- the line's lamps where the seal sat: lit for a safer stop, dark for a worse one
		local lit, count = TicketModel.lamps(view.tier)
		local size = SEAL - 2
		local rowW = count * size + (count - 1) * 4
		lampRow(
			paper,
			if view.mystery then 0 else lit,
			count,
			sealX + SEAL - rowW,
			y - 4,
			size,
			5,
			view.mystery
		)
	elseif view.seal then
		seal(paper, view.seal, sealX, y - 4, SEAL, 4, PAD)
	elseif view.mystery then
		lantern(paper, sealX, y - 4, SEAL, 4)
	end
	-- the stamps pile up between the tallies and the seal
	local stampsX = PAD + 3 * 8 + 10
	local stamps = Ui.new("Frame", {
		Name = "Stamps",
		Size = UDim2.fromOffset(waxLeft - 4 - stampsX, 50),
		Position = UDim2.fromOffset(stampsX, y - 2),
		BackgroundTransparency = 1,
		ZIndex = 6,
		Parent = paper,
	})
	y += 50

	-- Unfolded, one or two short lines: the leg's length and coal, and a warning when the
	-- bunker cannot pay for it
	local detail = label(
		paper,
		if view.coal then `{view.distanceKm} KM  ·  {view.coal.lumps} COAL` else `{view.distanceKm} KM`,
		HEAD,
		14,
		INK,
		4
	)
	detail.Position = UDim2.fromOffset(PAD, y)
	detail.Size = UDim2.new(1, -PAD * 2, 0, 16)
	detail.Visible = false
	local warning = label(paper, "NOT ENOUGH COAL: THE HULL SUFFERS", HEAD, 12, Theme.Color.signal, 4)
	warning.Position = UDim2.fromOffset(PAD, y + 16)
	warning.Size = UDim2.new(1, -PAD * 2, 0, 15)
	shrink(warning, 12, 9)
	warning.Visible = false

	local face: TextButton? = nil
	if opts.wholeTap and opts.onVote then
		local faceButton = Ui.new("TextButton", {
			Name = "Face",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			Selectable = false,
			ZIndex = 4, -- over the print, under the vote button (5) and the flap
			Parent = paper,
		})
		faceButton.Activated:Connect(opts.onVote)
		face = faceButton
	end

	-- The vote button and the fold-out flap that lays out the dossier
	local button = Ui.button(opts.buttonText or "TAKE THIS LINE", "Secondary", opts.onVote, {
		Name = "Vote",
		Size = UDim2.new(1, -PAD * 2 - HIT - 6, 0, HIT),
		Position = UDim2.new(0, PAD, 1, -HIT - 10),
		TextSize = 14,
	})
	button.FontFace = HEAD
	button.ZIndex = 5
	button.SelectionImageObject = focusRing()
	button.Parent = paper
	local flap = Ui.new("TextButton", {
		Name = "Flap",
		Size = UDim2.fromOffset(HIT, HIT),
		Position = UDim2.new(1, -PAD, 1, -HIT - 10),
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Theme.Color.leather,
		AutoButtonColor = false,
		Text = "",
		Selectable = true,
		ZIndex = 5,
		Parent = paper,
	})
	flap.SelectionImageObject = focusRing()
	Ui.corner(2).Parent = flap
	local flapRim = Ui.stroke(Theme.Color.brass, 1, 0.5)
	flapRim.Parent = flap
	-- the dog-ear folded down in its corner
	local fold = Ui.new("Frame", {
		Name = "Fold",
		Size = UDim2.fromOffset(16, 16),
		Position = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = 45,
		BackgroundColor3 = PAPER,
		BorderSizePixel = 0,
		ZIndex = 6,
		Parent = flap,
	})
	Ui.stroke(INK_SOFT, 1, 0.5).Parent = fold
	flap.ClipsDescendants = true
	local chevron = Ui.new("Frame", {
		Size = UDim2.fromOffset(14, 9),
		Position = UDim2.fromScale(0.5, 0.55),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		ZIndex = 7,
		Parent = flap,
	})
	for _, arm in { { 4, 45 }, { 10, -45 } } do
		Ui.new("Frame", {
			Size = UDim2.fromOffset(8, 2),
			Position = UDim2.fromOffset(arm[1], 4),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Rotation = arm[2],
			BackgroundColor3 = Theme.Color.brassLight,
			BorderSizePixel = 0,
			ZIndex = 7,
			Parent = chevron,
		})
	end
	flap.MouseEnter:Connect(function()
		Ui.tween(flapRim, { Transparency = 0 })
	end)
	flap.MouseLeave:Connect(function()
		Ui.tween(flapRim, { Transparency = 0.5 })
	end)
	if opts.onFlap then
		flap.Activated:Connect(opts.onFlap)
	end
	flap.Visible = not view.mystery

	local punched: Frame? = nil
	local handle: Handle = {
		slot = slot,
		body = body,
		stamps = stamps,
		button = button,
		flap = flap,
		setSelected = function(selected: boolean, text: string, inert: boolean?)
			selectedRim.Transparency = if selected then 0 else 1
			-- a vote already cast (or the only line) changes nothing on a press: no key sound
			button:SetAttribute("Inert", inert == true)
			if face then
				face:SetAttribute("Inert", inert == true)
			end
			button.Text = text
			Ui.setButtonStyle(button, if selected then "Primary" else "Secondary")
		end,
		setFlap = function(open: boolean)
			open = open and not view.mystery
			chevron.Rotation = if open then 180 else 0
			slot.Size = UDim2.fromOffset(W, if open then H + DETAIL else H)
			detail.Visible = open
			warning.Visible = open and view.short
			flap.BackgroundColor3 = if open then Theme.Color.signalDark else Theme.Color.leather
		end,
		setDial = function(sweep: number, n: number?)
			spindle.Rotation = sweep * 360
			numeral.Visible = n ~= nil
			numeral.Text = if n then tostring(n) else ""
		end,
		punch = function()
			if punched then
				return
			end
			local p = circle("Punch", 1, HOLE, paper, 8)
			p.Position = UDim2.fromOffset(PAD + 98, STUB / 2)
			Ui.tween(
				p,
				{ Size = UDim2.fromOffset(15, 15) },
				TweenInfo.new(PUNCH_SECONDS, Enum.EasingStyle.Back)
			)
			punched = p
		end,
		slacken = function()
			local info = TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
			Ui.tween(body, {
				Rotation = tilt + (if tilt < 0 then -SLACK_TILT else SLACK_TILT),
				Position = UDim2.new(0.5, 0, 0.5, SLACK_DROP),
			}, info)
			local dim = Ui.new("Frame", {
				Name = "Slack",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Theme.Color.black,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 20,
				Parent = paper,
			})
			Ui.tween(dim, { BackgroundTransparency = 0.55 }, info)
		end,
	}
	handle.setSelected(opts.selected == true, opts.buttonText or "TAKE THIS LINE")
	handle.setFlap(opts.flapOpen == true)
	return handle
end

-- The compact read-only stub: no buttons, no dial. `bare` leaves off the km and coal line and
-- tears the stub shorter (Ticket.STUB_BARE_H): number, type, name and seal only.
Ticket.STUB_BARE_H = 52
function Ticket.stub(
	view: TicketModel.View,
	opts: { routeId: string, LayoutOrder: number?, bare: boolean? }
): Frame
	local sw, sh = 200, if opts.bare then Ticket.STUB_BARE_H else 72
	local slot = Ui.new("Frame", {
		Name = "TicketStub",
		Size = UDim2.fromOffset(sw, sh),
		BackgroundTransparency = 1,
		LayoutOrder = opts.LayoutOrder or 0,
	})
	local paper = stock(slot, UDim2.fromScale(1, 1), opts.routeId, 2)
	paper.Rotation = TicketModel.tilt(opts.routeId)
	local hole = circle("StringHole", 7, HOLE, paper, 4)
	hole.Position = UDim2.fromOffset(10, sh / 2)
	local serial = label(paper, view.serial, HEAD_LIGHT, 12, INK_SOFT, 4)
	serial.Position = UDim2.fromOffset(20, 6)
	serial.Size = UDim2.fromOffset(60, 14)
	local kind = label(paper, view.kind, BODY, 12, INK_SOFT, 4)
	kind.Position = UDim2.fromOffset(78, 6)
	kind.Size = UDim2.new(1, -86, 0, 14)
	shrink(kind, 12, 9)
	local name = label(paper, view.name, HEAD, 15, INK, 4)
	Ui.pressInk(name, Theme.Color.paper)
	name.Position = UDim2.fromOffset(20, 22)
	name.Size = UDim2.new(1, if view.seal then -64 else -28, 0, 20)
	shrink(name, 15, 8)
	if not opts.bare then
		local foot = `{view.distanceKm} KM`
		if view.coal then
			foot ..= `  ·  COAL {view.coal.label}`
		end
		local legs = label(paper, foot, BODY, 12, INK, 4)
		legs.Position = UDim2.fromOffset(20, 46)
		legs.Size = UDim2.new(1, -64, 0, 14)
		shrink(legs, 12, 9)
	end
	if view.seal and Aboard.DangerLamps.Enabled then
		local lit, count = TicketModel.lamps(view.tier)
		local size = 18
		local rowW = count * size + (count - 1) * 4
		local row = Ui.new("Frame", {
			Name = "Lamps",
			Size = UDim2.fromOffset(rowW, size),
			Position = UDim2.new(1, -12 - rowW, 0.5, -size / 2),
			BackgroundTransparency = 1,
			ZIndex = 4,
			Parent = paper,
		})
		lampRow(row, lit, count, 0, 0, size, 5)
	elseif view.seal then
		local disc = circle("Seal", 28, WAX, paper, 4)
		disc.Position = UDim2.new(1, -24, 0.5, 0)
		Ui.stroke(WAX_DARK, 2, 0.2).Parent = disc
		local n = label(disc, tostring(view.seal.number), HEAD, 15, PAPER, 5)
		n.Size = UDim2.fromScale(1, 1)
		n.TextXAlignment = Enum.TextXAlignment.Center
	end
	return slot
end

return Ticket

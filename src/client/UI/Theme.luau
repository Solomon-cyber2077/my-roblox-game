--!strict
--[[
	Visual language: "blood moon mail". A Victorian night train lit by gaslamps and a red moon.
	Dark material dominates: soot iron, oxblood leather, bottle-green lacquer, mahogany, all
	framed in blackened brass. Paper survives as aged, smoke-stained card (amber-buff, never cream
	or white) for anything you hold or earn, burnt at the edges. Moon red and ember mark danger,
	selection and the last seconds; bone and brass carry text on dark, near-black ink on card.
	Oswald for labels and clocks, Merriweather for reading, Special Elite for stamps and ledgers,
	Fondamento for handwriting, chalk for the train's slates. Materials are baked textures
	(tools/uiart, docs/ASSET_CREDITS.md) listed in Theme.Image; Ui.panel and Ui.ticket apply them.
]]

local Theme = {}

Theme.Color = table.freeze({
	-- dark material
	steel = Color3.fromRGB(44, 25, 19), -- warm worn leather beneath panel art
	steelLight = Color3.fromRGB(60, 36, 25), -- raised walnut in the lamp (was a flat charcoal grey: owner, 12-01, chips, held slot, chest rows)
	steelLine = Color3.fromRGB(78, 64, 50), -- engraved rule (blackened brass)
	leather = Color3.fromRGB(52, 16, 15), -- oxblood
	lacquer = Color3.fromRGB(18, 44, 40), -- bottle green
	mahogany = Color3.fromRGB(58, 26, 16),
	-- aged card
	paper = Color3.fromRGB(170, 140, 96), -- smoked amber-buff card
	paperShade = Color3.fromRGB(112, 92, 64),
	ink = Color3.fromRGB(22, 15, 12),
	inkSoft = Color3.fromRGB(56, 40, 30),
	-- metal and light
	brass = Color3.fromRGB(196, 154, 78),
	brassLight = Color3.fromRGB(232, 194, 120),
	amber = Color3.fromRGB(224, 162, 74), -- lamp
	ember = Color3.fromRGB(217, 102, 31),
	signal = Color3.fromRGB(179, 38, 30), -- moon red
	signalDark = Color3.fromRGB(122, 16, 20), -- deep blood
	-- stamp-pad ink on the reports (run ticket, summary, receipt, ticket book): the owner found moon
	-- red on card near-neon and soft (playtest, 11-08), so a report's losses print in dark oxblood
	oxblood = Color3.fromRGB(110, 31, 26),
	go = Color3.fromRGB(132, 190, 128),
	goInk = Color3.fromRGB(30, 82, 46), -- success printed on card stock (go is too pale to read there)
	-- success on cards and ticket rows is tarnished gold, never green (owner 11-29: "gold but dirty").
	-- goldInk prints on card stock at the same contrast goInk had; goldDirty sits on dark panels.
	goldInk = Color3.fromRGB(98, 72, 26),
	goldDirty = Color3.fromRGB(176, 140, 66),
	caution = Color3.fromRGB(232, 158, 60),
	sky = Color3.fromRGB(196, 154, 78),
	-- bone text is lamp-lit, warmer than paper white (owner: "warmer lamp-lit bone everywhere", 11-09)
	white = Color3.fromRGB(238, 218, 182), -- bone: text on dark, never a fill
	bone = Color3.fromRGB(238, 208, 158), -- lamplit text on the ticket-office pieces
	boneDim = Color3.fromRGB(198, 166, 118), -- secondary text there; still reads on leather
	inkDeep = Color3.fromRGB(26, 18, 16), -- engraving cut into brass
	wood = Color3.fromRGB(36, 14, 9), -- mahogany in shadow, under the grain
	tarnish = Color3.fromRGB(138, 106, 48), -- old brass: rules and inlays on leather
	dangerText = Color3.fromRGB(232, 92, 70), -- moon red bright enough to read on leather
	textDim = Color3.fromRGB(176, 154, 120),
	black = Color3.fromRGB(0, 0, 0),
	coal = Color3.fromRGB(70, 66, 64),
	parts = Color3.fromRGB(150, 146, 136),
	hull = Color3.fromRGB(132, 190, 128),
	fog = Color3.fromRGB(104, 168, 160),
	-- pop-ups and alerts (owner, 11-10: the red ones were ugly): lamp-glare amber for the words,
	-- old brass for the rim, set in typewriter type, so an alert reads as an urgent telegram
	alarm = Color3.fromRGB(242, 184, 104),
	alarmRim = Color3.fromRGB(168, 116, 52),
})

Theme.Font = table.freeze({
	display = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Bold),
	displayMedium = Font.new("rbxasset://fonts/families/Oswald.json", Enum.FontWeight.Medium),
	body = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Regular),
	bodyBold = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold),
	type = Font.new("rbxasset://fonts/families/SpecialElite.json"),
	hand = Font.new("rbxasset://fonts/families/Fondamento.json"),
	-- a classical serif for engraved and enamelled figures (the pocket watch's numerals)
	dial = Font.new(Font.fromEnum(Enum.Font.Bodoni).Family, Enum.FontWeight.Bold),
	sign = Font.new("rbxasset://fonts/families/HighwayGothic.json", Enum.FontWeight.Bold),
	chalk = Font.new("rbxasset://fonts/families/PatrickHand.json"),
	-- pop-ups and alerts: typewriter capitals (Special Elite, the owner's title pick)
	alert = Font.new("rbxasset://fonts/families/SpecialElite.json"),
})

--[[
	Baked textures (sources: tools/uiart). Nine-slice images list their SliceCenter; the panel and
	card overlays carry only shading, wear and rim, so the fill colour stays BackgroundColor3.
]]
local function nine(id: string, a: number, b: number): { id: string, slice: Rect }
	return table.freeze({ id = id, slice = Rect.new(a, a, b, b) })
end

Theme.Image = table.freeze({
	panel = nine("rbxassetid://140292892695785", 64, 192), -- iron shading, inner shadow, brass rim
	card = nine("rbxassetid://101501418688540", 64, 192), -- smoke, foxing, burnt edge
	frame = nine("rbxassetid://97701061052459", 40, 88), -- brass rim alone
	burn = nine("rbxassetid://79552105034233", 40, 88), -- ragged edge darkening (white, tint it)
	glow = nine("rbxassetid://126483110202170", 48, 80), -- soft halo (white, tint it)
	plate = nine("rbxassetid://83125399395448", 40, 88), -- glossy enamel slab (white, tint it)
	paperGrain = "rbxassetid://135069167135621", -- tile 256
	ironGrain = "rbxassetid://81562162973696", -- tile 256
	grunge = "rbxassetid://111320878966112", -- stamp knock-outs (white, tint with the paper)
	vignette = "rbxassetid://94310403534832", -- radial, stretched
	punch = "rbxassetid://113622556584864",
	rivet = "rbxassetid://72430109178072",
	wax = "rbxassetid://80794293604608",
	bezel = "rbxassetid://122710553651185",
	-- the ticket office (tools/uiart/render_booth.py, make_booth.py): baked colour, do not tint
	mahogany = nine("rbxassetid://118245359984072", 64, 192), -- mitred rails, gilt bead, open middle
	blotter = nine("rbxassetid://75690376169876", 48, 208), -- recessed leather, tooled gilt line
	cardLeather = nine("rbxassetid://135455300865903", 48, 208), -- the same in a brass rim
	rimBrass = nine("rbxassetid://95264278747353", 24, 104), -- plain bevelled rim, open middle
	plateEngraved = table.freeze({ id = "rbxassetid://100427668928434", slice = Rect.new(96, 40, 416, 72) }),
	ticketTab = table.freeze({ id = "rbxassetid://90728791318087", slice = Rect.new(56, 20, 200, 60) }),
	woodGrain = "rbxassetid://89663280929748", -- tile 256, dark on alpha
	stamp = "rbxassetid://98863146106337", -- the company's COUNTED stamp (white, tint it)
	crest = "rbxassetid://106683508671975", -- winged wheel
	lampLit = "rbxassetid://83762380348173",
	lampDark = "rbxassetid://106873137646986",
	knobLeft = "rbxassetid://75210740058253",
	knobRight = "rbxassetid://77927799742001",
	-- the fare token beside a stop's banked Brass (tools/uiart/render_brass_token.py, 256 px, baked colour);
	-- empty until the image is uploaded: the feed line then shows text alone
	brassToken = "rbxassetid://100366920172801",
	-- Downed (UI/DownedCue): the bone-white signal lens and the claw furrow decal (tools/uiart/render_downed.py);
	-- empty until uploaded: the lens is then a plain rounded square and no furrows are drawn
	downedBeacon = "",
	dragGouge = "",
	-- the departure slate: chalk slate in an oak frame with brass corners (tools/uiart/render_slate.py,
	-- 1120 x 144, drawn at 280 x 36); empty until uploaded, the slate then stays a flat panel
	slate = table.freeze({
		id = "rbxassetid://82383998327740",
		slice = Rect.new(30, 30, 1090, 114),
		scale = 0.25,
	}),
	-- the stop-five cash-out's pay packet (tools/uiart/render_pay_packet.py, 256 px, baked colour);
	-- empty until uploaded, the card then shows text and buttons alone
	payPacket = "rbxassetid://132703988458703",
	-- the touch action button: a brass push-plate, up and pressed (tools/uiart/render_action_plate.py,
	-- 512 x 176, drawn at 168 x 58); empty until uploaded, the enamel Primary button stands in
	-- the crew queue's block instrument (tools/uiart/render_queue_dial.py, 256 px, baked colour): face and a
	-- needle the car panel swings; empty until uploaded, the panel shows text alone
	queueDial = table.freeze({
		face = "rbxassetid://123083077250291",
		needle = "rbxassetid://140628221566719",
	}),
	-- the phone bag button's icon: a conductor's leather satchel (tools/uiart/render_bag.py, 256 px, baked colour);
	-- empty until uploaded, the button says BAG
	bagIcon = "rbxassetid://134010831548560",
	-- the hunted cue: a Hollow's eyes glinting in the dark (tools/uiart/render_hunted_eyes.py, 256 px, baked
	-- colour, transparent); empty until uploaded, two small pale lights stand in
	huntedEyes = "rbxassetid://93696436305565",
	actionPlate = table.freeze({
		up = "rbxassetid://76294304130590",
		down = "rbxassetid://114475537613963",
		slice = Rect.new(60, 60, 452, 116),
		scale = 0.33,
	}),
})

-- Each resident speaks through their own window (keyed by Config/Npcs id); none means no picture.
Theme.Portrait = table.freeze({
	Mabel = "rbxassetid://84986737099780", -- the booking office, under her lamp
})

-- Rim thickness of the panel and card nine-slices on screen (fraction of the 64px source border).
Theme.Slice = table.freeze({ panel = 0.22, panelLarge = 0.3, card = 0.35 })

Theme.Status = table.freeze({
	Aboard = { text = "ABOARD", color = Color3.fromRGB(132, 190, 128) },
	Afield = { text = "AFIELD", color = Color3.fromRGB(224, 162, 74) },
	Straggler = { text = "RUNNING", color = Color3.fromRGB(224, 162, 74) },
	Eliminated = { text = "LOST", color = Color3.fromRGB(214, 64, 48) },
	Lobby = { text = "KEEP", color = Color3.fromRGB(168, 152, 128) },
})

Theme.Corner = 2
Theme.Tween = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
Theme.TweenSlow = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

return table.freeze(Theme)

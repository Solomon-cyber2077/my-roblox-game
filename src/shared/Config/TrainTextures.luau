--!strict
--[[
	The train interior's textures: twelve MaterialVariants (painted by tools/traintex/textures.py, maps in
	tools/traintex/out) laid over the part-built surfaces of every car. Shapes, layout and lamps are
	untouched; only a part's MaterialVariant and Color change (Builders/TrainTextures).

	Each variant's colour map averages `mean`; a part on it is tinted to its old colour / mean
	(Logic/TrainTextures), so every surface keeps its old average colour and the lighting lock holds.
	The variants themselves live in MaterialService (src/materials/*.model.json, synced by Rojo); their
	map IDs are recorded in the corresponding material files. Enabled and uploaded control their use.

	A surface is matched by its material and exact colour (Builders/TrainBuilder and TrainInterior
	palettes). Parts carrying a Livery role are never touched (TrainBuilder.applyLivery recolours them).
]]

export type Variant = {
	name: string, -- the MaterialVariant's name in MaterialService
	base: string, -- its BaseMaterial (an Enum.Material name)
	studs: number, -- StudsPerTile
	mean: { number }, -- the colour map's average, 0-255
	uploaded: boolean,
}

export type Surface = { material: string, color: { number }, variant: string, what: string }

local variants: { [string]: Variant } = {
	floorboards = {
		name = "TrainFloorboards",
		base = "WoodPlanks",
		studs = 4,
		mean = { 120, 90, 62 },
		uploaded = true,
	},
	mahogany = { name = "TrainMahogany", base = "Wood", studs = 4, mean = { 120, 76, 50 }, uploaded = true },
	lincrusta = {
		name = "TrainLincrusta",
		base = "Fabric",
		studs = 2.5,
		mean = { 58, 84, 74 },
		uploaded = true,
	},
	moquette = {
		name = "TrainMoquette",
		base = "Fabric",
		studs = 1.5,
		mean = { 200, 200, 200 },
		uploaded = true,
	},
	runner = { name = "TrainRunner", base = "Fabric", studs = 3, mean = { 124, 36, 42 }, uploaded = true },
	ceiling = {
		name = "TrainCeiling",
		base = "Plaster",
		studs = 4,
		mean = { 96, 108, 100 },
		uploaded = true,
	},
	curtain = {
		name = "TrainCurtain",
		base = "Fabric",
		studs = 3,
		mean = { 128, 40, 42 },
		uploaded = true,
	},
	brass = {
		name = "TrainBrass",
		base = "Metal",
		studs = 2,
		mean = { 215, 178, 120 },
		uploaded = true,
	},
	iron = {
		name = "TrainIron",
		base = "Metal",
		studs = 2,
		mean = { 80, 80, 82 },
		uploaded = true,
	},
	rug = {
		name = "TrainRug",
		base = "Fabric",
		studs = 3,
		mean = { 140, 46, 44 },
		uploaded = true,
	},
	ticking = {
		name = "TrainTicking",
		base = "Fabric",
		studs = 1.5,
		mean = { 200, 200, 205 },
		uploaded = true,
	},
	coal = {
		name = "TrainCoal",
		base = "Slate",
		studs = 2,
		mean = { 40, 39, 38 },
		uploaded = true,
	},
}

local surfaces: { Surface } = {
	{ material = "WoodPlanks", color = { 104, 78, 54 }, variant = "floorboards", what = "car floors" },
	{ material = "Fabric", color = { 92, 24, 30 }, variant = "runner", what = "carpet runner" },
	{
		material = "Fabric",
		color = { 124, 64, 58 },
		variant = "moquette",
		what = "runner trodden thin: pile only, pattern worn off",
	},
	{ material = "Fabric", color = { 100, 32, 36 }, variant = "runner", what = "runner, darned" },
	{ material = "Fabric", color = { 150, 116, 58 }, variant = "moquette", what = "runner's gold edge" },
	{ material = "Fabric", color = { 46, 70, 62 }, variant = "lincrusta", what = "embossed wall paper" },
	{ material = "Fabric", color = { 86, 24, 30 }, variant = "moquette", what = "velvet seats" },
	{ material = "Fabric", color = { 120, 40, 36 }, variant = "moquette", what = "seat squabs" },
	{ material = "Wood", color = { 74, 46, 30 }, variant = "mahogany", what = "wainscot, dark woodwork" },
	{ material = "Wood", color = { 92, 56, 34 }, variant = "mahogany", what = "wainscot's raised panels" },
	{ material = "Wood", color = { 64, 38, 24 }, variant = "mahogany", what = "window and door architraves" },
	{ material = "Wood", color = { 58, 34, 22 }, variant = "mahogany", what = "window sashes" },
	{ material = "Wood", color = { 96, 58, 36 }, variant = "mahogany", what = "polished tops" },
	{ material = "Plaster", color = { 78, 90, 84 }, variant = "ceiling", what = "pressed ceiling paper" },
	{ material = "Fabric", color = { 104, 30, 32 }, variant = "curtain", what = "curtains" },
	{
		material = "Metal",
		color = { 150, 120, 74 },
		variant = "brass",
		what = "brass fittings (not livery trim)",
	},
	{ material = "Metal", color = { 164, 130, 74 }, variant = "brass", what = "brass racks, rails, lamps" },
	{ material = "Metal", color = { 206, 168, 92 }, variant = "brass", what = "gilt fittings" },
	{ material = "Metal", color = { 176, 140, 76 }, variant = "brass", what = "brass lamp fittings" },
	{ material = "Metal", color = { 176, 102, 62 }, variant = "brass", what = "copper pipes" },
	{ material = "Metal", color = { 96, 64, 40 }, variant = "brass", what = "bronzed rails" },
	{ material = "Metal", color = { 58, 58, 62 }, variant = "iron", what = "iron fittings, stove" },
	{ material = "Metal", color = { 44, 44, 48 }, variant = "iron", what = "iron brackets, lanterns" },
	{ material = "Metal", color = { 70, 70, 74 }, variant = "iron", what = "footplate ironwork" },
	{ material = "Metal", color = { 24, 24, 26 }, variant = "iron", what = "firebox ironwork" },
	{ material = "Fabric", color = { 120, 36, 34 }, variant = "rug", what = "guard's van rug" },
	{ material = "Fabric", color = { 176, 186, 192 }, variant = "ticking", what = "bunk pillow" },
	{ material = "Fabric", color = { 126, 140, 152 }, variant = "ticking", what = "bunk mattress" },
	{ material = "Slate", color = { 28, 27, 26 }, variant = "coal", what = "spilt coal" },
	{ material = "Slate", color = { 32, 31, 30 }, variant = "coal", what = "tender coal" },
	{ material = "Slate", color = { 33, 32, 31 }, variant = "coal", what = "tender coal" },
	{ material = "Slate", color = { 26, 25, 24 }, variant = "coal", what = "tender coal" },
	{
		material = "Fabric",
		color = { 54, 86, 66 },
		variant = "moquette",
		what = "guard's wing chair, green velvet",
	},
}

for _, v in variants do
	table.freeze(v.mean)
	table.freeze(v)
end
for _, s in surfaces do
	table.freeze(s.color)
	table.freeze(s)
end

-- The lit glass (tools/traintex/fanlights.py): painted images on SurfaceGuis that ignore the scene's light,
-- just outside the window glass (Roblox draws nothing see-through behind Glass): the leaded fanlight
-- over every carved window, whose flat neon arch (the car's Glow mesh) is then hidden, and the
-- clerestory lights along the roof.
local glass = table.freeze({
	fanlight = table.freeze({ image = 130364638581168 :: number?, brightness = 1.15 }),
	clerestory = table.freeze({ image = 102996832550403 :: number?, brightness = 1.0 }),
})

-- The engine in British paint (owner 11-17: "British, reshape later"; "Engine paint first"): the boiler and
-- firebox in the livery's Body colour, lined out beside every band (tools/trainshell/bake2.py "Boiler",
-- the Locomotive_B maps), and the driving wheels in the Body colour. The Boiler and Trim meshes
-- share the atlas layout of the Locomotive_B maps.
-- The British engine shape (owner 11-18: "Yes, reshape"; intent I-5's frontier engine retired): TrainBuilder
-- builds a copper-capped chimney, one dome, a brass safety-valve bonnet, oil lamps and guard irons instead of
-- the balloon stack, bell, oil-lamp box and cowcatcher, matching tools/trainshell/engine2.py BRITISH. Turn it on
-- only together with the British engine's uploaded meshes and maps and a fresh gen_config.py (its retire list
-- is built from these primitives).
return table.freeze({
	EngineReshape = true,
	EnginePaint = true,
	Fanlights = true,
	glass = glass,
	Enabled = true,
	variants = table.freeze(variants),
	surfaces = table.freeze(surfaces),
})

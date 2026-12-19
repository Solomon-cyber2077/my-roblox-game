--!strict
--[[
	Station archetypes. Lengths and depths are multiples of the 12-stud tile.

	loot:       weight multipliers per item category (coal, parts, relic, tools)
	hazard:     multipliers on collapse speed, fog reach and Hollow pressure
	containers: base container counts before difficulty scaling
	structures: blocking buildings (footprint in tiles) and props
	landmarks:  enterable buildings (Config/Buildings) the crew search room by room
	palette:    RGB colours the builder uses for ground, accent and trim
	edge:       the boundary round the open sides: the fence (or wall, or hedge) along
	            both ends and the far edge, and the trees standing along them
	dressing:   what the yard is littered with, the things that say what this place was
	            (StationDressing builds them all)
	layout:     how the stop is laid out (LayoutGen): the routes carved before anything is
	            placed, the cover stood across the yard in a rhythm, and the broken ground
	            beside the routes. A stop without one is scattered at random.
]]

local Woven = require(script.Parent.Woven)

-- Street: a lane from the platform to the far edge and a cross street, lined with lots.
-- Plaza: an open square in the middle zone, a structure in its centre, lanes in and out.
-- Yard: an open forecourt by the platform with buildings round it and a lane on to the back.
-- Sidings: tracks running the length of the yard, joined by one lane, heaps between them.
export type Layout = {
	style: "Street" | "Plaza" | "Yard" | "Sidings",
	lane: number, -- the main route's width in tiles
	square: { number }?, -- Plaza and Yard: the open ground, in tiles
	centre: string?, -- Plaza: the structure standing in the middle of the square
	sidings: number?, -- Sidings: how many tracks
	cover: { string }, -- the tall solid things stood across the yard (StationDressing Cover)
	sights: { string }?, -- rarer cover worth a look (a statue, a fountain), Cover.SightMax of each
	ground: { string }, -- Rubble, BrokenRoad (on the routes), Trench
	groundCount: number,
}

export type StructureRule = {
	kind: string,
	count: number,
	zones: { string },
}

export type LandmarkRule = {
	kind: string,
	zones: { string },
	decor: boolean?, -- set dressing (default false): searched, but not counted in the stop's size (dwell, Hollow cap)
}

-- The ground (Tuning.StationRemake.Parts.Ground): the yard climbs away from the train in steps, each
-- falling on a tile row. Bank: `rows` tiles of slope from row `row`, `rise` studs up. Wall: a retaining
-- wall at the start of row `row`, the ground behind it `rise` higher, crossed only by stairs in the
-- tile in front of it at column `stairs` (left out: where the main lane crosses). Nothing on the yard spans a step.
export type TerrainStep = {
	kind: "Bank" | "Wall",
	row: number,
	rows: number?,
	rise: number,
	stairs: number?,
}

-- trees: the extra trees at most (default Tuning.StationRemake.Ground.Trees)
export type Terrain = { steps: { TerrainStep }, trees: number? }

export type Village = {
	rows: number, -- tiles of depth, the last rows of the stop
	landmarks: { LandmarkRule }, -- placed in the Village zone
	containers: { [string]: number }, -- on top of the stop's own, before difficulty scaling
}

export type Archetype = {
	id: string,
	name: string,
	tier: number,
	minStation: number,
	weight: number,
	length: number,
	depth: number,
	dwellMultiplier: number,
	hint: string,
	loot: { coal: number, parts: number, relic: number, tools: number },
	hazard: { collapse: number, fog: number, hollows: number },
	containers: { [string]: number },
	looseItems: number,
	structures: { StructureRule },
	landmarks: { LandmarkRule }?,
	lampSpacing: number,
	ground: string,
	palette: { ground: { number }, accent: { number }, trim: { number }, light: { number } },
	edge: { fence: string, trees: { string }, treeChance: number },
	dressing: { string },
	yardTrees: number,
	layout: Layout?,
	village: Village?,
	emergency: boolean?, -- the Emergency Village: no platform buildings, a cinder bank and the train's lights
	yardLamps: number?, -- lamp pools at most (default Lamps.YardMax)
	terrain: Terrain?, -- levels, banks and walls (only with the station remake's Ground part on)
	base: string?, -- a woven twin (Config/Woven): the stop it is a twin of
}

local Archetypes: { [string]: Archetype } = {
	Halt = {
		id = "Halt",
		name = "Cowgate",
		tier = 1,
		minStation = 1,
		weight = 1.0,
		length = 432,
		depth = 348,
		dwellMultiplier = 0.95,
		hint = "Balanced haul",
		loot = { coal = 1.0, parts = 1.0, relic = 0.8, tools = 1.0 },
		hazard = { collapse = 0.9, fog = 1.0, hollows = 0.8 },
		containers = { Crate = 9, CoalBin = 3, ToolChest = 2 },
		looseItems = 9,
		structures = {
			{ kind = "CattleDock", count = 1, zones = { "Near", "Mid" } },
			{ kind = "WaterTower", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Shed", count = 3, zones = { "Mid", "Far" } },
		},
		landmarks = {
			{ kind = "BookingHall", zones = { "Near" } },
			{ kind = "StationmasterHouse", zones = { "Near", "Mid" } },
			{ kind = "GoodsShed", zones = { "Mid", "Far" } },
			{ kind = "House", zones = { "Mid", "Far" }, decor = true },
		},
		lampSpacing = 36,
		ground = "Cobblestone",
		palette = {
			ground = { 128, 116, 100 },
			accent = { 150, 110, 70 },
			trim = { 58, 50, 44 },
			light = { 255, 196, 128 },
		},
		edge = { fence = "FencePicket", trees = { "Oak", "Oak", "Poplar" }, treeChance = 0.8 },
		dressing = {
			"Haystack",
			"Cart",
			"Pump",
			"Wheelbarrow",
			"Puddle",
			"Barrels",
			"Scarecrow",
			"Well",
			"Haystack",
		},
		yardTrees = 6,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): two gentle field banks up to the farm lanes
		terrain = {
			steps = {
				{ kind = "Bank", row = 10, rows = 2, rise = 4 },
				{ kind = "Bank", row = 18, rows = 2, rise = 3 },
			},
		},
		layout = {
			style = "Street",
			lane = 1,
			cover = { "Elm", "GatePier", "Elm" },
			sights = { "NoticeBoard", "Obelisk" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 8,
		},
		-- the hamlet up the lane: an inn and the cottages round the green
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Inn", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 3, ToolChest = 1, Vault = 1 },
		},
	},
	CoalYard = {
		id = "CoalYard",
		name = "Coldbath",
		tier = 2,
		minStation = 1,
		weight = 1.0,
		length = 480,
		depth = 372,
		dwellMultiplier = 1.0,
		hint = "Coal-rich",
		loot = { coal = 2.2, parts = 0.7, relic = 0.7, tools = 0.8 },
		hazard = { collapse = 1.25, fog = 1.0, hollows = 0.9 },
		containers = { Crate = 8, CoalBin = 12, ToolChest = 2, Vault = 1 },
		looseItems = 22,
		structures = {
			{ kind = "CoalTower", count = 1, zones = { "Mid" } },
			{ kind = "Chimney", count = 1, zones = { "Mid", "Far" } },
			{ kind = "CoalHeap", count = 7, zones = { "Near", "Mid", "Far" } },
			{ kind = "Hopper", count = 5, zones = { "Near", "Mid" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		landmarks = {
			{ kind = "BoilerHouse", zones = { "Mid", "Far" } },
			{ kind = "EngineShed", zones = { "Far", "Mid" } },
			{ kind = "CoalOffice", zones = { "Near" } },
			{ kind = "House", zones = { "Near", "Mid" }, decor = true },
		},
		lampSpacing = 42,
		ground = "Slate",
		palette = {
			ground = { 74, 70, 68 }, -- ash over slate
			accent = { 120, 84, 52 },
			trim = { 34, 33, 33 },
			light = { 255, 170, 96 },
		},
		edge = { fence = "FenceRail", trees = { "DeadTree", "Poplar", "DeadTree" }, treeChance = 0.6 },
		dressing = { "Barrels", "Wheelbarrow", "Puddle", "Bonfire", "Cart", "MineCart", "Bonfire" },
		yardTrees = 3,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): the coal drops: a staithe wall across the yard, the stacks on top
		terrain = {
			steps = {
				{ kind = "Wall", row = 19, rise = 5 },
			},
		},
		layout = {
			style = "Sidings",
			lane = 1,
			sidings = 3,
			cover = { "Chimney", "GatePier", "Chimney" },
			sights = { "NoticeBoard" },
			ground = { "Rubble", "BrokenRoad" },
			groundCount = 9,
		},
		-- the railwaymen's row behind the depot, and their chapel
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Chapel", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, CoalBin = 2, ToolChest = 1, Vault = 1 },
		},
	},
	SignalWorks = {
		id = "SignalWorks",
		name = "Stonebow",
		tier = 2,
		minStation = 2,
		weight = 1.0,
		length = 468,
		depth = 420,
		dwellMultiplier = 1.0,
		hint = "Parts-rich",
		loot = { coal = 0.7, parts = 2.2, relic = 0.9, tools = 1.2 },
		hazard = { collapse = 0.9, fog = 1.0, hollows = 1.3 },
		containers = { Crate = 9, CoalBin = 2, ToolChest = 6, Vault = 1 },
		looseItems = 12,
		landmarks = {
			{ kind = "SignalCabin", zones = { "Near" } },
			{ kind = "Workshop", zones = { "Mid" } },
			{ kind = "GoodsShed", zones = { "Mid", "Far" } },
			{ kind = "House", zones = { "Far" } },
		},
		structures = {
			{ kind = "Gantry", count = 2, zones = { "Near", "Mid" } },
			{ kind = "Workshop", count = 1, zones = { "Mid", "Far" } },
			{ kind = "SignalBox", count = 1, zones = { "Far" } },
			{ kind = "CableDrums", count = 8, zones = { "Near", "Mid", "Far" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		lampSpacing = 36,
		ground = "Concrete",
		palette = {
			ground = { 132, 130, 124 },
			accent = { 168, 54, 42 },
			trim = { 60, 62, 64 },
			light = { 230, 236, 255 },
		},
		edge = { fence = "FenceIron", trees = { "Poplar", "Birch" }, treeChance = 0.65 },
		dressing = { "SignalPost", "Barrels", "Puddle", "Wheelbarrow", "Bonfire", "SignalPost" },
		yardTrees = 3,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): the works climbs a bank, then a walled terrace
		terrain = {
			steps = {
				{ kind = "Bank", row = 13, rows = 2, rise = 4 },
				{ kind = "Wall", row = 25, rise = 4 },
			},
		},
		layout = {
			style = "Sidings",
			lane = 1,
			sidings = 3,
			cover = { "GatePier", "Chimney" },
			sights = { "Obelisk", "NoticeBoard" },
			ground = { "Rubble", "BrokenRoad" },
			groundCount = 9,
		},
		-- the linemen's cottages and the shop that served them
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "GeneralStore", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, ToolChest = 2, Vault = 1 },
		},
	},
	Market = {
		id = "Market",
		name = "Swinegate",
		tier = 2,
		minStation = 3,
		weight = 1.0,
		length = 480,
		depth = 408,
		dwellMultiplier = 1.05,
		hint = "Relics",
		loot = { coal = 0.9, parts = 0.9, relic = 1.8, tools = 1.1 },
		hazard = { collapse = 1.0, fog = 1.25, hollows = 1.0 },
		containers = { Crate = 12, CoalBin = 2, ToolChest = 2, Vault = 2 },
		looseItems = 10,
		landmarks = {
			{ kind = "MarketHall", zones = { "Mid" } },
			{ kind = "GeneralStore", zones = { "Near", "Mid" } },
			{ kind = "Inn", zones = { "Mid", "Far" } },
			{ kind = "GeneralStore", zones = { "Far" }, decor = true },
		},
		structures = {
			{ kind = "Fountain", count = 1, zones = { "Mid" } },
			{ kind = "ClockTower", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Stall", count = 16, zones = { "Near", "Mid", "Mid", "Far" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		lampSpacing = 30,
		ground = "Pavement",
		palette = {
			ground = { 146, 132, 116 },
			accent = { 132, 46, 52 },
			trim = { 70, 60, 52 },
			light = { 255, 186, 120 },
		},
		edge = { fence = "WallStone", trees = { "DeadTree", "Oak" }, treeChance = 0.6 },
		dressing = { "Barrels", "Cart", "Bonfire", "Puddle", "Pump", "PillarBox", "Cart" },
		yardTrees = 3,
		layout = {
			style = "Plaza",
			lane = 2,
			square = { 8, 5 },
			centre = "Fountain",
			cover = { "GatePier", "Chimney" },
			sights = { "Statue", "DrinkingFountain", "NoticeBoard" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 8,
		},
		-- three levels: the lower town at the platform's height, a grass bank up to the market at +5, a
		-- retaining wall with one flight of stairs up to the chapel streets at +10 (owner passed 2026-12-02)
		terrain = {
			steps = {
				{ kind = "Bank", row = 13, rows = 2, rise = 5 },
				{ kind = "Wall", row = 23, rise = 5, stairs = 18 },
			},
		},
		-- the back streets: terraces down to the chapel
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Chapel", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 3, ToolChest = 1, Vault = 1 },
		},
	},
	Viaduct = {
		id = "Viaduct",
		name = "Fleshmarket",
		tier = 3,
		minStation = 4,
		weight = 0.8,
		length = 612,
		depth = 216,
		dwellMultiplier = 0.9,
		hint = "Relics, fragile ground",
		loot = { coal = 1.0, parts = 1.0, relic = 2.0, tools = 1.4 },
		hazard = { collapse = 1.5, fog = 0.9, hollows = 0.9 },
		containers = { Crate = 9, CoalBin = 3, ToolChest = 4, Vault = 1 },
		looseItems = 10,
		structures = {
			{ kind = "Arches", count = 3, zones = { "Near", "Mid", "Far" } },
			{ kind = "SignalBox", count = 1, zones = { "Mid", "Far" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		landmarks = {
			{ kind = "Chapel", zones = { "Mid", "Far" } },
			{ kind = "SignalCabin", zones = { "Near", "Mid" } },
			{ kind = "CoalOffice", zones = { "Near" } },
			{ kind = "House", zones = { "Mid" }, decor = true },
		},
		lampSpacing = 40,
		ground = "Brick",
		palette = {
			ground = { 150, 96, 74 },
			accent = { 176, 141, 87 },
			trim = { 78, 50, 40 },
			light = { 255, 206, 150 },
		},
		edge = { fence = "WallStone", trees = { "Pine", "Birch", "Pine" }, treeChance = 0.55 },
		dressing = { "Graves", "Puddle", "Bonfire", "Barrels", "Graves" },
		yardTrees = 2,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): an embankment bank up toward the arches
		terrain = {
			steps = {
				{ kind = "Bank", row = 8, rows = 2, rise = 5 },
			},
		},
		layout = {
			style = "Street",
			lane = 1,
			cover = { "GatePier", "Elm", "Chimney" },
			sights = { "Obelisk" },
			ground = { "Rubble", "Trench", "BrokenRoad" },
			groundCount = 8,
		},
		-- the platelayers' cottages along the far edge, and their inn
		village = {
			rows = 5,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Inn", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, ToolChest = 1, Vault = 1 },
		},
	},
	Minehead = {
		id = "Minehead",
		name = "Colliergate",
		tier = 3,
		minStation = 5,
		weight = 0.9,
		length = 480,
		depth = 432,
		dwellMultiplier = 1.1,
		hint = "Coal and parts",
		loot = { coal = 1.8, parts = 1.6, relic = 1.0, tools = 1.0 },
		hazard = { collapse = 1.0, fog = 1.2, hollows = 1.5 },
		containers = { Crate = 9, CoalBin = 8, ToolChest = 4, Vault = 1 },
		looseItems = 14,
		structures = {
			{ kind = "Headframe", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Chimney", count = 1, zones = { "Mid" } },
			{ kind = "TunnelMouth", count = 1, zones = { "Far" } },
			{ kind = "Shed", count = 3, zones = { "Near", "Mid" } },
			{ kind = "CoalHeap", count = 5, zones = { "Mid", "Far" } },
		},
		landmarks = {
			{ kind = "LampRoom", zones = { "Near", "Mid" } },
			{ kind = "WindingHouse", zones = { "Near", "Mid" } },
			{ kind = "CoalOffice", zones = { "Near" } },
			-- the pit row: miners' cottages up the hill
			{ kind = "Terrace", zones = { "Mid", "Far" } },
		},
		lampSpacing = 36,
		ground = "Ground",
		palette = {
			ground = { 98, 82, 64 }, -- wet pit mud
			accent = { 140, 98, 58 },
			trim = { 46, 40, 34 },
			light = { 255, 176, 100 },
		},
		edge = { fence = "FenceRail", trees = { "Pine", "DeadTree", "Pine" }, treeChance = 0.75 },
		dressing = { "MineCart", "Barrels", "Bonfire", "Puddle", "Wheelbarrow", "Puddle", "MineCart" },
		yardTrees = 4,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): a steep spoil bank, then the pithead walled above it
		terrain = {
			steps = {
				{ kind = "Bank", row = 11, rows = 2, rise = 6 },
				{ kind = "Wall", row = 24, rise = 5 },
			},
		},
		layout = {
			style = "Yard",
			lane = 1,
			square = { 8, 4 },
			cover = { "Chimney", "GatePier", "Elm" },
			sights = { "NoticeBoard" },
			ground = { "Trench", "Rubble" },
			groundCount = 10,
		},
		-- the top of the village: the chapel and the last rows
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Chapel", zones = { "Village" } },
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, CoalBin = 2, ToolChest = 1, Vault = 1 },
		},
	},
	Schoolhouse = {
		id = "Schoolhouse",
		name = "Dogpole",
		tier = 2,
		minStation = 2,
		weight = 1.1,
		length = 480,
		depth = 408,
		dwellMultiplier = 1.0,
		hint = "A whole school to search",
		loot = { coal = 1.2, parts = 1.1, relic = 1.3, tools = 1.0 },
		hazard = { collapse = 0.9, fog = 1.0, hollows = 1.0 },
		containers = { Crate = 7, CoalBin = 3, ToolChest = 2 },
		looseItems = 10,
		structures = {
			{ kind = "WaterTower", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Shed", count = 3, zones = { "Mid", "Far" } },
		},
		landmarks = {
			{ kind = "School", zones = { "Mid" } },
			{ kind = "SchoolmasterHouse", zones = { "Near", "Mid" } },
			{ kind = "Chapel", zones = { "Far" } },
		},
		lampSpacing = 44,
		ground = "Pavement",
		palette = {
			ground = { 124, 118, 108 },
			accent = { 128, 52, 46 },
			trim = { 54, 50, 48 },
			light = { 255, 204, 140 },
		},
		edge = { fence = "FencePicket", trees = { "Oak", "Oak", "Poplar" }, treeChance = 0.8 },
		dressing = { "Swings", "Haystack", "Puddle", "Pump", "Scarecrow", "Graves", "Graves", "Swings" },
		yardTrees = 6,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): the playing field banked up from the station, the school walled above it
		terrain = {
			steps = {
				{ kind = "Bank", row = 13, rows = 2, rise = 4 },
				{ kind = "Wall", row = 24, rise = 4 },
			},
		},
		layout = {
			style = "Yard",
			lane = 1,
			square = { 8, 4 },
			cover = { "Elm", "GatePier" },
			sights = { "NoticeBoard", "Obelisk" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 8,
		},
		-- the village the school served: a row, the inn, cottages
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Inn", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, ToolChest = 1, Vault = 1 },
		},
	},
	Infirmary = {
		id = "Infirmary",
		name = "Butchery",
		tier = 2,
		minStation = 3,
		weight = 0.9,
		length = 456,
		depth = 396,
		dwellMultiplier = 1.0,
		hint = "Tonics, tools, a locked dispensary",
		loot = { coal = 0.9, parts = 1.0, relic = 1.1, tools = 1.8 },
		hazard = { collapse = 1.0, fog = 1.1, hollows = 1.1 },
		containers = { Crate = 7, CoalBin = 3, ToolChest = 3 },
		looseItems = 10,
		structures = {
			{ kind = "Chimney", count = 1, zones = { "Mid" } },
			{ kind = "WaterTower", count = 1, zones = { "Near", "Mid" } }, -- midground height (Design step 6 density)
			{ kind = "Shed", count = 3, zones = { "Mid", "Far" } },
		},
		landmarks = {
			{ kind = "Clinic", zones = { "Mid" } },
			{ kind = "DoctorsHouse", zones = { "Near", "Mid" } },
			{ kind = "Mortuary", zones = { "Far" } },
			{ kind = "Laundry", zones = { "Mid", "Far" } },
		},
		lampSpacing = 30,
		ground = "Concrete",
		palette = {
			ground = { 140, 138, 130 },
			accent = { 92, 104, 96 },
			trim = { 62, 64, 62 },
			light = { 236, 240, 255 },
		},
		edge = { fence = "FenceIron", trees = { "Poplar", "Pine" }, treeChance = 0.7 },
		dressing = { "Puddle", "Barrels", "Pump", "Graves", "Well", "Graves" },
		yardTrees = 4,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): a low bank, then the infirmary terrace behind its wall
		terrain = {
			steps = {
				{ kind = "Bank", row = 10, rows = 2, rise = 3 },
				{ kind = "Wall", row = 23, rise = 5 },
			},
		},
		layout = {
			style = "Yard",
			lane = 1,
			square = { 7, 4 },
			cover = { "GatePier", "Elm" },
			sights = { "Statue", "DrinkingFountain" },
			ground = { "Trench", "Rubble" },
			groundCount = 8,
		},
		-- the edge of the town: a row, a shop, cottages
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "GeneralStore", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, ToolChest = 2, Vault = 1 },
		},
	},
	RailwayHotel = {
		id = "RailwayHotel",
		name = "Gallowgate",
		tier = 3,
		minStation = 4,
		weight = 0.9,
		length = 480,
		depth = 408,
		dwellMultiplier = 1.0,
		hint = "Guest rooms and a coal cellar",
		loot = { coal = 1.4, parts = 1.0, relic = 1.6, tools = 1.0 },
		hazard = { collapse = 1.1, fog = 1.0, hollows = 1.25 },
		containers = { Crate = 7, CoalBin = 4, ToolChest = 2 },
		looseItems = 10,
		structures = {
			{ kind = "Bandstand", count = 1, zones = { "Mid" } },
			{ kind = "Gantry", count = 1, zones = { "Near" } },
			{ kind = "Fountain", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		landmarks = {
			{ kind = "Hotel", zones = { "Mid" } },
			{ kind = "CoachHouse", zones = { "Mid", "Far" } },
			{ kind = "Inn", zones = { "Near", "Mid" } },
			{ kind = "GeneralStore", zones = { "Near" } },
		},
		lampSpacing = 30,
		ground = "Brick",
		palette = {
			ground = { 140, 102, 84 },
			accent = { 52, 74, 60 },
			trim = { 70, 50, 42 },
			light = { 255, 196, 128 },
		},
		edge = { fence = "Hedge", trees = { "Oak", "Poplar" }, treeChance = 0.7 },
		dressing = { "Topiary", "Puddle", "Well", "Barrels", "Topiary", "Cart" },
		yardTrees = 4,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): the gardens banked up from the forecourt, the hotel terrace walled above them
		terrain = {
			steps = {
				{ kind = "Bank", row = 13, rows = 2, rise = 4 },
				{ kind = "Wall", row = 24, rise = 5 },
			},
		},
		layout = {
			style = "Plaza",
			lane = 1,
			square = { 7, 5 },
			centre = "Bandstand",
			cover = { "Elm", "GatePier" },
			sights = { "Statue", "DrinkingFountain" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 8,
		},
		-- the town behind the hotel: two rows and their cottages
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, CoalBin = 1, ToolChest = 1, Vault = 1 },
		},
	},
	PostTown = {
		id = "PostTown",
		name = "Mardol",
		tier = 3,
		minStation = 5,
		weight = 0.9,
		length = 492,
		depth = 420,
		dwellMultiplier = 0.95,
		hint = "A strongroom full of relics",
		loot = { coal = 1.0, parts = 1.3, relic = 1.8, tools = 1.1 },
		hazard = { collapse = 1.1, fog = 1.15, hollows = 1.2 },
		containers = { Crate = 7, CoalBin = 3, ToolChest = 2 },
		looseItems = 10,
		structures = {
			{ kind = "ClockTower", count = 1, zones = { "Near", "Mid" } },
			{ kind = "Stall", count = 6, zones = { "Near", "Mid" } },
			{ kind = "Shed", count = 2, zones = { "Far" } },
		},
		landmarks = {
			{ kind = "PostOffice", zones = { "Mid" } },
			{ kind = "CountingHouse", zones = { "Near", "Mid" } },
			{ kind = "GeneralStore", zones = { "Near", "Mid", "Far" } },
			{ kind = "Inn", zones = { "Mid", "Far" } },
		},
		lampSpacing = 30,
		ground = "Cobblestone",
		palette = {
			ground = { 130, 120, 108 },
			accent = { 120, 40, 36 },
			trim = { 60, 54, 50 },
			light = { 255, 190, 120 },
		},
		edge = { fence = "WallStone", trees = { "Oak", "DeadTree" }, treeChance = 0.6 },
		dressing = { "PillarBox", "Cart", "Puddle", "Barrels", "Pump", "PillarBox" },
		yardTrees = 3,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): a hill town: a bank up from the station, a wall below the back streets
		terrain = {
			trees = 100, -- the busiest stop: fewer, to keep it inside the part budget
			steps = {
				{ kind = "Bank", row = 12, rows = 2, rise = 5 },
				{ kind = "Wall", row = 24, rise = 5 },
			},
		},
		layout = {
			style = "Street",
			lane = 2,
			cover = { "GatePier", "Chimney" },
			sights = { "Statue", "DrinkingFountain", "NoticeBoard" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 8,
		},
		-- the terraces down both streets
		village = {
			rows = 7,
			landmarks = {
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "Terrace", zones = { "Village" } },
				{ kind = "House", zones = { "Village" } },
				{ kind = "House", zones = { "Village" }, decor = true },
			},
			containers = { Crate = 2, ToolChest = 1, Vault = 1 },
		},
	},
	-- Not a station: the hamlet by the line where a broken-down train halts (Services/BreakdownService,
	-- Difficulty.Breakdown Village*). Repair parts only (every other loot category weighs nothing), one
	-- lamp at the lane's end, the threat of the stop the train was heading for.
	EmergencyVillage = {
		id = "EmergencyVillage",
		name = "Houndsditch",
		tier = 1,
		minStation = 99,
		weight = 0,
		length = 384,
		depth = 312,
		dwellMultiplier = 1,
		hint = "Repair parts",
		loot = { coal = 0, parts = 1, relic = 0, tools = 0 },
		hazard = { collapse = 0.8, fog = 1.0, hollows = 1.0 },
		containers = { Crate = 8, ToolChest = 3 },
		looseItems = 8,
		structures = {
			{ kind = "Shed", count = 3, zones = { "Mid", "Far" } },
			{ kind = "WaterTower", count = 1, zones = { "Mid" } },
		},
		landmarks = {
			{ kind = "Smithy", zones = { "Near", "Mid" } },
			{ kind = "House", zones = { "Near", "Mid" } },
			{ kind = "Terrace", zones = { "Mid", "Far" } },
			{ kind = "House", zones = { "Far" } },
			{ kind = "CoachHouse", zones = { "Far" } },
		},
		lampSpacing = 48,
		ground = "Ground",
		palette = {
			ground = { 88, 80, 70 }, -- cinders and mud
			accent = { 110, 84, 60 },
			trim = { 44, 40, 36 },
			light = { 255, 186, 120 },
		},
		edge = { fence = "FenceRail", trees = { "DeadTree", "Pine", "DeadTree" }, treeChance = 0.7 },
		dressing = { "Haystack", "Cart", "Pump", "Well", "Wheelbarrow", "Puddle", "Scarecrow" },
		yardTrees = 4,
		-- the ground (Tuning.StationRemake.Parts Ground, a draft for the owner's eye): one bank up to the cottages
		terrain = {
			steps = {
				{ kind = "Bank", row = 10, rows = 2, rise = 4 },
			},
		},
		layout = {
			style = "Street",
			lane = 1,
			cover = { "Chimney", "Elm", "GatePier" },
			ground = { "BrokenRoad", "Rubble" },
			groundCount = 6,
		},
		emergency = true,
		yardLamps = 1,
	},
}

-- Footprints in tiles (width along the track, depth away from it).
local Footprints: { [string]: { number } } = {
	StationHouse = { 3, 2 },
	Shed = { 2, 2 },
	WaterTower = { 2, 2 },
	CoalTower = { 2, 2 },
	CoalHeap = { 2, 2 },
	Hopper = { 1, 2 },
	Workshop = { 3, 3 },
	SignalBox = { 2, 2 },
	CableDrums = { 1, 1 },
	Stall = { 1, 1 },
	Fountain = { 2, 2 },
	Headframe = { 3, 3 },
	TunnelMouth = { 4, 2 },
	Concourse = { 6, 3 },
	CattleDock = { 3, 2 },
	Chimney = { 2, 2 },
	Gantry = { 3, 1 },
	ClockTower = { 2, 2 },
	Arches = { 4, 1 },
	Bandstand = { 2, 2 },
}

for _, def in Archetypes do
	table.freeze(def)
end

-- The tutorial ride's one stop (owner, 12-10: "size the station down to 50% and the things in it but we
-- increase enterable houses"): Cowgate at half its length and depth with half the clutter, and four
-- cottages to search in place of the sheds. Weight 0: never offered at random, only forced on the ride
-- (RunDirector, Tuning.Run.Intro).
do
	local tut = table.clone(Archetypes.Halt) :: any
	tut.id = "Tutorial"
	tut.weight = 0
	-- owner 12-19: back to this size (a quarter of Cowgate's ground), laid out as a woven stop: a woven
	-- layout of Cowgate (base Halt: its looks and remake switches, the twins' Yard and Grounds parts, yard
	-- walls, its own street plan Config/StationPlans Tutorial). Never offered: Woven.pick only picks twins
	-- of Config/Woven Bases, and Woven.group leaves it out of the split.
	tut.base = "Halt"
	tut.length = 216
	tut.depth = 180
	tut.containers = { Crate = 5, CoalBin = 2, ToolChest = 1 }
	tut.looseItems = 5
	tut.structures = {} -- the plan's pieces and closed cottages are the cover
	tut.landmarks = {
		{ kind = "BookingHall", zones = { "Near" } },
		{ kind = "House", zones = { "Near", "Mid" } },
		{ kind = "House", zones = { "Near", "Mid" } },
		{ kind = "House", zones = { "Mid", "Far" } },
		{ kind = "House", zones = { "Near", "Mid", "Far" } },
	}
	tut.yardTrees = 3
	-- its own ground shade, one step off the Halt's, so the dressing can tell the two stops apart
	local palette = table.clone(Archetypes.Halt.palette :: any)
	local g: { number } = palette.ground
	palette.ground = { g[1] + 1, g[2], g[3] }
	tut.palette = palette
	-- three levels: the platform, a field bank up to the pond, and a stone terrace wall to the back lane
	local steps: { TerrainStep } = {
		{ kind = "Bank", row = 6, rows = 1, rise = 3 },
		{ kind = "Wall", row = 10, rise = 4 },
	}
	tut.terrain = { steps = steps } :: Terrain
	tut.village = nil
	local layout = table.clone(Archetypes.Halt.layout :: any)
	layout.groundCount = 4
	tut.layout = layout
	Archetypes.Tutorial = tut
end

-- The woven twins (Config/Woven): each base stop again with each side at Woven.Scale (whole tiles), its
-- ground's steps moved in with it, weight 0 (only ever reached through Logic/Woven.pick) and its own
-- street plan (Config/StationPlans `<base>_W`). Names, loot and hazards stay the base's.
local TWIN_LANDMARKS: { [string]: { landmarks: { LandmarkRule }, village: { LandmarkRule }? } } = {
	-- Swinegate: the market hall and the inn on the square (the inn keeps its upstairs), the general store
	-- on the Shambles, the chapel up the wall; the walk-in houses come from the plan's shells
	Market = {
		landmarks = {
			{ kind = "MarketHall", zones = { "Mid" } },
			{ kind = "GeneralStore", zones = { "Near" } },
			{ kind = "Inn", zones = { "Mid" } },
		},
		village = {
			{ kind = "Chapel", zones = { "Village" } },
			{ kind = "House", zones = { "Village" }, decor = true },
		},
	},
	-- Dogpole: the school and the schoolmaster's house keep their upstairs; the chapel up the wall
	Schoolhouse = {
		landmarks = {
			{ kind = "School", zones = { "Mid" } },
			{ kind = "SchoolmasterHouse", zones = { "Near", "Mid" } },
			{ kind = "Chapel", zones = { "Far" } },
		},
		village = {
			{ kind = "Terrace", zones = { "Village" } },
			{ kind = "House", zones = { "Village" }, decor = true },
		},
	},
	-- Butchery: the clinic and the doctor's house keep their upstairs; the mortuary up the wall
	Infirmary = {
		landmarks = {
			{ kind = "Clinic", zones = { "Mid" } },
			{ kind = "DoctorsHouse", zones = { "Near", "Mid" } },
			{ kind = "Mortuary", zones = { "Far" } },
			{ kind = "Laundry", zones = { "Mid", "Far" } },
		},
		village = {
			{ kind = "GeneralStore", zones = { "Village" } },
			{ kind = "House", zones = { "Village" }, decor = true },
		},
	},
	-- Gallowgate: the hotel and the inn keep their upstairs
	RailwayHotel = {
		landmarks = {
			{ kind = "Hotel", zones = { "Mid" } },
			{ kind = "CoachHouse", zones = { "Mid", "Far" } },
			{ kind = "Inn", zones = { "Near", "Mid" } },
			{ kind = "GeneralStore", zones = { "Near" } },
		},
		village = {
			{ kind = "Terrace", zones = { "Village" } },
			{ kind = "House", zones = { "Village" }, decor = true },
		},
	},
	-- Mardol: the counting house and the inn keep their upstairs (the post office has none)
	PostTown = {
		landmarks = {
			{ kind = "PostOffice", zones = { "Mid" } },
			{ kind = "CountingHouse", zones = { "Near", "Mid" } },
			{ kind = "GeneralStore", zones = { "Near", "Mid", "Far" } },
			{ kind = "Inn", zones = { "Mid", "Far" } },
		},
		village = {
			{ kind = "Terrace", zones = { "Village" } },
			{ kind = "House", zones = { "Village" }, decor = true },
		},
	},
}
do
	local tile = 12
	local function scaled(v: number): number
		return math.max(1, math.floor(v * Woven.Scale / tile + 0.5)) * tile
	end
	for _, baseId in Woven.Bases do
		local base = Archetypes[baseId]
		assert(base, `woven base {baseId} is not a stop`)
		local twin = table.clone(base) :: any
		twin.id = baseId .. Woven.Suffix
		twin.base = baseId
		twin.weight = 0
		-- its own ground shade, a step off its base's, so the dressing can tell the two apart
		local palette = table.clone(base.palette :: any)
		local g: { number } = palette.ground
		palette.ground = { g[1], g[2] + 1, g[3] }
		twin.palette = palette
		twin.length = scaled(base.length)
		twin.depth = scaled(base.depth)
		if base.terrain then
			local steps = {}
			for _, step in base.terrain.steps do
				local s = table.clone(step) :: any
				s.row = math.floor(step.row * Woven.Scale)
				if step.rows then
					s.rows = math.max(1, math.floor(step.rows * Woven.Scale + 0.5))
				end
				if step.stairs then
					s.stairs = math.floor(step.stairs * Woven.Scale)
				end
				table.insert(steps, s)
			end
			local terrain = table.clone(base.terrain) :: any
			terrain.steps = steps
			if terrain.trees then
				terrain.trees = math.floor(terrain.trees * Woven.Scale * Woven.Scale)
			end
			twin.terrain = terrain
		end
		local own = TWIN_LANDMARKS[baseId]
		if own then
			twin.landmarks = own.landmarks
		end
		if base.village then
			local village = table.clone(base.village) :: any
			village.rows = math.max(1, math.floor(base.village.rows * Woven.Scale))
			if own and own.village then
				village.landmarks = own.village
			end
			twin.village = village
		end
		Archetypes[twin.id] = twin
	end
end

-- The stop a woven twin is a twin of (its own id for any other stop): what keys the base's looks
-- (biome, fog tint, colour grade, grime) and the station remake's switches.
local function baseOf(id: string): string
	local arch = Archetypes[id]
	return if arch and arch.base then arch.base else id
end

local CANOPY_HALF_SPAN = 72 -- the platform canopy reaches at most this far either side of the middle
local CANOPY_COLUMN_Z = 20.5 -- its columns stand at the back of the platform
local CANOPY_BAY = 24 -- between columns

-- Where the canopy's columns stand along the platform (x), for a canopy reaching `half` each way.
-- None stands within a bay of the middle, where the station's name board is.
local function canopyColumns(half: number): { number }
	local xs: { number } = {}
	local x = half - 6
	while x > 12 do
		table.insert(xs, x)
		table.insert(xs, -x)
		x -= CANOPY_BAY
	end
	return xs
end

return table.freeze({
	List = table.freeze(Archetypes),
	baseOf = baseOf,
	isTwin = function(id: string): boolean
		local arch = Archetypes[id]
		return arch ~= nil and arch.base ~= nil
	end,
	Footprints = table.freeze(Footprints),
	CanopyHalfSpan = CANOPY_HALF_SPAN,
	CanopyColumnZ = CANOPY_COLUMN_Z,
	canopyColumns = canopyColumns,
	EdgeInset = 0.8, -- the boundary stands this far in from the station edge
	-- Walking distances (Logic/StationReach) start from the platform within this far of the
	-- middle, where the train's doors are
	Reach = table.freeze({ DoorHalfSpan = 72 }),
	-- Lamp pools along the routes: at least PoolGap tiles apart, so darkness lies between them
	-- (Hollows rest there). Yard lamps are not SafeLights; the platform's lamps are.
	-- LitMax: lights on as the stop docks; StationBuilder turns off moonlit panes, then working
	-- room bulbs (a building's power wakes them) past it, whatever the seed.
	Lamps = table.freeze({ PoolGap = 4.5, YardMax = 14, LitMax = 64 }),
	-- the brass plaque on one platform lamp post (Design step 8, Config/Premise.Plaque): its size, how far
	-- below the lamp's lens it hangs and how far out from the post's axis it stands
	Plaque = table.freeze({ Width = 1.1, Height = 0.6, Depth = 0.06, Drop = 6.4, Out = 0.25 }),
	-- The sinkhole edge's red oil danger lamps (Design step 6): one on a post every DangerEvery edge tiles,
	-- emissive glass always; PointLights (range DangerRange, no shadows) on at most DangerMaxLit
	-- of them, evenly spaced, after every other light is counted against LightMax and LitMax. A
	-- warning only: never a SafeLight, lamp pool or stalk exclusion. Performance shows the glass alone.
	Danger = table.freeze({
		Every = 4,
		MaxLit = 8, -- PROVISIONAL
		Range = 10,
		Brightness = 0.9,
		LightMax = 96, -- every PointLight a stop creates, enabled or not (the audit's budget)
	}),
	VillageFill = 0.55, -- the share of the Far/Village boundary closed off
	-- The sinkhole edge (props EdgeMark on every open edge tile): an unseen stop RailBack in
	-- from the edge; TapeBack is the margin HollowService keeps its teaching Hollow inside.
	Edge = table.freeze({ RailBack = 4.5, TapeBack = 6.6 }),
	DressingCount = 6, -- things scattered round the yard
	-- Where loot lies by depth (LayoutGen): 0 near the platform, the nearer the likelier; n at
	-- the back, weighted by depth to the power n. Containers by kind, loose pickups by item.
	Depth = table.freeze({
		CoalBin = 0,
		CoalLump = 0,
		Crate = 1,
		Scrap = 1,
		Locker = 1,
		ToolChest = 2,
		Vault = 3,
	}),
	-- The tall solid things stood across the yard: how far a piece may sit off its tile's
	-- centre, and how far a threshold gate pier stands in from its tile's edge.
	-- Cover tiles stand at least Spacing tiles apart (Chebyshev); each sight kind is placed at
	-- most SightMax times, one in SightEvery of the cover.
	Cover = table.freeze({ Jitter = 0.8, PierInset = 2.2, Spacing = 2, SightMax = 2, SightEvery = 4 }),
	-- The spot kept clear at the very back for the payroll crate: the middle tile of the last
	-- row inside the edge and this many either side.
	Payroll = table.freeze({ HalfTiles = 1 }),
	Order = table.freeze({
		"Halt",
		"CoalYard",
		"SignalWorks",
		"Market",
		"Viaduct",
		"Minehead",
		"Schoolhouse",
		"Infirmary",
		"RailwayHotel",
		"PostTown",
		"Tutorial", -- the tutorial ride's stop only (weight 0)
	}),
})

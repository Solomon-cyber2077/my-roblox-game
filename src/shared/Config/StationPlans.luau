--!strict
--[[
	The town plan of every stop (Tuning.StationRemake.Parts Plan): what makes each place itself. The
	streets are laid first and the buildings line them, the stop's own enterable buildings nearest the
	train; the rest of each frontage is closed houses, shops and works in the stop's own styles (Shell
	styles, Builders/TownKit). Each stop has its signature pieces (a market cross, the staithes along the
	wall, the viaduct, the headframe and its spoil heaps), and its trees are planted where people plant
	them: avenues, orchards, churchyard yews, shelterbelts. Nothing is scattered.

	Tiles: x is the column (0 at the -x edge), z the row from the platform (rows below Tuning.World
	SafeStrip are the platform). The edge column at each side and the last row belong to the boundary.

	streets:  along "x" runs columns x .. to in rows z .. z + w - 1; along "z" runs rows z .. to in
	          columns x .. x + w - 1. `style` closes the houses fronting it in that style.
	square:   an open square (the routes' widest ground), {x, z, w, d}
	keep:     open ground kept free of buildings (greens, yards), {x, z, w, d} each
	pieces:   the inaccessible structures that are the place's signature (Builders/TownKit or StructureKit)
	homes:    an enterable building's preferred lot, {x, z} its corner (it still fronts a street)
	shells:   the closed buildings lining the frontage: widths in tiles along the street, depth back from it,
	          the chance a house joins its neighbour wall to wall (else an alley), at most `max`; the first
	          `open` houses as wide as a walk-in house (Config/Buildings HouseFor) are walk-in houses
	flights:  wall row -> the columns of its stairs (instead of the remake's own choice)
	planting: Line (along a row or column, every `gap` tiles), Rows (an orchard grid), Copse (each tile
	          of an area at `chance`), Single, Belt (the sides and the far end at `chance`), Poles
	          (dead, shattered lamp posts every `gap` tiles along a street's edge; no wires)
	props:    single things put down where they belong ({kind, x, z, rot?, size?}; free: overhead, no tile)
]]

-- main: the stop's main street (a woven twin's spine): no Ember Watcher teleport lands on it (LayoutGen noTeleport)
export type Street = {
	along: "x" | "z",
	x: number,
	z: number,
	to: number,
	w: number?,
	style: string?,
	main: boolean?,
}
export type Piece = { kind: string, x: number, z: number, w: number, d: number, rot: number? }
export type Planting = {
	kind: "Line" | "Rows" | "Copse" | "Single" | "Belt" | "Poles",
	species: { string }?,
	along: ("x" | "z")?,
	x: number?,
	z: number?,
	to: number?,
	w: number?,
	d: number?,
	gap: number?,
	chance: number?,
	forms: { number }?, -- which of a species' forms (1 young .. 4 dead), default all
}
export type PropSpot = { kind: string, x: number, z: number, rot: number?, size: number?, free: boolean? }
export type Shells = {
	max: number,
	widths: { number },
	depth: number,
	styles: { string },
	join: number,
	open: number?,
}
-- The full build (Tuning.StationRemake.Parts Full) over the plan: the place built out to its edges
export type Full = {
	pieces: { Piece }, -- the landmarks: big closed buildings that stand over the roofs and through the fog
	shells: number, -- closed buildings over shells.max
	plot: number, -- the deepest yard or garden behind a closed house, in tiles
	backland: { string }, -- what stands on the ground behind the frontage (Builders/TownKit)
	more: number, -- back-land pieces at most
}
-- A woven twin's yards (Config/Woven): the walled ground behind its streets lived in, the middle of the
-- stop most, the edges least. `more` back-land pieces at most (Builders/TownFull: yards, gardens, stables,
-- stores...), `trees` yard trees at most, of `species`; nothing within `edge` tiles of the sides or the far end.
export type Yards = {
	backland: { string },
	more: number,
	trees: number,
	species: { string },
	edge: number,
}
export type Plan = {
	theme: string,
	streets: { Street },
	square: { number }?,
	keep: { { number } }?,
	pieces: { Piece },
	homes: { [string]: { number } }?,
	shells: Shells,
	flights: { [number]: { number } }?,
	planting: { Planting },
	props: { PropSpot }?,
	full: Full?,
	yards: Yards?,
}

-- The tree species, in order: a tree's variant is (species - 1) * Forms + form (Builders/TreeVariety)
local SPECIES = { "Oak", "Ash", "Elm", "Beech", "Birch", "Poplar", "Pine", "Yew", "Willow", "Apple", "Lime" }
local FORMS = 4

local function road(row: number, from: number, to: number): Street
	return { along = "x", x = from, z = row, to = to }
end

local Plans: { [string]: Plan } = {
	-- Swinegate: a hill market town. The Shambles climbs from the station between jettied timber houses
	-- to the market square on the bank, its cross and stalls; one flight up the wall to the chapel streets.
	Market = {
		theme = "hill market town",
		streets = {
			road(2, 1, 38),
			{ along = "z", x = 19, z = 3, to = 15, w = 2, style = "Timber" },
			road(8, 2, 37),
			{ along = "z", x = 7, z = 3, to = 21 },
			{ along = "z", x = 32, z = 3, to = 21 },
			road(21, 7, 32),
			{ along = "z", x = 18, z = 24, to = 31 },
			road(27, 3, 36),
			road(31, 18, 22),
		},
		square = { 14, 16, 12, 5 },
		pieces = {
			{ kind = "MarketCross", x = 19, z = 17, w = 2, d = 2 },
			{ kind = "ClockTower", x = 24, z = 16, w = 2, d = 2 },
			{ kind = "Stall", x = 15, z = 19, w = 1, d = 1 },
			{ kind = "Stall", x = 16, z = 19, w = 1, d = 1, rot = 180 },
			{ kind = "Stall", x = 17, z = 19, w = 1, d = 1 },
			{ kind = "Stall", x = 22, z = 19, w = 1, d = 1, rot = 180 },
			{ kind = "Stall", x = 23, z = 19, w = 1, d = 1 },
			{ kind = "Stall", x = 24, z = 19, w = 1, d = 1, rot = 180 },
			{ kind = "Churchyard", x = 3, z = 28, w = 6, d = 4 },
		},
		homes = {
			MarketHall = { 26, 16 },
			Inn = { 9, 16 },
			GeneralStore = { 21, 3 },
			Chapel = { 10, 28 },
		},
		shells = {
			max = 18,
			widths = { 1, 2, 2, 3 },
			depth = 2,
			styles = { "Brick", "Shop" },
			join = 0.75,
			open = 1, -- one walk-in house: Market sat at the phone part limit (owner 12-04)
		},
		flights = { [23] = { 18 } },
		planting = {
			{
				kind = "Line",
				species = { "Lime" },
				along = "x",
				x = 21,
				z = 26,
				to = 35,
				gap = 3,
				forms = { 2, 3 },
			},
			{ kind = "Single", species = { "Lime" }, x = 14, z = 15, forms = { 2 } },
			{ kind = "Copse", species = { "Apple", "Elm" }, x = 33, z = 22, w = 5, d = 9, chance = 0.4 },
			{ kind = "Belt", species = { "Elm", "Ash", "Oak" }, chance = 0.45 },
		},
		props = {
			{ kind = "Cart", x = 26, z = 21.3, rot = 80 },
			{ kind = "PillarBox", x = 18.4, z = 2.6, rot = 0 },
		},
	},

	-- Swinegate woven (Config/Woven; owner passed the street plan 2026-12-12): the Shambles climbs from the
	-- station, doglegs east within 30 studs so the train drops out of sight, and crosses the bank to the
	-- square; a flight up the wall at each end of the square to the chapel street. A side street loops off
	-- each side and back; three short dead ends hold the best loot; three alleys are closed by fallen walls.
	Market_W = {
		theme = "hill market town, woven",
		streets = {
			road(2, 1, 28),
			{ along = "z", x = 14, z = 3, to = 4, w = 2, style = "Timber", main = true },
			{ along = "x", x = 14, z = 5, to = 19, w = 2, style = "Timber", main = true },
			{ along = "z", x = 18, z = 7, to = 11, w = 2, style = "Timber", main = true },
			{ along = "z", x = 21, z = 16, to = 18, main = true },
			road(18, 5, 21),
			-- the west loop, round behind the inn
			road(8, 6, 17),
			{ along = "z", x = 5, z = 3, to = 18 },
			road(16, 6, 12),
			-- the east loop, round behind the market hall
			road(8, 20, 27),
			{ along = "z", x = 28, z = 3, to = 16 },
			road(16, 22, 27),
			-- the dead ends
			road(11, 2, 4),
			road(10, 26, 27),
			{ along = "z", x = 10, z = 19, to = 21 },
		},
		square = { 11, 12, 11, 4 },
		-- the closed alleys behind their fallen walls, kept clear so they read as ways through
		keep = { { 9, 4, 1, 4 }, { 21, 11, 6, 1 }, { 18, 19, 1, 2 } },
		pieces = {
			{ kind = "MarketCross", x = 15, z = 13, w = 2, d = 2 },
			{ kind = "ClockTower", x = 19, z = 13, w = 2, d = 2 },
			{ kind = "Stall", x = 12, z = 15, w = 1, d = 1 },
			{ kind = "Stall", x = 13, z = 15, w = 1, d = 1, rot = 180 },
			{ kind = "Stall", x = 17, z = 12, w = 1, d = 1 },
			{ kind = "Stall", x = 18, z = 12, w = 1, d = 1, rot = 180 },
			{ kind = "Churchyard", x = 1, z = 19, w = 4, d = 4 },
			{ kind = "AlleyFall", x = 9, z = 3, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 20, z = 11, w = 1, d = 1, rot = 90 },
			{ kind = "AlleyFall", x = 18, z = 21, w = 1, d = 1 },
		},
		homes = {
			MarketHall = { 22, 12 },
			Inn = { 6, 12 },
			GeneralStore = { 11, 3 },
			Chapel = { 11, 19 },
		},
		shells = {
			max = 26,
			widths = { 2, 2, 3, 4 },
			depth = 2,
			styles = { "Brick", "Shop" },
			join = 0.9, -- rows joined wall to wall: the streets read walled in
			open = 2, -- walk-in houses (with the stop's own five buildings: about one in three)
		},
		flights = { [17] = { 5, 21 } },
		planting = {
			{ kind = "Single", species = { "Lime" }, x = 21, z = 15, forms = { 2 } },
			{ kind = "Belt", species = { "Elm", "Ash", "Oak" }, chance = 0.45 },
		},
		props = {
			{ kind = "Cart", x = 20, z = 12.4, rot = 80 },
			{ kind = "PillarBox", x = 13.4, z = 2.6, rot = 0 },
		},
		yards = {
			backland = { "Yard", "Garden", "Stables", "Store" },
			more = 12,
			trees = 26,
			species = { "Apple", "Elm", "Lime", "Ash" },
			edge = 2,
		},
	},

	-- Dogpole woven: the lane doglegs west from the station and climbs into the village green; lanes run
	-- off the green west and east and loop back to the platform; the church lanes climb from its corners.
	Schoolhouse_W = {
		theme = "village green and school, woven",
		streets = {
			road(2, 1, 28),
			-- the lane up from the station into the green
			{ along = "z", x = 15, z = 3, to = 4, w = 2, main = true },
			{ along = "x", x = 10, z = 5, to = 16, w = 2, main = true },
			{ along = "z", x = 10, z = 7, to = 10, w = 2, main = true },
			-- west lane off the green, back down to the platform
			road(12, 4, 9),
			{ along = "z", x = 4, z = 3, to = 12 },
			-- east lane off the green, back down to the platform
			road(12, 19, 24),
			{ along = "z", x = 24, z = 3, to = 12 },
			-- the church lanes up from the green's corners, over the wall to the chapel lane
			{ along = "z", x = 10, z = 14, to = 19 },
			{ along = "z", x = 18, z = 14, to = 19 },
			road(19, 10, 18),
			-- the dead ends
			road(8, 5, 7),
			road(7, 20, 23),
			{ along = "z", x = 17, z = 20, to = 22 },
		},
		square = { 10, 11, 9, 3 },
		keep = { { 6, 4, 1, 3 }, { 21, 8, 1, 4 }, { 15, 20, 1, 2 } },
		pieces = {
			{ kind = "Churchyard", x = 1, z = 20, w = 4, d = 4 },
			{ kind = "WaterTower", x = 27, z = 4, w = 2, d = 2 },
			{ kind = "AlleyFall", x = 6, z = 3, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 21, z = 12, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 15, z = 22, w = 1, d = 1 },
		},
		homes = {
			School = { 11, 14 },
			SchoolmasterHouse = { 17, 3 },
			Chapel = { 11, 20 },
			Terrace = { 5, 13 },
			House = { 19, 13 },
		},
		shells = {
			max = 22,
			widths = { 2, 2, 3 },
			depth = 2,
			styles = { "Cottage", "Brick" },
			join = 0.9,
			open = 0, -- the green's five walk-ins are the one in three
		},
		flights = { [18] = { 10, 18 } },
		planting = {
			{ kind = "Single", species = { "Oak" }, x = 19, z = 12, forms = { 3 } },
			{ kind = "Belt", species = { "Oak", "Elm", "Ash" }, chance = 0.4 },
		},
		props = { { kind = "Swings", x = 12, z = 11.4, rot = 0 } },
		yards = {
			backland = { "Garden", "Stables", "Yard", "Ricks" },
			more = 12,
			trees = 28,
			species = { "Apple", "Oak", "Elm", "Ash" },
			edge = 2,
		},
	},

	-- Butchery woven: the drive zigzags from the station along under the bank and up to the hospital court
	-- in the top corner; a back lane runs from the court down the west side, a cross lane between them.
	Infirmary_W = {
		theme = "cottage hospital in the pines, woven",
		streets = {
			road(2, 1, 27),
			-- the drive: up, east under the bank, up to the court
			{ along = "z", x = 5, z = 3, to = 4, w = 2, main = true },
			{ along = "x", x = 5, z = 5, to = 20, w = 2, main = true },
			{ along = "z", x = 19, z = 7, to = 11, w = 2, main = true },
			-- the back lane from the court down the west side, and the cross lane between
			road(13, 3, 15),
			{ along = "z", x = 3, z = 3, to = 13 },
			{ along = "z", x = 11, z = 7, to = 12 },
			-- the east loop off the drive
			road(10, 21, 25),
			{ along = "z", x = 25, z = 3, to = 10 },
			-- up the wall to the mortuary lane
			{ along = "z", x = 8, z = 14, to = 18 },
			{ along = "z", x = 21, z = 15, to = 18 },
			road(18, 8, 21),
			-- the dead ends
			road(4, 26, 27),
			road(13, 24, 26),
			{ along = "z", x = 14, z = 19, to = 21 },
		},
		square = { 16, 12, 8, 3 },
		keep = { { 16, 8, 1, 4 }, { 11, 19, 1, 2 } },
		pieces = {
			{ kind = "Chimney", x = 26, z = 15, w = 2, d = 2 },
			{ kind = "WaterTower", x = 26, z = 6, w = 2, d = 2 },
			{ kind = "AlleyFall", x = 16, z = 7, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 23, z = 11, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 11, z = 21, w = 1, d = 1 },
		},
		homes = {
			Clinic = { 5, 9 },
			DoctorsHouse = { 12, 9 },
			Laundry = { 14, 3 },
			Mortuary = { 8, 19 },
			GeneralStore = { 15, 19 },
			House = { 18, 19 },
		},
		shells = {
			max = 20,
			widths = { 2, 3 },
			depth = 2,
			styles = { "Pavilion", "Villa" },
			join = 0.9,
			open = 0, -- the stop's own six walk-ins are the share
		},
		flights = { [17] = { 8, 21 } },
		planting = {
			{ kind = "Line", species = { "Beech" }, along = "z", x = 12, z = 3, to = 4, gap = 2 },
			{ kind = "Copse", species = { "Pine" }, x = 2, z = 21, w = 6, d = 2, chance = 0.55 },
			{ kind = "Belt", species = { "Pine", "Birch" }, chance = 0.5 },
		},
		yards = {
			backland = { "Garden", "Store", "Stables" },
			more = 10,
			trees = 28,
			species = { "Pine", "Birch", "Beech", "Apple" },
			edge = 2,
		},
	},

	-- Gallowgate woven: the station drive forks round a block of houses and meets again at the forecourt
	-- under the hotel; a short west loop, a long east loop, the terrace lane up the wall behind.
	RailwayHotel_W = {
		theme = "formal hotel terrace, woven",
		streets = {
			road(2, 1, 28),
			-- the drive and its two arms round the block
			{ along = "z", x = 14, z = 3, to = 4, w = 2, main = true },
			{ along = "x", x = 9, z = 5, to = 20, main = true },
			{ along = "z", x = 9, z = 6, to = 10, main = true },
			{ along = "z", x = 20, z = 6, to = 10, main = true },
			-- the short west loop
			road(8, 3, 8),
			{ along = "z", x = 3, z = 3, to = 8 },
			-- the long east loop from the forecourt
			road(12, 21, 26),
			{ along = "z", x = 26, z = 3, to = 12 },
			-- up the wall either side of the hotel
			{ along = "z", x = 10, z = 13, to = 19 },
			{ along = "z", x = 19, z = 13, to = 19 },
			road(19, 10, 19),
			-- the dead ends
			road(14, 6, 9),
			road(7, 22, 25),
			{ along = "z", x = 18, z = 20, to = 22 },
		},
		square = { 9, 11, 12, 2 },
		keep = { { 6, 9, 1, 4 }, { 23, 8, 1, 3 }, { 16, 20, 1, 2 } },
		pieces = {
			{ kind = "Fountain", x = 14, z = 11, w = 2, d = 2 },
			{ kind = "AlleyFall", x = 6, z = 13, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 23, z = 11, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 16, z = 22, w = 1, d = 1 },
		},
		homes = {
			Hotel = { 12, 13 },
			CoachHouse = { 21, 13 },
			Inn = { 4, 3 },
			GeneralStore = { 21, 3 },
			Terrace = { 11, 20 },
			House = { 19, 20 },
		},
		shells = { max = 18, widths = { 2, 3 }, depth = 2, styles = { "Villa" }, join = 0.8, open = 0 },
		flights = { [18] = { 10, 19 } },
		planting = {
			{ kind = "Line", species = { "Poplar" }, along = "z", x = 13, z = 3, to = 4, gap = 2 },
			{ kind = "Belt", species = { "Lime", "Elm" }, chance = 0.35 },
		},
		yards = {
			backland = { "Stables", "Garden", "Store" },
			more = 12,
			trees = 26,
			species = { "Lime", "Yew", "Apple", "Poplar" },
			edge = 2,
		},
	},

	-- Mardol woven: a ginnel climbs from the station to the high street, which runs across the town past
	-- the post office and the clock; back lanes run up behind it to the back street and the wall.
	PostTown_W = {
		theme = "post town, woven",
		streets = {
			road(2, 1, 29),
			-- the ginnel up from the station, the high street across, the street up past the market place
			{ along = "z", x = 8, z = 3, to = 5, w = 2, main = true },
			{ along = "x", x = 4, z = 6, to = 26, w = 2, main = true },
			{ along = "z", x = 16, z = 10, to = 19, main = true },
			-- the back lanes and the back street
			{ along = "z", x = 5, z = 8, to = 13 },
			{ along = "z", x = 26, z = 8, to = 13 },
			road(14, 5, 26),
			-- the lane up the wall to the chapel row
			{ along = "z", x = 21, z = 15, to = 19 },
			road(19, 16, 21),
			-- the dead ends
			road(11, 6, 8),
			road(11, 27, 29),
			{ along = "z", x = 21, z = 20, to = 22 },
		},
		square = { 12, 8, 6, 2 },
		keep = { { 18, 4, 1, 2 }, { 9, 8, 1, 5 }, { 4, 3, 1, 2 } },
		pieces = {
			{ kind = "ClockTower", x = 19, z = 8, w = 2, d = 2 },
			{ kind = "AlleyFall", x = 18, z = 3, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 9, z = 13, w = 1, d = 1 },
			{ kind = "AlleyFall", x = 4, z = 5, w = 1, d = 1 },
		},
		homes = {
			PostOffice = { 21, 3 },
			CountingHouse = { 17, 10 },
			GeneralStore = { 11, 3 },
			Inn = { 21, 10 },
			Terrace = { 15, 20 },
			House = { 22, 20 },
		},
		shells = {
			max = 22,
			widths = { 2, 2, 3 },
			depth = 2,
			styles = { "Brick", "Shop" },
			join = 0.9,
			open = 1,
		},
		flights = { [18] = { 16, 21 } },
		planting = { { kind = "Belt", species = { "Elm", "Ash" }, chance = 0.4 } },
		yards = {
			backland = { "Yard", "Store", "Garden", "Stables" },
			more = 12,
			trees = 26,
			species = { "Apple", "Elm", "Ash", "Lime" },
			edge = 2,
		},
	},

	-- Cowgate: a cattle halt at a farm. The tithe barn on the middle lane, the duck pond and its willows,
	-- walled paddocks on the top fields, the orchard; a short row of farm cottages faces the station.
	Halt = {
		theme = "farm halt",
		streets = {
			road(2, 1, 34),
			{ along = "z", x = 17, z = 3, to = 26 },
			road(14, 3, 32),
			road(23, 5, 30),
		},
		pieces = {
			{ kind = "CattleDock", x = 3, z = 3, w = 3, d = 2 },
			{ kind = "WaterTower", x = 30, z = 3, w = 2, d = 2 },
			{ kind = "TitheBarn", x = 4, z = 15, w = 6, d = 2 },
			{ kind = "Pond", x = 21, z = 15, w = 3, d = 2 },
			{ kind = "Paddock", x = 3, z = 24, w = 7, d = 3 },
			{ kind = "Paddock", x = 23, z = 24, w = 8, d = 3 },
		},
		homes = { BookingHall = { 14, 3 }, StationmasterHouse = { 18, 3 }, Inn = { 11, 24 } },
		shells = { max = 10, widths = { 1, 2 }, depth = 2, styles = { "Cottage" }, join = 0.5, open = 2 },
		planting = {
			{ kind = "Single", species = { "Willow" }, x = 24, z = 16, forms = { 2, 3 } },
			{ kind = "Single", species = { "Willow" }, x = 20, z = 16, forms = { 1, 2 } },
			{ kind = "Rows", species = { "Apple" }, x = 25, z = 5, w = 8, d = 4, gap = 2 },
			{
				kind = "Line",
				species = { "Oak" },
				along = "x",
				x = 20,
				z = 13,
				to = 32,
				gap = 4,
				forms = { 2, 3 },
			},
			{ kind = "Copse", species = { "Beech", "Ash" }, x = 26, z = 19, w = 7, d = 3, chance = 0.5 },
			{ kind = "Belt", species = { "Oak", "Ash", "Elm" }, chance = 0.45 },
		},
		props = {
			{ kind = "Haystack", x = 11, z = 16.2, rot = 0 },
			{ kind = "Pump", x = 13.4, z = 3.4, rot = 0 },
			{ kind = "Cart", x = 10.6, z = 15.2, rot = 15 },
		},
	},

	-- Coldbath: a colliery coal yard. The staithes run along the top of the wall, dropping coal into the
	-- bays below; back-to-back pit rows face the station; the works chimney stands on its own.
	CoalYard = {
		theme = "colliery staithes",
		streets = {
			road(2, 1, 38),
			{ along = "z", x = 20, z = 3, to = 28 },
			{ along = "x", x = 2, z = 7, to = 37, style = "Brick" },
			road(12, 2, 37),
			road(24, 3, 36),
		},
		pieces = {
			{ kind = "Staithes", x = 3, z = 19, w = 12, d = 1 },
			{ kind = "CoalHeap", x = 4, z = 16, w = 2, d = 2 },
			{ kind = "CoalHeap", x = 8, z = 16, w = 2, d = 2 },
			{ kind = "CoalHeap", x = 12, z = 16, w = 2, d = 2 },
			{ kind = "Chimney", x = 30, z = 14, w = 2, d = 2 },
			{ kind = "CoalTower", x = 34, z = 3, w = 2, d = 2 },
		},
		homes = { CoalOffice = { 17, 3 } },
		shells = { max = 18, widths = { 1, 1, 2 }, depth = 2, styles = { "Brick" }, join = 0.85, open = 3 },
		flights = { [19] = { 20, 33 } },
		planting = {
			{ kind = "Copse", species = { "Birch" }, x = 23, z = 25, w = 13, d = 4, chance = 0.35 },
			{ kind = "Belt", species = { "Birch", "Willow" }, chance = 0.3 },
		},
		props = {
			{ kind = "MineCart", x = 22.4, z = 17.6, rot = 90 },
			{ kind = "Barrels", x = 16.2, z = 3.4, rot = 0 },
		},
	},

	-- The railway works: the engine shed and its turntable, the signal gantry over the throat, the water
	-- tower, company cottages in pairs, poplars along the top road.
	SignalWorks = {
		theme = "railway works junction",
		streets = {
			road(2, 1, 37),
			{ along = "z", x = 19, z = 3, to = 32 },
			road(8, 2, 36),
			{ along = "x", x = 2, z = 18, to = 36, style = "Works" },
			road(29, 3, 35),
		},
		pieces = {
			{ kind = "WaterTower", x = 31, z = 3, w = 2, d = 2 },
			{ kind = "Gantry", x = 8, z = 3, w = 3, d = 1 },
			{ kind = "SignalBox", x = 24, z = 4, w = 2, d = 2 },
			{ kind = "Turntable", x = 4, z = 19, w = 3, d = 3 },
			{ kind = "CableDrums", x = 14, z = 10, w = 1, d = 1 },
		},
		shells = { max = 16, widths = { 1, 2, 3 }, depth = 2, styles = { "Brick" }, join = 0.6, open = 3 },
		flights = { [25] = { 19, 8, 30 } },
		planting = {
			{ kind = "Line", species = { "Poplar" }, along = "x", x = 4, z = 30, to = 34, gap = 2 },
			{ kind = "Copse", species = { "Birch" }, x = 24, z = 20, w = 10, d = 4, chance = 0.3 },
			{ kind = "Belt", species = { "Ash", "Birch", "Elm" }, chance = 0.4 },
		},
		props = { { kind = "Trolley", x = 14.4, z = 3.4, rot = 90 } },
	},

	-- Fleshmarket: a town crouched under a great viaduct. The arches stride across the top of the bank,
	-- the high street runs under one of them, and the lower town is packed tight below.
	Viaduct = {
		theme = "town under the viaduct",
		streets = {
			road(2, 1, 49),
			{ along = "z", x = 25, z = 3, to = 15 },
			road(11, 2, 48),
			{ along = "z", x = 10, z = 3, to = 10 },
			{ along = "z", x = 40, z = 3, to = 10 },
		},
		pieces = {
			{ kind = "Viaduct", x = 2, z = 13, w = 21, d = 2 },
			{ kind = "Viaduct", x = 28, z = 13, w = 21, d = 2 },
		},
		shells = {
			max = 18,
			widths = { 1, 2 },
			depth = 2,
			styles = { "Brick", "Shop" },
			join = 0.9,
			open = 3,
		},
		planting = {
			{ kind = "Copse", species = { "Birch", "Ash" }, x = 2, z = 15, w = 48, d = 2, chance = 0.25 },
			{ kind = "Single", species = { "Ash" }, x = 27, z = 12, forms = { 3 } },
		},
		keep = { { 23, 13, 5, 2 } }, -- under the arch over the high street
		props = { { kind = "ViaductArch", x = 25, z = 13.5, size = 5, free = true } },
	},

	-- Minehead: the pit. The headframe over the shaft and the engine house beside it on the pit bank, the
	-- spoil heaps looming at the back, the tunnel mouth, grey stone miners' rows and a pine shelterbelt.
	Minehead = {
		theme = "pithead",
		streets = {
			road(2, 1, 38),
			{ along = "z", x = 20, z = 3, to = 33 },
			{ along = "x", x = 2, z = 7, to = 37, style = "Stone" },
			road(17, 2, 37),
			road(28, 10, 36),
		},
		pieces = {
			{ kind = "Headframe", x = 22, z = 13, w = 3, d = 3 },
			{ kind = "EngineHouse", x = 26, z = 13, w = 2, d = 3 },
			{ kind = "SpoilHeap", x = 2, z = 26, w = 7, d = 7 },
			{ kind = "SpoilHeap", x = 31, z = 30, w = 6, d = 4 },
			{ kind = "TunnelMouth", x = 13, z = 32, w = 4, d = 2 },
		},
		homes = { WindingHouse = { 22, 18 } },
		shells = { max = 16, widths = { 1, 2 }, depth = 2, styles = { "Stone" }, join = 0.8, open = 3 },
		flights = { [24] = { 20, 32 } },
		planting = {
			{ kind = "Belt", species = { "Pine" }, chance = 0.6 },
			{
				kind = "Copse",
				species = { "Birch" },
				x = 10,
				z = 30,
				w = 3,
				d = 3,
				chance = 0.4,
				forms = { 3, 4 },
			},
		},
		props = {
			{ kind = "MineCart", x = 21.4, z = 16.6, rot = 0 },
			{ kind = "MineCart", x = 18.6, z = 30.2, rot = 0 },
		},
	},

	-- The school on the green: its walled playground, a lime avenue up the main street, the old oak on the
	-- green, the church and its yews above the wall, allotments in strips.
	Schoolhouse = {
		theme = "village green and school",
		streets = {
			road(2, 1, 38),
			{ along = "z", x = 19, z = 3, to = 31 },
			road(8, 2, 37),
			road(18, 2, 37),
			road(28, 3, 36),
		},
		keep = { { 6, 9, 8, 3 } },
		pieces = {
			{ kind = "Playground", x = 29, z = 19, w = 4, d = 3 },
			{ kind = "Churchyard", x = 3, z = 29, w = 7, d = 4 },
			{ kind = "Allotments", x = 27, z = 29, w = 7, d = 3 },
			{ kind = "WaterTower", x = 34, z = 3, w = 2, d = 2 },
		},
		homes = { School = { 21, 19 }, SchoolmasterHouse = { 15, 19 }, Chapel = { 11, 29 } },
		shells = {
			max = 14,
			widths = { 1, 2 },
			depth = 2,
			styles = { "Cottage", "Brick" },
			join = 0.45,
			open = 2,
		},
		flights = { [24] = { 19, 8, 31 } },
		planting = {
			{
				kind = "Line",
				species = { "Lime" },
				along = "z",
				x = 18,
				z = 3,
				to = 12,
				gap = 2,
				forms = { 2 },
			},
			{
				kind = "Line",
				species = { "Lime" },
				along = "z",
				x = 20,
				z = 3,
				to = 12,
				gap = 2,
				forms = { 2 },
			},
			{ kind = "Single", species = { "Oak" }, x = 10, z = 10, forms = { 3 } },
			{ kind = "Copse", species = { "Apple" }, x = 30, z = 9, w = 6, d = 3, chance = 0.45 },
			{ kind = "Belt", species = { "Oak", "Elm", "Ash" }, chance = 0.4 },
		},
		props = { { kind = "Swings", x = 9, z = 11.4, rot = 0 } },
	},

	-- The cottage hospital: long pavilion wards facing the sun, the walled kitchen garden and its ruined
	-- glasshouses, the boiler chimney and water tower, pinewoods on the top level, a beech drive.
	Infirmary = {
		theme = "cottage hospital in the pines",
		streets = {
			road(2, 1, 36),
			{ along = "z", x = 19, z = 3, to = 30 },
			road(7, 2, 35),
			road(16, 12, 35),
			road(27, 3, 34),
		},
		pieces = {
			{ kind = "WalledGarden", x = 2, z = 12, w = 8, d = 6 },
			{ kind = "WaterTower", x = 31, z = 3, w = 2, d = 2 },
			{ kind = "Chimney", x = 32, z = 18, w = 2, d = 2 },
		},
		homes = { Clinic = { 21, 17 }, DoctorsHouse = { 14, 3 }, Mortuary = { 8, 28 } },
		shells = {
			max = 12,
			widths = { 2, 3 },
			depth = 2,
			styles = { "Pavilion", "Villa" },
			join = 0.2,
			open = 2,
		},
		flights = { [23] = { 19, 8, 30 } },
		planting = {
			{ kind = "Line", species = { "Beech" }, along = "z", x = 18, z = 3, to = 9, gap = 2 },
			{ kind = "Line", species = { "Beech" }, along = "z", x = 20, z = 3, to = 9, gap = 2 },
			{ kind = "Copse", species = { "Pine" }, x = 22, z = 28, w = 13, d = 4, chance = 0.55 },
			{ kind = "Copse", species = { "Pine" }, x = 2, z = 24, w = 6, d = 3, chance = 0.5 },
			{ kind = "Belt", species = { "Pine", "Birch" }, chance = 0.5 },
		},
	},

	-- The faded railway hotel: everything on one axis. Twin poplar drives, the fountain and the bandstand
	-- in the gardens, clipped yews along the walk, a double flight up the terrace wall to the hotel.
	RailwayHotel = {
		theme = "formal hotel terrace",
		streets = {
			road(2, 1, 38),
			{ along = "z", x = 11, z = 3, to = 22 },
			{ along = "z", x = 28, z = 3, to = 22 },
			{ along = "z", x = 19, z = 3, to = 22, w = 2 },
			road(8, 2, 37),
			road(22, 11, 28),
			{ along = "z", x = 17, z = 25, to = 26 },
			{ along = "z", x = 22, z = 25, to = 26 },
			road(27, 3, 36),
		},
		pieces = {
			{ kind = "Fountain", x = 19, z = 10, w = 2, d = 2 },
			{ kind = "Bandstand", x = 19, z = 17, w = 2, d = 2 },
		},
		homes = { Hotel = { 17, 28 }, CoachHouse = { 29, 17 } },
		shells = { max = 12, widths = { 2, 3 }, depth = 2, styles = { "Villa" }, join = 0.3, open = 2 },
		flights = { [24] = { 17, 22 } },
		planting = {
			{ kind = "Line", species = { "Poplar" }, along = "z", x = 10, z = 3, to = 12, gap = 2 },
			{ kind = "Line", species = { "Poplar" }, along = "z", x = 29, z = 3, to = 12, gap = 2 },
			{
				kind = "Line",
				species = { "Yew" },
				along = "z",
				x = 18,
				z = 4,
				to = 20,
				gap = 2,
				forms = { 1 },
			},
			{
				kind = "Line",
				species = { "Yew" },
				along = "z",
				x = 21,
				z = 4,
				to = 20,
				gap = 2,
				forms = { 1 },
			},
			{ kind = "Line", species = { "Lime" }, along = "x", x = 4, z = 26, to = 14, gap = 3 },
			{ kind = "Line", species = { "Lime" }, along = "x", x = 25, z = 26, to = 35, gap = 3 },
			{ kind = "Belt", species = { "Lime", "Elm" }, chance = 0.35 },
		},
	},

	-- The post town on the old road: the high street climbs straight from the station, shops stepping up
	-- the bank and the wall, dead lamp posts along it, the clock at the crossroads.
	PostTown = {
		theme = "post town high street",
		streets = {
			road(2, 1, 39),
			{ along = "z", x = 20, z = 3, to = 32, w = 2, style = "Shop" },
			road(7, 2, 38),
			road(17, 2, 38),
			road(29, 3, 37),
		},
		pieces = {
			{ kind = "ClockTower", x = 22, z = 15, w = 2, d = 2 },
		},
		homes = { PostOffice = { 22, 18 } },
		shells = {
			max = 18,
			widths = { 1, 2 },
			depth = 2,
			styles = { "Brick", "Shop" },
			join = 0.85,
			open = 1, -- one walk-in house: Mardol overheated a phone (owner 12-04)
		},
		flights = { [24] = { 20, 21, 8, 33 } },
		planting = {
			{ kind = "Poles", along = "z", x = 20, z = 3, to = 32, gap = 3 },
			{ kind = "Copse", species = { "Ash", "Elm" }, x = 30, z = 25, w = 8, d = 3, chance = 0.4 },
			{ kind = "Single", species = { "Yew" }, x = 6, z = 31, forms = { 2 } },
			{ kind = "Belt", species = { "Elm", "Ash", "Oak" }, chance = 0.35 },
		},
		props = { { kind = "PillarBox", x = 22.6, z = 16.4, rot = 0 } },
	},

	-- The emergency village: a hutted camp in strict rows on a grid of lanes, the water tank on its
	-- trestle, gaunt pines and birch at the edges.
	EmergencyVillage = {
		theme = "hutted camp",
		streets = {
			road(4, 2, 29),
			road(9, 2, 29),
			road(15, 2, 29),
			road(20, 2, 29),
			{ along = "z", x = 8, z = 2, to = 24 },
			{ along = "z", x = 16, z = 2, to = 24 },
			{ along = "z", x = 24, z = 2, to = 24 },
		},
		pieces = { { kind = "WaterTower", x = 12, z = 12, w = 2, d = 2 } },
		shells = { max = 18, widths = { 1 }, depth = 2, styles = { "Hut" }, join = 0, open = 3 },
		planting = { { kind = "Belt", species = { "Pine", "Birch" }, chance = 0.3 } },
	},
}

--[[
	The full build of each stop. Every closed house gets its back plot (a yard, a garden, a wash-house), the
	ground behind the frontage is built up with the stop's own back land, and each stop has a landmark or two
	in its middle ground, tall enough to read over the roofs and through the fog: what the place is for.
]]
local FULL: { [string]: Full } = {
	-- the corn exchange off the Shambles and the maltings' kiln cowls over the east side
	Market = {
		pieces = {
			{ kind = "CornExchange", x = 9, z = 10, w = 5, d = 4 },
			{ kind = "Maltings", x = 33, z = 11, w = 4, d = 3, rot = 90 },
		},
		shells = 14,
		plot = 3,
		backland = { "Yard", "Garden", "Stables", "Store" },
		more = 40,
	},
	-- the tower mill on the rise behind the barns, rick yards and stock pens round the farms
	Halt = {
		pieces = { { kind = "Windmill", x = 22, z = 9, w = 3, d = 3 } },
		shells = 8,
		plot = 3,
		backland = { "Ricks", "Pens", "Garden", "Stables" },
		more = 36,
	},
	-- the gasholder's guide frame over the top yard, coal bins and stores along the lanes
	CoalYard = {
		pieces = { { kind = "Gasholder", x = 5, z = 21, w = 3, d = 3 } },
		shells = 12,
		plot = 2,
		backland = { "Bins", "Yard", "Store", "Garden" },
		more = 36,
	},
	-- the long engine shed, its smoke vents along the ridge
	SignalWorks = {
		pieces = { { kind = "EngineShed", x = 4, z = 12, w = 6, d = 3 } },
		shells = 12,
		plot = 2,
		backland = { "Yard", "Store", "Bins", "Stables" },
		more = 36,
	},
	-- the brickworks that made the viaduct (two bottle kilns at the east end), lock-ups under its face
	Viaduct = {
		pieces = {
			{ kind = "BottleKilns", x = 43, z = 7, w = 3, d = 3 },
			-- the arches' lock-ups: sheds leaning on the viaduct's face all along it, the lane open between them
			{ kind = "ArchSheds", x = 3, z = 12, w = 9, d = 1 },
			{ kind = "ArchSheds", x = 13, z = 12, w = 9, d = 1 },
			{ kind = "ArchSheds", x = 29, z = 12, w = 9, d = 1 },
			{ kind = "ArchSheds", x = 39, z = 12, w = 9, d = 1 },
		},
		shells = 12,
		plot = 2,
		backland = { "Yard", "Store", "Garden" },
		more = 28,
	},
	-- the screens on their iron legs, where the coal was sorted
	Minehead = {
		pieces = { { kind = "Screens", x = 5, z = 10, w = 4, d = 3 } },
		shells = 12,
		plot = 2,
		backland = { "Bins", "Yard", "Store", "Garden" },
		more = 40,
	},
	-- the church: its spire is the first thing seen from the train
	Schoolhouse = {
		pieces = { { kind = "Church", x = 3, z = 19, w = 6, d = 3, rot = 270 } },
		shells = 10,
		plot = 3,
		backland = { "Garden", "Stables", "Yard", "Ricks" },
		more = 36,
	},
	-- the laundry and its louvred roof, down among the pines
	Infirmary = {
		pieces = { { kind = "Laundry", x = 24, z = 9, w = 5, d = 3 } },
		shells = 8,
		plot = 2,
		backland = { "Garden", "Store", "Stables" },
		more = 30,
	},
	-- the winter garden: a glass house the size of a chapel off the terrace
	RailwayHotel = {
		pieces = { { kind = "WinterGarden", x = 30, z = 13, w = 5, d = 3 } },
		shells = 8,
		plot = 2,
		backland = { "Stables", "Garden", "Store" },
		more = 30,
	},
	-- the mill: four storeys of windows and its chimney over the high street's backs
	PostTown = {
		pieces = { { kind = "Mill", x = 4, z = 11, w = 7, d = 3 } },
		shells = 14,
		plot = 3,
		backland = { "Yard", "Store", "Garden", "Stables" },
		more = 40,
	},
	-- the iron hall, the camp's one big roof
	EmergencyVillage = {
		pieces = { { kind = "IronHall", x = 9, z = 12, w = 4, d = 2 } },
		shells = 10,
		plot = 1,
		backland = { "Garden", "Store", "Pens" },
		more = 22,
	},
}
-- The tutorial's stop (Config/Stations Tutorial: a woven layout of Cowgate, 18 x 15 tiles, on three levels).
-- The lane climbs from the booking hall up the field bank to the middle level, bends east so the train
-- drops out of sight, and takes the stone stairs up the terrace wall to the back lane under the sinkhole
-- edge (the payroll's spot); the west lane loops back down both levels past the duck pond to the platform.
-- Two dead ends hold the best loot: east along the middle level, and east along the terrace; the water
-- tower stands over the west lane. The yards between are farm back land: ricks, pens, gardens, stables.
Plans.Tutorial = {
	theme = "farm halt, woven",
	streets = {
		road(2, 1, 16),
		{ along = "z", x = 8, z = 3, to = 8, w = 2, main = true },
		{ along = "x", x = 10, z = 9, to = 12, main = true },
		{ along = "z", x = 11, z = 10, to = 12, main = true },
		-- the middle level's lane west past the pond to the west lane, and its east dead end by the tower
		road(9, 5, 7),
		road(9, 13, 15),
		-- the back lane along the top of the terrace, past the payroll's spot to its east dead end
		road(13, 4, 15),
		-- the west lane, down the terrace stairs and the bank to the platform
		{ along = "z", x = 4, z = 3, to = 12 },
	},
	pieces = {
		{ kind = "WaterTower", x = 2, z = 7, w = 2, d = 2 },
		{ kind = "Pond", x = 5, z = 7, w = 3, d = 2 },
	},
	homes = { BookingHall = { 5, 3 }, House = { 12, 7 } },
	shells = { max = 14, widths = { 1, 1, 2 }, depth = 2, styles = { "Cottage" }, join = 0.9, open = 0 },
	-- the stairs up the terrace wall where the two lanes meet it
	flights = { [10] = { 4, 11 } },
	planting = {
		{ kind = "Single", species = { "Willow" }, x = 8, z = 9, forms = { 2, 3 } },
		{ kind = "Belt", species = { "Oak", "Ash", "Elm" }, chance = 0.5 },
	},
	props = {
		{ kind = "Pump", x = 7.4, z = 2.6, rot = 0 },
		{ kind = "Wheelbarrow", x = 6.5, z = 5.6, rot = 70 },
		{ kind = "Cart", x = 11.5, z = 5.6, rot = 15 },
		{ kind = "Barrels", x = 14.4, z = 5.6, rot = 0 },
	},
	yards = {
		backland = { "Ricks", "Pens", "Garden", "Stables" },
		more = 14,
		trees = 14,
		species = { "Apple", "Oak", "Elm", "Willow" },
		edge = 2,
	},
}

for id, full in FULL do
	Plans[id].full = table.freeze(full)
end

for _, plan in Plans do
	table.freeze(plan)
end

return table.freeze({
	List = table.freeze(Plans),
	Species = table.freeze(SPECIES),
	Forms = FORMS,
	-- a species' variant ids (Builders/TreeVariety), forms 1 .. Forms or the ones given
	variant = function(species: string, form: number): number
		local at = table.find(SPECIES, species) or 1
		return (at - 1) * FORMS + math.clamp(form, 1, FORMS)
	end,
})

--!strict
--[[
	The company's crest: a crow on a key, chained to it. Two pictures, both round on a clear square:
	`floor` (finely feathered) lies in The Keep's walk, `simple` (bold, gold-edged) goes everywhere
	small. FILL is how much of the square the circle fills, so a builder can ask for a diameter.
	Both graphics settings show them: without them the floor would be a blank disc and the cars would
	show the old lettering painted into their maps.
]]

export type Spot = { side: number, x: number }

local Crest = {
	floor = 136505623186623,
	simple = 101070175483443,
	FILL = 1628 / 1700,
	-- on the cars, over the crest painted into their maps (assets/train/*.json, spec.feat.crests)
	CAR_Y = 1.51,
	CAR_DIAMETER = 1.98,
	-- the pictures' brightness on the cars: at 1 the crow is lost in the shade under the lamps; past
	-- about 2 a station's lights wash it out. The train shown in the hall stands in far less light.
	CAR_BRIGHT = 1.5,
	HALL_BRIGHT = 2.4,
	Cars = {
		CrewSaloon = { { side = 1, x = -28.345 }, { side = -1, x = -33.727 } },
		LastTrainOut = { { side = 1, x = -57.655 }, { side = -1, x = -55.227 } },
		GuardsVan = { { side = 1, x = -85.28 }, { side = -1, x = -79.451 } },
	} :: { [string]: { Spot } },
}

return table.freeze(Crest)

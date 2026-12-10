--!strict
--[[
	The saloon table shows the haul (Logic/HaulTable lays it out, UI/HaulTable builds it on the client).
	What the crew banks each stop (run.log[i].haul: valuables, relics, parts, coal) is set out in small on the
	crew saloon's tables, oldest first, and grows as the run goes on. Cleared when the run ends. On (owner,
	12-09: "make them appear on the tables like we already have built (turn the switch on)"); valuables
	now go in on boarding like coal and scrap, so they are laid out here too.

	Train space (Builders/TrainInterior): x along the track, y = 0 the floor, +Z the platform side.
	Each saloon table top is 1.8 x 2.5 studs at y 2.96 (bay x0 + 3.65, centred on z = side * 4.3), with
	its lamp at the window end (z = side * 5.0). The rects below are the open wood between the aisle
	edge and the lamp's foot. The far table of the first bay carries the tea set and is left alone.
]]

export type Rect = { x0: number, x1: number, z0: number, z1: number }

return table.freeze({
	Enabled = true,

	TopY = 2.96, -- the table tops' surface
	-- filled in this order: the first bay's platform-side table, then the far tables down the cars
	Tables = table.freeze({
		table.freeze({ x0 = -59.2, x1 = -57.5, z0 = 3.1, z1 = 4.6 }) :: Rect,
		table.freeze({ x0 = -51.2, x1 = -49.5, z0 = -4.6, z1 = -3.1 }) :: Rect,
		table.freeze({ x0 = -37.2, x1 = -35.5, z0 = -4.6, z1 = -3.1 }) :: Rect,
		table.freeze({ x0 = -29.2, x1 = -27.5, z0 = -4.6, z1 = -3.1 }) :: Rect,
	}),
	Cell = 0.75, -- one piece per square cell, so no two pieces ever overlap: four to a table
	Scale = 0.45, -- the loot models at most this scale; big ones shrink to fit their cell
	-- (big enough to read from the aisle under the saloon's lamps: owner, 2026-11-26)

	-- pieces on the tables at most, oldest kept; Performance keeps fewer, never none
	Cap = table.freeze({ Quality = 16, Performance = 8 }),
	PerStop = 4, -- one big stop fills one table at most
	PartsEach = 2, -- one crate or scrap piece per this many parts banked
	SackAt = 8, -- a stop that banked this much coal shows a sack instead of a lump

	Relics = table.freeze({ "PocketWatch", "SignalLamp", "TicketPunch" }),
	Parts = table.freeze({ "Scrap", "GearCrate" }),
	Lump = "CoalLump",
	Sack = "CoalSack",
})

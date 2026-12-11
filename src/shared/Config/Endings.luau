--!strict
--[[
	The First Line and the tiered line's-end endings (owner, 2026-11-25). Rules in Logic/Routes
	(who rides the First Line) and Logic/Endings (which ending plays and what it holds).

	FirstLine  a brand-new crew's first run: 3 stops, ending at the line's end with the strongbox and
	           the run ticket. Brand-new = no line's end reached yet (stats.victories and
	           stats.firstLines both 0). It is the crew's line when at least CrewShare of the crew are
	           brand-new; otherwise today's rule (a new Hand fixes the Short Line, else the vote).
	           Levels: the Long Line stop each First Line stop's difficulty reads (Logic/Routes.level).
	           A First Line end is entered as stats.firstLines, not as a victory, so Last Stop Gold
	           and the other "last stop" records stay with the 5- and 10-stop lines.
	Tiers      what plays when a line is ridden to its end, each a step up from the last:
	             First  warm amber lamp light (about 2600 K), the whistle, the receipt
	             Short  the lamps come up car by car, two crows of the whistle, steam, a keepsake
	             Long   the full mechanical climax (brakes, buffers, firebox door, safety valve,
	                    the long whistle) and the prestige livery
	           Only machine sounds and lamp light: no fanfare, no crowd, no bell (intent), and nothing
	           that shows people reacting in a hurry (owner rule 2026-11-17).
	           beats: { at = seconds after the last stop's RunEnd, cue = Config/Audio cue | light | puff }
	           cardDelay: the run ticket waits this long so the moment is seen first.

	Both are off until the owner switches them on (Jan 1 shelf).
]]

local function rgb(r: number, g: number, b: number): { number }
	return table.freeze({ r, g, b })
end

export type Tier = "First" | "Short" | "Long"
export type Beat = {
	at: number,
	cue: string?, -- a Config/Audio cue, played flat (not placed in the world)
	light: boolean?, -- the lamps start their swell (the tier's Light)
	puff: number?, -- smoke from the chimney (TrainVisualsController.Puff)
	valves: boolean?, -- the cylinder drain cocks blow (the display engine's vents, live train)
}
export type Light = {
	color: { number }, -- RGB 0-255: the lamps' colour at the swell's height
	scale: number, -- their brightness against normal
	rise: number, -- seconds to reach it
	sweep: number, -- seconds from the front car's lamps to the last car's (0: all at once)
	tint: { number }, -- RGB 0-255: the screen's warm cast (a ColorCorrection tint)
	brightness: number, -- ColorCorrection brightness at the swell's height
}

local function beat(b: Beat): Beat
	return table.freeze(b)
end

export type Livery = {
	id: string,
	milestone: string,
	name: string,
	description: string,
	record: { { stat: string, goal: number } },
	look: { [string]: { number } },
}

local AMBER_2600K = rgb(255, 163, 79) -- black body at 2600 K (sRGB, Tanner Helland's fit)

local Endings = {
	FirstLine = table.freeze({
		Enabled = false,
		Stops = 3,
		Levels = table.freeze({ 1, 2, 3 }),
		CrewShare = 0.5, -- First Line when at least this share of the crew is brand-new
	}),
	Tiers = table.freeze({
		Enabled = false,
		Light = table.freeze({
			First = table.freeze({
				color = AMBER_2600K,
				scale = 1.35,
				rise = 2.5,
				sweep = 0,
				tint = rgb(255, 236, 214),
				brightness = 0.02,
			} :: Light),
			Short = table.freeze({
				color = AMBER_2600K,
				scale = 1.6,
				rise = 2,
				sweep = 1.6,
				tint = rgb(255, 230, 204),
				brightness = 0.03,
			} :: Light),
			Long = table.freeze({
				color = rgb(255, 150, 70), -- deeper: the firebox's colour
				scale = 1.9,
				rise = 2,
				sweep = 2.4,
				tint = rgb(255, 224, 196),
				brightness = 0.04,
			} :: Light),
		}),
		Beats = table.freeze({
			First = table.freeze({
				beat({ at = 0.2, cue = "Whistle" }),
				beat({ at = 0.4, light = true }),
			}),
			Short = table.freeze({
				beat({ at = 0, cue = "EndBrakes" }),
				beat({ at = 0.8, light = true }),
				beat({ at = 1.0, cue = "Whistle" }),
				beat({ at = 2.1, cue = "EndWhistleCrow" }),
				beat({ at = 2.6, puff = 10 }),
			}),
			Long = table.freeze({
				beat({ at = 0, cue = "EndBrakes" }),
				beat({ at = 1.1, cue = "EndBuffers" }),
				beat({ at = 1.6, cue = "EndFirebox" }),
				beat({ at = 2.2, light = true }),
				beat({ at = 2.4, cue = "EndBlowOff", valves = true }),
				beat({ at = 3.6, cue = "Whistle" }),
				beat({ at = 4.6, cue = "EndWhistleCrow" }),
				beat({ at = 5.4, cue = "EndWhistleLong", puff = 18 }),
			}),
		}),
		CardDelay = table.freeze({ First = 2.5, Short = 4, Long = 7.5 }),
		-- Sounds an ending may never use: a cheer or applause (people), a bell, or brass/horns (fanfare)
		BannedCues = table.freeze({ "Victory", "Toll", "SkyToll", "HullBell", "WarnBell", "Alarm" }),
		-- the keepsake each tier is remembered by (the run ticket's line for whoever made it)
		Keepsake = table.freeze({
			First = "Your first line, ridden to its end. The receipt is kept in Line Mastery.",
			Short = "Five stops to the end of the line. Last Stop Gold is yours to paint her in.",
			Long = "The whole Long Line. Long Line Bronze is yours to paint her in.",
		}),
	}),
	-- The Long Line's prestige livery (a status item: earned, never sold). In the catalog and Line
	-- Mastery only while Tiers is on.
	Livery = table.freeze({
		id = "livery_longline",
		milestone = "LongLineBronze",
		name = "Long Line Bronze",
		description = "Only for crews who rode the Long Line to its last stop.",
		record = table.freeze({ table.freeze({ stat = "longVictories", goal = 1 }) }),
		look = table.freeze({
			body = { 128, 76, 44 }, -- burnished bronze, brighter than the mahogany it replaces
			trim = { 226, 192, 126 }, -- pale gold lining
			roof = { 30, 26, 24 },
			accent = { 34, 28, 24 },
			lamp = { 255, 170, 96 },
		}),
	} :: Livery),
}

return table.freeze(Endings)

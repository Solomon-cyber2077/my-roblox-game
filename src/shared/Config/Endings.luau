--!strict
--[[
	The First Line (owner, 2026-11-25). Rules in Logic/Routes
	(who rides the First Line) and Logic/Endings (whether its end counts as a victory).

	FirstLine  a brand-new crew's first run: 3 stops, ending at the line's end with the strongbox and
	           the run ticket. Brand-new = no line's end reached yet (stats.victories and
	           stats.firstLines both 0). It is the crew's line when at least CrewShare of the crew are
	           brand-new; otherwise today's rule (a new Hand fixes the Short Line, else the vote).
	           Levels: the Long Line stop each First Line stop's difficulty reads (Logic/Routes.level).
	           A First Line end is entered as stats.firstLines, not as a victory, so Last Stop Gold
	           and the other "last stop" records stay with the 5- and 10-stop lines.
	Off until the owner switches it on (Jan 1 shelf).
]]

local Endings = {
	FirstLine = table.freeze({
		Enabled = false,
		Stops = 3,
		Levels = table.freeze({ 1, 2, 3 }),
		CrewShare = 0.5, -- First Line when at least this share of the crew is brand-new
	}),
}

return table.freeze(Endings)

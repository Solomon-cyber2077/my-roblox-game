--!strict
--[[
	Route length (docs/FINAL-DESIGN.md Design step 10). Pure.

	  First Line  3 stops, a brand-new crew's first run (Config/Endings.FirstLine; off until switched on)
	  Short Line  5 stops, the proposed default for new players
	  Long Line   10 stops, the veteran and status route

	  length(route)            stops on the route (run.stopCount)
	  level(route, k)          the Long Line stop index stop k's difficulty reads: Short stop k
	                           reads m(k) = {1, 2, 4, 6, 8}, so stops 1-2 match the Long Line and the
	                           Short Line still climbs to a late climax below the Long Line's peak; First
	                           stop k reads Config/Endings.FirstLine.Levels ({1, 2, 3}).
	                           Every stop-indexed difficulty input reads it (forStop over the Long
	                           Line's count, Threat, Hollow caps, leaks, skill checks, door-forcing);
	                           the stop clock and the tutorial's stop rules use the real k
	  isNew(runsEnded)         new until NewHandRuns runs reached RunEnd
	  isBrandNew(stats)        never reached a line's end (no victory, no First Line end); nil stats
	                           (a profile that did not load) is not brand-new
	  firstLine(brandNew, crew) the crew rides the First Line: the switch is on and at least
	                           FirstLine.CrewShare of the crew is brand-new
	  decide(anyNew, armE1, shortVotes, longVotes, firstLine?)
	                           the run's route and whether the crew had a choice: the First Line when
	                           firstLine; else any new member fixes it (E1's arm while E1 runs, else
	                           Short); otherwise the vote, with a tie or no votes going Long
]]

local Shared = script.Parent.Parent
local Endings = require(Shared.Config.Endings)
local Tuning = require(Shared.Config.Tuning)

export type Route = "First" | "Short" | "Long"

local Routes = {}

function Routes.length(route: Route?): number
	if route == "First" then
		return Endings.FirstLine.Stops
	end
	return if route == "Short" then Tuning.Run.Routes.Short else Tuning.Run.Routes.Long
end

-- The route a run of `stops` stops is on (a run state that predates routes reads Long).
function Routes.of(stops: number?): Route
	if stops == Endings.FirstLine.Stops then
		return "First"
	end
	return if stops == Tuning.Run.Routes.Short then "Short" else "Long"
end

function Routes.level(route: Route?, stop: number): number
	local levels = if route == "Short"
		then Tuning.Run.ShortLevels
		elseif route == "First" then Endings.FirstLine.Levels
		else nil
	if levels then
		return levels[math.clamp(stop, 1, #levels)]
	end
	return stop
end

function Routes.isNew(runsEnded: number?): boolean
	return (runsEnded or 0) < Tuning.Run.NewHandRuns
end

function Routes.isBrandNew(stats: { [string]: number }?): boolean
	if stats == nil then
		return false
	end
	return (stats.victories or 0) + (stats.firstLines or 0) == 0
end

function Routes.firstLine(brandNew: number, crew: number, enabled: boolean?): boolean
	local on = if enabled == nil then Endings.FirstLine.Enabled else enabled
	return on and crew > 0 and brandNew > 0 and brandNew / crew >= Endings.FirstLine.CrewShare
end

function Routes.decide(
	anyNew: boolean,
	armE1: string?,
	shortVotes: number,
	longVotes: number,
	firstLine: boolean?
): (Route, boolean)
	if firstLine then
		return "First", true
	end
	if anyNew then
		return if armE1 == "Long" then "Long" else "Short", true
	end
	return if shortVotes > longVotes then "Short" else "Long", false
end

return table.freeze(Routes)

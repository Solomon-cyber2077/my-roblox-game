--!strict
--[[
	Timed events at a stop (Logic/TimedEventSchedule plans them; the server's
	Events/TimedEventDirector runs them). Each comes with a HUD warning Lead seconds
	ahead, lasts `duration` and cleans up after itself. They only run while the doors are
	open (the Dwell phase), never two at once, with a Gap between them, and every one ends
	EndMargin seconds before Last Call. A dwell is roughly 150 to 300 seconds (Config/
	Difficulty StopClock, scaled by the station's size), so most stops get two.

	cue    an existing Config/Audio cue played with the warning
	title  the toast's headline; warning is the line under it
]]

export type Def = {
	weight: number,
	duration: number,
	title: string,
	warning: string,
	cue: string,
	breaks: number?,
	clearOfEnd: number?, -- seconds: the event is over at least this long before the doors close
	relief: { [string]: number }?,
}

local Events: { [string]: Def } = {
	-- every Hollow at the stop hunts the crew, and one more claws up at the fog front
	Surge = {
		weight = 1,
		duration = 15,
		title = "SURGE",
		warning = "Hollows are moving. Get near a lamp!",
		cue = "HollowScream",
	},
	-- the boiler in the Last Light strains during the stop (owner, 12-10): someone bleeds it at the
	-- firebox with a ring check (TrainService.StrainBegin, UI/BoilerGauge) before `duration` runs out,
	-- or two steam leaks burst once the train is moving (TrainService.OpenBreach). Never in the
	-- stop's last 30 seconds
	Breakdown = {
		weight = 1,
		duration = 30,
		title = "BOILER STRAIN",
		warning = "The boiler is straining! Bleed it at the firebox in the Last Light.",
		cue = "SteamLeak",
		breaks = 2,
		clearOfEnd = 30,
		relief = table.freeze({
			Hits = 3, -- hits on the dial to ease it; a miss costs one back
			Sweep = 1.6, -- seconds for the needle's one turn
			Zone = 46, -- degrees of the zone
			ZoneFrom = 70, -- where the zone may start, degrees from the top
			ZoneTo = 290,
			AfterHit = 0.35, -- seconds before the next check
			AfterMiss = 0.8,
			Reach = 8, -- studs from the firebox
		}),
	},
}
for _, def in Events do
	table.freeze(def)
end

return table.freeze({
	Lead = 9, -- seconds of warning before an event starts (8 to 10)
	FirstWarn = table.freeze({ 24, 40 }), -- seconds after the doors open the first warning may come
	Gap = table.freeze({ 30, 45 }), -- seconds from the end of one event to the next warning (cooldown)
	EndMargin = 8, -- every event is over this long before Last Call
	MaxPerStop = 2,
	Events = table.freeze(Events),
})

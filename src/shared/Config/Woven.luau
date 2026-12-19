--!strict
--[[
	Woven stops (owner, 2026-12-10/12): a twin of a stop laid out as a woven town, run beside the old one
	as a measured test. Each twin is its base archetype (same name, loot and route) with each side at
	Scale, its own street plan (Config/StationPlans `<base>_W`: one main street that bends soon after the
	platform, side streets that loop back, short dead ends with the best loot, alleys closed by fallen
	walls), the Yard and Grounds parts on, and the upper floors of its walk-in houses closed (only the
	stop's landmarks keep a real upstairs).

	A fixed split, not a coin (owner, 2026-12-14: "I clearly stated when we developed the improved
	stations, that we are halving the old ones and replacing them (the half gone)"). The stops in Bases
	(5 of the 10 in Stations.Order) are replaced by their twins on every visit; the old layouts stay in
	the code but leave rotation. The other half stays old (Logic/Woven.pick, Logic/Woven.group). Off unless
	Enabled. Telemetry tags each stop's rows `woven_*` or `old_*` with the base id, so the two halves can
	be set side by side.
]]

return table.freeze({
	Enabled = true,
	Scale = 0.75, -- each side (length and depth), rounded to whole tiles; the platform still fits the train
	MinStop = 2, -- never at stop 1 until its frame rate has been measured there (constraints 10.7)
	Suffix = "_W",
	-- the half of the old stops replaced by their woven twins (each needs a street plan in
	-- Config/StationPlans under `<base>_W`). Tiers 2,2,2,3,3 from stop 2 to 5 on; the half kept old
	-- (Halt, CoalYard, SignalWorks, Viaduct, Minehead) is tiers 1,2,2,3,3 from stop 1 to 5
	Bases = table.freeze({ "Market", "Schoolhouse", "Infirmary", "RailwayHotel", "PostTown" }),
	-- the station remake parts a twin turns on over Tuning.StationRemake.Parts
	Parts = table.freeze({ Yard = true, Grounds = true }) :: { [string]: boolean },
	-- the yard walls along a twin's streets (LayoutGen yardWalls, Builders/StationBuilder): higher than a
	-- jump, so the streets are the only ways through
	Walls = table.freeze({ Height = 12.5, Thick = 1, Sink = 0.4, Color = table.freeze({ 108, 70, 56 }) }),
	-- the soft "face the train" pull on a twin (Controllers that turn the camera toward the train):
	-- an ease of the camera's yaw over Ease seconds, only while the player moves and only when the
	-- train lies more than Behind degrees off their view; never a snap
	-- MaxRate: degrees a second at most; Window: seconds after a grab's escape it runs (the old snap's moment)
	Nudge = table.freeze({ Ease = 1.5, Behind = 120, MaxRate = 40, Window = 3 }),
})

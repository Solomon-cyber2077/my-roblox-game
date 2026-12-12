--!strict
--[[
	Woven stops (owner, 2026-12-10/12): a twin of a stop laid out as a woven town, run beside the old one
	as a measured test. Each twin is its base archetype (same name, loot and route) with each side at
	Scale, its own street plan (Config/StationPlans `<base>_W`: one main street that bends soon after the
	platform, side streets that loop back, short dead ends with the best loot, alleys closed by fallen
	walls), the Yard and Grounds parts on, and the upper floors of its walk-in houses closed (only the
	stop's landmarks keep a real upstairs).

	On a visit to a base stop, a coin seeded by the run and the stop picks the twin Share of the time
	(Logic/Woven.pick). Off unless Enabled. Telemetry tags the twin's rows `woven` with the base id.
]]

return table.freeze({
	Enabled = false,
	Share = 0.5, -- the chance a visit to a base stop gets its twin
	Scale = 0.75, -- each side (length and depth), rounded to whole tiles; the platform still fits the train
	MinStop = 2, -- never at stop 1 until its frame rate has been measured there (constraints 10.7)
	Suffix = "_W",
	-- the stops with a woven twin (each needs a street plan in Config/StationPlans under `<base>_W`)
	Bases = table.freeze({ "Market", "Schoolhouse", "Infirmary", "RailwayHotel", "PostTown" }),
	-- the station remake parts a twin turns on over Tuning.StationRemake.Parts
	Parts = table.freeze({ Yard = true, Grounds = true }) :: { [string]: boolean },
	-- the yard walls along a twin's streets (LayoutGen yardWalls, Builders/StationBuilder): higher than a
	-- jump, so the streets are the only ways through
	Walls = table.freeze({ Height = 8.5, Thick = 1, Sink = 0.4, Color = table.freeze({ 108, 70, 56 }) }),
	-- the soft "face the train" pull on a twin (Controllers that turn the camera toward the train):
	-- an ease of the camera's yaw over Ease seconds, only while the player moves and only when the
	-- train lies more than Behind degrees off their view; never a snap
	-- MaxRate: degrees a second at most; Window: seconds after a grab's escape it runs (the old snap's moment)
	Nudge = table.freeze({ Ease = 1.5, Behind = 120, MaxRate = 40, Window = 3 }),
})

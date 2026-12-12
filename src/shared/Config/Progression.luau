--!strict
--[[
	Crew Rank curve and Line Mastery milestones.

	XP needed to reach rank L:  XP(L) = round(120 * (L - 1) ^ 1.55), capped at rank 60.
	Milestones read lifetime stats from the profile; each grants once. One list, easiest first,
	shown in the Ticket book's Service Record tab. A status item (earned, never sold) is a milestone
	whose reward is that item; its `record` in Config/Cosmetics must match the milestone's
	requirements, which the check below asserts. `all`, when present, lists every requirement (AND);
	`stat`/`goal` is then its first.
]]

local Cosmetics = require(script.Parent.Cosmetics)
local Endings = require(script.Parent.Endings)

export type Requirement = Cosmetics.Requirement

export type Milestone = {
	id: string,
	name: string,
	description: string,
	stat: string,
	goal: number,
	all: { Requirement }?,
	reward: { brass: number?, cosmetic: string?, note: string? }, -- note: a keepsake with no item
}

local Milestones: { Milestone } = {
	{
		id = "AllAboard",
		name = "Dog Leap Stairs",
		description = "Depart your first station alive.",
		stat = "stationsDeparted",
		goal = 1,
		-- enough with the stop's pay for the cheapest lamp (Config/Cosmetics lantern_roundhouse), so a
		-- first run cashed out at stop 1 leaves with something to buy
		reward = { brass = 270 },
	},
	{
		id = "LineRunner",
		name = "Turnagain Lane",
		description = "Reach station 5 in a single run.",
		stat = "bestStation",
		goal = 5,
		reward = { brass = 150 },
	},
	{
		id = "Stoker",
		name = "Salamander Street",
		description = "Deliver 100 coal to the bunker.",
		stat = "coalDelivered",
		goal = 100,
		reward = { brass = 200 },
	},
	{
		id = "Tinker",
		name = "Bucklemaker Wynd",
		description = "Deliver 50 parts to the train.",
		stat = "partsDelivered",
		goal = 50,
		reward = { brass = 200 },
	},
	{
		id = "NoOneLeftBehind",
		name = "Bleeding Heart Yard",
		description = "Fire a flare that brings a crewmate back.",
		stat = "rescues",
		goal = 1,
		reward = { brass = 150 },
	},
	{
		id = "LastSecondHero",
		name = "Frying Pan Alley",
		description = "Board in the final two seconds of a departure.",
		stat = "clutchBoards",
		goal = 1,
		reward = { brass = 150 },
	},
	{
		id = "Collector",
		name = "Shambles",
		description = "Bank 10 relics on the train.",
		stat = "relicsBanked",
		goal = 10,
		reward = { brass = 250 },
	},
	{
		id = "DeepLine",
		name = "Deep Line",
		description = "Reach stop 8 in a single Relief.",
		stat = "bestStation",
		goal = 8,
		reward = { brass = 300 },
	},
	{
		id = "EndOfTheLine",
		name = "World's End Close",
		description = "Ride a line to its last stop.",
		stat = "victories",
		goal = 1,
		reward = { cosmetic = "livery_terminus" },
	},
	{
		id = "uniform_conductor_terminus",
		name = "Long Line Conductor",
		description = "Finish the Long Line.",
		stat = "longVictories",
		goal = 1,
		reward = { cosmetic = "uniform_conductor_terminus" },
	},
	{
		id = "OldHand",
		name = "Old Hand",
		description = "Reach Crew Rank 10.",
		stat = "rank",
		goal = 10,
		reward = { cosmetic = "livery_smokebox" },
	},
	{
		id = "AuroraWatch",
		name = "Ogleforth",
		description = "Ride a line to its last stop three times.",
		stat = "victories",
		goal = 3,
		reward = { brass = 300 },
	},
	{
		id = "Stationmaster",
		name = "Stationmaster",
		description = "Ride a line to its last stop five times.",
		stat = "victories",
		goal = 5,
		reward = { brass = 400 },
	},
	{
		id = "uniform_stoker_veteran",
		name = "Old Fireman",
		description = "Depart 25 stations alive.",
		stat = "stationsDeparted",
		goal = 25,
		reward = { cosmetic = "uniform_stoker_veteran" },
	},
	{
		id = "Veteran",
		name = "Seething Lane",
		description = "Finish 25 runs.",
		stat = "runs",
		goal = 25,
		reward = { brass = 300 },
	},
	{
		id = "RoyalRoad",
		name = "Hanging Sword Alley",
		description = "Finish the Long Line and depart 50 stops in all.",
		stat = "longVictories",
		goal = 1,
		all = { { stat = "longVictories", goal = 1 }, { stat = "stationsDeparted", goal = 50 } },
		reward = { cosmetic = "livery_royal" },
	},
}

-- The line's-end records (Config/Endings), only while their switches are on: the First Line's receipt
-- (no Brass, no item: the record itself is the keepsake) and the Long Line's prestige livery.
if Endings.FirstLine.Enabled then
	table.insert(Milestones, {
		id = "FirstLine",
		name = "First Line",
		description = "Ride the First Line to its end.",
		stat = "firstLines",
		goal = 1,
		reward = { note = "Receipt" },
	})
end
if Endings.Tiers.Enabled then
	local livery = Endings.Livery
	local requirement = livery.record[1]
	table.insert(Milestones, {
		id = livery.milestone,
		name = livery.name,
		description = "Ride the Long Line to its last stop.",
		stat = requirement.stat,
		goal = requirement.goal,
		all = livery.record,
		reward = { cosmetic = livery.id },
	})
end

-- A status item's record and its milestone must ask for the same thing.
local function sameRecord(milestone: Milestone, record: { Requirement }): boolean
	local all = milestone.all or { { stat = milestone.stat, goal = milestone.goal } }
	if #all ~= #record then
		return false
	end
	for i, req in record do
		if all[i].stat ~= req.stat or all[i].goal ~= req.goal then
			return false
		end
	end
	return true
end

local ById: { [string]: Milestone } = {}
for _, milestone in Milestones do
	assert(ById[milestone.id] == nil, `duplicate milestone {milestone.id}`)
	ById[milestone.id] = milestone
	local cosmetic = milestone.reward.cosmetic
	local def = if cosmetic then Cosmetics.ById[cosmetic] else nil
	if def and def.record then
		assert(
			def.milestone == milestone.id,
			`{cosmetic} names milestone {def.milestone}, not {milestone.id}`
		)
		assert(
			sameRecord(milestone, def.record),
			`{milestone.id}: requirements differ from {cosmetic}'s record`
		)
	end
	table.freeze(milestone.reward)
	table.freeze(milestone)
end

return table.freeze({
	Milestones = table.freeze(Milestones),
	ById = table.freeze(ById),
	Rank = table.freeze({ Scale = 120, Exponent = 1.55, Max = 60 }),
	-- how a requirement reads on the Outfitter and the Service Record (%d is the goal)
	StatText = table.freeze({
		victories = "%d last stops reached",
		firstLines = "%d First Line ridden",
		longVictories = "%d Long Line finish",
		stationsDeparted = "%d stops departed",
		bestStation = "Reach stop %d",
		clutchBoards = "%d last-second boardings",
		rescues = "%d flare rescues",
		runs = "%d Reliefs",
		rank = "Crew Rank %d",
	} :: { [string]: string }),
	-- Lifetime stats every profile carries (missing keys default to 0).
	Stats = table.freeze({
		"runs",
		"victories",
		"firstLines", -- First Line ends (Config/Endings): kept apart from victories
		"longVictories", -- Long Line victories only (Design step 10; gates the Long Line's status items)
		"stationsDeparted",
		"bestStation",
		"coalDelivered",
		"partsDelivered",
		"relicsBanked",
		"rescues",
		"clutchBoards",
		"charterStamps",
		"eliminations",
	}),
})

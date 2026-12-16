--!strict

-- rank: earned at that Crew Rank. firstLines: earned once stats.firstLines reaches it (a finished
-- First Line run, Config/Endings.FirstLine). hidden: kept so saved equips and unlocks still resolve,
-- but never shown, earned, equipped or worn; a player with one equipped wears no title.
export type Title = {
	id: string,
	name: string,
	color: string,
	rank: number?,
	firstLines: number?,
	hidden: boolean?,
}

local all: { Title } = {
	{ id = "ragged", name = "Ragged Hand", color = "E9D8C2", hidden = true },
	{ id = "pungent", name = "Pungent Hand", color = "F4D89F", rank = 2 },
	{ id = "fledged", name = "Fledged Hand", color = "F2C6B4", firstLines = 1 },
	{ id = "crooked", name = "Severed Hand", color = "C3E0F7", rank = 4, hidden = true },
	{ id = "rancid", name = "Rancid Hand", color = "D4E1A7", rank = 6, hidden = true },
	{ id = "fetid", name = "Fetid Hand", color = "BFE5C6", rank = 8, hidden = true },
}

local byId: { [string]: Title } = {}
local shown: { Title } = {}
for _, title in all do
	byId[title.id] = title
	if not title.hidden then
		table.insert(shown, title)
	end
end

local Titles = {
	All = all,
	-- the titles players can see and earn
	List = shown,
	ById = byId,
	-- written to a profile on the first Hall visit (marks the visit); hidden, so it shows no title
	InitialId = all[1].id,
	NameColors = { "D5D1C8", "CCD3D6", "D6CED6", "CCD4CC" },
}

function Titles.isUnlocked(title: Title, rank: number, visitedHall: boolean, firstLines: number?): boolean
	if title.hidden or not visitedHall then
		return false
	end
	if title.firstLines then
		return (firstLines or 0) >= title.firstLines
	end
	return title.rank == nil or rank >= title.rank
end

-- The title a player wears in the Hall: the equipped one when it can be worn, else Pungent Hand if
-- earned, else none.
function Titles.worn(equippedId: string?, rank: number, firstLines: number?): Title?
	local equipped = if equippedId then byId[equippedId] else nil
	if equipped and Titles.isUnlocked(equipped, rank, true, firstLines) then
		return equipped
	end
	local fallback = byId.pungent
	return if Titles.isUnlocked(fallback, rank, true, firstLines) then fallback else nil
end

function Titles.seenKey(id: string): string
	return "TitleSeen_" .. id
end

function Titles.isUnread(
	title: Title,
	rank: number,
	visitedHall: boolean,
	seenHints: { [string]: boolean }?,
	firstLines: number?
): boolean
	return Titles.isUnlocked(title, rank, visitedHall, firstLines)
		and (not seenHints or not seenHints[Titles.seenKey(title.id)])
end

function Titles.validNameColorIndex(index: any): boolean
	return type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #Titles.NameColors
end

-- The caller rolls uniformly over all colors on the first session and over one fewer thereafter.
function Titles.nextNameColorIndex(previous: number, roll: number): number
	return if Titles.validNameColorIndex(previous) and roll >= previous then roll + 1 else roll
end

return Titles

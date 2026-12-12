--!strict

export type Title = { id: string, name: string, color: string, rank: number? }

local list: { Title } = {
	{ id = "ragged", name = "Ragged Hand", color = "E9D8C2" },
	{ id = "pungent", name = "Pungent Hand", color = "F4D89F", rank = 2 },
	{ id = "crooked", name = "Crooked Hand", color = "C3E0F7", rank = 4 },
	{ id = "rancid", name = "Rancid Hand", color = "D4E1A7", rank = 6 },
	{ id = "fetid", name = "Fetid Hand", color = "BFE5C6", rank = 8 },
	{ id = "putrid", name = "Putrid Hand", color = "FAD1C7", rank = 10 },
	{ id = "blighted", name = "Blighted Hand", color = "ACE7E1", rank = 12 },
	{ id = "pestilent", name = "Pestilent Hand", color = "F4D0E9", rank = 14 },
	{ id = "grotesque", name = "Grotesque Hand", color = "DBD3FF", rank = 18 },
}

local byId: { [string]: Title } = {}
for _, title in list do
	byId[title.id] = title
end

local Titles = {
	List = list,
	ById = byId,
	InitialId = list[1].id,
	NameColors = { "D5D1C8", "CCD3D6", "D6CED6", "CCD4CC" },
}

function Titles.isUnlocked(title: Title, rank: number, visitedHall: boolean): boolean
	return visitedHall and (title.rank == nil or rank >= title.rank)
end

function Titles.seenKey(id: string): string
	return "TitleSeen_" .. id
end

function Titles.isUnread(
	title: Title,
	rank: number,
	visitedHall: boolean,
	seenHints: { [string]: boolean }?
): boolean
	return Titles.isUnlocked(title, rank, visitedHall)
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

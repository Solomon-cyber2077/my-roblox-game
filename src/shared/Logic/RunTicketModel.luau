--!strict
--[[
	The end-of-run ticket's data: one hero line for how the run ended, this player's own cause
	(Logic/DeathCause), at most three supporting stats (stops reached, loot, the crew by their
	initials) and the stamp. UI/RunTicket draws any table of this shape, so the ticket book
	(brief F) can keep these and redraw old runs.
]]

local Shared = script.Parent.Parent
local Tuning = require(Shared.Config.Tuning)
local DeathCause = require(Shared.Logic.DeathCause)
local RunLog = require(Shared.Logic.RunLog)
local Rank = require(Shared.Logic.Rank)
local Cosmetics = require(Shared.Config.Cosmetics)
local Catalog = require(Shared.Logic.Catalog)

export type CrewMark = { initials: string, name: string, lost: boolean, userId: number? }
export type Stat = { label: string, value: string }
export type Data = {
	serial: string,
	won: boolean,
	hero: string,
	causeTitle: string,
	causeLine: string,
	stats: { Stat }, -- never more than three; the crew's is the last and is drawn from `crew`
	crew: { CrewMark },
	stamp: string,
	nextLine: string?, -- what the player is working toward; old tickets have none
	returnLine: string?, -- why come back tomorrow (the daily first-run bonus)
}

export type CrewEntry = { name: string?, status: string?, cause: string? }
export type Input = {
	outcome: string?,
	log: { any }?,
	nextStop: number?,
	xp: number?, -- lifetime XP, for the NEXT line
	stopCount: number?, -- run.stopCount: a Short Line's victory stamps SHORT LINE
	runId: string?,
	crew: { [string]: CrewEntry }?,
	cashedOut: { [string]: string }?, -- run.cashedOut: user id -> display name; no longer in `crew`
	cashOutStop: number?, -- run.cashOutStop: the stop the last cash-out was taken at
	brass: number?, -- profile.brass, for the next-item line
	owned: { [string]: boolean }?, -- profile.owned
	bonusDay: number?, -- profile.bonusDay: the UTC day the first-run bonus was last paid
	day: number?, -- today (Catalog.dayNumber); nil leaves the old rank line
	me: string,
}

local RunTicketModel = {}

RunTicketModel.MaxStats = 3

local HERO: { [string]: string } = {
	Victory = "ALL STOPS MADE",
	Wiped = "THE CREW WAS LOST",
	Derailed = "THE TRAIN WAS LOST",
	CashedOut = "THE CREW CASHED OUT",
}

local MADE_IT = { title = "MADE IT", line = "You rode it to the last stop." }
local function cashedOutWords(stop: number?): { title: string, line: string }
	return {
		title = "CASHED OUT",
		line = `You walked away at stop {stop or Tuning.Run.CashOutStop} with your pay and your life.`,
	}
end

-- Up to two capital letters for a display name: "Tall Grove" and "TallGrove" are both TG.
function RunTicketModel.initials(name: string?): string
	local text = name or ""
	local words: { string } = {}
	for word in string.gmatch(text, "%w+") do
		table.insert(words, word)
	end
	if #words == 0 then
		return "?"
	end
	if #words >= 2 then
		return string.upper(string.sub(words[1], 1, 1) .. string.sub(words[2], 1, 1))
	end
	local word = words[1]
	local second = string.match(string.sub(word, 2), "%u") -- a capital inside: TallGrove
	return string.upper(string.sub(word, 1, 1) .. (second or string.sub(word, 2, 2)))
end

function RunTicketModel.build(input: Input): Data
	local outcome = input.outcome or "Wiped"
	local won = outcome == "Victory"
	local totals = RunLog.totals(input.log :: any)
	local crew: { [string]: CrewEntry } = table.clone(input.crew or {})
	local cashedOut: { [string]: string } = input.cashedOut or {}
	-- whoever cashed out left the crew list; they rode with this crew all the same
	for key, name in cashedOut do
		if crew[key] == nil then
			crew[key] = { name = name, status = "CashedOut" }
		end
	end

	-- your own line: how you went down, or that you made it
	local mine = crew[input.me]
	local words: { title: string, line: string }
	if cashedOut[input.me] then
		words = cashedOutWords(input.cashOutStop)
	elseif won and not (mine and mine.status == "Eliminated") then
		words = MADE_IT
	elseif mine and mine.cause then
		-- how you went down; or Wrecked, still aboard when the train failed
		words = DeathCause.line(mine.cause)
	elseif outcome == "Derailed" then
		words = DeathCause.line("Wrecked")
	else
		words = DeathCause.line("Other")
	end

	local keys: { string } = {}
	for key in crew do
		table.insert(keys, key)
	end
	table.sort(keys)
	local marks: { CrewMark } = {}
	for _, key in keys do
		local entry = crew[key]
		table.insert(marks, {
			userId = tonumber(key),
			initials = RunTicketModel.initials(entry.name),
			name = entry.name or "",
			lost = entry.status == "Eliminated",
		})
	end
	local initials: { string } = {}
	for _, mark in marks do
		table.insert(initials, mark.initials)
	end

	return {
		serial = `No. {string.upper(string.sub(string.gsub(input.runId or "", "%W", ""), 1, 6))}`,
		won = won,
		hero = HERO[outcome] or HERO.Wiped,
		causeTitle = words.title,
		causeLine = words.line,
		stats = {
			{ label = "STOPS REACHED", value = tostring(totals.stops) },
			{ label = "LOOT", value = tostring(totals.loot) },
			{ label = "CREW", value = table.concat(initials, " · ") },
		},
		crew = marks,
		nextLine = if input.day
			then RunTicketModel.goalLine(input.xp, input.brass, input.owned, input.day)
			elseif input.xp then RunTicketModel.nextLine(input.xp)
			else nil,
		returnLine = if input.day then RunTicketModel.returnLine(input.bonusDay, input.day) else nil,
		stamp = RunLog.final(
			outcome :: any,
			RunLog.endStop(input.log :: any, input.nextStop),
			input.stopCount == Tuning.Run.Routes.Short,
			input.cashOutStop
		),
	}
end

-- The cheapest Brass item on the shelf this player does not own (hidden categories left out).
function RunTicketModel.nextItem(
	owned: { [string]: boolean }?,
	day: number
): (Cosmetics.CosmeticDef?, number?)
	local best, bestPrice = nil, math.huge
	for _, def in Cosmetics.List do
		local price = Catalog.brassPrice(def.id, day)
		if price and not Cosmetics.Hidden[def.category] and not Catalog.isOwned(owned or {}, def.id) then
			if price < bestPrice then
				best, bestPrice = def, price
			end
		end
	end
	return best, if best then bestPrice else nil
end

-- What the player is working toward: the next Brass item when there is one, else the next rank.
function RunTicketModel.goalLine(
	xp: number?,
	brass: number?,
	owned: { [string]: boolean }?,
	day: number
): string?
	local item, price = RunTicketModel.nextItem(owned, day)
	if item and price and brass then
		if brass >= price then
			return `{string.upper(item.name)} IS YOURS TO BUY AT THE OUTFITTER`
		end
		return `NEXT: {string.upper(item.name)} IN {price - brass} BRASS`
	end
	return if xp then RunTicketModel.nextLine(xp) else nil
end

-- A reason to come back: the first run of each UTC day pays double Brass (Tuning.Economy).
function RunTicketModel.returnLine(bonusDay: number?, day: number): string
	local m = Tuning.Economy.DailyFirstRunMultiplier
	if bonusDay == day then
		return `TOMORROW: YOUR FIRST RUN PAYS {m}x BRASS`
	end
	return `TODAY'S FIRST RUN STILL PAYS {m}x BRASS`
end

-- The ticket's NEXT line: the XP left to the next Crew Rank; nil at the top rank.
function RunTicketModel.nextLine(xp: number): string?
	local rank, into, span = Rank.progress(xp)
	if span == 0 then
		return nil
	end
	return `NEXT: CREW RANK {rank + 1} IN {span - into} XP`
end

return table.freeze(RunTicketModel)

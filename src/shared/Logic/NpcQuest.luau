--!strict
--[[
	Crew errands within one run. Pure: NpcService holds the state and calls these.

	Co-op model (approved): each player's story is saved separately, but a run carries
	one errand per NPC, the one at the crew's lowest saved stage. The errand is shared:
	anyone can pick up or deliver its item, and finishing it credits everyone still in
	the run (the left-behind rule decides who that is). Players at the errand's stage
	advance their story; players already past it (or joiners behind it) "lend a hand"
	for a little Brass and keep their own stage.

	Errand status: Offered (nobody has talked to the NPC yet) -> Active -> Done,
	or Failed when the run ends first. A failed errand stays at the same stage.

	A resident is live (builds, talks, runs errands) only when it is enabled AND every line and
	errand text slot is written (an empty string is an owner slot not filled yet). Ahead errands
	(Logic/NpcAhead) also need `opts.ahead` (Tuning.Npc.AheadErrands). Once the whole crew has
	finished a chain, a resident's `standing` errand runs instead; it never moves anyone's stage.
]]

local Npcs = require(script.Parent.Parent.Config.Npcs)
local Quests = require(script.Parent.Parent.Config.NpcQuests)
local NpcAhead = require(script.Parent.NpcAhead)
local NpcDialogue = require(script.Parent.NpcDialogue)

export type Status = "Offered" | "Active" | "Done" | "Failed"

export type RunQuest = {
	npc: string,
	quest: string,
	stage: number,
	status: Status,
	found: boolean, -- Find: someone in the crew is carrying the item; Ahead: the leg's want is met
	standing: boolean?, -- the resident's standing errand (after the chain)
	ahead: NpcAhead.Leg?, -- Ahead: this leg's ask
}

export type StartOpts = { ahead: boolean? }

export type Credit = { advance: boolean, story: string? }

local NpcQuest = {}

function NpcQuest.questAt(npcId: string, stage: number): Quests.QuestDef?
	local def = Npcs.List[npcId]
	local id = def and def.chain[stage]
	return if id then Quests[id] else nil
end

function NpcQuest.chainLength(npcId: string): number
	local def = Npcs.List[npcId]
	return if def then #def.chain else 0
end

-- The stage the run's errand comes from: the lowest stage among the crew whose chain is not
-- finished. nil when every crew member has finished this NPC's chain (or there is no crew).
function NpcQuest.runStage(stages: { number }, chainLength: number): number?
	local lowest: number? = nil
	for _, stage in stages do
		if stage <= chainLength and (lowest == nil or stage < lowest) then
			lowest = stage
		end
	end
	return lowest
end

local function filled(text: string?): boolean
	return text == nil or text ~= ""
end

local function questReady(quest: Quests.QuestDef?): boolean
	if quest == nil then
		return false
	end
	if quest.title == "" or quest.story == "" or quest.brief == "" or not filled(quest.carried) then
		return false
	end
	if quest.kind == "Ahead" then
		if quest.carried == nil or not filled(quest.idle) then
			return false
		end
		for _, kind in NpcAhead.KINDS do
			local word = (quest.haul or {})[kind]
			if word == nil or word == "" then
				return false
			end
		end
	end
	return true
end

-- Every line and every errand text the resident uses is written (no empty owner slot left).
function NpcQuest.linesReady(def: Npcs.NpcDef): boolean
	if #def.lines == 0 then
		return false
	end
	for _, line in def.lines do
		if line.text == "" then
			return false
		end
	end
	for _, id in def.chain do
		if not questReady(Quests[id]) then
			return false
		end
	end
	return def.standing == nil or questReady(Quests[def.standing])
end

-- Whether the resident is built and talks: switched on and fully written.
function NpcQuest.live(def: Npcs.NpcDef?): boolean
	return def ~= nil and def.enabled and NpcQuest.linesReady(def)
end

local function make(def: Npcs.NpcDef, quest: Quests.QuestDef, stage: number, opts: StartOpts?): RunQuest?
	if quest.kind == "Ahead" and not (opts and opts.ahead) then
		return nil
	end
	local rq: RunQuest = { npc = def.id, quest = quest.id, stage = stage, status = "Offered", found = false }
	if quest.kind == "Ahead" then
		rq.ahead = NpcAhead.newLeg()
	end
	return rq
end

-- The run's errand for a resident from its definition (NpcQuest.start looks it up by id).
function NpcQuest.startFor(def: Npcs.NpcDef?, stages: { number }, opts: StartOpts?): RunQuest?
	if def == nil or not NpcQuest.live(def) then
		return nil
	end
	local stage = NpcQuest.runStage(stages, #def.chain)
	if stage == nil then
		local standing = if def.standing and #stages > 0 then Quests[def.standing] else nil
		local rq = if standing then make(def, standing, #def.chain + 1, opts) else nil
		if rq then
			rq.standing = true
		end
		return rq
	end
	local id = def.chain[stage]
	local quest = if id then Quests[id] else nil
	return if quest then make(def, quest, stage, opts) else nil
end

function NpcQuest.start(npcId: string, stages: { number }, opts: StartOpts?): RunQuest?
	return NpcQuest.startFor(Npcs.List[npcId], stages, opts)
end

-- A new cruise: an Ahead errand asks for the stop the crew chose. Returns whether it is Ahead.
function NpcQuest.turn(rq: RunQuest, kind: string?, station: string?, stop: number): boolean
	local leg = rq.ahead
	if leg == nil or rq.status == "Done" or rq.status == "Failed" then
		return false
	end
	NpcAhead.turn(leg, kind, station, stop)
	rq.found = false
	return true
end

-- Talking to the resident while the leg's want is met hands it in.
function NpcQuest.canHand(rq: RunQuest): boolean
	return rq.ahead ~= nil and rq.status == "Active" and NpcAhead.canHand(rq.ahead)
end

-- Hands the leg in; returns true when that finishes the errand (the caller completes it).
function NpcQuest.hand(rq: RunQuest): boolean
	if not NpcQuest.canHand(rq) then
		return false
	end
	local leg = rq.ahead :: NpcAhead.Leg
	local finished = NpcAhead.hand(leg, if rq.standing then nil else Quests[rq.quest].count)
	rq.found = false
	return finished
end

-- What the leg's ask wants, for the tracker and lines.
function NpcQuest.want(rq: RunQuest): number
	local leg = rq.ahead
	local wants = Quests[rq.quest].wants
	return if leg and wants and leg.ask then wants[leg.ask] or 0 else 0
end

-- Placeholders an Ahead errand's text may use.
function NpcQuest.vars(rq: RunQuest): { [string]: string | number }
	local leg = rq.ahead
	if leg == nil then
		return {}
	end
	local quest = Quests[rq.quest]
	return {
		station = leg.station or "",
		haul = if leg.ask then (quest.haul or {})[leg.ask] or "" else "",
		want = NpcQuest.want(rq),
		brought = leg.brought,
	}
end

-- Talking to the NPC while the errand is on offer takes it on.
function NpcQuest.accept(rq: RunQuest): RunQuest
	if rq.status == "Offered" then
		rq.status = "Active"
	end
	return rq
end

function NpcQuest.complete(rq: RunQuest): RunQuest
	if rq.status == "Active" or rq.status == "Offered" then
		rq.status = "Done"
	end
	return rq
end

-- The run is over: an errand that is not done has failed.
function NpcQuest.finish(rq: RunQuest): RunQuest
	if rq.status ~= "Done" then
		rq.status = "Failed"
	end
	return rq
end

-- Whether the errand's item should be hidden at this docked stop.
function NpcQuest.shouldSpawn(rq: RunQuest, stop: number): boolean
	local quest = Quests[rq.quest]
	if quest.kind ~= "Find" or rq.status ~= "Active" or rq.found then
		return false
	end
	local stops = quest.stops :: { number }
	return stop >= stops[1] and stop <= stops[2]
end

-- Whether talking to the NPC while holding the item hands it over.
function NpcQuest.canDeliver(rq: RunQuest, carrying: boolean): boolean
	return Quests[rq.quest].kind == "Find" and rq.status == "Active" and carrying
end

function NpcQuest.completesAtLineEnd(rq: RunQuest): boolean
	return Quests[rq.quest].kind == "Survive" and rq.status ~= "Done" and rq.status ~= "Failed"
end

-- What finishing the errand gives one crew member, by their own saved stage: the Hand at this
-- stage moves on and hears its story; anyone else simply lent a hand.
function NpcQuest.credit(rq: RunQuest, playerStage: number): Credit
	if rq.standing then
		return { advance = false }
	end
	if playerStage == rq.stage then
		return { advance = true, story = Quests[rq.quest].story }
	end
	return { advance = false }
end

-- The tracker's line for this errand.
function NpcQuest.trackerText(rq: RunQuest): string
	local quest = Quests[rq.quest]
	local name = Npcs.List[rq.npc].name
	if rq.status == "Offered" then
		return `Talk to {name}.`
	elseif rq.status == "Done" then
		return "Done. Paid at the last stop."
	elseif rq.status == "Failed" then
		return "The line ran out first."
	end
	local leg = rq.ahead
	if leg then
		local vars = NpcQuest.vars(rq)
		local open = leg.ask ~= nil and leg.ask ~= "sealed" and not leg.handed
		local text = if not open then quest.idle elseif rq.found then quest.carried else quest.brief
		return NpcDialogue.fill(text or quest.brief, vars)
	end
	if rq.found and quest.carried then
		return quest.carried
	end
	return quest.brief
end

return NpcQuest

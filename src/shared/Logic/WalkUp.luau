--!strict
--[[
	Walk-up errands (Config/WalkUp): pure rules. Services/WalkUpService holds the state and acts.

	A run carries at most one walk-up errand, shared by the crew like any errand (Logic/NpcQuest
	runs its Find rules). Within a run:

	  approach  once a run at most, to ONE Hand: one who still needs the errand and was never
	            approached about it, the nearest within `radius` of the resident. An approach that
	            could not happen (the Hand walked off, the stop point sits in a keep-out) may be
	            tried again after `retrySeconds`; one that landed never repeats, this run or later.
	  bubble    only the approached Hand can answer it, while it shows (plus a little grace).
	  talk      walking up to the resident later: a Hand who was approached and has not done the
	            errand takes it on; carrying the item hands it over; otherwise one reminder a run.

	Per Hand, saved in the resident's save entry: `seen[Config/WalkUp.seenKey(id)]` (approached) and
	`done[quest]` (finished). Nothing else is saved, so a failed errand simply comes back.
]]

local Items = require(script.Parent.Parent.Config.Items)
local Npcs = require(script.Parent.Parent.Config.Npcs)
local Quests = require(script.Parent.Parent.Config.NpcQuests)
local WalkUpConfig = require(script.Parent.Parent.Config.WalkUp)
local ResidentWalk = require(script.Parent.ResidentWalk)

export type HandState = { done: boolean, approached: boolean }

export type Bubble = { key: string, closesAt: number, answered: boolean }

export type RunState = {
	approached: boolean, -- an approach landed this run
	pending: boolean, -- she is walking over now
	retryAt: number, -- no approach before this time
	bubble: Bubble?,
}

export type Candidate = { key: string, distance: number, hand: HandState }

export type TalkAction = "Offer" | "Deliver" | "Waiting"

local WalkUp = {}

local LINE_SLOTS = table.freeze({ "approach", "reply", "sought", "waiting", "thanks", "helper" })
local QUEST_SLOTS = table.freeze({ "title", "brief", "carried", "story" })

WalkUp.LINE_SLOTS = LINE_SLOTS
WalkUp.QUEST_SLOTS = QUEST_SLOTS

-- The owner slots still empty for an errand, as "lines.approach" / "quest.title" names.
function WalkUp.emptySlots(errand: WalkUpConfig.Errand): { string }
	local out = {}
	for _, slot in LINE_SLOTS do
		local text = (errand.lines :: any)[slot]
		if type(text) ~= "string" or text == "" then
			table.insert(out, `lines.{slot}`)
		end
	end
	local quest = Quests[errand.quest]
	for _, slot in QUEST_SLOTS do
		local text = if quest then (quest :: any)[slot] else nil
		if type(text) ~= "string" or text == "" then
			table.insert(out, `quest.{slot}`)
		end
	end
	return out
end

-- Why an errand cannot run as built, or nil. Covers wiring, not the owner's text.
function WalkUp.problem(errand: WalkUpConfig.Errand): string?
	local npc = Npcs.List[errand.npc]
	if npc == nil then
		return `no resident {errand.npc}`
	elseif npc.walk == nil then
		return `{errand.npc} does not walk, so cannot walk up`
	end
	local quest = Quests[errand.quest]
	if quest == nil then
		return `no errand {errand.quest}`
	elseif quest.kind ~= "Find" or quest.item == nil or quest.stops == nil then
		return `{errand.quest} is not a Find errand`
	elseif quest.npc ~= errand.npc then
		return `{errand.quest} belongs to {quest.npc}`
	end
	for _, id in npc.chain do
		if id == errand.quest then
			return `{errand.quest} is in {errand.npc}'s chain`
		end
	end
	if not WalkUp.isQuestItem(quest.item :: string) then
		return `{quest.item} is not a quest item`
	end
	return nil
end

-- A quest item: exists, is kept like a tool, worth nothing and pays no Brass or supplies.
function WalkUp.isQuestItem(itemId: string): boolean
	local def = Items[itemId]
	return def ~= nil
		and def.kind == "Tool"
		and def.value == 0
		and def.brass == nil
		and def.coal == nil
		and def.parts == nil
		and def.use == nil
end

function WalkUp.eligible(completedRuns: number?, tutorialTier: number): boolean
	return tutorialTier == 0 and (completedRuns or 0) >= 3
end

-- Whether the feature runs: switched on, and every listed errand wired, its resident switched on
-- and every owner slot written. `enabled` defaults to Config/WalkUp.Enabled. The second value
-- says why not.
function WalkUp.live(enabled: boolean?): (boolean, string?)
	local on = if enabled == nil then WalkUpConfig.Enabled else enabled
	if not on then
		return false, "switched off"
	end
	if #WalkUpConfig.Order == 0 then
		return false, "no errands listed"
	end
	for _, id in WalkUpConfig.Order do
		local errand = WalkUpConfig.List[id]
		if errand == nil then
			return false, `no errand {id}`
		end
		local problem = WalkUp.problem(errand)
		if problem then
			return false, problem
		end
		if not Npcs.List[errand.npc].enabled then
			return false, `{errand.npc} is switched off`
		end
		local empty = WalkUp.emptySlots(errand)
		if #empty > 0 then
			return false, `{id} has {#empty} unwritten line slots`
		end
	end
	return true, nil
end

-- A bounty board's hook: whether this Hand can still be handed the errand.
function WalkUp.offerable(hand: HandState): boolean
	return not hand.done
end

-- The run's walk-up errand: the first in `order` some crew member still needs, or nil.
function WalkUp.runErrand(order: { string }, crew: { { [string]: HandState } }): string?
	for _, id in order do
		for _, hands in crew do
			local hand = hands[id]
			if hand and WalkUp.offerable(hand) then
				return id
			end
		end
	end
	return nil
end

function WalkUp.newRun(now: number, afterSeconds: number): RunState
	return { approached = false, pending = false, retryAt = now + afterSeconds, bubble = nil }
end

-- Whether she may set off towards a Hand now (the errand still on offer to the crew).
function WalkUp.mayApproach(state: RunState, now: number, offered: boolean): boolean
	return offered and not state.approached and not state.pending and now >= state.retryAt
end

-- The ONE Hand to approach: the nearest within `radius` who still needs the errand and was never
-- approached about it. Ties go to the lower key, so the choice never depends on table order.
function WalkUp.pickTarget(candidates: { Candidate }, radius: number): string?
	local best: Candidate? = nil
	for _, c in candidates do
		if c.distance <= radius and not c.hand.done and not c.hand.approached then
			if
				best == nil
				or c.distance < best.distance
				or (c.distance == best.distance and c.key < best.key)
			then
				best = c
			end
		end
	end
	return if best then best.key else nil
end

function WalkUp.begin(state: RunState)
	state.pending = true
end

-- She reached the Hand: the bubble opens for that Hand only. Never again this run.
function WalkUp.landed(state: RunState, key: string, now: number, bubbleSeconds: number)
	state.pending = false
	state.approached = true
	state.bubble = { key = key, closesAt = now + bubbleSeconds, answered = false }
end

-- The approach could not happen; another may be tried later.
function WalkUp.cancel(state: RunState, now: number, retrySeconds: number)
	state.pending = false
	state.retryAt = now + retrySeconds
end

function WalkUp.canReply(state: RunState, key: string, now: number, grace: number): boolean
	local bubble = state.bubble
	return bubble ~= nil and bubble.key == key and not bubble.answered and now <= bubble.closesAt + grace
end

-- Takes the Reply; true when it counted.
function WalkUp.reply(state: RunState, key: string, now: number, grace: number): boolean
	if not WalkUp.canReply(state, key, now, grace) then
		return false
	end
	(state.bubble :: Bubble).answered = true
	return true
end

-- What talking to the resident does about the run's walk-up errand, or nil for her usual lines.
function WalkUp.talk(
	status: string,
	hand: HandState,
	carrying: boolean,
	remindedThisRun: boolean
): TalkAction?
	if status == "Offered" then
		return if hand.approached and not hand.done then "Offer" else nil
	elseif status == "Active" then
		if carrying then
			return "Deliver"
		end
		return if remindedThisRun then nil else "Waiting"
	end
	return nil
end

-- Where she stops: `stop` studs short of the Hand along her line to them, in train space. nil if
-- she is already that close, or the stop point or either leg (there, and back to `home`, her spot)
-- comes inside a keep-out.
function WalkUp.approachPoint(
	walk: Npcs.Walk,
	x: number,
	z: number,
	hx: number,
	hz: number,
	stop: number,
	home: { x: number, z: number }
): (number?, number?)
	local dx, dz = hx - x, hz - z
	local dist = math.sqrt(dx * dx + dz * dz)
	if dist <= stop then
		return nil, nil
	end
	local sx, sz = x + dx / dist * (dist - stop), z + dz / dist * (dist - stop)
	for _, k in walk.keepOut do
		if
			ResidentWalk.segmentDistance(x, z, sx, sz, k.x, k.z) < k.r
			or ResidentWalk.segmentDistance(sx, sz, home.x, home.z, k.x, k.z) < k.r
		then
			return nil, nil
		end
	end
	return sx, sz
end

-- Finishing it: a Hand who had not done it moves on and hears the story; anyone else lent a hand.
function WalkUp.credit(hand: HandState): { advance: boolean }
	return { advance = not hand.done }
end

return WalkUp

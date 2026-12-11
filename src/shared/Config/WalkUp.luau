--!strict
--[[
	Walk-up errands: a way for a resident (Config/Npcs) to hand out a story errand without a
	notice or a HUD line. Pure rules in Logic/WalkUp; Services/WalkUpService runs them;
	UI/Dialogue draws the caption.

	  1. The approach. At most once a run, a resident already strolling her car (Npcs `walk`)
	     stops beside one Hand who has not been approached about the errand, and
	     `lines.approach` appears at the bottom of the screen with a Reply action.
	     Ignored, it fades after `Approach.captionSeconds` and she goes back to her stroll; she
	     never follows the Hand and never asks that Hand again (saved in the resident's `seen`).
	  2. After that, the Hand has to walk up and talk to her (the normal Talk prompt) to take it.
	  3. The errand itself is an ordinary entry in Config/NpcQuests (kind Find): its item only
	     turns up while the errand is Active, unfound and within its stops; it pays in story.

	An errand here sits beside the resident's own chain (it never moves her chain's stage):
	finishing it is saved as `done[quest]` in that resident's save entry (Logic/NpcSave), so a
	Hand gets each walk-up errand once.

	Logic/WalkUp.live refuses to switch the feature on while any slot in
	any listed errand, or its NpcQuests text, is empty, whatever `Enabled` says.

	Later (not built): a hall bounty board can list these same errands by calling
	Logic/WalkUp.offerable for a Hand; `source` says how an errand may be handed out.
]]

export type Lines = {
	approach: string, -- shown when she stops beside the Hand
	reply: string, -- said when the Hand taps Reply
	sought: string, -- said when the Hand walks up to her later instead: the same ask, as if remembered
	waiting: string, -- once a run, talking to her while the errand is open and the item not in hand
	thanks: string, -- when the item is handed over, before the errand's `story` is told
	helper: string, -- to a Hand who had already finished it and lent a hand this time
}

export type Errand = {
	id: string,
	npc: string, -- Config/Npcs resident who hands it out (must have a `walk`)
	quest: string, -- Config/NpcQuests entry, kind Find
	source: { [string]: boolean }, -- WalkUp (the approach); Board reserved for the bounty board
	lines: Lines,
}

local WalkUp = {}

WalkUp.Enabled = true

WalkUp.Approach = table.freeze({
	afterSeconds = 45, -- a run's first approach waits this long into the first cruise
	radius = 12, -- studs: only a Hand this close to her (in her car) can be approached
	stopDistance = 4, -- studs short of the Hand she stops, like a person would
	walkSeconds = 4, -- gives up if the Hand keeps walking off (she never chases)
	captionSeconds = 2.5, -- reply is available while the line is visible
	replyGrace = 0.6, -- seconds a Reply sent as it faded still counts (latency)
	retrySeconds = 20, -- after an approach that could not happen (the Hand moved off, a keep-out)
	scanSeconds = 1, -- how often the server looks for a Hand to approach
})

-- The order errands are handed out in: a run carries at most one walk-up errand, the first here
-- that someone aboard still needs.
WalkUp.Order = { "LeftBehindKeepsake" }

WalkUp.List = {
	-- A Hand not aboard at departure is entered in the ledger and not recalled (Config/Premise).
	-- The crew find his keepsake at a stop and bring it back. Mabel keeps the line's names.
	LeftBehindKeepsake = {
		id = "LeftBehindKeepsake",
		npc = "Mabel",
		quest = "LeftBehindKeepsake",
		source = { WalkUp = true },
		lines = {
			approach = "Could I ask you about a watch?",
			reply = "A Hand was left behind. Will you look for his watch?",
			sought = "If you find that Hand's watch, bring it here.",
			waiting = "Black case. Lamp tag on the chain.",
			thanks = "That's his.",
			helper = "Thank you for bringing it back.",
		},
	},
} :: { [string]: Errand }

-- The key in the resident's `seen` set that records a Hand was approached about an errand.
function WalkUp.seenKey(errandId: string): string
	return `walkup:{errandId}`
end

for id, def in WalkUp.List do
	assert(def.id == id, `walk-up errand {id} has mismatched id {def.id}`)
	table.freeze(def.lines)
	table.freeze(def.source)
	table.freeze(def)
end
table.freeze(WalkUp.Order)
table.freeze(WalkUp.List)

return WalkUp

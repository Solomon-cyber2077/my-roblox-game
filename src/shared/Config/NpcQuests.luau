--!strict
--[[
	Crew errands: the quest chains of the train's residents (Config/Npcs).

	A chain is an ordered list; a player's saved `stage` for an NPC is the index of
	the next quest in it, and stage #chain + 1 means the chain is finished.

	Kinds:
	  Find     `item` (Config/Items) is hidden at a docked stop numbered `stops[1]..stops[2]`,
	           beside one of the station's containers. Whoever carries it to the NPC
	           and talks to them completes the errand.
	  Survive  completes when the train leaves the route's last stop; everyone aboard counts.
	  Ahead    each cruise asks for a haul from the stop chosen at the junction (Logic/NpcAhead):
	           `wants[kind]` of that stop's strongest kind, banked from that stop, then handed in
	           by talking to the NPC. `count` hand-ins in one run finish it; a quest with no
	           `count` is a resident's standing errand (Config/Npcs `standing`), never finished.

	Text: an empty string is a line slot the owner has not written yet. A resident whose lines or
	errand text still has an empty slot never starts (Logic/NpcQuest.live), whatever `enabled` says.
	Ahead text may use {station} (the stop ahead), {haul} (`haul[kind]`), {want} and {brought}.

	Errands pay story, not Brass (docs/FINAL-DESIGN.md Design step 8): each stage tells its `story` line to
	the Hand who finishes it. A resident with a `cosmetic` (Config/Npcs) grants it at the chain's last stage;
	none has one today.
]]

export type QuestKind = "Find" | "Survive" | "Ahead"

export type QuestDef = {
	id: string,
	npc: string,
	title: string,
	kind: QuestKind,
	item: string?,
	stops: { number }?, -- Find: first and last stop the item can turn up at
	story: string, -- told to the Hand whose stage this was, when it is done
	brief: string, -- the tracker line while the errand is open
	carried: string?, -- the tracker line once the crew has the item (Ahead: once the want is met)
	wants: { [string]: number }?, -- Ahead: how much of each kind a leg asks for
	count: number?, -- Ahead: hand-ins in one run that finish it; nil for a standing errand
	idle: string?, -- Ahead: the tracker line with no ask open (handed in, or a sealed stop)
	haul: { [string]: string }?, -- Ahead: the word for each kind, for {haul}
}

-- Dutch's errand text is the owner's to write (the owner has a fill-in sheet).
-- Every "" below is an unwritten slot; Dutch stays off until all of them are filled.
local DUTCH_WANTS = table.freeze({ coal = 6, parts = 3, relic = 1 })
local DUTCH_HAUL = table.freeze({ coal = "", parts = "", relic = "" })

local Quests: { [string]: QuestDef } = {
	-- A walk-up errand handed out alongside Mabel's quest chain.
	LeftBehindKeepsake = {
		id = "LeftBehindKeepsake",
		npc = "Mabel",
		title = "The Hand's Watch",
		kind = "Find",
		item = "HandsKeepsake",
		stops = { 2, 5 },
		story = "I'll put it by his name.",
		brief = "Look for the watch at stops 2 through 5.",
		carried = "Bring the watch to Mabel in the saloon.",
	},
	MabelLuggage = {
		id = "MabelLuggage",
		npc = "Mabel",
		title = "Unclaimed Valise",
		kind = "Find",
		item = "UnclaimedValise",
		stops = { 1, 3 },
		story = 'Mabel tags the valise and shelves it with the others. "Somebody comes back for every one. That\'s what I write on the tag."',
		brief = "Find the unclaimed valise at one of the first three stops.",
		carried = "Bring the valise to Mabel in the saloon.",
	},
	MabelNames = {
		id = "MabelNames",
		npc = "Mabel",
		title = "A Name on the List",
		kind = "Find",
		item = "TicketStub",
		stops = { 4, 7 },
		story = 'Mabel copies the name off the stub into her little book. "There. Somebody remembers you now."',
		brief = "Find a punched ticket stub at stops 4 to 7.",
		carried = "Bring the ticket stub to Mabel in the saloon.",
	},
	MabelManifest = {
		id = "MabelManifest",
		npc = "Mabel",
		title = "The Final Manifest",
		kind = "Survive",
		story = 'Mabel signs the manifest as the last stop falls behind. "Every name that went out... and these, here. These came back."',
		brief = "Get Mabel and her final manifest through the last stop on the line.",
	},
	DutchAheadOne = {
		id = "DutchAheadOne",
		npc = "Dutch",
		title = "",
		kind = "Ahead",
		wants = DUTCH_WANTS,
		count = 1,
		story = "",
		brief = "",
		carried = "",
		idle = "",
		haul = DUTCH_HAUL,
	},
	DutchAheadTwo = {
		id = "DutchAheadTwo",
		npc = "Dutch",
		title = "",
		kind = "Ahead",
		wants = DUTCH_WANTS,
		count = 2,
		story = "",
		brief = "",
		carried = "",
		idle = "",
		haul = DUTCH_HAUL,
	},
	DutchAheadThree = {
		id = "DutchAheadThree",
		npc = "Dutch",
		title = "",
		kind = "Ahead",
		wants = DUTCH_WANTS,
		count = 3,
		story = "",
		brief = "",
		carried = "",
		idle = "",
		haul = DUTCH_HAUL,
	},
	-- after the chain: the same ask every cruise, said thanks for with `story`, never finished
	DutchStanding = {
		id = "DutchStanding",
		npc = "Dutch",
		title = "",
		kind = "Ahead",
		wants = DUTCH_WANTS,
		story = "",
		brief = "",
		carried = "",
		idle = "",
		haul = DUTCH_HAUL,
	},
}

for id, def in Quests do
	assert(def.id == id, `quest {id} has mismatched id {def.id}`)
	assert(def.kind ~= "Find" or (def.item and def.stops), `Find quest {id} needs an item and stops`)
	assert(
		def.kind ~= "Ahead" or (def.wants and def.haul and def.idle),
		`Ahead quest {id} needs wants, haul and idle`
	)
	table.freeze(def)
end

return table.freeze(Quests)

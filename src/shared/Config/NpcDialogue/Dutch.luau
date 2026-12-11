--!strict
--[[
	Dutch, who keeps the guard's van stove (Config/Npcs). Every `text` is the owner's to write: an
	empty string is an unwritten slot, and Dutch stays off until none is left (Logic/NpcQuest.live).
	What each slot is for, its length and a style example: the owner's template,
	the owner's fill-in sheet for Dutch.

	Picked by Logic/NpcDialogue like Mabel's lines, plus two per-leg topics:
	  Ahead    said once a leg, the first time a Hand talks to him that cruise: the ask for the stop
	           ahead, by `when.ask` (coal, parts, relic, or sealed for a mystery stop)
	  Handed   said once a leg, right after the crew hands the haul in
	Ahead and Handed text may use {station} (the stop ahead's name), {haul}, {want} and {brought}.
]]

local Lines = {
	{ id = "dutch_greeting", topic = "Greeting", text = "" },
	{ id = "dutch_smalltalk", topic = "SmallTalk", text = "" },
	{ id = "dutch_lore", topic = "Lore", when = { stageMin = 2, seen = "dutch_smalltalk" }, text = "" },
	{ id = "dutch_hint", topic = "StopHint", text = "" },
	{ id = "dutch_danger", topic = "Danger", text = "" },
	{
		id = "dutch_offer_one",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "DutchAheadOne" },
		text = "",
	},
	{
		id = "dutch_offer_two",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "DutchAheadTwo" },
		text = "",
	},
	{
		id = "dutch_offer_three",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "DutchAheadThree" },
		text = "",
	},
	{
		id = "dutch_offer_standing",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "DutchStanding" },
		text = "",
	},
	{ id = "dutch_ahead_coal", topic = "Ahead", when = { ask = "coal" }, text = "" },
	{ id = "dutch_ahead_parts", topic = "Ahead", when = { ask = "parts" }, text = "" },
	{ id = "dutch_ahead_relic", topic = "Ahead", when = { ask = "relic" }, text = "" },
	{ id = "dutch_ahead_sealed", topic = "Ahead", when = { ask = "sealed" }, text = "" },
	{ id = "dutch_handed", topic = "Handed", text = "" },
	{ id = "dutch_active", topic = "QuestActive", when = { status = "Active" }, text = "" },
	{ id = "dutch_done", topic = "QuestDone", when = { status = "Done" }, text = "" },
	{ id = "dutch_failed", topic = "QuestFailed", when = { failed = true }, text = "" },
	{ id = "dutch_low", topic = "LowSupplies", text = "" },
	{ id = "dutch_down", topic = "CrewDown", text = "" },
	{ id = "dutch_closecall", topic = "CloseCall", text = "" },
	{ id = "dutch_terminus", topic = "NearEnd", text = "" },
}

return Lines

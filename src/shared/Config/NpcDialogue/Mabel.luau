--!strict
--[[
	Mabel "Ticket" Orrin, the Depot's clerk (LORE.md section 0): she issues the Relief's tickets and
	counts who comes back. Cheerful and plain-spoken: short lines that say what to do (the game has no
	puzzles; talking to her should feel friendly, not like a job). She never explains the Hollows.
	Fifteen lines, picked by Logic/NpcDialogue. `when` narrows a line:
	  status    the run's errand for her: "Offered" | "Active" | "Done"
	  quest     the run's errand is this quest
	  stage     the player's saved stage must equal this; stageMin at least this
	  seen      the player must already have heard that line (in any run)
	  failed    her last errand ran out on the player (said once, then cleared)

	The ending is undecided: hint, contradict, never explain (HANDOFF.md "Mystery clues").
]]

local Lines = {
	{
		id = "mabel_greeting",
		topic = "Greeting",
		text = "Evening, Hand! Mabel. I punch the tickets. Got a bit of work, if you're about between stops.",
	},
	{
		id = "mabel_smalltalk",
		topic = "SmallTalk",
		text = "Coal, parts, anything worth a penny. Grab it, and be on before the whistle. Well, go on then.",
	},
	{
		id = "mabel_lore",
		topic = "Lore",
		when = { stageMin = 2, seen = "mabel_smalltalk" },
		text = "I punch one for everyone who goes out... I don't get many back to punch again.",
	},
	{
		id = "mabel_hint",
		topic = "StopHint",
		text = "Lost things? Far end of the platform. They always roll to the dark end, don't ask me why.",
	},
	{
		id = "mabel_danger",
		topic = "Danger",
		text = "Last call! On, on, on!",
	},
	{
		id = "mabel_offer_luggage",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "MabelLuggage" },
		text = "Somebody's left a valise. Brown leather. One of the first three stops. Fetch it for me, would you?",
	},
	{
		id = "mabel_offer_names",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "MabelNames" },
		text = "There's a ticket stub out there somewhere. Further down the line. I need it back, love.",
	},
	{
		id = "mabel_offer_manifest",
		topic = "QuestOffer",
		when = { status = "Offered", quest = "MabelManifest" },
		text = "Last one, I promise. My manifest, to the last stop on the line. Don't you dare lose it.",
	},
	{
		id = "mabel_active",
		topic = "QuestActive",
		when = { status = "Active" },
		text = "Nothing yet? Hm. Far end of the platform, I'd look.",
	},
	{
		id = "mabel_done",
		topic = "QuestDone",
		when = { status = "Done" },
		text = "Oh! Oh, you found it. Thank you, love. Really.",
	},
	{
		id = "mabel_failed",
		topic = "QuestFailed",
		when = { failed = true },
		text = "Got away from you last time, didn't it. Try again?",
	},
	{
		id = "mabel_low",
		topic = "LowSupplies",
		text = "Coal's low. Bring me anything. Anything that burns.",
	},
	{
		id = "mabel_down",
		topic = "CrewDown",
		text = "They've got someone! Go, go, pull them off!",
	},
	{
		id = "mabel_closecall",
		topic = "CloseCall",
		text = "Oh, my heart. Don't do that to me again.",
	},
	{
		id = "mabel_terminus",
		topic = "NearEnd",
		text = "Last stop. Stay close now. All of you. We all go back to the Depot together.",
	},
}

return Lines

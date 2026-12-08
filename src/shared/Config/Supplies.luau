--!strict
--[[
	Supplies: one optional item a player packs in the hall for their next run, paid in Brass.
	The hall prompt (LobbyService) only reserves it, for free; the run server charges and hands it
	over once, when the player first takes their place in the crew (CrewService). Not enough Brass,
	or no room in the pack, leaves the player on the normal path with nothing charged. The
	reservation is cleared either way, so every later run starts empty.

	First round: First Aid only. The Spare Flare is the second round, judged on its own.
	Off: no prompt in the hall and nothing granted.
]]

export type Supply = { id: string, name: string, item: string, brass: number, description: string }

local Items: { [string]: Supply } = {
	FirstAid = {
		id = "FirstAid",
		name = "First Aid",
		item = "Tonic",
		brass = 8,
		description = "One Tonic in your pack: restores up to 50 health.",
	},
}

return table.freeze({
	Enabled = false,
	Items = table.freeze(Items),
	-- what the hall prompt packs; one supply for now
	Offered = "FirstAid",
	-- the prompt's place: from the departure board's centre, in the board's frame (studs)
	PromptOffset = table.freeze({ -24, -14, 4 }),
})

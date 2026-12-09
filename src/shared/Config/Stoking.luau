--!strict
--[[
	Firing by hand (Logic/Stoking): during a cruise any crewmate can hold at the firebox on the footplate
	to put a shovelful of coal on the fire. The fire is read by eye and ear, never a HUD: after a shovelful
	it roars up, settles, then burns low and is ready for the next.

	  roaring   (under SettleSeconds) a shovelful now smothers it: dark, smoking, nothing saved, and it is
	            not ready again for SmotherSeconds. While it smokes, more shovelfuls only scrape (one
	            smother per wait, so nobody can keep the crew's fire down)
	  settling  (SettleSeconds..GapSeconds) taken, but saves only HotShare of a full shovelful
	  ready     (GapSeconds on, or the leg's first) taken in full: SavingPerShovel of the leg's coal

	Up to MaxShovels taken a leg (8% of its coal at most); after that the fire still roars, settles and
	smothers, but saves nothing. The firebox is one fire for the whole crew, so a crew of four lands no
	more than a solo player. Optional and quiet: no notices, no prompts outside the
	cruise.

	On (2026-12-08). With it off the fire burns by itself exactly as before.
]]

return table.freeze({
	Enabled = true,

	GapSeconds = 7, -- seconds from a shovelful until the fire is ready again (crew-wide); a 24 s first cruise fits 4
	SettleSeconds = 4, -- before this the fire is still roaring: a shovelful smothers it
	SmotherSeconds = 10, -- a smothered fire smokes this long before it is ready (longer than a burnt-down one)
	HotShare = 0.5, -- a shovelful on a settling fire saves this share of a full one
	SavingPerShovel = 0.02, -- share of the leg's coal cost a full shovelful saves
	MaxShovels = 4, -- taken shovelfuls a leg: 8% of the leg's coal at most (a Firebox Baffles level is 15%)

	Hold = 0.8, -- seconds held at the firebox for one shovelful
	Reach = 7, -- studs from the fire-hole the prompt shows
	DoorHold = 0.4, -- seconds held at the workshop's front door (or the cab's) to go through

	-- the smothered fire's smoke at each graphics setting (Quality first, then made cheaper; never dropped,
	-- since it tells the crew the fire is not ready): the puff out of the fire-hole, and the curl after it
	Smoke = table.freeze({
		Quality = table.freeze({ puff = 24, curl = 6 }),
		Balanced = table.freeze({ puff = 14, curl = 3.5 }),
		Performance = table.freeze({ puff = 6, curl = 1.5 }),
	}),
})

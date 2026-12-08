--!strict
--[[
	Firing by hand (Logic/Stoking): during a cruise any crewmate can hold at the firebox on the footplate
	to put a shovelful of coal on the fire. A shovelful the fire is ready for (the crew's last one has
	burned down: GapSeconds) trims that leg's coal burn by SavingPerShovel of the leg's cost, up to
	MaxShovels a leg. The firebox is one fire for the whole crew: a shovelful too soon, or past the
	leg's limit, just scrapes and does nothing, so a crew of four lands no more than a solo player.
	Optional and quiet: no notices, no prompts outside the cruise.

	Off by default; with it off the fire burns by itself exactly as before.
]]

return table.freeze({
	Enabled = false,

	GapSeconds = 7, -- seconds the fire needs between shovelfuls (crew-wide); a 24 s first cruise fits 4
	SavingPerShovel = 0.02, -- share of the leg's coal cost each taken shovelful saves
	MaxShovels = 4, -- taken shovelfuls a leg: 8% of the leg's coal at most (a Firebox Baffles level is 15%)

	Hold = 0.8, -- seconds held at the firebox for one shovelful
	Reach = 7, -- studs from the fire-hole the prompt shows
})

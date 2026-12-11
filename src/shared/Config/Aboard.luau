--!strict
--[[
	Reading the line ahead by its lamps (owner, 2026-11-26: "more lights means low danger (level 1)
	which would have shown on the card, no lights mean level 3 danger").

	DangerLamps   the route ballot's station ticket and the chalk slates show two lamps:
	              both lit for danger 1 (or less), one for danger 2, none for danger 3.
	              A mystery shows two dark lamps marked '?'.

	Off until the owner switches it on.
]]

return table.freeze({
	DangerLamps = table.freeze({
		Enabled = false,
		Count = 2,
	}),
})

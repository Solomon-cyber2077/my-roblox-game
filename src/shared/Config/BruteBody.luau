--!strict
--[[
	The Brute's body, the Ember Watcher (Config/EmberWatcher): where its root stands and where it holds its prey
	(Config/Grabs). A heavy figure 12 studs tall: its root box is taller than a building door (Config/Buildings
	DoorHeight 9), so it can't walk in; the Reach grab is how it takes someone standing at a door or window.
	Positions are { x, y, z } in the root's frame, in studs.
]]

export type Body = {
	hip: number, -- Humanoid.HipHeight
	root: { number },
	holds: { [string]: { number } }, -- each grab's hold position (Config/Grabs hold.pos)
}

local Body: Body = {
	hip = 5.2,
	root = { 2.8, 4.0, 2.2 },
	holds = {
		-- held up in his left claw, higher than any other Hollow lifts its prey
		Lift = { -1.2, 1.6, -3.4 },
		-- pinned face down under the left claw
		Slam = { -0.9, -6.4, -4.6 },
		-- hauled out through the opening: held up in front of it at a sill's height
		Reach = { 0.3, -2.6, -5.0 },
	},
}

return {
	current = Body,
}

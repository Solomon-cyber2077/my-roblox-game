--!strict
--[[
	The Brute's footfalls (the Ember Watcher): which takes each step plays. Controllers/HollowAnimator plays
	them; the takes are Config/Audio Brute*.

	  footfall  a heavy heel on every plant, over the ground's own crunch (Logic/Footsteps surfaces); the
	            left leg lands harder and lower, with more of the deep thud under it
]]

local Tuning = require(script.Parent.Parent.Config.Tuning)

local S = Tuning.BruteRemake.Sound

export type Step = { heel: string, gain: number, pitch: number, thud: number, ground: string }

local BruteSound = {}

local GROUND: { [string]: { string } } = {
	Gravel = { "BruteGroundGravel1", "BruteGroundGravel2" },
	Snow = { "BruteGroundSnow1", "BruteGroundSnow2" },
	Plank = { "BruteGroundPlank" },
	TrainFloor = { "BruteGroundPlank" },
	Stone = { "BruteGroundStone" },
}
BruteSound.Ground = GROUND

local function pick(list: { string }, count: number): string
	return list[(count - 1) % #list + 1]
end

-- The `count`th footfall, `foot` "L" or "R", on `surface`; `roll` in 0..1 sets the pitch jitter.
function BruteSound.step(foot: string, surface: string, count: number, roll: number): Step
	local side = if foot == "L" then S.Left else S.Right
	return {
		heel = if foot == "L" then "BruteHeelL" else "BruteHeelR",
		gain = side.gain,
		pitch = side.pitch * (1 + (roll * 2 - 1) * S.Jitter),
		thud = side.thud,
		ground = pick(GROUND[surface] or GROUND.Gravel, count),
	}
end

return BruteSound

--!strict
--[[
	The Depot hall's lived-in props as Blender meshes (tools/hallwear/build.py: one mesh and one
	baked texture each), uploaded through Studio's 3D Importer.
	Each mesh stands on its own base, centred: Builders/HallWear lifts it by half its height.
]]

export type Asset = { mesh: number, texture: number }

local HallProps: { [string]: Asset } = {
	churn = { mesh = 98143953191165, texture = 101886164443067 },
	coat = { mesh = 131538888034576, texture = 88789015590756 },
	puddle = { mesh = 112159736508125, texture = 102137652430338 },
	trunk = { mesh = 88542748982516, texture = 130924212827569 },
	hatbox = { mesh = 125277676193961, texture = 107630013267107 },
	barrow = { mesh = 124266200783682, texture = 78966560037717 },
	sack = { mesh = 121432835497606, texture = 105301534801215 },
	-- where the posters and signs hung (owner 11-29)
	spall = { mesh = 75039615259905, texture = 70654239135531 },
	ivy_hang = { mesh = 84197014242850, texture = 87356481134062 },
	ivy_trail = { mesh = 98009048153173, texture = 108578065773980 },
	-- the floor emblem, without the red lamp (Builders/LobbyBuilder)
	emblem = { mesh = 106339332721533, texture = 108836652235097 },
}

return table.freeze(HallProps)

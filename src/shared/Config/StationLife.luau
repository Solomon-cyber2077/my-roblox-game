--!strict
--[[
	The life kit for the remade stops (tools/stationlife/life_kit.py -> LifeKit.fbx; sizes and centres from
	LifeKit.json): crows and the things the wind moves. Builders/StationLife loads the pieces at server start and
	publishes them to ReplicatedStorage.LifeKit; Controllers/StationLifeController clones and moves them on each
	client. Nothing here collides or is queried.

	Not uploaded yet (HUMAN pending: Studio's 3D Importer under the owner's account, one MeshPart per piece; ids
	into meshId). A piece with no id, or one that fails to load, is left out (its sounds go with it).

	size and centre are in the piece's own frame (X, Y up, Z), studs; the centre is measured from the piece's
	anchor (life_kit.py lists each one: a crow's feet on its perch, the neck joint, a shoulder, a wrist, a
	shutter's hinge foot, a bracket's root on the wall, a sign's hanging eyes, a gate's hinge foot, a tarp
	strip's top centre). One colour and one Roblox material each, no texture.
]]

export type Piece = {
	meshId: number?,
	size: { number },
	centre: { number },
	tris: number,
	material: string,
	color: { number },
}

local Pieces: { [string]: Piece } = {
	CrowPerch = {
		meshId = 92575054183269,
		size = { 0.41, 0.791, 0.934 },
		centre = { -0.0, 0.257, 0.256 },
		tris = 910,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowHead = {
		meshId = 126371864183261,
		size = { 0.215, 0.29, 0.568 },
		centre = { 0.0, 0.028, -0.187 },
		tris = 386,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowFly = {
		meshId = 111048173964706,
		size = { 0.412, 0.4, 1.247 },
		centre = { 0.001, -0.053, 0.617 },
		tris = 466,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowArmL = {
		meshId = 110796058554832,
		size = { 0.644, 0.052, 0.485 },
		centre = { -0.318, 0.0, 0.152 },
		tris = 360,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowArmR = {
		meshId = 93093457817407,
		size = { 0.645, 0.049, 0.47 },
		centre = { 0.319, -0.001, 0.144 },
		tris = 360,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowHandL = {
		meshId = 88083562348292,
		size = { 0.791, 0.059, 0.499 },
		centre = { -0.394, -0.016, 0.169 },
		tris = 508,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	CrowHandR = {
		meshId = 117979126501156,
		size = { 0.792, 0.059, 0.497 },
		centre = { 0.394, -0.016, 0.169 },
		tris = 464,
		material = "SmoothPlastic",
		color = { 22, 20, 26 },
	},
	Shutter = {
		meshId = 131300317567600,
		size = { 2.076, 4.984, 0.257 },
		centre = { 0.966, 2.485, -0.035 },
		tris = 164,
		material = "Wood",
		color = { 74, 88, 76 },
	},
	SignArm = {
		meshId = 90021179953872,
		size = { 0.506, 1.243, 3.363 },
		centre = { -0.0, -0.418, 1.63 },
		tris = 396,
		material = "Metal",
		color = { 34, 30, 28 },
	},
	SignBoard = {
		meshId = 108800221673391,
		size = { 0.168, 2.326, 1.705 },
		centre = { -0.0, -1.09, -0.001 },
		tris = 160,
		material = "Wood",
		color = { 64, 38, 34 },
	},
	Gate = {
		meshId = 138053609774392,
		size = { 4.463, 4.227, 0.299 },
		centre = { 2.069, 2.091, -0.067 },
		tris = 796,
		material = "CorrodedMetal",
		color = { 44, 36, 32 },
	},
	TarpA = {
		meshId = 83565905181256,
		size = { 1.45, 3.394, 0.138 },
		centre = { -0.0, -1.697, -0.023 },
		tris = 304,
		material = "Fabric",
		color = { 86, 84, 64 },
	},
	TarpB = {
		meshId = 79324736897353,
		size = { 1.4, 2.579, 0.2 },
		centre = { 0.0, -1.29, -0.057 },
		tris = 304,
		material = "Fabric",
		color = { 86, 84, 64 },
	},
	TarpC = {
		meshId = 76002507540123,
		size = { 1.5, 3.801, 0.199 },
		centre = { 0.0, -1.9, -0.06 },
		tris = 304,
		material = "Fabric",
		color = { 86, 84, 64 },
	},
	TarpBatten = {
		meshId = 83096501176448,
		size = { 4.844, 0.413, 0.246 },
		centre = { -0.002, 0.08, -0.04 },
		tris = 172,
		material = "Fabric",
		color = { 86, 84, 64 },
	},
}

for _, piece in Pieces do
	table.freeze(piece)
end

return table.freeze({
	Pieces = table.freeze(Pieces),
	-- turn every piece 180 degrees about the vertical if Studio's importer shows them turned round
	ImportTurn = false,
	-- where the parts of a crow join, in its own frames (studs, Roblox axes), from life_kit.py
	PerchNeck = { 0, 0.58, -0.15 }, -- CrowPerch's feet to the neck joint
	FlyNeck = { 0, 0.02, -0.03 }, -- CrowFly's origin to the neck joint
	Shoulder = { 0.15, 0.05, 0.12 }, -- CrowFly's origin to the right shoulder (the left is -X)
	Wrist = 0.62, -- a shoulder to its wrist, out along the arm
	-- a sign: its board hangs between the bracket's eyes
	SignEyes = { 0, -0.12, 2.5 },
	-- a tarp over a window: the strips side by side under the batten
	TarpStrips = { "TarpA", "TarpB", "TarpC" },
})

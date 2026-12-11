--!strict
--[[
	The stations' Blender kit (tools/stationkit/build_kit.py -> assets/stationkit/StationKit.fbx,
	sizes and centres from StationKit.json). Each piece is one MeshPart with vertex colours
	(give it a white Color), placed by Builders/StationKit over the primitives it dresses.

	Uploaded 2026-10-13 through Studio's 3D Importer (creator Me). A nil meshId, or one that
	fails to load, leaves that piece's props as primitives.

	size and centre are in the piece's frame (X along, Y up, Z away from the train), studs,
	the centre measured from the piece's foot. `for`: the station prop kinds it dresses;
	`stretch` pieces scale along X to the prop's length; `material` (an Enum.Material name) is the
	mesh's, where it should match the primitives it covers. `hangs` pieces reach below their foot (the
	sinkhole edge: the foot is the yard's top, the torn face goes down over the drop). `look`: the
	piece is coloured by painted maps, a SurfaceAppearance of its name in Server.EdgeLooks
	(src/server/EdgeLooks.model.json); true once those maps are uploaded, and the piece is only used then.
]]

export type Piece = {
	meshId: number?,
	size: { number },
	centre: { number },
	tris: number,
	dresses: { string },
	stretch: boolean?,
	material: string?,
	hangs: boolean?,
	look: boolean?,
}

local Pieces: { [string]: Piece } = {
	GasLamp = {
		meshId = 93198706345781,
		size = { 1.9, 12.2, 1.9 },
		centre = { 0, 6.1, 0 },
		tris = 260,
		dresses = { "YardLamp" },
	},
	HazardRail = {
		meshId = 132614559525758,
		size = { 12, 3.6, 0.44 },
		centre = { 0, 1.8, 0 },
		tris = 180,
		dresses = {}, -- the edge rail went 2026-10-14; the edge stop is unseen
		stretch = true,
	},
	FencePicket = {
		-- rebuilt 2026-10-14 (the first, 99670469182064, was 456 tris and went undressed): the
		-- primitives' own layout and paint, nothing unseen, 122 tris against the 146 their 12.2
		-- blocks a tile average
		meshId = 133613114902851,
		size = { 12, 3.4, 0.59 },
		centre = { 0, 1.7, 0.135 },
		tris = 122,
		dresses = { "FencePicket" },
		stretch = true,
		material = "Wood",
	},
	Crate = {
		meshId = 85895937205144,
		size = { 4.22, 4, 4.22 },
		centre = { 0, 2, 0 },
		tris = 168,
		dresses = {},
	},
	SignBoard = {
		meshId = 122336731586650,
		size = { 8, 5.8, 0.47 },
		centre = { 0, 2.9, 0.115 },
		tris = 48,
		dresses = {},
	},
	WallBrick = {
		meshId = 124480481130526,
		size = { 12.1, 12, 1.33 },
		centre = { 0, 6, -0.135 },
		tris = 120,
		dresses = {},
	},
	RoofSlate = {
		meshId = 83908659612438,
		size = { 12.1, 4.451, 12.33 },
		centre = { 0, 2.175, 0 },
		tris = 132,
		dresses = {},
	},
	-- the sinkhole edge (Tuning.StationLook): one piece of torn ground per edge tile, placed by
	-- StationDressing.EdgeMark, not over a prop. Foot: the rail's line on the yard's top; the piece
	-- reaches 4.5 studs past it to the yard's straight cut and on over the drop. <name>Lite: the same
	-- ground for phones (Performance), without the loose stones, flags and roots, coloured by its
	-- vertex colours; the full pieces are coloured by their painted maps (`look`, 1024 colour, normal
	-- and roughness from tools/stationkit/edge_bake.py) and stand in for the Lite ones on Quality.
	-- Not uploaded yet (HUMAN pending: 3D Importer and the maps, owner account); until then the edge
	-- uses parts.
	EdgeLipA = {
		meshId = 73472859718366,
		size = { 12.6, 12.765, 8.047 },
		centre = { -0.0, -4.304, 3.524 },
		tris = 692,
		dresses = {},
		material = "Slate",
		hangs = true,
		look = false,
	},
	EdgeLipB = {
		meshId = 101312615623294,
		size = { 12.6, 12.387, 7.752 },
		centre = { -0.0, -4.822, 3.219 },
		tris = 646,
		dresses = {},
		material = "Ground",
		hangs = true,
		look = false,
	},
	EdgeLipC = {
		meshId = 88813765267801,
		size = { 12.6, 12.919, 8.239 },
		centre = { -0.0, -4.303, 3.482 },
		tris = 732,
		dresses = {},
		material = "Slate",
		hangs = true,
		look = false,
	},
	EdgeLipALite = {
		meshId = 132416165564391,
		size = { 12.6, 12.431, 5.673 },
		centre = { -0.0, -4.458, 2.757 },
		tris = 150,
		dresses = {},
		material = "Slate",
		hangs = true,
	},
	EdgeLipBLite = {
		meshId = 125958952350262,
		size = { 12.6, 12.229, 6.648 },
		centre = { -0.0, -4.862, 3.121 },
		tris = 150,
		dresses = {},
		material = "Ground",
		hangs = true,
	},
	EdgeLipCLite = {
		meshId = 128607796955173,
		size = { 12.6, 12.801, 6.116 },
		centre = { -0.0, -4.338, 3.044 },
		tris = 164,
		dresses = {},
		material = "Slate",
		hangs = true,
	},
}

-- prop kind -> piece name
local ByProp: { [string]: string } = {}
for name, piece in Pieces do
	for _, kind in piece.dresses do
		ByProp[kind] = name
	end
	table.freeze(piece)
end

return table.freeze({
	Pieces = table.freeze(Pieces),
	ByProp = table.freeze(ByProp),
})

--!strict
--[[
	The saloon's furnishings and wall dressing as Blender meshes (tools/interior/build.py: one mesh and one
	baked 512 texture each), uploaded through Studio's 3D Importer, and two tiling papers for the linings.
	The bench, table and wainscot are baked instead from the train's tiling textures (Config/TrainTextures)
	into four maps each; with `look` true their SurfaceAppearance (Server.InteriorLooks, synced from
	src/server/InteriorLooks.model.json, where the uploaded map ids go) replaces the texture.
	Builders/InteriorDress swaps them in for the part-built versions once a piece's mesh id is here; with
	no id the blocks stay as they are. Under Performance the blocks come back (the meshes are Detail).

	size: the MeshPart's size; center: its box centre from the piece's design origin, in its own axes
	(both from tools/interior/out/report.json). Rebuild with:
	  blender -b --python tools/interior/build.py -- tools/interior/out
]]

export type Piece = {
	mesh: number?,
	texture: number?,
	look: boolean?, -- true once the piece's SurfaceAppearance maps are uploaded (InteriorLooks)
	size: { number },
	center: { number },
}

export type Paper = { image: number?, studs: number }

local pieces: { [string]: Piece } = {
	bench = {
		mesh = 104099945301015,
		texture = nil,
		look = true,
		size = { 3.275, 4.52, 2.687 },
		center = { 0, 2.26, 0.113 },
	}, -- 8786 tris
	wingchair = {
		mesh = 137567459828074,
		texture = nil,
		look = true,
		size = { 2.8, 4.042, 2.566 },
		center = { 0, 2.021, 0.237 },
	}, -- 8242 tris: the guard's wing chair (Builders/TrainInterior's armchair)
	table = {
		mesh = 73379590263525,
		texture = nil,
		look = true,
		size = { 1.86, 2.966, 2.68 },
		center = { 0, 1.483, -0.06 },
	}, -- 936 tris
	lamp = {
		mesh = 136441537345226,
		texture = 137948182114909,
		size = { 1.0, 1.41, 1.0 },
		center = { 0, 0.705, 0 },
	}, -- 1152 tris
	wainscot = {
		mesh = 100559596857140,
		texture = nil,
		look = true,
		size = { 4.0, 3.34, 0.3 },
		center = { 0, 1.67, -0.15 },
	}, -- 824 tris
	cornice = {
		mesh = 110730143638231,
		texture = 97685441977905,
		size = { 4.0, 0.59, 0.45 },
		center = { 0, -0.295, -0.225 },
	}, -- 1018 tris
	map = {
		mesh = 88704412268351,
		texture = 71568035934358,
		size = { 1.279, 0.103, 0.921 },
		center = { 0.088, 0.056, -0.069 },
	}, -- 620 tris
	mugs = {
		mesh = 106634709472608,
		texture = 89378654418960,
		size = { 0.78, 0.411, 0.637 },
		center = { -0.112, 0.206, 0.01 },
	}, -- 888 tris
	coaldust = {
		mesh = 138652387074141,
		texture = 133904225847025,
		size = { 2.32, 0.085, 1.573 },
		center = { 0.173, 0.042, 0.054 },
	}, -- 548 tris
}

local papers: { [string]: Paper } = {
	wallpaper = { image = nil, studs = 2.5 }, -- superseded by TrainTextures' Lincrusta variant: leave unuploaded
	ceiling = { image = nil, studs = 1.5 }, -- superseded by TrainTextures' ceiling variant: leave unuploaded
}

return table.freeze({ pieces = table.freeze(pieces), papers = table.freeze(papers) })

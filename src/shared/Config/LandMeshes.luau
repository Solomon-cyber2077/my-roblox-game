--!strict
--[[
	Blender meshes for the landscape (tools/landscape/build_view.py, Part 9 of the appeal audit):
	conifers, windswept pines, snags, broadleaves, rocks, tall grass and massifs, each reused many
	times. `id` is the mesh's asset id once it is uploaded under the owner's account; a mesh with no id
	leaves the part-built prop in place. `size` is its box in studs as built and `center` where that
	box's middle sits from the mesh's foot (trunk base or ground point), on Roblox's axes. `look` names
	its SurfaceAppearance in Shared.LandLooks (one 512 texture shared by a family), and `tris` is what
	it draws, for the audit.
]]

export type Mesh = { id: number?, look: string, size: { number }, center: { number }, tris: number }

local LandMeshes: { [string]: Mesh } = {
	broad_0 = {
		id = 116563240589695,
		look = "Broadleaf",
		size = { 21.514, 30.652, 21.7 },
		center = { 0.0, 15.309, 0.0 },
		tris = 717,
	},
	broad_1 = {
		id = 113185788432682,
		look = "Broadleaf",
		size = { 20.544, 30.653, 21.7 },
		center = { 0.0, 15.309, 0.0 },
		tris = 717,
	},
	broad_2 = {
		id = 84341746038788,
		look = "Broadleaf",
		size = { 20.371, 30.937, 21.7 },
		center = { 0.0, 15.46, 0.0 },
		tris = 677,
	},
	broad_3 = {
		id = 123105810022205,
		look = "Broadleaf",
		size = { 20.093, 33.589, 16.591 },
		center = { 0.0, 16.77, 0.0 },
		tris = 597,
	},
	broad_lod = {
		id = 120833529617762,
		look = "Broadleaf",
		size = { 20.545, 30.453, 21.157 },
		center = { -0.005, 15.001, -0.003 },
		tris = 129,
	},
	grass_0 = {
		id = 135112480571567,
		look = "Grass",
		size = { 25.518, 4.495, 27.427 },
		center = { 0.268, 2.048, 0.378 },
		tris = 180,
	},
	grass_1 = {
		id = 75516613291667,
		look = "Grass",
		size = { 26.591, 4.588, 26.478 },
		center = { 0.599, 2.094, 0.491 },
		tris = 180,
	},
	grass_perf = {
		id = 96733488601544,
		look = "Grass",
		size = { 25.886, 4.555, 26.099 },
		center = { -0.597, 2.077, -0.834 },
		tris = 90,
	},
	grass_tuft = {
		id = 87442165683881,
		look = "Grass",
		size = { 7.06, 3.908, 5.789 },
		center = { -0.087, 1.754, 0.402 },
		tris = 24,
	},
	log_0 = {
		id = 82119743959195,
		look = "Conifer",
		size = { 26.092, 4.149, 5.664 },
		center = { -0.014, 0.345, 0.367 },
		tris = 78,
	},
	log_1 = {
		id = 97737849688703,
		look = "Conifer",
		size = { 26.075, 5.797, 6.047 },
		center = { 0.0, 0.813, -0.134 },
		tris = 78,
	},
	massif_0 = {
		id = 99059334232633,
		look = "Massif",
		size = { 3.001, 0.922, 2.0 },
		center = { 0.0, 0.435, 0.0 },
		tris = 768,
	},
	massif_1 = {
		id = 97446606567726,
		look = "Massif",
		size = { 3.0, 0.868, 2.0 },
		center = { 0.0, 0.41, 0.0 },
		tris = 767,
	},
	massif_2 = {
		id = 97546087132879,
		look = "Massif",
		size = { 3.0, 0.832, 2.0 },
		center = { 0.0, 0.39, 0.0 },
		tris = 767,
	},
	pine_0 = {
		id = 103825537805038,
		look = "Conifer",
		size = { 23.571, 44.818, 31.878 },
		center = { 7.463, 22.27, 1.129 },
		tris = 300,
	},
	pine_1 = {
		id = 78203125552866,
		look = "Conifer",
		size = { 26.347, 48.899, 27.872 },
		center = { 8.912, 20.888, 1.742 },
		tris = 300,
	},
	pine_2 = {
		id = 76811197862342,
		look = "Conifer",
		size = { 29.696, 44.556, 31.11 },
		center = { 8.08, 22.135, 0.161 },
		tris = 282,
	},
	pine_lod = {
		id = 136309096302785,
		look = "Conifer",
		size = { 27.145, 46.97, 22.704 },
		center = { 5.581, 21.08, 1.497 },
		tris = 64,
	},
	rock_0 = {
		id = 84732537761784,
		look = "Rock",
		size = { 1.653, 1.058, 1.47 },
		center = { 0.044, 0.155, 0.011 },
		tris = 80,
	},
	rock_1 = {
		id = 136602948261805,
		look = "Rock",
		size = { 2.191, 0.924, 1.74 },
		center = { -0.056, 0.068, -0.015 },
		tris = 80,
	},
	rock_2 = {
		id = 89672550907871,
		look = "Rock",
		size = { 2.187, 0.991, 1.914 },
		center = { 0.143, 0.095, 0.136 },
		tris = 80,
	},
	rock_3 = {
		id = 76167967894782,
		look = "Rock",
		size = { 1.669, 1.233, 1.439 },
		center = { 0.021, 0.222, -0.051 },
		tris = 80,
	},
	rock_4 = {
		id = 113076623774681,
		look = "Rock",
		size = { 2.399, 1.094, 1.605 },
		center = { -0.002, 0.115, 0.022 },
		tris = 80,
	},
	rock_5 = {
		id = 72021621270350,
		look = "Rock",
		size = { 2.373, 0.938, 1.433 },
		center = { -0.099, 0.116, -0.011 },
		tris = 80,
	},
	snag_0 = {
		id = 114592864322801,
		look = "Conifer",
		size = { 5.507, 38.029, 5.914 },
		center = { 0.267, 19.0, -1.198 },
		tris = 111,
	},
	snag_1 = {
		id = 115529314281493,
		look = "Conifer",
		size = { 4.9, 38.015, 4.689 },
		center = { -0.118, 19.007, -0.344 },
		tris = 111,
	},
	spruce_0 = {
		id = 83869547633249,
		look = "Conifer",
		size = { 23.558, 62.441, 21.342 },
		center = { 0.142, 31.214, 0.173 },
		tris = 520,
	},
	spruce_1 = {
		id = 93477187354805,
		look = "Conifer",
		size = { 24.305, 62.445, 23.918 },
		center = { 0.647, 31.212, -1.511 },
		tris = 544,
	},
	spruce_2 = {
		id = 92580937109888,
		look = "Conifer",
		size = { 24.649, 62.441, 23.911 },
		center = { 0.015, 31.214, 1.567 },
		tris = 570,
	},
	spruce_3 = {
		id = 135410569000066,
		look = "Conifer",
		size = { 25.192, 62.44, 25.193 },
		center = { -0.454, 31.214, 0.523 },
		tris = 566,
	},
	spruce_lod = {
		id = 127815411692785,
		look = "Conifer",
		size = { 35.189, 60.0, 27.856 },
		center = { -1.291, 30.0, 1.25 },
		tris = 40,
	},
	young_0 = {
		id = 104917492363688,
		look = "Conifer",
		size = { 6.9, 14.573, 5.257 },
		center = { -0.352, 7.282, 0.045 },
		tris = 308,
	},
	young_1 = {
		id = 85580576009152,
		look = "Conifer",
		size = { 5.56, 14.575, 6.366 },
		center = { 0.064, 7.28, 0.207 },
		tris = 310,
	},
}

return table.freeze(LandMeshes)

--!strict
--[[
	Meshes for the remade lanterns (tools/lanterns/build.py, assets/lanterns/), one per LanternForms form,
	uploaded under the owner's account (2026-11-17; the upload models are listed in tools/lanterns/README.md). `size` is the mesh's box in studs and `center` where that box's
	middle sits in the Handle's frame (tools/lanterns/build.py writes both to assets/lanterns/report.json).
	`texture` is the colour map's image id (lantern_<form>_color.png, sRGB), used when the form has no
	SurfaceAppearance in Visual/LanternLooks. A form whose `mesh` is nil keeps its part build
	(Visual/LanternForms), as does any build where the mesh fails to load.
]]

export type Piece = { mesh: number?, texture: number?, size: { number }, center: { number } }

local LanternMeshes: { [string]: Piece } = {
	Hand = {
		mesh = 74042667999832,
		texture = 134836710334623,
		size = { 0.832, 1.5196, 0.78 },
		center = { 0.026, -0.6982, 0 },
	},
	Signal = {
		mesh = 82679873818670,
		texture = 98317120141019,
		size = { 0.8728, 1.314, 0.8384 },
		center = { 0.0264, -0.601, -0.0092 },
	},
	Safety = {
		mesh = 109045902640413,
		texture = 96394500774607,
		size = { 0.56, 1.5286, 0.578 },
		center = { 0, -0.7227, 0.009 },
	},
	Pierced = {
		mesh = 104656249660432,
		texture = 87495602069863,
		size = { 0.752, 1.4568, 0.752 },
		center = { 0, -0.6816, 0 },
	},
	Hooded = {
		mesh = 70625313475668,
		texture = 132068127529853,
		size = { 0.905, 1.6036, 0.905 },
		center = { 0, -0.7602, 0 },
	},
	Globe = {
		mesh = 124045388535246,
		texture = 84148571952207,
		size = { 0.892, 1.3988, 0.7795 },
		center = { 0, -0.6526, 0 },
	},
	-- the two Brass lamps, uploaded under the owner's account 2026-12-08 (colour map only, no SurfaceAppearance)
	TwinTube = {
		mesh = 115436936920339,
		texture = 84920891728962,
		size = { 1.015, 1.232, 0.96 },
		center = { 0.0225, -0.569, 0 },
	},
	Roundhouse = {
		mesh = 122890309341914,
		texture = 110748375113376,
		size = { 0.832, 0.936, 1.4758 },
		center = { 0, -0.4914, -0.0676 },
	},
}

return table.freeze(LanternMeshes)

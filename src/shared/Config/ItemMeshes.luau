--!strict
--[[
	Loot items as Blender meshes (tools/hallwear/build.py --set=haul: one mesh and one baked texture
	each, built in studs at scale 1 inside the part-built model's footprint), uploaded through Studio's
	3D Importer once they pass the look gate. The saloon haul table (client/HaulTable) swaps an item's
	parts for its mesh when it has an entry here; items without one keep their parts (Config/Items).
	Each mesh stands on its own base, centred.
]]

export type Asset = { mesh: number, texture: number }

local ItemMeshes: { [string]: Asset } = {
	-- passed by the owner 2026-11-26, uploaded under the owner's account (Model assets in the comments)
	CoalLump = { mesh = 119420085208368, texture = 83062175930313 }, -- 124108997443014
	CoalSack = { mesh = 89500243393372, texture = 132204555779572 }, -- 129875107100620
	Scrap = { mesh = 104918043903439, texture = 108502010828674 }, -- 87671494302625
	GearCrate = { mesh = 116592715345895, texture = 88555953110149 }, -- 80910177096135
	PocketWatch = { mesh = 122291808594107, texture = 133283791179333 }, -- 108755123616853
	SignalLamp = { mesh = 125022188454147, texture = 101000921550429 }, -- 79139487266783
	TicketPunch = { mesh = 127630406442448, texture = 104865756084223 }, -- 137060221265909
}

return table.freeze(ItemMeshes)

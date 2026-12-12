--!strict
--[[
	The train interior's Blender meshes (Config/InteriorMeshes) standing in for its part-built pieces: the
	saloon's benches, tables and lamps, the wainscot and cornice of the passenger cars, and some clutter.

	A job is a list of blocks and the meshes that replace them. Once every mesh in the job has an id and
	loads, the meshes go in tagged Detail and the blocks are tagged DetailFallback: Quality draws the
	meshes, Performance hides them and draws the blocks again (Controllers/DetailController). The blocks
	keep their collision and their Seat either way. A job with a missing id, a failed load, or no
	AssetService (a headless build) changes nothing. Each mesh loads once and is cloned per placement.

	A placement's cframe is the piece's design origin (tools/interior/build.py) with the piece's front
	along its -Z; `stretch` lengthens a wall piece along its X to fit a span.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local InteriorMeshes = require(ReplicatedStorage.Shared.Config.InteriorMeshes)

local InteriorDress = {}

export type Placement = { key: string, cframe: CFrame, stretch: number?, shadow: boolean? }

local cache: { [string]: MeshPart } = {}
local failed: { [string]: boolean } = {}
local loading: { [string]: boolean } = {}

local function assets(): any?
	local ok, service = pcall(function()
		return game:GetService("AssetService")
	end)
	return if ok then service else nil
end

-- Whether every key has an uploaded mesh.
function InteriorDress.ready(keys: { string }): boolean
	for _, key in keys do
		local piece = InteriorMeshes.pieces[key]
		if piece == nil or piece.mesh == nil then
			return false
		end
	end
	return true
end

local function load(service: any, key: string): MeshPart?
	while loading[key] do
		task.wait()
	end
	if cache[key] or failed[key] then
		return cache[key]
	end
	loading[key] = true
	local piece = InteriorMeshes.pieces[key]
	local ok, made = pcall(function()
		return service:CreateMeshPartAsync(`rbxassetid://{piece.mesh}`)
	end)
	loading[key] = false
	if not ok or made == nil then
		warn(`InteriorDress: {key} mesh did not load: {made}`)
		failed[key] = true
		return nil
	end
	local mesh = made :: MeshPart
	mesh.Name = key
	local looks = script.Parent.Parent:FindFirstChild("InteriorLooks")
	local look = if piece.look and looks then looks:FindFirstChild(key) else nil
	if look then
		look:Clone().Parent = mesh -- colour, normal, roughness and metal from the train's own textures
	elseif piece.texture ~= nil then
		mesh.TextureID = `rbxassetid://{piece.texture}`
	end
	mesh.Color = Color3.new(1, 1, 1)
	mesh.Material = Enum.Material.SmoothPlastic
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	cache[key] = mesh
	return mesh
end

function InteriorDress.dress(parent: Instance, blocks: { BasePart }, list: { Placement })
	local keys = {}
	for _, item in list do
		table.insert(keys, item.key)
	end
	if #list == 0 or not InteriorDress.ready(keys) then
		return
	end
	local service = assets()
	if service == nil then
		return
	end
	task.spawn(function()
		local made: { MeshPart } = {}
		for _, item in list do
			local source = load(service, item.key)
			if source == nil then
				for _, m in made do
					m:Destroy()
				end
				return
			end
			local piece = InteriorMeshes.pieces[item.key]
			local k = item.stretch or 1
			local mesh = source:Clone()
			mesh.Size = Vector3.new(piece.size[1] * k, piece.size[2], piece.size[3])
			mesh.CFrame = item.cframe * CFrame.new(piece.center[1] * k, piece.center[2], piece.center[3])
			mesh.CastShadow = item.shadow ~= false
			mesh:AddTag("Detail")
			table.insert(made, mesh)
		end
		for _, part in blocks do
			part:AddTag("DetailFallback")
		end
		for _, mesh in made do
			mesh.Parent = parent
		end
	end)
end

-- A tiling paper (Config/InteriorMeshes.papers) over one face of a lining part, once its image is uploaded.
-- Tagged Detail: Performance shows the part's own colour and material.
function InteriorDress.paper(part: BasePart, key: string, face: Enum.NormalId)
	local paper = InteriorMeshes.papers[key]
	if paper == nil or paper.image == nil then
		return
	end
	local texture = Instance.new("Texture")
	texture.Name = "Paper"
	texture.Texture = `rbxassetid://{paper.image}`
	texture.Face = face
	texture.StudsPerTileU = paper.studs
	texture.StudsPerTileV = paper.studs
	texture:AddTag("Detail")
	texture.Parent = part
end

return InteriorDress

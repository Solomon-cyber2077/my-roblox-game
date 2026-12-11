--!strict
--[[
	Loads each landscape mesh in Config/LandMeshes once and shares a copy in
	ReplicatedStorage.LandMeshes for the client's landscape (Visual/LandMeshes). A mesh takes its look
	from Shared.LandLooks, one SurfaceAppearance per texture synced by Rojo.
	Meshes wait for their SurfaceAppearance, so the landscape keeps its parts until both assets are ready.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.LandMeshes)
local Visual = require(ReplicatedStorage.Shared.Visual.LandMeshes)

local LandMeshes = {}

local function assets(): any?
	local ok, service = pcall(function()
		return game:GetService("AssetService")
	end)
	return if ok then service else nil
end

-- At boot (WorldService.Start).
function LandMeshes.publish()
	local service = assets()
	if service == nil then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = Visual.FOLDER
	folder.Parent = ReplicatedStorage
	local looks = ReplicatedStorage.Shared:FindFirstChild("LandLooks")
	for key, row in Config do
		local id = row.id
		local look = if looks then looks:FindFirstChild(row.look) else nil
		if id == nil or look == nil or not look:IsA("SurfaceAppearance") then
			continue
		end
		task.spawn(function()
			local ok, made = pcall(function()
				return service:CreateMeshPartAsync(`rbxassetid://{id}`)
			end)
			if not ok or made == nil then
				warn(`LandMeshes: {key} did not load: {made}`)
				return
			end
			local mesh = made :: MeshPart
			look:Clone().Parent = mesh
			mesh.Name = key
			mesh.Anchored = true
			mesh.CanCollide = false
			mesh.CanQuery = false
			mesh.CanTouch = false
			mesh.Parent = folder
		end)
	end
end

return LandMeshes

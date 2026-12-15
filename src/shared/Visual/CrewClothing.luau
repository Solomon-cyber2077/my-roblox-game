--!strict
-- Engine-only construction. Preload yields; Apply commits synchronously.
local Shared = script.Parent.Parent
local Config = require(Shared.Config.CrewClothing)
local Rules = require(Shared.Logic.CrewClothing)
local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")
local Visual = {}
local AvatarRig = require(script.Parent.AvatarRig)
type Snapshot = { originals: Folder, connections: { RBXScriptConnection } }
local snapshots: { [Model]: Snapshot } = {}
local function asset(id: number): string
	return "rbxassetid://" .. tostring(id)
end
function Visual.Preload(recipe: Config.Recipe): boolean
	if not Rules.available(recipe) then
		return false
	end
	if RunService:IsServer() then
		-- PreloadAsync never returns on the server (Studio service pilot, 2026-10-27), which held
		-- CosmeticService.Apply forever. Clients fetch the replicated garments (CrewClothingController).
		return true
	end
	local items: { Instance } = {}
	local expected = {}
	local function expect(id: number)
		expected[tostring(id)] = false
	end
	local shirt = Instance.new("Shirt")
	shirt.ShirtTemplate = asset(recipe.shirt)
	expect(recipe.shirt)
	table.insert(items, shirt)
	local pants = Instance.new("Pants")
	pants.PantsTemplate = asset(recipe.pants)
	expect(recipe.pants)
	table.insert(items, pants)
	for _, spec in recipe.accessories do
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshId = asset(spec.mesh)
		mesh.TextureId = asset(spec.texture)
		mesh.MeshType = Enum.MeshType.FileMesh
		expect(spec.mesh)
		expect(spec.texture)
		table.insert(items, mesh)
	end
	local fetched = true
	local ok = pcall(function()
		ContentProvider:PreloadAsync(items, function(contentId, status)
			local id = string.match(tostring(contentId), "%d+")
			if id ~= nil and expected[id] ~= nil then
				expected[id] = status == Enum.AssetFetchStatus.Success
			end
			if status ~= Enum.AssetFetchStatus.Success then
				fetched = false
			end
		end)
	end)
	for _, item in items do
		item:Destroy()
	end
	for _, loaded in expected do
		if not loaded then
			fetched = false
		end
	end
	return ok and fetched
end
local BUILT_PIECES: { [string]: boolean } =
	{ CrewUniform = true, CrewUniformShirt = true, CrewUniformPants = true }
-- The avatar's own garments and body-wear accessories that would show through or over the uniform.
-- Hair, hats and faces stay; the uniform has no headwear.
local function clashes(child: Instance): boolean
	if BUILT_PIECES[child.Name] then
		return false
	end
	if child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic") then
		return true
	end
	return child:IsA("Accessory")
		and child.AccessoryType ~= Enum.AccessoryType.Hat
		and child.AccessoryType ~= Enum.AccessoryType.Hair
		and child.AccessoryType ~= Enum.AccessoryType.Face
end
local function removeGenerated(character: Model)
	for name in BUILT_PIECES do
		local item = character:FindFirstChild(name)
		if item then
			item:Destroy()
		end
	end
end
function Visual.Restore(character: Model)
	if snapshots[character] == nil then
		return
	end
	removeGenerated(character)
	character:SetAttribute("CrewUniformId", nil)
	local snapshot = snapshots[character]
	for _, connection in snapshot.connections do
		connection:Disconnect()
	end
	for _, original in snapshot.originals:GetChildren() do
		original.Parent = character
	end
	snapshot.originals:Destroy()
	snapshots[character] = nil
end
-- Where a piece's part space sits: from the joint it was modelled around when the rig has that
-- RigAttachment (an R15 crew body), so sleeves meet at the elbow and trousers at the knee whatever
-- the part sizes; else the limb's frame (a mannequin without attachments, an R6 limb name).
local function placement(character: Model, spec: Config.Accessory, target: BasePart): CFrame
	local at = spec.jointAt
	if spec.joint ~= nil and at ~= nil then
		local attachment = target:FindFirstChild(spec.joint)
		if attachment and attachment:IsA("Attachment") then
			return target.CFrame * CFrame.new(attachment.Position - Vector3.new(at[1], at[2], at[3]))
		end
	end
	return AvatarRig.Frame(character, spec.limb) or target.CFrame
end
function Visual.Apply(character: Model, recipe: Config.Recipe): Folder?
	if not Rules.available(recipe) then
		return nil
	end
	local existing = character:FindFirstChild("CrewUniform")
	if existing and existing:IsA("Folder") and character:GetAttribute("CrewUniformId") == recipe.id then
		return existing
	end
	-- Validate and stage everything before touching the avatar. No yields below. Each piece is welded
	-- to its own R15 part (coat to the UpperTorso, sleeves to the upper and lower arms, gloves to the
	-- hands, trousers and skirts to the upper legs, boots to the lower legs and feet), so it bends
	-- with the elbows and knees.
	for _, spec in recipe.accessories do
		local target = AvatarRig.Part(character, spec.limb)
		if target == nil or not target:IsA("BasePart") then
			return nil
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "CrewUniform"
	for _, spec in recipe.accessories do
		local target = AvatarRig.Part(character, spec.limb) :: BasePart
		local part = Instance.new("Part")
		part.Name = spec.name
		part.Size = Vector3.one
		part.Color = Color3.new(1, 1, 1)
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
		part.CFrame = placement(character, spec, target)
			* CFrame.new(spec.offset[1], spec.offset[2], spec.offset[3])
			* CFrame.Angles(0, math.rad(spec.yaw or 0), 0)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = asset(spec.mesh)
		mesh.TextureId = asset(spec.texture)
		mesh.Scale = Vector3.new(spec.size[1], spec.size[2], spec.size[3])
		mesh.Parent = part
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = AvatarRig.Anchor(character, spec.limb, part.Position) or target
		weld.Part1 = part
		weld.Parent = part
		part.Parent = folder
	end
	if snapshots[character] == nil then
		local originals = Instance.new("Folder")
		originals.Name = "OriginalAvatarClothing"
		for _, child in character:GetChildren() do
			if clashes(child) then
				child.Parent = originals
			end
		end
		snapshots[character] = {
			originals = originals,
			connections = {
				character.Destroying:Connect(function()
					originals:Destroy()
					snapshots[character] = nil
				end),
				-- The avatar's own clothes can land after the uniform (a slow appearance load, a
				-- rebuilt rig). Two Shirts on one body show either at random, so a late one is kept
				-- aside with the rest and comes back on Restore.
				character.ChildAdded:Connect(function(child)
					if clashes(child) then
						task.defer(function()
							if child.Parent == character and snapshots[character] ~= nil then
								child.Parent = originals
							end
						end)
					end
				end),
			},
		}
	end
	removeGenerated(character)
	local shirt = Instance.new("Shirt")
	shirt.Name = "CrewUniformShirt"
	shirt.ShirtTemplate = asset(recipe.shirt)
	shirt.Parent = character
	local pants = Instance.new("Pants")
	pants.Name = "CrewUniformPants"
	pants.PantsTemplate = asset(recipe.pants)
	pants.Parent = character
	folder.Parent = character
	character:SetAttribute("CrewUniformId", recipe.id)
	return folder
end
-- Shows each piece's Performance mesh or its full mesh on this client. The parts stay where the
-- server welded them; the lighter mesh is fitted with the SpecialMesh's own scale and offset, so
-- nothing physical moves. Writes only on a change, so a phone does not refetch a mesh every call.
function Visual.SetDetail(character: Model, recipe: Config.Recipe, performance: boolean)
	local folder = character:FindFirstChild("CrewUniform")
	if folder == nil or character:GetAttribute("CrewUniformId") ~= recipe.id then
		return
	end
	for _, spec in recipe.accessories do
		local part = folder:FindFirstChild(spec.name)
		local mesh = if part then part:FindFirstChildOfClass("SpecialMesh") else nil
		if mesh then
			local id, size, offset = Rules.detail(spec, performance)
			local meshId = asset(id)
			if mesh.MeshId ~= meshId then
				mesh.MeshId = meshId
			end
			local scale = Vector3.new(size[1], size[2], size[3])
			local shift = Vector3.new(
				offset[1] - spec.offset[1],
				offset[2] - spec.offset[2],
				offset[3] - spec.offset[3]
			)
			local meshOffset = CFrame.Angles(0, math.rad(spec.yaw or 0), 0):VectorToObjectSpace(shift)
			if mesh.Scale ~= scale then
				mesh.Scale = scale
			end
			if mesh.Offset ~= meshOffset then
				mesh.Offset = meshOffset
			end
		end
	end
end
return Visual

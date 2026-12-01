--!strict
-- Stable block proportions and authored clothing anchors for segmented avatars.
local Rig = {}

local CHAINS: { [string]: { string } } = {
	Torso = { "UpperTorso", "LowerTorso" },
	["Left Arm"] = { "LeftUpperArm", "LeftLowerArm", "LeftHand" },
	["Right Arm"] = { "RightUpperArm", "RightLowerArm", "RightHand" },
	["Left Leg"] = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" },
	["Right Leg"] = { "RightUpperLeg", "RightLowerLeg", "RightFoot" },
}

function Rig.Configure(description: HumanoidDescription)
	for _, property in { "Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
		(description :: any)[property] = 0
	end
	description.HeightScale = 1
	description.WidthScale = 1
	description.DepthScale = 1
	description.HeadScale = 1
	description.BodyTypeScale = 0
	description.ProportionScale = 0
end

--[[
	Puts an uploaded face sheet on a classic head. Head = 0 now builds Roblox's dynamic head, which
	carries its own painted mouth and lays a face decal out differently, so a sheet drawn for the
	classic head landed with its lips on the cheek (owner, 12-01: "Mabel has a splotch on her face").
	The dynamic head stays for the neck and the look-at, unseen; a classic head welded to it wears the face.
]]
function Rig.ClassicFace(rig: Model, faceId: number)
	local head = rig:FindFirstChild("Head")
	if head == nil or not head:IsA("BasePart") then
		return
	end
	for _, child in head:GetChildren() do
		if child:IsA("Decal") or child:IsA("FaceControls") then
			child:Destroy()
		end
	end
	local size = head.Size.Y
	local classic = Instance.new("Part")
	classic.Name = "FaceHead"
	classic.Size = Vector3.new(2, 1, 1)
	classic.Color = head.Color
	classic.Material = head.Material
	classic.CanCollide = false
	classic.CanQuery = false
	classic.CanTouch = false
	classic.Massless = true
	classic.Anchored = false
	classic.CFrame = head.CFrame
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Head
	mesh.Scale = Vector3.new(size, size, size)
	mesh.Parent = classic
	local face = Instance.new("Decal")
	face.Name = "face"
	face.Face = Enum.NormalId.Front
	face.Texture = `rbxassetid://{faceId}`
	face.Parent = classic
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = head
	weld.Part1 = classic
	weld.Parent = classic
	classic.Parent = rig
	head.Transparency = 1
end

function Rig.Part(model: Model, name: string): BasePart?
	local chain = CHAINS[name]
	local part = model:FindFirstChild(if chain then chain[1] else name)
	if part == nil then
		part = model:FindFirstChild(name)
	end
	return if part and part:IsA("BasePart") then part else nil
end

function Rig.Frame(model: Model, name: string): CFrame?
	local part = Rig.Part(model, name)
	if part == nil then
		return nil
	end
	-- Clothing was authored around the centre of a two-stud whole limb.
	-- Keep its top edge aligned to the proximal segment's top edge.
	if CHAINS[name] and part.Name ~= name then
		return part.CFrame * CFrame.new(0, part.Size.Y / 2 - 1, 0)
	end
	return part.CFrame
end

function Rig.Anchor(model: Model, name: string, position: Vector3): BasePart?
	local chain = CHAINS[name]
	if chain == nil then
		return Rig.Part(model, name)
	end
	local best: BasePart? = nil
	local distance = math.huge
	for _, segment in chain do
		local part = model:FindFirstChild(segment)
		if part and part:IsA("BasePart") then
			local d = (part.Position - position).Magnitude
			if d < distance then
				distance = d
				best = part
			end
		end
	end
	return best or Rig.Part(model, name)
end

return Rig

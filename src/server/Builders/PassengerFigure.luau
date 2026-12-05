--!strict
--[[
	One of the Depot's passive people (Config/Passengers): a walking R15 body dressed in the shared
	period kit (Builders/OutfitKit), the same dress the hall's standing residents wear.

	The kit figure is built on R6 proportions (torso 2x2x1 at y = 3, arms at x = +-1.5, legs two
	studs tall), so it is built over the rig at rest and every piece is welded to the limb it
	belongs to: hat, hair and face to the Head, sleeves, hands and what they hold to the arms,
	trousers and boots to leg segments, coat, skirt and tails to the torso. The plain body parts are
	hidden; the kit pieces are massless and never collide, while the rig's own root and torso give
	the person their space. The rig carries Procedural and the ResidentRig tag, so every client
	walks, seats and turns it like the crew (Controllers/CharacterAnimator).

	Once a person's clothing is uploaded (Passengers.Wear, Passengers.wearReady) they wear it as
	Mabel does: shirt and pants sheets on the rig's own limbs and mesh pieces (skirt, bag) welded to
	them. The kit then keeps only what is on the head and what the hands hold; its box coat, sleeves,
	trousers, boots and skirt are left off.

	Returns nil if the R15 body cannot be made (no AssetService in a headless build).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Passengers = require(ReplicatedStorage.Shared.Config.Passengers)
local OutfitKit = require(script.Parent.OutfitKit)
local AvatarRig = require(ReplicatedStorage.Shared.Visual.AvatarRig)

local PassengerFigure = {}

local RIG_TAG = "ResidentRig"
local TAG = "Passenger"

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- The authored whole-limb label a kit piece at `p` (figure space: feet at y = 0, facing -Z, +X the right hand)
-- belongs to.
local function limbFor(p: Vector3, size: Vector3, name: string, skirt: boolean): string
	if p.Y >= 4.2 then -- above the collar (its centre is at 4.05)
		return "Head"
	elseif math.abs(p.X) >= 1.2 and p.Y >= 1.2 then
		return if p.X > 0 then "Right Arm" else "Left Arm"
	elseif
		p.Y < 2
		and math.abs(p.X) <= 1
		and size.X <= 1.16
		and size.Z <= 1.2
		and name ~= "Skirt"
		and (not skirt or p.Y < 0.5) -- under a skirt only the boots step
	then
		return if p.X > 0 then "Right Leg" else "Left Leg"
	end
	return "Torso"
end

local function body(look: any): Model?
	local ok, result = pcall(function()
		local description = Instance.new("HumanoidDescription")
		AvatarRig.Configure(description)
		local skin = rgb(look.skin)
		description.HeadColor = skin
		description.LeftArmColor = skin
		description.RightArmColor = skin
		description.TorsoColor = rgb(look.coat)
		description.LeftLegColor = rgb(look.lower)
		description.RightLegColor = rgb(look.lower)
		local made = Players:CreateHumanoidModelFromDescription(
			description,
			Enum.HumanoidRigType.R15,
			Enum.AssetTypeVerification.Always
		)
		description:Destroy()
		return made
	end)
	if not ok or result == nil then
		warn(`PassengerFigure: R15 body did not build: {result}`)
		return nil
	end
	return result :: Model
end

-- Whether a kit piece stays on a person in sheets: the head's pieces and the props (OutfitKit marks
-- them), unless a wear piece replaces the prop; the box clothing on the body and limbs goes.
local function keepOverSheets(limb: string, prop: boolean, propReplaced: boolean): boolean
	if limb == "Head" then
		return true
	end
	return prop and not propReplaced
end

-- A long skirt hangs from the hips, so on a bench it stood straight down through the seat while the
-- legs went forward (owner, 12-04). Seated, the standing skirt hides (StandingSkirt) and this drape
-- shows (SeatedSkirt): a lap over both thighs and a fall from the knees, each welded to a leg so they
-- follow the sitting pose. Hidden until PassengerService seats the person.
local function seatedDrape(rig: Model, look: any)
	local upper = rig:FindFirstChild("LeftUpperLeg") :: BasePart?
	local lower = rig:FindFirstChild("LeftLowerLeg") :: BasePart?
	local otherUpper = rig:FindFirstChild("RightUpperLeg") :: BasePart?
	if not upper or not lower or not otherUpper then
		return
	end
	-- half the gap between the legs, so the drape is centred between them
	local half = upper.CFrame:PointToObjectSpace(otherUpper.Position).X / 2
	local cloth = rgb(look.lower)
	local function drape(name: string, leg: BasePart, size: Vector3, offset: CFrame)
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Color = cloth
		part.Material = Enum.Material.Fabric
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.CFrame = leg.CFrame * offset
		part.Transparency = 1
		part.Anchored = false
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.CastShadow = false
		part:SetAttribute("SeatedSkirt", true)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = leg
		weld.Part1 = part
		weld.Parent = part
		part.Parent = rig
	end
	local width = math.abs(half) * 2 + upper.Size.X + 0.3
	drape(
		"SkirtLap",
		upper,
		Vector3.new(width, upper.Size.Y + 0.3, upper.Size.Z + 0.4),
		CFrame.new(half, 0.1, 0)
	)
	-- the fall reaches past the shin to the top of the boot
	drape(
		"SkirtFall",
		lower,
		Vector3.new(width + 0.06, lower.Size.Y + 0.1, lower.Size.Z + 0.3),
		CFrame.new(half, -0.05, -0.05)
	)
end

-- Welds each wear piece to its limb; a piece whose mesh does not load is left off.
local function addPieces(rig: Model, wear: Passengers.Wear)
	local ok, service = pcall(game.GetService, game, "AssetService")
	if not ok then
		return
	end
	for _, piece in wear.pieces do
		local limb = AvatarRig.Part(rig, piece.limb)
		local frame = AvatarRig.Frame(rig, piece.limb)
		if not limb or not frame then
			continue
		end
		local function place(id: number, size: { number }, o: { number }): MeshPart?
			local loaded, mesh = pcall(function(): any
				return (service :: AssetService):CreateMeshPartAsync(Content.fromAssetId(id))
			end)
			if not loaded or mesh == nil then
				warn(`PassengerFigure: piece {piece.name} ({id}) did not load: {mesh}`)
				return nil
			end
			local part = mesh :: MeshPart
			part.Name = piece.name
			-- the bustle rides on the skirt's back: seated it would poke through the bench, so it hides too
			if piece.name == "Skirt" or string.find(piece.name, "Bustle", 1, true) then
				part:SetAttribute("StandingSkirt", true)
			end
			part.TextureID = `rbxassetid://{piece.texture}`
			part.Color = Color3.new(1, 1, 1)
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Massless = true
			part.CastShadow = false
			part.Size = Vector3.new(size[1], size[2], size[3])
			part.CFrame = frame * CFrame.new(o[1], o[2], o[3]) * CFrame.Angles(0, math.rad(piece.yaw), 0)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = AvatarRig.Anchor(rig, piece.limb, part.Position) or limb
			weld.Part1 = part
			weld.Parent = part
			part.Parent = rig
			return part
		end
		local part = place(piece.mesh :: number, piece.size, piece.offset)
		if part == nil then
			continue
		end
		if piece.prop then
			part:AddTag("Detail") -- a bag: the Performance setting leaves it off; sheets and skirt stay
		elseif piece.phone and piece.phone.mesh then
			-- the lighter phone mesh in its place under Performance (Controllers/DetailController)
			local phone = place(piece.phone.mesh, piece.phone.size, piece.phone.offset)
			if phone then
				phone.Name = `{piece.name}Phone`
				part:AddTag("Detail")
				phone:AddTag("DetailFallback")
			end
		end
	end
end

function PassengerFigure.build(person: Passengers.Person, cframe: CFrame, parent: Instance): Model?
	local rig = body(person.look)
	if rig == nil then
		return nil
	end
	local root = rig:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	if root == nil or humanoid == nil then
		rig:Destroy()
		return nil
	end
	-- no Animate script (every client plays the body), and the kit draws the face
	for _, d in rig:GetDescendants() do
		local animate = d.Name == "Animate" and (d:IsA("LocalScript") or d:IsA("Script"))
		if animate or d:IsA("Decal") then
			d:Destroy()
		end
	end
	rig.Name = `Passenger_{person.id}`
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.BreakJointsOnDeath = false
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.WalkSpeed = Passengers.Walk.speed

	-- stand the soles on the floor at `cframe`, as Builders/NpcFigure does for the residents
	rig:PivotTo(cframe * CFrame.new(0, humanoid.HipHeight + root.Size.Y / 2 + 2, 0))
	local sole = math.huge
	for _, name in { "LeftFoot", "RightFoot" } do
		local leg = rig:FindFirstChild(name)
		if leg and leg:IsA("BasePart") then
			sole = math.min(sole, cframe:PointToObjectSpace(leg.Position).Y - leg.Size.Y / 2)
		end
	end
	if sole < math.huge then
		rig:PivotTo(rig:GetPivot() + cframe.UpVector * -sole)
	end

	-- the dress, built over the rig at rest and welded piece by piece to its limb
	local holder = Instance.new("Folder")
	local kit = OutfitKit.figure(holder, cframe, person.look, {})
	local dress = Instance.new("Folder")
	dress.Name = "Dress"
	local skirt = person.look.skirt ~= nil
	local wear = if Passengers.wearReady(person.id) then Passengers.Wear[person.id] else nil
	local propReplaced = false
	if wear then
		for _, piece in wear.pieces do
			propReplaced = propReplaced or piece.prop == true
		end
	end
	-- Kit pieces are authored around whole limbs; fit those reference frames to the R15 body.
	local references: { [string]: CFrame } = {
		Head = kit.head.CFrame,
		Torso = cframe * CFrame.new(0, 3, 0),
		["Left Arm"] = cframe * CFrame.new(-1.5, 3, 0),
		["Right Arm"] = cframe * CFrame.new(1.5, 3, 0),
		["Left Leg"] = cframe * CFrame.new(-0.5, 1, 0),
		["Right Leg"] = cframe * CFrame.new(0.5, 1, 0),
	}
	for _, piece in kit.model:GetDescendants() do
		if not piece:IsA("BasePart") then
			continue
		end
		local chosen = piece:GetAttribute("Limb") -- set by the kit for pieces held or hung off-limb
		local label = if type(chosen) == "string"
			then chosen
			else limbFor(cframe:PointToObjectSpace(piece.Position), piece.Size, piece.Name, skirt)
		local frame = AvatarRig.Frame(rig, label)
		local reference = references[label]
		if not frame or not reference then
			continue
		end
		piece.CFrame = frame * reference:Inverse() * piece.CFrame
		local limb = AvatarRig.Anchor(rig, label, piece.Position)
		if not limb then
			continue
		end
		if wear and not keepOverSheets(label, piece:GetAttribute("Prop") == true, propReplaced) then
			continue
		end
		if wear and wear.face and piece:GetAttribute("Face") then
			continue -- the Roblox head and its painted face take the kit face's place
		end
		if wear and wear.head and limb.Name == "Head" then
			continue -- the sculpted hair, whiskers and hat take the kit's head pieces' place
		end
		if skirt and label == "Torso" and cframe:PointToObjectSpace(piece.Position).Y < 1.9 then
			piece:SetAttribute("StandingSkirt", true) -- swapped for the seated drape on a bench
		end
		piece.Anchored = false
		piece.CanCollide = false
		piece.CanQuery = false
		piece.CanTouch = false
		piece.Massless = true
		piece.CastShadow = false
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = limb
		weld.Part1 = piece
		weld.Parent = piece
		piece.Parent = dress
	end
	holder:Destroy()
	dress.Parent = rig
	for _, part in rig:GetChildren() do
		if part:IsA("BasePart") then
			-- the plain limbs; the dress is what shows (in sheets, everything but the kit's head)
			part.Transparency = if wear
					and (part.Name ~= "Head" or wear.face ~= nil)
					and part.Name ~= "HumanoidRootPart"
				then 0
				else 1
		end
	end
	if wear then
		-- the sheets are plain image uploads, so they go on as templates rather than catalogue items
		local shirt = Instance.new("Shirt")
		shirt.ShirtTemplate = `rbxassetid://{wear.shirt}`
		shirt.Parent = rig
		local pants = Instance.new("Pants")
		pants.PantsTemplate = `rbxassetid://{wear.pants}`
		pants.Parent = rig
		addPieces(rig, wear)
		local head = rig:FindFirstChild("Head")
		if wear.face and head then
			AvatarRig.ClassicFace(rig, wear.face)
		end
	end

	if skirt then
		seatedDrape(rig, person.look)
	end
	rig:SetAttribute("Procedural", true)
	rig:SetAttribute("Passenger", person.id)
	rig.Parent = parent
	if root:IsDescendantOf(workspace) then -- a hall resident is built before the hall is parented (and anchored)
		root:SetNetworkOwner(nil)
	end
	CollectionService:AddTag(rig, RIG_TAG)
	CollectionService:AddTag(rig, TAG)
	return rig
end

return PassengerFigure

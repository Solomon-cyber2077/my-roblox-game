--!strict
--[[
	Plays the crew's bodies on every client. Each R15 character the server builds (its
	Procedural attribute set, CrewService) has its joints written every frame from
	Animation/CrewPoses: how fast it moves and which way, whether it is in the air,
	seated, carrying, winded, afraid, or in a Hollow's hands.

	Your own character also looks where your camera looks (the head turns, within a
	neck's reach), lands with a jolt, and tells CameraController where its stride is so
	the view can bob with the steps. Other crew are read from their replicated velocity,
	seat and grab attributes.

	The train's residents built as R15 bodies (Builders/NpcFigure, tag ResidentRig) are played the
	same way, standing: they breathe and shift, and turn their head to you when you come near. The
	hall's passengers (Builders/PassengerFigure) share the tag: they walk, sit and wave (WaveAt).

	A body's joints are Motor6Ds or, where the place upgrades avatar joints, AnimationConstraints of
	the same names; both are driven through Transform, from the joint's own rest frame.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Registry = require(script.Parent.Parent.Registry)
local Net = require(script.Parent.Parent.Net)
local CrewPoses = require(script.Parent.Parent.Animation.CrewPoses)
local R15Pose = require(script.Parent.Parent.Animation.R15Pose)
local Passengers = require(game:GetService("ReplicatedStorage").Shared.Config.Passengers)
local StokingConfig = require(game:GetService("ReplicatedStorage").Shared.Config.Stoking)

type Joint = Motor6D | AnimationConstraint

type Rig = {
	player: Player?, -- nil for a resident
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	motors: { [string]: Joint },
	pose: CrewPoses.Pose,
	phase: number,
	seed: number,
	mine: boolean,
	landing: number,
	lastVertical: number,
	lastYaw: number,
	turn: number,
}

local CharacterAnimator = {}

local JOINTS = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
	"LeftAnkle",
	"RightAnkle",
}
local DREAD_NEAR, DREAD_FAR = 10, 75
local I = CFrame.identity

local rigs: { [Model]: Rig } = {}
local stride = { phase = 0, amount = 0 } -- your own steps, for the camera

local RESIDENT_TAG = "ResidentRig"
local RESIDENT_LOOK = 12 -- studs within which a resident turns its head to you
local WAVE = Passengers.Walk.waveSeconds

-- The joint's rest frame on its first part: a Motor6D's C0, an AnimationConstraint's first attachment.
local function restFrame(joint: Joint): CFrame
	if joint:IsA("Motor6D") then
		return joint.C0
	end
	local attachment = (joint :: AnimationConstraint).Attachment0
	return if attachment then attachment.CFrame else I
end

local function register(player: Player?, character: Model)
	if rigs[character] then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	local torso = character:WaitForChild("UpperTorso", 10)
	if root == nil or humanoid == nil or torso == nil or character:GetAttribute("Procedural") ~= true then
		return
	end
	local motors: { [string]: Joint } = {}
	for _, name in JOINTS do
		local motor = character:FindFirstChild(name, true)
		if motor and (motor:IsA("Motor6D") or motor:IsA("AnimationConstraint")) then
			motors[name] = motor :: Joint
		end
	end
	rigs[character] = {
		player = player,
		model = character,
		root = root,
		humanoid = humanoid,
		motors = motors,
		pose = {},
		phase = 0,
		seed = if player then player.UserId % 997 else #character.Name * 131 % 997,
		mine = player ~= nil and player == Players.LocalPlayer,
		landing = 0,
		lastVertical = 0,
		lastYaw = 0,
		turn = 0,
	}
	character.AncestryChanged:Connect(function()
		if character.Parent == nil then
			rigs[character] = nil
		end
	end)
end

local function watch(player: Player)
	player.CharacterAdded:Connect(function(character)
		task.spawn(register, player, character)
	end)
	if player.Character then
		task.spawn(register, player, player.Character)
	end
end

-- Where your camera looks, as a turn and a nod of the head from your body's facing.
local function look(root: BasePart): (number, number)
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return 0, 0
	end
	local dir = root.CFrame:VectorToObjectSpace(camera.CFrame.LookVector)
	local yaw = math.atan2(-dir.X, -dir.Z)
	-- looking back past the shoulder, the head gives up and faces ahead again
	if math.abs(yaw) > 2.2 then
		yaw = 0
	end
	local pitch = -math.asin(math.clamp(dir.Y, -1, 1))
	return math.clamp(yaw, -1.15, 1.15), math.clamp(pitch * 0.7, -0.55, 0.6)
end

-- A resident's head toward your character when you are close, within a neck's reach.
local function watchYou(root: BasePart): (number, number)
	local character = Players.LocalPlayer.Character
	local head = character and character:FindFirstChild("Head") :: BasePart?
	if head == nil then
		return 0, 0
	end
	local offset = head.Position - (root.Position + Vector3.new(0, 1.5, 0))
	if offset.Magnitude > RESIDENT_LOOK then
		return 0, 0
	end
	local dir = root.CFrame:VectorToObjectSpace(offset.Unit)
	local yaw = math.atan2(-dir.X, -dir.Z)
	if math.abs(yaw) > 1.9 then
		return 0, 0
	end
	local pitch = -math.asin(math.clamp(dir.Y, -1, 1))
	return math.clamp(yaw, -1.0, 1.0), math.clamp(pitch * 0.6, -0.4, 0.4)
end

-- Firing by hand (Config/Stoking.Swing): the footplate's shovel leaves its place by the firebox and is in
-- the fireman's hands for the swing, with a load of coal on the blade from the scoop to the throw. Your own
-- body is held at the fire-hole while you fire. Client side only; every client draws everyone's.
local SWING = StokingConfig.Swing
local held: { [Model]: { shaft: BasePart, blade: BasePart, coal: { BasePart }, home: { BasePart } } } = {}

local function footplate(): (BasePart?, BasePart?, BasePart?)
	local train = Workspace:FindFirstChild("Train")
	if train == nil then
		return nil, nil, nil
	end
	return train:FindFirstChild("Firebox", true) :: BasePart?,
		train:FindFirstChild("ShovelShaft", true) :: BasePart?,
		train:FindFirstChild("ShovelBlade", true) :: BasePart?
end

local function dropShovel(model: Model)
	local h = held[model]
	if h == nil then
		return
	end
	held[model] = nil
	h.shaft:Destroy()
	h.blade:Destroy()
	for _, lump in h.coal do
		lump:Destroy()
	end
	for _, part in h.home do
		if part.Parent then
			part.LocalTransparencyModifier = 0
		end
	end
end

local function swingShovel(rig: Rig, t: number)
	local model = rig.model
	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	if hand == nil or not hand:IsA("BasePart") then
		return
	end
	local h = held[model]
	if h == nil then
		local _, shaft, blade = footplate()
		if shaft == nil or blade == nil then
			return
		end
		local function copy(part: BasePart): BasePart
			local c = part:Clone()
			-- anchored and placed on the hand every frame (loose parts fell away between frames)
			c.Anchored = true
			c.CanCollide = false
			c.CanQuery = false
			c.CanTouch = false
			c.Massless = true
			c.LocalTransparencyModifier = 0
			for _, child in c:GetChildren() do
				child:Destroy()
			end
			c.Parent = model
			return c
		end
		h = { shaft = copy(shaft), blade = copy(blade), coal = {}, home = { shaft, blade } }
		for i = 1, 4 do
			local lump = Instance.new("Part")
			lump.Shape = Enum.PartType.Ball
			lump.Size = Vector3.one * (0.22 + i * 0.03)
			lump.Color = Color3.fromRGB(28, 27, 26)
			lump.Material = Enum.Material.Slate
			lump.Anchored = true
			lump.CanCollide = false
			lump.CanQuery = false
			lump.CanTouch = false
			lump.Massless = true
			lump.CastShadow = false
			lump.Parent = model
			table.insert(h.coal, lump)
		end
		held[model] = h
	end
	-- held in both hands: the shaft runs from the right fist through the left and on to the blade
	local left = model:FindFirstChild("LeftHand") or model:FindFirstChild("Left Arm")
	local grip = (hand :: BasePart).Position
	local along = if left and left:IsA("BasePart") then left.Position - grip else Vector3.zero
	if along.Magnitude < 0.3 then
		along = -(hand :: BasePart).CFrame.UpVector
	end
	-- always out in front of the body and pitched down to the blade, never back through it
	along = along.Unit + rig.root.CFrame.LookVector * 1.1 - Vector3.yAxis * 0.35
	along = along.Unit
	local center = grip + along * 1.3
	h.shaft.CFrame = CFrame.lookAt(center, center + along) * CFrame.Angles(0, math.pi / 2, 0)
	local tip = grip + along * 3.2
	h.blade.CFrame = CFrame.lookAt(tip, tip + along)
	-- taken up from its place once the arms lift, leant back as they come down (at rest the blade would
	-- reach through the boards)
	local inHand = t >= 0.15 and t <= SWING.Seconds - 0.2
	h.shaft.Transparency = if inHand then 0 else 1
	h.blade.Transparency = if inHand then 0 else 1
	for _, part in h.home do
		part.LocalTransparencyModifier = if inHand then 1 else 0
	end
	local loaded = t >= SWING.Scoop and t < SWING.Throw
	for i, lump in h.coal do
		lump.Transparency = if loaded then 0 else 1
		lump.CFrame = h.blade.CFrame * CFrame.new((i - 2.5) * 0.18, 0.12 + (i % 2) * 0.06, (i % 3 - 1) * 0.2)
	end
end

-- Firing in first person (owner 2026-12-16: "the first person should be applied the moment the player
-- enters into the feature and never zooms out during it"): while you stand at the fire-hole (the
-- character's Stoking attribute) the camera is at your eyes, square to the fire, and stays there until
-- you step back. Your own arms (your avatar's arm parts, shirt and skin) hold the shovel in front of you;
-- each throw drives into the heap on your left, swings round and pitches the coal into the bed you
-- picked. Your body is hidden on your screen; everyone else sees it fire (CrewPoses.stoke).
-- Keys: { at, turn left, look down, right fist right, fist down, fist ahead, shaft pitch down } (camera space)
local VIEW_KEYS: { { number } } = {
	{ 0.0, 0, 0.5, 0.4, 0.75, 1.3, 0.3 }, -- at rest: blade low before the fire-hole
	{ 0.25, 0.85, 0.65, 0.35, 0.75, 1.4, 0.2 }, -- round to the heap, looking down
	{ 0.45, 1.12, 0.85, 0.25, 0.65, 1.8, 0.1 }, -- the blade drives in
	{ 0.68, 1.05, 0.55, 0.3, 0.7, 1.55, -0.05 }, -- lifted, loaded
	{ 0.95, 0.25, 0.45, 0.35, 0.8, 1.15, 0.12 }, -- round to the fire, drawn back
	{ 1.12, 0, 0.5, 0.15, 0.8, 1.6, 0.2 }, -- in it goes
	{ 1.4, 0, 0.5, 0.38, 0.78, 1.3, 0.28 },
	{ 1.7, 0, 0.5, 0.4, 0.75, 1.3, 0.3 },
}
local BLEND = 0.25 -- seconds the camera takes to come to your eyes
local BED_TURN = 0.13 -- radians the throw turns toward an outer bed
local FLIGHT = 0.28 -- seconds the coal is in the air from the blade to the bed

local view: {
	on: boolean,
	t: number?,
	root: BasePart?,
	model: Model?,
	parts: { [string]: BasePart }?,
	coal: { BasePart }?,
	arms: Model?,
	hiddenBody: boolean,
	from: CFrame?,
	since: number,
	bed: number,
	launch: { CFrame }?,
} =
	{ on = false, hiddenBody = false, since = 0, bed = 2 }

local function viewKey(t: number): { number }
	local a, b = VIEW_KEYS[1], VIEW_KEYS[#VIEW_KEYS]
	for i = 1, #VIEW_KEYS - 1 do
		if t >= VIEW_KEYS[i][1] and t < VIEW_KEYS[i + 1][1] then
			a, b = VIEW_KEYS[i], VIEW_KEYS[i + 1]
			break
		end
	end
	local span = b[1] - a[1]
	local u = if span > 0 then math.clamp((t - a[1]) / span, 0, 1) else 1
	u = u * u * (3 - 2 * u)
	local out = {}
	for n = 2, #a do
		out[n] = a[n] + (b[n] - a[n]) * u
	end
	return out
end

local function viewPart(name: string, size: Vector3, color: Color3, material: Enum.Material): BasePart
	local part = Instance.new("Part")
	part.Name = name
	if name == "ViewShaft" then
		part.Shape = Enum.PartType.Cylinder
	end
	part.Size = size
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = Workspace.CurrentCamera
	return part
end

-- Your avatar's own arms for the view: its arm parts copied with their rig attachments, beside a copy of
-- its Shirt and BodyColors under a Humanoid, so the shirt and skin are drawn on them as on your body.
-- nil for a body without R15 arms (the gloved blocks stand in).
local ARM_SCALE = 0.5 -- the view's arms at arm's length from the eye: full size they fill the screen
local ARM_PARTS =
	{ "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand" }
local function copyArms(model: Model): Model?
	local arms = Instance.new("Model")
	arms.Name = "ViewArms"
	for _, name in ARM_PARTS do
		local part = model:FindFirstChild(name)
		if part == nil or not part:IsA("BasePart") then
			arms:Destroy()
			return nil
		end
		local was = part.Archivable
		part.Archivable = true
		local copy = part:Clone()
		part.Archivable = was
		for _, child in copy:GetDescendants() do
			if
				not (child:IsA("Attachment") or child:IsA("SurfaceAppearance") or child:IsA("SpecialMesh"))
			then
				child:Destroy()
			elseif child:IsA("Attachment") then
				child.Position *= ARM_SCALE
			elseif child:IsA("SpecialMesh") then
				child.Scale *= ARM_SCALE
			end
		end
		copy.Size *= ARM_SCALE
		copy.Anchored = true
		copy.CanCollide = false
		copy.CanQuery = false
		copy.CanTouch = false
		copy.CastShadow = false
		copy.LocalTransparencyModifier = 0
		copy.Parent = arms
	end
	for _, item: Instance in model:GetChildren() do
		if item:IsA("Shirt") or item:IsA("BodyColors") then
			local child: Instance = item
			local was = child.Archivable
			child.Archivable = true
			child:Clone().Parent = arms
			child.Archivable = was
		end
	end
	local humanoid = Instance.new("Humanoid")
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.EvaluateStateMachine = false
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = arms
	-- in the workspace (only on your screen, made here), where the shirt is drawn on a Humanoid's body
	arms.Parent = Workspace
	return arms
end

local function viewParts(model: Model): { [string]: BasePart }
	if view.parts then
		return view.parts
	end
	local _, shaft, blade = footplate()
	local parts = {
		shaft = viewPart(
			"ViewShaft",
			Vector3.new(3.2, 0.2, 0.2), -- a cylinder along X (viewPart)
			if shaft
				then shaft.Color:Lerp(Color3.fromRGB(176, 128, 82), 0.45)
				else Color3.fromRGB(150, 106, 68),
			Enum.Material.Wood
		),
		blade = viewPart(
			"ViewBlade",
			Vector3.new(0.85, 0.06, 1.0),
			if blade then blade.Color else Color3.fromRGB(90, 90, 92),
			Enum.Material.Metal
		),
	}
	view.arms = copyArms(model)
	if view.arms == nil then
		local skin = Color3.fromRGB(58, 42, 32)
		local cloth = Color3.fromRGB(44, 40, 37)
		parts.rightHand =
			viewPart("ViewRightHand", Vector3.new(0.26, 0.24, 0.28), skin, Enum.Material.Leather)
		parts.leftHand = viewPart("ViewLeftHand", Vector3.new(0.26, 0.24, 0.28), skin, Enum.Material.Leather)
		parts.rightArm = viewPart("ViewRightArm", Vector3.new(0.26, 0.26, 1.6), cloth, Enum.Material.Fabric)
		parts.leftArm = viewPart("ViewLeftArm", Vector3.new(0.26, 0.26, 1.6), cloth, Enum.Material.Fabric)
	end
	local coal = {}
	for i = 1, 5 do
		local lump = viewPart(
			"ViewCoal",
			Vector3.one * (0.16 + (i % 3) * 0.05),
			Color3.fromRGB(28, 27, 26),
			Enum.Material.Slate
		)
		table.insert(coal, lump)
	end
	view.parts, view.coal = parts, coal
	return parts
end

-- Hidden again every frame while you fire: the camera's own script shows the body whenever it thinks the
-- camera is back out of your head.
local function setBodyHidden(model: Model, hide: boolean)
	if not hide and not view.hiddenBody then
		return
	end
	view.hiddenBody = hide
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = if hide then 1 else 0
		end
	end
end

local function clearView()
	if view.parts then
		for _, part in view.parts do
			part:Destroy()
		end
	end
	if view.coal then
		for _, lump in view.coal do
			lump:Destroy()
		end
	end
	if view.arms then
		view.arms:Destroy()
	end
	if view.model then
		setBodyHidden(view.model, false)
	end
	if view.on and Registry.AudioController then
		Registry.AudioController.Focus(false)
	end
	view.parts, view.coal, view.arms, view.launch = nil, nil, nil, nil
	view.on, view.t, view.root, view.model, view.from = false, nil, nil, nil, nil
end

-- An arm block from the hand back to the elbow, off the edge of the screen.
local function arm(part: BasePart, handAt: Vector3, elbow: Vector3)
	local mid = (handAt + elbow) / 2
	part.Size = Vector3.new(part.Size.X, part.Size.Y, (handAt - elbow).Magnitude)
	part.CFrame = CFrame.lookAt(mid, handAt)
end

local function rigPoint(part: BasePart, name: string, fallback: Vector3): Vector3
	local attachment = part:FindFirstChild(name)
	return if attachment and attachment:IsA("Attachment") then attachment.Position else fallback
end

local function orthogonal(v: Vector3, axis: Vector3, fallback: Vector3): Vector3
	local flat = v - axis * v:Dot(axis)
	return if flat.Magnitude > 1e-3 then flat.Unit else fallback
end

-- Lays a limb part from joint `top` down to joint `bottom` (world), its own rig attachments `topName`
-- and `bottomName` on them, its back (+Z) turned toward `back`.
local function lay(
	part: BasePart,
	topName: string,
	bottomName: string,
	top: Vector3,
	bottom: Vector3,
	back: Vector3
)
	local half = part.Size.Y / 2
	local a1 = rigPoint(part, topName, Vector3.new(0, half, 0))
	local a2 = rigPoint(part, bottomName, Vector3.new(0, -half, 0))
	local upLocal = if (a1 - a2).Magnitude > 1e-3 then (a1 - a2).Unit else Vector3.yAxis
	local backLocal = orthogonal(Vector3.zAxis, upLocal, Vector3.xAxis)
	local upWorld = if (top - bottom).Magnitude > 1e-3 then (top - bottom).Unit else Vector3.yAxis
	local backWorld = orthogonal(back, upWorld, Vector3.xAxis)
	local localFrame = CFrame.fromMatrix(Vector3.zero, upLocal:Cross(backLocal), upLocal, backLocal)
	local worldFrame = CFrame.fromMatrix(Vector3.zero, upWorld:Cross(backWorld), upWorld, backWorld)
	local turn = worldFrame * localFrame:Inverse()
	part.CFrame = CFrame.new(top - turn:VectorToWorldSpace(a1)) * turn
end

local function limbLength(part: BasePart, topName: string, bottomName: string): number
	local half = part.Size.Y / 2
	return (rigPoint(part, topName, Vector3.new(0, half, 0)) - rigPoint(
		part,
		bottomName,
		Vector3.new(0, -half, 0)
	)).Magnitude
end

-- One of your arms from its shoulder (camera space) to the hand on the shaft: a two-bone reach with the
-- elbow out and down.
local function reach(arms: Model, side: string, eyeView: CFrame, shoulderAt: Vector3, handAt: Vector3)
	local upper = arms:FindFirstChild(side .. "UpperArm") :: BasePart
	local lower = arms:FindFirstChild(side .. "LowerArm") :: BasePart
	local hand = arms:FindFirstChild(side .. "Hand") :: BasePart
	local shoulderName, elbowName, wristName =
		side .. "ShoulderRigAttachment", side .. "ElbowRigAttachment", side .. "WristRigAttachment"
	local l1 = limbLength(upper, shoulderName, elbowName)
	local l2 = limbLength(lower, elbowName, wristName)
	local l3 = limbLength(hand, wristName, side .. "GripAttachment")
	-- the shoulder sits back from the hand toward `shoulderAt` by the arm's own length, nearly straight, so
	-- the hand is always on the shaft and the arm runs off the screen's edge
	local toward = (eyeView * CFrame.new(shoulderAt)).Position - handAt
	local shoulder = handAt
		+ (if toward.Magnitude > 1e-3 then toward.Unit else -eyeView.LookVector)
			* math.min(toward.Magnitude, (l1 + l2 + l3) * 0.92)
	local toHand = handAt - shoulder
	local wrist = handAt - (if toHand.Magnitude > 1e-3 then toHand.Unit else Vector3.yAxis) * l3
	local span = wrist - shoulder
	local d = math.clamp(span.Magnitude, 0.05, (l1 + l2) * 0.999)
	local dir = if span.Magnitude > 1e-3 then span.Unit else -eyeView.UpVector
	wrist = shoulder + dir * d
	local outward = eyeView.RightVector * (if side == "Right" then 1 else -1)
	local pole = orthogonal(outward * 0.7 - eyeView.UpVector, dir, outward)
	local along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
	local elbow = shoulder + dir * along + pole * math.sqrt(math.max(l1 * l1 - along * along, 0))
	local back = -eyeView.UpVector
	lay(upper, shoulderName, elbowName, shoulder, elbow, back)
	lay(lower, elbowName, wristName, elbow, wrist, back)
	lay(hand, wristName, side .. "GripAttachment", wrist, wrist + (wrist - elbow).Unit * l3, back)
end

-- Where on the grate bed `bed` is (Config/Stoking.Stance), just inside the fire-hole.
local function bedPoint(fire: BasePart, inward: Vector3, bed: number): Vector3
	local stance = StokingConfig.Stance
	local across = (bed - (stance.Beds + 1) / 2) * stance.BedWidth
	return fire.Position + fire.CFrame.LookVector * across + inward * 0.6 - Vector3.new(0, 0.35, 0)
end

local function drawView()
	local root, model = view.root, view.model
	if root == nil or model == nil or root.Parent == nil then
		clearView()
		return
	end
	local fire = footplate()
	local t = view.t
	local camera = Workspace.CurrentCamera
	local k = viewKey(t or 0)
	-- the throw turns a little toward the bed you picked
	if t and t >= SWING.Throw - 0.4 and t <= SWING.Throw + 0.3 then
		local stance = StokingConfig.Stance
		k[2] -= (view.bed - (stance.Beds + 1) / 2) * BED_TURN
	end
	local eye = root.Position + Vector3.new(0, 1.55, 0)
	-- square to the fire-hole itself: the camera's own facing turns the body toward wherever the normal
	-- camera last looked
	local toFire = if fire then (fire.Position - root.Position) * Vector3.new(1, 0, 1) else Vector3.zero
	local facing = if toFire.Magnitude > 0.1 then toFire.Unit else root.CFrame.LookVector
	local yaw = math.atan2(-facing.X, -facing.Z) + k[2]
	local eyeView = CFrame.new(eye) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(-k[3], 0, 0)
	-- in to your eyes smoothly, then held there for as long as you fire
	local blend = math.clamp((os.clock() - view.since) / BLEND, 0, 1)
	if view.from == nil then
		view.from = camera.CFrame
	end
	camera.CFrame = if blend < 1
		then (view.from :: CFrame):Lerp(eyeView, blend * blend * (3 - 2 * blend))
		else eyeView
	setBodyHidden(model, true)

	local parts = viewParts(model)
	-- the shovel in camera space: the right fist low on the right, the shaft running ahead and down
	local grip = eyeView * CFrame.new(k[4], -k[5], -k[6])
	local shaftFrame = grip * CFrame.Angles(-k[7], 0, 0)
	parts.shaft.CFrame = shaftFrame * CFrame.new(0, 0, -1.4) * CFrame.Angles(0, math.pi / 2, 0)
	parts.blade.CFrame = shaftFrame * CFrame.new(0, -0.02, -3.05) * CFrame.Angles(math.rad(-12), 0, 0)
	local rightAt = (shaftFrame * CFrame.new(0.05, 0, 0.05)).Position
	local leftAt = (shaftFrame * CFrame.new(-0.05, 0, -1.75)).Position
	local arms = view.arms
	if arms then
		reach(arms, "Right", eyeView, Vector3.new(0.8, -1.05, 0.55), rightAt)
		reach(arms, "Left", eyeView, Vector3.new(-0.8, -1.05, 0.55), leftAt)
	else
		parts.rightHand.CFrame = CFrame.lookAt(rightAt, leftAt)
		parts.leftHand.CFrame = CFrame.lookAt(leftAt, leftAt + (leftAt - rightAt))
		arm(parts.rightArm, rightAt, (eyeView * CFrame.new(0.9, -1.25, 0.1)).Position)
		arm(parts.leftArm, leftAt, (eyeView * CFrame.new(-0.8, -1.3, 0)).Position)
	end
	-- the coal: on the blade from the scoop to the throw, then through the air onto the bed
	local coal = view.coal :: { BasePart }
	local loaded = t ~= nil and t >= SWING.Scoop and t < SWING.Throw
	local flying = t ~= nil and fire ~= nil and t >= SWING.Throw and t < SWING.Throw + FLIGHT
	if not flying then
		view.launch = nil
	end
	for i, lump in coal do
		local onBlade = parts.blade.CFrame
			* CFrame.new((i - 3) * 0.14, 0.1 + (i % 2) * 0.06, (i % 3 - 1) * 0.22)
		if flying and fire then
			local launch = view.launch or {}
			view.launch = launch
			launch[i] = launch[i] or onBlade
			local inward = orthogonal(fire.Position - root.Position, Vector3.yAxis, -fire.CFrame.RightVector)
			local landing = bedPoint(fire, inward, view.bed)
				+ fire.CFrame.LookVector * ((i - 3) * 0.1)
				+ inward * ((i % 3) * 0.12)
			local u = ((t :: number) - SWING.Throw) / FLIGHT
			local from: Vector3 = launch[i].Position
			local at = from:Lerp(landing, u) + Vector3.new(0, math.sin(u * math.pi) * 0.35, 0)
			lump.Transparency = 0
			lump.CFrame = CFrame.new(at) * CFrame.Angles(u * 4 + i, u * 3, 0)
		else
			lump.Transparency = if loaded then 0 else 1
			lump.CFrame = onBlade
		end
	end
end

-- Seconds into this body's swing at the firebox, or nil when it is not firing.
local function swingTime(model: Model, now: number): number?
	local at = model:GetAttribute("StokeAt")
	if type(at) == "number" and now >= at and now - at < SWING.Seconds then
		return now - at
	end
	return nil
end

local function animate(rig: Rig, dt: number, now: number)
	local humanoid = rig.humanoid
	local root = rig.root
	local model = rig.model
	local velocity = root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local vertical = velocity.Y
	local grounded = if rig.mine
		then humanoid.FloorMaterial ~= Enum.Material.Air
		else math.abs(vertical) < 3.5 or root.Anchored
	-- a hard landing jolts the body
	if grounded and rig.lastVertical < -24 then
		rig.landing = math.clamp(-rig.lastVertical / 60, 0.3, 1)
	end
	rig.landing = math.max(rig.landing - dt * 3.2, 0)
	rig.lastVertical = vertical
	local _, yaw = root.CFrame:ToEulerAnglesYXZ()
	local delta = (yaw - rig.lastYaw + math.pi) % (2 * math.pi) - math.pi
	rig.lastYaw = yaw
	rig.turn += ((if dt > 0 then delta / dt else 0) - rig.turn) * math.min(dt * 8, 1)
	if grounded then
		rig.phase += dt * CrewPoses.cadence(speed)
	end

	local grasp = model:GetAttribute("Grasp") :: string?
	local style = model:GetAttribute("GrabStyle") :: string?
	local target: CrewPoses.Pose
	local rate = 16
	if grasp == "Hang" or grasp == "Haul" or grasp == "Miss" then
		local at = (model:GetAttribute("GraspAt") :: number?) or now
		local t = math.max(now - at, 0)
		target = if grasp == "Hang"
			then CrewPoses.hang(t, now, rig.seed)
			elseif grasp == "Haul" then CrewPoses.haul(t, now, rig.seed)
			else CrewPoses.fallShort(t, now, rig.seed)
		rate = 24
	elseif style and model:GetAttribute("DownedAt") then
		local at = model:GetAttribute("DownedAt") :: number
		local untilAt = (model:GetAttribute("DownedUntil") :: number?) or now
		local missing = model:GetAttribute("MissingArms")
		target = CrewPoses.downed(
			style,
			now - at,
			model:GetAttribute("DownedCrawling") == true,
			(untilAt - now) / math.max(untilAt - at, 0.1),
			if typeof(missing) == "string" then missing else nil,
			now,
			rig.seed
		)
		rate = 24
	elseif style then
		local at = (model:GetAttribute("GrabAt") :: number?) or now
		local struggle = if rig.mine and Registry.GrabController
			then Registry.GrabController.Struggle()
			else 0.55
		target = CrewPoses.grabbed(
			style,
			now - at,
			struggle,
			humanoid.Health / math.max(humanoid.MaxHealth, 1),
			now,
			rig.seed
		)
		rate = 24
	elseif humanoid.Health <= 0 then
		target = CrewPoses.limp(now, rig.seed)
		rate = 6
	elseif swingTime(model, now) then
		local t = swingTime(model, now) :: number
		target = CrewPoses.stoke(t, rig.seed)
		rate = 22
		swingShovel(rig, t)
	elseif rig.mine and model:GetAttribute("Stoking") == true then
		-- standing at the fire between throws: the shovel is drawn in your hands (view), still
		target = CrewPoses.stoke(0, rig.seed)
		rate = 12
	else
		local lookYaw, lookPitch = 0, 0
		local trainCam = Registry.TrainCamController
		if rig.mine and not (trainCam and trainCam.Active()) then
			lookYaw, lookPitch = look(root)
		elseif rig.player == nil then
			lookYaw, lookPitch = watchYou(root)
		end
		local nearest = if Registry.HollowAnimator
			then Registry.HollowAnimator.Nearest(root.Position)
			else math.huge
		local dread = 1 - math.clamp((nearest - DREAD_NEAR) / (DREAD_FAR - DREAD_NEAR), 0, 1)
		local player = rig.player
		local entry = if player
			then Registry.StateController.Get({ "crew", tostring(player.UserId) })
			else nil
		local movement = if rig.mine then Registry.MovementController else nil
		target = CrewPoses.locomote({
			now = now,
			seed = rig.seed,
			speed = speed,
			vertical = vertical,
			grounded = grounded,
			phase = rig.phase,
			sitting = humanoid.Sit,
			load = if entry and entry.load then math.clamp(entry.load / 4, 0, 1) else 0,
			sprinting = if movement then movement.IsSprinting() else speed > 25,
			exhausted = if movement then movement.IsExhausted() else false,
			landing = rig.landing,
			lookYaw = lookYaw,
			lookPitch = lookPitch,
			dread = dread,
			turn = rig.turn,
		})
	end
	if held[model] and swingTime(model, now) == nil then
		dropShovel(model)
	end
	if rig.mine then
		local stancing = model:GetAttribute("Stoking") == true
			and humanoid.Health > 0
			and model:GetAttribute("GrabStyle") == nil
		if stancing then
			if not view.on then
				view.on, view.since, view.from = true, os.clock(), nil
				if Registry.AudioController then
					Registry.AudioController.Focus(true)
				end
			end
			view.t, view.root, view.model = swingTime(model, now), root, model
			local bed = model:GetAttribute("StokeBed")
			if type(bed) == "number" then
				view.bed = bed
			end
			-- walking or jumping steps you back from the fire; until then you stand square to the fire-hole
			if humanoid.MoveDirection.Magnitude > 0.5 or humanoid.Jump then
				Net.Fire("StokeLeave")
				model:SetAttribute("Stoking", nil)
				clearView()
			else
				local fire = footplate()
				if fire then
					-- straight out from the fire-hole's face (the firebox part is a thin plate), on your side of it
					local face = fire.CFrame.RightVector
					local side = (root.Position - fire.Position):Dot(face)
					local back = if side < 0 then -face else face
					local stand = fire.Position + back * SWING.Stand
					stand = Vector3.new(stand.X, root.Position.Y, stand.Z)
					root.CFrame = CFrame.lookAt(stand, Vector3.new(fire.Position.X, stand.Y, fire.Position.Z))
					root.AssemblyLinearVelocity = Vector3.zero
				end
			end
		elseif view.on then
			clearView()
		end
	end
	if rig.player == nil then
		-- one of the hall's passengers greeting you (Services/PassengerService)
		local waveAt = model:GetAttribute("WaveAt") :: number?
		if waveAt and now - waveAt < WAVE then
			target = CrewPoses.wave(target, now - waveAt, WAVE)
		end
	end
	local beforeInjury = target
	if Registry.InjuryController then
		target = Registry.InjuryController.Pose(model, target, now)
	end
	if rig.mine then
		stride.phase = rig.phase
		stride.amount = if grounded
				and not humanoid.Sit
				and style == nil
			then math.clamp(speed / 22, 0, 1.3)
			else 0
	end

	local articulated = humanoid.Health > 0 and style == nil and grasp == nil and target == beforeInjury
	target = R15Pose.convert(
		target,
		rig.phase,
		if grounded then math.clamp(speed / 25, 0, 1) else 0,
		humanoid.Sit,
		articulated
	)
	local alpha = 1 - math.exp(-rate * dt)
	for name, motor in rig.motors do
		if motor.Parent == nil then
			continue
		end
		local side = string.match(name, "^(Left)") or string.match(name, "^(Right)")
		if side then
			local proximal = if string.find(name, "Elbow") or string.find(name, "Wrist")
				then "Shoulder"
				elseif string.find(name, "Knee") or string.find(name, "Ankle") then "Hip"
				else nil
			local anchor = if proximal then rig.motors[side .. proximal] else nil
			if proximal and (anchor == nil or anchor.Parent == nil) then
				continue
			end
		end
		local value = (rig.pose[name] or I):Lerp(R15Pose.inJoint(target[name] or I, restFrame(motor)), alpha)
		rig.pose[name] = value
		if motor:IsA("Motor6D") then
			motor.Transform = value
		else
			(motor :: AnimationConstraint).Transform = value
		end
	end
end

-- True while the firebox view hides your own body (setBodyHidden).
function CharacterAnimator.BodyHidden(): boolean
	return view.hiddenBody
end

function CharacterAnimator.Init() end

function CharacterAnimator.Start()
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	CollectionService:GetInstanceAddedSignal(RESIDENT_TAG):Connect(function(model)
		if model:IsA("Model") then
			task.spawn(register, nil, model)
		end
	end)
	for _, model in CollectionService:GetTagged(RESIDENT_TAG) do
		if model:IsA("Model") then
			task.spawn(register, nil, model)
		end
	end
	-- your first-person swing at the firebox, drawn after every other camera (CharacterAnimator view)
	RunService:BindToRenderStep("StokeView", Enum.RenderPriority.Last.Value + 1, function()
		if view.on then
			drawView()
		end
	end)
	-- throwing from the stance: click or tap where in the fire-hole the coal goes (the dull bed burns thin),
	-- or 1/2/3 and the gamepad's d-pad left/up/right for the beds left to right
	local function throwAt(bed: number)
		local root = view.root
		local model = view.model
		if not view.on or root == nil or model == nil or swingTime(model, Workspace:GetServerTimeNow()) then
			return
		end
		Net.Fire("StokeThrow", math.clamp(bed, 1, StokingConfig.Stance.Beds))
	end
	local function bedUnder(screen: Vector2): number?
		local fire = footplate()
		local camera = Workspace.CurrentCamera
		if fire == nil or camera == nil then
			return nil
		end
		local ray = camera:ViewportPointToRay(screen.X, screen.Y)
		local normal = fire.CFrame.RightVector
		local facing = ray.Direction:Dot(normal)
		if math.abs(facing) < 1e-3 then
			return nil
		end
		local hit = ray.Origin + ray.Direction * ((fire.Position - ray.Origin):Dot(normal) / facing)
		local offset = hit - fire.Position
		local stance = StokingConfig.Stance
		local across = offset:Dot(fire.CFrame.LookVector)
		local half = stance.Beds * stance.BedWidth / 2
		if math.abs(across) > half + 0.5 or math.abs(offset.Y) > 1.6 then
			return nil
		end
		return math.clamp(math.floor((across + half) / stance.BedWidth) + 1, 1, stance.Beds)
	end
	local DIGITS = { [Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3 }
	local PAD = { [Enum.KeyCode.DPadLeft] = 1, [Enum.KeyCode.DPadUp] = 2, [Enum.KeyCode.DPadRight] = 3 }
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not view.on or processed then
			return
		end
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			local bed = bedUnder(Vector2.new(input.Position.X, input.Position.Y))
			if bed then
				throwAt(bed)
			end
		elseif DIGITS[input.KeyCode] or PAD[input.KeyCode] then
			throwAt(DIGITS[input.KeyCode] or PAD[input.KeyCode])
		end
	end)
	-- after the engine's own animation step, so these transforms are the ones drawn
	RunService.PreSimulation:Connect(function(dt: number)
		local now = Workspace:GetServerTimeNow()
		local phone = Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
		for _, rig in rigs do
			-- a hall passenger hidden by the Performance setting (PassengerController) is not animated
			local hidden = phone and rig.player == nil and rig.model:GetAttribute("PerformanceKeep") == false
			if rig.model.Parent and not hidden then
				animate(rig, dt, now)
			end
		end
	end)
end

-- Your own stride: its phase (radians) and how hard you are moving (0 still .. 1.3 sprinting).
function CharacterAnimator.Stride(): (number, number)
	return stride.phase, stride.amount
end

return CharacterAnimator

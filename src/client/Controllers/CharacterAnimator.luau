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
local Workspace = game:GetService("Workspace")

local Registry = require(script.Parent.Parent.Registry)
local CrewPoses = require(script.Parent.Parent.Animation.CrewPoses)
local R15Pose = require(script.Parent.Parent.Animation.R15Pose)
local Passengers = require(game:GetService("ReplicatedStorage").Shared.Config.Passengers)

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

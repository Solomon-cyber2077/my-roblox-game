--!strict
--[[
	The moving world. A station is one welded assembly riding a PrismaticConstraint
	along the track. It is driven only while arriving or departing, and anchored
	while docked, so clients get smooth interpolated physics in motion and a
	perfectly still platform during the stop.

	Velocity command each Heartbeat:  v = v_profile(t) + Kp * (x_profile(t) - x_actual)
	with the profiles from Logic/Motion.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local HazardSchedule = require(Shared.Logic.HazardSchedule)
local LayoutGen = require(Shared.Logic.LayoutGen)
local Tutorial = require(Shared.Logic.Tutorial)
local TutorialConfig = require(Shared.Config.Tutorial)
local Motion = require(Shared.Logic.Motion)
local Signal = require(Shared.Util.Signal)
local Types = require(Shared.Types)

local StationBuilder = require(script.Parent.Parent.Builders.StationBuilder)
local StationKit = require(script.Parent.Parent.Builders.StationKit)
local VillageDress = require(script.Parent.Parent.Builders.VillageDress)

type Mode = "Arriving" | "Docked" | "Departing"

type Active = {
	built: StationBuilder.Built,
	plan: LayoutGen.Plan,
	info: Types.StationInfo,
	prismatic: PrismaticConstraint,
	rig: Folder,
	mode: Mode,
	modeStartedAt: number,
	accel: number,
	collapsed: { [number]: boolean },
	connection: RBXScriptConnection?,
}

local StationService = {
	Spawned = Signal.new() :: Signal.Signal<StationBuilder.Built, LayoutGen.Plan>,
	SlabCollapsed = Signal.new() :: Signal.Signal<number>,
	Cleared = Signal.new() :: Signal.Signal<>,
}

local DOCKED = CFrame.new(0, Tuning.World.FloorY, Tuning.World.PlatformEdgeZ)
local ROOT_OFFSET = CFrame.new(0, -2, 6) -- where StationBuilder puts Root, in station space
local DOCKED_ROOT = DOCKED * ROOT_OFFSET
local GAIN = 4
local DOCK_SLACK = 0.02 -- studs a docked station may sit off its spot before the motor nudges it back

local active: Active? = nil

--[[
	The next stop, built during the ride before it. It waits under the world (above
	FallenPartsDestroyHeight, -500) in a folder of its own, so the build and the
	stream to phones land while the train is cruising and the scenery and station
	scripts (which look for a Station_ model straight under Workspace) ignore it.
	Spawn moves it into Workspace: a parent and pivot change, not a fresh copy.
]]
type Prepared = { key: number, built: StationBuilder.Built?, done: boolean }
local STAGED = CFrame.new(0, -300, 0)
local PREPARE_WAIT = 5 -- seconds Spawn waits for a build still running
local prepared: Prepared? = nil
local staging: Folder? = nil

local function now(): number
	return Workspace:GetServerTimeNow()
end

--[[
	Anchoring keeps whatever velocity the assembly had when it was moving, and an
	anchored part with a velocity is a conveyor belt: everyone standing on the
	platform would slide along with it for the whole stop (badly so when a dev skip
	docks the station mid-brake). Stop the motor, anchor, then zero the motion.
]]
-- Docks the station at `cframe` and holds it there on the rail motor. It is not anchored: anchoring a
-- whole stop (4,000+ welded parts) makes every client rebuild the assembly in one frame, which froze
-- phones as each stop opened (Studio, Dec 8: 160-630 ms on a desktop per re-anchor, none on release).
local function anchorAt(station: Active, cframe: CFrame)
	local root = station.built.root
	station.prismatic.ActuatorType = Enum.ActuatorType.Motor
	station.prismatic.Velocity = 0
	root.CFrame = cframe
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

local function release(station: Active)
	local root = station.built.root
	station.prismatic.ActuatorType = Enum.ActuatorType.Motor
	station.prismatic.Velocity = 0
	root.Anchored = false
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
end

local function step()
	local station = active
	if station == nil then
		return
	end
	local t = now() - station.modeStartedAt
	local current = station.prismatic.CurrentPosition
	if station.mode == "Arriving" then
		if t >= Tuning.Run.ArrivalSeconds then
			anchorAt(station, DOCKED_ROOT)
			station.mode = "Docked"
		else
			local target = Motion.arrivalOffset(t)
			station.prismatic.Velocity = Motion.arrivalVelocity(t) + GAIN * (target - current)
		end
	elseif station.mode == "Docked" then
		-- hold at the docked spot (offset 0); a still station is left at rest so it can sleep
		station.prismatic.Velocity = if math.abs(current) > DOCK_SLACK then -GAIN * current else 0
	elseif station.mode == "Departing" then
		local target = Motion.departureOffset(t, station.accel)
		station.prismatic.Velocity = Motion.departureVelocity(t, station.accel) + GAIN * (target - current)
	end
end

function StationService.Init() end

function StationService.Start()
	task.spawn(StationKit.Preload) -- the Blender kit's meshes, for the stops to come
	task.spawn(VillageDress.Preload) -- the station remake's kit (Tuning.StationRemake; off: loads nothing)
	RunService.Heartbeat:Connect(step)
end

local function stagingFolder(): Folder
	local folder = staging
	if folder == nil or folder.Parent == nil then
		local made = Instance.new("Folder")
		made.Name = "StationStaging"
		made.Parent = Workspace
		staging = made
		return made
	end
	return folder
end

-- Drops the stop built ahead, if any.
function StationService.DiscardPrepared()
	local entry = prepared
	prepared = nil
	if entry and entry.built then
		entry.built.model:Destroy()
	end
end

-- Builds the next stop out of sight while the train cruises. `key` (the stop's layout seed)
-- is what Spawn must pass to use it.
function StationService.Prepare(plan: LayoutGen.Plan, stationName: string, key: number)
	StationService.DiscardPrepared()
	local entry: Prepared = { key = key, built = nil, done = false }
	prepared = entry
	task.spawn(function()
		-- the last stop slides away first, so a phone never holds two towns
		while active ~= nil and prepared == entry do
			task.wait(0.5)
		end
		if prepared ~= entry then
			entry.done = true
			return
		end
		local ok, result = pcall(StationBuilder.build, plan, DOCKED, stationName)
		entry.done = true
		if not ok then
			warn("[StationService] building the next stop ahead failed:", result)
			if prepared == entry then
				prepared = nil
			end
			return
		end
		local built = result :: StationBuilder.Built
		if prepared ~= entry then
			built.model:Destroy()
			return
		end
		built.root.Anchored = true
		built.model:PivotTo(STAGED * built.model:GetPivot())
		built.model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		built.model.Parent = stagingFolder()
		entry.built = built
	end)
end

-- The stop built ahead for `key`, at its docked pivot frame (and how far it is from it), or nil.
local function takePrepared(key: number?): (StationBuilder.Built?, CFrame?)
	local entry = prepared
	if entry == nil or key == nil or entry.key ~= key then
		StationService.DiscardPrepared()
		return nil, nil
	end
	local deadline = os.clock() + PREPARE_WAIT
	while not entry.done and os.clock() < deadline and prepared == entry do
		task.wait()
	end
	local built = entry.built
	if prepared == entry then
		prepared = nil
	end
	if built == nil or built.model.Parent == nil then
		if built then
			built.model:Destroy()
		end
		return nil, nil
	end
	return built, STAGED:Inverse() * built.model:GetPivot()
end

-- Builds the station ahead of the train (or takes the one built during the ride, when `key`
-- matches it) and starts braking it into the platform.
function StationService.Spawn(plan: LayoutGen.Plan, info: Types.StationInfo, key: number?)
	StationService.Clear()
	local built, home = takePrepared(key)
	if built == nil then
		built = StationBuilder.build(plan, DOCKED, info.name)
	end
	assert(built, "station build")
	-- the tutorial's first stop: the yard's lamp pools keep Hollows out too (HollowService)
	local light = TutorialConfig.SafeLight
	if Tutorial.def(info.hazards.tutorial) and (info.hazards.stop or 1) == light.YardLampsAtStop then
		for _, piece in built.model:GetChildren() do
			if piece.Name == "YardLamp" then
				for _, part in piece:GetDescendants() do
					-- the lamp's glass, which carries its light (not the Neon layers of its flame)
					if part:IsA("BasePart") and part.Name == "YardLamp" then
						part:SetAttribute("Radius", light.LampRadius)
						part:AddTag(light.Tag)
					end
				end
			end
		end
	end
	local offset = Motion.arrivalDistance()
	built.model:PivotTo(CFrame.new(offset, 0, 0) * (home or built.model:GetPivot()))

	local rig = Instance.new("Folder")
	rig.Name = "StationRig"
	local anchor = Instance.new("Part")
	anchor.Name = "RailAnchor"
	anchor.Size = Vector3.one
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Anchored = true
	anchor.CFrame = DOCKED_ROOT
	anchor.Parent = rig
	local a0 = Instance.new("Attachment")
	a0.Parent = anchor
	local a1 = Instance.new("Attachment")
	a1.Parent = built.root

	local prismatic = Instance.new("PrismaticConstraint")
	prismatic.Attachment0 = a0
	prismatic.Attachment1 = a1
	prismatic.ActuatorType = Enum.ActuatorType.Motor
	prismatic.MotorMaxForce = math.huge
	prismatic.MotorMaxAcceleration = math.huge
	prismatic.Velocity = 0
	prismatic.LimitsEnabled = false
	prismatic.Visible = false
	prismatic.Parent = built.root

	rig.Parent = Workspace
	built.model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	built.model.Parent = Workspace

	local station: Active = {
		built = built,
		plan = plan,
		info = info,
		prismatic = prismatic,
		rig = rig,
		mode = "Arriving",
		modeStartedAt = now(),
		accel = 0,
		collapsed = {},
		connection = nil,
	}
	active = station
	release(station)
	StationService.Spawned:Fire(built, plan)
end

function StationService.Dock()
	local station = active
	if station and station.mode ~= "Docked" then
		anchorAt(station, DOCKED_ROOT)
		station.mode = "Docked"
	end
end

function StationService.BeginDeparture(accel: number)
	local station = active
	if station == nil then
		return
	end
	station.accel = accel
	station.mode = "Departing"
	station.modeStartedAt = now()
	release(station)
end

-- Lets the departing station slide on, then removes it.
function StationService.ReleaseAfter(seconds: number)
	local station = active
	task.delay(seconds, function()
		if active == station then
			StationService.Clear()
		end
	end)
end

function StationService.Clear()
	local station = active
	if station == nil then
		return
	end
	active = nil
	station.built.model:Destroy()
	station.rig:Destroy()
	StationService.Cleared:Fire()
end

function StationService.IsActive(): boolean
	return active ~= nil
end

function StationService.Built(): StationBuilder.Built?
	return if active then active.built else nil
end

function StationService.Plan(): LayoutGen.Plan?
	return if active then active.plan else nil
end

function StationService.Info(): Types.StationInfo?
	return if active then active.info else nil
end

function StationService.SetInfo(info: Types.StationInfo)
	if active then
		active.info = info
	end
end

-- The station's own frame (x along the track, z away from the train), wherever it is now.
function StationService.Frame(): CFrame
	if active then
		return active.built.root.CFrame * ROOT_OFFSET:Inverse()
	end
	return DOCKED
end

function StationService.ToLocal(position: Vector3): Vector3
	return StationService.Frame():PointToObjectSpace(position)
end

function StationService.ToWorld(x: number, y: number, z: number): Vector3
	return StationService.Frame() * Vector3.new(x, y, z)
end

-- The ground's height at a station-local point (a remade stop's levels, banks and stairs; 0 when flat):
-- add it to a height meant above the ground before ToWorld.
function StationService.Ground(x: number, z: number): number
	return if active then LayoutGen.groundAt(active.plan, x, z) else 0
end

function StationService.IsCollapsed(slabId: number): boolean
	return active ~= nil and active.collapsed[slabId] == true
end

function StationService.TelegraphSlab(slabId: number, at: number)
	local station = active
	if station == nil then
		return
	end
	local part = station.built.slabParts[slabId]
	if part then
		part:SetAttribute("CollapseAt", at)
	end
end

function StationService.CollapseSlab(slabId: number)
	local station = active
	if station == nil or station.collapsed[slabId] then
		return
	end
	local part: BasePart? = station.built.slabParts[slabId]
	if part == nil then
		return
	end
	station.collapsed[slabId] = true
	part:SetAttribute("Collapsed", true)
	for _, child in part:GetChildren() do
		if child:IsA("WeldConstraint") then
			if child.Part0 == station.built.root then
				child:Destroy()
			end
		end
	end
	local slabModel = part.Parent
	if slabModel then
		for _, descendant in slabModel:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.CollisionGroup = "Debris"
			end
		end
	end
	pcall(function()
		part:SetNetworkOwner(nil)
	end)
	part.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * 0.6
	StationService.SlabCollapsed:Fire(slabId)
	task.delay(7, function()
		if slabModel and slabModel.Parent then
			slabModel:Destroy()
		end
	end)
end

-- Where a rescued or late-joining crew member appears: standing ground at 60-80%
-- of the depth that is still clear of fog at this moment.
function StationService.StragglerSpawn(): CFrame
	local station = active
	if station == nil then
		return CFrame.new(0, 3, Tuning.World.PlatformEdgeZ + 10)
	end
	local plan = station.plan
	local safe = Tuning.World.SafeStrip
	local t = now() - station.info.startedAt
	local fog = HazardSchedule.fogFront(station.info.hazards, { depth = plan.depth, safe = safe }, t)
	local clear = math.min(fog, plan.depth) - safe
	local lo = safe + clear * Tuning.Crew.StragglerDepthMin
	local hi = safe + clear * Tuning.Crew.StragglerDepthMax
	local candidates: { LayoutGen.Slab } = {}
	for _, slab in plan.slabs do
		if slab.kind == "Floor" and not station.collapsed[slab.id] and slab.z >= lo and slab.z <= hi then
			table.insert(candidates, slab)
		end
	end
	if #candidates == 0 then
		local x = (math.random() - 0.5) * (plan.length - 24)
		return CFrame.new(StationService.ToWorld(x, 3, safe - 6))
	end
	local slab = candidates[math.random(1, #candidates)]
	local position = StationService.ToWorld(slab.x, 3 + LayoutGen.groundAt(plan, slab.x, slab.z), slab.z)
	return CFrame.lookAt(position, Vector3.new(position.X, position.Y, 0))
end

return StationService

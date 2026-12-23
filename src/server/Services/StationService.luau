--!strict
--[[
	The moving world. A station is one welded assembly riding a PrismaticConstraint
	along the track. It brakes by remaining distance
	and holds at the dock on the motor without re-anchoring the assembly.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local StationTrimBuilder = require(script.Parent.Parent.Builders.StationTrimBuilder)
local StationLook = require(script.Parent.Parent.Builders.StationLook)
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
local StationLife = require(script.Parent.Parent.Builders.StationLife)

type Mode = "Arriving" | "Docked" | "Departing"

type Active = {
	built: StationBuilder.Built,
	plan: LayoutGen.Plan,
	info: Types.StationInfo,
	prismatic: PrismaticConstraint,
	rig: Folder,
	home: CFrame, -- the model's pivot when docked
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
local TRICKLE_BUDGET = 240
local TRICKLE_GAP = 0.04
local DOCK_SLACK = 0.02
local CATCH_UP = 30 -- departure only
local ARRIVE_CLOSE = 0.15
local spawnVersion = 0

local function timeSlice(): () -> ()
	local start = os.clock()
	return function()
		if os.clock() - start >= 0.003 then
			task.wait()
			start = os.clock()
		end
	end
end

local active: Active? = nil

--[[
	The next stop, built during the ride before it. It waits under the world (above
	FallenPartsDestroyHeight, -500) in a folder of its own, so the build and the
	stream to phones land while the train is cruising and the scenery and station
	scripts ignore it until Spawn marks it active. Changing the parent of an entire
	town here used to stall the server for over a tenth of a second.
]]
type Prepared = {
	key: number,
	plan: LayoutGen.Plan,
	built: StationBuilder.Built?,
	done: boolean,
	chosen: boolean, -- the crew's stop for certain: only then is it sent to the clients
}
local STAGED = CFrame.new(0, -300, 0)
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
-- The platform-end stops cross the track: solid only while docked, so they never sweep the train.
local function setEndStops(station: Active, solid: boolean)
	local track = station.built.model:FindFirstChild("Track")
	if track == nil then
		return
	end
	for _, part in track:GetChildren() do
		if part:IsA("BasePart") and part:GetAttribute("EndStop") == true then
			part.CanCollide = solid
		end
	end
end

local function release(station: Active)
	setEndStops(station, false)
	local root = station.built.root
	station.prismatic.ActuatorType = Enum.ActuatorType.Motor
	station.prismatic.Velocity = 0
	root.Anchored = false
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
end

-- Docks the station at `cframe` and holds it there on the rail motor. It is not anchored: anchoring a
-- whole stop (4,000+ welded parts) makes every client rebuild the assembly in one frame, which froze
-- phones as each stop opened (Studio, Dec 8: 160-630 ms on a desktop per re-anchor, none on release).
local function anchorAt(station: Active, cframe: CFrame)
	local root = station.built.root
	station.prismatic.ActuatorType = Enum.ActuatorType.Motor
	station.prismatic.Velocity = 0
	if root.Anchored then
		-- it waited out the approach under the world (Tuning.Motion.StillArrival)
		station.built.model:PivotTo(station.home)
		release(station)
	end
	root.CFrame = cframe
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	setEndStops(station, true)
end

local function step()
	local station = active
	if station == nil then
		return
	end
	local t = now() - station.modeStartedAt
	local current = station.built.root.Position.X - DOCKED_ROOT.X
	if station.mode == "Arriving" and station.built.root.Anchored then
		if t >= Tuning.Run.ArrivalSeconds then
			anchorAt(station, DOCKED_ROOT)
			station.mode = "Docked"
		end
	elseif station.mode == "Arriving" then
		if math.abs(current) <= ARRIVE_CLOSE or t >= Tuning.Run.ArrivalSeconds + 12 then
			if math.abs(current) > ARRIVE_CLOSE then
				warn("[StationService] stalled approach, remaining studs", current)
			end
			anchorAt(station, DOCKED_ROOT)
			station.mode = "Docked"
		else
			station.prismatic.Velocity = Motion.approachVelocity(current)
		end
	elseif station.mode == "Docked" then
		-- hold at the docked spot (offset 0); a still station is left at rest so it can sleep
		station.prismatic.Velocity = if math.abs(current) > DOCK_SLACK then -GAIN * current else 0
	elseif station.mode == "Departing" then
		local target = Motion.departureOffset(t, station.accel)
		station.prismatic.Velocity = Motion.departureVelocity(t, station.accel)
			+ math.clamp(GAIN * (target - current), -CATCH_UP, CATCH_UP)
	end
end

function StationService.Init() end

function StationService.Start()
	task.spawn(StationKit.Preload) -- the Blender kit's meshes, for the stops to come
	task.spawn(VillageDress.Preload) -- the station remake's kit (Tuning.StationRemake; off: loads nothing)
	task.spawn(StationLife.Preload) -- crows and what the wind moves (Tuning.StationLife; off: loads nothing)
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

-- A piece of a built stop on its way into the Workspace: `inst` goes under `parent`, or, for a split
-- model, `primary` becomes its PrimaryPart again.
type Unit = { inst: Instance, parent: Instance, primary: BasePart?, cost: number }

--[[
	Takes a built stop (20,000+ instances) apart into batches small enough to send one at a time: sent
	whole, every client created it in one frame mid-travel (Studio, Dec 8: a 488 ms frame on a desktop;
	1,500 a frame still reached clients as 5,000+ at once, hence the gap between batches).
	Each part carries its own weld (Kit.weld) to the root or a slab, so a piece goes in a batch only once
	everything it is welded to is in that batch or an earlier one: no unanchored part is ever left
	unwelded to fall. All the sorting is done here, before the stop is needed: done while sending, it took
	10 s on one Roblox server and 35-39 s on a slower one (12-22), longer than some rides.
]]
local function pack(model: Model, root: BasePart): { { Unit } }
	local units: { Unit } = {}
	local breathe = timeSlice()
	local placed: { [Instance]: boolean } = { [model] = true, [root] = true }
	for _, inst in root:GetDescendants() do
		placed[inst] = true
	end
	local contents: { [Unit]: { Instance } } = {}
	local function add(inst: Instance, parent: Instance, list: { Instance })
		table.insert(list, inst)
		local unit: Unit = { inst = inst, parent = parent, primary = nil, cost = #list }
		contents[unit] = list
		table.insert(units, unit)
	end
	local function split(inst: Instance, parent: Instance)
		breathe()
		local list = inst:GetDescendants()
		if inst:IsA("BasePart") or #list < TRICKLE_BUDGET then
			add(inst, parent, list)
			return
		end
		-- a large folder or model: the empty shell first, then its children into it
		local primary = if inst:IsA("Model") then inst.PrimaryPart else nil
		local children = inst:GetChildren()
		for _, child in children do
			child.Parent = nil
		end
		add(inst, parent, {})
		for _, child in children do
			split(child, inst)
		end
		if primary then
			local last: Unit = { inst = primary :: Instance, parent = inst, primary = primary, cost = 0 }
			contents[last] = {}
			table.insert(units, last)
		end
	end
	for _, child in model:GetChildren() do
		if child ~= root then
			child.Parent = nil
			split(child, model)
		end
	end

	local joints: { [Unit]: { any } } = {}
	for _, unit in units do
		breathe()
		local held = {}
		for _, inst in contents[unit] do
			if inst:IsA("WeldConstraint") or inst:IsA("JointInstance") then
				table.insert(held, inst)
			end
		end
		joints[unit] = held
	end
	local function ready(unit: Unit): boolean
		if unit.primary then
			return placed[unit.primary] == true
		end
		if not placed[unit.parent] then
			return false
		end
		for _, joint in joints[unit] do
			for _, part in { joint.Part0, joint.Part1 } do
				if part and not placed[part] and part ~= unit.inst and not part:IsDescendantOf(unit.inst) then
					return false
				end
			end
		end
		return true
	end

	local batches: { { Unit } } = {}
	local batch: { Unit } = {}
	local spent = 2 + #root:GetDescendants()
	local pending = units
	while #pending > 0 do
		local waiting: { Unit } = {}
		for _, unit in pending do
			breathe()
			if ready(unit) then
				if spent > 0 and spent + unit.cost > TRICKLE_BUDGET then
					table.insert(batches, batch)
					batch, spent = {}, 0
				end
				table.insert(batch, unit)
				spent += unit.cost
				for _, inst in contents[unit] do
					placed[inst] = true
				end
			else
				table.insert(waiting, unit)
			end
		end
		if #waiting == #pending then
			-- a weld to a part outside this stop: the rest go in together
			table.move(waiting, 1, #waiting, #batch + 1, batch)
			break
		end
		pending = waiting
	end
	table.insert(batches, batch)
	return batches
end

-- Lets go of a packed stop: the model and every piece not yet back in it.
local function scrap(built: StationBuilder.Built, batches: { { Unit } })
	built.model:Destroy()
	for _, batch in batches do
		for _, unit in batch do
			if unit.inst.Parent == nil then
				unit.inst:Destroy()
			end
		end
	end
end

-- Parents a packed stop under `into`, a batch at a time. False if `keep()` turned false on the way.
local function trickleIn(model: Model, batches: { { Unit } }, into: Instance, keep: () -> boolean): boolean
	model.Parent = into
	for i, batch in batches do
		if i > 1 then
			task.wait(TRICKLE_GAP)
		end
		if not keep() then
			return false
		end
		for _, unit in batch do
			if unit.primary then
				(unit.parent :: Model).PrimaryPart = unit.primary
			else
				unit.inst.Parent = unit.parent
			end
		end
	end
	return keep()
end

-- The rest of the build that needs no client: the look, the trim, its place under the world, the batches.
local function finish(built: StationBuilder.Built): { { Unit } }
	StationLook.apply(built.model, timeSlice())
	StationTrimBuilder.pack(built.model, built.slabParts, timeSlice())
	built.root.Anchored = true
	built.model:PivotTo(STAGED * built.model:GetPivot())
	built.model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	return pack(built.model, built.root)
end

-- Starts building `plan` on the server alone, outside the Workspace: nothing reaches a client until
-- Prepare names it as the stop, so a vote that turns costs players nothing and a sealed ticket
-- stays sealed. `key` (the stop's layout seed) is what Spawn must pass to use it.
function StationService.Foresee(plan: LayoutGen.Plan, stationName: string, key: number)
	StationService.DiscardPrepared()
	local entry: Prepared = { key = key, plan = plan, built = nil, done = false, chosen = false }
	prepared = entry
	task.spawn(function()
		local batches: { { Unit } } = {}
		local ok, result = pcall(function()
			local made = StationBuilder.build(plan, DOCKED, stationName)
			batches = finish(made)
			return made
		end)
		if not ok then
			entry.done = true
			warn("[StationService] building the next stop ahead failed:", result)
			if prepared == entry then
				prepared = nil
			end
			return
		end
		local built = result :: StationBuilder.Built
		if prepared ~= entry then
			entry.done = true
			scrap(built, batches)
			return
		end
		-- the last stop slides away first, so a phone never holds two towns
		while prepared == entry and (active ~= nil or not entry.chosen) do
			task.wait(0.1)
		end
		local sent, whole = pcall(trickleIn, built.model, batches, stagingFolder(), function()
			return prepared == entry
		end)
		entry.done = true
		if not sent or not whole or prepared ~= entry then
			scrap(built, batches)
			if not sent then
				warn("[StationService] sending the next stop failed:", whole)
			end
			return
		end
		entry.built = built
		if Tuning.Motion.StillArrival.Enabled then
			built.model:AddTag("StagedStation") -- whole: clients make its arriving copy during the ride
		end
	end)
end

-- The next stop is settled: sends the one foreseen for this same `plan`, or builds it now.
function StationService.Prepare(plan: LayoutGen.Plan, stationName: string, key: number)
	local entry = prepared
	if entry == nil or entry.key ~= key or entry.plan ~= plan then
		StationService.Foresee(plan, stationName, key)
		entry = prepared
	end
	if entry then
		entry.chosen = true
	end
end

-- The stop built ahead for `key`, at its docked pivot frame (and how far it is from it), or nil.
local function takePrepared(key: number?): (StationBuilder.Built?, CFrame?)
	local entry = prepared
	if entry == nil or key == nil or entry.key ~= key then
		StationService.DiscardPrepared()
		return nil, nil
	end
	-- A slow build is still useful. Restarting it here doubles the work at arrival.
	while not entry.done and prepared == entry do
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
	local version = spawnVersion
	local built, home = takePrepared(key)
	if version ~= spawnVersion then
		if built then
			built.model:Destroy()
		end
		return
	end
	if built == nil then
		local fresh = StationBuilder.build(plan, DOCKED, info.name)
		local batches = finish(fresh)
		if
			not trickleIn(fresh.model, batches, stagingFolder(), function()
				return version == spawnVersion
			end)
		then
			scrap(fresh, batches)
			return
		end
		built = fresh
		home = STAGED:Inverse() * fresh.model:GetPivot()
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
	local dock = home or built.model:GetPivot()
	local still = Tuning.Motion.StillArrival.Enabled
	if not still then
		built.model:PivotTo(CFrame.new(offset, 0, 0) * dock)
	end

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
	local startedAt = now()
	if still then
		built.model:SetAttribute("SlideFrom", startedAt) -- before the tag: clients read it as they see the tag
	end
	built.model:AddTag("ActiveStation")

	local station: Active = {
		built = built,
		plan = plan,
		info = info,
		prismatic = prismatic,
		rig = rig,
		home = dock,
		mode = "Arriving",
		modeStartedAt = startedAt,
		accel = 0,
		collapsed = {},
		connection = nil,
	}
	active = station
	if not still then
		release(station)
		station.prismatic.Velocity = Motion.approachVelocity(offset)
	end
	StationService.Spawned:Fire(built, plan)
end

function StationService.IsApproaching(): boolean
	local station = active
	return station ~= nil and station.mode == "Arriving"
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

-- The station has already passed out of view. Keep its rail and supporting
-- slabs intact until their scenery is gone. A reset can still clear it at once.
local function retire(station: Active)
	local built = station.built
	local supports: { [Instance]: boolean } = { [built.root] = true }
	for _, base in built.slabParts do
		supports[base] = true
	end
	local spent = 0
	for _, item in built.model:GetDescendants() do
		if (item:IsA("BasePart") and not supports[item]) or item:IsA("StringValue") then
			item:Destroy()
			spent += if item:IsA("StringValue") then 12 else 1
			if spent >= 96 then
				spent = 0
				task.wait()
				if active ~= station then
					return
				end
			end
		end
	end
	for _, base in built.slabParts do
		base:Destroy()
		spent += 1
		if spent >= 48 then
			spent = 0
			task.wait()
			if active ~= station then
				return
			end
		end
	end
	task.wait()
	if active == station then
		StationService.Clear()
	end
end

-- Lets the departing station slide on, then removes it.
function StationService.ReleaseAfter(seconds: number)
	local station = active
	task.delay(seconds, function()
		if station and active == station then
			retire(station)
		end
	end)
end

function StationService.Clear()
	spawnVersion += 1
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

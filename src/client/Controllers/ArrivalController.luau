--!strict
--[[
	The stop braking in. The real one waits, still, under the world (StationService); this slides a
	light copy of its largest pieces, made during the ride, along the track on the shared clock and drops
	the copy in the same frame the real stop appears at the dock. Moving the whole stop cost a phone two thirds of its frames.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local Motion = require(Shared.Logic.Motion)
local StillArrival = require(Shared.Logic.StillArrival)
local Session = require(script.Parent.Parent.Session)

local ArrivalController = {}

local CONFIG = Tuning.Motion.StillArrival
local DOCKED_ROOT = CFrame.new(0, Tuning.World.FloorY - 2, Tuning.World.PlatformEdgeZ + 6)
local WAITING_Y = -100 -- the real stop is still under the world below this
local SLICE = 0.002 -- seconds of copying per frame
local KEEP = { "DataModelMesh", "SurfaceAppearance", "FaceInstance", "SurfaceGui", "Light" }
local LAMP_SECONDS = 0.25 -- how often the copy's lamps take the real ones' light

type Slide = {
	model: Model,
	root: BasePart,
	startedAt: number?, -- nil while the train is still on its way there
	folder: Folder,
	parts: { BasePart },
	rests: { CFrame }, -- each piece's place when docked
	goals: { CFrame },
	lamps: { { copy: Light, source: Light } },
	lampsAt: number,
}

local slide: Slide? = nil

local function drop()
	local current = slide
	slide = nil
	if current then
		current.folder:Destroy()
	end
end

local function strip(copy: BasePart, lit: boolean)
	for _, tag in copy:GetTags() do
		copy:RemoveTag(tag)
	end
	for _, child in copy:GetChildren() do
		local kept = false
		for _, class in KEEP do
			if child:IsA(class) and (class ~= "Light" or lit) then
				kept = true
				break
			end
		end
		if not kept then
			child:Destroy()
		end
	end
	copy.Anchored = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
end

local function fill(current: Slide)
	local start = os.clock()
	local function breathe(): boolean
		if os.clock() - start >= SLICE then
			task.wait()
			start = os.clock()
		end
		return slide == current
	end
	local origin = current.root.CFrame
	local found: { BasePart } = {}
	local pieces: { StillArrival.Piece } = {}
	for _, inst in current.model:GetDescendants() do
		if
			inst:IsA("BasePart")
			and inst ~= current.root
			and inst.Transparency < 0.9
			and inst.LocalTransparencyModifier < 0.9
		then
			local at = origin:PointToObjectSpace(inst.Position)
			table.insert(found, inst)
			table.insert(pieces, {
				size = inst.Size,
				depth = at.Z,
				light = inst:FindFirstChildWhichIsA("Light") ~= nil,
			})
		end
		if not breathe() then
			return
		end
	end
	local quality = Players.LocalPlayer:GetAttribute("GraphicsQuality")
	local limit = if quality == "Quality" then CONFIG.Pieces.Quality else CONFIG.Pieces.Performance
	for _, pick in StillArrival.choose(pieces, limit, CONFIG.Lamps, CONFIG.Depth) do
		local source = found[pick.index]
		if source.Parent then
			local copy = source:Clone()
			strip(copy, pick.lit)
			local rest = DOCKED_ROOT * origin:ToObjectSpace(source.CFrame)
			local startedAt = current.startedAt
			copy.CFrame = if startedAt
				then rest + Vector3.new(Motion.arrivalOffset(Session.now() - startedAt), 0, 0)
				else source.CFrame -- out of sight beside the piece it copies
			copy.Parent = current.folder
			if pick.lit then
				local lamp, real =
					copy:FindFirstChildWhichIsA("Light"), source:FindFirstChildWhichIsA("Light")
				if lamp and real then
					lamp.Enabled = true
					lamp.Shadows = false
					table.insert(current.lamps, { copy = lamp, source = real })
				end
			end
			table.insert(current.parts, copy)
			table.insert(current.rests, rest)
			table.insert(current.goals, copy.CFrame)
		end
		if not breathe() then
			return
		end
	end
end

local function prepare(child: Instance)
	if not child:IsA("Model") or (slide and slide.model == child) then
		return
	end
	local root = child.PrimaryPart
	if root == nil or root.Position.Y > WAITING_Y then
		return -- already docked (joined during the stop)
	end
	drop()
	local folder = Instance.new("Folder")
	folder.Name = "ArrivingStation"
	folder.Parent = Workspace
	local current: Slide = {
		model = child,
		root = root,
		startedAt = nil,
		folder = folder,
		parts = {},
		rests = {},
		goals = {},
		lamps = {},
		lampsAt = 0,
	}
	slide = current
	task.spawn(fill, current)
end

local function onStation(child: Instance)
	local startedAt = child:GetAttribute("SlideFrom")
	if type(startedAt) ~= "number" then
		return
	end
	prepare(child) -- when it was not made on the way
	local current = slide
	if current and (current.model :: Instance) == child then
		current.startedAt = startedAt
	end
end

-- Where the stop is along the track and how fast it moves, while the copy stands in for it.
function ArrivalController.Slide(now: number): (number?, number?)
	local current = slide
	local startedAt = current and current.startedAt
	if startedAt == nil then
		return nil, nil
	end
	local t = now - startedAt
	return Motion.arrivalOffset(t), Motion.arrivalVelocity(t)
end

local function step()
	local current = slide
	if current == nil then
		return
	end
	if current.model.Parent == nil or current.root.Parent == nil or current.root.Position.Y > WAITING_Y then
		drop()
		return
	end
	local startedAt = current.startedAt
	if startedAt == nil then
		return
	end
	if os.clock() >= current.lampsAt then
		-- the real lamps are dressed and flicker while they wait (StationVisualsController)
		current.lampsAt = os.clock() + LAMP_SECONDS
		for _, lamp in current.lamps do
			lamp.copy.Brightness = lamp.source.Brightness
			lamp.copy.Color = lamp.source.Color
			if lamp.copy:IsA("PointLight") and lamp.source:IsA("PointLight") then
				lamp.copy.Range = lamp.source.Range
			end
		end
	end
	local shift = Vector3.new(Motion.arrivalOffset(Session.now() - startedAt), 0, 0)
	for i, rest in current.rests do
		current.goals[i] = rest + shift
	end
	Workspace:BulkMoveTo(current.parts, current.goals, Enum.BulkMoveMode.FireCFrameChanged)
end

function ArrivalController.Init() end

function ArrivalController.Start()
	if not CONFIG.Enabled then
		return
	end
	CollectionService:GetInstanceAddedSignal("StagedStation"):Connect(prepare)
	CollectionService:GetInstanceAddedSignal("ActiveStation"):Connect(onStation)
	CollectionService:GetInstanceRemovedSignal("ActiveStation"):Connect(function(child: Instance)
		local current = slide
		if current and (current.model :: Instance) == child then
			drop()
		end
	end)
	for _, child in CollectionService:GetTagged("ActiveStation") do
		onStation(child)
	end
	RunService.PreRender:Connect(step)
end

return ArrivalController

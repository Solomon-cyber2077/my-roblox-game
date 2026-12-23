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
local EyeMotion = require(Shared.Logic.EyeMotion)
local Motion = require(Shared.Logic.Motion)
local StillArrival = require(Shared.Logic.StillArrival)
local Session = require(script.Parent.Parent.Session)

local ArrivalController = {}

local CONFIG = Tuning.Motion.StillArrival
local DOCKED_ROOT = CFrame.new(0, Tuning.World.FloorY - 2, Tuning.World.PlatformEdgeZ + 6)
local WAITING_Y = -100 -- the real stop is still under the world below this
local SLICE = 0.002 -- seconds of copying per frame
local KEEP = { "DataModelMesh", "SurfaceAppearance", "FaceInstance", "SurfaceGui", "Light" }
local BLOCK = 40 -- studs of the stop's length per block
local ROWS = { 20, 60 } -- studs back from the edge where a new row of blocks starts
local LAMP_SECONDS = 0.25 -- how often the copy's lamps take the real ones' light

type Block = {
	base: BasePart,
	x0: number, -- its reach along the docked stop
	x1: number,
	near: number, -- its reach from the middle of the line
	far: number,
	placed: number?, -- the stop's offset when it was last moved
}

type Slide = {
	model: Model,
	root: BasePart,
	startedAt: number?, -- nil while the train is still on its way there
	folder: Folder,
	-- Pieces are welded in blocks: a block costs a phone far less to move than its pieces do one by one,
	-- and the blocks further off wait until a move would show (Logic/EyeMotion)
	blocks: { [string]: Block },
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
	copy.Anchored = false
	copy.Massless = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
end

local function blockFor(current: Slide, offset: CFrame, reach: number): Block
	local column, row = math.floor(offset.X / BLOCK), 1
	for i, from in ROWS do
		if offset.Z >= from then
			row = i + 1
		end
	end
	local key = `{column}:{row}`
	local middle = math.abs((DOCKED_ROOT * offset).Position.Z)
	local x = DOCKED_ROOT.X + offset.X
	local block = current.blocks[key]
	if block == nil then
		local base = Instance.new("Part")
		base.Name = "Base"
		base.Size = Vector3.one
		base.Transparency = 1
		base.Anchored = true
		base.CanCollide = false
		base.CanQuery = false
		base.CanTouch = false
		-- out of sight beside the real one until the slide starts
		base.CFrame = current.root.CFrame
		base.Parent = current.folder
		block = { base = base, x0 = x, x1 = x, near = middle, far = middle, placed = nil } :: Block
		current.blocks[key] = block
	end
	block.x0, block.x1 = math.min(block.x0, x - reach), math.max(block.x1, x + reach)
	block.near, block.far =
		math.min(block.near, math.max(middle - reach, 0)), math.max(block.far, middle + reach)
	return block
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
			local offset = origin:ToObjectSpace(source.CFrame)
			local base = blockFor(current, offset, source.Size.Magnitude / 2).base
			copy.CFrame = base.CFrame * offset
			local weld = Instance.new("Weld")
			weld.Part0 = base
			weld.Part1 = copy
			weld.C0 = offset
			weld.Parent = copy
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
		blocks = {},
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
	local lens = Workspace.CurrentCamera
	local at, view = lens.CFrame.Position, lens.ViewportSize
	local eye = EyeMotion.eye(
		at.X,
		at.Y,
		at.Z,
		lens.CFrame.LookVector,
		lens.FieldOfView,
		view.X / math.max(view.Y, 1),
		Tuning.Motion.ViewMargin
	)
	local x = Motion.arrivalOffset(Session.now() - startedAt)
	local bases: { BasePart } = {}
	local places: { CFrame } = {}
	for _, block in current.blocks do
		local placed = block.placed
		if
			placed == nil
			or EyeMotion.due(
				eye,
				block.x0 + x,
				block.x1 + x,
				block.near,
				block.far,
				1000,
				math.abs(placed - x),
				Tuning.Motion.EyeStep,
				Tuning.Motion.UnseenStuds
			)
		then
			block.placed = x
			table.insert(bases, block.base)
			table.insert(places, DOCKED_ROOT + Vector3.new(x, 0, 0))
		end
	end
	Workspace:BulkMoveTo(bases, places, Enum.BulkMoveMode.FireCFrameChanged)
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

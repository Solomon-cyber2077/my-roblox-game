--!strict
--[[
	The saloon table shows the haul (Config/HaulTable): each stop's banked coal, parts and relics laid
	out in small on the crew saloon's tables, where Logic/HaulTable puts them. Built on this client
	only, on the static train, from the public run.log; nothing here replicates. A new stop adds pieces
	and leaves the ones already down where they are; the tables clear when the run ends. Performance
	shows fewer pieces, never none.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config.HaulTable)
local HaulTableRules = require(ReplicatedStorage.Shared.Logic.HaulTable)
local ItemModel = require(ReplicatedStorage.Shared.Visual.ItemModel)
local RunRules = require(ReplicatedStorage.Shared.Logic.RunRules)
local Safe = require(ReplicatedStorage.Shared.Util.Safe)

local Session = require(script.Parent.Session)
local StateController = require(script.Parent.Controllers.StateController)

local SETTING = "GraphicsQuality"

local folder: Model? = nil
local shown: { [string]: Model? } = {}
local shownSeed: number? = nil

local function clear()
	for key, model in shown do
		if model then
			model:Destroy()
		end
		shown[key] = nil
	end
end

local function place(origin: CFrame, p: HaulTableRules.Placement): Model
	local at = origin * CFrame.new(p.x, Config.TopY, p.z) * CFrame.Angles(0, math.rad(p.yaw), 0)
	local model = ItemModel.build(p.item, at, p.scale, nil, true) -- dressed below, standing on the wood
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	-- rest its lowest point on the wood, whatever shape the item is (measured part by part: a
	-- model's bounding box follows its first part's tilt, not the table's up)
	local up = origin.UpVector
	local top = at.Position:Dot(up)
	local bottom = math.huge
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local cf, s = d.CFrame, d.Size
			local reach = (
				math.abs(cf.RightVector:Dot(up)) * s.X
				+ math.abs(cf.UpVector:Dot(up)) * s.Y
				+ math.abs(cf.LookVector:Dot(up)) * s.Z
			) / 2
			bottom = math.min(bottom, cf.Position:Dot(up) - reach)
		end
	end
	if bottom < math.huge then
		model:PivotTo(model:GetPivot() + up * (top - bottom))
	end
	model.Name = p.key
	ItemModel.dress(model, p.item, p.scale, at)
	return model
end

local function refresh()
	local train = Workspace:FindFirstChild("Train")
	local origin = if train then train:GetAttribute("Origin") else nil
	if train == nil or typeof(origin) ~= "CFrame" then
		return
	end
	if folder == nil or folder.Parent == nil then
		local f = Instance.new("Model")
		f.Name = "SaloonHaul"
		f.Parent = train
		folder = f
		table.clear(shown)
	end
	local seed = StateController.Get({ "run", "seed" })
	local log = StateController.Get({ "run", "log" })
	if not RunRules.isRunPhase(Session.phase() :: any) or typeof(seed) ~= "number" then
		clear()
		shownSeed = nil
		return
	end
	if seed ~= shownSeed then
		clear() -- a new run lays out from scratch
		shownSeed = seed
	end
	local quality = Players.LocalPlayer:GetAttribute(SETTING) :: string?
	local placed = HaulTableRules.layout(log, Config, seed, quality)
	local want: { [string]: boolean } = {}
	for _, p in placed do
		want[p.key] = true
		if shown[p.key] == nil then
			local model = place(origin, p)
			model.Parent = folder
			shown[p.key] = model
		end
	end
	for key, model in shown do
		if not want[key] and model then
			model:Destroy()
			shown[key] = nil
		end
	end
end

local function schedule()
	task.defer(Safe.call, "HaulTable", refresh)
end

if Config.Enabled then
	StateController.Observe("public", { "run" }, schedule)
	Players.LocalPlayer:GetAttributeChangedSignal(SETTING):Connect(schedule)
	task.spawn(function()
		if Workspace:WaitForChild("Train", 60) then
			schedule()
		end
	end)
end

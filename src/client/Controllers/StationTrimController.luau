--!strict
local Collection = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage").Shared
local Budget = require(Shared.Logic.StationBudget)
local Trim = require(Shared.Visual.StationTrim)
local StationTrimController = {}
local pending: { [StringValue]: number } = {}
local drawings: { [StringValue]: Model } = {}
local current: StringValue? = nil
local budget = Budget.new()
local performance = false

local function add(page: Instance)
	if page:IsA("StringValue") then
		local model = drawings[page]
		if model then
			pending[page] = #model:GetChildren()
		elseif not performance then
			pending[page] = 0
		end
	end
end

local function remove(page: Instance)
	if page:IsA("StringValue") then
		pending[page] = nil
		local model = drawings[page]
		if model then
			model:Destroy()
			drawings[page] = nil
		end
		if current == page then
			current = nil
		end
	end
end

local function setting()
	performance = Players.LocalPlayer:GetAttribute("GraphicsQuality") == "Performance"
	current = nil
	table.clear(pending)
	for _, page in Collection:GetTagged(Trim.Tag) do
		add(page)
	end
end

-- Local, anchored decorations never join the server's moving assembly.
-- Follow individual slabs so a collapse carries their trim away too.
local function follow()
	for page, model in drawings do
		local base = page.Parent
		if base and base:IsA("BasePart") and base.CFrame ~= model.WorldPivot then
			model:PivotTo(base.CFrame)
		end
	end
end

-- Staging is directly below the destination. Ignore height until arrival.
local function nearest(): StringValue?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local pos = camera.CFrame.Position
	local best, distance = nil, math.huge
	for page in pending do
		local base = page.Parent
		if base and base:IsA("BasePart") and page:IsDescendantOf(workspace) and page.Value ~= "" then
			local delta = base.Position - pos
			local d = delta.X ^ 2 + delta.Z ^ 2
			if d < distance then
				best, distance = page, d
			end
		end
	end
	return best
end

local function step(dt: number)
	local limit = Budget.step(budget, dt)
	if not next(pending) then
		return
	end
	local start = os.clock()
	if performance then
		limit = Trim.PageSize
	end
	while limit > 0 and os.clock() - start < 0.001 do
		local page = current or nearest()
		if not page then
			return
		end
		local base = page.Parent
		if not base or not base:IsA("BasePart") or not page:IsDescendantOf(workspace) then
			current = nil
			return
		end
		if performance then
			remove(page)
			limit -= Trim.PageSize
		else
			local model = drawings[page]
			if not model then
				local made = Instance.new("Model")
				made.Name = "StationDetail"
				made.WorldPivot = base.CFrame
				made.Parent = page
				drawings[page] = made
				model = made
			end
			local n = pending[page]
			local data = Trim.read(page)
			local count = Trim.count(data)
			while n < count and limit > 0 and os.clock() - start < 0.001 do
				n += 1
				Trim.draw(model, data, n)
				limit -= 1
			end
			if n == count then
				pending[page] = nil
				current = nil
			else
				pending[page] = n
				current = page
			end
		end
	end
end

function StationTrimController.Init() end
function StationTrimController.Start()
	Collection:GetInstanceAddedSignal(Trim.Tag):Connect(add)
	Collection:GetInstanceRemovedSignal(Trim.Tag):Connect(remove)
	Players.LocalPlayer:GetAttributeChangedSignal("GraphicsQuality"):Connect(setting)
	setting()
	RunService.Heartbeat:Connect(step)
	RunService.PreRender:Connect(follow)
end
return StationTrimController

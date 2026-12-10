--!strict
--[[
	The Performance build of a stop laid out by its town plan: what a phone draws. Quality keeps every
	piece as built; here the pieces that are only atmosphere are tagged Detail (hidden under Performance,
	Controllers/DetailController), and the ones that matter to play keep their presence in a plainer
	form (a DetailFallback part, drawn only under Performance). Nothing that collides or blocks a
	Hollow's sight is hidden: the hidden parts still collide and still stop a ray, only their drawing goes.

	  WallStone  its two courses of stones give way to one plain stone body under the copes
	  EdgeMark   the ember cracks at the lip, and every other tile's stake, are Quality only (the rope
	             runs on from stake to stake)
	  GasPost    the ladder bar is Quality only (the shaft, lantern and its cap stay)
	  FencePicket  two pickets in three are Quality only: the fence still reads as pickets on rails
	  FenceIron  every other railing is Quality only (the posts and rails stay)
	  Siding     the middle sleeper of each tile's three is Quality only (the rails stay)
]]

local PhoneSlim = {}

local COPE_HEIGHT = 0.42 -- StationDressing WallStone's copes
local COPE_Y = 2.46
local BODY_HEIGHT = 2.2 -- under the copes, clear of the ground
local BODY_DEPTH = 1.5 -- between the two courses' faces, so no face lies on a stone's
local BODY_LIFT = 0.02
local BODY_INSET = 0.17 -- off each end, clear of the stones' ends and a corner's stone faces
local STONE_SHADE = 0.94

local function hide(part: BasePart)
	part:AddTag("Detail")
end

local function wall(model: Model)
	local cope: BasePart? = nil
	local stones: { BasePart } = {}
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") then
			if math.abs(d.Size.Y - COPE_HEIGHT) < 0.01 then
				cope = d
			else
				table.insert(stones, d)
			end
		end
	end
	if cope == nil or #stones == 0 then
		return
	end
	local c = cope :: BasePart
	local frame = c.CFrame * CFrame.new(0, -COPE_Y, 0)
	local first = stones[1]
	for _, stone in stones do
		hide(stone)
	end
	local body = Instance.new("Part")
	body.Name = "WallBody"
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.CastShadow = false
	body.Size = Vector3.new(c.Size.X - 2 * BODY_INSET, BODY_HEIGHT, BODY_DEPTH)
	body.CFrame = frame * CFrame.new(0, BODY_LIFT + BODY_HEIGHT / 2, 0)
	body.Color = first.Color:Lerp(Color3.new(), 1 - STONE_SHADE)
	body.Material = first.Material
	body:AddTag("DetailFallback")
	body.Parent = model
end

local STAKE_HEIGHT = 3.4 -- StationDressing EdgeMark's stakes
local TILE = 12

local function edge(model: Model)
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") then
			if d.Name == "EmberCrack" then
				hide(d)
			elseif math.abs(d.Size.Y - STAKE_HEIGHT) < 0.01 then
				local at = d.CFrame.Position
				if math.floor((at.X + at.Z) / TILE + 0.5) % 2 == 1 then
					hide(d)
				end
			end
		end
	end
end

local LADDER_BAR = 1.9 -- StationDressing GasPost's ladder bar, its long side

local function gasPost(model: Model)
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and not d.CanCollide and math.abs(d.Size.X - LADDER_BAR) < 0.01 then
			hide(d) -- the cap stays: without it the lantern reads as a board
		end
	end
end

-- the pickets are the fence's parts that neither collide nor are a post or rail (StationDressing)
local PICKET_KEEP = 3 -- one picket in this many stays

local function picket(model: Model)
	local n = 0
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and not d.CanCollide then
			n += 1
			if n % PICKET_KEEP ~= 1 then
				hide(d)
			end
		end
	end
end

local function railing(model: Model)
	local every = false
	for _, d in model:GetChildren() do
		if d:IsA("Part") and d.Shape == Enum.PartType.Cylinder then
			if every then
				hide(d)
			end
			every = not every
		end
	end
end

local SLEEPER_WIDTH = 1.0 -- StationDressing Siding's sleepers

local function siding(model: Model)
	local n = 0
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and math.abs(d.Size.X - SLEEPER_WIDTH) < 0.01 then
			n += 1
			if n == 2 then
				hide(d)
			end
		end
	end
end

local BY_NAME: { [string]: (Model) -> () } = {
	WallStone = wall,
	EdgeMark = edge,
	GasPost = gasPost,
	FencePicket = picket,
	FenceIron = railing,
	Siding = siding,
}

function PhoneSlim.apply(station: Instance)
	for _, d in station:GetDescendants() do
		local slim = BY_NAME[d.Name]
		if slim and d:IsA("Model") then
			slim(d)
		end
	end
end

return table.freeze(PhoneSlim)

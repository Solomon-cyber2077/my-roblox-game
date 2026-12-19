--!strict
local Trim = require(game:GetService("ReplicatedStorage").Shared.Visual.StationTrim)
local StationTrimBuilder = {}

-- Limit extraction to static scenery. Interactive models, joints, glass, lamps,
-- colliders and sight cover must remain on the server, even in Performance.
local function eligible(part: BasePart, model: Model): boolean
	if
		not (part:IsA("Part") or part:IsA("WedgePart"))
		or part.CanCollide
		or part.CanQuery
		or part.CanTouch
		or part.CollisionGroup ~= "Station"
		or part.MaterialVariant ~= ""
		or part.Material == Enum.Material.Glass
		or part.Material == Enum.Material.Neon
		or #part:GetTags() ~= 1
		or next(part:GetAttributes()) ~= nil
	then
		return false
	end
	local parent = part.Parent
	while parent and parent ~= model do
		if
			(parent:IsA("Model") and parent.PrimaryPart == (part :: BasePart))
			or parent.Name:match("^Container_")
			or parent.Name:match("^Loose_")
			or parent.Name == "WallStone"
			or parent.Name == "Overgrowth"
			or parent.Name == "Grounds"
			or parent.Name == "Seams"
			or parent.Name:match("^Door")
			or parent.Name:match("^Window")
		then
			return false
		end
		parent = parent.Parent
	end
	return parent == model
end

function StationTrimBuilder.pack(model: Model, slabs: { [number]: BasePart }, breathe: () -> ())
	local pages: { [BasePart]: { string } } = {}
	for _, base in slabs do
		pages[base] = {}
	end
	local function flush(base: BasePart, records: { string })
		if #records == 0 then
			return
		end
		local page = Instance.new("StringValue")
		page.Name = "TrimPage"
		page.Value = Trim.serialize(records)
		page:AddTag(Trim.Tag)
		page.Parent = base
		table.clear(records)
	end
	local used: { [Instance]: boolean } = {}
	local list = model:GetDescendants()
	for i, j in list do
		if i % 128 == 0 then
			breathe()
		end
		if j:IsA("WeldConstraint") or j:IsA("JointInstance") or j:IsA("NoCollisionConstraint") then
			local joint: any = j
			if joint.Part0 then
				used[joint.Part0] = true
			end
			if joint.Part1 and joint.Part1 ~= joint.Parent then
				used[joint.Part1] = true
			end
		end
	end
	for i, p in list do
		if i % 64 == 0 then
			breathe()
		end
		if p:IsA("BasePart") and p:HasTag("Detail") and not used[p] and eligible(p, model) then
			local children = p:GetChildren()
			local w = children[1]
			if #children == 1 and w:IsA("WeldConstraint") and w.Part1 == p and w.Part0 then
				local base = w.Part0
				local records = pages[base]
				if records then
					table.insert(records, Trim.encode(p, base))
					p:Destroy()
					if #records == Trim.PageSize then
						flush(base, records)
					end
				end
			end
		end
	end
	for base, records in pages do
		flush(base, records)
	end
end
return StationTrimBuilder

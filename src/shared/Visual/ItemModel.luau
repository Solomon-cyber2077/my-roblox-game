--!strict
--[[
	Builds an item's model from the primitive list in Config/Items. The server
	uses it for world pickups; the client uses it for backpack icons inside
	ViewportFrames, so both always match. A world item's micro detail (a primitive
	marked `detail`: watch hands, a printed border) is tagged Detail, which the
	Performance setting hides (Controllers/DetailController); an icon keeps it.

	An item with a Blender mesh (Config/ItemMeshes) is dressed in it once the mesh loads: its first
	part stays on, invisible, as the anchor its prompts, sparkle and welds hang from, and the mesh
	takes the place of the other parts. Until then, or if the mesh fails, the parts stay.
]]

local Shared = script.Parent.Parent
local ItemMeshes = require(Shared.Config.ItemMeshes)
local Items = require(Shared.Config.Items)
local Kit = require(script.Parent.Kit)

local ItemModel = {}

local SHAPES = {
	Block = "Block",
	Ball = "Ball",
	Cylinder = "Cylinder",
	Wedge = "Wedge",
}

local function material(name: string): Enum.Material
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and value then value else Enum.Material.SmoothPlastic
end

-- Lit glass a mesh can't carry in its texture: a neon disc set into the mesh at this spot (studs from
-- the mesh's centre at scale 1, facing -Z, the mesh's front), as the part-built model's neon was.
-- SignalLamp: the bullseye of tools/hallwear/build.py's hand lamp.
local GLOWS: { [string]: { at: Vector3, radius: number, color: Color3 } } = {
	SignalLamp = { at = Vector3.new(0, -0.18, -0.61), radius = 0.2, color = Color3.fromRGB(120, 230, 150) },
}

-- One loaded MeshPart per item on this machine (false: it failed, keep the parts), cloned per use.
local templates: { [string]: MeshPart | false } = {}
local loading: { [string]: boolean } = {}

local function template(itemId: string): MeshPart?
	while loading[itemId] do
		task.wait()
	end
	local known = templates[itemId]
	if known == false then
		return nil
	elseif known ~= nil then
		return known :: MeshPart
	end
	local asset = ItemMeshes[itemId]
	loading[itemId] = true
	local ok, made = pcall(function()
		return (game:GetService("AssetService") :: any):CreateMeshPartAsync(`rbxassetid://{asset.mesh}`)
	end)
	loading[itemId] = nil
	if not ok or typeof(made) ~= "Instance" or not made:IsA("MeshPart") then
		warn(`ItemModel: {itemId} mesh did not load: {made}`)
		templates[itemId] = false
		return nil
	end
	local mesh = made :: MeshPart
	mesh.TextureID = `rbxassetid://{asset.texture}`
	mesh.Color = Color3.new(1, 1, 1)
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	templates[itemId] = mesh
	return mesh
end

local function swap(model: Model, itemId: string, scale: number, standAt: CFrame?)
	local base = template(itemId)
	local body = model.PrimaryPart
	if base == nil or body == nil or model.Parent == nil then
		return
	end
	local mesh = base:Clone()
	mesh.Size = base.Size * scale
	mesh.CastShadow = body.CastShadow
	mesh.CollisionGroup = body.CollisionGroup
	if standAt then -- its base on that frame (a table top)
		mesh.CFrame = standAt * CFrame.new(0, mesh.Size.Y / 2, 0)
	else -- centred where the parts were built round, wherever the anchor has moved since
		local frame = model:GetAttribute("BuildFrame")
		mesh.CFrame = body.CFrame * (if typeof(frame) == "CFrame" then frame else CFrame.identity)
	end
	mesh.Anchored = body.Anchored
	if not body.Anchored then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = mesh
		weld.Part1 = body
		weld.Parent = mesh
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= body then
			d:Destroy()
		end
	end
	body.Transparency = 1
	mesh.Name = "Mesh"
	mesh.Parent = model
	local glow = GLOWS[itemId]
	if glow then
		local lens = Instance.new("Part")
		lens.Name = "Glow"
		lens.Shape = Enum.PartType.Cylinder
		lens.Material = Enum.Material.Neon
		lens.Color = glow.color
		lens.Size = Vector3.new(0.04, glow.radius * 2, glow.radius * 2) * scale
		lens.CFrame = mesh.CFrame * CFrame.new(glow.at * scale) * CFrame.Angles(0, math.rad(90), 0)
		lens.CanCollide = false
		lens.CanQuery = false
		lens.CanTouch = false
		lens.CastShadow = false
		lens.Anchored = mesh.Anchored
		if not mesh.Anchored then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = lens
			weld.Part1 = mesh
			weld.Parent = lens
		end
		lens.Parent = model
	end
end

-- Dresses a built model in its item's mesh when it has one (a no-op otherwise, and outside a game).
-- `standAt` puts the mesh's base on that frame instead of centring it on the parts.
function ItemModel.dress(model: Model, itemId: string, scale: number?, standAt: CFrame?)
	if ItemMeshes[itemId] == nil or (task :: any) == nil then -- no mesh, or not in a running game (the audit)
		return
	end
	task.defer(function() -- after the caller has parented it
		local ok, err = pcall(function()
			swap(model, itemId, scale or 1, standAt)
		end)
		if not ok then
			warn(`ItemModel: dressing {itemId} failed: {err}`)
		end
	end)
end

-- Returns a model whose PrimaryPart sits at `cframe`. Parts are anchored and non-collidable.
-- `icon`: for a backpack icon, where nothing is hidden. It is dressed in the item's mesh when one has
-- been uploaded, unless `plain` (the caller dresses it).
function ItemModel.build(
	itemId: string,
	cframe: CFrame,
	scale: number?,
	icon: boolean?,
	plain: boolean?
): Model
	local def = Items[itemId]
	assert(def, `unknown item {itemId}`)
	local s = scale or 1
	local model = Kit.model(itemId)
	local primary: BasePart? = nil
	for _, prim in def.model do
		local offset = prim.offset or { 0, 0, 0 }
		local rot = prim.rot or { 0, 0, 0 }
		local frame = cframe
			* CFrame.new(offset[1] * s, offset[2] * s, offset[3] * s)
			* Kit.angles(rot[1], rot[2], rot[3])
		local size = Vector3.new(prim.size[1], prim.size[2], prim.size[3]) * s
		local color = Kit.rgb(prim.color)
		local options = {
			material = if prim.neon then Enum.Material.Neon else material(prim.material),
			collide = false,
			transparency = if prim.material == "Glass" and not prim.neon then 0.25 else 0,
		}
		local part: BasePart
		local shape = SHAPES[prim.shape]
		if shape == "Wedge" then
			part = Kit.wedge(model, size, frame, color, options)
		else
			part = Kit.block(model, size, frame, color, options)
			if shape == "Ball" then
				(part :: Part).Shape = Enum.PartType.Ball
			elseif shape == "Cylinder" then
				(part :: Part).Shape = Enum.PartType.Cylinder
			end
		end
		if primary == nil then
			primary = part
			part.Name = "Body"
		elseif prim.detail and not icon then
			part:AddTag("Detail")
		end
	end
	model.PrimaryPart = primary
	if primary then -- where the parts were built round, from the anchor, for the mesh to centre on
		model:SetAttribute("BuildFrame", primary.CFrame:ToObjectSpace(cframe))
	end
	if not plain then
		ItemModel.dress(model, itemId, s)
	end
	return model
end

-- Radius of a sphere that contains the model, for camera framing.
function ItemModel.radius(itemId: string): number
	local def = Items[itemId]
	local radius = 0.5
	for _, prim in def.model do
		local offset = prim.offset or { 0, 0, 0 }
		local reach = Vector3.new(offset[1], offset[2], offset[3]).Magnitude
			+ Vector3.new(prim.size[1], prim.size[2], prim.size[3]).Magnitude / 2
		radius = math.max(radius, reach)
	end
	return radius
end

return table.freeze(ItemModel)

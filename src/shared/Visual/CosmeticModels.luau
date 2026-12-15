--!strict
--[[
	Builds wearable cosmetics from their `look` table in Config/Cosmetics.
	Used by CosmeticService on characters and by the Outfitter preview.

	Every builder returns a Model whose parts are positioned relative to
	`frame` (the attachment point) and are massless and non-collidable.
]]

local Kit = require(script.Parent.Kit)
local Details = require(script.Parent.CosmeticDetails)
local LanternForms = require(script.Parent.LanternForms)
local Tuning = require(script.Parent.Parent.Config.Tuning)

local CosmeticModels = {}

local function finish(model: Model): Model
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Massless = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
		end
	end
	return model
end

-- Grows a remade lantern by `scale` about its Handle, for forms that read small beside the others.
-- Only parts move; the light keeps its range (its reach is play, not looks). The parts are still loose
-- here (CosmeticService welds them later). The mesh Body arrives later, welded by LanternForms at its
-- unscaled size, so it is grown when it is added.
local function grow(offset: CFrame, scale: number): CFrame
	return CFrame.new(offset.Position * scale) * offset.Rotation
end

local function scaled(model: Model, scale: number?): Model
	local handle = model.PrimaryPart
	if scale == nil or scale == 1 or handle == nil then
		return model
	end
	local pivot = handle.CFrame
	handle.Size *= scale
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= handle then
			part.Size *= scale
			-- a mesh Body already in place (its mesh was cached, so it came in without yielding) hangs
			-- on its Weld to the Handle: grow the weld, never move the part itself
			local weld = part:FindFirstChildOfClass("Weld")
			if weld and weld.Part0 == handle then
				weld.C0 = grow(weld.C0, scale)
				-- the part's own CFrame catches up only on the next physics step, and CosmeticService
				-- welds the lantern to the hip from the CFrames it reads now: place it where the weld says
				part.CFrame = pivot * weld.C0
			else
				part.CFrame = pivot * grow(pivot:ToObjectSpace(part.CFrame), scale)
			end
		end
	end
	-- the offline audit's stand-in Model has no ChildAdded; it never loads the mesh either
	local hasSignal, added = pcall(function(): any
		return model.ChildAdded
	end)
	if not hasSignal then
		return model
	end
	added:Connect(function(child: Instance)
		if child.Name ~= "Body" or not child:IsA("BasePart") then
			return
		end
		child.Size *= scale
		local weld = child:FindFirstChildOfClass("Weld")
		if weld then
			weld.C0 = grow(weld.C0, scale)
		end
	end)
	return model
end

-- Lantern hanging at `frame` (handle at the top).
function CosmeticModels.lantern(look: { [string]: any }, frame: CFrame): Model
	-- a remade lantern (Tuning.LanternForms swaps these looks in, Config/Cosmetics) has a shape of its own
	if LanternForms.has(look) then
		return finish(scaled(LanternForms.build(look, frame), look.scale))
	end
	local model = Kit.model("Lantern")
	local body = Kit.rgb(look.body)
	local glass = Kit.rgb(look.glass)
	local style = look.style or "Classic"
	local height = if style == "Squat" then 1.0 else 1.3
	local width = if style == "Squat" then 0.95 else 0.8

	local handle = Kit.cylinder(
		model,
		0.12,
		0.7,
		frame * CFrame.new(0, 0, 0) * Kit.angles(0, 90, 0),
		body,
		{ material = Enum.Material.Metal }
	)
	handle.Name = "Handle"
	Kit.cylinder(
		model,
		0.25,
		width + 0.15,
		frame * CFrame.new(0, -0.45, 0) * Kit.angles(0, 0, 90),
		body,
		{ material = Enum.Material.Metal }
	)
	local lens = Kit.cylinder(
		model,
		height * 0.62,
		width,
		frame * CFrame.new(0, -0.45 - height * 0.36, 0) * Kit.angles(0, 0, 90),
		glass,
		{ material = Enum.Material.Neon, transparency = 0.15 }
	)
	lens.Name = "Lens"
	Kit.cylinder(
		model,
		0.22,
		width + 0.2,
		frame * CFrame.new(0, -0.45 - height * 0.74, 0) * Kit.angles(0, 0, 90),
		body,
		{ material = Enum.Material.Metal }
	)

	-- one light per lamp: a warm pool all round the bearer, as far as the readability floor
	-- (Tuning.Visibility.Radius) and the same brightness for every lantern, bought or not (owner,
	-- 2026-12-15: paid lamps throw the Brass lamps' light). Colour, flicker and glow style are a
	-- cosmetic's changes, never the reach or the strength. The client
	-- (Controllers/VisibilityController) keeps the reach on the floor and adds the bearer's
	-- forward cone
	local lamp = Tuning.CarriedLantern
	Kit.pointLight(lens, Kit.rgb(look.light), lamp.LightBrightness, Tuning.Visibility.Radius, false).Name =
		"Glow"
	if look.light2 then
		lens:SetAttribute("CycleA", Kit.rgb(look.light))
		lens:SetAttribute("CycleB", Kit.rgb(look.light2))
	end
	if look.sparkle then
		local sparkles = Instance.new("ParticleEmitter")
		sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkles.Rate = 6
		sparkles.Lifetime = NumberRange.new(0.6, 1.1)
		sparkles.Speed = NumberRange.new(0.5, 1.2)
		sparkles.SpreadAngle = Vector2.new(180, 180)
		sparkles.Size =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
		sparkles.LightEmission = 1
		sparkles.Color = ColorSequence.new(glass)
		sparkles.Parent = lens
	end
	Details.lantern(model, look, frame)
	model.PrimaryPart = handle
	return finish(model)
end

return table.freeze(CosmeticModels)

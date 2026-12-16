--!strict
-- Local dressing only. HollowAnimator owns the update loop and every joint write.
-- The Stalker's look (Design step 3): 3-5 shredded coat strips hinged at the hem, swinging with its speed
-- and the wind, and pallor (skin toward Bone, darker eye sockets), both growing with the stop's
-- progression. Primitive parts within MaxParts; a mesh coat would be a HUMAN upload, not done here.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local GrimeLevel = require(Shared.Logic.GrimeLevel)
local C = Tuning.HollowCosmetics
local I = CFrame.identity

type Stain = { part: BasePart, color: Color3, threshold: number }
type Effect = {
	emitter: ParticleEmitter,
	enabled: boolean,
	rate: number,
	color: ColorSequence,
	owned: boolean,
	role: string,
}
export type Handle = {
	model: Model,
	root: BasePart,
	objects: { Instance },
	connections: { RBXScriptConnection },
	stains: { Stain },
	effects: { Effect },
	light: PointLight?,
	eyes: { BasePart },
	sheds: { { part: BasePart, origin: CFrame, cycle: number } },
	built: boolean,
	destroyed: boolean,
	near: boolean,
	grime: number,
	seed: number,
	parts: number,
	strips: { { part: BasePart, weld: Weld, hem: CFrame, side: number } },
	skin: { { part: BasePart, color: Color3 } }, -- the Stalker's bare skin and its first colour
	sockets: BasePart?,
}
local Cosmetics = {}

local function color(name: string, tint: number): Color3
	local rgb = (C.Colors :: { [string]: { number } })[name]
	return Color3.fromRGB(rgb[1] * tint, rgb[2] * tint, rgb[3] * tint)
end

local function keep(h: Handle, object: Instance)
	table.insert(h.objects, object)
end

-- Dressing on a block that a close-up mesh replaces goes with that block. A block tagged DetailFallback is
-- drawn only under Performance (Controllers/DetailController), so its dressing is too. A block the builder
-- hid outright (Transparency 1: the mesh has its own lighter Performance version) is never drawn, so its
-- dressing never is either; LocalTransparencyModifier keeps it hidden while the stains, sockets and strips
-- below keep writing their own Transparency every frame.
local function fallback(parent: BasePart, p: BasePart)
	if parent:HasTag("DetailFallback") then
		p:AddTag("DetailFallback")
	elseif parent.Transparency >= 1 then
		p.LocalTransparencyModifier = 1
	end
end

local function part(
	h: Handle,
	parent: BasePart,
	size: Vector3,
	offset: CFrame,
	shade: Color3,
	scale: number,
	wedge: boolean?
): BasePart
	assert(h.parts < C.MaxParts, "Hollow cosmetic part budget")
	h.parts += 1
	local p: BasePart = if wedge then Instance.new("WedgePart") else Instance.new("Part")
	p.Name = "CosmeticDetail"
	p.Size = size * scale
	p.CFrame = parent.CFrame * offset
	p.Color = shade
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = parent
	weld.Part1 = p
	weld.Parent = p
	fallback(parent, p)
	p.Parent = h.model
	keep(h, p)
	return p
end

-- A coat strip on a Weld (not a WeldConstraint) so its hinge can swing every frame.
local function strip(
	h: Handle,
	chest: BasePart,
	hem: CFrame,
	length: number,
	shade: Color3,
	scale: number,
	side: number
)
	assert(h.parts < C.MaxParts, "Hollow cosmetic part budget")
	h.parts += 1
	local p: BasePart = Instance.new("Part")
	p.Name = "CoatStrip"
	p.Size = Vector3.new(0.16, length, 0.04) * scale
	p.Color = shade
	p.Material = Enum.Material.Fabric
	p.Massless = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	local weld = Instance.new("Weld")
	weld.Part0 = chest
	weld.Part1 = p
	weld.C0 = hem
	weld.C1 = CFrame.new(0, p.Size.Y / 2, 0) -- hung from its top edge
	weld.Parent = p
	fallback(chest, p)
	p.Parent = h.model
	keep(h, p)
	table.insert(h.strips, { part = p, weld = weld, hem = hem, side = side })
end

local function stain(
	h: Handle,
	parent: BasePart,
	size: Vector3,
	at: CFrame,
	shade: Color3,
	scale: number,
	threshold: number,
	wedge: boolean?
)
	local p = part(h, parent, size, at, shade, scale, wedge)
	p.Transparency = 1
	table.insert(h.stains, { part = p, color = shade, threshold = threshold })
end

local function effect(
	h: Handle,
	parent: BasePart,
	role: string,
	existing: string?,
	shade: Color3,
	position: Vector3
)
	local found = if existing then parent:FindFirstChild(existing) else nil
	local emitter: ParticleEmitter
	local owned = not (found and found:IsA("ParticleEmitter"))
	if found and found:IsA("ParticleEmitter") then
		emitter = found
	else
		local attachment = Instance.new("Attachment")
		attachment.Name = "Cosmetic" .. role
		attachment.Position = position
		attachment.Parent = parent
		keep(h, attachment)
		emitter = Instance.new("ParticleEmitter")
		emitter.Name = "Cosmetic" .. role
		emitter.Texture = C.Texture
		emitter.Color = ColorSequence.new(shade)
		emitter.Lifetime = NumberRange.new(C.Lifetime * 0.6, C.Lifetime)
		emitter.Speed = NumberRange.new(0.2, 0.7)
		emitter.SpreadAngle = Vector2.new(12, 12)
		emitter.Size =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.08), NumberSequenceKeypoint.new(1, 0.5) })
		emitter.Transparency =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.65), NumberSequenceKeypoint.new(1, 1) })
		if role == "drip" then
			emitter.EmissionDirection = Enum.NormalId.Bottom
			emitter.Acceleration = Vector3.new(0, -5, 0)
			emitter.Size = NumberSequence.new(0.065)
			emitter.Transparency = NumberSequence.new(0.2, 1)
		end
		emitter.Enabled = false
		emitter.Parent = attachment
	end
	table.insert(h.effects, {
		emitter = emitter,
		enabled = emitter.Enabled,
		rate = emitter.Rate,
		color = emitter.Color,
		owned = owned,
		role = role,
	})
	if role == "drip" then
		emitter.Color = ColorSequence.new(shade)
	end
	emitter.Enabled = false
	emitter:Clear()
end

local function build(h: Handle)
	if h.built or h.destroyed then
		return
	end
	local model = h.model
	local seed = model:GetAttribute("Seed")
	local kind = model:GetAttribute("Kind")
	if typeof(seed) ~= "number" or (kind ~= "Stalker" and kind ~= "Crawler") then
		return
	end
	local head = model:FindFirstChild("Head")
	local jaw = model:FindFirstChild("Jaw")
	local chest = model:FindFirstChild("Chest")
	if
		not (
			head
			and head:IsA("BasePart")
			and jaw
			and jaw:IsA("BasePart")
			and chest
			and chest:IsA("BasePart")
		)
	then
		return
	end
	-- Existing crawler emitters can replicate after their parent parts.
	if kind == "Crawler" and (not jaw:FindFirstChild("Breath") or not h.root:FindFirstChild("Dust")) then
		return
	end
	if kind == "Stalker" and (not jaw:FindFirstChild("Drip") or not h.root:FindFirstChild("FootMist")) then
		return
	end
	h.built = true
	h.seed = seed
	local v = GrimeLevel.variation(seed)
	local bone, red, grime = color("Bone", v.tint), color("Blood", v.tint), color("Grime", v.tint)
	local front = -head.Size.Z / 2 - 0.025
	-- the Stalker's carved skull already holds its own pinprick eyes deep in the sockets
	local ownEyes = kind == "Stalker" and model:FindFirstChild("Closehead") ~= nil
	for _, side in { -1, 1 } do
		if ownEyes then
			break
		end
		local eye = part(
			h,
			head,
			Vector3.new(0.09, 0.09, 0.065),
			CFrame.new(side * head.Size.X * 0.24, head.Size.Y * 0.08, front),
			color("Eye", 1),
			v.scale
		)
		eye.Material = Enum.Material.Neon
		table.insert(h.eyes, eye)
	end
	if not ownEyes then -- the close-up Stalker head's clouded eyes give off no glow
		local light = Instance.new("PointLight")
		light.Name = "CosmeticEyeGlow"
		light.Color = color("Eye", 1)
		light.Range = C.LightRange
		light.Shadows = false
		light.Enabled = false
		light.Parent = h.eyes[1] or head
		h.light = light
	end
	for i = 1, 3 do
		stain(
			h,
			jaw,
			Vector3.new(0.12, 0.13 + i * 0.02, 0.035),
			CFrame.new((i - 2) * jaw.Size.X * 0.27, 0, -jaw.Size.Z / 2 - 0.018),
			red,
			v.scale,
			(i - 1) * 0.28
		)
	end
	for i = 1, 2 do
		stain(
			h,
			head,
			Vector3.new(0.025, 0.22, 0.035),
			CFrame.new(head.Size.X * 0.33, head.Size.Y * (0.24 + i * 0.09), front)
				* CFrame.Angles(0, 0, i * 0.4),
			color("Crack", v.tint),
			v.scale,
			0,
			true
		)
	end
	for i = 1, 6 do
		stain(
			h,
			chest,
			Vector3.new(0.48, 0.10, 0.045),
			CFrame.new(
				if i % 2 == 0 then 0.27 else -0.27,
				chest.Size.Y * (0.32 - math.ceil(i / 2) * 0.18),
				-chest.Size.Z / 2 - 0.035
			),
			grime,
			v.scale,
			(i - 1) * 0.13
		)
	end
	if kind == "Crawler" then
		-- Three reusable local flakes: no replicated debris or accumulating physics parts.
		for _ = 1, C.ShedCount do
			local flake = part(h, chest, Vector3.new(0.28, 0.45, 0.12), I, jaw.Color, v.scale, true)
			local weld = flake:FindFirstChildOfClass("WeldConstraint")
			if weld then
				weld:Destroy()
			end
			flake.Anchored = true
			flake.Transparency = 1
			table.insert(h.sheds, { part = flake, origin = chest.CFrame, cycle = -1 })
		end
		-- Local head coordinates follow its existing inverted neck; no joint edits.
		for i = 1, 6 do
			part(
				h,
				head,
				Vector3.new(0.18, 0.42 + (i % 3) * 0.08, 0.2),
				CFrame.new((i - 3.5) * 0.19, head.Size.Y * 0.39, 0.2) * CFrame.Angles(0.2, 0, (i - 3) * 0.12),
				color("Hair", v.tint),
				v.scale,
				true
			)
		end
	else
		for i = 1, 4 do
			part(
				h,
				chest,
				Vector3.new(0.19, 0.32, 0.035),
				CFrame.new(
					if i % 2 == 0 then 0.69 else -0.69,
					-chest.Size.Y * 0.30 + math.floor(i / 3) * 0.46,
					-chest.Size.Z / 2 - 0.06
				) * CFrame.Angles(0, 0, i * 0.3),
				bone,
				v.scale,
				true
			)
		end
		for _, side in { -1, 1 } do
			part(
				h,
				chest,
				Vector3.new(0.22, 0.39, 0.045),
				CFrame.new(side * 0.66, -chest.Size.Y / 2, -chest.Size.Z / 2 - 0.07),
				color("Coat", v.tint),
				v.scale,
				true
			)
		end
		local badge = part(
			h,
			chest,
			Vector3.new(0.24, 0.29, 0.055),
			CFrame.new(-0.55, 0.7, -chest.Size.Z / 2 - 0.07),
			color("Brass", v.tint),
			v.scale
		)
		badge.Material = Enum.Material.Metal
		for i = 1, 3 do
			part(
				h,
				chest,
				Vector3.new(0.08, 0.08, 0.055),
				CFrame.new(0.36, 0.55 - i * 0.3, -chest.Size.Z / 2 - 0.07),
				color("Brass", v.tint),
				v.scale
			)
		end
		part(
			h,
			chest,
			Vector3.new(0.19, 0.37, 0.03),
			CFrame.new(0.61, 0.36, -chest.Size.Z / 2 - 0.075) * CFrame.Angles(0, 0, -0.18),
			color("Paper", v.tint),
			v.scale
		)
	end
	-- One rigid accessory at the shoulder, welded only to Chest (never across joints).
	local anchor = CFrame.new(chest.Size.X / 2 + 0.03, chest.Size.Y * 0.34, 0)
	local iron = color("Iron", v.tint)
	if v.accessory == 1 then
		part(h, chest, Vector3.new(0.12, 0.72, 0.12), anchor * CFrame.Angles(0, 0, -0.5), iron, v.scale)
		part(
			h,
			chest,
			Vector3.new(0.25, 0.07, 0.20),
			anchor * CFrame.Angles(0, 0, -0.5) * CFrame.new(0, 0.38, 0),
			iron,
			v.scale
		)
	elseif v.accessory == 2 then
		for i = 1, 3 do
			part(
				h,
				chest,
				Vector3.new(0.08, 0.35, 0.08),
				anchor * CFrame.new((i - 2) * 0.16, -0.3, 0) * CFrame.Angles(0, 0, (i - 2) * 0.2),
				iron,
				v.scale
			)
		end
		part(h, chest, Vector3.new(0.44, 0.09, 0.28), anchor * CFrame.new(0, -0.51, 0), iron, v.scale)
	else
		for i = 1, 2 do -- two links: the coat strips need the third link's parts
			local link = anchor * CFrame.new(0, -i * 0.22, 0) * CFrame.Angles(0, (i % 2) * math.pi / 2, 0.25)
			for _, side in { -1, 1 } do
				part(
					h,
					chest,
					Vector3.new(0.055, 0.24, 0.055),
					link * CFrame.new(side * 0.10, 0, 0),
					iron,
					v.scale
				)
				part(
					h,
					chest,
					Vector3.new(0.20, 0.055, 0.055),
					link * CFrame.new(0, side * 0.12, 0),
					iron,
					v.scale
				)
			end
		end
	end
	if kind == "Stalker" then
		-- the coat's shredded hem: five strips round the back and sides, shown by progression
		local hemY = -chest.Size.Y / 2
		local coat = color("Coat", v.tint * 0.85)
		for i = 1, 5 do
			local x = (i - 3) * chest.Size.X * 0.22
			local z = chest.Size.Z / 2 + 0.02 - math.abs(i - 3) * 0.12
			local hem = CFrame.new(x, hemY, z) * CFrame.Angles(0, 0, (i - 3) * 0.06)
			strip(h, chest, hem, 1.1 + ((h.seed + i * 7) % 5) * 0.12, coat, v.scale, i - 3)
		end
		-- sunken sockets behind the eyes: one dark band, darker as pallor grows
		local band = part(
			h,
			head,
			Vector3.new(head.Size.X * 0.66, 0.16, 0.03),
			CFrame.new(0, head.Size.Y * 0.08, front + 0.012),
			color("Crack", 0.5),
			v.scale
		)
		band.Transparency = 1
		h.sockets = band
		for _, name in { "Head", "Jaw", "LeftHand", "RightHand", "LHand", "RHand" } do
			local skin = model:FindFirstChild(name)
			if skin and skin:IsA("BasePart") then
				table.insert(h.skin, { part = skin, color = skin.Color })
			end
		end
	end
	effect(h, jaw, "drip", "Drip", red, Vector3.new(0, -jaw.Size.Y / 2, -jaw.Size.Z / 2))
	effect(h, jaw, "breath", "Breath", color("Mist", 1), Vector3.new(0, 0, -jaw.Size.Z / 2))
	effect(h, chest, "smoke", nil, grime, Vector3.new(0, 0, -chest.Size.Z / 2))
	if kind == "Stalker" then
		-- Retire the old high-rate foot mist locally; restore it on teardown.
		effect(h, h.root, "retired", "FootMist", grime, Vector3.zero)
	end
	if kind == "Crawler" then
		effect(h, h.root, "dust", "Dust", grime, Vector3.zero)
	end
end

function Cosmetics.attach(model: Model, root: BasePart): Handle
	local h: Handle = {
		model = model,
		root = root,
		objects = {},
		connections = {},
		stains = {},
		effects = {},
		eyes = {},
		sheds = {},
		strips = {},
		skin = {},
		sockets = nil,
		light = nil,
		built = false,
		destroyed = false,
		near = false,
		grime = -1,
		seed = 0,
		parts = 0,
	}
	local function retry()
		build(h)
	end
	table.insert(h.connections, model.DescendantAdded:Connect(retry))
	table.insert(h.connections, model:GetAttributeChangedSignal("Seed"):Connect(retry))
	table.insert(h.connections, model:GetAttributeChangedSignal("Kind"):Connect(retry))
	build(h)
	return h
end

function Cosmetics.update(h: Handle, position: Vector3?, grime: number, state: string, speed: number)
	if not h.built or h.destroyed then
		return
	end
	local near = position ~= nil and (h.root.Position - position).Magnitude <= C.Distance
	if grime ~= h.grime then
		h.grime = grime
		for _, s in h.stains do
			s.part.Color = s.color:Lerp(Color3.new(0, 0, 0), grime * 0.25)
			s.part.Transparency = if grime < s.threshold then 1 else 0.8 - grime * 0.65
		end
		-- pallor: skin toward Bone, the sockets darkening
		local bone = color("Bone", 1)
		for _, skin in h.skin do
			skin.part.Color = skin.color:Lerp(bone, grime * 0.6)
		end
		if h.sockets then
			h.sockets.Transparency = 1 - grime * 0.85
		end
		local counts = Tuning.HollowMotion.StripCount
		local shown = counts[1] + math.floor((counts[2] - counts[1]) * grime + 0.5)
		for i, entry in h.strips do
			-- the middle strips first, then the outer ones
			local order = ({ 3, 2, 4, 1, 5 })[i] or i
			entry.part.Transparency = if order <= shown then 0 else 1
		end
	end
	if near and #h.strips > 0 then
		-- the strips trail behind its speed and stir in the wind
		local velocity = h.root.AssemblyLinearVelocity
		local forward = velocity:Dot(h.root.CFrame.LookVector)
		local trail = -math.clamp(forward * 0.035, -0.3, 1.0)
		local t = os.clock()
		for i, entry in h.strips do
			local gust = math.sin(t * 2.3 + i * 1.7 + h.seed) * 0.12 + math.sin(t * 5.1 + i) * 0.05
			entry.weld.C0 = entry.hem * CFrame.Angles(trail + gust, 0, entry.side * 0.05 + gust * 0.5)
		end
	end
	local now = os.clock()
	for i, shed in h.sheds do
		local t = now + i * C.ShedPeriod / C.ShedCount + h.seed % 7
		local cycle = math.floor(t / C.ShedPeriod)
		local age = t % C.ShedPeriod
		if cycle ~= shed.cycle then
			shed.cycle = cycle
			shed.origin = h.root.CFrame * CFrame.new((i - 2) * 0.6, 0.8, 0)
		end
		shed.part.Transparency = if near and age < C.ShedFall then age / C.ShedFall else 1
		shed.part.CFrame = (shed.origin + Vector3.new(0, -C.ShedDrop * (age / C.ShedFall) ^ 2, 0))
			* CFrame.Angles(age * 2, age, 0)
	end
	local alert = state == "Hunt" or state == "Windup" or state == "Grab" or state == "Recover"
	if h.light then
		h.light.Enabled = near
		-- a missed Downed rescue flares them past the hunting glow
		h.light.Brightness = if h.model:GetAttribute("DownedMiss")
			then math.max(C.EyeAlert * 1.6, 1)
			elseif alert then C.EyeAlert
			else C.EyeDim
	end
	for _, eye in h.eyes do
		eye.Transparency = if alert then 0 else 0.55
	end
	for _, e in h.effects do
		local rate = if e.role == "retired"
			then 0
			elseif e.role == "drip" then C.DripClean + (C.DripDirty - C.DripClean) * grime
			elseif e.role == "dust" then (if speed > C.DustSpeed then C.DustRate else 0)
			elseif e.role == "breath" then C.BreathRate
			else C.SmokeRate
		e.emitter.Rate = if near then rate else 0
		e.emitter.Enabled = near and rate > 0
		if not near and h.near then
			e.emitter:Clear()
		end
	end
	h.near = near
end

function Cosmetics.offsets(
	h: Handle,
	clock: number,
	state: string,
	speed: number,
	stunned: boolean
): (CFrame, CFrame)
	if not h.built or not h.near or state ~= "Prowl" or speed > C.IdleSpeed or stunned then
		return I, I
	end
	local step = (clock / C.StepTime + h.seed) % 19
	local pulse = if step < 3 then math.sin(math.pi * step / 3) else 0
	return CFrame.Angles(pulse * C.NeckAngle, pulse * C.NeckAngle, 0),
		CFrame.Angles(math.abs(pulse) * C.JawAngle, 0, 0)
end

function Cosmetics.destroy(h: Handle)
	if h.destroyed then
		return
	end
	h.destroyed = true
	for _, connection in h.connections do
		connection:Disconnect()
	end
	for _, e in h.effects do
		if not e.owned and e.emitter.Parent then
			e.emitter.Enabled = e.enabled
			e.emitter.Rate = e.rate
			e.emitter.Color = e.color
		end
	end
	for _, object in h.objects do
		object:Destroy()
	end
end

return Cosmetics

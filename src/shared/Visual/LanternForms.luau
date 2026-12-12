--!strict
--[[
	The remade lanterns (Tuning.LanternForms). Each look's `form` is a real lamp with its own
	outline, so a crew can tell one lantern from another at a glance, lit or not:

	  Hand     the brakeman's hand lamp: wire bail and wooden grip, vented cap, guarded glass
	  Signal   the signalman's lamp: a squat drum with one thick bull's-eye lens in front
	  Safety   the stoker's safety lamp: a gauze chimney over a short glass and a brass pot
	  Pierced  a hexagonal lantern in gilt filigree under a dome and finial
	  Hooded   a tall square lantern under a stepped hood, cut glass on each face
	  Globe    a glass globe in a gilt cage under a crown gallery
	  TwinTube a pear-shaped globe between two curved air tubes over a broad shallow oil tank
	  Roundhouse a low oval oil reservoir with a forward spout, a small hooded chimney, a D handle behind

	Every form keeps what the game reads off a lantern: a Handle (the primary part, at `frame`),
	a glass Lens carrying the one PointLight "Glow" (CosmeticMotion flickers it by the Lens's
	FlickerSpeed and FlickerAmount; VisibilityController keeps its reach on the floor) and a Flame,
	both cycling CycleA/CycleB where the look has `light2`. Glass and light stay flame colours.

	Once a form's mesh is uploaded (Config/LanternMeshes, tools/lanterns/build.py), it replaces the metal
	and wood parts after it loads; the glass, light and flame stay these parts either way.
]]

local Kit = require(script.Parent.Kit)
local LanternMeshes = require(script.Parent.Parent.Config.LanternMeshes)
local Tuning = require(script.Parent.Parent.Config.Tuning)
local Safe = require(script.Parent.Parent.Util.Safe)

local LanternForms = {}

local METAL = { material = Enum.Material.Metal }
local WOOD_GRIP = Color3.fromRGB(74, 48, 30)

type Build = {
	model: Model,
	frame: CFrame,
	body: Color3,
	trim: Color3,
	look: { [string]: any },
}

-- an upright drum or disc centred `y` below the handle
local function drum(b: Build, y: number, diameter: number, height: number, color: Color3?): BasePart
	return Kit.post(b.model, height, diameter, b.frame * CFrame.new(0, y, 0), color or b.body, METAL)
end

-- `count` upright rods round the axis, `radius` out, from `top` down to `bottom`
local function rods(
	b: Build,
	count: number,
	radius: number,
	top: number,
	bottom: number,
	thick: number,
	color: Color3,
	turn: number?
)
	for i = 1, count do
		local a = (i - 1) * math.pi * 2 / count + (turn or 0)
		Kit.block(
			b.model,
			Vector3.new(thick, top - bottom, thick),
			b.frame
				* CFrame.new(math.cos(a) * radius, (top + bottom) / 2, math.sin(a) * radius)
				* CFrame.Angles(0, -a, 0),
			color,
			METAL
		)
	end
end

-- a carrying bar across the top: the part the hand (and the hip attachment) holds
local function grip(b: Build, length: number, diameter: number, color: Color3, wood: boolean?): BasePart
	local handle = Kit.cylinder(
		b.model,
		length,
		diameter,
		b.frame,
		color,
		{ material = if wood then Enum.Material.Wood else Enum.Material.Metal }
	)
	handle.Name = "Handle"
	return handle
end

-- a wire bail: a half-ellipse of short links from one side of the cap, over the grip, to the other
local function bail(b: Build, halfWidth: number, foot: number, rise: number, thick: number)
	local links = 7
	local last: Vector3? = nil
	for i = 0, links do
		local t = math.pi * i / links
		local point = (b.frame * CFrame.new(math.cos(t) * halfWidth, foot + math.sin(t) * rise, 0)).Position
		if last then
			local length = (point - last).Magnitude
			Kit.block(
				b.model,
				Vector3.new(thick, thick, length + thick),
				Kit.between(last, point),
				b.body,
				METAL
			)
		end
		last = point
	end
end

local function cycle(part: BasePart, look: { [string]: any })
	if look.light2 then
		part:SetAttribute("CycleA", Kit.rgb(look.light))
		part:SetAttribute("CycleB", Kit.rgb(look.light2))
	end
end

-- marks `part` as the lens and hangs the lantern's one light in it
local function lens(b: Build, part: BasePart, speed: number, amount: number, transparency: number?)
	part.Name = "Lens"
	part.Color = Kit.rgb(b.look.glass)
	part.Material = Enum.Material.Glass
	part.Transparency = transparency or 0.32
	part:SetAttribute("FlickerSpeed", speed)
	part:SetAttribute("FlickerAmount", amount)
	local lamp = Tuning.CarriedLantern
	local glow = if typeof(b.look.glow) == "number" then math.max(b.look.glow, 1) else 1
	Kit.pointLight(part, Kit.rgb(b.look.light), lamp.LightBrightness * glow, Tuning.Visibility.Radius, false).Name =
		"Glow"
	cycle(part, b.look)
end

local function flame(b: Build, at: CFrame, height: number)
	local part = Kit.ball(b.model, 0.16, at, Kit.rgb(b.look.light), { material = Enum.Material.Neon })
	part.Name = "Flame"
	part.Size = Vector3.new(0.12, height, 0.12)
	cycle(part, b.look)
	-- the wick's brass collar under it
	Kit.post(b.model, 0.06, 0.12, at * CFrame.new(0, -height / 2 - 0.03, 0), b.trim, METAL)
end

local builders: { [string]: (b: Build) -> () } = {}

-- The brakeman's hand lamp: the plain railway issue, taller than it is wide.
builders.Hand = function(b: Build)
	grip(b, 0.34, 0.11, WOOD_GRIP, true)
	bail(b, 0.3, -0.5, 0.5, 0.035)
	drum(b, -0.3, 0.14, 0.12) -- vent hat
	drum(b, -0.38, 0.24, 0.06, b.trim)
	drum(b, -0.435, 0.5, 0.07)
	drum(b, -0.51, 0.74, 0.07)
	lens(b, drum(b, -0.86, 0.6, 0.62), 5, 0.08)
	rods(b, 4, 0.34, -0.55, -1.17, 0.04, b.body, math.pi / 4)
	drum(b, -1.18, 0.74, 0.04)
	drum(b, -1.3, 0.7, 0.22) -- the oil fount
	drum(b, -1.43, 0.78, 0.05, b.trim)
	flame(b, b.frame * CFrame.new(0, -0.9, 0), 0.3)
end

-- The signalman's lamp: a japanned drum, one thick lens in front, a chimney hat and a back strap.
builders.Signal = function(b: Build)
	grip(b, 0.32, 0.1, WOOD_GRIP, true)
	for _, side in { -1, 1 } do
		Kit.block(
			b.model,
			Vector3.new(0.05, 0.42, 0.05),
			b.frame * CFrame.new(side * 0.15, -0.25, 0),
			b.body,
			METAL
		)
	end
	drum(b, -0.3, 0.26, 0.05, b.trim)
	drum(b, -0.36, 0.15, 0.12) -- chimney
	drum(b, -0.47, 0.8, 0.05)
	drum(b, -0.85, 0.76, 0.72) -- the drum
	drum(b, -1.23, 0.82, 0.05)
	local face = b.frame * CFrame.new(0, -0.85, -0.37)
	Kit.cylinder(b.model, 0.06, 0.56, face * Kit.angles(0, 90, 0), b.trim, METAL) -- the bezel
	local glass = Kit.ball(b.model, 0.44, face * CFrame.new(0, 0, 0.07), b.body)
	lens(b, glass, 3, 0.04, 0.18)
	-- the colour-slide lever on its side, brass knob
	Kit.block(b.model, Vector3.new(0.06, 0.06, 0.3), b.frame * CFrame.new(0.4, -0.7, -0.05), b.body, METAL)
	Kit.ball(b.model, 0.09, b.frame * CFrame.new(0.42, -0.7, -0.22), b.trim, METAL)
	flame(b, b.frame * CFrame.new(0, -0.86, -0.12), 0.24)
end

-- The stoker's safety lamp: narrow, a gauze chimney over a short glass, brass pillars and pot.
builders.Safety = function(b: Build)
	grip(b, 0.26, 0.08, b.trim)
	Kit.post(b.model, 0.2, 0.06, b.frame * CFrame.new(0, -0.12, 0), b.trim, METAL)
	drum(b, -0.25, 0.3, 0.06, b.trim)
	drum(b, -0.3, 0.42, 0.06, b.trim)
	local gauze = drum(b, -0.55, 0.34, 0.42)
	gauze.Material = Enum.Material.Fabric
	gauze.Transparency = 0.2
	drum(b, -0.78, 0.48, 0.05, b.trim)
	lens(b, drum(b, -0.98, 0.4, 0.34), 12, 0.2)
	rods(b, 4, 0.23, -0.33, -1.16, 0.05, b.trim)
	drum(b, -1.18, 0.5, 0.05, b.trim)
	drum(b, -1.32, 0.5, 0.26, b.trim) -- the oil pot
	drum(b, -1.465, 0.56, 0.04, b.body)
	flame(b, b.frame * CFrame.new(0, -1.0, 0), 0.26)
end

-- A collector's lantern: six gilt corner posts and lozenges round the glass, dome and finial.
builders.Pierced = function(b: Build)
	grip(b, 0.26, 0.09, b.trim)
	Kit.ball(b.model, 0.12, b.frame * CFrame.new(0, -0.1, 0), b.trim, METAL) -- finial
	drum(b, -0.17, 0.08, 0.1, b.trim)
	Kit.ball(b.model, 0.6, b.frame * CFrame.new(0, -0.48, 0), b.trim, METAL) -- the dome over...
	drum(b, -0.5, 0.74, 0.06) -- ...its rim
	lens(b, drum(b, -0.86, 0.6, 0.62), 5, 0.08)
	rods(b, 6, 0.31, -0.53, -1.19, 0.05, b.trim)
	for i = 1, 6 do
		local a = (i - 0.5) * math.pi / 3
		for _, y in { -0.66, -1.06 } do
			Kit.block(
				b.model,
				Vector3.new(0.09, 0.09, 0.02),
				b.frame
					* CFrame.new(math.cos(a) * 0.31, y, math.sin(a) * 0.31)
					* CFrame.Angles(0, -a + math.pi / 2, 0)
					* Kit.angles(0, 0, 45),
				b.trim,
				METAL
			)
		end
	end
	drum(b, -1.195, 0.74, 0.06)
	drum(b, -1.28, 0.56, 0.1, b.trim)
	for i = 1, 3 do
		local a = i * math.pi * 2 / 3
		Kit.ball(
			b.model,
			0.1,
			b.frame * CFrame.new(math.cos(a) * 0.22, -1.36, math.sin(a) * 0.22),
			b.trim,
			METAL
		)
	end
	flame(b, b.frame * CFrame.new(0, -0.9, 0), 0.3)
end

-- A tall square lantern turned corner-on, under a stepped hood; a cut-glass strip on each face.
builders.Hooded = function(b: Build)
	local diamond = Kit.angles(0, 45, 0)
	grip(b, 0.24, 0.08, b.trim)
	Kit.post(b.model, 0.1, 0.05, b.frame * CFrame.new(0, -0.07, 0), b.trim, METAL) -- hanger: grip to hood
	drum(b, -0.14, 0.1, 0.14)
	for step, size in { 0.18, 0.32, 0.46, 0.62 } do
		Kit.block(
			b.model,
			Vector3.new(size, 0.07, size),
			b.frame * CFrame.new(0, -0.2 - step * 0.065, 0) * diamond,
			if step % 2 == 0 then b.trim else b.body,
			METAL
		)
	end
	local glass =
		Kit.block(b.model, Vector3.new(0.5, 0.86, 0.5), b.frame * CFrame.new(0, -0.94, 0) * diamond, b.body)
	lens(b, glass, 2, 0.08)
	for i = 1, 4 do
		local a = (i - 1) * math.pi / 2
		local corner = CFrame.new(math.cos(a) * 0.355, -0.94, math.sin(a) * 0.355)
		Kit.block(b.model, Vector3.new(0.06, 0.94, 0.06), b.frame * corner * diamond, b.body, METAL)
		-- a cut-glass prism down the middle of each face, standing proud of it
		local mid = (i - 0.5) * math.pi / 2
		local prism = Kit.block(
			b.model,
			Vector3.new(0.12, 0.78, 0.03),
			b.frame
				* CFrame.new(math.cos(mid) * 0.265, -0.94, math.sin(mid) * 0.265)
				* CFrame.Angles(0, -mid + math.pi / 2, 0),
			Kit.rgb(b.look.glass),
			{ material = Enum.Material.Glass, transparency = 0.2 }
		)
		prism.Reflectance = 0.2
	end
	Kit.block(
		b.model,
		Vector3.new(0.64, 0.07, 0.64),
		b.frame * CFrame.new(0, -1.41, 0) * diamond,
		b.trim,
		METAL
	)
	Kit.block(
		b.model,
		Vector3.new(0.54, 0.12, 0.54),
		b.frame * CFrame.new(0, -1.5, 0) * diamond,
		b.body,
		METAL
	)
	flame(b, b.frame * CFrame.new(0, -0.98, 0), 0.34)
end

-- A glass globe in a gilt cage: a crown gallery above it, a black enamel band below.
builders.Globe = function(b: Build)
	grip(b, 0.28, 0.09, b.trim)
	Kit.post(b.model, 0.17, 0.06, b.frame * CFrame.new(0, -0.1, 0), b.trim, METAL) -- stem: grip to gallery
	drum(b, -0.2, 0.4, 0.1, b.trim)
	drum(b, -0.3, 0.64, 0.06, b.trim)
	for i = 1, 5 do
		local a = i * math.pi * 2 / 5
		Kit.ball(
			b.model,
			0.1,
			b.frame * CFrame.new(math.cos(a) * 0.3, -0.22, math.sin(a) * 0.3),
			b.trim,
			METAL
		)
	end
	local globe = Kit.ball(b.model, 0.78, b.frame * CFrame.new(0, -0.74, 0), b.body)
	lens(b, globe, 5, 0.06, 0.28)
	-- the cage: six bent bars hugging the globe from a ring above it to a ring below
	drum(b, -0.42, 0.5, 0.04, b.trim)
	drum(b, -1.075, 0.5, 0.04, b.trim)
	for i = 1, 6 do
		local a = (i - 1) * math.pi / 3
		local function at(radius: number, y: number): Vector3
			return (b.frame * CFrame.new(math.cos(a) * radius, y, math.sin(a) * radius)).Position
		end
		local top, waist, bottom = at(0.24, -0.42), at(0.415, -0.74), at(0.24, -1.075)
		for _, span in { { top, waist }, { waist, bottom } } do
			local length = (span[2] - span[1]).Magnitude
			Kit.block(
				b.model,
				Vector3.new(0.04, 0.04, length + 0.03),
				Kit.between(span[1], span[2]),
				b.trim,
				METAL
			)
		end
	end
	drum(b, -1.16, 0.46, 0.1, b.trim)
	drum(b, -1.255, 0.56, 0.08, b.body)
	drum(b, -1.325, 0.64, 0.05, b.trim)
	flame(b, b.frame * CFrame.new(0, -0.78, 0), 0.3)
end

builders.TwinTube = function(b: Build)
	grip(b, 0.26, 0.084, WOOD_GRIP, true)
	bail(b, 0.24, -0.34, 0.34, 0.03)
	drum(b, -0.34, 0.4, 0.12, b.body) -- the vent cap
	Kit.block(b.model, Vector3.new(0.8, 0.04, 0.07), b.frame * CFrame.new(0, -0.385, 0), b.body, METAL)
	for _, side in { 1, -1 } do
		Kit.post(b.model, 0.62, 0.09, b.frame * CFrame.new(side * 0.43, -0.72, 0), b.body, METAL)
		for _, y in { -0.62, -0.88 } do
			Kit.post(b.model, 0.025, 0.11, b.frame * CFrame.new(side * 0.43, y, 0), b.trim, METAL)
		end
	end
	local globe = Kit.ball(b.model, 0.5, b.frame * CFrame.new(0, -0.76, 0), b.body)
	lens(b, globe, 5, 0.06, 0.3)
	drum(b, -1.08, 0.96, 0.18, b.body) -- the oil tank
	Kit.post(b.model, 0.03, 0.97, b.frame * CFrame.new(0, -1.14, 0), b.trim, METAL)
	flame(b, b.frame * CFrame.new(0, -0.82, 0), 0.26)
end

builders.Roundhouse = function(b: Build)
	local k = 1.3 -- built a size up so it reads beside the taller lamps
	grip(b, 0.12 * k, 0.06 * k, b.trim)
	-- the D handle: up the back from the reservoir, then forward over the top to the grip
	Kit.post(b.model, 0.6 * k, 0.04 * k, b.frame * CFrame.new(0, -0.3 * k, 0.36 * k), b.trim, METAL)
	Kit.block(
		b.model,
		Vector3.new(0.04 * k, 0.04 * k, 0.4 * k),
		b.frame * CFrame.new(0, 0, 0.18 * k),
		b.trim,
		METAL
	)
	Kit.post(b.model, 0.04 * k, 0.38 * k, b.frame * CFrame.new(0, -0.25 * k, 0.08 * k), b.body, METAL) -- the hood
	local chimney =
		Kit.post(b.model, 0.22 * k, 0.24 * k, b.frame * CFrame.new(0, -0.38 * k, 0.08 * k), b.body)
	lens(b, chimney, 6, 0.08, 0.3)
	Kit.post(b.model, 0.24 * k, 0.7 * k, b.frame * CFrame.new(0, -0.62 * k, 0.08 * k), b.body, METAL) -- the reservoir
	Kit.block(
		b.model,
		Vector3.new(0.08 * k, 0.08 * k, 0.3 * k),
		b.frame * CFrame.new(0, -0.56 * k, -0.4 * k) * CFrame.Angles(math.rad(20), 0, 0),
		b.body,
		METAL
	) -- the spout
	flame(b, b.frame * CFrame.new(0, -0.41 * k, 0.08 * k), 0.16 * k)
end

-- Meshes (Config/LanternMeshes): one loaded copy per form, and the forms whose load failed. The parts stay
-- until a copy arrives, and stay for good when there is no id, no AssetService (a headless build) or no load.
local templates: { [string]: MeshPart } = {}
local failed: { [string]: boolean } = {}
local loading: { [string]: boolean } = {}
-- the forms' SurfaceAppearances (colour, roughness and metal maps), when the place has them
local looks = script.Parent:FindFirstChild("LanternLooks")

local function template(service: AssetService, form: string, id: number): MeshPart?
	while loading[form] do
		task.wait()
	end
	if failed[form] or templates[form] then
		return templates[form]
	end
	loading[form] = true
	local ok, made = Safe.retry(3, function(): any
		return service:CreateMeshPartAsync(Content.fromAssetId(id))
	end)
	loading[form] = nil
	if ok and made then
		templates[form] = made :: MeshPart
		return made :: MeshPart
	end
	warn(`LanternForms: {form} mesh ({id}) did not load: {made}`)
	failed[form] = true
	return nil
end

-- Swaps the part build's metal and wood for the form's mesh, welded to the Handle. The glass and the
-- flame (Lens with its Glow, Flame, the Hooded prisms) stay parts; the Handle stays the primary part.
local function dress(model: Model, form: string)
	local piece = LanternMeshes[form]
	local id = piece and piece.mesh
	if id == nil or failed[form] then
		return
	end
	local found, service = pcall(game.GetService, game, "AssetService")
	if not found or service == nil then
		return
	end
	task.spawn(function()
		local source = template(service :: AssetService, form, id)
		local handle = model.PrimaryPart
		if source == nil or handle == nil then
			return
		end
		local part = source:Clone()
		part.Name = "Body"
		part.Size = Vector3.new(piece.size[1], piece.size[2], piece.size[3])
		part.Color = Color3.new(1, 1, 1)
		part.Massless = true
		part.Anchored = false
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		local look = looks and looks:FindFirstChild(form)
		if look then
			part.TextureID = ""
			look:Clone().Parent = part
		else
			part.TextureID = if piece.texture then `rbxassetid://{piece.texture}` else ""
		end
		local offset = CFrame.new(piece.center[1], piece.center[2], piece.center[3])
		part.CFrame = handle.CFrame * offset
		local weld = Instance.new("Weld")
		weld.Part0 = handle
		weld.Part1 = part
		weld.C0 = offset
		weld.Parent = part
		-- the lantern may have been taken off (or the preview closed) while the mesh loaded
		if not pcall(function()
			part.Parent = model
		end) then
			part:Destroy()
			return
		end
		for _, other in model:GetDescendants() do
			if other:IsA("BasePart") and other ~= part then
				if other.Material ~= Enum.Material.Glass and other.Material ~= Enum.Material.Neon then
					other.Transparency = 1
				end
			end
		end
	end)
end

-- True when `look` names a form this module builds.
function LanternForms.has(look: { [string]: any }): boolean
	return typeof(look.form) == "string" and builders[look.form] ~= nil
end

-- The lantern for `look`, its handle at `frame`; parts are left for CosmeticModels to finish.
function LanternForms.build(look: { [string]: any }, frame: CFrame): Model
	local model = Kit.model("Lantern")
	local build: Build = {
		model = model,
		frame = frame,
		body = Kit.rgb(look.body),
		trim = Kit.rgb(look.trim or look.body),
		look = look,
	}
	builders[look.form](build)
	model.PrimaryPart = model:FindFirstChild("Handle") :: BasePart
	dress(model, look.form)
	return model
end

return table.freeze(LanternForms)

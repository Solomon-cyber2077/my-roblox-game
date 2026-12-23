--!strict
--[[
	Dresses a freshly built primitive train in its Blender exterior (docs/train-exterior).

	The meshes are uploaded once and listed in Config/TrainShell: per car a shell, gilt trim,
	roof, door-lamp glass and name board, plus a shared kit (door leaves, bogie, wheel). Plugins
	cannot write MeshId, so the meshes are made here from their ids (AssetService) and their
	textures come from SurfaceAppearance templates synced by Rojo (src/server/TrainLooks.model.json).

	The primitives stay the train's body: anything a player stands on or walks into keeps its
	collision and is only made invisible where a mesh now covers it. Purely decorative primitives
	that a mesh replaces are moved to ServerStorage.TrainExteriorArchive (so they can be looked
	at, and cost nothing on clients). Kit pieces go on the CFrame of the primitive they stand in
	for and take over its animation attributes (DoorSlide, WheelRadius, WheelPivot), so
	TrainVisualsController animates them unchanged. Livery attributes (Body, Trim, Roof, Accent,
	Lamp) go on the meshes too, so TrainBuilder.applyLivery still repaints them.

	If any mesh fails to load the train is left as it was; headless (the Lune audit) this does
	nothing.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Safe = require(ReplicatedStorage.Shared.Util.Safe)
local Config = require(ReplicatedStorage.Shared.Config.TrainShell)
local Kit = require(ReplicatedStorage.Shared.Visual.Kit)
local CrestArt = require(script.Parent.CrestArt)
local TrainTextures = require(script.Parent.TrainTextures)

local TrainShell = {}

-- parts of the primitive train that something else finds by name or attribute
local KEEP_NAMES = {
	DoorBlocker = true,
	GraspRail = true, -- the railing grasp's handholds (Services/GraspService)
	Seat = true,
	ChimneyTop = true,
	SteamVent = true,
	Firebox = true,
	FireFlame = true,
	StoveGlow = true,
	LanternFlame = true,
	MastLamp = true,
	SignalMast = true,
}
local KEEP_ATTRIBUTES = { "BreachAnchor", "CoalTier", "CrankRadius" }
local MOVED = { "DoorSlide", "WheelRadius", "WheelPivot" }
local WALL_OUT = 6.45 -- a part wholly beyond this |z| is outside the side walls, under the skin
local WALL_FACE, WALL_IN = 6.56, 5.95 -- a side wall: outer face up to the skin, inner face clear of the lining
local UNDER = -2.3 -- a part wholly below this is bogie: its frames and bolster
local GLASS_IN = 0.13 -- door glass moves this far in, into the new leaf's glazing slit
local LAMP = Color3.fromRGB(255, 206, 150)
local TEAK = Vector3.new(0.7, 2.5, 2.5) -- a Mansell wheel's teak centre, inside its tyre
local RETIRE_EPS = 0.02 -- an engine's retire list matches a primitive's centre and size this closely
local DRIVER_RADIUS = 2 -- a WheelRadius above this is a driving wheel, not a bogie's
-- Window glazing in the carved cars (tools/trainshell/carriage2.py: WIN_*, teak glazing at |z| 6.36-6.46)
local PANE = Vector3.new(3.6, 3.6, 0.15) -- the primitive window glass
local PANE_OUT = 6.475 -- the glass moves out here: past the teak, its edges buried in the skin
local CAB_PANE_OUT = 6.45 -- the cab's far window glass: behind engine2.py's teak frame and mullion (6.3-6.42)
local CREST_OUT = 6.54 -- the crest's face, just proud of its panel's bead
local WIN_W, WIN_SILL, WIN_SPRING = 3.36, 3.5, 6.15
local BAR_Z, BAR_T = 6.29, 0.07 -- iron glazing bars on the inside, clear of the haze (6.335) and curtains (6.23)
local BAR_IRON = Color3.fromRGB(66, 66, 70)
-- every carved car has arched windows (their Haze and Glow pieces share one window band)
-- the fanlight glow (Glow, 0.65 high) lies at |z| 6.33-6.345, in front of its lead cames (6.34-6.36):
-- stretched across the car it sits behind them, so the leading reads from inside
local FANLIGHT_H, FANLIGHT_STRETCH = 0.65, 6.365 / 6.33

local templates: { [number]: MeshPart } = {}

local function loadTemplates(ids: { number }): boolean
	local AssetService = game:GetService("AssetService")
	local pending, failed = 0, false
	for _, id in ids do
		if not templates[id] then
			pending += 1
			task.spawn(function()
				local ok, part = Safe.retry(3, function()
					return AssetService:CreateMeshPartAsync(Content.fromAssetId(id), {
						CollisionFidelity = Enum.CollisionFidelity.Box,
						RenderFidelity = Enum.RenderFidelity.Automatic,
					})
				end)
				if ok and part then
					templates[id] = part
				else
					warn(`[TrainShell] mesh {id} did not load: {part}`)
					failed = true
				end
				pending -= 1
			end)
		end
	end
	while pending > 0 do
		task.wait()
	end
	return not failed
end

local function v3(t: { number }): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function place(id: number, cframe: CFrame, size: { number }, parent: Instance): MeshPart
	local part = templates[id]:Clone()
	part.Size = v3(size)
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CollisionGroup = "Train"
	part.Parent = parent
	return part
end

local function look(looks: Instance, name: string?, part: MeshPart)
	local template = if name then looks:FindFirstChild(name) else nil
	if template then
		template:Clone().Parent = part
	end
end

local function kept(part: BasePart): boolean
	if KEEP_NAMES[part.Name] or string.sub(part.Name, 1, 7) == "Breach_" then
		return true
	end
	for _, attr in KEEP_ATTRIBUTES do
		if part:GetAttribute(attr) ~= nil then
			return true
		end
	end
	return false
end

-- Moves a decorative primitive out of the train, or hides one that still has a job (collision).
local function retire(part: BasePart, archive: Folder)
	if part.CanCollide then
		part.Transparency = 1
		part.CastShadow = false
		for _, child: Instance in part:GetChildren() do
			if child:IsA("SurfaceGui") or child:IsA("Decal") or child:IsA("Texture") then
				(child :: Instance).Parent = archive
			end
		end
	else
		for _, attr in MOVED do
			part:SetAttribute(attr, nil)
		end
		part.Parent = archive
	end
end

-- Is this primitive (centre cf, size) in an engine car's retire list?
local function listed(list: { { number } }, cf: CFrame, size: Vector3): boolean
	for _, r in list do
		if
			math.abs(cf.X - r[1]) < RETIRE_EPS
			and math.abs(cf.Y - r[2]) < RETIRE_EPS
			and math.abs(cf.Z - r[3]) < RETIRE_EPS
			and math.abs(size.X - r[4]) < RETIRE_EPS
			and math.abs(size.Y - r[5]) < RETIRE_EPS
			and math.abs(size.Z - r[6]) < RETIRE_EPS
		then
			return true
		end
	end
	return false
end

-- The first colour a car's primitives wear in each livery role (what applyLivery last set).
local function liveryColors(parts: { BasePart }): { [string]: Color3 }
	local colors = {}
	for _, part in parts do
		local role = part:GetAttribute("Livery")
		if type(role) == "string" and colors[role] == nil then
			colors[role] = part.Color
		end
	end
	return colors
end

-- A kit piece on the primitive it stands in for, taking over its animation attributes.
local function kitOn(
	name: string,
	part: BasePart,
	looks: Instance,
	folder: Instance,
	scale: number?
): MeshPart
	local kit = Config.Kit[name]
	local k = scale or 1
	local at = if scale then CFrame.new(part.Position) else part.CFrame
	local piece = place(kit.mesh, at * CFrame.new((v3(kit.center) - v3(kit.anchor)) * k), {
		kit.size[1] * k,
		kit.size[2] * k,
		kit.size[3] * k,
	}, folder)
	piece.Name = name
	piece.Color = if kit.color
		then Color3.new(kit.color[1], kit.color[2], kit.color[3])
		else Color3.new(1, 1, 1)
	if string.sub(name, 1, 10) == "DriveWheel" and TrainTextures.enginePaint() then
		-- British paint: the wheel centres in the livery's Body colour (applyLivery repaints them)
		piece:SetAttribute("Livery", "Body")
		piece.Color = Color3.fromRGB(60, 33, 28)
	end
	for _, attr in { "WheelRadius", "WheelPivot", "CrankRadius", "CrankPhase", "CoalTier" } do
		piece:SetAttribute(attr, part:GetAttribute(attr))
	end
	look(looks, kit.look or Config.KitLook, piece)
	return piece
end

-- The engine and her tender (Config `engine` cars): the kit's driving wheels, coupling rods and coal
-- go on the primitives that carry WheelRadius, CrankRadius and CoalTier; the rest of the dressing
-- retires exactly the primitives in the car's list. Returns false for parts the carriage rules
-- still handle (door panels, the bogies, the cab window glass).
local function dressEngine(
	part: BasePart,
	cf: CFrame,
	car: Config.Car,
	looks: Instance,
	folder: Instance,
	archive: Folder
): boolean
	-- (until the kit has a piece uploaded, the primitive it would replace stays as it is)
	local radius = part:GetAttribute("WheelRadius") :: number?
	if radius and (part:GetAttribute("WheelPivot") ~= nil or radius > DRIVER_RADIUS) then
		if Config.Kit.DriveWheelP then
			if part:GetAttribute("WheelPivot") == nil then
				kitOn(if cf.Z > 0 then "DriveWheelP" else "DriveWheelN", part, looks, folder)
			end
			retire(part, archive) -- spokes and balance weights too: the kit's driving wheel has its own
		end
		return true
	elseif part:GetAttribute("CrankRadius") ~= nil then
		if Config.Kit.RodP then
			kitOn(if cf.Z > 0 then "RodP" else "RodN", part, looks, folder).CastShadow = false
			retire(part, archive)
		end
		return true
	elseif part:GetAttribute("CoalTier") ~= nil then
		if Config.Kit.CoalLump then
			local heap = kitOn("CoalLump", part, looks, folder, part.Size.X)
			heap.Transparency = part.Transparency
			heap.CastShadow = false
			retire(part, archive)
		end
		return true
	elseif part.Name == "DoorPanel" or radius then
		return false
	end
	if car.retire and listed(car.retire, cf, part.Size) then
		if kept(part) and not part.CanCollide then
			part.Transparency = 1 -- found by name (it keeps its job), only its look goes
		else
			retire(part, archive)
		end
		return true
	end
	return false
end

--[[
	The inner face of a door leaf: the meshes are modelled from outside and their backs read as a
	flat board, so each leaf gets a ledged-and-braced back to match its face: three battens and a
	brace in a darker shade of the leaf, a brass pull at the meeting edge, a brass kick plate and,
	as Detail (gone under Performance), an iron frame round the glazing and the pull's mounts.
	Every piece carries the leaf's DoorSlide, so it slides with it (TrainVisualsController).
]]
local INSIDE_BRASS = Color3.fromRGB(150, 120, 74)
local INSIDE_IRON = Color3.fromRGB(46, 44, 42)

--[[
	The cornice under a carriage's roof: the shell's baked maps streak the band just below the
	eave, so it is covered along each side by a varnished fascia in the body colour, a gilt bead
	along its foot and a dark drip cap over it.
]]
local CORNICE_GILT = Color3.fromRGB(172, 138, 80)
local CORNICE_CAP = Color3.fromRGB(34, 32, 32)
local CORNICE = { low = 9.04, high = 9.7, face = 6.88 } -- the band (y) and the shell's outer face (|z|)
-- Iron bars on the inside of a carved window, over its teak ones: a mullion and a transom with
-- two lights over each half.
local function windowBars(parent: Instance, origin: CFrame, wx: number, side: number)
	local z = side * BAR_Z
	local function bar(x0: number, y0: number, x1: number, y1: number)
		Kit.block(
			parent,
			Vector3.new(x1 - x0, y1 - y0, BAR_T),
			origin * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, z),
			BAR_IRON,
			{ material = Enum.Material.Metal, collide = false, shadow = false }
		).Name =
			"GlazingBar"
	end
	local half = WIN_W / 2
	bar(wx - 0.07, WIN_SILL + 0.12, wx + 0.07, WIN_SPRING - 0.06)
	bar(wx - half, WIN_SPRING - 0.06, wx + half, WIN_SPRING + 0.06)
	bar(wx - half, 4.57, wx + half, 4.63)
	for _, sx in { -1, 1 } do
		bar(wx + sx * half / 2 - 0.03, 4.63, wx + sx * half / 2 + 0.03, WIN_SPRING - 0.06)
	end
	TrainTextures.fanlight(parent, origin, wx, side) -- the lit leaded fanlight over it, when switched on
end

local function cornice(parent: Instance, origin: CFrame, car: any, colors: { [string]: Color3 })
	local x0, x1 = car.x0 + 0.15, car.x1 - 0.15
	local len, cx = x1 - x0, (x0 + x1) / 2
	local body = colors.Body or Color3.fromRGB(60, 33, 28)
	local opts = { material = Enum.Material.SmoothPlastic, collide = false, shadow = false }
	local function strip(size: Vector3, y: number, z: number, color: Color3, name: string)
		local part = Kit.block(parent, size, origin * CFrame.new(cx, y, z), color, opts)
		part.Name = name
		part.CastShadow = false
		if name == "Cornice" then
			part:SetAttribute("Livery", "Body") -- the fascia is the body's paint: every livery repaints it
		else
			part:AddTag("Detail") -- the fascia stays under Performance (it hides the streaks)
		end
	end
	local mid, tall = (CORNICE.low + CORNICE.high) / 2, CORNICE.high - CORNICE.low
	for _, side in { -1, 1 } do
		strip(Vector3.new(len, tall, 0.16), mid, side * (CORNICE.face + 0.06), body, "Cornice")
		strip(
			Vector3.new(len, 0.07, 0.06),
			CORNICE.low + 0.04,
			side * (CORNICE.face + 0.16),
			CORNICE_GILT,
			"CorniceBead"
		)
		strip(
			Vector3.new(len, 0.1, 0.3),
			CORNICE.high + 0.05,
			side * (CORNICE.face + 0.05),
			CORNICE_CAP,
			"CorniceCap"
		)
	end
end
local function dressLeafInside(
	leaf: BasePart,
	origin: CFrame,
	slide: number,
	glazed: boolean,
	parent: Instance,
	looks: Instance
)
	local here = origin:ToObjectSpace(leaf.CFrame).Position
	local side = if here.Z > 0 then 1 else -1
	local w, h = leaf.Size.X, leaf.Size.Y
	local face = here.Z - side * leaf.Size.Z / 2
	local edge = if slide < 0 then 1 else -1 -- toward the meeting edge
	-- the Blender inside (Config.Inside), its pull on the meeting edge: the mesh's +X looks along
	-- the car's +X on the +Z side; the battens below stand in if it did not load
	local inside = Config.Inside
	local pull = edge == side
	local id = if glazed
		then (if pull then inside.GlazedPos else inside.GlazedNeg)
		else (if pull then inside.HeavyPos else inside.HeavyNeg)
	local template = templates[id]
	if template then
		local depth = template.Size.Z
		local centre = Vector3.new(here.X, here.Y, face - side * (0.005 + depth / 2))
		local part = place(
			id,
			origin * CFrame.lookAt(centre, centre - Vector3.new(0, 0, side)),
			{ w, h, depth },
			parent
		)
		part.Name = "DoorInside"
		part.Color = Color3.new(1, 1, 1)
		part.CastShadow = false
		part:SetAttribute("DoorSlide", slide)
		look(looks, if not glazed and inside.lookHeavy then inside.lookHeavy else inside.look, part)
		return
	end
	local wood = Kit.shade(leaf.Color, 0.78)
	local function at(x: number, y: number, out: number): Vector3
		return Vector3.new(here.X + x, here.Y + y, face - side * out)
	end
	local function piece(size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, fine: boolean?)
		local part = Kit.block(
			parent,
			size,
			origin * cf,
			color,
			{ material = material, collide = false, shadow = false }
		)
		part.Name = "DoorInside"
		part:SetAttribute("DoorSlide", slide)
		if fine then
			part:AddTag("Detail") -- gone under Performance (Controllers/DetailController)
		end
	end
	local low, mid = -h / 2 + 0.95, -0.45
	for _, y in { h / 2 - 0.5, mid, low } do
		piece(Vector3.new(w - 0.24, 0.36, 0.07), CFrame.new(at(0, y, 0.025)), wood, Enum.Material.Wood)
	end
	local a, b = at(-edge * (w / 2 - 0.35), low, 0.02), at(edge * (w / 2 - 0.35), mid, 0.02)
	piece(Vector3.new(0.04, 0.3, (b - a).Magnitude - 0.3), Kit.between(a, b), wood, Enum.Material.Wood)
	if glazed then
		-- an iron frame round the glazing (TrainBuilder's door pane: 0.7 by 2.2, its middle at h * 0.16)
		local wy, ow, oh = h * 0.16, 0.7, 2.2
		for _, s in { -1, 1 } do
			local iron = INSIDE_IRON
			piece(
				Vector3.new(0.12, oh + 0.24, 0.09),
				CFrame.new(at(s * (ow / 2 + 0.06), wy, 0.035)),
				iron,
				Enum.Material.Metal,
				true
			)
			piece(
				Vector3.new(ow, 0.12, 0.09),
				CFrame.new(at(0, wy + s * (oh / 2 + 0.06), 0.035)),
				iron,
				Enum.Material.Metal,
				true
			)
		end
	end
	local px = edge * (w / 2 - 0.3)
	piece(Vector3.new(0.09, 1.1, 0.09), CFrame.new(at(px, -1.6, 0.14)), INSIDE_BRASS, Enum.Material.Metal)
	for _, dy in { -0.45, 0.45 } do
		piece(
			Vector3.new(0.07, 0.07, 0.11),
			CFrame.new(at(px, -1.6 + dy, 0.045)),
			INSIDE_BRASS,
			Enum.Material.Metal,
			true
		)
	end
	piece(
		Vector3.new(w - 0.3, 0.5, 0.03),
		CFrame.new(at(0, -h / 2 + 0.35, 0.005)),
		INSIDE_BRASS,
		Enum.Material.Metal
	)
end

function TrainShell.dress(model: Model, origin: CFrame): boolean
	if not Config.Enabled then
		return false
	end
	local okStorage, ServerStorage = pcall(game.GetService, game, "ServerStorage")
	local okAssets = pcall(game.GetService, game, "AssetService")
	if not (okStorage and okAssets) then
		return false -- headless
	end
	local looks = script.Parent.Parent:FindFirstChild("TrainLooks")
	if not looks then
		warn("[TrainShell] Server.TrainLooks is missing (src/server/TrainLooks.model.json)")
		return false
	end
	local ids = {}
	for _, car in Config.Cars do
		for _, piece in car.pieces do
			table.insert(ids, piece.mesh)
		end
	end
	for _, piece in Config.Kit do
		table.insert(ids, piece.mesh)
	end
	if not loadTemplates(ids) then
		return false
	end
	-- the door insides are a finish, not the shell: a leaf whose inside fails keeps its battens
	local inside = Config.Inside
	loadTemplates({ inside.GlazedPos, inside.GlazedNeg, inside.HeavyPos, inside.HeavyNeg })

	local archiveRoot = ServerStorage:FindFirstChild("TrainExteriorArchive")
	if not archiveRoot then
		archiveRoot = Instance.new("Folder")
		archiveRoot.Name = "TrainExteriorArchive"
		archiveRoot.Parent = ServerStorage
	end
	local archive = Instance.new("Folder")
	archive.Name = `{model.Name}{#archiveRoot:GetChildren() + 1}`
	archive.Parent = archiveRoot
	local exterior = Instance.new("Folder")
	exterior.Name = "Exterior"

	local all: { BasePart } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(all, part)
		end
	end

	for carName, car in Config.Cars do
		local folder = Instance.new("Folder")
		folder.Name = carName
		folder.Parent = exterior
		local mine: { BasePart } = {}
		local locals: { [BasePart]: CFrame } = {}
		for _, part in all do
			local cf = origin:ToObjectSpace(part.CFrame)
			if cf.X >= car.x0 - 0.3 and cf.X <= car.x1 + 0.3 then
				table.insert(mine, part)
				locals[part] = cf
			end
		end
		local colors = liveryColors(mine)

		for name, piece in car.pieces do
			if string.sub(name, 1, 8) == "DoorLeaf" then
				continue -- the car's own leaves go on its door panels below
			end
			local part = place(piece.mesh, origin * CFrame.new(v3(piece.center)), piece.size, folder)
			part.Name = `{carName}{name}`
			part.CastShadow = piece.shadow
			if piece.livery then
				part:SetAttribute("Livery", piece.livery)
				part.Color = colors[piece.livery] or (if piece.livery == "Lamp" then LAMP else part.Color)
			else
				part.Color = Color3.new(1, 1, 1)
			end
			if piece.livery == "Lamp" then
				part.Material = Enum.Material.Neon
			end
			if car.engine and name == "Boiler" and TrainTextures.enginePaint() then
				-- British paint: the livery shows through the lined Locomotive_B maps
				part:SetAttribute("Livery", "Body")
				part.Color = colors.Body or part.Color
			end
			if piece.color then
				part.Color = Color3.new(piece.color[1], piece.color[2], piece.color[3])
			end
			if piece.transparency then
				part.Transparency = piece.transparency
			end
			if name == "Glow" and math.abs(piece.size[2] - FANLIGHT_H) < 0.05 then
				part.Size = Vector3.new(piece.size[1], piece.size[2], piece.size[3] * FANLIGHT_STRETCH)
				if TrainTextures.glassOn("fanlight") then
					part.Transparency = 1 -- the leaded fanlights (TrainTextures.fanlight) stand in for the flat arch
				end
			end
			if piece.light then
				-- one light per door lamp, at the lamp (a round-1 car has one lamp: the lens itself)
				local spots: { { number } } = car.lights or { piece.center }
				for _, at in spots do
					local holder = Instance.new("Attachment")
					holder.Name = "LampLight"
					holder.Parent = part
					holder.WorldCFrame = origin * CFrame.new(v3(at))
					local light = Instance.new("PointLight")
					light.Color = LAMP
					light.Range = Config.LampLight.Range
					light.Brightness = Config.LampLight.Brightness
					light.Shadows = false
					light.Parent = holder
				end
			end
			-- the roof keeps its shape but not the atlas: its stretch of the baked maps streaked
			-- the eave in long stripes, so it is plain matte roof colour
			if piece.livery == "Roof" then
				part.Material = Enum.Material.SmoothPlastic
			elseif piece.livery == "Trim" then
				-- The shared atlas paints pale bands across doorway trim. Keep the
				-- moulded geometry in aged brass instead of baking those stripes back in.
				part.Color = CORNICE_GILT
				part.Material = Enum.Material.Metal
			else
				look(looks, piece.look, part)
			end
		end
		if not car.engine then
			cornice(folder, origin, car, colors)
			CrestArt.car(folder, origin, carName, CREST_OUT)
		end

		for _, part in mine do
			local cf = locals[part]
			if car.engine and dressEngine(part, cf, car, looks, folder, archive) then
				continue
			end
			if kept(part) then
				continue
			end
			local half = part.Size / 2
			local ez = math.abs(cf.RightVector.Z) * half.X
				+ math.abs(cf.UpVector.Z) * half.Y
				+ math.abs(cf.LookVector.Z) * half.Z
			local ey = math.abs(cf.RightVector.Y) * half.X
				+ math.abs(cf.UpVector.Y) * half.Y
				+ math.abs(cf.LookVector.Y) * half.Z
			local outside = math.abs(cf.Z) - ez >= WALL_OUT
			-- round 2 carves its panels into the skin, deeper than the side wall's outer face:
			-- the wall (and the window's arch decoration in it) hides, keeping its collision
			local wall = car.hideWalls == true
				and math.abs(cf.Z) + ez <= WALL_FACE
				and math.abs(cf.Z) + ez >= WALL_OUT
				and math.abs(cf.Z) - ez >= WALL_IN
			local arch = car.hideWalls == true
				and part.Material == Enum.Material.Wood
				and math.abs(math.abs(cf.Z) - 6.25) < 0.05
				and ez <= 0.16
			local under = cf.Y + ey <= UNDER
			local roof = part:GetAttribute("Livery") == "Roof"

			if part.Name == "DoorPanel" then
				if part.Material == Enum.Material.Glass then
					-- into the leaf's slit; it keeps sliding with the leaf
					local side = if cf.Z > 0 then 1 else -1
					part.CFrame = origin * (cf - Vector3.new(0, 0, side * GLASS_IN))
				else
					local slide = part:GetAttribute("DoorSlide") :: number?
					local kitName = if slide and slide < 0 then "DoorLeafL" else "DoorLeafR"
					-- a car with its own heavy leaves (Workshop, Stores) uses them on the door they were modelled on
					local own = car.pieces[kitName]
					if own and math.abs(own.center[1] - cf.X) < 2 and own.center[3] * cf.Z > 0 then
						local leaf = place(own.mesh, origin * CFrame.new(v3(own.center)), own.size, folder)
						leaf.Name = kitName
						leaf.Color = colors[own.livery or "Accent"] or part.Color
						leaf.CastShadow = own.shadow
						leaf:SetAttribute("Livery", own.livery)
						leaf:SetAttribute("DoorSlide", slide)
						look(looks, own.look, leaf)
						if slide then
							dressLeafInside(leaf, origin, slide, false, folder, looks)
						end
						retire(part, archive)
						continue
					end
					local kit = Config.Kit[kitName]
					local leaf = place(
						kit.mesh,
						part.CFrame * CFrame.new(v3(kit.center) - v3(kit.anchor)),
						kit.size,
						folder
					)
					leaf.Name = kitName
					leaf.Color = part.Color
					leaf:SetAttribute("Livery", kit.livery)
					leaf:SetAttribute("DoorSlide", slide)
					look(looks, kit.look or Config.KitLook, leaf)
					if slide then
						dressLeafInside(leaf, origin, slide, true, folder, looks)
					end
					retire(part, archive)
				end
			elseif part:GetAttribute("WheelRadius") ~= nil and cf.Y < 0 then
				local kit = Config.Kit.Wheel
				local wheel = place(
					kit.mesh,
					part.CFrame * CFrame.new(v3(kit.center) - v3(kit.anchor)),
					kit.size,
					folder
				)
				wheel.Name = "Wheel"
				wheel.Color = Color3.new(1, 1, 1)
				for _, attr in MOVED do
					wheel:SetAttribute(attr, part:GetAttribute(attr))
				end
				look(looks, kit.look or Config.KitLook, wheel)
				retire(part, archive)
			elseif under or (cf.Y < 0 and part.Size:FuzzyEq(TEAK, 0.01)) then
				local size = part.Size
				if math.abs(size.X - 2.4) < 0.01 and math.abs(size.Z - 9.6) < 0.01 then
					local kit = Config.Kit.Bogie
					local bogie = place(
						kit.mesh,
						part.CFrame * CFrame.new(v3(kit.center) - v3(kit.anchor)),
						kit.size,
						folder
					)
					bogie.Name = "Bogie"
					bogie.Color = Color3.new(1, 1, 1)
					look(looks, kit.look or Config.KitLook, bogie)
				end
				retire(part, archive)
			elseif
				(car.hideWalls == true or car.engine)
				and part.Material == Enum.Material.Glass
				and part.Size:FuzzyEq(PANE, 0.01)
			then
				-- the old pane stood in front of the carved frame, paling its edges and fogging
				-- the bars: it moves out past them, and iron bars go on the inside (the cab has
				-- no haze, so its own teak mullion is enough)
				local side = if cf.Z > 0 then 1 else -1
				part.Size = Vector3.new(PANE.X, PANE.Y, 0.02)
				part.CFrame = origin
					* CFrame.new(cf.X, cf.Y, side * (if car.engine then CAB_PANE_OUT else PANE_OUT))
					* cf.Rotation
				if not car.engine then
					windowBars(folder, origin, cf.X, side)
				end
			elseif (outside or roof or wall or arch) and not car.engine then
				retire(part, archive)
			end
		end
	end
	exterior.Parent = model
	return true
end

return TrainShell

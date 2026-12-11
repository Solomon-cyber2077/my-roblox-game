--!strict
--[[
	The landscape's Blender meshes (Config/LandMeshes, tools/landscape/build_view.py) in place of its
	part-built trees, rocks, verge grass and mountains. The server loads each mesh once and keeps a
	copy in ReplicatedStorage.LandMeshes (Builders/LandMeshes); the landscape clones those while it
	builds a chunk, before Chunk.finish welds it. Where a mesh isn't there (no id, not loaded, a
	headless build) `place` returns nil and the caller builds its parts as before.

	The audit can hand in stand-ins (`standIn`) to count the meshed build without Roblox.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.LandMeshes)

local LandMeshes = {}

LandMeshes.FOLDER = "LandMeshes"
LandMeshes.standIn = nil :: ((key: string) -> MeshPart?)?

-- The server's shared copy of a mesh, if it has loaded.
function LandMeshes.shared(key: string): MeshPart?
	local standIn = LandMeshes.standIn
	if standIn then
		return standIn(key)
	end
	-- (pcall: the headless audit's stand-in ReplicatedStorage has no FindFirstChild)
	local ok, folder = pcall(function()
		return ReplicatedStorage:FindFirstChild(LandMeshes.FOLDER)
	end)
	if not ok or folder == nil then
		return nil
	end
	local found = folder:FindFirstChild(key)
	return if found and found:IsA("MeshPart") then found else nil
end

-- A whole number from where a prop stands, for picking variants without a draw from the chunk's Rng.
function LandMeshes.hash(frame: CFrame): number
	local p = frame.Position
	return math.floor(math.abs(p.X * 0.37 + p.Z * 0.61))
end

-- One of `count` variants named `<prefix>_0` .. `<prefix>_<count - 1>`, picked by where it stands.
function LandMeshes.variant(prefix: string, count: number, frame: CFrame): string
	return `{prefix}_{LandMeshes.hash(frame) % count}`
end

-- color: tints the mesh where its texture lets the part colour through. shadow: casts one.
-- detail: tagged Detail, so the Performance setting hides it. sway: degrees the crown bends in the
-- wind (SceneryController); the mesh then hangs from its foot on a Motor6D instead of a weld.
export type Opts = { color: Color3?, shadow: boolean?, detail: boolean?, sway: number? }

-- Places `key` with its foot (trunk base, ground point) at `foot`, scaled by `scale` (one number, or
-- per axis). Returns nil, placing nothing, when that mesh isn't loaded.
function LandMeshes.place(
	parent: Instance,
	key: string,
	foot: CFrame,
	scale: number | Vector3,
	opts: Opts?
): MeshPart?
	local row = Config[key]
	local template = if row then LandMeshes.shared(key) else nil
	if row == nil or template == nil then
		return nil
	end
	local o: Opts = opts or {}
	local k = if type(scale) == "number" then Vector3.one * scale else scale :: Vector3
	local mesh = template:Clone()
	mesh.Name = key
	mesh.Size = Vector3.new(row.size[1], row.size[2], row.size[3]) * k
	mesh.CFrame = foot * CFrame.new(Vector3.new(row.center[1], row.center[2], row.center[3]) * k)
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	mesh.CastShadow = o.shadow == true
	if o.color then
		mesh.Color = o.color
	end
	mesh:SetAttribute("Tris", row.tris)
	if o.detail then
		mesh:AddTag("Detail")
	end
	if o.sway then
		mesh:SetAttribute("Jointed", true)
		mesh:SetAttribute("Sway", o.sway)
		mesh:SetAttribute("SwayFoot", foot)
	end
	mesh.Parent = parent
	return mesh
end

-- `place`, scaled evenly so the mesh stands `height` studs tall.
function LandMeshes.tall(parent: Instance, key: string, foot: CFrame, height: number, opts: Opts?): MeshPart?
	local row = Config[key]
	if row == nil then
		return nil
	end
	return LandMeshes.place(parent, key, foot, height / row.size[2], opts)
end

-- `place`, stretched to fill a `box` (studs, along the foot's axes).
function LandMeshes.box(parent: Instance, key: string, foot: CFrame, box: Vector3, opts: Opts?): MeshPart?
	local row = Config[key]
	if row == nil then
		return nil
	end
	return LandMeshes.place(parent, key, foot, box / Vector3.new(row.size[1], row.size[2], row.size[3]), opts)
end

return LandMeshes

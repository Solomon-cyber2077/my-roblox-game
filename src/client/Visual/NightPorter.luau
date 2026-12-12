--!strict

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")

local NightPorter = {}
local player = Players.LocalPlayer

type Piece = { mesh: number, texture: number, size: Vector3, offset: Vector3 }
local quality: { [string]: Piece } = {
	Chest = {
		mesh = 126461860886395,
		texture = 136604313227347,
		size = Vector3.new(3.278, 5.979, 3.391),
		offset = Vector3.new(0, -1.26, -0.936),
	},
	Head = {
		mesh = 110459908285912,
		texture = 128042851989805,
		size = Vector3.new(0.912, 0.662, 1.134),
		offset = Vector3.new(-0.026, 0.519, -0.012),
	},
	Pelvis = {
		mesh = 117922459723214,
		texture = 72828782228008,
		size = Vector3.new(1.005, 2.135, 1.321),
		offset = Vector3.new(1.101, -1.047, -0.513),
	},
}
local performance: { [string]: Piece } = {
	Chest = {
		mesh = 131390658263909,
		texture = 97970657842004,
		size = Vector3.new(3.271, 5.976, 3.384),
		offset = Vector3.new(0.004, -1.25, -0.939),
	},
	Head = {
		mesh = 80656134550603,
		texture = 104805197689916,
		size = Vector3.new(0.906, 0.663, 1.13),
		offset = Vector3.new(-0.021, 0.519, -0.012),
	},
	Pelvis = {
		mesh = 81772667934217,
		texture = 132251395979667,
		size = Vector3.new(1.006, 2.123, 1.332),
		offset = Vector3.new(1.103, -1.053, -0.512),
	},
}

local templates: { [number]: MeshPart } = {}

local function template(piece: Piece): MeshPart?
	if templates[piece.mesh] then
		return templates[piece.mesh]
	end
	local ok, result = pcall(function()
		return AssetService:CreateMeshPartAsync(Content.fromAssetId(piece.mesh), {
			CollisionFidelity = Enum.CollisionFidelity.Box,
		})
	end)
	if not ok then
		warn(`Night Porter mesh {piece.mesh}: {result}`)
		return nil
	end
	local existing = templates[piece.mesh]
	if existing then
		result:Destroy()
		return existing
	end
	result.Size = piece.size
	result.TextureID = `rbxassetid://{piece.texture}`
	result.Color = Color3.new(1, 1, 1)
	result.Material = Enum.Material.SmoothPlastic
	result.CanCollide = false
	result.CanTouch = false
	result.CanQuery = false
	result.Massless = true
	templates[piece.mesh] = result
	return result
end

function NightPorter.attach(model: Model): () -> ()
	local anchors: { [string]: BasePart } = {}
	for name in quality do
		local anchor = model:FindFirstChild(name)
		if anchor and anchor:IsA("BasePart") then
			anchors[name] = anchor
		else
			return function() end
		end
	end
	local current: Folder? = nil
	local revision = 0
	local function refresh()
		revision += 1
		local token = revision
		if not player.HasRobloxSubscription then
			if current then
				current:Destroy()
				current = nil
			end
			return
		end
		local pieces: { [string]: Piece } = if player:GetAttribute("GraphicsQuality") == "Performance"
			then performance
			else quality
		task.spawn(function()
			local folder = Instance.new("Folder")
			folder.Name = "NightPorter"
			for name, piece in pieces do
				local source = template(piece)
				if not source or token ~= revision then
					folder:Destroy()
					return
				end
				local anchor = anchors[name]
				local part = source:Clone()
				part.Name = name
				part.CFrame = anchor.CFrame * CFrame.new(piece.offset)
				local weld = Instance.new("Weld")
				weld.Part0 = anchor
				weld.Part1 = part
				weld.C0 = CFrame.new(piece.offset)
				weld.Parent = part
				part.Parent = folder
			end
			if current then
				current:Destroy()
			end
			current = folder
			folder.Parent = model
		end)
	end
	local entitlement = player:GetPropertyChangedSignal("HasRobloxSubscription"):Connect(refresh)
	local detail = player:GetAttributeChangedSignal("GraphicsQuality"):Connect(refresh)
	refresh()
	return function()
		revision += 1
		entitlement:Disconnect()
		detail:Disconnect()
		if current then
			current:Destroy()
		end
	end
end

return NightPorter

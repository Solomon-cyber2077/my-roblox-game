--!strict
--[[
	Lays the company's crest (Config/Crest) on a surface: a clear, thin part that only carries the
	picture, so the surface behind keeps its own look and collision.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Crest = require(ReplicatedStorage.Shared.Config.Crest)

local CrestArt = {}

local THICK = 0.02

-- `cframe` is the middle of the picture: its Front face (-Z) looks out, its +Y is the crow's head.
function CrestArt.place(
	parent: Instance,
	image: number,
	diameter: number,
	cframe: CFrame,
	bright: number?
): Part
	local side = diameter / Crest.FILL
	local part = Instance.new("Part")
	part.Name = "Crest"
	part.Size = Vector3.new(side, side, THICK)
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Front
	decal.Texture = `rbxassetid://{image}`
	if bright then
		decal.Color3 = Color3.new(bright, bright, bright)
	end
	decal.Parent = part
	part.Parent = parent
	return part
end

-- The crests on one car's lower panels; `origin` is the train's, `skin` how far out (|z|) they sit.
function CrestArt.car(parent: Instance, origin: CFrame, carName: string, skin: number)
	local spots = Crest.Cars[carName]
	if spots == nil then
		return
	end
	for _, spot in spots do
		local at = Vector3.new(spot.x, Crest.CAR_Y, spot.side * skin)
		local cf = CFrame.lookAt(at, at + Vector3.new(0, 0, spot.side))
		CrestArt.place(parent, Crest.simple, Crest.CAR_DIAMETER, origin * cf, Crest.CAR_BRIGHT)
	end
end

-- Sets the brightness of every crest under `model` (the hall's display train).
function CrestArt.brighten(model: Instance, bright: number)
	for _, part in model:GetDescendants() do
		if part.Name == "Crest" then
			local decal = part:FindFirstChildOfClass("Decal")
			if decal then
				decal.Color3 = Color3.new(bright, bright, bright)
			end
		end
	end
end

return CrestArt

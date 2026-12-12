--!strict
--[[
	Lays the interior textures (Config/TrainTextures, Logic/TrainTextures) over a freshly built train:
	each matching part gets its MaterialVariant and the tint that keeps its old average colour. Nothing
	else changes: no part is added, moved or resized, collisions and lamps stay as they were. Runs once on
	the server from TrainBuilder.build; parts replicate with it. Off (does nothing) unless Enabled.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config.TrainTextures)
local Rules = require(ReplicatedStorage.Shared.Logic.TrainTextures)

local TrainTextures = {}

-- The window head and clerestory (tools/trainshell/carriage2.py: WIN_W, WIN_SPRING + 0.08, WIN_CROWN;
-- TrainBuilder: the clerestory glass's colour and glazing-bar pitch)
local FAN_W, FAN_LOW, FAN_HIGH = 3.36, 6.23, 6.88
local FAN_OUT = 6.49 -- just outside the window glass (TrainShell's PANE_OUT 6.475, 0.02 thick), inside the frame
local CLERESTORY = { 214, 168, 96 }
local CLERESTORY_PITCH = 4.8

-- Whether the engine is built to the British shape (TrainBuilder's chimney, dome, lamps, guard irons).
function TrainTextures.engineReshape(): boolean
	return Config.EngineReshape
end

-- Whether the engine wears its British paint (boiler and driving wheels in the livery's Body colour).
function TrainTextures.enginePaint(): boolean
	return Config.EnginePaint
end

-- Whether the lit glass is on and its images are uploaded.
function TrainTextures.glassOn(which: string): boolean
	local g = (Config.glass :: any)[which]
	return Config.Fanlights and g ~= nil and g.image ~= nil
end

local function glassGui(part: BasePart, face: Enum.NormalId, which: string, tiles: number?)
	local g = (Config.glass :: any)[which]
	local gui = Instance.new("SurfaceGui")
	gui.Name = "LitGlass"
	gui.Face = face
	gui.LightInfluence = 0 -- lit from inside, not by the night outside
	gui.Brightness = g.brightness
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.Parent = part
	local label = Instance.new("ImageLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Image = `rbxassetid://{g.image}`
	if tiles and tiles > 1 then
		label.ScaleType = Enum.ScaleType.Tile
		label.TileSize = UDim2.fromScale(1 / tiles, 1)
	end
	label.Parent = gui
end

-- The leaded fanlight over a carved window (TrainShell's windowBars): wx the window's middle, side +1 or -1.
function TrainTextures.fanlight(parent: Instance, origin: CFrame, wx: number, side: number): BasePart?
	if not TrainTextures.glassOn("fanlight") then
		return nil
	end
	local part = Instance.new("Part")
	part.Name = "Fanlight"
	part.Size = Vector3.new(FAN_W, FAN_HIGH - FAN_LOW, 0.02)
	part.CFrame = origin * CFrame.new(wx, (FAN_LOW + FAN_HIGH) / 2, side * FAN_OUT)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	glassGui(part, if side > 0 then Enum.NormalId.Back else Enum.NormalId.Front, "fanlight")
	part.Parent = parent
	return part
end

-- The clerestory glass under `model`: one etched light between each pair of glazing bars, on its outer face.
local function clerestory(model: Instance, origin: CFrame)
	if not TrainTextures.glassOn("clerestory") then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Glass then
			local c = part.Color
			if
				math.floor(c.R * 255 + 0.5) == CLERESTORY[1]
				and math.floor(c.G * 255 + 0.5) == CLERESTORY[2]
				and math.floor(c.B * 255 + 0.5) == CLERESTORY[3]
			then
				local side = origin:PointToObjectSpace(part.CFrame.Position).Z
				local tiles = math.max(1, math.floor((part.Size.X - 0.2) / CLERESTORY_PITCH + 0.5))
				glassGui(
					part,
					if side > 0 then Enum.NormalId.Back else Enum.NormalId.Front,
					"clerestory",
					tiles
				)
			end
		end
	end
end

-- Applies the textures to every part under `model`; returns how many parts changed.
function TrainTextures.apply(model: Instance, origin: CFrame, force: boolean?): number
	clerestory(model, origin)
	if not Config.Enabled and not force then
		return 0
	end
	local count = 0
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Livery") == nil then
			local c = part.Color
			local pick = Rules.pick(part.Material.Name, {
				math.floor(c.R * 255 + 0.5),
				math.floor(c.G * 255 + 0.5),
				math.floor(c.B * 255 + 0.5),
			}, not force)
			if pick then
				part.MaterialVariant = pick.variant
				part.Color = Color3.fromRGB(pick.tint[1], pick.tint[2], pick.tint[3])
				part:SetAttribute("TrainTexture", pick.key)
				count += 1
			end
		end
	end
	return count
end

return TrainTextures

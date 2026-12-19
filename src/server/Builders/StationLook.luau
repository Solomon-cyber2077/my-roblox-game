--!strict
--[[
	The stations' lamp look (Tuning.StationLook, Logic/LampTone): run once on a built station before it
	is parented. Every lamp-coloured or white light (LampTone.isLamp: lamps, lanterns, lit windows) burns
	as a gas or oil flame, and pale lamp glass (LampTone.pale) glows amber at Glass of that flame
	instead of white. Moonlight and the red danger lamps keep their colour (warm already: LampTone.warm leaves them).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Tuning = require(Shared.Config.Tuning)
local LampTone = require(Shared.Logic.LampTone)

local StationLook = {}

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

function StationLook.apply(model: Instance, breathe: (() -> ())?)
	local L = Tuning.StationLook
	if not L.Enabled then
		return
	end
	local function tone(c: Color3, glass: boolean): Color3?
		local from = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }
		if not LampTone.isLamp(from) then
			return nil
		end
		local flame = LampTone.warm(from, L.Flame, L.FlameBlue)
		return rgb(if glass and LampTone.pale(from) then LampTone.glass(flame, L.Glass) else flame)
	end
	for i, d in model:GetDescendants() do
		if breathe and i % 128 == 0 then
			breathe()
		end
		if d:IsA("Light") then
			d.Color = tone(d.Color, false) or d.Color
		elseif d:IsA("BasePart") and d.Material == Enum.Material.Neon then
			d.Color = tone(d.Color, true) or d.Color
		end
	end
end

return StationLook

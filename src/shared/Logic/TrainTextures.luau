--!strict
--[[
	Which texture a train part gets, and its tint (Config/TrainTextures). Pure, so Lune tests it.

	MaterialVariant colour maps are multiplied by the part's Color, so a part keeps its old average colour
	when its Color becomes old / mean (per channel, 0-255). Every mean is at or above the colours it tints.
]]

local Config = require(script.Parent.Parent.Config.TrainTextures)

local TrainTextures = {}

export type Pick = { key: string, variant: string, tint: { number } }

local index: { [string]: Config.Surface } = {}
for _, s in Config.surfaces do
	index[`{s.material}:{s.color[1]},{s.color[2]},{s.color[3]}`] = s
end

-- The tint (0-255 per channel) that turns `mean` into `color`, capped at white.
function TrainTextures.tint(color: { number }, mean: { number }): { number }
	local out = table.create(3)
	for i = 1, 3 do
		out[i] = math.clamp(math.floor(color[i] * 255 / mean[i] + 0.5), 0, 255)
	end
	return out
end

-- The variant for a part of this material and colour (0-255), or nil to leave it as it is.
-- `uploadedOnly` skips variants whose maps aren't uploaded yet.
function TrainTextures.pick(material: string, color: { number }, uploadedOnly: boolean): Pick?
	local s = index[`{material}:{color[1]},{color[2]},{color[3]}`]
	if s == nil then
		return nil
	end
	local v = Config.variants[s.variant]
	if uploadedOnly and not v.uploaded then
		return nil
	end
	return { key = s.variant, variant = v.name, tint = TrainTextures.tint(color, v.mean) }
end

return TrainTextures

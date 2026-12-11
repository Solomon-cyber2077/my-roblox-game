--!strict
--[[
	The stations' lamp colours (Tuning.StationLook): every lamp reads as a gas or oil flame, never a
	white or electric light. Colours are { r, g, b } in 0..255.
]]

local LampTone = {}

export type RGB = { number }

-- Whether a light (or glass) colour is a lamp's: bright, and either a flame's (red-led, green at
-- least half the red) or near white (electric). Moonlight (blue-led, dim), the deep red danger
-- lamps and anything dark are not.
function LampTone.isLamp(c: RGB): boolean
	local top = math.max(c[1], c[2], c[3])
	if top <= 200 then
		return false
	end
	return (c[1] >= top and c[2] >= c[1] * 0.5) or math.min(c[1], c[2], c[3]) > 200
end

-- Whether lamp glass this colour glows pale enough to read as white: it is then dimmed to Glass.
function LampTone.pale(c: RGB): boolean
	return math.max(c[1], c[2], c[3]) > 230
end

-- `light` pulled toward `flame` by how cold it is: blue at or under blue[1] of its red stays as it
-- is, blue at blue[2] of its red or more becomes `flame`.
function LampTone.warm(light: RGB, flame: RGB, blue: { number }): RGB
	local ratio = light[3] / math.max(light[1], 1)
	local t = math.clamp((ratio - blue[1]) / (blue[2] - blue[1]), 0, 1)
	local out = {}
	for i = 1, 3 do
		out[i] = math.floor(light[i] + (flame[i] - light[i]) * t + 0.5)
	end
	return out
end

-- The lamp glass for a light: the same hue at `share` of its strength.
function LampTone.glass(light: RGB, share: number): RGB
	return {
		math.floor(light[1] * share + 0.5),
		math.floor(light[2] * share + 0.5),
		math.floor(light[3] * share + 0.5),
	}
end

return table.freeze(LampTone)

--!strict
--[[
	Paints a train in a livery: every part carrying a `Livery` role attribute (Body, Trim, Roof,
	Accent, Lamp) takes that role's colour, and a gilded livery turns the Trim and Accent to
	polished metal. The server paints the crew's pick (CosmeticService.ChooseLivery); each client
	repaints its own view with the player's own livery (Controllers/LiveryController). Colour and
	material set on a client never replicate, so every screen keeps its own paint.
]]

local Kit = require(script.Parent.Kit)

local Livery = {}

export type Colors = { [string]: Color3 }

function Livery.colors(look: { [string]: any }): Colors
	return {
		Body = Kit.rgb(look.body),
		Trim = Kit.rgb(look.trim),
		Roof = Kit.rgb(look.roof),
		Accent = Kit.rgb(look.accent),
		Lamp = Kit.rgb(look.lamp),
	}
end

-- One part. Returns false when the part carries no livery role.
function Livery.paint(part: BasePart, look: { [string]: any }, colors: Colors): boolean
	local role = part:GetAttribute("Livery")
	local color: Color3? = if type(role) == "string" then colors[role] else nil
	if color == nil then
		return false
	end
	part.Color = color
	if role == "Trim" or role == "Accent" then
		if part:GetAttribute("OriginalLiveryMaterial") == nil then
			part:SetAttribute("OriginalLiveryMaterial", part.Material.Name)
			part:SetAttribute("OriginalLiveryReflectance", part.Reflectance)
		end
		part.Material = if look.gilded == true
			then Enum.Material.Metal
			else (Enum.Material :: any)[part:GetAttribute("OriginalLiveryMaterial") :: string]
		part.Reflectance = if look.gilded == true
			then 0.18
			else part:GetAttribute("OriginalLiveryReflectance") :: number
	end
	return true
end

function Livery.apply(model: Instance, look: { [string]: any })
	local colors = Livery.colors(look)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			Livery.paint(part, look, colors)
		end
	end
end

return table.freeze(Livery)

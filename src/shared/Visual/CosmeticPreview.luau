--!strict
-- ViewportFrames do not render ParticleEmitters: use a fixed, reusable set of parts.
local Kit = require(script.Parent.Kit)
local Cosmetics = require(script.Parent.Parent.Config.Cosmetics)
local ClothingConfig = require(script.Parent.Parent.Config.CrewClothing)
local ClothingRules = require(script.Parent.Parent.Logic.CrewClothing)
local ClothingVisual = require(script.Parent.CrewClothing)
local Preview = {}
local METAL = { material = Enum.Material.Metal, collide = false }
local DARK = Color3.fromRGB(30, 32, 38)

function Preview.build(def: Cosmetics.CosmeticDef): Model?
	if def.category == "Uniform" then
		local recipe = ClothingConfig.ById[def.id]
		if not recipe or not ClothingRules.available(recipe) then
			return nil
		end
		-- A synchronous segmented mannequin keeps changing cards free of asset-fetch races.
		local model = Kit.model("UniformPreview")
		local skin = Color3.fromRGB(202, 164, 132)
		local function segment(name: string, size: Vector3, position: Vector3, color: Color3): BasePart
			local part = Kit.block(model, size, CFrame.new(position), color, { collide = false })
			part.Name = name
			return part
		end
		local root = segment("HumanoidRootPart", Vector3.new(2, 2, 1), Vector3.new(0, 1.8, 0), skin)
		root.Transparency = 1
		model.PrimaryPart = root
		segment("UpperTorso", Vector3.new(2, 1.6, 1), Vector3.new(0, 2, 0), DARK)
		segment("LowerTorso", Vector3.new(2, 0.4, 1), Vector3.new(0, 1, 0), DARK)
		segment("Head", Vector3.new(2, 1, 1), Vector3.new(0, 3.3, 0), skin)
		for _, side in { "Left", "Right" } do
			local sign = if side == "Left" then -1 else 1
			segment(side .. "UpperArm", Vector3.new(1, 1.2, 1), Vector3.new(sign * 1.5, 2.2, 0), skin)
			segment(side .. "LowerArm", Vector3.new(1, 0.6, 1), Vector3.new(sign * 1.5, 1.3, 0), skin)
			segment(side .. "Hand", Vector3.new(1, 0.2, 1), Vector3.new(sign * 1.5, 0.9, 0), skin)
			segment(side .. "UpperLeg", Vector3.new(1, 1, 1), Vector3.new(sign * 0.5, 0.3, 0), skin)
			segment(side .. "LowerLeg", Vector3.new(1, 0.8, 1), Vector3.new(sign * 0.5, -0.6, 0), skin)
			segment(side .. "Foot", Vector3.new(1, 0.2, 1), Vector3.new(sign * 0.5, -1.1, 0), skin)
		end
		local humanoid = Instance.new("Humanoid")
		humanoid.RigType = Enum.HumanoidRigType.R15
		humanoid.Parent = model
		if ClothingVisual.Apply(model, recipe) == nil then
			model:Destroy()
			return nil
		end
		return model
	end
	local look = def.look
	if def.category ~= "Livery" then
		return nil
	end
	local model = Kit.model("LiveryPreview")
	local body, trim, roof, accent =
		Kit.rgb(look.body), Kit.rgb(look.trim), Kit.rgb(look.roof), Kit.rgb(look.accent)
	local gilded = look.gilded == true
	local tier = Cosmetics.OriginOrder[def.origin or "Bought"] -- earned, Robux and founder liveries carry a second stripe
	local chassis = Kit.block(model, Vector3.new(3.8, 0.18, 1.1), CFrame.new(0, -0.5, 0), DARK, METAL)
	model.PrimaryPart = chassis
	local shell = Kit.block(
		model,
		Vector3.new(3.5, 1.15, 1),
		CFrame.new(0, 0.16, 0),
		body,
		{ material = if gilded then Enum.Material.Metal else Enum.Material.Wood, collide = false }
	)
	if gilded then
		shell.Reflectance = 0.12
	end
	Kit.block(model, Vector3.new(3.85, 0.16, 1.2), CFrame.new(0, 0.84, 0), roof, METAL)
	Kit.block(model, Vector3.new(2.8, 0.12, 0.76), CFrame.new(0, 0.98, 0), roof, METAL)
	for _, side in { -1, 1 } do
		for i = -2, 2 do
			Kit.block(
				model,
				Vector3.new(0.4, 0.38, 0.02),
				CFrame.new(i * 0.54, 0.4, side * 0.52),
				Kit.rgb(look.lamp):Lerp(DARK, 0.35),
				{ material = Enum.Material.Glass, collide = false }
			)
		end
		for _, x in { -1.57, 1.57 } do
			Kit.block(model, Vector3.new(0.17, 0.92, 0.035), CFrame.new(x, 0.14, side * 0.53), accent, METAL)
		end
		for stripe = 1, (if tier >= 3 then 2 else 1) do -- Earned, Robux and Founder
			Kit.block(
				model,
				Vector3.new(3.45, 0.025, 0.035),
				CFrame.new(0, -0.24 + stripe * 0.12, side * 0.54),
				trim,
				METAL
			)
		end
		for _, x in { -1.2, 1.2 } do
			Kit.cylinder(
				model,
				0.16,
				0.55,
				CFrame.new(x, -0.62, side * 0.54) * Kit.angles(0, 90, 0),
				DARK,
				METAL
			)
			Kit.cylinder(
				model,
				0.18,
				0.18,
				CFrame.new(x, -0.62, side * 0.54) * Kit.angles(0, 90, 0),
				trim,
				METAL
			)
		end
		-- Physical K B lettering remains visible in a ViewportFrame: x, y, width, height, turn in degrees.
		local strokes = {
			{ -0.22, 0, 0.025, 0.14, 0 },
			{ -0.16, 0.034, 0.1, 0.025, 40 },
			{ -0.16, -0.034, 0.1, 0.025, -40 },
			{ 0.12, 0, 0.025, 0.14, 0 },
			{ 0.165, 0.06, 0.09, 0.022, 0 },
			{ 0.165, 0, 0.09, 0.022, 0 },
			{ 0.165, -0.06, 0.09, 0.022, 0 },
			{ 0.215, 0.031, 0.025, 0.05, 0 },
			{ 0.215, -0.031, 0.025, 0.05, 0 },
		}
		for _, stroke in strokes do
			Kit.block(
				model,
				Vector3.new(stroke[3], stroke[4], 0.02),
				CFrame.new(stroke[1] * side, -0.31 + stroke[2], side * 0.525)
					* Kit.angles(0, 0, stroke[5] * side),
				trim,
				METAL
			)
		end
		if gilded then
			local crest = Kit.ball(model, 0.14, CFrame.new(1.45, 0.77, side * 0.58), trim, METAL)
			crest:SetAttribute("CycleA", trim)
			crest:SetAttribute("CycleB", Kit.rgb(look.lamp))
		end
	end
	return model
end

return table.freeze(Preview)

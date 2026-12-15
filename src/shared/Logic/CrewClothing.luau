--!strict

local Shared = script.Parent.Parent
local Config = require(Shared.Config.CrewClothing)
local Rules = {}

local function finite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function positiveInteger(n: any): boolean
	return finite(n) and n > 0 and n % 1 == 0
end

-- The body parts a piece may be welded to: the R15 crew body's own parts (CrewService.buildR15),
-- and the whole-limb names AvatarRig maps onto them.
local LIMBS: { [string]: boolean } = {
	Head = true,
	Torso = true,
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
	UpperTorso = true,
	LowerTorso = true,
}
for _, side in { "Left", "Right" } do
	for _, segment in { "UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot" } do
		LIMBS[side .. segment] = true
	end
end

function Rules.available(recipe: Config.Recipe?): boolean
	if recipe == nil or not recipe.validated then
		return false
	end
	if not positiveInteger(recipe.shirt) or not positiveInteger(recipe.pants) then
		return false
	end
	if not positiveInteger(recipe.wornShirt) or not positiveInteger(recipe.wornPants) then
		return false
	end
	if type(recipe.accessories) ~= "table" then
		return false
	end
	if #recipe.accessories > Config.MaxAccessories then
		return false
	end
	local triangles = 0
	local phoneTriangles = 0
	for _, accessory in recipe.accessories do
		if accessory.yaw ~= nil and not finite(accessory.yaw) then
			return false
		end
		if not positiveInteger(accessory.mesh) or not positiveInteger(accessory.texture) then
			return false
		end
		if not LIMBS[accessory.limb] or #accessory.size ~= 3 or #accessory.offset ~= 3 then
			return false
		end
		for _, n in accessory.size do
			if not finite(n) or n <= 0 then
				return false
			end
		end
		for _, n in accessory.offset do
			if not finite(n) then
				return false
			end
		end
		if not positiveInteger(accessory.triangles) then
			return false
		end
		if accessory.joint ~= nil then
			local at = accessory.jointAt
			if type(accessory.joint) ~= "string" or at == nil or #at ~= 3 then
				return false
			end
			for _, n in at do
				if not finite(n) then
					return false
				end
			end
		end
		triangles += accessory.triangles
		local phone = accessory.phone
		if phone ~= nil then
			if not positiveInteger(phone.mesh) or not positiveInteger(phone.triangles) then
				return false
			end
			if #phone.size ~= 3 or #phone.offset ~= 3 then
				return false
			end
			for _, n in phone.size do
				if not finite(n) or n <= 0 then
					return false
				end
			end
			for _, n in phone.offset do
				if not finite(n) then
					return false
				end
			end
			phoneTriangles += phone.triangles
		else
			phoneTriangles += accessory.triangles
		end
	end
	return triangles <= Config.MaxTriangles and phoneTriangles <= Config.MaxPhoneTriangles
end

-- The mesh a piece shows: its Performance mesh on the Performance setting when it has one, else the
-- full one. Same texture either way; the offset is in the limb's space, like the recipe's.
function Rules.detail(accessory: Config.Accessory, performance: boolean): (number, { number }, { number })
	local phone = accessory.phone
	if performance and phone ~= nil then
		return phone.mesh, phone.size, phone.offset
	end
	return accessory.mesh, accessory.size, accessory.offset
end

function Rules.canWear(id: string, owned: { [string]: boolean }?): boolean
	if not Config.Enabled then
		return false
	end
	local recipe = Config.ById[id]
	if not Rules.available(recipe) then
		return false
	end
	return recipe.starter or (owned ~= nil and owned[id] == true)
end

function Rules.resolve(id: any, owned: { [string]: boolean }?): string?
	if type(id) == "string" and Rules.canWear(id, owned) then
		return id
	end
	for _, recipe in Config.List do
		if recipe.starter and Rules.canWear(recipe.id, owned) then
			return recipe.id
		end
	end
	return nil
end

-- Whether this profile has chosen a uniform (the first-join pick, or any uniform equipped since).
function Rules.picked(profile: any): boolean
	return type(profile) == "table"
		and type(profile.seenHints) == "table"
		and profile.seenHints[Config.PickHint] == true
end

-- The first-join pick card shows while wearing is on, a spawn uniform can be worn and none is chosen.
function Rules.mustPick(profile: any): boolean
	if not (Config.Enabled and Config.WearEnabled) or Rules.picked(profile) then
		return false
	end
	for _, id in Config.Spawn do
		if not Rules.available(Config.ById[id]) then
			return false
		end
	end
	return true
end

function Rules.migrate(profile: any): any
	if type(profile) ~= "table" then
		return profile
	end
	if type(profile.equipped) ~= "table" then
		profile.equipped = {}
	end
	local chosen = profile.equipped.Uniform
	if type(chosen) == "string" then
		local recipe = Config.ById[chosen]
		if
			recipe == nil
			or (not recipe.starter and not (type(profile.owned) == "table" and profile.owned[chosen] == true))
		then
			profile.equipped.Uniform = Config.Default
		end
	else
		profile.equipped.Uniform = Config.Default
	end
	return profile
end

function Rules.wearAt(stop: number, phase: string): boolean
	return positiveInteger(stop)
		and positiveInteger(Config.WearStop)
		and stop >= Config.WearStop
		and (
			phase == "Junction"
			or phase == "Cruise"
			or phase == "Arrival"
			or phase == "Dwell"
			or phase == "LastCall"
			or phase == "Departure"
		)
end

-- The shirt and pants a body shows: the clean pair, or the worn pair once the run wears it in.
-- Nil when the pair is not usable, so the body keeps what it has.
function Rules.garments(recipe: Config.Recipe?, worn: boolean): (number?, number?)
	if recipe == nil then
		return nil, nil
	end
	local shirt = if worn then recipe.wornShirt else recipe.shirt
	local pants = if worn then recipe.wornPants else recipe.pants
	if not positiveInteger(shirt) or not positiveInteger(pants) then
		return nil, nil
	end
	return shirt, pants
end

function Rules.wear(stop: number, phase: string): boolean
	return Config.WearEnabled and Rules.wearAt(stop, phase)
end

return Rules

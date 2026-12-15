--!strict
--[[
	Puts equipped cosmetics on characters and chooses the train's livery.

	Livery rule: in a private server the owner's livery wins while they ride;
	otherwise the highest-ranked crew member wearing a non-default livery picks it.
	That is the crew's livery, seen by everyone in the issued one; a player wearing their own
	always sees theirs (owner 12-15, Controllers/LiveryController).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Cosmetics = require(Shared.Config.Cosmetics)
local Catalog = require(Shared.Logic.Catalog)
local CosmeticModels = require(Shared.Visual.CosmeticModels)
local CrewClothing = require(Shared.Visual.CrewClothing)
local CrewClothingConfig = require(Shared.Config.CrewClothing)
local CrewClothingRules = require(Shared.Logic.CrewClothing)

local DataService = require(script.Parent.DataService)
local Registry = require(script.Parent.Parent.Registry)

local CosmeticService = {}
local InjuryPresentation = require(Shared.Config.Injury).Presentation
local appliedSelections: { [Player]: string } = {}
local appliedCharacters: { [Player]: Model } = {}
local requestTokens: { [Player]: number } = {}

-- The uniform this player wears now, or nil for their own Roblox clothes. A hidden shelf wears
-- nothing, so turning the flags on never dresses players in a uniform they cannot see in the shop.
local function chosenUniform(player: Player): string?
	if Cosmetics.Hidden.Uniform then
		return nil
	end
	local profile = DataService.GetProfile(player)
	if profile == nil or not CrewClothingRules.picked(profile) then
		return nil -- own clothes until the first-join pick
	end
	local chosen = if type(profile.equipped.Uniform) == "string" then profile.equipped.Uniform else nil
	return CrewClothingRules.resolve(chosen, profile.owned)
end

local function selectionSignature(player: Player): string
	local profile = DataService.GetProfile(player)
	local equippedItems: { [string]: string } = if profile then profile.equipped else {}
	local parts = {}
	for _, category in { "Lantern", "Livery", "Uniform" } do
		if category == "Uniform" then
			parts[#parts + 1] = category .. ":" .. tostring(chosenUniform(player))
			continue
		end
		local override = player:GetAttribute("DevCosmetic_" .. category)
		parts[#parts + 1] = category
			.. ":"
			.. tostring(if type(override) == "string" then override else equippedItems[category])
	end
	return table.concat(parts, "|")
end

local function equipped(player: Player, category: string): Cosmetics.CosmeticDef
	local profile = DataService.GetProfile(player)
	if Cosmetics.Hidden[category] then
		return Cosmetics.ById[Cosmetics.Defaults[category]]
	end
	local id = if profile then profile.equipped[category] else nil
	local isStudio = RunService:IsStudio()
	local owned = if profile then profile.owned else {}
	if Catalog.devUnlocked(player.UserId, isStudio) then
		local override = player:GetAttribute("DevCosmetic_" .. category)
		local overrideDef = if type(override) == "string" then Cosmetics.ById[override] else nil
		if
			type(override) == "string"
			and overrideDef
			and overrideDef.category == category
			and Catalog.canUse(owned, override, player.UserId, isStudio)
		then
			id = override
		end
	end
	return Cosmetics.ById[id or ""] or Cosmetics.ById[Cosmetics.Defaults[category]]
end

local function attachLantern(model: Model, hip: BasePart, originalFrame: CFrame, character: Model)
	type LanternRecord = {
		part: BasePart,
		relative: CFrame,
		weld: Weld,
		glow: PointLight?,
		originalBrightness: number?,
	}
	local records: { LanternRecord } = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			local weld = Instance.new("Weld")
			weld.Name = "LanternWeld"
			weld.Part1 = part
			weld.C1 = CFrame.identity
			weld.Parent = part
			local glow = part:FindFirstChild("Glow")
			local pointLight = if glow and glow:IsA("PointLight") then glow else nil
			records[#records + 1] = {
				part = part,
				relative = originalFrame:ToObjectSpace(part.CFrame),
				weld = weld,
				glow = pointLight,
				originalBrightness = if pointLight then pointLight.Brightness else nil,
			}
			part.Anchored = false
		end
	end
	local hipOffset = hip.CFrame:ToObjectSpace(originalFrame)
	local function updateMount()
		local enabled = ReplicatedStorage:GetAttribute("LimbLoss") == true
		local missing = if enabled then character:GetAttribute("MissingArms") else nil
		local armName = if missing == "L" then "Right Arm" elseif missing == "R" then "Left Arm" else nil
		local arm = if armName then character:FindFirstChild(armName) :: BasePart? else nil
		local target = arm or hip
		local offset = if arm
			then CFrame.new(0, -InjuryPresentation.LanternHandDown, -InjuryPresentation.LanternHandForward)
			else hipOffset
		for _, record in records do
			record.weld.Part0 = target
			record.weld.C0 = offset * record.relative
			if record.glow and record.originalBrightness then
				record.glow.Brightness = record.originalBrightness
					* (if enabled and missing == "LR" then InjuryPresentation.BodyLanternBrightness else 1)
			end
		end
	end
	updateMount()
	local function changed()
		if model.Parent then
			updateMount()
		end
	end
	local missingConnection = character:GetAttributeChangedSignal("MissingArms"):Connect(changed)
	local flagConnection = ReplicatedStorage:GetAttributeChangedSignal("LimbLoss"):Connect(changed)
	model.Destroying:Connect(function()
		missingConnection:Disconnect()
		flagConnection:Disconnect()
	end)
end

function CosmeticService.Init() end

function CosmeticService.Start()
	local function watchCharacter(player: Player)
		player.CharacterAdded:Connect(function(character)
			-- CharacterAdded can fire before the rig has finished parenting its parts.
			-- Apply on the next task turn so respawns get the same cosmetics as the
			-- initial run spawn.
			task.defer(function()
				if player.Character == character then
					CosmeticService.Apply(player)
				end
			end)
		end)
	end
	for _, player in Players:GetPlayers() do
		watchCharacter(player)
	end
	Players.PlayerAdded:Connect(watchCharacter)
	local function onProfile(player: Player)
		local signature = selectionSignature(player)
		if appliedSelections[player] ~= signature then
			CosmeticService.Apply(player)
		end
		if not Registry.CrewService.IsMember(player) then
			CosmeticService.RefreshLivery()
		end
	end
	DataService.ProfileChanged:Connect(onProfile)
	DataService.ProfileLoaded:Connect(onProfile)
	Players.PlayerRemoving:Connect(function(player)
		appliedSelections[player] = nil
		appliedCharacters[player] = nil
		requestTokens[player] = nil
	end)
end

function CosmeticService.Apply(player: Player)
	local character = player.Character
	if
		character == nil
		or character:FindFirstChild("Head") == nil
		or (character:FindFirstChild("Torso") == nil and character:FindFirstChild("LowerTorso") == nil)
	then
		return
	end
	local signature = selectionSignature(player)
	local old = character:FindFirstChild("Cosmetics")
	requestTokens[player] = (requestTokens[player] or 0) + 1
	local token = requestTokens[player]
	if old and appliedCharacters[player] == character and appliedSelections[player] == signature then
		return
	end
	local uniform = chosenUniform(player)
	local uniformRecipe = if uniform then CrewClothingConfig.ById[uniform] else nil
	if uniformRecipe and not CrewClothing.Preload(uniformRecipe) then
		uniformRecipe = nil
	end
	if player.Character ~= character or requestTokens[player] ~= token then
		return
	end
	-- A uniform that cannot go on (a missing limb, bad data) falls back to the player's own clothes;
	-- the lantern below is still given, since it lights the way for the whole crew.
	if uniformRecipe == nil or CrewClothing.Apply(character, uniformRecipe) == nil then
		CrewClothing.Restore(character)
	end
	appliedSelections[player] = signature
	appliedCharacters[player] = character
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Cosmetics"
	folder.Parent = character

	local lower = character:FindFirstChild("LowerTorso") :: BasePart?
	local hip = lower or character:FindFirstChild("Torso") :: BasePart?
	if hip then
		-- at the belt: an R6 torso is one block, so its belt sits lower on it
		local belt = if lower then -0.15 else -0.75
		local lanternFrame = hip.CFrame * CFrame.new(hip.Size.X / 2 + 0.4, belt, 0.05)
		local lantern = CosmeticModels.lantern(equipped(player, "Lantern").look, lanternFrame)
		attachLantern(lantern, hip, lanternFrame, character)
		lantern.Parent = folder
	end
end

function CosmeticService.ChooseLivery(): Cosmetics.CosmeticDef
	local riders = Registry.CrewService.MemberPlayers()
	if #riders == 0 then
		riders = Players:GetPlayers()
	end
	if game.PrivateServerOwnerId ~= 0 then
		for _, player in riders do
			if player.UserId == game.PrivateServerOwnerId then
				return equipped(player, "Livery")
			end
		end
	end
	local best: Cosmetics.CosmeticDef? = nil
	local bestRank = -1
	for _, player in riders do
		local def = equipped(player, "Livery")
		if not def.default then
			local rank = DataService.Rank(player)
			if rank > bestRank then
				best, bestRank = def, rank
			end
		end
	end
	return best or Cosmetics.ById[Cosmetics.Defaults.Livery]
end

function CosmeticService.RefreshLivery()
	local def = CosmeticService.ChooseLivery()
	Registry.TrainService.ApplyLivery(def.look, def.id)
end

return CosmeticService

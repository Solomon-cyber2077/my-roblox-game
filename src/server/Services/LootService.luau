--!strict
--[[
	Container searches and world pickups on the active station.
	Every container rolls once, deterministically from the station seed, and the
	first crew member to finish the search takes the items.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Items = require(Shared.Config.Items)
local Loot = require(Shared.Config.Loot)
local Stations = require(Shared.Config.Stations)
local LayoutGen = require(Shared.Logic.LayoutGen)
local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)
local LootRoll = require(Shared.Logic.LootRoll)
local RunRules = require(Shared.Logic.RunRules)

local NetService = require(script.Parent.NetService)
local Registry = require(script.Parent.Parent.Registry)
local StationBuilder = require(script.Parent.Parent.Builders.StationBuilder)
local StationService = require(script.Parent.StationService)

local LootService = {}

type PromptEntry = { prompt: ProximityPrompt, slab: number }

local prompts: { PromptEntry } = {}
local active = false
local current: { built: StationBuilder.Built, plan: LayoutGen.Plan, prompts: { [number]: ProximityPrompt } }? =
	nil

-- A prompt's Triggered can be fired by a modified client from anywhere, so the server checks the
-- player is actually within the prompt's reach (plus slack for ping) before it hands anything over.
local function inReach(player: Player, prompt: ProximityPrompt): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local parent = prompt.Parent
	if root == nil or parent == nil or not parent:IsA("BasePart") then
		return false
	end
	if (root.Position - parent.Position).Magnitude > prompt.MaxActivationDistance + Loot.PromptReachSlack then
		return false
	end
	-- and nothing solid between their head and the thing (the prompt's own model doesn't count)
	local body = character :: Model -- set: root was found in it
	local head = body:FindFirstChild("Head") :: BasePart?
	local from = if head then head.Position else root.Position + Vector3.new(0, 1.5, 0)
	-- the whole container or pickup: the model it is the PrimaryPart of, else its nearest model
	local own: Instance = parent:FindFirstAncestorOfClass("Model") or parent
	local up = parent.Parent
	while up and up ~= workspace do
		if up:IsA("Model") and up.PrimaryPart == parent then
			own = up
			break
		end
		up = up.Parent
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { body, own }
	params.RespectCanCollide = true
	return workspace:Raycast(from, parent.Position - from, params) == nil
end

local function canInteractAnywhere(player: Player): boolean
	return active
		and RunRules.isStationOpen(Registry.RunDirector.Phase())
		and Registry.CrewService.IsAlive(player)
		and not Registry.CrewService.IsAboard(player)
end

local function canInteract(player: Player, prompt: ProximityPrompt): boolean
	return canInteractAnywhere(player) and inReach(player, prompt)
end

-- a loose item is one tap, so it can be grabbed on the run (owner's playtest, 11-08); searches stay held
local PICKUP_HOLD = 0

local function makePrompt(
	parent: BasePart,
	kind: string,
	objectText: string,
	actionText: string,
	hold: number,
	slab: number
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = hold
	prompt.MaxActivationDistance = 8
	-- no searching or picking up through a wall (owner, 11-10: found as an exploit)
	prompt.RequiresLineOfSight = true
	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt:SetAttribute("Action", kind)
	prompt.Parent = parent
	table.insert(prompts, { prompt = prompt, slab = slab })
	return prompt
end

-- floorY: the floor the pickup rests on, for a container on an upper floor; nil on the ground.
local function spawnPickup(
	itemId: string,
	position: Vector3,
	floorY: number?,
	allowed: ((Player) -> boolean)?
): boolean
	local built = StationService.Built()
	local plan = StationService.Plan()
	if built == nil or plan == nil then
		return false
	end
	local localPos = StationService.ToLocal(position)
	local slab = LayoutGen.slabAt(plan, localPos.X, math.max(localPos.Z, 0.5))
	if slab == nil or StationService.IsCollapsed(slab.id) then
		return false
	end
	local base = built.slabParts[slab.id]
	local z = math.max(localPos.Z, 1)
	local ground =
		StationService.ToWorld(localPos.X, (floorY or 0) + 0.75 + LayoutGen.groundAt(plan, localPos.X, z), z)
	local piece = StationBuilder.pickup(itemId, built.model, base, ground)
	local body = piece.PrimaryPart :: BasePart
	local prompt = makePrompt(body, "Pickup", Items[itemId].name, "Pick up", PICKUP_HOLD, slab.id)
	prompt.Triggered:Connect(function(player)
		if not canInteract(player, prompt) or piece.Parent == nil or (allowed and not allowed(player)) then
			return
		end
		local leftovers = Registry.InventoryService.Give(player, { itemId })
		if #leftovers == 0 then
			piece:Destroy()
			NetService.Fire("Fx", player, "Found", { items = { itemId } })
			Registry.TelemetryService.Looted(player)
		else
			NetService.Fire("Notify", player, "Warning", "Backpack full: 1 item left on the ground.")
		end
	end)
	return true
end

local function onSearch(
	player: Player,
	handle: StationBuilder.ContainerHandle,
	prompt: ProximityPrompt,
	stationSeed: number,
	anywhere: boolean? -- the Studio console's search skips the reach check
)
	if
		not (if anywhere then canInteractAnywhere(player) else canInteract(player, prompt))
		or handle.model:GetAttribute("Searched")
	then
		return
	end
	handle.model:SetAttribute("Searched", true)
	prompt.Enabled = false
	Registry.TelemetryService.Act(player, "opened", handle.def.kind)
	local archetype = Stations.List[(StationService.Plan() :: LayoutGen.Plan).archetype]
	local items = LootRoll.roll(
		handle.def.kind,
		handle.def.zone,
		archetype,
		LootRoll.seedFor(stationSeed, handle.def.id),
		-- the Stoker comes to this stop: more Flashbulbs to save someone from his grip
		if Registry.HollowService.StokerDue() then { Flashbulb = Tuning.BruteRemake.FlashbulbBoost } else nil
	)
	local leftovers = Registry.InventoryService.Give(player, items)
	if #items > 0 then
		Registry.TelemetryService.Looted(player)
	end
	local origin = handle.promptPart.Position
	for i, itemId in leftovers do
		local angle = i * 2.1
		spawnPickup(itemId, origin + Vector3.new(math.cos(angle) * 3, 0, math.sin(angle) * 3), handle.def.y)
	end
	NetService.Fire(
		"Fx",
		player,
		"Found",
		{ items = items, leftovers = leftovers, container = handle.def.kind }
	)
end

function LootService.Init() end

function LootService.Start()
	StationService.SlabCollapsed:Connect(function(slabId)
		for _, entry in prompts do
			if entry.slab == slabId then
				entry.prompt.Enabled = false
			end
		end
	end)
	StationService.Cleared:Connect(function()
		active = false
		current = nil
		table.clear(prompts)
	end)
end

-- Creates the search and pickup prompts for the station that just spawned.
function LootService.Activate(built: StationBuilder.Built, plan: LayoutGen.Plan)
	table.clear(prompts)
	active = true
	local searchPrompts: { [number]: ProximityPrompt } = {}
	current = { built = built, plan = plan, prompts = searchPrompts }
	Registry.HaulService.Activate(built, plan)
	for _, handle in built.containers do
		local def = Loot.Containers[handle.def.kind]
		local hold = LootRoll.holdSeconds(handle.def.kind, handle.def.zone)
		local prompt = makePrompt(handle.promptPart, "Search", def.name, "Search", hold, handle.def.slab)
		prompt:SetAttribute("Zone", handle.def.zone)
		searchPrompts[handle.def.id] = prompt
		prompt.Triggered:Connect(function(player)
			onSearch(player, handle, prompt, plan.seed)
		end)
	end
	for _, handle in built.loose do
		local body = handle.model.PrimaryPart :: BasePart
		local itemId = handle.item
		local prompt = makePrompt(body, "Pickup", Items[itemId].name, "Pick up", PICKUP_HOLD, handle.slab)
		prompt.Triggered:Connect(function(player)
			if not canInteract(player, prompt) or handle.model.Parent == nil then
				return
			end
			local leftovers = Registry.InventoryService.Give(player, { itemId })
			if #leftovers == 0 then
				handle.model:Destroy()
				NetService.Fire("Fx", player, "Found", { items = { itemId } })
			else
				NetService.Fire("Notify", player, "Warning", "Backpack full: 1 item left on the ground.")
			end
		end)
	end
end

-- Studio developer console: search the nearest unsearched container as if the prompt finished.
function LootService.DevSearchNearest(player: Player): boolean
	local state = current
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if state == nil or root == nil then
		return false
	end
	local best: StationBuilder.ContainerHandle? = nil
	local bestDistance = math.huge
	for _, handle in state.built.containers do
		if not handle.model:GetAttribute("Searched") and handle.model.Parent then
			local distance = (handle.promptPart.Position - root.Position).Magnitude
			if distance < bestDistance then
				best, bestDistance = handle, distance
			end
		end
	end
	if best == nil then
		return false
	end
	onSearch(player, best, state.prompts[best.def.id], state.plan.seed, true)
	return best.model:GetAttribute("Searched") == true
end

function LootService.DropAt(itemId: string, position: Vector3, allowed: ((Player) -> boolean)?): boolean
	return spawnPickup(itemId, position, nil, allowed)
end

return LootService

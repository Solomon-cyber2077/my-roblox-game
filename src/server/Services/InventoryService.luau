--!strict
--[[
	Backpacks. Holds each crew member's Inventory state, applies the pure rules
	in Logic/Inventory, deposits cargo into the train, and runs tool use.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local CarryPriority = require(Shared.Logic.CarryPriority)
local Items = require(Shared.Config.Items)
local Tuning = require(Shared.Config.Tuning)
local Inventory = require(Shared.Logic.Inventory)
local RunRules = require(Shared.Logic.RunRules)
local Types = require(Shared.Types)

local NetService = require(script.Parent.NetService)
local Registry = require(script.Parent.Parent.Registry)
local StateService = require(script.Parent.StateService)

type InventoryState = Types.InventoryState

local InventoryService = {}

local inventories: { [Player]: InventoryState } = {}
-- Items an arm's loss pushed out that could not be put down safely (no floor there): kept here,
-- never deleted, and handed back or set down as soon as there is room (Refit).
local held: { [Player]: { string } } = {}

local function set(player: Player, inv: InventoryState)
	local previous = inventories[player]
	local stamped = table.clone(inv)
	-- the hotbar's reorder requests name the revision they saw (CarryPriority.reorder)
	stamped.revision = (if previous then previous.revision or 0 else 0) + 1
	inv = stamped
	inventories[player] = inv
	StateService.SetPrivate(player, { "inventory" }, inv)
	Registry.CrewService.SetLoad(player, Inventory.used(inv))
end

function InventoryService.Init() end

function InventoryService.Start()
	NetService.Handle("UseItem", function(player, slot: number)
		InventoryService.Use(player, slot)
	end, function(player)
		return Registry.CrewService.IsAlive(player)
	end)
	NetService.Handle("UseGrabFlashbulb", function(player)
		-- Dropping valuables on a grab can shift the hotbar before the client sees the change.
		local slot = table.find(InventoryService.Get(player).items, "Flashbulb")
		if slot then
			InventoryService.Use(player, slot)
		end
	end, function(player)
		return Registry.CrewService.IsAlive(player) and Registry.HollowService.IsHeld(player)
	end)
	NetService.Handle("DropItem", function(player, slot: number)
		InventoryService.Drop(player, slot)
	end, function(player)
		return Registry.CrewService.IsAlive(player)
	end)
	-- the player's new priority order for their backpack (leftmost kept first); feature flag only
	NetService.Handle("ReorderItems", function(player, order: { number }, revision: number)
		if not Registry.InjuryService.Enabled() then
			return
		end
		local inv = InventoryService.Get(player)
		local items, why = CarryPriority.reorder(inv.items, inv.revision or 0, order, revision)
		if items == nil then
			if why == "Stale" then
				-- the backpack changed under them: resend it so the hotbar catches up
				StateService.SetPrivate(player, { "inventory" }, inv)
			end
			return
		end
		set(player, { items = items, capacity = inv.capacity })
	end, function(player)
		return Registry.CrewService.IsAlive(player) and not Registry.HollowService.IsHeld(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		inventories[player] = nil
		held[player] = nil
	end)
end

-- Replaces a backpack outright (the crew chest's stow and take, Services/TrainService).
function InventoryService.Set(player: Player, inv: InventoryState)
	set(player, inv)
end

function InventoryService.Get(player: Player): InventoryState
	return inventories[player] or Inventory.new()
end

function InventoryService.Capacity(): number
	return Tuning.Crew.BackpackSlots + Registry.TrainService.Derived().extraSlots
end

-- This player's ordinary capacity: the train's, less what their missing arms cost (InjuryService).
function InventoryService.CapacityFor(player: Player): number
	return Registry.InjuryService.Capacity(player, InventoryService.Capacity())
end

function InventoryService.Reset(player: Player)
	held[player] = nil
	set(player, Inventory.new(InventoryService.CapacityFor(player)))
end

function InventoryService.Clear(player: Player)
	held[player] = nil
	set(player, Inventory.new(InventoryService.CapacityFor(player)))
end

--[[
	Fits the backpack to the player's current capacity. When it shrank below what they carry,
	whole rightmost entries are dropped first (CarryPriority.overflow) where they stand, with a
	receipt. An item that cannot be put down safely is held for them (`held`) rather than lost,
	and comes back as soon as there is room.
]]
function InventoryService.Refit(player: Player)
	local inv = InventoryService.Get(player)
	local capacity = InventoryService.CapacityFor(player)
	local kept, dropped = CarryPriority.overflow(inv.items, capacity)
	local waiting = held[player]
	if #dropped == 0 and waiting == nil and inv.capacity == capacity then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local placed: { string } = {}
	local keep: { string } = {}
	for i, itemId in dropped do
		local angle = i * 2.4
		local spot = if root
			then root.Position + Vector3.new(math.cos(angle) * 3, 0, math.sin(angle) * 3)
			else nil
		if spot and Registry.LootService.DropAt(itemId, spot) then
			table.insert(placed, itemId)
		else
			table.insert(keep, itemId)
		end
	end
	local nextInv: InventoryState = { items = kept, capacity = capacity }
	-- held items come back first while there is room
	if waiting then
		local leftovers
		nextInv, leftovers = Inventory.addMany(nextInv, waiting)
		for _, itemId in leftovers do
			table.insert(keep, itemId)
		end
	end
	if #keep > 0 then
		held[player] = keep
	else
		held[player] = nil
	end
	set(player, nextInv)
	if #placed > 0 then
		NetService.Fire("Fx", player, "DropReceipt", { items = placed })
	end
	if #keep > 0 and #dropped > 0 then
		NetService.Fire(
			"Notify",
			player,
			"Info",
			"Some things could not be set down here; you will get them back."
		)
	end
end

function InventoryService.RefreshCapacity()
	for player in inventories do
		InventoryService.Refit(player)
	end
end

-- Adds items; returns the ones that did not fit.
function InventoryService.Give(player: Player, items: { string }): { string }
	local inv, leftovers = Inventory.addMany(InventoryService.Get(player), items)
	if #leftovers < #items then
		set(player, inv)
		local spare = table.clone(leftovers)
		for _, itemId in items do
			local i = table.find(spare, itemId)
			if i then
				table.remove(spare, i)
			else
				Registry.TelemetryService.Act(player, "picked", itemId)
			end
		end
	end
	return leftovers
end

function InventoryService.Has(player: Player, itemId: string): boolean
	return Inventory.indexOf(InventoryService.Get(player), itemId) ~= nil
end

function InventoryService.Consume(player: Player, itemId: string): boolean
	local inv = InventoryService.Get(player)
	local index = Inventory.indexOf(inv, itemId)
	if index == nil then
		return false
	end
	local nextInv = Inventory.removeAt(inv, index)
	set(player, nextInv)
	return true
end

local SPILL_QUIET = 8 -- seconds between one player's "bunker full" lines
local spillToldAt: { [Player]: number } = {}
game:GetService("Players").PlayerRemoving:Connect(function(player)
	spillToldAt[player] = nil
end)

-- Moves cargo into the train, and relics too with `withRelics` (the strongbox). Called while aboard.
function InventoryService.DepositCargo(player: Player, withRelics: boolean?)
	local inv = InventoryService.Get(player)
	if not Inventory.hasCargo(inv, withRelics) then
		return
	end
	local kept, cargo = Inventory.splitCargo(inv, withRelics)
	set(player, kept)
	local receipt = Registry.TrainService.Deposit(cargo)
	Registry.CrewService.RecordDeposit(player, receipt)
	for _, itemId in cargo do
		Registry.TelemetryService.Act(player, "deposited", itemId)
	end
	NetService.Fire("Fx", player, "Deposit", receipt)
	-- one line to the player who spilled it, in whole coal, at most every few seconds: every deposit into a
	-- full bunker told the whole crew, with tenths, about 15 times over (owner's phone run, 12-08)
	if receipt.coalWasted > 0 then
		local now = os.clock()
		if now - (spillToldAt[player] or -math.huge) > SPILL_QUIET then
			spillToldAt[player] = now
			NetService.Fire("Notify", player, "Warning", "Bunker full: the extra coal spilled.")
		end
	end
end

function InventoryService.Use(player: Player, slot: number)
	local inv = InventoryService.Get(player)
	local itemId = inv.items[slot]
	if itemId == nil then
		return
	end
	local def = Items[itemId]
	local character = player.Character
	local carriers = if character then character:GetAttribute("PayrollCarriers") else nil
	if typeof(carriers) == "number" and carriers == 1 and def.kind == "Tool" and def.use ~= nil then
		-- both hands on the payroll crate: the dull knock says no (Config/Audio Deny)
		NetService.Fire("Fx", player, "Sound", { cue = "Deny" })
		return
	end
	if def.kind ~= "Tool" then
		return
	end
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid == nil or root == nil then
		return
	end
	Registry.TelemetryService.Act(player, "used", itemId)
	if def.use == "Heal" and Registry.InjuryService.NeedsArm(player) then
		-- an arm to bring back: a two-second treatment, spent only when it completes
		Registry.InjuryService.BeginSelfHeal(player)
	elseif def.use == "Heal" then
		if humanoid.Health >= humanoid.MaxHealth then
			NetService.Fire("Notify", player, "Warning", "You are already at full health.")
			NetService.Fire("Fx", player, "Sound", { cue = "Deny" })
			return
		end
		set(player, (Inventory.removeAt(inv, slot)))
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + Tuning.Tools.TonicHeal)
		NetService.Fire("Fx", player, "Heal", {})
	elseif def.use == "Stun" then
		set(player, (Inventory.removeAt(inv, slot)))
		local stunned = Registry.HollowService.Stun(
			root.Position,
			Tuning.Tools.FlashRadius,
			Tuning.Tools.FlashStunSeconds
		)
		NetService.FireAll(
			"Fx",
			"Flash",
			{ position = root.Position, radius = Tuning.Tools.FlashRadius, count = stunned }
		)
	elseif def.use == "Rescue" then
		if Registry.TutorialService.Once(player, "Flares") then
			NetService.Fire("Notify", player, "Info", "Fire flares at the signal mast on the brake van.")
		end
	end
end

function InventoryService.Drop(player: Player, slot: number)
	local character = player.Character
	local carriers = if character then character:GetAttribute("PayrollCarriers") else nil
	if typeof(carriers) == "number" and carriers > 0 then
		return
	end
	local phase = Registry.RunDirector.Phase()
	if not RunRules.isStationOpen(phase) or Registry.CrewService.IsAboard(player) then
		return
	end
	local inv = InventoryService.Get(player)
	local nextInv, itemId = Inventory.removeAt(inv, slot)
	if itemId == nil then
		return
	end
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return
	end
	local at = root.Position + root.CFrame.LookVector * 3
	if Registry.LootService.DropAt(itemId, at) then
		set(player, nextInv)
		Registry.TelemetryService.Act(player, "dropped", itemId)
		-- heard by everyone near where it landed (Config/Audio ItemDrop)
		NetService.FireAll("Fx", "Sound", { cue = "ItemDrop", position = at - Vector3.new(0, 2.5, 0) })
	end
end

return InventoryService

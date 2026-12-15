--!strict
--[[
	The Outfitter. Brass purchases and equipping go through Logic/Catalog checks.
	Robux purchases use developer products with idempotent receipts: a receipt is
	only reported granted after the profile holding it has been saved.

	Product and game pass ids are bound in Config/Cosmetics after publishing; until
	then those items show as "Coming soon" and no prompt is possible.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Cosmetics = require(Shared.Config.Cosmetics)
local CrewClothing = require(Shared.Config.CrewClothing)
local Supplies = require(Shared.Config.Supplies)
local SupplyLogic = require(Shared.Logic.Supplies)
local Tuning = require(Shared.Config.Tuning)
local Catalog = require(Shared.Logic.Catalog)

local DataService = require(script.Parent.DataService)
local NetService = require(script.Parent.NetService)
local Registry = require(script.Parent.Parent.Registry)

local ShopService = {}

-- a developer product grants one item, or a pack's three (Config/Cosmetics Packs)
local productToItems: { [number]: { string } } = {}
local passToItem: { [number]: string } = {}

local function canShop(player: Player): boolean
	return DataService.GetProfile(player) ~= nil and not Registry.CrewService.IsAlive(player)
end

local function grant(player: Player, itemId: string)
	DataService.Update(player, function(p)
		p.owned[itemId] = true
	end)
	NetService.Fire("Fx", player, "Purchased", { id = itemId })
end

local function trimReceipts(receipts: { [string]: number })
	local list: { { id: string, at: number } } = {}
	for id, at in receipts do
		table.insert(list, { id = id, at = at })
	end
	if #list <= Tuning.Data.ReceiptHistory then
		return
	end
	table.sort(list, function(a, b)
		return a.at < b.at
	end)
	for i = 1, #list - Tuning.Data.ReceiptHistory do
		receipts[list[i].id] = nil
	end
end

local function processReceipt(receipt: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if player == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local profile = DataService.WaitForProfile(player, 15)
	if profile == nil or not DataService.IsOnline(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(receipt.PurchaseId)
	if profile.receipts[purchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local items = productToItems[receipt.ProductId]
	if items == nil then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	DataService.Update(player, function(p)
		for _, itemId in items do
			p.owned[itemId] = true
		end
		p.receipts[purchaseId] = os.time()
		trimReceipts(p.receipts)
	end)
	if not DataService.SaveNow(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	for _, itemId in items do
		NetService.Fire("Fx", player, "Purchased", { id = itemId })
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local function syncGamePasses(player: Player)
	for passId, itemId in passToItem do
		local ok, owns =
			pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, passId)
		if ok and owns then
			local profile = DataService.GetProfile(player)
			if profile and not profile.owned[itemId] then
				DataService.Update(player, function(p)
					p.owned[itemId] = true
				end)
			end
		end
	end
end

function ShopService.Init()
	for _, def in Cosmetics.List do
		if def.robux and def.robux.productId then
			productToItems[def.robux.productId] = { def.id }
		end
		if def.gamePass and def.gamePass.id then
			passToItem[def.gamePass.id] = def.id
		end
	end
	for _, pack in Cosmetics.Packs do
		local productId = pack.robux.productId
		if productId then
			productToItems[productId] = { pack.livery, pack.uniform, pack.lantern }
		end
	end
end

function ShopService.Start()
	NetService.Handle("ShopPurchase", function(player, itemId: string)
		local profile = DataService.GetProfile(player)
		if profile == nil then
			return
		end
		if Catalog.devUnlocked(player.UserId, RunService:IsStudio()) then
			return
		end
		local day = Catalog.dayNumber(os.time())
		local check, price = Catalog.canBuyWithBrass(profile.owned, profile.brass, itemId, day)
		if check ~= "Ok" or price == nil then
			local messages = {
				Brass = "Not enough Brass yet. Finish runs to earn more.",
				Owned = "You already own that.",
				NotForBrass = "That item is earned another way.",
			}
			NetService.Fire("Notify", player, "Warning", messages[check] or "That item is unavailable.")
			return
		end
		DataService.Update(player, function(p)
			p.brass -= price
			p.owned[itemId] = true
		end)
		NetService.Fire("Fx", player, "Purchased", { id = itemId, price = price })
		Registry.TelemetryService.Brass(player, "Sink", price, profile.brass, itemId)
		Registry.TelemetryService.Feature(player, "shop", "bought")
	end, canShop)

	NetService.Handle("ShopEquip", function(player, itemId: string)
		local profile = DataService.GetProfile(player)
		local def = Cosmetics.ById[itemId]
		local isDev = Catalog.devUnlocked(player.UserId, RunService:IsStudio())
		if profile == nil or def == nil or Cosmetics.Defaults[def.category] == nil then
			return
		end
		if not Catalog.canUse(profile.owned, itemId, player.UserId, RunService:IsStudio()) then
			return
		end
		-- Keep the selection in the profile even for dev-unlocked cosmetics so it
		-- survives a reserved-server teleport and later character rebuilds.
		DataService.Update(player, function(p)
			p.equipped[def.category] = itemId
			if def.category == "Uniform" then
				p.seenHints[CrewClothing.PickHint] = true -- the first-join pick, or any later choice
			end
		end)
		Registry.TelemetryService.Feature(player, "cosmetics", "equipped")
		if isDev then
			player:SetAttribute("DevCosmetic_" .. def.category, itemId)
		end
		if def.category == "Livery" then
			Registry.CosmeticService.RefreshLivery()
		else
			Registry.CosmeticService.Apply(player)
		end
	end, function(player)
		return DataService.GetProfile(player) ~= nil
	end)

	-- Roblox Plus: Roblox's own prompt; a player already subscribed is not asked again
	NetService.Handle("PlusPrompt", function(player)
		if not Cosmetics.PlusPromptShown then
			return
		end
		local read, subscribed = pcall(function(): any
			return (player :: any).HasRobloxSubscription
		end)
		if read and subscribed == true then
			return
		end
		local shown, err = pcall(function()
			(MarketplaceService :: any):PromptRobloxSubscriptionPurchase(player)
		end)
		if not shown then
			warn(`ShopService: Plus prompt failed: {err}`)
		end
	end)

	-- Robux gifts: Roblox's transfer prompt for a Plus member to another player in this server. The
	-- receiver hears who sent it once the sender's receipt lands.
	local pendingGifts: { [string]: { from: number, to: number, amount: number } } = {}
	NetService.Handle("GiftRobux", function(player, receiverId: string, index: number)
		local amount = Cosmetics.GiftAmounts[index]
		local userId = tonumber(receiverId)
		if not Cosmetics.GiftsShown or amount == nil or userId == nil or userId == player.UserId then
			return
		end
		if Players:GetPlayerByUserId(userId) == nil then
			NetService.Fire("Notify", player, "Warning", "That player has left the server.")
			return
		end
		local ok, requestId = pcall(function(): any
			return (MarketplaceService :: any):PromptRobuxTransferAsync(player, userId, amount)
		end)
		if ok and type(requestId) == "string" then
			pendingGifts[requestId] = { from = player.UserId, to = userId, amount = amount }
		elseif not ok then
			warn(`ShopService: gift prompt failed: {requestId}`)
		end
	end)
	Players.PlayerRemoving:Connect(function(leaving)
		for id, gift in pendingGifts do
			if gift.from == leaving.UserId then
				pendingGifts[id] = nil
			end
		end
	end)
	local bound, bindError = pcall(function()
		local service = MarketplaceService :: any
		local processed = (Enum :: any).ReceiptDecision.Processed
		service:BindReceiptHandler((Enum :: any).ReceiptType.RobuxTransferSender, function(receipt: any)
			local id = receipt.TransferRequestId
			local gift = if type(id) == "string" then pendingGifts[id] else nil
			if gift then
				pendingGifts[id] = nil
			end
			local sender = Players:GetPlayerByUserId(receipt.PlayerId)
			local receiver = gift and Players:GetPlayerByUserId(gift.to)
			if gift and sender and receiver then
				NetService.Fire(
					"Notify",
					receiver,
					"Info",
					`{sender.DisplayName} sent you {gift.amount} Robux.`
				)
			end
			return processed
		end)
		service:BindReceiptHandler((Enum :: any).ReceiptType.RobuxTransferReceiver, function()
			return processed
		end)
	end)
	if not bound then
		warn(`ShopService: gift receipts not bound: {bindError}`)
	end

	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local itemId = passToItem[passId]
		if purchased and itemId then
			grant(player, itemId)
		end
	end)
	DataService.ProfileLoaded:Connect(function(player)
		task.spawn(syncGamePasses, player)
	end)
end

-- The hall's Supplies prompt: packs the offered supply for the next run, or clears it. Free: the
-- Brass is taken at the run's first spawn (ShopService.SettleSupply).
function ShopService.ToggleSupply(player: Player)
	if not Supplies.Enabled or not canShop(player) then
		return
	end
	local packed: string? = nil
	DataService.Update(player, function(p)
		p.supply = SupplyLogic.toggle(p.supply)
		packed = p.supply
	end)
	DataService.SaveNow(player)
	if packed then
		local supply = Supplies.Items[packed :: string]
		NetService.Fire(
			"Notify",
			player,
			"Info",
			`{supply.name} packed for your next run: {supply.brass} Brass when you board.`
		)
	else
		NetService.Fire("Notify", player, "Info", "Supplies unpacked. You board as usual.")
	end
end

-- At a player's first place in this run's crew: charges and hands over what they packed, once.
-- The reservation is cleared whatever happens, so the next ticket starts empty.
function ShopService.SettleSupply(player: Player)
	local profile = DataService.GetProfile(player)
	if profile == nil or profile.supply == nil then
		return
	end
	local verdict, supply = SupplyLogic.settle(Supplies.Enabled, profile.supply, profile.brass)
	DataService.Update(player, function(p)
		p.supply = nil
	end)
	if verdict == "NoBrass" and supply then
		NetService.Fire(
			"Notify",
			player,
			"Warning",
			`Not enough Brass for {supply.name}. You kept your Brass.`
		)
		return
	end
	if verdict ~= "Ok" or supply == nil then
		return
	end
	if #Registry.InventoryService.Give(player, { supply.item }) > 0 then
		NetService.Fire("Notify", player, "Warning", `No room for {supply.name}. You kept your Brass.`)
		return
	end
	local balance = profile.brass
	DataService.Update(player, function(p)
		p.brass -= supply.brass
	end)
	NetService.Fire("Notify", player, "Info", `{supply.name} is in your pack.`)
	Registry.TelemetryService.Brass(player, "Sink", supply.brass, balance, `supply_{supply.id}`)
end

return ShopService

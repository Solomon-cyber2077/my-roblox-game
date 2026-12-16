--!strict
local ClothingConfig = require(game:GetService("ReplicatedStorage").Shared.Config.CrewClothing)
local ClothingRules = require(game:GetService("ReplicatedStorage").Shared.Logic.CrewClothing)
--[[
	The Outfitter (cosmetic shop).

	Flow: category tab -> item grid -> preview + action. Every card in the grid is a locker
	tag: a thumbnail of the thing itself (the lantern or the hat turning on a milliner's
	dummy, or the paint colours as swatches) over a card-stock label stamped with where
	it comes from (issued, bought, earned, founder), a lamp lit when it is equipped. The action button always
	says exactly what will happen: BUY 600, EQUIP, EQUIPPED, RANK 15, EARN IT
	(milestone and charter items show their unlock path), ROBUX 149, or COMING
	SOON for paid items whose product id is not bound yet. Purchases are
	confirmed by the server (Fx "Purchased"); failures arrive as notifications.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Cosmetics = require(Shared.Config.Cosmetics)
local Titles = require(Shared.Config.Titles)
local Tuning = require(Shared.Config.Tuning)
local Catalog = require(Shared.Logic.Catalog)
local LobbyPresence = require(Shared.Logic.LobbyPresence)
local Milestones = require(Shared.Logic.Milestones)
local Rank = require(Shared.Logic.Rank)
local Format = require(Shared.Util.Format)
local CosmeticModels = require(Shared.Visual.CosmeticModels)
local CosmeticPreview = require(Shared.Visual.CosmeticPreview)
local CosmeticMotion = require(Shared.Visual.CosmeticMotion)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local PlusPin = require(script.Parent.PlusPin)
local Menu = require(script.Parent.Menu)
local Modal = require(script.Parent.Modal)
local Overlay = require(script.Parent.Overlay)
local Theme = require(script.Parent.Theme)
local TitleOutfitter = require(script.Parent.TitleOutfitter)
local Ui = require(script.Parent.Ui)

local Outfitter = {}

local AMBIENT = Color3.fromRGB(112, 116, 122) -- the viewports' light: neutral, so colours read true
local LIGHT = Color3.fromRGB(240, 244, 248)
local TILES = Tuning.ShopTiles
-- with ShopTiles on, the picked card is the same card stock raised into the lamp, not tinted
local STOCK_INSET = 11
local PAPER_LIT = Color3.fromRGB(210, 180, 128)

-- each card's stock serial, printed in its corner like a ticket's number: its place in the catalogue
local SERIAL: { [string]: number } = {}
for i, def in Cosmetics.List do
	SERIAL[def.id] = i
end

local modal: Modal.Modal

-- lamp-lit text on dark leather gets a soft soot outline so it holds on a small phone screen
local function legible<T>(label: T): T
	Ui.stroke(Color3.fromRGB(10, 6, 4), 1.5, 0.35).Parent = label :: any
	return label
end
local selectedCategory = "Lantern"
local selectedId: string? = nil

-- The server's clock, not the device's: ShopService prices by the server's day, so a phone with a
-- wrong clock (or a purchase near UTC midnight) still shows the price it will be charged.
local function today(): number
	return Catalog.dayNumber(math.floor(workspace:GetServerTimeNow()))
end

-- A limited sale that has ended: the item is retired, owners keep it.
local function retired(def: Cosmetics.CosmeticDef): boolean
	return def.saleEnds ~= nil and workspace:GetServerTimeNow() >= def.saleEnds
end

local function descriptionOf(def: Cosmetics.CosmeticDef): string
	return if retired(def) and def.afterSale then def.afterSale else def.description
end

-- Robux prices as Roblox will charge them (regional prices and price tests included), read once per
-- product; the catalog price shows until the answer arrives or if the lookup fails.
local livePrice: { [string]: number } = {}
local priceAsked: { [string]: boolean } = {}
local priceArrived: (() -> ())? = nil
local function robuxPrice(isPass: boolean, id: number, fallback: number): number
	local key = `{if isPass then "pass" else "product"}:{id}`
	local known = livePrice[key]
	if known then
		return known
	end
	if not priceAsked[key] then
		priceAsked[key] = true
		task.spawn(function()
			local infoType = if isPass then Enum.InfoType.GamePass else Enum.InfoType.Product
			local market = MarketplaceService :: any
			-- the Async call returns the player's regional price; older engines only have GetProductInfo
			local ok, info = pcall(function()
				return market:GetProductInfoAsync(id, infoType)
			end)
			if not ok then
				ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(id, infoType)
				end)
			end
			if ok and typeof(info) == "table" and typeof(info.PriceInRobux) == "number" then
				livePrice[key] = info.PriceInRobux
				if priceArrived then
					priceArrived()
				end
			end
		end)
	end
	return fallback
end

local function canUse(owned: { [string]: boolean }, id: string): boolean
	return Catalog.canUse(owned, id, Players.LocalPlayer.UserId, RunService:IsStudio())
end

local function effectiveProfile(profile: any): any
	if not Catalog.devUnlocked(Players.LocalPlayer.UserId, RunService:IsStudio()) then
		return profile
	end
	local result = table.clone(profile)
	result.equipped = table.clone(profile.equipped or {})
	for _, category in Cosmetics.Categories do
		local id = Players.LocalPlayer:GetAttribute("DevCosmetic_" .. category)
		if type(id) == "string" then
			result.equipped[category] = id
		end
	end
	return result
end

local function sound(cue: string)
	if TILES.Enabled and Registry.AudioController then
		Registry.AudioController.Play(cue)
	end
end

-- With ShopTiles on, a BUY the purse can't cover also shows a refusal slip in the middle of the
-- screen: card stock stamped in oxblood, never naming the piece. One slip, reused; it fades itself.
local REFUSAL = "NOT ENOUGH BRASS.\nThe Outfitter won't sell on credit."
local refusalSlip: Frame? = nil
local refusalShown = 0

local function refuse()
	if not TILES.Enabled or not modal then
		return
	end
	local TweenService = game:GetService("TweenService")
	local slip = refusalSlip
	if not slip then
		local made = Ui.new("Frame", {
			Name = "RefusalSlip",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(340, 92),
			BackgroundColor3 = Theme.Color.paper,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 60,
			Rotation = -2,
			Parent = modal.frame,
		}, {
			Ui.corner() :: Instance,
			Ui.stroke(Theme.Color.oxblood, 2, 1) :: Instance,
			Ui.new("TextLabel", {
				Name = "Words",
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -24, 1, -16),
				Position = UDim2.fromOffset(12, 8),
				FontFace = Theme.Font.type,
				Text = REFUSAL,
				TextColor3 = Theme.Color.oxblood,
				TextTransparency = 1,
				TextScaled = true,
				TextWrapped = true,
				ZIndex = 61,
			}),
		})
		refusalSlip = made
		slip = made
	end
	local frame = slip :: Frame
	local words = frame:FindFirstChild("Words") :: TextLabel
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	refusalShown += 1
	local shown = refusalShown
	local quick = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	frame.Size = UDim2.fromOffset(372, 101)
	TweenService:Create(frame, quick, { BackgroundTransparency = 0.04, Size = UDim2.fromOffset(340, 92) })
		:Play()
	TweenService:Create(words, quick, { TextTransparency = 0 }):Play()
	TweenService:Create(stroke, quick, { Transparency = 0 }):Play()
	task.delay(1.6, function()
		if shown ~= refusalShown then
			return
		end
		local slow = TweenInfo.new(0.4)
		TweenService:Create(frame, slow, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(words, slow, { TextTransparency = 1 }):Play()
		TweenService:Create(stroke, slow, { Transparency = 1 }):Play()
	end)
end

-- The shop's plain stock carries the item's origin, a serial and an ownership punch.
local function finishCard(label: GuiObject, def: Cosmetics.CosmeticDef, owned: boolean)
	local inner = STOCK_INSET
	local word = Ui.text({
		Text = string.upper(def.origin or ""),
		Font = Theme.Font.bodyBold,
		TextSize = 12,
		Color = Theme.Color.inkSoft,
		Position = UDim2.fromOffset(inner, inner - 1),
		Size = UDim2.new(1, -2 * inner, 0, 14),
	})
	word.ZIndex = 36
	word.Parent = label
	local serial = Ui.text({
		Text = `No. {string.format("%03d", SERIAL[def.id] or 0)}`,
		TextSize = 11,
		Color = Theme.Color.inkSoft,
		Position = UDim2.new(1, -inner, 1, -inner),
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(60, 14),
		XAlign = Enum.TextXAlignment.Right,
	})
	serial.ZIndex = 36
	serial.Parent = label
	if owned then
		-- the conductor's clippers through the card: the soot behind shows in the hole
		Ui.new("ImageLabel", {
			Name = "Punch",
			Size = UDim2.fromOffset(TILES.Punch, TILES.Punch),
			Position = UDim2.new(1, -inner, 0, inner + 2),
			AnchorPoint = Vector2.new(1, 0),
			BackgroundTransparency = 1,
			Image = Theme.Image.punch,
			ImageColor3 = Theme.Color.steel,
			ImageTransparency = 0.1,
			ZIndex = 36,
			Parent = label,
		})
	end
end

function Outfitter.mount(gui: ScreenGui)
	local State = Registry.StateController
	modal = Modal.new(gui, "Outfitter", Vector2.new(860, 560))

	local balance = Ui.text({
		Text = "",
		Font = Theme.Font.display,
		TextSize = 24,
		Color = Theme.Color.brassLight,
		Position = UDim2.new(1, -130, 0, 0),
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.fromOffset(220, 52),
		XAlign = Enum.TextXAlignment.Right,
	})
	balance.ZIndex = 34
	legible(balance)
	balance.Parent = modal.header

	-- Roblox Plus: opens Roblox's own subscription prompt (ShopService); not shown to subscribers
	local read, subscribed = pcall(function(): any
		return (Players.LocalPlayer :: any).HasRobloxSubscription
	end)
	if read and subscribed == true and Cosmetics.GiftsShown then
		-- Plus members can send Robux instead: pick a player and an amount, Roblox's prompt does the rest
		local panel = Ui.new("Frame", {
			Name = "GiftPanel",
			Size = UDim2.fromOffset(300, 300),
			Position = UDim2.new(1, -16, 0, 0),
			AnchorPoint = Vector2.new(1, 0),
			BackgroundColor3 = Theme.Color.leather,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 40,
			Parent = modal.body,
		})
		Ui.corner(2).Parent = panel
		Ui.padding(10, 10, 10, 10).Parent = panel
		Ui.list(Enum.FillDirection.Vertical, 6).Parent = panel
		local chosen: Player? = nil
		local function fill()
			for _, child in panel:GetChildren() do
				if child:IsA("GuiObject") then
					child:Destroy()
				end
			end
			local heading = Ui.text({
				Text = if chosen then `Send Robux to {chosen.DisplayName}` else "Send Robux to",
				Font = Theme.Font.display,
				TextSize = 18,
				Color = Theme.Color.brassLight,
				LayoutOrder = 0,
			})
			heading.ZIndex = 41
			legible(heading)
			heading.Parent = panel
			PlusPin.beside(heading, 16)(chosen)
			local entries: { { label: string, player: Player?, pick: () -> () } } = {}
			if chosen == nil then
				for _, other in Players:GetPlayers() do
					if other ~= Players.LocalPlayer then
						table.insert(entries, {
							label = other.DisplayName,
							player = other,
							pick = function()
								chosen = other
								fill()
							end,
						})
					end
				end
				if #entries == 0 then
					local none = legible(
						Ui.text({ Text = "No one else is in this server.", TextSize = 16, LayoutOrder = 1 })
					)
					none.ZIndex = 41
					none.Parent = panel
				end
			else
				for index, amount in Cosmetics.GiftAmounts do
					table.insert(entries, {
						label = `{amount} Robux`,
						pick = function()
							local target = chosen :: Player
							panel.Visible = false
							chosen = nil
							Net.Fire("GiftRobux", tostring(target.UserId), index)
						end,
					})
				end
			end
			for order, entry in entries do
				if order > 6 then
					break
				end
				local row = Ui.button(entry.label, "Secondary", entry.pick, {
					Size = UDim2.new(1, 0, 0, 32),
					TextSize = 17,
					LayoutOrder = order,
				})
				row.ZIndex = 41
				row.Parent = panel
				if entry.player then
					PlusPin.beside(row, 16)(entry.player)
				end
			end
		end
		local gift = Ui.button("GIFT ROBUX", "Secondary", function()
			chosen = nil
			fill()
			panel.Visible = not panel.Visible
		end, {
			Name = "GiftButton",
			Size = UDim2.fromOffset(170, 38),
			Position = UDim2.new(1, -360, 0, 7),
			AnchorPoint = Vector2.new(1, 0),
			TextSize = 18,
		})
		gift.ZIndex = 34
		gift.Parent = modal.header
	elseif Cosmetics.PlusPromptShown and not (read and subscribed == true) then
		local plus = Ui.new("TextButton", {
			Name = "PlusButton",
			Text = "ROBLOX PLUS",
			TextColor3 = Theme.Color.bone,
			FontFace = Theme.Font.display,
			TextSize = 20,
			AutoButtonColor = false,
			Size = UDim2.fromOffset(166, 38),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Theme.Color.lacquer,
			BorderSizePixel = 0,
			ZIndex = 34,
			SelectionImageObject = Ui.new("Frame", { BackgroundTransparency = 1 }),
		})
		plus:SetAttribute("Keyed", true)
		Ui.corner(4).Parent = plus
		local rim = Ui.stroke(Theme.Color.brass, 2, 0)
		rim.Parent = plus
		local function lit(on: boolean)
			rim.Color = if on then Theme.Color.brassLight else Theme.Color.brass
		end
		plus.MouseEnter:Connect(function()
			lit(true)
		end)
		plus.MouseLeave:Connect(function()
			lit(false)
		end)
		plus.SelectionGained:Connect(function()
			lit(true)
		end)
		plus.SelectionLost:Connect(function()
			lit(false)
		end)
		plus.MouseButton1Down:Connect(function()
			if Registry.AudioController then
				Registry.AudioController.Tap("MenuClick")
			end
		end)
		plus.Activated:Connect(function()
			Net.Fire("PlusPrompt")
		end)
		plus.Parent = modal.header
	end

	local tabs = Ui.new(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, ZIndex = 32, Parent = modal.body }
	)
	Ui.list(Enum.FillDirection.Horizontal, 8).Parent = tabs
	local titlePanel, renderTitles = TitleOutfitter.mount(modal.body, modal.frame)
	local player = Players.LocalPlayer
	local inLobby = LobbyPresence.isPresent(player)
	local hasUnread = false
	local titlesTabDot: Frame? = nil
	local notified: { [string]: boolean } = {}

	local function refreshTitleNotifications()
		local profile = State.GetPrivate({ "profile" }) or {}
		local rank = profile.rank or 1
		local visited = (profile.equippedTitle or "") ~= ""
		local newCount = 0
		local newName = ""
		hasUnread = false
		for _, title in Titles.List do
			if Titles.isUnread(title, rank, visited, profile.seenHints, (profile.stats or {}).firstLines) then
				hasUnread = true
				if inLobby and not notified[title.id] then
					notified[title.id] = true
					newCount += 1
					newName = title.name
				end
			end
		end
		if newCount > 0 then
			Overlay.feed(
				"Upgrade",
				if newCount == 1 then `Title earned · {newName}` else `{newCount} titles earned · Outfitter`
			)
		end
		if titlesTabDot then
			titlesTabDot.Visible = inLobby and hasUnread
		end
		Menu.refreshUnread()
	end

	Menu.add("OUTFITTER", 29, Outfitter.open, function()
		return inLobby
	end, function()
		return hasUnread
	end)

	local grid = Ui.new("ScrollingFrame", {
		Size = UDim2.new(0.58, 0, 1, -48),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ZIndex = 32,
		Parent = modal.body,
	})
	-- room for the selected card's 2px outline, which a scrolling frame would clip
	Ui.padding(3, 6, 3, 3).Parent = grid
	Ui.new("UIGridLayout", {
		CellSize = if TILES.Enabled
			then UDim2.new(
				1 / TILES.Columns,
				-TILES.Gap * (TILES.Columns - 1) / TILES.Columns,
				0,
				TILES.CardHeight
			)
			else UDim2.fromOffset(150, 124),
		CellPadding = if TILES.Enabled
			then UDim2.fromOffset(TILES.Gap, TILES.Gap)
			else UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = grid,
	})

	local preview = Ui.new("Frame", {
		Size = UDim2.new(0.4, 0, 1, -48),
		Position = UDim2.new(1, 0, 0, 48),
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Theme.Color.steelLight,
		BackgroundTransparency = 0.2,
		ZIndex = 32,
		Parent = modal.body,
	})
	Ui.corner().Parent = preview
	local viewport = Ui.new("ViewportFrame", {
		Size = UDim2.new(1, -20, 0, 190),
		Position = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.2,
		Ambient = AMBIENT,
		LightColor = LIGHT,
		LightDirection = Vector3.new(-1, -1, -0.8),
		ZIndex = 33,
		Parent = preview,
	})
	Ui.corner().Parent = viewport
	local previewName = Ui.text({
		Text = "",
		Font = Theme.Font.display,
		TextSize = 25,
		Color = Theme.Color.bone,
		Position = UDim2.fromOffset(14, 208),
		Size = UDim2.new(1, -28, 0, 26),
	})
	previewName.ZIndex = 33
	previewName.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = 25, MinTextSize = 16, Parent = previewName })
	legible(previewName)
	previewName.Parent = preview
	local previewOrigin = Ui.text({
		Text = "",
		Font = Theme.Font.bodyBold,
		TextSize = 15,
		Position = UDim2.fromOffset(14, 236),
		Size = UDim2.new(1, -28, 0, 19),
	})
	previewOrigin.ZIndex = 33
	legible(previewOrigin)
	previewOrigin.Parent = preview
	local previewDesc = Ui.text({
		Text = "",
		TextSize = 16,
		Color = Theme.Color.white,
		Position = UDim2.fromOffset(14, 259),
		Size = UDim2.new(1, -28, 0, 62),
		Wrapped = true,
		YAlign = Enum.TextYAlignment.Top,
	})
	previewDesc.ZIndex = 33
	legible(previewDesc)
	previewDesc.Parent = preview
	local previewUnlock = Ui.text({
		Text = "",
		Font = Theme.Font.type,
		TextSize = 16,
		Color = Theme.Color.brassLight,
		Position = UDim2.fromOffset(14, 322),
		Size = UDim2.new(1, -28, 0, 54),
		Wrapped = true,
		YAlign = Enum.TextYAlignment.Top,
	})
	previewUnlock.ZIndex = 33
	legible(previewUnlock)
	previewUnlock.Parent = preview
	local action = Ui.button("", "Primary", nil, {
		Size = UDim2.new(1, -28, 0, 44),
		Position = UDim2.new(0, 14, 1, -14),
		AnchorPoint = Vector2.new(0, 1),
		TextSize = 22,
	})
	action.ZIndex = 34
	action.Parent = preview

	local falloff: ImageLabel? = nil
	if TILES.Enabled then
		-- what decides a purchase reads first and largest: the purse, the name, how to get it, the button
		balance.TextSize = 26
		viewport.Size = UDim2.new(1, -20, 0, 180)
		previewName.TextSize = 26
		previewName.Position = UDim2.fromOffset(14, 198)
		previewName.Size = UDim2.new(1, -28, 0, 30)
		previewOrigin.TextSize = 15
		previewOrigin.Position = UDim2.fromOffset(14, 230)
		previewOrigin.Size = UDim2.new(1, -28, 0, 18)
		previewDesc.Position = UDim2.fromOffset(14, 252)
		previewDesc.Size = UDim2.new(1, -28, 0, 54)
		previewUnlock.TextSize = 16
		previewUnlock.Position = UDim2.fromOffset(14, 308)
		previewUnlock.Size = UDim2.new(1, -28, 0, 50)
		action.Size = UDim2.new(1, -28, 0, 56)
		action.TextSize = 24
		-- the leather is uneven: lamplit at the top, darker below, mottled by two grains of
		-- different sizes so it never repeats, and the lamp it hangs under breathes (RenderStepped)
		Ui.new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 166, 156)),
			Parent = modal.frame,
		})
		for i, tile in { 256, 176 } do
			Ui.new("ImageLabel", {
				Name = "Mottle",
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				Image = Theme.Image.paperGrain,
				ImageColor3 = Theme.Color.black,
				ImageTransparency = if i == 1 then 0.78 else 0.86,
				ScaleType = Enum.ScaleType.Tile,
				TileSize = UDim2.fromOffset(tile, tile),
				ZIndex = 31,
				Parent = modal.frame,
			})
		end
		falloff = Ui.new("ImageLabel", {
			Name = "Falloff",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = Theme.Image.vignette,
			ImageColor3 = Theme.Color.black,
			ImageTransparency = 0.35,
			ZIndex = 31,
			Parent = modal.frame,
		})
		-- the preview is a mahogany cabinet: brown wood with its grain, a deeper wooden niche for the
		-- thing itself, and the ticket office's mitred rails round it (no cold iron grey)
		preview.BackgroundColor3 = Theme.Color.mahogany
		preview.BackgroundTransparency = 0
		Ui.new("ImageLabel", {
			Name = "Grain",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = Theme.Image.woodGrain,
			ImageTransparency = 0.4,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(256, 256),
			ZIndex = 32,
			Parent = preview,
		})
		viewport.BackgroundColor3 = Theme.Color.wood
		viewport.BackgroundTransparency = 0
		viewport.Position = UDim2.fromOffset(14, 14)
		viewport.Size = UDim2.new(1, -28, 0, 176)
		Ui.stroke(Theme.Color.inkDeep, 2, 0.3).Parent = viewport
		Ui.new("ImageLabel", {
			Name = "Rails",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = Theme.Image.mahogany.id,
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = Theme.Image.mahogany.slice,
			SliceScale = 0.16,
			ZIndex = 33,
			Parent = preview,
		})
	end

	local spin = 0
	local rotatingModels: { [Model]: CFrame } = {}
	local motions: { [Model]: (number) -> () } = {}
	local camera = Instance.new("Camera")
	camera.FieldOfView = 30
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	-- Shared wearable models and lightweight animated effect/carriage previews.
	local function dress(
		view: ViewportFrame,
		cam: Camera,
		def: Cosmetics.CosmeticDef,
		_z: number,
		animate: boolean?
	): Model?
		for _, child in view:GetChildren() do
			if child:IsA("Frame") or child:IsA("Model") then
				child:Destroy()
			end
		end
		local look = def.look
		local model: Model? = nil
		if def.category == "Lantern" then
			model = CosmeticModels.lantern(look, CFrame.new(0, 0.9, 0))
			-- far enough back that the cap and bail stay in frame on the small cards
			cam.CFrame = CFrame.lookAt(Vector3.new(0, 0.55, 5.2), Vector3.new(0, 0.55, 0))
		elseif def.category == "Uniform" then
			model = CosmeticPreview.build(def)
			cam.CFrame = CFrame.lookAt(Vector3.new(3, 2, -9), Vector3.new(0, 1.5, 0))
		else
			model = CosmeticPreview.build(def)
			cam.CFrame = if def.category == "Livery"
				then CFrame.lookAt(Vector3.new(4, 2, 7), Vector3.new(0, 0.1, 0))
				else CFrame.lookAt(Vector3.new(0, 0.4, 6), Vector3.zero)
		end
		if model then
			model.Parent = view
			motions[model] = CosmeticMotion.bind(model)
			if animate then
				rotatingModels[model] = model:GetPivot()
			end
		end
		return model
	end

	-- shop signals for the recorder (Controllers/SeenController): tabs, items looked at, BUY presses
	local function shopSignal(kind: string, detail: string, value: number?)
		local seen = Registry.SeenController
		if seen then
			seen.Report(kind, detail, value)
		end
	end
	local lastLooked: string? = nil

	local function setPreview(def: Cosmetics.CosmeticDef)
		dress(viewport, camera, def, 34, true)
	end

	local function actionFor(
		def: Cosmetics.CosmeticDef,
		profile: { [string]: any }
	): (string, string, (() -> ())?)
		local owned = profile.owned or {}
		local equipped = profile.equipped or {}
		if
			def.category == "Uniform"
			and (not ClothingConfig.Enabled or not ClothingRules.available(ClothingConfig.ById[def.id]))
		then
			return "UNAVAILABLE", "Secondary", nil
		end
		if canUse(owned, def.id) then
			if equipped[def.category] == def.id then
				return "EQUIPPED", "Secondary", nil
			end
			return "EQUIP", "Primary", function()
				Net.Fire("ShopEquip", def.id)
			end
		end
		if def.brass then
			local check, price = Catalog.canBuyWithBrass(owned, profile.brass or 0, def.id, today())
			return `BUY · {Format.thousands(price or def.brass)}`,
				if check == "Ok" then "Primary" else "Secondary",
				if check == "Ok"
					then function()
						Net.Fire("ShopPurchase", def.id)
					end
					else nil
		end
		if retired(def) then
			return "RETIRED", "Secondary", nil
		end
		if (def.robux or def.gamePass) and not Cosmetics.PaidOnSale then
			return "COMING SOON", "Secondary", nil
		end
		if def.robux then
			local productId = def.robux.productId
			if productId then
				return `ROBUX · {robuxPrice(false, productId, def.robux.price)}`,
					"Primary",
					function()
						shopSignal("shop_buy", def.id, def.robux and def.robux.price or 0)
						MarketplaceService:PromptProductPurchase(Players.LocalPlayer, productId)
					end
			end
			return "COMING SOON", "Secondary", nil
		end
		if def.gamePass then
			local passId = def.gamePass.id
			if passId then
				return `ROBUX · {robuxPrice(true, passId, def.gamePass.price)}`,
					"Primary",
					function()
						shopSignal("shop_buy", def.id, def.gamePass and def.gamePass.price or 0)
						MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, passId)
					end
			end
			return "COMING SOON", "Secondary", nil
		end
		return "EARN IT", "Secondary", nil
	end

	local actionConnection: RBXScriptConnection? = nil

	local function renderPreview()
		local profile = effectiveProfile(State.GetPrivate({ "profile" }) or {})
		local def = Cosmetics.ById[selectedId or ""]
		if def == nil then
			return
		end
		setPreview(def)
		if lastLooked ~= def.id then
			-- an item looked at: 2 already theirs, 1 they can buy now, 0 not (yet)
			lastLooked = def.id
			local owns = canUse(profile.owned or {}, def.id)
			local affordable = def.brass ~= nil
				and Catalog.canBuyWithBrass(profile.owned or {}, profile.brass or 0, def.id, today())
					== "Ok"
			local onSale = (def.robux ~= nil or def.gamePass ~= nil)
				and Cosmetics.PaidOnSale
				and not retired(def)
			shopSignal("shop_item", def.id, if owns then 2 elseif affordable or onSale then 1 else 0)
		end
		previewName.Text = string.upper(def.name)
		previewOrigin.Text = string.upper(def.origin or "")
		previewOrigin.TextColor3 = Theme.Color.brass
		previewDesc.Text = descriptionOf(def)
		local unlockText = if canUse(profile.owned or {}, def.id)
			then "In your locker"
			else Catalog.unlockText(def)
		previewUnlock.Text = if def.category == "Uniform"
			then `{unlockText}\nWorn on the train. Your own clothes come back when you change.`
			else unlockText
		local text, style, onClick = actionFor(def, profile)
		action.Text = text
		Ui.setButtonStyle(action, if style == "Primary" then "Primary" else "Secondary")
		Ui.setButtonEnabled(action, onClick ~= nil)
		if actionConnection then
			actionConnection:Disconnect()
		end
		if onClick then
			actionConnection = action.Activated:Connect(onClick)
		elseif TILES.Enabled and def.brass and not canUse(profile.owned or {}, def.id) then
			-- a BUY the purse can't cover answers with the dull knock of a refused use
			actionConnection = action.Activated:Connect(function()
				shopSignal("shop_refused", def.id, def.brass or 0)
				sound("Deny")
				refuse()
			end)
		end
	end
	-- a live Robux price that arrives after the first render updates the button
	priceArrived = renderPreview

	-- what was owned and worn at the last render, so a card bought or put on while the window is open
	-- gets its sound (the till itself is FxController's); nil until the window's first render
	local seenOwned: { [string]: boolean }? = nil
	local seenWorn: { [string]: string }? = nil

	local function renderGrid()
		rotatingModels = {}
		motions = {}
		for _, child in grid:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local profile = effectiveProfile(State.GetPrivate({ "profile" }) or {})
		balance.Text = `{Format.thousands(profile.brass or 0)} BRASS`
		local showTitles = inLobby and selectedCategory == "Titles"
		modal.frame.Size = UDim2.fromOffset(if showTitles then 1100 else 860, 560)
		grid.Visible = not showTitles
		preview.Visible = not showTitles
		titlePanel.Visible = showTitles
		if showTitles then
			renderTitles(profile)
			return
		end
		local specials = Catalog.dailySpecials(today())
		if TILES.Enabled then
			local ownedNow: { [string]: boolean } = table.clone(profile.owned or {})
			local wornNow: { [string]: string } = table.clone(profile.equipped or {})
			if seenOwned and seenWorn then
				local bought, wore = false, false
				for id in ownedNow do
					bought = bought or not seenOwned[id]
				end
				for category, id in wornNow do
					wore = wore or seenWorn[category] ~= id
				end
				if bought then
					sound("ShopPunch")
				elseif wore then
					sound("ShopEquip")
				end
			end
			seenOwned, seenWorn = ownedNow, wornNow
		end
		local items = {}
		for _, def in Cosmetics.List do
			if def.category == selectedCategory then
				table.insert(items, def)
			end
		end
		table.sort(items, function(a, b)
			local ra, rb =
				Cosmetics.OriginOrder[a.origin or "Bought"], Cosmetics.OriginOrder[b.origin or "Bought"]
			if ra ~= rb then
				return ra < rb
			end
			return a.name < b.name
		end)
		if
			selectedId == nil
			or Cosmetics.ById[selectedId] == nil
			or Cosmetics.ById[selectedId].category ~= selectedCategory
		then
			selectedId = if items[1] then items[1].id else nil
		end
		for i, def in items do
			local owned = canUse(profile.owned or {}, def.id)
			local equipped = (profile.equipped or {})[def.category] == def.id
			local selected = def.id == selectedId
			local cardButton = Ui.new("TextButton", {
				Text = "",
				AutoButtonColor = false,
				BackgroundColor3 = Theme.Color.steel,
				LayoutOrder = i,
				ZIndex = 33,
				SelectionImageObject = Ui.new("Frame", { BackgroundTransparency = 1 }),
				Parent = grid,
			})
			Ui.corner().Parent = cardButton
			cardButton:SetAttribute("Inert", selected)
			-- with ShopTiles on the card has its own sounds in place of the typewriter key
			cardButton:SetAttribute("Keyed", TILES.Enabled)
			local outline = Ui.stroke(
				if selected then Theme.Color.brassLight else Theme.Color.steelLine,
				if selected then 2 else 1,
				0
			)
			outline.Parent = cardButton
			-- The thumbnail sits in lamplight above the printed stock.
			local labelHeight = if TILES.Enabled then TILES.LabelHeight else 62
			if TILES.Enabled then
				-- the thing stands in a dark wooden case, in a pool of lamplight
				Ui.new("ImageLabel", {
					Name = "Case",
					Size = UDim2.new(1, 0, 0, TILES.CardHeight - labelHeight + 8),
					BackgroundTransparency = 1,
					Image = Theme.Image.woodGrain,
					ImageTransparency = 0.45,
					ScaleType = Enum.ScaleType.Tile,
					TileSize = UDim2.fromOffset(256, 256),
					ZIndex = 33,
					Parent = cardButton,
				})
				Ui.new("ImageLabel", {
					Name = "Lamplight",
					Size = UDim2.new(1, 0, 0, TILES.CardHeight - labelHeight + 8),
					BackgroundTransparency = 1,
					Image = Theme.Image.vignette,
					ImageColor3 = Theme.Color.black,
					ImageTransparency = 0.3,
					ZIndex = 33,
					Parent = cardButton,
				})
			end
			local thumb = Ui.new("ViewportFrame", {
				Size = UDim2.new(1, 0, 0, if TILES.Enabled then TILES.CardHeight - labelHeight else 62),
				BackgroundTransparency = 1,
				Ambient = AMBIENT,
				LightColor = LIGHT,
				LightDirection = Vector3.new(-1, -1, -0.8),
				ZIndex = 34,
				Parent = cardButton,
			})
			local thumbCam = Instance.new("Camera")
			thumbCam.FieldOfView = 34
			thumbCam.Parent = thumb
			thumb.CurrentCamera = thumbCam
			dress(thumb, thumbCam, def, 35, true)
			-- a Robux item off sale reads unavailable at a glance: its thumbnail dimmed
			local comingSoon = (def.robux ~= nil or def.gamePass ~= nil)
				and not Cosmetics.PaidOnSale
				and not canUse(profile.owned or {}, def.id)
			if comingSoon then
				thumb.ImageColor3 = Color3.fromRGB(105, 105, 105)
			end
			local label = Ui.new("Frame", {
				Size = UDim2.new(1, 0, 0, labelHeight),
				Position = UDim2.new(0, 0, 1, -labelHeight),
				BackgroundColor3 = if selected
					then (if TILES.Enabled then PAPER_LIT else Theme.Color.fog)
					else Theme.Color.paper,
				BorderSizePixel = 0,
				ZIndex = 34,
				Parent = cardButton,
			})
			Ui.corner().Parent = label
			if TILES.Enabled then
				Ui.new("ImageLabel", {
					Name = "Grain",
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 1),
					Image = Theme.Image.paperGrain,
					ScaleType = Enum.ScaleType.Tile,
					TileSize = UDim2.fromOffset(256, 256),
					ImageTransparency = 0.62,
					ZIndex = 34,
					Parent = label,
				})
				Ui.new("UIGradient", {
					Rotation = 90,
					Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(206, 200, 192)),
					Parent = label,
				})
				finishCard(label, def, owned)
			end
			if equipped then
				-- worn: a lit lamp pip (with ShopTiles on, amber in a dark rim, clear of the gilt rim)
				local lamp = Ui.new("Frame", {
					Size = UDim2.fromOffset(10, 10),
					Position = UDim2.new(1, -16, 0, 6),
					BackgroundColor3 = Theme.Color.goldDirty,
					BorderSizePixel = 0,
					ZIndex = 38,
					Parent = cardButton,
				})
				Ui.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lamp })
				if TILES.Enabled then
					Ui.stroke(Theme.Color.inkDeep, 2, 0.2).Parent = lamp
				end
			end
			cardButton.MouseEnter:Connect(function()
				outline.Color = Theme.Color.brassLight
				if not selected then
					sound("ShopHover")
				end
			end)
			cardButton.MouseLeave:Connect(function()
				outline.Color = if selected then Theme.Color.brassLight else Theme.Color.steelLine
			end)
			cardButton.SelectionGained:Connect(function()
				outline.Color = Theme.Color.brassLight
				outline.Thickness = 2
				sound("ShopHover")
			end)
			cardButton.SelectionLost:Connect(function()
				outline.Color = if selected then Theme.Color.brassLight else Theme.Color.steelLine
				outline.Thickness = if selected then 2 else 1
			end)
			local title = Ui.text({
				Text = def.name,
				Font = Theme.Font.display,
				TextSize = 18,
				Color = Theme.Color.ink,
				Position = if TILES.Enabled
					then UDim2.fromOffset(STOCK_INSET, 26)
					else UDim2.fromOffset(10, 3),
				Size = UDim2.new(1, if TILES.Enabled then -24 else -16, 0, 22),
			})
			title.TextTruncate = Enum.TextTruncate.AtEnd
			title.ZIndex = 35
			title.Parent = label
			local tagText, tagColor
			if equipped then
				-- on the selected card's teal label, plain ink reads better than gold
				tagText, tagColor = "EQUIPPED", if selected then Theme.Color.ink else Theme.Color.goldInk
			elseif owned then
				tagText, tagColor = "OWNED", Theme.Color.ink
			elseif def.brass then
				local price = Catalog.brassPrice(def.id, today()) or def.brass
				tagText = `{Format.thousands(price)} BRASS`
				tagColor = Theme.Color.ink
				if table.find(specials, def.id) then
					tagText = `TODAY {Format.thousands(price)}`
					tagColor = Theme.Color.signalDark -- the bright signal red is too pale on card stock
				end
			elseif def.record and def.milestone then
				-- a status item shows the record it waits on, never a price
				local value, goal =
					Milestones.progress(profile.stats or {}, Rank.fromXp(profile.xp or 0), def.milestone)
				tagText, tagColor = `RECORD {value}/{goal}`, Theme.Color.inkSoft
			elseif (def.robux or def.gamePass) and retired(def) then
				tagText, tagColor = "RETIRED", Theme.Color.inkSoft
			elseif (def.robux or def.gamePass) and not Cosmetics.PaidOnSale then
				tagText, tagColor = "COMING SOON", Theme.Color.inkSoft
			elseif def.robux or def.gamePass then
				tagText, tagColor = "ROBUX", Theme.Color.ink
			else
				tagText, tagColor = "EARNED", Theme.Color.inkSoft
			end
			local tag = Ui.text({
				Text = tagText,
				Font = Theme.Font.bodyBold,
				TextSize = if TILES.Enabled then 16 else 15,
				Color = tagColor,
				Position = if TILES.Enabled
					then UDim2.new(0, STOCK_INSET, 1, -29)
					else UDim2.new(0, 10, 1, -22),
				Size = UDim2.new(1, if TILES.Enabled then -84 else -16, 0, if TILES.Enabled then 20 else 19),
			})
			tag.ZIndex = 35
			tag.Parent = label
			if not TILES.Enabled then
				local origin = Ui.text({
					Text = string.upper(def.origin or ""),
					Font = Theme.Font.bodyBold,
					TextSize = 13,
					Color = Theme.Color.inkSoft,
					Position = UDim2.fromOffset(10, 24),
					Size = UDim2.new(1, -16, 0, 16),
				})
				origin.ZIndex = 35
				origin.Parent = label
			end
			cardButton.Activated:Connect(function()
				if not selected then
					sound("ShopPick")
				end
				selectedId = def.id
				renderGrid()
			end)
		end
		renderPreview()
	end

	local function renderTabs()
		titlesTabDot = nil
		for _, child in tabs:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		local categories = table.clone(Cosmetics.ShownCategories)
		if inLobby then
			table.insert(categories, "Titles")
		elseif selectedCategory == "Titles" then
			selectedCategory = "Lantern"
		end
		for i, category in categories do
			local function choose()
				shopSignal("shop_tab", category)
				selectedCategory = category
				selectedId = nil
				renderTabs()
				renderGrid()
			end
			-- with ShopTiles on the tab turns a ledger page (wired here, so Ui.button stays silent)
			local tab = Ui.button(
				string.upper(category),
				if category == selectedCategory then "Paper" else "Secondary",
				if TILES.Enabled then nil else choose,
				{ Size = UDim2.fromOffset(124, 36), LayoutOrder = i, TextSize = 19 }
			)
			if TILES.Enabled then
				tab.Activated:Connect(function()
					if category ~= selectedCategory then
						sound("ShopTab")
						choose()
					end
				end)
			end
			tab.ZIndex = 34
			tab:SetAttribute("Inert", category == selectedCategory)
			tab.Parent = tabs
			if category == "Titles" then
				local dot = Ui.unreadDot(tab, 16)
				dot.Visible = hasUnread
				titlesTabDot = dot
			end
		end
	end

	modal.onOpen = function()
		seenOwned, seenWorn = nil, nil
		inLobby = LobbyPresence.isPresent(player)
		refreshTitleNotifications()
		renderTabs()
		renderGrid()
	end
	State.Observe("private", { "profile" }, function()
		refreshTitleNotifications()
		if modal:isOpen() then
			renderGrid()
		end
	end)

	player.AttributeChanged:Connect(function(name: string)
		if
			(string.sub(name, 1, 12) == "DevCosmetic_" or (name == "LobbyNameColor" and titlePanel.Visible))
			and modal:isOpen()
		then
			renderGrid()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		local present = LobbyPresence.isPresent(player)
		if present ~= inLobby then
			inLobby = present
			refreshTitleNotifications()
			Menu.close()
			if modal:isOpen() then
				renderTabs()
				renderGrid()
			end
		end
		if modal:isOpen() then
			spin += dt * 0.8
			if falloff then
				falloff.ImageTransparency = 0.35 + 0.05 * math.noise(spin * 0.7, 1.7)
			end
			for model, update in motions do
				if model.Parent then
					update(spin / 0.8)
				else
					motions[model] = nil
				end
			end
			for model, pivot in rotatingModels do
				if model.Parent and model.PrimaryPart then
					model:PivotTo(CFrame.new(pivot.Position) * CFrame.Angles(0, spin, 0) * pivot.Rotation)
				else
					rotatingModels[model] = nil
				end
			end
		end
	end)

	-- a way in for a copy of this module that was never mounted (Studio's command bar, a plugin): each
	-- require from there gets its own copy, so it asks this one to open
	local bridge = Instance.new("BindableEvent")
	bridge.Name = "OpenOutfitter"
	bridge.Event:Connect(Outfitter.open)
	bridge.Parent = gui
end

function Outfitter.open()
	if modal then
		modal:open()
		Net.Fire("FeatureSeen", "outfitter")
		return
	end
	local playerGui = Players.LocalPlayer and Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local bridge = playerGui and playerGui:FindFirstChild("OpenOutfitter", true)
	if bridge and bridge:IsA("BindableEvent") then
		bridge:Fire()
	else
		warn("Outfitter.open: the Outfitter is not mounted yet (run it on the client during Play)")
	end
end

return Outfitter

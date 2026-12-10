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
local Catalog = require(Shared.Logic.Catalog)
local Milestones = require(Shared.Logic.Milestones)
local Rank = require(Shared.Logic.Rank)
local Format = require(Shared.Util.Format)
local CosmeticModels = require(Shared.Visual.CosmeticModels)
local CosmeticPreview = require(Shared.Visual.CosmeticPreview)
local CosmeticMotion = require(Shared.Visual.CosmeticMotion)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Modal = require(script.Parent.Modal)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Outfitter = {}

local AMBIENT = Color3.fromRGB(112, 116, 122) -- the viewports' light: neutral, so colours read true
local LIGHT = Color3.fromRGB(240, 244, 248)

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
			local entries: { { label: string, pick: () -> () } } = {}
			if chosen == nil then
				for _, other in Players:GetPlayers() do
					if other ~= Players.LocalPlayer then
						table.insert(entries, {
							label = other.DisplayName,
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
		-- an enamelled membership plate: bottle-green lacquer in a gilt rim, a brass medallion
		-- struck with a cross, the name in bone and a call to join under it
		local plus = Ui.new("TextButton", {
			Name = "PlusButton",
			Text = "",
			AutoButtonColor = false,
			Size = UDim2.fromOffset(212, 44),
			Position = UDim2.new(1, -360, 0, 4),
			AnchorPoint = Vector2.new(1, 0),
			BackgroundColor3 = Theme.Color.lacquer,
			BorderSizePixel = 0,
			ZIndex = 34,
			SelectionImageObject = Ui.new("Frame", { BackgroundTransparency = 1 }),
		})
		plus:SetAttribute("Keyed", true)
		Ui.corner(4).Parent = plus
		Ui.new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(210, 230, 222)),
				ColorSequenceKeypoint.new(0.12, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(120, 130, 126)),
			}),
			Parent = plus,
		})
		local rim = Ui.stroke(Theme.Color.brass, 2, 0)
		rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		rim.Parent = plus
		local medal = Ui.new("Frame", {
			Name = "Medal",
			Size = UDim2.fromOffset(34, 34),
			Position = UDim2.new(0, 5, 0.5, 0),
			AnchorPoint = Vector2.new(0, 0.5),
			BackgroundColor3 = Theme.Color.brass,
			BorderSizePixel = 0,
			ZIndex = 35,
			Parent = plus,
		})
		Ui.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = medal })
		Ui.new("UIGradient", {
			Rotation = 120,
			Color = ColorSequence.new(Theme.Color.brassLight, Theme.Color.tarnish),
			Parent = medal,
		})
		Ui.stroke(Theme.Color.inkDeep, 1.5, 0.2).Parent = medal
		local cross = Ui.text({
			Text = "+",
			Font = Theme.Font.display,
			TextSize = 32,
			Color = Theme.Color.inkDeep,
			Size = UDim2.fromScale(1, 1),
			XAlign = Enum.TextXAlignment.Center,
		})
		cross.Position = UDim2.fromOffset(0, -2)
		cross.ZIndex = 36
		cross.Parent = medal
		local name = legible(Ui.text({
			Text = "ROBLOX PLUS",
			Font = Theme.Font.display,
			TextSize = 20,
			Color = Theme.Color.bone,
			Position = UDim2.fromOffset(46, 2),
			Size = UDim2.new(1, -52, 0, 24),
		}))
		name.ZIndex = 35
		name.Parent = plus
		local sub = legible(Ui.text({
			Text = "JOIN FOR PERKS",
			Font = Theme.Font.type,
			TextSize = 13,
			Color = Theme.Color.brassLight,
			Position = UDim2.fromOffset(46, 25),
			Size = UDim2.new(1, -52, 0, 15),
		}))
		sub.ZIndex = 35
		sub.Parent = plus
		local shine = Ui.new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 37,
			Parent = plus,
		})
		Ui.corner(4).Parent = shine
		local function lit(on: boolean)
			Ui.tween(shine, { BackgroundTransparency = if on then 0.88 else 1 })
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
		CellSize = UDim2.fromOffset(150, 124),
		CellPadding = UDim2.fromOffset(10, 10),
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
		elseif def.category == "Headwear" then
			model = CosmeticModels.headwear(look, CFrame.new())
			cam.CFrame = CFrame.lookAt(Vector3.new(3, 1.85, -4), Vector3.new(0, 0.65, 0))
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
		if (def.robux or def.gamePass) and not Cosmetics.PaidOnSale then
			return "COMING SOON", "Secondary", nil
		end
		if def.robux then
			local productId = def.robux.productId
			if productId then
				return `ROBUX · {def.robux.price}`,
					"Primary",
					function()
						MarketplaceService:PromptProductPurchase(Players.LocalPlayer, productId)
					end
			end
			return "COMING SOON", "Secondary", nil
		end
		if def.gamePass then
			local passId = def.gamePass.id
			if passId then
				return `ROBUX · {def.gamePass.price}`,
					"Primary",
					function()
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
		previewName.Text = string.upper(def.name)
		previewOrigin.Text = string.upper(def.origin or "")
		previewOrigin.TextColor3 = Theme.Color.brass
		previewDesc.Text = def.description
		local unlockText = if canUse(profile.owned or {}, def.id)
			then "In your locker"
			else Catalog.unlockText(def)
		previewUnlock.Text = if def.category == "Uniform"
			then `{unlockText}\nUniform required; Roblox clothes stay yours.`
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
		end
	end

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
		local specials = Catalog.dailySpecials(today())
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
			local outline = Ui.stroke(
				if selected then Theme.Color.brassLight else Theme.Color.steelLine,
				if selected then 2 else 1,
				0
			)
			outline.Parent = cardButton
			-- the thumbnail, the card-stock label under it
			local thumb = Ui.new("ViewportFrame", {
				Size = UDim2.new(1, 0, 0, 62),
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
				Size = UDim2.new(1, 0, 0, 62),
				Position = UDim2.new(0, 0, 1, -62),
				BackgroundColor3 = if selected then Theme.Color.fog else Theme.Color.paper,
				BorderSizePixel = 0,
				ZIndex = 34,
				Parent = cardButton,
			})
			Ui.corner().Parent = label
			if equipped then
				local lamp = Ui.new("Frame", {
					Size = UDim2.fromOffset(10, 10),
					Position = UDim2.new(1, -16, 0, 6),
					BackgroundColor3 = Theme.Color.goldDirty,
					BorderSizePixel = 0,
					ZIndex = 36,
					Parent = cardButton,
				})
				Ui.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lamp })
			end
			cardButton.MouseEnter:Connect(function()
				outline.Color = Theme.Color.brassLight
			end)
			cardButton.MouseLeave:Connect(function()
				outline.Color = if selected then Theme.Color.brassLight else Theme.Color.steelLine
			end)
			cardButton.SelectionGained:Connect(function()
				outline.Color = Theme.Color.brassLight
				outline.Thickness = 2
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
				Position = UDim2.fromOffset(10, 3),
				Size = UDim2.new(1, -16, 0, 22),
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
				TextSize = 15,
				Color = tagColor,
				Position = UDim2.new(0, 10, 1, -22),
				Size = UDim2.new(1, -16, 0, 19),
			})
			tag.ZIndex = 35
			tag.Parent = label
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
			cardButton.Activated:Connect(function()
				selectedId = def.id
				renderGrid()
			end)
		end
		renderPreview()
	end

	local function renderTabs()
		for _, child in tabs:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		for i, category in Cosmetics.ShownCategories do
			local tab = Ui.button(
				string.upper(category),
				if category == selectedCategory then "Paper" else "Secondary",
				function()
					selectedCategory = category
					selectedId = nil
					renderTabs()
					renderGrid()
				end,
				{ Size = UDim2.fromOffset(124, 36), LayoutOrder = i, TextSize = 19 }
			)
			tab.ZIndex = 34
			tab:SetAttribute("Inert", category == selectedCategory)
			tab.Parent = tabs
		end
	end

	modal.onOpen = function()
		renderTabs()
		renderGrid()
	end
	State.Observe("private", { "profile" }, function()
		if modal:isOpen() then
			renderGrid()
		end
	end)

	Players.LocalPlayer.AttributeChanged:Connect(function(name: string)
		if string.sub(name, 1, 12) == "DevCosmetic_" and modal:isOpen() then
			renderGrid()
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if modal:isOpen() then
			spin += dt * 0.8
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

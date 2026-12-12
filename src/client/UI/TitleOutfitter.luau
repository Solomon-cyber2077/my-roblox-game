--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Titles = require(ReplicatedStorage.Shared.Config.Titles)

local Net = require(script.Parent.Parent.Net)
local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local TitleNameplate = require(script.Parent.TitleNameplate)
local Ui = require(script.Parent.Ui)

type ProfileView = { rank: number?, equippedTitle: string?, seenHints: { [string]: boolean }? }
type Tile = {
	button: TextButton,
	border: UIStroke,
	status: TextLabel,
	name: TextLabel,
	lock: Frame,
	dot: Frame,
}

local BODY = Font.fromEnum(Enum.Font.BuilderSans)
local MEDIUM = Font.fromEnum(Enum.Font.BuilderSansMedium)
local PAPER = Color3.fromHex("F4E5CD")
local MUTED = Color3.fromHex("CEBDA6")
local TILE = Color3.fromHex("302621")
local COMING_SOON = Color3.fromHex("211A17")
local QUIET_EDGE = Color3.fromHex("3F3129")
local QUIET_TEXT = Color3.fromHex("B9A38E")
local SELECTED = Color3.fromHex("4A362B")
local EDGE = Color3.fromHex("584537")
local GOLD = Color3.fromHex("CCAA70")
local GAP = 7
local HEADER_HEIGHT = 26
local MIN_TILE_HEIGHT = 49

local TitleOutfitter = {}

local function mountLock(tile: TextButton): Frame
	local lock = Ui.new("Frame", {
		Name = "LockedMark",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -8),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 34,
		Parent = tile,
	})
	local shackle = Ui.new("Frame", {
		Position = UDim2.fromOffset(6, 2),
		Size = UDim2.fromOffset(12, 15),
		BackgroundTransparency = 1,
		ZIndex = 34,
		Parent = lock,
	})
	Ui.corner(6).Parent = shackle
	Ui.stroke(MUTED, 2).Parent = shackle
	local body = Ui.new("Frame", {
		Position = UDim2.fromOffset(3, 10),
		Size = UDim2.fromOffset(18, 13),
		BackgroundColor3 = MUTED,
		BorderSizePixel = 0,
		ZIndex = 35,
		Parent = lock,
	})
	Ui.corner(2).Parent = body
	Ui.new("Frame", {
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.fromOffset(2, 5),
		BackgroundColor3 = TILE,
		BorderSizePixel = 0,
		ZIndex = 36,
		Parent = body,
	})
	return lock
end

local function mountPortrait(parent: Frame): (Model?) -> ()
	local view: ViewportFrame = Ui.new("ViewportFrame", {
		Name = "CharacterPortrait",
		Position = UDim2.fromOffset(0, 55),
		Size = UDim2.new(1, 0, 1, -106),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(151, 139, 133),
		LightColor = Color3.fromRGB(249, 215, 174),
		LightDirection = Vector3.new(-3, -3, -5),
		ZIndex = 33,
		Parent = parent,
	})
	local camera = Instance.new("Camera")
	camera.FieldOfView = 35
	camera.Parent = view
	view.CurrentCamera = camera
	local world = Instance.new("WorldModel")
	world.Parent = view

	return function(character: Model?)
		world:ClearAllChildren()
		if not character or not character:FindFirstChild("Head") then
			return
		end
		local archivable = character.Archivable
		character.Archivable = true
		local model = character:Clone()
		character.Archivable = archivable
		if not model then
			return
		end
		for _, item in model:GetDescendants() do
			if
				item:IsA("BaseScript")
				or item:IsA("LayerCollector")
				or item:IsA("Tool")
				or item:IsA("Sound")
				or item:IsA("ParticleEmitter")
				or item:IsA("Beam")
				or item:IsA("Trail")
				or item:IsA("ForceField")
				or item:IsA("Highlight")
			then
				item:Destroy()
			elseif item:IsA("BasePart") then
				item.Anchored = true
				item.LocalTransparencyModifier = 0
			elseif item:IsA("Humanoid") then
				item.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
		end
		model:PivotTo(CFrame.new())
		local head = model:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			local focus = head.Position - Vector3.new(0, 0.62, 0)
			camera.CFrame = CFrame.lookAt(focus + Vector3.new(1.2, 0.55, -5.4), focus)
			model.Parent = world
		else
			model:Destroy()
		end
	end
end

function TitleOutfitter.mount(parent: Frame, modalFrame: ImageLabel): (Frame, (ProfileView) -> ())
	local panel: Frame = Ui.new("Frame", {
		Name = "Titles",
		Size = UDim2.new(1, 0, 1, -48),
		Position = UDim2.fromOffset(0, 48),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 32,
		Parent = parent,
	})
	local content: Frame = Ui.new("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		ZIndex = 32,
		Parent = panel,
	})
	local contentScale = Instance.new("UIScale")
	contentScale.Parent = content

	local collection: Frame = Ui.new("Frame", {
		Name = "TitleCollection",
		Size = UDim2.fromScale(0.64, 1),
		BackgroundTransparency = 1,
		ZIndex = 32,
		Parent = content,
	})
	local progress = Ui.text({
		Name = "TitleProgress",
		Font = MEDIUM,
		Color = PAPER,
		TextSize = 14,
		Size = UDim2.new(0.6, 0, 0, 22),
		Position = UDim2.fromOffset(1, 0),
	})
	progress.ZIndex = 33
	progress.Parent = collection
	local crewRank = Ui.text({
		Name = "CrewRank",
		Font = BODY,
		Color = MUTED,
		TextSize = 12,
		Size = UDim2.new(0.4, -2, 0, 22),
		Position = UDim2.fromScale(0.6, 0),
		XAlign = Enum.TextXAlignment.Right,
	})
	crewRank.ZIndex = 33
	crewRank.Parent = collection

	local list: ScrollingFrame = Ui.new("ScrollingFrame", {
		Name = "TitleList",
		Size = UDim2.new(1, 0, 1, -HEADER_HEIGHT),
		Position = UDim2.fromOffset(0, HEADER_HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = GOLD,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 32,
		Parent = collection,
	})
	-- The unread dot straddles the first row and rightmost column of the scroller.
	Ui.padding(5, 5, 1, 1).Parent = list
	local grid: UIGridLayout = Ui.new("UIGridLayout", {
		CellPadding = UDim2.fromOffset(GAP, GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = list,
	})

	local details: Frame = Ui.new("Frame", {
		Name = "TitleDetails",
		Size = UDim2.new(0.36, -12, 1, 0),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.fromHex("312623"),
		BorderSizePixel = 0,
		ZIndex = 32,
		Parent = content,
	})
	Ui.corner(5).Parent = details
	Ui.stroke(EDGE, 1).Parent = details
	Ui.new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(111, 101, 93)),
		Parent = details,
	})

	local previewLabel = Ui.text({
		Text = "Lobby preview",
		Font = BODY,
		Color = MUTED,
		TextSize = 11,
		Size = UDim2.new(1, -12, 0, 16),
		Position = UDim2.fromOffset(6, 5),
		XAlign = Enum.TextXAlignment.Center,
	})
	previewLabel.ZIndex = 34
	previewLabel.Parent = details
	local preview: Frame = Ui.new("Frame", {
		Name = "PreviewNameplate",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 23),
		Size = UDim2.new(1, -10, 0, TitleNameplate.Height),
		BackgroundTransparency = 1,
		ZIndex = 34,
		Parent = details,
	})
	Ui.new("UISizeConstraint", {
		MaxSize = Vector2.new(TitleNameplate.Width, TitleNameplate.Height),
		Parent = preview,
	})
	local previewName, setPreview = TitleNameplate.mount(preview, 35)
	local player = Players.LocalPlayer
	PlusPin.beside(previewName, 12)(player)
	local setPortrait = mountPortrait(details)

	local passage: Frame = Ui.new("Frame", {
		Name = "TitleAction",
		Size = UDim2.new(1, 0, 0, 50),
		Position = UDim2.new(0, 0, 1, -50),
		BackgroundTransparency = 1,
		ZIndex = 34,
		Parent = details,
	})
	Ui.new("Frame", {
		Size = UDim2.new(1, -16, 0, 1),
		Position = UDim2.fromOffset(8, 0),
		BackgroundColor3 = EDGE,
		BorderSizePixel = 0,
		ZIndex = 34,
		Parent = passage,
	})
	local requirement = Ui.text({
		Name = "UnlockRequirement",
		Font = MEDIUM,
		Color = PAPER,
		TextSize = 13,
		Size = UDim2.new(1, -16, 1, -7),
		Position = UDim2.fromOffset(8, 4),
		XAlign = Enum.TextXAlignment.Center,
		Wrapped = true,
	})
	requirement.ZIndex = 35
	requirement.Parent = passage

	local equip: TextButton = Ui.new("TextButton", {
		Name = "EquipTitle",
		Text = "Equip title",
		FontFace = MEDIUM,
		TextColor3 = Theme.Color.inkDeep,
		TextSize = 14,
		BackgroundColor3 = PAPER,
		BorderSizePixel = 0,
		Size = UDim2.new(1, -12, 0, 44),
		Position = UDim2.fromOffset(6, 3),
		Visible = false,
		ZIndex = 35,
		Parent = passage,
	})
	Ui.corner(4).Parent = equip

	local selected: Titles.Title? = nil
	local profile: ProfileView = {}
	local tiles: { [string]: Tile } = {}

	local function render(nextProfile: ProfileView)
		profile = nextProfile
		local rank = profile.rank or 1
		local equippedId = profile.equippedTitle or ""
		local visited = equippedId ~= ""
		local title = selected or Titles.ById[equippedId] or Titles.List[1]
		selected = title
		local unlocked = Titles.isUnlocked(title, rank, visited)
		setPreview(player, if unlocked then title else nil)
		local equipped = equippedId == title.id
		equip.Visible = unlocked and not equipped
		requirement.Visible = not equip.Visible
		requirement.Text = if equipped
			then "Equipped in the Lobby"
			elseif title.rank then string.format("Reveals at Crew Rank %d", title.rank)
			else "Unlocks on first Hall spawn"

		local count = 0
		local foundNext = false
		for _, def in Titles.List do
			local tile = tiles[def.id]
			local earned = Titles.isUnlocked(def, rank, visited)
			local isNext = not earned and not foundNext
			if earned then
				count += 1
			end
			foundNext = foundNext or isNext
			tile.button.BackgroundColor3 = if title == def then SELECTED else TILE
			tile.border.Color = if title == def then GOLD else EDGE
			tile.name.Text = if earned then def.name else ""
			tile.name.TextColor3 = if earned then Color3.fromHex(def.color) else MUTED
			tile.name.Visible = earned
			tile.lock.Visible = not earned
			tile.dot.Visible = earned and Titles.isUnread(def, rank, visited, profile.seenHints)
			tile.status.TextColor3 = if equippedId == def.id or isNext then PAPER else MUTED
			tile.status.Text = if equippedId == def.id
				then "Equipped"
				elseif earned then "Unlocked"
				elseif def.rank then string.format(
					if isNext then "Next · Rank %d" else "Rank %d",
					def.rank
				)
				else "First Hall spawn"
		end
		progress.Text = string.format("%d of %d earned", count, #Titles.List)
		crewRank.Text = string.format("Crew rank %d", rank)
	end

	for order, title in Titles.List do
		local tile: TextButton = Ui.new("TextButton", {
			Name = title.id,
			Text = "",
			LayoutOrder = order,
			BackgroundColor3 = TILE,
			BorderSizePixel = 0,
			ZIndex = 33,
			Parent = list,
		})
		Ui.corner(4).Parent = tile
		local border = Ui.stroke(EDGE, 1)
		border.Parent = tile

		local label = Ui.text({
			Name = "TitleName",
			Font = MEDIUM,
			Color = MUTED,
			TextSize = 14,
			Size = UDim2.new(1, -12, 1, -24),
			Position = UDim2.fromOffset(6, 4),
			XAlign = Enum.TextXAlignment.Center,
			Wrapped = true,
		})
		label.ZIndex = 34
		label.Parent = tile

		local status = Ui.text({
			Name = "UnlockStatus",
			Font = BODY,
			Color = MUTED,
			TextSize = 11,
			Size = UDim2.new(1, -8, 0, 16),
			Position = UDim2.new(0, 4, 1, -19),
			XAlign = Enum.TextXAlignment.Center,
		})
		status.ZIndex = 34
		status.Parent = tile
		local lock = mountLock(tile)
		local dot = Ui.unreadDot(tile, 9)
		tile.Activated:Connect(function()
			selected = title
			render(profile)
			if dot.Visible then
				Net.Fire("TitleSeen", title.id)
			end
		end)
		tiles[title.id] =
			{ button = tile, border = border, status = status, name = label, lock = lock, dot = dot }
	end

	for index = 1, 4 do
		local placeholder = Ui.new("Frame", {
			Name = "ComingSoon",
			LayoutOrder = #Titles.List + index,
			BackgroundColor3 = COMING_SOON,
			BorderSizePixel = 0,
			ZIndex = 33,
			Parent = list,
		})
		Ui.corner(4).Parent = placeholder
		Ui.stroke(QUIET_EDGE, 1).Parent = placeholder
		local label = Ui.text({
			Text = "Coming soon",
			Font = BODY,
			Color = QUIET_TEXT,
			TextSize = 12,
			Size = UDim2.fromScale(1, 1),
			XAlign = Enum.TextXAlignment.Center,
		})
		label.ZIndex = 34
		label.Parent = placeholder
	end

	equip.Activated:Connect(function()
		local title = selected
		if title and equip.Visible then
			Net.Fire("EquipTitle", title.id)
		end
	end)

	local function refreshPortrait()
		setPortrait(if panel.Visible and modalFrame.Visible then player.Character else nil)
	end
	panel:GetPropertyChangedSignal("Visible"):Connect(refreshPortrait)
	modalFrame:GetPropertyChangedSignal("Visible"):Connect(refreshPortrait)
	player.CharacterAppearanceLoaded:Connect(function()
		if panel.Visible and modalFrame.Visible then
			refreshPortrait()
		end
	end)

	local function fitContent()
		local size = panel.AbsoluteSize
		local scale = modalFrame.AbsoluteSize.X / modalFrame.Size.X.Offset
		if scale <= 0 or size.X <= 0 or size.Y <= 0 then
			return
		end
		-- Give the grid, action and nameplate a size in viewport pixels.
		contentScale.Scale = 1 / scale
		content.Size = UDim2.fromOffset(size.X, size.Y)
		local width = size.X * collection.Size.X.Scale
		local columns = if width >= 234 then 3 else 2
		local rows = math.ceil(#Titles.List / columns)
		local height = (size.Y - HEADER_HEIGHT - GAP * (rows - 1) - 6) / rows
		grid.FillDirectionMaxCells = columns
		grid.CellSize = UDim2.fromOffset(
			math.floor((width - GAP * (columns - 1) - 6) / columns),
			math.floor(math.clamp(height, MIN_TILE_HEIGHT, 84))
		)
	end
	panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitContent)
	fitContent()

	return panel, render
end

return TitleOutfitter

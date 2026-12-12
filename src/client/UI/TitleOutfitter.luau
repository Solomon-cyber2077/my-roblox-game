--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Titles = require(ReplicatedStorage.Shared.Config.Titles)

local Net = require(script.Parent.Parent.Net)
local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local TitleNameplate = require(script.Parent.TitleNameplate)
local Ui = require(script.Parent.Ui)

type ProfileView = { rank: number?, equippedTitle: string? }
type Row = { button: TextButton, status: TextLabel }

local BODY = Font.fromEnum(Enum.Font.BuilderSans)
local MEDIUM = Font.fromEnum(Enum.Font.BuilderSansMedium)
local ROW_HEIGHT = 44

local TitleOutfitter = {}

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

	local progress = Ui.text({
		Name = "TitleProgress",
		Font = BODY,
		Color = Theme.Color.boneDim,
		TextSize = 12,
		Size = UDim2.new(0.48, -4, 0, 21),
		Position = UDim2.fromOffset(10, 0),
	})
	progress.ZIndex = 33
	progress.Parent = content

	local list: ScrollingFrame = Ui.new("ScrollingFrame", {
		Name = "TitleList",
		Size = UDim2.new(0.48, 0, 1, -24),
		Position = UDim2.fromOffset(0, 24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Color.boneDim,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 32,
		Parent = content,
	})
	Ui.list(Enum.FillDirection.Vertical, 2).Parent = list

	local details: Frame = Ui.new("Frame", {
		Name = "TitleDetails",
		Size = UDim2.new(0.52, -12, 1, 0),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		BackgroundColor3 = Theme.Color.inkDeep,
		BackgroundTransparency = 0.22,
		BorderSizePixel = 0,
		ZIndex = 32,
		Parent = content,
	})
	Ui.corner(6).Parent = details

	local previewLabel = Ui.text({
		Text = "Lobby preview",
		Font = BODY,
		Color = Theme.Color.boneDim,
		TextSize = 12,
		Size = UDim2.new(1, -24, 0, 18),
		Position = UDim2.fromOffset(12, 8),
		XAlign = Enum.TextXAlignment.Center,
	})
	previewLabel.ZIndex = 33
	previewLabel.Parent = details
	local preview: Frame = Ui.new("Frame", {
		Name = "PreviewNameplate",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -13),
		Size = UDim2.new(1, -16, 0, TitleNameplate.Height),
		BackgroundTransparency = 1,
		ZIndex = 33,
		Parent = details,
	})
	local previewLimit = Instance.new("UISizeConstraint")
	previewLimit.MaxSize = Vector2.new(TitleNameplate.Width, TitleNameplate.Height)
	previewLimit.Parent = preview
	local previewName, setPreview = TitleNameplate.mount(preview, 34)
	local player = Players.LocalPlayer
	PlusPin.beside(previewName, 12)(player)

	local requirement = Ui.text({
		Name = "UnlockRequirement",
		Font = MEDIUM,
		Color = Theme.Color.white,
		TextSize = 13,
		Size = UDim2.new(1, -16, 0, 31),
		Position = UDim2.new(0, 8, 1, -54),
		XAlign = Enum.TextXAlignment.Center,
		Wrapped = true,
	})
	requirement.ZIndex = 33
	requirement.Parent = details
	local rankLine = Ui.text({
		Name = "CrewRank",
		Font = BODY,
		Color = Theme.Color.boneDim,
		TextSize = 12,
		Size = UDim2.new(1, -16, 0, 18),
		Position = UDim2.new(0, 8, 1, -24),
		XAlign = Enum.TextXAlignment.Center,
	})
	rankLine.ZIndex = 33
	rankLine.Parent = details
	local equip: TextButton = Ui.new("TextButton", {
		Name = "EquipTitle",
		Text = "Equip title",
		FontFace = MEDIUM,
		TextSize = 14,
		TextColor3 = Theme.Color.inkDeep,
		BackgroundColor3 = Theme.Color.bone,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Size = UDim2.new(1, -24, 0, ROW_HEIGHT),
		Position = UDim2.new(0.5, 0, 1, -8),
		AnchorPoint = Vector2.new(0.5, 1),
		Visible = false,
		ZIndex = 33,
		Parent = details,
	})
	Ui.corner(5).Parent = equip
	local equipLimit = Instance.new("UISizeConstraint")
	equipLimit.MaxSize = Vector2.new(180, ROW_HEIGHT)
	equipLimit.Parent = equip

	local selected: Titles.Title? = nil
	local profile: ProfileView = {}
	local rows: { [string]: Row } = {}

	local function render(nextProfile: ProfileView)
		profile = nextProfile
		local rank = profile.rank or 1
		local equippedId = profile.equippedTitle or ""
		local visited = equippedId ~= ""
		local title = selected or Titles.ById[equippedId] or Titles.List[1]
		selected = title
		setPreview(player, title)
		local unlocked = Titles.isUnlocked(title, rank, visited)
		local equipped = equippedId == title.id
		equip.Visible = unlocked and not equipped
		requirement.Visible = not equip.Visible
		requirement.Position = UDim2.new(0, 8, 1, if equipped then -39 else -54)
		requirement.Text = if equipped
			then "Equipped"
			elseif title.rank then string.format("Unlocks at crew rank %d", title.rank)
			else "Unlocks on first Hall spawn"
		rankLine.Visible = not unlocked
		rankLine.Text = string.format("Your crew rank is %d", rank)

		local unlockedCount = 0
		for _, def in Titles.List do
			local row = rows[def.id]
			local rowUnlocked = Titles.isUnlocked(def, rank, visited)
			if rowUnlocked then
				unlockedCount += 1
			end
			row.button.BackgroundTransparency = if title == def then 0 else 1
			row.status.Text = if equippedId == def.id
				then "Equipped"
				elseif rowUnlocked then "Unlocked"
				elseif def.rank then string.format("Rank %d", def.rank)
				else "First Hall spawn"
			row.status.TextColor3 = if equippedId == def.id then Theme.Color.white else Theme.Color.boneDim
		end
		progress.Text = string.format("%d of %d unlocked", unlockedCount, #Titles.List)
	end

	for order, title in Titles.List do
		local row: TextButton = Ui.new("TextButton", {
			Name = title.id,
			Text = "",
			Size = UDim2.new(1, -8, 0, ROW_HEIGHT),
			LayoutOrder = order,
			BackgroundColor3 = Theme.Color.steelLight,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 33,
			Parent = list,
		})
		Ui.corner(5).Parent = row

		local swatch = Ui.new("Frame", {
			Name = "TitleColor",
			Size = UDim2.fromOffset(5, 16),
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 9, 0.5, 0),
			BackgroundColor3 = Color3.fromHex(title.color),
			BorderSizePixel = 0,
			ZIndex = 34,
			Parent = row,
		})
		Ui.corner(2).Parent = swatch

		local label = Ui.text({
			Name = "TitleName",
			Text = title.name,
			Font = MEDIUM,
			Color = Theme.Color.white,
			TextSize = 14,
			Size = UDim2.new(1, -27, 0, 19),
			Position = UDim2.fromOffset(21, 5),
		})
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.ZIndex = 34
		label.Parent = row

		local status = Ui.text({
			Name = "UnlockStatus",
			Font = BODY,
			TextSize = 12,
			Size = UDim2.new(1, -27, 0, 16),
			Position = UDim2.fromOffset(21, 23),
		})
		status.ZIndex = 34
		status.Parent = row
		row.Activated:Connect(function()
			selected = title
			render(profile)
		end)
		rows[title.id] = { button = row, status = status }
	end

	equip.Activated:Connect(function()
		local title = selected
		if title and equip.Visible then
			Net.Fire("EquipTitle", title.id)
		end
	end)
	player:GetAttributeChangedSignal("LobbyNameColor"):Connect(function()
		if selected then
			setPreview(player, selected)
		end
	end)

	local function fitContent()
		local size = panel.AbsoluteSize
		local scale = modalFrame.AbsoluteSize.X / modalFrame.Size.X.Offset
		if scale <= 0 or size.X <= 0 or size.Y <= 0 then
			return
		end
		-- Keep tap targets and the nameplate at their intended pixel sizes.
		contentScale.Scale = 1 / scale
		content.Size = UDim2.fromOffset(size.X, size.Y)
	end
	panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitContent)
	fitContent()

	return panel, render
end

return TitleOutfitter

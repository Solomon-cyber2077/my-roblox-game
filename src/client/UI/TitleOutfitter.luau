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
type Row = { label: TextLabel, status: TextLabel, border: UIStroke }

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
	local list: ScrollingFrame = Ui.new("ScrollingFrame", {
		Name = "TitleList",
		Size = UDim2.fromScale(0.58, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 32,
		Parent = panel,
	})
	Ui.padding(3, 9, 3, 3).Parent = list
	Ui.list(Enum.FillDirection.Vertical, 6).Parent = list

	local details: Frame = Ui.new("Frame", {
		Name = "TitleDetails",
		Size = UDim2.fromScale(0.4, 1),
		Position = UDim2.fromScale(1, 0),
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Theme.Color.steelLight,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		ZIndex = 32,
		Parent = panel,
	})
	Ui.corner().Parent = details

	local previewLabel = Ui.text({
		Text = "LOBBY PREVIEW",
		Font = Theme.Font.display,
		Color = Theme.Color.boneDim,
		TextSize = 17,
		Size = UDim2.new(1, -36, 0, 23),
		Position = UDim2.fromOffset(18, 16),
	})
	previewLabel.ZIndex = 33
	previewLabel.Parent = details
	local preview: Frame = Ui.new("Frame", {
		Name = "PreviewNameplate",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 57),
		Size = UDim2.fromOffset(TitleNameplate.Width, TitleNameplate.Height),
		BackgroundTransparency = 1,
		ZIndex = 33,
		Parent = details,
	})
	local previewScale = Instance.new("UIScale")
	previewScale.Parent = preview
	local previewName, setPreview = TitleNameplate.mount(preview, 34)
	local player = Players.LocalPlayer
	PlusPin.beside(previewName, 12)(player)

	local function detailLine(name: string, y: number, size: number, color: Color3): TextLabel
		local line = Ui.text({
			Name = name,
			Font = Theme.Font.body,
			Color = color,
			TextSize = size,
			Size = UDim2.new(1, -36, 0, 28),
			Position = UDim2.fromOffset(18, y),
			Wrapped = true,
		})
		line.ZIndex = 33
		line.Parent = details
		return line
	end
	local requirement = detailLine("UnlockRequirement", 155, 17, Theme.Color.white)
	local rankLine = detailLine("CrewRank", 185, 15, Theme.Color.boneDim)
	local selected: Titles.Title? = nil
	local profile: ProfileView = {}
	local equip = Ui.button("EQUIP TITLE", "Primary", function()
		if selected then
			Net.Fire("EquipTitle", selected.id)
		end
	end, { Size = UDim2.new(1, -36, 0, 39), Position = UDim2.fromOffset(18, 232) })
	equip.ZIndex = 33
	equip.Parent = details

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
		requirement.Text = if title.rank
			then `Unlocks at crew rank {title.rank}`
			else "Unlocks on first Hall spawn"
		rankLine.Text = `Crew rank {rank}`
		equip.Text = if equipped then "EQUIPPED" elseif unlocked then "EQUIP TITLE" else "LOCKED"
		Ui.setButtonEnabled(equip, unlocked and not equipped)

		for _, def in Titles.List do
			local row = rows[def.id]
			row.status.Text = if equippedId == def.id
				then "Equipped"
				elseif Titles.isUnlocked(def, rank, visited) then "Unlocked"
				elseif def.rank then `Rank {def.rank}`
				else "First Hall spawn"
			row.border.Color = if title == def then Theme.Color.brassLight else Theme.Color.steelLine
		end
	end

	for order, title in Titles.List do
		local row = Ui.button("", "Secondary", function()
			selected = title
			render(profile)
		end, { Name = title.id, Size = UDim2.new(1, 0, 0, 39), LayoutOrder = order })
		row.ZIndex = 33
		row.Parent = list
		local border = Ui.stroke(Theme.Color.steelLine, 1.5)
		border.Parent = row

		local label = Ui.text({
			Name = "TitleName",
			Text = title.name,
			Font = Theme.Font.bodyBold,
			Color = Color3.fromHex(title.color),
			TextSize = 17,
			Size = UDim2.new(0.62, -12, 1, 0),
			Position = UDim2.fromOffset(12, 0),
		})
		label.ZIndex = 35
		label.Parent = row

		local status = Ui.text({
			Name = "UnlockStatus",
			Color = Theme.Color.bone,
			TextSize = 14,
			Size = UDim2.new(0.38, -12, 1, 0),
			Position = UDim2.fromScale(0.62, 0),
			XAlign = Enum.TextXAlignment.Right,
		})
		status.ZIndex = 35
		status.Parent = row
		rows[title.id] = { label = label, status = status, border = border }
	end

	local function fitText()
		local scale = modalFrame.AbsoluteSize.X / modalFrame.Size.X.Offset
		if scale <= 0 or details.AbsoluteSize.X <= 16 then
			return
		end
		-- Cancel the modal's scaling so the preview matches the in-world label size.
		previewScale.Scale = 1 / scale
		preview.Size = UDim2.fromOffset(
			math.min(TitleNameplate.Width, details.AbsoluteSize.X - 16),
			TitleNameplate.Height
		)
		for _, row in rows do
			row.label.TextSize = math.max(17, math.ceil(10 / scale))
			row.status.TextSize = math.max(14, math.ceil(9 / scale))
		end
		previewLabel.TextSize = math.max(17, math.ceil(10 / scale))
		requirement.TextSize = math.max(17, math.ceil(10 / scale))
		rankLine.TextSize = math.max(15, math.ceil(9 / scale))
		equip.TextSize = math.max(18, math.ceil(10 / scale))
	end
	details:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitText)
	fitText()

	return panel, render
end

return TitleOutfitter

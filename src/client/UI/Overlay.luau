--!strict
--[[
	Screen-level feedback layered over everything else:
	  crew feed      the last few Notify messages, bottom left
	  alerts         big centre banners for phase changes and alarms
	  popups         "+8 COAL" style receipts rising from the backpack
	  vignette       edge pulses for hits and fog
	  dread          a dark vignette that closes in while a Hollow is near
	  vitals         wounds and a spent sprint shown on the screen's edges and colour, not bars
	  fade           full-screen fades for boarding and teleports
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Overlay = {}

local FEED_KINDS: { [string]: Color3 } = {
	Crew = Theme.Color.white,
	Info = Theme.Color.textDim,
	Warning = Theme.Color.caution,
	Alarm = Theme.Color.alarm,
	Breach = Theme.Color.alarm,
	Elimination = Theme.Color.alarm,
	Rescue = Theme.Color.sky,
	Station = Theme.Color.brass,
	LastCall = Theme.Color.alarm,
	Upgrade = Theme.Color.go,
	RunEnd = Theme.Color.brass,
	Banked = Theme.Color.brass, -- a stop's Brass banked (ProgressionService.BankStop)
}

local feed: Frame
local alertLabel: TextLabel
local alertPin: (Player?) -> ()
local alertScale: UIScale
local popups: Frame
local fadeFrame: Frame
local edges: { Frame } = {}
local shade: { Frame } = {}
local shadeShown = 0
local alertToken = 0
local slate: CanvasGroup
local slateLabel: TextLabel
local slateToken = 0
local title: CanvasGroup
local titleName: TextLabel
local titleSub: TextLabel
local titleScale: UIScale
local titleToken = 0
local titleSize = 1 -- the card's scale: smaller on a phone
local SLATE_COLOR = Color3.fromRGB(40, 44, 42) -- school slate in a wooden frame
local SLATE_WOOD = Color3.fromRGB(96, 62, 38)
local SLATE_CHALK = Color3.fromRGB(232, 230, 220)
local SLATE_SHOWN = UDim2.new(0.5, 0, 0, 8)
local SLATE_HIDDEN = UDim2.new(0.5, 0, 0, -12)
local feedOrder = 0

-- The dread vignette reaches further in than the pulse edges, and sits under them.
local SHADE_SPECS = {
	{ size = UDim2.fromScale(1, 0.34), pos = UDim2.fromScale(0, 0), rotation = 90 },
	{ size = UDim2.fromScale(1, 0.34), pos = UDim2.fromScale(0, 0.66), rotation = -90 },
	{ size = UDim2.fromScale(0.26, 1), pos = UDim2.fromScale(0, 0), rotation = 0 },
	{ size = UDim2.fromScale(0.26, 1), pos = UDim2.fromScale(0.74, 0), rotation = 180 },
}
local SHADE_MAX = 0.55 -- opacity at the screen's edge at full dread: never pitch black
-- Not lights out but a cold, lonely dark: blue-grey gathering at the edges while the colour drains.
local SHADE_COLOR = Color3.fromRGB(34, 42, 56)
local SHADE_TINT = Color3.fromRGB(214, 226, 242) -- the whole view cools toward this at full dread
local SHADE_DESATURATE = 0.35
local dreadGrade: ColorCorrectionEffect? = nil

-- Your body instead of bars: wounds bleed in from the edges and drain the colour, a spent
-- sprint closes the edges in grey.
local wounds: { Frame } = {}
local breath: { Frame } = {}
local vitalsGrade: ColorCorrectionEffect? = nil
local WOUND_COLOR = Color3.fromRGB(86, 8, 6)
-- the wound edges' colour now (Overlay.woundTone: a cold grab turns blood to a frozen wine)
local woundTone: Color3 = WOUND_COLOR
local BREATH_COLOR = Color3.fromRGB(18, 20, 26)
-- they stay out at the rim, clear of the middle of the view
local VITAL_SPECS = {
	{ size = UDim2.fromScale(1, 0.24), pos = UDim2.fromScale(0, 0), rotation = 90 },
	{ size = UDim2.fromScale(1, 0.24), pos = UDim2.fromScale(0, 0.76), rotation = -90 },
	{ size = UDim2.fromScale(0.18, 1), pos = UDim2.fromScale(0, 0), rotation = 0 },
	{ size = UDim2.fromScale(0.18, 1), pos = UDim2.fromScale(0.82, 0), rotation = 180 },
}

function Overlay.mount(gui: ScreenGui)
	feed = Ui.new("Frame", {
		Name = "Feed",
		Size = UDim2.fromOffset(420, 200),
		Position = UDim2.new(0, 16, 1, -24),
		AnchorPoint = Vector2.new(0, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	local feedList =
		Ui.list(Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Left, Enum.VerticalAlignment.Bottom)
	feedList.Parent = feed
	-- on a touch screen the bottom-left corner belongs to the thumbstick (and the top right to the crew
	-- roster): the feed reads down from the top centre instead
	local function placeFeed()
		local compact = gui:GetAttribute("Compact") == true or UserInputService.TouchEnabled
		feed.AnchorPoint = if compact then Vector2.new(0.5, 0) else Vector2.new(0, 1)
		feed.Position = if compact then UDim2.new(0.5, 0, 0, 8) else UDim2.new(0, 16, 1, -24)
		feedList.HorizontalAlignment = if compact
			then Enum.HorizontalAlignment.Center
			else Enum.HorizontalAlignment.Left
		feedList.VerticalAlignment = if compact
			then Enum.VerticalAlignment.Top
			else Enum.VerticalAlignment.Bottom
	end
	placeFeed()
	gui:GetAttributeChangedSignal("Compact"):Connect(placeFeed)
	-- every word popup reads a little smaller on a phone (owner's phone run, 12-05)
	Ui.phoneScale(feed, gui, 0.72)

	alertLabel = Ui.text({
		Name = "Alert",
		Text = "",
		Font = Theme.Font.alert,
		TextSize = 44,
		Color = Theme.Color.white,
		Size = UDim2.new(0.92, 0, 0, 56),
		Position = UDim2.new(0.5, 0, 0, 124),
		AnchorPoint = Vector2.new(0.5, 0),
		XAlign = Enum.TextXAlignment.Center,
	})
	-- a long line shrinks to the screen's width instead of running off both edges (owner, 12-04)
	alertLabel.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = 44, MinTextSize = 18, Parent = alertLabel })
	alertLabel.TextStrokeTransparency = 0.4
	alertLabel.TextTransparency = 1
	alertLabel.TextStrokeColor3 = Theme.Color.black
	alertLabel.Parent = gui
	alertPin = PlusPin.beside(alertLabel, 24)
	alertScale = Ui.new("UIScale", { Parent = alertLabel })
	-- the big centre line is smaller on a phone
	local function fitAlert()
		alertLabel.TextSize = if gui:GetAttribute("Compact") == true then 15 else 44 -- was 28, then 22, then 18 (owner 12-05, 12-06: popups still a bit large on phone)
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(fitAlert)
	fitAlert()

	-- the stop's name card on arrival (Overlay.title): the name between engraved brass rules on a
	-- soft band of shadow, so it reads over snow or a lit platform alike
	title = Ui.new("CanvasGroup", {
		Name = "Title",
		Size = UDim2.fromOffset(640, 124),
		Position = UDim2.new(0.5, 0, 0, 100),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundTransparency = 1,
		GroupTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	titleScale = Ui.new("UIScale", { Parent = title })
	local function fade(edge: number, middle: number): NumberSequence
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(edge, middle),
			NumberSequenceKeypoint.new(1 - edge, middle),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	local band = Ui.new("Frame", {
		Name = "Band",
		Size = UDim2.new(1, 0, 0, 108), -- from the top rule to the bottom one, so its edges sit on brass
		Position = UDim2.fromOffset(0, 9),
		BackgroundColor3 = Theme.Color.black,
		BorderSizePixel = 0,
		Parent = title,
	})
	Ui.new("UIGradient", { Transparency = fade(0.5, 0.5), Parent = band })
	local function rule(y: number, thickness: number, width: number)
		local line = Ui.new("Frame", {
			Name = "Rule",
			Size = UDim2.new(width, 0, 0, thickness),
			Position = UDim2.new(0.5, 0, 0, y),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundColor3 = Theme.Color.brass,
			BorderSizePixel = 0,
			Parent = title,
		})
		Ui.new("UIGradient", { Transparency = fade(0.2, 0), Parent = line })
	end
	rule(14, 2, 0.62) -- a double rule above and below, thick outside, thin inside
	rule(19, 1, 0.5)
	rule(108, 1, 0.5)
	rule(112, 2, 0.62)
	titleName = Ui.text({
		Name = "Name",
		Font = Theme.Font.display,
		TextSize = 64,
		Color = Theme.Color.white,
		Size = UDim2.new(1, 0, 0, 66),
		Position = UDim2.fromOffset(0, 21),
		XAlign = Enum.TextXAlignment.Center,
	})
	titleName.TextStrokeColor3 = Theme.Color.black
	titleName.TextStrokeTransparency = 0.5
	titleName.Parent = title
	titleSub = Ui.text({
		Name = "Sub",
		Font = Theme.Font.display,
		TextSize = 18,
		Color = Theme.Color.brassLight,
		Size = UDim2.new(1, 0, 0, 20),
		Position = UDim2.fromOffset(0, 85),
		XAlign = Enum.TextXAlignment.Center,
	})
	titleSub.TextStrokeColor3 = Theme.Color.black
	titleSub.TextStrokeTransparency = 0.6
	titleSub.Parent = title
	local function fitTitle()
		titleSize = if gui:GetAttribute("Compact") == true then 0.52 else 1 -- was 0.6, then 0.48, then 0.42 (owner 12-05); 0.42 read too small on a phone (owner 12-06)
		titleScale.Scale = titleSize
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(fitTitle)
	fitTitle()

	slate = Ui.new("CanvasGroup", {
		Name = "Slate",
		ZIndex = 61, -- above the run ticket
		Size = UDim2.fromOffset(280, 36),
		Position = SLATE_HIDDEN,
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = SLATE_COLOR,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	local art = Theme.Image.slate
	if art.id ~= "" then
		-- the rendered slate: oak frame and brass corners keep their size, the stone stretches
		slate.BackgroundTransparency = 1
		Ui.new("ImageLabel", {
			Name = "Board",
			Image = art.id,
			ScaleType = Enum.ScaleType.Slice,
			SliceCenter = art.slice,
			SliceScale = art.scale,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			ZIndex = 0, -- under the chalk
			Parent = slate,
		})
	else
		Ui.corner(3).Parent = slate
		Ui.stroke(SLATE_WOOD, 3, 0).Parent = slate
	end
	slateLabel = Ui.text({
		Name = "Chalk",
		Text = "",
		Font = Theme.Font.chalk,
		TextSize = 22,
		Color = SLATE_CHALK,
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		XAlign = Enum.TextXAlignment.Center,
	})
	slateLabel.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 12, Parent = slateLabel })
	slateLabel.Parent = slate
	Ui.phoneScale(slate, gui, 0.72)

	popups = Ui.new("Frame", {
		Name = "Popups",
		Size = UDim2.fromOffset(300, 200),
		Position = UDim2.new(0.5, 0, 1, -110),
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		Parent = gui,
	})
	Ui.phoneScale(popups, gui, 0.62) -- was 0.72 (owner 12-06: a bit too large)

	-- Edge effects get their own ScreenGui that covers the top bar's inset too, so the
	-- vignettes shade the whole screen instead of leaving a lighter band along the top.
	local screen = Instance.new("ScreenGui")
	screen.Name = "LastTrainOutEdges"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = gui.DisplayOrder + 1
	screen.Parent = gui.Parent
	-- The edge shading (hit pulses, dread, vitals) sits UNDER the HUD so the HUD stays readable;
	-- only the full-screen fade above covers it.
	local under = Instance.new("ScreenGui")
	under.Name = "LastTrainOutEdgesUnder"
	under.ResetOnSpawn = false
	under.IgnoreGuiInset = true
	under.ScreenInsets = Enum.ScreenInsets.None
	under.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	under.DisplayOrder = gui.DisplayOrder - 2 -- under the train camera's gui (4) too
	under.Parent = gui.Parent

	-- Vignette: four edge bands with gradients toward the centre.
	local specs = {
		{ size = UDim2.fromScale(1, 0.22), pos = UDim2.fromScale(0, 0), rotation = 90 },
		{ size = UDim2.fromScale(1, 0.22), pos = UDim2.fromScale(0, 0.78), rotation = -90 },
		{ size = UDim2.fromScale(0.16, 1), pos = UDim2.fromScale(0, 0), rotation = 0 },
		{ size = UDim2.fromScale(0.16, 1), pos = UDim2.fromScale(0.84, 0), rotation = 180 },
	}
	for _, spec in specs do
		local edge = Ui.new("Frame", {
			Name = "Vignette",
			Size = spec.size,
			Position = spec.pos,
			BackgroundColor3 = Theme.Color.signal,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 20,
			Parent = under,
		})
		Ui.new("UIGradient", {
			Rotation = spec.rotation,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = edge,
		})
		table.insert(edges, edge)
	end

	for _, spec in SHADE_SPECS do
		local edge = Ui.new("Frame", {
			Name = "Dread",
			Size = spec.size,
			Position = spec.pos,
			BackgroundColor3 = SHADE_COLOR,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ZIndex = 19,
			Parent = under,
		})
		Ui.new("UIGradient", {
			Rotation = spec.rotation,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(0.35, 0.6),
				NumberSequenceKeypoint.new(0.7, 0.92),
				NumberSequenceKeypoint.new(1, 1),
			}),
			Parent = edge,
		})
		table.insert(shade, edge)
	end

	for _, set in { { list = wounds, color = WOUND_COLOR }, { list = breath, color = BREATH_COLOR } } do
		for _, spec in VITAL_SPECS do
			local edge = Ui.new("Frame", {
				Name = "Vitals",
				Size = spec.size,
				Position = spec.pos,
				BackgroundColor3 = set.color,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ZIndex = 18,
				Parent = under,
			})
			Ui.new("UIGradient", {
				Rotation = spec.rotation,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.35, 0.75),
					NumberSequenceKeypoint.new(1, 1),
				}),
				Parent = edge,
			})
			table.insert(set.list, edge)
		end
	end

	fadeFrame = Ui.new("Frame", {
		Name = "Fade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.black,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 50,
		Parent = screen,
	})
end

function Overlay.feed(kind: string, text: string)
	feedOrder += 1
	local color = FEED_KINDS[kind] or Theme.Color.white
	local row = Ui.new("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.35,
		LayoutOrder = feedOrder,
		AutomaticSize = Enum.AutomaticSize.X,
		Parent = feed,
	})
	row.Size = UDim2.fromOffset(0, 24)
	Ui.corner(2).Parent = row
	Ui.padding(3, 10, 3, 12).Parent = row
	Ui.new("Frame", {
		Size = UDim2.new(0, 3, 1, 4),
		Position = UDim2.fromOffset(-9, -2),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Parent = row,
	})
	local label =
		Ui.text({ Text = text, TextSize = 15, Color = color, AutoX = true, Size = UDim2.fromScale(0, 1) })
	if kind == "Banked" and Theme.Image.brassToken ~= "" then
		-- the fare token drops in beside the line, a beat before it settles
		Ui.new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 6),
			SortOrder = Enum.SortOrder.LayoutOrder,
			Parent = row,
		})
		local holder = Ui.new("Frame", {
			Size = UDim2.fromOffset(22, 22),
			BackgroundTransparency = 1,
			LayoutOrder = 1,
			Parent = row,
		})
		local token = Ui.new("ImageLabel", {
			Image = Theme.Image.brassToken,
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(12, 12),
			Rotation = -25,
			Parent = holder,
		})
		Ui.tween(
			token,
			{ Size = UDim2.fromOffset(22, 22), Rotation = 0 },
			TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		)
		label.LayoutOrder = 2
		task.delay(7, function()
			if token.Parent then
				Ui.tween(token, { ImageTransparency = 1 }, TweenInfo.new(0.6))
			end
		end)
	end
	label.Parent = row
	local items = {}
	for _, child in feed:GetChildren() do
		if child:IsA("Frame") then
			table.insert(items, child)
		end
	end
	if #items > 6 then
		table.sort(items, function(a, b)
			return a.LayoutOrder < b.LayoutOrder
		end)
		items[1]:Destroy()
	end
	task.delay(7, function()
		if row.Parent then
			Ui.tween(row, { BackgroundTransparency = 1 }, TweenInfo.new(0.6))
			Ui.tween(label, { TextTransparency = 1 }, TweenInfo.new(0.6))
			task.wait(0.65)
			row:Destroy()
		end
	end)
end

local function hideTitle(seconds: number)
	titleToken += 1
	local token = titleToken
	Ui.tween(title, { GroupTransparency = 1 }, TweenInfo.new(seconds))
	task.delay(seconds, function()
		if token == titleToken then
			title.Visible = false
		end
	end)
end

-- `size` scales the line (1 = full; the hull breach line is 0.8).
function Overlay.alert(text: string, color: Color3?, seconds: number?, size: number?, subject: Player?)
	if title.Visible then
		hideTitle(0.25) -- a newer centre line takes the stage
	end
	alertToken += 1
	local token = alertToken
	alertLabel.Text = text
	alertPin(subject)
	alertLabel.TextColor3 = color or Theme.Color.white
	alertLabel.TextTransparency = 0
	alertLabel.TextStrokeTransparency = 0.4
	local s = size or 1
	alertScale.Scale = 1.25 * s
	Ui.tween(alertScale, { Scale = s }, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
	task.delay(seconds or 2.4, function()
		if token == alertToken then
			alertPin(nil)
			Ui.tween(alertLabel, { TextTransparency = 1, TextStrokeTransparency = 1 }, TweenInfo.new(0.5))
		end
	end)
end

-- The stop's name card: lands like a stamp, holds, then fades. `sub` is the small line under it.
function Overlay.title(name: string, sub: string?, seconds: number?)
	titleToken += 1
	local token = titleToken
	titleName.Text = name
	titleSub.Text = sub or ""
	title.Visible = true
	title.GroupTransparency = 1
	titleScale.Scale = titleSize * 1.12
	Ui.tween(title, { GroupTransparency = 0 }, TweenInfo.new(0.2))
	Ui.tween(
		titleScale,
		{ Scale = titleSize },
		TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	)
	task.delay(0.3 + (seconds or 2), function()
		if token == titleToken then
			hideTitle(0.6)
		end
	end)
end

-- A chalk slate slides down at the top, holds and fades. Never stacks: a newer one replaces it.
function Overlay.slate(text: string)
	slateToken += 1
	local token = slateToken
	slateLabel.Text = text
	slate.Visible = true
	slate.Position = SLATE_HIDDEN
	slate.GroupTransparency = 1
	local slide = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	Ui.tween(slate, { Position = SLATE_SHOWN, GroupTransparency = 0 }, slide)
	task.delay(0.25 + 3, function()
		if token ~= slateToken then
			return
		end
		Ui.tween(slate, { GroupTransparency = 1 }, TweenInfo.new(0.4))
		task.wait(0.4)
		if token == slateToken then
			slate.Visible = false
		end
	end)
end

function Overlay.popup(text: string, color: Color3?)
	local label = Ui.text({
		Text = text,
		Font = Theme.Font.display,
		TextSize = 24,
		Color = color or Theme.Color.brassLight,
		Size = UDim2.new(1, 0, 0, 28),
		Position = UDim2.fromScale(0, 1),
		AnchorPoint = Vector2.new(0, 1),
		XAlign = Enum.TextXAlignment.Center,
	})
	label.TextStrokeTransparency = 0.5
	label.Parent = popups
	Ui.tween(
		label,
		{ Position = UDim2.new(0, 0, 1, -120) },
		TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	)
	task.delay(1.0, function()
		Ui.tween(label, { TextTransparency = 1, TextStrokeTransparency = 1 }, TweenInfo.new(0.6))
		task.wait(0.65)
		label:Destroy()
	end)
end

function Overlay.pulse(color: Color3, strength: number, seconds: number)
	for _, edge in edges do
		edge.BackgroundColor3 = color
		edge.BackgroundTransparency = 1 - strength
		Ui.tween(
			edge,
			{ BackgroundTransparency = 1 },
			TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		)
	end
end

-- Dread from 0 to 1: the edges of the screen darken as a Hollow closes in.
function Overlay.dread(level: number)
	local alpha = math.floor(level * SHADE_MAX * 100 + 0.5) / 100
	if alpha == shadeShown then
		return
	end
	shadeShown = alpha
	for _, edge in shade do
		edge.BackgroundTransparency = 1 - alpha
	end
	local camera = workspace.CurrentCamera
	if dreadGrade == nil or dreadGrade.Parent ~= camera then
		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "Dread"
		grade.Parent = camera
		dreadGrade = grade
	end
	local grade = dreadGrade :: ColorCorrectionEffect
	grade.Saturation = -SHADE_DESATURATE * level
	grade.TintColor = Color3.new(1, 1, 1):Lerp(SHADE_TINT, level)
	grade.Enabled = level > 0.005
end

-- The colour wounds bleed in with: nil for the ordinary blood red. The Stalker's cold grab (Tuning.GrabLook)
-- turns it to a frozen wine so the hurt still reads as blood but sits with the cold instead of clashing
-- (owner 2026-11-22: the cold and the red did not mix on screen).
function Overlay.woundTone(color: Color3?)
	woundTone = color or WOUND_COLOR
	for _, edge in wounds do
		edge.BackgroundColor3 = woundTone
	end
end

-- Wound 0..1 (missing health) and winded 0..1 (spent stamina), set every frame.
function Overlay.vitals(wound: number, winded: number)
	for _, edge in wounds do
		edge.BackgroundTransparency = 1 - wound * 0.6
	end
	for _, edge in breath do
		edge.BackgroundTransparency = 1 - winded * 0.45
	end
	local camera = workspace.CurrentCamera
	if vitalsGrade == nil or vitalsGrade.Parent ~= camera then
		local grade = Instance.new("ColorCorrectionEffect")
		grade.Name = "Vitals"
		grade.Parent = camera
		vitalsGrade = grade
	end
	local grade = vitalsGrade :: ColorCorrectionEffect
	grade.Saturation = -0.75 * wound - 0.15 * winded
	grade.Contrast = 0.12 * wound
	grade.Enabled = wound > 0.001 or winded > 0.001
end

function Overlay.fade(toBlack: boolean, seconds: number?)
	Ui.tween(
		fadeFrame,
		{ BackgroundTransparency = if toBlack then 0 else 1 },
		TweenInfo.new(seconds or 0.5, Enum.EasingStyle.Quad)
	)
end

-- A flat dim over the whole screen that clears over `seconds` (no darker edges: fine on phones).
function Overlay.dim(strength: number, seconds: number)
	fadeFrame.BackgroundTransparency = 1 - strength
	Ui.tween(fadeFrame, { BackgroundTransparency = 1 }, TweenInfo.new(seconds, Enum.EasingStyle.Quad))
end

-- Fades out, waits, and fades back in; used around teleports.
function Overlay.blink(hold: number?)
	task.spawn(function()
		Overlay.fade(true, 0.35)
		task.wait(0.35 + (hold or 0.6))
		Overlay.fade(false, 0.6)
	end)
end

function Overlay.localName(): string
	return Players.LocalPlayer.DisplayName
end

return Overlay

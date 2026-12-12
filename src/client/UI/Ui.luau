--!strict
--[[
	Tiny declarative helper for building Roblox UI in code.

	Ui.new("Frame", { Size = ..., [Ui.Children] = { ... }, [Ui.On "Activated"] = fn })
	Properties are assigned in one place; children are parented last so layout
	objects measure once. Shared components (panels, buttons, labels) live here.
]]

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local Registry = require(script.Parent.Parent.Registry)

local Ui = {}

local CHILDREN = newproxy(false)
Ui.Children = CHILDREN

local eventKeys: { [string]: any } = {}
function Ui.On(eventName: string): any
	local key = eventKeys[eventName]
	if key == nil then
		key = newproxy(false)
		eventKeys[eventName] = key
	end
	return key
end

local function eventNameOf(key: any): string?
	for name, value in eventKeys do
		if value == key then
			return name
		end
	end
	return nil
end

-- Draws `target` at `scale` of its size while `gui` is in the phone layout (its Compact attribute,
-- UIController), full size otherwise: popups take less of a phone's screen.
function Ui.phoneScale(target: GuiObject, gui: Instance, scale: number): UIScale
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "PhoneScale"
	uiScale.Parent = target
	local function fit()
		uiScale.Scale = if gui:GetAttribute("Compact") == true then scale else 1
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(fit)
	fit()
	return uiScale
end

function Ui.new(className: string, props: { [any]: any }?, children: { Instance }?): any
	local instance = Instance.new(className)
	local p: { [any]: any } = props or {}
	local kids: { Instance }? = children or p[CHILDREN]
	for key, value in p do
		if key == CHILDREN or key == "Parent" then
			continue
		end
		if type(key) == "userdata" then
			local eventName = eventNameOf(key)
			if eventName then
				(instance :: any)[eventName]:Connect(value)
			end
		else
			(instance :: any)[key] = value
		end
	end
	if kids then
		for _, child in kids do
			child.Parent = instance
		end
	end
	if p.Parent then
		instance.Parent = p.Parent
	end
	return instance
end

-- While `parent` shows, the mouse is free and the cursor visible, even in first person or with
-- the Locked camera's mouse lock (an invisible GuiButton.Modal; the engine frees the mouse while
-- any visible one exists). Every menu that wants clicking carries one.
function Ui.freeCursor(parent: GuiObject): TextButton
	return Ui.new("TextButton", {
		Name = "FreeCursor",
		Modal = true,
		Size = UDim2.fromOffset(0, 0),
		BackgroundTransparency = 1,
		Text = "",
		Selectable = false,
		AutoButtonColor = false,
		Parent = parent,
	})
end

function Ui.corner(radius: number?): UICorner
	return Ui.new("UICorner", { CornerRadius = UDim.new(0, radius or Theme.Corner) })
end

--[[
	Pressed ink on card (owner: text "looks flat", 11-09): letterpress pushes the paper in, so a faint
	lighter lip shows 1 px under each letter, and the ink lets a little of the card's grain through.
	The lip is a sibling one ZIndex below that follows the label's text, size and place. Card text only;
	text on dark material stays as it is.
]]
function Ui.pressInk(l: TextLabel, card: Color3)
	l.TextTransparency = math.max(l.TextTransparency, 0.06)
	local lip = l:Clone()
	lip.Name = l.Name .. "Lip"
	for _, child in lip:GetChildren() do
		if not child:IsA("UITextSizeConstraint") then
			child:Destroy()
		end
	end
	lip.TextColor3 = card:Lerp(Color3.new(1, 1, 1), 0.4)
	lip.TextTransparency = 0.55
	lip.TextStrokeTransparency = 1
	-- plain text only: a coloured <font> tag copied into the lip printed a dark second phrase under the
	-- title, and a lip that kept its old size or face while the title scaled read as a clear overlap (owner, 12-01)
	lip.RichText = false
	lip.ZIndex = l.ZIndex - 1
	local function follow()
		lip.Text = l.ContentText
		lip.TextSize = l.TextSize
		lip.TextScaled = l.TextScaled
		lip.TextWrapped = l.TextWrapped
		lip.TextTruncate = l.TextTruncate
		lip.FontFace = l.FontFace
		lip.TextXAlignment = l.TextXAlignment
		lip.TextYAlignment = l.TextYAlignment
		lip.Size = l.Size
		lip.AnchorPoint = l.AnchorPoint
		lip.Position = l.Position + UDim2.fromOffset(0, 1)
		lip.Rotation = l.Rotation
		lip.Visible = l.Visible and l.TextTransparency < 0.9
		if lip.Parent ~= l.Parent then
			lip.Parent = l.Parent
		end
	end
	for _, prop in
		{
			"Text",
			"ContentText",
			"TextSize",
			"TextScaled",
			"TextWrapped",
			"TextTruncate",
			"FontFace",
			"TextXAlignment",
			"TextYAlignment",
			"Size",
			"Position",
			"AnchorPoint",
			"Rotation",
			"Visible",
			"TextTransparency",
			"Parent",
		}
	do
		l:GetPropertyChangedSignal(prop):Connect(follow)
	end
	-- A size limit added to the title after this call (shrink() runs after pressInk on the tickets) must
	-- reach the lip too, or the lip scales to its full box and prints larger behind the title (owner, 12-04).
	local function mirrorLimit(child: Instance)
		if not child:IsA("UITextSizeConstraint") then
			return
		end
		local limit = child :: UITextSizeConstraint
		local found = lip:FindFirstChildWhichIsA("UITextSizeConstraint")
		local copy: UITextSizeConstraint = if found then found else Instance.new("UITextSizeConstraint")
		copy.Parent = lip
		local function sync()
			copy.MaxTextSize = limit.MaxTextSize
			copy.MinTextSize = limit.MinTextSize
		end
		limit.Changed:Connect(sync)
		sync()
	end
	l.ChildAdded:Connect(mirrorLimit)
	l.Destroying:Connect(function()
		lip:Destroy()
	end)
	follow()
end

function Ui.stroke(color: Color3?, thickness: number?, transparency: number?): UIStroke
	return Ui.new("UIStroke", {
		Color = color or Theme.Color.brass,
		Thickness = thickness or 1,
		Transparency = transparency or 0.35,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Ui.unreadDot(parent: GuiObject, diameter: number?): Frame
	local size = diameter or 10
	local dot = Ui.new("Frame", {
		Name = "UnreadDot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -1, 0, 1),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = Color3.fromHex("E3534E"),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = parent.ZIndex + 1,
		Parent = parent,
	})
	Ui.corner(size).Parent = dot
	Ui.stroke(Theme.Color.inkDeep, 1, 0).Parent = dot
	return dot
end

function Ui.padding(top: number, right: number?, bottom: number?, left: number?): UIPadding
	return Ui.new("UIPadding", {
		PaddingTop = UDim.new(0, top),
		PaddingRight = UDim.new(0, right or top),
		PaddingBottom = UDim.new(0, bottom or top),
		PaddingLeft = UDim.new(0, left or right or top),
	})
end

function Ui.list(
	direction: Enum.FillDirection,
	gap: number,
	align: Enum.HorizontalAlignment?,
	valign: Enum.VerticalAlignment?
): UIListLayout
	return Ui.new("UIListLayout", {
		FillDirection = direction,
		Padding = UDim.new(0, gap),
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		VerticalAlignment = valign or Enum.VerticalAlignment.Top,
		SortOrder = Enum.SortOrder.LayoutOrder,
	})
end

function Ui.tween(instance: Instance, goal: { [string]: any }, info: TweenInfo?): Tween
	local tween = TweenService:Create(instance, info or Theme.Tween, goal)
	tween:Play()
	return tween
end

export type TextProps = {
	Text: string?,
	Size: UDim2?,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	Font: Font?,
	TextSize: number?,
	Color: Color3?,
	XAlign: Enum.TextXAlignment?,
	YAlign: Enum.TextYAlignment?,
	Name: string?,
	LayoutOrder: number?,
	AutoX: boolean?,
	Wrapped: boolean?,
	Rich: boolean?,
	Transparency: number?,
}

function Ui.text(props: TextProps): TextLabel
	return Ui.new("TextLabel", {
		Name = props.Name or "Label",
		BackgroundTransparency = 1,
		Text = props.Text or "",
		Size = props.Size or UDim2.new(1, 0, 0, (props.TextSize or 16) + 4),
		Position = props.Position or UDim2.new(),
		AnchorPoint = props.AnchorPoint or Vector2.zero,
		FontFace = props.Font or Theme.Font.body,
		TextSize = props.TextSize or 16,
		TextColor3 = props.Color or Theme.Color.white,
		TextXAlignment = props.XAlign or Enum.TextXAlignment.Left,
		TextYAlignment = props.YAlign or Enum.TextYAlignment.Center,
		TextWrapped = props.Wrapped == true,
		RichText = props.Rich == true,
		AutomaticSize = if props.AutoX then Enum.AutomaticSize.X else Enum.AutomaticSize.None,
		LayoutOrder = props.LayoutOrder or 0,
		TextTransparency = props.Transparency or 0,
	})
end

-- Warm ticket-office leather in a brass rim, shared by lobby cards, prompts and the run HUD.
function Ui.panel(props: { [any]: any }): ImageLabel
	local frame = Ui.new("ImageLabel", props)
	frame.BackgroundColor3 = props.BackgroundColor3 or Theme.Color.leather
	frame.BackgroundTransparency = props.BackgroundTransparency or 0.04
	frame.BorderSizePixel = 0
	frame.Image = Theme.Image.cardLeather.id
	frame.ScaleType = Enum.ScaleType.Slice
	frame.SliceCenter = Theme.Image.cardLeather.slice
	frame.SliceScale = props.SliceScale or Theme.Slice.panel
	Ui.corner().Parent = frame
	return frame
end

-- Aged card stock, burnt at the edges, with a perforated edge along one side.
function Ui.ticket(props: { [any]: any }): ImageLabel
	local frame = Ui.new("ImageLabel", props)
	frame.BackgroundColor3 = props.BackgroundColor3 or Theme.Color.paper
	frame.BorderSizePixel = 0
	frame.Image = Theme.Image.card.id
	frame.ScaleType = Enum.ScaleType.Slice
	frame.SliceCenter = Theme.Image.card.slice
	frame.SliceScale = props.SliceScale or Theme.Slice.card
	Ui.corner(2).Parent = frame
	Ui.new("ImageLabel", {
		Name = "Grain",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Image = Theme.Image.paperGrain,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = UDim2.fromOffset(256, 256),
		ImageTransparency = 0.62,
		ZIndex = frame.ZIndex,
		Parent = frame,
	})
	local perforation = Ui.new("Frame", {
		Name = "Perforation",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 6, 1, -12),
		Position = UDim2.fromOffset(9, 6),
		ZIndex = (frame.ZIndex or 1) + 1,
	})
	Ui.list(Enum.FillDirection.Vertical, 4, Enum.HorizontalAlignment.Center).Parent = perforation
	for i = 1, 24 do
		-- punched through: the soot behind the card shows in each hole
		Ui.new("ImageLabel", {
			Size = UDim2.fromOffset(5, 5),
			BackgroundTransparency = 1,
			Image = Theme.Image.punch,
			ImageColor3 = Theme.Color.steel,
			ImageTransparency = 0.15,
			LayoutOrder = i,
			ZIndex = perforation.ZIndex,
			Parent = perforation,
		})
	end
	perforation.ClipsDescendants = true
	perforation.Parent = frame
	return frame
end

export type ButtonStyle = "Primary" | "Secondary" | "Danger" | "Paper"

local STYLES: { [string]: { bg: Color3, text: Color3, stroke: Color3 } } = {
	Primary = { bg = Theme.Color.brass, text = Theme.Color.ink, stroke = Theme.Color.brassLight },
	Secondary = { bg = Theme.Color.leather, text = Theme.Color.brassLight, stroke = Theme.Color.brass },
	Danger = { bg = Theme.Color.mahogany, text = Theme.Color.alarm, stroke = Theme.Color.alarmRim }, -- no red (owner, 11-10)
	Paper = { bg = Theme.Color.paper, text = Theme.Color.ink, stroke = Theme.Color.paperShade },
}

local KEEL = 4 -- the plate's dark underside, in px; it collapses to 1 while pressed
local function keelColor(face: Color3): Color3
	return Color3.new(face.R * 0.5, face.G * 0.5, face.B * 0.5)
end

-- Four brass corner brackets just outside a button: what gamepad selection looks like.
local function brackets(): Frame
	local frame = Ui.new("Frame", {
		Name = "Brackets",
		Size = UDim2.new(1, 10, 1, 10),
		Position = UDim2.fromOffset(-5, -5),
		BackgroundTransparency = 1,
	})
	for _, corner in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
		for _, long in { true, false } do
			Ui.new("Frame", {
				AnchorPoint = corner,
				Position = UDim2.fromScale(corner.X, corner.Y),
				Size = if long then UDim2.fromOffset(12, 3) else UDim2.fromOffset(3, 12),
				BackgroundColor3 = Theme.Color.brassLight,
				BorderSizePixel = 0,
				Parent = frame,
			})
		end
	end
	return frame
end

--[[
	An enamel plate: flat face, hairline rim and a dark keel along the bottom edge.
	Hover lifts a faint sheen, pressing collapses the keel and darkens the face,
	gamepad selection shows corner brackets, and a disabled plate goes dull and flat.
	Callers may still recolour BackgroundColor3; the keel follows it.
]]
function Ui.button(
	text: string,
	style: ButtonStyle?,
	onClick: (() -> ())?,
	props: { [any]: any }?
): TextButton
	local s = STYLES[style or "Primary"]
	local p: { [any]: any } = props or {}
	local button = Ui.new("TextButton", {
		Name = p.Name or "Button",
		Size = p.Size or UDim2.fromOffset(160, 40),
		Position = p.Position or UDim2.new(),
		AnchorPoint = p.AnchorPoint or Vector2.zero,
		LayoutOrder = p.LayoutOrder or 0,
		BackgroundColor3 = s.bg,
		AutoButtonColor = false,
		Text = text,
		FontFace = Theme.Font.display,
		TextSize = p.TextSize or 18,
		TextColor3 = s.text,
		BorderSizePixel = 0,
		Selectable = true,
		SelectionImageObject = brackets(),
	})
	-- it sounds its own key below; AudioController keys every other button on the screen
	button:SetAttribute("Keyed", true)
	Ui.corner(2).Parent = button
	Ui.new("UIPadding", { PaddingBottom = UDim.new(0, KEEL - 1), Parent = button })
	-- fired enamel: lit from the lamp above, darker toward the keel, a bright lip along the top
	Ui.new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(0.08, Color3.fromRGB(236, 232, 226)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(205, 198, 190)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 140, 130)),
		}),
		Parent = button,
	})
	local stroke = Ui.stroke(s.stroke, 1, 0.35)
	stroke.Parent = button
	local keel = Ui.new("Frame", {
		Name = "Keel",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, KEEL - 1),
		Size = UDim2.new(1, 0, 0, KEEL),
		BackgroundColor3 = keelColor(s.bg),
		BorderSizePixel = 0,
		Parent = button,
	})
	local shade = Ui.new("Frame", {
		Name = "Shade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Parent = button,
	})
	Ui.corner(2).Parent = shade
	button:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		keel.BackgroundColor3 = keelColor(button.BackgroundColor3)
	end)
	local hovering = false
	local function look(state: "Rest" | "Hover" | "Down")
		if button:GetAttribute("Disabled") then
			return
		end
		local quick = TweenInfo.new(0.07)
		if state == "Down" then
			shade.BackgroundColor3 = Color3.new(0, 0, 0)
			Ui.tween(shade, { BackgroundTransparency = 0.72 }, quick)
			Ui.tween(keel, { Size = UDim2.new(1, 0, 0, 1) }, quick)
		else
			shade.BackgroundColor3 = Color3.new(1, 1, 1)
			Ui.tween(shade, { BackgroundTransparency = if state == "Hover" then 0.86 else 1 })
			Ui.tween(keel, { Size = UDim2.new(1, 0, 0, KEEL) })
		end
		Ui.tween(stroke, { Transparency = if state == "Rest" then 0.35 else 0 })
	end
	button.MouseEnter:Connect(function()
		hovering = true
		look("Hover")
	end)
	button.MouseLeave:Connect(function()
		hovering = false
		look("Rest")
	end)
	button.SelectionGained:Connect(function()
		look("Hover")
	end)
	button.SelectionLost:Connect(function()
		look("Rest")
	end)
	-- the key sounds as the finger goes down, not when it lifts (Activated): a mouse or a touch
	-- here, a gamepad's A or Enter in Activated below
	local tappedAt = 0
	local function tap()
		-- only a press that changes something sounds: a button wired elsewhere marks itself Wired,
		-- and one whose press would change nothing right now (the choice already made) is Inert
		local wired = onClick ~= nil or button:GetAttribute("Wired") == true
		if
			wired
			and not button:GetAttribute("Disabled")
			and not button:GetAttribute("Inert")
			and Registry.AudioController
		then
			tappedAt = os.clock()
			Registry.AudioController.Tap("MenuClick")
		end
	end
	button.MouseButton1Down:Connect(function()
		look("Down")
		tap()
	end)
	button.MouseButton1Up:Connect(function()
		look(if hovering then "Hover" else "Rest")
	end)
	if onClick then
		button.Activated:Connect(function()
			if not button:GetAttribute("Disabled") then
				if os.clock() - tappedAt > 0.6 then
					tap() -- pressed without a pointer (gamepad A, Enter)
				end
				onClick()
			end
		end)
	end
	return button
end

-- Recolours a plate to another style (the keel follows).
function Ui.setButtonStyle(button: TextButton, style: ButtonStyle)
	local s = STYLES[style]
	button.BackgroundColor3 = s.bg
	button.TextColor3 = s.text
	local stroke = button:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = s.stroke
	end
end

-- A disabled plate: dull, flat (no keel), no hover, and it ignores clicks.
function Ui.setButtonEnabled(button: TextButton, enabled: boolean)
	button.Active = enabled
	button.AutoButtonColor = false
	button:SetAttribute("Disabled", not enabled)
	button.BackgroundTransparency = 0
	-- dull, but still legible: a disabled plate says why (NEED 2 MORE, EQUIPPED). The shade
	-- draws over the label, so it does the dulling and the label itself stays nearly opaque.
	button.TextTransparency = if enabled then 0 else 0.1
	local shade = button:FindFirstChild("Shade") :: Frame?
	if shade then
		shade.BackgroundColor3 = Theme.Color.steel
		shade.BackgroundTransparency = if enabled then 1 else 0.5
	end
	local keel = button:FindFirstChild("Keel") :: Frame?
	if keel then
		keel.Visible = enabled
	end
end

-- Horizontal meter: returns the frame and a setter(fraction, color?).
function Ui.meter(props: { [any]: any }): (Frame, (number, Color3?, boolean?) -> ())
	local options = table.clone(props)
	local fillColor = options.FillColor
	options.FillColor = nil
	local frame = Ui.new("Frame", options)
	frame.BackgroundColor3 = Theme.Color.black
	frame.BackgroundTransparency = 0.25
	frame.BorderSizePixel = 0
	Ui.corner(3).Parent = frame
	Ui.stroke(Theme.Color.steelLine, 1, 0.2).Parent = frame -- the gauge's engraved channel
	local fill = Ui.new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = fillColor or Theme.Color.brass,
		BorderSizePixel = 0,
		Parent = frame,
	})
	Ui.corner(3).Parent = fill
	-- a glass tube: bright along the top, sunk at the bottom
	Ui.new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(220, 214, 206)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(110, 100, 92)),
		}),
		Parent = fill,
	})
	local function set(fraction: number, color: Color3?, instant: boolean?)
		local size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
		if instant then
			fill.Size = size
		else
			Ui.tween(fill, { Size = size }, TweenInfo.new(0.25, Enum.EasingStyle.Quad))
		end
		if color then
			fill.BackgroundColor3 = color
		end
	end
	return frame, set
end

return Ui

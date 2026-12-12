--!strict
--[[
	The struggle check, shown while a Hollow has you. No plate: a few marks float low over the
	view so the grab itself stays on screen.

	  the grip's name, typed in bone over the scene (a check's verdict flashes in its place)
	  the skill-check bar: a thin dark track; a marker crosses it once, left to right. Press
	  while it is over the amber zone; the bright sliver in the zone's middle is a great hit
	  a hairline above the bar: the grab's clock running down, in red
	  a hairline below it: how close you are to tearing free, red to green
	  the key to press for your input device, a small chip that punches down (touch players
	  tap it), and a crewmate's name when one is pulling you free
]]

local UserInputService = game:GetService("UserInputService")

local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Struggle = {}

local root: Frame
local rule: Frame
local bar: Frame
local needle: Frame
local verdict: TextLabel
local zoneFrame: Frame
local greatFrame: Frame
local hitFlash: Frame -- a hit: the zone's place flashes bone-white (the zone itself is cleared at once)
local hitMark: Frame -- and the marker jolts up where it struck
local barRim: UIStroke -- the bar's rim: lights up on every verdict so a hit reads at a glance (owner, 12-01)
local title: TextLabel
local keyLabel: TextLabel
local keyScale: UIScale
local rootScale: UIScale
local fill: Frame
local helpers: TextLabel
local helperPin: (Player?) -> ()
local coach: TextLabel? = nil
local onPress: (() -> ())? = nil
local verdictUntil = 0
local fadeBase: { { inst: Frame, base: number } } = {} -- what Struggle.fade thins (their background)

local WIDTH = 320
local BAR_Y, BAR_W, BAR_H = 44, WIDTH, 16
local KEY_Y = 110 -- the key chip's centre
-- where the struggle sits, by screen height: on a phone higher, clear of the touch buttons along the bottom
local DESK_Y, PHONE_Y = 0.72, 0.5
local TRACK = Color3.fromRGB(10, 6, 6)
local ZONE = Color3.fromRGB(186, 132, 58) -- amber: a good press
local GREAT = Color3.fromRGB(255, 238, 196) -- its bright middle: a great one
local MARK = Color3.fromRGB(255, 250, 240)
local INK = Color3.fromRGB(40, 4, 6) -- the dark round the type, so it reads on anything
local BONE = Color3.fromRGB(238, 226, 204)
local FONT = Theme.Font.type -- typewritten, like the line's own notices
local KEY_FONT = Theme.Font.sign

-- The key for the input device the player last used.
local function keyText(): string
	local last = UserInputService:GetLastInputType()
	if string.find(last.Name, "Gamepad", 1, true) then
		return "A"
	elseif last == Enum.UserInputType.Touch then
		return "TAP"
	end
	return "SPACE"
end

local function line(name: string, y: number, color: Color3, parent: Instance): Frame
	local frame = Ui.new("Frame", {
		Name = name,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 2),
		Position = UDim2.fromOffset(0, y),
		ZIndex = 21,
		Parent = parent,
	})
	return frame
end

function Struggle.mount(gui: ScreenGui, press: () -> ())
	onPress = press
	root = Ui.new("Frame", {
		Name = "Struggle",
		Size = UDim2.fromOffset(WIDTH, 186),
		Position = UDim2.fromScale(0.5, DESK_Y),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	rootScale = Ui.new("UIScale", { Parent = root })
	local function place()
		root.Position = UDim2.fromScale(0.5, if gui:GetAttribute("Compact") == true then PHONE_Y else DESK_Y)
	end
	place()
	gui:GetAttributeChangedSignal("Compact"):Connect(place)

	title = Ui.text({
		Text = "",
		Font = FONT,
		TextSize = 30,
		Color = BONE,
		Size = UDim2.new(1, 80, 0, 34),
		Position = UDim2.fromOffset(-40, 0),
		XAlign = Enum.TextXAlignment.Center,
	})
	title.TextStrokeColor3 = INK
	title.TextStrokeTransparency = 0.25
	title.ZIndex = 21
	title.Parent = root
	verdict = Ui.text({
		Text = "",
		Font = KEY_FONT,
		TextSize = 30,
		Color = BONE,
		Size = UDim2.new(1, 0, 0, 34),
		XAlign = Enum.TextXAlignment.Center,
	})
	verdict.TextStrokeColor3 = INK
	verdict.TextStrokeTransparency = 0.2
	verdict.ZIndex = 25
	verdict.Parent = root

	-- the grab's clock, the bar, and the escape meter, stacked tight
	rule = line("Rule", BAR_Y - 5, Theme.Color.signal, root)
	bar = Ui.new("Frame", {
		Name = "Bar",
		Size = UDim2.fromOffset(BAR_W, BAR_H),
		Position = UDim2.fromOffset(0, BAR_Y),
		BackgroundColor3 = TRACK,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ZIndex = 21,
		Parent = root,
	})
	Ui.corner(5).Parent = bar
	barRim = Ui.stroke(INK, 1, 0.3)
	barRim.Parent = bar
	zoneFrame = Ui.new("Frame", {
		Name = "Zone",
		BackgroundColor3 = ZONE,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Visible = false,
		ZIndex = 22,
		Parent = bar,
	})
	Ui.corner(3).Parent = zoneFrame
	greatFrame = Ui.new("Frame", {
		Name = "Great",
		BackgroundColor3 = GREAT,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Visible = false,
		ZIndex = 23,
		Parent = bar,
	})
	needle = Ui.new("Frame", {
		Name = "Marker",
		Size = UDim2.new(0, 3, 1, 10),
		Position = UDim2.fromOffset(0, -5),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = MARK,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 24,
		Parent = bar,
	})
	Ui.stroke(Theme.Color.signal, 1, 0).Parent = needle
	hitFlash = Ui.new("Frame", {
		Name = "HitFlash",
		BackgroundColor3 = GREAT,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 25,
		Parent = bar,
	})
	Ui.corner(3).Parent = hitFlash
	hitMark = Ui.new("Frame", {
		Name = "HitMark",
		Size = UDim2.new(0, 3, 1, 10),
		Position = UDim2.fromOffset(0, -5),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = GREAT,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 26,
		Parent = bar,
	})
	local meter = line("Meter", BAR_Y + BAR_H + 3, TRACK, root)
	meter.Size = UDim2.new(1, 0, 0, 6)
	meter.BackgroundTransparency = 0.5
	fill = Ui.new("Frame", {
		Name = "Fill",
		BackgroundColor3 = Theme.Color.signal,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 22,
		Parent = meter,
	})

	-- the key to press, and the button touch players tap
	local keycap = Ui.new("TextButton", {
		Name = "Key",
		Size = UDim2.fromOffset(136, 72),
		Position = UDim2.fromOffset(WIDTH / 2, KEY_Y),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = TRACK,
		BackgroundTransparency = 0.35,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 22,
		Parent = root,
	})
	Ui.corner(4).Parent = keycap
	-- no typewriter key: the hit or miss answers with its own sound, as a keyboard press does
	keycap:SetAttribute("Keyed", true)
	Ui.stroke(ZONE, 2, 0.1).Parent = keycap
	keyScale = Ui.new("UIScale", { Parent = keycap })
	keyLabel = Ui.text({
		Text = "SPACE",
		Font = KEY_FONT,
		TextSize = 34,
		Color = GREAT,
		Size = UDim2.fromScale(1, 1),
		XAlign = Enum.TextXAlignment.Center,
	})
	keyLabel.ZIndex = 23
	keyLabel.Parent = keycap
	-- on the press, not the release (Activated waits for the finger to lift: a whole tap late)
	keycap.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			local handler = onPress
			if handler then
				handler()
			end
		end
	end)
	helpers = Ui.text({
		Text = "",
		Font = FONT,
		TextSize = 16,
		Color = Theme.Color.go,
		Position = UDim2.fromOffset(0, KEY_Y + 38),
		Size = UDim2.new(1, 0, 0, 18),
		XAlign = Enum.TextXAlignment.Center,
	})
	helpers.TextStrokeColor3 = INK
	helpers.TextStrokeTransparency = 0.3
	helpers.ZIndex = 21
	helpers.Parent = root
	helperPin = PlusPin.beside(helpers, 16)
	local hint = Ui.text({
		Text = "",
		Font = FONT,
		TextSize = 18,
		Color = BONE,
		Position = UDim2.fromOffset(-40, KEY_Y + 56),
		Size = UDim2.new(1, 80, 0, 20),
		XAlign = Enum.TextXAlignment.Center,
	})
	hint.TextStrokeColor3 = INK
	hint.TextStrokeTransparency = 0.25
	hint.ZIndex = 21
	hint.Parent = root
	coach = hint
	for _, inst in { bar, zoneFrame, greatFrame, needle, fill } do
		table.insert(fadeBase, { inst = inst, base = inst.BackgroundTransparency })
	end
end

-- The Ember Watcher's pin stage: the check thins away (0 clear, 1 gone). Call after `set` each frame.
function Struggle.fade(alpha: number)
	local a = math.clamp(alpha, 0, 1)
	for _, f in fadeBase do
		f.inst.BackgroundTransparency = f.base + (1 - f.base) * a
	end
	keyLabel.TextTransparency += (1 - keyLabel.TextTransparency) * a
end

-- The tutorial's line under the check (Controllers/TutorialController), "" for none.
function Struggle.coach(text: string)
	if coach then
		coach.Text = text
	end
end

-- `crewmates`: another living crewmate is in the run, so the check says they can pull you free.
-- The grab's name is not shown: the camera, the hold and the sound already say what has you.
function Struggle.show(_name: string, _kind: string, crewmates: boolean)
	title.Text = ""
	title.TextTransparency = 0
	keyLabel.Text = keyText()
	helpers.Text = if crewmates then "your crew can pull you free" else ""
	helperPin(nil)
	helpers.TextColor3 = BONE
	rule.Size = UDim2.new(1, 0, 0, 2)
	verdict.Text = ""
	Struggle.clearCheck()
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Theme.Color.signal
	root.Visible = true
	rootScale.Scale = 1.25
	Ui.tween(rootScale, { Scale = 1 }, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
end

function Struggle.hide()
	root.Visible = false
end

-- How far the victim has fought free: 0 held fast, 1 free. `now` drives the key chip's breathing.
function Struggle.set(fraction: number, now: number)
	local f = math.clamp(fraction, 0, 1)
	fill.Size = UDim2.fromScale(f, 1)
	fill.BackgroundColor3 = Theme.Color.signal:Lerp(Theme.Color.go, f)
	keyLabel.TextTransparency = 0.25 * (0.5 + 0.5 * math.sin(now * 9))
	if os.clock() > verdictUntil and verdict.Text ~= "" then
		verdict.Text = ""
		title.TextTransparency = 0
	end
end

-- The grab's clock: the share of it left, 1 at the snatch, 0 at the finish.
function Struggle.clock(left: number)
	rule.Size = UDim2.new(math.clamp(left, 0, 1), 0, 0, 2)
end

-- Shows a check's zone on the bar: `start` and `width` in degrees (0 the left end, 360 the
-- right), with the `great` degrees in its middle drawn as the bright sliver.
function Struggle.zone(start: number, width: number, great: number)
	local px = BAR_W / 360
	zoneFrame.Position = UDim2.fromOffset(start * px, 0)
	zoneFrame.Size = UDim2.new(0, width * px, 1, 0)
	greatFrame.Position = UDim2.fromOffset((start + (width - great) / 2) * px, 0)
	greatFrame.Size = UDim2.new(0, math.max(great * px, 2), 1, 0)
	zoneFrame.Visible = true
	greatFrame.Visible = true
end

-- Puts the marker at `angle` degrees along the bar (0 left, 360 right); nil hides it.
function Struggle.needle(angle: number?)
	needle.Visible = angle ~= nil
	if angle then
		needle.Position = UDim2.fromOffset(math.clamp(angle, 0, 360) / 360 * BAR_W, -5)
	end
end

-- A hit (Good or Great): where the zone was flashes bone-white and fades, and the marker jolts up
-- 4 px at the spot it struck, so a correct press reads at a glance and not only as a word.
function Struggle.hit(great: boolean)
	hitFlash.Position = zoneFrame.Position
	hitFlash.Size = zoneFrame.Size
	hitFlash.BackgroundTransparency = if great then 0 else 0.15
	Ui.tween(hitFlash, { BackgroundTransparency = 1 }, TweenInfo.new(0.45, Enum.EasingStyle.Quad))
	local x = needle.Position.X.Offset
	hitMark.Position = UDim2.fromOffset(x, -9)
	hitMark.Size = UDim2.new(0, 5, 1, 14)
	hitMark.BackgroundTransparency = 0
	Ui.tween(
		hitMark,
		{ Position = UDim2.fromOffset(x, -5), Size = UDim2.new(0, 3, 1, 10), BackgroundTransparency = 1 },
		TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	)
end

function Struggle.clearCheck()
	zoneFrame.Visible = false
	greatFrame.Visible = false
	needle.Visible = false
end

-- A check's verdict flashes where the grip's name was.
function Struggle.result(result: string)
	verdictUntil = os.clock() + 0.9
	-- the whole bar's rim lights: bone-gold for a hit, red for a miss, then settles back
	local hit = result ~= "Miss"
	barRim.Color = if hit then GREAT else Theme.Color.signal
	barRim.Thickness = if result == "Great" then 4 else 3
	barRim.Transparency = 0
	Ui.tween(
		barRim,
		{ Color = INK, Thickness = 1, Transparency = 0.3 },
		TweenInfo.new(0.6, Enum.EasingStyle.Quad)
	)
	title.TextTransparency = 1
	verdict.Text = string.upper(result)
	verdict.TextColor3 = if result == "Great"
		then Theme.Color.go
		elseif result == "Good" then GREAT
		else Theme.Color.signal
	rootScale.Scale = if result == "Miss" then 1.08 else 1.04
	Ui.tween(rootScale, { Scale = 1 }, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out))
end

-- The input device changed: show its key.
function Struggle.refreshKey()
	keyLabel.Text = keyText()
end

-- One press: the key chip punches down and springs back.
function Struggle.punch()
	keyScale.Scale = 0.84
	Ui.tween(keyScale, { Scale = 1 }, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out))
end

-- A crewmate is tearing at it.
function Struggle.helped(helper: Player?)
	local name = if helper then helper.DisplayName else "Someone"
	helpers.Text = `{name} is pulling you free!`
	helpers.TextColor3 = Theme.Color.go
	helperPin(helper)
end

return Struggle

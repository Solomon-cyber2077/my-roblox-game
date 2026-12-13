--!strict
-- The timing bar and input chip used for Hollow grabs and boiler pressure.

local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local SkillCheckView = {}

local WIDTH = 320
local BAR_Y, BAR_W, BAR_H = 44, WIDTH, 16
local KEY_Y = 110
-- On phones, place the check above the touch buttons.
local DESK_Y, PHONE_Y = 0.72, 0.5
local TRACK = Color3.fromRGB(10, 6, 6)
local ZONE = Color3.fromRGB(186, 132, 58) -- amber: a good press
local GREAT = Color3.fromRGB(255, 238, 196) -- its bright middle: a great one
local MARK = Color3.fromRGB(255, 250, 240)
local INK = Color3.fromRGB(40, 4, 6) -- the dark round the type, so it reads on anything
local BONE = Color3.fromRGB(238, 226, 204)
local KEY_FONT = Theme.Font.sign

SkillCheckView.BarY = BAR_Y
SkillCheckView.BarHeight = BAR_H
SkillCheckView.KeyY = KEY_Y
SkillCheckView.Track = TRACK
SkillCheckView.Ink = INK
SkillCheckView.Bone = BONE
SkillCheckView.Great = GREAT

function SkillCheckView.mount(gui: ScreenGui, name: string, press: () -> ())
	local root: Frame = Ui.new("Frame", {
		Name = name,
		Size = UDim2.fromOffset(WIDTH, 186),
		Position = UDim2.fromScale(0.5, DESK_Y),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
		Parent = gui,
	})
	local function place()
		root.Position = UDim2.fromScale(0.5, if gui:GetAttribute("Compact") == true then PHONE_Y else DESK_Y)
	end
	place()
	gui:GetAttributeChangedSignal("Compact"):Connect(place)

	local bar: Frame = Ui.new("Frame", {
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
	local barRim: UIStroke = Ui.stroke(INK, 1, 0.3)
	barRim.Parent = bar
	local zoneFrame: Frame = Ui.new("Frame", {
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
	local greatFrame: Frame = Ui.new("Frame", {
		Name = "Great",
		BackgroundColor3 = GREAT,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		Visible = false,
		ZIndex = 23,
		Parent = bar,
	})
	local needle: Frame = Ui.new("Frame", {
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
	local hitFlash: Frame = Ui.new("Frame", {
		Name = "HitFlash",
		BackgroundColor3 = GREAT,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(0, 1),
		ZIndex = 25,
		Parent = bar,
	})
	Ui.corner(3).Parent = hitFlash
	local hitMark: Frame = Ui.new("Frame", {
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
	-- A check press skips the menu's typewriter sound.
	keycap:SetAttribute("Keyed", true)
	Ui.stroke(ZONE, 2, 0.1).Parent = keycap
	local keyScale: UIScale = Ui.new("UIScale", { Parent = keycap })
	local keyLabel: TextLabel = Ui.text({
		Text = "",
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
			press()
		end
	end)

	local view = {
		root = root,
		keyLabel = keyLabel,
	}

	function view.fade(alpha: number)
		bar.BackgroundTransparency = 0.45 + 0.55 * alpha
		zoneFrame.BackgroundTransparency = 0.1 + 0.9 * alpha
		greatFrame.BackgroundTransparency = alpha
		needle.BackgroundTransparency = alpha
	end

	-- Shows a check's zone on the bar: `start` and `width` in degrees (0 the left end, 360 the
	-- right), with the `great` degrees in its middle drawn as the bright sliver.
	function view.zone(start: number, width: number, great: number)
		local px = BAR_W / 360
		zoneFrame.Position = UDim2.fromOffset(start * px, 0)
		zoneFrame.Size = UDim2.new(0, width * px, 1, 0)
		greatFrame.Position = UDim2.fromOffset((start + (width - great) / 2) * px, 0)
		greatFrame.Size = UDim2.new(0, math.max(great * px, 2), 1, 0)
		zoneFrame.Visible = true
		greatFrame.Visible = great > 0
	end

	-- Puts the marker at `angle` degrees along the bar (0 left, 360 right); nil hides it.
	function view.needle(angle: number?)
		needle.Visible = angle ~= nil
		if angle then
			needle.Position = UDim2.fromOffset(math.clamp(angle, 0, 360) / 360 * BAR_W, -5)
		end
	end

	-- A hit (Good or Great): where the zone was flashes bone-white and fades, and the marker jolts up
	-- 4 px at the spot it struck, so a correct press reads at a glance and not only as a word.
	function view.hit(great: boolean)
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

	function view.clear()
		zoneFrame.Visible = false
		greatFrame.Visible = false
		needle.Visible = false
	end

	function view.rim(result: string)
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
	end

	-- One press: the key chip punches down and springs back.
	function view.punch()
		keyScale.Scale = 0.84
		Ui.tween(
			keyScale,
			{ Scale = 1 },
			TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		)
	end

	return view
end

export type View = typeof(SkillCheckView.mount(nil :: any, "", function() end))

return SkillCheckView

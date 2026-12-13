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
local SkillCheckView = require(script.Parent.SkillCheckView)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Struggle = {}

local view: SkillCheckView.View
local rule: Frame
local verdict: TextLabel
local title: TextLabel
local rootScale: UIScale
local fill: Frame
local helpers: TextLabel
local helperPin: (Player?) -> ()
local coach: TextLabel? = nil
local verdictUntil = 0
local BAR_Y, BAR_H = SkillCheckView.BarY, SkillCheckView.BarHeight
local KEY_Y = SkillCheckView.KeyY
local TRACK = SkillCheckView.Track
local GREAT = SkillCheckView.Great
local INK = SkillCheckView.Ink
local BONE = SkillCheckView.Bone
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
	view = SkillCheckView.mount(gui, "Struggle", press)
	local root = view.root
	rootScale = Ui.new("UIScale", { Parent = root })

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
end

-- The Ember Watcher's pin stage: the check thins away (0 clear, 1 gone). Call after `set` each frame.
function Struggle.fade(alpha: number)
	local a = math.clamp(alpha, 0, 1)
	view.fade(a)
	fill.BackgroundTransparency = a
	view.keyLabel.TextTransparency += (1 - view.keyLabel.TextTransparency) * a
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
	view.keyLabel.Text = keyText()
	helpers.Text = if crewmates then "your crew can pull you free" else ""
	helperPin(nil)
	helpers.TextColor3 = BONE
	rule.Size = UDim2.new(1, 0, 0, 2)
	verdict.Text = ""
	Struggle.clearCheck()
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Theme.Color.signal
	view.root.Visible = true
	rootScale.Scale = 1.25
	Ui.tween(rootScale, { Scale = 1 }, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
end

function Struggle.hide()
	view.root.Visible = false
end

-- How far the victim has fought free: 0 held fast, 1 free. `now` drives the key chip's breathing.
function Struggle.set(fraction: number, now: number)
	local f = math.clamp(fraction, 0, 1)
	fill.Size = UDim2.fromScale(f, 1)
	fill.BackgroundColor3 = Theme.Color.signal:Lerp(Theme.Color.go, f)
	view.keyLabel.TextTransparency = 0.25 * (0.5 + 0.5 * math.sin(now * 9))
	if os.clock() > verdictUntil and verdict.Text ~= "" then
		verdict.Text = ""
		title.TextTransparency = 0
	end
end

-- The grab's clock: the share of it left, 1 at the snatch, 0 at the finish.
function Struggle.clock(left: number)
	rule.Size = UDim2.new(math.clamp(left, 0, 1), 0, 0, 2)
end

function Struggle.zone(start: number, width: number, great: number)
	view.zone(start, width, great)
end

function Struggle.needle(angle: number?)
	view.needle(angle)
end

function Struggle.hit(great: boolean)
	view.hit(great)
end

function Struggle.clearCheck()
	view.clear()
end

-- A check's verdict flashes where the grip's name was.
function Struggle.result(result: string)
	verdictUntil = os.clock() + 0.9
	view.rim(result)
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
	view.keyLabel.Text = keyText()
end

-- One press: the key chip punches down and springs back.
function Struggle.punch()
	view.punch()
end

-- A crewmate is tearing at it.
function Struggle.helped(helper: Player?)
	local name = if helper then helper.DisplayName else "Someone"
	helpers.Text = `{name} is pulling you free!`
	helpers.TextColor3 = Theme.Color.go
	helperPin(helper)
end

return Struggle

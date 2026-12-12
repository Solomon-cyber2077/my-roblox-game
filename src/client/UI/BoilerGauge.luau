--!strict
--[[
	Boiler strain's ring check (server TrainService.StrainBegin): a pressure dial over the lower middle
	of the view. A needle sweeps once round from the top, clockwise; press while it is over the amber
	arc. E, gamepad X, or a tap/click on the dial. The pips under it count hits toward easing it.
	The server picks every check and judges every press; this only draws and sends the press time.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Net = require(script.Parent.Parent.Net)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local BoilerGauge = {}

type Check = { id: number, startsAt: number, sweep: number, zoneStart: number, zoneWidth: number }

local ACTION = "LTO_BoilerPress"
local STEP = "LTO_BoilerGauge"
local SIZE = 190

local gui: ScreenGui? = nil
local dial: TextButton
local needle: Frame
local arc: Frame
local pips: TextLabel
local verdict: TextLabel
local current: Check? = nil
local pressed = false

local function build()
	local screen = Ui.new("ScreenGui", {
		Name = "LTO_BoilerGauge",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 45,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local scale = Instance.new("UIScale")
	scale.Parent = screen
	local camera = Workspace.CurrentCamera
	local function fit()
		local view = camera.ViewportSize
		scale.Scale = math.clamp(math.min(view.X / 1366, view.Y / 768), 0.7, 1)
	end
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	fit()
	dial = Ui.new("TextButton", {
		Name = "Dial",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(SIZE, SIZE),
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.25,
		Parent = screen,
	}) :: TextButton
	Ui.corner(SIZE).Parent = dial
	Ui.stroke(Theme.Color.brass, 5).Parent = dial
	arc = Ui.new("Frame", {
		Name = "Arc",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = dial,
	}) :: Frame
	needle = Ui.new("Frame", {
		Name = "Needle",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = dial,
	}) :: Frame
	local bar = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0, 4, 0.46, 0),
		BackgroundColor3 = Theme.Color.bone,
		BorderSizePixel = 0,
		ZIndex = 3,
		Parent = needle,
	})
	Ui.corner(2).Parent = bar
	local hub = Ui.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Theme.Color.brass,
		ZIndex = 4,
		Parent = dial,
	})
	Ui.corner(8).Parent = hub
	verdict = Ui.text({
		Name = "Verdict",
		Font = Theme.Font.alert,
		TextSize = 20,
		Color = Theme.Color.alarm,
		XAlign = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.62),
		Size = UDim2.fromOffset(SIZE, 24),
	})
	verdict.ZIndex = 5
	verdict.Parent = dial
	pips = Ui.text({
		Name = "Pips",
		Font = Theme.Font.display,
		TextSize = 22,
		Color = Theme.Color.bone,
		XAlign = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 1, 8),
		Size = UDim2.fromOffset(SIZE + 80, 26),
	})
	pips.Parent = dial
	gui = screen
end

local function drawArc(check: Check)
	for _, child in arc:GetChildren() do
		child:Destroy()
	end
	local radius = SIZE / 2 - 12
	local step = 4
	local a = check.zoneStart
	while a <= check.zoneStart + check.zoneWidth do
		local r = math.rad(a)
		local dot = Ui.new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, math.sin(r) * radius, 0.5, -math.cos(r) * radius),
			Size = UDim2.fromOffset(12, 12),
			BackgroundColor3 = Theme.Color.alarm,
			BorderSizePixel = 0,
			ZIndex = 2,
			Parent = arc,
		})
		Ui.corner(6).Parent = dot
		a += step
	end
end

local function press(): Enum.ContextActionResult
	local check = current
	if check == nil or pressed then
		return Enum.ContextActionResult.Pass
	end
	pressed = true
	Net.Fire("BoilerPress", check.id, Workspace:GetServerTimeNow())
	return Enum.ContextActionResult.Sink
end

local function count(done: number, need: number)
	pips.Text = `BLEED PRESSURE  {string.rep("●", done)}{string.rep("○", math.max(need - done, 0))}`
end

local function stop()
	current = nil
	ContextActionService:UnbindAction(ACTION)
	RunService:UnbindFromRenderStep(STEP)
	if gui then
		gui.Enabled = false
	end
end

function BoilerGauge.show(data: { check: Check, done: number, need: number })
	if gui == nil then
		build()
		dial.Activated:Connect(press)
	end
	local check = data.check
	current, pressed = check, false
	drawArc(check)
	count(data.done, data.need)
	verdict.Text = ""
	(gui :: ScreenGui).Enabled = true
	ContextActionService:BindActionAtPriority(ACTION, function(_, state)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		return press()
	end, false, Enum.ContextActionPriority.High.Value + 50, Enum.KeyCode.E, Enum.KeyCode.ButtonX)
	RunService:UnbindFromRenderStep(STEP)
	RunService:BindToRenderStep(STEP, Enum.RenderPriority.Last.Value, function()
		local c = current
		if c == nil then
			return
		end
		local t = Workspace:GetServerTimeNow() - c.startsAt
		needle.Visible = t >= 0
		needle.Rotation = math.clamp(t / c.sweep, 0, 1) * 360
	end)
end

function BoilerGauge.result(data: { result: string, done: number, need: number })
	if gui == nil then
		return
	end
	count(data.done, data.need)
	local r = data.result
	if r == "Eased" then
		verdict.Text = "EASED"
		verdict.TextColor3 = Theme.Color.bone
		current = nil
		task.delay(0.9, stop)
	elseif r == "Over" or r == "Left" then
		stop()
	else
		verdict.Text = if r == "Good" then "GOOD" else "MISS"
		verdict.TextColor3 = if r == "Good" then Theme.Color.bone else Theme.Color.alarm
		current = nil
	end
end

return BoilerGauge

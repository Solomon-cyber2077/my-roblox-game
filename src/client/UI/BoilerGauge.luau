--!strict
-- Boiler pressure uses the same timing bar and input chip as the Hollow check.

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local SkillCheck = require(ReplicatedStorage.Shared.Logic.SkillCheck)
local Net = require(script.Parent.Parent.Net)
local SkillCheckView = require(script.Parent.SkillCheckView)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local BoilerGauge = {}

type Check = SkillCheck.Check

local ACTION = "LTO_BoilerPress"
local STEP = "LTO_BoilerGauge"

local view: SkillCheckView.View
local progress: TextLabel
local verdict: TextLabel
local current: Check? = nil
local drawnAt: number? = nil
local pressed = false

local function press(): Enum.ContextActionResult
	local check, shownAt = current, drawnAt
	if check == nil or shownAt == nil or pressed then
		return Enum.ContextActionResult.Pass
	end
	pressed = true
	view.punch()
	Net.Fire("BoilerPress", check.id, shownAt)
	return Enum.ContextActionResult.Sink
end

local function count(done: number, need: number)
	progress.Text = `BLEED PRESSURE  {string.rep("●", done)}{string.rep("○", math.max(need - done, 0))}`
end

local function stop()
	current, drawnAt = nil, nil
	ContextActionService:UnbindAction(ACTION)
	RunService:UnbindFromRenderStep(STEP)
	view.root.Visible = false
	view.clear()
end

function BoilerGauge.mount(gui: ScreenGui)
	view = SkillCheckView.mount(gui, "BoilerCheck", press)
	progress = Ui.text({
		Text = "",
		Font = Theme.Font.type,
		TextSize = 26,
		Color = SkillCheckView.Bone,
		XAlign = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 80, 0, 34),
		Position = UDim2.fromOffset(-40, 0),
	})
	progress.TextStrokeColor3 = SkillCheckView.Ink
	progress.TextStrokeTransparency = 0.25
	progress.ZIndex = 21
	progress.Parent = view.root
	verdict = Ui.text({
		Text = "",
		Font = Theme.Font.sign,
		TextSize = 22,
		Color = SkillCheckView.Bone,
		XAlign = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 149),
		Size = UDim2.new(1, 0, 0, 24),
	})
	verdict.TextStrokeColor3 = SkillCheckView.Ink
	verdict.TextStrokeTransparency = 0.25
	verdict.ZIndex = 21
	verdict.Parent = view.root

	local function refreshKey()
		local input = UserInputService.PreferredInput
		view.keyLabel.Text = if input == Enum.PreferredInput.Gamepad
			then "X"
			elseif input == Enum.PreferredInput.Touch then "TAP"
			else "E"
	end
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshKey)
	refreshKey()
end

function BoilerGauge.show(data: { check: Check, done: number, need: number })
	local check = data.check
	current, drawnAt, pressed = check, nil, false
	count(data.done, data.need)
	view.needle(nil)
	view.zone(check.zoneStart, check.zoneWidth, 0)
	if view.root.Visible then
		return
	end
	verdict.Text = ""
	view.root.Visible = true
	ContextActionService:BindActionAtPriority(ACTION, function(_, state)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		return press()
	end, false, Enum.ContextActionPriority.High.Value + 50, Enum.KeyCode.E, Enum.KeyCode.ButtonX)
	RunService:BindToRenderStep(STEP, Enum.RenderPriority.Last.Value, function()
		local active = current
		if active then
			local now = Workspace:GetServerTimeNow()
			local angle = SkillCheck.angleAt(active, now)
			local sweeping = angle >= 0 and angle <= 360
			drawnAt = if sweeping then now else nil
			view.needle(if sweeping then angle else nil)
		end
	end)
end

local verdictId = 0

function BoilerGauge.result(data: { result: string, done: number, need: number })
	if not view.root.Visible then
		return
	end
	local result = data.result
	if result == "Over" or result == "Left" then
		stop()
		return
	end

	local hit = result == "Good" or result == "Eased"
	if hit then
		view.hit(false)
	end
	view.clear()
	current, drawnAt = nil, nil
	count(data.done, data.need)
	view.rim(if hit then "Good" else "Miss")
	verdict.Text = string.upper(result)
	verdict.TextColor3 = if hit then SkillCheckView.Great else Theme.Color.signal
	verdictId += 1
	local id = verdictId
	task.delay(0.9, function()
		if verdictId ~= id then
			return
		end
		verdict.Text = ""
		if result == "Eased" and current == nil then
			stop()
		end
	end)
end

return BoilerGauge

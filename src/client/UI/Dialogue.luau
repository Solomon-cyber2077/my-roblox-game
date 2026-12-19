--!strict

local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")

local Net = require(script.Parent.Parent.Net)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Dialogue = {}

local SECONDS = 2.5
local MABEL_COMPLETION_SECONDS = 10
local REPLY_ACTION = "LTO_WalkUpReply"

function Dialogue.mount(gui: ScreenGui)
	local line = Ui.text({
		Name = "ResidentCaption",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -125),
		Size = UDim2.new(0.75, 0, 0, 24),
		Font = Theme.Font.alert,
		TextSize = 19,
		Color = Theme.Color.brassLight,
		XAlign = Enum.TextXAlignment.Center,
		Wrapped = true,
	})
	line.Visible = false
	line.TextStrokeColor3 = Theme.Color.black
	line.TextStrokeTransparency = 0.22
	line.AutomaticSize = Enum.AutomaticSize.Y
	line.ZIndex = 12
	Ui.new("UISizeConstraint", { MaxSize = Vector2.new(620, math.huge) }).Parent = line
	line.Parent = gui

	local reply = Ui.new("TextButton", {
		Name = "ResidentReply",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -81),
		Size = UDim2.fromOffset(110, 44),
		BackgroundTransparency = 1,
		FontFace = Theme.Font.alert,
		TextSize = 18,
		TextColor3 = Theme.Color.brassLight,
		TextStrokeColor3 = Theme.Color.black,
		TextStrokeTransparency = 0.22,
		Visible = false,
		ZIndex = 12,
		Parent = gui,
	})

	local generation = 0
	local function clear()
		line.Visible = false
		reply.Visible = false
		ContextActionService:UnbindAction(REPLY_ACTION)
	end
	local function answer()
		if reply.Visible then
			clear()
			Net.Fire("WalkUpReply")
		end
	end
	reply.Activated:Connect(answer)

	local function show(text: string, canReply: boolean, duration: number?)
		generation += 1
		local current = generation
		clear()
		line.Text = text
		line.Visible = true
		if canReply then
			local device = UserInputService.PreferredInput
			reply.Text = if device == Enum.PreferredInput.Gamepad
				then "Reply [Y]"
				elseif device == Enum.PreferredInput.Touch then "Reply"
				else "Reply [R]"
			reply.Visible = true
			ContextActionService:BindActionAtPriority(REPLY_ACTION, function(_, state)
				if state == Enum.UserInputState.Begin then
					answer()
					return Enum.ContextActionResult.Sink
				end
				return Enum.ContextActionResult.Pass
			end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.R, Enum.KeyCode.ButtonY)
		end
		task.delay(duration or SECONDS, function()
			if generation == current then
				clear()
			end
		end)
	end

	Net.On("Dialogue", function(payload: { text: string, mabelCompletion: boolean? })
		show(payload.text, false, if payload.mabelCompletion then MABEL_COMPLETION_SECONDS else nil)
	end)
	Net.On("WalkUp", function(payload: { text: string })
		show(payload.text, true)
	end)
end

return Dialogue

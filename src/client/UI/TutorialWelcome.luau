--!strict
--[[
	The tutorial notice: one line near the top of the screen while the tutorial ride waits at the
	platform (Tuning.Run.Intro.HoldSeconds). No button: it goes when the train leaves.
]]

local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local TutorialWelcome = {}

local MAX_WIDTH = 420
local TOP = 64 -- below the Roblox top bar

function TutorialWelcome.mount(gui: ScreenGui)
	local card = Ui.new("Frame", {
		Name = "TutorialWelcome",
		Visible = false,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP),
		Size = UDim2.fromScale(0.9, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Parent = gui,
	})
	Ui.new("UISizeConstraint", { MaxSize = Vector2.new(MAX_WIDTH, math.huge), Parent = card })
	Ui.corner(6).Parent = card
	Ui.padding(8, 12).Parent = card
	local body = Ui.text({
		Text = "This is the tutorial, a single stop with the Company, and the train leaves in a moment.",
		Font = Theme.Font.bodyBold,
		TextSize = 16,
		Color = Theme.Color.white,
		XAlign = Enum.TextXAlignment.Center,
		Wrapped = true,
		Size = UDim2.fromScale(1, 0),
	})
	body.AutomaticSize = Enum.AutomaticSize.Y
	body.Parent = card

	Registry.StateController.Observe("private", { "tutorial", "welcome" }, function(welcome: any)
		card.Visible = welcome == true
	end)
end

return TutorialWelcome

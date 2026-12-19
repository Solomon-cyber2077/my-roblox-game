--!strict
--[[
	The tutorial notice: one line near the top of the screen as the tutorial ride pulls out
	(Tuning.Run.Intro.NoticeSeconds). No button. Once it is on screen the server hears so (TutorialNotice),
	which is when the tutorial funnel counts it shown.
]]

local Net = require(script.Parent.Parent.Net)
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
		Text = "This is the tutorial, a single stop with the Company.",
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
		local shown = welcome == true
		if shown and not card.Visible then
			-- after the frame it is drawn in, so the receipt means it reached the screen
			task.defer(function()
				if card.Visible and card.AbsoluteSize.Y > 0 then
					Net.Fire("TutorialNotice")
				end
			end)
		end
		card.Visible = shown
	end)
end

return TutorialWelcome

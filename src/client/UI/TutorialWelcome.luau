--!strict
--[[
	The tutorial notice: one line near the top of the screen as the tutorial ride pulls out. It waits for
	the loading cover to lift, then stays Tuning.Run.Intro.NoticeSeconds. No button. Once it is on screen
	the server hears so (TutorialNotice), which is when the tutorial funnel counts it shown.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)
local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local TutorialWelcome = {}

local MAX_WIDTH = 420
local TOP = 64 -- below the Roblox top bar
local NOTICE_SECONDS = Tuning.Run.Intro.NoticeSeconds or 6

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

	-- shown once the loading cover is off, for NoticeSeconds from then (a slow phone still gets them all)
	local shownAt: number? = nil
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	task.spawn(function()
		while card.Parent do
			local wanted = Registry.StateController.GetPrivate({ "tutorial", "welcome" }) == true
			if not wanted then
				shownAt = nil
				card.Visible = false
			elseif shownAt == nil then
				if
					player:GetAttribute("ClientPlayable") == true
					and playerGui:FindFirstChild("LoadingScreen") == nil
				then
					shownAt = os.clock()
					card.Visible = true
					-- after the frame it is drawn in, so the receipt means it reached the screen
					task.defer(function()
						if card.Visible and card.AbsoluteSize.Y > 0 then
							Net.Fire("TutorialNotice")
						end
					end)
				end
			elseif os.clock() - shownAt >= NOTICE_SECONDS then
				card.Visible = false
			end
			task.wait(0.1)
		end
	end)
end

return TutorialWelcome

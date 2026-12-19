--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local TouchButtons = require(script.Parent.TouchButtons)
local TouchCluster = require(ReplicatedStorage.Shared.Logic.TouchCluster)
local Ui = require(script.Parent.Ui)

local TutorialWelcome = {}

local WIDTH, HEIGHT = 470, 176
local COMPACT = { maxWidth = 400, minWidth = 280, height = 172, pad = 12, margin = 8 }

function TutorialWelcome.mount(gui: ScreenGui)
	local answered = false
	-- a plain dark plate, the same as the tutorial prompts: no card art to read past
	local card = Ui.new("Frame", {
		Name = "TutorialWelcome",
		Visible = false,
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Parent = gui,
	})
	Ui.corner(6).Parent = card
	local body = Ui.text({
		Text = "Every new Hand rides a single stop with the Company before joining a full line. "
			.. "The train will wait at the platform until you are ready.",
		Color = Theme.Color.white,
		Wrapped = true,
		YAlign = Enum.TextYAlignment.Top,
	})
	body.Parent = card

	local rideAlong = Ui.button("RIDE ALONG", "Primary", function()
		if not card.Visible or answered then
			return
		end
		answered = true
		card.Visible = false
		Net.Fire("TutorialChoice", true)
	end, { Name = "RideAlongButton" })
	rideAlong.Parent = card

	local uiScale = gui:FindFirstChildOfClass("UIScale")
	local function layout()
		local origin, area = gui.AbsolutePosition, gui.AbsoluteSize
		local s = if uiScale and uiScale.Scale > 0 then uiScale.Scale else 1
		local touch = UserInputService.TouchEnabled
		local compact = touch and (gui:GetAttribute("Compact") == true or area.X < WIDTH)
		local width, height = WIDTH, HEIGHT
		local left, bottom = (area.X / s - width) / 2, area.Y / s - 170
		local pad, buttonHeight, bodySize, buttonTextSize = 16, 56, 19, 18
		if compact then
			-- As on the cash-out card, use screen units to preserve thumb-sized targets under UIScale.
			local c = COMPACT
			local cluster = TouchButtons.layout()
			local available = cluster.action.x - origin.X - c.margin - TouchCluster.Gap
			local screenWidth = math.min(c.maxWidth, area.X - 2 * c.margin)
			local screenLeft, screenBottom = c.margin, area.Y - c.margin
			if available >= c.minWidth then
				screenWidth = math.min(screenWidth, available)
			else
				-- A narrow viewport cannot fit the card beside the touch controls.
				screenLeft = (area.X - screenWidth) / 2
				screenBottom = math.max(c.height + c.margin, cluster.run.y - origin.Y - c.margin)
			end
			width, height = screenWidth / s, c.height / s
			left, bottom = screenLeft / s, screenBottom / s
			pad, buttonHeight, bodySize, buttonTextSize = c.pad / s, TouchCluster.Size / s, 16 / s, 17 / s
		elseif touch then
			local right = TouchButtons.layout().action.x - TouchCluster.Gap - origin.X
			left = math.max(0, math.min(left, right / s - width))
		end

		card.AnchorPoint = Vector2.new(0, 1)
		card.Position = UDim2.fromOffset(left, bottom)
		card.Size = UDim2.fromOffset(width, height)
		local buttonY = height - pad - buttonHeight
		body.Position = UDim2.fromOffset(pad, pad)
		body.Size = UDim2.fromOffset(width - 2 * pad, buttonY - 2 * pad)
		body.TextSize = bodySize
		rideAlong.Position = UDim2.fromOffset(pad, buttonY)
		rideAlong.Size = UDim2.fromOffset(width - 2 * pad, buttonHeight)
		rideAlong.TextSize = buttonTextSize
	end

	local function relayout()
		if card.Visible then
			layout()
		end
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(relayout)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(relayout)
	gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(relayout)
	if uiScale then
		uiScale:GetPropertyChangedSignal("Scale"):Connect(relayout)
	end

	Registry.StateController.Observe("private", { "tutorial", "welcome" }, function(welcome: any)
		if welcome ~= true then
			answered = false
		end
		card.Visible = welcome == true and not answered
		relayout()
	end)
end

return TutorialWelcome

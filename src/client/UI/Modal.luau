--!strict
--[[
	Centered modal window with a dimmed backdrop. One modal is open at a time;
	opening another closes the current one. Gamepad B, the backdrop or CLOSE
	closes it (Escape is reserved for the Roblox menu).

	It looks like a piece of the train's fittings: a soot-iron plate with a brass
	plate riveted at each corner, an iron header ruled off in brass, the company's
	name in small caps over the window's title.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")

local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

export type Modal = {
	frame: ImageLabel,
	body: Frame,
	header: Frame,
	title: TextLabel,
	open: (self: Modal) -> (),
	close: (self: Modal) -> (),
	isOpen: (self: Modal) -> boolean,
	onOpen: (() -> ())?,
	onClose: (() -> ())?,
	focus: GuiObject?, -- what gamepad selection lands on when it opens (CLOSE by default)
}

local Modal = {}

local current: Modal? = nil
local backdrop: Frame? = nil

-- the card handled as a window opens or closes (Config/Audio ModalOpen, ModalClose)
local function rustle(cue: string)
	if Registry.AudioController then
		Registry.AudioController.Play(cue)
	end
end

local function bindClose()
	ContextActionService:BindActionAtPriority("LTO_CloseModal", function(_, inputState)
		if inputState == Enum.UserInputState.Begin and current then
			current:close()
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, 3000, Enum.KeyCode.ButtonB)
end

function Modal.new(gui: ScreenGui, titleText: string, size: Vector2): Modal
	if backdrop == nil then
		backdrop = Ui.new("TextButton", {
			Name = "Backdrop",
			-- well past every edge: the HUD's UIScale (about 0.7 on a phone) shrinks a screen-sized frame toward
			-- the top left, which left the dim over only part of the screen (owner, 12-01)
			Size = UDim2.fromScale(4, 4),
			Position = UDim2.fromScale(-1, -1),
			BackgroundColor3 = Color3.new(0.05, 0.015, 0.015), -- the carriage after dark, moon-red at the edges
			BackgroundTransparency = 0.25,
			Text = "",
			AutoButtonColor = false,
			Modal = true, -- the cursor shows over any open window, first person included
			Visible = false,
			ZIndex = 30,
			Parent = gui,
		});
		(backdrop :: any).Activated:Connect(function()
			if current then
				current:close()
			end
			-- never left dimming the screen with no window on it
			if current == nil and backdrop then
				backdrop.Visible = false
			end
		end)
	end

	local frame = Ui.panel({
		Name = titleText,
		Size = UDim2.fromOffset(size.X, size.Y),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 0.04,
		SliceScale = Theme.Slice.panelLarge,
		Visible = false,
		ZIndex = 31,
		Parent = gui,
	})
	-- modals (talking to a resident, the shop, settings) are drawn smaller on a phone; 0.88 keeps card
	-- text readable on a phone held sideways (owner 11-29: bigger card text). The phone size is folded into
	-- the fit below: a frame takes only one UIScale, so a second one for the phone overrode the fit and a
	-- tall modal ran past the top and bottom of a short screen
	-- 0.88 was still too large on a phone and a tall card ran under the top bar and the notch (owner's phone
	-- run, 12-05: "still a bit large, and also their position makes it hard to see the whole thing")
	local PHONE_SCALE = 0.74
	-- room kept clear on a phone: the top bar's buttons above, the notch and rounded corners at the sides
	local PHONE_MARGIN = Vector2.new(140, 64)
	local header = Ui.new("Frame", {
		Name = "Header",
		Size = UDim2.new(1, -16, 0, 46),
		Position = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Theme.Color.leather, -- an oxblood leather title board inside the rim
		BorderSizePixel = 0,
		ZIndex = 32,
		Parent = frame,
	})
	Ui.new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 130, 124)),
		Parent = header,
	})
	Ui.new("Frame", {
		Name = "Rule",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = Theme.Color.brass,
		BorderSizePixel = 0,
		ZIndex = 33,
		Parent = header,
	})
	local caption = Ui.text({
		Text = "LAST TRAIN OUT",
		Font = Theme.Font.displayMedium,
		TextSize = 12,
		Color = Theme.Color.brass,
		Position = UDim2.fromOffset(20, 3),
		Size = UDim2.new(1, -140, 0, 14),
	})
	caption.ZIndex = 33
	caption.Parent = header
	local title = Ui.text({
		Text = string.upper(titleText),
		Font = Theme.Font.display,
		TextSize = 25,
		Color = Theme.Color.white,
		Position = UDim2.fromOffset(20, 14),
		Size = UDim2.new(1, -140, 0, 30),
	})
	title.ZIndex = 33
	title.Parent = header
	-- a brass rivet at each corner of the title board
	for _, corner in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
		Ui.new("ImageLabel", {
			Name = "Rivet",
			AnchorPoint = corner,
			Position = UDim2.new(
				corner.X,
				if corner.X > 0 then -5 else 5,
				corner.Y,
				if corner.Y > 0 then -5 else 5
			),
			Size = UDim2.fromOffset(9, 9),
			BackgroundTransparency = 1,
			Image = Theme.Image.rivet,
			ZIndex = 35,
			Parent = header,
		})
	end
	local body = Ui.new("Frame", {
		Name = "Body",
		Size = UDim2.new(1, -32, 1, -76),
		Position = UDim2.fromOffset(16, 64),
		BackgroundTransparency = 1,
		ZIndex = 32,
		Parent = frame,
	})
	local scale = Ui.new("UIScale", { Parent = frame })
	-- the phone size, never larger than the screen: on a phone the window shrinks to fit the safe area
	local function fitScale(): number
		local phone = gui:GetAttribute("Compact") == true
		local fit = if phone then PHONE_SCALE else 1
		local screen = frame.Parent :: GuiBase2d?
		local screenScale = screen and screen:FindFirstChildOfClass("UIScale")
		if screen and screenScale and screenScale.Scale > 0 then
			local room = (screen.AbsoluteSize - (if phone then PHONE_MARGIN else Vector2.new(16, 16)))
				/ screenScale.Scale
			fit = math.min(fit, room.X / frame.Size.X.Offset, room.Y / frame.Size.Y.Offset)
		end
		return fit
	end
	local opening: Tween?
	local function refit()
		if frame.Visible then
			if opening then
				opening:Cancel()
				opening = nil
			end
			scale.Scale = fitScale()
		end
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(refit)
	frame:GetPropertyChangedSignal("Size"):Connect(refit)

	local modal: Modal
	local closeButton = Ui.button("CLOSE", "Secondary", function()
		modal:close()
	end, {
		Size = UDim2.fromOffset(104, 34),
		Position = UDim2.new(1, -20, 0.5, -1),
		AnchorPoint = Vector2.new(1, 0.5),
		TextSize = 16,
	})
	closeButton.ZIndex = 34
	closeButton.Parent = header

	modal = {
		frame = frame,
		body = body,
		header = header,
		title = title,
		onOpen = nil,
		onClose = nil,
		focus = nil,
		open = function(self: Modal)
			if current and current ~= self then
				current:close()
			end
			current = self
			if backdrop then
				backdrop.Visible = true
			end
			if not frame.Visible then
				rustle("ModalOpen")
			end
			frame.Visible = true
			local fit = fitScale()
			scale.Scale = 0.94 * fit
			opening = Ui.tween(
				scale,
				{ Scale = fit },
				TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			)
			bindClose()
			if self.onOpen then
				self.onOpen()
			end
			GuiService.SelectedObject = self.focus or closeButton
		end,
		close = function(self: Modal)
			if not frame.Visible then
				-- hidden some other way: still let go of the backdrop and the close binding
				if current == self then
					current = nil
					if backdrop then
						backdrop.Visible = false
					end
					ContextActionService:UnbindAction("LTO_CloseModal")
				end
				return
			end
			frame.Visible = false
			rustle("ModalClose")
			if current == self then
				current = nil
				if backdrop then
					backdrop.Visible = false
				end
				ContextActionService:UnbindAction("LTO_CloseModal")
			end
			if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(frame) then
				GuiService.SelectedObject = nil
			end
			if self.onClose then
				self.onClose()
			end
		end,
		isOpen = function(_self: Modal)
			return frame.Visible
		end,
	}
	return modal
end

-- True while any modal window is open (other HUD pieces yield to it).
function Modal.anyOpen(): boolean
	return current ~= nil
end

function Modal.closeAll()
	if current then
		current:close()
	end
end

return Modal

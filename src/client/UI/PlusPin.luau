--!strict

local PlusPin = {}

function PlusPin.icon(parent: GuiObject, size: number): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = "PlusPin"
	image.Image = "rbxassetid://86830528588918"
	image.Size = UDim2.fromOffset(size, size)
	image.AnchorPoint = Vector2.new(0, 0.5)
	image.BackgroundTransparency = 1
	image.ZIndex = parent.ZIndex + 1
	image.Visible = false
	image.Parent = parent
	return image
end

function PlusPin.subject(image: ImageLabel): (Player?) -> ()
	local connection: RBXScriptConnection?
	local subject: Player?
	image.Destroying:Connect(function()
		if connection then
			connection:Disconnect()
		end
	end)
	return function(player: Player?)
		if subject == player then
			return
		end
		if connection then
			connection:Disconnect()
			connection = nil
		end
		subject = player
		local function refresh()
			image.Visible = player ~= nil and player.HasRobloxSubscription
		end
		if player then
			connection = player:GetPropertyChangedSignal("HasRobloxSubscription"):Connect(refresh)
		end
		refresh()
	end
end

function PlusPin.beside(label: TextLabel | TextButton, size: number): (Player?) -> ()
	local pin = PlusPin.icon(label, size)
	pin.AnchorPoint = Vector2.new(1, 0.5)
	local padding = Instance.new("UIPadding")
	padding.Parent = label
	local gap = 4
	local function align()
		local width = label.AbsoluteSize.X
		local inset = size + gap
		padding.PaddingLeft = UDim.new(0, if pin.Visible then inset else 0)
		local textStart = 0
		if label.TextXAlignment == Enum.TextXAlignment.Center and width > 0 then
			textStart = math.max(0, (1 - label.TextBounds.X / width) / 2)
		end
		pin.Position = UDim2.new(textStart, (if textStart > 0 then inset / 2 else inset) - gap, 0.5, 0)
	end
	label:GetPropertyChangedSignal("TextBounds"):Connect(align)
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(align)
	pin:GetPropertyChangedSignal("Visible"):Connect(align)
	align()
	return PlusPin.subject(pin)
end

return PlusPin

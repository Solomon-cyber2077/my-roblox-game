--!strict

local Players = game:GetService("Players")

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

local overhead: { [Humanoid]: string } = setmetatable({}, { __mode = "k" }) :: any

function PlusPin.overhead(player: Player, humanoid: Humanoid, hidden: boolean)
	local character = humanoid.Parent
	local head = character and character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local tag = head:FindFirstChild("PlusName")
	if player == Players.LocalPlayer or not player.HasRobloxSubscription then
		if tag then
			tag:Destroy()
			humanoid.DisplayName = overhead[humanoid] or player.DisplayName
			overhead[humanoid] = nil
		end
		return
	end
	if not tag then
		local name = humanoid.DisplayName
		overhead[humanoid] = name
		humanoid.DisplayName = " "
		local billboard = Instance.new("BillboardGui")
		billboard.Name = "PlusName"
		billboard.Size = UDim2.fromOffset(230, 26)
		billboard.StudsOffset = Vector3.new(0, 2, 0)
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.BuilderSans
		label.Text = if name ~= "" then name else player.DisplayName
		label.TextSize = 16
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeTransparency = 0.55
		label.Parent = billboard
		PlusPin.beside(label, 16)(player)
		billboard.Parent = head
		tag = billboard
	end
	if tag and tag:IsA("BillboardGui") then
		local localCharacter = Players.LocalPlayer.Character
		local viewer = localCharacter and localCharacter:FindFirstChildOfClass("Humanoid")
		tag.MaxDistance = if viewer then viewer.NameDisplayDistance else 100
		tag.Enabled = not hidden and tag.MaxDistance > 0
	end
end

return PlusPin

--!strict
--[[
	A voter's rubber stamp: a round ink mark holding their headshot (fetched once and cached)
	or, until it arrives, their initials. The local player's stamp is larger and ringed.
	Stamp.land slams one down (scale 1.8 -> 1 in about 0.12 s) at its own seeded angle.
	Host-agnostic: the ballot uses it today, the station board and summary can too.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TicketModel = require(ReplicatedStorage.Shared.Logic.TicketModel)

local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Stamp = {}

local INK = Color3.fromRGB(38, 58, 120)
local SIZE = 34
local MINE_SIZE = 42
local LAND_SECONDS = 0.12
local LAND_FROM = 1.8
local MAX_TILT = 14 -- degrees either way

local headshots: { [number]: string } = {}
local pending: { [number]: { ImageLabel } } = {}

-- Fills `image` with the user's headshot, from the cache or once it has been fetched.
local function headshot(userId: number, image: ImageLabel)
	local cached = headshots[userId]
	if cached then
		image.Image = cached
		return
	end
	local waiting = pending[userId]
	if waiting then
		table.insert(waiting, image)
		return
	end
	pending[userId] = { image }
	task.spawn(function()
		local ok, content = pcall(function()
			return Players:GetUserThumbnailAsync(
				userId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size48x48
			)
		end)
		local list: { ImageLabel } = pending[userId] or {}
		pending[userId] = nil
		if ok and type(content) == "string" then
			headshots[userId] = content
			for _, waiter in list do
				if waiter.Parent then
					waiter.Image = content
				end
			end
		end
	end)
end

-- `name`: the voter's display name; `fallback`: their user name (TicketModel.initials).
export type Props = {
	key: string,
	name: string?,
	fallback: string?,
	mine: boolean?,
	Position: UDim2?,
	ZIndex: number?,
}

function Stamp.new(props: Props): Frame
	local size = if props.mine then MINE_SIZE else SIZE
	local z = props.ZIndex or 6
	local mark = Ui.new("Frame", {
		Name = `Stamp_{props.key}`,
		Size = UDim2.fromOffset(size, size),
		Position = props.Position or UDim2.new(),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = (TicketModel.hash(props.key) * 2 - 1) * MAX_TILT,
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	Ui.corner(size // 2).Parent = mark
	Ui.stroke(INK, 2, 0.15).Parent = mark
	local letters = Ui.text({
		Name = "Initials",
		Text = TicketModel.initials(props.name, props.fallback),
		Font = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold),
		TextSize = if props.mine then 16 else 13,
		Color = INK,
		Size = UDim2.fromScale(1, 1),
		XAlign = Enum.TextXAlignment.Center,
	})
	letters.ZIndex = z + 1
	letters.Parent = mark
	local photo = Ui.new("ImageLabel", {
		Name = "Headshot",
		Size = UDim2.new(1, -6, 1, -6),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		ImageColor3 = Color3.fromRGB(150, 165, 215), -- inked over, like the rest of the stamp
		ImageTransparency = 0.15,
		ZIndex = z + 2,
		Parent = mark,
	})
	Ui.corner(size // 2).Parent = photo
	photo:GetPropertyChangedSignal("Image"):Connect(function()
		letters.Visible = photo.Image == ""
	end)
	local userId = tonumber(props.key)
	if userId and userId > 0 then
		headshot(userId, photo)
		local pin = PlusPin.icon(photo, 13)
		pin.Position = UDim2.new(1, -6, 1, -4)
		PlusPin.subject(pin)(Players:GetPlayerByUserId(userId))
	end
	if props.mine then
		local ring = Ui.new("Frame", {
			Name = "Ring",
			Size = UDim2.new(1, 8, 1, 8),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			ZIndex = z,
			Parent = mark,
		})
		Ui.corner((size + 8) // 2).Parent = ring
		Ui.stroke(Theme.Color.brass, 2, 0).Parent = ring
	end
	Ui.new("UIScale", { Name = "Land", Parent = mark })
	return mark
end

export type WordProps = {
	key: string,
	text: string,
	color: Color3?,
	size: number?,
	Position: UDim2?,
	ZIndex: number?,
}

-- A rubber-stamped word in a ruled box ("CLOSE CALL", "LONG LINE"), at its own seeded angle.
function Stamp.word(props: WordProps): Frame
	local color = props.color or INK
	local size = props.size or 13
	local z = props.ZIndex or 6
	local mark = Ui.new("Frame", {
		Name = `Word_{props.key}`,
		Size = UDim2.fromOffset(0, size + 10),
		AutomaticSize = Enum.AutomaticSize.X,
		Position = props.Position or UDim2.new(),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = (TicketModel.hash(props.key) * 2 - 1) * MAX_TILT,
		BackgroundColor3 = color,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		ZIndex = z,
	})
	Ui.stroke(color, 2, 0.1).Parent = mark
	Ui.padding(0, 8, 0, 8).Parent = mark
	local letters = Ui.text({
		Name = "Word",
		Text = props.text,
		Font = Theme.Font.type, -- typewriter face, as a rubber stamp prints (owner's title font pick, 11-09)
		TextSize = size,
		Color = color,
		Size = UDim2.fromScale(0, 1),
		AutoX = true,
		XAlign = Enum.TextXAlignment.Center,
	})
	letters.ZIndex = z + 1
	letters.Parent = mark
	Ui.new("UIScale", { Name = "Land", Parent = mark })
	return mark
end

-- Slams the stamp down: big and faint to its size and full ink.
function Stamp.land(mark: Frame)
	local scale = mark:FindFirstChild("Land") :: UIScale?
	if scale == nil then
		return
	end
	scale.Scale = LAND_FROM
	mark.BackgroundTransparency = 1
	local info = TweenInfo.new(LAND_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	Ui.tween(scale, { Scale = 1 }, info)
	Ui.tween(mark, { BackgroundTransparency = 0.82 }, info)
end

return Stamp

--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Titles = require(ReplicatedStorage.Shared.Config.Titles)
local Ui = require(script.Parent.Ui)

local family = Font.fromEnum(Enum.Font.BuilderSans).Family
local nameFont = Font.new(family, Enum.FontWeight.Medium)
local titleFont = Font.new(family, Enum.FontWeight.Bold)
local outline = Color3.fromHex("27231F")

local TitleNameplate = {
	Width = 200,
	Height = 36,
}

function TitleNameplate.mount(parent: Instance, zIndex: number): (TextLabel, (Player, Titles.Title?) -> ())
	local function line(name: string, y: number, height: number, size: number, font: Font): TextLabel
		return Ui.new("TextLabel", {
			Name = name,
			BackgroundTransparency = 1,
			AutoLocalize = false,
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, height),
			FontFace = font,
			Text = "",
			TextSize = size,
			TextStrokeColor3 = outline,
			TextStrokeTransparency = 0.12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			RichText = false,
			ZIndex = zIndex,
			Parent = parent,
		})
	end

	local name = line("DisplayName", 0, 16, 13, nameFont)
	local title = line("HandTitle", 16, 20, 15, titleFont)
	return name,
		function(player: Player, selected: Titles.Title?)
			local index = player:GetAttribute("LobbyNameColor")
			name.Text = player.DisplayName
			name.TextColor3 = Color3.fromHex(
				Titles.NameColors[if Titles.validNameColorIndex(index) then index :: number else 1]
			)
			title.Text = if selected then selected.name else ""
			if selected then
				title.TextColor3 = Color3.fromHex(selected.color)
			end
		end
end

return TitleNameplate

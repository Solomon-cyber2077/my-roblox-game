--!strict
--[[
	The first-join uniform pick (owner 12-15): one card with the two spawn uniforms, shown once while
	wearing is on and no uniform is chosen yet (Logic/CrewClothing.mustPick). Picking equips it through
	ShopEquip, which saves the choice; the Outfitter changes it later like any uniform.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CrewClothing = require(ReplicatedStorage.Shared.Config.CrewClothing)
local Rules = require(ReplicatedStorage.Shared.Logic.CrewClothing)
local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local UniformPick = {}

local WIDTH, HEIGHT, PAD, BUTTON_HEIGHT = 470, 176, 16, 56
local TOP = 0.22 -- the card's top, as a share of the screen height: above the bottom cards and touch controls

function UniformPick.mount(gui: ScreenGui)
	local answered = false
	local card = Ui.ticket({ Name = "UniformPick", Visible = false, Parent = gui })
	local names = {}
	for _, id in CrewClothing.Spawn do
		names[#names + 1] = CrewClothing.ById[id].name
	end
	local body = Ui.text({
		Text = `Pick your uniform for the train. {names[1]}: coat and trousers. {names[2]}: jacket and long skirt. You can change it in the Outfitter.`,
		Color = Theme.Color.ink,
		Wrapped = true,
		YAlign = Enum.TextYAlignment.Top,
	})
	body.Parent = card

	local buttons = {}
	for i, id in CrewClothing.Spawn do
		local button = Ui.button(string.upper(names[i]), if i == 1 then "Primary" else "Secondary", function()
			if not card.Visible or answered then
				return
			end
			answered = true
			card.Visible = false
			Net.Fire("ShopEquip", id)
		end, { Name = `Pick_{id}` })
		button.Parent = card
		buttons[i] = button
	end

	local uiScale = gui:FindFirstChildOfClass("UIScale")
	local function layout()
		local area = gui.AbsoluteSize
		local s = if uiScale and uiScale.Scale > 0 then uiScale.Scale else 1
		local width = math.min(WIDTH, area.X / s - 2 * PAD)
		card.AnchorPoint = Vector2.new(0.5, 0)
		card.Position = UDim2.fromOffset(area.X / s / 2, area.Y / s * TOP)
		card.Size = UDim2.fromOffset(width, HEIGHT)
		local buttonWidth = (width - 3 * PAD) / 2
		local buttonY = HEIGHT - PAD - BUTTON_HEIGHT
		body.Position = UDim2.fromOffset(PAD, PAD)
		body.Size = UDim2.fromOffset(width - 2 * PAD, buttonY - 2 * PAD)
		body.TextSize = 18
		for i, button in buttons do
			button.Position = UDim2.fromOffset(PAD + (i - 1) * (PAD + buttonWidth), buttonY)
			button.Size = UDim2.fromOffset(buttonWidth, BUTTON_HEIGHT)
			button.TextSize = 18
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if card.Visible then
			layout()
		end
	end)

	Registry.StateController.Observe("private", { "profile" }, function(profile: any)
		local show = not answered and Rules.mustPick(profile)
		if show and not card.Visible then
			layout()
		end
		card.Visible = show
	end)
end

return UniformPick

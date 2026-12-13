--!strict
--[[
	Custom ProximityPrompt presentation. Every prompt in the game uses
	Style = Custom; this draws a ticket-styled chip in the world with the input
	glyph, action, object and a hold-progress rule. On touch the chip is the button, tapped (or held)
	where it stands: the fixed action button by the thumb was retired (owner, stage 4 round 2: it
	covered the hotbar).
	Prompts tagged with an Action attribute open UI on trigger (workshop, shop).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local TweenService = game:GetService("TweenService")

local Registry = require(script.Parent.Parent.Registry)
local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local Session = require(script.Parent.Parent.Session)
local PromptSightGate = require(script.Parent.PromptSightGate)
local TouchButtons = require(script.Parent.TouchButtons)
local Ui = require(script.Parent.Ui)

local Prompts = {}

-- Whether this chip takes taps and clicks: every chip does, on every device.
local function tappable(_prompt: ProximityPrompt, _inputType: Enum.ProximityPromptInputType): boolean
	return true
end

local function glyph(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType): string
	if inputType == Enum.ProximityPromptInputType.Gamepad then
		return "X"
	elseif inputType == Enum.ProximityPromptInputType.Touch then
		return if prompt.HoldDuration > 0 then "HOLD" else "TAP" -- a hold prompt ignores a quick tap
	end
	return prompt.KeyboardKeyCode.Name
end

-- Chip taps and clicks drive the prompt as the key would.
local function wireTaps(chip: TextButton, prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	if not (tappable(prompt, inputType) and prompt.ClickablePrompt) then
		return
	end

	local tracking: RBXScriptConnection? = nil
	local holding = false
	local function finish(tapped: boolean)
		if tracking then
			tracking:Disconnect()
			tracking = nil
		end
		if holding then
			holding = false
			prompt:InputHoldEnd()
		elseif tapped and prompt.Enabled and prompt:IsDescendantOf(workspace) then
			prompt:InputHoldBegin()
			prompt:InputHoldEnd()
		end
	end

	chip.InputBegan:Connect(function(input: InputObject)
		local touch = input.UserInputType == Enum.UserInputType.Touch
		if
			tracking
			or input.UserInputState ~= Enum.UserInputState.Begin
			or not (touch or input.UserInputType == Enum.UserInputType.MouseButton1)
			or not TouchButtons.freshPress(input)
		then
			return
		end

		holding = not touch or prompt.HoldDuration > 0
		local camera = workspace.CurrentCamera
		local height = if camera then math.min(camera.ViewportSize.X, camera.ViewportSize.Y) else 400
		local tapSlop = math.max(14, height * 0.035)
		local dragged = false
		tracking = input.Changed:Connect(function(property)
			-- A hold belongs to its starting finger until release, even if it drifts off the chip.
			-- For a tap, a swipe starting on the chip must still leave the prompt untouched.
			if property == "Position" and not holding then
				local start = TouchButtons.pressPosition(input)
				if start and (input.Position - start).Magnitude > tapSlop then
					dragged = true
				end
			end
			if input.UserInputState == Enum.UserInputState.Cancel then
				finish(false)
			elseif input.UserInputState == Enum.UserInputState.End then
				finish(not dragged)
			end
		end)

		if holding then
			prompt:InputHoldBegin()
		end
	end)

	chip.Destroying:Connect(function()
		finish(false)
	end)
end

-- Loose items and haul goods (owner's playtest, 11-08: "a smaller interaction button ... appears,
-- quickly shows so you can press it while running and still pick it up, and can also easily
-- choose between what you actually want when there's a bunch of items around you"): a small tag
-- over each item, the key and the item's name only, shown at once with no grow-in, sitting low so
-- the tags of items lying together don't stack.
-- prompts of the Depot Hall's menus (they open a window, so they keep the menu click); every other is afield
local LOBBY: { [string]: boolean } = { Workshop = true, Outfitter = true, Ledger = true, Chest = true }
local function afield(prompt: ProximityPrompt): boolean
	local kind = prompt:GetAttribute("Action")
	return not (type(kind) == "string" and LOBBY[kind])
end

-- an afield tag doesn't sound the menus' typewriter key (AudioController keys every button): the
-- FieldTouch grab plays when the prompt is pressed, by key, click or tap alike
local function quiet(chip: GuiButton, prompt: ProximityPrompt)
	if afield(prompt) then
		chip:SetAttribute("Keyed", true)
	end
end

local SMALL: { [string]: boolean } = { Pickup = true, Haul = true, Stoke = true }
-- coal and scrap lying on the ground get a tag 15% larger (owner, 12-09): the ones picked up most, on the run
local LARGER: { [string]: boolean } = { CoalLump = true, CoalSack = true, Scrap = true }

local function buildSmall(
	gui: Instance,
	prompt: ProximityPrompt,
	inputType: Enum.ProximityPromptInputType
): BillboardGui
	local touch = inputType == Enum.ProximityPromptInputType.Touch
	local pickup = prompt:GetAttribute("Action") == "Pickup"
	local label = if pickup
		then prompt.ObjectText
		elseif not touch and prompt.HoldDuration > 0 then "Hold to " .. string.lower(prompt.ActionText)
		else prompt.ActionText
	local item = prompt:GetAttribute("Item")
	local k = if pickup and type(item) == "string" and LARGER[item] then 1.15 else 1
	local billboard = Ui.new("BillboardGui", {
		Name = "Prompt",
		AlwaysOnTop = true,
		Size = UDim2.fromOffset((if touch then 150 else 170) * k, (if touch then 44 else 36) * k),
		StudsOffset = Vector3.new(0, 1.4, 0),
		LightInfluence = 0,
		ResetOnSpawn = false,
		Active = tappable(prompt, inputType),
		Adornee = prompt.Parent,
		Parent = gui,
	})
	local chip = Ui.new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.steel,
		BackgroundTransparency = 0.06,
		AutoButtonColor = false,
		Text = "",
		Active = tappable(prompt, inputType),
		Interactable = tappable(prompt, inputType),
		Parent = billboard,
	})
	quiet(chip, prompt)
	Ui.corner(3).Parent = chip
	Ui.new("ImageLabel", {
		Name = "Plate",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = Theme.Image.cardLeather.id,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Theme.Image.cardLeather.slice,
		SliceScale = 0.15,
		ZIndex = 0,
		Parent = chip,
	})
	local cap = (if touch then 34 else 26) * k
	local key = Ui.new("TextLabel", {
		Size = UDim2.fromOffset(cap, cap),
		Position = UDim2.new(0, 5 * k, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = Theme.Color.brass,
		Text = glyph(prompt, inputType),
		FontFace = Theme.Font.display,
		TextSize = math.round((if touch then 12 else 16) * k),
		TextColor3 = Theme.Color.ink,
		Parent = chip,
	})
	Ui.corner(3).Parent = key
	Ui.stroke(Theme.Color.brassLight, 1, 0.2).Parent = key
	local name = Ui.text({
		Text = label,
		Font = Theme.Font.display,
		TextSize = math.round(15 * k),
		Color = Theme.Color.brassLight,
		Position = UDim2.fromOffset(cap + 12 * k, 0),
		Size = UDim2.new(1, -(cap + 16 * k), 1, 0),
	})
	name.TextYAlignment = Enum.TextYAlignment.Center
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Parent = chip
	wireTaps(chip, prompt, inputType)
	return billboard
end

local function build(
	gui: Instance,
	prompt: ProximityPrompt,
	inputType: Enum.ProximityPromptInputType
): BillboardGui
	local kind = prompt:GetAttribute("Action")
	local danger = kind == "Pry"
	-- a leak's patch: a riveted iron plate in a polished brass rim with a little pressure gauge
	-- whose needle climbs as you hold
	local steam = kind == "Breach"
	local billboard = Ui.new("BillboardGui", {
		Name = "Prompt",
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(250, 64),
		StudsOffset = Vector3.new(0, 2.6, 0),
		LightInfluence = 0,
		ResetOnSpawn = false,
		Active = tappable(prompt, inputType),
		Adornee = prompt.Parent,
		Parent = gui,
	})
	local chip = Ui.new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = if danger then Theme.Color.mahogany else Theme.Color.steel,
		BackgroundTransparency = 0.06,
		AutoButtonColor = false,
		Text = "",
		Active = tappable(prompt, inputType),
		Interactable = tappable(prompt, inputType),
		Parent = billboard,
	})
	quiet(chip, prompt)
	Ui.corner(3).Parent = chip
	if gui:GetAttribute("Compact") == true then
		-- a phone: the prompt is drawn smaller, centred where it was
		chip.AnchorPoint = Vector2.new(0.5, 0.5)
		chip.Position = UDim2.fromScale(0.5, 0.5)
		Ui.new("UIScale", { Scale = 0.72, Parent = chip })
	end
	if steam then
		chip.BackgroundColor3 = Theme.Color.steelLight
		Ui.stroke(Theme.Color.brass, 2, 0.05).Parent = chip
	end
	-- a warm leather plate in a blackened-brass rim, matching the other panels
	Ui.new("ImageLabel", {
		Name = "Plate",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = Theme.Image.cardLeather.id,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Theme.Image.cardLeather.slice,
		SliceScale = 0.2,
		ZIndex = 0,
		Parent = chip,
	})
	local key = Ui.new("TextLabel", {
		Size = UDim2.fromOffset(44, 44),
		Position = UDim2.new(0, 10, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = Theme.Color.brass, -- an enamel keycap
		Text = glyph(prompt, inputType),
		FontFace = Theme.Font.display,
		TextSize = if inputType == Enum.ProximityPromptInputType.Touch then 14 else 22,
		TextColor3 = Theme.Color.ink,
		Parent = chip,
	})
	Ui.corner(3).Parent = key
	Ui.stroke(Theme.Color.brassLight, 1, 0.2).Parent = key
	local textColor = if danger then Theme.Color.white else Theme.Color.brassLight
	local textRight = if steam then 120 else 74 -- the gauge sits at the right end
	local action = Ui.text({
		Text = string.upper(prompt.ActionText),
		Font = Theme.Font.display,
		TextSize = 20,
		Color = textColor,
		Position = UDim2.fromOffset(64, 8),
		Size = UDim2.new(1, -textRight, 0, 24),
	})
	action.Parent = chip
	local object = Ui.text({
		Text = prompt.ObjectText,
		Font = if steam then Theme.Font.bodyBold else Theme.Font.body,
		TextSize = 14,
		Color = if danger then Theme.Color.white elseif steam then Theme.Color.amber else Theme.Color.textDim,
		Position = UDim2.fromOffset(64, 32),
		Size = UDim2.new(1, -textRight, 0, 18),
	})
	object.Parent = chip
	local character = prompt:FindFirstAncestorOfClass("Model")
	local subject = character and Players:GetPlayerFromCharacter(character)
	if subject then
		PlusPin.beside(object, 14)(subject)
	end
	local progress = Ui.new("Frame", {
		Name = "Progress",
		Size = UDim2.fromOffset(0, 4),
		Position = UDim2.new(0, 0, 1, -4),
		BackgroundColor3 = if danger
			then Theme.Color.amber
			elseif steam then Theme.Color.brassLight
			else Theme.Color.ember,
		BorderSizePixel = 0,
		Parent = chip,
	})
	local needle: Frame? = nil
	if steam then
		-- the gauge: an enamel face in a brass bezel, a red needle from 7 to 5 o'clock
		local gauge = Ui.new("Frame", {
			Name = "Gauge",
			Size = UDim2.fromOffset(40, 40),
			Position = UDim2.new(1, -12, 0.5, -1),
			AnchorPoint = Vector2.new(1, 0.5),
			BackgroundColor3 = Theme.Color.paper,
			BorderSizePixel = 0,
			Parent = chip,
		})
		Ui.corner(20).Parent = gauge
		Ui.stroke(Theme.Color.brass, 3, 0).Parent = gauge
		for step = 0, 8 do
			local tick = Ui.new("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Rotation = -135 + step * 270 / 8,
				Parent = gauge,
			})
			Ui.new("Frame", {
				Size = UDim2.fromOffset(if step % 4 == 0 then 2 else 1, 5),
				Position = UDim2.new(0.5, 0, 0, 3),
				AnchorPoint = Vector2.new(0.5, 0),
				BackgroundColor3 = if step == 8 then Theme.Color.signal else Theme.Color.ink,
				BorderSizePixel = 0,
				Parent = tick,
			})
		end
		local spin = Ui.new("Frame", {
			Name = "Needle",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Rotation = -135,
			Parent = gauge,
		})
		Ui.new("Frame", {
			Size = UDim2.fromOffset(2, 15),
			Position = UDim2.new(0.5, 0, 0, 6),
			AnchorPoint = Vector2.new(0.5, 0),
			BackgroundColor3 = Theme.Color.signal,
			BorderSizePixel = 0,
			Parent = spin,
		})
		local hub = Ui.new("Frame", {
			Size = UDim2.fromOffset(6, 6),
			Position = UDim2.fromScale(0.5, 0.5),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Theme.Color.brass,
			BorderSizePixel = 0,
			Parent = gauge,
		})
		Ui.corner(3).Parent = hub
		needle = spin
	end

	local holdTween: Tween? = nil
	prompt.PromptButtonHoldBegan:Connect(function()
		if prompt.HoldDuration > 0 then
			progress.Size = UDim2.fromOffset(0, 4)
			holdTween = TweenService:Create(
				progress,
				TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear),
				{ Size = UDim2.new(1, 0, 0, 4) }
			);
			(holdTween :: Tween):Play()
			if needle then
				needle.Rotation = -135
				TweenService:Create(
					needle,
					TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear),
					{ Rotation = 135 }
				):Play()
			end
		end
	end)
	prompt.PromptButtonHoldEnded:Connect(function()
		if holdTween then
			holdTween:Cancel()
		end
		progress.Size = UDim2.fromOffset(0, 4)
		if needle then
			-- the pressure drops back
			Ui.tween(needle, { Rotation = -135 }, TweenInfo.new(0.25, Enum.EasingStyle.Quad))
		end
	end)
	wireTaps(chip, prompt, inputType)
	local scale = Ui.new("UIScale", { Scale = 0.8, Parent = chip })
	Ui.tween(scale, { Scale = 1 }, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out))
	return billboard
end

local REPEAT_TICK = 6
local lastTick: { [ProximityPrompt]: number } = setmetatable({}, { __mode = "k" }) :: any
local used: { [ProximityPrompt]: boolean } = setmetatable({}, { __mode = "k" }) :: any

function Prompts.mount(gui: ScreenGui)
	local container = gui.Parent :: Instance
	PromptSightGate.start()
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		used[prompt] = true
		-- a one-press prompt: the grab on the press (a held one had it when the hold began)
		if prompt.HoldDuration <= 0 and afield(prompt) and Registry.AudioController then
			Registry.AudioController.Play("FieldTouch")
		end
	end)
	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		if prompt.HoldDuration > 0 and afield(prompt) and Registry.AudioController then
			Registry.AudioController.Play("FieldTouch")
		end
	end)
	ProximityPromptService.PromptShown:Connect(
		function(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
			if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
				return
			end
			-- a spectator (out of the run, watching the crew) uses nothing: the camera near a leak showed
			-- its prompt (owner's phone run, 12-08)
			if Session.isMember() and not Session.isAlive() then
				return
			end
			local kind = prompt:GetAttribute("Action")
			local billboard = if type(kind) == "string" and SMALL[kind]
				then buildSmall(container, prompt, inputType)
				else build(container, prompt, inputType)
			-- a small tick as it comes into reach (its `gap` keeps a row of seats to one); once per prompt per
			-- REPEAT_TICK seconds, since one that hides and shows again (used, re-enabled by the server, or at
			-- the edge of its range) was heard as a pop repeating after an interaction
			-- and never again for one this player has used: the pop the owner still heard once after an
			-- interaction (round 2) was this tick as the used prompt came back
			local now = os.clock()
			if
				Registry.AudioController
				and not used[prompt]
				and now - (lastTick[prompt] or -math.huge) >= REPEAT_TICK
			then
				lastTick[prompt] = now
				Registry.AudioController.Play("PromptShow")
			end
			-- PromptHidden does not reliably fire when the server destroys a prompt (a patched leak's),
			-- which left its chip on screen: it also goes when the prompt leaves the game
			local connections: { RBXScriptConnection } = {}
			local function drop()
				for _, connection in connections do
					connection:Disconnect()
				end
				billboard:Destroy()
			end
			table.insert(connections, prompt.PromptHidden:Connect(drop))
			table.insert(connections, prompt.Destroying:Connect(drop))
			table.insert(
				connections,
				prompt.AncestryChanged:Connect(function()
					if not prompt:IsDescendantOf(game) then
						drop()
					end
				end)
			)
		end
	)

	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		local action = prompt:GetAttribute("Action")
		if action == "Workshop" then
			Registry.UIController.Open("Workshop")
		elseif action == "Outfitter" then
			Registry.UIController.Open("Outfitter")
		elseif action == "Ledger" then
			Registry.UIController.Open("Ledger")
		elseif action == "Chest" then
			Registry.UIController.Open("Chest")
		end
	end)

	-- Gamepad and keyboard users get the default key; touch users tap the chip. Three on phones too,
	-- so items lying together each show their own small tag to pick from.
	ProximityPromptService.MaxPromptsVisible = 3
end

return Prompts

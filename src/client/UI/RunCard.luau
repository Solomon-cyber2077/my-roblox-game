--!strict
--[[
	The end-of-run screen: one stamped run ticket (UI/RunTicket, data from Logic/RunTicketModel),
	shown once per run when it ends, win or wipe, even at stop 1. It replaced the old run card and
	the old run receipt. The ticket sits centred on a dim backdrop.

	AGAIN (gamepad A) readies this player for another run with the same crew (Logic/Again: pressed
	during RunEnd it waits for the hall, then the hall holds its countdown until the crew is ready
	or 20 s pass with one ready); the count beside it is the crew's ready count. DEPOT (gamepad B)
	leaves them unready in the hall and closes the card; the backdrop just closes it. H hides the
	buttons and the hint for a clean screenshot. Only the ended run's members see AGAIN.
	INVITE (UI/Invite) opens Roblox's invite prompt; hidden when this player may not invite.
	GOOD RUN? YES / NO sits above the ticket on a player's 2nd finished run and every 3rd after
	(Logic/Signals.askRating); one tap, sent once (RateRun, telemetry only), then it thanks and goes.
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local RunTicketModel = require(ReplicatedStorage.Shared.Logic.RunTicketModel)
local Catalog = require(ReplicatedStorage.Shared.Logic.Catalog)
local Signals = require(ReplicatedStorage.Shared.Logic.Signals)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local Invite = require(script.Parent.Invite)
local RunTicket = require(script.Parent.RunTicket)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local RunCard = {}

local Z = 60
local PAD = 28

local root: TextButton
local closeButton: TextButton -- DEPOT
local againButton: TextButton
local countLabel: TextLabel
local inviteButton: TextButton
local inviteAllowed = false
local hint: TextLabel
local rating: Frame -- GOOD RUN? YES / NO
local ratingLabel: TextLabel
local ratingButtons: { TextButton } = {}
local ratedFor: string? = nil -- the run this player already rated

-- The H hint names a key: only where there is a keyboard (a phone has no H). Android phones
-- report KeyboardEnabled with no keyboard attached, so a touch screen without a mouse counts as none.
local function hasKeyboard(): boolean
	return not UserInputService.TouchEnabled or UserInputService.MouseEnabled
end
local ticket: ImageLabel? = nil
local shownFor: string? = nil
-- A tap or button already on its way when the ticket appears (mashing the grab struggle on a phone)
-- must not close it unread: closing and AGAIN wait this long after it shows.
local SETTLE_SECONDS = 2.5
local shownAt = 0
local function settled(): boolean
	return os.clock() - shownAt >= SETTLE_SECONDS
end

local function hide()
	if root.Visible then
		root.Visible = false
		ContextActionService:UnbindAction("LTO_RunCard")
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(root) then
			GuiService.SelectedObject = nil
		end
	end
end

-- This run, as the ticket's data table.
local function runData(): RunTicketModel.Data
	local State = Registry.StateController
	return RunTicketModel.build({
		outcome = State.Get({ "run", "outcome" }),
		log = State.Get({ "run", "log" }),
		nextStop = State.Get({ "run", "nextStop" }),
		stopCount = State.Get({ "run", "stopCount" }),
		runId = State.Get({ "run", "runId" }),
		xp = State.GetPrivate({ "profile", "xp" }),
		crew = State.Get({ "crew" }),
		cashedOut = State.Get({ "run", "cashedOut" }),
		cashOutStop = State.Get({ "run", "cashOutStop" }),
		brass = State.GetPrivate({ "profile", "brass" }),
		owned = State.GetPrivate({ "profile", "owned" }),
		bonusDay = State.GetPrivate({ "profile", "bonusDay" }),
		day = Catalog.dayNumber(os.time()),
		me = Session.userKey,
	})
end

-- The card's AGAIN state for this player (LobbyService publishes lobby.again).
local function againState(): (boolean, string?, number, number)
	local data = Registry.StateController.Get({ "lobby", "again" })
	if type(data) ~= "table" then
		return false, nil, 0, 0
	end
	local eligible = data.eligible and data.eligible[Session.userKey] == true
	local chose = data.chose and data.chose[Session.userKey]
	return eligible, chose, data.ready or 0, data.of or 0
end

local function refreshAgain()
	local eligible, chose, ready, of = againState()
	local shown = closeButton.Visible
	inviteButton.Visible = inviteAllowed and shown
	againButton.Visible = eligible and shown
	countLabel.Visible = eligible and shown and of > 0
	countLabel.Text = `{ready} of {of} ready`
	againButton.Text = if chose == "again" then "READY" else "AGAIN"
	againButton.Active = chose ~= "again"
	againButton:SetAttribute("Inert", chose == "again")
	againButton.AutoButtonColor = chose ~= "again"
end

local function pressAgain()
	if not settled() then
		Net.Fire("BoardStep", "again_tap_early")
		return
	end
	local eligible, chose = againState()
	if not eligible then
		Net.Fire("BoardStep", "again_tap_ineligible")
	elseif chose ~= "again" then
		Net.Fire("Again", true)
		Net.Fire("BoardStep", "again_tap")
	end
end

local function depot()
	if not settled() then
		return
	end
	local eligible = againState()
	if eligible then
		Net.Fire("Again", false)
	end
	hide()
end

local function show()
	Net.Fire("BoardStep", "card_seen")
	if ticket then
		-- the buttons and the hint live on the ticket; lift them off before it goes, or they go with it
		closeButton.Parent = root
		againButton.Parent = root
		countLabel.Parent = root
		inviteButton.Parent = root
		hint.Parent = root
		rating.Parent = root
		ticket:Destroy()
	end
	local built, play = RunTicket.build(runData(), Z + 1, true)
	Ui.phoneScale(built, root.Parent :: Instance, 0.86) -- the run ticket, a little smaller on a phone
	built.Position = UDim2.new(0.5, 0, 0.5, 20) -- centred in the visible area (the root reaches 60 above, 20 below)
	built.AnchorPoint = Vector2.new(0.5, 0.5)
	built.Active = true
	built.Parent = root
	ticket = built
	closeButton.Parent = built
	againButton.Parent = built
	countLabel.Parent = built
	inviteButton.Parent = built
	hint.Parent = built
	rating.Parent = built
	closeButton.Visible = true
	hint.Visible = hasKeyboard()
	local profile = Registry.StateController.GetPrivate({ "profile" })
	local runs = if type(profile) == "table" and type(profile.stats) == "table"
		then profile.stats.runs or 0
		else 0
	local runId = Registry.StateController.Get({ "run", "runId" })
	rating.Visible = Signals.askRating(runs) and runId ~= nil and ratedFor ~= runId
	ratingLabel.Text = "GOOD RUN?"
	for _, button in ratingButtons do
		button.Visible = true
	end
	refreshAgain()

	shownAt = os.clock()
	root.Visible = true
	GuiService.SelectedObject = if againButton.Visible then againButton else closeButton
	ContextActionService:BindActionAtPriority("LTO_RunCard", function(_, inputState, input)
		if inputState ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		if input.KeyCode == Enum.KeyCode.H then
			closeButton.Visible = not closeButton.Visible
			hint.Visible = closeButton.Visible and hasKeyboard()
			if not closeButton.Visible then
				rating.Visible = false
			end
			refreshAgain()
		elseif input.KeyCode == Enum.KeyCode.ButtonA then
			pressAgain()
		else
			depot()
		end
		return Enum.ContextActionResult.Sink
	end, false, 3100, Enum.KeyCode.ButtonA, Enum.KeyCode.ButtonB, Enum.KeyCode.H)

	-- a beat to read the hero line, then the stamp comes down
	task.delay(0.6, function()
		if ticket == built then
			play()
			if Registry.AudioController then
				Registry.AudioController.Play("TicketPunch")
			end
		end
	end)
end

function RunCard.mount(gui: ScreenGui)
	root = Ui.new("TextButton", {
		Name = "RunCard",
		Size = UDim2.new(1, 0, 1, 80),
		Position = UDim2.fromOffset(0, -60),
		BackgroundColor3 = Theme.Color.black,
		BackgroundTransparency = 1, -- no dimming: the world stays visible behind the ticket
		Text = "",
		AutoButtonColor = false,
		Modal = true, -- the cursor shows over the card, first person included
		Visible = false,
		ZIndex = Z,
		Parent = gui,
	})
	root.Activated:Connect(function()
		if settled() then
			hide()
		end
	end)
	-- one large bottom row: AGAIN, the crew's ready count, DEPOT; the stamps sit above it
	againButton = Ui.button("AGAIN", "Primary", pressAgain, {
		Name = "Again",
		Size = UDim2.fromOffset(116, 42),
		Position = UDim2.new(0, PAD, 1, -RunTicket.FOOT + 6),
		TextSize = 18,
	})
	againButton.ZIndex = Z + 12
	againButton.Visible = false
	-- AGAIN is a brass plate riveted at both ends; DEPOT and INVITE are leather tabs with a tooled rim
	for _, x in { 0, 1 } do
		Ui.new("ImageLabel", {
			Name = "Rivet",
			AnchorPoint = Vector2.new(x, 0.5),
			Position = UDim2.new(x, if x > 0 then -5 else 5, 0.5, 0),
			Size = UDim2.fromOffset(8, 8),
			BackgroundTransparency = 1,
			Image = Theme.Image.rivet,
			Interactable = false,
			ZIndex = Z + 13,
			Parent = againButton,
		})
	end
	countLabel = Ui.text({
		Name = "ReadyCount",
		Text = "",
		Font = Theme.Font.hand,
		TextSize = 16,
		Color = Theme.Color.ink,
		Position = UDim2.new(0, PAD + 122, 1, -RunTicket.FOOT + 16),
		Size = UDim2.fromOffset(74, 22),
	})
	countLabel.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = 16, Parent = countLabel })
	countLabel.ZIndex = Z + 12
	countLabel.Visible = false
	closeButton = Ui.button("THE KEEP", "Secondary", depot, {
		Name = "Close",
		Size = UDim2.fromOffset(100, 42),
		Position = UDim2.new(0, PAD + 198, 1, -RunTicket.FOOT + 6),
		TextSize = 17,
	})
	closeButton.ZIndex = Z + 12
	inviteButton = Ui.button("INVITE", "Secondary", function()
		Invite.prompt("runcard")
	end, {
		Name = "Invite",
		Size = UDim2.fromOffset(100, 42),
		Position = UDim2.new(0, PAD + 306, 1, -RunTicket.FOOT + 6),
		TextSize = 17,
	})
	inviteButton.ZIndex = Z + 12
	inviteButton.Visible = false
	for _, tab in { closeButton, inviteButton } do
		local rim = Ui.new("Frame", {
			Name = "Rim",
			Size = UDim2.new(1, -8, 1, -8),
			Position = UDim2.fromOffset(4, 4),
			BackgroundTransparency = 1,
			Interactable = false,
			ZIndex = Z + 13,
			Parent = tab,
		})
		Ui.corner(3).Parent = rim
		Ui.stroke(Theme.Color.tarnish, 1, 0.35).Parent = rim
	end
	Invite.whenChecked(function(allowed)
		inviteAllowed = allowed
		if root.Visible then
			refreshAgain()
		end
	end)
	hint = Ui.text({
		Name = "Hint",
		Text = "press H to hide the buttons",
		Font = Theme.Font.type,
		TextSize = 16, -- was 12 in boneDim over the character's legs: hard to read (owner's PC run, 12-05)
		Color = Theme.Color.bone,
		-- under the ticket, on the backdrop: the foot's right is the stamp's
		Position = UDim2.new(0, 0, 1, 10),
		Size = UDim2.new(1, 0, 0, 24),
		XAlign = Enum.TextXAlignment.Center,
	})
	hint.ZIndex = Z + 12
	hint.TextStrokeColor3 = Theme.Color.black
	hint.TextStrokeTransparency = 0.25

	-- GOOD RUN? above the ticket's top edge, in the hint's lettering; the buttons are the leather tabs
	rating = Ui.new("Frame", {
		Name = "Rating",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -8),
		Size = UDim2.fromOffset(300, 34),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = Z + 12,
		Parent = root,
	})
	ratingLabel = Ui.text({
		Name = "Question",
		Text = "GOOD RUN?",
		Font = Theme.Font.type,
		TextSize = 16,
		Color = Theme.Color.bone,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 132, 1, 0),
		XAlign = Enum.TextXAlignment.Right,
	})
	ratingLabel.ZIndex = Z + 12
	ratingLabel.TextStrokeColor3 = Theme.Color.black
	ratingLabel.TextStrokeTransparency = 0.25
	ratingLabel.Parent = rating
	local function rate(good: boolean)
		local runId = Registry.StateController.Get({ "run", "runId" })
		if ratedFor == runId then
			return
		end
		ratedFor = runId
		Net.Fire("RateRun", good)
		ratingLabel.Text = "THANK YOU"
		for _, button in ratingButtons do
			button.Visible = false
		end
		if good then
			local seen = Registry.SeenController
			if seen then
				seen.AfterGoodRun()
			end
		end
		task.delay(1.2, function()
			if ratedFor == runId then
				rating.Visible = false
			end
		end)
	end
	local choices: { { label: string, good: boolean } } = {
		{ label = "YES", good = true },
		{ label = "NO", good = false },
	}
	for i, choice in choices do
		local button = Ui.button(choice.label, "Secondary", function()
			rate(choice.good)
		end, {
			Name = choice.label,
			Size = UDim2.fromOffset(66, 30),
			Position = UDim2.fromOffset(140 + (i - 1) * 74, 2),
			TextSize = 15,
		})
		button.ZIndex = Z + 13
		button.Parent = rating
		table.insert(ratingButtons, button)
	end

	-- keep gamepad selection on AGAIN (or DEPOT) while the ticket is up
	GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(function()
		local selected = GuiService.SelectedObject
		if root.Visible and closeButton.Visible and selected and not selected:IsDescendantOf(root) then
			GuiService.SelectedObject = if againButton.Visible then againButton else closeButton
		end
	end)

	local State = Registry.StateController
	State.Observe("public", { "lobby", "again" }, function()
		if root.Visible then
			refreshAgain()
		end
	end)
	State.Observe("public", { "run", "phase" }, function(phase)
		if phase == "RunEnd" then
			local runId = State.Get({ "run", "runId" })
			if shownFor ~= runId then
				shownFor = runId
				-- the last stop's entry lands in the same flush as the phase; let it settle
				task.delay(0.3, show)
			end
		elseif phase ~= "Lobby" then
			hide()
		end
	end)
end

-- Studio check: draw the ticket for whatever the run state holds now.
function RunCard.show()
	show()
end

return RunCard

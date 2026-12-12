--!strict
--[[
	Depot Hall UI: profile card, the START toggle (ready), join-in-progress, shortcuts to
	the Outfitter and the Ledger, and the in-world departure board.
	First visit (Design step 10): players spawn facing the board, which names the plain choices: START
	(ride now, the hall's ready), or walk to a car's door to ride with others. Above the panel,
	centred: the line (Logic/Routes: SHORT or LONG, or fixed while a new Hand is in the hall).
	INVITE is the friends mark on the MENU box (UI/Menu).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Foley = require(Shared.Config.Foley)
local Premise = require(Shared.Config.Premise)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)
local Rank = require(Shared.Logic.Rank)
local RunRules = require(Shared.Logic.RunRules)
local Format = require(Shared.Util.Format)
local Routes = require(Shared.Logic.Routes)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local CarBoarding = require(script.Parent.CarBoarding)
local Invite = require(script.Parent.Invite)
local Menu = require(script.Parent.Menu)
local PlusPin = require(script.Parent.PlusPin)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Lobby = {}

local PANEL_W, PANEL_H = 360, 124 -- the departure panel

local destinationNames = {}
for _, id in Stations.Order do
	table.insert(destinationNames, Stations.List[id].name)
end
table.insert(destinationNames, Stations.List.EmergencyVillage.name)
local destinationRows = {}
for first = 1, #destinationNames, 3 do
	table.insert(
		destinationRows,
		table.concat(destinationNames, "  ·  ", first, math.min(first + 2, #destinationNames))
	)
end
local DESTINATIONS = table.concat(destinationRows, "\n")

function Lobby.mount(gui: ScreenGui)
	local State = Registry.StateController

	local container = Ui.new("Frame", {
		Name = "Lobby",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})

	-- A small caps caption in the dim tone (headers, field names).
	local function caption(text: string, props: { [string]: any }): TextLabel
		local l = Ui.text({
			Text = text,
			Font = Theme.Font.displayMedium,
			TextSize = props.TextSize or 15,
			Color = props.Color or Theme.Color.boneDim,
			Position = props.Position,
			Size = props.Size,
			XAlign = props.XAlign,
		})
		l.Parent = props.Parent
		return l
	end

	-- A soft lamp halo (or a shadow, tinted black) laid behind or over a piece.
	local function halo(props: { [string]: any }): ImageLabel
		props.BackgroundTransparency = 1
		props.Image = Theme.Image.glow.id
		props.ScaleType = Enum.ScaleType.Slice
		props.SliceCenter = Theme.Image.glow.slice
		return Ui.new("ImageLabel", props) :: ImageLabel
	end
	-- An engraved brass plate: dark letters cut into it, the lamp catching their lower lip.
	-- Returns the plate, the cut letters and their highlight (set both texts together).
	local function engravedPlate(
		props: { [string]: any },
		textSize: number
	): (ImageLabel, TextLabel, TextLabel)
		props.BackgroundTransparency = 1
		props.Image = Theme.Image.plateEngraved.id
		props.ScaleType = Enum.ScaleType.Slice
		props.SliceCenter = Theme.Image.plateEngraved.slice
		props.SliceScale = props.SliceScale or 0.3
		local plate = Ui.new("ImageLabel", props) :: ImageLabel
		local function letters(offset: number, color: Color3, transparency: number): TextLabel
			local l = Ui.text({
				Font = Theme.Font.display,
				TextSize = textSize,
				Color = color,
				Transparency = transparency,
				XAlign = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, -40, 1, 0),
				Position = UDim2.fromOffset(20, offset),
			})
			l.Parent = plate
			return l
		end
		local light = letters(1, Theme.Color.brassLight, 0.3)
		return plate, letters(0, Theme.Color.inkDeep, 0), light
	end

	-- Profile card: the operator's crew pass --------------------------------------------------
	local card = Ui.panel({
		Name = "Profile",
		Size = UDim2.fromOffset(330, 164),
		Position = UDim2.fromOffset(14, 12),
		Parent = container,
	})
	-- tooled leather in a brass rim, warmest where the hall's lamps reach it (top left)
	card.Image = Theme.Image.cardLeather.id
	card.SliceCenter = Theme.Image.cardLeather.slice
	card.SliceScale = 0.4
	card.BackgroundTransparency = 1
	Ui.new("ImageLabel", {
		Name = "Falloff",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Image = Theme.Image.vignette,
		ImageColor3 = Theme.Color.black,
		ImageTransparency = 0.35,
		Parent = card,
	})
	halo({
		Name = "Lamp",
		Size = UDim2.fromOffset(300, 200),
		Position = UDim2.fromOffset(-80, -70),
		ImageColor3 = Theme.Color.amber,
		ImageTransparency = 0.84,
		Parent = card,
	})
	local band = engravedPlate({
		Name = "Band",
		Size = UDim2.new(1, -16, 0, 30),
		Position = UDim2.fromOffset(8, 8),
	}, 14)
	band.Parent = card
	Ui.new("ImageLabel", {
		Name = "Crest",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(34, 34),
		Position = UDim2.fromOffset(16, -2),
		Image = Theme.Image.crest,
		Parent = band,
	})
	caption("CREW PASS  ·  LAST TRAIN OUT", {
		Color = Theme.Color.inkDeep,
		Position = UDim2.fromOffset(52, 0),
		Size = UDim2.new(1, -72, 1, 0),
		Parent = band,
	})
	caption(`No. {string.format("%05d", Session.player.UserId % 100000)}`, {
		Color = Theme.Color.inkDeep,
		Position = UDim2.fromOffset(10, 0),
		Size = UDim2.new(1, -30, 1, 0),
		XAlign = Enum.TextXAlignment.Right,
		Parent = band,
	})
	local nameLabel = Ui.text({
		Text = Session.player.DisplayName,
		Font = Theme.Font.display,
		TextSize = 31,
		Color = Theme.Color.bone,
		Position = UDim2.fromOffset(16, 42),
		Size = UDim2.new(1, -32, 0, 34),
	})
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.Parent = card
	PlusPin.beside(nameLabel, 24)(Session.player)
	-- the rank number on a square badge, the XP to the next rank beside it
	local badge = Ui.new("TextLabel", {
		Name = "RankBadge",
		Size = UDim2.fromOffset(36, 36),
		Position = UDim2.fromOffset(16, 80),
		BackgroundColor3 = Theme.Color.leather,
		BorderSizePixel = 0,
		FontFace = Theme.Font.display,
		TextSize = 23,
		TextColor3 = Theme.Color.brassLight,
		Text = "1",
		Parent = card,
	})
	Ui.corner(2).Parent = badge
	Ui.stroke(Theme.Color.brass, 1, 0).Parent = badge
	caption(
		"CREW RANK",
		{ Position = UDim2.fromOffset(62, 78), Size = UDim2.fromOffset(130, 19), Parent = card }
	)
	local rankLabel = Ui.text({
		Text = "",
		Font = Theme.Font.displayMedium,
		TextSize = 17,
		Color = Theme.Color.bone,
		Position = UDim2.fromOffset(62, 78),
		Size = UDim2.new(1, -78, 0, 19),
		XAlign = Enum.TextXAlignment.Right,
	})
	rankLabel.Parent = card
	-- progress as a row of ticket punches: lit holes are earned
	local HOLES = 20
	local holes = Ui.new("Frame", {
		Name = "Punches",
		Size = UDim2.new(1, -78, 0, 10),
		Position = UDim2.fromOffset(62, 103),
		BackgroundTransparency = 1,
		Parent = card,
	})
	Ui.list(Enum.FillDirection.Horizontal, 3, Enum.HorizontalAlignment.Left).Parent = holes
	local holeFrames: { Frame } = {}
	for i = 1, HOLES do
		holeFrames[i] = Ui.new("Frame", {
			Size = UDim2.new(1 / HOLES, -3, 1, 0),
			BackgroundColor3 = Theme.Color.inkDeep,
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = holes,
		})
	end
	local function setXp(fraction: number)
		local lit = math.floor(math.clamp(fraction, 0, 1) * HOLES + 0.5)
		for i, hole in holeFrames do
			hole.BackgroundColor3 = if i <= lit then Theme.Color.brass else Theme.Color.inkDeep
		end
	end
	Ui.new("Frame", {
		Name = "Rule",
		Size = UDim2.new(1, -32, 0, 1),
		Position = UDim2.fromOffset(16, 124),
		BackgroundColor3 = Theme.Color.tarnish,
		BorderSizePixel = 0,
		Parent = card,
	})
	local brassLabel = Ui.text({
		Text = "",
		Font = Theme.Font.display,
		TextSize = 23,
		Color = Theme.Color.brassLight,
		Position = UDim2.fromOffset(16, 130),
		Size = UDim2.new(0.6, 0, 0, 26),
	})
	brassLabel.Parent = card
	local savingLabel = Ui.text({
		Text = "",
		Font = Theme.Font.display,
		TextSize = 16,
		Color = Theme.Color.alarm,
		Position = UDim2.new(0.4, 0, 0, 132),
		Size = UDim2.new(0.6, -16, 0, 22),
		XAlign = Enum.TextXAlignment.Right,
	})
	savingLabel.Parent = card

	-- On a phone the pass folds to one line (name, rank, Brass) so the hall is not a wall of boxes;
	-- a tap opens it, another folds it. Desktop keeps it open. MENU sits just under it (UI/Menu).
	local fullLayout: { [GuiObject]: { position: UDim2, size: UDim2, textSize: number? } } = {}
	for _, child in card:GetChildren() do
		if child:IsA("GuiObject") then
			fullLayout[child] = {
				position = child.Position,
				size = child.Size,
				textSize = if child:IsA("TextLabel") then child.TextSize else nil,
			}
		end
	end
	local KEEP: { [GuiObject]: boolean } = { [nameLabel] = true, [badge] = true, [brassLabel] = true }
	local folded = false
	local userOpened = false
	local function layoutCard()
		local compact = gui:GetAttribute("Compact") == true
		folded = compact and not userOpened
		card.Size = if folded then UDim2.fromOffset(250, 58) else UDim2.fromOffset(330, 164)
		for child, layout in fullLayout do
			child.Visible = not folded or KEEP[child] == true or child.Name == "Falloff"
			child.Position, child.Size = layout.position, layout.size
			if child:IsA("TextLabel") and layout.textSize then
				child.TextSize = layout.textSize
			end
		end
		if folded then
			badge.Position = UDim2.fromOffset(10, 11)
			nameLabel.Position, nameLabel.Size = UDim2.fromOffset(56, 6), UDim2.new(1, -64, 0, 24)
			nameLabel.TextSize = 21
			brassLabel.Position, brassLabel.Size = UDim2.fromOffset(56, 31), UDim2.new(1, -64, 0, 20)
			brassLabel.TextSize = 16
		end
		Menu.setLobbyY(if folded then 12 + 58 + 8 else 186)
	end
	local fold = Ui.new("TextButton", {
		Name = "Fold",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		ZIndex = 5,
		Parent = card,
	})
	fold.Activated:Connect(function()
		userOpened = folded
		layoutCard()
	end)
	-- the card only folds on a phone; a desktop click on it changes nothing, so it stays silent
	local function foldLayout()
		fold:SetAttribute("Inert", gui:GetAttribute("Compact") ~= true)
		layoutCard()
	end
	gui:GetAttributeChangedSignal("Compact"):Connect(foldLayout)
	foldLayout()

	-- Departure panel: the platform indicator --------------------------------------------------
	local panel = Ui.panel({
		Name = "Departure",
		Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		Position = UDim2.new(0.5, 0, 1, -20),
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 0.06,
		Parent = container,
	})
	Ui.freeCursor(panel) -- START and the crew list are clicked, so the hall always shows the cursor
	local headStrip = Ui.new("Frame", {
		Name = "Head",
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundColor3 = Theme.Color.steelLight,
		BorderSizePixel = 0,
		Parent = panel,
	})
	Ui.corner(2).Parent = headStrip
	local platformPlate = Ui.new("TextLabel", {
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Theme.Color.brass,
		BorderSizePixel = 0,
		FontFace = Theme.Font.display,
		TextSize = 15,
		TextColor3 = Theme.Color.ink,
		Text = "1",
		Parent = headStrip,
	})
	Ui.corner(2).Parent = platformPlate
	caption("PLATFORM 1  ·  DEPOT HALL", {
		Color = Theme.Color.white,
		TextSize = 15,
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -36, 1, 0),
		Parent = headStrip,
	})
	caption("ALL STATIONS", {
		TextSize = 15,
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -36, 1, 0),
		XAlign = Enum.TextXAlignment.Right,
		Parent = headStrip,
	})
	local status = Ui.text({
		Text = "",
		Font = Theme.Font.display,
		TextSize = 20,
		Color = Theme.Color.white,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 22),
		XAlign = Enum.TextXAlignment.Center,
	})
	status.Parent = panel
	local detail = Ui.text({
		Text = "",
		Font = Theme.Font.body,
		TextSize = 16,
		Color = Theme.Color.bone,
		Position = UDim2.fromOffset(12, 54),
		Size = UDim2.new(1, -24, 0, 20),
		XAlign = Enum.TextXAlignment.Center,
	})
	detail.Parent = panel
	local joinPending = false -- JOIN RUN pressed: waiting for the crew's next stop
	local readyButton = Ui.button("START", "Primary", nil, {
		Size = UDim2.new(1, -24, 0, 34),
		Position = UDim2.new(0.5, 0, 1, -10),
		AnchorPoint = Vector2.new(0.5, 1),
		TextSize = 20,
	})
	readyButton:SetAttribute("Wired", true)
	readyButton.ZIndex = 2
	readyButton.Parent = panel
	-- a flat brass plate: one tone, no lit gradient, rim or keel
	for _, child in readyButton:GetChildren() do
		if child:IsA("UIGradient") or child:IsA("UIStroke") then
			(child :: any).Enabled = false
		elseif child.Name == "Keel" then
			(child :: Frame).BackgroundTransparency = 1
		elseif child:IsA("UIPadding") then
			child.PaddingBottom = UDim.new(0, 0)
		end
	end
	-- raised: a shaded lip along the bottom and right edges; hover sinks it halfway, a press pushes it flush
	local READY_AT, LIP = readyButton.Position, 3
	local lipColor = Color3.fromRGB(138, 100, 44)
	local lipBottom = Ui.new("Frame", {
		Name = "LipBottom",
		BackgroundColor3 = lipColor,
		BorderSizePixel = 0,
		Parent = readyButton,
	})
	local lipRight = Ui.new("Frame", {
		Name = "LipRight",
		BackgroundColor3 = lipColor:Lerp(Color3.new(0, 0, 0), 0.25),
		BorderSizePixel = 0,
		Parent = readyButton,
	})
	local function raise(depth: number)
		readyButton.Position = READY_AT + UDim2.fromOffset(LIP - depth, LIP - depth)
		lipBottom.Position = UDim2.new(0, depth, 1, 0)
		lipBottom.Size = UDim2.new(1, 0, 0, depth)
		lipRight.Position = UDim2.new(1, 0, 0, depth)
		lipRight.Size = UDim2.new(0, depth, 1, 0)
		lipBottom.Visible, lipRight.Visible = depth > 0, depth > 0
	end
	READY_AT -= UDim2.fromOffset(LIP, LIP)
	raise(LIP)
	local readyHover = false
	readyButton.MouseEnter:Connect(function()
		readyHover = true
		raise(LIP // 2)
	end)
	readyButton.MouseLeave:Connect(function()
		readyHover = false
		raise(LIP)
	end)
	readyButton.MouseButton1Down:Connect(function()
		raise(0)
	end)
	readyButton.MouseButton1Up:Connect(function()
		raise(if readyHover then LIP // 2 else LIP)
	end)
	readyButton.Activated:Connect(function()
		if readyButton:GetAttribute("Disabled") then
			return
		end
		local phase = Session.phase()
		if RunRules.isRunPhase(phase :: any) then
			Net.Fire("JoinInProgress")
			joinPending = true
		else
			local mine = State.Get({ "lobby", "ready", Session.userKey }) == true
			Net.Fire("SetReady", not mine)
			if not mine then
				Net.Fire("BoardStep", "start_pressed")
			end
		end
	end)

	-- Above the panel, centred: the line ----------------------------------------------------------
	local hallRow = Ui.new("Frame", {
		Name = "HallRow",
		Size = UDim2.fromOffset(PANEL_W, 32),
		Position = UDim2.new(0.5, 0, 1, -20 - PANEL_H - 8),
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		Parent = container,
	})
	-- the line: one button. With a new Hand aboard it only names the fixed line; otherwise a tap
	-- switches your vote between the Short and the Long Line (the crew's votes decide at boarding)
	local lineButton = Ui.button("", "Secondary", nil, {
		Name = "Line",
		Size = UDim2.new(0.5, -4, 0, 32),
		Position = UDim2.fromScale(0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		TextSize = 16,
	})
	lineButton.TextColor3 = Theme.Color.bone
	lineButton:SetAttribute("Wired", true)
	lineButton.Parent = hallRow
	-- a player who has never run: the panel names the goal for their first minute (owner, 11-10)
	local firstTime = false
	local lineFixed, myLine = false, "Long"
	lineButton.Activated:Connect(function()
		if not lineFixed then
			Net.Fire("VoteLine", if myLine == "Short" then "Long" else "Short")
		end
	end)

	local function renderLine()
		local line = State.Get({ "lobby", "line" })
		local known = type(line) == "table"
		-- a newcomer in the hall fixes only the newcomer's own button; everyone else keeps their pick
		-- and can still change it (owner, 12-09: a joiner made the others' 5/10 choice vanish). The run
		-- still goes Short if a newcomer boards with the crew (RunDirector), so say so on the button.
		local newcomerHere = known and line.fixed == true
		lineFixed = newcomerHere and firstTime
		lineButton:SetAttribute("Inert", lineFixed)
		local route = if known then line.route else "Long"
		local mine = if known and line.votes then line.votes[Session.userKey] else nil
		if lineFixed and route == "First" then
			lineButton.Text = `FIRST LINE · {Routes.length("First")} STOPS`
		elseif lineFixed then
			lineButton.Text = `{string.upper(route)} LINE · FIRST RIDE`
		else
			myLine = mine or (if newcomerHere then "Long" else route)
			lineButton.Text = if newcomerHere
				then `{string.upper(myLine)} LINE · NEWCOMER RIDES SHORT`
				else `{string.upper(myLine)} LINE · {Routes.length(myLine :: any)} STOPS`
		end
		Ui.setButtonEnabled(lineButton, not lineFixed)
	end
	State.Observe("public", { "lobby", "line" }, renderLine)
	renderLine()
	-- while another crew's run holds the hall: ride a car out alone instead of joining (CarService.RideSolo)
	local soloButton = Ui.button("RIDE ALONE", "Secondary", nil, {
		Name = "RideAlone",
		Size = UDim2.new(0.5, -4, 0, 32),
		Position = UDim2.fromScale(0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0),
		TextSize = 16,
	})
	soloButton.TextColor3 = Theme.Color.bone
	soloButton:SetAttribute("Wired", true)
	soloButton.Visible = false
	soloButton.Parent = hallRow
	soloButton.Activated:Connect(function()
		Net.Fire("RideSolo")
	end)

	-- INVITE is the friends mark on the MENU box (UI/Menu), while this player may invite. Line
	-- Mastery is read at its honours board in the hall (its own prompt), not from the screen.
	local inviteAllowed = false
	Invite.whenChecked(function(allowed)
		inviteAllowed = allowed
	end)
	Menu.invite(function()
		Invite.prompt("depot")
	end, function()
		return inviteAllowed
	end)

	-- In-world departure board ----------------------------------------------------------------
	local boardGui: SurfaceGui? = nil
	local boardRows: TextLabel? = nil
	local boardHead: TextLabel? = nil
	task.spawn(function()
		local hall = Workspace:WaitForChild("DepotHall", 30)
		local board = hall and hall:WaitForChild("DepartureBoard", 10)
		if board == nil then
			return
		end
		local surface = Ui.new("SurfaceGui", {
			Name = "DepartureBoard",
			Adornee = board,
			Face = Enum.NormalId.Front,
			CanvasSize = Vector2.new(1100, 400),
			LightInfluence = 0,
			Brightness = 1.6,
			ResetOnSpawn = false, -- in PlayerGui: a respawn after a lost run must not take the board's words
			Parent = gui.Parent,
		})
		boardHead = Ui.text({
			Text = "",
			Font = Theme.Font.display,
			TextSize = 72,
			Color = Theme.Color.brassLight,
			Position = UDim2.fromOffset(236, 40),
			Size = UDim2.fromOffset(628, 80),
			XAlign = Enum.TextXAlignment.Center,
		});
		(boardHead :: TextLabel).TextScaled = true
		Ui.new("UITextSizeConstraint", { MaxTextSize = 72, MinTextSize = 40, Parent = boardHead });
		(boardHead :: TextLabel).Parent = surface
		boardRows = Ui.text({
			Text = "",
			Font = Theme.Font.display,
			TextSize = 46,
			Color = Theme.Color.white,
			Position = UDim2.fromOffset(236, 130),
			Size = UDim2.fromOffset(628, 112),
			XAlign = Enum.TextXAlignment.Center,
			YAlign = Enum.TextYAlignment.Top,
			Wrapped = true,
		});
		(boardRows :: TextLabel).Parent = surface
		local destinations = Ui.text({
			Text = DESTINATIONS,
			Font = Theme.Font.display,
			TextSize = 29,
			Color = Theme.Color.white,
			Position = UDim2.fromOffset(236, 249),
			Size = UDim2.fromOffset(628, 139),
			XAlign = Enum.TextXAlignment.Center,
			YAlign = Enum.TextYAlignment.Top,
			Wrapped = true,
		})
		destinations.Parent = surface
		boardGui = surface
	end)

	local function readyLine(): (number, number)
		local ready = State.Get({ "lobby", "ready" }) or {}
		local readyCount = 0
		for _ in ready do
			readyCount += 1
		end
		local crew = State.Get({ "crew" }) or {}
		-- players aboard a boarding car leave with their car, not the hall's countdown
		local inCars: { [string]: boolean } = {}
		for _, car in State.Get({ "lobby", "cars" }) or {} do
			for _, key in car.occupants do
				inCars[key] = true
			end
		end
		local inLobby = 0
		for _, player in game:GetService("Players"):GetPlayers() do
			local key = tostring(player.UserId)
			if crew[key] == nil and not inCars[key] then
				inLobby += 1
			end
		end
		return readyCount, RunRules.requiredReady(math.max(inLobby, 1))
	end

	-- a gain counts up in brass ticks, and a new rank rings (Config/Foley XpTicks)
	local lastXp: number? = nil
	local prevRank: number? = nil
	local function countUp(gained: number, rankedUp: boolean)
		local audio = Registry.AudioController
		if audio == nil then
			return
		end
		local ticks = math.min(Foley.XpTicks, gained)
		for i = 1, ticks do
			task.delay((i - 1) * Foley.XpTickSeconds / ticks, function()
				audio.Play("XpTick", nil, 1, 1 + 0.03 * i)
			end)
		end
		if rankedUp then
			task.delay(Foley.XpTickSeconds, function()
				audio.Play("RankUp")
			end)
		end
	end

	local function renderProfile(profile)
		if profile == nil then
			return
		end
		local stats: { [string]: number } = profile.stats or {}
		firstTime = (profile.tutorialRuns or 0) == 0 and (stats.runs or 0) == 0
		local rank, into, span = Rank.progress(profile.xp or 0)
		local xp = profile.xp or 0
		if lastXp ~= nil and xp > lastXp then
			countUp(xp - lastXp, prevRank ~= nil and rank > prevRank)
		end
		lastXp, prevRank = xp, rank
		badge.Text = tostring(rank)
		rankLabel.Text = if span > 0 then `{into} / {span} XP` else "MAX RANK"
		setXp(if span > 0 then into / span else 1)
		-- the deepest stop ever reached (stats.bestStation; Design step 8 styles it)
		local deepest = if profile.stats then profile.stats.bestStation or 0 else 0
		brassLabel.Text = `{Format.thousands(profile.brass or 0)} BRASS{if deepest > 0
			then `  ·  DEEPEST STOP {deepest}`
			else ""}`
		savingLabel.Text = if profile.saving == "Offline" then "NOT SAVING" else ""
		-- the Supplies counter reads Unpack for this player once they packed (a local change only)
		local spot = Workspace:FindFirstChild("SuppliesPrompt", true)
		local supplyPrompt = spot and spot:FindFirstChildOfClass("ProximityPrompt")
		if supplyPrompt then
			if supplyPrompt:GetAttribute("PackText") == nil then
				supplyPrompt:SetAttribute("PackText", supplyPrompt.ActionText)
			end
			supplyPrompt.ActionText = if profile.supply
				then "Unpack"
				else supplyPrompt:GetAttribute("PackText")
		end
	end
	State.Observe("private", { "profile" }, renderProfile)
	local autoStartAt: number? = nil
	State.Observe("private", { "lobby", "autoStartAt" }, function(at)
		autoStartAt = at
	end)

	RunService.RenderStepped:Connect(function()
		local member = Session.isMember()
		-- the run card sits over everything while it is up, so the departure panel waits until it closes
		local runCard = gui:FindFirstChild("RunCard") :: GuiObject?
		-- the Settings menu's HUD toggle hides the lobby cards too (Settings.luau moves its button)
		container.Visible = not member
			and not (runCard ~= nil and runCard.Visible)
			and Players.LocalPlayer:GetAttribute("Hud") ~= "Hide"
		-- aboard a boarding car you are ready already: its countdown (UI/CarBoarding) replaces this panel
		panel.Visible = CarBoarding.MyCar() == nil
		local phase = Session.phase()
		local run = State.Get({ "run" }) or {}
		local now = Session.now()
		local readyCount, needed = readyLine()
		local mine = State.Get({ "lobby", "ready", Session.userKey }) == true

		local head, rows = Premise.BoardHead, ""
		local stopCount = run.stopCount or Tuning.Run.StationCount
		local underway = RunRules.isRunPhase(phase :: any) or phase == "RunEnd"
		hallRow.Visible = panel.Visible and (phase == "Lobby" or phase == "Countdown" or underway)
		lineButton.Visible = not underway
		soloButton.Visible = underway
		if not underway or member then
			joinPending = false
		end
		if underway then
			local stop = math.min(run.nextStop or 1, stopCount)
			status.Text = `RUN UNDERWAY  ·  STOP {stop}/{stopCount}`
			local joinable = (run.nextStop or 1) <= Tuning.Run.JoinInProgressMaxStation and phase ~= "RunEnd"
			detail.Text = if joinPending
				then "You'll arrive at their next stop. Run for the train."
				elseif joinable then "Join them at their next stop, or ride alone now."
				else "Too far down the line to join. Ride alone now."
			readyButton.Text = if joinPending then "JOINING AT NEXT STOP" else "JOIN RUN"
			Ui.setButtonEnabled(readyButton, joinable and not joinPending)
			rows = `RELIEF EN ROUTE  ·  STOP {stop} OF {stopCount}\nNEXT RELIEF AFTER THIS ONE`
		elseif phase == "Countdown" then
			local remaining = math.max((run.phaseEndsAt or now) - now, 0)
			status.Text = `BOARDING IN {Format.clock(remaining)}`
			detail.Text = if firstTime and not mine
				then "Press START to board."
				else `{readyCount} ready to depart`
			readyButton.Text = if mine then "CANCEL" else "START"
			Ui.setButtonEnabled(readyButton, true)
			rows = `BOARDING NOW  ·  DEPARTS {Format.clock(remaining)}\n{readyCount} CREW READY`
		else
			local autoStartLeft = if firstTime and autoStartAt then autoStartAt - now else 0
			status.Text = if mine
				then "READY TO BOARD"
				elseif autoStartLeft > 0 then `AUTO-START IN {Format.clock(math.ceil(autoStartLeft))}`
				elseif firstTime then "YOUR FIRST RUN: PRESS START"
				else "WAITING FOR CREW"
			detail.Text = if autoStartLeft > 0 and not mine
				then "Press START to ready up now."
				elseif firstTime then "Loot each stop. Be aboard by the whistle."
				else `{readyCount}/{needed} ready to depart`
			readyButton.Text = if mine then "CANCEL" else "START"
			Ui.setButtonEnabled(readyButton, true)
			-- the first-visit prompt: the board names the two ways to ride
			head = "START  ·  OR TAKE A CAR"
			rows = "START: ride now\nCAR DOOR: ride together"
		end
		if boardHead and boardRows and boardGui then
			boardHead.Text = head
			boardRows.Text = rows
		end
	end)
end

return Lobby

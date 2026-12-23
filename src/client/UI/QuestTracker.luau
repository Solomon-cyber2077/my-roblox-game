--!strict
--[[
	Crew errands, written on the errand board in the crew saloon (Builders/TrainInterior's
	ErrandBoard, its clear ErrandFace): one entry per resident with an errand this run, from the
	private `quests` list (NpcService), read aboard on the wall opposite the route board. The train
	is rebuilt each run, so the board is found again whenever it goes.
	On a computer the errands are also on the right edge of the screen: always in the hall, and
	in a run for SHOW_SECONDS after an errand changes. On any device the slip also shows, in large
	print, while you stand at the board (NEAR_BOARD studs), because the board's own lettering is
	too small to read on a phone (owner 2026-12-04).
	The run's notes are pencilled along the board's foot: where the train is bound and how bad it
	is, the stop it is standing at, and what is wrong aboard (the firebox out, steam leaks, coal
	short of the leg).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Tuning = require(ReplicatedStorage.Shared.Config.Tuning)

local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local QuestTracker = {}

type Entry = { npc: string, name: string, title: string, text: string, status: string, helper: boolean }

local CANVAS = Vector2.new(540, 580) -- the face is 2.7 x 2.9 studs
local SHOW_SECONDS = 6
local NEAR_BOARD = 10 -- studs from the errand board: the readable slip shows on screen
-- a phone reads the board itself, in larger print: no slip pops up on screen (owner, 12-05: "shouldnt exist on
-- mobile, just size up the words on the poster itself"). A smaller canvas on the same face draws every word
-- bigger, and the printed head (crest, notice line) gives up its room to the errands
local PHONE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local PHONE_CANVAS = 0.76
local NOTES_H = 86 -- the run notes along the board's foot, over the company's line

local function marks(tier: number): string
	return string.rep("X ", tier) .. string.rep("_ ", 3 - tier)
end

-- The run's notes: where the train is and what is wrong aboard. Both lines may be empty.
local function runNotes(): (string, string)
	local State = Registry.StateController
	local run = State.Get({ "run" }) or {}
	local train = State.Get({ "train" }) or {}
	local phase = run.phase or ""
	local station = run.station
	local destination = run.destination
	local stopCount = run.stopCount or Tuning.Run.StationCount
	local where, warning = "", ""
	if phase == "Boarding" then
		where = `All aboard  ·  {stopCount} stops on the line`
	elseif phase == "Junction" and destination == nil then
		where = "Junction ahead  ·  vote a line, mind the danger"
	elseif (phase == "Cruise" or phase == "Junction") and destination then
		where = if destination.sealed
			then `Next: {destination.name}  ·  {destination.distanceKm} km  ·  danger unknown`
			else `Next: {destination.name}  ·  {destination.distanceKm} km  ·  danger {marks(
				destination.tier
			)}`
	elseif station then
		where =
			`{station.name}  ·  stop {math.min(run.nextStop or 1, stopCount)}/{stopCount}  ·  danger {marks(
				station.tier
			)}`
	end
	local leaks = 0
	for _ in train.breaches or {} do
		leaks += 1
	end
	if train.starving then
		warning = "Fire's out! Coal in, now."
	elseif leaks > 0 then
		warning = `{leaks} leak{if leaks > 1 then "s" else ""}! Patch with parts.`
	elseif destination and phase == "Cruise" and train.coal and train.coal < destination.coalCost then
		warning = "Coal won't last the leg."
	end
	return where, warning
end

-- The screen list: a computer's errand slip, and on any device the readable copy of the board
-- while you stand at it (`board` returns the board's face, or nil).
local function screenList(gui: ScreenGui, board: () -> BasePart?): ({ Entry }) -> ()
	-- a slip of the same aged card as the board, its punched edge on the left
	local frame = Ui.ticket({
		Name = "QuestTracker",
		Size = UDim2.fromOffset(340, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.new(1, -14, 0, 150),
		AnchorPoint = Vector2.new(1, 0),
		Visible = false,
		Parent = gui,
	})
	-- the lines sit in their own frame, clear of the card's grain and punched edge
	local body = Ui.new("Frame", {
		Name = "Lines",
		Size = UDim2.new(1, -36, 0, 0),
		Position = UDim2.fromOffset(24, 10),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Parent = frame,
	})
	Ui.padding(0, 0, 12, 0).Parent = body
	Ui.list(Enum.FillDirection.Vertical, 6).Parent = body
	local count, shownKey, changedAt = 0, "", -math.huge
	-- the slip hangs over the leak's own prompt when you turn to it: out of the way while one is up
	local leakPrompts = 0
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		if prompt:GetAttribute("Action") == "Breach" then
			leakPrompts += 1
			prompt.PromptHidden:Once(function()
				leakPrompts -= 1
			end)
		end
	end)
	RunService.Heartbeat:Connect(function()
		local recent = os.clock() - changedAt < SHOW_SECONDS
		local face = board()
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local near = face ~= nil and root ~= nil and (root.Position - face.Position).Magnitude < NEAR_BOARD
		frame.Visible = not PHONE
			and count > 0
			and leakPrompts == 0
			and (near or (gui:GetAttribute("Compact") ~= true and (not Session.isMember() or recent)))
	end)
	return function(list: { Entry })
		for _, child in body:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		count = #list
		local key = ""
		for _, entry in list do
			key ..= `{entry.npc}|{entry.title}|{entry.text}|{entry.status};`
		end
		if key ~= shownKey then
			shownKey = key
			changedAt = os.clock()
		end
		local header = Ui.text({
			Text = "CREW ERRANDS",
			Font = Theme.Font.display,
			TextSize = 22,
			Color = Theme.Color.ink,
			LayoutOrder = 0,
		})
		header.Parent = body
		for i, entry in list do
			local done = entry.status == "Done"
			local title = Ui.text({
				Text = `{entry.title}{if entry.helper then "  (lending a hand)" else ""}`,
				Font = Theme.Font.bodyBold,
				TextSize = 21,
				Color = if entry.status == "Failed" then Theme.Color.inkSoft else Theme.Color.ink,
				LayoutOrder = i * 2 - 1,
			})
			title.Parent = body
			local line = Ui.text({
				Text = `{if done then "✓ " else ""}{entry.text} — {entry.name}`,
				Font = Theme.Font.hand,
				TextSize = 20,
				Color = if done then Theme.Color.goldInk else Theme.Color.inkSoft,
				Wrapped = true,
				Size = UDim2.fromScale(1, 0),
				LayoutOrder = i * 2,
			})
			line.AutomaticSize = Enum.AutomaticSize.Y
			line.Parent = body
		end
	end
end

function QuestTracker.mount(gui: ScreenGui)
	local State = Registry.StateController
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local surface = Ui.new("SurfaceGui", {
		Name = "ErrandBoard",
		ResetOnSpawn = false, -- boarding respawns you aboard; the board must survive it
		Face = Enum.NormalId.Front,
		CanvasSize = if PHONE then CANVAS * PHONE_CANVAS else CANVAS,
		LightInfluence = 0.6,
		SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
		Parent = playerGui,
	})
	-- A posted company notice: aged card with burnt edges, four brass tacks, the company's
	-- printed head and double rule, each errand pencilled in by its resident, DONE stamped in red.
	local page = Ui.new("ImageLabel", {
		Name = "Page",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Color.paper,
		BorderSizePixel = 0,
		Image = Theme.Image.card.id,
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Theme.Image.card.slice,
		SliceScale = Theme.Slice.card,
		Parent = surface,
	})
	Ui.new("ImageLabel", {
		Name = "Grain",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = Theme.Image.paperGrain,
		ScaleType = Enum.ScaleType.Tile,
		TileSize = UDim2.fromOffset(256, 256),
		ImageTransparency = 0.62,
		Parent = page,
	})
	for _, corner in { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) } do
		Ui.new("ImageLabel", {
			Name = "Tack",
			AnchorPoint = corner,
			Position = UDim2.new(
				corner.X,
				if corner.X > 0 then -12 else 12,
				corner.Y,
				if corner.Y > 0 then -12 else 12
			),
			Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 1,
			Image = Theme.Image.rivet,
			ZIndex = 3,
			Parent = page,
		})
	end
	Ui.text({
		Name = "Order",
		Text = "By order of the Company  ·  The Keep",
		Font = Theme.Font.type,
		TextSize = 17,
		Color = Theme.Color.inkSoft,
		XAlign = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -22),
		Size = UDim2.new(1, 0, 0, 22),
	}).Parent =
		page
	local body = Ui.new("Frame", {
		Name = "Notice",
		Size = UDim2.new(1, -68, 1, -70 - NOTES_H),
		Position = UDim2.fromOffset(34, 22),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Parent = page,
	})
	Ui.list(Enum.FillDirection.Vertical, 8).Parent = body

	-- the run notes: a hairline rule, then where the train is and, in red, what is wrong aboard
	local notes = Ui.new("Frame", {
		Name = "RunNotes",
		Size = UDim2.new(1, -68, 0, NOTES_H - 8),
		Position = UDim2.new(0, 34, 1, -48 - NOTES_H),
		BackgroundTransparency = 1,
		Parent = page,
	})
	Ui.new("Frame", {
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Theme.Color.ink,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = notes,
	})
	local whereLine = Ui.text({
		Name = "Where",
		Text = "",
		Font = Theme.Font.bodyBold,
		TextSize = 26,
		Color = Theme.Color.ink,
		Position = UDim2.fromOffset(0, 8),
		Size = UDim2.new(1, 0, 0, 32),
	})
	whereLine.TextScaled = true
	Ui.new("UITextSizeConstraint", { MaxTextSize = 26, Parent = whereLine })
	whereLine.Parent = notes
	local warningLine = Ui.text({
		Name = "Warning",
		Text = "",
		Font = Theme.Font.hand,
		TextSize = 30,
		Color = Theme.Color.oxblood,
		Position = UDim2.fromOffset(0, 42),
		Size = UDim2.new(1, 0, 0, 34),
	})
	warningLine.Parent = notes
	local function writeNotes()
		local where, warning = runNotes()
		whereLine.Text = where
		warningLine.Text = warning
		notes.Visible = where ~= "" or warning ~= ""
	end

	local entries: { Entry } = {}
	local function render()
		for _, child in body:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		Ui.new("ImageLabel", {
			Name = "Crest",
			Visible = not PHONE,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundTransparency = 1,
			Image = Theme.Image.crest,
			ImageColor3 = Theme.Color.inkSoft,
			ScaleType = Enum.ScaleType.Fit,
			LayoutOrder = 0,
			Parent = body,
		})
		Ui.text({
			Text = if PHONE then "" else "KEEPBOUND RAILWAY  ·  NOTICE TO CREW",
			Font = Theme.Font.type,
			TextSize = 17,
			Color = Theme.Color.inkSoft,
			XAlign = Enum.TextXAlignment.Center,
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, if PHONE then 0 else 20),
		}).Parent =
			body
		Ui.text({
			Text = "CREW ERRANDS",
			Font = Theme.Font.display,
			TextSize = 52,
			Color = Theme.Color.ink,
			XAlign = Enum.TextXAlignment.Center,
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 58),
		}).Parent =
			body
		-- the printer's double rule: heavy over hairline
		local rule = Ui.new("Frame", {
			Name = "Rule",
			Size = UDim2.new(1, 0, 0, 10),
			BackgroundTransparency = 1,
			LayoutOrder = 3,
			Parent = body,
		})
		for _, line in { { 1, 3 }, { 7, 1 } } do
			Ui.new("Frame", {
				Position = UDim2.fromOffset(0, line[1]),
				Size = UDim2.new(1, 0, 0, line[2]),
				BackgroundColor3 = Theme.Color.ink,
				BackgroundTransparency = 0.1,
				BorderSizePixel = 0,
				Parent = rule,
			})
		end
		if #entries == 0 then
			Ui.text({
				Text = "No errands this run.",
				Font = Theme.Font.hand,
				TextSize = 30,
				Color = Theme.Color.inkSoft,
				XAlign = Enum.TextXAlignment.Center,
				LayoutOrder = 4,
				Size = UDim2.new(1, 0, 0, 40),
			}).Parent =
				body
		end
		local compact = #entries >= 3
		for i, entry in entries do
			local done = entry.status == "Done"
			local failed = entry.status == "Failed"
			local item = Ui.new("Frame", {
				Name = `Errand{i}`,
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 3 + i,
				Parent = body,
			})
			Ui.text({
				Text = `No. {i}`,
				Font = Theme.Font.type,
				TextSize = 18,
				Color = Theme.Color.inkSoft,
				Position = UDim2.fromOffset(0, 10),
				Size = UDim2.fromOffset(56, 22),
			}).Parent =
				item
			local lines = Ui.new("Frame", {
				Size = UDim2.new(1, -60, 0, 0),
				Position = UDim2.fromOffset(60, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Parent = item,
			})
			Ui.list(Enum.FillDirection.Vertical, 2).Parent = lines
			local title = Ui.text({
				Text = `{entry.title}{if entry.helper then "  (lending a hand)" else ""}`,
				Font = Theme.Font.bodyBold,
				TextSize = 32,
				Color = if failed then Theme.Color.inkSoft else Theme.Color.ink,
				LayoutOrder = 1,
				Size = UDim2.new(1, if done then -110 else 0, 0, if compact then 24 else 42),
			})
			title.TextScaled = true
			Ui.new("UITextSizeConstraint", { MaxTextSize = if compact then 24 else 32, Parent = title })
			title.Parent = lines
			local line = Ui.text({
				Text = `{entry.text}  — {entry.name}`,
				Font = Theme.Font.hand,
				TextSize = 28,
				Color = Theme.Color.inkSoft,
				Wrapped = true,
				Size = UDim2.new(1, 0, 0, if compact then 34 else 0),
				LayoutOrder = 2,
			})
			if compact then
				line.TextScaled = true
				Ui.new("UITextSizeConstraint", { MaxTextSize = 28, Parent = line })
			else
				line.AutomaticSize = Enum.AutomaticSize.Y
			end
			line.Parent = lines
		end
	end

	local renderScreen = screenList(gui, function(): BasePart?
		local face = surface.Adornee
		return if face and face.Parent and face:IsA("BasePart") then face else nil
	end)
	State.Observe("private", { "quests" }, function(list: { Entry }?)
		entries = list or {}
		render()
		renderScreen(entries)
	end)
	render()
	State.Observe("public", { "run" }, writeNotes)
	State.Observe("public", { "train" }, writeNotes)
	writeNotes()

	-- follow the board: the run's train is built anew, so look it up again when it is gone
	local nextLook = 0
	RunService.Heartbeat:Connect(function()
		local adornee = surface.Adornee
		if adornee and adornee.Parent then
			return
		end
		if os.clock() < nextLook then
			return
		end
		nextLook = os.clock() + 1
		local train = Workspace:FindFirstChild("Train")
		surface.Adornee = if train then train:FindFirstChild("ErrandFace", true) :: BasePart? else nil
	end)
end

return QuestTracker

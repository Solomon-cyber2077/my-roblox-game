--!strict
--[[
	Downed, on screen (Config/Downed). The server keeps the state on the victim's character, so a player who joins
	mid-session sees the same thing: DownedUntil (the bleed deadline), DownedJoinBy (the last moment a whole rescue
	still fits), DownedRescuer (who is pulling now) and DownedRetry (a missed pull reopened it once).

	  the crew    a bone-white lens flickering over the nearest Downed crewmate, clamped to the screen's edge when
	              they are off it (amber belongs to the train), with the distance, a bar draining to the join
	              cut-off and one plain word for what to do:
	                HELP 12          nobody is on them yet: 12 s left to start a pull
	                MARA PULLING     someone has them: the lens holds steady, nobody else needs to run
	                ONE MORE TRY 6   a pull missed and the slot is open once more, for anyone
	                TOO LATE         no whole pull fits any more: nobody is sent running for nothing
	              the distance dims when a straight run there would not make the cut-off; and a heartbeat
	              within Heartbeat.Radius studs while help can still land
	  the victim  the same countdown and what is happening: CRAWL while nobody is close, who is coming and how far,
	              HOLD ON while someone pulls. Moving against the drag is sent to the server (DownedCrawl), no new
	              control
	  the ground  claw furrows behind the body, every GOUGE_SPACING studs, gone after GOUGE_LIFE seconds (once the
	              decal is uploaded: Theme.Image.dragGouge)

	The pull itself is the ordinary rescue panel (InjuryController).
]]

local Debris = game:GetService("Debris")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Config = require(Shared.Config.Downed)
local Tuning = require(Shared.Config.Tuning)
local InjuryConfig = require(Shared.Config.Injury)
local HuntedCue = require(Shared.Logic.HuntedCue)
local Downed = require(Shared.Logic.Downed)

local Net = require(script.Parent.Parent.Net)
local Registry = require(script.Parent.Parent.Registry)
local Theme = require(script.Parent.Theme)
local Ui = require(script.Parent.Ui)

local Cue = {}

local BEACON = Color3.fromRGB(table.unpack(Config.Beacon.Color))
local DIM = Color3.fromRGB(120, 118, 112)
local SIZE = 44
local GOUGE_SPACING = 2.2
local GOUGE_LIFE = 8
local HEART_GAIN = 0.8
local SCRAPE_GAIN, SCRAPE_PITCH = 0.55, 0.6 -- the body scraping along, each furrow's length
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude

local function furrow(position: Vector3, heading: Vector3)
	local part = Instance.new("Part")
	part.Name = "DragGouge"
	part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
	part.Transparency = 1
	part.Size = Vector3.new(1.8, 0.05, 2.4)
	part.CFrame = CFrame.lookAt(position, position + heading)
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = Theme.Image.dragGouge
	decal.Parent = part
	part.Parent = Workspace
	Debris:AddItem(part, GOUGE_LIFE)
end

local function label(name: string, size: number, parent: Instance, props: { [string]: any }): TextLabel
	local t = Ui.new("TextLabel", {
		Name = name,
		BackgroundTransparency = 1,
		FontFace = Theme.Font.display,
		TextSize = size,
		TextColor3 = BEACON,
		TextStrokeTransparency = 0.45,
		ZIndex = 21,
		Parent = parent,
	})
	for key, value in props do
		(t :: any)[key] = value
	end
	return t
end

function Cue.mount(gui: ScreenGui)
	local me = Players.LocalPlayer
	local mark = Ui.new("Frame", {
		Name = "DownedBeacon",
		Size = UDim2.fromOffset(SIZE, SIZE),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 21,
		Parent = gui,
	})
	local hasImage = Theme.Image.downedBeacon ~= ""
	local lens = Ui.new(if hasImage then "ImageLabel" else "Frame", {
		BackgroundColor3 = BEACON,
		BackgroundTransparency = if hasImage then 1 else 0,
		Size = if hasImage then UDim2.fromScale(1, 1) else UDim2.fromScale(0.62, 0.62),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 21,
		Parent = mark,
	})
	if lens:IsA("ImageLabel") then
		lens.Image = Theme.Image.downedBeacon
	else
		Ui.corner(14).Parent = lens
	end
	local away = label("Distance", 15, mark, {
		Size = UDim2.new(1, 24, 0, 18),
		Position = UDim2.new(0.5, 0, 1, 2),
		AnchorPoint = Vector2.new(0.5, 0),
	})
	-- the bar drains to the join cut-off, not the death: the honest number for anyone deciding to run
	local track = Ui.new("Frame", {
		Name = "Bleed",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 20, 0, 4),
		Position = UDim2.new(0.5, 0, 1, 22),
		AnchorPoint = Vector2.new(0.5, 0),
		ZIndex = 21,
		Parent = mark,
	})
	local fill = Ui.new("Frame", {
		BackgroundColor3 = BEACON,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 22,
		Parent = track,
	})
	local word = label("Word", 14, mark, {
		Size = UDim2.new(1, 120, 0, 16),
		Position = UDim2.new(0.5, 0, 1, 28),
		AnchorPoint = Vector2.new(0.5, 0),
	})
	local plate = label("DownedPlate", 26, gui, {
		Size = UDim2.fromOffset(460, 34),
		Position = UDim2.fromScale(0.5, 0.2),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
	})
	local sub = label("DownedHelp", 17, plate, {
		Size = UDim2.new(1, 0, 0, 22),
		Position = UDim2.new(0.5, 0, 1, 2),
		AnchorPoint = Vector2.new(0.5, 0),
	})

	local uiScale = gui:FindFirstChildOfClass("UIScale")
	local crawling = false
	local nextBeat = 0
	local trail: { [Player]: Vector3? } = {}

	local function setCrawl(on: boolean)
		if on ~= crawling then
			crawling = on
			Net.Fire("DownedCrawl", on)
		end
	end

	local function place(root: BasePart)
		local camera = Workspace.CurrentCamera
		local view = camera.ViewportSize
		local point = camera:WorldToViewportPoint(root.Position + Vector3.yAxis * 2.5)
		local placed = HuntedCue.place(point.X, point.Y, point.Z > 0, view.X, view.Y)
		local x, y = if placed then placed.x else point.X, if placed then placed.y else point.Y
		local s = if uiScale and uiScale.Scale > 0 then uiScale.Scale else 1
		local inset = GuiService:GetGuiInset()
		local origin = gui.AbsolutePosition
		mark.Position = UDim2.fromOffset((x - inset.X - origin.X) / s, (y - inset.Y - origin.Y) / s)
	end

	RunService.RenderStepped:Connect(function()
		local now = Workspace:GetServerTimeNow()
		local mine = me.Character
		local myRoot = mine and mine:FindFirstChild("HumanoidRootPart") :: BasePart?
		-- the nearest Downed crewmate, and the furrows behind anyone Downed
		local best: Model? = nil
		local bestRoot: BasePart? = nil
		local bestDistance = math.huge
		local selfModel: Model? = nil
		local nearestHelp: Player? = nil
		local nearestHelpDistance = math.huge
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local untilAt = character and character:GetAttribute("DownedUntil")
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if type(untilAt) ~= "number" or root == nil or character == nil then
				trail[player] = nil
				if player ~= me and root and myRoot then
					local d = (root.Position - myRoot.Position).Magnitude
					if d < nearestHelpDistance then
						nearestHelp, nearestHelpDistance = player, d
					end
				end
				continue
			end
			local last = trail[player]
			if last == nil then
				trail[player] = root.Position
			elseif (root.Position - last).Magnitude >= GOUGE_SPACING then
				local link = character:FindFirstChild("GrabbedBy") :: ObjectValue?
				groundParams.FilterDescendantsInstances =
					{ character, if link and link.Value then link.Value else character }
				local ground = Workspace:Raycast(root.Position, Vector3.yAxis * -8, groundParams)
				if ground and Theme.Image.dragGouge ~= "" then
					furrow(ground.Position + Vector3.yAxis * 0.03, root.Position - last)
				end
				if ground and Registry.AudioController then
					Registry.AudioController.Play("HollowScrabble", root.Position, SCRAPE_GAIN, SCRAPE_PITCH)
				end
				trail[player] = root.Position
			end
			if player == me then
				selfModel = character
			elseif myRoot then
				local d = (root.Position - myRoot.Position).Magnitude
				if d < bestDistance then
					best, bestRoot, bestDistance = character, root, d
				end
			end
		end

		if selfModel then
			local joinBy = (selfModel:GetAttribute("DownedJoinBy") :: number?)
				or selfModel:GetAttribute("DownedUntil") :: number
			local rescuer = selfModel:GetAttribute("DownedRescuer") :: string?
			local retry = selfModel:GetAttribute("DownedRetry") == true
			local read = Downed.callout(now, joinBy, rescuer, retry)
			plate.Visible = true
			if rescuer then
				plate.Text = "HOLD ON"
				sub.Text = `{rescuer} has you. Don't let go`
			elseif read.late then
				plate.Text = "CRAWL"
				sub.Text = "Fight it. Pull toward the train"
			else
				plate.Text = `{if retry then "ONE MORE TRY" else "CRAWL"}  {read.seconds}`
				sub.Text = if nearestHelp
					then `{nearestHelp.DisplayName} is {math.round(nearestHelpDistance)} studs away`
					else "Pull toward the train"
			end
			local humanoid = selfModel:FindFirstChildOfClass("Humanoid")
			setCrawl(rescuer == nil and humanoid ~= nil and humanoid.MoveDirection.Magnitude > 0.1)
		else
			plate.Visible = false
			setCrawl(false)
		end

		if best == nil or bestRoot == nil then
			mark.Visible = false
			return
		end
		local model = best :: Model
		local root = bestRoot :: BasePart
		local untilAt = model:GetAttribute("DownedUntil") :: number
		local joinBy = (model:GetAttribute("DownedJoinBy") :: number?) or untilAt
		local read = Downed.callout(
			now,
			joinBy,
			model:GetAttribute("DownedRescuer") :: string?,
			model:GetAttribute("DownedRetry") == true
		)
		local startedAt = (model:GetAttribute("DownedAt") :: number?) or (untilAt - Config.BleedSeconds)
		mark.Visible = true
		place(root)
		away.Text = `{math.round(bestDistance)}`
		-- straight-line arrival only: a hint, never a verdict (the server's path check is the verdict)
		local reachable = read.seconds ~= nil
			and math.max(bestDistance - InjuryConfig.Rescue.Reach, 0) / Tuning.Crew.WalkSpeed
				<= joinBy - now
		away.TextColor3 = if reachable or read.steady then BEACON else DIM
		word.Text = if read.seconds then `{read.word}  {read.seconds}` else read.word
		word.TextColor3 = if read.late then DIM else BEACON
		fill.Size = UDim2.fromScale(math.clamp((joinBy - now) / math.max(joinBy - startedAt, 0.1), 0, 1), 1)
		fill.BackgroundColor3 = if read.late then DIM else BEACON
		-- a flicker, not a pulse: the lamp is failing. Steady while someone pulls; faded once it is too late
		local phase = (os.clock() % Config.Beacon.Pulse) / Config.Beacon.Pulse
		local alpha = if read.late then 0.6 elseif read.steady or phase < 0.5 then 0 else 0.55
		if lens:IsA("ImageLabel") then
			lens.ImageTransparency = alpha
		else
			lens.BackgroundTransparency = alpha
		end
		if not read.late and bestDistance <= Config.Heartbeat.Radius and os.clock() >= nextBeat then
			nextBeat = os.clock() + 60 / Config.Heartbeat.Bpm
			if Registry.AudioController then
				Registry.AudioController.Play("Heartbeat", root.Position, HEART_GAIN)
			end
		end
	end)
end

return Cue

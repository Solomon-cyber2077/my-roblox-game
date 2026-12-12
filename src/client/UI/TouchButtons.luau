--!strict
--[[
	Lays the touch buttons out around Roblox's own jump button (rules in Logic/TouchCluster; checked on real
	screens by `lune run layout`): RUN, LOOK and PING (ContextActionService buttons) at a thumb-sized 60 units,
	and the spot the contextal action button (UI/ActionButton) and the cash-out card (UI/CashOut) read.
	Everything is in screen units (AbsolutePosition), so our UI's scale and the safe area cannot move a
	button onto another.

	  layout()   the cluster's rectangles in AbsolutePosition space
	  apply()    sizes and places RUN, LOOK and PING; Hud calls it whenever the touch controls change
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local TouchCluster = require(ReplicatedStorage.Shared.Logic.TouchCluster)

local TouchButtons = {}

local CAS = { run = "LTO_Sprint", look = "LTO_Glance", ping = "LTO_Ping" }

-- Roblox's jump button where it really is, or where its rules put it before it exists.
local function jumpRect(): TouchCluster.Rect
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local touch = playerGui and playerGui:FindFirstChild("TouchGui")
	local frame = touch and touch:FindFirstChild("TouchControlFrame")
	local jump = frame and frame:FindFirstChild("JumpButton")
	if jump and jump:IsA("GuiObject") and jump.AbsoluteSize.X > 0 then
		local p, s = jump.AbsolutePosition, jump.AbsoluteSize
		return { x = p.X, y = p.Y, w = s.X, h = s.Y }
	end
	local view = Workspace.CurrentCamera.ViewportSize
	local inset = GuiService:GetGuiInset()
	-- AbsolutePosition space starts below the top inset
	return TouchCluster.jump(view.X, view.Y - inset.Y)
end

function TouchButtons.layout(): TouchCluster.Cluster
	return TouchCluster.place(jumpRect())
end

function TouchButtons.apply()
	local cluster = TouchButtons.layout()
	for key, action in CAS do
		-- not bound yet (the HUD places the watch before PING is bound): asking for its button would warn
		if next(ContextActionService:GetBoundActionInfo(action)) == nil then
			continue
		end
		local button = ContextActionService:GetButton(action)
		local parent = button and button.Parent
		if button and parent and parent:IsA("GuiObject") and parent.AbsoluteSize.X > 0 then
			local r = (cluster :: any)[key] :: TouchCluster.Rect
			button.AnchorPoint = Vector2.zero
			button.Size = UDim2.fromOffset(r.w, r.h)
			button.Position =
				UDim2.fromOffset(r.x - parent.AbsolutePosition.X, r.y - parent.AbsolutePosition.Y)
		end
	end
end

-- When each finger went down. A thumb already steering or turning the camera that slides across a button
-- (or a world chip that walks under it) reaches that button's InputBegan too; only a touch that started there
-- is a press (owner, 12-01: walking past the workbench while dragging opened it).
type TouchStart = { time: number, position: Vector3? }
local touchStarts: { [InputObject]: TouchStart } = {}
local frameTime = 1 / 60
RunService.RenderStepped:Connect(function(dt)
	frameTime = frameTime + (math.min(dt, 0.5) - frameTime) * 0.3
end)
UserInputService.InputBegan:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	local start = touchStarts[input]
	if start then
		start.position = start.position or input.Position
	else
		touchStarts[input] = { time = os.clock(), position = input.Position }
	end
end)
UserInputService.InputEnded:Connect(function(input)
	touchStarts[input] = nil
end)

-- Whether this input, arriving at a button's InputBegan, is a fresh press rather than a drag passing over.
-- Mouse and gamepad presses always are.
function TouchButtons.freshPress(input: InputObject): boolean
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return true
	end
	local started = touchStarts[input]
	if started == nil then
		-- the button heard it first, the same frame the finger went down
		touchStarts[input] = { time = os.clock() }
		return true
	end
	-- a slow frame (another player joining, a death, a busy stop) can hold the button's event past
	-- 0.12 s, which threw real presses away on phones (12-08); allow two frames at the current rate
	return os.clock() - started.time < math.max(0.12, 2 * frameTime)
end

-- Billboard buttons report the press in button space. The global event records it in screen space.
function TouchButtons.pressPosition(input: InputObject): Vector3?
	local start = touchStarts[input]
	return if start then start.position else nil
end

-- Whether a screen point (AbsolutePosition space) lies in the thumb zones, where a tap is meant for a control
-- and never for the world: the whole button cluster with the jump button, padded a fingertip all round and run
-- out to the screen's right and bottom edges, and the movement stick's corner. A tap that just misses RUN's
-- edge used the item in hand (owner's phone runs, 12-04 and 12-05), and Roblox does not always report such a
-- tap as a button's.
local FINGER = 36
function TouchButtons.inThumbZone(p: Vector2): boolean
	local c = TouchButtons.layout()
	local rects = { jumpRect(), c.run, c.look, c.ping, c.action, c.bag }
	for _, r in c.belt do
		table.insert(rects, r)
	end
	local left, top = math.huge, math.huge
	for _, r in rects do
		left = math.min(left, r.x)
		top = math.min(top, r.y)
	end
	if p.X >= left - FINGER and p.Y >= top - FINGER then
		return true
	end
	-- the movement stick: Roblox's thumbstick lives in the lower left (the dynamic one anywhere on the left
	-- half's lower part)
	local view = Workspace.CurrentCamera.ViewportSize
	return p.X <= view.X * 0.4 and p.Y >= view.Y * 0.55
end

return TouchButtons

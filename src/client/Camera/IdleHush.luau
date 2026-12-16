--!strict
--[[
	The lobby idle view's soft fade: while the view drifts, the screen's edges darken a little and
	the hall dims and greys a touch, so the quiet reads as a held breath. It comes up slowly
	(Tuning.LobbyIdle.HushIn) and clears fast (HushOut) the moment the idle ends, so input never
	waits on it. Never a fade to black: the hall stays readable and the HUD stays on top.

	Set(on) picks the target; Step(dt) moves towards it and writes the vignette and a grade on the
	camera, both off (Enabled false, gui hidden) at rest. Destroy removes both.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local LobbyIdle = require(Shared.Logic.LobbyIdle)
local Tuning = require(Shared.Config.Tuning)

local Theme = require(script.Parent.Parent.UI.Theme)

local IDLE = Tuning.LobbyIdle

local IdleHush = {}

export type Hush = {
	Set: (self: Hush, on: boolean) -> (),
	Step: (self: Hush, dt: number) -> (),
	Level: (self: Hush) -> number,
	Destroy: (self: Hush) -> (),
}

function IdleHush.new(): Hush
	local target = 0
	local level = 0

	local gui = Instance.new("ScreenGui")
	gui.Name = "IdleHush"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -10 -- under every HUD and menu
	gui.Enabled = false
	local edge = Instance.new("ImageLabel")
	edge.Name = "Edges"
	edge.Size = UDim2.fromScale(1, 1)
	edge.BackgroundTransparency = 1
	edge.Image = Theme.Image.vignette
	edge.ImageColor3 = Color3.new(0, 0, 0)
	edge.ImageTransparency = 1
	edge.Active = false
	edge.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	local grade: ColorCorrectionEffect? = nil

	local hush = {} :: Hush

	function hush:Set(on: boolean)
		target = if on then 1 else 0
	end

	function hush:Level(): number
		return level
	end

	function hush:Step(dt: number)
		if level == target and level == 0 then
			return
		end
		level = LobbyIdle.approach(level, target, IDLE.HushIn, IDLE.HushOut, dt)
		-- eased, so it settles in and out rather than ramping at a constant rate
		local s = level * level * (3 - 2 * level)
		local camera = Workspace.CurrentCamera
		if camera and (grade == nil or (grade :: ColorCorrectionEffect).Parent ~= camera) then
			local g = Instance.new("ColorCorrectionEffect")
			g.Name = "IdleHush"
			g.Enabled = false
			g.Parent = camera
			grade = g
		end
		local on = s > 0.002
		gui.Enabled = on
		edge.ImageTransparency = 1 - IDLE.HushVignette * s
		if grade then
			grade.Enabled = on
			grade.Brightness = -IDLE.HushDim * s
			grade.Saturation = -IDLE.HushDesaturate * s
		end
	end

	function hush:Destroy()
		gui:Destroy()
		if grade then
			grade:Destroy()
		end
	end

	return hush
end

return IdleHush

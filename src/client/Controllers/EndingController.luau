--!strict
--[[
	A line's end (Config/Endings.Tiers, Logic/Endings): when the crew's run ends a Victory, the train's
	presentation is independent of the regular run card.

	  First Line  the lamps warm to amber (about 2600 K) and the whistle blows
	  Short Line  the lamps come up car by car, two crows of the whistle, smoke from the chimney
	  Long Line   brakes, buffers, the firebox door, the safety valve lifting with the drain cocks,
	              the whistle twice and the long whistle, the lamps swelling deepest

	Only lamp light and machine sounds; the screen gets a warm cast (a ColorCorrection) that eases in
	with the lamps. It costs the same on every graphics setting (a few light values and one effect),
	so Quality, Balanced and Performance share it. Everything goes back when the hall comes up.
	Off with Config/Endings.Tiers.Enabled.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Endings = require(ReplicatedStorage.Shared.Config.Endings)
local EndingLogic = require(ReplicatedStorage.Shared.Logic.Endings)

local Registry = require(script.Parent.Parent.Registry)
local Session = require(script.Parent.Parent.Session)

local EndingController = {}

local generation = 0
local playedFor: string? = nil
local warmth: ColorCorrectionEffect? = nil

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function clear()
	generation += 1
	local visuals = Registry.TrainVisualsController
	if visuals then
		visuals.EndingGlow(nil)
	end
	local effect = warmth
	warmth = nil
	if effect then
		local fade = TweenService:Create(
			effect,
			TweenInfo.new(0.8),
			{ TintColor = Color3.new(1, 1, 1), Brightness = 0 }
		)
		fade.Completed:Connect(function()
			effect:Destroy()
		end)
		fade:Play()
	end
end

local function swell(light: Endings.Light)
	local visuals = Registry.TrainVisualsController
	if visuals then
		visuals.EndingGlow(light)
	end
	local effect = warmth or Instance.new("ColorCorrectionEffect")
	effect.Name = "EndingWarmth"
	effect.Parent = Lighting
	warmth = effect
	TweenService:Create(
		effect,
		TweenInfo.new(light.rise + light.sweep, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ TintColor = rgb(light.tint), Brightness = light.brightness }
	):Play()
end

local function play(tier: EndingLogic.Tier)
	clear()
	local mine = generation
	local light = EndingLogic.light(tier)
	for _, beat in EndingLogic.beats(tier) do
		task.delay(beat.at, function()
			if generation ~= mine then
				return
			end
			if beat.cue and Registry.AudioController then
				Registry.AudioController.Play(beat.cue)
			end
			if beat.light then
				swell(light)
			end
			local visuals = Registry.TrainVisualsController
			if visuals and beat.puff then
				visuals.Puff(beat.puff)
			end
			if visuals and beat.valves then
				visuals.BlowValves(14)
			end
		end)
	end
end

function EndingController.Init() end

function EndingController.Start()
	local State = Registry.StateController
	State.Observe("public", { "run", "phase" }, function(phase)
		if phase == "RunEnd" then
			if not Endings.Tiers.Enabled or not Session.isMember() then
				return
			end
			-- the outcome is set in the same flush as the phase; read it once that has landed
			task.delay(0.25, function()
				local runId = State.Get({ "run", "runId" })
				local tier: EndingLogic.Tier? = EndingLogic.tier(
					State.Get({ "run", "outcome" }),
					State.Get({ "run", "stopCount" })
				) :: any
				if tier and playedFor ~= runId and State.Get({ "run", "phase" }) == "RunEnd" then
					playedFor = runId
					play(tier)
				end
			end)
		elseif warmth or phase == "Lobby" then
			clear()
		end
	end)
end

-- Studio check: play a tier's ending now, wherever the camera is ("First", "Short" or "Long").
function EndingController.Preview(tier: string)
	if Endings.Tiers.Beats[tier] then
		play(tier :: any)
	end
end

return EndingController

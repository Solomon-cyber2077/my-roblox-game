--!strict
--[[
	The rules of a grab (Config/Grabs), pure so the server and the specs agree.

	The victim breaks free with skill checks (Logic/SkillCheck) before the grab's clock runs
	out. Damage comes in bites on the grab's rhythm, the first one bite after the snatch has
	settled, each worth dps * bite (capped at MaxBiteShare of MaxHealth), where
	dps = hollowDamage * DpsShare * the kind's crush (Difficulty.GrabDamage). Bites never take
	the last BiteFloor of health: only the clock running out (the finish) kills, so no grab
	kills before the victim has had the checks to act on.
]]

local Shared = script.Parent.Parent
local Difficulty = require(Shared.Config.Difficulty)
local Grabs = require(Shared.Config.Grabs)
local Tuning = require(Shared.Config.Tuning)
local Rng = require(Shared.Util.Rng)
local Types = require(Shared.Types)

type Params = Types.HazardParams

export type Kind = { grip: number, crush: number }

local G = Tuning.Grab
local D = Difficulty.GrabDamage

local Grab = {}

function Grab.kind(name: string): Kind
	local def = (Tuning.HollowKinds :: any)[name]
	return if def then def else Tuning.HollowKinds.Stalker
end

Grab.BiteFloor = 1 -- health a bite always leaves: only the grab's finish kills

-- Which ways a Hollow may face to take hold, in degrees from straight at its prey, nearest first. A hold keeps
-- its victim 3 to 7 studs ahead, so prey standing against a wall can only be held to one side of it.
Grab.Turns = table.freeze({ 0, 45, -45, 90, -90, 135, -135, 180 })

function Grab.dps(params: Params, kind: Kind): number
	return params.hollowDamage * D.DpsShare * kind.crush
end

-- How many bites land between `from` and `to` seconds into the hold (from < t <= to).
function Grab.bitesBetween(def: Grabs.Def, from: number, to: number): number
	local function count(t: number): number
		if t < G.Settle then
			return 0
		end
		return math.floor((t - G.Settle) / def.bite + 1e-9)
	end
	return math.max(count(to) - count(from), 0)
end

-- One bite, never more than MaxBiteShare of a full-health crew member: no single hit kills.
function Grab.bite(def: Grabs.Def, params: Params, kind: Kind): number
	local dps = if def.pin then params.hollowDamage * D.PinDpsShare else Grab.dps(params, kind)
	return math.min(dps * def.bite, D.MaxBiteShare * Tuning.Crew.MaxHealth)
end

-- The share of `damage` a bite may deal to someone at `health` before the grab's finish.
function Grab.survivable(damage: number, health: number): number
	return math.clamp(damage, 0, math.max(health - Grab.BiteFloor, 0))
end

-- Damage of the bites that land between `from` and `to` seconds into the hold.
function Grab.damage(def: Grabs.Def, params: Params, kind: Kind, from: number, to: number): number
	return Grab.bitesBetween(def, from, to) * Grab.bite(def, params, kind)
end

--[[
	The rhythm of a hold, for the bodies that act it out (the client's Animation modules):
	1 the instant a bite lands, easing off, then tensing again before the next one.
]]
function Grab.squeeze(def: Grabs.Def, t: number): number
	if t < G.Settle then
		return 0
	end
	local u = ((t - G.Settle) % def.bite) / def.bite
	local tense = math.clamp((u - 0.8) / 0.2, 0, 1)
	return math.max(math.exp(-u * 7), tense * tense * (3 - 2 * tense) * 0.55)
end

-- The kind's grabs in the order this Hollow tries them: each one has a favourite.
-- A kind with a pin (the Brute) uses only its pins.
-- The Ember Watcher's pin stage from the moment he pinned you (server time): when the check starts to fade and
-- when it is gone (the death begins then).
function Grab.pinStage(pinnedAt: number): (number, number)
	local P = Tuning.Grab.PinStage
	local from = pinnedAt + P.FadeDelay
	return from, from + P.FadeSeconds
end

-- How faded the check is at `now`: 0 clear, 1 gone.
function Grab.pinFade(now: number, from: number, to: number): number
	if to <= from then
		return if now >= to then 1 else 0
	end
	return math.clamp((now - from) / (to - from), 0, 1)
end

function Grab.order(kindName: string, seed: number): { Grabs.Def }
	local list = {}
	for _, def in Grabs.Kinds[kindName] or Grabs.Kinds.Stalker do
		if not def.reach then -- a reach-in is the opening rule's, never an ordinary strike's
			table.insert(list, def)
		end
	end
	local opening = {}
	for _, def in list do
		if def.opens then
			table.insert(opening, def)
		end
	end
	if #opening > 0 then
		-- the Ember Watcher opens with his lift; under a low roof, where there is no room to lift, his pin instead
		for _, def in list do
			if def.pin then
				table.insert(opening, def)
			end
		end
		return opening
	end
	local pins = {}
	for _, def in list do
		if def.pin then
			table.insert(pins, def)
		end
	end
	if #pins > 0 then
		list = pins
	end
	return Rng.new(Rng.derive(seed, "grab")):shuffle(list)
end

-- How shut the screen's tunnel is (0 open, 1 shut) `t` seconds after dying in a grip
-- (UI/Trauma): it closes, holds while the elimination card is up, then opens again and stays open.
function Grab.deathTunnel(t: number): number
	local T = Tuning.Trauma
	if t <= 0 then
		return 0
	elseif t < T.DeathShutSeconds then
		return t / T.DeathShutSeconds
	elseif t <= T.DeathHoldSeconds then
		return 1
	end
	local u = math.clamp((t - T.DeathHoldSeconds) / T.DeathOpenSeconds, 0, 1)
	return 1 - u * u * (3 - 2 * u)
end

return table.freeze(Grab)

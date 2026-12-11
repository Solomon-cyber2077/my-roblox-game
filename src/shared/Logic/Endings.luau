--!strict
--[[
	Which line's-end ending plays and what it holds (Config/Endings). Pure.

	  tier(outcome, stopCount)   "First" | "Short" | "Long" for a Victory on that line, else nil
	                             (a wipe, a breakdown or a cash-out has no line's-end ending)
	  countsAsVictory(route)     whether a line's end is entered as a victory (the First Line's is not:
	                             it is stats.firstLines, so Last Stop Gold stays with the 5 and 10)
	  beats(tier)                the ending's beats in time order (Config/Endings.Tiers.Beats)
	  light(tier)                the lamps' swell
	  cardDelay(tier)            seconds the run ticket waits; 0 with no tier or the switch off
	  keepsake(tier)             the run ticket's line for whoever made it to the end
	  cues(tier)                 the set of sound cues the ending uses
	  lampAt(light, t, order)    0..1, how far the lamp `order` (0 front car .. 1 last car) has swelled
	                             `t` seconds after the light beat
]]

local Shared = script.Parent.Parent
local Endings = require(Shared.Config.Endings)
local Routes = require(script.Parent.Routes)

export type Tier = Endings.Tier

local EndingLogic = {}

EndingLogic.Order = table.freeze({ "First", "Short", "Long" } :: { Tier })

function EndingLogic.tier(outcome: string?, stopCount: number?): Tier?
	if outcome ~= "Victory" then
		return nil
	end
	return Routes.of(stopCount)
end

function EndingLogic.countsAsVictory(route: string?): boolean
	return route ~= "First"
end

function EndingLogic.beats(tier: Tier): { Endings.Beat }
	local list = table.clone(Endings.Tiers.Beats[tier])
	table.sort(list, function(a: Endings.Beat, b: Endings.Beat)
		return a.at < b.at
	end)
	return list
end

function EndingLogic.light(tier: Tier): Endings.Light
	return Endings.Tiers.Light[tier]
end

function EndingLogic.cardDelay(tier: Tier?, enabled: boolean?): number
	local on = if enabled == nil then Endings.Tiers.Enabled else enabled
	if not on or tier == nil then
		return 0
	end
	return Endings.Tiers.CardDelay[tier]
end

function EndingLogic.keepsake(tier: Tier?, enabled: boolean?): string?
	local on = if enabled == nil then Endings.Tiers.Enabled else enabled
	if not on or tier == nil then
		return nil
	end
	return Endings.Tiers.Keepsake[tier]
end

function EndingLogic.cues(tier: Tier): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, beat in Endings.Tiers.Beats[tier] do
		if beat.cue then
			out[beat.cue] = true
		end
	end
	return out
end

function EndingLogic.lampAt(light: Endings.Light, t: number, order: number): number
	local start = light.sweep * math.clamp(order, 0, 1)
	if t <= start then
		return 0
	end
	if light.rise <= 0 then
		return 1
	end
	local x = math.clamp((t - start) / light.rise, 0, 1)
	return x * x * (3 - 2 * x) -- eased: a lamp turned up by hand, not snapped on
end

return table.freeze(EndingLogic)

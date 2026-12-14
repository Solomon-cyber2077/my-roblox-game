--!strict
--[[
	EmberDirector: when the Ember Watcher (code id "Brute") may come, and when he or another Hollow may start
	a chase (design 2026-12-10: "As common as the Stalker";
	"never two hunters closing on one player; one chase at a time"). Pure rules; HollowService asks them.
	Numbers: Config/EmberWatcher Director. With Director.Enabled off, the old rule holds: benched, and only
	the late return (Logic/ReachIn.returns) brings him.

	rolls(ctx)        whether the kind roll may give him at this stop
	weight(...)       his weight in that roll: the Stalker's
	mayChase(me, all) whether `me` may start or keep a chase, given every other Hollow's chase
]]

local Shared = script.Parent.Parent
local EmberWatcher = require(Shared.Config.EmberWatcher)
local MathX = require(Shared.Util.MathX)

local EmberDirector = {}

export type RollContext = {
	tutorial: number?, -- the crew's tutorial tier (1..3), nil or 0 past it
	stop: number?, -- the stop number of this run
	alive: number, -- Ember Watchers already at the stop (asleep or awake)
}

export type Chaser = {
	kind: string,
	chasing: boolean, -- Hunt, Windup or Grab
}

local function director()
	return EmberWatcher.Director
end

function EmberDirector.enabled(): boolean
	return director().Enabled == true
end

-- Whether the roll may give the Ember Watcher here: never during the first run's planned Stalker lessons
-- (tier 1, stops below FirstRunFrom), and never more than MaxAlive at one stop.
function EmberDirector.rolls(ctx: RollContext): boolean
	local d = director()
	if not d.Enabled then
		return false
	end
	if ctx.tutorial == 1 and (ctx.stop or 1) < d.FirstRunFrom then
		return false
	end
	return ctx.alive < d.MaxAlive
end

-- His weight in the kind roll: the Stalker's own at this difficulty ("as common as the Stalker").
function EmberDirector.weight(stalkerPair: { number }, difficulty: number): number
	return MathX.lerp(stalkerPair[1], stalkerPair[2], math.clamp(difficulty, 0, 1)) * director().Share
end

--[[
	Whether `me` may chase. A chase already running is never cut short. Whenever the Ember Watcher is part of
	it, one chase at a time: he starts none while another Hollow chases, and none starts while he chases (so
	never two hunters close on one player). Chases between Stalkers alone keep their old rules.
]]
function EmberDirector.mayChase(me: Chaser, others: { Chaser }): boolean
	if not director().Enabled or me.chasing then
		return true
	end
	for _, other in others do
		if other.chasing then
			if me.kind == "Brute" or other.kind == "Brute" then
				return false
			end
		end
	end
	return true
end

return table.freeze(EmberDirector)

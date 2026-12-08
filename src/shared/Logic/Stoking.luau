--!strict
--[[
	Firing by hand (Config/Stoking). Pure: Services/TrainService keeps one Fire per leg, feeds it each
	shovelful with the time, and takes the coal saved off the leg's cost.

	  on        the switch
	  newFire   a leg's fresh fire: nothing on it yet
	  shovel    one shovelful at `now`: Taken (the fire was ready), Early (the last one has not burned
	            down: nothing changes, and it does not restart the wait) or Full (the leg's limit is
	            reached). One fire for the whole crew, so a bigger crew never lands more
	  saving    coal one taken shovelful saves on a leg planned at `base`, never more than `left` to burn
	  most      the most a leg can save, as a share of its cost
	  fits      taken shovelfuls a crew can land in a cruise of `seconds`, starting at once
]]

local Shared = script.Parent.Parent
local Config = require(Shared.Config.Stoking)

export type Fire = { lastAt: number?, taken: number }
export type Result = "Taken" | "Early" | "Full"

local Stoking = {}

function Stoking.on(): boolean
	return Config.Enabled
end

function Stoking.newFire(): Fire
	return { lastAt = nil, taken = 0 }
end

function Stoking.shovel(fire: Fire, now: number): (Fire, Result)
	if fire.taken >= Config.MaxShovels then
		return fire, "Full"
	end
	if fire.lastAt ~= nil and now - fire.lastAt < Config.GapSeconds then
		return fire, "Early"
	end
	return { lastAt = now, taken = fire.taken + 1 }, "Taken"
end

function Stoking.saving(base: number, left: number): number
	return math.clamp(base * Config.SavingPerShovel, 0, math.max(left, 0))
end

function Stoking.most(): number
	return Config.MaxShovels * Config.SavingPerShovel
end

function Stoking.fits(seconds: number): number
	if seconds < 0 then
		return 0
	end
	return math.min(Config.MaxShovels, math.floor(seconds / Config.GapSeconds) + 1)
end

return Stoking

--!strict
--[[
	Firing by hand (Config/Stoking). Pure: Services/TrainService keeps one Fire per leg, feeds it each
	shovelful with the time, and takes the coal saved off the leg's cost; clients draw the fire from the
	last shovelful's time and kind (look).

	  on        the switch
	  newFire   a leg's fresh fire: nothing on it yet, ready
	  shovel    one shovelful at `now`:
	              Clean      the fire was ready: taken in full
	              Hot        the fire was settling: taken, at HotShare
	              Smothered  the fire was still roaring: nothing saved, it smokes for SmotherSeconds
	              Damped     it is already smothered: only a scrape (one smother per wait, so nobody can keep
	                         the crew's fire down)
	            Also returns whether it saves coal: past the leg's MaxShovels the fire still roars, settles
	            and smothers the same way, but nothing more is saved (the rest of the cruise is a pastime).
	            One fire for the whole crew, so a bigger crew never lands more
	  share     the share of a full shovelful a result saves
	  saving    coal a shovelful of `share` saves on a leg planned at `base`, never more than `left` to burn
	  look      the fire `since` seconds after a shovelful of `kind`: glow -1..1 (above 0 roaring up, below
	            0 smothered dark, 0 the steady fire) and smoke 0..1
	  aim       a shovelful's result after where it landed: a ready fire's coal off the thin bed is only Hot
	  nextThin  the bed that burns thin next (1..Beds), never the one just fed; `roll` is 0..1
	  most      the most a leg can save, as a share of its cost
	  fits      full shovelfuls a crew can land in a cruise of `seconds`, starting at once
]]

local Shared = script.Parent.Parent
local Config = require(Shared.Config.Stoking)

export type Kind = "Burn" | "Smother"
export type Fire = { lastAt: number?, kind: Kind?, taken: number }
export type Result = "Clean" | "Hot" | "Smothered" | "Damped"

local Stoking = {}

function Stoking.on(): boolean
	return Config.Enabled
end

function Stoking.newFire(): Fire
	return { lastAt = nil, kind = nil, taken = 0 }
end

function Stoking.shovel(fire: Fire, now: number): (Fire, Result, boolean)
	local open = fire.taken < Config.MaxShovels
	local taken = if open then fire.taken + 1 else fire.taken
	local since = if fire.lastAt then now - fire.lastAt else math.huge
	local wait = if fire.kind == "Smother" then Config.SmotherSeconds else Config.GapSeconds
	if since >= wait then
		return { lastAt = now, kind = "Burn", taken = taken }, "Clean", open
	end
	if fire.kind == "Smother" then
		return fire, "Damped", false
	end
	if since >= Config.SettleSeconds then
		return { lastAt = now, kind = "Burn", taken = taken }, "Hot", open
	end
	return { lastAt = now, kind = "Smother", taken = fire.taken }, "Smothered", false
end

function Stoking.aim(result: Result, onThin: boolean): Result
	if result == "Clean" and not onThin then
		return "Hot"
	end
	return result
end

function Stoking.nextThin(previous: number?, roll: number): number
	local beds = Config.Stance.Beds
	if previous == nil or beds < 2 then
		return math.clamp(math.floor(roll * beds) + 1, 1, beds)
	end
	local pick = math.clamp(math.floor(roll * (beds - 1)) + 1, 1, beds - 1)
	return if pick >= previous then pick + 1 else pick
end

function Stoking.share(result: Result): number
	if result == "Clean" then
		return 1
	elseif result == "Hot" then
		return Config.HotShare
	end
	return 0
end

function Stoking.saving(base: number, left: number, share: number?): number
	return math.clamp(base * Config.SavingPerShovel * (share or 1), 0, math.max(left, 0))
end

function Stoking.look(since: number, kind: Kind?): (number, number)
	local gap, settle = Config.GapSeconds, Config.SettleSeconds
	if kind == "Smother" then
		if since < 0 or since >= Config.SmotherSeconds then
			return 0, 0
		end
		local left = 1 - since / Config.SmotherSeconds
		return -left, left
	end
	if kind == nil or since < 0 or since >= gap then
		return 0, 0
	end
	-- roaring holds high, then drops a clear step into the settling burn that fades to the steady fire
	if since < settle then
		return 1 - 0.35 * since / settle, 0
	end
	return 0.4 * (1 - (since - settle) / (gap - settle)), 0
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

--!strict
--[[
	The run state machine as data and pure functions. RunDirector owns the
	clock and the side effects; this module owns the rules.

	Timer expiry:  RunRules.next(phase, ctx)
	Every tick:    RunRules.guard(phase, ctx) may override the phase.
]]

local Shared = script.Parent.Parent
local Tuning = require(Shared.Config.Tuning)
local Types = require(Shared.Types)

type Phase = Types.Phase
type Outcome = Types.Outcome

export type Context = {
	nextStop: number, -- the stop the train is heading to or standing at (1..stopCount)
	stopCount: number,
	readyCount: number,
	lobbyCount: number,
	crewAlive: number,
	integrity: number,
	playerCount: number,
	cruiseSeconds: number,
	dwellSeconds: number,
	chaseSeconds: number,
	holdCountdown: boolean?, -- an AGAIN crew is still readying (Logic/Again): the hall waits
	firstJunction: boolean?, -- a first run's first junction: Run.FirstJunctionSeconds
	intro: boolean?, -- the tutorial ride: it leaves as soon as the player is aboard, with no vote
}

local RUN_PHASES: { [Phase]: boolean } = {
	Boarding = true,
	Junction = true,
	Cruise = true,
	Arrival = true,
	Dwell = true,
	LastCall = true,
	Departure = true,
}

local RunRules = {}

RunRules.Phases = table.freeze({
	"Lobby",
	"Countdown",
	"Boarding",
	"Junction",
	"Cruise",
	"Arrival",
	"Dwell",
	"LastCall",
	"Departure",
	"RunEnd",
} :: { Phase })

function RunRules.isRunPhase(phase: Phase): boolean
	return RUN_PHASES[phase] == true
end

function RunRules.isTravel(phase: Phase): boolean
	return phase == "Junction" or phase == "Cruise"
end

-- The train is running between stops: the only time the hull drains and steam leaks burst.
-- Not the Junction: the crew is still voting there, whatever the scenery is doing.
function RunRules.hullDrains(phase: Phase): boolean
	return phase == "Cruise"
end

-- Doors open, loot live, hazards running.
function RunRules.isStationOpen(phase: Phase): boolean
	return phase == "Dwell" or phase == "LastCall" or phase == "Departure"
end

-- The train is heading to, standing at or leaving the route's last stop: leaving it ends the run.
function RunRules.isFinalStop(ctx: Context): boolean
	return ctx.nextStop >= ctx.stopCount
end

-- Ready is per player: one ready player is a crew of their own (LobbyService.TakeCrew takes
-- only the ready), so a single Ready starts the countdown however many others are in the hall.
function RunRules.requiredReady(_lobbyCount: number): number
	return 1
end

--[[
	Departure opens with the Last Call grace: the whistle has blown at T-0 (run.station.departAt) but
	the station stays docked until run.station.lastCallEndsAt; then it moves and the chase window runs.
]]
function RunRules.graceSeconds(): number
	local grace = Tuning.LastCallGrace
	return if grace.Enabled then grace.Seconds else 0
end

-- Inside Departure: true once the grace is over (or there is none) and the station is moving.
function RunRules.hasDeparted(lastCallEndsAt: number?, now: number): boolean
	return lastCallEndsAt == nil or now >= lastCallEndsAt
end

-- True when someone other than `self` is still alive in the run (aboard, afield or straggling),
-- so a grabbed player has a crewmate who could pull them free.
function RunRules.hasLivingCrewmate(crew: { [string]: { status: string } }, self: string): boolean
	for key, entry in crew do
		local status = entry.status
		if key ~= self and (status == "Aboard" or status == "Afield" or status == "Straggler") then
			return true
		end
	end
	return false
end

-- The crew who were not aboard at T-0 (`missing`) but are aboard when the stop resolves.
function RunRules.closeCalls<K>(missing: { [K]: boolean }, aboard: { [K]: boolean }): { K }
	local out: { K } = {}
	for key in missing do
		if aboard[key] then
			table.insert(out, key)
		end
	end
	return out
end

function RunRules.duration(phase: Phase, ctx: Context): number?
	local run = Tuning.Run
	if phase == "Countdown" then
		return run.CountdownSeconds
	elseif phase == "Boarding" then
		return if ctx.intro then run.Intro.BoardingSeconds or run.BoardingSeconds else run.BoardingSeconds
	elseif phase == "Junction" then
		if ctx.intro then
			return run.Intro.JunctionSeconds or run.FirstJunctionSeconds
		end
		return if ctx.firstJunction then run.FirstJunctionSeconds else run.JunctionSeconds
	elseif phase == "Cruise" then
		return ctx.cruiseSeconds
	elseif phase == "Arrival" then
		return run.ArrivalSeconds
	elseif phase == "Dwell" then
		return math.max(ctx.dwellSeconds - run.LastCallSeconds, 1)
	elseif phase == "LastCall" then
		return run.LastCallSeconds
	elseif phase == "Departure" then
		return RunRules.graceSeconds() + ctx.chaseSeconds
	elseif phase == "RunEnd" then
		return run.RunEndSeconds
	end
	return nil
end

function RunRules.next(phase: Phase, ctx: Context): Phase
	if phase == "Countdown" then
		return "Boarding"
	elseif phase == "Boarding" then
		return "Junction"
	elseif phase == "Junction" then
		return "Cruise"
	elseif phase == "Cruise" then
		return "Arrival"
	elseif phase == "Arrival" then
		return "Dwell"
	elseif phase == "Dwell" then
		return "LastCall"
	elseif phase == "LastCall" then
		return "Departure"
	elseif phase == "Departure" then
		-- the last stop ends the run: the haul is paid and the crew goes back to the hall
		return if RunRules.isFinalStop(ctx) then "RunEnd" else "Junction"
	end
	return "Lobby"
end

function RunRules.guard(phase: Phase, ctx: Context): (Phase?, Outcome?)
	if ctx.playerCount == 0 then
		return if phase ~= "Lobby" then "Lobby" else nil, nil
	end
	if RunRules.isRunPhase(phase) and phase ~= "Boarding" then
		if ctx.crewAlive <= 0 then
			return "RunEnd", "Wiped"
		end
		if ctx.integrity <= 0 then
			return "RunEnd", "Derailed"
		end
	end
	if
		phase == "Lobby"
		and ctx.lobbyCount > 0
		and ctx.readyCount >= RunRules.requiredReady(ctx.lobbyCount)
		and not ctx.holdCountdown
	then
		return "Countdown", nil
	end
	if phase == "Countdown" and ctx.readyCount < RunRules.requiredReady(ctx.lobbyCount) then
		return "Lobby", nil
	end
	return nil, nil
end

return table.freeze(RunRules)

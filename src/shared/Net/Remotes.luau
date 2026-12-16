--!strict
--[[
	The networking contract. Every RemoteEvent the game uses is declared here,
	once, with its direction, argument checks and per-player rate limit.
	NetService (server) builds the instances from this table; NetClient
	(client) looks them up by the same names.

	Argument kinds:
	  boolean   true or false
	  slot      integer 1..12
	  option    integer 1..3
	  id        string of 1..48 letters, digits or underscores
	  tier      integer 1..Difficulty.RunTier.Max
	  check     integer 1..1e6, a skill check's id (Logic/SkillCheck)
	  time      a finite number of seconds 0..1e10 (a server-clock instant the client claims)
	  order     a list of up to 32 integers 1..32 (a backpack's new order; CarryPriority checks it)
	  revision  integer 0..1e9 (the backpack revision the client saw)
	  beat      integer 1..3, a rescue beat (Logic/Rescue)
	  device    nil or a short word (Logic/Telemetry.device reads anything unlisted as unknown)
	  reading   a finite number 0..1e6 (a client's own measurement, used only for telemetry)
]]

local Tuning = require(script.Parent.Parent.Config.Tuning)
local Difficulty = require(script.Parent.Parent.Config.Difficulty)

export type ArgKind = string -- "boolean" | "slot" | "option" | "id"

export type RemoteDef = {
	direction: "ToServer" | "ToClient",
	args: { ArgKind },
	rate: number, -- tokens refilled per second
	burst: number, -- bucket size
}

local Remotes: { [string]: RemoteDef } = {
	-- Client to server intents
	-- asks for a state snapshot; carries the client's device once (Services/TelemetryService)
	ClientReady = { direction = "ToServer", args = { "device" }, rate = 1, burst = 2 },
	-- the client health report: fps, worst second's fps, memory MB, load seconds (0 after the first)
	ClientHealth = {
		direction = "ToServer",
		args = { "reading", "reading", "reading", "reading" },
		rate = 1 / 20,
		burst = 2,
	},
	-- warning sounds this client played at the stop that just left: bells, whistles, Hollows heard
	-- breathing (telemetry only; Services/TelemetryService caps and dedupes it)
	StopCues = {
		direction = "ToServer",
		args = { "reading", "reading", "reading" },
		rate = 1 / 15,
		burst = 2,
	},
	-- a screen or camera this client opened (telemetry only; Config/Telemetry ClientFeatures)
	FeatureSeen = { direction = "ToServer", args = { "id" }, rate = 1, burst = 6 },
	-- something this client saw or did that the server can't see: a prompt shown, a sign on screen, a shop
	-- item looked at, chat count, a script error (telemetry only; Logic/Signals ClientKinds)
	Seen = { direction = "ToServer", args = { "id", "id", "reading" }, rate = 3, burst = 30 },
	-- the run card's "good run?": true yes, false no (telemetry only; once per player per run)
	RateRun = { direction = "ToServer", args = { "boolean" }, rate = 1, burst = 2 },
	-- a step on the way onto a train (telemetry only; Config/Telemetry BoardSteps)
	BoardStep = { direction = "ToServer", args = { "id" }, rate = 1, burst = 6 },
	-- the tutorial ride's welcome card: true RIDE ALONG, false SKIP (Services/TutorialService)
	TutorialChoice = { direction = "ToServer", args = { "boolean" }, rate = 2, burst = 2 },
	-- this client's input over the last window: camera degrees turned, jumps, taps/clicks, keys, seconds
	-- the window was out of focus (telemetry only; Controllers/InputController)
	InputSummary = {
		direction = "ToServer",
		args = { "reading", "reading", "reading", "reading", "reading" },
		rate = 1 / 8,
		burst = 2,
	},
	SetReady = { direction = "ToServer", args = { "boolean" }, rate = 4, burst = 4 },
	-- the run card: true AGAIN (ready the same crew), false DEPOT (stay unready); Logic/Again
	Again = { direction = "ToServer", args = { "boolean" }, rate = 4, burst = 4 },
	-- the hall's line vote: "Short" or "Long" (Logic/Routes); ignored while a new Hand fixes it
	VoteLine = { direction = "ToServer", args = { "id" }, rate = 4, burst = 4 },
	-- the co-op ping (V, gamepad Y, the touch PING): no payload; one every 3 s (Design step 7)
	Ping = { direction = "ToServer", args = {}, rate = 1 / 3, burst = 1 },
	-- firing from the stance at the fire-hole (Config/Stoking.Stance): where in the grate to throw, and
	-- stepping back
	StokeThrow = { direction = "ToServer", args = { "option" }, rate = 1, burst = 2 },
	StokeLeave = { direction = "ToServer", args = {}, rate = 2, burst = 2 },
	-- an INVITE button opened Roblox's invite prompt: "depot" or "runcard" (telemetry only)
	Invited = { direction = "ToServer", args = { "id" }, rate = 2, burst = 3 },
	-- a tutorial prompt was shown: saved, so it never shows again (TutorialService; Config/Tutorial Prompts)
	HintSeen = { direction = "ToServer", args = { "id" }, rate = 2, burst = 4 },
	SetRunTier = { direction = "ToServer", args = { "tier" }, rate = 4, burst = 4 }, -- host only
	CastVote = { direction = "ToServer", args = { "option" }, rate = 4, burst = 4 },
	-- the stop-five cash-out: no payload, the server checks the offer (Logic/CashOut)
	CashOut = { direction = "ToServer", args = {}, rate = 1, burst = 2 },
	UseItem = { direction = "ToServer", args = { "slot" }, rate = 6, burst = 6 },
	UseGrabFlashbulb = { direction = "ToServer", args = {}, rate = 6, burst = 2 },
	DropItem = { direction = "ToServer", args = { "slot" }, rate = 6, burst = 6 },
	BuyUpgrade = { direction = "ToServer", args = { "id" }, rate = 3, burst = 3 },
	RepairHull = { direction = "ToServer", args = {}, rate = 3, burst = 3 }, -- Workbench "Repair hull"
	ShopPurchase = { direction = "ToServer", args = { "id" }, rate = 2, burst = 3 },
	SetSetting = { direction = "ToServer", args = { "id", "id" }, rate = 4, burst = 4 },
	ShopEquip = { direction = "ToServer", args = { "id" }, rate = 4, burst = 4 },
	EquipTitle = { direction = "ToServer", args = { "id" }, rate = 4, burst = 4 },
	TitleSeen = { direction = "ToServer", args = { "id" }, rate = 6, burst = 9 },
	-- the Outfitter's Roblox Plus button: the server shows Roblox's own subscription prompt (ShopService)
	PlusPrompt = { direction = "ToServer", args = {}, rate = 0.2, burst = 1 },
	-- a Plus member's Robux gift: the receiver's user id and an index into Cosmetics.GiftAmounts;
	-- the server shows Roblox's own transfer prompt (ShopService)
	GiftRobux = { direction = "ToServer", args = { "id", "slot" }, rate = 0.2, burst = 1 },
	Grasp = {
		direction = "ToServer",
		args = {},
		rate = Tuning.Grasp.AttemptRate,
		burst = Tuning.Grasp.AttemptBurst,
	},
	JoinInProgress = { direction = "ToServer", args = {}, rate = 1, burst = 1 },
	-- the hall panel's RIDE ALONE while another crew's run holds the hall: an empty car leaves at once
	RideSolo = { direction = "ToServer", args = {}, rate = 1, burst = 1 },
	-- NEXT TRAIN on the spectator bar: an eliminated crew member leaves the run for a public Depot Hall
	NextTrain = { direction = "ToServer", args = {}, rate = 1, burst = 1 },
	-- One press while a Hollow holds you. The client sends the start and duration of its press
	-- window in server time. The server bounds the window and judges the result (Logic/SkillCheck).
	SkillCheck = { direction = "ToServer", args = { "check", "time", "reading" }, rate = 10, burst = 10 },
	-- boiler strain (TrainService.StrainBegin): one press on the timing check at the firebox, with the server time seen
	BoilerPress = { direction = "ToServer", args = { "check", "time" }, rate = 6, burst = 6 },
	-- the crew chest in the stores car: stow a backpack slot's consumable, or take one by item id
	ChestStow = { direction = "ToServer", args = { "slot" }, rate = 6, burst = 6 },
	ChestTake = { direction = "ToServer", args = { "id" }, rate = 6, burst = 6 },
	-- a walk-up errand: the Hand answered the bubble over a resident (WalkUpService checks it was theirs)
	WalkUpReply = { direction = "ToServer", args = {}, rate = 2, burst = 2 },
	-- limb loss (Config/Injury): the backpack's priority order, and a rescuer's beat press
	ReorderItems = { direction = "ToServer", args = { "order", "revision" }, rate = 4, burst = 4 },
	Rescue = { direction = "ToServer", args = { "check", "beat", "time" }, rate = 8, burst = 6 },
	-- a Downed victim starting or stopping their crawl against the drag
	DownedCrawl = { direction = "ToServer", args = { "boolean" }, rate = 6, burst = 6 },

	-- Server to client
	Snapshot = { direction = "ToClient", args = {}, rate = 0, burst = 0 },
	Patch = { direction = "ToClient", args = {}, rate = 0, burst = 0 },
	Fx = { direction = "ToClient", args = {}, rate = 0, burst = 0 },
	Notify = { direction = "ToClient", args = {}, rate = 0, burst = 0 },
	Dialogue = { direction = "ToClient", args = {}, rate = 0, burst = 0 }, -- an NPC speaks (NpcService)
	WalkUp = { direction = "ToClient", args = {}, rate = 0, burst = 0 }, -- a resident stops by you (WalkUpService)
}

local function isInteger(value: any, lo: number, hi: number): boolean
	return type(value) == "number" and value == value and value % 1 == 0 and value >= lo and value <= hi
end

local Checks: { [ArgKind]: (any) -> boolean } = {
	boolean = function(value)
		return type(value) == "boolean"
	end,
	slot = function(value)
		return isInteger(value, 1, 12)
	end,
	option = function(value)
		return isInteger(value, 1, 3)
	end,
	tier = function(value)
		return isInteger(value, 1, Difficulty.RunTier.Max)
	end,
	check = function(value)
		return isInteger(value, 1, 1e6)
	end,
	order = function(value)
		if type(value) ~= "table" or #value > 32 then
			return false
		end
		for key, index in value do
			if type(key) ~= "number" or not isInteger(index, 1, 32) then
				return false
			end
		end
		return true
	end,
	revision = function(value)
		return isInteger(value, 0, 1e9)
	end,
	beat = function(value)
		return isInteger(value, 1, 3)
	end,
	time = function(value)
		return type(value) == "number" and value == value and value >= 0 and value <= 1e10
	end,
	reading = function(value)
		return type(value) == "number" and value == value and value >= 0 and value <= 1e6
	end,
	device = function(value)
		return value == nil
			or (type(value) == "string" and #value <= 16 and string.match(value, "^%a+$") ~= nil)
	end,
	id = function(value)
		return type(value) == "string"
			and #value >= 1
			and #value <= 48
			and string.match(value, "^[%w_]+$") ~= nil
	end,
}

-- True when the received arguments match the declared kinds exactly.
local function validate(def: RemoteDef, ...: any): boolean
	if select("#", ...) > #def.args then
		return false
	end
	for i, kind in def.args do
		if not Checks[kind]((select(i, ...))) then
			return false
		end
	end
	return true
end

for _, def in Remotes do
	table.freeze(def.args)
	table.freeze(def)
end

return table.freeze({
	List = table.freeze(Remotes),
	validate = validate,
	FolderName = "Remotes",
})

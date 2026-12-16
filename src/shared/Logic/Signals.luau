--!strict
--[[
	Player signals for the session recorder (Services/TelemetryService, Controllers/SeenController). Pure:
	the rules for what a client may report, the buckets, and the small sums the service keeps.

	A client reports through the Seen remote: (kind, detail, value). `kind` must be listed in
	ClientKinds; `detail` is a short id the client made with Signals.id; `value` is a reading.
	  once   the same detail is kept at most once per server session
	  cap    records of this kind kept per server session
]]

local Signals = {}

export type KindRule = { once: boolean, cap: number }

Signals.ClientKinds = table.freeze({
	prompt = { once = true, cap = 300 }, -- a ProximityPrompt came up on this client (shown, not used)
	sign = { once = true, cap = 60 }, -- a tracked sign or fixture was on screen and close enough to read
	shop_tab = { once = false, cap = 120 }, -- an Outfitter tab chosen
	shop_item = { once = false, cap = 240 }, -- an Outfitter item looked at; value 0 locked, 1 can buy, 2 owned
	shop_buy = { once = false, cap = 60 }, -- a Robux BUY pressed (the Roblox prompt opens next); value the price
	shop_refused = { once = false, cap = 60 }, -- a Brass BUY pressed without enough Brass; value the price
	chat = { once = false, cap = 200 }, -- chat messages this client sent in the last window (count only)
	error = { once = false, cap = 30 }, -- a client script error: where it came from; value repeats folded in
	device = { once = true, cap = 4 }, -- input type; value the screen's short side in pixels
	gfx = { once = false, cap = 20 }, -- the Roblox graphics level; value 0 (automatic) to 10
	notify = { once = false, cap = 6 }, -- the Roblox notification opt-in: shown, accepted, declined
} :: { [string]: KindRule })

-- A client-made id: letters, digits and underscores only, at most 48 characters (the "id" remote kind).
function Signals.id(text: string): string
	local clean = string.gsub(text, "[^%w_]+", "_")
	clean = string.gsub(clean, "^_+", "")
	clean = string.gsub(clean, "_+$", "")
	if clean == "" then
		return "none"
	end
	return string.sub(clean, 1, 48)
end

-- Accepts a client report: returns the dedupe key to remember, or nil when it must be dropped.
-- `counts` and `seen` belong to one server session.
function Signals.accept(
	counts: { [string]: number },
	seen: { [string]: boolean },
	kind: string,
	detail: string
): string?
	local rule = Signals.ClientKinds[kind]
	if rule == nil then
		return nil
	end
	local key = `{kind}|{detail}`
	if rule.once and seen[key] then
		return nil
	end
	if (counts[kind] or 0) >= rule.cap then
		return nil
	end
	counts[kind] = (counts[kind] or 0) + 1
	seen[key] = true
	return key
end

local function bucket(value: number, edges: { number }, labels: { string }): string
	for i, edge in edges do
		if value < edge then
			return labels[i]
		end
	end
	return labels[#labels]
end

-- Brass in the wallet, on the shop's own price steps (first lamp 270, top Brass lamp 900).
local BRASS_EDGES = { 1, 100, 270, 900 }
local BRASS_LABELS = { "0", "1-99", "100-269", "270-899", "900+" }
function Signals.brass(amount: number): string
	return bucket(amount, BRASS_EDGES, BRASS_LABELS)
end

-- The cheapest Brass price among items not owned (nil when every Brass item is owned).
function Signals.cheapestUnowned(prices: { [string]: number }, owned: { [string]: any }): number?
	local best: number? = nil
	for id, price in prices do
		if not owned[id] and (best == nil or price < best) then
			best = price
		end
	end
	return best
end

-- What a wallet says about the shop: "all_owned", "can_buy" (enough for the cheapest unowned item, not
-- spent yet: saving, or nothing tempts) or "saving_up".
function Signals.wallet(brass: number, cheapest: number?): string
	if cheapest == nil then
		return "all_owned"
	end
	return if brass >= cheapest then "can_buy" else "saving_up"
end

-- Crew members of this run who were also in the previous run on this server.
function Signals.repeatCrew(previous: { [number]: boolean }?, current: { number }): number
	if previous == nil then
		return 0
	end
	local n = 0
	for _, userId in current do
		if previous[userId] then
			n += 1
		end
	end
	return n
end

-- A position sample is kept when the player moved at least `minStuds` since the last kept one, or
-- `maxSeconds` went by (so standing still still shows up, just less often).
function Signals.keepPosition(
	lastX: number?,
	lastZ: number?,
	lastAt: number?,
	x: number,
	z: number,
	now: number,
	minStuds: number,
	maxSeconds: number
): boolean
	if lastX == nil or lastZ == nil or lastAt == nil then
		return true
	end
	local dx, dz = x - lastX, z - lastZ
	return dx * dx + dz * dz >= minStuds * minStuds or now - lastAt >= maxSeconds
end

-- The run card asks "good run?" on a player's 2nd finished run, then every 3rd (2, 5, 8...), never the
-- first: often enough to read, rare enough not to nag. `runs` counts the run just ended.
function Signals.askRating(runs: number): boolean
	return runs >= 2 and (runs - 2) % 3 == 0
end

-- A player's screen and input, from what the client can read: "touch", "gamepad" or "keyboard".
function Signals.input(touch: boolean, gamepad: boolean, keyboard: boolean): string
	if gamepad and not keyboard and not touch then
		return "gamepad"
	elseif touch and not keyboard then
		return "touch"
	elseif keyboard then
		return "keyboard"
	end
	return if gamepad then "gamepad" else "unknown"
end

return table.freeze(Signals)

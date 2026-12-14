--!strict
--[[
	The Ember Watcher: the Brute (code id), the only body it has (owner 2026-12-11: "Ember Watcher is our new
	brute"; the name is the owner's: "Ember Watcher (ABSOLUTE)", IP-REGISTER
	entries/2026-12-10-ember-watcher-name.md). His rig: src/server/EmberWatcher/*.rbxmx, the uploaded Quality
	and Performance sets, stood on the Brute's root (Config/BruteBody). His behaviour is the Brute's
	(Tuning.BruteRemake); the light habits, teleport and leg-drag come in a later update.

	Animation: Logic/EmberDrive (HollowAnimator on every client). The flame: a PointLight on an Attachment
	the client keeps at the wick of his animated head every frame.
]]

local Tuning = require(script.Parent.Tuning)

local EmberWatcher = {
	-- his flame: warm, a reach of about 19 studs, a little flicker (Brightness and Range move by Flicker of
	-- themselves); it sits at the wick, Wick studs from his Head bone (in its frame)
	Flame = {
		Color = { 255, 168, 92 },
		Neon = { 255, 176, 96 }, -- the flame mesh itself (Material Neon)
		Brightness = 1.6,
		Range = 19,
		Flicker = 0.12,
		Shadows = false, -- one light that moves with him every frame: kept off shadows for phones
		Wick = { 0.068, 2.25, 0.014 },
	},
	-- the coat and collar springs run on the nearest Hollows on screen within this many studs (Performance
	-- clients nearer); further away the coat hangs as skinned
	CoatBeyond = { Quality = 60, Performance = 35 },
	-- past this many studs from the camera his bones update at FarRate times a second instead of every frame
	FarBeyond = 160,
	FarRate = 15,
	-- on Performance, past MidBeyond studs they update MidRate times a second (a phone keeps its frame time)
	MidBeyond = 40,
	MidRate = 30,
	-- how often he comes and when he may chase (Logic/EmberDirector). Owner 2026-12-13: "i want him to be as
	-- common as stalker or less or more". With Enabled on, the stop's kind roll gives him the Stalker's own
	-- weight times Share, never more than MaxAlive at one stop, and never in the first run's planned Stalker
	-- lessons (tutorial tier 1, stops below FirstRunFrom). With it off, the old late return (Logic/ReachIn) holds.
	Director = {
		Enabled = true,
		Share = 1, -- his weight over the Stalker's: 1 = as common, below 1 rarer, above 1 more common
		MaxAlive = 1,
		FirstRunFrom = 4, -- first run: stop 1 sighting, stop 2 teaching grab, stop 3 the wandering Stalker
	},
}

-- What players read for a kind of Hollow ("Stalker", "Ember Watcher" ...).
function EmberWatcher.displayName(kind: string): string
	return (Tuning.HollowNames :: { [string]: string })[kind] or kind
end

-- The same with "a" or "an" before it.
function EmberWatcher.withArticle(kind: string): string
	local name = EmberWatcher.displayName(kind)
	local first = string.lower(string.sub(name, 1, 1))
	local an = first == "a" or first == "e" or first == "i" or first == "o" or first == "u"
	return (if an then "an " else "a ") .. name
end

return EmberWatcher

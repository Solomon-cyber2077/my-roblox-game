--!strict
--[[
	Cosmetic catalog. Every item is visual only; nothing here changes a number
	that affects play (monetization rule M1 in the production blueprint).

	Unlock paths, checked in this order by Logic/Catalog:
	  default     owned by every profile
	  milestone   granted by Config/Progression milestones; a status item (its name claims an
	              achievement) carries `record`, the Line Mastery requirements that grant it, all
	              of which must be met (Design step 8; Config/Progression builds its milestone from it)
	  brass       bought in the Outfitter: ordinary items only, never a status item
	  robux       a developer product; productId is bound after publishing
	  gamePass    a game pass; id is bound after publishing
	  charter     earned with Charter Stamps from private-server runs
	  npc         granted for finishing that resident's errand chain (Config/Npcs)
]]

export type Category = "Lantern" | "Headwear" | "Livery" | "Uniform"
-- Where an item comes from, shown on its locker tag; derived from its unlock path below.
export type Origin = "Issued" | "Bought" | "Earned" | "Founder"

-- A lifetime stat (Config/Progression.Stats) reaching a goal.
export type Requirement = { stat: string, goal: number }

export type CosmeticDef = {
	id: string,
	name: string,
	category: Category,
	origin: Origin?, -- set from the unlock path when the catalog loads
	description: string,
	default: boolean?,
	brass: number?,
	milestone: string?,
	record: { Requirement }?, -- a status item's Line Mastery requirements, all of them (AND)
	robux: { productId: number?, price: number }?,
	gamePass: { id: number?, price: number }?,
	charterStamps: number?,
	npc: string?,
	look: { [string]: any },
	-- a lantern's remade name, description and look, swapped in when Tuning.LanternForms is on
	remake: { name: string?, description: string?, look: { [string]: any } }?,
}

local Catalog: { CosmeticDef } = {
	-- Lanterns: carried on the hip, cast light for everyone nearby.
	{
		id = "lantern_brakeman",
		name = "Brakeman's Lamp",
		category = "Lantern",
		description = "The lamp every Hand starts with.",
		default = true,
		look = {
			body = { 62, 58, 54 },
			glass = { 255, 214, 160 },
			light = { 255, 196, 128 },
			style = "Classic",
		},
		remake = {
			look = {
				form = "Hand",
				body = { 64, 60, 56 }, -- weathered black tin
				trim = { 150, 120, 70 }, -- dull brass
				glass = { 250, 232, 200 },
				light = { 255, 196, 128 },
			},
		},
	},
	{
		id = "lantern_signal",
		name = "Signal Green",
		category = "Lantern",
		description = "Green, like a clear signal.",
		robux = { productId = 3741393101, price = 50 },
		look = {
			body = { 40, 46, 42 },
			glass = { 80, 222, 112 }, -- signal-lamp green, lit: deep green read too dark at a distance
			light = { 40, 220, 96 },
			style = "Signal",
		},
		remake = {
			name = "Signal Lamp",
			description = "A signalman's lamp: one thick bull's-eye lens, one steady beam down the line.",
			look = {
				form = "Signal",
				body = { 34, 32, 30 }, -- japanned black
				trim = { 176, 140, 74 },
				glass = { 255, 232, 186 },
				light = { 255, 224, 176 }, -- the whitest flame of the six, and the steadiest
			},
		},
	},
	{
		id = "lantern_ember",
		name = "Ember Lamp",
		category = "Lantern",
		description = "Burns like a stoked firebox.",
		robux = { productId = 3741393354, price = 60 },
		look = {
			body = { 58, 30, 28 },
			glass = { 255, 170, 96 }, -- a coal's hot heart: crimson glass vanished on a dim screen
			light = { 255, 100, 52 }, -- the pool it throws stays ember red
			glow = 1.4,
			style = "Squat",
		}, -- ember
		remake = {
			look = {
				form = "Safety",
				scale = 1.2, -- the narrow safety form read small in the hand beside the others
				body = { 40, 34, 30 }, -- soot
				trim = { 150, 108, 56 }, -- sooted brass
				glass = { 255, 170, 96 },
				light = { 255, 100, 52 },
				glow = 1.4,
			},
		},
	},
	{
		id = "lantern_curio",
		name = "Shambles Lantern",
		category = "Lantern",
		description = "A gilded lantern with fine filigree work.",
		robux = { productId = 3741393528, price = 70 },
		look = {
			body = { 201, 160, 82 },
			glass = { 255, 214, 140 },
			light = { 255, 196, 104 },
			glow = 1.5, -- a collector's lamp: burns brighter than standard issue
			style = "Filigree",
		},
		remake = {
			look = {
				form = "Pierced",
				body = { 92, 66, 34 }, -- dark bronze
				trim = { 201, 160, 82 }, -- gilt
				glass = { 255, 220, 160 },
				light = { 255, 200, 112 },
				glow = 1.5,
			},
		},
	},
	{
		id = "lantern_aurora",
		name = "Ogleforth Lamp",
		category = "Lantern",
		description = "The flame shifts from teal to violet.",
		robux = { productId = 3741393681, price = 80 },
		look = {
			body = { 36, 34, 48 },
			glass = { 90, 255, 230 },
			light = { 40, 235, 215 },
			light2 = { 216, 176, 255 }, -- the lens takes this too: a lavender violet that still reads
			glow = 1.6,
			style = "Prism",
		},
		remake = {
			description = "Its flame drifts from rose to straw, like first light over the line.",
			look = {
				form = "Hooded",
				body = { 48, 38, 30 },
				trim = { 150, 112, 62 },
				glass = { 255, 214, 190 },
				light = { 255, 178, 150 }, -- rose
				light2 = { 255, 226, 168 }, -- straw
				glow = 1.6,
			},
		},
	},
	{
		id = "lantern_founder",
		name = "Founder's Lantern",
		category = "Lantern",
		description = "For the first crews to ride the line.",
		gamePass = { id = 2113062465, price = 249 },
		look = {
			body = { 206, 164, 72 }, -- gilt
			glass = { 255, 222, 140 },
			light = { 255, 204, 96 },
			glow = 1.3,
			style = "Crown",
			sparkle = true,
		},
		remake = {
			look = {
				form = "Globe",
				body = { 26, 22, 22 }, -- black enamel
				trim = { 206, 164, 72 }, -- gilt
				glass = { 255, 224, 160 },
				light = { 255, 204, 110 },
				glow = 1.3,
			},
		},
	},

	{
		id = "lantern_roundhouse",
		name = "Roundhouse Lamp",
		category = "Lantern",
		description = "A fitter's oil lamp from the engine shed: low tin body, forward spout, hooded chimney.",
		-- the first lamp on the shelf stays at its pre-x3 price: the 12-10 retention read, where the
		-- x3 put the first Brass item four runs away and almost no newcomer finishes one
		brass = 270,
		look = {
			form = "Roundhouse",
			scale = 1.25, -- the low form read small in the hand beside the others
			body = { 36, 33, 31 }, -- blackened tin
			trim = { 132, 104, 64 }, -- dull brass
			glass = { 250, 232, 200 },
			light = { 255, 196, 128 },
		},
	},
	{
		id = "lantern_twintube",
		name = "Twin-Tube Lamp",
		category = "Lantern",
		description = "A pear-shaped globe between two air tubes, slate enamel over a broad oil tank.",
		brass = 900,
		look = {
			form = "TwinTube",
			scale = 1.2,
			body = { 78, 84, 90 }, -- slate-grey enamel
			trim = { 158, 124, 70 },
			glass = { 255, 226, 180 },
			light = { 255, 176, 96 }, -- amber
		},
	},

	-- Headwear: welded to the head, built from primitives.
	{
		id = "hat_none",
		name = "Bare Head",
		category = "Headwear",
		description = "Go bareheaded.",
		default = true,
		look = { style = "None" },
	},
	{
		id = "hat_conductor",
		name = "Conductor's Cap",
		category = "Headwear",
		description = "A navy wool cap with a brass badge.",
		brass = 1200,
		look = { style = "Conductor", primary = { 34, 42, 66 }, secondary = { 201, 160, 82 } },
	},
	{
		id = "hat_signalman",
		name = "Signalman's Cap",
		category = "Headwear",
		description = "A signalman's peaked cap.",
		brass = 1500, -- off the shelf with all Headwear (Hidden); its milestone pays Brass now
		look = {
			style = "Conductor",
			primary = { 140, 34, 30 },
			secondary = { 220, 228, 232 },
			detail = "Rescue",
		},
	},
	{
		id = "hat_clerk",
		name = "Clerk's Punch Cap",
		category = "Headwear",
		description = "Mabel's spare cap, with her ticket punch pinned on.",
		npc = "Mabel",
		look = {
			style = "Conductor",
			detail = "Punch",
			primary = { 40, 50, 78 },
			secondary = { 214, 178, 96 },
		},
	},
	{
		id = "hat_goggles",
		name = "Stoker's Goggles",
		category = "Headwear",
		description = "Soot-proof brass goggles.",
		brass = 2250,
		look = { style = "Goggles", primary = { 92, 64, 40 }, secondary = { 201, 160, 82 } },
	},
	{
		id = "hat_lampcap",
		name = "Miner's Lamp Cap",
		category = "Headwear",
		description = "A hard cap with a lamp on the front.",
		brass = 2700, -- off the shelf with all Headwear (Hidden); its milestone pays Brass now
		look = { style = "LampCap", primary = { 70, 66, 58 }, secondary = { 255, 230, 170 } },
	},
	{
		id = "hat_topper",
		name = "Stationmaster's Topper",
		category = "Headwear",
		description = "A tall silk hat. Hard to miss.",
		brass = 3600, -- off the shelf with all Headwear (Hidden); its milestone pays Brass now
		look = { style = "TopHat", primary = { 26, 24, 26 }, secondary = { 132, 46, 52 } },
	},

	-- Liveries: the train's paint for the whole crew (see CosmeticService for who chooses).
	{
		id = "livery_heritage",
		name = "Teak",
		category = "Livery",
		description = "Varnished mahogany, gilt lining and deep green doors, just as she left the works in 1872.",
		default = true,
		look = {
			body = { 60, 33, 28 },
			trim = { 150, 120, 74 },
			roof = { 34, 33, 34 },
			accent = { 38, 70, 58 },
			lamp = { 240, 184, 116 },
		},
	},
	{
		id = "livery_smokebox",
		name = "Smokebox Black",
		category = "Livery",
		description = "For crews who reached Crew Rank 10.",
		milestone = "OldHand",
		look = {
			body = { 28, 28, 30 },
			trim = { 168, 54, 42 },
			roof = { 40, 40, 42 },
			accent = { 52, 56, 60 },
			lamp = { 255, 210, 150 },
		},
	},
	{
		id = "livery_royal",
		name = "Royal Blue",
		category = "Livery",
		description = "Deep blue, lined in white metal.",
		milestone = "RoyalRoad",
		record = { { stat = "longVictories", goal = 1 }, { stat = "stationsDeparted", goal = 50 } },
		look = {
			body = { 30, 52, 104 },
			trim = { 196, 206, 214 },
			roof = { 40, 42, 48 },
			accent = { 201, 160, 82 },
			lamp = { 230, 236, 255 },
		},
	},
	{
		id = "livery_crimson",
		name = "Charter Crimson",
		category = "Livery",
		description = "Earned by private-server owners with five Charter Stamps.",
		charterStamps = 5,
		look = {
			body = { 120, 30, 34 },
			trim = { 201, 160, 82 },
			roof = { 44, 36, 36 },
			accent = { 40, 22, 24 },
			lamp = { 255, 206, 150 },
		},
	},
	{
		id = "livery_terminus",
		name = "World's End Gold",
		category = "Livery",
		description = "Only for crews who rode a line to its last stop.",
		milestone = "EndOfTheLine",
		look = {
			gilded = true, -- metal trim and shell
			body = { 176, 136, 62 },
			trim = { 40, 34, 28 },
			roof = { 70, 58, 42 },
			accent = { 64, 46, 30 },
			lamp = { 255, 236, 190 },
		},
	},
	{
		id = "livery_midnight",
		name = "Midnight Mail",
		category = "Livery",
		description = "Indigo with silver lining, in night-mail colours.",
		robux = { productId = 3741394274, price = 299 },
		look = {
			gilded = true, -- metal trim and shell
			body = { 26, 24, 54 },
			trim = { 196, 204, 220 },
			roof = { 30, 30, 40 },
			accent = { 120, 140, 255 },
			lamp = { 200, 214, 255 },
		},
	},
}

-- The Long Line's prestige livery (Config/Endings), a status item, only while the endings are on
local Endings = require(script.Parent.Endings)
if Endings.Tiers.Enabled then
	local livery = Endings.Livery
	local look: { [string]: any } = {}
	for key, rgb in livery.look do
		look[key] = table.clone(rgb)
	end
	table.insert(Catalog, {
		id = livery.id,
		name = livery.name,
		category = "Livery",
		rarity = "Legendary",
		description = livery.description,
		milestone = livery.milestone,
		record = { { stat = livery.record[1].stat, goal = livery.record[1].goal } },
		look = look,
	})
end

-- Crew uniforms are intentionally gated until their classic-clothing and accessory
-- assets have passed the visual/triangle audit. They still appear in the locker so
-- a player can see the upcoming identities and their unlock paths.
local CrewClothing = require(script.Parent.CrewClothing)
local Tuning = require(script.Parent.Tuning)
for _, recipe in CrewClothing.List do
	table.insert(Catalog, {
		id = recipe.id,
		name = recipe.name,
		category = "Uniform",
		description = "What every Hand wears on their first run.",
		default = if recipe.starter then true else nil,
		milestone = if recipe.record then recipe.id else nil,
		record = recipe.record,
		look = { uniform = recipe.id },
	})
end

local ById: { [string]: CosmeticDef } = {}
local Defaults: { [string]: string } = {}
for _, def in Catalog do
	local remake = def.remake
	if remake and Tuning.LanternForms.Enabled then
		def.name = remake.name or def.name
		def.description = remake.description or def.description
		def.look = remake.look
	end
	def.origin = if def.default
		then "Issued"
		elseif def.robux or def.gamePass then "Founder"
		elseif def.milestone or def.record or def.npc or def.charterStamps then "Earned"
		else "Bought"
	assert(ById[def.id] == nil, `duplicate cosmetic id {def.id}`)
	assert(
		def.record == nil or (def.milestone ~= nil and def.brass == nil),
		`{def.id}: a record item has no price`
	)
	ById[def.id] = def
	if def.default then
		Defaults[def.category] = def.id
	end
end
Defaults.Uniform = CrewClothing.Default

-- Robux items are on sale from 2026-12-07 (owner: "Show them now"); each carries its product or pass
-- id. Turning this off hides them again. List is what players are shown; All is every item.
local PAID_ITEMS_SHOWN = true
local Shown: { CosmeticDef } = {}
for _, def in Catalog do
	if PAID_ITEMS_SHOWN or (def.robux == nil and def.gamePass == nil) then
		table.insert(Shown, def)
	end
end

return table.freeze({
	-- Virtual ownership for Studio, and for the developer's account in live servers while Live is on;
	-- never persisted. Live is off for launch (owner, 2026-11-04) so that account shops like any other.
	DevUnlock = table.freeze({ Enabled = true, Live = false, UserId = 11744048795 }),
	-- every lantern's lens (glass, and light2 where the lens cycles to it) and light must clear
	-- these linear Rec. 709 luminances, so a crewmate's lamp reads at 3:1 on a dim screen
	-- (docs/visibility/gates_45_fix1.md; tests/LanternLuminance.spec)
	LanternMinLuminance = table.freeze({ Glass = 0.5, Light = 0.3 }),
	PaidItemsShown = PAID_ITEMS_SHOWN,
	-- Robux items off sale (owner, 12-08: "drop the robux items, label the ones that need robux with
	-- 'coming soon'"): still listed, darkened, COMING SOON in place of the buy button. Owned ones still equip.
	PaidOnSale = false,
	-- the Outfitter's Roblox Plus button (owner, 12-09: "yes go"), hidden from players already
	-- subscribed. A sign-up through it pays 250 Robux a month for the first three paid months.
	PlusPromptShown = true,
	-- Robux gifts between players (owner, 12-09: "Do the robux gifting between players as well"). Only
	-- Plus members can send; Roblox runs the prompt and its checks. The game keeps 10%.
	GiftsShown = true,
	GiftAmounts = table.freeze({ 10, 50, 100, 500 }),
	List = table.freeze(Shown),
	All = table.freeze(Catalog),
	ById = table.freeze(ById),
	Defaults = table.freeze(Defaults),
	Categories = table.freeze({ "Lantern", "Headwear", "Livery", "Uniform" }),
	-- Headwear and Uniform are off the shelf for now (owner, 12-04): no tab, not sold, not worn.
	-- Saves keep what players own, so the sections can come back by emptying this table.
	Hidden = table.freeze({ Headwear = true, Uniform = true } :: { [string]: boolean }),
	ShownCategories = table.freeze({ "Lantern", "Livery" }),
	OriginOrder = table.freeze({ Issued = 1, Bought = 2, Earned = 3, Founder = 4 }),
	DailySpecialCount = 3,
	DailySpecialDiscount = 0.2,
})

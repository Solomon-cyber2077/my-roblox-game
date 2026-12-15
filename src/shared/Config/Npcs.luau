--!strict
--[[
	The train's residents. Everything about an NPC is data: who they are, where they
	stand, their quest chain (Config/NpcQuests), their lines (Config/NpcDialogue) and
	the cosmetic for finishing the chain (Config/Cosmetics).

	`post` is in train space (TrainBuilder: x along the track, +X the locomotive,
	y = 0 the floor, +Z the platform side); `yaw` turns the figure, 0 facing -Z and
	90 facing -X. The train never moves and stations never touch it, so posts do
	not depend on stop layouts.

	`enabled = false` reserves a slot (and its save key) without building anything.
	Logic/NpcSave fills a save entry for every enabled NPC on load, so switching one
	on later needs no migration of its own.
]]

local Dialogue = script.Parent.NpcDialogue
local Outfits = require(script.Parent.Outfits)

export type Line = {
	id: string,
	topic: string,
	text: string,
	when: { [string]: any }?,
}

-- Dressed from the shared period kit (Config/Outfits, built by Builders/OutfitKit).
export type Look = Outfits.Look

-- A resident's stroll (Logic/ResidentWalk, run by NpcService), in the same train space as `post`.
-- The spots lie along one line, in order, the first is the post; keep-outs are the things Hands
-- use, which no spot or leg between spots comes inside (tests/ResidentWalk checks it).
export type Walk = {
	speed: number, -- studs a second
	idle: { number }, -- seconds stood at a spot, min and max
	homeBias: number, -- chance to head back to the post from another spot
	pauseRadius: number, -- a Hand this close stops her, so she can always be caught for a word
	turnSeconds: number, -- time to turn to a spot's facing on arrival
	spots: { { x: number, z: number, yaw: number } },
	keepOut: { { name: string, x: number, z: number, r: number } },
}

export type NpcDef = {
	id: string,
	name: string,
	role: string,
	enabled: boolean,
	post: { x: number, z: number, yaw: number }?,
	chain: { string },
	-- an errand (Config/NpcQuests) run once the whole crew has finished the chain, so the resident
	-- still has something to ask on every cruise; it never advances anyone's stage
	standing: string?,
	cosmetic: string?,
	look: Look?,
	-- The resident's Blender figure (Builders/NpcFigure): one mesh and its texture, uploaded under
	-- the owner's account. Without one, or if it fails to load, the kit figure is what shows.
	mesh: { meshId: number, textureId: number }?,
	-- The resident as the same blocky R6 body the crew wear (Builders/NpcFigure, like CrewService's
	-- buildR6): classic Shirt and Pants sheets, a face decal and mesh pieces welded to limbs (the
	-- CrewClothing accessory fields). When set it wins over `mesh`; every client animates it
	-- (CharacterAnimator). Ids are owner uploads; a missing one is left off.
	rig: Rig?,
	-- walks between spots with no collision (only with the R6 rig; the kit figure stays put)
	walk: Walk?,
	lines: { Line },
}

export type RigPiece = {
	name: string,
	mesh: number,
	texture: number,
	limb: string, -- "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg"
	offset: { number }, -- studs in the limb's space
	yaw: number?, -- degrees about the limb's up axis
	size: { number }?, -- the mesh's native size in studs, set in case the import rescaled it
}

-- shirt, pants and face are image ids (585x559 classic sheets and a face decal), applied as
-- ShirtTemplate, PantsTemplate and the head's face texture.
export type Rig = {
	shirt: number?,
	pants: number?,
	face: number?,
	pieces: { RigPiece },
}

local Order = { "Mabel", "Dutch", "Varga", "Pip", "Conductor" }

local List: { [string]: NpcDef } = {
	Mabel = {
		id = "Mabel",
		name = "Mabel Orrin",
		role = "Ticket Clerk",
		enabled = true,
		-- the crew saloon's platform side, between the bell and the route board, facing the aisle:
		-- clear of the bays (the old post at -25.4, -3.5 stood in a bench back), the doors and the
		-- board's sight line
		post = { x = -28.5, z = 3.4, yaw = 0 },
		chain = { "MabelLuggage", "MabelNames", "MabelManifest" },
		-- owner, 11-08: "have mabel be able to move around, but give her not collison, and she never
		-- sits or stands infront of things players need to interact with". Up and down the platform
		-- side of the aisle in her own car, home most often; never at the bell, the route board, the
		-- errand board or the doors through to the Workshop and Stores.
		walk = {
			speed = 3.4,
			idle = { 7, 16 },
			homeBias = 0.55,
			pauseRadius = 7,
			turnSeconds = 0.5,
			spots = {
				{ x = -28.5, z = 3.4, yaw = 0 },
				{ x = -30.0, z = 0.7, yaw = 0 },
				{ x = -35.5, z = 1.0, yaw = 90 },
				{ x = -38.8, z = 1.3, yaw = -90 },
			},
			keepOut = {
				{ name = "bell", x = -32.0, z = 5.2, r = 3.5 },
				{ name = "route board", x = -23.62, z = 4.05, r = 4 },
				{ name = "errand board", x = -23.62, z = -4.05, r = 4 },
				{ name = "Workshop door", x = -23.7, z = 0, r = 4 },
				{ name = "saloon door", x = -41.8, z = 0, r = 2.5 },
			},
		},
		-- no `cosmetic`: her chain's end is open, parked to come back to (owner 12-14)
		-- the company's crimson jacket with a gold sash over a navy skirt, a company cap, her punch
		look = {
			skin = { 234, 196, 168 },
			hair = { 128, 112, 104 },
			hairStyle = "Bun",
			cut = "Bodice",
			coat = { 112, 30, 36 },
			trim = { 201, 160, 82 },
			lower = { 40, 46, 70 },
			skirt = "Plain",
			hat = "Peaked",
			prop = "Punch",
		},
		mesh = { meshId = 117337144385821, textureId = 134575749709709 },
		rig = {
			-- no face decal: the R15 head's own face, as the hall's passengers wear (owner 11-27: "make Mabel
			-- and Dutch look similar to the NPCs. So simple, easy to do, and it fits the theme"); her painted
			-- face (108135520416338) only drew in a corner of that head
			-- the company jacket in crimson with a gold sash, and a crimson company cap in place of the
			-- eyeshade (owner 11-27, "Company colours")
			shirt = 80217271736208,
			pants = 103978285622458,
			-- Studio's OBJ import turns these pieces round (front to back), hence yaw 180
			pieces = {
				{
					name = "Skirt",
					limb = "Torso",
					mesh = 96135756126639,
					texture = 110438944276062,
					offset = { 0, -1.707, 0.06 },
					yaw = 180,
					size = { 3.063, 2.335, 2.137 },
				},
				{
					name = "Hair",
					limb = "Head",
					mesh = 140495462234175,
					texture = 132012468940601,
					offset = { 0, 0.114, 0.107 },
					yaw = 180,
					size = { 1.339, 1.117, 1.469 },
				},
				{
					name = "CompanyCap",
					limb = "Head",
					mesh = 123639014463686, -- the porter's cap (Config/Passengers), in her crimson
					texture = 76781993708302,
					offset = { 0, 0.329, -0.148 },
					yaw = 180,
					size = { 1.62, 0.702, 1.908 },
				},
				{
					name = "TicketPunch",
					limb = "Right Arm",
					mesh = 94369767665961,
					texture = 114842239591331,
					offset = { 0, -0.996, -0.309 },
					yaw = 180,
					size = { 0.252, 0.937, 0.53 },
				},
			},
		},
		lines = require(Dialogue.Mabel) :: any,
	},
	-- Reserved for the next passes; built from this table once enabled.
	-- Dutch keeps the guard's van stove and asks, each cruise, for a haul from the stop ahead
	-- (Config/NpcQuests kind Ahead). Off until the owner has written every line and errand slot
	-- (Logic/NpcQuest.live checks) and Tuning.Npc.AheadErrands is on. Named by the owner (11-26):
	-- "Joseph Dutch or just Dutch", role kept as Stoker; clean-shaven ("avoid giving him a mustache or beard").
	Dutch = {
		id = "Dutch",
		name = "Joseph Dutch",
		role = "Stoker",
		enabled = false,
		-- the guard's van (x -66.2 to -90), platform side, opposite the pot-bellied stove (-68.7, -4.1)
		-- and turned to it; checked in Studio 11-26: nothing within half a stud of his body, off the
		-- walkway from the end door (z -2.1..2.1), the platform wall solid behind him (its side door
		-- starts past x -80.8), clear of the cat (-71, -3.2), the rug and the wing chair (-73)
		post = { x = -70.0, z = 3.0, yaw = -11 },
		chain = { "DutchAheadOne", "DutchAheadTwo", "DutchAheadThree" },
		standing = "DutchStanding",
		-- the owner-passed look (v3, 11-26; tools/crew-clothing/dutch_textures.py, dutch_r6.py): a collarless
		-- work shirt open at the throat and greyed with sweat, leather braces, sleeves rolled over heavy
		-- forearms, leather gauntlets, a scorched leather apron with a rag in its tie, a red
		-- neckerchief, moleskin trousers, heavy boots, a flat cap, clean-shaven. `look` colours the body
		-- under the sheets and is the kit figure if the rig fails.
		look = {
			skin = { 214, 170, 138 },
			hair = { 58, 46, 38 },
			cut = "Sack",
			coat = { 64, 62, 60 },
			trim = { 52, 36, 26 },
			neck = { 140, 46, 38 },
			lower = { 46, 43, 40 },
			apron = { 120, 84, 52 },
			hat = "Flat",
			hatColor = { 44, 42, 40 },
			prop = "Cloth",
		},
		-- uploaded 11-26 under the owner's account after the look pass; offsets and sizes from
		-- assets/crew-clothing/dutch-r6/manifest.json; the FBX imports turn pieces round, hence yaw 180
		-- (as Mabel's and the passengers')
		rig = {
			-- the head's own face, like the passengers and Mabel (owner 11-27); a charcoal work shirt, goggles
			-- on his cap and leather gauntlets (owner 11-27, "Dark and sooty")
			shirt = 96266296246779,
			pants = 119381088866998,
			pieces = {
				{
					name = "HairCrop",
					limb = "Head",
					mesh = 125199967253101,
					texture = 79975991459232,
					offset = { 0, 0.088, 0.027 },
					yaw = 180,
					size = { 1.201, 0.627, 1.179 },
				},
				{
					name = "FlatCap",
					limb = "Head",
					mesh = 89436786258345,
					texture = 82805831844806,
					offset = { 0, 0.528, -0.14 },
					yaw = 180,
					size = { 1.389, 0.604, 1.634 },
				},
				{
					name = "Goggles",
					limb = "Head",
					mesh = 106684670934419,
					texture = 94250204379540,
					offset = { 0, 0.712, 0.027 },
					yaw = 180,
					size = { 1.623, 0.325, 1.496 },
				},
				{
					name = "Apron",
					limb = "Torso",
					mesh = 137846745989069,
					texture = 94250204379540,
					offset = { 0, -0.526, -0.057 },
					yaw = 180,
					size = { 2.129, 3.248, 1.324 },
				},
				{
					name = "Neckerchief",
					limb = "Torso",
					mesh = 108449736570804,
					texture = 92635275971844,
					offset = { -0.041, 0.951, 0.02 },
					yaw = 180,
					size = { 1.122, 0.388, 0.92 },
				},
				{
					name = "GauntletRight",
					limb = "Right Arm",
					mesh = 115643078890861,
					texture = 94250204379540,
					offset = { 0, -0.642, 0 },
					yaw = 180,
					size = { 1.28, 0.765, 1.28 },
				},
				{
					name = "GauntletLeft",
					limb = "Left Arm",
					mesh = 115643078890861,
					texture = 94250204379540,
					offset = { 0, -0.642, 0 },
					yaw = 180,
					size = { 1.28, 0.765, 1.28 },
				},
			},
		},
		lines = require(Dialogue.Dutch) :: any,
	},
	Varga = { id = "Varga", name = "Dr. Ines Varga", role = "Medic", enabled = false, chain = {}, lines = {} },
	Pip = { id = "Pip", name = "Pip", role = "Stowaway", enabled = false, chain = {}, lines = {} },
	Conductor = {
		id = "Conductor",
		name = "The Conductor",
		role = "Conductor",
		enabled = false,
		chain = {},
		lines = {},
	},
}

for _, id in Order do
	local def = List[id]
	assert(def and def.id == id, `npc {id} is missing or mismatched`)
	assert(not def.enabled or def.post ~= nil, `enabled npc {id} needs a post`)
	table.freeze(def)
end

return table.freeze({
	Order = table.freeze(Order),
	List = table.freeze(List),
})

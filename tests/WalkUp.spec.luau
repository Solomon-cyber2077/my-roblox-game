local WalkUp = require(Shared.Logic.WalkUp)
local Config = require(Shared.Config.WalkUp)
local Items = require(Shared.Config.Items)
local Loot = require(Shared.Config.Loot)
local Haul = require(Shared.Config.Haul)
local Npcs = require(Shared.Config.Npcs)
local Quests = require(Shared.Config.NpcQuests)
local NpcQuest = require(Shared.Logic.NpcQuest)

local A = Config.Approach

local function hand(done: boolean, approached: boolean): WalkUp.HandState
	return { done = done, approached = approached }
end

-- every string anywhere inside a value, so the loot spec can look for an item id in any shape
local function mentions(value: any, id: string, seen: { [any]: boolean }?): boolean
	if value == id then
		return true
	end
	if type(value) ~= "table" then
		return false
	end
	local visited = seen or {}
	if visited[value] then
		return false
	end
	visited[value] = true
	for k, v in value do
		if k == id or mentions(v, id, visited) then
			return true
		end
	end
	return false
end

describe("WalkUp", function()
	it("unlocks after three completed runs and stays quiet during a tutorial run", function()
		expect(WalkUp.eligible(nil, 0)).toBe(false)
		expect(WalkUp.eligible(0, 0)).toBe(false)
		expect(WalkUp.eligible(1, 0)).toBe(false)
		expect(WalkUp.eligible(2, 0)).toBe(false)
		expect(WalkUp.eligible(3, 0)).toBe(true)
		expect(WalkUp.eligible(3, 1)).toBe(false)
	end)

	it("enables the written errand and honors the off switch", function()
		expect((WalkUp.live())).toBe(true)
		expect((WalkUp.live(false))).toBe(false)
	end)

	it("wires every listed errand to a walking resident's Find errand outside her chain", function()
		expect(#Config.Order > 0).toBe(true)
		for _, id in Config.Order do
			local errand = Config.List[id]
			expect(errand ~= nil).toBe(true)
			expect(WalkUp.problem(errand)).toBe(nil)
			expect(Npcs.List[errand.npc].walk ~= nil).toBe(true)
			expect(Quests[errand.quest].kind).toBe("Find")
		end
	end)

	it("has no empty dialogue slots and reports missing lines", function()
		local errand = Config.List.LeftBehindKeepsake
		local empty = WalkUp.emptySlots(errand)
		expect(#empty).toBe(0)
		-- a fully written errand has no empty slots
		local written = {
			id = "X",
			npc = "Mabel",
			quest = "MabelLuggage",
			source = {},
			lines = { approach = "a", reply = "b", sought = "c", waiting = "d", thanks = "e", helper = "f" },
		}
		expect(#WalkUp.emptySlots(written :: any)).toBe(0)
		local half = table.clone(written.lines)
		half.thanks = ""
		expect(WalkUp.emptySlots({ quest = "MabelLuggage", lines = half } :: any)[1]).toBe("lines.thanks")
	end)

	it("keeps the keepsake a quest item, not loot", function()
		local quest = Quests[Config.List.LeftBehindKeepsake.quest]
		local id = quest.item :: string
		expect(id).toBe("HandsKeepsake")
		expect(WalkUp.isQuestItem(id)).toBe(true)
		local def = Items[id]
		expect(def.kind ~= "Relic" and def.kind ~= "Valuable").toBe(true)
		expect(def.rarity).toBe(nil)
		expect(mentions(Loot, id)).toBe(false)
		expect(mentions(Haul, id)).toBe(false)
		-- the loot watch is still loot, and the two read apart: another case colour and a fob above
		expect(WalkUp.isQuestItem("PocketWatch")).toBe(false)
		expect(def.name ~= Items.PocketWatch.name).toBe(true)
		local function rgb(c: { number }): string
			return `{c[1]},{c[2]},{c[3]}`
		end
		expect(rgb(def.model[1].color) ~= rgb(Items.PocketWatch.model[1].color)).toBe(true)
		expect(#def.model > #Items.PocketWatch.model).toBe(true)
	end)

	it("hides the keepsake only while the errand is active, unfound and within its stops", function()
		local rq =
			{ npc = "Mabel", quest = "LeftBehindKeepsake", stage = 0, status = "Offered", found = false }
		local stops = Quests.LeftBehindKeepsake.stops :: { number }
		expect(NpcQuest.shouldSpawn(rq :: any, stops[1])).toBe(false)
		NpcQuest.accept(rq :: any)
		expect(NpcQuest.shouldSpawn(rq :: any, stops[1])).toBe(true)
		expect(NpcQuest.shouldSpawn(rq :: any, stops[2] + 1)).toBe(false)
		rq.found = true
		expect(NpcQuest.shouldSpawn(rq :: any, stops[1])).toBe(false)
	end)

	it("carries the first errand someone aboard still needs, and none once all are done", function()
		local order = { "One", "Two" }
		expect(WalkUp.runErrand(order, { { One = hand(true, true), Two = hand(false, false) } })).toBe("Two")
		expect(WalkUp.runErrand(order, { { One = hand(true, true) }, { One = hand(false, true) } })).toBe(
			"One"
		)
		expect(WalkUp.runErrand(order, { { One = hand(true, true), Two = hand(true, false) } })).toBe(nil)
		expect(WalkUp.runErrand(order, {})).toBe(nil)
	end)

	it("approaches ONE Hand: the nearest who needs it and was never asked, within reach", function()
		local cands = {
			{ key = "far", distance = 11, hand = hand(false, false) },
			{ key = "asked", distance = 2, hand = hand(false, true) },
			{ key = "done", distance = 3, hand = hand(true, false) },
			{ key = "near", distance = 6, hand = hand(false, false) },
			{ key = "out", distance = 30, hand = hand(false, false) },
		}
		expect(WalkUp.pickTarget(cands, A.radius)).toBe("near")
		expect(WalkUp.pickTarget({ cands[2], cands[3], cands[5] }, A.radius)).toBe(nil)
		-- ties never depend on order
		local tie = {
			{ key = "b", distance = 5, hand = hand(false, false) },
			{ key = "a", distance = 5, hand = hand(false, false) },
		}
		expect(WalkUp.pickTarget(tie, A.radius)).toBe("a")
	end)

	it("approaches at most once a run, waits into the run, and retries only one that never landed", function()
		local state = WalkUp.newRun(100, A.afterSeconds)
		expect(WalkUp.mayApproach(state, 100, true)).toBe(false)
		local t = 100 + A.afterSeconds
		expect(WalkUp.mayApproach(state, t, true)).toBe(true)
		expect(WalkUp.mayApproach(state, t, false)).toBe(false) -- already taken on
		WalkUp.begin(state)
		expect(WalkUp.mayApproach(state, t, true)).toBe(false) -- walking over now
		WalkUp.cancel(state, t, A.retrySeconds)
		expect(WalkUp.mayApproach(state, t + 1, true)).toBe(false)
		expect(WalkUp.mayApproach(state, t + A.retrySeconds, true)).toBe(true)
		WalkUp.begin(state)
		WalkUp.landed(state, "p1", t + A.retrySeconds, A.captionSeconds)
		for later = 0, 3600, 60 do
			expect(WalkUp.mayApproach(state, t + A.retrySeconds + later, true)).toBe(false)
		end
	end)

	it("lets only the approached Hand reply, once, while the bubble shows", function()
		local state = WalkUp.newRun(0, 0)
		WalkUp.begin(state)
		WalkUp.landed(state, "p1", 10, A.captionSeconds)
		expect(WalkUp.reply(state, "p2", 11, A.replyGrace)).toBe(false)
		expect(WalkUp.canReply(state, "p1", 10 + A.captionSeconds + A.replyGrace + 0.01, A.replyGrace)).toBe(
			false
		)
		expect(WalkUp.reply(state, "p1", 11, A.replyGrace)).toBe(true)
		expect(WalkUp.reply(state, "p1", 11.5, A.replyGrace)).toBe(false)
		expect(WalkUp.reply(WalkUp.newRun(0, 0), "p1", 1, A.replyGrace)).toBe(false) -- no bubble
	end)

	it("after the approach, the Hand has to walk up: offer, deliver, one reminder", function()
		expect(WalkUp.talk("Offered", hand(false, true), false, false)).toBe("Offer")
		expect(WalkUp.talk("Offered", hand(false, false), false, false)).toBe(nil) -- never asked
		expect(WalkUp.talk("Offered", hand(true, true), false, false)).toBe(nil)
		expect(WalkUp.talk("Active", hand(false, true), true, false)).toBe("Deliver")
		expect(WalkUp.talk("Active", hand(true, true), true, true)).toBe("Deliver") -- anyone can bring it
		expect(WalkUp.talk("Active", hand(false, true), false, false)).toBe("Waiting")
		expect(WalkUp.talk("Active", hand(false, true), false, true)).toBe(nil)
		expect(WalkUp.talk("Done", hand(true, true), true, false)).toBe(nil)
		expect(WalkUp.credit(hand(false, true)).advance).toBe(true)
		expect(WalkUp.credit(hand(true, true)).advance).toBe(false)
	end)

	it("stops short of the Hand and never inside a keep-out", function()
		local walk = Npcs.List.Mabel.walk :: Npcs.Walk
		local home = walk.spots[1]
		local sx, sz =
			WalkUp.approachPoint(walk, home.x, home.z, home.x - 1.5, home.z - 6.4, A.stopDistance, home)
		expect(sx ~= nil).toBe(true)
		local left = math.sqrt(((home.x - 1.5) - (sx :: number)) ^ 2 + ((home.z - 6.4) - (sz :: number)) ^ 2)
		expect(left).toBeCloseTo(A.stopDistance, 3)
		-- already close: no walk
		expect((WalkUp.approachPoint(walk, home.x, home.z, home.x + 1, home.z, A.stopDistance, home))).toBe(
			nil
		)
		-- a Hand standing at the bell: she would have to stand in front of it
		local bell = walk.keepOut[1]
		expect((WalkUp.approachPoint(walk, home.x, home.z, bell.x - 4, bell.z, A.stopDistance, home))).toBe(
			nil
		)
	end)
end)

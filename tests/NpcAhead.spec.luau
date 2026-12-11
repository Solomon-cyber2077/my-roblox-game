local NpcAhead = require(Shared.Logic.NpcAhead)
local NpcQuest = require(Shared.Logic.NpcQuest)
local NpcDialogue = require(Shared.Logic.NpcDialogue)
local Quests = require(Shared.Config.NpcQuests)
local Npcs = require(Shared.Config.Npcs)
local Stations = require(Shared.Config.Stations)
local Tuning = require(Shared.Config.Tuning)

local DUTCH_QUESTS = { "DutchAheadOne", "DutchAheadTwo", "DutchAheadThree", "DutchStanding" }

-- Dutch switched on with every line slot filled by a stand-in (the errand text stays empty).
local function linesOnlyDutch(): any
	local def = table.clone(Npcs.List.Dutch) :: any
	def.enabled = true
	local lines = {}
	for i, line in Npcs.List.Dutch.lines do
		local copy = table.clone(line)
		copy.text = "stand-in " .. i
		table.insert(lines, copy)
	end
	def.lines = lines
	return def
end

local function receipt(coal: number, parts: number, relics: number): NpcAhead.Receipt
	return { coal = coal, parts = parts, relics = relics }
end

local function ctx(overrides: { [string]: any }): any
	local base: { [string]: any } = {
		inRun = true,
		travelling = true,
		stage = 1,
		failed = false,
		flags = {},
		choices = {},
		seen = {},
		heardThisRun = {},
		talks = 0,
	}
	for key, value in overrides do
		base[key] = value
	end
	return base
end

describe("NpcAhead", function()
	it("asks for each stop's strongest haul kind, and nothing it can't know", function()
		expect(NpcAhead.kindFor("CoalYard")).toBe("coal")
		expect(NpcAhead.kindFor("SignalWorks")).toBe("parts")
		expect(NpcAhead.kindFor("Viaduct")).toBe("relic")
		expect(NpcAhead.kindFor("Halt")).toBe("coal") -- a tie goes to the first kind
		expect(NpcAhead.kindFor("Infirmary")).toBe("relic") -- tools never count
		expect(NpcAhead.kindFor("CoalYard", true)).toBe("sealed")
		expect(NpcAhead.kindFor(nil)).toBe(nil)
		expect(NpcAhead.kindFor("Nowhere")).toBe(nil)
	end)

	it("gives every station on the ballot a kind Dutch wants", function()
		for _, id in Stations.Order do
			if Stations.List[id].weight > 0 then
				local kind = NpcAhead.kindFor(id)
				expect(kind ~= nil).toBe(true)
				for _, qid in DUTCH_QUESTS do
					expect(((Quests[qid].wants :: any)[kind :: string] or 0) > 0).toBe(true)
				end
			end
		end
	end)

	it("counts only what is banked once docked at the asked stop, then hands in once a leg", function()
		local leg = NpcAhead.newLeg()
		NpcAhead.turn(leg, "coal", "Coal Yard", 2)
		expect(NpcAhead.record(leg, receipt(10, 0, 0), 6)).toBe(false) -- still cruising: not counted
		expect(leg.brought).toBe(0)
		expect(NpcAhead.open(leg, 1)).toBe(false) -- docked somewhere else
		expect(NpcAhead.open(leg, 2)).toBe(true)
		NpcAhead.record(leg, receipt(4, 3, 1), 6) -- parts and relics don't count for coal
		expect(leg.brought).toBe(4)
		expect(leg.found).toBe(false)
		expect(NpcAhead.record(leg, receipt(2, 0, 0), 6)).toBe(true)
		expect(leg.found).toBe(true)
		expect(NpcAhead.hand(leg, 2)).toBe(false) -- one of two
		expect(NpcAhead.canHand(leg)).toBe(false)
		expect(NpcAhead.record(leg, receipt(9, 0, 0), 6)).toBe(false)
		NpcAhead.turn(leg, "relic", "Viaduct", 3)
		expect(leg.found).toBe(false)
		expect(leg.delivered).toBe(1)
		NpcAhead.open(leg, 3)
		NpcAhead.record(leg, receipt(0, 0, 1), 1)
		expect(NpcAhead.hand(leg, 2)).toBe(true)
	end)

	it("never opens a sealed stop's count, and a standing errand is never finished", function()
		local leg = NpcAhead.newLeg()
		NpcAhead.turn(leg, "sealed", "????", 4)
		expect(NpcAhead.open(leg, 4)).toBe(false)
		expect(NpcAhead.record(leg, receipt(50, 50, 5), 1)).toBe(false)
		NpcAhead.turn(leg, "parts", "Signal Works", 5)
		NpcAhead.open(leg, 5)
		NpcAhead.record(leg, receipt(0, 3, 0), 3)
		expect(NpcAhead.hand(leg, nil)).toBe(false)
		expect(leg.delivered).toBe(1)
	end)
end)

describe("Dutch, the second resident", function()
	it("ships switched off on every switch", function()
		expect(Npcs.List.Dutch.enabled).toBe(false)
		expect(Tuning.Npc.AheadErrands).toBe(false)
		expect(NpcQuest.live(Npcs.List.Dutch)).toBe(false)
		expect(NpcQuest.start("Dutch", { 1 }, { ahead = true })).toBe(nil)
	end)

	it("stays off while any owner line or errand slot is empty, even when switched on", function()
		local switchedOn = table.clone(Npcs.List.Dutch) :: any
		switchedOn.enabled = true
		expect(NpcQuest.linesReady(switchedOn)).toBe(false)
		expect(NpcQuest.startFor(switchedOn, { 1 }, { ahead = true })).toBe(nil)
		-- written lines alone are not enough: the errand text is the owner's too
		expect(NpcQuest.linesReady(linesOnlyDutch())).toBe(false)
		expect(NpcQuest.startFor(linesOnlyDutch(), { 1 }, { ahead = true })).toBe(nil)
	end)

	it("has a slot for every topic, every ask kind and the hand-in", function()
		local topics, asks, ids = {}, {}, {}
		for _, line in Npcs.List.Dutch.lines do
			expect(ids[line.id]).toBe(nil)
			ids[line.id] = true
			topics[line.topic] = true
			if line.topic == "Ahead" then
				asks[(line.when :: any).ask] = true
			end
		end
		for _, topic in NpcDialogue.REQUIRED_TOPICS do
			expect(topics[topic]).toBe(true)
		end
		for _, ask in NpcDialogue.AHEAD_ASKS do
			expect(asks[ask]).toBe(true)
		end
		expect(topics.Handed).toBe(true)
		for _, id in Npcs.List.Dutch.chain do
			expect(Quests[id].kind).toBe("Ahead")
		end
		expect(Quests.DutchAheadOne.count).toBe(1)
		expect(Quests.DutchAheadThree.count).toBe(3)
		expect(Quests.DutchStanding.count).toBe(nil)
	end)

	it("posts him in another car than Mabel's", function()
		local dutch = Npcs.List.Dutch.post :: any
		local mabel = Npcs.List.Mabel.post :: any
		expect(dutch ~= nil).toBe(true)
		expect(math.abs(dutch.x - mabel.x)).toBeGreaterThan(20)
	end)
end)

describe("NpcQuest with Ahead errands", function()
	it("turns, hands in and finishes a run errand after its count", function()
		local rq: any = {
			npc = "Dutch",
			quest = "DutchAheadTwo",
			stage = 2,
			status = "Offered",
			found = false,
			ahead = NpcAhead.newLeg(),
		}
		expect(NpcQuest.turn(rq, "coal", "Coal Yard", 1)).toBe(true)
		expect(NpcQuest.want(rq)).toBe((Quests.DutchAheadTwo.wants :: any).coal)
		expect(NpcQuest.vars(rq).station).toBe("Coal Yard")
		expect(NpcQuest.canHand(rq)).toBe(false) -- not taken on yet
		NpcQuest.accept(rq)
		NpcAhead.open(rq.ahead, 1)
		NpcAhead.record(rq.ahead, receipt(99, 0, 0), NpcQuest.want(rq))
		rq.found = rq.ahead.found
		expect(NpcQuest.canHand(rq)).toBe(true)
		expect(NpcQuest.hand(rq)).toBe(false)
		expect(rq.found).toBe(false)
		NpcQuest.turn(rq, "parts", "Signal Works", 2)
		NpcAhead.open(rq.ahead, 2)
		NpcAhead.record(rq.ahead, receipt(0, 99, 0), NpcQuest.want(rq))
		rq.found = rq.ahead.found
		expect(NpcQuest.hand(rq)).toBe(true)
		NpcQuest.complete(rq)
		expect(NpcQuest.turn(rq, "coal", "Coal Yard", 3)).toBe(false) -- a done errand asks no more
	end)

	it("never moves a stage for the standing errand", function()
		local rq: any = {
			npc = "Dutch",
			quest = "DutchStanding",
			stage = 4,
			status = "Active",
			found = false,
			standing = true,
		}
		expect(NpcQuest.credit(rq, 4).advance).toBe(false)
	end)

	it("fills line placeholders and leaves unknown ones", function()
		expect(NpcDialogue.fill("to {station}, {want} {haul}", { station = "Viaduct", want = 1, haul = "x" })).toBe(
			"to Viaduct, 1 x"
		)
		expect(NpcDialogue.fill("{nope} stays", { station = "a" })).toBe("{nope} stays")
		expect(NpcDialogue.fill("plain", nil)).toBe("plain")
	end)

	it("says the ask once a leg, matched on its kind, then the thanks", function()
		local lines: any = {
			{ id = "a_coal", topic = "Ahead", when = { ask = "coal" }, text = "c" },
			{ id = "a_relic", topic = "Ahead", when = { ask = "relic" }, text = "r" },
			{ id = "handed", topic = "Handed", text = "h" },
			{ id = "small", topic = "SmallTalk", text = "s" },
		}
		local c = ctx({ ask = "relic", seen = { small = true } })
		expect((NpcDialogue.pick(lines, c) :: any).id).toBe("a_relic")
		c.heardThisRun.a_relic = true
		expect((NpcDialogue.pick(lines, c) :: any).id).toBe("small")
		c.handed = true
		expect((NpcDialogue.pick(lines, c) :: any).id).toBe("handed")
		expect((NpcDialogue.pick(lines, ctx({ inRun = false, ask = "coal" })) :: any).id).toBe("small")
	end)
end)

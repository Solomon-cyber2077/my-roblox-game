--!strict
--[[
	The planted trees of a remade stop (Tuning.StationRemake.Parts Plan): eleven species, each in four
	forms (1 young, 2 mature, 3 old and stag-headed, 4 dead), so forty-four trees that read apart from the
	platform and from above: the oak's low spreading limbs, the ash's upswept ones, the elm's vase, the
	beech holding its dead copper leaves, birch in white clumps, the poplar's column, the pine's bare trunk
	and flat dark top, the yew's black cone, the pollard willow's knuckle of shoots, the crooked apple, the
	lime's dense red twig dome. Every tree also leans and turns by its own rng, so no two stand alike.

	Performance build: trunk, limbs, and a twig cloud or foliage mass, 5 to 12 parts. The trunk collides.
	The variant id comes from Config/StationPlans (variant = (species - 1) * Forms + form).

	Quality build (Builders/TownDetail, tagged Detail, from its own rng so the tree's own draws are
	unchanged): fine twigs off every limb and fork end and the leader, bark in the species' way (ridged,
	the birch's dark marks, the pine's plates, the beech smooth) and the root flare at the foot.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Kit = require(Shared.Visual.Kit)
local StationPlans = require(Shared.Config.StationPlans)
local TownDetail = require(script.Parent.TownDetail)
local TreeCrowns = require(script.Parent.TreeCrowns)
local Crowns = require(Shared.Visual.Crowns)

local rgb = Color3.fromRGB
local M = Enum.Material

type Species = {
	trunk: { number }, -- height range
	girth: number, -- trunk width per stud of height
	limbs: { number }, -- count range
	tilt: { number }, -- limb angle from upright, degrees
	reach: number, -- limb length as a share of the trunk
	from: number, -- where limbs leave the trunk (share of its height)
	bark: Color3,
	cloud: Color3?, -- the beech's held dead leaves, the poplar's column (others: twig colour, unused)
	cloudAlpha: number?,
	foliage: Color3?, -- evergreen: opaque masses instead
	stems: number?, -- several trunks from the root (birch clumps)
}

local SPECIES: { [string]: Species } = {
	Oak = {
		trunk = { 7, 9 },
		girth = 0.24,
		limbs = { 5, 6 },
		tilt = { 55, 78 },
		reach = 1.5,
		from = 0.7,
		bark = rgb(70, 61, 52),
		cloud = rgb(58, 48, 40),
	},
	Ash = {
		trunk = { 12, 15 },
		girth = 0.1,
		limbs = { 4, 5 },
		tilt = { 22, 38 },
		reach = 0.75,
		from = 0.6,
		bark = rgb(122, 118, 106),
		cloud = rgb(84, 80, 72),
		cloudAlpha = 0.55,
	},
	Elm = {
		trunk = { 10, 12 },
		girth = 0.13,
		limbs = { 4, 5 },
		tilt = { 28, 44 },
		reach = 1.2,
		from = 0.45,
		bark = rgb(78, 68, 58),
		cloud = rgb(62, 52, 46),
	},
	Beech = {
		trunk = { 8, 10 },
		girth = 0.18,
		limbs = { 5, 6 },
		tilt = { 35, 58 },
		reach = 1.1,
		from = 0.55,
		bark = rgb(132, 130, 122),
		cloud = rgb(96, 58, 36), -- the dead leaves a beech keeps all winter
		cloudAlpha = 0.55,
	},
	Birch = {
		trunk = { 13, 16 },
		girth = 0.05,
		limbs = { 3, 4 },
		tilt = { 18, 32 },
		reach = 0.45,
		from = 0.55,
		bark = rgb(204, 198, 186),
		cloud = rgb(92, 62, 62),
		cloudAlpha = 0.5,
		stems = 3,
	},
	Poplar = {
		trunk = { 18, 23 },
		girth = 0.06,
		limbs = { 4, 5 },
		tilt = { 6, 14 },
		reach = 0.5,
		from = 0.25,
		bark = rgb(96, 88, 76),
		cloud = rgb(70, 64, 46),
		cloudAlpha = 0.3,
	},
	Pine = {
		trunk = { 16, 20 },
		girth = 0.06,
		limbs = { 3, 4 },
		tilt = { 60, 80 },
		reach = 0.3,
		from = 0.78,
		bark = rgb(150, 92, 62),
		foliage = rgb(38, 50, 40),
	},
	Yew = {
		trunk = { 3, 4 },
		girth = 0.5,
		limbs = { 0, 0 },
		tilt = { 0, 0 },
		reach = 0,
		from = 1,
		bark = rgb(96, 60, 46),
		foliage = rgb(28, 38, 30),
	},
	Willow = {
		trunk = { 5, 6 },
		girth = 0.36,
		limbs = { 7, 9 },
		tilt = { 8, 26 },
		reach = 1.5,
		from = 1,
		bark = rgb(84, 76, 62),
		cloud = rgb(142, 128, 68), -- the young shoots off a pollard, yellow in the cold
		cloudAlpha = 0.45,
	},
	Apple = {
		trunk = { 4, 5 },
		girth = 0.26,
		limbs = { 4, 6 },
		tilt = { 50, 72 },
		reach = 1.4,
		from = 0.85,
		bark = rgb(104, 106, 88), -- lichened
		cloud = rgb(70, 62, 54),
		cloudAlpha = 0.45,
	},
	Lime = {
		trunk = { 11, 13 },
		girth = 0.12,
		limbs = { 5, 6 },
		tilt = { 25, 40 },
		reach = 0.8,
		from = 0.5,
		bark = rgb(88, 78, 66),
		cloud = rgb(104, 50, 40), -- red winter twigs
		cloudAlpha = 0.3,
	},
}

local DEAD_BARK = rgb(150, 142, 130)
local BIRCH_MARK = rgb(46, 42, 40)
local TWIG = 0.14 -- a twig's thickness at full size
local ROOT_REACH = 1.2 -- a root's greatest height over its base share of the stem

-- The highest a stem's roots climb up it; the bark detail starts above, clear of them.
local function rootTop(girth: number): number
	return (0.5 + girth * 0.8) * ROOT_REACH
end

-- Quality: the bark on a stem `girth` square and `sh` tall: a ridge (or plate) on two opposite faces;
-- the birch's dark marks, one to a face; the beech left smooth.
local function barkDetail(
	dd: TownDetail.D,
	stemCf: CFrame,
	girth: number,
	sh: number,
	name: string,
	color: Color3
)
	if name == "Beech" then
		return
	end
	local start = rootTop(girth) + 0.1
	local first = dd.rng:NextInteger(0, 3)
	for k = 0, 1 do
		local faceCf = stemCf * Kit.angles(0, ((first + k * 2) % 4) * 90, 0)
		if name == "Birch" then
			local len = math.min(girth - 0.2, dd.rng:NextNumber(0.2, 0.45))
			if len > 0.1 then
				local room = math.max(0, (girth - len) / 2 - 0.08)
				TownDetail.block(
					dd,
					Vector3.new(len, 0.09, 0.06),
					faceCf
						* CFrame.new(
							dd.rng:NextNumber(-room, room),
							math.max(start, sh * dd.rng:NextNumber(0.15, 0.6)),
							-(girth / 2 + 0.02)
						),
					BIRCH_MARK,
					M.Wood
				)
			end
		else
			local plate = name == "Pine"
			local wide = math.min(
				if plate then 0.32 elseif name == "Yew" then 0.3 else dd.rng:NextNumber(0.12, 0.2),
				girth - 0.16
			)
			local room = math.max(0, (girth - wide) / 2 - 0.08)
			local top = sh * 0.85
			local len = math.min(
				if plate then dd.rng:NextNumber(0.5, 0.8) else sh * dd.rng:NextNumber(0.3, 0.6),
				top - start
			)
			if len < 0.4 then
				continue
			end
			local y = start + dd.rng:NextNumber(0, top - start - len) + len / 2
			TownDetail.block(
				dd,
				Vector3.new(wide, len, 0.1),
				faceCf * CFrame.new(dd.rng:NextNumber(-room, room), y, -(girth / 2 + 0.03)),
				Kit.shade(color, if plate then 1.12 else 0.8),
				M.Wood
			)
		end
	end
end

-- Quality: three root buttresses round a stem's foot (one face left plain), sunk far enough that a
-- leaning tree's uphill roots still meet the ground.
local function roots(dd: TownDetail.D, stemCf: CFrame, girth: number, color: Color3)
	local plain = dd.rng:NextInteger(0, 3)
	for k = 0, 3 do
		if k == plain then
			continue
		end
		local turn = k * 90
		local high = rootTop(girth) * dd.rng:NextNumber(0.8 / ROOT_REACH, 1)
		local run = (0.4 + girth * 0.6) * dd.rng:NextNumber(0.8, 1.2)
		local sink = 0.1 + (girth / 2 + run) * 0.2
		TownDetail.wedge(
			dd,
			Vector3.new(girth * dd.rng:NextNumber(0.45, 0.6), high + sink, run),
			stemCf * Kit.angles(0, turn, 0) * CFrame.new(0, (high - sink) / 2, -(girth / 2 + run / 2)),
			color,
			M.Wood
		)
	end
end

-- Quality: a fine twig off a branch end `from` (its Y along the branch), splayed out from it, now and
-- then with a smaller twig of its own (`sub`: the chance).
local function twig(dd: TownDetail.D, from: CFrame, sub: number, scale: number, color: Color3)
	local len = dd.rng:NextNumber(1, 2.2) * scale
	local cf = from
		* Kit.angles(0, dd.rng:NextNumber(0, 360), 0)
		* Kit.angles(0, 0, dd.rng:NextNumber(18, 48))
	TownDetail.block(dd, Vector3.new(TWIG, len, TWIG), cf * CFrame.new(0, len / 2, 0), color, M.Wood)
	if dd.rng:NextNumber() < sub then
		local short = len * dd.rng:NextNumber(0.4, 0.6)
		local scf = cf
			* CFrame.new(0, len * dd.rng:NextNumber(0.45, 0.7), 0)
			* Kit.angles(0, dd.rng:NextNumber(0, 360), 0)
			* Kit.angles(0, 0, dd.rng:NextNumber(25, 45))
		TownDetail.block(
			dd,
			Vector3.new(TWIG * 0.7, short, TWIG * 0.7),
			scf * CFrame.new(0, short / 2, 0),
			color,
			M.Wood
		)
	end
end

local TreeVariety = {}

-- The species and form of a variant id.
function TreeVariety.decode(variant: number): (string, number)
	local forms = StationPlans.Forms
	local at = math.clamp((variant - 1) // forms + 1, 1, #StationPlans.Species)
	return StationPlans.Species[at], (variant - 1) % forms + 1
end

local function block(parent: Instance, size: Vector3, cf: CFrame, color: Color3, collide: boolean?)
	return Kit.block(parent, size, cf, color, { material = M.Wood, collide = collide == true })
end

-- A tree at `frame` (its foot): the variant's species and form, turned and leaned by `rng`.
function TreeVariety.build(parent: Instance, frame: CFrame, variant: number, rng: Random)
	local name, form = TreeVariety.decode(variant)
	local sp = SPECIES[name]
	local dd = TownDetail.new(parent, frame)
	local scale = if form == 1 then 0.6 elseif form == 3 then 1.12 else 1
	local dead = form == 4
	local bark = if dead then Kit.jitter(DEAD_BARK, 0.06, rng:NextNumber()) else sp.bark
	local h = rng:NextNumber(sp.trunk[1], sp.trunk[2]) * scale
	if dead then
		h *= rng:NextNumber(0.55, 0.8) -- the top broken out
	end
	local lean = if form >= 3 then rng:NextNumber(4, 11) else rng:NextNumber(0, 4)
	local base = frame * Kit.angles(0, rng:NextNumber(0, 360), 0) * Kit.angles(lean, 0, 0)
	local stems = if sp.stems and form ~= 1 then sp.stems else 1

	if name == "Yew" then
		-- a short split bole under a dark cone (clipped young, broad when old), brown when dead
		local width = 2.2 * scale
		block(parent, Vector3.new(width, h, width), base * CFrame.new(0, h / 2, 0), bark, true)
		barkDetail(dd, base, width, h, name, bark)
		roots(dd, base, width, bark)
		local tiers = if form == 1 then 3 elseif form == 3 then 2 else 3
		local spread = if form == 1 then 7 elseif form == 2 then 11 else 13
		local color = if dead
			then rgb(92, 70, 48)
			else Kit.jitter(sp.foliage :: Color3, 0.08, rng:NextNumber())
		local y = h * 0.5
		for k = 1, tiers do
			local d = spread * (1 - (k - 1) * 0.28) * rng:NextNumber(0.9, 1.1)
			local t = (if form == 1 then 5 else 6.5) * scale
			Kit.post(
				parent,
				t,
				d,
				base
					* CFrame.new(rng:NextNumber(-0.8, 0.8), y + t / 2, 0)
					* Kit.angles(rng:NextNumber(-3, 3), 0, rng:NextNumber(-3, 3)),
				color,
				{
					material = M.Grass,
					collide = false,
				}
			)
			y += t * 0.72
		end
		if form == 3 then -- the old tree split open, one half leaning out
			block(
				parent,
				Vector3.new(1.6, 5, 1.6),
				base * CFrame.new(2, 2.4, 0) * Kit.angles(0, 0, -24),
				bark
			)
		end
		return
	end

	for s = 1, stems do
		local stemCf = base
		local sh = h
		if stems > 1 then
			sh = h * (if s == 1 then 1 else rng:NextNumber(0.7, 0.9))
			stemCf = base
				* CFrame.new((s - 2) * 0.9, 0, rng:NextNumber(-0.6, 0.6))
				* Kit.angles(rng:NextNumber(-6, 6), 0, (s - 2) * 7)
		end
		local girth = math.max(sp.girth * sp.trunk[2] * scale, 0.5)
		if stems > 1 then
			girth *= 0.8
		end
		block(parent, Vector3.new(girth, sh, girth), stemCf * CFrame.new(0, sh / 2, 0), bark, true)
		barkDetail(dd, stemCf, girth, sh, name, bark)
		if s == 1 and form ~= 1 then
			roots(dd, stemCf, girth, bark)
		end
		-- the branch ends the Quality twigs grow from: every limb end (a third of those twigs forked
		-- again) and half the fork ends
		local ends: { { cf: CFrame, sub: number } } = {}

		-- the limbs, from `from` up the trunk, spread round it; a stag-headed tree has one bare dead limb
		-- standing up above the rest, a dead one only broken stubs
		local count = rng:NextInteger(sp.limbs[1], sp.limbs[2])
		if form == 1 then
			count = math.max(count - 2, 2)
		elseif dead then
			count = math.min(count, 3)
		end
		if stems > 1 then
			count = math.max(count - 1, 2)
		end
		local turn0 = rng:NextNumber(0, 360)
		local tips: { Vector3 } = {}
		for k = 1, count do
			local at = sh * (sp.from + (1 - sp.from) * (k - 1) / math.max(count, 1) * 0.8)
			local len = sh * sp.reach * rng:NextNumber(0.75, 1.15) * (if dead then 0.4 else 1)
			local tilt = rng:NextNumber(sp.tilt[1], sp.tilt[2])
			local turn = turn0 + k * (360 / count) + rng:NextNumber(-25, 25)
			local cf = stemCf * CFrame.new(0, at, 0) * Kit.angles(0, turn, 0) * Kit.angles(0, 0, -tilt)
			local thick = math.max(girth * 0.45, 0.3)
			block(parent, Vector3.new(thick, len, thick), cf * CFrame.new(0, len / 2, 0), bark)
			table.insert(tips, (cf * CFrame.new(0, len, 0)).Position)
			if not dead then
				table.insert(ends, { cf = cf * CFrame.new(0, len, 0), sub = 0.35 })
			end
			-- the limb forks once two thirds out, the fork turned up and away: the crown's silhouette comes
			-- from its branching (no leaf ball), so an oak's spread, an ash's upsweep and an elm's vase read
			if form == 2 or form == 3 then
				local fl = len * rng:NextNumber(0.5, 0.75)
				local fork = cf
					* CFrame.new(0, len * 0.65, 0)
					* Kit.angles(0, rng:NextNumber(-70, 70), 0)
					* Kit.angles(0, 0, rng:NextNumber(18, 38))
				-- the forks are Quality only: a phone's tree keeps its trunk and limbs (Builders/PhoneSlim)
				block(
					parent,
					Vector3.new(thick * 0.6, fl, thick * 0.6),
					fork * CFrame.new(0, fl / 2, 0),
					bark
				):AddTag("Detail")
				if not dead and dd.rng:NextNumber() < 0.5 then
					table.insert(ends, { cf = fork * CFrame.new(0, fl, 0), sub = 0 })
				end
			end
		end
		if not sp.foliage then
			local twigColor = if name == "Beech" then Kit.shade(sp.bark, 0.75) else sp.cloud or bark
			for _, e in ends do
				twig(dd, e.cf, if name == "Willow" then 0 else e.sub, scale, twigColor)
			end
		end
		if form == 3 then
			local len = sh * 0.45
			local cf = stemCf
				* CFrame.new(0, sh * 0.92, 0)
				* Kit.angles(0, rng:NextNumber(0, 360), 0)
				* Kit.angles(0, 0, 12)
			block(
				parent,
				Vector3.new(girth * 0.4, len, girth * 0.4),
				cf * CFrame.new(0, len / 2, 0),
				DEAD_BARK
			)
		end

		-- the crown's mass: the twig cloud (or the evergreen's foliage) over the limbs' ends
		if not dead and s == 1 then
			local top = (stemCf * CFrame.new(0, sh, 0)).Position
			local mid = top
			if #tips > 0 then
				local sum = Vector3.zero
				for _, tip in tips do
					sum += tip
				end
				mid = (sum / #tips + top) / 2
			end
			local radius = 0
			for _, tip in tips do
				radius = math.max(radius, (Vector3.new(tip.X, mid.Y, tip.Z) - mid).Magnitude)
			end
			radius = math.max(radius, 2.5 * scale)
			if sp.foliage then
				-- the pine's flat dark clumps at the top of its bare trunk
				local color = Kit.jitter(sp.foliage, 0.08, rng:NextNumber())
				for k = 1, if form == 1 then 1 else 2 do
					local d = (radius * 2 + 3) * rng:NextNumber(0.75, 1) * (if k == 2 then 0.7 else 1)
					local off = Vector3.new(rng:NextNumber(-2, 2), (k - 1) * 2.6, rng:NextNumber(-2, 2))
					Kit.post(
						parent,
						(2.6 * scale + 1) * rng:NextNumber(0.8, 1.2),
						d,
						CFrame.new(mid + off) * Kit.angles(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4)),
						color,
						{
							material = M.Grass,
							collide = false,
						}
					)
				end
			elseif name == "Poplar" then
				-- the column, solid (it was a see-through block: owner's run, 12-09, "the trees with leaves
				-- ... are transparent"), swapped for the poplar crown mesh once it loads
				local tall = sh * 0.8
				local wide = radius * 1.4 + 2
				local column = stemCf * CFrame.new(0, sh * 0.25 + tall / 2, 0)
				local mass = Kit.block(parent, Vector3.new(wide, tall, wide), column, sp.cloud :: Color3, {
					material = M.LeafyGrass,
					collide = false,
					shadow = false,
				})
				TreeCrowns.swap({ mass }, column, "crown_poplar")
			elseif name == "Beech" then
				-- the beech alone keeps a mass: the dead copper leaves it holds all winter, solid like the
				-- other stations' crowns (it was 55-70% see-through: owner's run, 12-09); the old tree's is
				-- thinner by being smaller, not by being clear
				local size = (radius * 2 + (if form == 1 then 1 else 3)) * (if form == 3 then 0.8 else 1)
				local at = CFrame.new(mid + Vector3.new(0, 1, 0))
				local ball = Kit.ball(parent, size, at, sp.cloud :: Color3, {
					material = M.LeafyGrass,
					collide = false,
					shadow = false,
				})
				TreeCrowns.swap({ ball }, at, Crowns.oak(at))
			end
		end
	end
	if dead and rng:NextNumber() < 0.5 then
		-- the top that broke out, lying where it fell
		local len = h * rng:NextNumber(0.3, 0.5)
		block(
			parent,
			Vector3.new(len, 0.9, 0.9),
			frame
				* Kit.angles(0, rng:NextNumber(0, 360), 0)
				* CFrame.new(len / 2 + 1.4, 0.3, 0)
				* Kit.angles(0, 0, 3),
			DEAD_BARK
		)
	end
end

return TreeVariety

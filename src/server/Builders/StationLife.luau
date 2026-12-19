--!strict
--[[
	Life at a remade stop (Tuning.StationLife, over Tuning.StationRemake): marks where crows perch and where the
	wind works on things (loose shutters, torn tarps over broken windows, the inn's hanging sign, gates left on
	their piers, dripping gutters, broken panes it whistles through, timbers that groan). Each mark is an
	Attachment named "Life" on a slab of the station, carrying its kind and seed as attributes; the crows and
	the moving pieces are made and moved on each client (Controllers/StationLifeController) from the life kit
	(Config/StationLife), which the server loads and publishes to ReplicatedStorage.LifeKit.

	So the server adds no part at all: what players and Hollows collide with, stand on or see through is the
	stop exactly as it was (`ALLCOLLIDE=1 lune run visibility`, base against `REMAKE=1 LIFE=1`).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Stations = require(Shared.Config.Stations)
local Buildings = require(Shared.Config.Buildings)
local Config = require(Shared.Config.StationLife)
local Life = require(Shared.Logic.StationLife)
local Rng = require(Shared.Util.Rng)
local Tuning = require(Shared.Config.Tuning)
local VillageDress = require(script.Parent.VillageDress)
local VillageKit = require(Shared.Config.VillageKit)

local StationLife = {}

-- set by the Lune export (.lune/visibility, LIFE=1) to mark a stop with the switch off
StationLife.force = false :: boolean

function StationLife.enabled(archetype: string): boolean
	local cfg = Tuning.StationLife
	return (cfg.Enabled or StationLife.force)
		and cfg.Archetypes[Stations.baseOf(archetype)] == true
		and VillageDress.enabled(archetype)
end

-- Loads every kit piece that has a mesh id and publishes it for the clients. Yields; call from a spawned thread.
function StationLife.Preload()
	if not Tuning.StationLife.Enabled then
		return
	end
	local ok, AssetService = pcall(function()
		return game:GetService("AssetService")
	end)
	if not ok or AssetService == nil then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("LifeKit") or Instance.new("Folder")
	folder.Name = "LifeKit"
	for name, piece in Config.Pieces do
		local id = piece.meshId
		if id and not folder:FindFirstChild(name) then
			local loaded, mesh = pcall(function()
				return (AssetService :: any):CreateMeshPartAsync(`rbxassetid://{id}`)
			end)
			if loaded and mesh then
				mesh.Name = name
				mesh.Size = Vector3.new(piece.size[1], piece.size[2], piece.size[3])
				mesh.Color = Color3.fromRGB(piece.color[1], piece.color[2], piece.color[3])
				mesh.Material = (Enum.Material :: any)[piece.material]
				mesh.Anchored = true
				mesh.CanCollide = false
				mesh.CanQuery = false
				mesh.CanTouch = false
				mesh.CastShadow = true
				mesh.Parent = folder
			else
				warn(`StationLife: {name} ({id}) did not load: {mesh}`)
			end
		end
	end
	folder.Parent = ReplicatedStorage
end

local function mark(
	host: BasePart,
	kind: string,
	world: CFrame,
	seed: number,
	extra: { [string]: any }?
): Attachment
	local a = Instance.new("Attachment")
	a.Name = "Life"
	a.CFrame = host.CFrame:ToObjectSpace(world)
	a:SetAttribute("Kind", kind)
	a:SetAttribute("Seed", seed % 100000)
	if extra then
		for key, value in extra do
			a:SetAttribute(key, value)
		end
	end
	a.Parent = host
	return a
end

-- the frame on a wall's outer face at local (x, y, z) of a building, its +Z out of the wall (VillageDress's)
local function onWall(frame: CFrame, axis: string, outward: number, x: number, y: number, z: number): CFrame
	local yaw = if axis == "X"
		then (if outward > 0 then 0 else math.pi)
		else (if outward > 0 then math.pi / 2 else -math.pi / 2)
	local face = Buildings.Wall / 2
	local px = x + (if axis == "Z" then outward * face else 0)
	local pz = z + (if axis == "X" then outward * face else 0)
	return frame * CFrame.new(px, y, pz) * CFrame.Angles(0, yaw, 0)
end

-- position along a wall (the coordinate a window or door sits at on it)
local function along(o: any): number
	return if o.axis == "X" then o.x else o.z
end

-- the widest-topped part of a prop at its top (a pier's cap, a chimney's top course): its top-face frame
local function ledge(prop: Instance, minWidth: number): (CFrame?, Vector3?)
	local best: BasePart? = nil
	local bestTop = -math.huge
	for _, part in prop:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 0.99 then
			local s = part.Size
			if math.min(s.X, s.Z) >= minWidth then
				local top = part.CFrame.Position.Y + s.Y / 2
				if top > bestTop then
					best, bestTop = part, top
				end
			end
		end
	end
	if best then
		return best.CFrame * CFrame.new(0, best.Size.Y / 2, 0), best.Size
	end
	return nil, nil
end

-- whether a point lies inside a part's box (a little grown)
local function inside(part: BasePart, p: Vector3, grow: number): boolean
	local q = part.CFrame:PointToObjectSpace(p)
	local h = part.Size / 2 + Vector3.new(grow, grow, grow)
	return math.abs(q.X) <= h.X and math.abs(q.Y) <= h.Y and math.abs(q.Z) <= h.Z
end

--[[
	Marks the stop. `plan` is LayoutGen's, `model` the built station (VillageDress already over it), `slabParts`
	its slabs and `L` its local-to-world frame function.
]]
function StationLife.dress(
	plan: any,
	model: Model,
	slabParts: { [number]: BasePart },
	L: (number, number, number) -> CFrame,
	breathe: (() -> ())?
)
	local cfg = Tuning.StationLife
	local host: BasePart? = nil
	for _, slab in plan.slabs do
		host = slabParts[slab.id]
		if host then
			break
		end
	end
	if host == nil then
		return
	end
	local base = host :: BasePart
	local seed = Rng.derive(plan.seed, "StationLife")
	local rng = Rng.new(seed)
	local spots: { Life.Spot } = {}
	local trees: { Life.Spot } = {} -- branch tips, picked apart so they don't crowd out the roofs
	local spotFrame: { [Life.Spot]: CFrame } = {}
	local function spot(frame: CFrame, roost: number, tree: boolean?)
		local p = frame.Position
		local s: Life.Spot = { x = p.X, y = p.Y, z = p.Z, roost = roost }
		table.insert(if tree then trees else spots, s)
		spotFrame[s] = frame
	end

	-- every colliding part, once, for the gates' sweep test
	local solids: { BasePart } = {}
	for index, part in model:GetDescendants() do
		if breathe and index % 128 == 0 then
			breathe()
		end
		if part:IsA("BasePart") and part.CanCollide then
			table.insert(solids, part)
		end
	end

	local shutters, tarps, panes, drips = 0, 0, 0, {}
	for _, building in plan.buildings do
		if breathe then
			breathe()
		end
		local bp = building.plan
		local def = Buildings.Defs[bp.kind or building.kind]
		local frame = L(building.x, 0, building.z)
		local roost = building.id
		local bseed = seed + building.id * 7919

		-- crows along the ridge, facing out over one slope or the other
		if def then
			local ridge = Life.ridge(
				bp,
				def.roofStyle,
				VillageKit.Pitch[def.roofMaterial],
				VillageKit.MaxRise,
				def.bellcote,
				Buildings.Wall
			)
			if ridge then
				local x = -ridge.half + 1.5
				while x <= ridge.half - 1.5 do
					local face = if rng:chance(0.5) then 0 else math.pi
					spot(
						frame
							* CFrame.new(x, ridge.y + 0.25, ridge.z)
							* CFrame.Angles(0, face + rng:range(-0.5, 0.5), 0),
						roost
					)
					x += 2.4
				end
				-- drips from the eaves' ends (the gutters sag there)
				local depth = (ridge.y - (bp.height + 1)) > 0 and (bp.outerZ + 1.2) or 0
				if depth > 0 and not bp.upper then
					for _, sx in { -1, 1 } do
						for _, sz in { -1, 1 } do
							table.insert(
								drips,
								frame
									* CFrame.new(
										sx * (bp.outerX - 0.8),
										bp.height + 0.6,
										ridge.z + sz * depth
									)
							)
						end
					end
				end
			end
		end

		-- timbers groaning inside
		mark(base, "Creak", frame * CFrame.new(0, (bp.height or 10) * 0.6, 0), bseed + 3)

		-- windows: a loose shutter beside some, a torn tarp over some broken ones, the wind in the rest
		for i, window in bp.windows or {} do
			local wseed = bseed + i * 131
			local at = onWall(frame, window.axis, window.outward, window.x, window.y0, window.z)
			local w, h = window.width, window.y1 - window.y0
			if window.glass == "Broken" and tarps < cfg.Tarps and rng:chance(0.5) then
				tarps += 1
				mark(base, "Tarp", at * CFrame.new(0, h + 0.25, 0.25), wseed, { Width = w, Height = h })
			elseif window.glass == "Broken" and panes < cfg.Panes then
				panes += 1
				mark(base, "Pane", at * CFrame.new(0, h / 2, 0.2), wseed)
			elseif shutters < cfg.ShutterCap and rng:chance(cfg.Shutters) then
				-- the hinge on whichever side has room: no other opening on that wall within a leaf's length
				local here = along(window)
				local room = { [-1] = true, [1] = true }
				for _, other in bp.windows do
					if other ~= window and other.axis == window.axis and other.outward == window.outward then
						local gap = (along(other) - here)
							* (if window.axis == "X" then 1 else -1)
							* window.outward
						local dist = math.abs(along(other) - here) - (w + other.width) / 2
						if dist < w / 2 + 1.2 and math.abs(other.y0 - window.y0) < h then
							room[if gap > 0 then 1 else -1] = false
						end
					end
				end
				for _, door in bp.doors or {} do
					if door.axis == window.axis and door.outward == window.outward and window.y0 < 8 then
						local gap = (along(door) - here)
							* (if window.axis == "X" then 1 else -1)
							* window.outward
						if math.abs(along(door) - here) - (w + door.width) / 2 < w / 2 + 1.2 then
							room[if gap > 0 then 1 else -1] = false
						end
					end
				end
				local side = if rng:chance(0.5) then -1 else 1
				if not room[side] then
					side = -side
				end
				if room[side] then
					shutters += 1
					-- side -1: hinged on the window's left (the leaf shuts toward +X); +1 on its right
					local hinge = at * CFrame.new(side * (w / 2 + 0.35), 0, 0.08)
					mark(base, "Shutter", hinge, wseed, { Width = w / 2 + 0.25, Height = h, Side = side })
				end
			end
		end

		-- the inn's sign, on a bracket beside its front door, high over anyone's head
		if bp.kind == "Inn" or building.kind == "Inn" then
			for _, door in bp.doors or {} do
				if door.exterior and door.y < 1 and (bp.height or 0) >= 10 then
					local y = math.min(bp.height - 3, 8.8) -- under the eaves, the board clear over a head
					local doorFrame = onWall(frame, door.axis, door.outward, door.x, 0, door.z)
					mark(base, "Sign", doorFrame * CFrame.new(door.width / 2 + 1.4, y, 0), bseed + 5)
					break
				end
			end
		end
	end

	-- chimney stacks (carried up by the remake, or BuildingBuilder's own)
	local chimneyTop = if VillageDress.has("ChimneyA") then 0.62 else 0
	local roostId = 1000
	for index, part in model:GetDescendants() do
		if breathe and index % 128 == 0 then
			breathe()
		end
		if
			part:IsA("BasePart")
			and (part.Name == "Stack" or (part.Name == "Chimney" and part.Transparency < 0.99))
		then
			roostId += 1
			local top = part.CFrame * CFrame.new(0, part.Size.Y / 2 + chimneyTop, 0)
			local edge = math.max(0.2, part.Size.X / 2 - 0.3)
			spot(
				top
					* CFrame.new(rng:range(-edge, edge), 0, part.Size.Z / 2 - 0.25)
					* CFrame.Angles(0, rng:range(-0.6, 0.6), 0),
				roostId
			)
		end
	end

	-- props: pier caps, burnt-out chimneys, dead trees' limbs; a gate left on some piers
	local gates = 0
	for _, prop in model:GetChildren() do
		if breathe then
			breathe()
		end
		if prop.Name == "GatePier" or prop.Name == "Chimney" then
			roostId += 1
			local top, size = ledge(prop, 2.5)
			if top and size then
				for _ = 1, 2 do
					local cx, cz = size.X / 2 - 0.35, size.Z / 2 - 0.35
					local corner = top
						* CFrame.new(rng:range(-cx, cx), 0, if rng:chance(0.5) then cz else -cz)
					spot(corner * CFrame.Angles(0, rng:range(0, math.pi * 2), 0), roostId)
				end
			end
			if prop.Name == "GatePier" and gates < cfg.GateCap and rng:chance(cfg.Gates) then
				-- the plinth gives the pier's own frame; try its four faces for a clear sweep
				local plinth: BasePart? = nil
				for _, part in prop:GetChildren() do
					if
						part:IsA("BasePart")
						and math.abs(part.Size.X - 4.1) < 0.01
						and math.abs(part.Size.Y - 0.6) < 0.01
					then
						plinth = part
					end
				end
				if plinth then
					local foot = plinth.CFrame * CFrame.new(0, -plinth.Size.Y / 2 + 0.02, 0)
					local near: { BasePart } = {}
					for _, part in solids do
						if
							not part:IsDescendantOf(prop)
							and (part.CFrame.Position - foot.Position).Magnitude < 12
						then
							if part.CFrame.Position.Y + part.Size.Y / 2 > foot.Position.Y + 0.4 then
								table.insert(near, part)
							end
						end
					end
					local first = rng:int(0, 3)
					for k = 0, 3 do
						local face = foot
							* CFrame.Angles(0, (first + k) * math.pi / 2, 0)
							* CFrame.new(1.75, 0, 0)
						local clear = true
						for a = 0, 1.5, 0.25 do
							for r = 0.6, 4.4, 0.6 do
								local p = (face * CFrame.Angles(0, -a, 0) * CFrame.new(r, 1.8, 0)).Position
								for _, part in near do
									if inside(part, p, 0.3) then
										clear = false
										break
									end
								end
								if not clear then
									break
								end
							end
							if not clear then
								break
							end
						end
						if clear then
							gates += 1
							mark(base, "Gate", face, seed + gates * 977, { Open = 1.5 })
							break
						end
					end
				end
			end
		elseif prop.Name == "DeadTree" then
			-- the old limbs (the remake redraws the tree and leaves them out; then its Perch points serve)
			roostId += 1
			for _, part in prop:GetChildren() do
				if part:IsA("BasePart") and part.Size.Y > 2 and part.Transparency < 0.99 then
					local up = part.CFrame.UpVector
					if up.Y < 0.95 and up.Y > 0.2 then -- a limb, not the trunk or a twig hanging down
						local tip = part.CFrame * CFrame.new(0, part.Size.Y * 0.4, 0)
						local p = tip.Position + Vector3.new(0, part.Size.X / 2, 0)
						spot(CFrame.new(p) * CFrame.Angles(0, rng:range(0, math.pi * 2), 0), roostId)
					end
				end
			end
		end
	end

	-- trees the remake redrew: the branch tips its tree kit marks (Attachments named "Perch" on the kept trunk)
	local treeRoost: { [Instance]: number } = {}
	for index, d in model:GetDescendants() do
		if breathe and index % 128 == 0 then
			breathe()
		end
		if d:IsA("Attachment") and d.Name == "Perch" and d.Parent and d.Parent:IsA("BasePart") then
			local trunk = d.Parent :: BasePart
			if treeRoost[trunk] == nil then
				roostId += 1
				treeRoost[trunk] = roostId
			end
			local p = (trunk.CFrame * d.CFrame).Position
			spot(CFrame.new(p) * CFrame.Angles(0, rng:range(0, math.pi * 2), 0), treeRoost[trunk], true)
		end
	end

	-- the crows: a seeded few of the spots, spaced, a handful to a roost at most; the order is the phones' cut
	-- (roofs and trees taken in turn, so a phone's first PhoneCrows are a mix of both)
	local inTrees = Life.pick(trees, seed + 1, cfg.TreeCrows, cfg.Spacing, cfg.PerRoost)
	local onRoofs = Life.pick(spots, seed, cfg.Crows - #inTrees, cfg.Spacing, cfg.PerRoost)
	local picked: { Life.Spot } = {}
	for i = 1, math.max(#inTrees, #onRoofs) do
		if onRoofs[i] then
			table.insert(picked, onRoofs[i])
		end
		if inTrees[i] then
			table.insert(picked, inTrees[i])
		end
	end
	for order, s in picked do
		mark(base, "Crow", spotFrame[s], seed + order * 389, { Roost = s.roost, Order = order })
	end

	-- drips: a seeded few of the eaves' ends
	for i = #drips, 2, -1 do
		local j = rng:int(1, i)
		drips[i], drips[j] = drips[j], drips[i]
	end
	for i = 1, math.min(cfg.Drips, #drips) do
		local d = drips[i]
		mark(
			base,
			"Drip",
			d,
			seed + i * 53,
			{ Fall = math.max(1, d.Position.Y - base.CFrame.Position.Y - base.Size.Y / 2) }
		)
	end
end

return StationLife

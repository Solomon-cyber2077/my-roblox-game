--!strict
-- Fixed-size records relative to the supporting slab. A page travels with that slab.
local StationTrim = { Tag = "StationTrim", PageSize = 32 }
local encoding = game:GetService("EncodingService")
local format = "<fffffffffffffffI2BBBBBB"
local stride = string.packsize(format)
local materials: { [number]: Enum.Material } = {}
local shapes: { [number]: Enum.PartType } = {}
for _, item in Enum.Material:GetEnumItems() do
	materials[item.Value] = item
end
for _, item in Enum.PartType:GetEnumItems() do
	shapes[item.Value] = item
end

local function byte(x: number): number
	return math.clamp(math.round(x * 255), 0, 255)
end

function StationTrim.encode(part: BasePart, base: BasePart): string
	local cf = base.CFrame:ToObjectSpace(part.CFrame)
	local x, y, z, a, b, c, d, e, f, g, h, i = cf:GetComponents()
	local s, t = part.Size, part.Color
	local shape = if part:IsA("Part") then part.Shape.Value else 15
	return string.pack(
		format,
		x,
		y,
		z,
		a,
		b,
		c,
		d,
		e,
		f,
		g,
		h,
		i,
		s.X,
		s.Y,
		s.Z,
		part.Material.Value,
		byte(t.R),
		byte(t.G),
		byte(t.B),
		byte(part.Transparency),
		byte(part.Reflectance),
		shape + (if part.CastShadow then 16 else 0)
	)
end

-- StringValue truncates binary at the first zero byte.
function StationTrim.serialize(records: { string }): string
	return buffer.tostring(encoding:Base64Encode(buffer.fromstring(table.concat(records))))
end

function StationTrim.read(page: StringValue): string
	return buffer.tostring(encoding:Base64Decode(buffer.fromstring(page.Value)))
end

function StationTrim.count(data: string): number
	return math.floor(#data / stride)
end

function StationTrim.draw(model: Model, data: string, index: number)
	local x, y, z, a, b, c, d, e, f, g, h, i, sx, sy, sz, m, r, green, blue, alpha, shine, flags =
		string.unpack(format, data, 1 + (index - 1) * stride)
	local shape = flags % 16
	local part: BasePart = if shape == 15 then Instance.new("WedgePart") else Instance.new("Part")
	if part:IsA("Part") then
		part.Shape = shapes[shape]
	end
	part.Name = "Trim"
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Anchored = true
	part.CastShadow = flags >= 16
	part.Size = Vector3.new(sx, sy, sz)
	part.Material = materials[m]
	part.Color = Color3.fromRGB(r, green, blue)
	part.Transparency = alpha / 255
	part.Reflectance = shine / 255
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	local offset = CFrame.new(x, y, z, a, b, c, d, e, f, g, h, i)
	part.CFrame = model.WorldPivot * offset
	part.Parent = model
end

return StationTrim

--[[
	=====================================================================
	 PURPLE FUSION  -  VFX TEST SCENE  v2  (Roblox / Luau)
	=====================================================================
	 NEU in v2:
	   - Prozedurale High-Detail-Texturen zur Laufzeit (EditableImage):
	     Domain-Warp-Rauch, 4x4-Erosions-Flipbook, Noise-Ring, Elektro-Strip,
	     Flow-Ribbon, Star-Flare, Plasma-Pattern, Stein-Albedo, Scorch, Grain,
	     echte radiale Vignette
	   - Prozedurale High-Poly-Meshes (EditableMesh):
	     kannelierte, verwitterte Saeulen, Noise-Felsen, Fels-Debris,
	     animierte, sich verformende Plasma-Huellen um jeden Orb
	   - Orbs: 7-8 Geometrie-Layer + 8 Partikel-Layer + Fresnel-Rim (Highlight)
	   - Boden: Stein-Texturen, Scorch-Trench + HDR-Glow ueber SurfaceGui

	 Setup:
	   1. LocalScript in  StarterPlayer > StarterPlayerScripts
	   2. Studio:  Lighting.Technology = Future
	   3. Grafikqualitaet 8-10
	   4. Play  ->  kurzer Generierungs-Screen, dann Teleport in die Arena

	 Steuerung:  E = Aktivieren   R = Auto-Loop   T = Reset   (Mobile: CAST)

	 Fallback: Falls EditableImage/EditableMesh nicht verfuegbar sind
	 (z.B. veroeffentlichtes Spiel ohne verifizierten Account), nutzt das
	 Script automatisch Roblox-Standardtexturen und Part-Geometrie.
	=====================================================================
]]

--// SERVICES ----------------------------------------------------------------
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local TweenService     = game:GetService("TweenService")
local Lighting         = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")
local AssetService     = game:GetService("AssetService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

--// CONFIG ------------------------------------------------------------------
local CFG = {
	ArenaOrigin      = Vector3.new(0, 300, 0),
	Key              = Enum.KeyCode.E,
	LoopKey          = Enum.KeyCode.R,
	ResetKey         = Enum.KeyCode.T,

	Blue             = Color3.fromRGB(70, 150, 255),
	BlueCore         = Color3.fromRGB(210, 238, 255),
	BlueDark         = Color3.fromRGB(10, 25, 70),
	Red              = Color3.fromRGB(255, 45, 60),
	RedCore          = Color3.fromRGB(255, 220, 210),
	RedDark          = Color3.fromRGB(70, 8, 14),
	Purple           = Color3.fromRGB(160, 70, 255),
	PurpleCore       = Color3.fromRGB(248, 232, 255),
	PurpleDark       = Color3.fromRGB(35, 8, 70),

	BaseFOV          = 70,
	ProjectileRange  = 150,
	ProjectileTime   = 1.15,
	ProjectileRadius = 7,

	UseProceduralTextures = true,
	UseProceduralMeshes   = true,
}

-- Fallback-Texturen (in jeder Roblox-Installation enthalten)
local FALLBACK = {
	spark   = "rbxasset://textures/particles/sparkles_main.dds",
	smoke   = "rbxasset://textures/particles/smoke_main.dds",
	core    = "rbxasset://textures/particles/explosion01_core_main.dds",
	implode = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	shock   = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
}

local O       = CFG.ArenaOrigin
local FLOOR_Y = O.Y
local PARK    = CFrame.new(0, 1e4, 0)

--// UTIL --------------------------------------------------------------------
local warnedProps = {}
local function safeSet(inst, k, v)
	local ok, err = pcall(function() inst[k] = v end)
	if not ok then
		local key = inst.ClassName .. "." .. tostring(k)
		if not warnedProps[key] then
			warnedProps[key] = true
			warn("[VFX] " .. key .. ": " .. tostring(err))
		end
	end
	return ok
end

local function create(className, props)
	local inst = Instance.new(className)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then parent = v else safeSet(inst, k, v) end
	end
	if parent then inst.Parent = parent end
	return inst
end

local function ns(points)
	local kps = {}
	for _, p in ipairs(points) do table.insert(kps, NumberSequenceKeypoint.new(p[1], p[2], p[3] or 0)) end
	return NumberSequence.new(kps)
end

local function cs(points)
	local kps = {}
	for _, p in ipairs(points) do table.insert(kps, ColorSequenceKeypoint.new(p[1], p[2])) end
	return ColorSequence.new(kps)
end

local function lerp(a, b, t) return a + (b - a) * t end
local function smooth(e0, e1, x)
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end
local function easeOutCubic(t) return 1 - (1 - t) ^ 3 end
local function easeInOutCubic(t)
	if t < 0.5 then return 4 * t * t * t end
	return 1 - ((-2 * t + 2) ^ 3) / 2
end
local function easeOutBack(t)
	local c1 = 1.70158
	return 1 + (c1 + 1) * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
end

local function randUnit()
	local z = math.random() * 2 - 1
	local th = math.random() * math.pi * 2
	local r = math.sqrt(1 - z * z)
	return Vector3.new(r * math.cos(th), r * math.sin(th), z)
end

local function basis(axis)
	local ref = math.abs(axis.Y) < 0.95 and Vector3.yAxis or Vector3.xAxis
	local u = axis:Cross(ref).Unit
	return u, axis:Cross(u).Unit
end

local function tween(inst, t, props, style, dir)
	local tw = TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function fbm3(x, y, z, oct)
	local sum, amp, freq, norm = 0, 0.5, 1, 0
	for _ = 1, oct do
		sum += math.noise(x * freq, y * freq, z * freq) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.03
	end
	return sum / norm
end

-- in u nahtlos kachelbar (Sampling auf Kreis im 3D-Noise)
local function fbmTileU(u, v, sx, sy, seed, oct)
	local a = u * math.pi * 2
	return fbm3(math.cos(a) * sx + seed, v * sy, math.sin(a) * sx - seed, oct)
end

--// LOADING OVERLAY ------------------------------------------------------------
local playerGui = player:WaitForChild("PlayerGui")
for _, n in ipairs({ "VFX_Overlay", "VFX_Loading" }) do
	local g = playerGui:FindFirstChild(n)
	if g then g:Destroy() end
end
local loadGui = create("ScreenGui", { Name = "VFX_Loading", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 100, Parent = playerGui })
local loadBg = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(6, 4, 12), BorderSizePixel = 0, Parent = loadGui })
local loadText = create("TextLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 18,
	TextColor3 = Color3.fromRGB(200, 180, 255), Text = "Generiere VFX-Assets ...", Parent = loadBg,
})
local function status(s) loadText.Text = s end

--// PROCEDURAL TEXTURES (EditableImage) ----------------------------------------
local IMG = {}
local imagesOk = CFG.UseProceduralTextures

local function q8(c) return math.clamp(math.floor(c * 255 + 0.5), 0, 255) end

local function bake(w, h, fn)
	if not imagesOk then return nil end
	local okImg, img = pcall(function() return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) }) end)
	if not okImg or not img then
		imagesOk = false
		warn("[VFX] EditableImage nicht verfuegbar -> Fallback-Texturen. " .. tostring(img))
		return nil
	end
	local buf = buffer.create(w * h * 4)
	local i = 0
	local okFill, err = pcall(function()
		for y = 0, h - 1 do
			local v = (y + 0.5) / h
			for x = 0, w - 1 do
				local r, g, b, a = fn((x + 0.5) / w, v, x, y)
				buffer.writeu8(buf, i, q8(r))
				buffer.writeu8(buf, i + 1, q8(g))
				buffer.writeu8(buf, i + 2, q8(b))
				buffer.writeu8(buf, i + 3, q8(a))
				i += 4
			end
			if y % 24 == 0 then task.wait() end
		end
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), buf)
	end)
	if not okFill then
		warn("[VFX] Textur-Bake fehlgeschlagen: " .. tostring(err))
		return nil
	end
	return img
end

local function contentOf(img)
	if not img then return nil end
	local ok, c = pcall(Content.fromObject, img)
	return ok and c or nil
end

local function setTex(inst, img, fallback)
	local c = contentOf(img)
	if c and pcall(function() inst.TextureContent = c end) then return true end
	if fallback then safeSet(inst, "Texture", fallback) end
	return false
end

local function setImage(label, img, fallback)
	local c = contentOf(img)
	if c and pcall(function() label.ImageContent = c end) then return true end
	if fallback then label.Image = fallback end
	return false
end

local function cloud(u, v, seed)
	local qx = fbm3(u * 3, v * 3, seed, 3)
	local qy = fbm3(u * 3 + 5.2, v * 3 + 1.3, seed, 3)
	return fbm3(u * 4 + qx * 2.2, v * 4 + qy * 2.2, seed + 7, 4) * 1.7 + 0.5
end

local function generateTextures()
	status("Texturen: Glow / Streak / Flare ...")
	IMG.glow = bake(128, 128, function(u, v)
		local d = math.sqrt((u - 0.5) ^ 2 + (v - 0.5) ^ 2) * 2
		local a = math.clamp(1 - d, 0, 1)
		return 1, 1, 1, a * a * (0.55 + 0.45 * a)
	end)

	IMG.streak = bake(64, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local l = math.clamp(1 - math.abs(dy), 0, 1) ^ 1.3
		local core = math.exp(-dx * dx * 220) * l
		local a = math.clamp(math.exp(-dx * dx * 28) * l * 0.7 + core, 0, 1)
		local c = 0.78 + 0.22 * core
		return c, c, c, a
	end)

	IMG.star = bake(128, 128, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local d = math.sqrt(dx * dx + dy * dy)
		local g = math.clamp(1 - d, 0, 1) ^ 3
		local rays = math.exp(-math.abs(dx) * 30) * math.clamp(1 - math.abs(dy), 0, 1) ^ 2
			+ math.exp(-math.abs(dy) * 30) * math.clamp(1 - math.abs(dx), 0, 1) ^ 2
		local diag = (math.exp(-math.abs(dx - dy) * 34) + math.exp(-math.abs(dx + dy) * 34)) * math.clamp(1 - d, 0, 1) ^ 3 * 0.45
		return 1, 1, 1, math.clamp(g * 0.9 + rays * 0.8 + diag, 0, 1)
	end)

	status("Texturen: Domain-Warp-Rauch ...")
	IMG.wisp = bake(256, 256, function(u, v)
		local d = math.sqrt((u - 0.5) ^ 2 + (v - 0.5) ^ 2) * 2
		local m = math.clamp(1 - d, 0, 1) ^ 1.2
		local n = cloud(u, v, 1.7)
		local a = smooth(0.22, 0.85, n * m * 1.25 + m * 0.12)
		local c = 0.68 + 0.32 * math.clamp(n, 0, 1)
		return c, c, c, a
	end)

	status("Texturen: Erosions-Flipbook (16 Frames) ...")
	IMG.erode = bake(256, 256, function(_, _, x, y)
		local f = (y // 64) * 4 + (x // 64)
		local t = f / 15
		local lu, lv = (x % 64 + 0.5) / 64, (y % 64 + 0.5) / 64
		local s = 0.82 + 0.28 * t
		local cu, cv = (lu - 0.5) / s + 0.5, (lv - 0.5) / s + 0.5
		local d = math.sqrt((cu - 0.5) ^ 2 + (cv - 0.5) ^ 2) * 2
		local m = math.clamp(1 - d, 0, 1) ^ 1.1
		local n = cloud(cu * 0.85, cv * 0.85, 3.3 + t * 0.5)
		local dens = n * m * 1.35
		local thr = 0.06 + t * 0.78
		local a = smooth(thr, thr + 0.12, dens)
		local edge = smooth(thr, thr + 0.04, dens) - smooth(thr + 0.06, thr + 0.22, dens)
		local c = math.clamp(0.62 + 0.38 * n + math.max(edge, 0) * 0.7, 0, 1)
		return c, c, c, a
	end)

	status("Texturen: Shockwave-Ring ...")
	IMG.ring = bake(256, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local d = math.sqrt(dx * dx + dy * dy)
		local ang = math.atan2(dy, dx)
		local br = fbm3(math.cos(ang) * 2.5, math.sin(ang) * 2.5, d * 3, 4) * 1.6 + 0.5
		local ring = math.exp(-((d - 0.8) / 0.065) ^ 2)
		local inner = math.exp(-((d - 0.66) / 0.2) ^ 2) * 0.3
		return 1, 1, 1, math.clamp(ring * (0.4 + 0.8 * br) + inner * br, 0, 1)
	end)

	status("Texturen: Elektro / Flow-Ribbons ...")
	IMG.electric = bake(256, 64, function(u, v)
		local o1 = fbmTileU(u, 0, 1.6, 1, 11, 4) * 0.55
		local o2 = fbmTileU(u, 0, 3.4, 1, 23, 3) * 0.42
		local d1, d2 = math.abs(v - 0.5 - o1), math.abs(v - 0.5 - o2)
		local a = math.exp(-(d1 / 0.028) ^ 2) + 0.35 * math.exp(-(d1 / 0.12) ^ 2) + 0.55 * math.exp(-(d2 / 0.018) ^ 2)
		return 1, 1, 1, math.clamp(a, 0, 1)
	end)

	IMG.flow = bake(256, 64, function(u, v)
		local n = fbmTileU(u, v, 1.2, 5, 31, 4) * 1.7 + 0.5
		local edge = math.sin(math.pi * v) ^ 0.8
		local c = 0.72 + 0.28 * n
		return c, c, c, math.clamp(smooth(0.22, 0.82, n) * edge, 0, 1)
	end)

	status("Texturen: Plasma-Pattern ...")
	IMG.plasma = bake(256, 256, function(u, v)
		local w = fbmTileU(u, v, 1.5, 3, 41, 3)
		local n = fbmTileU(u + w * 0.15, v + w * 0.3, 2.5, 6, 47, 4)
		local ridge = math.clamp(1 - math.abs(n * 2.3), 0, 1) ^ 4
		local c = math.clamp(ridge * 0.95 + (n * 1.5 + 0.5) * 0.22, 0, 1)
		return c, c, c, 1
	end)

	status("Texturen: Stein-Albedo ...")
	IMG.stone = bake(256, 256, function(u, v)
		local function base(x, y)
			local n = fbm3(x * 6, y * 6, 3.1, 4)
			local r = math.clamp(1 - math.abs(fbm3(x * 4 + 9, y * 4, 8.7, 3) * 2.4), 0, 1) ^ 10
			return n, r
		end
		local n1, r1 = base(u, v)
		local n2, r2 = base(u - 1, v)
		local n3, r3 = base(u, v - 1)
		local n4, r4 = base(u - 1, v - 1)
		local w1, w2, w3, w4 = (1 - u) * (1 - v), u * (1 - v), (1 - u) * v, u * v
		local n = n1 * w1 + n2 * w2 + n3 * w3 + n4 * w4
		local r = r1 * w1 + r2 * w2 + r3 * w3 + r4 * w4
		local speck = math.noise(u * 90, v * 90, 2.2) > 0.42 and 0.1 or 0
		local c = math.clamp(0.42 + n * 0.85 - r * 0.32 + speck, 0.05, 1)
		return c * 0.94, c * 0.92, c, 1
	end)

	status("Texturen: Scorch / Glow / Screen ...")
	IMG.scorch = bake(128, 256, function(u, v)
		local n = fbmTileU(v, u, 2, 4, 61, 4)
		local e = 1 - math.abs(u - 0.5) * 2
		local a = smooth(0.0, 0.5, e + n * 0.6)
		local c = 0.06 + 0.08 * (n + 0.5)
		return c * 0.9, c * 0.8, c * 1.15, a * 0.95
	end)

	IMG.trenchGlow = bake(128, 256, function(u, v)
		local n = fbmTileU(v, u, 3, 3, 71, 3) * 1.6 + 0.5
		local x = u - 0.5 + (n - 0.5) * 0.08
		local a = math.exp(-(x / 0.07) ^ 2) * (0.55 + 0.45 * n) + math.exp(-(x / 0.22) ^ 2) * 0.28
		return 1, 1, 1, math.clamp(a, 0, 1)
	end)

	local grng = Random.new(5)
	IMG.grain = bake(128, 128, function()
		local g = grng:NextNumber()
		return g, g, g, 1
	end)

	IMG.vignette = bake(256, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local d = math.sqrt(dx * dx * 0.85 + dy * dy)
		return 0, 0, 0, smooth(0.55, 1.4, d) ^ 1.15
	end)

	IMG.edge = bake(256, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		return 1, 1, 1, smooth(0.75, 1.38, math.sqrt(dx * dx + dy * dy))
	end)
end

if CFG.UseProceduralTextures then generateTextures() end

--// PROCEDURAL MESHES (EditableMesh) -------------------------------------------
local meshesOk = CFG.UseProceduralMeshes

local function newMesh()
	if not meshesOk then return nil end
	local ok, em = pcall(function() return AssetService:CreateEditableMesh() end)
	if ok and em then return em end
	meshesOk = false
	warn("[VFX] EditableMesh nicht verfuegbar -> Part-Fallback. " .. tostring(em))
	return nil
end

local function autoNormal(em, fallbackDir)
	local ok, id = pcall(function() return em:AddNormal() end)
	if ok and id then return id end
	return em:AddNormal(fallbackDir)
end

local function meshPart(em, props)
	if not em then return nil end
	local ok, mp = pcall(function() return AssetService:CreateMeshPartAsync(Content.fromObject(em)) end)
	if not ok or not mp then
		warn("[VFX] CreateMeshPartAsync: " .. tostring(mp))
		return nil
	end
	local parent
	for k, v in pairs(props) do
		if k == "Parent" then parent = v else safeSet(mp, k, v) end
	end
	if parent then mp.Parent = parent end
	return mp
end

-- UV-Kugel mit geteilten Vertices + glatten Auto-Normalen. posFn(dir, u, v) -> Vector3
local function buildSphere(segU, segV, posFn, boundR)
	local em = newMesh()
	if not em then return nil end
	local ok, res = pcall(function()
		local grid, vids, nrm = {}, {}, {}
		for j = 0, segV do
			grid[j] = {}
			local phi = math.pi * j / segV
			for i = 0, segU - 1 do
				local th = 2 * math.pi * i / segU
				local dir = Vector3.new(math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th))
				local id = em:AddVertex(posFn(dir, i / segU, j / segV))
				grid[j][i] = id
				nrm[id] = autoNormal(em, dir)
				table.insert(vids, { id = id, dir = dir })
			end
		end
		local uv = {}
		for j = 0, segV do
			uv[j] = {}
			for i = 0, segU do uv[j][i] = em:AddUV(Vector2.new(i / segU, j / segV)) end
		end
		for j = 0, segV - 1 do
			for i = 0, segU - 1 do
				local i2 = (i + 1) % segU
				local a, b, c, d = grid[j][i], grid[j][i2], grid[j + 1][i], grid[j + 1][i2]
				if j ~= 0 then
					local f = em:AddTriangle(a, b, c)
					em:SetFaceNormals(f, { nrm[a], nrm[b], nrm[c] })
					em:SetFaceUVs(f, { uv[j][i], uv[j][i + 1], uv[j + 1][i] })
				end
				if j ~= segV - 1 then
					local f = em:AddTriangle(b, d, c)
					em:SetFaceNormals(f, { nrm[b], nrm[d], nrm[c] })
					em:SetFaceUVs(f, { uv[j][i + 1], uv[j + 1][i + 1], uv[j + 1][i] })
				end
			end
		end
		-- stabile Bounds fuer animierte Huellen (nicht trianguliert)
		if boundR then
			for _, ax in ipairs({ Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }) do
				em:AddVertex(ax * boundR)
			end
		end
		return vids
	end)
	if not ok then
		warn("[VFX] buildSphere: " .. tostring(res))
		return nil
	end
	return em, res
end

-- Gedrechselte Saeule: Basis-Torus, Entasis, 18 Kanneluren, Erosions-Abplatzer, Kapitell
local function buildColumn(seed)
	local em = newMesh()
	if not em then return nil end
	local ok, res = pcall(function()
		local NA = 44
		local ys = {}
		for k = 0, 12 do table.insert(ys, 0.13 * k / 12) end
		for k = 1, 14 do table.insert(ys, 0.13 + 0.73 * k / 14) end
		for k = 1, 12 do table.insert(ys, 0.86 + 0.14 * k / 12) end
		local function bump(y, c, w) return math.exp(-((y - c) / w) ^ 2) end
		local maxR = 0
		local grid, nrm = {}, {}
		for j, y in ipairs(ys) do
			grid[j] = {}
			local baseR = (1 - 0.07 * y) + 0.32 * bump(y, 0.03, 0.028) + 0.16 * bump(y, 0.085, 0.014)
				+ 0.15 * bump(y, 0.9, 0.014) + 0.34 * bump(y, 0.965, 0.03)
			local shaft = smooth(0.1, 0.13, y) * (1 - smooth(0.86, 0.89, y))
			for i = 0, NA - 1 do
				local th = 2 * math.pi * i / NA
				local flute = ((0.5 + 0.5 * math.cos(th * 18)) ^ 3) * 0.065 * shaft
				local n = fbm3(math.cos(th) * 1.6 + seed, y * 6, math.sin(th) * 1.6 - seed, 4)
				local chip = math.max(0, n - 0.16) * 0.9
				local r = baseR * (1 - flute) * (1 - chip)
				maxR = math.max(maxR, r)
				local id = em:AddVertex(Vector3.new(math.cos(th) * r, y, math.sin(th) * r))
				grid[j][i] = id
				nrm[id] = autoNormal(em, Vector3.new(math.cos(th), 0, math.sin(th)))
			end
		end
		local uv = {}
		for j, y in ipairs(ys) do
			uv[j] = {}
			for i = 0, NA do uv[j][i] = em:AddUV(Vector2.new(i / NA * 2, y * 3)) end
		end
		for j = 1, #ys - 1 do
			for i = 0, NA - 1 do
				local i2 = (i + 1) % NA
				local a, b, c, d = grid[j][i], grid[j][i2], grid[j + 1][i], grid[j + 1][i2]
				local f1 = em:AddTriangle(a, c, b)
				em:SetFaceNormals(f1, { nrm[a], nrm[c], nrm[b] })
				em:SetFaceUVs(f1, { uv[j][i], uv[j + 1][i], uv[j][i + 1] })
				local f2 = em:AddTriangle(b, c, d)
				em:SetFaceNormals(f2, { nrm[b], nrm[c], nrm[d] })
				em:SetFaceUVs(f2, { uv[j][i + 1], uv[j + 1][i], uv[j + 1][i + 1] })
			end
		end
		local cuv = em:AddUV(Vector2.new(0.5, 0.5))
		local cb = em:AddVertex(Vector3.new(0, 0, 0))
		local ct = em:AddVertex(Vector3.new(0, 1, 0))
		local nb, nt = em:AddNormal(-Vector3.yAxis), em:AddNormal(Vector3.yAxis)
		for i = 0, NA - 1 do
			local i2 = (i + 1) % NA
			local f1 = em:AddTriangle(cb, grid[1][i], grid[1][i2])
			em:SetFaceNormals(f1, { nb, nb, nb })
			em:SetFaceUVs(f1, { cuv, cuv, cuv })
			local f2 = em:AddTriangle(ct, grid[#ys][i2], grid[#ys][i])
			em:SetFaceNormals(f2, { nt, nt, nt })
			em:SetFaceUVs(f2, { cuv, cuv, cuv })
		end
		return maxR
	end)
	if not ok then
		warn("[VFX] buildColumn: " .. tostring(res))
		return nil
	end
	return em, res
end

local function rockPos(seed)
	return function(dir)
		local n = fbm3(dir.X * 1.6 + seed, dir.Y * 1.6, dir.Z * 1.6 - seed, 4)
		local ridge = math.clamp(1 - math.abs(fbm3(dir.X * 3.5, dir.Y * 3.5 + seed, dir.Z * 3.5, 3) * 2.2), 0, 1) ^ 3
		local r = 1 + n * 0.6 + ridge * 0.12
		local p = dir * r
		if p.Y < -0.3 then p = Vector3.new(p.X, -0.3 + (p.Y + 0.3) * 0.15, p.Z) end
		return Vector3.new(p.X * 1.15, p.Y * 0.8, p.Z)
	end
end

local COLUMN_MESHES, ROCK_MESHES = {}, {}
if meshesOk then
	status("Meshes: kannelierte Saeulen ...")
	for k = 1, 3 do
		local em, maxR = buildColumn(k * 3.7)
		if em then table.insert(COLUMN_MESHES, { em = em, maxR = maxR }) end
		task.wait()
	end
	status("Meshes: Noise-Felsen ...")
	for k = 1, 4 do
		local em = buildSphere(28, 18, rockPos(k * 5.3))
		if em then table.insert(ROCK_MESHES, em) end
		task.wait()
	end
end

--// TIME SYSTEM (Hitstop-faehig) ---------------------------------------------
local timeScale = 1
local updaters = {}
local function addUpdater(fn) updaters[fn] = true end

local function animate(duration, step, onDone)
	local t = 0
	addUpdater(function(dt)
		t += dt
		local a = math.clamp(t / duration, 0, 1)
		step(a, dt)
		if a >= 1 then
			if onDone then onDone() end
			return false
		end
		return true
	end)
end

local function scaledWait(seconds)
	local acc = 0
	while acc < seconds do acc += RunService.Heartbeat:Wait() * timeScale end
end

RunService.RenderStepped:Connect(function(rawDt)
	local dt = math.min(rawDt, 1 / 20) * timeScale
	local list = {}
	for fn in pairs(updaters) do table.insert(list, fn) end
	for _, fn in ipairs(list) do
		local ok, keep = pcall(fn, dt)
		if not ok then
			warn("[VFX] updater: " .. tostring(keep))
			updaters[fn] = nil
		elseif keep == false then
			updaters[fn] = nil
		end
	end
end)

--// POOL ------------------------------------------------------------------------
local Pool = {}
Pool.__index = Pool
function Pool.new(factory, reset, prewarm)
	local self = setmetatable({ free = {}, factory = factory, reset = reset }, Pool)
	for i = 1, prewarm or 0 do
		table.insert(self.free, factory())
		if i % 10 == 0 then task.wait() end
	end
	return self
end
function Pool:get() return table.remove(self.free) or self.factory() end
function Pool:release(obj)
	if self.reset then self.reset(obj) end
	table.insert(self.free, obj)
end

--// SCENE -----------------------------------------------------------------------
local old = workspace:FindFirstChild("VFX_TestScene")
if old then old:Destroy() end
local scene = create("Folder", { Name = "VFX_TestScene", Parent = workspace })

local allEmitters = {}
local function emitter(parent, img, fallback, props)
	local e = create("ParticleEmitter", props)
	setTex(e, img, fallback)
	e.Parent = parent
	table.insert(allEmitters, e)
	return e
end

-- Rauch mit Erosions-Flipbook (wenn verfuegbar)
local function erodeProps(props)
	if IMG.erode then
		props.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		props.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	end
	return props
end

local function noPhys(props)
	props.Anchored = true
	props.CanCollide = false
	props.CanQuery = false
	props.CanTouch = false
	return props
end

local function addStoneTexture(part, face, tint, studs, transp)
	if not IMG.stone then return end
	local t = Instance.new("Texture")
	t.Face = face
	t.StudsPerTileU = studs
	t.StudsPerTileV = studs
	t.OffsetStudsU = math.random() * studs
	t.OffsetStudsV = math.random() * studs
	t.Color3 = tint
	t.Transparency = transp
	setTex(t, IMG.stone)
	t.Parent = part
end

local function buildFloor()
	status("Szene: Boden ...")
	local rng = Random.new(42)
	local TILE, N = 16, 16
	create("Part", {
		Name = "Underlay", Size = Vector3.new(TILE * N + 8, 2, TILE * N + 8), CFrame = CFrame.new(O - Vector3.new(0, 1.15, 0)),
		Material = Enum.Material.Basalt, Color = Color3.fromRGB(8, 7, 12), Anchored = true, Parent = scene,
	})
	local mats = { Enum.Material.Slate, Enum.Material.Basalt, Enum.Material.Concrete, Enum.Material.Slate, Enum.Material.Pavement }
	for ix = 0, N - 1 do
		for iz = 0, N - 1 do
			local x = (ix - N / 2 + 0.5) * TILE
			local z = (iz - N / 2 + 0.5) * TILE
			local shade = rng:NextNumber()
			local tile = create("Part", {
				Name = "Tile", Size = Vector3.new(TILE - 0.18, 2, TILE - 0.18),
				CFrame = CFrame.new(O + Vector3.new(x, rng:NextNumber(-0.03, 0.03) - 1, z)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-0.15, 0.15))),
				Material = mats[rng:NextInteger(1, #mats)],
				Color = Color3.fromRGB(26, 24, 32):Lerp(Color3.fromRGB(44, 41, 52), shade),
				Reflectance = rng:NextNumber(0, 0.07), Anchored = true, Parent = scene,
			})
			addStoneTexture(tile, Enum.NormalId.Top, Color3.fromRGB(70, 66, 84):Lerp(Color3.fromRGB(100, 95, 115), shade), rng:NextNumber(9, 14), 0.35)
		end
		if ix % 4 == 0 then task.wait() end
	end
end

local pillars = {}
local function makePillar(pos, height, seed)
	local rng = Random.new(seed)
	local model = create("Model", { Name = "Pillar", Parent = scene })
	local stone = Color3.fromRGB(78, 74, 90):Lerp(Color3.fromRGB(56, 54, 66), rng:NextNumber())
	local entry = { model = model, pos = pos, radius = 2.3, height = height + 3, parts = {}, lights = {}, alive = true, stone = stone }
	local function add(p)
		p.Parent = model
		table.insert(entry.parts, { part = p, transp = p.Transparency, collide = p.CanCollide })
		return p
	end
	local dark = stone:Lerp(Color3.new(0, 0, 0), 0.3)

	local base = add(create("Part", { Name = "Base", Size = Vector3.new(4.4, 1, 4.4), CFrame = CFrame.new(pos + Vector3.new(0, 0.5, 0)), Material = Enum.Material.Basalt, Color = dark, Anchored = true }))
	addStoneTexture(base, Enum.NormalId.Front, Color3.fromRGB(90, 86, 104), 4, 0.3)
	addStoneTexture(base, Enum.NormalId.Back, Color3.fromRGB(90, 86, 104), 4, 0.3)
	addStoneTexture(base, Enum.NormalId.Left, Color3.fromRGB(90, 86, 104), 4, 0.3)
	addStoneTexture(base, Enum.NormalId.Right, Color3.fromRGB(90, 86, 104), 4, 0.3)

	local col = (#COLUMN_MESHES > 0) and COLUMN_MESHES[(seed % #COLUMN_MESHES) + 1] or nil
	local shaft
	if col then
		local radius = 1.45
		local s = radius / col.maxR
		shaft = meshPart(col.em, {
			Name = "Column", Size = Vector3.new(2 * col.maxR * s, height + 1.6, 2 * col.maxR * s),
			CFrame = CFrame.new(pos + Vector3.new(0, 1 + (height + 1.6) / 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0),
			Material = Enum.Material.Marble, Color = stone, Anchored = true,
		})
		if shaft then
			setTex(shaft, IMG.stone)
			add(shaft)
		end
	end
	if not shaft then
		add(create("Part", {
			Name = "Shaft", Shape = Enum.PartType.Cylinder, Size = Vector3.new(height, 2.6, 2.6),
			CFrame = CFrame.new(pos + Vector3.new(0, 1.6 + height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Marble, Color = stone, Anchored = true,
		}))
	end
	local cap = add(create("Part", {
		Name = "Abacus", Size = Vector3.new(3.9, 0.7, 3.9),
		CFrame = CFrame.new(pos + Vector3.new(0, 2.95 + height, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(-8, 8)), 0),
		Material = Enum.Material.Basalt, Color = dark, Anchored = true,
	}))
	addStoneTexture(cap, Enum.NormalId.Front, Color3.fromRGB(90, 86, 104), 4, 0.3)
	addStoneTexture(cap, Enum.NormalId.Right, Color3.fromRGB(90, 86, 104), 4, 0.3)

	if rng:NextNumber() < 0.55 then
		local crystal = add(create("Part", {
			Name = "Crystal", Size = Vector3.new(0.6, 1.4, 0.6),
			CFrame = CFrame.new(pos + Vector3.new(0, 4.2 + height, 0)) * CFrame.Angles(math.rad(45), math.rad(rng:NextNumber(0, 90)), math.rad(45)),
			Material = Enum.Material.Neon, Color = Color3.fromRGB(115, 90, 255), Anchored = true, CastShadow = false,
		}))
		table.insert(entry.lights, create("PointLight", { Color = Color3.fromRGB(120, 100, 255), Brightness = 1.3, Range = 15, Shadows = true, Parent = crystal }))
	end
	table.insert(pillars, entry)
end

local function makeRock(pos, s, seed)
	local rng = Random.new(seed)
	if #ROCK_MESHES > 0 then
		for i = 1, rng:NextInteger(1, 3) do
			local sc = s * (i == 1 and 1 or rng:NextNumber(0.35, 0.6))
			local mp = meshPart(ROCK_MESHES[rng:NextInteger(1, #ROCK_MESHES)], {
				Name = "Rock", Size = Vector3.new(rng:NextNumber(1.6, 2.4), rng:NextNumber(1, 1.6), rng:NextNumber(1.6, 2.4)) * sc,
				CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-0.7, 0.7) * s, 0.35 * sc, rng:NextNumber(-0.7, 0.7) * s))
					* CFrame.Angles(rng:NextNumber(-0.2, 0.2), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.2, 0.2)),
				Material = Enum.Material.Rock, Color = Color3.fromRGB(60, 56, 70), Anchored = true, Parent = scene,
			})
			if mp then setTex(mp, IMG.stone) end
		end
		return
	end
	for i = 1, 4 do
		local cls = (i == 1) and "Part" or (rng:NextNumber() < 0.5 and "WedgePart" or "CornerWedgePart")
		create(cls, {
			Size = Vector3.new(rng:NextNumber(0.6, 1.2) * s, rng:NextNumber(0.4, 0.9) * s, rng:NextNumber(0.6, 1.2) * s),
			CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-0.5, 0.5) * s, 0.25 * s, rng:NextNumber(-0.5, 0.5) * s))
				* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.35, 0.35)),
			Material = Enum.Material.Rock, Color = Color3.fromRGB(45, 43, 52):Lerp(Color3.fromRGB(70, 66, 80), rng:NextNumber()),
			Anchored = true, Parent = scene,
		})
	end
end

local function makeRuinWall(pos, length, yaw, seed)
	local rng = Random.new(seed)
	local segs = math.floor(length / 6)
	for i = 0, segs - 1 do
		local h = rng:NextNumber(4, 16)
		local cf = CFrame.new(pos) * CFrame.Angles(0, yaw, 0) * CFrame.new((i - segs / 2) * 6, h / 2, 0)
		local p = create("Part", {
			Size = Vector3.new(5.8, h, 3), CFrame = cf * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-2, 2))),
			Material = Enum.Material.Cobblestone, Color = Color3.fromRGB(38, 36, 46):Lerp(Color3.fromRGB(58, 55, 68), rng:NextNumber()),
			Anchored = true, Parent = scene,
		})
		addStoneTexture(p, Enum.NormalId.Front, Color3.fromRGB(80, 76, 92), 6, 0.4)
		addStoneTexture(p, Enum.NormalId.Back, Color3.fromRGB(80, 76, 92), 6, 0.4)
	end
end

local function buildScene()
	buildFloor()
	status("Szene: Saeulen ...")
	local rng = Random.new(7)
	for zi, z in ipairs({ 22, 2, -18, -38, -58, -80 }) do
		for _, x in ipairs({ -24, -10, 10, 24 }) do
			makePillar(O + Vector3.new(x + rng:NextNumber(-2, 2), 0, z + rng:NextNumber(-3, 3)), rng:NextNumber(10, 16), zi * 100 + x + 50)
		end
		task.wait()
	end
	for i, z in ipairs({ 12, -28, -68 }) do
		makePillar(O + Vector3.new(rng:NextNumber(-3, 3), 0, z), rng:NextNumber(11, 15), 900 + i)
	end
	status("Szene: Felsen / Ruinen ...")
	for i = 1, 22 do
		local x, z = rng:NextNumber(-60, 60), rng:NextNumber(-105, 65)
		if math.abs(x) > 8 then makeRock(O + Vector3.new(x, 0, z), rng:NextNumber(1.2, 3.4), 500 + i) end
	end
	makeRuinWall(O + Vector3.new(0, 0, -112), 140, 0, 1)
	makeRuinWall(O + Vector3.new(-70, 0, -20), 150, math.rad(90), 2)
	makeRuinWall(O + Vector3.new(70, 0, -20), 150, math.rad(90), 3)
	makeRuinWall(O + Vector3.new(0, 0, 75), 140, 0, 4)
end
buildScene()

--// ATMOSPHERE ------------------------------------------------------------------
local dustVol = create("Part", noPhys({ Name = "DustVolume", Size = Vector3.new(120, 18, 140), CFrame = CFrame.new(O + Vector3.new(0, 9, -15)), Transparency = 1, CastShadow = false, Parent = scene }))
emitter(dustVol, IMG.glow, FALLBACK.spark, {
	Rate = 55, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(0.1, 0.5), SpreadAngle = Vector2.new(180, 180),
	Size = ns({ { 0, 0.06, 0.03 }, { 1, 0.09, 0.04 } }), Transparency = ns({ { 0, 1 }, { 0.2, 0.4 }, { 0.8, 0.5 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(210, 200, 255) }, { 1, Color3.fromRGB(150, 140, 200) } }),
	LightEmission = 0.4, LightInfluence = 1,
})
local fogVol = create("Part", noPhys({ Name = "GroundFog", Size = Vector3.new(160, 1, 170), CFrame = CFrame.new(O + Vector3.new(0, 1.2, -15)), Transparency = 1, CastShadow = false, Parent = scene }))
emitter(fogVol, IMG.wisp, FALLBACK.smoke, {
	Rate = 12, Lifetime = NumberRange.new(10, 14), Speed = NumberRange.new(0.2, 0.7), SpreadAngle = Vector2.new(180, 10),
	Size = ns({ { 0, 10, 3 }, { 1, 18, 4 } }), Transparency = ns({ { 0, 1 }, { 0.25, 0.86, 0.04 }, { 0.75, 0.88, 0.04 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(70, 60, 100) }, { 1, Color3.fromRGB(34, 30, 50) } }),
	LightEmission = 0, LightInfluence = 1, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-6, 6),
})

--// LIGHTING + POST ---------------------------------------------------------------
for _, c in ipairs(Lighting:GetChildren()) do
	if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then c:Destroy() end
end
pcall(function() Lighting.Technology = Enum.Technology.Future end)
Lighting.ClockTime = 0
Lighting.Brightness = 1.2
Lighting.Ambient = Color3.fromRGB(10, 9, 16)
Lighting.OutdoorAmbient = Color3.fromRGB(24, 22, 36)
Lighting.EnvironmentDiffuseScale = 0.35
Lighting.EnvironmentSpecularScale = 1
Lighting.GlobalShadows = true
safeSet(Lighting, "ShadowSoftness", 0.3)
Lighting.ExposureCompensation = -0.15

local post = {}
post.atmo  = create("Atmosphere", { Density = 0.38, Offset = 0.1, Color = Color3.fromRGB(40, 34, 60), Decay = Color3.fromRGB(14, 10, 24), Glare = 0, Haze = 1.6, Parent = Lighting })
post.sky   = create("Sky", { StarCount = 4000, CelestialBodiesShown = false, Parent = Lighting })
post.bloom = create("BloomEffect", { Name = "VFX_Bloom", Intensity = 1.1, Size = 40, Threshold = 0.9, Parent = Lighting })
post.grade = create("ColorCorrectionEffect", { Name = "VFX_Grade", Contrast = 0.14, Saturation = -0.05, TintColor = Color3.fromRGB(236, 232, 255), Parent = Lighting })
post.flash = create("ColorCorrectionEffect", { Name = "VFX_Flash", Parent = Lighting })
post.dof   = create("DepthOfFieldEffect", { Name = "VFX_DoF", FarIntensity = 0.22, NearIntensity = 0.12, FocusDistance = 16, InFocusRadius = 20, Parent = Lighting })
post.rays  = create("SunRaysEffect", { Name = "VFX_Rays", Intensity = 0.015, Spread = 0.6, Parent = Lighting })

local MOODS = {
	idle    = { exposure = -0.15, contrast = 0.14, sat = -0.05, tint = Color3.fromRGB(236, 232, 255), density = 0.38, bloom = 1.1 },
	charge  = { exposure = -0.75, contrast = 0.3,  sat = -0.3,  tint = Color3.fromRGB(222, 212, 255), density = 0.5,  bloom = 1.5 },
	release = { exposure = -0.35, contrast = 0.24, sat = 0.05,  tint = Color3.fromRGB(242, 222, 255), density = 0.44, bloom = 1.7 },
}
local currentMood = MOODS.idle
local function setMood(name, t)
	local m = MOODS[name]
	currentMood = m
	tween(Lighting, t, { ExposureCompensation = m.exposure })
	tween(post.grade, t, { Contrast = m.contrast, Saturation = m.sat, TintColor = m.tint })
	tween(post.atmo, t, { Density = m.density })
	tween(post.bloom, t, { Intensity = m.bloom })
end

--// SCREEN OVERLAY ---------------------------------------------------------------
local gui = create("ScreenGui", { Name = "VFX_Overlay", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 50, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = playerGui })

local vignette = create("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 0.15, ZIndex = 2, Parent = gui })
if IMG.vignette then
	local vl = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Stretch, Parent = vignette })
	setImage(vl, IMG.vignette)
else
	local function vigEdge(size, pos, rot)
		local f = create("Frame", { Size = size, Position = pos, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = vignette })
		create("UIGradient", { Rotation = rot, Transparency = ns({ { 0, 0.05 }, { 0.5, 0.72 }, { 1, 1 } }), Parent = f })
	end
	vigEdge(UDim2.fromScale(0.38, 1), UDim2.fromScale(0, 0), 0)
	vigEdge(UDim2.fromScale(0.38, 1), UDim2.fromScale(0.62, 0), 180)
	vigEdge(UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0), 90)
	vigEdge(UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), -90)
end

local function grainLayer(tile, transp)
	local l = create("ImageLabel", {
		ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(tile, tile), ImageTransparency = transp,
		BackgroundTransparency = 1, Size = UDim2.fromScale(1.2, 1.2), Position = UDim2.fromScale(-0.1, -0.1), ZIndex = 3, Parent = gui,
	})
	setImage(l, IMG.grain, FALLBACK.smoke)
	return l
end
local grainA = grainLayer(128, 0.955)
local grainB = grainLayer(96, 0.965)

local function caLayer(color)
	local l = create("ImageLabel", {
		Size = UDim2.fromScale(1.06, 1.06), Position = UDim2.fromScale(-0.03, -0.03), BackgroundTransparency = 1,
		ImageColor3 = color, ImageTransparency = 1, ZIndex = 4, Parent = gui,
	})
	if not setImage(l, IMG.edge) then
		l.BackgroundColor3 = color
		create("UIGradient", { Transparency = ns({ { 0, 0 }, { 0.22, 0.85 }, { 0.5, 1 }, { 1, 1 } }), Parent = l })
	end
	return l
end
local caRed  = caLayer(Color3.fromRGB(255, 30, 70))
local caCyan = caLayer(Color3.fromRGB(40, 210, 255))

local flashFrame = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(245, 235, 255), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6, Parent = gui })

local speedLines = {}
for i = 1, 40 do
	speedLines[i] = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(235, 220, 255), BorderSizePixel = 0, Visible = false, ZIndex = 5, Parent = gui })
	create("UIGradient", { Rotation = 90, Transparency = ns({ { 0, 1 }, { 0.4, 0 }, { 1, 1 } }), Parent = speedLines[i] })
end

create("TextLabel", {
	Text = "E  Aktivieren     R  Auto-Loop     T  Reset", Font = Enum.Font.GothamMedium, TextSize = 14,
	TextColor3 = Color3.fromRGB(210, 200, 255), TextTransparency = 0.25, BackgroundTransparency = 1,
	Size = UDim2.fromOffset(420, 24), Position = UDim2.new(0, 20, 1, -40), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 8, Parent = gui,
})
local castButton = create("TextButton", {
	Text = "CAST", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = Color3.new(1, 1, 1),
	BackgroundColor3 = Color3.fromRGB(90, 40, 170), BackgroundTransparency = 0.25,
	Size = UDim2.fromOffset(110, 46), Position = UDim2.new(1, -130, 1, -76), ZIndex = 8, Parent = gui,
})
create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = castButton })
create("UIStroke", { Color = Color3.fromRGB(190, 150, 255), Thickness = 1.5, Transparency = 0.3, Parent = castButton })

local function vignetteTo(v, t) tween(vignette, t, { GroupTransparency = v }) end

--// CAMERA --------------------------------------------------------------------------
local trauma, fovBase, fovKick, fovTarget, speedIntensity = 0, 0, 0, 0, 0
local camT = 0
local function addShake(a) trauma = math.min(1, trauma + a) end

RunService:BindToRenderStep("VFX_Camera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	camT += dt
	fovKick *= math.exp(-dt * 5.5)
	fovBase += (fovTarget - fovBase) * (1 - math.exp(-dt * 5))
	camera.FieldOfView = CFG.BaseFOV + fovBase + fovKick

	trauma = math.max(0, trauma - dt * 1.5)
	local s = trauma * trauma
	if s > 0.0005 then
		local f = 26
		local ox = math.noise(camT * f, 0.3, 1.7) * s
		local oy = math.noise(camT * f, 5.1, 2.3) * s
		local rx = math.noise(camT * f, 13.3, 6.6) * math.rad(2.2) * s
		local rz = math.noise(camT * f, 9.7, 4.1) * math.rad(4.5) * s
		camera.CFrame = camera.CFrame * CFrame.new(ox, oy, 0) * CFrame.Angles(rx, 0, rz)
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then post.dof.FocusDistance = (camera.CFrame.Position - root.Position).Magnitude end

	grainA.Position = UDim2.new(-0.1, math.random(-60, 60), -0.1, math.random(-60, 60))
	grainB.Position = UDim2.new(-0.1, math.random(-48, 48), -0.1, math.random(-48, 48))

	local vs = camera.ViewportSize
	for _, fr in ipairs(speedLines) do
		if speedIntensity > 0.02 and math.random() < 0.55 then
			local ang = math.random() * math.pi * 2
			local rr = (0.3 + math.random() * 0.35) * math.max(vs.X, vs.Y)
			fr.Visible = true
			fr.Size = UDim2.fromOffset(math.random(1, 3), (0.08 + math.random() * 0.24) * vs.Y * speedIntensity)
			fr.Position = UDim2.fromOffset(vs.X / 2 + math.cos(ang) * rr, vs.Y / 2 + math.sin(ang) * rr)
			fr.Rotation = math.deg(ang) + 90
			fr.BackgroundTransparency = 1 - (0.25 + math.random() * 0.4) * speedIntensity
		else
			fr.Visible = false
		end
	end
end)

--// HIT FEEDBACK -----------------------------------------------------------------
local function chroma(strength)
	caRed.ImageTransparency = 1 - 0.6 * strength
	caCyan.ImageTransparency = 1 - 0.6 * strength
	caRed.Position = UDim2.new(-0.03, -12 * strength, -0.03, 0)
	caCyan.Position = UDim2.new(-0.03, 12 * strength, -0.03, 0)
	tween(caRed, 0.35, { ImageTransparency = 1, Position = UDim2.fromScale(-0.03, -0.03) })
	tween(caCyan, 0.35, { ImageTransparency = 1, Position = UDim2.fromScale(-0.03, -0.03) })
end

local hitstopToken = 0
local function hitstop(dur)
	hitstopToken += 1
	local my = hitstopToken
	timeScale = 0.03
	for _, e in ipairs(allEmitters) do e.TimeScale = 0.05 end
	local tracks = {}
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if animator then
		for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
			tracks[tr] = tr.Speed
			tr:AdjustSpeed(0)
		end
	end
	task.delay(dur, function()
		for tr, sp in pairs(tracks) do tr:AdjustSpeed(sp) end
		if my == hitstopToken then
			timeScale = 1
			for _, e in ipairs(allEmitters) do e.TimeScale = 1 end
		end
	end)
end

local function impactFrame(dur, strength)
	strength = strength or 1
	flashFrame.BackgroundTransparency = 1 - 0.85 * strength
	tween(flashFrame, 0.22, { BackgroundTransparency = 1 })
	post.flash.Brightness = 0.45 * strength
	post.flash.Contrast = 0.6 * strength
	post.flash.Saturation = -0.55 * strength
	tween(post.flash, 0.4, { Brightness = 0, Contrast = 0, Saturation = 0 })
	post.bloom.Intensity = currentMood.bloom + 2 * strength
	post.bloom.Size = 56
	tween(post.bloom, 0.5, { Intensity = currentMood.bloom, Size = 40 })
	chroma(strength)
	if dur and dur > 0 then hitstop(dur) end
end

--// GLOBAL FX EMITTER ------------------------------------------------------------
local fxPart = create("Part", noPhys({ Name = "FXEmitter", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = CFrame.new(O), Parent = scene }))
local fxAtt = create("Attachment", { Parent = fxPart })
local FX = {}

FX.streaks = emitter(fxAtt, IMG.streak, FALLBACK.spark, {
	Rate = 0, Lifetime = NumberRange.new(0.35, 0.8), Speed = NumberRange.new(25, 60), SpreadAngle = Vector2.new(180, 180),
	Drag = 3.2, Acceleration = Vector3.new(0, -55, 0), Orientation = Enum.ParticleOrientation.VelocityParallel,
	Size = ns({ { 0, 0.35, 0.1 }, { 1, 0 } }), Squash = ns({ { 0, 1.8 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.3, CFG.PurpleCore }, { 1, CFG.Purple } }),
	Transparency = ns({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5, ZOffset = 1,
})
FX.embers = emitter(fxAtt, IMG.glow, FALLBACK.spark, {
	Rate = 0, Lifetime = NumberRange.new(0.8, 1.8), Speed = NumberRange.new(4, 14), SpreadAngle = Vector2.new(180, 180),
	Drag = 1.6, Acceleration = Vector3.new(0, 5, 0), Size = ns({ { 0, 0.22, 0.08 }, { 1, 0 } }),
	Color = cs({ { 0, CFG.PurpleCore }, { 0.5, CFG.Purple }, { 1, Color3.fromRGB(255, 80, 160) } }),
	Transparency = ns({ { 0, 0 }, { 0.7, 0.3, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
})
FX.smoke = emitter(fxAtt, IMG.erode or IMG.wisp, FALLBACK.smoke, erodeProps({
	Rate = 0, Lifetime = NumberRange.new(1.4, 2.4), Speed = NumberRange.new(3, 10), SpreadAngle = Vector2.new(180, 180),
	Drag = 2, Acceleration = Vector3.new(0, 3, 0), Size = ns({ { 0, 2.5, 0.6 }, { 1, 8, 1.5 } }),
	Transparency = ns({ { 0, 0.15 }, { 1, 0.3 } }),
	Color = cs({ { 0, Color3.fromRGB(70, 35, 110) }, { 1, Color3.fromRGB(18, 13, 26) } }),
	LightEmission = 0.15, LightInfluence = 0.6, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
}))
FX.flare = emitter(fxAtt, IMG.star, FALLBACK.core, {
	Rate = 0, Lifetime = NumberRange.new(0.2, 0.3), Speed = NumberRange.new(0), Size = ns({ { 0, 7 }, { 1, 16 } }),
	Transparency = ns({ { 0, 0 }, { 1, 1 } }), Color = cs({ { 0, CFG.PurpleCore }, { 1, CFG.Purple } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 6, ZOffset = 2, Rotation = NumberRange.new(0, 360),
})
FX.implode = emitter(fxAtt, IMG.ring, FALLBACK.implode, {
	Rate = 0, Lifetime = NumberRange.new(0.5, 0.6), Speed = NumberRange.new(0), Size = ns({ { 0, 16 }, { 1, 1.5 } }),
	Transparency = ns({ { 0, 1 }, { 0.3, 0.1 }, { 1, 1 } }), Color = cs({ { 0, CFG.Purple }, { 1, CFG.PurpleCore } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-90, 90),
})
FX.shockBig = emitter(fxAtt, IMG.ring, FALLBACK.shock, {
	Rate = 0, Lifetime = NumberRange.new(0.7), Speed = NumberRange.new(0.01), EmissionDirection = Enum.NormalId.Top,
	Orientation = Enum.ParticleOrientation.VelocityPerpendicular, Size = ns({ { 0, 2 }, { 1, 50 } }),
	Transparency = ns({ { 0, 0 }, { 0.6, 0.55 }, { 1, 1 } }), Color = cs({ { 0, CFG.PurpleCore }, { 1, CFG.Purple } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3, Rotation = NumberRange.new(0, 360),
})
FX.shockAir = emitter(fxAtt, IMG.ring, FALLBACK.shock, {
	Rate = 0, Lifetime = NumberRange.new(0.45), Speed = NumberRange.new(0), Size = ns({ { 0, 1 }, { 1, 26 } }),
	Transparency = ns({ { 0, 0 }, { 1, 1 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Purple } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 4, Rotation = NumberRange.new(0, 360),
})
FX.dust = emitter(fxAtt, IMG.erode or IMG.wisp, FALLBACK.smoke, erodeProps({
	Rate = 0, Lifetime = NumberRange.new(0.9, 1.7), Speed = NumberRange.new(6, 16), EmissionDirection = Enum.NormalId.Top,
	SpreadAngle = Vector2.new(80, 80), Drag = 3, Acceleration = Vector3.new(0, -2, 0),
	Size = ns({ { 0, 1.4, 0.4 }, { 1, 5, 1 } }), Transparency = ns({ { 0, 0.3 }, { 1, 0.5 } }),
	Color = cs({ { 0, Color3.fromRGB(80, 72, 96) }, { 1, Color3.fromRGB(35, 32, 42) } }),
	LightEmission = 0, LightInfluence = 1, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-30, 30),
}))
FX.chips = emitter(fxAtt, IMG.glow, FALLBACK.spark, {
	Rate = 0, Lifetime = NumberRange.new(0.6, 1.2), Speed = NumberRange.new(14, 30), SpreadAngle = Vector2.new(70, 70),
	EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, -70, 0), Drag = 0.5,
	Size = ns({ { 0, 0.18, 0.08 }, { 1, 0.1 } }), Color = cs({ { 0, Color3.fromRGB(90, 85, 100) }, { 1, Color3.fromRGB(50, 46, 58) } }),
	Transparency = ns({ { 0, 0 }, { 0.85, 0 }, { 1, 1 } }), LightEmission = 0, LightInfluence = 1,
})

local function fxAt(pos, name, n)
	fxAtt.WorldPosition = pos
	FX[name]:Emit(n)
end

--// POOLS -----------------------------------------------------------------------------
local glassPool = Pool.new(function()
	return create("Part", noPhys({
		Name = "Distortion", Shape = Enum.PartType.Ball, Material = Enum.Material.Glass, Color = Color3.fromRGB(210, 190, 255),
		Reflectance = 0.15, Transparency = 1, Size = Vector3.one, CastShadow = false, CFrame = PARK, Parent = scene,
	}))
end, function(p) p.Transparency = 1; p.CFrame = PARK end, 4)

local function distortionSphere(pos, from, to, dur)
	local p = glassPool:get()
	animate(dur, function(a)
		p.Size = Vector3.one * lerp(from, to, easeOutCubic(a))
		p.CFrame = CFrame.new(pos)
		p.Transparency = lerp(0.3, 1, a ^ 0.8)
	end, function() glassPool:release(p) end)
end

status("Pools: Fels-Debris ...")
local debrisPool = Pool.new(function()
	local p
	if #ROCK_MESHES > 0 then
		p = meshPart(ROCK_MESHES[math.random(1, #ROCK_MESHES)], {
			Name = "Debris", Size = Vector3.one, Material = Enum.Material.Basalt, Anchored = true, CanCollide = false,
			CanQuery = false, CanTouch = false, CastShadow = true, Transparency = 1, CFrame = PARK,
		})
		if p then
			safeSet(p, "CollisionFidelity", Enum.CollisionFidelity.Box)
			setTex(p, IMG.stone)
			p.Parent = scene
		end
	end
	if not p then
		p = create("Part", {
			Name = "Debris", Size = Vector3.one, Material = Enum.Material.Basalt, Anchored = true, CanCollide = false,
			CanQuery = false, CanTouch = false, CastShadow = true, Transparency = 1, CFrame = PARK, Parent = scene,
		})
	end
	return p
end, function(p)
	p.AssemblyLinearVelocity = Vector3.zero
	p.AssemblyAngularVelocity = Vector3.zero
	p.Anchored = true
	p.CanCollide = false
	p.Transparency = 1
	p.Material = Enum.Material.Basalt
	p.CFrame = PARK
end, 70)

local function surfaceImage(part, img, color, brightness, lightInfluence, zIndex)
	local sg = create("SurfaceGui", {
		Face = Enum.NormalId.Top, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = 6,
		LightInfluence = lightInfluence, Brightness = brightness, AlwaysOnTop = false, ZOffset = zIndex or 0, Adornee = part, Parent = part,
	})
	local il = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ImageColor3 = color, ScaleType = Enum.ScaleType.Stretch, Parent = sg })
	if not setImage(il, img) then
		il.BackgroundTransparency = 0.2
		il.BackgroundColor3 = color
	end
	return il
end

local trenchPool = Pool.new(function()
	local part = create("Part", noPhys({ Name = "Trench", Size = Vector3.new(1, 0.1, 1), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = scene }))
	return {
		part = part,
		scorch = surfaceImage(part, IMG.scorch, Color3.new(1, 1, 1), 1, 1, 0),
		glow = surfaceImage(part, IMG.trenchGlow, CFG.Purple, 3, 0, 1),
	}
end, function(o)
	o.part.CFrame = PARK
	o.scorch.ImageTransparency = 0
	o.glow.ImageTransparency = 0
end, 2)
local activeTrenches = {}

-- weicher Boden-Glow unter der lila Kugel (Kontakt-Licht)
local groundGlowPart = create("Part", noPhys({ Name = "GroundGlow", Size = Vector3.new(10, 0.1, 10), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = scene }))
local groundGlow = surfaceImage(groundGlowPart, IMG.glow, CFG.Purple, 2.5, 0, 2)

--// ORB -------------------------------------------------------------------------------
local Orb = {}
Orb.__index = Orb

function Orb.new(def)
	local self = setmetatable({}, Orb)
	self.def = def
	self.radius = def.radius
	self.appliedRadius = -1
	self.alpha = 0
	self.dissolve = 0
	self.cf = CFrame.new(O + Vector3.new(0, -60, 0))
	self.t = math.random() * 10
	self.model = create("Model", { Name = def.name, Parent = scene })
	self.fxFolder = create("Folder", { Name = def.name .. "_FX", Parent = scene })
	self.layers = {}

	local function layer(L)
		local p
		if L.mesh then
			local amp = L.mesh.amp
			local em, vids = buildSphere(28, 18, function(dir) return dir end, 1 + amp)
			if em then
				p = meshPart(em, noPhys({ Name = L.name, Size = Vector3.one, Material = L.mat, Color = L.color, Transparency = 1, CastShadow = false, CFrame = PARK }))
				if p then
					setTex(p, IMG.plasma)
					safeSet(p, "DoubleSided", true)
					L.meshData = { em = em, vids = vids, amp = amp, freq = L.mesh.freq, speed = L.mesh.speed, seed = def.seed + #self.layers * 3.1, frame = 0 }
				end
			end
		end
		if not p then
			p = create("Part", noPhys({ Name = L.name, Shape = Enum.PartType.Ball, Size = Vector3.one, Material = L.mat, Color = L.color, Transparency = 1, CastShadow = false, CFrame = PARK }))
			L.meshData = nil
		end
		p.Parent = self.model
		L.part = p
		L.spin = L.spin or Vector3.zero
		table.insert(self.layers, L)
		return p
	end

	-- GEOMETRIE-LAYER (innen -> aussen)
	self.core = layer({ name = "Core",    factor = 0.8,  mat = Enum.Material.Neon,       color = def.core,    transp = 0,    isCore = true })
	layer({ name = "Veil",    factor = 1.02, mat = Enum.Material.Glass,      color = def.dark,    transp = 0.6,  isCore = true })
	layer({ name = "Halo",    factor = 1.35, mat = Enum.Material.Neon,       color = def.main,    transp = 0.64, isCore = true })
	layer({ name = "PlasmaA", factor = 1.75, mat = Enum.Material.ForceField, color = def.main,    transp = 0,    spin = Vector3.new(1.3, 2.1, 0.4),   mesh = { amp = 0.12, freq = 2.3, speed = 1.7 } })
	layer({ name = "PlasmaB", factor = 2.1,  mat = Enum.Material.ForceField, color = def.accentA, transp = 0.05, spin = Vector3.new(-1.7, 0.6, 1.1),  mesh = { amp = 0.16, freq = 1.7, speed = -1.3 } })
	if def.accentB then
		layer({ name = "PlasmaC", factor = 1.95, mat = Enum.Material.ForceField, color = def.accentB, transp = 0.05, spin = Vector3.new(0.8, -1.9, -0.7), mesh = { amp = 0.14, freq = 2.0, speed = 1.1 } })
	end
	layer({ name = "Heat",    factor = 2.55, mat = Enum.Material.Glass,      color = def.core,    transp = 0.9 })

	-- Fresnel-Rim
	self.rim = create("Highlight", {
		Adornee = self.model, FillColor = def.core, FillTransparency = 1, OutlineColor = def.main, OutlineTransparency = 1,
		DepthMode = Enum.HighlightDepthMode.Occluded, Enabled = false, Parent = self.model,
	})

	self.emitShell = create("Part", noPhys({ Name = "EmitShell", Shape = Enum.PartType.Ball, Size = Vector3.one, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = self.fxFolder }))
	self.att = create("Attachment", { Name = "Center", Parent = self.core })
	self.light = create("PointLight", { Color = def.main, Brightness = 0, Range = 12, Shadows = true, Parent = self.core })

	-- PARTIKEL-LAYER
	local inward = def.inward and Enum.ParticleEmitterShapeInOut.Inward or Enum.ParticleEmitterShapeInOut.Outward
	self.flow = emitter(self.emitShell, IMG.streak, FALLBACK.spark, {
		Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface, ShapeInOut = inward,
		Orientation = Enum.ParticleOrientation.VelocityParallel, Rate = def.flowRate, Enabled = false,
		Lifetime = NumberRange.new(0.32, 0.48), Drag = def.inward and 0 or 5,
		Color = cs({ { 0, def.core }, { 0.5, def.main }, { 1, def.main } }), Transparency = ns({ { 0, 0.15 }, { 0.7, 0.25 }, { 1, 1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 3, ZOffset = 0.2,
	})
	self.motes = emitter(self.emitShell, IMG.glow, FALLBACK.spark, {
		Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume, ShapeInOut = inward,
		Rate = 50, Enabled = false, Lifetime = NumberRange.new(0.4, 0.7),
		Color = cs({ { 0, def.core }, { 1, def.main } }), Transparency = ns({ { 0, 1 }, { 0.2, 0 }, { 0.8, 0.2 }, { 1, 1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 2.5,
	})
	self.wisp = emitter(self.att, IMG.erode or IMG.wisp, FALLBACK.smoke, erodeProps({
		Rate = 40, Enabled = false, Lifetime = NumberRange.new(0.5, 0.9), SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-140, 140),
		Color = cs({ { 0, def.core }, { 0.35, def.main }, { 1, def.main:Lerp(Color3.new(0, 0, 0), 0.6) } }),
		Transparency = IMG.erode and ns({ { 0, 0.15 }, { 1, 0.35 } }) or ns({ { 0, 1 }, { 0.12, 0.35, 0.15 }, { 0.55, 0.55, 0.25 }, { 1, 1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 2,
	}))
	self.darkWisp = emitter(self.att, IMG.erode or IMG.wisp, FALLBACK.smoke, erodeProps({
		Rate = 14, Enabled = false, Lifetime = NumberRange.new(0.7, 1.1), SpreadAngle = Vector2.new(180, 180),
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-60, 60),
		Color = cs({ { 0, def.dark }, { 1, Color3.new(0, 0, 0) } }), Transparency = ns({ { 0, 0.45 }, { 1, 0.7 } }),
		LightEmission = 0, LightInfluence = 0.3, ZOffset = -0.5,
	}))
	self.flare = emitter(self.att, IMG.star, FALLBACK.core, {
		Rate = 16, Enabled = false, Lifetime = NumberRange.new(0.15, 0.25), Speed = NumberRange.new(0), LockedToPart = true,
		Rotation = NumberRange.new(0, 360), Transparency = ns({ { 0, 0.3 }, { 1, 1 } }),
		Color = cs({ { 0, def.core }, { 1, def.main } }), LightEmission = 1, LightInfluence = 0, Brightness = 3, ZOffset = 1,
	})
	self.haze = emitter(self.att, IMG.glow, FALLBACK.core, {
		Rate = 8, Enabled = false, Lifetime = NumberRange.new(0.4, 0.6), Speed = NumberRange.new(0), LockedToPart = true,
		Transparency = ns({ { 0, 1 }, { 0.3, 0.72 }, { 1, 1 } }), Color = cs({ { 0, def.main }, { 1, def.main } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 1.5, ZOffset = -1,
	})
	self.pulse = emitter(self.att, IMG.ring, FALLBACK.shock, {
		Rate = 3, Enabled = false, Lifetime = NumberRange.new(0.5), Speed = NumberRange.new(0), LockedToPart = true,
		Rotation = NumberRange.new(0, 360), Transparency = ns({ { 0, 0.25 }, { 1, 1 } }),
		Color = cs({ { 0, def.core }, { 1, def.main } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
	})
	self.sparks = emitter(self.att, IMG.streak, FALLBACK.spark, {
		Rate = 0, Lifetime = NumberRange.new(0.3, 0.65), SpreadAngle = Vector2.new(180, 180), Drag = 2.5,
		Acceleration = Vector3.new(0, -35, 0), Orientation = Enum.ParticleOrientation.VelocityParallel,
		Color = cs({ { 0, def.core }, { 1, def.main } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 4,
	})

	-- Orbiter mit texturierten Flow-Ribbons
	self.orbiters = {}
	local rng = Random.new(def.seed)
	for i = 1, def.orbiters do
		local col = def.orbColors[(i - 1) % #def.orbColors + 1]
		local p = create("Part", noPhys({ Name = "Orbiter", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.1, Material = Enum.Material.Neon, Color = col, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = self.fxFolder }))
		local a0 = create("Attachment", { Parent = p })
		local a1 = create("Attachment", { Parent = p })
		local tr = create("Trail", {
			Attachment0 = a0, Attachment1 = a1, Lifetime = 0.26, Enabled = false, FaceCamera = true, MinLength = 0.02,
			TextureMode = Enum.TextureMode.Stretch,
			Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.25, col }, { 1, col } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }),
			WidthScale = ns({ { 0, 1 }, { 1, 0 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3, Parent = p,
		})
		setTex(tr, IMG.flow)
		local axis = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1))
		if axis.Magnitude < 0.1 then axis = Vector3.yAxis end
		local u, v = basis(axis.Unit)
		table.insert(self.orbiters, {
			part = p, a0 = a0, a1 = a1, trail = tr, u = u, v = v, on = false,
			theta = rng:NextNumber(0, math.pi * 2), speed = rng:NextNumber(6, 10) * (rng:NextNumber() < 0.5 and -1 or 1),
			dist = rng:NextNumber(1.25, 1.6), w = 0.2,
		})
	end
	return self
end

function Orb:applyEmitterScale(r)
	local inward = self.def.inward
	self.flow.Size = ns({ { 0, 0.1 * r }, { 0.35, 0.32 * r }, { 1, 0 } })
	self.flow.Speed = inward and NumberRange.new(6 * r, 8 * r) or NumberRange.new(7 * r, 12 * r)
	self.motes.Size = ns({ { 0, 0.05 * r, 0.02 * r }, { 1, 0.02 * r } })
	self.motes.Speed = inward and NumberRange.new(3 * r, 5 * r) or NumberRange.new(3 * r, 6 * r)
	self.wisp.Size = ns({ { 0, 0.8 * r, 0.15 * r }, { 1, 2.2 * r, 0.5 * r } })
	self.wisp.Speed = NumberRange.new(0.4 * r, 1.4 * r)
	self.darkWisp.Size = ns({ { 0, 1.2 * r, 0.2 * r }, { 1, 2.8 * r, 0.4 * r } })
	self.darkWisp.Speed = NumberRange.new(0.3 * r, 1 * r)
	self.flare.Size = ns({ { 0, 2.6 * r }, { 1, 3.6 * r } })
	self.haze.Size = ns({ { 0, 4.5 * r }, { 1, 5.5 * r } })
	self.pulse.Size = ns({ { 0, 1 * r }, { 1, 4.2 * r } })
	self.sparks.Size = ns({ { 0, 0.15 + 0.1 * r, 0.05 }, { 1, 0 } })
	self.sparks.Speed = NumberRange.new(10 + 6 * r, 22 + 12 * r)
	self.light.Range = math.clamp(10 * r, 8, 60)
	self.appliedRadius = r
end

function Orb:burst(n) self.sparks:Emit(n) end

function Orb:update(dt)
	if self.alpha <= 0.001 and not self.wasVisible then return end
	self.t += dt
	local t, a, d = self.t, self.alpha, self.dissolve
	local seed = self.def.seed
	local r = self.radius * (1 + 0.05 * math.sin(t * 23) + 0.05 * math.noise(t * 6, seed, 0.5))
	local cf = self.cf
	local pop = a ^ 0.4

	for _, L in ipairs(self.layers) do
		local mul = L.isCore and (1 - 0.9 * d) or (1 + 0.55 * d)
		local size = math.max(0.05, L.factor * r * pop * mul)
		local md = L.meshData
		if md then
			L.part.Size = Vector3.one * size * (1 + md.amp)
			-- animierte Plasma-Verformung (jeden 2. Frame)
			md.frame += 1
			if md.frame % 2 == 0 and a > 0.01 then
				local tt = t * md.speed
				local k = math.clamp(1 + 2.5 * d, 1, 3)
				for _, vv in ipairs(md.vids) do
					local dir = vv.dir
					local n = math.noise(dir.X * md.freq + tt, dir.Y * md.freq - tt * 0.7, dir.Z * md.freq + md.seed)
					md.em:SetPosition(vv.id, dir * (1 + md.amp * math.clamp(n * 1.6 * k, -1, 1)))
				end
			end
		else
			L.part.Size = Vector3.one * size
		end
		L.part.CFrame = cf * CFrame.Angles(t * L.spin.X, t * L.spin.Y, t * L.spin.Z)
		L.part.Transparency = 1 - (1 - L.transp) * a
	end
	self.emitShell.Size = Vector3.one * math.max(0.1, r * (self.def.inward and 4.5 or 0.6))
	self.emitShell.CFrame = cf

	if self.appliedRadius < 0 or math.abs(self.radius - self.appliedRadius) / self.appliedRadius > 0.06 then
		self:applyEmitterScale(self.radius)
	end

	local on = a > 0.35
	self.flow.Enabled = on and d < 0.2
	self.motes.Enabled = on and d < 0.2
	self.wisp.Enabled = on
	self.darkWisp.Enabled = on
	self.flare.Enabled = on and d < 0.5
	self.haze.Enabled = on
	self.pulse.Enabled = on and d < 0.3
	self.light.Brightness = a * self.def.lightBrightness * (0.85 + 0.15 * math.sin(t * 31))

	self.rim.Enabled = a > 0.05
	self.rim.OutlineTransparency = 1 - 0.75 * a * (1 - d)
	self.rim.FillTransparency = 1 - 0.18 * a * (1 - d)

	local noiseAcc = Vector3.new(math.noise(t * 1.3, 1, seed), math.noise(t * 1.3, 2, seed) + 0.4, math.noise(t * 1.3, 3, seed)) * 6 * self.radius
	self.wisp.Acceleration = noiseAcc
	self.darkWisp.Acceleration = noiseAcc * 0.6

	for _, ob in ipairs(self.orbiters) do
		ob.theta += dt * ob.speed
		local R = r * ob.dist * (1 + 0.6 * d)
		ob.part.CFrame = CFrame.new(cf.Position + (ob.u * math.cos(ob.theta) + ob.v * math.sin(ob.theta)) * R)
		ob.part.Transparency = on and 0 or 1
		local w = ob.w * self.radius
		ob.a0.Position = Vector3.new(0, w * 0.5, 0)
		ob.a1.Position = Vector3.new(0, -w * 0.5, 0)
		if on ~= ob.on then
			ob.on = on
			ob.trail.Enabled = on
			if on then ob.trail:Clear() end
		end
	end

	self.wasVisible = a > 0.001
	if not self.wasVisible then
		for _, L in ipairs(self.layers) do L.part.CFrame = PARK end
		self.emitShell.CFrame = PARK
		self.rim.Enabled = false
	end
end

status("Orbs: Plasma-Huellen ...")
local blue = Orb.new({
	name = "OrbBlue", radius = 0.55, main = CFG.Blue, core = CFG.BlueCore, dark = CFG.BlueDark, accentA = Color3.fromRGB(40, 90, 255),
	inward = true, flowRate = 90, orbiters = 4, orbColors = { CFG.BlueCore, CFG.Blue }, lightBrightness = 5, seed = 11,
})
local red = Orb.new({
	name = "OrbRed", radius = 0.55, main = CFG.Red, core = CFG.RedCore, dark = CFG.RedDark, accentA = Color3.fromRGB(255, 100, 40),
	inward = false, flowRate = 80, orbiters = 4, orbColors = { CFG.RedCore, CFG.Red }, lightBrightness = 5, seed = 23,
})
local purple = Orb.new({
	name = "OrbPurple", radius = 1, main = CFG.Purple, core = CFG.PurpleCore, dark = CFG.PurpleDark,
	accentA = Color3.fromRGB(90, 110, 255), accentB = Color3.fromRGB(255, 60, 120),
	inward = true, flowRate = 130, orbiters = 8, orbColors = { CFG.Blue, CFG.Red, CFG.PurpleCore }, lightBrightness = 9, seed = 37,
})
local orbs = { blue, red, purple }

addUpdater(function(dt)
	for _, o in ipairs(orbs) do o:update(dt) end
	return true
end)

-- Energie-Link (texturierter Elektro-Strahl)
local linkBeam = create("Beam", {
	Attachment0 = blue.att, Attachment1 = red.att, Enabled = false, Segments = 30, FaceCamera = true,
	Width0 = 0.6, Width1 = 0.6, TextureMode = Enum.TextureMode.Stretch, TextureSpeed = 2.5, TextureLength = 1,
	Color = cs({ { 0, CFG.Blue }, { 0.5, CFG.PurpleCore }, { 1, CFG.Red } }),
	Transparency = ns({ { 0, 0.1 }, { 0.5, 0 }, { 1, 0.1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 4, Parent = blue.core,
})
setTex(linkBeam, IMG.electric)
local linkBeam2 = linkBeam:Clone()
linkBeam2.TextureSpeed = -3.5
linkBeam2.Parent = blue.core
setTex(linkBeam2, IMG.flow)

-- Blitzboegen (texturiert, scrollend)
local arcs = {}
for i = 1, 6 do
	local a0 = create("Attachment", { Parent = purple.core })
	local a1 = create("Attachment", { Parent = purple.core })
	local b = create("Beam", {
		Attachment0 = a0, Attachment1 = a1, Enabled = false, Segments = 18, FaceCamera = true,
		TextureMode = Enum.TextureMode.Stretch, TextureSpeed = (i % 2 == 0) and 4 or -4,
		Color = cs({ { 0, CFG.PurpleCore }, { 0.5, i % 2 == 0 and CFG.Blue or CFG.Red }, { 1, CFG.PurpleCore } }),
		Transparency = ns({ { 0, 0.3 }, { 0.5, 0 }, { 1, 0.3 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5, Parent = purple.core,
	})
	setTex(b, IMG.electric)
	arcs[i] = { a0 = a0, a1 = a1, beam = b }
end

-- Projektil-Ribbon (zwei Layer, gegenlaeufig)
local pTA0 = create("Attachment", { Parent = purple.core })
local pTA1 = create("Attachment", { Parent = purple.core })
local function makeTrail(lifetime, tex, colorSeq, transpSeq, bright)
	local tr = create("Trail", {
		Attachment0 = pTA0, Attachment1 = pTA1, Enabled = false, Lifetime = lifetime, FaceCamera = true, MinLength = 0.05,
		TextureMode = Enum.TextureMode.Stretch, Color = colorSeq, Transparency = transpSeq, WidthScale = ns({ { 0, 1 }, { 1, 0.3 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = bright, Parent = purple.core,
	})
	setTex(tr, tex)
	return tr
end
local purpleTrail = makeTrail(0.45, IMG.flow, cs({ { 0, CFG.PurpleCore }, { 0.3, CFG.Purple }, { 1, CFG.PurpleDark } }), ns({ { 0, 0.1 }, { 0.6, 0.55 }, { 1, 1 } }), 3)
local purpleTrail2 = makeTrail(0.25, IMG.electric, cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Purple } }), ns({ { 0, 0 }, { 1, 1 } }), 5)

local arcTimer = 0
addUpdater(function(dt)
	local r = purple.radius
	local on = purple.alpha > 0.3 and purple.dissolve < 0.6
	arcTimer += dt
	if arcTimer > 0.045 then
		arcTimer = 0
		for _, arc in ipairs(arcs) do
			if on and math.random() < 0.7 then
				arc.beam.Enabled = true
				arc.a0.Position = randUnit() * r * 1.05
				arc.a1.Position = randUnit() * r * 1.15
				arc.beam.CurveSize0 = (math.random() - 0.5) * r * 2
				arc.beam.CurveSize1 = (math.random() - 0.5) * r * 2
				arc.beam.Width0 = 0.15 + math.random() * 0.2 * r
				arc.beam.Width1 = 0.1 + math.random() * 0.12 * r
			else
				arc.beam.Enabled = false
			end
		end
	end
	pTA0.Position = Vector3.new(0, r * 0.8, 0)
	pTA1.Position = Vector3.new(0, -r * 0.8, 0)

	if linkBeam.Enabled then
		linkBeam.CurveSize0 = (math.random() - 0.5) * 1.6
		linkBeam.CurveSize1 = (math.random() - 0.5) * 1.6
		linkBeam2.CurveSize0 = -linkBeam.CurveSize0 * 0.6
		linkBeam2.CurveSize1 = -linkBeam.CurveSize1 * 0.6
	end

	-- Boden-Kontaktlicht
	if purple.alpha > 0.05 then
		local p = purple.cf.Position
		local h = math.max(0, p.Y - FLOOR_Y)
		local k = math.clamp(1 - h / (r * 3 + 8), 0, 1)
		local s = r * 4.5 + 4
		groundGlowPart.Size = Vector3.new(s, 0.1, s)
		groundGlowPart.CFrame = CFrame.new(p.X, FLOOR_Y + 0.08, p.Z)
		groundGlow.ImageTransparency = 1 - 0.85 * k * purple.alpha * (1 - purple.dissolve)
	else
		groundGlowPart.CFrame = PARK
	end
	return true
end)

local function fadeOrb(orb, target, dur)
	if dur <= 0 then orb.alpha = target return end
	local from = orb.alpha
	animate(dur, function(a) orb.alpha = lerp(from, target, easeOutCubic(a)) end)
end

--// RIM LIGHT + CHARACTER HIGHLIGHT --------------------------------------------------
local rimPart = create("Part", noPhys({ Name = "RimLight", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = scene }))
local rimLight = create("SpotLight", { Face = Enum.NormalId.Front, Angle = 80, Range = 18, Brightness = 2, Color = Color3.fromRGB(140, 120, 255), Shadows = false, Parent = rimPart })
local highlight

addUpdater(function()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		local away = root.Position - camera.CFrame.Position
		away = Vector3.new(away.X, 0, away.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.zAxis
		rimPart.CFrame = CFrame.lookAt(root.Position + away * 5 + Vector3.new(0, 3.5, 0), root.Position + Vector3.new(0, 1, 0))
	end
	return true
end)

--// RIG + POSES ---------------------------------------------------------------------
local origC0 = setmetatable({}, { __mode = "k" })

local function getRig(char)
	local rig = {}
	rig.hum = char:FindFirstChildOfClass("Humanoid")
	rig.root = char:FindFirstChild("HumanoidRootPart")
	if rig.hum and rig.hum.RigType == Enum.HumanoidRigType.R15 then
		rig.r15 = true
		rig.rHand = char:FindFirstChild("RightHand")
		rig.lHand = char:FindFirstChild("LeftHand")
		local rua, lua, ut = char:FindFirstChild("RightUpperArm"), char:FindFirstChild("LeftUpperArm"), char:FindFirstChild("UpperTorso")
		rig.rShoulder = rua and rua:FindFirstChild("RightShoulder")
		rig.lShoulder = lua and lua:FindFirstChild("LeftShoulder")
		rig.waist = ut and ut:FindFirstChild("Waist")
		for _, m in ipairs({ rig.rShoulder, rig.lShoulder, rig.waist }) do
			if m and not origC0[m] then origC0[m] = m.C0 end
		end
	else
		rig.rHand = char:FindFirstChild("Right Arm")
		rig.lHand = char:FindFirstChild("Left Arm")
	end
	return rig
end

local POSES = {
	charge = { r = CFrame.Angles(math.rad(75), 0, math.rad(38)),  l = CFrame.Angles(math.rad(75), 0, math.rad(-38)), w = CFrame.identity },
	merge  = { r = CFrame.Angles(math.rad(92), 0, math.rad(-14)), l = CFrame.Angles(math.rad(92), 0, math.rad(14)),  w = CFrame.Angles(math.rad(-4), 0, 0) },
	launch = { r = CFrame.Angles(math.rad(92), 0, math.rad(-6)),  l = CFrame.Angles(math.rad(-15), 0, math.rad(-12)), w = CFrame.Angles(0, math.rad(22), 0) },
	rest   = { r = CFrame.identity, l = CFrame.identity, w = CFrame.identity },
}

local function setPose(rig, name, dur)
	if not rig.r15 then return end
	local pose = POSES[name]
	local joints = { { rig.rShoulder, pose.r }, { rig.lShoulder, pose.l }, { rig.waist, pose.w } }
	local from, to = {}, {}
	for i, j in ipairs(joints) do
		if j[1] and origC0[j[1]] then
			from[i] = j[1].C0
			to[i] = origC0[j[1]] * j[2]
		end
	end
	animate(dur, function(a)
		local e = easeOutCubic(a)
		for i, j in ipairs(joints) do
			if from[i] and j[1].Parent then j[1].C0 = from[i]:Lerp(to[i], e) end
		end
	end)
end

--// PILLAR ERASE ---------------------------------------------------------------------
local function erasePillar(pl, orbPos, dir)
	if not pl.alive then return end
	pl.alive = false
	for _, e in ipairs(pl.parts) do
		e.part.Transparency = 1
		e.part.CanCollide = false
		for _, t in ipairs(e.part:GetChildren()) do
			if t:IsA("Texture") then t.Transparency = 1 end
		end
	end
	for _, l in ipairs(pl.lights) do l.Enabled = false end

	local center = pl.pos + Vector3.new(0, pl.height * 0.5, 0)
	fxAt(center, "streaks", 35)
	fxAt(center, "embers", 25)
	fxAt(center, "smoke", 6)
	fxAt(pl.pos + Vector3.new(0, 0.5, 0), "chips", 30)
	fxAt(pl.pos + Vector3.new(0, 0.3, 0), "dust", 8)

	for _ = 1, 24 do
		local d = debrisPool:get()
		local s = 0.5 + math.random() * 1.2
		local baseSize = Vector3.new(s, s * (0.6 + math.random() * 0.8), s * (0.6 + math.random() * 0.6))
		d.Size = baseSize
		d.Color = pl.stone
		d.Material = Enum.Material.Basalt
		d.CFrame = CFrame.new(pl.pos + Vector3.new((math.random() - 0.5) * 2.4, 1 + math.random() * pl.height, (math.random() - 0.5) * 2.4))
			* CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		d.Transparency = 0
		d.Anchored = false
		d.CanCollide = true
		local away = d.Position - orbPos
		away = Vector3.new(away.X, 0, away.Z)
		away = away.Magnitude > 0.01 and away.Unit or Vector3.xAxis
		d.AssemblyLinearVelocity = away * (16 + math.random() * 20) + dir * (28 + math.random() * 30) + Vector3.new(0, 8 + math.random() * 24, 0)
		d.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 22

		local life = 0.9 + math.random() * 1.0
		task.delay(0.05 + math.random() * 0.5, function()
			animate(life, function(a)
				d.Color = pl.stone:Lerp(CFG.Purple, math.min(1, a * 2.2)):Lerp(CFG.PurpleCore, math.max(0, a * 2 - 1))
				if a > 0.3 and d.Material ~= Enum.Material.Neon then d.Material = Enum.Material.Neon end
				d.Size = baseSize * math.max(0.05, 1 - a ^ 1.6)
				d.Transparency = a ^ 3
			end, function() debrisPool:release(d) end)
		end)
	end
end

local function resetScene()
	for _, pl in ipairs(pillars) do
		if not pl.alive then
			pl.alive = true
			for _, e in ipairs(pl.parts) do
				e.part.Transparency = e.transp
				e.part.CanCollide = e.collide
				for _, t in ipairs(e.part:GetChildren()) do
					if t:IsA("Texture") then t.Transparency = 0.3 end
				end
			end
			for _, l in ipairs(pl.lights) do l.Enabled = true end
		end
	end
	for _, tr in ipairs(activeTrenches) do trenchPool:release(tr) end
	table.clear(activeTrenches)
end

--// THE CAST ------------------------------------------------------------------------
local casting = false

local function cast()
	if casting then return end
	local char = player.Character
	if not char then return end
	local rig = getRig(char)
	if not (rig.hum and rig.root and rig.rHand and rig.lHand) or rig.hum.Health <= 0 then return end
	casting = true

	local hum, root = rig.hum, rig.root
	local saved = { ws = hum.WalkSpeed, jp = hum.JumpPower, jh = hum.JumpHeight, ar = hum.AutoRotate }
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = 0, 0, 0, false

	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
	root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
	root.AssemblyLinearVelocity = Vector3.zero
	local rightV = root.CFrame.RightVector

	local function handPos(hand, gripName, side)
		local g = hand:FindFirstChild(gripName)
		local base = g and g.WorldPosition or hand.Position
		return base + Vector3.new(0, 0.45, 0) + rightV * 0.25 * side + flat * 0.25
	end

	------------------------------------------------------------ 1. CHARGE
	setMood("charge", 0.6)
	vignetteTo(0, 0.6)
	fovTarget = -7
	setPose(rig, "charge", 0.35)
	blue.radius, red.radius = 0.5, 0.5
	blue.cf = CFrame.new(handPos(rig.lHand, "LeftGripAttachment", -1))
	red.cf = CFrame.new(handPos(rig.rHand, "RightGripAttachment", 1))
	fadeOrb(blue, 1, 0.35)
	fadeOrb(red, 1, 0.35)

	local phase, mergeA = "hold", 0
	local P, startB, startR
	addUpdater(function()
		if phase == "hold" then
			blue.cf = CFrame.new(handPos(rig.lHand, "LeftGripAttachment", -1))
			red.cf = CFrame.new(handPos(rig.rHand, "RightGripAttachment", 1))
			return true
		elseif phase == "merge" then
			local e = easeInOutCubic(mergeA)
			local ang = mergeA * math.pi * 3
			local off = (rightV * math.cos(ang) + Vector3.yAxis * math.sin(ang)) * 1.1 * math.sin(math.pi * e)
			blue.cf = CFrame.new(startB:Lerp(P, e) + off)
			red.cf = CFrame.new(startR:Lerp(P, e) - off)
			return true
		end
		return false
	end)

	local sparkAcc = 0
	animate(1.25, function(a, dt)
		blue.radius = lerp(0.5, 0.8, easeOutCubic(a))
		red.radius = blue.radius
		trauma = math.max(trauma, 0.12 + 0.2 * a)
		sparkAcc += dt
		if sparkAcc > 0.12 then
			sparkAcc = 0
			blue:burst(4)
			red:burst(6)
		end
		if highlight then
			highlight.OutlineColor = CFG.Blue:Lerp(CFG.Red, 0.5 + 0.5 * math.sin(os.clock() * 12))
			highlight.OutlineTransparency = lerp(0.75, 0.2, a)
		end
		rimLight.Brightness = lerp(2, 4.5, a)
		rimLight.Color = CFG.Blue:Lerp(CFG.Red, 0.5 + 0.5 * math.sin(os.clock() * 7))
	end)
	scaledWait(1.25)

	------------------------------------------------------------ 2. MERGE
	P = (root.CFrame * CFrame.new(0, 1.4, -3.2)).Position
	startB, startR = blue.cf.Position, red.cf.Position
	phase = "merge"
	setPose(rig, "merge", 0.3)
	linkBeam.Enabled = true
	linkBeam2.Enabled = true
	animate(0.6, function(a)
		mergeA = a
		trauma = math.max(trauma, 0.25 + 0.3 * a)
		fovTarget = lerp(-7, -12, a)
		local w = 0.3 + 0.7 * a
		linkBeam.Width0, linkBeam.Width1 = w, w
		linkBeam2.Width0, linkBeam2.Width1 = w * 1.6, w * 1.6
	end)
	scaledWait(0.6)
	phase = "done"
	linkBeam.Enabled = false
	linkBeam2.Enabled = false

	------------------------------------------------------------ 3. FUSION IMPACT
	fadeOrb(blue, 0, 0)
	fadeOrb(red, 0, 0)
	purple.cf = CFrame.new(P)
	purple.radius = 0.6
	purple.dissolve = 0
	purple.alpha = 1

	impactFrame(0.12, 1)
	addShake(0.6)
	fovKick += 9
	distortionSphere(P, 1, 18, 0.55)
	fxAt(P, "streaks", 70)
	fxAt(P, "embers", 30)
	fxAt(P, "flare", 2)
	fxAt(P, "shockAir", 2)
	purple:burst(40)
	setMood("release", 0.4)
	if highlight then highlight.OutlineColor = CFG.Purple end
	rimLight.Color = CFG.Purple
	scaledWait(0.12)

	------------------------------------------------------------ 4. GROW
	fxAt(P, "implode", 2)
	animate(0.8, function(a)
		purple.radius = lerp(0.6, 2.0, easeOutBack(a))
		purple.cf = CFrame.new(P + Vector3.new(0, math.sin(a * math.pi) * 0.25, 0))
		trauma = math.max(trauma, 0.3)
	end)
	scaledWait(0.45)
	setPose(rig, "launch", 0.2)
	scaledWait(0.35)

	------------------------------------------------------------ 5. LAUNCH
	local S = P
	local Rmax = CFG.ProjectileRadius
	local endY = FLOOR_Y + Rmax * 0.55
	impactFrame(0.07, 0.8)
	addShake(0.85)
	fovKick += 18
	speedIntensity = 1
	tween(post.dof, 0.2, { FarIntensity = 0.5 })
	local feet = Vector3.new(root.Position.X, FLOOR_Y + 0.15, root.Position.Z)
	fxAt(feet, "shockBig", 1)
	fxAt(feet, "dust", 25)
	fxAt(S, "shockAir", 1)
	root.AssemblyLinearVelocity = -flat * 28
	purpleTrail.Enabled, purpleTrail2.Enabled = true, true
	purpleTrail:Clear()
	purpleTrail2:Clear()

	local trench = trenchPool:get()
	table.insert(activeTrenches, trench)
	trench.scorch.ImageTransparency = 0
	trench.glow.ImageTransparency = 0

	local acc = 0
	animate(CFG.ProjectileTime, function(a, dt)
		local dist = CFG.ProjectileRange * (0.65 * a + 0.35 * a * a)
		local grow = easeOutCubic(math.clamp(a / 0.18, 0, 1))
		purple.radius = lerp(2.0, Rmax, grow)
		local pos = S + flat * dist
		pos = Vector3.new(pos.X, lerp(S.Y, endY, grow), pos.Z)
		purple.cf = CFrame.lookAt(pos, pos + flat)

		local startG = Vector3.new(S.X, FLOOR_Y + 0.07, S.Z) + flat * 2
		local endG = Vector3.new(pos.X, FLOOR_Y + 0.07, pos.Z)
		local len = math.max(0.1, (endG - startG):Dot(flat))
		local mid = startG + flat * (len / 2)
		trench.part.Size = Vector3.new(purple.radius * 1.7, 0.1, len)
		trench.part.CFrame = CFrame.lookAt(mid, mid + flat)

		for _, pl in ipairs(pillars) do
			if pl.alive then
				local dx = Vector3.new(pl.pos.X - pos.X, 0, pl.pos.Z - pos.Z).Magnitude
				if dx < purple.radius + pl.radius then
					erasePillar(pl, pos, flat)
					addShake(0.22)
					fovKick += 2
				end
			end
		end

		acc += dt
		if acc > 0.03 then
			acc = 0
			local g = Vector3.new(pos.X, FLOOR_Y + 0.2, pos.Z)
			fxAt(g + rightV * purple.radius * 0.8, "dust", 2)
			fxAt(g - rightV * purple.radius * 0.8, "dust", 2)
			fxAt(g + rightV * purple.radius * 0.6, "chips", 2)
			fxAt(g - rightV * purple.radius * 0.6, "chips", 2)
			fxAt(g, "embers", 4)
		end
		trauma = math.max(trauma, 0.45 * (1 - a) + 0.15)
		speedIntensity = 1 - a * 0.6
	end)
	scaledWait(CFG.ProjectileTime)

	------------------------------------------------------------ 6. DISSOLVE
	local endPos = purple.cf.Position
	speedIntensity = 0
	purpleTrail.Enabled, purpleTrail2.Enabled = false, false
	distortionSphere(endPos, Rmax * 1.5, Rmax * 5, 0.75)
	fxAt(Vector3.new(endPos.X, FLOOR_Y + 0.15, endPos.Z), "shockBig", 1)
	fxAt(endPos, "shockAir", 2)
	fxAt(endPos, "streaks", 60)
	fxAt(endPos, "smoke", 18)
	purple.wisp:Emit(30)
	purple.darkWisp:Emit(14)
	impactFrame(0, 0.45)
	addShake(0.4)
	fovKick += 6
	animate(0.8, function(a)
		purple.dissolve = a
		purple.alpha = 1 - a ^ 1.5
		purple.radius = Rmax * (1 + 0.15 * a)
	end, function()
		purple.alpha = 0
		purple.dissolve = 0
	end)
	tween(trench.glow, 2.5, { ImageTransparency = 1 })

	setMood("idle", 1.2)
	fovTarget = 0
	vignetteTo(0.15, 1)
	tween(post.dof, 0.8, { FarIntensity = 0.22 })
	setPose(rig, "rest", 0.5)
	if highlight then tween(highlight, 0.8, { OutlineTransparency = 0.75, OutlineColor = Color3.fromRGB(150, 130, 255) }) end
	tween(rimLight, 0.8, { Brightness = 2, Color = Color3.fromRGB(140, 120, 255) })

	scaledWait(0.6)
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = saved.ws, saved.jp, saved.jh, saved.ar
	casting = false
end

--// CHARACTER SETUP ----------------------------------------------------------------
local function onCharacter(char)
	local root = char:WaitForChild("HumanoidRootPart", 10)
	if not root then return end
	task.wait(0.1)
	root.CFrame = CFrame.new(O + Vector3.new(0, 4, 45))
	if highlight then highlight:Destroy() end
	highlight = create("Highlight", {
		Adornee = char, FillTransparency = 1, FillColor = CFG.Purple, OutlineColor = Color3.fromRGB(150, 130, 255),
		OutlineTransparency = 0.75, DepthMode = Enum.HighlightDepthMode.Occluded, Parent = char,
	})
	casting = false
end

if player.Character then task.spawn(onCharacter, player.Character) end
player.CharacterAdded:Connect(onCharacter)

--// INPUT ---------------------------------------------------------------------------
local autoLoop = false
local function startLoop()
	task.spawn(function()
		while autoLoop do
			cast()
			task.wait(1.2)
			if autoLoop then resetScene() end
		end
	end)
end

UserInputService.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == CFG.Key then
		task.spawn(cast)
	elseif input.KeyCode == CFG.LoopKey then
		autoLoop = not autoLoop
		if autoLoop then startLoop() end
	elseif input.KeyCode == CFG.ResetKey then
		resetScene()
	end
end)
castButton.Activated:Connect(function() task.spawn(cast) end)

setMood("idle", 0.1)

-- Loading ausblenden + Status melden
local texState = imagesOk and "prozedural" or "Fallback"
local meshState = (meshesOk and #COLUMN_MESHES > 0) and "prozedural" or "Fallback"
print(("[VFX] bereit | Texturen: %s | Meshes: %s"):format(texState, meshState))
status(("Bereit  |  Texturen: %s  |  Meshes: %s"):format(texState, meshState))
task.wait(0.6)
tween(loadBg, 0.6, { BackgroundTransparency = 1 })
tween(loadText, 0.6, { TextTransparency = 1 })
task.delay(0.7, function() loadGui:Destroy() end)

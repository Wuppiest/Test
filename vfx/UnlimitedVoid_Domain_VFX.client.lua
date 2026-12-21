--[[
	=====================================================================
	 UNLIMITED VOID  -  DOMAIN EXPANSION  -  VFX TEST SCENE  (Roblox / Luau)
	=====================================================================
	 Setup:
	   1. LocalScript in  StarterPlayer > StarterPlayerScripts
	      (nicht gleichzeitig mit PurpleFusion laufen lassen - beide bauen eine Arena)
	   2. Studio:  Lighting.Technology = Future,  Grafikqualitaet 8-10
	   3. Play -> Generierungs-Screen -> Teleport in die Arena

	 Steuerung:
	   E = Domain oeffnen  (waehrend aktiv: E = Domain vorzeitig kollabieren)
	   C = Cinematic-Kamera an/aus      R = Auto-Loop      (Mobile: Button)

	 Ablauf:
	   1. Handzeichen   - Close-up, Tinten-Ausbreitung am Boden, schwarze Tendrils
	   2. Expansion     - schwarze Kugel mit weissem Fresnel-Rand waechst ueber
	                      die Kamera hinweg -> nahtloser Wechsel ins Innere
	   3. Reveal        - Flash + Hitstop, Titelkarte, Kosmos: Sternenfeld-Kuppel,
	                      Nebel-Huelle (ForceField), Galaxie, Horizont-Ring,
	                      spiegelnder Boden, Lichtstrahlen, Info-Ströme
	   4. Hold          - Informations-Pulse (Flash / CA / FOV), Levitation
	   5. Kollaps       - Domain zersplittert in Glas-Shards (Mesh), Arena kehrt zurueck

	 Technik:
	   EditableImage  -> 20 prozedurale Texturen (Sternenfeld 512x256, Galaxie,
	                     Nebel, Tinte, Erosions-Flipbook, Ringe, Streaks ...)
	   EditableMesh   -> nach innen gerichtete Himmelskugeln, Saeulen, Felsen,
	                     facettierte Glas-Shards
	   Fallback       -> Standardtexturen + Part-Geometrie, falls nicht verfuegbar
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
	ArenaOrigin     = Vector3.new(0, 300, 0),
	Key             = Enum.KeyCode.E,
	CineKey         = Enum.KeyCode.C,
	LoopKey         = Enum.KeyCode.R,

	DomainRadius    = 110,
	DomainDuration  = 8,
	ExpandTime      = 1.6,
	CinematicCamera = true,

	TitleSmall      = "DOMAIN EXPANSION",
	TitleBig        = "UNLIMITED VOID",
	TitleKanji      = "領域展開",

	White           = Color3.fromRGB(240, 245, 255),
	Ice             = Color3.fromRGB(150, 210, 255),
	Cyan            = Color3.fromRGB(90, 200, 255),
	Violet          = Color3.fromRGB(150, 100, 255),
	DeepBlue        = Color3.fromRGB(20, 30, 90),

	BaseFOV         = 70,
	UseProceduralTextures = true,
	UseProceduralMeshes   = true,
}

local FALLBACK = {
	spark   = "rbxasset://textures/particles/sparkles_main.dds",
	smoke   = "rbxasset://textures/particles/smoke_main.dds",
	core    = "rbxasset://textures/particles/explosion01_core_main.dds",
	shock   = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
}

local O       = CFG.ArenaOrigin
local FLOOR_Y = O.Y
local PARK    = CFrame.new(0, 1e4, 0)
local R_MAX   = CFG.DomainRadius

--// UTIL --------------------------------------------------------------------
local warnedProps = {}
local function safeSet(inst, k, v)
	local ok, err = pcall(function() inst[k] = v end)
	if not ok then
		local key = inst.ClassName .. "." .. tostring(k)
		if not warnedProps[key] then
			warnedProps[key] = true
			warn("[VOID] " .. key .. ": " .. tostring(err))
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
local function easeInExpo(t) return t <= 0 and 0 or 2 ^ (10 * t - 10) end

local function randUnit()
	local z = math.random() * 2 - 1
	local th = math.random() * math.pi * 2
	local r = math.sqrt(1 - z * z)
	return Vector3.new(r * math.cos(th), r * math.sin(th), z)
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

local function fbmTileU(u, v, sx, sy, seed, oct)
	local a = u * math.pi * 2
	return fbm3(math.cos(a) * sx + seed, v * sy, math.sin(a) * sx - seed, oct)
end

--// LOADING ------------------------------------------------------------------
local playerGui = player:WaitForChild("PlayerGui")
for _, n in ipairs({ "VOID_Overlay", "VOID_Loading" }) do
	local g = playerGui:FindFirstChild(n)
	if g then g:Destroy() end
end
local loadGui = create("ScreenGui", { Name = "VOID_Loading", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 100, Parent = playerGui })
local loadBg = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(2, 3, 8), BorderSizePixel = 0, Parent = loadGui })
local loadText = create("TextLabel", {
	Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 18,
	TextColor3 = Color3.fromRGB(190, 215, 255), Text = "Generiere Void-Assets ...", Parent = loadBg,
})
local function status(s) loadText.Text = s end

--// PROCEDURAL TEXTURES -----------------------------------------------------------
local IMG = {}
local imagesOk = CFG.UseProceduralTextures
local function q8(c) return math.clamp(math.floor(c * 255 + 0.5), 0, 255) end

local function bake(w, h, fn)
	if not imagesOk then return nil end
	local okImg, img = pcall(function() return AssetService:CreateEditableImage({ Size = Vector2.new(w, h) }) end)
	if not okImg or not img then
		imagesOk = false
		warn("[VOID] EditableImage nicht verfuegbar -> Fallback. " .. tostring(img))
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
			if y % 20 == 0 then task.wait() end
		end
		img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), buf)
	end)
	if not okFill then
		warn("[VOID] Bake-Fehler: " .. tostring(err))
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

local function radial(u, v)
	local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
	return math.sqrt(dx * dx + dy * dy), dx, dy
end

local function generateTextures()
	status("Texturen: Basis-Partikel ...")
	IMG.glow = bake(128, 128, function(u, v)
		local a = math.clamp(1 - radial(u, v), 0, 1)
		return 1, 1, 1, a * a * (0.55 + 0.45 * a)
	end)
	IMG.dot = bake(64, 64, function(u, v)
		local d = radial(u, v)
		return 1, 1, 1, math.clamp(math.exp(-(d / 0.18) ^ 2) + math.clamp(1 - d, 0, 1) ^ 4 * 0.35, 0, 1)
	end)
	IMG.streak = bake(64, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local l = math.clamp(1 - math.abs(dy), 0, 1) ^ 1.3
		local core = math.exp(-dx * dx * 220) * l
		local c = 0.78 + 0.22 * core
		return c, c, c, math.clamp(math.exp(-dx * dx * 28) * l * 0.7 + core, 0, 1)
	end)
	IMG.star = bake(128, 128, function(u, v)
		local d, dx, dy = radial(u, v)
		local g = math.clamp(1 - d, 0, 1) ^ 3
		local rays = math.exp(-math.abs(dx) * 30) * math.clamp(1 - math.abs(dy), 0, 1) ^ 2
			+ math.exp(-math.abs(dy) * 30) * math.clamp(1 - math.abs(dx), 0, 1) ^ 2
		local diag = (math.exp(-math.abs(dx - dy) * 34) + math.exp(-math.abs(dx + dy) * 34)) * math.clamp(1 - d, 0, 1) ^ 3 * 0.45
		return 1, 1, 1, math.clamp(g * 0.9 + rays * 0.8 + diag, 0, 1)
	end)

	status("Texturen: Rauch / Erosions-Flipbook ...")
	IMG.wisp = bake(256, 256, function(u, v)
		local m = math.clamp(1 - radial(u, v), 0, 1) ^ 1.2
		local n = cloud(u, v, 1.7)
		local c = 0.68 + 0.32 * math.clamp(n, 0, 1)
		return c, c, c, smooth(0.22, 0.85, n * m * 1.25 + m * 0.12)
	end)
	IMG.erode = bake(256, 256, function(_, _, x, y)
		local t = ((y // 64) * 4 + (x // 64)) / 15
		local lu, lv = (x % 64 + 0.5) / 64, (y % 64 + 0.5) / 64
		local s = 0.82 + 0.28 * t
		local cu, cv = (lu - 0.5) / s + 0.5, (lv - 0.5) / s + 0.5
		local m = math.clamp(1 - radial(cu, cv), 0, 1) ^ 1.1
		local n = cloud(cu * 0.85, cv * 0.85, 3.3 + t * 0.5)
		local dens = n * m * 1.35
		local thr = 0.06 + t * 0.78
		local edge = smooth(thr, thr + 0.04, dens) - smooth(thr + 0.06, thr + 0.22, dens)
		local c = math.clamp(0.62 + 0.38 * n + math.max(edge, 0) * 0.7, 0, 1)
		return c, c, c, smooth(thr, thr + 0.12, dens)
	end)

	status("Texturen: Ringe / Flow ...")
	IMG.ring = bake(256, 256, function(u, v)
		local d, dx, dy = radial(u, v)
		local ang = math.atan2(dy, dx)
		local br = fbm3(math.cos(ang) * 2.5, math.sin(ang) * 2.5, d * 3, 4) * 1.6 + 0.5
		local ring = math.exp(-((d - 0.8) / 0.065) ^ 2)
		local inner = math.exp(-((d - 0.66) / 0.2) ^ 2) * 0.3
		return 1, 1, 1, math.clamp(ring * (0.4 + 0.8 * br) + inner * br, 0, 1)
	end)
	IMG.flow = bake(256, 64, function(u, v)
		local n = fbmTileU(u, v, 1.2, 5, 31, 4) * 1.7 + 0.5
		local c = 0.72 + 0.28 * n
		return c, c, c, math.clamp(smooth(0.22, 0.82, n) * math.sin(math.pi * v) ^ 0.8, 0, 1)
	end)
	IMG.ray = bake(64, 256, function(u, v)
		local x = (u - 0.5) * 2
		local n = fbmTileU(v, u, 2, 2, 91, 3) * 1.6 + 0.5
		return 1, 1, 1, math.clamp(math.exp(-(x / 0.35) ^ 2) * (0.45 + 0.55 * n), 0, 1)
	end)

	status("Texturen: Sternenfeld 512x256 ...")
	local srng = Random.new(77)
	IMG.starfield = bake(512, 256, function(u, v)
		local n1 = fbmTileU(u, v, 1.4, 3, 13, 5) * 1.7 + 0.5
		local n2 = fbmTileU(u, v, 2.6, 6, 29, 4) * 1.7 + 0.5
		local band = math.exp(-((v - 0.5 - 0.12 * math.sin(u * math.pi * 2)) / 0.2) ^ 2)
		local neb = math.clamp(n1 * band * 1.35 + n2 * 0.22 - 0.25, 0, 1)
		local r = neb * (0.32 * n2 + 0.12) + 0.008
		local g = neb * (0.16 + 0.1 * n1) + 0.01
		local b = neb * 0.6 + 0.025
		local s = srng:NextNumber()
		if s < 0.005 then
			local k = 0.5 + srng:NextNumber() * 0.5
			r += k; g += k; b += k
		elseif s < 0.022 then
			local k = 0.25 * srng:NextNumber()
			r += k; g += k; b += k * 1.25
		end
		return r, g, b, 1
	end)

	status("Texturen: Nebel / Galaxie ...")
	IMG.nebula = bake(256, 256, function(u, v)
		local n = fbmTileU(u, v, 1.8, 4, 83, 5) * 1.7 + 0.5
		local w = smooth(0.45, 0.95, n)
		return w, w, w, 1
	end)
	IMG.galaxy = bake(256, 256, function(u, v)
		local r, dx, dy = radial(u, v)
		r += 1e-4
		local th = math.atan2(dy, dx)
		local arms = (0.5 + 0.5 * math.cos(2 * (th - math.log(r) * 2.8))) ^ 3
		local n = fbm3(dx * 5, dy * 5, 5.5, 4) * 1.6 + 0.5
		local disc = math.exp(-r * 3.2)
		local core = math.exp(-(r / 0.09) ^ 2)
		local a = math.clamp(core * 1.2 + arms * disc * (0.5 + 0.9 * n) * 1.4 + disc * 0.15, 0, 1) * (1 - smooth(0.85, 1, r))
		return 0.72 + 0.28 * core, 0.78 + 0.12 * core, 1, a
	end)

	status("Texturen: Tinte / Boden / Horizont ...")
	IMG.ink = bake(256, 256, function(u, v)
		local d, dx, dy = radial(u, v)
		local ang = math.atan2(dy, dx)
		local n = fbm3(math.cos(ang) * 2, math.sin(ang) * 2, d * 2, 4)
		local edge = 0.8 + n * 0.35
		local a = 1 - smooth(edge - 0.1, edge, d)
		local spl = fbm3(dx * 9, dy * 9, 3.3, 3) > 0.22 and smooth(edge + 0.14, edge, d) or 0
		return 0.02, 0.015, 0.05, math.clamp(math.max(a * 0.96, spl * 0.85), 0, 1)
	end)
	IMG.voidFloor = bake(256, 256, function(u, v)
		local d, dx, dy = radial(u, v)
		local ripple = (0.5 + 0.5 * math.cos(d * 70 - fbm3(dx * 3, dy * 3, 4.4, 3) * 6)) ^ 6
		local fade = math.clamp(1 - d, 0, 1)
		local n = fbm3(dx * 4, dy * 4, 9.1, 4) * 1.6 + 0.5
		local a = (ripple * 0.35 + n * 0.2) * fade ^ 0.7 + math.exp(-(d / 0.1) ^ 2) * 0.3
		return 0.75, 0.84, 1, math.clamp(a, 0, 1)
	end)
	IMG.horizon = bake(256, 256, function(u, v)
		local d = radial(u, v)
		return 1, 1, 1, math.clamp(math.exp(-((d - 0.965) / 0.012) ^ 2) + 0.45 * math.exp(-((d - 0.94) / 0.07) ^ 2), 0, 1)
	end)

	status("Texturen: Stein / Screen ...")
	IMG.stone = bake(256, 256, function(u, v)
		local function base(x, y)
			return fbm3(x * 6, y * 6, 3.1, 4), math.clamp(1 - math.abs(fbm3(x * 4 + 9, y * 4, 8.7, 3) * 2.4), 0, 1) ^ 10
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
	local grng = Random.new(5)
	IMG.grain = bake(128, 128, function()
		local g = grng:NextNumber()
		return g, g, g, 1
	end)
	IMG.vignette = bake(256, 256, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		return 0, 0, 0, smooth(0.55, 1.4, math.sqrt(dx * dx * 0.85 + dy * dy)) ^ 1.15
	end)
	IMG.edge = bake(256, 256, function(u, v)
		return 1, 1, 1, smooth(0.75, 1.38, radial(u, v))
	end)
end

if CFG.UseProceduralTextures then generateTextures() end

--// PROCEDURAL MESHES --------------------------------------------------------------
local meshesOk = CFG.UseProceduralMeshes

local function newMesh()
	if not meshesOk then return nil end
	local ok, em = pcall(function() return AssetService:CreateEditableMesh() end)
	if ok and em then return em end
	meshesOk = false
	warn("[VOID] EditableMesh nicht verfuegbar -> Part-Fallback. " .. tostring(em))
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
		warn("[VOID] CreateMeshPartAsync: " .. tostring(mp))
		return nil
	end
	local parent
	for k, v in pairs(props) do
		if k == "Parent" then parent = v else safeSet(mp, k, v) end
	end
	if parent then mp.Parent = parent end
	return mp
end

-- UV-Kugel; inward = true dreht die Wicklung -> von innen sichtbar (Himmelskuppel)
local function buildSphere(segU, segV, posFn, inward)
	local em = newMesh()
	if not em then return nil end
	local ok, res = pcall(function()
		local grid, nrm = {}, {}
		for j = 0, segV do
			grid[j] = {}
			local phi = math.pi * j / segV
			for i = 0, segU - 1 do
				local th = 2 * math.pi * i / segU
				local dir = Vector3.new(math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th))
				local id = em:AddVertex(posFn(dir))
				grid[j][i] = id
				nrm[id] = autoNormal(em, inward and -dir or dir)
			end
		end
		local uv = {}
		for j = 0, segV do
			uv[j] = {}
			for i = 0, segU do uv[j][i] = em:AddUV(Vector2.new(i / segU, j / segV)) end
		end
		local function tri(a, b, c, ua, ub, uc)
			if inward then b, c, ub, uc = c, b, uc, ub end
			local f = em:AddTriangle(a, b, c)
			em:SetFaceNormals(f, { nrm[a], nrm[b], nrm[c] })
			em:SetFaceUVs(f, { ua, ub, uc })
		end
		for j = 0, segV - 1 do
			for i = 0, segU - 1 do
				local i2 = (i + 1) % segU
				local a, b, c, d = grid[j][i], grid[j][i2], grid[j + 1][i], grid[j + 1][i2]
				if j ~= 0 then tri(a, b, c, uv[j][i], uv[j][i + 1], uv[j + 1][i]) end
				if j ~= segV - 1 then tri(b, d, c, uv[j][i + 1], uv[j + 1][i + 1], uv[j + 1][i]) end
			end
		end
		return true
	end)
	if not ok then
		warn("[VOID] buildSphere: " .. tostring(res))
		return nil
	end
	return em
end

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
				local r = baseR * (1 - flute) * (1 - math.max(0, n - 0.16) * 0.9)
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
		local cb, ct = em:AddVertex(Vector3.zero), em:AddVertex(Vector3.yAxis)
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
		warn("[VOID] buildColumn: " .. tostring(res))
		return nil
	end
	return em, res
end

local function rockPos(seed)
	return function(dir)
		local n = fbm3(dir.X * 1.6 + seed, dir.Y * 1.6, dir.Z * 1.6 - seed, 4)
		local ridge = math.clamp(1 - math.abs(fbm3(dir.X * 3.5, dir.Y * 3.5 + seed, dir.Z * 3.5, 3) * 2.2), 0, 1) ^ 3
		local p = dir * (1 + n * 0.6 + ridge * 0.12)
		if p.Y < -0.3 then p = Vector3.new(p.X, -0.3 + (p.Y + 0.3) * 0.15, p.Z) end
		return Vector3.new(p.X * 1.15, p.Y * 0.8, p.Z)
	end
end

-- facettierter Glas-Splitter (unregelmaessiges, duennes Prisma, flat-shaded)
local function buildShard(seed)
	local em = newMesh()
	if not em then return nil end
	local ok, res = pcall(function()
		local rng = Random.new(seed)
		local n = rng:NextInteger(3, 5)
		local pts = {}
		for i = 1, n do
			local a = (i / n) * math.pi * 2 + rng:NextNumber(-0.35, 0.35)
			local r = rng:NextNumber(0.55, 1)
			table.insert(pts, Vector3.new(math.cos(a) * r, 0, math.sin(a) * r * rng:NextNumber(0.4, 1)))
		end
		local th = rng:NextNumber(0.06, 0.12)
		local top, bot = {}, {}
		local tp, bp = {}, {}
		for i, p in ipairs(pts) do
			tp[i] = p + Vector3.new(0, th, 0)
			bp[i] = p - Vector3.new(0, th, 0)
			top[i] = em:AddVertex(tp[i])
			bot[i] = em:AddVertex(bp[i])
		end
		local uv0 = em:AddUV(Vector2.new(0, 0))
		local center = Vector3.zero
		local function face(pa, pb, pc, ia, ib, ic)
			local nrmv = (pb - pa):Cross(pc - pa)
			if nrmv:Dot((pa + pb + pc) / 3 - center) < 0 then
				ib, ic = ic, ib
				nrmv = -nrmv
			end
			if nrmv.Magnitude < 1e-6 then return end
			local f = em:AddTriangle(ia, ib, ic)
			local nid = em:AddNormal(nrmv.Unit)
			em:SetFaceNormals(f, { nid, nid, nid })
			em:SetFaceUVs(f, { uv0, uv0, uv0 })
		end
		for i = 2, n - 1 do
			face(tp[1], tp[i], tp[i + 1], top[1], top[i], top[i + 1])
			face(bp[1], bp[i], bp[i + 1], bot[1], bot[i], bot[i + 1])
		end
		for i = 1, n do
			local j = i % n + 1
			face(tp[i], tp[j], bp[i], top[i], top[j], bot[i])
			face(tp[j], bp[j], bp[i], top[j], bot[j], bot[i])
		end
		return true
	end)
	if not ok then
		warn("[VOID] buildShard: " .. tostring(res))
		return nil
	end
	return em
end

local COLUMN_MESHES, ROCK_MESHES, SHARD_MESHES = {}, {}, {}
if meshesOk then
	status("Meshes: Saeulen / Felsen / Splitter ...")
	for k = 1, 3 do
		local em, maxR = buildColumn(k * 3.7)
		if em then table.insert(COLUMN_MESHES, { em = em, maxR = maxR }) end
		task.wait()
	end
	for k = 1, 4 do
		local em = buildSphere(28, 18, rockPos(k * 5.3), false)
		if em then table.insert(ROCK_MESHES, em) end
		task.wait()
	end
	for k = 1, 6 do
		local em = buildShard(k * 17)
		if em then table.insert(SHARD_MESHES, em) end
	end
end

--// TIME SYSTEM ------------------------------------------------------------------------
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

local function scaledWait(seconds, cancel)
	local acc = 0
	while acc < seconds do
		acc += RunService.Heartbeat:Wait() * timeScale
		if cancel and cancel() then return end
	end
end

RunService.RenderStepped:Connect(function(rawDt)
	local dt = math.min(rawDt, 1 / 20) * timeScale
	local list = {}
	for fn in pairs(updaters) do table.insert(list, fn) end
	for _, fn in ipairs(list) do
		local ok, keep = pcall(fn, dt)
		if not ok then
			warn("[VOID] updater: " .. tostring(keep))
			updaters[fn] = nil
		elseif keep == false then
			updaters[fn] = nil
		end
	end
end)

--// POOL ------------------------------------------------------------------------------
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

--// FOLDERS ---------------------------------------------------------------------------
for _, n in ipairs({ "VOID_Arena", "VOID_FX", "VFX_TestScene" }) do
	local f = workspace:FindFirstChild(n)
	if f then f:Destroy() end
end
local arena = create("Folder", { Name = "VOID_Arena", Parent = workspace })
local fxRoot = create("Folder", { Name = "VOID_FX", Parent = workspace })

local allEmitters = {}
local function emitter(parent, img, fallback, props)
	local e = create("ParticleEmitter", props)
	setTex(e, img, fallback)
	e.Parent = parent
	table.insert(allEmitters, e)
	return e
end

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

local function surfaceImage(part, img, color, brightness, lightInfluence, zOffset, ppu)
	local sg = create("SurfaceGui", {
		Face = Enum.NormalId.Top, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = ppu or 6,
		LightInfluence = lightInfluence, Brightness = brightness, ZOffset = zOffset or 0, Adornee = part, Parent = part,
	})
	local il = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ImageColor3 = color, ScaleType = Enum.ScaleType.Stretch, Parent = sg })
	if not setImage(il, img) then
		il.BackgroundTransparency = 0.6
		il.BackgroundColor3 = color
	end
	return il, sg
end

local function addStoneTexture(part, face, tint, studs, transp)
	if not IMG.stone then return end
	local t = Instance.new("Texture")
	t.Face = face
	t.StudsPerTileU, t.StudsPerTileV = studs, studs
	t.OffsetStudsU, t.OffsetStudsV = math.random() * studs, math.random() * studs
	t.Color3 = tint
	t.Transparency = transp
	setTex(t, IMG.stone)
	t.Parent = part
end

--// ARENA -----------------------------------------------------------------------------
local function buildArena()
	status("Szene: Arena ...")
	local rng = Random.new(42)
	local TILE, N = 16, 16
	create("Part", {
		Name = "Underlay", Size = Vector3.new(TILE * N + 8, 2, TILE * N + 8), CFrame = CFrame.new(O - Vector3.new(0, 1.15, 0)),
		Material = Enum.Material.Basalt, Color = Color3.fromRGB(8, 7, 12), Anchored = true, Parent = arena,
	})
	local mats = { Enum.Material.Slate, Enum.Material.Basalt, Enum.Material.Concrete, Enum.Material.Pavement }
	for ix = 0, N - 1 do
		for iz = 0, N - 1 do
			local shade = rng:NextNumber()
			local tile = create("Part", {
				Name = "Tile", Size = Vector3.new(TILE - 0.18, 2, TILE - 0.18),
				CFrame = CFrame.new(O + Vector3.new((ix - N / 2 + 0.5) * TILE, rng:NextNumber(-0.03, 0.03) - 1, (iz - N / 2 + 0.5) * TILE)),
				Material = mats[rng:NextInteger(1, #mats)], Color = Color3.fromRGB(26, 24, 32):Lerp(Color3.fromRGB(44, 41, 52), shade),
				Reflectance = rng:NextNumber(0, 0.07), Anchored = true, Parent = arena,
			})
			addStoneTexture(tile, Enum.NormalId.Top, Color3.fromRGB(70, 66, 84):Lerp(Color3.fromRGB(100, 95, 115), shade), rng:NextNumber(9, 14), 0.35)
		end
		if ix % 4 == 0 then task.wait() end
	end

	for zi, z in ipairs({ 18, -10, -40, -70 }) do
		for xi, x in ipairs({ -26, -12, 12, 26 }) do
			local pos = O + Vector3.new(x + rng:NextNumber(-2, 2), 0, z + rng:NextNumber(-3, 3))
			local h = rng:NextNumber(10, 16)
			local stone = Color3.fromRGB(78, 74, 90):Lerp(Color3.fromRGB(56, 54, 66), rng:NextNumber())
			local base = create("Part", { Size = Vector3.new(4.4, 1, 4.4), CFrame = CFrame.new(pos + Vector3.new(0, 0.5, 0)), Material = Enum.Material.Basalt, Color = stone:Lerp(Color3.new(), 0.3), Anchored = true, Parent = arena })
			addStoneTexture(base, Enum.NormalId.Front, Color3.fromRGB(90, 86, 104), 4, 0.3)
			local col = COLUMN_MESHES[((zi + xi) % math.max(1, #COLUMN_MESHES)) + 1]
			local shaft = col and meshPart(col.em, {
				Size = Vector3.new(2.9, h + 1.6, 2.9), CFrame = CFrame.new(pos + Vector3.new(0, 1 + (h + 1.6) / 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				Material = Enum.Material.Marble, Color = stone, Anchored = true, Parent = arena,
			})
			if shaft then
				setTex(shaft, IMG.stone)
			else
				create("Part", {
					Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 2.6, 2.6),
					CFrame = CFrame.new(pos + Vector3.new(0, 1.6 + h / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
					Material = Enum.Material.Marble, Color = stone, Anchored = true, Parent = arena,
				})
			end
			create("Part", { Size = Vector3.new(3.9, 0.7, 3.9), CFrame = CFrame.new(pos + Vector3.new(0, 2.95 + h, 0)), Material = Enum.Material.Basalt, Color = stone:Lerp(Color3.new(), 0.3), Anchored = true, Parent = arena })
		end
		task.wait()
	end

	for i = 1, 18 do
		local x, z = rng:NextNumber(-60, 60), rng:NextNumber(-100, 60)
		if math.abs(x) > 6 then
			local s = rng:NextNumber(1.2, 3.4)
			local mp = #ROCK_MESHES > 0 and meshPart(ROCK_MESHES[rng:NextInteger(1, #ROCK_MESHES)], {
				Size = Vector3.new(rng:NextNumber(1.6, 2.4), rng:NextNumber(1, 1.6), rng:NextNumber(1.6, 2.4)) * s,
				CFrame = CFrame.new(O + Vector3.new(x, 0.35 * s, z)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				Material = Enum.Material.Rock, Color = Color3.fromRGB(60, 56, 70), Anchored = true, Parent = arena,
			})
			if mp then
				setTex(mp, IMG.stone)
			else
				create("WedgePart", { Size = Vector3.new(s, s * 0.8, s), CFrame = CFrame.new(O + Vector3.new(x, s * 0.4, z)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), Material = Enum.Material.Rock, Color = Color3.fromRGB(55, 52, 64), Anchored = true, Parent = arena })
			end
		end
	end

	local fogVol = create("Part", noPhys({ Size = Vector3.new(160, 1, 170), CFrame = CFrame.new(O + Vector3.new(0, 1.2, -15)), Transparency = 1, CastShadow = false, Parent = arena }))
	emitter(fogVol, IMG.wisp, FALLBACK.smoke, {
		Rate = 12, Lifetime = NumberRange.new(10, 14), Speed = NumberRange.new(0.2, 0.7), SpreadAngle = Vector2.new(180, 10),
		Size = ns({ { 0, 10, 3 }, { 1, 18, 4 } }), Transparency = ns({ { 0, 1 }, { 0.25, 0.86, 0.04 }, { 0.75, 0.88, 0.04 }, { 1, 1 } }),
		Color = cs({ { 0, Color3.fromRGB(60, 62, 95) }, { 1, Color3.fromRGB(30, 30, 50) } }), LightEmission = 0, LightInfluence = 1,
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-6, 6),
	})
	local dustVol = create("Part", noPhys({ Size = Vector3.new(120, 18, 140), CFrame = CFrame.new(O + Vector3.new(0, 9, -15)), Transparency = 1, CastShadow = false, Parent = arena }))
	emitter(dustVol, IMG.glow, FALLBACK.spark, {
		Rate = 50, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(0.1, 0.5), SpreadAngle = Vector2.new(180, 180),
		Size = ns({ { 0, 0.06, 0.03 }, { 1, 0.09, 0.04 } }), Transparency = ns({ { 0, 1 }, { 0.2, 0.4 }, { 0.8, 0.5 }, { 1, 1 } }),
		Color = cs({ { 0, Color3.fromRGB(200, 215, 255) }, { 1, Color3.fromRGB(140, 150, 200) } }), LightEmission = 0.4, LightInfluence = 1,
	})
end
buildArena()

--// LIGHTING + POST ------------------------------------------------------------------
for _, c in ipairs(Lighting:GetChildren()) do
	if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then c:Destroy() end
end
pcall(function() Lighting.Technology = Enum.Technology.Future end)
Lighting.ClockTime = 0
Lighting.Brightness = 1.2
Lighting.EnvironmentDiffuseScale = 0.35
Lighting.EnvironmentSpecularScale = 1
Lighting.GlobalShadows = true
safeSet(Lighting, "ShadowSoftness", 0.3)

local post = {}
post.atmo  = create("Atmosphere", { Density = 0.38, Offset = 0.1, Color = Color3.fromRGB(36, 38, 60), Decay = Color3.fromRGB(10, 12, 26), Glare = 0, Haze = 1.6, Parent = Lighting })
post.sky   = create("Sky", { StarCount = 4000, CelestialBodiesShown = false, Parent = Lighting })
post.bloom = create("BloomEffect", { Name = "VOID_Bloom", Intensity = 1.1, Size = 40, Threshold = 0.9, Parent = Lighting })
post.grade = create("ColorCorrectionEffect", { Name = "VOID_Grade", Contrast = 0.14, Saturation = -0.05, TintColor = Color3.fromRGB(236, 238, 255), Parent = Lighting })
post.flash = create("ColorCorrectionEffect", { Name = "VOID_Flash", Parent = Lighting })
post.dof   = create("DepthOfFieldEffect", { Name = "VOID_DoF", FarIntensity = 0.22, NearIntensity = 0.12, FocusDistance = 16, InFocusRadius = 20, Parent = Lighting })
post.blur  = create("BlurEffect", { Name = "VOID_Blur", Size = 0, Parent = Lighting })

local MOODS = {
	idle   = { exposure = -0.15, contrast = 0.14, sat = -0.05, tint = Color3.fromRGB(236, 238, 255), density = 0.38, haze = 1.6, bloom = 1.1, threshold = 0.9,
		ambient = Color3.fromRGB(10, 9, 16), outdoor = Color3.fromRGB(24, 22, 36) },
	sign   = { exposure = -0.8, contrast = 0.32, sat = -0.45, tint = Color3.fromRGB(215, 222, 255), density = 0.55, haze = 2.2, bloom = 1.4, threshold = 0.85,
		ambient = Color3.fromRGB(4, 4, 8), outdoor = Color3.fromRGB(8, 8, 14) },
	domain = { exposure = 0.1, contrast = 0.26, sat = 0.15, tint = Color3.fromRGB(232, 238, 255), density = 0, haze = 0, bloom = 1.9, threshold = 0.78,
		ambient = Color3.fromRGB(70, 78, 110), outdoor = Color3.fromRGB(70, 78, 110) },
}
local currentMood = MOODS.idle
local function setMood(name, t)
	local m = MOODS[name]
	currentMood = m
	tween(Lighting, t, { ExposureCompensation = m.exposure, Ambient = m.ambient, OutdoorAmbient = m.outdoor })
	tween(post.grade, t, { Contrast = m.contrast, Saturation = m.sat, TintColor = m.tint })
	tween(post.atmo, t, { Density = m.density, Haze = m.haze })
	tween(post.bloom, t, { Intensity = m.bloom, Threshold = m.threshold })
end

--// SCREEN OVERLAY ---------------------------------------------------------------------
local gui = create("ScreenGui", { Name = "VOID_Overlay", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 50, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = playerGui })

local vignette = create("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 0.15, ZIndex = 2, Parent = gui })
do
	local vl = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = vignette })
	if not setImage(vl, IMG.vignette) then
		vl.BackgroundTransparency = 0
		vl.BackgroundColor3 = Color3.new()
		create("UIGradient", { Transparency = ns({ { 0, 0.2 }, { 0.3, 1 }, { 0.7, 1 }, { 1, 0.2 } }), Parent = vl })
	end
end

local function grainLayer(tile, transp)
	local l = create("ImageLabel", {
		ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(tile, tile), ImageTransparency = transp,
		BackgroundTransparency = 1, Size = UDim2.fromScale(1.2, 1.2), Position = UDim2.fromScale(-0.1, -0.1), ZIndex = 3, Parent = gui,
	})
	setImage(l, IMG.grain, FALLBACK.smoke)
	return l
end
local grainA, grainB = grainLayer(128, 0.955), grainLayer(96, 0.965)

local function caLayer(color)
	local l = create("ImageLabel", {
		Size = UDim2.fromScale(1.06, 1.06), Position = UDim2.fromScale(-0.03, -0.03), BackgroundTransparency = 1,
		ImageColor3 = color, ImageTransparency = 1, ZIndex = 4, Parent = gui,
	})
	setImage(l, IMG.edge)
	return l
end
local caRed, caCyan = caLayer(Color3.fromRGB(255, 40, 90)), caLayer(Color3.fromRGB(40, 210, 255))

local flashFrame = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(245, 248, 255), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6, Parent = gui })
local blackFrame = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6, Parent = gui })

local speedLines = {}
for i = 1, 40 do
	speedLines[i] = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(225, 240, 255), BorderSizePixel = 0, Visible = false, ZIndex = 5, Parent = gui })
	create("UIGradient", { Rotation = 90, Transparency = ns({ { 0, 1 }, { 0.4, 0 }, { 1, 1 } }), Parent = speedLines[i] })
end

-- Titelkarte
local title = create("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 1, ZIndex = 7, Parent = gui })
local titleScale = create("UIScale", { Scale = 1.15, Parent = title })
local function titleText(text, font, size, y, spacing, transp)
	local l = create("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, y), Size = UDim2.new(1, 0, 0, size + 10),
		BackgroundTransparency = 1, Font = font, TextSize = size, Text = text, TextColor3 = Color3.new(1, 1, 1),
		TextTransparency = transp or 0, ZIndex = 7, Parent = title,
	})
	create("UIGradient", { Color = cs({ { 0, CFG.Ice }, { 0.5, Color3.new(1, 1, 1) }, { 1, CFG.Violet } }), Parent = l })
	create("UIStroke", { Color = CFG.Cyan, Thickness = 1, Transparency = 0.6, Parent = l })
	return l
end
titleText(CFG.TitleKanji, Enum.Font.GothamBold, 26, 0.4, 0, 0.15)
titleText(CFG.TitleSmall, Enum.Font.GothamMedium, 18, 0.455, 0, 0.1)
titleText(CFG.TitleBig, Enum.Font.Garamond, 64, 0.53, 0, 0)
create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.6), Size = UDim2.new(0.32, 0, 0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = title })

create("TextLabel", {
	Text = "E  Domain     C  Cinematic-Kamera     R  Auto-Loop", Font = Enum.Font.GothamMedium, TextSize = 14,
	TextColor3 = Color3.fromRGB(200, 215, 255), TextTransparency = 0.25, BackgroundTransparency = 1,
	Size = UDim2.fromOffset(460, 24), Position = UDim2.new(0, 20, 1, -40), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 8, Parent = gui,
})
local castButton = create("TextButton", {
	Text = "DOMAIN", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Color3.new(1, 1, 1),
	BackgroundColor3 = Color3.fromRGB(20, 30, 70), BackgroundTransparency = 0.2,
	Size = UDim2.fromOffset(120, 46), Position = UDim2.new(1, -140, 1, -76), ZIndex = 8, Parent = gui,
})
create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = castButton })
create("UIStroke", { Color = CFG.Ice, Thickness = 1.5, Transparency = 0.3, Parent = castButton })

local function vignetteTo(v, t) tween(vignette, t, { GroupTransparency = v }) end

--// CAMERA ----------------------------------------------------------------------------
local trauma, fovBase, fovKick, fovTarget, speedIntensity = 0, 0, 0, 0, 0
local camT = 0
local cineFn = nil
local function addShake(a) trauma = math.min(1, trauma + a) end

RunService:BindToRenderStep("VOID_Camera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	camT += dt
	if cineFn then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = cineFn(dt)
	end
	fovKick *= math.exp(-dt * 5.5)
	fovBase += (fovTarget - fovBase) * (1 - math.exp(-dt * 4))
	camera.FieldOfView = CFG.BaseFOV + fovBase + fovKick

	trauma = math.max(0, trauma - dt * 1.4)
	local s = trauma * trauma
	if s > 0.0005 then
		local f = 24
		camera.CFrame = camera.CFrame
			* CFrame.new(math.noise(camT * f, 0.3, 1.7) * s, math.noise(camT * f, 5.1, 2.3) * s, 0)
			* CFrame.Angles(math.noise(camT * f, 13.3, 6.6) * math.rad(2.2) * s, 0, math.noise(camT * f, 9.7, 4.1) * math.rad(4.5) * s)
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then post.dof.FocusDistance = (camera.CFrame.Position - root.Position).Magnitude end

	grainA.Position = UDim2.new(-0.1, math.random(-60, 60), -0.1, math.random(-60, 60))
	grainB.Position = UDim2.new(-0.1, math.random(-48, 48), -0.1, math.random(-48, 48))

	local vs = camera.ViewportSize
	for _, fr in ipairs(speedLines) do
		if speedIntensity > 0.02 and math.random() < 0.5 then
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

local function releaseCamera()
	cineFn = nil
	camera.CameraType = Enum.CameraType.Custom
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then camera.CameraSubject = hum end
end

-- Kamera-Shot: weiche Bewegung zwischen zwei Positionen relativ zu einem Anker
local function shot(anchorFn, fromOff, toOff, lookOff, dur, ease)
	local t = 0
	return function(dt)
		t += dt
		local a = (ease or easeInOutCubic)(math.clamp(t / dur, 0, 1))
		local anchor = anchorFn()
		local pos = anchor * fromOff:Lerp(toOff, a)
		return CFrame.lookAt(pos, (anchor * CFrame.new(lookOff)).Position)
	end
end

--// HIT FEEDBACK --------------------------------------------------------------------
local function chroma(strength)
	caRed.ImageTransparency = 1 - 0.6 * strength
	caCyan.ImageTransparency = 1 - 0.6 * strength
	caRed.Position = UDim2.new(-0.03, -12 * strength, -0.03, 0)
	caCyan.Position = UDim2.new(-0.03, 12 * strength, -0.03, 0)
	tween(caRed, 0.4, { ImageTransparency = 1, Position = UDim2.fromScale(-0.03, -0.03) })
	tween(caCyan, 0.4, { ImageTransparency = 1, Position = UDim2.fromScale(-0.03, -0.03) })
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

local function impactFrame(dur, strength, invert)
	strength = strength or 1
	flashFrame.BackgroundTransparency = 1 - 0.9 * strength
	tween(flashFrame, 0.25, { BackgroundTransparency = 1 })
	post.flash.Brightness = 0.45 * strength
	post.flash.Contrast = (invert and -0.8 or 0.6) * strength
	post.flash.Saturation = -0.7 * strength
	tween(post.flash, 0.45, { Brightness = 0, Contrast = 0, Saturation = 0 })
	post.bloom.Intensity = currentMood.bloom + 2 * strength
	post.bloom.Size = 56
	tween(post.bloom, 0.5, { Intensity = currentMood.bloom, Size = 40 })
	chroma(strength)
	if dur and dur > 0 then hitstop(dur) end
end

--// GLOBAL FX EMITTER ----------------------------------------------------------------
local fxPart = create("Part", noPhys({ Name = "FXEmitter", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = CFrame.new(O), Parent = fxRoot }))
local fxAtt = create("Attachment", { Parent = fxPart })
local FX = {}
FX.streaks = emitter(fxAtt, IMG.streak, FALLBACK.spark, {
	Rate = 0, Lifetime = NumberRange.new(0.35, 0.8), Speed = NumberRange.new(25, 60), SpreadAngle = Vector2.new(180, 180),
	Drag = 3.2, Acceleration = Vector3.new(0, -30, 0), Orientation = Enum.ParticleOrientation.VelocityParallel,
	Size = ns({ { 0, 0.35, 0.1 }, { 1, 0 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.4, CFG.Ice }, { 1, CFG.Cyan } }),
	Transparency = ns({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5, ZOffset = 1,
})
FX.flare = emitter(fxAtt, IMG.star, FALLBACK.core, {
	Rate = 0, Lifetime = NumberRange.new(0.25, 0.35), Speed = NumberRange.new(0), Size = ns({ { 0, 6 }, { 1, 18 } }),
	Transparency = ns({ { 0, 0 }, { 1, 1 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Ice } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 6, ZOffset = 2, Rotation = NumberRange.new(0, 360),
})
FX.shockAir = emitter(fxAtt, IMG.ring, FALLBACK.shock, {
	Rate = 0, Lifetime = NumberRange.new(0.55), Speed = NumberRange.new(0), Size = ns({ { 0, 1 }, { 1, 40 } }),
	Transparency = ns({ { 0, 0 }, { 1, 1 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Cyan } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 4, Rotation = NumberRange.new(0, 360),
})
FX.shockGround = emitter(fxAtt, IMG.ring, FALLBACK.shock, {
	Rate = 0, Lifetime = NumberRange.new(0.8), Speed = NumberRange.new(0.01), EmissionDirection = Enum.NormalId.Top,
	Orientation = Enum.ParticleOrientation.VelocityPerpendicular, Size = ns({ { 0, 2 }, { 1, 60 } }),
	Transparency = ns({ { 0, 0 }, { 0.6, 0.55 }, { 1, 1 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Ice } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3, Rotation = NumberRange.new(0, 360),
})
FX.tendrils = emitter(fxAtt, IMG.erode or IMG.wisp, FALLBACK.smoke, erodeProps({
	Rate = 0, Lifetime = NumberRange.new(0.9, 1.6), Speed = NumberRange.new(3, 9), EmissionDirection = Enum.NormalId.Top,
	SpreadAngle = Vector2.new(35, 35), Acceleration = Vector3.new(0, 6, 0), Drag = 1.2,
	Size = ns({ { 0, 1.2, 0.4 }, { 1, 4.5, 1 } }), Transparency = ns({ { 0, 0.1 }, { 1, 0.3 } }),
	Color = cs({ { 0, Color3.fromRGB(6, 6, 14) }, { 1, Color3.fromRGB(0, 0, 0) } }), LightEmission = 0, LightInfluence = 0.2,
	Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-80, 80),
}))
FX.motesUp = emitter(fxAtt, IMG.dot, FALLBACK.spark, {
	Rate = 0, Lifetime = NumberRange.new(1, 2), Speed = NumberRange.new(2, 8), EmissionDirection = Enum.NormalId.Top,
	SpreadAngle = Vector2.new(50, 50), Acceleration = Vector3.new(0, 3, 0),
	Size = ns({ { 0, 0.18, 0.08 }, { 1, 0 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Cyan } }),
	Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
})

local function fxAt(pos, name, n)
	fxAtt.WorldPosition = pos
	FX[name]:Emit(n)
end

local glassPool = Pool.new(function()
	return create("Part", noPhys({
		Name = "Distortion", Shape = Enum.PartType.Ball, Material = Enum.Material.Glass, Color = Color3.fromRGB(210, 225, 255),
		Reflectance = 0.15, Transparency = 1, Size = Vector3.one, CastShadow = false, CFrame = PARK, Parent = fxRoot,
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

status("Pools: Glas-Splitter ...")
local shardPool = Pool.new(function()
	local p
	if #SHARD_MESHES > 0 then
		p = meshPart(SHARD_MESHES[math.random(1, #SHARD_MESHES)], noPhys({
			Name = "Shard", Size = Vector3.one, Material = Enum.Material.Glass, Color = Color3.fromRGB(10, 12, 24),
			Reflectance = 0.4, Transparency = 1, CastShadow = false, CFrame = PARK,
		}))
	end
	if not p then
		p = create("WedgePart", noPhys({ Name = "Shard", Size = Vector3.new(0.15, 1, 1), Material = Enum.Material.Glass, Color = Color3.fromRGB(10, 12, 24), Transparency = 1, CastShadow = false, CFrame = PARK }))
	end
	p.Parent = fxRoot
	return p
end, function(p)
	p.Transparency = 1
	p.CFrame = PARK
	p.Material = Enum.Material.Glass
end, 90)

--// THE DOMAIN ------------------------------------------------------------------------
status("Domain: Himmelskuppel / Nebel ...")
local D = {}
D.model = create("Model", { Name = "VoidDomain", Parent = fxRoot })
D.center = O
D.radius = 0
D.inner = 0   -- 0..1 Sichtbarkeit Innenwelt

-- 1) Sternenfeld-Kuppel (nach innen gerichtet)
local skyEm = buildSphere(48, 28, function(dir) return dir end, true)
D.sky = meshPart(skyEm, noPhys({ Name = "Sky", Size = Vector3.one, Material = Enum.Material.SmoothPlastic, Color = Color3.new(1, 1, 1), CastShadow = false, CFrame = PARK }))
if D.sky then
	setTex(D.sky, IMG.starfield)
	D.sky.Parent = D.model
else
	-- Fallback: Raum aus 6 dicken schwarzen Wandplatten
	D.fallbackWalls = {}
	for i = 1, 6 do
		D.fallbackWalls[i] = create("Part", noPhys({ Size = Vector3.one, Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(2, 3, 10), CastShadow = false, CFrame = PARK, Parent = D.model }))
	end
end

-- 2) Nebel-Huelle (ForceField, nach innen, rotiert -> Parallaxe)
local nebEm = buildSphere(40, 24, function(dir) return dir end, true)
D.nebula = meshPart(nebEm, noPhys({ Name = "Nebula", Size = Vector3.one, Material = Enum.Material.ForceField, Color = Color3.fromRGB(110, 120, 255), Transparency = 1, CastShadow = false, CFrame = PARK }))
if D.nebula then
	setTex(D.nebula, IMG.nebula)
	D.nebula.Parent = D.model
end
local neb2Em = buildSphere(40, 24, function(dir) return dir end, true)
D.nebula2 = meshPart(neb2Em, noPhys({ Name = "Nebula2", Size = Vector3.one, Material = Enum.Material.ForceField, Color = Color3.fromRGB(190, 110, 255), Transparency = 1, CastShadow = false, CFrame = PARK }))
if D.nebula2 then
	setTex(D.nebula2, IMG.nebula)
	D.nebula2.Parent = D.model
end

-- 3) Aussenansicht: schwarze Kugel + ForceField-Schimmer + weisser Fresnel-Rand
D.outerModel = create("Model", { Name = "VoidOuter", Parent = fxRoot })
D.outer = create("Part", noPhys({ Name = "Outer", Shape = Enum.PartType.Ball, Size = Vector3.one, Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(1, 1, 4), CastShadow = true, CFrame = PARK, Parent = D.outerModel }))
D.outerFF = create("Part", noPhys({ Name = "OuterFF", Shape = Enum.PartType.Ball, Size = Vector3.one, Material = Enum.Material.ForceField, Color = Color3.fromRGB(170, 200, 255), Transparency = 0.2, CastShadow = false, CFrame = PARK, Parent = D.outerModel }))
D.outerRim = create("Highlight", {
	Adornee = D.outerModel, FillColor = CFG.DeepBlue, FillTransparency = 0.9, OutlineColor = Color3.new(1, 1, 1),
	OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.Occluded, Enabled = false, Parent = D.outerModel,
})
D.outerLight = create("PointLight", { Color = CFG.Ice, Brightness = 0, Range = 60, Shadows = false, Parent = D.outer })

-- 4) Spiegelboden + Horizont-Ring
D.floor = create("Part", noPhys({ Name = "VoidFloor", Size = Vector3.new(4, 0.2, 4), Material = Enum.Material.Glass, Color = Color3.fromRGB(4, 6, 14), Reflectance = 0.45, Transparency = 0.05, CastShadow = false, CFrame = PARK, Parent = D.model }))
D.floor.CanCollide = true
D.floorImg = surfaceImage(D.floor, IMG.voidFloor, Color3.fromRGB(190, 215, 255), 1.4, 0, 0, 2)
D.horizonImg = surfaceImage(D.floor, IMG.horizon, Color3.new(1, 1, 1), 4, 0, 1, 2)
D.inkPart = create("Part", noPhys({ Name = "Ink", Size = Vector3.new(1, 0.1, 1), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fxRoot }))
D.inkImg = surfaceImage(D.inkPart, IMG.ink, Color3.new(1, 1, 1), 1, 0.3, 0, 6)

-- 5) Galaxie am Himmel
D.galaxy = create("Part", noPhys({ Name = "Galaxy", Size = Vector3.new(70, 0.1, 70), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = D.model }))
D.galaxyImg = surfaceImage(D.galaxy, IMG.galaxy, Color3.new(1, 1, 1), 3, 0, 0, 3)
D.galaxy2 = create("Part", noPhys({ Name = "Galaxy2", Size = Vector3.new(36, 0.1, 36), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = D.model }))
D.galaxy2Img = surfaceImage(D.galaxy2, IMG.galaxy, Color3.fromRGB(200, 170, 255), 2.2, 0, 0, 3)

-- 6) Partikel-Volumen
D.shell = create("Part", noPhys({ Name = "EmitShell", Shape = Enum.PartType.Ball, Size = Vector3.one, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fxRoot }))
D.stars = emitter(D.shell, IMG.dot, FALLBACK.spark, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume, ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward,
	Rate = 0, Lifetime = NumberRange.new(40), Speed = NumberRange.new(0, 0.3), Size = ns({ { 0, 0.35, 0.25 }, { 1, 0.35, 0.25 } }),
	Transparency = ns({ { 0, 1 }, { 0.02, 0.1, 0.1 }, { 0.98, 0.1, 0.1 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.5, CFG.Ice }, { 1, Color3.fromRGB(220, 200, 255) } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3,
})
D.bigStars = emitter(D.shell, IMG.star, FALLBACK.core, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	Rate = 0, Lifetime = NumberRange.new(40), Speed = NumberRange.new(0), Size = ns({ { 0, 2.2, 1.2 }, { 1, 2.2, 1.2 } }),
	Transparency = ns({ { 0, 1 }, { 0.02, 0.15, 0.1 }, { 0.98, 0.15, 0.1 }, { 1, 1 } }), Rotation = NumberRange.new(0, 360),
	Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Ice } }), LightEmission = 1, LightInfluence = 0, Brightness = 4,
})
D.clouds = emitter(D.shell, IMG.wisp, FALLBACK.smoke, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
	Rate = 0, Lifetime = NumberRange.new(40), Speed = NumberRange.new(0, 0.5), Size = ns({ { 0, 45, 18 }, { 1, 55, 20 } }),
	Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-2, 2),
	Transparency = ns({ { 0, 1 }, { 0.03, 0.72, 0.1 }, { 0.97, 0.72, 0.1 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(70, 110, 255) }, { 0.5, Color3.fromRGB(150, 90, 255) }, { 1, Color3.fromRGB(60, 200, 255) } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 1.4, ZOffset = -5,
})
D.streams = emitter(D.shell, IMG.streak, FALLBACK.spark, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface, ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward,
	Rate = 0, Lifetime = NumberRange.new(0.6, 1.1), Speed = NumberRange.new(90, 160), Orientation = Enum.ParticleOrientation.VelocityParallel,
	Size = ns({ { 0, 0.4, 0.2 }, { 0.5, 1.6, 0.6 }, { 1, 0 } }), Squash = ns({ { 0, 2.5 }, { 1, 2.5 } }),
	Transparency = ns({ { 0, 1 }, { 0.2, 0.15 }, { 0.85, 0.3 }, { 1, 1 } }),
	Color = cs({ { 0, CFG.Cyan }, { 0.5, Color3.new(1, 1, 1) }, { 1, CFG.Violet } }), LightEmission = 1, LightInfluence = 0, Brightness = 4,
})

D.nearVol = create("Part", noPhys({ Name = "NearVolume", Shape = Enum.PartType.Ball, Size = Vector3.one * 40, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fxRoot }))
D.nearMotes = emitter(D.nearVol, IMG.dot, FALLBACK.spark, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	Rate = 0, Lifetime = NumberRange.new(3, 6), Speed = NumberRange.new(0.2, 1.2), SpreadAngle = Vector2.new(180, 180),
	Size = ns({ { 0, 0.12, 0.06 }, { 1, 0.06 } }), Transparency = ns({ { 0, 1 }, { 0.2, 0 }, { 0.8, 0.1 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.new(1, 1, 1) }, { 1, CFG.Ice } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
})
D.nearGlyphs = emitter(D.nearVol, IMG.ring, FALLBACK.shock, {
	Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
	Rate = 0, Lifetime = NumberRange.new(1.5, 2.5), Speed = NumberRange.new(0.5, 2), Rotation = NumberRange.new(0, 360),
	Size = ns({ { 0, 0.4 }, { 1, 2.4 } }), Transparency = ns({ { 0, 1 }, { 0.2, 0.4 }, { 1, 1 } }),
	Color = cs({ { 0, CFG.Ice }, { 1, CFG.Violet } }), LightEmission = 1, LightInfluence = 0, Brightness = 2,
})

-- 7) Lichtstrahlen vom Zentrum in die Unendlichkeit
D.centerAtt = create("Attachment", { Parent = D.shell })
D.rays = {}
for i = 1, 14 do
	local a1 = create("Attachment", { Parent = D.shell })
	local b = create("Beam", {
		Attachment0 = D.centerAtt, Attachment1 = a1, Enabled = false, Segments = 2, FaceCamera = true,
		Width0 = 0.5, Width1 = 10, TextureMode = Enum.TextureMode.Stretch, TextureSpeed = (i % 2 == 0) and 0.6 or -0.4,
		Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.4, CFG.Ice }, { 1, CFG.Violet } }),
		Transparency = ns({ { 0, 0.55 }, { 0.5, 0.82 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 2, Parent = D.shell,
	})
	setTex(b, IMG.ray)
	D.rays[i] = { att = a1, beam = b, dir = randUnit(), spin = (math.random() - 0.5) * 0.2 }
end

D.coreLight = create("PointLight", { Color = CFG.Ice, Brightness = 0, Range = 40, Shadows = true, Parent = D.shell })

local function domainSetRadius(r)
	D.radius = r
	local c = D.center
	local cf = CFrame.new(c)
	local inside = D.inner
	if D.sky then
		D.sky.Size = Vector3.one * math.max(0.2, r * 2)
		D.sky.CFrame = cf
	elseif D.fallbackWalls then
		local s, t = r * 2, 4
		local offs = { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }
		for i, w in ipairs(D.fallbackWalls) do
			local o = offs[i]
			w.Size = Vector3.new(math.abs(o.X) > 0 and t or s, math.abs(o.Y) > 0 and t or s, math.abs(o.Z) > 0 and t or s)
			w.CFrame = cf + o * (r + t / 2)
		end
	end
	D.outer.Size = Vector3.one * math.max(0.2, r * 1.99)
	D.outer.CFrame = cf
	D.outerFF.Size = Vector3.one * math.max(0.2, r * 2.02)
	D.outerFF.CFrame = cf * CFrame.Angles(camT * 0.3, camT * 0.5, 0)
	D.shell.Size = Vector3.one * math.max(0.2, r * 1.9)
	D.shell.CFrame = cf
	if inside > 0 then
		local fy = FLOOR_Y + 0.05
		D.floor.Size = Vector3.new(r * 2, 0.2, r * 2)
		D.floor.CFrame = CFrame.new(c.X, fy - 0.1, c.Z)
	end
end

local function domainUpdate(dt)
	local inside = D.inner
	local r = D.radius
	local c = D.center
	if r <= 0 then return end
	domainSetRadius(r)
	if D.nebula then
		D.nebula.Size = Vector3.one * r * 1.92
		D.nebula.CFrame = CFrame.new(c) * CFrame.Angles(camT * 0.02, camT * 0.035, 0)
		D.nebula.Transparency = 1 - 0.75 * inside
	end
	if D.nebula2 then
		D.nebula2.Size = Vector3.one * r * 1.8
		D.nebula2.CFrame = CFrame.new(c) * CFrame.Angles(-camT * 0.03, -camT * 0.02, camT * 0.01)
		D.nebula2.Transparency = 1 - 0.55 * inside
	end
	if inside > 0 then
		local gpos = c + Vector3.new(-0.35, 0.55, -0.75).Unit * r * 0.85
		D.galaxy.CFrame = CFrame.lookAt(gpos, c) * CFrame.Angles(-math.pi / 2, 0, 0) * CFrame.Angles(0, camT * 0.05, 0)
		D.galaxyImg.ImageTransparency = 1 - inside
		local gpos2 = c + Vector3.new(0.7, 0.35, 0.5).Unit * r * 0.88
		D.galaxy2.CFrame = CFrame.lookAt(gpos2, c) * CFrame.Angles(-math.pi / 2, 0, 0) * CFrame.Angles(0, -camT * 0.08, 0)
		D.galaxy2Img.ImageTransparency = 1 - 0.9 * inside
		D.floorImg.ImageTransparency = 1 - inside
		D.horizonImg.ImageTransparency = 1 - inside
		for _, ray in ipairs(D.rays) do
			ray.dir = (CFrame.Angles(0, ray.spin * dt, 0) * ray.dir)
			ray.att.WorldPosition = c + ray.dir * r * 0.95
			ray.beam.Enabled = inside > 0.3
		end
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		D.nearVol.CFrame = CFrame.new(root and root.Position or c)
		D.coreLight.Brightness = 1.5 * inside
	else
		D.galaxy.CFrame, D.galaxy2.CFrame = PARK, PARK
		for _, ray in ipairs(D.rays) do ray.beam.Enabled = false end
		D.coreLight.Brightness = 0
	end
end
addUpdater(function(dt)
	domainUpdate(dt)
	return true
end)

local function domainSetInside(on)
	D.inner = on and 1 or 0
	if on then
		D.stars:Emit(900)
		D.bigStars:Emit(60)
		D.clouds:Emit(26)
		D.streams.Rate = 140
		D.nearMotes.Rate = 60
		D.nearGlyphs.Rate = 4
	else
		D.stars:Clear()
		D.bigStars:Clear()
		D.clouds:Clear()
		D.streams.Rate = 0
		D.streams:Clear()
		D.nearMotes.Rate = 0
		D.nearGlyphs.Rate = 0
		D.floor.CFrame = PARK
	end
end

local function domainHide()
	domainSetInside(false)
	D.radius = 0
	if D.sky then D.sky.CFrame = PARK end
	if D.fallbackWalls then for _, w in ipairs(D.fallbackWalls) do w.CFrame = PARK end end
	if D.nebula then D.nebula.CFrame = PARK end
	if D.nebula2 then D.nebula2.CFrame = PARK end
	D.outer.CFrame, D.outerFF.CFrame, D.shell.CFrame, D.nearVol.CFrame = PARK, PARK, PARK, PARK
	D.outerRim.Enabled = false
	D.outerLight.Brightness = 0
end
domainHide()

--// RIM LIGHT + CHARACTER -------------------------------------------------------------
local rimPart = create("Part", noPhys({ Name = "RimLight", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fxRoot }))
local rimLight = create("SpotLight", { Face = Enum.NormalId.Front, Angle = 80, Range = 18, Brightness = 2, Color = Color3.fromRGB(150, 170, 255), Shadows = false, Parent = rimPart })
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

local origC0 = setmetatable({}, { __mode = "k" })
local function getRig(char)
	local rig = { hum = char:FindFirstChildOfClass("Humanoid"), root = char:FindFirstChild("HumanoidRootPart") }
	if rig.hum and rig.hum.RigType == Enum.HumanoidRigType.R15 then
		rig.r15 = true
		local function joint(partName, jointName)
			local p = char:FindFirstChild(partName)
			local j = p and p:FindFirstChild(jointName)
			if j and not origC0[j] then origC0[j] = j.C0 end
			return j
		end
		rig.joints = {
			r = joint("RightUpperArm", "RightShoulder"), rE = joint("RightLowerArm", "RightElbow"),
			l = joint("LeftUpperArm", "LeftShoulder"), lE = joint("LeftLowerArm", "LeftElbow"),
			w = joint("UpperTorso", "Waist"), n = joint("Head", "Neck"),
		}
		rig.rHand = char:FindFirstChild("RightHand")
	else
		rig.rHand = char:FindFirstChild("Right Arm")
	end
	return rig
end

local POSES = {
	sign = {
		r = CFrame.Angles(math.rad(58), 0, math.rad(-22)), rE = CFrame.Angles(math.rad(108), 0, 0),
		l = CFrame.Angles(math.rad(8), 0, math.rad(-10)), lE = CFrame.Angles(math.rad(12), 0, 0),
		w = CFrame.Angles(0, math.rad(-12), 0), n = CFrame.Angles(math.rad(-6), 0, 0),
	},
	open = {
		r = CFrame.Angles(math.rad(40), 0, math.rad(28)), rE = CFrame.Angles(math.rad(25), 0, 0),
		l = CFrame.Angles(math.rad(40), 0, math.rad(-28)), lE = CFrame.Angles(math.rad(25), 0, 0),
		w = CFrame.Angles(math.rad(6), 0, 0), n = CFrame.Angles(math.rad(10), 0, 0),
	},
	rest = {},
}

local function setPose(rig, name, dur)
	if not rig.r15 then return end
	local pose = POSES[name]
	local list = {}
	for key, j in pairs(rig.joints) do
		if j and origC0[j] then
			table.insert(list, { j = j, from = j.C0, to = origC0[j] * (pose[key] or CFrame.identity) })
		end
	end
	animate(dur, function(a)
		local e = easeOutCubic(a)
		for _, it in ipairs(list) do
			if it.j.Parent then it.j.C0 = it.from:Lerp(it.to, e) end
		end
	end)
end

--// SHATTER ---------------------------------------------------------------------------
local function shatter(center, count, radius)
	for _ = 1, count do
		local s = shardPool:get()
		local dir = randUnit()
		local start = center + dir * radius * (0.7 + math.random() * 0.4)
		local sz = 1.5 + math.random() * 4
		s.Size = Vector3.new(sz, sz * 0.15, sz * (0.6 + math.random() * 0.6))
		local glow = math.random() < 0.3
		s.Material = glow and Enum.Material.Neon or Enum.Material.Glass
		s.Color = glow and CFG.Ice or Color3.fromRGB(10, 12, 26)
		s.Transparency = glow and 0.2 or 0.05
		local vel = dir * (20 + math.random() * 40) + Vector3.new(0, math.random() * 10, 0)
		local rot = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 8
		local pos = start
		local ori = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		local life = 1.2 + math.random() * 0.8
		animate(life, function(a, dt)
			vel += Vector3.new(0, -40, 0) * dt
			vel *= math.exp(-dt * 0.8)
			pos += vel * dt
			ori = ori * CFrame.Angles(rot.X * dt, rot.Y * dt, rot.Z * dt)
			s.CFrame = CFrame.new(pos) * ori
			s.Size = Vector3.new(sz, sz * 0.15, sz) * math.max(0.05, 1 - a ^ 2)
			s.Transparency = lerp(glow and 0.2 or 0.05, 1, a ^ 2)
		end, function() shardPool:release(s) end)
	end
end

--// THE CAST --------------------------------------------------------------------------
local active, collapseRequested, cineEnabled = false, false, CFG.CinematicCamera
local arenaHidden = false

local function setArenaHidden(h)
	if h == arenaHidden then return end
	arenaHidden = h
	arena.Parent = h and nil or workspace
end

local function cast()
	if active then
		collapseRequested = true
		return
	end
	local char = player.Character
	if not char then return end
	local rig = getRig(char)
	if not (rig.hum and rig.root) or rig.hum.Health <= 0 then return end
	active, collapseRequested = true, false

	local hum, root = rig.hum, rig.root
	local saved = { ws = hum.WalkSpeed, jp = hum.JumpPower, jh = hum.JumpHeight, ar = hum.AutoRotate }
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = 0, 0, 0, false

	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
	local rootPos = Vector3.new(root.Position.X, FLOOR_Y + 3, root.Position.Z)
	root.CFrame = CFrame.lookAt(rootPos, rootPos + flat)
	root.AssemblyLinearVelocity = Vector3.zero
	root.Anchored = true
	local baseCF = root.CFrame
	local anchor = function() return baseCF end

	------------------------------------------------------------ 1. HANDZEICHEN
	setMood("sign", 0.8)
	vignetteTo(0, 0.6)
	fovTarget = -10
	setPose(rig, "sign", 0.45)
	if cineEnabled then
		cineFn = shot(anchor, Vector3.new(1.8, 1.9, -6.5), Vector3.new(1.1, 1.7, -4.2), Vector3.new(0.3, 1.5, 0), 1.6)
	end
	if highlight then tween(highlight, 0.8, { OutlineColor = Color3.new(1, 1, 1), OutlineTransparency = 0.35 }) end
	tween(rimLight, 0.8, { Brightness = 4, Color = CFG.Ice })

	D.inkPart.CFrame = CFrame.new(rootPos.X, FLOOR_Y + 0.08, rootPos.Z)
	D.inkImg.ImageTransparency = 0
	local tAcc = 0
	animate(1.6, function(a, dt)
		local s = lerp(0.5, 46, easeOutCubic(a))
		D.inkPart.Size = Vector3.new(s, 0.1, s)
		trauma = math.max(trauma, 0.08 + 0.15 * a)
		tAcc += dt
		if tAcc > 0.06 then
			tAcc = 0
			local ang = math.random() * math.pi * 2
			local rr = s * 0.5 * math.random()
			fxAt(Vector3.new(rootPos.X + math.cos(ang) * rr, FLOOR_Y + 0.3, rootPos.Z + math.sin(ang) * rr), "tendrils", 2)
		end
		if rig.rHand and math.random() < 0.3 then fxAt(rig.rHand.Position, "motesUp", 1) end
	end)
	scaledWait(1.6)

	------------------------------------------------------------ 2. EXPANSION
	local C = rootPos + Vector3.new(0, -1, 0)
	D.center = C
	D.inner = 0
	D.outerRim.Enabled = true
	D.outerLight.Brightness = 3
	setPose(rig, "open", 0.4)
	impactFrame(0.08, 0.7, true)
	addShake(0.5)
	fovKick += 10
	fxAt(C + Vector3.new(0, 1, 0), "flare", 2)
	fxAt(C + Vector3.new(0, 1, 0), "shockAir", 2)
	fxAt(Vector3.new(C.X, FLOOR_Y + 0.2, C.Z), "shockGround", 1)
	speedIntensity = 0.8
	tween(post.blur, 0.3, { Size = 6 })
	if cineEnabled then
		cineFn = shot(anchor, Vector3.new(0, 1.2, -14), Vector3.new(0, 5, -34), Vector3.new(0, 1.5, 0), CFG.ExpandTime, easeOutCubic)
	end

	local switched = false
	local ringAcc = 0
	animate(CFG.ExpandTime, function(a, dt)
		local r = lerp(0.8, R_MAX, easeInExpo(math.min(1, a * 1.05)) * 0.92 + a * 0.08)
		D.radius = r
		trauma = math.max(trauma, 0.25 + 0.35 * a)
		ringAcc += dt
		if ringAcc > 0.22 then
			ringAcc = 0
			distortionSphere(C, r * 1.9, r * 2.3, 0.35)
		end
		if not switched and (camera.CFrame.Position - C).Magnitude < r * 0.98 then
			switched = true
			setArenaHidden(true)
			domainSetInside(true)
			D.outerRim.Enabled = false
		end
	end)
	scaledWait(CFG.ExpandTime)
	D.radius = R_MAX
	if not switched then
		setArenaHidden(true)
		domainSetInside(true)
		D.outerRim.Enabled = false
	end

	------------------------------------------------------------ 3. REVEAL
	setMood("domain", 0.6)
	impactFrame(0.14, 1)
	addShake(0.7)
	fovKick += 16
	speedIntensity = 0
	tween(post.blur, 0.6, { Size = 0 })
	tween(post.dof, 0.6, { FarIntensity = 0.12, InFocusRadius = 30 })
	vignetteTo(0.05, 0.6)
	if highlight then tween(highlight, 0.6, { OutlineTransparency = 0.15 }) end

	title.GroupTransparency = 1
	titleScale.Scale = 1.15
	tween(title, 0.5, { GroupTransparency = 0 })
	tween(titleScale, 2.6, { Scale = 1 }, Enum.EasingStyle.Sine)
	task.delay(2.4, function() tween(title, 0.8, { GroupTransparency = 1 }) end)

	local orbitT = 0
	if cineEnabled then
		cineFn = function(dt)
			orbitT += dt
			local ang = orbitT * 0.22 + math.pi
			local rad = lerp(22, 11, easeOutCubic(math.min(1, orbitT / 3)))
			local pos = rootPos + Vector3.new(math.sin(ang) * rad, 2.2 + math.sin(orbitT * 0.4) * 1.2, math.cos(ang) * rad)
			return CFrame.lookAt(pos, rootPos + Vector3.new(0, 1.4, 0))
		end
	else
		releaseCamera()
	end

	-- Levitation
	local floatT = 0
	local floating = true
	addUpdater(function(dt)
		if not floating or not root.Parent then return false end
		floatT += dt
		local lift = math.min(1, floatT / 1.2)
		baseCF = CFrame.new(rootPos + Vector3.new(0, 1.4 * easeOutCubic(lift) + math.sin(floatT * 1.6) * 0.15, 0)) * (root.CFrame - root.CFrame.Position)
		root.CFrame = baseCF
		return true
	end)

	------------------------------------------------------------ 4. HOLD (Informations-Pulse)
	local held = 0
	local pulseAcc = 0
	while held < CFG.DomainDuration and not collapseRequested and root.Parent do
		local dt = RunService.Heartbeat:Wait() * timeScale
		held += dt
		pulseAcc += dt
		fovTarget = -4 + math.sin(held * 1.3) * 3
		if pulseAcc > 1.35 then
			pulseAcc = 0
			impactFrame(0, 0.28)
			fovKick += 5
			addShake(0.15)
			fxAt(rootPos + Vector3.new(0, 1.4, 0), "shockAir", 1)
			fxAt(Vector3.new(rootPos.X, FLOOR_Y + 0.15, rootPos.Z), "shockGround", 1)
			speedIntensity = 0.6
			task.delay(0.25, function() if active then speedIntensity = 0 end end)
		end
	end

	------------------------------------------------------------ 5. KOLLAPS
	floating = false
	impactFrame(0.1, 1, true)
	addShake(0.8)
	fovKick += 14
	blackFrame.BackgroundTransparency = 0.2
	tween(blackFrame, 0.35, { BackgroundTransparency = 1 })
	shatter(rootPos + Vector3.new(0, 2, 0), 70, 16)
	fxAt(rootPos + Vector3.new(0, 1.4, 0), "streaks", 80)
	fxAt(rootPos + Vector3.new(0, 1.4, 0), "flare", 2)
	fxAt(rootPos + Vector3.new(0, 1.4, 0), "shockAir", 2)

	domainHide()
	setArenaHidden(false)
	tween(D.inkImg, 1.2, { ImageTransparency = 1 })
	task.delay(1.3, function() D.inkPart.CFrame = PARK end)

	setMood("idle", 1.2)
	vignetteTo(0.15, 1)
	fovTarget = 0
	speedIntensity = 0
	tween(post.dof, 0.8, { FarIntensity = 0.22, InFocusRadius = 20 })
	setPose(rig, "rest", 0.6)
	if highlight then tween(highlight, 0.8, { OutlineTransparency = 0.75, OutlineColor = Color3.fromRGB(150, 170, 255) }) end
	tween(rimLight, 0.8, { Brightness = 2, Color = Color3.fromRGB(150, 170, 255) })

	if root.Parent then
		root.CFrame = CFrame.lookAt(rootPos, rootPos + flat)
		root.Anchored = false
	end
	releaseCamera()

	scaledWait(0.8)
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = saved.ws, saved.jp, saved.jh, saved.ar
	active = false
end

--// CHARACTER SETUP --------------------------------------------------------------------
local function onCharacter(char)
	local root = char:WaitForChild("HumanoidRootPart", 10)
	if not root then return end
	task.wait(0.1)
	root.CFrame = CFrame.new(O + Vector3.new(0, 4, 35))
	if highlight then highlight:Destroy() end
	highlight = create("Highlight", {
		Adornee = char, FillTransparency = 1, OutlineColor = Color3.fromRGB(150, 170, 255),
		OutlineTransparency = 0.75, DepthMode = Enum.HighlightDepthMode.Occluded, Parent = char,
	})
	active = false
	domainHide()
	setArenaHidden(false)
	releaseCamera()
end

if player.Character then task.spawn(onCharacter, player.Character) end
player.CharacterAdded:Connect(onCharacter)

--// INPUT --------------------------------------------------------------------------------
local autoLoop = false
UserInputService.InputBegan:Connect(function(input, gpe)
	if gpe then return end
	if input.KeyCode == CFG.Key then
		task.spawn(cast)
	elseif input.KeyCode == CFG.CineKey then
		cineEnabled = not cineEnabled
	elseif input.KeyCode == CFG.LoopKey then
		autoLoop = not autoLoop
		if autoLoop then
			task.spawn(function()
				while autoLoop do
					if not active then cast() end
					task.wait(1.5)
				end
			end)
		end
	end
end)
castButton.Activated:Connect(function() task.spawn(cast) end)

setMood("idle", 0.1)

local texState = imagesOk and "prozedural" or "Fallback"
local meshState = (meshesOk and D.sky ~= nil) and "prozedural" or "Fallback"
print(("[VOID] bereit | Texturen: %s | Meshes: %s"):format(texState, meshState))
status(("Bereit  |  Texturen: %s  |  Meshes: %s"):format(texState, meshState))
task.wait(0.6)
tween(loadBg, 0.6, { BackgroundTransparency = 1 })
tween(loadText, 0.6, { TextTransparency = 1 })
task.delay(0.7, function() loadGui:Destroy() end)

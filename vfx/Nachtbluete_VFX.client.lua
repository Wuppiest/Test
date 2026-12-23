--!native
--!optimize 2
--[[
	=====================================================================
	 NACHTBLUETE  -  Blossom Singularity  -  VFX TEST SCENE (Roblox / Luau)
	=====================================================================
	 Setup:
	   1. Als LocalScript in  StarterPlayer > StarterPlayerScripts
	      (andere VFX-Testscripts vorher rausnehmen, jedes baut eine Arena)
	   2. Studio: Lighting.LightingStyle = Realistic, PrioritizeLightingQuality = an
	   3. Grafikqualitaet 8-10, dann Play

	 Steuerung:
	   E = Bluete schiessen     C = Cinematic-Kamera an/aus
	   R = Auto-Loop            P = Partikel-Texturen umschalten (eigene/Roblox)
	   Mobile: Button unten rechts

	 Ablauf:
	   1. Keimen      Lichtfaeden laufen in die Hand, Knospe, Bluete klappt auf
	   2. Schuss      Ausholen, Impact-Frame, Hitstop, Rueckstoss
	   3. Flug        weit hoch und nach vorn, Ribbon-Trails, Ueberschall-Ringe
	   4. Umschlag    Bluete waechst, verdunkelt sich, Blaetter loesen sich ab
	   5. Entwicklung Punkt > Photonenring > Scheibe innen/mitte/aussen >
	                  Lichtbogen > Jets, Boden und Felsen werden angesaugt
	   6. Kollaps     Implosion, Schockwelle, Bluetenregen

	 Alles wird zur Laufzeit erzeugt, es sind keine Asset-IDs noetig.
	 Im veroeffentlichten Spiel dafuer "Allow Mesh / Image APIs" aktivieren
	 (Experience Settings > Security), sonst greift der einfachere Fallback.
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
	ParticleKey     = Enum.KeyCode.P,
	CinematicCamera = true,
	BakedParticles  = true,   -- false = Roblox-Standardtexturen fuer Partikel/Beams

	FlightForward   = 104,    -- wie weit nach vorn (Studs)
	FlightHeight    = 60,     -- wie hoch (Studs)
	FlightTime      = 1.55,

	HoleRadius      = 15,     -- Endgroesse des Ereignishorizonts
	DiscScale       = 4.4,    -- Scheibenradius = HoleRadius * DiscScale
	GrowTime        = 6.4,    -- Dauer der Entwicklung
	HoldTime        = 3.2,    -- voll entwickelt
	FlashStrength   = 1,      -- 0 = keine Blitz-Frames

	Petal           = Color3.fromRGB(255, 150, 196),
	PetalHot        = Color3.fromRGB(255, 226, 236),
	Gold            = Color3.fromRGB(255, 200, 120),
	Coral           = Color3.fromRGB(255, 112, 84),
	Magenta         = Color3.fromRGB(226, 42, 124),
	Plum            = Color3.fromRGB(58, 12, 66),

	BaseFOV         = 70,
}

-- in jeder Roblox-Installation enthalten
local BUILTIN = {
	spark = "rbxasset://textures/particles/sparkles_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	core  = "rbxasset://textures/particles/explosion01_core_main.dds",
	shock = "rbxasset://textures/particles/explosion01_shockwave_main.dds",
	glow  = "rbxasset://textures/particles/forcefield_glow_main.dds",
	swirl = "rbxasset://textures/particles/forcefield_vortex_main.dds",
	none  = "",
}

local O       = CFG.ArenaOrigin
local FLOOR_Y = O.Y
local PARK    = CFrame.new(0, 12000, 0)
local UP      = Vector3.yAxis
local WHITE   = Color3.new(1, 1, 1)
local BLACK   = Color3.new(0, 0, 0)

--// UTIL --------------------------------------------------------------------
local warned = {}
local function warnOnce(key, msg)
	if warned[key] then return end
	warned[key] = true
	warn("[NACHTBLUETE] " .. key .. ": " .. tostring(msg))
end

local function safeSet(inst, k, v)
	local ok, err = pcall(function() inst[k] = v end)
	if not ok then warnOnce(inst.ClassName .. "." .. tostring(k), err) end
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
local function clamp01(x) return math.clamp(x, 0, 1) end
local function smooth(e0, e1, x)
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end
local function outCubic(t) return 1 - (1 - t) ^ 3 end
local function inCubic(t) return t * t * t end
local function inOut(t)
	if t < 0.5 then return 4 * t * t * t end
	return 1 - ((-2 * t + 2) ^ 3) / 2
end
local function outBack(t)
	local c = 1.70158
	return 1 + (c + 1) * (t - 1) ^ 3 + c * (t - 1) ^ 2
end

local function randUnit()
	local z = math.random() * 2 - 1
	local th = math.random() * math.pi * 2
	local r = math.sqrt(1 - z * z)
	return Vector3.new(r * math.cos(th), r * math.sin(th), z)
end

local function perp(axis)
	local ref = math.abs(axis.Y) < 0.95 and UP or Vector3.xAxis
	local u = axis:Cross(ref).Unit
	return u, axis:Cross(u).Unit
end

local function tween(inst, t, props, style, dir)
	local tw = TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

local function fbm(x, y, z, oct)
	local sum, amp, freq, norm = 0, 0.5, 1, 0
	for _ = 1, oct do
		sum += math.noise(x * freq, y * freq, z * freq) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.03
	end
	return sum / norm
end

-- in u nahtlos: Abtastung auf einem Kreis im 3D-Noise
local function fbmU(u, v, su, sv, seed, oct)
	local a = u * math.pi * 2
	return fbm(math.cos(a) * su + seed, v * sv, math.sin(a) * su - seed, oct)
end

local lastYield = os.clock()
local function breathe()
	if os.clock() - lastYield > 0.014 then
		task.wait()
		lastYield = os.clock()
	end
end

--// LOADING SCREEN -----------------------------------------------------------
local playerGui = player:WaitForChild("PlayerGui")
for _, n in ipairs({ "NB_Overlay", "NB_Loading", "VFX_Overlay", "VOID_Overlay" }) do
	local g = playerGui:FindFirstChild(n)
	if g then g:Destroy() end
end
local loadGui = create("ScreenGui", { Name = "NB_Loading", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 100, Parent = playerGui })
local loadBg = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(7, 4, 9), BorderSizePixel = 0, Parent = loadGui })
local loadText = create("TextLabel", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1,
	Font = Enum.Font.GothamMedium, TextSize = 17, TextColor3 = Color3.fromRGB(255, 200, 220), Text = "", Parent = loadBg,
})
local loadTrack = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.55), Size = UDim2.new(0, 260, 0, 2), BackgroundColor3 = Color3.fromRGB(60, 34, 52), BorderSizePixel = 0, Parent = loadBg })
local loadBar = create("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.fromRGB(255, 150, 196), BorderSizePixel = 0, Parent = loadTrack })
local function status(text, frac)
	loadText.Text = text
	loadBar.Size = UDim2.fromScale(frac, 1)
end

--// PROCEDURAL TEXTURES (EditableImage) ---------------------------------------
-- IMG[name] = { obj = Content (GUI, Mesh, SurfaceAppearance), baked = Content (Partikel, Beam, Trail) }
-- ParticleEmitter zeichnen ein EditableImage nicht direkt, deshalb die gebackene Kopie.
local IMG = {}
local imagesOk = true

-- nur fuer Partikel, Beams und Trails gebraucht: nach dem Backen wird das Original freigegeben
local FX_ONLY = { dot = true, streak = true, erode = true, wisp = true, ring = true, flow = true, electric = true, petalSprite = true }

local function q8(c) return math.clamp(math.floor(c * 255 + 0.5), 0, 255) end

local function finishImage(name, w, h, buf, wantBaked)
	local img = AssetService:CreateEditableImage({ Size = Vector2.new(w, h) })
	if not img then error("Speicherbudget fuer EditableImage erschoepft") end
	img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), buf)
	local entry = { image = img, obj = Content.fromObject(img) }
	if wantBaked then
		local ok, result, content = pcall(function()
			return AssetService:CreateDataModelContentAsync(Content.fromObject(img))
		end)
		if ok and result == Enum.CreateContentResult.Success then
			entry.baked = content
			if FX_ONLY[name] then
				entry.obj, entry.image = nil, nil
				img:Destroy()
			end
		else
			warnOnce("CreateDataModelContentAsync", ok and tostring(result) or result)
		end
	end
	IMG[name] = entry
end

-- fn(u, v, x, y) -> r, g, b, a [, mask]; mit maskName entsteht zusaetzlich eine Emissive-Maske
local function bake(name, w, h, wantBaked, fn, maskName)
	if not imagesOk then return end
	local ok, err = pcall(function()
		local buf = buffer.create(w * h * 4)
		local mbuf = maskName and buffer.create(w * h * 4)
		local i = 0
		for y = 0, h - 1 do
			local v = (y + 0.5) / h
			for x = 0, w - 1 do
				local r, g, b, a, m = fn((x + 0.5) / w, v, x, y)
				buffer.writeu8(buf, i, q8(r))
				buffer.writeu8(buf, i + 1, q8(g))
				buffer.writeu8(buf, i + 2, q8(b))
				buffer.writeu8(buf, i + 3, q8(a))
				if mbuf then
					local e = q8(m or 0)
					buffer.writeu8(mbuf, i, e)
					buffer.writeu8(mbuf, i + 1, e)
					buffer.writeu8(mbuf, i + 2, e)
					buffer.writeu8(mbuf, i + 3, 255)
				end
				i += 4
			end
			breathe()
		end
		finishImage(name, w, h, buf, wantBaked)
		if mbuf then finishImage(maskName, w, h, mbuf, false) end
	end)
	if not ok then
		if next(IMG) == nil then imagesOk = false end
		warnOnce("Textur " .. name, err)
	end
end

local function radial(u, v)
	local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
	return math.sqrt(dx * dx + dy * dy), dx, dy
end

local function cloud(u, v, seed)
	local qx = fbm(u * 3, v * 3, seed, 3)
	local qy = fbm(u * 3 + 5.2, v * 3 + 1.3, seed, 3)
	return fbm(u * 4 + qx * 1.7, v * 4 + qy * 1.7, seed + 7, 4) * 1.25 + 0.5
end

-- Temperaturverlauf der Akkretionsscheibe: 0 = aussen (Pflaume), 1 = innen (weissglut)
local HEAT = {
	{ 0.00, 0.20, 0.03, 0.26 }, { 0.30, 0.74, 0.07, 0.42 }, { 0.58, 1.00, 0.30, 0.26 },
	{ 0.80, 1.00, 0.66, 0.32 }, { 1.00, 1.00, 0.95, 0.86 },
}
local function heat(x)
	x = clamp01(x)
	for i = 2, #HEAT do
		local b = HEAT[i]
		if x <= b[1] then
			local a = HEAT[i - 1]
			local t = (x - a[1]) / (b[1] - a[1])
			return lerp(a[2], b[2], t), lerp(a[3], b[3], t), lerp(a[4], b[4], t)
		end
	end
	return 1, 0.95, 0.86
end

local DISC_IN = 0.30   -- innerer Scheibenrand relativ zum Aussenradius

-- Gasdichte der Scheibe; ang in Umlaeufen (0..1), r = 0 innen .. 1 aussen
local function discDensity(ang, r, seed)
	local a = ang * math.pi * 2 + math.log(r + 0.32) * 2.6
	local ca, sa = math.cos(a), math.sin(a)
	local warp = fbm(ca * 1.4 + seed, sa * 1.4, r * 3, 3)
	local fine = fbm(ca * 2.1 + seed, sa * 2.1 - seed, r * 26 + warp * 5, 4)
	local broad = fbm(ca * 1.3 - seed, sa * 1.3, r * 7 + warp * 3, 3)
	local d = 0.52 + fine * 1.15 + broad * 0.95
	local gaps = 1 - 0.55 * math.exp(-((r - 0.42 - warp * 0.06) / 0.035) ^ 2) - 0.4 * math.exp(-((r - 0.7 - warp * 0.08) / 0.03) ^ 2)
	return clamp01(d * gaps), warp
end

local function generateTextures()
	status("Texturen: Funken und Licht", 0.02)
	bake("glow", 128, 128, true, function(u, v)
		local a = clamp01(1 - radial(u, v))
		return 1, 1, 1, a * a * (0.55 + 0.45 * a)
	end)
	bake("dot", 64, 64, true, function(u, v)
		local d = radial(u, v)
		return 1, 1, 1, clamp01(math.exp(-(d / 0.2) ^ 2) + clamp01(1 - d) ^ 4 * 0.35)
	end)
	-- Laengsachse waagerecht: bewegungsparallele Partikel legen die Bildbreite in Flugrichtung
	bake("streak", 256, 64, true, function(u, v)
		local dx, dy = (v - 0.5) * 2, (u - 0.5) * 2
		local l = clamp01(1 - math.abs(dy)) ^ 1.3
		local core = math.exp(-dx * dx * 220) * l
		local c = 0.78 + 0.22 * core
		return c, c, c, clamp01(math.exp(-dx * dx * 28) * l * 0.7 + core)
	end)
	bake("star", 128, 128, true, function(u, v)
		local d, dx, dy = radial(u, v)
		local rays = math.exp(-math.abs(dx) * 34) * clamp01(1 - math.abs(dy)) ^ 2 + math.exp(-math.abs(dy) * 34) * clamp01(1 - math.abs(dx)) ^ 2
		return 1, 1, 1, clamp01(clamp01(1 - d) ^ 3 * 0.9 + rays * 0.85)
	end)
	bake("flare", 512, 32, true, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		local l = clamp01(1 - math.abs(dx))
		return 1, 1, 1, clamp01(math.exp(-(dy / (0.1 + 0.5 * l ^ 6)) ^ 2) * l ^ 1.6)
	end)

	status("Texturen: Rauch mit Erosion (16 Frames)", 0.06)
	bake("erode", 512, 512, true, function(_, _, x, y)
		local t = ((y // 128) * 4 + (x // 128)) / 15
		local lu, lv = (x % 128 + 0.5) / 128, (y % 128 + 0.5) / 128
		local s = 0.82 + 0.16 * t
		local cu, cv = (lu - 0.5) / s + 0.5, (lv - 0.5) / s + 0.5
		local m = clamp01(1 - radial(cu, cv)) ^ 1.05
		local n = cloud(cu * 0.9, cv * 0.9, 3.3 + t * 0.55)
		local dens = n * m * 1.4
		local thr = 0.05 + t * 0.56
		local rim = smooth(thr, thr + 0.1, dens) - smooth(thr + 0.12, thr + 0.34, dens)
		local c = clamp01(0.5 + 0.45 * n + math.max(rim, 0) * 0.4)
		return c, c, c, smooth(thr - 0.04, thr + 0.5, dens) * m ^ 0.45
	end)
	bake("wisp", 256, 256, true, function(u, v)
		local m = clamp01(1 - radial(u, v)) ^ 1.2
		local n = cloud(u, v, 1.7)
		local c = 0.68 + 0.32 * clamp01(n)
		return c, c, c, smooth(0.2, 0.85, n * m * 1.25 + m * 0.12)
	end)

	status("Texturen: Ringe, Baender, Blitze", 0.2)
	bake("ring", 256, 256, true, function(u, v)
		local d, dx, dy = radial(u, v)
		local ang = math.atan2(dy, dx)
		local br = fbm(math.cos(ang) * 2.5, math.sin(ang) * 2.5, d * 3, 4) * 1.6 + 0.5
		local ring = math.exp(-((d - 0.88) / 0.026) ^ 2)
		local inner = math.exp(-((d - 0.76) / 0.13) ^ 2) * 0.2
		return 1, 1, 1, clamp01(ring * (0.4 + 0.8 * br) + inner * br) * (1 - smooth(0.93, 1, d))
	end)
	-- Beams und Trails legen die Bildhoehe laengs an den Strahl
	bake("flow", 64, 256, true, function(across, along)
		local n = fbmU(along, across, 1.2, 5, 31, 4) * 1.7 + 0.5
		local c = 0.72 + 0.28 * n
		return c, c, c, clamp01((0.22 + 0.78 * smooth(0.12, 0.88, n)) * math.sin(math.pi * across) ^ 1.1)
	end)
	bake("electric", 64, 256, true, function(across, along)
		local d1 = math.abs(across - 0.5 - fbmU(along, 0, 1.6, 1, 11, 4) * 0.55)
		local d2 = math.abs(across - 0.5 - fbmU(along, 0, 3.4, 1, 23, 3) * 0.42)
		return 1, 1, 1, clamp01(math.exp(-(d1 / 0.028) ^ 2) + 0.35 * math.exp(-(d1 / 0.12) ^ 2) + 0.55 * math.exp(-(d2 / 0.018) ^ 2))
	end)

	status("Texturen: Bluetenblaetter", 0.26)
	-- u quer (0..1), v entlang des Blatts (0 = Ansatz, 1 = Spitze)
	bake("petal", 256, 256, false, function(u, v)
		local x = (u - 0.5) * 2
		local fan = x / (0.35 + 0.65 * v)
		local vein = 0
		for k = -4, 4 do
			local c = k * 0.24 * (0.35 + 0.65 * v) + math.noise(v * 3, k * 1.7, 4) * 0.05
			vein = math.max(vein, math.exp(-((x - c) / (0.012 + 0.02 * (1 - v))) ^ 2) * (1 - math.abs(k) * 0.12))
		end
		vein *= smooth(0, 0.12, v) * (1 - smooth(0.72, 0.98, v))
		local n = fbm(x * 2.4, v * 3.2, 7.7, 4)
		local micro = fbm(fan * 16, v * 5, 2.2, 3)
		local base = 1 - smooth(0, 0.42, v + n * 0.12)
		local tip = smooth(0.55, 1, v + n * 0.14)
		local r = 0.99 - 0.05 * base - 0.05 * vein
		local g = 0.80 - 0.50 * base - 0.20 * tip - 0.20 * vein + micro * 0.10
		local b = 0.88 - 0.26 * base - 0.10 * tip - 0.12 * vein + micro * 0.07
		local edge = smooth(0.72, 1, math.abs(x)) + smooth(0.86, 1, v)
		local mask = 0.09 + 0.34 * vein + 0.55 * clamp01(edge) ^ 1.4 + 0.22 * base + n * 0.1
		return clamp01(r), clamp01(g), clamp01(b), 1, clamp01(mask)
	end, "petalMask")
	bake("petalSprite", 128, 128, true, function(u, v)
		local x, y = (u - 0.5) * 2, 1 - v
		local w = 0.62 * (math.max(y, 0) ^ 0.6) * (math.max(1 - y, 0) ^ 0.3) * 1.5
		local notch = smooth(0.8, 0.98, y + 0.13 * math.exp(-(x / 0.13) ^ 2))
		local a = smooth(0, 0.06, w - math.abs(x)) * (1 - notch)
		local vein = math.exp(-(x / 0.03) ^ 2) * 0.12
		return 1, clamp01(0.66 + 0.24 * y - vein), clamp01(0.8 + 0.12 * y - vein), a
	end)

	status("Texturen: Akkretionsscheibe 512x512", 0.32)
	bake("disc", 512, 512, false, function(u, v)
		local d, dx, dy = radial(u, v)
		if d < DISC_IN * 0.9 or d > 1 then return 0.2, 0.03, 0.2, 0 end
		local r = clamp01((d - DISC_IN) / (1 - DISC_IN))
		local dens, warp = discDensity(math.atan2(dy, dx) / (math.pi * 2) + 0.5, r, 4.4)
		local inner = smooth(DISC_IN * 0.93, DISC_IN * 1.05, d)
		local outer = 1 - smooth(0.5, 0.97, r + warp * 0.22)
		local temp = (1 - r) ^ 1.25 * 0.86 + dens * 0.26 - 0.06
		local cr, cg, cb = heat(temp)
		local glow = 0.35 + 0.65 * dens
		return cr * glow, cg * glow, cb * glow, clamp01((0.18 + dens * 1.05) * inner * outer)
	end)

	status("Texturen: Scheibe polar (Mesh-Layer)", 0.46)
	-- u = Winkel, v = Radius (0 innen, 1 aussen)
	for k, seed in ipairs({ 9.1, 17.3 }) do
		bake("polar" .. k, 512, 128, false, function(u, v)
			local dens, warp = discDensity(u, v, seed)
			local cr, cg, cb = heat((1 - v) ^ 1.2 * 0.8 + dens * 0.34 - 0.05)
			local edge = smooth(0, 0.07, v) * (1 - smooth(0.62, 0.99, v + warp * 0.2))
			local a = smooth(0.3, 0.92, dens) * edge
			return cr, cg, cb, a, clamp01(0.25 + dens * 0.8)
		end, "polarMask" .. k)
	end

	status("Texturen: Lichtbogen und Photonenring", 0.6)
	-- gebogenes Licht um den Schatten; Horizont liegt bei d = 0.36
	bake("halo", 512, 512, false, function(u, v)
		local d, dx, dy = radial(u, v)
		if d < 0.3 or d > 1 then return 1, 0.6, 0.4, 0 end
		local ang = math.atan2(dy, dx)
		local top = 0.5 - 0.5 * math.sin(ang)                 -- 1 oben, 0 unten
		local thick = lerp(0.10, 0.26, top)
		local x = (d - 0.372) / thick
		local ca, sa = math.cos(ang), math.sin(ang)
		local streak = fbm(ca * 1.6, sa * 1.6, d * 34, 4) * 1.5 + 0.55
		local broad = fbm(ca * 1.8 + 4, sa * 1.8, d * 9, 3) * 0.9 + 0.6
		local band = smooth(-0.06, 0.05, x) * math.exp(-math.max(x, 0) * 2.1)
		local doppler = 0.62 + 0.38 * -ca                      -- links kommt auf uns zu
		local i = clamp01(band * (0.6 + 1.1 * streak * broad) * doppler * 1.5)
		local cr, cg, cb = heat(1.02 - math.max(x, 0) * 0.55 + (streak - 0.55) * 0.2)
		return cr, cg, cb, i
	end)
	bake("photon", 512, 512, false, function(u, v)
		local d, dx, dy = radial(u, v)
		local ang = math.atan2(dy, dx)
		local w = 0.62 + 0.38 * -math.cos(ang)
		local n = 0.85 + 0.3 * fbm(math.cos(ang) * 3, math.sin(ang) * 3, 1.5, 3)
		local line = math.exp(-((d - 0.9) / 0.010) ^ 2)
		local soft = math.exp(-((d - 0.905) / 0.036) ^ 2) * 0.38
		return 1, 0.92, 0.84, clamp01((line + soft) * w * n * 1.2) * (1 - smooth(0.97, 1, d))
	end)
	-- Sternenlicht, das tangential um das Loch gezogen wird
	bake("lens", 512, 512, false, function(u, v)
		local d, dx, dy = radial(u, v)
		local ang = math.atan2(dy, dx)
		local cell = math.floor(d * 74)
		local n = math.noise(math.cos(ang) * 2.6 + cell * 7.3, math.sin(ang) * 2.6 - cell * 3.1, cell * 1.7)
		local line = math.exp(-(((d * 74) % 1 - 0.5) / 0.2) ^ 2)
		local a = smooth(0.22, 0.75, n) ^ 1.6 * line * smooth(0.3, 0.42, d) * (1 - smooth(0.55, 0.98, d))
		return 0.92, 0.88, 1, a * 0.7
	end)

	status("Texturen: Boden-Siegel und Lichtsee", 0.72)
	bake("sigil", 512, 512, false, function(u, v)
		local d, dx, dy = radial(u, v)
		local th = math.atan2(dy, dx)
		local function line(x, w) return math.exp(-(x / w) ^ 2) + 0.28 * math.exp(-(x / (w * 5)) ^ 2) end
		local a = line(d - 0.94, 0.006) + line(d - 0.885, 0.004) + line(d - 0.24, 0.005)
		for _, q in ipairs({ { 4, 0.80, 0 }, { 4, 0.80, math.pi / 8 }, { 2.5, 0.52, 0.3 } }) do
			local lobe = q[2] * math.abs(math.cos(th * q[1] + q[3] * q[1])) ^ 0.62
			a += line(d - math.max(lobe, 0.05), 0.006) * smooth(0.1, 0.25, d) * 0.9
		end
		local tick = math.abs(math.sin(th * 36)) ^ 40 * smooth(0.89, 0.895, d) * (1 - smooth(0.925, 0.93, d))
		local wear = 0.62 + 0.75 * fbm(dx * 4, dy * 4, 2.8, 4)
		return 1, 0.8, 0.88, clamp01((a + tick * 0.8) * wear)
	end)
	bake("sheen", 128, 256, false, function(u, v)
		local x = (u - 0.5) * 2
		local n = fbm(x * 5, v * 26, 6.1, 4) * 1.5 + 0.55
		local w = 0.30 + 0.45 * v
		return 1, 1, 1, clamp01(math.exp(-(x / w) ^ 2) * n * smooth(0, 0.18, v) * (1 - smooth(0.55, 1, v)))
	end)

	status("Texturen: Stein mit Normal- und Roughness-Map", 0.8)
	local N = 256
	local height = table.create(N * N, 0)
	local crack = table.create(N * N, 0)
	-- kachelbar durch Ueberblenden mit den um 1 verschobenen Kopien
	local function tile(fn, u, v)
		local wu, wv = smooth(0.7, 1, u), smooth(0.7, 1, v)
		local a = fn(u, v)
		if wu > 0 then a = lerp(a, fn(u - 1, v), wu) end
		if wv > 0 then
			local b = fn(u, v - 1)
			if wu > 0 then b = lerp(b, fn(u - 1, v - 1), wu) end
			a = lerp(a, b, wv)
		end
		return a
	end
	for y = 0, N - 1 do
		for x = 0, N - 1 do
			local u, v = (x + 0.5) / N, (y + 0.5) / N
			local n = tile(function(p, q) return fbm(p * 7, q * 7, 3.1, 5) end, u, v)
			local r = clamp01(1 - math.abs(tile(function(p, q) return fbm(p * 3.4 + 9, q * 3.4, 8.7, 5) end, u, v) * 2.6)) ^ 22
			r *= smooth(-0.12, 0.2, tile(function(p, q) return fbm(p * 5, q * 5 + 3, 21.4, 2) end, u, v))   -- Risse laufen aus
			crack[y * N + x + 1] = r
			height[y * N + x + 1] = n * 0.8 - r * 0.55 + math.noise(u * 70, v * 70, 1.3) * 0.07
		end
		breathe()
	end
	local function H(x, y) return height[(y % N) * N + (x % N) + 1] end
	bake("stone", N, N, false, function(_, _, x, y)
		local h, r = H(x, y), crack[y * N + x + 1]
		local c = clamp01(0.52 + h * 0.36 - r * 0.08 + math.noise(x * 0.61, y * 0.61, 9.4) * 0.05)
		return c * 0.96, c * 0.90, c, 1
	end)
	bake("stoneN", N, N, false, function(_, _, x, y)
		local nx, ny = (H(x - 1, y) - H(x + 1, y)) * 3.6, (H(x, y - 1) - H(x, y + 1)) * 3.6
		local l = math.sqrt(nx * nx + ny * ny + 1)
		return nx / l * 0.5 + 0.5, -ny / l * 0.5 + 0.5, 1 / l * 0.5 + 0.5, 1
	end)
	bake("stoneR", N, N, false, function(u, v, x, y)
		-- nasse Stellen sind glatt, trockene rau
		local wet = smooth(-0.05, 0.3, tile(function(p, q) return fbm(p * 2.2, q * 2.2, 14.2, 3) end, u, v))
		local g = clamp01(0.86 - wet * 0.58 + H(x, y) * 0.16)
		return g, g, g, 1
	end)

	local rng = Random.new(5)
	bake("grain", 128, 128, false, function()
		local g = rng:NextNumber()
		return g, g, g, 1
	end)
	bake("vignette", 256, 256, false, function(u, v)
		local dx, dy = (u - 0.5) * 2, (v - 0.5) * 2
		return 0, 0, 0, smooth(0.55, 1.4, math.sqrt(dx * dx * 0.85 + dy * dy)) ^ 1.15
	end)
	bake("edge", 256, 256, false, function(u, v)
		return 1, 1, 1, smooth(0.75, 1.38, (radial(u, v)))
	end)
end
generateTextures()

-- Texturzuweisung -------------------------------------------------------------
local fxTextured = {}      -- [Instanz] = { name, fallback, flipbook }
local useBaked = CFG.BakedParticles

local function applyFxTexture(inst, info)
	local e = IMG[info.name]
	local baked = useBaked and not info.standard and e and e.baked
	if baked then
		safeSet(inst, "TextureContent", baked)
	else
		safeSet(inst, "Texture", BUILTIN[info.fallback])
	end
	if info.flipbook then
		inst.FlipbookLayout = baked and Enum.ParticleFlipbookLayout.Grid4x4 or Enum.ParticleFlipbookLayout.None
		if baked then inst.FlipbookMode = Enum.ParticleFlipbookMode.OneShot end
		inst.Transparency = baked and info.tBaked or info.tPlain
	end
end

-- standard = true: immer die Roblox-Textur (Staub, Pollen), damit in jedem Fall Partikel sichtbar sind
local function fxTexture(inst, name, fallback, flipbook, standard)
	local info = { name = name, fallback = fallback, flipbook = flipbook, standard = standard }
	if flipbook then
		info.tBaked = inst.Transparency
		info.tPlain = ns({ { 0, 1 }, { 0.12, 0.55, 0.12 }, { 0.55, 0.72, 0.15 }, { 1, 1 } })
	end
	fxTextured[inst] = info
	applyFxTexture(inst, info)
end

local function setImage(label, name)
	local e = IMG[name]
	return e ~= nil and e.obj ~= nil and safeSet(label, "ImageContent", e.obj)
end

local function makeSurface(maps)
	local content = {}
	for k, name in pairs(maps) do
		if IMG[name] then content[k] = IMG[name].obj end
	end
	if next(content) == nil then return nil end
	local ok, sa = pcall(function() return AssetService:CreateSurfaceAppearanceAsync(content) end)
	if ok and sa then return sa end
	warnOnce("CreateSurfaceAppearanceAsync", sa)
	return nil
end

-- Kopie einer Appearance; falls ein Klon seine Maps verliert, wird sie neu gebaut
local function copySurface(sa, maps)
	local c = sa:Clone()
	local ok, lost = pcall(function() return c.ColorMapContent == Content.none end)
	if ok and lost then return makeSurface(maps) end
	return c
end

--// PROCEDURAL MESHES (EditableMesh) ------------------------------------------
-- Jedes Mesh bekommt zwei winzige Anker-Dreiecke bei -B und +B: der Ursprung bleibt
-- dadurch exakt die Part-Mitte und die Bounds aendern sich beim Animieren nicht.
local meshesOk = true

local function newMesh()
	if not meshesOk then return nil end
	local ok, em = pcall(function() return AssetService:CreateEditableMesh() end)
	if ok and em then return em end
	meshesOk = false
	warnOnce("EditableMesh nicht verfuegbar, nutze Parts", em)
	return nil
end

-- Raster-Flaeche: pos(u, v) -> Vector3. wrap = in u geschlossen, flip = Wicklung umdrehen,
-- pole0/pole1 = erste/letzte Zeile ist ein Punkt
local function addGrid(em, nu, nv, pos, o)
	o = o or {}
	local ids, uvs = {}, {}
	local cols = o.wrap and nu or nu + 1
	for j = 0, nv do
		ids[j], uvs[j] = {}, {}
		for i = 0, cols - 1 do ids[j][i] = em:AddVertex(pos(i / nu, j / nv)) end
		if o.wrap then ids[j][nu] = ids[j][0] end
		for i = 0, nu do uvs[j][i] = em:AddUV(Vector2.new(i / nu * (o.uvU or 1), j / nv * (o.uvV or 1))) end
	end
	local function tri(a, b, c, ua, ub, uc)
		if o.flip then b, c, ub, uc = c, b, uc, ub end
		em:SetFaceUVs(em:AddTriangle(a, b, c), { ua, ub, uc })
	end
	for j = 0, nv - 1 do
		for i = 0, nu - 1 do
			local a, b, c, d = ids[j][i], ids[j][i + 1], ids[j + 1][i + 1], ids[j + 1][i]
			local ua, ub, uc, ud = uvs[j][i], uvs[j][i + 1], uvs[j + 1][i + 1], uvs[j + 1][i]
			if not (o.pole0 and j == 0) then tri(a, b, c, ua, ub, uc) end
			if not (o.pole1 and j == nv - 1) then tri(a, c, d, ua, uc, ud) end
		end
		breathe()
	end
	return ids
end

local function addAnchors(em, B)
	local e = B * 1e-4
	for s = -1, 1, 2 do
		local p = B * s
		em:AddTriangle(em:AddVertex(p), em:AddVertex(p - Vector3.new(e.X * s, 0, 0)), em:AddVertex(p - Vector3.new(0, e.Y * s, 0)))
	end
end

local meshBounds = {}   -- [MeshPart] = halbe Bounds B

-- baked = true: statischer Content (wirft Schatten), false: live mit dem EditableMesh verbunden
local function finishMesh(em, B, baked)
	addAnchors(em, B)
	local content = Content.fromObject(em)
	if baked then
		local ok, result, c = pcall(function() return AssetService:CreateDataModelContentAsync(content) end)
		if ok and result == Enum.CreateContentResult.Success then
			em:Destroy()
			return { content = c, B = B, static = true }
		end
	end
	return { em = em, content = content, B = B }
end

local function safeMesh(name, fn)
	local em = newMesh()
	if not em then return nil end
	local ok, res = pcall(fn, em)
	if ok then return res end
	warnOnce("Mesh " .. name, res)
	return nil
end

local function noPhys(props)
	props.Anchored, props.CanCollide, props.CanQuery, props.CanTouch = true, false, false, false
	return props
end

-- Teil aus Mesh oder Fallback-Part; scale ist der Faktor auf die Mesh-Einheiten
local function meshPart(mesh, props, scale, fallbackShape)
	local p
	if mesh and mesh.template then
		p = mesh.template:Clone()             -- gleiche Geometrie = Instancing in der Engine
	elseif mesh then
		local ok, mp = pcall(function()
			return AssetService:CreateMeshPartAsync(mesh.content, { CollisionFidelity = Enum.CollisionFidelity.Box, RenderFidelity = Enum.RenderFidelity.Precise })
		end)
		if ok and mp then
			p = mp
			if mesh.static then mesh.template = mp:Clone() end
		else
			warnOnce("CreateMeshPartAsync", mp)
		end
	end
	local B = mesh and mesh.B or Vector3.one
	if not p then
		p = Instance.new("Part")
		p.Shape = fallbackShape or Enum.PartType.Ball
	end
	meshBounds[p] = B
	p.Size = B * 2 * (scale or 1)
	local parent
	for k, v in pairs(props) do
		if k == "Parent" then
			parent = v
		elseif k ~= "DoubleSided" or p:IsA("MeshPart") then
			safeSet(p, k, v)
		end
	end
	p.Parent = parent
	return p
end

local function setScale(p, s)            -- s: Zahl oder Vector3
	local v = meshBounds[p] * 2 * s
	p.Size = Vector3.new(math.max(v.X, 0.01), math.max(v.Y, 0.01), math.max(v.Z, 0.01))
end

-- Oberflaeche zuweisen: PBR-Appearance, sonst einfache Textur
local function dress(p, maps, plain)
	if not p:IsA("MeshPart") then return nil end
	local sa = makeSurface(maps)
	if sa then
		sa.Parent = p
		return sa
	end
	if plain and IMG[plain] then safeSet(p, "TextureContent", IMG[plain].obj) end
	return nil
end

--// PETAL GEOMETRIE ------------------------------------------------------------
-- Blatt waechst vom Ansatz (Ursprung) entlang +Y, Aussenseite zeigt nach +Z.
local PN, PV = 12, 16                       -- quer x laengs
local function petalWidth(v) return 0.47 * (v ^ 0.62) * (math.max(1.0 - v, 0) ^ 0.24) * 1.32 + 0.035 * (1 - v) end

-- open = Oeffnungswinkel am Ansatz, curl = Biegung bis zur Spitze (rad)
local function petalShape(open, curl, cup, wave, seed)
	local cy, cz, ang = table.create(PV + 1), table.create(PV + 1), table.create(PV + 1)
	local y, z = 0, 0
	for j = 0, PV do
		local v = j / PV
		local a = open + curl * v * v
		cy[j + 1], cz[j + 1], ang[j + 1] = y, z, a
		y += math.cos(a) / PV
		z += math.sin(a) / PV
	end
	return function(u, v)
		local j = math.min(math.floor(v * PV + 0.5), PV) + 1
		local x = (u - 0.5) * 2
		local w = petalWidth(v)
		local a = ang[j]
		local notch = 0.10 * smooth(0.72, 1, v) * math.exp(-(x / 0.24) ^ 2)
		-- Innenseite: Richtung Bluetenachse
		local iy, iz = math.sin(a), -math.cos(a)
		local lift = cup * x * x * w + wave * math.sin(x * 5.2 + v * 6 + seed) * v * v * math.abs(x)
		return Vector3.new(x * w, cy[j] - math.cos(a) * notch + iy * lift, cz[j] - math.sin(a) * notch + iz * lift)
	end
end

local PETAL_B = Vector3.new(0.75, 1.15, 1.15)

local function livePetal(seed)
	return safeMesh("Bluetenblatt", function(em)
		local ids = addGrid(em, PN, PV, petalShape(0.1, 0.2, 0.3, 0.02, seed))
		local m = finishMesh(em, PETAL_B, false)
		m.ids, m.seed = ids, seed
		return m
	end)
end

local function deformPetal(mesh, open, curl, cup, wave)
	if not mesh then return end
	local pos = petalShape(open, curl, cup, wave, mesh.seed)
	for j = 0, PV do
		for i = 0, PN do mesh.em:SetPosition(mesh.ids[j][i], pos(i / PN, j / PV)) end
	end
end

status("Meshes: Bluete", 0.88)
local MESH = {}
MESH.petal = { livePetal(1.0), livePetal(2.7), livePetal(4.1) }
MESH.petalStatic = {}
for k = 1, 3 do
	MESH.petalStatic[k] = safeMesh("Blatt statisch", function(em)
		addGrid(em, PN, PV, petalShape(0.55, 0.5 + k * 0.2, 0.42, 0.05, k * 2.3))
		return finishMesh(em, PETAL_B, true)
	end)
end
-- Staubgefaesse: gebogene Roehrchen mit Pollenkoepfchen
MESH.stamen = safeMesh("Staubgefaesse", function(em)
	local rng = Random.new(8)
	for k = 1, 16 do
		local th = k / 16 * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
		local lean, len = rng:NextNumber(0.22, 0.62), rng:NextNumber(0.34, 0.52)
		local out = Vector3.new(math.cos(th), 0, math.sin(th))
		local side = Vector3.new(-math.sin(th), 0, math.cos(th))
		local function center(v)
			local a = lean * v * 1.5
			return out * (0.03 + math.sin(a) * len * v) + UP * (math.cos(a) * len * v)
		end
		addGrid(em, 6, 6, function(u, v)
			local a = u * math.pi * 2
			return center(v) + (side * math.cos(a) + out * math.sin(a)) * lerp(0.011, 0.006, v)
		end, { wrap = true, flip = true })
		local tip = center(1)
		addGrid(em, 8, 6, function(u, v)
			local a, b = u * math.pi * 2, v * math.pi
			return tip + Vector3.new(math.cos(a) * math.sin(b) * 0.026, math.cos(b) * 0.02, math.sin(a) * math.sin(b) * 0.036)
		end, { wrap = true, pole0 = true, pole1 = true })
	end
	return finishMesh(em, Vector3.new(0.6, 0.6, 0.6), true)
end)

status("Meshes: Schwarzes Loch", 0.9)
MESH.sphere = safeMesh("Horizont", function(em)
	addGrid(em, 56, 36, function(u, v)
		local a, b = u * math.pi * 2, v * math.pi
		return Vector3.new(math.cos(a) * math.sin(b), math.cos(b), math.sin(a) * math.sin(b))
	end, { wrap = true, pole0 = true, pole1 = true })
	return finishMesh(em, Vector3.one, true)
end)
-- Scheibenring: leicht gewoelbt und verwirbelt, damit er Volumen hat
local function ringMesh(inner, seed, bulge)
	return safeMesh("Scheibenring", function(em)
		addGrid(em, 112, 8, function(u, v)
			local a = u * math.pi * 2
			local r = lerp(inner, 1, v)
			local h = fbm(math.cos(a) * 1.7 + seed, math.sin(a) * 1.7, r * 4, 3) * bulge * (0.4 + r)
			return Vector3.new(math.cos(a) * r, h, math.sin(a) * r)
		end, { wrap = true, uvU = 2 })
		return finishMesh(em, Vector3.new(1.001, 0.2, 1.001), true)
	end)
end
MESH.ring = { ringMesh(0.52, 3.1, 0.05), ringMesh(0.46, 7.7, 0.09), ringMesh(0.40, 12.9, 0.13) }

status("Meshes: Saeulen, Felsen, Boden", 0.92)
local function columnMesh(seed, broken)
	return safeMesh("Saeule", function(em)
		local ys = {}
		for k = 0, 10 do table.insert(ys, 0.12 * k / 10) end
		for k = 1, 18 do table.insert(ys, 0.12 + 0.76 * k / 18) end
		for k = 1, 10 do table.insert(ys, 0.88 + 0.12 * k / 10) end
		local function bump(y, c, w) return math.exp(-((y - c) / w) ^ 2) end
		local top = broken and 0.66 or 1
		local nv = #ys + 1
		addGrid(em, 48, nv, function(u, v)
			local j = math.floor(v * nv + 0.5)
			local th = u * math.pi * 2
			local c, s = math.cos(th), math.sin(th)
			if j == 0 then return Vector3.new(0, -0.5, 0) end
			local y = ys[math.min(j, #ys)]
			local shaft = smooth(0.09, 0.13, y) * (1 - smooth(0.87, 0.91, y))
			local r = (0.72 - 0.06 * y) + 0.24 * bump(y, 0.03, 0.026) + 0.13 * bump(y, 0.08, 0.013)
			if not broken then r += 0.11 * bump(y, 0.9, 0.013) + 0.26 * bump(y, 0.965, 0.028) end
			local flute = ((0.5 + 0.5 * math.cos(th * 16)) ^ 3) * 0.07 * shaft
			local n = fbm(c * 1.6 + seed, y * 6, s * 1.6 - seed, 4)
			r *= (1 - flute) * (1 - math.max(0, n - 0.12) * 0.85)
			local yy = y * top
			if broken then yy = math.min(yy, top * (0.86 + fbm(c * 1.1, seed, s * 1.1, 3) * 0.5)) end
			if j == nv then r = 0 end
			return Vector3.new(c * r, yy - 0.5, s * r)
		end, { wrap = true, flip = true, pole0 = true, pole1 = true, uvU = 2, uvV = 4 })
		return finishMesh(em, Vector3.new(1.05, 0.51, 1.05), true)
	end)
end
MESH.column = { columnMesh(3.7), columnMesh(7.4), columnMesh(11.1, true) }

MESH.rock = {}
for k = 1, 5 do
	MESH.rock[k] = safeMesh("Fels", function(em)
		local seed = k * 5.3
		addGrid(em, 32, 20, function(u, v)
			local a, b = u * math.pi * 2, v * math.pi
			local d = Vector3.new(math.cos(a) * math.sin(b), math.cos(b), math.sin(a) * math.sin(b))
			local n = fbm(d.X * 1.3 + seed, d.Y * 1.3, d.Z * 1.3 - seed, 4)
			-- abgeflachte Bruchflaechen
			local r = 0.86 + n * 0.55
			for i = 1, 6 do
				local f = Vector3.new(math.sin(i * 2.4 + seed), math.cos(i * 1.7 + seed * 2), math.sin(i * 4.1 - seed)).Unit
				r = math.min(r, 0.66 / math.max(f:Dot(d), 0.05))
			end
			r += fbm(d.X * 5 + seed, d.Y * 5, d.Z * 5, 3) * 0.09
			return Vector3.new(d.X * 1.12, d.Y * 0.82, d.Z) * r
		end, { wrap = true, pole0 = true, pole1 = true, uvU = 2 })
		return finishMesh(em, Vector3.new(1.3, 1.1, 1.3), true)
	end)
end

-- Bodenplatte 32x32 Studs mit echten Fugen, Fasen und Hoehenversatz
local FLOOR_CHUNK = 32
local function floorMesh(seed)
	return safeMesh("Boden", function(em)
		local rng = Random.new(seed)
		local tilt = {}
		for i = 0, 15 do tilt[i] = { rng:NextNumber(-0.05, 0.05), rng:NextNumber(-0.012, 0.012), rng:NextNumber(-0.012, 0.012) } end
		addGrid(em, 64, 64, function(u, v)
			local x, z = (u - 0.5) * FLOOR_CHUNK, (v - 0.5) * FLOOR_CHUNK
			local fx, fz = u * 4, v * 4
			local cx, cz = math.min(math.floor(fx), 3), math.min(math.floor(fz), 3)
			local lx, lz = fx - cx - 0.5, fz - cz - 0.5
			local edge = math.min(0.5 - math.abs(lx), 0.5 - math.abs(lz))
			local t = tilt[cx + cz * 4]
			local rim = smooth(0.0, 0.055, edge)
			local border = smooth(0, 0.06, math.min(u, 1 - u, v, 1 - v))   -- Raender schliessen an Nachbarn an
			local h = (t[1] + t[2] * lx * 8 + t[3] * lz * 8) * border
			local rough = fbm(x * 0.4 + seed, seed, z * 0.4, 4) * 0.10 * border
			local chip = math.max(0, fbm(x * 0.9, 3, z * 0.9 + seed, 3) - 0.12) * (1 - smooth(0.05, 0.2, edge)) * 0.5
			return Vector3.new(x, -0.24 + rim * 0.24 + (h + rough - chip) * rim, z)
		end, { flip = true, uvU = 3, uvV = 3 })
		return finishMesh(em, Vector3.new(FLOOR_CHUNK / 2, 0.5, FLOOR_CHUNK / 2), true)
	end)
end
MESH.floor = { floorMesh(21), floorMesh(58) }

--// ZEITSYSTEM (Hitstop, Zeitlupe) ----------------------------------------------
local timeScale = 1
local updaters = {}
local function addUpdater(fn) updaters[fn] = true end

local function animate(duration, step, onDone)
	local t = 0
	addUpdater(function(dt)
		t += dt
		local a = clamp01(t / duration)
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

--// POOL --------------------------------------------------------------------------
local Pool = {}
Pool.__index = Pool
function Pool.new(factory, reset, prewarm)
	local self = setmetatable({ free = {}, factory = factory, reset = reset }, Pool)
	for i = 1, prewarm do
		table.insert(self.free, factory(i))
		breathe()
	end
	return self
end
function Pool:get() return table.remove(self.free) end   -- nil wenn leer: feste Obergrenze
function Pool:release(obj)
	self.reset(obj)
	table.insert(self.free, obj)
end

--// SZENE -------------------------------------------------------------------------
for _, n in ipairs({ "NB_Arena", "NB_FX", "VFX_TestScene", "VOID_Arena", "VOID_FX" }) do
	local f = workspace:FindFirstChild(n)
	if f then f:Destroy() end
end
local arena = create("Folder", { Name = "NB_Arena", Parent = workspace })
local fx = create("Folder", { Name = "NB_FX", Parent = workspace })
local STONE = { ColorMap = "stone", NormalMap = "stoneN", RoughnessMap = "stoneR" }

-- Stein-Appearance einmal je Farbton bauen und klonen
local stoneSA = makeSurface(STONE)
local function dressStone(p, tint)
	if not p:IsA("MeshPart") then return end
	if stoneSA then
		local sa = copySurface(stoneSA, STONE)
		if not sa then return end
		sa.Color = tint
		sa.Parent = p
	elseif IMG.stone then
		safeSet(p, "TextureContent", IMG.stone.obj)
	end
end

local function buildArena()
	status("Szene: Boden", 0.95)
	local rng = Random.new(42)
	-- unsichtbarer Kollisionsboden, die Mesh-Platten liegen buendig darauf
	create("Part", {
		Name = "Collision", Size = Vector3.new(420, 2, 420), CFrame = CFrame.new(O - Vector3.new(0, 1, 0)),
		Transparency = 1, CastShadow = false, Anchored = true, Parent = arena,
	})
	create("Part", noPhys({
		Name = "Underlay", Size = Vector3.new(420, 1, 420), CFrame = CFrame.new(O - Vector3.new(0, 0.85, 0)),
		Material = Enum.Material.Basalt, Color = Color3.fromRGB(12, 10, 15), Parent = arena,
	}))
	local n = 9
	for ix = 0, n - 1 do
		for iz = 0, n - 1 do
			local pos = O + Vector3.new((ix - (n - 1) / 2) * FLOOR_CHUNK, 0, (iz - (n - 1) / 2) * FLOOR_CHUNK)
			local mesh = MESH.floor[rng:NextInteger(1, 2)]
			local shade = rng:NextNumber(0.8, 1.05)
			if mesh then
				local p = meshPart(mesh, noPhys({
					Name = "Floor", CFrame = CFrame.new(pos) * CFrame.Angles(0, rng:NextInteger(0, 3) * math.pi / 2, 0),
					Material = Enum.Material.Slate, Color = Color3.fromRGB(44, 40, 50), Parent = arena,
				}))
				dressStone(p, Color3.new(0.66 * shade, 0.60 * shade, 0.70 * shade))
			else
				create("Part", noPhys({ Name = "Floor", Size = Vector3.new(FLOOR_CHUNK - 0.2, 1, FLOOR_CHUNK - 0.2), CFrame = CFrame.new(pos - Vector3.new(0, 0.5, 0)), Material = Enum.Material.Slate, Color = Color3.fromRGB(44, 40, 50), Parent = arena }))
			end
		end
		breathe()
	end

	status("Szene: Saeulen und Felsen", 0.97)
	for side = -1, 1, 2 do
		for i = 0, 7 do
			local x = side * (19 + (i % 2) * 5 + rng:NextNumber(-1, 1))
			local z = 38 - i * 17 + rng:NextNumber(-2, 2)
			local h = rng:NextNumber(15, 23)
			local kind = (i % 3 == 2) and 3 or rng:NextInteger(1, 2)
			local pos = O + Vector3.new(x, 0, z)
			local p = meshPart(MESH.column[kind], {
				Name = "Column", Anchored = true, Material = Enum.Material.Marble, Color = Color3.fromRGB(92, 86, 100),
				CFrame = CFrame.new(pos + Vector3.new(0, h / 2 + 0.55, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				CanCollide = false, Parent = arena,
			}, 1, Enum.PartType.Block)
			setScale(p, Vector3.new(2.1, h, 2.1))
			dressStone(p, Color3.new(0.92, 0.86, 0.96))
			local plinth = meshPart(MESH.rock[1], noPhys({
				Name = "Plinth", CFrame = CFrame.new(pos + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
				Material = Enum.Material.Slate, Color = Color3.fromRGB(70, 65, 78), Parent = arena,
			}), Vector3.new(2.9, 0.9, 2.9))
			dressStone(plinth, Color3.new(0.76, 0.70, 0.80))
			create("Part", { Name = "ColumnHit", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 3.6, 3.6), CFrame = CFrame.new(pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), Transparency = 1, CastShadow = false, Anchored = true, Parent = arena })
			-- Schutt am Fuss
			for _ = 1, 3 do
				local a, d, s = rng:NextNumber(0, 6.28), rng:NextNumber(2.6, 5), rng:NextNumber(0.3, 0.95)
				local r = meshPart(MESH.rock[rng:NextInteger(1, 5)], noPhys({
					Name = "Rubble", CFrame = CFrame.new(pos + Vector3.new(math.cos(a) * d, s * 0.38, math.sin(a) * d)) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), a, 0),
					Material = Enum.Material.Slate, Color = Color3.fromRGB(66, 62, 74), Parent = arena,
				}), s)
				dressStone(r, Color3.new(0.78, 0.72, 0.84))
			end
		end
		breathe()
	end
	for _ = 1, 26 do
		-- nur am Rand: Mittelgang und Bereich um den Spieler bleiben frei
		local s = rng:NextNumber(4, 12)
		local side = rng:NextNumber() < 0.5 and -1 or 1
		local a = rng:NextNumber(0, 6.28)
		local pos = O + Vector3.new(side * rng:NextNumber(44, 120), s * 0.18, rng:NextNumber(-140, 70))
		local r = meshPart(MESH.rock[rng:NextInteger(1, 5)], noPhys({
			Name = "Cliff", CFrame = CFrame.new(pos) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), a, rng:NextNumber(-0.3, 0.3)),
			Material = Enum.Material.Rock, Color = Color3.fromRGB(52, 48, 60), Parent = arena,
		}), Vector3.new(s, s * rng:NextNumber(0.8, 1.7), s))
		dressStone(r, Color3.new(0.68, 0.62, 0.74))
		breathe()
	end
end
buildArena()

--// LICHT + POST --------------------------------------------------------------------
for _, c in ipairs(Lighting:GetChildren()) do
	if c:IsA("PostEffect") or c:IsA("Atmosphere") or c:IsA("Sky") then c:Destroy() end
end
Lighting.GlobalShadows = true
Lighting.EnvironmentDiffuseScale = 0.4
Lighting.EnvironmentSpecularScale = 1
Lighting.ShadowSoftness = 0.35
Lighting.ColorShift_Bottom = BLACK
Lighting.FogEnd = 100000
-- neuere Engine-Versionen: Staerke der Ambient Occlusion (fehlt die Eigenschaft, gilt der Standard)
pcall(function() (Lighting :: any).AmbientOcclusionIntensity = 1 end)

local post = {
	atmo  = create("Atmosphere", { Density = 0.33, Offset = 0.15, Color = Color3.fromRGB(58, 44, 66), Decay = Color3.fromRGB(16, 10, 24), Glare = 0, Haze = 1.8, Parent = Lighting }),
	sky   = create("Sky", { StarCount = 5000, CelestialBodiesShown = true, SunAngularSize = 0, MoonAngularSize = 0, Parent = Lighting }),
	-- Filmic-Tonemapping (Kurve im ACES-Stil) der Engine
	tone  = create("ColorGradingEffect", { Name = "NB_Tone", TonemapperPreset = Enum.TonemapperPreset.Default, Parent = Lighting }),
	bloom = create("BloomEffect", { Name = "NB_Bloom", Intensity = 0.8, Size = 34, Threshold = 1.1, Parent = Lighting }),
	grade = create("ColorCorrectionEffect", { Name = "NB_Grade", Parent = Lighting }),
	flash = create("ColorCorrectionEffect", { Name = "NB_Flash", Parent = Lighting }),
	dof   = create("DepthOfFieldEffect", { Name = "NB_DoF", FarIntensity = 0.15, NearIntensity = 0.2, FocusDistance = 16, InFocusRadius = 22, Parent = Lighting }),
	blur  = create("BlurEffect", { Name = "NB_Blur", Size = 0, Parent = Lighting }),
	motion = create("BlurEffect", { Name = "NB_Motion", Size = 0, Parent = Lighting }),
}

local MOODS = {
	idle    = { exposure = 0.1,   bright = 1.6, contrast = 0.12, sat = 0,     tint = Color3.fromRGB(240, 234, 255), density = 0.33, bloom = 0.8, shift = Color3.fromRGB(0, 0, 0),    ambient = Color3.fromRGB(44, 40, 58), outdoor = Color3.fromRGB(104, 96, 128) },
	bloom   = { exposure = -0.25, bright = 0.7, contrast = 0.2,  sat = 0.04,  tint = Color3.fromRGB(255, 236, 246), density = 0.4,  bloom = 1.0, shift = Color3.fromRGB(0, 0, 0),    ambient = Color3.fromRGB(34, 28, 44), outdoor = Color3.fromRGB(84, 72, 104) },
	dread   = { exposure = -0.4,  bright = 0.6, contrast = 0.32, sat = -0.3,  tint = Color3.fromRGB(232, 218, 240), density = 0.12, bloom = 0.8, shift = Color3.fromRGB(0, 0, 0),    ambient = Color3.fromRGB(26, 20, 34), outdoor = Color3.fromRGB(64, 54, 84) },
	after   = { exposure = 0.3,   bright = 2.6, contrast = 0.12, sat = 0.05,  tint = Color3.fromRGB(255, 238, 246), density = 0.3,  bloom = 0.9, shift = Color3.fromRGB(70, 24, 48),  ambient = Color3.fromRGB(58, 50, 58), outdoor = Color3.fromRGB(132, 114, 128) },
	hole    = { exposure = 0,     bright = 3.2, contrast = 0.24, sat = 0.06,  tint = Color3.fromRGB(255, 238, 236), density = 0.07, bloom = 0.65, shift = Color3.fromRGB(120, 44, 26), ambient = Color3.fromRGB(40, 26, 36), outdoor = Color3.fromRGB(98, 72, 90) },
}
local mood = MOODS.idle
local function setMood(name, t)
	mood = MOODS[name]
	tween(Lighting, t, { ExposureCompensation = mood.exposure, Brightness = mood.bright, Ambient = mood.ambient, OutdoorAmbient = mood.outdoor, ColorShift_Top = mood.shift })
	tween(post.grade, t, { Contrast = mood.contrast, Saturation = mood.sat, TintColor = mood.tint })
	tween(post.atmo, t, { Density = mood.density })
	tween(post.bloom, t, { Intensity = mood.bloom })
end

-- Das Richtungslicht (Mond) so drehen, dass es aus Richtung "dir" kommt: echte weiche Schatten vom Loch
local function aimKeyLight(dir)
	local best, bt, bl = -2, 0, 0
	for lat = -85, 85, 10 do
		Lighting.GeographicLatitude = lat
		for k = 0, 20 do
			local clock = (18.6 + k * 0.5) % 24
			Lighting.ClockTime = clock
			local d = Lighting:GetMoonDirection():Dot(dir)
			if d > best then best, bt, bl = d, clock, lat end
		end
	end
	Lighting.GeographicLatitude = bl
	Lighting.ClockTime = bt
end
aimKeyLight(Vector3.new(0.45, 0.6, -0.66).Unit)

--// PARTIKEL-ZUBEHOER -----------------------------------------------------------------
local PARTICLE_SIZE = 0.6   -- globaler Faktor fuer alle Partikelgroessen
local function scaleSeq(seq, k)
	local out = {}
	for i, kp in ipairs(seq.Keypoints) do out[i] = NumberSequenceKeypoint.new(kp.Time, kp.Value * k, kp.Envelope * k) end
	return NumberSequence.new(out)
end

local allEmitters = {}
local function emitter(parent, tex, fallback, props, flipbook, standard)
	local e = create("ParticleEmitter", props)
	if props.Size then e.Size = scaleSeq(props.Size, PARTICLE_SIZE) end
	fxTexture(e, tex, fallback, flipbook, standard)
	e.Parent = parent
	table.insert(allEmitters, e)
	return e
end

local dustVol = create("Part", noPhys({ Name = "Dust", Size = Vector3.new(110, 20, 130), CFrame = CFrame.new(O + Vector3.new(0, 10, -10)), Transparency = 1, CastShadow = false, Parent = arena }))
emitter(dustVol, "dot", "spark", {
	Rate = 60, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(0.1, 0.5), SpreadAngle = Vector2.new(180, 180),
	Size = ns({ { 0, 0.07, 0.03 }, { 1, 0.1, 0.04 } }), Transparency = ns({ { 0, 1 }, { 0.2, 0.35 }, { 0.8, 0.45 }, { 1, 1 } }),
	Color = ColorSequence.new(Color3.fromRGB(255, 226, 236), Color3.fromRGB(190, 170, 215)), LightEmission = 0.5, LightInfluence = 1,
}, false, true)
local fogVol = create("Part", noPhys({ Name = "Fog", Size = Vector3.new(170, 1, 190), CFrame = CFrame.new(O + Vector3.new(0, 1.6, -20)), Transparency = 1, CastShadow = false, Parent = arena }))
local fogEm = emitter(fogVol, "wisp", "smoke", {
	Rate = 14, Lifetime = NumberRange.new(10, 14), Speed = NumberRange.new(0.2, 0.7), SpreadAngle = Vector2.new(180, 10),
	Size = ns({ { 0, 9, 3 }, { 1, 17, 4 } }), Transparency = ns({ { 0, 1 }, { 0.25, 0.86, 0.04 }, { 0.75, 0.88, 0.04 }, { 1, 1 } }),
	Color = ColorSequence.new(Color3.fromRGB(96, 76, 112), Color3.fromRGB(48, 38, 62)), LightEmission = 0, LightInfluence = 1,
	Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-6, 6),
})

--// SCREEN OVERLAY: Vignette, Film-Grain, Chromatic Aberration, Speed-Lines ----------
local gui = create("ScreenGui", { Name = "NB_Overlay", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 50, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = playerGui })
local overlay = {}

local function imageLayer(name, z, props)
	local l = create("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = z })
	for k, v in pairs(props or {}) do safeSet(l, k, v) end
	setImage(l, name)
	l.Parent = gui
	return l
end
overlay.vig = imageLayer("vignette", 2, { ImageTransparency = 0.2 })
overlay.grainA = imageLayer("grain", 3, { ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(128, 128), ImageTransparency = 0.955, Size = UDim2.fromScale(1.3, 1.3) })
overlay.grainB = imageLayer("grain", 3, { ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(97, 97), ImageTransparency = 0.965, Size = UDim2.fromScale(1.3, 1.3) })
overlay.caRed = imageLayer("edge", 4, { ImageColor3 = Color3.fromRGB(255, 40, 80), ImageTransparency = 1 })
overlay.caCyan = imageLayer("edge", 4, { ImageColor3 = Color3.fromRGB(40, 210, 255), ImageTransparency = 1 })
overlay.flash = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(255, 240, 246), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6, Parent = gui })
overlay.dark = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 5, Parent = gui })

local speedLines = {}
for i = 1, 36 do
	speedLines[i] = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(255, 230, 240), BorderSizePixel = 0, Visible = false, ZIndex = 5, Parent = gui })
	create("UIGradient", { Rotation = 90, Transparency = ns({ { 0, 1 }, { 0.4, 0 }, { 1, 1 } }), Parent = speedLines[i] })
end

overlay.help = create("TextLabel", {
	Text = "E  Schießen     C  Kamera     R  Loop     P  Partikel-Texturen", Font = Enum.Font.GothamMedium, TextSize = 14,
	TextColor3 = Color3.fromRGB(255, 214, 228), TextTransparency = 0.3, BackgroundTransparency = 1,
	Size = UDim2.fromOffset(520, 24), Position = UDim2.new(0, 20, 1, -40), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 8, Parent = gui,
})
overlay.button = create("TextButton", {
	Text = "BLÜTE", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = WHITE, BackgroundColor3 = Color3.fromRGB(120, 30, 78),
	BackgroundTransparency = 0.25, Size = UDim2.fromOffset(112, 46), Position = UDim2.new(1, -132, 1, -76), ZIndex = 8, Parent = gui,
})
create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = overlay.button })
create("UIStroke", { Color = CFG.Petal, Thickness = 1.5, Transparency = 0.3, Parent = overlay.button })

--// KAMERA: Shake, FOV, Fokus, Cinematic-Shots ----------------------------------------
local cam = { trauma = 0, fovBase = 0, fovKick = 0, fovTarget = 0, speed = 0, t = 0, shot = nil, focus = nil }
local function addShake(a) cam.trauma = math.min(1, cam.trauma + a) end
local function holdShake(a) cam.trauma = math.max(cam.trauma, a) end

RunService:BindToRenderStep("NB_Camera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	cam.t += dt
	if cam.shot then
		camera.CameraType = Enum.CameraType.Scriptable
		local cf = cam.shot(dt * math.max(timeScale, 0.25))
		if cf.Position.Y < FLOOR_Y + 0.7 then cf += Vector3.new(0, FLOOR_Y + 0.7 - cf.Position.Y, 0) end
		camera.CFrame = cf
	end
	cam.fovKick *= math.exp(-dt * 5)
	cam.fovBase += (cam.fovTarget - cam.fovBase) * (1 - math.exp(-dt * 4))
	camera.FieldOfView = math.clamp(CFG.BaseFOV + cam.fovBase + cam.fovKick, 20, 115)

	-- Motion Blur: Weichzeichnung nach Schwenktempo, harte Schnitte zaehlen nicht
	local lookNow = camera.CFrame.LookVector
	local turn = cam.last and math.acos(math.clamp(lookNow:Dot(cam.last), -1, 1)) / math.max(dt, 1 / 240) or 0
	cam.last = lookNow
	local want = turn < 14 and math.clamp((turn - 0.5) * 1.7, 0, 5) or 0
	post.motion.Size += (want - post.motion.Size) * (1 - math.exp(-dt * 12))

	cam.trauma = math.max(0, cam.trauma - dt * 1.4)
	local s = cam.trauma * cam.trauma
	if s > 0.0004 then
		local f = cam.t * 24
		camera.CFrame *= CFrame.new(math.noise(f, 0.3, 1.7) * s * 0.9, math.noise(f, 5.1, 2.3) * s * 0.9, 0)
			* CFrame.Angles(math.noise(f, 13.3, 6.6) * 0.045 * s, math.noise(f, 3.3, 8.2) * 0.03 * s, math.noise(f, 9.7, 4.1) * 0.08 * s)
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local focus = cam.focus or (root and root.Position)
	if focus then
		local d = (camera.CFrame.Position - focus).Magnitude
		post.dof.FocusDistance += (d - post.dof.FocusDistance) * (1 - math.exp(-dt * 8))
	end

	overlay.grainA.Position = UDim2.new(-0.1, math.random(-60, 60), -0.1, math.random(-60, 60))
	overlay.grainB.Position = UDim2.new(-0.1, math.random(-48, 48), -0.1, math.random(-48, 48))

	local vs = camera.ViewportSize
	for _, fr in ipairs(speedLines) do
		local on = cam.speed > 0.03 and math.random() < 0.5
		fr.Visible = on
		if on then
			local ang = math.random() * math.pi * 2
			local rr = (0.3 + math.random() * 0.35) * math.max(vs.X, vs.Y)
			fr.Size = UDim2.fromOffset(math.random(1, 3), (0.08 + math.random() * 0.26) * vs.Y * cam.speed)
			fr.Position = UDim2.fromOffset(vs.X / 2 + math.cos(ang) * rr, vs.Y / 2 + math.sin(ang) * rr)
			fr.Rotation = math.deg(ang) + 90
			fr.BackgroundTransparency = 1 - (0.2 + math.random() * 0.4) * cam.speed
		end
	end
end)

local function releaseCamera()
	cam.shot, cam.focus = nil, nil
	camera.CameraType = Enum.CameraType.Custom
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then camera.CameraSubject = hum end
end

--// TREFFER-FEEDBACK --------------------------------------------------------------------
local function chroma(k)
	for _, e in ipairs({ { overlay.caRed, -14 }, { overlay.caCyan, 14 } }) do
		e[1].ImageTransparency = 1 - 0.6 * k
		e[1].Position = UDim2.fromOffset(e[2] * k, 0)
		tween(e[1], 0.4, { ImageTransparency = 1, Position = UDim2.fromOffset(0, 0) })
	end
end

local stopToken = 0
local function setEmitterSpeed(s)
	for _, e in ipairs(allEmitters) do e.TimeScale = s end
end
local function hitstop(dur)
	stopToken += 1
	local my = stopToken
	timeScale = 0.03
	setEmitterSpeed(0.05)
	task.delay(dur, function()
		if my ~= stopToken then return end
		timeScale = 1
		setEmitterSpeed(1)
	end)
end

local function impact(dur, k, invert)
	local f = CFG.FlashStrength
	overlay.flash.BackgroundTransparency = 1 - (invert and 0.1 or 0.36) * k * f
	tween(overlay.flash, 0.24, { BackgroundTransparency = 1 })
	-- invert = harter Schwarzweiss-Frame statt Weissblitz
	post.flash.Brightness = (invert and -0.06 or 0.12) * k * f
	post.flash.Contrast = (invert and 1 or 0.35) * k * f
	post.flash.Saturation = (invert and -1 or -0.6) * k * f
	tween(post.flash, 0.4, { Brightness = 0, Contrast = 0, Saturation = 0 })
	post.bloom.Intensity = mood.bloom + 1.2 * k
	tween(post.bloom, 0.5, { Intensity = mood.bloom })
	post.blur.Size = 9 * k
	tween(post.blur, 0.3, { Size = 0 })
	chroma(k)
	if dur > 0 then hitstop(dur) end
end

--// ONE-SHOT-PARTIKEL (rotierende Emitter-Pools) ------------------------------------------
-- Pro Effekt mehrere Attachments: so ueberschreiben sich Emits im selben Frame nicht.
local FX = {}
local fxPart = create("Part", noPhys({ Name = "Emitters", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = CFrame.new(O), Parent = fx }))
local function defineFx(name, copies, tex, fallback, props, flipbook, standard)
	local list = { i = 0 }
	for k = 1, copies do
		local att = create("Attachment", { Parent = fxPart })
		props.Rate, props.Enabled = 0, false
		list[k] = { att = att, em = emitter(att, tex, fallback, props, flipbook, standard) }
	end
	FX[name] = list
end
-- dir: Richtung, in die der Emitter schaut (Standard: oben)
local function burst(name, pos, n, dir)
	local list = FX[name]
	list.i = list.i % #list + 1
	local slot = list[list.i]
	if dir then
		local u = perp(dir)
		slot.att.WorldCFrame = CFrame.fromMatrix(pos, u, dir, u:Cross(dir))
	else
		slot.att.WorldCFrame = CFrame.new(pos)
	end
	slot.em:Emit(n)
end

local ALL = Vector2.new(180, 180)
local PETAL_SEQ = cs({ { 0, WHITE }, { 0.35, CFG.PetalHot }, { 1, CFG.Petal } })
local EMBER_SEQ = cs({ { 0, Color3.fromRGB(255, 244, 226) }, { 0.35, CFG.Gold }, { 0.7, CFG.Coral }, { 1, CFG.Magenta } })
defineFx("sparks", 4, "streak", "spark", {
	Lifetime = NumberRange.new(0.35, 0.85), Speed = NumberRange.new(18, 58), SpreadAngle = ALL, Drag = 3, Acceleration = Vector3.new(0, -48, 0),
	Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-1.1), Size = ns({ { 0, 0.32, 0.12 }, { 1, 0 } }), Color = EMBER_SEQ,
	Transparency = ns({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5, ZOffset = 0.5,
})
defineFx("bigSparks", 3, "streak", "spark", {
	Lifetime = NumberRange.new(0.6, 1.5), Speed = NumberRange.new(60, 190), SpreadAngle = ALL, Drag = 2.2,
	Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-1.2), Size = ns({ { 0, 1.9, 0.8 }, { 1, 0 } }), Color = EMBER_SEQ,
	Transparency = ns({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5,
})
defineFx("pollen", 4, "dot", "spark", {
	Lifetime = NumberRange.new(0.9, 2.2), Speed = NumberRange.new(1, 7), SpreadAngle = ALL, Drag = 1.6, Acceleration = Vector3.new(0, 1.5, 0),
	Size = ns({ { 0, 0.05 }, { 0.2, 0.14, 0.06 }, { 1, 0 } }), Color = cs({ { 0, WHITE }, { 0.4, CFG.Gold }, { 1, CFG.Petal } }),
	Transparency = ns({ { 0, 0 }, { 0.7, 0.25, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
}, false, true)
defineFx("petals", 4, "petalSprite", "spark", {
	Lifetime = NumberRange.new(1.2, 2.6), Speed = NumberRange.new(6, 22), SpreadAngle = ALL, Drag = 2.4, Acceleration = Vector3.new(0, -4, 0),
	Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-260, 260), Size = ns({ { 0, 0.1 }, { 0.12, 0.3, 0.12 }, { 1, 0.16 } }),
	Squash = ns({ { 0, 0 }, { 0.25, 0.8 }, { 0.5, 0 }, { 0.75, 0.8 }, { 1, 0 } }), Color = PETAL_SEQ,
	Transparency = ns({ { 0, 0 }, { 0.75, 0.1 }, { 1, 1 } }), LightEmission = 0.35, LightInfluence = 0.2, Brightness = 1.8,
})
defineFx("flash", 3, "star", "core", {
	Lifetime = NumberRange.new(0.2, 0.32), Speed = NumberRange.new(0), Size = ns({ { 0, 1.4 }, { 1, 4.4 } }), Rotation = NumberRange.new(0, 360),
	Color = cs({ { 0, WHITE }, { 1, CFG.Petal } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 6, ZOffset = 1,
})
defineFx("ring", 6, "ring", "shock", {
	Lifetime = NumberRange.new(0.5), Speed = NumberRange.new(0.01), Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	Size = ns({ { 0, 0.6 }, { 1, 11 } }), Color = cs({ { 0, WHITE }, { 1, CFG.Petal } }), Transparency = ns({ { 0, 0 }, { 0.5, 0.45 }, { 1, 1 } }),
	Rotation = NumberRange.new(0, 360), LightEmission = 1, LightInfluence = 0, Brightness = 2.4,
})
defineFx("ringSmall", 3, "ring", "shock", {
	Lifetime = NumberRange.new(0.45), Speed = NumberRange.new(0.01), Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	Size = ns({ { 0, 0.15 }, { 1, 2.1 } }), Color = cs({ { 0, WHITE }, { 1, CFG.Petal } }), Transparency = ns({ { 0, 0.2 }, { 0.5, 0.55 }, { 1, 1 } }),
	Rotation = NumberRange.new(0, 360), LightEmission = 1, LightInfluence = 0, Brightness = 2,
})
defineFx("flashBig", 2, "star", "core", {
	Lifetime = NumberRange.new(0.3, 0.45), Speed = NumberRange.new(0), Size = ns({ { 0, 14 }, { 1, 64 } }), Rotation = NumberRange.new(0, 360),
	Color = cs({ { 0, WHITE }, { 1, CFG.Coral } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5,
})
defineFx("ground", 2, "ring", "shock", {
	Lifetime = NumberRange.new(0.75), Speed = NumberRange.new(0.01), Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	Size = ns({ { 0, 2 }, { 1, 40 } }), Color = cs({ { 0, WHITE }, { 1, CFG.Petal } }), Transparency = ns({ { 0, 0.1 }, { 0.6, 0.55 }, { 1, 1 } }),
	Rotation = NumberRange.new(0, 360), LightEmission = 1, LightInfluence = 0, Brightness = 1.5,
})
defineFx("smoke", 3, "erode", "smoke", {
	Lifetime = NumberRange.new(1.1, 2), Speed = NumberRange.new(4, 14), SpreadAngle = ALL, Drag = 2.6, Acceleration = Vector3.new(0, 2, 0),
	Size = ns({ { 0, 1.2, 0.4 }, { 1, 5, 1.2 } }), Transparency = ns({ { 0, 0.35 }, { 1, 0.5 } }), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
	Color = ColorSequence.new(Color3.fromRGB(168, 120, 150), Color3.fromRGB(50, 38, 58)), LightEmission = 0.1, LightInfluence = 0.8,
}, true)
defineFx("dust", 4, "erode", "smoke", {
	Lifetime = NumberRange.new(1, 2), Speed = NumberRange.new(6, 18), SpreadAngle = Vector2.new(82, 82), Drag = 3, Acceleration = Vector3.new(0, 1, 0),
	Size = ns({ { 0, 1.4, 0.4 }, { 1, 5.5, 1.4 } }), Transparency = ns({ { 0, 0.4 }, { 1, 0.6 } }), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-30, 30),
	Color = ColorSequence.new(Color3.fromRGB(104, 92, 112), Color3.fromRGB(44, 38, 50)), LightEmission = 0, LightInfluence = 1,
}, true)
defineFx("nova", 2, "erode", "smoke", {
	Lifetime = NumberRange.new(1.0, 2.3), Speed = NumberRange.new(14, 62), SpreadAngle = ALL, Drag = 2.4,
	Size = ns({ { 0, 10, 4 }, { 1, 34, 9 } }), Transparency = ns({ { 0, 0.6 }, { 1, 0.75 } }), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-50, 50),
	Color = cs({ { 0, CFG.PetalHot }, { 0.16, CFG.Coral }, { 0.55, CFG.Magenta }, { 1, CFG.Plum } }), LightEmission = 0.9, LightInfluence = 0, Brightness = 1.1,
}, true)

defineFx("supernova", 2, "erode", "smoke", {
	Lifetime = NumberRange.new(1.4, 3), Speed = NumberRange.new(30, 130), SpreadAngle = ALL, Drag = 2.1,
	Size = ns({ { 0, 14, 6 }, { 1, 66, 16 } }), Transparency = ns({ { 0, 0.58 }, { 1, 0.78 } }), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-30, 30),
	Color = cs({ { 0, CFG.PetalHot }, { 0.14, CFG.Gold }, { 0.36, CFG.Coral }, { 0.65, CFG.Magenta }, { 1, CFG.Plum } }), LightEmission = 0.9, LightInfluence = 0, Brightness = 1,
}, true)

--// FUNKEN MIT PHYSIK (Schwerkraft + Aufprall, gepoolt) --------------------------------------
local sparkPool = Pool.new(function()
	local p = create("Part", noPhys({ Name = "Spark", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 0.05, 0.05), Material = Enum.Material.Neon, Color = CFG.Gold, CastShadow = false, CFrame = PARK, Parent = fx }))
	local a0 = create("Attachment", { Position = Vector3.new(0, 0.035, 0), Parent = p })
	local a1 = create("Attachment", { Position = Vector3.new(0, -0.035, 0), Parent = p })
	local tr = create("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.16, FaceCamera = true, MinLength = 0.05, Enabled = false, Color = ColorSequence.new(CFG.Gold, CFG.Coral),
		Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 4, Parent = p,
	})
	return { part = p, trail = tr }
end, function(s)
	s.trail.Enabled = false
	s.part.CFrame = PARK
end, 40)

local function physSparks(pos, dir, n, speed, spread)
	for _ = 1, n do
		local s = sparkPool:get()
		if not s then return end
		local vel = (dir + randUnit() * spread).Unit * speed * (0.4 + math.random() * 0.8)
		local p = pos
		s.part.CFrame = CFrame.new(p)
		s.trail:Clear()
		s.trail.Enabled = true
		animate(0.7 + math.random() * 0.9, function(a, dt)
			vel += Vector3.new(0, -62, 0) * dt
			p += vel * dt
			if p.Y < FLOOR_Y + 0.06 then
				p = Vector3.new(p.X, FLOOR_Y + 0.06, p.Z)
				vel = Vector3.new(vel.X * 0.62, math.abs(vel.Y) * 0.42, vel.Z * 0.62)
			end
			local d = vel.Magnitude > 0.05 and vel.Unit or UP
			local u, v = perp(d)
			s.part.CFrame = CFrame.fromMatrix(p, d, u, v)
			s.part.Size = Vector3.new(math.clamp(vel.Magnitude * 0.014, 0.05, 0.7), 0.05 * (1 - a * 0.7), 0.05 * (1 - a * 0.7))
			s.part.Color = CFG.Gold:Lerp(CFG.Magenta, a * a)
		end, function() sparkPool:release(s) end)
	end
end

--// DISTORTION-RING (Glas-Refraktion, sehr kurz) ------------------------------------------------
local glassPool = Pool.new(function()
	return create("Part", noPhys({ Name = "Distortion", Shape = Enum.PartType.Ball, Material = Enum.Material.Glass, Color = Color3.fromRGB(255, 232, 240), Transparency = 1, Size = Vector3.one, CastShadow = false, CFrame = PARK, Parent = fx }))
end, function(p) p.Transparency, p.CFrame = 1, PARK end, 3)
local function distortion(pos, from, to, dur)
	local p = glassPool:get()
	if not p then return end
	animate(dur, function(a)
		p.Size = Vector3.one * lerp(from, to, outCubic(a))
		p.CFrame = CFrame.new(pos)
		p.Transparency = lerp(0.55, 1, a ^ 0.7)
	end, function() glassPool:release(p) end)
end

--// LEUCHTFLAECHEN: Bild auf unsichtbarem Part, HDR ueber Brightness ------------------------------
local PANEL_FALLBACK = { disc = "swirl", photon = "shock", halo = "shock", sigil = "shock" }
local function lightPanel(name, image, color, brightness, face, parent)
	local p = create("Part", noPhys({ Name = name, Size = Vector3.new(1, 1, 0.05), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = parent or fx }))
	local panel = { part = p, images = {}, guis = {} }
	for _, f in ipairs(face) do
		local sg = create("SurfaceGui", {
			Face = f, SizingMode = Enum.SurfaceGuiSizingMode.FixedSize, CanvasSize = Vector2.new(512, 512), LightInfluence = 0,
			Brightness = brightness, AlwaysOnTop = false, ClipsDescendants = false, Adornee = p, Parent = p,
		})
		local il = create("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ImageColor3 = color, ImageTransparency = 1, Parent = sg })
		if not setImage(il, image) then safeSet(il, "Image", BUILTIN[PANEL_FALLBACK[image] or "glow"]) end
		table.insert(panel.images, il)
		table.insert(panel.guis, sg)
	end
	function panel.set(alpha, bright)
		for _, il in ipairs(panel.images) do il.ImageTransparency = 1 - alpha end
		if bright then for _, sg in ipairs(panel.guis) do sg.Brightness = bright end end
	end
	function panel.tint(c) for _, il in ipairs(panel.images) do il.ImageColor3 = c end end
	return panel
end
local FRONT, TOP, BOTH = { Enum.NormalId.Front }, { Enum.NormalId.Top }, { Enum.NormalId.Top, Enum.NormalId.Bottom }

-- zur Kamera gedrehte Flaeche; away schiebt sie ein Stueck hinter den Punkt
local function faceCamera(panel, pos, sx, sy, away, up)
	local c = camera.CFrame.Position
	local d = pos - c
	if d.Magnitude < 0.1 then return end
	local u = up or camera.CFrame.UpVector
	if math.abs(u:Dot(d.Unit)) > 0.98 then u = camera.CFrame.UpVector end
	panel.part.Size = Vector3.new(math.max(sx, 0.05), math.max(sy, 0.05), 0.05)
	panel.part.CFrame = CFrame.lookAt(pos + d.Unit * (away or 0), c, u)
end
local function park(panel) panel.part.CFrame = PARK end

--// DIE BLUETE ------------------------------------------------------------------------------------
status("Bluete zusammensetzen", 0.98)
local bloom = {
	model = create("Model", { Name = "Blossom", Parent = fx }), petals = {}, cf = PARK, visible = false,
	scale = 0.5, open = 0, spin = 0, t = 0, wilt = 0, burn = 0, glow = 0, detached = false,
}
local PETAL_MAPS = { ColorMap = "petal", EmissiveMask = "petalMask" }
for layer, count in ipairs({ 7, 7, 5 }) do
	for i = 1, count do
		local p = meshPart(MESH.petal[layer], noPhys({
			Name = "Petal", Material = Enum.Material.SmoothPlastic, Color = CFG.Petal, DoubleSided = true, CastShadow = false, CFrame = PARK, Parent = bloom.model,
		}))
		local sa = dress(p, PETAL_MAPS, "petal")
		if sa then sa.EmissiveTint = Color3.fromRGB(255, 176, 210) end
		table.insert(bloom.petals, {
			part = p, sa = sa, layer = layer, az = (i / count + layer * 0.31) * math.pi * 2, size = ({ 1, 0.8, 0.56 })[layer] * (0.94 + math.random() * 0.12),
			lag = math.random(), orbit = 0, tilt = (math.random() - 0.5) * 0.16,
		})
		breathe()
	end
end
bloom.stamen = meshPart(MESH.stamen, noPhys({ Name = "Stamen", Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 176, 92), CastShadow = false, CFrame = PARK, Parent = bloom.model }))
bloom.anchor = create("Part", noPhys({ Name = "BlossomAnchor", Size = Vector3.one * 0.1, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
bloom.light = create("PointLight", { Color = Color3.fromRGB(255, 160, 200), Brightness = 0, Range = 14, Shadows = true, Parent = bloom.anchor })
bloom.halo = lightPanel("BlossomHalo", "glow", CFG.Petal, 1.6, FRONT)
bloom.star = lightPanel("BlossomStar", "star", CFG.PetalHot, 3, FRONT)
bloom.flare = lightPanel("BlossomFlare", "flare", Color3.fromRGB(255, 190, 214), 2.5, FRONT)

local function anchorEmitter(tex, fallback, props, flip)
	local att = bloom.att or create("Attachment", { Parent = bloom.anchor })
	bloom.att = att
	props.Enabled = false
	return emitter(att, tex, fallback, props, flip)
end
bloom.em = {
	pollen = anchorEmitter("dot", "spark", {
		Rate = 70, Lifetime = NumberRange.new(0.6, 1.4), Speed = NumberRange.new(0.5, 3), SpreadAngle = ALL, Size = ns({ { 0, 0.09, 0.04 }, { 1, 0 } }),
		Color = cs({ { 0, WHITE }, { 0.5, CFG.Gold }, { 1, CFG.Petal } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
	}),
	shed = anchorEmitter("petalSprite", "spark", {
		Rate = 26, Lifetime = NumberRange.new(1.2, 2.4), Speed = NumberRange.new(2, 7), SpreadAngle = ALL, Drag = 1.4, Acceleration = Vector3.new(0, -5, 0),
		Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-240, 240), Size = ns({ { 0, 0.34, 0.14 }, { 1, 0.14 } }), Color = PETAL_SEQ,
		Squash = ns({ { 0, 0 }, { 0.3, 0.9 }, { 0.6, 0 }, { 1, 0.9 } }), Transparency = ns({ { 0, 0.05 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 0.5, LightInfluence = 0.1, Brightness = 2.2,
	}),
	mist = anchorEmitter("erode", "smoke", {
		Rate = 26, Lifetime = NumberRange.new(0.5, 0.95), Speed = NumberRange.new(0.4, 2), SpreadAngle = ALL, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-90, 90),
		Size = ns({ { 0, 0.7, 0.2 }, { 1, 2.6, 0.6 } }), Color = cs({ { 0, CFG.PetalHot }, { 0.4, CFG.Petal }, { 1, CFG.Magenta } }), Transparency = ns({ { 0, 0.8 }, { 1, 0.9 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 1,
	}, true),
}

-- Energie, die beim Keimen aus der Umgebung in die Hand stroemt
bloom.shell = create("Part", noPhys({ Name = "GatherShell", Shape = Enum.PartType.Ball, Size = Vector3.one * 6.4, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
local function gatherEmitter(tex, fallback, props, standard)
	props.Shape, props.ShapeStyle, props.ShapeInOut = Enum.ParticleEmitterShape.Sphere, Enum.ParticleEmitterShapeStyle.Surface, Enum.ParticleEmitterShapeInOut.Inward
	props.Enabled = false
	return emitter(bloom.shell, tex, fallback, props, false, standard)
end
bloom.em.gather = gatherEmitter("streak", "spark", {
	Rate = 70, Lifetime = NumberRange.new(0.5, 0.56), Speed = NumberRange.new(5.6, 6.2), Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-1.1),
	Size = ns({ { 0, 0.03 }, { 0.6, 0.2, 0.08 }, { 1, 0 } }), Color = cs({ { 0, CFG.Magenta }, { 0.6, CFG.Petal }, { 1, WHITE } }),
	Transparency = ns({ { 0, 1 }, { 0.3, 0.2 }, { 1, 0 } }), LightEmission = 1, LightInfluence = 0, Brightness = 2.4,
})
bloom.em.gatherDots = gatherEmitter("dot", "spark", {
	Rate = 45, Lifetime = NumberRange.new(0.7, 0.85), Speed = NumberRange.new(3.8, 4.4), Size = ns({ { 0, 0.02 }, { 0.5, 0.1, 0.04 }, { 1, 0.02 } }),
	Color = ColorSequence.new(CFG.Gold, CFG.PetalHot), Transparency = ns({ { 0, 1 }, { 0.25, 0.1 }, { 1, 0 } }), LightEmission = 1, LightInfluence = 0, Brightness = 2.6,
}, true)

-- Doppelhelix aus Ribbon-Trails
bloom.ribbons = {}
for i = 1, 5 do
	local col = ({ CFG.PetalHot, CFG.Petal, CFG.Gold, CFG.Magenta, WHITE })[i]
	local p = create("Part", noPhys({ Name = "Ribbon", Size = Vector3.one * 0.05, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
	local a0, a1 = create("Attachment", { Parent = p }), create("Attachment", { Parent = p })
	local tr = create("Trail", {
		Attachment0 = a0, Attachment1 = a1, Enabled = false, Lifetime = i == 5 and 0.35 or 0.75, FaceCamera = true, MinLength = 0.1, TextureMode = Enum.TextureMode.Stretch,
		Color = cs({ { 0, WHITE }, { 0.1, col }, { 1, CFG.Magenta } }), Transparency = ns({ { 0, 0.5 }, { 0.1, 0.2 }, { 0.5, 0.5 }, { 1, 1 } }), WidthScale = ns({ { 0, 0 }, { 0.12, 1 }, { 1, 0.1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = i == 5 and 1.6 or 1.1, Parent = p,
	})
	fxTexture(tr, i == 5 and "electric" or "flow", "none")
	bloom.ribbons[i] = { part = p, a0 = a0, a1 = a1, trail = tr, phase = i * math.pi * 2 / 4, core = i == 5 }
end
local function ribbons(on)
	for _, r in ipairs(bloom.ribbons) do
		if on then r.trail:Clear() end
		r.trail.Enabled = on
	end
end
local function emitBloom(names, on)
	for _, n in ipairs(names) do bloom.em[n].Enabled = on end
end

local function hideBloom()
	bloom.visible, bloom.detached, bloom.threading = false, false, false
	for _, pt in ipairs(bloom.petals) do pt.part.CFrame = PARK end
	bloom.stamen.CFrame, bloom.anchor.CFrame, bloom.shell.CFrame = PARK, PARK, PARK
	park(bloom.halo)
	park(bloom.star)
	park(bloom.flare)
	bloom.light.Brightness = 0
	ribbons(false)
	emitBloom({ "pollen", "shed", "mist", "gather", "gatherDots" }, false)
end

local WILT_DARK = Color3.fromRGB(84, 40, 66)
addUpdater(function(dt)
	if not bloom.visible then return true end
	bloom.t += dt
	local t, s, w = bloom.t, bloom.scale, bloom.wilt
	bloom.spin += dt * (bloom.spinSpeed or 1)
	local cf = bloom.cf * CFrame.Angles(0, bloom.spin, 0)

	-- Blaetter live verformen: Knospe -> offen -> gekraeuselt/welk
	for layer = 1, 3 do
		local o = clamp01(bloom.open * 1.25 - (layer - 1) * 0.12)
		local open = lerp(0.10, ({ 1.18, 0.86, 0.5 })[layer], o) + math.sin(t * 2.1 + layer) * 0.025
		local curl = lerp(-0.42, ({ 0.62, 0.42, 0.2 })[layer], o) - w * 1.5
		deformPetal(MESH.petal[layer], open, curl, lerp(0.95, 0.42, o) + w * 0.5, 0.035 + w * 0.12)
	end
	local tint = WHITE:Lerp(WILT_DARK, clamp01(w * 1.15))
	local emit = Color3.fromRGB(255, 176, 210):Lerp(CFG.Coral, clamp01(w * 1.4))
	local strength = lerp(0.4 + 0.35 * bloom.glow, 5 + 24 * bloom.burn, w)
	-- Material nur anfassen, wenn sich sichtbar etwas aendert
	local key = math.floor(w * 90) + math.floor(bloom.glow * 24) * 1e3 + math.floor(bloom.burn * 40) * 1e6
	local dirty = key ~= bloom.key
	bloom.key = key
	for _, pt in ipairs(bloom.petals) do
		if not bloom.detached then
			pt.part.CFrame = cf * CFrame.Angles(0, pt.az, 0) * CFrame.Angles(0, 0, pt.tilt) * CFrame.new(0, 0, 0.045 * s)
			setScale(pt.part, s * pt.size)
		end
		if pt.sa and dirty then
			pt.sa.Color, pt.sa.EmissiveTint, pt.sa.EmissiveStrength = tint, emit, strength
		end
	end
	if not bloom.detached then
		bloom.stamen.CFrame = cf
		setScale(bloom.stamen, s * 0.9 * smooth(0.15, 0.8, bloom.open) * (1 - w * 0.6) + 0.001)
		bloom.stamen.Color = Color3.fromRGB(255, 176, 92):Lerp(CFG.Magenta, w)
	end
	bloom.anchor.CFrame = cf
	local pos = cf.Position
	local pulse = 1 + 0.06 * math.sin(t * 17) + 0.06 * math.noise(t * 5, 2.2, 0.7)
	local g = bloom.glow * (1 - w)
	faceCamera(bloom.halo, pos, s * 5.2 * pulse, s * 5.2 * pulse, s * 0.6)
	bloom.halo.tint(CFG.Petal:Lerp(CFG.Magenta, w))   -- welk: Gegenlicht, damit die Silhouette lesbar bleibt
	bloom.halo.set(clamp01(0.12 + g * 0.14 + w * 0.34), 0.8 + g * 0.35)
	faceCamera(bloom.star, pos, s * 4.4 * pulse, s * 4.4 * pulse, s * 0.4)
	bloom.star.set(clamp01(g * 0.2), 1.4 + g * 0.8)
	faceCamera(bloom.flare, pos, s * 15 * pulse, s * 0.7, s * 0.3)
	bloom.flare.set(clamp01(g * 0.24), 1.6 + g * 0.6)
	bloom.light.Brightness = (0.5 + g * 1.1) * (1 - w * 0.7) * pulse
	bloom.light.Color = Color3.fromRGB(255, 160, 200):Lerp(CFG.Coral, w)
	bloom.light.Range = math.clamp(9 + s * 16, 8, 60)

	if bloom.threading then return true end   -- beim Keimen steuern die Lichtfaeden die Baender
	for _, r in ipairs(bloom.ribbons) do
		local a = r.phase + t * 15
		local rad = r.core and 0 or s * 0.95
		r.part.CFrame = bloom.cf * CFrame.new(math.cos(a) * rad, 0, math.sin(a) * rad)
		local h = (r.core and 0.9 or 0.28) * s
		r.a0.Position, r.a1.Position = Vector3.new(0, h, 0), Vector3.new(0, -h, 0)
	end
	return true
end)

--// DAS SCHWARZE LOCH ---------------------------------------------------------------------------------
status("Schwarzes Loch zusammensetzen", 0.99)
local hole = {
	active = false, pos = O, R = 0, t = 0,
	-- Entwicklungsstufen, jeweils 0..1
	core = 0, photon = 0, inner = 0, mid = 0, outer = 0, arc = 0, jets = 0, pull = 0, heat = 1, collapse = 0,
	basis = CFrame.identity,
}
-- 1) Ereignishorizont: schwarzes Neon ist unbeleuchtet und bleibt reines Schwarz
hole.sphere = meshPart(MESH.sphere, noPhys({ Name = "Horizon", Material = Enum.Material.Neon, Color = BLACK, CastShadow = false, CFrame = PARK, Parent = fx }))
-- 2) Lichtflaechen
hole.glow    = lightPanel("HoleGlow", "glow", Color3.fromRGB(190, 34, 104), 1, FRONT)
hole.glowHot = lightPanel("HoleGlowHot", "glow", CFG.Coral, 1.4, FRONT)
hole.lens    = lightPanel("HoleLens", "lens", Color3.fromRGB(226, 214, 255), 1.6, FRONT)
hole.halo    = lightPanel("HoleHalo", "halo", WHITE, 2.4, FRONT)
hole.halo2   = lightPanel("HoleHalo2", "halo", Color3.fromRGB(255, 190, 170), 1.6, FRONT)
hole.ring    = lightPanel("HolePhoton", "photon", WHITE, 5, FRONT)
hole.flare   = lightPanel("HoleFlare", "flare", Color3.fromRGB(255, 196, 176), 2, FRONT)
hole.star    = lightPanel("HoleStar", "star", WHITE, 4, FRONT)
-- 3) Akkretionsscheibe: zwei HDR-Flaechen plus drei gewoelbte PBR-Ringe
hole.discs = {
	{ panel = lightPanel("DiscMain", "disc", WHITE, 1.5, BOTH), speed = 0.55, scale = 1, h = 0, bright = 1.5, key = "mid" },
	{ panel = lightPanel("DiscInner", "disc", Color3.fromRGB(255, 226, 206), 1.9, BOTH), speed = 1.5, scale = 0.62, h = 0.012, bright = 1.9, key = "inner" },
	{ panel = lightPanel("DiscOuter", "disc", Color3.fromRGB(255, 150, 176), 1, BOTH), speed = 0.28, scale = 1.34, h = -0.014, bright = 1, key = "outer" },
}
hole.rings = {}
for i, def in ipairs({
	{ key = "inner", scale = 0.62, speed = 1.9, maps = 1, glow = 3, h = 0.03 },
	{ key = "mid", scale = 0.92, speed = 0.95, maps = 2, glow = 2.2, h = -0.03 },
	{ key = "outer", scale = 1.24, speed = 0.45, maps = 1, glow = 1.5, h = 0.045 },
}) do
	local p = meshPart(MESH.ring[i], noPhys({
		Name = "DiscRing", Material = Enum.Material.SmoothPlastic, Color = CFG.Coral, Transparency = 1, DoubleSided = true, CastShadow = false, CFrame = PARK, Parent = fx,
	}), 1, Enum.PartType.Cylinder)
	local sa = p:IsA("MeshPart") and makeSurface({ ColorMap = "polar" .. def.maps, EmissiveMask = "polarMask" .. def.maps })
	if sa then
		sa.AlphaMode = Enum.AlphaMode.Transparency
		sa.EmissiveTint = Color3.fromRGB(255, 226, 214)
		sa.EmissiveStrength = def.glow
		sa.Parent = p
	end
	def.part, def.sa = p, sa
	hole.rings[i] = def
end
-- 4) Licht: zwei Punktlichter, eins mit Schatten
hole.anchor = create("Part", noPhys({ Name = "HoleAnchor", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
hole.att = create("Attachment", { Parent = hole.anchor })
hole.light = create("PointLight", { Color = Color3.fromRGB(255, 150, 110), Brightness = 0, Range = 120, Shadows = true, Parent = hole.anchor })

-- 5) Partikel am Loch
hole.shell = create("Part", noPhys({ Name = "HoleShell", Shape = Enum.PartType.Ball, Size = Vector3.one, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
local SURFACE_IN = { Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface, ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward }
local function shellEmitter(tex, fallback, props, flip)
	for k, v in pairs(SURFACE_IN) do props[k] = v end
	props.Enabled = false
	return emitter(hole.shell, tex, fallback, props, flip)
end
hole.em = {
	infall = shellEmitter("streak", "spark", {
		Rate = 150, Lifetime = NumberRange.new(0.56, 0.62), Speed = NumberRange.new(40, 60), Orientation = Enum.ParticleOrientation.VelocityParallel, Squash = NumberSequence.new(-1.2),
		Size = ns({ { 0, 0.4 }, { 0.5, 1.5, 0.5 }, { 1, 0 } }), Color = cs({ { 0, CFG.Magenta }, { 0.6, CFG.Coral }, { 1, WHITE } }),
		Transparency = ns({ { 0, 1 }, { 0.25, 0.2 }, { 1, 0.1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
	}),
	petals = shellEmitter("petalSprite", "spark", {
		Rate = 60, Lifetime = NumberRange.new(0.95, 1.1), Speed = NumberRange.new(28, 42), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-300, 300),
		Size = ns({ { 0, 0.9, 0.4 }, { 1, 0.1 } }), Color = cs({ { 0, CFG.Petal }, { 1, CFG.Coral } }), Transparency = ns({ { 0, 1 }, { 0.2, 0 }, { 1, 0.1 } }), LightEmission = 0.6, LightInfluence = 0, Brightness = 2,
	}),
	smoke = shellEmitter("erode", "smoke", {
		Rate = 26, Lifetime = NumberRange.new(1, 1.7), Speed = NumberRange.new(14, 24), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-60, 60),
		Size = ns({ { 0, 9, 3 }, { 1, 3, 1 } }), Color = cs({ { 0, CFG.Plum }, { 0.6, CFG.Magenta }, { 1, CFG.Coral } }), Transparency = ns({ { 0, 0.72 }, { 1, 0.86 } }),
		LightEmission = 0.7, LightInfluence = 0, Brightness = 1.2,
	}, true),
}
local function holeEmit(names, on)
	for _, n in ipairs(names) do hole.em[n].Enabled = on end
end

-- 6) Lichtbahnen, die in die Scheibe hineinspiralen (Kepler: innen schneller)
hole.orbiters = {}
for i = 1, 16 do
	local col = ({ CFG.Gold, CFG.Coral, CFG.Magenta, CFG.PetalHot })[(i - 1) % 4 + 1]
	local p = create("Part", noPhys({ Name = "Orbiter", Size = Vector3.one * 0.1, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
	local a0, a1 = create("Attachment", { Parent = p }), create("Attachment", { Parent = p })
	local tr = create("Trail", {
		Attachment0 = a0, Attachment1 = a1, Enabled = false, Lifetime = 0.55, FaceCamera = true, MinLength = 0.2, TextureMode = Enum.TextureMode.Stretch,
		Color = cs({ { 0, col }, { 0.4, col }, { 1, CFG.Magenta } }), Transparency = ns({ { 0, 0.7 }, { 0.15, 0.25 }, { 0.5, 0.55 }, { 1, 1 } }), WidthScale = ns({ { 0, 0 }, { 0.2, 1 }, { 1, 0 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 1.1, Parent = p,
	})
	fxTexture(tr, "flow", "none")
	hole.orbiters[i] = { part = p, a0 = a0, a1 = a1, trail = tr, th = math.random() * 6.28, r = 1.5 + math.random() * 3.2, dr = 0.35 + math.random() * 0.5, h = (math.random() - 0.5) * 0.22, on = false }
end

-- 7) Jets an den Polen
hole.jets3 = {}
-- je Pol: weicher Mantel, heller Kern, duenne Entladung
local JET = {
	{ tex = "flow", width = 1.7, speed = 1.1, bright = 1.1, a = 0.5, hot = CFG.Magenta, cold = CFG.Plum },
	{ tex = "flow", width = 0.44, speed = 2.4, bright = 1.3, a = 0.15, hot = CFG.PetalHot, cold = CFG.Magenta },
	{ tex = "electric", width = 0.8, speed = 3.4, bright = 1.6, a = 0.4, hot = CFG.Gold, cold = CFG.Coral },
}
for i = 1, 6 do
	local sgn, j = i <= 3 and 1 or -1, JET[(i - 1) % 3 + 1]
	local a1 = create("Attachment", { Parent = hole.anchor })
	local b = create("Beam", {
		Attachment0 = hole.att, Attachment1 = a1, Enabled = false, Segments = 20, FaceCamera = true, TextureMode = Enum.TextureMode.Stretch, TextureLength = 1.5,
		TextureSpeed = j.speed, Color = cs({ { 0, WHITE }, { 0.25, j.hot }, { 1, j.cold } }),
		Transparency = ns({ { 0, 1 }, { 0.1, j.a }, { 0.45, lerp(j.a, 1, 0.45) }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = j.bright, Parent = hole.anchor,
	})
	fxTexture(b, j.tex, "none")
	hole.jets3[i] = { beam = b, a1 = a1, sgn = sgn, width = j.width }
end

-- 8) Entladungen am inneren Scheibenrand
hole.arcs = {}
for i = 1, 6 do
	local a0, a1 = create("Attachment", { Parent = hole.anchor }), create("Attachment", { Parent = hole.anchor })
	local b = create("Beam", {
		Attachment0 = a0, Attachment1 = a1, Enabled = false, Segments = 16, FaceCamera = true, TextureMode = Enum.TextureMode.Stretch, TextureSpeed = i % 2 == 0 and 4 or -4,
		Color = cs({ { 0, CFG.Gold }, { 0.5, WHITE }, { 1, CFG.Coral } }), Transparency = ns({ { 0, 0.4 }, { 0.5, 0 }, { 1, 0.4 } }), LightEmission = 1, LightInfluence = 0, Brightness = 2.2, Parent = hole.anchor,
	})
	fxTexture(b, "electric", "none")
	hole.arcs[i] = { beam = b, a0 = a0, a1 = a1 }
end

-- 9) Sogstroeme vom Boden zum Loch
hole.streams = {}
for i = 1, 7 do
	local a0 = create("Attachment", { Parent = fxPart })
	local b = create("Beam", {
		Attachment0 = a0, Attachment1 = hole.att, Enabled = false, Segments = 40, FaceCamera = true, TextureMode = Enum.TextureMode.Stretch, TextureLength = 2.2, TextureSpeed = 0.7 + i * 0.09,
		Color = cs({ { 0, Color3.fromRGB(84, 62, 92) }, { 0.6, CFG.Magenta }, { 1, CFG.Coral } }), Transparency = NumberSequence.new(1),
		LightEmission = 0.75, LightInfluence = 0, Brightness = 1.6, Width0 = 9, Width1 = 1.5, Parent = fxPart,
	})
	fxTexture(b, "flow", "none")
	hole.streams[i] = { beam = b, a0 = a0, seed = i * 1.7, ang = i / 7 * math.pi * 2 }
end

-- 10) Lichtsee und Siegel auf dem Boden
local sheen = lightPanel("Sheen", "sheen", Color3.fromRGB(255, 142, 110), 1.2, TOP)
local sheenPool = lightPanel("SheenPool", "glow", Color3.fromRGB(255, 120, 120), 0.8, TOP)
local sigil = lightPanel("Sigil", "sigil", CFG.Petal, 2.2, TOP)

local arcClock = 0
addUpdater(function(dt)
	if not hole.active then return true end
	hole.t += dt
	local t, R, pos = hole.t, math.max(hole.R, 0.02), hole.pos
	local wob = 1 + 0.012 * math.sin(t * 9) + 0.02 * math.noise(t * 3, 1.1, 0.3)
	local base = CFrame.new(pos) * hole.basis
	local normal = base.UpVector
	local fade = 1 - hole.collapse
	local h = hole.heat

	hole.sphere.CFrame = base
	setScale(hole.sphere, R * wob)
	hole.anchor.CFrame = base
	-- Sogradius: Partikel starten aussen und kommen am Lebensende genau im Zentrum an
	local reach = math.max(R * 4.5, 24)
	hole.shell.Size = Vector3.one * reach * 2
	hole.shell.CFrame = base
	if math.abs(reach - (hole.reach or 0)) > 1.5 then
		hole.reach = reach
		hole.em.infall.Speed = NumberRange.new(reach / 0.66, reach / 0.6)
		hole.em.petals.Speed = NumberRange.new(reach / 1.25, reach / 1.05)
		hole.em.smoke.Speed = NumberRange.new(reach / 2.1, reach / 1.7)
	end

	-- kameraparallele Lichtschichten, von hinten nach vorn gestaffelt
	local D = R * CFG.DiscScale
	local g = math.max(hole.inner, hole.photon * 0.35)
	faceCamera(hole.glow, pos, D * 4.6, D * 4.0, R * 1.2, normal)
	hole.glow.set(0.32 * g * fade, 0.7 * h)
	faceCamera(hole.glowHot, pos, D * 2.1, D * 1.7, R * 0.9, normal)
	hole.glowHot.set(0.3 * g * fade, 0.9 * h)
	faceCamera(hole.lens, pos, R * 12, R * 12, R * 0.6, normal)
	hole.lens.set(0.42 * hole.arc * fade)
	-- Horizont liegt in der Textur bei 0.36
	local hs = R * 2 / 0.36 * wob
	faceCamera(hole.halo2, pos, hs * 1.12, hs * 1.16, R * 0.12, normal)
	hole.halo2.set(0.45 * hole.arc * fade, 0.9 * h)
	faceCamera(hole.halo, pos, hs, hs, R * 0.06, normal)
	hole.halo.set(0.95 * hole.arc * fade, 1.5 * h)
	local ps = R * 2 * 1.045 / 0.9 * wob
	faceCamera(hole.ring, pos, ps, ps, R * 0.03, normal)
	hole.ring.set(hole.photon * fade, (2.8 + math.sin(t * 13) * 0.4) * h)
	faceCamera(hole.flare, pos, R * 17 * (0.94 + 0.06 * math.sin(t * 7)), R * 0.8, R * 0.2, nil)   -- hinter dem Horizont, damit er schwarz bleibt
	hole.flare.set(0.34 * hole.inner * fade, 1.6 * h)
	-- Geburtsstern: nur solange das Loch winzig ist
	local birth = hole.core * (1 - smooth(1.2, 4, R))
	faceCamera(hole.star, pos, 9 * birth + 0.1, 9 * birth + 0.1, 0.4, nil)
	hole.star.set(0.85 * birth * fade)

	-- Scheibe: von innen nach aussen gezuendet, innen schneller als aussen
	for _, d in ipairs(hole.discs) do
		local k = hole[d.key]
		local s = D * 2 * d.scale * lerp(0.34, 1, outCubic(k))
		d.panel.part.Size = Vector3.new(math.max(s, 0.05), 0.05, math.max(s, 0.05))
		d.panel.part.CFrame = base * CFrame.new(0, d.h * R, 0) * CFrame.Angles(0, t * d.speed + d.scale * 3, 0)
		d.panel.set(k * fade, d.bright * h * (0.92 + 0.08 * math.sin(t * 5 + d.scale * 9)))
	end
	for i, d in ipairs(hole.rings) do
		local k = hole[d.key]
		local s = D * d.scale * lerp(0.42, 1, outCubic(k))
		setScale(d.part, Vector3.new(s, s * 0.55, s))
		d.part.CFrame = base * CFrame.new(0, d.h * R, 0) * CFrame.Angles(math.sin(t * 0.4 + i) * 0.03, t * d.speed + i, math.cos(t * 0.33 + i) * 0.03)
		d.part.Transparency = d.sa and 1 - 0.96 * k * fade or 1
		local e = math.floor(d.glow * h * 20) / 20
		if d.sa and e ~= d.last then
			d.last = e
			d.sa.EmissiveStrength = e
		end
	end

	local bright = (hole.inner * 0.3 + hole.mid * 0.35 + hole.outer * 0.35) * fade
	hole.light.Brightness = bright * 4 * h + hole.photon * 0.6 * fade

	for _, o in ipairs(hole.orbiters) do
		local on = (hole.inner > 0.3 or hole.core > 0.35) and hole.collapse < 0.35
		local Ro = math.max(R, 2.1 * (1 - hole.photon))
		if on then
			o.r -= dt * o.dr * (1 + 1.6 / o.r)
			if o.r < 1.05 then
				o.r, o.th = 2.4 + math.random() * 2.6 * (0.5 + hole.outer * 0.5), math.random() * 6.28
				o.trail:Clear()
			end
			o.th += dt * 7.5 / o.r ^ 1.5
			o.part.CFrame = base * CFrame.new(math.cos(-o.th) * o.r * Ro, o.h * Ro * (o.r - 1) * 0.4, math.sin(-o.th) * o.r * Ro)
			local w = Ro * 0.03 * o.r
			o.a0.Position, o.a1.Position = Vector3.new(0, w, 0), Vector3.new(0, -w, 0)
		end
		if on ~= o.on then
			o.on = on
			o.trail:Clear()
			o.trail.Enabled = on
		end
	end

	for _, j in ipairs(hole.jets3) do
		local k = hole.jets * fade
		j.beam.Enabled = k > 0.02
		j.a1.Position = Vector3.new(0, j.sgn * R * 9 * k, 0)
		local w = R * j.width * k * (0.9 + 0.1 * math.sin(t * 21 + j.sgn))
		j.beam.Width0, j.beam.Width1 = w * 0.45, w * 1.7
	end

	arcClock += dt
	if arcClock > 0.05 then
		arcClock = 0
		for _, a in ipairs(hole.arcs) do
			local on = hole.inner > 0.4 and hole.collapse < 0.3 and math.random() < 0.5
			a.beam.Enabled = on
			if on then
				local th = math.random() * 6.28
				local r0, r1 = R * (1.35 + math.random() * 0.3), R * (1.5 + math.random() * 0.8)
				local dth = 0.35 + math.random() * 0.7
				a.a0.Position = Vector3.new(math.cos(th) * r0, 0, math.sin(th) * r0)
				a.a1.Position = Vector3.new(math.cos(th + dth) * r1, R * (math.random() - 0.5) * 0.3, math.sin(th + dth) * r1)
				a.beam.CurveSize0, a.beam.CurveSize1 = (math.random() - 0.5) * R * 0.8, (math.random() - 0.5) * R * 0.8
				a.beam.Width0, a.beam.Width1 = R * 0.16, R * 0.1
			end
		end
	end

	local foot = Vector3.new(pos.X, FLOOR_Y, pos.Z)
	for _, s in ipairs(hole.streams) do
		local k = hole.pull * fade
		s.beam.Enabled = k > 0.02
		if s.beam.Enabled then
			local a = s.ang + t * 0.22
			local rad = 34 + 12 * math.sin(s.seed * 3 + t * 0.3)
			local p = foot + Vector3.new(math.cos(a) * rad, 0.4, math.sin(a) * rad)
			-- X-Achse zeigt nach oben und seitlich: der Strom spiralt ein
			local side = Vector3.new(-math.sin(a), 0, math.cos(a))
			local dir = (UP * 0.8 + side * 0.9).Unit
			local u, v = perp(dir)
			s.a0.WorldCFrame = CFrame.fromMatrix(p, dir, u, v)
			s.beam.CurveSize0, s.beam.CurveSize1 = 46, R * 2.6
			s.beam.Width0, s.beam.Width1 = 8 + 3 * math.sin(t + s.seed), R * 0.5
			local o = 1 - 0.42 * k
			s.beam.Transparency = ns({ { 0, 1 }, { 0.16, o }, { 0.7, lerp(o, 1, 0.25) }, { 0.96, 1 }, { 1, 1 } })
		end
	end

	-- nasser Steinboden: gestreckte Spiegelung in Richtung Kamera
	local c = camera.CFrame.Position
	local flat = Vector3.new(c.X - foot.X, 0, c.Z - foot.Z)
	if flat.Magnitude > 4 and bright > 0.01 then
		local d = flat.Unit
		local len = flat.Magnitude * 0.96
		local mid = foot + d * len * 0.5 + Vector3.new(0, 0.16, 0)
		sheen.part.Size = Vector3.new(len * 0.62, 0.05, len)
		sheen.part.CFrame = CFrame.lookAt(mid, mid + d)
		sheen.set(0.55 * bright, 1.1 * h)
		sheenPool.part.Size = Vector3.new(150, 0.05, 150)
		sheenPool.part.CFrame = CFrame.new(foot + Vector3.new(0, 0.14, 0))
		sheenPool.set(0.3 * bright)
	else
		park(sheen)
		park(sheenPool)
	end
	return true
end)

local function hideHole()
	hole.active = false
	for _, k in ipairs({ "core", "photon", "inner", "mid", "outer", "arc", "jets", "pull", "collapse" }) do hole[k] = 0 end
	hole.R, hole.heat = 0, 1
	hole.sphere.CFrame, hole.anchor.CFrame, hole.shell.CFrame = PARK, PARK, PARK
	for _, p in ipairs({ hole.glow, hole.glowHot, hole.lens, hole.halo, hole.halo2, hole.ring, hole.flare, hole.star, sheen, sheenPool }) do park(p) end
	for _, d in ipairs(hole.discs) do park(d.panel) end
	for _, d in ipairs(hole.rings) do d.part.CFrame = PARK end
	for _, o in ipairs(hole.orbiters) do o.trail.Enabled, o.on = false, false end
	for _, list in ipairs({ hole.jets3, hole.arcs, hole.streams }) do
		for _, b in ipairs(list) do b.beam.Enabled = false end
	end
	hole.light.Brightness = 0
	holeEmit({ "infall", "petals", "smoke" }, false)
end
hideHole()

--// ANGESAUGTE FELSEN (gepoolt) -----------------------------------------------------------------------
local rockPool = Pool.new(function(i)
	local p = meshPart(MESH.rock[(i - 1) % 5 + 1], noPhys({ Name = "LiftedRock", Material = Enum.Material.Slate, Color = Color3.fromRGB(66, 61, 74), CastShadow = true, CFrame = PARK, Parent = fx }))
	dressStone(p, Color3.new(0.80, 0.74, 0.86))
	return p
end, function(p) p.CFrame = PARK end, 34)

local function liftRock()
	local p = rockPool:get()
	if not p then return end
	local foot = Vector3.new(hole.pos.X, FLOOR_Y, hole.pos.Z)
	local a, d = math.random() * 6.28, 12 + math.random() * 62
	local s = 0.5 + math.random() ^ 2 * 3.4
	local from = foot + Vector3.new(math.cos(a) * d, s * 0.3, math.sin(a) * d)
	local spin = randUnit()
	local swirl = 1.6 + math.random() * 1.4
	local shaken = false
	animate(2.6 + math.random() * 1.6, function(t)
		if t < 0.2 then
			-- zittert erst am Boden und reisst dann los
			local j = t / 0.2
			p.CFrame = CFrame.new(from + Vector3.new((math.random() - 0.5) * 0.14 * j, j * 0.1, (math.random() - 0.5) * 0.14 * j)) * CFrame.Angles(0, a, 0)
			setScale(p, s)
			return
		end
		if not shaken then
			shaken = true
			burst("dust", from, 3)
		end
		local k = (t - 0.2) / 0.8
		local e = k ^ 2.1
		local top = hole.pos
		local ang = a + swirl * k * k * 3
		local rad = d * (1 - e)
		local y = lerp(from.Y, top.Y, k ^ 1.7)
		local pos = Vector3.new(top.X + math.cos(ang) * rad, y, top.Z + math.sin(ang) * rad)
		-- Spaghettifizierung kurz vor dem Horizont
		local pullIn = smooth(0.72, 1, k)
		local dir = (top - pos).Magnitude > 0.1 and (top - pos).Unit or UP
		local u = perp(dir)
		local free = CFrame.new(pos) * CFrame.fromAxisAngle(spin, k * 9)
		p.CFrame = free:Lerp(CFrame.fromMatrix(pos, u, dir, u:Cross(dir)), pullIn)
		setScale(p, Vector3.new(s * (1 - pullIn * 0.85), s * (1 + pullIn * 3) * (1 - smooth(0.93, 1, k)), s * (1 - pullIn * 0.85)))
	end, function() rockPool:release(p) end)
end

--// BLUETENREGEN: Mesh-Blaetter mit Flatterflug, landen auf dem Boden ---------------------------------------
local PETAL_STATIC_SA = makeSurface(PETAL_MAPS)
local rainPool = Pool.new(function(i)
	local p = meshPart(MESH.petalStatic[(i - 1) % 3 + 1], noPhys({ Name = "FallingPetal", Material = Enum.Material.SmoothPlastic, Color = CFG.Petal, DoubleSided = true, CastShadow = true, CFrame = PARK, Parent = fx }))
	local sa
	if PETAL_STATIC_SA and p:IsA("MeshPart") then
		sa = copySurface(PETAL_STATIC_SA, PETAL_MAPS)
	end
	if sa then
		sa.EmissiveTint, sa.EmissiveStrength = Color3.fromRGB(255, 170, 205), 1.2
		sa.Parent = p
	end
	return { part = p, sa = sa }
end, function(o) o.part.CFrame = PARK end, 84)

local function dropPetal(from, vel, drift)
	local o = rainPool:get()
	if not o then return end
	local p, pos = o.part, from
	local size = 0.38 + math.random() * 0.42
	local seed, yaw = math.random() * 50, math.random() * 6.28
	local landed, rest, age = nil, nil, 0
	addUpdater(function(dt)
		age += dt
		if not landed then
			local sway = Vector3.new(math.noise(age * 0.9, seed, 1), 0, math.noise(age * 0.9, seed, 7)) * 9
			vel = vel:Lerp(Vector3.new(0, -5.2 - 2 * math.sin(age * 2.6 + seed), 0) + sway + drift, 1 - math.exp(-dt * 1.9))
			pos += vel * dt
			local flap = age * 2.4 + seed
			p.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw + age * 0.9, 0) * CFrame.Angles(math.sin(flap) * 1.1 + 1.2, 0, math.cos(flap * 0.8) * 0.8)
			setScale(p, size)
			if pos.Y < FLOOR_Y + 0.05 then
				landed, rest = age, p.CFrame
			end
		else
			-- flach auflegen, liegen bleiben, dann vergluehen und schrumpfen
			local k = age - landed
			local lie = CFrame.new(pos.X, FLOOR_Y + 0.03, pos.Z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(math.pi / 2 - 0.5, 0, 0)
			p.CFrame = rest:Lerp(lie, smooth(0, 0.35, k))
			local out = smooth(3.2, 4.6, k)
			setScale(p, size * (1 - out) + 0.001)
			if o.sa then o.sa.EmissiveStrength = 1.2 + out * 5 end
		end
		if age > 16 or (landed and age - landed > 4.6) then
			if o.sa then o.sa.EmissiveStrength = 1.2 end
			rainPool:release(o)
			return false
		end
		return true
	end)
end

--// RIM-LIGHT ----------------------------------------------------------------------------------------------------
local rim = create("Part", noPhys({ Name = "RimLight", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = fx }))
local rimLight = create("SpotLight", { Face = Enum.NormalId.Front, Angle = 80, Range = 18, Brightness = 2.2, Color = Color3.fromRGB(255, 176, 208), Shadows = false, Parent = rim })
local highlight
addUpdater(function()
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		local away = root.Position - camera.CFrame.Position
		away = Vector3.new(away.X, 0, away.Z)
		away = away.Magnitude > 0.1 and away.Unit or Vector3.zAxis
		rim.CFrame = CFrame.lookAt(root.Position + away * 5 + Vector3.new(0, 3.5, 0), root.Position + UP)
	end
	return true
end)

--// CHARAKTER-ANIMATION (prozedural, alle Gelenke) -----------------------------------------------------------------
-- Schreibt nach dem Animator in Transform. Klappt mit Motor6D und AnimationConstraint.
local JOINT_OF = {
	LowerTorso = "root", UpperTorso = "waist", Head = "neck",
	RightUpperArm = "rs", RightLowerArm = "re", RightHand = "rw", LeftUpperArm = "ls", LeftLowerArm = "le", LeftHand = "lw",
	RightUpperLeg = "rh", RightLowerLeg = "rk", RightFoot = "ra", LeftUpperLeg = "lh", LeftLowerLeg = "lk", LeftFoot = "la",
}
local R6_JOINT = { ["Right Shoulder"] = { "rs", 1 }, ["Left Shoulder"] = { "ls", -1 } }

local function A(x, y, z) return CFrame.Angles(math.rad(x or 0), math.rad(y or 0), math.rad(z or 0)) end
local STANCE = { rh = A(-20), rk = A(-10), ra = A(30), lh = A(30), lk = A(-45), la = A(15) }
local function pose(dy, joints)
	local p = {}
	for k, v in pairs(STANCE) do p[k] = v end
	p.root = CFrame.new(0, dy, 0)
	for k, v in pairs(joints) do p[k] = v end
	return p
end
local POSES = {
	-- Hand vor dem Koerper, Handflaeche nach oben
	channel = pose(-0.12, { waist = A(4, 10), neck = A(-10, -8), rs = A(48, 0, 6), re = A(52, -90, 0), rw = A(-12), ls = A(-8, 0, -16), le = A(28), lw = A(0) }),
	charge  = pose(-0.16, { waist = A(-2, 14), neck = A(4, -10), rs = A(62, 0, 4), re = A(46, -90, 0), rw = A(-8), ls = A(58, 0, 14), le = A(70, 60, 0), lw = A(-10) }),
	windup  = pose(-0.24, { waist = A(8, -38), neck = A(4, 30), rs = A(-38, 0, 22), re = A(104, -40, 0), rw = A(-30), ls = A(84, 0, -6), le = A(12), lw = A(20) }),
	throw   = pose(-0.18, { waist = A(-12, 34), neck = A(16, -26), rs = A(126, 0, 2), re = A(4, -40, 0), rw = A(24), ls = A(-34, 0, -28), le = A(36), lw = A(0) }),
	watch   = pose(-0.10, { waist = A(6, 8), neck = A(20, -4), rs = A(8, 0, 12), re = A(24), rw = A(0), ls = A(-4, 0, -12), le = A(20), lw = A(0) }),
	brace   = pose(-0.26, { waist = A(-14, 16), neck = A(18, -10), rs = A(92, 0, -26), re = A(86, 0, 0), rw = A(0), ls = A(18, 0, -26), le = A(30), lw = A(0) }),
}
local rigState = { joints = {}, weight = 0, from = nil, to = nil, t = 1, dur = 1, ease = outCubic, cur = {} }

local function bindRig(char)
	rigState.joints, rigState.cur, rigState.weight, rigState.to = {}, {}, 0, nil
	local hum = char:FindFirstChildOfClass("Humanoid")
	local r15 = hum and hum.RigType == Enum.HumanoidRigType.R15
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
			if r15 then
				local key = d.Parent and JOINT_OF[d.Parent.Name]
				if key then rigState.joints[key] = { j = d } end
			elseif R6_JOINT[d.Name] then
				rigState.joints[R6_JOINT[d.Name][1]] = { j = d, r6 = R6_JOINT[d.Name][2] }
			end
		end
	end
end

local function setPose(name, dur, ease)
	rigState.from = table.clone(rigState.cur)
	rigState.to, rigState.t, rigState.dur, rigState.ease = name and POSES[name] or false, 0, dur, ease or outCubic
end

RunService.Stepped:Connect(function(_, dt)
	if rigState.to == nil then return end
	rigState.t = math.min(1, rigState.t + dt * timeScale / rigState.dur)
	local e = rigState.ease(rigState.t)
	local target = rigState.to or nil
	rigState.weight = target and math.min(1, rigState.weight + dt * 6) or (1 - rigState.t)
	for key, item in pairs(rigState.joints) do
		if item.j.Parent then
			local goal = target and (target[key] or CFrame.identity) or (rigState.from[key] or CFrame.identity)
			local cur = (rigState.from[key] or CFrame.identity):Lerp(goal, math.clamp(e, 0, 1.15))
			rigState.cur[key] = cur
			local out = cur
			if item.r6 then
				-- R6: Schultergelenk dreht um seine Z-Achse
				local _, up = cur:VectorToWorldSpace(-UP):Dot(UP), cur:VectorToWorldSpace(-UP)
				out = CFrame.Angles(0, 0, math.atan2(-up.Z, -up.Y) * item.r6)
			end
			item.j.Transform = item.j.Transform:Lerp(out, rigState.weight)
		end
	end
	if not target and rigState.t >= 1 then
		for _, item in pairs(rigState.joints) do
			if item.j.Parent then item.j.Transform = CFrame.identity end
		end
		rigState.to, rigState.cur = nil, {}
	end
end)

--// DER CAST -----------------------------------------------------------------------------------------------------
local active, cineEnabled = false, CFG.CinematicCamera

local function palm(char)
	local hand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
	if not hand then return nil end
	local grip = hand:FindFirstChild("RightGripAttachment")
	return (grip and grip.WorldPosition or (hand.CFrame * CFrame.new(0, -hand.Size.Y * 0.45, 0)).Position)
end

local function bezier(a, b, c, t)
	local ab, bc = a:Lerp(b, t), b:Lerp(c, t)
	return ab:Lerp(bc, t)
end

local function axisCFrame(pos, up)
	local u = perp(up)
	return CFrame.fromMatrix(pos, u, up, u:Cross(up))
end

-- kleiner Ruck beim Aufspringen der Knospe
local function stageKick(k)
	addShake(0.5 * k)
	cam.fovKick += 6 * k
	post.bloom.Intensity = mood.bloom + 0.6 * k
	tween(post.bloom, 0.4, { Intensity = mood.bloom })
	chroma(0.35 * k)
end

-- Entwicklungspuls: jede Stufe setzt sichtbar ein
local function stagePulse(k)
	addShake(0.28 + 0.4 * k)
	cam.fovKick += 5 * k
	hole.heat = 1.7
	animate(0.7, function(a) hole.heat = lerp(1.7, 1, outCubic(a)) end)
	burst("bigSparks", hole.pos, math.floor(24 * k))
	post.bloom.Intensity = mood.bloom + 0.7 * k
	tween(post.bloom, 0.6, { Intensity = mood.bloom })
	chroma(0.45 * k)
end

local function grow(key, dur, ease)
	animate(dur, function(a) hole[key] = (ease or outCubic)(a) end)
end

local function runCast(char, hum, root)
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
	root.CFrame = CFrame.lookAt(root.Position, root.Position + flat)
	root.AssemblyLinearVelocity = Vector3.zero
	local B = root.CFrame
	local feet = Vector3.new(root.Position.X, FLOOR_Y, root.Position.Z)
	local right = B.RightVector
	local P = feet + flat * CFG.FlightForward + UP * CFG.FlightHeight

	------------------------------------------------------------ 1. KEIMEN
	setMood("bloom", 0.7)
	cam.fovTarget = -16
	setPose("channel", 0.55, inOut)
	tween(post.dof, 0.5, { NearIntensity = 0.35, FarIntensity = 0.4, InFocusRadius = 5 })
	tween(overlay.vig, 0.6, { ImageTransparency = 0 })
	if highlight then tween(highlight, 0.8, { OutlineColor = CFG.PetalHot, OutlineTransparency = 0.45 }) end
	tween(rimLight, 0.8, { Brightness = 3 })

	sigil.part.CFrame = CFrame.new(feet + Vector3.new(0, 0.1, 0))
	local holding, charge = true, 0
	bloom.visible, bloom.open, bloom.wilt, bloom.glow, bloom.burn, bloom.scale, bloom.detached, bloom.spinSpeed = true, 0, 0, 0, 0, 0.02, false, 0.8
	addUpdater(function(dt)
		if not holding then return false end
		local p = palm(char)
		if p then
			local tilt = (UP + flat * 0.22 * charge):Lerp(UP, 0.4).Unit
			bloom.cf = axisCFrame(p + UP * (0.16 + 0.10 * charge) - right * 0.04, tilt)
			cam.focus = p + UP * 0.35
			bloom.shell.CFrame = CFrame.new(bloom.cf.Position)
		end
		return true
	end)
	if cineEnabled then
		local t = 0
		cam.shot = function(dt)
			t += dt
			local a = inOut(clamp01(t / 2.6))
			local target = bloom.cf.Position + UP * 0.22
			local off = flat:Lerp(right, 0.28 + a * 0.34).Unit * lerp(4.8, 2.5, a) + UP * lerp(0.35, 1.55, a)
			return CFrame.lookAt(target + off, target)
		end
	end

	-- Lichtfaeden laufen spiralig vom Boden in die Hand
	bloom.threading = true
	ribbons(true)
	local threadT = 0
	addUpdater(function(dt)
		if not holding or threadT > 1.25 then
			bloom.threading = false
			ribbons(false)
			return false
		end
		threadT += dt
		local k = clamp01(threadT / 1.2)
		for i, r in ipairs(bloom.ribbons) do
			local a = r.phase * 1.3 + k * 9
			local rad = lerp(3.4, 0.05, inOut(k))
			local y = lerp(0.2, 0, k)
			local from = feet + Vector3.new(math.cos(a) * rad, y + 0.3 * i * (1 - k), math.sin(a) * rad)
			local q = from:Lerp(bloom.cf.Position + Vector3.new(math.cos(a), 0, math.sin(a)) * rad * 0.6, smooth(0.1, 1, k))
			r.part.CFrame = CFrame.new(q)
			r.a0.Position, r.a1.Position = Vector3.new(0, 0.085, 0), Vector3.new(0, -0.085, 0)
		end
		return true
	end)
	animate(1.0, function(a)
		local s = lerp(3, 11, outCubic(a))
		sigil.part.Size = Vector3.new(s, 0.05, s)
		sigil.set(0.8 * a)
	end)
	emitBloom({ "pollen", "gather", "gatherDots" }, true)
	animate(0.8, function(a) bloom.scale = lerp(0.02, 0.36, outBack(a)) end)
	scaledWait(0.85)

	-- Aufbluehen
	animate(0.95, function(a, dt)
		bloom.open = outBack(a) * 0.96
		bloom.scale = lerp(0.36, 0.52, outCubic(a))
		bloom.glow = a
		charge = a
		holdShake(0.1 + 0.12 * a)
		sigil.part.CFrame *= CFrame.Angles(0, dt * 1.2, 0)
	end)
	scaledWait(0.28)
	emitBloom({ "gather", "gatherDots" }, false)
	stageKick(0.5)
	burst("pollen", bloom.cf.Position + UP * 0.2, 26)
	burst("petals", bloom.cf.Position + UP * 0.2, 14)
	burst("ringSmall", bloom.cf.Position, 1, UP)
	setPose("charge", 0.5, inOut)
	scaledWait(0.72)

	------------------------------------------------------------ 2. AUSHOLEN UND SCHUSS
	setPose("windup", 0.34, outCubic)
	cam.fovTarget = 2
	tween(post.dof, 0.3, { NearIntensity = 0.1, FarIntensity = 0.12, InFocusRadius = 30 })
	if cineEnabled then
		local t = 0
		cam.shot = function(dt)
			t += dt
			local a = outCubic(clamp01(t / 0.9))
			local eye = (B * CFrame.new(lerp(3.6, 4.4, a), lerp(-1.9, -2.1, a), lerp(4.6, 7.4, a))).Position
			local aim = (B * CFrame.new(0, 1.2, -4)).Position:Lerp(bloom.cf.Position, 0.35 + 0.45 * smooth(0.45, 0.9, t))
			return CFrame.lookAt(eye, aim)
		end
	end
	bloom.spinSpeed = 14
	animate(0.34, function(a) bloom.glow = 1 + a * 0.7; holdShake(0.25 * a) end)
	scaledWait(0.34)

	setPose("throw", 0.13, outCubic)
	scaledWait(0.075)
	holding = false
	local S = palm(char) or (B * CFrame.new(0.8, 1.6, -1.6)).Position
	local ctrl = S + flat * CFG.FlightForward * 0.34 + UP * CFG.FlightHeight * 1.12
	local aimDir = (ctrl - S).Unit
	burst("flash", S, 1)
	burst("sparks", S, 46)
	burst("petals", S, 26, aimDir)
	burst("smoke", S, 9, -aimDir)
	burst("ring", S, 1, aimDir)
	burst("ring", S + aimDir * 1.6, 1, aimDir)
	burst("ground", feet + UP * 0.2, 1, UP)
	burst("dust", feet + UP * 0.2, 22)
	physSparks(S, aimDir, 24, 26, 0.75)
	distortion(S, 0.6, 9, 0.35)
	for _ = 1, 7 do dropPetal(S, aimDir * (9 + math.random() * 10) + randUnit() * 6, Vector3.zero) end
	impact(0.11, 1)
	addShake(0.75)
	cam.fovKick += 20
	cam.speed = 1
	animate(0.6, function(a) sigil.set(0.8 * (1 - a), 2 + 1.5 * (1 - a)) end, function() park(sigil) end)
	root.AssemblyLinearVelocity = -flat * 16

	------------------------------------------------------------ 3. FLUG
	aimKeyLight((P - feet).Unit)
	local vd = (P - (B * CFrame.new(3, 0, 13)).Position).Unit
	-- Nahposition vor dem Scheitelpunkt, wandert langsam herum
	local function nearEye(k) return P - vd * lerp(27, 31, k) + right * lerp(6, -4.5, k) - UP * lerp(2.5, 0.5, k) end
	ribbons(true)
	emitBloom({ "shed", "mist" }, true)
	local pos = S
	local nextRing = 0.07
	local arrived = false
	animate(CFG.FlightTime, function(a, dt)
		local e = 1 - (1 - a) ^ 2.3
		local p = bezier(S, ctrl, P, e)
		local wob = 1.7 * math.sin(math.pi * a) * (1 - a)
		local d = p - pos
		if d.Magnitude > 1e-3 then aimDir = aimDir:Lerp(d.Unit, 0.35).Unit end
		pos = p
		local u, v = perp(aimDir)
		local face = aimDir:Lerp((camera.CFrame.Position - p).Unit, smooth(0.62, 1, a) * 0.8).Unit
		bloom.cf = axisCFrame(p + (u * math.cos(a * 26) + v * math.sin(a * 26)) * wob, face)
		bloom.scale = lerp(0.52, 2.6, smooth(0, 0.9, a))
		bloom.spinSpeed = lerp(22, 3, a)
		bloom.glow = lerp(1.7, 1, a)
		cam.focus = p
		cam.speed = (1 - a) ^ 1.4
		holdShake(0.34 * (1 - a))
		nextRing -= dt
		if nextRing <= 0 and a < 0.6 then
			nextRing = 0.11
			burst("ring", p, 1, aimDir)
			burst("sparks", p, 8)
		end
	end, function() arrived = true end)
	if cineEnabled then
		-- hinter der Bluete her und nah an ihr zum Stehen kommen
		local t, eye = 0, (B * CFrame.new(4.4, -1.9, 7.4)).Position
		cam.shot = function(dt)
			t += dt
			local a = clamp01(t / CFG.FlightTime)
			local chase = bloom.cf.Position - aimDir * lerp(9, 17, a) + right * 3.4 - UP * 2.4
			local goal = chase:Lerp(nearEye(0), smooth(0.5, 1, a))
			eye = eye:Lerp(goal, 1 - math.exp(-dt * lerp(5, 9, a)))
			return CFrame.lookAt(eye, bloom.cf.Position)
		end
	end
	setPose("watch", 0.8, inOut)
	repeat scaledWait(1 / 60) until arrived

	------------------------------------------------------------ 4. UMSCHLAG: die Bluete kippt ins Dunkle
	cam.speed = 0
	ribbons(false)
	emitBloom({ "shed" }, false)
	setMood("dread", 1.4)
	cam.fovTarget = -6
	burst("ring", P, 1, (camera.CFrame.Position - P).Unit)
	if cineEnabled then
		-- nah dran bleiben: man sieht jedes Blatt welken und abreissen
		local t, startCF = 0, camera.CFrame
		cam.shot = function(dt)
			t += dt
			return startCF:Lerp(CFrame.lookAt(nearEye(smooth(0, 4.4, t)), P), smooth(0, 0.7, t))
		end
	end
	local toCam = (camera.CFrame.Position - P).Unit
	animate(1.15, function(a)
		bloom.scale = lerp(2.6, 9.5, outBack(a) * 0.9 + a * 0.1)
		bloom.open = lerp(0.96, 1.22, a)
		bloom.glow = lerp(1, 0.6, a)
		bloom.cf = axisCFrame(P + UP * math.sin(a * math.pi) * 1.4, aimDir:Lerp(toCam, 0.86).Unit)
		cam.focus = P
	end)
	scaledWait(0.95)
	animate(1.25, function(a)
		bloom.wilt = inOut(a)
		bloom.spinSpeed = lerp(3, 11, a * a)
		holdShake(0.12 + 0.2 * a)
	end)
	emitBloom({ "mist", "pollen" }, false)
	scaledWait(0.75)

	-- Neigung der Scheibe zur Blickachse: flach genug, dass man den Schatten sieht
	local view = vd
	local sideAxis = view:Cross(UP).Unit
	local upAxis = sideAxis:Cross(view).Unit
	local n = CFrame.fromAxisAngle(view, math.rad(-17)):VectorToWorldSpace((upAxis * math.cos(math.rad(13)) - view * math.sin(math.rad(13))).Unit)
	local u = perp(n)
	hole.basis = CFrame.fromMatrix(Vector3.zero, u, n, u:Cross(n))
	hole.pos, hole.t, hole.active = P, 0, true

	-- Blaetter reissen ab, strecken sich und wickeln sich als erste Gasbahnen auf
	bloom.detached = true
	for _, pt in ipairs(bloom.petals) do
		local start = pt.part.CFrame
		local base = CFrame.new(P) * hole.basis
		local l = base:PointToObjectSpace(start.Position)
		-- gleichmaessig um das Zentrum verteilen, je Blattkranz ein eigener Radius
		local th0, r0 = -pt.az, ({ 9.5, 7.6, 5.4 })[pt.layer]
		local delayT = pt.lag * 0.5
		animate(1.55 + pt.lag * 0.55, function(a)
			local k = clamp01((a - delayT * 0.4) / (1 - delayT * 0.4))
			local e = inCubic(k)
			local rad = r0 * (1 - e) + 0.15
			local th = th0 - 2.2 * k - 9 * e
			local q = base * Vector3.new(math.cos(th) * rad, l.Y * (1 - k), math.sin(th) * rad)
			local tangent = base:VectorToWorldSpace(Vector3.new(math.sin(th), 0, -math.cos(th)))
			local wound = CFrame.fromMatrix(q, n:Cross(tangent).Unit, tangent)
			pt.part.CFrame = start:Lerp(wound, smooth(0, 0.35, k))
			local s = bloom.scale * pt.size * lerp(1, 0.56, smooth(0, 0.4, k)) * (1 - smooth(0.75, 1, k))
			setScale(pt.part, Vector3.new(s * lerp(1, 0.14, smooth(0, 0.8, k)), s * lerp(1, 1.35, smooth(0.2, 0.9, k)), s * lerp(1, 0.2, k)) + Vector3.one * 0.001)
		end)
	end
	animate(0.9, function(a) bloom.burn = a end)
	animate(1.6, function(a) setScale(bloom.stamen, bloom.scale * 0.36 * (1 - a) + 0.001) end)
	hole.R = 0.05
	grow("core", 0.9, inOut)
	holeEmit({ "infall", "petals" }, true)
	animate(1.7, function(a) hole.R = lerp(0.05, 1.1, inOut(a)); holdShake(0.2 + 0.18 * a) end)
	scaledWait(1.5)

	------------------------------------------------------------ 5. GEBURT: kurze Stille, dann Zuendung
	setPose("brace", 0.35, outCubic)
	tween(overlay.dark, 0.22, { BackgroundTransparency = 0.45 })
	tween(post.grade, 0.22, { Saturation = -0.85 })
	scaledWait(0.36)
	tween(overlay.dark, 0.12, { BackgroundTransparency = 1 })
	impact(0.13, 0.95, true)
	hideBloom()
	setMood("hole", 1.6)
	burst("ring", P, 1, n)
	burst("bigSparks", P, 60)
	burst("nova", P, 30)
	distortion(P, 3, 60, 0.5)
	addShake(0.85)
	cam.fovKick += 13
	grow("photon", 0.5)

	------------------------------------------------------------ 6. ENTWICKLUNG in Stufen
	local G = CFG.GrowTime
	local Rm = CFG.HoleRadius
	local function radiusTo(target, dur)
		local from = hole.R
		animate(dur, function(a) hole.R = lerp(from, target, inOut(a)) end)
	end
	cam.fovTarget = 0
	if cineEnabled then
		-- das Loch waechst und draengt die Kamera zurueck bis in die Totale hinter der Figur
		local t = 0
		local near = nearEye(1) - vd * 14
		cam.shot = function(dt)
			t += dt
			local out = inOut(clamp01((t - 0.7) / (G * 0.58)))
			local a = smooth(G * 0.5, G + CFG.HoldTime + 1, t)
			local wideEye = (B * CFrame.new(lerp(5.5, -5.0, a), lerp(-1.1, -1.5, a), lerp(15, 11.5, a))).Position
			local wideAim = feet:Lerp(P, 0.86) + UP * lerp(-5, -10, a)
			return CFrame.lookAt(near:Lerp(wideEye, out), P:Lerp(wideAim, out))
		end
	end
	-- Sog am Boden laeuft ueber die ganze Entwicklung mit
	local pulling, rockT = true, 0
	addUpdater(function(dt)
		if not pulling then return false end
		rockT -= dt
		if rockT <= 0 then
			rockT = lerp(0.3, 0.09, hole.outer)
			if hole.inner > 0.4 then liftRock() end
		end
		holdShake(0.1 + 0.16 * hole.outer + 0.05 * math.sin(hole.t * 2.4))
		return true
	end)
	fogEm.Acceleration = Vector3.new(0, 1.6, 0)

	-- a) Punkt mit Photonenring, innere Scheibe zuendet
	radiusTo(Rm * 0.38, G * 0.24)
	grow("inner", G * 0.24)
	scaledWait(G * 0.24)
	-- b) mittlere Scheibe, Licht biegt sich um den Schatten
	stagePulse(0.6)
	burst("ring", P, 1, n)
	radiusTo(Rm * 0.68, G * 0.28)
	grow("mid", G * 0.3)
	grow("arc", G * 0.45, inOut)
	grow("pull", G * 0.5, inOut)
	holeEmit({ "smoke" }, true)
	scaledWait(G * 0.28)
	-- c) aeussere Arme
	stagePulse(0.8)
	burst("ring", P, 1, n)
	radiusTo(Rm * 0.9, G * 0.26)
	grow("outer", G * 0.4)
	scaledWait(G * 0.26)
	-- d) Jets schiessen aus den Polen
	stagePulse(1)
	impact(0.05, 0.35)
	burst("nova", P, 16)
	radiusTo(Rm, G * 0.22)
	grow("jets", 0.5, outBack)
	scaledWait(G * 0.22)

	-- voll entwickelt: schwerer, langsamer Puls
	local beat = 0
	local held = 0
	while held < CFG.HoldTime do
		local dt = RunService.Heartbeat:Wait() * timeScale
		held += dt
		beat += dt
		if beat > 1.05 then
			beat = 0
			stagePulse(0.45)
		end
	end

	------------------------------------------------------------ 7. KOLLAPS
	pulling = false
	holeEmit({ "infall", "petals", "smoke" }, false)
	local from = hole.R
	animate(0.75, function(a)
		local e = inCubic(a)
		hole.R = from * (1 + 0.18 * math.sin(a * math.pi)) * (1 - e) + 0.04
		hole.heat = 1 + 2.2 * e
		hole.jets = 1 - a
		hole.collapse = smooth(0.8, 1, a)
		holdShake(0.3 + 0.4 * e)
		cam.fovBase -= e * 0.35
	end)
	scaledWait(0.75)
	impact(0.12, 1)
	addShake(1)
	cam.fovKick += 18
	burst("flashBig", P, 1)
	burst("supernova", P, 46)
	burst("bigSparks", P, 110)
	burst("ring", P, 1, n)
	burst("ground", feet + UP * 0.2, 1, UP)
	burst("dust", feet + UP * 0.2, 18)
	distortion(P, 6, 120, 0.7)
	hideHole()
	fogEm.Acceleration = Vector3.zero

	-- Bluetenregen im Nachgluehen
	setMood("after", 1.2)
	setPose("watch", 0.9, inOut)
	cam.fovTarget = -4
	for i = 1, 76 do
		local near = i > 20
		local a, d = math.random() * 6.28, math.sqrt(math.random()) * (near and 13 or 36)
		local c = near and feet - flat * 2 or feet + flat * 30
		dropPetal(c + Vector3.new(math.cos(a) * d, 5 + math.random() * 19, math.sin(a) * d), randUnit() * 4, -flat * 0.8)
	end
	burst("petals", feet + UP * 9 + flat * 5, 30)
	if cineEnabled then
		local t, startCF = 0, camera.CFrame
		cam.focus = root.Position
		cam.shot = function(dt)
			t += dt
			local a = inOut(clamp01(t / 4.2))
			local eye = (B * CFrame.new(lerp(-5, -4.2, a), lerp(-1.4, 1.1, a), lerp(11.5, 7.5, a))).Position
			return startCF:Lerp(CFrame.lookAt(eye, root.Position + UP * lerp(4, 1.6, a) + flat * 3), smooth(0, 1.4, t))
		end
	end
	scaledWait(3.6)
end

local function finish(char, hum, saved)
	hideBloom()
	hideHole()
	park(sigil)
	cam.speed, cam.fovTarget = 0, 0
	timeScale = 1
	setEmitterSpeed(1)
	fogEm.Acceleration = Vector3.zero
	overlay.dark.BackgroundTransparency = 1
	setMood("idle", 1)
	tween(overlay.vig, 1, { ImageTransparency = 0.2 })
	tween(post.dof, 0.8, { NearIntensity = 0.2, FarIntensity = 0.15, InFocusRadius = 22 })
	tween(rimLight, 0.8, { Brightness = 2.2 })
	if highlight then tween(highlight, 0.8, { OutlineTransparency = 0.8 }) end
	setPose(nil, 0.6)
	releaseCamera()
	if hum.Parent then
		hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = saved[1], saved[2], saved[3], saved[4]
	end
	active = false
end

local function cast()
	if active then return end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not (hum and root) or hum.Health <= 0 then return end
	active = true
	local saved = { hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate }
	hum.WalkSpeed, hum.JumpPower, hum.JumpHeight, hum.AutoRotate = 0, 0, 0, false
	bindRig(char)   -- erst jetzt: das Avatar-Laden kann Gelenke nachtraeglich ersetzen
	local ok, err = pcall(runCast, char, hum, root)
	if not ok then warn("[NACHTBLUETE] Cast abgebrochen: " .. tostring(err)) end
	finish(char, hum, saved)
end

--// CHARAKTER-SETUP --------------------------------------------------------------------------------------------
local function onCharacter(char)
	local root = char:WaitForChild("HumanoidRootPart", 10)
	local hum = char:WaitForChild("Humanoid", 10)
	if not (root and hum) then return end
	task.wait(0.15)
	char:PivotTo(CFrame.new(O + Vector3.new(0, 4, 46)))
	if highlight then highlight:Destroy() end
	highlight = create("Highlight", {
		Adornee = char, FillTransparency = 1, OutlineColor = CFG.Petal, OutlineTransparency = 0.8,
		DepthMode = Enum.HighlightDepthMode.Occluded, Parent = char,
	})
	if not active then releaseCamera() end
end

--// START ------------------------------------------------------------------------------------------------------------
hideBloom()
RunService:BindToRenderStep("NB_Update", Enum.RenderPriority.Camera.Value + 2, function(raw)
	local dt = math.min(raw, 1 / 20) * timeScale
	local list = {}
	for fn in pairs(updaters) do table.insert(list, fn) end
	for _, fn in ipairs(list) do
		local ok, keep = pcall(fn, dt)
		if not ok then warnOnce("Updater", keep) end
		if not ok or keep == false then updaters[fn] = nil end
	end
end)

if player.Character then task.spawn(onCharacter, player.Character) end
player.CharacterAdded:Connect(onCharacter)

local autoLoop = false
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == CFG.Key then
		task.spawn(cast)
	elseif input.KeyCode == CFG.CineKey then
		cineEnabled = not cineEnabled
		if not cineEnabled then releaseCamera() end
	elseif input.KeyCode == CFG.ParticleKey then
		useBaked = not useBaked
		for inst, info in pairs(fxTextured) do applyFxTexture(inst, info) end
		print("[NACHTBLUETE] Partikel-Texturen: " .. (useBaked and "eigene" or "Roblox-Standard"))
	elseif input.KeyCode == CFG.LoopKey then
		autoLoop = not autoLoop
		if autoLoop then
			task.spawn(function()
				while autoLoop do
					cast()
					task.wait(1.4)
				end
			end)
		end
	end
end)
overlay.button.Activated:Connect(function() task.spawn(cast) end)

setMood("idle", 0.1)
local report = ("Texturen: %s  |  Meshes: %s  |  Partikel-Texturen: %s  |  PBR: %s"):format(
	imagesOk and "ok" or "Fallback", MESH.sphere and "ok" or "Fallback",
	(IMG.dot and IMG.dot.baked) and "eigene" or "Roblox-Standard", stoneSA and "ok" or "Fallback")
print("[NACHTBLUETE] bereit  |  " .. report)
status("Bereit", 1)
task.wait(0.5)
for _, g in ipairs({ loadBg, loadTrack, loadBar }) do tween(g, 0.6, { BackgroundTransparency = 1 }) end
tween(loadText, 0.6, { TextTransparency = 1 })
task.delay(0.7, function() loadGui:Destroy() end)

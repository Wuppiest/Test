--[[
	=====================================================================
	 PURPLE FUSION  -  VFX TEST SCENE  (Roblox / Luau)
	=====================================================================
	 Setup:
	   1. LocalScript in  StarterPlayer > StarterPlayerScripts  einfuegen
	   2. Studio:  Lighting.Technology = Future   (Soft-Shadows, Licht-Schatten)
	   3. Grafikqualitaet 8-10 (Glass-Distortion braucht hohe Qualitaet)
	   4. Play druecken  ->  du wirst in die Test-Arena teleportiert

	 Steuerung:
	   E  = Technik aktivieren      R = Auto-Loop an/aus      T = Szene reset
	   (Mobile: Button unten rechts)

	 Ablauf:
	   Charge  -> blau (zieht an) + rot (stoesst ab) in den Haenden
	   Merge   -> Spiral-Konvergenz, Energie-Link, Flash-Frame + Hitstop
	   Grow    -> lila Kern waechst, Blitzboegen, Implosion
	   Launch  -> riesige Kugel radiert alles im Pfad aus (Erosion), Trench,
	              Speed-Lines, FOV-Boost, Camera-Shake
	   Dissolve-> Noise-Erosion statt hartem Fade

	 Hinweis Roblox-Engine (keine Custom-Shader):
	   - ACES: Roblox nutzt eigenes Filmic-Tonemapping, hier + Grading/Kontrast
	   - Chromatic Aberration, Motion Blur, Film-Grain = UI-/Partikel-Approximation
	   - AO/Kontakt-Schatten = Future-Lighting-Shadows + Shadow-Casting-Debris
	=====================================================================
]]

--// SERVICES ----------------------------------------------------------------
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local TweenService     = game:GetService("TweenService")
local Lighting         = game:GetService("Lighting")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

--// CONFIG ------------------------------------------------------------------
local CFG = {
	ArenaOrigin       = Vector3.new(0, 300, 0),
	Key               = Enum.KeyCode.E,
	LoopKey           = Enum.KeyCode.R,
	ResetKey          = Enum.KeyCode.T,

	Blue              = Color3.fromRGB(70, 150, 255),
	BlueCore          = Color3.fromRGB(205, 235, 255),
	Red               = Color3.fromRGB(255, 45, 60),
	RedCore           = Color3.fromRGB(255, 215, 205),
	Purple            = Color3.fromRGB(160, 70, 255),
	PurpleCore        = Color3.fromRGB(245, 228, 255),
	PurpleDark        = Color3.fromRGB(45, 15, 80),

	BaseFOV           = 70,
	ProjectileRange   = 150,
	ProjectileTime    = 1.15,
	ProjectileRadius  = 7,
}

-- Roblox-interne Texturen (immer verfuegbar, keine Asset-IDs noetig)
local TEX = {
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
			warn("[VFX] konnte " .. key .. " nicht setzen: " .. tostring(err))
		end
	end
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
	for _, p in ipairs(points) do
		table.insert(kps, NumberSequenceKeypoint.new(p[1], p[2], p[3] or 0))
	end
	return NumberSequence.new(kps)
end

local function cs(points)
	local kps = {}
	for _, p in ipairs(points) do
		table.insert(kps, ColorSequenceKeypoint.new(p[1], p[2]))
	end
	return ColorSequence.new(kps)
end

local function lerp(a, b, t) return a + (b - a) * t end
local function easeOutCubic(t) return 1 - (1 - t) ^ 3 end
local function easeInOutCubic(t)
	if t < 0.5 then return 4 * t * t * t end
	return 1 - ((-2 * t + 2) ^ 3) / 2
end
local function easeOutBack(t)
	local c1 = 1.70158
	local c3 = c1 + 1
	return 1 + c3 * (t - 1) ^ 3 + c1 * (t - 1) ^ 2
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
	local v = axis:Cross(u).Unit
	return u, v
end

local function tween(inst, t, props, style, dir)
	local tw = TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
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
	while acc < seconds do
		acc += RunService.Heartbeat:Wait() * timeScale
	end
end

RunService.RenderStepped:Connect(function(rawDt)
	local dt = math.min(rawDt, 1 / 20) * timeScale
	local list = {}
	for fn in pairs(updaters) do table.insert(list, fn) end
	for _, fn in ipairs(list) do
		local ok, keep = pcall(fn, dt)
		if not ok then
			warn("[VFX] updater error: " .. tostring(keep))
			updaters[fn] = nil
		elseif keep == false then
			updaters[fn] = nil
		end
	end
end)

--// OBJECT POOL --------------------------------------------------------------
local Pool = {}
Pool.__index = Pool

function Pool.new(factory, reset, prewarm)
	local self = setmetatable({ free = {}, factory = factory, reset = reset }, Pool)
	for _ = 1, prewarm or 0 do table.insert(self.free, factory()) end
	return self
end

function Pool:get()
	return table.remove(self.free) or self.factory()
end

function Pool:release(obj)
	if self.reset then self.reset(obj) end
	table.insert(self.free, obj)
end

--// SCENE ------------------------------------------------------------------
local old = workspace:FindFirstChild("VFX_TestScene")
if old then old:Destroy() end
local scene = create("Folder", { Name = "VFX_TestScene", Parent = workspace })

local allEmitters = {}
local function emitter(parent, props)
	local e = create("ParticleEmitter", props)
	e.Parent = parent
	table.insert(allEmitters, e)
	return e
end

local function noPhys(props)
	props.Anchored = true
	props.CanCollide = false
	props.CanQuery = false
	props.CanTouch = false
	return props
end

-- Boden: Kacheln mit Material-/Roughness-Variation statt einer flachen Platte
local function buildFloor()
	local rng = Random.new(42)
	local TILE, N = 16, 16
	create("Part", {
		Name = "Underlay", Size = Vector3.new(TILE * N + 8, 2, TILE * N + 8),
		CFrame = CFrame.new(O - Vector3.new(0, 1.15, 0)), Material = Enum.Material.Basalt,
		Color = Color3.fromRGB(10, 9, 14), Anchored = true, Parent = scene,
	})
	local mats = { Enum.Material.Slate, Enum.Material.Basalt, Enum.Material.Concrete, Enum.Material.Slate, Enum.Material.Pavement }
	for ix = 0, N - 1 do
		for iz = 0, N - 1 do
			local x = (ix - N / 2 + 0.5) * TILE
			local z = (iz - N / 2 + 0.5) * TILE
			local dy = rng:NextNumber(-0.03, 0.03)
			local shade = rng:NextNumber()
			create("Part", {
				Name = "Tile",
				Size = Vector3.new(TILE - 0.18, 2, TILE - 0.18),
				CFrame = CFrame.new(O + Vector3.new(x, dy - 1, z)) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-0.15, 0.15))),
				Material = mats[rng:NextInteger(1, #mats)],
				Color = Color3.fromRGB(26, 24, 32):Lerp(Color3.fromRGB(44, 41, 52), shade),
				Reflectance = rng:NextNumber(0, 0.07),
				Anchored = true, Parent = scene,
			})
		end
	end
end

local pillars = {}
local function makePillar(pos, height, seed)
	local rng = Random.new(seed)
	local model = create("Model", { Name = "Pillar", Parent = scene })
	local stone = Color3.fromRGB(78, 74, 90):Lerp(Color3.fromRGB(56, 54, 66), rng:NextNumber())
	local entry = { model = model, pos = pos, radius = 2.2, height = height + 3, parts = {}, lights = {}, alive = true, stone = stone }

	local function add(p)
		p.Parent = model
		table.insert(entry.parts, { part = p, transp = p.Transparency, collide = p.CanCollide })
		return p
	end
	local dark = stone:Lerp(Color3.new(0, 0, 0), 0.3)

	add(create("Part", { Name = "Base", Size = Vector3.new(4.4, 1, 4.4), CFrame = CFrame.new(pos + Vector3.new(0, 0.5, 0)), Material = Enum.Material.Basalt, Color = dark, Anchored = true }))
	add(create("Part", { Name = "Plinth", Size = Vector3.new(3.5, 0.6, 3.5), CFrame = CFrame.new(pos + Vector3.new(0, 1.3, 0)) * CFrame.Angles(0, math.rad(45), 0), Material = Enum.Material.Slate, Color = stone, Anchored = true }))
	add(create("Part", {
		Name = "Shaft", Shape = Enum.PartType.Cylinder, Size = Vector3.new(height, 2.6, 2.6),
		CFrame = CFrame.new(pos + Vector3.new(0, 1.6 + height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Material = Enum.Material.Marble, Color = stone, Reflectance = 0.03, Anchored = true,
	}))
	for i = 1, 3 do
		add(create("Part", {
			Name = "Ring", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.25, 2.85, 2.85),
			CFrame = CFrame.new(pos + Vector3.new(0, 1.6 + height * (i / 4), 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Material = Enum.Material.Slate, Color = dark, Anchored = true,
		}))
	end
	add(create("Part", {
		Name = "Capital", Size = Vector3.new(3.7, 0.8, 3.7),
		CFrame = CFrame.new(pos + Vector3.new(0, 2 + height, 0)) * CFrame.Angles(0, math.rad(rng:NextNumber(-8, 8)), 0),
		Material = Enum.Material.Basalt, Color = dark, Anchored = true,
	}))
	if rng:NextNumber() < 0.55 then
		local crystal = add(create("Part", {
			Name = "Crystal", Size = Vector3.new(0.6, 1.4, 0.6),
			CFrame = CFrame.new(pos + Vector3.new(0, 3.4 + height, 0)) * CFrame.Angles(math.rad(45), math.rad(rng:NextNumber(0, 90)), math.rad(45)),
			Material = Enum.Material.Neon, Color = Color3.fromRGB(115, 90, 255), Anchored = true, CastShadow = false,
		}))
		table.insert(entry.lights, create("PointLight", { Color = Color3.fromRGB(120, 100, 255), Brightness = 1.3, Range = 15, Shadows = true, Parent = crystal }))
	end
	table.insert(pillars, entry)
end

local function makeRock(pos, s, seed)
	local rng = Random.new(seed)
	for i = 1, 4 do
		local cls = (i == 1) and "Part" or (rng:NextNumber() < 0.5 and "WedgePart" or "CornerWedgePart")
		create(cls, {
			Size = Vector3.new(rng:NextNumber(0.6, 1.2) * s, rng:NextNumber(0.4, 0.9) * s, rng:NextNumber(0.6, 1.2) * s),
			CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-0.5, 0.5) * s, 0.25 * s, rng:NextNumber(-0.5, 0.5) * s))
				* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.35, 0.35)),
			Material = Enum.Material.Rock,
			Color = Color3.fromRGB(42, 40, 50):Lerp(Color3.fromRGB(70, 66, 80), rng:NextNumber()),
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
		create("Part", {
			Size = Vector3.new(5.8, h, 3), CFrame = cf * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-2, 2))),
			Material = Enum.Material.Cobblestone,
			Color = Color3.fromRGB(38, 36, 46):Lerp(Color3.fromRGB(58, 55, 68), rng:NextNumber()),
			Anchored = true, Parent = scene,
		})
	end
end

local function buildScene()
	buildFloor()
	local rng = Random.new(7)
	local zs = { 22, 2, -18, -38, -58, -80 }
	for zi, z in ipairs(zs) do
		for _, x in ipairs({ -24, -10, 10, 24 }) do
			makePillar(O + Vector3.new(x + rng:NextNumber(-2, 2), 0, z + rng:NextNumber(-3, 3)), rng:NextNumber(10, 16), zi * 100 + x)
		end
	end
	for i, z in ipairs({ 12, -28, -68 }) do
		makePillar(O + Vector3.new(rng:NextNumber(-3, 3), 0, z), rng:NextNumber(11, 15), 900 + i)
	end
	for i = 1, 18 do
		local x = rng:NextNumber(-55, 55)
		local z = rng:NextNumber(-100, 60)
		if math.abs(x) > 8 then makeRock(O + Vector3.new(x, 0, z), rng:NextNumber(1.2, 3.2), 500 + i) end
	end
	makeRuinWall(O + Vector3.new(0, 0, -112), 140, 0, 1)
	makeRuinWall(O + Vector3.new(-70, 0, -20), 150, math.rad(90), 2)
	makeRuinWall(O + Vector3.new(70, 0, -20), 150, math.rad(90), 3)
	makeRuinWall(O + Vector3.new(0, 0, 75), 140, 0, 4)
end

buildScene()

--// ATMOSPHERE: Staub + Bodennebel -------------------------------------------
local dustVol = create("Part", noPhys({ Name = "DustVolume", Size = Vector3.new(120, 18, 140), CFrame = CFrame.new(O + Vector3.new(0, 9, -15)), Transparency = 1, CastShadow = false, Parent = scene }))
local dustEm = emitter(dustVol, {
	Texture = TEX.spark, Rate = 45, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(0.1, 0.5),
	SpreadAngle = Vector2.new(180, 180), Size = ns({ { 0, 0.07, 0.03 }, { 1, 0.1, 0.04 } }),
	Transparency = ns({ { 0, 1 }, { 0.2, 0.45 }, { 0.8, 0.55 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(200, 190, 255) }, { 1, Color3.fromRGB(150, 140, 200) } }),
	LightEmission = 0.4, LightInfluence = 1, Rotation = NumberRange.new(0, 360),
})
local fogVol = create("Part", noPhys({ Name = "GroundFog", Size = Vector3.new(160, 1, 170), CFrame = CFrame.new(O + Vector3.new(0, 1.2, -15)), Transparency = 1, CastShadow = false, Parent = scene }))
emitter(fogVol, {
	Texture = TEX.smoke, Rate = 10, Lifetime = NumberRange.new(10, 14), Speed = NumberRange.new(0.2, 0.7),
	SpreadAngle = Vector2.new(180, 10), Size = ns({ { 0, 10, 3 }, { 1, 18, 4 } }),
	Transparency = ns({ { 0, 1 }, { 0.25, 0.88, 0.04 }, { 0.75, 0.9, 0.04 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(60, 50, 85) }, { 1, Color3.fromRGB(30, 26, 45) } }),
	LightEmission = 0, LightInfluence = 1, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-6, 6),
})

--// LIGHTING + POST ----------------------------------------------------------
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
post.grade = create("ColorCorrectionEffect", { Name = "VFX_Grade", Contrast = 0.14, Saturation = -0.05, Brightness = 0, TintColor = Color3.fromRGB(236, 232, 255), Parent = Lighting })
post.flash = create("ColorCorrectionEffect", { Name = "VFX_Flash", Contrast = 0, Saturation = 0, Brightness = 0, Parent = Lighting })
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

--// SCREEN OVERLAY: Vignette, Grain, CA, Flash, Speed-Lines ------------------
local oldGui = player:WaitForChild("PlayerGui"):FindFirstChild("VFX_Overlay")
if oldGui then oldGui:Destroy() end
local gui = create("ScreenGui", { Name = "VFX_Overlay", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 50, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = player.PlayerGui })

local vignette = create("CanvasGroup", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, GroupTransparency = 0.15, ZIndex = 2, Parent = gui })
local function vigEdge(size, pos, rot)
	local f = create("Frame", { Size = size, Position = pos, BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, Parent = vignette })
	create("UIGradient", { Rotation = rot, Transparency = ns({ { 0, 0.05 }, { 0.5, 0.72 }, { 1, 1 } }), Parent = f })
end
vigEdge(UDim2.fromScale(0.38, 1), UDim2.fromScale(0, 0), 0)
vigEdge(UDim2.fromScale(0.38, 1), UDim2.fromScale(0.62, 0), 180)
vigEdge(UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0), 90)
vigEdge(UDim2.fromScale(1, 0.4), UDim2.fromScale(0, 0.6), -90)

local grainA = create("ImageLabel", { Image = TEX.smoke, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(40, 40), ImageTransparency = 0.955, ImageColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 1, Size = UDim2.fromScale(1.2, 1.2), Position = UDim2.fromScale(-0.1, -0.1), ZIndex = 3, Parent = gui })
local grainB = create("ImageLabel", { Image = TEX.smoke, ScaleType = Enum.ScaleType.Tile, TileSize = UDim2.fromOffset(28, 28), ImageTransparency = 0.93, ImageColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, Size = UDim2.fromScale(1.2, 1.2), Position = UDim2.fromScale(-0.1, -0.1), ZIndex = 3, Parent = gui })

local function caEdge(color, rot)
	local f = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = color, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 4, Parent = gui })
	create("UIGradient", { Rotation = rot, Transparency = ns({ { 0, 0 }, { 0.22, 0.85 }, { 0.5, 1 }, { 1, 1 } }), Parent = f })
	return f
end
local caRed  = caEdge(Color3.fromRGB(255, 30, 60), 0)
local caCyan = caEdge(Color3.fromRGB(40, 200, 255), 180)

local flashFrame = create("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(245, 235, 255), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 6, Parent = gui })

local speedLines = {}
for i = 1, 34 do
	speedLines[i] = create("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(235, 220, 255), BorderSizePixel = 0, Visible = false, ZIndex = 5, Parent = gui })
end

create("TextLabel", {
	Text = "E  Aktivieren     R  Auto-Loop     T  Reset", Font = Enum.Font.GothamMedium, TextSize = 14,
	TextColor3 = Color3.fromRGB(210, 200, 255), TextTransparency = 0.25, BackgroundTransparency = 1,
	Size = UDim2.fromOffset(420, 24), Position = UDim2.new(0, 20, 1, -40), TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 8, Parent = gui,
})
local castButton = create("TextButton", {
	Text = "CAST", Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = Color3.new(1, 1, 1),
	BackgroundColor3 = Color3.fromRGB(90, 40, 170), BackgroundTransparency = 0.25, AutoButtonColor = true,
	Size = UDim2.fromOffset(110, 46), Position = UDim2.new(1, -130, 1, -76), ZIndex = 8, Parent = gui,
})
create("UICorner", { CornerRadius = UDim.new(0, 12), Parent = castButton })
create("UIStroke", { Color = Color3.fromRGB(190, 150, 255), Thickness = 1.5, Transparency = 0.3, Parent = castButton })

local function vignetteTo(v, t) tween(vignette, t, { GroupTransparency = v }) end

--// CAMERA: Shake (Trauma + Noise), FOV, DoF, Speed-Lines, Grain -------------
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
		local ox = math.noise(camT * f, 0.3, 1.7) * 1.0 * s
		local oy = math.noise(camT * f, 5.1, 2.3) * 1.0 * s
		local rx = math.noise(camT * f, 13.3, 6.6) * math.rad(2.2) * s
		local rz = math.noise(camT * f, 9.7, 4.1) * math.rad(4.5) * s
		camera.CFrame = camera.CFrame * CFrame.new(ox, oy, 0) * CFrame.Angles(rx, 0, rz)
	end

	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then post.dof.FocusDistance = (camera.CFrame.Position - root.Position).Magnitude end

	-- Film-Grain (jitternde Noise-Layer)
	grainA.Position = UDim2.new(-0.1, math.random(-20, 20), -0.1, math.random(-20, 20))
	grainB.Position = UDim2.new(-0.1, math.random(-14, 14), -0.1, math.random(-14, 14))

	-- Radiale Speed-Lines (Motion-Blur-Ersatz)
	local vs = camera.ViewportSize
	for _, fr in ipairs(speedLines) do
		if speedIntensity > 0.02 and math.random() < 0.55 then
			local ang = math.random() * math.pi * 2
			local rr = (0.3 + math.random() * 0.35) * math.max(vs.X, vs.Y)
			local len = (0.08 + math.random() * 0.24) * vs.Y * speedIntensity
			fr.Visible = true
			fr.Size = UDim2.fromOffset(math.random(1, 3), len)
			fr.Position = UDim2.fromOffset(vs.X / 2 + math.cos(ang) * rr, vs.Y / 2 + math.sin(ang) * rr)
			fr.Rotation = math.deg(ang) + 90
			fr.BackgroundTransparency = 1 - (0.2 + math.random() * 0.35) * speedIntensity
		else
			fr.Visible = false
		end
	end
end)

--// HIT FEEDBACK: Flash, CA, Hitstop -----------------------------------------
local function chroma(strength)
	caRed.BackgroundTransparency = 1 - 0.55 * strength
	caCyan.BackgroundTransparency = 1 - 0.55 * strength
	caRed.Position = UDim2.fromOffset(-10 * strength, 0)
	caCyan.Position = UDim2.fromOffset(10 * strength, 0)
	tween(caRed, 0.35, { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 0) })
	tween(caCyan, 0.35, { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 0) })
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

--// GLOBAL FX EMITTER (eine Instanz, per Emit() an beliebiger Position) -------
local fxPart = create("Part", noPhys({ Name = "FXEmitter", Size = Vector3.one * 0.2, Transparency = 1, CastShadow = false, CFrame = CFrame.new(O), Parent = scene }))
local fxAtt = create("Attachment", { Parent = fxPart })
local FX = {}
FX.streaks = emitter(fxAtt, {
	Texture = TEX.spark, Rate = 0, Lifetime = NumberRange.new(0.35, 0.8), Speed = NumberRange.new(25, 58),
	SpreadAngle = Vector2.new(180, 180), Drag = 3.2, Acceleration = Vector3.new(0, -55, 0),
	Orientation = Enum.ParticleOrientation.VelocityParallel, Size = ns({ { 0, 0.18, 0.05 }, { 1, 0 } }),
	Squash = ns({ { 0, 2.5 }, { 1, 1.4 } }), Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.3, CFG.PurpleCore }, { 1, CFG.Purple } }),
	Transparency = ns({ { 0, 0 }, { 0.8, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5, ZOffset = 1,
})
FX.embers = emitter(fxAtt, {
	Texture = TEX.spark, Rate = 0, Lifetime = NumberRange.new(0.8, 1.8), Speed = NumberRange.new(4, 14),
	SpreadAngle = Vector2.new(180, 180), Drag = 1.6, Acceleration = Vector3.new(0, 5, 0),
	Size = ns({ { 0, 0.14, 0.06 }, { 1, 0 } }), Color = cs({ { 0, CFG.PurpleCore }, { 0.5, CFG.Purple }, { 1, Color3.fromRGB(255, 80, 160) } }),
	Transparency = ns({ { 0, 0 }, { 0.7, 0.3, 0.2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
	Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-200, 200),
})
FX.smoke = emitter(fxAtt, {
	Texture = TEX.smoke, Rate = 0, Lifetime = NumberRange.new(1.2, 2.2), Speed = NumberRange.new(3, 10),
	SpreadAngle = Vector2.new(180, 180), Drag = 2, Acceleration = Vector3.new(0, 3, 0),
	Size = ns({ { 0, 2, 0.6 }, { 1, 7.5, 1.5 } }), Transparency = ns({ { 0, 1 }, { 0.08, 0.55, 0.15 }, { 0.5, 0.72, 0.15 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(60, 30, 95) }, { 1, Color3.fromRGB(16, 12, 24) } }),
	LightEmission = 0.15, LightInfluence = 0.6, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-40, 40),
})
FX.flare = emitter(fxAtt, {
	Texture = TEX.core, Rate = 0, Lifetime = NumberRange.new(0.18, 0.26), Speed = NumberRange.new(0),
	Size = ns({ { 0, 6 }, { 1, 15 } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }), Color = cs({ { 0, CFG.PurpleCore }, { 1, CFG.Purple } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 6, ZOffset = 2, Rotation = NumberRange.new(0, 360),
})
FX.implode = emitter(fxAtt, {
	Texture = TEX.implode, Rate = 0, Lifetime = NumberRange.new(0.5, 0.6), Speed = NumberRange.new(0),
	Size = ns({ { 0, 16 }, { 1, 2 } }), Transparency = ns({ { 0, 1 }, { 0.3, 0.15 }, { 1, 1 } }), Color = cs({ { 0, CFG.Purple }, { 1, CFG.PurpleCore } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-90, 90),
})
FX.shockBig = emitter(fxAtt, {
	Texture = TEX.shock, Rate = 0, Lifetime = NumberRange.new(0.7), Speed = NumberRange.new(0.01),
	EmissionDirection = Enum.NormalId.Top, Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
	Size = ns({ { 0, 2 }, { 1, 48 } }), Transparency = ns({ { 0, 0.05 }, { 0.6, 0.6 }, { 1, 1 } }),
	Color = cs({ { 0, CFG.PurpleCore }, { 1, CFG.Purple } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
	Rotation = NumberRange.new(0, 360),
})
FX.dust = emitter(fxAtt, {
	Texture = TEX.smoke, Rate = 0, Lifetime = NumberRange.new(0.8, 1.6), Speed = NumberRange.new(6, 16),
	EmissionDirection = Enum.NormalId.Top, SpreadAngle = Vector2.new(80, 80), Drag = 3, Acceleration = Vector3.new(0, -2, 0),
	Size = ns({ { 0, 1.2, 0.4 }, { 1, 4.5, 1 } }), Transparency = ns({ { 0, 1 }, { 0.1, 0.55, 0.15 }, { 1, 1 } }),
	Color = cs({ { 0, Color3.fromRGB(70, 62, 85) }, { 1, Color3.fromRGB(35, 32, 42) } }),
	LightEmission = 0, LightInfluence = 1, Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-30, 30),
})

local function fxAt(pos, name, n)
	fxAtt.WorldPosition = pos
	FX[name]:Emit(n)
end

--// POOLS: Distortion, Debris, Trench ---------------------------------------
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

local debrisPool = Pool.new(function()
	return create("Part", {
		Name = "Debris", Size = Vector3.one, Material = Enum.Material.Basalt, Anchored = true, CanCollide = false,
		CanQuery = false, CanTouch = false, CastShadow = true, Transparency = 1, CFrame = PARK, Parent = scene,
	})
end, function(p)
	p.AssemblyLinearVelocity = Vector3.zero
	p.AssemblyAngularVelocity = Vector3.zero
	p.Anchored = true
	p.CanCollide = false
	p.Transparency = 1
	p.Material = Enum.Material.Basalt
	p.CFrame = PARK
end, 80)

local trenchPool = Pool.new(function()
	return {
		dark = create("Part", noPhys({ Name = "Trench", Material = Enum.Material.Basalt, Color = Color3.fromRGB(12, 8, 18), Size = Vector3.new(1, 0.08, 1), Transparency = 1, CFrame = PARK, Parent = scene })),
		glow = create("Part", noPhys({ Name = "TrenchGlow", Material = Enum.Material.Neon, Color = CFG.Purple, Size = Vector3.new(1, 0.1, 1), Transparency = 1, CastShadow = false, CFrame = PARK, Parent = scene })),
	}
end, function(o)
	o.dark.CFrame = PARK; o.glow.CFrame = PARK
	o.dark.Transparency = 1; o.glow.Transparency = 1
end, 2)
local activeTrenches = {}

--// ORB ---------------------------------------------------------------------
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
	self.folder = create("Folder", { Name = def.name, Parent = scene })
	self.layers = {}

	local function layer(name, factor, mat, color, transp, spin, isCore)
		local p = create("Part", noPhys({ Name = name, Shape = Enum.PartType.Ball, Size = Vector3.one, Material = mat, Color = color, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = self.folder }))
		table.insert(self.layers, { part = p, factor = factor, transp = transp, spin = spin, isCore = isCore })
		return p
	end
	self.core = layer("Core", 0.9, Enum.Material.Neon, def.core, 0, Vector3.zero, true)
	layer("Halo", 1.35, Enum.Material.Neon, def.main, 0.6, Vector3.zero, true)
	layer("Shell", 1.9, Enum.Material.ForceField, def.main, 0, Vector3.new(1.3, 2.1, 0.4), false)
	layer("ShellB", 2.25, Enum.Material.ForceField, def.accentA, 0.1, Vector3.new(-1.7, 0.6, 1.1), false)
	if def.accentB then layer("ShellC", 2.1, Enum.Material.ForceField, def.accentB, 0.1, Vector3.new(0.8, -1.9, -0.7), false) end

	self.emitShell = create("Part", noPhys({ Name = "EmitShell", Shape = Enum.PartType.Ball, Size = Vector3.one, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = self.folder }))
	self.att = create("Attachment", { Name = "Center", Parent = self.core })
	self.light = create("PointLight", { Color = def.main, Brightness = 0, Range = 12, Shadows = true, Parent = self.core })

	self.flow = emitter(self.emitShell, {
		Shape = Enum.ParticleEmitterShape.Sphere, ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		ShapeInOut = def.inward and Enum.ParticleEmitterShapeInOut.Inward or Enum.ParticleEmitterShapeInOut.Outward,
		Texture = TEX.spark, Orientation = Enum.ParticleOrientation.VelocityParallel, Rate = def.flowRate or 70, Enabled = false,
		Lifetime = NumberRange.new(0.32, 0.48), Drag = def.inward and 0 or 5,
		Color = cs({ { 0, def.core }, { 0.5, def.main }, { 1, def.main } }), Transparency = ns({ { 0, 0.2 }, { 0.7, 0.3 }, { 1, 1 } }),
		Squash = ns({ { 0, 2 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3, ZOffset = 0.2,
	})
	self.wisp = emitter(self.att, {
		Texture = TEX.smoke, Rate = 42, Enabled = false, Lifetime = NumberRange.new(0.45, 0.85),
		SpreadAngle = Vector2.new(180, 180), Rotation = NumberRange.new(0, 360), RotSpeed = NumberRange.new(-140, 140),
		Color = cs({ { 0, def.core }, { 0.35, def.main }, { 1, def.main:Lerp(Color3.new(0, 0, 0), 0.6) } }),
		-- Erosion-Kurve: schnelles Einblenden, verrauschtes Halten, weiches Ausfressen
		Transparency = ns({ { 0, 1 }, { 0.12, 0.35, 0.15 }, { 0.55, 0.55, 0.25 }, { 0.85, 0.85, 0.1 }, { 1, 1 } }),
		LightEmission = 1, LightInfluence = 0, Brightness = 2,
	})
	self.flare = emitter(self.att, {
		Texture = TEX.core, Rate = 18, Enabled = false, Lifetime = NumberRange.new(0.15, 0.25), Speed = NumberRange.new(0),
		LockedToPart = true, Rotation = NumberRange.new(0, 360), Transparency = ns({ { 0, 0.35 }, { 1, 1 } }),
		Color = cs({ { 0, def.core }, { 1, def.main } }), LightEmission = 1, LightInfluence = 0, Brightness = 3, ZOffset = 1,
	})
	self.sparks = emitter(self.att, {
		Texture = TEX.spark, Rate = 0, Lifetime = NumberRange.new(0.3, 0.65), SpreadAngle = Vector2.new(180, 180),
		Drag = 2.5, Acceleration = Vector3.new(0, -35, 0), Orientation = Enum.ParticleOrientation.VelocityParallel,
		Squash = ns({ { 0, 2.2 }, { 1, 1 } }), Color = cs({ { 0, def.core }, { 1, def.main } }),
		Transparency = ns({ { 0, 0 }, { 1, 1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 4,
	})

	-- Orbiter mit Ribbon-Trails
	self.orbiters = {}
	local rng = Random.new(def.seed)
	for i = 1, def.orbiters or 3 do
		local col = def.orbColors[(i - 1) % #def.orbColors + 1]
		local p = create("Part", noPhys({ Name = "Orbiter", Shape = Enum.PartType.Ball, Size = Vector3.one * 0.12, Material = Enum.Material.Neon, Color = col, Transparency = 1, CastShadow = false, CFrame = PARK, Parent = self.folder }))
		local a0 = create("Attachment", { Parent = p })
		local a1 = create("Attachment", { Parent = p })
		local tr = create("Trail", {
			Attachment0 = a0, Attachment1 = a1, Lifetime = 0.22, Enabled = false, FaceCamera = true, MinLength = 0.02,
			Color = cs({ { 0, Color3.new(1, 1, 1) }, { 0.25, col }, { 1, col } }), Transparency = ns({ { 0, 0 }, { 1, 1 } }),
			WidthScale = ns({ { 0, 1 }, { 1, 0 } }), LightEmission = 1, LightInfluence = 0, Brightness = 3,
			Parent = p,
		})
		local axis = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1))
		if axis.Magnitude < 0.1 then axis = Vector3.yAxis end
		local u, v = basis(axis.Unit)
		table.insert(self.orbiters, {
			part = p, a0 = a0, a1 = a1, trail = tr, u = u, v = v, on = false,
			theta = rng:NextNumber(0, math.pi * 2), speed = rng:NextNumber(6, 10) * (rng:NextNumber() < 0.5 and -1 or 1),
			dist = rng:NextNumber(1.2, 1.55), w = 0.12,
		})
	end
	return self
end

function Orb:applyEmitterScale(r)
	local def = self.def
	self.flow.Size = ns({ { 0, 0.06 * r }, { 0.35, 0.2 * r }, { 1, 0 } })
	self.flow.Speed = def.inward and NumberRange.new(6 * r, 8 * r) or NumberRange.new(7 * r, 12 * r)
	self.wisp.Size = ns({ { 0, 0.7 * r, 0.15 * r }, { 1, 2.1 * r, 0.5 * r } })
	self.wisp.Speed = NumberRange.new(0.4 * r, 1.4 * r)
	self.flare.Size = ns({ { 0, 2.6 * r }, { 1, 3.4 * r } })
	self.sparks.Size = ns({ { 0, 0.08 + 0.06 * r, 0.03 }, { 1, 0 } })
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
	local pulse = 1 + 0.05 * math.sin(t * 23) + 0.05 * math.noise(t * 6, seed, 0.5)
	local r = self.radius * pulse
	local cf = self.cf
	local pop = a ^ 0.4

	for _, L in ipairs(self.layers) do
		local mul = L.isCore and (1 - 0.9 * d) or (1 + 0.55 * d)
		L.part.Size = Vector3.one * math.max(0.05, L.factor * r * pop * mul)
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
	self.wisp.Enabled = on
	self.flare.Enabled = on and d < 0.5
	self.light.Brightness = a * self.def.lightBrightness * (0.85 + 0.15 * math.sin(t * 31))

	-- prozedurales Noise-Feld fuer die Wisps
	self.wisp.Acceleration = Vector3.new(
		math.noise(t * 1.3, 1, seed),
		math.noise(t * 1.3, 2, seed) + 0.4,
		math.noise(t * 1.3, 3, seed)
	) * 6 * self.radius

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
	end
end

local blue = Orb.new({
	name = "OrbBlue", radius = 0.55, main = CFG.Blue, core = CFG.BlueCore, accentA = Color3.fromRGB(40, 90, 255),
	inward = true, flowRate = 80, orbiters = 3, orbColors = { CFG.BlueCore, CFG.Blue }, lightBrightness = 5, seed = 11,
})
local red = Orb.new({
	name = "OrbRed", radius = 0.55, main = CFG.Red, core = CFG.RedCore, accentA = Color3.fromRGB(255, 100, 40),
	inward = false, flowRate = 70, orbiters = 3, orbColors = { CFG.RedCore, CFG.Red }, lightBrightness = 5, seed = 23,
})
local purple = Orb.new({
	name = "OrbPurple", radius = 1, main = CFG.Purple, core = CFG.PurpleCore,
	accentA = Color3.fromRGB(90, 110, 255), accentB = Color3.fromRGB(255, 60, 120),
	inward = true, flowRate = 110, orbiters = 6, orbColors = { CFG.Blue, CFG.Red, CFG.PurpleCore }, lightBrightness = 9, seed = 37,
})
local orbs = { blue, red, purple }

addUpdater(function(dt)
	for _, o in ipairs(orbs) do o:update(dt) end
	return true
end)

-- Energie-Link zwischen blau und rot (Merge-Phase)
local linkBeam = create("Beam", {
	Attachment0 = blue.att, Attachment1 = red.att, Enabled = false, Segments = 24, FaceCamera = true,
	Width0 = 0.3, Width1 = 0.3, Color = cs({ { 0, CFG.Blue }, { 0.5, CFG.PurpleCore }, { 1, CFG.Red } }),
	Transparency = ns({ { 0, 0.1 }, { 0.5, 0 }, { 1, 0.1 } }), LightEmission = 1, LightInfluence = 0, Brightness = 4,
	Parent = blue.core,
})

-- Blitzboegen um die lila Kugel
local arcs = {}
for i = 1, 5 do
	local a0 = create("Attachment", { Parent = purple.core })
	local a1 = create("Attachment", { Parent = purple.core })
	local b = create("Beam", {
		Attachment0 = a0, Attachment1 = a1, Enabled = false, Segments = 14, FaceCamera = true,
		Color = cs({ { 0, CFG.PurpleCore }, { 0.5, i % 2 == 0 and CFG.Blue or CFG.Red }, { 1, CFG.PurpleCore } }),
		Transparency = ns({ { 0, 0.3 }, { 0.5, 0 }, { 1, 0.3 } }), LightEmission = 1, LightInfluence = 0, Brightness = 5,
		Parent = purple.core,
	})
	arcs[i] = { a0 = a0, a1 = a1, beam = b }
end

-- Ribbon-Trail der Projektil-Kugel
local pTA0 = create("Attachment", { Parent = purple.core })
local pTA1 = create("Attachment", { Parent = purple.core })
local purpleTrail = create("Trail", {
	Attachment0 = pTA0, Attachment1 = pTA1, Enabled = false, Lifetime = 0.4, FaceCamera = true, MinLength = 0.05,
	Color = cs({ { 0, CFG.PurpleCore }, { 0.3, CFG.Purple }, { 1, CFG.PurpleDark } }),
	Transparency = ns({ { 0, 0.15 }, { 0.6, 0.6 }, { 1, 1 } }), WidthScale = ns({ { 0, 1 }, { 1, 0.3 } }),
	LightEmission = 1, LightInfluence = 0, Brightness = 3, Parent = purple.core,
})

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
				arc.beam.Width0 = 0.04 + math.random() * 0.06 * r
				arc.beam.Width1 = 0.02 + math.random() * 0.04 * r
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
	end
	return true
end)

local function fadeOrb(orb, target, dur)
	if dur <= 0 then orb.alpha = target return end
	local from = orb.alpha
	animate(dur, function(a) orb.alpha = lerp(from, target, easeOutCubic(a)) end)
end

--// RIM LIGHT + HIGHLIGHT (Fresnel-Kante) ------------------------------------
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
		local pos = root.Position + away * 5 + Vector3.new(0, 3.5, 0)
		rimPart.CFrame = CFrame.lookAt(pos, root.Position + Vector3.new(0, 1, 0))
	end
	return true
end)

--// CHARACTER RIG + POSES (prozedural, R15) ----------------------------------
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
	charge = { r = CFrame.Angles(math.rad(75), 0, math.rad(38)),  l = CFrame.Angles(math.rad(75), 0, math.rad(-38)), w = CFrame.Angles(0, 0, 0) },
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

--// PILLAR ERASE (Erosion + Funken-Physik) -----------------------------------
local function erasePillar(pl, orbPos, dir)
	if not pl.alive then return end
	pl.alive = false
	for _, e in ipairs(pl.parts) do
		e.part.Transparency = 1
		e.part.CanCollide = false
	end
	for _, l in ipairs(pl.lights) do l.Enabled = false end

	local center = pl.pos + Vector3.new(0, pl.height * 0.5, 0)
	fxAt(center, "streaks", 35)
	fxAt(center, "embers", 25)
	fxAt(center, "smoke", 6)

	for _ = 1, 22 do
		local d = debrisPool:get()
		local s = 0.5 + math.random() * 1.1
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

		local delayT = 0.05 + math.random() * 0.5
		local life = 0.9 + math.random() * 1.0
		task.delay(delayT, function()
			animate(life, function(a)
				local glow = math.min(1, a * 2.2)
				d.Color = pl.stone:Lerp(CFG.Purple, glow):Lerp(CFG.PurpleCore, math.max(0, a * 2 - 1))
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
			end
			for _, l in ipairs(pl.lights) do l.Enabled = true end
		end
	end
	for _, tr in ipairs(activeTrenches) do trenchPool:release(tr) end
	table.clear(activeTrenches)
end

--// THE CAST ----------------------------------------------------------------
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
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.JumpHeight = 0
	hum.AutoRotate = false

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

	local phase = "hold"
	local mergeA = 0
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
	animate(0.6, function(a)
		mergeA = a
		trauma = math.max(trauma, 0.25 + 0.3 * a)
		fovTarget = lerp(-7, -12, a)
		linkBeam.Width0 = 0.15 + 0.35 * a
		linkBeam.Width1 = linkBeam.Width0
	end)
	scaledWait(0.6)
	phase = "done"
	linkBeam.Enabled = false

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
	root.AssemblyLinearVelocity = -flat * 28
	purpleTrail.Enabled = true
	purpleTrail:Clear()

	local trench = trenchPool:get()
	table.insert(activeTrenches, trench)
	trench.dark.Transparency = 0
	trench.glow.Transparency = 0.15

	local acc = 0
	animate(CFG.ProjectileTime, function(a, dt)
		local dist = CFG.ProjectileRange * (0.65 * a + 0.35 * a * a)
		local grow = easeOutCubic(math.clamp(a / 0.18, 0, 1))
		purple.radius = lerp(2.0, Rmax, grow)
		local pos = S + flat * dist
		pos = Vector3.new(pos.X, lerp(S.Y, endY, grow), pos.Z)
		purple.cf = CFrame.lookAt(pos, pos + flat)

		local startG = Vector3.new(S.X, FLOOR_Y + 0.06, S.Z) + flat * 2
		local endG = Vector3.new(pos.X, FLOOR_Y + 0.06, pos.Z)
		local len = math.max(0.1, (endG - startG):Dot(flat))
		local mid = startG + flat * (len / 2)
		local w = purple.radius * 1.5
		trench.dark.Size = Vector3.new(w, 0.08, len)
		trench.dark.CFrame = CFrame.lookAt(mid, mid + flat)
		trench.glow.Size = Vector3.new(w * 0.3, 0.1, len)
		trench.glow.CFrame = trench.dark.CFrame + Vector3.new(0, 0.02, 0)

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
			fxAt(g, "embers", 4)
		end
		trauma = math.max(trauma, 0.45 * (1 - a) + 0.15)
		speedIntensity = 1 - a * 0.6
	end)
	scaledWait(CFG.ProjectileTime)

	------------------------------------------------------------ 6. DISSOLVE
	local endPos = purple.cf.Position
	speedIntensity = 0
	purpleTrail.Enabled = false
	distortionSphere(endPos, Rmax * 1.5, Rmax * 5, 0.75)
	fxAt(Vector3.new(endPos.X, FLOOR_Y + 0.15, endPos.Z), "shockBig", 1)
	fxAt(endPos, "streaks", 60)
	fxAt(endPos, "smoke", 18)
	purple.wisp:Emit(30)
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
	tween(trench.glow, 2.5, { Transparency = 1 })

	setMood("idle", 1.2)
	fovTarget = 0
	vignetteTo(0.15, 1)
	tween(post.dof, 0.8, { FarIntensity = 0.22 })
	setPose(rig, "rest", 0.5)
	if highlight then tween(highlight, 0.8, { OutlineTransparency = 0.75, OutlineColor = Color3.fromRGB(150, 130, 255) }) end
	tween(rimLight, 0.8, { Brightness = 2, Color = Color3.fromRGB(140, 120, 255) })

	scaledWait(0.6)
	hum.WalkSpeed = saved.ws
	hum.JumpPower = saved.jp
	hum.JumpHeight = saved.jh
	hum.AutoRotate = saved.ar
	casting = false
end

--// CHARACTER SETUP -----------------------------------------------------------
local function onCharacter(char)
	local root = char:WaitForChild("HumanoidRootPart", 10)
	if not root then return end
	task.wait(0.1)
	root.CFrame = CFrame.new(O + Vector3.new(0, 4, 45))
	if highlight then highlight:Destroy() end
	highlight = create("Highlight", {
		Adornee = char, FillTransparency = 1, FillColor = CFG.Purple,
		OutlineColor = Color3.fromRGB(150, 130, 255), OutlineTransparency = 0.75,
		DepthMode = Enum.HighlightDepthMode.Occluded, Parent = char,
	})
	casting = false
end

if player.Character then task.spawn(onCharacter, player.Character) end
player.CharacterAdded:Connect(onCharacter)

--// INPUT ---------------------------------------------------------------------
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

--[[
    Aether v3.1 - ESP + Aimbot (Roblox, executor com Drawing API)
    Players + NPCs (Models com Humanoid). Aimbot por override da Camera.

    Menu:   RightShift abre/fecha
            Tab / PageUp / PageDown trocam de aba (ou clique na aba)
            Setas CIMA/BAIXO escolhem, ESQUERDA/DIREITA mudam, ENTER ativa
            Mouse: clique nas linhas, clique na barra do slider, arraste pelo titulo
    Unload: End
    Aimbot: segure o botao direito do mouse (modo Hold)
]]

--!nocheck

local ENV = (function()
    local ok, e = pcall(function() return getgenv() end)
    if ok and type(e) == "table" then return e end
    return _G
end)()

-- descarrega instancia anterior
if type(ENV.Aether) == "table" and type(ENV.Aether.Unload) == "function" then
    pcall(ENV.Aether.Unload)
end

if not Drawing then
    warn("[Aether] Drawing API indisponivel neste executor.")
    return
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

local VIM = nil
pcall(function() VIM = game:GetService("VirtualInputManager") end)

local mmr = nil -- mousemoverel do executor (se existir)
do
    local ok, f = pcall(function() return mousemoverel end)
    if ok and type(f) == "function" then mmr = f end
    if not mmr then
        local ok2, f2 = pcall(function() return ENV.mousemoverel end)
        if ok2 and type(f2) == "function" then mmr = f2 end
    end
end

--------------------------------------------------------------------
-- CONFIG
--------------------------------------------------------------------

local S = {
    General = {
        MenuKey = "RightShift",
        UnloadKey = "End",
        Debug = false,
    },
    ESP = {
        Enabled = true,
        MaxDistance = 1500,
        Box = true,
        Name = true,
        Distance = true,
        Health = true,
        Tracer = true,
        HeadDot = true,
        NPCs = true,
        TeamCheck = false,
        HideBehindWalls = false,
        PlayerColor = Color3.fromRGB(255, 60, 60),
        NPCColor = Color3.fromRGB(60, 255, 60),
        TargetColor = Color3.fromRGB(255, 255, 255),
    },
    Aimbot = {
        Enabled = true,
        Method = mmr and "Mouse" or "Camera", -- Camera / Mouse / Cursor
        MouseGain = 0.2,        -- metodo Mouse: forca por frame (ajuste se oscilar ou ficar lento)
        Mode = "Hold",          -- Hold / Toggle / Always
        Key = "MouseButton2",
        FOV = 200,              -- pixels
        ShowFOV = true,
        Hitbox = "Head",        -- Head / Torso / Root
        Smoothing = 5,          -- 1 = instantaneo, maior = mais suave
        MaxDistance = 1500,
        TeamCheck = false,
        WallCheck = false,
        Prediction = false,
        PredictTime = 0.08,
        AutoFire = false,
        AutoFireRate = 0.12,
    },
}

local E, A = S.ESP, S.Aimbot

--------------------------------------------------------------------
-- DRAWING / CONEXOES
--------------------------------------------------------------------

local unloaded = false
local ALL = {}           -- set de drawings vivos
local CONNS = {}

local function newDraw(class, props)
    local ok, obj = pcall(function() return Drawing.new(class) end)
    if not ok or not obj then return nil end
    ALL[obj] = true
    for k, v in pairs(props) do
        pcall(function() obj[k] = v end)
    end
    return obj
end

local function killDraw(obj)
    if not obj then return end
    ALL[obj] = nil
    local ok = pcall(function() obj:Remove() end)
    if not ok then pcall(function() obj:Destroy() end) end
end

local function setVis(obj, v)
    if obj then obj.Visible = v end
end

local function connect(signal, fn)
    local ok, c = pcall(function() return signal:Connect(fn) end)
    if ok and c then CONNS[#CONNS + 1] = c end
    return c
end

--------------------------------------------------------------------
-- UTILS
--------------------------------------------------------------------

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local function isMouseName(name)
    return string.sub(name, 1, 11) == "MouseButton"
end

local function isDown(name)
    local ok, res = pcall(function()
        if isMouseName(name) then
            return UIS:IsMouseButtonPressed(Enum.UserInputType[name])
        end
        return UIS:IsKeyDown(Enum.KeyCode[name])
    end)
    return ok and res == true
end

local function inputMatches(input, name)
    local ok, res = pcall(function()
        if isMouseName(name) then
            return input.UserInputType == Enum.UserInputType[name]
        end
        return input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode[name]
    end)
    return ok and res == true
end

local function sameTeam(player)
    if not player or not LocalPlayer then return false end
    local ok, res = pcall(function()
        return LocalPlayer.Team ~= nil and player.Team == LocalPlayer.Team
    end)
    return ok and res == true
end

local function getHumanoid(model)
    local hum = model:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health > 0 then return hum end
    return nil
end

local function getRoot(model)
    return model:FindFirstChild("HumanoidRootPart")
        or model.PrimaryPart
        or model:FindFirstChild("Head")
        or model:FindFirstChildWhichIsA("BasePart")
end

local function getAimPart(model)
    local part
    if A.Hitbox == "Head" then
        part = model:FindFirstChild("Head")
    elseif A.Hitbox == "Torso" then
        part = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
    end
    return part or getRoot(model)
end

local function isVisible(cam, pos, model)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local ex = {}
    if LocalPlayer and LocalPlayer.Character then ex[#ex + 1] = LocalPlayer.Character end
    params.FilterDescendantsInstances = ex
    local origin = cam.CFrame.Position
    local r = Workspace:Raycast(origin, pos - origin, params)
    if not r then return true end
    return r.Instance:IsDescendantOf(model)
end

local function safeVisible(cam, pos, model)
    local ok, v = pcall(isVisible, cam, pos, model)
    if not ok then return true end
    return v
end

--------------------------------------------------------------------
-- ENTIDADES
--------------------------------------------------------------------

local entities = {}       -- [model] = { model, player, d, why }
local aimTarget = nil     -- model atualmente mirado

local function makeEntityDrawings()
    local d = {}
    d.boxOut = newDraw("Square", { Visible = false, Filled = false, Thickness = 3, Color = BLACK, Transparency = 1 })
    d.box = newDraw("Square", { Visible = false, Filled = false, Thickness = 1, Color = WHITE, Transparency = 1 })
    d.name = newDraw("Text", { Visible = false, Size = 14, Center = true, Outline = true, Color = WHITE, Transparency = 1 })
    d.dist = newDraw("Text", { Visible = false, Size = 13, Center = true, Outline = true, Color = WHITE, Transparency = 1 })
    d.hpBg = newDraw("Square", { Visible = false, Filled = true, Color = BLACK, Transparency = 0.6 })
    d.hp = newDraw("Square", { Visible = false, Filled = true, Color = WHITE, Transparency = 1 })
    d.tracer = newDraw("Line", { Visible = false, Thickness = 1, Color = WHITE, Transparency = 0.7 })
    d.head = newDraw("Circle", { Visible = false, Filled = true, Radius = 3, NumSides = 12, Color = WHITE, Transparency = 1 })
    return d
end

local function hideEntity(e)
    if not e.d then return end
    for _, o in pairs(e.d) do o.Visible = false end
end

local function removeEntity(model)
    local e = entities[model]
    if not e then return end
    if e.d then
        for _, o in pairs(e.d) do killDraw(o) end
    end
    entities[model] = nil
end

local function addEntity(model, player)
    if entities[model] then return end
    entities[model] = { model = model, player = player, d = nil, why = "novo" }
end

local function scanContainer(container, depth)
    for _, obj in ipairs(container:GetChildren()) do
        if obj:IsA("Model") then
            if obj ~= (LocalPlayer and LocalPlayer.Character)
                and not Players:GetPlayerFromCharacter(obj)
                and obj:FindFirstChildOfClass("Humanoid") then
                addEntity(obj, nil)
            end
        elseif depth > 0 and (obj:IsA("Folder") or obj:IsA("Model")) then
            scanContainer(obj, depth - 1)
        end
    end
end

local function refreshEntities()
    -- players
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character then
            addEntity(p.Character, p)
        end
    end
    -- npcs
    if E.NPCs then
        scanContainer(Workspace, 1)
    end
    -- limpeza
    for model, e in pairs(entities) do
        local drop = (not model.Parent) or (not model:IsDescendantOf(Workspace))
        if not drop and (not E.NPCs) and e.player == nil then drop = true end
        if not drop and e.player and e.player.Parent == nil then drop = true end
        if not drop and e.player and e.player.Character ~= model then drop = true end
        if drop then removeEntity(model) end
    end
end

--------------------------------------------------------------------
-- ESP
--------------------------------------------------------------------

local visibleCount = 0

local function updateEntity(e, cam, vp)
    local model = e.model
    local hum = getHumanoid(model)
    if not hum then e.why = "morto/sem humanoid"; hideEntity(e); return end
    local root = getRoot(model)
    if not root then e.why = "sem parte raiz"; hideEntity(e); return end

    local dist = (root.Position - cam.CFrame.Position).Magnitude
    if dist > E.MaxDistance then e.why = "distancia"; hideEntity(e); return end
    if E.TeamCheck and e.player and sameTeam(e.player) then e.why = "mesmo time"; hideEntity(e); return end
    if E.HideBehindWalls and not safeVisible(cam, root.Position, model) then
        e.why = "atras de parede"; hideEntity(e); return
    end

    local okBB, cf, size = pcall(function() return model:GetBoundingBox() end)
    if not okBB or not cf or not size then e.why = "sem bounding box"; hideEntity(e); return end

    local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
    local behind = false
    local half = size / 2
    for ix = -1, 1, 2 do
        for iy = -1, 1, 2 do
            for iz = -1, 1, 2 do
                local wp = cf:PointToWorldSpace(Vector3.new(half.X * ix, half.Y * iy, half.Z * iz))
                local sp = cam:WorldToViewportPoint(wp)
                if sp.Z <= 0 then
                    behind = true
                else
                    if sp.X < minX then minX = sp.X end
                    if sp.X > maxX then maxX = sp.X end
                    if sp.Y < minY then minY = sp.Y end
                    if sp.Y > maxY then maxY = sp.Y end
                end
            end
        end
    end
    if behind then e.why = "atras da camera"; hideEntity(e); return end

    local w, h = maxX - minX, maxY - minY
    if w < 2 or h < 2 then e.why = "muito pequeno"; hideEntity(e); return end
    if maxX < 0 or maxY < 0 or minX > vp.X or minY > vp.Y then e.why = "fora da tela"; hideEntity(e); return end

    if not e.d then e.d = makeEntityDrawings() end
    local d = e.d

    local color
    if aimTarget == model then
        color = E.TargetColor
    elseif e.player then
        color = E.PlayerColor
    else
        color = E.NPCColor
    end

    local cx = (minX + maxX) / 2

    -- caixa
    if E.Box then
        d.boxOut.Position = Vector2.new(minX, minY); d.boxOut.Size = Vector2.new(w, h); d.boxOut.Visible = true
        d.box.Position = Vector2.new(minX, minY); d.box.Size = Vector2.new(w, h); d.box.Color = color; d.box.Visible = true
    else
        d.boxOut.Visible = false; d.box.Visible = false
    end

    -- nome / distancia
    if E.Name then
        d.name.Text = (e.player and e.player.DisplayName) or model.Name
        d.name.Color = color
        d.name.Position = Vector2.new(cx, minY - 17)
        d.name.Visible = true
    else
        d.name.Visible = false
    end
    if E.Distance then
        d.dist.Text = string.format("%d m", math.floor(dist + 0.5))
        d.dist.Color = color
        d.dist.Position = Vector2.new(cx, maxY + 2)
        d.dist.Visible = true
    else
        d.dist.Visible = false
    end

    -- vida
    if E.Health and h >= 8 then
        local mh = hum.MaxHealth
        if mh <= 0 then mh = 100 end
        local ratio = math.clamp(hum.Health / mh, 0, 1)
        local bx = minX - 6
        d.hpBg.Position = Vector2.new(bx, minY); d.hpBg.Size = Vector2.new(4, h); d.hpBg.Visible = true
        d.hp.Position = Vector2.new(bx, maxY - h * ratio)
        d.hp.Size = Vector2.new(4, math.max(h * ratio, 1))
        d.hp.Color = Color3.fromRGB(255 * (1 - ratio), 255 * ratio, 40)
        d.hp.Visible = true
    else
        d.hpBg.Visible = false; d.hp.Visible = false
    end

    -- tracer
    if E.Tracer then
        d.tracer.From = Vector2.new(vp.X / 2, vp.Y)
        d.tracer.To = Vector2.new(cx, maxY)
        d.tracer.Color = color
        d.tracer.Visible = true
    else
        d.tracer.Visible = false
    end

    -- ponto na cabeca
    if E.HeadDot then
        local head = model:FindFirstChild("Head")
        if head then
            local hs = cam:WorldToViewportPoint(head.Position)
            if hs.Z > 0 then
                d.head.Position = Vector2.new(hs.X, hs.Y)
                d.head.Color = color
                d.head.Visible = true
            else
                d.head.Visible = false
            end
        else
            d.head.Visible = false
        end
    else
        d.head.Visible = false
    end

    e.why = "ok"
    visibleCount = visibleCount + 1
end

--------------------------------------------------------------------
-- AIMBOT
--------------------------------------------------------------------

local toggled = false
local mouseAccX, mouseAccY = 0, 0
local aimDir = nil   -- direcao de mira propria (o script da camera do jogo reseta a CFrame todo frame)
local aimReason = "inativo"
local lastFire = 0
local fovCircle = newDraw("Circle", {
    Visible = false, Filled = false, Thickness = 1, NumSides = 64,
    Radius = A.FOV, Color = WHITE, Transparency = 0.7,
})

local function aimActive()
    if not A.Enabled then return false end
    if A.Mode == "Always" then return true end
    if A.Mode == "Toggle" then return toggled end
    return isDown(A.Key)
end

local function pickTarget(cam, center)
    local best, bestD = nil, math.huge
    local camPos = cam.CFrame.Position
    for model, e in pairs(entities) do
        if getHumanoid(model) and not (A.TeamCheck and e.player and sameTeam(e.player)) then
            local part = getAimPart(model)
            if part then
                local pos = part.Position
                if A.Prediction then
                    local vel = part.AssemblyLinearVelocity
                    pos = pos + vel * A.PredictTime
                end
                local sp = cam:WorldToViewportPoint(pos)
                if sp.Z > 0 then
                    local px = (Vector2.new(sp.X, sp.Y) - center).Magnitude
                    local range = (pos - camPos).Magnitude
                    if px <= A.FOV and range <= A.MaxDistance and px < bestD then
                        if (not A.WallCheck) or safeVisible(cam, pos, model) then
                            best = { model = model, pos = pos, px = px }
                            bestD = px
                        end
                    end
                end
            end
        end
    end
    return best
end

local function clickOnce()
    if not VIM then return end
    pcall(function()
        local m = UIS:GetMouseLocation()
        VIM:SendMouseButtonEvent(m.X, m.Y, 0, true, game, 0)
        task.wait(0.03)
        VIM:SendMouseButtonEvent(m.X, m.Y, 0, false, game, 0)
    end)
end

local function updateAimbot(dt, now, cam, center)
    -- circulo de FOV
    if fovCircle then
        fovCircle.Position = center
        fovCircle.Radius = A.FOV
        fovCircle.Visible = (A.Enabled and A.ShowFOV) and true or false
    end

    if not aimActive() then
        aimTarget = nil
        aimDir = nil
        mouseAccX, mouseAccY = 0, 0
        aimReason = A.Enabled and ("aguardando " .. A.Key .. " (" .. A.Mode .. ")") or "desligado"
        return
    end

    local t = pickTarget(cam, center)
    if not t then
        aimTarget = nil
        aimDir = nil
        mouseAccX, mouseAccY = 0, 0
        aimReason = "sem alvo no FOV"
        return
    end

    aimTarget = t.model
    aimReason = "mirando em " .. t.model.Name

    local method = A.Method
    local fallback = false
    if method == "Mouse" and not mmr then
        method = "Camera"
        fallback = true
    end

    if method == "Mouse" then
        -- gira a camera DO JOGO movendo o mouse de verdade (controle em malha fechada)
        aimDir = nil
        local sp = cam:WorldToViewportPoint(t.pos)
        local ex, ey = sp.X - center.X, sp.Y - center.Y
        if math.sqrt(ex * ex + ey * ey) < 2 then
            mouseAccX, mouseAccY = 0, 0
        else
            local g = A.MouseGain * dt * 60
            mouseAccX = mouseAccX + ex * g
            mouseAccY = mouseAccY + ey * g
            local ix = (mouseAccX >= 0) and math.floor(mouseAccX) or math.ceil(mouseAccX)
            local iy = (mouseAccY >= 0) and math.floor(mouseAccY) or math.ceil(mouseAccY)
            mouseAccX = mouseAccX - ix
            mouseAccY = mouseAccY - iy
            if ix ~= 0 or iy ~= 0 then pcall(mmr, ix, iy) end
        end
    elseif method == "Cursor" then
        -- jogos que miram no cursor: move o cursor ate o alvo
        aimDir = nil
        if VIM then
            local sp = cam:WorldToViewportPoint(t.pos)
            local m = UIS:GetMouseLocation()
            local alpha = math.clamp(dt * 60 / math.max(A.Smoothing, 1), 0, 1)
            local nx = m.X + (sp.X - m.X) * alpha
            local ny = m.Y + (sp.Y - m.Y) * alpha
            pcall(function() VIM:SendMouseMoveEvent(nx, ny, game) end)
        end
    else
        -- override da CurrentCamera (nao afeta a mira interna de alguns jogos)
        local camPos = cam.CFrame.Position
        local dir = t.pos - camPos
        if dir.Magnitude > 0.01 then
            if not aimDir then aimDir = cam.CFrame.LookVector end
            local alpha = math.clamp(dt * 60 / math.max(A.Smoothing, 1), 0, 1)
            local nd = aimDir:Lerp(dir.Unit, alpha)
            if nd.Magnitude > 0.001 then
                aimDir = nd.Unit
                cam.CFrame = CFrame.new(camPos, camPos + aimDir)
            end
        end
    end
    aimReason = "mirando em " .. t.model.Name .. " [" .. method .. "]" .. (fallback and " (sem mousemoverel)" or "")

    if A.AutoFire and t.px < 12 and (now - lastFire) >= A.AutoFireRate then
        lastFire = now
        task.spawn(clickOnce)
    end
end

--------------------------------------------------------------------
-- MENU (Drawing, abas + navegacao por teclado + mouse)
--------------------------------------------------------------------

local unload -- definido adiante

local MODES = { "Hold", "Toggle", "Always" }
local HITBOXES = { "Head", "Torso", "Root" }
local METHODS = { "Camera", "Mouse", "Cursor" }
local KEYS = { "MouseButton2", "MouseButton1", "E", "Q", "C", "V", "LeftShift", "LeftControl", "LeftAlt" }

-- Paleta
local C_ACCENT = Color3.fromRGB(0, 174, 255)
local C_BG     = Color3.fromRGB(16, 17, 24)
local C_PANEL  = Color3.fromRGB(26, 28, 40)
local C_TAB    = Color3.fromRGB(34, 37, 52)
local C_LINE   = Color3.fromRGB(48, 52, 72)
local C_TRACK  = Color3.fromRGB(58, 61, 80)
local C_DIM    = Color3.fromRGB(150, 153, 172)
local C_ON     = Color3.fromRGB(0, 174, 255)
local C_OFFTXT = Color3.fromRGB(120, 123, 142)
local C_BTN    = Color3.fromRGB(255, 160, 80)

local function hdr(text) return { label = text, kind = "header" } end

local TABS = {
    {
        name = "ESP",
        rows = {
            hdr("Geral"),
            { label = "ESP ativado", kind = "toggle", t = E, k = "Enabled" },
            { label = "Distancia max", kind = "slider", t = E, k = "MaxDistance", min = 100, max = 5000, step = 100 },
            hdr("Elementos"),
            { label = "Caixa", kind = "toggle", t = E, k = "Box" },
            { label = "Nome", kind = "toggle", t = E, k = "Name" },
            { label = "Distancia", kind = "toggle", t = E, k = "Distance" },
            { label = "Vida", kind = "toggle", t = E, k = "Health" },
            { label = "Tracer", kind = "toggle", t = E, k = "Tracer" },
            { label = "Ponto na cabeca", kind = "toggle", t = E, k = "HeadDot" },
            hdr("Filtros"),
            { label = "Incluir NPCs", kind = "toggle", t = E, k = "NPCs" },
            { label = "Esconder atras de parede", kind = "toggle", t = E, k = "HideBehindWalls" },
        },
    },
    {
        name = "Aimbot",
        rows = {
            hdr("Geral"),
            { label = "Aimbot ativado", kind = "toggle", t = A, k = "Enabled" },
            { label = "Modo", kind = "list", t = A, k = "Mode", opts = MODES },
            { label = "Metodo de mira", kind = "list", t = A, k = "Method", opts = METHODS },
            { label = "Tecla de mira", kind = "list", t = A, k = "Key", opts = KEYS },
            hdr("Mira"),
            { label = "Hitbox", kind = "list", t = A, k = "Hitbox", opts = HITBOXES },
            { label = "FOV", kind = "slider", t = A, k = "FOV", min = 20, max = 600, step = 10 },
            { label = "Mostrar FOV", kind = "toggle", t = A, k = "ShowFOV" },
            { label = "Suavidade (1 = instantaneo)", kind = "slider", t = A, k = "Smoothing", min = 1, max = 50, step = 1 },
            { label = "Forca do mouse", kind = "slider", t = A, k = "MouseGain", min = 0.05, max = 1, step = 0.05 },
            hdr("Extras"),
            { label = "Checar parede", kind = "toggle", t = A, k = "WallCheck" },
            { label = "Prever movimento", kind = "toggle", t = A, k = "Prediction" },
            { label = "Auto-fire", kind = "toggle", t = A, k = "AutoFire" },
        },
    },
    {
        name = "Config",
        rows = {
            hdr("Script"),
            { label = "Debug no console", kind = "toggle", t = S.General, k = "Debug" },
            { label = "Descarregar script", kind = "button", fn = function() unload() end },
        },
    },
}

-- Layout
local HEADER_H, TAB_H, ROW_H, FOOT_H = 34, 28, 22, 26
local MENU_W = 420
local BAR_W, BAR_OFF = 84, 150    -- slider: largura da barra e distancia da borda direita ate o inicio
local TOGGLE_OFF = 48             -- toggle: distancia da borda direita ate o inicio do switch

local MAXR = 0
for _, tb in ipairs(TABS) do
    if #tb.rows > MAXR then MAXR = #tb.rows end
end
local ROWS_Y = HEADER_H + TAB_H + 6            -- offset Y da primeira linha
local MENU_H = ROWS_Y + MAXR * ROW_H + 6 + FOOT_H

local MENU = {
    open = false, tab = 1, sel = 1, pos = Vector2.new(60, 60), w = MENU_W, h = MENU_H,
    items = {}, base = {}, tabD = {}, rowD = {}, drawn = false, drag = nil,
}

local function menuItem(class, props)
    local o = newDraw(class, props)
    if o then MENU.items[#MENU.items + 1] = o end
    return o
end

do
    local p = MENU.pos
    local vz = { Visible = false, Transparency = 1 }
    local function mk(class, props)
        for k, v in pairs(vz) do if props[k] == nil then props[k] = v end end
        return menuItem(class, props)
    end
    MENU.shadow = mk("Square", { Filled = true, Color = BLACK, Transparency = 0.45, Position = p, Size = Vector2.new(MENU_W, MENU_H), ZIndex = 8 })
    MENU.bg     = mk("Square", { Filled = true, Color = C_BG, Transparency = 0.96, Position = p, Size = Vector2.new(MENU_W, MENU_H), ZIndex = 10 })
    MENU.head   = mk("Square", { Filled = true, Color = C_PANEL, Position = p, Size = Vector2.new(MENU_W, HEADER_H), ZIndex = 11 })
    MENU.accent = mk("Square", { Filled = true, Color = C_ACCENT, Position = p, Size = Vector2.new(MENU_W, 2), ZIndex = 14 })
    MENU.border = mk("Square", { Filled = false, Thickness = 1, Color = C_LINE, Position = p, Size = Vector2.new(MENU_W, MENU_H), ZIndex = 16 })
    MENU.title  = mk("Text", { Text = "AETHER", Size = 17, Color = C_ACCENT, Outline = true, Position = p + Vector2.new(12, 8), ZIndex = 15 })
    MENU.ver    = mk("Text", { Text = "v3.1", Size = 12, Color = C_DIM, Outline = true, Position = p + Vector2.new(78, 12), ZIndex = 15 })
    MENU.hint   = mk("Text", { Text = "[Tab] aba   [Setas] ajustar   [Enter]", Size = 12, Color = C_DIM, Outline = true, Center = true, Position = p + Vector2.new(MENU_W - 120, 11), ZIndex = 15 })
    MENU.footLn = mk("Line", { Thickness = 1, Color = C_LINE, ZIndex = 15 })
    MENU.footer = mk("Text", { Text = "", Size = 12, Color = C_DIM, Outline = true, Position = p, ZIndex = 15 })

    for k = 1, #TABS do
        MENU.tabD[k] = {
            bg = mk("Square", { Filled = true, Color = C_TAB, Position = p, Size = Vector2.new(10, 10), ZIndex = 12 }),
            label = mk("Text", { Text = TABS[k].name, Size = 14, Color = WHITE, Outline = true, Center = true, Position = p, ZIndex = 15 }),
            under = mk("Square", { Filled = true, Color = C_ACCENT, Position = p, Size = Vector2.new(10, 2), ZIndex = 15 }),
        }
    end

    for i = 1, MAXR do
        MENU.rowD[i] = {
            sel = mk("Square", { Filled = true, Color = C_TAB, Position = p, Size = Vector2.new(10, 10), ZIndex = 12 }),
            selBar = mk("Square", { Filled = true, Color = C_ACCENT, Position = p, Size = Vector2.new(3, 10), ZIndex = 13 }),
            label = mk("Text", { Text = "", Size = 13, Color = WHITE, Outline = true, Position = p, ZIndex = 15 }),
            value = mk("Text", { Text = "", Size = 13, Color = WHITE, Outline = true, Center = true, Position = p, ZIndex = 15 }),
            track = mk("Square", { Filled = true, Color = C_TRACK, Position = p, Size = Vector2.new(10, 10), ZIndex = 13 }),
            fill = mk("Square", { Filled = true, Color = C_ACCENT, Position = p, Size = Vector2.new(10, 10), ZIndex = 14 }),
            knob = mk("Square", { Filled = true, Color = WHITE, Position = p, Size = Vector2.new(8, 8), ZIndex = 15 }),
            line = mk("Line", { Thickness = 1, Color = C_LINE, ZIndex = 14 }),
        }
    end
end

local function curTab() return TABS[MENU.tab] end

local function moveSel(dir)
    local rws = curTab().rows
    local n = #rws
    local i = MENU.sel
    for _ = 1, n do
        i = i + dir
        if i < 1 then i = n elseif i > n then i = 1 end
        if rws[i].kind ~= "header" then
            MENU.sel = i
            return
        end
    end
end

local function setTab(k)
    if k < 1 then k = #TABS elseif k > #TABS then k = 1 end
    MENU.tab = k
    MENU.sel = 0
    moveSel(1)
end
setTab(1)

local function cycle(opts, cur, dir)
    local idx = 1
    for i, o in ipairs(opts) do
        if o == cur then idx = i end
    end
    idx = idx + dir
    if idx < 1 then idx = #opts end
    if idx > #opts then idx = 1 end
    return opts[idx]
end

local function snap(row, v)
    v = math.clamp(v, row.min, row.max)
    return math.clamp(math.floor(v / row.step + 0.5) * row.step, row.min, row.max)
end

local function changeRow(row, dir)
    if not row then return end
    if row.kind == "toggle" then
        row.t[row.k] = not row.t[row.k]
    elseif row.kind == "slider" then
        row.t[row.k] = snap(row, row.t[row.k] + dir * row.step)
    elseif row.kind == "list" then
        row.t[row.k] = cycle(row.opts, row.t[row.k], dir)
        if row.k == "Mode" or row.k == "Key" then toggled = false end
    end
end

local function activateRow(row)
    if not row then return end
    if row.kind == "button" then
        row.fn()
    elseif row.kind == "toggle" or row.kind == "list" then
        changeRow(row, 1)
    end
end

local function rowY(i) return MENU.pos.Y + ROWS_Y + (i - 1) * ROW_H end

local statsText = ""

local function setAllVisible(v)
    for _, o in ipairs(MENU.items) do o.Visible = v end
end

local function renderMenu()
    if not MENU.open then
        if MENU.drawn then
            setAllVisible(false)
            MENU.drawn = false
            MENU.drag = nil
        end
        return
    end

    -- arrastar pelo titulo
    if MENU.drag then
        if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then
            MENU.pos = UIS:GetMouseLocation() - MENU.drag
        else
            MENU.drag = nil
        end
    end

    local p = MENU.pos
    local w = MENU.w

    -- estaticos
    MENU.shadow.Position = p + Vector2.new(3, 3)
    MENU.bg.Position = p
    MENU.head.Position = p
    MENU.accent.Position = p
    MENU.border.Position = p
    MENU.title.Position = p + Vector2.new(12, 8)
    MENU.ver.Position = p + Vector2.new(78, 12)
    MENU.hint.Position = p + Vector2.new(w - 120, 11)
    local fy = p.Y + ROWS_Y + MAXR * ROW_H + 4
    MENU.footLn.From = Vector2.new(p.X + 8, fy)
    MENU.footLn.To = Vector2.new(p.X + w - 8, fy)
    MENU.footer.Position = Vector2.new(p.X + 12, fy + 6)
    MENU.footer.Text = statsText

    for _, o in ipairs({ MENU.shadow, MENU.bg, MENU.head, MENU.accent, MENU.border, MENU.title, MENU.ver, MENU.hint, MENU.footLn, MENU.footer }) do
        o.Visible = true
    end

    -- abas
    local tabW = (w - 16) / #TABS
    for k = 1, #TABS do
        local td = MENU.tabD[k]
        local tx = p.X + 8 + (k - 1) * tabW
        local ty = p.Y + HEADER_H + 2
        local active = (k == MENU.tab)
        td.bg.Position = Vector2.new(tx, ty)
        td.bg.Size = Vector2.new(tabW - 4, TAB_H - 4)
        td.bg.Color = active and C_TAB or C_PANEL
        td.bg.Visible = true
        td.label.Position = Vector2.new(tx + (tabW - 4) / 2, ty + 5)
        td.label.Color = active and WHITE or C_DIM
        td.label.Visible = true
        td.under.Position = Vector2.new(tx, ty + TAB_H - 6)
        td.under.Size = Vector2.new(tabW - 4, 2)
        td.under.Visible = active
    end

    -- linhas da aba atual
    local rws = curTab().rows
    for i = 1, MAXR do
        local sd = MENU.rowD[i]
        local row = rws[i]
        for _, o in pairs(sd) do o.Visible = false end

        if row then
            local y = rowY(i)
            if row.kind == "header" then
                sd.label.Text = string.upper(row.label)
                sd.label.Size = 12
                sd.label.Color = C_ACCENT
                sd.label.Position = Vector2.new(p.X + 12, y + 4)
                sd.label.Visible = true
                sd.line.From = Vector2.new(p.X + 12, y + ROW_H - 2)
                sd.line.To = Vector2.new(p.X + w - 12, y + ROW_H - 2)
                sd.line.Visible = true
            else
                local selected = (i == MENU.sel)
                if selected then
                    sd.sel.Position = Vector2.new(p.X + 6, y)
                    sd.sel.Size = Vector2.new(w - 12, ROW_H - 2)
                    sd.sel.Visible = true
                    sd.selBar.Position = Vector2.new(p.X + 6, y)
                    sd.selBar.Size = Vector2.new(3, ROW_H - 2)
                    sd.selBar.Visible = true
                end

                sd.label.Text = row.label
                sd.label.Size = 13
                sd.label.Color = selected and WHITE or Color3.fromRGB(210, 212, 225)
                sd.label.Position = Vector2.new(p.X + 16, y + 3)
                sd.label.Visible = true

                if row.kind == "toggle" then
                    local on = row.t[row.k] and true or false
                    local tx = p.X + w - TOGGLE_OFF
                    sd.track.Position = Vector2.new(tx, y + 4)
                    sd.track.Size = Vector2.new(30, 12)
                    sd.track.Color = on and C_ON or C_TRACK
                    sd.track.Visible = true
                    sd.knob.Position = Vector2.new(on and (tx + 20) or (tx + 2), y + 6)
                    sd.knob.Size = Vector2.new(8, 8)
                    sd.knob.Visible = true
                elseif row.kind == "slider" then
                    local v = row.t[row.k]
                    local ratio = math.clamp((v - row.min) / (row.max - row.min), 0, 1)
                    local bx = p.X + w - BAR_OFF
                    sd.track.Position = Vector2.new(bx, y + 8)
                    sd.track.Size = Vector2.new(BAR_W, 4)
                    sd.track.Color = C_TRACK
                    sd.track.Visible = true
                    sd.fill.Position = Vector2.new(bx, y + 8)
                    sd.fill.Size = Vector2.new(math.max(BAR_W * ratio, 1), 4)
                    sd.fill.Visible = true
                    sd.knob.Position = Vector2.new(bx + BAR_W * ratio - 3, y + 5)
                    sd.knob.Size = Vector2.new(6, 10)
                    sd.knob.Visible = true
                    sd.value.Text = string.format("%g", v)
                    sd.value.Color = WHITE
                    sd.value.Position = Vector2.new(p.X + w - 38, y + 3)
                    sd.value.Visible = true
                elseif row.kind == "list" then
                    sd.value.Text = "< " .. tostring(row.t[row.k]) .. " >"
                    sd.value.Color = C_ACCENT
                    sd.value.Position = Vector2.new(p.X + w - 70, y + 3)
                    sd.value.Visible = true
                else -- button
                    sd.value.Text = "[Enter]"
                    sd.value.Color = C_BTN
                    sd.value.Position = Vector2.new(p.X + w - 50, y + 3)
                    sd.value.Visible = true
                end
            end
        end
    end

    MENU.drawn = true
end

--------------------------------------------------------------------
-- INPUT
--------------------------------------------------------------------

local function handleMenuClick()
    local m = UIS:GetMouseLocation()
    local p = MENU.pos
    local w = MENU.w
    if m.X < p.X or m.X > p.X + w or m.Y < p.Y or m.Y > p.Y + MENU.h then return end

    -- titulo: arrastar
    if m.Y < p.Y + HEADER_H then
        MENU.drag = m - p
        return
    end

    -- abas
    if m.Y < p.Y + HEADER_H + TAB_H then
        local tabW = (w - 16) / #TABS
        local k = math.floor((m.X - (p.X + 8)) / tabW) + 1
        if k >= 1 and k <= #TABS then setTab(k) end
        return
    end

    -- linhas
    local rws = curTab().rows
    for i, row in ipairs(rws) do
        local y = rowY(i)
        if m.Y >= y and m.Y < y + ROW_H then
            if row.kind == "header" then return end
            MENU.sel = i
            if row.kind == "slider" then
                local bx = p.X + w - BAR_OFF
                if m.X >= bx - 4 and m.X <= bx + BAR_W + 4 then
                    local ratio = math.clamp((m.X - bx) / BAR_W, 0, 1)
                    row.t[row.k] = snap(row, row.min + (row.max - row.min) * ratio)
                elseif m.X < bx then
                    changeRow(row, -1)
                else
                    changeRow(row, 1)
                end
            else
                activateRow(row)
            end
            return
        end
    end
end

local function onInputBegan(input, gp)
    if unloaded then return end
    if UIS:GetFocusedTextBox() then return end

    if inputMatches(input, S.General.UnloadKey) then
        unload()
        return
    end
    if inputMatches(input, S.General.MenuKey) then
        MENU.open = not MENU.open
        return
    end

    if A.Mode == "Toggle" and inputMatches(input, A.Key) and not MENU.open then
        toggled = not toggled
        return
    end

    if MENU.open then
        if input.UserInputType == Enum.UserInputType.Keyboard then
            local kc = input.KeyCode
            local row = curTab().rows[MENU.sel]
            if kc == Enum.KeyCode.Up then
                moveSel(-1)
            elseif kc == Enum.KeyCode.Down then
                moveSel(1)
            elseif kc == Enum.KeyCode.Left then
                changeRow(row, -1)
            elseif kc == Enum.KeyCode.Right then
                changeRow(row, 1)
            elseif kc == Enum.KeyCode.Return or kc == Enum.KeyCode.KeypadEnter then
                activateRow(row)
            elseif kc == Enum.KeyCode.Tab or kc == Enum.KeyCode.PageDown then
                setTab(MENU.tab + 1)
            elseif kc == Enum.KeyCode.PageUp then
                setTab(MENU.tab - 1)
            end
        elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
            handleMenuClick()
        end
    end
end

connect(UIS.InputBegan, onInputBegan)

--------------------------------------------------------------------
-- LOOP PRINCIPAL
--------------------------------------------------------------------

local lastRefresh = -10
local lastDebug = 0
local lastErr = 0
local BIND = "Aether_Loop"

local function stepInner(dt)
    local cam = Workspace.CurrentCamera
    if not cam then return end
    local vp = cam.ViewportSize
    if vp.X <= 0 then return end
    local center = Vector2.new(vp.X / 2, vp.Y / 2)
    local now = os.clock()

    if now - lastRefresh > 0.5 then
        lastRefresh = now
        refreshEntities()
    end

    -- aimbot primeiro (altera a camera), ESP depois (usa a camera final)
    updateAimbot(dt, now, cam, center)

    visibleCount = 0
    local total = 0
    for _, e in pairs(entities) do
        total = total + 1
        if E.Enabled then
            local ok, err = pcall(updateEntity, e, cam, vp)
            if not ok then
                e.why = "ERRO: " .. tostring(err)
                hideEntity(e)
            end
        else
            e.why = "ESP desligado"
            hideEntity(e)
        end
    end

    statsText = string.format("Entidades: %d  Desenhadas: %d  Aim: %s", total, visibleCount, aimReason)

    if S.General.Debug and now - lastDebug > 2 then
        lastDebug = now
        print("[Aether][DBG] " .. statsText)
        local n = 0
        for model, e in pairs(entities) do
            n = n + 1
            if n <= 10 then
                print("[Aether][DBG]   " .. model.Name .. " (" .. (e.player and "player" or "npc") .. ") -> " .. tostring(e.why))
            end
        end
    end

    renderMenu()
end

local function step(dt)
    if unloaded then return end
    local ok, err = pcall(stepInner, dt)
    if not ok then
        local now = os.clock()
        if now - lastErr > 3 then
            lastErr = now
            warn("[Aether] erro no loop: " .. tostring(err))
        end
    end
end

local bound = pcall(function()
    RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, step)
end)
if not bound then
    connect(RunService.RenderStepped, step)
end

--------------------------------------------------------------------
-- UNLOAD
--------------------------------------------------------------------

unload = function()
    if unloaded then return end
    unloaded = true
    if bound then pcall(function() RunService:UnbindFromRenderStep(BIND) end) end
    for _, c in ipairs(CONNS) do pcall(function() c:Disconnect() end) end
    CONNS = {}
    for model in pairs(entities) do removeEntity(model) end
    local list = {}
    for o in pairs(ALL) do list[#list + 1] = o end
    for _, o in ipairs(list) do killDraw(o) end
    if ENV.Aether and ENV.Aether.Unload == unload then ENV.Aether = nil end
    print("[Aether] descarregado.")
end

ENV.Aether = { Unload = unload, Settings = S, Entities = entities }

print(string.format("[Aether] v3.1 carregado | Menu: %s | Unload: %s | Aimbot: %s (%s)",
    S.General.MenuKey, S.General.UnloadKey, A.Key, A.Mode))

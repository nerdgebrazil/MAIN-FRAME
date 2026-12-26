--[[
    Aether KeyGate (modo key fixa)
    Fluxo: usuario abre o link encurtado -> passa pelo encurtador -> pagina final mostra a key
           -> cola aqui -> se bater com STATIC_KEY, baixa e executa o Aether de SCRIPT_URL.
    Sem servico pago: o unico "servidor" e a sua pagina final + o host do script (ex: link raw).
    Limite: a key fixa fica legivel neste arquivo e a pagina final / SCRIPT_URL abrem direto no
    navegador; quem souber a URL pula o encurtador. Serve de porteiro simples, nao de protecao.
]]

--!nocheck

--------------------------------------------------------------------
-- CONFIG (valores que dependem do SEU servico: nil = nao configurado)
--------------------------------------------------------------------

local CFG = {
    -- Link encurtado (Linkvertise / Work.ink / etc) que leva ate a pagina que gera a key.
    GET_KEY_URL = "https://work.ink/3gJ8/script-main-frame-petal-hub",
    -- A key fixa que aparece na pagina final do encurtador (a mesma para todos).
    STATIC_KEY  = "NF$#AS312@!DFSW", -- case-sensitive, igual a pagina final
    -- URL (raw) do codigo principal do Aether, baixado so depois da key correta.
    -- assuncao: branch "main" e arquivo na raiz do repo (confira abrindo o link no navegador)
    SCRIPT_URL  = "https://raw.githubusercontent.com/nerdgebrazil/MAIN-FRAME/main/Aether_v3_1.lua",
    KEY_FILE    = "aether_key.txt",
    COOLDOWN    = 2,   -- segundos entre tentativas
}

local function configReady()
    return type(CFG.GET_KEY_URL) == "string" and CFG.GET_KEY_URL ~= ""
        and type(CFG.STATIC_KEY) == "string" and CFG.STATIC_KEY ~= ""
        and type(CFG.SCRIPT_URL) == "string" and CFG.SCRIPT_URL ~= ""
end

--------------------------------------------------------------------
-- SERVICOS / HELPERS DO EXECUTOR
--------------------------------------------------------------------

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local httpRequest = (syn and syn.request) or http_request or request or (http and http.request)
local canFile = (type(isfile) == "function" and type(readfile) == "function" and type(writefile) == "function")
local canClip = (type(setclipboard) == "function")

local function getHWID()
    local ok, id = pcall(function()
        return game:GetService("RbxAnalyticsService"):GetClientId()
    end)
    if ok and type(id) == "string" and id ~= "" then return id end
    if type(gethwid) == "function" then
        local ok2, id2 = pcall(gethwid)
        if ok2 and type(id2) == "string" and id2 ~= "" then return id2 end
    end
    return nil
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

--------------------------------------------------------------------
-- VALIDACAO (servidor)
--------------------------------------------------------------------

-- retorna: ok(bool), payload_ou_motivo(string)
local function verifyKey(key)
    if not configReady() then return false, "config ausente (GET_KEY_URL / STATIC_KEY / SCRIPT_URL)" end
    if not httpRequest then return false, "executor sem funcao de request HTTP" end
    if key ~= CFG.STATIC_KEY then return false, "key invalida" end

    local ok, res = pcall(httpRequest, { Url = CFG.SCRIPT_URL, Method = "GET" })
    if not ok or type(res) ~= "table" then return false, "falha de conexao" end

    local code = res.StatusCode or res.status_code
    local body = res.Body or res.body or ""
    if code ~= 200 or body == "" then
        return false, "nao foi possivel baixar o script"
    end
    return true, body
end

local function runPayload(src)
    local fn, err = loadstring(src)
    if not fn then return false, "erro no script recebido: " .. tostring(err) end
    local ok, e = pcall(fn)
    if not ok then return false, "erro ao executar: " .. tostring(e) end
    return true
end

--------------------------------------------------------------------
-- GUI
--------------------------------------------------------------------

local function guiParent()
    local ok, g = pcall(function() return (gethui and gethui()) or game:GetService("CoreGui") end)
    if ok and g then return g end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local gui = Instance.new("ScreenGui")
gui.Name = "AetherKeyGate"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Parent = guiParent()

local function corner(o, r)
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, r or 6); c.Parent = o
end

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(340, 190)
frame.Position = UDim2.new(0.5, -170, 0.5, -95)
frame.BackgroundColor3 = Color3.fromRGB(16, 17, 24)
frame.BorderSizePixel = 0
frame.Active = true
frame.Draggable = true
frame.Parent = gui
corner(frame, 8)

local bar = Instance.new("Frame")
bar.Size = UDim2.new(1, 0, 0, 3)
bar.BackgroundColor3 = Color3.fromRGB(0, 174, 255)
bar.BorderSizePixel = 0
bar.Parent = frame

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(14, 10)
title.Size = UDim2.new(1, -28, 0, 24)
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.TextColor3 = Color3.fromRGB(0, 174, 255)
title.Text = "AETHER  -  Key"
title.Parent = frame

local box = Instance.new("TextBox")
box.Position = UDim2.fromOffset(14, 48)
box.Size = UDim2.new(1, -28, 0, 34)
box.BackgroundColor3 = Color3.fromRGB(34, 37, 52)
box.BorderSizePixel = 0
box.Font = Enum.Font.Gotham
box.TextSize = 14
box.TextColor3 = Color3.new(1, 1, 1)
box.PlaceholderText = "cole sua key aqui"
box.PlaceholderColor3 = Color3.fromRGB(130, 133, 152)
box.Text = ""
box.ClearTextOnFocus = false
box.Parent = frame
corner(box)

local function button(text, x, w, color)
    local b = Instance.new("TextButton")
    b.Position = UDim2.fromOffset(x, 94)
    b.Size = UDim2.fromOffset(w, 32)
    b.BackgroundColor3 = color
    b.BorderSizePixel = 0
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Text = text
    b.AutoButtonColor = true
    b.Parent = frame
    corner(b)
    return b
end

local getBtn = button("Pegar key", 14, 150, Color3.fromRGB(60, 64, 90))
local okBtn = button("Verificar", 176, 150, Color3.fromRGB(0, 140, 210))

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.fromOffset(14, 136)
status.Size = UDim2.new(1, -28, 0, 44)
status.Font = Enum.Font.Gotham
status.TextSize = 13
status.TextWrapped = true
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextYAlignment = Enum.TextYAlignment.Top
status.TextColor3 = Color3.fromRGB(150, 153, 172)
status.Text = configReady() and "Clique em 'Pegar key', complete o encurtador e cole a key." or "Bloqueado: GET_KEY_URL / STATIC_KEY / SCRIPT_URL nao configurados."
status.Parent = frame

local function setStatus(text, good)
    status.Text = text
    status.TextColor3 = good == true and Color3.fromRGB(80, 230, 110)
        or good == false and Color3.fromRGB(230, 90, 90)
        or Color3.fromRGB(150, 153, 172)
end

--------------------------------------------------------------------
-- LOGICA
--------------------------------------------------------------------

local busy, lastTry = false, 0

local function attempt(key, fromFile)
    key = trim(key)
    if key == "" then setStatus("Digite a key.", false); return end
    if busy then return end
    if os.clock() - lastTry < CFG.COOLDOWN then setStatus("Aguarde um instante...", nil); return end
    busy, lastTry = true, os.clock()
    setStatus("Verificando...", nil)

    local ok, result = verifyKey(key)
    if not ok then
        busy = false
        setStatus(result, false)
        if fromFile and canFile then pcall(writefile, CFG.KEY_FILE, "") end
        return
    end

    if canFile then pcall(writefile, CFG.KEY_FILE, key) end
    setStatus("Key valida! Carregando...", true)
    local ran, err = runPayload(result)
    busy = false
    if ran then
        gui:Destroy()
    else
        setStatus(err, false)
    end
end

getBtn.MouseButton1Click:Connect(function()
    if not configReady() then setStatus("GET_KEY_URL nao configurado.", false); return end
    if canClip then
        pcall(setclipboard, CFG.GET_KEY_URL)
        setStatus("Link copiado! Abra no navegador, complete e cole a key.", true)
    else
        setStatus("Abra no navegador: " .. CFG.GET_KEY_URL, nil)
    end
end)

okBtn.MouseButton1Click:Connect(function() attempt(box.Text, false) end)
box.FocusLost:Connect(function(enter) if enter then attempt(box.Text, false) end end)

-- key salva de sessoes anteriores
if configReady() and canFile then
    local okR, saved = pcall(function()
        if isfile(CFG.KEY_FILE) then return readfile(CFG.KEY_FILE) end
        return ""
    end)
    if okR and trim(saved) ~= "" then
        box.Text = trim(saved)
        task.spawn(attempt, saved, true)
    end
end

--[[
    DuckX • WebSocket Log & Economy Bridge (Executor Client)
    - Connects to DuckX Web Log server via Executor WebSocket
    - Streams Cash, Bank, TotalMoney, Memory (MB), Ping (ms), Phase & live Kaitun logs
    - Safe auto-reconnect & batched log queue (zero lag even with 1,000+ IDs)
]]

repeat task.wait() until game:IsLoaded()

local _env = (type(getgenv) == "function" and getgenv()) or _G

if type(_env._DuckX_WSBridgeCleanup) == "function" then
    pcall(_env._DuckX_WSBridgeCleanup)
end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local LogService = game:GetService("LogService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

local WS_URL = tostring(_env.DuckX_WS_Url or "ws://localhost:8080/ws")
local WS_KEY = tostring(_env.DuckX_WS_Key or "")
local STATS_INTERVAL = tonumber(_env.DuckX_WS_Interval) or 2.0

local function connectWebSocket(url)
    local fn = nil
    if type(WebSocket) == "table" and type(WebSocket.connect) == "function" then
        fn = WebSocket.connect
    elseif type(syn) == "table" and type(syn.websocket) == "table" and type(syn.websocket.connect) == "function" then
        fn = syn.websocket.connect
    elseif type(krnl) == "table" and type(krnl.WebSocket) == "table" and type(krnl.WebSocket.connect) == "function" then
        fn = krnl.WebSocket.connect
    elseif type(fluxus) == "table" and type(fluxus.websocket) == "function" then
        fn = fluxus.websocket
    elseif type(websocket) == "table" and type(websocket.connect) == "function" then
        fn = websocket.connect
    end
    if not fn then
        return nil, "Executor does not support WebSocket"
    end
    local ok, sock = pcall(fn, url)
    if ok and sock then
        return sock, nil
    end
    return nil, tostring(sock)
end

local running = true
local activeSock = nil
local logQueue = {}
local MAX_QUEUE = 100
local conns = {}

-- Cached Bank balance from PhoneRemotes.BankRequest / BankEvent
local cachedBank = nil
local lastBankFetchAt = 0
local bankFetchInFlight = false

local function hookBankEvent()
    local pr = ReplicatedStorage:FindFirstChild("PhoneRemotes")
    local be = pr and pr:FindFirstChild("BankEvent")
    if be and be:IsA("RemoteEvent") then
        table.insert(conns, be.OnClientEvent:Connect(function(payload)
            if type(payload) == "table" then
                if type(payload.bank) == "number" then
                    cachedBank = math.floor(payload.bank)
                elseif type(payload.view) == "table" and type(payload.view.bank) == "number" then
                    cachedBank = math.floor(payload.view.bank)
                end
            end
        end))
    end
end
task.spawn(hookBankEvent)

local function refreshBankAsync(force)
    if bankFetchInFlight then return end
    local now = os.clock()
    if not force and (now - lastBankFetchAt) < 12 then return end
    lastBankFetchAt = now
    bankFetchInFlight = true
    task.spawn(function()
        pcall(function()
            local pr = ReplicatedStorage:FindFirstChild("PhoneRemotes")
            local br = pr and pr:FindFirstChild("BankRequest")
            if br and br:IsA("RemoteFunction") then
                local ok, res = pcall(function() return br:InvokeServer("init") end)
                if ok and type(res) == "table" and type(res.bank) == "number" then
                    cachedBank = math.floor(res.bank)
                end
            end
        end)
        bankFetchInFlight = false
    end)
end

local function readValueObj(parent, names)
    if not parent then return nil end
    for _, nm in ipairs(names) do
        local obj = parent:FindFirstChild(nm)
        if obj and obj:IsA("ValueBase") and type(tonumber(obj.Value)) == "number" then
            return math.floor(tonumber(obj.Value))
        end
    end
    return nil
end

local function getRealMoney()
    -- 1. Cash from Attribute -> PlayerData -> leaderstats
    local cash = tonumber(LocalPlayer:GetAttribute("Cash"))
    if cash == nil then
        cash = tonumber(LocalPlayer:GetAttribute("SaimaiCash"))
    end
    local pd = LocalPlayer:FindFirstChild("PlayerData")
    if cash == nil and pd then
        cash = readValueObj(pd, { "Cash", "Money", "Wallet" })
    end
    local ls = LocalPlayer:FindFirstChild("leaderstats")
    if cash == nil and ls then
        cash = readValueObj(ls, { "Cash", "Money", "Wallet" })
    end
    cash = math.floor(cash or 0)

    -- 2. Bank from PlayerData -> Attribute -> cachedBank (PhoneRemotes)
    local bank = nil
    if pd then
        bank = readValueObj(pd, { "Bank", "BankMoney", "Balance" })
    end
    if bank == nil then
        local attrBank = tonumber(LocalPlayer:GetAttribute("Bank"))
        if attrBank ~= nil then bank = math.floor(attrBank) end
    end
    if bank == nil then
        bank = cachedBank
    end
    if bank == nil or bank == 0 then
        refreshBankAsync(bank == nil)
    end
    bank = math.floor(bank or 0)

    -- 3. Merge with DuckX_Kaitun.GetStatus() if available and higher/valid
    local kApi = _env.DuckX_Kaitun
    local st = nil
    if type(kApi) == "table" and type(kApi.GetStatus) == "function" then
        local ok, res = pcall(kApi.GetStatus)
        if ok and type(res) == "table" then
            st = res
            if type(res.cash) == "number" and res.cash > cash then cash = math.floor(res.cash) end
            if type(res.bank) == "number" and res.bank > bank then
                bank = math.floor(res.bank)
                cachedBank = bank
            end
        end
    end

    return cash, bank, cash + bank, st
end

local function buildStatsPayload(msgType)
    local cash, bank, total, st = getRealMoney()

    local memMb = 0
    pcall(function()
        memMb = math.floor(Stats:GetTotalMemoryUsageMb())
    end)

    local pingMs = 0
    pcall(function()
        pingMs = math.max(0, math.floor(LocalPlayer:GetNetworkPing() * 1000))
    end)

    local phase = "LOBBY"
    if st and type(st.phase) == "string" and st.phase ~= "" then
        phase = st.phase
    elseif game.PlaceId == 92008398898600 or ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
        phase = "ROLEPLAY"
    end

    return {
        type = msgType or "stats",
        id = tostring(LocalPlayer.UserId),
        userId = LocalPlayer.UserId,
        name = LocalPlayer.Name,
        displayName = LocalPlayer.DisplayName,
        placeId = game.PlaceId,
        cash = cash,
        bank = bank,
        totalMoney = total,
        totalProfit = st and math.floor(tonumber(st.totalProfit) or 0) or 0,
        lastGain = st and math.floor(tonumber(st.lastGain) or 0) or 0,
        cycles = st and math.floor(tonumber(st.cycles) or 0) or 0,
        hunger = math.floor(tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100),
        memoryMb = memMb,
        pingMs = pingMs,
        phase = phase,
        travelInfo = (st and tostring(st.travelInfo or "")) or "",
        lastError = (st and tostring(st.lastError or "")) or "",
        roomId = tonumber(ReplicatedStorage:GetAttribute("SaimaiRoomId")) or 0,
    }
end

local function sendJson(sock, tbl)
    if not sock then return false end
    local okEnc, raw = pcall(HttpService.JSONEncode, HttpService, tbl)
    if not okEnc then return false end
    local okSend = pcall(function() sock:Send(raw) end)
    return okSend
end

local function enqueueLog(level, tag, text)
    if #logQueue >= MAX_QUEUE then
        table.remove(logQueue, 1)
    end
    table.insert(logQueue, {
        ts = os.time() * 1000,
        level = level,
        tag = tag,
        text = text,
    })
end

table.insert(conns, LogService.MessageOut:Connect(function(message, messageType)
    if not running or type(message) ~= "string" then return end
    local tag, body = message:match("^%[([^%]]+)%]%s*(.+)$")
    if not tag then return end
    local lvl = "info"
    if messageType == Enum.MessageType.MessageWarning then
        lvl = "warn"
    elseif messageType == Enum.MessageType.MessageError then
        lvl = "error"
    end
    enqueueLog(lvl, tag, body)
end))

task.spawn(function()
    local fullUrl = WS_URL
    local sep = fullUrl:find("?", 1, true) and "&" or "?"
    fullUrl = fullUrl .. sep .. "role=bot"
    if WS_KEY ~= "" then
        fullUrl = fullUrl .. "&key=" .. HttpService:UrlEncode(WS_KEY)
    end

    refreshBankAsync(true)

    while running do
        local sock, err = connectWebSocket(fullUrl)
        if sock then
            activeSock = sock
            local closed = false
            pcall(function()
                if sock.OnClose then
                    sock.OnClose:Connect(function() closed = true end)
                end
            end)

            sendJson(sock, buildStatsPayload("init"))

            local lastSentAt = 0
            local lastSig = ""
            while running and not closed do
                local now = os.clock()
                local payload = buildStatsPayload("stats")
                local sig = string.format("%d|%d|%s|%s|%d", payload.cash, payload.bank, payload.phase, payload.lastError, payload.cycles)

                if sig ~= lastSig or (now - lastSentAt) >= STATS_INTERVAL then
                    if not sendJson(sock, payload) then
                        break
                    end
                    lastSig = sig
                    lastSentAt = now
                end

                if #logQueue > 0 then
                    local batch = logQueue
                    logQueue = {}
                    if not sendJson(sock, {
                        type = "batch_log",
                        id = tostring(LocalPlayer.UserId),
                        logs = batch,
                    }) then
                        break
                    end
                end

                task.wait(0.35)
            end

            activeSock = nil
            pcall(function() sock:Close() end)
        else
            warn("[DuckX WS Bridge] Connect failed: " .. tostring(err))
        end

        if running then
            task.wait(3.0)
        end
    end
end)

_env._DuckX_WSBridgeCleanup = function()
    running = false
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    if activeSock then
        pcall(function() activeSock:Close() end)
        activeSock = nil
    end
end

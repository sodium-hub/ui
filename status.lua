--[[
    DuckX • Saimai Town Kaitun (Headless Core)
    - Optimized, deterministic, mutex-orchestrated background farming engine
    - Zero mouse/keyboard/camera hijack; safe when minimized/unfocused (Heartbeat-driven)
    - Compliant with ClientGuard (no WalkSpeed/HipHeight/mover/AdminRank tampering)
]]

repeat task.wait() until game:IsLoaded()

local _duckEnv = (type(getgenv) == "function" and getgenv()) or _G

-- Clean up any prior instance before starting
if type(_duckEnv._DuckX_KaitunCleanup) == "function" then
    pcall(_duckEnv._DuckX_KaitunCleanup)
end
if type(_duckEnv._DuckX_AutoNewAccCleanup) == "function" then
    pcall(_duckEnv._DuckX_AutoNewAccCleanup)
end
if type(_duckEnv._SaimaiHubCleanup) == "function" then
    pcall(_duckEnv._SaimaiHubCleanup)
end
if type(_duckEnv._SaimaiFarmOreCleanup) == "function" then
    pcall(_duckEnv._SaimaiFarmOreCleanup)
end

-- ============================================================================
-- 1. Configuration & Constants (DuckXConfig Only)
-- ============================================================================
local CONFIG_DEFAULTS = {
    AutoFarm = true,
    AutoTransfer = {
        Transfer_Bank = "",
        Transfer_Name = "",
    },
    LockFps = {
        EnableLockFps = true,
        LockFpsAmount = 30,
        FpsBoost = true,
        BlackScreen = true,
    },
    Lobby = {
        Roomtype = "Roleplay",
        Roomnumber = 0,
    },
    -- Internal standard defaults (overridable via DuckXConfig)
    Transfer_At = 30000,
    Transfer_Keep = 15000,
    Auto_Fishing = true,
    Auto_Carrot = true,
    Auto_Reward = true,
    Notifications = true,
    Manual_FishCheck = false,
}

if type(_duckEnv.DuckXConfig) ~= "table" then
    _duckEnv.DuckXConfig = {}
end
for k, v in pairs(CONFIG_DEFAULTS) do
    if _duckEnv.DuckXConfig[k] == nil then
        if type(v) == "table" then
            local cp = {}
            for sk, sv in pairs(v) do cp[sk] = sv end
            _duckEnv.DuckXConfig[k] = cp
        else
            _duckEnv.DuckXConfig[k] = v
        end
    elseif type(v) == "table" and type(_duckEnv.DuckXConfig[k]) == "table" then
        for sk, sv in pairs(v) do
            if _duckEnv.DuckXConfig[k][sk] == nil then
                _duckEnv.DuckXConfig[k][sk] = sv
            end
        end
    end
end

-- Master kill switch: AutoFarm = false stops everything immediately
if _duckEnv.DuckXConfig.AutoFarm == false then
    return
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local CoreGui = game:GetService("CoreGui")
local UserInputService = game:GetService("UserInputService")
local PathfindingService = game:GetService("PathfindingService")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

-- Pre-load vehicle collision modules before FPSBoost / other requires (prevents Delta HyperDriver Line 704 load failure)
do
    local sh = ReplicatedStorage:FindFirstChild("Shared")
    if sh then
        local m1 = sh:FindFirstChild("VehicleImpactMath")
        local m2 = sh:FindFirstChild("VehicleCollisionResponse")
        if m1 and m1:IsA("ModuleScript") then pcall(require, m1) end
        if m2 and m2:IsA("ModuleScript") then pcall(require, m2) end
    end
end

local LOBBY_PLACE_ID = 94073499984480
local ROLEPLAY_PLACE_ID = 92008398898600
local AVOID_FILE = "duckx_room_avoid.json"
local AVOID_DURATION_SEC = 1800

local K = {
    running = true,
    panicTriggered = false,
    connections = {},
    state = {
        enabled = false,
        autoEat = false,
        fastRecovery = false,
        isEating = false,
        isGliding = false,
        phase = "IDLE",
        travelInfo = "",
        lastError = "",
        cycles = 0,
        lastGain = 0,
        totalProfit = 0,
        lastTransferAt = 0,
        lastNoCashEatAt = 0,
        lastProgressAt = os.clock(),
        impoundSynced = false,
    },
    fish = {
        casting = false,
        inGame = false,
        activeToken = nil,
        consecutiveMisses = 0,
        lastCatchAt = 0,
        lastCastAt = 0,
        restUntil = 0,
        restDepositedThisWindow = false,
        currentSpot = nil,
        forceRespawnNext = false,
        cachedCarSpeed = nil,
        cachedCarEngPct = 100,
        cachedCarFuelPct = 100,
    },
}

local function addConn(conn)
    if conn then
        table.insert(K.connections, conn)
    end
    return conn
end

local function getCfg()
    local raw = (_duckEnv.DuckXConfig or _G.DuckXConfig)
    raw = type(raw) == "table" and raw or CONFIG_DEFAULTS
    local lobbyTbl = type(raw.Lobby) == "table" and raw.Lobby or {}
    local lockTbl = type(raw.LockFps) == "table" and raw.LockFps or {}
    local txTbl = type(raw.AutoTransfer) == "table" and raw.AutoTransfer or {}

    local rawEnableFps = lockTbl.EnableLockFps
    if rawEnableFps == nil then rawEnableFps = raw.EnableLockFps end
    local rawFpsBoost = lockTbl.FpsBoost
    if rawFpsBoost == nil then rawFpsBoost = raw.FpsBoost end
    local rawBlackScreen = lockTbl.BlackScreen
    if rawBlackScreen == nil then rawBlackScreen = raw.BlackScreen end

    local enableTransfer = (raw.AutoTransfer ~= false)
        and (raw.Auto_Transfer ~= false)
        and (txTbl.Enable ~= false)
        and (txTbl.Auto_Transfer ~= false)

    return {
        AutoFarm = raw.AutoFarm ~= false,
        room_type = lobbyTbl.Roomtype or lobbyTbl.room_type or raw.Roomtype or raw.room_type or "Roleplay",
        room_number = lobbyTbl.Roomnumber or lobbyTbl.Room_Number or lobbyTbl.room_number or raw.Roomnumber or raw.room_number or 0,
        EnableLockFps = rawEnableFps ~= false,
        LockFpsAmount = tonumber(lockTbl.LockFpsAmount or raw.LockFpsAmount or raw.Fpscap) or 30,
        FpsBoost = rawFpsBoost ~= false,
        BlackScreen = rawBlackScreen == true,
        Auto_Transfer = enableTransfer,
        Transfer_Bank = txTbl.Transfer_Bank or raw.Transfer_Bank,
        Transfer_Name = txTbl.Transfer_Name or raw.Transfer_Name,
        Transfer_At = tonumber(txTbl.Transfer_At or raw.Transfer_At) or 30000,
        Transfer_Keep = tonumber(txTbl.Transfer_Keep or raw.Transfer_Keep) or 15000,
        Auto_Fishing = raw.Auto_Fishing ~= false,
        Auto_Carrot = raw.Auto_Carrot ~= false,
        Auto_Reward = (raw.Auto_Reward ~= false) and (raw.Auto_Claim_Rewards ~= false),
        Notifications = raw.Notifications ~= false,
        Manual_FishCheck = raw.Manual_FishCheck == true,
    }
end

local function safeRequire(mod)
    if not (mod and typeof(mod) == "Instance" and mod:IsA("ModuleScript")) then
        return nil
    end
    local ok, res = pcall(require, mod)
    return ok and res or nil
end

local function sleepCancelable(seconds, requireEnabled)
    local deadline = os.clock() + math.max(0, tonumber(seconds) or 0)
    while K.running and not K.panicTriggered and os.clock() < deadline do
        if requireEnabled and not K.state.enabled then
            return false
        end
        task.wait(math.min(0.12, math.max(0.02, deadline - os.clock())))
    end
    return K.running and not K.panicTriggered and (not requireEnabled or K.state.enabled)
end

local function safeInvoke(remote, timeoutSec, ...)
    if not (remote and typeof(remote) == "Instance" and remote:IsA("RemoteFunction")) then
        return false, "bad_remote"
    end
    local args = table.pack(...)
    local done, ok, res = false, false, nil
    task.spawn(function()
        local callOk, callRes = pcall(function()
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        end)
        ok = callOk
        res = callRes
        done = true
    end)
    local t0 = os.clock()
    local deadline = t0 + (tonumber(timeoutSec) or 6)
    while not done and K.running and not K.panicTriggered and os.clock() < deadline do
        local stepWait = ((os.clock() - t0) < 0.15) and 0.018 or 0.055
        task.wait(math.min(stepWait, math.max(0.01, deadline - os.clock())))
    end
    if not done then
        return false, "invoke_timeout"
    end
    return ok, res
end

local function safeFirePrompt(pp, allowHoldFallback)
    if not (pp and typeof(pp) == "Instance" and pp:IsA("ProximityPrompt")) then
        return false
    end
    pcall(function()
        pp.RequiresLineOfSight = false
    end)
    local fired = false
    if type(fireproximityprompt) == "function" then
        fired = pcall(fireproximityprompt, pp)
    end
    if (not fired or allowHoldFallback) and K.running and not K.panicTriggered then
        pcall(function() pp:InputHoldBegin() end)
        task.wait(math.clamp((tonumber(pp.HoldDuration) or 0) + 0.06, 0.05, 1.2))
        pcall(function() pp:InputHoldEnd() end)
    end
    return true
end

local function formatNumber(n)
    local num = math.floor(tonumber(n) or 0)
    local s = tostring(math.abs(num))
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return (num < 0 and "-" or "") .. formatted
end

-- ============================================================================
-- 2. Notifications & Console Logger (No UI / No Webhook)
-- ============================================================================
do
    local Shared = ReplicatedStorage:FindFirstChild("Shared") or ReplicatedStorage:WaitForChild("Shared", 10)
    local SaimaiToast = safeRequire(Shared and Shared:FindFirstChild("SaimaiToast"))
    local lastLogAt = {}

    function K.Notify(title, msg, isErr, throttleKey, throttleSec)
        local text = tostring(msg or "")
        if text == "" then return end
        local now = os.clock()
        if throttleKey then
            local gap = tonumber(throttleSec) or 5
            if (now - (lastLogAt[throttleKey] or 0)) < gap then
                return
            end
            lastLogAt[throttleKey] = now
        end

        local tag = tostring(title or "DuckX Kaitun")
        if isErr then
            warn(string.format("[%s] %s", tag, text))
        else
            print(string.format("[%s] %s", tag, text))
        end

        local cfg = getCfg()
        if cfg.Notifications == false then
            return
        end

        if SaimaiToast and type(SaimaiToast.auto) == "function" then
            pcall(SaimaiToast.auto, tag, text, isErr == true)
            return
        end
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = tag,
                Text = text,
                Duration = 4,
            })
        end)
    end
end

-- ============================================================================
-- 3. Room Avoid Store & Lobby Auto-Join (Step 1)
-- ============================================================================
do
    function K.LoadRoomState()
        local state = { lastRoomId = nil, avoided = {} }
        if type(isfile) == "function" and type(readfile) == "function" and isfile(AVOID_FILE) then
            local ok, raw = pcall(readfile, AVOID_FILE)
            if ok and type(raw) == "string" and raw ~= "" then
                local okDec, data = pcall(function()
                    return HttpService:JSONDecode(raw)
                end)
                if okDec and type(data) == "table" then
                    state.lastRoomId = tonumber(data.lastRoomId)
                    if type(data.avoided) == "table" then
                        local now = os.time()
                        for k, exp in pairs(data.avoided) do
                            local numExp = tonumber(exp)
                            if numExp and numExp > now then
                                state.avoided[tostring(k)] = numExp
                            end
                        end
                    end
                end
            end
        end
        return state
    end

    function K.SaveRoomState(state)
        if type(writefile) ~= "function" then return end
        pcall(function()
            writefile(AVOID_FILE, HttpService:JSONEncode(state))
        end)
    end

    function K.MarkCurrentRoomAvoided(fallbackRoomId)
        local state = K.LoadRoomState()
        local rsRoom = tonumber(ReplicatedStorage:GetAttribute("SaimaiRoomId"))
        local cfg = getCfg()
        local cfgRoom = tonumber(cfg.room_number) or tonumber(cfg.Room_Number)
        local roomId = (rsRoom and rsRoom > 0 and rsRoom) or state.lastRoomId or tonumber(fallbackRoomId) or cfgRoom
        if roomId and roomId > 0 then
            state.avoided[tostring(roomId)] = os.time() + AVOID_DURATION_SEC
        end
        K.SaveRoomState(state)
        return roomId
    end

    function K.PickNextRoomId(startId, avoidedMap, maxRoomId)
        local minId = 100
        local maxId = math.max(150, tonumber(maxRoomId) or 150)
        local span = (maxId - minId) + 1
        local base = math.clamp(math.floor(tonumber(startId) or minId), minId, maxId)
        for offset = 0, span - 1 do
            local candidate = minId + ((base - minId + offset) % span)
            if not avoidedMap[tostring(candidate)] then
                return candidate
            end
        end
        return nil
    end

    local function hasRoomAdminOrStaff(info, staffRooms, roomId)
        if staffRooms and roomId and staffRooms[roomId] then
            return true
        end
        if type(info) ~= "table" then return false end
        return info.adminSlot == true
            or info.agencySlot == true
            or info.story == true
            or info.darkWork == true
            or info.hasAdmin == true
            or info.hasStaff == true
            or (tonumber(info.adminCount) or 0) > 0
            or (tonumber(info.staffCount) or 0) > 0
    end

    local function isJoinableRpRoom(info, staffRooms, fullUntil)
        if type(info) ~= "table" then return false, 0, false end
        local rid = tonumber(info.id) or tonumber(info.roomId)
        local hasStaff = hasRoomAdminOrStaff(info, staffRooms, rid)
        if hasStaff then
            return false, 0, true
        end
        if fullUntil and rid and (fullUntil[rid] or 0) > os.clock() then
            return false, tonumber(info.max) or 90, false
        end
        if info.unknown == true or info.canJoin ~= true or info.locked == true or info.online == false then
            return false, 0, false
        end
        local cnt = tonumber(info.actual) or tonumber(info.count) or tonumber(info.players) or tonumber(info.playerCount) or 0
        local maxP = tonumber(info.max) or tonumber(info.maxPlayers) or 90
        return cnt < maxP, cnt, false
    end

    local function buildRpRoomIndex(data)
        local byId = {}
        local staffRooms = {}
        if type(data) ~= "table" then return byId, staffRooms, 150 end

        if type(data.staff) == "table" then
            for _, st in ipairs(data.staff) do
                if type(st) == "table" then
                    local rid = tonumber(st.roomId)
                    if rid and rid > 0 then
                        staffRooms[rid] = true
                    end
                end
            end
        end

        local maxSeenId = 150
        if type(data.rooms) == "table" then
            for k, info in pairs(data.rooms) do
                if type(info) == "table" then
                    local rid = tonumber(info.id) or tonumber(info.roomId) or tonumber(k)
                    if rid and rid > 0 then
                        byId[rid] = info
                        if rid > maxSeenId then maxSeenId = rid end
                    end
                end
            end
        end
        return byId, staffRooms, maxSeenId
    end

    function K.AutoJoinConfiguredRoom()
        if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
            return
        end
        local cfg = getCfg()
        local rawType = cfg.room_type
        if type(rawType) == "table" then rawType = rawType[1] end
        local roomType = tostring(rawType or "roleplay"):lower()
        if roomType ~= "" and roomType ~= "roleplay" and roomType ~= "rp" then
            return
        end

        local rawNum = (cfg.room_number ~= nil) and cfg.room_number or cfg.Room_Number
        if type(rawNum) == "table" then rawNum = rawNum[1] end
        local targetRoomId = tonumber(rawNum)
        if targetRoomId and targetRoomId <= 0 then
            targetRoomId = nil
        end

        local roomRemote = ReplicatedStorage:WaitForChild("SaimaiRoomRemote", 8)
        if not (roomRemote and roomRemote:IsA("RemoteEvent")) then
            return
        end

        local function isInLobbyState()
            if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
                return false
            end
            if LocalPlayer:GetAttribute("SaimaiInLobby") == true then
                return true
            end
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            local rb = pg and pg:FindFirstChild("SaimaiRoomBrowser")
            return (rb ~= nil and rb:IsA("ScreenGui") and rb.Enabled == true)
        end

        local detectDeadline = os.clock() + 6.0
        while os.clock() < detectDeadline and not isInLobbyState() do
            if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
                return
            end
            RunService.Heartbeat:Wait()
        end
        if not isInLobbyState() then
            return
        end

        local fullUntil = {}
        local lastRoomsSnapshot = nil
        local snapshotSeq = 0
        local lastJoinOutcome = nil -- { type = "error"|"retry"|"tp_failed", roomId = ..., full = ..., locked = ..., seconds = ..., seq = ... }
        local outcomeSeq = 0

        local remoteConn = roomRemote.OnClientEvent:Connect(function(ev, data)
            if ev == "rpRoomsData" and type(data) == "table" and type(data.rooms) == "table" then
                lastRoomsSnapshot = data
                snapshotSeq += 1
            elseif ev == "rpError" and type(data) == "table" then
                outcomeSeq += 1
                lastJoinOutcome = {
                    type = "error",
                    roomId = tonumber(data.roomId),
                    full = data.full == true,
                    locked = data.locked == true,
                    joining = data.joining == true,
                    seq = outcomeSeq,
                }
            elseif ev == "rpRetry" and type(data) == "table" then
                outcomeSeq += 1
                lastJoinOutcome = {
                    type = "retry",
                    roomId = tonumber(data.roomId),
                    seconds = tonumber(data.seconds) or 0,
                    seq = outcomeSeq,
                }
            end
        end)

        local tpFailConn = TeleportService.TeleportInitFailed:Connect(function()
            outcomeSeq += 1
            lastJoinOutcome = { type = "tp_failed", seq = outcomeSeq }
        end)

        local function cleanupJoinConns()
            pcall(function() remoteConn:Disconnect() end)
            pcall(function() tpFailConn:Disconnect() end)
        end

        while LocalPlayer.Parent and isInLobbyState() do
            local reqSeq = snapshotSeq
            pcall(function() roomRemote:FireServer("rpRooms") end)

            local waitDeadline = os.clock() + 3.5
            while snapshotSeq == reqSeq and os.clock() < waitDeadline and isInLobbyState() do
                RunService.Heartbeat:Wait()
            end

            if not isInLobbyState() then
                cleanupJoinConns()
                return
            end

            local data = lastRoomsSnapshot
            local byId, staffRooms, maxSeenId = buildRpRoomIndex(data)
            local roomState = K.LoadRoomState()
            local avoidedChanged = false

            -- Pre-mark any room confirmed to have staff/admin in this snapshot
            for rid in pairs(staffRooms) do
                if not roomState.avoided[tostring(rid)] then
                    roomState.avoided[tostring(rid)] = os.time() + AVOID_DURATION_SEC
                    avoidedChanged = true
                end
            end

            local picked = nil
            local waitDelay = 0.45

            if data and data.status == "unknown" then
                waitDelay = 0.35
            elseif targetRoomId then
                local startScan = K.PickNextRoomId(targetRoomId, roomState.avoided, maxSeenId)
                if not startScan then
                    roomState.avoided = {}
                    avoidedChanged = true
                    startScan = targetRoomId
                end

                local minId = 100
                local maxId = math.max(150, maxSeenId)
                local span = (maxId - minId) + 1
                local base = math.clamp(math.floor(startScan), minId, maxId)

                for offset = 0, span - 1 do
                    local candidate = minId + ((base - minId + offset) % span)
                    if not roomState.avoided[tostring(candidate)] then
                        local info = byId[candidate]
                        local ok, _, hasStaff = isJoinableRpRoom(info, staffRooms, fullUntil)
                        if hasStaff then
                            roomState.avoided[tostring(candidate)] = os.time() + AVOID_DURATION_SEC
                            avoidedChanged = true
                        elseif ok then
                            picked = candidate
                            break
                        else
                            -- Target room exists and is full/offline without admin: wait & retry target room instead of hopping away unless it's locked
                            if type(info) == "table" and info.locked ~= true and info.online ~= false then
                                waitDelay = 0.5
                                break
                            end
                        end
                    end
                end
            else
                local candidates = {}
                for roomId = 100, math.max(150, maxSeenId) do
                    if not roomState.avoided[tostring(roomId)] then
                        local info = byId[roomId]
                        local ok, cnt, hasStaff = isJoinableRpRoom(info, staffRooms, fullUntil)
                        if hasStaff then
                            roomState.avoided[tostring(roomId)] = os.time() + AVOID_DURATION_SEC
                            avoidedChanged = true
                        elseif ok then
                            table.insert(candidates, { id = roomId, count = cnt or 0 })
                        end
                    end
                end
                if #candidates > 0 then
                    table.sort(candidates, function(a, b)
                        if a.count ~= b.count then return a.count < b.count end
                        return a.id < b.id
                    end)
                    picked = candidates[1].id
                end
            end

            if avoidedChanged then
                K.SaveRoomState(roomState)
            end

            if picked then
                roomState.lastRoomId = picked
                K.SaveRoomState(roomState)

                local joinOutcomeSeq = outcomeSeq
                pcall(function()
                    roomRemote:FireServer("rpJoin", { roomId = picked })
                end)

                local joinDeadline = os.clock() + 8.0
                while os.clock() < joinDeadline and isInLobbyState() do
                    if outcomeSeq ~= joinOutcomeSeq and lastJoinOutcome then
                        local out = lastJoinOutcome
                        if out.type == "error" and (not out.roomId or out.roomId == picked) then
                            if out.full then
                                fullUntil[picked] = os.clock() + 12
                            end
                            waitDelay = 0.15
                            break
                        elseif out.type == "tp_failed" then
                            waitDelay = 0.25
                            break
                        elseif out.type == "retry" and (not out.roomId or out.roomId == picked) then
                            local extra = math.clamp(out.seconds or 0, 0, 4.0)
                            if extra > 0 then
                                joinDeadline = math.max(joinDeadline, os.clock() + extra + 2.0)
                            end
                            joinOutcomeSeq = outcomeSeq
                        end
                    end
                    RunService.Heartbeat:Wait()
                end
            end

            if not isInLobbyState() then
                cleanupJoinConns()
                return
            end
            task.wait(waitDelay)
        end

        cleanupJoinConns()
    end
end

pcall(K.AutoJoinConfiguredRoom)

-- ============================================================================
-- 4. FPS Boost & Background Anti-AFK (Step 2)
-- ============================================================================
do
    function K.StartFPSBoost()
        local cfg = getCfg()
        if cfg.EnableLockFps and type(setfpscap) == "function" then
            pcall(setfpscap, math.max(10, math.floor(tonumber(cfg.LockFpsAmount) or 30)))
        end
        if cfg.FpsBoost == false then
            return
        end

        pcall(function()
            local r = settings().Rendering
            r.QualityLevel = Enum.QualityLevel.Level01
            r.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01
            pcall(function() r.EagerBulkExecution = false end)
            pcall(function() r.EditQualityLevel = Enum.QualityLevel.Level01 end)
        end)

        pcall(function()
            local ugs = UserSettings():GetService("UserGameSettings")
            ugs.SavedQualityLevel = Enum.SavedQualitySetting.QualityLevel1
        end)

        pcall(function()
            local ms = game:GetService("MaterialService")
            ms.Use2022Materials = false
        end)

        local function applyPotatoLightingProps()
            pcall(function()
                Lighting.GlobalShadows = false
                Lighting.FogStart = 9e9
                Lighting.FogEnd = 9e9
                Lighting.EnvironmentDiffuseScale = 0
                Lighting.EnvironmentSpecularScale = 0
                pcall(function() Lighting.ShadowSoftness = 0 end)
            end)
        end
        applyPotatoLightingProps()
        if type(sethiddenproperty) == "function" then
            local okTech = pcall(sethiddenproperty, Lighting, "Technology", Enum.Technology.Compatibility)
            if not okTech then
                pcall(sethiddenproperty, Lighting, "Technology", Enum.Technology.Voxel)
            end
        end
        addConn(Lighting:GetPropertyChangedSignal("GlobalShadows"):Connect(function()
            if K.running and Lighting.GlobalShadows then
                pcall(function() Lighting.GlobalShadows = false end)
            end
        end))

        local function disableLightingChild(child)
            if not child then return end
            if child:IsA("PostEffect") then
                pcall(function() child.Enabled = false end)
            elseif child:IsA("Atmosphere") then
                pcall(function()
                    child.Density = 0
                    child.Offset = 0
                    child.Haze = 0
                    child.Glare = 0
                end)
            elseif child:IsA("Clouds") then
                pcall(function()
                    child.Enabled = false
                    child.Cover = 0
                end)
            elseif child:IsA("Sky") then
                pcall(function()
                    child.CelestialBodiesShown = false
                    child.StarCount = 0
                end)
            end
        end
        for _, c in ipairs(Lighting:GetChildren()) do
            disableLightingChild(c)
        end
        addConn(Lighting.ChildAdded:Connect(disableLightingChild))

        local terrain = Workspace:FindFirstChildOfClass("Terrain")
        local function applyPotatoTerrainProps(t)
            if not t then return end
            pcall(function()
                t.Decoration = false
                t.WaterWaveSize = 0
                t.WaterWaveSpeed = 0
                t.WaterReflectance = 0
                t.WaterTransparency = 0
            end)
            if type(sethiddenproperty) == "function" then
                pcall(sethiddenproperty, t, "Decoration", false)
            end
        end
        applyPotatoTerrainProps(terrain)

        local optimized = setmetatable({}, { __mode = "k" })
        local function isDrivingPhase()
            local ph = K.state.phase
            return ph == "DRIVE_TO_FISH" or ph == "SELL"
        end
        local function optimizeVisualInstance(inst, lightMode)
            if not inst or not inst.Parent or optimized[inst] then return end
            if terrain and inst == terrain then return end
            optimized[inst] = true
            local myChar = LocalPlayer.Character
            local isMyChar = myChar ~= nil and inst:IsDescendantOf(myChar)

            if inst:IsA("BasePart") then
                inst.CastShadow = false
                inst.Reflectance = 0
                if not lightMode then
                    inst.Material = Enum.Material.SmoothPlastic
                    if inst:IsA("MeshPart") then
                        inst.TextureID = ""
                        pcall(function() inst.RenderFidelity = Enum.RenderFidelity.Performance end)
                    end
                end
            elseif not lightMode and (inst:IsA("SurfaceAppearance") or inst:IsA("MaterialVariant")) then
                pcall(function() inst:Destroy() end)
            elseif not lightMode and inst:IsA("SpecialMesh") then
                inst.TextureId = ""
            elseif not lightMode and (inst:IsA("Decal") or inst:IsA("Texture")) then
                inst.Transparency = 1
            elseif inst:IsA("ParticleEmitter") then
                inst.Enabled = false
                inst.Rate = 0
            elseif inst:IsA("Trail") or inst:IsA("Beam") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") then
                inst.Enabled = false
            elseif inst:IsA("Explosion") then
                pcall(function() inst.Visible = false end)
            elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
                inst.Enabled = false
                pcall(function() inst.Shadows = false end)
            elseif inst:IsA("Highlight") then
                pcall(function() inst.Enabled = false end)
            elseif not isMyChar and (inst:IsA("SurfaceGui") or inst:IsA("BillboardGui")) then
                pcall(function() inst.Enabled = false end)
            elseif not isMyChar and inst:IsA("Sound") then
                pcall(function()
                    inst.Volume = 0
                    inst.Playing = false
                end)
            elseif not isMyChar and not lightMode and inst:IsA("Shirt") then
                pcall(function() inst.ShirtTemplate = "" end)
            elseif not isMyChar and not lightMode and inst:IsA("Pants") then
                pcall(function() inst.PantsTemplate = "" end)
            elseif not isMyChar and not lightMode and inst:IsA("ShirtGraphic") then
                pcall(function() inst.Graphic = "" end)
            end
        end

        task.spawn(function()
            local all = Workspace:GetDescendants()
            local t0 = os.clock()
            for i = 1, #all do
                if not K.running then return end
                optimizeVisualInstance(all[i], false)
                if (i % 180) == 0 or (os.clock() - t0) >= 0.002 then
                    task.wait()
                    t0 = os.clock()
                end
            end
            applyPotatoLightingProps()
            applyPotatoTerrainProps(Workspace:FindFirstChildOfClass("Terrain"))
        end)

        local pendingQueue = {}
        local queueHead = 1
        local queueTail = 0
        local drainConn = nil
        local function drainQueue()
            local count = 0
            local t0 = os.clock()
            local lightMode = isDrivingPhase()
            while queueHead <= queueTail and count < 45 do
                if not K.running then break end
                local obj = pendingQueue[queueHead]
                pendingQueue[queueHead] = nil
                queueHead = queueHead + 1
                optimizeVisualInstance(obj, lightMode)
                count = count + 1
                if (count % 12) == 0 and (os.clock() - t0) >= 0.0015 then
                    break
                end
            end
            if queueHead > queueTail then
                if queueTail > 0 then
                    table.clear(pendingQueue)
                end
                queueHead = 1
                queueTail = 0
                if drainConn then
                    drainConn:Disconnect()
                    drainConn = nil
                end
            end
        end

        addConn(Workspace.DescendantAdded:Connect(function(inst)
            if not K.running then return end
            queueTail = queueTail + 1
            pendingQueue[queueTail] = inst
            if not drainConn then
                drainConn = RunService.Heartbeat:Connect(drainQueue)
            end
        end))
        addConn({
            Disconnect = function()
                if drainConn then
                    pcall(function() drainConn:Disconnect() end)
                    drainConn = nil
                end
                table.clear(pendingQueue)
                queueHead = 1
                queueTail = 0
            end,
        })
    end

    do
        local bsGui, toggleGui, toggleBtn = nil, nil, nil
        local manualHidden = false
        local pauseReasons = {}
        local lastAppliedRender = nil

        local function getHudParentGui()
            local p = nil
            if type(gethui) == "function" then
                local ok, res = pcall(gethui)
                if ok and typeof(res) == "Instance" then p = res end
            end
            if not p then
                p = CoreGui or LocalPlayer:FindFirstChildOfClass("PlayerGui")
            end
            return p
        end

        local function destroyBlackScreenGuis()
            pcall(function() RunService:Set3dRenderingEnabled(true) end)
            lastAppliedRender = true
            if bsGui then pcall(function() bsGui:Destroy() end); bsGui = nil end
            if toggleGui then pcall(function() toggleGui:Destroy() end); toggleGui = nil end
            toggleBtn = nil
        end

        local function refreshBlackScreenState()
            local cfg = getCfg()
            local enabledByCfg = (cfg.BlackScreen == true) and K.running and not K.panicTriggered
            if not enabledByCfg then
                destroyBlackScreenGuis()
                return
            end
            local isPaused = next(pauseReasons) ~= nil
            local shouldRenderBlack = (not manualHidden) and (not isPaused)
            if bsGui and bsGui.Parent then
                bsGui.Enabled = shouldRenderBlack
            end
            if toggleBtn and toggleBtn.Parent then
                if manualHidden then
                    toggleBtn.Text = "เปิดจอดำ (BlackScreen)"
                elseif isPaused then
                    toggleBtn.Text = "จอดำหยุดชั่วคราว (UI)"
                else
                    toggleBtn.Text = "ปิดจอดำชั่วคราว"
                end
            end
            local want3d = not shouldRenderBlack
            if lastAppliedRender ~= want3d then
                lastAppliedRender = want3d
                pcall(function() RunService:Set3dRenderingEnabled(want3d) end)
            end
        end

        function K.SetBlackScreenPaused(reason, paused)
            if not reason then return end
            if paused then
                pauseReasons[reason] = true
            else
                pauseReasons[reason] = nil
            end
            refreshBlackScreenState()
        end

        function K.Restore3dRendering()
            table.clear(pauseReasons)
            manualHidden = false
            destroyBlackScreenGuis()
        end

        function K.StartBlackScreen()
            local parentGui = getHudParentGui()
            if parentGui then
                for _, oldName in ipairs({ "DuckX_BlackScreenGui", "DuckX_BlackScreenToggleGui" }) do
                    local old = parentGui:FindFirstChild(oldName)
                    if old then pcall(function() old:Destroy() end) end
                end
            end
            if getCfg().BlackScreen ~= true or not K.running or K.panicTriggered then
                destroyBlackScreenGuis()
                return
            end
            if not parentGui then return end

            bsGui = Instance.new("ScreenGui")
            bsGui.Name = "DuckX_BlackScreenGui"
            bsGui.ResetOnSpawn = false
            bsGui.IgnoreGuiInset = true
            bsGui.DisplayOrder = 40 -- Strictly below DuckX_StatusToastHud (DisplayOrder = 100)
            bsGui.Enabled = false
            bsGui.Parent = parentGui

            local backdrop = Instance.new("Frame")
            backdrop.Name = "Backdrop"
            backdrop.Size = UDim2.fromScale(1, 1)
            backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
            backdrop.BackgroundTransparency = 0
            backdrop.BorderSizePixel = 0
            backdrop.Active = false
            backdrop.Parent = bsGui

            toggleGui = Instance.new("ScreenGui")
            toggleGui.Name = "DuckX_BlackScreenToggleGui"
            toggleGui.ResetOnSpawn = false
            toggleGui.IgnoreGuiInset = true
            toggleGui.DisplayOrder = 101
            toggleGui.Parent = parentGui

            toggleBtn = Instance.new("TextButton")
            toggleBtn.Name = "ToggleBlackScreenBtn"
            toggleBtn.AnchorPoint = Vector2.new(1, 1)
            toggleBtn.Position = UDim2.new(1, -14, 1, -14)
            toggleBtn.Size = UDim2.fromOffset(172, 30)
            toggleBtn.BackgroundColor3 = Color3.fromHex("101824")
            toggleBtn.BackgroundTransparency = 0.12
            toggleBtn.BorderSizePixel = 0
            toggleBtn.Font = Enum.Font.GothamBold
            toggleBtn.TextSize = 12
            toggleBtn.TextColor3 = Color3.fromHex("7EE8FF")
            toggleBtn.Text = "ปิดจอดำชั่วคราว"
            toggleBtn.AutoButtonColor = true
            toggleBtn.Parent = toggleGui
            Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 6)
            local stroke = Instance.new("UIStroke")
            stroke.Color = Color3.fromHex("7EE8FF")
            stroke.Thickness = 1
            stroke.Transparency = 0.45
            stroke.Parent = toggleBtn

            addConn(toggleBtn.Activated:Connect(function()
                manualHidden = not manualHidden
                refreshBlackScreenState()
            end))

            local function syncFishCheckPause()
                local fcOpen = LocalPlayer:GetAttribute("SaimaiFishCheckOpen") == true or (K.fish and K.fish.checkActive == true)
                K.SetBlackScreenPaused("fish_check", fcOpen and true or false)
            end
            addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiFishCheckOpen"):Connect(syncFishCheckPause))

            addConn({ Disconnect = destroyBlackScreenGuis })
            refreshBlackScreenState()
        end
    end

    function K.StartStatusHUD()
        local TweenService = game:GetService("TweenService")
        local parentGui = nil
        if type(gethui) == "function" then
            local ok, res = pcall(gethui)
            if ok and typeof(res) == "Instance" then parentGui = res end
        end
        if not parentGui then
            local ok, cg = pcall(function() return game:GetService("CoreGui") end)
            if ok and typeof(cg) == "Instance" then parentGui = cg end
        end
        if not parentGui then
            parentGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        end
        if not parentGui then return end

        local oldHud = parentGui:FindFirstChild("DuckX_StatusToastHud")
        if oldHud then pcall(function() oldHud:Destroy() end) end

        local fontBold = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold)
        local fontMed = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)
        local bgBase = Color3.fromHex("080E19")
        local slotBg = Color3.fromHex("101824")
        local trackBg = Color3.fromHex("151A26")

        local PHASE_META = {
            FISHING        = { kicker = "FISHING",        glyph = "✓", color = Color3.fromHex("7EE8FF"), desc = "กำลังตกปลาอัตโนมัติ (รอปลากินเหยื่อ)" },
            FISH_SELL      = { kicker = "SELL FISH",      glyph = "$", color = Color3.fromHex("7EE8FF"), desc = "กำลังเดินทางไปขายปลาที่ NPC รับซื้อปลา" },
            BUY_FISH_GEAR  = { kicker = "VENDING",        glyph = "+", color = Color3.fromHex("88C8FF"), desc = "กำลังซื้อเบ็ด / เหยื่อ / โค้ก ที่ตู้ Vending" },
            PREP_CAR       = { kicker = "VEHICLE",        glyph = "►", color = Color3.fromHex("FFD86B"), desc = "กำลังเตรียมรถ ตรวจสภาพและเติมน้ำมัน" },
            DRIVE_TO_FISH  = { kicker = "DRIVING",        glyph = "►", color = Color3.fromHex("FFD86B"), desc = "กำลังขับรถไปยังจุดเก็บรถใกล้สะพาน" },
            TP_TO_FISH     = { kicker = "TRAVEL",         glyph = "►", color = Color3.fromHex("88C8FF"), desc = "กำลังเดินทางไปยังโซนตกปลา" },
            WALK_TO_FISH   = { kicker = "WALKING",        glyph = "►", color = Color3.fromHex("88C8FF"), desc = "กำลังเดิน/วิ่งไปยังจุดตกปลาริมสะพาน" },
            GARDEN_FILL    = { kicker = "GARDEN • WATER", glyph = "•", color = Color3.fromHex("7EE8FF"), desc = "กำลังเดินไปเติมน้ำทะเลใส่ถังรดน้ำ" },
            GARDEN_PLANT   = { kicker = "GARDEN • PLANT", glyph = "+", color = Color3.fromHex("7EE8FF"), desc = "กำลังเดินไปวางแปลงและปลูกแครอท" },
            GARDEN_WATER   = { kicker = "GARDEN • CARE",  glyph = "•", color = Color3.fromHex("88C8FF"), desc = "กำลังรดน้ำแปลงแครอท" },
            GARDEN_FEED    = { kicker = "GARDEN • CARE",  glyph = "•", color = Color3.fromHex("88C8FF"), desc = "กำลังใส่ปุ๋ยบำรุงแปลงแครอท" },
            GARDEN_HARVEST = { kicker = "GARDEN • HARVEST", glyph = "✓", color = Color3.fromHex("7EE8FF"), desc = "กำลังเก็บเกี่ยวแครอทที่โตเต็มที่แล้ว" },
            GARDEN_RESTORE = { kicker = "GARDEN • RESTORE", glyph = "!", color = Color3.fromHex("FFD86B"), desc = "กำลังวางแปลงแครอทที่ถูกเก็บคืน" },
            GARDEN_SELL    = { kicker = "GARDEN • SELL",  glyph = "$", color = Color3.fromHex("7EE8FF"), desc = "กำลังนำแครอทไปขายที่ตลาด" },
            AUTO_EAT       = { kicker = "HUNGER",         glyph = "!", color = Color3.fromHex("FFD86B"), desc = "ความหิวต่ำ — กำลังดื่ม Coke เติมพลัง" },
            AUTO_AVATAR    = { kicker = "AVATAR",         glyph = "✓", color = Color3.fromHex("88C8FF"), desc = "กำลังตรวจสอบและแต่งตัวอัตโนมัติ" },
            NEW_ACC_READY    = { kicker = "SETUP • WAIT",     glyph = "•", color = Color3.fromHex("88C8FF"), desc = "กำลังรอเข้าเมืองและตรวจสอบ UI เริ่มต้น" },
            NEW_ACC_BOXES    = { kicker = "SETUP • BOXES",    glyph = "+", color = Color3.fromHex("7EE8FF"), desc = "กำลังตรวจสอบและเปิดกล่องเริ่มต้นในกระเป๋า" },
            REWARD_POPUP     = { kicker = "SETUP • REWARD",   glyph = "✓", color = Color3.fromHex("7EE8FF"), desc = "กำลังกดรับของรางวัลจากหน้าต่าง RewardFX" },
            NEW_ACC_SETTINGS = { kicker = "SETUP • SETTINGS", glyph = "•", color = Color3.fromHex("88C8FF"), desc = "กำลังตั้งค่ากราฟิก Ultra-Low, ประหยัด, FOV 100°" },
            RESPAWN        = { kicker = "RESPAWN",        glyph = "!", color = Color3.fromHex("FF6B94"), desc = "ตัวละครตาย — กำลังรอฟื้นตัวอัตโนมัติ" },
            PANIC_HOP      = { kicker = "EMERGENCY",      glyph = "×", color = Color3.fromHex("FF6B94"), desc = "ตรวจพบ Staff/Admin — กำลังย้ายเซิร์ฟเวอร์หนี" },
            PREP           = { kicker = "PREPARING",      glyph = "i", color = Color3.fromHex("88C8FF"), desc = "กำลังเตรียมระบบเริ่มต้นและตรวจสอบอุปกรณ์" },
            IDLE           = { kicker = "IDLE",           glyph = "i", color = Color3.fromHex("88C8FF"), desc = "พร้อมทำงาน — รอเริ่มรอบฟาร์มถัดไป" },
            ERROR          = { kicker = "ERROR",          glyph = "×", color = Color3.fromHex("FF6B94"), desc = "เกิดข้อผิดพลาดระหว่างทำงาน" },
        }

        local gui = Instance.new("ScreenGui")
        gui.Name = "DuckX_StatusToastHud"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 100
        gui.IgnoreGuiInset = false
        gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        gui.Parent = parentGui

        local initColor = PHASE_META.IDLE.color
        local cardBg = Instance.new("Frame")
        cardBg.Name = "CardBg"
        cardBg.AnchorPoint = Vector2.new(0.5, 0)
        cardBg.Position = UDim2.new(0.5, 0, 0, 8)
        cardBg.AutomaticSize = Enum.AutomaticSize.X
        cardBg.Size = UDim2.fromOffset(0, 54)
        cardBg.BackgroundColor3 = bgBase:Lerp(initColor, 0.045)
        cardBg.BackgroundTransparency = 0.08
        cardBg.BorderSizePixel = 0
        cardBg.ClipsDescendants = false
        cardBg.Parent = gui

        local cardConstraint = Instance.new("UISizeConstraint")
        cardConstraint.MinSize = Vector2.new(310, 54)
        cardConstraint.MaxSize = Vector2.new(470, 58)
        cardConstraint.Parent = cardBg

        local brackets = {}
        local function addBracket(ax, ay, px, py, w, h)
            local b = Instance.new("Frame")
            b.AnchorPoint = Vector2.new(ax, ay)
            b.Position = UDim2.fromScale(px, py)
            b.Size = UDim2.fromOffset(w, h)
            b.BackgroundColor3 = initColor
            b.BorderSizePixel = 0
            b.ZIndex = 8
            b.Parent = cardBg
            table.insert(brackets, b)
        end
        addBracket(0, 0, 0, 0, 10, 2)
        addBracket(0, 0, 0, 0, 2, 10)
        addBracket(1, 1, 1, 1, 10, 2)
        addBracket(1, 1, 1, 1, 2, 10)

        local body = Instance.new("Frame")
        body.Name = "Body"
        body.AutomaticSize = Enum.AutomaticSize.X
        body.Size = UDim2.new(0, 0, 1, 0)
        body.BackgroundTransparency = 1
        body.ZIndex = 2
        body.Parent = cardBg

        local pad = Instance.new("UIPadding")
        pad.PaddingTop = UDim.new(0, 7)
        pad.PaddingBottom = UDim.new(0, 9)
        pad.PaddingLeft = UDim.new(0, 11)
        pad.PaddingRight = UDim.new(0, 14)
        pad.Parent = body

        local bodyLayout = Instance.new("UIListLayout")
        bodyLayout.FillDirection = Enum.FillDirection.Horizontal
        bodyLayout.VerticalAlignment = Enum.VerticalAlignment.Center
        bodyLayout.Padding = UDim.new(0, 10)
        bodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
        bodyLayout.Parent = body

        local emblem = Instance.new("Frame")
        emblem.Name = "EmblemSlot"
        emblem.LayoutOrder = 1
        emblem.Size = UDim2.fromOffset(28, 28)
        emblem.BackgroundColor3 = slotBg
        emblem.BackgroundTransparency = 0.06
        emblem.BorderSizePixel = 0
        emblem.ZIndex = 3
        emblem.Parent = body
        Instance.new("UICorner", emblem).CornerRadius = UDim.new(0, 2)

        local emblemStroke = Instance.new("UIStroke")
        emblemStroke.Color = initColor
        emblemStroke.Thickness = 1
        emblemStroke.Transparency = 0.34
        emblemStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        emblemStroke.Parent = emblem

        local glyphLbl = Instance.new("TextLabel")
        glyphLbl.Size = UDim2.fromScale(1, 1)
        glyphLbl.BackgroundTransparency = 1
        glyphLbl.Text = "i"
        glyphLbl.FontFace = fontBold
        glyphLbl.TextSize = 15
        glyphLbl.TextColor3 = initColor
        glyphLbl.TextXAlignment = Enum.TextXAlignment.Center
        glyphLbl.TextYAlignment = Enum.TextYAlignment.Center
        glyphLbl.ZIndex = 6
        glyphLbl.Parent = emblem

        local content = Instance.new("Frame")
        content.Name = "Content"
        content.LayoutOrder = 2
        content.AutomaticSize = Enum.AutomaticSize.X
        content.Size = UDim2.fromOffset(0, 36)
        content.BackgroundTransparency = 1
        content.ZIndex = 3
        content.Parent = body

        local contentConstraint = Instance.new("UISizeConstraint")
        contentConstraint.MinSize = Vector2.new(240, 36)
        contentConstraint.MaxSize = Vector2.new(404, 38)
        contentConstraint.Parent = content

        local contentLayout = Instance.new("UIListLayout")
        contentLayout.FillDirection = Enum.FillDirection.Vertical
        contentLayout.Padding = UDim.new(0, 2)
        contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
        contentLayout.Parent = content

        local topRow = Instance.new("Frame")
        topRow.LayoutOrder = 1
        topRow.AutomaticSize = Enum.AutomaticSize.X
        topRow.Size = UDim2.fromOffset(0, 14)
        topRow.BackgroundTransparency = 1
        topRow.ZIndex = 3
        topRow.Parent = content

        local topLayout = Instance.new("UIListLayout")
        topLayout.FillDirection = Enum.FillDirection.Horizontal
        topLayout.VerticalAlignment = Enum.VerticalAlignment.Center
        topLayout.Padding = UDim.new(0, 8)
        topLayout.SortOrder = Enum.SortOrder.LayoutOrder
        topLayout.Parent = topRow

        local kickerLbl = Instance.new("TextLabel")
        kickerLbl.LayoutOrder = 1
        kickerLbl.AutomaticSize = Enum.AutomaticSize.X
        kickerLbl.Size = UDim2.new(0, 0, 1, 0)
        kickerLbl.BackgroundTransparency = 1
        kickerLbl.Text = "DUCKX • IDLE"
        kickerLbl.FontFace = fontBold
        kickerLbl.TextSize = 11
        kickerLbl.TextColor3 = initColor
        kickerLbl.TextXAlignment = Enum.TextXAlignment.Left
        kickerLbl.ZIndex = 4
        kickerLbl.Parent = topRow

        local metaLbl = Instance.new("TextLabel")
        metaLbl.LayoutOrder = 2
        metaLbl.AutomaticSize = Enum.AutomaticSize.X
        metaLbl.Size = UDim2.new(0, 0, 1, 0)
        metaLbl.BackgroundTransparency = 1
        metaLbl.Text = ""
        metaLbl.FontFace = fontBold
        metaLbl.TextSize = 11
        metaLbl.TextColor3 = Color3.fromHex("A8C0D8")
        metaLbl.TextXAlignment = Enum.TextXAlignment.Left
        metaLbl.ZIndex = 4
        metaLbl.Parent = topRow

        local detailLbl = Instance.new("TextLabel")
        detailLbl.LayoutOrder = 2
        detailLbl.AutomaticSize = Enum.AutomaticSize.X
        detailLbl.Size = UDim2.fromOffset(240, 18)
        detailLbl.BackgroundTransparency = 1
        detailLbl.Text = "กำลังเตรียมระบบ..."
        detailLbl.FontFace = fontMed
        detailLbl.TextSize = 13
        detailLbl.TextColor3 = Color3.new(1, 1, 1)
        detailLbl.TextWrapped = false
        detailLbl.TextTruncate = Enum.TextTruncate.AtEnd
        detailLbl.TextXAlignment = Enum.TextXAlignment.Left
        detailLbl.ZIndex = 4
        detailLbl.Parent = content

        local detailConstraint = Instance.new("UISizeConstraint")
        detailConstraint.MinSize = Vector2.new(240, 18)
        detailConstraint.MaxSize = Vector2.new(404, 18)
        detailConstraint.Parent = detailLbl

        local track = Instance.new("Frame")
        track.Name = "Track"
        track.AnchorPoint = Vector2.new(0.5, 1)
        track.Position = UDim2.new(0.5, 0, 1, -2)
        track.Size = UDim2.new(1, -22, 0, 2)
        track.BackgroundColor3 = trackBg
        track.BorderSizePixel = 0
        track.ZIndex = 5
        track.Parent = cardBg

        local bar = Instance.new("Frame")
        bar.Name = "Bar"
        bar.Size = UDim2.fromScale(1, 1)
        bar.BackgroundColor3 = initColor
        bar.BorderSizePixel = 0
        bar.ZIndex = 6
        bar.Parent = track

        local function applyAccentColor(c)
            cardBg.BackgroundColor3 = bgBase:Lerp(c, 0.045)
            emblemStroke.Color = c
            glyphLbl.TextColor3 = c
            kickerLbl.TextColor3 = c
            bar.BackgroundColor3 = c
            for _, b in ipairs(brackets) do
                b.BackgroundColor3 = c
            end
        end

        local lastPhase = ""
        local lastCycles = -1
        local lastHunger = -1
        local lastProfit = -1
        local lastTravelRaw = "\0"
        local lastErrRaw = "\0"
        local lastFishSub = -2
        local pulseTween = nil

        task.spawn(function()
            while K.running and gui.Parent do
                local phase = tostring(K.state.phase or "IDLE")
                local hunger = math.floor(tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100)
                local cycles = tonumber(K.state.cycles) or 0
                local profit = tonumber(K.state.totalProfit) or 0
                local travelRaw = tostring(K.state.travelInfo or "")
                local errRaw = (phase == "ERROR") and tostring(K.state.lastError or "") or ""
                local fishSub = (phase == "FISHING" and travelRaw == "" and errRaw == "")
                    and (K.fish.inGame and 2 or (K.fish.casting and 1 or 0))
                    or -1

                if phase ~= lastPhase or cycles ~= lastCycles or hunger ~= lastHunger or profit ~= lastProfit
                    or travelRaw ~= lastTravelRaw or errRaw ~= lastErrRaw or fishSub ~= lastFishSub then
                    local meta = PHASE_META[phase] or PHASE_META.IDLE
                    local detailText = ""
                    if errRaw ~= "" then
                        detailText = "เกิดข้อผิดพลาด: " .. errRaw
                    elseif travelRaw ~= "" then
                        detailText = travelRaw
                    elseif phase == "FISHING" then
                        if fishSub == 2 then
                            detailText = "กำลังตกปลาอัตโนมัติ (กำลังเล่นมินิเกมดึงปลา)"
                        elseif fishSub == 1 then
                            detailText = "กำลังเหวี่ยงเบ็ด / รอปลากินเหยื่อ"
                        else
                            detailText = meta.desc
                        end
                    else
                        detailText = meta.desc
                    end

                    kickerLbl.Text = "DUCKX • " .. meta.kicker
                    metaLbl.Text = string.format("รอบ %d • หิว %d%% • +$%d", cycles, hunger, profit)
                    detailLbl.Text = detailText
                    glyphLbl.Text = meta.glyph

                    if phase ~= lastPhase then
                        lastPhase = phase
                        applyAccentColor(meta.color)
                        if pulseTween then pcall(function() pulseTween:Cancel() end) end
                        bar.Size = UDim2.new(0.25, 0, 1, 0)
                        pulseTween = TweenService:Create(bar, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                            Size = UDim2.new(1, 0, 1, 0),
                        })
                        pulseTween:Play()
                    end
                    lastCycles = cycles
                    lastHunger = hunger
                    lastProfit = profit
                    lastTravelRaw = travelRaw
                    lastErrRaw = errRaw
                    lastFishSub = fishSub
                end
                task.wait(0.25)
            end
        end)

        addConn({
            Disconnect = function()
                if pulseTween then pcall(function() pulseTween:Cancel() end) end
                pcall(function() gui:Destroy() end)
            end,
        })
    end

    function K.StartAntiAFK()
        local lastRealInputAt = os.clock()
        addConn(UserInputService.InputBegan:Connect(function(_, gp)
            if not gp then
                lastRealInputAt = os.clock()
            end
        end))
        addConn(LocalPlayer.Idled:Connect(function()
            if K.running and (os.clock() - lastRealInputAt) > 60 then
                pcall(function()
                    local cam = Workspace.CurrentCamera
                    local cf = cam and cam.CFrame or CFrame.new()
                    VirtualUser:CaptureController()
                    VirtualUser:Button2Down(Vector2.new(0, 0), cf)
                    task.wait(0.05)
                    VirtualUser:Button2Up(Vector2.new(0, 0), cf)
                end)
            end
        end))
    end
end

K.StartFPSBoost()
K.StartAntiAFK()

-- Stop here if we are still in Lobby (94073499984480) waiting for room teleport
if game.PlaceId ~= ROLEPLAY_PLACE_ID then
    K.Notify("DuckX Kaitun", "อยู่ใน Lobby กำลังรอเข้าห้อง Roleplay...", false, "lobby_wait", 10)
    _duckEnv._DuckX_KaitunCleanup = function()
        K.running = false
        if K.Restore3dRendering then pcall(K.Restore3dRendering) end
        for _, c in ipairs(K.connections) do
            pcall(function() c:Disconnect() end)
        end
        K.connections = {}
    end
    return
end

K.StartStatusHUD()
K.StartBlackScreen()
if getCfg().BlackScreen == true and K.SetBlackScreenPaused then
    K.SetBlackScreenPaused("init_new_acc", true)
end

-- ============================================================================
-- 5. Roleplay References, Mutexes & Shared Helpers
-- ============================================================================
local Shared = ReplicatedStorage:WaitForChild("Shared", 10)
local RPItems = safeRequire(Shared and Shared:FindFirstChild("RPItems"))
local RPSet2Config = safeRequire(Shared and Shared:FindFirstChild("RPSet2Config"))
local FarmSellConfig = safeRequire(Shared and Shared:FindFirstChild("FarmSellConfig"))
local DressingConfig = safeRequire(Shared and Shared:FindFirstChild("DressingConfig"))
local RPEconomyConfig = safeRequire(Shared and Shared:FindFirstChild("RPEconomyConfig"))
local VendingConfig = safeRequire(Shared and Shared:FindFirstChild("VendingConfig"))
local HungerConfig = safeRequire(Shared and Shared:FindFirstChild("HungerConfig"))
local VehicleWater = safeRequire(Shared and Shared:FindFirstChild("VehicleWater"))
local GpsRoute = safeRequire(Shared and Shared:FindFirstChild("GpsRoute"))
local PhoneConfig = safeRequire(Shared and Shared:FindFirstChild("Phone") and Shared.Phone:FindFirstChild("PhoneConfig"))

local FarmSellRemote = ReplicatedStorage:WaitForChild("SaimaiFarmSell", 10)
local RPSet2Folder = ReplicatedStorage:WaitForChild("RPSet2", 10)
local RPSet2Request = RPSet2Folder and RPSet2Folder:WaitForChild("Request", 10)
local RPSet2Push = RPSet2Folder and RPSet2Folder:WaitForChild("Push", 10)
local RPEconomyFolder = ReplicatedStorage:WaitForChild("RPEconomy", 10)
local RPEconomyRequest = RPEconomyFolder and RPEconomyFolder:WaitForChild("Request", 10)
local SaimaiVending = ReplicatedStorage:WaitForChild("SaimaiVending", 10)
local VendingReq = SaimaiVending and SaimaiVending:FindFirstChild("Request")
local VendingOpenEv = SaimaiVending and SaimaiVending:FindFirstChild("Open")
local PhoneRemotes = ReplicatedStorage:WaitForChild("PhoneRemotes", 10)
local BankRequest = PhoneRemotes and PhoneRemotes:FindFirstChild("BankRequest")
local BankEvent = PhoneRemotes and PhoneRemotes:FindFirstChild("BankEvent")
local CombatRemote = ReplicatedStorage:WaitForChild("CombatRemote", 10)
local SaimaiDressingRemote = ReplicatedStorage:FindFirstChild("SaimaiDressingRemote")
local VehicleGarageAction = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
local VehicleTrunk = ReplicatedStorage:FindFirstChild("VehicleTrunk")
local VehicleTrunkUpdate = ReplicatedStorage:FindFirstChild("VehicleTrunkUpdate")
local VehicleTrunkConfig = safeRequire(Shared and Shared:FindFirstChild("VehicleTrunkConfig"))
local SaimaiCarToolRemote = ReplicatedStorage:FindFirstChild("SaimaiCarToolRemote")
local SaimaiFuelCanBuy = ReplicatedStorage:FindFirstChild("SaimaiFuelCanBuy")
local SaimaiDeathRemote = ReplicatedStorage:FindFirstChild("SaimaiDeathRemote")
local RainbowRemotes = ReplicatedStorage:FindFirstChild("RainbowRemotes")
local UseSkinItem = RainbowRemotes and RainbowRemotes:FindFirstChild("UseSkinItem")
local SaimaiGardenFolder = ReplicatedStorage:FindFirstChild("SaimaiGarden")
local GardenRules = safeRequire(SaimaiGardenFolder and SaimaiGardenFolder:FindFirstChild("GardenRules"))
local GardenRequest = SaimaiGardenFolder and SaimaiGardenFolder:FindFirstChild("GardenRequest")
local GardenEvent = SaimaiGardenFolder and SaimaiGardenFolder:FindFirstChild("GardenEvent")

-- Global Priority Action Mutex & Economy Mutex (prevents all system collisions)
local Mutex = {
    physOwner = nil,
    physPriority = 0,
    ecoBusy = false,
}

function K.AcquirePhysical(owner, priority, timeoutSec)
    local prio = tonumber(priority) or 50
    local deadline = os.clock() + (tonumber(timeoutSec) or 30)
    while K.running and not K.panicTriggered do
        if Mutex.physOwner == nil or Mutex.physOwner == owner then
            Mutex.physOwner = owner
            Mutex.physPriority = prio
            return true
        end
        if os.clock() >= deadline then
            return false
        end
        task.wait(0.05)
    end
    return false
end

function K.ReleasePhysical(owner)
    if Mutex.physOwner == owner then
        Mutex.physOwner = nil
        Mutex.physPriority = 0
    end
end

function K.IsPhysicalBusyByOther(owner)
    return Mutex.physOwner ~= nil and Mutex.physOwner ~= owner
end

local RemoteGate = { lastAt = {}, blockedUntil = {} }
function RemoteGate.isRateLimitedMsg(msg)
    local s = tostring(msg or "")
    if s == "" then return false end
    local lo = s:lower()
    return s:find("ช้าลง", 1, true) ~= nil
        or s:find("เร็วเกิน", 1, true) ~= nil
        or s:find("รอสักครู่", 1, true) ~= nil
        or lo:find("rate", 1, true) ~= nil
        or lo:find("cooldown", 1, true) ~= nil
        or lo:find("too_fast", 1, true) ~= nil
end

function RemoteGate.bumpCooldown(key, extraSec)
    if not key then return end
    local waitUntil = os.clock() + math.max(0.1, tonumber(extraSec) or 0.45)
    if waitUntil > (RemoteGate.blockedUntil[key] or 0) then
        RemoteGate.blockedUntil[key] = waitUntil
    end
end

function RemoteGate.waitCooldown(key, minGap)
    local gap = tonumber(minGap) or 0.25
    local prev = RemoteGate.lastAt[key] or 0
    local targetAt = math.max(prev + gap, RemoteGate.blockedUntil[key] or 0)
    local rem = targetAt - os.clock()
    if rem > 0 then
        sleepCancelable(rem, false)
    end
    RemoteGate.lastAt[key] = os.clock()
end

-- ============================================================================
-- 6. Character Status, Inventory, Money & Coordinates
-- ============================================================================
local BLOCKING_ATTRS = {
    "SaimaiCraftOpen",
    "SaimaiOreUIOpen",
    "SaimaiInventoryOpen",
    "SaimaiVendingOpen",
    "SaimaiDressingOpen",
    "SaimaiGardenInput",
    "RainbowMenuOpen",
    "SaimaiAdminOpen",
    "SaimaiMobileEditOpen",
    "SaimaiKeybindCapturing",
    "SaimaiBusy",
}

local FISH_IDS = (RPSet2Config and RPSet2Config.Fishing and RPSet2Config.Fishing.FishOrder)
    or { "Fish", "Mackerel", "Squid", "Salmon", "Crab", "Tuna", "Shark", "Treasure" }

function K.CountItem(id)
    if RPItems and type(RPItems.getItemCountFromPlayer) == "function" then
        local ok, cnt = pcall(RPItems.getItemCountFromPlayer, LocalPlayer, id)
        if ok and type(cnt) == "number" then
            return cnt
        end
    end
    return tonumber(LocalPlayer:GetAttribute("SaimaiBagItem_" .. tostring(id))) or 0
end

local VENDING_MAX_BY_ID = {}
if VendingConfig and type(VendingConfig.Items) == "table" then
    for _, item in ipairs(VendingConfig.Items) do
        if type(item) == "table" and item.id and item.max then
            VENDING_MAX_BY_ID[item.id] = tonumber(item.max)
        end
    end
end

function K.GetLimit(id)
    if id == "Carrot" then
        return (GardenRules and tonumber(GardenRules.bag)) or 25
    end
    if RPItems and RPItems.CarryLimits and RPItems.CarryLimits[id] then
        return tonumber(RPItems.CarryLimits[id]) or 50
    end
    if VENDING_MAX_BY_ID[id] then
        return VENDING_MAX_BY_ID[id]
    end
    if id == "Coke" or id == "Water" or id == "Tea" then
        return 20
    end
    return (RPItems and tonumber(RPItems.OreLimit)) or 50
end

function K.GetCash()
    local attrCash = LocalPlayer:GetAttribute("Cash")
    if type(attrCash) == "number" then return math.floor(attrCash) end
    local pd = LocalPlayer:FindFirstChild("PlayerData")
    local cv = pd and pd:FindFirstChild("Cash")
    if cv and cv:IsA("ValueBase") then return math.floor(tonumber(cv.Value) or 0) end
    return 0
end

do
    local cachedBank = nil
    local cachedBankAt = 0

    function K.InvalidateBankCache()
        -- Only expire freshness timestamp; never wipe cachedBank to nil so transient init hiccups never report $0
        cachedBankAt = 0
    end

    function K.SetCachedBank(val)
        if type(val) == "number" then
            cachedBank = math.floor(val)
            cachedBankAt = os.clock()
        end
    end

    function K.GetBank(forceRefresh)
        if not forceRefresh and cachedBank ~= nil and (os.clock() - cachedBankAt) < 2.5 then
            return cachedBank, true
        end
        if BankRequest and BankRequest:IsA("RemoteFunction") then
            local maxTries = forceRefresh and 2 or 1
            for tBank = 1, maxTries do
                local ok, res = safeInvoke(BankRequest, 5, "init")
                if ok and type(res) == "table" and res.ready == true and type(res.bank) == "number" then
                    cachedBank = math.floor(res.bank)
                    cachedBankAt = os.clock()
                    return cachedBank, true, res
                end
                if tBank < maxTries then task.wait(0.18) end
            end
        end
        local pd = LocalPlayer:FindFirstChild("PlayerData")
        local bv = pd and pd:FindFirstChild("Bank")
        if bv and bv:IsA("ValueBase") then
            cachedBank = math.floor(tonumber(bv.Value) or 0)
            cachedBankAt = os.clock()
            return cachedBank, true
        end
        return cachedBank or 0, false
    end

    if BankEvent and BankEvent:IsA("RemoteEvent") then
        addConn(BankEvent.OnClientEvent:Connect(function(payload)
            if type(payload) == "table" then
                if type(payload.bank) == "number" then
                    K.SetCachedBank(payload.bank)
                elseif type(payload.view) == "table" and type(payload.view.bank) == "number" then
                    K.SetCachedBank(payload.view.bank)
                end
            end
        end))
    end
end

function K.GetTotalMoney(forceRefreshBank)
    local cash = K.GetCash()
    local bank = K.GetBank(forceRefreshBank)
    return cash + bank, cash, bank
end

K.state.noMoneyCooldowns = K.state.noMoneyCooldowns or {}
do
    local observedFuelCanPrice = nil

    function K.GetPayableMoney(forceRefreshBank)
        local totalMoney, cash, bank = K.GetTotalMoney(forceRefreshBank == true)
        return math.max(cash, bank), cash, bank, totalMoney
    end

    function K.SetObservedFuelCanPrice(price)
        local n = tonumber(price)
        if n and n > 0 then
            observedFuelCanPrice = math.max(observedFuelCanPrice or 0, math.floor(n))
        end
    end

    function K.GetObservedFuelCanPrice()
        return observedFuelCanPrice
    end

    function K.SetNoMoneyCooldown(tag, needCost, durationSec, payableNow)
        if not tag then return end
        local cur = payableNow or K.GetPayableMoney(false)
        K.state.noMoneyCooldowns[tag] = {
            untilAt = os.clock() + (tonumber(durationSec) or 18),
            needCost = math.max(1, tonumber(needCost) or 1),
            cashSnap = cur,
        }
    end

    function K.ClearNoMoneyCooldown(tag)
        if tag then
            K.state.noMoneyCooldowns[tag] = nil
        else
            table.clear(K.state.noMoneyCooldowns)
        end
    end

    function K.IsNoMoneyBlocked(tag, curCost, forceRefresh)
        local entry = K.state.noMoneyCooldowns and K.state.noMoneyCooldowns[tag]
        if not entry then return false end
        local need = math.max(1, tonumber(curCost) or entry.needCost or 1)
        local nowPayable = K.GetPayableMoney(forceRefresh == true)
        if nowPayable >= need then
            K.state.noMoneyCooldowns[tag] = nil
            return false
        end
        if os.clock() >= (entry.untilAt or 0) then
            K.state.noMoneyCooldowns[tag] = nil
            return false
        end
        return true, math.max(0, need - nowPayable)
    end

    function K.GetRequiredSupplyReserve()
        local reserve = 0
        if K.CountItem("RodLv1") < 1 then
            reserve = reserve + 500
        end
        local baitCnt = K.CountItem("Balt")
        if baitCnt < 15 then
            reserve = reserve + math.max(1, 15 - baitCnt) * 20
        end
        if K.state.autoEat ~= false and K.CountItem("Coke") <= 5 then
            reserve = reserve + 500
        end
        local cfg = getCfg()
        if cfg.Auto_Carrot == true and GardenRules ~= nil then
            if K.CountItem("GardenCan") < 1 then
                reserve = reserve + 500
            end
            local seedCnt = K.CountItem("CarrotSeed")
            if seedCnt < 6 then
                reserve = reserve + (6 - seedCnt) * 60
            end
        end
        if K.CountItem("CarRepairKit") < 1 then
            reserve = reserve + 1200
        end
        if observedFuelCanPrice and K.CountItem("CarFuelCan") < 1 and (K.fish.cachedCarFuelPct or 100) < 35 then
            reserve = reserve + observedFuelCanPrice
        end
        return reserve
    end
end

function K.IsAlive()
    local ch = LocalPlayer.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if not (ch and hum and hrp and hum.Health > 0) then
        return false
    end
    if LocalPlayer:GetAttribute("SaimaiDead") == true then
        return false
    end
    return true
end

function K.IsReady(allowVehicle)
    if not K.IsAlive() then return false end
    if LocalPlayer:GetAttribute("SaimaiCuffed") == true then return false end
    if LocalPlayer:GetAttribute("SaimaiInLobby") == true then return false end
    local ch = LocalPlayer.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not allowVehicle and hum and hum.SeatPart ~= nil then return false end
    for _, attr in ipairs(BLOCKING_ATTRS) do
        if LocalPlayer:GetAttribute(attr) == true then
            return false
        end
    end
    return true
end

function K.WaitReady(timeoutSec, allowVehicle, requireEnabled)
    local deadline = os.clock() + (timeoutSec or 15)
    while K.running and not K.panicTriggered and os.clock() < deadline do
        if requireEnabled and not K.state.enabled then return false end
        if not K.IsAlive() then return false end
        if K.IsReady(allowVehicle) then return true end
        task.wait(0.2)
    end
    return K.IsReady(allowVehicle)
end

function K.TouchProgress()
    K.state.lastProgressAt = os.clock()
end

K.RemoteGate = RemoteGate

function K.RetryUntil(opts)
    local interval = math.max(0.05, tonumber(opts.interval) or 0.6)
    local reqEnabled = (opts.requireEnabled ~= false)
    local reqAlive = (opts.requireAlive ~= false)
    local maxAttempts = tonumber(opts.maxAttempts)
    local escalateEvery = math.max(1, tonumber(opts.escalateEvery) or 3)
    local maxBackoffMult = math.max(1, tonumber(opts.maxBackoffMult) or 2.5)
    local fixedInterval = (opts.fixedInterval == true)
    local verifyGoalFn = type(opts.verifyGoal) == "function" and opts.verifyGoal or nil
    local recoverFn = type(opts.recover) == "function" and opts.recover or nil
    local rateLimitKey = opts.rateLimitKey
    local rateLimitExtra = tonumber(opts.rateLimitExtra) or 0.45

    if verifyGoalFn then
        local okPre, metPre = pcall(verifyGoalFn)
        if okPre and metPre then
            K.state.lastError = ""
            K.state.lastProgressAt = os.clock()
            return true, "already_met"
        end
    end

    local attempt = 0
    while K.running and not K.panicTriggered do
        if reqEnabled and not K.state.enabled then
            return false, "disabled"
        end
        if reqAlive and not K.IsAlive() then
            return false, "dead"
        end
        attempt = attempt + 1
        K.state.lastProgressAt = os.clock()

        local ok, res = opts.action(attempt)
        local verified, reason = false, nil
        if type(opts.verify) == "function" then
            verified, reason = opts.verify(ok, res, attempt)
        end
        if not verified and verifyGoalFn then
            local okG, metG = pcall(verifyGoalFn)
            if okG and metG then
                verified = true
            end
        end

        if verified then
            K.state.lastError = ""
            K.state.lastProgressAt = os.clock()
            return true, res
        end
        if reason == "fatal" or reason == "insufficient_funds" or reason == "dead" or reason == "stopped" or reason == "disabled" then
            return false, res or reason
        end
        if maxAttempts and attempt >= maxAttempts then
            return false, reason or res or "max_attempts"
        end

        local msgSample = (type(res) == "table" and res.msg) or res
        local rateHit = RemoteGate.isRateLimitedMsg(reason) or RemoteGate.isRateLimitedMsg(msgSample)
        if rateHit and rateLimitKey then
            RemoteGate.bumpCooldown(rateLimitKey, rateLimitExtra)
        end

        if attempt >= 2 then
            K.state.lastError = tostring(reason or ((opts.name or "action") .. " retry #" .. tostring(attempt)))
        end

        if recoverFn and (attempt % escalateEvery) == 0 then
            pcall(recoverFn, attempt, reason, res)
            if verifyGoalFn then
                local okG2, metG2 = pcall(verifyGoalFn)
                if okG2 and metG2 then
                    K.state.lastError = ""
                    K.state.lastProgressAt = os.clock()
                    return true, res
                end
            end
        end

        local waitSec = interval
        if not fixedInterval then
            local mult = math.min(maxBackoffMult, 1 + (attempt - 1) * 0.35)
            waitSec = interval * mult
        end
        if rateHit then
            waitSec = math.max(waitSec, rateLimitExtra)
        end
        if not sleepCancelable(waitSec, reqEnabled) then
            return false, "disabled"
        end
    end
    return false, "stopped"
end

-- Coordinates Cache
local Coords = {
    sellerModel = nil,
    sellerPos = Vector3.new(4687, 637.72, -320.77),
    fishZonePart = nil,
    fishPos = Vector3.new(7267, 634, -112),
}

local function getModelInteractPos(inst)
    if not (inst and inst.Parent) then return nil end
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Model") then
        local promptAt = inst:FindFirstChild("PromptAt", true)
        if promptAt then
            if promptAt:IsA("Attachment") then return promptAt.WorldPosition end
            if promptAt:IsA("BasePart") then return promptAt.Position end
        end
        local hrp = inst:FindFirstChild("HumanoidRootPart", true)
        if hrp and hrp:IsA("BasePart") then return hrp.Position end
        if inst.PrimaryPart then return inst.PrimaryPart.Position end
        local okP, pv = pcall(function() return inst:GetPivot() end)
        if okP and pv and pv.Position.Magnitude > 5 then return pv.Position end
        local okB, cf = pcall(function() return inst:GetBoundingBox() end)
        if okB and cf and cf.Position.Magnitude > 5 then return cf.Position end
    end
    return nil
end

function K.RefreshCoords()
    local sellerTag = (FarmSellConfig and FarmSellConfig.NpcTag) or "SaimaiFarmSeller"
    local resolvedSeller, resolvedPos = nil, nil
    local function tryResolve(inst)
        if not (inst and inst:IsDescendantOf(Workspace)) then return end
        local econ = inst:FindFirstChild("EconomyNPC", true)
        local p = (econ and getModelInteractPos(econ)) or getModelInteractPos(inst)
        if p and p.Magnitude > 5 then
            resolvedSeller = econ or inst
            resolvedPos = p
        end
    end
    for _, inst in ipairs(CollectionService:GetTagged(sellerTag)) do
        tryResolve(inst)
        if resolvedSeller then break end
    end
    if not resolvedSeller then
        tryResolve(Workspace:FindFirstChild("SaimaiGardenMarket"))
    end
    Coords.sellerModel = resolvedSeller
    Coords.sellerPos = resolvedPos or Vector3.new(4687, 637.72, -320.77)

    local fz = Workspace:FindFirstChild("SaimaiFishingZone")
    if fz and fz:IsA("BasePart") then
        Coords.fishZonePart = fz
        Coords.fishPos = fz.Position
    else
        Coords.fishZonePart = nil
    end
end

do
    local sellerTag = (FarmSellConfig and FarmSellConfig.NpcTag) or "SaimaiFarmSeller"
    addConn(CollectionService:GetInstanceAddedSignal(sellerTag):Connect(K.RefreshCoords))
    addConn(CollectionService:GetInstanceRemovedSignal(sellerTag):Connect(function(inst)
        if inst == Coords.sellerModel then K.RefreshCoords() end
    end))
    addConn(Workspace.ChildAdded:Connect(function(child)
        if child.Name == "SaimaiFishingZone" and child:IsA("BasePart") then K.RefreshCoords() end
    end))
    addConn(Workspace.ChildRemoved:Connect(function(child)
        if child == Coords.fishZonePart then K.RefreshCoords() end
    end))
    K.RefreshCoords()
end

-- ============================================================================
-- 6B. Vehicle Spatial Guard & Instant Under-Car Escape (Anti-Chassis-Trap)
-- ============================================================================
do
    local function getVehicleRefBox(veh)
        if not (veh and veh.Parent and veh:IsA("Model")) then return nil, nil end
        local body = veh:FindFirstChild("Body")
        local colBox = body and body:FindFirstChild("CollisionBox")
        if colBox and colBox:IsA("BasePart") then
            return colBox.CFrame, colBox.Size
        end
        local okBB, bbCF, bbSize = pcall(veh.GetBoundingBox, veh)
        if okBB and typeof(bbCF) == "CFrame" and typeof(bbSize) == "Vector3" then
            return bbCF, bbSize
        end
        return nil, nil
    end

    local function isVehicleCandidateModel(m)
        if not (m and m:IsA("Model")) then return false end
        if m:GetAttribute("SaimaiPlayerVehicle") == true or m:GetAttribute("VehicleModel") ~= nil then
            return true
        end
        if string.sub(m.Name, -8) == "sVehicle" then
            return true
        end
        return m:FindFirstChildWhichIsA("VehicleSeat", true) ~= nil
    end

    local function isPosBlockedByVehicle(pos, veh, padXZ, maxTopPad)
        local cf, sz = getVehicleRefBox(veh)
        if not (cf and sz) then return false end
        local pad = tonumber(padXZ) or 0.25
        local rel = cf:PointToObjectSpace(pos)
        local half = sz * 0.5
        local limX = math.max(0.45, half.X + pad)
        local limZ = math.max(0.45, half.Z + pad)
        if math.abs(rel.X) <= limX and math.abs(rel.Z) <= limZ then
            local botY = cf.Position.Y - half.Y
            local topY = cf.Position.Y + half.Y
            local topPad = tonumber(maxTopPad) or 1.5
            if pos.Y >= (botY - 5.5) and pos.Y <= (topY + topPad) then
                return true
            end
        end
        return false
    end

    local function raycastVehicleOverhead(pos, vehList)
        if not (vehList and #vehList > 0) then return nil end
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Include
        rp.RespectCanCollide = false
        rp.IgnoreWater = true
        rp.FilterDescendantsInstances = vehList
        local hit = Workspace:Raycast(pos + Vector3.new(0, 0.2, 0), Vector3.new(0, 6.8, 0), rp)
        if hit and hit.Instance then
            for _, v in ipairs(vehList) do
                if hit.Instance:IsDescendantOf(v) then
                    return v
                end
            end
        end
        return nil
    end

    function K.FindVehicleAboveOrBlocking(pos, padXZ, preferredVeh, strictInteriorOnly)
        if typeof(pos) ~= "Vector3" then return nil end
        local vehList = {}
        if preferredVeh and preferredVeh.Parent == Workspace and isVehicleCandidateModel(preferredVeh) then
            table.insert(vehList, preferredVeh)
        end
        for _, obj in ipairs(Workspace:GetChildren()) do
            if obj ~= preferredVeh and isVehicleCandidateModel(obj) then
                table.insert(vehList, obj)
            end
        end
        if #vehList == 0 then return nil end

        if strictInteriorOnly then
            local ov = raycastVehicleOverhead(pos, vehList)
            if ov then return ov end
            local strictPad = math.min(-0.20, tonumber(padXZ) or -0.20)
            for _, v in ipairs(vehList) do
                if isPosBlockedByVehicle(pos, v, strictPad, 0.35) then
                    return v
                end
            end
            return nil
        end

        local pad = tonumber(padXZ) or 0.25
        for _, v in ipairs(vehList) do
            if isPosBlockedByVehicle(pos, v, pad) then
                return v
            end
        end
        return raycastVehicleOverhead(pos, vehList)
    end

    function K.ComputeSafePosOutsideVehicle(veh, preferredPos, extraMargin)
        local fallback = (typeof(preferredPos) == "Vector3") and preferredPos or Vector3.new(0, 0, 0)
        local cf, sz = getVehicleRefBox(veh)
        if not (cf and sz) then
            return fallback
        end
        local halfX = sz.X * 0.5
        local halfZ = sz.Z * 0.5
        local margin = tonumber(extraMargin) or 3.6
        local origin = (typeof(preferredPos) == "Vector3") and preferredPos or cf.Position

        local gp = RaycastParams.new()
        gp.FilterType = Enum.RaycastFilterType.Exclude
        gp.RespectCanCollide = true
        gp.IgnoreWater = false
        local op = OverlapParams.new()
        op.FilterType = Enum.RaycastFilterType.Exclude
        local ex = { veh }
        if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl.Character and pl ~= LocalPlayer then table.insert(ex, pl.Character) end
        end
        gp.FilterDescendantsInstances = ex
        op.FilterDescendantsInstances = ex

        local bestPos, bestScore = nil, math.huge
        for _, m in ipairs({ margin, margin + 2.5 }) do
            local offsets = {
                Vector3.new(-(halfX + m), 0, 0),
                Vector3.new(halfX + m, 0, 0),
                Vector3.new(-(halfX + m), 0, halfZ * 0.55),
                Vector3.new(halfX + m, 0, halfZ * 0.55),
                Vector3.new(-(halfX + m), 0, -halfZ * 0.55),
                Vector3.new(halfX + m, 0, -halfZ * 0.55),
                Vector3.new(0, 0, halfZ + m),
                Vector3.new(0, 0, -(halfZ + m)),
                Vector3.new(-(halfX + m), 0, halfZ + m),
                Vector3.new(halfX + m, 0, halfZ + m),
                Vector3.new(-(halfX + m), 0, -(halfZ + m)),
                Vector3.new(halfX + m, 0, -(halfZ + m)),
            }
            for _, off in ipairs(offsets) do
                local worldPt = cf:PointToWorldSpace(off)
                local probeTop = Vector3.new(worldPt.X, math.max(cf.Position.Y + 6, origin.Y + 6), worldPt.Z)
                local gh = Workspace:Raycast(probeTop, Vector3.new(0, -24, 0), gp)
                if gh and gh.Material ~= Enum.Material.Water and gh.Normal.Y >= 0.58 then
                    local cand = Vector3.new(worldPt.X, gh.Position.Y + 3.0, worldPt.Z)
                    local obs = Workspace:GetPartBoundsInBox(CFrame.new(cand + Vector3.new(0, 0.3, 0)), Vector3.new(2.2, 4.0, 2.2), op)
                    local solidHit = false
                    for _, bp in ipairs(obs) do
                        if bp.CanCollide and bp ~= gh.Instance then
                            solidHit = true
                            break
                        end
                    end
                    if not solidHit and not K.FindVehicleAboveOrBlocking(cand, 0.8) then
                        local score = (Vector2.new(cand.X - origin.X, cand.Z - origin.Z)).Magnitude + ((m > margin) and 8 or 0)
                        if score < bestScore then
                            bestScore = score
                            bestPos = cand
                        end
                    end
                end
            end
            if bestPos then break end
        end

        if bestPos then return bestPos end
        -- Ground-less geometric fallback directly outside left or right door
        local sidePt = cf:PointToWorldSpace(Vector3.new(-(halfX + margin + 1.0), 0, 0))
        return Vector3.new(sidePt.X, origin.Y, sidePt.Z)
    end

    function K.UnstickFromUnderVehicle(preferredVeh, opts)
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not (ch and hum and hrp and hum.Health > 0) then return false end
        if hum.SeatPart ~= nil then return false end

        local blkVeh = K.FindVehicleAboveOrBlocking(hrp.Position, -0.35, preferredVeh, true)
        if not blkVeh then return false end

        local reqEnabled = (type(opts) ~= "table") or (opts.requireEnabled ~= false)
        K.state.travelInfo = "ตรวจพบติดใต้ท้องรถ กำลังหลุดออกอัตโนมัติ..."

        if ch:GetAttribute("SaimaiRagdoll") == true then
            local ragEnd = os.clock() + 2.0
            while os.clock() < ragEnd and ch.Parent and hum.Parent and hum.Health > 0 and ch:GetAttribute("SaimaiRagdoll") == true do
                if reqEnabled and not (K.state.enabled and K.running) then break end
                RunService.Heartbeat:Wait()
            end
        end
        if K.FastRecoveryApply then K.FastRecoveryApply() end

        hum.Sit = false
        hum.PlatformStand = false
        hum.Jump = false
        pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)

        local outPos = K.ComputeSafePosOutsideVehicle(blkVeh, hrp.Position, 3.8)
        local savedCollide = {}
        local savedCharCollide = {}
        local function temporarilyDisableVehCollide()
            for _, obj in ipairs(Workspace:GetChildren()) do
                if isVehicleCandidateModel(obj) then
                    local okP, p = pcall(function() return obj:GetPivot().Position end)
                    if okP and p and (p - hrp.Position).Magnitude <= 35 then
                        for _, part in ipairs(obj:GetDescendants()) do
                            if part:IsA("BasePart") and part.CanCollide and savedCollide[part] == nil then
                                local lname = string.lower(part.Name)
                                if not lname:find("wheel", 1, true) and not lname:find("tire", 1, true) then
                                    savedCollide[part] = true
                                    part.CanCollide = false
                                end
                            end
                        end
                    end
                end
            end
            for _, part in ipairs(ch:GetDescendants()) do
                if part:IsA("BasePart") and part.CanCollide and part.Name ~= "LeftFoot" and part.Name ~= "RightFoot" and part.Name ~= "Left Leg" and part.Name ~= "Right Leg" then
                    savedCharCollide[part] = true
                    part.CanCollide = false
                end
            end
        end
        local function restoreVehCollide()
            for part in pairs(savedCollide) do
                if part and part.Parent then
                    part.CanCollide = true
                end
            end
            for part in pairs(savedCharCollide) do
                if part and part.Parent then
                    part.CanCollide = true
                end
            end
            savedCollide = {}
            savedCharCollide = {}
        end

        temporarilyDisableVehCollide()
        local moveConn = nil
        local walkDeadline = os.clock() + 1.25
        local okWalk, _ = pcall(function()
            moveConn = RunService.Heartbeat:Connect(function()
                if not (ch.Parent and hrp.Parent and hum.Parent) then return end
                hum.Sit = false
                hum.PlatformStand = false
                local diff = Vector3.new(outPos.X - hrp.Position.X, 0, outPos.Z - hrp.Position.Z)
                if diff.Magnitude > 0.25 then
                    hum:Move(diff.Unit, false)
                else
                    hum:Move(Vector3.zero, false)
                end
            end)
            while os.clock() < walkDeadline and ch.Parent and hrp.Parent and hum.Health > 0 and K.running do
                if not K.FindVehicleAboveOrBlocking(hrp.Position, 0.85, blkVeh) then
                    break
                end
                if (Vector2.new(hrp.Position.X - outPos.X, hrp.Position.Z - outPos.Z)).Magnitude <= 1.2 then
                    break
                end
                RunService.Heartbeat:Wait()
            end
        end)
        if moveConn then pcall(function() moveConn:Disconnect() end) end
        pcall(function() hum:Move(Vector3.zero, false) end)
        restoreVehCollide()

        if okWalk and ch.Parent and hrp.Parent and not K.FindVehicleAboveOrBlocking(hrp.Position, 0.45, blkVeh) then
            K.ZeroVelocity(ch, hrp)
            return true
        end

        -- Method B fallback: pinned between car & wall -> SafeTP straight to computed outside clear spot
        if K.SafeTP and ch.Parent and hrp.Parent and hum.Health > 0 then
            outPos = K.ComputeSafePosOutsideVehicle(blkVeh, hrp.Position, 4.4)
            local okTP = K.SafeTP(outPos, {
                requireEnabled = reqEnabled,
                exactPos = true,
                arriveRadius = 2.5,
                allowInsideVehicle = true,
            })
            if okTP then return true end
        end
        return K.FindVehicleAboveOrBlocking(hrp.Position, 0.25, blkVeh) == nil
    end
end

-- ============================================================================
-- 7. BypassTP (SafeTP) & Post-Ragdoll FastRecovery (Heartbeat-driven)
-- ============================================================================
do
    local lastRagdollDiveAt = 0
    local lastRagdollEndAt = 0
    local lastMicroHopAt = 0
    local fallGuardUntil = 0
    local fallGuardConn = nil

    local camRenderFn = nil
    local camRenderFallIdx = nil
    local camRenderScannedAt = 0
    local applyMovementFn = nil
    local motorStopFn = nil
    local u93Idx, u95Idx, u56Idx = 2, 4, 12

    local function findFallTrackerIdx(ups, hrpY)
        if type(ups) ~= "table" then return nil end
        for i = 80, math.min(#ups - 2, 115) do
            if type(ups[i]) == "boolean" and type(ups[i + 1]) == "boolean" and type(ups[i + 2]) == "number" then
                if not hrpY or math.abs(ups[i + 2] - hrpY) < 150 then
                    return i
                end
            end
        end
        return nil
    end

    local function refreshCamBridge(forceScan)
        if (not camRenderFn or not applyMovementFn) and (forceScan or (os.clock() - camRenderScannedAt) >= 8)
            and type(getgc) == "function" and debug.getinfo and debug.getupvalues then
            camRenderScannedAt = os.clock()
            local ch = LocalPlayer.Character
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            local hrpY = hrp and hrp.Position.Y or nil
            for _, fn in ipairs(getgc(false)) do
                if type(fn) == "function" then
                    local okI, di = pcall(debug.getinfo, fn)
                    if okI and di and tostring(di.source):find("SaimaiCamera", 1, true) and di.numparams == 1 then
                        local okU, ups = pcall(debug.getupvalues, fn)
                        if okU and type(ups) == "table" and #ups > 80 then
                            local idx = findFallTrackerIdx(ups, hrpY)
                            if idx then
                                camRenderFn = fn
                                camRenderFallIdx = idx
                            end
                            if not applyMovementFn and debug.getconstants then
                                for _, upv in pairs(ups) do
                                    if type(upv) == "function" then
                                        local okC, consts = pcall(debug.getconstants, upv)
                                        if okC and type(consts) == "table" then
                                            local hasBed, hasClock = false, false
                                            for _, cs in ipairs(consts) do
                                                if cs == "SaimaiBedStart" then hasBed = true end
                                                if cs == "clock" then hasClock = true end
                                            end
                                            if hasBed and hasClock then
                                                local okAU, amUps = pcall(debug.getupvalues, upv)
                                                if okAU and type(amUps) == "table" and amUps[1] == LocalPlayer
                                                    and type(amUps[2]) == "number" and type(amUps[4]) == "number" and type(amUps[12]) == "boolean" then
                                                    applyMovementFn = upv
                                                    u93Idx, u95Idx, u56Idx = 2, 4, 12
                                                    break
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            if camRenderFn and applyMovementFn then break end
                        end
                    end
                end
            end
        end
        if not motorStopFn then
            local mod = safeRequire(Shared and Shared:FindFirstChild("SaimaiMotorPlayer"))
            if mod and type(mod.stop) == "function" then
                motorStopFn = mod.stop
            end
        end
    end

    local function resetFallTracker(hrp, skipScan)
        if not skipScan then refreshCamBridge(false) end
        local idx = camRenderFallIdx or 92
        if camRenderFn and debug.getupvalue and debug.setupvalue and hrp and hrp.Parent then
            pcall(function()
                if type(debug.getupvalue(camRenderFn, idx)) == "boolean" then debug.setupvalue(camRenderFn, idx, false) end
                if type(debug.getupvalue(camRenderFn, idx + 1)) == "boolean" then debug.setupvalue(camRenderFn, idx + 1, false) end
                if type(debug.getupvalue(camRenderFn, idx + 2)) == "number" then debug.setupvalue(camRenderFn, idx + 2, hrp.Position.Y) end
            end)
        end
    end

    function K.ZeroVelocity(ch, hrp)
        if hrp and hrp.Parent then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
        if ch and ch.Parent then
            for _, part in ipairs(ch:GetDescendants()) do
                if part:IsA("BasePart") then
                    part.AssemblyLinearVelocity = Vector3.zero
                    part.AssemblyAngularVelocity = Vector3.zero
                end
            end
        end
    end

    function K.FastRecoveryApply()
        if not (K.state.fastRecovery and K.running and not K.panicTriggered) then return end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not (ch and ch.Parent and hum and hum.Health > 0) then return end
        if LocalPlayer:GetAttribute("SaimaiDead") == true or ch:GetAttribute("SaimaiRagdoll") == true then return end

        refreshCamBridge(false)
        if applyMovementFn and debug.setupvalue then
            pcall(debug.setupvalue, applyMovementFn, u93Idx, 0)
            pcall(debug.setupvalue, applyMovementFn, u95Idx, 0)
            pcall(debug.setupvalue, applyMovementFn, u56Idx, false)
        end
        for _, d in ipairs(ch:GetDescendants()) do
            if d:IsA("Motor6D") or d.ClassName == "AnimationConstraint" then
                pcall(function() d.Enabled = true end)
            end
        end
        if motorStopFn then
            pcall(motorStopFn, ch, "action", 0)
        end
        local animator = hum:FindFirstChildOfClass("Animator")
        if animator then
            for _, tr in ipairs(animator:GetPlayingAnimationTracks()) do
                local nm = tr.Name or (tr.Animation and tr.Animation.Name) or ""
                if nm:find("GetUp", 1, true) then
                    pcall(function() tr:Stop(0) end)
                end
            end
        end
        if not hum.SeatPart then
            hum.PlatformStand = false
            hum.AutoRotate = true
            pcall(function() hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true) end)
            pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
        end
        if applyMovementFn then pcall(applyMovementFn) end
        if hrp and hrp.Parent then resetFallTracker(hrp, true) end
    end

    local function activateFallGuard(seconds)
        fallGuardUntil = math.max(fallGuardUntil, os.clock() + (tonumber(seconds) or 3.0))
        if fallGuardConn or not K.running then return end
        fallGuardConn = RunService.Heartbeat:Connect(function()
            if not K.running or K.panicTriggered or os.clock() > fallGuardUntil then
                if fallGuardConn then
                    fallGuardConn:Disconnect()
                    fallGuardConn = nil
                end
                return
            end
            local ch = LocalPlayer.Character
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            if hrp and hrp.Parent then
                resetFallTracker(hrp, true)
            end
        end)
    end
    addConn({
        Disconnect = function()
            if fallGuardConn then
                pcall(function() fallGuardConn:Disconnect() end)
                fallGuardConn = nil
            end
        end,
    })

    if CombatRemote and CombatRemote:IsA("RemoteEvent") then
        addConn(CombatRemote.OnClientEvent:Connect(function(cmd, data)
            if cmd == "ragdoll" and type(data) == "table" then
                if data.active == true then
                    lastRagdollDiveAt = os.clock()
                else
                    lastRagdollEndAt = os.clock()
                    if K.state.fastRecovery and K.running and not K.panicTriggered then
                        task.defer(K.FastRecoveryApply)
                        task.delay(0.05, K.FastRecoveryApply)
                    end
                end
            end
        end))
    end

    local function buildTPCastParams(ch)
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.RespectCanCollide = true
        params.IgnoreWater = true
        local ignore = { ch }
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl.Character and pl.Character ~= ch then
                table.insert(ignore, pl.Character)
            end
        end
        for _, obj in ipairs(Workspace:GetChildren()) do
            if obj.Name == "FarmRing" or string.sub(obj.Name, 1, 10) == "LocalFarm_"
                or obj.Name == "SaimaiBots" or obj.Name == "SaimaiDummies"
                or obj.Name == "DP_CSS_WoodBox_1" or obj:GetAttribute("SaimaiPlayerVehicle") == true then
                table.insert(ignore, obj)
            end
        end
        if Coords.sellerModel and Coords.sellerModel.Parent then
            table.insert(ignore, Coords.sellerModel)
        end
        params.FilterDescendantsInstances = ignore
        return params
    end

    local function raycastGround(ch, targetPos)
        local rp = buildTPCastParams(ch)
        return Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 5, targetPos.Z), Vector3.new(0, -65, 0), rp)
            or Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 16, targetPos.Z), Vector3.new(0, -85, 0), rp)
    end

    local function findSafeGroundPos(ch, targetPos)
        local hit = raycastGround(ch, targetPos)
        if hit and hit.Position then
            return Vector3.new(targetPos.X, hit.Position.Y + 3.0, targetPos.Z)
        end
        return Vector3.new(targetPos.X, targetPos.Y + 2.5, targetPos.Z)
    end

    local function makeTargetCFrame(pos, opts, fallbackCF)
        if opts and typeof(opts.targetCFrame) == "CFrame" then
            return CFrame.new(pos) * (opts.targetCFrame - opts.targetCFrame.Position)
        end
        if opts and typeof(opts.lookAt) == "Vector3" then
            local flat = Vector3.new(opts.lookAt.X - pos.X, 0, opts.lookAt.Z - pos.Z)
            if flat.Magnitude > 0.1 then
                return CFrame.lookAt(pos, pos + flat.Unit)
            end
        end
        if typeof(fallbackCF) == "CFrame" then
            local lv = Vector3.new(fallbackCF.LookVector.X, 0, fallbackCF.LookVector.Z)
            if lv.Magnitude > 0.1 then
                return CFrame.lookAt(pos, pos + lv.Unit)
            end
        end
        return CFrame.new(pos)
    end

    local function setCharNoclip(ch, enable, saved)
        if not (ch and ch.Parent) then return saved end
        if enable then
            local map = {}
            for _, part in ipairs(ch:GetDescendants()) do
                if part:IsA("BasePart") then
                    map[part] = part.CanCollide
                    part.CanCollide = false
                end
            end
            return map
        elseif type(saved) == "table" then
            for part, was in pairs(saved) do
                if part and part.Parent then
                    part.CanCollide = was
                end
            end
        end
        return nil
    end

    local function pointInPartBox(part, pos)
        if not (part and part:IsA("BasePart")) then return false end
        local rel = part.CFrame:PointToObjectSpace(pos)
        local half = part.Size * 0.5
        return math.abs(rel.X) <= half.X and math.abs(rel.Z) <= half.Z and math.abs(rel.Y) <= half.Y
    end

    local function isInBlockedZone(hrp)
        if LocalPlayer:GetAttribute("SaimaiSafeZoneCombatLocked") == true
            or LocalPlayer:GetAttribute("SaimaiBampenCombatLocked") == true then
            return true
        end
        if not (hrp and hrp.Parent) then return false end
        local szFolder = Workspace:FindFirstChild("SafeZone")
        if szFolder then
            for _, part in ipairs(szFolder:GetDescendants()) do
                if part:IsA("BasePart") and pointInPartBox(part, hrp.Position) then
                    return true
                end
            end
        end
        local bf = Workspace:FindFirstChild("BampenFolder")
        local bz = bf and bf:FindFirstChild("BampenZone")
        if bz and bz:IsA("BasePart") and pointInPartBox(bz, hrp.Position) then
            return true
        end
        return false
    end

    local function getUnderMapSafePos(pos)
        local destroyY = tonumber(Workspace.FallenPartsDestroyHeight) or -500
        local minBottomY = pos.Y - 21
        local function scanPart(part)
            if part and part:IsA("BasePart") then
                local rel = part.CFrame:PointToObjectSpace(pos)
                local half = part.Size * 0.5
                if math.abs(rel.X) <= half.X + 4 and math.abs(rel.Z) <= half.Z + 4 then
                    local bottomY = part.Position.Y - half.Y
                    if bottomY < minBottomY then minBottomY = bottomY end
                end
            end
        end
        local szFolder = Workspace:FindFirstChild("SafeZone")
        if szFolder then
            for _, part in ipairs(szFolder:GetDescendants()) do scanPart(part) end
        end
        local bf = Workspace:FindFirstChild("BampenFolder")
        local bz = bf and bf:FindFirstChild("BampenZone")
        if bz then scanPart(bz) end
        local targetY = math.max(destroyY + 120, math.min(pos.Y - 35, minBottomY - 14))
        return Vector3.new(pos.X, targetY, pos.Z)
    end

    function K.SafeTP(targetPos, opts)
        opts = opts or {}
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not (ch and hum and hrp and hum.Health > 0) then
            return false, "character_not_ready"
        end
        if not (CombatRemote and CombatRemote:IsA("RemoteEvent")) then
            return false, "no_combat_remote"
        end

        if hum.SeatPart ~= nil then
            local seatVeh = hum.SeatPart.Parent
            local lvsMod = seatVeh and seatVeh:FindFirstChild("Scripts") and seatVeh.Scripts:FindFirstChild("LocalVehicleSeating")
            if lvsMod then
                pcall(function() require(lvsMod).ExitSeat() end)
            end
            local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
            if carEv and carEv:IsA("BindableEvent") then
                pcall(function() carEv:Fire("Car_Exit", true) end)
            end
            if hum.SeatPart ~= nil then
                hum.Jump = true
                pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
            end
            local unseatEnd = os.clock() + 0.35
            while os.clock() < unseatEnd and hum.SeatPart ~= nil do
                task.wait(0.03)
            end
            if hum.SeatPart ~= nil then
                hum.Sit = false
                local fbEnd = os.clock() + 0.2
                while os.clock() < fbEnd and hum.SeatPart ~= nil do
                    task.wait(0.03)
                end
            end
        end

        local goalPos = (typeof(opts.targetCFrame) == "CFrame") and opts.targetCFrame.Position or targetPos
        local arriveR = opts.arriveRadius or 6.5
        if not opts.forceRagdoll and ((hrp.Position - goalPos).Magnitude <= arriveR or (opts.stopCheck and opts.stopCheck(hrp.Position))) then
            if opts.lookAt or opts.targetCFrame then
                ch:PivotTo(makeTargetCFrame(hrp.Position, opts, hrp.CFrame))
                K.ZeroVelocity(ch, hrp)
            end
            return true
        end

        task.spawn(function()
            pcall(function() LocalPlayer:RequestStreamAroundAsync(goalPos, 4) end)
        end)
        activateFallGuard(3.0)

        -- Micro-hop optimization for <= 2.2 studs adjustments
        if not opts.forceRagdoll and (hrp.Position - goalPos).Magnitude <= 2.2 and ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - lastMicroHopAt) >= 1.2 then
            local hopPos = opts.exactPos and goalPos or findSafeGroundPos(ch, goalPos)
            local hopSaved = setCharNoclip(ch, true)
            ch:PivotTo(makeTargetCFrame(hopPos, opts, hrp.CFrame))
            K.ZeroVelocity(ch, hrp)
            resetFallTracker(hrp)
            setCharNoclip(ch, false, hopSaved)
            local checkEnd = os.clock() + 0.45
            while K.running and not K.panicTriggered and os.clock() < checkEnd do
                if opts.requireEnabled and not K.state.enabled then return false, "disabled" end
                RunService.Heartbeat:Wait()
            end
            if ch.Parent and hrp.Parent and hum.Health > 0 then
                local errXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
                if (errXZ <= math.min(2.0, arriveR + 0.45) and (hrp.Position - hopPos).Magnitude <= 3.5) or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
                    lastMicroHopAt = os.clock()
                    K.ZeroVelocity(ch, hrp)
                    resetFallTracker(hrp)
                    return true
                end
            end
        end

        local maxAttempts = opts.maxRetries or 3
        for tpAttempt = 1, maxAttempts do
            ch = LocalPlayer.Character
            hum = ch and ch:FindFirstChildOfClass("Humanoid")
            hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            if not (K.running and not K.panicTriggered and ch and ch.Parent and hrp and hrp.Parent and hum and hum.Health > 0)
                or LocalPlayer:GetAttribute("SaimaiDead") == true then
                K.state.isGliding = false
                K.state.travelInfo = ""
                return false, "dead"
            end
            if opts.requireEnabled and not K.state.enabled then
                K.state.isGliding = false
                K.state.travelInfo = ""
                return false, "disabled"
            end

            if (not opts.forceRagdoll or tpAttempt > 1) and ((hrp.Position - goalPos).Magnitude <= arriveR or (opts.stopCheck and opts.stopCheck(hrp.Position))) then
                if opts.lookAt or opts.targetCFrame then
                    ch:PivotTo(makeTargetCFrame(hrp.Position, opts, hrp.CFrame))
                    K.ZeroVelocity(ch, hrp)
                end
                K.state.isGliding = false
                K.state.travelInfo = ""
                return true
            end

            if ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) >= 0.7 then
                K.state.isGliding = true
                K.state.travelInfo = "รอรี Ragdoll..."
                local waitOld = os.clock() + 3.6
                while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < waitOld do
                    if opts.requireEnabled and not K.state.enabled then
                        K.state.isGliding = false
                        K.state.travelInfo = ""
                        return false, "disabled"
                    end
                    RunService.Heartbeat:Wait()
                end
                K.FastRecoveryApply()
            end

            -- Server ragdoll cooldown gate (~2.28s after previous ragdoll ended)
            local nowClk = os.clock()
            local cdLeft = (lastRagdollEndAt >= lastRagdollDiveAt and lastRagdollEndAt > 0)
                and ((lastRagdollEndAt + 2.28) - nowClk)
                or ((lastRagdollDiveAt + 4.10) - nowClk)
            if cdLeft > 0 and ch:GetAttribute("SaimaiRagdoll") ~= true then
                K.state.isGliding = true
                local cdEnd = os.clock() + cdLeft
                while K.running and not K.panicTriggered and os.clock() < cdEnd do
                    if ch:GetAttribute("SaimaiRagdoll") == true then break end
                    if opts.requireEnabled and not K.state.enabled then
                        K.state.isGliding = false
                        K.state.travelInfo = ""
                        return false, "disabled"
                    end
                    if not (ch.Parent and hrp.Parent and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
                        K.state.isGliding = false
                        K.state.travelInfo = ""
                        return false, "dead"
                    end
                    K.state.travelInfo = string.format("รอคูลดาวน์ TP (%.1fs)", math.max(0, cdEnd - os.clock()))
                    if (cdEnd - os.clock()) <= 0.15 then
                        RunService.Heartbeat:Wait()
                    else
                        task.wait(0.04)
                    end
                end
            end

            K.state.isGliding = true
            K.state.travelInfo = "BypassTP..."
            refreshCamBridge(false)

            local ragOk = (ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) < 0.7)
            local preSavedCollide = nil
            local origPos = hrp.Position

            if not ragOk then
                for _ = 1, 4 do
                    if not (K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
                        break
                    end
                    if opts.requireEnabled and not K.state.enabled then break end
                    if ch:GetAttribute("SaimaiRagdoll") == true then
                        ragOk = true
                        break
                    end

                    if isInBlockedZone(hrp) then
                        if not preSavedCollide then
                            preSavedCollide = setCharNoclip(ch, true)
                        end
                        local underCF = CFrame.new(getUnderMapSafePos(origPos))
                        local exitConn = RunService.Stepped:Connect(function()
                            if type(preSavedCollide) == "table" then
                                for p in pairs(preSavedCollide) do
                                    if p and p.Parent then p.CanCollide = false end
                                end
                            end
                            if hrp and hrp.Parent and ch:GetAttribute("SaimaiRagdoll") ~= true then
                                ch:PivotTo(underCF)
                                K.ZeroVelocity(ch, hrp)
                                resetFallTracker(hrp, true)
                            end
                        end)
                        local clearDeadline = os.clock() + 1.4
                        while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < clearDeadline do
                            if opts.requireEnabled and not K.state.enabled then break end
                            if not isInBlockedZone(hrp) then break end
                            RunService.Heartbeat:Wait()
                        end
                        if K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and not isInBlockedZone(hrp) then
                            RemoteGate.waitCooldown("ragdollDive", 0.25)
                            pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
                            local waitRagEnd = os.clock() + 0.60
                            while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < waitRagEnd do
                                if ch:GetAttribute("SaimaiRagdoll") == true then
                                    ragOk = true
                                    lastRagdollDiveAt = os.clock()
                                    break
                                end
                                RunService.Heartbeat:Wait()
                            end
                        end
                        exitConn:Disconnect()
                        if ragOk then break end
                        if ch.Parent and hrp.Parent then
                            ch:PivotTo(CFrame.new(origPos))
                            K.ZeroVelocity(ch, hrp)
                        end
                    else
                        RemoteGate.waitCooldown("ragdollDive", 0.25)
                        pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
                        local tryDeadline = os.clock() + 0.55
                        while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < tryDeadline do
                            if LocalPlayer:GetAttribute("SaimaiDead") == true or (opts.requireEnabled and not K.state.enabled) then
                                break
                            end
                            if ch:GetAttribute("SaimaiRagdoll") == true then
                                ragOk = true
                                lastRagdollDiveAt = os.clock()
                                break
                            end
                            RunService.Heartbeat:Wait()
                        end
                        if ragOk then break end
                    end
                    task.wait(0.25)
                end
            end

            if not ragOk then
                if preSavedCollide then
                    setCharNoclip(ch, false, preSavedCollide)
                    if ch.Parent and hrp.Parent then
                        ch:PivotTo(CFrame.new(origPos))
                        K.ZeroVelocity(ch, hrp)
                    end
                end
                if tpAttempt >= maxAttempts then
                    K.state.isGliding = false
                    K.state.travelInfo = ""
                    return false, "ragdoll_dive_failed"
                end
            else
                activateFallGuard(5.8)
                local nearWoodBox = (Vector2.new(goalPos.X - 7247.827, goalPos.Z + 166.886)).Magnitude < 25
                local function disableWoodBoxesIfNeeded()
                    if not nearWoodBox then return end
                    for _, d in ipairs(Workspace:GetChildren()) do
                        if d.Name == "DP_CSS_WoodBox_1" and d:IsA("BasePart") then
                            pcall(function() d.CanCollide = false end)
                        end
                    end
                end

                local savedCollide = preSavedCollide or setCharNoclip(ch, true)
                local resolvedGoalPos = goalPos
                local stepConn = nil
                local ok, err = pcall(function()
                    if not opts.exactPos then
                        local streamDeadline = os.clock() + 0.80
                        local gHit = raycastGround(ch, goalPos)
                        while not gHit and os.clock() < streamDeadline do
                            ch:PivotTo(CFrame.new(goalPos + Vector3.new(0, 3, 0)))
                            K.ZeroVelocity(ch, hrp)
                            RunService.Heartbeat:Wait()
                            gHit = raycastGround(ch, goalPos)
                        end
                    end

                    disableWoodBoxesIfNeeded()
                    local tpPos = opts.exactPos and goalPos or findSafeGroundPos(ch, goalPos)
                    if not opts.allowInsideVehicle and K.FindVehicleAboveOrBlocking and K.ComputeSafePosOutsideVehicle then
                        local blkVeh = K.FindVehicleAboveOrBlocking(tpPos, 1.0)
                        if blkVeh then
                            tpPos = K.ComputeSafePosOutsideVehicle(blkVeh, tpPos, 3.6)
                            if not opts.exactPos then
                                tpPos = findSafeGroundPos(ch, tpPos)
                            end
                        end
                    end
                    resolvedGoalPos = tpPos
                    local tpCF = makeTargetCFrame(tpPos, opts, hrp.CFrame)
                    local chParts = {}
                    for _, part in ipairs(ch:GetDescendants()) do
                        if part:IsA("BasePart") then table.insert(chParts, part) end
                    end

                    stepConn = RunService.Stepped:Connect(function()
                        if type(savedCollide) == "table" then
                            for p in pairs(savedCollide) do
                                if p and p.Parent then p.CanCollide = false end
                            end
                        end
                        if nearWoodBox then disableWoodBoxesIfNeeded() end
                        if ch and ch.Parent and hrp and hrp.Parent then
                            for _, part in ipairs(chParts) do
                                if part.Parent then
                                    part.AssemblyLinearVelocity = Vector3.zero
                                    part.AssemblyAngularVelocity = Vector3.zero
                                end
                            end
                            ch:PivotTo(tpCF)
                        end
                    end)

                    ch:PivotTo(tpCF)
                    K.ZeroVelocity(ch, hrp)

                    local holdDur = opts.holdSeconds or 1.90
                    local holdStart = os.clock()
                    local holdEnd = holdStart + holdDur
                    local onHoldRan = false
                    while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < holdEnd do
                        if opts.requireEnabled and not K.state.enabled then break end
                        if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
                        if opts.onHold and not onHoldRan and (os.clock() - holdStart) >= math.min(1.05, holdDur * 0.45) then
                            onHoldRan = true
                            pcall(opts.onHold, tpPos)
                            break
                        end
                        RunService.Heartbeat:Wait()
                    end

                    if stepConn then stepConn:Disconnect(); stepConn = nil end
                    setCharNoclip(ch, false, savedCollide)
                    savedCollide = nil
                    disableWoodBoxesIfNeeded()

                    if ch.Parent and hrp.Parent and hum.Health > 0 then
                        ch:PivotTo(tpCF)
                        K.ZeroVelocity(ch, hrp)
                    end

                    local ragWaitEnd = os.clock() + 2.4
                    while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < ragWaitEnd do
                        if opts.requireEnabled and not K.state.enabled then break end
                        if nearWoodBox then disableWoodBoxesIfNeeded() end
                        if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
                        RunService.Heartbeat:Wait()
                    end

                    if ch.Parent and hrp.Parent and hum.Health > 0 then
                        disableWoodBoxesIfNeeded()
                        ch:PivotTo(tpCF)
                        K.ZeroVelocity(ch, hrp)
                    end
                    if not opts.allowInsideVehicle and K.UnstickFromUnderVehicle and ch.Parent and hrp.Parent and hum.Health > 0 then
                        K.UnstickFromUnderVehicle(nil, { requireEnabled = opts.requireEnabled })
                    end
                    K.FastRecoveryApply()

                    if not opts.fastExit then
                        local verifyEnd = os.clock() + 0.18
                        while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < verifyEnd do
                            if opts.requireEnabled and not K.state.enabled then break end
                            RunService.Heartbeat:Wait()
                        end
                    end
                end)

                if stepConn then pcall(function() stepConn:Disconnect() end) end
                if savedCollide then setCharNoclip(ch, false, savedCollide) end
                K.ZeroVelocity(ch, hrp)
                resetFallTracker(hrp)
                K.FastRecoveryApply()

                if ok and ch.Parent and hrp.Parent and hum.Health > 0 then
                    if opts.skipPostCheck then
                        K.state.isGliding = false
                        K.state.travelInfo = ""
                        return true
                    end
                    local checkGoal = resolvedGoalPos or goalPos
                    local groundRefY = opts.exactPos and checkGoal.Y or findSafeGroundPos(ch, checkGoal).Y
                    local postDistXZ = (Vector2.new(hrp.Position.X - checkGoal.X, hrp.Position.Z - checkGoal.Z)).Magnitude
                    local acceptXZ = opts.arriveRadius and math.max(opts.arriveRadius + 0.75, 1.8) or 8.0
                    if (postDistXZ <= acceptXZ and math.abs(hrp.Position.Y - groundRefY) <= 5.0) or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
                        K.state.isGliding = false
                        K.state.travelInfo = ""
                        return true
                    end
                elseif not ok and tpAttempt >= maxAttempts then
                    K.state.isGliding = false
                    K.state.travelInfo = ""
                    return false, tostring(err)
                end
            end
        end

        K.state.isGliding = false
        K.state.travelInfo = ""
        return false, "rubberband_after_retries"
    end
end

-- ============================================================================
-- 8. Auto Avatar (Dressing), Auto Rewards & Auto Transfer (Step 3)
-- ============================================================================
do
    local autoAvatarRunning = false

    function K.ParseOutfit()
        local raw = LocalPlayer:GetAttribute("SaimaiOutfitJson")
        if type(raw) ~= "string" or raw == "" then return nil end
        local ok, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
        return (ok and type(decoded) == "table") and decoded or nil
    end

    function K.IsUndressed()
        if not DressingConfig then return false end
        local st = K.ParseOutfit()
        if type(st) ~= "table" then return true end
        if (tonumber(st.shirt) or 0) ~= 0 then return false end
        if (tonumber(st.pants) or 0) ~= 0 then return false end
        if (tonumber(st.waistAcc) or 0) ~= 0 then return false end
        for _, key in ipairs({ "hat", "faceAcc", "neckAcc", "backAcc" }) do
            if type(DressingConfig.getSlotList) == "function" then
                local list = DressingConfig.getSlotList(st, key)
                if type(list) == "table" and #list > 0 then return false end
            else
                if (tonumber(st[key]) or 0) ~= 0 then return false end
            end
        end
        return true
    end

    function K.BuildRandomOutfit(baseState)
        local st = (DressingConfig and type(DressingConfig.defaultState) == "function") and DressingConfig.defaultState() or {}
        if type(baseState) == "table" then
            if baseState.gender == "female" or baseState.gender == "male" then
                st.gender = baseState.gender
            end
            st.skin = tonumber(baseState.skin) or 0
            st.face = tonumber(baseState.face) or 0
            st.hair = tonumber(baseState.hair) or 0
            st.hairColor = tonumber(baseState.hairColor) or 0
        end
        local gender = (st.gender == "female") and "female" or "male"
        local function pickRand(key)
            local cnt = (DressingConfig and type(DressingConfig.getPresetCount) == "function")
                and DressingConfig.getPresetCount(key, gender) or 0
            return (cnt and cnt > 0) and math.random(1, cnt) or 0
        end
        -- Exclude gangShirt and gangPants
        st.shirt = pickRand("shirt")
        st.pants = pickRand("pants")
        st.waistAcc = pickRand("waistAcc")
        local hatId = pickRand("hat")
        st.hat = hatId
        st.hats = hatId > 0 and { hatId } or {}
        local faceAccId = pickRand("faceAcc")
        st.faceAcc = faceAccId
        st.faceAccs = faceAccId > 0 and { faceAccId } or {}
        local neckAccId = pickRand("neckAcc")
        st.neckAcc = neckAccId
        st.neckAccs = neckAccId > 0 and { neckAccId } or {}
        local backAccId = pickRand("backAcc")
        st.backAcc = backAccId
        st.backAccs = backAccId > 0 and { backAccId } or {}
        if DressingConfig and type(DressingConfig.sanitizeState) == "function" then
            return DressingConfig.sanitizeState(st)
        end
        return st
    end

    local function findNearestClothingStore(fromPos)
        local candidates = {}
        for _, child in ipairs(Workspace:GetChildren()) do
            if child:IsA("Model") and child.Name:sub(1, 14) == "ClothingStore_" then
                local ok, cf = pcall(function() return child:GetBoundingBox() end)
                if ok and cf then table.insert(candidates, cf.Position) end
            end
        end
        if #candidates == 0 then
            candidates = {
                Vector3.new(6304.25, 640.60, -1572.84),
                Vector3.new(5635.08, 627.13, 1324.08),
            }
        end
        local bestPos, bestDist = candidates[1], math.huge
        for _, p in ipairs(candidates) do
            local d = (p - fromPos).Magnitude
            if d < bestDist then bestDist = d; bestPos = p end
        end
        return bestPos
    end

    function K.RunAutoAvatar(force, hasLock)
        if autoAvatarRunning or not K.running or K.panicTriggered then
            return false, "busy_or_stopped"
        end
        if LocalPlayer:GetAttribute("SaimaiDead") == true then
            return false, "dead"
        end
        if not (DressingConfig and SaimaiDressingRemote and SaimaiDressingRemote:IsA("RemoteFunction")) then
            return false, "missing_dressing_refs"
        end
        if not force and not K.IsUndressed() then
            return false, "already_dressed"
        end

        local price = tonumber(DressingConfig.DressPrice) or 1000
        local totalMoney, curCash, bankBal = K.GetTotalMoney(true)
        if totalMoney < price then
            return false, "insufficient_cash"
        end
        local needWithdraw = (curCash < price) and (price - curCash) or 0
        if needWithdraw > bankBal then
            return false, "insufficient_cash"
        end

        local acquiredHere = false
        if not hasLock then
            if not K.AcquirePhysical("AutoAvatar", 60, 20) then
                return false, "mutex_busy"
            end
            acquiredHere = true
        end

        autoAvatarRunning = true
        K.state.phase = "AUTO_AVATAR"

        local prevFastRec = K.state.fastRecovery
        K.state.fastRecovery = true

        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (hrp and hum and hum.Health > 0) then
            K.state.fastRecovery = prevFastRec
            autoAvatarRunning = false
            if acquiredHere then K.ReleasePhysical("AutoAvatar") end
            return false, "no_character"
        end

        local returnPos = hrp.Position
        local initCam = Workspace.CurrentCamera
        local savedFOV = initCam and initCam.FieldOfView or 70
        local savedCamType = (initCam and initCam.CameraType ~= Enum.CameraType.Scriptable) and initCam.CameraType or Enum.CameraType.Custom

        local function restoreCameraOnlyIfChanged()
            local cam = Workspace.CurrentCamera
            if not cam then return end
            if LocalPlayer:GetAttribute("SaimaiDressingOpen") == true then
                pcall(function() LocalPlayer:SetAttribute("SaimaiDressingOpen", false) end)
            end
            if cam.CameraType == Enum.CameraType.Scriptable then
                cam.CameraType = savedCamType
                cam.FieldOfView = savedFOV
                local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if curHum then cam.CameraSubject = curHum end
            end
        end

        local okAll, outErr = pcall(function()
            if needWithdraw > 0 then
                local bestAtm, bestAtmPos, bestAtmDist = nil, Vector3.new(6540.27, 637.61, -337.35), math.huge
                for _, atm in ipairs(CollectionService:GetTagged("SaimaiATM")) do
                    local pp = atm:FindFirstChild("ATMPromptPart")
                    local p = nil
                    if pp and pp:IsA("BasePart") then
                        p = pp.Position + pp.CFrame.LookVector * 3.0
                    elseif atm:IsA("Model") then
                        local okB, cf = pcall(function() return atm:GetBoundingBox() end)
                        if okB and cf then p = cf.Position end
                    end
                    if p then
                        local d = (p - returnPos).Magnitude
                        if d < bestAtmDist then bestAtmDist = d; bestAtmPos = p; bestAtm = atm end
                    end
                end
                local atmOk = K.SafeTP(bestAtmPos, { requireEnabled = false })
                if atmOk and BankRequest and BankRequest:IsA("RemoteFunction") then
                    task.wait(0.2)
                    if bestAtm then
                        local prompt = bestAtm:FindFirstChildWhichIsA("ProximityPrompt", true)
                        if prompt then
                            safeFirePrompt(prompt, false)
                            task.wait(0.25)
                        end
                    end
                    for wTry = 1, 3 do
                        local okW, resW = safeInvoke(BankRequest, 6, "withdraw", needWithdraw)
                        if okW and type(resW) == "table" and resW.ok == true then
                            if type(resW.view) == "table" and type(resW.view.bank) == "number" then
                                K.SetCachedBank(resW.view.bank)
                            else
                                K.InvalidateBankCache()
                            end
                            break
                        end
                        if bestAtm then
                            local prompt = bestAtm:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if prompt then safeFirePrompt(prompt, wTry > 1) end
                        end
                        task.wait(0.35)
                    end
                end
                if K.GetCash() < price then
                    error("insufficient_cash")
                end
            end

            local curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not curHrp then error("lost_hrp") end
            if type(DressingConfig.isInZone) ~= "function" or not DressingConfig.isInZone(curHrp.Position) then
                local storePos = findNearestClothingStore(curHrp.Position)
                if (curHrp.Position - storePos).Magnitude > 10 then
                    local tpOk, tpErr = K.SafeTP(storePos, { requireEnabled = false })
                    if not tpOk then error("tp_store_failed:" .. tostring(tpErr)) end
                    task.wait(0.3)
                end
                curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not curHrp then error("lost_hrp") end
                if type(DressingConfig.isInZone) == "function" and not DressingConfig.isInZone(curHrp.Position) then
                    local tag = DressingConfig.ExtraZoneTag or "SaimaiDressingZone"
                    local bestZone, bestD = nil, math.huge
                    for _, z in ipairs(CollectionService:GetTagged(tag)) do
                        if z:IsA("BasePart") then
                            local d = (z.Position - curHrp.Position).Magnitude
                            if d < bestD then bestD = d; bestZone = z end
                        end
                    end
                    if bestZone then
                        local zOk, zErr = K.SafeTP(bestZone.Position, { requireEnabled = false })
                        if not zOk then error("tp_zone_failed:" .. tostring(zErr)) end
                        task.wait(0.2)
                    end
                end
            end

            local openOk, openRes
            for _ = 1, 5 do
                openOk, openRes = safeInvoke(SaimaiDressingRemote, 6, "open")
                if openOk and type(openRes) == "table" and openRes.ok == true then break end
                local msg = type(openRes) == "table" and tostring(openRes.msg or "") or ""
                if msg:find("ซ้ำ") then
                    safeInvoke(SaimaiDressingRemote, 4, "cancel")
                    task.wait(1.5)
                else
                    task.wait((msg:find("ถี่") or openRes == "invoke_timeout") and 1.5 or 0.45)
                end
            end
            if not (openOk and type(openRes) == "table" and openRes.ok == true) then
                safeInvoke(SaimaiDressingRemote, 4, "cancel")
                error("open_failed")
            end

            task.wait(0.6)
            local newState = K.BuildRandomOutfit(K.ParseOutfit())
            local confOk, confRes
            for _ = 1, 5 do
                confOk, confRes = safeInvoke(SaimaiDressingRemote, 6, "confirm", newState)
                if confOk and type(confRes) == "table" and (confRes.ok == true or confRes.noRetry == true) then break end
                local cMsg = type(confRes) == "table" and tostring(confRes.msg or "") or ""
                task.wait((cMsg:find("ถี่") or confRes == "invoke_timeout") and 1.5 or 0.4)
            end
            if not (confOk and type(confRes) == "table" and confRes.ok == true) then
                safeInvoke(SaimaiDressingRemote, 4, "cancel")
                error("confirm_failed")
            end
        end)

        restoreCameraOnlyIfChanged()
        if LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") and K.running and not K.panicTriggered then
            K.SafeTP(returnPos, { requireEnabled = false })
        end
        restoreCameraOnlyIfChanged()
        K.state.fastRecovery = prevFastRec
        autoAvatarRunning = false
        if acquiredHere then K.ReleasePhysical("AutoAvatar") end

        if not okAll then
            return false, tostring(outErr)
        end
        K.Notify("Auto Avatar", "แต่งตัวเรียบร้อยแล้ว", false, "avatar_ok", 10)
        return true
    end

    function K.IsAutoAvatarRunning()
        return autoAvatarRunning
    end
end

-- Auto Rewards
do
    local rewardBusy = false
    local rewardRetryPending = false
    local DEFAULT_TIERS = { { min = 30 }, { min = 60 }, { min = 120 }, { min = 240 } }

    local function isRewardsEnabled()
        local cfg = getCfg()
        if cfg.Auto_Reward ~= nil then return cfg.Auto_Reward ~= false end
        if cfg.Auto_Claim_Rewards ~= nil then return cfg.Auto_Claim_Rewards ~= false end
        return true
    end

    local function getTiers()
        if RPEconomyConfig and type(RPEconomyConfig.OnlineRewards) == "table" and #RPEconomyConfig.OnlineRewards > 0 then
            return RPEconomyConfig.OnlineRewards
        end
        return DEFAULT_TIERS
    end

    function K.TryRewardsOnce()
        if not K.running or K.panicTriggered then return false, "stopped" end
        if not isRewardsEnabled() then return false, "disabled" end
        if rewardBusy then
            rewardRetryPending = true
            return false, "busy"
        end
        if not (RPEconomyRequest and RPEconomyRequest:IsA("RemoteFunction")) then
            return false, "no_economy_remote"
        end

        rewardBusy = true
        rewardRetryPending = false

        local okRun, didClaim = pcall(function()
            local st = nil
            for _ = 1, 3 do
                if not K.running or K.panicTriggered then return false end
                local okSt, resSt = safeInvoke(RPEconomyRequest, 6, "rewards")
                if okSt and type(resSt) == "table" and resSt.ok ~= false and resSt.loaded ~= false then
                    st = resSt
                    break
                end
                task.wait(1.0)
            end
            if not st then
                rewardRetryPending = true
                return false
            end

            local claimedAny, attemptedAny = false, false
            if st.dailyClaimedToday == false then
                attemptedAny = true
                for _ = 1, 3 do
                    if not K.running or K.panicTriggered then break end
                    task.wait(0.4)
                    local okD, resD = safeInvoke(RPEconomyRequest, 6, "claimDaily")
                    if okD and type(resD) == "table" and resD.ok == true then
                        claimedAny = true
                        K.Notify("Auto Reward", tostring(resD.msg or "รับรางวัล Daily Login สำเร็จ!"))
                        break
                    end
                    task.wait(0.4)
                end
            end

            local pd = LocalPlayer:FindFirstChild("PlayerData")
            local secVal = pd and pd:FindFirstChild("OnlineSec")
            local maskVal = pd and pd:FindFirstChild("OnlineMask")
            local onlineSec = tonumber(st.onlineSec) or (secVal and tonumber(secVal.Value)) or 0
            local onlineMask = tonumber(st.onlineMask) or (maskVal and tonumber(maskVal.Value)) or 0
            local tiers = getTiers()

            for i, tier in ipairs(tiers) do
                if not K.running or K.panicTriggered then break end
                local bit = bit32.lshift(1, i - 1)
                local reqSec = (tonumber(tier.min) or 0) * 60
                if bit32.band(onlineMask, bit) == 0 and reqSec > 0 and onlineSec >= reqSec then
                    attemptedAny = true
                    for _ = 1, 3 do
                        if not K.running or K.panicTriggered then break end
                        task.wait(0.4)
                        local okO, resO = safeInvoke(RPEconomyRequest, 6, "claimOnline", i)
                        if okO and type(resO) == "table" and resO.ok == true then
                            onlineMask = bit32.bor(onlineMask, bit)
                            claimedAny = true
                            K.Notify("Auto Reward", tostring(resO.msg or ("รับรางวัลออนไลน์ขั้นที่ " .. tostring(i) .. " สำเร็จ!")))
                            break
                        end
                        task.wait(0.4)
                    end
                end
            end

            if attemptedAny and K.running and not K.panicTriggered then
                task.wait(0.35)
                local okV, stV = safeInvoke(RPEconomyRequest, 6, "rewards")
                if okV and type(stV) == "table" and stV.loaded ~= false then
                    if stV.dailyClaimedToday == false then
                        rewardRetryPending = true
                    else
                        local vSec = tonumber(stV.onlineSec) or onlineSec
                        local vMask = tonumber(stV.onlineMask) or onlineMask
                        for i, tier in ipairs(tiers) do
                            local bit = bit32.lshift(1, i - 1)
                            if bit32.band(vMask, bit) == 0 and vSec >= (tonumber(tier.min) or 0) * 60 then
                                rewardRetryPending = true
                                break
                            end
                        end
                    end
                end
            end

            return claimedAny
        end)

        rewardBusy = false
        if rewardRetryPending and K.running and not K.panicTriggered then
            task.delay(3.0, function()
                if K.running and not K.panicTriggered and isRewardsEnabled() then
                    pcall(K.TryRewardsOnce)
                end
            end)
        end
        return okRun and didClaim == true
    end

    -- Hook PlayerData OnlineSec / OnlineMask + 15s periodic check
    local function attachPd(pd)
        if not pd then return end
        local hooked = {}
        local function checkOnline()
            if not K.running or K.panicTriggered or not isRewardsEnabled() then return end
            if rewardBusy then rewardRetryPending = true; return end
            local secVal = pd:FindFirstChild("OnlineSec")
            local maskVal = pd:FindFirstChild("OnlineMask")
            local sec = secVal and tonumber(secVal.Value) or 0
            local mask = maskVal and tonumber(maskVal.Value) or 0
            for i, tier in ipairs(getTiers()) do
                local bit = bit32.lshift(1, i - 1)
                if bit32.band(mask, bit) == 0 and sec >= (tonumber(tier.min) or 0) * 60 then
                    task.spawn(K.TryRewardsOnce)
                    break
                end
            end
        end
        local function tryAttach(obj)
            if obj and obj:IsA("ValueBase") and (obj.Name == "OnlineSec" or obj.Name == "OnlineMask") and not hooked[obj] then
                hooked[obj] = true
                addConn(obj.Changed:Connect(checkOnline))
            end
        end
        tryAttach(pd:FindFirstChild("OnlineSec"))
        tryAttach(pd:FindFirstChild("OnlineMask"))
        addConn(pd.ChildAdded:Connect(tryAttach))
    end
    local pd = LocalPlayer:FindFirstChild("PlayerData")
    if pd then
        attachPd(pd)
    else
        addConn(LocalPlayer.ChildAdded:Connect(function(c)
            if c.Name == "PlayerData" then attachPd(c) end
        end))
    end

    task.spawn(function()
        while K.running and not K.panicTriggered do
            task.wait(15)
            if K.running and not K.panicTriggered and isRewardsEnabled() then
                pcall(K.TryRewardsOnce)
            end
        end
    end)
end

-- Auto Transfer (No hardcoded account; coordinates cleanly with AutoAvatar)
do
    local transferBusy = false
    local blockedTargets = {}
    local retryScheduled = false
    local debouncePending = false

    local function getTransferConfig()
        local cfg = getCfg()
        if cfg.Auto_Transfer == false then
            return nil, "disabled"
        end
        local rawBank = cfg.Transfer_Bank or cfg.Transfer_bank or cfg.transfer_bank
            or cfg.Transfer_ID_Bank or cfg.Transfer_Account
        local bankStr = (type(rawBank) == "number") and string.format("%.0f", rawBank) or tostring(rawBank or "")
        local acct = bankStr:gsub("%D", "")
        if #acct ~= 10 then
            return nil, "missing_or_invalid_bank"
        end
        local expectedName = cfg.Transfer_Name or cfg.Transfer_name or cfg.transfer_name or cfg.Transfer_username
        if type(expectedName) ~= "string" or expectedName == "" then
            return nil, "missing_transfer_name"
        end
        local threshold = math.floor(tonumber(cfg.Transfer_At) or 30000)
        local minKeep = math.max(0, math.floor(tonumber(cfg.Transfer_Keep) or 15000))
        if threshold < minKeep then threshold = minKeep end
        return {
            acct = acct,
            expectedName = expectedName,
            threshold = threshold,
            minKeep = minKeep,
        }, nil
    end

    function K.TryTransferOnce()
        if not K.running or K.panicTriggered then return false, "stopped" end
        local tCfg, cfgErr = getTransferConfig()
        if not tCfg then return false, cfgErr end

        -- Never transfer while purchase/fuel/repair/avatar workflows are actively holding funds
        if K.IsAutoAvatarRunning()
            or Mutex.physOwner == "AutoAvatar"
            or Mutex.physOwner == "Vending"
            or Mutex.physOwner == "VehicleFuel"
            or Mutex.physOwner == "Repair" then
            return false, "deferred_for_physical"
        end

        local targetKey = tCfg.acct .. "|" .. tCfg.expectedName:lower()
        if blockedTargets[targetKey] then
            return false, blockedTargets[targetKey]
        end
        if transferBusy or Mutex.ecoBusy then
            return false, "busy"
        end
        if not (BankRequest and BankRequest:IsA("RemoteFunction")) then
            return false, "no_bank_remote"
        end

        transferBusy = true
        Mutex.ecoBusy = true

        local okRun, resOk, resErr = pcall(function()
            local bankCfg = PhoneConfig and PhoneConfig.Bank
            local cooldown = (bankCfg and tonumber(bankCfg.TransferCooldown)) or 3
            local maxPerTx = (bankCfg and tonumber(bankCfg.MaxPerTransaction)) or 1000000
            if (os.clock() - (K.state.lastTransferAt or 0)) < (cooldown + 0.35) then
                return false, "cooldown"
            end

            local bank, okBank, initRes = K.GetBank(true)
            if not okBank then return false, "bank_not_ready" end

            if initRes and tostring(initRes.account or ""):gsub("%D", "") == tCfg.acct then
                blockedTargets[targetKey] = "own_account"
                return false, "own_account"
            end

            if bank < tCfg.threshold or bank <= tCfg.minKeep then
                return false, "below_threshold_or_keep"
            end

            local okLk, lk = safeInvoke(BankRequest, 6, "lookup", "account", tCfg.acct)
            if not (okLk and type(lk) == "table") then return false, "lookup_failed" end
            if lk.found ~= true or not lk.token or not lk.userId then
                local msg = lk.msg and tostring(lk.msg) or "account_not_found"
                if msg == "นี่คือบัญชีของคุณเอง" or msg == "ไม่พบบัญชีนี้" then
                    blockedTargets[targetKey] = msg
                end
                return false, msg
            end

            local respDigits = tostring(lk.account or ""):gsub("%D", "")
            if respDigits ~= "" and tCfg.acct:sub(-#respDigits) ~= respDigits then
                blockedTargets[targetKey] = "id_bank_mismatch"
                return false, "id_bank_mismatch"
            end
            if tostring(lk.name or ""):lower() ~= tCfg.expectedName:lower() then
                blockedTargets[targetKey] = "username_mismatch"
                return false, "username_mismatch"
            end

            local feePct = (bankCfg and tonumber(bankCfg.TransferFeePercent)) or 0
            local reserveNeed = K.GetRequiredSupplyReserve and K.GetRequiredSupplyReserve() or 0
            local keepInBank = math.max(tCfg.minKeep, reserveNeed)
            local rawExcess = bank - keepInBank
            if rawExcess < 1 then return false, "insufficient_keep" end

            local amount = (feePct <= 0) and rawExcess or math.floor(rawExcess / (1 + feePct / 100))
            amount = math.min(amount, maxPerTx)
            local fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
            while amount > 0 and (bank - amount - fee) < keepInBank do
                amount = amount - 1
                fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
            end
            if amount < 1 or (bank - amount - fee) < keepInBank then
                return false, "insufficient_keep"
            end

            task.wait(0.25)
            local liveCfg = getTransferConfig()
            if not (K.running and not K.panicTriggered and liveCfg and liveCfg.acct == tCfg.acct) then
                return false, "disabled"
            end

            K.state.lastTransferAt = os.clock()
            local okTx, tx = safeInvoke(BankRequest, 8, "transfer", lk.token, lk.userId, amount, "")
            if okTx and type(tx) == "table" and tx.ok == true then
                K.InvalidateBankCache()
                local remainBank = type(tx.bank) == "number" and math.floor(tx.bank) or (bank - amount - fee)
                K.SetCachedBank(remainBank)
                K.Notify(
                    "Auto Transfer",
                    string.format("โอน $%s ให้ @%s (%s) สำเร็จ (เหลือ $%s)", formatNumber(amount), tostring(lk.name), tCfg.acct, formatNumber(remainBank))
                )
                return true, nil
            end
            local msg = type(tx) == "table" and tx.msg and tostring(tx.msg) or tostring(tx or "transfer_failed")
            return false, msg
        end)

        Mutex.ecoBusy = false
        transferBusy = false
        if not okRun then return false, tostring(resOk) end
        return resOk, resErr
    end

    function K.RequestTransferCheck()
        if not K.running or K.panicTriggered then return end
        if not getTransferConfig() then return end
        if debouncePending then return end
        debouncePending = true
        task.delay(0.8, function()
            debouncePending = false
            if not K.running or K.panicTriggered then return end
            local ok, err = K.TryTransferOnce()
            if not ok and (err == "cooldown" or err == "deferred_for_physical" or err == "busy") then
                if not retryScheduled then
                    retryScheduled = true
                    task.delay(3.2, function()
                        retryScheduled = false
                        if K.running and not K.panicTriggered then K.RequestTransferCheck() end
                    end)
                end
            end
        end)
    end

    do
        local pd = LocalPlayer:FindFirstChild("PlayerData")
        local bv = pd and pd:FindFirstChild("Bank")
        if bv and bv:IsA("ValueBase") then
            addConn(bv.Changed:Connect(function()
                K.InvalidateBankCache()
                K.RequestTransferCheck()
            end))
        end
    end
    task.spawn(function()
        while K.running and not K.panicTriggered do
            task.wait(10)
            if K.running and not K.panicTriggered then
                K.RequestTransferCheck()
            end
        end
    end)
end

-- ============================================================================
-- 9. Vending System (Captures SaimaiVending.Open + "state", Zero UI Modal)
-- ============================================================================
do
    local lastOpenState = { cash = nil, bank = nil, receipt = nil, at = 0 }

    if VendingOpenEv and VendingOpenEv:IsA("RemoteEvent") then
        addConn(VendingOpenEv.OnClientEvent:Connect(function(payload)
            if type(payload) == "table" then
                lastOpenState.cash = tonumber(payload.cash)
                lastOpenState.bank = tonumber(payload.bank)
                if type(payload.receipt) == "string" and payload.receipt ~= "" then
                    lastOpenState.receipt = payload.receipt
                end
                lastOpenState.at = os.clock()
            end
            -- Suppress modal/blur immediately when script is running
            if K.state.enabled then
                task.defer(function()
                    local vGui = LocalPlayer.PlayerGui:FindFirstChild("SaimaiVendingGui")
                    if vGui then pcall(function() vGui.Enabled = false end) end
                    LocalPlayer:SetAttribute("SaimaiVendingOpen", nil)
                    local blur = Lighting:FindFirstChild("SaimaiVendingBlur")
                    if blur then pcall(function() blur.Size = 0 end) end
                end)
            end
        end))
    end

    local FIXED_VENDING_TP_POS = Vector3.new(6549.02734375, 638.71875, -331.6833190917969)

    local KNOWN_VENDING_POS = {
        Vector3.new(6540.6, 636.8, -332.1),
        Vector3.new(4651.9, 634.1, -363.7),
        Vector3.new(7210.5, 634.1, -1697.9),
        Vector3.new(5871.5, 634.1, -1654.9),
        Vector3.new(4909.5, 634.2, -1713.4),
        Vector3.new(5253.5, 634.1, -410.0),
        Vector3.new(6613.5, 641.1, -2427.6),
        Vector3.new(2828.2, 634.4, -1429.6),
        Vector3.new(4468.2, 805.9, 516.2),
        Vector3.new(8168.1, 643.8, -2721.9),
    }

    local function findNearestVendingStand(curPos)
        local bestPos, bestDist, bestPP, bestPPPos = nil, math.huge, nil, nil
        for _, c in ipairs(Workspace:GetChildren()) do
            if c.Name == "SaimaiVendingMachine" and c:IsA("Model") then
                local ppPart = c:FindFirstChild("VendingPromptPart")
                local pp = c:FindFirstChildWhichIsA("ProximityPrompt", true)
                local pv = c:GetPivot()
                local stand = (ppPart and ppPart:IsA("BasePart")) and (ppPart.Position + pv.LookVector * 3) or (pv.Position + pv.LookVector * 4)
                local d = (stand - curPos).Magnitude
                if d < bestDist then
                    bestDist = d
                    bestPos = stand
                    bestPP = pp
                    bestPPPos = (ppPart and ppPart:IsA("BasePart")) and ppPart.Position or pv.Position
                end
            end
        end
        if bestPos then return bestPos, bestDist, bestPP, bestPPPos end
        for _, p in ipairs(KNOWN_VENDING_POS) do
            local d = (p - curPos).Magnitude
            if d < bestDist then bestDist = d; bestPos = p end
        end
        return bestPos, bestDist, nil, bestPos
    end

    function K.CloseVendingUI()
        if VendingReq and VendingReq:IsA("RemoteFunction") then
            task.spawn(function() safeInvoke(VendingReq, 3, "close") end)
        end
        local vGui = LocalPlayer.PlayerGui:FindFirstChild("SaimaiVendingGui")
        if vGui then pcall(function() vGui.Enabled = false end) end
        LocalPlayer:SetAttribute("SaimaiVendingOpen", nil)
        local blur = Lighting:FindFirstChild("SaimaiVendingBlur")
        if blur then pcall(function() blur.Size = 0 end) end
    end

    function K.OpenNearestVending(minCost)
        if not (VendingReq and VendingReq:IsA("RemoteFunction")) then
            return false, "no_vending_remote"
        end
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return false, "no_char" end

        local req = tonumber(minCost) or 1
        local prePayable = K.GetPayableMoney(true)
        if prePayable < req then
            return false, "insufficient_funds", prePayable
        end

        local targetHub = FIXED_VENDING_TP_POS
        if (hrp.Position - targetHub).Magnitude > 6.5 then
            local okTP, errTP = K.SafeTP(targetHub, { requireEnabled = true, arriveRadius = 3.5 })
            if not okTP then return false, tostring(errTP) end
        end

        local exactPos, exactDist, exactPP, exactPPPos = nil, math.huge, nil, nil
        local waitStream = os.clock() + 2.5
        while os.clock() < waitStream do
            exactPos, exactDist, exactPP, exactPPPos = findNearestVendingStand(targetHub)
            if exactPP then break end
            task.wait(0.15)
        end

        hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hrp and exactPPPos then
            local distToPP = (hrp.Position - exactPPPos).Magnitude
            if distToPP > 18 then
                local okTP2, errTP2 = K.SafeTP(targetHub, { requireEnabled = true, arriveRadius = 3.5 })
                if not okTP2 then return false, tostring(errTP2) end
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                distToPP = hrp and (hrp.Position - exactPPPos).Magnitude or distToPP
            end
            if distToPP > 8.2 and hum and exactPos then
                local walkDeadline = os.clock() + 1.5
                while os.clock() < walkDeadline and K.state.enabled and K.running do
                    hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    if not hrp or (hrp.Position - exactPPPos).Magnitude <= 7.8 then break end
                    hum:MoveTo(exactPos)
                    task.wait(0.1)
                end
                if hum then hum:Move(Vector3.zero) end
            end
        end
        local vendPP = exactPP

        ch = LocalPlayer.Character
        local ragDeadline = os.clock() + 1.0
        while ch and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < ragDeadline do
            task.wait(0.05)
        end

        lastOpenState.at = 0
        lastOpenState.receipt = nil
        if vendPP then
            for attempt = 1, 3 do
                if lastOpenState.receipt then break end
                safeFirePrompt(vendPP, attempt > 1)
                local w = os.clock() + 0.40
                while os.clock() < w and not lastOpenState.receipt do
                    task.wait(0.04)
                end
                if lastOpenState.receipt then break end
            end
        end

        local cash = lastOpenState.cash or K.GetCash()
        local bank = lastOpenState.bank or K.GetBank()
        local receipt = lastOpenState.receipt

        if not receipt or receipt == "" then
            for stTry = 1, 2 do
                RemoteGate.waitCooldown("vendingReq", 0.55)
                local okSt, vSt = safeInvoke(VendingReq, 6, "state")
                RemoteGate.lastAt["vendingReq"] = os.clock()
                if okSt and type(vSt) == "table" then
                    if type(vSt.cash) == "number" then cash = vSt.cash end
                    if type(vSt.bank) == "number" then bank = vSt.bank end
                    if type(vSt.receipt) == "string" and vSt.receipt ~= "" then
                        receipt = vSt.receipt
                        break
                    end
                    local vMsg = tostring(vSt.msg or "")
                    if RemoteGate.isRateLimitedMsg(vMsg) and stTry < 2 then
                        RemoteGate.bumpCooldown("vendingReq", 0.65)
                    else
                        break
                    end
                else
                    break
                end
            end
        end
        if not receipt or receipt == "" then
            return false, "vending_receipt_failed"
        end

        local account, balance
        if cash >= req then
            account, balance = "cash", cash
        elseif bank >= req then
            account, balance = "bank", bank
        elseif bank > cash then
            account, balance = "bank", bank
        else
            account, balance = "cash", cash
        end
        return true, account, balance, receipt
    end

    function K.VendingBuyCart(cart, account, receipt)
        if not (VendingReq and VendingReq:IsA("RemoteFunction")) then
            return false, "no_vending_remote", receipt
        end
        local curReceipt = receipt
        local lastRes = nil
        local gapSec = math.max(1.02, (VendingConfig and tonumber(VendingConfig.Gap) or 1) + 0.04)
        for buyTry = 1, 3 do
            RemoteGate.waitCooldown("vendingReq", gapSec)
            local okBuy, resBuy = safeInvoke(VendingReq, 6, "buy", cart, account, curReceipt)
            RemoteGate.lastAt["vendingReq"] = os.clock()
            lastRes = resBuy
            if type(resBuy) == "table" and type(resBuy.receipt) == "string" then
                curReceipt = resBuy.receipt
            end
            if okBuy and type(resBuy) == "table" and resBuy.ok == true then
                if type(resBuy.bank) == "number" then K.SetCachedBank(resBuy.bank) end
                return true, resBuy, curReceipt
            end
            local msg = type(resBuy) == "table" and tostring(resBuy.msg or "") or tostring(resBuy or "")
            if msg:find("เงิน", 1, true) then
                break
            elseif RemoteGate.isRateLimitedMsg(msg) and buyTry < 3 then
                RemoteGate.bumpCooldown("vendingReq", math.max(1.08, gapSec))
            else
                break
            end
        end
        return false, lastRes, curReceipt
    end
end

-- ============================================================================
-- 10. Walk + Sprint Navigation (Heartbeat + RenderStepped Dual-Drive for Minimize)
-- ============================================================================
do
    local function releaseWalkInputs()
        local mobEv = LocalPlayer:FindFirstChild("SaimaiMobileInput")
        if mobEv and mobEv:IsA("BindableEvent") then
            pcall(function() mobEv:Fire("macroUp", { id = "duckx_walk_sprint" }) end)
        end
        pcall(function() RunService:UnbindFromRenderStep("DuckX_WalkAnim") end)
    end

    local activeVehicleNoclipRestore = nil

    function K.ReleaseVehicleNoclip()
        if activeVehicleNoclipRestore then
            pcall(activeVehicleNoclipRestore)
            activeVehicleNoclipRestore = nil
        end
    end

    function K.ReleaseAllBackgroundInputs()
        K.ReleaseVehicleNoclip()
        local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
        if carEv and carEv:IsA("BindableEvent") then
            for _, act in ipairs({ "Car_Gas", "Car_Brake", "Car_Left", "Car_Right" }) do
                pcall(function() carEv:Fire(act, false) end)
            end
        end
        releaseWalkInputs()
        pcall(function()
            local pm = LocalPlayer:FindFirstChild("PlayerScripts") and LocalPlayer.PlayerScripts:FindFirstChild("PlayerModule")
            if pm then require(pm):GetControls():Enable() end
        end)
    end

    local walkHistory = {
        lastStyle = nil,
        lastCurveSign = 1,
        lastCombo = nil,
        lastSlideStartAt = -100,
        lastHopAt = -100,
    }
    local walkPathCache = {}
    local walkPathCacheOrder = {}
    local fishingBridgeCache = { zone = nil, data = nil }

    local function getFishingBridgeData(anchorPos, goalPos)
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        if not (fz and fz:IsA("BasePart")) then return nil end
        local fzPos = fz.Position
        local nearZone = (anchorPos and (Vector2.new(anchorPos.X - fzPos.X, anchorPos.Z - fzPos.Z)).Magnitude <= 190)
            or (goalPos and (Vector2.new(goalPos.X - fzPos.X, goalPos.Z - fzPos.Z)).Magnitude <= 190)
        if not nearZone then return nil end

        if fishingBridgeCache.zone == fz and fishingBridgeCache.data then
            return fishingBridgeCache.data
        end

        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.RespectCanCollide = true
        rp.IgnoreWater = false
        local ex = {}
        if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer and p.Character then table.insert(ex, p.Character) end
        end
        rp.FilterDescendantsInstances = ex

        local STEP = 5
        local x0 = math.floor((fzPos.X - 85) / STEP) * STEP
        local x1 = math.ceil((fzPos.X + 95) / STEP) * STEP
        local z0 = math.floor((fzPos.Z - 85) / STEP) * STEP
        local z1 = math.ceil((fzPos.Z + 80) / STEP) * STEP
        local gx0, gx1 = math.floor(x0 / STEP), math.ceil(x1 / STEP)
        local gz0, gz1 = math.floor(z0 / STEP), math.ceil(z1 / STEP)

        local deckGrid, marginGrid = {}, {}
        local minDeckX, maxDeckX, minDeckZ, maxDeckZ = 1e9, -1e9, 1e9, -1e9
        local deckYSum, deckCnt = 0, 0
        local function keyXZ(cx, cz) return cx * 10000 + cz end

        for cx = gx0, gx1 do
            for cz = gz0, gz1 do
                local wx, wz = cx * STEP, cz * STEP
                local hTop = Workspace:Raycast(Vector3.new(wx, 654, wz), Vector3.new(0, -36, 0), rp)
                if hTop and hTop.Instance ~= Workspace.Terrain and hTop.Material ~= Enum.Material.Water and hTop.Position.Y >= 631.8 and hTop.Position.Y <= 638.5 then
                    local hBelow = Workspace:Raycast(Vector3.new(wx, hTop.Position.Y - 1.2, wz), Vector3.new(0, -25, 0), rp)
                    if (not hBelow) or hBelow.Material == Enum.Material.Water or hBelow.Position.Y < (hTop.Position.Y - 1.4) then
                        deckGrid[keyXZ(cx, cz)] = hTop.Position.Y
                        minDeckX = math.min(minDeckX, wx)
                        maxDeckX = math.max(maxDeckX, wx)
                        minDeckZ = math.min(minDeckZ, wz)
                        maxDeckZ = math.max(maxDeckZ, wz)
                        deckYSum = deckYSum + hTop.Position.Y
                        deckCnt = deckCnt + 1
                    end
                end
            end
        end
        if deckCnt < 8 then return nil end

        local deckSurfaceY = deckYSum / deckCnt
        -- 10-stud (2 cells) keep-out perimeter around all bridge edges while still below deck level
        for cx = gx0, gx1 do
            for cz = gz0, gz1 do
                local dy = deckGrid[keyXZ(cx, cz)]
                if dy then
                    for dx = -2, 2 do
                        for dz = -2, 2 do
                            local nk = keyXZ(cx + dx, cz + dz)
                            if not deckGrid[nk] then
                                marginGrid[nk] = math.max(marginGrid[nk] or 0, dy)
                            end
                        end
                    end
                end
            end
        end

        local function checkCell(pos)
            if not pos then return "CLEAR", nil end
            local cx = math.floor(pos.X / STEP + 0.5)
            local cz = math.floor(pos.Z / STEP + 0.5)
            local k = keyXZ(cx, cz)
            local dy = deckGrid[k]
            -- Once character/waypoint is up on top of the deck (>= dy + 1.0), they are safe
            if dy then
                if pos.Y < (dy + 1.0) then
                    return "UNDER", dy
                end
                return "ON_DECK", dy
            end
            local my = marginGrid[k]
            if my and pos.Y < (my + 0.6) then
                return "MARGIN", my
            end
            return "CLEAR", nil
        end

        local function probeDryTerrain(wx, wz, minY)
            local h = Workspace:Raycast(Vector3.new(wx, 654, wz), Vector3.new(0, -40, 0), rp)
            if h and h.Instance == Workspace.Terrain and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.65 and h.Position.Y >= (minY or 621.0) then
                local pt = h.Position + Vector3.new(0, 3.0, 0)
                local tag = checkCell(pt)
                if tag == "CLEAR" then return pt end
            end
            return nil
        end

        -- Landside West gates sitting cleanly on high Terrain (Y >= deckSurfaceY - 0.8) outside bridge shadow & SAIMAI_Cabinet
        local westGateX = minDeckX + 12
        local gates = {}
        for _, gx in ipairs({ westGateX - 6, westGateX + 2 }) do
            for _, gz in ipairs({ minDeckZ - 4, (minDeckZ + fzPos.Z) * 0.5, fzPos.Z, (maxDeckZ + fzPos.Z) * 0.5 - 6 }) do
                local gp = probeDryTerrain(gx, gz, deckSurfaceY - 0.8)
                if gp and Vector2.new(gp.X - 7186.3, gp.Z + 196.4).Magnitude > 8.5 then
                    local dup = false
                    for _, exG in ipairs(gates) do
                        if (exG - gp).Magnitude < 10 then dup = true; break end
                    end
                    if not dup then table.insert(gates, gp) end
                end
            end
        end
        if #gates == 0 then
            for gx = math.floor(fzPos.X - 75), math.floor(fzPos.X - 42), 8 do
                for gz = math.floor(fzPos.Z - 75), math.floor(fzPos.Z + 45), 14 do
                    local gp = probeDryTerrain(gx, gz, deckSurfaceY - 0.8)
                    if gp then table.insert(gates, gp); if #gates >= 5 then break end end
                end
                if #gates >= 5 then break end
            end
        end

        local apronsSouth, apronsNorth = {}, {}
        for _, pt in ipairs({
            probeDryTerrain(minDeckX + 94, minDeckZ - 15, 622.0),
            probeDryTerrain(minDeckX + 84, minDeckZ - 18, 622.0),
            probeDryTerrain(minDeckX + 24, minDeckZ - 16, 628.0),
        }) do
            if pt then table.insert(apronsSouth, pt) end
        end
        for _, pt in ipairs({
            probeDryTerrain(minDeckX + 42, -74, 622.0),
            probeDryTerrain(minDeckX + 25, -78, 626.0),
            probeDryTerrain(minDeckX + 20, maxDeckZ - 16, 626.0),
        }) do
            if pt then table.insert(apronsNorth, pt) end
        end

        local data = {
            fzCenter = fzPos,
            deckY = deckSurfaceY,
            minX = minDeckX, maxX = maxDeckX,
            minZ = minDeckZ, maxZ = maxDeckZ,
            checkCell = checkCell,
            gates = gates,
            apronsSouth = apronsSouth,
            apronsNorth = apronsNorth,
        }
        fishingBridgeCache.zone = fz
        fishingBridgeCache.data = data
        return data
    end

    function K.WalkAndSprintTo(targetPos, arriveRadius, opts)
        if type(arriveRadius) == "table" and opts == nil then
            opts = arriveRadius
            arriveRadius = nil
        end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not (hum and hrp) then return false end

        local shifting = false
        local lastSprintSyncAt = 0
        local function fireSprintMacro(on)
            local mobEv = LocalPlayer:FindFirstChild("SaimaiMobileInput")
            if mobEv and mobEv:IsA("BindableEvent") then
                pcall(function()
                    if on then
                        mobEv:Fire("macroDown", { id = "duckx_walk_sprint", keys = { "Shift" } })
                    else
                        mobEv:Fire("macroUp", { id = "duckx_walk_sprint" })
                    end
                end)
            end
        end
        local function setSprint(on, force)
            if on then
                local ws = hum and hum.WalkSpeed or 0
                local curStam = tonumber(LocalPlayer:GetAttribute("Stamina")) or 100
                local lostSprint = (ws < 14) or (curStam >= 45 and ws < 20)
                if not shifting or force or (shifting and lostSprint and (os.clock() - lastSprintSyncAt) > 0.35) then
                    shifting = true
                    lastSprintSyncAt = os.clock()
                    fireSprintMacro(true)
                end
            elseif shifting or force then
                shifting = false
                fireSprintMacro(false)
            end
        end

        local prevAutoRotate = hum.AutoRotate
        hum.AutoRotate = true
        local radius = arriveRadius or 2.5

        local obsParams = RaycastParams.new()
        obsParams.FilterType = Enum.RaycastFilterType.Exclude
        obsParams.RespectCanCollide = true
        obsParams.IgnoreWater = true
        local obsOverlapParams = OverlapParams.new()
        obsOverlapParams.FilterType = Enum.RaycastFilterType.Exclude
        obsOverlapParams.RespectCanCollide = true
        local groundParams = RaycastParams.new()
        groundParams.FilterType = Enum.RaycastFilterType.Exclude
        groundParams.RespectCanCollide = true
        groundParams.IgnoreWater = false

        local function refreshLosFilter()
            local ex = { ch }
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LocalPlayer and p.Character then table.insert(ex, p.Character) end
            end
            obsParams.FilterDescendantsInstances = ex
            obsOverlapParams.FilterDescendantsInstances = ex
            groundParams.FilterDescendantsInstances = ex
        end
        refreshLosFilter()

        local waypoints = {}
        local segIdx = 1
        local hasValidPath = false
        local recomputeAt = 0
        local allowShore = (type(opts) == "table" and opts.allowShore == true)
        local isFishingWalk = (type(opts) == "table" and opts.isFishing == true)
        local isGardenWalk = (type(opts) == "table" and opts.isGarden == true)
        local ignoreEnabled = (type(opts) == "table" and opts.ignoreEnabled == true)
        local isDirectWalk = isFishingWalk or isGardenWalk
        local function isWalkEnabled() return ignoreEnabled or K.state.enabled end

        local bridgeData = getFishingBridgeData(hrp.Position, targetPos)
        local goalDeckY = bridgeData and bridgeData.deckY or 633.2

        local function isUnderOverhead(pos, maxDist)
            if bridgeData then
                local tag = bridgeData.checkCell(pos)
                if tag == "UNDER" then return true end
                if tag == "ON_DECK" then return false end
            end
            local upHit = Workspace:Raycast(pos + Vector3.new(0, 1.8, 0), Vector3.new(0, maxDist or 14.0, 0), obsParams)
            if not (upHit and upHit.Instance ~= Workspace.Terrain) then return false end
            -- Gazebo roofs above the top deck (>= 639) must not mark an elevated player as "under bridge"
            if pos.Y >= (goalDeckY + 1.0) and targetPos.Y <= (upHit.Position.Y + 0.5) then
                return false
            end
            return true
        end

        local function isNearBridgeUnder(pos)
            if bridgeData then
                local tag = bridgeData.checkCell(pos)
                return (tag == "UNDER" or tag == "MARGIN")
            end
            if isUnderOverhead(pos, 14.0) then return true end
            for _, off in ipairs({ Vector3.new(4.5, 0, 0), Vector3.new(-4.5, 0, 0), Vector3.new(0, 0, 4.5), Vector3.new(0, 0, -4.5) }) do
                if isUnderOverhead(pos + off, 14.0) then return true end
            end
            return false
        end

        local function isPlayerUpOnBridge(pos)
            if not bridgeData then return false end
            local tag = bridgeData.checkCell(pos)
            if tag == "ON_DECK" then return true end
            return (tag == "MARGIN" and pos.Y >= (bridgeData.deckY + 0.6))
        end

        local function isSpotDryClear(pos)
            local h = Workspace:Raycast(pos + Vector3.new(0, 5.0, 0), Vector3.new(0, -12.0, 0), groundParams)
            if not h or h.Material == Enum.Material.Water or h.Normal.Y < 0.55 then return nil end
            if math.abs((h.Position.Y + 3) - pos.Y) > 5.5 then return nil end
            local cand = h.Position + Vector3.new(0, 3.0, 0)
            local blk = Workspace:Spherecast(cand + Vector3.new(0, 0.5, 0), 0.75, Vector3.new(0, 1.5, 0), obsParams)
            if blk then return nil end
            -- Avoid starting/ending ComputeAsync inside tall props like SAIMAI_Cabinet (causes NavMesh stalls)
            local boxHits = Workspace:GetPartBoundsInRadius(cand + Vector3.new(0, 0.8, 0), 1.45, obsOverlapParams)
            for _, bp in ipairs(boxHits) do
                if bp ~= Workspace.Terrain and bp ~= h.Instance and bp.CanCollide and bp.Size.Y >= 2.0 and (bp.Position.Y + bp.Size.Y * 0.5) > (h.Position.Y + 1.3) then
                    return nil
                end
            end
            return cand
        end

        local function snapToDryOffset(pos, expandRing)
            local cands = {}
            local seen = {}
            local function addCand(v)
                local key = string.format("%d_%d", math.floor(v.X / 2), math.floor(v.Z / 2))
                if not seen[key] then
                    seen[key] = true
                    table.insert(cands, v)
                end
            end
            local fastDry = isSpotDryClear(pos)
            if fastDry then
                addCand(fastDry)
                if not expandRing then
                    return cands
                end
            end
            for _, rad in ipairs(expandRing and { 3.5, 6.5, 9.5 } or { 3.5, 6.5 }) do
                for a = 0, (expandRing and 11 or 7) do
                    local th = (a / (expandRing and 12 or 8)) * math.pi * 2
                    local probe = pos + Vector3.new(math.cos(th) * rad, 0, math.sin(th) * rad)
                    local cand = isSpotDryClear(probe)
                    if cand then
                        addCand(cand)
                    end
                end
            end
            if #cands == 0 then
                table.insert(cands, pos)
            end
            return cands
        end

        local function isSegmentSafeAndClear(pA, pB)
            local diffXZ = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local distXZ = diffXZ.Magnitude
            if distXZ < 0.5 then return true end
            if distXZ > 60 or math.abs(pB.Y - pA.Y) > 3.2 then return false end
            local pAHrp = pA + Vector3.new(0, 3.0, 0)
            local pBHrp = pB + Vector3.new(0, 3.0, 0)
            if bridgeData and math.abs(pB.Y - pA.Y) > 1.8 and (bridgeData.checkCell(pAHrp) == "ON_DECK" or bridgeData.checkCell(pBHrp) == "ON_DECK") then
                return false
            end

            local dir = diffXZ.Unit
            local waistHit = Workspace:Spherecast(Vector3.new(pA.X, pA.Y + 2.8, pA.Z), 1.25, dir * distXZ, obsParams)
            if waistHit and waistHit.Normal.Y < 0.55 then return false end
            local shinHit = Workspace:Spherecast(Vector3.new(pA.X, pA.Y + 1.2, pA.Z), 0.85, dir * distXZ, obsParams)
            if shinHit and shinHit.Normal.Y < 0.55 then return false end

            local steps = math.max(3, math.ceil(distXZ / 2.5))
            for s = 1, steps do
                local alpha = s / steps
                local sample = pA:Lerp(pB, alpha)
                local gHit = Workspace:Raycast(sample + Vector3.new(0, 4.5, 0), Vector3.new(0, -12.0, 0), groundParams)
                if not gHit or gHit.Material == Enum.Material.Water or gHit.Normal.Y < 0.55 then
                    return false
                end
                if math.abs(gHit.Position.Y - sample.Y) > 3.0 then
                    return false
                end
                if bridgeData then
                    local gPt = gHit.Position + Vector3.new(0, 3.0, 0)
                    local sTag = bridgeData.checkCell(gPt)
                    if sTag == "UNDER" or (sTag == "MARGIN" and not isPlayerUpOnBridge(pAHrp)) then
                        return false
                    end
                elseif isFishingWalk and (not isUnderOverhead(pA, 14.0)) and gHit.Position.Y < (targetPos.Y - 3.5) and isNearBridgeUnder(gHit.Position + Vector3.new(0, 3.0, 0)) then
                    return false
                end
            end
            return true
        end

        local function smoothWaypoints(rawList)
            if #rawList <= 2 then return rawList end
            local out = { rawList[1] }
            local i = 1
            while i < #rawList do
                local farthest = i + 1
                local maxLook = math.min(#rawList, i + 12)
                for j = maxLook, i + 2, -1 do
                    if rawList[j].Action ~= Enum.PathWaypointAction.Jump and isSegmentSafeAndClear(rawList[i].Position, rawList[j].Position) then
                        farthest = j
                        break
                    end
                end
                table.insert(out, rawList[farthest])
                i = farthest
            end
            return out
        end

        local function scorePath(list)
            local totalLen, penalty = 0, 0
            local goalGroundY = targetPos.Y - 3.0
            local startAlreadyUp = bridgeData and isPlayerUpOnBridge(hrp.Position)
            local startTag = bridgeData and bridgeData.checkCell(hrp.Position) or "CLEAR"
            local startedOutside = (startTag == "CLEAR")
            local goalOnBridge = bridgeData and (targetPos.Y >= (bridgeData.deckY + 0.5)) and (bridgeData.checkCell(targetPos) == "ON_DECK" or isFishingWalk)
            local bridgePenaltyPts = 0
            local exitedUnder = false
            local underRunCount = 0
            for i = 2, #list do
                local a, b = list[i - 1].Position, list[i].Position
                totalLen = totalLen + (b - a).Magnitude
                local dy = math.abs(b.Y - a.Y)
                if dy > 3.5 then penalty = penalty + 10 end
                if list[i].Action == Enum.PathWaypointAction.Jump then penalty = penalty + 18 end
                local g = Workspace:Raycast(b + Vector3.new(0, 3.0, 0), Vector3.new(0, -9.0, 0), groundParams)
                if not g or g.Material == Enum.Material.Water or g.Normal.Y < 0.55 then
                    penalty = penalty + 35
                end
                if bridgeData then
                    local bCheck = Vector3.new(b.X, b.Y + 3.0, b.Z)
                    local bTag = bridgeData.checkCell(bCheck)
                    if startAlreadyUp and goalOnBridge then
                        -- Already up on top of bridge: forbid dropping down underneath
                        if b.Y < (bridgeData.deckY - 1.5) or bTag == "UNDER" or bTag == "MARGIN" then
                            penalty = penalty + 900
                            bridgePenaltyPts = bridgePenaltyPts + 1
                        end
                    elseif startedOutside then
                        -- Started outside bridge shadow: forbid UNDER, softly prefer detours clear of MARGIN
                        if bTag == "UNDER" then
                            penalty = penalty + 900
                            bridgePenaltyPts = bridgePenaltyPts + 1
                        elseif bTag == "MARGIN" and b.Y < (bridgeData.deckY - 0.8) then
                            local nearGoalXZ = Vector2.new(b.X - targetPos.X, b.Z - targetPos.Z).Magnitude <= 12.0
                            if not (nearGoalXZ and not goalOnBridge) then
                                penalty = penalty + ((isFishingWalk or goalOnBridge) and 95 or 45)
                                bridgePenaltyPts = bridgePenaltyPts + 1
                            end
                        end
                    else
                        -- Started UNDER/MARGIN: allow exiting straight out once, forbid re-entering below deck
                        if bTag == "CLEAR" or bTag == "ON_DECK" then
                            exitedUnder = true
                        elseif bTag == "UNDER" then
                            underRunCount = underRunCount + 1
                            if exitedUnder then
                                penalty = penalty + 900
                                bridgePenaltyPts = bridgePenaltyPts + 1
                            elseif underRunCount > 16 then
                                penalty = penalty + 180
                                bridgePenaltyPts = bridgePenaltyPts + 1
                            end
                        elseif bTag == "MARGIN" and b.Y < (bridgeData.deckY - 0.8) and exitedUnder then
                            local nearGoalXZ = Vector2.new(b.X - targetPos.X, b.Z - targetPos.Z).Magnitude <= 12.0
                            if not (nearGoalXZ and not goalOnBridge) then
                                penalty = penalty + ((isFishingWalk or goalOnBridge) and 95 or 45)
                                bridgePenaltyPts = bridgePenaltyPts + 1
                            end
                        end
                    end
                elseif isFishingWalk and (not isUnderOverhead(hrp.Position, 14.0)) and b.Y < (goalGroundY - 2.0) and isNearBridgeUnder(b) then
                    penalty = penalty + 260
                    bridgePenaltyPts = bridgePenaltyPts + 1
                elseif (goalGroundY - b.Y) > 4.5 and isUnderOverhead(b, 14.0) then
                    penalty = penalty + 180
                    bridgePenaltyPts = bridgePenaltyPts + 1
                end
            end
            local lastPt = list[#list] and list[#list].Position
            if lastPt then
                if math.abs(lastPt.Y - goalGroundY) > 4.5 and math.abs(lastPt.Y - targetPos.Y) > 4.5 then
                    penalty = penalty + 1200
                end
                local endXZ = Vector2.new(lastPt.X - targetPos.X, lastPt.Z - targetPos.Z).Magnitude
                if endXZ > 6.5 then
                    penalty = penalty + 400
                end
            end
            return totalLen + penalty, bridgePenaltyPts
        end

        local function findBridgeEscapePath(startPos, goalPos, optsList)
            local radii = { 16, 30, 48 }
            local subOpts = optsList[4] or optsList[2] or optsList[1]
            local bestCombined, bestLen = nil, math.huge
            local tried = 0
            local escStartT = os.clock()
            for _, r in ipairs(radii) do
                if bestCombined and r > bestLen + 15 then break end
                if (os.clock() - escStartT) > 0.65 then break end
                for a = 0, 7 do
                    if (os.clock() - escStartT) > 0.65 then return bestCombined end
                    local th = (a / 8) * math.pi * 2
                    local probe = Vector3.new(startPos.X + math.cos(th) * r, startPos.Y + 12, startPos.Z + math.sin(th) * r)
                    local h = Workspace:Raycast(probe, Vector3.new(0, -32, 0), groundParams)
                    if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.65 then
                        local candPos = h.Position + Vector3.new(0, 3.0, 0)
                        if not isUnderOverhead(candPos, 12.0) and math.abs(candPos.Y - startPos.Y) <= 6.5 then
                            tried = tried + 1
                            local p2 = PathfindingService:CreatePath(subOpts)
                            local ok2 = pcall(function() p2:ComputeAsync(candPos, goalPos) end)
                            if ok2 and p2.Status == Enum.PathStatus.Success then
                                local l2 = p2:GetWaypoints()
                                local end2 = l2 and l2[#l2] and l2[#l2].Position
                                if #l2 >= 2 and end2 and math.abs(end2.Y - goalPos.Y) <= 4.5 and Vector2.new(end2.X - goalPos.X, end2.Z - goalPos.Z).Magnitude <= 6.5 then
                                    local p1 = PathfindingService:CreatePath(subOpts)
                                    local ok1 = pcall(function() p1:ComputeAsync(startPos, candPos) end)
                                    local l1 = (ok1 and p1.Status == Enum.PathStatus.Success) and p1:GetWaypoints() or nil
                                    if (l1 and #l1 >= 2) or isSegmentSafeAndClear(startPos, candPos) then
                                        local combined = {}
                                        if l1 and #l1 >= 2 then
                                            for _, wp in ipairs(l1) do table.insert(combined, wp) end
                                        else
                                            table.insert(combined, { Position = startPos, Action = Enum.PathWaypointAction.Walk })
                                            table.insert(combined, { Position = candPos, Action = Enum.PathWaypointAction.Walk })
                                        end
                                        for k = 2, #l2 do table.insert(combined, l2[k]) end
                                        local len = scorePath(combined)
                                        if len < bestLen then
                                            bestLen = len
                                            bestCombined = combined
                                        end
                                        if len < 260 then return bestCombined end
                                    end
                                end
                            end
                            if tried >= 4 or (os.clock() - escStartT) > 0.65 then return bestCombined end
                        end
                    end
                end
            end
            return bestCombined
        end

        local function findBridgeDetourPath(startPos, goalPos, optsList)
            if not (bridgeData and #bridgeData.gates > 0) then return nil, math.huge end
            local subOpts = optsList[2] or optsList[1]
            local jumpOpts = optsList[4] or optsList[#optsList] or subOpts
            local sortedGates = {}
            for _, gt in ipairs(bridgeData.gates) do table.insert(sortedGates, gt) end
            table.sort(sortedGates, function(a, b) return (a - startPos).Magnitude < (b - startPos).Magnitude end)

            local startTag = bridgeData.checkCell(startPos)
            local startUp = isPlayerUpOnBridge(startPos)
            local belowDeck = startPos.Y < (bridgeData.deckY + 0.5)
            local goalBelowDeck = goalPos.Y < (bridgeData.deckY - 1.5)
            local southSide = startPos.Z <= bridgeData.fzCenter.Z
            local apronPool = southSide and bridgeData.apronsSouth or bridgeData.apronsNorth
            local goalSouth = goalPos.Z <= bridgeData.fzCenter.Z
            local goalAprons = goalSouth and bridgeData.apronsSouth or bridgeData.apronsNorth

            local chains = {}
            local detStartT = os.clock()
            local sCands = snapToDryOffset(startPos, false)
            local sPt = isSpotDryClear(startPos) or sCands[1] or startPos
            if startUp and goalBelowDeck then
                -- Descending from top of bridge to low beach/plots: exit West Gate -> outer aprons -> beach goal
                local exitGate = sortedGates[1]
                for _, gt in ipairs(sortedGates) do
                    local gSouth = gt.Z <= bridgeData.fzCenter.Z
                    if gSouth == goalSouth then exitGate = gt; break end
                end
                if #goalAprons >= 2 then
                    table.insert(chains, { sPt, exitGate, goalAprons[#goalAprons], goalAprons[1], goalPos })
                    table.insert(chains, { sPt, sortedGates[1], goalAprons[#goalAprons], goalAprons[1], goalPos })
                end
                for _, ap in ipairs(goalAprons) do
                    table.insert(chains, { sPt, exitGate, ap, goalPos })
                end
            elseif belowDeck or startTag == "UNDER" or startTag == "MARGIN" then
                if southSide and #apronPool >= 2 then
                    table.insert(chains, { sPt, apronPool[1], apronPool[#apronPool], sortedGates[1], goalPos })
                end
                for _, ap in ipairs(apronPool) do
                    for gi = 1, math.min(2, #sortedGates) do
                        table.insert(chains, { sPt, ap, sortedGates[gi], goalPos })
                    end
                end
            end
            for gi = 1, math.min(2, #sortedGates) do
                table.insert(chains, { sPt, sortedGates[gi], goalPos })
            end

            local segCache = {}
            local function computeChainSeg(pA, pB, isFirstSeg)
                local segKey = string.format("%d,%d,%d>%d,%d,%d:%s",
                    math.floor(pA.X), math.floor(pA.Y), math.floor(pA.Z),
                    math.floor(pB.X), math.floor(pB.Y), math.floor(pB.Z),
                    isFirstSeg and "1" or "0"
                )
                local cached = segCache[segKey]
                if cached ~= nil then
                    return cached ~= false and cached or nil
                end
                local p = PathfindingService:CreatePath(subOpts)
                local ok = pcall(function() p:ComputeAsync(pA, pB) end)
                local wps = (ok and p.Status == Enum.PathStatus.Success) and p:GetWaypoints() or nil
                if not (wps and #wps >= 2) and (isFirstSeg or jumpOpts ~= subOpts) then
                    local pj = PathfindingService:CreatePath(jumpOpts)
                    local okj = pcall(function() pj:ComputeAsync(pA, pB) end)
                    if okj and pj.Status == Enum.PathStatus.Success then
                        wps = pj:GetWaypoints()
                    end
                end
                segCache[segKey] = (wps and #wps >= 2) and wps or false
                return wps
            end

            local bestCombined, bestScore, bestBad = nil, math.huge, math.huge
            for _, chain in ipairs(chains) do
                if (os.clock() - detStartT) > 0.75 then break end
                local combined = {}
                local chainOk = true
                for idx = 1, #chain - 1 do
                    if (os.clock() - detStartT) > 0.85 then
                        chainOk = false
                        break
                    end
                    local wps = computeChainSeg(chain[idx], chain[idx + 1], idx == 1)
                    if not (wps and #wps >= 2) then
                        chainOk = false
                        break
                    end
                    for k, w in ipairs(wps) do
                        if idx == 1 or k > 1 then table.insert(combined, w) end
                    end
                end
                if chainOk and #combined >= 2 then
                    local sc, badPts = scorePath(combined)
                    if badPts < bestBad or (badPts == bestBad and sc < bestScore) then
                        bestBad = badPts
                        bestScore = sc
                        bestCombined = combined
                    end
                    if bestBad == 0 and bestScore < 450 then
                        return bestCombined, bestScore
                    end
                end
            end
            return bestCombined, bestScore
        end

        local function computeWaypoints()
            local optsList = {
                {
                    AgentRadius = 2.2,
                    AgentHeight = 5.0,
                    AgentCanJump = false,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = math.huge, Mud = 10 },
                },
                {
                    AgentRadius = 1.6,
                    AgentHeight = 5.0,
                    AgentCanJump = false,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = math.huge, Mud = 10 },
                },
                {
                    AgentRadius = 1.2,
                    AgentHeight = 5.0,
                    AgentCanJump = false,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = math.huge, Mud = 10 },
                },
                {
                    AgentRadius = 1.2,
                    AgentHeight = 5.0,
                    AgentCanJump = true,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = math.huge, Mud = 10 },
                },
            }
            local inWaterNow = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
            if inWaterNow then
                table.insert(optsList, {
                    AgentRadius = 1.8,
                    AgentHeight = 5.0,
                    AgentCanJump = true,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = 50 },
                })
            end
            local modeTag = (isFishingWalk and "F" or (isGardenWalk and "G" or "N")) .. (inWaterNow and "W" or "D")
            local pCacheKey = string.format("%s:%d,%d,%d>%d,%d,%d",
                modeTag,
                math.floor(hrp.Position.X / 4), math.floor(hrp.Position.Y / 3), math.floor(hrp.Position.Z / 4),
                math.floor(targetPos.X / 4), math.floor(targetPos.Y / 3), math.floor(targetPos.Z / 4)
            )
            local cachedEntry = walkPathCache[pCacheKey]
            if cachedEntry and (os.clock() - cachedEntry.at) < 6.0 and #cachedEntry.wps >= 2 then
                local cloneWps = table.create(#cachedEntry.wps)
                for ci = 1, #cachedEntry.wps do cloneWps[ci] = cachedEntry.wps[ci] end
                waypoints = cloneWps
                segIdx = 1
                hasValidPath = true
                recomputeAt = os.clock()
                return true
            end
            local startCands = inWaterNow and { hrp.Position } or snapToDryOffset(hrp.Position, false)
            local goalCands = snapToDryOffset(targetPos, false)
            local function trimBehindPrefix(wps)
                if not (wps and #wps >= 3) then return wps end
                local cur2 = Vector2.new(hrp.Position.X, hrp.Position.Z)
                local idx = 1
                while idx < #wps - 1 do
                    local a2 = Vector2.new(wps[idx].Position.X, wps[idx].Position.Z)
                    local b2 = Vector2.new(wps[idx + 1].Position.X, wps[idx + 1].Position.Z)
                    local seg = b2 - a2
                    if seg.Magnitude > 0.2 and seg.Unit:Dot(cur2 - b2) >= 0 and (cur2 - b2).Magnitude <= 8.0 and math.abs((hrp.Position.Y - 3.0) - wps[idx + 1].Position.Y) <= 4.5 then
                        idx = idx + 1
                    else
                        break
                    end
                end
                if idx <= 1 then return wps end
                local trimmed = {}
                for k = idx, #wps do table.insert(trimmed, wps[k]) end
                return trimmed
            end

            local function saveCachedPath(wps)
                if not (wps and #wps >= 2) then return end
                if #walkPathCacheOrder >= 24 then
                    local oldK = table.remove(walkPathCacheOrder, 1)
                    if oldK then walkPathCache[oldK] = nil end
                end
                local copy = table.create(#wps)
                for ci = 1, #wps do copy[ci] = wps[ci] end
                walkPathCache[pCacheKey] = { at = os.clock(), wps = copy }
                table.insert(walkPathCacheOrder, pCacheKey)
            end

            local wpStartT = os.clock()
            local wpBudgetSec = 1.15
            local startTagNow = bridgeData and bridgeData.checkCell(hrp.Position) or "CLEAR"
            local goalOnBridge = bridgeData and (targetPos.Y >= (bridgeData.deckY + 0.5)) and (bridgeData.checkCell(targetPos) == "ON_DECK" or isFishingWalk)
            local startAlreadyUp = bridgeData and isPlayerUpOnBridge(hrp.Position)
            local needMandatoryDetour = bridgeData ~= nil and (
                (goalOnBridge and (not startAlreadyUp or startTagNow == "UNDER" or startTagNow == "MARGIN"))
                or (startAlreadyUp and targetPos.Y < (bridgeData.deckY - 1.5))
            )

            -- When not up on bridge yet and heading to bridge (or descending bridge -> beach), prioritize clean outer detour first
            local detAttempted = false
            if not inWaterNow and needMandatoryDetour then
                detAttempted = true
                local detPath, detScore = findBridgeDetourPath(hrp.Position, targetPos, optsList)
                if detPath and detScore < 900 then
                    waypoints = trimBehindPrefix(smoothWaypoints(detPath))
                    segIdx = 1
                    hasValidPath = true
                    saveCachedPath(waypoints)
                    recomputeAt = os.clock()
                    return true
                end
            end

            local bestOverall, bestOverallScore = nil, math.huge
            for oi, opts in ipairs(optsList) do
                if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                if oi >= 3 and bestOverall and bestOverallScore < 900 then break end
                local bestRaw, bestScore = nil, math.huge
                for si = 1, math.min(#startCands, 2) do
                    for gi = 1, math.min(#goalCands, 2) do
                        if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                        local path = PathfindingService:CreatePath(opts)
                        local ok = pcall(function() path:ComputeAsync(startCands[si], goalCands[gi]) end)
                        if ok and path.Status == Enum.PathStatus.Success then
                            local list = path:GetWaypoints()
                            if #list >= 2 then
                                local sc, badPts = scorePath(list)
                                if sc < bestScore then
                                    bestScore = sc
                                    bestRaw = list
                                end
                                if sc < 650 and badPts == 0 then break end
                            end
                        end
                    end
                    if bestRaw and bestScore < 650 then break end
                    if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                end
                if bestRaw and bestScore < bestOverallScore then
                    bestOverall = bestRaw
                    bestOverallScore = bestScore
                end
                if bestRaw and bestScore < 650 then
                    waypoints = trimBehindPrefix(smoothWaypoints(bestRaw))
                    segIdx = 1
                    hasValidPath = true
                    saveCachedPath(waypoints)
                    recomputeAt = os.clock()
                    return true
                end
            end
            if not inWaterNow and (not bestOverall or bestOverallScore >= 650) and (os.clock() - wpStartT) < wpBudgetSec then
                -- Fast expanded dry-offset retry (capped by wpBudgetSec so ComputeAsync never freezes walk loop)
                local expStart = snapToDryOffset(hrp.Position, true)
                local expGoal = snapToDryOffset(targetPos, true)
                if #expStart > #startCands or #expGoal > #goalCands then
                    for _, optUse in ipairs({ optsList[2], optsList[4] }) do
                        for si = 1, math.min(#expStart, 2) do
                            for gi = 1, math.min(#expGoal, 2) do
                                if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                                local path = PathfindingService:CreatePath(optUse)
                                local ok = pcall(function() path:ComputeAsync(expStart[si], expGoal[gi]) end)
                                if ok and path.Status == Enum.PathStatus.Success then
                                    local list = path:GetWaypoints()
                                    if #list >= 2 then
                                        local sc = scorePath(list)
                                        if sc < bestOverallScore then
                                            bestOverallScore = sc
                                            bestOverall = list
                                        end
                                        if sc < 650 then break end
                                    end
                                end
                            end
                            if bestOverall and bestOverallScore < 650 then break end
                            if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                        end
                        if bestOverall and bestOverallScore < 650 then break end
                        if (os.clock() - wpStartT) >= wpBudgetSec and bestOverall then break end
                    end
                end
            end
            if bridgeData and not detAttempted and (not bestOverall or bestOverallScore >= 650) and (os.clock() - wpStartT) < (wpBudgetSec + 0.35) then
                local detPath, detScore = findBridgeDetourPath(hrp.Position, targetPos, optsList)
                if detPath and detScore < bestOverallScore then
                    bestOverall = detPath
                    bestOverallScore = detScore
                end
            end
            if not inWaterNow and ((not bestOverall or bestOverallScore >= 700) or (isUnderOverhead(hrp.Position, 14.0) and bestOverallScore >= 500)) and (os.clock() - wpStartT) < (wpBudgetSec + 0.55) then
                local escPath = findBridgeEscapePath(hrp.Position, targetPos, optsList)
                if escPath and #escPath >= 2 then
                    local escSc = scorePath(escPath)
                    if escSc < bestOverallScore or not bestOverall then
                        bestOverall = escPath
                        bestOverallScore = escSc
                    end
                end
            end
            if bestOverall and bestOverallScore < 1150 then
                waypoints = trimBehindPrefix(smoothWaypoints(bestOverall))
                segIdx = 1
                hasValidPath = true
                saveCachedPath(waypoints)
                recomputeAt = os.clock()
                return true
            end
            waypoints = {
                { Position = hrp.Position, Action = Enum.PathWaypointAction.Walk },
                { Position = targetPos, Action = Enum.PathWaypointAction.Walk },
            }
            segIdx = 1
            hasValidPath = false
            recomputeAt = os.clock()
            return false
        end

        local function rotateXZ(v, deg)
            local rad = math.rad(deg)
            local c, s = math.cos(rad), math.sin(rad)
            return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
        end

        local function isGroundSafeForStep(curPos, dir, probeDist)
            local curHit = Workspace:Raycast(curPos + Vector3.new(0, 2.5, 0), Vector3.new(0, -14.0, 0), groundParams)
            local curOnWater = (not curHit) or (curHit.Material == Enum.Material.Water)
            local distGoalXZ = Vector2.new(curPos.X - targetPos.X, curPos.Z - targetPos.Z).Magnitude
            local nearShoreGoal = allowShore and (distGoalXZ <= 14.0)
            local checkBridgeUnder = isFishingWalk and (not isUnderOverhead(curPos, 16.0))
            -- Never probe past targetPos (prevents bridge-edge fishing spots from triggering false water-drop avoids)
            local maxProbe = math.min(probeDist, math.max(0.5, distGoalXZ - 0.35))
            if not curOnWater and maxProbe >= 0.8 then
                local steps = (maxProbe >= 3.2) and { 1.8, math.min(maxProbe, 4.4) } or { maxProbe }
                for _, stepDist in ipairs(steps) do
                    local gHit = Workspace:Raycast(curPos + dir * stepDist + Vector3.new(0, 2.5, 0), Vector3.new(0, -22.0, 0), groundParams)
                    if not gHit or gHit.Position.Y < (curPos.Y - 18.0) then
                        return false
                    end
                    if (not nearShoreGoal) and gHit.Material == Enum.Material.Water then
                        return false
                    end
                    if bridgeData then
                        local stepChk = gHit.Position + Vector3.new(0, 3.0, 0)
                        local stepTag = bridgeData.checkCell(stepChk)
                        if (not isPlayerUpOnBridge(curPos)) and (stepTag == "UNDER" or (stepTag == "MARGIN" and (isFishingWalk or distGoalXZ > 14.0))) and bridgeData.checkCell(curPos) == "CLEAR" then
                            return false
                        end
                    elseif checkBridgeUnder and gHit.Position.Y < (targetPos.Y - 3.5) and isNearBridgeUnder(gHit.Position + Vector3.new(0, 3.0, 0)) then
                        return false
                    end
                end
            end
            return true
        end

        local function isHeadingClear(curPos, dir, probeDist, checkDrop)
            local waistHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.35, curPos.Z), 0.90, dir * probeDist, obsParams)
            if waistHit and waistHit.Normal.Y < 0.45 then
                return false
            end
            -- Allow walkable stair steps / dock plank seams if upper shin/waist is completely clear
            local lowHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y - 0.85, curPos.Z), 0.55, dir * math.min(probeDist, 3.8), obsParams)
            if lowHit and lowHit.Normal.Y < 0.45 and lowHit.Position.Y > (curPos.Y - 1.55) then
                local upClear = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.15, curPos.Z), 0.65, dir * math.min(probeDist, 3.8), obsParams)
                if upClear and upClear.Normal.Y < 0.45 then
                    return false
                end
            end
            if checkDrop and not isGroundSafeForStep(curPos, dir, probeDist) then
                return false
            end
            return true
        end

        local steerSign, lastSteerAt, cachedMoveDir = 0, 0, nil
        local function computeSteeredDir(curPos, desiredDir, distToStep, trustPathGround)
            if cachedMoveDir and (os.clock() - lastSteerAt) < 0.04 then return cachedMoveDir end
            lastSteerAt = os.clock()
            local probeDist = math.clamp(distToStep - 0.4, 1.8, 5.2)
            local checkDrop = (not trustPathGround) and (distToStep > 3.2)
            local waistHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.35, curPos.Z), 0.90, desiredDir * probeDist, obsParams)
            if waistHit and waistHit.Normal.Y >= 0.45 then waistHit = nil end
            if not waistHit and isHeadingClear(curPos, desiredDir, probeDist, checkDrop) then
                steerSign = 0
                cachedMoveDir = desiredDir
                return desiredDir
            end

            local prefSign = steerSign
            if prefSign == 0 and waistHit then
                local nXZ = Vector3.new(waistHit.Normal.X, 0, waistHit.Normal.Z)
                prefSign = (nXZ.Magnitude > 0.05 and desiredDir:Cross(nXZ.Unit).Y >= 0) and 1 or -1
            elseif prefSign == 0 then
                prefSign = 1
            end

            -- Interleave small angles on BOTH sides before larger turns so we never spin 130° when -22° is open
            local orderedAngles = {}
            for _, a in ipairs({ 22, 44, 68, 92, 116 }) do
                table.insert(orderedAngles, a * prefSign)
                table.insert(orderedAngles, -a * prefSign)
            end
            for _, candProbe in ipairs({ math.min(probeDist, 4.6), 2.8 }) do
                for _, ang in ipairs(orderedAngles) do
                    local candDir = rotateXZ(desiredDir, ang)
                    if candDir.Magnitude > 0.01 then
                        candDir = candDir.Unit
                        if isHeadingClear(curPos, candDir, candProbe, checkDrop) then
                            steerSign = (ang >= 0) and 1 or -1
                            cachedMoveDir = candDir
                            return candDir
                        end
                    end
                end
            end

            if waistHit then
                local nXZ = Vector3.new(waistHit.Normal.X, 0, waistHit.Normal.Z)
                if nXZ.Magnitude > 0.05 then
                    local nUnit = nXZ.Unit
                    local slide = desiredDir - nUnit * desiredDir:Dot(nUnit)
                    if slide.Magnitude < 0.15 then
                        slide = Vector3.new(-nUnit.Z, 0, nUnit.X) * prefSign
                    end
                    if slide.Magnitude > 0.05 then
                        cachedMoveDir = slide.Unit
                        return cachedMoveDir
                    end
                end
            end
            cachedMoveDir = desiredDir
            return desiredDir
        end

        local controls = nil
        pcall(function()
            local pm = LocalPlayer:FindFirstChild("PlayerScripts") and LocalPlayer.PlayerScripts:FindFirstChild("PlayerModule")
            if pm then
                controls = require(pm):GetControls()
                controls:Disable()
            end
        end)

        local arrived = false
        local activeMoveDir = Vector3.zero
        local smoothDir = Vector3.zero
        local lastStepClock = os.clock()
        local bindName = "DuckX_WalkAnim"
        pcall(function() RunService:UnbindFromRenderStep(bindName) end)

        -- ====================================================================
        -- Human-Like Dynamic Walking Style + Anti-Repeat Jump & Slide System
        -- ====================================================================
        local initDistXZ = (Vector2.new(targetPos.X - hrp.Position.X, targetPos.Z - hrp.Position.Z)).Magnitude
        local walkStyles = { "curve", "zigzag", "direct", "drift" }
        local function pickRandomWalkStyle(prevStyle)
            local pool = {}
            for _, st in ipairs(walkStyles) do
                if st ~= prevStyle then table.insert(pool, st) end
            end
            return pool[math.random(1, #pool)]
        end

        local walkStyle = (initDistXZ > 9) and pickRandomWalkStyle(walkHistory.lastStyle) or "direct"
        walkHistory.lastStyle = walkStyle
        local curveSign = -walkHistory.lastCurveSign
        if math.random() < 0.25 then curveSign = -curveSign end
        walkHistory.lastCurveSign = curveSign

        local curveAmp = math.clamp(initDistXZ * (0.09 + math.random() * 0.11), 1.4, 5.4)
        local zigFreq1 = 0.65 + math.random() * 0.55
        local zigFreq2 = 1.25 + math.random() * 0.70
        local zigAmp = 1.2 + math.random() * 1.9
        local zigPhase1 = math.random() * math.pi * 2
        local zigPhase2 = math.random() * math.pi * 2
        local walkStartClock = os.clock()
        local nextStyleSwitchAt = walkStartClock + (1.8 + math.random() * 2.2)
        local smoothLatOffset = 0

        local combatRemote = ReplicatedStorage:FindFirstChild("CombatRemote")
        local slideActiveUntil = 0
        local lastSlideAttemptAt = -100
        local slideCooldownTarget = 7.15 + math.random() * 1.15
        local firstSlideDelayUntil = walkStartClock + (math.random() * 0.28)
        local nextCasualHopAt = walkStartClock + (2.6 + math.random() * 4.8)
        local slideConn = nil
        if combatRemote and combatRemote:IsA("RemoteEvent") then
            slideConn = combatRemote.OnClientEvent:Connect(function(cmd, data)
                if cmd == "slideStart" then
                    local nowT = os.clock()
                    walkHistory.lastSlideStartAt = nowT
                    local dur = (type(data) == "table" and tonumber(data.duration)) or 0.92
                    slideActiveUntil = nowT + dur + 0.05
                    -- Randomize next slide reaction jitter so timing never repeats like a bot
                    slideCooldownTarget = 7.15 + (math.random() * 1.25)
                end
            end)
        end

        local function canSafelySlideInDir(curPos, slideDir)
            if not (slideDir and slideDir.Magnitude > 0.1) then return false end
            slideDir = Vector3.new(slideDir.X, 0, slideDir.Z).Unit
            local checkRange = isFishingWalk and 21.0 or 19.0
            local sideMargin = isFishingWalk and 2.2 or 1.6

            -- 1. Obstacle Spherecast along slide trajectory
            local wHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.45, curPos.Z), 0.95, slideDir * 18.0, obsParams)
            if wHit and wHit.Normal.Y < 0.55 then return false end
            local sHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y - 0.85, curPos.Z), 0.65, slideDir * 18.0, obsParams)
            if sHit and sHit.Normal.Y < 0.55 then return false end

            -- 2. Base ground elevation at current position
            local baseHit = Workspace:Raycast(curPos + Vector3.new(0, 3.0, 0), Vector3.new(0, -14.0, 0), groundParams)
            if not baseHit or baseHit.Material == Enum.Material.Water or baseHit.Normal.Y < 0.55 then
                return false
            end
            local baseY = baseHit.Position.Y

            -- 3. Centerline ground continuity check (prevents sliding into water / off bridge / into void)
            local stepD = 2.0
            local d = stepD
            while d <= checkRange do
                local probe = curPos + slideDir * d
                local gHit = Workspace:Raycast(probe + Vector3.new(0, 3.5, 0), Vector3.new(0, -16.0, 0), groundParams)
                if not gHit or gHit.Material == Enum.Material.Water or gHit.Normal.Y < 0.55 then
                    return false
                end
                if math.abs(gHit.Position.Y - baseY) > 3.8 then
                    return false
                end
                d = d + stepD
            end

            -- 4. Lateral bridge-edge margin check (prevents skimming off narrow bridges/docks)
            local sideVec = Vector3.new(-slideDir.Z, 0, slideDir.X) * sideMargin
            local marginDists = isFishingWalk and { 6.0, 11.0, 16.0, 19.0, 21.0 } or { 7.0, 13.0, 18.5 }
            for _, md in ipairs(marginDists) do
                local centerPt = curPos + slideDir * md
                for _, sideSign in ipairs({ -1, 1 }) do
                    local sProbe = centerPt + sideVec * sideSign
                    local sgHit = Workspace:Raycast(sProbe + Vector3.new(0, 3.5, 0), Vector3.new(0, -16.0, 0), groundParams)
                    if not sgHit or sgHit.Material == Enum.Material.Water or sgHit.Normal.Y < 0.55 then
                        return false
                    end
                    if math.abs(sgHit.Position.Y - baseY) > 3.8 then
                        return false
                    end
                end
            end

            return true
        end

        local function pickNextCombo()
            local combos = { "jump_slide", "slide_only", "jump_slide_late", "slide_then_hop" }
            local pool = {}
            for _, c in ipairs(combos) do
                if c ~= walkHistory.lastCombo then table.insert(pool, c) end
            end
            local chosen = pool[math.random(1, #pool)]
            walkHistory.lastCombo = chosen
            return chosen
        end

        local function tryJumpAndSlide(curPos, desiredDir, totalDist)
            local nowT = os.clock()
            if hum.SeatPart ~= nil then return end
            if ch:GetAttribute("SaimaiRagdoll") == true or ch:GetAttribute("SaimaiInWater") == true then return end
            if hum:GetState() == Enum.HumanoidStateType.Swimming then return end
            if isUnderOverhead(curPos) then return end
            if K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(curPos, 2.5) then return end

            local minSlideDist = isFishingWalk and 22.0 or 14.5
            local stam = tonumber(LocalPlayer:GetAttribute("Stamina")) or 100
            local slideReady = (combatRemote and combatRemote:IsA("RemoteEvent"))
                and nowT >= firstSlideDelayUntil
                and nowT >= slideActiveUntil
                and (nowT - walkHistory.lastSlideStartAt) >= slideCooldownTarget
                and (nowT - lastSlideAttemptAt) >= 0.50
                and totalDist >= minSlideDist
                and stam >= 26

            if slideReady then
                local goalDir = Vector3.new(targetPos.X - curPos.X, 0, targetPos.Z - curPos.Z)
                local baseDir = Vector3.new(desiredDir.X, 0, desiredDir.Z)
                if goalDir.Magnitude > 0.1 and baseDir.Magnitude > 0.1 then
                    goalDir = goalDir.Unit
                    baseDir = baseDir.Unit
                    if baseDir:Dot(goalDir) >= 0.72 then
                        -- Slight natural yaw variation (±4 deg) when safe
                        local jitterDeg = (math.random() * 8.0) - 4.0
                        local jitterDir = rotateXZ(baseDir, jitterDeg)
                        local slideDir = (jitterDir.Magnitude > 0.05 and canSafelySlideInDir(curPos, jitterDir.Unit)) and jitterDir.Unit or baseDir
                        if canSafelySlideInDir(curPos, slideDir) then
                            lastSlideAttemptAt = nowT
                            local combo = pickNextCombo()
                            if combo == "jump_slide" or combo == "jump_slide_late" then
                                local delaySec = (combo == "jump_slide") and (0.04 + math.random() * 0.07) or (0.10 + math.random() * 0.09)
                                pcall(function() hum.Jump = true end)
                                task.delay(delaySec, function()
                                    if isWalkEnabled() and K.running and not K.panicTriggered and K.IsAlive() and not arrived and combatRemote and combatRemote.Parent then
                                        pcall(function() combatRemote:FireServer("slide", { dir = slideDir }) end)
                                    end
                                end)
                            else
                                pcall(function() combatRemote:FireServer("slide", { dir = slideDir }) end)
                                if combo == "slide_then_hop" then
                                    task.delay(0.95 + math.random() * 0.25, function()
                                        if isWalkEnabled() and K.running and not K.panicTriggered and K.IsAlive() and not arrived and hum and hum.Parent and isHeadingClear(hrp.Position, slideDir, 6.0, true) then
                                            pcall(function() hum.Jump = true end)
                                        end
                                    end)
                                end
                            end
                            return
                        end
                    end
                end
            end

            -- Casual human hop while running between slides (not near bridge edges or close to goal)
            if (not isFishingWalk) and totalDist > 11.0 and nowT >= nextCasualHopAt and (nowT - walkHistory.lastHopAt) >= 3.8 and nowT >= slideActiveUntil and stam >= 20 then
                nextCasualHopAt = nowT + (3.8 + math.random() * 5.2)
                if isHeadingClear(curPos, desiredDir, 6.5, true) then
                    walkHistory.lastHopAt = nowT
                    pcall(function() hum.Jump = true end)
                end
            end
        end

        -- Drive movement via focused RenderStepped or minimized Heartbeat fallback without duplicate same-frame calls
        local lastMoveDriveAt = 0
        local function driveMoveStep()
            local nowD = os.clock()
            if (nowD - lastMoveDriveAt) < 0.014 then return end
            lastMoveDriveAt = nowD
            if not arrived and isWalkEnabled() and K.running and not K.panicTriggered and K.IsAlive() and hum and hum.Parent and activeMoveDir.Magnitude > 0.05 then
                pcall(function() hum:Move(activeMoveDir, false) end)
            end
        end
        RunService:BindToRenderStep(bindName, Enum.RenderPriority.Input.Value + 5, driveMoveStep)
        local hbMoveConn = RunService.Heartbeat:Connect(driveMoveStep)

        local function blendMoveDir(targetDir, dt, snapClose)
            if targetDir.Magnitude < 0.05 then
                smoothDir = Vector3.zero
                return Vector3.zero
            end
            targetDir = Vector3.new(targetDir.X, 0, targetDir.Z).Unit
            if smoothDir.Magnitude < 0.05 then
                smoothDir = targetDir
                return smoothDir
            end
            local dot = math.clamp(smoothDir:Dot(targetDir), -1, 1)
            local ang = math.deg(math.acos(dot))
            if snapClose and ang > 28 then
                smoothDir = targetDir
                return smoothDir
            end
            local rate = (isDirectWalk or ang > 35) and 32.0 or 16.0
            local alpha = 1 - math.exp(-rate * math.clamp(dt, 0.005, 0.1))
            local blended = smoothDir:Lerp(targetDir, alpha)
            if blended.Magnitude > 0.01 then
                smoothDir = blended.Unit
            else
                smoothDir = targetDir
            end
            return smoothDir
        end

        local lastWpJumpAt = 0
        local function getPurePursuitTarget(curPos, totalDist)
            if #waypoints < 2 then return targetPos end
            local p2 = Vector2.new(curPos.X, curPos.Z)
            local curFootY = curPos.Y - 3.0

            -- Re-sync segIdx forward if shortcutting/stairs placed us ahead of earlier waypoints
            for k = #waypoints - 1, segIdx + 1, -1 do
                local wk = waypoints[k].Position
                local wk2 = Vector2.new(wk.X, wk.Z)
                if (wk2 - p2).Magnitude <= 4.0 and math.abs(curFootY - wk.Y) <= 4.5 then
                    segIdx = k
                    break
                end
            end

            while segIdx < #waypoints - 1 do
                local nextPt = waypoints[segIdx + 1].Position
                local next2 = Vector2.new(nextPt.X, nextPt.Z)
                local prevPt = waypoints[segIdx].Position
                local segVec = next2 - Vector2.new(prevPt.X, prevPt.Z)
                local distNext2 = (next2 - p2).Magnitude
                local pastEnd = (segVec.Magnitude > 0.2) and (segVec.Unit:Dot(p2 - next2) >= 0.3) and (distNext2 <= 6.5)
                if (distNext2 <= 3.0 or pastEnd) and math.abs(curFootY - nextPt.Y) <= 4.5 then
                    segIdx = segIdx + 1
                else
                    break
                end
            end

            -- Jump if upcoming PathfindingService waypoint explicitly requires jumping (curb/step fallback)
            local nextWpNode = waypoints[segIdx + 1]
            if nextWpNode and nextWpNode.Action == Enum.PathWaypointAction.Jump and (os.clock() - lastWpJumpAt) > 0.8 then
                local dJump = Vector2.new(nextWpNode.Position.X - curPos.X, nextWpNode.Position.Z - curPos.Z).Magnitude
                if dJump <= 5.5 then
                    lastWpJumpAt = os.clock()
                    pcall(function() hum.Jump = true end)
                end
            end

            -- Smooth cornering: only cut corners on flat segments; never shortcut up/down stairs/ramps
            local lookahead = isDirectWalk and math.clamp(totalDist * 0.25, 3.8, 7.5) or math.clamp(totalDist * 0.32, 4.5, 10.5)
            local bestAhead, bestAheadIdx = waypoints[segIdx + 1].Position, nil
            for k = math.min(#waypoints, segIdx + 4), segIdx + 2, -1 do
                local cand = waypoints[k].Position
                local samePlane = (not isDirectWalk) or (math.abs(curFootY - cand.Y) <= 1.2)
                local dCand = (Vector2.new(cand.X - curPos.X, cand.Z - curPos.Z)).Magnitude
                if samePlane and dCand <= lookahead + 3.0 and isSegmentSafeAndClear(Vector3.new(curPos.X, curFootY, curPos.Z), cand) then
                    bestAhead = cand
                    bestAheadIdx = k
                    break
                end
            end
            if bestAheadIdx then
                segIdx = math.min(bestAheadIdx - 1, #waypoints - 1)
                return bestAhead
            end

            local a = waypoints[segIdx].Position
            local b = waypoints[segIdx + 1].Position
            local a2 = Vector2.new(a.X, a.Z)
            local b2 = Vector2.new(b.X, b.Z)
            local ab = b2 - a2
            local abLen = ab.Magnitude
            local proj2, remOnSeg = b2, 0
            if abLen > 0.1 then
                local t = math.clamp((p2 - a2):Dot(ab) / (abLen * abLen), 0, 1)
                proj2 = a2 + ab * t
                remOnSeg = abLen * (1 - t)
            end

            if remOnSeg > 3.2 and abLen > 0.1 then
                local straightPt = proj2 + ab.Unit * math.min(remOnSeg, lookahead)
                return Vector3.new(straightPt.X, b.Y, straightPt.Y)
            elseif segIdx + 1 < #waypoints then
                local cornerCut = isFishingWalk and 2.8 or 4.2
                local left = math.max(0.8, cornerCut - remOnSeg)
                local p1 = waypoints[segIdx + 1].Position
                local pN = waypoints[segIdx + 2].Position
                local seg2 = Vector2.new(pN.X - p1.X, pN.Z - p1.Z)
                if seg2.Magnitude > 0.1 then
                    local cutPt = Vector2.new(p1.X, p1.Z) + seg2.Unit * math.min(left, seg2.Magnitude)
                    return Vector3.new(cutPt.X, pN.Y, cutPt.Y)
                end
                return pN
            end
            return waypoints[#waypoints].Position
        end

        local function applyHumanLateralStyle(curPos, desiredDir, totalDist)
            -- Fishing/garden walks and short/slope walks go straight and accurate without lateral sway
            if isDirectWalk or not hasValidPath or totalDist <= 6.0 or math.abs(curPos.Y - targetPos.Y) > 3.5 then
                smoothLatOffset = 0
                return desiredDir
            end
            local nowT = os.clock()
            if totalDist > 12.0 and nowT >= nextStyleSwitchAt then
                nextStyleSwitchAt = nowT + (1.8 + math.random() * 2.4)
                walkStyle = pickRandomWalkStyle(walkStyle)
                walkHistory.lastStyle = walkStyle
                if math.random() < 0.55 then curveSign = -curveSign end
                zigAmp = 1.1 + math.random() * 2.0
                curveAmp = math.clamp(totalDist * (0.08 + math.random() * 0.12), 1.4, 5.2)
            end
            local elapsed = nowT - walkStartClock
            local progress = math.clamp(1.0 - (totalDist / math.max(initDistXZ, 1.0)), 0, 1)
            local taper = math.clamp((totalDist - 4.5) / 6.5, 0, 1)
            local targetLat = 0
            if walkStyle == "curve" then
                targetLat = 4.0 * progress * (1.0 - progress) * curveSign * curveAmp * taper
            elseif walkStyle == "zigzag" then
                local wave = math.sin(elapsed * zigFreq1 + zigPhase1) * 0.68 + math.sin(elapsed * zigFreq2 + zigPhase2) * 0.32
                targetLat = wave * zigAmp * taper
            elseif walkStyle == "drift" then
                targetLat = (curveSign * curveAmp * 0.65 + math.sin(elapsed * 0.9 + zigPhase1) * 0.9) * taper
            else
                targetLat = math.sin(elapsed * 0.85 + zigPhase1) * 0.55 * taper
            end
            smoothLatOffset = smoothLatOffset + (targetLat - smoothLatOffset) * 0.14
            if math.abs(smoothLatOffset) < 0.15 then
                return desiredDir
            end
            local perp = Vector3.new(-desiredDir.Z, 0, desiredDir.X)
            local lookD = math.clamp(totalDist, 5.5, 11.0)
            local cand = (desiredDir * lookD + perp * smoothLatOffset)
            if cand.Magnitude < 0.05 then return desiredDir end
            local candDir = cand.Unit
            local safeCheckDist = math.min(totalDist, 4.8)
            if isHeadingClear(curPos, candDir, safeCheckDist, true) then
                return candDir
            end
            return desiredDir
        end

        local shoreTarget, lastShoreScanAt, wasSwimming = nil, 0, false
        local function findNearestDryShore(curPos)
            local radii = { 6, 12, 20, 30, 45, 65, 90 }
            local bestShore, bestScore = nil, math.huge
            for _, r in ipairs(radii) do
                if bestShore and r > bestScore + 10 then break end
                for a = 0, 23 do
                    local th = (a / 24) * math.pi * 2
                    local probe = Vector3.new(curPos.X + math.cos(th) * r, curPos.Y + 8.5, curPos.Z + math.sin(th) * r)
                    local h = Workspace:Raycast(probe, Vector3.new(0, -22, 0), groundParams)
                    if h and h.Material ~= Enum.Material.Water and h.Position.Y >= 623.0 and h.Position.Y <= (curPos.Y + 6.5) and h.Normal.Y >= 0.65 then
                        local dShore = (Vector2.new(h.Position.X - curPos.X, h.Position.Z - curPos.Z)).Magnitude
                        local dGoal = (Vector2.new(h.Position.X - targetPos.X, h.Position.Z - targetPos.Z)).Magnitude
                        local bridgePen = 0
                        if bridgeData then
                            local sTag = bridgeData.checkCell(h.Position + Vector3.new(0, 3.0, 0))
                            if sTag == "UNDER" then bridgePen = 380
                            elseif sTag == "MARGIN" then bridgePen = 180 end
                        end
                        local score = dShore + dGoal * 0.15 + bridgePen
                        if score < bestScore then
                            bestScore = score
                            bestShore = h.Position
                        end
                    end
                end
            end
            return bestShore
        end

        local escapeUntil, escapeDir = 0, nil
        local function findOpenEscapeDir(curPos)
            local bestDir, bestScore = nil, -math.huge
            local escapeTarget = nil
            if bridgeData then
                local pool = (curPos.Z <= bridgeData.fzCenter.Z) and bridgeData.apronsSouth or bridgeData.apronsNorth
                escapeTarget = pool[1] or bridgeData.gates[1]
            end
            local toEsc = escapeTarget and Vector3.new(escapeTarget.X - curPos.X, 0, escapeTarget.Z - curPos.Z) or nil
            local toEscUnit = (toEsc and toEsc.Magnitude > 0.5) and toEsc.Unit or nil
            for a = 0, 11 do
                local th = (a / 12) * math.pi * 2
                local dir = Vector3.new(math.cos(th), 0, math.sin(th))
                if isHeadingClear(curPos, dir, 5.5, true) then
                    local probePos = curPos + dir * 10
                    local gHit = Workspace:Raycast(probePos + Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), groundParams)
                    if gHit and gHit.Material ~= Enum.Material.Water and gHit.Normal.Y >= 0.55 then
                        local gCheck = gHit.Position + Vector3.new(0, 3.0, 0)
                        local sc = 0
                        if bridgeData then
                            local pTag = bridgeData.checkCell(gCheck)
                            if pTag == "CLEAR" or pTag == "ON_DECK" then sc = 120
                            elseif pTag == "MARGIN" then sc = 30 end
                        else
                            sc = isUnderOverhead(gHit.Position) and 0 or 50
                        end
                        if toEscUnit then
                            sc = sc + dir:Dot(toEscUnit) * 45
                        end
                        local farHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.35, curPos.Z), 0.85, dir * 14, obsParams)
                        sc = sc + (farHit and farHit.Distance or 14)
                        if sc > bestScore then
                            bestScore = sc
                            bestDir = dir
                        end
                    end
                end
            end
            return bestDir
        end

        local lastHeadingCheckAt, lastHeadingBlocked = 0, false
        local function stepWalkTo()
            local nowClock = os.clock()
            local dt = nowClock - lastStepClock
            lastStepClock = nowClock
            if not (isWalkEnabled() and K.running and not K.panicTriggered and K.IsAlive() and hrp and hrp.Parent and hum and hum.Parent) then
                activeMoveDir = Vector3.zero
                smoothDir = Vector3.zero
                return
            end
            local curPos = hrp.Position
            local totalDiff = Vector3.new(targetPos.X - curPos.X, 0, targetPos.Z - curPos.Z)
            local totalDist = totalDiff.Magnitude
            if totalDist <= radius and math.abs(curPos.Y - targetPos.Y) <= 4.5 then
                arrived = true
                activeMoveDir = Vector3.zero
                smoothDir = Vector3.zero
                return
            end

            local isSwimmingNow = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
            if isSwimmingNow then
                wasSwimming = true
                if not shoreTarget or (nowClock - lastShoreScanAt) > 1.5 then
                    lastShoreScanAt = nowClock
                    shoreTarget = findNearestDryShore(curPos)
                end
                local swimGoal = shoreTarget or targetPos
                local sDiff = Vector3.new(swimGoal.X - curPos.X, 0, swimGoal.Z - curPos.Z)
                if sDiff.Magnitude > 0.2 then
                    local sDir = sDiff.Unit
                    local wallHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.8, curPos.Z), 1.0, sDir * 4.0, obsParams)
                    if wallHit and wallHit.Normal.Y < 0.45 then
                        local nXZ = Vector3.new(wallHit.Normal.X, 0, wallHit.Normal.Z)
                        if nXZ.Magnitude > 0.05 then
                            local tangent = Vector3.new(-nXZ.Unit.Z, 0, nXZ.Unit.X)
                            if tangent:Dot(sDir) < 0 then tangent = -tangent end
                            sDir = tangent.Unit
                        end
                    end
                    activeMoveDir = blendMoveDir(sDir, dt)
                end
                return
            elseif wasSwimming then
                wasSwimming = false
                shoreTarget = nil
                activeMoveDir = Vector3.zero
                smoothDir = Vector3.zero
                computeWaypoints()
            end

            if os.clock() < escapeUntil and escapeDir then
                activeMoveDir = blendMoveDir(escapeDir, dt, true)
                return
            end

            local lastWp = waypoints[#waypoints] and waypoints[#waypoints].Position or targetPos
            local distToLastWp = Vector2.new(lastWp.X - curPos.X, lastWp.Z - curPos.Z).Magnitude
            local sameLayerGoal = math.abs(curPos.Y - targetPos.Y) <= 4.5
            local curFootPos = Vector3.new(curPos.X, curPos.Y - 3.0, curPos.Z)
            local pursuitPt = (sameLayerGoal and ((segIdx >= #waypoints - 1 and distToLastWp <= 4.0) or (totalDist <= 5.5 and isSegmentSafeAndClear(curFootPos, Vector3.new(targetPos.X, targetPos.Y - 3.0, targetPos.Z)))))
                and targetPos
                or getPurePursuitTarget(curPos, totalDist)

            local lookDiff = Vector3.new(pursuitPt.X - curPos.X, 0, pursuitPt.Z - curPos.Z)
            local snapClose = isFishingWalk or (totalDist <= 7.5)
            if lookDiff.Magnitude > 0.05 then
                local desiredDir = lookDiff.Unit
                local mv = applyHumanLateralStyle(curPos, desiredDir, totalDist)
                if not hasValidPath and (isUnderOverhead(curPos, 12.0) or (not sameLayerGoal and totalDist < 20)) then
                    local esc = findOpenEscapeDir(curPos)
                    if esc then
                        mv = esc
                        if (nowClock - recomputeAt) > 1.2 then
                            recomputeAt = nowClock
                            activeMoveDir = Vector3.zero
                            refreshLosFilter()
                            computeWaypoints()
                        end
                        activeMoveDir = blendMoveDir(mv, dt, true)
                        return
                    end
                end
                local checkDist = math.min(lookDiff.Magnitude, 3.2)
                if lastHeadingBlocked or (nowClock - lastHeadingCheckAt) >= 0.055 then
                    lastHeadingCheckAt = nowClock
                    lastHeadingBlocked = not isHeadingClear(curPos, mv, checkDist, not hasValidPath)
                end
                if lastHeadingBlocked then
                    mv = computeSteeredDir(curPos, desiredDir, math.min(lookDiff.Magnitude, totalDist), hasValidPath)
                    if (not hasValidPath) and (nowClock - recomputeAt) > 1.2 then
                        recomputeAt = nowClock
                        activeMoveDir = Vector3.zero
                        refreshLosFilter()
                        computeWaypoints()
                    end
                end
                activeMoveDir = blendMoveDir(mv, dt, snapClose)
                if not isDirectWalk then
                    tryJumpAndSlide(curPos, mv, totalDist)
                end
            else
                activeMoveDir = blendMoveDir(totalDiff.Unit, dt, snapClose)
            end
        end

        local focusConn = UserInputService.WindowFocusReleased:Connect(function()
            task.defer(function()
                if isWalkEnabled() and K.running and not K.panicTriggered and not arrived and shifting then
                    setSprint(true, true)
                end
            end)
        end)

        if hum.SeatPart ~= nil and K.CleanExitAndResetControls then
            K.CleanExitAndResetControls(hum.SeatPart:FindFirstAncestorOfClass("Model"), hum)
        end
        if K.UnstickFromUnderVehicle then
            K.UnstickFromUnderVehicle(nil, { requireEnabled = not ignoreEnabled })
        end
        refreshLosFilter()
        computeWaypoints()
        setSprint(true, true)
        local maxWalkSec = (type(opts) == "table" and tonumber(opts.maxTime)) or 30
        local deadline = os.clock() + maxWalkSec
        local lastPos = hrp.Position
        local stuckSince = nil
        local stuckCount = 0
        local lastSteerFlipAt = 0
        local progressAnchorPos = hrp.Position
        local progressAnchorAt = os.clock()

        while not arrived and isWalkEnabled() and K.running and not K.panicTriggered and K.IsAlive() and os.clock() < deadline do
            K.TouchProgress()
            local distXZ = (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude
            K.state.travelInfo = string.format("เดิน+วิ่งไปยังจุดหมาย (%.0f studs)", distXZ)
            if distXZ <= radius and math.abs(hrp.Position.Y - targetPos.Y) <= 4.5 then
                arrived = true
                break
            end
            if not hasValidPath and (os.clock() - recomputeAt) > 2.2 then
                recomputeAt = os.clock()
                activeMoveDir = Vector3.zero
                refreshLosFilter()
                computeWaypoints()
            end
            stepWalkTo()
            if arrived then break end
            setSprint(true)

            local nowStuckCheck = os.clock()
            if (hum.WalkSpeed or 16) < 4 then
                stuckSince = nowStuckCheck
                stuckCount = 0
                progressAnchorPos = hrp.Position
                progressAnchorAt = nowStuckCheck
                lastPos = hrp.Position
            else
                local oscillatingInPlace = (nowStuckCheck - progressAnchorAt) >= 1.50 and (hrp.Position - progressAnchorPos).Magnitude < 2.2
                if (nowStuckCheck - progressAnchorAt) >= 1.50 then
                    progressAnchorPos = hrp.Position
                    progressAnchorAt = nowStuckCheck
                end

                if oscillatingInPlace or (hrp.Position - lastPos).Magnitude < 0.35 then
                    if oscillatingInPlace or not stuckSince then
                        stuckSince = oscillatingInPlace and (nowStuckCheck - 0.75) or nowStuckCheck
                    end
                    if (nowStuckCheck - stuckSince) > 0.70 then
                        stuckCount = stuckCount + 1
                        lastSteerAt = 0
                        cachedMoveDir = nil
                        if (nowStuckCheck - recomputeAt) > 0.85 then
                            recomputeAt = nowStuckCheck
                            activeMoveDir = Vector3.zero
                            refreshLosFilter()
                            computeWaypoints()
                        end
                        if stuckCount >= 2 then
                            if hum.SeatPart ~= nil and K.CleanExitAndResetControls then
                                K.CleanExitAndResetControls(hum.SeatPart:FindFirstAncestorOfClass("Model"), hum)
                                refreshLosFilter()
                                computeWaypoints()
                                stuckCount = 0
                                stuckSince = nowStuckCheck
                                lastPos = hrp.Position
                            elseif K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(hrp.Position, 0.5) and K.UnstickFromUnderVehicle then
                                if K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) then
                                    refreshLosFilter()
                                    computeWaypoints()
                                    stuckCount = 0
                                    stuckSince = nowStuckCheck
                                    lastPos = hrp.Position
                                end
                            else
                                if (nowStuckCheck - lastSteerFlipAt) > 1.6 then
                                    steerSign = (steerSign ~= 0) and -steerSign or 1
                                    lastSteerFlipAt = nowStuckCheck
                                end
                                if not hasValidPath then
                                    local esc = findOpenEscapeDir(hrp.Position)
                                    if esc then
                                        escapeDir = esc
                                        escapeUntil = nowStuckCheck + 0.40
                                    end
                                else
                                    pcall(function() hum.Jump = true end)
                                end
                            end
                        end
                        stuckSince = nowStuckCheck
                    end
                else
                    stuckSince = nil
                    stuckCount = 0
                    lastPos = hrp.Position
                end
            end
            RunService.Heartbeat:Wait()
        end

        pcall(function() RunService:UnbindFromRenderStep(bindName) end)
        pcall(function() hbMoveConn:Disconnect() end)
        pcall(function() focusConn:Disconnect() end)
        if slideConn then pcall(function() slideConn:Disconnect() end) end
        activeMoveDir = Vector3.zero
        setSprint(false, true)
        pcall(function()
            hum:Move(Vector3.zero, false)
            if hrp and hrp.Parent then
                hum:MoveTo(hrp.Position)
                hrp.AssemblyLinearVelocity = Vector3.new(0, hrp.AssemblyLinearVelocity.Y, 0)
            end
        end)
        if controls then pcall(function() controls:Enable() end) end
        hum.AutoRotate = prevAutoRotate
        return (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude <= (radius + 2.5)
            and math.abs(hrp.Position.Y - targetPos.Y) <= 4.5
    end
end

-- ============================================================================
-- 11. Vehicle Spawning, Repair/Refuel, GPS Driving & Store (Step 4B.6)
-- ============================================================================
do
    local SAFEZONE_HUB_POS = Vector3.new(6550.91015625, 638.7188110351562, -341.051025390625)
    local SAFEZONE_GARAGE_POS = Vector3.new(6449.4, 635.7, -277.4)
    local SAFEZONE_STORE6_POS = Vector3.new(6448.6, 636.0, -351.2)
    local SAFEZONE_IMPOUND_POS = Vector3.new(6509.1, 635.6, -277.5)
    local MARKET_SPAWNER_POS = Vector3.new(4627.67, 635.74, -486.95)
    local MARKET_STORE_POS = Vector3.new(4628.98, 636.09, -397.83)
    local MARKET_ROAD_PARK_POS = Vector3.new(4687.0, 635.5, -338.0)
    local FISH_STORE_POS = Vector3.new(7122.25, 635.90, -150.45)
    local FISH_SPAWNER_POS = Vector3.new(7149.47, 635.55, -274.17)
    local FISH_CABINET_POS = Vector3.new(7186.36, 634.00, -196.38)
    local KNOWN_FUEL_POS = {
        Vector3.new(5123.97, 637.19, -429.92),  -- SAI_Fuel • Saimai Central (verified OilPart bay ground stand)
        Vector3.new(5072.67, 637.29, -2528.49), -- SAI_Fuel (verified OilPart bay ground stand)
    }

    local cachedFuelStations, cachedFuelStationsAt = nil, 0

    -- Independent high-precision road router built directly from ReplicatedStorage.SaimaiCityMap
    -- (strict RoadBlocks avoidance, ramp support, road-centerline BFS weighting, block-safe string pulling)
    local RoadRouter = {
        ready = false,
        loading = false,
        N = 512,
        minX = 1200,
        minZ = -5050,
        cellSize = 7500 / 512,
        lvlCnt = nil,
        lvlKind = nil,
        lvlH = nil,
        blk = nil,
        rmp = nil,
        edgeDist = nil,
        pathCache = {},
        pathCacheOrder = {},
    }

    function RoadRouter.ensureLoaded()
        if RoadRouter.ready then return true end
        if RoadRouter.loading then
            local dl = os.clock() + 6.0
            while RoadRouter.loading and os.clock() < dl do task.wait(0.05) end
            return RoadRouter.ready
        end
        RoadRouter.loading = true
        local okLoad = pcall(function()
            local city = ReplicatedStorage:FindFirstChild("SaimaiCityMap")
            if not city then return end
            local roadGrid = city:FindFirstChild("RoadGrid")
            local roadLevels = city:FindFirstChild("RoadLevels")
            local roadBlocks = city:FindFirstChild("RoadBlocks")
            local roadRamps = city:FindFirstChild("RoadRamps")
            if not (roadGrid and roadGrid:IsA("StringValue")) then return end

            local cx = city:GetAttribute("CenterX") or 4950
            local cz = city:GetAttribute("CenterZ") or -1300
            local rad = city:GetAttribute("Radius") or 3750
            local N = roadGrid:GetAttribute("GridN") or 512
            RoadRouter.N = N
            RoadRouter.minX = cx - rad
            RoadRouter.minZ = cz - rad
            RoadRouter.cellSize = (rad * 2) / N

            local b64 = {}
            local alpha = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
            for i = 1, 64 do b64[string.byte(alpha, i)] = i - 1 end

            local baseKind = buffer.create(N * N)
            local idx = 0
            for ch, cnt in string.gmatch(roadGrid.Value, "(%a)(%d+)") do
                local k = (ch == "r") and 2 or ((ch == "l") and 1 or 0)
                for _ = 1, tonumber(cnt) do
                    if idx < N * N then buffer.writeu8(baseKind, idx, k) end
                    idx = idx + 1
                end
            end
            if idx ~= N * N then return end

            local lvlCnt = buffer.create(N * N)
            local lvlKind = buffer.create(N * N * 4)
            local lvlH = buffer.create(N * N * 4 * 2)
            local li = 0
            if roadLevels then
                for chunkIdx = 0, 3 do
                    local sv = roadLevels:FindFirstChild("L" .. chunkIdx)
                    local str = (sv and sv:IsA("StringValue")) and sv.Value or ""
                    local len = #str
                    local p = 1
                    local prevCell = -1
                    while p <= len and li < N * N do
                        local byt = string.byte(str, p)
                        if byt == 126 then
                            local q = p + 1
                            local rep = 0
                            while q <= len do
                                local d = string.byte(str, q)
                                if d < 48 or d > 57 then break end
                                rep = rep * 10 + (d - 48)
                                q = q + 1
                            end
                            if rep > 0 and q <= len and string.byte(str, q) == 46 then
                                p = q + 1
                            else
                                p = p + 1; rep = 1
                            end
                            if prevCell >= 0 then
                                local c = buffer.readu8(lvlCnt, prevCell)
                                for _ = 1, rep do
                                    if li >= N * N then break end
                                    buffer.writeu8(lvlCnt, li, c)
                                    buffer.copy(lvlKind, li * 4, lvlKind, prevCell * 4, 4)
                                    buffer.copy(lvlH, li * 8, lvlH, prevCell * 8, 8)
                                    li = li + 1
                                end
                            end
                        else
                            local c = math.clamp(byt - 48, 0, 4)
                            buffer.writeu8(lvlCnt, li, c)
                            for k = 0, c - 1 do
                                local off = p + 1 + k * 3
                                local kc = string.byte(str, off)
                                local hRaw = (b64[string.byte(str, off + 1)] or 0) * 64 + (b64[string.byte(str, off + 2)] or 0)
                                buffer.writeu8(lvlKind, li * 4 + k, (kc == 114) and 2 or ((kc == 108) and 1 or 0))
                                buffer.writeu16(lvlH, (li * 4 + k) * 2, hRaw)
                            end
                            prevCell = li; li = li + 1; p = p + c * 3 + 1
                        end
                    end
                    task.wait()
                end
            end

            if li == N * N then
                for i = 0, N * N - 1 do
                    if buffer.readu8(baseKind, i) == 2 and buffer.readu8(lvlCnt, i) > 0 and buffer.readu8(lvlKind, i * 4) == 1 then
                        buffer.writeu8(lvlKind, i * 4, 2)
                    end
                end
            else
                for i = 0, N * N - 1 do
                    buffer.writeu8(lvlCnt, i, 1)
                    buffer.writeu8(lvlKind, i * 4, buffer.readu8(baseKind, i))
                    buffer.writeu16(lvlH, i * 8, 0)
                end
            end

            local blk = buffer.create(N * N * 4)
            local rmp = buffer.create(N * N * 4)
            if roadBlocks and roadBlocks:IsA("StringValue") then
                local bi = 0
                for dStr, ch in string.gmatch(roadBlocks.Value, "(%d+)(%u)") do
                    bi = bi + tonumber(dStr)
                    if bi < N * N * 4 then buffer.writeu8(blk, bi, string.byte(ch) - 64) end
                end
            end
            if roadRamps and roadRamps:IsA("StringValue") then
                local ri = 0
                for dStr, ch in string.gmatch(roadRamps.Value, "(%d+)(%u)") do
                    ri = ri + tonumber(dStr)
                    if ri < N * N * 4 then buffer.writeu8(rmp, ri, string.byte(ch) - 64) end
                end
            end

            local hasRoadCell = buffer.create(N * N)
            local edgeDist = buffer.create(N * N * 2)
            local bfsQ = {}
            for i = 0, N * N - 1 do
                for k = 0, buffer.readu8(lvlCnt, i) - 1 do
                    if buffer.readu8(lvlKind, i * 4 + k) == 2 then
                        buffer.writeu8(hasRoadCell, i, 1); break
                    end
                end
            end
            for i = 0, N * N - 1 do
                if buffer.readu8(hasRoadCell, i) == 1 then
                    local gx, gz = i % N, i // N
                    if (gx > 0 and buffer.readu8(hasRoadCell, i - 1) == 0)
                        or (gx < N - 1 and buffer.readu8(hasRoadCell, i + 1) == 0)
                        or (gz > 0 and buffer.readu8(hasRoadCell, i - N) == 0)
                        or (gz < N - 1 and buffer.readu8(hasRoadCell, i + N) == 0) then
                        buffer.writeu16(edgeDist, i * 2, 1); table.insert(bfsQ, i)
                    end
                end
            end
            local qh = 1
            while qh <= #bfsQ do
                local ci = bfsQ[qh]; qh = qh + 1
                local nd = buffer.readu16(edgeDist, ci * 2) + 1
                local gx, gz = ci % N, ci // N
                if gx > 0 and buffer.readu8(hasRoadCell, ci - 1) == 1 and buffer.readu16(edgeDist, (ci - 1) * 2) == 0 then
                    buffer.writeu16(edgeDist, (ci - 1) * 2, nd); table.insert(bfsQ, ci - 1)
                end
                if gx < N - 1 and buffer.readu8(hasRoadCell, ci + 1) == 1 and buffer.readu16(edgeDist, (ci + 1) * 2) == 0 then
                    buffer.writeu16(edgeDist, (ci + 1) * 2, nd); table.insert(bfsQ, ci + 1)
                end
                if gz > 0 and buffer.readu8(hasRoadCell, ci - N) == 1 and buffer.readu16(edgeDist, (ci - N) * 2) == 0 then
                    buffer.writeu16(edgeDist, (ci - N) * 2, nd); table.insert(bfsQ, ci - N)
                end
                if gz < N - 1 and buffer.readu8(hasRoadCell, ci + N) == 1 and buffer.readu16(edgeDist, (ci + N) * 2) == 0 then
                    buffer.writeu16(edgeDist, (ci + N) * 2, nd); table.insert(bfsQ, ci + N)
                end
                if qh % 25000 == 0 then task.wait() end
            end

            RoadRouter.lvlCnt = lvlCnt
            RoadRouter.lvlKind = lvlKind
            RoadRouter.lvlH = lvlH
            RoadRouter.blk = blk
            RoadRouter.rmp = rmp
            RoadRouter.edgeDist = edgeDist
            RoadRouter.ready = true
        end)
        RoadRouter.loading = false
        return okLoad and RoadRouter.ready
    end

    function RoadRouter.computePath(fromPos, goalPos)
        if not RoadRouter.ensureLoaded() then return nil end
        local N = RoadRouter.N
        local minX, minZ, cellSize = RoadRouter.minX, RoadRouter.minZ, RoadRouter.cellSize
        local lvlCnt, lvlKind, lvlH = RoadRouter.lvlCnt, RoadRouter.lvlKind, RoadRouter.lvlH
        local blk, rmp, edgeDist = RoadRouter.blk, RoadRouter.rmp, RoadRouter.edgeDist

        local function toCell(x, z)
            return math.clamp(math.floor((x - minX) / cellSize), 0, N - 1),
                   math.clamp(math.floor((z - minZ) / cellSize), 0, N - 1)
        end
        local function nodeHeight(nd)
            return buffer.readu16(lvlH, nd * 2) / 2 + 500
        end
        local function nodeWorldPos(nd)
            local cell = nd // 4
            return Vector3.new(minX + (cell % N + 0.5) * cellSize, nodeHeight(nd), minZ + (cell // N + 0.5) * cellSize)
        end
        local function levelNear(cell, h)
            local best, bestDiff = nil, 2.501
            for k = 0, buffer.readu8(lvlCnt, cell) - 1 do
                local nd = cell * 4 + k
                if buffer.readu8(lvlKind, nd) > 0 then
                    local diff = math.abs(nodeHeight(nd) - h)
                    if diff <= bestDiff then bestDiff = diff; best = nd end
                end
            end
            return best
        end
        local function rampLevel(cell, h)
            local best, bestDiff = nil, 7.501
            for k = 0, buffer.readu8(lvlCnt, cell) - 1 do
                local nd = cell * 4 + k
                if buffer.readu8(lvlKind, nd) == 2 then
                    local diff = math.abs(nodeHeight(nd) - h)
                    if diff > 2.501 and diff < bestDiff then bestDiff = diff; best = nd end
                end
            end
            return best
        end
        local function rampTo(fromNd, toCellIdx, mask, checkFrom)
            if checkFrom and not bit32.btest(buffer.readu8(rmp, fromNd), mask) then return nil end
            local toNd = rampLevel(toCellIdx, nodeHeight(fromNd))
            if not toNd then return nil end
            if not checkFrom and not bit32.btest(buffer.readu8(rmp, toNd), mask) then return nil end
            if rampLevel(fromNd // 4, nodeHeight(toNd)) == fromNd then return toNd end
            return nil
        end
        local function pickNode(pos)
            local gx0, gz0 = toCell(pos.X, pos.Z)
            local bestRoad, bestRoadD = nil, 1e9
            local bestAny, bestAnyD = nil, 1e9
            for r = 0, 12 do
                for dz = -r, r do
                    for dx = -r, r do
                        if math.max(math.abs(dx), math.abs(dz)) == r then
                            local gx, gz = gx0 + dx, gz0 + dz
                            if gx >= 0 and gx < N and gz >= 0 and gz < N then
                                local cell = gz * N + gx
                                for k = 0, buffer.readu8(lvlCnt, cell) - 1 do
                                    local nd = cell * 4 + k
                                    local kd = buffer.readu8(lvlKind, nd)
                                    if kd > 0 and buffer.readu8(blk, nd) == 0 and math.abs(nodeHeight(nd) - pos.Y) <= 10 then
                                        local d = (nodeWorldPos(nd) - pos).Magnitude
                                        if kd == 2 and d < bestRoadD then bestRoadD = d; bestRoad = nd end
                                        if d < bestAnyD then bestAnyD = d; bestAny = nd end
                                    end
                                end
                            end
                        end
                    end
                end
                if bestRoad and bestRoadD <= 24 then return bestRoad end
                if bestAny and r >= 2 then return bestAny end
            end
            return bestAny or bestRoad
        end

        local sNd = pickNode(fromPos)
        local gNd = pickNode(goalPos)
        if not (sNd and gNd) then return nil end

        local cacheKey = tostring(sNd) .. ">" .. tostring(gNd)
        local cached = RoadRouter.pathCache[cacheKey]
        if cached then
            local outClone = table.create(#cached)
            for i = 1, #cached do outClone[i] = cached[i] end
            return outClone
        end

        local dirs = {
            { 1, 0, 1, 1, 1 }, { -1, 0, 1, 1, 0 },
            { 0, 1, 1, 2, 1 }, { 0, -1, 1, 2, 0 },
            { 1, 1, 1.41421356, 4, 1 }, { 1, -1, 1.41421356, 8, 0 },
            { -1, 1, 1.41421356, 8, 1 }, { -1, -1, 1.41421356, 4, 0 },
        }
        local function cellCost(nd)
            local kd = buffer.readu8(lvlKind, nd)
            if kd == 2 then
                local ed = math.max(1, buffer.readu16(edgeDist, (nd // 4) * 2))
                if ed == 1 then return 3.8 end
                if ed == 2 then return 1.45 end
                return 1.0 + 0.65 / ed
            elseif kd == 1 then
                return 4.5
            end
            return 1e9
        end

        local gc = gNd // 4
        local gxG, gzG = gc % N, gc // N
        local function hFn(nd)
            local c = nd // 4
            local dx = math.abs((c % N) - gxG)
            local dz = math.abs((c // N) - gzG)
            return dx + dz + math.min(dx, dz) * -0.5857864376
        end

        local function runAStar(blockPenalty)
            local gScore = { [sNd] = 0 }
            local parent = {}
            local closed = {}
            local heapF, heapN = {}, {}
            local function push(nd, f)
                local i = #heapF + 1
                heapF[i] = f; heapN[i] = nd
                while i > 1 do
                    local p = i // 2
                    if heapF[p] <= heapF[i] then break end
                    heapF[p], heapF[i] = heapF[i], heapF[p]
                    heapN[p], heapN[i] = heapN[i], heapN[p]
                    i = p
                end
            end
            local function pop()
                local res = heapN[1]
                local n = #heapF
                heapF[1] = heapF[n]; heapN[1] = heapN[n]
                heapF[n] = nil; heapN[n] = nil
                n = n - 1
                local i = 1
                while true do
                    local l, r = i * 2, i * 2 + 1
                    local m = i
                    if l <= n and heapF[l] < heapF[m] then m = l end
                    if r <= n and heapF[r] < heapF[m] then m = r end
                    if m == i then break end
                    heapF[i], heapF[m] = heapF[m], heapF[i]
                    heapN[i], heapN[m] = heapN[m], heapN[i]
                    i = m
                end
                return res
            end
            push(sNd, hFn(sNd))
            local exp = 0
            while #heapF > 0 do
                local cur = pop()
                if cur == gNd then
                    local rev = {}
                    local p = gNd
                    while p do table.insert(rev, p); p = parent[p] end
                    local out = {}
                    for i = #rev, 1, -1 do table.insert(out, rev[i]) end
                    return out
                end
                if not closed[cur] then
                    closed[cur] = true
                    exp = exp + 1
                    if exp % 3500 == 0 then
                        K.TouchProgress()
                        task.wait()
                    end
                    if exp > 240000 then break end
                    local cell = cur // 4
                    local gx, gz = cell % N, cell // N
                    local curH = nodeHeight(cur)
                    local curCost = cellCost(cur)
                    local curG = gScore[cur]
                    for _, d in ipairs(dirs) do
                        local nx, nz = gx + d[1], gz + d[2]
                        if nx >= 0 and nx < N and nz >= 0 and nz < N then
                            local ncell = nz * N + nx
                            local isDiag = (d[3] > 1.1)
                            local canStep = true
                            local cA, cB = nil, nil
                            if isDiag then
                                cA = levelNear(gz * N + nx, curH) or rampLevel(gz * N + nx, curH)
                                cB = levelNear(nz * N + gx, curH) or rampLevel(nz * N + gx, curH)
                                if not (cA and cB) then
                                    canStep = false
                                elseif blockPenalty == 0 then
                                    if bit32.btest(buffer.readu8(blk, (d[1] == 1) and cur or cA), 1)
                                        or bit32.btest(buffer.readu8(blk, (d[2] == 1) and cur or cB), 2) then
                                        canStep = false
                                    end
                                end
                            end
                            if canStep then
                                local nextNd = levelNear(ncell, curH)
                                if nextNd and not closed[nextNd] then
                                    local blkNd = (d[5] == 1) and cur or nextNd
                                    local isBlocked = bit32.btest(buffer.readu8(blk, blkNd), d[4])
                                    if isDiag and (not isBlocked) and blockPenalty == 0 then
                                        if bit32.btest(buffer.readu8(blk, (d[2] == 1) and cA or nextNd), 2)
                                            or bit32.btest(buffer.readu8(blk, (d[1] == 1) and cB or nextNd), 1) then
                                            isBlocked = true
                                        end
                                    end
                                    if (not isBlocked) or blockPenalty > 0 then
                                        local pen = isBlocked and blockPenalty or 0
                                        local nc = curG + d[3] * (curCost + cellCost(nextNd)) * 0.5 + pen
                                        if not gScore[nextNd] or nc < gScore[nextNd] then
                                            gScore[nextNd] = nc; parent[nextNd] = cur
                                            push(nextNd, nc + hFn(nextNd))
                                        end
                                    end
                                end
                                local rNd = rampTo(cur, ncell, d[4], d[5] == 1)
                                if rNd and not closed[rNd] then
                                    local nc = curG + d[3] * (curCost + cellCost(rNd)) * 0.5
                                    if not gScore[rNd] or nc < gScore[rNd] then
                                        gScore[rNd] = nc; parent[rNd] = cur
                                        push(rNd, nc + hFn(rNd))
                                    end
                                end
                            end
                        end
                    end
                end
            end
            return nil
        end

        local nodePath = runAStar(0) or runAStar(650)
        if not (nodePath and #nodePath >= 1) then return nil end

        local rawPts = {}
        for _, nd in ipairs(nodePath) do
            table.insert(rawPts, nodeWorldPos(nd))
        end

        -- Block-safe, road-verified line-of-sight string pulling (fast binary search over full path)
        local function isGridChordRoadSafe(pA, pB)
            local flat = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local dist = flat.Magnitude
            if dist < cellSize then return true end
            local steps = math.ceil(dist / (cellSize * 0.45))
            local right = Vector3.new(-flat.Z / dist, 0, flat.X / dist) * (cellSize * 0.40)
            local requireCenter = dist > (cellSize * 2.5)
            local gxA, gzA = toCell(pA.X, pA.Z)
            local gxB, gzB = toCell(pB.X, pB.Z)
            local nA = levelNear(gzA * N + gxA, pA.Y)
            local nB = levelNear(gzB * N + gxB, pB.Y)
            local allowLotChord = (dist <= 260) and ((nA and buffer.readu8(lvlKind, nA) == 1) or (nB and buffer.readu8(lvlKind, nB) == 1))
            local prevY = pA.Y
            for s = 0, steps do
                local alpha = s / steps
                local p = pA:Lerp(pB, alpha)
                local curH = nil
                local interior = requireCenter and s >= 2 and s <= (steps - 2)
                for pIdx, probe in ipairs({ p, p + right, p - right }) do
                    local gx, gz = toCell(probe.X, probe.Z)
                    local cell = gz * N + gx
                    local nd = levelNear(cell, prevY)
                    if not nd or buffer.readu8(blk, nd) > 0 then
                        return false
                    end
                    local kd = buffer.readu8(lvlKind, nd)
                    if allowLotChord then
                        if kd < 1 then return false end
                    else
                        if kd ~= 2 then return false end
                        if interior and pIdx == 1 and buffer.readu16(edgeDist, cell * 2) < 2 then
                            return false
                        end
                    end
                    if not curH then curH = nodeHeight(nd) end
                end
                if curH and math.abs(curH - prevY) > 2.5 then return false end
                prevY = curH or prevY
            end
            return true
        end

        local pruned = { rawPts[1] }
        local anchor = 1
        while anchor < #rawPts do
            local bestNext = anchor + 1
            local lo, hi = anchor + 2, #rawPts
            while lo <= hi do
                local mid = math.floor((lo + hi) * 0.5)
                if isGridChordRoadSafe(rawPts[anchor], rawPts[mid]) then
                    bestNext = mid
                    lo = mid + 1
                else
                    hi = mid - 1
                end
            end
            table.insert(pruned, rawPts[bestNext])
            anchor = bestNext
        end

        if #RoadRouter.pathCacheOrder >= 32 then
            local evictKey = table.remove(RoadRouter.pathCacheOrder, 1)
            if evictKey then RoadRouter.pathCache[evictKey] = nil end
        end
        local cacheStore = table.create(#pruned)
        for i = 1, #pruned do cacheStore[i] = pruned[i] end
        RoadRouter.pathCache[cacheKey] = cacheStore
        table.insert(RoadRouter.pathCacheOrder, cacheKey)

        return pruned
    end

    function RoadRouter.findClearRoadPoint(targetPos, minEdgeDist)
        if not (RoadRouter.ensureLoaded() and typeof(targetPos) == "Vector3") then return nil end
        local N = RoadRouter.N
        local minX, minZ, cellSize = RoadRouter.minX, RoadRouter.minZ, RoadRouter.cellSize
        local lvlCnt, lvlKind, lvlH = RoadRouter.lvlCnt, RoadRouter.lvlKind, RoadRouter.lvlH
        local blk, edgeDist = RoadRouter.blk, RoadRouter.edgeDist
        local gx0 = math.clamp(math.floor((targetPos.X - minX) / cellSize), 0, N - 1)
        local gz0 = math.clamp(math.floor((targetPos.Z - minZ) / cellSize), 0, N - 1)
        local reqEd = minEdgeDist or 2
        local bestPos, bestScore = nil, math.huge
        for r = 0, 10 do
            for dz = -r, r do
                for dx = -r, r do
                    if math.max(math.abs(dx), math.abs(dz)) == r then
                        local gx, gz = gx0 + dx, gz0 + dz
                        if gx >= 0 and gx < N and gz >= 0 and gz < N then
                            local cell = gz * N + gx
                            local ed = buffer.readu16(edgeDist, cell * 2)
                            if ed >= reqEd then
                                for k = 0, buffer.readu8(lvlCnt, cell) - 1 do
                                    local nd = cell * 4 + k
                                    if buffer.readu8(lvlKind, nd) == 2 and buffer.readu8(blk, nd) == 0 then
                                        local h = buffer.readu16(lvlH, nd * 2) / 2 + 500
                                        if math.abs(h - targetPos.Y) <= 10 then
                                            local p = Vector3.new(minX + (gx + 0.5) * cellSize, h + 1.5, minZ + (gz + 0.5) * cellSize)
                                            local d = (Vector2.new(p.X - targetPos.X, p.Z - targetPos.Z)).Magnitude
                                            local sc = d - math.min(ed, 4) * 1.5
                                            if sc < bestScore then
                                                bestScore = sc
                                                bestPos = p
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if bestPos and r >= 3 then break end
        end
        return bestPos
    end

    local function parseRichNumber(txt)
        if type(txt) ~= "string" then return nil end
        local clean = txt:gsub("<[^>]+>", ""):gsub(",", "")
        local num = clean:match("(%d+%.?%d*)")
        return num and tonumber(num) or nil
    end

    local function findNearestSpawnerByPrefix(prefix, refPos, maxDist)
        local vs = Workspace:FindFirstChild("Vehicle_Spawners")
        if not vs then return nil end
        local best, bestDist = nil, maxDist or math.huge
        for _, m in ipairs(vs:GetChildren()) do
            if m:IsA("Model") and m.Name:sub(1, #prefix) == prefix then
                local d = (m:GetPivot().Position - refPos).Magnitude
                if d < bestDist then bestDist = d; best = m end
            end
        end
        return best
    end

    local function isInsideOilBayPart(oilPart, pos, padXZ)
        if not (oilPart and oilPart:IsA("BasePart") and typeof(pos) == "Vector3") then return false end
        local pad = tonumber(padXZ) or 0.5
        local rel = oilPart.CFrame:PointToObjectSpace(pos)
        local half = oilPart.Size * 0.5
        return math.abs(rel.X) <= (half.X + pad) and math.abs(rel.Z) <= (half.Z + pad) and math.abs(rel.Y) <= (half.Y + 2.5)
    end

    local function findBestStandPosInOilPart(oilPart, refPos)
        if not (oilPart and oilPart:IsA("BasePart")) then return nil, math.huge end
        local ch = LocalPlayer.Character
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.RespectCanCollide = true
        rp.IgnoreWater = false
        local op = OverlapParams.new()
        op.FilterType = Enum.RaycastFilterType.Exclude
        local ex = {}
        if ch then table.insert(ex, ch) end
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl.Character and pl ~= LocalPlayer then table.insert(ex, pl.Character) end
        end
        local oilFolder = Workspace:FindFirstChild("OilSations")
        if oilFolder then table.insert(ex, oilFolder) end
        rp.FilterDescendantsInstances = ex
        op.FilterDescendantsInstances = ex

        local origin = (typeof(refPos) == "Vector3") and refPos or oilPart.Position
        local half = oilPart.Size * 0.5
        local offsets = {
            Vector3.new(0, 0, 0),
            Vector3.new(math.min(3.5, half.X * 0.45), 0, 0),
            Vector3.new(-math.min(3.5, half.X * 0.45), 0, 0),
            Vector3.new(0, 0, math.min(2.2, half.Z * 0.45)),
            Vector3.new(0, 0, -math.min(2.2, half.Z * 0.45)),
            Vector3.new(math.min(4.2, half.X * 0.55), 0, math.min(2.2, half.Z * 0.45)),
            Vector3.new(-math.min(4.2, half.X * 0.55), 0, -math.min(2.2, half.Z * 0.45)),
        }
        local bestPos, bestObs, bestDist = nil, math.huge, math.huge
        for _, off in ipairs(offsets) do
            local worldPt = oilPart.CFrame:PointToWorldSpace(off)
            local gh = Workspace:Raycast(Vector3.new(worldPt.X, oilPart.Position.Y + 6.0, worldPt.Z), Vector3.new(0, -18.0, 0), rp)
            if gh and gh.Material ~= Enum.Material.Water and gh.Normal.Y >= 0.78 then
                local cand = Vector3.new(worldPt.X, gh.Position.Y + 3.0, worldPt.Z)
                local obs = Workspace:GetPartBoundsInBox(CFrame.new(cand + Vector3.new(0, 0.2, 0)), Vector3.new(2.2, 3.8, 2.2), op)
                local blk = 0
                for _, bp in ipairs(obs) do
                    if bp.CanCollide and bp ~= gh.Instance then
                        blk = blk + 1
                    end
                end
                if K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(cand, 0.7) then
                    blk = blk + 10
                end
                local d = (Vector2.new(cand.X - origin.X, cand.Z - origin.Z)).Magnitude
                if blk < bestObs or (blk == bestObs and d < bestDist) then
                    bestObs = blk
                    bestDist = d
                    bestPos = cand
                end
                if blk == 0 and d <= 6.0 then break end
            end
        end
        if bestPos then return bestPos, bestObs end
        return Vector3.new(oilPart.Position.X, oilPart.Position.Y - 1.55, oilPart.Position.Z), 99
    end

    local function findNearestFuelStationPos(refPos)
        local candidates = cachedFuelStations
        if not candidates or (os.clock() - cachedFuelStationsAt) >= 15 then
            candidates = {}
            local oilFolder = Workspace:FindFirstChild("OilSations")
            if oilFolder then
                for _, d in ipairs(oilFolder:GetDescendants()) do
                    if d:IsA("BasePart") then
                        local standPt = findBestStandPosInOilPart(d, refPos)
                        if standPt then
                            table.insert(candidates, standPt)
                        end
                    end
                end
            end
            if #candidates > 0 then
                cachedFuelStations = candidates
                cachedFuelStationsAt = os.clock()
            else
                -- Do NOT cache canopy/roof models from SAI_Fuel folders; always use verified OilPart ground coordinates
                candidates = KNOWN_FUEL_POS
            end
        end
        local best, bestDist = candidates[1], math.huge
        for _, pos in ipairs(candidates) do
            local d = (Vector2.new(pos.X - refPos.X, pos.Z - refPos.Z)).Magnitude
            if d < bestDist then bestDist = d; best = pos end
        end
        return best
    end

    local function moveNearTarget(goalPos, arriveRadius, tpOpts)
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (hrp and hum and hum.Health > 0) then return false, "no_char" end
        local dXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
        local dY = math.abs(hrp.Position.Y - goalPos.Y)
        if hum.SeatPart == nil and dXZ <= 90 and dY <= 14 and not (tpOpts and tpOpts.forceRagdoll) then
            if dXZ <= (arriveRadius or 4.5) then return true end
            if K.WalkAndSprintTo(goalPos, arriveRadius or 3.5) then return true end
        end
        return K.SafeTP(goalPos, tpOpts)
    end

    local function walkChunkedNoWarp(destPos, arriveRadius)
        local rad = arriveRadius or 6.0
        for _ = 1, 20 do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
            local ch = LocalPlayer.Character
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            local diffXZ = Vector2.new(destPos.X - hrp.Position.X, destPos.Z - hrp.Position.Z)
            local dXZ = diffXZ.Magnitude
            if dXZ <= rad and math.abs(hrp.Position.Y - destPos.Y) <= 4.5 then
                return true
            end
            if dXZ <= 180 then
                return K.WalkAndSprintTo(destPos, rad)
            end
            local stepDir = diffXZ.Unit
            local stepTarget = Vector3.new(hrp.Position.X + stepDir.X * 160, destPos.Y, hrp.Position.Z + stepDir.Y * 160)
            K.WalkAndSprintTo(stepTarget, 12.0)
        end
        return false
    end

    local function walkAlongRoadNoWarp(goalPos, arriveRadius)
        local rad = arriveRadius or 6.0
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end
        local dXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
        if dXZ <= rad and math.abs(hrp.Position.Y - goalPos.Y) <= 4.5 then
            return true
        end
        -- Strictly forbid cross-zone foot walks (> 220 studs); caller must drive or SafeTP to a Spawner
        if dXZ > 220 then
            return false
        end
        if dXZ <= 180 then
            return K.WalkAndSprintTo(goalPos, rad)
        end
        local wps = RoadRouter.computePath(hrp.Position, goalPos)
        if wps and #wps >= 2 then
            for i = 2, #wps - 1 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                local curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not curHrp then return false end
                if (Vector2.new(curHrp.Position.X - goalPos.X, curHrp.Position.Z - goalPos.Z)).Magnitude <= 140 then
                    break
                end
                walkChunkedNoWarp(wps[i], 12.0)
            end
        end
        return walkChunkedNoWarp(goalPos, rad)
    end

    function K.IsVehicleInWater(veh, seat)
        if not (veh and veh.Parent) then return false end
        local s = seat or veh:FindFirstChildWhichIsA("VehicleSeat", true)
        local pos = (s and s.Position) or veh:GetPivot().Position
        if pos.Y < 632.5 then return true end
        if veh:GetAttribute("SaimaiInWater") == true or veh:GetAttribute("InWater") == true then return true end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hum and hum.SeatPart == s and (ch:GetAttribute("SaimaiInWater") == true or hum:GetState() == Enum.HumanoidStateType.Swimming) then
            return true
        end
        if VehicleWater and type(VehicleWater.new) == "function" and s then
            local okProbe, _, submerged = pcall(function()
                local vw = VehicleWater.new(veh)
                return vw:probe(s.CFrame)
            end)
            if okProbe and submerged == true then return true end
        end
        return false
    end

    local function closeGarageMenu(gui)
        if VehicleGarageAction and gui then
            pcall(function() VehicleGarageAction:FireServer("close", nil, nil, gui:GetAttribute("GarageSession")) end)
        elseif VehicleGarageAction then
            pcall(function() VehicleGarageAction:FireServer("close") end)
        end
        if gui and gui.Parent then pcall(function() gui:Destroy() end) end
    end

    local function openSpawnerMenu(spawnerModel, guiName, noWarp)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return nil end
        local existing = pg:FindFirstChild(guiName)
        if existing and existing:FindFirstChild("Scrolling", true) then return existing end
        local pp = spawnerModel:FindFirstChildWhichIsA("ProximityPrompt", true)
        if not pp then return nil end
        local pos = (pp.Parent and pp.Parent:IsA("BasePart")) and (pp.Parent.Position + Vector3.new(0, 3, 0))
            or (spawnerModel:GetPivot().Position + Vector3.new(0, 3, 0))
        local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local dSp = hrp and (Vector2.new(hrp.Position.X - pos.X, hrp.Position.Z - pos.Z)).Magnitude or math.huge
        local nearVend = hrp and (Vector2.new(hrp.Position.X - 6549.03, hrp.Position.Z + 331.68)).Magnitude <= 45
        if not hrp or (hrp.Position - pos).Magnitude > 8 then
            local reached = (noWarp and not nearVend and dSp <= 95 and math.abs(hrp.Position.Y - pos.Y) <= 5.5)
                and walkAlongRoadNoWarp(pos, 5.5)
                or moveNearTarget(pos, 5.5, { requireEnabled = true, arriveRadius = 6 })
            if not reached or not K.state.enabled then
                return nil
            end
        end
        task.wait(0.15)
        local retryCount = 0
        local function fireP()
            retryCount = retryCount + 1
            safeFirePrompt(pp, retryCount > 1)
        end
        fireP()
        local deadline = os.clock() + 3.5
        local nextRetry = os.clock() + 0.85
        while os.clock() < deadline and K.state.enabled and K.running and not K.panicTriggered do
            local gui = pg:FindFirstChild(guiName)
            local scr = gui and gui:FindFirstChild("Scrolling", true)
            if scr then
                -- Wait for spawner cards to finish replicating and stabilize before reading entries
                local loadDeadline = os.clock() + 1.0
                local lastCount, stableSince = -1, os.clock()
                while os.clock() < loadDeadline and gui.Parent and K.state.enabled and K.running and not K.panicTriggered do
                    local cnt = 0
                    for _, c in ipairs(scr:GetChildren()) do
                        if c:IsA("Frame") and c:GetAttribute("SpawnId") then
                            cnt = cnt + 1
                        end
                    end
                    if cnt ~= lastCount then
                        lastCount = cnt
                        stableSince = os.clock()
                    elseif cnt > 0 and (os.clock() - stableSince) >= 0.18 then
                        break
                    elseif cnt == 0 and (os.clock() - stableSince) >= 0.55 then
                        break
                    end
                    task.wait(0.06)
                end
                return gui
            elseif not gui and os.clock() >= nextRetry then
                fireP()
                nextRetry = os.clock() + 0.85
            end
            task.wait(0.1)
        end
        return pg:FindFirstChild(guiName)
    end

    local function readSpawnerEntries(gui, spawnerModel, guiName, sourceType)
        local list = {}
        local scr = gui and gui:FindFirstChild("Scrolling", true)
        if not scr then return list end
        for _, card in ipairs(scr:GetChildren()) do
            if card:IsA("Frame") and card:GetAttribute("SpawnId") then
                local sl = card:FindFirstChild("SpeedLbl", true)
                local gasChip = card:FindFirstChild("GasChip", true)
                local gl = gasChip and gasChip:FindFirstChild("Lbl")
                local engChip = card:FindFirstChild("EngChip", true)
                local el = engChip and engChip:FindFirstChild("Lbl")
                local sb = card:FindFirstChild("SpawnButton")
                table.insert(list, {
                    source = sourceType,
                    spawner = spawnerModel,
                    guiName = guiName,
                    name = card.Name,
                    spawnId = card:GetAttribute("SpawnId"),
                    speed = parseRichNumber(sl and sl.Text) or 0,
                    gas = parseRichNumber(gl and gl.Text) or 100,
                    eng = parseRichNumber(el and el.Text) or 100,
                    interactable = (sb == nil) or (sb.Interactable ~= false),
                })
            end
        end
        return list
    end

    local function spawnFromOpenGui(gui, entry, oldVeh)
        if not (gui and entry and VehicleGarageAction) then
            closeGarageMenu(gui)
            return nil
        end
        local session = gui:GetAttribute("GarageSession")
        local vehName = LocalPlayer.Name .. "sVehicle"
        local spawnedSignalVeh = nil
        local addConn = Workspace.ChildAdded:Connect(function(child)
            if child.Name == vehName and child ~= oldVeh then
                spawnedSignalVeh = child
            end
        end)
        pcall(function() VehicleGarageAction:FireServer("spawn_selected", entry.spawnId, nil, session) end)
        task.defer(closeGarageMenu, gui)

        local deadline = os.clock() + 5.5
        local readyVeh = nil
        while os.clock() < deadline and K.state.enabled and K.running and not K.panicTriggered do
            local veh = spawnedSignalVeh
            if not veh then
                local curW = Workspace:FindFirstChild(vehName)
                if curW and curW ~= oldVeh then
                    veh = curW
                end
            end
            if veh and veh.Parent then
                if veh:FindFirstChild("Scripts") and veh:FindFirstChildWhichIsA("VehicleSeat", true) then
                    readyVeh = veh
                    break
                end
            end
            RunService.Heartbeat:Wait()
        end
        pcall(function() addConn:Disconnect() end)
        if not readyVeh then return nil end

        local seat = readyVeh:FindFirstChildWhichIsA("VehicleSeat", true)
        local settleDeadline = os.clock() + 1.1
        while os.clock() < settleDeadline and readyVeh.Parent and K.state.enabled and K.running do
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum and hum.SeatPart == seat and seat and seat:FindFirstChild("SeatWeld") then
                local pg = LocalPlayer:FindFirstChild("PlayerGui")
                local prefix = readyVeh.Name .. "_"
                local drvOk = false
                if pg then
                    for _, g in ipairs(pg:GetChildren()) do
                        if string.sub(g.Name, 1, #prefix) == prefix and string.sub(g.Name, -15) == "_ClientControls" then
                            local drv = g:FindFirstChild("Driver")
                            if drv and drv:IsA("LocalScript") and drv.Disabled == false then
                                local cv = drv:FindFirstChild("CarValue")
                                if cv and cv.Value == readyVeh then
                                    drvOk = true
                                    break
                                end
                            end
                        end
                    end
                end
                if drvOk then break end
            end
            RunService.Heartbeat:Wait()
        end
        return readyVeh
    end

    local function ensureSpawnerNear(sourceType, refPos, fallbackOverride, preferWalk)
        local isImp = (sourceType == "impound")
        local prefix = isImp and "Impound" or "Spawner"
        local guiName = isImp and "Vehicle Impound" or "Vehicle Spawner"
        local searchRef = isImp and SAFEZONE_HUB_POS or (refPos or SAFEZONE_HUB_POS)
        local fallbackPos = isImp and SAFEZONE_IMPOUND_POS or (fallbackOverride or SAFEZONE_GARAGE_POS)
        local sp = findNearestSpawnerByPrefix(prefix, searchRef, 260)
        if sp then return sp, guiName, sourceType end

        local hrpEns = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local dFallback = hrpEns and (Vector2.new(hrpEns.Position.X - fallbackPos.X, hrpEns.Position.Z - fallbackPos.Z)).Magnitude or math.huge
        local nearVendEns = hrpEns and (Vector2.new(hrpEns.Position.X - 6549.03, hrpEns.Position.Z + 331.68)).Magnitude <= 45
        if preferWalk and not nearVendEns and dFallback <= 95 and math.abs(hrpEns.Position.Y - fallbackPos.Y) <= 5.5 then
            local walked = walkAlongRoadNoWarp(fallbackPos + Vector3.new(0, 3, 0), 8.0)
            if not walked or not K.state.enabled then return nil, guiName, sourceType end
        else
            if not moveNearTarget(fallbackPos + Vector3.new(0, 3, 0), 7.5, { requireEnabled = true, arriveRadius = 8 }) or not K.state.enabled then
                return nil, guiName, sourceType
            end
        end
        local deadline = os.clock() + 3.0
        while os.clock() < deadline and K.state.enabled and K.running do
            sp = findNearestSpawnerByPrefix(prefix, searchRef, 260)
            if sp then return sp, guiName, sourceType end
            task.wait(0.15)
        end
        return findNearestSpawnerByPrefix(prefix, searchRef, 260), guiName, sourceType
    end

    local function matchesPreferredCar(entry, preferredNames)
        if type(preferredNames) ~= "table" then return true end
        local eName = tostring(entry.name or "")
        local eId = tostring(entry.spawnId or "")
        return preferredNames[eName] == true or preferredNames[eId] == true
    end

    function K.SpawnVehicleByCriteria(opts)
        opts = type(opts) == "table" and opts or {}
        local forceRespawn = opts.forceRespawn == true
        local refPos = opts.refPos or SAFEZONE_HUB_POS
        local fallbackPos = opts.fallbackPos or SAFEZONE_GARAGE_POS
        local storeRefPos = opts.storeRefPos or refPos
        local preferredNames = opts.preferredNames
        local preferWalk = opts.preferWalk == true

        local spawnedVeh = nil
        K.RetryUntil({
            name = "SpawnVehicle",
            interval = 0.8,
            maxAttempts = 8,
            action = function()
                local vehName = LocalPlayer.Name .. "sVehicle"
                local existing = Workspace:FindFirstChild(vehName)
                local existingMatches = true
                if existing and type(preferredNames) == "table" then
                    local modelAttr = tostring(existing:GetAttribute("Model") or existing:GetAttribute("VehicleModel") or existing:GetAttribute("DisplayName") or "")
                    local keyAttr = tostring(existing:GetAttribute("CarKeyId") or existing:GetAttribute("SpawnId") or existing:GetAttribute("Slot") or "")
                    local fullSlotAttr = (modelAttr ~= "" and keyAttr ~= "" and not keyAttr:find("#", 1, true)) and (modelAttr .. "#" .. keyAttr) or keyAttr
                    existingMatches = (preferredNames[modelAttr] == true or preferredNames[keyAttr] == true or preferredNames[fullSlotAttr] == true)
                end
                local hrpSpawn = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local maxExistDist = tonumber(opts.maxExistingDist) or 120
                local existingNear = existing and hrpSpawn and ((hrpSpawn.Position - existing:GetPivot().Position).Magnitude <= maxExistDist)

                local existingReady = false
                if existing and existingNear and not forceRespawn and existingMatches and not K.IsVehicleInWater(existing) then
                    spawnedVeh = existing
                    return true, existing
                end
                local oldSunkenVeh = (existing and (forceRespawn or not existingMatches or not existingNear or K.IsVehicleInWater(existing))) and existing or nil
                if oldSunkenVeh then
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.SeatPart then K.CleanExitAndResetControls(oldSunkenVeh, hum) end
                end

                if oldSunkenVeh and Workspace:FindFirstChild(vehName) == oldSunkenVeh then
                    local storeNear = findNearestSpawnerByPrefix("Store", storeRefPos, 300)
                        or findNearestSpawnerByPrefix("Store", SAFEZONE_HUB_POS, 250)
                    if storeNear and VehicleGarageAction then
                        local stIp = storeNear:FindFirstChild("InteractionPart")
                        local stPos = (stIp and stIp:IsA("BasePart")) and stIp.Position or storeNear:GetPivot().Position
                        local vDistToStore = (oldSunkenVeh:GetPivot().Position - stPos).Magnitude
                        if vDistToStore <= 24 then
                            pcall(function() VehicleGarageAction:FireServer("store", storeNear) end)
                            local despawnWait = os.clock() + 1.0
                            while os.clock() < despawnWait and Workspace:FindFirstChild(vehName) == oldSunkenVeh do
                                task.wait(0.05)
                            end
                        end
                    end
                end

                local readOk, sawAnyCar, sawInteractable = false, false, false
                local garageEmptyThisCall = K._spawnGarageEmptyUntil and (os.clock() < K._spawnGarageEmptyUntil)
                local impoundEmptyThisCall = K._spawnImpoundEmptyUntil and (os.clock() < K._spawnImpoundEmptyUntil)

                local function trySpawnFromSource(sourceType)
                    if not (K.state.enabled and K.running and not K.panicTriggered) then
                        return nil, "disabled"
                    end
                    local sp, gName, src = ensureSpawnerNear(sourceType, refPos, fallbackPos, preferWalk)
                    if not sp then return nil, "no_spawner" end
                    local gui = openSpawnerMenu(sp, gName, preferWalk)
                    if not gui then return nil, "no_gui" end
                    readOk = true
                    local entries = readSpawnerEntries(gui, sp, gName, src)
                    if #entries > 0 then sawAnyCar = true end

                    local candidates = {}
                    for _, entry in ipairs(entries) do
                        if matchesPreferredCar(entry, preferredNames) then
                            table.insert(candidates, entry)
                        end
                    end
                    if #candidates == 0 and type(preferredNames) == "table" and opts.allowFallbackAny then
                        candidates = entries
                    end

                    table.sort(candidates, function(a, b) return (a.speed or 0) > (b.speed or 0) end)

                    for _, entry in ipairs(candidates) do
                        if not (K.state.enabled and K.running and not K.panicTriggered) then
                            closeGarageMenu(gui)
                            return nil, "disabled"
                        end
                        if entry.interactable then
                            sawInteractable = true
                            K.state.travelInfo = string.format("กำลังพาวรถ %s (%.0f km/h)...", entry.name, entry.speed)
                            local veh = spawnFromOpenGui(gui, entry, oldSunkenVeh)
                            if veh then
                                K.fish.cachedCarSpeed = entry.speed
                                K.fish.cachedCarEngPct = entry.eng
                                K.fish.cachedCarFuelPct = entry.gas
                                return veh, "ok"
                            end
                            gui = openSpawnerMenu(sp, gName, preferWalk)
                            if not gui then break end
                        end
                    end
                    if gui and gui.Parent then closeGarageMenu(gui) end
                    return nil, "none"
                end

                if not garageEmptyThisCall then
                    local vehG, stG = trySpawnFromSource("garage")
                    if vehG then
                        K._spawnGarageEmptyUntil = nil
                        spawnedVeh = vehG
                        return true, vehG
                    elseif stG == "disabled" then
                        return false, "disabled"
                    elseif stG == "none" and readOk and not sawInteractable then
                        K._spawnGarageEmptyUntil = os.clock() + 12
                    end
                end

                local bankBal = K.GetBank and K.GetBank(true) or 0
                if bankBal < 1000 then
                    if K.SetNoMoneyCooldown then K.SetNoMoneyCooldown("impound", 1000, 25) end
                    return false, "no_money_impound"
                end

                if not impoundEmptyThisCall then
                    local vehI, stI = trySpawnFromSource("impound")
                    if vehI then
                        K._spawnImpoundEmptyUntil = nil
                        spawnedVeh = vehI
                        return true, vehI
                    elseif stI == "disabled" then
                        return false, "disabled"
                    elseif stI == "none" and readOk and not sawInteractable then
                        K._spawnImpoundEmptyUntil = os.clock() + 12
                    end
                end

                if readOk and not sawAnyCar then return false, "no_owned_cars" end
                if readOk and not sawInteractable then return false, "no_interactable_cars" end
                return false, "spawn_retry"
            end,
            verify = function(ok, res)
                if ok and typeof(res) == "Instance" and res.Parent then return true end
                if res == "no_owned_cars" or res == "no_money_impound" or res == "no_interactable_cars" then return false, "fatal" end
                return false, tostring(res)
            end,
        })
        return spawnedVeh
    end

    function K.FindAndSpawnFastestVehicle(forceRespawn)
        return K.SpawnVehicleByCriteria({ forceRespawn = forceRespawn })
    end

    local function getVehicleFuelPct(veh, fallback)
        if not veh then return fallback or 100 end
        local fuel = tonumber(veh:GetAttribute("Fuel"))
        local maxFuel = tonumber(veh:GetAttribute("MaxFuel")) or 100
        if fuel then return math.clamp(math.floor((fuel / math.max(1, maxFuel)) * 100 + 0.5), 0, 100) end
        return fallback or 100
    end

    local function getVehicleHealthPct(veh, fallback)
        if not veh then return fallback or 100 end
        local scr = veh:FindFirstChild("Scripts")
        local brokenVal = scr and scr:FindFirstChild("Broken")
        if (brokenVal and brokenVal:IsA("BoolValue") and brokenVal.Value == true) or veh:GetAttribute("HealthSpeedFactor") == 0 then
            return 0
        end
        local hValObj = veh:FindFirstChild("Health", true)
        local hp = (hValObj and hValObj:IsA("ValueBase") and tonumber(hValObj.Value))
            or tonumber(veh:GetAttribute("EngineHealth"))
            or tonumber(veh:GetAttribute("Health"))
        local maxHp = tonumber(veh:GetAttribute("MaxHealth")) or tonumber(veh:GetAttribute("MaxEngineHealth")) or 100
        if hp then return math.clamp(math.floor((hp / math.max(1, maxHp)) * 100 + 0.5), 0, 100) end
        if tonumber(veh:GetAttribute("MaxSpeed")) == 0 then return 0 end
        return fallback or 100
    end

    local function buyCarRepairKitIfMissing()
        if K.CountItem("CarRepairKit") > 0 then return true end
        if K.IsNoMoneyBlocked("repair_kit", 1200, false) then
            return false, "insufficient_funds"
        end
        local prePayable = K.GetPayableMoney(true)
        if prePayable < 1200 then
            K.SetNoMoneyCooldown("repair_kit", 1200, 18, prePayable)
            return false, "insufficient_funds"
        end

        return K.RetryUntil({
            name = "BuyRepairKit",
            interval = 0.55,
            maxAttempts = 6,
            rateLimitKey = "vendingReq",
            verifyGoal = function()
                return K.CountItem("CarRepairKit") > 0
            end,
            recover = function()
                K.CloseVendingUI()
                if K.UnstickFromUnderVehicle then
                    K.UnstickFromUnderVehicle(nil, { requireEnabled = true })
                end
            end,
            action = function()
                if K.CountItem("CarRepairKit") > 0 then return true, "owned" end
                local payNow = K.GetPayableMoney(true)
                if payNow < 1200 then
                    K.SetNoMoneyCooldown("repair_kit", 1200, 18, payNow)
                    return false, "insufficient_cash"
                end
                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(1200)
                if not okOpen then
                    K.CloseVendingUI()
                    if accountOrErr == "insufficient_funds" then
                        K.SetNoMoneyCooldown("repair_kit", 1200, 18)
                        return false, "insufficient_cash"
                    end
                    return false, "open_failed:" .. tostring(accountOrErr)
                end
                if (tonumber(balance) or 0) < 1200 then
                    K.CloseVendingUI()
                    K.SetNoMoneyCooldown("repair_kit", 1200, 18, tonumber(balance) or 0)
                    return false, "insufficient_cash"
                end
                local okBuy, resBuy = K.VendingBuyCart({ { id = "CarRepairKit", qty = 1 } }, accountOrErr, receipt)
                K.CloseVendingUI()
                if (okBuy and type(resBuy) == "table" and resBuy.ok == true) or K.CountItem("CarRepairKit") > 0 then
                    return true, "bought"
                end
                local errMsg = type(resBuy) == "table" and tostring(resBuy.msg or "") or tostring(resBuy or "buy_failed")
                if errMsg:find("เงิน", 1, true) then
                    K.SetNoMoneyCooldown("repair_kit", 1200, 18)
                    return false, "insufficient_cash"
                end
                return false, errMsg
            end,
            verify = function(ok, res)
                if ok or K.CountItem("CarRepairKit") > 0 then return true end
                if res == "insufficient_cash" or res == "insufficient_funds" then return false, "insufficient_funds" end
                return false, tostring(res)
            end,
        })
    end

    local function findNearestOilStationPart(refPos)
        local oilFolder = Workspace:FindFirstChild("OilSations")
        if not oilFolder then return nil end
        local bestPart, bestDist = nil, math.huge
        for _, d in ipairs(oilFolder:GetDescendants()) do
            if d:IsA("BasePart") then
                local dist = (Vector2.new(d.Position.X - refPos.X, d.Position.Z - refPos.Z)).Magnitude
                if dist < bestDist then bestDist = dist; bestPart = d end
            end
        end
        return bestPart
    end

    local function findBestOilBayStandPos(refPos)
        local oilFolder = Workspace:FindFirstChild("OilSations")
        if not oilFolder then return nil, nil end
        local origin = (typeof(refPos) == "Vector3") and refPos or Vector3.zero
        local bestPart, bestPos, bestScore = nil, nil, math.huge
        for _, d in ipairs(oilFolder:GetDescendants()) do
            if d:IsA("BasePart") then
                local candPos, blk = findBestStandPosInOilPart(d, origin)
                if candPos then
                    local dist = (Vector2.new(candPos.X - origin.X, candPos.Z - origin.Z)).Magnitude
                    local score = dist + (blk or 0) * 18
                    if score < bestScore then
                        bestScore = score
                        bestPos = candPos
                        bestPart = d
                    end
                end
            end
        end
        return bestPos, bestPart
    end

    local function isCharacterInsideAnyOilBay()
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local oilFolder = Workspace:FindFirstChild("OilSations")
        if not (hrp and oilFolder) then return false, nil end
        for _, d in ipairs(oilFolder:GetDescendants()) do
            if d:IsA("BasePart") and isInsideOilBayPart(d, hrp.Position, 0.4) then
                return true, d
            end
        end
        return false, nil
    end

    local function buyFuelCanAtNearestStation(refPos, targetCount)
        local wantCount = math.max(1, tonumber(targetCount) or 1)
        if K.CountItem("CarFuelCan") >= wantCount then return true end
        if not (SaimaiFuelCanBuy and SaimaiFuelCanBuy:IsA("RemoteFunction")) then
            K.state.lastError = "ไม่พบ SaimaiFuelCanBuy"
            return false
        end

        local obsFuelPrice = K.GetObservedFuelCanPrice()
        local fuelNeedFloor = obsFuelPrice or 1
        if K.IsNoMoneyBlocked("fuel_can", fuelNeedFloor, false) then
            return false, "insufficient_funds"
        end
        local prePayable = K.GetPayableMoney(true)
        if prePayable < fuelNeedFloor then
            K.SetNoMoneyCooldown("fuel_can", fuelNeedFloor, 20, prePayable)
            return false, "insufficient_funds"
        end

        local fuelPos = findNearestFuelStationPos(refPos)
        K.state.travelInfo = "กำลังวาปไปซื้อถังน้ำมันที่ปั๊ม..."
        if not K.SafeTP(fuelPos, { requireEnabled = true, exactPos = true, arriveRadius = 3.5 }) or not K.state.enabled then
            return false
        end
        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) end

        local bayPart = findNearestOilStationPart(fuelPos)
        local streamDeadline = os.clock() + 2.2
        while not bayPart and os.clock() < streamDeadline and K.state.enabled and K.running do
            task.wait(0.10)
            bayPart = findNearestOilStationPart(LocalPlayer.Character and LocalPlayer.Character:GetPivot().Position or fuelPos)
        end

        local function moveIntoExactFuelBay()
            local chNow = LocalPlayer.Character
            local hrpNow = chNow and chNow:FindFirstChild("HumanoidRootPart")
            if not hrpNow then return false end
            if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) end
            local inBay, curBay = isCharacterInsideAnyOilBay()
            if inBay and curBay and not (K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(hrpNow.Position, 0.6)) then
                return true
            end
            local exactStand = findBestOilBayStandPos(hrpNow.Position)
            if not exactStand then return false end
            local dXZ = (Vector2.new(hrpNow.Position.X - exactStand.X, hrpNow.Position.Z - exactStand.Z)).Magnitude
            local dY = math.abs(hrpNow.Position.Y - exactStand.Y)
            if dXZ <= 42 and dY <= 8.0 then
                if K.WalkAndSprintTo(exactStand, 1.8, { allowShore = true }) then
                    return true
                end
            end
            return K.SafeTP(exactStand, { requireEnabled = true, exactPos = true, arriveRadius = 2.2 })
        end

        if bayPart then
            moveIntoExactFuelBay()
        end

        local maxLimit = K.GetLimit("CarFuelCan") or 5
        wantCount = math.min(wantCount, maxLimit)
        local boughtAny = false
        local _, fuelRes = K.RetryUntil({
            name = "BuyFuelCan",
            interval = 0.28,
            maxAttempts = wantCount + 6,
            rateLimitKey = "FuelCanBuy",
            verifyGoal = function()
                return K.CountItem("CarFuelCan") >= wantCount
            end,
            recover = function()
                cachedFuelStations = nil
                moveIntoExactFuelBay()
            end,
            action = function()
                if K.CountItem("CarFuelCan") >= wantCount then return true, "done" end
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) end
                RemoteGate.waitCooldown("FuelCanBuy", 0.28)
                local okCall, res = safeInvoke(SaimaiFuelCanBuy, 6, "buy")
                if okCall and type(res) == "table" and res.ok == true then
                    boughtAny = true
                    if type(res.bank) == "number" then K.SetCachedBank(res.bank) end
                    return K.CountItem("CarFuelCan") >= wantCount, "bought"
                end
                local msg = (type(res) == "table" and tostring(res.msg or "")) or tostring(res or "")
                if RemoteGate.isRateLimitedMsg(msg) then
                    RemoteGate.bumpCooldown("FuelCanBuy", 0.35)
                    return false, msg
                elseif msg:find("ช่องเติมน้ำมัน", 1, true) then
                    cachedFuelStations = nil
                    if not moveIntoExactFuelBay() then
                        local fallbackBay = findNearestFuelStationPos(LocalPlayer.Character and LocalPlayer.Character:GetPivot().Position or refPos)
                        K.SafeTP(fallbackBay, { requireEnabled = true, exactPos = true, arriveRadius = 2.5 })
                    end
                    return false, msg
                elseif msg:find("เงิน", 1, true) then
                    local digits = msg:gsub(",", ""):match("(%d+)")
                    local parsedPrice = digits and tonumber(digits) or nil
                    local newFloor = (parsedPrice and parsedPrice > 0) and parsedPrice or (K.GetPayableMoney(true) + 1)
                    K.SetObservedFuelCanPrice(newFloor)
                    K.SetNoMoneyCooldown("fuel_can", newFloor, 20)
                    return false, "no_money_fuel:" .. msg
                elseif msg:find("เต็ม", 1, true) or msg:find("สูงสุด", 1, true) or msg:find("รับเพิ่มได้ 0", 1, true) then
                    return false, "fatal_fuel:" .. msg
                end
                return false, msg ~= "" and msg or "buy_fuel_retry"
            end,
            verify = function(ok, res)
                if K.CountItem("CarFuelCan") >= wantCount or ok then return true end
                if type(res) == "string" and res:sub(1, 14) == "no_money_fuel:" then return false, "insufficient_funds" end
                if type(res) == "string" and res:sub(1, 11) == "fatal_fuel:" then return false, "fatal" end
                return false, tostring(res)
            end,
        })
        if boughtAny or K.CountItem("CarFuelCan") > 0 then
            return true
        end
        return false, fuelRes
    end
    K.BuyFuelCanAtNearestStation = buyFuelCanAtNearestStation

    local function useCarToolOnVehicle(veh, toolId)
        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if not (ch and hrp and veh and veh.Parent and SaimaiCarToolRemote) then return false end
        local beforeCnt = K.CountItem(toolId)
        if beforeCnt < 1 then return false end

        local hum = ch:FindFirstChildOfClass("Humanoid")
        if hum and hum.SeatPart ~= nil then
            if K.CleanExitAndResetControls then
                K.CleanExitAndResetControls(veh, hum)
            else
                hum.Jump = true
                hum.Sit = false
                task.wait(0.25)
            end
            hrp = ch:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
        end
        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end

        local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
        local carPos = seat and seat.Position or veh:GetPivot().Position
        local safeStandPos = K.ComputeSafePosOutsideVehicle
            and K.ComputeSafePosOutsideVehicle(veh, hrp.Position, 3.8)
            or (carPos + Vector3.new(7, 2, 0))
        local distStand = (hrp.Position - safeStandPos).Magnitude
        local needReposition = (hrp.Position - carPos).Magnitude > 14
            or (K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(hrp.Position, 0.35, veh) ~= nil)
        if needReposition then
            if distStand <= 45 and math.abs(hrp.Position.Y - safeStandPos.Y) <= 8 then
                K.WalkAndSprintTo(safeStandPos, 2.8, { allowShore = true })
            else
                if not K.SafeTP(safeStandPos, { requireEnabled = true, exactPos = true, arriveRadius = 3.0 }) or not K.state.enabled then
                    return false
                end
            end
            if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
        end
        if CombatRemote and LocalPlayer:GetAttribute("SaimaiWeapon") ~= nil and LocalPlayer:GetAttribute("SaimaiWeapon") ~= "fist" then
            pcall(function() CombatRemote:FireServer("equipWeapon", "fist") end)
            task.wait(0.15)
        end
        pcall(function() SaimaiCarToolRemote:FireServer("hold", toolId) end)
        local holdDeadline = os.clock() + 1.0
        while os.clock() < holdDeadline and ch:GetAttribute("SaimaiHeldCarTool") ~= toolId and K.state.enabled and K.running do
            task.wait(0.05)
        end
        pcall(function() SaimaiCarToolRemote:FireServer("use", veh) end)
        local waitStart = os.clock()
        while os.clock() - waitStart < 1.5 and ch:GetAttribute("SaimaiRepairEnd") == nil and ch:GetAttribute("SaimaiCarToolWalking") == nil do
            task.wait(0.05)
        end
        local useDeadline = os.clock() + 10.0
        while os.clock() < useDeadline and (ch:GetAttribute("SaimaiRepairEnd") ~= nil or ch:GetAttribute("SaimaiCarToolWalking") ~= nil) and K.state.enabled and K.running do
            task.wait(0.15)
        end
        task.wait(0.25)
        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
        return K.CountItem(toolId) < beforeCnt or ch:GetAttribute("SaimaiRepairEnd") == nil
    end

    function K.EnsureVehicleReady(veh)
        if not (veh and veh.Parent) then return false end
        local function ensureExitedSeat()
            local chNow = LocalPlayer.Character
            local humNow = chNow and chNow:FindFirstChildOfClass("Humanoid")
            if humNow and humNow.SeatPart ~= nil and K.CleanExitAndResetControls then
                K.CleanExitAndResetControls(veh, humNow)
            end
        end
        if getVehicleHealthPct(veh, K.fish.cachedCarEngPct) < 15 then
            ensureExitedSeat()
            for attempt = 1, 5 do
                if not (K.state.enabled and K.running) then return false end
                K.state.travelInfo = string.format("รถใกล้พัง (%d%%) กำลังซ่อม...", getVehicleHealthPct(veh, K.fish.cachedCarEngPct))
                local okKit, errKit = buyCarRepairKitIfMissing()
                if not okKit then
                    if errKit == "insufficient_funds" then return false, "insufficient_funds" end
                    if attempt >= 2 then return false end
                    task.wait(0.5)
                else
                    if not (veh and veh.Parent) then return false end
                    useCarToolOnVehicle(veh, "CarRepairKit")
                    if not (veh and veh.Parent) then return false end
                    local newHp = getVehicleHealthPct(veh, 100)
                    K.fish.cachedCarEngPct = newHp
                    if newHp >= 80 then break end
                end
            end
            if getVehicleHealthPct(veh, K.fish.cachedCarEngPct) < 15 then
                K.state.lastError = "ซ่อมรถไม่สำเร็จ"
                return false
            end
        end

        local fuelPct = getVehicleFuelPct(veh, K.fish.cachedCarFuelPct)
        if fuelPct < 20 then
            ensureExitedSeat()
            local maxCarry = K.GetLimit("CarFuelCan") or 5
            local neededCans = math.min(maxCarry, math.max(1, math.ceil((80 - fuelPct) / 40)))
            if K.CountItem("CarFuelCan") < neededCans then
                ensureExitedSeat()
                local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
                local okFuelBuy, errFuelBuy = buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, neededCans)
                if not okFuelBuy and errFuelBuy == "insufficient_funds" and K.CountItem("CarFuelCan") < 1 then
                    return false, "insufficient_funds"
                end
                if not (veh and veh.Parent) then return false end
            end
            local tries = 0
            while getVehicleFuelPct(veh, fuelPct) < 80 and tries < 4 and K.state.enabled and K.running do
                if not (veh and veh.Parent) then return false end
                tries = tries + 1
                K.state.travelInfo = string.format("น้ำมันต่ำ (%d%%) กำลังเติม...", getVehicleFuelPct(veh, fuelPct))
                if K.CountItem("CarFuelCan") < 1 then
                    ensureExitedSeat()
                    local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
                    local okBuy1, errBuy1 = buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, 1)
                    if not okBuy1 then
                        if errBuy1 == "insufficient_funds" then break end
                        break
                    end
                    if not (veh and veh.Parent) then return false end
                end
                if K.CountItem("CarFuelCan") > 0 and useCarToolOnVehicle(veh, "CarFuelCan") then
                    fuelPct = getVehicleFuelPct(veh, math.min(100, fuelPct + 40))
                    K.fish.cachedCarFuelPct = fuelPct
                else
                    break
                end
            end
            if getVehicleFuelPct(veh, fuelPct) < 20 then
                K.state.lastError = "เติมน้ำมันไม่สำเร็จ"
                return false
            end
        end
        return true
    end
    K.BuyCarRepairKitIfMissing = buyCarRepairKitIfMissing

    local function isVehicleControlsHealthy(veh, seat)
        if not (veh and veh.Parent) then return false end
        local scr = veh:FindFirstChild("Scripts")
        if not scr then return false end
        if not scr:FindFirstChild("Driver") then
            return seat ~= nil and (not seat.Disabled) and (seat.MaxSpeed or 0) > 0
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return false end
        local prefix = veh.Name .. "_"
        for _, gui in ipairs(pg:GetChildren()) do
            if string.sub(gui.Name, 1, #prefix) == prefix and string.sub(gui.Name, -15) == "_ClientControls" then
                local drv = gui:FindFirstChild("Driver")
                if drv and drv:IsA("LocalScript") and drv.Disabled == false then
                    local cv = drv:FindFirstChild("CarValue")
                    if cv and cv.Value == veh then
                        return true
                    end
                end
            end
        end
        return false
    end

    function K.CleanExitAndResetControls(veh, hum)
        pcall(function() RunService:UnbindFromRenderStep("SaimaiCarWalkDrive") end)
        local exitVeh = veh or (hum and hum.SeatPart and hum.SeatPart:FindFirstAncestorOfClass("Model"))
        local scr = (exitVeh and exitVeh:FindFirstChild("Scripts"))
            or (hum and hum.SeatPart and hum.SeatPart.Parent and hum.SeatPart.Parent:FindFirstChild("Scripts"))
        local lvsMod = scr and scr:FindFirstChild("LocalVehicleSeating")
        local seatObj = hum and hum.SeatPart or nil
        if seatObj and seatObj:IsA("BasePart") then
            seatObj.AssemblyLinearVelocity = Vector3.zero
            seatObj.AssemblyAngularVelocity = Vector3.zero
        end
        if hum and hum.SeatPart ~= nil then
            if lvsMod then
                pcall(function() require(lvsMod).ExitSeat() end)
                local tExit = os.clock() + 0.65
                while os.clock() < tExit and hum.SeatPart ~= nil do RunService.Heartbeat:Wait() end
            end
            if hum.SeatPart ~= nil then
                local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
                if carEv and carEv:IsA("BindableEvent") then
                    pcall(function() carEv:Fire("Car_Exit", true) end)
                end
                hum.Jump = true
                pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
                local tJump = os.clock() + 0.30
                while os.clock() < tJump and hum.SeatPart ~= nil do RunService.Heartbeat:Wait() end
            end
            if hum.SeatPart ~= nil then
                hum.Sit = false
                local tSit = os.clock() + 0.25
                while os.clock() < tSit and hum.SeatPart ~= nil do RunService.Heartbeat:Wait() end
            end
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local function hasClientControls()
            if not pg then return false end
            for _, gui in ipairs(pg:GetChildren()) do
                if gui:IsA("ScreenGui") and string.sub(gui.Name, -15) == "_ClientControls" then
                    return true
                end
            end
            return false
        end
        local waitCleanup = os.clock() + 0.45
        while os.clock() < waitCleanup and hasClientControls() do
            RunService.Heartbeat:Wait()
        end
        if pg and hum and hum.SeatPart == nil then
            for _, gui in ipairs(pg:GetChildren()) do
                if gui:IsA("ScreenGui") and string.sub(gui.Name, -15) == "_ClientControls" then
                    pcall(function() gui:Destroy() end)
                end
            end
        end
        if K.UnstickFromUnderVehicle and hum and hum.SeatPart == nil then
            local chNow = LocalPlayer.Character
            local hrpNow = chNow and chNow:FindFirstChild("HumanoidRootPart")
            if hrpNow and K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(hrpNow.Position, -0.35, exitVeh, true) then
                K.UnstickFromUnderVehicle(exitVeh, { requireEnabled = false })
            end
        end
    end

    function K.EnterAndLockVehicle(veh)
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local seat = veh and veh:FindFirstChildWhichIsA("VehicleSeat", true)
        if not (ch and hum and hrp and seat) then return nil end

        local function isTrulySeated(curHum)
            return curHum ~= nil and curHum.SeatPart == seat and seat.Occupant == curHum and seat:FindFirstChild("SeatWeld") ~= nil
        end

        local function isFullyBoarded(curHum)
            if not isTrulySeated(curHum) then return false end
            if seat:GetAttribute("Entering") == true or seat:GetAttribute("Exiting") == true then return false end
            if veh:GetAttribute("EngineStarting") == true then return false end
            return true
        end

        local ownerAttr = veh:GetAttribute("SaimaiVehicleOwnerId")
        if ownerAttr ~= nil and tonumber(ownerAttr) ~= LocalPlayer.UserId then return nil end

        local scriptsDeadline = os.clock() + 3.0
        while os.clock() < scriptsDeadline and veh and veh.Parent and not veh:FindFirstChild("Scripts") and K.state.enabled and K.running do
            task.wait(0.08)
        end
        if not (veh and veh.Parent and veh:FindFirstChild("Scripts")) then return nil end

        local ragWait = os.clock() + 1.5
        while os.clock() < ragWait and ch and ch.Parent and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
            task.wait(0.05)
        end

        if seat.Occupant ~= nil and seat.Occupant ~= hum then
            local occWait = os.clock() + 0.35
            while os.clock() < occWait and seat.Occupant ~= nil and seat.Occupant ~= hum and K.state.enabled and K.running do
                task.wait(0.05)
            end
            if seat.Occupant ~= nil and seat.Occupant ~= hum then
                return nil
            end
        end

        pcall(function() RunService:UnbindFromRenderStep("SaimaiCarWalkDrive") end)

        if hum.SeatPart == seat then
            local settleWait = os.clock() + 2.0
            while os.clock() < settleWait and hum.SeatPart == seat and not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat)) and K.state.enabled and K.running do
                task.wait(0.08)
            end
            if not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat)) then
                K.CleanExitAndResetControls(veh, hum)
            end
        end

        if not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat)) then
            local pp = seat:FindFirstChild("EndorsedVehicleProximityPromptV1", true) or seat:FindFirstChildWhichIsA("ProximityPrompt", true)
            local function getDoorPromptPos()
                if pp and pp.Parent then
                    if pp.Parent:IsA("Attachment") then return pp.Parent.WorldPosition end
                    if pp.Parent:IsA("BasePart") then return pp.Parent.Position end
                end
                return seat.Position + (-seat.CFrame.RightVector * 4.8)
            end

            for _ = 1, 6 do
                if not (K.state.enabled and K.running and K.IsAlive() and veh and veh.Parent and seat and seat.Parent) then
                    return nil
                end
                ch = LocalPlayer.Character
                hum = ch and ch:FindFirstChildOfClass("Humanoid")
                hrp = ch and ch:FindFirstChild("HumanoidRootPart")
                if not (ch and hum and hrp) then return nil end
                if isTrulySeated(hum) and isVehicleControlsHealthy(veh, seat) then break end
                if seat.Occupant ~= nil and seat.Occupant ~= hum then
                    -- Another player is sitting in the driver seat; fail fast instead of looping 6 retries
                    return nil
                end
                if hum.SeatPart ~= nil then K.CleanExitAndResetControls(veh, hum) end

                local ragClear = os.clock() + 1.2
                while os.clock() < ragClear and ch and ch.Parent and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
                    task.wait(0.05)
                end

                local promptPos = getDoorPromptPos()
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
                local outsideApproach = K.ComputeSafePosOutsideVehicle
                    and K.ComputeSafePosOutsideVehicle(veh, promptPos, 3.0)
                    or promptPos
                local distDoor = (hrp.Position - promptPos).Magnitude
                local maxPromptDist = math.min((pp and pp.MaxActivationDistance) or 8, 6.2)
                if distDoor > 55 then
                    K.SafeTP(outsideApproach, { requireEnabled = true, exactPos = true, arriveRadius = 4.0 })
                    ch = LocalPlayer.Character
                    hum = ch and ch:FindFirstChildOfClass("Humanoid")
                    hrp = ch and ch:FindFirstChild("HumanoidRootPart")
                    if not (ch and hum and hrp) then return nil end
                    local ragAfterTP = os.clock() + 1.2
                    while os.clock() < ragAfterTP and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
                        task.wait(0.05)
                    end
                    if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
                    promptPos = getDoorPromptPos()
                    outsideApproach = K.ComputeSafePosOutsideVehicle
                        and K.ComputeSafePosOutsideVehicle(veh, promptPos, 3.0)
                        or promptPos
                    distDoor = (hrp.Position - promptPos).Magnitude
                end

                if distDoor > maxPromptDist then
                    K.WalkAndSprintTo(outsideApproach, math.max(2.6, maxPromptDist - 1.5))
                    ch = LocalPlayer.Character
                    hum = ch and ch:FindFirstChildOfClass("Humanoid")
                    hrp = ch and ch:FindFirstChild("HumanoidRootPart")
                    if not (ch and hum and hrp) then return nil end
                    if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
                    promptPos = getDoorPromptPos()
                end

                if veh:GetAttribute("Lock") == true then
                    local vlock = ReplicatedStorage:FindFirstChild("Vehicle_LockV2")
                    local rem = vlock and vlock:FindFirstChild("RemoteEvent")
                    if rem then
                        local unlockDeadline = os.clock() + 2.4
                        local lastFire = 0
                        while os.clock() < unlockDeadline and veh:GetAttribute("Lock") == true and K.state.enabled and K.running do
                            if (os.clock() - lastFire) >= 0.45 then
                                lastFire = os.clock()
                                pcall(function() rem:FireServer(LocalPlayer.Name) end)
                            end
                            task.wait(0.08)
                        end
                    end
                end

                if pp then
                    local enDeadline = os.clock() + 1.0
                    while os.clock() < enDeadline and not pp.Enabled and K.state.enabled and K.running do task.wait(0.06) end
                    safeFirePrompt(pp, false)
                end

                local deadline = os.clock() + 3.5
                while os.clock() < deadline and not isFullyBoarded(hum) and K.state.enabled and K.running do
                    task.wait(0.06)
                end
                if isTrulySeated(hum) then
                    local ctrlDeadline = os.clock() + 4.5
                    while os.clock() < ctrlDeadline and isTrulySeated(hum) and not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat)) and K.state.enabled and K.running do
                        task.wait(0.06)
                    end
                    if isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat) then break end
                    K.CleanExitAndResetControls(veh, hum)
                    task.wait(0.45)
                end
                task.wait(0.2)
            end
        end

        if not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat)) then return nil end

        -- Wait briefly after boarding & engine start settle so locking never interrupts VehicleEntry.Enter
        task.wait(0.28)
        if not (isFullyBoarded(hum) and isVehicleControlsHealthy(veh, seat) and K.state.enabled and K.running) then
            return nil
        end

        if veh:GetAttribute("Lock") ~= true then
            task.spawn(function()
                local vlock = ReplicatedStorage:FindFirstChild("Vehicle_LockV2")
                local rem = vlock and vlock:FindFirstChild("RemoteEvent")
                if rem then
                    for _ = 1, 3 do
                        if not (veh and veh.Parent and isFullyBoarded(hum)) or veh:GetAttribute("Lock") == true then break end
                        pcall(function() rem:FireServer(LocalPlayer.Name) end)
                        task.wait(0.25)
                    end
                end
            end)
        end
        return seat
    end

    local function createVehicleNoclipController(veh, seat)
        local noclippedParts = {}
        local noclipList = {}
        local listDirty = false
        local overlapParams = OverlapParams.new()
        overlapParams.FilterType = Enum.RaycastFilterType.Exclude
        local groundRayParams = RaycastParams.new()
        groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
        groundRayParams.RespectCanCollide = true
        groundRayParams.IgnoreWater = true

        local roadsFolder = Workspace:FindFirstChild("ถนน")
        local newRoadsFolder = Workspace:FindFirstChild("NewRoads")
        local bridgeFolder = Workspace:FindFirstChild("BridgeRestore_FromBackup")
        local medianFolder = Workspace:FindFirstChild("MedianRamps")
        local lightFolder = Workspace:FindFirstChild("StreetlightFolder")
        local tunnelFolder = Workspace:FindFirstChild("Tunnel")
        local lastFolderRefreshAt = os.clock()

        local function refreshFolders()
            local nowF = os.clock()
            if (nowF - lastFolderRefreshAt) < 3.0 then return end
            lastFolderRefreshAt = nowF
            if not (roadsFolder and roadsFolder.Parent) then roadsFolder = Workspace:FindFirstChild("ถนน") end
            if not (newRoadsFolder and newRoadsFolder.Parent) then newRoadsFolder = Workspace:FindFirstChild("NewRoads") end
            if not (bridgeFolder and bridgeFolder.Parent) then bridgeFolder = Workspace:FindFirstChild("BridgeRestore_FromBackup") end
            if not (medianFolder and medianFolder.Parent) then medianFolder = Workspace:FindFirstChild("MedianRamps") end
            if not (lightFolder and lightFolder.Parent) then lightFolder = Workspace:FindFirstChild("StreetlightFolder") end
            if not (tunnelFolder and tunnelFolder.Parent) then tunnelFolder = Workspace:FindFirstChild("Tunnel") end
        end

        local function worldExtents(part)
            local cf = part.CFrame
            local sz = part.Size
            local wx = math.abs(cf.XVector.X) * sz.X + math.abs(cf.YVector.X) * sz.Y + math.abs(cf.ZVector.X) * sz.Z
            local wy = math.abs(cf.XVector.Y) * sz.X + math.abs(cf.YVector.Y) * sz.Y + math.abs(cf.ZVector.Y) * sz.Z
            local wz = math.abs(cf.XVector.Z) * sz.X + math.abs(cf.YVector.Z) * sz.Y + math.abs(cf.ZVector.Z) * sz.Z
            return wx, wy, wz
        end

        local function isOtherEntityPart(part)
            local cur = part.Parent
            while cur and cur ~= Workspace do
                if cur == veh or cur == LocalPlayer.Character then return false end
                if cur:IsA("Model") then
                    if string.sub(cur.Name, -8) == "sVehicle" or cur:GetAttribute("SaimaiPlayerVehicle") == true or cur:FindFirstChildWhichIsA("Humanoid") or cur:FindFirstChildWhichIsA("VehicleSeat") then
                        return true
                    end
                end
                cur = cur.Parent
            end
            return false
        end

        local function isGroundOrRoadPart(part, seatPos, wheelFloorY, supportSet)
            if not (part and part:IsA("BasePart")) then return true end
            if part:IsA("Terrain") then return true end
            if veh and part:IsDescendantOf(veh) then return true end
            if LocalPlayer.Character and part:IsDescendantOf(LocalPlayer.Character) then return true end
            if isOtherEntityPart(part) then return false end

            if medianFolder and part:IsDescendantOf(medianFolder) then return false end
            if lightFolder and part:IsDescendantOf(lightFolder) then return false end

            local wx, wy, wz = worldExtents(part)
            local topY = part.Position.Y + wy * 0.5
            local minXZ = math.min(wx, wz)

            if (roadsFolder and part:IsDescendantOf(roadsFolder)) or (newRoadsFolder and part:IsDescendantOf(newRoadsFolder)) then
                return (minXZ >= 4.0) or (topY <= wheelFloorY + 1.2)
            end
            if bridgeFolder and part:IsDescendantOf(bridgeFolder) then
                -- Keep wide bridge decks & ramps solid; noclip narrow bridge edge guardrails
                return minXZ >= 8.0
            end
            if tunnelFolder and part:IsDescendantOf(tunnelFolder) then
                return (topY <= wheelFloorY + 0.85) and (minXZ >= 8.0)
            end

            -- Any flat ground, sidewalk, dock deck, plaza or parking slab at/below tire level
            if topY <= (wheelFloorY + 0.85) and minXZ >= 4.5 then
                return true
            end
            -- Supporting ramps / sloped decks directly beneath or ahead of wheels
            if supportSet and supportSet[part] and minXZ >= 6.0 and (wy <= 6.0 or math.abs(part.CFrame.UpVector.Y) < 0.995 or topY <= wheelFloorY + 3.5) then
                return true
            end
            return false
        end

        local exList = {}
        local supportSet = {}
        local stillInBox = {}
        local cornerOffsets = {
            Vector3.new(-2.8, 0.2, -4.5), Vector3.new(2.8, 0.2, -4.5),
            Vector3.new(-2.8, 0.2, 4.5), Vector3.new(2.8, 0.2, 4.5),
        }
        local fwdProbeDists = { 9, 17 }
        local lastExVeh, lastExCh = nil, nil
        local lastUpdateAt = 0

        local function refreshExcludes()
            local chNow = LocalPlayer.Character
            if veh == lastExVeh and chNow == lastExCh then return end
            lastExVeh = veh
            lastExCh = chNow
            table.clear(exList)
            if veh and veh.Parent then table.insert(exList, veh) end
            if chNow then table.insert(exList, chNow) end
            overlapParams.FilterDescendantsInstances = exList
            groundRayParams.FilterDescendantsInstances = exList
        end

        local function rebuildListIfNeeded()
            if not listDirty then return end
            listDirty = false
            table.clear(noclipList)
            for part in pairs(noclippedParts) do
                if part and part.Parent and not part:IsA("Terrain") then
                    table.insert(noclipList, part)
                else
                    noclippedParts[part] = nil
                end
            end
        end

        local function update(force)
            if not (veh and veh.Parent and seat and seat.Parent) then return end
            local nowU = os.clock()
            local vel = seat.AssemblyLinearVelocity
            local horizSpeed = math.sqrt(vel.X * vel.X + vel.Z * vel.Z)
            if force ~= true then
                local minDt = (horizSpeed > 65) and 0.014 or 0.040
                if (nowU - lastUpdateAt) < minDt then return end
            end
            lastUpdateAt = nowU

            refreshFolders()
            refreshExcludes()

            local seatPos = seat.Position
            local centerRay = Workspace:Raycast(seatPos + Vector3.new(0, 0.5, 0), Vector3.new(0, -22, 0), groundRayParams)
            local wheelFloorY = seatPos.Y - 2.3
            table.clear(supportSet)
            if centerRay and centerRay.Instance and centerRay.Material ~= Enum.Material.Water and centerRay.Normal.Y >= 0.50 then
                if not isOtherEntityPart(centerRay.Instance) then
                    wheelFloorY = math.clamp(centerRay.Position.Y, seatPos.Y - 4.5, seatPos.Y - 0.8)
                    supportSet[centerRay.Instance] = true
                end
            end

            -- Probe 4 corners beneath chassis + 2 forward ramp probes so inclined ramps/bridge decks stay solid
            local cf = seat.CFrame
            for i = 1, 4 do
                local h = Workspace:Raycast(cf:PointToWorldSpace(cornerOffsets[i]), Vector3.new(0, -8, 0), groundRayParams)
                if h and h.Instance and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.50 and h.Position.Y <= (seatPos.Y - 0.6) then
                    supportSet[h.Instance] = true
                end
            end
            local fXZ = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
            if fXZ.Magnitude > 0.05 then
                local fUnit = fXZ.Unit
                for i = 1, 2 do
                    local h = Workspace:Raycast(seatPos + fUnit * fwdProbeDists[i] + Vector3.new(0, 4.0, 0), Vector3.new(0, -12, 0), groundRayParams)
                    if h and h.Instance and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.62 and h.Position.Y <= (wheelFloorY + 3.2) then
                        supportSet[h.Instance] = true
                    end
                end
            end

            local okBB, bbCF, bbSize = pcall(veh.GetBoundingBox, veh)
            local boxCF = okBB and bbCF or cf
            local baseSize = okBB and bbSize or Vector3.new(8, 6, 16)
            local fwdPad = (horizSpeed > 65) and math.clamp(horizSpeed * 0.30 + 12, 12, 34) or math.clamp(horizSpeed * 0.24 + 9, 9, 24)
            local scanCenter = boxCF.Position
            if fXZ.Magnitude > 0.05 then
                scanCenter = scanCenter + fXZ.Unit * (fwdPad * 0.35)
            end
            local scanSize = Vector3.new(baseSize.X + 8.5, baseSize.Y + 4.5, baseSize.Z + fwdPad + 6)
            local scanCF = CFrame.lookAt(scanCenter, scanCenter + (fXZ.Magnitude > 0.05 and fXZ.Unit or Vector3.new(0, 0, -1)))

            local nearby = Workspace:GetPartBoundsInBox(scanCF, scanSize, overlapParams)
            table.clear(stillInBox)
            for _, part in ipairs(nearby) do
                if part and part:IsA("BasePart") and not part:IsA("Terrain") then
                    if noclippedParts[part] then
                        stillInBox[part] = true
                        if part.CanCollide then part.CanCollide = false end
                    elseif part.CanCollide and not isGroundOrRoadPart(part, seatPos, wheelFloorY, supportSet) then
                        part.CanCollide = false
                        noclippedParts[part] = true
                        stillInBox[part] = true
                        listDirty = true
                    end
                end
            end

            for part in pairs(noclippedParts) do
                if not stillInBox[part] then
                    if part and part.Parent then
                        pcall(function() part.CanCollide = true end)
                    end
                    noclippedParts[part] = nil
                    listDirty = true
                end
            end
            rebuildListIfNeeded()
        end

        local function restore()
            for part in pairs(noclippedParts) do
                if part and part.Parent then
                    pcall(function() part.CanCollide = true end)
                end
            end
            table.clear(noclippedParts)
            table.clear(noclipList)
            listDirty = false
        end

        local function getActiveList()
            rebuildListIfNeeded()
            return noclipList
        end

        return {
            update = update,
            restore = restore,
            isNoclipped = function(part) return noclippedParts[part] == true end,
            getActiveList = getActiveList,
        }
    end

    local function driveVehicleWithGpsTo(veh, seat, targetPos, stopRadius, storeModel, opts)
        local carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction") or LocalPlayer:WaitForChild("SaimaiCarMobileAction", 2)
        local actionMap = { W = "Car_Gas", S = "Car_Brake", A = "Car_Left", D = "Car_Right" }
        local keyState = { W = false, S = false, A = false, D = false }
        local lastKeyResyncAt = 0

        local function fireDriveAction(k, down)
            if not (carMobileAction and carMobileAction.Parent) then
                carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
            end
            if carMobileAction and carMobileAction:IsA("BindableEvent") then
                pcall(function() carMobileAction:Fire(actionMap[k], down == true) end)
                return true
            end
            return false
        end

        local function setDriveKeys(w, s, a, d)
            local desired = { W = w == true, S = s == true, A = a == true, D = d == true }
            local nowResync = os.clock()
            local shouldResync = (nowResync - lastKeyResyncAt) >= 0.45
            if shouldResync then
                lastKeyResyncAt = nowResync
            end
            for k, v in pairs(desired) do
                -- Re-assert active true keys gently; never toggle Car_Gas false while accelerating (resets HyperDriver throttle ramp).
                if keyState[k] ~= v or (shouldResync and v == true) then
                    keyState[k] = v
                    fireDriveAction(k, v)
                end
            end
            if seat and seat.Parent and (not (carMobileAction and carMobileAction:IsA("BindableEvent")) or seat.AssemblyLinearVelocity.Magnitude < 5.0) then
                seat.Throttle = (desired.W and 1 or 0) - (desired.S and 1 or 0)
                seat.Steer = (desired.D and 1 or 0) - (desired.A and 1 or 0)
            end
        end

        local roadRayParams = RaycastParams.new()
        roadRayParams.FilterType = Enum.RaycastFilterType.Exclude
        roadRayParams.RespectCanCollide = true
        roadRayParams.IgnoreWater = true
        local groundRayParams = RaycastParams.new()
        groundRayParams.FilterType = Enum.RaycastFilterType.Exclude
        groundRayParams.RespectCanCollide = true
        groundRayParams.IgnoreWater = false
        local nextRoadFilterAt = 0
        local function refreshRoadFilter(force)
            local nowF = os.clock()
            if not force and nowF < nextRoadFilterAt then return end
            nextRoadFilterAt = nowF + 0.75
            local ex = {}
            if veh and veh.Parent then table.insert(ex, veh) end
            if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LocalPlayer and p.Character then
                    table.insert(ex, p.Character)
                end
            end
            for _, child in ipairs(Workspace:GetChildren()) do
                if child ~= veh and child:IsA("Model") then
                    if string.sub(child.Name, -8) == "sVehicle" or child:GetAttribute("SaimaiPlayerVehicle") == true then
                        table.insert(ex, child)
                    end
                end
            end
            roadRayParams.FilterDescendantsInstances = ex
            groundRayParams.FilterDescendantsInstances = ex
        end
        refreshRoadFilter(true)

        local vehNoclip = createVehicleNoclipController(veh, seat)
        K.ReleaseVehicleNoclip()
        activeVehicleNoclipRestore = vehNoclip.restore
        vehNoclip.update()

        local function isWallHit(hit)
            if not hit then return false end
            -- Ignore drivable flat roads, bridges, and moderate uphill slopes/terrain
            if hit.Normal and hit.Normal.Y > 0.60 then return false end
            return true
        end

        local function raycastWall(origin, dirVec)
            -- Cast only solid obstacles; parts already noclipped by vehNoclip or other players/vehicles must not hijack radar/reverse
            refreshRoadFilter(false)
            return Workspace:Raycast(origin, dirVec, roadRayParams)
        end

        local RADAR_HEIGHTS = { 1.15, 2.25 }
        local RADAR_LATS = { -2.7, 0, 2.7 }
        local RADAR_FAN_DEGS = { 16, 32, 48, 64 }
        local RADAR_ARC_RADS = { -0.46, -0.23, 0.23, 0.46 }

        local function isCorridorClear(pA, pB, halfWidth)
            local flat = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local dist = flat.Magnitude
            if dist < 2 then return true end
            local dir = flat / dist
            local right = Vector3.new(-dir.Z, 0, dir.X)
            local hw = halfWidth or 3.6
            for _, hOff in ipairs(RADAR_HEIGHTS) do
                local originBase = pA + Vector3.new(0, hOff, 0)
                for _, lat in ipairs({ -hw, 0, hw }) do
                    local hit = raycastWall(originBase + right * lat, dir * dist)
                    if isWallHit(hit) then return false end
                end
            end
            return true
        end

        local function computePathfindingPts(pFrom, pTo)
            for _, radius in ipairs({ 4.8, 3.6, 2.6 }) do
                local path = PathfindingService:CreatePath({
                    AgentRadius = radius, AgentHeight = 5.5, AgentCanJump = false, AgentCanClimb = false,
                    WaypointSpacing = 10, Costs = { Water = math.huge },
                })
                local ok = pcall(function() path:ComputeAsync(pFrom, pTo) end)
                if ok and path.Status == Enum.PathStatus.Success then
                    local wps = path:GetWaypoints()
                    if #wps >= 2 then
                        local out = {}
                        for idx = 2, #wps do table.insert(out, wps[idx].Position) end
                        return out
                    end
                end
            end
            return nil
        end

        local routePoints, wpIdx, lastRouteAt = {}, 1, 0
        local routeUsesGps = false
        local routeLockedPathfind = false
        local disableGameGps = (type(opts) == "table" and opts.disableGameGps == true)

        local function getGameGpsPoints(fromPos, goalPos, waitSec)
            if not (GpsRoute and type(GpsRoute.path3) == "function") then return nil end
            pcall(function()
                LocalPlayer:SetAttribute("SaimaiGpsX", goalPos.X)
                LocalPlayer:SetAttribute("SaimaiGpsZ", goalPos.Z)
            end)
            local dl = os.clock() + (waitSec or 0.08)
            while os.clock() < dl do
                local okR, ready = pcall(GpsRoute.isReady)
                local okP, rawPts = pcall(GpsRoute.path3)
                if okR and ready and okP and type(rawPts) == "table" and #rawPts >= 2 then
                    local headOk = (Vector2.new(rawPts[1].X - fromPos.X, rawPts[1].Z - fromPos.Z)).Magnitude <= 95
                    local tailOk = (Vector2.new(rawPts[#rawPts].X - goalPos.X, rawPts[#rawPts].Z - goalPos.Z)).Magnitude <= 85
                    if headOk and tailOk then
                        local out = {}
                        for _, pt in ipairs(rawPts) do
                            if typeof(pt) == "Vector3" then table.insert(out, pt) end
                        end
                        if #out >= 2 then return out end
                    end
                end
                task.wait(0.03)
            end
            return nil
        end

        local function buildRealtimeRoute(fromPos, goalPos, forcePathfind)
            lastRouteAt = os.clock()
            routeUsesGps = false
            if forcePathfind then
                routeLockedPathfind = true
            end
            local pts = {}
            local goalDist = (Vector2.new(goalPos.X - fromPos.X, goalPos.Z - fromPos.Z)).Magnitude
            -- Use our own RoadRouter highway backbone for > 150 studs + local PathfindingService entry/tail obstacle bridging (no game GpsRoute)
            if goalDist > 150 then
                local roadPts = RoadRouter.computePath(fromPos, goalPos)
                if roadPts and #roadPts >= 1 then
                    local fLook = (seat and seat.Parent) and Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z) or Vector3.zero
                    local fLookUnit = (fLook.Magnitude > 0.05) and fLook.Unit or nil
                    local entryIdx, bestEntryScore = 1, math.huge
                    for probeIdx = 1, math.min(#roadPts, 10) do
                        local toP = Vector2.new(roadPts[probeIdx].X - fromPos.X, roadPts[probeIdx].Z - fromPos.Z)
                        local dProbe = toP.Magnitude
                        local behindPen = 0
                        if fLookUnit and dProbe > 4 then
                            local dotH = (toP.X * fLookUnit.X + toP.Y * fLookUnit.Z) / dProbe
                            if dotH < -0.15 then behindPen = 24 end
                        end
                        local sc = dProbe + behindPen
                        if sc < bestEntryScore and isCorridorClear(fromPos, roadPts[probeIdx], 3.2) then
                            bestEntryScore = sc
                            entryIdx = probeIdx
                        end
                    end
                    if bestEntryScore == math.huge then
                        local bridged = false
                        for probeIdx = 1, math.min(#roadPts, 12) do
                            local entryBridge = computePathfindingPts(fromPos, roadPts[probeIdx])
                            if entryBridge and #entryBridge >= 1 then
                                for _, p in ipairs(entryBridge) do table.insert(pts, p) end
                                entryIdx = probeIdx
                                bridged = true
                                break
                            end
                        end
                        if not bridged then
                            for probeIdx = 1, math.min(#roadPts, 6) do
                                local dProbe = (Vector2.new(roadPts[probeIdx].X - fromPos.X, roadPts[probeIdx].Z - fromPos.Z)).Magnitude
                                if dProbe < bestEntryScore then
                                    bestEntryScore = dProbe
                                    entryIdx = probeIdx
                                end
                            end
                        end
                    end
                    -- Truncate road backbone before any blocked segment near the destination
                    local stopRoadIdx = #roadPts
                    for idx = entryIdx, #roadPts - 1 do
                        local dToGoal = (Vector2.new(roadPts[idx].X - goalPos.X, roadPts[idx].Z - goalPos.Z)).Magnitude
                        if dToGoal <= 170 and not isCorridorClear(roadPts[idx], roadPts[idx + 1], 3.2) then
                            stopRoadIdx = idx
                            break
                        end
                    end
                    for idx = entryIdx, stopRoadIdx do
                        local pAdd = roadPts[idx]
                        if #pts == 0 or (Vector2.new(pAdd.X - pts[#pts].X, pAdd.Z - pts[#pts].Z)).Magnitude >= 5.5 then
                            table.insert(pts, pAdd)
                        end
                    end
                    if #pts > 0 and not isCorridorClear(pts[#pts], goalPos, 3.2) then
                        local tailBridge = computePathfindingPts(pts[#pts], goalPos)
                        if tailBridge then
                            for _, p in ipairs(tailBridge) do table.insert(pts, p) end
                        end
                    end
                end
            end

            if #pts == 0 then
                local pfPts = computePathfindingPts(fromPos, goalPos)
                if pfPts then pts = pfPts end
            end

            if #pts == 0 or (Vector2.new(pts[#pts].X - goalPos.X, pts[#pts].Z - goalPos.Z)).Magnitude > 3 then
                table.insert(pts, goalPos)
            else
                pts[#pts] = goalPos
            end
            routePoints = pts
            wpIdx = 1
        end

        local vehName = LocalPlayer.Name .. "sVehicle"
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        local stuckSince, stuckCount, lastStoreTryAt, lastHazardAt, revLatch = nil, 0, 0, 0, false
        local hazardSteer, hazardSlow, minDistSeen, fellInWater, estBrakeDecel, prevHorizSpeed = 0, false, math.huge, false, 85, 0
        local radarFrontClear, radarRearClear = 999, 999
        local driveProgressPos, driveProgressAt = seat.Position, os.clock()
        local prevLoopClk = os.clock()
        local deadline = os.clock() + 90

        local streamInFlight = false
        local lastStreamReqAt = 0
        local function requestStreamAt(worldPos, timeoutSec)
            if streamInFlight or not worldPos then return end
            local nowS = os.clock()
            if (nowS - lastStreamReqAt) < 0.25 then return end
            lastStreamReqAt = nowS
            streamInFlight = true
            task.spawn(function()
                pcall(function()
                    LocalPlayer:RequestStreamAroundAsync(worldPos, timeoutSec or 2)
                end)
                streamInFlight = false
            end)
        end

        for _, k in ipairs({ "W", "S", "A", "D" }) do fireDriveAction(k, false) end
        requestStreamAt(seat.Position, 2)
        -- Compute GPS route in parallel while engine finishes starting
        buildRealtimeRoute(seat.Position, targetPos, false)
        if #routePoints > 0 then
            requestStreamAt(routePoints[math.min(#routePoints, 2)], 2)
        end
        local engWait = os.clock() + 2.5
        while os.clock() < engWait and veh and veh.Parent and veh:GetAttribute("EngineStarting") == true and K.state.enabled and K.running do
            task.wait(0.03)
        end
        if not (carMobileAction and carMobileAction:IsA("BindableEvent")) then
            carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
        end
        -- Reset launch progress clock after EngineStarting completes so startup delay never trips false stall
        driveProgressPos = seat.Position
        driveProgressAt = os.clock()
        prevLoopClk = os.clock()
        stuckSince = nil

        local function measureCorridor(originPos, dirUnit, rUnit, maxDist, halfWidth)
            local hw = halfWidth or 3.6
            local minD, leftD, rightD = maxDist, maxDist, maxDist
            for _, hOff in ipairs({ 1.15, 2.25 }) do
                local eyeBase = originPos + Vector3.new(0, hOff, 0)
                for _, lat in ipairs({ -hw, 0, hw }) do
                    -- Use solid world geometry (roadRayParams) so already-noclipped minor props do not pin lot exits
                    local h = Workspace:Raycast(eyeBase + rUnit * lat, dirUnit * maxDist, roadRayParams)
                    if isWallHit(h) then
                        if h.Distance < minD then minD = h.Distance end
                        if lat < 0 and h.Distance < leftD then leftD = h.Distance end
                        if lat > 0 and h.Distance < rightD then rightD = h.Distance end
                    end
                end
            end
            return minD, leftD, rightD
        end

        local function executeCalculatedReverseTurn(goalRefPos)
            if not (seat and seat.Parent and hum and hum.SeatPart == seat) then return end
            vehNoclip.update()
            local f0 = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            local r0 = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
            if f0.Magnitude < 0.05 or r0.Magnitude < 0.05 then return end
            f0 = f0.Unit; r0 = r0.Unit

            local eye0 = seat.Position + Vector3.new(0, 1.8, 0)
            local function rayClear(dirV, maxD)
                local h = raycastWall(eye0, dirV * maxD)
                return isWallHit(h) and h.Distance or maxD
            end
            local frontMin = measureCorridor(seat.Position, f0, r0, 16, 3.0)
            local rearMin = measureCorridor(seat.Position, -f0, r0, 18, 2.8)
            local fwdLeftClr = rayClear((f0 * math.cos(-0.55) + r0 * math.sin(-0.55)).Unit, 18)
            local fwdRightClr = rayClear((f0 * math.cos(0.55) + r0 * math.sin(0.55)).Unit, 18)
            local rearLeftClr = rayClear((-f0 * math.cos(-0.42) + r0 * math.sin(-0.42)).Unit, 15)
            local rearRightClr = rayClear((-f0 * math.cos(0.42) + r0 * math.sin(0.42)).Unit, 15)

            local toGoalNow = Vector3.new(goalRefPos.X - seat.Position.X, 0, goalRefPos.Z - seat.Position.Z)
            local wantNoseRight = (toGoalNow.Magnitude > 0.5) and (toGoalNow.Unit:Dot(r0) >= 0) or (hazardSteer >= 0)
            if frontMin < 9 and math.abs(fwdRightClr - fwdLeftClr) > 2.5 then
                wantNoseRight = fwdRightClr > fwdLeftClr
            end

            -- Choose two-way escape: reverse-turn if rear has room & front is tighter; otherwise forward-turn so rear wall never traps us
            local useForwardEscape = (rearMin < 4.0) or (frontMin >= 11.0 and rearMin < frontMin + 2.0)
            local startPos = seat.Position
            if not useForwardEscape then
                -- Reversing with A (left) swings the front nose right; D swings nose left
                local revSteerLeft = wantNoseRight
                if revSteerLeft and rearLeftClr < 4.5 and rearRightClr > 6.0 then
                    revSteerLeft = false
                elseif (not revSteerLeft) and rearRightClr < 4.5 and rearLeftClr > 6.0 then
                    revSteerLeft = true
                end
                local revDeadline = os.clock() + 1.35
                while os.clock() < revDeadline and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum.SeatPart == seat do
                    local cf = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                    local cr = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                    if cf.Magnitude > 0.05 and cr.Magnitude > 0.05 then
                        cf = cf.Unit; cr = cr.Unit
                        local curRear = measureCorridor(seat.Position, -cf, cr, 8, 2.8)
                        if curRear < 2.2 or (seat.Position - startPos).Magnitude >= 14.0 then break end
                        local curFront = measureCorridor(seat.Position, cf, cr, 14, 3.6)
                        local aligned = (toGoalNow.Magnitude < 0.5) or (cf:Dot(toGoalNow.Unit) > 0.45)
                        if curFront >= 12.0 and aligned and (seat.Position - startPos).Magnitude >= 3.5 then
                            break
                        end
                    end
                    setDriveKeys(false, true, revSteerLeft, not revSteerLeft)
                    RunService.Heartbeat:Wait()
                end
            else
                -- Forward-turn escape toward clearest forward angle (when rear is blocked or front is open)
                local fwdSteerRight = (math.abs(fwdRightClr - fwdLeftClr) > 2.0) and (fwdRightClr > fwdLeftClr) or wantNoseRight
                local fwdDeadline = os.clock() + 1.15
                while os.clock() < fwdDeadline and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum.SeatPart == seat do
                    local cf = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                    local cr = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                    if cf.Magnitude > 0.05 and cr.Magnitude > 0.05 then
                        cf = cf.Unit; cr = cr.Unit
                        local curFront = measureCorridor(seat.Position, cf, cr, 8, 2.9)
                        if curFront < 2.2 or (seat.Position - startPos).Magnitude >= 14.0 then break end
                        local aligned = (toGoalNow.Magnitude < 0.5) or (cf:Dot(toGoalNow.Unit) > 0.55)
                        if curFront >= 14.0 and aligned and (seat.Position - startPos).Magnitude >= 3.5 then
                            break
                        end
                    end
                    setDriveKeys(true, false, not fwdSteerRight, fwdSteerRight)
                    RunService.Heartbeat:Wait()
                end
            end
            setDriveKeys(false, false, false, false)
            vehNoclip.update(true)
            seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
            seat.AssemblyAngularVelocity = Vector3.zero
        end

        -- Pre-launch check: align only if actually boxed-in on a tight lot, avoiding unneeded stops in open lots
        do
            local fInit = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            local rInit = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
            if fInit.Magnitude > 0.05 and rInit.Magnitude > 0.05 then
                local initGoal = routePoints[1] or targetPos
                local toInit = Vector3.new(initGoal.X - seat.Position.X, 0, initGoal.Z - seat.Position.Z)
                local initDot = (toInit.Magnitude > 1.0) and fInit.Unit:Dot(toInit.Unit) or 1
                local shortTripDist = (Vector2.new(targetPos.X - seat.Position.X, targetPos.Z - seat.Position.Z)).Magnitude
                if initDot < 0.05 then
                    local fClr = measureCorridor(seat.Position, fInit.Unit, rInit.Unit, 11, 3.6)
                    local rClr = measureCorridor(seat.Position, -fInit.Unit, rInit.Unit, 10, 2.8)
                    if fClr < 6.5 or (shortTripDist <= 165 and initDot < -0.50 and rClr >= 6.0 and fClr < 11.0) then
                        executeCalculatedReverseTurn(initGoal)
                        refreshRoadFilter(true)
                        buildRealtimeRoute(seat.Position, targetPos, false)
                        driveProgressPos = seat.Position
                        driveProgressAt = os.clock()
                    end
                end
            end
        end

        local unhealthySince, driverLost, vehBroken, vehNoFuel = nil, false, false, false
        local storedInstant = false
        while K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()
            and hum and hum.SeatPart == seat and Workspace:FindFirstChild(vehName) and os.clock() < deadline do
            K.TouchProgress()
            vehNoclip.update()
            if K.IsVehicleInWater(veh, seat) then fellInWater = true; break end
            local scrNow = veh:FindFirstChild("Scripts")
            local brkNow = scrNow and scrNow:FindFirstChild("Broken")
            if brkNow and brkNow:IsA("BoolValue") and brkNow.Value == true then vehBroken = true; break end
            local rawFuel = tonumber(veh:GetAttribute("Fuel"))
            if (rawFuel and rawFuel <= 0) or getVehicleFuelPct(veh, 100) <= 0 then
                vehNoFuel = true
                break
            end
            if not isVehicleControlsHealthy(veh, seat) then
                unhealthySince = unhealthySince or os.clock()
                if (os.clock() - unhealthySince) > 0.55 then driverLost = true; break end
            else
                unhealthySince = nil
            end
            if veh:GetAttribute("DriveLocked") == true then
                setDriveKeys(false, false, false, false)
                stuckSince = nil
                RunService.Heartbeat:Wait()
                continue
            end

            local nowClk = os.clock()
            local dt = math.clamp(nowClk - prevLoopClk, 0.005, 0.15)
            prevLoopClk = nowClk

            local pos = seat.Position
            local wantAutoStore = type(opts) == "table" and opts.autoStore == true
            if wantAutoStore and not (storeModel and storeModel.Parent) then
                storeModel = findNearestSpawnerByPrefix("Store", targetPos, 250)
                if storeModel then
                    local ip = storeModel:FindFirstChild("InteractionPart")
                    targetPos = ip and ip.Position or storeModel:GetPivot().Position
                    if #routePoints > 0 then routePoints[#routePoints] = targetPos end
                end
            end

            local toGoalVec = Vector3.new(targetPos.X - pos.X, 0, targetPos.Z - pos.Z)
            local distXZ = toGoalVec.Magnitude
            local dist3D = (targetPos - pos).Magnitude
            if distXZ < minDistSeen then minDistSeen = distXZ end
            K.state.travelInfo = string.format(storeModel and "กำลังขับรถไปจุดเก็บรถ (%.0f studs)" or "กำลังขับรถไปจุดหมาย (%.0f studs)", distXZ)

            -- Anti-fall-through-map guard: if ground below car is not streamed in yet, freeze & load chunk
            if distXZ > stopRadius then
                local groundBelow = Workspace:Raycast(pos + Vector3.new(0, 4, 0), Vector3.new(0, -34, 0), groundRayParams)
                if not groundBelow then
                    setDriveKeys(false, false, false, false)
        K.ReleaseVehicleNoclip()
                    local wasAnchored = seat.Anchored
                    seat.Anchored = true
                    seat.AssemblyLinearVelocity = Vector3.zero
                    seat.AssemblyAngularVelocity = Vector3.zero
                    K.state.travelInfo = "กำลังรอโหลดแมพใต้รถ..."
                    pcall(function() LocalPlayer:RequestStreamAroundAsync(pos, 2) end)
                    local streamDeadline = os.clock() + 2.2
                    repeat
                        RunService.Heartbeat:Wait()
                        groundBelow = Workspace:Raycast(pos + Vector3.new(0, 6, 0), Vector3.new(0, -36, 0), groundRayParams)
                    until groundBelow or os.clock() >= streamDeadline
                        or not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum and hum.SeatPart == seat)
                    if groundBelow and pos.Y < (groundBelow.Position.Y + 0.5) and veh and veh.Parent then
                        pcall(function()
                            veh:PivotTo(veh:GetPivot() + Vector3.new(0, (groundBelow.Position.Y + 3.0) - pos.Y, 0))
                        end)
                        pos = seat.Position
                    end
                    seat.Anchored = wasAnchored
                    seat.AssemblyLinearVelocity = Vector3.zero
                    seat.AssemblyAngularVelocity = Vector3.zero
                    stuckSince = nil
                end
            end

            -- Instant store as soon as we enter Store range (<= 17.4 studs 3D / 17.0 XZ)
            if storeModel and (dist3D <= 17.4 or distXZ <= 17.0) then
                if (nowClk - lastStoreTryAt) >= 0.05 then
                    lastStoreTryAt = nowClk
                    if VehicleGarageAction then
                        pcall(function() VehicleGarageAction:FireServer("store", storeModel) end)
                    end
                end
                if not Workspace:FindFirstChild(vehName) then
                    storedInstant = true
                    break
                end
                -- Inside store zone: halt smoothly and precisely so we never overshoot the store trigger
                if distXZ <= math.max(stopRadius, 12.5) then
                    setDriveKeys(false, false, false, false)
        K.ReleaseVehicleNoclip()
                    seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
                    seat.AssemblyAngularVelocity = Vector3.zero
                    local fastStoreWait = os.clock() + 0.18
                    while os.clock() < fastStoreWait and Workspace:FindFirstChild(vehName) do
                        RunService.Heartbeat:Wait()
                    end
                    if not Workspace:FindFirstChild(vehName) then
                        storedInstant = true
                        break
                    end
                end
            end

            local horizVel = Vector3.new(seat.AssemblyLinearVelocity.X, 0, seat.AssemblyLinearVelocity.Z)
            local speed = horizVel.Magnitude
            local toGoalUnit = (distXZ > 0.05) and (toGoalVec / distXZ) or Vector3.new(0, 0, 1)
            local vTowards = horizVel:Dot(toGoalUnit)

            if keyState.S and prevHorizSpeed > 15 and speed < prevHorizSpeed then
                local instDecel = (prevHorizSpeed - speed) / dt
                if instDecel > 12 and instDecel < 260 then
                    estBrakeDecel = math.clamp(estBrakeDecel * 0.72 + instDecel * 0.28, 45, 165)
                end
            end
            prevHorizSpeed = speed

            if distXZ <= stopRadius then
                setDriveKeys(false, false, false, false)
        K.ReleaseVehicleNoclip()
                seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
                seat.AssemblyAngularVelocity = Vector3.zero
                break
            end

            -- Precision stopping curve: slow smoothly ONLY on final approach (<= 65 studs or within real braking dist <= 185)
            local safeDecel = math.min(estBrakeDecel * 0.90, 82)
            local effectiveV = math.max(0, vTowards)
            local brakeTriggerDist = math.min(185, (effectiveV * effectiveV) / (2 * safeDecel) + effectiveV * 0.12 + 4.5)
            local inBrakeZone = (distXZ <= brakeTriggerDist) or (distXZ <= 20)

            if inBrakeZone and speed > 0.3 then
                local remainToPark = math.max(0, distXZ - math.max(1.5, stopRadius * 0.45))
                local minApproach = (distXZ <= 10) and 0 or 5
                local vTarget = math.clamp(math.sqrt(2 * safeDecel * remainToPark), minApproach, 190)
                if distXZ <= 55 and effectiveV > (vTarget + 1.5) then
                    local blend = (distXZ <= 22) and 0.30 or 0.55
                    local capped = vTarget + (effectiveV - vTarget) * blend
                    local clampedVel = toGoalUnit * math.min(speed, capped)
                    seat.AssemblyLinearVelocity = Vector3.new(clampedVel.X, seat.AssemblyLinearVelocity.Y, clampedVel.Z)
                    horizVel = Vector3.new(clampedVel.X, 0, clampedVel.Z)
                    speed = horizVel.Magnitude
                    vTowards = horizVel:Dot(toGoalUnit)
                    effectiveV = math.max(0, vTowards)
                end
            end

            -- Anti-overshoot clamp: if we passed the closest point while close, stop dead and realign
            if minDistSeen < 22 and distXZ > (minDistSeen + 1.2) and speed > 2.5 then
                setDriveKeys(false, false, false, false)
        K.ReleaseVehicleNoclip()
                seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
                seat.AssemblyAngularVelocity = Vector3.zero
                minDistSeen = (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude
            end

            -- Recompute custom realtime route only if the vehicle drifted > 36 studs off-route
            if distXZ > 32 and #routePoints >= 2 and (nowClk - lastRouteAt) >= 1.8 then
                local posXZCheck = Vector2.new(pos.X, pos.Z)
                local minSegDist = math.huge
                for sIdx = math.max(1, wpIdx - 1), math.min(#routePoints - 1, wpIdx + 4) do
                    local aXZ = Vector2.new(routePoints[sIdx].X, routePoints[sIdx].Z)
                    local bXZ = Vector2.new(routePoints[sIdx + 1].X, routePoints[sIdx + 1].Z)
                    local ab = bXZ - aXZ
                    local abLenSq = ab:Dot(ab)
                    local t = (abLenSq > 0.01) and math.clamp((posXZCheck - aXZ):Dot(ab) / abLenSq, 0, 1) or 0
                    local d = (posXZCheck - (aXZ + ab * t)).Magnitude
                    if d < minSegDist then minSegDist = d end
                end
                if minSegDist > 36 then
                    buildRealtimeRoute(pos, targetPos, routeLockedPathfind)
                end
            end

            local nextWp, turnBrake = targetPos, false
            if distXZ > 24 and #routePoints >= 2 then
                -- Project current position onto nearby polyline segments for road-hugging Pure-Pursuit
                local bestSeg, bestProjXZ, bestProjDist = wpIdx, Vector2.new(pos.X, pos.Z), math.huge
                local scanEnd = math.min(#routePoints - 1, wpIdx + 4)
                local posXZ = Vector2.new(pos.X, pos.Z)
                for sIdx = math.max(1, wpIdx - 1), scanEnd do
                    local aXZ = Vector2.new(routePoints[sIdx].X, routePoints[sIdx].Z)
                    local bXZ = Vector2.new(routePoints[sIdx + 1].X, routePoints[sIdx + 1].Z)
                    local ab = bXZ - aXZ
                    local abLenSq = ab:Dot(ab)
                    local t = (abLenSq > 0.01) and math.clamp((posXZ - aXZ):Dot(ab) / abLenSq, 0, 1) or 0
                    local proj = aXZ + ab * t
                    local d = (posXZ - proj).Magnitude
                    if d < bestProjDist then
                        bestProjDist = d
                        bestSeg = sIdx
                        bestProjXZ = proj
                    end
                end
                wpIdx = bestSeg

                -- High-speed lookahead along road centerline; tightens smoothly right before real intersections
                local lookahead = math.clamp(speed * 0.30 + 10, 10, 48)
                local cornerDist = math.huge
                local cornerDot = 1
                if bestSeg < #routePoints - 1 then
                    local pCorner = Vector2.new(routePoints[bestSeg + 1].X, routePoints[bestSeg + 1].Z)
                    cornerDist = (pCorner - bestProjXZ).Magnitude
                    local segA = pCorner - Vector2.new(routePoints[bestSeg].X, routePoints[bestSeg].Z)
                    local segB = Vector2.new(routePoints[bestSeg + 2].X, routePoints[bestSeg + 2].Z) - pCorner
                    if segA.Magnitude > 1 and segB.Magnitude > 1 then
                        cornerDot = segA.Unit:Dot(segB.Unit)
                        if cornerDot < 0.72 and cornerDist < 48 then
                            lookahead = math.min(lookahead, math.max(12, cornerDist * 0.65 + 7))
                        end
                    end
                end
                local remainL = lookahead
                local curPt = bestProjXZ
                nextWp = routePoints[#routePoints]
                for sIdx = bestSeg, #routePoints - 1 do
                    local segEnd = Vector2.new(routePoints[sIdx + 1].X, routePoints[sIdx + 1].Z)
                    local segVec = segEnd - curPt
                    local segLen = segVec.Magnitude
                    if segLen >= remainL and segLen > 0.01 then
                        local targetXZ = curPt + (segVec / segLen) * remainL
                        nextWp = Vector3.new(targetXZ.X, routePoints[sIdx + 1].Y, targetXZ.Y)
                        break
                    end
                    remainL = remainL - segLen
                    curPt = segEnd
                end

                -- Predictive intersection speed: full throttle on straights/gentle curves, brake cleanly only into tight turns
                if cornerDot < 0.88 and cornerDist < math.huge then
                    local safeCornerV = math.clamp(38 + 150 * math.max(0, cornerDot), 38, 220)
                    if speed > safeCornerV + 8 then
                        local needBrakeDist = math.max(0, (speed * speed - safeCornerV * safeCornerV) / 150) + 14
                        if cornerDist <= needBrakeDist then
                            turnBrake = true
                        end
                    end
                end
            elseif distXZ > 24 and #routePoints == 1 then
                nextWp = routePoints[1]
            end

            -- Dual-height narrow lane bumper radar (active at all speeds & distances > 5)
            if distXZ > 5 and (nowClk - lastHazardAt) >= 0.05 then
                lastHazardAt = nowClk
                hazardSteer = 0
                hazardSlow = false
                local fwdXZ = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                local rightXZ = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                if fwdXZ.Magnitude > 0.05 and rightXZ.Magnitude > 0.05 then
                    local fUnit = fwdXZ.Unit
                    local rUnit = rightXZ.Unit
                    if distXZ > 30 then
                        local aheadStreamDist = math.clamp(speed * 0.90 + 60, 70, 180)
                        requestStreamAt(pos + fUnit * aheadStreamDist, 2)
                    end
                    local probeLen = math.clamp(speed * 0.38 + 12, 12, 54)
                    local minFrontDist = probeLen + 1
                    local leftBlocked, rightBlocked = 0, 0

                    for _, hOff in ipairs(RADAR_HEIGHTS) do
                        local eyeBase = pos + Vector3.new(0, hOff, 0)
                        for _, lat in ipairs(RADAR_LATS) do
                            local hit = raycastWall(eyeBase + rUnit * lat, fUnit * probeLen)
                            if isWallHit(hit) then
                                if hit.Distance < minFrontDist then minFrontDist = hit.Distance end
                                if lat < 0 then leftBlocked = leftBlocked + 1
                                elseif lat > 0 then rightBlocked = rightBlocked + 1
                                else leftBlocked = leftBlocked + 1; rightBlocked = rightBlocked + 1 end
                            end
                        end
                    end

                    -- Predictive forward-arc sweep (zero-alloc) to detect angled walls/poles before bumper contact
                    local arcProbeLen = math.min(probeLen, 34)
                    local eyeArc = pos + Vector3.new(0, 1.65, 0)
                    for _, rad in ipairs(RADAR_ARC_RADS) do
                        local arcDir = fUnit * math.cos(rad) + rUnit * math.sin(rad)
                        local aHit = raycastWall(eyeArc, arcDir * arcProbeLen)
                        if isWallHit(aHit) then
                            if aHit.Distance < minFrontDist then minFrontDist = aHit.Distance end
                            if rad < 0 then leftBlocked = leftBlocked + 1 else rightBlocked = rightBlocked + 1 end
                        end
                    end
                    radarFrontClear = minFrontDist
                    if speed < 18 or minFrontDist < 12 then
                        radarRearClear = measureCorridor(pos, -fUnit, rUnit, 12, 2.8)
                    else
                        radarRearClear = 999
                    end

                    if minFrontDist < probeLen then
                        local eyeMid = pos + Vector3.new(0, 1.65, 0)
                        local sideLHit = raycastWall(eyeMid, -rUnit * 3.8)
                        local sideRHit = raycastWall(eyeMid, rUnit * 3.8)
                        local sideLBlocked = isWallHit(sideLHit)
                        local sideRBlocked = isWallHit(sideRHit)
                        local function fanClearance(sign)
                            local best = 0
                            for _, deg in ipairs(RADAR_FAN_DEGS) do
                                local rad = math.rad(deg * sign)
                                local d = (fUnit * math.cos(rad) + rUnit * math.sin(rad)).Unit
                                local h = raycastWall(eyeMid, d * (probeLen + 6))
                                local distClear = isWallHit(h) and h.Distance or (probeLen + 6)
                                if distClear > best then best = distClear end
                            end
                            return best
                        end
                        local clearL = fanClearance(-1)
                        local clearR = fanClearance(1)
                        if sideLBlocked and not sideRBlocked then
                            hazardSteer = 1
                        elseif sideRBlocked and not sideLBlocked then
                            hazardSteer = -1
                        elseif clearL > clearR + 1.5 then
                            hazardSteer = -1
                        elseif clearR > clearL + 1.5 then
                            hazardSteer = 1
                        else
                            hazardSteer = (leftBlocked <= rightBlocked) and -1 or 1
                        end
                        local reqStop = (speed * speed) / 185 + 6.0
                        if minFrontDist < reqStop and speed > 52 then
                            hazardSlow = true
                        elseif minFrontDist < 10 and speed > 42 then
                            hazardSlow = true
                        end
                    elseif distXZ > 35 and speed > 10 then
                        local probeDist = math.clamp(speed * 0.42, 12, 34)
                        local aheadProbePos = pos + fUnit * probeDist
                        local gAhead = Workspace:Raycast(aheadProbePos + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), groundRayParams)
                        if not gAhead then
                            requestStreamAt(aheadProbePos, 2)
                            if speed > 30 then hazardSlow = true end
                        elseif gAhead.Material == Enum.Material.Water or gAhead.Position.Y < (pos.Y - 8) then
                            local leftDir = (fUnit * math.cos(-0.45) + rUnit * math.sin(-0.45)).Unit
                            local rightDir = (fUnit * math.cos(0.45) + rUnit * math.sin(0.45)).Unit
                            local gL = Workspace:Raycast(pos + leftDir * probeDist + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), groundRayParams)
                            local gR = Workspace:Raycast(pos + rightDir * probeDist + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), groundRayParams)
                            local lOk = gL and gL.Material ~= Enum.Material.Water and gL.Position.Y >= (pos.Y - 8)
                            local rOk = gR and gR.Material ~= Enum.Material.Water and gR.Position.Y >= (pos.Y - 8)
                            if lOk and not rOk then hazardSteer = -1 elseif rOk and not lOk then hazardSteer = 1 end
                        end
                    end
                end
            end

            local toWp = Vector3.new(nextWp.X - pos.X, 0, nextWp.Z - pos.Z)
            local w, s, a, d = false, false, false, false
            if toWp.Magnitude > 0.5 then
                local dir = toWp.Unit
                local fwd = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                local right = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                if fwd.Magnitude > 0.01 and right.Magnitude > 0.01 then
                    local dotFwd = dir:Dot(fwd.Unit)
                    local dotRight = dir:Dot(right.Unit)
                    -- Angular-velocity-damped steering eliminates high-speed zig-zag oscillation
                    local yawRate = seat.AssemblyAngularVelocity.Y -- +Y = turning left, -Y = turning right
                    local predictedRight = dotRight + yawRate * ((speed > 55) and 0.14 or 0.07)
                    local steerDz = (distXZ <= 45) and 0.022 or ((speed > 70) and 0.055 or 0.040)
                    if dotFwd > -0.10 or radarRearClear < 3.5 or hazardSteer ~= 0 then
                        revLatch = false
                    elseif dotFwd < -0.42 and radarRearClear >= 5.0 and (radarFrontClear < 11.5 or (distXZ <= 155 and dotFwd < -0.58 and radarRearClear > radarFrontClear + 1.5)) then
                        revLatch = true
                    end
                    if revLatch and hazardSteer == 0 then
                        s = true
                        if dotRight > 0.04 then a = true
                        elseif dotRight < -0.04 then d = true
                        else a = true end
                    elseif dotFwd < -0.25 and hazardSteer == 0 then
                        -- Forward turning circle when room ahead exists; never pulse brake/reverse on open exits
                        if speed < 34 then
                            w = true
                        elseif speed > 40 and radarRearClear >= 4.0 then
                            s = true
                        end
                        if dotRight >= 0 then d = true else a = true end
                    else
                        if inBrakeZone then
                            local safeD = math.min(estBrakeDecel * 0.85, 68)
                            local remainToPark = math.max(0, distXZ - math.max(1.5, stopRadius * 0.45))
                            local minApp = (distXZ <= 10) and 0 or 5
                            local vTarget = math.clamp(math.sqrt(2 * safeD * remainToPark), minApp, 150)
                            -- Slow slightly when aligning at a sharp angle close to parking/Store spot
                            if distXZ <= 18 and dotFwd < 0.75 then
                                vTarget = math.min(vTarget, 18)
                            end
                            if effectiveV > (vTarget + 1.5) then s = true
                            elseif effectiveV < (vTarget - 2.0) and distXZ > stopRadius then w = true end
                        else
                            if (turnBrake and speed > 55) or (hazardSlow and speed > 55) then s = true
                            else w = not (turnBrake or hazardSlow or (math.abs(dotRight) > 0.78 and speed > 110)) end
                        end
                        if hazardSteer ~= 0 then
                            a = (hazardSteer < 0); d = (hazardSteer > 0)
                        elseif predictedRight > steerDz then d = true
                        elseif predictedRight < -steerDz then a = true end
                    end
                end
            end
            setDriveKeys(w, s, a, d)

            -- Calculated 2-way escape + obstacle-aware reroute (catches both dead-stops AND wall-reverse oscillations)
            local netMoved = (seat.Position - driveProgressPos).Magnitude
            local netStalled = distXZ > (stopRadius + 4) and (nowClk - driveProgressAt) >= 2.8 and netMoved < 4.5
            if (nowClk - driveProgressAt) >= 2.8 then
                driveProgressPos = seat.Position
                driveProgressAt = nowClk
            end
            if netStalled or seat.AssemblyLinearVelocity.Magnitude < 2.2 then
                if netStalled then
                    stuckSince = nowClk - 0.70
                elseif not stuckSince then
                    stuckSince = nowClk
                end
                if (nowClk - stuckSince) > 0.55 then
                    stuckCount = stuckCount + 1
                    executeCalculatedReverseTurn(nextWp)
                    if distXZ > 14 then
                        refreshRoadFilter()
                        buildRealtimeRoute(seat.Position, targetPos, true)
                    end
                    driveProgressPos = seat.Position
                    driveProgressAt = os.clock()
                    stuckSince = nil
                    lastHazardAt = 0
                    if stuckCount >= 5 then stuckCount = 0 end
                end
            else
                stuckSince = nil
                if speed >= 6.0 then stuckCount = 0 end
            end
            RunService.Heartbeat:Wait()
        end

        if seat and seat.Parent then
            if seat.Anchored then seat.Anchored = false end
            seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
            seat.AssemblyAngularVelocity = Vector3.zero
        end
        setDriveKeys(false, false, false, false)
        K.ReleaseVehicleNoclip()

        if vehBroken then
            if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
            return false, "BROKEN"
        end
        pcall(function()
            LocalPlayer:SetAttribute("SaimaiGpsX", nil)
            LocalPlayer:SetAttribute("SaimaiGpsZ", nil)
        end)
        if vehNoFuel then
            if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
            return false, "NO_FUEL"
        end
        if driverLost then return false, "DRIVER_LOST" end
        if fellInWater then
            if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
            return false, "IN_WATER"
        end
        if storedInstant or not Workspace:FindFirstChild(vehName) then
            return (storedInstant or minDistSeen <= 22), (storedInstant or minDistSeen <= 22) and "STORED" or "CAR_LOST"
        end

        local arrivalDist = (seat and seat.Parent) and (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude or math.huge
        if storeModel and arrivalDist <= 17.6 and VehicleGarageAction then
            pcall(function() VehicleGarageAction:FireServer("store", storeModel) end)
            local fastWait = os.clock() + 0.30
            while os.clock() < fastWait and Workspace:FindFirstChild(vehName) do RunService.Heartbeat:Wait() end
            if not Workspace:FindFirstChild(vehName) then return true, "STORED" end
        end
        if minDistSeen <= 20 and hum and hum.SeatPart ~= seat then
            if not Workspace:FindFirstChild(vehName) then return true, "STORED" end
            local sw = os.clock() + 0.25
            while os.clock() < sw and Workspace:FindFirstChild(vehName) do RunService.Heartbeat:Wait() end
            if not Workspace:FindFirstChild(vehName) then return true, "STORED" end
        end
        if arrivalDist <= math.max(stopRadius + 4, 17) then return true, "ARRIVED" end
        return false, "FAILED"
    end

    local function storeVehicleAtNearestStore(storeModel, veh, seat, storePos)
        local vehName = LocalPlayer.Name .. "sVehicle"
        if not Workspace:FindFirstChild(vehName) then return true end
        local targetPos = storePos or (storeModel and ((storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position) or storeModel:GetPivot().Position)) or FISH_STORE_POS
        if not (storeModel and storeModel.Parent) then
            storeModel = findNearestSpawnerByPrefix("Store", targetPos, 250)
        end
        if not storeModel then return false end

        for attempt = 1, 6 do
            if not (K.state.enabled and K.running and K.IsAlive()) then break end
            local curVeh = Workspace:FindFirstChild(vehName)
            if not curVeh then return true end
            local curSeat = (seat and seat.Parent) and seat or curVeh:FindFirstChildWhichIsA("VehicleSeat", true)
            if K.IsVehicleInWater(curVeh, curSeat) then
                local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                return false, "IN_WATER"
            end
            if curSeat then
                local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if hum and hum.SeatPart ~= curSeat then K.EnterAndLockVehicle(curVeh) end
                local distXZ = (Vector2.new(curSeat.Position.X - targetPos.X, curSeat.Position.Z - targetPos.Z)).Magnitude
                local dist3D = (targetPos - curSeat.Position).Magnitude
                if dist3D > 17.6 and distXZ > 17.2 then
                    K.state.travelInfo = string.format("เลยจุดเก็บรถ (%.0f studs) กำลังกลับไปเก็บ (%d/6)...", distXZ, attempt)
                    local okDrv, drvReason = driveVehicleWithGpsTo(Workspace:FindFirstChild(vehName), curSeat, targetPos, 11.5, storeModel)
                    if not okDrv and (drvReason == "IN_WATER" or drvReason == "NO_FUEL" or drvReason == "BROKEN") then
                        return false, drvReason
                    end
                end
            end
            if not Workspace:FindFirstChild(vehName) then return true end
            if VehicleGarageAction then pcall(function() VehicleGarageAction:FireServer("store", storeModel) end) end
            local deadline = os.clock() + 0.55
            while os.clock() < deadline and Workspace:FindFirstChild(vehName) do RunService.Heartbeat:Wait() end
            if not Workspace:FindFirstChild(vehName) then return true end
            task.wait(0.04)
        end

        if not Workspace:FindFirstChild(vehName) then return true end
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        if hum and hum.SeatPart then K.CleanExitAndResetControls(Workspace:FindFirstChild(vehName), hum) end
        return Workspace:FindFirstChild(vehName) == nil
    end

    function K.TravelToFishingBridgeByVehicle()
        K.state.phase = "PREP_CAR"
        K.state.lastError = ""
        local vehName = LocalPlayer.Name .. "sVehicle"
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
        local storeModel = findNearestSpawnerByPrefix("Store", fzCenter, 300)
        local storePos = (storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position)) or FISH_STORE_POS

        for travelAttempt = 1, 5 do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
            local chNow = LocalPlayer.Character
            local hrpNow = chNow and chNow:FindFirstChild("HumanoidRootPart")
            local hum = chNow and chNow:FindFirstChildOfClass("Humanoid")
            if hrpNow and (Vector2.new(hrpNow.Position.X - storePos.X, hrpNow.Position.Z - storePos.Z)).Magnitude <= 140
                and not Workspace:FindFirstChild(vehName) then
                return true
            end

            local veh = Workspace:FindFirstChild(vehName)
            local forceRespawn = (K.fish.forceRespawnNext == true)
            K.fish.forceRespawnNext = false

            if veh and hrpNow and (hrpNow.Position - veh:GetPivot().Position).Magnitude > 320 then
                -- Do not walk/warp to an abandoned car stranded mid-map; respawn at nearest Spawner/SafeZone
                forceRespawn = true
            end

            if veh and not forceRespawn and not K.IsVehicleInWater(veh) then
                local seatCheck = veh:FindFirstChildWhichIsA("VehicleSeat", true)
                local chNow = LocalPlayer.Character
                local humNow = chNow and chNow:FindFirstChildOfClass("Humanoid")
                if seatCheck and seatCheck.Occupant and humNow and seatCheck.Occupant ~= humNow then
                    forceRespawn = true
                end
            end

            if forceRespawn then
                if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
                veh = nil
            elseif veh and K.IsVehicleInWater(veh) then
                K.state.travelInfo = "พบรถตกน้ำ กำลังพาวรถใหม่..."
                if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
                veh = nil
                forceRespawn = true
            end

            if not veh then
                K.state.phase = "PREP_CAR"
                K.state.travelInfo = "กำลังเช็ครถใน Garage & Impound..."
                local curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local nearVendingHub = curHrp and (Vector2.new(curHrp.Position.X - 6549.03, curHrp.Position.Z + 331.68)).Magnitude <= 45
                local localSp = (curHrp and not nearVendingHub) and findNearestSpawnerByPrefix("Spawner", curHrp.Position, 95) or nil
                if localSp then
                    local ip = localSp:FindFirstChild("InteractionPart")
                    local spPos = (ip and ip:IsA("BasePart")) and ip.Position or localSp:GetPivot().Position
                    veh = K.SpawnVehicleByCriteria({
                        refPos = spPos,
                        fallbackPos = spPos,
                        storeRefPos = spPos,
                        forceRespawn = forceRespawn,
                        preferWalk = true,
                        maxExistingDist = 120,
                    })
                end
                if not veh then
                    veh = K.FindAndSpawnFastestVehicle(forceRespawn)
                end
            end
            if not veh then
                K.state.lastError = "ไม่พบรถที่พาวได้ (Garage/Impound)"
                task.wait(1.0)
            elseif not K.EnsureVehicleReady(veh) then
                K.fish.forceRespawnNext = true
                task.wait(0.8)
            else
                if not (K.state.enabled and K.running and not K.panicTriggered) then return false end
                K.state.phase = "DRIVE_TO_FISH"
                fz = Workspace:FindFirstChild("SaimaiFishingZone")
                fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
                storeModel = findNearestSpawnerByPrefix("Store", fzCenter, 300)
                storePos = (storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position)) or FISH_STORE_POS

                pcall(function()
                    LocalPlayer:SetAttribute("SaimaiWaypointX", storePos.X)
                    LocalPlayer:SetAttribute("SaimaiWaypointZ", storePos.Z)
                end)

                local seat = K.EnterAndLockVehicle(veh)
                if not seat then
                    K.state.lastError = "ขึ้นรถไม่สำเร็จ กำลังพาวรถใหม่..."
                    K.fish.forceRespawnNext = true
                    task.wait(0.6)
                else
                    K.state.lastError = ""
                    local carStored = false
                    for driveAttempt = 1, 4 do
                        if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                        local curHrpD = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                        local curVeh = Workspace:FindFirstChild(vehName)
                        if not curVeh then
                            if curHrpD and (Vector2.new(curHrpD.Position.X - storePos.X, curHrpD.Position.Z - storePos.Z)).Magnitude <= 140 then
                                carStored = true
                            end
                            break
                        end
                        if K.IsVehicleInWater(curVeh) then
                            local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                            if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                            break
                        end
                        if curHrpD and (curHrpD.Position - curVeh:GetPivot().Position).Magnitude > 120 then
                            break
                        end
                        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                        local curHumNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        local curSeat = (driveAttempt == 1 and curHumNow and curHumNow.SeatPart == seat) and seat or K.EnterAndLockVehicle(curVeh)
                        if not curSeat then
                            task.wait(0.4)
                        else
                            local okDrive, driveReason = driveVehicleWithGpsTo(curVeh, curSeat, storePos, 9.5, storeModel, { autoStore = true })
                            if not (K.state.enabled and K.running) then return false end
                            if not okDrive and (driveReason == "BROKEN" or driveReason == "NO_FUEL") then
                                local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                                if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                                if not K.EnsureVehicleReady(curVeh) then break end
                            elseif not okDrive and driveReason == "IN_WATER" then
                                local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                                if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                                break
                            elseif not okDrive and (driveReason == "DRIVER_LOST" or driveReason == "FAILED") then
                                local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                                if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                                if driveAttempt >= 3 then break end
                            end
                            local curHrpAfter = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                            local nearStoreCheck = curHrpAfter and (Vector2.new(curHrpAfter.Position.X - storePos.X, curHrpAfter.Position.Z - storePos.Z)).Magnitude <= 140
                            if (okDrive and driveReason == "STORED") or (not Workspace:FindFirstChild(vehName) and nearStoreCheck) then
                                carStored = true
                                break
                            end
                            local nearStoreNow = curSeat and curSeat.Parent and ((Vector2.new(curSeat.Position.X - storePos.X, curSeat.Position.Z - storePos.Z)).Magnitude <= 65)
                            if okDrive or nearStoreNow then
                                K.state.travelInfo = "กำลังเก็บรถเข้าการาจ..."
                                local okStore, storeReason = storeVehicleAtNearestStore(storeModel, curVeh, curSeat, storePos)
                                curHrpAfter = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                                nearStoreCheck = curHrpAfter and (Vector2.new(curHrpAfter.Position.X - storePos.X, curHrpAfter.Position.Z - storePos.Z)).Magnitude <= 140
                                if okStore or (not Workspace:FindFirstChild(vehName) and nearStoreCheck) then
                                    carStored = true
                                    break
                                end
                                if storeReason == "IN_WATER" then break end
                                if storeReason == "NO_FUEL" or storeReason == "BROKEN" then
                                    local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                                    if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                                    if not K.EnsureVehicleReady(curVeh) then break end
                                end
                            end
                            K.state.travelInfo = string.format("ขับ/เก็บรถลองใหม่ (%d/4)...", driveAttempt)
                            task.wait(0.3)
                        end
                    end

                    if carStored then
                        return true
                    end
                    K.fish.forceRespawnNext = true
                end
            end
        end
        return false
    end

    function K.DriveVehicleGpsTo(veh, seat, targetPos, stopRadius, storeModel, opts)
        return driveVehicleWithGpsTo(veh, seat, targetPos, stopRadius, storeModel, opts)
    end

    function K.StoreVehicleAt(storeModel, curVeh, curSeat, storePos)
        return storeVehicleAtNearestStore(storeModel, curVeh, curSeat, storePos)
    end

    function K.FindNearestStoreModel(refPos, maxDist)
        return findNearestSpawnerByPrefix("Store", refPos, maxDist)
    end

    function K.FindNearestSpawnerModel(refPos, maxDist)
        return findNearestSpawnerByPrefix("Spawner", refPos, maxDist)
    end

    function K.GetActiveOwnedCarKeys()
        local raw = LocalPlayer:GetAttribute("SaimaiCarKeys")
        if type(raw) ~= "string" or raw == "" then
            return 0, ""
        end
        local okDec, decoded = pcall(function()
            return game:GetService("HttpService"):JSONDecode(raw)
        end)
        if not okDec or type(decoded) ~= "table" then
            return 0, ""
        end
        local nowUnix = os.time()
        local ids = {}
        local keySet = {}
        local modelCounts = {}
        for _, entry in ipairs(decoded) do
            if type(entry) == "table" then
                local exp = tonumber(entry.exp) or 0
                if exp == 0 or exp > nowUnix then
                    local kid = tostring(entry.id or entry.car or #ids)
                    local mdl = tostring(entry.car or entry.model or "")
                    if not keySet[kid] then
                        keySet[kid] = true
                        table.insert(ids, kid)
                        if mdl ~= "" then
                            modelCounts[mdl] = (modelCounts[mdl] or 0) + 1
                        end
                    end
                end
            end
        end
        table.sort(ids)
        return #ids, table.concat(ids, ","), keySet, ids, modelCounts
    end

    -- Move all vehicles out of Impound into Garage (Store6 -> last car Store4) so SAIMAI TRUNK sees every car.
    function K.SyncImpoundToGarage(force)
        local ownedCount, keySig, ownedKeySet, _, ownedModelCounts = K.GetActiveOwnedCarKeys()
        if K.state.lastCarKeySig ~= nil and K.state.lastCarKeySig ~= keySig then
            K.state.impoundSynced = false
            K.state.impoundCooldownUntil = 0
        end
        if not force and K.state.impoundSynced == true then return true end
        if not force and os.clock() < (K.state.impoundCooldownUntil or 0) then return true end
        if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end

        if ownedCount == 0 then
            K.state.lastCarKeySig = keySig
            K.state.impoundSynced = true
            return true
        end

        local function extractCarKeyId(raw)
            local s = tostring(raw or "")
            if s == "" then return "" end
            return s:match("#([^#]+)$") or s
        end

        local function allOwnedKeysPresent(foundSet, foundModelCounts)
            if not (type(ownedKeySet) == "table" and next(ownedKeySet) ~= nil) then return false end
            local allKeys = true
            for kid in pairs(ownedKeySet) do
                if not foundSet[kid] then
                    allKeys = false
                    break
                end
            end
            if allKeys then return true end
            if type(foundModelCounts) == "table" and type(ownedModelCounts) == "table" and next(ownedModelCounts) ~= nil then
                for mdl, needCnt in pairs(ownedModelCounts) do
                    if (foundModelCounts[mdl] or 0) < needCnt then
                        return false
                    end
                end
                return true
            end
            return false
        end

        local vehName = LocalPlayer.Name .. "sVehicle"
        local liveVehPre = Workspace:FindFirstChild(vehName)
        local foundKeySet = {}
        local foundModelCounts = {}
        if liveVehPre and not K.IsVehicleInWater(liveVehPre) then
            local liveId = extractCarKeyId(liveVehPre:GetAttribute("CarKeyId") or liveVehPre:GetAttribute("SpawnId") or liveVehPre:GetAttribute("Slot") or liveVehPre:GetAttribute("Id") or "")
            if liveId ~= "" then foundKeySet[liveId] = true end
            local liveModel = tostring(liveVehPre:GetAttribute("VehicleModel") or liveVehPre:GetAttribute("Model") or "")
            if liveModel ~= "" then
                foundModelCounts[liveModel] = (foundModelCounts[liveModel] or 0) + 1
            end
        end

        local hrpPre = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local localImpound = hrpPre and findNearestSpawnerByPrefix("Impound", hrpPre.Position, 350) or nil

        -- Fast KeyID verification: if there is NO Impound nearby (e.g. at fishing zone), check via SAIMAI TRUNK (or Spawner); if Impound IS nearby, go check Impound directly.
        if not force and hrpPre and not localImpound then
            -- 1) Check SAIMAI_Cabinet (SAIMAI TRUNK) by KeyID (handles "Model#KeyId" slot format)
            local cab, cabWithPrompt = nil, nil
            local cabDist, cabPromptDist = math.huge, math.huge
            for _, obj in ipairs(Workspace:GetChildren()) do
                if obj.Name == "SAIMAI_Cabinet" then
                    local ppObj = obj:FindFirstChildWhichIsA("ProximityPrompt", true)
                    local p = (ppObj and ppObj.Parent and (ppObj.Parent:IsA("Attachment") and ppObj.Parent.WorldPosition or (ppObj.Parent:IsA("BasePart") and ppObj.Parent.Position)))
                        or (obj:IsA("Model") and obj:GetPivot().Position)
                        or (obj:IsA("BasePart") and obj.Position or nil)
                    if p then
                        local d = (p - hrpPre.Position).Magnitude
                        if ppObj and d < cabPromptDist then
                            cabPromptDist = d
                            cabWithPrompt = obj
                        elseif d < cabDist then
                            cabDist = d
                            cab = obj
                        end
                    end
                end
            end
            if cabWithPrompt then
                cab = cabWithPrompt
                cabDist = cabPromptDist
            end
            local vtRemote = ReplicatedStorage:FindFirstChild("VehicleTrunk")
            local vtUpdate = ReplicatedStorage:FindFirstChild("VehicleTrunkUpdate")
            if cab and cabDist <= 250 and vtRemote and vtRemote:IsA("RemoteFunction") then
                local pp = cab:FindFirstChildWhichIsA("ProximityPrompt", true)
                local cPos = (pp and pp.Parent and (pp.Parent:IsA("Attachment") and pp.Parent.WorldPosition or (pp.Parent:IsA("BasePart") and pp.Parent.Position))) or cab:GetPivot().Position
                if cabDist > 8 then
                    K.WalkAndSprintTo(cPos, 5.5)
                    pp = cab:FindFirstChildWhichIsA("ProximityPrompt", true) or pp
                end
                local receivedCars = nil
                local conn = nil
                if vtUpdate and vtUpdate:IsA("RemoteEvent") then
                    conn = vtUpdate.OnClientEvent:Connect(function(payload)
                        if type(payload) == "table" and payload.kind == "cabinetPicker" and type(payload.cars) == "table" then
                            receivedCars = payload.cars
                        end
                    end)
                end
                if pp then
                    safeFirePrompt(pp, false)
                    local tEnd = os.clock() + 2.5
                    local retried = false
                    while os.clock() < tEnd and not receivedCars and K.state.enabled and K.running do
                        if not retried and os.clock() > (tEnd - 1.7) then
                            retried = true
                            safeFirePrompt(pp, true)
                        end
                        task.wait(0.06)
                    end
                end
                if conn then pcall(function() conn:Disconnect() end) end
                if not receivedCars then
                    local okList, listRes = safeInvoke(vtRemote, 4, "listGarage", cab)
                    if okList and type(listRes) == "table" and listRes.ok and type(listRes.cars) == "table" then
                        receivedCars = listRes.cars
                    end
                end
                if K.CloseSaimaiTrunkGui then
                    K.CloseSaimaiTrunkGui(vtRemote)
                else
                    pcall(function() vtRemote:InvokeServer("close") end)
                end

                if type(receivedCars) == "table" then
                    for _, car in ipairs(receivedCars) do
                        local rawSlot = car.slot or car.id or car.spawnId or ""
                        local cid = extractCarKeyId(rawSlot)
                        if cid ~= "" then foundKeySet[cid] = true end
                        local cModel = tostring(car.model or car.label or "")
                        if cModel ~= "" then
                            foundModelCounts[cModel] = (foundModelCounts[cModel] or 0) + 1
                        end
                    end
                    if allOwnedKeysPresent(foundKeySet, foundModelCounts) then
                        K.state.lastCarKeySig = keySig
                        K.state.impoundSynced = true
                        return true
                    end
                end
            else
                -- 2) Fallback when no SAIMAI_Cabinet nearby: check nearest Spawner Garage by KeyID or model count
                local nearSp = findNearestSpawnerByPrefix("Spawner", hrpPre.Position, 220)
                if nearSp then
                    local gGui = openSpawnerMenu(nearSp, "Vehicle Spawner", true)
                    if gGui then
                        local gEntries = readSpawnerEntries(gGui, nearSp, "Vehicle Spawner", "garage")
                        closeGarageMenu(gGui)
                        for _, ge in ipairs(gEntries) do
                            local gid = extractCarKeyId(ge.spawnId or "")
                            if gid ~= "" then foundKeySet[gid] = true end
                            local gModel = tostring(ge.name or "")
                            if gModel ~= "" then
                                foundModelCounts[gModel] = (foundModelCounts[gModel] or 0) + 1
                            end
                        end
                        if allOwnedKeysPresent(foundKeySet, foundModelCounts) then
                            K.state.lastCarKeySig = keySig
                            K.state.impoundSynced = true
                            return true
                        end
                    end
                end
            end
        end

        local impTarget = (localImpound and localImpound:GetPivot().Position or SAFEZONE_IMPOUND_POS) + Vector3.new(0, 3, 0)

        -- Helper to drive an existing/spawned car directly to Store6 (near Impound) without warping
        local function driveCarToStore6(curVeh)
            if not (curVeh and curVeh.Parent and not K.IsVehicleInWater(curVeh)) then return false end
            if not K.EnsureVehicleReady(curVeh) then return false end
            local store6 = findNearestSpawnerByPrefix("Store", SAFEZONE_STORE6_POS, 250)
            local s6Pos = (store6 and ((store6:FindFirstChild("InteractionPart") and store6.InteractionPart.Position) or store6:GetPivot().Position)) or SAFEZONE_STORE6_POS
            local seat = K.EnterAndLockVehicle(curVeh)
            if not seat then return false end
            local okD, reason = driveVehicleWithGpsTo(curVeh, seat, s6Pos, 9.5, store6, { autoStore = true })
            if (okD and reason == "STORED") or not Workspace:FindFirstChild(vehName) then
                return true
            end
            if okD then
                return storeVehicleAtNearestStore(store6, curVeh, seat, s6Pos) or not Workspace:FindFirstChild(vehName)
            end
            return false
        end

        -- 1. If a car is already spawned out in the world, drive/store it (to Store6 if far from Impound, or nearest Store)
        local liveVeh = Workspace:FindFirstChild(vehName)
        if liveVeh and not K.IsVehicleInWater(liveVeh) then
            K.state.travelInfo = "กำลังขับรถเดิมไปเก็บเข้า Garage ก่อนเช็ค Impound..."
            if (liveVeh:GetPivot().Position - SAFEZONE_IMPOUND_POS).Magnitude > 140 then
                if not driveCarToStore6(liveVeh) and Workspace:FindFirstChild(vehName) then
                    local preStore = findNearestSpawnerByPrefix("Store", liveVeh:GetPivot().Position, 350)
                        or findNearestSpawnerByPrefix("Store", FISH_STORE_POS, 300)
                        or findNearestSpawnerByPrefix("Store", SAFEZONE_HUB_POS, 300)
                    local preSeat = liveVeh:FindFirstChildWhichIsA("VehicleSeat", true)
                    local prePos = preStore and ((preStore:FindFirstChild("InteractionPart") and preStore.InteractionPart.Position) or preStore:GetPivot().Position) or FISH_STORE_POS
                    storeVehicleAtNearestStore(preStore, liveVeh, preSeat, prePos)
                end
            else
                local preStore = findNearestSpawnerByPrefix("Store", liveVeh:GetPivot().Position, 350)
                    or findNearestSpawnerByPrefix("Store", SAFEZONE_STORE6_POS, 300)
                local preSeat = liveVeh:FindFirstChildWhichIsA("VehicleSeat", true)
                local prePos = preStore and ((preStore:FindFirstChild("InteractionPart") and preStore.InteractionPart.Position) or preStore:GetPivot().Position) or SAFEZONE_STORE6_POS
                storeVehicleAtNearestStore(preStore, liveVeh, preSeat, prePos)
            end
        end

        local bankImp = K.GetBank and K.GetBank(true) or 0
        if bankImp < 1000 then
            K.state.lastCarKeySig = keySig
            K.state.impoundCooldownUntil = os.clock() + 45
            if K.SetNoMoneyCooldown then K.SetNoMoneyCooldown("impound", 1000, 45) end
            return true
        end

        K.state.phase = "PREP_CAR"
        K.state.travelInfo = "กำลังเดินทางไปตรวจสอบรถใน Impound (ไม่วาป)..."

        -- 2. Reach Impound5 without any teleport/warp: if >220 studs away and a Garage car exists at a nearby Spawner, drive it to Store6 first
        local hrpCur = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if hrpCur and (hrpCur.Position - SAFEZONE_IMPOUND_POS).Magnitude > 220 then
            local nearSp = findNearestSpawnerByPrefix("Spawner", hrpCur.Position, 240)
            if nearSp then
                local gGui = openSpawnerMenu(nearSp, "Vehicle Spawner", true)
                if gGui then
                    local gEntries = readSpawnerEntries(gGui, nearSp, "Vehicle Spawner", "garage")
                    table.sort(gEntries, function(a, b) return (a.speed or 0) > (b.speed or 0) end)
                    local picked = nil
                    for _, ge in ipairs(gEntries) do
                        if ge.interactable then picked = ge break end
                    end
                    if picked then
                        K.state.travelInfo = string.format("พาวรถ %s ขับไปเช็ค Impound...", tostring(picked.name))
                        local gVeh = spawnFromOpenGui(gGui, picked, Workspace:FindFirstChild(vehName))
                        if gVeh then driveCarToStore6(gVeh) end
                    else
                        closeGarageMenu(gGui)
                    end
                end
            end
        end

        local hrpImpWalk = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local nearVendImp = hrpImpWalk and (Vector2.new(hrpImpWalk.Position.X - 6549.03, hrpImpWalk.Position.Z + 331.68)).Magnitude <= 45
        if nearVendImp or not walkAlongRoadNoWarp(impTarget, 7.5) then
            if not moveNearTarget(impTarget, 7.5, { requireEnabled = true, arriveRadius = 7.5 }) then
                return false
            end
        end

        local triedIds = {}
        local movedAny = false
        local failedOrUnpullable = false
        for _ = 1, 16 do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
            local sp, guiName, src = ensureSpawnerNear("impound", SAFEZONE_IMPOUND_POS, SAFEZONE_IMPOUND_POS, true)
            if not sp then failedOrUnpullable = true break end
            local gui = openSpawnerMenu(sp, guiName, true)
            if not gui then failedOrUnpullable = true break end
            local entries = readSpawnerEntries(gui, sp, guiName, src)
            local candidates = {}
            local hasUnpullable = false
            for _, e in ipairs(entries) do
                local key = tostring(e.spawnId or e.name)
                if not triedIds[key] then
                    if e.interactable then
                        table.insert(candidates, e)
                    else
                        hasUnpullable = true
                    end
                end
            end

            if #candidates == 0 then
                closeGarageMenu(gui)
                if hasUnpullable then failedOrUnpullable = true end
                break
            end

            local pick = candidates[1]
            local key = tostring(pick.spawnId or pick.name)
            triedIds[key] = true
            local isLastImpound = (#candidates == 1)
            K.state.travelInfo = string.format("ย้ายรถ %s จาก Impound เข้า Garage (เหลือ %d คัน)...", tostring(pick.name), #candidates)
            local oldVeh = Workspace:FindFirstChild(vehName)
            local veh = spawnFromOpenGui(gui, pick, oldVeh)
            if veh and K.EnsureVehicleReady(veh) then
                movedAny = true
                local destPos = isLastImpound and FISH_STORE_POS or SAFEZONE_STORE6_POS
                local destStore = findNearestSpawnerByPrefix("Store", destPos, 300)
                if destStore then
                    local ip = destStore:FindFirstChild("InteractionPart")
                    destPos = (ip and ip:IsA("BasePart")) and ip.Position or destStore:GetPivot().Position
                end
                local stored = false
                for _ = 1, 3 do
                    if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then break end
                    local hrpD = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    local curVeh = Workspace:FindFirstChild(vehName)
                    if not curVeh then
                        if hrpD and (Vector2.new(hrpD.Position.X - destPos.X, hrpD.Position.Z - destPos.Z)).Magnitude <= 140 then
                            stored = true
                        end
                        break
                    end
                    local seat = K.EnterAndLockVehicle(curVeh)
                    if seat then
                        local okD, reason = driveVehicleWithGpsTo(curVeh, seat, destPos, 9.5, destStore, { autoStore = true })
                        hrpD = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                        local nearDest = hrpD and (Vector2.new(hrpD.Position.X - destPos.X, hrpD.Position.Z - destPos.Z)).Magnitude <= 140
                        if (okD and reason == "STORED") or (not Workspace:FindFirstChild(vehName) and nearDest) then
                            stored = true
                            break
                        end
                        if okD then
                            local okS = storeVehicleAtNearestStore(destStore, curVeh, seat, destPos)
                            hrpD = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                            nearDest = hrpD and (Vector2.new(hrpD.Position.X - destPos.X, hrpD.Position.Z - destPos.Z)).Magnitude <= 140
                            if okS or (not Workspace:FindFirstChild(vehName) and nearDest) then
                                stored = true
                                break
                            end
                        elseif reason == "BROKEN" or reason == "NO_FUEL" then
                            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                            if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                            if not K.EnsureVehicleReady(curVeh) then break end
                        end
                    end
                    task.wait(0.25)
                end
                if not stored and Workspace:FindFirstChild(vehName) then
                    failedOrUnpullable = true
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.SeatPart then K.CleanExitAndResetControls(Workspace:FindFirstChild(vehName), hum) end
                end
                if isLastImpound or failedOrUnpullable then
                    break
                end
                local bankRem = K.GetBank and K.GetBank(true) or 0
                if bankRem < 1000 then
                    failedOrUnpullable = true
                    break
                end
                if not walkAlongRoadNoWarp(impTarget, 7.5) then
                    moveNearTarget(impTarget, 7.5, { requireEnabled = true, arriveRadius = 7.5 })
                end
            else
                failedOrUnpullable = true
                local curV = Workspace:FindFirstChild(vehName)
                local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if curV and hum and hum.SeatPart then
                    K.CleanExitAndResetControls(curV, hum)
                end
                break
            end
        end

        K.state.lastCarKeySig = keySig
        if failedOrUnpullable then
            K.state.impoundCooldownUntil = os.clock() + 90
        else
            K.state.impoundCooldownUntil = 0
            K.state.impoundSynced = true
        end
        if movedAny then
            K.Notify("Garage Sync", "ย้ายรถจาก Impound เข้า Garage ครบเรียบร้อย")
        end
        return true
    end

    function K.ComputeCustomRoadPath(fromPos, goalPos)
        return RoadRouter.computePath(fromPos, goalPos)
    end

    function K.FindClearRoadPoint(targetPos, minEdgeDist)
        return RoadRouter.findClearRoadPoint(targetPos, minEdgeDist)
    end

    function K.FindSpaciousMarketParkSpot(marketNpcPos)
        local npcPos = (typeof(marketNpcPos) == "Vector3") and marketNpcPos or Vector3.new(4687.0, 637.7, -320.8)
        local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        -- Live 360-degree clearance + exit-readiness scan when Market area is streamed nearby
        if hrp and (hrp.Position - npcPos).Magnitude <= 320 then
            local rp = RaycastParams.new()
            rp.FilterType = Enum.RaycastFilterType.Exclude
            rp.RespectCanCollide = true
            rp.IgnoreWater = true
            local ex = {}
            if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
            local myVeh = Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")
            if myVeh then table.insert(ex, myVeh) end
            rp.FilterDescendantsInstances = ex

            local exitGoalPos = MARKET_STORE_POS
            local bestSpot, bestScore = nil, math.huge
            for x = math.floor(npcPos.X - 36), math.ceil(npcPos.X + 42), 6 do
                for z = math.floor(npcPos.Z - 42), math.ceil(npcPos.Z + 12), 6 do
                    local gh = Workspace:Raycast(Vector3.new(x, 665, z), Vector3.new(0, -40, 0), rp)
                    if gh and gh.Material ~= Enum.Material.Water and gh.Normal.Y >= 0.88 and gh.Position.Y >= 632 and gh.Position.Y <= 640 then
                        local p = gh.Position
                        local minC = 999
                        for a = 0, 11 do
                            local th = (a / 12) * math.pi * 2
                            local dir = Vector3.new(math.cos(th), 0, math.sin(th))
                            for _, hh in ipairs({ 1.2, 2.4 }) do
                                local hit = Workspace:Raycast(Vector3.new(p.X, p.Y + hh, p.Z), dir * 24, rp)
                                if hit and hit.Normal.Y < 0.60 and hit.Distance < minC then
                                    minC = hit.Distance
                                end
                            end
                        end
                        if minC >= 14.0 then
                            local dNpc = (Vector2.new(p.X - npcPos.X, p.Z - npcPos.Z)).Magnitude
                            local toNpc = Vector3.new(npcPos.X - p.X, 0, npcPos.Z - p.Z)
                            local walkHit = (toNpc.Magnitude > 4.5) and Workspace:Raycast(Vector3.new(p.X, p.Y + 2.5, p.Z), toNpc.Unit * (toNpc.Magnitude - 4.0), rp) or nil
                            if not walkHit then
                                -- Check exit readiness toward Store11 / road
                                local toExit = Vector3.new(exitGoalPos.X - p.X, 0, exitGoalPos.Z - p.Z)
                                local exitHit = (toExit.Magnitude > 6) and Workspace:Raycast(Vector3.new(p.X, p.Y + 1.8, p.Z), toExit.Unit * math.min(toExit.Magnitude, 30), rp) or nil
                                local exitPenalty = (exitHit and exitHit.Normal.Y < 0.65) and 14 or 0
                                local sc = dNpc + exitPenalty - math.min(minC, 24) * 0.85
                                if sc < bestScore then
                                    bestScore = sc
                                    bestSpot = p + Vector3.new(0, 1.3, 0)
                                end
                            end
                        end
                    end
                end
            end
            if bestSpot then return bestSpot end
        end
        return MARKET_ROAD_PARK_POS
    end

    function K.GetFishDriveRefs()
        return {
            storePos = FISH_STORE_POS,
            spawnerPos = FISH_SPAWNER_POS,
            cabinetPos = FISH_CABINET_POS,
            marketSpawnerPos = MARKET_SPAWNER_POS,
            marketStorePos = MARKET_STORE_POS,
            marketParkPos = MARKET_ROAD_PARK_POS,
        }
    end
end

-- ============================================================================
-- 12. Fishing Loop, Hunger, Supplies, Selling & Death (Step 4B.1–4B.5, 4B.7)
-- ============================================================================
do
    local COKE_PRICE = 100
    local COKE_HUNGER_GAIN = (HungerConfig and HungerConfig.Food and tonumber(HungerConfig.Food.Coke)) or 15

    local function getHunger()
        local attr = (HungerConfig and HungerConfig.Attr) or "SaimaiHunger"
        return tonumber(LocalPlayer:GetAttribute(attr)) or 100
    end

    local function hasAnyFish()
        for _, id in ipairs(FISH_IDS) do
            if K.CountItem(id) > 0 then return true end
        end
        return false
    end

    local function isFishFull()
        for _, id in ipairs(FISH_IDS) do
            if K.CountItem(id) >= K.GetLimit(id) then return true end
        end
        return false
    end

    local function farmSellWithConfirm(action, arg1, arg2)
        if not (FarmSellRemote and FarmSellRemote:IsA("RemoteFunction")) then return false, "no_sell_remote" end
        local ok, res
        for _ = 1, 4 do
            RemoteGate.waitCooldown("farmSell", 0.36)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2)
            if ok and type(res) == "table" and (res.ok == true or type(res.quote) == "table") then break end
            local msg = ok and type(res) == "table" and tostring(res.msg or "") or ""
            if RemoteGate.isRateLimitedMsg(msg) then
                RemoteGate.bumpCooldown("farmSell", 0.40)
            else
                break
            end
        end
        for _ = 1, 4 do
            if not (ok and type(res) == "table" and type(res.quote) == "table" and type(res.quote.token) == "string") then
                break
            end
            local token = res.quote.token
            RemoteGate.waitCooldown("farmSell", 0.36)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2, token)
            local qmsg = ok and type(res) == "table" and tostring(res.msg or "") or ""
            if RemoteGate.isRateLimitedMsg(qmsg) then
                RemoteGate.bumpCooldown("farmSell", 0.40)
            end
        end
        return ok, res
    end

    local function getSellerSurfaceStandPos(npcModel, npcPos)
        if npcModel and npcModel.Parent then
            local okP, pv = pcall(function() return npcModel:GetPivot() end)
            if okP and typeof(pv) == "CFrame" then
                return pv.Position + pv.LookVector * 4
            end
        end
        return npcPos
    end

    local function openFarmSellFast()
        local okOpen, resOpen = false, nil
        for _ = 1, 2 do
            RemoteGate.waitCooldown("farmSell", 0.36)
            okOpen, resOpen = safeInvoke(FarmSellRemote, 6, "open")
            if okOpen and type(resOpen) == "table" and resOpen.ok then break end
            if not (okOpen and type(resOpen) == "table" and tostring(resOpen.msg or ""):find("จุดรับซื้อ")) then break end
            task.wait(0.30)
        end
        return okOpen, resOpen
    end

    local function fastWarpAndSellSurface(doSellFn)
        K.RefreshCoords()
        local npcPos = Coords.sellerPos
        local standPos = getSellerSurfaceStandPos(Coords.sellerModel, npcPos)
        local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not hrp then return false, "no_hrp" end

        if (hrp.Position - npcPos).Magnitude <= 8.5 then
            local okOpen, resOpen = openFarmSellFast()
            if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                return false, "sell_open_failed"
            end
            return doSellFn(), "sold"
        end

        local soldInHold = false
        local sellErr = nil
        local okTP, errTP = K.SafeTP(standPos, {
            requireEnabled = true,
            lookAt = npcPos,
            holdSeconds = 1.85,
            fastExit = true,
            onHold = function()
                local okOpen, resOpen = openFarmSellFast()
                if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                    sellErr = "sell_open_failed"
                    return
                end
                if doSellFn() then
                    soldInHold = true
                else
                    sellErr = sellErr or "sell_failed"
                end
            end,
        })
        if not okTP then return false, errTP or "tp_seller_failed" end
        if soldInHold then return true, "sold" end

        K.RefreshCoords()
        hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not hrp or (hrp.Position - Coords.sellerPos).Magnitude > 12.5 then
            return false, sellErr or "seller_too_far"
        end
        local okOpen, resOpen = openFarmSellFast()
        if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
            return false, sellErr or "sell_open_failed"
        end
        if doSellFn() then return true, "sold" end
        return false, sellErr or "sell_failed"
    end

    local function sellFish()
        if not hasAnyFish() and K.CountItem("Carrot") <= 0 then return true end
        return K.DriveAndSellAllTrunksAndBag()
    end

    -- ========================================================================
    -- Auto Carrot System (Walk-Only Farming + Co-Scheduled with Fishing)
    -- ========================================================================
    K.garden = {
        seq = math.max(tonumber(_duckEnv._DuckX_GardenSeq) or 1000000, 1000000),
        state = nil,
        job = nil,
        lastStateAt = 0,
        lastMsg = "",
        lastActionAt = 0,
        retryAfter = 0,
    }

    local function sendGarden(action, arg)
        if not GardenRequest then return false end
        K.garden.seq = math.max(K.garden.seq or 1000000, tonumber(_duckEnv._DuckX_GardenSeq) or 1000000) + 1
        _duckEnv._DuckX_GardenSeq = K.garden.seq
        local seq = K.garden.seq
        pcall(function()
            GardenRequest:FireServer(seq, action, arg)
        end)
        return true
    end

    local gardenPulse = Instance.new("BindableEvent")
    local function wakeGardenWaiters()
        pcall(function() gardenPulse:Fire() end)
    end

    local function waitGardenPulse(timeoutSec)
        local fired = false
        local c = gardenPulse.Event:Connect(function() fired = true end)
        local dl = os.clock() + (timeoutSec or 0.5)
        while not fired and os.clock() < dl and K.running and not K.panicTriggered and K.state.enabled do
            RunService.Heartbeat:Wait()
        end
        pcall(function() c:Disconnect() end)
    end

    if GardenEvent then
        addConn(GardenEvent.OnClientEvent:Connect(function(ev, payload)
            if ev == "state" and type(payload) == "table" then
                K.garden.state = payload
                K.garden.lastStateAt = os.clock()
                if payload.help == true and getCfg().Auto_Carrot == true then
                    task.defer(function() sendGarden("help", false) end)
                end
                wakeGardenWaiters()
            elseif ev == "job" and type(payload) == "table" then
                K.garden.job = payload
                wakeGardenWaiters()
            elseif ev == "stop" then
                if K.garden.job and (payload == nil or K.garden.job.token == payload) then
                    K.garden.job = nil
                end
                wakeGardenWaiters()
            elseif ev == "message" then
                K.garden.lastMsg = tostring(payload or "")
                wakeGardenWaiters()
            end
        end))
    end

    local function refreshGardenState(force)
        if not (GardenRequest and GardenRules) then return nil end
        local age = os.clock() - (K.garden.lastStateAt or 0)
        if force ~= "now" then
            if K.garden.state and age < (force and 0.45 or 12) then
                return K.garden.state
            end
        end
        for _ = 1, 2 do
            local sinceReq = os.clock() - (K.garden.lastStateReqAt or 0)
            if sinceReq < 0.25 then
                waitGardenPulse(0.25 - sinceReq)
            end
            local prevAt = K.garden.lastStateAt
            K.garden.lastStateReqAt = os.clock()
            sendGarden("state", nil)
            local deadline = os.clock() + 1.4
            while K.running and not K.panicTriggered and K.garden.lastStateAt == prevAt and os.clock() < deadline do
                waitGardenPulse(math.min(0.35, math.max(0.02, deadline - os.clock())))
            end
            if K.garden.lastStateAt ~= prevAt then break end
        end
        return K.garden.state
    end

    local function isGardenBlocked()
        if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then return true end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not hum or hum.Sit or hum.Health <= 0 then return true end
        if ch:GetAttribute("SaimaiRagdoll") == true then return true end
        for _, attr in ipairs({ "SaimaiDead", "SaimaiInLobby", "SaimaiInventoryOpen", "SaimaiCraftOpen", "SaimaiVendingOpen", "SaimaiAdminOpen", "SaimaiDressingOpen", "SaimaiBusy", "SaimaiCuffed" }) do
            if LocalPlayer:GetAttribute(attr) == true then return true end
        end
        return false
    end

    local function decodeLivePlot(plotModel, srvNow)
        if not (plotModel and plotModel.Parent) then return nil end
        local watered = tonumber(plotModel:GetAttribute("Watered"))
        local age = tonumber(plotModel:GetAttribute("Age"))
        local stamp = tonumber(plotModel:GetAttribute("Stamp"))
        if not (watered and age and stamp) then return nil end
        local paused = plotModel:GetAttribute("Paused")
        if not paused then
            local dt = math.max(0, (srvNow or workspace:GetServerTimeNow()) - stamp)
            age = math.min(watered * (GardenRules.dose or 120), age + dt)
        end
        return {
            n = watered,
            age = age,
            slot = tonumber(plotModel:GetAttribute("Slot")) or 0,
            fed = plotModel:GetAttribute("Fed") == true,
            mine = plotModel:GetAttribute("Owner") == LocalPlayer.UserId,
            paused = paused,
            pos = plotModel:GetAttribute("Position"),
            model = plotModel,
        }
    end

    local function getOwnedLivePlots()
        local out = {}
        local folder = Workspace:FindFirstChild("SaimaiCarrotPlots")
        if not folder then return out end
        local srvNow = workspace:GetServerTimeNow()
        for _, m in ipairs(folder:GetChildren()) do
            local d = decodeLivePlot(m, srvNow)
            if d and d.mine and typeof(d.pos) == "Vector3" then
                table.insert(out, d)
            end
        end
        return out
    end

    local function isSpotOverlappingList(pos, posList)
        if not posList then return false end
        for i = 1, #posList do
            if GardenRules.overlap(pos, posList[i]) then
                return true
            end
        end
        return false
    end

    local function snapshotLivePlotPositions(reserved)
        local list = {}
        local folder = Workspace:FindFirstChild("SaimaiCarrotPlots")
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local p = child:GetAttribute("Position")
                if typeof(p) == "Vector3" then
                    table.insert(list, p)
                end
            end
        end
        if reserved then
            for _, rp in ipairs(reserved) do
                if typeof(rp) == "Vector3" then
                    table.insert(list, rp)
                end
            end
        end
        return list
    end

    local function isSpotOverlappingAny(pos, reserved)
        local folder = Workspace:FindFirstChild("SaimaiCarrotPlots")
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local p = child:GetAttribute("Position")
                if typeof(p) == "Vector3" and GardenRules.overlap(pos, p) then
                    return true
                end
            end
        end
        if reserved then
            for _, rp in ipairs(reserved) do
                if GardenRules.overlap(pos, rp) then return true end
            end
        end
        return false
    end

    local cachedShoreSeedZone, cachedShoreSeeds = nil, nil
    local cachedRefillZone, cachedShoreRefillSpots = nil, nil

    local function getCarrotClusterAnchor()
        local live = getOwnedLivePlots()
        if #live > 0 then
            local sum = Vector3.zero
            for _, d in ipairs(live) do sum = sum + d.pos end
            return sum / #live, #live
        end
        local st = K.garden.state
        if type(st) == "table" and type(st.plots) == "table" then
            local sum, cnt = Vector3.zero, 0
            for _, p in ipairs(st.plots) do
                if typeof(p.pos) == "Vector3" then
                    sum = sum + p.pos
                    cnt = cnt + 1
                end
            end
            if cnt > 0 then return sum / cnt, cnt end
        end
        return nil, 0
    end

    local function planCarrotCluster(originPos, count, reserved)
        if not (GardenRules and typeof(originPos) == "Vector3") then return {}, nil end
        count = math.max(1, count or 1)
        local rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.RespectCanCollide = true
        rayParams.IgnoreWater = false
        local ex = {}
        if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
        local plotsFolder = Workspace:FindFirstChild("SaimaiCarrotPlots")
        if plotsFolder then table.insert(ex, plotsFolder) end
        rayParams.FilterDescendantsInstances = ex

        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
        local nearFishingZone = ((originPos - fzCenter).Magnitude <= 350) or (getCfg().Auto_Fishing ~= false)
        local wantShoreline = nearFishingZone

        local bridgeAnchor = (K.fish.currentSpot and typeof(K.fish.currentSpot.stand) == "Vector3")
            and K.fish.currentSpot.stand
            or nil
        if not bridgeAnchor and type(K.PickBridgeSpot) == "function" then
            local sPos, wPos, cAnchor = K.PickBridgeSpot(wantShoreline and fzCenter or originPos)
            if typeof(sPos) == "Vector3" then
                bridgeAnchor = sPos
                K.fish.currentSpot = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
            end
        end
        bridgeAnchor = bridgeAnchor or (wantShoreline and fzCenter or originPos)
        local refAnchor = wantShoreline and fzCenter or originPos

        local function distToWaterXZ(pos)
            for _, r in ipairs({ 3, 6, 9, 12, 15, 18 }) do
                for a = 0, 11 do
                    local th = (a / 12) * math.pi * 2
                    local wh = Workspace:Raycast(Vector3.new(pos.X + math.cos(th) * r, pos.Y + 10, pos.Z + math.sin(th) * r), Vector3.new(0, -22, 0), rayParams)
                    if wh and wh.Material == Enum.Material.Water then
                        return r
                    end
                end
            end
            return 999
        end

        local function isValidGardenGround(candXZ, rayRefY, shoreOnly)
            local castTopY = math.max(rayRefY or 625, 636) + 22
            local hit = Workspace:Raycast(Vector3.new(candXZ.X, castTopY, candXZ.Z), Vector3.new(0, -75, 0), rayParams)
            if not (hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.85 and hit.Position.Y < 634.5) then
                return nil, 999
            end
            if shoreOnly and (hit.Position.Y < (GardenRules.seaMin or 619) or hit.Position.Y >= 629.0) then
                return nil, 999
            end
            local resolvedPos = GardenRules.resolve(hit.Position)
            if not resolvedPos then return nil, 999 end
            local overhead = Workspace:Raycast(resolvedPos + Vector3.new(0, 1.5, 0), Vector3.new(0, 18, 0), rayParams)
            if overhead then return nil, 999 end
            if wantShoreline and (Vector2.new(resolvedPos.X - fzCenter.X, resolvedPos.Z - fzCenter.Z)).Magnitude > 95 then
                return nil, 999
            end
            local dw = distToWaterXZ(resolvedPos)
            if shoreOnly and dw > 16 then
                return nil, 999
            end
            return resolvedPos, dw
        end

        -- Collect all currently occupied owned plots + reserved spots + one-shot SaimaiCarrotPlots snapshot
        local existingAnchors = {}
        local combinedReserved = snapshotLivePlotPositions(reserved)
        local function addAnchorUnique(p)
            if typeof(p) ~= "Vector3" then return end
            table.insert(combinedReserved, p)
            for _, ep in ipairs(existingAnchors) do
                if (ep - p).Magnitude < 0.5 then return end
            end
            table.insert(existingAnchors, p)
        end
        for _, lpData in ipairs(getOwnedLivePlots()) do addAnchorUnique(lpData.pos) end
        local stNow = K.garden.state
        if type(stNow) == "table" and type(stNow.plots) == "table" then
            for _, p in ipairs(stNow.plots) do addAnchorUnique(p.pos) end
        end
        if reserved then
            for _, rp in ipairs(reserved) do addAnchorUnique(rp) end
        end

        local PITCH = 5.68 -- GardenRules.overlap is |dx|<5.65 and |dz|<5.65; 5.68 packs plots nearly flush
        local CARDINALS = { { PITCH, 0 }, { -PITCH, 0 }, { 0, PITCH }, { 0, -PITCH } }
        local DIAGONALS = { { PITCH, PITCH }, { PITCH, -PITCH }, { -PITCH, PITCH }, { -PITCH, -PITCH } }

        local function distToRef(p)
            if wantShoreline then
                return (Vector2.new(p.X - fzCenter.X, p.Z - fzCenter.Z)).Magnitude
            end
            return (p - originPos).Magnitude
        end

        local function growCompactPack(seedList, needCount, refY, shoreOnly)
            local chosen = {}
            local all = {}
            for _, sp in ipairs(seedList) do
                table.insert(all, sp)
            end
            local startChosen = 0
            if #existingAnchors == 0 and #seedList == 1 then
                chosen[1] = seedList[1]
                startChosen = 1
            end

            local stepsNeeded = needCount - startChosen
            for _ = 1, stepsNeeded do
                local sum = Vector3.zero
                for _, p in ipairs(all) do sum = sum + p end
                local centroid = sum / math.max(1, #all)
                local bestP, bestScore = nil, math.huge

                for tier = 1, 3 do
                    local seenKeys = {}
                    local candXZs = {}
                    for _, base in ipairs(all) do
                        if tier == 1 then
                            for _, d in ipairs(CARDINALS) do
                                table.insert(candXZs, Vector3.new(base.X + d[1], base.Y, base.Z + d[2]))
                            end
                        elseif tier == 2 then
                            for _, d in ipairs(DIAGONALS) do
                                table.insert(candXZs, Vector3.new(base.X + d[1], base.Y, base.Z + d[2]))
                            end
                        else
                            for _, r in ipairs({ 5.85, 6.6, 7.8, 9.5, 12.0, 15.0 }) do
                                for a = 0, 15 do
                                    local th = (a / 16) * math.pi * 2
                                    table.insert(candXZs, Vector3.new(base.X + math.cos(th) * r, base.Y, base.Z + math.sin(th) * r))
                                end
                            end
                        end
                    end

                    for _, cXZ in ipairs(candXZs) do
                        local key = string.format("%d_%d", math.floor(cXZ.X * 2 + 0.5), math.floor(cXZ.Z * 2 + 0.5))
                        if not seenKeys[key] then
                            seenKeys[key] = true
                            local rp, dw = isValidGardenGround(cXZ, refY, shoreOnly)
                            if rp and not isSpotOverlappingList(rp, combinedReserved) then
                                local dupChosen = false
                                for _, cp in ipairs(chosen) do
                                    if GardenRules.overlap(rp, cp) then dupChosen = true; break end
                                end
                                if not dupChosen then
                                    local touches, nearCnt, minD = 0, 0, math.huge
                                    for _, ap in ipairs(all) do
                                        local dx = math.abs(rp.X - ap.X)
                                        local dz = math.abs(rp.Z - ap.Z)
                                        local d2 = math.sqrt(dx * dx + dz * dz)
                                        if d2 < minD then minD = d2 end
                                        if d2 <= 6.2 and math.min(dx, dz) <= 1.2 then
                                            touches = touches + 1
                                        end
                                        if d2 <= 8.5 then
                                            nearCnt = nearCnt + 1
                                        end
                                    end
                                    local score
                                    if wantShoreline then
                                        score = dw * 2.2
                                            + (rp - centroid).Magnitude * 0.65
                                            + minD * 0.50
                                            + distToRef(rp) * 0.15
                                            - touches * 4.5
                                            - nearCnt * 1.0
                                    else
                                        score = (rp - centroid).Magnitude * 1.15
                                            + minD * 0.65
                                            + distToRef(rp) * 0.35
                                            - touches * 4.5
                                            - nearCnt * 1.2
                                    end
                                    if score < bestScore then
                                        bestScore = score
                                        bestP = rp
                                    end
                                end
                            end
                        end
                    end
                    if bestP then break end
                end

                if not bestP then break end
                table.insert(chosen, bestP)
                table.insert(all, bestP)
            end
            return chosen
        end

        local chosen = {}
        local useShoreOnly = wantShoreline
        if #existingAnchors > 0 then
            -- Attach tightly at 5.68-stud flush offsets to existing owned/reserved plots
            local anchorShore = wantShoreline and existingAnchors[1].Y < 629.0
            chosen = growCompactPack(existingAnchors, count, existingAnchors[1].Y, anchorShore)
            if #chosen < count and anchorShore then
                local extra = growCompactPack(existingAnchors, count - #chosen, existingAnchors[1].Y, false)
                for _, ep in ipairs(extra) do
                    local ov = false
                    for _, cp in ipairs(chosen) do if GardenRules.overlap(ep, cp) then ov = true; break end end
                    if not ov and #chosen < count then table.insert(chosen, ep) end
                end
            end
        else
            -- Gather valid shoreline seed candidates near fishing zone (session-cached once streamed)
            local seeds = {}
            local canUseShoreCache = wantShoreline and fz ~= nil and cachedShoreSeedZone == fz and cachedShoreSeeds ~= nil and #cachedShoreSeeds > 0
            if canUseShoreCache then
                for _, entry in ipairs(cachedShoreSeeds) do
                    if not isSpotOverlappingList(entry.pos, combinedReserved) then
                        table.insert(seeds, entry)
                    end
                end
            else
                local rawSeeds = {}
                local searchSpecs = wantShoreline
                    and {
                        { center = fzCenter, radii = { 12, 20, 28, 36, 44, 52, 60, 68, 76, 84, 92 }, angles = 32 },
                        { center = bridgeAnchor, radii = { 6, 12, 18, 24, 32, 40, 48 }, angles = 24 },
                    }
                    or {
                        { center = originPos, radii = { 0, 4, 8, 12, 16, 22, 28, 35, 42 }, angles = 24 },
                    }
                for _, spec in ipairs(searchSpecs) do
                    for _, r in ipairs(spec.radii) do
                        local stepsA = (r == 0) and 1 or spec.angles
                        for a = 0, stepsA - 1 do
                            local th = (a / stepsA) * math.pi * 2
                            local pXZ = Vector3.new(spec.center.X + math.cos(th) * r, spec.center.Y, spec.center.Z + math.sin(th) * r)
                            local rp, dw = isValidGardenGround(pXZ, spec.center.Y, useShoreOnly)
                            if rp then
                                local dup = false
                                for _, s in ipairs(rawSeeds) do
                                    if (s.pos - rp).Magnitude < 3.2 then dup = true; break end
                                end
                                if not dup then
                                    table.insert(rawSeeds, { pos = rp, dw = dw })
                                    if not isSpotOverlappingList(rp, combinedReserved) then
                                        table.insert(seeds, { pos = rp, dw = dw })
                                    end
                                end
                            end
                        end
                    end
                end
                if wantShoreline and useShoreOnly and fz ~= nil and #rawSeeds >= 4 and (originPos - fzCenter).Magnitude <= 260 then
                    cachedShoreSeedZone = fz
                    cachedShoreSeeds = rawSeeds
                end

                if #seeds == 0 and useShoreOnly then
                    useShoreOnly = false
                    for _, spec in ipairs(searchSpecs) do
                        for _, r in ipairs(spec.radii) do
                            local stepsA = (r == 0) and 1 or spec.angles
                            for a = 0, stepsA - 1 do
                                local th = (a / stepsA) * math.pi * 2
                                local pXZ = Vector3.new(spec.center.X + math.cos(th) * r, spec.center.Y, spec.center.Z + math.sin(th) * r)
                                local rp, dw = isValidGardenGround(pXZ, spec.center.Y, false)
                                if rp and not isSpotOverlappingList(rp, combinedReserved) then
                                    local dup = false
                                    for _, s in ipairs(seeds) do
                                        if (s.pos - rp).Magnitude < 3.2 then dup = true; break end
                                    end
                                    if not dup then table.insert(seeds, { pos = rp, dw = dw }) end
                                end
                            end
                        end
                    end
                end
            end

            table.sort(seeds, function(a, b)
                if wantShoreline then
                    return (a.dw * 2.5 + distToRef(a.pos) * 0.35) < (b.dw * 2.5 + distToRef(b.pos) * 0.35)
                end
                return distToRef(a.pos) < distToRef(b.pos)
            end)

            local bestCost = math.huge
            local fullFoundScore = nil
            for i = 1, math.min(#seeds, 24) do
                local sd = seeds[i]
                local sdRank = wantShoreline and (sd.dw * 2.5 + distToRef(sd.pos) * 0.35) or distToRef(sd.pos)
                if fullFoundScore and i > 10 and sdRank > fullFoundScore + 12 then
                    break
                end
                local candCluster = growCompactPack({ sd.pos }, count, sd.pos.Y, useShoreOnly)
                local dSum, dwSum, maxSpan, adjPairs = 0, 0, 0, 0
                for a = 1, #candCluster do
                    dSum = dSum + distToRef(candCluster[a])
                    dwSum = dwSum + distToWaterXZ(candCluster[a])
                    for b = a + 1, #candCluster do
                        local distXZ = Vector2.new(candCluster[a].X - candCluster[b].X, candCluster[a].Z - candCluster[b].Z).Magnitude
                        if distXZ > maxSpan then maxSpan = distXZ end
                        if distXZ <= 6.2 then adjPairs = adjPairs + 1 end
                    end
                end
                local nC = math.max(1, #candCluster)
                local cost = wantShoreline
                    and (-(#candCluster * 200) + (dwSum / nC) * 3.0 + (dSum / nC) * 0.35 + maxSpan * 0.25 - adjPairs * 3.5)
                    or (-(#candCluster * 200) + (dSum / nC) * 1.0 + maxSpan * 0.70 - adjPairs * 4.0)
                if cost < bestCost then
                    bestCost = cost
                    chosen = candCluster
                    if #candCluster >= count then
                        fullFoundScore = sdRank
                    end
                end
            end
        end

        -- Fallback spiral if terrain around anchors was exhausted
        if #chosen < count then
            local fbAnchor = chosen[1] or existingAnchors[1] or refAnchor
            for _, r in ipairs({ 5.8, 8.2, 11.5, 15.0, 20.0, 26.0, 33.0, 40.0 }) do
                if #chosen >= count then break end
                for a = 0, 23 do
                    if #chosen >= count then break end
                    local th = (a / 24) * math.pi * 2
                    local pXZ = Vector3.new(fbAnchor.X + math.cos(th) * r, fbAnchor.Y, fbAnchor.Z + math.sin(th) * r)
                    local rp = isValidGardenGround(pXZ, fbAnchor.Y, false)
                    if rp and not isSpotOverlappingList(rp, combinedReserved) then
                        local overlapChosen = false
                        for _, cp in ipairs(chosen) do
                            if GardenRules.overlap(rp, cp) then overlapChosen = true; break end
                        end
                        if not overlapChosen then
                            table.insert(chosen, rp)
                        end
                    end
                end
            end
        end

        if #chosen == 0 then return {}, nil end

        -- Compute optimal standHub near cluster center covering maximum spots within <= 7.5 studs
        local sum = Vector3.zero
        for _, cp in ipairs(chosen) do sum = sum + cp end
        local center = sum / #chosen
        local standHub, bestCover, bestCenterDist = chosen[1] + Vector3.new(0, 3.0, 0), -1, math.huge
        local hubOffsets = { Vector3.zero }
        for _, r in ipairs({ 2.0, 3.8, 5.5 }) do
            for a = 0, 7 do
                local th = (a / 8) * math.pi * 2
                table.insert(hubOffsets, Vector3.new(math.cos(th) * r, 0, math.sin(th) * r))
            end
        end
        for _, hoff in ipairs(hubOffsets) do
            local h = Workspace:Raycast(Vector3.new(center.X + hoff.X, center.Y + 12, center.Z + hoff.Z), Vector3.new(0, -28, 0), rayParams)
            if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.70 and h.Position.Y < 634.5 then
                local candHub = h.Position + Vector3.new(0, 3.0, 0)
                local overhead = Workspace:Raycast(candHub, Vector3.new(0, 18, 0), rayParams)
                if not overhead then
                    local cover = 0
                    for _, cp in ipairs(chosen) do
                        if (candHub - cp).Magnitude <= 7.5 then cover = cover + 1 end
                    end
                    local cDist = (candHub - center).Magnitude
                    if cover > bestCover or (cover == bestCover and cDist < bestCenterDist) then
                        bestCover = cover
                        bestCenterDist = cDist
                        standHub = candHub
                    end
                end
            end
        end

        -- Order chosen spots via nearest-neighbor walk starting closest to standHub
        if #chosen > 1 then
            local ordered = {}
            local used = {}
            local curRef = standHub or originPos
            for _ = 1, #chosen do
                local bestIdx, bestD = nil, math.huge
                for idx, cp in ipairs(chosen) do
                    if not used[idx] then
                        local d = (cp - curRef).Magnitude
                        if d < bestD then
                            bestD = d
                            bestIdx = idx
                        end
                    end
                end
                if not bestIdx then break end
                used[bestIdx] = true
                table.insert(ordered, chosen[bestIdx])
                curRef = chosen[bestIdx]
            end
            chosen = ordered
        end

        return chosen, standHub
    end
    K.PlanCarrotCluster = planCarrotCluster

    local function findNearestSeaRefillSpot(originPos, skipSpots)
        if not (GardenRules and typeof(originPos) == "Vector3") then return nil end
        local clusterCenter = getCarrotClusterAnchor()
        local refPos = clusterCenter or originPos
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
        local nearFishShore = (originPos - fzCenter).Magnitude <= 260

        local function isSkippedSpot(p)
            if not skipSpots then return false end
            for _, sp in ipairs(skipSpots) do
                if (p - sp).Magnitude < 4.5 then return true end
            end
            return false
        end

        if nearFishShore and fz ~= nil and cachedRefillZone == fz and cachedShoreRefillSpots and #cachedShoreRefillSpots > 0 then
            local bestCached, bestScore = nil, math.huge
            for _, entry in ipairs(cachedShoreRefillSpots) do
                if not isSkippedSpot(entry.pos) then
                    local dCluster = (entry.pos - refPos).Magnitude
                    local dSelf = (entry.pos - originPos).Magnitude
                    local sc = dCluster * 0.65 + dSelf * 0.25 + entry.waterDistXZ * 1.5 + entry.heightBias
                    if sc < bestScore then
                        bestScore = sc
                        bestCached = entry.pos
                    end
                end
            end
            if bestCached then return bestCached end
        end

        local rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.RespectCanCollide = true
        rayParams.IgnoreWater = false
        if LocalPlayer.Character then rayParams.FilterDescendantsInstances = { LocalPlayer.Character } end

        local scanAnchor = nearFishShore and fzCenter or refPos
        local radii = { 4, 8, 12, 16, 22, 28, 36, 46, 58, 72, 90, 110 }
        local angles = 24
        local builtList = {}
        local bestPos, bestScore = nil, math.huge
        for _, r in ipairs(radii) do
            if not nearFishShore and bestPos and r > bestScore + 12 then break end
            for a = 0, angles - 1 do
                local theta = (a / angles) * math.pi * 2
                local candXZ = Vector3.new(scanAnchor.X + math.cos(theta) * r, scanAnchor.Y + 25, scanAnchor.Z + math.sin(theta) * r)
                local hit = Workspace:Raycast(candXZ, Vector3.new(0, -60, 0), rayParams)
                -- Beach only: dry solid ground below bridge deck (Y < 632.0), not under bridge, and GardenRules.sea == true
                if hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.65
                    and hit.Position.Y >= (GardenRules.seaMin or 619) and hit.Position.Y < 632.0 then
                    local standPos = hit.Position + Vector3.new(0, 3.0, 0)
                    local overhead = Workspace:Raycast(standPos, Vector3.new(0, 18, 0), rayParams)
                    local seaHitPos = not overhead and (GardenRules.sea(standPos)) or nil
                    if typeof(seaHitPos) == "Vector3" then
                        local waterDistXZ = Vector2.new(standPos.X - seaHitPos.X, standPos.Z - seaHitPos.Z).Magnitude
                        if waterDistXZ <= 5.5 then
                            local heightBias = math.max(0, hit.Position.Y - (GardenRules.seaMin or 619)) * 1.2
                            if nearFishShore then
                                local dup = false
                                for _, exEntry in ipairs(builtList) do
                                    if (exEntry.pos - standPos).Magnitude < 3.0 then dup = true; break end
                                end
                                if not dup then
                                    table.insert(builtList, { pos = standPos, waterDistXZ = waterDistXZ, heightBias = heightBias })
                                end
                            end
                            if not isSkippedSpot(standPos) then
                                local dCluster = (standPos - refPos).Magnitude
                                local dSelf = (standPos - originPos).Magnitude
                                local sc = dCluster * 0.65 + dSelf * 0.25 + waterDistXZ * 1.5 + heightBias
                                if sc < bestScore then
                                    bestScore = sc
                                    bestPos = standPos
                                end
                            end
                        end
                    end
                end
            end
        end
        if nearFishShore and fz ~= nil and #builtList >= 4 then
            cachedRefillZone = fz
            cachedShoreRefillSpots = builtList
        end
        return bestPos
    end
    K.FindNearestSeaRefillSpot = findNearestSeaRefillSpot

    local function performGardenAction(action, arg, expectedDuration, targetPos)
        if isGardenBlocked() then return false, "blocked" end
        local waitOld = os.clock() + 3.5
        while K.garden.job and os.clock() < waitOld do
            if isGardenBlocked() then return false, "blocked" end
            waitGardenPulse(0.25)
        end
        if K.garden.job then
            sendGarden("cancel", K.garden.job.token)
            waitGardenPulse(0.25)
            K.garden.job = nil
        end

        local lastReason = "no_job"
        for attempt = 1, 3 do
            if isGardenBlocked() then return false, "blocked" end
            local ch = LocalPlayer.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if hum then hum:Move(Vector3.zero) end

            K.garden.lastMsg = ""
            K.garden.lastActionAt = os.clock()
            sendGarden(action, arg)

            local startWait = os.clock() + 1.6
            local stateAtBefore = K.garden.lastStateAt or 0
            while not K.garden.job and os.clock() < startWait do
                if isGardenBlocked() then return false, "blocked" end
                if K.garden.lastMsg ~= "" then break end
                waitGardenPulse(math.min(0.25, math.max(0.02, startWait - os.clock())))
            end

            if K.garden.job then
                local maxWait = os.clock() + ((expectedDuration or 5) + 2.5)
                while K.garden.job and os.clock() < maxWait do
                    if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then
                        sendGarden("cancel", K.garden.job.token)
                        K.garden.job = nil
                        return false, "cancelled"
                    end
                    local fin = tonumber(K.garden.job.finish)
                    if fin and workspace:GetServerTimeNow() > (fin + 0.15) then
                        break
                    end
                    local sliceWait = fin and math.clamp((fin + 0.15) - workspace:GetServerTimeNow(), 0.02, 0.35) or 0.25
                    waitGardenPulse(sliceWait)
                end
                K.garden.job = nil
                -- Wait briefly for the server's post-job "state" event (updated can / plots) before continuing
                if (K.garden.lastStateAt or 0) <= stateAtBefore then
                    local stWaitEnd = os.clock() + 0.25
                    while (K.garden.lastStateAt or 0) <= stateAtBefore and os.clock() < stWaitEnd and not isGardenBlocked() do
                        waitGardenPulse(math.min(0.08, math.max(0.02, stWaitEnd - os.clock())))
                    end
                end
                K.state.lastProgressAt = os.clock()
                K.state.lastError = ""
                return true, "done"
            end

            lastReason = (K.garden.lastMsg ~= "" and K.garden.lastMsg) or "no_job"
            -- Non-retryable full-bag / limit / empty-can messages return immediately so caller can handle
            if lastReason:find("กระเป๋าเต็ม", 1, true) or lastReason:find("ครบ", 1, true) or lastReason:find("ไม่พอ", 1, true) or (action == "water" and (lastReason:find("น้ำหมด", 1, true) or lastReason:find("ไม่มีน้ำ", 1, true))) then
                return false, lastReason
            end
            if attempt < 3 then
                if lastReason:find("เร็ว", 1, true) or lastReason:find("ช้าลง", 1, true) or lastReason:find("รอสักครู่", 1, true) then
                    task.wait(0.75 + 0.25 * attempt)
                elseif (lastReason:find("ไกล", 1, true) or lastReason:find("ใกล้", 1, true)) and typeof(targetPos) == "Vector3" then
                    K.WalkAndSprintTo(targetPos, 4.2, { allowShore = true, isGarden = true })
                else
                    task.wait(0.18)
                end
            end
        end
        return false, lastReason
    end

    local function getSellableItemIds()
        local ids = {}
        for _, id in ipairs(FISH_IDS) do table.insert(ids, id) end
        if getCfg().Auto_Carrot == true or K.CountItem("Carrot") > 0 then
            table.insert(ids, "Carrot")
        end
        return ids
    end

    local function hasAnySellableInBag()
        if hasAnyFish() then return true end
        if (getCfg().Auto_Carrot == true or K.CountItem("Carrot") > 0) and K.CountItem("Carrot") > 0 then
            return true
        end
        return false
    end

    local function findNearestSaimaiCabinet(refPos)
        local best, bestDist = nil, math.huge
        for _, c in ipairs(Workspace:GetChildren()) do
            if c.Name == "SAIMAI_Cabinet" then
                local pos = c:IsA("Model") and c:GetPivot().Position or (c:IsA("BasePart") and c.Position or nil)
                if pos then
                    local d = (pos - refPos).Magnitude
                    if d < bestDist then
                        bestDist = d
                        best = c
                    end
                end
            end
        end
        return best
    end

    function K.CloseSaimaiTrunkGui(vtRemote)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local trunkGui = pg and pg:FindFirstChild("SaimaiTrunkGui")
        local firedUiClose = false
        if trunkGui and trunkGui:IsA("ScreenGui") then
            for _, d in ipairs(trunkGui:GetDescendants()) do
                if d:IsA("TextButton") and (d.Text == "X" or d.Text == "×" or d.Text == "ปิด") then
                    pcall(function()
                        if type(firesignal) == "function" then
                            firesignal(d.Activated)
                            firedUiClose = true
                        end
                    end)
                end
            end
            pcall(function() trunkGui.Enabled = false end)
        end
        if not firedUiClose then
            local rem = vtRemote or VehicleTrunk
            if rem and rem:IsA("RemoteFunction") then
                pcall(function() rem:InvokeServer("close") end)
            end
        end
        pcall(function()
            if LocalPlayer:GetAttribute("SaimaiTrunkOpen") ~= nil then
                LocalPlayer:SetAttribute("SaimaiTrunkOpen", nil)
            end
        end)
    end

    local function closeVehicleTrunkSafe()
        K.CloseSaimaiTrunkGui(VehicleTrunk)
    end

    local function openSaimaiCabinet(cab)
        if not cab then return nil, "no_cabinet" end
        local pp = cab:FindFirstChildWhichIsA("ProximityPrompt", true)
        if not pp then return nil, "no_prompt" end

        local receivedCars = nil
        local conn = nil
        if VehicleTrunkUpdate and VehicleTrunkUpdate:IsA("RemoteEvent") then
            conn = VehicleTrunkUpdate.OnClientEvent:Connect(function(payload)
                if type(payload) == "table" and payload.kind == "cabinetPicker" and type(payload.cars) == "table" then
                    receivedCars = payload.cars
                end
            end)
        end

        safeFirePrompt(pp, false)
        local deadline = os.clock() + 2.6
        local retried = false
        while os.clock() < deadline and not receivedCars and K.state.enabled and K.running do
            if not retried and os.clock() > (deadline - 1.8) then
                retried = true
                safeFirePrompt(pp, true)
            end
            RunService.Heartbeat:Wait()
        end
        if conn then pcall(function() conn:Disconnect() end) end

        if receivedCars then
            return receivedCars, "ok"
        end
        local okList, listRes = safeInvoke(VehicleTrunk, 6, "listGarage", cab)
        if okList and type(listRes) == "table" and listRes.ok and type(listRes.cars) == "table" then
            return listRes.cars, "ok"
        end
        return nil, tostring(type(listRes) == "table" and listRes.msg or "open_cabinet_failed")
    end

    local function getCabInteractPos(c, fallbackPos)
        if not c then return fallbackPos end
        local pp = c:FindFirstChildWhichIsA("ProximityPrompt", true)
        if pp and pp.Parent then
            if pp.Parent:IsA("Attachment") then return pp.Parent.WorldPosition end
            if pp.Parent:IsA("BasePart") then return pp.Parent.Position end
        end
        return c:IsA("Model") and c:GetPivot().Position or c.Position
    end

    local function findVehicleTrunkPrompt(veh)
        if not (veh and veh.Parent) then return nil end
        for _, d in ipairs(veh:GetDescendants()) do
            if d:IsA("ProximityPrompt") and d.Name == "SaimaiTrunkPrompt" then
                return d
            end
        end
        return nil
    end

    local function getVehicleTrunkPoint(veh)
        if not (veh and veh.Parent) then return nil end
        -- Note: VehicleTrunkClient creates BOTH Attachment("SaimaiTrunkPrompt") inside VehicleSeat AND ProximityPrompt("SaimaiTrunkPrompt") inside that Attachment.
        -- Always resolve Attachment.WorldPosition or VehicleTrunkConfig.trunkOffset (never Attachment.Parent == VehicleSeat center!).
        for _, d in ipairs(veh:GetDescendants()) do
            if d.Name == "SaimaiTrunkPrompt" then
                if d:IsA("ProximityPrompt") and d.Parent and d.Parent:IsA("Attachment") then
                    return d.Parent.WorldPosition
                elseif d:IsA("Attachment") then
                    return d.WorldPosition
                end
            end
        end
        local chassis = veh:FindFirstChild("Chassis")
        local vseat = (chassis and chassis:FindFirstChildOfClass("VehicleSeat")) or veh:FindFirstChildWhichIsA("VehicleSeat", true)
        if vseat and VehicleTrunkConfig and type(VehicleTrunkConfig.trunkOffset) == "function" then
            local okOff, off = pcall(VehicleTrunkConfig.trunkOffset, veh)
            if okOff and typeof(off) == "Vector3" then
                return vseat.CFrame:PointToWorldSpace(off)
            end
        end
        return veh:GetPivot().Position
    end

    function K.TryDepositToSaimaiTrunk(opts)
        opts = type(opts) == "table" and opts or {}
        if not (VehicleTrunk and VehicleTrunk:IsA("RemoteFunction")) then
            return false, "no_trunk_remote"
        end
        if not K.state.impoundSynced then
            K.SyncImpoundToGarage(false)
        end
        local refs = K.GetFishDriveRefs()
        -- Store any spawned-out vehicle into Garage first so SAIMAI TRUNK lists every owned car
        local vehName = LocalPlayer.Name .. "sVehicle"
        local spawnedOut = Workspace:FindFirstChild(vehName)
        if spawnedOut and not K.IsVehicleInWater(spawnedOut) then
            local nearStore = K.FindNearestStoreModel(spawnedOut:GetPivot().Position, 350)
                or K.FindNearestStoreModel(refs.storePos, 350)
            if nearStore then
                local ip = nearStore:FindFirstChild("InteractionPart")
                local sPos = (ip and ip:IsA("BasePart")) and ip.Position or nearStore:GetPivot().Position
                local sSeat = spawnedOut:FindFirstChildWhichIsA("VehicleSeat", true)
                K.state.travelInfo = "กำลังเก็บรถเข้า Garage ก่อนฝากของเข้าตู้..."
                K.StoreVehicleAt(nearStore, spawnedOut, sSeat, sPos)
            end
        end

        local cab = findNearestSaimaiCabinet(refs.cabinetPos)
        local cabPos = getCabInteractPos(cab, refs.cabinetPos)
        do
            local hrpCab = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrpCab and (Vector2.new(hrpCab.Position.X - cabPos.X, hrpCab.Position.Z - cabPos.Z)).Magnitude > 220 then
                if not K.TravelToFishingBridgeByVehicle() then
                    return false, "travel_to_cabinet_failed"
                end
                cab = findNearestSaimaiCabinet(refs.cabinetPos)
                cabPos = getCabInteractPos(cab, refs.cabinetPos)
            end
            hrpCab = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrpCab or (Vector2.new(hrpCab.Position.X - cabPos.X, hrpCab.Position.Z - cabPos.Z)).Magnitude > 235 then
                return false, "cabinet_out_of_range"
            end
        end

        local cars, cabErr = nil, "walk_cabinet_failed"
        for tryCab = 1, 3 do
            if not (K.state.enabled and K.running and not K.panicTriggered) then break end
            K.state.travelInfo = "กำลังเดินไปฝากของที่ตู้ SAIMAI TRUNK..."
            local radiusTry = (tryCab == 1) and 5.5 or 3.5
            local walked = K.WalkAndSprintTo(cabPos, radiusTry)
            if walked and K.state.enabled and K.running and not K.panicTriggered then
                cab = findNearestSaimaiCabinet(cabPos) or cab
                if cab then
                    cars, cabErr = openSaimaiCabinet(cab)
                    if cars then break end
                    cabPos = getCabInteractPos(cab, cabPos)
                else
                    cabErr = "no_cabinet"
                end
            end
        end
        if not cars then
            closeVehicleTrunkSafe()
            return false, cabErr or "open_cabinet_failed"
        end

        local carSlots = {}
        for _, car in ipairs(cars) do
            local model = tostring(car.model or "")
            local cap = tonumber(car.cap) or (VehicleTrunkConfig and VehicleTrunkConfig.capacityFor and VehicleTrunkConfig.capacityFor(model)) or 150
            local used = tonumber(car.used) or 0
            local free = math.max(0, cap - used)
            if free > 0 then
                table.insert(carSlots, {
                    slotKey = tostring(car.slot or car.model),
                    model = model,
                    cap = cap,
                    used = used,
                    free = free,
                })
            end
        end

        -- Deposit into cars closest to full first (smallest free > 0; tie-break highest used)
        table.sort(carSlots, function(a, b)
            if a.free ~= b.free then return a.free < b.free end
            return a.used > b.used
        end)

        local sellIds = getSellableItemIds()
        local totalFreeRemaining = 0
        for _, c in ipairs(carSlots) do totalFreeRemaining = totalFreeRemaining + c.free end

        for _, c in ipairs(carSlots) do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then break end
            if not hasAnySellableInBag() then break end

            local okOpen, openRes = false, nil
            for openTry = 1, 3 do
                RemoteGate.waitCooldown("trunkOpen", 0.25)
                okOpen, openRes = safeInvoke(VehicleTrunk, 6, "openGarage", cab, c.slotKey)
                if okOpen and type(openRes) == "table" and openRes.ok and type(openRes.state) == "table" then
                    break
                end
                local oMsg = (type(openRes) == "table" and tostring(openRes.msg or "")) or ""
                if oMsg:find("เร็ว", 1, true) then
                    task.wait(0.28)
                else
                    break
                end
            end
            if okOpen and type(openRes) == "table" and openRes.ok and type(openRes.state) == "table" then
                local st = openRes.state
                local cap = tonumber(st.cap) or c.cap
                local used = tonumber(st.used) or c.used
                local free = math.max(0, cap - used)
                totalFreeRemaining = totalFreeRemaining - c.free + free

                for _, itemId in ipairs(sellIds) do
                    if free <= 0 then break end
                    local cnt = K.CountItem(itemId)
                    if cnt > 0 then
                        local putQty = math.min(cnt, free)
                        local okPut, putRes = false, nil
                        for putTry = 1, 3 do
                            RemoteGate.waitCooldown("trunkPut", 0.20)
                            okPut, putRes = safeInvoke(VehicleTrunk, 6, "putGarage", cab, c.slotKey, itemId, putQty)
                            if okPut and type(putRes) == "table" and putRes.ok ~= false then break end
                            local pMsg = (type(putRes) == "table" and tostring(putRes.msg or "")) or ""
                            if pMsg:find("เร็ว", 1, true) then
                                task.wait(0.26)
                            else
                                break
                            end
                        end
                        if okPut and type(putRes) == "table" and putRes.ok ~= false and type(putRes.state) == "table" then
                            local newUsed = tonumber(putRes.state.used) or (used + putQty)
                            local newFree = math.max(0, (tonumber(putRes.state.cap) or cap) - newUsed)
                            totalFreeRemaining = totalFreeRemaining - free + newFree
                            free = newFree
                            used = newUsed
                        elseif okPut and type(putRes) == "table" and putRes.ok == false then
                            local pMsgFail = tostring(putRes.msg or "")
                            if free <= 0 or pMsgFail:find("เต็ม", 1, true) then
                                totalFreeRemaining = totalFreeRemaining - free
                                free = 0
                                break
                            end
                        end
                    end
                end
            end
        end
        closeVehicleTrunkSafe()

        -- Go sell whenever ALL trunks are full (totalFreeRemaining <= 0) AND either bag is full/blocked or caller requested sellIfTrunksFull
        local carrotBagCap = (GardenRules and tonumber(GardenRules.bag)) or 25
        local carrotNearFull = K.CountItem("Carrot") >= math.max(1, carrotBagCap - 6)
        local shouldKeepFarming = (totalFreeRemaining > 0)
            or (not opts.sellIfTrunksFull and not isFishFull() and not carrotNearFull)
        if shouldKeepFarming then
            K.Notify("SAIMAI TRUNK", string.format("ฝากของเข้าท้ายรถเรียบร้อย (เหลือที่ว่างรวม %d) — กลับไปฟาร์มต่อ", math.max(0, totalFreeRemaining)))
            return true, "deposited_more_room"
        end
        return true, "all_trunks_full"
    end

    local function sellBagItemsAtMarket(sellIds)
        if not hasAnySellableInBag() then return true end
        K.RefreshCoords()
        local npcPos = Coords.sellerPos
        local standPos = getSellerSurfaceStandPos(Coords.sellerModel, npcPos)
        local hrpM = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not hrpM or (Vector2.new(hrpM.Position.X - standPos.X, hrpM.Position.Z - standPos.Z)).Magnitude > 220 then
            return false, "too_far_from_market"
        end
        return K.RetryUntil({
            name = "SellAtMarket",
            interval = 0.35,
            maxAttempts = 5,
            escalateEvery = 2,
            rateLimitKey = "farmSell",
            verifyGoal = function()
                return not hasAnySellableInBag()
            end,
            recover = function()
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) end
                K.WalkAndSprintTo(standPos, 3.2)
            end,
            action = function()
                if not K.WalkAndSprintTo(standPos, 5.2) then
                    return false, "walk_npc_failed"
                end
                local okOpen, resOpen = openFarmSellFast()
                if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                    K.WalkAndSprintTo(npcPos, 3.5)
                    okOpen, resOpen = openFarmSellFast()
                end
                if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                    return false, "sell_open_failed"
                end
                if hasAnyFish() then
                    farmSellWithConfirm("sellAll", "fish")
                    for _, id in ipairs(FISH_IDS) do
                        if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then break end
                        if K.CountItem(id) > 0 then
                            farmSellWithConfirm("sell", id, "all")
                        end
                    end
                end
                for _, id in ipairs(sellIds) do
                    if id == "Carrot" and K.CountItem("Carrot") > 0 then
                        farmSellWithConfirm("sell", "Carrot", "all")
                    end
                end
                return not hasAnySellableInBag(), "sold_or_partial"
            end,
            verify = function()
                if not hasAnySellableInBag() then return true end
                return false, "sell_remaining"
            end,
        })
    end

    local function takeSellableItemsFromTrunk(veh, sellIds)
        if not (VehicleTrunk and VehicleTrunk:IsA("RemoteFunction") and veh and veh.Parent) then
            return false, false, true, "no_veh"
        end

        local trunkPos = getVehicleTrunkPoint(veh) or veh:GetPivot().Position
        local function getOutsideTrunkStand(margin)
            local m = margin or 2.8
            trunkPos = getVehicleTrunkPoint(veh) or trunkPos
            local chassis = veh:FindFirstChild("Chassis")
            local vseat = (chassis and chassis:FindFirstChildOfClass("VehicleSeat")) or veh:FindFirstChildWhichIsA("VehicleSeat", true)
            if vseat then
                local rearUnit = (trunkPos - vseat.Position)
                local rearFlat = Vector3.new(rearUnit.X, 0, rearUnit.Z)
                if rearFlat.Magnitude > 0.2 then
                    rearFlat = rearFlat.Unit
                    local rightFlat = Vector3.new(-rearFlat.Z, 0, rearFlat.X)
                    local rp = RaycastParams.new()
                    rp.FilterType = Enum.RaycastFilterType.Exclude
                    rp.RespectCanCollide = true
                    rp.IgnoreWater = true
                    local ex = { veh }
                    if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
                    rp.FilterDescendantsInstances = ex
                    for _, offsetVec in ipairs({
                        rearFlat * m,
                        rearFlat * (m + 1.2) + rightFlat * 1.8,
                        rearFlat * (m + 1.2) - rightFlat * 1.8,
                    }) do
                        local probe = trunkPos + offsetVec
                        local gh = Workspace:Raycast(Vector3.new(probe.X, probe.Y + 6, probe.Z), Vector3.new(0, -18, 0), rp)
                        if gh and gh.Normal.Y >= 0.58 then
                            local cand = Vector3.new(probe.X, gh.Position.Y + 3.0, probe.Z)
                            if (cand - trunkPos).Magnitude <= 9.0 and not (K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(cand, 0.45, veh)) then
                                return cand
                            end
                        end
                    end
                end
            end
            if K.ComputeSafePosOutsideVehicle then
                local fb = K.ComputeSafePosOutsideVehicle(veh, trunkPos, m)
                if fb and (fb - trunkPos).Magnitude <= 9.5 then
                    return fb
                end
            end
            return trunkPos + Vector3.new(0, 0, 3.0)
        end

        local openRes = nil
        local trunkMargins = { 2.6, 3.4, 2.0 }
        local okOpen = K.RetryUntil({
            name = "OpenTrunkAtMarket",
            interval = 0.25,
            maxAttempts = 4,
            escalateEvery = 2,
            rateLimitKey = "trunkOpen",
            recover = function(att)
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true }) end
                local standAlt = getOutsideTrunkStand(trunkMargins[((att - 1) % #trunkMargins) + 1])
                K.WalkAndSprintTo(standAlt, 2.0, { maxTime = 6 })
            end,
            action = function(att)
                trunkPos = getVehicleTrunkPoint(veh) or trunkPos
                local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local dTrunk = hrp and (hrp.Position - trunkPos).Magnitude or 999
                -- Walk firmly within VehicleTrunkConfig.Range (12 studs) while staying outside bumper hitbox
                if dTrunk > 7.5 then
                    K.state.travelInfo = "กำลังเดินไปยืนข้างท้ายรถ..."
                    local outsidePos = getOutsideTrunkStand(trunkMargins[((att - 1) % #trunkMargins) + 1])
                    K.WalkAndSprintTo(outsidePos, 2.0, { maxTime = 7 })
                end
                RemoteGate.waitCooldown("trunkOpen", 0.25)
                local okCall, resCall = safeInvoke(VehicleTrunk, 6, "open", veh)
                if okCall and type(resCall) == "table" and resCall.ok and type(resCall.state) == "table" and type(resCall.state.items) == "table" then
                    openRes = resCall
                    return true, "opened"
                end
                local pp = findVehicleTrunkPrompt(veh)
                if pp and pp.Enabled then
                    safeFirePrompt(pp, false)
                end
                RemoteGate.waitCooldown("trunkOpen", 0.25)
                okCall, resCall = safeInvoke(VehicleTrunk, 6, "open", veh)
                if okCall and type(resCall) == "table" and resCall.ok and type(resCall.state) == "table" and type(resCall.state.items) == "table" then
                    openRes = resCall
                    return true, "opened"
                end
                return false, tostring(type(resCall) == "table" and resCall.msg or "open_trunk_failed")
            end,
            verify = function(ok, res)
                return ok and openRes ~= nil, tostring(res)
            end,
        })

        if not (okOpen and openRes) then
            closeVehicleTrunkSafe()
            return false, false, true, "open_trunk_failed"
        end

        K.state.travelInfo = "กำลังหยิบของท้ายรถเต็มลิมิต..."
        local curItems = openRes.state.items
        local withdrewAny = false
        for _, id in ipairs(sellIds) do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then break end
            local inTrunk = tonumber(curItems[id]) or 0
            if inTrunk > 0 then
                local bagFree = math.max(0, K.GetLimit(id) - K.CountItem(id))
                local takeQty = math.min(inTrunk, bagFree)
                local rateRetries, reopenTries = 0, 0
                while takeQty > 0 do
                    RemoteGate.waitCooldown("trunkTake", 0.22)
                    local okTake, takeRes = safeInvoke(VehicleTrunk, 6, "take", veh, id, takeQty)
                    if okTake and type(takeRes) == "table" and takeRes.ok ~= false then
                        withdrewAny = true
                        if type(takeRes.state) == "table" and type(takeRes.state.items) == "table" then
                            curItems = takeRes.state.items
                        else
                            curItems[id] = math.max(0, inTrunk - takeQty)
                        end
                        break
                    end
                    local errMsg = (type(takeRes) == "table" and tostring(takeRes.msg or "")) or ""
                    if RemoteGate.isRateLimitedMsg(errMsg) and rateRetries < 3 then
                        rateRetries = rateRetries + 1
                        RemoteGate.bumpCooldown("trunkTake", 0.35)
                    elseif (errMsg:find("เปิดท้าย", 1, true) or errMsg:find("กรุณากด", 1, true) or errMsg:find("ใกล้", 1, true)) and reopenTries < 2 then
                        reopenTries = reopenTries + 1
                        if errMsg:find("ใกล้", 1, true) then
                            local standClose = getOutsideTrunkStand(2.2)
                            K.WalkAndSprintTo(standClose, 2.0, { maxTime = 5 })
                        end
                        RemoteGate.waitCooldown("trunkOpen", 0.25)
                        local okRe, resRe = safeInvoke(VehicleTrunk, 6, "open", veh)
                        if okRe and type(resRe) == "table" and resRe.ok and type(resRe.state) == "table" and type(resRe.state.items) == "table" then
                            curItems = resRe.state.items
                            inTrunk = tonumber(curItems[id]) or inTrunk
                            takeQty = math.min(inTrunk, math.max(0, K.GetLimit(id) - K.CountItem(id)))
                        end
                    elseif errMsg:find("เต็ม", 1, true) or errMsg:find("สูงสุด", 1, true) then
                        break
                    elseif takeQty > 1 then
                        takeQty = math.max(1, math.floor(takeQty / 2))
                    else
                        break
                    end
                end
            end
        end
        closeVehicleTrunkSafe()

        local trunkHasMore = false
        for _, id in ipairs(sellIds) do
            if (tonumber(curItems[id]) or 0) > 0 then
                trunkHasMore = true
                break
            end
        end
        return true, withdrewAny, trunkHasMore, "ok"
    end

    function K.DriveAndSellAllTrunksAndBag()
        if not K.WaitReady(10, false, true) then return false end
        K.state.phase = "SELL"
        if not K.state.impoundSynced then
            K.SyncImpoundToGarage(false)
        end
        local moneyBefore = K.GetTotalMoney(false)
        local refs = K.GetFishDriveRefs()
        local sellIds = getSellableItemIds()

        local sellIdSet = {}
        for _, id in ipairs(sellIds) do sellIdSet[id] = true end
        local checkCarrotInTrunk = (getCfg().Auto_Carrot ~= false)

        local vehName = LocalPlayer.Name .. "sVehicle"
        K.RefreshCoords()
        local marketNpcPos = Coords.sellerPos

        -- Handle any car currently spawned out in Workspace before inspecting SAIMAI_Cabinet
        local spawnedAtMarketEntry = nil
        local existingOut = Workspace:FindFirstChild(vehName)
        if existingOut and not K.IsVehicleInWater(existingOut) then
            if (existingOut:GetPivot().Position - marketNpcPos).Magnitude <= 450 then
                local mModel = tostring(existingOut:GetAttribute("VehicleModel") or existingOut:GetAttribute("Model") or existingOut:GetAttribute("DisplayName") or "")
                local mKeyId = tostring(existingOut:GetAttribute("CarKeyId") or existingOut:GetAttribute("SpawnId") or existingOut:GetAttribute("Slot") or "")
                local mSlot = (mModel ~= "" and mKeyId ~= "" and not mKeyId:find("#", 1, true)) and (mModel .. "#" .. mKeyId) or mKeyId
                spawnedAtMarketEntry = {
                    slotKey = mSlot,
                    modelName = mModel,
                    label = "",
                    used = 9999,
                    alreadySpawned = true,
                }
            else
                local nearStore = K.FindNearestStoreModel(existingOut:GetPivot().Position, 350)
                    or K.FindNearestStoreModel(refs.storePos, 350)
                if nearStore then
                    local ip = nearStore:FindFirstChild("InteractionPart")
                    local sPos = (ip and ip:IsA("BasePart")) and ip.Position or nearStore:GetPivot().Position
                    local sSeat = existingOut:FindFirstChildWhichIsA("VehicleSeat", true)
                    K.state.travelInfo = "กำลังเก็บรถเข้า Garage ก่อนเช็คของท้ายรถ..."
                    K.StoreVehicleAt(nearStore, existingOut, sSeat, sPos)
                end
            end
        end

        -- 1. Check SAIMAI TRUNK to list all Garage cars that currently hold sellable items
        local carsQueue = {}
        if VehicleTrunk and VehicleTrunk:IsA("RemoteFunction") then
            local cab = findNearestSaimaiCabinet(refs.cabinetPos)
            local cabPos = getCabInteractPos(cab, refs.cabinetPos)
            local hrpCab = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrpCab and not spawnedAtMarketEntry and (Vector2.new(hrpCab.Position.X - cabPos.X, hrpCab.Position.Z - cabPos.Z)).Magnitude > 220 then
                if not K.TravelToFishingBridgeByVehicle() then
                    return false
                end
                cab = findNearestSaimaiCabinet(refs.cabinetPos)
                cabPos = getCabInteractPos(cab, refs.cabinetPos)
                hrpCab = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            end
            if hrpCab and (Vector2.new(hrpCab.Position.X - cabPos.X, hrpCab.Position.Z - cabPos.Z)).Magnitude <= 235 then
                K.WalkAndSprintTo(cabPos, 5.5)
                cab = findNearestSaimaiCabinet(cabPos) or cab
                if cab then
                    local cars = openSaimaiCabinet(cab)
                    if type(cars) ~= "table" then
                        K.WalkAndSprintTo(getCabInteractPos(cab, cabPos), 3.5)
                        cars = openSaimaiCabinet(cab)
                    end
                    if type(cars) == "table" then
                        for _, car in ipairs(cars) do
                            local slotKey = tostring(car.slot or car.model)
                            local modelName = tostring(car.model or "")
                            local labelName = tostring(car.label or "")
                            local used = tonumber(car.used) or 0
                            if used > 0 then
                                local okOpen, openRes = false, nil
                                for openTry = 1, 3 do
                                    RemoteGate.waitCooldown("trunkOpen", 0.28)
                                    okOpen, openRes = safeInvoke(VehicleTrunk, 6, "openGarage", cab, slotKey)
                                    if okOpen and type(openRes) == "table" and openRes.ok and type(openRes.state) == "table" then
                                        break
                                    end
                                    task.wait(0.30)
                                end
                                local hasSellable = false
                                if okOpen and type(openRes) == "table" and openRes.ok and type(openRes.state) == "table" and type(openRes.state.items) == "table" then
                                    for itemId, qty in pairs(openRes.state.items) do
                                        if (tonumber(qty) or 0) > 0 and (sellIdSet[itemId] or (itemId == "Carrot" and checkCarrotInTrunk)) then
                                            if itemId == "Carrot" and not sellIdSet["Carrot"] then
                                                sellIdSet["Carrot"] = true
                                                table.insert(sellIds, "Carrot")
                                            end
                                            hasSellable = true
                                            break
                                        end
                                    end
                                elseif used > 0 then
                                    -- Fallback: if openGarage hit rate-limit/timeout on a non-empty trunk, still queue the car so it is not skipped
                                    hasSellable = true
                                end
                                if hasSellable then
                                    table.insert(carsQueue, { slotKey = slotKey, modelName = modelName, label = labelName, used = used })
                                end
                            end
                        end
                        closeVehicleTrunkSafe()
                    end
                end
            end
        end

        -- First car = most loaded; prepend already-spawned Market car if present; fallback bag-only if empty
        table.sort(carsQueue, function(a, b) return a.used > b.used end)
        if spawnedAtMarketEntry then
            table.insert(carsQueue, 1, spawnedAtMarketEntry)
        end
        if #carsQueue == 0 and hasAnySellableInBag() then
            table.insert(carsQueue, { slotKey = nil, modelName = nil, label = nil, used = 0 })
        end
        if #carsQueue == 0 then return true end

        for idx, carTarget in ipairs(carsQueue) do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end

            local isFirst = (idx == 1)
            local isLast = (idx == #carsQueue)
            local prefNames = nil
            if (carTarget.modelName and carTarget.modelName ~= "") or (carTarget.slotKey and carTarget.slotKey ~= "") then
                prefNames = {}
                if carTarget.modelName and carTarget.modelName ~= "" then prefNames[carTarget.modelName] = true end
                if carTarget.slotKey and carTarget.slotKey ~= "" then prefNames[carTarget.slotKey] = true end
                if carTarget.label and carTarget.label ~= "" then prefNames[carTarget.label] = true end
            end

            -- First car spawns at Spawner4 near Fishing (or uses existing Market car / nearest Spawner if bag-only); subsequent cars spawn at Spawner11 near Market
            local spawnRefPos = refs.spawnerPos
            local spawnStoreRefPos = refs.storePos
            local hrpFirst = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            local useWalkSpawn = hrpFirst ~= nil and (Vector2.new(hrpFirst.Position.X - spawnRefPos.X, hrpFirst.Position.Z - spawnRefPos.Z)).Magnitude <= 220
            local veh = nil
            if carTarget.alreadySpawned then
                local existingNow = Workspace:FindFirstChild(vehName)
                if existingNow and not K.IsVehicleInWater(existingNow) then
                    veh = existingNow
                end
            end
            if carTarget.slotKey == nil and not carTarget.alreadySpawned and hrpFirst and (Vector2.new(hrpFirst.Position.X - spawnRefPos.X, hrpFirst.Position.Z - spawnRefPos.Z)).Magnitude > 220 then
                local nearSp = K.FindNearestSpawnerModel(hrpFirst.Position, 220)
                if nearSp then
                    local ip = nearSp:FindFirstChild("InteractionPart")
                    spawnRefPos = (ip and ip:IsA("BasePart")) and ip.Position or nearSp:GetPivot().Position
                    useWalkSpawn = true
                else
                    spawnRefPos = SAFEZONE_GARAGE_POS
                    spawnStoreRefPos = SAFEZONE_STORE6_POS
                    useWalkSpawn = false
                end
            end
            if not isFirst or carTarget.alreadySpawned then
                local mSpawner = K.FindNearestSpawnerModel(marketNpcPos, 2500)
                local mStore = K.FindNearestStoreModel(marketNpcPos, 2500)
                if mSpawner then
                    local ip = mSpawner:FindFirstChild("InteractionPart")
                    spawnRefPos = (ip and ip:IsA("BasePart")) and ip.Position or mSpawner:GetPivot().Position
                else
                    spawnRefPos = refs.marketSpawnerPos
                end
                if mStore then
                    local ip = mStore:FindFirstChild("InteractionPart")
                    spawnStoreRefPos = (ip and ip:IsA("BasePart")) and ip.Position or mStore:GetPivot().Position
                else
                    spawnStoreRefPos = refs.marketStorePos
                end
                local hrpNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                useWalkSpawn = hrpNow ~= nil and (Vector2.new(hrpNow.Position.X - spawnRefPos.X, hrpNow.Position.Z - spawnRefPos.Z)).Magnitude <= 220
            end

            if not veh then
                K.state.travelInfo = string.format("พาวรถไปขาย (%d/%d)...", idx, #carsQueue)
                veh = K.SpawnVehicleByCriteria({
                    refPos = spawnRefPos,
                    fallbackPos = spawnRefPos,
                    storeRefPos = spawnStoreRefPos,
                    preferredNames = prefNames,
                    preferWalk = useWalkSpawn,
                    allowFallbackAny = (carTarget.slotKey == nil),
                    maxExistingDist = 120,
                })
            end
            if not veh then
                K.state.lastError = "ไม่พบรถสำหรับขับไปขาย"
                return false
            end

            if not K.EnsureVehicleReady(veh) then return false end

            -- 2. Drive straight to spacious parking spot beside Market NPC (NEVER store car before unloading trunk)
            K.RefreshCoords()
            marketNpcPos = Coords.sellerPos
            local parkPos = K.FindSpaciousMarketParkSpot(marketNpcPos) or refs.marketParkPos

            K.state.travelInfo = string.format("ขับรถไปตลาดขายของ (%d/%d)...", idx, #carsQueue)
            local reachedMarket = false
            for driveTry = 1, 5 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                local curHrpDrv = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local curVeh = Workspace:FindFirstChild(vehName)
                local strandedFar = curVeh and curHrpDrv and ((curHrpDrv.Position - curVeh:GetPivot().Position).Magnitude > 120)
                if not curVeh or K.IsVehicleInWater(curVeh) or strandedFar then
                    K.state.impoundSynced = false
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                    curVeh = K.SpawnVehicleByCriteria({
                        refPos = spawnRefPos,
                        fallbackPos = spawnRefPos,
                        storeRefPos = spawnStoreRefPos,
                        preferredNames = prefNames,
                        forceRespawn = true,
                        preferWalk = curHrpDrv ~= nil and (Vector2.new(curHrpDrv.Position.X - spawnRefPos.X, curHrpDrv.Position.Z - spawnRefPos.Z)).Magnitude <= 220,
                        allowFallbackAny = (carTarget.slotKey == nil),
                        maxExistingDist = 120,
                    })
                    if not curVeh or not K.EnsureVehicleReady(curVeh) then break end
                    veh = curVeh
                end
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                local seat = K.EnterAndLockVehicle(curVeh)
                if seat then
                    -- Pass nil storeModel and disableGameGps so car parks near Market NPC using our own RoadRouter + PathfindingService
                    local okDrive, reason = K.DriveVehicleGpsTo(curVeh, seat, parkPos, 11, nil, { disableGameGps = true })
                    if okDrive then
                        reachedMarket = true
                        veh = curVeh
                        break
                    elseif reason == "BROKEN" or reason == "NO_FUEL" then
                        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                        K.EnsureVehicleReady(curVeh)
                    elseif reason == "DRIVER_LOST" or reason == "FAILED" then
                        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                        if driveTry >= 3 then
                            K.SpawnVehicleByCriteria({
                                refPos = spawnRefPos,
                                fallbackPos = spawnRefPos,
                                storeRefPos = spawnStoreRefPos,
                                preferredNames = prefNames,
                                forceRespawn = true,
                                preferWalk = false,
                                allowFallbackAny = (carTarget.slotKey == nil),
                                maxExistingDist = 120,
                            })
                        end
                    end
                end
                task.wait(0.3)
            end
            if not reachedMarket then return false end

            -- 3. Exit car, sell bag items first, then take items from THIS car's rear trunk -> sell until trunk & bag are empty
            local humExit = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if humExit and humExit.SeatPart then K.CleanExitAndResetControls(veh, humExit) end
            task.wait(0.05)

            local isBagOnlyCar = (carTarget.slotKey == nil and not carTarget.alreadySpawned)
            local trunkOpenFailCount, noWithdrawCount = 0, 0
            for _ = 1, 14 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                if hasAnySellableInBag() then
                    K.state.travelInfo = "กำลังขายของที่ตลาด..."
                    sellBagItemsAtMarket(sellIds)
                end
                if isBagOnlyCar and not hasAnySellableInBag() then
                    break
                end

                local curVehOut = Workspace:FindFirstChild(vehName) or veh
                if not (curVehOut and curVehOut.Parent) then
                    if not hasAnySellableInBag() then break end
                else
                    local trunkOk, withdrewAny, trunkHasMore = takeSellableItemsFromTrunk(curVehOut, sellIds)
                    if trunkOk then
                        trunkOpenFailCount = 0
                        if withdrewAny then
                            noWithdrawCount = 0
                            if hasAnySellableInBag() then
                                K.state.travelInfo = "กำลังนำของท้ายรถไปขาย..."
                                sellBagItemsAtMarket(sellIds)
                            end
                        end
                        if (not trunkHasMore) and (not hasAnySellableInBag()) then
                            break
                        end
                        if (not withdrewAny) and (not hasAnySellableInBag()) then
                            noWithdrawCount = noWithdrawCount + 1
                            if noWithdrawCount >= 2 then
                                break
                            end
                            if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVehOut, { requireEnabled = true }) end
                            task.wait(0.25)
                        end
                    else
                        trunkOpenFailCount = trunkOpenFailCount + 1
                        if trunkOpenFailCount >= 3 then
                            break
                        end
                        task.wait(0.25)
                    end
                end
            end

            -- 4. Now that THIS car's trunk is sold, store it at Store11 (near Market) if more cars remain, or drive last car back to Store4
            local destStorePos = refs.storePos
            local destStoreModel = K.FindNearestStoreModel(refs.storePos, 300)
            if not isLast then
                local marketStore = K.FindNearestStoreModel(marketNpcPos, 2500)
                if marketStore then
                    destStoreModel = marketStore
                    local ip = marketStore:FindFirstChild("InteractionPart")
                    destStorePos = (ip and ip:IsA("BasePart")) and ip.Position or marketStore:GetPivot().Position
                else
                    destStorePos = refs.marketStorePos
                end
                K.state.travelInfo = string.format("เก็บรถคันที่ %d ที่จุดเก็บใกล้ตลาด...", idx)
            else
                K.state.travelInfo = string.format("ขายครบทุกคันแล้ว — ขับรถกลับ Store4 (%d/%d)...", idx, #carsQueue)
            end

            local returnedOrStored = false
            for retTry = 1, 5 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                local curHrpRet = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local curVeh = Workspace:FindFirstChild(vehName)
                if not curVeh then
                    if curHrpRet and (Vector2.new(curHrpRet.Position.X - destStorePos.X, curHrpRet.Position.Z - destStorePos.Z)).Magnitude <= 140 then
                        returnedOrStored = true
                    elseif not isLast then
                        returnedOrStored = true
                    end
                    break
                end
                if K.IsVehicleInWater(curVeh) or (curHrpRet and (curHrpRet.Position - curVeh:GetPivot().Position).Magnitude > 120) then
                    K.state.impoundSynced = false
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                    break
                end
                if not K.EnsureVehicleReady(curVeh) then break end
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                local seat = K.EnterAndLockVehicle(curVeh)
                if seat then
                    local okDrive, reason = K.DriveVehicleGpsTo(curVeh, seat, destStorePos, 9.5, destStoreModel, { autoStore = true })
                    curHrpRet = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    local nearDestRet = curHrpRet and (Vector2.new(curHrpRet.Position.X - destStorePos.X, curHrpRet.Position.Z - destStorePos.Z)).Magnitude <= 140
                    if (okDrive and reason == "STORED") or (not Workspace:FindFirstChild(vehName) and nearDestRet) then
                        returnedOrStored = true
                        break
                    end
                    if okDrive then
                        local okStore = K.StoreVehicleAt(destStoreModel, curVeh, seat, destStorePos)
                        curHrpRet = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                        nearDestRet = curHrpRet and (Vector2.new(curHrpRet.Position.X - destStorePos.X, curHrpRet.Position.Z - destStorePos.Z)).Magnitude <= 140
                        if okStore or (not Workspace:FindFirstChild(vehName) and nearDestRet) then
                            returnedOrStored = true
                            break
                        end
                    elseif reason == "BROKEN" or reason == "NO_FUEL" then
                        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                        K.EnsureVehicleReady(curVeh)
                    elseif reason == "DRIVER_LOST" or reason == "FAILED" then
                        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        if hum and hum.SeatPart then K.CleanExitAndResetControls(curVeh, hum) end
                        if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(curVeh, { requireEnabled = true }) end
                    end
                end
                task.wait(0.3)
            end
            if isLast and not returnedOrStored then
                local curHrpEnd = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not curHrpEnd or (Vector2.new(curHrpEnd.Position.X - refs.storePos.X, curHrpEnd.Position.Z - refs.storePos.Z)).Magnitude > 235 then
                    K.TravelToFishingBridgeByVehicle()
                end
            end
        end

        K.InvalidateBankCache()
        K.state.lastError = ""
        local totalAfter = K.GetTotalMoney(true)
        local gain = math.max(0, totalAfter - moneyBefore)
        K.state.lastGain = gain
        K.state.totalProfit = (K.state.totalProfit or 0) + gain
        K.state.cycles = (K.state.cycles or 0) + 1
        K.Notify("Drive & Sell", string.format("ขับไปขายทั้งหมดสำเร็จ (+$%s)", formatNumber(gain)))
        task.spawn(pcall, K.TryTransferOnce)
        return true
    end

    function K.SellCarrotsOnly()
        if K.CountItem("Carrot") <= 0 then return true end
        local okDep, depStatus = K.TryDepositToSaimaiTrunk()
        if okDep and depStatus == "deposited_more_room" then
            return true
        end
        return K.DriveAndSellAllTrunksAndBag()
    end

    local function getPlotPendingSeconds(d, totalAge, dose, canDoWater, ferts)
        if d.age >= totalAge then return 0, "harvest" end
        if GardenRules.canWater(d) and canDoWater then return 0, "water" end
        if d.n > 0 and not d.fed and ferts >= 1 then return 0, "feed" end
        if d.n <= 0 then return (canDoWater and 0 or math.huge), "water" end
        local cap = math.min(totalAge, d.n * dose)
        return math.max(0, cap - d.age), "grow"
    end

    function K.HasPendingGardenWork()
        if getCfg().Auto_Carrot ~= true then return false end
        if not (GardenRules and GardenRequest) then return false end
        if os.clock() < (K.garden.retryAfter or 0) then return false end
        local st = K.garden.state
        if not st then return true end

        local hasCan = K.CountItem("GardenCan") >= 1
        local canWaterLeft = tonumber(st.can) or 0
        local canDoWater = (canWaterLeft > 0 or hasCan)
        local seeds = K.CountItem("CarrotSeed")
        local ferts = K.CountItem("GardenFertilizer")
        local totalPlots = type(st.plots) == "table" and #st.plots or 0
        local limit = GardenRules.limit or 6
        local totalAge = GardenRules.total or 360
        local dose = GardenRules.dose or 120

        if type(st.plots) == "table" then
            for _, p in ipairs(st.plots) do
                if not p.pos then return true end
            end
        end

        local livePlots = getOwnedLivePlots()
        if #livePlots == 0 then
            return totalPlots < limit and seeds >= 1
        end
        if totalPlots < limit and seeds >= 1 then
            return true
        end

        local readyCount = 0
        local minPendingRem = math.huge
        for _, d in ipairs(livePlots) do
            local rem = getPlotPendingSeconds(d, totalAge, dose, canDoWater, ferts)
            if rem <= 0 then
                readyCount = readyCount + 1
            elseif rem < minPendingRem then
                minPendingRem = rem
            end
        end

        if readyCount == 0 then return false end
        -- Batch all ready plots in a single bridge descent unless the next plot is > 120s away
        if readyCount >= #livePlots then return true end
        return minPendingRem > 120
    end

    function K.RunGardenCycle()
        if getCfg().Auto_Carrot ~= true then return false end
        if not (GardenRules and GardenRequest) then return false end
        if isGardenBlocked() then return false end

        local st = refreshGardenState(true)
        if not st then
            K.garden.retryAfter = os.clock() + 2.0
            return false
        end

        local function walkNear(targetPos, radius)
            if typeof(targetPos) ~= "Vector3" then return false end
            K.TouchProgress()
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            local rUse = radius or 8.6
            if (hrp.Position - targetPos).Magnitude <= rUse then return true end
            return K.WalkAndSprintTo(targetPos, rUse, { allowShore = true, isGarden = true })
        end

        local function isCloseToWaterEdge(pos, maxDistOverride)
            if typeof(pos) ~= "Vector3" or pos.Y >= 632.0 then return false end
            local wPos = (GardenRules.sea(pos))
            if typeof(wPos) ~= "Vector3" then return false end
            local scoopCap = maxDistOverride or math.max(5.5, (tonumber(GardenRules.scoopRadius) or 9) - 1.2)
            return Vector2.new(pos.X - wPos.X, pos.Z - wPos.Z).Magnitude <= scoopCap
        end

        local canCap = (GardenRules and tonumber(GardenRules.capacity)) or 6
        local function ensureWaterInCan(forceFill)
            K.TouchProgress()
            st = refreshGardenState(false) or st
            local canAmt = tonumber(st.can) or 0
            local needTarget = forceFill and canCap or 1
            if canAmt >= needTarget then return true end
            if K.CountItem("GardenCan") < 1 then return false end
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            K.state.phase = "GARDEN_FILL"
            if isCloseToWaterEdge(hrp.Position) then
                K.state.travelInfo = "กำลังตักน้ำใส่ถัง..."
                local okNow = performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                st = refreshGardenState("now") or st
                local nowAmt = tonumber(st.can) or 0
                if (okNow and nowAmt >= needTarget) or (not forceFill and nowAmt >= 1) or nowAmt >= canCap then
                    return true
                end
            end

            local triedSpots = { hrp.Position }
            for _ = 1, 3 do
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return false end
                K.state.phase = "GARDEN_FILL"
                K.state.travelInfo = "กำลังคำนวณจุดตักน้ำริมชายหาด..."
                local seaSpot = findNearestSeaRefillSpot(hrp.Position, triedSpots)
                if not seaSpot then break end
                table.insert(triedSpots, seaSpot)
                K.state.travelInfo = "กำลังเดินไปตักน้ำริมชายหาด..."
                if (hrp.Position - seaSpot).Magnitude > 2.2 then
                    K.WalkAndSprintTo(seaSpot, 2.0, { allowShore = true, isGarden = true })
                end
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local humNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if hrp and humNow and (not isCloseToWaterEdge(hrp.Position)) then
                    humNow:MoveTo(seaSpot)
                    local nudgeEnd = os.clock() + 2.2
                    while os.clock() < nudgeEnd and not isGardenBlocked() do
                        hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                        if not hrp or isCloseToWaterEdge(hrp.Position) then
                            break
                        end
                        task.wait(0.08)
                    end
                    humNow:Move(Vector3.zero)
                end
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if hrp and hrp.Position.Y < 632.0 and GardenRules.sea(hrp.Position) then
                    K.state.travelInfo = "กำลังตักน้ำใส่ถัง..."
                    local okFill = performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                    st = refreshGardenState("now") or st
                    local nowAmt = tonumber(st.can) or 0
                    if (okFill and nowAmt >= needTarget) or (not forceFill and nowAmt >= 1) or nowAmt >= canCap then
                        return true
                    end
                end
            end

            -- Fallback: if already standing within server sea() range (e.g. scoopRadius edge) try direct fill before backing off
            hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp and not isGardenBlocked() and hrp.Position.Y < 632.0 and GardenRules.sea(hrp.Position) then
                K.state.phase = "GARDEN_FILL"
                K.state.travelInfo = "กำลังตักน้ำใส่ถัง..."
                local okFallback = performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                st = refreshGardenState("now") or st
                local nowAmt = tonumber(st.can) or 0
                if (okFallback and nowAmt >= 1) or nowAmt >= 1 then
                    return true
                end
            end

            K.garden.retryAfter = os.clock() + 3.0
            if K.garden.lastMsg ~= "" then
                K.state.lastError = "ตักน้ำไม่สำเร็จ: " .. tostring(K.garden.lastMsg)
            end
            return false
        end
        K._EnsureWaterInCan = ensureWaterInCan

        -- 1. Harvest ready carrots
        local livePlots = getOwnedLivePlots()
        table.sort(livePlots, function(a, b)
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            return (a.pos - hrp.Position).Magnitude < (b.pos - hrp.Position).Magnitude
        end)
        local carrotBagCap = (GardenRules and tonumber(GardenRules.bag)) or 25
        local function clearCarrotBagForHarvest()
            K.state.phase = "GARDEN_SELL"
            K.state.travelInfo = "กระเป๋าแครอทเต็ม กำลังนำไปฝากตู้ SAIMAI TRUNK..."
            local okDep, depStatus = K.TryDepositToSaimaiTrunk({ sellIfTrunksFull = true })
            if okDep and depStatus == "deposited_more_room" then
                return true
            end
            if depStatus == "all_trunks_full" then
                K.state.travelInfo = "ท้ายรถเต็มทั้งหมด กำลังขับไปขายของ..."
                return K.DriveAndSellAllTrunksAndBag()
            end
            return false
        end

        for _, d in ipairs(livePlots) do
            if isGardenBlocked() then return false end
            if d.age >= (GardenRules.total or 360) then
                if K.CountItem("Carrot") >= carrotBagCap then
                    if not clearCarrotBagForHarvest() then
                        K.garden.retryAfter = os.clock() + 2.5
                        break
                    end
                    if isGardenBlocked() then return false end
                end
                K.state.phase = "GARDEN_HARVEST"
                K.state.travelInfo = "กำลังเดินไปเก็บเกี่ยวแครอท..."
                if walkNear(d.pos, 8.6) then
                    K.state.travelInfo = "กำลังเก็บเกี่ยวแครอท..."
                    performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3, d.pos)
                    if tostring(K.garden.lastMsg or ""):find("กระเป๋าเต็ม", 1, true) then
                        if clearCarrotBagForHarvest() and not isGardenBlocked() then
                            K.state.phase = "GARDEN_HARVEST"
                            K.state.travelInfo = "กำลังเดินกลับมาเก็บเกี่ยวแครอท..."
                            if walkNear(d.pos, 8.6) then
                                K.state.travelInfo = "กำลังเก็บเกี่ยวแครอท..."
                                performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3, d.pos)
                            end
                        else
                            K.garden.retryAfter = os.clock() + 2.5
                            break
                        end
                    end
                end
            end
        end

        -- 2. Pre-compute cluster spots & restore/plant all needed plots in one trip
        st = refreshGardenState(true) or st
        local reservedSpots = {}
        local unplacedIds = {}
        if type(st.plots) == "table" then
            for _, p in ipairs(st.plots) do
                if not p.pos and p.id then
                    table.insert(unplacedIds, p.id)
                end
            end
        end
        local curPlotCount = type(st.plots) == "table" and #st.plots or 0
        local maxNewPlants = math.min((GardenRules.limit or 6) - curPlotCount, K.CountItem("CarrotSeed"))
        local totalNeeded = #unplacedIds + math.max(0, maxNewPlants)
        if totalNeeded > 0 then
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                K.state.phase = "GARDEN_PLAN"
                K.state.travelInfo = "กำลังคำนวณพื้นที่วางแปลงแครอทล่วงหน้า..."
                local plannedSpots, standHub = planCarrotCluster(hrp.Position, totalNeeded, reservedSpots)
                if #plannedSpots > 0 then
                    if standHub then
                        K.state.travelInfo = "กำลังเดินไปยังจุดศูนย์กลางแปลงแครอท..."
                        walkNear(standHub, 3.0)
                    end
                    local spotIdx = 1
                    for _, pid in ipairs(unplacedIds) do
                        if isGardenBlocked() then return false end
                        local spot = plannedSpots[spotIdx]
                        if not spot then break end
                        spotIdx = spotIdx + 1
                        table.insert(reservedSpots, spot)
                        K.state.phase = "GARDEN_RESTORE"
                        K.state.travelInfo = "กำลังวางแปลงแครอทคืน..."
                        if walkNear(spot, 8.6) then
                            performGardenAction("restore", { pos = spot, id = pid }, (GardenRules.duration and GardenRules.duration.restore) or 1, spot)
                        end
                    end
                    for _ = 1, math.max(0, maxNewPlants) do
                        if isGardenBlocked() then return false end
                        local spot = plannedSpots[spotIdx]
                        if not spot then
                            K.garden.retryAfter = os.clock() + 3.0
                            break
                        end
                        spotIdx = spotIdx + 1
                        table.insert(reservedSpots, spot)
                        K.state.phase = "GARDEN_PLANT"
                        K.state.travelInfo = string.format("กำลังปลูกแครอท (%d/6)...", curPlotCount + 1)
                        if walkNear(spot, 8.6) then
                            local okPlant = performGardenAction("plant", { pos = spot, id = nil }, (GardenRules.duration and GardenRules.duration.plant) or 5, spot)
                            if not okPlant then break end
                            curPlotCount = curPlotCount + 1
                            K.fish.currentSpot = nil
                        else
                            break
                        end
                    end
                else
                    K.garden.retryAfter = os.clock() + 3.0
                end
            end
        end

        -- 3. Water & fertilize all owned plots
        livePlots = getOwnedLivePlots()
        table.sort(livePlots, function(a, b)
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            return (a.pos - hrp.Position).Magnitude < (b.pos - hrp.Position).Magnitude
        end)
        local fillFailedThisCycle = false
        for _, d in ipairs(livePlots) do
            if isGardenBlocked() then return false end
            if GardenRules.canWater(d) and not fillFailedThisCycle then
                if not ensureWaterInCan() then
                    fillFailedThisCycle = true
                    K.garden.retryAfter = math.max(K.garden.retryAfter or 0, os.clock() + 3.0)
                else
                    K.state.phase = "GARDEN_WATER"
                    K.state.travelInfo = "กำลังเดินไปรดน้ำแครอท..."
                    if walkNear(d.pos, 8.6) then
                        K.state.travelInfo = "กำลังรดน้ำแครอท..."
                        local okW = performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3, d.pos)
                        if okW then
                            d.n = d.n + 1
                            st = K.garden.state or refreshGardenState(false) or st
                        end
                    end
                end
            end
            if d.n > 0 and not d.fed and K.CountItem("GardenFertilizer") >= 1 then
                K.state.phase = "GARDEN_FEED"
                K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                if walkNear(d.pos, 8.6) then
                    K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                    performGardenAction("feed", d.model.Name, (GardenRules.duration and GardenRules.duration.feed) or 2, d.pos)
                end
            end
        end

        -- 3.5. Final sweep: if any remaining plot is ready or within <= 20s, finish it in this same trip
        local totalAge = GardenRules.total or 360
        local dose = GardenRules.dose or 120
        for _ = 1, 2 do
            if isGardenBlocked() then return false end
            st = refreshGardenState(false) or st
            livePlots = getOwnedLivePlots()
            local canDoWater = (not fillFailedThisCycle) and ((tonumber(st.can) or 0) > 0 or K.CountItem("GardenCan") >= 1)
            local ferts = K.CountItem("GardenFertilizer")
            local minRem = math.huge
            local hasImmediate = false
            for _, d in ipairs(livePlots) do
                local rem = getPlotPendingSeconds(d, totalAge, dose, canDoWater, ferts)
                if rem <= 0 then
                    hasImmediate = true
                elseif rem < minRem then
                    minRem = rem
                end
            end
            if not hasImmediate and minRem <= 20 then
                K.state.phase = "GARDEN_WAIT"
                K.state.travelInfo = string.format("รออีก %.0f วิ เพื่อจัดการแครอทให้ครบทุกแปลง...", minRem)
                local waitUntil = os.clock() + minRem + 0.15
                while os.clock() < waitUntil do
                    if isGardenBlocked() then return false end
                    K.TouchProgress()
                    waitGardenPulse(math.min(0.25, math.max(0.02, waitUntil - os.clock())))
                end
                st = refreshGardenState("now") or st
                livePlots = getOwnedLivePlots()
                hasImmediate = true
            end
            if not hasImmediate then break end

            for _, d in ipairs(livePlots) do
                if isGardenBlocked() then return false end
                if d.age >= totalAge and walkNear(d.pos, 8.6) then
                    K.state.phase = "GARDEN_HARVEST"
                    K.state.travelInfo = "กำลังเก็บเกี่ยวแครอท..."
                    performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3, d.pos)
                    if tostring(K.garden.lastMsg or ""):find("กระเป๋าเต็ม", 1, true) then
                        if clearCarrotBagForHarvest() and not isGardenBlocked() and walkNear(d.pos, 8.6) then
                            performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3, d.pos)
                        else
                            break
                        end
                    end
                end
            end
            st = refreshGardenState(false) or st
            curPlotCount = type(st.plots) == "table" and #st.plots or 0
            local sweepNeed = math.min((GardenRules.limit or 6) - curPlotCount, K.CountItem("CarrotSeed"))
            if sweepNeed > 0 then
                local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local sweepSpots, sweepHub = planCarrotCluster(hrp.Position, sweepNeed, reservedSpots)
                    if sweepHub then walkNear(sweepHub, 3.0) end
                    for _, spot in ipairs(sweepSpots) do
                        if isGardenBlocked() then return false end
                        table.insert(reservedSpots, spot)
                        K.state.phase = "GARDEN_PLANT"
                        K.state.travelInfo = string.format("กำลังปลูกแครอท (%d/6)...", curPlotCount + 1)
                        if walkNear(spot, 8.6) then
                            if not performGardenAction("plant", { pos = spot, id = nil }, (GardenRules.duration and GardenRules.duration.plant) or 5, spot) then break end
                            curPlotCount = curPlotCount + 1
                        else
                            break
                        end
                    end
                end
            end
            livePlots = getOwnedLivePlots()
            for _, d in ipairs(livePlots) do
                if isGardenBlocked() then return false end
                if GardenRules.canWater(d) and not fillFailedThisCycle then
                    if not ensureWaterInCan() then
                        fillFailedThisCycle = true
                        K.garden.retryAfter = math.max(K.garden.retryAfter or 0, os.clock() + 3.0)
                        break
                    end
                    if walkNear(d.pos, 8.6) then
                        K.state.phase = "GARDEN_WATER"
                        K.state.travelInfo = "กำลังรดน้ำแครอท..."
                        performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3, d.pos)
                        d.n = d.n + 1
                        st = K.garden.state or refreshGardenState(false) or st
                    end
                end
                if d.n > 0 and not d.fed and K.CountItem("GardenFertilizer") >= 1 and walkNear(d.pos, 8.6) then
                    K.state.phase = "GARDEN_FEED"
                    K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                    performGardenAction("feed", d.model.Name, (GardenRules.duration and GardenRules.duration.feed) or 2, d.pos)
                end
            end
        end

        -- 4. Top off watering can at beach ONLY if live plots still need watering AND not warping away to shop/market
        st = refreshGardenState(false) or st
        livePlots = getOwnedLivePlots()
        local anyNeedsWaterFuture = false
        for _, d in ipairs(livePlots) do
            if (tonumber(d.n) or 0) < 3 then
                anyNeedsWaterFuture = true
                break
            end
        end
        local aboutToWarpAway = isFishFull() or (K.CountItem("Balt") <= 2) or (K.CountItem("Carrot") >= math.max(1, carrotBagCap - 3))
        if not fillFailedThisCycle and anyNeedsWaterFuture and not aboutToWarpAway and (tonumber(st.can) or 0) <= 2 and K.CountItem("GardenCan") >= 1 then
            ensureWaterInCan(true)
        end

        return not fillFailedThisCycle
    end

    local eatLatchActive = false

    local function buyCokeFromVending()
        local payablePre = K.GetPayableMoney(true)
        if payablePre < COKE_PRICE then
            K.SetNoMoneyCooldown("coke_eat", COKE_PRICE, 15, payablePre)
            return false, "insufficient_funds"
        end
        local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(COKE_PRICE)
        if not okOpen then
            K.CloseVendingUI()
            if accountOrErr == "insufficient_funds" then
                K.SetNoMoneyCooldown("coke_eat", COKE_PRICE, 15)
            end
            return false, tostring(accountOrErr)
        end
        local money = tonumber(balance) or 0
        if money < COKE_PRICE then
            K.CloseVendingUI()
            K.SetNoMoneyCooldown("coke_eat", COKE_PRICE, 15, money)
            return false, "no_cash_for_coke"
        end

        local maxCoke = K.GetLimit("Coke")
        local curCoke = K.CountItem("Coke")
        local space = math.max(0, maxCoke - curCoke)
        local needFor92 = math.max(1, math.ceil((92 - getHunger()) / COKE_HUNGER_GAIN))
        local wantQty = math.max(needFor92, math.min(space, 20))
        local qty = math.min(wantQty, space, math.floor(money / COKE_PRICE))
        if qty < 1 then K.CloseVendingUI(); return false, "bag_full_or_no_cash" end

        local okBuy, resBuy = K.VendingBuyCart({ { id = "Coke", qty = qty } }, accountOrErr, receipt)
        K.CloseVendingUI()
        local okBought = (okBuy and type(resBuy) == "table" and resBuy.ok == true) or K.CountItem("Coke") > curCoke
        return okBought, type(resBuy) == "table" and resBuy.msg or nil
    end

    -- Background concurrent drinker: triggers at Hunger < 30%, drinks Coke up to >= 90% WITHOUT stopping fishing.
    -- Pauses momentarily during active fishGame minigame and respects server SM_B_EatEnd cooldown.
    task.spawn(function()
        while K.running and not K.panicTriggered do
            if K.state.enabled and K.state.autoEat and K.IsAlive() then
                local h = getHunger()
                if h < 30 then
                    eatLatchActive = true
                elseif h >= 90 then
                    eatLatchActive = false
                end

                if eatLatchActive and K.CountItem("Coke") > 0 and UseSkinItem and UseSkinItem:IsA("RemoteFunction") then
                    local ch = LocalPlayer.Character
                    local eatEnd = ch and tonumber(ch:GetAttribute("SM_B_EatEnd")) or 0
                    local canDrinkNow = ch and ch.Parent
                        and not K.state.isGliding
                        and not K.fish.inGame
                        and ch:GetAttribute("SaimaiRagdoll") ~= true
                        and LocalPlayer:GetAttribute("SaimaiCuffed") ~= true
                        and LocalPlayer:GetAttribute("SaimaiInLobby") ~= true
                        and eatEnd <= Workspace:GetServerTimeNow()

                    if canDrinkNow then
                        K.state.isEating = true
                        local hBefore = getHunger()
                        local cBefore = K.CountItem("Coke")
                        RemoteGate.waitCooldown("useCoke", 0.45)
                        if K.state.enabled and K.state.autoEat and not K.fish.inGame and not K.state.isGliding and K.CountItem("Coke") > 0 then
                            safeInvoke(UseSkinItem, 5, "Coke")
                            local waitEnd = os.clock() + 1.8
                            while K.state.enabled and K.running and not K.panicTriggered and os.clock() < waitEnd do
                                local curCh = LocalPlayer.Character
                                local curEatEnd = curCh and tonumber(curCh:GetAttribute("SM_B_EatEnd")) or 0
                                if curEatEnd > Workspace:GetServerTimeNow() then
                                    task.wait(0.08)
                                elseif getHunger() > hBefore + 1 or K.CountItem("Coke") < cBefore then
                                    break
                                else
                                    task.wait(0.08)
                                end
                            end
                        end
                        K.state.isEating = false
                    else
                        task.wait(0.1)
                    end
                else
                    K.state.isEating = false
                    task.wait(0.2)
                end
            else
                eatLatchActive = false
                K.state.isEating = false
                task.wait(0.3)
            end
        end
        K.state.isEating = false
    end)

    -- Interrupts fishing ONLY when Coke == 0 AND Hunger < 30% AND we can afford Coke
    local function checkAndEat()
        if not (K.state.enabled and K.state.autoEat and K.running and not K.panicTriggered and K.IsAlive()) then
            return false
        end
        if getHunger() >= 30 then
            return false
        end
        eatLatchActive = true
        if K.CountItem("Coke") > 0 then
            -- Have Coke in bag: background drinker handles it concurrently without stopping fishing!
            return false
        end
        if K.IsNoMoneyBlocked("coke_eat", COKE_PRICE, false) then
            return false
        end
        local payableMoney = K.GetPayableMoney(true)
        if payableMoney < COKE_PRICE then
            K.SetNoMoneyCooldown("coke_eat", COKE_PRICE, 15, payableMoney)
            K.state.lastNoCashEatAt = os.clock()
            return false
        end
        if not (UseSkinItem and UseSkinItem:IsA("RemoteFunction")) then return false end

        K.state.isEating = true
        local prevPhase = K.state.phase
        K.state.phase = "AUTO_EAT"
        if (K.fish.casting or K.fish.inGame) and RPSet2Request then
            pcall(function() RPSet2Request:InvokeServer("fishStop") end)
            K.fish.casting = false
            K.fish.inGame = false
            K.fish.activeToken = nil
        end

        K.state.travelInfo = "โค้กหมด กำลังไปซื้อที่ตู้..."
        local bought = K.RetryUntil({
            name = "BuyCokeEat",
            interval = 0.5,
            maxAttempts = 4,
            rateLimitKey = "vendingReq",
            verifyGoal = function()
                return K.CountItem("Coke") > 0
            end,
            recover = function()
                K.CloseVendingUI()
            end,
            action = function()
                local okBuy, msgBuy = buyCokeFromVending()
                if okBuy or K.CountItem("Coke") > 0 then
                    return true, "bought"
                end
                if msgBuy == "insufficient_funds" or msgBuy == "no_cash_for_coke" then
                    return false, "no_cash_for_coke"
                end
                return false, tostring(msgBuy or "buy_coke_retry")
            end,
            verify = function(ok, res)
                if ok or K.CountItem("Coke") > 0 then return true end
                if res == "no_cash_for_coke" or res == "insufficient_funds" then return false, "insufficient_funds" end
                return false, tostring(res)
            end,
        })
        if not bought and K.CountItem("Coke") <= 0 then
            K.state.lastNoCashEatAt = os.clock()
            K.SetNoMoneyCooldown("coke_eat", COKE_PRICE, 15)
        end

        K.state.isEating = false
        K.state.travelInfo = ""
        if K.state.enabled and prevPhase ~= "AUTO_EAT" then
            K.state.phase = "TP_TO_FISH"
        elseif not K.state.enabled then
            K.state.phase = "IDLE"
        end
        return bought or K.CountItem("Coke") > 0
    end

    local function topUpSupplies(minBaitThreshold, includeCoke, forceCarrot)
        local cfgNow = getCfg()
        local wantFishing = (cfgNow.Auto_Fishing ~= false)
        if wantFishing and not RPSet2Request then return false, "no_rpset2" end
        local minBait = math.max(1, tonumber(minBaitThreshold) or 1)
        local wantCoke = (includeCoke == true and K.state.autoEat == true)
        local wantCarrot = ((includeCoke == true or forceCarrot == true) and cfgNow.Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil)

        local curRod = (not wantFishing) or (K.CountItem("RodLv1") >= 1)
        local curBait = wantFishing and K.CountItem("Balt") or 999
        local curCoke = K.CountItem("Coke")
        local maxCokeLimit = K.GetLimit("Coke") or 20
        local cokeRestockAt = wantCoke and 10 or 5
        local needCokeNow = wantCoke and curCoke <= cokeRestockAt and curCoke < maxCokeLimit
        local curMoney = K.GetPayableMoney(true)
        local needGardenNow = wantCarrot and (
            (K.CountItem("GardenCan") < 1 and curMoney >= 500)
            or (K.CountItem("CarrotSeed") < 6 and curMoney >= 60)
            or (K.CountItem("GardenFertilizer") < 6 and curMoney >= 80)
        )
        local needBaitNow = wantFishing and (curBait < minBait)
        if curRod and not needBaitNow and not (needCokeNow and curMoney >= 100) and not needGardenNow then
            return true
        end

        -- Pre-warp affordability guard: compute exact mandatory floor BEFORE warping to Vending
        local mandatoryCost = 0
        if not curRod then mandatoryCost = mandatoryCost + 500 end
        if curBait <= 0 then mandatoryCost = mandatoryCost + 20 end
        if mandatoryCost > 0 and curMoney < mandatoryCost then
            K.SetNoMoneyCooldown("vending_gear", mandatoryCost, 15, curMoney)
            return false, "insufficient_funds"
        end
        if mandatoryCost > 0 and K.IsNoMoneyBlocked("vending_gear", mandatoryCost, false) then
            return false, "insufficient_funds"
        end

        local canBuyAny = false
        if not curRod and curMoney >= (500 + (curBait <= 0 and 20 or 0)) then canBuyAny = true end
        if needBaitNow and curMoney >= 20 then canBuyAny = true end
        if needCokeNow and curMoney >= 100 then canBuyAny = true end
        if needGardenNow then canBuyAny = true end
        if not canBuyAny then
            if curRod and curBait > 0 then
                return true, "has_min_gear"
            end
            K.SetNoMoneyCooldown("vending_gear", math.max(20, mandatoryCost), 15, curMoney)
            return false, "insufficient_funds"
        end

        return K.RetryUntil({
            name = "TopUpSupplies",
            interval = 0.7,
            maxAttempts = 8,
            rateLimitKey = "vendingReq",
            recover = function()
                K.CloseVendingUI()
                if K.UnstickFromUnderVehicle then
                    K.UnstickFromUnderVehicle(nil, { requireEnabled = true })
                end
            end,
            action = function()
                local bagRod = K.CountItem("RodLv1") >= 1
                local bagBait = K.CountItem("Balt")
                local bagCoke = K.CountItem("Coke")
                local maxCoke = math.min(K.GetLimit("Coke") or 20, 20)
                local needCoke = (wantCoke and bagCoke <= 10 and bagCoke < maxCoke) and math.max(0, maxCoke - bagCoke) or 0

                local bagCan = K.CountItem("GardenCan")
                local bagSeed = K.CountItem("CarrotSeed")
                local bagFert = K.CountItem("GardenFertilizer")
                local needCan = (wantCarrot and bagCan < 1) and 1 or 0
                local needSeed = (wantCarrot and bagSeed < 6) and math.max(0, 18 - bagSeed) or 0
                local needFert = (wantCarrot and bagFert < 6) and math.max(0, 18 - bagFert) or 0
                local moneyNow = K.GetPayableMoney(true)
                local wantGardenBuy = (needCan > 0 and moneyNow >= 500) or (needSeed > 0 and moneyNow >= 60) or (needFert > 0 and moneyNow >= 80)

                if bagRod and bagBait >= minBait and (needCoke == 0 or moneyNow < 100) and not wantGardenBuy then
                    return true, "bag_ready"
                end

                local hasRod, baitCount = bagRod, bagBait
                if not bagRod or bagBait < minBait then
                    RemoteGate.waitCooldown("fishState", 0.45)
                    local ok, st = safeInvoke(RPSet2Request, 6, "fishState")
                    if not (ok and type(st) == "table" and st.ok ~= false and st.level ~= nil) then
                        return false, "fishState_busy"
                    end
                    hasRod = bagRod or (((st.rods or {})[1] or {}).owned == true) or (tonumber(st.rodLevel) or 0) >= 1
                    baitCount = math.max(bagBait, tonumber(((st.baits or {})[1] or {}).count) or tonumber(st.bait) or 0)
                end
                if hasRod and baitCount >= minBait and (needCoke == 0 or moneyNow < 100) and not wantGardenBuy then
                    return true, "state_ready"
                end

                local critFloor = (not hasRod and 500 or 0) + (baitCount <= 0 and 20 or 0)
                if critFloor > 0 and moneyNow < critFloor then
                    K.SetNoMoneyCooldown("vending_gear", critFloor, 15, moneyNow)
                    return false, not hasRod and "no_cash_for_rod" or "no_cash_for_bait"
                end

                local canBuyAnyIn = (not hasRod and moneyNow >= (500 + (baitCount <= 0 and 20 or 0)))
                    or (baitCount < minBait and moneyNow >= 20)
                    or (needCoke > 0 and moneyNow >= 100)
                    or wantGardenBuy
                if not canBuyAnyIn then
                    if hasRod and baitCount > 0 then
                        return true, "has_min_gear"
                    end
                    K.SetNoMoneyCooldown("vending_gear", math.max(20, critFloor), 15, moneyNow)
                    return false, "insufficient_funds"
                end

                K.state.phase = "BUY_FISH_GEAR"
                K.state.travelInfo = "กำลังแวะเติมอุปกรณ์/เหยื่อ/โค้ก/แครอท..."
                local minCost = critFloor
                if minCost == 0 and baitCount < minBait then minCost = 20 end
                if minCost == 0 and needCoke > 0 then minCost = 100 end
                if minCost == 0 and wantGardenBuy then
                    minCost = (needCan > 0 and 500 or 0) + (needSeed > 0 and 60 or 0)
                    if minCost == 0 then minCost = 80 end
                end
                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(math.max(20, minCost))
                if not okOpen then
                    K.CloseVendingUI()
                    if accountOrErr == "insufficient_funds" then
                        K.SetNoMoneyCooldown("vending_gear", math.max(20, minCost), 15)
                        return false, not hasRod and "no_cash_for_rod" or (baitCount <= 0 and "no_cash_for_bait" or "insufficient_funds")
                    end
                    return false, tostring(accountOrErr)
                end

                local account = accountOrErr
                local money = tonumber(balance) or 0
                local maxBait = K.GetLimit("Balt")
                local needBait = (baitCount < math.max(minBait, 15)) and math.max(0, maxBait - baitCount) or 0
                -- Since we already traveled to Vending, bundle Coke (<= 10) & Garden supplies cleanly within real caps
                if K.state.autoEat == true and needCoke == 0 and bagCoke <= 10 and bagCoke < maxCoke then
                    needCoke = math.max(0, maxCoke - bagCoke)
                end
                if getCfg().Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil then
                    if bagCan < 1 then needCan = 1 end
                    if bagSeed < 6 then needSeed = math.max(needSeed, math.max(0, 18 - bagSeed)) end
                    if bagFert < 6 then needFert = math.max(needFert, math.max(0, 18 - bagFert)) end
                end

                if not hasRod and money < 500 then
                    K.CloseVendingUI()
                    K.SetNoMoneyCooldown("vending_gear", 500, 15, money)
                    return false, "no_cash_for_rod"
                end
                if baitCount <= 0 and needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
                    K.CloseVendingUI()
                    K.SetNoMoneyCooldown("vending_gear", 20, 15, money)
                    return false, "no_cash_for_bait"
                end
                if hasRod and baitCount > 0 and money < 20 and (needCoke <= 0 or money < 100) and not ((needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) then
                    K.CloseVendingUI()
                    return true, "has_min_gear"
                end

                local maxPerTx = (VendingConfig and tonumber(VendingConfig.MaxQuantity)) or 99
                local boughtAny = false
                local cokeBlocked = false
                local baitBaseTarget = math.max(0, math.min(needBait, 30 - baitCount))
                local seedBaseTarget = math.max(0, math.min(needSeed, 6 - bagSeed))
                local fertBaseTarget = math.max(0, math.min(needFert, 6 - bagFert))

                while K.running and not K.panicTriggered and K.state.enabled and ((not hasRod) or (needBait > 0 and money >= 20) or ((not cokeBlocked) and needCoke > 0 and money >= 100) or (needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) do
                    local cart, qtyMap, slotsLeft = {}, {}, maxPerTx
                    local function addCartItem(itemId, q)
                        if q <= 0 or slotsLeft <= 0 then return 0 end
                        local addQ = math.min(q, slotsLeft)
                        slotsLeft = slotsLeft - addQ
                        if qtyMap[itemId] then
                            qtyMap[itemId].qty = qtyMap[itemId].qty + addQ
                        else
                            local entry = { id = itemId, qty = addQ }
                            qtyMap[itemId] = entry
                            table.insert(cart, entry)
                        end
                        return addQ
                    end

                    -- Stage 1: Mandatory rod + minimum 30 bait so fishing never stalls
                    if not hasRod then
                        addCartItem("RodLv1", 1)
                        money = money - 500
                        hasRod = true
                    end
                    if baitBaseTarget > 0 and money >= 20 and slotsLeft > 0 then
                        local qB1 = addCartItem("Balt", math.min(baitBaseTarget, math.floor(money / 20)))
                        money = money - (qB1 * 20)
                        needBait = needBait - qB1
                        baitBaseTarget = baitBaseTarget - qB1
                    end
                    -- Stage 2: Essential Garden setup (Can + 6 Seeds + 6 Fertilizer) BEFORE filling extra 100 bait
                    if needCan > 0 and money >= 500 and slotsLeft > 0 then
                        local qC = addCartItem("GardenCan", 1)
                        money = money - (qC * 500)
                        needCan = needCan - qC
                    end
                    if seedBaseTarget > 0 and money >= 60 and slotsLeft > 0 then
                        local qS1 = addCartItem("CarrotSeed", math.min(seedBaseTarget, math.floor(money / 60)))
                        money = money - (qS1 * 60)
                        needSeed = needSeed - qS1
                        seedBaseTarget = seedBaseTarget - qS1
                    end
                    if fertBaseTarget > 0 and money >= 80 and slotsLeft > 0 then
                        local qF1 = addCartItem("GardenFertilizer", math.min(fertBaseTarget, math.floor(money / 80)))
                        money = money - (qF1 * 80)
                        needFert = needFert - qF1
                        fertBaseTarget = fertBaseTarget - qF1
                    end
                    -- Stage 3: Remaining Bait up to 100, Coke up to 20, extra Garden Seeds/Fertilizer up to 18
                    if needBait > 0 and money >= 20 and slotsLeft > 0 then
                        local qB2 = addCartItem("Balt", math.min(needBait, math.floor(money / 20)))
                        money = money - (qB2 * 20)
                        needBait = needBait - qB2
                    end
                    if (not cokeBlocked) and needCoke > 0 and money >= 100 and slotsLeft > 0 then
                        local qCk = addCartItem("Coke", math.min(needCoke, math.floor(money / 100)))
                        money = money - (qCk * 100)
                        needCoke = needCoke - qCk
                    end
                    if needSeed > 0 and money >= 60 and slotsLeft > 0 then
                        local qS2 = addCartItem("CarrotSeed", math.min(needSeed, math.floor(money / 60)))
                        money = money - (qS2 * 60)
                        needSeed = needSeed - qS2
                    end
                    if needFert > 0 and money >= 80 and slotsLeft > 0 then
                        local qF2 = addCartItem("GardenFertilizer", math.min(needFert, math.floor(money / 80)))
                        money = money - (qF2 * 80)
                        needFert = needFert - qF2
                    end

                    if #cart == 0 then break end
                    local okBuy, resBuy, nextReceipt = K.VendingBuyCart(cart, account, receipt)
                    receipt = nextReceipt
                    if not (okBuy and type(resBuy) == "table" and resBuy.ok) then
                        local errBuyMsg = tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "vending_buy_failed")
                        -- If Coke limit hit inside a bundled cart, drop Coke and retry remaining items immediately
                        if qtyMap["Coke"] and (not cokeBlocked) and (errBuyMsg:find("โค้ก", 1, true) or errBuyMsg:find("ถือได้สูงสุด", 1, true)) then
                            cokeBlocked = true
                            needCoke = 0
                            money = K.GetPayableMoney(true)
                            needCan = (wantCarrot and K.CountItem("GardenCan") < 1) and 1 or 0
                            needSeed = (wantCarrot and K.CountItem("CarrotSeed") < 6) and math.max(0, 18 - K.CountItem("CarrotSeed")) or 0
                            needFert = (wantCarrot and K.CountItem("GardenFertilizer") < 6) and math.max(0, 18 - K.CountItem("GardenFertilizer")) or 0
                            needBait = math.max(0, maxBait - K.CountItem("Balt"))
                        elseif not boughtAny then
                            K.CloseVendingUI()
                            local curPay = K.GetPayableMoney(true)
                            local stillNeedCritical = (K.CountItem("RodLv1") < 1) or (K.CountItem("Balt") < minBait)
                            local stillNeedCoke = (not cokeBlocked) and (wantCoke and K.CountItem("Coke") <= cokeRestockAt and K.CountItem("Coke") < maxCoke and curPay >= 100)
                            local stillNeedGarden = wantCarrot and (
                                (K.CountItem("GardenCan") < 1 and curPay >= 500)
                                or (K.CountItem("CarrotSeed") < 6 and curPay >= 60)
                                or (K.CountItem("GardenFertilizer") < 6 and curPay >= 80)
                            )
                            if not stillNeedCritical and not stillNeedCoke and not stillNeedGarden and K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0 then
                                return true, "has_min_gear"
                            end
                            return false, errBuyMsg
                        else
                            break
                        end
                    else
                        boughtAny = true
                    end
                end

                K.CloseVendingUI()
                if boughtAny then
                    return true, "bought"
                end
                if K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") >= minBait and (cokeBlocked or not wantCoke or K.CountItem("Coke") > cokeRestockAt or K.GetPayableMoney(false) < 100) then
                    return true, "has_min_gear"
                end
                return false, "gear_not_verified"
            end,
            verify = function(ok, res)
                local curPay = K.GetPayableMoney(false)
                local cokeMaxCap = math.min(K.GetLimit("Coke") or 20, 20)
                local cokeDone = (not wantCoke) or (K.CountItem("Coke") > cokeRestockAt) or (K.CountItem("Coke") >= cokeMaxCap) or (curPay < 100)
                local gardenDone = (not wantCarrot) or ((K.CountItem("GardenCan") >= 1 or curPay < 500) and (K.CountItem("CarrotSeed") >= 6 or curPay < 60))
                if K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0 and gardenDone and (ok and (cokeDone or res == "bag_ready" or res == "state_ready" or res == "bought" or res == "has_min_gear")) then
                    return true
                end
                if res == "no_cash_for_rod" or res == "no_cash_for_bait" or res == "insufficient_funds" then
                    return false, "insufficient_funds"
                end
                if not ok then return false, res end
                return false, "gear_not_verified"
            end,
        })
    end
    K.CheckAndEat = checkAndEat
    K.TopUpSupplies = topUpSupplies

    local function isSpotCrowded(standPos, minDist)
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                local ohrp = plr.Character:FindFirstChild("HumanoidRootPart")
                if ohrp then
                    local dXZ = (Vector2.new(ohrp.Position.X - standPos.X, ohrp.Position.Z - standPos.Z)).Magnitude
                    if dXZ < (minDist or 8.0) and math.abs(ohrp.Position.Y - standPos.Y) < 12 then
                        return true
                    end
                end
            end
        end
        return false
    end

    local cachedBridgeZoneRef, cachedBridgeSlots = nil, nil

    local function pickNearestUncrowdedBridgeSpot(fromPos)
        local carrotAnchor = nil
        local livePlots = getOwnedLivePlots()
        if #livePlots > 0 then
            local sum = Vector3.zero
            for _, lpData in ipairs(livePlots) do
                sum = sum + lpData.pos
            end
            carrotAnchor = sum / #livePlots
        else
            local st = K.garden.state or refreshGardenState(false)
            if type(st) == "table" and type(st.plots) == "table" then
                local sum, cnt = Vector3.zero, 0
                for _, p in ipairs(st.plots) do
                    if typeof(p.pos) == "Vector3" then
                        sum = sum + p.pos
                        cnt = cnt + 1
                    end
                end
                if cnt > 0 then carrotAnchor = sum / cnt end
            end
        end

        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)

        -- Rebuild static bridge geometry cache once per streamed SaimaiFishingZone instance
        local slots = (fz ~= nil and fz == cachedBridgeZoneRef) and cachedBridgeSlots or nil
        if not slots or #slots == 0 then
            local filter = {}
            if LocalPlayer.Character then table.insert(filter, LocalPlayer.Character) end
            for _, p in ipairs(Players:GetPlayers()) do
                if p.Character then table.insert(filter, p.Character) end
            end
            local rpGround = RaycastParams.new()
            rpGround.FilterType = Enum.RaycastFilterType.Exclude
            rpGround.FilterDescendantsInstances = filter
            rpGround.IgnoreWater = true
            local rpWater = RaycastParams.new()
            rpWater.FilterType = Enum.RaycastFilterType.Exclude
            rpWater.FilterDescendantsInstances = filter
            rpWater.IgnoreWater = false

            local cardinalDirs = { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) }
            local function isBridgeSurface(hit)
                if not (hit and hit.Normal.Y > 0.7 and hit.Position.Y >= 633.0 and hit.Position.Y <= 640.5) then
                    return false
                end
                local m = hit.Material
                if m == Enum.Material.Sand or m == Enum.Material.Grass or m == Enum.Material.Ground or m == Enum.Material.Water or m == Enum.Material.Mud then
                    return false
                end
                return true
            end

            local xMin = math.min(7180, math.floor(fzCenter.X - 75))
            local xMax = math.max(7316, math.ceil(fzCenter.X + 75))
            local zMin = math.min(-176, math.floor(fzCenter.Z - 48))
            local zMax = math.max(-55, math.ceil(fzCenter.Z + 48))

            local built = {}
            for x = xMin, xMax, 2.5 do
                for z = zMin, zMax, 2.5 do
                    local hit = Workspace:Raycast(Vector3.new(x, 650, z), Vector3.new(0, -25, 0), rpGround)
                    if isBridgeSurface(hit) then
                        local stand = hit.Position + Vector3.new(0, 3.0, 0)
                        if not RPSet2Config or RPSet2Config.inFishingZone(stand) then
                            local bestEdgeDist, bestWaterPos = nil, nil
                            for _, dir in ipairs(cardinalDirs) do
                                local deckIn = Workspace:Raycast(stand - dir * 1.5 + Vector3.new(0, 3, 0), Vector3.new(0, -8, 0), rpGround)
                                if deckIn and math.abs(deckIn.Position.Y - hit.Position.Y) <= 1.5 then
                                    local edgeDist = nil
                                    for _, ed in ipairs({ 2.0, 3.0, 4.0 }) do
                                        local deckOut = Workspace:Raycast(stand + dir * ed + Vector3.new(0, 3, 0), Vector3.new(0, -10, 0), rpGround)
                                        if not deckOut or deckOut.Position.Y < hit.Position.Y - 2.0 then edgeDist = ed; break end
                                    end
                                    if edgeDist then
                                        for _, wd in ipairs({ 8, 10, 6, 12, 14 }) do
                                            local wHit = Workspace:Raycast(stand + dir * wd + Vector3.new(0, 3, 0), Vector3.new(0, -34, 0), rpWater)
                                            if wHit and wHit.Material == Enum.Material.Water and (stand.Y - wHit.Position.Y) <= 28 then
                                                if not bestEdgeDist or edgeDist < bestEdgeDist then
                                                    bestEdgeDist = edgeDist
                                                    bestWaterPos = Vector3.new(wHit.Position.X, stand.Y, wHit.Position.Z)
                                                end
                                                break
                                            end
                                        end
                                    end
                                end
                            end
                            if bestWaterPos and bestEdgeDist then
                                local obsBlock = Workspace:Spherecast(stand - cardinalDirs[1] * 0.1 + Vector3.new(0, 0.4, 0), 0.85, Vector3.new(0, 1.5, 0), rpGround)
                                if not (obsBlock and obsBlock.Normal.Y < 0.45) then
                                    table.insert(built, { stand = stand, water = bestWaterPos, edgeDist = bestEdgeDist })
                                end
                            end
                        end
                    end
                end
            end
            slots = built
            local hrpNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if fz and #built >= 8 and hrpNow and (hrpNow.Position - fzCenter).Magnitude <= 250 then
                cachedBridgeZoneRef = fz
                cachedBridgeSlots = built
            end
        end

        local candidates = {}
        for _, radiusNeed in ipairs({ 8.0, 6.0, 4.0 }) do
            for _, s in ipairs(slots) do
                if not isSpotCrowded(s.stand, radiusNeed) then
                    local dCarrot = carrotAnchor and (Vector2.new(s.stand.X - carrotAnchor.X, s.stand.Z - carrotAnchor.Z)).Magnitude or 0
                    table.insert(candidates, { stand = s.stand, water = s.water, edgeDist = s.edgeDist, distCarrot = dCarrot })
                end
            end
            if #candidates > 0 then break end
        end

        if #candidates == 0 then
            return Vector3.new(7278.0, 636.7, -157.5), Vector3.new(7278.0, 636.7, -166.0), carrotAnchor
        end

        table.sort(candidates, function(a, b)
            if carrotAnchor then
                local bucketA = math.floor(a.distCarrot / 2.0)
                local bucketB = math.floor(b.distCarrot / 2.0)
                if bucketA ~= bucketB then return bucketA < bucketB end
                if a.edgeDist ~= b.edgeDist then return a.edgeDist < b.edgeDist end
                return a.distCarrot < b.distCarrot
            end
            if a.edgeDist ~= b.edgeDist then return a.edgeDist < b.edgeDist end
            return (a.stand - fromPos).Magnitude < (b.stand - fromPos).Magnitude
        end)

        -- Short same-bridge fast-accept or PathfindingService reachability confirmation (top 4 candidates)
        if typeof(fromPos) == "Vector3" and (fromPos - fzCenter).Magnitude <= 400 then
            local c1 = candidates[1]
            if (fromPos - c1.stand).Magnitude <= 14.0 and math.abs(fromPos.Y - c1.stand.Y) <= 2.5 then
                local rpLine = RaycastParams.new()
                rpLine.FilterType = Enum.RaycastFilterType.Exclude
                local exLine = {}
                if LocalPlayer.Character then table.insert(exLine, LocalPlayer.Character) end
                rpLine.FilterDescendantsInstances = exLine
                rpLine.IgnoreWater = true
                local diff = Vector3.new(c1.stand.X - fromPos.X, 0, c1.stand.Z - fromPos.Z)
                local blk = (diff.Magnitude > 0.5) and Workspace:Spherecast(Vector3.new(fromPos.X, fromPos.Y, fromPos.Z), 0.9, diff, rpLine) or nil
                if not (blk and blk.Normal.Y < 0.55) then
                    return c1.stand, c1.water, carrotAnchor
                end
            end

            for i = 1, math.min(#candidates, 4) do
                local c = candidates[i]
                local pCheck = PathfindingService:CreatePath({
                    AgentRadius = 1.6,
                    AgentHeight = 5.0,
                    AgentCanJump = false,
                    AgentCanClimb = false,
                    WaypointSpacing = 6,
                    Costs = { Water = math.huge, Mud = 10 },
                })
                local okP = pcall(function() pCheck:ComputeAsync(fromPos, c.stand) end)
                if okP and pCheck.Status == Enum.PathStatus.Success then
                    local wps = pCheck:GetWaypoints()
                    local lastP = wps and wps[#wps] and wps[#wps].Position
                    if lastP and math.abs((lastP.Y + 3.0) - c.stand.Y) <= 4.5 and (Vector2.new(lastP.X - c.stand.X, lastP.Z - c.stand.Z)).Magnitude <= 4.0 then
                        return c.stand, c.water, carrotAnchor
                    end
                end
            end
        end
        return candidates[1].stand, candidates[1].water, carrotAnchor
    end
    K.PickNearestUncrowdedBridgeSpot = pickNearestUncrowdedBridgeSpot
    K.PickBridgeSpot = pickNearestUncrowdedBridgeSpot

    local function handleDeath()
        K.state.phase = "RESPAWN"
        K.state.lastError = "ตัวละครตาย กำลังรอเกิดใหม่..."
        local deadSince, lastFireAt, reviveAttempts = os.clock(), 0, 0
        while K.state.enabled and K.running and not K.panicTriggered do
            if K.IsAlive() then
                K.state.travelInfo = ""
                K.state.lastError = ""
                task.wait(0.4)
                K.state.phase = "PREP"
                return
            end
            local isSaimaiDead = LocalPlayer:GetAttribute("SaimaiDead") == true
            local deathDeadline = LocalPlayer:GetAttribute("SaimaiDeathDeadline")
            local nowServer = Workspace:GetServerTimeNow()
            if isSaimaiDead and type(deathDeadline) == "number" and nowServer < deathDeadline then
                K.state.travelInfo = string.format("รอเกิด %ds", math.max(1, math.ceil(deathDeadline - nowServer)))
            elseif isSaimaiDead and SaimaiDeathRemote and (os.clock() - lastFireAt) >= 1.5 then
                lastFireAt = os.clock()
                reviveAttempts = reviveAttempts + 1
                local action = (reviveAttempts <= 3) and "revive" or ((reviveAttempts <= 6) and "hospital" or "loopHospital")
                K.state.travelInfo = "กำลังฟื้น (" .. action .. ")..."
                pcall(function() SaimaiDeathRemote:FireServer(action, deathDeadline) end)
            elseif (os.clock() - deadSince) > 3 then
                K.state.travelInfo = "รอตัวละครโหลด..."
            end
            task.wait(0.35)
        end
        K.state.travelInfo = ""
    end

    function K.FishingTick()
        if not K.IsAlive() then
            handleDeath()
            return
        end
        if checkAndEat() then return end
        do
            local chPre = LocalPlayer.Character
            local humPre = chPre and chPre:FindFirstChildOfClass("Humanoid")
            if humPre and humPre.SeatPart then
                K.CleanExitAndResetControls(humPre.SeatPart:FindFirstAncestorOfClass("Model"), humPre)
            elseif K.UnstickFromUnderVehicle then
                K.UnstickFromUnderVehicle(nil, { requireEnabled = true })
            end
        end
        if not K.WaitReady(15, false, true) then
            if LocalPlayer:GetAttribute("SaimaiGardenInput") == true and not K.garden.job then
                LocalPlayer:SetAttribute("SaimaiGardenInput", false)
            else
                return
            end
        end
        if not K.state.enabled then return end
        local _, curKeySig = K.GetActiveOwnedCarKeys()
        if K.state.lastCarKeySig ~= nil and K.state.lastCarKeySig ~= curKeySig then
            K.state.impoundSynced = false
            K.state.impoundCooldownUntil = 0
        end
        if not K.state.impoundSynced and os.clock() >= (K.state.impoundCooldownUntil or 0) then
            K.SyncImpoundToGarage(false)
        end

        -- Active During Fishing Cooldown ("พักตกปลา"): do Garden care & deposit bag to SAIMAI TRUNK instead of idling
        if os.clock() < (K.fish.restUntil or 0) then
            if K.HasPendingGardenWork() then
                K.RunGardenCycle()
                K.fish.currentSpot = nil
                return
            end
            if (hasAnyFish() or K.CountItem("Carrot") >= 6) and not K.fish.restDepositedThisWindow then
                K.fish.restDepositedThisWindow = true
                local okDep, depStatus = K.TryDepositToSaimaiTrunk()
                if okDep and depStatus == "all_trunks_full" and (isFishFull() or K.CountItem("Carrot") >= 19 or (K.fish.restUntil - os.clock()) > 45) then
                    K.DriveAndSellAllTrunksAndBag()
                    return
                end
            end
            local rem = K.fish.restUntil - os.clock()
            if rem <= 0 then
                K.fish.restUntil = 0
                K.fish.restDepositedThisWindow = false
            end
        end

        local cBagCapPre = (GardenRules and tonumber(GardenRules.bag)) or 25
        local carrotBagNearFull = (getCfg().Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil and not isGardenBlocked())
            and K.CountItem("Carrot") >= math.max(1, cBagCapPre - 4)
        if isFishFull() or carrotBagNearFull then
            K.state.phase = "FISH_SELL"
            if K.fish.casting or K.fish.inGame then
                safeInvoke(RPSet2Request, 4, "fishStop")
                K.fish.casting = false
                K.fish.inGame = false
                K.fish.activeToken = nil
                task.wait(0.4)
            end
            K.fish.currentSpot = nil
            local okDep, depStatus = K.TryDepositToSaimaiTrunk({ sellIfTrunksFull = true })
            if okDep and depStatus == "deposited_more_room" then
                K.fish.trunkFailCount = 0
                return
            end
            if not okDep then
                K.fish.trunkFailCount = (K.fish.trunkFailCount or 0) + 1
                if K.fish.trunkFailCount < 3 then
                    K.state.travelInfo = "เปิดตู้ SAIMAI TRUNK ไม่สำเร็จ กำลังลองใหม่..."
                    task.wait(0.6)
                    return
                end
            end
            K.fish.trunkFailCount = 0
            K.DriveAndSellAllTrunksAndBag()
            return
        end

        if K.fish.casting or K.fish.inGame then
            -- Never abort a live cast in progress; handle pending garden plots right after catch or during fishing rest
            local ch = LocalPlayer.Character
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if hrp and hum then
                hum:Move(Vector3.zero)
                hrp.AssemblyLinearVelocity = Vector3.new(0, hrp.AssemblyLinearVelocity.Y, 0)
                hrp.AssemblyAngularVelocity = Vector3.zero
            end
            local fz = Workspace:FindFirstChild("SaimaiFishingZone")
            local inWater = (not hum) or (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
            local outOfZone = (not hrp) or (not (fz and fz:IsA("BasePart"))) or (not (RPSet2Config and RPSet2Config.inFishingZone(hrp.Position))) or inWater
            local drifted = hrp and K.fish.currentSpot and K.fish.currentSpot.stand and ((hrp.Position - K.fish.currentSpot.stand).Magnitude > 3.5)
            local missingGear = (K.CountItem("RodLv1") < 1)
            if outOfZone or drifted or missingGear then
                K.fish.casting = false
                K.fish.inGame = false
                K.fish.activeToken = nil
                return
            end
            if K.fish.casting and (os.clock() - K.fish.lastCastAt) > 15 then
                K.fish.casting = false
                return
            elseif K.fish.inGame and (os.clock() - K.fish.lastCastAt) > 18 then
                K.fish.inGame = false
                K.fish.activeToken = nil
                return
            end
            task.wait(0.1)
            return
        end

        local ch = LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (hrp and hum) then return end

        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local inWater = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
        local alreadyInFishZone = (fz and fz:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp.Position)) and (not inWater) and hrp.Position.Y >= 632.0
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
        local alreadyNearBridge = hrp.Position.Y >= 615.0
            and (Vector2.new(hrp.Position.X - fzCenter.X, hrp.Position.Z - fzCenter.Z)).Magnitude <= 235
            and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")
        local atBridge = alreadyInFishZone or alreadyNearBridge

        local cfgTick = getCfg()
        local fishEnabledNow = (cfgTick.Auto_Fishing ~= false)
        local carrotEnabledNow = (cfgTick.Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil and not isGardenBlocked())
        local hasAnyPlanted = #getOwnedLivePlots() > 0
        if not hasAnyPlanted and carrotEnabledNow and type(K.garden.state) == "table" and type(K.garden.state.plots) == "table" then
            for _, p in ipairs(K.garden.state.plots) do
                if typeof(p.pos) == "Vector3" then hasAnyPlanted = true; break end
            end
        end
        local noCarrotsPlanted = carrotEnabledNow and not hasAnyPlanted
        local okGear, gearErr = topUpSupplies(atBridge and 1 or 15, not atBridge, noCarrotsPlanted)
        if not okGear then
            -- Farm-first fallback when money is insufficient to buy supplies
            if gearErr == "insufficient_funds" or gearErr == "no_cash_for_rod" or gearErr == "no_cash_for_bait" then
                if (not fishEnabledNow) or (K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") >= 1) then
                    okGear = true
                else
                    if K.TryRewardsOnce then pcall(K.TryRewardsOnce) end
                    if K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") >= 1 then return end
                    if K.HasPendingGardenWork and K.HasPendingGardenWork() then
                        K.RunGardenCycle()
                        K.fish.currentSpot = nil
                        return
                    end
                    if hasAnyFish() or K.CountItem("Carrot") > 0 then
                        K.DriveAndSellAllTrunksAndBag()
                        return
                    end
                    K.state.travelInfo = "เงินไม่พอซื้ออุปกรณ์ — รอรับรางวัล/เก็บเกี่ยวเพื่อหาเงิน..."
                    sleepCancelable(3.0, true)
                    return
                end
            else
                K.state.lastError = tostring(gearErr)
                sleepCancelable(0.45, true)
                return
            end
        end
        if not (K.state.enabled and K.running and not K.panicTriggered) then return end

        if not fishEnabledNow then
            if not carrotEnabledNow then
                K.state.phase = "IDLE"
                K.state.travelInfo = "ปิด Auto_Fishing และ Auto_Carrot ไว้"
                sleepCancelable(1.0, true)
                return
            end
            local cBagCap = (GardenRules and tonumber(GardenRules.bag)) or 25
            if K.CountItem("Carrot") >= math.max(1, cBagCap - 2) then
                local okDep, depStatus = K.TryDepositToSaimaiTrunk({ sellIfTrunksFull = true })
                if okDep and depStatus == "all_trunks_full" then
                    K.DriveAndSellAllTrunksAndBag()
                end
                return
            end
            if not alreadyNearBridge and not alreadyInFishZone then
                K.TravelToFishingBridgeByVehicle()
                return
            end
            if K.HasPendingGardenWork() then
                K.RunGardenCycle()
                return
            end
            K.state.phase = "GARDEN_PLANT"
            K.state.travelInfo = "โหมดแครอทอย่างเดียว • กำลังรอแครอทเติบโต..."
            sleepCancelable(0.6, true)
            return
        end

        -- Re-check position after potential vending warp
        ch = LocalPlayer.Character
        hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (hrp and hum) then return end
        fz = Workspace:FindFirstChild("SaimaiFishingZone")
        inWater = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
        alreadyInFishZone = (fz and fz:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp.Position)) and (not inWater) and hrp.Position.Y >= 632.0
        fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
        alreadyNearBridge = hrp.Position.Y >= 615.0
            and (Vector2.new(hrp.Position.X - fzCenter.X, hrp.Position.Z - fzCenter.Z)).Magnitude <= 235
            and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")

        if not alreadyInFishZone and not alreadyNearBridge then
            if not K.TravelToFishingBridgeByVehicle() then
                return
            end
            if not (K.state.enabled and K.running and not K.panicTriggered) then return end

            ch = LocalPlayer.Character
            hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if not (hrp and hum) then return end

            if K.HasPendingGardenWork() then
                K.RunGardenCycle()
                K.fish.currentSpot = nil
                return
            end

            K.state.phase = "WALK_TO_FISH"
            local reachedSpot = false
            for attempt = 1, 5 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return end
                local standPos, waterPos, cAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
                K.fish.currentSpot = { stand = standPos, water = waterPos, carrotAnchor = cAnchor }
                if K.WalkAndSprintTo(standPos, 2.5, { isFishing = true }) then reachedSpot = true; break end
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return end
                if (Vector2.new(hrp.Position.X - standPos.X, hrp.Position.Z - standPos.Z)).Magnitude <= 3.5 then
                    reachedSpot = true; break
                end
                task.wait(0.15)
            end
            if not reachedSpot then return end
            if not (K.state.enabled and K.running) then return end
        end

        ch = LocalPlayer.Character
        hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (hrp and hum) then return end

        if K.HasPendingGardenWork() then
            K.RunGardenCycle()
            K.fish.currentSpot = nil
            return
        end

        local livePlotsNow = getOwnedLivePlots()
        local curCarrotAnchor = nil
        if #livePlotsNow > 0 then
            local sum = Vector3.zero
            for _, lpData in ipairs(livePlotsNow) do sum = sum + lpData.pos end
            curCarrotAnchor = sum / #livePlotsNow
        elseif type(K.garden.state) == "table" and type(K.garden.state.plots) == "table" then
            local sum, cnt = Vector3.zero, 0
            for _, p in ipairs(K.garden.state.plots) do
                if typeof(p.pos) == "Vector3" then sum = sum + p.pos; cnt = cnt + 1 end
            end
            if cnt > 0 then curCarrotAnchor = sum / cnt end
        end
        local spotStaleForCarrots = curCarrotAnchor ~= nil and K.fish.currentSpot ~= nil and (
            K.fish.currentSpot.carrotAnchor == nil
            or (Vector2.new(curCarrotAnchor.X - K.fish.currentSpot.carrotAnchor.X, curCarrotAnchor.Z - K.fish.currentSpot.carrotAnchor.Z)).Magnitude > 6
        )

        if (not K.fish.currentSpot or not K.fish.currentSpot.stand) or spotStaleForCarrots or isSpotCrowded(K.fish.currentSpot.stand, 4.5) then
            local sPos, wPos, cAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
            K.fish.currentSpot = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
        end

        local curStand = K.fish.currentSpot and K.fish.currentSpot.stand
        if curStand and ((Vector2.new(hrp.Position.X - curStand.X, hrp.Position.Z - curStand.Z)).Magnitude > 3.0 or math.abs(hrp.Position.Y - curStand.Y) > 4.0 or not alreadyInFishZone) then
            K.state.phase = "WALK_TO_FISH"
            local walked = K.WalkAndSprintTo(curStand, 2.5, { isFishing = true })
            if not walked and K.state.enabled and K.running and K.IsAlive() then
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if hrp and ((Vector2.new(hrp.Position.X - curStand.X, hrp.Position.Z - curStand.Z)).Magnitude > 3.5 or math.abs(hrp.Position.Y - curStand.Y) > 4.0) then
                    local altStand, altWater, altAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
                    K.fish.currentSpot = { stand = altStand, water = altWater, carrotAnchor = altAnchor }
                    K.WalkAndSprintTo(altStand, 2.5, { isFishing = true })
                end
            end
            if not (K.state.enabled and K.running) then return end
            ch = LocalPlayer.Character
            hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if not (hrp and hum) then return end
        end

        local spotNow = K.fish.currentSpot
        if not (spotNow and spotNow.water) then
            local sPos, wPos, cAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
            spotNow = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
            K.fish.currentSpot = spotNow
        end
        local waterPos = spotNow.water
        local lookTarget = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
        local dir = lookTarget - hrp.Position
        if dir.Magnitude > 0.1 and hrp.CFrame.LookVector:Dot(dir.Unit) < 0.95 then
            hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + dir.Unit)
            hum:Move(Vector3.zero)
        end

        if K.fish.checkActive or LocalPlayer:GetAttribute("SaimaiFishCheckOpen") == true then
            local elapsed = os.clock() - (K.fish.checkStartedAt or 0)
            local isManualMode = (getCfg().Manual_FishCheck == true)
            local uiOpen = false
            pcall(function()
                local sh = ReplicatedStorage:FindFirstChild("Shared")
                local m = sh and sh:FindFirstChild("FishCheckUI")
                if m then
                    local ui = require(m)
                    if ui and type(ui.isOpen) == "function" then uiOpen = ui.isOpen() end
                end
            end)
            if K.fish.checkActive and elapsed > 35 then
                K.fish.checkActive = false
            elseif (not K.fish.checkActive) and (not isManualMode) and (not uiOpen) and elapsed > 5 then
                LocalPlayer:SetAttribute("SaimaiFishCheckOpen", nil)
                pcall(function()
                    local sh = ReplicatedStorage:FindFirstChild("Shared")
                    local m = sh and sh:FindFirstChild("FishCheckUI")
                    if m then
                        local ui = require(m)
                        if ui and type(ui.close) == "function" then ui.close() end
                    end
                end)
            else
                if not K.fish.checkActive then
                    K.fish.checkStartedAt = K.fish.checkStartedAt or os.clock()
                end
                K.state.phase = "FISHING"
                K.state.travelInfo = isManualMode and "รอผู้เล่นกรอกรหัส FishCheck..." or "กำลังยืนยัน FishCheck..."
                task.wait(0.2)
                return
            end
        end

        if os.clock() < (K.fish.restUntil or 0) then
            local rem = K.fish.restUntil - os.clock()
            K.state.phase = "FISHING"
            K.state.travelInfo = string.format("พักตกปลาอีก %.0f วิ (พร้อมตกทันที)...", math.max(1, rem))
            task.wait(math.min(0.25, math.max(0.02, rem)))
            return
        end

        if ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - K.fish.lastCastAt) > 0.16 and (os.clock() - K.fish.lastCatchAt) > 0.02 then
            K.state.phase = "FISHING"
            K.state.travelInfo = "กำลังตกปลา..."
            K.fish.lastCastAt = os.clock()
            local okCast, res = safeInvoke(RPSet2Request, 6, "fishCast")
            if okCast and type(res) == "table" and res.ok then
                K.fish.casting = true
                K.fish.restUntil = 0
                K.fish.restDepositedThisWindow = false
                K.state.lastError = ""
            elseif type(res) == "table" and type(res.check) == "table" then
                if getCfg().Manual_FishCheck ~= true then
                    handleFishCheck(res.check)
                end
            elseif type(res) == "table" and res.msg then
                K.state.lastError = tostring(res.msg)
                local m = tostring(res.msg)
                if m:find("พักตกปลา", 1, true) then
                    local restSec = tonumber(m:match("(%d+)")) or 5
                    K.fish.restUntil = os.clock() + restSec
                    K.fish.restDepositedThisWindow = false
                    K.state.travelInfo = m
                elseif m:find("เร็ว", 1, true) or m:find("ช้าลง", 1, true) then
                    task.wait(0.22)
                    K.fish.lastCastAt = 0
                elseif m:find("ริมน้ำ", 1, true) or m:find("ศาลาริมน้ำ", 1, true) then
                    local sPos, wPos, cAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
                    K.fish.currentSpot = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
                    K.WalkAndSprintTo(sPos, 2.5, { isFishing = true })
                elseif m:find("เดินมาจุดตกปลา", 1, true) then
                    hum:Move(Vector3.new(1, 0, 0))
                    task.wait(0.08)
                    hum:Move(Vector3.zero)
                    K.fish.lastCastAt = 0
                elseif m:find("เต็ม", 1, true) then
                    local okDep, depStatus = K.TryDepositToSaimaiTrunk({ sellIfTrunksFull = true })
                    if okDep and depStatus == "all_trunks_full" then
                        K.DriveAndSellAllTrunksAndBag()
                    end
                    K.fish.lastCastAt = 0
                else
                    task.wait(0.08)
                end
            end
        end
        RunService.Heartbeat:Wait()
    end

    -- Auto FishCheckUI solver: canonical 5x7->2x font with shear + bidirectional Chamfer + interior top/bot verification.
    local FISH_FONT_5X7 = {
        ["0"] = { "01110", "10001", "10011", "10101", "11001", "10001", "01110" },
        ["1"] = { "010",   "110",   "010",   "010",   "010",   "010",   "111"   },
        ["2"] = { "01110", "10001", "00001", "00110", "01000", "10000", "11111" },
        ["3"] = { "11110", "00001", "00001", "01110", "00001", "00001", "11110" },
        ["4"] = { "00010", "00110", "01010", "10010", "11111", "00010", "00010" },
        ["5"] = { "11111", "10000", "11110", "00001", "00001", "10001", "01110" },
        ["6"] = { "00110", "01000", "10000", "11110", "10001", "10001", "01110" },
        ["7"] = { "11111", "00001", "00010", "00100", "01000", "01000", "01000" },
        ["8"] = { "01110", "10001", "10001", "01110", "10001", "10001", "01110" },
        ["9"] = { "01110", "10001", "10001", "01111", "00001", "00010", "01100" },
    }
    local OCR_NW, OCR_NH = 12, 16

    local function buildChamferField(mat, thresh)
        local df = {}
        local N = OCR_NW * OCR_NH
        for i = 1, N do
            df[i] = (mat[i] >= thresh) and 0 or 99
        end
        for _ = 1, 2 do
            for y = 0, OCR_NH - 1 do
                for x = 0, OCR_NW - 1 do
                    local idx = y * OCR_NW + x + 1
                    local v = df[idx]
                    if y > 0 then v = math.min(v, df[(y - 1) * OCR_NW + x + 1] + 1.0) end
                    if x > 0 then v = math.min(v, df[y * OCR_NW + x] + 1.0) end
                    if y > 0 and x > 0 then v = math.min(v, df[(y - 1) * OCR_NW + x] + 1.4) end
                    if y > 0 and x < OCR_NW - 1 then v = math.min(v, df[(y - 1) * OCR_NW + x + 2] + 1.4) end
                    df[idx] = v
                end
            end
            for y = OCR_NH - 1, 0, -1 do
                for x = OCR_NW - 1, 0, -1 do
                    local idx = y * OCR_NW + x + 1
                    local v = df[idx]
                    if y < OCR_NH - 1 then v = math.min(v, df[(y + 1) * OCR_NW + x + 1] + 1.0) end
                    if x < OCR_NW - 1 then v = math.min(v, df[y * OCR_NW + x + 2] + 1.0) end
                    if y < OCR_NH - 1 and x < OCR_NW - 1 then v = math.min(v, df[(y + 1) * OCR_NW + x + 2] + 1.4) end
                    if y < OCR_NH - 1 and x > 0 then v = math.min(v, df[(y + 1) * OCR_NW + x] + 1.4) end
                    df[idx] = v
                end
            end
        end
        return df
    end

    local function buildTemplateFrom5x7(rows5, shearMode)
        local h0 = #rows5 * 2
        local w0 = #rows5[1] * 2
        local raw = {}
        for y = 1, h0 do
            raw[y] = {}
            local ry = math.floor((y - 1) / 2) + 1
            local t = ((y - 1) / (h0 - 1)) - 0.5
            local shift = math.floor(shearMode * t * 2 + 0.5)
            local rline = rows5[ry]
            for x = 1, w0 do
                local sx = x - shift
                local v = 0
                if sx >= 1 and sx <= w0 then
                    local rx = math.floor((sx - 1) / 2) + 1
                    if rline:sub(rx, rx) == "1" then v = 1 end
                end
                raw[y][x] = v
            end
        end
        local x0, x1, y0, y1 = w0 + 1, 0, h0 + 1, 0
        for y = 1, h0 do
            for x = 1, w0 do
                if raw[y][x] == 1 then
                    if x < x0 then x0 = x end
                    if x > x1 then x1 = x end
                    if y < y0 then y0 = y end
                    if y > y1 then y1 = y end
                end
            end
        end
        local bw = x1 - x0 + 1
        local bh = y1 - y0 + 1
        local mat = {}
        for ny = 0, OCR_NH - 1 do
            local sy0 = y0 + math.floor(ny * bh / OCR_NH)
            local sy1 = math.min(y1, y0 + math.max(math.floor(ny * bh / OCR_NH), math.floor((ny + 1) * bh / OCR_NH) - 1))
            for nx = 0, OCR_NW - 1 do
                local sx0 = x0 + math.floor(nx * bw / OCR_NW)
                local sx1 = math.min(x1, x0 + math.max(math.floor(nx * bw / OCR_NW), math.floor((nx + 1) * bw / OCR_NW) - 1))
                local hit, tot = 0, 0
                for sy = sy0, sy1 do
                    for sx = sx0, sx1 do
                        tot = tot + 1
                        if raw[sy][sx] == 1 then hit = hit + 1 end
                    end
                end
                mat[ny * OCR_NW + nx + 1] = (tot > 0) and (hit / tot) or 0
            end
        end
        return { mat = mat, df = buildChamferField(mat, 0.45) }
    end

    local DIGIT_CHAMFER_TMPLS = {}
    for d, rows5 in pairs(FISH_FONT_5X7) do
        local variants = {}
        for _, sh in ipairs({ -1, 0, 1 }) do
            table.insert(variants, buildTemplateFrom5x7(rows5, sh))
        end
        DIGIT_CHAMFER_TMPLS[d] = variants
    end



    local function classifyDigitBox(grid, x0, y0, x1, y1, rawGrid, rawH)
        local bw = x1 - x0 + 1
        local bh = y1 - y0 + 1
        if bw <= 0 or bh <= 0 then return "0", -1e9 end
        local aspect = bw / bh



        local obsMat = {}
        for ny = 0, OCR_NH - 1 do
            local sy0 = y0 + math.floor(ny * bh / OCR_NH)
            local sy1 = math.min(y1, y0 + math.max(math.floor(ny * bh / OCR_NH), math.floor((ny + 1) * bh / OCR_NH) - 1))
            for nx = 0, OCR_NW - 1 do
                local sx0 = x0 + math.floor(nx * bw / OCR_NW)
                local sx1 = math.min(x1, x0 + math.max(math.floor(nx * bw / OCR_NW), math.floor((nx + 1) * bw / OCR_NW) - 1))
                local hit, tot = 0, 0
                for sy = sy0, sy1 do
                    for sx = sx0, sx1 do
                        tot = tot + 1
                        if grid[sy][sx] == 1 then hit = hit + 1 end
                    end
                end
                obsMat[ny * OCR_NW + nx + 1] = (tot > 0) and (hit / tot) or 0
            end
        end
        local obsDf = buildChamferField(obsMat, 0.35)

        -- Interior top/bottom horizontal bar span from rawGrid strictly inside [x0..x1]
        -- recovers 1px-thin horizontal bars of 7/1/2/3/5 stripped by crossing-line removal.
        local rSrc = rawGrid or grid
        local maxH = rawH or #rSrc
        local rawTopSpan, rawBotSpan = 0, 0
        for xx = x0, x1 do
            local ht, hb = false, false
            for yy = math.max(1, y0), math.min(maxH, y0 + 2) do
                if rSrc[yy] and rSrc[yy][xx] == 1 then ht = true break end
            end
            for yy = math.max(1, y1 - 2), math.min(maxH, y1) do
                if rSrc[yy] and rSrc[yy][xx] == 1 then hb = true break end
            end
            if ht then rawTopSpan = rawTopSpan + 1 end
            if hb then rawBotSpan = rawBotSpan + 1 end
        end
        local rawTopRatio = rawTopSpan / bw
        local rawBotRatio = rawBotSpan / bw

        local leftUpper, leftLower, outerMid, centerBar, botRight, upperRight = 0, 0, 0, 0, 0, 0
        for ny = 3, 5 do
            if obsMat[ny * OCR_NW + 1] >= 0.4 or obsMat[ny * OCR_NW + 2] >= 0.4 then
                leftUpper = leftUpper + 1
            end
        end
        for ny = 2, 5 do
            if obsMat[ny * OCR_NW + 10] >= 0.4 or obsMat[ny * OCR_NW + 11] >= 0.4 or obsMat[ny * OCR_NW + 12] >= 0.4 then
                upperRight = upperRight + 1
            end
        end
        for ny = 10, 12 do
            if obsMat[ny * OCR_NW + 1] >= 0.4 or obsMat[ny * OCR_NW + 2] >= 0.4 then
                leftLower = leftLower + 1
            end
        end
        for ny = 5, 9 do
            local hasL = (obsMat[ny * OCR_NW + 1] >= 0.4) or (obsMat[ny * OCR_NW + 2] >= 0.4)
            local hasR = (obsMat[ny * OCR_NW + 11] >= 0.4) or (obsMat[ny * OCR_NW + 12] >= 0.4)
            if hasL and hasR then outerMid = outerMid + 1 end
        end
        for nx = 3, 8 do
            if obsMat[7 * OCR_NW + nx + 1] >= 0.45 or obsMat[6 * OCR_NW + nx + 1] >= 0.45 then
                centerBar = centerBar + 1
            end
        end
        for nx = 6, OCR_NW - 1 do
            if obsMat[12 * OCR_NW + nx + 1] >= 0.4
                or obsMat[13 * OCR_NW + nx + 1] >= 0.4
                or obsMat[14 * OCR_NW + nx + 1] >= 0.4
                or obsMat[15 * OCR_NW + nx + 1] >= 0.4 then
                botRight = botRight + 1
            end
        end

        local bestDigit, bestScore = "0", -1e9
        for d, variants in pairs(DIGIT_CHAMFER_TMPLS) do
            local dBest = -1e9
            for _, tmpl in ipairs(variants) do
                local tMat, tDf = tmpl.mat, tmpl.df
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        local dSum1, n1, dSum2, n2, inter, union = 0, 0, 0, 0, 0, 0
                        for ny = 0, OCR_NH - 1 do
                            local sy = ny + dy
                            local inY = (sy >= 0 and sy < OCR_NH)
                            for nx = 0, OCR_NW - 1 do
                                local sx = nx + dx
                                local inB = inY and (sx >= 0 and sx < OCR_NW)
                                local tIdx = ny * OCR_NW + nx + 1
                                local oIdx = sy * OCR_NW + sx + 1
                                local a = inB and obsMat[oIdx] or 0
                                local b = tMat[tIdx]
                                inter = inter + ((a < b) and a or b)
                                union = union + ((a > b) and a or b)
                                if a >= 0.40 then
                                    dSum1 = dSum1 + tDf[tIdx]
                                    n1 = n1 + 1
                                end
                                if b >= 0.45 then
                                    dSum2 = dSum2 + (inB and obsDf[oIdx] or 3.0)
                                    n2 = n2 + 1
                                end
                            end
                        end
                        local iou = (union > 0) and (inter / union) or 0
                        local ch1 = (n1 > 0) and (dSum1 / n1) or 5.0
                        local ch2 = (n2 > 0) and (dSum2 / n2) or 5.0
                        local sc = iou - 0.16 * (ch1 + ch2) - 0.01 * (math.abs(dx) + math.abs(dy))
                        if sc > dBest then dBest = sc end
                    end
                end
            end

            if d == "1" and aspect < 0.44 then
                dBest = dBest + 0.25
            elseif d ~= "1" and aspect < 0.44 then
                dBest = dBest - 0.25
            end
            if d == "7" and rawTopRatio >= 0.72 and rawBotRatio <= 0.75 and botRight <= 1 then
                dBest = dBest + 0.16
            elseif d == "1" and rawTopRatio >= 0.72 and rawBotRatio <= 0.75 and botRight <= 1 then
                dBest = dBest - 0.16
            end
            if d == "1" and rawBotRatio >= 0.72 and rawTopRatio <= 0.55 then
                dBest = dBest + 0.12
            end
            if d == "3" and leftUpper == 0 and leftLower == 0 then
                dBest = dBest + 0.12
            elseif (d == "8" or d == "0") and leftUpper == 0 and leftLower == 0 then
                dBest = dBest - 0.14
            end
            if d == "0" and outerMid >= 3 then
                dBest = dBest + 0.08
            elseif d == "8" and outerMid <= 1 and centerBar >= 4 then
                dBest = dBest + 0.08
            end
            if d == "8" and upperRight >= 2 and leftUpper >= 2 then
                dBest = dBest + 0.04
            elseif d == "6" and upperRight >= 2 and leftUpper >= 2 then
                dBest = dBest - 0.06
            end

            if dBest > bestScore then
                bestScore = dBest
                bestDigit = d
            end
        end
        return bestDigit, bestScore
    end

    local function solveFishCheckRows(rows)
        if type(rows) ~= "table" or #rows == 0 then return nil end
        local H = #rows
        local W = #(tostring(rows[1] or ""))
        if W == 0 then return nil end

        local rawGrid = {}
        local totalInk = 0
        for y = 1, H do
            local s = tostring(rows[y] or "")
            local row = {}
            for x = 1, W do
                local v = (s:sub(x, x) == "1") and 1 or 0
                row[x] = v
                totalInk = totalInk + v
            end
            rawGrid[y] = row
        end
        if totalInk == 0 then return nil end

        -- Segment on vertical-neighbor-filtered grid so 1px horizontal crossing waves never bridge digits.
        local grid = rawGrid
        if H >= 16 and totalInk > 40 then
            local vGrid = {}
            local vInk = 0
            for y = 1, H do
                vGrid[y] = {}
                for x = 1, W do
                    local v = rawGrid[y][x]
                    if v == 1 then
                        local hasVert = (y > 1 and rawGrid[y - 1][x] == 1) or (y < H and rawGrid[y + 1][x] == 1)
                        if not hasVert then v = 0 end
                    end
                    vGrid[y][x] = v
                    vInk = vInk + v
                end
            end
            if vInk >= totalInk * 0.35 then
                grid = vGrid
                totalInk = vInk
            end
        end

        -- Find 8-connected components (noise <= 3px dropped).
        local vis = {}
        for y = 1, H do vis[y] = {} end
        local comps = {}
        for y = 1, H do
            for x = 1, W do
                if grid[y][x] == 1 and not vis[y][x] then
                    local qx, qy = { x }, { y }
                    vis[y][x] = true
                    local head = 1
                    local x0, y0, x1, y1 = x, y, x, y
                    while head <= #qx do
                        local cx, cy = qx[head], qy[head]
                        head = head + 1
                        if cx < x0 then x0 = cx end
                        if cx > x1 then x1 = cx end
                        if cy < y0 then y0 = cy end
                        if cy > y1 then y1 = cy end
                        for dy = -1, 1 do
                            for dx = -1, 1 do
                                local nx, ny = cx + dx, cy + dy
                                if nx >= 1 and nx <= W and ny >= 1 and ny <= H and not vis[ny][nx] and grid[ny][nx] == 1 then
                                    vis[ny][nx] = true
                                    qx[#qx + 1] = nx
                                    qy[#qy + 1] = ny
                                end
                            end
                        end
                    end
                    if #qx >= 4 then
                        table.insert(comps, { x0 = x0, y0 = y0, x1 = x1, y1 = y1, area = #qx })
                    end
                end
            end
        end

        table.sort(comps, function(a, b) return a.x0 < b.x0 end)

        -- Merge broken strokes of the same digit within single-glyph dimensions (combW <= 14, combH <= 17).
        local merged = {}
        for _, c in ipairs(comps) do
            local prev = merged[#merged]
            if prev then
                local hGap = c.x0 - prev.x1 - 1
                local combW = math.max(prev.x1, c.x1) - math.min(prev.x0, c.x0) + 1
                local combH = math.max(prev.y1, c.y1) - math.min(prev.y0, c.y0) + 1
                if hGap <= 2 and combW <= 14 and combH <= 17 then
                    prev.x0 = math.min(prev.x0, c.x0)
                    prev.y0 = math.min(prev.y0, c.y0)
                    prev.x1 = math.max(prev.x1, c.x1)
                    prev.y1 = math.max(prev.y1, c.y1)
                    prev.area = prev.area + c.area
                else
                    table.insert(merged, c)
                end
            else
                table.insert(merged, c)
            end
        end
        local tallComps, areaComps = {}, {}
        for _, c in ipairs(merged) do
            if c.area >= 8 then
                table.insert(areaComps, c)
                if (c.y1 - c.y0 + 1) >= 7 then
                    table.insert(tallComps, c)
                end
            end
        end
        comps = (#tallComps >= 2) and tallComps or areaComps

        -- Split wide touching components via column ink minima if < 3 components.
        local function trimBox(bx0, by0, bx1, by1)
            local tx0, ty0, tx1, ty1 = bx1 + 1, by1 + 1, bx0 - 1, by0 - 1
            for yy = by0, by1 do
                for xx = bx0, bx1 do
                    if grid[yy][xx] == 1 then
                        if xx < tx0 then tx0 = xx end
                        if xx > tx1 then tx1 = xx end
                        if yy < ty0 then ty0 = yy end
                        if yy > ty1 then ty1 = yy end
                    end
                end
            end
            if tx0 <= tx1 and ty0 <= ty1 then
                return { x0 = tx0, y0 = ty0, x1 = tx1, y1 = ty1, area = (tx1 - tx0 + 1) * (ty1 - ty0 + 1) }
            end
            return nil
        end

        local function splitWideBox(box, parts)
            local bw = box.x1 - box.x0 + 1
            local colInk = {}
            for xx = box.x0, box.x1 do
                local s = 0
                for yy = box.y0, box.y1 do
                    if grid[yy][xx] == 1 then s = s + 1 end
                end
                colInk[xx] = s
            end

            if parts == 2 and bw >= 8 then
                local cands = {}
                local xMin = math.max(box.x0 + 2, math.floor(box.x0 + bw * 0.20))
                local xMax = math.min(box.x1 - 3, math.floor(box.x0 + bw * 0.80))
                for xx = xMin, xMax do
                    local isLocalMin = (colInk[xx] <= (colInk[xx - 1] or 999)) and (colInk[xx] <= (colInk[xx + 1] or 999))
                    if isLocalMin or colInk[xx] <= 2 then
                        table.insert(cands, xx)
                    end
                end
                if #cands == 0 then
                    for xx = xMin, xMax do table.insert(cands, xx) end
                end
                table.sort(cands, function(a, b) return colInk[a] < colInk[b] end)
                local bestObj, bestOut = -1e9, nil
                for idx = 1, math.min(#cands, 8) do
                    local cx = cands[idx]
                    local bL = trimBox(box.x0, box.y0, cx, box.y1)
                    local bR = trimBox(cx + 1, box.y0, box.x1, box.y1)
                    if bL and bR then
                        local _, sL = classifyDigitBox(grid, bL.x0, bL.y0, bL.x1, bL.y1, rawGrid, H)
                        local _, sR = classifyDigitBox(grid, bR.x0, bR.y0, bR.x1, bR.y1, rawGrid, H)
                        local obj = sL + sR - 0.025 * (colInk[cx] or 0)
                        if obj > bestObj then
                            bestObj = obj
                            bestOut = { bL, bR }
                        end
                    end
                end
                if bestOut then return bestOut end
            elseif parts == 3 and bw >= 14 then
                local function topCands(f0, f1)
                    local list = {}
                    local xMin = math.max(box.x0 + 2, math.floor(box.x0 + bw * f0))
                    local xMax = math.min(box.x1 - 3, math.floor(box.x0 + bw * f1))
                    for xx = xMin, xMax do
                        table.insert(list, xx)
                    end
                    table.sort(list, function(a, b) return (colInk[a] or 0) < (colInk[b] or 0) end)
                    local out = {}
                    for i = 1, math.min(#list, 6) do out[i] = list[i] end
                    return out
                end
                local c1List = topCands(0.16, 0.50)
                local c2List = topCands(0.50, 0.84)
                local bestObj, bestOut = -1e9, nil
                for _, c1 in ipairs(c1List) do
                    for _, c2 in ipairs(c2List) do
                        if c2 - c1 >= 4 then
                            local b1 = trimBox(box.x0, box.y0, c1, box.y1)
                            local b2 = trimBox(c1 + 1, box.y0, c2, box.y1)
                            local b3 = trimBox(c2 + 1, box.y0, box.x1, box.y1)
                            if b1 and b2 and b3 then
                                local _, s1 = classifyDigitBox(grid, b1.x0, b1.y0, b1.x1, b1.y1, rawGrid, H)
                                local _, s2 = classifyDigitBox(grid, b2.x0, b2.y0, b2.x1, b2.y1, rawGrid, H)
                                local _, s3 = classifyDigitBox(grid, b3.x0, b3.y0, b3.x1, b3.y1, rawGrid, H)
                                local obj = s1 + s2 + s3 - 0.025 * ((colInk[c1] or 0) + (colInk[c2] or 0))
                                if obj > bestObj then
                                    bestObj = obj
                                    bestOut = { b1, b2, b3 }
                                end
                            end
                        end
                    end
                end
                if bestOut then return bestOut end
            end

            local cuts = { box.x0 - 1 }
            for p = 1, parts - 1 do
                local targetX = math.floor(box.x0 + bw * (p / parts))
                local minX = math.max(box.x0 + 2, math.floor(box.x0 + bw * (p / parts - 0.22)))
                local maxX = math.min(box.x1 - 2, math.floor(box.x0 + bw * (p / parts + 0.22)))
                if p > 1 and cuts[#cuts] + 3 > minX then minX = cuts[#cuts] + 3 end
                local bestX, bestVal = targetX, 1e9
                for xx = minX, maxX do
                    local score = (colInk[xx] or 0) + 0.08 * math.abs(xx - targetX)
                    if score < bestVal then
                        bestVal = score
                        bestX = xx
                    end
                end
                table.insert(cuts, bestX)
            end
            table.insert(cuts, box.x1)
            local out = {}
            for i = 1, #cuts - 1 do
                local b = trimBox(cuts[i] + 1, box.y0, cuts[i + 1], box.y1)
                if b then table.insert(out, b) end
            end
            return out
        end

        if #comps == 1 and (comps[1].x1 - comps[1].x0 + 1) >= 34 then
            comps = splitWideBox(comps[1], 3)
        else
            local expanded = {}
            for _, c in ipairs(comps) do
                local cw = c.x1 - c.x0 + 1
                if cw >= 34 then
                    for _, sp in ipairs(splitWideBox(c, 3)) do table.insert(expanded, sp) end
                elseif cw >= 16 then
                    for _, sp in ipairs(splitWideBox(c, 2)) do table.insert(expanded, sp) end
                else
                    table.insert(expanded, c)
                end
            end
            comps = expanded
        end

        if #comps == 1 and (comps[1].x1 - comps[1].x0 + 1) > 12 then
            comps = splitWideBox(comps[1], 3)
        elseif #comps == 2 then
            local w1 = comps[1].x1 - comps[1].x0 + 1
            local w2 = comps[2].x1 - comps[2].x0 + 1
            if w1 > w2 * 1.45 then
                local sp = splitWideBox(comps[1], 2)
                if #sp == 2 then comps = { sp[1], sp[2], comps[2] } end
            elseif w2 > w1 * 1.45 then
                local sp = splitWideBox(comps[2], 2)
                if #sp == 2 then comps = { comps[1], sp[1], sp[2] } end
            end
        elseif #comps > 3 then
            table.sort(comps, function(a, b) return a.area > b.area end)
            comps = { comps[1], comps[2], comps[3] }
            table.sort(comps, function(a, b) return a.x0 < b.x0 end)
        end

        if #comps ~= 3 then
            local gbox = trimBox(1, 1, W, H)
            if not gbox then return nil end
            comps = splitWideBox(gbox, 3)
            if #comps ~= 3 then return nil end
        end

        local digits = {}
        for i = 1, 3 do
            digits[i] = classifyDigitBox(grid, comps[i].x0, comps[i].y0, comps[i].x1, comps[i].y1, rawGrid, H)
        end
        return table.concat(digits)
    end
    K.SolveFishCheckRows = solveFishCheckRows

    local function handleFishCheck(initialCheck)
        if K.fish.checkActive then return end
        K.fish.checkActive = true
        K.fish.checkStartedAt = os.clock()
        K.fish.casting = false
        K.fish.inGame = false
        K.fish.activeToken = nil

        local FishCheckUI = nil
        pcall(function()
            local sh = ReplicatedStorage:FindFirstChild("Shared")
            local m = sh and sh:FindFirstChild("FishCheckUI")
            if m then FishCheckUI = require(m) end
        end)

        task.spawn(function()
            local curCheck = initialCheck
            local triesLeft = math.max(1, tonumber(type(curCheck) == "table" and curCheck.tries) or 3)
            for attempt = 1, triesLeft do
                if not (K.state.enabled and K.running) or K.panicTriggered then break end
                if type(curCheck) ~= "table" or not curCheck.token then break end
                local code = solveFishCheckRows(curCheck.rows)
                if not code or #code ~= 3 then
                    K.state.lastError = "FishCheck: อ่านตัวเลขไม่สำเร็จ"
                    break
                end
                K.state.phase = "FISHING"
                K.state.travelInfo = string.format("ยืนยัน FishCheck (%s)...", code)
                local waitSec = (attempt == 1) and (1.2 + math.random() * 1.0) or (0.8 + math.random() * 0.6)
                task.wait(waitSec)
                if not (K.state.enabled and K.running) or K.panicTriggered then break end

                local okVer, resVer = safeInvoke(RPSet2Request, 6, "fishVerify", curCheck.token, code)
                if okVer and type(resVer) == "table" then
                    if resVer.ok then
                        K.state.lastError = ""
                        K.state.travelInfo = "ยืนยัน FishCheck สำเร็จ!"
                        K.fish.lastCastAt = 0
                        K.fish.lastCatchAt = 0
                        break
                    elseif type(resVer.check) == "table" then
                        curCheck = resVer.check
                        K.state.lastError = tostring(resVer.msg or "FishCheck ผิด กำลังลองใหม่...")
                    else
                        K.state.lastError = tostring(resVer.msg or "FishCheck ล้มเหลว")
                        break
                    end
                else
                    break
                end
            end
            if FishCheckUI and type(FishCheckUI.close) == "function" then
                pcall(FishCheckUI.close)
            end
            LocalPlayer:SetAttribute("SaimaiFishCheckOpen", nil)
            K.fish.checkActive = false
        end)
    end

    if RPSet2Push and RPSet2Push:IsA("RemoteEvent") then
        addConn(RPSet2Push.OnClientEvent:Connect(function(payload)
            if type(payload) ~= "table" then return end
            local kind = payload.kind
            if kind == "fishCheck" and type(payload.check) == "table" then
                if K.state.enabled and RPSet2Request and getCfg().Manual_FishCheck ~= true then
                    handleFishCheck(payload.check)
                end
            elseif kind == "fishCast" then
                K.fish.casting = true
                K.fish.inGame = false
            elseif kind == "fishGame" and type(payload.spec) == "table" then
                local spec = payload.spec
                local token = spec.token
                K.fish.inGame = true
                K.fish.casting = false
                K.fish.activeToken = token
                if K.state.enabled and RPSet2Request then
                    task.spawn(function()
                        local okSolve, errSolve = pcall(function()
                            local curToken = token
                            local lastTapT = -1
                            local function stillActive()
                                return K.state.enabled and K.running and not K.panicTriggered
                                    and K.fish.inGame and K.fish.activeToken == curToken
                            end
                            local stage = 1
                            local centers = spec.centers or { 0.5 }
                            local periods = spec.periods or { 2.2 }
                            local halfTol = math.max(0.03, (tonumber(spec.zone) or 0.45) * 0.20)
                            local phase = tonumber(spec.phase) or 0
                            local startsAt = tonumber(spec.startsAt) or Workspace:GetServerTimeNow()
                            local timeLimit = tonumber(spec.timeLimit) or 6
                            local okPing, rawPing = pcall(function() return LocalPlayer:GetNetworkPing() end)
                            local pingLead = (okPing and type(rawPing) == "number") and math.clamp(rawPing * 0.5, 0, 0.12) or 0

                            while stillActive() and curToken do
                                local t = Workspace:GetServerTimeNow() - startsAt
                                if t > timeLimit then break end
                                if t >= 0 and (t - lastTapT) >= 0.16 then
                                    local period = tonumber(periods[stage] or periods[1]) or 2.2
                                    local center = tonumber(centers[stage] or centers[1]) or 0.5
                                    local needle = (RPSet2Config and RPSet2Config.fishNeedle)
                                        and RPSet2Config.fishNeedle(t + pingLead + phase, period)
                                        or math.abs(((t + pingLead) / period) % 2 - 1)
                                    if math.abs(needle - center) <= halfTol then
                                        lastTapT = t
                                        local okTap, resTap = safeInvoke(RPSet2Request, 4, "fishTap", curToken)
                                        if not stillActive() then return end
                                        if okTap and type(resTap) == "table" and resTap.ok then
                                            if resTap.retry then
                                                curToken = resTap.retry
                                                K.fish.activeToken = curToken
                                                stage = stage + 1
                                            else
                                                break
                                            end
                                        elseif okTap and type(resTap) == "table" and resTap.msg then
                                            K.state.lastError = tostring(resTap.msg)
                                            break
                                        end
                                    end
                                end
                                RunService.Heartbeat:Wait()
                            end
                        end)
                        if not okSolve and errSolve then
                            K.state.lastError = tostring(errSolve)
                            K.fish.inGame = false
                            K.fish.casting = false
                            K.fish.activeToken = nil
                        end
                    end)
                end
            elseif kind == "fishStop" then
                K.fish.inGame = false
                K.fish.casting = false
                K.fish.activeToken = nil
                K.fish.checkActive = false
            elseif kind == "fishGameEnd" or kind == "fishCatch" then
                K.fish.inGame = false
                K.fish.casting = false
                K.fish.activeToken = nil
                K.fish.lastCatchAt = os.clock()
                if (kind == "fishCatch" and payload.missed == true) or (kind == "fishGameEnd" and payload.success == false) then
                    K.fish.consecutiveMisses = (K.fish.consecutiveMisses or 0) + 1
                    if K.fish.consecutiveMisses >= 2 then
                        K.fish.consecutiveMisses = 0
                        K.fish.currentSpot = nil
                    end
                elseif kind == "fishCatch" and not payload.missed then
                    K.fish.consecutiveMisses = 0
                end
            end
        end))
    end
end

-- ============================================================================
-- 13. Staff / Admin Emergency System (Step 4A — Priority 100 Preemption)
-- ============================================================================
do
    local STAFF_GROUP_ID = 917165002
    local STAFF_ATTRS = {
        "SM_A_Rank",
        "SaimaiAdminRank",
        "SaimaiDutyRankAccess",
        "SaimaiAdminUniform",
        "SaimaiAdminFrozen",
        "SaimaiAllAgencyDuty",
    }
    local STAFF_ROLE_KEYWORDS = {
        "admin", "staff", "owner", "mod", "dev", "founder",
        "support", "manager", "helper", "trial", "supervisor",
        "director", "gm", "แอดมิน", "ทีมงาน", "ผู้ดูแล", "เจ้าของ",
    }

    local groupCacheByUserId = {}
    local cachedLobbyServers, cachedLobbyAt, lobbyFetchBusy = {}, 0, false
    local failedJobIds = {}

    local function isArmed()
        return K.running and not K.panicTriggered and K.state.enabled == true
    end

    local function isStaffPlayer(player)
        if not player or player == LocalPlayer then return false, nil end
        if game.CreatorType == Enum.CreatorType.User and game.CreatorId > 0 and player.UserId == game.CreatorId then
            return true, "CreatorId"
        end
        if (tonumber(player:GetAttribute("SM_A_Rank")) or 0) > 0 then return true, "SM_A_Rank" end
        if tostring(player:GetAttribute("SaimaiAdminRank") or "") ~= "" then return true, "SaimaiAdminRank" end
        if player:GetAttribute("SaimaiDutyRankAccess") == true then return true, "SaimaiDutyRankAccess" end
        if player:GetAttribute("SaimaiAdminUniform") == true then return true, "SaimaiAdminUniform" end
        if player:GetAttribute("SaimaiAdminFrozen") == true then return true, "SaimaiAdminFrozen" end
        if player:GetAttribute("SaimaiAllAgencyDuty") == true then return true, "SaimaiAllAgencyDuty" end

        local uid = player.UserId
        local gInfo = groupCacheByUserId[uid]
        if gInfo == nil then
            local okRole, role = pcall(function() return player:GetRoleInGroup(STAFF_GROUP_ID) end)
            local okRank, rank = pcall(function() return player:GetRankInGroup(STAFF_GROUP_ID) end)
            gInfo = {
                role = (okRole and type(role) == "string") and role or "",
                rank = (okRank and tonumber(rank)) or 0,
            }
            groupCacheByUserId[uid] = gInfo
        end
        if gInfo.rank >= 200 then return true, "GroupRank:" .. tostring(gInfo.rank) end
        if gInfo.role ~= "" then
            local rl = gInfo.role:lower()
            for _, kw in ipairs(STAFF_ROLE_KEYWORDS) do
                if rl:find(kw, 1, true) then return true, "GroupRole:" .. gInfo.role end
            end
        end
        return false, nil
    end

    local function httpGet(url)
        local req = (type(request) == "function" and request)
            or (type(http_request) == "function" and http_request)
            or (type(http) == "table" and type(http.request) == "function" and http.request)
        if req then
            local ok, res = pcall(req, { Url = url, Method = "GET" })
            if ok and type(res) == "table" and tonumber(res.StatusCode) == 200 and type(res.Body) == "string" and res.Body ~= "" then
                return true, res.Body
            end
        end
        local okGet, raw = pcall(function() return game:HttpGet(url) end)
        return (okGet and type(raw) == "string" and raw ~= ""), raw
    end

    local function fetchLobbyServers(placeId)
        local pid = placeId or LOBBY_PLACE_ID
        local list = {}
        local okApi, raw = httpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(pid))
        if okApi and type(raw) == "string" and raw ~= "" then
            local okDec, data = pcall(function() return HttpService:JSONDecode(raw) end)
            if okDec and type(data) == "table" and type(data.data) == "table" then
                for _, srv in ipairs(data.data) do
                    if type(srv) == "table" and type(srv.id) == "string" and srv.id ~= "" and srv.id ~= game.JobId and not failedJobIds[srv.id] then
                        local playing = tonumber(srv.playing) or 0
                        local maxP = tonumber(srv.maxPlayers) or 0
                        if maxP > 0 and playing < maxP then
                            table.insert(list, { id = srv.id, playing = playing, maxPlayers = maxP })
                        end
                    end
                end
            end
        end
        table.sort(list, function(a, b)
            local sa, sb = (a.maxPlayers - a.playing), (b.maxPlayers - b.playing)
            if sa ~= sb then return sa > sb end
            return a.playing < b.playing
        end)
        return list
    end

    local function refreshLobbyCache(force)
        if lobbyFetchBusy then return end
        if not force and #cachedLobbyServers > 0 and (os.clock() - cachedLobbyAt) < 45 then return end
        lobbyFetchBusy = true
        local ok, list = pcall(fetchLobbyServers, LOBBY_PLACE_ID)
        if ok and type(list) == "table" and #list > 0 then
            cachedLobbyServers = list
            cachedLobbyAt = os.clock()
        end
        lobbyFetchBusy = false
    end

    local function realmShift()
        local lastTpErr = ""
        local tpFailed = false
        local failedConn = TeleportService.TeleportInitFailed:Connect(function(_, tpResult, errMsg)
            tpFailed = true
            lastTpErr = tostring(tpResult) .. " " .. tostring(errMsg)
        end)

        local attempt = 0
        while LocalPlayer.Parent and K.panicTriggered do
            attempt = attempt + 1
            tpFailed = false

            -- Alternate between direct Lobby matchmaker (cleanest) and specific non-full Lobby instance
            local usedInstance = false
            if (attempt % 2) == 0 then
                local servers = cachedLobbyServers
                if #servers == 0 or (os.clock() - cachedLobbyAt) > 60 then
                    servers = fetchLobbyServers(LOBBY_PLACE_ID)
                end
                local valid = {}
                for _, srv in ipairs(servers) do
                    if type(srv) == "table" and srv.id and srv.id ~= game.JobId and not failedJobIds[srv.id] then
                        if (tonumber(srv.maxPlayers) or 0) - (tonumber(srv.playing) or 0) >= 2 then
                            table.insert(valid, srv.id)
                        end
                    end
                end
                if #valid == 0 then
                    servers = fetchLobbyServers(LOBBY_PLACE_ID)
                    for _, srv in ipairs(servers) do
                        if type(srv) == "table" and srv.id and srv.id ~= game.JobId and not failedJobIds[srv.id] then
                            table.insert(valid, srv.id)
                        end
                    end
                end
                if #valid > 0 then
                    local chosen = valid[math.random(1, math.min(#valid, 8))]
                    failedJobIds[chosen] = true
                    usedInstance = true
                    pcall(function() TeleportService:TeleportToPlaceInstance(LOBBY_PLACE_ID, chosen, LocalPlayer) end)
                end
            end

            if not usedInstance then
                pcall(function() TeleportService:Teleport(LOBBY_PLACE_ID, LocalPlayer) end)
            end

            -- Wait up to 7.5s for teleport to complete; break early if TeleportInitFailed fires
            local waitUntil = os.clock() + 7.5
            while LocalPlayer.Parent and K.panicTriggered and not tpFailed and os.clock() < waitUntil do
                task.wait(0.15)
            end

            if tpFailed and lastTpErr ~= "" then
                K.state.lastError = "Hop retry (" .. tostring(attempt) .. "): " .. lastTpErr
                -- Wait out Roblox Flooded cooldown before next attempt
                task.wait(4.0)
            else
                task.wait(1.0)
            end
        end
        pcall(function() failedConn:Disconnect() end)
    end

    local function triggerEmergency(player, reason)
        if K.panicTriggered then return end
        K.panicTriggered = true
        K.running = false
        K.state.enabled = false
        K.state.autoEat = false
        K.state.fastRecovery = false
        K.state.isGliding = false
        K.state.travelInfo = ""
        K.state.phase = "PANIC_HOP"
        K.state.lastError = "Staff detected: " .. tostring(player and player.Name or "?") .. " (" .. tostring(reason) .. ")"

        if K.Restore3dRendering then pcall(K.Restore3dRendering) end
        pcall(K.MarkCurrentRoomAvoided)
        K.Notify("EMERGENCY", K.state.lastError .. " — กำลังย้ายหนีไป Lobby!", true)

        pcall(function() RunService:UnbindFromRenderStep("DuckX_WalkAnim") end)
        pcall(K.ReleaseAllBackgroundInputs)
        K.fish.casting = false
        K.fish.inGame = false
        K.fish.activeToken = nil

        pcall(function()
            local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            if hum then hum:Move(Vector3.zero, false); hum.WalkToPoint = Vector3.zero end
        end)

        task.spawn(function()
            pcall(function()
                if RPSet2Request then RPSet2Request:InvokeServer("fishStop") end
            end)
            pcall(function()
                if K.garden and K.garden.job and K.garden.job.token and GardenRequest then
                    K.garden.seq = (K.garden.seq or 0) + 1
                    GardenRequest:FireServer(K.garden.seq, "cancel", K.garden.job.token)
                    K.garden.job = nil
                end
            end)
        end)
        task.spawn(realmShift)
    end

    local function checkPlayer(player)
        if not isArmed() then return end
        local hit, reason = isStaffPlayer(player)
        if hit and isArmed() then
            triggerEmergency(player, reason)
        end
    end

    function K.ScanAllPlayers()
        if not isArmed() then return end
        task.spawn(refreshLobbyCache, false)
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= LocalPlayer then task.spawn(checkPlayer, p) end
        end
    end

    local function watchPlayer(player)
        if not player or player == LocalPlayer then return end
        if isArmed() then task.spawn(checkPlayer, player) end
        for _, attrName in ipairs(STAFF_ATTRS) do
            addConn(player:GetAttributeChangedSignal(attrName):Connect(function()
                if isArmed() then checkPlayer(player) end
            end))
        end
    end

    for _, p in ipairs(Players:GetPlayers()) do watchPlayer(p) end
    addConn(Players.PlayerAdded:Connect(watchPlayer))
    addConn(Players.PlayerRemoving:Connect(function(p)
        if p then groupCacheByUserId[p.UserId] = nil end
    end))

    task.spawn(function()
        while K.running and not K.panicTriggered do
            if K.state.enabled then refreshLobbyCache(false) end
            task.wait(60)
        end
    end)
end

-- ============================================================================
-- 13B. Integrated Auto New-Acc Setup, Box Claimer, Settings & Unlock Mouse
-- ============================================================================
do
    local NEW_ACC_CFG = {
        TargetBoxes = { "NewPlayerChest", "CarStarterPerm", "CarSupercar7d" },
        JitterMin = 0.75,
        JitterMax = 1.25,
        StepClickJitterMin = 0.35,
        StepClickJitterMax = 0.65,
        HoldClaimSeconds = 0.68,
        SaveSettingsWait = 1.65,
        TargetGraphicsMode = "Ultra-Low",
        TargetSceneRange = 1,
        TargetFov = 100,
        MaxBoxRetries = 10,
        MaxSettingsRetries = 10,
        MidFarmRetryCooldown = 15,
    }

    local BOX_TITLE_HINTS = {
        NewPlayerChest = "กล่องผู้เล่นใหม่",
        CarStarterPerm = "กล่องรถเริ่มต้น",
        CarSupercar7d = "กล่อง SAIMAI 10F GT3",
    }

    local newAccRng = Random.new()
    local newAccState = {
        completedInitial = false,
        settingsDone = false,
        watcherStarted = false,
        carryLockedCount = 0,
        claimed = {},
        skippedUntil = {},
        midFarmCooldownUntil = 0,
        boxBusy = false,
    }

    local function naWait(seconds)
        local deadline = os.clock() + math.max(0, tonumber(seconds) or 0)
        while K.running and not K.panicTriggered and os.clock() < deadline do
            K.TouchProgress()
            task.wait(math.min(0.08, math.max(0.01, deadline - os.clock())))
        end
        return K.running and not K.panicTriggered
    end

    local function naJitter(lo, hi)
        lo = tonumber(lo) or NEW_ACC_CFG.JitterMin
        hi = tonumber(hi) or NEW_ACC_CFG.JitterMax
        if hi < lo then lo, hi = hi, lo end
        return naWait(newAccRng:NextNumber(lo, hi))
    end

    local function naStepJitter()
        return naJitter(NEW_ACC_CFG.StepClickJitterMin, NEW_ACC_CFG.StepClickJitterMax)
    end

    local function naWaitUntil(pred, timeoutSec, pollSec)
        local deadline = os.clock() + (tonumber(timeoutSec) or 6)
        local poll = tonumber(pollSec) or 0.06
        while K.running and not K.panicTriggered do
            local ok, res = pcall(pred)
            if ok and res then
                return true, res
            end
            if os.clock() >= deadline then
                return false, nil
            end
            task.wait(poll)
        end
        return false, nil
    end

    local function isGuiActuallyVisible(obj)
        if not obj or not obj.Parent then return false end
        local cur = obj
        while cur do
            if cur:IsA("ScreenGui") then
                return cur.Enabled == true
            elseif cur:IsA("GuiObject") then
                if cur.Visible == false then return false end
            elseif not cur:IsA("Folder") then
                return true
            end
            cur = cur.Parent
        end
        return true
    end

    local function fireButtonActivated(btn)
        if not btn or not btn.Parent then return false end
        if type(firesignal) == "function" then
            if pcall(firesignal, btn.Activated) then
                return true
            end
        end
        if type(getconnections) == "function" then
            local ok, conns = pcall(getconnections, btn.Activated)
            if ok and type(conns) == "table" and #conns > 0 then
                for _, c in ipairs(conns) do
                    pcall(function() c:Fire() end)
                end
                return true
            end
        end
        return false
    end

    local function sendKeyPress(keyCode)
        local ok, vim = pcall(function() return game:GetService("VirtualInputManager") end)
        if not ok or not vim then return false end
        pcall(function() vim:SendKeyEvent(true, keyCode, false, game) end)
        task.wait(0.05)
        pcall(function() vim:SendKeyEvent(false, keyCode, false, game) end)
        return true
    end

    local function getRewardPopup()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local fx = pg and pg:FindFirstChild("SaimaiRewardFX")
        local resultFrame = fx and fx:FindFirstChild("RewardResult")
        if not resultFrame or not resultFrame.Parent then
            return nil, nil
        end
        local holdBtn = resultFrame:FindFirstChild("HoldToClaim")
        if not holdBtn then
            for _, d in ipairs(resultFrame:GetDescendants()) do
                if d:IsA("TextButton") and (d.Name == "HoldToClaim" or string.find(d.Text or "", "รับของ", 1, true)) then
                    holdBtn = d
                    break
                end
            end
        end
        return resultFrame, holdBtn
    end

    local function hasActiveRewardPopup()
        if LocalPlayer:GetAttribute("SaimaiRewardOpen") == true then
            return true
        end
        local resultFrame = getRewardPopup()
        return resultFrame ~= nil
    end

    local function getButtonCenterViewport(guiObj)
        local absPos = guiObj.AbsolutePosition
        local absSize = guiObj.AbsoluteSize
        local cx = absPos.X + absSize.X * 0.5
        local cy = absPos.Y + absSize.Y * 0.5
        local sg = guiObj:FindFirstAncestorOfClass("ScreenGui")
        if not sg or not sg.IgnoreGuiInset then
            local okIn, inset = pcall(function() return GuiService:GetGuiInset() end)
            if okIn and typeof(inset) == "Vector2" then
                cx += inset.X
                cy += inset.Y
            end
        end
        return math.floor(cx), math.floor(cy)
    end

    local function claimOneRewardPopup()
        local resultFrame, holdBtn = getRewardPopup()
        if not resultFrame then
            return LocalPlayer:GetAttribute("SaimaiRewardOpen") ~= true
        end
        if not holdBtn then
            naWaitUntil(function()
                local _, b = getRewardPopup()
                if b and b.Visible then
                    holdBtn = b
                    return true
                end
                return false
            end, 5.0, 0.06)
        end
        if not holdBtn or not holdBtn.Parent then
            return not hasActiveRewardPopup()
        end
        if not naJitter() then return false end

        resultFrame, holdBtn = getRewardPopup()
        if not resultFrame then return true end

        local cx, cy = getButtonCenterViewport(holdBtn)
        local fakeTouch = {
            UserInputType = Enum.UserInputType.Touch,
            UserInputState = Enum.UserInputState.Begin,
            Position = Vector3.new(cx, cy, 0),
        }
        local firedSignal = false
        if type(firesignal) == "function" then
            firedSignal = pcall(firesignal, holdBtn.InputBegan, fakeTouch)
        end
        if not firedSignal and type(getconnections) == "function" then
            local ok, conns = pcall(getconnections, holdBtn.InputBegan)
            if ok and type(conns) == "table" and #conns > 0 then
                for _, c in ipairs(conns) do
                    pcall(function() c:Fire(fakeTouch) end)
                end
                firedSignal = true
            end
        end
        if firedSignal then
            local closed = naWaitUntil(function()
                return getRewardPopup() ~= resultFrame
            end, 2.2, 0.06)
            if closed then return true end
        end

        local okVim, vim = pcall(function() return game:GetService("VirtualInputManager") end)
        if okVim and vim and holdBtn.Parent then
            local x, y = getButtonCenterViewport(holdBtn)
            pcall(function()
                vim:SendMouseMoveEvent(x, y, game)
                task.wait(0.05)
                vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
            end)
            naWait(NEW_ACC_CFG.HoldClaimSeconds)
            pcall(function()
                vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
            end)
            return naWaitUntil(function()
                return getRewardPopup() ~= resultFrame
            end, 1.5, 0.06)
        end
        return false
    end

    local function clearAllRewardPopups(maxRounds)
        local rounds = 0
        local limit = tonumber(maxRounds) or 8
        while K.running and not K.panicTriggered and rounds < limit do
            if not hasActiveRewardPopup() then
                naWait(0.25)
                if not hasActiveRewardPopup() then
                    return true
                end
            end
            rounds = rounds + 1
            K.state.phase = "REWARD_POPUP"
            K.state.travelInfo = "พบหน้าต่างรับของ • กำลังกดรับของค้าง..."
            claimOneRewardPopup()
            if not naJitter(0.45, 0.75) then
                return false
            end
        end
        return not hasActiveRewardPopup()
    end

    local function getBagCount(itemId)
        return tonumber(LocalPlayer:GetAttribute("SaimaiBagItem_" .. tostring(itemId))) or 0
    end

    local function getPendingTargetBoxes()
        local now = os.clock()
        local list = {}
        for _, boxId in ipairs(NEW_ACC_CFG.TargetBoxes) do
            if getBagCount(boxId) > 0 and now >= (newAccState.skippedUntil[boxId] or 0) then
                table.insert(list, boxId)
            end
        end
        return list
    end

    local function getInventoryRefs()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local inv = pg and pg:FindFirstChild("SaimaiInventoryGui")
        if not inv then return nil end
        local root = inv:FindFirstChild("InventoryModalRoot")
        local container = root and root:FindFirstChild("InventoryContainer")
        local mainShell = container and container:FindFirstChild("MainShell")
        local filterBar = mainShell and mainShell:FindFirstChild("FilterBar")
        local filterFrame = filterBar and filterBar:FindFirstChild("Frame")
        local searchBar = filterBar and filterBar:FindFirstChild("SearchBar")
        local boardPanel = mainShell and mainShell:FindFirstChild("BoardPanel")
        local footerBar = mainShell and mainShell:FindFirstChild("FooterBar")
        local quickActions = footerBar and footerBar:FindFirstChild("QuickActions")
        local overlay = container and container:FindFirstChild("SkinUseOverlay")

        local scrollingGrid = nil
        if boardPanel then
            scrollingGrid = boardPanel:FindFirstChildOfClass("ScrollingFrame")
            if not scrollingGrid then
                for _, d in ipairs(boardPanel:GetDescendants()) do
                    if d:IsA("ScrollingFrame") then
                        scrollingGrid = d
                        break
                    end
                end
            end
        end
        return {
            gui = inv,
            root = root,
            bagToggleBtn = inv:FindFirstChild("BagToggleBtn"),
            closeBtn = filterBar and filterBar:FindFirstChild("CloseBtn"),
            catAllBtn = filterFrame and filterFrame:FindFirstChild("Cat_ALL"),
            searchInput = searchBar and searchBar:FindFirstChild("SearchInput"),
            scrollingGrid = scrollingGrid,
            useBtn = quickActions and quickActions:FindFirstChild("UseBtn"),
            overlay = overlay,
        }
    end

    local function ensureInventoryOpen(wantOpen, maxAttempts)
        local attempts = 0
        local limit = tonumber(maxAttempts) or 6
        while K.running and not K.panicTriggered and attempts < limit do
            local isOpen = LocalPlayer:GetAttribute("SaimaiInventoryOpen") == true
            if isOpen == wantOpen then
                return true
            end
            attempts = attempts + 1
            local refs = getInventoryRefs()
            if wantOpen then
                if refs and refs.bagToggleBtn then
                    fireButtonActivated(refs.bagToggleBtn)
                end
            else
                if refs and refs.closeBtn and isGuiActuallyVisible(refs.closeBtn) then
                    fireButtonActivated(refs.closeBtn)
                elseif refs and refs.bagToggleBtn then
                    fireButtonActivated(refs.bagToggleBtn)
                end
            end
            naWaitUntil(function()
                return (LocalPlayer:GetAttribute("SaimaiInventoryOpen") == true) == wantOpen
            end, 1.5, 0.06)
            if (LocalPlayer:GetAttribute("SaimaiInventoryOpen") == true) == wantOpen then
                return true
            end
            if not naJitter(0.35, 0.65) then
                return false
            end
        end
        return (LocalPlayer:GetAttribute("SaimaiInventoryOpen") == true) == wantOpen
    end

    local function closeSkinUseOverlayIfOpen(refs)
        if not refs or not refs.overlay or not refs.overlay.Visible then
            return true
        end
        for _, d in ipairs(refs.overlay:GetDescendants()) do
            if d:IsA("TextButton") and d.Text == "ปิด" then
                fireButtonActivated(d)
                naWaitUntil(function() return not refs.overlay.Visible end, 1.0, 0.05)
                naJitter(0.25, 0.45)
                return not refs.overlay.Visible
            end
        end
        return false
    end

    local function prepareInventoryFilter(refs)
        if refs.searchInput and refs.searchInput:IsA("TextBox") and refs.searchInput.Text ~= "" then
            refs.searchInput.Text = ""
            if not naJitter(0.35, 0.65) then return false end
        end
        if refs.catAllBtn then
            fireButtonActivated(refs.catAllBtn)
            if not naJitter(0.35, 0.65) then return false end
        end
        return true
    end

    local function findInventoryCard(refs, itemId)
        if not refs or not refs.scrollingGrid then return nil end
        return refs.scrollingGrid:FindFirstChild("SkinItem_" .. itemId)
            or refs.scrollingGrid:FindFirstChild("Item_" .. itemId)
    end

    local function isCardSelected(card)
        local glow = card and card:FindFirstChild("FrostGlow")
        return glow and glow:IsA("ImageLabel") and glow.ImageTransparency < 0.3
    end

    local function isOverlayMatchingBox(overlay, boxId)
        local hint = BOX_TITLE_HINTS[boxId]
        if not hint or not overlay or not overlay.Visible then return true end
        for _, d in ipairs(overlay:GetDescendants()) do
            if d:IsA("TextLabel") and type(d.Text) == "string" and string.find(d.Text, hint, 1, true) then
                return true
            end
        end
        return false
    end

    local function findOverlayConfirmButton(overlay)
        if not overlay or not overlay.Visible then return nil end
        for _, d in ipairs(overlay:GetDescendants()) do
            if d:IsA("TextButton")
                and d.Visible
                and d.Name ~= "GiveKeyBtn"
                and d.Parent ~= overlay then
                local t = d.Text or ""
                if t ~= ""
                    and t ~= "ปิด"
                    and t ~= "ใช้ไม่ได้"
                    and not string.find(t, "ปลดล็อกแล้ว", 1, true)
                    and not string.find(t, "กำลัง", 1, true) then
                    return d
                end
            end
        end
        return nil
    end

    local function scrollCardIntoView(scrollingGrid, card)
        if not scrollingGrid or not card then return end
        local gridPos = scrollingGrid.AbsolutePosition.Y
        local gridSize = scrollingGrid.AbsoluteSize.Y
        local cardPos = card.AbsolutePosition.Y
        local cardSize = card.AbsoluteSize.Y
        if cardPos < gridPos or (cardPos + cardSize) > (gridPos + gridSize) then
            local offsetY = math.max(0, scrollingGrid.CanvasPosition.Y + (cardPos - gridPos) - 16)
            scrollingGrid.CanvasPosition = Vector2.new(0, offsetY)
        end
    end

    local function claimSingleBox(boxId)
        local tries = 0
        while K.running and not K.panicTriggered and getBagCount(boxId) > 0 and tries < NEW_ACC_CFG.MaxBoxRetries do
            tries = tries + 1
            K.TouchProgress()
            clearAllRewardPopups(6)
            if not ensureInventoryOpen(true, 6) then
                return false
            end

            local refs = getInventoryRefs()
            if not refs then
                naJitter()
            else
                if refs.overlay and refs.overlay.Visible and not isOverlayMatchingBox(refs.overlay, boxId) then
                    closeSkinUseOverlayIfOpen(refs)
                end

                local overlayReady = refs.overlay and refs.overlay.Visible and isOverlayMatchingBox(refs.overlay, boxId)
                if not overlayReady then
                    local card = findInventoryCard(refs, boxId)
                    if not card then
                        prepareInventoryFilter(refs)
                        naWaitUntil(function()
                            card = findInventoryCard(refs, boxId)
                            return card ~= nil
                        end, 1.8, 0.08)
                    end

                    if card then
                        scrollCardIntoView(refs.scrollingGrid, card)
                        if not isCardSelected(card) then
                            K.state.phase = "NEW_ACC_BOXES"
                            K.state.travelInfo = string.format("เลือก %s (x%d)...", boxId, getBagCount(boxId))
                            fireButtonActivated(card)
                            if not naJitter() then return false end
                            refs = getInventoryRefs()
                        end

                        local verifiedCard = findInventoryCard(refs, boxId)
                        if verifiedCard and not isCardSelected(verifiedCard) then
                            fireButtonActivated(verifiedCard)
                            if not naJitter(0.35, 0.65) then return false end
                            refs = getInventoryRefs()
                        end

                        if refs and refs.useBtn then
                            K.state.phase = "NEW_ACC_BOXES"
                            K.state.travelInfo = string.format("กดเปิด %s...", boxId)
                            fireButtonActivated(refs.useBtn)
                            naWaitUntil(function()
                                return refs.overlay and refs.overlay.Visible
                            end, 1.8, 0.05)
                        end
                    else
                        K.state.phase = "NEW_ACC_BOXES"
                        K.state.travelInfo = string.format("กำลังหากล่อง %s...", boxId)
                    end
                end

                refs = getInventoryRefs()
                if refs and refs.overlay and refs.overlay.Visible and isOverlayMatchingBox(refs.overlay, boxId) then
                    if not naJitter() then return false end
                    local confirmBtn = findOverlayConfirmButton(refs.overlay)
                    if confirmBtn then
                        local beforeCount = getBagCount(boxId)
                        K.state.phase = "NEW_ACC_BOXES"
                        K.state.travelInfo = string.format("กด \"%s\" (%s)...", confirmBtn.Text, boxId)
                        fireButtonActivated(confirmBtn)

                        local gotPopup = naWaitUntil(hasActiveRewardPopup, 4.5, 0.06)
                        if not gotPopup and getBagCount(boxId) < beforeCount then
                            gotPopup = naWaitUntil(hasActiveRewardPopup, 2.0, 0.06)
                        end
                        clearAllRewardPopups(6)

                        if getBagCount(boxId) < beforeCount then
                            newAccState.claimed[boxId] = (newAccState.claimed[boxId] or 0) + (beforeCount - getBagCount(boxId))
                            K.state.impoundSynced = false
                            K.state.impoundCooldownUntil = 0
                            K.state.travelInfo = string.format("รับ %s สำเร็จ!", boxId)
                        end
                    else
                        -- Overlay visible without an actionable button (e.g. already unlocked)
                        newAccState.skippedUntil[boxId] = os.clock() + 300
                        closeSkinUseOverlayIfOpen(refs)
                        break
                    end
                end

                if getBagCount(boxId) > 0 and not naJitter() then
                    return false
                end
            end
        end

        if getBagCount(boxId) > 0 and (os.clock() >= (newAccState.skippedUntil[boxId] or 0)) then
            newAccState.skippedUntil[boxId] = os.clock() + NEW_ACC_CFG.MidFarmRetryCooldown
            return false
        end
        return true
    end

    local function runClaimTargetBoxes()
        local pending = getPendingTargetBoxes()
        local hasPopup = hasActiveRewardPopup()
        if #pending == 0 and not hasPopup then
            return true, false -- Zero-jitter Fast-Skip
        end

        K.state.phase = "NEW_ACC_BOXES"
        if hasPopup then
            clearAllRewardPopups(6)
        end

        pending = getPendingTargetBoxes()
        local didWork = false
        if #pending > 0 then
            didWork = true
            K.state.travelInfo = string.format("กำลังเปิดกระเป๋าเพื่อรับกล่องเริ่มต้น (%d รายการ)...", #pending)
            if ensureInventoryOpen(true, 6) and naJitter() then
                local refs = getInventoryRefs()
                if refs then
                    prepareInventoryFilter(refs)
                    naJitter()
                end
                for _, boxId in ipairs(pending) do
                    if not (K.running and not K.panicTriggered) then break end
                    if getBagCount(boxId) > 0 then
                        claimSingleBox(boxId)
                    end
                end
            end
        end

        clearAllRewardPopups(6)
        local finalRefs = getInventoryRefs()
        if finalRefs then closeSkinUseOverlayIfOpen(finalRefs) end
        ensureInventoryOpen(false, 5)
        naJitter(0.25, 0.45)
        return #getPendingTargetBoxes() == 0, didWork
    end

    local function areAllSettingsAlreadyTarget()
        local gfxOk = LocalPlayer:GetAttribute("Setting_graphicsMode") == NEW_ACC_CFG.TargetGraphicsMode
            and LocalPlayer:GetAttribute("SaimaiGraphicsTier") == NEW_ACC_CFG.TargetGraphicsMode
        local rangeOk = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")) == NEW_ACC_CFG.TargetSceneRange
        local fovOk = math.round(tonumber(LocalPlayer:GetAttribute("Setting_fov")) or 0) == NEW_ACC_CFG.TargetFov
        return gfxOk and rangeOk and fovOk
    end

    local function getAllMenuRefs()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local am = pg and pg:FindFirstChild("AllMenu")
        if not am then return nil end
        local topNavbar = am:FindFirstChild("TopNavbar")
        local topInner = topNavbar and topNavbar:FindFirstChild("TopInner")
        local navTabs = topInner and topInner:FindFirstChild("NavTabs")
        local utilPill = topInner and topInner:FindFirstChild("UtilPill")
        local openAnchor = am:FindFirstChild("OpenMenuAnchor")
        local panel = am:FindFirstChild("Panel")
        local midHost = panel and panel:FindFirstChild("MidHost")
        local pageSettings = midHost and midHost:FindFirstChild("Page_Settings")
        local pageFrame = pageSettings and pageSettings:FindFirstChild("Frame")

        return {
            gui = am,
            openMenuBtn = openAnchor and openAnchor:FindFirstChild("OpenMenu"),
            closeBtn = utilPill and utilPill:FindFirstChild("CloseButton"),
            navSettingsBtn = navTabs and navTabs:FindFirstChild("Nav_Settings"),
            pageSettings = pageSettings,
            pageFrame = pageFrame,
            graphicsQuality = pageFrame and pageFrame:FindFirstChild("GraphicsQuality"),
            scrollingFrame = pageFrame and pageFrame:FindFirstChild("ScrollingFrame"),
        }
    end

    local function ensureAllMenuOpen(wantOpen, maxAttempts)
        local attempts = 0
        local limit = tonumber(maxAttempts) or 6
        while K.running and not K.panicTriggered and attempts < limit do
            local isOpen = LocalPlayer:GetAttribute("RainbowMenuOpen") == true
            if isOpen == wantOpen then return true end
            attempts = attempts + 1
            local refs = getAllMenuRefs()
            if wantOpen then
                clearAllRewardPopups(4)
                ensureInventoryOpen(false, 4)
                if refs and refs.openMenuBtn then
                    fireButtonActivated(refs.openMenuBtn)
                end
            else
                if refs and refs.closeBtn and isGuiActuallyVisible(refs.closeBtn) then
                    fireButtonActivated(refs.closeBtn)
                end
            end
            naWaitUntil(function()
                return (LocalPlayer:GetAttribute("RainbowMenuOpen") == true) == wantOpen
            end, 1.5, 0.06)
            if (LocalPlayer:GetAttribute("RainbowMenuOpen") == true) == wantOpen then
                return true
            end
            if not naJitter(0.35, 0.65) then return false end
        end
        return (LocalPlayer:GetAttribute("RainbowMenuOpen") == true) == wantOpen
    end

    local function ensureSettingsTabAndAllFilter(refs)
        local tries = 0
        while K.running and not K.panicTriggered and tries < 6 do
            if refs.pageSettings and refs.pageSettings.Visible then break end
            tries = tries + 1
            if refs.navSettingsBtn then fireButtonActivated(refs.navSettingsBtn) end
            naWaitUntil(function() return refs.pageSettings and refs.pageSettings.Visible end, 1.2, 0.06)
            if refs.pageSettings and refs.pageSettings.Visible then break end
            if not naJitter(0.35, 0.65) then return false end
        end
        if not (refs.pageSettings and refs.pageSettings.Visible) then return false end
        if not naJitter(0.35, 0.65) then return false end

        if refs.pageFrame then
            for _, child in ipairs(refs.pageFrame:GetDescendants()) do
                if child:IsA("TextButton") then
                    local lbl = child:FindFirstChildOfClass("TextLabel")
                    if (lbl and lbl.Text == "ทั้งหมด") or child.Text == "ทั้งหมด" then
                        fireButtonActivated(child)
                        naJitter(0.35, 0.65)
                        break
                    end
                end
            end
        end
        return true
    end

    local function findSettingsRow(refs, titlePatterns)
        if not refs or not refs.scrollingFrame then return nil end
        local container = refs.scrollingFrame:FindFirstChild("Frame") or refs.scrollingFrame
        for _, card in ipairs(container:GetChildren()) do
            if card:IsA("Frame") then
                for _, d in ipairs(card:GetDescendants()) do
                    if d:IsA("TextLabel") and type(d.Text) == "string" then
                        for _, pat in ipairs(titlePatterns) do
                            if string.find(d.Text, pat, 1, true) then
                                return card
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    local function findStepButtonsInRow(row)
        local downBtn, upBtn, valLabel = nil, nil, nil
        if not row then return nil, nil, nil end
        for _, d in ipairs(row:GetDescendants()) do
            if d:IsA("TextButton") then
                local t = d.Text or ""
                if d.Name == "SceneDown" or t == "−" or t == "-" then
                    downBtn = d
                elseif d.Name == "SceneUp" or t == "+" then
                    upBtn = d
                end
            elseif d:IsA("TextLabel") then
                local t = d.Text or ""
                if t == "ประหยัด" or t == "สมดุล" or t == "สูง" or t == "สูงสุด" or string.match(t, "^%d+°$") then
                    valLabel = d
                end
            end
        end
        return downBtn, upBtn, valLabel
    end

    local function applyUltraLowGraphics(refs)
        local gfx = refs.graphicsQuality
        if not gfx then return false end
        local btnHolder = gfx:FindFirstChild("Frame")
        local ultraLowBtn = btnHolder and btnHolder:FindFirstChild(NEW_ACC_CFG.TargetGraphicsMode)
        local persistenceLbl = gfx:FindFirstChild("Persistence")

        local tries = 0
        while K.running and not K.panicTriggered and tries < NEW_ACC_CFG.MaxSettingsRetries do
            tries = tries + 1
            local modeOk = LocalPlayer:GetAttribute("Setting_graphicsMode") == NEW_ACC_CFG.TargetGraphicsMode
            local tierOk = LocalPlayer:GetAttribute("SaimaiGraphicsTier") == NEW_ACC_CFG.TargetGraphicsMode
            local btnSelected = ultraLowBtn and ultraLowBtn:GetAttribute("Selected") == true
            if modeOk and tierOk and (btnSelected or not ultraLowBtn) then
                return true
            end
            K.state.phase = "NEW_ACC_SETTINGS"
            K.state.travelInfo = "กำลังปรับคุณภาพกราฟิกเป็น Ultra-Low..."
            if ultraLowBtn then fireButtonActivated(ultraLowBtn) end
            naWaitUntil(function()
                local okMode = LocalPlayer:GetAttribute("Setting_graphicsMode") == NEW_ACC_CFG.TargetGraphicsMode
                local okTier = LocalPlayer:GetAttribute("SaimaiGraphicsTier") == NEW_ACC_CFG.TargetGraphicsMode
                local okSel = not ultraLowBtn or ultraLowBtn:GetAttribute("Selected") == true
                local saved = not persistenceLbl or persistenceLbl.Text == "บันทึกแล้ว"
                return okMode and okTier and okSel and saved
            end, 4.0, 0.08)
            if not naJitter() then return false end
        end
        return LocalPlayer:GetAttribute("Setting_graphicsMode") == NEW_ACC_CFG.TargetGraphicsMode
    end

    local function applySceneRangeEco(refs)
        local tries = 0
        while K.running and not K.panicTriggered and tries < NEW_ACC_CFG.MaxSettingsRetries do
            tries = tries + 1
            local cur = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange"))
            local row = findSettingsRow(refs, { "ระยะโหลดฉาก" })
            local downBtn, upBtn, valLbl = findStepButtonsInRow(row)
            if cur == NEW_ACC_CFG.TargetSceneRange and (not valLbl or valLbl.Text == "ประหยัด") then
                return true
            end
            K.state.phase = "NEW_ACC_SETTINGS"
            K.state.travelInfo = string.format("ปรับระยะโหลดฉาก -> ประหยัด (%s)...", tostring(cur))
            if cur == nil or cur > NEW_ACC_CFG.TargetSceneRange then
                if downBtn then fireButtonActivated(downBtn) end
            elseif cur < NEW_ACC_CFG.TargetSceneRange then
                if upBtn then fireButtonActivated(upBtn) end
            end
            if not naStepJitter() then return false end
        end
        return tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")) == NEW_ACC_CFG.TargetSceneRange
    end

    local function applyCameraFov100(refs)
        local tries = 0
        while K.running and not K.panicTriggered and tries < NEW_ACC_CFG.MaxSettingsRetries do
            tries = tries + 1
            local cur = math.round(tonumber(LocalPlayer:GetAttribute("Setting_fov")) or 50)
            local row = findSettingsRow(refs, { "มุมมองกล้อง", "มุมมองของกล้อง", "FOV 45" })
            local downBtn, upBtn, valLbl = findStepButtonsInRow(row)
            local labelVal = valLbl and tonumber(string.match(valLbl.Text or "", "(%d+)"))
            if cur == NEW_ACC_CFG.TargetFov and (not labelVal or labelVal == NEW_ACC_CFG.TargetFov) then
                return true
            end
            K.state.phase = "NEW_ACC_SETTINGS"
            K.state.travelInfo = string.format("ปรับมุมมองกล้อง -> 100° (ปัจจุบัน: %d°)...", cur)
            if cur < NEW_ACC_CFG.TargetFov then
                if upBtn then fireButtonActivated(upBtn) end
            else
                if downBtn then fireButtonActivated(downBtn) end
            end
            if not naStepJitter() then return false end
        end
        return math.round(tonumber(LocalPlayer:GetAttribute("Setting_fov")) or 0) == NEW_ACC_CFG.TargetFov
    end

    local function runApplySettings()
        if areAllSettingsAlreadyTarget() then
            newAccState.settingsDone = true
            return true, false -- Zero-jitter Fast-Skip
        end

        K.state.phase = "NEW_ACC_SETTINGS"
        K.state.travelInfo = "กำลังเปิดเมนูตั้งค่า (F5)..."
        if not ensureAllMenuOpen(true, 6) then return false, true end
        if not naJitter() then return false, true end

        local refs = getAllMenuRefs()
        if not refs or not ensureSettingsTabAndAllFilter(refs) then
            ensureAllMenuOpen(false, 4)
            return false, true
        end
        if not naJitter() then
            ensureAllMenuOpen(false, 4)
            return false, true
        end

        refs = getAllMenuRefs()
        if not refs then
            ensureAllMenuOpen(false, 4)
            return false, true
        end

        applyUltraLowGraphics(refs)
        if not naJitter() then ensureAllMenuOpen(false, 4); return false, true end
        applySceneRangeEco(refs)
        if not naJitter() then ensureAllMenuOpen(false, 4); return false, true end
        applyCameraFov100(refs)

        K.state.travelInfo = "รอเกมบันทึก Settings ขึ้นเซิร์ฟเวอร์..."
        naWait(NEW_ACC_CFG.SaveSettingsWait)
        newAccState.settingsDone = areAllSettingsAlreadyTarget()
        ensureAllMenuOpen(false, 5)
        naJitter(0.25, 0.45)
        return newAccState.settingsDone, true
    end

    local function hideCarryPickerInstance(inst)
        if inst and inst.Parent and inst.Name == "CarryStylePicker" and inst:IsA("GuiObject") then
            inst.Visible = false
        end
    end

    local function canOpenHiddenCarrySafely()
        if not (K.running and not K.panicTriggered) then return false end
        if GuiService.MenuIsOpen or UserInputService:GetFocusedTextBox() ~= nil then
            return false
        end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (ch and hum and hum.Health > 0) then return false end
        if hum.SeatPart ~= nil then return false end
        if ch:GetAttribute("SaimaiRagdoll") == true or K.state.isGliding then return false end
        if ch:GetAttribute("SaimaiCarried") == true then return false end

        local blockers = {
            "SaimaiInLobby", "SaimaiDead", "SaimaiInVehicle", "SaimaiTrunkOpen",
            "SaimaiDressingOpen", "RainbowMenuOpen", "SaimaiInventoryOpen",
            "SaimaiAdminOpen", "SaimaiScoreboardOpen", "SaimaiIdCardEditorOpen",
            "SaimaiEmoteMenuOpen", "SaimaiMobileEditOpen", "SaimaiKeybindCapturing",
            "SaimaiCuffed", "SaimaiJailed", "SaimaiRewardOpen", "SaimaiPhoneOpen",
            "SaimaiVendingOpen", "SaimaiCraftOpen", "SaimaiVaultOpen",
            "SaimaiCarStashOpen", "SaimaiGardenInput", "SaimaiFishCheckOpen",
            "SaimaiOreUIOpen", "SaimaiAnimBrowserOpen", "Saimai5v5MenuOpen",
            "SaimaiRoomBrowserOpen", "Saimai15v15MenuOpen", "SaimaiHospitalConfirmOpen",
            "SaimaiCarTuning", "SaimaiPhotoCamOpen", "SaimaiBusy",
        }
        for _, attr in ipairs(blockers) do
            if LocalPlayer:GetAttribute(attr) == true then
                return false
            end
        end
        if LocalPlayer:GetAttribute("SaimaiDraggedBy") ~= nil and LocalPlayer:GetAttribute("SaimaiDraggedBy") ~= false then
            return false
        end

        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local carryGui = pg and pg:FindFirstChild("SaimaiCarryUI")
        if not carryGui then return false end
        local carryStatus = carryGui:FindFirstChild("CarryStatus")
        if carryStatus and carryStatus:IsA("GuiObject") and carryStatus.Visible then
            return false
        end
        return true
    end

    local function triggerHiddenCarryPicker()
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local carryGui = pg and pg:FindFirstChild("SaimaiCarryUI")
        if not carryGui then return false end

        local function confirmAndHide()
            if LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") == true then
                hideCarryPickerInstance(carryGui:FindFirstChild("CarryStylePicker"))
                newAccState.carryLockedCount += 1
                return true
            end
            return false
        end
        if confirmAndHide() then return true end

        local mobileBtn = carryGui:FindFirstChild("CarryMobileButton")
        if mobileBtn and mobileBtn:IsA("GuiButton") then
            fireButtonActivated(mobileBtn)
            if naWaitUntil(function() return LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") == true end, 1.2, 0.04) then
                return confirmAndHide()
            end
        end
        if confirmAndHide() then return true end

        sendKeyPress(Enum.KeyCode.F8)
        if naWaitUntil(function() return LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") == true end, 1.2, 0.04) then
            return confirmAndHide()
        end
        return false
    end

    function K.StartUnlockMouseWatcher()
        if newAccState.watcherStarted then return end
        newAccState.watcherStarted = true

        task.spawn(function()
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            local carryGui = pg and pg:WaitForChild("SaimaiCarryUI", 10)
            if carryGui then
                for _, child in ipairs(carryGui:GetChildren()) do
                    hideCarryPickerInstance(child)
                end
                addConn(carryGui.ChildAdded:Connect(function(child)
                    if K.running and not K.panicTriggered then
                        hideCarryPickerInstance(child)
                    end
                end))
            end

            while K.running and not K.panicTriggered do
                if LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") ~= true and canOpenHiddenCarrySafely() then
                    if not naJitter(0.45, 0.85) then break end
                    if LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") ~= true and canOpenHiddenCarrySafely() then
                        triggerHiddenCarryPicker()
                    end
                else
                    local pgNow = LocalPlayer:FindFirstChild("PlayerGui")
                    local cgNow = pgNow and pgNow:FindFirstChild("SaimaiCarryUI")
                    if cgNow then
                        hideCarryPickerInstance(cgNow:FindFirstChild("CarryStylePicker"))
                    end
                end
                task.wait(0.45)
            end
        end)
    end

    function K.WaitReadyForNewAcc()
        K.state.phase = "NEW_ACC_READY"
        K.state.travelInfo = "รอเข้าเมืองและรอ UI โหลดครบ..."
        while K.running and not K.panicTriggered do
            local pg = LocalPlayer:FindFirstChild("PlayerGui")
            local ch = LocalPlayer.Character
            local hum = ch and ch:FindFirstChildOfClass("Humanoid")
            local hrp = ch and ch:FindFirstChild("HumanoidRootPart")

            local inLobby = LocalPlayer:GetAttribute("SaimaiInLobby") == true
            local loadingGui = pg and pg:FindFirstChild("SaimaiLoading")
            local invGui = pg and pg:FindFirstChild("SaimaiInventoryGui")
            local allMenu = pg and pg:FindFirstChild("AllMenu")
            local carryGui = pg and pg:FindFirstChild("SaimaiCarryUI")
            local settingsHydrated = (LocalPlayer:GetAttribute("Setting_fov") ~= nil)
                and (LocalPlayer:GetAttribute("Setting_graphicsMode") ~= nil)

            if not inLobby
                and not loadingGui
                and ch and hum and hum.Health > 0 and hrp
                and invGui and allMenu and carryGui and settingsHydrated then
                return true
            end
            K.TouchProgress()
            task.wait(0.25)
        end
        return false
    end

    function K.HasPendingTargetBoxes()
        if os.clock() < (newAccState.midFarmCooldownUntil or 0) then
            return false
        end
        return (#getPendingTargetBoxes() > 0) or hasActiveRewardPopup()
    end

    function K.CanClaimTargetBoxesSafely()
        if not (K.running and not K.panicTriggered and K.IsAlive()) then return false end
        if K.fish.inGame or K.fish.checkActive then return false end
        if LocalPlayer:GetAttribute("SaimaiFishCheckOpen") == true then return false end
        if K.garden and K.garden.job then return false end
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (ch and hum) then return false end
        if hum.SeatPart ~= nil then return false end
        if ch:GetAttribute("SaimaiRagdoll") == true or K.state.isGliding then return false end
        return true
    end

    function K.RunInitialNewAccSetup()
        if not K.WaitReadyForNewAcc() then return false end

        local didAny = false
        local _, didBoxes = runClaimTargetBoxes()
        if didBoxes then didAny = true end

        if not (K.running and not K.panicTriggered) then return false end
        local _, didSettings = runApplySettings()
        if didSettings then didAny = true end

        newAccState.completedInitial = true
        if K.SetBlackScreenPaused then
            K.SetBlackScreenPaused("init_new_acc", false)
        end
        K.StartUnlockMouseWatcher()
        K.state.travelInfo = ""
        if didAny then
            K.Notify("DuckX Kaitun", "ตรวจสอบกล่องเริ่มต้นและตั้งค่า F5 เรียบร้อย!", false, "newacc_done", 5)
        end
        return true
    end

    function K.CheckAndClaimTargetBoxes(hasLock)
        if not (K.running and not K.panicTriggered) then return false end
        if newAccState.boxBusy then return false end
        if #getPendingTargetBoxes() == 0 and not hasActiveRewardPopup() then
            return true
        end

        local acquiredHere = false
        if not hasLock then
            if not K.AcquirePhysical("NewAccBoxes", 65, 10) then
                return false
            end
            acquiredHere = true
        end

        newAccState.boxBusy = true
        local prevPhase = K.state.phase
        if (K.fish.casting or K.fish.inGame) and RPSet2Request then
            safeInvoke(RPSet2Request, 4, "fishStop")
            K.fish.casting = false
            K.fish.inGame = false
            K.fish.activeToken = nil
            K.fish.currentSpot = nil
        end

        if K.SetBlackScreenPaused then
            K.SetBlackScreenPaused("mid_new_acc", true)
        end
        local okCall, okClean = pcall(runClaimTargetBoxes)
        if K.SetBlackScreenPaused then
            K.SetBlackScreenPaused("mid_new_acc", false)
        end

        K.state.travelInfo = ""
        if K.state.enabled and (K.state.phase == "NEW_ACC_BOXES" or K.state.phase == "REWARD_POPUP") then
            K.state.phase = (prevPhase ~= "NEW_ACC_BOXES" and prevPhase ~= "REWARD_POPUP") and prevPhase or "PREP"
        end
        newAccState.boxBusy = false
        if acquiredHere then
            K.ReleasePhysical("NewAccBoxes")
        end

        if not okCall or not okClean then
            if #getPendingTargetBoxes() > 0 then
                newAccState.midFarmCooldownUntil = os.clock() + NEW_ACC_CFG.MidFarmRetryCooldown
            end
            return false
        end
        return true
    end

    function K.GetNewAccStatus()
        return {
            completedInitial = newAccState.completedInitial,
            settingsDone = areAllSettingsAlreadyTarget(),
            carryLockedCount = newAccState.carryLockedCount,
            claimed = newAccState.claimed,
            pendingBoxes = getPendingTargetBoxes(),
            mouseBehavior = tostring(UserInputService.MouseBehavior),
            mouseIconEnabled = UserInputService.MouseIconEnabled,
            carryMenuOpen = LocalPlayer:GetAttribute("SaimaiCarryMenuOpen") == true,
        }
    end

    for _, boxId in ipairs(NEW_ACC_CFG.TargetBoxes) do
        addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiBagItem_" .. boxId):Connect(function()
            if K.running and not K.panicTriggered and getBagCount(boxId) > 0 then
                newAccState.skippedUntil[boxId] = nil
                newAccState.midFarmCooldownUntil = 0
            end
        end))
    end
end

-- ============================================================================
-- 14. Orchestrator, Watchdog, Cash Listener & Public Headless API
-- ============================================================================
function K.StartFarm()
    if K.panicTriggered or not K.running then return false end
    if getCfg().AutoFarm == false then return false end
    if K.HasPendingTargetBoxes and K.HasPendingTargetBoxes() and K.CanClaimTargetBoxesSafely and K.CanClaimTargetBoxesSafely() then
        pcall(K.CheckAndClaimTargetBoxes, false)
    end
    K.state.lastError = ""
    K.fish.casting = false
    K.fish.inGame = false
    K.fish.activeToken = nil
    K.fish.currentSpot = nil
    K.fish.consecutiveMisses = 0
    K.fish.lastCastAt = 0
    K.fish.lastCatchAt = 0
    K.state.phase = "PREP"
    K.state.autoEat = true
    K.state.fastRecovery = true
    K.state.impoundSynced = false
    K.state.enabled = true
    K.ScanAllPlayers()
    K.RefreshCoords()
    K.Notify("DuckX Kaitun", "เริ่มระบบ Auto Farm แล้ว", false, "farm_start", 3)
    return true
end

function K.StopFarm(reason)
    K.ReleaseAllBackgroundInputs()
    K.state.enabled = false
    K.state.autoEat = false
    K.state.fastRecovery = false
    K.state.isGliding = false
    K.state.travelInfo = ""
    if (K.fish.casting or K.fish.inGame) and RPSet2Request then
        pcall(function() RPSet2Request:InvokeServer("fishStop") end)
    end
    if K.garden and K.garden.job and K.garden.job.token and GardenRequest then
        pcall(function()
            K.garden.seq = (K.garden.seq or 0) + 1
            GardenRequest:FireServer(K.garden.seq, "cancel", K.garden.job.token)
            K.garden.job = nil
        end)
    end
    pcall(function() LocalPlayer:SetAttribute("SaimaiGardenInput", false) end)
    K.fish.casting = false
    K.fish.inGame = false
    K.fish.activeToken = nil
    K.state.phase = "IDLE"
    K.ReleasePhysical("FarmLoop")
    if reason ~= "cleanup" then
        K.Notify("DuckX Kaitun", "หยุด Auto Farm (" .. tostring(reason or "manual") .. ")", false, "farm_stop", 3)
    end
end

-- Cash listener outside AutoFarm so player still gets dressed when Cash >= DressPrice
addConn(LocalPlayer:GetAttributeChangedSignal("Cash"):Connect(function()
    if not K.running or K.panicTriggered or K.IsAutoAvatarRunning() or K.state.enabled then return end
    local price = (DressingConfig and tonumber(DressingConfig.DressPrice)) or 1000
    if (tonumber(LocalPlayer:GetAttribute("Cash")) or 0) >= price then
        task.spawn(function() pcall(K.RunAutoAvatar, false, false) end)
    end
end))

-- Main Farm Loop + 120s Anti-Stall Watchdog
task.spawn(function()
    local lastWatchPhase = ""
    local phaseSince = os.clock()
    K.state.lastProgressAt = os.clock()

    while K.running and not K.panicTriggered do
        if K.state.enabled then
            if K.AcquirePhysical("FarmLoop", 50, 2) then
                -- Claim any target starter boxes received mid-farm at safe loop boundaries
                if K.HasPendingTargetBoxes and K.HasPendingTargetBoxes() and K.CanClaimTargetBoxesSafely and K.CanClaimTargetBoxesSafely() then
                    pcall(K.CheckAndClaimTargetBoxes, true)
                end

                -- Check if character needs dressing before fishing
                if DressingConfig and K.IsUndressed() and K.IsAlive() then
                    local price = tonumber(DressingConfig.DressPrice) or 1000
                    if K.GetTotalMoney(false) >= price then
                        pcall(K.RunAutoAvatar, false, true)
                    end
                end

                local ok, err = xpcall(K.FishingTick, function(e)
                    return tostring(e) .. " | " .. tostring(debug.traceback("", 2)):gsub("\n", " ; ")
                end)
                K.ReleasePhysical("FarmLoop")

                if not ok then
                    K.state.lastError = tostring(err)
                    K.state.travelInfo = ""
                    K.state.phase = "ERROR"
                    K.fish.casting = false
                    K.fish.inGame = false
                    K.fish.activeToken = nil
                    K.ReleaseAllBackgroundInputs()
                    task.wait(0.6)
                else
                    if K.state.phase ~= lastWatchPhase or K.fish.inGame or (os.clock() - K.fish.lastCatchAt) < 25 then
                        lastWatchPhase = K.state.phase
                        phaseSince = os.clock()
                        K.state.lastProgressAt = os.clock()
                    elseif (os.clock() - phaseSince) > 120 and (os.clock() - (K.state.lastProgressAt or 0)) > 120 then
                        K.fish.casting = false
                        K.fish.inGame = false
                        K.fish.activeToken = nil
                        K.state.isEating = false
                        K.state.isGliding = false
                        K.state.lastError = "รีเซ็ตระบบอัตโนมัติ (Watchdog 120s)"
                        K.ReleaseAllBackgroundInputs()
                        phaseSince = os.clock()
                        K.state.lastProgressAt = os.clock()
                    end
                    RunService.Heartbeat:Wait()
                end
            else
                task.wait(0.15)
            end
        else
            lastWatchPhase = ""
            phaseSince = os.clock()
            task.wait(0.25)
        end
    end
end)

-- Startup Sequence (NewAcc Boxes & Settings -> BlackScreen -> Avatar/Rewards/Transfer -> AutoFarm)
task.spawn(function()
    if getCfg().AutoFarm == false then return end

    -- 0) Wait for town UI hydration, open pending starter boxes, apply F5 Settings, release BlackScreen, start Unlock Mouse
    local okSetup = pcall(K.RunInitialNewAccSetup)
    if (not okSetup) and K.SetBlackScreenPaused then
        K.SetBlackScreenPaused("init_new_acc", false)
    end
    if not K.running or K.panicTriggered then return end

    -- 1) Dress first if possible
    pcall(K.RunAutoAvatar, false, false)

    -- 2) Claim Daily & Online rewards, claim any boxes unlocked by rewards, then re-check Avatar
    if K.running and not K.panicTriggered then
        pcall(K.TryRewardsOnce)
        if K.running and not K.panicTriggered and K.HasPendingTargetBoxes and K.HasPendingTargetBoxes() and K.CanClaimTargetBoxesSafely and K.CanClaimTargetBoxesSafely() then
            pcall(K.CheckAndClaimTargetBoxes, false)
        end
        if K.running and not K.panicTriggered then
            pcall(K.RunAutoAvatar, false, false)
        end
    end

    -- 3) Check Auto Transfer
    if K.running and not K.panicTriggered then
        pcall(K.TryTransferOnce)
    end

    -- 4) Auto-start Auto Farm immediately after Startup Sequence
    if K.running and not K.panicTriggered and getCfg().AutoFarm ~= false then
        K.StartFarm()
    end
end)

local function CleanupAll()
    K.running = false
    if K.Restore3dRendering then pcall(K.Restore3dRendering) end
    pcall(function() RunService:UnbindFromRenderStep("DuckX_WalkAnim") end)
    K.StopFarm("cleanup")
    for _, conn in ipairs(K.connections) do
        pcall(function() conn:Disconnect() end)
    end
    K.connections = {}
    pcall(function() gardenPulse:Destroy() end)
end

_duckEnv._DuckX_KaitunCleanup = CleanupAll
_duckEnv.DuckX_Kaitun = {
    Start = K.StartFarm,
    Stop = function() K.StopFarm("api") end,
    Cleanup = CleanupAll,
    SafeTP = K.SafeTP,
    WalkAndSprintTo = K.WalkAndSprintTo,
    OpenNearestVending = K.OpenNearestVending,
    VendingBuyCart = K.VendingBuyCart,
    CloseVendingUI = K.CloseVendingUI,
    RefreshCoords = K.RefreshCoords,
    RunAutoAvatar = function(force) return K.RunAutoAvatar(force, false) end,
    TryRewards = K.TryRewardsOnce,
    TryTransfer = K.TryTransferOnce,
    TryDepositToSaimaiTrunk = K.TryDepositToSaimaiTrunk,
    DriveAndSellAllTrunksAndBag = K.DriveAndSellAllTrunksAndBag,
    SyncImpoundToGarage = K.SyncImpoundToGarage,
    SolveFishCheckRows = K.SolveFishCheckRows,
    UnstickFromUnderVehicle = K.UnstickFromUnderVehicle,
    CloseSaimaiTrunkGui = K.CloseSaimaiTrunkGui,
    BuyFuelCanAtNearestStation = K.BuyFuelCanAtNearestStation,
    FindVehicleAboveOrBlocking = K.FindVehicleAboveOrBlocking,
    CheckAndClaimTargetBoxes = function() return K.CheckAndClaimTargetBoxes(false) end,
    SetBlackScreenPaused = K.SetBlackScreenPaused,
    GetNewAccStatus = K.GetNewAccStatus,
    GetStatus = function()
        local total, cash, bank = K.GetTotalMoney(false)
        return {
            running = K.running,
            panicTriggered = K.panicTriggered,
            enabled = K.state.enabled,
            phase = K.state.phase,
            travelInfo = K.state.travelInfo,
            lastError = K.state.lastError,
            cycles = K.state.cycles,
            lastGain = K.state.lastGain,
            totalProfit = K.state.totalProfit,
            cash = cash,
            bank = bank,
            totalMoney = total,
            physicalOwner = Mutex.physOwner,
            cfg = getCfg(),
            newAcc = K.GetNewAccStatus and K.GetNewAccStatus() or nil,
        }
    end,
}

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
if type(_duckEnv._SaimaiHubCleanup) == "function" then
    pcall(_duckEnv._SaimaiHubCleanup)
end
if type(_duckEnv._SaimaiFarmOreCleanup) == "function" then
    pcall(_duckEnv._SaimaiFarmOreCleanup)
end

-- ============================================================================
-- 1. Configuration & Constants
-- ============================================================================
local CONFIG_DEFAULTS = {
    room_type = { "Roleplay" },
    room_number = 122,
    Auto_Transfer = true,
    Transfer_At = 25000,
    Transfer_Keep = 6000,
    Auto_Reward = true,
    Auto_Carrot = true,
    Fpscap = 60,
    Notifications = true,
}

if type(_duckEnv.DuckX_CONFIG) ~= "table" then
    _duckEnv.DuckX_CONFIG = {}
end
for k, v in pairs(CONFIG_DEFAULTS) do
    if _duckEnv.DuckX_CONFIG[k] == nil then
        _duckEnv.DuckX_CONFIG[k] = v
    end
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local StarterGui = game:GetService("StarterGui")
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
    },
    fish = {
        casting = false,
        inGame = false,
        activeToken = nil,
        consecutiveMisses = 0,
        lastCatchAt = 0,
        lastCastAt = 0,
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
    local c = _duckEnv.DuckX_CONFIG or _G.DuckX_CONFIG
    return type(c) == "table" and c or CONFIG_DEFAULTS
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
    local deadline = os.clock() + (tonumber(timeoutSec) or 6)
    while not done and K.running and not K.panicTriggered and os.clock() < deadline do
        task.wait(0.025)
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
        local fpsCap = tonumber(cfg.Fpscap or cfg.FPSCap or cfg.fpscap)
        if fpsCap == nil then
            fpsCap = 60
        end
        if type(setfpscap) == "function" then
            pcall(setfpscap, fpsCap)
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

        pcall(function()
            Lighting.GlobalShadows = false
            Lighting.FogStart = 9e9
            Lighting.FogEnd = 9e9
            Lighting.EnvironmentDiffuseScale = 0
            Lighting.EnvironmentSpecularScale = 0
            pcall(function() Lighting.ShadowSoftness = 0 end)
        end)
        if type(sethiddenproperty) == "function" then
            local okTech = pcall(sethiddenproperty, Lighting, "Technology", Enum.Technology.Compatibility)
            if not okTech then
                pcall(sethiddenproperty, Lighting, "Technology", Enum.Technology.Voxel)
            end
        end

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
        if terrain then
            pcall(function()
                terrain.Decoration = false
                terrain.WaterWaveSize = 0
                terrain.WaterWaveSpeed = 0
                terrain.WaterReflectance = 0
                terrain.WaterTransparency = 0
            end)
            if type(sethiddenproperty) == "function" then
                pcall(sethiddenproperty, terrain, "Decoration", false)
            end
        end

        local optimized = setmetatable({}, { __mode = "k" })
        local function optimizeVisualInstance(inst)
            if not inst or not inst.Parent or optimized[inst] then return end
            optimized[inst] = true
            if inst:IsA("BasePart") then
                inst.CastShadow = false
                inst.Material = Enum.Material.SmoothPlastic
                inst.Reflectance = 0
                if inst:IsA("MeshPart") then
                    inst.TextureID = ""
                    pcall(function() inst.RenderFidelity = Enum.RenderFidelity.Performance end)
                end
            elseif inst:IsA("SurfaceAppearance") or inst:IsA("MaterialVariant") then
                pcall(function() inst:Destroy() end)
            elseif inst:IsA("SpecialMesh") then
                inst.TextureId = ""
            elseif inst:IsA("Decal") or inst:IsA("Texture") then
                inst.Transparency = 1
            elseif inst:IsA("ParticleEmitter") then
                inst.Enabled = false
                inst.Rate = 0
            elseif inst:IsA("Trail") or inst:IsA("Beam") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") then
                inst.Enabled = false
            elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
                inst.Enabled = false
                pcall(function() inst.Shadows = false end)
            elseif inst:IsA("Highlight") then
                pcall(function() inst.Enabled = false end)
            end
        end

        task.spawn(function()
            local all = Workspace:GetDescendants()
            local t0 = os.clock()
            for i = 1, #all do
                if not K.running then return end
                optimizeVisualInstance(all[i])
                if (i % 200) == 0 or (os.clock() - t0) >= 0.0025 then
                    task.wait()
                    t0 = os.clock()
                end
            end
        end)

        local pendingQueue = {}
        local queueHead = 1
        local drainConn = nil
        local function drainQueue()
            local count = 0
            local n = #pendingQueue
            local t0 = os.clock()
            while queueHead <= n and count < 60 do
                if not K.running then break end
                local obj = pendingQueue[queueHead]
                pendingQueue[queueHead] = nil
                queueHead = queueHead + 1
                optimizeVisualInstance(obj)
                count = count + 1
                if (count % 15) == 0 and (os.clock() - t0) >= 0.0018 then
                    break
                end
            end
            if queueHead > n then
                pendingQueue = {}
                queueHead = 1
                if drainConn then
                    drainConn:Disconnect()
                    drainConn = nil
                end
            end
        end

        addConn(Workspace.DescendantAdded:Connect(function(inst)
            if not K.running then return end
            table.insert(pendingQueue, inst)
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
                pendingQueue = {}
            end,
        })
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

        local lastKey = ""
        local lastPhase = ""
        local pulseTween = nil

        task.spawn(function()
            while K.running and gui.Parent do
                local phase = tostring(K.state.phase or "IDLE")
                local meta = PHASE_META[phase] or PHASE_META.IDLE
                local kickerText = "DUCKX • " .. meta.kicker
                local hunger = math.floor(tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100)
                local cycles = tonumber(K.state.cycles) or 0
                local profit = tonumber(K.state.totalProfit) or 0
                local metaText = string.format("รอบ %d • หิว %d%% • +$%d", cycles, hunger, profit)

                local detailText = tostring(K.state.travelInfo or "")
                if detailText == "" then
                    if phase == "FISHING" then
                        if K.fish.inGame then
                            detailText = "กำลังตกปลาอัตโนมัติ (กำลังเล่นมินิเกมดึงปลา)"
                        elseif K.fish.casting then
                            detailText = "กำลังเหวี่ยงเบ็ด / รอปลากินเหยื่อ"
                        else
                            detailText = meta.desc
                        end
                    elseif phase == "ERROR" and tostring(K.state.lastError or "") ~= "" then
                        detailText = "เกิดข้อผิดพลาด: " .. tostring(K.state.lastError)
                    else
                        detailText = meta.desc
                    end
                end

                local key = phase .. "|" .. metaText .. "|" .. detailText
                if key ~= lastKey then
                    lastKey = key
                    kickerLbl.Text = kickerText
                    metaLbl.Text = metaText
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
                end
                task.wait(0.20)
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
        for _, c in ipairs(K.connections) do
            pcall(function() c:Disconnect() end)
        end
        K.connections = {}
    end
    return
end

K.StartStatusHUD()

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

local RemoteGate = { lastAt = {} }
function RemoteGate.waitCooldown(key, minGap)
    local gap = tonumber(minGap) or 0.25
    local prev = RemoteGate.lastAt[key] or 0
    local rem = (prev + gap) - os.clock()
    if rem > 0 then
        task.wait(rem)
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

function K.GetLimit(id)
    if RPItems and RPItems.CarryLimits and RPItems.CarryLimits[id] then
        return tonumber(RPItems.CarryLimits[id]) or 50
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
        cachedBank = nil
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
            local ok, res = safeInvoke(BankRequest, 5, "init")
            if ok and type(res) == "table" and res.ready == true and type(res.bank) == "number" then
                cachedBank = math.floor(res.bank)
                cachedBankAt = os.clock()
                return cachedBank, true, res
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

function K.RetryUntil(opts)
    local interval = tonumber(opts.interval) or 0.6
    local reqEnabled = (opts.requireEnabled ~= false)
    local reqAlive = (opts.requireAlive ~= false)
    local maxAttempts = tonumber(opts.maxAttempts)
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
        local verified, reason = opts.verify(ok, res)
        if verified then
            K.state.lastError = ""
            K.state.lastProgressAt = os.clock()
            return true, res
        end
        if reason == "fatal" then
            return false, res
        end
        if maxAttempts and attempt >= maxAttempts then
            return false, reason or res or "max_attempts"
        end
        K.state.lastError = tostring(reason or ((opts.name or "action") .. " retry #" .. tostring(attempt)))
        if not sleepCancelable(interval, reqEnabled) then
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
            local hopPos = findSafeGroundPos(ch, goalPos)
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
                local stepConn = nil
                local ok, err = pcall(function()
                    local streamDeadline = os.clock() + 0.80
                    local gHit = raycastGround(ch, goalPos)
                    while not gHit and os.clock() < streamDeadline do
                        ch:PivotTo(CFrame.new(goalPos + Vector3.new(0, 3, 0)))
                        K.ZeroVelocity(ch, hrp)
                        RunService.Heartbeat:Wait()
                        gHit = raycastGround(ch, goalPos)
                    end

                    disableWoodBoxesIfNeeded()
                    local tpPos = findSafeGroundPos(ch, goalPos)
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

                    local holdEnd = os.clock() + (opts.holdSeconds or 1.90)
                    while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < holdEnd do
                        if opts.requireEnabled and not K.state.enabled then break end
                        if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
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
                    K.FastRecoveryApply()

                    local verifyEnd = os.clock() + 0.18
                    while K.running and not K.panicTriggered and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < verifyEnd do
                        if opts.requireEnabled and not K.state.enabled then break end
                        RunService.Heartbeat:Wait()
                    end
                end)

                if stepConn then pcall(function() stepConn:Disconnect() end) end
                if savedCollide then setCharNoclip(ch, false, savedCollide) end
                K.ZeroVelocity(ch, hrp)
                resetFallTracker(hrp)
                K.FastRecoveryApply()

                if ok and ch.Parent and hrp.Parent and hum.Health > 0 then
                    local groundRefY = findSafeGroundPos(ch, goalPos).Y
                    local postDistXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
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
        local threshold = math.floor(tonumber(cfg.Transfer_At) or 25000)
        local minKeep = math.max(0, math.floor(tonumber(cfg.Transfer_Keep) or 6000))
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

        -- Never transfer while AutoAvatar or ATM withdrawal is actively holding funds
        if K.IsAutoAvatarRunning() or Mutex.physOwner == "AutoAvatar" or Mutex.physOwner == "Vending" then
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
            local keepInBank = tCfg.minKeep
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

        local vendPos, vendDist, vendPP, vendPPPos = findNearestVendingStand(hrp.Position)
        if not vendPos then return false, "no_vending_machine" end

        local curDistToPP = vendPPPos and (hrp.Position - vendPPPos).Magnitude or vendDist
        if curDistToPP > 5.8 or vendDist > 4.5 then
            local okTP, errTP = K.SafeTP(vendPos, { requireEnabled = true, arriveRadius = 3.5 })
            if not okTP then return false, tostring(errTP) end
        end

        local exactPos, exactDist, exactPP, exactPPPos = vendPos, vendDist, vendPP, vendPPPos
        local waitStream = os.clock() + 2.5
        while os.clock() < waitStream do
            hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                exactPos, exactDist, exactPP, exactPPPos = findNearestVendingStand(hrp.Position)
                if exactPP then break end
            end
            task.wait(0.15)
        end

        hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local distToPP = (hrp and exactPPPos) and (hrp.Position - exactPPPos).Magnitude or exactDist
        if exactPos and (distToPP > 6.2 or exactDist > 5.0) then
            local okTP2, errTP2 = K.SafeTP(exactPos, { requireEnabled = true, arriveRadius = 3.5 })
            if not okTP2 then return false, tostring(errTP2) end
            hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp then _, _, exactPP = findNearestVendingStand(hrp.Position) end
        end
        vendPP = exactPP or vendPP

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
            RemoteGate.waitCooldown("vendingReq", 0.55)
            local okSt, vSt = safeInvoke(VendingReq, 6, "state")
            RemoteGate.lastAt["vendingReq"] = os.clock()
            if okSt and type(vSt) == "table" then
                if type(vSt.cash) == "number" then cash = vSt.cash end
                if type(vSt.bank) == "number" then bank = vSt.bank end
                if type(vSt.receipt) == "string" then receipt = vSt.receipt end
            end
        end
        if not receipt or receipt == "" then
            return false, "vending_receipt_failed"
        end

        local req = tonumber(minCost) or 1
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
        for buyTry = 1, 3 do
            RemoteGate.waitCooldown("vendingReq", 0.72)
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
            if msg:find("เร็วเกินไป", 1, true) and buyTry < 3 then
                task.wait(0.95)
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

    function K.ReleaseAllBackgroundInputs()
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

    function K.WalkAndSprintTo(targetPos, arriveRadius, opts)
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
            groundParams.FilterDescendantsInstances = ex
        end
        refreshLosFilter()

        local waypoints = {}
        local segIdx = 1
        local hasValidPath = false
        local function isUnderOverhead(pos)
            local upHit = Workspace:Raycast(pos + Vector3.new(0, 2.0, 0), Vector3.new(0, 18.0, 0), obsParams)
            return upHit ~= nil
        end

        local function snapToDryOffset(pos)
            local cands = { pos }
            for _, off in ipairs({
                Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0),
                Vector3.new(0, 0, 3), Vector3.new(0, 0, -3),
            }) do
                local h = Workspace:Raycast(pos + off + Vector3.new(0, 4, 0), Vector3.new(0, -10, 0), groundParams)
                if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.55 and math.abs((h.Position.Y + 3) - pos.Y) <= 5.0 then
                    table.insert(cands, h.Position + Vector3.new(0, 3, 0))
                end
            end
            return cands
        end

        local function isSegmentSafeAndClear(pA, pB)
            local diffXZ = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local distXZ = diffXZ.Magnitude
            if distXZ < 0.5 then return true end
            if distXZ > 75 or math.abs(pB.Y - pA.Y) > 3.5 then return false end

            local dir = diffXZ.Unit
            local waistHit = Workspace:Spherecast(Vector3.new(pA.X, pA.Y + 2.8, pA.Z), 1.15, dir * distXZ, obsParams)
            if waistHit and waistHit.Normal.Y < 0.55 then return false end
            local shinHit = Workspace:Spherecast(Vector3.new(pA.X, pA.Y + 1.1, pA.Z), 0.75, dir * distXZ, obsParams)
            if shinHit and shinHit.Normal.Y < 0.55 then return false end

            local steps = math.max(2, math.ceil(distXZ / 4.0))
            for s = 1, steps do
                local alpha = s / steps
                local sample = pA:Lerp(pB, alpha)
                local gHit = Workspace:Raycast(sample + Vector3.new(0, 4.5, 0), Vector3.new(0, -12.0, 0), groundParams)
                if not gHit or gHit.Material == Enum.Material.Water or gHit.Normal.Y < 0.55 then
                    return false
                end
                if math.abs(gHit.Position.Y - sample.Y) > 3.2 then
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
                local maxLook = math.min(#rawList, i + 14)
                for j = maxLook, i + 2, -1 do
                    if isSegmentSafeAndClear(rawList[i].Position, rawList[j].Position) then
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
            for i = 2, #list do
                local a, b = list[i - 1].Position, list[i].Position
                totalLen = totalLen + (b - a).Magnitude
                local dy = math.abs(b.Y - a.Y)
                if dy > 3.5 then penalty = penalty + 10 end
                local g = Workspace:Raycast(b + Vector3.new(0, 3.0, 0), Vector3.new(0, -9.0, 0), groundParams)
                if not g or g.Material == Enum.Material.Water or g.Normal.Y < 0.55 then
                    penalty = penalty + 30
                end
                if math.abs(b.Y - targetPos.Y) > 4.5 and isUnderOverhead(b) then
                    penalty = penalty + 35
                end
            end
            local lastPt = list[#list] and list[#list].Position
            if lastPt then
                if math.abs(lastPt.Y - targetPos.Y) > 4.5 then
                    penalty = penalty + 1200
                end
                local endXZ = Vector2.new(lastPt.X - targetPos.X, lastPt.Z - targetPos.Z).Magnitude
                if endXZ > 6.5 then
                    penalty = penalty + 400
                end
            end
            return totalLen + penalty
        end

        local function findBridgeEscapePath(startPos, goalPos, optsList)
            local radii = { 14, 24, 38, 55, 75, 95 }
            local subOpts = optsList[2] or optsList[1]
            local bestCombined, bestLen = nil, math.huge
            local tried = 0
            for _, r in ipairs(radii) do
                if bestCombined and r > bestLen + 15 then break end
                for a = 0, 15 do
                    local th = (a / 16) * math.pi * 2
                    local probe = Vector3.new(startPos.X + math.cos(th) * r, startPos.Y + 12, startPos.Z + math.sin(th) * r)
                    local h = Workspace:Raycast(probe, Vector3.new(0, -32, 0), groundParams)
                    if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.65 then
                        local candPos = h.Position + Vector3.new(0, 3.0, 0)
                        if not isUnderOverhead(candPos) and math.abs(candPos.Y - startPos.Y) <= 6.5 then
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
                                        if len < 220 then return bestCombined end
                                    end
                                end
                            end
                            if tried >= 18 and bestCombined then return bestCombined end
                        end
                    end
                end
            end
            return bestCombined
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
            }
            local inWaterNow = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
            if inWaterNow then
                table.insert(optsList, {
                    AgentRadius = 1.8,
                    AgentHeight = 5.0,
                    AgentCanJump = false,
                    AgentCanClimb = false,
                    WaypointSpacing = 4,
                    Costs = { Water = 50 },
                })
            end
            local startCands = inWaterNow and { hrp.Position } or snapToDryOffset(hrp.Position)
            local goalCands = snapToDryOffset(targetPos)
            local bestOverall, bestOverallScore = nil, math.huge
            for _, opts in ipairs(optsList) do
                local bestRaw, bestScore = nil, math.huge
                local foundCount = 0
                for si = 1, math.min(#startCands, 2) do
                    for gi = 1, math.min(#goalCands, 2) do
                        local path = PathfindingService:CreatePath(opts)
                        local ok = pcall(function() path:ComputeAsync(startCands[si], goalCands[gi]) end)
                        if ok and path.Status == Enum.PathStatus.Success then
                            local list = path:GetWaypoints()
                            if #list >= 2 then
                                local sc = scorePath(list)
                                if sc < bestScore then
                                    bestScore = sc
                                    bestRaw = list
                                end
                                foundCount = foundCount + 1
                                if foundCount >= 2 and sc < 800 then break end
                            end
                        end
                    end
                    if foundCount >= 2 and bestScore < 800 then break end
                end
                if bestRaw and bestScore < bestOverallScore then
                    bestOverall = bestRaw
                    bestOverallScore = bestScore
                end
                if bestRaw and bestScore < 800 then
                    waypoints = smoothWaypoints(bestRaw)
                    segIdx = 1
                    hasValidPath = true
                    return true
                end
            end
            if not inWaterNow and (isUnderOverhead(hrp.Position) or math.abs(hrp.Position.Y - targetPos.Y) > 4.5 or bestOverallScore >= 800) then
                local escPath = findBridgeEscapePath(hrp.Position, targetPos, optsList)
                if escPath and #escPath >= 2 then
                    waypoints = smoothWaypoints(escPath)
                    segIdx = 1
                    hasValidPath = true
                    return true
                end
            end
            if bestOverall and bestOverallScore < 1000 then
                waypoints = smoothWaypoints(bestOverall)
                segIdx = 1
                hasValidPath = true
                return true
            end
            waypoints = {
                { Position = hrp.Position, Action = Enum.PathWaypointAction.Walk },
                { Position = targetPos, Action = Enum.PathWaypointAction.Walk },
            }
            segIdx = 1
            hasValidPath = false
            return false
        end

        local function rotateXZ(v, deg)
            local rad = math.rad(deg)
            local c, s = math.cos(rad), math.sin(rad)
            return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
        end

        local allowShore = (type(opts) == "table" and opts.allowShore == true)
        local function isGroundSafeForStep(curPos, dir, probeDist)
            local curHit = Workspace:Raycast(curPos + Vector3.new(0, 2.5, 0), Vector3.new(0, -14.0, 0), groundParams)
            local curOnWater = (not curHit) or (curHit.Material == Enum.Material.Water)
            local nearShoreGoal = allowShore and (Vector2.new(curPos.X - targetPos.X, curPos.Z - targetPos.Z).Magnitude <= 14.0)
            if not curOnWater then
                for _, stepDist in ipairs({ 2.4, math.min(probeDist, 4.6) }) do
                    local gHit = Workspace:Raycast(curPos + dir * stepDist + Vector3.new(0, 2.5, 0), Vector3.new(0, -22.0, 0), groundParams)
                    if not gHit or gHit.Position.Y < (curPos.Y - 18.0) then
                        return false
                    end
                    if (not nearShoreGoal) and gHit.Material == Enum.Material.Water then
                        return false
                    end
                end
            end
            return true
        end

        local function isHeadingClear(curPos, dir, probeDist, checkDrop)
            local waistHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.35, curPos.Z), 0.95, dir * probeDist, obsParams)
            if waistHit and waistHit.Normal.Y < 0.45 then
                return false
            end
            local lowHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y - 0.85, curPos.Z), 0.60, dir * math.min(probeDist, 4.2), obsParams)
            if lowHit and lowHit.Normal.Y < 0.45 then
                return false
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
            local probeDist = math.clamp(distToStep - 0.4, 2.0, 5.5)
            local checkDrop = (not trustPathGround) and (distToStep > 3.5)
            local waistHit = Workspace:Spherecast(Vector3.new(curPos.X, curPos.Y + 0.35, curPos.Z), 0.95, desiredDir * probeDist, obsParams)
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

            local orderedAngles = {}
            for _, a in ipairs({ 28, 52, 78, 105, 130 }) do table.insert(orderedAngles, a * prefSign) end
            for _, a in ipairs({ 28, 52, 78, 105, 130 }) do table.insert(orderedAngles, -a * prefSign) end
            for _, candProbe in ipairs({ math.min(probeDist, 5.0), 3.2 }) do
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

        computeWaypoints()
        local arrived = false
        local activeMoveDir = Vector3.zero
        local smoothDir = Vector3.zero
        local lastStepClock = os.clock()
        local bindName = "DuckX_WalkAnim"
        pcall(function() RunService:UnbindFromRenderStep(bindName) end)

        -- Drive movement on BOTH RenderStepped (animation sync when focused) & Heartbeat (background/minimized)
        local function driveMoveStep()
            if not arrived and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum and hum.Parent and activeMoveDir.Magnitude > 0.05 then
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
            if snapClose and ang > 40 then
                smoothDir = targetDir
                return smoothDir
            end
            local rate = (ang > 25) and 32.0 or 20.0
            local alpha = 1 - math.exp(-rate * math.clamp(dt, 0.005, 0.1))
            local blended = smoothDir:Lerp(targetDir, alpha)
            if blended.Magnitude > 0.01 then
                smoothDir = blended.Unit
            else
                smoothDir = targetDir
            end
            return smoothDir
        end

        local function getPurePursuitTarget(curPos, totalDist)
            if #waypoints < 2 then return targetPos end
            local p2 = Vector2.new(curPos.X, curPos.Z)
            while segIdx < #waypoints - 1 do
                local nextPt = waypoints[segIdx + 1].Position
                local next2 = Vector2.new(nextPt.X, nextPt.Z)
                local prevPt = waypoints[segIdx].Position
                local segVec = next2 - Vector2.new(prevPt.X, prevPt.Z)
                local pastEnd = (segVec.Magnitude > 0.2) and (segVec.Unit:Dot(p2 - next2) >= 0.3)
                if ((next2 - p2).Magnitude <= 2.5 or pastEnd) and math.abs((curPos.Y - 2.5) - nextPt.Y) <= 5.0 then
                    segIdx = segIdx + 1
                else
                    break
                end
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

            -- Walk straight down the current segment; cut corners lightly (~2.5 studs) only right before turning
            if remOnSeg > 2.6 and abLen > 0.1 then
                local straightPt = proj2 + ab.Unit * math.min(remOnSeg, 8.0)
                return Vector3.new(straightPt.X, b.Y, straightPt.Y)
            elseif segIdx + 1 < #waypoints then
                local cornerCut = 2.5
                local left = math.max(0.5, cornerCut - remOnSeg)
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
                        local score = dShore + dGoal * 0.15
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
            for a = 0, 11 do
                local th = (a / 12) * math.pi * 2
                local dir = Vector3.new(math.cos(th), 0, math.sin(th))
                if isHeadingClear(curPos, dir, 5.5, true) then
                    local probePos = curPos + dir * 10
                    local gHit = Workspace:Raycast(probePos + Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), groundParams)
                    if gHit and gHit.Material ~= Enum.Material.Water and gHit.Normal.Y >= 0.55 then
                        local sc = isUnderOverhead(gHit.Position) and 0 or 50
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

        local recomputeAt = 0
        local function stepWalkTo()
            local nowClock = os.clock()
            local dt = nowClock - lastStepClock
            lastStepClock = nowClock
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hrp and hrp.Parent and hum and hum.Parent) then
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
                smoothDir = Vector3.zero
                computeWaypoints()
            end

            if os.clock() < escapeUntil and escapeDir then
                activeMoveDir = blendMoveDir(escapeDir, dt, true)
                return
            end

            local lastWp = waypoints[#waypoints] and waypoints[#waypoints].Position or targetPos
            local distToLastWp = Vector2.new(lastWp.X - curPos.X, lastWp.Z - curPos.Z).Magnitude
            local sameLayerGoal = math.abs((curPos.Y - 2.5) - targetPos.Y) <= 4.5
            local pursuitPt = (sameLayerGoal and ((segIdx >= #waypoints - 1 and distToLastWp <= 4.0) or (totalDist <= 5.5 and isSegmentSafeAndClear(curPos - Vector3.new(0, 2.5, 0), targetPos))))
                and targetPos
                or getPurePursuitTarget(curPos, totalDist)

            local lookDiff = Vector3.new(pursuitPt.X - curPos.X, 0, pursuitPt.Z - curPos.Z)
            local snapClose = (totalDist <= 6.5)
            if lookDiff.Magnitude > 0.05 then
                local desiredDir = lookDiff.Unit
                local mv = desiredDir
                if not hasValidPath and (isUnderOverhead(curPos) or (not sameLayerGoal and totalDist < 20)) then
                    local esc = findOpenEscapeDir(curPos)
                    if esc then
                        mv = esc
                        if (nowClock - recomputeAt) > 0.90 then
                            recomputeAt = nowClock
                            refreshLosFilter()
                            computeWaypoints()
                        end
                        activeMoveDir = blendMoveDir(mv, dt, true)
                        return
                    end
                end
                local checkDist = math.min(lookDiff.Magnitude, 3.6)
                if not isHeadingClear(curPos, desiredDir, checkDist, not hasValidPath) then
                    mv = computeSteeredDir(curPos, desiredDir, math.min(lookDiff.Magnitude, totalDist), hasValidPath)
                    if (nowClock - recomputeAt) > 0.60 then
                        recomputeAt = nowClock
                        refreshLosFilter()
                        computeWaypoints()
                    end
                end
                activeMoveDir = blendMoveDir(mv, dt, snapClose)
            else
                activeMoveDir = blendMoveDir(totalDiff.Unit, dt, snapClose)
            end
        end

        local focusConn = UserInputService.WindowFocusReleased:Connect(function()
            task.defer(function()
                if K.state.enabled and K.running and not K.panicTriggered and not arrived and shifting then
                    setSprint(true, true)
                end
            end)
        end)

        setSprint(true, true)
        local deadline = os.clock() + 30
        local lastPos = hrp.Position
        local stuckSince = nil
        local stuckCount = 0
        local lastSteerFlipAt = 0

        while not arrived and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and os.clock() < deadline do
            local distXZ = (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude
            K.state.travelInfo = string.format("เดิน+วิ่งไปยังจุดหมาย (%.0f studs)", distXZ)
            if distXZ <= radius and math.abs(hrp.Position.Y - targetPos.Y) <= 4.5 then
                arrived = true
                break
            end
            if not hasValidPath and (os.clock() - recomputeAt) > 1.2 then
                recomputeAt = os.clock()
                refreshLosFilter()
                computeWaypoints()
            end
            stepWalkTo()
            if arrived then break end
            setSprint(true)

            if (hrp.Position - lastPos).Magnitude < 0.35 then
                if not stuckSince then
                    stuckSince = os.clock()
                elseif (os.clock() - stuckSince) > 0.65 then
                    stuckCount = stuckCount + 1
                    if (os.clock() - lastSteerFlipAt) > 1.4 then
                        steerSign = (steerSign ~= 0) and -steerSign or 1
                        lastSteerFlipAt = os.clock()
                    end
                    lastSteerAt = 0
                    smoothDir = Vector3.zero
                    if stuckCount >= 2 then
                        local esc = findOpenEscapeDir(hrp.Position)
                        if esc then
                            escapeDir = esc
                            escapeUntil = os.clock() + 0.65
                        end
                    end
                    if (os.clock() - recomputeAt) > 0.8 then
                        recomputeAt = os.clock()
                        refreshLosFilter()
                        computeWaypoints()
                    end
                    stuckSince = os.clock()
                end
            else
                stuckSince = nil
                stuckCount = 0
                lastPos = hrp.Position
            end
            RunService.Heartbeat:Wait()
        end

        pcall(function() RunService:UnbindFromRenderStep(bindName) end)
        pcall(function() hbMoveConn:Disconnect() end)
        pcall(function() focusConn:Disconnect() end)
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
    local SAFEZONE_IMPOUND_POS = Vector3.new(6509.1, 635.6, -277.5)
    local FISH_STORE_POS = Vector3.new(7122.25, 635.90, -150.45)
    local KNOWN_FUEL_POS = {
        Vector3.new(5116.0, 635.5, -2496.5),
        Vector3.new(5143.0, 635.5, -387.0),
    }

    local cachedFuelStations, cachedFuelStationsAt = nil, 0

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

    local function findNearestFuelStationPos(refPos)
        local candidates = cachedFuelStations
        if not candidates or (os.clock() - cachedFuelStationsAt) >= 15 then
            candidates = {}
            local oilFolder = Workspace:FindFirstChild("OilSations")
            if oilFolder then
                for _, d in ipairs(oilFolder:GetDescendants()) do
                    if d:IsA("BasePart") then table.insert(candidates, d.Position) end
                end
            end
            for _, name in ipairs({ "SAI_Fuel", "SAI_Fuel • Saimai Central", "SAI_Fuel_FHK" }) do
                local f = Workspace:FindFirstChild(name)
                if f then
                    for _, sub in ipairs(f:GetChildren()) do
                        if sub:IsA("PVInstance") then
                            local p = sub:GetPivot().Position
                            if p.Magnitude > 10 then table.insert(candidates, p) end
                        end
                    end
                end
            end
            if #candidates > 0 then
                cachedFuelStations = candidates
                cachedFuelStationsAt = os.clock()
            else
                candidates = KNOWN_FUEL_POS
            end
        end
        local best, bestDist = candidates[1], math.huge
        for _, pos in ipairs(candidates) do
            local d = (pos - refPos).Magnitude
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

    local function openSpawnerMenu(spawnerModel, guiName)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return nil end
        local existing = pg:FindFirstChild(guiName)
        if existing and existing:FindFirstChild("Scrolling", true) then return existing end
        local pp = spawnerModel:FindFirstChildWhichIsA("ProximityPrompt", true)
        if not pp then return nil end
        local pos = (pp.Parent and pp.Parent:IsA("BasePart")) and (pp.Parent.Position + Vector3.new(0, 3, 0))
            or (spawnerModel:GetPivot().Position + Vector3.new(0, 3, 0))
        local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        if not hrp or (hrp.Position - pos).Magnitude > 8 then
            if not moveNearTarget(pos, 5.5, { requireEnabled = true, arriveRadius = 6 }) or not K.state.enabled then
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
        pcall(function() VehicleGarageAction:FireServer("spawn_selected", entry.spawnId, nil, session) end)
        task.wait(0.25)
        closeGarageMenu(gui)

        local deadline = os.clock() + 5.5
        local vehName = LocalPlayer.Name .. "sVehicle"
        local readyVeh = nil
        while os.clock() < deadline and K.state.enabled and K.running and not K.panicTriggered do
            local veh = Workspace:FindFirstChild(vehName)
            if veh and (veh ~= oldVeh or not K.IsVehicleInWater(veh)) then
                if veh:FindFirstChild("Scripts") and veh:FindFirstChildWhichIsA("VehicleSeat", true) then
                    readyVeh = veh
                    break
                end
            end
            task.wait(0.1)
        end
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
            task.wait(0.08)
        end
        return readyVeh
    end

    local function ensureSpawnerNear(sourceType)
        local isImp = (sourceType == "impound")
        local prefix = isImp and "Impound" or "Spawner"
        local guiName = isImp and "Vehicle Impound" or "Vehicle Spawner"
        local fallbackPos = isImp and SAFEZONE_IMPOUND_POS or SAFEZONE_GARAGE_POS
        local sp = findNearestSpawnerByPrefix(prefix, SAFEZONE_HUB_POS, 250)
        if sp then return sp, guiName, sourceType end

        if not moveNearTarget(fallbackPos + Vector3.new(0, 3, 0), 7.5, { requireEnabled = true, arriveRadius = 8 }) or not K.state.enabled then
            return nil, guiName, sourceType
        end
        local deadline = os.clock() + 3.0
        while os.clock() < deadline and K.state.enabled and K.running do
            sp = findNearestSpawnerByPrefix(prefix, SAFEZONE_HUB_POS, 250)
            if sp then return sp, guiName, sourceType end
            task.wait(0.15)
        end
        return findNearestSpawnerByPrefix(prefix, SAFEZONE_HUB_POS, 250), guiName, sourceType
    end

    function K.FindAndSpawnFastestVehicle(forceRespawn)
        local spawnedVeh = nil
        K.RetryUntil({
            name = "SpawnVehicle",
            interval = 0.8,
            maxAttempts = 8,
            action = function()
                local vehName = LocalPlayer.Name .. "sVehicle"
                local existing = Workspace:FindFirstChild(vehName)
                if existing and not forceRespawn and not K.IsVehicleInWater(existing) then
                    spawnedVeh = existing
                    return true, existing
                end
                local oldSunkenVeh = (existing and (forceRespawn or K.IsVehicleInWater(existing))) and existing or nil
                if oldSunkenVeh then
                    local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if hum and hum.SeatPart then K.CleanExitAndResetControls(oldSunkenVeh, hum) end
                end

                if oldSunkenVeh and Workspace:FindFirstChild(vehName) == oldSunkenVeh then
                    local storeNear = findNearestSpawnerByPrefix("Store", SAFEZONE_HUB_POS, 250)
                    if storeNear and VehicleGarageAction then
                        pcall(function() VehicleGarageAction:FireServer("store", storeNear) end)
                        local despawnWait = os.clock() + 0.8
                        while os.clock() < despawnWait and Workspace:FindFirstChild(vehName) == oldSunkenVeh do
                            task.wait(0.05)
                        end
                    end
                end

                local readOk, sawAnyCar, sawInteractable = false, false, false

                local function trySpawnFromSource(sourceType)
                    if not (K.state.enabled and K.running and not K.panicTriggered) then
                        return nil, "disabled"
                    end
                    local sp, gName, src = ensureSpawnerNear(sourceType)
                    if not sp then return nil, "no_spawner" end
                    local gui = openSpawnerMenu(sp, gName)
                    if not gui then return nil, "no_gui" end
                    readOk = true
                    local entries = readSpawnerEntries(gui, sp, gName, src)
                    if #entries > 0 then sawAnyCar = true end
                    table.sort(entries, function(a, b) return (a.speed or 0) > (b.speed or 0) end)

                    for _, entry in ipairs(entries) do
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
                            -- Re-open only if another usable car exists in the same source
                            gui = openSpawnerMenu(sp, gName)
                            if not gui then break end
                        end
                    end
                    if gui and gui.Parent then closeGarageMenu(gui) end
                    return nil, "none"
                end

                -- 1) Check Garage first; spawn immediately from the open UI if any usable car is found
                local vehG, stG = trySpawnFromSource("garage")
                if vehG then
                    spawnedVeh = vehG
                    return true, vehG
                elseif stG == "disabled" then
                    return false, "disabled"
                end

                -- 2) Only go to Impound after confirming Garage has no usable car
                local vehI, stI = trySpawnFromSource("impound")
                if vehI then
                    spawnedVeh = vehI
                    return true, vehI
                elseif stI == "disabled" then
                    return false, "disabled"
                end

                if readOk and not sawAnyCar then return false, "no_owned_cars" end
                if readOk and not sawInteractable then return false, "no_interactable_cars" end
                return false, "spawn_retry"
            end,
            verify = function(ok, res)
                if ok and typeof(res) == "Instance" and res.Parent then return true end
                if res == "no_owned_cars" then return false, "fatal" end
                return false, tostring(res)
            end,
        })
        return spawnedVeh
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
        return K.RetryUntil({
            name = "BuyRepairKit",
            interval = 0.6,
            maxAttempts = 6,
            action = function()
                if K.CountItem("CarRepairKit") > 0 then return true, "owned" end
                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(1200)
                if not okOpen then
                    K.CloseVendingUI()
                    return false, "open_failed:" .. tostring(accountOrErr)
                end
                if (tonumber(balance) or 0) < 1200 then
                    K.CloseVendingUI()
                    return false, "insufficient_cash"
                end
                local okBuy, resBuy = K.VendingBuyCart({ { id = "CarRepairKit", qty = 1 } }, accountOrErr, receipt)
                K.CloseVendingUI()
                task.wait(0.15)
                if (okBuy and type(resBuy) == "table" and resBuy.ok == true) or K.CountItem("CarRepairKit") > 0 then
                    return true, "bought"
                end
                return false, tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "buy_failed")
            end,
            verify = function(ok, res)
                if ok or K.CountItem("CarRepairKit") > 0 then return true end
                if res == "insufficient_cash" then return false, "fatal" end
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
                local dist = (d.Position - refPos).Magnitude
                if dist < bestDist then bestDist = dist; bestPart = d end
            end
        end
        return bestPart
    end

    local function buyFuelCanAtNearestStation(refPos, targetCount)
        local wantCount = math.max(1, tonumber(targetCount) or 1)
        if K.CountItem("CarFuelCan") >= wantCount then return true end
        if not (SaimaiFuelCanBuy and SaimaiFuelCanBuy:IsA("RemoteFunction")) then
            K.state.lastError = "ไม่พบ SaimaiFuelCanBuy"
            return false
        end

        local fuelPos = findNearestFuelStationPos(refPos)
        K.state.travelInfo = "กำลังวาปไปซื้อถังน้ำมันที่ปั๊ม..."
        if not K.SafeTP(fuelPos + Vector3.new(0, 3, 0), { requireEnabled = true, arriveRadius = 8 }) or not K.state.enabled then
            return false
        end

        local bayPart = findNearestOilStationPart(fuelPos)
        local streamDeadline = os.clock() + 2.5
        while not bayPart and os.clock() < streamDeadline and K.state.enabled and K.running do
            task.wait(0.15)
            bayPart = findNearestOilStationPart(fuelPos)
        end
        if bayPart then
            moveNearTarget(bayPart.Position + Vector3.new(0, 2, 0), 3.0, { requireEnabled = true, arriveRadius = 4 })
            task.wait(0.15)
        end

        local maxLimit = K.GetLimit("CarFuelCan") or 5
        wantCount = math.min(wantCount, maxLimit)
        local boughtAny = false
        K.RetryUntil({
            name = "BuyFuelCan",
            interval = 0.5,
            maxAttempts = wantCount + 6,
            action = function()
                if K.CountItem("CarFuelCan") >= wantCount then return true, "done" end
                local okCall, res = safeInvoke(SaimaiFuelCanBuy, 6, "buy")
                task.wait(0.22)
                if okCall and type(res) == "table" and res.ok == true then
                    boughtAny = true
                    return K.CountItem("CarFuelCan") >= wantCount, "bought"
                end
                local msg = (type(res) == "table" and tostring(res.msg or "")) or tostring(res or "")
                if msg:find("ช่องเติมน้ำมัน", 1, true) then
                    bayPart = findNearestOilStationPart(LocalPlayer.Character and LocalPlayer.Character:GetPivot().Position or fuelPos)
                    if bayPart then
                        moveNearTarget(bayPart.Position + Vector3.new(0, 2, 0), 2.5, { requireEnabled = true, arriveRadius = 3 })
                        task.wait(0.15)
                    end
                    return false, msg
                elseif msg:find("เงิน", 1, true) or msg:find("เต็ม", 1, true) then
                    return false, "fatal_fuel:" .. msg
                end
                return false, msg ~= "" and msg or "buy_fuel_retry"
            end,
            verify = function(ok, res)
                if K.CountItem("CarFuelCan") >= wantCount or ok then return true end
                if type(res) == "string" and res:sub(1, 11) == "fatal_fuel:" then return false, "fatal" end
                return false, tostring(res)
            end,
        })
        return boughtAny or K.CountItem("CarFuelCan") > 0
    end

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

        local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
        local carPos = seat and seat.Position or veh:GetPivot().Position
        if (hrp.Position - carPos).Magnitude > 12 then
            if not K.SafeTP(carPos + Vector3.new(4, 2, 0), { requireEnabled = true, arriveRadius = 6 }) or not K.state.enabled then
                return false
            end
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
        task.wait(0.3)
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
                if not buyCarRepairKitIfMissing() then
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

        local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
                buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, neededCans)
                if not (veh and veh.Parent) then return false end
            end
            local tries = 0
            while getVehicleFuelPct(veh, fuelPct) < 80 and tries < 4 and K.state.enabled and K.running do
                if not (veh and veh.Parent) then return false end
                tries = tries + 1
                K.state.travelInfo = string.format("น้ำมันต่ำ (%d%%) กำลังเติม...", getVehicleFuelPct(veh, fuelPct))
                if K.CountItem("CarFuelCan") < 1 then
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

        local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
                    if not buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, 1) then break end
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
        local scr = (veh and veh:FindFirstChild("Scripts"))
            or (hum and hum.SeatPart and hum.SeatPart.Parent and hum.SeatPart.Parent:FindFirstChild("Scripts"))
        local lvsMod = scr and scr:FindFirstChild("LocalVehicleSeating")
        if hum and hum.SeatPart ~= nil then
            if lvsMod then
                pcall(function() require(lvsMod).ExitSeat() end)
                local tExit = os.clock() + 0.35
                while os.clock() < tExit and hum.SeatPart ~= nil do task.wait(0.04) end
            end
            if hum.SeatPart ~= nil then
                local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
                if carEv and carEv:IsA("BindableEvent") then
                    pcall(function() carEv:Fire("Car_Exit", true) end)
                end
                hum.Jump = true
                pcall(function() hum:ChangeState(Enum.HumanoidStateType.Jumping) end)
                local tJump = os.clock() + 0.25
                while os.clock() < tJump and hum.SeatPart ~= nil do task.wait(0.04) end
            end
            if hum.SeatPart ~= nil then
                hum.Sit = false
                local tSit = os.clock() + 0.2
                while os.clock() < tSit and hum.SeatPart ~= nil do task.wait(0.04) end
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
        local waitCleanup = os.clock() + 0.55
        while os.clock() < waitCleanup and hasClientControls() do
            task.wait(0.05)
        end
        if pg and hum and hum.SeatPart == nil then
            for _, gui in ipairs(pg:GetChildren()) do
                if gui:IsA("ScreenGui") and string.sub(gui.Name, -15) == "_ClientControls" then
                    pcall(function() gui:Destroy() end)
                end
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

        local scriptsDeadline = os.clock() + 3.0
        while os.clock() < scriptsDeadline and veh and veh.Parent and not veh:FindFirstChild("Scripts") and K.state.enabled and K.running do
            task.wait(0.08)
        end
        if not (veh and veh.Parent and veh:FindFirstChild("Scripts")) then return nil end

        local ragWait = os.clock() + 1.5
        while os.clock() < ragWait and ch and ch.Parent and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
            task.wait(0.05)
        end

        if hum.SeatPart == seat then
            local settleWait = os.clock() + 1.2
            while os.clock() < settleWait and hum.SeatPart == seat and not (isTrulySeated(hum) and isVehicleControlsHealthy(veh, seat)) and K.state.enabled and K.running do
                task.wait(0.08)
            end
            if not (isTrulySeated(hum) and isVehicleControlsHealthy(veh, seat)) then
                K.CleanExitAndResetControls(veh, hum)
            end
        end

        if not (isTrulySeated(hum) and isVehicleControlsHealthy(veh, seat)) then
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
                if hum.SeatPart ~= nil then K.CleanExitAndResetControls(veh, hum) end

                local ragClear = os.clock() + 1.2
                while os.clock() < ragClear and ch and ch.Parent and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
                    task.wait(0.05)
                end

                local promptPos = getDoorPromptPos()
                local distDoor = (hrp.Position - promptPos).Magnitude
                local maxPromptDist = math.min((pp and pp.MaxActivationDistance) or 8, 6.2)
                if distDoor > 55 then
                    K.SafeTP(promptPos + Vector3.new(0, 2.0, 0), { requireEnabled = true, arriveRadius = 15 })
                    ch = LocalPlayer.Character
                    hum = ch and ch:FindFirstChildOfClass("Humanoid")
                    hrp = ch and ch:FindFirstChild("HumanoidRootPart")
                    if not (ch and hum and hrp) then return nil end
                    local ragAfterTP = os.clock() + 1.2
                    while os.clock() < ragAfterTP and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
                        task.wait(0.05)
                    end
                    promptPos = getDoorPromptPos()
                    distDoor = (hrp.Position - promptPos).Magnitude
                end

                if distDoor > maxPromptDist then
                    K.WalkAndSprintTo(promptPos, math.max(3.0, maxPromptDist - 1.5))
                    ch = LocalPlayer.Character
                    hum = ch and ch:FindFirstChildOfClass("Humanoid")
                    hrp = ch and ch:FindFirstChild("HumanoidRootPart")
                    if not (ch and hum and hrp) then return nil end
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

                local deadline = os.clock() + 3.0
                while os.clock() < deadline and not isTrulySeated(hum) and K.state.enabled and K.running do task.wait(0.08) end
                if isTrulySeated(hum) then
                    local ctrlDeadline = os.clock() + 3.5
                    while os.clock() < ctrlDeadline and not isVehicleControlsHealthy(veh, seat) and isTrulySeated(hum) and K.state.enabled and K.running do
                        task.wait(0.08)
                    end
                    if isVehicleControlsHealthy(veh, seat) then break end
                    K.CleanExitAndResetControls(veh, hum)
                    task.wait(0.45)
                end
                task.wait(0.2)
            end
        end

        if not (isTrulySeated(hum) and isVehicleControlsHealthy(veh, seat)) then return nil end

        -- Lock vehicle immediately without blocking startup, and let driveVehicleWithGpsTo handle EngineStarting in parallel with GPS
        if veh:GetAttribute("Lock") ~= true then
            task.spawn(function()
                local vlock = ReplicatedStorage:FindFirstChild("Vehicle_LockV2")
                local rem = vlock and vlock:FindFirstChild("RemoteEvent")
                if rem then
                    for _ = 1, 3 do
                        if not (veh and veh.Parent) or veh:GetAttribute("Lock") == true then break end
                        pcall(function() rem:FireServer(LocalPlayer.Name) end)
                        task.wait(0.18)
                    end
                end
            end)
        end
        return seat
    end

    local function driveVehicleWithGpsTo(veh, seat, targetPos, stopRadius, storeModel)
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
            local shouldResync = (nowResync - lastKeyResyncAt) >= 0.25
            if shouldResync then
                lastKeyResyncAt = nowResync
            end
            for k, v in pairs(desired) do
                -- Re-sync active keys periodically in case MobileControls releases touches or HyperDriver connects late.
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
        local function refreshRoadFilter()
            local ex = {}
            if veh and veh.Parent then table.insert(ex, veh) end
            if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
            roadRayParams.FilterDescendantsInstances = ex
            groundRayParams.FilterDescendantsInstances = ex
        end
        refreshRoadFilter()

        local function isWallHit(hit)
            if not hit then return false end
            -- Ignore drivable flat roads, bridges, and moderate uphill slopes/terrain
            if hit.Normal and hit.Normal.Y > 0.60 then return false end
            return true
        end

        local function isCorridorClear(pA, pB, halfWidth)
            local flat = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local dist = flat.Magnitude
            if dist < 2 then return true end
            local dir = flat / dist
            local right = Vector3.new(-dir.Z, 0, dir.X)
            local hw = halfWidth or 4.0
            local originBase = pA + Vector3.new(0, 2.0, 0)
            for _, lat in ipairs({ -hw, 0, hw }) do
                local hit = Workspace:Raycast(originBase + right * lat, dir * dist, roadRayParams)
                if isWallHit(hit) then return false end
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

        local routePoints, wpIdx, lastRouteAt, lastGpsVer = {}, 1, 0, -1
        local function applyGpsPathWithBridges(fromPos, goalPos, gpsPath)
            local pts = {}
            local startIdx, bestD = 1, math.huge
            for idx = 1, #gpsPath do
                local d = (Vector2.new(gpsPath[idx].X - fromPos.X, gpsPath[idx].Z - fromPos.Z)).Magnitude
                if d < bestD then bestD = d; startIdx = idx end
            end
            if bestD > 95 then return nil end
            local entryIdx = math.min(#gpsPath, startIdx + 1)
            for probeIdx = math.min(#gpsPath, startIdx + 4), startIdx, -1 do
                if (Vector2.new(gpsPath[probeIdx].X - fromPos.X, gpsPath[probeIdx].Z - fromPos.Z)).Magnitude <= 55
                    and isCorridorClear(fromPos, gpsPath[probeIdx], 3.8) then
                    entryIdx = probeIdx
                    break
                end
            end
            if not isCorridorClear(fromPos, gpsPath[entryIdx], 3.6) then
                local entryBridge = computePathfindingPts(fromPos, gpsPath[entryIdx])
                if entryBridge then
                    for _, p in ipairs(entryBridge) do table.insert(pts, p) end
                end
            end
            for idx = entryIdx, #gpsPath do table.insert(pts, gpsPath[idx]) end
            if #pts > 0 and not isCorridorClear(pts[#pts], goalPos, 3.6) then
                local tailBridge = computePathfindingPts(pts[#pts], goalPos)
                if tailBridge then
                    for _, p in ipairs(tailBridge) do table.insert(pts, p) end
                end
            end
            return (#pts > 0) and pts or nil
        end

        local function buildRealtimeRoute(fromPos, goalPos, forcePathfind)
            lastRouteAt = os.clock()
            local pts = {}
            if not forcePathfind and GpsRoute and type(GpsRoute.path3) == "function" then
                local _, prevVer = pcall(GpsRoute.path3)
                local prevVerNum = (type(prevVer) == "number") and prevVer or -1
                pcall(function()
                    LocalPlayer:SetAttribute("SaimaiWaypointX", goalPos.X)
                    LocalPlayer:SetAttribute("SaimaiWaypointZ", goalPos.Z)
                end)
                local waitEnd = os.clock() + 0.45
                local gpsPath, gpsVer = nil, prevVerNum
                repeat
                    local okP, p3, curVer = pcall(GpsRoute.path3)
                    if okP and type(p3) == "table" and #p3 >= 2 then
                        local lastPt = p3[#p3]
                        if (Vector2.new(lastPt.X - goalPos.X, lastPt.Z - goalPos.Z)).Magnitude <= 280 and (curVer ~= prevVerNum or os.clock() >= waitEnd - 0.12) then
                            gpsPath = p3
                            gpsVer = tonumber(curVer) or prevVerNum
                            break
                        end
                    end
                    task.wait(0.02)
                until os.clock() >= waitEnd

                if gpsPath then
                    local bridged = applyGpsPathWithBridges(fromPos, goalPos, gpsPath)
                    if bridged then
                        pts = bridged
                        lastGpsVer = gpsVer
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
        local stuckSince, stuckCount, lastPulseAt, lastStoreTryAt, lastHazardAt = nil, 0, 0, 0, 0
        local hazardSteer, hazardSlow, minDistSeen, fellInWater, estBrakeDecel, prevHorizSpeed = 0, false, math.huge, false, 85, 0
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
        local engWait = os.clock() + 1.2
        while os.clock() < engWait and veh and veh.Parent and veh:GetAttribute("EngineStarting") == true and K.state.enabled and K.running do
            task.wait(0.03)
        end
        if not (carMobileAction and carMobileAction:IsA("BindableEvent")) then
            carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
        end

        local function measureCorridor(originPos, dirUnit, rUnit, maxDist, halfWidth)
            local hw = halfWidth or 4.2
            local eyeBase = originPos + Vector3.new(0, 1.8, 0)
            local minD, leftD, rightD = maxDist, maxDist, maxDist
            for _, lat in ipairs({ -hw, -hw * 0.5, 0, hw * 0.5, hw }) do
                local h = Workspace:Raycast(eyeBase + rUnit * lat, dirUnit * maxDist, roadRayParams)
                if isWallHit(h) then
                    if h.Distance < minD then minD = h.Distance end
                    if lat < 0 and h.Distance < leftD then leftD = h.Distance end
                    if lat > 0 and h.Distance < rightD then rightD = h.Distance end
                end
            end
            return minD, leftD, rightD
        end

        local function executeCalculatedReverseTurn(goalRefPos)
            if not (seat and seat.Parent and hum and hum.SeatPart == seat) then return end
            local f0 = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            local r0 = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
            if f0.Magnitude < 0.05 or r0.Magnitude < 0.05 then return end
            f0 = f0.Unit; r0 = r0.Unit

            local eye0 = seat.Position + Vector3.new(0, 1.8, 0)
            local function rayClear(dirV, maxD)
                local h = Workspace:Raycast(eye0, dirV * maxD, roadRayParams)
                return isWallHit(h) and h.Distance or maxD
            end
            local frontMin = measureCorridor(seat.Position, f0, r0, 16, 4.1)
            local rearMin = measureCorridor(seat.Position, -f0, r0, 18, 4.1)
            if rearMin < 4.5 then return end

            local rearLeftDir = (-f0 * math.cos(-0.42) + r0 * math.sin(-0.42)).Unit
            local rearRightDir = (-f0 * math.cos(0.42) + r0 * math.sin(0.42)).Unit
            local rearLeftClr = rayClear(rearLeftDir, 15)
            local rearRightClr = rayClear(rearRightDir, 15)

            local toGoalNow = Vector3.new(goalRefPos.X - seat.Position.X, 0, goalRefPos.Z - seat.Position.Z)
            local wantNoseRight = (toGoalNow.Magnitude > 0.5) and (toGoalNow.Unit:Dot(r0) >= 0) or (hazardSteer >= 0)
            if frontMin < 9 then
                local fwdLeftClr = rayClear((f0 * math.cos(-0.55) + r0 * math.sin(-0.55)).Unit, 18)
                local fwdRightClr = rayClear((f0 * math.cos(0.55) + r0 * math.sin(0.55)).Unit, 18)
                if math.abs(fwdRightClr - fwdLeftClr) > 2.5 then
                    wantNoseRight = fwdRightClr > fwdLeftClr
                end
            end

            -- Reversing with A (left) swings the front nose right (rear swings left); D swings nose left (rear swings right)
            local revSteerLeft = wantNoseRight
            if revSteerLeft and rearLeftClr < 5.0 and rearRightClr > 6.5 then
                revSteerLeft = false
            elseif (not revSteerLeft) and rearRightClr < 5.0 and rearLeftClr > 6.5 then
                revSteerLeft = true
            end

            local startPos = seat.Position
            local revDeadline = os.clock() + 1.35
            while os.clock() < revDeadline and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum.SeatPart == seat do
                local cf = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                local cr = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                if cf.Magnitude > 0.05 and cr.Magnitude > 0.05 then
                    cf = cf.Unit; cr = cr.Unit
                    local curRear = measureCorridor(seat.Position, -cf, cr, 8, 4.0)
                    if curRear < 4.3 or (seat.Position - startPos).Magnitude >= 14.0 then break end
                    local curFront = measureCorridor(seat.Position, cf, cr, 14, 4.0)
                    local aligned = (toGoalNow.Magnitude < 0.5) or (cf:Dot(toGoalNow.Unit) > 0.45)
                    if curFront >= 12.5 and aligned and (seat.Position - startPos).Magnitude >= 3.5 then
                        break
                    end
                end
                setDriveKeys(false, true, revSteerLeft, not revSteerLeft)
                RunService.Heartbeat:Wait()
            end
            setDriveKeys(false, false, false, false)
            seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
            seat.AssemblyAngularVelocity = Vector3.zero
        end

        -- Pre-launch check: if spawned facing a wall/curb, perform 1 calculated reverse-turn before driving
        do
            local fInit = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            local rInit = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
            if fInit.Magnitude > 0.05 and rInit.Magnitude > 0.05 then
                local fClr = measureCorridor(seat.Position, fInit.Unit, rInit.Unit, 11, 4.1)
                if fClr < 9.5 then
                    executeCalculatedReverseTurn(routePoints[1] or targetPos)
                    refreshRoadFilter()
                    buildRealtimeRoute(seat.Position, targetPos, false)
                end
            end
        end

        local unhealthySince, driverLost, vehBroken, vehNoFuel = nil, false, false, false
        local storedInstant = false
        while K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()
            and hum and hum.SeatPart == seat and Workspace:FindFirstChild(vehName) and os.clock() < deadline do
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
            if not (storeModel and storeModel.Parent) then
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
            K.state.travelInfo = string.format("กำลังขับรถไปจุดเก็บรถ (%.0f studs)", distXZ)

            -- Anti-fall-through-map guard: if ground below car is not streamed in yet, freeze & load chunk
            if distXZ > stopRadius then
                local groundBelow = Workspace:Raycast(pos + Vector3.new(0, 4, 0), Vector3.new(0, -34, 0), groundRayParams)
                if not groundBelow then
                    setDriveKeys(false, false, false, false)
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
                seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
                seat.AssemblyAngularVelocity = Vector3.zero
                break
            end

            -- Precision stopping curve: compute exact stopping distance and bleed speed down to 0 at the parking point
            local safeDecel = math.min(estBrakeDecel * 0.85, 68)
            local effectiveV = math.max(0, vTowards)
            local brakeTriggerDist = (effectiveV * effectiveV) / (2 * safeDecel) + effectiveV * 0.12 + 4.5
            local inBrakeZone = (distXZ <= brakeTriggerDist) or (distXZ <= 24)

            if inBrakeZone and speed > 0.3 then
                local remainToPark = math.max(0, distXZ - math.max(1.5, stopRadius * 0.45))
                local minApproach = (distXZ <= 10) and 0 or 5
                local vTarget = math.clamp(math.sqrt(2 * safeDecel * remainToPark), minApproach, 150)
                if effectiveV > (vTarget + 1.5) then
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
                seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
                seat.AssemblyAngularVelocity = Vector3.zero
                minDistSeen = (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude
            end

            -- Zero-cost O(1) live sync with game's GpsRoute whenever it updates its road path
            if distXZ > 28 and GpsRoute and type(GpsRoute.path3) == "function" then
                local okP, p3, curVer = pcall(GpsRoute.path3)
                if okP and type(p3) == "table" and #p3 >= 2 and type(curVer) == "number" and curVer ~= lastGpsVer then
                    local lastPt = p3[#p3]
                    if (Vector2.new(lastPt.X - targetPos.X, lastPt.Z - targetPos.Z)).Magnitude <= 280 then
                        lastGpsVer = curVer
                        -- Fast update: find closest point on updated GpsRoute without calling PathfindingService
                        local bestI, bestD = 1, math.huge
                        for i = 1, #p3 do
                            local d = (Vector2.new(p3[i].X - pos.X, p3[i].Z - pos.Z)).Magnitude
                            if d < bestD then bestD = d; bestI = i end
                        end
                        if bestD <= 65 then
                            local updated = {}
                            for i = math.min(#p3, bestI + 1), #p3 do table.insert(updated, p3[i]) end
                            if (Vector2.new(updated[#updated].X - targetPos.X, updated[#updated].Z - targetPos.Z)).Magnitude > 3 then
                                table.insert(updated, targetPos)
                            else
                                updated[#updated] = targetPos
                            end
                            routePoints = updated
                            wpIdx = 1
                        end
                    end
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

                -- Advance lookahead along the polyline segments smoothly, tightening on sharp turns so curves are never cut
                local lookahead = math.clamp(speed * 0.22 + 7, 7, 26)
                if bestSeg < #routePoints - 1 then
                    local segA = Vector2.new(routePoints[bestSeg + 1].X - routePoints[bestSeg].X, routePoints[bestSeg + 1].Z - routePoints[bestSeg].Z)
                    local segB = Vector2.new(routePoints[bestSeg + 2].X - routePoints[bestSeg + 1].X, routePoints[bestSeg + 2].Z - routePoints[bestSeg + 1].Z)
                    if segA.Magnitude > 1 and segB.Magnitude > 1 and segA.Unit:Dot(segB.Unit) < 0.72 then
                        lookahead = math.min(lookahead, 13)
                    end
                end
                local remainL = lookahead
                local curPt = bestProjXZ
                local chosenSeg = bestSeg
                nextWp = routePoints[#routePoints]
                for sIdx = bestSeg, #routePoints - 1 do
                    local segEnd = Vector2.new(routePoints[sIdx + 1].X, routePoints[sIdx + 1].Z)
                    local segVec = segEnd - curPt
                    local segLen = segVec.Magnitude
                    if segLen >= remainL and segLen > 0.01 then
                        local targetXZ = curPt + (segVec / segLen) * remainL
                        nextWp = Vector3.new(targetXZ.X, routePoints[sIdx + 1].Y, targetXZ.Y)
                        chosenSeg = sIdx
                        break
                    end
                    remainL = remainL - segLen
                    curPt = segEnd
                    chosenSeg = sIdx + 1
                end

                if chosenSeg < #routePoints then
                    local wpA = routePoints[math.min(#routePoints, chosenSeg)]
                    local wpB = routePoints[math.min(#routePoints, chosenSeg + 1)]
                    local seg1 = Vector2.new(wpA.X - pos.X, wpA.Z - pos.Z)
                    local seg2 = Vector2.new(wpB.X - wpA.X, wpB.Z - wpA.Z)
                    if seg1.Magnitude > 1 and seg2.Magnitude > 1 then
                        local turnDot = seg1.Unit:Dot(seg2.Unit)
                        if (turnDot < 0.55 and speed > 42) or (turnDot < 0.80 and speed > 68) then
                            turnBrake = true
                        end
                    end
                end
            elseif distXZ > 24 and #routePoints == 1 then
                nextWp = routePoints[1]
            end

            -- Full-width 5-ray bumper radar + angled escape whiskers (active at all speeds & distances > 5)
            if distXZ > 5 and (nowClk - lastHazardAt) >= 0.05 then
                lastHazardAt = nowClk
                hazardSteer = 0
                hazardSlow = false
                local fwdXZ = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
                local rightXZ = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
                if fwdXZ.Magnitude > 0.05 and rightXZ.Magnitude > 0.05 then
                    local fUnit = fwdXZ.Unit
                    local rUnit = rightXZ.Unit
                    -- Continuously pre-stream map chunks ahead of the vehicle so roads load before arrival
                    if distXZ > 30 then
                        local aheadStreamDist = math.clamp(speed * 0.85 + 55, 65, 160)
                        requestStreamAt(pos + fUnit * aheadStreamDist, 2)
                    end
                    local probeLen = math.clamp(speed * 0.45 + 11, 11, 42)
                    local eyeBase = pos + Vector3.new(0, 1.8, 0)
                    local minFrontDist = probeLen + 1
                    local leftBlocked, rightBlocked = 0, 0

                    for _, lat in ipairs({ -4.1, -2.0, 0, 2.0, 4.1 }) do
                        local hit = Workspace:Raycast(eyeBase + rUnit * lat, fUnit * probeLen, roadRayParams)
                        if isWallHit(hit) and hit.Distance < minFrontDist then
                            minFrontDist = hit.Distance
                        end
                        if isWallHit(hit) then
                            if lat < 0 then leftBlocked = leftBlocked + 1
                            elseif lat > 0 then rightBlocked = rightBlocked + 1
                            else leftBlocked = leftBlocked + 1; rightBlocked = rightBlocked + 1 end
                        end
                    end

                    if minFrontDist < probeLen then
                        -- Cast angled escape fans left vs right to find cleanest steering lane
                        local function fanClearance(sign)
                            local best = 0
                            for _, deg in ipairs({ 18, 36, 54 }) do
                                local rad = math.rad(deg * sign)
                                local d = (fUnit * math.cos(rad) + rUnit * math.sin(rad)).Unit
                                local h = Workspace:Raycast(eyeBase, d * (probeLen + 6), roadRayParams)
                                local distClear = isWallHit(h) and h.Distance or (probeLen + 6)
                                if distClear > best then best = distClear end
                            end
                            return best
                        end
                        local clearL = fanClearance(-1)
                        local clearR = fanClearance(1)
                        if clearL > clearR + 1.5 then
                            hazardSteer = -1
                        elseif clearR > clearL + 1.5 then
                            hazardSteer = 1
                        else
                            hazardSteer = (leftBlocked <= rightBlocked) and -1 or 1
                        end
                        local reqStop = (speed * speed) / 130 + 5.0
                        if minFrontDist < reqStop then
                            hazardSlow = true
                            turnBrake = true
                        elseif minFrontDist < 12 and speed > 18 then
                            hazardSlow = true
                        elseif minFrontDist < 7 and speed > 6 then
                            turnBrake = true
                        end
                    elseif distXZ > 35 and speed > 8 then
                        local probeDist = math.clamp(speed * 0.42, 12, 30)
                        local aheadProbePos = pos + fUnit * probeDist
                        local gAhead = Workspace:Raycast(aheadProbePos + Vector3.new(0, 6, 0), Vector3.new(0, -24, 0), groundRayParams)
                        if not gAhead then
                            -- Road chunk ahead is not streamed in yet: request stream & slow down instead of steering off-road
                            requestStreamAt(aheadProbePos, 2)
                            if speed > 18 then
                                hazardSlow = true
                            end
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
                    if dotFwd < -0.25 and hazardSteer == 0 then
                        s = true
                        if dotRight > 0.08 then a = true elseif dotRight < -0.08 then d = true end
                    else
                        if inBrakeZone then
                            local safeD = math.min(estBrakeDecel * 0.85, 68)
                            local remainToPark = math.max(0, distXZ - math.max(1.5, stopRadius * 0.45))
                            local minApp = (distXZ <= 10) and 0 or 5
                            local vTarget = math.clamp(math.sqrt(2 * safeD * remainToPark), minApp, 150)
                            if effectiveV > (vTarget + 1.5) then s = true
                            elseif effectiveV < (vTarget - 2.0) and distXZ > stopRadius then w = true end
                        else
                            if (turnBrake and speed > 55) or (hazardSlow and speed > 28) then s = true
                            else w = not (turnBrake or hazardSlow or (math.abs(dotRight) > 0.72 and speed > 68)) end
                        end
                        if hazardSteer ~= 0 then
                            a = (hazardSteer < 0); d = (hazardSteer > 0)
                        elseif predictedRight > steerDz then d = true
                        elseif predictedRight < -steerDz then a = true end
                    end
                end
            end
            setDriveKeys(w, s, a, d)

            if speed < 6.0 and (w or s) and (nowClk - lastPulseAt) > 0.40 then
                lastPulseAt = nowClk
                if w then fireDriveAction("W", false); task.wait(0.02); fireDriveAction("W", true)
                elseif s then fireDriveAction("S", false); task.wait(0.02); fireDriveAction("S", true) end
            end

            -- Calculated 1-shot reverse-turn + obstacle-aware reroute (no blind reverse loops)
            if seat.AssemblyLinearVelocity.Magnitude < 2.2 then
                if not stuckSince then
                    stuckSince = nowClk
                elseif (nowClk - stuckSince) > 0.65 then
                    stuckCount = stuckCount + 1
                    executeCalculatedReverseTurn(nextWp)
                    if distXZ > 14 then
                        refreshRoadFilter()
                        buildRealtimeRoute(seat.Position, targetPos, true)
                    end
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

        if vehBroken then
            if hum and hum.SeatPart then K.CleanExitAndResetControls(veh, hum) end
            return false, "BROKEN"
        end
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
        local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
        local veh = Workspace:FindFirstChild(vehName)
        local forceRespawn = (K.fish.forceRespawnNext == true)
        K.fish.forceRespawnNext = false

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
            veh = K.FindAndSpawnFastestVehicle(forceRespawn)
        end
        if not veh then
            K.state.lastError = "ไม่พบรถที่พาวได้ (Garage/Impound)"
            task.wait(1.5)
            return false
        end

        if not K.EnsureVehicleReady(veh) then
            task.wait(1.2)
            return false
        end
        if not (K.state.enabled and K.running and not K.panicTriggered) then return false end

        K.state.phase = "DRIVE_TO_FISH"
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
        local storeModel = findNearestSpawnerByPrefix("Store", fzCenter, 300)
        local storePos = (storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position)) or FISH_STORE_POS

        -- Pre-set waypoint while entering so GpsRoute computes in parallel before the car starts moving
        pcall(function()
            LocalPlayer:SetAttribute("SaimaiWaypointX", storePos.X)
            LocalPlayer:SetAttribute("SaimaiWaypointZ", storePos.Z)
        end)

        local seat = K.EnterAndLockVehicle(veh)
        if not seat then
            K.state.lastError = "ขึ้นรถไม่สำเร็จ กำลังพาวรถใหม่..."
            K.fish.forceRespawnNext = true
            task.wait(0.8)
            return false
        end
        K.state.lastError = ""

        local carStored = false
        for driveAttempt = 1, 4 do
            if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
            local curVeh = Workspace:FindFirstChild(vehName)
            if not curVeh then carStored = true; break end
            if K.IsVehicleInWater(curVeh) then
                local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                task.wait(0.25)
                return false
            end
            local curHumNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
            local curSeat = (driveAttempt == 1 and curHumNow and curHumNow.SeatPart == seat) and seat or K.EnterAndLockVehicle(curVeh)
            if not curSeat then
                task.wait(0.5)
            else
                local okDrive, driveReason = driveVehicleWithGpsTo(curVeh, curSeat, storePos, 9.5, storeModel)
                if not (K.state.enabled and K.running) then return false end
                if not okDrive and (driveReason == "BROKEN" or driveReason == "NO_FUEL") then
                    local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                    if not K.EnsureVehicleReady(curVeh) then K.fish.forceRespawnNext = true; return false end
                elseif not okDrive and driveReason == "IN_WATER" then
                    local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                    if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                    task.wait(0.25)
                    return false
                end
                if (okDrive and driveReason == "STORED") or not Workspace:FindFirstChild(vehName) then
                    carStored = true
                    break
                end
                local nearStoreNow = curSeat and curSeat.Parent and ((Vector2.new(curSeat.Position.X - storePos.X, curSeat.Position.Z - storePos.Z)).Magnitude <= 65)
                if okDrive or nearStoreNow then
                    K.state.travelInfo = "กำลังเก็บรถเข้าการาจ..."
                    local okStore, storeReason = storeVehicleAtNearestStore(storeModel, curVeh, curSeat, storePos)
                    if okStore or not Workspace:FindFirstChild(vehName) then carStored = true; break end
                    if storeReason == "IN_WATER" then task.wait(0.4); return false end
                    if storeReason == "NO_FUEL" or storeReason == "BROKEN" then
                        local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                        if curHum and curHum.SeatPart then K.CleanExitAndResetControls(curVeh, curHum) end
                        if not K.EnsureVehicleReady(curVeh) then K.fish.forceRespawnNext = true; return false end
                    end
                end
                K.state.travelInfo = string.format("ขับ/เก็บรถลองใหม่ (%d/4)...", driveAttempt)
                task.wait(0.35)
            end
        end

        if not carStored and Workspace:FindFirstChild(vehName) then
            K.fish.forceRespawnNext = true
            return false
        end
        return true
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
        for _ = 1, 3 do
            RemoteGate.waitCooldown("farmSell", 0.38)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2)
            if ok and type(res) == "table" and (res.ok == true or type(res.quote) == "table") then break end
            if not (ok and type(res) == "table" and tostring(res.msg or ""):find("ช้าลง")) then break end
            task.wait(0.35)
        end
        for _ = 1, 3 do
            if not (ok and type(res) == "table" and type(res.quote) == "table" and type(res.quote.token) == "string") then
                break
            end
            local token = res.quote.token
            RemoteGate.waitCooldown("farmSell", 0.38)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2, token)
        end
        return ok, res
    end

    local function sellFish()
        if not hasAnyFish() then return true end
        if not K.WaitReady(10, false, true) then return false end

        -- Track Cash + Bank accurately because SaimaiFarmSell pays into Bank!
        local moneyBefore = K.GetTotalMoney(true)

        local okSell = K.RetryUntil({
            name = "SellFish",
            interval = 0.6,
            action = function()
                if not hasAnyFish() then return true, "empty" end
                K.RefreshCoords()
                local npcModel = Coords.sellerModel
                local npcPos = Coords.sellerPos
                local standPos = npcPos
                if npcModel and npcModel.Parent then
                    local okP, pv = pcall(function() return npcModel:GetPivot() end)
                    if okP and typeof(pv) == "CFrame" then standPos = pv.Position + pv.LookVector * 4 end
                end
                local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return false, "no_hrp" end

                if (hrp.Position - npcPos).Magnitude > 8.5 then
                    local okTP, errTP = K.SafeTP(standPos, { requireEnabled = true, lookAt = npcPos })
                    if not okTP then return false, errTP or "tp_seller_failed" end
                    K.RefreshCoords()
                    hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                    if not hrp or (hrp.Position - Coords.sellerPos).Magnitude > 10.5 then
                        return false, "seller_too_far"
                    end
                end

                RemoteGate.waitCooldown("farmSell", 0.45)
                local okOpen, resOpen = safeInvoke(FarmSellRemote, 6, "open")
                if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                    return false, "sell_open_failed"
                end

                farmSellWithConfirm("sellAll", "fish")
                local waitEnd = os.clock() + 0.45
                while os.clock() < waitEnd and hasAnyFish() do task.wait(0.05) end
                if hasAnyFish() then
                    for _, id in ipairs(FISH_IDS) do
                        if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then break end
                        if K.CountItem(id) > 0 then
                            farmSellWithConfirm("sell", id, "all")
                        end
                    end
                end
                if _duckEnv.DuckX_CONFIG.Auto_Carrot == true and K.CountItem("Carrot") > 0 then
                    farmSellWithConfirm("sell", "Carrot", "all")
                end
                return true, "sold"
            end,
            verify = function(ok, res)
                if not ok then return false, res end
                if not hasAnyFish() then return true end
                return false, "fish_remaining_after_sell"
            end,
        })

        if not okSell then return false end

        K.InvalidateBankCache()
        local moneyAfter = K.GetTotalMoney(true)
        local gain = math.max(0, moneyAfter - moneyBefore)
        K.state.lastGain = gain
        K.state.totalProfit = K.state.totalProfit + gain
        K.state.cycles = K.state.cycles + 1
        K.Notify("Sell Fish", string.format("ขายปลาสำเร็จ รอบที่ #%d (+$%s)", K.state.cycles, formatNumber(gain)))

        -- Immediate AutoTransfer attempt right after selling
        for _ = 1, 2 do
            local txOk, txErr = K.TryTransferOnce()
            if txOk or txErr == "disabled" or txErr == "stopped" or txErr == "below_threshold_or_keep"
                or txErr == "insufficient_keep" or txErr == "missing_or_invalid_bank" or txErr == "missing_transfer_name"
                or txErr == "username_mismatch" or txErr == "id_bank_mismatch" or txErr == "own_account"
                or txErr == "ไม่พบบัญชีนี้" or txErr == "นี่คือบัญชีของคุณเอง" then
                break
            end
            task.wait((txErr == "cooldown") and 3.2 or 0.8)
        end
        return true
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

    if GardenEvent then
        addConn(GardenEvent.OnClientEvent:Connect(function(ev, payload)
            if ev == "state" and type(payload) == "table" then
                K.garden.state = payload
                K.garden.lastStateAt = os.clock()
                if payload.help == true and _duckEnv.DuckX_CONFIG.Auto_Carrot == true then
                    task.defer(function() sendGarden("help", false) end)
                end
            elseif ev == "job" and type(payload) == "table" then
                K.garden.job = payload
            elseif ev == "stop" then
                if K.garden.job and (payload == nil or K.garden.job.token == payload) then
                    K.garden.job = nil
                end
            elseif ev == "message" then
                K.garden.lastMsg = tostring(payload or "")
            end
        end))
    end

    local function refreshGardenState(force)
        if not (GardenRequest and GardenRules) then return nil end
        if not force and K.garden.state and (os.clock() - K.garden.lastStateAt) < 12 then
            return K.garden.state
        end
        local prevAt = K.garden.lastStateAt
        sendGarden("state", nil)
        local deadline = os.clock() + 1.8
        while K.running and not K.panicTriggered and K.garden.lastStateAt == prevAt and os.clock() < deadline do
            task.wait(0.05)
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

        local bridgeAnchor = (K.fish.currentSpot and typeof(K.fish.currentSpot.stand) == "Vector3")
            and K.fish.currentSpot.stand
            or nil
        if not bridgeAnchor and type(K.PickBridgeSpot) == "function" then
            local sPos, wPos, cAnchor = K.PickBridgeSpot(originPos)
            if typeof(sPos) == "Vector3" then
                bridgeAnchor = sPos
                K.fish.currentSpot = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
            end
        end
        bridgeAnchor = bridgeAnchor or Vector3.new(7256.5, 636.7, -170.5)
        local maxCareDist = (GardenRules.careRadius or 50) - 8

        local function isValidGardenGround(candXZ, rayRefY)
            local hit = Workspace:Raycast(Vector3.new(candXZ.X, (rayRefY or bridgeAnchor.Y) + 28, candXZ.Z), Vector3.new(0, -70, 0), rayParams)
            if not (hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.85 and hit.Position.Y < 632.0) then
                return nil
            end
            local resolvedPos = GardenRules.resolve(hit.Position)
            if not resolvedPos then return nil end
            local overhead = Workspace:Raycast(resolvedPos + Vector3.new(0, 1.5, 0), Vector3.new(0, 18, 0), rayParams)
            if overhead then return nil end
            if (resolvedPos - bridgeAnchor).Magnitude > maxCareDist then return nil end
            return resolvedPos
        end

        local existingCenter, existingCnt = getCarrotClusterAnchor()
        local combinedReserved = {}
        if reserved then
            for _, rp in ipairs(reserved) do
                if typeof(rp) == "Vector3" then table.insert(combinedReserved, rp) end
            end
        end

        local searchAnchor = existingCenter
        if not searchAnchor then
            local bestAnchor, bestScore = nil, math.huge
            for _, r in ipairs({ 10, 14, 18, 22, 26, 30, 34, 38, 42 }) do
                if bestAnchor and r > bestScore + 8 then break end
                for a = 0, 23 do
                    local th = (a / 24) * math.pi * 2
                    local pXZ = Vector3.new(bridgeAnchor.X + math.cos(th) * r, bridgeAnchor.Y, bridgeAnchor.Z + math.sin(th) * r)
                    local rp = isValidGardenGround(pXZ, bridgeAnchor.Y)
                    if rp and not isSpotOverlappingAny(rp, combinedReserved) then
                        local freeNeighbors = 0
                        for na = 0, 5 do
                            local nth = (na / 6) * math.pi * 2
                            local nXZ = Vector3.new(rp.X + math.cos(nth) * 5.8, rp.Y, rp.Z + math.sin(nth) * 5.8)
                            if isValidGardenGround(nXZ, rp.Y) then freeNeighbors = freeNeighbors + 1 end
                        end
                        local dBridge = (rp - bridgeAnchor).Magnitude
                        local dSelf = (rp - originPos).Magnitude
                        local score = dBridge + dSelf * 0.25 - freeNeighbors * 1.8
                        if score < bestScore then
                            bestScore = score
                            bestAnchor = rp
                        end
                    end
                end
            end
            searchAnchor = bestAnchor or bridgeAnchor
        end

        -- Generate deterministic compact grid/cluster candidates around searchAnchor
        local gridOffsets = {}
        local step = 5.8
        for gx = -3, 3 do
            for gz = -3, 3 do
                local ox, oz = gx * step, gz * step
                table.insert(gridOffsets, { x = ox, z = oz, dist = math.sqrt(ox * ox + oz * oz) })
            end
        end
        table.sort(gridOffsets, function(a, b) return a.dist < b.dist end)

        local chosen = {}
        for _, off in ipairs(gridOffsets) do
            if #chosen >= count then break end
            local pXZ = Vector3.new(searchAnchor.X + off.x, searchAnchor.Y, searchAnchor.Z + off.z)
            local rp = isValidGardenGround(pXZ, searchAnchor.Y)
            if rp then
                local overlapChosen = isSpotOverlappingAny(rp, combinedReserved)
                if not overlapChosen then
                    for _, cp in ipairs(chosen) do
                        if GardenRules.overlap(rp, cp) then overlapChosen = true; break end
                    end
                end
                if not overlapChosen then
                    table.insert(chosen, rp)
                end
            end
        end

        if #chosen < count then
            for _, r in ipairs({ 4.5, 6.5, 9.0, 12.0, 16.0, 21.0, 27.0, 34.0 }) do
                if #chosen >= count then break end
                for a = 0, 23 do
                    if #chosen >= count then break end
                    local th = (a / 24) * math.pi * 2
                    local pXZ = Vector3.new(searchAnchor.X + math.cos(th) * r, searchAnchor.Y, searchAnchor.Z + math.sin(th) * r)
                    local rp = isValidGardenGround(pXZ, searchAnchor.Y)
                    if rp then
                        local overlapChosen = isSpotOverlappingAny(rp, combinedReserved)
                        if not overlapChosen then
                            for _, cp in ipairs(chosen) do
                                if GardenRules.overlap(rp, cp) then overlapChosen = true; break end
                            end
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
            if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.70 and h.Position.Y < 632.0 then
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

        return chosen, standHub
    end

    local function findNearestSeaRefillSpot(originPos, skipSpots)
        if not (GardenRules and typeof(originPos) == "Vector3") then return nil end
        local clusterCenter = getCarrotClusterAnchor()
        local refPos = clusterCenter or originPos

        local rayParams = RaycastParams.new()
        rayParams.FilterType = Enum.RaycastFilterType.Exclude
        rayParams.RespectCanCollide = true
        rayParams.IgnoreWater = false
        if LocalPlayer.Character then rayParams.FilterDescendantsInstances = { LocalPlayer.Character } end

        local radii = { 4, 8, 12, 16, 22, 28, 36, 46, 58, 72, 90, 110 }
        local angles = 24
        local bestPos, bestScore = nil, math.huge
        for _, r in ipairs(radii) do
            if bestPos and r > bestScore + 12 then break end
            for a = 0, angles - 1 do
                local theta = (a / angles) * math.pi * 2
                local candXZ = Vector3.new(refPos.X + math.cos(theta) * r, refPos.Y + 25, refPos.Z + math.sin(theta) * r)
                local hit = Workspace:Raycast(candXZ, Vector3.new(0, -60, 0), rayParams)
                -- Beach only: dry solid ground below bridge deck (Y < 632.0), not under bridge, and GardenRules.sea == true
                if hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.65
                    and hit.Position.Y >= (GardenRules.seaMin or 619) and hit.Position.Y < 632.0 then
                    local standPos = hit.Position + Vector3.new(0, 3.0, 0)
                    local skip = false
                    if skipSpots then
                        for _, sp in ipairs(skipSpots) do
                            if (standPos - sp).Magnitude < 4.5 then skip = true; break end
                        end
                    end
                    if not skip then
                        local overhead = Workspace:Raycast(standPos, Vector3.new(0, 18, 0), rayParams)
                        local seaHitPos = not overhead and (GardenRules.sea(standPos)) or nil
                        if typeof(seaHitPos) == "Vector3" then
                            local waterDistXZ = Vector2.new(standPos.X - seaHitPos.X, standPos.Z - seaHitPos.Z).Magnitude
                            if waterDistXZ <= 5.5 then
                                local dCluster = (standPos - refPos).Magnitude
                                local dSelf = (standPos - originPos).Magnitude
                                local heightBias = math.max(0, hit.Position.Y - (GardenRules.seaMin or 619)) * 1.2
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
        return bestPos
    end

    local function performGardenAction(action, arg, expectedDuration)
        if isGardenBlocked() then return false, "blocked" end
        local waitOld = os.clock() + 4
        while K.garden.job and os.clock() < waitOld do
            if isGardenBlocked() then return false, "blocked" end
            task.wait(0.05)
        end
        if K.garden.job then
            sendGarden("cancel", K.garden.job.token)
            task.wait(0.25)
            K.garden.job = nil
        end

        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if hum then hum:Move(Vector3.zero) end

        K.garden.lastMsg = ""
        K.garden.lastActionAt = os.clock()
        sendGarden(action, arg)

        local startWait = os.clock() + 1.8
        while not K.garden.job and os.clock() < startWait do
            if isGardenBlocked() then return false, "blocked" end
            if K.garden.lastMsg ~= "" then break end
            task.wait(0.05)
        end

        if K.garden.job then
            local maxWait = os.clock() + ((expectedDuration or 5) + 3.0)
            while K.garden.job and os.clock() < maxWait do
                if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then
                    sendGarden("cancel", K.garden.job.token)
                    K.garden.job = nil
                    return false, "cancelled"
                end
                local fin = tonumber(K.garden.job.finish)
                if fin and workspace:GetServerTimeNow() > (fin + 0.8) then
                    break
                end
                task.wait(0.08)
            end
            K.garden.job = nil
            K.state.lastProgressAt = os.clock()
            task.wait(0.15)
            return true, "done"
        end
        return false, (K.garden.lastMsg ~= "" and K.garden.lastMsg) or "no_job"
    end

    function K.SellCarrotsOnly()
        if K.CountItem("Carrot") <= 0 then return true end
        if not K.WaitReady(10, false, true) then return false end
        local moneyBefore = K.GetTotalMoney(true)
        local okSell = K.RetryUntil({
            name = "SellCarrots",
            interval = 0.6,
            maxAttempts = 4,
            action = function()
                if K.CountItem("Carrot") <= 0 then return true, "empty" end
                K.RefreshCoords()
                local npcModel = Coords.sellerModel
                local npcPos = Coords.sellerPos
                local standPos = npcPos
                if npcModel and npcModel.Parent then
                    local okP, pv = pcall(function() return npcModel:GetPivot() end)
                    if okP and typeof(pv) == "CFrame" then standPos = pv.Position + pv.LookVector * 4 end
                end
                local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if not hrp then return false, "no_hrp" end
                if (hrp.Position - npcPos).Magnitude > 8.5 then
                    local okTP, errTP = K.SafeTP(standPos, { requireEnabled = true, lookAt = npcPos })
                    if not okTP then return false, errTP or "tp_seller_failed" end
                end
                RemoteGate.waitCooldown("farmSell", 0.45)
                local okOpen, resOpen = safeInvoke(FarmSellRemote, 6, "open")
                if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
                    return false, "sell_open_failed"
                end
                farmSellWithConfirm("sell", "Carrot", "all")
                return true, "sold"
            end,
            verify = function(ok, res)
                if not ok then return false, res end
                return K.CountItem("Carrot") == 0, "carrots_remaining"
            end,
        })
        if okSell then
            K.InvalidateBankCache()
            local gain = math.max(0, K.GetTotalMoney(true) - moneyBefore)
            K.state.totalProfit = K.state.totalProfit + gain
            K.Notify("Sell Carrot", string.format("ขายแครอทสำเร็จ (+$%s)", formatNumber(gain)))
            pcall(K.TryTransferOnce)
        end
        return okSell
    end

    local function getPlotPendingSeconds(d, totalAge, dose, canDoWater, ferts)
        if d.age >= totalAge then return 0, "harvest" end
        if GardenRules.canWater(d) and canDoWater then return 0, "water" end
        if d.n > 0 and not d.fed and ferts >= 1 then return 0, "feed" end
        if d.n <= 0 then return 0, "water" end
        local cap = math.min(totalAge, d.n * dose)
        return math.max(0, cap - d.age), "grow"
    end

    function K.HasPendingGardenWork()
        if _duckEnv.DuckX_CONFIG.Auto_Carrot ~= true then return false end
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
        -- Wait until all live plots are ready together, unless the next pending plot is > 90s away
        if readyCount >= #livePlots then return true end
        return minPendingRem > 90
    end

    function K.RunGardenCycle()
        if _duckEnv.DuckX_CONFIG.Auto_Carrot ~= true then return false end
        if not (GardenRules and GardenRequest) then return false end
        if isGardenBlocked() then return false end

        local st = refreshGardenState(true)
        if not st then
            K.garden.retryAfter = os.clock() + 8
            return false
        end

        local function walkNear(targetPos, radius)
            if typeof(targetPos) ~= "Vector3" then return false end
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            if (hrp.Position - targetPos).Magnitude <= (radius or 7.5) then return true end
            return K.WalkAndSprintTo(targetPos, radius or 7.0)
        end

        local function isCloseToWaterEdge(pos)
            if typeof(pos) ~= "Vector3" or pos.Y >= 632.0 then return false end
            local wPos = (GardenRules.sea(pos))
            if typeof(wPos) ~= "Vector3" then return false end
            return Vector2.new(pos.X - wPos.X, pos.Z - wPos.Z).Magnitude <= 5.5
        end

        local function ensureWaterInCan(forceFill)
            st = refreshGardenState(false) or st
            local canAmt = tonumber(st.can) or 0
            if (not forceFill and canAmt >= 1) or (forceFill and canAmt > 2) then return true end
            if K.CountItem("GardenCan") < 1 then return false end
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            if isCloseToWaterEdge(hrp.Position) then
                K.state.phase = "GARDEN_FILL"
                K.state.travelInfo = "กำลังตักน้ำใส่ถัง..."
                local okNow = performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                refreshGardenState(true)
                if okNow or (tonumber((K.garden.state or {}).can) or 0) >= 1 then
                    return true
                end
            end

            local triedSpots = { hrp.Position }
            for _ = 1, 3 do
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer:FindFirstChild("HumanoidRootPart")
                if not hrp then return false end
                K.state.phase = "GARDEN_FILL"
                K.state.travelInfo = "กำลังคำนวณจุดตักน้ำริมชายหาด..."
                local seaSpot = findNearestSeaRefillSpot(hrp.Position, triedSpots)
                if not seaSpot then break end
                table.insert(triedSpots, seaSpot)
                K.state.travelInfo = "กำลังเดินไปตักน้ำริมชายหาด..."
                if (hrp.Position - seaSpot).Magnitude > 2.2 then
                    K.WalkAndSprintTo(seaSpot, 2.0, { allowShore = true })
                end
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer:FindFirstChild("HumanoidRootPart")
                local humNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
                if hrp and humNow and (Vector2.new(hrp.Position.X - seaSpot.X, hrp.Position.Z - seaSpot.Z).Magnitude > 2.5 or not isCloseToWaterEdge(hrp.Position)) then
                    humNow:MoveTo(seaSpot)
                    local nudgeEnd = os.clock() + 2.2
                    while os.clock() < nudgeEnd and not isGardenBlocked() do
                        hrp = LocalPlayer.Character and LocalPlayer:FindFirstChild("HumanoidRootPart")
                        if not hrp or (Vector2.new(hrp.Position.X - seaSpot.X, hrp.Position.Z - seaSpot.Z).Magnitude <= 2.2 and isCloseToWaterEdge(hrp.Position)) then
                            break
                        end
                        task.wait(0.08)
                    end
                    humNow:Move(Vector3.zero)
                end
                if isGardenBlocked() then return false end
                hrp = LocalPlayer.Character and LocalPlayer:FindFirstChild("HumanoidRootPart")
                if hrp and hrp.Position.Y < 632.0 and GardenRules.sea(hrp.Position) then
                    K.state.travelInfo = "กำลังตักน้ำใส่ถัง..."
                    local okFill = performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                    refreshGardenState(true)
                    if okFill or (tonumber((K.garden.state or {}).can) or 0) >= 1 then
                        return true
                    end
                end
            end

            K.garden.retryAfter = os.clock() + 10
            if K.garden.lastMsg ~= "" then
                K.state.lastError = "ตักน้ำไม่สำเร็จ: " .. tostring(K.garden.lastMsg)
            end
            return false
        end

        -- 1. Harvest ready carrots
        local livePlots = getOwnedLivePlots()
        table.sort(livePlots, function(a, b)
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            return (a.pos - hrp.Position).Magnitude < (b.pos - hrp.Position).Magnitude
        end)
        for _, d in ipairs(livePlots) do
            if isGardenBlocked() then return false end
            if d.age >= (GardenRules.total or 360) then
                if K.CountItem("Carrot") >= 22 then
                    K.state.phase = "GARDEN_SELL"
                    K.state.travelInfo = "กระเป๋าแครอทใกล้เต็ม กำลังไปขาย..."
                    K.SellCarrotsOnly()
                    if isGardenBlocked() then return false end
                end
                K.state.phase = "GARDEN_HARVEST"
                K.state.travelInfo = "กำลังเดินไปเก็บเกี่ยวแครอท..."
                if walkNear(d.pos, 7.5) then
                    K.state.travelInfo = "กำลังเก็บเกี่ยวแครอท..."
                    performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3)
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
                        if walkNear(spot, 7.5) then
                            performGardenAction("restore", { pos = spot, id = pid }, (GardenRules.duration and GardenRules.duration.restore) or 1)
                        end
                    end
                    for _ = 1, math.max(0, maxNewPlants) do
                        if isGardenBlocked() then return false end
                        local spot = plannedSpots[spotIdx]
                        if not spot then
                            K.garden.retryAfter = os.clock() + 15
                            break
                        end
                        spotIdx = spotIdx + 1
                        table.insert(reservedSpots, spot)
                        K.state.phase = "GARDEN_PLANT"
                        K.state.travelInfo = string.format("กำลังปลูกแครอท (%d/6)...", curPlotCount + 1)
                        if walkNear(spot, 7.5) then
                            local okPlant = performGardenAction("plant", { pos = spot, id = nil }, (GardenRules.duration and GardenRules.duration.plant) or 5)
                            if not okPlant then break end
                            curPlotCount = curPlotCount + 1
                        else
                            break
                        end
                    end
                else
                    K.garden.retryAfter = os.clock() + 15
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
        for _, d in ipairs(livePlots) do
            if isGardenBlocked() then return false end
            if GardenRules.canWater(d) then
                if not ensureWaterInCan() then break end
                K.state.phase = "GARDEN_WATER"
                K.state.travelInfo = "กำลังเดินไปรดน้ำแครอท..."
                if walkNear(d.pos, 7.5) then
                    K.state.travelInfo = "กำลังรดน้ำแครอท..."
                    local okW = performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3)
                    if okW then
                        d.n = d.n + 1
                        st = refreshGardenState(false) or st
                    end
                end
            end
            if d.n > 0 and not d.fed and K.CountItem("GardenFertilizer") >= 1 then
                K.state.phase = "GARDEN_FEED"
                K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                if walkNear(d.pos, 7.5) then
                    K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                    performGardenAction("feed", d.model.Name, (GardenRules.duration and GardenRules.duration.feed) or 2)
                end
            end
        end

        -- 3.5. Final sweep: if any remaining plot is ready or within <= 12s, finish it in this same trip
        local totalAge = GardenRules.total or 360
        local dose = GardenRules.dose or 120
        for _ = 1, 2 do
            if isGardenBlocked() then return false end
            st = refreshGardenState(true) or st
            livePlots = getOwnedLivePlots()
            local canDoWater = ((tonumber(st.can) or 0) > 0 or K.CountItem("GardenCan") >= 1)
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
            if not hasImmediate and minRem <= 12 then
                K.state.phase = "GARDEN_WAIT"
                K.state.travelInfo = string.format("รออีก %.0f วิ เพื่อจัดการแครอทให้ครบทุกแปลง...", minRem)
                local waitUntil = os.clock() + minRem + 0.6
                while os.clock() < waitUntil do
                    if isGardenBlocked() then return false end
                    task.wait(0.25)
                end
                st = refreshGardenState(true) or st
                livePlots = getOwnedLivePlots()
                hasImmediate = true
            end
            if not hasImmediate then break end

            for _, d in ipairs(livePlots) do
                if isGardenBlocked() then return false end
                if d.age >= totalAge and walkNear(d.pos, 7.5) then
                    K.state.phase = "GARDEN_HARVEST"
                    K.state.travelInfo = "กำลังเก็บเกี่ยวแครอท..."
                    performGardenAction("harvest", d.model.Name, (GardenRules.duration and GardenRules.duration.harvest) or 3)
                end
            end
            st = refreshGardenState(true) or st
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
                        if walkNear(spot, 7.5) then
                            if not performGardenAction("plant", { pos = spot, id = nil }, (GardenRules.duration and GardenRules.duration.plant) or 5) then break end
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
                if GardenRules.canWater(d) then
                    if not ensureWaterInCan() then break end
                    if walkNear(d.pos, 7.5) then
                        K.state.phase = "GARDEN_WATER"
                        K.state.travelInfo = "กำลังรดน้ำแครอท..."
                        performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3)
                        d.n = d.n + 1
                    end
                end
                if d.n > 0 and not d.fed and K.CountItem("GardenFertilizer") >= 1 and walkNear(d.pos, 7.5) then
                    K.state.phase = "GARDEN_FEED"
                    K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                    performGardenAction("feed", d.model.Name, (GardenRules.duration and GardenRules.duration.feed) or 2)
                end
            end
        end

        -- 4. Top off watering can at beach before returning to bridge if low
        st = refreshGardenState(false) or st
        if (tonumber(st.can) or 0) <= 2 and K.CountItem("GardenCan") >= 1 then
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if hrp then
                local seaSpot = findNearestSeaRefillSpot(hrp.Position)
                if seaSpot and K.WalkAndSprintTo(seaSpot, 2.0, { allowShore = true }) then
                    K.state.phase = "GARDEN_FILL"
                    K.state.travelInfo = "กำลังเติมน้ำบัวสำรองริมชายหาด..."
                    performGardenAction("fill", nil, (GardenRules.duration and GardenRules.duration.fill) or 2)
                end
            end
        end

        -- 5. Sell if bag is nearly full after harvest
        if K.CountItem("Carrot") >= 22 then
            K.SellCarrotsOnly()
        end

        return true
    end

    local eatLatchActive = false

    local function buyCokeFromVending()
        local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(COKE_PRICE)
        if not okOpen then K.CloseVendingUI(); return false, tostring(accountOrErr) end
        local money = tonumber(balance) or 0
        if money < COKE_PRICE then K.CloseVendingUI(); return false, "no_cash_for_coke" end

        local maxCoke = K.GetLimit("Coke")
        local curCoke = K.CountItem("Coke")
        local space = math.max(0, maxCoke - curCoke)
        local needFor92 = math.max(1, math.ceil((92 - getHunger()) / COKE_HUNGER_GAIN))
        local wantQty = math.max(needFor92, math.min(space, 20))
        local qty = math.min(wantQty, space, math.floor(money / COKE_PRICE))
        if qty < 1 then K.CloseVendingUI(); return false, "bag_full_or_no_cash" end

        local okBuy, resBuy = K.VendingBuyCart({ { id = "Coke", qty = qty } }, accountOrErr, receipt)
        K.CloseVendingUI()
        task.wait(0.05)
        return okBuy and type(resBuy) == "table" and resBuy.ok == true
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

    -- Interrupts fishing ONLY when Coke == 0 AND Hunger < 30% so we can buy Coke at Vending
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
        local totalMoney = K.GetTotalMoney(false)
        if (os.clock() - (K.state.lastNoCashEatAt or 0)) < 15 and totalMoney < COKE_PRICE then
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
        local bought = false
        for _ = 1, 3 do
            if not (K.state.enabled and K.state.autoEat and K.running and not K.panicTriggered and K.IsAlive()) then break end
            bought = buyCokeFromVending()
            if bought or K.CountItem("Coke") > 0 then break end
            task.wait(0.6)
        end
        if not bought and K.CountItem("Coke") <= 0 then
            K.state.lastNoCashEatAt = os.clock()
            K.state.lastError = "ซื้อ Coke ไม่สำเร็จ (เงินอาจไม่พอ)"
            task.wait(1.5)
        end

        K.state.isEating = false
        K.state.travelInfo = ""
        if K.state.enabled and prevPhase ~= "AUTO_EAT" then
            K.state.phase = "TP_TO_FISH"
        elseif not K.state.enabled then
            K.state.phase = "IDLE"
        end
        return true
    end

    local function topUpSupplies(minBaitThreshold, includeCoke, forceCarrot)
        if not RPSet2Request then return false, "no_rpset2" end
        local minBait = math.max(1, tonumber(minBaitThreshold) or 1)
        local wantCoke = (includeCoke == true and K.state.autoEat == true)
        local wantCarrot = ((includeCoke == true or forceCarrot == true) and _duckEnv.DuckX_CONFIG.Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil)

        local curRod = K.CountItem("RodLv1") >= 1
        local curBait = K.CountItem("Balt")
        local curCoke = K.CountItem("Coke")
        local maxCokeLimit = K.GetLimit("Coke") or 20
        local needCokeNow = wantCoke and curCoke <= 5 and curCoke < maxCokeLimit
        local curMoney = math.max(tonumber((K.GetCash())) or 0, tonumber((K.GetBank())) or 0)
        local needGardenNow = wantCarrot and (
            (K.CountItem("GardenCan") < 1 and curMoney >= 500)
            or (K.CountItem("CarrotSeed") < 6 and curMoney >= 60)
            or (K.CountItem("GardenFertilizer") < 6 and curMoney >= 80)
        )
        if curRod and curBait >= minBait and not needCokeNow and not needGardenNow then
            return true
        end

        return K.RetryUntil({
            name = "TopUpSupplies",
            interval = 0.8,
            maxAttempts = 6,
            action = function()
                local bagRod = K.CountItem("RodLv1") >= 1
                local bagBait = K.CountItem("Balt")
                local bagCoke = K.CountItem("Coke")
                local maxCoke = K.GetLimit("Coke") or 20
                local needCoke = (wantCoke and bagCoke <= 5 and bagCoke < maxCoke) and math.max(0, maxCoke - bagCoke) or 0

                local bagCan = K.CountItem("GardenCan")
                local bagSeed = K.CountItem("CarrotSeed")
                local bagFert = K.CountItem("GardenFertilizer")
                local needCan = (wantCarrot and bagCan < 1) and 1 or 0
                local needSeed = (wantCarrot and bagSeed < 6) and math.max(0, 18 - bagSeed) or 0
                local needFert = (wantCarrot and bagFert < 6) and math.max(0, 18 - bagFert) or 0
                local moneyNow = math.max(tonumber((K.GetCash())) or 0, tonumber((K.GetBank())) or 0)
                local wantGardenBuy = (needCan > 0 and moneyNow >= 500) or (needSeed > 0 and moneyNow >= 60) or (needFert > 0 and moneyNow >= 80)

                if bagRod and bagBait >= minBait and needCoke == 0 and not wantGardenBuy then return true, "bag_ready" end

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
                if hasRod and baitCount >= minBait and needCoke == 0 and not wantGardenBuy then return true, "state_ready" end

                K.state.phase = "BUY_FISH_GEAR"
                K.state.travelInfo = "กำลังแวะเติมอุปกรณ์/เหยื่อ/โค้ก/แครอท..."
                local minCost = (not hasRod and 500 or 0) + (baitCount < minBait and 20 or 0) + ((hasRod and baitCount >= minBait and needCoke > 0) and 100 or 0)
                if minCost == 0 and wantGardenBuy then
                    minCost = (needCan > 0 and 500 or 0) + (needSeed > 0 and 60 or 0)
                    if minCost == 0 then minCost = 80 end
                end
                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(math.max(20, minCost))
                if not okOpen then
                    K.CloseVendingUI()
                    return false, tostring(accountOrErr)
                end

                local account = accountOrErr
                local money = tonumber(balance) or 0
                local maxBait = K.GetLimit("Balt")
                local needBait = (baitCount < minBait) and math.max(0, maxBait - baitCount) or 0

                if not hasRod and money < 500 then
                    K.CloseVendingUI(); task.wait(1.5); return false, "no_cash_for_rod"
                end
                if baitCount <= 0 and needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
                    K.CloseVendingUI(); task.wait(1.5); return false, "no_cash_for_bait"
                end
                if hasRod and baitCount > 0 and money < 20 and (needCoke <= 0 or money < 100) and not ((needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) then
                    K.CloseVendingUI(); return true, "has_min_gear"
                end

                local maxPerTx = (VendingConfig and tonumber(VendingConfig.MaxQuantity)) or 99
                local boughtAny = false
                while K.running and not K.panicTriggered and K.state.enabled and ((not hasRod) or (needBait > 0 and money >= 20) or (needCoke > 0 and money >= 100) or (needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) do
                    local cart, slotsLeft = {}, maxPerTx
                    if not hasRod then
                        table.insert(cart, { id = "RodLv1", qty = 1 })
                        money = money - 500
                        hasRod = true
                        slotsLeft = slotsLeft - 1
                    end
                    if needBait > 0 and money >= 20 and slotsLeft > 0 then
                        local buyQty = math.min(needBait, math.floor(money / 20), slotsLeft)
                        if buyQty > 0 then
                            table.insert(cart, { id = "Balt", qty = buyQty })
                            money = money - (buyQty * 20)
                            needBait = needBait - buyQty
                            slotsLeft = slotsLeft - buyQty
                        end
                    end
                    if needCoke > 0 and money >= 100 and slotsLeft > 0 then
                        local buyCoke = math.min(needCoke, math.floor(money / 100), slotsLeft)
                        if buyCoke > 0 then
                            table.insert(cart, { id = "Coke", qty = buyCoke })
                            money = money - (buyCoke * 100)
                            needCoke = needCoke - buyCoke
                            slotsLeft = slotsLeft - buyCoke
                        end
                    end
                    if needCan > 0 and money >= 500 and slotsLeft > 0 then
                        table.insert(cart, { id = "GardenCan", qty = 1 })
                        money = money - 500
                        needCan = 0
                        slotsLeft = slotsLeft - 1
                    end
                    if needSeed > 0 and money >= 60 and slotsLeft > 0 then
                        local buySeed = math.min(needSeed, math.floor(money / 60), slotsLeft)
                        if buySeed > 0 then
                            table.insert(cart, { id = "CarrotSeed", qty = buySeed })
                            money = money - (buySeed * 60)
                            needSeed = needSeed - buySeed
                            slotsLeft = slotsLeft - buySeed
                        end
                    end
                    if needFert > 0 and money >= 80 and slotsLeft > 0 then
                        local buyFert = math.min(needFert, math.floor(money / 80), slotsLeft)
                        if buyFert > 0 then
                            table.insert(cart, { id = "GardenFertilizer", qty = buyFert })
                            money = money - (buyFert * 80)
                            needFert = needFert - buyFert
                            slotsLeft = slotsLeft - buyFert
                        end
                    end
                    if #cart == 0 then break end
                    local okBuy, resBuy, nextReceipt = K.VendingBuyCart(cart, account, receipt)
                    receipt = nextReceipt
                    if not (okBuy and type(resBuy) == "table" and resBuy.ok) then
                        if not boughtAny then
                            K.CloseVendingUI()
                            if hasRod and K.CountItem("Balt") > 0 then return true, "has_min_gear" end
                            return false, tostring(type(resBuy) == "table" and resBuy.msg or "vending_buy_failed")
                        end
                        break
                    end
                    boughtAny = true
                end

                K.CloseVendingUI()
                task.wait(0.2)
                return true, "bought"
            end,
            verify = function(ok, res)
                if K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0 and (ok or res == "has_min_gear") then return true end
                if res == "no_cash_for_rod" or res == "no_cash_for_bait" then return false, "fatal" end
                if not ok then return false, res end
                return false, "gear_not_verified"
            end,
        })
    end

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

    local function pickNearestUncrowdedBridgeSpot(fromPos)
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

        local function scanBox(xMin, xMax, zMin, zMax, step, playerDist)
            local found = {}
            for x = xMin, xMax, step do
                for z = zMin, zMax, step do
                    local hit = Workspace:Raycast(Vector3.new(x, 650, z), Vector3.new(0, -25, 0), rpGround)
                    if isBridgeSurface(hit) then
                        local stand = hit.Position + Vector3.new(0, 3.0, 0)
                        if (not RPSet2Config or RPSet2Config.inFishingZone(stand)) and not isSpotCrowded(stand, playerDist) then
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
                                local dCarrot = carrotAnchor and (Vector2.new(stand.X - carrotAnchor.X, stand.Z - carrotAnchor.Z)).Magnitude or 0
                                table.insert(found, { stand = stand, water = bestWaterPos, edgeDist = bestEdgeDist, distCarrot = dCarrot })
                            end
                        end
                    end
                end
            end
            return found
        end

        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
        local xMin = math.min(7180, math.floor(fzCenter.X - 75))
        local xMax = math.max(7316, math.ceil(fzCenter.X + 75))
        local zMin = math.min(-176, math.floor(fzCenter.Z - 48))
        local zMax = math.max(-55, math.ceil(fzCenter.Z + 48))

        local candidates = scanBox(xMin, xMax, zMin, zMax, 2.5, 8.0)
        if #candidates == 0 then candidates = scanBox(xMin, xMax, zMin, zMax, 2.5, 6.0) end
        if #candidates == 0 then candidates = scanBox(xMin, xMax, zMin, zMax, 2.5, 4.0) end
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
        return candidates[1].stand, candidates[1].water, carrotAnchor
    end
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
        if not K.WaitReady(15, false, true) or not K.state.enabled then return end

        if isFishFull() then
            K.state.phase = "FISH_SELL"
            if K.fish.casting or K.fish.inGame then
                safeInvoke(RPSet2Request, 4, "fishStop")
                K.fish.casting = false
                K.fish.inGame = false
                K.fish.activeToken = nil
                task.wait(0.4)
            end
            K.fish.currentSpot = nil
            sellFish()
            return
        end

        if K.fish.casting or K.fish.inGame then
            if not K.fish.inGame and K.HasPendingGardenWork() then
                safeInvoke(RPSet2Request, 4, "fishStop")
                K.fish.casting = false
                K.fish.activeToken = nil
                task.wait(0.25)
                K.RunGardenCycle()
                return
            end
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
            and (Vector2.new(hrp.Position.X - fzCenter.X, hrp.Position.Z - fzCenter.Z)).Magnitude <= 450
            and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")
        local atBridge = alreadyInFishZone or alreadyNearBridge

        local carrotEnabledNow = (_duckEnv.DuckX_CONFIG.Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil and not isGardenBlocked())
        local hasAnyPlanted = #getOwnedLivePlots() > 0
        if not hasAnyPlanted and carrotEnabledNow and type(K.garden.state) == "table" and type(K.garden.state.plots) == "table" then
            for _, p in ipairs(K.garden.state.plots) do
                if typeof(p.pos) == "Vector3" then hasAnyPlanted = true; break end
            end
        end
        local noCarrotsPlanted = carrotEnabledNow and not hasAnyPlanted
        local okGear, gearErr = topUpSupplies(atBridge and 1 or 15, not atBridge, noCarrotsPlanted)
        if not okGear then
            K.state.lastError = tostring(gearErr)
            task.wait(0.45)
            return
        end
        if not (K.state.enabled and K.running and not K.panicTriggered) then return end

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
            and (Vector2.new(hrp.Position.X - fzCenter.X, hrp.Position.Z - fzCenter.Z)).Magnitude <= 450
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
                if K.WalkAndSprintTo(standPos, 2.5) then reachedSpot = true; break end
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
            local walked = K.WalkAndSprintTo(curStand, 2.5)
            if not walked and K.state.enabled and K.running and K.IsAlive() then
                hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                if hrp and ((Vector2.new(hrp.Position.X - curStand.X, hrp.Position.Z - curStand.Z)).Magnitude > 3.5 or math.abs(hrp.Position.Y - curStand.Y) > 4.0) then
                    local altStand, altWater, altAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
                    K.fish.currentSpot = { stand = altStand, water = altWater, carrotAnchor = altAnchor }
                    K.WalkAndSprintTo(altStand, 2.5)
                end
            end
            if not (K.state.enabled and K.running) then return end
            ch = LocalPlayer.Character
            hrp = ch and ch:FindFirstChild("HumanoidRootPart")
            hum = ch and ch:FindFirstChildOfClass("Humanoid")
            if not (hrp and hum) then return end
        end

        local waterPos = K.fish.currentSpot.water
        local lookTarget = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
        local dir = lookTarget - hrp.Position
        if dir.Magnitude > 0.1 and hrp.CFrame.LookVector:Dot(dir.Unit) < 0.95 then
            hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + dir.Unit)
            hum:Move(Vector3.zero)
        end

        if ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - K.fish.lastCastAt) > 0.45 and (os.clock() - K.fish.lastCatchAt) > 0.12 then
            K.state.phase = "FISHING"
            K.state.travelInfo = "กำลังตกปลา..."
            K.fish.lastCastAt = os.clock()
            local okCast, res = safeInvoke(RPSet2Request, 6, "fishCast")
            if okCast and type(res) == "table" and res.ok then
                K.fish.casting = true
                K.state.lastError = ""
            elseif type(res) == "table" and res.msg then
                K.state.lastError = tostring(res.msg)
                local m = tostring(res.msg)
                if m:find("ริมน้ำ", 1, true) or m:find("ศาลาริมน้ำ", 1, true) then
                    local sPos, wPos, cAnchor = pickNearestUncrowdedBridgeSpot(hrp.Position)
                    K.fish.currentSpot = { stand = sPos, water = wPos, carrotAnchor = cAnchor }
                    K.WalkAndSprintTo(sPos, 2.5)
                elseif m:find("เดินมาจุดตกปลา", 1, true) then
                    hum:Move(Vector3.new(1, 0, 0))
                    task.wait(0.12)
                    hum:Move(Vector3.zero)
                    task.wait(0.2)
                else
                    task.wait(0.15)
                end
            end
        end
        task.wait(0.05)
    end

    if RPSet2Push and RPSet2Push:IsA("RemoteEvent") then
        addConn(RPSet2Push.OnClientEvent:Connect(function(payload)
            if type(payload) ~= "table" then return end
            local kind = payload.kind
            if kind == "fishCast" then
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
-- 14. Orchestrator, Watchdog, Cash Listener & Public Headless API
-- ============================================================================
function K.StartFarm()
    if K.panicTriggered or not K.running then return false end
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
    K.state.enabled = true
    K.ScanAllPlayers()
    K.RefreshCoords()
    K.Notify("DuckX Kaitun", "เริ่มระบบ Auto Farm (Fishing) แล้ว", false, "farm_start", 3)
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
                    task.wait(0.08)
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

-- Startup Sequence (Step 3 -> Auto-Start Step 4)
task.spawn(function()
    task.wait(1.5)
    if not K.running or K.panicTriggered then return end

    -- 1) Dress first if possible
    pcall(K.RunAutoAvatar, false, false)

    -- 2) Claim Daily & Online rewards, then re-check Avatar if rewards gave enough money
    if K.running and not K.panicTriggered then
        pcall(K.TryRewardsOnce)
        if K.running and not K.panicTriggered then
            pcall(K.RunAutoAvatar, false, false)
        end
    end

    -- 3) Check Auto Transfer
    if K.running and not K.panicTriggered then
        pcall(K.TryTransferOnce)
    end

    -- 4) Auto-start Auto Farm immediately after Startup Sequence
    if K.running and not K.panicTriggered then
        K.StartFarm()
    end
end)

local function CleanupAll()
    K.running = false
    pcall(function() RunService:UnbindFromRenderStep("DuckX_WalkAnim") end)
    K.StopFarm("cleanup")
    for _, conn in ipairs(K.connections) do
        pcall(function() conn:Disconnect() end)
    end
    K.connections = {}
end

_duckEnv._DuckX_KaitunCleanup = CleanupAll
_duckEnv.DuckX_Kaitun = {
    Start = K.StartFarm,
    Stop = function() K.StopFarm("api") end,
    Cleanup = CleanupAll,
    SafeTP = K.SafeTP,
    RefreshCoords = K.RefreshCoords,
    RunAutoAvatar = function(force) return K.RunAutoAvatar(force, false) end,
    TryRewards = K.TryRewardsOnce,
    TryTransfer = K.TryTransferOnce,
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
        }
    end,
}

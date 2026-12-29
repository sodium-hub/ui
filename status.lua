--[[
    DuckX • Saimai Town Kaitun (Headless Core)
    - Optimized, deterministic, mutex-orchestrated background farming engine
    - Zero mouse/keyboard/camera hijack; safe when minimized/unfocused (Heartbeat-driven)
    - Compliant with ClientGuard (no WalkSpeed/HipHeight/mover/AdminRank tampering)
]]

repeat task.wait() until game:IsLoaded()

local _duckEnv = (type(getgenv) == "function" and getgenv()) or _G

-- Clean up any prior instance before starting
for _, env in ipairs({ _duckEnv, _G }) do
    if type(env._DuckX_KaitunCleanup) == "function" then
        pcall(env._DuckX_KaitunCleanup)
    end
    if type(env._SaimaiHubCleanup) == "function" then
        pcall(env._SaimaiHubCleanup)
    end
    if type(env._SaimaiFarmOreCleanup) == "function" then
        pcall(env._SaimaiFarmOreCleanup)
    end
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
    Auto_Claim_Starter_Cars = true,
    Auto_Settings = true,
    Auto_Uncrouch = true,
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
    local startAt = os.clock()
    local deadline = startAt + (tonumber(timeoutSec) or 6)
    while not done and K.running and not K.panicTriggered and os.clock() < deadline do
        if (os.clock() - startAt) < 0.15 then
            RunService.Heartbeat:Wait()
        else
            task.wait(0.05)
        end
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
        local function isFastDrivingPhase()
            local ph = K.state.phase
            return ph == "DRIVE_TO_FISH" or ph == "FISH_SELL" or ph == "GARDEN_SELL"
        end
        local function optimizeVisualInstance(inst, lightMode)
            if not inst or not inst.Parent or optimized[inst] then return end
            optimized[inst] = true
            if inst:IsA("BasePart") then
                inst.CastShadow = false
                if not lightMode then
                    inst.Material = Enum.Material.SmoothPlastic
                    inst.Reflectance = 0
                    if inst:IsA("MeshPart") then
                        inst.TextureID = ""
                        pcall(function() inst.RenderFidelity = Enum.RenderFidelity.Performance end)
                    end
                end
            elseif inst:IsA("SurfaceAppearance") or inst:IsA("MaterialVariant") then
                if not lightMode then
                    pcall(function() inst:Destroy() end)
                end
            elseif inst:IsA("SpecialMesh") then
                if not lightMode then
                    inst.TextureId = ""
                end
            elseif inst:IsA("Decal") or inst:IsA("Texture") then
                if not lightMode then
                    inst.Transparency = 1
                end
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
                optimizeVisualInstance(all[i], false)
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
            local driving = isFastDrivingPhase()
            local maxBatch = driving and 40 or 60
            local maxBudget = driving and 0.0012 or 0.0018
            local count = 0
            local n = #pendingQueue
            local t0 = os.clock()
            while queueHead <= n and count < maxBatch do
                if not K.running then break end
                local obj = pendingQueue[queueHead]
                pendingQueue[queueHead] = nil
                queueHead = queueHead + 1
                optimizeVisualInstance(obj, driving)
                count = count + 1
                if (count % 15) == 0 and (os.clock() - t0) >= maxBudget then
                    break
                end
            end
            if queueHead > n then
                table.clear(pendingQueue)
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

-- ============================================================================
-- 4B. Auto Settings (Min Scene Range, FOV 100, Graphics Ultra-Low) & Auto Uncrouch
-- ============================================================================
do
    local TARGET_SCENE_RANGE = 1
    local TARGET_FOV = 100
    local TARGET_GRAPHICS = "Ultra-Low"

    local settingsBusy = false
    local lastSettingsApplyAt = 0
    local settingsHooked = false

    local function fireGuiButton(btn)
        if not (btn and typeof(btn) == "Instance") then return false end
        if type(getconnections) == "function" then
            local okList, conns = pcall(getconnections, btn.Activated)
            if okList and type(conns) == "table" and #conns > 0 then
                local firedAny = false
                for _, conn in ipairs(conns) do
                    if conn.Enabled ~= false then
                        if type(conn.Function) == "function" then
                            local okFn = pcall(conn.Function)
                            if okFn then firedAny = true end
                        elseif type(conn.Fire) == "function" then
                            local okF = pcall(function() conn:Fire() end)
                            if okF then firedAny = true end
                        end
                    end
                end
                if firedAny then return true end
            end
        end
        if type(firesignal) == "function" then
            local okSig = pcall(firesignal, btn.Activated)
            if okSig then return true end
        end
        return false
    end

    local function ensureSettingsPagePopulated()
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local am = pg and pg:FindFirstChild("AllMenu")
        if not am then return nil end

        local pageSettings = am:FindFirstChild("Page_Settings", true)
        if not pageSettings then return am end

        local frameRoot = pageSettings:FindFirstChild("Frame")
        local scroll = frameRoot and frameRoot:FindFirstChild("ScrollingFrame")
        if scroll then
            local hasScene = scroll:FindFirstChild("SceneDown", true) ~= nil
            if not hasScene then
                local navSettings = am:FindFirstChild("Nav_Settings", true)
                local navHome = am:FindFirstChild("Nav_Home", true)
                local wasPanelVisible = am:FindFirstChild("Panel") and am.Panel.Visible
                if navSettings then fireGuiButton(navSettings) end
                local displayTabBtn = nil
                for _, d in ipairs(pageSettings:GetDescendants()) do
                    if d:IsA("TextLabel") and d.Text == "การแสดงผล" and d.Parent and d.Parent:IsA("TextButton") then
                        displayTabBtn = d.Parent
                        break
                    end
                end
                if displayTabBtn then
                    fireGuiButton(displayTabBtn)
                    RunService.Heartbeat:Wait()
                end
                if not wasPanelVisible and navHome then
                    pcall(fireGuiButton, navHome)
                end
            end
        end
        return am
    end

    local function findSettingControlRow(scroll, titleText, descSubstr)
        if not scroll then return nil end
        for _, child in ipairs(scroll:GetDescendants()) do
            if child:IsA("TextLabel") and (child.Text == titleText or (descSubstr and child.Text:find(descSubstr, 1, true))) then
                local p = child.Parent
                if p and p:IsA("GuiObject") then
                    for _ = 1, 3 do
                        if not p then break end
                        local minusBtn, plusBtn, valLbl = nil, nil, nil
                        for _, sub in ipairs(p:GetDescendants()) do
                            if sub:IsA("TextButton") then
                                if sub.Name == "SceneDown" or sub.Text == "−" or sub.Text == "-" then
                                    minusBtn = sub
                                elseif sub.Name == "SceneUp" or sub.Text == "+" then
                                    plusBtn = sub
                                end
                            elseif sub:IsA("TextLabel") and (sub.Text == "ประหยัด" or sub.Text == "สมดุล" or sub.Text == "สูง" or sub.Text == "สูงสุด" or sub.Text:match("^%d+°$")) then
                                valLbl = sub
                            end
                        end
                        if minusBtn and plusBtn then
                            return p, minusBtn, plusBtn, valLbl
                        end
                        p = p.Parent
                    end
                end
            end
        end
        return nil
    end

    function K.ApplyAutoSettings(forceServerSync)
        if not K.running or K.panicTriggered then return false, "stopped" end
        local cfg = getCfg()
        if cfg.Auto_Settings == false then return false, "disabled" end
        if settingsBusy then return false, "busy" end

        settingsBusy = true
        lastSettingsApplyAt = os.clock()

        local okAll, resultTbl = pcall(function()
            local rainbowRemotes = ReplicatedStorage:FindFirstChild("RainbowRemotes")
            local loadSettings = rainbowRemotes and rainbowRemotes:FindFirstChild("LoadSettings")
            local saveSettings = rainbowRemotes and rainbowRemotes:FindFirstChild("SaveSettings")
            local graphicsPref = rainbowRemotes and rainbowRemotes:FindFirstChild("GraphicsPreference")
            local saimaiUI = ReplicatedStorage:FindFirstChild("SaimaiUI")
            local menuAction = saimaiUI and saimaiUI:FindFirstChild("MenuAction")

            local am = ensureSettingsPagePopulated()
            local pageSettings = am and am:FindFirstChild("Page_Settings", true)
            local frameRoot = pageSettings and pageSettings:FindFirstChild("Frame")
            local scroll = frameRoot and frameRoot:FindFirstChild("ScrollingFrame")

            -- 1) Graphics Quality -> Ultra-Low
            local needGfx = (LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS)
                or (LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS)
            if needGfx or forceServerSync then
                local gq = frameRoot and frameRoot:FindFirstChild("GraphicsQuality")
                local ultraBtn = gq and gq:FindFirstChild("Frame") and gq.Frame:FindFirstChild(TARGET_GRAPHICS)
                if ultraBtn and ultraBtn:IsA("TextButton") then
                    fireGuiButton(ultraBtn)
                end
                if LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS or LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS then
                    pcall(function() LocalPlayer:SetAttribute("SaimaiJoinGraphicsChoice", TARGET_GRAPHICS) end)
                end
                RunService.Heartbeat:Wait()
                if LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS or LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS then
                    pcall(function()
                        LocalPlayer:SetAttribute("Setting_graphicsMode", TARGET_GRAPHICS)
                        LocalPlayer:SetAttribute("SaimaiGraphicsTier", TARGET_GRAPHICS)
                        LocalPlayer:SetAttribute("SaimaiFastMode", true)
                    end)
                end
                if graphicsPref and graphicsPref:IsA("RemoteEvent") then
                    local isMobile = LocalPlayer:GetAttribute("SaimaiMobileMemory") == true
                    pcall(function()
                        graphicsPref:FireServer(isMobile and ("Mobile/" .. TARGET_GRAPHICS) or TARGET_GRAPHICS)
                    end)
                end
            end

            -- 2) Scene Load Distance -> Lowest (1 = "ประหยัด")
            local sceneVal = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange"))
            if sceneVal ~= TARGET_SCENE_RANGE or forceServerSync then
                if scroll then
                    local _, sceneDown, _, sceneLbl = findSettingControlRow(scroll, "ระยะโหลดฉาก", "1 ประหยัด")
                    if sceneDown then
                        for _ = 1, 4 do
                            local curAttr = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange"))
                            local curTxt = sceneLbl and sceneLbl.Text or ""
                            if curAttr == TARGET_SCENE_RANGE and curTxt == "ประหยัด" then
                                break
                            end
                            fireGuiButton(sceneDown)
                            RunService.Heartbeat:Wait()
                        end
                    end
                end
                pcall(function() LocalPlayer:SetAttribute("Setting_sceneRange", TARGET_SCENE_RANGE) end)
                if menuAction and menuAction:IsA("BindableEvent") then
                    pcall(function() menuAction:Fire("Setting", { id = "sceneRange", value = TARGET_SCENE_RANGE }) end)
                end
            end

            -- 3) Camera FOV -> 100
            local cam = Workspace.CurrentCamera
            local fovAttr = tonumber(LocalPlayer:GetAttribute("Setting_fov"))
            local camAttr = tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov"))
            if fovAttr ~= TARGET_FOV or camAttr ~= TARGET_FOV or (cam and math.abs(cam.FieldOfView - TARGET_FOV) > 0.25) or forceServerSync then
                if scroll then
                    local _, _, fovPlus, fovLbl = findSettingControlRow(scroll, "มุมมองกล้อง", "FOV 45")
                    if fovPlus then
                        for _ = 1, 14 do
                            local curAttr = tonumber(LocalPlayer:GetAttribute("Setting_fov"))
                            local curTxt = fovLbl and fovLbl.Text or ""
                            if curAttr == TARGET_FOV and curTxt == "100°" then
                                break
                            end
                            fireGuiButton(fovPlus)
                            RunService.Heartbeat:Wait()
                        end
                    end
                end
                pcall(function()
                    LocalPlayer:SetAttribute("Setting_fov", TARGET_FOV)
                    LocalPlayer:SetAttribute("SaimaiCameraFov", TARGET_FOV)
                end)
                if menuAction and menuAction:IsA("BindableEvent") then
                    pcall(function() menuAction:Fire("Setting", { id = "fov", value = TARGET_FOV }) end)
                end
                if Workspace.CurrentCamera then
                    pcall(function() Workspace.CurrentCamera.FieldOfView = TARGET_FOV end)
                end
            end

            -- 4) Guarantee server SaveSettings persistence (AllMenu debounces 1s and mobile-mem skips sceneRange)
            local serverState = nil
            if loadSettings and loadSettings:IsA("RemoteFunction") then
                local okL, resL = safeInvoke(loadSettings, 5)
                if okL and type(resL) == "table" then
                    serverState = resL
                end
            end
            if saveSettings and saveSettings:IsA("RemoteEvent") then
                if not serverState or tonumber(serverState.fov) ~= TARGET_FOV or tonumber(serverState.sceneRange) ~= TARGET_SCENE_RANGE then
                    local payload = serverState and table.clone(serverState) or {}
                    payload.fov = TARGET_FOV
                    payload.sceneRange = TARGET_SCENE_RANGE
                    pcall(function() saveSettings:FireServer(payload) end)
                    task.wait(0.25)
                    if loadSettings and loadSettings:IsA("RemoteFunction") then
                        local okL2, resL2 = safeInvoke(loadSettings, 5)
                        if okL2 and type(resL2) == "table" then
                            serverState = resL2
                        end
                    end
                end
            end

            return {
                sceneRange = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")),
                fov = tonumber(LocalPlayer:GetAttribute("Setting_fov")),
                cameraFovAttr = tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov")),
                cameraFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or nil,
                graphicsMode = LocalPlayer:GetAttribute("Setting_graphicsMode"),
                graphicsTier = LocalPlayer:GetAttribute("SaimaiGraphicsTier"),
                serverFov = serverState and serverState.fov or nil,
                serverSceneRange = serverState and serverState.sceneRange or nil,
            }
        end)

        settingsBusy = false
        if not okAll then
            return false, tostring(resultTbl)
        end
        return true, resultTbl
    end

    function K.StartAutoSettings()
        if not settingsHooked then
            settingsHooked = true
            local driftScheduled = false
            local function onDrift()
                if not K.running or K.panicTriggered or settingsBusy then return end
                local cfg = getCfg()
                if cfg.Auto_Settings == false then return end
                local drifted = (tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")) ~= TARGET_SCENE_RANGE)
                    or (tonumber(LocalPlayer:GetAttribute("Setting_fov")) ~= TARGET_FOV)
                    or (tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov")) ~= TARGET_FOV)
                    or (LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS)
                    or (LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS)
                    or (Workspace.CurrentCamera and math.abs(Workspace.CurrentCamera.FieldOfView - TARGET_FOV) > 0.25)
                if not drifted or driftScheduled then return end
                driftScheduled = true
                task.delay(0.35, function()
                    driftScheduled = false
                    if not K.running or K.panicTriggered or settingsBusy then return end
                    if (os.clock() - lastSettingsApplyAt) < 1.2 then
                        task.wait(1.2 - (os.clock() - lastSettingsApplyAt))
                    end
                    if K.running and not K.panicTriggered then
                        pcall(K.ApplyAutoSettings, false)
                    end
                end)
            end

            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_sceneRange"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_fov"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiCameraFov"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_graphicsMode"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiGraphicsTier"):Connect(onDrift))
            addConn(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(onDrift))
        end

        task.spawn(function()
            task.wait(0.2)
            if K.running and not K.panicTriggered then
                pcall(K.ApplyAutoSettings, false)
            end
        end)
    end

    -- Auto Uncrouch
    local uncrouchHooked = false
    local lastUncrouchAt = 0
    local uncrouchBusy = false

    function K.IsPlayerCrouching()
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (ch and hum and hum.Health > 0) then return false end
        if hum.Sit then return false end
        if LocalPlayer:GetAttribute("SaimaiDead") == true or ch:GetAttribute("SaimaiDead") == true then return false end
        if ch:GetAttribute("SaimaiRagdoll") == true then return false end
        if LocalPlayer:GetAttribute("SaimaiBedStart") then return false end

        if ch:GetAttribute("SaimaiStealth") == true then
            return true
        end
        local loco = tostring(ch:GetAttribute("Saimai_LocoAnim") or "")
        if loco:sub(1, 7) == "Stealth" then
            return true
        end
        if hum.FloorMaterial ~= Enum.Material.Air
            and math.abs(hum.WalkSpeed - 5.6) < 0.25
            and ch:GetAttribute("SaimaiAiming") ~= true
            and ch:GetAttribute("SaimaiHealing") ~= true
            and ch:GetAttribute("SaimaiArmoring") ~= true
            and LocalPlayer:GetAttribute("SaimaiUnderwater") ~= true then
            return true
        end
        return false
    end

    function K.UncrouchIfNeeded(force)
        if not K.running or K.panicTriggered then return false, "stopped" end
        local cfg = getCfg()
        if cfg.Auto_Uncrouch == false then return false, "disabled" end
        if not K.IsPlayerCrouching() then return false, "not_crouching" end
        if uncrouchBusy then return false, "busy" end

        local now = os.clock()
        if not force and (now - lastUncrouchAt) < 0.35 then
            return false, "cooldown"
        end
        if LocalPlayer:GetAttribute("SaimaiKeybindCapturing") == true then
            return false, "keybind_capturing"
        end
        if UserInputService:GetFocusedTextBox() ~= nil then
            return false, "textbox_focused"
        end

        uncrouchBusy = true
        lastUncrouchAt = now

        local okSend = pcall(function()
            local vim = game:GetService("VirtualInputManager")
            vim:SendKeyEvent(true, Enum.KeyCode.LeftControl, false, game)
            task.wait(0.03)
            vim:SendKeyEvent(false, Enum.KeyCode.LeftControl, false, game)
        end)

        uncrouchBusy = false
        return okSend, okSend and "toggled" or "vim_failed"
    end

    function K.StartAutoUncrouch()
        if uncrouchHooked then return end
        uncrouchHooked = true

        local function bindCharacter(ch)
            if not ch then return end
            local function checkSoon()
                if K.running and not K.panicTriggered and K.IsPlayerCrouching() then
                    task.spawn(K.UncrouchIfNeeded, false)
                end
            end
            addConn(ch:GetAttributeChangedSignal("SaimaiStealth"):Connect(checkSoon))
            addConn(ch:GetAttributeChangedSignal("Saimai_LocoAnim"):Connect(checkSoon))
            local hum = ch:FindFirstChildOfClass("Humanoid") or ch:WaitForChild("Humanoid", 5)
            if hum then
                addConn(hum:GetPropertyChangedSignal("WalkSpeed"):Connect(checkSoon))
            end
            checkSoon()
        end

        if LocalPlayer.Character then
            bindCharacter(LocalPlayer.Character)
        end
        addConn(LocalPlayer.CharacterAdded:Connect(bindCharacter))

        task.spawn(function()
            while K.running and not K.panicTriggered do
                task.wait(0.25)
                if K.running and not K.panicTriggered and getCfg().Auto_Uncrouch ~= false then
                    if K.IsPlayerCrouching() then
                        pcall(K.UncrouchIfNeeded, false)
                    end
                end
            end
        end)
    end
end

K.StartAutoSettings()
K.StartAutoUncrouch()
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

        local lastPhase = ""
        local lastCycles = -1
        local lastProfit = -1
        local lastHungerInt = -1
        local lastRawErr = nil
        local lastRawTravel = nil
        local lastCasting = nil
        local lastInGame = nil
        local pulseTween = nil

        task.spawn(function()
            while K.running and gui.Parent do
                local phase = tostring(K.state.phase or "IDLE")
                local hunger = math.floor(tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100)
                local cycles = tonumber(K.state.cycles) or 0
                local profit = tonumber(K.state.totalProfit) or 0
                local rawErr = tostring(K.state.lastError or "")
                local rawTravel = tostring(K.state.travelInfo or "")
                local casting = (K.fish.casting == true)
                local inGame = (K.fish.inGame == true)

                if phase ~= lastPhase or hunger ~= lastHungerInt or cycles ~= lastCycles or profit ~= lastProfit
                    or rawErr ~= lastRawErr or rawTravel ~= lastRawTravel or casting ~= lastCasting or inGame ~= lastInGame then
                    lastCycles = cycles
                    lastProfit = profit
                    lastHungerInt = hunger
                    lastRawErr = rawErr
                    lastRawTravel = rawTravel
                    lastCasting = casting
                    lastInGame = inGame

                    local meta = PHASE_META[phase] or PHASE_META.IDLE
                    local detailText = ""
                    if phase == "ERROR" and rawErr ~= "" then
                        detailText = "เกิดข้อผิดพลาด: " .. rawErr
                    else
                        detailText = rawTravel
                    end
                    if detailText == "" then
                        if phase == "FISHING" then
                            if inGame then
                                detailText = "กำลังตกปลาอัตโนมัติ (กำลังเล่นมินิเกมดึงปลา)"
                            elseif casting then
                                detailText = "กำลังเหวี่ยงเบ็ด / รอปลากินเหยื่อ"
                            else
                                detailText = meta.desc
                            end
                        else
                            detailText = meta.desc
                        end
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
-- 4B. Auto Settings (Min Scene Range, FOV 100, Graphics Ultra-Low) & Auto Uncrouch
-- ============================================================================
do
    local TARGET_SCENE_RANGE = 1
    local TARGET_FOV = 100
    local TARGET_GRAPHICS = "Ultra-Low"

    local settingsBusy = false
    local lastSettingsApplyAt = 0
    local settingsHooked = false

    local function fireGuiButton(btn)
        if not (btn and typeof(btn) == "Instance") then return false end
        if type(getconnections) == "function" then
            local okList, conns = pcall(getconnections, btn.Activated)
            if okList and type(conns) == "table" and #conns > 0 then
                local firedAny = false
                for _, conn in ipairs(conns) do
                    if conn.Enabled ~= false then
                        if type(conn.Function) == "function" then
                            local okFn = pcall(conn.Function)
                            if okFn then firedAny = true end
                        elseif type(conn.Fire) == "function" then
                            local okF = pcall(function() conn:Fire() end)
                            if okF then firedAny = true end
                        end
                    end
                end
                if firedAny then return true end
            end
        end
        if type(firesignal) == "function" then
            local okSig = pcall(firesignal, btn.Activated)
            if okSig then return true end
        end
        return false
    end

    local function ensureSettingsPagePopulated()
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        local am = pg and pg:FindFirstChild("AllMenu")
        if not am then return nil end

        local pageSettings = am:FindFirstChild("Page_Settings", true)
        if not pageSettings then return am end

        local frameRoot = pageSettings:FindFirstChild("Frame")
        local scroll = frameRoot and frameRoot:FindFirstChild("ScrollingFrame")
        if scroll then
            local hasScene = scroll:FindFirstChild("SceneDown", true) ~= nil
            if not hasScene then
                local navSettings = am:FindFirstChild("Nav_Settings", true)
                local navHome = am:FindFirstChild("Nav_Home", true)
                local wasPanelVisible = am:FindFirstChild("Panel") and am.Panel.Visible
                if navSettings then fireGuiButton(navSettings) end
                local displayTabBtn = nil
                for _, d in ipairs(pageSettings:GetDescendants()) do
                    if d:IsA("TextLabel") and d.Text == "การแสดงผล" and d.Parent and d.Parent:IsA("TextButton") then
                        displayTabBtn = d.Parent
                        break
                    end
                end
                if displayTabBtn then
                    fireGuiButton(displayTabBtn)
                    RunService.Heartbeat:Wait()
                end
                if not wasPanelVisible and navHome then
                    pcall(fireGuiButton, navHome)
                end
            end
        end
        return am
    end

    local function findSettingControlRow(scroll, titleText, descSubstr)
        if not scroll then return nil end
        for _, child in ipairs(scroll:GetDescendants()) do
            if child:IsA("TextLabel") and (child.Text == titleText or (descSubstr and child.Text:find(descSubstr, 1, true))) then
                local p = child.Parent
                if p and p:IsA("GuiObject") then
                    for _ = 1, 3 do
                        if not p then break end
                        local minusBtn, plusBtn, valLbl = nil, nil, nil
                        for _, sub in ipairs(p:GetDescendants()) do
                            if sub:IsA("TextButton") then
                                if sub.Name == "SceneDown" or sub.Text == "−" or sub.Text == "-" then
                                    minusBtn = sub
                                elseif sub.Name == "SceneUp" or sub.Text == "+" then
                                    plusBtn = sub
                                end
                            elseif sub:IsA("TextLabel") and (sub.Text == "ประหยัด" or sub.Text == "สมดุล" or sub.Text == "สูง" or sub.Text == "สูงสุด" or sub.Text:match("^%d+°$")) then
                                valLbl = sub
                            end
                        end
                        if minusBtn and plusBtn then
                            return p, minusBtn, plusBtn, valLbl
                        end
                        p = p.Parent
                    end
                end
            end
        end
        return nil
    end

    function K.ApplyAutoSettings(forceServerSync)
        if not K.running or K.panicTriggered then return false, "stopped" end
        local cfg = getCfg()
        if cfg.Auto_Settings == false then return false, "disabled" end
        if settingsBusy then return false, "busy" end

        settingsBusy = true
        lastSettingsApplyAt = os.clock()

        local okAll, resultTbl = pcall(function()
            local rainbowRemotes = ReplicatedStorage:FindFirstChild("RainbowRemotes")
            local loadSettings = rainbowRemotes and rainbowRemotes:FindFirstChild("LoadSettings")
            local saveSettings = rainbowRemotes and rainbowRemotes:FindFirstChild("SaveSettings")
            local graphicsPref = rainbowRemotes and rainbowRemotes:FindFirstChild("GraphicsPreference")
            local saimaiUI = ReplicatedStorage:FindFirstChild("SaimaiUI")
            local menuAction = saimaiUI and saimaiUI:FindFirstChild("MenuAction")

            local am = ensureSettingsPagePopulated()
            local pageSettings = am and am:FindFirstChild("Page_Settings", true)
            local frameRoot = pageSettings and pageSettings:FindFirstChild("Frame")
            local scroll = frameRoot and frameRoot:FindFirstChild("ScrollingFrame")

            -- 1) Graphics Quality -> Ultra-Low
            local needGfx = (LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS)
                or (LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS)
            if needGfx or forceServerSync then
                local gq = frameRoot and frameRoot:FindFirstChild("GraphicsQuality")
                local ultraBtn = gq and gq:FindFirstChild("Frame") and gq.Frame:FindFirstChild(TARGET_GRAPHICS)
                if ultraBtn and ultraBtn:IsA("TextButton") then
                    fireGuiButton(ultraBtn)
                end
                if LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS or LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS then
                    pcall(function() LocalPlayer:SetAttribute("SaimaiJoinGraphicsChoice", TARGET_GRAPHICS) end)
                end
                RunService.Heartbeat:Wait()
                if LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS or LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS then
                    pcall(function()
                        LocalPlayer:SetAttribute("Setting_graphicsMode", TARGET_GRAPHICS)
                        LocalPlayer:SetAttribute("SaimaiGraphicsTier", TARGET_GRAPHICS)
                        LocalPlayer:SetAttribute("SaimaiFastMode", true)
                    end)
                end
                if graphicsPref and graphicsPref:IsA("RemoteEvent") then
                    local isMobile = LocalPlayer:GetAttribute("SaimaiMobileMemory") == true
                    pcall(function()
                        graphicsPref:FireServer(isMobile and ("Mobile/" .. TARGET_GRAPHICS) or TARGET_GRAPHICS)
                    end)
                end
            end

            -- 2) Scene Load Distance -> Lowest (1 = "ประหยัด")
            local sceneVal = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange"))
            if sceneVal ~= TARGET_SCENE_RANGE or forceServerSync then
                if scroll then
                    local _, sceneDown, _, sceneLbl = findSettingControlRow(scroll, "ระยะโหลดฉาก", "1 ประหยัด")
                    if sceneDown then
                        for _ = 1, 4 do
                            local curAttr = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange"))
                            local curTxt = sceneLbl and sceneLbl.Text or ""
                            if curAttr == TARGET_SCENE_RANGE and curTxt == "ประหยัด" then
                                break
                            end
                            fireGuiButton(sceneDown)
                            RunService.Heartbeat:Wait()
                        end
                    end
                end
                pcall(function() LocalPlayer:SetAttribute("Setting_sceneRange", TARGET_SCENE_RANGE) end)
                if menuAction and menuAction:IsA("BindableEvent") then
                    pcall(function() menuAction:Fire("Setting", { id = "sceneRange", value = TARGET_SCENE_RANGE }) end)
                end
            end

            -- 3) Camera FOV -> 100
            local cam = Workspace.CurrentCamera
            local fovAttr = tonumber(LocalPlayer:GetAttribute("Setting_fov"))
            local camAttr = tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov"))
            if fovAttr ~= TARGET_FOV or camAttr ~= TARGET_FOV or (cam and math.abs(cam.FieldOfView - TARGET_FOV) > 0.25) or forceServerSync then
                if scroll then
                    local _, _, fovPlus, fovLbl = findSettingControlRow(scroll, "มุมมองกล้อง", "FOV 45")
                    if fovPlus then
                        for _ = 1, 14 do
                            local curAttr = tonumber(LocalPlayer:GetAttribute("Setting_fov"))
                            local curTxt = fovLbl and fovLbl.Text or ""
                            if curAttr == TARGET_FOV and curTxt == "100°" then
                                break
                            end
                            fireGuiButton(fovPlus)
                            RunService.Heartbeat:Wait()
                        end
                    end
                end
                pcall(function()
                    LocalPlayer:SetAttribute("Setting_fov", TARGET_FOV)
                    LocalPlayer:SetAttribute("SaimaiCameraFov", TARGET_FOV)
                end)
                if menuAction and menuAction:IsA("BindableEvent") then
                    pcall(function() menuAction:Fire("Setting", { id = "fov", value = TARGET_FOV }) end)
                end
                if Workspace.CurrentCamera then
                    pcall(function() Workspace.CurrentCamera.FieldOfView = TARGET_FOV end)
                end
            end

            -- 4) Guarantee server SaveSettings persistence (AllMenu debounces 1s and mobile-mem skips sceneRange)
            local serverState = nil
            if loadSettings and loadSettings:IsA("RemoteFunction") then
                local okL, resL = safeInvoke(loadSettings, 5)
                if okL and type(resL) == "table" then
                    serverState = resL
                end
            end
            if saveSettings and saveSettings:IsA("RemoteEvent") then
                if not serverState or tonumber(serverState.fov) ~= TARGET_FOV or tonumber(serverState.sceneRange) ~= TARGET_SCENE_RANGE then
                    local payload = serverState and table.clone(serverState) or {}
                    payload.fov = TARGET_FOV
                    payload.sceneRange = TARGET_SCENE_RANGE
                    pcall(function() saveSettings:FireServer(payload) end)
                    task.wait(0.25)
                    if loadSettings and loadSettings:IsA("RemoteFunction") then
                        local okL2, resL2 = safeInvoke(loadSettings, 5)
                        if okL2 and type(resL2) == "table" then
                            serverState = resL2
                        end
                    end
                end
            end

            return {
                sceneRange = tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")),
                fov = tonumber(LocalPlayer:GetAttribute("Setting_fov")),
                cameraFovAttr = tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov")),
                cameraFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or nil,
                graphicsMode = LocalPlayer:GetAttribute("Setting_graphicsMode"),
                graphicsTier = LocalPlayer:GetAttribute("SaimaiGraphicsTier"),
                serverFov = serverState and serverState.fov or nil,
                serverSceneRange = serverState and serverState.sceneRange or nil,
            }
        end)

        settingsBusy = false
        if not okAll then
            return false, tostring(resultTbl)
        end
        return true, resultTbl
    end

    function K.StartAutoSettings()
        if not settingsHooked then
            settingsHooked = true
            local driftScheduled = false
            local function onDrift()
                if not K.running or K.panicTriggered or settingsBusy then return end
                local cfg = getCfg()
                if cfg.Auto_Settings == false then return end
                local drifted = (tonumber(LocalPlayer:GetAttribute("Setting_sceneRange")) ~= TARGET_SCENE_RANGE)
                    or (tonumber(LocalPlayer:GetAttribute("Setting_fov")) ~= TARGET_FOV)
                    or (tonumber(LocalPlayer:GetAttribute("SaimaiCameraFov")) ~= TARGET_FOV)
                    or (LocalPlayer:GetAttribute("SaimaiGraphicsTier") ~= TARGET_GRAPHICS)
                    or (LocalPlayer:GetAttribute("Setting_graphicsMode") ~= TARGET_GRAPHICS)
                    or (Workspace.CurrentCamera and math.abs(Workspace.CurrentCamera.FieldOfView - TARGET_FOV) > 0.25)
                if not drifted or driftScheduled then return end
                driftScheduled = true
                task.delay(0.35, function()
                    driftScheduled = false
                    if not K.running or K.panicTriggered or settingsBusy then return end
                    if (os.clock() - lastSettingsApplyAt) < 1.2 then
                        task.wait(1.2 - (os.clock() - lastSettingsApplyAt))
                    end
                    if K.running and not K.panicTriggered then
                        pcall(K.ApplyAutoSettings, false)
                    end
                end)
            end

            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_sceneRange"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_fov"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiCameraFov"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("Setting_graphicsMode"):Connect(onDrift))
            addConn(LocalPlayer:GetAttributeChangedSignal("SaimaiGraphicsTier"):Connect(onDrift))
            addConn(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(onDrift))
        end

        task.spawn(function()
            task.wait(0.2)
            if K.running and not K.panicTriggered then
                pcall(K.ApplyAutoSettings, false)
            end
        end)
    end

    -- Auto Uncrouch
    local uncrouchHooked = false
    local lastUncrouchAt = 0
    local uncrouchBusy = false

    function K.IsPlayerCrouching()
        local ch = LocalPlayer.Character
        local hum = ch and ch:FindFirstChildOfClass("Humanoid")
        if not (ch and hum and hum.Health > 0) then return false end
        if hum.Sit then return false end
        if LocalPlayer:GetAttribute("SaimaiDead") == true or ch:GetAttribute("SaimaiDead") == true then return false end
        if ch:GetAttribute("SaimaiRagdoll") == true then return false end
        if LocalPlayer:GetAttribute("SaimaiBedStart") then return false end

        if ch:GetAttribute("SaimaiStealth") == true then
            return true
        end
        local loco = tostring(ch:GetAttribute("Saimai_LocoAnim") or "")
        if loco:sub(1, 7) == "Stealth" then
            return true
        end
        if hum.FloorMaterial ~= Enum.Material.Air
            and math.abs(hum.WalkSpeed - 5.6) < 0.25
            and ch:GetAttribute("SaimaiAiming") ~= true
            and ch:GetAttribute("SaimaiHealing") ~= true
            and ch:GetAttribute("SaimaiArmoring") ~= true
            and LocalPlayer:GetAttribute("SaimaiUnderwater") ~= true then
            return true
        end
        return false
    end

    function K.UncrouchIfNeeded(force)
        if not K.running or K.panicTriggered then return false, "stopped" end
        local cfg = getCfg()
        if cfg.Auto_Uncrouch == false then return false, "disabled" end
        if not K.IsPlayerCrouching() then return false, "not_crouching" end
        if uncrouchBusy then return false, "busy" end

        local now = os.clock()
        if not force and (now - lastUncrouchAt) < 0.35 then
            return false, "cooldown"
        end
        if LocalPlayer:GetAttribute("SaimaiKeybindCapturing") == true then
            return false, "keybind_capturing"
        end
        if UserInputService:GetFocusedTextBox() ~= nil then
            return false, "textbox_focused"
        end

        uncrouchBusy = true
        lastUncrouchAt = now

        local okSend = pcall(function()
            local vim = game:GetService("VirtualInputManager")
            vim:SendKeyEvent(true, Enum.KeyCode.LeftControl, false, game)
            task.wait(0.03)
            vim:SendKeyEvent(false, Enum.KeyCode.LeftControl, false, game)
        end)

        uncrouchBusy = false
        return okSend, okSend and "toggled" or "vim_failed"
    end

    function K.StartAutoUncrouch()
        if uncrouchHooked then return end
        uncrouchHooked = true

        local function bindCharacter(ch)
            if not ch then return end
            local function checkSoon()
                if K.running and not K.panicTriggered and K.IsPlayerCrouching() then
                    task.spawn(K.UncrouchIfNeeded, false)
                end
            end
            addConn(ch:GetAttributeChangedSignal("SaimaiStealth"):Connect(checkSoon))
            addConn(ch:GetAttributeChangedSignal("Saimai_LocoAnim"):Connect(checkSoon))
            local hum = ch:FindFirstChildOfClass("Humanoid") or ch:WaitForChild("Humanoid", 5)
            if hum then
                addConn(hum:GetPropertyChangedSignal("WalkSpeed"):Connect(checkSoon))
            end
            checkSoon()
        end

        if LocalPlayer.Character then
            bindCharacter(LocalPlayer.Character)
        end
        addConn(LocalPlayer.CharacterAdded:Connect(bindCharacter))

        task.spawn(function()
            while K.running and not K.panicTriggered do
                task.wait(0.25)
                if K.running and not K.panicTriggered and getCfg().Auto_Uncrouch ~= false then
                    if K.IsPlayerCrouching() then
                        pcall(K.UncrouchIfNeeded, false)
                    end
                end
            end
        end)
    end
end

K.StartAutoSettings()
K.StartAutoUncrouch()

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
function RemoteGate.bumpCooldown(key, extraSec)
    if not key then return end
    local untilAt = os.clock() + math.max(0.05, tonumber(extraSec) or 0.5)
    local prev = RemoteGate.blockedUntil[key] or 0
    if untilAt > prev then
        RemoteGate.blockedUntil[key] = untilAt
    end
end

function RemoteGate.waitCooldown(key, minGap, reqEnabled)
    local gap = tonumber(minGap) or 0.25
    local now = os.clock()
    local target = math.max((RemoteGate.lastAt[key] or 0) + gap, RemoteGate.blockedUntil[key] or 0)
    local rem = target - now
    if rem > 0 then
        if not sleepCancelable(rem, reqEnabled) then
            return false
        end
    end
    RemoteGate.lastAt[key] = os.clock()
    return true
end

function K.IsRateLimitedResult(val)
    local msg = nil
    if type(val) == "table" then
        msg = val.msg or val.error or val.reason
    elseif type(val) == "string" then
        msg = val
    end
    if type(msg) ~= "string" or msg == "" then
        return false
    end
    local lower = msg:lower()
    return msg:find("ช้าลง", 1, true) ~= nil
        or msg:find("เร็วเกิน", 1, true) ~= nil
        or lower:find("rate_limit", 1, true) ~= nil
        or lower:find("cooldown", 1, true) ~= nil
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
    local attrVal = LocalPlayer:GetAttribute("SaimaiBagItem_" .. tostring(id))
    if type(attrVal) == "number" then
        return attrVal
    end
    local pd = LocalPlayer:FindFirstChild("PlayerData")
    local v = pd and pd:FindFirstChild(tostring(id))
    if v and v:IsA("ValueBase") then
        return tonumber(v.Value) or 0
    end
    return 0
end

function K.GetLimit(id)
    if id == "Carrot" then
        return (GardenRules and tonumber(GardenRules.bag)) or 25
    end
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

K.state.noMoneyCooldowns = K.state.noMoneyCooldowns or {}

-- Both cash and direct bank transfer work at shops/vending (no ATM needed, single-account check)
function K.GetPayableMoney(forceRefreshBank)
    local cash = K.GetCash()
    local bank = K.GetBank(forceRefreshBank)
    return math.max(cash, bank), cash, bank, (cash + bank)
end

function K.MarkNoMoneyCooldown(key, durationSec, needCost)
    if not key then return end
    K.state.noMoneyCooldowns[key] = {
        untilAt = os.clock() + math.max(2, tonumber(durationSec) or 15),
        needCost = math.max(1, tonumber(needCost) or 1),
    }
end

function K.ClearNoMoneyCooldown(key)
    if key and K.state.noMoneyCooldowns then
        K.state.noMoneyCooldowns[key] = nil
    end
end

function K.IsNoMoneyCooledDown(key, needCost, forceRefreshBank)
    local entry = key and K.state.noMoneyCooldowns and K.state.noMoneyCooldowns[key]
    local req = math.max(1, tonumber(needCost) or (entry and entry.needCost) or 1)
    local payable = K.GetPayableMoney(forceRefreshBank == true)
    if payable >= req then
        if entry then K.state.noMoneyCooldowns[key] = nil end
        return false, payable, req
    end
    if entry and os.clock() < (entry.untilAt or 0) then
        return true, payable, req
    end
    return false, payable, req
end

function K.GetRequiredSupplyReserve()
    local reserve = 0
    if K.CountItem("RodLv1") < 1 then
        reserve = reserve + 500
    end
    local baitCount = K.CountItem("Balt")
    if baitCount < 15 then
        reserve = reserve + ((15 - baitCount) * 20)
    end
    local cokeCount = K.CountItem("Coke")
    if cokeCount <= 5 then
        reserve = reserve + (math.max(1, 10 - cokeCount) * 100)
    end
    if K.CountItem("CarRepairKit") < 1 then
        reserve = reserve + 1200
    end
    local knownFuelPrice = tonumber(K.state.fuelCanKnownPrice) or 0
    if knownFuelPrice > 0 and K.CountItem("CarFuelCan") < 1 then
        reserve = reserve + knownFuelPrice
    end
    if _duckEnv.DuckX_CONFIG.Auto_Carrot == true and GardenRules ~= nil then
        if K.CountItem("GardenCan") < 1 then
            reserve = reserve + 500
        end
        local seedCount = K.CountItem("CarrotSeed")
        if seedCount < 6 then
            reserve = reserve + ((6 - seedCount) * 60)
        end
        local fertCount = K.CountItem("GardenFertilizer")
        if fertCount < 6 then
            reserve = reserve + ((6 - fertCount) * 80)
        end
    end
    return reserve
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
    local interval = math.max(0.05, tonumber(opts.interval) or 0.6)
    local reqEnabled = (opts.requireEnabled ~= false)
    local reqAlive = (opts.requireAlive ~= false)
    local maxAttempts = opts.untilGoal and nil or tonumber(opts.maxAttempts)
    local maxInterval = tonumber(opts.maxInterval) or math.max(interval * 2.5, 1.5)
    local progressive = (opts.progressive ~= false)
    local escalateEvery = math.max(1, math.floor(tonumber(opts.escalateEvery) or 3))
    local verifyGoalFn = type(opts.verifyGoal) == "function" and opts.verifyGoal or nil
    local verifyFn = type(opts.verify) == "function" and opts.verify or verifyGoalFn
    local recoverFn = type(opts.recover) == "function" and opts.recover or nil
    local gateKey = opts.gateKey
    local rateLimitWait = tonumber(opts.rateLimitWait) or 0.95

    -- Instant zero-cost exit if goal is already verified before starting
    if verifyGoalFn then
        local preOk, preRes = verifyGoalFn()
        if preOk then
            if opts.clearError ~= false then K.state.lastError = "" end
            K.state.lastProgressAt = os.clock()
            return true, preRes ~= nil and preRes or "already_met"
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
        if gateKey then
            if not RemoteGate.waitCooldown(gateKey, interval, reqEnabled) then
                return false, "disabled"
            end
        end

        local ok, res = opts.action(attempt)
        local verified, reason = false, nil
        if verifyFn then
            verified, reason = verifyFn(ok, res, attempt)
        end
        if not verified and verifyGoalFn and verifyFn ~= verifyGoalFn then
            local gOk = verifyGoalFn()
            if gOk then
                verified = true
            end
        end
        if verified then
            if opts.clearError ~= false then K.state.lastError = "" end
            K.state.lastProgressAt = os.clock()
            return true, res
        end

        if reason == "fatal" or reason == "insufficient_funds" or reason == "disabled" or reason == "dead" or reason == "stopped" then
            if reason == "fatal" or reason == "insufficient_funds" then
                K.state.lastError = tostring((type(res) == "table" and res.msg) or res or reason)
            end
            return false, (res ~= nil and res) or reason
        end
        if maxAttempts and attempt >= maxAttempts then
            return false, reason or res or "max_attempts"
        end

        local isRateLimited = K.IsRateLimitedResult(res) or K.IsRateLimitedResult(reason)
        if isRateLimited then
            RemoteGate.bumpCooldown(gateKey or opts.name or "retry", rateLimitWait)
        end

        if recoverFn and (attempt % escalateEvery) == 0 then
            pcall(recoverFn, attempt, reason, res)
            if verifyGoalFn and verifyGoalFn() then
                if opts.clearError ~= false then K.state.lastError = "" end
                K.state.lastProgressAt = os.clock()
                return true, "recovered"
            end
        end

        if (attempt >= 2) and not opts.silentError then
            K.state.lastError = tostring(reason or ((opts.name or "action") .. " retry #" .. tostring(attempt)))
        end

        local waitSec = interval
        if progressive and attempt >= 2 then
            waitSec = math.min(maxInterval, interval * math.min(2.5, 1 + (attempt - 1) * 0.25))
        end
        if isRateLimited then
            waitSec = math.max(waitSec, rateLimitWait)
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

    local function isPosBlockedByVehicle(pos, veh, padXZ)
        local cf, sz = getVehicleRefBox(veh)
        if not (cf and sz) then return false end
        local pad = tonumber(padXZ) or 0.25
        local rel = cf:PointToObjectSpace(pos)
        local half = sz * 0.5
        if math.abs(rel.X) <= (half.X + pad) and math.abs(rel.Z) <= (half.Z + pad) then
            local botY = cf.Position.Y - half.Y
            local topY = cf.Position.Y + half.Y
            if pos.Y >= (botY - 5.5) and pos.Y <= (topY + 1.5) then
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
            local overhead = raycastVehicleOverhead(pos, vehList)
            if overhead then return overhead end
            local strictPad = math.min(-0.35, tonumber(padXZ) or -0.35)
            for _, v in ipairs(vehList) do
                if isPosBlockedByVehicle(pos, v, strictPad) then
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

        local strictOnly = (type(opts) == "table" and opts.strictInteriorOnly == true)
        local blkVeh = K.FindVehicleAboveOrBlocking(hrp.Position, strictOnly and -0.35 or 0.25, preferredVeh, strictOnly)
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

        -- Never transfer while AutoAvatar, Vending, Repair, or Vehicle purchase is actively holding/using funds
        if K.IsAutoAvatarRunning()
            or Mutex.physOwner == "AutoAvatar"
            or Mutex.physOwner == "Vending"
            or Mutex.physOwner == "Vehicle"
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

            local supplyReserve = K.GetRequiredSupplyReserve and K.GetRequiredSupplyReserve() or 0
            local effectiveKeep = math.max(tCfg.minKeep, supplyReserve)
            if bank < math.max(tCfg.threshold, effectiveKeep) or bank <= effectiveKeep then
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
            local keepInBank = math.max(tCfg.minKeep, K.GetRequiredSupplyReserve and K.GetRequiredSupplyReserve() or 0)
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

        local reqCost = tonumber(minCost) or 1
        if reqCost > 0 then
            local payablePre = K.GetPayableMoney(false)
            if payablePre < reqCost then
                payablePre = K.GetPayableMoney(true)
            end
            if payablePre < reqCost then
                return false, "insufficient_funds", payablePre, nil
            end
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

        local cash = (lastOpenState.at > 0 and lastOpenState.cash) or K.GetCash()
        local bank = (lastOpenState.at > 0 and lastOpenState.bank) or K.GetBank(true)
        local receipt = (lastOpenState.at > 0) and lastOpenState.receipt or nil

        if not receipt or receipt == "" then
            RemoteGate.waitCooldown("vendingReq", 0.55)
            local okSt, vSt = safeInvoke(VendingReq, 6, "state")
            RemoteGate.lastAt["vendingReq"] = os.clock()
            if okSt and type(vSt) == "table" then
                if type(vSt.cash) == "number" then cash = vSt.cash end
                if type(vSt.bank) == "number" then bank = vSt.bank; K.SetCachedBank(vSt.bank) end
                if type(vSt.receipt) == "string" then receipt = vSt.receipt end
            end
        end
        if not receipt or receipt == "" then
            return false, "vending_receipt_failed"
        end

        local req = reqCost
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
            if K.IsRateLimitedResult(resBuy) and buyTry < 3 then
                RemoteGate.bumpCooldown("vendingReq", 0.95)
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
    local walkPathOrder = {}
    local MAX_WALK_CACHE = 24
    local WALK_CACHE_TTL = 6.0

    local function cloneWaypointList(list)
        local out = table.create(#list)
        for i = 1, #list do
            out[i] = list[i]
        end
        return out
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
        local allowShore = (type(opts) == "table" and opts.allowShore == true)
        local isFishingWalk = (type(opts) == "table" and opts.isFishing == true)
        local isGardenWalk = (type(opts) == "table" and opts.isGarden == true)
        local isDirectWalk = isFishingWalk or isGardenWalk

        local function isUnderOverhead(pos, maxDist)
            local upHit = Workspace:Raycast(pos + Vector3.new(0, 2.0, 0), Vector3.new(0, maxDist or 18.0, 0), obsParams)
            return upHit ~= nil
        end

        local function isNearBridgeUnder(pos)
            if isUnderOverhead(pos, 16.0) then return true end
            for _, off in ipairs({ Vector3.new(3.5, 0, 0), Vector3.new(-3.5, 0, 0), Vector3.new(0, 0, 3.5), Vector3.new(0, 0, -3.5) }) do
                if isUnderOverhead(pos + off, 16.0) then return true end
            end
            return false
        end

        local function snapToDryOffset(pos)
            local gDirect = Workspace:Raycast(pos + Vector3.new(0, 5.0, 0), Vector3.new(0, -12.0, 0), groundParams)
            if gDirect and gDirect.Material ~= Enum.Material.Water and gDirect.Normal.Y >= 0.55 and math.abs((gDirect.Position.Y + 3) - pos.Y) <= 5.5 then
                local candDirect = gDirect.Position + Vector3.new(0, 3.0, 0)
                local blkDirect = Workspace:Spherecast(candDirect + Vector3.new(0, 0.5, 0), 0.75, Vector3.new(0, 1.5, 0), obsParams)
                if not blkDirect then
                    return { candDirect }
                end
            end

            local cands = { pos }
            local seen = {}
            local function addCand(v)
                local key = string.format("%d_%d", math.floor(v.X / 2), math.floor(v.Z / 2))
                if not seen[key] then
                    seen[key] = true
                    table.insert(cands, v)
                end
            end
            addCand(pos)
            for _, rad in ipairs({ 3.5, 6.5 }) do
                for a = 0, 7 do
                    local th = (a / 8) * math.pi * 2
                    local probe = pos + Vector3.new(math.cos(th) * rad, 0, math.sin(th) * rad)
                    local h = Workspace:Raycast(probe + Vector3.new(0, 5.0, 0), Vector3.new(0, -12.0, 0), groundParams)
                    if h and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.55 and math.abs((h.Position.Y + 3) - pos.Y) <= 5.5 then
                        local cand = h.Position + Vector3.new(0, 3.0, 0)
                        local blk = Workspace:Spherecast(cand + Vector3.new(0, 0.5, 0), 0.75, Vector3.new(0, 1.5, 0), obsParams)
                        if not blk then
                            addCand(cand)
                        end
                    end
                end
            end
            return cands
        end

        local function isSegmentSafeAndClear(pA, pB)
            local diffXZ = Vector3.new(pB.X - pA.X, 0, pB.Z - pA.Z)
            local distXZ = diffXZ.Magnitude
            if distXZ < 0.5 then return true end
            if distXZ > 60 or math.abs(pB.Y - pA.Y) > 3.2 then return false end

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
                if isFishingWalk and (not isUnderOverhead(pA, 16.0)) and gHit.Position.Y < (targetPos.Y - 3.5) and isNearBridgeUnder(gHit.Position + Vector3.new(0, 3.0, 0)) then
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
                -- Strongly penalize going under bridges so fishing walks detour around the bridge instead
                if isFishingWalk and (not isUnderOverhead(hrp.Position, 16.0)) and b.Y < (goalGroundY - 2.0) and isNearBridgeUnder(b) then
                    penalty = penalty + 260
                elseif (goalGroundY - b.Y) > 4.5 and isUnderOverhead(b, 14.0) then
                    penalty = penalty + 180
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

        local function computeWaypoints(allowCache)
            local inWaterNow = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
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

            local qKey = nil
            if not inWaterNow then
                local curP = hrp.Position
                qKey = string.format("%d,%d,%d>%d,%d,%d|%s",
                    math.floor(curP.X / 4), math.floor(curP.Y / 4), math.floor(curP.Z / 4),
                    math.floor(targetPos.X / 4), math.floor(targetPos.Y / 4), math.floor(targetPos.Z / 4),
                    isFishingWalk and "F" or "N")
                if allowCache then
                    local cached = walkPathCache[qKey]
                    if cached and (os.clock() - cached.at) <= WALK_CACHE_TTL then
                        waypoints = trimBehindPrefix(cloneWaypointList(cached.wps))
                        segIdx = 1
                        hasValidPath = true
                        return true
                    end
                end
            end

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
            local startCands = inWaterNow and { hrp.Position } or snapToDryOffset(hrp.Position)
            local goalCands = snapToDryOffset(targetPos)

            local bestOverall, bestOverallScore = nil, math.huge
            for _, opts in ipairs(optsList) do
                local bestRaw, bestScore = nil, math.huge
                local foundCount = 0
                for si = 1, math.min(#startCands, 6) do
                    for gi = 1, math.min(#goalCands, 4) do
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
                                if sc < 800 then break end
                            end
                        end
                    end
                    if bestRaw and bestScore < 800 then break end
                end
                if bestRaw and bestScore < bestOverallScore then
                    bestOverall = bestRaw
                    bestOverallScore = bestScore
                end
                if bestRaw and bestScore < 800 then
                    local smoothed = smoothWaypoints(bestRaw)
                    if qKey then
                        if not walkPathCache[qKey] then
                            if #walkPathOrder >= MAX_WALK_CACHE then
                                local oldest = table.remove(walkPathOrder, 1)
                                if oldest then walkPathCache[oldest] = nil end
                            end
                            table.insert(walkPathOrder, qKey)
                        end
                        walkPathCache[qKey] = { at = os.clock(), wps = cloneWaypointList(smoothed) }
                    end
                    waypoints = trimBehindPrefix(smoothed)
                    segIdx = 1
                    hasValidPath = true
                    return true
                end
            end
            if not inWaterNow and (isUnderOverhead(hrp.Position, 12.0) or math.abs(hrp.Position.Y - targetPos.Y) > 4.5 or bestOverallScore >= 800) then
                local escPath = findBridgeEscapePath(hrp.Position, targetPos, optsList)
                if escPath and #escPath >= 2 then
                    waypoints = trimBehindPrefix(smoothWaypoints(escPath))
                    segIdx = 1
                    hasValidPath = true
                    return true
                end
            end
            if bestOverall and bestOverallScore < 1000 then
                waypoints = trimBehindPrefix(smoothWaypoints(bestOverall))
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
                    if checkBridgeUnder and gHit.Position.Y < (targetPos.Y - 3.5) and isNearBridgeUnder(gHit.Position + Vector3.new(0, 3.0, 0)) then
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

        if hum.SeatPart ~= nil and K.CleanExitAndResetControls then
            K.CleanExitAndResetControls(hum.SeatPart:FindFirstAncestorOfClass("Model"), hum)
        end
        if K.UnstickFromUnderVehicle then
            K.UnstickFromUnderVehicle(nil, { requireEnabled = true, strictInteriorOnly = true })
            refreshLosFilter()
        end
        computeWaypoints(true)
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
                                    if K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and not arrived and combatRemote and combatRemote.Parent then
                                        pcall(function() combatRemote:FireServer("slide", { dir = slideDir }) end)
                                    end
                                end)
                            else
                                pcall(function() combatRemote:FireServer("slide", { dir = slideDir }) end)
                                if combo == "slide_then_hop" then
                                    task.delay(0.95 + math.random() * 0.25, function()
                                        if K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and not arrived and hum and hum.Parent and isHeadingClear(hrp.Position, slideDir, 6.0, true) then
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

        -- Drive movement on RenderStepped when focused; Heartbeat acts strictly as minimized fallback (zero duplicate per-frame calls)
        local lastRenderDriveAt = 0
        local function driveMoveFromRender()
            if not arrived and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum and hum.Parent and activeMoveDir.Magnitude > 0.05 then
                lastRenderDriveAt = os.clock()
                pcall(function() hum:Move(activeMoveDir, false) end)
            end
        end
        local function driveMoveFromHeartbeat()
            if (os.clock() - lastRenderDriveAt) < 0.04 then return end
            if not arrived and K.state.enabled and K.running and not K.panicTriggered and K.IsAlive() and hum and hum.Parent and activeMoveDir.Magnitude > 0.05 then
                pcall(function() hum:Move(activeMoveDir, false) end)
            end
        end
        RunService:BindToRenderStep(bindName, Enum.RenderPriority.Input.Value + 5, driveMoveFromRender)
        local hbMoveConn = RunService.Heartbeat:Connect(driveMoveFromHeartbeat)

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
        local lastPathObsCheckAt = 0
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
                            refreshLosFilter()
                            computeWaypoints()
                        end
                        activeMoveDir = blendMoveDir(mv, dt, true)
                        return
                    end
                end
                local checkDist = math.min(lookDiff.Magnitude, 3.2)
                local shouldCheckHeading = (not hasValidPath) or (not sameLayerGoal) or (totalDist <= 8.0) or ((nowClock - lastPathObsCheckAt) >= 0.06)
                if shouldCheckHeading then
                    lastPathObsCheckAt = nowClock
                    if not isHeadingClear(curPos, mv, checkDist, not hasValidPath) then
                        mv = computeSteeredDir(curPos, desiredDir, math.min(lookDiff.Magnitude, totalDist), hasValidPath)
                        if (not hasValidPath) and (nowClock - recomputeAt) > 1.2 then
                            recomputeAt = nowClock
                            refreshLosFilter()
                            computeWaypoints(false)
                        end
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
        local progressAnchorPos = hrp.Position
        local progressAnchorAt = os.clock()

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

            local nowStuckCheck = os.clock()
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

    RoadRouter.pathCache = RoadRouter.pathCache or {}
    RoadRouter.pathCacheOrder = RoadRouter.pathCacheOrder or {}
    local MAX_ROUTER_CACHE = 32

    local function cloneVec3Array(arr)
        local copy = table.create(#arr)
        for i = 1, #arr do
            copy[i] = arr[i]
        end
        return copy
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
        local cachedPath = RoadRouter.pathCache[cacheKey]
        if cachedPath then
            return cloneVec3Array(cachedPath)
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
                    if exp % 3500 == 0 then task.wait() end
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
        if not RoadRouter.pathCache[cacheKey] then
            if #RoadRouter.pathCacheOrder >= MAX_ROUTER_CACHE then
                local oldestKey = table.remove(RoadRouter.pathCacheOrder, 1)
                if oldestKey then RoadRouter.pathCache[oldestKey] = nil end
            end
            table.insert(RoadRouter.pathCacheOrder, cacheKey)
        end
        RoadRouter.pathCache[cacheKey] = cloneVec3Array(pruned)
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
            if child.Name == vehName and (child ~= oldVeh or not K.IsVehicleInWater(child)) then
                spawnedSignalVeh = child
            end
        end)
        pcall(function() VehicleGarageAction:FireServer("spawn_selected", entry.spawnId, nil, session) end)
        task.defer(closeGarageMenu, gui)

        local deadline = os.clock() + 5.5
        local readyVeh = nil
        while os.clock() < deadline and K.state.enabled and K.running and not K.panicTriggered do
            local veh = spawnedSignalVeh or Workspace:FindFirstChild(vehName)
            if veh and (veh ~= oldVeh or not K.IsVehicleInWater(veh)) then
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
                    local slotAttr = tostring(existing:GetAttribute("SpawnId") or existing:GetAttribute("Slot") or "")
                    existingMatches = (preferredNames[modelAttr] == true or preferredNames[slotAttr] == true)
                end
                local hrpSpawn = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local maxExistDist = tonumber(opts.maxExistingDist) or 120
                local existingNear = existing and hrpSpawn and ((hrpSpawn.Position - existing:GetPivot().Position).Magnitude <= maxExistDist)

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
                        pcall(function() VehicleGarageAction:FireServer("store", storeNear) end)
                        local despawnWait = os.clock() + 1.0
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

                local vehG, stG = trySpawnFromSource("garage")
                if vehG then
                    spawnedVeh = vehG
                    return true, vehG
                elseif stG == "disabled" then
                    return false, "disabled"
                end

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
        if K.CountItem("CarRepairKit") > 0 then return true, "owned" end
        local cooled, payable = K.IsNoMoneyCooledDown("RepairKit", 1200, true)
        if cooled or payable < 1200 then
            K.MarkNoMoneyCooldown("RepairKit", 20, 1200)
            return false, "insufficient_funds"
        end
        return K.RetryUntil({
            name = "BuyRepairKit",
            interval = 0.55,
            maxAttempts = 6,
            escalateEvery = 2,
            verifyGoal = function() return K.CountItem("CarRepairKit") > 0 end,
            recover = function()
                K.CloseVendingUI()
            end,
            action = function()
                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(1200)
                if not okOpen then
                    K.CloseVendingUI()
                    if accountOrErr == "insufficient_funds" then
                        return false, "insufficient_funds"
                    end
                    return false, "open_failed:" .. tostring(accountOrErr)
                end
                if (tonumber(balance) or 0) < 1200 then
                    K.CloseVendingUI()
                    return false, "insufficient_funds"
                end
                local okBuy, resBuy = K.VendingBuyCart({ { id = "CarRepairKit", qty = 1 } }, accountOrErr, receipt)
                K.CloseVendingUI()
                if (okBuy and type(resBuy) == "table" and resBuy.ok == true) or K.CountItem("CarRepairKit") > 0 then
                    K.ClearNoMoneyCooldown("RepairKit")
                    return true, "bought"
                end
                return false, tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "buy_failed")
            end,
            verify = function(ok, res)
                if K.CountItem("CarRepairKit") > 0 or ok then return true end
                if res == "insufficient_funds" then
                    K.MarkNoMoneyCooldown("RepairKit", 20, 1200)
                    return false, "insufficient_funds"
                end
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
        local maxLimit = K.GetLimit("CarFuelCan") or 5
        local wantCount = math.min(maxLimit, math.max(1, tonumber(targetCount) or 1))
        if K.CountItem("CarFuelCan") >= wantCount then return true, "owned" end
        if not (SaimaiFuelCanBuy and SaimaiFuelCanBuy:IsA("RemoteFunction")) then
            K.state.lastError = "ไม่พบ SaimaiFuelCanBuy"
            return false, "no_fuel_remote"
        end

        local minFuelCost = tonumber(K.state.fuelCanKnownPrice) or 1
        local cooledFuel, payableFuel = K.IsNoMoneyCooledDown("FuelCan", minFuelCost, true)
        if cooledFuel or payableFuel < minFuelCost then
            K.MarkNoMoneyCooldown("FuelCan", 25, minFuelCost)
            return false, "insufficient_funds"
        end

        local fuelPos = findNearestFuelStationPos(refPos)
        K.state.travelInfo = "กำลังวาปไปซื้อถังน้ำมันที่ปั๊ม..."
        if not K.SafeTP(fuelPos, { requireEnabled = true, exactPos = true, arriveRadius = 3.5 }) or not K.state.enabled then
            return false, "tp_failed"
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

        local boughtAny = false
        local okFuel, errFuel = K.RetryUntil({
            name = "BuyFuelCan",
            gateKey = "FuelCanBuy",
            interval = 0.28,
            rateLimitWait = 0.85,
            maxAttempts = wantCount + 6,
            escalateEvery = 2,
            verifyGoal = function() return K.CountItem("CarFuelCan") >= wantCount end,
            recover = function()
                cachedFuelStations = nil
                if not moveIntoExactFuelBay() then
                    local fallbackBay = findNearestFuelStationPos(LocalPlayer.Character and LocalPlayer.Character:GetPivot().Position or refPos)
                    K.SafeTP(fallbackBay, { requireEnabled = true, exactPos = true, arriveRadius = 2.5 })
                end
            end,
            action = function()
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(nil, { requireEnabled = true }) end
                local okCall, res = safeInvoke(SaimaiFuelCanBuy, 6, "buy")
                if okCall and type(res) == "table" and res.ok == true then
                    boughtAny = true
                    K.ClearNoMoneyCooldown("FuelCan")
                    if type(res.bank) == "number" then K.SetCachedBank(res.bank) end
                    return K.CountItem("CarFuelCan") >= wantCount, "bought"
                end
                local msg = (type(res) == "table" and tostring(res.msg or "")) or tostring(res or "")
                if msg:find("ช่องเติมน้ำมัน", 1, true) then
                    cachedFuelStations = nil
                    moveIntoExactFuelBay()
                    return false, msg
                elseif msg:find("เงิน", 1, true) then
                    local rawNum = msg:gsub(",", ""):match("(%d+)")
                    local parsedPrice = tonumber(rawNum)
                    local curPayable = K.GetPayableMoney(false)
                    local learned = math.max(tonumber(K.state.fuelCanKnownPrice) or 0, parsedPrice or (curPayable + 1), 100)
                    K.state.fuelCanKnownPrice = learned
                    K.MarkNoMoneyCooldown("FuelCan", 25, learned)
                    return false, "insufficient_funds"
                elseif msg:find("เต็ม", 1, true) or msg:find("สูงสุด", 1, true) or msg:find("รับเพิ่มได้ 0", 1, true) then
                    return false, "fatal_fuel:" .. msg
                end
                return false, msg ~= "" and msg or "buy_fuel_retry"
            end,
            verify = function(ok, res)
                if K.CountItem("CarFuelCan") >= wantCount or ok then return true end
                if res == "insufficient_funds" then return false, "insufficient_funds" end
                if type(res) == "string" and res:sub(1, 11) == "fatal_fuel:" then return false, "fatal" end
                return false, tostring(res)
            end,
        })
        if boughtAny or K.CountItem("CarFuelCan") > 0 then
            return true, "ready"
        end
        return okFuel, errFuel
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
                local okKit, kitErr = buyCarRepairKitIfMissing()
                if not okKit then
                    if kitErr == "insufficient_funds" then
                        K.state.lastVehicleFundBlockAt = os.clock()
                        return false, "insufficient_funds"
                    end
                    if attempt >= 2 then return false, kitErr end
                    task.wait(0.45)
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
                local okBuyF, fuelErr = buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, neededCans)
                if not okBuyF and fuelErr == "insufficient_funds" and K.CountItem("CarFuelCan") < 1 then
                    K.state.lastVehicleFundBlockAt = os.clock()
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
                    local okBuyF, fuelErr = buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, 1)
                    if not okBuyF then
                        if fuelErr == "insufficient_funds" then
                            K.state.lastVehicleFundBlockAt = os.clock()
                            if getVehicleFuelPct(veh, fuelPct) < 20 then
                                return false, "insufficient_funds"
                            end
                        end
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
            if K.FindVehicleAboveOrBlocking and K.FindVehicleAboveOrBlocking(exitVeh and exitVeh:GetPivot().Position or Vector3.zero, -0.35, exitVeh, true) ~= nil then
                -- Keep instant if genuinely under chassis without adding forced blind delay
            end
            K.UnstickFromUnderVehicle(exitVeh, { requireEnabled = false, strictInteriorOnly = true })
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
                if hum.SeatPart ~= nil then K.CleanExitAndResetControls(veh, hum) end

                local ragClear = os.clock() + 1.2
                while os.clock() < ragClear and ch and ch.Parent and ch:GetAttribute("SaimaiRagdoll") == true and K.state.enabled and K.running do
                    task.wait(0.05)
                end

                local promptPos = getDoorPromptPos()
                if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true, strictInteriorOnly = true }) end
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
                    if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true, strictInteriorOnly = true }) end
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
                    if K.UnstickFromUnderVehicle then K.UnstickFromUnderVehicle(veh, { requireEnabled = true, strictInteriorOnly = true }) end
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

        local CORNER_PROBES = {
            Vector3.new(-2.8, 0.2, -4.5), Vector3.new(2.8, 0.2, -4.5),
            Vector3.new(-2.8, 0.2, 4.5), Vector3.new(2.8, 0.2, 4.5),
        }
        local FWD_PROBES = { 9, 17 }
        local supportSet = {}
        local stillInBox = {}
        local reusableEx = {}
        local lastExVeh, lastExChar = nil, nil
        local lastUpdateAt = 0

        local function refreshExcludes()
            local curChar = LocalPlayer.Character
            if veh == lastExVeh and curChar == lastExChar then return end
            lastExVeh = veh
            lastExChar = curChar
            table.clear(reusableEx)
            if veh and veh.Parent then table.insert(reusableEx, veh) end
            if curChar then table.insert(reusableEx, curChar) end
            overlapParams.FilterDescendantsInstances = reusableEx
            groundRayParams.FilterDescendantsInstances = reusableEx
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

        local function update(forceNow)
            if not (veh and veh.Parent and seat and seat.Parent) then return end
            local horizSpeed = Vector3.new(seat.AssemblyLinearVelocity.X, 0, seat.AssemblyLinearVelocity.Z).Magnitude
            local minStep = (horizSpeed > 65) and 0.025 or 0.045
            local nowU = os.clock()
            if not forceNow and (nowU - lastUpdateAt) < minStep then
                return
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
                local h = Workspace:Raycast(cf:PointToWorldSpace(CORNER_PROBES[i]), Vector3.new(0, -8, 0), groundRayParams)
                if h and h.Instance and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.50 and h.Position.Y <= (seatPos.Y - 0.6) then
                    supportSet[h.Instance] = true
                end
            end
            local fXZ = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
            local hasFXZ = fXZ.Magnitude > 0.05
            local fUnit = hasFXZ and fXZ.Unit or Vector3.new(0, 0, -1)
            if hasFXZ then
                for i = 1, 2 do
                    local h = Workspace:Raycast(seatPos + fUnit * FWD_PROBES[i] + Vector3.new(0, 4.0, 0), Vector3.new(0, -12, 0), groundRayParams)
                    if h and h.Instance and h.Material ~= Enum.Material.Water and h.Normal.Y >= 0.62 and h.Position.Y <= (wheelFloorY + 3.2) then
                        supportSet[h.Instance] = true
                    end
                end
            end

            local okBB, bbCF, bbSize = pcall(veh.GetBoundingBox, veh)
            local boxCF = okBB and bbCF or cf
            local baseSize = okBB and bbSize or Vector3.new(8, 6, 16)
            local fwdPad = (horizSpeed > 65) and math.clamp(horizSpeed * 0.28 + 10, 10, 28) or math.clamp(horizSpeed * 0.22 + 8, 8, 22)
            local scanCenter = hasFXZ and (boxCF.Position + fUnit * (fwdPad * 0.35)) or boxCF.Position
            local scanSize = Vector3.new(baseSize.X + 8.5, baseSize.Y + 4.5, baseSize.Z + fwdPad + 6)
            local scanCF = CFrame.lookAt(scanCenter, scanCenter + fUnit)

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
        local noclipWallRayParams = RaycastParams.new()
        noclipWallRayParams.FilterType = Enum.RaycastFilterType.Include
        noclipWallRayParams.RespectCanCollide = false
        noclipWallRayParams.IgnoreWater = true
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

        local vehNoclip = createVehicleNoclipController(veh, seat)
        K.ReleaseVehicleNoclip()
        activeVehicleNoclipRestore = vehNoclip.restore
        vehNoclip.update(true)

        local function isWallHit(hit)
            if not hit then return false end
            -- Ignore drivable flat roads, bridges, and moderate uphill slopes/terrain
            if hit.Normal and hit.Normal.Y > 0.60 then return false end
            return true
        end

        local function raycastWall(origin, dirVec)
            local hSolid = Workspace:Raycast(origin, dirVec, roadRayParams)
            local nList = vehNoclip.getActiveList()
            if #nList == 0 then
                return hSolid
            end
            -- Keep radar aware of obstacles that are currently noclipped near the car so steering still avoids them
            noclipWallRayParams.FilterDescendantsInstances = nList
            local hGhost = Workspace:Raycast(origin, dirVec, noclipWallRayParams)
            if hSolid and hGhost then
                return (hGhost.Distance < hSolid.Distance) and hGhost or hSolid
            end
            return hSolid or hGhost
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
        local stuckSince, stuckCount, lastPulseAt, lastStoreTryAt, lastHazardAt = nil, 0, 0, 0, 0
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
        local engWait = os.clock() + 1.2
        while os.clock() < engWait and veh and veh.Parent and veh:GetAttribute("EngineStarting") == true and K.state.enabled and K.running do
            task.wait(0.03)
        end
        if not (carMobileAction and carMobileAction:IsA("BindableEvent")) then
            carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
        end

        local function measureCorridor(originPos, dirUnit, rUnit, maxDist, halfWidth)
            local hw = halfWidth or 3.6
            local minD, leftD, rightD = maxDist, maxDist, maxDist
            for _, hOff in ipairs({ 1.15, 2.25 }) do
                local eyeBase = originPos + Vector3.new(0, hOff, 0)
                for _, lat in ipairs({ -hw, 0, hw }) do
                    local h = raycastWall(eyeBase + rUnit * lat, dirUnit * maxDist)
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
            vehNoclip.update(true)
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
        K.ReleaseVehicleNoclip()
            seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
            seat.AssemblyAngularVelocity = Vector3.zero
        end

        -- Pre-launch check: only align if facing away from first route point with a major wall ahead; keep noclip active
        do
            local fInit = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
            local rInit = Vector3.new(seat.CFrame.RightVector.X, 0, seat.CFrame.RightVector.Z)
            if fInit.Magnitude > 0.05 and rInit.Magnitude > 0.05 then
                local initGoal = routePoints[1] or targetPos
                local toInit = Vector3.new(initGoal.X - seat.Position.X, 0, initGoal.Z - seat.Position.Z)
                local facingAway = (toInit.Magnitude > 1.0) and (fInit.Unit:Dot(toInit.Unit) < 0.15)
                if facingAway then
                    local fClr = measureCorridor(seat.Position, fInit.Unit, rInit.Unit, 11, 3.6)
                    if fClr < 9.0 then
                        executeCalculatedReverseTurn(initGoal)
                        refreshRoadFilter()
                        buildRealtimeRoute(seat.Position, targetPos, false)
                    end
                end
            end
        end

        local unhealthySince, driverLost, vehBroken, vehNoFuel = nil, false, false, false
        local storedInstant = false
        while K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()
            and hum and hum.SeatPart == seat and Workspace:FindFirstChild(vehName) and os.clock() < deadline do
            vehNoclip.update(true)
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
        K.ReleaseVehicleNoclip()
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
                    if dotFwd < -0.25 and hazardSteer == 0 then
                        -- Allow short crisp reverse when rear corridor is clear (either front is tight OR short exit turnaround near Market/Store <= 120 studs)
                        if radarRearClear >= 6.5 and (radarFrontClear < 14.0 or (distXZ <= 120 and radarRearClear >= 9.0)) then
                            s = true
                            if dotRight > 0.08 then a = true elseif dotRight < -0.08 then d = true end
                        else
                            if radarFrontClear >= 5.5 and speed < 28 then
                                w = true
                            elseif speed > 22 then
                                s = (radarRearClear >= 4.0)
                            end
                            if dotRight >= 0 then d = true else a = true end
                        end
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

            if speed < 6.0 and (w or s) and (nowClk - lastPulseAt) > 0.40 then
                lastPulseAt = nowClk
                if w then fireDriveAction("W", false); task.wait(0.02); fireDriveAction("W", true)
                elseif s then fireDriveAction("S", false); task.wait(0.02); fireDriveAction("S", true) end
            end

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
            local forceRespawn = (K.fish.forceRespawnNext == true) or (travelAttempt > 1)
            K.fish.forceRespawnNext = false

            if veh and hrpNow and (hrpNow.Position - veh:GetPivot().Position).Magnitude > 120 then
                -- Do not walk/warp to an abandoned car stranded mid-map; respawn at nearest Spawner/SafeZone
                forceRespawn = true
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
            else
                local okReady, readyErr = K.EnsureVehicleReady(veh)
                if not okReady then
                    if readyErr == "insufficient_funds" then
                        K.state.lastError = "เงินไม่พอซ่อมรถ/เติมน้ำมัน"
                        local keyCount = K.GetActiveOwnedCarKeys()
                        if keyCount <= 1 then
                            return false, "insufficient_funds"
                        end
                    end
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
        for _, entry in ipairs(decoded) do
            if type(entry) == "table" then
                local exp = tonumber(entry.exp) or 0
                if exp == 0 or exp > nowUnix then
                    local kid = tostring(entry.id or entry.car or #ids)
                    if not keySet[kid] then
                        keySet[kid] = true
                        table.insert(ids, kid)
                    end
                end
            end
        end
        table.sort(ids)
        return #ids, table.concat(ids, ","), keySet, ids
    end

    -- Move all vehicles out of Impound into Garage (Store6 -> last car Store4) so SAIMAI TRUNK sees every car.
    function K.SyncImpoundToGarage(force)
        local ownedCount, keySig, ownedKeySet = K.GetActiveOwnedCarKeys()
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

        local function allOwnedKeysPresent(foundSet)
            if not (type(ownedKeySet) == "table" and next(ownedKeySet) ~= nil) then return false end
            for kid in pairs(ownedKeySet) do
                if not foundSet[kid] then return false end
            end
            return true
        end

        local vehName = LocalPlayer.Name .. "sVehicle"
        local liveVehPre = Workspace:FindFirstChild(vehName)
        local foundKeySet = {}
        if liveVehPre and not K.IsVehicleInWater(liveVehPre) then
            local liveId = tostring(liveVehPre:GetAttribute("SpawnId") or liveVehPre:GetAttribute("Slot") or liveVehPre:GetAttribute("Id") or "")
            if liveId ~= "" then foundKeySet[liveId] = true end
        end

        local hrpPre = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local localImpound = hrpPre and findNearestSpawnerByPrefix("Impound", hrpPre.Position, 350) or nil

        -- Fast KeyID verification: if there is NO Impound nearby (e.g. at fishing zone), check via SAIMAI TRUNK (or Spawner); if Impound IS nearby, go check Impound directly.
        if not force and hrpPre and not localImpound then
            -- 1) Check SAIMAI_Cabinet (SAIMAI TRUNK) by KeyID
            local cab = nil
            local cabDist = math.huge
            for _, obj in ipairs(Workspace:GetChildren()) do
                if obj.Name == "SAIMAI_Cabinet" then
                    local p = obj:IsA("Model") and obj:GetPivot().Position or (obj:IsA("BasePart") and obj.Position or nil)
                    if p and (p - hrpPre.Position).Magnitude < cabDist then
                        cabDist = (p - hrpPre.Position).Magnitude
                        cab = obj
                    end
                end
            end
            local vtRemote = ReplicatedStorage:FindFirstChild("VehicleTrunk")
            local vtUpdate = ReplicatedStorage:FindFirstChild("VehicleTrunkUpdate")
            if cab and cabDist <= 250 and vtRemote and vtRemote:IsA("RemoteFunction") then
                local pp = cab:FindFirstChildWhichIsA("ProximityPrompt", true)
                local cPos = (pp and pp.Parent and (pp.Parent:IsA("Attachment") and pp.Parent.WorldPosition or (pp.Parent:IsA("BasePart") and pp.Parent.Position))) or cab:GetPivot().Position
                if cabDist > 10 then
                    K.WalkAndSprintTo(cPos, 7.5)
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
                pcall(function() vtRemote:InvokeServer("close") end)
                local pg = LocalPlayer:FindFirstChild("PlayerGui")
                local tg = pg and pg:FindFirstChild("SaimaiTrunkGui")
                if tg and tg:IsA("ScreenGui") then pcall(function() tg.Enabled = false end) end

                if type(receivedCars) == "table" then
                    for _, car in ipairs(receivedCars) do
                        local cid = tostring(car.slot or car.id or car.spawnId or "")
                        if cid ~= "" then foundKeySet[cid] = true end
                    end
                    if allOwnedKeysPresent(foundKeySet) then
                        K.state.lastCarKeySig = keySig
                        K.state.impoundSynced = true
                        return true
                    end
                end
            else
                -- 2) Fallback when no SAIMAI_Cabinet nearby: check nearest Spawner Garage by KeyID
                local nearSp = findNearestSpawnerByPrefix("Spawner", hrpPre.Position, 220)
                if nearSp then
                    local gGui = openSpawnerMenu(nearSp, "Vehicle Spawner", true)
                    if gGui then
                        local gEntries = readSpawnerEntries(gGui, nearSp, "Vehicle Spawner", "garage")
                        closeGarageMenu(gGui)
                        for _, ge in ipairs(gEntries) do
                            local gid = tostring(ge.spawnId or "")
                            if gid ~= "" then foundKeySet[gid] = true end
                        end
                        if allOwnedKeysPresent(foundKeySet) then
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

        if not walkAlongRoadNoWarp(impTarget, 7.5) then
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
                if isLastImpound then
                    break
                end
                if not walkAlongRoadNoWarp(impTarget, 7.5) then
                    moveNearTarget(impTarget, 7.5, { requireEnabled = true, arriveRadius = 7.5 })
                end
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
        -- Live 360-degree clearance scan when Market area is streamed nearby (avoids fences, doors, parked cars & reserves reverse/turn room)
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
                                local dStoreExit = (Vector2.new(p.X - MARKET_STORE_POS.X, p.Z - MARKET_STORE_POS.Z)).Magnitude
                                local sc = dNpc + (dStoreExit * 0.16) - math.min(minC, 24) * 0.85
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
        for _ = 1, 3 do
            RemoteGate.waitCooldown("farmSell", 0.36)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2)
            if ok and type(res) == "table" and (res.ok == true or type(res.quote) == "table") then break end
            if not K.IsRateLimitedResult(res) then break end
            RemoteGate.bumpCooldown("farmSell", 0.65)
        end
        for _ = 1, 3 do
            if not (ok and type(res) == "table" and type(res.quote) == "table" and type(res.quote.token) == "string") then
                break
            end
            local token = res.quote.token
            RemoteGate.waitCooldown("farmSell", 0.36)
            ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2, token)
            if K.IsRateLimitedResult(res) then
                RemoteGate.bumpCooldown("farmSell", 0.65)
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
                if payload.help == true and _duckEnv.DuckX_CONFIG.Auto_Carrot == true then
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
        if not force and K.garden.state and (os.clock() - K.garden.lastStateAt) < 12 then
            return K.garden.state
        end
        for _ = 1, 2 do
            local prevAt = K.garden.lastStateAt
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

    local cachedShoreSeedGrid = nil
    local cachedShoreRefillSpots = nil
    local cachedGardenFzInst = nil
    local cachedGardenFzPos = nil

    function K.InvalidateGardenSpatialCache()
        cachedShoreSeedGrid = nil
        cachedShoreRefillSpots = nil
        cachedGardenFzInst = nil
        cachedGardenFzPos = nil
    end

    local function getOccupiedPlotPositionsSnapshot()
        local out = {}
        local folder = Workspace:FindFirstChild("SaimaiCarrotPlots")
        if folder then
            for _, child in ipairs(folder:GetChildren()) do
                local p = child:GetAttribute("Position")
                if typeof(p) == "Vector3" then
                    table.insert(out, p)
                end
            end
        end
        return out
    end

    local function isSpotOverlappingAny(pos, reserved, preScannedWorld)
        if preScannedWorld then
            for i = 1, #preScannedWorld do
                if GardenRules.overlap(pos, preScannedWorld[i]) then
                    return true
                end
            end
        else
            local folder = Workspace:FindFirstChild("SaimaiCarrotPlots")
            if folder then
                for _, child in ipairs(folder:GetChildren()) do
                    local p = child:GetAttribute("Position")
                    if typeof(p) == "Vector3" and GardenRules.overlap(pos, p) then
                        return true
                    end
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

        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
        local nearFishingZone = ((originPos - fzCenter).Magnitude <= 350) or (_duckEnv.DuckX_CONFIG.Auto_Fishing ~= false)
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

        -- Collect all currently occupied owned plots + reserved spots as tight-attachment anchors
        local worldPlotSnapshot = getOccupiedPlotPositionsSnapshot()
        local existingAnchors = {}
        local combinedReserved = {}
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
                            if rp and not isSpotOverlappingAny(rp, combinedReserved, worldPlotSnapshot) then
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
            -- Gather valid shoreline seed candidates near fishing zone (cached once per session for FishingZone!)
            local seeds = {}
            if wantShoreline and useShoreOnly then
                local fzMoved = (cachedGardenFzInst ~= fz) or (cachedGardenFzPos and (cachedGardenFzPos - fzCenter).Magnitude > 2.0)
                if not cachedShoreSeedGrid or #cachedShoreSeedGrid == 0 or fzMoved then
                    local builtGrid = {}
                    local searchSpecsShore = {
                        { center = fzCenter, radii = { 12, 20, 28, 36, 44, 52, 60, 68, 76, 84, 92 }, angles = 32 },
                        { center = bridgeAnchor, radii = { 6, 12, 18, 24, 32, 40, 48 }, angles = 24 },
                    }
                    for _, spec in ipairs(searchSpecsShore) do
                        for _, r in ipairs(spec.radii) do
                            for a = 0, spec.angles - 1 do
                                local th = (a / spec.angles) * math.pi * 2
                                local pXZ = Vector3.new(spec.center.X + math.cos(th) * r, spec.center.Y, spec.center.Z + math.sin(th) * r)
                                local rp, dw = isValidGardenGround(pXZ, spec.center.Y, true)
                                if rp then
                                    local dup = false
                                    for _, s in ipairs(builtGrid) do
                                        if (s.pos - rp).Magnitude < 3.2 then dup = true; break end
                                    end
                                    if not dup then table.insert(builtGrid, { pos = rp, dw = dw }) end
                                end
                            end
                        end
                    end
                    if #builtGrid > 0 then
                        cachedShoreSeedGrid = builtGrid
                        cachedGardenFzInst = fz
                        cachedGardenFzPos = fzCenter
                    end
                end
                if cachedShoreSeedGrid then
                    for _, s in ipairs(cachedShoreSeedGrid) do
                        if not isSpotOverlappingAny(s.pos, combinedReserved, worldPlotSnapshot) then
                            table.insert(seeds, s)
                        end
                    end
                end
            else
                local searchSpecs = {
                    { center = originPos, radii = { 0, 4, 8, 12, 16, 22, 28, 35, 42 }, angles = 24 },
                }
                for _, spec in ipairs(searchSpecs) do
                    for _, r in ipairs(spec.radii) do
                        local stepsA = (r == 0) and 1 or spec.angles
                        for a = 0, stepsA - 1 do
                            local th = (a / stepsA) * math.pi * 2
                            local pXZ = Vector3.new(spec.center.X + math.cos(th) * r, spec.center.Y, spec.center.Z + math.sin(th) * r)
                            local rp, dw = isValidGardenGround(pXZ, spec.center.Y, useShoreOnly)
                            if rp and not isSpotOverlappingAny(rp, combinedReserved, worldPlotSnapshot) then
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

            if #seeds == 0 and useShoreOnly then
                useShoreOnly = false
                local searchSpecsFallback = {
                    { center = fzCenter, radii = { 12, 20, 28, 36, 44, 52, 60, 68, 76, 84, 92 }, angles = 32 },
                    { center = bridgeAnchor, radii = { 6, 12, 18, 24, 32, 40, 48 }, angles = 24 },
                }
                for _, spec in ipairs(searchSpecsFallback) do
                    for _, r in ipairs(spec.radii) do
                        for a = 0, spec.angles - 1 do
                            local th = (a / spec.angles) * math.pi * 2
                            local pXZ = Vector3.new(spec.center.X + math.cos(th) * r, spec.center.Y, spec.center.Z + math.sin(th) * r)
                            local rp, dw = isValidGardenGround(pXZ, spec.center.Y, false)
                            if rp and not isSpotOverlappingAny(rp, combinedReserved, worldPlotSnapshot) then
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
                    if rp and not isSpotOverlappingAny(rp, combinedReserved, worldPlotSnapshot) then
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
                        if (candHub - cp).Magnitude <= 8.6 then cover = cover + 1 end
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

    local function findNearestSeaRefillSpot(originPos, skipSpots)
        if not (GardenRules and typeof(originPos) == "Vector3") then return nil end
        local clusterCenter = getCarrotClusterAnchor()
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
        local refPos = clusterCenter or ((originPos - fzCenter).Magnitude <= 320 and fzCenter or originPos)

        local nearBridgeZone = (refPos - fzCenter).Magnitude <= 260
        if nearBridgeZone then
            local fzMoved = (cachedGardenFzInst ~= fz) or (cachedGardenFzPos and (cachedGardenFzPos - fzCenter).Magnitude > 2.0)
            if not cachedShoreRefillSpots or #cachedShoreRefillSpots == 0 or fzMoved then
                local rayParams = RaycastParams.new()
                rayParams.FilterType = Enum.RaycastFilterType.Exclude
                rayParams.RespectCanCollide = true
                rayParams.IgnoreWater = false
                local ex = {}
                if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
                for _, pl in ipairs(Players:GetPlayers()) do
                    if pl ~= LocalPlayer and pl.Character then table.insert(ex, pl.Character) end
                end
                rayParams.FilterDescendantsInstances = ex

                local builtRefill = {}
                local seenR = {}
                for _, baseC in ipairs({ clusterCenter or fzCenter, fzCenter }) do
                    for _, r in ipairs({ 6, 12, 18, 24, 32, 42, 54, 68, 84 }) do
                        for a = 0, 23 do
                            local theta = (a / 24) * math.pi * 2
                            local candXZ = Vector3.new(baseC.X + math.cos(theta) * r, baseC.Y + 25, baseC.Z + math.sin(theta) * r)
                            local hit = Workspace:Raycast(candXZ, Vector3.new(0, -60, 0), rayParams)
                            if hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.65
                                and hit.Position.Y >= (GardenRules.seaMin or 619) and hit.Position.Y < 632.0 then
                                local standPos = hit.Position + Vector3.new(0, 3.0, 0)
                                local rk = string.format("%d_%d", math.floor(standPos.X / 2.5), math.floor(standPos.Z / 2.5))
                                if not seenR[rk] then
                                    seenR[rk] = true
                                    local overhead = Workspace:Raycast(standPos, Vector3.new(0, 18, 0), rayParams)
                                    local seaHitPos = not overhead and (GardenRules.sea(standPos)) or nil
                                    if typeof(seaHitPos) == "Vector3" then
                                        local waterDistXZ = Vector2.new(standPos.X - seaHitPos.X, standPos.Z - seaHitPos.Z).Magnitude
                                        if waterDistXZ <= 5.2 then
                                            local heightBias = math.max(0, hit.Position.Y - (GardenRules.seaMin or 619)) * 1.2
                                            table.insert(builtRefill, { pos = standPos, waterDistXZ = waterDistXZ, heightBias = heightBias })
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                if #builtRefill > 0 then
                    cachedShoreRefillSpots = builtRefill
                    cachedGardenFzInst = fz
                    cachedGardenFzPos = fzCenter
                end
            end

            if cachedShoreRefillSpots and #cachedShoreRefillSpots > 0 then
                local bestCached, bestScore = nil, math.huge
                for _, sp in ipairs(cachedShoreRefillSpots) do
                    local skip = false
                    if skipSpots then
                        for _, s in ipairs(skipSpots) do
                            if (sp.pos - s).Magnitude < 4.5 then skip = true; break end
                        end
                    end
                    if not skip then
                        local dCluster = (sp.pos - refPos).Magnitude
                        local dSelf = (sp.pos - originPos).Magnitude
                        local sc = dCluster * 0.65 + dSelf * 0.25 + sp.waterDistXZ * 1.5 + sp.heightBias
                        if sc < bestScore then
                            bestScore = sc
                            bestCached = sp.pos
                        end
                    end
                end
                if bestCached then return bestCached end
            end
        end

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
    K.FindSeaRefillSpot = findNearestSeaRefillSpot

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
                K.state.lastProgressAt = os.clock()
                return true, "done"
            end

            lastReason = (K.garden.lastMsg ~= "" and K.garden.lastMsg) or "no_job"
            -- Non-retryable full-bag / limit messages return immediately so caller can clear bag or handle
            if lastReason:find("กระเป๋าเต็ม", 1, true) or lastReason:find("ครบ", 1, true) or lastReason:find("ไม่พอ", 1, true) then
                return false, lastReason
            end
            if attempt < 3 then
                if lastReason:find("เร็ว", 1, true) or lastReason:find("ช้าลง", 1, true) then
                    task.wait(0.26)
                elseif (lastReason:find("ไกล", 1, true) or lastReason:find("ใกล้", 1, true)) and typeof(targetPos) == "Vector3" then
                    K.WalkAndSprintTo(targetPos, 4.2, { allowShore = true, isGarden = true })
                else
                    task.wait(0.10)
                end
            end
        end
        return false, lastReason
    end

    local function getSellableItemIds()
        local ids = {}
        for _, id in ipairs(FISH_IDS) do table.insert(ids, id) end
        if _duckEnv.DuckX_CONFIG.Auto_Carrot == true or K.CountItem("Carrot") > 0 then
            table.insert(ids, "Carrot")
        end
        return ids
    end

    local function hasAnySellableInBag()
        if hasAnyFish() then return true end
        if (_duckEnv.DuckX_CONFIG.Auto_Carrot == true or K.CountItem("Carrot") > 0) and K.CountItem("Carrot") > 0 then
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

    local function closeVehicleTrunkSafe()
        if VehicleTrunk and VehicleTrunk:IsA("RemoteFunction") then
            pcall(function() VehicleTrunk:InvokeServer("close") end)
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local trunkGui = pg and pg:FindFirstChild("SaimaiTrunkGui")
        if trunkGui and trunkGui:IsA("ScreenGui") then
            pcall(function() trunkGui.Enabled = false end)
        end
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

    local function getVehicleTrunkPoint(veh)
        if not (veh and veh.Parent) then return nil end
        local pp = veh:FindFirstChild("SaimaiTrunkPrompt", true)
        if pp and pp.Parent then
            if pp.Parent:IsA("Attachment") then return pp.Parent.WorldPosition end
            if pp.Parent:IsA("BasePart") then return pp.Parent.Position end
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
        local okApproach = K.RetryUntil({
            name = "MarketSellOpen",
            interval = 0.25,
            maxAttempts = 4,
            escalateEvery = 2,
            recover = function()
                K.WalkAndSprintTo(npcPos, 3.0)
            end,
            action = function(att)
                local curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local targetPt = (att == 1) and standPos or npcPos
                local stopR = (att == 1) and 4.5 or 3.0
                if not curHrp or (Vector2.new(curHrp.Position.X - targetPt.X, curHrp.Position.Z - targetPt.Z)).Magnitude > stopR + 1.5 then
                    K.WalkAndSprintTo(targetPt, stopR)
                end
                local okOpen, resOpen = openFarmSellFast()
                return (okOpen and type(resOpen) == "table" and resOpen.ok == true), resOpen
            end,
            verify = function(ok, res)
                return ok == true, (not ok) and tostring(type(res) == "table" and res.msg or "sell_open_failed") or nil
            end,
        })
        if not okApproach then
            return false, "sell_open_failed"
        end

        if hasAnyFish() then
            farmSellWithConfirm("sellAll", "fish")
            if hasAnyFish() then
                for _, id in ipairs(FISH_IDS) do
                    if not (K.running and not K.panicTriggered and K.state.enabled and K.IsAlive()) then break end
                    if K.CountItem(id) > 0 then
                        farmSellWithConfirm("sell", id, "all")
                    end
                end
            end
        end
        for _, id in ipairs(sellIds) do
            if id == "Carrot" and K.CountItem("Carrot") > 0 then
                farmSellWithConfirm("sell", "Carrot", "all")
            end
        end
        return true
    end

    local function takeSellableItemsFromTrunk(veh, sellIds)
        if not (VehicleTrunk and VehicleTrunk:IsA("RemoteFunction") and veh and veh.Parent) then
            return false, false, true, "no_veh"
        end

        local trunkPos = getVehicleTrunkPoint(veh) or veh:GetPivot().Position
        local safeTrunkStand = (K.ComputeSafePosOutsideVehicle and K.ComputeSafePosOutsideVehicle(veh, trunkPos, 2.8)) or trunkPos
        local openRes = nil
        local okOpen = K.RetryUntil({
            name = "OpenTrunk",
            gateKey = "trunkOpen",
            interval = 0.25,
            maxAttempts = 4,
            escalateEvery = 2,
            recover = function()
                if K.UnstickFromUnderVehicle then
                    K.UnstickFromUnderVehicle(veh, { requireEnabled = true, strictInteriorOnly = true })
                end
                local tNow = getVehicleTrunkPoint(veh) or veh:GetPivot().Position
                local sNow = (K.ComputeSafePosOutsideVehicle and K.ComputeSafePosOutsideVehicle(veh, tNow, 3.4)) or tNow
                K.WalkAndSprintTo(sNow, 4.5)
            end,
            action = function(att)
                local tNow = getVehicleTrunkPoint(veh) or veh:GetPivot().Position
                local hrpNow = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
                local dTrunk = hrpNow and (hrpNow.Position - tNow).Magnitude or 999
                if dTrunk > 11.5 then
                    K.state.travelInfo = "กำลังเดินไปหยิบของท้ายรถ..."
                    safeTrunkStand = (K.ComputeSafePosOutsideVehicle and K.ComputeSafePosOutsideVehicle(veh, tNow, 2.8)) or tNow
                    K.WalkAndSprintTo(safeTrunkStand, 4.5)
                end
                local okCall, resCall = safeInvoke(VehicleTrunk, 6, "open", veh)
                if not (okCall and type(resCall) == "table" and resCall.ok and type(resCall.state) == "table" and type(resCall.state.items) == "table") then
                    if att >= 1 then
                        local pp = veh:FindFirstChild("SaimaiTrunkPrompt", true)
                        if pp and pp:IsA("ProximityPrompt") and pp.Enabled then
                            safeFirePrompt(pp, false)
                            task.wait(0.08)
                            okCall, resCall = safeInvoke(VehicleTrunk, 6, "open", veh)
                        end
                    end
                end
                openRes = resCall
                return (okCall and type(resCall) == "table" and resCall.ok and type(resCall.state) == "table" and type(resCall.state.items) == "table"), resCall
            end,
            verify = function(ok, res)
                return ok == true, (not ok) and tostring(type(res) == "table" and res.msg or "open_trunk_failed") or nil
            end,
        })

        if not (okOpen and type(openRes) == "table" and type(openRes.state) == "table" and type(openRes.state.items) == "table") then
            closeVehicleTrunkSafe()
            return false, false, true, tostring(type(openRes) == "table" and openRes.msg or "open_trunk_failed")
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
                local rateRetries = 0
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
                    if K.IsRateLimitedResult(takeRes) and rateRetries < 3 then
                        rateRetries = rateRetries + 1
                        RemoteGate.bumpCooldown("trunkTake", 0.55)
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
        local checkCarrotInTrunk = (_duckEnv.DuckX_CONFIG.Auto_Carrot ~= false)

        local vehName = LocalPlayer.Name .. "sVehicle"
        K.RefreshCoords()
        local marketNpcPos = Coords.sellerPos

        -- Handle any car currently spawned out in Workspace before inspecting SAIMAI_Cabinet
        local spawnedAtMarketEntry = nil
        local existingOut = Workspace:FindFirstChild(vehName)
        if existingOut and not K.IsVehicleInWater(existingOut) then
            if (existingOut:GetPivot().Position - marketNpcPos).Magnitude <= 450 then
                spawnedAtMarketEntry = {
                    slotKey = tostring(existingOut:GetAttribute("SpawnId") or existingOut:GetAttribute("Slot") or ""),
                    modelName = tostring(existingOut:GetAttribute("Model") or existingOut:GetAttribute("VehicleModel") or existingOut:GetAttribute("DisplayName") or ""),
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

            local trunkOpenFailCount = 0
            for _ = 1, 14 do
                if not (K.state.enabled and K.running and not K.panicTriggered and K.IsAlive()) then return false end
                if hasAnySellableInBag() then
                    K.state.travelInfo = "กำลังขายของที่ตลาด..."
                    sellBagItemsAtMarket(sellIds)
                end

                local curVehOut = Workspace:FindFirstChild(vehName) or veh
                if not (curVehOut and curVehOut.Parent) then
                    if not hasAnySellableInBag() then break end
                else
                    local trunkOk, withdrewAny, trunkHasMore = takeSellableItemsFromTrunk(curVehOut, sellIds)
                    if trunkOk then
                        trunkOpenFailCount = 0
                        if withdrewAny and hasAnySellableInBag() then
                            K.state.travelInfo = "กำลังนำของท้ายรถไปขาย..."
                            sellBagItemsAtMarket(sellIds)
                        end
                        if (not trunkHasMore) and (not hasAnySellableInBag()) then
                            break
                        end
                        if (not withdrewAny) and (not hasAnySellableInBag()) then
                            break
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
        local gain = math.max(0, K.GetTotalMoney(false) - moneyBefore)
        K.state.totalProfit = K.state.totalProfit + gain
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
        -- Maximize fishing uptime: wait until all live plots are ready together, unless next pending plot is > 120s away
        if readyCount >= #livePlots then return true end
        return minPendingRem > 120
    end

    function K.RunGardenCycle()
        if _duckEnv.DuckX_CONFIG.Auto_Carrot ~= true then return false end
        if not (GardenRules and GardenRequest) then return false end
        if isGardenBlocked() then return false end

        local st = refreshGardenState(true)
        if not st then
            K.garden.retryAfter = os.clock() + 2.0
            return false
        end

        local function walkNear(targetPos, radius)
            if typeof(targetPos) ~= "Vector3" then return false end
            local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
            if not hrp then return false end
            local useR = radius or 8.6
            if (hrp.Position - targetPos).Magnitude <= useR then return true end
            return K.WalkAndSprintTo(targetPos, math.min(useR, 8.2), { allowShore = true, isGarden = true })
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

            K.garden.retryAfter = os.clock() + 2.5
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
        for _, d in ipairs(livePlots) do
            if isGardenBlocked() then return false end
            if GardenRules.canWater(d) then
                if not ensureWaterInCan() then break end
                K.state.phase = "GARDEN_WATER"
                K.state.travelInfo = "กำลังเดินไปรดน้ำแครอท..."
                if walkNear(d.pos, 8.6) then
                    K.state.travelInfo = "กำลังรดน้ำแครอท..."
                    local okW = performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3, d.pos)
                    if okW then
                        d.n = d.n + 1
                        st = refreshGardenState(false) or st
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

        -- 3.5. Final sweep: if already on beach and any remaining plot is ready or within <= 20s, finish it in this same trip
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
            if not hasImmediate and minRem <= 20 then
                K.state.phase = "GARDEN_WAIT"
                K.state.travelInfo = string.format("รออีก %.0f วิ เพื่อจัดการแครอทให้ครบทุกแปลง...", minRem)
                local waitUntil = os.clock() + minRem + 0.15
                while os.clock() < waitUntil do
                    if isGardenBlocked() then return false end
                    waitGardenPulse(math.min(0.25, math.max(0.02, waitUntil - os.clock())))
                end
                st = refreshGardenState(true) or st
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
                if GardenRules.canWater(d) then
                    if not ensureWaterInCan() then break end
                    if walkNear(d.pos, 8.6) then
                        K.state.phase = "GARDEN_WATER"
                        K.state.travelInfo = "กำลังรดน้ำแครอท..."
                        performGardenAction("water", d.model.Name, (GardenRules.duration and GardenRules.duration.water) or 3, d.pos)
                        d.n = d.n + 1
                    end
                end
                if d.n > 0 and not d.fed and K.CountItem("GardenFertilizer") >= 1 and walkNear(d.pos, 8.6) then
                    K.state.phase = "GARDEN_FEED"
                    K.state.travelInfo = "กำลังใส่ปุ๋ยแครอท (+1 หัว)..."
                    performGardenAction("feed", d.model.Name, (GardenRules.duration and GardenRules.duration.feed) or 2, d.pos)
                end
            end
        end

        -- 4. Top off watering can reliably using shoreline-nudged ensureWaterInCan ONLY if plots still need future water and we aren't leaving bridge
        st = refreshGardenState(false) or st
        livePlots = getOwnedLivePlots()
        local needsFutureWater = false
        for _, d in ipairs(livePlots) do
            if (tonumber(d.n) or 0) < 3 then needsFutureWater = true; break end
        end
        if not needsFutureWater and type(st.plots) == "table" and #st.plots < (GardenRules.limit or 6) and K.CountItem("CarrotSeed") >= 1 then
            needsFutureWater = true
        end
        local stayingAtBridge = (K.CountItem("Balt") > 2) and (not isFishFull())
        if needsFutureWater and stayingAtBridge and (tonumber(st.can) or 0) <= 2 and K.CountItem("GardenCan") >= 1 then
            ensureWaterInCan(true)
        end

        return true
    end

    local eatLatchActive = false

    local function buyCokeFromVending()
        local cooledCoke, payablePre = K.IsNoMoneyCooledDown("Coke", COKE_PRICE, false)
        if cooledCoke or payablePre < COKE_PRICE then
            if payablePre < COKE_PRICE then
                local payableFresh = K.GetPayableMoney(true)
                if payableFresh < COKE_PRICE then
                    K.MarkNoMoneyCooldown("Coke", 20, COKE_PRICE)
                    return false, "insufficient_funds"
                end
            else
                return false, "insufficient_funds"
            end
        end
        local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(COKE_PRICE)
        if not okOpen then
            K.CloseVendingUI()
            if accountOrErr == "insufficient_funds" then
                K.MarkNoMoneyCooldown("Coke", 20, COKE_PRICE)
            end
            return false, tostring(accountOrErr)
        end
        local money = tonumber(balance) or 0
        if money < COKE_PRICE then
            K.CloseVendingUI()
            K.MarkNoMoneyCooldown("Coke", 20, COKE_PRICE)
            return false, "insufficient_funds"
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
        if okBuy and type(resBuy) == "table" and resBuy.ok == true then
            K.ClearNoMoneyCooldown("Coke")
            K.ClearNoMoneyCooldown("VendingGear")
            return true, "bought"
        end
        return false, tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "coke_buy_failed")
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

    -- Interrupts fishing ONLY when Coke == 0 AND Hunger < 30% AND payable single-account >= COKE_PRICE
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
        local cooledCoke, payableSingle = K.IsNoMoneyCooledDown("Coke", COKE_PRICE, false)
        if cooledCoke or payableSingle < COKE_PRICE then
            if payableSingle < COKE_PRICE then
                local payableFresh = K.GetPayableMoney(true)
                if payableFresh < COKE_PRICE then
                    K.MarkNoMoneyCooldown("Coke", 20, COKE_PRICE)
                    K.state.lastNoCashEatAt = os.clock()
                    return false
                end
            else
                return false
            end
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
        local okEatBuy, eatErr = K.RetryUntil({
            name = "BuyCoke",
            interval = 0.55,
            maxAttempts = 5,
            escalateEvery = 2,
            verifyGoal = function() return K.CountItem("Coke") > 0 end,
            recover = function() K.CloseVendingUI() end,
            action = function()
                local okB, errB = buyCokeFromVending()
                if okB or K.CountItem("Coke") > 0 then return true, "bought" end
                if errB == "insufficient_funds" then return false, "insufficient_funds" end
                return false, tostring(errB)
            end,
            verify = function(ok, res)
                if ok or K.CountItem("Coke") > 0 then return true end
                if res == "insufficient_funds" then return false, "insufficient_funds" end
                return false, tostring(res)
            end,
        })
        if not okEatBuy and K.CountItem("Coke") <= 0 then
            K.state.lastNoCashEatAt = os.clock()
            K.MarkNoMoneyCooldown("Coke", 20, COKE_PRICE)
            K.state.lastError = (eatErr == "insufficient_funds") and "เงินไม่พอซื้อ Coke ($100) — ฟามต่อ" or ("ซื้อ Coke ไม่สำเร็จ: " .. tostring(eatErr))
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
        -- Proactively top up Coke when visiting vending (includeCoke) and Coke <= 10
        local cokeTrigger = wantCoke and 10 or 5
        local needCokeNow = wantCoke and curCoke <= cokeTrigger and curCoke < maxCokeLimit

        local forceBank = (includeCoke == true or forceCarrot == true)
        local curMoney = K.GetPayableMoney(forceBank)
        local needCanNow = wantCarrot and K.CountItem("GardenCan") < 1 and curMoney >= 500
        local needSeedNow = wantCarrot and K.CountItem("CarrotSeed") < 6 and curMoney >= 60
        local needFertNow = wantCarrot and K.CountItem("GardenFertilizer") < 6 and curMoney >= 80
        local needGardenNow = needCanNow or needSeedNow or needFertNow
        local canAffordMoreBait = (curBait < minBait) and curMoney >= 20
        local canAffordCoke = needCokeNow and curMoney >= COKE_PRICE

        -- Already have enough for current phase
        if curRod and curBait >= minBait and not canAffordCoke and not needGardenNow then
            return true, "ready"
        end

        -- Already have usable fishing gear (rod + >= 1 bait) and cannot afford any desired restock: keep farming instead of stalling!
        if curRod and curBait >= 1 and not canAffordMoreBait and not canAffordCoke and not needGardenNow then
            return true, "has_min_gear_low_funds"
        end

        -- Pre-warp affordability guard for critical missing gear (don't warp to Vending if funds are short!)
        local critNeedCost = 0
        if not curRod then
            critNeedCost = 500 + (curBait <= 0 and 20 or 0)
        elseif curBait <= 0 then
            critNeedCost = 20
        end
        if critNeedCost > 0 and K.IsNoMoneyCooledDown("VendingGear", critNeedCost, false) then
            return false, "insufficient_funds"
        end

        local verifiedHasRod, verifiedBaitCount = curRod, curBait

        return K.RetryUntil({
            name = "TopUpSupplies",
            interval = 0.75,
            maxAttempts = 6,
            escalateEvery = 2,
            recover = function() K.CloseVendingUI() end,
            action = function()
                local bagRod = K.CountItem("RodLv1") >= 1
                local bagBait = K.CountItem("Balt")
                local bagCoke = K.CountItem("Coke")
                local maxCoke = K.GetLimit("Coke") or 20
                local needCoke = (wantCoke and bagCoke <= cokeTrigger and bagCoke < maxCoke) and math.max(0, maxCoke - bagCoke) or 0

                local bagCan = K.CountItem("GardenCan")
                local bagSeed = K.CountItem("CarrotSeed")
                local bagFert = K.CountItem("GardenFertilizer")
                local needCan = (wantCarrot and bagCan < 1) and 1 or 0
                local needSeed = (wantCarrot and bagSeed < 6) and math.max(0, 18 - bagSeed) or 0
                local needFert = (wantCarrot and bagFert < 6) and math.max(0, 18 - bagFert) or 0
                local moneyNow = K.GetPayableMoney(true)
                local wantGardenBuy = (needCan > 0 and moneyNow >= 500) or (needSeed > 0 and moneyNow >= 60) or (needFert > 0 and moneyNow >= 80)
                local wantBaitBuy = (bagBait < minBait and moneyNow >= 20)
                local wantCokeBuy = (needCoke > 0 and moneyNow >= COKE_PRICE)

                if bagRod and bagBait >= minBait and not wantCokeBuy and not wantGardenBuy then return true, "bag_ready" end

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
                verifiedHasRod, verifiedBaitCount = hasRod, baitCount
                wantBaitBuy = (baitCount < minBait and moneyNow >= 20)
                if hasRod and baitCount >= minBait and not wantCokeBuy and not wantGardenBuy then return true, "state_ready" end

                -- Exact pre-warp single-account affordability guard BEFORE SafeTP/OpenNearestVending
                local livePayable = K.GetPayableMoney(true)
                local minRequiredCritical = (not hasRod and 500 or 0) + ((not hasRod and baitCount <= 0 or (hasRod and baitCount <= 0)) and 20 or 0)
                if not hasRod and livePayable < minRequiredCritical then
                    K.MarkNoMoneyCooldown("VendingGear", 15, minRequiredCritical)
                    return false, "insufficient_funds"
                end
                if baitCount <= 0 and livePayable < minRequiredCritical then
                    K.MarkNoMoneyCooldown("VendingGear", 15, 20)
                    return false, "insufficient_funds"
                end
                if hasRod and baitCount >= 1 and not wantBaitBuy and not wantCokeBuy and not wantGardenBuy then
                    return true, "has_min_gear_low_funds"
                end

                K.state.phase = "BUY_FISH_GEAR"
                K.state.travelInfo = "กำลังแวะเติมอุปกรณ์/เหยื่อ/โค้ก/แครอท..."
                local minCost = (not hasRod and 500 or 0)
                    + (baitCount < minBait and (hasRod and 20 or (baitCount <= 0 and 20 or 0)) or 0)
                if minCost == 0 then
                    if wantCokeBuy then minCost = COKE_PRICE
                    elseif needCan > 0 and livePayable >= 500 then minCost = 500
                    elseif needSeed > 0 and livePayable >= 60 then minCost = 60
                    elseif needFert > 0 and livePayable >= 80 then minCost = 80
                    else minCost = 20 end
                end

                local okOpen, accountOrErr, balance, receipt = K.OpenNearestVending(minCost)
                if not okOpen then
                    K.CloseVendingUI()
                    if accountOrErr == "insufficient_funds" then
                        K.MarkNoMoneyCooldown("VendingGear", 15, minCost)
                        if hasRod and baitCount >= 1 then return true, "has_min_gear_low_funds" end
                        return false, "insufficient_funds"
                    end
                    return false, tostring(accountOrErr)
                end

                local account = accountOrErr
                local money = tonumber(balance) or 0
                local maxBait = K.GetLimit("Balt")
                local needBait = (baitCount < math.max(minBait, 15)) and math.max(0, maxBait - baitCount) or 0
                -- Bundle Coke proactively (up to limit when <= 10) & Garden supplies in the same Vending visit
                if K.state.autoEat == true and needCoke == 0 and bagCoke <= 10 and bagCoke < maxCoke then
                    needCoke = math.max(0, maxCoke - bagCoke)
                end
                if _duckEnv.DuckX_CONFIG.Auto_Carrot == true and GardenRules ~= nil and GardenRequest ~= nil then
                    if bagCan < 1 then needCan = 1 end
                    if bagSeed < 6 then needSeed = math.max(needSeed, math.max(0, 18 - bagSeed)) end
                    if bagFert < 6 then needFert = math.max(needFert, math.max(0, 18 - bagFert)) end
                end

                if not hasRod and money < 500 then
                    K.CloseVendingUI()
                    K.MarkNoMoneyCooldown("VendingGear", 15, 500)
                    return false, "insufficient_funds"
                end
                if baitCount <= 0 and needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
                    K.CloseVendingUI()
                    K.MarkNoMoneyCooldown("VendingGear", 15, 20)
                    return false, "insufficient_funds"
                end
                if hasRod and baitCount > 0 and money < 20 and (needCoke <= 0 or money < COKE_PRICE) and not ((needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) then
                    K.CloseVendingUI()
                    return true, "has_min_gear"
                end

                local maxPerTx = (VendingConfig and tonumber(VendingConfig.MaxQuantity)) or 99
                local boughtAny = false
                while K.running and not K.panicTriggered and K.state.enabled and ((not hasRod) or (needBait > 0 and money >= 20) or (needCoke > 0 and money >= COKE_PRICE) or (needCan > 0 and money >= 500) or (needSeed > 0 and money >= 60) or (needFert > 0 and money >= 80)) do
                    local moneyBeforeCart = money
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
                    if needCoke > 0 and money >= COKE_PRICE and slotsLeft > 0 then
                        local buyCoke = math.min(needCoke, math.floor(money / COKE_PRICE), slotsLeft)
                        if buyCoke > 0 then
                            table.insert(cart, { id = "Coke", qty = buyCoke })
                            money = money - (buyCoke * COKE_PRICE)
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
                            local stillNeedCritical = (K.CountItem("RodLv1") < 1) or (K.CountItem("Balt") < minBait)
                            local stillNeedBundle = (wantCoke and K.CountItem("Coke") <= cokeTrigger and moneyBeforeCart >= COKE_PRICE)
                                or (wantCarrot and ((K.CountItem("GardenCan") < 1 and moneyBeforeCart >= 500)
                                    or (K.CountItem("CarrotSeed") < 6 and moneyBeforeCart >= 60)
                                    or (K.CountItem("GardenFertilizer") < 6 and moneyBeforeCart >= 80)))
                            if not stillNeedCritical and not stillNeedBundle and K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0 then
                                return true, "has_min_gear"
                            end
                            return false, tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "vending_buy_failed")
                        end
                        break
                    end
                    boughtAny = true
                    K.ClearNoMoneyCooldown("VendingGear")
                    if wantCoke then K.ClearNoMoneyCooldown("Coke") end
                end

                K.CloseVendingUI()
                if K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0 and (boughtAny or K.CountItem("Balt") >= minBait) then
                    return true, "bought"
                end
                return boughtAny, boughtAny and "bought" or "gear_not_verified"
            end,
            verify = function(ok, res)
                local hasUsableGear = (K.CountItem("RodLv1") >= 1 and K.CountItem("Balt") > 0) or (verifiedHasRod and verifiedBaitCount > 0)
                if res == "insufficient_funds" then return false, "insufficient_funds" end
                if res == "has_min_gear_low_funds" and hasUsableGear then
                    return true
                end
                if hasUsableGear and (ok or res == "has_min_gear") then
                    return true
                end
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

    local cachedBridgeSlots = nil
    local cachedBridgeFzInst = nil
    local cachedBridgeFzPos = nil

    function K.InvalidateBridgeSlotCache()
        cachedBridgeSlots = nil
        cachedBridgeFzInst = nil
        cachedBridgeFzPos = nil
    end

    local function pickNearestUncrowdedBridgeSpot(fromPos)
        local fz = Workspace:FindFirstChild("SaimaiFishingZone")
        local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)

        local carrotAnchor = nil
        local livePlots = getOwnedLivePlots()
        if #livePlots > 0 then
            local sum = Vector3.zero
            for _, lpData in ipairs(livePlots) do
                sum = sum + lpData.pos
            end
            carrotAnchor = sum / #livePlots
        else
            local st = K.garden.state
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

        if not cachedBridgeSlots or #cachedBridgeSlots == 0 or cachedBridgeFzInst ~= fz
            or (cachedBridgeFzPos and (cachedBridgeFzPos - fzCenter).Magnitude > 2.0) then
            local filter = {}
            if LocalPlayer.Character then table.insert(filter, LocalPlayer.Character) end
            for _, p in ipairs(Players:GetPlayers()) do
                if p.Character then table.insert(filter, p.Character) end
            end
            for _, obj in ipairs(Workspace:GetChildren()) do
                if obj:IsA("Model") and (string.sub(obj.Name, -8) == "sVehicle" or obj:GetAttribute("SaimaiPlayerVehicle") == true) then
                    table.insert(filter, obj)
                end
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
            if #built > 0 then
                cachedBridgeSlots = built
                cachedBridgeFzInst = fz
                cachedBridgeFzPos = fzCenter
            end
        end

        local slotPool = cachedBridgeSlots
        if not (slotPool and #slotPool > 0) then
            return Vector3.new(7278.0, 636.7, -157.5), Vector3.new(7278.0, 636.7, -166.0), carrotAnchor
        end

        local candidates = {}
        for _, crowdDist in ipairs({ 8.0, 6.0, 4.0 }) do
            table.clear(candidates)
            for _, slot in ipairs(slotPool) do
                if not isSpotCrowded(slot.stand, crowdDist) then
                    local dCarrot = carrotAnchor and (Vector2.new(slot.stand.X - carrotAnchor.X, slot.stand.Z - carrotAnchor.Z)).Magnitude or 0
                    table.insert(candidates, { stand = slot.stand, water = slot.water, edgeDist = slot.edgeDist, distCarrot = dCarrot })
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

        -- Pick the top-ranked candidate reachable on foot (skip heavy Pathfinding if already close on same bridge height)
        if typeof(fromPos) == "Vector3" and (fromPos - fzCenter).Magnitude <= 400 then
            local c1 = candidates[1]
            if (Vector2.new(c1.stand.X - fromPos.X, c1.stand.Z - fromPos.Z)).Magnitude <= 32.0 and math.abs(c1.stand.Y - fromPos.Y) <= 3.0 then
                return c1.stand, c1.water, carrotAnchor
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
                K.UnstickFromUnderVehicle(nil, { requireEnabled = true, strictInteriorOnly = true })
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
            if gearErr == "insufficient_funds" then
                K.state.travelInfo = "เงินไม่พอซื้ออุปกรณ์ ฟาม/ขาย/รับรางวัลหาเงินต่อ..."
                if (os.clock() - (K.state.lastFallbackRewardAt or 0)) >= 20 and type(K.TryRewardsOnce) == "function" then
                    K.state.lastFallbackRewardAt = os.clock()
                    pcall(K.TryRewardsOnce)
                end
                if K.HasPendingGardenWork() then
                    K.RunGardenCycle()
                    K.fish.currentSpot = nil
                    return
                end
                if hasAnyFish() or K.CountItem("Carrot") > 0 then
                    K.DriveAndSellAllTrunksAndBag()
                    return
                end
                K.state.lastError = "เงินไม่พอซื้ออุปกรณ์ — รอ/ฟามเพิ่มเงิน"
                task.wait(1.0)
                return
            end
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
            local isManualMode = (_duckEnv.DuckX_CONFIG.Manual_FishCheck == true)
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
                if _duckEnv.DuckX_CONFIG.Manual_FishCheck ~= true then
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
                if K.state.enabled and RPSet2Request and _duckEnv.DuckX_CONFIG.Manual_FishCheck ~= true then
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
    K.state.impoundSynced = false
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
    local lastWatchPos = nil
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
                    K.state.travelInfo = ""
                    K.state.phase = "ERROR"
                    K.fish.casting = false
                    K.fish.inGame = false
                    K.fish.activeToken = nil
                    K.ReleaseAllBackgroundInputs()
                    task.wait(0.6)
                else
                    local wCh = LocalPlayer.Character
                    local wHrp = wCh and wCh:FindFirstChild("HumanoidRootPart")
                    if wHrp then
                        if not lastWatchPos or (wHrp.Position - lastWatchPos).Magnitude >= 6 then
                            lastWatchPos = wHrp.Position
                            K.state.lastProgressAt = os.clock()
                        end
                    end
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
            lastWatchPos = nil
            task.wait(0.25)
        end
    end
end)

-- Auto Claim Starter Bag Rewards (NewPlayerChest -> ONLY Picco & SAIMAI 10F GT3)
do
    local starterBagBusy = false
    local STARTER_CAR_KEYS = {
        { id = "CarStarterPerm", label = "Picco" },
        { id = "CarSupercar7d", label = "SAIMAI 10F GT3" },
    }

    local function isStarterBagTerminalMsg(msg)
        if type(msg) ~= "string" or msg == "" then return false end
        local lower = msg:lower()
        return msg:find("แล้ว", 1, true) ~= nil
            or msg:find("ไม่มี", 1, true) ~= nil
            or msg:find("ปลดล็อก", 1, true) ~= nil
            or lower:find("already", 1, true) ~= nil
            or lower:find("owned", 1, true) ~= nil
    end

    local function useSkinItemVerified(itemId, displayLabel)
        local initialCount = K.CountItem(itemId)
        if initialCount <= 0 then
            return false, "not_in_bag"
        end
        local remote = UseSkinItem
        if not (remote and remote:IsA("RemoteFunction")) then
            local rr = ReplicatedStorage:FindFirstChild("RainbowRemotes")
            remote = rr and rr:FindFirstChild("UseSkinItem")
        end
        if not (remote and remote:IsA("RemoteFunction")) then
            return false, "no_use_skin_remote"
        end

        local lastMsg = ""
        local terminalErr = false
        local okUse = false
        local okRetry, reason = K.RetryUntil({
            name = "UseSkinItem:" .. tostring(itemId),
            maxAttempts = 4,
            interval = 0.45,
            maxInterval = 1.8,
            requireEnabled = false,
            requireAlive = false,
            silentError = true,
            gateKey = "UseSkinItem_" .. tostring(itemId),
            rateLimitWait = 1.2,
            verifyGoal = function()
                if okUse then return true end
                return K.CountItem(itemId) < initialCount
            end,
            action = function()
                return safeInvoke(remote, 6, itemId)
            end,
            verify = function(okCall, res)
                if okCall and type(res) == "table" and res.ok == true then
                    okUse = true
                    return true
                end
                if K.CountItem(itemId) < initialCount then
                    okUse = true
                    return true
                end
                local msg = type(res) == "table" and tostring(res.msg or res.error or "") or tostring(res or "")
                lastMsg = msg
                if isStarterBagTerminalMsg(msg) then
                    terminalErr = true
                    return false, "fatal"
                end
                return false, (msg ~= "" and msg or "invoke_failed")
            end,
        })

        if okUse or K.CountItem(itemId) < initialCount then
            K.Notify("Auto Bag Reward", "กดรับ " .. tostring(displayLabel) .. " สำเร็จ!")
            return true, "claimed"
        end
        if terminalErr then
            return false, lastMsg ~= "" and lastMsg or "terminal_skip"
        end
        return okRetry, reason or lastMsg
    end

    function K.ClaimStarterBagRewards()
        if not K.running or K.panicTriggered then return false, "stopped" end
        local cfg = getCfg()
        if cfg.Auto_Claim_Starter_Cars == false then return false, "disabled" end
        if starterBagBusy then return false, "busy" end

        starterBagBusy = true
        local summary = {
            chestOpened = false,
            claimedCars = {},
            skipped = {},
        }

        local okRun, errRun = pcall(function()
            if not LocalPlayer:FindFirstChild("PlayerData") then
                local waitUntil = os.clock() + 5
                while K.running and not K.panicTriggered and not LocalPlayer:FindFirstChild("PlayerData") and os.clock() < waitUntil do
                    task.wait(0.1)
                end
            end

            -- Step 1: Open NewPlayerChest (กล่องผู้เล่นใหม่) if available
            if K.CountItem("NewPlayerChest") > 0 then
                local chestOk = useSkinItemVerified("NewPlayerChest", "กล่องผู้เล่นใหม่")
                summary.chestOpened = chestOk == true
                if summary.chestOpened then
                    local grantDeadline = os.clock() + 2.5
                    while K.running and not K.panicTriggered and os.clock() < grantDeadline do
                        if K.CountItem("CarStarterPerm") > 0 or K.CountItem("CarSupercar7d") > 0 then
                            break
                        end
                        task.wait(0.1)
                    end
                end
            end

            -- Step 2: Claim ONLY Picco (CarStarterPerm) & 10F GT3 (CarSupercar7d)
            for _, entry in ipairs(STARTER_CAR_KEYS) do
                if not K.running or K.panicTriggered then break end
                if K.CountItem(entry.id) > 0 then
                    local okCar, carRes = useSkinItemVerified(entry.id, entry.label)
                    if okCar then
                        table.insert(summary.claimedCars, entry.id)
                    else
                        summary.skipped[entry.id] = tostring(carRes)
                    end
                end
            end

            if #summary.claimedCars > 0 then
                local keyDeadline = os.clock() + 1.5
                while K.running and not K.panicTriggered and os.clock() < keyDeadline do
                    local rawKeys = tostring(LocalPlayer:GetAttribute("SaimaiCarKeys") or "[]")
                    if rawKeys ~= "[]" and rawKeys ~= "" then
                        break
                    end
                    task.wait(0.1)
                end
                K.state.impoundSynced = false
            end
        end)

        starterBagBusy = false
        if not okRun then
            return false, tostring(errRun)
        end
        return (summary.chestOpened or #summary.claimedCars > 0), summary
    end
end

-- Startup Sequence (Step 3 -> Auto-Start Step 4)
task.spawn(function()
    task.wait(1.5)
    if not K.running or K.panicTriggered then return end

    -- 0) Apply Auto Settings & Claim NewPlayerChest + Picco / 10F GT3 first
    if K.running and not K.panicTriggered then
        pcall(K.ApplyAutoSettings, true)
    end
    if K.running and not K.panicTriggered then
        pcall(K.ClaimStarterBagRewards)
    end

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
    pcall(function() gardenPulse:Destroy() end)
end

_duckEnv._DuckX_KaitunCleanup = CleanupAll
_G._DuckX_KaitunCleanup = CleanupAll
local apiTable = {
    Start = K.StartFarm,
    Stop = function() K.StopFarm("api") end,
    Cleanup = CleanupAll,
    SafeTP = K.SafeTP,
    OpenNearestVending = K.OpenNearestVending,
    VendingBuyCart = K.VendingBuyCart,
    CloseVendingUI = K.CloseVendingUI,
    RefreshCoords = K.RefreshCoords,
    ApplyAutoSettings = K.ApplyAutoSettings,
    ClaimStarterBagRewards = K.ClaimStarterBagRewards,
    UncrouchIfNeeded = K.UncrouchIfNeeded,
    IsPlayerCrouching = K.IsPlayerCrouching,
    RunAutoAvatar = function(force) return K.RunAutoAvatar(force, false) end,
    TryRewards = K.TryRewardsOnce,
    TryTransfer = K.TryTransferOnce,
    TryDepositToSaimaiTrunk = K.TryDepositToSaimaiTrunk,
    DriveAndSellAllTrunksAndBag = K.DriveAndSellAllTrunksAndBag,
    SyncImpoundToGarage = K.SyncImpoundToGarage,
    SolveFishCheckRows = K.SolveFishCheckRows,
    UnstickFromUnderVehicle = K.UnstickFromUnderVehicle,
    BuyFuelCanAtNearestStation = K.BuyFuelCanAtNearestStation,
    FindVehicleAboveOrBlocking = K.FindVehicleAboveOrBlocking,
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
_duckEnv.DuckX_Kaitun = apiTable
_G.DuckX_Kaitun = apiTable

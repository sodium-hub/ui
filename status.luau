repeat task.wait() until game:IsLoaded()
--[[
    Saimai Town — Auto Weapon (ปากฉลาม Emo 100% / ไม้พลู Cri 100%) + Native Lunge + Fast Recover + Anti-Emo 100%
    Target PlaceId: 94073499984480
    ClientGuard-Safe Architecture:
      - ZERO Tweens, ZERO fake velocity/CFrame hijacks, NEVER modifies WalkSpeed/HipHeight/Sizes.
      - Manual-Click Safe: `__namecall` preserves `getnamecallmethod()` via `setnamecallmethod`.
      - 4 Clean Controls:
        1) Auto Detect Weapon:
           - 🎱 ไม้พลู (`bat`): Zero-miss `batHeadCrit` (up to 8 checks), target/camLook snap,
             head-only `meleeContact` block (still breaks heals), 360° grace & swing `SaimaiFaceOrient`.
           - 🦈 ปากฉลาม (`knife`): Continuous smart `autoEmoHold` arming & `__namecall` shield
             for 100% `KnifeExecFront`/`KnifeExecRear` executions + snap + swing `SaimaiFaceOrient`.
        2) 🚀 พุ่งเนียน (ใช้ระบบเกมล้วน): Adaptive native lunge (`5.2..13.5m` Run-Lunge,
           `13.5..22m` M180/180 spin-dash + `spinBoostEngage`/`retargetBoost` -> `retargetHoming`).
        3) ⚡ รีตัวไว: Instant `stunRecover`, skip `"landAnim"`, ragdoll stand-up reset, auto-revive.
        4) 😈 กัน Emo 100%: 22m `SaimaiAiming` stagger shield, face Knife stalkers, Knife dodge/hop.
]]

if type(_G.__SM_CritCleanup) == "function" then
    pcall(_G.__SM_CritCleanup)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

local PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 15)
local CombatRemote = ReplicatedStorage:WaitForChild("CombatRemote", 15)
local DeathRemote = ReplicatedStorage:FindFirstChild("SaimaiDeathRemote")
if not CombatRemote then
    warn("[Saimai Cri100] Missing CombatRemote")
    return
end

local VEC_ZERO = Vector3.zero
local VEC_FWD = Vector3.new(0, 0, -1)
local SAFE_ZONE_RAD_SQ = 220 * 220

local hasSetIdentity = (type(setthreadidentity) == "function")
local function safeIdentity()
    if hasSetIdentity then
        pcall(setthreadidentity, 8)
    end
end

local function getUiRoot()
    safeIdentity()
    local okCg, cg = pcall(function() return game:GetService("CoreGui") end)
    if okCg and cg then
        return cg
    end
    if type(gethui) == "function" then
        local okHui, hui = pcall(gethui)
        if okHui and hui then
            return hui
        end
    end
    return PlayerGui
end

local uiRoot = getUiRoot()
if not uiRoot then
    warn("[Saimai Cri100] Missing UI root")
    return
end

local realFireServer = CombatRemote.FireServer
local realDeathFire = DeathRemote and DeathRemote.FireServer or nil

-- ============================================================================
-- Configuration & Live State
-- ============================================================================
local active = true
local connections = {}
local oldNamecall = nil
local hookWrapper = nil
local hookInstalled = false
local RENDER_BIND_NAME = "SM_Cri100EmoBind"

local RANGE_PRESETS = { 8, 15, 22 }
local FRONT_CONE_DOT = 0.173648 -- SaimaiCamera.luau checkLiveBatHeadCrit (cos ~80 deg)

local state = {
    -- Master switches (Auto Weapon Cri/Emo 100% + Native Game Lunge + Fast Recover + Anti-Emo 100%)
    critEnabled = true,       -- Auto Detect Weapon: bat=Cri100%, knife=Emo100%
    nativeDash = true,        -- Pure native game lunge (Bat/Knife RunAttack / M180 / spinBoostEngage / retargetBoost)
    fastRecover = true,       -- Instant stunRecover + landAnim skip + ragdoll snap + auto-revive
    antiEmo = true,           -- 5-Layer Anti-Emo 100% (AimGuard + Anti-Backstab + Knife Dodge/Hop + Exec Cancel)
    infStamina = true,        -- Native SaimaiInfStamina flag (game client keeps Stamina=100 & ignores server sync)

    showHighlight = true,
    rangeIdx = 3,             -- 1=8m, 2=15m, 3=22m
    minimized = false,

    critsLanded = 0,
    emosLanded = 0,
    bodyLanded = 0,
    swingsTracked = 0,
    dashesTriggered = 0,
    fastRecovers = 0,
    emosBlocked = 0,
}

local swingState = {
    active = false,
    clip = "",
    startT = 0,
    dur = 0.6,
    homingDur = 0.3,
    earliestCritT = 0.05,
    bodyFallbackT = 0.48,
    maxCritRange = 5.8,
    swingNonce = nil,
    target = nil,
    critSent = false,
    meleeSent = false,
    critAttempts = 0,
    lastCritFireT = 0,
    lastFireDist = math.huge,
    lastFireInCone = false,
    critConfirmed = false,
    critCounted = false,
    bodyCounted = false,
    actionBusyUntil = 0,
}

local emoDefenseState = {
    knifeAttacker = nil,
    knifeThreatUntil = 0,
    batAttacker = nil,
    batThreatUntil = 0,
    lastDodgeT = 0,
    holdingDodge = false,
    holdSide = "L",
    lastJumpT = 0,
    lastStancePushT = 0,
    lastEmoCountT = 0,
}

local recoveryState = {
    stunEnd = 0,
    lastRetryReviveT = 0,
}

local deathState = {
    isDead = (LocalPlayer:GetAttribute("SaimaiDead") == true),
    reviveReadyAt = 0,
    reviveSent = false,
    beingRevived = false,
    matchBlocked = false,
    lastClearPedT = 0,
    listenerBound = false,
}

local lastStunRecoverT = 0
local lastManualClickT = 0
local currentTargetInfo = nil
local currentEmoInfo = nil
local altEmoModel = nil
local lastEmoLandedT = 0
local emoReEdgeUntil = 0
local lastEmoReEdgeT = 0
local emoLockStartT = 0
local emoAltToggle = false
local emoCycleT = 0
local nearestThreatDist = math.huge
local nearestKnifeInfo = nil
local nearestBatInfo = nil
local currentHighlight = nil
local currentHighlightTarget = nil
local currentHighlightInRange = nil
local orientMode = "none" -- "none" | "crit" | "antiEmo" | "hardHead"
local lastSteppedT = os.clock()
local knifeForcedAim = false

local knifeSwing = {
    active = false,
    startT = 0,
    dur = 0.6,
    homingDur = 0.3,
    earliestT = 0.14,
    latestT = 0.72,
    swingNonce = nil,
    target = nil,
    meleeSent = false,
    confirmed = false,
    counterUntil = 0,
}

local autoEmoState = {
    armed = false,
    target = nil,
    lastSentT = 0,
}
local autoEmoPayload = { active = false, target = nil }

local knifeDodgeState = {
    active = false,
    side = "C",
    lastSentT = 0,
}
local knifeDodgePayload = { active = false, side = "C" }
local stancePushPayload = { aiming = true, moving = false, stealth = false, locoMode = "idle" }

local function getMoveDodgeSide()
    if UserInputService:IsKeyDown(Enum.KeyCode.A) then return "L" end
    if UserInputService:IsKeyDown(Enum.KeyCode.D) then return "R" end
    return "C"
end

local function setAutoEmoHold(shouldArm, tgtModel, forceResend, refreshSec)
    local wantArm = (shouldArm == true) and (tgtModel ~= nil)
    local wantTgt = wantArm and tgtModel or nil
    local now = os.clock()
    local cd = refreshSec or 0.14
    if not forceResend and autoEmoState.armed == wantArm and autoEmoState.target == wantTgt then
        if not wantArm or (now - autoEmoState.lastSentT) < cd then
            return
        end
    end
    if forceResend and autoEmoState.armed == wantArm and autoEmoState.target == wantTgt and (now - autoEmoState.lastSentT) < 0.04 then
        return
    end
    autoEmoState.armed = wantArm
    autoEmoState.target = wantTgt
    autoEmoState.lastSentT = now
    autoEmoPayload.active = wantArm
    autoEmoPayload.target = wantTgt
    pcall(realFireServer, CombatRemote, "autoEmoHold", autoEmoPayload)
end

local function setKnifeDodgeHold(shouldHold, side, forceResend, refreshSec)
    local wantHold = (shouldHold == true)
    local wantSide = wantHold and (side or "C") or "C"
    local now = os.clock()
    local cd = refreshSec or 0.16
    if not forceResend and knifeDodgeState.active == wantHold and knifeDodgeState.side == wantSide then
        if not wantHold or (now - knifeDodgeState.lastSentT) < cd then
            return
        end
    end
    if forceResend and knifeDodgeState.active == wantHold and knifeDodgeState.side == wantSide and (now - knifeDodgeState.lastSentT) < 0.04 then
        return
    end
    knifeDodgeState.active = wantHold
    knifeDodgeState.side = wantSide
    knifeDodgeState.lastSentT = now
    knifeDodgePayload.active = wantHold
    knifeDodgePayload.side = wantSide
    pcall(realFireServer, CombatRemote, "dodgeHold", knifeDodgePayload)
end

local enemyList = {}
local enemyByModel = {}
local playerCache = {}
local registryConns = {}
local scanBestBuf = {}
local scanKnifeBuf = {}
local scanBatBuf = {}
local scanEmoBuf = {}
local critCandBuf = {}

local function trackConn(c)
    if c then
        table.insert(connections, c)
    end
    return c
end

local function getLockRange()
    return RANGE_PRESETS[state.rangeIdx] or 22
end

-- Native inf-stamina: the game's own client (consumeStamina + heartbeat + staminaSync)
-- honors the LocalPlayer attribute "SaimaiInfStamina" to keep Stamina pegged at 100.
local function applyInfStamina()
    pcall(function()
        LocalPlayer:SetAttribute("SaimaiInfStamina", state.infStamina)
        if state.infStamina then
            LocalPlayer:SetAttribute("Stamina", 100)
        end
    end)
end
applyInfStamina()

-- ============================================================================
-- Event-Driven LocalPlayer, Character & Enemy Registry (Zero Per-Frame Scans)
-- ============================================================================
local myCache = {
    char = nil,
    hrp = nil,
    hum = nil,
    fo = nil,
    weapon = tostring(LocalPlayer:GetAttribute("SaimaiWeapon") or "fist"),
    dead = (LocalPlayer:GetAttribute("SaimaiDead") == true),
    inLobby = (LocalPlayer:GetAttribute("SaimaiInLobby") == true),
    relaxSafe = (LocalPlayer:GetAttribute("SaimaiRelaxSafe") == true),
    safe5v5 = (LocalPlayer:GetAttribute("Saimai5v5Safe") == true),
    matchId = LocalPlayer:GetAttribute("Saimai5v5MatchId"),
    team = LocalPlayer:GetAttribute("Saimai5v5Team"),
    stamina = tonumber(LocalPlayer:GetAttribute("Stamina") or 100) or 100,
    menuOpen = false,
    ragdoll = false,
    carried = false,
    healing = false,
    healFreeMove = false,
    reviving = false,
    aiming = false,
    textBoxFocused = (UserInputService:GetFocusedTextBox() ~= nil),
}

local function recomputeMyMenuOpen()
    myCache.menuOpen = (LocalPlayer:GetAttribute("SaimaiInventoryOpen") == true
        or LocalPlayer:GetAttribute("RainbowMenuOpen") == true
        or LocalPlayer:GetAttribute("SaimaiAdminOpen") == true
        or LocalPlayer:GetAttribute("SaimaiRoomBrowserOpen") == true
        or LocalPlayer:GetAttribute("Saimai5v5MenuOpen") == true
        or LocalPlayer:GetAttribute("SaimaiDressingOpen") == true
        or LocalPlayer:GetAttribute("SaimaiAnimBrowserOpen") == true)
end
recomputeMyMenuOpen()

trackConn(UserInputService.TextBoxFocused:Connect(function()
    myCache.textBoxFocused = true
end))
trackConn(UserInputService.TextBoxFocusReleased:Connect(function()
    myCache.textBoxFocused = (UserInputService:GetFocusedTextBox() ~= nil)
end))

local initWpn = tostring(LocalPlayer:GetAttribute("SaimaiWeapon") or "fist")
local lastCombatWeapon = (initWpn == "knife" or initWpn == "bat") and initWpn or "bat"

trackConn(LocalPlayer.AttributeChanged:Connect(function(attr)
    if attr == "SaimaiWeapon" then
        local w = tostring(LocalPlayer:GetAttribute("SaimaiWeapon") or "fist")
        myCache.weapon = w
        if w == "knife" or w == "bat" then
            lastCombatWeapon = w
        end
        if w ~= "knife" then
            knifeSwing.active = false
            setAutoEmoHold(false, nil, false)
            setKnifeDodgeHold(false, "C", false)
        end
    elseif attr == "SaimaiDead" then
        myCache.dead = (LocalPlayer:GetAttribute("SaimaiDead") == true)
    elseif attr == "SaimaiInLobby" then
        myCache.inLobby = (LocalPlayer:GetAttribute("SaimaiInLobby") == true)
    elseif attr == "SaimaiRelaxSafe" then
        myCache.relaxSafe = (LocalPlayer:GetAttribute("SaimaiRelaxSafe") == true)
    elseif attr == "Saimai5v5Safe" then
        myCache.safe5v5 = (LocalPlayer:GetAttribute("Saimai5v5Safe") == true)
    elseif attr == "Saimai5v5MatchId" then
        myCache.matchId = LocalPlayer:GetAttribute("Saimai5v5MatchId")
    elseif attr == "Saimai5v5Team" then
        myCache.team = LocalPlayer:GetAttribute("Saimai5v5Team")
    elseif attr == "Stamina" then
        myCache.stamina = tonumber(LocalPlayer:GetAttribute("Stamina") or 100) or 100
    elseif attr == "SaimaiInventoryOpen" or attr == "RainbowMenuOpen" or attr == "SaimaiAdminOpen"
        or attr == "SaimaiRoomBrowserOpen" or attr == "Saimai5v5MenuOpen"
        or attr == "SaimaiDressingOpen" or attr == "SaimaiAnimBrowserOpen" then
        recomputeMyMenuOpen()
    end
end))

local myCharConns = {}
local function clearMyCharConns()
    for i = #myCharConns, 1, -1 do
        local c = myCharConns[i]
        myCharConns[i] = nil
        pcall(function() c:Disconnect() end)
    end
end

local function bindMyHRP(hrp)
    myCache.hrp = hrp
    myCache.fo = hrp and hrp:FindFirstChild("SaimaiFaceOrient") or nil
    if not hrp then return end
    table.insert(myCharConns, hrp.ChildAdded:Connect(function(ch)
        if ch.Name == "SaimaiFaceOrient" then
            myCache.fo = ch
        end
    end))
    table.insert(myCharConns, hrp.ChildRemoved:Connect(function(ch)
        if ch == myCache.fo then
            myCache.fo = nil
        end
    end))
end

local function bindMyChar(ch)
    clearMyCharConns()
    myCache.char = ch
    myCache.hrp = nil
    myCache.hum = nil
    myCache.fo = nil
    myCache.ragdoll = false
    myCache.carried = false
    myCache.healing = false
    myCache.healFreeMove = false
    myCache.reviving = false
    myCache.aiming = false
    if not ch then return end

    myCache.hum = ch:FindFirstChildOfClass("Humanoid")
    bindMyHRP(ch:FindFirstChild("HumanoidRootPart"))
    myCache.ragdoll = (ch:GetAttribute("SaimaiRagdoll") == true)
    myCache.carried = (ch:GetAttribute("SaimaiCarried") == true)
    myCache.healing = (ch:GetAttribute("SaimaiHealing") == true)
    myCache.healFreeMove = (ch:GetAttribute("SaimaiHealFreeMove") == true)
    myCache.reviving = (ch:GetAttribute("SaimaiReviving") == true)
    myCache.aiming = (ch:GetAttribute("SaimaiAiming") == true)

    table.insert(myCharConns, ch.ChildAdded:Connect(function(child)
        if child.Name == "HumanoidRootPart" then
            bindMyHRP(child)
        elseif child:IsA("Humanoid") then
            myCache.hum = child
        end
    end))
    table.insert(myCharConns, ch.ChildRemoved:Connect(function(child)
        if child == myCache.hrp then
            myCache.hrp = nil
            myCache.fo = nil
        elseif child == myCache.hum then
            myCache.hum = nil
        end
    end))
    table.insert(myCharConns, ch.AttributeChanged:Connect(function(attr)
        if attr == "SaimaiRagdoll" then
            myCache.ragdoll = (ch:GetAttribute("SaimaiRagdoll") == true)
        elseif attr == "SaimaiCarried" then
            myCache.carried = (ch:GetAttribute("SaimaiCarried") == true)
        elseif attr == "SaimaiHealing" then
            myCache.healing = (ch:GetAttribute("SaimaiHealing") == true)
        elseif attr == "SaimaiHealFreeMove" then
            myCache.healFreeMove = (ch:GetAttribute("SaimaiHealFreeMove") == true)
        elseif attr == "SaimaiReviving" then
            myCache.reviving = (ch:GetAttribute("SaimaiReviving") == true)
        elseif attr == "SaimaiAiming" then
            myCache.aiming = (ch:GetAttribute("SaimaiAiming") == true)
        end
    end))
end

bindMyChar(LocalPlayer.Character)

local function isMenuOrBusy()
    if myCache.textBoxFocused or myCache.dead or myCache.inLobby or myCache.menuOpen then
        return true
    end
    local ch = myCache.char
    if not ch or ch.Parent == nil then
        return true
    end
    if myCache.ragdoll or myCache.carried or (myCache.healing and not myCache.healFreeMove) or myCache.reviving then
        return true
    end
    local hum = myCache.hum
    if not hum or hum.Health <= 0 then
        return true
    end
    return false
end

local function isRelaxSafeNow()
    if myCache.relaxSafe or myCache.safe5v5 then
        return true
    end
    local hrp = myCache.hrp
    if hrp then
        local p = hrp.Position
        local dx = p.X - 0
        local dz = p.Z - 6000
        if (dx * dx + dz * dz) < SAFE_ZONE_RAD_SQ then
            return true
        end
    end
    return false
end

local function isAirborneNow()
    local hum = myCache.hum
    if not hum then return false end
    local st = hum:GetState()
    if st == Enum.HumanoidStateType.Jumping or st == Enum.HumanoidStateType.Freefall or hum.Jump then
        return true
    end
    local hrp = myCache.hrp
    if hrp and hum.FloorMaterial == Enum.Material.Air and math.abs(hrp.AssemblyLinearVelocity.Y) > 2.5 then
        return true
    end
    return false
end

local function removeEnemyModel(model)
    local idx = enemyByModel[model]
    if not idx then return end
    local entry = enemyList[idx]
    local lastIdx = #enemyList
    if idx ~= lastIdx then
        local moved = enemyList[lastIdx]
        enemyList[idx] = moved
        enemyByModel[moved.model] = idx
    end
    enemyList[lastIdx] = nil
    enemyByModel[model] = nil

    if entry and entry.conns then
        for i = #entry.conns, 1, -1 do
            pcall(function() entry.conns[i]:Disconnect() end)
            entry.conns[i] = nil
        end
    end
end

local function registerEnemyModel(model, plr)
    if not model or model == LocalPlayer.Character or typeof(model) ~= "Instance" or not model:IsA("Model") then
        return nil
    end
    local existingIdx = enemyByModel[model]
    if existingIdx then
        local e = enemyList[existingIdx]
        if plr and not e.plr then
            e.plr = plr
            e.plrState = playerCache[plr]
        end
        return e
    end

    local conns = {}
    local entry = {
        model = model,
        plr = plr,
        plrState = plr and playerCache[plr] or nil,
        hrp = model:FindFirstChild("HumanoidRootPart"),
        head = model:FindFirstChild("Head"),
        hum = model:FindFirstChildOfClass("Humanoid"),
        hasKnifePart = (model:FindFirstChild("SaimaiKnife") ~= nil),
        hasBatPart = (model:FindFirstChild("SaimaiBat") ~= nil),
        safe5v5 = (model:GetAttribute("Saimai5v5Safe") == true),
        relaxSafe = (model:GetAttribute("SaimaiRelaxSafe") == true),
        spawnProt = (model:GetAttribute("SaimaiSpawnProtected") == true),
        dead = (model:GetAttribute("SaimaiDead") == true),
        healing = (model:GetAttribute("SaimaiHealing") == true),
        healFreeMove = (model:GetAttribute("SaimaiHealFreeMove") == true),
        reviving = (model:GetAttribute("SaimaiReviving") == true),
        ragdoll = (model:GetAttribute("SaimaiRagdoll") == true),
        aiming = (model:GetAttribute("SaimaiAiming") == true),
        conns = conns,
    }

    table.insert(conns, model.ChildAdded:Connect(function(ch)
        local n = ch.Name
        if n == "HumanoidRootPart" then
            entry.hrp = ch
        elseif n == "Head" then
            entry.head = ch
        elseif n == "SaimaiKnife" then
            entry.hasKnifePart = true
        elseif n == "SaimaiBat" then
            entry.hasBatPart = true
        elseif ch:IsA("Humanoid") then
            entry.hum = ch
        end
    end))
    table.insert(conns, model.ChildRemoved:Connect(function(ch)
        if ch == entry.hrp then
            entry.hrp = nil
        elseif ch == entry.head then
            entry.head = nil
        elseif ch == entry.hum then
            entry.hum = nil
        elseif ch.Name == "SaimaiKnife" then
            entry.hasKnifePart = (model:FindFirstChild("SaimaiKnife") ~= nil)
        elseif ch.Name == "SaimaiBat" then
            entry.hasBatPart = (model:FindFirstChild("SaimaiBat") ~= nil)
        end
    end))
    table.insert(conns, model.AttributeChanged:Connect(function(attr)
        if attr == "Saimai5v5Safe" then
            entry.safe5v5 = (model:GetAttribute("Saimai5v5Safe") == true)
        elseif attr == "SaimaiRelaxSafe" then
            entry.relaxSafe = (model:GetAttribute("SaimaiRelaxSafe") == true)
        elseif attr == "SaimaiSpawnProtected" then
            entry.spawnProt = (model:GetAttribute("SaimaiSpawnProtected") == true)
        elseif attr == "SaimaiDead" then
            entry.dead = (model:GetAttribute("SaimaiDead") == true)
        elseif attr == "SaimaiHealing" then
            entry.healing = (model:GetAttribute("SaimaiHealing") == true)
        elseif attr == "SaimaiHealFreeMove" then
            entry.healFreeMove = (model:GetAttribute("SaimaiHealFreeMove") == true)
        elseif attr == "SaimaiReviving" then
            entry.reviving = (model:GetAttribute("SaimaiReviving") == true)
        elseif attr == "SaimaiRagdoll" then
            entry.ragdoll = (model:GetAttribute("SaimaiRagdoll") == true)
        elseif attr == "SaimaiAiming" then
            entry.aiming = (model:GetAttribute("SaimaiAiming") == true)
        end
    end))
    table.insert(conns, model.AncestryChanged:Connect(function(_, parent)
        if not parent then
            removeEnemyModel(model)
        end
    end))

    local idx = #enemyList + 1
    enemyList[idx] = entry
    enemyByModel[model] = idx
    return entry
end

local function ensureEnemyEntry(model)
    local idx = enemyByModel[model]
    if idx then return enemyList[idx] end
    if typeof(model) ~= "Instance" or not model:IsA("Model") or model == LocalPlayer.Character then
        return nil
    end
    local plr = Players:GetPlayerFromCharacter(model)
    return registerEnemyModel(model, plr)
end

local function isEntryAlive(entry)
    local hum = entry.hum
    local hrp = entry.hrp
    local head = entry.head
    local model = entry.model
    if not hum or not hrp or not head or hrp.Parent ~= model or head.Parent ~= model or hum.Parent ~= model then
        return false
    end
    if hum.Health <= 0 then
        return false
    end
    if entry.dead or entry.safe5v5 or entry.relaxSafe or entry.spawnProt then
        return false
    end
    local pInfo = entry.plrState
    if pInfo then
        if pInfo.dead or pInfo.safe5v5 then
            return false
        end
        if myCache.matchId ~= nil and myCache.team ~= nil and pInfo.matchId == myCache.matchId and pInfo.team == myCache.team then
            return false
        end
    end
    return true
end

local function isValidEnemyModel(model)
    if not model or model == LocalPlayer.Character then
        return false
    end
    local idx = enemyByModel[model]
    if idx then
        return isEntryAlive(enemyList[idx])
    end
    if typeof(model) ~= "Instance" or not model:IsA("Model") then
        return false
    end
    if model:GetAttribute("Saimai5v5Safe") == true
        or model:GetAttribute("SaimaiRelaxSafe") == true
        or model:GetAttribute("SaimaiSpawnProtected") == true
        or model:GetAttribute("SaimaiDead") == true then
        return false
    end
    local hum = model:FindFirstChildOfClass("Humanoid")
    local hrp = model:FindFirstChild("HumanoidRootPart")
    local head = model:FindFirstChild("Head")
    return hum ~= nil and hum.Health > 0 and hrp ~= nil and head ~= nil
end

local function bindPlayer(plr)
    if plr == LocalPlayer or playerCache[plr] then return end
    local pConns = {}
    local pState = {
        dead = (plr:GetAttribute("SaimaiDead") == true),
        safe5v5 = (plr:GetAttribute("Saimai5v5Safe") == true),
        matchId = plr:GetAttribute("Saimai5v5MatchId"),
        team = plr:GetAttribute("Saimai5v5Team"),
        weapon = plr:GetAttribute("SaimaiWeapon"),
        conns = pConns,
    }
    playerCache[plr] = pState

    table.insert(pConns, plr.AttributeChanged:Connect(function(attr)
        if attr == "SaimaiDead" then
            pState.dead = (plr:GetAttribute("SaimaiDead") == true)
        elseif attr == "Saimai5v5Safe" then
            pState.safe5v5 = (plr:GetAttribute("Saimai5v5Safe") == true)
        elseif attr == "Saimai5v5MatchId" then
            pState.matchId = plr:GetAttribute("Saimai5v5MatchId")
        elseif attr == "Saimai5v5Team" then
            pState.team = plr:GetAttribute("Saimai5v5Team")
        elseif attr == "SaimaiWeapon" then
            pState.weapon = plr:GetAttribute("SaimaiWeapon")
        end
    end))
    table.insert(pConns, plr.CharacterAdded:Connect(function(ch)
        registerEnemyModel(ch, plr)
    end))
    table.insert(pConns, plr.CharacterRemoving:Connect(function(ch)
        removeEnemyModel(ch)
    end))
    if plr.Character then
        registerEnemyModel(plr.Character, plr)
    end
end

local function unbindPlayer(plr)
    if plr.Character then
        removeEnemyModel(plr.Character)
    end
    local pState = playerCache[plr]
    if pState then
        playerCache[plr] = nil
        for i = #pState.conns, 1, -1 do
            pcall(function() pState.conns[i]:Disconnect() end)
            pState.conns[i] = nil
        end
    end
end

local function bindNpcFolder(folder)
    if not folder then return end
    for _, m in ipairs(folder:GetChildren()) do
        registerEnemyModel(m, nil)
    end
    table.insert(registryConns, folder.ChildAdded:Connect(function(m)
        registerEnemyModel(m, nil)
    end))
    table.insert(registryConns, folder.ChildRemoved:Connect(function(m)
        removeEnemyModel(m)
    end))
end

for _, p in ipairs(Players:GetPlayers()) do
    bindPlayer(p)
end
table.insert(registryConns, Players.PlayerAdded:Connect(bindPlayer))
table.insert(registryConns, Players.PlayerRemoving:Connect(unbindPlayer))

for _, folderName in ipairs({ "SaimaiDummies", "SaimaiBots" }) do
    local folder = workspace:FindFirstChild(folderName)
    if folder then
        bindNpcFolder(folder)
    end
end
table.insert(registryConns, workspace.ChildAdded:Connect(function(ch)
    if ch.Name == "SaimaiDummies" or ch.Name == "SaimaiBots" then
        bindNpcFolder(ch)
    end
end))

local function cleanupRegistry()
    clearMyCharConns()
    for i = #registryConns, 1, -1 do
        pcall(function() registryConns[i]:Disconnect() end)
        registryConns[i] = nil
    end
    for plr, _ in pairs(playerCache) do
        unbindPlayer(plr)
    end
    for i = #enemyList, 1, -1 do
        removeEnemyModel(enemyList[i].model)
    end
end

-- Fast Zero-Allocation Geometry Builder (populates optional reuseBuf or returns fresh table)
local function populateGeometryFromEntry(entry, myPos, tPos, dx, dz, dist, dy, outBuf)
    local out = outBuf or {}
    local headCF = entry.head.CFrame
    local hlX, hlZ = headCF.LookVector.X, headCF.LookVector.Z
    local hlMag = math.sqrt(hlX * hlX + hlZ * hlZ)
    if hlMag < 0.001 then
        local rCF = entry.hrp.CFrame
        hlX, hlZ = rCF.LookVector.X, rCF.LookVector.Z
        hlMag = math.sqrt(hlX * hlX + hlZ * hlZ)
    end
    local headLook = (hlMag > 0.001) and Vector3.new(hlX / hlMag, 0, hlZ / hlMag) or VEC_FWD
    local invDist = (dist > 0.05) and (1 / dist) or 0
    local flatDirX = (dist > 0.05) and (dx * invDist) or 0
    local flatDirZ = (dist > 0.05) and (dz * invDist) or -1
    local frontDot = (dist > 0.1) and (headLook.X * (-flatDirX) + headLook.Z * (-flatDirZ)) or 1

    out.model = entry.model
    out.hrp = entry.hrp
    out.head = entry.head
    out.hum = entry.hum
    out.headLook = headLook
    out.dist = dist
    out.dy = dy
    out.flatDirX = flatDirX
    out.flatDirZ = flatDirZ
    out.flatDir = (dist > 0.05) and Vector3.new(flatDirX, 0, flatDirZ) or VEC_FWD
    out.frontDot = frontDot
    out.inFrontCone = (dist <= 0.42) or (frontDot >= FRONT_CONE_DOT)
    out.isHealLocked = (entry.healing and not entry.healFreeMove) or entry.reviving
    out.isRagdolled = entry.ragdoll
    out.hasKnife = entry.hasKnifePart or (entry.plrState ~= nil and entry.plrState.weapon == "knife")
    out.hasBat = entry.hasBatPart or (entry.plrState ~= nil and entry.plrState.weapon == "bat")
    out.isAiming = entry.aiming
    return out
end

local function evaluateTargetGeometry(myHRP, model, outBuf)
    if not myHRP or not model then return nil end
    local entry = ensureEnemyEntry(model)
    if not entry or not entry.hrp or not entry.head then return nil end
    local myPos = myHRP.Position
    local tPos = entry.hrp.Position
    local dx = tPos.X - myPos.X
    local dz = tPos.Z - myPos.Z
    local dist = math.sqrt(dx * dx + dz * dz)
    local dy = math.abs(tPos.Y - myPos.Y)
    return populateGeometryFromEntry(entry, myPos, tPos, dx, dz, dist, dy, outBuf)
end

-- Unified Single-Pass Environment Scanner (replaces 3 separate full scans + table.sort per frame!)
local function scanEnvironment(maxDist, preferredModel, outBestBuf, outKnifeBuf, outBatBuf, outEmoBuf)
    local myHRP = myCache.hrp
    if not myHRP then
        return nil, nil, nil, math.huge, nil, nil
    end
    local myPos = myHRP.Position
    local mx, my, mz = myPos.X, myPos.Y, myPos.Z

    local cam = workspace.CurrentCamera
    local camLookX, camLookZ = 0, -1
    if cam then
        local lv = cam.CFrame.LookVector
        local m = math.sqrt(lv.X * lv.X + lv.Z * lv.Z)
        if m > 0.01 then
            camLookX, camLookZ = lv.X / m, lv.Z / m
        end
    end

    local checkKnife = (outKnifeBuf ~= nil) or state.antiEmo
    local checkBat = (outBatBuf ~= nil) and state.antiEmo
    local checkEmo = (outEmoBuf ~= nil) and (myCache.weapon == "knife")
    local scanMax = (checkKnife or checkBat) and math.max(maxDist, 24) or maxDist
    local scanMaxSq = scanMax * scanMax
    local lockMaxSq = maxDist * maxDist

    local bestEntry, bestPos, bestDx, bestDz, bestDist, bestDy = nil, nil, 0, 0, 0, 0
    local bestScore = -math.huge

    local emoEntry, emoPos, emoDx, emoDz, emoDist, emoDy = nil, nil, 0, 0, 0, 0
    local emoScoreBest = -math.huge
    local altCloseEntry = nil
    local altCloseScore = -math.huge

    local knifeEntry, knifePos, knifeDx, knifeDz, knifeDy = nil, nil, 0, 0, 0
    local knifeDist = 22.0001

    local batEntry, batPos, batDx, batDz, batDy = nil, nil, 0, 0, 0
    local batDist = 24.0001

    local nearestThreat = math.huge

    for i = 1, #enemyList do
        local e = enemyList[i]
        if not isEntryAlive(e) then continue end

        local tPos = e.hrp.Position
        local dy = math.abs(tPos.Y - my)
        if dy > 5.2 then continue end

        local dx = tPos.X - mx
        local dz = tPos.Z - mz
        local dSq = dx * dx + dz * dz
        if dSq > scanMaxSq then continue end

        local dist = math.sqrt(dSq)
        local isHealLocked = (e.healing and not e.healFreeMove) or e.reviving
        local isRagdolled = e.ragdoll
        if dist < nearestThreat and not isRagdolled then
            nearestThreat = dist
        end

        if checkKnife and dist <= knifeDist and not isRagdolled and not isHealLocked then
            local hasKnife = e.hasKnifePart or (e.plrState ~= nil and e.plrState.weapon == "knife")
            if hasKnife then
                knifeDist = dist
                knifeEntry = e
                knifePos = tPos
                knifeDx = dx
                knifeDz = dz
                knifeDy = dy
            end
        end

        if checkBat and dist <= batDist and not isRagdolled and not isHealLocked then
            local hasBat = e.hasBatPart or (e.plrState ~= nil and e.plrState.weapon == "bat")
            if hasBat then
                batDist = dist
                batEntry = e
                batPos = tPos
                batDx = dx
                batDz = dz
                batDy = dy
            end
        end

        if dSq <= lockMaxSq then
            local invDist = (dist > 0.1) and (1 / dist) or 0
            local dirX = (dist > 0.1) and (dx * invDist) or 0
            local dirZ = (dist > 0.1) and (dz * invDist) or -1
            local aimDot = (dist > 0.1) and (camLookX * dirX + camLookZ * dirZ) or 1

            local tFaceDot = 1
            if dist > 0.42 then
                local hcf = e.head.CFrame
                local hx, hz = hcf.LookVector.X, hcf.LookVector.Z
                local hm = math.sqrt(hx * hx + hz * hz)
                if hm > 0.001 then
                    tFaceDot = (hx / hm) * (-dirX) + (hz / hm) * (-dirZ)
                end
            end

            local score = aimDot * 135 - dist * 7
            if not isHealLocked then score += 380 end
            if not isRagdolled then score += 260 end
            if dist <= 5.8 then score += 190 end
            if e.model == preferredModel then score += 210 end
            if dist <= 0.42 or tFaceDot >= FRONT_CONE_DOT then
                score += 90
            end

            if score > bestScore then
                bestScore = score
                bestEntry = e
                bestPos = tPos
                bestDx = dx
                bestDz = dz
                bestDist = dist
                bestDy = dy
            end

            if checkEmo and not isRagdolled then
                local hum = e.hum
                local hp = hum and hum.Health or 100
                local maxHp = hum and hum.MaxHealth or 100
                local hpRatio = (maxHp > 0) and (hp / maxHp) or 1

                local es = aimDot * 45 - dist * 24
                if dist <= 3.8 then
                    es += 1200
                elseif dist <= 6.5 then
                    es += 720
                elseif dist <= 10.5 then
                    es += 320
                end
                if tFaceDot <= 0.15 then
                    es += 380
                end
                if hp <= 75 or hpRatio <= 0.75 then
                    es += 320
                end
                if hp <= 45 or hpRatio <= 0.45 then
                    es += 140
                end
                if not isHealLocked then
                    es += 260
                end
                if not e.aiming then
                    es += 90
                end
                if e.model == preferredModel then
                    es += 60
                end

                if es > emoScoreBest then
                    if emoEntry ~= nil and emoDist <= 5.0 then
                        altCloseEntry = emoEntry
                        altCloseScore = emoScoreBest
                    end
                    emoScoreBest = es
                    emoEntry = e
                    emoPos = tPos
                    emoDx = dx
                    emoDz = dz
                    emoDist = dist
                    emoDy = dy
                elseif dist <= 5.0 and es > altCloseScore then
                    altCloseScore = es
                    altCloseEntry = e
                end
            end
        end
    end

    local bestGeom = bestEntry and populateGeometryFromEntry(bestEntry, myPos, bestPos, bestDx, bestDz, bestDist, bestDy, outBestBuf) or nil
    local knifeGeom = (outKnifeBuf and knifeEntry) and populateGeometryFromEntry(knifeEntry, myPos, knifePos, knifeDx, knifeDz, knifeDist, knifeDy, outKnifeBuf) or nil
    local batGeom = (outBatBuf and batEntry) and populateGeometryFromEntry(batEntry, myPos, batPos, batDx, batDz, batDist, batDy, outBatBuf) or nil
    local emoGeom = (outEmoBuf and emoEntry) and populateGeometryFromEntry(emoEntry, myPos, emoPos, emoDx, emoDz, emoDist, emoDy, outEmoBuf) or nil
    local altModel = (altCloseEntry and altCloseEntry ~= emoEntry) and altCloseEntry.model or nil
    return bestGeom, knifeGeom, batGeom, nearestThreat, emoGeom, altModel
end

local function findBestTarget(maxDist, preferredModel)
    local best = scanEnvironment(maxDist, preferredModel, nil, nil)
    return best
end

local function findNearestKnifeThreat(maxDist)
    local myHRP = myCache.hrp
    if not myHRP then return nil end
    local myPos = myHRP.Position
    local mx, my, mz = myPos.X, myPos.Y, myPos.Z
    local maxSq = maxDist * maxDist
    local closestEntry, cPos, cDx, cDz, cDy = nil, nil, 0, 0, 0
    local closestDist = maxDist + 0.0001

    for i = 1, #enemyList do
        local e = enemyList[i]
        if not isEntryAlive(e) or e.ragdoll or (e.healing and not e.healFreeMove) or e.reviving then continue end
        local hasKnife = e.hasKnifePart or (e.plrState ~= nil and e.plrState.weapon == "knife")
        if not hasKnife then continue end
        local tPos = e.hrp.Position
        local dy = math.abs(tPos.Y - my)
        if dy > 5.2 then continue end
        local dx = tPos.X - mx
        local dz = tPos.Z - mz
        local dSq = dx * dx + dz * dz
        if dSq <= maxSq then
            local dist = math.sqrt(dSq)
            if dist <= closestDist then
                closestDist = dist
                closestEntry = e
                cPos = tPos
                cDx = dx
                cDz = dz
                cDy = dy
            end
        end
    end
    return closestEntry and populateGeometryFromEntry(closestEntry, myPos, cPos, cDx, cDz, closestDist, cDy) or nil
end

local function findCritWindowTarget(maxCritRange, preferredModel, outBuf, allowHealing)
    local myHRP = myCache.hrp
    if not myHRP then return nil end
    local myPos = myHRP.Position
    local mx, my, mz = myPos.X, myPos.Y, myPos.Z
    local maxSq = maxCritRange * maxCritRange

    local bestEntry, bestPos, bestDx, bestDz, bestDist, bestDy = nil, nil, 0, 0, 0, 0
    local bestScore = -math.huge

    for i = 1, #enemyList do
        local e = enemyList[i]
        if not isEntryAlive(e) or e.ragdoll or ((not allowHealing) and ((e.healing and not e.healFreeMove) or e.reviving)) then continue end
        local tPos = e.hrp.Position
        local dy = math.abs(tPos.Y - my)
        if dy > 4.2 then continue end
        local dx = tPos.X - mx
        local dz = tPos.Z - mz
        local dSq = dx * dx + dz * dz
        if dSq > maxSq then continue end

        local dist = math.sqrt(dSq)
        local sc = -dist * 1.5
        if e.model == preferredModel then sc += 120 end
        if dist <= 0.42 then
            sc += 220
        else
            local invD = 1 / dist
            local hcf = e.head.CFrame
            local hx, hz = hcf.LookVector.X, hcf.LookVector.Z
            local hm = math.sqrt(hx * hx + hz * hz)
            if hm > 0.001 and ((hx / hm) * (-(dx * invD)) + (hz / hm) * (-(dz * invD))) >= FRONT_CONE_DOT then
                sc += 220
            end
        end
        if sc > bestScore then
            bestScore = sc
            bestEntry = e
            bestPos = tPos
            bestDx = dx
            bestDz = dz
            bestDist = dist
            bestDy = dy
        end
    end
    return bestEntry and populateGeometryFromEntry(bestEntry, myPos, bestPos, bestDx, bestDz, bestDist, bestDy, outBuf) or nil
end

-- ============================================================================
-- Visual Target Highlight (CoreGui, Dirty-Checked)
-- ============================================================================
local HL_GREEN_FILL = Color3.fromRGB(34, 197, 94)
local HL_GREEN_OUTLINE = Color3.fromRGB(134, 239, 172)
local HL_PURP_FILL = Color3.fromRGB(147, 51, 234)
local HL_PURP_OUTLINE = Color3.fromRGB(216, 180, 254)

local function clearHighlight()
    if currentHighlight then
        pcall(function() currentHighlight:Destroy() end)
        currentHighlight = nil
        currentHighlightTarget = nil
        currentHighlightInRange = nil
    end
end

local function updateTargetHighlight(targetInfo)
    if not active or not state.showHighlight or not targetInfo then
        if currentHighlight then
            clearHighlight()
        end
        return
    end
    local model = targetInfo.model
    local inRange = (targetInfo.dist <= 5.8)
    if currentHighlightTarget ~= model or not currentHighlight or not currentHighlight.Parent then
        clearHighlight()
        safeIdentity()
        local hl = Instance.new("Highlight")
        hl.Name = "__SM_CritTargetHL"
        hl.Adornee = model
        hl.FillTransparency = 0.84
        hl.OutlineTransparency = 0.18
        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        hl.FillColor = inRange and HL_GREEN_FILL or HL_PURP_FILL
        hl.OutlineColor = inRange and HL_GREEN_OUTLINE or HL_PURP_OUTLINE
        hl.Parent = uiRoot
        currentHighlight = hl
        currentHighlightTarget = model
        currentHighlightInRange = inRange
        return
    end

    if currentHighlightInRange ~= inRange then
        currentHighlightInRange = inRange
        currentHighlight.FillColor = inRange and HL_GREEN_FILL or HL_PURP_FILL
        currentHighlight.OutlineColor = inRange and HL_GREEN_OUTLINE or HL_PURP_OUTLINE
    end
end

-- ============================================================================
-- Clean 3-Control Draggable HUD (1 Button Cri 100% + Fast Recover + Anti-Emo)
-- ============================================================================
for _, container in ipairs({ uiRoot, PlayerGui }) do
    if container then
        local oldHud = container:FindFirstChild("SaimaiCritHUD")
        if oldHud then pcall(function() oldHud:Destroy() end) end
        local oldHl = container:FindFirstChild("__SM_CritTargetHL")
        if oldHl then pcall(function() oldHl:Destroy() end) end
    end
end

safeIdentity()

local hudGui = Instance.new("ScreenGui")
hudGui.Name = "SaimaiCritHUD"
hudGui.ResetOnSpawn = false
hudGui.IgnoreGuiInset = true
hudGui.DisplayOrder = 990
hudGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
hudGui.Parent = uiRoot

local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.AnchorPoint = Vector2.new(1, 0)
mainFrame.Position = UDim2.new(1, -20, 0, 74)
mainFrame.Size = UDim2.fromOffset(330, 217)
mainFrame.BackgroundColor3 = Color3.fromRGB(14, 11, 24)
mainFrame.BorderSizePixel = 0
mainFrame.Parent = hudGui

Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 12)
local ms = Instance.new("UIStroke")
ms.Color = Color3.fromRGB(34, 197, 94)
ms.Thickness = 1.2
ms.Transparency = 0.35
ms.Parent = mainFrame

local mList = Instance.new("UIListLayout")
mList.SortOrder = Enum.SortOrder.LayoutOrder
mList.Parent = mainFrame

local header = Instance.new("Frame")
header.LayoutOrder = 1
header.Size = UDim2.new(1, 0, 0, 34)
header.BackgroundColor3 = Color3.fromRGB(24, 18, 42)
header.BorderSizePixel = 0
header.Parent = mainFrame
Instance.new("UICorner", header).CornerRadius = UDim.new(0, 12)

local hmask = Instance.new("Frame")
hmask.AnchorPoint = Vector2.new(0, 1)
hmask.Position = UDim2.new(0, 0, 1, 0)
hmask.Size = UDim2.new(1, 0, 0, 10)
hmask.BackgroundColor3 = Color3.fromRGB(24, 18, 42)
hmask.BorderSizePixel = 0
hmask.Parent = header

local titleLbl = Instance.new("TextLabel")
titleLbl.BackgroundTransparency = 1
titleLbl.Position = UDim2.fromOffset(10, 0)
titleLbl.Size = UDim2.new(1, -128, 1, 0)
titleLbl.Font = Enum.Font.GothamBold
titleLbl.Text = "🎯 Saimai · Cri 100%"
titleLbl.TextColor3 = Color3.fromRGB(248, 240, 255)
titleLbl.TextSize = 12
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
titleLbl.Parent = header

local function makeHdrBtn(txt, rightOff, w, bg, sz)
    local b = Instance.new("TextButton")
    b.AnchorPoint = Vector2.new(1, 0.5)
    b.Position = UDim2.new(1, -rightOff, 0.5, 0)
    b.Size = UDim2.fromOffset(w, 22)
    b.BackgroundColor3 = bg
    b.Font = Enum.Font.GothamBold
    b.Text = txt
    b.TextColor3 = Color3.fromRGB(240, 236, 250)
    b.TextSize = sz or 12
    b.Parent = header
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local rangeHdrBtn = makeHdrBtn("22m", 83, 32, Color3.fromRGB(59, 44, 96), 10)
local espHdrBtn = makeHdrBtn("👁", 58, 22, Color3.fromRGB(15, 118, 110), 12)
local minBtn = makeHdrBtn("−", 33, 22, Color3.fromRGB(48, 40, 72), 12)
local closeBtn = makeHdrBtn("×", 8, 22, Color3.fromRGB(150, 42, 62), 12)

local body = Instance.new("Frame")
body.LayoutOrder = 2
body.Size = UDim2.new(1, 0, 0, 183)
body.BackgroundTransparency = 1
body.Parent = mainFrame

local bPad = Instance.new("UIPadding")
bPad.PaddingTop = UDim.new(0, 8)
bPad.PaddingBottom = UDim.new(0, 9)
bPad.PaddingLeft = UDim.new(0, 10)
bPad.PaddingRight = UDim.new(0, 10)
bPad.Parent = body

local bList = Instance.new("UIListLayout")
bList.SortOrder = Enum.SortOrder.LayoutOrder
bList.Padding = UDim.new(0, 6)
bList.Parent = body

local targetBox = Instance.new("Frame")
targetBox.LayoutOrder = 1
targetBox.Size = UDim2.new(1, 0, 0, 44)
targetBox.BackgroundColor3 = Color3.fromRGB(24, 20, 38)
targetBox.BorderSizePixel = 0
targetBox.Parent = body
Instance.new("UICorner", targetBox).CornerRadius = UDim.new(0, 9)
local targetStroke = Instance.new("UIStroke")
targetStroke.Color = Color3.fromRGB(70, 58, 102)
targetStroke.Thickness = 1.2
targetStroke.Parent = targetBox

local tPad = Instance.new("UIPadding")
tPad.PaddingLeft = UDim.new(0, 9)
tPad.PaddingRight = UDim.new(0, 9)
tPad.PaddingTop = UDim.new(0, 5)
tPad.PaddingBottom = UDim.new(0, 5)
tPad.Parent = targetBox

local targetMainLbl = Instance.new("TextLabel")
targetMainLbl.Size = UDim2.new(1, 0, 0, 18)
targetMainLbl.BackgroundTransparency = 1
targetMainLbl.Font = Enum.Font.GothamBold
targetMainLbl.Text = "🔎 ไม่มีเป้าหมายในระยะ"
targetMainLbl.TextColor3 = Color3.fromRGB(238, 232, 252)
targetMainLbl.TextSize = 12
targetMainLbl.TextXAlignment = Enum.TextXAlignment.Left
targetMainLbl.TextTruncate = Enum.TextTruncate.AtEnd
targetMainLbl.Parent = targetBox

local targetSubLbl = Instance.new("TextLabel")
targetSubLbl.Position = UDim2.fromOffset(0, 18)
targetSubLbl.Size = UDim2.new(1, 0, 0, 16)
targetSubLbl.BackgroundTransparency = 1
targetSubLbl.Font = Enum.Font.Gotham
targetSubLbl.Text = "Cri 100% + รีตัวไว + กัน Emo 100%"
targetSubLbl.TextColor3 = Color3.fromRGB(172, 160, 205)
targetSubLbl.TextSize = 10
targetSubLbl.TextXAlignment = Enum.TextXAlignment.Left
targetSubLbl.TextTruncate = Enum.TextTruncate.AtEnd
targetSubLbl.Parent = targetBox

-- 2x2 Clean Button Grid (Cri 100% + Native Lunge + Fast Recover + Anti-Emo 100%)
local gridFrame = Instance.new("Frame")
gridFrame.LayoutOrder = 2
gridFrame.Size = UDim2.new(1, 0, 0, 94)
gridFrame.BackgroundTransparency = 1
gridFrame.Parent = body

local gLayout = Instance.new("UIGridLayout")
gLayout.CellSize = UDim2.new(0.5, -3, 0, 28)
gLayout.CellPadding = UDim2.fromOffset(6, 5)
gLayout.SortOrder = Enum.SortOrder.LayoutOrder
gLayout.Parent = gridFrame

local function makeGridBtn(order, text)
    local b = Instance.new("TextButton")
    b.LayoutOrder = order
    b.BackgroundColor3 = Color3.fromRGB(36, 31, 56)
    b.AutoButtonColor = true
    b.Font = Enum.Font.GothamBold
    b.Text = text
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.TextSize = 10
    b.Parent = gridFrame
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 7)
    return b
end

local criBtn = makeGridBtn(1, "🎯 Cri 100%: ON")
local dashBtn = makeGridBtn(2, "🚀 พุ่งเนียน: ON")
local recoverBtn = makeGridBtn(3, "⚡ รีตัวไว: ON")
local antiEmoBtn = makeGridBtn(4, "🛡️ หัวแข็ง+Emo: ON")
local stamBtn = makeGridBtn(5, "🔋 Stamina ∞: ON")

local footerLbl = Instance.new("TextLabel")
footerLbl.LayoutOrder = 3
footerLbl.Size = UDim2.new(1, 0, 0, 16)
footerLbl.BackgroundTransparency = 1
footerLbl.Font = Enum.Font.GothamMedium
footerLbl.Text = "คริ: 0/0 | พุ่ง: 0 | รีไว: 0 | กันEmo: 0"
footerLbl.TextColor3 = Color3.fromRGB(168, 156, 204)
footerLbl.TextSize = 10
footerLbl.TextXAlignment = Enum.TextXAlignment.Left
footerLbl.TextTruncate = Enum.TextTruncate.AtEnd
footerLbl.Parent = body

-- Dragging
do
    local dragging = false
    local dragStart, startPos
    trackConn(header.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = mainFrame.Position
        end
    end))
    trackConn(UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            mainFrame.Position = UDim2.new(
                startPos.X.Scale,
                startPos.X.Offset + delta.X,
                startPos.Y.Scale,
                startPos.Y.Offset + delta.Y
            )
        end
    end))
    trackConn(UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))
end

local CLR_ON_CRI = Color3.fromRGB(22, 163, 74)
local CLR_ON_KNIFE = Color3.fromRGB(225, 29, 72)
local CLR_ON_FIST = Color3.fromRGB(180, 83, 9)
local CLR_ON_DASH = Color3.fromRGB(79, 70, 229)
local CLR_ON_REC = Color3.fromRGB(13, 148, 136)
local CLR_ON_EMO = Color3.fromRGB(147, 51, 234)
local CLR_ON_STAM = Color3.fromRGB(234, 179, 8)
local CLR_OFF_BG = Color3.fromRGB(36, 31, 56)
local CLR_WHITE = Color3.fromRGB(255, 255, 255)
local CLR_OFF_TXT = Color3.fromRGB(210, 202, 232)
local CLR_ESP_ON = Color3.fromRGB(15, 118, 110)
local CLR_ESP_OFF = Color3.fromRGB(48, 40, 72)

local CLR_SUB_WARN = Color3.fromRGB(251, 191, 36)
local CLR_STROKE_WARN = Color3.fromRGB(217, 119, 6)
local CLR_SUB_CRIT = Color3.fromRGB(134, 239, 172)
local CLR_STROKE_CRIT = Color3.fromRGB(34, 197, 94)
local CLR_SUB_KNIFE = Color3.fromRGB(253, 164, 175)
local CLR_STROKE_KNIFE = Color3.fromRGB(225, 29, 72)
local CLR_SUB_DASH = Color3.fromRGB(165, 180, 252)
local CLR_SUB_LOCK = Color3.fromRGB(216, 180, 254)
local CLR_SUB_IDLE = Color3.fromRGB(172, 160, 205)
local CLR_STROKE_IDLE = Color3.fromRGB(70, 58, 102)

local uiCache = {
    titleTxt = nil, criTxt = nil, criBg = nil, criFg = nil,
    dash = nil, rec = nil, emo = nil, stam = nil,
    rangeTxt = nil, espOn = nil,
    mainTxt = nil, subTxt = nil, subClr = nil, strokeClr = nil, footerTxt = nil,
}

local function styleToggle(btn, isOn, onText, offText, onColor)
    if isOn then
        btn.Text = onText
        btn.BackgroundColor3 = onColor
        btn.TextColor3 = CLR_WHITE
    else
        btn.Text = offText
        btn.BackgroundColor3 = CLR_OFF_BG
        btn.TextColor3 = CLR_OFF_TXT
    end
end

local function refreshUI()
    local weapon = myCache.weapon
    local isBat = (weapon == "bat")
    local isKnife = (weapon == "knife")
    local knifeAlert = nearestKnifeInfo ~= nil and nearestKnifeInfo.dist <= 11
    local rangeM = getLockRange()
    local rangeTxt = tostring(rangeM) .. "m"

    local titleTxt, criTxt, criBg, criFg
    if not state.critEnabled then
        titleTxt = "⚔️ Saimai · Autoอาวุธ (OFF)"
        criTxt = "⚔️ Autoอาวุธ: OFF"
        criBg = CLR_OFF_BG
        criFg = CLR_OFF_TXT
    elseif isKnife then
        titleTxt = "🦈 ปากฉลาม · Emo 100%"
        criTxt = "🦈 ฉลาม·Emo100%: ON"
        criBg = CLR_ON_KNIFE
        criFg = CLR_WHITE
    elseif isBat then
        titleTxt = "🎱 ไม้พลู · Cri 100%"
        criTxt = "🎱 ไม้พลู·Cri100%: ON"
        criBg = CLR_ON_CRI
        criFg = CLR_WHITE
    else
        titleTxt = "⚔️ Saimai · Autoอาวุธ"
        criTxt = "⚔️ Auto(หมัด): ON"
        criBg = CLR_ON_FIST
        criFg = CLR_WHITE
    end

    local mainTxt, subTxt, subClr, strokeClr
    local t = (isKnife and currentEmoInfo) or currentTargetInfo
    if t then
        local hp = t.hum
        local hpInt = hp and math.ceil(hp.Health) or -1
        local tag = t.hasKnife and " · 🔪" or ""
        local distTenths = math.floor(t.dist * 10 + 0.5) * 0.1
        mainTxt = (hpInt >= 0)
            and string.format("🎯 %s · %.1fm (%dHP)%s", t.model.Name, distTenths, hpInt, tag)
            or string.format("🎯 %s · %.1fm%s", t.model.Name, distTenths, tag)

        if isKnife then
            if t.dist <= 4.6 then
                subTxt = (autoEmoState.armed and knifeDodgeState.active)
                    and "🦈 ล็อก Hyper-Emo 100% — เข้าใกล้/คลิกตี KO!"
                    or (autoEmoState.armed and "🦈 ล็อก autoEmoHold — กำลังเข้าเงื่อนไข Emo!" or "🦈 ระยะประชิด — คลิกตีแทง / Emo 100%")
                subClr = CLR_SUB_KNIFE
                strokeClr = CLR_STROKE_KNIFE
            elseif t.dist <= 13.5 and state.nativeDash then
                subTxt = string.format("🚀 พุ่งแทงปากฉลาม (%.1fm) — คลิกตีเข้า Emo 100%%", distTenths)
                subClr = CLR_SUB_KNIFE
                strokeClr = CLR_STROKE_KNIFE
            elseif state.nativeDash then
                subTxt = string.format("🌀 พุ่ง KnifeM180 (%.1fm) — คลิกตีเข้า Emo", distTenths)
                subClr = CLR_SUB_DASH
                strokeClr = CLR_ON_DASH
            else
                subTxt = string.format("🦈 เตรียม Emo เป้า %.1fm (≤ %dm)", distTenths, rangeM)
                subClr = CLR_SUB_KNIFE
                strokeClr = CLR_STROKE_KNIFE
            end
        elseif not isBat then
            subTxt = state.nativeDash
                and string.format("⚔️ ถือหมัด (%.1fm) — หยิบ 🦈ปากฉลาม(Emo) / 🎱ไม้พลู(Cri)", distTenths)
                or "⚠️ ถือหมัด — หยิบ 🦈ปากฉลาม(Emo) หรือ 🎱ไม้พลู(Cri)"
            subClr = CLR_SUB_WARN
            strokeClr = CLR_STROKE_WARN
        elseif t.dist > 9.5 and state.nativeDash then
            subTxt = string.format("🌀 ไม้พลูพุ่ง %s เจาะหัว (%.1fm) — คลิกตีได้เลย", t.dist > 16.5 and "180" or "M180", distTenths)
            subClr = CLR_SUB_LOCK
            strokeClr = CLR_ON_EMO
        elseif t.isAiming and t.dist > 4.6 and state.nativeDash then
            subTxt = string.format("🌀 พุ่ง M180 ทะลุกันหัว (%.1fm) — คลิกตีได้เลย", distTenths)
            subClr = CLR_SUB_LOCK
            strokeClr = CLR_ON_EMO
        elseif t.dist <= 4.5 or (t.dist <= 5.8 and not state.nativeDash) then
            subTxt = "🟢 ไม้พลูระยะหวังผล — คลิกตีติดคริหัว 100%"
            subClr = CLR_SUB_CRIT
            strokeClr = CLR_STROKE_CRIT
        elseif t.dist <= 9.5 and state.nativeDash then
            subTxt = string.format("🚀 ไม้พลูพุ่งวิ่งฟาดเนียน (%.1fm) — คลิกตีได้เลย", distTenths)
            subClr = CLR_SUB_DASH
            strokeClr = CLR_ON_DASH
        else
            subTxt = string.format("🔎 ล็อกเป้า %.1fm (≤ %dm)", distTenths, rangeM)
            subClr = CLR_SUB_LOCK
            strokeClr = CLR_ON_EMO
        end
    else
        mainTxt = string.format("🔎 ไม่มีเป้าหมายในระยะ ≤ %dm%s", rangeM, knifeAlert and " · 😈" or "")
        if isKnife then
            subTxt = "🦈 ถือปากฉลาม — Auto Emo 100% พร้อมทำงานอัตโนมัติ"
            subClr = CLR_SUB_KNIFE
        elseif isBat then
            subTxt = "🎱 ถือไม้พลู — Cri 100% + พุ่งเนียน พร้อมใช้งาน"
            subClr = CLR_SUB_CRIT
        else
            subTxt = "Autoอาวุธ (ปากฉลาม=Emo | ไม้พลู=Cri) + รีไว + กันEmo"
            subClr = CLR_SUB_IDLE
        end
        strokeClr = CLR_STROKE_IDLE
    end

    local footerTxt = string.format("คริ:%d/%d | Emo:%d | พุ่ง:%d | รี:%d | กัน:%d",
        state.critsLanded, state.swingsTracked, state.emosLanded,
        state.dashesTriggered, state.fastRecovers, state.emosBlocked)

    local anyDirty = (uiCache.titleTxt ~= titleTxt)
        or (uiCache.criTxt ~= criTxt)
        or (uiCache.criBg ~= criBg)
        or (uiCache.criFg ~= criFg)
        or (uiCache.dash ~= state.nativeDash)
        or (uiCache.rec ~= state.fastRecover)
        or (uiCache.emo ~= state.antiEmo)
        or (uiCache.stam ~= state.infStamina)
        or (uiCache.rangeTxt ~= rangeTxt)
        or (uiCache.espOn ~= state.showHighlight)
        or (uiCache.mainTxt ~= mainTxt)
        or (uiCache.subTxt ~= subTxt)
        or (uiCache.subClr ~= subClr)
        or (uiCache.strokeClr ~= strokeClr)
        or (uiCache.footerTxt ~= footerTxt)

    if not anyDirty then
        return
    end

    safeIdentity()

    if uiCache.titleTxt ~= titleTxt then
        uiCache.titleTxt = titleTxt
        titleLbl.Text = titleTxt
    end
    if uiCache.criTxt ~= criTxt then
        uiCache.criTxt = criTxt
        criBtn.Text = criTxt
    end
    if uiCache.criBg ~= criBg then
        uiCache.criBg = criBg
        criBtn.BackgroundColor3 = criBg
    end
    if uiCache.criFg ~= criFg then
        uiCache.criFg = criFg
        criBtn.TextColor3 = criFg
    end
    if uiCache.dash ~= state.nativeDash then
        uiCache.dash = state.nativeDash
        styleToggle(dashBtn, state.nativeDash, "🚀 พุ่งเนียน: ON", "🚀 พุ่งเนียน: OFF", CLR_ON_DASH)
    end
    if uiCache.rec ~= state.fastRecover then
        uiCache.rec = state.fastRecover
        styleToggle(recoverBtn, state.fastRecover, "⚡ รีตัวไว: ON", "⚡ รีตัวไว: OFF", CLR_ON_REC)
    end
    if uiCache.emo ~= state.antiEmo then
        uiCache.emo = state.antiEmo
        styleToggle(antiEmoBtn, state.antiEmo, "🛡️ หัวแข็ง+Emo: ON", "🛡️ หัวแข็ง+Emo: OFF", CLR_ON_EMO)
    end
    if uiCache.stam ~= state.infStamina then
        uiCache.stam = state.infStamina
        styleToggle(stamBtn, state.infStamina, "🔋 Stamina ∞: ON", "🔋 Stamina ∞: OFF", CLR_ON_STAM)
    end
    if uiCache.rangeTxt ~= rangeTxt then
        uiCache.rangeTxt = rangeTxt
        rangeHdrBtn.Text = rangeTxt
    end
    if uiCache.espOn ~= state.showHighlight then
        uiCache.espOn = state.showHighlight
        espHdrBtn.BackgroundColor3 = state.showHighlight and CLR_ESP_ON or CLR_ESP_OFF
    end
    if uiCache.mainTxt ~= mainTxt then
        uiCache.mainTxt = mainTxt
        targetMainLbl.Text = mainTxt
    end
    if uiCache.subTxt ~= subTxt then
        uiCache.subTxt = subTxt
        targetSubLbl.Text = subTxt
    end
    if uiCache.subClr ~= subClr then
        uiCache.subClr = subClr
        targetSubLbl.TextColor3 = subClr
    end
    if uiCache.strokeClr ~= strokeClr then
        uiCache.strokeClr = strokeClr
        targetStroke.Color = strokeClr
    end
    if uiCache.footerTxt ~= footerTxt then
        uiCache.footerTxt = footerTxt
        footerLbl.Text = footerTxt
    end
end

-- HUD Click Handlers
trackConn(criBtn.MouseButton1Click:Connect(function()
    state.critEnabled = not state.critEnabled
    if not state.critEnabled then
        knifeSwing.active = false
        setAutoEmoHold(false, nil, false)
        setKnifeDodgeHold(false, "C", false)
    end
    refreshUI()
end))
trackConn(dashBtn.MouseButton1Click:Connect(function() state.nativeDash = not state.nativeDash refreshUI() end))
trackConn(recoverBtn.MouseButton1Click:Connect(function() state.fastRecover = not state.fastRecover refreshUI() end))
trackConn(antiEmoBtn.MouseButton1Click:Connect(function() state.antiEmo = not state.antiEmo refreshUI() end))
trackConn(stamBtn.MouseButton1Click:Connect(function()
    state.infStamina = not state.infStamina
    applyInfStamina()
    refreshUI()
end))
trackConn(rangeHdrBtn.MouseButton1Click:Connect(function() state.rangeIdx = (state.rangeIdx % #RANGE_PRESETS) + 1 refreshUI() end))
trackConn(espHdrBtn.MouseButton1Click:Connect(function()
    state.showHighlight = not state.showHighlight
    if not state.showHighlight then clearHighlight() end
    refreshUI()
end))
trackConn(minBtn.MouseButton1Click:Connect(function()
    state.minimized = not state.minimized
    body.Visible = not state.minimized
    hmask.Visible = not state.minimized
    mainFrame.Size = UDim2.fromOffset(330, state.minimized and 34 or 217)
    minBtn.Text = state.minimized and "+" or "−"
end))
trackConn(closeBtn.MouseButton1Click:Connect(function()
    if type(_G.__SM_CritCleanup) == "function" then
        pcall(_G.__SM_CritCleanup)
    end
end))

-- Manual Attack Input Priority (Never let defense dodge/jump block user LMB/R click!)
trackConn(UserInputService.InputBegan:Connect(function(input, gp)
    if gp or myCache.textBoxFocused then return end
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.KeyCode == Enum.KeyCode.R then
        lastManualClickT = os.clock()
        emoDefenseState.knifeThreatUntil = 0
        if emoDefenseState.holdingDodge then
            emoDefenseState.holdingDodge = false
            if not knifeDodgeState.active and not UserInputService:IsKeyDown(Enum.KeyCode.Space) then
                pcall(realFireServer, CombatRemote, "dodgeHold", { active = false, side = "C" })
            end
        end
    end
end))

-- ============================================================================
-- Namecall Intercept (Cri/Emo 100% + Triple Emo Lock + Fast Recover)
-- ============================================================================
local function copyTable(t)
    local out = {}
    for k, v in pairs(t) do
        out[k] = v
    end
    return out
end

local function shouldPushAimGuard(now)
    if not state.antiEmo then return false end
    local hasKnifeClose = nearestKnifeInfo ~= nil and nearestKnifeInfo.dist <= 24
    local hasBatClose = nearestBatInfo ~= nil and nearestBatInfo.dist <= 24
    local hasThreatClose = nearestThreatDist <= 18
    local recentThreat = (now <= emoDefenseState.knifeThreatUntil) or (now <= emoDefenseState.batThreatUntil)
    if not (hasKnifeClose or hasBatClose or hasThreatClose or recentThreat) then
        return false
    end
    return not isMenuOrBusy() and not isRelaxSafeNow() and not myCache.healing
end

local function shouldForceServerAim(now)
    if isMenuOrBusy() or isRelaxSafeNow() or myCache.healing then
        return false
    end
    local knifeTgt = currentEmoInfo or currentTargetInfo
    if state.critEnabled and myCache.weapon == "knife" and knifeTgt ~= nil
       and not knifeTgt.isRagdolled and knifeTgt.dist <= getLockRange() then
        return true
    end
    return shouldPushAimGuard(now)
end

local function handleNamecallArgs(self, cmd, payload)
    if (cmd == "landAnim" or cmd == "hardFall") and state.fastRecover then
        return false, nil, nil
    end

    if cmd == "stance" and type(payload) == "table" and shouldForceServerAim(os.clock()) then
        if payload.aiming ~= true then
            local patched = copyTable(payload)
            patched.aiming = true
            return true, cmd, patched
        end
    elseif cmd == "dodgeHold" and type(payload) == "table" and state.critEnabled and myCache.weapon == "knife" then
        if knifeDodgeState.active and not isMenuOrBusy() and not isRelaxSafeNow() and not isAirborneNow() then
            if payload.active ~= true then
                return false, nil, nil
            end
        end
    elseif cmd == "autoEmoHold" and state.critEnabled and myCache.weapon == "knife" and type(payload) == "table" then
        if autoEmoState.armed and autoEmoState.target and isValidEnemyModel(autoEmoState.target)
           and not isMenuOrBusy() and not isRelaxSafeNow() and not isAirborneNow() then
            if payload.active ~= true or payload.target ~= autoEmoState.target then
                if payload.active ~= true then
                    return false, nil, nil
                end
                local patched = copyTable(payload)
                patched.active = true
                patched.target = autoEmoState.target
                return true, cmd, patched
            end
        end
    elseif cmd == "attack" and (state.critEnabled or state.nativeDash) and type(payload) == "table" then
        local weapon = myCache.weapon
        if weapon == "bat" or weapon == "knife" or state.nativeDash then
            lastManualClickT = os.clock()
            emoDefenseState.knifeThreatUntil = 0
            local best = findBestTarget(getLockRange(), payload.target)
            if best then
                local atkTgt = (weapon == "knife" and state.critEnabled and currentEmoInfo
                    and isValidEnemyModel(currentEmoInfo.model)
                    and (currentEmoInfo.dist <= 6.5 or currentEmoInfo.dist <= best.dist))
                    and currentEmoInfo or best
                local patched = copyTable(payload)
                patched.target = atkTgt.model
                patched.camLook = atkTgt.flatDir
                patched.moveDir = atkTgt.flatDir

                if state.critEnabled and weapon == "knife" and not atkTgt.isRagdolled and not isAirborneNow() then
                    local tgt = atkTgt.model
                    task.defer(function()
                        if active and state.critEnabled and myCache.weapon == "knife" and not isMenuOrBusy() and not isRelaxSafeNow() and not isAirborneNow() then
                            stancePushPayload.aiming = true
                            stancePushPayload.moving = myCache.hum ~= nil and myCache.hum.MoveDirection.Magnitude > 0.1
                            stancePushPayload.locoMode = stancePushPayload.moving and "run" or "idle"
                            pcall(realFireServer, CombatRemote, "stance", stancePushPayload)
                            setKnifeDodgeHold(true, getMoveDodgeSide(), true, 0.08)
                            setAutoEmoHold(true, tgt, true, 0.08)
                        end
                    end)
                end

                local curSpin = typeof(payload.spinDir) == "string" and payload.spinDir or ""
                if weapon == "knife" then
                    -- Knife Hyper-Emo Attack Selector:
                    --   > 13.5m: KnifeShortM180 spin-dash into Emo zone
                    --   4.6..13.5m: KnifeRunAttack sprint-lunge into Emo zone
                    --   <= 4.6m: Fast KnifeShort0 (0.356s hit vs 1.5s RunAttack -> instant chip/Emo combo!)
                    --   Preserve stealth behind back <= 4.2m so KnifeStealthKill can trigger natively.
                    local allowStealth = (payload.stealth == true) and atkTgt.dist <= 4.2 and atkTgt.frontDot <= 0.15
                    local wantStealth = allowStealth and true or false
                    if state.nativeDash and atkTgt.dist > 13.5 and curSpin == "" then
                        patched.moveState = "strafing"
                        patched.shiftHeld = false
                        patched.stealth = false
                        patched.spinDir = "M180"
                        patched.boostSpin = true
                        state.dashesTriggered += 1
                    elseif curSpin ~= "" and state.nativeDash then
                        patched.boostSpin = true
                        patched.stealth = wantStealth
                        state.dashesTriggered += 1
                    elseif state.nativeDash and atkTgt.dist > 4.6 then
                        patched.moveState = "running"
                        patched.shiftHeld = true
                        patched.stealth = false
                        patched.spinDir = ""
                        patched.boostSpin = false
                        state.dashesTriggered += 1
                    elseif state.critEnabled and curSpin == "" then
                        patched.moveState = "still"
                        patched.shiftHeld = false
                        patched.stealth = wantStealth
                        patched.spinDir = ""
                        patched.boostSpin = false
                    end
                elseif state.nativeDash and (best.dist > 4.5 or curSpin ~= "") then
                    if weapon == "bat" and curSpin == "" and (best.dist > 9.5 or (best.isAiming and best.dist > 4.6)) then
                        patched.moveState = "strafing"
                        patched.shiftHeld = false
                        patched.stealth = false
                        patched.spinDir = (best.dist > 16.5) and "180" or "M180"
                        patched.boostSpin = true
                        state.dashesTriggered += 1
                    elseif curSpin ~= "" then
                        patched.boostSpin = true
                        patched.stealth = false
                        state.dashesTriggered += 1
                    else
                        patched.moveState = "running"
                        patched.shiftHeld = true
                        patched.stealth = false
                        patched.spinDir = ""
                        patched.boostSpin = false
                        state.dashesTriggered += 1
                    end
                end
                return true, cmd, patched
            end
        end
    elseif state.critEnabled and myCache.weapon == "knife" and cmd == "meleeContact" and type(payload) == "table" then
        knifeSwing.meleeSent = true
        if knifeSwing.swingNonce ~= nil and payload.swingNonce == nil then
            local patched = copyTable(payload)
            patched.swingNonce = knifeSwing.swingNonce
            return true, cmd, patched
        end
    elseif state.critEnabled and myCache.weapon == "bat" and type(payload) == "table" then
        if cmd == "batHeadCrit" then
            if swingState.active then
                local nowC = os.clock()
                if swingState.critConfirmed or swingState.critAttempts >= 12 or (swingState.critSent and (nowC - swingState.lastCritFireT) < 0.04) then
                    return false, nil, nil
                end
                swingState.critSent = true
                swingState.critAttempts += 1
                swingState.lastCritFireT = nowC
                local cand = findCritWindowTarget(swingState.maxCritRange, payload.target or swingState.target, critCandBuf)
                if cand then
                    swingState.lastFireDist = cand.dist
                    swingState.lastFireInCone = cand.inFrontCone
                    local needNoncePatch = (swingState.swingNonce ~= nil and payload.swingNonce ~= swingState.swingNonce)
                    if payload.target ~= cand.model or payload.hitPt == nil or needNoncePatch then
                        local patched = copyTable(payload)
                        patched.target = cand.model
                        patched.swingNonce = swingState.swingNonce or payload.swingNonce
                        patched.hitPt = cand.head.Position + Vector3.new(0, 0.02, 0)
                        return true, cmd, patched
                    end
                elseif swingState.swingNonce ~= nil and payload.swingNonce ~= swingState.swingNonce then
                    local patched = copyTable(payload)
                    patched.swingNonce = swingState.swingNonce
                    return true, cmd, patched
                end
            end
        elseif cmd == "meleeContact" then
            if myCache.weapon == "bat" then
                local tModel = typeof(payload.target) == "Instance" and payload.target
                local tHealLocked = false
                if tModel then
                    local idx = enemyByModel[tModel]
                    if idx then
                        local te = enemyList[idx]
                        tHealLocked = (te.healing and not te.healFreeMove) or te.reviving
                    else
                        tHealLocked = (tModel:GetAttribute("SaimaiHealing") == true and tModel:GetAttribute("SaimaiHealFreeMove") ~= true)
                            or (tModel:GetAttribute("SaimaiReviving") == true)
                    end
                end

                if not tHealLocked then
                    if swingState.critConfirmed or swingState.meleeSent then
                        return false, nil, nil
                    end
                    if swingState.active and (os.clock() - swingState.startT) < swingState.bodyFallbackT then
                        return false, nil, nil
                    end
                end
                swingState.meleeSent = true
                if swingState.swingNonce ~= nil and payload.swingNonce == nil then
                    local patched = copyTable(payload)
                    patched.swingNonce = swingState.swingNonce
                    return true, cmd, patched
                end
            end
        end
    end
    return nil, nil, nil
end

local getncm = getnamecallmethod
local setncm = type(setnamecallmethod) == "function" and setnamecallmethod or nil

if type(hookmetamethod) == "function" and type(newcclosure) == "function" and type(getncm) == "function" and type(checkcaller) == "function" then
    local okHook, prev = pcall(function()
        hookWrapper = newcclosure(function(self, ...)
            if not oldNamecall then
                return nil
            end
            if self ~= CombatRemote or not active or checkcaller() then
                return oldNamecall(self, ...)
            end

            local method = getncm()
            if method == "FireServer" then
                local cmd, payload = ...
                local okRun, action, outCmd, outPayload = pcall(handleNamecallArgs, self, cmd, payload)
                if setncm then
                    setncm(method)
                end
                if okRun then
                    if action == false then
                        return nil
                    elseif action == true then
                        if setncm then
                            return oldNamecall(self, outCmd, outPayload)
                        else
                            return realFireServer(self, outCmd, outPayload)
                        end
                    end
                end
                if not setncm then
                    return realFireServer(self, ...)
                end
            end

            return oldNamecall(self, ...)
        end)
        return hookmetamethod(game, "__namecall", hookWrapper)
    end)
    if okHook and prev then
        oldNamecall = prev
        hookInstalled = true
    end
end

-- ============================================================================
-- Server Listeners (Crit Window + Anti-Emo + Fast Recover + Death Revive)
-- ============================================================================
local function isNearTargetOrSelf(pos)
    if typeof(pos) ~= "Vector3" then return true end
    local t = (swingState.active and swingState.target)
        or (knifeSwing.active and knifeSwing.target)
        or swingState.target
        or knifeSwing.target
    local tPos = t and ((t:FindFirstChild("Head") and t.Head.Position) or (t:FindFirstChild("HumanoidRootPart") and t.HumanoidRootPart.Position))
    if tPos then
        return (pos - tPos).Magnitude <= 9
    end
    local ch = LocalPlayer.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    return hrp ~= nil and (pos - hrp.Position).Magnitude <= 8.5
end

local function classifyThreatAnim(anim)
    if typeof(anim) ~= "string" then
        return nil, false
    end
    local isKnife = string.sub(anim, 1, 5) == "Knife"
    local isBat = (not isKnife) and (string.sub(anim, 1, 3) == "Bat")
    if not isKnife and not isBat then
        return nil, false
    end
    if string.find(anim, "Idle", 1, true) or string.find(anim, "Walk", 1, true)
        or string.find(anim, "Run", 1, true) or string.find(anim, "Aim", 1, true)
        or string.find(anim, "Strafe", 1, true) or string.find(anim, "Counter", 1, true)
        or string.sub(anim, -1) == "V" or anim == "BatLow" then
        return nil, false
    end
    local isExec = isKnife and ((string.find(anim, "Exec", 1, true) ~= nil) or (string.find(anim, "Stealth", 1, true) ~= nil))
    return isKnife and "knife" or "bat", isExec
end

local function triggerFastStunRecover(now)
    if not state.fastRecover and not state.antiEmo then return end
    if (now - lastStunRecoverT) < 0.162 then return end
    if myCache.stamina >= 12 and not myCache.dead and not isRelaxSafeNow() and not myCache.textBoxFocused then
        lastStunRecoverT = now
        local ok = pcall(realFireServer, CombatRemote, "stunRecover", {})
        if ok then
            state.fastRecovers += 1
        end
    end
end

local function scheduleFastReEquip(equipTarget)
    if not state.fastRecover then return end
    task.delay(0.06, function()
        if active and state.fastRecover and not isMenuOrBusy() and not isRelaxSafeNow() and myCache.weapon ~= equipTarget then
            pcall(realFireServer, CombatRemote, "equipWeapon", equipTarget)
        end
    end)
    task.delay(0.36, function()
        if active and state.fastRecover and not isMenuOrBusy() and not isRelaxSafeNow() and myCache.weapon ~= equipTarget then
            pcall(realFireServer, CombatRemote, "equipWeapon", equipTarget)
        end
    end)
end

local function handleCombatSfxPayload(payload)
    if not active or type(payload) ~= "table" then return end
    local now = os.clock()
    if (now - swingState.startT) <= 1.3 and isNearTargetOrSelf(payload.pos) then
        if payload.sfx == "batHeadCrit" then
            swingState.critConfirmed = true
            swingState.critSent = true
            if not swingState.critCounted then
                swingState.critCounted = true
                state.critsLanded += 1
            end
        elseif payload.sfx == "batHit" and swingState.meleeSent and not swingState.bodyCounted and not swingState.critCounted then
            swingState.bodyCounted = true
            state.bodyLanded += 1
        end
    end
    if knifeSwing.active and (payload.sfx == "knifeStab" or payload.sfx == "knifeStabHeavy") and (now - knifeSwing.startT) <= 1.3 and isNearTargetOrSelf(payload.pos) then
        knifeSwing.confirmed = true
        knifeSwing.meleeSent = true
    end
end

trackConn(CombatRemote.OnClientEvent:Connect(function(cmd, payload)
    if not active or type(cmd) ~= "string" then return end

    if cmd == "animSync" and type(payload) == "table" and state.antiEmo then
        if payload.layer == "action" and payload.stop ~= true then
            local threatKind, isExec = classifyThreatAnim(payload.anim)
            local attacker = payload.model
            if threatKind ~= nil and isValidEnemyModel(attacker) and not isMenuOrBusy() and not isRelaxSafeNow() then
                local myHRP = myCache.hrp
                local hum = myCache.hum
                local eEntry = ensureEnemyEntry(attacker)
                local eHRP = eEntry and eEntry.hrp or attacker:FindFirstChild("HumanoidRootPart")
                local now = os.clock()
                if myHRP and eHRP then
                    local delta = myHRP.Position - eHRP.Position
                    local flatDist = math.sqrt(delta.X * delta.X + delta.Z * delta.Z)
                    local maxThreatRange = (threatKind == "knife") and 12.0 or 11.5
                    if flatDist <= maxThreatRange and math.abs(delta.Y) <= 5.5 then
                        if threatKind == "knife" then
                            emoDefenseState.knifeAttacker = attacker
                            emoDefenseState.knifeThreatUntil = now + (isExec and 1.15 or 0.90)
                        else
                            emoDefenseState.batAttacker = attacker
                            emoDefenseState.batThreatUntil = now + 0.80
                        end
                        if (now - emoDefenseState.lastEmoCountT) >= 0.45 then
                            emoDefenseState.lastEmoCountT = now
                            state.emosBlocked += 1
                        end

                        -- Layer E3 / Hard-Head Dodge: Native dodge-hold vs incoming Knife or Bat swing
                        if not isAirborneNow() and not swingState.active and (now - lastManualClickT) > 0.18 then
                            local dodgeRange = (threatKind == "knife") and 10.5 or 8.8
                            if myCache.stamina >= 16 and flatDist <= dodgeRange and (now - emoDefenseState.lastDodgeT) >= 0.52 then
                                emoDefenseState.lastDodgeT = now
                                emoDefenseState.holdingDodge = true
                                emoDefenseState.holdSide = (emoDefenseState.holdSide == "L") and "R" or "L"
                                pcall(realFireServer, CombatRemote, "dodgeHold", { active = true, side = emoDefenseState.holdSide })
                                task.delay(0.32, function()
                                    if active and emoDefenseState.holdingDodge and (os.clock() - emoDefenseState.lastDodgeT) >= 0.28 then
                                        emoDefenseState.holdingDodge = false
                                        if not (state.critEnabled and myCache.weapon == "knife" and knifeDodgeState.active)
                                           and not UserInputService:IsKeyDown(Enum.KeyCode.Space) then
                                            pcall(realFireServer, CombatRemote, "dodgeHold", { active = false, side = "C" })
                                        end
                                    end
                                end)
                            elseif threatKind == "bat" and myCache.stamina < 16 and flatDist <= 5.6 and hum and (now - emoDefenseState.lastJumpT) >= 0.95 then
                                local myLook = Vector3.new(myHRP.CFrame.LookVector.X, 0, myHRP.CFrame.LookVector.Z)
                                local toAtk = Vector3.new(eHRP.Position.X - myHRP.Position.X, 0, eHRP.Position.Z - myHRP.Position.Z)
                                if myLook.Magnitude > 0.01 and toAtk.Magnitude > 0.01 and myLook.Unit:Dot(toAtk.Unit) > 0.10 then
                                    emoDefenseState.lastJumpT = now
                                    hum.Jump = true
                                end
                            end
                        end

                        -- Layer E4: Safe Hop against ultra-close Knife Emo lunge (never self-cancel own Shark Emo!)
                        local selfEmoLocked = (state.critEnabled and myCache.weapon == "knife" and autoEmoState.armed and currentEmoInfo ~= nil and currentEmoInfo.dist <= 6.5)
                        if threatKind == "knife" and (isExec or (flatDist <= 6.2 and not selfEmoLocked))
                           and hum and not isAirborneNow() and not swingState.active and not knifeSwing.active
                           and (now - lastManualClickT) > 0.42 and (now - emoDefenseState.lastJumpT) >= 0.85 then
                            emoDefenseState.lastJumpT = now
                            hum.Jump = true
                        end
                    end
                end
            end
        end
    elseif cmd == "counterReady" then
        if state.critEnabled and myCache.weapon == "knife" and not isMenuOrBusy() and not isRelaxSafeNow() and not isAirborneNow() then
            knifeSwing.counterUntil = os.clock() + 0.65
            autoEmoState.lastSentT = 0
            knifeDodgeState.lastSentT = 0
            local emoTgt = currentEmoInfo or currentTargetInfo
            if emoTgt and isValidEnemyModel(emoTgt.model) then
                task.defer(function()
                    if active and state.critEnabled and myCache.weapon == "knife" and not isMenuOrBusy() and not isRelaxSafeNow() and not isAirborneNow() then
                        setKnifeDodgeHold(true, getMoveDodgeSide(), true, 0.06)
                        setAutoEmoHold(true, emoTgt.model, true, 0.06)
                    end
                end)
            end
        end
    elseif cmd == "actionLock" and type(payload) == "table" then
        local rmClip = typeof(payload.rmClip) == "string" and payload.rmClip or ""
        local dur = math.max(0.05, tonumber(payload.duration or 0.6) or 0.6)
        local homingDur = tonumber(payload.homingDur or (dur * 0.45)) or (dur * 0.45)
        local now = os.clock()
        swingState.actionBusyUntil = math.max(swingState.actionBusyUntil, now + dur)

        local isVictimV = (string.sub(rmClip, -1) == "V")
        local isEmoWord = (string.find(rmClip, "Exec", 1, true) ~= nil) or (string.find(rmClip, "Stealth", 1, true) ~= nil)
        local isEmoVictim = isVictimV
        local isEmoAttacker = (not isVictimV) and isEmoWord and (string.sub(rmClip, 1, 5) == "Knife")

        if isEmoAttacker then
            swingState.active = false
            swingState.swingNonce = nil
            knifeSwing.active = false
            knifeSwing.swingNonce = nil
            knifeSwing.counterUntil = 0
            knifeSwing.target = payload.homingTarget or knifeSwing.target
            lastEmoLandedT = now
            emoLockStartT = now + dur
            autoEmoState.lastSentT = 0
            knifeDodgeState.lastSentT = 0
            state.emosLanded += 1
            task.delay(dur + 0.04, function()
                if active then
                    autoEmoState.lastSentT = 0
                    knifeDodgeState.lastSentT = 0
                end
            end)
            return
        end

        local isStun = (payload.stopHoming == true)
            or (string.sub(rmClip, 1, 7) == "Stagger")
            or (string.sub(rmClip, 1, 3) == "Dmg")
            or (string.sub(rmClip, 1, 7) == "FistHit")
            or (string.find(rmClip, "CounterHit", 1, true) ~= nil)
            or isEmoVictim

        if isStun then
            swingState.active = false
            swingState.swingNonce = nil
            knifeSwing.active = false
            knifeSwing.swingNonce = nil
            autoEmoState.lastSentT = 0
            knifeDodgeState.lastSentT = 0
            recoveryState.stunEnd = math.max(recoveryState.stunEnd, now + dur)
            if isEmoVictim and state.antiEmo and isEmoWord then
                state.emosBlocked += 1
                triggerFastStunRecover(now)
                local hum = myCache.hum
                if hum and not isAirborneNow() and (now - lastManualClickT) > 0.45 then
                    hum.Jump = true
                end
            elseif state.fastRecover then
                triggerFastStunRecover(now)
            end
            return
        end

        local isAttackClip = (rmClip ~= "") and (
                string.sub(rmClip, 1, 3) == "Bat" or string.sub(rmClip, 1, 5) == "Knife" or string.sub(rmClip, 1, 4) == "Fist"
            )
            and rmClip ~= "BatLow" and rmClip ~= "BatIdle" and rmClip ~= "BatWalk" and rmClip ~= "BatRun"
            and rmClip ~= "BatAimIdle" and rmClip ~= "BatAimStand"
            and rmClip ~= "KnifeIdle" and rmClip ~= "KnifeWalk" and rmClip ~= "KnifeRun" and rmClip ~= "KnifeAimIdle"
            and rmClip ~= "FistAimIdle"
            and string.find(rmClip, "Counter", 1, true) == nil
            and string.find(rmClip, "Exec", 1, true) == nil
            and string.find(rmClip, "Stealth", 1, true) == nil
            and string.find(rmClip, "Hit", 1, true) == nil
            and string.find(rmClip, "Aim", 1, true) == nil
            and string.find(rmClip, "Strafe", 1, true) == nil

        local isBatAttack = isAttackClip and (string.sub(rmClip, 1, 3) == "Bat")
        local isKnifeAttack = isAttackClip and (string.sub(rmClip, 1, 5) == "Knife")

        -- Native Server Homing Auto-Bridge: if server returned homingTarget=nil or isNoHomingSpin on a lunge,
        -- engage native spinBoostEngage / retargetBoost so Client_SaimaiCamera lunges using 100% real game engine!
        if state.nativeDash and isAttackClip and payload.snapPos == nil then
            local needNativeBridge = (payload.homingTarget == nil or payload.isNoHomingSpin == true)
            if needNativeBridge then
                local myHRP = myCache.hrp
                local dashTarget = nil
                if typeof(payload.homingTarget) == "Instance" and isValidEnemyModel(payload.homingTarget) and myHRP then
                    dashTarget = evaluateTargetGeometry(myHRP, payload.homingTarget)
                end
                dashTarget = dashTarget or (currentTargetInfo and currentTargetInfo.dist <= getLockRange() and currentTargetInfo) or findBestTarget(getLockRange(), nil)
                local minBridgeDist = isKnifeAttack and 3.4 or 4.6
                if dashTarget and dashTarget.dist > minBridgeDist and dashTarget.dist <= getLockRange() then
                    local isSpinClip = (rmClip == "BatShortM180" or rmClip == "BatShort180" or rmClip == "BatShortM90"
                        or rmClip == "KnifeShortM180" or rmClip == "KnifeShortM90")
                    local tgtModel = dashTarget.model
                    local tgtDist = dashTarget.dist
                    local isKnifeClip = (string.sub(rmClip, 1, 5) == "Knife")
                    task.defer(function()
                        if not active or isMenuOrBusy() or isRelaxSafeNow() then return end
                        if isSpinClip then
                            pcall(realFireServer, CombatRemote, "spinBoostEngage", { target = tgtModel })
                        else
                            pcall(realFireServer, CombatRemote, "retargetBoost", {
                                target = tgtModel,
                                friendBoost = (tgtDist > 6.5),
                                knifeRunBoost = isKnifeClip,
                            })
                        end
                    end)
                end
            end
        end

        if isBatAttack and payload.snapPos == nil and myCache.weapon == "bat" then
            knifeSwing.active = false
            knifeSwing.swingNonce = nil
            swingState.active = true
            swingState.clip = rmClip
            swingState.startT = now
            swingState.dur = dur
            swingState.homingDur = homingDur
            swingState.swingNonce = tonumber(payload.swingNonce)
            swingState.target = (typeof(payload.homingTarget) == "Instance" and payload.homingTarget)
                or (currentTargetInfo and currentTargetInfo.model)
                or nil
            swingState.critSent = false
            swingState.meleeSent = false
            swingState.critAttempts = 0
            swingState.lastCritFireT = 0
            swingState.lastFireDist = math.huge
            swingState.lastFireInCone = false
            swingState.critConfirmed = false
            swingState.critCounted = false
            swingState.bodyCounted = false

            local isSpin180 = (rmClip == "BatShortM180" or rmClip == "BatShort180")
            local bodyPad = (rmClip == "BatWalkAttack" and 0.27)
                or (rmClip == "BatShortM180" and 0.25)
                or (rmClip == "BatShort180" and 0.23)
                or 0.17
            swingState.maxCritRange = (rmClip == "BatShortM180") and 5.8 or 5.5
            swingState.earliestCritT = isSpin180 and math.max(0.045, homingDur - 0.25) or math.max(0.05, homingDur - 0.22)
            swingState.bodyFallbackT = math.min(dur * 0.92, homingDur + bodyPad)
            state.swingsTracked += 1
        elseif isKnifeAttack and payload.snapPos == nil and myCache.weapon == "knife" then
            swingState.active = false
            swingState.swingNonce = nil
            knifeSwing.active = true
            knifeSwing.startT = now
            knifeSwing.dur = dur
            knifeSwing.homingDur = homingDur
            knifeSwing.swingNonce = tonumber(payload.swingNonce)
            knifeSwing.earliestT = (rmClip == "KnifeRunAttack" or rmClip == "KnifeWalkAttack")
                and math.max(0.08, homingDur - 0.24)
                or math.max(0.06, homingDur - 0.14)
            knifeSwing.latestT = math.min(dur * 0.92, homingDur + 0.30)
            knifeSwing.target = (typeof(payload.homingTarget) == "Instance" and payload.homingTarget)
                or (currentEmoInfo and currentEmoInfo.model)
                or (currentTargetInfo and currentTargetInfo.model)
                or nil
            knifeSwing.meleeSent = false
            knifeSwing.confirmed = false
            state.swingsTracked += 1
            -- Immediately re-arm Triple Emo right when swing finishes
            task.delay(math.min(dur * 0.88, homingDur + 0.22), function()
                if active then
                    autoEmoState.lastSentT = 0
                    knifeDodgeState.lastSentT = 0
                end
            end)
        else
            swingState.active = false
            swingState.swingNonce = nil
            knifeSwing.active = false
            knifeSwing.swingNonce = nil
        end
    elseif cmd == "retargetHoming" and type(payload) == "table" then
        if typeof(payload.target) == "Instance" and isValidEnemyModel(payload.target) then
            swingState.target = payload.target
            knifeSwing.target = payload.target
        end
    elseif cmd == "stunRecovered" then
        recoveryState.stunEnd = 0
        swingState.actionBusyUntil = 0
    elseif cmd == "fistGuardBreak" then
        recoveryState.stunEnd = 0
        swingState.actionBusyUntil = 0
    elseif cmd == "ragdoll" and type(payload) == "table" then
        swingState.active = false
        swingState.swingNonce = nil
        emoDefenseState.holdingDodge = false
        local now = os.clock()
        if payload.active ~= true then
            recoveryState.stunEnd = 0
            local hum = myCache.hum
            if state.fastRecover and hum and hum.Health > 0 then
                hum.PlatformStand = false
                swingState.actionBusyUntil = 0
                triggerFastStunRecover(now)
            else
                local getUpDur = tonumber(payload.getUpDur or 1.2) or 1.2
                swingState.actionBusyUntil = math.max(swingState.actionBusyUntil, now + math.min(getUpDur, 0.42))
            end
        else
            local dur = math.max(0.4, tonumber(payload.duration or 2.2) or 2.2)
            recoveryState.stunEnd = math.max(recoveryState.stunEnd, now + dur)
            if state.fastRecover then
                triggerFastStunRecover(now)
            end
        end
    elseif cmd == "weaponSwapLock" and type(payload) == "table" then
        local dur = math.clamp(tonumber(payload.duration or 1) or 1, 0.2, 2)
        swingState.actionBusyUntil = math.max(swingState.actionBusyUntil, os.clock() + dur)
    elseif cmd == "impactFx" and type(payload) == "table" then
        local now = os.clock()
        if (now - swingState.startT) <= 1.3 and isNearTargetOrSelf(payload.pos) then
            local lbl = typeof(payload.label) == "string" and payload.label or ""
            local isCrit = string.find(lbl, "คริหัว", 1, true) ~= nil or string.find(string.upper(lbl), "CRIT", 1, true) ~= nil
            if isCrit then
                swingState.critConfirmed = true
                swingState.critSent = true
                if not swingState.critCounted then
                    swingState.critCounted = true
                    state.critsLanded += 1
                end
            elseif swingState.meleeSent and lbl ~= "" and not swingState.bodyCounted and not swingState.critCounted then
                swingState.bodyCounted = true
                state.bodyLanded += 1
            end
        end
        if knifeSwing.active and (now - knifeSwing.startT) <= 1.3 and isNearTargetOrSelf(payload.pos) then
            knifeSwing.confirmed = true
            knifeSwing.meleeSent = true
            -- Victim HP just dropped / stun triggered: immediately push fresh Emo lock on follow-up frame
            autoEmoState.lastSentT = 0
            knifeDodgeState.lastSentT = 0
            emoLockStartT = 0
        end
    elseif cmd == "combatSfx" then
        handleCombatSfxPayload(payload)
    end
end))

local sfxUnreliableBound = false
local function bindSfxUnreliable(inst)
    if sfxUnreliableBound or not inst or not inst:IsA("UnreliableRemoteEvent") then return end
    sfxUnreliableBound = true
    trackConn(inst.OnClientEvent:Connect(handleCombatSfxPayload))
end
bindSfxUnreliable(ReplicatedStorage:FindFirstChild("SaimaiSfxUnreliable"))
trackConn(ReplicatedStorage.ChildAdded:Connect(function(ch)
    if ch.Name == "SaimaiSfxUnreliable" then
        bindSfxUnreliable(ch)
    end
end))

local function tryBindDeathRemote()
    if deathState.listenerBound then return end
    if not DeathRemote or not DeathRemote.Parent then
        DeathRemote = ReplicatedStorage:FindFirstChild("SaimaiDeathRemote")
    end
    if not DeathRemote then return end
    realDeathFire = DeathRemote.FireServer
    deathState.listenerBound = true
    trackConn(DeathRemote.OnClientEvent:Connect(function(evt, data)
        if not active or type(evt) ~= "string" then return end
        local now = os.clock()
        if evt == "died" then
            local cd = (type(data) == "table" and tonumber(data.cooldown)) or 5
            deathState.isDead = true
            deathState.reviveReadyAt = now + math.max(0.2, cd) + 0.02
            deathState.reviveSent = false
            deathState.beingRevived = false
            deathState.matchBlocked = false
            swingState.active = false
            emoDefenseState.holdingDodge = false
        elseif evt == "cooldown" then
            local rem = (type(data) == "table" and tonumber(data.remain)) or 1
            deathState.reviveReadyAt = now + math.max(0.15, rem) + 0.02
            deathState.reviveSent = false
        elseif evt == "beingRevived" and type(data) == "table" then
            if data.active == true then
                deathState.beingRevived = true
            elseif data.cancelled == true then
                deathState.beingRevived = false
            end
        elseif evt == "match5v5Block" then
            deathState.matchBlocked = true
            deathState.reviveSent = false
        elseif evt == "revived" then
            deathState.isDead = false
            deathState.reviveReadyAt = 0
            deathState.reviveSent = false
            deathState.beingRevived = false
            deathState.matchBlocked = false
            recoveryState.stunEnd = 0
            swingState.actionBusyUntil = 0
            scheduleFastReEquip(lastCombatWeapon)
        end
    end))
end
tryBindDeathRemote()

trackConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
    if not active then return end
    bindMyChar(newChar)
    swingState.active = false
    swingState.swingNonce = nil
    knifeSwing.active = false
    knifeSwing.swingNonce = nil
    knifeSwing.counterUntil = 0
    currentEmoInfo = nil
    altEmoModel = nil
    emoReEdgeUntil = 0
    swingState.critConfirmed = false
    swingState.actionBusyUntil = 0
    recoveryState.stunEnd = 0
    recoveryState.lastRetryReviveT = 0
    autoEmoState.armed = false
    autoEmoState.target = nil
    knifeDodgeState.active = false
    knifeDodgeState.side = "C"
    knifeForcedAim = false
    emoDefenseState.holdingDodge = false
    emoDefenseState.knifeThreatUntil = 0
    emoDefenseState.batThreatUntil = 0
    deathState.isDead = false
    deathState.reviveReadyAt = 0
    deathState.reviveSent = false
    deathState.beingRevived = false
    deathState.matchBlocked = false
    scheduleFastReEquip(lastCombatWeapon)
end))

-- ============================================================================
-- Zero-Miss Crit Window & Ultra-Light Stepped / Heartbeat Loops
-- ============================================================================
local headCritPayloadTbl = { target = nil, swingNonce = nil, hitPt = nil }
local meleePayloadTbl = { target = nil, swingNonce = nil }

local function processCritFrame(now)
    if not swingState.active then return end
    local elapsed = now - swingState.startT
    if elapsed >= swingState.dur * 0.94 then
        swingState.active = false
        return
    end
    if not state.critEnabled or swingState.critConfirmed or myCache.weapon ~= "bat" then
        return
    end
    if elapsed < swingState.earliestCritT then
        return
    end

    local cand = findCritWindowTarget(swingState.maxCritRange, swingState.target, critCandBuf)
    if not cand then
        return
    end

    if swingState.critAttempts < 12 then
        local pastGrace = elapsed >= (swingState.earliestCritT + 0.03)
        local nearEnd = elapsed >= (swingState.bodyFallbackT - 0.06)
        local angleOk = cand.inFrontCone or pastGrace or (nearEnd and cand.frontDot >= -0.05)
        if (cand.dist <= 5.2 or pastGrace) and angleOk then
            local dtSinceFire = now - swingState.lastCritFireT
            local closedSweetSpot = (swingState.critAttempts > 0 and (swingState.lastFireDist - cand.dist >= 0.30 or (swingState.lastFireDist > 4.25 and cand.dist <= 3.95)) and dtSinceFire >= 0.035)
            local enteredFrontCone = (swingState.critAttempts > 0 and not swingState.lastFireInCone and cand.inFrontCone and dtSinceFire >= 0.035)
            if (swingState.critAttempts == 0) or (dtSinceFire >= 0.045) or closedSweetSpot or enteredFrontCone then
                swingState.critAttempts += 1
                swingState.lastCritFireT = now
                swingState.lastFireDist = cand.dist
                swingState.lastFireInCone = cand.inFrontCone
                swingState.critSent = true
                headCritPayloadTbl.target = cand.model
                headCritPayloadTbl.swingNonce = swingState.swingNonce
                headCritPayloadTbl.hitPt = cand.head.Position + Vector3.new(0, 0.02, 0)
                pcall(realFireServer, CombatRemote, "batHeadCrit", headCritPayloadTbl)
                return
            end
        end
    end

    if elapsed >= swingState.bodyFallbackT and not swingState.meleeSent and not swingState.critConfirmed then
        swingState.meleeSent = true
        meleePayloadTbl.target = cand.model
        meleePayloadTbl.swingNonce = swingState.swingNonce
        pcall(realFireServer, CombatRemote, "meleeContact", meleePayloadTbl)
    end
end

local function processKnifeMeleeFrame(now)
    if not knifeSwing.active then return end
    local elapsed = now - knifeSwing.startT
    if elapsed >= knifeSwing.latestT or elapsed >= knifeSwing.dur * 0.94 then
        knifeSwing.active = false
        return
    end
    if not state.critEnabled or knifeSwing.confirmed or knifeSwing.meleeSent or myCache.weapon ~= "knife" then
        return
    end
    if elapsed < knifeSwing.earliestT then
        return
    end
    local cand = findCritWindowTarget(5.05, knifeSwing.target, critCandBuf, true)
    if not cand then
        return
    end
    if cand.dist <= 4.75 then
        knifeSwing.meleeSent = true
        meleePayloadTbl.target = cand.model
        meleePayloadTbl.swingNonce = knifeSwing.swingNonce
        pcall(realFireServer, CombatRemote, "meleeContact", meleePayloadTbl)
        autoEmoState.lastSentT = 0
        knifeDodgeState.lastSentT = 0
    end
end

local function computeSmoothLookDir(curLook, targetDir, dt, tighten)
    local dot = math.clamp(curLook:Dot(targetDir), -1, 1)
    if dot > 0.999 then return targetDir end
    local safeCur = curLook
    if dot < -0.96 then
        local perp = Vector3.new(-targetDir.Z, 0, targetDir.X)
        safeCur = (curLook + perp * 0.25).Unit
    end
    local rate = tighten and 26 or 18
    local alpha = 1 - math.exp(-rate * dt)
    local blended = safeCur:Lerp(targetDir, math.clamp(alpha, 0.08, 1))
    return (blended.Magnitude > 0.001) and blended.Unit or targetDir
end

local steppedGeomBuf = {}

local steppedKnifeBuf = {}
local steppedBatBuf = {}

local function computeEvadeAngleVec(toAttackerDir, backBias, sideSign)
    local px, pz = -toAttackerDir.Z, toAttackerDir.X
    local sideScale = math.sqrt(math.max(0, 1 - backBias * backBias)) * sideSign
    local ex = -toAttackerDir.X * backBias + px * sideScale
    local ez = -toAttackerDir.Z * backBias + pz * sideScale
    local m = math.sqrt(ex * ex + ez * ez)
    return (m > 0.001) and Vector3.new(ex / m, 0, ez / m) or Vector3.new(-toAttackerDir.X, 0, -toAttackerDir.Z)
end

local function chooseHardHeadEvadeDir(myLook, toBatDir, kt, activeKnife)
    local px, pz = -toBatDir.Z, toBatDir.X
    local prefSide = (myLook.X * px + myLook.Z * pz) >= 0 and 1 or -1
    -- Default 135 deg away (dot = -0.707 << 0.173648 threshold); tighten to 102 deg (-0.21) if needed for multi-threat
    local candA = computeEvadeAngleVec(toBatDir, 0.70710678, prefSide)
    if not kt then
        return candA
    end
    local candB = computeEvadeAngleVec(toBatDir, 0.70710678, -prefSide)
    local dA = candA:Dot(kt.flatDir)
    local dB = candB:Dot(kt.flatDir)
    local best135 = (dA >= dB) and candA or candB
    local minKnifeDot = activeKnife and 0.50 or 0.25
    if best135:Dot(kt.flatDir) >= minKnifeDot then
        return best135
    end
    local compA = computeEvadeAngleVec(toBatDir, 0.21, prefSide)
    local compB = computeEvadeAngleVec(toBatDir, 0.21, -prefSide)
    local best102 = (compA:Dot(kt.flatDir) >= compB:Dot(kt.flatDir)) and compA or compB
    if best102:Dot(kt.flatDir) >= (activeKnife and 0.65 or 0.35) then
        return best102
    end
    return nil
end

local function applyDefenseOrient(fo, myHRP, myLook, targetDir, dt, immediate, modeName)
    local wasEnabled = fo.Enabled
    fo.Enabled = true
    fo.RigidityEnabled = false
    local aimDir = targetDir
    if not immediate then
        local refCF = wasEnabled and fo.CFrame or myHRP.CFrame
        local curFlat = Vector3.new(refCF.LookVector.X, 0, refCF.LookVector.Z)
        curFlat = (curFlat.Magnitude > 0.001) and curFlat.Unit or myLook
        aimDir = computeSmoothLookDir(curFlat, targetDir, dt, true)
        fo.MaxAngularVelocity = 38
        fo.Responsiveness = 50
    else
        -- Active incoming swing: zero double-lerp lag, snap physically under ClientGuard caps (<= 48 / 65)
        fo.MaxAngularVelocity = 46
        fo.Responsiveness = 63
    end
    fo.CFrame = CFrame.lookAt(VEC_ZERO, aimDir)
    orientMode = modeName
end

pcall(RunService.UnbindFromRenderStep, RunService, RENDER_BIND_NAME)
RunService:BindToRenderStep(RENDER_BIND_NAME, Enum.RenderPriority.Last.Value, function()
    if not active then return end
    if swingState.active then
        processCritFrame(os.clock())
    elseif knifeSwing.active then
        processKnifeMeleeFrame(os.clock())
    end
end)

trackConn(RunService.Stepped:Connect(function()
    if not active then return end
    local now = os.clock()
    local isSwinging = swingState.active or knifeSwing.active
    local manualWindow = (now - lastManualClickT) <= (myCache.weapon == "knife" and 0.72 or 0.40)
    local isCombatWeapon = (myCache.weapon == "bat" or myCache.weapon == "knife")
    local counterWindow = (myCache.weapon == "knife" and now <= knifeSwing.counterUntil)
    local activeKnifeSwing = now <= emoDefenseState.knifeThreatUntil
    local activeBatSwing = now <= emoDefenseState.batThreatUntil
    local emoAssistTgt = (myCache.weapon == "knife" and state.critEnabled) and (currentEmoInfo or currentTargetInfo) or nil
    local emoAssistReady = false
    if emoAssistTgt and autoEmoState.armed and emoAssistTgt.dist <= 4.6 and not activeBatSwing then
        local humRef = myCache.hum
        local md = humRef and humRef.MoveDirection or VEC_ZERO
        if md.Magnitude < 0.08 or emoAssistTgt.dist <= 3.6 or md.Unit:Dot(emoAssistTgt.flatDir) > -0.25 then
            emoAssistReady = true
        end
    end
    local needCritSteer = (isSwinging or manualWindow or counterWindow or emoAssistReady) and state.critEnabled and isCombatWeapon
    local hasKnifeGuard = activeKnifeSwing or (nearestKnifeInfo ~= nil and nearestKnifeInfo.dist <= 9.0)
    local hasBatGuard = activeBatSwing or (nearestBatInfo ~= nil and nearestBatInfo.dist <= 9.5)
    local needDefenseSteer = state.antiEmo and not isSwinging and not manualWindow and not emoAssistReady and (hasKnifeGuard or hasBatGuard)

    -- Zero-cost idle exit when neither swinging nor defending
    if not needCritSteer and not needDefenseSteer then
        lastSteppedT = now
        if orientMode ~= "none" then
            orientMode = "none"
            local fo = myCache.fo
            if fo and fo:IsA("AlignOrientation") then
                fo.MaxAngularVelocity = 16
                fo.Responsiveness = 22
            end
        end
        return
    end

    local dt = math.clamp(now - lastSteppedT, 0.001, 0.05)
    lastSteppedT = now

    if isMenuOrBusy() or isRelaxSafeNow() then
        orientMode = "none"
        return
    end

    local myHRP = myCache.hrp
    local hum = myCache.hum
    local fo = myCache.fo
    if not fo and myHRP then
        fo = myHRP:FindFirstChild("SaimaiFaceOrient")
        myCache.fo = fo
    end
    if not myHRP or not hum or hum.Health <= 0 then
        return
    end

    -- Priority 1: Brutal Crit & Hyper-Emo Target Lock
    if needCritSteer then
        local tgtModel = (swingState.active and swingState.target)
            or (knifeSwing.active and knifeSwing.target)
            or (emoAssistTgt and emoAssistTgt.model)
            or (currentTargetInfo and currentTargetInfo.model)
        if tgtModel and isValidEnemyModel(tgtModel) then
            local geom = evaluateTargetGeometry(myHRP, tgtModel, steppedGeomBuf)
            if geom and geom.dist <= getLockRange() then
                if fo and fo:IsA("AlignOrientation") then
                    local wasEnabled = fo.Enabled
                    fo.Enabled = true
                    fo.RigidityEnabled = false
                    local refCF = wasEnabled and fo.CFrame or myHRP.CFrame
                    local curFlat = Vector3.new(refCF.LookVector.X, 0, refCF.LookVector.Z)
                    curFlat = (curFlat.Magnitude > 0.001) and curFlat.Unit or geom.flatDir
                    local smoothDir = computeSmoothLookDir(curFlat, geom.flatDir, dt, true)
                    fo.MaxAngularVelocity = 45
                    fo.Responsiveness = 60
                    fo.CFrame = CFrame.lookAt(VEC_ZERO, smoothDir)
                    orientMode = "crit"
                end
                return
            end
        end
    end

    -- Priority 2: Max Hard-Head (Anti-Bat-Crit) + Anti-Emo Orientation
    if needDefenseSteer and fo and fo:IsA("AlignOrientation") then
        local kt = nil
        if activeKnifeSwing and isValidEnemyModel(emoDefenseState.knifeAttacker) then
            local g = evaluateTargetGeometry(myHRP, emoDefenseState.knifeAttacker, steppedKnifeBuf)
            if g and g.dist <= 11.5 then kt = g end
        end
        kt = kt or (nearestKnifeInfo and nearestKnifeInfo.dist <= 9.0 and nearestKnifeInfo or nil)

        local bt = nil
        if activeBatSwing and isValidEnemyModel(emoDefenseState.batAttacker) then
            local g = evaluateTargetGeometry(myHRP, emoDefenseState.batAttacker, steppedBatBuf)
            if g and g.dist <= 11.5 then bt = g end
        end
        bt = bt or (nearestBatInfo and nearestBatInfo.dist <= 9.5 and nearestBatInfo or nil)

        local myLook = Vector3.new(myHRP.CFrame.LookVector.X, 0, myHRP.CFrame.LookVector.Z)
        myLook = (myLook.Magnitude > 0.001) and myLook.Unit or VEC_FWD

        if bt then
            local batDot = myLook:Dot(bt.flatDir)
            if activeBatSwing or batDot > -0.45 then
                local evadeDir = chooseHardHeadEvadeDir(myLook, bt.flatDir, kt, activeKnifeSwing)
                if evadeDir then
                    applyDefenseOrient(fo, myHRP, myLook, evadeDir, dt, activeBatSwing, "hardHead")
                    return
                end
            end
        end

        if kt then
            local facingDot = myLook:Dot(kt.flatDir)
            if facingDot < 0.55 or (activeKnifeSwing and facingDot < 0.85) then
                applyDefenseOrient(fo, myHRP, myLook, kt.flatDir, dt, activeKnifeSwing, "antiEmo")
                return
            end
        end
    end

    if orientMode ~= "none" then
        orientMode = "none"
        if fo and fo:IsA("AlignOrientation") then
            fo.MaxAngularVelocity = 16
            fo.Responsiveness = 22
        end
    end
end))

local lastScanTick = 0
local lastUiTick = 0
trackConn(RunService.Heartbeat:Connect(function()
    if not active then return end
    local now = os.clock()
    if swingState.active then
        processCritFrame(now)
    elseif knifeSwing.active then
        processKnifeMeleeFrame(now)
    end

    -- Ultra-fast continuous stunRecover pump while stunned/ragdolled until stunRecovered clears it
    if state.fastRecover and (now < recoveryState.stunEnd or myCache.ragdoll) and not myCache.dead then
        triggerFastStunRecover(now)
    end

    local scanInterval = (swingState.active or knifeSwing.active or (currentTargetInfo ~= nil and currentTargetInfo.dist <= 9)
        or (nearestKnifeInfo ~= nil and nearestKnifeInfo.dist <= 12) or (nearestBatInfo ~= nil and nearestBatInfo.dist <= 10))
        and 0.025
        or 0.045
    if (now - lastScanTick) >= scanInterval then
        lastScanTick = now
        if isRelaxSafeNow() then
            currentTargetInfo = nil
            currentEmoInfo = nil
            altEmoModel = nil
            nearestKnifeInfo = nil
            nearestBatInfo = nil
            nearestThreatDist = math.huge
            updateTargetHighlight(nil)
            setAutoEmoHold(false, nil, false)
            setKnifeDodgeHold(false, "C", false)
        else
            local best, knife, bat, threatDist, emoBestScan, altEmo = scanEnvironment(getLockRange(), swingState.target or knifeSwing.target, scanBestBuf, scanKnifeBuf, scanBatBuf, scanEmoBuf)
            currentTargetInfo = best
            currentEmoInfo = emoBestScan
            altEmoModel = altEmo
            nearestKnifeInfo = knife
            nearestBatInfo = bat
            nearestThreatDist = threatDist
            updateTargetHighlight((myCache.weapon == "knife" and emoBestScan) or best)

            -- Auto Detect Weapon: ปากฉลาม ("knife") -> Hyper-Emo Triple-Lock (Aiming + Early DodgeHold + Priority/Cycle AutoEmoHold)
            local emoBest = currentEmoInfo or best
            if state.critEnabled and myCache.weapon == "knife" and emoBest and not emoBest.isRagdolled
               and not isMenuOrBusy() and not isAirborneNow() then
                local chosenEmoModel = emoBest.model
                if autoEmoState.target ~= chosenEmoModel and chosenEmoModel ~= nil then
                    emoLockStartT = now
                end
                -- If multiple close targets exist and current target hasn't popped Emo within 0.28s, cycle to alt candidate
                if emoBest.dist <= 4.6 and altEmoModel and altEmoModel ~= emoBest.model
                   and not knifeSwing.active and (now - emoLockStartT) >= 0.28 and (now - lastEmoLandedT) >= 0.35 then
                    if (now - emoCycleT) >= 0.22 then
                        emoCycleT = now
                        emoAltToggle = not emoAltToggle
                    end
                    if emoAltToggle then
                        chosenEmoModel = altEmoModel
                    end
                else
                    emoAltToggle = false
                end
                -- Periodic micro re-edge when stuck inside <=4.0m grab range without Emo firing (handles edge-based & CD recovery)
                if emoBest.dist <= 4.0 and not knifeSwing.active and (now - emoLockStartT) >= 0.40
                   and (now - lastEmoLandedT) >= 0.45 and (now - lastEmoReEdgeT) >= 0.45 then
                    lastEmoReEdgeT = now
                    emoReEdgeUntil = now + 0.045
                end
                if now < emoReEdgeUntil then
                    setAutoEmoHold(false, nil, true)
                else
                    local emoCd = (emoBest.dist <= 5.5) and 0.10 or 0.22
                    setAutoEmoHold(true, chosenEmoModel, false, emoCd)
                end
                local dodgeMax = knifeDodgeState.active and 11.5 or 10.2
                local wantDodge = (emoBest.dist <= dodgeMax) or (knifeSwing.active and emoBest.dist <= 15)
                local dodgeSide = getMoveDodgeSide()
                if emoBest.dist <= 4.2 and dodgeSide == "C" then
                    dodgeSide = (math.floor(now * 4) % 2 == 0) and "L" or "R"
                end
                local dodgeCd = (emoBest.dist <= 5.5) and 0.12 or 0.25
                setKnifeDodgeHold(wantDodge, dodgeSide, false, dodgeCd)
            else
                setAutoEmoHold(false, nil, false)
                setKnifeDodgeHold(false, "C", false)
            end
        end
    end

    if (autoEmoState.armed or knifeDodgeState.active) and (not state.critEnabled or myCache.weapon ~= "knife" or isMenuOrBusy() or isRelaxSafeNow() or isAirborneNow()) then
        setAutoEmoHold(false, nil, false)
        setKnifeDodgeHold(false, "C", false)
    end

    if not deathState.listenerBound then
        tryBindDeathRemote()
    end

    -- Fast Recover: Auto-Revive with precise retry + smart anti-carry ClearPed
    if myCache.dead then
        if not deathState.isDead then
            deathState.isDead = true
            deathState.reviveReadyAt = now + 0.12
            deathState.reviveSent = false
            deathState.matchBlocked = false
            recoveryState.lastRetryReviveT = 0
        end
        if state.fastRecover and DeathRemote and realDeathFire and not deathState.matchBlocked and myCache.matchId == nil then
            if deathState.reviveReadyAt > 0 and now >= deathState.reviveReadyAt and (not deathState.reviveSent or (now - recoveryState.lastRetryReviveT) >= 0.24) then
                deathState.reviveSent = true
                recoveryState.lastRetryReviveT = now
                local ok = pcall(realDeathFire, DeathRemote, "revive")
                if ok then
                    state.fastRecovers += 1
                end
            elseif not myCache.carried and not deathState.beingRevived and nearestThreatDist <= 12 and (now - deathState.lastClearPedT) >= 1.25 and now < (deathState.reviveReadyAt - 0.35) then
                deathState.lastClearPedT = now
                pcall(realDeathFire, DeathRemote, "clearPed")
            end
        end
    else
        deathState.isDead = false
    end

    -- Unified Server Aim Guard (Anti-Emo 100% + Knife Triple-Lock Emo 100%)
    local wantForceAim = shouldForceServerAim(now)
    local aimPushCd = (state.critEnabled and myCache.weapon == "knife") and 0.10 or 0.28
    if wantForceAim then
        if not myCache.aiming and (now - emoDefenseState.lastStancePushT) >= aimPushCd then
            emoDefenseState.lastStancePushT = now
            knifeForcedAim = (state.critEnabled and myCache.weapon == "knife")
            local hum = myCache.hum
            local moving = hum ~= nil and hum.MoveDirection.Magnitude > 0.1
            stancePushPayload.aiming = true
            stancePushPayload.moving = moving
            stancePushPayload.locoMode = moving and "run" or "idle"
            pcall(realFireServer, CombatRemote, "stance", stancePushPayload)
        end
    elseif knifeForcedAim then
        knifeForcedAim = false
        local hum = myCache.hum
        local moving = hum ~= nil and hum.MoveDirection.Magnitude > 0.1
        stancePushPayload.aiming = false
        stancePushPayload.moving = moving
        stancePushPayload.locoMode = moving and "run" or "idle"
        pcall(realFireServer, CombatRemote, "stance", stancePushPayload)
    end

    -- Anti-Emo Layer E4 (Backup proximity hop when Knife stalker walks behind back at very close range <=5.2m)
    -- Skip during active swings or while actively closing for our own Shark Knife Emo so we never cancel autoEmoHold.
    local selfEmoActive = (state.critEnabled and myCache.weapon == "knife" and autoEmoState.armed and currentEmoInfo ~= nil and currentEmoInfo.dist <= 6.5)
    if state.antiEmo and not selfEmoActive and nearestKnifeInfo and nearestKnifeInfo.dist <= 5.2
       and not swingState.active and not knifeSwing.active
       and (now - lastManualClickT) > 0.45 and (now - emoDefenseState.lastJumpT) >= 0.95
       and not isMenuOrBusy() and not isRelaxSafeNow() then
        local hum = myCache.hum
        local myHRP = myCache.hrp
        if hum and myHRP and not isAirborneNow() then
            local myLook = Vector3.new(myHRP.CFrame.LookVector.X, 0, myHRP.CFrame.LookVector.Z)
            if myLook.Magnitude > 0.001 and myLook.Unit:Dot(nearestKnifeInfo.flatDir) < 0.15 then
                emoDefenseState.lastJumpT = now
                hum.Jump = true
                if (now - emoDefenseState.lastEmoCountT) >= 0.5 then
                    emoDefenseState.lastEmoCountT = now
                    state.emosBlocked += 1
                end
            end
        end
    end

    if (now - lastUiTick) >= 0.12 then
        lastUiTick = now
        refreshUI()
    end
end))

-- ============================================================================
-- Clean Unload / Teardown
-- ============================================================================
_G.__SM_CritCleanup = function()
    active = false
    pcall(function() LocalPlayer:SetAttribute("SaimaiInfStamina", false) end)
    swingState.active = false
    knifeSwing.active = false
    if autoEmoState.armed then
        setAutoEmoHold(false, nil, false)
    end
    if knifeDodgeState.active then
        setKnifeDodgeHold(false, "C", false)
    end
    if knifeForcedAim then
        knifeForcedAim = false
        stancePushPayload.aiming = false
        stancePushPayload.moving = false
        stancePushPayload.locoMode = "idle"
        pcall(realFireServer, CombatRemote, "stance", stancePushPayload)
    end
    pcall(RunService.UnbindFromRenderStep, RunService, RENDER_BIND_NAME)
    clearHighlight()
    cleanupRegistry()

    if hookInstalled and oldNamecall and type(hookmetamethod) == "function" then
        local canRestore = true
        if type(getrawmetatable) == "function" and hookWrapper then
            local okMt, mt = pcall(getrawmetatable, game)
            if okMt and type(mt) == "table" and mt.__namecall ~= hookWrapper then
                canRestore = false
            end
        end
        if canRestore then
            pcall(hookmetamethod, game, "__namecall", oldNamecall)
        end
        hookInstalled = false
    end

    for i = #connections, 1, -1 do
        local c = connections[i]
        connections[i] = nil
        pcall(function() c:Disconnect() end)
    end

    safeIdentity()
    if hudGui and hudGui.Parent then
        pcall(function() hudGui:Destroy() end)
    end

    _G.__SM_CritState = nil
    _G.__SM_CritCleanup = nil
end

_G.__SM_CritState = {
    version = "AutoWeapon-CriEmo",
    state = state,
    swingState = swingState,
    autoEmoState = autoEmoState,
    emoDefenseState = emoDefenseState,
    deathState = deathState,
    hudGui = hudGui,
    hookInstalled = hookInstalled,
    findBestTarget = findBestTarget,
    findCritWindowTarget = findCritWindowTarget,
    findNearestKnifeThreat = findNearestKnifeThreat,
    evaluateTargetGeometry = evaluateTargetGeometry,
    getCurrentTarget = function() return currentTargetInfo end,
    refreshUI = refreshUI,
}

refreshUI()
print(string.format("[Saimai AutoWeapon: ฉลาม=Emo100%% / ไม้พลู=Cri100%% + Dash + Rec + AntiEmo] Loaded! Hook=%s Weapon=%s",
    tostring(hookInstalled), tostring(myCache.weapon)))

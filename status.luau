repeat task.wait() until game:IsLoaded()

local _duckEnv = (type(getgenv) == "function" and getgenv()) or _G
_duckEnv.DuckX_CONFIG = _duckEnv.DuckX_CONFIG or {
	room_type = {"Roleplay"}, -- Training / Roleplay
	Room_Number = 150,
	Auto_Transfer = false, -- true / false
	Auto_Transfer_Hop = true, -- ย้ายเซิร์ฟไปค้นหาเป้าหมายอัตโนมัติแล้วโอน จากนั้นกลับ Room_Number เดิม
	Transfer_Target = "", -- Roblox Username แบบเป๊ะๆ (ตัวเล็ก-ใหญ่ต้องตรงกัน)
	Transfer_At = 50000, -- โอนเมื่อเงินในบัญชี >= 50,000
	Transfer_Keep = 10000, -- เงินขั้นต่ำที่ต้องเหลือติดบัญชี (ไม่ต่ำกว่า 10,000)
	Auto_Reward = true, -- true / false (รับ Daily Login + Online Rewards อัตโนมัติทันทีเมื่อรับได้)
}

local DUCKX_HOP_FILE = "DuckX_TransferHop.json"
local DUCKX_TRAINING_PLACE_ID = 94073499984480

local function DuckX_ReadHopState()
	if type(readfile) ~= "function" then return nil end
	local ok, raw = pcall(readfile, DUCKX_HOP_FILE)
	if not ok or type(raw) ~= "string" or raw == "" then return nil end
	local okDec, tbl = pcall(function()
		return game:GetService("HttpService"):JSONDecode(raw)
	end)
	if okDec and type(tbl) == "table" then
		if tbl.startedAt and (os.time() - (tonumber(tbl.startedAt) or 0)) > 180 then
			return nil
		end
		return tbl
	end
	return nil
end

local function DuckX_WriteHopState(tbl)
	if type(writefile) ~= "function" then return end
	pcall(function()
		local json = game:GetService("HttpService"):JSONEncode(tbl or {})
		writefile(DUCKX_HOP_FILE, json)
	end)
end

local function DuckX_SerializeValue(v)
	local t = type(v)
	if t == "boolean" or t == "number" then
		return tostring(v)
	elseif t == "string" then
		return string.format("%q", v)
	elseif t == "table" then
		local parts = {}
		local isArr = (#v > 0)
		if isArr then
			for i = 1, #v do
				table.insert(parts, DuckX_SerializeValue(v[i]))
			end
		else
			for k, val in pairs(v) do
				if type(k) == "string" and (type(val) == "string" or type(val) == "number" or type(val) == "boolean" or type(val) == "table") then
					table.insert(parts, string.format("[%q] = %s", k, DuckX_SerializeValue(val)))
				end
			end
		end
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return "nil"
end

local function DuckX_QueueReexec()
	if type(queue_on_teleport) ~= "function" then return end
	local cfgLiteral = DuckX_SerializeValue(_duckEnv.DuckX_CONFIG or {})
	local payload = "getgenv().DuckX_CONFIG = " .. cfgLiteral .. "\n"
		.. "if type(readfile) == 'function' then\n"
		.. "  local ok, src = pcall(readfile, 'Saimai Town.luau')\n"
		.. "  if ok and type(src) == 'string' and #src > 0 then\n"
		.. "    local fn = loadstring(src)\n"
		.. "    if fn then fn() end\n"
		.. "  end\n"
		.. "end\n"
	pcall(queue_on_teleport, payload)
end

local function DuckX_AutoJoinConfiguredRoom()
	local cfg = _duckEnv.DuckX_CONFIG
	if type(cfg) ~= "table" then return end

	local rawType = cfg.room_type
	if type(rawType) == "table" then
		rawType = rawType[1]
	end
	local roomType = tostring(rawType or ""):lower()
	local isRoleplay = (roomType == "roleplay" or roomType == "rp")
	local isTraining = (roomType == "training" or roomType == "train")
	if not (isRoleplay or isTraining) then return end

	local roomNum = tonumber(cfg.Room_Number or cfg.room_number)
	if not roomNum or roomNum < 1 then return end
	roomNum = math.floor(roomNum)

	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Players = game:GetService("Players")
	local LocalPlayer = Players.LocalPlayer
	if not LocalPlayer then return end

	if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
		return
	end

	local roomRemote = ReplicatedStorage:FindFirstChild("SaimaiRoomRemote")
	if not (roomRemote and roomRemote:IsA("RemoteEvent")) then
		return
	end

	local function isRoomMenuOpen()
		if LocalPlayer:GetAttribute("SaimaiInLobby") == true then
			return true
		end
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local rb = pg and pg:FindFirstChild("SaimaiRoomBrowser")
		return (rb ~= nil and rb:IsA("ScreenGui") and rb.Enabled == true)
	end

	local detectDeadline = os.clock() + 1.5
	while os.clock() < detectDeadline and not isRoomMenuOpen() do
		task.wait(0.1)
	end
	if not isRoomMenuOpen() then
		return
	end

	local hop = DuckX_ReadHopState()

	-- Hop Phase: "search" -> query rpSearch for Transfer_Target, join their RP room
	if hop and hop.phase == "search" and type(hop.target) == "string" and hop.target ~= "" then
		local targetName = hop.target
		local rpDone = false
		local rpRoomsTbl = nil
		local rpLocked = false
		local searchDone = false
		local matchedRoomId = nil

		local conn
		conn = roomRemote.OnClientEvent:Connect(function(ev, data)
			if ev == "rpRoomsData" and type(data) == "table" then
				rpRoomsTbl = data.rooms
				rpDone = true
			elseif ev == "rpError" and type(data) == "table" then
				if data.locked then rpLocked = true end
				rpDone = true
			elseif ev == "rpSearchData" and type(data) == "table" then
				if type(data.matches) == "table" then
					local exactId, tagId
					for _, m in ipairs(data.matches) do
						if type(m) == "table" and m.id and type(m.name) == "string" then
							if m.name == targetName then
								exactId = tonumber(m.id)
								break
							elseif not tagId and m.name:find("@" .. targetName, 1, true) then
								tagId = tonumber(m.id)
							end
						end
					end
					matchedRoomId = exactId or tagId
				end
				searchDone = true
			end
		end)

		pcall(function() roomRemote:FireServer("rpRooms") end)
		local dl1 = os.clock() + 5
		while not rpDone and os.clock() < dl1 do
			task.wait(0.05)
		end

		if not rpLocked then
			pcall(function()
				roomRemote:FireServer("rpSearch", { query = string.lower(targetName) })
			end)
			local dl2 = os.clock() + 5
			while not searchDone and os.clock() < dl2 do
				task.wait(0.05)
			end
		end
		if conn then conn:Disconnect() end

		local canJoinTarget = false
		if matchedRoomId then
			local info = type(rpRoomsTbl) == "table" and rpRoomsTbl[matchedRoomId]
			canJoinTarget = (type(info) ~= "table") or (info.canJoin ~= false)
		end

		if matchedRoomId and canJoinTarget then
			DuckX_WriteHopState({
				phase = "transfer",
				target = targetName,
				returnRoom = tonumber(hop.returnRoom) or roomNum,
				startedAt = os.time(),
				cooldownUntil = os.time() + 45,
			})
			DuckX_QueueReexec()
			pcall(function()
				roomRemote:FireServer("rpJoin", { roomId = matchedRoomId })
			end)
			task.wait(2.5)
			return
		else
			-- Target offline or room full -> cooldown and return to configured Room_Number
			DuckX_WriteHopState({
				phase = "none",
				cooldownUntil = os.time() + 60,
			})
			-- Fall through to join configured Room_Number
		end
	elseif hop and hop.phase == "return" then
		DuckX_WriteHopState({
			phase = "none",
			cooldownUntil = tonumber(hop.cooldownUntil) or (os.time() + 45),
		})
	end

	if isRoleplay then
		local done = false
		local canJoin = true
		local locked = false
		local conn
		conn = roomRemote.OnClientEvent:Connect(function(ev, data)
			if ev == "rpRoomsData" and type(data) == "table" then
				local rooms = data.rooms
				local info = type(rooms) == "table" and rooms[roomNum]
				if type(info) == "table" and info.canJoin == false then
					canJoin = false
				end
				done = true
			elseif ev == "rpError" and type(data) == "table" then
				if data.locked then
					locked = true
				end
				done = true
			end
		end)
		pcall(function() roomRemote:FireServer("rpRooms") end)
		local waitDeadline = os.clock() + 5
		while not done and os.clock() < waitDeadline do
			task.wait(0.05)
		end
		if conn then conn:Disconnect() end
		if not locked and canJoin then
			DuckX_QueueReexec()
			pcall(function()
				roomRemote:FireServer("rpJoin", { roomId = roomNum })
			end)
			task.wait(1.5)
		end
	elseif isTraining then
		pcall(function()
			roomRemote:FireServer("joinRoom", { roomId = roomNum })
		end)
		local waitDeadline = os.clock() + 5
		while os.clock() < waitDeadline and LocalPlayer:GetAttribute("SaimaiInLobby") == true do
			task.wait(0.1)
		end
	end
end

pcall(DuckX_AutoJoinConfiguredRoom)

local DuckXUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/sodium-hub/ui/refs/heads/main/DuckX-UI-Library.luau"))()

-- ============================================================
-- Application / Hub Script (Ready to run & customize below)
-- ============================================================

-- Saimai Roleplay: Auto Farm Hub (Duck X / Sodium UI Library)
-- Library: C:\Users\Administrator\Downloads\My Project\Sodium Hub\Sodium_UI_Library

local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer

-- Clean up previous instance if re-executed
if getgenv then
	if getgenv()._SaimaiHubCleanup then
		pcall(getgenv()._SaimaiHubCleanup)
	end
	if getgenv()._SaimaiTunerCleanup then
		pcall(getgenv()._SaimaiTunerCleanup)
	end
end

-- Create Duck X Window
local Window = DuckXUI:CreateWindow({
	Title = "DUCK X",
	IslandTitle = "Saimai Auto Farm",
	Badge = "v2.0",
	Author = "Duck X",
	Folder = "SaimaiAutoFarm",
	Motion = "Full",
	ToggleKey = Enum.KeyCode.RightShift,
	Anonymous = true,
	AntiAFK = true,
	Resizable = true,
	AutoScale = true,
	AdaptivePortrait = true,
})

if getgenv then
	getgenv()._SaimaiHubCleanup = function()
		if getgenv()._SaimaiFarmOreCleanup then
			pcall(getgenv()._SaimaiFarmOreCleanup)
		end
		local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		end
		if Window and Window.Destroy then
			pcall(function() Window:Destroy() end)
		end
	end
end

-- ============================================================
-- MERGED MODULE: Auto Farm Ore
-- ============================================================
do
--[[
	Saimai Roleplay — Auto Farm Ore (DuckX UI Extension)
	Features:
	1. Auto Update Coordinate System (CollectionService signals + Workspace + FarmCarStash attrs + Streaming)
	2. Ragdoll Bypass TP (Enter Ragdoll -> Instant PivotTo -> Cancel Ragdoll immediately, no Tween)
	3. Full Auto Farm Ore State Machine (Mine -> OreNPC Process -> Economy Sell)
]]

if getgenv and getgenv()._SaimaiFarmOreCleanup then
	pcall(getgenv()._SaimaiFarmOreCleanup)
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local CollectionService = game:GetService("CollectionService")

local LocalPlayer = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared", 10)

local function safeRequire(mod)
	if not mod then return nil end
	local ok, res = pcall(require, mod)
	return ok and res or nil
end

local FarmConfig = safeRequire(Shared and Shared:FindFirstChild("FarmConfig"))
local OreProcessConfig = safeRequire(Shared and Shared:FindFirstChild("OreProcessConfig"))
local FarmSellConfig = safeRequire(Shared and Shared:FindFirstChild("FarmSellConfig"))
local RPItems = safeRequire(Shared and Shared:FindFirstChild("RPItems"))

local FarmRemote = ReplicatedStorage:WaitForChild("SaimaiFarmRemote", 10)
local FarmEvent = ReplicatedStorage:WaitForChild("SaimaiFarmEvent", 10)
local OreProcessRemote = ReplicatedStorage:WaitForChild("SaimaiOreProcess", 10)
local OreProcessEvent = ReplicatedStorage:WaitForChild("SaimaiOreProcessEvent", 10)
local FarmSellRemote = ReplicatedStorage:WaitForChild("SaimaiFarmSell", 10)
local FarmCarStashRemote = ReplicatedStorage:FindFirstChild("FarmCarStash")
local RPSet2Folder = ReplicatedStorage:WaitForChild("RPSet2", 10)
local RPSet2Request = RPSet2Folder and RPSet2Folder:WaitForChild("Request", 10)
local RPSet2Push = RPSet2Folder and RPSet2Folder:WaitForChild("Push", 10)
local RPSet2Config = safeRequire(Shared and Shared:FindFirstChild("RPSet2Config"))

-- ============================================================
-- 1. STATE & CONFIGURATION
-- ============================================================
local running = true
local connections = {}

local AutoState = {
	enabled = false,
	autoEat = false,
	isEating = false,
	farmMode = "Ore", -- "Fishing" | "Ore"
	sellAllFull = false, -- false = any ore >= 50 (recommended), true = all 4 ores >= 50
	autoVaultOre = false,
	vaultOres = {}, -- map: { [oreId] = true }
	isGliding = false,
	travelInfo = "",
	phase = "IDLE",
	zone = nil,
	cycles = 0,
	lastError = "",
	lastCashGain = 0,
	webhookUrl = "",
	autoWebhook = false,
	autoTransfer = false,
	transferTarget = nil, -- { userId, name, displayName, label }
	transferAmount = 50000,
	lastTransferAt = 0,
	farmEventState = nil, -- "full" | "stopped"
	farmEventReason = nil,
	processDone = false,
	processGot = nil,
	processReason = nil,
}

-- ============================================================
-- 2. AUTO UPDATE COORDINATE SYSTEM
-- ============================================================
local Coords = {
	mineZonePart = nil,
	minePos = Vector3.new(2341, 522, 229),
	mineSource = "fallback",
	mineUpdatedAt = 0,

	oreNpcModel = nil,
	oreNpcPos = Vector3.new(2048.53, 640.21, -188.87),
	oreNpcSource = "fallback",
	oreNpcUpdatedAt = 0,

	sellerModel = nil,
	sellerPos = Vector3.new(4687, 637.72, -320.77),
	sellerSource = "fallback",
	sellerUpdatedAt = 0,

	fishZonePart = nil,
	fishPos = Vector3.new(7267, 634, -112),
	fishSource = "fallback",
}

local function getModelInteractPos(inst)
	if not inst or not inst.Parent then return nil end
	if inst:IsA("BasePart") then
		return inst.Position
	end
	if inst:IsA("Model") then
		local promptAt = inst:FindFirstChild("PromptAt", true)
		if promptAt and promptAt:IsA("BasePart") then
			return promptAt.Position
		end
		local hrp = inst:FindFirstChild("HumanoidRootPart", true)
		if hrp and hrp:IsA("BasePart") then
			return hrp.Position
		end
		if inst.PrimaryPart then
			return inst.PrimaryPart.Position
		end
		local ok, pivot = pcall(function() return inst:GetPivot() end)
		if ok and pivot and pivot.Position.Magnitude > 5 then
			return pivot.Position
		end
		local okBox, boxCf = pcall(function() return inst:GetBoundingBox() end)
		if okBox and boxCf and boxCf.Position.Magnitude > 5 then
			return boxCf.Position
		end
		local anyPart = inst:FindFirstChildWhichIsA("BasePart", true)
		if anyPart and anyPart.Position.Magnitude > 5 then
			return anyPart.Position
		end
	end
	return nil
end

local function updateMineZoneFromPart(part)
	if not (part and part:IsA("BasePart") and part:IsDescendantOf(Workspace)) then
		return false
	end
	if part:GetAttribute("FarmId") ~= "Stone" then
		return false
	end
	local home = part:GetAttribute("Home")
	local targetPos = (typeof(home) == "Vector3") and home or part.Position
	Coords.mineZonePart = part
	Coords.minePos = targetPos
	Coords.mineSource = "live_tag"
	Coords.mineUpdatedAt = os.clock()
	return true
end

local function refreshMineCoords()
	-- 1) Live CollectionService tag SaimaiFarmZone (FarmId == "Stone")
	for _, inst in ipairs(CollectionService:GetTagged("SaimaiFarmZone")) do
		if updateMineZoneFromPart(inst) then
			return
		end
	end

	-- 2) Direct Workspace.MineFarm.FarmZone
	local mineFarm = Workspace:FindFirstChild("MineFarm")
	local fz = mineFarm and mineFarm:FindFirstChild("FarmZone")
	if fz and updateMineZoneFromPart(fz) then
		return
	end
	Coords.mineZonePart = nil

	-- 3) Live attribute MineFrame on FarmCarStash
	if FarmCarStashRemote then
		local mf = FarmCarStashRemote:GetAttribute("MineFrame")
		if typeof(mf) == "CFrame" then
			Coords.minePos = mf.Position
			Coords.mineSource = "attr_MineFrame"
			Coords.mineUpdatedAt = os.clock()
			return
		end
	end

	-- 4) Hardcoded verified fallback
	Coords.minePos = Vector3.new(2341, 522, 229)
	Coords.mineSource = "fallback"
	Coords.mineUpdatedAt = os.clock()
end

local function refreshOreNpcCoords()
	for _, inst in ipairs(CollectionService:GetTagged("SaimaiOreNPC")) do
		if inst:IsDescendantOf(Workspace) then
			local pos = getModelInteractPos(inst)
			if pos then
				Coords.oreNpcModel = inst
				Coords.oreNpcPos = pos
				Coords.oreNpcSource = "live_tag"
				Coords.oreNpcUpdatedAt = os.clock()
				return
			end
		end
	end

	local mineFarm = Workspace:FindFirstChild("MineFarm")
	local npc = mineFarm and mineFarm:FindFirstChild("OreNPC")
	local pos = getModelInteractPos(npc)
	if pos then
		Coords.oreNpcModel = npc
		Coords.oreNpcPos = pos
		Coords.oreNpcSource = "workspace"
		Coords.oreNpcUpdatedAt = os.clock()
		return
	end

	Coords.oreNpcModel = nil
	Coords.oreNpcPos = Vector3.new(2048.53, 640.21, -188.87)
	Coords.oreNpcSource = "fallback"
	Coords.oreNpcUpdatedAt = os.clock()
end

local function refreshSellerCoords()
	local function resolveSellerFrom(inst)
		if not (inst and inst:IsDescendantOf(Workspace)) then return nil, nil end
		local econ = inst:FindFirstChild("EconomyNPC", true)
		if econ then
			local p = getModelInteractPos(econ)
			if p and p.Magnitude > 5 then
				return econ, p
			end
		end
		local p = getModelInteractPos(inst)
		if p and p.Magnitude > 5 then
			return inst, p
		end
		return nil, nil
	end

	local sellerTag = (FarmSellConfig and FarmSellConfig.NpcTag) or "SaimaiFarmSeller"
	for _, inst in ipairs(CollectionService:GetTagged(sellerTag)) do
		local mdl, pos = resolveSellerFrom(inst)
		if mdl and pos then
			Coords.sellerModel = mdl
			Coords.sellerPos = pos
			Coords.sellerSource = "live_tag"
			Coords.sellerUpdatedAt = os.clock()
			return
		end
	end

	local market = Workspace:FindFirstChild("SaimaiGardenMarket")
	local mdl, pos = resolveSellerFrom(market)
	if mdl and pos then
		Coords.sellerModel = mdl
		Coords.sellerPos = pos
		Coords.sellerSource = "workspace"
		Coords.sellerUpdatedAt = os.clock()
		return
	end

	Coords.sellerModel = nil
	Coords.sellerPos = Vector3.new(4687, 637.72, -320.77)
	Coords.sellerSource = "fallback"
	Coords.sellerUpdatedAt = os.clock()
end

local function RefreshAllCoords()
	refreshMineCoords()
	refreshOreNpcCoords()
	refreshSellerCoords()
	local fz = Workspace:FindFirstChild("SaimaiFishingZone")
	if fz and fz:IsA("BasePart") then
		Coords.fishZonePart = fz
		Coords.fishPos = fz.Position
		Coords.fishSource = "live"
	end
end

local function InitCoordListeners()
	table.insert(connections, CollectionService:GetInstanceAddedSignal("SaimaiFarmZone"):Connect(function(inst)
		if inst:IsA("BasePart") and inst:GetAttribute("FarmId") == "Stone" then
			refreshMineCoords()
		end
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal("SaimaiFarmZone"):Connect(function(inst)
		if inst == Coords.mineZonePart then
			refreshMineCoords()
		end
	end))

	table.insert(connections, CollectionService:GetInstanceAddedSignal("SaimaiOreNPC"):Connect(function()
		refreshOreNpcCoords()
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal("SaimaiOreNPC"):Connect(function(inst)
		if inst == Coords.oreNpcModel then
			refreshOreNpcCoords()
		end
	end))

	local sellerTag = (FarmSellConfig and FarmSellConfig.NpcTag) or "SaimaiFarmSeller"
	table.insert(connections, CollectionService:GetInstanceAddedSignal(sellerTag):Connect(function()
		refreshSellerCoords()
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(sellerTag):Connect(function(inst)
		if inst == Coords.sellerModel then
			refreshSellerCoords()
		end
	end))

	if FarmCarStashRemote then
		table.insert(connections, FarmCarStashRemote:GetAttributeChangedSignal("MineFrame"):Connect(function()
			if Coords.mineSource ~= "live_tag" then
				refreshMineCoords()
			end
		end))
	end

	RefreshAllCoords()
end

-- ============================================================
-- 3. BYPASS TELEPORT + FAST RECOVERY & TP-SCOPED NO STUN
-- ============================================================
local RunService = game:GetService("RunService")

local lastRagdollDiveAt = 0
local lastRagdollEndAt = 0
local lastMicroHopAt = 0

local TPBridge = {
	fallGuardUntil = 0,
	recoverUntil = 0,
	camConnFn = nil,
	applyFn = nil,
	motorPlayer = nil,
	camRenderFn = nil,
	boundChar = nil,
}

local function refreshSaimaiCamBridge()
	local CombatRemote = ReplicatedStorage:FindFirstChild("CombatRemote")
	if CombatRemote and type(getconnections) == "function" then
		if not TPBridge.camConnFn then
			for _, conn in ipairs(getconnections(CombatRemote.OnClientEvent)) do
				local fn = conn.Function
				local info = fn and type(debug) == "table" and debug.getinfo and debug.getinfo(fn)
				if info and tostring(info.source):find("SaimaiCamera", 1, true) then
					TPBridge.camConnFn = fn
					break
				end
			end
		end
		if TPBridge.camConnFn and debug.getupvalue then
			local okA, applyFn = pcall(debug.getupvalue, TPBridge.camConnFn, 24)
			if okA and type(applyFn) == "function" then
				TPBridge.applyFn = applyFn
			end
			local okM, mp = pcall(debug.getupvalue, TPBridge.camConnFn, 10)
			if okM and type(mp) == "table" and type(mp.stop) == "function" then
				TPBridge.motorPlayer = mp
			end
		end
	end
	if not TPBridge.camRenderFn and type(getgc) == "function" and debug.getinfo and debug.getupvalues then
		for _, fn in ipairs(getgc(false)) do
			if type(fn) == "function" then
				local okI, di = pcall(debug.getinfo, fn)
				if okI and di and tostring(di.source):find("SaimaiCamera", 1, true) and di.numparams == 1 then
					local okU, ups = pcall(debug.getupvalues, fn)
					if okU and type(ups) == "table" and #ups > 60 and type(ups[91]) == "boolean" and type(ups[93]) == "number" then
						TPBridge.camRenderFn = fn
						break
					end
				end
			end
		end
	end
end

local function resetSaimaiFallTracker(hrp)
	refreshSaimaiCamBridge()
	local rfn = TPBridge.camRenderFn
	if rfn and debug.getupvalue and debug.setupvalue and hrp and hrp.Parent then
		pcall(function()
			if type(debug.getupvalue(rfn, 91)) == "boolean" then
				debug.setupvalue(rfn, 91, false) -- u71 (isAirborne)
			end
			if type(debug.getupvalue(rfn, 92)) == "boolean" then
				debug.setupvalue(rfn, 92, false) -- u72 (jumpAir)
			end
			if type(debug.getupvalue(rfn, 93)) == "number" then
				debug.setupvalue(rfn, 93, hrp.Position.Y) -- u75 (peakY)
			end
		end)
	end
end

local function clearSaimaiCamTPRecoveryLocks(ch, hrp, clearStunTimers)
	refreshSaimaiCamBridge()
	local cfn = TPBridge.camConnFn
	local afn = TPBridge.applyFn
	if cfn and debug.getupvalue and debug.setupvalue then
		pcall(function()
			if type(debug.getupvalue(cfn, 4)) == "boolean" then
				debug.setupvalue(cfn, 4, false) -- u59 (SaimaiCamera ragdoll lock)
			end
			if clearStunTimers then
				if type(debug.getupvalue(cfn, 11)) == "number" then
					debug.setupvalue(cfn, 11, 0) -- u96 (getUp / action lock)
				end
				if type(debug.getupvalue(cfn, 14)) == "number" then
					debug.setupvalue(cfn, 14, 0) -- u98 (movement lock)
				end
				if type(debug.getupvalue(cfn, 15)) == "number" then
					debug.setupvalue(cfn, 15, 0) -- u56 (TP/landing stun lock)
				end
				if type(debug.getupvalue(cfn, 16)) == "boolean" then
					debug.setupvalue(cfn, 16, false) -- u57
				end
			end
		end)
	end
	if afn and debug.getupvalue and debug.setupvalue then
		pcall(function()
			if type(debug.getupvalue(afn, 8)) == "number" then
				debug.setupvalue(afn, 8, 0) -- u77 (jump cd)
			end
			if type(debug.getupvalue(afn, 9)) == "number" then
				debug.setupvalue(afn, 9, 0) -- u78 (land cd)
			end
		end)
	end
	resetSaimaiFallTracker(hrp)
	local mp = TPBridge.motorPlayer
	if ch and ch.Parent and mp and type(mp.stop) == "function" then
		pcall(mp.stop, ch, "action", 0)
		if type(mp.play) == "function" then
			pcall(mp.play, ch, "loco", "LocoIdle", { loop = true, blendIn = 0.04 })
		end
	end
	if afn then
		pcall(afn)
	end
end

local function zeroVelocity(ch, hrp)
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

local function FastRecovery_Apply(ch, hum, hrp, opts)
	opts = opts or {}
	if not (ch and ch.Parent) then return end
	hum = hum or ch:FindFirstChildOfClass("Humanoid")
	hrp = hrp or ch:FindFirstChild("HumanoidRootPart")
	if not (hum and hum.Parent) then return end

	local serverRagdoll = (ch:GetAttribute("SaimaiRagdoll") == true)
	for _, desc in ipairs(ch:GetDescendants()) do
		if desc:IsA("BallSocketConstraint") then
			pcall(function() desc.Enabled = false end)
		elseif desc:IsA("Motor6D") or desc.ClassName == "AnimationConstraint" then
			pcall(function() desc.Enabled = true end)
		elseif not serverRagdoll and desc:IsA("WeldConstraint") and desc.Name == "SaimaiRagdollRootWeld" then
			pcall(function() desc.Enabled = false end)
		end
	end

	hum.PlatformStand = false
	hum.AutoRotate = true
	if hum.Health > 0 then
		pcall(function()
			hum:SetStateEnabled(Enum.HumanoidStateType.Running, true)
			hum:ChangeState(Enum.HumanoidStateType.Running)
		end)
	end

	clearSaimaiCamTPRecoveryLocks(ch, hrp, opts.clearStun ~= false)
	if hum.WalkSpeed < 1 and opts.clearStun ~= false then
		local mult = math.clamp(tonumber(LocalPlayer:GetAttribute("SaimaiSpeedMult")) or 1, 1, 4)
		hum.WalkSpeed = 7.2 * mult
	end
	if hrp and hrp.Parent then
		local mv = hrp:FindFirstChild("SaimaiMoveVel")
		if mv and mv:IsA("LinearVelocity") then
			mv.PlaneVelocity = Vector2.zero
			mv.Enabled = false
		end
		zeroVelocity(ch, hrp)
	end
end

local function setCharacterRagdoll(ch, hum, enable)
	if not (ch and ch.Parent and hum and hum.Parent) then
		return
	end
	if enable then
		ch:SetAttribute("SaimaiRagdoll", true)
		hum.PlatformStand = true
		hum.AutoRotate = false
		pcall(function()
			hum:ChangeState(Enum.HumanoidStateType.Ragdoll)
		end)
	else
		FastRecovery_Apply(ch, hum, ch:FindFirstChild("HumanoidRootPart"), { clearStun = true })
	end
end

-- Scoped listeners for TP cooldown accuracy, post-TP Fast Recovery (GetUp elimination), and zero hardFall damage/stun
pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
RunService:BindToRenderStep("DuckX_TPFallGuard", Enum.RenderPriority.Camera.Value, function()
	if os.clock() > TPBridge.fallGuardUntil then
		return
	end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hrp and hrp.Parent then
		resetSaimaiFallTracker(hrp)
	end
end)

local CombatRemoteInit = ReplicatedStorage:FindFirstChild("CombatRemote")
if CombatRemoteInit and CombatRemoteInit:IsA("RemoteEvent") then
	table.insert(connections, CombatRemoteInit.OnClientEvent:Connect(function(cmd, data)
		if cmd == "ragdoll" and type(data) == "table" then
			if data.active == true then
				lastRagdollDiveAt = os.clock()
			else
				lastRagdollEndAt = os.clock()
				if os.clock() <= TPBridge.recoverUntil then
					TPBridge.recoverUntil = 0
					local ch = LocalPlayer.Character
					local hum = ch and ch:FindFirstChildOfClass("Humanoid")
					local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
					if ch and hum and hum.Health > 0 then
						FastRecovery_Apply(ch, hum, hrp, { clearStun = true })
						task.defer(function()
							if running and ch.Parent and hum.Parent and hum.Health > 0 then
								FastRecovery_Apply(ch, hum, ch:FindFirstChild("HumanoidRootPart"), { clearStun = true })
							end
						end)
						task.delay(0.04, function()
							if running and ch.Parent and hum.Parent and hum.Health > 0 then
								FastRecovery_Apply(ch, hum, ch:FindFirstChild("HumanoidRootPart"), { clearStun = true })
							end
						end)
					end
				end
			end
		elseif cmd == "actionLock" and type(data) == "table" and os.clock() <= TPBridge.recoverUntil then
			local clip = tostring(data.rmClip or "")
			if clip == "" or clip:sub(1, 4) == "Land" or clip == "JumpLand" or clip:sub(1, 5) == "GetUp" then
				local ch = LocalPlayer.Character
				local hum = ch and ch:FindFirstChildOfClass("Humanoid")
				local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				task.defer(function()
					if running and ch and ch.Parent and hum and hum.Parent and hum.Health > 0 then
						FastRecovery_Apply(ch, hum, hrp, { clearStun = true })
					end
				end)
			end
		end
	end))
end

local function buildTPCastParams(ch)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local ignore = { ch }
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl.Character and pl.Character ~= ch then
			table.insert(ignore, pl.Character)
		end
	end
	for _, obj in ipairs(Workspace:GetChildren()) do
		if obj.Name == "FarmRing" or string.sub(obj.Name, 1, 10) == "LocalFarm_" or obj.Name == "SaimaiBots" or obj.Name == "SaimaiDummies" or obj:GetAttribute("SaimaiPlayerVehicle") == true then
			table.insert(ignore, obj)
		end
	end
	if Coords.oreNpcModel and Coords.oreNpcModel.Parent then table.insert(ignore, Coords.oreNpcModel) end
	if Coords.sellerModel and Coords.sellerModel.Parent then table.insert(ignore, Coords.sellerModel) end
	params.FilterDescendantsInstances = ignore
	return params
end

local function raycastGroundForTP(ch, targetPos)
	local rp = buildTPCastParams(ch)
	-- Start modestly above targetPos (+16 studs) so cave destinations (e.g. Mine at Y=522) don't hit high roofs
	local hit = Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 16, targetPos.Z), Vector3.new(0, -85, 0), rp)
	if hit and (hit.Position.Y - targetPos.Y) > 7 then
		hit = Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 4, targetPos.Z), Vector3.new(0, -65, 0), rp) or hit
	end
	return hit
end

local function findSafeGroundPos(ch, targetPos)
	local hit = raycastGroundForTP(ch, targetPos)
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

local function setCharacterNoclip(ch, enable, savedCollide)
	if not (ch and ch.Parent) then return savedCollide end
	if enable then
		local saved = {}
		for _, part in ipairs(ch:GetDescendants()) do
			if part:IsA("BasePart") then
				saved[part] = part.CanCollide
				part.CanCollide = false
			end
		end
		return saved
	else
		if type(savedCollide) == "table" then
			for part, wasCollide in pairs(savedCollide) do
				if part and part.Parent then
					part.CanCollide = wasCollide
				end
			end
		end
		return nil
	end
end

local function getNpcStandPos(npcModel, npcPos)
	if npcModel and npcModel.Parent then
		local ok, pv = pcall(function() return npcModel:GetPivot() end)
		if ok and typeof(pv) == "CFrame" then
			return pv.Position + pv.LookVector * 4
		end
	end
	return npcPos
end

local function pointInPartBox(part, pos)
	if not (part and part:IsA("BasePart")) then return false end
	local rel = part.CFrame:PointToObjectSpace(pos)
	local half = part.Size * 0.5
	return math.abs(rel.X) <= half.X and math.abs(rel.Z) <= half.Z and math.abs(rel.Y) <= half.Y
end

-- SafeZone explicitly allows ragdollDive (BampenZoneRules.ragdollDive = true); ONLY BampenZone blocks it
local function findBampenZonePart(pos)
	local bf = Workspace:FindFirstChild("BampenFolder")
	local bz = bf and bf:FindFirstChild("BampenZone")
	if bz and bz:IsA("BasePart") and pointInPartBox(bz, pos) then
		return bz
	end
	return nil
end

local function isInBampenBlockedZone(hrp)
	if not (hrp and hrp.Parent) then return false, nil end
	local bz = findBampenZonePart(hrp.Position)
	if bz then return true, bz end
	if LocalPlayer:GetAttribute("SaimaiBampenCombatLocked") == true then
		return true, nil
	end
	return false, nil
end

local function getBampenExitPoint(hrp, bz)
	if bz then
		local rel = bz.CFrame:PointToObjectSpace(hrp.Position)
		local half = bz.Size * 0.5
		local dx = (half.X + 3.0) - math.abs(rel.X)
		local dz = (half.Z + 3.0) - math.abs(rel.Z)
		if dx <= dz then
			return bz.CFrame:PointToWorldSpace(Vector3.new(rel.X >= 0 and (half.X + 3.0) or -(half.X + 3.0), rel.Y, rel.Z))
		else
			return bz.CFrame:PointToWorldSpace(Vector3.new(rel.X, rel.Y, rel.Z >= 0 and (half.Z + 3.0) or -(half.Z + 3.0)))
		end
	end
	return hrp.Position + Vector3.new(0, 14, 0)
end

local function BypassTP(targetPos, opts)
	opts = opts or {}
	local CombatRemote = ReplicatedStorage:FindFirstChild("CombatRemote")
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not (ch and hum and hrp and hum.Health > 0) then
		return false, "character_not_ready"
	end
	if not CombatRemote then
		return false, "no_combat_remote"
	end

	if hum.SeatPart ~= nil then
		hum.Sit = false
		task.wait(0.08)
	end

	local goalPos = (typeof(opts.targetCFrame) == "CFrame") and opts.targetCFrame.Position or targetPos
	local arriveR = opts.arriveRadius or 6.5
	if (hrp.Position - goalPos).Magnitude <= arriveR or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
		if opts.lookAt or opts.targetCFrame then
			local snapCF = makeTargetCFrame(hrp.Position, opts, hrp.CFrame)
			ch:PivotTo(snapCF)
			zeroVelocity(ch, hrp)
		end
		RefreshAllCoords()
		return true
	end

	-- Pre-stream destination immediately & engage TP-scoped fall-stun guard
	task.spawn(function()
		pcall(function()
			LocalPlayer:RequestStreamAroundAsync(goalPos, 4)
		end)
	end)
	TPBridge.fallGuardUntil = math.max(TPBridge.fallGuardUntil, os.clock() + 8.0)

	-- Tier 1: Zero-cooldown instant ground Micro-Hop (for adjustments <= 20 studs) with rubberband fallback
	local directDist = (hrp.Position - goalPos).Magnitude
	if not opts.forceRagdoll and directDist <= 20 and ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - lastMicroHopAt) >= 1.8 then
		local groundHit = raycastGroundForTP(ch, goalPos)
		local hopPos = groundHit and Vector3.new(goalPos.X, groundHit.Position.Y + 3.0, goalPos.Z) or (goalPos + Vector3.new(0, 2.5, 0))
		local hopCF = makeTargetCFrame(hopPos, opts, hrp.CFrame)
		local hopSaved = setCharacterNoclip(ch, true)
		ch:PivotTo(hopCF)
		zeroVelocity(ch, hrp)
		resetSaimaiFallTracker(hrp)
		setCharacterNoclip(ch, false, hopSaved)
		local checkEnd = os.clock() + 0.16
		while running and os.clock() < checkEnd do
			if opts.requireEnabled and not AutoState.enabled then
				return false, "disabled"
			end
			RunService.Heartbeat:Wait()
		end
		if ch.Parent and hrp.Parent and hum.Health > 0 then
			local errXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
			local err3D = (hrp.Position - hopPos).Magnitude
			if (errXZ <= 5.5 and err3D <= 8.5) or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
				lastMicroHopAt = os.clock()
				zeroVelocity(ch, hrp)
				resetSaimaiFallTracker(hrp)
				RefreshAllCoords()
				return true
			end
		end
	end

	-- Only reuse an active ragdoll if freshly entered (< 0.9s old); otherwise wait for clean cycle
	if ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) >= 0.9 then
		AutoState.isGliding = true
		AutoState.travelInfo = "⚡ รอจังหวะรี Ragdoll..."
		local waitOld = os.clock() + 3.5
		while running and ch.Parent and hrp.Parent and hum.Health > 0 and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < waitOld do
			if opts.requireEnabled and not AutoState.enabled then
				AutoState.isGliding = false
				AutoState.travelInfo = ""
				return false, "disabled"
			end
			RunService.Heartbeat:Wait()
		end
	end

	-- Tier 2: Grounded RagdollDive BypassTP (exact ~4.48s server cooldown, 0 jump, works inside SafeZone)
	local cdLeft = (lastRagdollDiveAt + 4.40) - os.clock()
	if cdLeft > 0 and ch:GetAttribute("SaimaiRagdoll") ~= true then
		AutoState.isGliding = true
		local cdEnd = os.clock() + cdLeft
		while running and os.clock() < cdEnd do
			if ch:GetAttribute("SaimaiRagdoll") == true then break end
			if opts.requireEnabled and not AutoState.enabled then
				AutoState.isGliding = false
				AutoState.travelInfo = ""
				return false, "disabled"
			end
			if not (ch.Parent and hrp.Parent and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
				AutoState.isGliding = false
				AutoState.travelInfo = ""
				return false, "dead"
			end
			AutoState.travelInfo = string.format("⏳ รอคูลดาวน์ TP (%.1fวิ)", math.max(0, cdEnd - os.clock()))
			task.wait(0.05)
		end
	end

	AutoState.isGliding = true
	AutoState.travelInfo = "⚡ BypassTP..."

	local ragOk = (ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) < 0.9)
	local preSavedCollide = nil
	local origPos = hrp.Position

	if not ragOk then
		-- Trigger directly from standing (~55-75ms); only escape horizontally if inside BampenZone
		for attempt = 1, 3 do
			if not (running and ch.Parent and hrp.Parent and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
				break
			end
			if opts.requireEnabled and not AutoState.enabled then
				break
			end
			if ch:GetAttribute("SaimaiRagdoll") == true then
				ragOk = true
				break
			end

			local inBampen, bz = isInBampenBlockedZone(hrp)
			if inBampen then
				if not preSavedCollide then
					preSavedCollide = setCharacterNoclip(ch, true)
				end
				local exitPt = getBampenExitPoint(hrp, bz)
				local exitConn = RunService.Stepped:Connect(function()
					if type(preSavedCollide) == "table" then
						for p in pairs(preSavedCollide) do
							if p and p.Parent then p.CanCollide = false end
						end
					end
					if hrp and hrp.Parent and ch:GetAttribute("SaimaiRagdoll") ~= true then
						ch:PivotTo(CFrame.new(exitPt))
						zeroVelocity(ch, hrp)
					end
				end)
				for i = 1, 18 do
					if not (running and ch.Parent and hrp.Parent and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
						break
					end
					if i == 1 or i % 3 == 0 then
						if not findBampenZonePart(hrp.Position) then
							pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
						end
					end
					RunService.Heartbeat:Wait()
					if ch:GetAttribute("SaimaiRagdoll") == true then
						ragOk = true
						lastRagdollDiveAt = os.clock()
						break
					end
				end
				exitConn:Disconnect()
				if ragOk then break end
				if ch.Parent and hrp.Parent then
					ch:PivotTo(CFrame.new(origPos))
					zeroVelocity(ch, hrp)
				end
			else
				-- Poll ragdollDive every ~0.08s up to 0.56s cleanly without jumping or draining stamina
				local fireTryAt = 0
				local tryDeadline = os.clock() + 0.58
				while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < tryDeadline do
					if LocalPlayer:GetAttribute("SaimaiDead") == true or (opts.requireEnabled and not AutoState.enabled) then
						break
					end
					if ch:GetAttribute("SaimaiRagdoll") == true then
						ragOk = true
						lastRagdollDiveAt = os.clock()
						break
					end
					if (os.clock() - fireTryAt) >= 0.09 then
						fireTryAt = os.clock()
						pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
					end
					RunService.Heartbeat:Wait()
				end
				if ch:GetAttribute("SaimaiRagdoll") == true then
					ragOk = true
					lastRagdollDiveAt = os.clock()
				end
				if ragOk then break end
			end
			task.wait(0.08)
		end
	end

	if not ragOk then
		if preSavedCollide then
			setCharacterNoclip(ch, false, preSavedCollide)
			if ch.Parent and hrp.Parent then
				ch:PivotTo(CFrame.new(origPos))
				zeroVelocity(ch, hrp)
			end
		end
		AutoState.isGliding = false
		AutoState.travelInfo = ""
		return false, "ragdoll_dive_failed"
	end

	TPBridge.recoverUntil = os.clock() + 4.8
	TPBridge.fallGuardUntil = os.clock() + 5.5

	local savedCollide = preSavedCollide or setCharacterNoclip(ch, true)
	local stepConn
	local ok, err = pcall(function()
		-- Wait briefly (<= 0.65s) if destination ground collision is still streaming in
		local streamDeadline = os.clock() + 0.65
		local gHit = raycastGroundForTP(ch, goalPos)
		while not gHit and os.clock() < streamDeadline do
			ch:PivotTo(CFrame.new(goalPos + Vector3.new(0, 3, 0)))
			zeroVelocity(ch, hrp)
			RunService.Heartbeat:Wait()
			gHit = raycastGroundForTP(ch, goalPos)
		end

		local tpPos = findSafeGroundPos(ch, goalPos)
		local tpCF = makeTargetCFrame(tpPos, opts, hrp.CFrame)

		stepConn = RunService.Stepped:Connect(function()
			if type(savedCollide) == "table" then
				for p in pairs(savedCollide) do
					if p and p.Parent then p.CanCollide = false end
				end
			end
			if ch and ch.Parent and hrp and hrp.Parent then
				zeroVelocity(ch, hrp)
				ch:PivotTo(tpCF)
			end
		end)

		ch:PivotTo(tpCF)
		zeroVelocity(ch, hrp)

		-- Hold PivotTo cleanly for ~0.46s so server reliably replicates destination with 0% rubberband
		local syncEnd = os.clock() + 0.46
		while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < syncEnd do
			if opts.requireEnabled and not AutoState.enabled then break end
			zeroVelocity(ch, hrp)
			RunService.Heartbeat:Wait()
		end

		if stepConn then stepConn:Disconnect(); stepConn = nil end
		setCharacterNoclip(ch, false, savedCollide)
		savedCollide = nil

		-- Clear client ragdoll constraints + SaimaiCamera lock so character settles upright & ends ragdoll sooner (~1.77s)
		FastRecovery_Apply(ch, hum, hrp, { clearStun = true })
		local finalPos = findSafeGroundPos(ch, goalPos)
		local finalCF = makeTargetCFrame(finalPos, opts, tpCF)
		ch:PivotTo(finalCF)
		zeroVelocity(ch, hrp)

		if opts.fastAction ~= true then
			AutoState.travelInfo = "⚡ FastRecovery..."
			local waitEnd = os.clock() + 3.6
			while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < waitEnd do
				if opts.requireEnabled and not AutoState.enabled then break end
				if ch:GetAttribute("SaimaiRagdoll") ~= true then
					break
				end
				RunService.Heartbeat:Wait()
			end
			if ch.Parent and hrp.Parent and hum.Health > 0 then
				FastRecovery_Apply(ch, hum, hrp, { clearStun = true })
				local settlePos = findSafeGroundPos(ch, goalPos)
				ch:PivotTo(makeTargetCFrame(settlePos, opts, finalCF))
				zeroVelocity(ch, hrp)
				task.defer(function()
					if running and ch.Parent and hum.Parent and hum.Health > 0 then
						FastRecovery_Apply(ch, hum, ch:FindFirstChild("HumanoidRootPart"), { clearStun = true })
					end
				end)
			end
			TPBridge.recoverUntil = 0
		end
	end)

	if stepConn then pcall(function() stepConn:Disconnect() end) end
	if savedCollide then setCharacterNoclip(ch, false, savedCollide) end
	zeroVelocity(ch, hrp)
	resetSaimaiFallTracker(hrp)
	AutoState.isGliding = false
	AutoState.travelInfo = ""

	if not ok then
		return false, tostring(err)
	end

	RefreshAllCoords()
	return true
end

-- ============================================================
-- 4. BAG, READY & STATE MACHINE HELPERS
-- ============================================================
local ORE_IDS = { "Iron", "Gold", "Ruby", "Diamond" }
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

local function AutoFarm_Count(id)
	if RPItems and type(RPItems.getItemCountFromPlayer) == "function" then
		local ok, cnt = pcall(RPItems.getItemCountFromPlayer, LocalPlayer, id)
		if ok and type(cnt) == "number" then
			return cnt
		end
	end
	return tonumber(LocalPlayer:GetAttribute("SaimaiBagItem_" .. id)) or 0
end

local function AutoFarm_GetLimit(id)
	if RPItems and RPItems.CarryLimits and RPItems.CarryLimits[id] then
		return tonumber(RPItems.CarryLimits[id]) or 50
	end
	return (RPItems and tonumber(RPItems.OreLimit)) or 50
end

local function AutoFarm_IsOreFull()
	if AutoState.sellAllFull then
		for _, id in ipairs(ORE_IDS) do
			if AutoFarm_Count(id) < AutoFarm_GetLimit(id) then
				return false
			end
		end
		return true
	else
		for _, id in ipairs(ORE_IDS) do
			if AutoFarm_Count(id) >= AutoFarm_GetLimit(id) then
				return true
			end
		end
		return false
	end
end

local function AutoFarm_GetCash()
	local attrCash = LocalPlayer:GetAttribute("Cash")
	if type(attrCash) == "number" then return attrCash end
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local cv = pd and pd:FindFirstChild("Cash")
	if cv and cv:IsA("ValueBase") then return tonumber(cv.Value) or 0 end
	return 0
end

local function AutoFarm_GetBank()
	local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
	local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
	if bankReq and bankReq:IsA("RemoteFunction") then
		local ok, res = pcall(function()
			return bankReq:InvokeServer("init")
		end)
		if ok and type(res) == "table" and type(res.bank) == "number" then
			return math.floor(res.bank)
		end
	end
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local bv = pd and pd:FindFirstChild("Bank")
	if bv and bv:IsA("ValueBase") then return tonumber(bv.Value) or 0 end
	return 0
end

local function AutoFarm_FormatNumber(n)
	local num = math.floor(tonumber(n) or 0)
	local s = tostring(math.abs(num))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (num < 0 and "-" or "") .. formatted
end

local function AutoFarm_FormatDuration(sec)
	local s = math.max(0, math.floor(tonumber(sec) or 0))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local r = s % 60
	if h > 0 then
		return string.format("%dh %dm %ds", h, m, r)
	elseif m > 0 then
		return string.format("%dm %ds", m, r)
	end
	return string.format("%ds", r)
end

local function AutoFarm_SendWebhook(isTest, sellType, cashGain)
	local url = tostring(AutoState.webhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if url == "" or not url:match("^https?://") then
		return false, "กรุณาใส่ Webhook URL ให้ถูกต้อง"
	end
	local reqFn = request or http_request or (syn and syn.request) or (http and http.request)
	if type(reqFn) ~= "function" then
		return false, "ไม่พบฟังก์ชัน HTTP request"
	end

	local cash = AutoFarm_GetCash()
	local bank = AutoFarm_GetBank()
	local totalMoney = cash + bank
	local onlineSec = math.max(0, math.floor(workspace.DistributedGameTime or 0))
	local gain = tonumber(cashGain) or 0
	local mode = sellType or AutoState.farmMode or "Auto"

	local fields = {
		{ name = "👤 ตัวละคร", value = tostring(LocalPlayer.Name), inline = true },
		{ name = "⏱️ เวลาที่ออนไลน์", value = AutoFarm_FormatDuration(onlineSec), inline = true },
		{ name = "💵 เงินสด (Cash)", value = "$" .. AutoFarm_FormatNumber(cash), inline = true },
		{ name = "🏦 ธนาคาร (Bank)", value = "$" .. AutoFarm_FormatNumber(bank), inline = true },
		{ name = "💰 เงินทั้งหมด (Total)", value = "$" .. AutoFarm_FormatNumber(totalMoney), inline = true },
	}
	if not isTest then
		table.insert(fields, { name = "📈 ได้รับรอบนี้", value = "+$" .. AutoFarm_FormatNumber(gain), inline = true })
	end

	local payload = {
		username = "DuckX Hub • Saimai Town",
		embeds = {
			{
				title = isTest and "🔔 Test Webhook" or ("💰 สรุปการขาย (" .. tostring(mode) .. ")"),
				color = isTest and 5793266 or 5763719,
				fields = fields,
				footer = { text = "Saimai Town • " .. os.date("%Y-%m-%d %H:%M:%S") },
			},
		},
	}

	local okEnc, body = pcall(function()
		local HttpService = game:GetService("HttpService")
		return HttpService:JSONEncode(payload)
	end)
	if not okEnc then
		return false, "JSONEncode failed"
	end

	local okReq, res = pcall(reqFn, {
		Url = url,
		Method = "POST",
		Headers = { ["Content-Type"] = "application/json" },
		Body = body,
	})
	if not okReq then
		return false, tostring(res)
	end
	local code = type(res) == "table" and tonumber(res.StatusCode or res.Status) or 200
	if code and code >= 200 and code < 300 then
		return true
	end
	return false, "HTTP " .. tostring(code)
end

AutoFarm_IsAlive = function()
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

local function AutoFarm_IsReady(allowVehicle)
	if not AutoFarm_IsAlive() then return false end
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

local function AutoFarm_WaitReady(timeoutSec, allowVehicle)
	local deadline = os.clock() + (timeoutSec or 15)
	while AutoState.enabled and running and os.clock() < deadline do
		if not AutoFarm_IsAlive() then return false end
		if AutoFarm_IsReady(allowVehicle) then return true end
		task.wait(0.25)
	end
	return AutoFarm_IsReady(allowVehicle)
end

AutoFarm_InStoneZone = function(zone, pos, inset)
	if not (zone and zone:IsDescendantOf(Workspace)) then return false end
	local pad = tonumber(inset) or 0
	if pad == 0 and FarmConfig and type(FarmConfig.inZone) == "function" then
		local stoneDef = FarmConfig.get and FarmConfig.get("Stone")
		local ok, inside = pcall(FarmConfig.inZone, zone, stoneDef, pos, 0)
		if ok then return inside == true end
	end
	-- Fallback Box / Ring check (supports inward inset so BypassTP stops inside boundary)
	local rel = zone.CFrame:PointToObjectSpace(pos)
	if zone:GetAttribute("Box") == true then
		local halfX = math.max(1, zone.Size.X * 0.5 - pad)
		local halfZ = math.max(1, zone.Size.Z * 0.5 - pad)
		return math.abs(rel.X) <= halfX
			and math.abs(rel.Z) <= halfZ
			and math.abs(rel.Y) <= (pad > 0 and 15 or 25)
	end
	local r = math.max(1, 80 - pad)
	local dx, dz = pos.X - zone.Position.X, pos.Z - zone.Position.Z
	return (dx * dx + dz * dz) <= (r * r) and math.abs(pos.Y - zone.Position.Y) <= (pad > 0 and 15 or 25)
end

-- ============================================================
-- 5. PHASE IMPLEMENTATIONS
-- ============================================================
local function AutoFarm_FindStoneZone(timeoutSec)
	local deadline = os.clock() + (timeoutSec or 12)
	while AutoState.enabled and running and os.clock() < deadline do
		RefreshAllCoords()
		if Coords.mineZonePart and Coords.mineZonePart:IsDescendantOf(Workspace) then
			return Coords.mineZonePart
		end
		pcall(function()
			LocalPlayer:RequestStreamAroundAsync(Coords.minePos, 10)
		end)
		task.wait(0.4)
	end
	return Coords.mineZonePart
end

local AutoFarm_CheckAndEat

local function AutoFarm_FarmUntilFull(zone)
	local rockLimit = AutoFarm_GetLimit("Rock")
	if AutoFarm_Count("Rock") >= rockLimit then
		return true
	end

	local function isInsideMineEnough(pos)
		return AutoFarm_InStoneZone(zone, pos, 8) and AutoFarm_InStoneZone(zone, pos, 0)
	end

	local function ensureInZoneAndStart()
		if not (AutoState.enabled and running and AutoFarm_IsAlive()) then return false end
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not (ch and hum and hrp) then return false end
		if hum.SeatPart ~= nil then
			hum.Sit = false
			task.wait(0.08)
		end
		if not AutoFarm_InStoneZone(zone, hrp.Position, 0) then
			AutoState.lastError = "หลุดออกนอกเขตเหมือง กำลังกลับเข้าเขต..."
			BypassTP(Coords.minePos, { requireEnabled = true, stopCheck = isInsideMineEnough, fastAction = true })
			if not AutoFarm_IsAlive() then return false end
			hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			if not (hrp and AutoFarm_InStoneZone(zone, hrp.Position, 0)) then
				return false
			end
		end
		for attempt = 1, 5 do
			if not (AutoState.enabled and running and AutoFarm_IsAlive()) then return false end
			local ok, res = pcall(function()
				return FarmRemote:InvokeServer("start", zone)
			end)
			if ok and type(res) == "table" and res.ok then
				AutoState.lastError = ""
				return true
			end
			local msg = type(res) == "table" and tostring(res.msg or "") or ""
			if msg:find("เต็ม", 1, true) then
				AutoState.farmEventState = "full"
				return true
			end
			task.wait(0.25)
		end
		return false
	end

	AutoState.farmEventState = nil
	AutoState.farmEventReason = nil
	if not ensureInZoneAndStart() then
		AutoState.lastError = "เริ่มขุดหินไม่สำเร็จ (กำลังลองใหม่)"
		return false
	end

	local lastRockCount = AutoFarm_Count("Rock")
	local lastRockAt = os.clock()
	local deadline = os.clock() + 240

	while AutoState.enabled and running and os.clock() < deadline do
		if not AutoFarm_IsAlive() then
			AutoState.travelInfo = ""
			return false
		end

		if AutoFarm_IsOreFull() then
			pcall(function() FarmRemote:InvokeServer("stop") end)
			AutoState.travelInfo = ""
			return true
		end

		local curRock = AutoFarm_Count("Rock")
		AutoState.travelInfo = string.format("ขุดหิน %d/%d", curRock, rockLimit)
		if curRock > lastRockCount then
			lastRockCount = curRock
			lastRockAt = os.clock()
		end

		if curRock >= rockLimit or AutoState.farmEventState == "full" then
			pcall(function() FarmRemote:InvokeServer("stop") end)
			AutoState.travelInfo = ""
			return true
		end

		if AutoState.autoEat and (tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100) < 30 then
			pcall(function() FarmRemote:InvokeServer("stop") end)
			AutoState.travelInfo = ""
			return false
		end

		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hum and hum.SeatPart ~= nil then
			hum.Sit = false
		end

		-- Continuous zone boundary check (don't wait for FarmEvent)
		if not (hrp and AutoFarm_InStoneZone(zone, hrp.Position, 0)) then
			pcall(function() FarmRemote:InvokeServer("stop") end)
			AutoState.farmEventState = nil
			if not ensureInZoneAndStart() then
				AutoState.travelInfo = ""
				return false
			end
			lastRockAt = os.clock()
		elseif AutoState.farmEventState == "stopped" then
			local reason = AutoState.farmEventReason
			AutoState.farmEventState = nil
			AutoState.lastError = "ฟามหยุดชั่วคราว (" .. tostring(reason or "unknown") .. ") กำลังเริ่มใหม่..."
			if reason == "left" then
				BypassTP(Coords.minePos, { requireEnabled = true, stopCheck = isInsideMineEnough, fastAction = true })
			else
				task.wait(0.15)
			end
			if not ensureInZoneAndStart() then
				AutoState.travelInfo = ""
				return false
			end
			lastRockAt = os.clock()
		elseif (os.clock() - lastRockAt) > 7.5 then
			-- Watchdog: Rock didn't increase for 7.5s -> re-check readiness & restart farm
			AutoState.lastError = "ขุดหินค้าง >7.5วิ กำลังรีเฟรช..."
			pcall(function() FarmRemote:InvokeServer("stop") end)
			if not AutoFarm_WaitReady(8) or not ensureInZoneAndStart() then
				AutoState.travelInfo = ""
				return false
			end
			lastRockAt = os.clock()
		end

		task.wait(0.12)
	end

	pcall(function() FarmRemote:InvokeServer("stop") end)
	AutoState.travelInfo = ""
	return AutoFarm_Count("Rock") >= rockLimit
end

local function AutoFarm_ProcessOnce()
	local rockCount = AutoFarm_Count("Rock")
	if rockCount < 3 then
		return true
	end

	local okOpen, openState
	for _ = 1, 3 do
		local ok, res = pcall(function()
			return OreProcessRemote:InvokeServer("open")
		end)
		if ok and type(res) == "table" then
			okOpen, openState = true, res
			break
		end
		task.wait(0.15)
	end
	if not okOpen or type(openState) ~= "table" then
		AutoState.lastError = "เปิด OreProcess ไม่สำเร็จ"
		return false
	end

	if openState.busy then
		AutoState.processDone = false
		local waitBusy = os.clock() + 180
		while AutoState.enabled and running and not AutoState.processDone and os.clock() < waitBusy do
			if not AutoFarm_IsAlive() then return false end
			if AutoFarm_IsOreFull() then
				pcall(function() OreProcessRemote:InvokeServer("cancel") end)
				return true
			end
			if AutoFarm_Count("Rock") < 3 then
				task.wait(0.15)
				return true
			end
			task.wait(0.15)
		end
		rockCount = AutoFarm_Count("Rock")
		if rockCount < 3 then return true end
	end

	AutoState.processDone = false
	AutoState.processGot = nil
	AutoState.processReason = nil

	local startRes
	for attempt = 1, 4 do
		if not (AutoState.enabled and running and AutoFarm_IsAlive()) then return false end
		local ok, res = pcall(function()
			return OreProcessRemote:InvokeServer("start", rockCount)
		end)
		if ok and type(res) == "table" and res.ok then
			startRes = res
			break
		end
		task.wait(0.2)
	end

	if not startRes then
		AutoState.lastError = "เริ่มคัดแร่ไม่สำเร็จ"
		return false
	end

	local totalRolls = tonumber(startRes.total) or math.floor(rockCount / 3)
	local timeout = totalRolls * 3 + 25
	local deadline = os.clock() + timeout

	while AutoState.enabled and running and not AutoState.processDone and os.clock() < deadline do
		if not AutoFarm_IsAlive() then
			AutoState.travelInfo = ""
			return false
		end
		if AutoFarm_IsOreFull() then
			pcall(function() OreProcessRemote:InvokeServer("cancel") end)
			AutoState.travelInfo = ""
			AutoState.lastError = ""
			return true
		end
		local remRockNow = AutoFarm_Count("Rock")
		AutoState.travelInfo = string.format("คัดแร่ (%d หิน)", remRockNow)
		if remRockNow < 3 then
			task.wait(0.15)
			AutoState.travelInfo = ""
			AutoState.lastError = ""
			return true
		end
		local hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp and (hrp.Position - Coords.oreNpcPos).Magnitude > 11 then
			AutoState.lastError = "ออกห่าง OreNPC กำลังกลับเข้าไป..."
			local standPos = getNpcStandPos(Coords.oreNpcModel, Coords.oreNpcPos)
			BypassTP(standPos, { requireEnabled = true })
			if not (AutoState.enabled and AutoFarm_IsAlive()) then
				AutoState.travelInfo = ""
				return false
			end
			local remRock = AutoFarm_Count("Rock")
			if remRock < 3 then
				AutoState.travelInfo = ""
				AutoState.lastError = ""
				return true
			end
			pcall(function() OreProcessRemote:InvokeServer("start", remRock) end)
		end
		task.wait(0.1)
	end
	AutoState.travelInfo = ""

	if AutoFarm_Count("Rock") < 3 then
		AutoState.lastError = ""
		return true
	end
	if AutoState.processReason == "left" then
		AutoState.lastError = "ออกห่างช่างคัดแร่เกิน 16 studs"
		return false
	end
	if AutoState.processDone then
		AutoState.lastError = ""
	end
	return AutoState.processDone
end

local function FarmSell_InvokeWithConfirm(action, arg1, arg2)
	local ok, res
	for _ = 1, 3 do
		task.wait(0.35)
		ok, res = pcall(function()
			return FarmSellRemote:InvokeServer(action, arg1, arg2)
		end)
		if ok and type(res) == "table" and (res.ok == true or type(res.quote) == "table") then
			break
		end
		if not (ok and type(res) == "table" and tostring(res.msg or ""):find("ช้าลง")) then
			break
		end
		task.wait(0.2)
	end
	for _ = 1, 3 do
		if not (ok and type(res) == "table" and type(res.quote) == "table" and type(res.quote.token) == "string") then
			break
		end
		local token = res.quote.token
		task.wait(0.35)
		ok, res = pcall(function()
			return FarmSellRemote:InvokeServer(action, arg1, arg2, token)
		end)
	end
	return ok, res
end

local function AutoFarm_SellOres()
	if not AutoFarm_WaitReady(10) then
		return false
	end

	local cashBefore = AutoFarm_GetCash()
	local openOk, openRes
	for attempt = 1, 4 do
		local ok, res = pcall(function()
			return FarmSellRemote:InvokeServer("open")
		end)
		if ok and type(res) == "table" and res.ok then
			openOk, openRes = true, res
			break
		end
		task.wait(0.15)
	end

	if not openOk then
		AutoState.lastError = "เปิด Economy ไม่สำเร็จ"
		return false
	end

	if AutoState.autoVaultOre then
		local hasKey = AutoFarm_Count("Key") >= 1
		local craftKeep = { Iron = 30, Gold = 20, Diamond = 5 }
		local sellList = { "Iron", "Gold", "Ruby", "Diamond", "Treasure" }

		for _, id in ipairs(sellList) do
			local cnt = AutoFarm_Count(id)
			if cnt > 0 then
				local sellAmt = 0
				if not hasKey then
					local need = craftKeep[id] or 0
					if cnt > need then
						sellAmt = cnt - need
					end
				else
					if not AutoState.vaultOres[id] then
						sellAmt = cnt
					end
				end

				if sellAmt > 0 then
					FarmSell_InvokeWithConfirm("sell", id, sellAmt)
					task.wait(0.05)
				end
			end
		end
	else
		local okAll, sellAllRes = FarmSell_InvokeWithConfirm("sellAll", "ore")

		-- Fallback: sell any remaining ore items individually
		if okAll and type(sellAllRes) == "table" and sellAllRes.state and type(sellAllRes.state.items) == "table" then
			for _, item in ipairs(sellAllRes.state.items) do
				if item.cat == "ore" and (tonumber(item.owned) or 0) > 0 then
					FarmSell_InvokeWithConfirm("sell", item.id, "all")
					task.wait(0.05)
				end
			end
		elseif not (okAll and type(sellAllRes) == "table" and sellAllRes.ok) then
			for _, id in ipairs(ORE_IDS) do
				if AutoFarm_Count(id) > 0 then
					FarmSell_InvokeWithConfirm("sell", id, "all")
					task.wait(0.05)
				end
			end
		end
	end

	for _ = 1, 4 do
		local gain = AutoFarm_GetCash() - cashBefore
		if gain > 0 then
			AutoState.lastCashGain = gain
			AutoState.lastError = ""
			if AutoState.autoWebhook then
				task.spawn(AutoFarm_SendWebhook, false, "Ore", gain)
			end
			return true
		end
		task.wait(0.05)
	end
	AutoState.lastCashGain = math.max(0, AutoFarm_GetCash() - cashBefore)
	AutoState.lastError = ""
	if AutoState.autoWebhook then
		task.spawn(AutoFarm_SendWebhook, false, "Ore", AutoState.lastCashGain)
	end
	return true
end

-- ============================================================
-- 6. LIFECYCLE & STATE MACHINE TICK
-- ============================================================
local function AutoFarm_Stop(reason)
	AutoState.enabled = false
	AutoState.isGliding = false
	AutoState.travelInfo = ""
	if AutoState.phase == "FARM_ROCK" and FarmRemote then
		pcall(function() FarmRemote:InvokeServer("stop") end)
	end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if ch and hum then
		FastRecovery_Apply(ch, hum, ch:FindFirstChild("HumanoidRootPart"), { clearStun = true })
	end
	AutoState.phase = "IDLE"
end

local function AutoFarm_Start()
	if game.PlaceId ~= 92008398898600 then
		AutoState.lastError = "ต้องอยู่ในแมพ Roleplay (PlaceId 92008398898600)"
		AutoState.enabled = false
		AutoState.phase = "IDLE"
		return
	end
	AutoState.lastError = ""
	AutoState.zone = nil
	AutoState.phase = "PREP"
	AutoState.enabled = true
	RefreshAllCoords()
end

local function AutoFarm_HandleDeath()
	AutoState.phase = "RESPAWN"
	AutoState.zone = nil
	AutoState.lastError = "ตัวละครตาย/หมดสติ กำลังรอเกิดใหม่..."
	local deathRemote = ReplicatedStorage:FindFirstChild("SaimaiDeathRemote")
	local deadSince = os.clock()
	local lastFireAt = 0
	local reviveAttempts = 0

	while AutoState.enabled and running do
		if AutoFarm_IsAlive() then
			AutoState.travelInfo = ""
			AutoState.lastError = ""
			task.wait(0.4)
			AutoState.phase = "PREP"
			return
		end

		local isSaimaiDead = LocalPlayer:GetAttribute("SaimaiDead") == true
		local deathDeadline = LocalPlayer:GetAttribute("SaimaiDeathDeadline")
		local nowServer = Workspace:GetServerTimeNow()

		if isSaimaiDead and type(deathDeadline) == "number" and nowServer < deathDeadline then
			local rem = math.max(1, math.ceil(deathDeadline - nowServer))
			AutoState.travelInfo = string.format("รอเกิด %ds", rem)
		elseif isSaimaiDead and deathRemote and (os.clock() - lastFireAt) >= 1.5 then
			lastFireAt = os.clock()
			reviveAttempts = reviveAttempts + 1
			if reviveAttempts <= 3 then
				AutoState.travelInfo = "กำลังกดเกิดตรงจุดเดิม..."
				pcall(function()
					deathRemote:FireServer("revive", deathDeadline)
				end)
			elseif reviveAttempts <= 6 then
				AutoState.travelInfo = "กำลังกลับโรงพยาบาล..."
				pcall(function()
					deathRemote:FireServer("hospital", deathDeadline)
				end)
			else
				AutoState.travelInfo = "กำลังบังคับเกิด (loopHospital)..."
				pcall(function()
					deathRemote:FireServer("loopHospital", deathDeadline)
				end)
			end
		elseif (os.clock() - deadSince) > 3 then
			AutoState.travelInfo = "รอตัวละครโหลด..."
		end

		task.wait(0.35)
	end
	AutoState.travelInfo = ""
end

local VAULT_KEY_RECIPE = { Iron = 30, Gold = 20, Diamond = 5 }

local function AutoFarm_HasVaultKey()
	return AutoFarm_Count("Key") >= 1
end

local function AutoFarm_CanCraftVaultKey()
	return AutoFarm_Count("Iron") >= VAULT_KEY_RECIPE.Iron
		and AutoFarm_Count("Gold") >= VAULT_KEY_RECIPE.Gold
		and AutoFarm_Count("Diamond") >= VAULT_KEY_RECIPE.Diamond
end

local function AutoFarm_HasSelectedVaultOre()
	for _, id in ipairs(ORE_IDS) do
		if AutoState.vaultOres[id] and AutoFarm_Count(id) > 0 then
			return true
		end
	end
	return false
end

local function AutoFarm_HasUnselectedOre()
	for _, id in ipairs(ORE_IDS) do
		if not AutoState.vaultOres[id] and AutoFarm_Count(id) > 0 then
			return true
		end
	end
	return false
end

local function AutoFarm_GetNextOreActionPhase(context)
	if not AutoState.autoVaultOre then
		if AutoFarm_IsOreFull() then
			return "TP_TO_SELLER"
		end
		if AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
			return "TP_TO_PROCESS"
		end
		return "TP_TO_MINE"
	end

	if not AutoFarm_HasVaultKey() then
		if AutoFarm_CanCraftVaultKey() then
			return "TP_TO_CRAFT_KEY"
		end
		if AutoFarm_IsOreFull() then
			return "TP_TO_SELLER"
		end
		if AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
			return "TP_TO_PROCESS"
		end
		return (context == "AFTER_FARM") and "TP_TO_PROCESS" or "TP_TO_MINE"
	end

	-- Has Key >= 1
	if context == "PREP" or context == "AFTER_PROCESS" then
		if AutoFarm_HasSelectedVaultOre() then
			return "TP_TO_VAULT"
		end
		if AutoFarm_HasUnselectedOre() then
			return "TP_TO_SELLER"
		end
	elseif context == "AFTER_FARM" then
		if AutoFarm_IsOreFull() then
			if AutoFarm_HasSelectedVaultOre() then
				return "TP_TO_VAULT"
			elseif AutoFarm_HasUnselectedOre() then
				return "TP_TO_SELLER"
			end
		end
		return "TP_TO_PROCESS"
	end

	if AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
		return "TP_TO_PROCESS"
	end
	return "TP_TO_MINE"
end

local function AutoFarm_FindCraftBenchPos(fromPos)
	local candidates = {}
	local benches = Workspace:FindFirstChild("RebelCraftBenches")
	if benches then
		for _, child in ipairs(benches:GetChildren()) do
			if child:GetAttribute("Bench") == "general" then
				local pos = child:IsA("Model") and child:GetPivot().Position or (child:IsA("BasePart") and child.Position)
				if pos then
					table.insert(candidates, pos)
				end
			end
		end
	end
	if #candidates == 0 then
		candidates = {
			Vector3.new(2616.3, 692.4, -3163.2),
			Vector3.new(8160.1, 646.0, -2780.5),
		}
	end
	local best, bestDist = candidates[1], math.huge
	for _, pos in ipairs(candidates) do
		local d = fromPos and (pos - fromPos).Magnitude or 0
		if d < bestDist then
			bestDist = d
			best = pos
		end
	end
	return best
end

local function AutoFarm_CraftVaultKey()
	if AutoFarm_HasVaultKey() then
		return true
	end
	if not AutoFarm_WaitReady(10) then
		return false
	end
	local rebelCraft = ReplicatedStorage:FindFirstChild("RebelCraft")
	if not (rebelCraft and rebelCraft:IsA("RemoteFunction")) then
		AutoState.lastError = "ไม่พบ Remote RebelCraft"
		return false
	end
	AutoState.travelInfo = "กำลังคราฟกุญแจตู้เซฟ..."
	local ok, res = pcall(function()
		return rebelCraft:InvokeServer("craft", "general", "g_key", 1, true, false, nil)
	end)
	task.wait(0.2)
	if AutoFarm_HasVaultKey() or (ok and type(res) == "table" and res.ok and res.success) then
		AutoState.lastError = ""
		return true
	end
	if ok and type(res) == "table" and res.msg then
		AutoState.lastError = "คราฟกุญแจไม่สำเร็จ: " .. tostring(res.msg)
	else
		AutoState.lastError = "คราฟกุญแจไม่สำเร็จ"
	end
	return false
end

local function AutoFarm_FindNearestVault(fromPos)
	local holdRemote = ReplicatedStorage:FindFirstChild("SaimaiLabelVaultHold")
	local list = {}
	if holdRemote then
		for _, vName in ipairs({ "Vault_RebelUp", "Vault_RebelDock" }) do
			local cf = holdRemote:GetAttribute(vName)
			local holdDur = tonumber(holdRemote:GetAttribute(vName .. "Hold")) or 0.3
			if typeof(cf) == "CFrame" then
				table.insert(list, { name = vName, cf = cf, hold = holdDur })
			end
		end
	end
	if #list == 0 then
		list = {
			{ name = "Vault_RebelUp", cf = CFrame.new(2606.14, 670.90, -3160.73), hold = 0.3 },
			{ name = "Vault_RebelDock", cf = CFrame.new(8099.20, 646.90, -2752.40), hold = 0.3 },
		}
	end
	local best, bestDist = list[1], math.huge
	for _, entry in ipairs(list) do
		local d = fromPos and (entry.cf.Position - fromPos).Magnitude or 0
		if d < bestDist then
			bestDist = d
			best = entry
		end
	end
	return best
end

local function AutoFarm_StoreOresInVault(vaultEntry)
	if not AutoFarm_WaitReady(10) then
		return false, false
	end
	local vaultRemote = ReplicatedStorage:FindFirstChild("SaimaiVault")
	local vaultUpdate = ReplicatedStorage:FindFirstChild("SaimaiVaultUpdate")
	local holdRemote = ReplicatedStorage:FindFirstChild("SaimaiLabelVaultHold")
	if not (vaultRemote and vaultRemote:IsA("RemoteFunction") and holdRemote) then
		AutoState.lastError = "ไม่พบ Remote SaimaiVault"
		return false, false
	end

	local vaultState = nil
	local conn
	if vaultUpdate and vaultUpdate:IsA("RemoteEvent") then
		conn = vaultUpdate.OnClientEvent:Connect(function(st)
			if type(st) == "table" then
				vaultState = st
			end
		end)
	end

	AutoState.travelInfo = "กำลังเปิดตู้เซฟ..."
	pcall(function() holdRemote:FireServer("begin", vaultEntry.name) end)
	task.wait((vaultEntry.hold or 0.3) + 0.08)
	pcall(function() holdRemote:FireServer("finish", vaultEntry.name) end)

	local waitT = os.clock()
	while not vaultState and (os.clock() - waitT) < 1.5 do
		task.wait(0.05)
	end
	if conn then
		conn:Disconnect()
	end

	local freeCap = nil
	if type(vaultState) == "table" and vaultState.cap then
		freeCap = math.max(0, (tonumber(vaultState.cap) or 0) - (tonumber(vaultState.used) or 0))
	end

	local storedAny = false
	local vaultFull = (freeCap ~= nil and freeCap <= 0)
	if not vaultFull then
		for _, id in ipairs(ORE_IDS) do
			if AutoState.vaultOres[id] then
				local cnt = AutoFarm_Count(id)
				if cnt > 0 then
					local putAmt = freeCap and math.min(cnt, freeCap) or cnt
					if putAmt > 0 then
						AutoState.travelInfo = ("กำลังเก็บ %s x%d เข้าตู้เซฟ..."):format(id, putAmt)
						local ok, res = pcall(function()
							return vaultRemote:InvokeServer("put", id, putAmt)
						end)
						if ok and type(res) == "table" then
							if type(res.state) == "table" and res.state.cap then
								vaultState = res.state
								freeCap = math.max(0, (tonumber(res.state.cap) or 0) - (tonumber(res.state.used) or 0))
							end
							if res.ok then
								storedAny = true
							elseif res.msg and tostring(res.msg):find("เต็ม") then
								vaultFull = true
								break
							end
						end
						task.wait(0.08)
					end
					if freeCap ~= nil and freeCap <= 0 then
						vaultFull = true
						break
					end
				end
			end
		end
	end

	pcall(function() vaultRemote:InvokeServer("close") end)
	LocalPlayer:SetAttribute("SaimaiVaultOpen", nil)
	local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local vg = pg and pg:FindFirstChild("SaimaiVaultGui")
	if vg and vg:IsA("ScreenGui") then
		vg.Enabled = false
	end

	if vaultFull then
		AutoState.lastError = "ตู้เซฟเต็ม! ไม่สามารถเก็บแร่เพิ่มได้"
	elseif storedAny then
		AutoState.lastError = ""
	end
	return storedAny or (not AutoFarm_HasSelectedVaultOre()), vaultFull
end

local function AutoFarm_Tick()
	if not AutoFarm_IsAlive() then
		AutoFarm_HandleDeath()
		return
	end
	if AutoFarm_CheckAndEat() then return end

	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return end

	if AutoState.phase == "IDLE" or AutoState.phase == "PREP" then
		AutoState.phase = "PREP"
		if not AutoFarm_WaitReady(15, true) then return end
		if not AutoState.enabled then return end
		RefreshAllCoords()
		AutoState.phase = AutoFarm_GetNextOreActionPhase("PREP")

	elseif AutoState.phase == "TP_TO_MINE" then
		RefreshAllCoords()
		local zone = Coords.mineZonePart
		if (zone and AutoFarm_InStoneZone(zone, hrp.Position, 0)) or (hrp.Position - Coords.minePos).Magnitude <= 12 then
			if zone and AutoFarm_InStoneZone(zone, hrp.Position, 0) then
				AutoState.zone = zone
				AutoState.phase = "FARM_ROCK"
			else
				AutoState.phase = "WAIT_ZONE"
			end
		else
			local ok, err = BypassTP(Coords.minePos, { requireEnabled = true, fastAction = true })
			if not AutoState.enabled then return end
			if ok then
				local z2 = Coords.mineZonePart or AutoFarm_FindStoneZone(2)
				RefreshAllCoords()
				z2 = Coords.mineZonePart or z2
				local hrp2 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if z2 and hrp2 and AutoFarm_InStoneZone(z2, hrp2.Position, 0) then
					AutoState.zone = z2
					AutoState.phase = "FARM_ROCK"
				else
					AutoState.phase = "WAIT_ZONE"
				end
			else
				AutoState.lastError = "กำลังวาร์ปไปเหมือง: " .. tostring(err)
				task.wait(0.25)
			end
		end

	elseif AutoState.phase == "WAIT_ZONE" then
		local zone = AutoFarm_FindStoneZone(12)
		if not AutoState.enabled then return end
		if zone then
			if AutoFarm_InStoneZone(zone, hrp.Position, 0) then
				AutoState.zone = zone
				AutoState.phase = "FARM_ROCK"
			else
				BypassTP(Coords.minePos, { requireEnabled = true, fastAction = true })
			end
		else
			AutoState.lastError = "ไม่พบ SaimaiFarmZone (Stone)"
			AutoFarm_Stop("no_zone")
		end

	elseif AutoState.phase == "FARM_ROCK" then
		local full = AutoFarm_FarmUntilFull(AutoState.zone)
		if not AutoState.enabled then return end
		if full then
			AutoState.phase = AutoFarm_GetNextOreActionPhase("AFTER_FARM")
		else
			AutoState.phase = "PREP"
		end

	elseif AutoState.phase == "TP_TO_PROCESS" then
		RefreshAllCoords()
		local standPos = getNpcStandPos(Coords.oreNpcModel, Coords.oreNpcPos)
		local dist = (hrp.Position - Coords.oreNpcPos).Magnitude
		if dist <= 8.5 then
			AutoState.phase = "PROCESS"
		else
			local ok, err = BypassTP(standPos, { requireEnabled = true, lookAt = Coords.oreNpcPos, fastAction = true })
			if not AutoState.enabled then return end
			if ok then
				RefreshAllCoords()
				local hrp2 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp2 and (hrp2.Position - Coords.oreNpcPos).Magnitude > 9.0 then
					BypassTP(getNpcStandPos(Coords.oreNpcModel, Coords.oreNpcPos), { requireEnabled = true, lookAt = Coords.oreNpcPos, fastAction = true })
				end
				local hrp3 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp3 and (hrp3.Position - Coords.oreNpcPos).Magnitude <= 10.0 then
					AutoState.phase = "PROCESS"
				else
					AutoState.lastError = "ระยะห่าง OreNPC เกิน 10 studs กำลังวาร์ปซ้ำ..."
					task.wait(0.2)
				end
			else
				AutoState.lastError = "กำลังวาร์ปไป OreNPC: " .. tostring(err)
				task.wait(0.25)
			end
		end

	elseif AutoState.phase == "PROCESS" then
		local okProc = AutoFarm_ProcessOnce()
		if not AutoState.enabled then return end
		local nextPhase = AutoFarm_GetNextOreActionPhase("AFTER_PROCESS")
		if nextPhase ~= "TP_TO_MINE" and nextPhase ~= "TP_TO_PROCESS" then
			AutoState.phase = nextPhase
		elseif AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
			AutoState.phase = "TP_TO_PROCESS"
		elseif not okProc and AutoFarm_Count("Rock") >= 3 then
			task.wait(0.2)
			AutoState.phase = "TP_TO_PROCESS"
		else
			AutoState.phase = "TP_TO_MINE"
		end

	elseif AutoState.phase == "CHECK_FULL" then
		AutoState.phase = AutoFarm_GetNextOreActionPhase("PREP")

	elseif AutoState.phase == "TP_TO_CRAFT_KEY" then
		local benchPos = AutoFarm_FindCraftBenchPos(hrp.Position)
		if (hrp.Position - benchPos).Magnitude <= 8 then
			AutoState.phase = "CRAFT_KEY"
		else
			local ok, err = BypassTP(benchPos + Vector3.new(0, 1, 0), { requireEnabled = true })
			if not AutoState.enabled then return end
			if ok then
				local hrp2 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp2 and (hrp2.Position - benchPos).Magnitude <= 10 then
					AutoState.phase = "CRAFT_KEY"
				else
					task.wait(0.2)
				end
			else
				AutoState.lastError = "กำลังวาร์ปไปโต๊ะคราฟ: " .. tostring(err)
				task.wait(0.25)
			end
		end

	elseif AutoState.phase == "CRAFT_KEY" then
		local okCraft = AutoFarm_CraftVaultKey()
		if not AutoState.enabled then return end
		if okCraft then
			if AutoFarm_HasSelectedVaultOre() then
				AutoState.phase = "TP_TO_VAULT"
			elseif AutoFarm_HasUnselectedOre() then
				AutoState.phase = "TP_TO_SELLER"
			elseif AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
				AutoState.phase = "TP_TO_PROCESS"
			else
				AutoState.phase = "TP_TO_MINE"
			end
		else
			task.wait(0.5)
			AutoState.phase = "PREP"
		end

	elseif AutoState.phase == "TP_TO_VAULT" then
		local vaultEntry = AutoFarm_FindNearestVault(hrp.Position)
		local standPos = (vaultEntry.cf * CFrame.new(0, 0, -2.5)).Position
		local localOff = vaultEntry.cf:PointToObjectSpace(hrp.Position)
		if math.abs(localOff.X) <= 5 and math.abs(localOff.Y) <= 5 and localOff.Z <= 2 and localOff.Z >= -6 then
			AutoState.phase = "STORE_VAULT"
		else
			local ok, err = BypassTP(standPos, { requireEnabled = true })
			if not AutoState.enabled then return end
			if ok then
				local hrp2 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp2 and (hrp2.Position - vaultEntry.cf.Position).Magnitude <= 8.5 then
					AutoState.phase = "STORE_VAULT"
				else
					task.wait(0.2)
				end
			else
				AutoState.lastError = "กำลังวาร์ปไปตู้เซฟ: " .. tostring(err)
				task.wait(0.25)
			end
		end

	elseif AutoState.phase == "STORE_VAULT" then
		local vaultEntry = AutoFarm_FindNearestVault(hrp.Position)
		local okStore, vaultFull = AutoFarm_StoreOresInVault(vaultEntry)
		if not AutoState.enabled then return end
		if AutoFarm_HasUnselectedOre() then
			AutoState.phase = "TP_TO_SELLER"
		elseif vaultFull and AutoFarm_IsOreFull() then
			AutoFarm_Stop("vault_full")
		elseif AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
			AutoState.phase = "TP_TO_PROCESS"
		else
			AutoState.phase = "TP_TO_MINE"
		end

	elseif AutoState.phase == "TP_TO_SELLER" then
		RefreshAllCoords()
		local standPos = getNpcStandPos(Coords.sellerModel, Coords.sellerPos)
		local dist = (hrp.Position - Coords.sellerPos).Magnitude
		if dist <= 8.5 then
			AutoState.phase = "SELL"
		else
			local ok, err = BypassTP(standPos, { requireEnabled = true, lookAt = Coords.sellerPos, fastAction = true })
			if not AutoState.enabled then return end
			if ok then
				RefreshAllCoords()
				local hrp2 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp2 and (hrp2.Position - Coords.sellerPos).Magnitude > 9.0 then
					BypassTP(getNpcStandPos(Coords.sellerModel, Coords.sellerPos), { requireEnabled = true, lookAt = Coords.sellerPos, fastAction = true })
				end
				local hrp3 = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
				if hrp3 and (hrp3.Position - Coords.sellerPos).Magnitude <= 10.0 then
					AutoState.phase = "SELL"
				else
					AutoState.lastError = "ระยะห่าง Economy เกิน 10 studs กำลังวาร์ปซ้ำ..."
					task.wait(0.2)
				end
			else
				AutoState.lastError = "กำลังวาร์ปไป Economy: " .. tostring(err)
				task.wait(0.25)
			end
		end

	elseif AutoState.phase == "SELL" then
		local sold = AutoFarm_SellOres()
		if not AutoState.enabled then return end
		if sold then
			AutoState.cycles = AutoState.cycles + 1
			if AutoState.autoVaultOre and not AutoFarm_HasVaultKey() and AutoFarm_CanCraftVaultKey() then
				AutoState.phase = "TP_TO_CRAFT_KEY"
			elseif AutoFarm_Count("Rock") >= AutoFarm_GetLimit("Rock") then
				AutoState.phase = "TP_TO_PROCESS"
			else
				AutoState.phase = "TP_TO_MINE"
			end
		else
			task.wait(0.2)
			AutoState.phase = "PREP"
		end
	end
end

-- ============================================================
-- 6B. AUTO FARM FISHING
-- ============================================================
local FISH_IDS = { "Fish", "Mackerel", "Squid", "Salmon", "Crab", "Tuna", "Shark", "Treasure" }
local FishState = {
	casting = false,
	inGame = false,
	lastCatchAt = 0,
	lastCastAt = 0,
	currentSpot = nil, -- { stand = Vector3, water = Vector3 }
	lastSpotPos = nil, -- previous trip's spot so next trip never repeats it
}

local function AutoFarm_IsFishFull()
	for _, id in ipairs(FISH_IDS) do
		if AutoFarm_Count(id) >= AutoFarm_GetLimit(id) then
			return true
		end
	end
	return false
end

local KNOWN_FISHING_SPOTS = {
	{ stand = Vector3.new(7317.1, 636.7, -133.5), water = Vector3.new(7324.1, 621.9, -133.5) },
	{ stand = Vector3.new(7259.9, 636.7, -166.5), water = Vector3.new(7266.9, 620.0, -166.5) },
	{ stand = Vector3.new(7220.9, 636.7, -98.9),  water = Vector3.new(7220.9, 622.0, -91.9) },
	{ stand = Vector3.new(7265.1, 636.7, -163.5), water = Vector3.new(7272.1, 620.0, -163.5) },
	{ stand = Vector3.new(7226.1, 636.7, -95.9),  water = Vector3.new(7226.1, 622.0, -88.9) },
	{ stand = Vector3.new(7275.5, 636.7, -157.5), water = Vector3.new(7282.5, 621.0, -157.5) },
	{ stand = Vector3.new(7236.5, 636.7, -89.9),  water = Vector3.new(7236.5, 622.0, -82.9) },
	{ stand = Vector3.new(7285.9, 636.7, -151.5), water = Vector3.new(7292.9, 621.9, -151.5) },
	{ stand = Vector3.new(7246.9, 636.7, -83.9),  water = Vector3.new(7246.9, 622.0, -76.9) },
	{ stand = Vector3.new(7296.3, 636.7, -145.5), water = Vector3.new(7296.3, 621.9, -152.5) },
}

local function pickNonRepeatingSpot(pool, excludePos)
	if #pool == 0 then return nil, nil end
	if excludePos and #pool > 1 then
		local filtered = {}
		for _, s in ipairs(pool) do
			if (s.stand - excludePos).Magnitude >= 10 then
				table.insert(filtered, s)
			end
		end
		if #filtered > 0 then
			pool = filtered
		end
	end
	local pick = pool[math.random(1, #pool)]
	return pick.stand, pick.water
end

local function findFishingSpotAndLookDir(excludePos)
	local fz = Workspace:FindFirstChild("SaimaiFishingZone")
	if not (fz and fz:IsA("BasePart")) then
		return pickNonRepeatingSpot(KNOWN_FISHING_SPOTS, excludePos)
	end
	local ch = LocalPlayer.Character
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = ch and { ch } or {}
	rp.IgnoreWater = false

	local halfX = math.max(2, fz.Size.X * 0.5 - 5)
	local halfZ = math.max(2, fz.Size.Z * 0.5 - 5)
	local step = 6
	local dockSpots = {}
	local anySpots = {}
	for dx = -halfX, halfX, step do
		for dz = -halfZ, halfZ, step do
			local worldXZ = (fz.CFrame * CFrame.new(dx, 0, dz)).Position
			-- Raycast from just above pier deck (Y=650) to avoid high roofs/awnings
			local gHit = Workspace:Raycast(Vector3.new(worldXZ.X, 650, worldXZ.Z), Vector3.new(0, -40, 0), rp)
			if gHit and gHit.Material ~= Enum.Material.Water and gHit.Normal.Y >= 0.92 then
				local standPos = Vector3.new(worldXZ.X, gHit.Position.Y + 3.0, worldXZ.Z)
				if not RPSet2Config or RPSet2Config.inFishingZone(standPos) then
					-- Ensure 2-stud body clearance around standPos (not inside boxes/posts)
					local blocked = false
					for _, off in ipairs({ Vector3.new(2, 0, 0), Vector3.new(-2, 0, 0), Vector3.new(0, 0, 2), Vector3.new(0, 0, -2) }) do
						if Workspace:Raycast(standPos, off, rp) then
							blocked = true
							break
						end
					end
					if not blocked then
						for a = 0, 7 do
							local rad = a * (math.pi * 0.25)
							local dir = Vector3.new(math.cos(rad), 0, math.sin(rad))
							-- Ensure clear line of sight toward the water (no railings/walls)
							if not Workspace:Raycast(standPos + Vector3.new(0, 1, 0), dir * 5, rp) then
								local w1 = Workspace:Raycast(standPos + dir * 7 + Vector3.new(0, 3, 0), Vector3.new(0, -34, 0), rp)
								local w2 = Workspace:Raycast(standPos + dir * 10 + Vector3.new(0, 3, 0), Vector3.new(0, -34, 0), rp)
								if w1 and w1.Material == Enum.Material.Water and w2 and w2.Material == Enum.Material.Water and (gHit.Position.Y - w1.Position.Y) <= 25 then
									local spot = { stand = standPos, water = w1.Position }
									table.insert(anySpots, spot)
									if gHit.Position.Y >= 633 then
										table.insert(dockSpots, spot)
									end
									break
								end
							end
						end
					end
				end
			end
		end
	end

	local pool = (#dockSpots > 0) and dockSpots or anySpots
	if #pool == 0 then
		return pickNonRepeatingSpot(KNOWN_FISHING_SPOTS, excludePos)
	end
	return pickNonRepeatingSpot(pool, excludePos)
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

local function findNearestVendingStandPos(curPos)
	local bestPos, bestDist, bestPP = nil, math.huge, nil
	for _, c in ipairs(Workspace:GetChildren()) do
		if c.Name == "SaimaiVendingMachine" and c:IsA("Model") then
			local ppPart = c:FindFirstChild("VendingPromptPart")
			local pp = c:FindFirstChildWhichIsA("ProximityPrompt", true)
			local pv = c:GetPivot()
			local stand = ppPart and ppPart:IsA("BasePart") and (ppPart.Position + pv.LookVector * 3) or (pv.Position + pv.LookVector * 4)
			local d = (stand - curPos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPos = stand
				bestPP = pp
			end
		end
	end
	if bestPos then return bestPos, bestDist, bestPP end
	for _, p in ipairs(KNOWN_VENDING_POS) do
		local d = (p - curPos).Magnitude
		if d < bestDist then
			bestDist = d
			bestPos = p
		end
	end
	return bestPos, bestDist, nil
end

local function closeVendingUI(VendingReq)
	if VendingReq then
		pcall(function() VendingReq:InvokeServer("close") end)
	end
	local vGui = LocalPlayer.PlayerGui:FindFirstChild("SaimaiVendingGui")
	if vGui then pcall(function() vGui.Enabled = false end) end
	LocalPlayer:SetAttribute("SaimaiVendingOpen", nil)
	local blur = game:GetService("Lighting"):FindFirstChild("SaimaiVendingBlur")
	if blur then pcall(function() blur:Destroy() end) end
end

local function openNearestVending(VendingReq, bypassOpts, minCost)
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return false, "no_char" end

	local vendPos, vendDist, vendPP = findNearestVendingStandPos(hrp.Position)
	if not vendPos then return false, "no_vending_machine" end

	if vendDist > 9 then
		local okTP, errTP = BypassTP(vendPos, bypassOpts or {})
		if not okTP then return false, tostring(errTP) end
	end

	local exactPos, exactDist, exactPP = vendPos, vendDist, vendPP
	local waitStream = os.clock() + 2.5
	while os.clock() < waitStream do
		hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			exactPos, exactDist, exactPP = findNearestVendingStandPos(hrp.Position)
			if exactPP then break end
		end
		task.wait(0.15)
	end
	if exactPos and exactDist > 6.5 then
		local okTP2, errTP2 = BypassTP(exactPos, bypassOpts or {})
		if not okTP2 then return false, tostring(errTP2) end
		hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			_, _, exactPP = findNearestVendingStandPos(hrp.Position)
		end
	end
	vendPP = exactPP or vendPP

	if vendPP and type(fireproximityprompt) == "function" then
		pcall(function() vendPP.RequiresLineOfSight = false end)
		for _ = 1, 3 do
			if LocalPlayer:GetAttribute("SaimaiVendingOpen") == true then break end
			pcall(fireproximityprompt, vendPP)
			task.wait(0.35)
		end
	end

	local cash = AutoFarm_GetCash()
	local bank = 0
	local receipt = false
	local okSt, vSt = pcall(function() return VendingReq:InvokeServer("state") end)
	if okSt and type(vSt) == "table" then
		if type(vSt.cash) == "number" then cash = vSt.cash end
		if type(vSt.bank) == "number" then bank = vSt.bank end
		if type(vSt.receipt) == "string" then receipt = vSt.receipt end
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

local function AutoFarm_EnsureFishGear()
	if not RPSet2Request then return false, "no_rpset2" end

	local bagRod = AutoFarm_Count("RodLv1") >= 1
	local bagBait = AutoFarm_Count("Balt")
	if bagRod and bagBait > 0 then
		return true
	end

	local ok, st = pcall(function() return RPSet2Request:InvokeServer("fishState") end)
	if not (ok and type(st) == "table" and st.ok ~= false and st.level ~= nil) then
		-- If fishState was rate-limited, don't falsely assume gear is missing
		if bagRod and bagBait > 0 then return true end
		task.wait(0.4)
		return false, "fishState_busy"
	end
	local hasRod = bagRod or (((st.rods or {})[1] or {}).owned == true) or (tonumber(st.rodLevel) or 0) >= 1
	local baitCount = math.max(bagBait, tonumber(((st.baits or {})[1] or {}).count) or tonumber(st.bait) or 0)
	if hasRod and baitCount > 0 then
		return true
	end

	local VendingFolder = ReplicatedStorage:FindFirstChild("SaimaiVending")
	local VendingReq = VendingFolder and VendingFolder:FindFirstChild("Request")
	if not VendingReq then return false, "no_vending_remote" end

	AutoState.phase = "BUY_FISH_GEAR"
	local minCost = (not hasRod and 500 or 0) + (baitCount <= 0 and 20 or 0)
	local okOpen, accountOrErr, balance, receipt = openNearestVending(VendingReq, { requireEnabled = true }, math.max(20, minCost))
	if not okOpen then
		closeVendingUI(VendingReq)
		return false, tostring(accountOrErr)
	end
	local account = accountOrErr
	local money = tonumber(balance) or 0

	local maxBait = AutoFarm_GetLimit("Balt")
	if RPItems and type(RPItems.getCarryLimit) == "function" then
		local okLim, lim = pcall(RPItems.getCarryLimit, LocalPlayer, "Balt")
		if okLim and type(lim) == "number" and lim > 0 then
			maxBait = lim
		end
	end

	local needBait = math.max(0, maxBait - baitCount)
	if not hasRod and money < 500 then
		closeVendingUI(VendingReq)
		return false, "no_cash_for_rod"
	end
	if needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
		closeVendingUI(VendingReq)
		return false, "no_cash_for_bait"
	end

	-- Buy Rod + max affordable Balt up to bag carry limit (chunked by VendingConfig.MaxQuantity = 99)
	local vc = safeRequire(Shared and Shared:FindFirstChild("VendingConfig"))
	local maxPerTx = (vc and tonumber(vc.MaxQuantity)) or 99
	local firstRound = true
	while (not hasRod) or (needBait > 0 and money >= 20) do
		local cart = {}
		if not hasRod then
			table.insert(cart, { id = "RodLv1", qty = 1 })
			money = money - 500
			hasRod = true
		end
		if needBait > 0 and money >= 20 then
			local afford = math.floor(money / 20)
			local buyQty = math.min(needBait, afford, maxPerTx)
			if buyQty > 0 then
				table.insert(cart, { id = "Balt", qty = buyQty })
				money = money - (buyQty * 20)
				needBait = needBait - buyQty
			end
		end
		if #cart == 0 then break end
		local okBuy, resBuy = pcall(function()
			return VendingReq:InvokeServer("buy", cart, account, receipt)
		end)
		if type(resBuy) == "table" and type(resBuy.receipt) == "string" then
			receipt = resBuy.receipt
		end
		if not (okBuy and type(resBuy) == "table" and resBuy.ok) then
			if firstRound then
				closeVendingUI(VendingReq)
				return false, tostring(type(resBuy) == "table" and resBuy.msg or "vending_buy_failed")
			end
			break
		end
		firstRound = false
		task.wait(0.08)
	end

	closeVendingUI(VendingReq)
	task.wait(0.05)
	return true
end

local function AutoFarm_SellFish()
	if not AutoFarm_WaitReady(10) then return false end
	local standPos = getNpcStandPos(Coords.sellerModel, Coords.sellerPos)
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hrp and (hrp.Position - Coords.sellerPos).Magnitude > 8.5 then
		local okTP = BypassTP(standPos, { requireEnabled = true, lookAt = Coords.sellerPos, fastAction = true })
		if not okTP or not AutoState.enabled then return false end
	end
	local cashBefore = AutoFarm_GetCash()
	local openOk = false
	for _ = 1, 3 do
		local ok, res = pcall(function() return FarmSellRemote:InvokeServer("open") end)
		if ok and type(res) == "table" and res.ok then openOk = true; break end
		task.wait(0.25)
	end
	if not openOk then return false end
	FarmSell_InvokeWithConfirm("sellAll", "fish")
	for _, id in ipairs(FISH_IDS) do
		if AutoFarm_Count(id) > 0 then
			FarmSell_InvokeWithConfirm("sell", id, "all")
			task.wait(0.05)
		end
	end
	task.wait(0.08)
	AutoState.lastCashGain = math.max(0, AutoFarm_GetCash() - cashBefore)
	AutoState.cycles = AutoState.cycles + 1
	if AutoState.autoWebhook then
		task.spawn(AutoFarm_SendWebhook, false, "Fishing", AutoState.lastCashGain)
	end
	return true
end

local COKE_PRICE = 100
local COKE_HUNGER_GAIN = 15

local function AutoFarm_GetHunger()
	return tonumber(LocalPlayer:GetAttribute("SaimaiHunger")) or 100
end

local function AutoFarm_BuyCokeFromVending()
	local VendingFolder = ReplicatedStorage:FindFirstChild("SaimaiVending")
	local VendingReq = VendingFolder and VendingFolder:FindFirstChild("Request")
	if not VendingReq then return false, "no_vending_remote" end

	local okOpen, accountOrErr, balance, receipt = openNearestVending(VendingReq, { requireEnabled = true }, COKE_PRICE)
	if not okOpen then
		closeVendingUI(VendingReq)
		return false, tostring(accountOrErr)
	end
	local account = accountOrErr
	local money = tonumber(balance) or 0
	if money < COKE_PRICE then
		closeVendingUI(VendingReq)
		return false, "no_cash_for_coke"
	end

	local maxCoke = AutoFarm_GetLimit("Coke")
	local curCoke = AutoFarm_Count("Coke")
	local space = math.max(0, maxCoke - curCoke)
	local needFor90 = math.max(1, math.ceil((92 - AutoFarm_GetHunger()) / COKE_HUNGER_GAIN))
	local afford = math.floor(money / COKE_PRICE)
	local qty = math.min(needFor90, space, afford)
	if qty < 1 then
		closeVendingUI(VendingReq)
		return false, "bag_full_or_no_cash"
	end

	local okBuy, resBuy = pcall(function()
		return VendingReq:InvokeServer("buy", { { id = "Coke", qty = qty } }, account, receipt)
	end)
	closeVendingUI(VendingReq)
	task.wait(0.05)
	return okBuy and type(resBuy) == "table" and resBuy.ok == true
end

AutoFarm_CheckAndEat = function()
	if not (AutoState.enabled and running and AutoFarm_IsAlive()) then
		return false
	end
	if AutoFarm_GetHunger() >= 30 then
		return false
	end
	if AutoFarm_Count("Coke") <= 0 and (os.clock() - (AutoState.lastNoCashEatAt or 0)) < 15 and AutoFarm_GetCash() < COKE_PRICE then
		return false
	end

	local RainbowRemotes = ReplicatedStorage:FindFirstChild("RainbowRemotes")
	local UseSkinItem = RainbowRemotes and RainbowRemotes:FindFirstChild("UseSkinItem")
	if not UseSkinItem then return false end

	AutoState.isEating = true
	local prevPhase = AutoState.phase
	AutoState.phase = "AUTO_EAT"
	if prevPhase == "FARM_ROCK" and FarmRemote then
		pcall(function() FarmRemote:InvokeServer("stop") end)
	end

	while AutoState.enabled and running and AutoFarm_IsAlive() and AutoFarm_GetHunger() <= 90 do
		if AutoFarm_Count("Coke") <= 0 then
			AutoState.travelInfo = "โค้กหมด กำลังไปซื้อที่ตู้..."
			local bought = AutoFarm_BuyCokeFromVending()
			if not bought or AutoFarm_Count("Coke") <= 0 then
				AutoState.lastNoCashEatAt = os.clock()
				break
			end
		end

		AutoState.travelInfo = string.format("กำลังกิน Coke (หิว %.0f%%)", AutoFarm_GetHunger())
		local hBefore = AutoFarm_GetHunger()
		pcall(function() UseSkinItem:InvokeServer("Coke") end)
		local waitEnd = os.clock() + 1.8
		while AutoState.enabled and running and os.clock() < waitEnd do
			if AutoFarm_GetHunger() > hBefore + 1 then
				break
			end
			task.wait(0.08)
		end
	end

	AutoState.isEating = false
	AutoState.travelInfo = ""
	if AutoState.enabled and prevPhase ~= "AUTO_EAT" then
		AutoState.phase = (AutoState.farmMode == "Ore") and "PREP" or "TP_TO_FISH"
	elseif not AutoState.enabled then
		AutoState.phase = "IDLE"
	end
	return true
end

local function AutoFarm_FishingTick()
	if not AutoFarm_IsAlive() then
		AutoFarm_HandleDeath()
		return
	end
	if AutoFarm_CheckAndEat() then return end
	if not AutoFarm_WaitReady(15, false) or not AutoState.enabled then return end
	RefreshAllCoords()

	if AutoFarm_IsFishFull() then
		AutoState.phase = "FISH_SELL"
		if FishState.currentSpot then
			FishState.lastSpotPos = FishState.currentSpot.stand
			FishState.currentSpot = nil
		end
		AutoFarm_SellFish()
		return
	end

	if FishState.casting or FishState.inGame then
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hrp and hum then
			hum:Move(Vector3.zero)
			hrp.AssemblyLinearVelocity = Vector3.new(0, hrp.AssemblyLinearVelocity.Y, 0)
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
		-- Continuously verify fishing conditions; break immediately if player left zone, entered water, drifted, or ran out of bait/rod
		local fz = Workspace:FindFirstChild("SaimaiFishingZone")
		local inWater = (not hum) or (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true) or (hrp and hrp.Position.Y < 632)
		local outOfZone = (not hrp) or (not (fz and fz:IsA("BasePart"))) or (not (RPSet2Config and RPSet2Config.inFishingZone(hrp.Position))) or inWater
		local drifted = hrp and FishState.currentSpot and FishState.currentSpot.stand and ((hrp.Position - FishState.currentSpot.stand).Magnitude > 3.8)
		local missingGear = (AutoFarm_Count("RodLv1") < 1) or (AutoFarm_Count("Balt") <= 0)
		if outOfZone or drifted or missingGear then
			FishState.casting = false
			FishState.inGame = false
			FishState.activeToken = nil
			return
		end
		if FishState.casting and (os.clock() - FishState.lastCastAt) > 15 then
			FishState.casting = false
			return
		elseif FishState.inGame and (os.clock() - FishState.lastCastAt) > 18 then
			FishState.inGame = false
			FishState.activeToken = nil
			return
		end
		task.wait(0.1)
		return
	end

	local okGear, gearErr = AutoFarm_EnsureFishGear()
	if not okGear then
		AutoState.lastError = tostring(gearErr)
		task.wait(0.45)
		return
	end

	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum) then return end

	local fz = Workspace:FindFirstChild("SaimaiFishingZone")
	local inWater = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true) or (hrp.Position.Y < 632)
	local insideZone = (fz and fz:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp.Position)) and (not inWater)

	if not insideZone then
		AutoState.phase = "TP_TO_FISH"
		if FishState.currentSpot then
			FishState.lastSpotPos = FishState.currentSpot.stand
			FishState.currentSpot = nil
		end
		local sPos, wPos = findFishingSpotAndLookDir(FishState.lastSpotPos)
		if sPos and wPos then
			FishState.currentSpot = { stand = sPos, water = wPos }
			FishState.lastSpotPos = sPos
		end
		local targetStand = sPos or KNOWN_FISHING_SPOTS[1].stand
		local okTP = BypassTP(targetStand, { requireEnabled = true, lookAt = wPos or KNOWN_FISHING_SPOTS[1].water, fastAction = true })
		if not okTP or not AutoState.enabled then return end

		-- Wait briefly for SaimaiFishingZone to stream in at destination; do NOT re-roll and re-TP
		local streamEnd = os.clock() + 0.8
		while os.clock() < streamEnd do
			fz = Workspace:FindFirstChild("SaimaiFishingZone")
			if fz and fz:IsA("BasePart") then break end
			task.wait(0.05)
		end
		ch = LocalPlayer.Character
		hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (hrp and hum) then return end
	end

	-- If already inside SaimaiFishingZone with no water target yet, find nearest water from current position without re-TPing
	if not FishState.currentSpot or not FishState.currentSpot.water then
		local bestWater = nil
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { ch }
		rp.IgnoreWater = false
		for a = 0, 7 do
			local rad = a * (math.pi * 0.25)
			local dir = Vector3.new(math.cos(rad), 0, math.sin(rad))
			local w1 = Workspace:Raycast(hrp.Position + dir * 8 + Vector3.new(0, 3, 0), Vector3.new(0, -34, 0), rp)
			if w1 and w1.Material == Enum.Material.Water then
				bestWater = w1.Position
				break
			end
		end
		FishState.currentSpot = { stand = hrp.Position, water = bestWater or KNOWN_FISHING_SPOTS[1].water }
		FishState.lastSpotPos = hrp.Position
	end

	local standPos = FishState.currentSpot and FishState.currentSpot.stand
	local waterPos = FishState.currentSpot and FishState.currentSpot.water
	if standPos and waterPos then
		local flatStand = Vector3.new(standPos.X, hrp.Position.Y, standPos.Z)
		local lookTarget = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
		local dir = lookTarget - flatStand
		local horizDrift = (Vector2.new(hrp.Position.X - standPos.X, hrp.Position.Z - standPos.Z)).Magnitude
		local needRotate = dir.Magnitude > 0.1 and hrp.CFrame.LookVector:Dot(dir.Unit) < 0.98
		if horizDrift > 0.8 or needRotate then
			local targetPos = (horizDrift > 0.8 and horizDrift <= 6.5) and flatStand or hrp.Position
			if dir.Magnitude > 0.1 then
				local u = dir.Unit
				hrp.CFrame = CFrame.lookAt(targetPos, targetPos + u)
				local cam = Workspace.CurrentCamera
				if cam then
					cam.CFrame = CFrame.lookAt(targetPos - u * 10 + Vector3.new(0, 5, 0), targetPos + u * 8)
				end
			else
				hrp.CFrame = CFrame.new(targetPos) * (hrp.CFrame - hrp.CFrame.Position)
			end
			hum:Move(Vector3.zero)
			zeroVelocity(ch, hrp)
		end
	end

	if (os.clock() - FishState.lastCastAt) > 0.15 and (os.clock() - FishState.lastCatchAt) > 0.08 then
		AutoState.phase = "FISHING"
		FishState.lastCastAt = os.clock()
		local okCast, res = pcall(function() return RPSet2Request:InvokeServer("fishCast") end)
		if okCast and type(res) == "table" and res.ok then
			FishState.casting = true
			AutoState.lastError = ""
		elseif type(res) == "table" and res.msg then
			AutoState.lastError = tostring(res.msg)
			local m = tostring(res.msg)
			if m:find("ริมน้ำ", 1, true) or m:find("ศาลาริมน้ำ", 1, true) then
				FishState.currentSpot = nil
				local sPos, wPos = findFishingSpotAndLookDir(hrp.Position)
				if sPos then
					FishState.currentSpot = { stand = sPos, water = wPos }
					FishState.lastSpotPos = sPos
					BypassTP(sPos, { requireEnabled = true, lookAt = wPos, fastAction = true })
				end
			end
		end
	end
	task.wait(0.05)
end

-- ============================================================
-- 7. REMOTE EVENT LISTENERS
-- ============================================================
if FarmEvent then
	table.insert(connections, FarmEvent.OnClientEvent:Connect(function(ev, data)
		if ev == "full" then
			AutoState.farmEventState = "full"
		elseif ev == "stopped" then
			AutoState.farmEventState = "stopped"
			AutoState.farmEventReason = type(data) == "table" and data.reason or nil
		end
	end))
end

if OreProcessEvent then
	table.insert(connections, OreProcessEvent.OnClientEvent:Connect(function(ev, data)
		if ev == "finished" then
			AutoState.processDone = true
			if type(data) == "table" then
				AutoState.processGot = data.got
				AutoState.processReason = data.reason
			end
		end
	end))
end

local function submitFishGameResult(token, payload)
	local okRes, res = pcall(function()
		return RPSet2Request:InvokeServer("fishGameResult", token, payload)
	end)
	if (not okRes or (type(res) == "table" and res.ok == false)) and AutoState.enabled and FishState.inGame and FishState.activeToken == token then
		task.wait(0.08)
		okRes, res = pcall(function()
			return RPSet2Request:InvokeServer("fishGameResult", token, payload)
		end)
	end
	if okRes and type(res) == "table" and res.ok == false then
		if res.msg then AutoState.lastError = tostring(res.msg) end
		FishState.inGame = false
		FishState.casting = false
		FishState.activeToken = nil
	end
end

if RPSet2Push then
	local RunService = game:GetService("RunService")
	table.insert(connections, RPSet2Push.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then return end
		local kind = payload.kind
		if kind == "fishCast" then
			FishState.casting = true
			FishState.inGame = false
		elseif kind == "fishGame" and type(payload.spec) == "table" then
			local spec = payload.spec
			local token = spec.token
			FishState.inGame = true
			FishState.casting = false
			FishState.activeToken = token
			if AutoState.enabled and AutoState.farmMode == "Fishing" and RPSet2Request then
				task.spawn(function()
					local okSolve, errSolve = pcall(function()
						local mgStart = os.clock()
						local mgId = tostring(spec.id or "timing")
						local function stillActive()
							return AutoState.enabled and FishState.inGame and FishState.activeToken == token
						end
						if mgId == "timing" then
							local centers = spec.centers or { 0.5 }
							local periods = spec.periods or { 2.2 }
							local segs = tonumber(spec.segments) or #centers
							local minGap = math.max(tonumber(spec.minGap) or 0.16, 0.16)
							local presses = {}
							local tAcc = 0
							for i = 1, segs do
								local c = tonumber(centers[i]) or 0.5
								local p = tonumber(periods[i]) or 2.2
								-- Exact mathematical center where fishNeedle(dt, p) == c (clamped >= minGap)
								local dt = math.max(minGap, c * p * 0.5)
								tAcc = tAcc + dt
								local targetClock = mgStart + tAcc + 0.015
								local rem = targetClock - os.clock()
								if rem > 0.04 then
									task.wait(rem - 0.03)
								end
								while os.clock() < targetClock do
									if not stillActive() then return end
									RunService.Heartbeat:Wait()
								end
								if not stillActive() then return end
								table.insert(presses, tAcc)
								pcall(function()
									local vim = game:GetService("VirtualInputManager")
									vim:SendKeyEvent(true, Enum.KeyCode.E, false, game)
									vim:SendKeyEvent(false, Enum.KeyCode.E, false, game)
								end)
							end
							submitFishGameResult(token, { presses = presses })
						elseif mgId == "keys" then
							local seq = spec.seq or {}
							local waitEnd = os.clock() + math.max(0.18, #seq * 0.06)
							while os.clock() < waitEnd do
								if not stillActive() then return end
								task.wait(0.03)
							end
							if not stillActive() then return end
							submitFishGameResult(token, { keys = seq, time = os.clock() - mgStart })
						else
							local sample = tonumber(spec.sample) or 0.05
							local need = tonumber(spec.need) or 2.0
							local a = tonumber(spec.a) or 0
							local b = tonumber(spec.b) or 0
							local zone = tonumber(spec.zone) or 0.3
							local xs = {}
							local t = 0
							while t <= need + sample * 2 do
								local x = (RPSet2Config and RPSet2Config.fishTrackZone) and RPSet2Config.fishTrackZone(t, a, b, zone) or 0.5
								table.insert(xs, x)
								t = t + sample
							end
							local waitEnd = mgStart + math.max(0.30, need + 0.03)
							while os.clock() < waitEnd do
								if not stillActive() then return end
								task.wait(0.03)
							end
							if not stillActive() then return end
							submitFishGameResult(token, { xs = xs })
						end
					end)
					if not okSolve and errSolve then
						AutoState.lastError = tostring(errSolve)
						FishState.inGame = false
						FishState.casting = false
						FishState.activeToken = nil
					end
				end)
			end
		elseif kind == "fishGameEnd" or kind == "fishCatch" then
			FishState.inGame = false
			FishState.casting = false
			FishState.activeToken = nil
			FishState.lastCatchAt = os.clock()
			if (kind == "fishCatch" and payload.missed == true) or (kind == "fishGameEnd" and payload.success == false) then
				FishState.consecutiveMisses = (FishState.consecutiveMisses or 0) + 1
				if FishState.consecutiveMisses >= 2 then
					FishState.consecutiveMisses = 0
					FishState.currentSpot = nil
				end
			elseif kind == "fishCatch" and not payload.missed then
				FishState.consecutiveMisses = 0
			end
		end
	end))
end

InitCoordListeners()

-- ============================================================
-- 7B. AUTO TRANSFER (CONFIG-DRIVEN, EXACT USERNAME + KEEP >= 10,000)
-- ============================================================
local TRANSFER_MIN_KEEP = 10000
local transferLiveByName = {}
local transferBusy = false

local function AutoTransfer_RebuildLivePlayers()
	local map = {}
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= LocalPlayer and type(pl.Name) == "string" then
			map[pl.Name] = pl
		end
	end
	transferLiveByName = map
end

local function AutoTransfer_FindExactTarget(targetName)
	if type(targetName) ~= "string" or targetName == "" then
		return nil
	end
	if targetName == LocalPlayer.Name then
		return nil
	end
	local pl = transferLiveByName[targetName]
	if pl and pl.Parent == Players and pl.Name == targetName then
		return pl
	end
	for _, candidate in ipairs(Players:GetPlayers()) do
		if candidate ~= LocalPlayer and candidate.Name == targetName then
			transferLiveByName[candidate.Name] = candidate
			return candidate
		end
	end
	return nil
end

local function AutoTransfer_GetExactBank()
	local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
	local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
	if not (bankReq and bankReq:IsA("RemoteFunction")) then
		return nil, "no_bank_remote"
	end
	local ok, res = pcall(function()
		return bankReq:InvokeServer("init")
	end)
	if ok and type(res) == "table" and res.ready == true and type(res.bank) == "number" then
		return math.floor(res.bank), nil
	end
	return nil, "bank_not_ready"
end

local function AutoTransfer_StartHopToTraining(nextPhase, targetName, cooldownSec)
	local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
	local returnRoom = (type(cfg) == "table" and tonumber(cfg.Room_Number or cfg.room_number)) or 150
	DuckX_WriteHopState({
		phase = nextPhase,
		target = targetName,
		returnRoom = math.floor(returnRoom),
		startedAt = os.time(),
		cooldownUntil = os.time() + (tonumber(cooldownSec) or 45),
	})
	DuckX_QueueReexec()
	pcall(function()
		game:GetService("TeleportService"):Teleport(DUCKX_TRAINING_PLACE_ID, LocalPlayer)
	end)
end

local function AutoTransfer_TryOnce()
	local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
	if not (running and type(cfg) == "table" and cfg.Auto_Transfer == true) then
		return false, "disabled"
	end
	if transferBusy then
		return false, "busy"
	end
	transferBusy = true
	local okRun, resOk, resErr = pcall(function()
		local targetName = cfg.Transfer_Target
		if type(targetName) ~= "string" or targetName == "" or targetName == LocalPlayer.Name then
			return false, "invalid_target"
		end

		local threshold = math.floor(tonumber(cfg.Transfer_At) or 50000)
		local minKeep = math.max(TRANSFER_MIN_KEEP, math.floor(tonumber(cfg.Transfer_Keep) or TRANSFER_MIN_KEEP))
		if threshold < minKeep then
			threshold = minKeep
		end

		local phoneCfg = safeRequire(Shared and Shared:FindFirstChild("Phone") and Shared.Phone:FindFirstChild("PhoneConfig"))
		local bankCfg = phoneCfg and phoneCfg.Bank
		local cooldown = (bankCfg and tonumber(bankCfg.TransferCooldown)) or 3
		local maxPerTx = (bankCfg and tonumber(bankCfg.MaxPerTransaction)) or 1000000
		if (os.clock() - (AutoState.lastTransferAt or 0)) < (cooldown + 0.35) then
			return false, "cooldown"
		end

		local bank, bankErr = AutoTransfer_GetExactBank()
		if not bank then
			return false, bankErr
		end

		-- Trigger when bank >= threshold (e.g. 50,000), keeping at least 10,000 in bank
		if bank < threshold or bank <= minKeep then
			return false, "below_threshold_or_10k"
		end

		local targetPlayer = AutoTransfer_FindExactTarget(targetName)
		if not targetPlayer then
			local hop = DuckX_ReadHopState()
			local hopAllowed = (cfg.Auto_Transfer_Hop ~= false)
				and (ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay")
				and (not hop or (tonumber(hop.cooldownUntil) or 0) <= os.time())
			if hopAllowed then
				AutoTransfer_StartHopToTraining("search", targetName, 45)
				return false, "hopping_to_find_target"
			end
			return false, "target_not_in_server"
		end

		local feePct = (bankCfg and tonumber(bankCfg.TransferFeePercent)) or 0
		local rawExcess = bank - minKeep
		local amount = (feePct <= 0) and rawExcess or math.floor(rawExcess / (1 + feePct / 100))
		amount = math.min(amount, maxPerTx)
		local fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
		while amount > 0 and (bank - amount - fee) < minKeep do
			amount = amount - 1
			fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
		end
		if amount < 1 or (bank - amount - fee) < TRANSFER_MIN_KEEP then
			return false, "insufficient_keep_10k"
		end

		local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
		local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
		if not (bankReq and bankReq:IsA("RemoteFunction")) then
			return false, "no_bank_remote"
		end

		-- Respect PhoneConfig.RemoteCallMinInterval (0.25s) between BankRequest calls
		task.wait(0.32)
		if not (running and type(_duckEnv.DuckX_CONFIG) == "table" and _duckEnv.DuckX_CONFIG.Auto_Transfer == true) then
			return false, "disabled"
		end
		targetPlayer = AutoTransfer_FindExactTarget(targetName)
		if not targetPlayer then
			return false, "target_left"
		end

		local targetUid = targetPlayer.UserId
		local okLk, lk = pcall(function()
			return bankReq:InvokeServer("lookup", "user", tostring(targetUid))
		end)
		if not (okLk and type(lk) == "table" and lk.found == true and lk.token and tonumber(lk.userId) == targetUid) then
			return false, "lookup_failed"
		end

		task.wait(0.32)
		if not (running and type(_duckEnv.DuckX_CONFIG) == "table" and _duckEnv.DuckX_CONFIG.Auto_Transfer == true) then
			return false, "disabled"
		end
		if not AutoTransfer_FindExactTarget(targetName) then
			return false, "target_left"
		end

		AutoState.lastTransferAt = os.clock()
		local okTx, tx = pcall(function()
			return bankReq:InvokeServer("transfer", lk.token, lk.userId, amount, "")
		end)
		if okTx and type(tx) == "table" and tx.ok == true then
			if Window and Window.Toast then
				Window:Toast(("โอน $%s ให้ @%s สำเร็จ (เหลือ $%s)"):format(AutoFarm_FormatNumber(amount), targetName, AutoFarm_FormatNumber(bank - amount - fee)))
			elseif DuckXUI and DuckXUI.Toast then
				DuckXUI:Toast(("โอน $%s ให้ @%s สำเร็จ (เหลือ $%s)"):format(AutoFarm_FormatNumber(amount), targetName, AutoFarm_FormatNumber(bank - amount - fee)))
			end
			return true, nil
		end
		local msg = type(tx) == "table" and tx.msg and tostring(tx.msg) or "transfer_failed"
		return false, msg
	end)
	transferBusy = false
	if not okRun then
		return false, tostring(resOk)
	end
	return resOk, resErr
end

AutoTransfer_RebuildLivePlayers()
table.insert(connections, Players.PlayerAdded:Connect(function(pl)
	if pl ~= LocalPlayer and type(pl.Name) == "string" then
		transferLiveByName[pl.Name] = pl
		local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
		if running and type(cfg) == "table" and cfg.Auto_Transfer == true and pl.Name == cfg.Transfer_Target then
			task.spawn(AutoTransfer_TryOnce)
		end
	end
end))
table.insert(connections, Players.PlayerRemoving:Connect(function(pl)
	if type(pl.Name) == "string" and transferLiveByName[pl.Name] == pl then
		transferLiveByName[pl.Name] = nil
	end
end))

-- ============================================================
-- 7C. AUTO CLAIM REWARDS (DAILY LOGIN + ONLINE REWARDS)
-- ============================================================
local rewardClaimBusy = false
local DEFAULT_ONLINE_TIERS = { { min = 30 }, { min = 60 }, { min = 120 }, { min = 240 } }

local function AutoRewards_GetConfigTiers()
	local ecoCfg = safeRequire(Shared and Shared:FindFirstChild("RPEconomyConfig"))
	if ecoCfg and type(ecoCfg.OnlineRewards) == "table" and #ecoCfg.OnlineRewards > 0 then
		return ecoCfg.OnlineRewards
	end
	return DEFAULT_ONLINE_TIERS
end

local function AutoRewards_Notify(msg)
	if Window and Window.Toast then
		Window:Toast(msg)
	elseif DuckXUI and DuckXUI.Toast then
		DuckXUI:Toast(msg)
	end
end

local function AutoRewards_IsEnabled()
	local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
	if type(cfg) == "table" then
		if cfg.Auto_Reward ~= nil then
			return cfg.Auto_Reward ~= false
		end
		if cfg.Auto_Claim_Rewards ~= nil then
			return cfg.Auto_Claim_Rewards ~= false
		end
	end
	return true
end

local function AutoRewards_TryOnce()
	if not running then return false, "stopped" end
	if not AutoRewards_IsEnabled() then
		return false, "disabled"
	end
	if rewardClaimBusy then
		return false, "busy"
	end
	rewardClaimBusy = true
	local okRun, didClaim = pcall(function()
		local rpEco = ReplicatedStorage:FindFirstChild("RPEconomy")
		local ecoReq = rpEco and rpEco:FindFirstChild("Request")
		if not (ecoReq and ecoReq:IsA("RemoteFunction")) then
			return false
		end

		local okSt, st = pcall(function()
			return ecoReq:InvokeServer("rewards")
		end)
		if not (okSt and type(st) == "table" and st.ok ~= false and st.loaded ~= false) then
			return false
		end

		local claimedAny = false

		-- 1) Claim Daily Login if not claimed today
		if st.dailyClaimedToday == false then
			task.wait(0.25)
			local okD, resD = pcall(function()
				return ecoReq:InvokeServer("claimDaily")
			end)
			if okD and type(resD) == "table" and resD.ok == true then
				claimedAny = true
				AutoRewards_Notify(tostring(resD.msg or "รับรางวัล Daily Login สำเร็จ!"))
			end
		end

		-- 2) Claim all unlocked & unclaimed Online Reward tiers
		local pd = LocalPlayer:FindFirstChild("PlayerData")
		local secVal = pd and pd:FindFirstChild("OnlineSec")
		local maskVal = pd and pd:FindFirstChild("OnlineMask")
		local onlineSec = tonumber(st.onlineSec) or (secVal and tonumber(secVal.Value)) or 0
		local onlineMask = tonumber(st.onlineMask) or (maskVal and tonumber(maskVal.Value)) or 0

		local tiers = AutoRewards_GetConfigTiers()
		for i, tier in ipairs(tiers) do
			if not running then break end
			local bit = bit32.lshift(1, i - 1)
			local reqSec = (tonumber(tier.min) or 0) * 60
			if bit32.band(onlineMask, bit) == 0 and reqSec > 0 and onlineSec >= reqSec then
				task.wait(0.32)
				local okO, resO = pcall(function()
					return ecoReq:InvokeServer("claimOnline", i)
				end)
				if okO and type(resO) == "table" and resO.ok == true then
					onlineMask = bit32.bor(onlineMask, bit)
					claimedAny = true
					AutoRewards_Notify(tostring(resO.msg or ("รับรางวัลออนไลน์ขั้นที่ " .. tostring(i) .. " สำเร็จ!")))
				end
			end
		end

		return claimedAny
	end)
	rewardClaimBusy = false
	return okRun and didClaim == true
end

local function AutoRewards_HookPlayerData()
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	if not pd then return end
	local secVal = pd:FindFirstChild("OnlineSec")
	local maskVal = pd:FindFirstChild("OnlineMask")
	local function checkOnlineNow()
		if not running or rewardClaimBusy then return end
		if not AutoRewards_IsEnabled() then return end
		local sec = secVal and tonumber(secVal.Value) or 0
		local mask = maskVal and tonumber(maskVal.Value) or 0
		for i, tier in ipairs(AutoRewards_GetConfigTiers()) do
			local bit = bit32.lshift(1, i - 1)
			if bit32.band(mask, bit) == 0 and sec >= (tonumber(tier.min) or 0) * 60 then
				task.spawn(AutoRewards_TryOnce)
				break
			end
		end
	end
	if secVal and secVal:IsA("ValueBase") then
		table.insert(connections, secVal.Changed:Connect(checkOnlineNow))
	end
	if maskVal and maskVal:IsA("ValueBase") then
		table.insert(connections, maskVal.Changed:Connect(checkOnlineNow))
	end
end

AutoRewards_HookPlayerData()

-- ============================================================
-- 8. DUCK X UI INTEGRATION
-- ============================================================
local Window = Window or (getgenv and getgenv().__DuckXUI_ActiveWindow)

if Window and Window.TabSection and Window.Tab then
	local MainGroup = Window:TabSection({ Title = "Main", Icon = "home" })
	local GeneralTab = Window:Tab({
		Title = "General",
		PageTitle = "General",
		Subtitle = "Auto Farm",
		Icon = "zap",
		Columns = 1,
		Section = MainGroup,
	})

	local MainSec = GeneralTab:Section({ Title = "Auto Farm", Column = 1 })

	MainSec:Dropdown({
		Title = "Select Farm",
		Values = { "Fishing", "Ore" },
		Value = "Ore",
		Clearable = false,
		SearchBar = false,
		Flag = "SelectFarmMode",
		Callback = function(val)
			if type(val) == "string" and (val == "Fishing" or val == "Ore") then
				AutoState.farmMode = val
				if AutoState.enabled then
					AutoFarm_Stop("mode_switch")
					AutoFarm_Start()
				end
			end
		end,
	})

	MainSec:Dropdown({
		Title = "Select Vault Ores",
		Values = { "Iron", "Gold", "Ruby", "Diamond" },
		Value = {},
		Multi = true,
		AllowNone = true,
		SearchBar = false,
		Flag = "VaultSelectOres",
		Callback = function(val)
			local map = {}
			if type(val) == "table" then
				for k, v in pairs(val) do
					if type(k) == "number" and type(v) == "string" then
						map[v] = true
					elseif type(k) == "string" and v == true then
						map[k] = true
					end
				end
			end
			AutoState.vaultOres = map
		end,
	})

	MainSec:Toggle({
		Title = "Auto Vault Ore",
		Value = false,
		Flag = "AutoVaultOre",
		Callback = function(on)
			AutoState.autoVaultOre = (on == true)
		end,
	})

	MainSec:Toggle({
		Title = "Auto Farm",
		Value = false,
		Flag = "AutoFarmEnabled",
		Callback = function(on)
			if on then
				AutoState.autoEat = true
				AutoFarm_Start()
			else
				AutoState.autoEat = false
				AutoFarm_Stop("user")
			end
		end,
	})

	local MiscTab = Window:Tab({
		Title = "Misc",
		PageTitle = "Misc",
		Subtitle = "Discord Webhook",
		Icon = "send",
		Columns = 1,
		Section = MainGroup,
	})

	local WebhookSec = MiscTab:Section({ Title = "Webhook", Column = 1 })

	local WebhookInput = WebhookSec:Input({
		Title = "Webhook URL",
		Value = "",
		Placeholder = "https://discord.com/api/webhooks/...",
		Flag = "WebhookURL",
		Callback = function(val)
			AutoState.webhookUrl = tostring(val or "")
		end,
	})

	WebhookSec:Button({
		Title = "Test Webhook",
		Icon = "send",
		Callback = function()
			if WebhookInput and WebhookInput.Get then
				local live = tostring(WebhookInput:Get() or "")
				if live ~= "" then
					AutoState.webhookUrl = live
				end
			end
			task.spawn(function()
				local ok, err = AutoFarm_SendWebhook(true)
				if Window.Toast then
					Window:Toast(ok and "ส่ง Test Webhook สำเร็จ" or ("ส่งไม่สำเร็จ: " .. tostring(err)))
				end
			end)
		end,
	})

	WebhookSec:Toggle({
		Title = "Auto Webhook",
		Value = false,
		Flag = "AutoWebhook",
		Callback = function(on)
			AutoState.autoWebhook = on == true
		end,
	})

	-- ============================================================
	-- Settings & Config Tab
	-- ============================================================
	local SettingsGroup = Window:TabSection({ Title = "Setting", Icon = "settings" })
	local SettingsTab = Window:Tab({
		Title = "Config",
		PageTitle = "Config",
		Subtitle = "ตั้งค่าหน้าต่าง UI และการบันทึก Config",
		Icon = "settings",
		Section = SettingsGroup,
	})

	Window:BuildConfigSection(SettingsTab, {
		Title = "Config",
		Icon = "save",
		Column = 1,
	})

	local OptSec = SettingsTab:Section({ Title = "UI Options", Column = 2 })
	OptSec:Toggle({
		Title = "Notifications",
		Value = true,
		Flag = "NotificationsEnabled",
		Callback = function(on)
			if Window.Notifier then
				Window.Notifier.Enabled = on
			end
		end,
	})
	OptSec:Slider({
		Title = "UI Scale",
		Min = 80,
		Max = 120,
		Default = 100,
		Unit = "%",
		Flag = "UIScale",
		Callback = function(val)
			if DuckXUI.SetUIScale then
				DuckXUI:SetUIScale(val / 100)
			end
		end,
	})

	local KeysSec = SettingsTab:Section({ Title = "Keybinds", Column = 2 })
	KeysSec:Keybind({
		Title = "Open / Hide Menu",
		Value = Enum.KeyCode.RightShift,
		Flag = "MenuToggleKey",
		Callback = function(kc)
			if Window.SetToggleKey then
				Window:SetToggleKey(kc)
			end
		end,
	})

	Window:SelectTab(GeneralTab)
else
	warn("[Saimai_Farm_Ore] DuckX Window not found — running headless API at getgenv().SaimaiAutoFarmOre")
end

-- ============================================================
-- 9. BACKGROUND LOOPS & CLEANUP
-- ============================================================
task.spawn(function()
	while running do
		if AutoState.autoEat and AutoFarm_GetHunger() < 30 and not AutoState.enabled then
			pcall(AutoFarm_CheckAndEat)
		end
		if AutoState.enabled then
			local tickFn = (AutoState.farmMode == "Fishing") and AutoFarm_FishingTick or AutoFarm_Tick
			local ok, err = pcall(tickFn)
			if not ok then
				AutoState.lastError = tostring(err)
				AutoState.phase = "ERROR"
				task.wait(0.45)
			else
				task.wait(0.05)
			end
		else
			task.wait(0.25)
		end
	end
end)

-- Periodic Auto Transfer loop (Config-driven, exact username + keep >= 10k + server hop)
task.spawn(function()
	local hop = DuckX_ReadHopState()
	if hop and hop.phase == "transfer" and ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
		local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
		local targetName = (type(cfg) == "table" and type(cfg.Transfer_Target) == "string" and cfg.Transfer_Target ~= "") and cfg.Transfer_Target or hop.target
		local waitDl = os.clock() + 6
		while running and os.clock() < waitDl and not AutoTransfer_FindExactTarget(targetName) do
			task.wait(0.25)
		end
		if running and type(cfg) == "table" and cfg.Auto_Transfer == true then
			pcall(AutoTransfer_TryOnce)
			task.wait(1.0)
		end
		if running and type(cfg) == "table" and cfg.Auto_Transfer_Hop ~= false then
			AutoTransfer_StartHopToTraining("return", targetName, 45)
			return
		end
	end

	while running do
		local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
		if type(cfg) == "table" and cfg.Auto_Transfer == true then
			pcall(AutoTransfer_TryOnce)
			task.wait(1.5)
		else
			task.wait(0.35)
		end
	end
end)

-- Immediate + Periodic Auto Claim Rewards (Daily Login + Online Rewards)
task.spawn(function()
	task.wait(1.0)
	while running do
		if AutoRewards_IsEnabled() then
			pcall(AutoRewards_TryOnce)
		end
		task.wait(15)
	end
end)

-- Periodic coordinate refresh
task.spawn(function()
	while running do
		pcall(RefreshAllCoords)
		task.wait(2.0)
	end
end)

if getgenv then
	getgenv().SaimaiAutoFarmOre = {
		Start = AutoFarm_Start,
		Stop = AutoFarm_Stop,
		BypassTP = BypassTP,
		FastRecovery = FastRecovery_Apply,
		RefreshCoords = RefreshAllCoords,
		GetCoords = function() return Coords end,
		GetState = function() return AutoState end,
	}

	getgenv()._SaimaiFarmOreCleanup = function()
		running = false
		pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
		AutoFarm_Stop("cleanup")
		for _, conn in ipairs(connections) do
			pcall(function() conn:Disconnect() end)
		end
		connections = {}
	end
end
end

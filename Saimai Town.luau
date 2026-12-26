repeat task.wait() until game:IsLoaded()

local _duckEnv = (type(getgenv) == "function" and getgenv()) or _G
_duckEnv.DuckX_CONFIG = _duckEnv.DuckX_CONFIG or {
	room_type = {"Roleplay"},
	room_number = 122,
	Transfer_Bank = "924-8-23436-9",
	Transfer_Name = "sodium8883",
	Auto_Transfer = true,
	Transfer_At = 25000,
	Transfer_Keep = 6000,
	Auto_Reward = true,
}

local DUCKX_AVOID_FILE = "duckx_room_avoid.json"
local DUCKX_FARM_RESUME_FILE = "duckx_farm_state.json"

local function DuckX_SaveFarmResumeState(data)
	if type(writefile) ~= "function" then return end
	pcall(function()
		local payload = {
			resumeFarm = data and data.resumeFarm == true or false,
			reason = data and tostring(data.reason or "") or "",
			cycles = data and tonumber(data.cycles) or 0,
			sessionElapsed = data and tonumber(data.sessionElapsed) or 0,
			savedAt = os.time(),
		}
		writefile(DUCKX_FARM_RESUME_FILE, game:GetService("HttpService"):JSONEncode(payload))
	end)
end

local function DuckX_LoadFarmResumeState()
	if type(isfile) == "function" and type(readfile) == "function" and isfile(DUCKX_FARM_RESUME_FILE) then
		local ok, raw = pcall(readfile, DUCKX_FARM_RESUME_FILE)
		if ok and type(raw) == "string" and raw ~= "" then
			local okDec, data = pcall(function()
				return game:GetService("HttpService"):JSONDecode(raw)
			end)
			if okDec and type(data) == "table" and data.resumeFarm == true then
				local savedAt = tonumber(data.savedAt) or 0
				if savedAt > 0 and (os.time() - savedAt) <= 900 then
					return data
				end
			end
		end
	end
	return nil
end

local function DuckX_ClearFarmResumeState()
	if type(delfile) == "function" and type(isfile) == "function" and isfile(DUCKX_FARM_RESUME_FILE) then
		pcall(delfile, DUCKX_FARM_RESUME_FILE)
	elseif type(writefile) == "function" then
		pcall(function()
			writefile(DUCKX_FARM_RESUME_FILE, "{}")
		end)
	end
end

local function DuckX_LoadRoomState()
	local state = { lastRoomId = nil, avoided = {} }
	if type(isfile) == "function" and type(readfile) == "function" and isfile(DUCKX_AVOID_FILE) then
		local ok, raw = pcall(readfile, DUCKX_AVOID_FILE)
		if ok and type(raw) == "string" and raw ~= "" then
			local okDec, data = pcall(function()
				return game:GetService("HttpService"):JSONDecode(raw)
			end)
			if okDec and type(data) == "table" then
				state.lastRoomId = tonumber(data.lastRoomId)
				if type(data.avoided) == "table" then
					local now = os.time()
					for k, exp in pairs(data.avoided) do
						if tonumber(exp) and tonumber(exp) > now then
							state.avoided[tostring(k)] = tonumber(exp)
						end
					end
				end
			end
		end
	end
	return state
end

local function DuckX_SaveRoomState(state)
	if type(writefile) ~= "function" then return end
	pcall(function()
		local encoded = game:GetService("HttpService"):JSONEncode(state)
		writefile(DUCKX_AVOID_FILE, encoded)
	end)
end

local function DuckX_MarkCurrentRoomAvoided(fallbackRoomId)
	local state = DuckX_LoadRoomState()
	local rsRoom = tonumber(game:GetService("ReplicatedStorage"):GetAttribute("SaimaiRoomId"))
	local cfg = _duckEnv.DuckX_CONFIG
	local cfgRoom = type(cfg) == "table" and (tonumber(cfg.room_number) or tonumber(cfg.Room_Number)) or nil
	local roomId = (rsRoom and rsRoom > 0 and rsRoom) or state.lastRoomId or tonumber(fallbackRoomId) or cfgRoom
	if roomId and roomId > 0 then
		state.avoided[tostring(roomId)] = os.time() + 1800
	end
	DuckX_SaveRoomState(state)
	return roomId
end

local function DuckX_PickNextRoomId(startId, avoidedMap)
	local base = math.clamp(math.floor(tonumber(startId) or 100), 100, 150)
	for offset = 0, 50 do
		local candidate = 100 + ((base - 100 + offset) % 51)
		if not avoidedMap[tostring(candidate)] then
			return candidate
		end
	end
	return nil
end

local function DuckX_AutoJoinConfiguredRoom()
	local cfg = _duckEnv.DuckX_CONFIG
	if type(cfg) ~= "table" then return end

	local rawType = cfg.room_type
	if type(rawType) == "table" then
		rawType = rawType[1]
	end
	local roomType = tostring(rawType or "roleplay"):lower()
	if roomType ~= "" and roomType ~= "roleplay" and roomType ~= "rp" then
		return
	end

	local rawNum = cfg.room_number ~= nil and cfg.room_number or cfg.Room_Number
	if type(rawNum) == "table" then
		rawNum = rawNum[1]
	end
	local targetRoomId = tonumber(rawNum)
	if targetRoomId and targetRoomId <= 0 then
		targetRoomId = nil
	end

	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Players = game:GetService("Players")
	local LocalPlayer = Players.LocalPlayer
	if not LocalPlayer then return end

	if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
		return
	end

	local roomRemote = ReplicatedStorage:WaitForChild("SaimaiRoomRemote", 8)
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

	local detectDeadline = os.clock() + 8.0
	while os.clock() < detectDeadline and not isRoomMenuOpen() do
		if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" then
			return
		end
		task.wait(0.15)
	end
	if not isRoomMenuOpen() then
		return
	end

	local function isJoinableRpRoom(info)
		if type(info) ~= "table" then return false end
		if info.canJoin ~= true or info.locked == true or info.online == false then
			return false
		end
		if info.adminSlot == true or info.agencySlot == true or info.story == true or info.darkWork == true then
			return false
		end
		if (tonumber(info.adminCount) or 0) > 0 or (tonumber(info.staffCount) or 0) > 0 or info.hasAdmin == true or info.hasStaff == true then
			return false
		end
		local cnt = tonumber(info.actual) or tonumber(info.count) or tonumber(info.players) or tonumber(info.playerCount) or 0
		local maxP = tonumber(info.max) or tonumber(info.maxPlayers) or 90
		return cnt < maxP, cnt
	end

	while LocalPlayer.Parent do
		if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" or LocalPlayer:GetAttribute("SaimaiInLobby") ~= true then
			return
		end

		local roomState = DuckX_LoadRoomState()
		local effectiveTargetId = nil
		if targetRoomId then
			effectiveTargetId = DuckX_PickNextRoomId(targetRoomId, roomState.avoided)
			if not effectiveTargetId then
				-- If all rooms were marked avoided, reset and retry from configured room
				roomState.avoided = {}
				DuckX_SaveRoomState(roomState)
				effectiveTargetId = targetRoomId
			end
		end

		local done = false
		local joinErr = false
		local targetReady = false
		local targetInfo = nil
		local candidates = {}
		local conn
		conn = roomRemote.OnClientEvent:Connect(function(ev, data)
			if ev == "rpRoomsData" and type(data) == "table" and type(data.rooms) == "table" then
				if effectiveTargetId then
					local info = data.rooms[effectiveTargetId] or data.rooms[tostring(effectiveTargetId)]
					targetInfo = info
					targetReady = isJoinableRpRoom(info)
				else
					for roomId = 100, 150 do
						if not roomState.avoided[tostring(roomId)] then
							local info = data.rooms[roomId] or data.rooms[tostring(roomId)]
							local ok, cnt = isJoinableRpRoom(info)
							if ok then
								table.insert(candidates, { id = roomId, count = cnt or 0 })
							end
						end
					end
				end
				done = true
			elseif ev == "rpError" then
				joinErr = true
				done = true
			end
		end)

		pcall(function() roomRemote:FireServer("rpRooms") end)
		local waitDeadline = os.clock() + 5.0
		while not done and not joinErr and os.clock() < waitDeadline do
			task.wait(0.1)
		end
		if conn then conn:Disconnect() end

		local picked = nil
		if not joinErr then
			if effectiveTargetId then
				if targetReady then
					picked = effectiveTargetId
				elseif type(targetInfo) == "table" and (targetInfo.adminSlot == true or targetInfo.hasAdmin == true or targetInfo.hasStaff == true or (tonumber(targetInfo.adminCount) or 0) > 0) then
					-- Room flagged as having admin/staff: avoid it and step to next room (e.g. 120 -> 121)
					roomState.avoided[tostring(effectiveTargetId)] = os.time() + 1800
					DuckX_SaveRoomState(roomState)
				end
			elseif #candidates > 0 then
				table.sort(candidates, function(a, b)
					if a.count ~= b.count then return a.count < b.count end
					return a.id < b.id
				end)
				picked = candidates[1].id
			end
		end

		if picked then
			roomState.lastRoomId = picked
			DuckX_SaveRoomState(roomState)
			local rpJoinErr = false
			local errConn = roomRemote.OnClientEvent:Connect(function(ev)
				if ev == "rpError" then
					rpJoinErr = true
				end
			end)
			pcall(function()
				roomRemote:FireServer("rpJoin", { roomId = picked })
			end)
			local joinDeadline = os.clock() + 6.0
			while os.clock() < joinDeadline and not rpJoinErr do
				if ReplicatedStorage:GetAttribute("SaimaiPlaceMode") == "Roleplay" or LocalPlayer:GetAttribute("SaimaiInLobby") ~= true then
					if errConn then errConn:Disconnect() end
					return
				end
				task.wait(0.2)
			end
			if errConn then errConn:Disconnect() end
		end

		task.wait(1.5)
	end
end

pcall(DuckX_AutoJoinConfiguredRoom)

local Rayfield = loadstring(game:HttpGet("https://sirius.menu/gen2"))()

local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer

if getgenv then
	if getgenv()._SaimaiHubCleanup then
		pcall(getgenv()._SaimaiHubCleanup)
	end
	if getgenv()._SaimaiTunerCleanup then
		pcall(getgenv()._SaimaiTunerCleanup)
	end
end

local notificationsEnabled = true

local Window = Rayfield:CreateWindow({
	name = "DUCK X",
	subtitle = "Saimai Auto Farm v2.0",
	sidebarLayout = true,
	theme = "Default",
	configuration = {
		autoSave = true,
		autoLoad = true,
		fileName = "SaimaiAutoFarm",
		customFolder = "SaimaiAutoFarm",
	},
})

local function NotifyUI(title, content, duration)
	if not notificationsEnabled then return end
	if Window and Window.Notify then
		pcall(function()
			Window:Notify({
				title = title or "DuckX Hub",
				content = tostring(content or ""),
				duration = duration or 4,
			})
		end)
	end
end

if getgenv then
	getgenv()._SaimaiHubCleanup = function()
		if getgenv()._SaimaiFarmOreCleanup then
			pcall(getgenv()._SaimaiFarmOreCleanup)
		end
		local hum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		end
		if Window and Window.Unload and not Window.unloaded then
			pcall(function() Window:Unload() end)
		end
	end
end

do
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

local FarmSellConfig = safeRequire(Shared and Shared:FindFirstChild("FarmSellConfig"))
local RPItems = safeRequire(Shared and Shared:FindFirstChild("RPItems"))

local FarmSellRemote = ReplicatedStorage:WaitForChild("SaimaiFarmSell", 10)
local RPSet2Folder = ReplicatedStorage:WaitForChild("RPSet2", 10)
local RPSet2Request = RPSet2Folder and RPSet2Folder:WaitForChild("Request", 10)
local RPSet2Push = RPSet2Folder and RPSet2Folder:WaitForChild("Push", 10)
local RPSet2Config = safeRequire(Shared and Shared:FindFirstChild("RPSet2Config"))

local running = true
local connections = {}
local panicTriggered = false
local Emergency_ScanAllPlayers

local AutoState = {
	enabled = false,
	autoEat = false,
	isEating = false,
	farmMode = "Fishing",
	fastRecovery = false,
	isGliding = false,
	travelInfo = "",
	phase = "IDLE",
	statusText = "Idle",
	currentStep = "IDLE",
	stepRetry = 0,
	stepMaxRetries = 5,
	sessionStartedAt = 0,
	sessionBaseElapsed = 0,
	isFatalStop = false,
	cycles = 0,
	lastError = "",
	lastCashGain = 0,
	webhookUrl = "",
	autoWebhook = false,
	lastTransferAt = 0,
	lastNoCashEatAt = 0,
	lastProgressAt = 0,
}

local RejoinLobbyAndResume
local rejoinInProgress = false

local Coords = {
	sellerModel = nil,
	sellerPos = Vector3.new(4687, 637.72, -320.77),
	sellerSource = "fallback",
	sellerUpdatedAt = 0,

	fishZonePart = nil,
	fishPos = Vector3.new(7267, 634, -112),
	fishSource = "fallback",
}

local function sleepCancelable(seconds, requireEnabled)
	local deadline = os.clock() + math.max(0, tonumber(seconds) or 0)
	while running and not panicTriggered and os.clock() < deadline do
		if requireEnabled and not AutoState.enabled then
			return false
		end
		task.wait(math.min(0.15, math.max(0.03, deadline - os.clock())))
	end
	return running and not panicTriggered and (not requireEnabled or AutoState.enabled)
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
	while not done and running and not panicTriggered and os.clock() < deadline do
		task.wait(0.03)
	end
	if not done then
		return false, "invoke_timeout"
	end
	return ok, res
end

local function safeFirePrompt(pp, useHoldFallback)
	if not (pp and typeof(pp) == "Instance" and pp:IsA("ProximityPrompt")) then
		return false
	end
	pcall(function() pp.RequiresLineOfSight = false end)
	local usedFire = false
	if type(fireproximityprompt) == "function" then
		usedFire = pcall(fireproximityprompt, pp)
	end
	if (not usedFire or useHoldFallback) and running and not panicTriggered then
		pcall(function() pp:InputHoldBegin() end)
		local holdWait = math.clamp((tonumber(pp.HoldDuration) or 0) + 0.06, 0.05, 1.2)
		task.wait(holdWait)
		pcall(function() pp:InputHoldEnd() end)
	end
	return true
end

local RemoteGate = {
	lastAt = {},
}

function RemoteGate.waitCooldown(key, minGap)
	local gap = tonumber(minGap) or 0.25
	local prev = RemoteGate.lastAt[key] or 0
	local rem = (prev + gap) - os.clock()
	if rem > 0 then
		task.wait(rem)
	end
	RemoteGate.lastAt[key] = os.clock()
end

local ActionLock = {
	owner = nil,
	token = 0,
	acquiredAt = 0,
}

function ActionLock.isBusy()
	return ActionLock.owner ~= nil
end

function ActionLock.acquire(owner, timeoutSec)
	local deadline = os.clock() + (tonumber(timeoutSec) or 25)
	while running and not panicTriggered do
		if ActionLock.owner == nil then
			ActionLock.token = ActionLock.token + 1
			ActionLock.owner = tostring(owner or "unknown")
			ActionLock.acquiredAt = os.clock()
			return ActionLock.token
		end
		if os.clock() >= deadline then
			return nil
		end
		task.wait(0.05)
	end
	return nil
end

function ActionLock.release(token)
	if token ~= nil and ActionLock.token == token then
		ActionLock.owner = nil
		ActionLock.acquiredAt = 0
	end
end

function ActionLock.forceClear()
	ActionLock.owner = nil
	ActionLock.acquiredAt = 0
end

local StepRunner = {}

function StepRunner.run(opts)
	local maxAttempts = math.min(5, tonumber(opts.maxAttempts) or 5)
	local interval = tonumber(opts.interval) or 0.65
	local stepTimeout = tonumber(opts.stepTimeout) or 35
	local reqEnabled = (opts.requireEnabled ~= false)
	local reqAlive = (opts.requireAlive ~= false)

	AutoState.currentStep = opts.name or "STEP"
	if opts.statusText then
		AutoState.statusText = opts.statusText
	end
	AutoState.stepRetry = 0
	AutoState.stepMaxRetries = maxAttempts

	if opts.precheck then
		local okPre, pState, pReason = pcall(opts.precheck)
		if okPre and pState == "DONE" then
			AutoState.stepRetry = 0
			AutoState.lastProgressAt = os.clock()
			return true, "OK", pReason
		elseif okPre and pState == "FATAL" then
			AutoState.lastError = tostring(pReason or "fatal")
			return false, "FATAL", pReason
		end
	end

	local lastReason = "unknown"
	for attempt = 1, maxAttempts do
		if not running or panicTriggered or (reqEnabled and not AutoState.enabled) then
			return false, "CANCELLED", "stopped"
		end
		if reqAlive and not AutoFarm_IsAlive() then
			return false, "DEAD", "dead"
		end

		AutoState.stepRetry = attempt
		AutoState.lastProgressAt = os.clock()
		local attemptDeadline = os.clock() + stepTimeout
		local execDone, execOk, execRes, execCode = false, false, nil, nil
		local co = task.spawn(function()
			execOk, execRes, execCode = pcall(opts.execute, attempt)
			execDone = true
		end)
		while not execDone and running and not panicTriggered and (not reqEnabled or AutoState.enabled) and os.clock() < attemptDeadline do
			if reqAlive and not AutoFarm_IsAlive() then
				break
			end
			task.wait(0.05)
		end

		if not running or panicTriggered or (reqEnabled and not AutoState.enabled) then
			pcall(task.cancel, co)
			return false, "CANCELLED", "stopped"
		end
		if reqAlive and not AutoFarm_IsAlive() then
			pcall(task.cancel, co)
			return false, "DEAD", "dead"
		end

		if not execDone then
			pcall(task.cancel, co)
			lastReason = "step_timeout:" .. tostring(opts.name)
		elseif not execOk then
			lastReason = "exec_error:" .. tostring(execRes)
		elseif execRes == "FATAL" or execCode == "FATAL" then
			lastReason = tostring(execCode or execRes or "fatal")
			return false, "FATAL", lastReason
		else
			local vOk, vCode = opts.verify()
			if vOk then
				AutoState.stepRetry = 0
				AutoState.lastError = ""
				AutoState.lastProgressAt = os.clock()
				return true, "OK", vCode
			end
			lastReason = tostring(vCode or execCode or execRes or "verify_failed")
			if vCode == "FATAL" then
				return false, "FATAL", lastReason
			end
		end

		AutoState.lastError = string.format("[%s %d/%d] %s", tostring(opts.name or "STEP"), attempt, maxAttempts, tostring(lastReason))
		if attempt < maxAttempts then
			if opts.recover then
				pcall(opts.recover, attempt, lastReason)
			end
			if not sleepCancelable(interval + math.min(attempt * 0.25, 1.0), reqEnabled) then
				return false, "CANCELLED", "stopped"
			end
		end
	end

	return false, "EXHAUSTED", lastReason
end

local function RetryUntil(opts)
	local interval = tonumber(opts.interval) or 0.6
	local reqEnabled = (opts.requireEnabled ~= false)
	local reqAlive = (opts.requireAlive ~= false)
	local maxAttempts = math.min(5, tonumber(opts.maxAttempts) or 5)
	local attempt = 0
	while running and not panicTriggered do
		if reqEnabled and not AutoState.enabled then
			return false, "disabled"
		end
		if reqAlive and not AutoFarm_IsAlive() then
			return false, "dead"
		end
		attempt = attempt + 1
		AutoState.lastProgressAt = os.clock()
		local ok, res = opts.action(attempt)
		local verified, reason = opts.verify(ok, res)
		if verified then
			AutoState.lastError = ""
			AutoState.lastProgressAt = os.clock()
			return true, res
		end
		if reason == "fatal" then
			return false, res
		end
		if maxAttempts and attempt >= maxAttempts then
			return false, reason or res or "max_attempts"
		end
		AutoState.lastError = tostring(reason or ((opts.name or "action") .. " retry #" .. tostring(attempt)))
		if not sleepCancelable(interval, reqEnabled) then
			return false, "disabled"
		end
	end
	return false, "stopped"
end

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

local function refreshFishZoneCoords()
	local fz = Workspace:FindFirstChild("SaimaiFishingZone")
	if fz and fz:IsA("BasePart") then
		Coords.fishZonePart = fz
		Coords.fishPos = fz.Position
		Coords.fishSource = "live"
	else
		Coords.fishZonePart = nil
		Coords.fishSource = "fallback"
	end
end

local function RefreshAllCoords()
	refreshSellerCoords()
	refreshFishZoneCoords()
end

local function InitCoordListeners()
	local sellerTag = (FarmSellConfig and FarmSellConfig.NpcTag) or "SaimaiFarmSeller"
	table.insert(connections, CollectionService:GetInstanceAddedSignal(sellerTag):Connect(function()
		refreshSellerCoords()
	end))
	table.insert(connections, CollectionService:GetInstanceRemovedSignal(sellerTag):Connect(function(inst)
		if inst == Coords.sellerModel then
			refreshSellerCoords()
		end
	end))
	table.insert(connections, Workspace.ChildAdded:Connect(function(child)
		if child.Name == "SaimaiFishingZone" and child:IsA("BasePart") then
			refreshFishZoneCoords()
		end
	end))
	table.insert(connections, Workspace.ChildRemoved:Connect(function(child)
		if child == Coords.fishZonePart then
			refreshFishZoneCoords()
		end
	end))

	RefreshAllCoords()
end

local RunService = game:GetService("RunService")

local lastRagdollDiveAt = 0
local lastRagdollEndAt = 0
local lastMicroHopAt = 0

local TPBridge = {
	fallGuardUntil = 0,
	camRenderFn = nil,
	camRenderFallIdx = nil,
	camRenderScannedAt = 0,
	applyMovementFn = nil,
	motorStopFn = nil,
	u93Idx = 2,
	u95Idx = 4,
	u56Idx = 12,
	recoveryScannedAt = 0,
}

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

local function refreshSaimaiCamBridge(forceScan)
	if (not TPBridge.camRenderFn or not TPBridge.applyMovementFn) and (forceScan or (os.clock() - TPBridge.camRenderScannedAt) >= 8) and type(getgc) == "function" and debug.getinfo and debug.getupvalues then
		TPBridge.camRenderScannedAt = os.clock()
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
							TPBridge.camRenderFn = fn
							TPBridge.camRenderFallIdx = idx
						end
						-- Resolve applyMovement closure dynamically via constant fingerprint + upvalue types
						if not TPBridge.applyMovementFn and debug.getconstants then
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
											if okAU and type(amUps) == "table" and amUps[1] == LocalPlayer and type(amUps[2]) == "number" and type(amUps[4]) == "number" and type(amUps[12]) == "boolean" then
												TPBridge.applyMovementFn = upv
												TPBridge.u93Idx = 2
												TPBridge.u95Idx = 4
												TPBridge.u56Idx = 12
												break
											end
										end
									end
								end
							end
						end
						if TPBridge.camRenderFn and TPBridge.applyMovementFn then
							break
						end
					end
				end
			end
		end
	end
	if not TPBridge.motorStopFn and (os.clock() - TPBridge.recoveryScannedAt) >= 5 then
		TPBridge.recoveryScannedAt = os.clock()
		for _, obj in ipairs(ReplicatedStorage:GetDescendants()) do
			if obj.Name == "SaimaiMotorPlayer" and obj:IsA("ModuleScript") then
				local okM, mod = pcall(require, obj)
				if okM and type(mod) == "table" and type(mod.stop) == "function" then
					TPBridge.motorStopFn = mod.stop
					break
				end
			end
		end
	end
end

local function resetSaimaiFallTracker(hrp, skipBridgeScan)
	if not skipBridgeScan then
		refreshSaimaiCamBridge(false)
	end
	local rfn = TPBridge.camRenderFn
	local idx = TPBridge.camRenderFallIdx or 92
	if rfn and debug.getupvalue and debug.setupvalue and hrp and hrp.Parent then
		pcall(function()
			if type(debug.getupvalue(rfn, idx)) == "boolean" then
				debug.setupvalue(rfn, idx, false)
			end
			if type(debug.getupvalue(rfn, idx + 1)) == "boolean" then
				debug.setupvalue(rfn, idx + 1, false)
			end
			if type(debug.getupvalue(rfn, idx + 2)) == "number" then
				debug.setupvalue(rfn, idx + 2, hrp.Position.Y)
			end
		end)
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

local function FastRecovery_Apply()
	if not (AutoState.enabled and AutoState.fastRecovery) then return end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not (ch and ch.Parent and hum and hum.Health > 0) then return end
	if LocalPlayer:GetAttribute("SaimaiDead") == true then return end
	if ch:GetAttribute("SaimaiRagdoll") == true then return end

	refreshSaimaiCamBridge(false)

	-- Clear SaimaiCamera post-ragdoll freeze locks (u93 = jump/action lock, u95 = WalkSpeed 0 lock, u56 = ragdoll flag)
	if TPBridge.applyMovementFn and debug.setupvalue then
		pcall(debug.setupvalue, TPBridge.applyMovementFn, TPBridge.u93Idx, 0)
		pcall(debug.setupvalue, TPBridge.applyMovementFn, TPBridge.u95Idx, 0)
		pcall(debug.setupvalue, TPBridge.applyMovementFn, TPBridge.u56Idx, false)
	end

	-- Re-enable character joints and stop forced GetUpFront/GetUpBack animation lock
	for _, d in ipairs(ch:GetDescendants()) do
		if d:IsA("Motor6D") or d.ClassName == "AnimationConstraint" then
			pcall(function() d.Enabled = true end)
		end
	end
	if TPBridge.motorStopFn then
		pcall(TPBridge.motorStopFn, ch, "action", 0)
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
	if TPBridge.applyMovementFn then
		pcall(TPBridge.applyMovementFn)
	end
	if hrp and hrp.Parent then
		resetSaimaiFallTracker(hrp, true)
	end
end

pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
local fallGuardConn = nil
local function activateFallGuard(seconds)
	TPBridge.fallGuardUntil = math.max(TPBridge.fallGuardUntil, os.clock() + (tonumber(seconds) or 3.0))
	if fallGuardConn or not running then return end
	fallGuardConn = RunService.Heartbeat:Connect(function()
		if not running or os.clock() > TPBridge.fallGuardUntil then
			if fallGuardConn then
				fallGuardConn:Disconnect()
				fallGuardConn = nil
			end
			return
		end
		local ch = LocalPlayer.Character
		local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if hrp and hrp.Parent then
			resetSaimaiFallTracker(hrp, true)
		end
	end)
end
table.insert(connections, {
	Disconnect = function()
		if fallGuardConn then
			pcall(function() fallGuardConn:Disconnect() end)
			fallGuardConn = nil
		end
	end,
})

local CombatRemoteInit = ReplicatedStorage:FindFirstChild("CombatRemote")
if CombatRemoteInit and CombatRemoteInit:IsA("RemoteEvent") then
	table.insert(connections, CombatRemoteInit.OnClientEvent:Connect(function(cmd, data)
		if cmd == "ragdoll" and type(data) == "table" then
			if data.active == true then
				lastRagdollDiveAt = os.clock()
			else
				lastRagdollEndAt = os.clock()
				if AutoState.enabled and AutoState.fastRecovery then
					task.defer(FastRecovery_Apply)
					task.delay(0.05, FastRecovery_Apply)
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
		if obj.Name == "FarmRing" or string.sub(obj.Name, 1, 10) == "LocalFarm_" or obj.Name == "SaimaiBots" or obj.Name == "SaimaiDummies" or obj.Name == "DP_CSS_WoodBox_1" or obj:GetAttribute("SaimaiPlayerVehicle") == true then
			table.insert(ignore, obj)
		end
	end
	if Coords.sellerModel and Coords.sellerModel.Parent then table.insert(ignore, Coords.sellerModel) end
	params.FilterDescendantsInstances = ignore
	return params
end

local function raycastGroundForTP(ch, targetPos)
	local rp = buildTPCastParams(ch)

	local hit = Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 5, targetPos.Z), Vector3.new(0, -65, 0), rp)
	if not hit then
		hit = Workspace:Raycast(Vector3.new(targetPos.X, targetPos.Y + 16, targetPos.Z), Vector3.new(0, -85, 0), rp)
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

local function isInSafeZone(hrp)
	if LocalPlayer:GetAttribute("SaimaiSafeZoneCombatLocked") == true then
		return true, "safezone_attr"
	end
	if LocalPlayer:GetAttribute("SaimaiBampenCombatLocked") == true then
		return true, "bampen_attr"
	end
	if not (hrp and hrp.Parent) then return false, nil end
	local szFolder = Workspace:FindFirstChild("SafeZone")
	if szFolder then
		for _, part in ipairs(szFolder:GetDescendants()) do
			if part:IsA("BasePart") and pointInPartBox(part, hrp.Position) then
				return true, "safezone_part"
			end
		end
	end
	local bz = findBampenZonePart(hrp.Position)
	if bz then
		return true, "bampen_part"
	end
	return false, nil
end

local function getUnderMapSafePos(pos)
	local destroyY = tonumber(Workspace.FallenPartsDestroyHeight) or -500
	local minBottomY = pos.Y - 21
	local function scanZoneMinY(part)
		if part and part:IsA("BasePart") then
			local rel = part.CFrame:PointToObjectSpace(pos)
			local half = part.Size * 0.5
			if math.abs(rel.X) <= half.X + 4 and math.abs(rel.Z) <= half.Z + 4 then
				local bottomY = part.Position.Y - half.Y
				if bottomY < minBottomY then
					minBottomY = bottomY
				end
			end
		end
	end
	local szFolder = Workspace:FindFirstChild("SafeZone")
	if szFolder then
		for _, part in ipairs(szFolder:GetDescendants()) do
			scanZoneMinY(part)
		end
	end
	local bf = Workspace:FindFirstChild("BampenFolder")
	local bz = bf and bf:FindFirstChild("BampenZone")
	if bz then scanZoneMinY(bz) end
	local targetY = math.max(destroyY + 120, math.min(pos.Y - 35, minBottomY - 14))
	return Vector3.new(pos.X, targetY, pos.Z)
end

local function SafeTP(targetPos, opts)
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
		local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
		if carEv and carEv:IsA("BindableEvent") then
			pcall(function() carEv:Fire("Car_Exit", true) end)
		end
		hum.Sit = false
		local unseatEnd = os.clock() + 0.35
		while os.clock() < unseatEnd and hum.SeatPart ~= nil do
			task.wait(0.03)
		end
	end

	local goalPos = (typeof(opts.targetCFrame) == "CFrame") and opts.targetCFrame.Position or targetPos
	local arriveR = opts.arriveRadius or 6.5
	if not opts.forceRagdoll and ((hrp.Position - goalPos).Magnitude <= arriveR or (opts.stopCheck and opts.stopCheck(hrp.Position))) then
		if opts.lookAt or opts.targetCFrame then
			local snapCF = makeTargetCFrame(hrp.Position, opts, hrp.CFrame)
			ch:PivotTo(snapCF)
			zeroVelocity(ch, hrp)
		end
		return true
	end

	task.spawn(function()
		pcall(function()
			LocalPlayer:RequestStreamAroundAsync(goalPos, 4)
		end)
	end)
	activateFallGuard(3.0)

	local directDist = (hrp.Position - goalPos).Magnitude
	if not opts.forceRagdoll and directDist <= 2.2 and ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - lastMicroHopAt) >= 1.2 then
		local groundHit = raycastGroundForTP(ch, goalPos)
		local hopPos = groundHit and Vector3.new(goalPos.X, groundHit.Position.Y + 3.0, goalPos.Z) or (goalPos + Vector3.new(0, 2.5, 0))
		local hopCF = makeTargetCFrame(hopPos, opts, hrp.CFrame)
		local hopSaved = setCharacterNoclip(ch, true)
		ch:PivotTo(hopCF)
		zeroVelocity(ch, hrp)
		resetSaimaiFallTracker(hrp)
		setCharacterNoclip(ch, false, hopSaved)
		local checkEnd = os.clock() + 0.48
		while running and os.clock() < checkEnd do
			if opts.requireEnabled and not AutoState.enabled then
				return false, "disabled"
			end
			RunService.Heartbeat:Wait()
		end
		if ch.Parent and hrp.Parent and hum.Health > 0 then
			local errXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
			local err3D = (hrp.Position - hopPos).Magnitude
			local maxHopXZ = math.min(2.0, arriveR + 0.45)
			if (errXZ <= maxHopXZ and err3D <= 3.5) or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
				lastMicroHopAt = os.clock()
				zeroVelocity(ch, hrp)
				resetSaimaiFallTracker(hrp)
				return true
			end
		end
	end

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

	local maxAttempts = opts.maxRetries or 3
	for tpAttempt = 1, maxAttempts do
		ch = LocalPlayer.Character
		hum = ch and ch:FindFirstChildOfClass("Humanoid")
		hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		if not (running and ch and ch.Parent and hrp and hrp.Parent and hum and hum.Health > 0) or LocalPlayer:GetAttribute("SaimaiDead") == true then
			AutoState.isGliding = false
			AutoState.travelInfo = ""
			return false, "dead"
		end
		if opts.requireEnabled and not AutoState.enabled then
			AutoState.isGliding = false
			AutoState.travelInfo = ""
			return false, "disabled"
		end

		if (not opts.forceRagdoll or tpAttempt > 1) and ((hrp.Position - goalPos).Magnitude <= arriveR or (opts.stopCheck and opts.stopCheck(hrp.Position))) then
			if opts.lookAt or opts.targetCFrame then
				ch:PivotTo(makeTargetCFrame(hrp.Position, opts, hrp.CFrame))
				zeroVelocity(ch, hrp)
			end
			AutoState.isGliding = false
			AutoState.travelInfo = ""
			return true
		end

		if ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) >= 0.7 then
			AutoState.isGliding = true
			AutoState.travelInfo = "⚡ รอจังหวะรี Ragdoll..."
			local waitOld = os.clock() + 3.6
			while running and ch.Parent and hrp.Parent and hum.Health > 0 and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < waitOld do
				if opts.requireEnabled and not AutoState.enabled then
					AutoState.isGliding = false
					AutoState.travelInfo = ""
					return false, "disabled"
				end
				RunService.Heartbeat:Wait()
			end
			FastRecovery_Apply()
		end

		-- Accurate server cooldown gate: ~2.25s after previous SaimaiRagdoll ends (measured live)
		local nowClk = os.clock()
		local cdLeft = (lastRagdollEndAt >= lastRagdollDiveAt and lastRagdollEndAt > 0)
			and ((lastRagdollEndAt + 2.28) - nowClk)
			or ((lastRagdollDiveAt + 4.10) - nowClk)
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
				if (cdEnd - os.clock()) <= 0.15 then
					RunService.Heartbeat:Wait()
				else
					task.wait(0.04)
				end
			end
		end

		AutoState.isGliding = true
		AutoState.travelInfo = "⚡ BypassTP..."
		refreshSaimaiCamBridge(false)

		local ragOk = (ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) < 0.7)
		local preSavedCollide = nil
		local origPos = hrp.Position

		if not ragOk then
			for attempt = 1, 4 do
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

				local inSafe = isInSafeZone(hrp)
				if inSafe then
					if not preSavedCollide then
						preSavedCollide = setCharacterNoclip(ch, true)
					end
					local underPt = getUnderMapSafePos(origPos)
					local underCF = CFrame.new(underPt)
					local exitConn = RunService.Stepped:Connect(function()
						if type(preSavedCollide) == "table" then
							for p in pairs(preSavedCollide) do
								if p and p.Parent then p.CanCollide = false end
							end
						end
						if hrp and hrp.Parent and ch:GetAttribute("SaimaiRagdoll") ~= true then
							ch:PivotTo(underCF)
							zeroVelocity(ch, hrp)
							resetSaimaiFallTracker(hrp, true)
						end
					end)
					local clearDeadline = os.clock() + 1.4
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < clearDeadline do
						if opts.requireEnabled and not AutoState.enabled then break end
						if not isInSafeZone(hrp) then break end
						RunService.Heartbeat:Wait()
					end
					if running and ch.Parent and hrp.Parent and hum.Health > 0 and not isInSafeZone(hrp) then
						RemoteGate.waitCooldown("ragdollDive", 0.25)
						pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
						local waitRagEnd = os.clock() + 0.60
						while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < waitRagEnd do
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
						zeroVelocity(ch, hrp)
					end
				else
					RemoteGate.waitCooldown("ragdollDive", 0.25)
					pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
					local tryDeadline = os.clock() + 0.55
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < tryDeadline do
						if LocalPlayer:GetAttribute("SaimaiDead") == true or (opts.requireEnabled and not AutoState.enabled) then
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
				setCharacterNoclip(ch, false, preSavedCollide)
				if ch.Parent and hrp.Parent then
					ch:PivotTo(CFrame.new(origPos))
					zeroVelocity(ch, hrp)
				end
			end
			if tpAttempt >= maxAttempts then
				AutoState.isGliding = false
				AutoState.travelInfo = ""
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

			local savedCollide = preSavedCollide or setCharacterNoclip(ch, true)
			local stepConn
			local ok, err = pcall(function()
				local streamDeadline = os.clock() + 0.80
				local gHit = raycastGroundForTP(ch, goalPos)
				while not gHit and os.clock() < streamDeadline do
					ch:PivotTo(CFrame.new(goalPos + Vector3.new(0, 3, 0)))
					zeroVelocity(ch, hrp)
					RunService.Heartbeat:Wait()
					gHit = raycastGroundForTP(ch, goalPos)
				end

				disableWoodBoxesIfNeeded()
				local tpPos = findSafeGroundPos(ch, goalPos)
				local tpCF = makeTargetCFrame(tpPos, opts, hrp.CFrame)
				local chParts = {}
				for _, part in ipairs(ch:GetDescendants()) do
					if part:IsA("BasePart") then
						table.insert(chParts, part)
					end
				end

				stepConn = RunService.Stepped:Connect(function()
					if type(savedCollide) == "table" then
						for p in pairs(savedCollide) do
							if p and p.Parent then p.CanCollide = false end
						end
					end
					if nearWoodBox then
						disableWoodBoxesIfNeeded()
					end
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
				zeroVelocity(ch, hrp)

				if opts.fastAction == true then
					local syncEnd = os.clock() + 0.55
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < syncEnd do
						if opts.requireEnabled and not AutoState.enabled then break end
						if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
						RunService.Heartbeat:Wait()
					end
					if stepConn then stepConn:Disconnect(); stepConn = nil end
					setCharacterNoclip(ch, false, savedCollide)
					savedCollide = nil
					disableWoodBoxesIfNeeded()
					local finalPos = findSafeGroundPos(ch, goalPos)
					ch:PivotTo(makeTargetCFrame(finalPos, opts, tpCF))
					zeroVelocity(ch, hrp)
					if not opts.skipVerify then
						local verifyFast = os.clock() + 0.40
						while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < verifyFast do
							if opts.requireEnabled and not AutoState.enabled then break end
							RunService.Heartbeat:Wait()
						end
					end
				else
					AutoState.travelInfo = "⚡ BypassTP..."
					local holdEnd = os.clock() + (opts.holdSeconds or 1.90)
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < holdEnd do
						if opts.requireEnabled and not AutoState.enabled then break end
						if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
						RunService.Heartbeat:Wait()
					end

					if stepConn then stepConn:Disconnect(); stepConn = nil end
					setCharacterNoclip(ch, false, savedCollide)
					savedCollide = nil
					disableWoodBoxesIfNeeded()

					if ch.Parent and hrp.Parent and hum.Health > 0 then
						ch:PivotTo(tpCF)
						zeroVelocity(ch, hrp)
					end

					local ragWaitEnd = os.clock() + 2.4
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < ragWaitEnd do
						if opts.requireEnabled and not AutoState.enabled then break end
						if nearWoodBox then disableWoodBoxesIfNeeded() end
						if ch:GetAttribute("SaimaiRagdoll") ~= true then break end
						RunService.Heartbeat:Wait()
					end

					if ch.Parent and hrp.Parent and hum.Health > 0 then
						disableWoodBoxesIfNeeded()
						ch:PivotTo(tpCF)
						zeroVelocity(ch, hrp)
					end

					FastRecovery_Apply()

					local verifyEnd = os.clock() + 0.18
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < verifyEnd do
						if opts.requireEnabled and not AutoState.enabled then break end
						if nearWoodBox then disableWoodBoxesIfNeeded() end
						RunService.Heartbeat:Wait()
					end

					if opts.exactCenter and running and ch.Parent and hrp.Parent and hum.Health > 0 and (not opts.requireEnabled or AutoState.enabled) then
						local dXZ = (Vector2.new(hrp.Position.X - tpPos.X, hrp.Position.Z - tpPos.Z)).Magnitude
						if dXZ > 0.35 and dXZ <= 3.5 and math.abs(hrp.Position.Y - tpPos.Y) <= 4.0 then
							disableWoodBoxesIfNeeded()
							local steps = math.max(1, math.ceil(dXZ / 2.1))
							local fromP = hrp.Position
							for si = 1, steps do
								if not (running and ch.Parent and hrp.Parent and hum.Health > 0) then break end
								if opts.requireEnabled and not AutoState.enabled then break end
								disableWoodBoxesIfNeeded()
								local a = si / steps
								local stepP = Vector3.new(fromP.X, hrp.Position.Y, fromP.Z):Lerp(Vector3.new(tpPos.X, hrp.Position.Y, tpPos.Z), a)
								ch:PivotTo(makeTargetCFrame(stepP, opts, tpCF))
								zeroVelocity(ch, hrp)
								local waitT = os.clock() + (si < steps and 0.25 or 0.40)
								while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < waitT do
									if opts.requireEnabled and not AutoState.enabled then break end
									RunService.Heartbeat:Wait()
								end
							end
						end
					end
				end
			end)

			if stepConn then pcall(function() stepConn:Disconnect() end) end
			if savedCollide then setCharacterNoclip(ch, false, savedCollide) end
			zeroVelocity(ch, hrp)
			resetSaimaiFallTracker(hrp)
			FastRecovery_Apply()

			if ok and ch.Parent and hrp.Parent and hum.Health > 0 then
				-- Strict post-TP settle check: ensure un-ragdolled, grounded, and no rubberband for 0.25s
				local ragClearEnd = os.clock() + 1.0
				while running and ch.Parent and hrp.Parent and hum.Health > 0 and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < ragClearEnd do
					if opts.requireEnabled and not AutoState.enabled then break end
					RunService.Heartbeat:Wait()
				end
				local stableEnd = os.clock() + (opts.skipVerify and 0.05 or 0.25)
				while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < stableEnd do
					if opts.requireEnabled and not AutoState.enabled then break end
					RunService.Heartbeat:Wait()
				end
				local groundHitCheck = raycastGroundForTP(ch, hrp.Position)
				local groundRefY = groundHitCheck and (groundHitCheck.Position.Y + 3.0) or findSafeGroundPos(ch, goalPos).Y
				local postDistXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
				local acceptXZ = opts.arriveRadius and math.max(opts.arriveRadius + 0.75, 1.8) or 8.0
				local onGroundOk = (groundHitCheck ~= nil) or (math.abs(hrp.Position.Y - groundRefY) <= 4.5)
				if ch:GetAttribute("SaimaiRagdoll") ~= true and onGroundOk and ((postDistXZ <= acceptXZ and math.abs(hrp.Position.Y - groundRefY) <= 4.5) or (opts.stopCheck and opts.stopCheck(hrp.Position))) then
					AutoState.isGliding = false
					AutoState.travelInfo = ""
					return true
				end
			elseif not ok and tpAttempt >= maxAttempts then
				AutoState.isGliding = false
				AutoState.travelInfo = ""
				return false, tostring(err)
			end
		end
	end

	AutoState.isGliding = false
	AutoState.travelInfo = ""
	return false, "rubberband_after_retries"
end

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

local function AutoFarm_GetCash()
	local attrCash = LocalPlayer:GetAttribute("Cash")
	if type(attrCash) == "number" then return attrCash end
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local cv = pd and pd:FindFirstChild("Cash")
	if cv and cv:IsA("ValueBase") then return tonumber(cv.Value) or 0 end
	return 0
end

local cachedBankAmount = nil
local cachedBankAt = 0

local function AutoFarm_InvalidateBankCache()
	cachedBankAmount = nil
	cachedBankAt = 0
end

local function AutoFarm_GetBank(forceRefresh)
	if not forceRefresh and cachedBankAmount ~= nil and (os.clock() - cachedBankAt) < 2.5 then
		return cachedBankAmount
	end
	local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
	local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
	if bankReq and bankReq:IsA("RemoteFunction") then
		local ok, res = safeInvoke(bankReq, 5, "init")
		if ok and type(res) == "table" and type(res.bank) == "number" then
			cachedBankAmount = math.floor(res.bank)
			cachedBankAt = os.clock()
			return cachedBankAmount
		end
	end
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local bv = pd and pd:FindFirstChild("Bank")
	if bv and bv:IsA("ValueBase") then
		cachedBankAmount = tonumber(bv.Value) or 0
		cachedBankAt = os.clock()
		return cachedBankAmount
	end
	return cachedBankAmount or 0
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

local AutoFarm_CheckAndEat
local AutoTransfer_RequestCheck
local AutoTransfer_TryOnce

local function FarmSell_InvokeWithConfirm(action, arg1, arg2)
	local ok, res
	for _ = 1, 3 do
		RemoteGate.waitCooldown("farmSell", 0.38)
		ok, res = safeInvoke(FarmSellRemote, 6, action, arg1, arg2)
		if ok and type(res) == "table" and (res.ok == true or type(res.quote) == "table") then
			break
		end
		if not (ok and type(res) == "table" and tostring(res.msg or ""):find("ช้าลง")) then
			break
		end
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

local FishState = {
	casting = false,
	inGame = false,
	activeToken = nil,
	consecutiveMisses = 0,
	lastCatchAt = 0,
	lastCastAt = 0,
	currentSpot = nil, -- { stand = Vector3, water = Vector3 }
	lastPillarIdx = nil,
	platform = nil,
	disabledObstacles = {},
	antiBounceConns = {},
	cachedCarSpeed = nil,
	cachedCarEngPct = 100,
	cachedCarFuelPct = 100,
}

local SAFEZONE_HUB_POS = Vector3.new(6550.91015625, 638.7188110351562, -341.051025390625)
local SAFEZONE_GARAGE_POS = Vector3.new(6449.4, 635.7, -277.4)
local SAFEZONE_IMPOUND_POS = Vector3.new(6509.1, 635.6, -277.5)
local FISH_STORE_POS = Vector3.new(7122.25, 635.90, -150.45)
local KNOWN_FUEL_POS = {
	Vector3.new(5116.0, 635.5, -2496.5),
	Vector3.new(5143.0, 635.5, -387.0),
}

local function setBridgePillarsCollide(enabled, aroundPos)
	-- Kept as a no-op cleanup hook for bridge fishing mode
	FishState.disabledObstacles = {}
end

local function clearAntiBounceGuard()
	for _, c in ipairs(FishState.antiBounceConns) do
		pcall(function() c:Disconnect() end)
	end
	FishState.antiBounceConns = {}
end

local function destroyFishPlatform()
	clearAntiBounceGuard()
	if FishState.platform then
		pcall(function() FishState.platform:Destroy() end)
		FishState.platform = nil
	end
	local leftover = Workspace:FindFirstChild("DuckX_FishPlatform")
	if leftover then
		pcall(function() leftover:Destroy() end)
	end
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
			local pos = m:GetPivot().Position
			local d = (pos - refPos).Magnitude
			if d < bestDist then
				bestDist = d
				best = m
			end
		end
	end
	return best
end

local cachedFuelStations = nil
local cachedFuelStationsAt = 0

local function findNearestFuelStationPos(refPos)
	local candidates = cachedFuelStations
	if not candidates or (os.clock() - cachedFuelStationsAt) >= 15 then
		candidates = {}
		local oilFolder = Workspace:FindFirstChild("OilSations")
		if oilFolder then
			for _, d in ipairs(oilFolder:GetDescendants()) do
				if d:IsA("BasePart") then
					table.insert(candidates, d.Position)
				end
			end
		end
		for _, name in ipairs({ "SAI_Fuel", "SAI_Fuel • Saimai Central", "SAI_Fuel_FHK" }) do
			local f = Workspace:FindFirstChild(name)
			if f then
				for _, sub in ipairs(f:GetChildren()) do
					if sub:IsA("PVInstance") then
						local p = sub:GetPivot().Position
						if p.Magnitude > 10 then
							table.insert(candidates, p)
						end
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
		if d < bestDist then
			bestDist = d
			best = pos
		end
	end
	return best
end

local walkAndSprintTo

local function moveNearTarget(goalPos, arriveRadius, tpOpts)
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum and hum.Health > 0) then
		return false, "no_char"
	end
	local dXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
	local dY = math.abs(hrp.Position.Y - goalPos.Y)
	if hum.SeatPart == nil and dXZ <= 90 and dY <= 14 and not (tpOpts and tpOpts.forceRagdoll) then
		if dXZ <= (arriveRadius or 4.5) then
			return true
		end
		if walkAndSprintTo and walkAndSprintTo(goalPos, arriveRadius or 3.5) then
			return true
		end
	end
	return SafeTP(goalPos, tpOpts)
end

local function getSpawnerPromptPos(spawnerModel)
	local pp = spawnerModel:FindFirstChildWhichIsA("ProximityPrompt", true)
	if pp and pp.Parent and pp.Parent:IsA("BasePart") then
		return pp.Parent.Position + Vector3.new(0, 3, 0), pp
	end
	return spawnerModel:GetPivot().Position + Vector3.new(0, 3, 0), pp
end

local function closeGarageMenu(gui)
	local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
	if vga and gui then
		pcall(function()
			vga:FireServer("close", nil, nil, gui:GetAttribute("GarageSession"))
		end)
	elseif vga then
		pcall(function() vga:FireServer("close") end)
	end
	if gui and gui.Parent then
		pcall(function() gui:Destroy() end)
	end
end

local function openSpawnerMenu(spawnerModel, guiName)
	local pg = LocalPlayer:FindFirstChild("PlayerGui")
	if not pg then return nil end
	local existing = pg:FindFirstChild(guiName)
	if existing and existing:FindFirstChild("Scrolling", true) then
		return existing
	end
	local pos, pp = getSpawnerPromptPos(spawnerModel)
	if not pp then return nil end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp or (hrp.Position - pos).Magnitude > 8 then
		local okTP = moveNearTarget(pos, 5.5, { requireEnabled = true, arriveRadius = 6 })
		if not okTP or not AutoState.enabled then return nil end
	end
	task.wait(0.15)
	local retryCount = 0
	local function firePrompt()
		retryCount = retryCount + 1
		safeFirePrompt(pp, retryCount > 1)
	end
	firePrompt()
	local deadline = os.clock() + 3.5
	local nextRetry = os.clock() + 0.85
	while os.clock() < deadline and AutoState.enabled and running do
		local gui = pg:FindFirstChild(guiName)
		if gui then
			local scr = gui:FindFirstChild("Scrolling", true)
			if scr then
				task.wait(0.2)
				return gui
			end
		elseif os.clock() >= nextRetry then
			firePrompt()
			nextRetry = os.clock() + 0.85
		end
		task.wait(0.1)
	end
	return pg:FindFirstChild(guiName)
end

local function readSpawnerMenuEntries(gui, spawnerModel, guiName, sourceType)
	local list = {}
	if not gui then return list end
	local scr = gui:FindFirstChild("Scrolling", true)
	if scr then
		for _, card in ipairs(scr:GetChildren()) do
			if card:IsA("Frame") and card:GetAttribute("SpawnId") then
				local sl = card:FindFirstChild("SpeedLbl", true)
				local gl = card:FindFirstChild("GasChip", true) and card:FindFirstChild("GasChip", true):FindFirstChild("Lbl")
				local el = card:FindFirstChild("EngChip", true) and card:FindFirstChild("EngChip", true):FindFirstChild("Lbl")
				local sb = card:FindFirstChild("SpawnButton")
				local speed = parseRichNumber(sl and sl.Text) or 0
				local gas = parseRichNumber(gl and gl.Text) or 100
				local eng = parseRichNumber(el and el.Text) or 100
				local interactable = (sb == nil) or (sb.Interactable ~= false)
				table.insert(list, {
					source = sourceType,
					spawner = spawnerModel,
					guiName = guiName,
					name = card.Name,
					spawnId = card:GetAttribute("SpawnId"),
					speed = speed,
					gas = gas,
					eng = eng,
					interactable = interactable,
				})
			end
		end
	end
	return list
end

local function isVehicleInWater(veh, seat)
	if not (veh and veh.Parent) then return false end
	local s = seat or veh:FindFirstChildWhichIsA("VehicleSeat", true)
	local pos = (s and s.Position) or veh:GetPivot().Position
	if pos.Y < 632.5 then
		return true
	end
	if veh:GetAttribute("SaimaiInWater") == true or veh:GetAttribute("InWater") == true then
		return true
	end
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart == s then
		if ch:GetAttribute("SaimaiInWater") == true or hum:GetState() == Enum.HumanoidStateType.Swimming then
			return true
		end
	end
	local okW, inWaterVoxel = pcall(function()
		local r = Region3.new(pos - Vector3.new(2, 2, 2), pos + Vector3.new(2, 2, 2)):ExpandToGrid(4)
		local mats = Workspace.Terrain:ReadVoxels(r, 4)
		local sx, sy, sz = mats.Size.X, mats.Size.Y, mats.Size.Z
		for x = 1, sx do
			for y = 1, sy do
				for z = 1, sz do
					if mats[x][y][z] == Enum.Material.Water then
						return true
					end
				end
			end
		end
		return false
	end)
	return okW and inWaterVoxel == true
end

local function spawnFromOpenGui(gui, entry, oldVeh)
	if not gui or not entry then
		closeGarageMenu(gui)
		return nil
	end
	local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
	if not vga then
		closeGarageMenu(gui)
		return nil
	end
	local session = gui:GetAttribute("GarageSession")
	pcall(function()
		vga:FireServer("spawn_selected", entry.spawnId, nil, session)
	end)
	task.wait(0.25)
	closeGarageMenu(gui)
	local deadline = os.clock() + 5.0
	local vehName = LocalPlayer.Name .. "sVehicle"
	while os.clock() < deadline and AutoState.enabled and running do
		local veh = Workspace:FindFirstChild(vehName)
		if veh and (veh ~= oldVeh or not isVehicleInWater(veh)) then
			if veh:FindFirstChild("Scripts") and veh:FindFirstChildWhichIsA("VehicleSeat", true) then
				return veh
			end
		end
		task.wait(0.12)
	end
	local finalVeh = Workspace:FindFirstChild(vehName)
	if finalVeh and not isVehicleInWater(finalVeh) then
		return finalVeh
	end
	return nil
end

local function scanSpawnerCatalog(spawnerModel, guiName, sourceType)
	local gui = openSpawnerMenu(spawnerModel, guiName)
	if not gui then return {} end
	local list = readSpawnerMenuEntries(gui, spawnerModel, guiName, sourceType)
	closeGarageMenu(gui)
	task.wait(0.25)
	return list
end

local function spawnSelectedVehicle(entry, oldVeh)
	local gui = openSpawnerMenu(entry.spawner, entry.guiName)
	if not gui then return nil end
	return spawnFromOpenGui(gui, entry, oldVeh)
end

local function getSpawnerMeta(sourceType)
	if sourceType == "impound" then
		return findNearestSpawnerByPrefix("Impound", SAFEZONE_HUB_POS, 250), "Vehicle Impound", "impound", SAFEZONE_IMPOUND_POS
	end
	return findNearestSpawnerByPrefix("Spawner", SAFEZONE_HUB_POS, 250), "Vehicle Spawner", "garage", SAFEZONE_GARAGE_POS
end

local function ensureSpawnerNear(sourceType)
	local sp, gName, src, fallbackPos = getSpawnerMeta(sourceType)
	if sp then
		return sp, gName, src
	end
	-- Target spawner not streamed in yet; move straight to its known coordinates and wait for streaming
	local okTP = moveNearTarget(fallbackPos + Vector3.new(0, 3, 0), 7.5, { requireEnabled = true, arriveRadius = 8 })
	if not okTP or not AutoState.enabled then return nil, gName, src end
	local deadline = os.clock() + 3.0
	while os.clock() < deadline and AutoState.enabled and running do
		sp = getSpawnerMeta(sourceType)
		if sp then return sp, gName, src end
		task.wait(0.15)
	end
	return getSpawnerMeta(sourceType)
end

local function findAndSpawnFastestVehicleOnce(forceRespawn)
	local vehName = LocalPlayer.Name .. "sVehicle"
	local existing = Workspace:FindFirstChild(vehName)
	if existing and not forceRespawn and not isVehicleInWater(existing) then
		return existing, "existing"
	end
	local oldSunkenVeh = (existing and isVehicleInWater(existing)) and existing or nil
	if oldSunkenVeh then
		local ch = LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			hum.Sit = false
			task.wait(0.15)
		end
	end

	local allCars = {}
	local openSource, openGui = nil, nil
	local readOk = false

	-- Scan Garage (Spawner) nearest to SAFEZONE_HUB_POS
	local gsp, ggName, gsrc = ensureSpawnerNear("garage")
	if oldSunkenVeh and Workspace:FindFirstChild(vehName) == oldSunkenVeh then
		local storeNear = findNearestSpawnerByPrefix("Store", SAFEZONE_HUB_POS, 250)
		local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
		if storeNear and vga then
			pcall(function() vga:FireServer("store", storeNear) end)
			task.wait(0.35)
		end
	end
	if gsp then
		local ggui = openSpawnerMenu(gsp, ggName)
		if ggui then
			readOk = true
			for _, e in ipairs(readSpawnerMenuEntries(ggui, gsp, ggName, gsrc)) do
				table.insert(allCars, e)
			end
			openSource = gsrc
			openGui = ggui
		end
	end

	-- Scan Impound nearest to SAFEZONE_HUB_POS
	local isp, igName, isrc = ensureSpawnerNear("impound")
	if isp then
		if openGui then
			closeGarageMenu(openGui)
			openGui = nil
			openSource = nil
			task.wait(0.2)
		end
		local igui = openSpawnerMenu(isp, igName)
		if igui then
			readOk = true
			for _, e in ipairs(readSpawnerMenuEntries(igui, isp, igName, isrc)) do
				table.insert(allCars, e)
			end
			openSource = isrc
			openGui = igui
		end
	end

	table.sort(allCars, function(a, b) return (a.speed or 0) > (b.speed or 0) end)

	local hasAnyInteractable = false
	for _, entry in ipairs(allCars) do
		if not (AutoState.enabled and running) then
			if openGui then closeGarageMenu(openGui) end
			return nil, "disabled"
		end
		if entry.interactable then
			hasAnyInteractable = true
			AutoState.travelInfo = string.format("กำลังพาวรถ %s (%.0f km/h)...", entry.name, entry.speed)
			local veh
			if openGui and openSource == entry.source then
				veh = spawnFromOpenGui(openGui, entry, oldSunkenVeh)
				openGui = nil
			else
				if openGui then
					closeGarageMenu(openGui)
					openGui = nil
					task.wait(0.2)
				end
				veh = spawnSelectedVehicle(entry, oldSunkenVeh)
			end
			if veh then
				FishState.cachedCarSpeed = entry.speed
				FishState.cachedCarEngPct = entry.eng
				FishState.cachedCarFuelPct = entry.gas
				return veh, "spawned"
			end
		end
	end

	if openGui then closeGarageMenu(openGui) end
	if readOk and #allCars == 0 then
		return nil, "no_owned_cars"
	end
	if readOk and not hasAnyInteractable then
		return nil, "no_interactable_cars"
	end
	return nil, "spawn_retry"
end

local function findAndSpawnFastestVehicle(forceRespawn)
	local spawnedVeh = nil
	local okSpawn, _, spawnErr = RetryUntil({
		name = "SpawnVehicle",
		interval = 0.8,
		maxAttempts = 5,
		action = function()
			local v, reason = findAndSpawnFastestVehicleOnce(forceRespawn)
			if v and v.Parent then
				spawnedVeh = v
				return true, v
			end
			return false, reason
		end,
		verify = function(ok, res)
			if ok and typeof(res) == "Instance" and res.Parent then
				return true
			end
			if res == "no_owned_cars" then
				return false, "fatal"
			end
			return false, tostring(res)
		end,
	})
	if okSpawn and spawnedVeh and spawnedVeh.Parent then
		return spawnedVeh, nil
	end
	return nil, tostring(spawnErr or "spawn_failed")
end

local function getVehicleFuelPct(veh, fallback)
	if not veh then return fallback or 100 end
	local fuel = tonumber(veh:GetAttribute("Fuel"))
	local maxFuel = tonumber(veh:GetAttribute("MaxFuel")) or 100
	if fuel then
		return math.clamp(math.floor((fuel / math.max(1, maxFuel)) * 100 + 0.5), 0, 100)
	end
	return fallback or 100
end

local function getVehicleHealthPct(veh, fallback)
	if not veh then return fallback or 100 end
	local hValObj = veh:FindFirstChild("Health", true)
	local hp = (hValObj and hValObj:IsA("ValueBase") and tonumber(hValObj.Value))
		or tonumber(veh:GetAttribute("EngineHealth"))
		or tonumber(veh:GetAttribute("Health"))
	local maxHp = tonumber(veh:GetAttribute("MaxHealth")) or tonumber(veh:GetAttribute("MaxEngineHealth")) or 100
	if hp then
		return math.clamp(math.floor((hp / math.max(1, maxHp)) * 100 + 0.5), 0, 100)
	end
	if veh:GetAttribute("HealthSpeedFactor") == 0 and tonumber(veh:GetAttribute("MaxSpeed")) == 0 then
		return 0
	end
	return fallback or 100
end

local function buyCarRepairKitIfMissing()
	if AutoFarm_Count("CarRepairKit") > 0 then return true end
	local VendingFolder = ReplicatedStorage:FindFirstChild("SaimaiVending")
	local VendingReq = VendingFolder and VendingFolder:FindFirstChild("Request")
	if not VendingReq then
		AutoState.lastError = "ไม่พบ SaimaiVending.Request"
		return false
	end
	local okRetry = RetryUntil({
		name = "BuyRepairKit",
		interval = 0.6,
		maxAttempts = 6,
		action = function()
			if AutoFarm_Count("CarRepairKit") > 0 then
				return true, "owned"
			end
			local okOpen, accountOrErr, balance, receipt = openNearestVending(VendingReq, { requireEnabled = true }, 1200)
			if not okOpen then
				closeVendingUI(VendingReq)
				return false, "open_failed:" .. tostring(accountOrErr)
			end
			if (tonumber(balance) or 0) < 1200 then
				closeVendingUI(VendingReq)
				return false, "insufficient_cash"
			end
			local okBuy, resBuy = vendingBuyCart(VendingReq, { { id = "CarRepairKit", qty = 1 } }, accountOrErr, receipt)
			closeVendingUI(VendingReq)
			task.wait(0.15)
			if (okBuy and type(resBuy) == "table" and resBuy.ok == true) or AutoFarm_Count("CarRepairKit") > 0 then
				return true, "bought"
			end
			return false, tostring(type(resBuy) == "table" and resBuy.msg or resBuy or "buy_failed")
		end,
		verify = function(ok, res)
			if ok or AutoFarm_Count("CarRepairKit") > 0 then
				return true
			end
			if res == "insufficient_cash" then
				return false, "fatal"
			end
			return false, tostring(res)
		end,
	})
	return okRetry or AutoFarm_Count("CarRepairKit") > 0
end

local function findNearestOilStationPart(refPos)
	local oilFolder = Workspace:FindFirstChild("OilSations")
	if not oilFolder then return nil end
	local bestPart, bestDist = nil, math.huge
	for _, d in ipairs(oilFolder:GetDescendants()) do
		if d:IsA("BasePart") then
			local dist = (d.Position - refPos).Magnitude
			if dist < bestDist then
				bestDist = dist
				bestPart = d
			end
		end
	end
	return bestPart
end

local function buyFuelCanAtNearestStation(refPos, targetCount)
	local wantCount = math.max(1, tonumber(targetCount) or 1)
	if AutoFarm_Count("CarFuelCan") >= wantCount then return true end
	local buyRem = ReplicatedStorage:FindFirstChild("SaimaiFuelCanBuy")
	if not buyRem then
		AutoState.lastError = "ไม่พบ SaimaiFuelCanBuy"
		return false
	end

	local fuelPos = findNearestFuelStationPos(refPos)
	AutoState.travelInfo = "กำลังวาปไปซื้อถังน้ำมันที่ปั๊ม..."
	local okTP = SafeTP(fuelPos + Vector3.new(0, 3, 0), { requireEnabled = true, arriveRadius = 8 })
	if not okTP or not (AutoState.enabled and running) then return false end

	-- Wait for OilSations bay part to stream in and snap inside the bay
	local bayPart = findNearestOilStationPart(fuelPos)
	local streamDeadline = os.clock() + 2.5
	while not bayPart and os.clock() < streamDeadline and AutoState.enabled and running do
		task.wait(0.15)
		bayPart = findNearestOilStationPart(fuelPos)
	end
	if bayPart then
		moveNearTarget(bayPart.Position + Vector3.new(0, 2, 0), 3.0, { requireEnabled = true, arriveRadius = 4 })
		task.wait(0.15)
	end

	local maxLimit = AutoFarm_GetLimit("CarFuelCan") or 5
	wantCount = math.min(wantCount, maxLimit)
	local boughtAny = false
	RetryUntil({
		name = "BuyFuelCan",
		interval = 0.5,
		maxAttempts = wantCount + 6,
		action = function()
			if AutoFarm_Count("CarFuelCan") >= wantCount then
				return true, "done"
			end
			local okCall, res = safeInvoke(buyRem, 6, "buy")
			task.wait(0.22)
			if okCall and type(res) == "table" and res.ok == true then
				boughtAny = true
				return AutoFarm_Count("CarFuelCan") >= wantCount, "bought"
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
			if AutoFarm_Count("CarFuelCan") >= wantCount or ok then
				return true
			end
			if type(res) == "string" and res:sub(1, 11) == "fatal_fuel:" then
				return false, "fatal"
			end
			return false, tostring(res)
		end,
	})
	return boughtAny or AutoFarm_Count("CarFuelCan") > 0
end

local function useCarToolOnVehicle(veh, toolId)
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not (ch and hrp and veh and veh.Parent) then return false end
	local beforeCnt = AutoFarm_Count(toolId)
	if beforeCnt < 1 then return false end

	local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
	local carPos = seat and seat.Position or veh:GetPivot().Position
	if (hrp.Position - carPos).Magnitude > 12 then
		local okTP = SafeTP(carPos + Vector3.new(4, 2, 0), { requireEnabled = true, arriveRadius = 6 })
		if not okTP or not (AutoState.enabled and running) then return false end
	end

	local CombatRemote = ReplicatedStorage:FindFirstChild("CombatRemote")
	if CombatRemote and LocalPlayer:GetAttribute("SaimaiWeapon") ~= nil and LocalPlayer:GetAttribute("SaimaiWeapon") ~= "fist" then
		pcall(function() CombatRemote:FireServer("equipWeapon", "fist") end)
		task.wait(0.15)
	end

	local toolRem = ReplicatedStorage:FindFirstChild("SaimaiCarToolRemote")
	if not toolRem then return false end
	pcall(function() toolRem:FireServer("hold", toolId) end)
	local holdDeadline = os.clock() + 1.0
	while os.clock() < holdDeadline and ch:GetAttribute("SaimaiHeldCarTool") ~= toolId and AutoState.enabled and running do
		task.wait(0.05)
	end

	pcall(function() toolRem:FireServer("use", veh) end)
	local waitStart = os.clock()
	while os.clock() - waitStart < 1.5 and ch:GetAttribute("SaimaiRepairEnd") == nil and ch:GetAttribute("SaimaiCarToolWalking") == nil do
		task.wait(0.05)
	end
	local useDeadline = os.clock() + 10.0
	while os.clock() < useDeadline and (ch:GetAttribute("SaimaiRepairEnd") ~= nil or ch:GetAttribute("SaimaiCarToolWalking") ~= nil) and AutoState.enabled and running do
		task.wait(0.15)
	end
	task.wait(0.3)
	return AutoFarm_Count(toolId) < beforeCnt or ch:GetAttribute("SaimaiRepairEnd") == nil
end

local function ensureVehicleReady(veh)
	if not (veh and veh.Parent) then return false end

	if getVehicleHealthPct(veh, FishState.cachedCarEngPct) < 15 then
		for attempt = 1, 5 do
			if not (AutoState.enabled and running) then return false end
			AutoState.travelInfo = string.format("รถใกล้พัง (%d%%) กำลังซื้อกล่องซ่อมและซ่อมรถ...", getVehicleHealthPct(veh, FishState.cachedCarEngPct))
			if not buyCarRepairKitIfMissing() then
				if attempt >= 2 then return false end
				task.wait(0.5)
			else
				if not (veh and veh.Parent) then return false end
				useCarToolOnVehicle(veh, "CarRepairKit")
				if not (veh and veh.Parent) then return false end
				local newHp = getVehicleHealthPct(veh, 100)
				FishState.cachedCarEngPct = newHp
				if newHp >= 80 then
					break
				end
			end
		end
		if getVehicleHealthPct(veh, FishState.cachedCarEngPct) < 15 then
			AutoState.lastError = "ซ่อมรถไม่สำเร็จ"
			return false
		end
	end

	local fuelPct = getVehicleFuelPct(veh, FishState.cachedCarFuelPct)
	if fuelPct < 20 then
		local neededCans = math.max(1, math.ceil((80 - fuelPct) / 40))
		local maxCarry = AutoFarm_GetLimit("CarFuelCan") or 5
		neededCans = math.min(neededCans, maxCarry)
		if AutoFarm_Count("CarFuelCan") < neededCans then
			local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
			buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, neededCans)
			if not (veh and veh.Parent) then return false end
		end

		local tries = 0
		while getVehicleFuelPct(veh, fuelPct) < 80 and tries < 4 and AutoState.enabled and running do
			if not (veh and veh.Parent) then return false end
			tries = tries + 1
			AutoState.travelInfo = string.format("น้ำมันต่ำ (%d%%) กำลังเติมให้ >= 80%%...", getVehicleFuelPct(veh, fuelPct))
			if AutoFarm_Count("CarFuelCan") < 1 then
				local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
				if not buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, 1) then
					break
				end
				if not (veh and veh.Parent) then return false end
			end
			if AutoFarm_Count("CarFuelCan") > 0 then
				local used = useCarToolOnVehicle(veh, "CarFuelCan")
				if used then
					fuelPct = getVehicleFuelPct(veh, math.min(100, fuelPct + 40))
					FishState.cachedCarFuelPct = fuelPct
				end
			else
				break
			end
		end
		if getVehicleFuelPct(veh, fuelPct) < 20 then
			AutoState.lastError = "เติมน้ำมันไม่สำเร็จ"
			return false
		end
	end
	return true
end

local function enterAndLockVehicle(veh)
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local seat = veh and veh:FindFirstChildWhichIsA("VehicleSeat", true)
	if not (ch and hum and hrp and seat) then return nil end

	local function isTrulySeated(curHum)
		return curHum ~= nil
			and curHum.SeatPart == seat
			and seat.Occupant == curHum
			and seat:FindFirstChild("SeatWeld") ~= nil
	end

	local function hasClientControls()
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		if not pg then return false end
		local prefix = veh.Name .. "_"
		for _, gui in ipairs(pg:GetChildren()) do
			if string.sub(gui.Name, 1, #prefix) == prefix and string.sub(gui.Name, -15) == "_ClientControls" then
				if gui:FindFirstChild("Driver") then
					return true
				end
			end
		end
		return false
	end

	-- Wait for vehicle Scripts to finish replicating before attempting entry
	local scriptsDeadline = os.clock() + 2.5
	while os.clock() < scriptsDeadline and veh and veh.Parent and not veh:FindFirstChild("Scripts") and AutoState.enabled and running do
		task.wait(0.08)
	end

	-- Clear any desynced or unmounted-control seat state before entering
	if hum.SeatPart == seat then
		if not isTrulySeated(hum) then
			hum.Sit = false
			task.wait(0.15)
		elseif not hasClientControls() then
			local ctrlWait = os.clock() + 0.8
			while os.clock() < ctrlWait and not hasClientControls() and AutoState.enabled and running do
				task.wait(0.08)
			end
			if not hasClientControls() then
				hum.Sit = false
				task.wait(0.2)
			end
		end
	end

	if not (isTrulySeated(hum) and hasClientControls()) then
		local pp = seat:FindFirstChild("EndorsedVehicleProximityPromptV1", true)
			or seat:FindFirstChildWhichIsA("ProximityPrompt", true)
		local function getDoorPromptPos()
			if pp and pp.Parent then
				if pp.Parent:IsA("Attachment") then
					return pp.Parent.WorldPosition
				elseif pp.Parent:IsA("BasePart") then
					return pp.Parent.Position
				end
			end
			return seat.Position + (-seat.CFrame.RightVector * 4.8)
		end

		for attempt = 1, 6 do
			if not (AutoState.enabled and running and AutoFarm_IsAlive() and veh and veh.Parent and seat and seat.Parent) then
				return nil
			end
			ch = LocalPlayer.Character
			hum = ch and ch:FindFirstChildOfClass("Humanoid")
			hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if not (ch and hum and hrp) then return nil end
			if isTrulySeated(hum) then break end
			if hum.SeatPart ~= nil then
				hum.Sit = false
				task.wait(0.15)
			end

			local promptPos = getDoorPromptPos()
			local distDoor = (hrp.Position - promptPos).Magnitude
			if distDoor > 14 then
				SafeTP(promptPos + Vector3.new(0, 2.0, 0), { requireEnabled = true, arriveRadius = 5 })
				ch = LocalPlayer.Character
				hum = ch and ch:FindFirstChildOfClass("Humanoid")
				hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				if not (ch and hum and hrp) then return nil end
				promptPos = getDoorPromptPos()
				distDoor = (hrp.Position - promptPos).Magnitude
			end

			-- Pop character cleanly out from under/inside the car to the driver door
			local distSeat = (hrp.Position - seat.Position).Magnitude
			if distDoor > 5.2 or distSeat < 3.0 or hrp.Position.Y < (seat.Position.Y + 0.2) then
				local doorCF = CFrame.new(promptPos + Vector3.new(0, 2.0, 0))
				ch:PivotTo(doorCF)
				zeroVelocity(ch, hrp)
				task.wait(0.18)
			end

			-- Ensure car is unlocked (pp.Enabled stays true even when Lock == true; Cooldown=2, MaxDist=30)
			if veh:GetAttribute("Lock") == true then
				local vlock = ReplicatedStorage:FindFirstChild("Vehicle_LockV2")
				local rem = vlock and vlock:FindFirstChild("RemoteEvent")
				if rem then
					local unlockDeadline = os.clock() + 2.4
					local lastFire = 0
					while os.clock() < unlockDeadline and veh:GetAttribute("Lock") == true and AutoState.enabled and running do
						if (os.clock() - lastFire) >= 0.45 then
							lastFire = os.clock()
							pcall(function() rem:FireServer(LocalPlayer.Name) end)
						end
						task.wait(0.08)
					end
				end
			end

			if pp then
				local enDeadline = os.clock() + 0.6
				while os.clock() < enDeadline and not pp.Enabled and AutoState.enabled and running do
					task.wait(0.06)
				end
				safeFirePrompt(pp, true)
			end

			local deadline = os.clock() + 1.4
			while os.clock() < deadline and not isTrulySeated(hum) and AutoState.enabled and running do
				task.wait(0.08)
			end
			if isTrulySeated(hum) then
				-- Verify HyperDriver _ClientControls mounted (otherwise we got the bugged raw/old-gen VehicleSeat)
				local ctrlDeadline = os.clock() + 1.8
				while os.clock() < ctrlDeadline and not hasClientControls() and isTrulySeated(hum) and AutoState.enabled and running do
					task.wait(0.08)
				end
				if hasClientControls() then
					break
				end
				-- Eject from bugged unmounted seat and retry prompt entry
				hum.Sit = false
				task.wait(0.25)
			end
			task.wait(0.2)
		end
	end

	if not (isTrulySeated(hum) and hasClientControls()) then return nil end

	-- Wait for HyperDriver & engine startup so key inputs register immediately
	task.wait(0.35)
	local engDeadline = os.clock() + 1.5
	while os.clock() < engDeadline and veh:GetAttribute("EngineStarting") == true do
		task.wait(0.1)
	end

	if veh:GetAttribute("Lock") ~= true then
		local vlock = ReplicatedStorage:FindFirstChild("Vehicle_LockV2")
		local rem = vlock and vlock:FindFirstChild("RemoteEvent")
		if rem then
			for _ = 1, 3 do
				if veh:GetAttribute("Lock") == true then break end
				pcall(function() rem:FireServer(LocalPlayer.Name) end)
				task.wait(0.18)
			end
		end
	end
	return seat
end

local function releaseAllBackgroundInputs()
	local carEv = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
	if carEv and carEv:IsA("BindableEvent") then
		for _, act in ipairs({ "Car_Gas", "Car_Brake", "Car_Left", "Car_Right" }) do
			pcall(function() carEv:Fire(act, false) end)
		end
	end
	local mobEv = LocalPlayer:FindFirstChild("SaimaiMobileInput")
	if mobEv and mobEv:IsA("BindableEvent") then
		pcall(function() mobEv:Fire("macroUp", { id = "duckx_walk_sprint" }) end)
	end
	pcall(function() RunService:UnbindFromRenderStep("DuckX_WalkAnim") end)
	pcall(function()
		local pm = LocalPlayer:FindFirstChild("PlayerScripts") and LocalPlayer.PlayerScripts:FindFirstChild("PlayerModule")
		if pm then
			require(pm):GetControls():Enable()
		end
	end)
end

local function clearVehicleNoclip()
	if FishState.noclipParts then
		for p in pairs(FishState.noclipParts) do
			if p and p.Parent then
				pcall(function() p.CanCollide = true end)
			end
		end
		FishState.noclipParts = {}
	end
	if FishState.vehBodyNoclip then
		for p in pairs(FishState.vehBodyNoclip) do
			if p and p.Parent then
				pcall(function() p.CanCollide = true end)
			end
		end
		FishState.vehBodyNoclip = {}
	end
end

local vehicleNoclipOv = OverlapParams.new()
vehicleNoclipOv.FilterType = Enum.RaycastFilterType.Exclude
local lastEntityNoclipAt = 0

local function stepVehicleNoclip(veh, seat)
	FishState.noclipParts = FishState.noclipParts or {}
	FishState.vehBodyNoclip = FishState.vehBodyNoclip or {}
	local noclip = FishState.noclipParts
	local bodyNoclip = FishState.vehBodyNoclip
	local seatY = seat.Position.Y
	local nowClk = os.clock()

	-- Keep vehicle body/chassis/bumpers non-colliding while keeping wheels solid on road
	if veh and veh.Parent then
		for _, d in ipairs(veh:GetDescendants()) do
			if d:IsA("BasePart") and d ~= seat and d.CanCollide then
				local lname = d.Name:lower()
				local isWheel = lname:find("wheel") or lname:find("tire") or lname:find("rim") or (d:FindFirstAncestor("Wheels") ~= nil)
				if not isWheel then
					pcall(function() d.CanCollide = false end)
					bodyNoclip[d] = true
				end
			end
		end
	end

	-- Other players' characters & other vehicles (throttled to 0.45s to avoid per-frame GetDescendants spikes)
	if (nowClk - lastEntityNoclipAt) >= 0.45 then
		lastEntityNoclipAt = nowClk
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= LocalPlayer and plr.Character then
				for _, d in ipairs(plr.Character:GetDescendants()) do
					if d:IsA("BasePart") and d.CanCollide and not noclip[d] then
						pcall(function() d.CanCollide = false end)
						noclip[d] = true
					end
				end
			end
		end
		for _, obj in ipairs(Workspace:GetChildren()) do
			if obj ~= veh and obj:IsA("Model") and obj.Name:sub(-8) == "sVehicle" then
				for _, d in ipairs(obj:GetDescendants()) do
					if d:IsA("BasePart") and d.CanCollide and not noclip[d] then
						pcall(function() d.CanCollide = false end)
						noclip[d] = true
					end
				end
			end
		end
	end

	-- Nearby world obstacles above road/wheel surface (scan around car + ahead at high speed)
	local filter = { veh }
	if LocalPlayer.Character then table.insert(filter, LocalPlayer.Character) end
	vehicleNoclipOv.FilterDescendantsInstances = filter
	local spd = Vector3.new(seat.AssemblyLinearVelocity.X, 0, seat.AssemblyLinearVelocity.Z).Magnitude
	local fwdXZ = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
	local scanCenters = { seat.Position }
	if spd > 12 and fwdXZ.Magnitude > 0.05 then
		table.insert(scanCenters, seat.Position + fwdXZ.Unit * math.clamp(spd * 0.25, 10, 32))
	end
	for _, center in ipairs(scanCenters) do
		for _, p in ipairs(Workspace:GetPartBoundsInRadius(center, 42, vehicleNoclipOv)) do
			if p:IsA("BasePart") and p.CanCollide and p.Name ~= "Terrain" then
				local topY = p.Position.Y + p.Size.Y * 0.5
				-- Only treat surfaces wide in BOTH X and Z as roads; fences/barriers/walls get noclipped
				local isFlatRoad = (p.Size.Y <= 4.5) and (math.min(p.Size.X, p.Size.Z) >= 10) and (p.Position.Y <= seatY + 0.4)
				if topY > (seatY - 0.6) and not isFlatRoad then
					pcall(function() p.CanCollide = false end)
					noclip[p] = true
				end
			end
		end
	end
end

local function driveVehicleWithGpsTo(veh, seat, targetPos, stopRadius, storeModel)
	local PathfindingService = game:GetService("PathfindingService")
	local carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction") or LocalPlayer:WaitForChild("SaimaiCarMobileAction", 2)
	local actionMap = {
		W = "Car_Gas",
		S = "Car_Brake",
		A = "Car_Left",
		D = "Car_Right",
	}
	local keyState = { W = false, S = false, A = false, D = false }
	local function fireDriveAction(k, down)
		if not (carMobileAction and carMobileAction.Parent) then
			carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
		end
		if carMobileAction and carMobileAction:IsA("BindableEvent") then
			pcall(function()
				carMobileAction:Fire(actionMap[k], down == true)
			end)
			return true
		end
		return false
	end
	local function setDriveKeys(w, s, a, d)
		local desired = { W = w == true, S = s == true, A = a == true, D = d == true }
		for k, v in pairs(desired) do
			if keyState[k] ~= v then
				keyState[k] = v
				fireDriveAction(k, v)
			end
		end
		if seat and seat.Parent and (not (carMobileAction and carMobileAction:IsA("BindableEvent")) or seat.AssemblyLinearVelocity.Magnitude < 5.0) then
			seat.Throttle = (desired.W and 1 or 0) - (desired.S and 1 or 0)
			seat.Steer = (desired.D and 1 or 0) - (desired.A and 1 or 0)
		end
	end

	-- Lightweight shared RaycastParams for real-time road/water checks
	local roadRayParams = RaycastParams.new()
	roadRayParams.FilterType = Enum.RaycastFilterType.Exclude
	roadRayParams.RespectCanCollide = true
	roadRayParams.IgnoreWater = false
	local function refreshRoadFilter()
		local ex = {}
		if veh and veh.Parent then table.insert(ex, veh) end
		if LocalPlayer.Character then table.insert(ex, LocalPlayer.Character) end
		roadRayParams.FilterDescendantsInstances = ex
	end
	refreshRoadFilter()

	local routePoints = {}
	local wpIdx = 1
	local lastRouteAt = 0

	local gpsRouteMod = nil
	do
		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local mod = shared and shared:FindFirstChild("GpsRoute")
		if mod and mod:IsA("ModuleScript") then
			local okMod, reqMod = pcall(require, mod)
			if okMod and type(reqMod) == "table" and type(reqMod.path3) == "function" then
				gpsRouteMod = reqMod
			end
		end
	end

	local function buildRealtimeRoute(fromPos, goalPos)
		lastRouteAt = os.clock()
		local pts = {}

		-- 1) Primary: Follow the game's built-in GPS route (SaimaiWaypointX/Z + ReplicatedStorage.Shared.GpsRoute)
		if gpsRouteMod then
			local _, prevVer = pcall(gpsRouteMod.path3)
			local prevVerNum = (type(prevVer) == "number") and prevVer or -1
			pcall(function()
				LocalPlayer:SetAttribute("SaimaiWaypointX", goalPos.X)
				LocalPlayer:SetAttribute("SaimaiWaypointZ", goalPos.Z)
			end)
			local waitEnd = os.clock() + 0.55
			local gpsPath = nil
			repeat
				local okP, p3, curVer = pcall(gpsRouteMod.path3)
				if okP and type(p3) == "table" and #p3 >= 2 then
					local lastPt = p3[#p3]
					local endDist = (Vector2.new(lastPt.X - goalPos.X, lastPt.Z - goalPos.Z)).Magnitude
					if endDist <= 280 and (curVer ~= prevVerNum or os.clock() >= waitEnd - 0.15) then
						gpsPath = p3
						break
					end
				end
				task.wait(0.05)
			until os.clock() >= waitEnd

			if gpsPath and #gpsPath >= 2 then
				local startIdx = 1
				local bestD = math.huge
				for idx = 1, #gpsPath do
					local d = (Vector2.new(gpsPath[idx].X - fromPos.X, gpsPath[idx].Z - fromPos.Z)).Magnitude
					if d < bestD then
						bestD = d
						startIdx = idx
					end
				end
				if bestD <= 95 then
					for idx = math.min(#gpsPath, startIdx + 1), #gpsPath do
						table.insert(pts, gpsPath[idx])
					end
				end
			end
		end

		-- 2) Fallback: PathfindingService if game GPS is not ready or returned no path
		if #pts == 0 then
			for _, radius in ipairs({ 4.5, 3.0, 2.0 }) do
				local path = PathfindingService:CreatePath({
					AgentRadius = radius,
					AgentHeight = 5.0,
					AgentCanJump = true,
					AgentCanClimb = false,
					WaypointSpacing = 14,
					Costs = { Water = math.huge },
				})
				local ok = pcall(function()
					path:ComputeAsync(fromPos, goalPos)
				end)
				if ok and path.Status == Enum.PathStatus.Success then
					local wps = path:GetWaypoints()
					if #wps >= 2 then
						for idx = 2, #wps do
							table.insert(pts, wps[idx].Position)
						end
						break
					end
				end
			end
		end

		if #pts == 0 or (Vector2.new(pts[#pts].X - goalPos.X, pts[#pts].Z - goalPos.Z)).Magnitude > 3 then
			table.insert(pts, goalPos)
		else
			pts[#pts] = goalPos
		end
		routePoints = pts
		wpIdx = 1
	end

	local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
	local vehName = LocalPlayer.Name .. "sVehicle"
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local stuckSince = nil
	local stuckCount = 0
	local lastPulseAt = 0
	local lastStoreTryAt = 0
	local lastNoclipAt = 0
	local lastHazardAt = 0
	local hazardSteer = 0
	local minDistSeen = math.huge
	local fellInWater = false
	local estBrakeDecel = 85
	local prevHorizSpeed = 0
	local prevLoopClk = os.clock()
	local deadline = os.clock() + 90

	-- Reset HyperDriver mobile input state and wait for engine startup before driving
	for _, k in ipairs({ "W", "S", "A", "D" }) do
		fireDriveAction(k, false)
	end
	local engWait = os.clock() + 1.5
	while os.clock() < engWait and veh and veh.Parent and veh:GetAttribute("EngineStarting") == true and AutoState.enabled and running do
		task.wait(0.05)
	end
	if not (carMobileAction and carMobileAction:IsA("BindableEvent")) then
		carMobileAction = LocalPlayer:FindFirstChild("SaimaiCarMobileAction")
	end
	stepVehicleNoclip(veh, seat)
	buildRealtimeRoute(seat.Position, targetPos)

	while AutoState.enabled and running and AutoFarm_IsAlive() and hum and hum.SeatPart == seat and Workspace:FindFirstChild(vehName) and os.clock() < deadline do
		if isVehicleInWater(veh, seat) then
			fellInWater = true
			break
		end
		local nowClk = os.clock()
		local dt = math.clamp(nowClk - prevLoopClk, 0.005, 0.15)
		prevLoopClk = nowClk

		if (nowClk - lastNoclipAt) >= 0.05 then
			lastNoclipAt = nowClk
			stepVehicleNoclip(veh, seat)
		end
		local pos = seat.Position
		-- Resolve Store4 exact InteractionPart position as soon as it streams in
		if not (storeModel and storeModel.Parent) then
			storeModel = findNearestSpawnerByPrefix("Store", targetPos, 250)
			if storeModel then
				local ip = storeModel:FindFirstChild("InteractionPart")
				targetPos = ip and ip.Position or storeModel:GetPivot().Position
				if #routePoints > 0 then
					routePoints[#routePoints] = targetPos
				end
			end
		end

		local toGoalVec = Vector3.new(targetPos.X - pos.X, 0, targetPos.Z - pos.Z)
		local distXZ = toGoalVec.Magnitude
		if distXZ < minDistSeen then
			minDistSeen = distXZ
		end
		AutoState.travelInfo = string.format("กำลังขับรถไปจุดเก็บรถ (%.0f studs)", distXZ)

		-- Fire store immediately once inside Store4 range (fast 0.10s cadence)
		if storeModel and distXZ <= 15.5 and (nowClk - lastStoreTryAt) >= 0.10 then
			lastStoreTryAt = nowClk
			if vga then
				pcall(function() vga:FireServer("store", storeModel) end)
			end
		end

		local horizVel = Vector3.new(seat.AssemblyLinearVelocity.X, 0, seat.AssemblyLinearVelocity.Z)
		local speed = horizVel.Magnitude
		local toGoalUnit = (distXZ > 0.05) and (toGoalVec / distXZ) or Vector3.new(0, 0, 1)
		local vTowards = horizVel:Dot(toGoalUnit)

		-- Measure real-time braking deceleration while braking so stop-distance adapts per car
		if keyState.S and prevHorizSpeed > 15 and speed < prevHorizSpeed then
			local instDecel = (prevHorizSpeed - speed) / dt
			if instDecel > 12 and instDecel < 260 then
				estBrakeDecel = math.clamp(estBrakeDecel * 0.72 + instDecel * 0.28, 45, 165)
			end
		end
		prevHorizSpeed = speed

		if distXZ <= stopRadius then
			break
		end

		-- Exact kinematic braking distance: keep full speed until the calculated brake point
		local effectiveV = math.max(0, vTowards)
		local brakeTriggerDist = (effectiveV * effectiveV) / (2 * estBrakeDecel) + effectiveV * 0.09 + 7.5
		local inBrakeZone = (distXZ <= brakeTriggerDist) or (distXZ <= 18)

		if inBrakeZone then
			local remainToPark = math.max(0, distXZ - 3.0)
			local vTarget = math.clamp(math.sqrt(2 * (estBrakeDecel * 0.88) * remainToPark), 10, 145)
			-- Prevent overshoot on supercars with weak wheel brakes inside 45 studs
			if distXZ <= 45 and effectiveV > (vTarget + 8) then
				local capped = vTarget + (effectiveV - vTarget) * 0.62
				if speed > 0.5 then
					local clampedVel = horizVel.Unit * math.min(speed, capped)
					seat.AssemblyLinearVelocity = Vector3.new(clampedVel.X, seat.AssemblyLinearVelocity.Y, clampedVel.Z)
					horizVel = Vector3.new(clampedVel.X, 0, clampedVel.Z)
					speed = horizVel.Magnitude
					vTowards = horizVel:Dot(toGoalUnit)
					effectiveV = math.max(0, vTowards)
				end
			end
		end

		-- Overshoot guard: if we passed target within 35 studs and are moving away, stop cleanly
		if minDistSeen < 35 and distXZ > (minDistSeen + 3.5) and speed > 4 then
			setDriveKeys(false, false, false, false)
			seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
			seat.AssemblyAngularVelocity = Vector3.zero
			minDistSeen = (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude
		end

		-- Real-time route tracking & automatic off-route recomputation (throttled)
		local nextWp = targetPos
		local turnBrake = false
		if distXZ > 65 and #routePoints > 0 then
			while wpIdx < #routePoints do
				local curWp = routePoints[wpIdx]
				local nxtWp = routePoints[wpIdx + 1]
				local dWp = (Vector2.new(curWp.X - pos.X, curWp.Z - pos.Z)).Magnitude
				if dWp <= 22 then
					wpIdx = wpIdx + 1
				elseif nxtWp then
					local seg = Vector2.new(nxtWp.X - curWp.X, nxtWp.Z - curWp.Z)
					local past = Vector2.new(pos.X - curWp.X, pos.Z - curWp.Z)
					if seg.Magnitude > 1 and seg.Unit:Dot(past) > 4 then
						wpIdx = wpIdx + 1
					else
						break
					end
				else
					break
				end
			end

			local activeWp = routePoints[wpIdx]
			local distToActive = activeWp and (Vector2.new(activeWp.X - pos.X, activeWp.Z - pos.Z)).Magnitude or 0
			if distToActive > 95 and wpIdx < #routePoints and (nowClk - lastRouteAt) >= 2.0 then
				refreshRoadFilter()
				buildRealtimeRoute(pos, targetPos)
				activeWp = routePoints[wpIdx]
			end

			local lookahead = math.clamp(speed * 0.35, 16, 42)
			local wpIdxChosen = #routePoints
			for j = wpIdx, #routePoints do
				local wp = routePoints[j]
				if (Vector2.new(wp.X - pos.X, wp.Z - pos.Z)).Magnitude >= lookahead then
					nextWp = wp
					wpIdxChosen = j
					break
				end
			end
			if wpIdxChosen < #routePoints and speed > 55 then
				local wpA = routePoints[wpIdxChosen]
				local wpB = routePoints[math.min(#routePoints, wpIdxChosen + 1)]
				local seg1 = Vector2.new(wpA.X - pos.X, wpA.Z - pos.Z)
				local seg2 = Vector2.new(wpB.X - wpA.X, wpB.Z - wpA.Z)
				if seg1.Magnitude > 1 and seg2.Magnitude > 1 and seg1.Unit:Dot(seg2.Unit) < 0.75 then
					turnBrake = true
				end
			end
		end

		-- Lightweight real-time water/drop + forward wall/obstacle hazard probe (12 Hz)
		if distXZ > 30 and speed > 6 and (nowClk - lastHazardAt) >= 0.08 then
			lastHazardAt = nowClk
			hazardSteer = 0
			local fwdXZ = Vector3.new(seat.CFrame.LookVector.X, 0, seat.CFrame.LookVector.Z)
			if fwdXZ.Magnitude > 0.05 then
				local fUnit = fwdXZ.Unit
				local leftDir = (fUnit * math.cos(0.48) + Vector3.new(fUnit.Z, 0, -fUnit.X) * math.sin(0.48)).Unit
				local rightDir = (fUnit * math.cos(-0.48) + Vector3.new(fUnit.Z, 0, -fUnit.X) * math.sin(-0.48)).Unit

				-- Forward wall/Terrain obstacle check at bumper height
				local wallProbe = math.clamp(speed * 0.42, 14, 38)
				local eyePos = pos + Vector3.new(0, 1.5, 0)
				local wCenter = Workspace:Raycast(eyePos, fUnit * wallProbe, roadRayParams)
				if wCenter then
					local wLeft = Workspace:Raycast(eyePos, leftDir * (wallProbe + 6), roadRayParams)
					local wRight = Workspace:Raycast(eyePos, rightDir * (wallProbe + 6), roadRayParams)
					local dL = wLeft and wLeft.Distance or (wallProbe + 6)
					local dR = wRight and wRight.Distance or (wallProbe + 6)
					if dL > dR + 2 then
						hazardSteer = -1
					elseif dR > dL + 2 then
						hazardSteer = 1
					end
					if wCenter.Distance < 14 then
						turnBrake = true
					end
				elseif distXZ > 45 and speed > 8 then
					-- Water/drop-off probe
					local probeDist = math.clamp(speed * 0.45, 14, 32)
					local gAhead = Workspace:Raycast(pos + fUnit * probeDist + Vector3.new(0, 6, 0), Vector3.new(0, -22, 0), roadRayParams)
					if not gAhead or gAhead.Material == Enum.Material.Water or gAhead.Position.Y < (pos.Y - 8) then
						local gLeft = Workspace:Raycast(pos + leftDir * probeDist + Vector3.new(0, 6, 0), Vector3.new(0, -22, 0), roadRayParams)
						local gRight = Workspace:Raycast(pos + rightDir * probeDist + Vector3.new(0, 6, 0), Vector3.new(0, -22, 0), roadRayParams)
						local leftOk = gLeft and gLeft.Material ~= Enum.Material.Water and gLeft.Position.Y >= (pos.Y - 8)
						local rightOk = gRight and gRight.Material ~= Enum.Material.Water and gRight.Position.Y >= (pos.Y - 8)
						if leftOk and not rightOk then
							hazardSteer = -1
						elseif rightOk and not leftOk then
							hazardSteer = 1
						end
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
				local steerDeadzone = (distXZ <= 55) and 0.035 or 0.055
				if dotFwd < -0.25 then
					s = true
					if dotRight > 0.08 then
						a = true
					elseif dotRight < -0.08 then
						d = true
					end
				else
					-- Full-throttle until calculated brakeTriggerDist, then closed-loop braking to park squarely
					if inBrakeZone then
						local remainToPark = math.max(0, distXZ - 3.0)
						local vTarget = math.clamp(math.sqrt(2 * (estBrakeDecel * 0.88) * remainToPark), 10, 145)
						if effectiveV > (vTarget + 3.0) then
							s = true
						elseif effectiveV < (vTarget - 5.0) and distXZ > stopRadius then
							w = true
						end
					else
						local hardTurnBrake = turnBrake and speed > 72
						local sharpTurnSlow = turnBrake or (math.abs(dotRight) > 0.68 and speed > 64)
						if hardTurnBrake then
							s = true
						else
							w = not sharpTurnSlow
						end
					end
					if hazardSteer ~= 0 then
						a = (hazardSteer < 0)
						d = (hazardSteer > 0)
					elseif dotRight > steerDeadzone then
						d = true
					elseif dotRight < -steerDeadzone then
						a = true
					end
				end
			end
		end
		setDriveKeys(w, s, a, d)

		if speed < 6.0 and (w or s) and (nowClk - (lastPulseAt or 0)) > 0.40 then
			lastPulseAt = nowClk
			if w then
				fireDriveAction("W", false)
				task.wait(0.02)
				fireDriveAction("W", true)
			elseif s then
				fireDriveAction("S", false)
				task.wait(0.02)
				fireDriveAction("S", true)
			end
		end

		if seat.AssemblyLinearVelocity.Magnitude < 2.5 then
			if not stuckSince then
				stuckSince = nowClk
			elseif nowClk - stuckSince > 1.1 then
				stuckCount = stuckCount + 1
				stepVehicleNoclip(veh, seat)
				local unstickForward = keyState.S and not keyState.W
				setDriveKeys(unstickForward, not unstickForward, not keyState.A, keyState.A)
				task.wait(0.55)
				if stuckCount >= 2 and seat and seat.Parent then
					local wpVec = Vector3.new(nextWp.X - seat.Position.X, 0, nextWp.Z - seat.Position.Z)
					local wpDir = (wpVec.Magnitude > 0.5) and wpVec.Unit or seat.CFrame.LookVector
					seat.AssemblyLinearVelocity = wpDir * 24 + Vector3.new(0, 6, 0)
					stuckCount = 0
				end
				stuckSince = nil
				if distXZ > 65 and (os.clock() - lastRouteAt) >= 1.5 then
					refreshRoadFilter()
					buildRealtimeRoute(seat.Position, targetPos)
				end
			end
		else
			stuckSince = nil
			if speed >= 6.0 then
				stuckCount = 0
			end
		end

		RunService.Heartbeat:Wait()
	end

	-- Dead-stop on arrival and store immediately so we can walk straight to fishing
	if seat and seat.Parent then
		seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
		seat.AssemblyAngularVelocity = Vector3.zero
	end
	setDriveKeys(false, false, false, false)
	clearVehicleNoclip()

	if fellInWater then
		if hum and hum.SeatPart then
			hum.Sit = false
		end
		return false, "IN_WATER"
	end
	if not Workspace:FindFirstChild(vehName) then
		if minDistSeen <= 22 then
			return true, "STORED"
		end
		return false, "CAR_LOST"
	end

	local arrivalDist = (seat and seat.Parent) and (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude or math.huge
	if storeModel and arrivalDist <= 16 and vga then
		pcall(function() vga:FireServer("store", storeModel) end)
		local fastWait = os.clock() + 0.45
		while os.clock() < fastWait and Workspace:FindFirstChild(vehName) do
			RunService.Heartbeat:Wait()
		end
		if not Workspace:FindFirstChild(vehName) then
			return true, "STORED"
		end
	end

	if minDistSeen <= 20 and hum and hum.SeatPart ~= seat then
		local storeWait = os.clock() + 0.35
		while os.clock() < storeWait and Workspace:FindFirstChild(vehName) do
			RunService.Heartbeat:Wait()
		end
		if not Workspace:FindFirstChild(vehName) then
			return true, "STORED"
		end
	end
	local finalDist = (seat and seat.Parent) and (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude or math.huge
	if finalDist <= math.max(stopRadius + 4, 17) then
		return true, "ARRIVED"
	end
	return false, "FAILED"
end

local function storeVehicleAtNearestStore(storeModel, veh, seat, storePos)
	local vehName = LocalPlayer.Name .. "sVehicle"
	if not Workspace:FindFirstChild(vehName) then return true end

	local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
	local targetPos = storePos or (storeModel and ((storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position) or storeModel:GetPivot().Position)) or FISH_STORE_POS
	if not (storeModel and storeModel.Parent) then
		storeModel = findNearestSpawnerByPrefix("Store", targetPos, 250)
	end
	if not storeModel then return false end

	for attempt = 1, 6 do
		if not (AutoState.enabled and running and AutoFarm_IsAlive()) then break end
		local curVeh = Workspace:FindFirstChild(vehName)
		if not curVeh then return true end

		local curSeat = seat
		if not (curSeat and curSeat.Parent) then
			curSeat = curVeh:FindFirstChildWhichIsA("VehicleSeat", true)
		end
		if isVehicleInWater(curVeh, curSeat) then
			local ch = LocalPlayer.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum and hum.SeatPart then hum.Sit = false end
			return false, "IN_WATER"
		end
		if curSeat then
			local ch = LocalPlayer.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			if hum and hum.SeatPart ~= curSeat then
				enterAndLockVehicle(curVeh)
			end
			local distXZ = (Vector2.new(curSeat.Position.X - targetPos.X, curSeat.Position.Z - targetPos.Z)).Magnitude
			if distXZ > 15.5 then
				AutoState.travelInfo = string.format("เลยจุดเก็บรถ (%.0f studs) กำลังถอย/ขับกลับไปเก็บ (รอบ %d/6)...", distXZ, attempt)
				local okDrv, drvReason = driveVehicleWithGpsTo(Workspace:FindFirstChild(vehName), curSeat, targetPos, 11.5, storeModel)
				if not okDrv and drvReason == "IN_WATER" then
					return false, "IN_WATER"
				end
			end
		end

		if not Workspace:FindFirstChild(vehName) then return true end
		if vga then
			pcall(function()
				vga:FireServer("store", storeModel)
			end)
		end
		local deadline = os.clock() + 0.85
		while os.clock() < deadline and Workspace:FindFirstChild(vehName) do
			RunService.Heartbeat:Wait()
		end
		if not Workspace:FindFirstChild(vehName) then
			break
		end
		task.wait(0.08)
	end

	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		hum.Sit = false
		task.wait(0.15)
	end
	return Workspace:FindFirstChild(vehName) == nil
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

	local cardinalDirs = {
		Vector3.new(1, 0, 0),
		Vector3.new(-1, 0, 0),
		Vector3.new(0, 0, 1),
		Vector3.new(0, 0, -1),
	}

	-- Scan for true bridge-edge spots (1.5 - 4.0 studs from the drop-off into water)
	local function scanBox(xMin, xMax, zMin, zMax, step, playerDist)
		local found = {}
		for x = xMin, xMax, step do
			for z = zMin, zMax, step do
				local probe = Vector3.new(x, 650, z)
				local hit = Workspace:Raycast(probe, Vector3.new(0, -25, 0), rpGround)
				if hit and hit.Normal.Y > 0.7 and hit.Position.Y >= 633.0 and hit.Position.Y <= 640.5 then
					local stand = hit.Position + Vector3.new(0, 3.0, 0)
					if (not RPSet2Config or RPSet2Config.inFishingZone(stand)) and not isSpotCrowded(stand, playerDist) then
						local bestEdgeDist = nil
						local bestWaterPos = nil
						for _, dir in ipairs(cardinalDirs) do
							-- Ensure 1.5 studs inward is still solid deck so we don't fall off
							local deckIn = Workspace:Raycast(stand - dir * 1.5 + Vector3.new(0, 3, 0), Vector3.new(0, -8, 0), rpGround)
							if deckIn and math.abs(deckIn.Position.Y - hit.Position.Y) <= 1.5 then
								-- Check if the bridge deck drops off within 2.0 - 4.0 studs in `dir`
								local edgeDist = nil
								for _, ed in ipairs({ 2.0, 3.0, 4.0 }) do
									local deckOut = Workspace:Raycast(stand + dir * ed + Vector3.new(0, 3, 0), Vector3.new(0, -10, 0), rpGround)
									if not deckOut or deckOut.Position.Y < hit.Position.Y - 2.0 then
										edgeDist = ed
										break
									end
								end
								if edgeDist then
									-- Verify there is open water 6 - 14 studs out in `dir`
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
							table.insert(found, { stand = stand, water = bestWaterPos, edgeDist = bestEdgeDist })
						end
					end
				end
			end
		end
		return found
	end

	local candidates = scanBox(7266, 7296, -162, -59, 2.0, 8.0)
	if #candidates == 0 then
		candidates = scanBox(7266, 7316, -162, -59, 2.0, 6.0)
	end
	if #candidates == 0 then
		candidates = scanBox(7266, 7316, -162, -59, 2.0, 4.0)
	end
	if #candidates == 0 then
		local fz = Workspace:FindFirstChild("SaimaiFishingZone")
		local center = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7244.16, 621.58, -129.88)
		candidates = scanBox(center.X - 65, center.X + 65, center.Z - 45, center.Z + 45, 3.0, 6.0)
	end

	if #candidates == 0 then
		return Vector3.new(7278.0, 636.7, -157.5), Vector3.new(7278.0, 636.7, -166.0)
	end

	table.sort(candidates, function(a, b)
		if a.edgeDist ~= b.edgeDist then
			return a.edgeDist < b.edgeDist
		end
		return (a.stand - fromPos).Magnitude < (b.stand - fromPos).Magnitude
	end)
	return candidates[1].stand, candidates[1].water
end

walkAndSprintTo = function(targetPos, arriveRadius)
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
			local needRefresh = force or (shifting and lostSprint and (os.clock() - lastSprintSyncAt) > 0.35)
			if not shifting or needRefresh then
				shifting = true
				lastSprintSyncAt = os.clock()
				fireSprintMacro(true)
			end
		else
			if shifting or force then
				shifting = false
				fireSprintMacro(false)
			end
		end
	end

	local prevAutoRotate = hum.AutoRotate
	hum.AutoRotate = true
	local radius = arriveRadius or 2.5
	local PathfindingService = game:GetService("PathfindingService")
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
			if p ~= LocalPlayer and p.Character then
				table.insert(ex, p.Character)
			end
		end
		obsParams.FilterDescendantsInstances = ex
		groundParams.FilterDescendantsInstances = ex
	end
	refreshLosFilter()

	local waypoints = {}
	local wpIdx = 1
	local function computeWaypoints()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2.6,
			AgentHeight = 5.5,
			AgentCanJump = true,
			AgentCanClimb = false,
			WaypointSpacing = 6,
		})
		local ok = pcall(function()
			path:ComputeAsync(hrp.Position, targetPos)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local list = path:GetWaypoints()
			if #list >= 2 then
				waypoints = list
				wpIdx = 2
				return true
			end
		end
		waypoints = { { Position = targetPos, Action = Enum.PathWaypointAction.Walk } }
		wpIdx = 1
		return false
	end

	local function rotateXZ(v, deg)
		local rad = math.rad(deg)
		local c, s = math.cos(rad), math.sin(rad)
		return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
	end

	local function isHeadingClear(curPos, dir, probeDist, checkDrop)
		local waistOrig = Vector3.new(curPos.X, curPos.Y - 0.35, curPos.Z)
		local hitWaist = Workspace:Spherecast(waistOrig, 1.25, dir * probeDist, obsParams)
		if hitWaist then
			return false, hitWaist
		end
		local kneeOrig = Vector3.new(curPos.X, curPos.Y - 1.4, curPos.Z)
		local hitKnee = Workspace:Spherecast(kneeOrig, 0.9, dir * math.min(probeDist, 4.5), obsParams)
		if hitKnee then
			return false, hitKnee
		end
		if checkDrop then
			local gOrig = curPos + dir * 4.2 + Vector3.new(0, 2.5, 0)
			local gHit = Workspace:Raycast(gOrig, Vector3.new(0, -9.5, 0), groundParams)
			if not gHit or gHit.Material == Enum.Material.Water or gHit.Position.Y < (curPos.Y - 4.5) then
				return false, nil
			end
		end
		return true, nil
	end

	local steerSign = 0
	local lastSteerAt = 0
	local cachedMoveDir = nil

	local function computeSteeredDir(curPos, desiredDir, distToTarget)
		if cachedMoveDir and (os.clock() - lastSteerAt) < 0.04 then
			return cachedMoveDir
		end
		lastSteerAt = os.clock()
		local probeDist = math.clamp(distToTarget - 0.6, 2.5, 6.5)
		local clear, hit = isHeadingClear(curPos, desiredDir, probeDist, false)
		if clear then
			steerSign = 0
			cachedMoveDir = desiredDir
			return desiredDir
		end

		local checkDrop = distToTarget > 5.0
		local prefSign = steerSign
		if prefSign == 0 and hit then
			local nXZ = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
			if nXZ.Magnitude > 0.05 then
				local sideY = desiredDir:Cross(nXZ.Unit).Y
				prefSign = (sideY >= 0) and 1 or -1
			else
				prefSign = 1
			end
		elseif prefSign == 0 then
			prefSign = 1
		end

		local baseAngles = { 28, 52, 78, 105 }
		local orderedAngles = {}
		for _, a in ipairs(baseAngles) do table.insert(orderedAngles, a * prefSign) end
		for _, a in ipairs(baseAngles) do table.insert(orderedAngles, -a * prefSign) end

		for _, candProbe in ipairs({ 6.0, 3.6 }) do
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

		-- Tangent slide fallback along wall normal so character never keeps pushing into a wall face
		if hit then
			local nXZ = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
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
	local lastMoveGoal = nil
	local lastMoveToAt = 0
	local activeMoveDir = Vector3.zero
	local bindName = "DuckX_WalkAnim"
	pcall(function() RunService:UnbindFromRenderStep(bindName) end)
	-- Bind after ControlModule (Input.Value) and before SaimaiCamera so MoveDirection stays > 0.12 for LocoWalk/LocoRun/LocoSprint animations
	RunService:BindToRenderStep(bindName, Enum.RenderPriority.Input.Value + 5, function()
		if not arrived and AutoState.enabled and running and AutoFarm_IsAlive() and hum and hum.Parent and activeMoveDir.Magnitude > 0.05 then
			pcall(function() hum:Move(activeMoveDir, false) end)
		end
	end)
	local function issueMoveTo(goalPos)
		if not (hum and hum.Parent) then return end
		local now = os.clock()
		if not lastMoveGoal or (goalPos - lastMoveGoal).Magnitude > 0.75 or (now - lastMoveToAt) >= 1.0 then
			lastMoveGoal = goalPos
			lastMoveToAt = now
			pcall(function()
				hum:MoveTo(goalPos)
				if activeMoveDir.Magnitude > 0.05 then
					hum:Move(activeMoveDir, false)
				end
			end)
		end
	end

	local function stepWalkTo()
		if not (AutoState.enabled and running and AutoFarm_IsAlive() and hrp and hrp.Parent and hum and hum.Parent) then
			activeMoveDir = Vector3.zero
			return
		end
		local curPos = hrp.Position
		local totalDiff = Vector3.new(targetPos.X - curPos.X, 0, targetPos.Z - curPos.Z)
		local totalDist = totalDiff.Magnitude
		if totalDist <= radius then
			arrived = true
			activeMoveDir = Vector3.zero
			return
		end
		local wp = waypoints[wpIdx]
		if not wp then
			local desiredDir = totalDiff.Unit
			local mv = computeSteeredDir(curPos, desiredDir, totalDist)
			activeMoveDir = mv
			if (mv - desiredDir).Magnitude > 0.08 then
				issueMoveTo(Vector3.new(curPos.X + mv.X * 8, curPos.Y, curPos.Z + mv.Z * 8))
			else
				issueMoveTo(targetPos)
			end
			return
		end
		-- Auto-advance if we steered slightly sideways past wp toward the next waypoint
		if wpIdx < #waypoints then
			local nxt = waypoints[wpIdx + 1]
			if nxt then
				local toCurWp = Vector2.new(curPos.X - wp.Position.X, curPos.Z - wp.Position.Z)
				local wpSeg = Vector2.new(nxt.Position.X - wp.Position.X, nxt.Position.Z - wp.Position.Z)
				if toCurWp.Magnitude <= 8.5 and wpSeg.Magnitude > 0.5 and wpSeg.Unit:Dot(toCurWp) > 0.5 then
					wpIdx = wpIdx + 1
					wp = nxt
				end
			end
		end
		-- Safe Spherecast LOS shortcut: skip redundant flat intermediate waypoints only with full capsule clearance
		if wpIdx < #waypoints then
			local nxt = waypoints[wpIdx + 1]
			if nxt and nxt.Action ~= Enum.PathWaypointAction.Jump and math.abs(nxt.Position.Y - curPos.Y) <= 3.5 then
				local waistOrig = Vector3.new(curPos.X, curPos.Y - 0.35, curPos.Z)
				local toNxt = Vector3.new(nxt.Position.X - curPos.X, 0, nxt.Position.Z - curPos.Z)
				local toNxtDist = toNxt.Magnitude
				if toNxtDist > 1 and toNxtDist <= 28 then
					local midGround = Workspace:Raycast(curPos + toNxt * 0.5 + Vector3.new(0, 2.5, 0), Vector3.new(0, -8.5, 0), groundParams)
					if midGround and midGround.Material ~= Enum.Material.Water and midGround.Position.Y >= (curPos.Y - 4.0) then
						if not Workspace:Spherecast(waistOrig, 1.35, toNxt, obsParams) then
							wpIdx = wpIdx + 1
							wp = nxt
						end
					end
				end
			end
		end
		local wpDiff = Vector3.new(wp.Position.X - curPos.X, 0, wp.Position.Z - curPos.Z)
		local reachDist = (wpIdx < #waypoints) and 4.2 or radius
		if wpDiff.Magnitude <= reachDist then
			if wpIdx < #waypoints then
				wpIdx = wpIdx + 1
				wp = waypoints[wpIdx]
				if wp and wp.Action == Enum.PathWaypointAction.Jump then
					hum.Jump = true
				end
				wpDiff = Vector3.new(wp.Position.X - curPos.X, 0, wp.Position.Z - curPos.Z)
			else
				arrived = true
				activeMoveDir = Vector3.zero
				return
			end
		end
		if wpDiff.Magnitude > 0.05 then
			local desiredDir = wpDiff.Unit
			local mv = computeSteeredDir(curPos, desiredDir, totalDist)
			activeMoveDir = mv
			if (mv - desiredDir).Magnitude > 0.08 then
				issueMoveTo(Vector3.new(curPos.X + mv.X * 8, curPos.Y, curPos.Z + mv.Z * 8))
			else
				issueMoveTo(wp.Position)
			end
		end
	end
	local focusConn = game:GetService("UserInputService").WindowFocusReleased:Connect(function()
		task.defer(function()
			if AutoState.enabled and running and not arrived and shifting then
				setSprint(true, true)
			end
		end)
	end)

	local isBridgeWalk = (Vector2.new(targetPos.X - 7267, targetPos.Z + 112)).Magnitude < 160
	setSprint(true, true)
	local deadline = os.clock() + 30
	local lastPos = hrp.Position
	local stuckSince = nil
	local recomputeAt = 0

	while not arrived and AutoState.enabled and running and AutoFarm_IsAlive() and os.clock() < deadline do
		local distXZ = (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude
		AutoState.travelInfo = string.format(isBridgeWalk and "กำลังเดิน+วิ่งไปจุดตกปลา (%.0f studs)" or "กำลังเดิน+วิ่งไปยังเป้าหมาย (%.0f studs)", distXZ)
		if distXZ <= radius then
			arrived = true
			break
		end

		stepWalkTo()
		if arrived then break end

		-- Keep Sprint/Shift macro active continuously; SaimaiCamera auto-resumes 23.5 SprintSpeed as soon as Stamina allows
		setSprint(true)

		if (hrp.Position - lastPos).Magnitude < 0.30 then
			if not stuckSince then
				stuckSince = os.clock()
			elseif os.clock() - stuckSince > 0.45 then
				-- Flip steer direction and check if obstacle ahead is jumpable before jumping
				steerSign = (steerSign ~= 0) and -steerSign or 1
				lastSteerAt = 0
				lastMoveGoal = nil
				local fwdDir = Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
				if fwdDir.Magnitude > 0.05 then
					local lowHit = Workspace:Raycast(hrp.Position - Vector3.new(0, 1.0, 0), fwdDir.Unit * 3.5, obsParams)
					local highHit = Workspace:Raycast(hrp.Position + Vector3.new(0, 1.8, 0), fwdDir.Unit * 3.5, obsParams)
					if lowHit and not highHit then
						hum.Jump = true
					end
				end
				if (os.clock() - recomputeAt) > 1.2 then
					recomputeAt = os.clock()
					refreshLosFilter()
					computeWaypoints()
				end
				stuckSince = os.clock()
			end
		else
			stuckSince = nil
			lastPos = hrp.Position
		end

		task.wait(0.08)
	end

	pcall(function() RunService:UnbindFromRenderStep(bindName) end)
	activeMoveDir = Vector3.zero
	if focusConn then pcall(function() focusConn:Disconnect() end) end
	setSprint(false, true)
	pcall(function()
		hum:Move(Vector3.zero, false)
		if hrp and hrp.Parent then
			hum:MoveTo(hrp.Position)
			hrp.AssemblyLinearVelocity = Vector3.new(0, hrp.AssemblyLinearVelocity.Y, 0)
		end
	end)
	if controls then
		pcall(function() controls:Enable() end)
	end
	hum.AutoRotate = prevAutoRotate
	return (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude <= (radius + 2.5)
end

local function AutoFarm_Stop(reason)
	pcall(function() RunService:UnbindFromRenderStep("DuckX_Walk") end)
	releaseAllBackgroundInputs()
	clearVehicleNoclip()
	if AutoState.enabled and AutoState.sessionStartedAt > 0 then
		AutoState.sessionBaseElapsed = (AutoState.sessionBaseElapsed or 0) + math.max(0, os.clock() - AutoState.sessionStartedAt)
		AutoState.sessionStartedAt = 0
	end
	AutoState.enabled = false
	AutoState.autoEat = false
	AutoState.fastRecovery = false
	AutoState.isGliding = false
	AutoState.travelInfo = ""
	AutoState.stepRetry = 0
	AutoState.currentStep = "IDLE"
	if reason == "user" or reason == "fatal" or reason == "cleanup" then
		DuckX_ClearFarmResumeState()
	end
	if reason == "fatal" then
		AutoState.isFatalStop = true
		AutoState.statusText = "Stopped (Fatal)"
	else
		AutoState.isFatalStop = false
		AutoState.statusText = "Idle"
	end
	ActionLock.forceClear()
	clearAntiBounceGuard()
	if (FishState.casting or FishState.inGame) and RPSet2Request then
		pcall(function() RPSet2Request:InvokeServer("fishStop") end)
	end
	FishState.casting = false
	FishState.inGame = false
	FishState.activeToken = nil
	setBridgePillarsCollide(true)
	AutoState.phase = "IDLE"
end

local function AutoFarm_Start(resumeData)
	if game.PlaceId ~= 92008398898600 then
		AutoState.lastError = "ต้องอยู่ในแมพ Roleplay (PlaceId 92008398898600)"
		AutoState.statusText = "Wrong PlaceId"
		AutoState.isFatalStop = true
		AutoState.enabled = false
		AutoState.autoEat = false
		AutoState.fastRecovery = false
		AutoState.phase = "IDLE"
		return
	end
	DuckX_ClearFarmResumeState()
	AutoState.lastError = ""
	AutoState.isFatalStop = false
	AutoState.stepRetry = 0
	AutoState.currentStep = "PREP"
	AutoState.statusText = "Starting..."
	if type(resumeData) == "table" then
		AutoState.cycles = tonumber(resumeData.cycles) or AutoState.cycles
		AutoState.sessionBaseElapsed = tonumber(resumeData.sessionElapsed) or 0
	elseif AutoState.sessionStartedAt == 0 then
		AutoState.sessionBaseElapsed = 0
	end
	AutoState.sessionStartedAt = os.clock()
	FishState.casting = false
	FishState.inGame = false
	FishState.activeToken = nil
	FishState.currentSpot = nil
	FishState.consecutiveMisses = 0
	FishState.lastCastAt = 0
	FishState.lastCatchAt = 0
	AutoState.phase = "PREP"
	AutoState.autoEat = true
	AutoState.fastRecovery = true
	AutoState.enabled = true
	if Emergency_ScanAllPlayers then
		Emergency_ScanAllPlayers()
	end
	RefreshAllCoords()
end

local function AutoFarm_HandleDeath()
	AutoState.phase = "RESPAWN"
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

local FISH_IDS = { "Fish", "Mackerel", "Squid", "Salmon", "Crab", "Tuna", "Shark", "Treasure" }

local function AutoFarm_IsFishFull()
	for _, id in ipairs(FISH_IDS) do
		if AutoFarm_Count(id) >= AutoFarm_GetLimit(id) then
			return true
		end
	end
	return false
end

local function findBridgePillars()
	local pillars = {}
	local fz = Workspace:FindFirstChild("SaimaiFishingZone")
	if fz and fz:IsA("BasePart") then
		local ov = OverlapParams.new()
		ov.FilterType = Enum.RaycastFilterType.Exclude
		local parts = Workspace:GetPartBoundsInBox(fz.CFrame, fz.Size + Vector3.new(25, 25, 25), ov)
		for _, p in ipairs(parts) do
			if p:IsA("BasePart") and p.Name == "Part" and p.Size.Y == 4 and p.Size.Z == 4 and p.Size.X >= 25 then
				local pos = p.Position
				if not RPSet2Config or RPSet2Config.inFishingZone(Vector3.new(pos.X, 626.0, pos.Z)) then
					table.insert(pillars, pos)
				end
			end
		end
	end
	if #pillars == 0 then
		for _, pos in ipairs(KNOWN_BRIDGE_PILLARS) do
			table.insert(pillars, pos)
		end
	end
	table.sort(pillars, function(a, b)
		if math.abs(a.X - b.X) > 0.5 then return a.X < b.X end
		return a.Z < b.Z
	end)
	return pillars
end

local function pickNextPillarSpot()
	local pillars = findBridgePillars()
	local count = #pillars
	if count == 0 then
		local p = KNOWN_BRIDGE_PILLARS[1]
		local stand = Vector3.new(p.X + 2.7, 626.0, p.Z)
		return {
			stand = stand,
			water = Vector3.new(stand.X + 10, 626.0, stand.Z),
			pillarIdx = 1,
		}
	end
	local candidates = {}
	for i = 1, count do
		if count == 1 or i ~= FishState.lastPillarIdx then
			table.insert(candidates, i)
		end
	end
	local idx = candidates[math.random(1, #candidates)]
	local p = pillars[idx]
	local stand = Vector3.new(p.X + 2.7, 626.0, p.Z)
	return {
		stand = stand,
		water = Vector3.new(stand.X + 10, 626.0, stand.Z),
		pillarIdx = idx,
	}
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
	local bestPos, bestDist, bestPP, bestPPPos = nil, math.huge, nil, nil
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
				bestPPPos = ppPart and ppPart:IsA("BasePart") and ppPart.Position or pv.Position
			end
		end
	end
	if bestPos then return bestPos, bestDist, bestPP, bestPPPos end
	for _, p in ipairs(KNOWN_VENDING_POS) do
		local d = (p - curPos).Magnitude
		if d < bestDist then
			bestDist = d
			bestPos = p
		end
	end
	return bestPos, bestDist, nil, bestPos
end

local function closeVendingUI(VendingReq)
	if VendingReq then
		task.spawn(function()
			safeInvoke(VendingReq, 3, "close")
		end)
	end
	local vGui = LocalPlayer.PlayerGui:FindFirstChild("SaimaiVendingGui")
	if vGui then pcall(function() vGui.Enabled = false end) end
	LocalPlayer:SetAttribute("SaimaiVendingOpen", nil)
	local blur = game:GetService("Lighting"):FindFirstChild("SaimaiVendingBlur")
	if blur then pcall(function() blur:Destroy() end) end
end

local function vendingBuyCart(VendingReq, cart, account, receipt)
	local curReceipt = receipt
	local lastOk, lastRes = false, nil
	for buyTry = 1, 3 do
		RemoteGate.waitCooldown("vendingReq", 0.72)
		local okBuy, resBuy = safeInvoke(VendingReq, 6, "buy", cart, account, curReceipt)
		RemoteGate.lastAt["vendingReq"] = os.clock()
		lastOk, lastRes = okBuy, resBuy
		if type(resBuy) == "table" and type(resBuy.receipt) == "string" then
			curReceipt = resBuy.receipt
		end
		if okBuy and type(resBuy) == "table" and resBuy.ok == true then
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

local function openNearestVending(VendingReq, bypassOpts, minCost)
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not hrp then return false, "no_char" end

	local vendPos, vendDist, vendPP, vendPPPos = findNearestVendingStandPos(hrp.Position)
	if not vendPos then return false, "no_vending_machine" end

	local tpOpts = {}
	for k, v in pairs(bypassOpts or {}) do tpOpts[k] = v end
	tpOpts.arriveRadius = math.min(tonumber(tpOpts.arriveRadius) or 3.5, 3.5)

	local curDistToPP = vendPPPos and (hrp.Position - vendPPPos).Magnitude or vendDist
	if curDistToPP > 5.8 or vendDist > 4.5 then
		local okTP, errTP = SafeTP(vendPos, tpOpts)
		if not okTP then return false, tostring(errTP) end
	end

	local exactPos, exactDist, exactPP, exactPPPos = vendPos, vendDist, vendPP, vendPPPos
	local waitStream = os.clock() + 2.5
	while os.clock() < waitStream do
		hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			exactPos, exactDist, exactPP, exactPPPos = findNearestVendingStandPos(hrp.Position)
			if exactPP then break end
		end
		task.wait(0.15)
	end
	hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	local distToPP = (hrp and exactPPPos) and (hrp.Position - exactPPPos).Magnitude or exactDist
	if exactPos and (distToPP > 6.2 or exactDist > 5.0) then
		local okTP2, errTP2 = SafeTP(exactPos, tpOpts)
		if not okTP2 then return false, tostring(errTP2) end
		hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			_, _, exactPP = findNearestVendingStandPos(hrp.Position)
		end
	end
	vendPP = exactPP or vendPP

	ch = LocalPlayer.Character
	local ragDeadline = os.clock() + 1.0
	while ch and ch:GetAttribute("SaimaiRagdoll") == true and os.clock() < ragDeadline do
		task.wait(0.05)
	end

	if vendPP then
		for attempt = 1, 3 do
			if LocalPlayer:GetAttribute("SaimaiVendingOpen") == true then break end
			safeFirePrompt(vendPP, attempt > 1)
			task.wait(0.35)
		end
	end

	local cash = AutoFarm_GetCash()
	local bank = 0
	local receipt = false
	RemoteGate.waitCooldown("vendingReq", 0.55)
	local okSt, vSt = safeInvoke(VendingReq, 6, "state")
	RemoteGate.lastAt["vendingReq"] = os.clock()
	if okSt and type(vSt) == "table" then
		if type(vSt.cash) == "number" then cash = vSt.cash end
		if type(vSt.bank) == "number" then bank = vSt.bank end
		if type(vSt.receipt) == "string" then receipt = vSt.receipt end
	end
	if not receipt or receipt == "" then
		return false, "vending_state_failed"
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

local function AutoFarm_TopUpSupplies(minBaitThreshold, includeCoke)
	if not RPSet2Request then return false, "no_rpset2" end
	local minBait = math.max(1, tonumber(minBaitThreshold) or 1)
	local wantCoke = includeCoke == true and AutoState.autoEat == true

	local curRod = AutoFarm_Count("RodLv1") >= 1
	local curBait = AutoFarm_Count("Balt")
	local curCoke = AutoFarm_Count("Coke")
	local needCokeNow = wantCoke and curCoke <= 1 and curCoke < (AutoFarm_GetLimit("Coke") or 50)
	if curRod and curBait >= minBait and not needCokeNow then
		return true
	end

	local okRetry, errCode, errReason = StepRunner.run({
		name = "BUY_GEAR",
		statusText = "Buying Gear",
		maxAttempts = 5,
		interval = 0.75,
		stepTimeout = 35,
		precheck = function()
			local bagRod = AutoFarm_Count("RodLv1") >= 1
			local bagBait = AutoFarm_Count("Balt")
			local bagCoke = AutoFarm_Count("Coke")
			local maxCoke = AutoFarm_GetLimit("Coke") or 50
			local needCoke = (wantCoke and bagCoke <= 1 and bagCoke < maxCoke) and math.min(maxCoke - bagCoke, 10) or 0
			if bagRod and bagBait >= minBait and needCoke == 0 then
				return "DONE", "bag_ready"
			end
			return "RUN"
		end,
		execute = function()
			local bagRod = AutoFarm_Count("RodLv1") >= 1
			local bagBait = AutoFarm_Count("Balt")
			local bagCoke = AutoFarm_Count("Coke")
			local maxCoke = AutoFarm_GetLimit("Coke") or 50
			local needCoke = (wantCoke and bagCoke <= 1 and bagCoke < maxCoke) and math.min(maxCoke - bagCoke, 10) or 0
			if bagRod and bagBait >= minBait and needCoke == 0 then
				return "OK", "bag_ready"
			end

			local hasRod = bagRod
			local baitCount = bagBait
			if not bagRod or bagBait < minBait then
				RemoteGate.waitCooldown("fishState", 0.45)
				local ok, st = safeInvoke(RPSet2Request, 6, "fishState")
				if not (ok and type(st) == "table" and st.ok ~= false and st.level ~= nil) then
					return false, "fishState_busy"
				end
				hasRod = bagRod or (((st.rods or {})[1] or {}).owned == true) or (tonumber(st.rodLevel) or 0) >= 1
				baitCount = math.max(bagBait, tonumber(((st.baits or {})[1] or {}).count) or tonumber(st.bait) or 0)
			end
			if hasRod and baitCount >= minBait and needCoke == 0 then
				return "OK", "state_ready"
			end

			local VendingFolder = ReplicatedStorage:FindFirstChild("SaimaiVending")
			local VendingReq = VendingFolder and VendingFolder:FindFirstChild("Request")
			if not VendingReq then return "FATAL", "no_vending_remote" end

			AutoState.phase = "BUY_FISH_GEAR"
			AutoState.statusText = "Buying Gear"
			AutoState.travelInfo = "กำลังแวะเติมอุปกรณ์/เหยื่อ/โค้ก..."
			local minCost = (not hasRod and 500 or 0) + (baitCount < minBait and 20 or 0) + ((hasRod and baitCount >= minBait and needCoke > 0) and 100 or 0)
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

			local needBait = (baitCount < minBait) and math.max(0, maxBait - baitCount) or 0
			if not hasRod and money < 500 then
				closeVendingUI(VendingReq)
				return "FATAL", "no_cash_for_rod"
			end
			if baitCount <= 0 and needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
				closeVendingUI(VendingReq)
				return "FATAL", "no_cash_for_bait"
			end
			if hasRod and baitCount > 0 and money < 20 and (needCoke <= 0 or money < 100) then
				closeVendingUI(VendingReq)
				return "OK", "has_min_gear"
			end

			local vc = safeRequire(Shared and Shared:FindFirstChild("VendingConfig"))
			local maxPerTx = (vc and tonumber(vc.MaxQuantity)) or 99
			local boughtAny = false
			while running and AutoState.enabled and ((not hasRod) or (needBait > 0 and money >= 20) or (needCoke > 0 and money >= 100)) do
				local cart = {}
				local slotsLeft = maxPerTx
				if not hasRod then
					table.insert(cart, { id = "RodLv1", qty = 1 })
					money = money - 500
					hasRod = true
					slotsLeft = slotsLeft - 1
				end
				if needBait > 0 and money >= 20 and slotsLeft > 0 then
					local afford = math.floor(money / 20)
					local buyQty = math.min(needBait, afford, slotsLeft)
					if buyQty > 0 then
						table.insert(cart, { id = "Balt", qty = buyQty })
						money = money - (buyQty * 20)
						needBait = needBait - buyQty
						slotsLeft = slotsLeft - buyQty
					end
				end
				if needCoke > 0 and money >= 100 and slotsLeft > 0 then
					local affordCoke = math.floor(money / 100)
					local buyCoke = math.min(needCoke, affordCoke, slotsLeft)
					if buyCoke > 0 then
						table.insert(cart, { id = "Coke", qty = buyCoke })
						money = money - (buyCoke * 100)
						needCoke = needCoke - buyCoke
					end
				end
				if #cart == 0 then break end
				local okBuy, resBuy, nextReceipt = vendingBuyCart(VendingReq, cart, account, receipt)
				receipt = nextReceipt
				if not (okBuy and type(resBuy) == "table" and resBuy.ok) then
					if not boughtAny then
						closeVendingUI(VendingReq)
						if hasRod and AutoFarm_Count("Balt") > 0 then
							return "OK", "has_min_gear"
						end
						return false, tostring(type(resBuy) == "table" and resBuy.msg or "vending_buy_failed")
					end
					break
				end
				boughtAny = true
			end

			closeVendingUI(VendingReq)
			task.wait(0.25)
			return "OK", "bought"
		end,
		recover = function()
			local VendingFolder = ReplicatedStorage:FindFirstChild("SaimaiVending")
			closeVendingUI(VendingFolder and VendingFolder:FindFirstChild("Request"))
		end,
		verify = function()
			if AutoFarm_Count("RodLv1") >= 1 and AutoFarm_Count("Balt") > 0 then
				return true, "verified"
			end
			return false, "gear_not_verified"
		end,
	})
	return okRetry, errCode, errReason
end

local function AutoFarm_EnsureFishGear()
	return AutoFarm_TopUpSupplies(1, false)
end

local function AutoFarm_HasAnyFish()
	for _, id in ipairs(FISH_IDS) do
		if AutoFarm_Count(id) > 0 then
			return true
		end
	end
	return false
end

local function AutoFarm_SellFish()
	if not AutoFarm_HasAnyFish() then return true, "OK", "empty" end
	if not AutoFarm_WaitReady(10) then return false, "EXHAUSTED", "not_ready" end

	local cashBefore = AutoFarm_GetCash()
	local okSell, sellCode, sellReason = StepRunner.run({
		name = "SELL_FISH",
		statusText = "Selling Fish",
		maxAttempts = 5,
		interval = 0.65,
		stepTimeout = 30,
		precheck = function()
			if not AutoFarm_HasAnyFish() then
				return "DONE", "empty"
			end
			return "RUN"
		end,
		execute = function()
			if not AutoFarm_HasAnyFish() then
				return "OK", "empty"
			end
			RefreshAllCoords()
			local standPos = getNpcStandPos(Coords.sellerModel, Coords.sellerPos)
			local ch = LocalPlayer.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if not hrp then return false, "no_hrp" end

			if (hrp.Position - Coords.sellerPos).Magnitude > 8.5 then
				local okTP, errTP = SafeTP(standPos, { requireEnabled = true, lookAt = Coords.sellerPos })
				if not okTP then return false, errTP or "tp_seller_failed" end
				RefreshAllCoords()
				ch = LocalPlayer.Character
				hrp = ch and ch:FindFirstChild("HumanoidRootPart")
				if not hrp or (hrp.Position - Coords.sellerPos).Magnitude > 10.5 then
					return false, "seller_too_far"
				end
			end

			RemoteGate.waitCooldown("farmSell", 0.45)
			local okOpen, resOpen = safeInvoke(FarmSellRemote, 6, "open")
			if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
				return false, "sell_open_failed"
			end

			FarmSell_InvokeWithConfirm("sellAll", "fish")
			local sellWait = os.clock() + 0.45
			while os.clock() < sellWait and AutoFarm_HasAnyFish() do
				task.wait(0.05)
			end
			if AutoFarm_HasAnyFish() then
				for _, id in ipairs(FISH_IDS) do
					if not (running and AutoState.enabled and AutoFarm_IsAlive()) then break end
					if AutoFarm_Count(id) > 0 then
						FarmSell_InvokeWithConfirm("sell", id, "all")
					end
				end
			end
			return "OK", "sold"
		end,
		verify = function()
			if not AutoFarm_HasAnyFish() then
				return true, "empty"
			end
			return false, "fish_remaining_after_sell"
		end,
	})

	if not okSell then
		return false, sellCode, sellReason
	end

	AutoState.lastCashGain = math.max(0, AutoFarm_GetCash() - cashBefore)
	AutoState.cycles = AutoState.cycles + 1
	if AutoState.autoWebhook then
		task.spawn(AutoFarm_SendWebhook, false, "Fishing", AutoState.lastCashGain)
	end
	if AutoTransfer_TryOnce then
		for _ = 1, 2 do
			local txOk, txErr = AutoTransfer_TryOnce(true)
			if txOk or txErr == "disabled" or txErr == "stopped" or txErr == "below_threshold_or_keep" or txErr == "insufficient_keep"
				or txErr == "invalid_id_bank" or txErr == "invalid_transfer_username" or txErr == "username_mismatch" or txErr == "id_bank_mismatch"
				or txErr == "own_account" or txErr == "ไม่พบบัญชีนี้" or txErr == "นี่คือบัญชีของคุณเอง" then
				break
			end
			if txErr == "cooldown" then
				task.wait(3.2)
			else
				task.wait(0.8)
			end
		end
	elseif AutoTransfer_RequestCheck then
		AutoTransfer_RequestCheck("post_sell")
	end
	return true, "OK", "sold"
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

	local okBuy, resBuy = vendingBuyCart(VendingReq, { { id = "Coke", qty = qty } }, account, receipt)
	closeVendingUI(VendingReq)
	task.wait(0.05)
	return okBuy and type(resBuy) == "table" and resBuy.ok == true
end

AutoFarm_CheckAndEat = function(atBridge)
	if not (AutoState.enabled and AutoState.autoEat and running and AutoFarm_IsAlive()) then
		return false
	end
	local curHunger = AutoFarm_GetHunger()
	if curHunger >= 30 then
		return false
	end
	local hasCoke = AutoFarm_Count("Coke") > 0
	if atBridge and not hasCoke and curHunger >= 10 then
		return false
	end
	if not hasCoke and (os.clock() - (AutoState.lastNoCashEatAt or 0)) < 15 and AutoFarm_GetCash() < COKE_PRICE then
		return false
	end

	local RainbowRemotes = ReplicatedStorage:FindFirstChild("RainbowRemotes")
	local UseSkinItem = RainbowRemotes and RainbowRemotes:FindFirstChild("UseSkinItem")
	if not UseSkinItem then return false end

	AutoState.isEating = true
	local prevPhase = AutoState.phase
	AutoState.phase = "AUTO_EAT"
	if (FishState.casting or FishState.inGame) and RPSet2Request then
		pcall(function() RPSet2Request:InvokeServer("fishStop") end)
		FishState.casting = false
		FishState.inGame = false
		FishState.activeToken = nil
	end

	while AutoState.enabled and AutoState.autoEat and running and AutoFarm_IsAlive() and AutoFarm_GetHunger() < 90 do
		if AutoFarm_Count("Coke") <= 0 then
			AutoState.travelInfo = "โค้กหมด กำลังไปซื้อที่ตู้..."
			local bought = false
			for _ = 1, 3 do
				if not (AutoState.enabled and AutoState.autoEat and running and AutoFarm_IsAlive()) then break end
				bought = AutoFarm_BuyCokeFromVending()
				if bought or AutoFarm_Count("Coke") > 0 then break end
				task.wait(0.6)
			end
			if not bought and AutoFarm_Count("Coke") <= 0 then
				AutoState.lastNoCashEatAt = os.clock()
				AutoState.lastError = "ซื้อ Coke ไม่สำเร็จ (เงินอาจไม่พอ)"
				task.wait(2.5)
				break
			end
		end

		AutoState.travelInfo = string.format("กำลังกิน Coke (หิว %.0f%%)", AutoFarm_GetHunger())
		local hBefore = AutoFarm_GetHunger()
		local cBefore = AutoFarm_Count("Coke")
		RemoteGate.waitCooldown("useCoke", 0.5)
		safeInvoke(UseSkinItem, 5, "Coke")
		local waitEnd = os.clock() + 1.8
		local consumed = false
		while AutoState.enabled and running and os.clock() < waitEnd do
			if AutoFarm_GetHunger() > hBefore + 1 or AutoFarm_Count("Coke") < cBefore then
				consumed = true
				break
			end
			task.wait(0.1)
		end
		if not consumed then
			task.wait(0.5)
		end
	end

	AutoState.isEating = false
	AutoState.travelInfo = ""
	if AutoState.enabled and prevPhase ~= "AUTO_EAT" then
		AutoState.phase = "TP_TO_FISH"
	elseif not AutoState.enabled then
		AutoState.phase = "IDLE"
	end
	return true
end

local function AutoFarm_HandlePipelineResult(ok, code, reason, stepName)
	if ok then return true end
	if code == "CANCELLED" or code == "DEAD" or not AutoState.enabled or not running or panicTriggered then
		return false
	end
	if code == "FATAL" then
		AutoState.lastError = tostring(reason or stepName or "fatal_error")
		NotifyUI("Auto Farm หยุดทำงาน", AutoState.lastError, 6)
		AutoFarm_Stop("fatal")
		return false
	end
	if code == "EXHAUSTED" then
		if RejoinLobbyAndResume then
			RejoinLobbyAndResume(stepName, reason)
		end
		return false
	end
	return false
end

local function AutoFarm_FishingTick()
	if not AutoFarm_IsAlive() then
		AutoFarm_HandleDeath()
		return
	end

	local ch0 = LocalPlayer.Character
	local hrp0 = ch0 and ch0:FindFirstChild("HumanoidRootPart")
	local hum0 = ch0 and ch0:FindFirstChildOfClass("Humanoid")
	local fz0 = Workspace:FindFirstChild("SaimaiFishingZone")
	local inWater0 = hum0 and ((hum0:GetState() == Enum.HumanoidStateType.Swimming) or (ch0 and ch0:GetAttribute("SaimaiInWater") == true))
	local atBridgeNow = (hrp0 and not inWater0) and hrp0.Position.Y >= 632.0 and (
		((fz0 and fz0:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp0.Position)))
		or ((Vector2.new(hrp0.Position.X - 7200, hrp0.Position.Z + 125)).Magnitude <= 220 and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle"))
	) or false

	if AutoFarm_CheckAndEat(atBridgeNow) then return end
	if not AutoFarm_WaitReady(15, false) or not AutoState.enabled then return end

	local lockToken = ActionLock.acquire("AutoFarmTick", 20)
	if not lockToken then return end
	local okTick, tickErr = pcall(function()
		if AutoFarm_IsFishFull() then
			AutoState.phase = "FISH_SELL"
			AutoState.statusText = "Selling Fish"
			clearAntiBounceGuard()
			if FishState.casting or FishState.inGame then
				safeInvoke(RPSet2Request, 4, "fishStop")
				FishState.casting = false
				FishState.inGame = false
				FishState.activeToken = nil
				task.wait(0.5)
			end
			if FishState.currentSpot then
				FishState.lastPillarIdx = FishState.currentSpot.pillarIdx or FishState.lastPillarIdx
				FishState.currentSpot = nil
			end
			local okSell, sellCode, sellReason = AutoFarm_SellFish()
			if not AutoFarm_HandlePipelineResult(okSell, sellCode, sellReason, "SELL_FISH") then
				return
			end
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
			local fz = Workspace:FindFirstChild("SaimaiFishingZone")
			local inWater = (not hum) or (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
			local outOfZone = (not hrp) or (not (fz and fz:IsA("BasePart"))) or (not (RPSet2Config and RPSet2Config.inFishingZone(hrp.Position))) or inWater
			local drifted = hrp and FishState.currentSpot and FishState.currentSpot.stand and ((hrp.Position - FishState.currentSpot.stand).Magnitude > 3.5)
			local missingGear = (AutoFarm_Count("RodLv1") < 1)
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
			AutoState.phase = "FISHING"
			AutoState.statusText = "Fishing"
			AutoState.currentStep = "FISHING"
			AutoState.travelInfo = "กำลังตกปลา..."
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
		local alreadyNearFishBridge = (not inWater) and hrp.Position.Y >= 632.0
			and (Vector2.new(hrp.Position.X - 7200, hrp.Position.Z + 125)).Magnitude <= 220
			and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")

		local atBridge = alreadyInFishZone or alreadyNearFishBridge
		local okGear, gearCode, gearReason = AutoFarm_TopUpSupplies(atBridge and 1 or 15, not atBridge)
		if not AutoFarm_HandlePipelineResult(okGear, gearCode, gearReason, "BUY_GEAR") then
			return
		end
		if not (AutoState.enabled and running) then return end

		ch = LocalPlayer.Character
		hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (hrp and hum) then return end
		fz = Workspace:FindFirstChild("SaimaiFishingZone")
		inWater = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
		alreadyInFishZone = (fz and fz:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp.Position)) and (not inWater) and hrp.Position.Y >= 632.0
		alreadyNearFishBridge = (not inWater) and hrp.Position.Y >= 632.0
			and (Vector2.new(hrp.Position.X - 7200, hrp.Position.Z + 125)).Magnitude <= 220
			and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")

		if not alreadyInFishZone and not alreadyNearFishBridge then
			local vehName = LocalPlayer.Name .. "sVehicle"
			local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
			local storeModel = findNearestSpawnerByPrefix("Store", fzCenter, 300)
			local storePos = storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position) or FISH_STORE_POS

			-- Stage 2: Spawn & verify vehicle (with Scripts & not in water)
			local okPrep, prepCode, prepReason = StepRunner.run({
				name = "PREP_CAR",
				statusText = "Spawning Car",
				maxAttempts = 5,
				interval = 0.8,
				stepTimeout = 45,
				precheck = function()
					local ex = Workspace:FindFirstChild(vehName)
					if ex and ex:FindFirstChild("Scripts") and ex:FindFirstChildWhichIsA("VehicleSeat", true) and not isVehicleInWater(ex) then
						return "DONE", "existing"
					end
					return "RUN"
				end,
				execute = function()
					AutoState.phase = "PREP_CAR"
					AutoState.travelInfo = "กำลังเช็ครถใน Garage & Impound..."
					local existing = Workspace:FindFirstChild(vehName)
					local forceRespawn = existing ~= nil and isVehicleInWater(existing)
					if forceRespawn and hum.SeatPart then
						hum.Sit = false
						task.wait(0.15)
					end
					local v, reason = findAndSpawnFastestVehicleOnce(forceRespawn)
					if v and v.Parent then
						return "OK", "spawned"
					end
					if reason == "no_owned_cars" then
						return "FATAL", "ไม่พบรถที่ครอบครอง (Garage/Impound)"
					end
					return false, tostring(reason or "spawn_failed")
				end,
				verify = function()
					local cur = Workspace:FindFirstChild(vehName)
					if cur and cur.Parent and cur:FindFirstChild("Scripts") and cur:FindFirstChildWhichIsA("VehicleSeat", true) and not isVehicleInWater(cur) then
						return true, "verified"
					end
					return false, "vehicle_not_ready"
				end,
			})
			if not AutoFarm_HandlePipelineResult(okPrep, prepCode, prepReason, "PREP_CAR") then
				return
			end

			-- Stage 3: Health & Fuel Gate
			local okReady, readyCode, readyReason = StepRunner.run({
				name = "READY_CAR",
				statusText = "Checking Car",
				maxAttempts = 5,
				interval = 0.7,
				stepTimeout = 50,
				precheck = function()
					local cur = Workspace:FindFirstChild(vehName)
					if cur and getVehicleHealthPct(cur, FishState.cachedCarEngPct) >= 15 and getVehicleFuelPct(cur, FishState.cachedCarFuelPct) >= 20 then
						return "DONE", "car_ready"
					end
					return "RUN"
				end,
				execute = function()
					local cur = Workspace:FindFirstChild(vehName)
					if not cur then return false, "vehicle_missing" end
					if not ensureVehicleReady(cur) then
						if AutoState.lastError:find("เงิน", 1, true) or AutoState.lastError == "insufficient_cash" then
							return "FATAL", AutoState.lastError
						end
						return false, AutoState.lastError ~= "" and AutoState.lastError or "car_prep_failed"
					end
					return "OK", "ready"
				end,
				verify = function()
					local cur = Workspace:FindFirstChild(vehName)
					if not (cur and cur.Parent) then return false, "vehicle_missing" end
					if isVehicleInWater(cur) then return false, "vehicle_in_water" end
					if getVehicleHealthPct(cur, FishState.cachedCarEngPct) < 15 then return false, "car_low_hp" end
					if getVehicleFuelPct(cur, FishState.cachedCarFuelPct) < 20 then return false, "car_low_fuel" end
					return true, "verified"
				end,
			})
			if not AutoFarm_HandlePipelineResult(okReady, readyCode, readyReason, "READY_CAR") then
				return
			end

			-- Stage 4-6: Enter/Lock + Drive to Store + Store & Verify Absent
			AutoState.phase = "DRIVE_TO_FISH"
			local okDriveStore, dsCode, dsReason = StepRunner.run({
				name = "DRIVE_AND_STORE",
				statusText = "Go to Fishing (Car)",
				maxAttempts = 5,
				interval = 0.5,
				stepTimeout = 75,
				precheck = function()
					if not Workspace:FindFirstChild(vehName) then
						return "DONE", "already_stored"
					end
					return "RUN"
				end,
				execute = function()
					local curVeh = Workspace:FindFirstChild(vehName)
					if not curVeh then return "OK", "already_stored" end
					if isVehicleInWater(curVeh) then
						return false, "IN_WATER"
					end
					local curSeat = enterAndLockVehicle(curVeh)
					if not curSeat then
						return false, "enter_or_lock_failed"
					end
					storeModel = storeModel and storeModel.Parent and storeModel or findNearestSpawnerByPrefix("Store", fzCenter, 300)
					storePos = storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position) or FISH_STORE_POS

					local okDrive, driveReason = driveVehicleWithGpsTo(curVeh, curSeat, storePos, 9.5, storeModel)
					if not (AutoState.enabled and running) then return false, "stopped" end
					if not okDrive and driveReason == "IN_WATER" then
						return false, "IN_WATER"
					end
					if not Workspace:FindFirstChild(vehName) or (okDrive and driveReason == "STORED") then
						return "OK", "stored"
					end
					local nearStoreNow = curSeat and curSeat.Parent and ((Vector2.new(curSeat.Position.X - storePos.X, curSeat.Position.Z - storePos.Z)).Magnitude <= 65)
					if okDrive or nearStoreNow then
						AutoState.travelInfo = "กำลังเก็บรถเข้าการาจ..."
						local okStore, storeReason = storeVehicleAtNearestStore(storeModel, curVeh, curSeat, storePos)
						if okStore or not Workspace:FindFirstChild(vehName) then
							return "OK", "stored"
						end
						return false, tostring(storeReason or "store_failed")
					end
					return false, tostring(driveReason or "drive_failed")
				end,
				recover = function(_, reason)
					local curCh = LocalPlayer.Character
					local curHum = curCh and curCh:FindFirstChildOfClass("Humanoid")
					if curHum and curHum.SeatPart then
						curHum.Sit = false
						task.wait(0.2)
					end
					if reason == "IN_WATER" then
						findAndSpawnFastestVehicleOnce(true)
					end
				end,
				verify = function()
					local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
					if not Workspace:FindFirstChild(vehName) and (not curHum or curHum.SeatPart == nil) then
						return true, "stored"
					end
					return false, "vehicle_still_spawned"
				end,
			})
			if not AutoFarm_HandlePipelineResult(okDriveStore, dsCode, dsReason, "DRIVE_AND_STORE") then
				return
			end

			-- Stage 7: Strict Walk+Sprint ONLY to uncrowded Bridge spot (NO SafeTP cheat!)
			AutoState.phase = "WALK_TO_FISH"
			local okWalk, walkCode, walkReason = StepRunner.run({
				name = "WALK_TO_BRIDGE",
				statusText = "Walking to Bridge",
				maxAttempts = 5,
				interval = 0.45,
				stepTimeout = 35,
				execute = function()
					local wCh = LocalPlayer.Character
					local wHrp = wCh and wCh:FindFirstChild("HumanoidRootPart")
					if not wHrp then return false, "no_hrp" end
					local standPos, waterPos = pickNearestUncrowdedBridgeSpot(wHrp.Position)
					FishState.currentSpot = { stand = standPos, water = waterPos }
					local walked = walkAndSprintTo(standPos, 2.5)
					if walked then return "OK", "arrived" end
					return false, "walk_blocked"
				end,
				recover = function()
					FishState.currentSpot = nil
				end,
				verify = function()
					local wCh = LocalPlayer.Character
					local wHrp = wCh and wCh:FindFirstChild("HumanoidRootPart")
					local wHum = wCh and wCh:FindFirstChildOfClass("Humanoid")
					local spot = FishState.currentSpot
					if not (wHrp and wHum and spot and spot.stand) then
						return false, "missing_spot"
					end
					local inW = (wHum:GetState() == Enum.HumanoidStateType.Swimming) or (wCh:GetAttribute("SaimaiInWater") == true)
					if inW or wHrp.Position.Y < 632.0 then
						return false, "not_on_bridge"
					end
					local dXZ = (Vector2.new(wHrp.Position.X - spot.stand.X, wHrp.Position.Z - spot.stand.Z)).Magnitude
					if dXZ > 3.5 then
						return false, string.format("too_far_%.1f", dXZ)
					end
					if RPSet2Config and not RPSet2Config.inFishingZone(wHrp.Position) then
						return false, "outside_fishing_zone"
					end
					return true, "arrived"
				end,
			})
			if not AutoFarm_HandlePipelineResult(okWalk, walkCode, walkReason, "WALK_TO_BRIDGE") then
				return
			end
		end

		ch = LocalPlayer.Character
		hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (hrp and hum) then return end

		if (not FishState.currentSpot or not FishState.currentSpot.stand) or isSpotCrowded(hrp.Position, 4.5) then
			local okRepick, repickCode, repickReason = StepRunner.run({
				name = "WALK_TO_BRIDGE",
				statusText = "Walking to Spot",
				maxAttempts = 5,
				interval = 0.4,
				stepTimeout = 35,
				execute = function()
					local sPos, wPos = pickNearestUncrowdedBridgeSpot(hrp.Position)
					FishState.currentSpot = { stand = sPos, water = wPos }
					if (Vector2.new(hrp.Position.X - sPos.X, hrp.Position.Z - sPos.Z)).Magnitude <= 3.0 then
						return "OK", "already_here"
					end
					if walkAndSprintTo(sPos, 2.5) then
						return "OK", "arrived"
					end
					return false, "walk_blocked"
				end,
				verify = function()
					local rHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
					local spot = FishState.currentSpot
					if not (rHrp and spot and spot.stand) then return false, "missing_spot" end
					if (Vector2.new(rHrp.Position.X - spot.stand.X, rHrp.Position.Z - spot.stand.Z)).Magnitude <= 3.5 then
						return true, "arrived"
					end
					return false, "spot_not_reached"
				end,
			})
			if not AutoFarm_HandlePipelineResult(okRepick, repickCode, repickReason, "WALK_TO_BRIDGE") then
				return
			end
		end

		local standPos = FishState.currentSpot.stand
		local waterPos = FishState.currentSpot.water

		local lookTarget = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
		local dir = lookTarget - hrp.Position
		if dir.Magnitude > 0.1 and hrp.CFrame.LookVector:Dot(dir.Unit) < 0.95 then
			hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + dir.Unit)
			hum:Move(Vector3.zero)
		end

		if ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - FishState.lastCastAt) > 0.45 and (os.clock() - FishState.lastCatchAt) > 0.12 then
			AutoState.phase = "FISHING"
			AutoState.statusText = "Fishing"
			AutoState.currentStep = "FISHING"
			AutoState.travelInfo = "กำลังตกปลา..."
			FishState.lastCastAt = os.clock()
			local okCast, res = safeInvoke(RPSet2Request, 6, "fishCast")
			if okCast and type(res) == "table" and res.ok then
				FishState.casting = true
				AutoState.lastError = ""
				AutoState.lastProgressAt = os.clock()
			elseif type(res) == "table" and res.msg then
				AutoState.lastError = tostring(res.msg)
				local m = tostring(res.msg)
				if m:find("ริมน้ำ", 1, true) or m:find("ศาลาริมน้ำ", 1, true) then
					local sPos, wPos = pickNearestUncrowdedBridgeSpot(hrp.Position)
					FishState.currentSpot = { stand = sPos, water = wPos }
					walkAndSprintTo(sPos, 2.5)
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
	end)

	ActionLock.release(lockToken)
	DrainSafeGapTasks()
	if not okTick then
		AutoState.lastError = tostring(tickErr)
	end
end

if RPSet2Push then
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
						local curToken = token
						local lastTapT = -1
						local function stillActive()
							return AutoState.enabled and FishState.inGame and FishState.activeToken == curToken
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
											FishState.activeToken = curToken
											stage = stage + 1
										else
											break
										end
									elseif okTap and type(resTap) == "table" and resTap.msg then
										AutoState.lastError = tostring(resTap.msg)
										break
									end
								end
							end
							RunService.Heartbeat:Wait()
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
		elseif kind == "fishStop" then
			FishState.inGame = false
			FishState.casting = false
			FishState.activeToken = nil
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

local transferBusy = false
local transferBlockedTargets = {}

local function AutoTransfer_GetConfig()
	local cfg = (_duckEnv and _duckEnv.DuckX_CONFIG)
		or (type(getgenv) == "function" and getgenv().DuckX_CONFIG)
		or _G.DuckX_CONFIG
	if type(cfg) ~= "table" then
		return nil, "no_config"
	end
	if cfg.Auto_Transfer == false then
		return nil, "disabled"
	end
	local rawBank = cfg["Transfer_\224\184\186Bank"]
		or cfg["Transfer_\224\184\191Bank"]
		or cfg.Transfer_Bank
		or cfg.Transfer_bank
		or cfg.transfer_bank
		or cfg.Transfer_ID_Bank
		or cfg.Transfer_Account
	local bankStr = (type(rawBank) == "number") and string.format("%.0f", rawBank) or tostring(rawBank or "")
	local acct = bankStr:gsub("%D", "")
	if #acct ~= 10 then
		return nil, "invalid_id_bank"
	end
	local expectedName = cfg.Transfer_Name or cfg.Transfer_name or cfg.transfer_name or cfg.Transfer_username
	if type(expectedName) ~= "string" or expectedName == "" then
		return nil, "invalid_transfer_username"
	end
	local threshold = math.floor(tonumber(cfg.Transfer_At) or 25000)
	local minKeep = math.max(0, math.floor(tonumber(cfg.Transfer_Keep) or 6000))
	if threshold < minKeep then
		threshold = minKeep
	end
	return {
		acct = acct,
		expectedName = expectedName,
		threshold = threshold,
		minKeep = minKeep,
	}, nil
end

local function AutoTransfer_GetExactBank()
	local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
	local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
	if not (bankReq and bankReq:IsA("RemoteFunction")) then
		return nil, "no_bank_remote", nil
	end
	local ok, res = safeInvoke(bankReq, 6, "init")
	if ok and type(res) == "table" and res.ready == true and type(res.bank) == "number" then
		return math.floor(res.bank), nil, res
	end
	return nil, "bank_not_ready", nil
end

local function AutoTransfer_LookupAndVerify(bankReq, acct, expectedName)
	local okLk, lk = safeInvoke(bankReq, 6, "lookup", "account", acct)
	if not (okLk and type(lk) == "table") then
		return nil, "lookup_failed"
	end
	if lk.found ~= true or not lk.token or not lk.userId then
		local msg = lk.msg and tostring(lk.msg) or "account_not_found"
		return nil, msg
	end
	-- Server masks prefix digits with 'X' (e.g. XXX-X-X0257-9); verify visible suffix digits match
	local respDigits = tostring(lk.account or ""):gsub("%D", "")
	if respDigits ~= "" and acct:sub(-#respDigits) ~= respDigits then
		return nil, "id_bank_mismatch"
	end
	if tostring(lk.name or ""):lower() ~= expectedName:lower() then
		return nil, "username_mismatch"
	end
	return lk, nil
end

local rewardDeferred = false
local transferDeferred = false

local function DrainSafeGapTasks()
	if not running or panicTriggered or ActionLock.isBusy() then return end
	if rewardDeferred and AutoRewards_IsEnabled and AutoRewards_IsEnabled() then
		rewardDeferred = false
		task.spawn(AutoRewards_TryOnce)
	end
	if transferDeferred and AutoTransfer_TryOnce then
		transferDeferred = false
		task.spawn(AutoTransfer_TryOnce, false)
	end
end

AutoTransfer_TryOnce = function(allowDuringLock)
	if not running then
		return false, "stopped"
	end
	if not allowDuringLock and ActionLock.isBusy() then
		transferDeferred = true
		return false, "deferred"
	end
	local tCfg, cfgErr = AutoTransfer_GetConfig()
	if not tCfg then
		return false, cfgErr
	end
	local targetKey = tCfg.acct .. "|" .. tCfg.expectedName:lower()
	if transferBlockedTargets[targetKey] then
		return false, transferBlockedTargets[targetKey]
	end
	if transferBusy then
		return false, "busy"
	end
	transferBusy = true
	local okRun, resOk, resErr = pcall(function()
		local phoneCfg = safeRequire(Shared and Shared:FindFirstChild("Phone") and Shared.Phone:FindFirstChild("PhoneConfig"))
		local bankCfg = phoneCfg and phoneCfg.Bank
		local cooldown = (bankCfg and tonumber(bankCfg.TransferCooldown)) or 3
		local maxPerTx = (bankCfg and tonumber(bankCfg.MaxPerTransaction)) or 1000000
		if (os.clock() - (AutoState.lastTransferAt or 0)) < (cooldown + 0.35) then
			return false, "cooldown"
		end

		local bank, bankErr, initRes = AutoTransfer_GetExactBank()
		if not bank then
			return false, bankErr
		end
		if initRes and tostring(initRes.account or ""):gsub("%D", "") == tCfg.acct then
			transferBlockedTargets[targetKey] = "own_account"
			return false, "own_account"
		end

		if bank < tCfg.threshold or bank <= tCfg.minKeep then
			return false, "below_threshold_or_keep"
		end

		local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
		local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
		if not (bankReq and bankReq:IsA("RemoteFunction")) then
			return false, "no_bank_remote"
		end

		-- Verify target account BEFORE transferring
		local lk, lkErr = AutoTransfer_LookupAndVerify(bankReq, tCfg.acct, tCfg.expectedName)
		if not lk then
			if lkErr == "id_bank_mismatch" or lkErr == "username_mismatch" or lkErr == "นี่คือบัญชีของคุณเอง" or lkErr == "ไม่พบบัญชีนี้" then
				transferBlockedTargets[targetKey] = lkErr
			end
			return false, lkErr
		end

		local feePct = (bankCfg and tonumber(bankCfg.TransferFeePercent)) or 0
		local keepInBank = tCfg.minKeep
		local rawExcess = bank - keepInBank
		if rawExcess < 1 then
			return false, "insufficient_keep"
		end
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

		task.wait(0.35)
		local liveCfg = AutoTransfer_GetConfig()
		if not (running and liveCfg and liveCfg.acct == tCfg.acct) then
			return false, "disabled"
		end

		AutoState.lastTransferAt = os.clock()
		local okTx, tx = safeInvoke(bankReq, 8, "transfer", lk.token, lk.userId, amount, "")
		if okTx and type(tx) == "table" and tx.ok == true then
			AutoFarm_InvalidateBankCache()
			local recLabel = lk.name and ("@" .. tostring(lk.name)) or tCfg.acct
			local remainBank = type(tx.bank) == "number" and math.floor(tx.bank) or (bank - amount - fee)
			NotifyUI("Auto Transfer", ("โอน $%s ให้ %s (%s) สำเร็จ (เหลือในธนาคาร $%s)"):format(AutoFarm_FormatNumber(amount), recLabel, tCfg.acct, AutoFarm_FormatNumber(remainBank)))
			return true, nil
		end
		local msg = type(tx) == "table" and tx.msg and tostring(tx.msg) or tostring(tx or "transfer_failed")
		task.delay(4.0, function()
			if running and not panicTriggered and AutoTransfer_RequestCheck then
				AutoTransfer_RequestCheck("retry")
			end
		end)
		return false, msg
	end)
	transferBusy = false
	if not okRun then
		return false, tostring(resOk)
	end
	return resOk, resErr
end

local rewardClaimBusy = false
local rewardRetryPending = false
local DEFAULT_ONLINE_TIERS = { { min = 30 }, { min = 60 }, { min = 120 }, { min = 240 } }

local function AutoRewards_GetConfigTiers()
	local ecoCfg = safeRequire(Shared and Shared:FindFirstChild("RPEconomyConfig"))
	if ecoCfg and type(ecoCfg.OnlineRewards) == "table" and #ecoCfg.OnlineRewards > 0 then
		return ecoCfg.OnlineRewards
	end
	return DEFAULT_ONLINE_TIERS
end

local function AutoRewards_Notify(msg)
	NotifyUI("Auto Reward", msg)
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
	if not running or panicTriggered then return false, "stopped" end
	if not AutoRewards_IsEnabled() then
		return false, "disabled"
	end
	if ActionLock.isBusy() then
		rewardDeferred = true
		return false, "deferred"
	end
	if rewardClaimBusy then
		rewardRetryPending = true
		return false, "busy"
	end
	rewardClaimBusy = true
	rewardRetryPending = false

	local okRun, didClaim = pcall(function()
		local rpEco = ReplicatedStorage:FindFirstChild("RPEconomy")
		local ecoReq = rpEco and rpEco:FindFirstChild("Request")
		if not (ecoReq and ecoReq:IsA("RemoteFunction")) then
			return false
		end

		local st = nil
		for _ = 1, 3 do
			if not running or panicTriggered then return false end
			local okSt, resSt = safeInvoke(ecoReq, 6, "rewards")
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

		local claimedAny = false
		local attemptedAny = false

		if st.dailyClaimedToday == false then
			attemptedAny = true
			for _ = 1, 3 do
				if not running or panicTriggered then break end
				task.wait(0.45)
				local okD, resD = safeInvoke(ecoReq, 6, "claimDaily")
				if okD and type(resD) == "table" and resD.ok == true then
					claimedAny = true
					AutoRewards_Notify(tostring(resD.msg or "รับรางวัล Daily Login สำเร็จ!"))
					break
				end
				task.wait(0.45)
			end
		end

		local pd = LocalPlayer:FindFirstChild("PlayerData")
		local secVal = pd and pd:FindFirstChild("OnlineSec")
		local maskVal = pd and pd:FindFirstChild("OnlineMask")
		local onlineSec = tonumber(st.onlineSec) or (secVal and tonumber(secVal.Value)) or 0
		local onlineMask = tonumber(st.onlineMask) or (maskVal and tonumber(maskVal.Value)) or 0

		local tiers = AutoRewards_GetConfigTiers()
		for i, tier in ipairs(tiers) do
			if not running or panicTriggered then break end
			local bit = bit32.lshift(1, i - 1)
			local reqSec = (tonumber(tier.min) or 0) * 60
			if bit32.band(onlineMask, bit) == 0 and reqSec > 0 and onlineSec >= reqSec then
				attemptedAny = true
				for _ = 1, 3 do
					if not running or panicTriggered then break end
					task.wait(0.45)
					local okO, resO = safeInvoke(ecoReq, 6, "claimOnline", i)
					if okO and type(resO) == "table" and resO.ok == true then
						onlineMask = bit32.bor(onlineMask, bit)
						claimedAny = true
						AutoRewards_Notify(tostring(resO.msg or ("รับรางวัลออนไลน์ขั้นที่ " .. tostring(i) .. " สำเร็จ!")))
						break
					end
					task.wait(0.45)
				end
			end
		end

		-- Post-claim verification against server state
		if attemptedAny and running and not panicTriggered then
			task.wait(0.35)
			local okV, stV = safeInvoke(ecoReq, 6, "rewards")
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

	rewardClaimBusy = false
	if rewardRetryPending and running and not panicTriggered then
		task.delay(3.0, function()
			if running and not panicTriggered and AutoRewards_IsEnabled() then
				pcall(AutoRewards_TryOnce)
			end
		end)
	end
	return okRun and didClaim == true
end

local function AutoRewards_HookPlayerData()
	local function attachPd(pd)
		if not pd then return end
		local hooked = {}
		local function checkOnlineNow()
			if not running or panicTriggered or not AutoRewards_IsEnabled() then return end
			if rewardClaimBusy then
				rewardRetryPending = true
				return
			end
			local secVal = pd:FindFirstChild("OnlineSec")
			local maskVal = pd:FindFirstChild("OnlineMask")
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
		local function tryAttachVal(obj)
			if obj and obj:IsA("ValueBase") and (obj.Name == "OnlineSec" or obj.Name == "OnlineMask") and not hooked[obj] then
				hooked[obj] = true
				table.insert(connections, obj.Changed:Connect(checkOnlineNow))
			end
		end
		tryAttachVal(pd:FindFirstChild("OnlineSec"))
		tryAttachVal(pd:FindFirstChild("OnlineMask"))
		table.insert(connections, pd.ChildAdded:Connect(tryAttachVal))
	end

	local pd = LocalPlayer:FindFirstChild("PlayerData")
	if pd then
		attachPd(pd)
	else
		table.insert(connections, LocalPlayer.ChildAdded:Connect(function(c)
			if c.Name == "PlayerData" then
				attachPd(c)
			end
		end))
	end
end

AutoRewards_HookPlayerData()

task.spawn(function()
	while running and not panicTriggered do
		task.wait(15)
		if running and not panicTriggered and AutoRewards_IsEnabled() then
			pcall(AutoRewards_TryOnce)
		end
	end
end)

local transferRetryScheduled = false
local transferDebouncePending = false

AutoTransfer_RequestCheck = function(reason)
	if not running or panicTriggered then return end
	local tCfg = AutoTransfer_GetConfig()
	if not tCfg then return end
	if transferDebouncePending then return end
	transferDebouncePending = true
	task.delay(0.8, function()
		transferDebouncePending = false
		if not running or panicTriggered then return end
		local ok, err = AutoTransfer_TryOnce()
		if not ok and err ~= "disabled" and err ~= "stopped" and err ~= "below_threshold_or_keep" and err ~= "insufficient_keep"
			and err ~= "invalid_id_bank" and err ~= "invalid_transfer_username" and err ~= "username_mismatch" and err ~= "id_bank_mismatch"
			and err ~= "own_account" and err ~= "ไม่พบบัญชีนี้" and err ~= "นี่คือบัญชีของคุณเอง" then
			if not transferRetryScheduled then
				transferRetryScheduled = true
				task.delay(3.2, function()
					transferRetryScheduled = false
					if running and not panicTriggered then
						AutoTransfer_RequestCheck("retry:" .. tostring(err))
					end
				end)
			end
		end
	end)
end

do
	local pd = LocalPlayer:FindFirstChild("PlayerData")
	local bv = pd and pd:FindFirstChild("Bank")
	if bv and bv:IsA("ValueBase") then
		table.insert(connections, bv.Changed:Connect(function()
			AutoTransfer_RequestCheck("bank_val")
		end))
	end
end
task.spawn(function()
	while running do
		task.wait(10)
		if running and not panicTriggered then
			AutoTransfer_RequestCheck("periodic")
		end
	end
end)

local VirtualUser = game:GetService("VirtualUser")
local UserInputService = game:GetService("UserInputService")
local lastRealInputAt = os.clock()
table.insert(connections, UserInputService.InputBegan:Connect(function(_, gp)
	if not gp then
		lastRealInputAt = os.clock()
	end
end))
table.insert(connections, LocalPlayer.Idled:Connect(function()
	if running and (os.clock() - lastRealInputAt) > 60 then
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

if Window and Window.CreateTab then
	if Window.CreateSection then
		Window:CreateSection({ name = "Main" })
	end

	local GeneralTab = Window:CreateTab({
		name = "General",
		icon = "lucide:zap",
	})

	GeneralTab:CreateSection({ name = "Auto Farm (Fishing)" })

	local AutoFarmToggle = GeneralTab:CreateToggle({
		name = "Auto Farm",
		value = false,
		flag = "AutoFarmEnabled",
		callback = function(on)
			if on then
				AutoFarm_Start()
			else
				AutoFarm_Stop("user")
			end
		end,
	})

	local function formatFarmClock(totalSec)
		local s = math.max(0, math.floor(tonumber(totalSec) or 0))
		local hrs = math.floor(s / 3600)
		local mins = math.floor((s % 3600) / 60)
		local secs = s % 60
		if hrs > 0 then
			return string.format("%02d:%02d:%02d", hrs, mins, secs)
		end
		return string.format("%02d:%02d", mins, secs)
	end

	local StatusDisplay = GeneralTab.CreateText and GeneralTab:CreateText({
		name = "Farm Status",
		icon = "lucide:activity",
		text = "Status : Idle\nTime : 00:00\nCycles : 0 | Retry : 0/5",
	}) or nil

	if StatusDisplay then
		local lastStatusStr = ""
		task.spawn(function()
			while running do
				local elapsed = AutoState.sessionBaseElapsed or 0
				if AutoState.enabled and AutoState.sessionStartedAt > 0 then
					elapsed = elapsed + math.max(0, os.clock() - AutoState.sessionStartedAt)
				end
				local statusStr = AutoState.statusText ~= "" and AutoState.statusText or AutoState.phase
				if AutoState.travelInfo ~= "" and AutoState.enabled then
					statusStr = statusStr .. " (" .. AutoState.travelInfo .. ")"
				end
				local lines = {
					"Status : " .. tostring(statusStr),
					"Time : " .. formatFarmClock(elapsed) .. "  |  Cycles : " .. tostring(AutoState.cycles or 0),
					string.format("Step : %s  |  Retry : %d/%d", tostring(AutoState.currentStep or "IDLE"), tonumber(AutoState.stepRetry) or 0, tonumber(AutoState.stepMaxRetries) or 5),
				}
				if AutoState.lastError ~= "" then
					table.insert(lines, "Error : " .. tostring(AutoState.lastError))
				end
				local rendered = table.concat(lines, "\n")
				if rendered ~= lastStatusStr then
					lastStatusStr = rendered
					pcall(function()
						StatusDisplay:Set(rendered)
					end)
				end
				task.wait(0.4)
			end
		end)
	end

	getgenv()._DuckXSetFarmToggle = function(val)
		if AutoFarmToggle and AutoFarmToggle.Set then
			pcall(function() AutoFarmToggle:Set(val == true) end)
		end
	end

	local cachedCash = AutoFarm_GetCash()
	local cachedBank = 0
	do
		local pd = LocalPlayer:FindFirstChild("PlayerData")
		local bv = pd and pd:FindFirstChild("Bank")
		if bv and bv:IsA("ValueBase") then
			cachedBank = tonumber(bv.Value) or 0
		end
	end
	local lastShownTotal = cachedCash + cachedBank

	local MoneyStat = GeneralTab.CreateStat and GeneralTab:CreateStat({
		name = "ยอดเงินทั้งหมด",
		description = "เงินสด + ธนาคาร",
		icon = "lucide:wallet",
		prefix = "$",
		value = lastShownTotal,
		changeMode = "amount",
		changeBaseline = "initial",
		numberEasing = true,
	}) or nil

	if MoneyStat then
		local function refreshMoneyStat(fetchBank)
			cachedCash = AutoFarm_GetCash()
			if fetchBank then
				local b = AutoFarm_GetBank()
				if type(b) == "number" then
					cachedBank = b
				end
			end
			local total = cachedCash + cachedBank
			if total ~= lastShownTotal then
				lastShownTotal = total
				pcall(function()
					MoneyStat:Set(total)
				end)
			end
		end

		table.insert(connections, LocalPlayer:GetAttributeChangedSignal("Cash"):Connect(function()
			refreshMoneyStat(false)
		end))
		do
			local pd = LocalPlayer:FindFirstChild("PlayerData")
			local cv = pd and pd:FindFirstChild("Cash")
			if cv and cv:IsA("ValueBase") then
				table.insert(connections, cv.Changed:Connect(function()
					refreshMoneyStat(false)
				end))
			end
			local bv = pd and pd:FindFirstChild("Bank")
			if bv and bv:IsA("ValueBase") then
				table.insert(connections, bv.Changed:Connect(function()
					cachedBank = tonumber(bv.Value) or cachedBank
					AutoFarm_InvalidateBankCache()
					refreshMoneyStat(false)
				end))
			end
		end

		task.spawn(function()
			refreshMoneyStat(true)
			while running do
				task.wait(8)
				if not running then break end
				refreshMoneyStat(true)
			end
		end)
	end

	local MiscTab = Window:CreateTab({
		name = "Misc",
		icon = "lucide:send",
	})

	MiscTab:CreateSection({ name = "Webhook" })

	local WebhookInput = MiscTab:CreateInput({
		name = "Webhook URL",
		value = "",
		placeholder = "https://discord.com/api/webhooks/...",
		flag = "WebhookURL",
		callback = function(val)
			AutoState.webhookUrl = tostring(val or "")
		end,
	})

	MiscTab:CreateButton({
		name = "Test Webhook",
		callback = function()
			if WebhookInput and WebhookInput.value ~= nil then
				local live = tostring(WebhookInput.value or "")
				if live ~= "" then
					AutoState.webhookUrl = live
				end
			end
			task.spawn(function()
				local ok, err = AutoFarm_SendWebhook(true)
				NotifyUI("Webhook", ok and "ส่ง Test Webhook สำเร็จ" or ("ส่งไม่สำเร็จ: " .. tostring(err)))
			end)
		end,
	})

	MiscTab:CreateToggle({
		name = "Auto Webhook",
		value = false,
		flag = "AutoWebhook",
		callback = function(on)
			AutoState.autoWebhook = on == true
		end,
	})

	if Window.CreateSection then
		Window:CreateSection({ name = "Setting" })
	end

	local SettingsTab = Window:CreateTab({
		name = "Config",
		icon = "lucide:settings",
	})

	SettingsTab:CreateSection({ name = "UI Options" })

	SettingsTab:CreateToggle({
		name = "Notifications",
		value = true,
		flag = "NotificationsEnabled",
		callback = function(on)
			notificationsEnabled = on == true
		end,
	})

	SettingsTab:CreateButton({
		name = "Unload UI",
		callback = function()
			if getgenv and getgenv()._SaimaiHubCleanup then
				pcall(getgenv()._SaimaiHubCleanup)
			end
		end,
	})
else
	warn("[Saimai_Farm_Ore] Rayfield Gen2 Window not found — running headless API at getgenv().SaimaiAutoFarmOre")
end

local AutoAvatar_ShouldWaitOrRun

task.spawn(function()
	local lastWatchPhase = ""
	local phaseSince = os.clock()
	AutoState.lastProgressAt = os.clock()
	while running do
		if AutoState.enabled then
			if AutoAvatar_ShouldWaitOrRun then
				pcall(AutoAvatar_ShouldWaitOrRun)
			end
			local ok, err = pcall(AutoFarm_FishingTick)
			if not ok then
				AutoState.lastError = tostring(err)
				AutoState.phase = "ERROR"
				FishState.casting = false
				FishState.inGame = false
				FishState.activeToken = nil
				releaseAllBackgroundInputs()
				task.wait(0.6)
			else
				if AutoState.phase ~= lastWatchPhase or FishState.inGame or (os.clock() - FishState.lastCatchAt) < 25 then
					lastWatchPhase = AutoState.phase
					phaseSince = os.clock()
					AutoState.lastProgressAt = os.clock()
				local stallLimit = (AutoState.phase == "FISHING") and 35 or 90
				if AutoState.phase ~= lastWatchPhase or FishState.inGame or (os.clock() - FishState.lastCatchAt) < 25 then
					lastWatchPhase = AutoState.phase
					phaseSince = os.clock()
					AutoState.lastProgressAt = os.clock()
				elseif (os.clock() - phaseSince) > stallLimit and (os.clock() - (AutoState.lastProgressAt or 0)) > stallLimit then
					-- Mobile/PC anti-stall watchdog: recover cleanly without waiting 120s
					FishState.casting = false
					FishState.inGame = false
					FishState.activeToken = nil
					if AutoState.phase == "FISHING" then
						FishState.currentSpot = nil
					end
					AutoState.isEating = false
					AutoState.isGliding = false
					AutoState.lastError = "รีเซ็ตระบบอัตโนมัติ (Watchdog)"
					ActionLock.forceClear()
					releaseAllBackgroundInputs()
					phaseSince = os.clock()
					AutoState.lastProgressAt = os.clock()
				end
				task.wait(0.08)
			end
		else
			lastWatchPhase = ""
			phaseSince = os.clock()
			task.wait(0.25)
		end
	end
end)

local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local LOBBY_PLACE_ID = 94073499984480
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
local cachedLobbyServers = {}
local cachedLobbyAt = 0
local failedJobIds = {}
local lobbyFetchBusy = false

local function Emergency_IsArmed()
	return running and not panicTriggered and AutoState.enabled == true
end

local function Emergency_IsStaffPlayer(player)
	if not player or player == LocalPlayer then return false, nil end

	if game.CreatorType == Enum.CreatorType.User and game.CreatorId > 0 and player.UserId == game.CreatorId then
		return true, "CreatorId"
	end

	if (tonumber(player:GetAttribute("SM_A_Rank")) or 0) > 0 then
		return true, "SM_A_Rank"
	end
	if tostring(player:GetAttribute("SaimaiAdminRank") or "") ~= "" then
		return true, "SaimaiAdminRank"
	end
	if player:GetAttribute("SaimaiDutyRankAccess") == true then
		return true, "SaimaiDutyRankAccess"
	end
	if player:GetAttribute("SaimaiAdminUniform") == true then
		return true, "SaimaiAdminUniform"
	end
	if player:GetAttribute("SaimaiAdminFrozen") == true then
		return true, "SaimaiAdminFrozen"
	end
	if player:GetAttribute("SaimaiAllAgencyDuty") == true then
		return true, "SaimaiAllAgencyDuty"
	end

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

	if gInfo.rank >= 200 then
		return true, "GroupRank:" .. tostring(gInfo.rank)
	end
	if gInfo.role ~= "" then
		local rl = gInfo.role:lower()
		for _, kw in ipairs(STAFF_ROLE_KEYWORDS) do
			if rl:find(kw, 1, true) then
				return true, "GroupRole:" .. gInfo.role
			end
		end
	end

	return false, nil
end

local function Emergency_HttpGet(url)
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
	if okGet and type(raw) == "string" and raw ~= "" then
		return true, raw
	end
	return false, nil
end

local function Emergency_ResolveLobbyPlaceId()
	local targetPlaceId = LOBBY_PLACE_ID
	local okUni, rawUni = Emergency_HttpGet("https://games.roblox.com/v1/games?universeIds=" .. tostring(game.GameId))
	if okUni and type(rawUni) == "string" and rawUni ~= "" then
		local okDec, d = pcall(function() return HttpService:JSONDecode(rawUni) end)
		local parsed = okDec and type(d) == "table" and type(d.data) == "table" and d.data[1] and tonumber(d.data[1].rootPlaceId)
		if parsed and parsed > 0 then
			targetPlaceId = parsed
		end
	end
	return targetPlaceId
end

local function Emergency_FetchLobbyServers(placeId)
	local pid = placeId or LOBBY_PLACE_ID
	local list = {}
	local okApi, raw = Emergency_HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(pid))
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
		local sa = (a.maxPlayers - a.playing)
		local sb = (b.maxPlayers - b.playing)
		if sa ~= sb then return sa > sb end
		return a.playing < b.playing
	end)
	return list
end

local function Emergency_RefreshLobbyCache(force)
	if lobbyFetchBusy then return end
	if not force and #cachedLobbyServers > 0 and (os.clock() - cachedLobbyAt) < 45 then
		return
	end
	lobbyFetchBusy = true
	local ok, list = pcall(Emergency_FetchLobbyServers, LOBBY_PLACE_ID)
	if ok and type(list) == "table" and #list > 0 then
		cachedLobbyServers = list
		cachedLobbyAt = os.clock()
	end
	lobbyFetchBusy = false
end

local function Emergency_PickLobbyServer(servers)
	local valid = {}
	for _, srv in ipairs(servers) do
		if type(srv) == "table" and srv.id and srv.id ~= game.JobId and not failedJobIds[srv.id] then
			table.insert(valid, srv.id)
		end
	end
	if #valid == 0 then return nil end
	local topN = math.min(#valid, 8)
	return valid[math.random(1, topN)]
end

local function Emergency_RealmShift()
	local targetPlaceId = LOBBY_PLACE_ID
	local servers = cachedLobbyServers
	if #servers == 0 or (os.clock() - cachedLobbyAt) > 90 then
		servers = Emergency_FetchLobbyServers(targetPlaceId)
		if #servers == 0 then
			targetPlaceId = Emergency_ResolveLobbyPlaceId()
			servers = Emergency_FetchLobbyServers(targetPlaceId)
		end
	end

	local tpFailed = false
	local failedConn = TeleportService.TeleportInitFailed:Connect(function(_, teleportResult, errorMessage)
		tpFailed = true
		AutoState.lastError = "Hop retry: " .. tostring(teleportResult) .. " " .. tostring(errorMessage)
	end)

	for attempt = 1, 6 do
		local chosen = Emergency_PickLobbyServer(servers)
		if not chosen then
			servers = Emergency_FetchLobbyServers(targetPlaceId)
			chosen = Emergency_PickLobbyServer(servers)
		end
		if chosen then
			tpFailed = false
			failedJobIds[chosen] = true
			local okTp = pcall(function()
				TeleportService:TeleportToPlaceInstance(targetPlaceId, chosen, LocalPlayer)
			end)
			if okTp then
				local waitUntil = os.clock() + 3.5
				while not tpFailed and os.clock() < waitUntil do
					task.wait(0.1)
				end
			end
		else
			break
		end
	end

	pcall(function() failedConn:Disconnect() end)

	for _ = 1, 5 do
		pcall(function()
			TeleportService:Teleport(targetPlaceId, LocalPlayer)
		end)
		task.wait(2.5)
	end
end

RejoinLobbyAndResume = function(stepName, reason)
	if rejoinInProgress or panicTriggered then return end
	rejoinInProgress = true
	running = false
	local elapsed = AutoState.sessionBaseElapsed or 0
	if AutoState.sessionStartedAt > 0 then
		elapsed = elapsed + math.max(0, os.clock() - AutoState.sessionStartedAt)
	end
	AutoState.enabled = false
	AutoState.autoEat = false
	AutoState.fastRecovery = false
	AutoState.isGliding = false
	AutoState.phase = "REJOIN"
	AutoState.statusText = "Rejoining Lobby..."
	AutoState.travelInfo = "กำลังกลับ Lobby เพื่อรีจอยเข้าห้องใหม่..."
	AutoState.lastError = string.format("Rejoin [%s]: %s", tostring(stepName or "?"), tostring(reason or "retry_exhausted"))

	DuckX_SaveFarmResumeState({
		resumeFarm = true,
		reason = AutoState.lastError,
		cycles = AutoState.cycles or 0,
		sessionElapsed = elapsed,
	})
	NotifyUI("Rejoin Lobby", "ขั้นตอน " .. tostring(stepName) .. " ล้มเหลวครบ 5 ครั้ง กำลังกลับ Lobby...", 5)

	pcall(function() RunService:UnbindFromRenderStep("DuckX_Walk") end)
	pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
	pcall(releaseAllBackgroundInputs)
	pcall(clearVehicleNoclip)
	pcall(clearAntiBounceGuard)
	pcall(setBridgePillarsCollide, true)
	ActionLock.forceClear()
	FishState.casting = false
	FishState.inGame = false
	FishState.activeToken = nil

	if RPSet2Request then
		task.spawn(function()
			pcall(function() RPSet2Request:InvokeServer("fishStop") end)
		end)
	end

	task.spawn(function()
		local qtp = (type(queue_on_teleport) == "function" and queue_on_teleport)
			or (type(syn) == "table" and type(syn.queue_on_teleport) == "function" and syn.queue_on_teleport)
		if qtp and type(readfile) == "function" and type(isfile) == "function" and isfile("Saimai Town.luau") then
			local okR, src = pcall(readfile, "Saimai Town.luau")
			if okR and type(src) == "string" and src ~= "" then
				pcall(qtp, src)
			end
		end
		for _ = 1, 5 do
			pcall(function()
				TeleportService:Teleport(LOBBY_PLACE_ID, LocalPlayer)
			end)
			task.wait(2.5)
		end
	end)
end

local function Emergency_Trigger(player, reason)
	if panicTriggered then return end
	panicTriggered = true
	running = false
	AutoState.enabled = false
	AutoState.autoEat = false
	AutoState.fastRecovery = false
	AutoState.isGliding = false
	AutoState.travelInfo = ""
	AutoState.phase = "PANIC_HOP"
	AutoState.lastError = "Staff detected: " .. tostring(player and player.Name or "?") .. " (" .. tostring(reason) .. ")"
	pcall(DuckX_MarkCurrentRoomAvoided)

	pcall(function() RunService:UnbindFromRenderStep("DuckX_Walk") end)
	pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
	pcall(releaseAllBackgroundInputs)
	pcall(clearVehicleNoclip)
	pcall(clearAntiBounceGuard)
	pcall(setFishWoodBoxesCollide, true)
	pcall(setBridgePillarsCollide, true)
	FishState.casting = false
	FishState.inGame = false
	FishState.activeToken = nil

	pcall(function()
		local ch = LocalPlayer and LocalPlayer.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:Move(Vector3.zero, false)
			hum.WalkToPoint = Vector3.zero
		end
	end)

	task.spawn(function()
		pcall(function()
			if RPSet2Request then
				RPSet2Request:InvokeServer("fishStop")
			end
		end)
	end)

	task.spawn(Emergency_RealmShift)
end

local function Emergency_CheckAndTrigger(player)
	if not Emergency_IsArmed() then return end
	local hit, reason = Emergency_IsStaffPlayer(player)
	if hit and Emergency_IsArmed() then
		Emergency_Trigger(player, reason)
	end
end

Emergency_ScanAllPlayers = function()
	if not Emergency_IsArmed() then return end
	task.spawn(Emergency_RefreshLobbyCache, false)
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then
			task.spawn(Emergency_CheckAndTrigger, p)
		end
	end
end

local function Emergency_WatchPlayer(player)
	if not player or player == LocalPlayer then return end
	if Emergency_IsArmed() then
		task.spawn(Emergency_CheckAndTrigger, player)
	end
	for _, attrName in ipairs(STAFF_ATTRS) do
		table.insert(connections, player:GetAttributeChangedSignal(attrName):Connect(function()
			if Emergency_IsArmed() then
				Emergency_CheckAndTrigger(player)
			end
		end))
	end
end

for _, p in ipairs(Players:GetPlayers()) do
	Emergency_WatchPlayer(p)
end
table.insert(connections, Players.PlayerAdded:Connect(function(p)
	Emergency_WatchPlayer(p)
end))
table.insert(connections, Players.PlayerRemoving:Connect(function(p)
	if p then
		groupCacheByUserId[p.UserId] = nil
	end
end))

task.spawn(function()
	while running and not panicTriggered do
		if AutoState.enabled then
			Emergency_RefreshLobbyCache(false)
		end
		task.wait(60)
	end
end)

local function AutoAvatar_ParseOutfit()
	local raw = LocalPlayer:GetAttribute("SaimaiOutfitJson")
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local ok, decoded = pcall(function()
		return game:GetService("HttpService"):JSONDecode(raw)
	end)
	if ok and type(decoded) == "table" then
		return decoded
	end
	return nil
end

local function AutoAvatar_IsUndressed(dressingConfig)
	local st = AutoAvatar_ParseOutfit()
	if type(st) ~= "table" then
		return true
	end
	if (tonumber(st.shirt) or 0) ~= 0 then return false end
	if (tonumber(st.pants) or 0) ~= 0 then return false end
	if (tonumber(st.waistAcc) or 0) ~= 0 then return false end
	local multiKeys = { "hat", "faceAcc", "neckAcc", "backAcc" }
	for _, k in ipairs(multiKeys) do
		if type(dressingConfig.getSlotList) == "function" then
			local list = dressingConfig.getSlotList(st, k)
			if type(list) == "table" and #list > 0 then
				return false
			end
		else
			if (tonumber(st[k]) or 0) ~= 0 then return false end
			local lf = dressingConfig.getListFieldName and dressingConfig.getListFieldName(k)
			if lf and type(st[lf]) == "table" and #st[lf] > 0 then
				return false
			end
		end
	end
	return true
end

local function AutoAvatar_BuildRandomState(dressingConfig, baseState)
	local st = type(dressingConfig.defaultState) == "function" and dressingConfig.defaultState() or {}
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
		local cnt = type(dressingConfig.getPresetCount) == "function" and dressingConfig.getPresetCount(key, gender) or 0
		if cnt and cnt > 0 then
			return math.random(1, cnt)
		end
		return 0
	end

	-- Exclude gangShirt / gangPants; randomize all standard ClothingStore slots (1 item per slot)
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

	if type(dressingConfig.sanitizeState) == "function" then
		return dressingConfig.sanitizeState(st)
	end
	return st
end

local function AutoAvatar_FindNearestClothingStore(fromPos)
	local candidates = {}
	for _, child in ipairs(workspace:GetChildren()) do
		if child:IsA("Model") and child.Name:sub(1, 14) == "ClothingStore_" then
			local ok, cf = pcall(function()
				return child:GetBoundingBox()
			end)
			if ok and cf then
				table.insert(candidates, cf.Position)
			end
		end
	end
	if #candidates == 0 then
		candidates = {
			Vector3.new(6304.25, 640.60, -1572.84),
			Vector3.new(5635.08, 627.13, 1324.08),
		}
	end
	local bestPos = candidates[1]
	local bestDist = math.huge
	for _, p in ipairs(candidates) do
		local d = (p - fromPos).Magnitude
		if d < bestDist then
			bestDist = d
			bestPos = p
		end
	end
	return bestPos
end

local autoAvatarRunning = false
local function AutoAvatar_Run(force)
	if autoAvatarRunning or not running or panicTriggered then
		return false, "busy_or_stopped"
	end
	if game.PlaceId ~= 92008398898600 then
		return false, "wrong_place"
	end
	if LocalPlayer:GetAttribute("SaimaiDead") == true then
		return false, "dead"
	end

	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local dcMod = sharedFolder and sharedFolder:FindFirstChild("DressingConfig")
	local dressingRemote = ReplicatedStorage:FindFirstChild("SaimaiDressingRemote")
	if not (dcMod and dressingRemote and dressingRemote:IsA("RemoteFunction")) then
		return false, "missing_dressing_refs"
	end
	local okCfg, dressingConfig = pcall(require, dcMod)
	if not (okCfg and type(dressingConfig) == "table") then
		return false, "bad_dressing_config"
	end

	if not force and not AutoAvatar_IsUndressed(dressingConfig) then
		return false, "already_dressed"
	end

	local price = tonumber(dressingConfig.DressPrice) or 1000
	local curCash = AutoFarm_GetCash()
	local needWithdraw = 0
	if curCash < price then
		local need = price - curCash
		local bankBal = AutoFarm_GetBank()
		if bankBal < need then
			return false, "insufficient_cash"
		end
		needWithdraw = need
	end

	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum and hum.Health > 0) then
		return false, "no_character"
	end

	local avatarLock = ActionLock.acquire("AutoAvatar", 25)
	if not avatarLock then
		return false, "action_locked"
	end
	autoAvatarRunning = true
	local returnPos = hrp.Position
	local initCam = workspace.CurrentCamera
	local savedFOV = initCam and initCam.FieldOfView or 70
	local savedCamType = (initCam and initCam.CameraType ~= Enum.CameraType.Scriptable) and initCam.CameraType or Enum.CameraType.Custom

	if needWithdraw > 0 then
		local bestAtm = nil
		local bestAtmPos = Vector3.new(6540.27, 637.61, -337.35)
		local bestAtmDist = math.huge
		for _, atm in ipairs(CollectionService:GetTagged("SaimaiATM")) do
			local pp = atm:FindFirstChild("ATMPromptPart")
			local p
			if pp and pp:IsA("BasePart") then
				p = pp.Position + pp.CFrame.LookVector * 3.0
			elseif atm:IsA("BasePart") then
				p = atm.Position
			elseif atm:IsA("Model") then
				local okBox, cf = pcall(function() return atm:GetBoundingBox() end)
				if okBox and cf then p = cf.Position end
			end
			if p then
				local d = (p - returnPos).Magnitude
				if d < bestAtmDist then
					bestAtmDist = d
					bestAtmPos = p
					bestAtm = atm
				end
			end
		end
		local atmOk = SafeTP(bestAtmPos, { requireEnabled = false })
		if atmOk then
			task.wait(0.25)
			if bestAtm then
				local prompt = bestAtm:FindFirstChildWhichIsA("ProximityPrompt", true)
				if prompt then
					safeFirePrompt(prompt, false)
					task.wait(0.3)
				end
			end
			local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
			local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
			if bankReq and bankReq:IsA("RemoteFunction") then
				for wTry = 1, 3 do
					local okW, resW = safeInvoke(bankReq, 6, "withdraw", needWithdraw)
					if okW and type(resW) == "table" and resW.ok == true then
						break
					end
					if bestAtm then
						local prompt = bestAtm:FindFirstChildWhichIsA("ProximityPrompt", true)
						if prompt then
							safeFirePrompt(prompt, wTry > 1)
						end
					end
					task.wait(0.35)
				end
				task.wait(0.2)
			end
		end
		if AutoFarm_GetCash() < price then
			if LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") and running and not panicTriggered then
				SafeTP(returnPos, { requireEnabled = false })
			end
			autoAvatarRunning = false
			ActionLock.release(avatarLock)
			return false, "insufficient_cash"
		end
	end

	local function restoreAvatarCamera()
		local waitEnd = os.clock() + 1.0
		while LocalPlayer:GetAttribute("SaimaiDressingOpen") == true and os.clock() < waitEnd do
			task.wait(0.05)
		end
		if LocalPlayer:GetAttribute("SaimaiDressingOpen") == true then
			pcall(function() LocalPlayer:SetAttribute("SaimaiDressingOpen", false) end)
		end
		local cam = workspace.CurrentCamera
		if cam then
			cam.CameraType = savedCamType
			cam.FieldOfView = savedFOV
			local curHum = LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid")
			if curHum then
				cam.CameraSubject = curHum
			end
		end
	end

	local okAll, outErr = pcall(function()
		local curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
		if not curHrp then
			error("lost_hrp")
		end
		if type(dressingConfig.isInZone) ~= "function" or not dressingConfig.isInZone(curHrp.Position) then
			local storePos = AutoAvatar_FindNearestClothingStore(curHrp.Position)
			if (curHrp.Position - storePos).Magnitude > 10 then
				local tpOk, tpErr = SafeTP(storePos, { requireEnabled = false })
				if not tpOk then
					error("tp_store_failed:" .. tostring(tpErr))
				end
				task.wait(0.35)
			end
			curHrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
			if not curHrp then
				error("lost_hrp")
			end
			if type(dressingConfig.isInZone) == "function" and not dressingConfig.isInZone(curHrp.Position) then
				local tag = dressingConfig.ExtraZoneTag or "SaimaiDressingZone"
				local bestZone, bestD = nil, math.huge
				for _, z in ipairs(CollectionService:GetTagged(tag)) do
					if z:IsA("BasePart") then
						local d = (z.Position - curHrp.Position).Magnitude
						if d < bestD then
							bestD = d
							bestZone = z
						end
					end
				end
				if bestZone then
					local zOk, zErr = SafeTP(bestZone.Position, { requireEnabled = false })
					if not zOk then
						error("tp_zone_failed:" .. tostring(zErr))
					end
					task.wait(0.2)
				end
			end
		end

		local openOk, openRes
		for attempt = 1, 5 do
			openOk, openRes = safeInvoke(dressingRemote, 6, "open")
			if openOk and type(openRes) == "table" and openRes.ok == true then
				break
			end
			local msg = type(openRes) == "table" and tostring(openRes.msg or "") or ""
			if msg:find("ซ้ำ") then
				safeInvoke(dressingRemote, 4, "cancel")
				task.wait(1.6)
			elseif msg:find("ถี่") or openRes == "invoke_timeout" then
				task.wait(1.6)
			else
				task.wait(0.5)
			end
		end
		if not (openOk and type(openRes) == "table" and openRes.ok == true) then
			safeInvoke(dressingRemote, 4, "cancel")
			restoreAvatarCamera()
			error("open_failed:" .. tostring(type(openRes) == "table" and openRes.msg or openRes))
		end

		task.wait(0.8)
		local newState = AutoAvatar_BuildRandomState(dressingConfig, AutoAvatar_ParseOutfit())
		local confOk, confRes
		for cAttempt = 1, 5 do
			confOk, confRes = safeInvoke(dressingRemote, 6, "confirm", newState)
			if confOk and type(confRes) == "table" and (confRes.ok == true or confRes.noRetry == true) then
				break
			end
			local cMsg = type(confRes) == "table" and tostring(confRes.msg or "") or ""
			task.wait((cMsg:find("ถี่") or confRes == "invoke_timeout") and 1.6 or 0.4)
		end
		if not (confOk and type(confRes) == "table" and confRes.ok == true) then
			safeInvoke(dressingRemote, 4, "cancel")
			restoreAvatarCamera()
			error("confirm_failed:" .. tostring(type(confRes) == "table" and confRes.msg or confRes))
		end
	end)

	restoreAvatarCamera()
	if LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart") and running and not panicTriggered then
		SafeTP(returnPos, { requireEnabled = false })
	end
	restoreAvatarCamera()
	autoAvatarRunning = false
	ActionLock.release(avatarLock)

	if not okAll then
		return false, tostring(outErr)
	end
	return true
end

AutoAvatar_ShouldWaitOrRun = function()
	local waitGuard = os.clock() + 25
	while autoAvatarRunning and running and not panicTriggered and os.clock() < waitGuard do
		task.wait(0.1)
	end
	if not running or panicTriggered or game.PlaceId ~= 92008398898600 then return end
	if LocalPlayer:GetAttribute("SaimaiDead") == true then return end
	local sharedFolder = ReplicatedStorage:FindFirstChild("Shared")
	local dcMod = sharedFolder and sharedFolder:FindFirstChild("DressingConfig")
	local okCfg, dc = pcall(require, dcMod)
	if not (okCfg and type(dc) == "table") then return end
	if not AutoAvatar_IsUndressed(dc) then return end
	local price = tonumber(dc.DressPrice) or 1000
	if AutoFarm_GetCash() >= price or (AutoFarm_GetCash() + AutoFarm_GetBank()) >= price then
		pcall(AutoAvatar_Run, false)
	end
end

table.insert(connections, LocalPlayer:GetAttributeChangedSignal("Cash"):Connect(function()
	if not running or panicTriggered or autoAvatarRunning or AutoState.enabled or ActionLock.isBusy() then return end
	if (tonumber(LocalPlayer:GetAttribute("Cash")) or 0) >= 1000 then
		task.spawn(function()
			pcall(AutoAvatar_Run, false)
		end)
	end
end))

task.spawn(function()
	task.wait(1.5)
	-- 1) Prioritize Auto Random Avatar first
	if running and not panicTriggered then
		pcall(AutoAvatar_Run, false)
	end
	-- 2) Run Auto Rewards, then re-check Auto Avatar immediately if rewards gave enough cash
	if running and not panicTriggered and AutoRewards_IsEnabled() then
		pcall(AutoRewards_TryOnce)
		if running and not panicTriggered then
			pcall(AutoAvatar_Run, false)
		end
	end
	-- 3) Proceed to Auto Transfer
	if running and not panicTriggered then
		AutoTransfer_RequestCheck("startup")
	end
	-- 4) Auto-Resume Farm after Lobby Rejoin (if saved)
	if running and not panicTriggered and game.PlaceId == 92008398898600 then
		local resumeData = DuckX_LoadFarmResumeState()
		if resumeData then
			if getgenv and type(getgenv()._DuckXSetFarmToggle) == "function" then
				getgenv()._DuckXSetFarmToggle(true)
			end
			if not AutoState.enabled then
				AutoFarm_Start(resumeData)
			else
				AutoState.cycles = tonumber(resumeData.cycles) or AutoState.cycles
				AutoState.sessionBaseElapsed = tonumber(resumeData.sessionElapsed) or AutoState.sessionBaseElapsed
			end
		end
	end
end)

local function FPSBoost_Start()
	if type(setfpscap) == "function" then
		pcall(setfpscap, 60)
	end

	pcall(function()
		local r = settings().Rendering
		r.QualityLevel = Enum.QualityLevel.Level01
		r.MeshPartDetailLevel = Enum.MeshPartDetailLevel.Level01
	end)

	local Lighting = game:GetService("Lighting")
	pcall(function()
		Lighting.GlobalShadows = false
		Lighting.FogEnd = 9e9
		Lighting.EnvironmentDiffuseScale = 0
		Lighting.EnvironmentSpecularScale = 0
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
		end
	end
	for _, c in ipairs(Lighting:GetChildren()) do
		disableLightingChild(c)
	end
	table.insert(connections, Lighting.ChildAdded:Connect(disableLightingChild))

	local terrain = Workspace:FindFirstChildOfClass("Terrain")
	if terrain then
		pcall(function()
			terrain.Decoration = false
			terrain.WaterWaveSize = 0
			terrain.WaterWaveSpeed = 0
			terrain.WaterReflectance = 0
			terrain.WaterTransparency = 0
		end)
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
		elseif inst:IsA("SpecialMesh") then
			inst.TextureId = ""
		elseif inst:IsA("Decal") or inst:IsA("Texture") then
			inst.Transparency = 1
		elseif inst:IsA("ParticleEmitter") or inst:IsA("Trail") or inst:IsA("Beam") or inst:IsA("Smoke") or inst:IsA("Fire") or inst:IsA("Sparkles") then
			inst.Enabled = false
		elseif inst:IsA("PointLight") or inst:IsA("SpotLight") or inst:IsA("SurfaceLight") then
			inst.Enabled = false
		end
	end

	task.spawn(function()
		local all = Workspace:GetDescendants()
		for i = 1, #all do
			if not running then return end
			optimizeVisualInstance(all[i])
			if (i % 250) == 0 then
				task.wait()
			end
		end
	end)

	local pendingQueue = {}
	local queueHead = 1
	local drainConn = nil
	local function drainQueue()
		local count = 0
		local n = #pendingQueue
		while queueHead <= n and count < 150 do
			if not running then break end
			local obj = pendingQueue[queueHead]
			pendingQueue[queueHead] = nil
			queueHead = queueHead + 1
			optimizeVisualInstance(obj)
			count = count + 1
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

	table.insert(connections, Workspace.DescendantAdded:Connect(function(inst)
		if not running then return end
		table.insert(pendingQueue, inst)
		if not drainConn then
			drainConn = RunService.Heartbeat:Connect(drainQueue)
		end
	end))
	table.insert(connections, {
		Disconnect = function()
			if drainConn then
				pcall(function() drainConn:Disconnect() end)
				drainConn = nil
			end
			pendingQueue = {}
		end,
	})
end

FPSBoost_Start()

if getgenv then
	getgenv().SaimaiAutoFarmOre = {
		Start = AutoFarm_Start,
		Stop = AutoFarm_Stop,
		SafeTP = SafeTP,
		RefreshCoords = RefreshAllCoords,
		GetCoords = function() return Coords end,
		GetState = function() return AutoState end,
		RunAutoAvatar = AutoAvatar_Run,
		IsUndressed = AutoAvatar_IsUndressed,
		BuildRandomOutfit = AutoAvatar_BuildRandomState,
	}

	getgenv()._SaimaiFarmOreCleanup = function()
		running = false
		pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
		AutoFarm_Stop("cleanup")
		destroyFishPlatform()
		setBridgePillarsCollide(true)
		for _, conn in ipairs(connections) do
			pcall(function() conn:Disconnect() end)
		end
		connections = {}
	end
end
end

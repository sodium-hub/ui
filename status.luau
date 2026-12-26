repeat task.wait() until game:IsLoaded()

local _duckEnv = (type(getgenv) == "function" and getgenv()) or _G
_duckEnv.DuckX_CONFIG = _duckEnv.DuckX_CONFIG or {
	room_type = {"Roleplay"},
	room_number = 150,
	Transfer_Bank = "924-8-23436-9",
	Transfer_Name = "sodium8883",
	Auto_Transfer = true,
	Transfer_At = 25000,
	Transfer_Keep = 6000,
	Auto_Reward = true,
}

local DUCKX_AVOID_FILE = "duckx_room_avoid.json"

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
	isGliding = false,
	travelInfo = "",
	phase = "IDLE",
	cycles = 0,
	lastError = "",
	lastCashGain = 0,
	webhookUrl = "",
	autoWebhook = false,
	lastTransferAt = 0,
	lastNoCashEatAt = 0,
}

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

local function RetryUntil(opts)
	local interval = tonumber(opts.interval) or 0.6
	local reqEnabled = (opts.requireEnabled ~= false)
	local reqAlive = (opts.requireAlive ~= false)
	local attempt = 0
	while running and not panicTriggered do
		if reqEnabled and not AutoState.enabled then
			return false, "disabled"
		end
		if reqAlive and not AutoFarm_IsAlive() then
			return false, "dead"
		end
		attempt = attempt + 1
		local ok, res = opts.action(attempt)
		local verified, reason = opts.verify(ok, res)
		if verified then
			AutoState.lastError = ""
			return true, res
		end
		if reason == "fatal" then
			return false, res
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

local function refreshSaimaiCamBridge()
	if not TPBridge.camRenderFn and (os.clock() - TPBridge.camRenderScannedAt) >= 15 and type(getgc) == "function" and debug.getinfo and debug.getupvalues then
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
							break
						end
					end
				end
			end
		end
	end
end

local function resetSaimaiFallTracker(hrp, skipBridgeScan)
	if not skipBridgeScan then
		refreshSaimaiCamBridge()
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

pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
RunService:BindToRenderStep("DuckX_TPFallGuard", Enum.RenderPriority.Camera.Value, function()
	if os.clock() > TPBridge.fallGuardUntil then
		return
	end
	local ch = LocalPlayer.Character
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if hrp and hrp.Parent then
		resetSaimaiFallTracker(hrp, true)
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
	local targetY = math.max(destroyY + 120, pos.Y - 35)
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
		hum.Sit = false
		task.wait(0.08)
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
	TPBridge.fallGuardUntil = math.max(TPBridge.fallGuardUntil, os.clock() + 3.0)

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
		end

		local endWait = (lastRagdollEndAt + 0.30) - os.clock()
		local cdLeft = math.max(endWait, (lastRagdollDiveAt + 4.65) - os.clock())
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
					task.wait(0.05)
				end
			end
		end

		AutoState.isGliding = true
		AutoState.travelInfo = "⚡ SafeTP..."

		local ragOk = (ch:GetAttribute("SaimaiRagdoll") == true and (os.clock() - lastRagdollDiveAt) < 0.7)
		local preSavedCollide = nil
		local origPos = hrp.Position

		if not ragOk then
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
					local clearDeadline = os.clock() + 1.5
					while running and ch.Parent and hrp.Parent and hum.Health > 0 and os.clock() < clearDeadline do
						if opts.requireEnabled and not AutoState.enabled then break end
						if not isInSafeZone(hrp) then break end
						RunService.Heartbeat:Wait()
					end
					if running and ch.Parent and hrp.Parent and hum.Health > 0 and not isInSafeZone(hrp) then
						RemoteGate.waitCooldown("ragdollDive", 0.35)
						pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
						local waitRagEnd = os.clock() + 0.55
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
					RemoteGate.waitCooldown("ragdollDive", 0.35)
					pcall(function() CombatRemote:FireServer("ragdollDive", {}) end)
					local tryDeadline = os.clock() + 0.45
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
				task.wait(0.30)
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
			TPBridge.fallGuardUntil = os.clock() + 5.8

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
					AutoState.travelInfo = "⚡ SafeTP..."
					local holdEnd = os.clock() + (opts.holdSeconds or 1.95)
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
						zeroVelocity(ch, hrp)
					end

					local verifyEnd = os.clock() + 0.55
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

			if ok and ch.Parent and hrp.Parent and hum.Health > 0 then
				local groundRefY = findSafeGroundPos(ch, goalPos).Y
				local postDistXZ = (Vector2.new(hrp.Position.X - goalPos.X, hrp.Position.Z - goalPos.Z)).Magnitude
				local acceptXZ = opts.arriveRadius and math.max(opts.arriveRadius + 0.75, 1.8) or 8.0
				if (postDistXZ <= acceptXZ and math.abs(hrp.Position.Y - groundRefY) <= 5.0) or (opts.stopCheck and opts.stopCheck(hrp.Position)) then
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

local AutoFarm_CheckAndEat
local AutoTransfer_RequestCheck

local function FarmSell_InvokeWithConfirm(action, arg1, arg2)
	local ok, res
	for _ = 1, 3 do
		RemoteGate.waitCooldown("farmSell", 0.38)
		ok, res = pcall(function()
			return FarmSellRemote:InvokeServer(action, arg1, arg2)
		end)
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
		ok, res = pcall(function()
			return FarmSellRemote:InvokeServer(action, arg1, arg2, token)
		end)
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

local function findNearestFuelStationPos(refPos)
	local candidates = {}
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
	if #candidates == 0 then
		candidates = KNOWN_FUEL_POS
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
		local okTP = SafeTP(pos, { requireEnabled = true, arriveRadius = 6 })
		if not okTP or not AutoState.enabled then return nil end
	end
	task.wait(0.15)
	local function firePrompt()
		if type(fireproximityprompt) == "function" then
			pcall(function() fireproximityprompt(pp) end)
		end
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
	local deadline = os.clock() + 4.5
	local vehName = LocalPlayer.Name .. "sVehicle"
	while os.clock() < deadline and AutoState.enabled and running do
		local veh = Workspace:FindFirstChild(vehName)
		if veh and (veh ~= oldVeh or not isVehicleInWater(veh)) then
			return veh
		end
		task.wait(0.15)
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
	-- Target spawner not streamed in yet; SafeTP straight to its known coordinates and wait for streaming
	local okTP = SafeTP(fallbackPos + Vector3.new(0, 3, 0), { requireEnabled = true, arriveRadius = 8 })
	if not okTP or not AutoState.enabled then return nil, gName, src end
	local deadline = os.clock() + 3.0
	while os.clock() < deadline and AutoState.enabled and running do
		sp = getSpawnerMeta(sourceType)
		if sp then return sp, gName, src end
		task.wait(0.15)
	end
	return getSpawnerMeta(sourceType)
end

local function findAndSpawnFastestVehicle(forceRespawn)
	local vehName = LocalPlayer.Name .. "sVehicle"
	local existing = Workspace:FindFirstChild(vehName)
	if existing and not forceRespawn and not isVehicleInWater(existing) then
		return existing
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
			for _, e in ipairs(readSpawnerMenuEntries(igui, isp, igName, isrc)) do
				table.insert(allCars, e)
			end
			openSource = isrc
			openGui = igui
		end
	end

	table.sort(allCars, function(a, b) return (a.speed or 0) > (b.speed or 0) end)

	for _, entry in ipairs(allCars) do
		if not (AutoState.enabled and running) then
			if openGui then closeGarageMenu(openGui) end
			return nil
		end
		if entry.interactable then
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
				return veh
			end
		end
	end

	if openGui then closeGarageMenu(openGui) end
	return nil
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
	for attempt = 1, 2 do
		local okOpen, accountOrErr, balance, receipt = openNearestVending(VendingReq, { requireEnabled = true }, 1200)
		if not okOpen then
			closeVendingUI(VendingReq)
			AutoState.lastError = "เปิดตู้ซื้อกล่องซ่อมไม่สำเร็จ: " .. tostring(accountOrErr)
		elseif (tonumber(balance) or 0) < 1200 then
			closeVendingUI(VendingReq)
			AutoState.lastError = "เงินไม่พอซื้อกล่องซ่อมรถ (ต้องการ 1,200)"
			return false
		else
			local okBuy, resBuy = pcall(function()
				return VendingReq:InvokeServer("buy", { { id = "CarRepairKit", qty = 1 } }, accountOrErr, receipt)
			end)
			closeVendingUI(VendingReq)
			task.wait(0.15)
			if (okBuy and type(resBuy) == "table" and resBuy.ok == true) or AutoFarm_Count("CarRepairKit") > 0 then
				return true
			end
			AutoState.lastError = "ซื้อกล่องซ่อมไม่สำเร็จ: " .. tostring(type(resBuy) == "table" and resBuy.msg or attempt)
		end
		task.wait(0.35)
	end
	return AutoFarm_Count("CarRepairKit") > 0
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
		SafeTP(bayPart.Position + Vector3.new(0, 2, 0), { requireEnabled = true, arriveRadius = 4 })
		task.wait(0.2)
	end

	local maxLimit = AutoFarm_GetLimit("CarFuelCan") or 5
	wantCount = math.min(wantCount, maxLimit)
	local boughtAny = false
	for attempt = 1, wantCount + 3 do
		if AutoFarm_Count("CarFuelCan") >= wantCount then
			return true
		end
		if not (AutoState.enabled and running) then break end
		local okCall, res = pcall(function()
			return buyRem:InvokeServer("buy")
		end)
		task.wait(0.25)
		if okCall and type(res) == "table" and res.ok == true then
			boughtAny = true
		elseif okCall and type(res) == "table" and res.ok == false then
			local msg = tostring(res.msg or "")
			AutoState.lastError = "ซื้อถังน้ำมันไม่สำเร็จ: " .. msg
			if msg:find("ช่องเติมน้ำมัน", 1, true) then
				bayPart = findNearestOilStationPart(LocalPlayer.Character and LocalPlayer.Character:GetPivot().Position or fuelPos)
				if bayPart then
					SafeTP(bayPart.Position + Vector3.new(0, 2, 0), { requireEnabled = true, arriveRadius = 3 })
					task.wait(0.2)
				end
			elseif msg:find("เงิน", 1, true) or msg:find("เต็ม", 1, true) then
				break
			end
		end
	end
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
		for attempt = 1, 2 do
			if not (AutoState.enabled and running) then return false end
			AutoState.travelInfo = string.format("รถใกล้พัง (%d%%) กำลังซื้อกล่องซ่อมและซ่อมรถ...", getVehicleHealthPct(veh, FishState.cachedCarEngPct))
			if not buyCarRepairKitIfMissing() then
				return false
			end
			useCarToolOnVehicle(veh, "CarRepairKit")
			local newHp = getVehicleHealthPct(veh, 100)
			FishState.cachedCarEngPct = newHp
			if newHp >= 80 then
				break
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
		end

		local tries = 0
		while getVehicleFuelPct(veh, fuelPct) < 80 and tries < 4 and AutoState.enabled and running do
			tries = tries + 1
			AutoState.travelInfo = string.format("น้ำมันต่ำ (%d%%) กำลังเติมให้ >= 80%%...", getVehicleFuelPct(veh, fuelPct))
			if AutoFarm_Count("CarFuelCan") < 1 then
				local seat = veh:FindFirstChildWhichIsA("VehicleSeat", true)
				if not buyFuelCanAtNearestStation(seat and seat.Position or SAFEZONE_HUB_POS, 1) then
					break
				end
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

	if hum.SeatPart ~= seat then
		if (hrp.Position - seat.Position).Magnitude > 14 then
			SafeTP(seat.Position + Vector3.new(3, 2, 0), { requireEnabled = true, arriveRadius = 6 })
		end
		pcall(function() seat:Sit(hum) end)
		local deadline = os.clock() + 2.5
		while os.clock() < deadline and hum.SeatPart ~= seat do
			local pp = seat:FindFirstChildWhichIsA("ProximityPrompt", true)
			if pp and type(fireproximityprompt) == "function" then
				pcall(function() fireproximityprompt(pp) end)
			end
			task.wait(0.15)
		end
	end

	if hum.SeatPart ~= seat then return nil end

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
			pcall(function() rem:FireServer(LocalPlayer.Name) end)
			task.wait(0.15)
		end
	end
	return seat
end

local function sendKeySafe(keyCode, vkCode, down)
	local vim = game:GetService("VirtualInputManager")
	local okVim = pcall(function()
		vim:SendKeyEvent(down, keyCode, false, game)
	end)
	if okVim then return end
	if down then
		if type(keypress) == "function" and vkCode then
			pcall(keypress, vkCode)
		end
	else
		if type(keyrelease) == "function" and vkCode then
			pcall(keyrelease, vkCode)
		end
	end
end

local function clearVehicleNoclip()
	if not FishState.noclipParts then return end
	for p in pairs(FishState.noclipParts) do
		if p and p.Parent then
			pcall(function() p.CanCollide = true end)
		end
	end
	FishState.noclipParts = {}
end

local function stepVehicleNoclip(veh, seat)
	FishState.noclipParts = FishState.noclipParts or {}
	local noclip = FishState.noclipParts
	local seatY = seat.Position.Y

	-- Other players' characters & other vehicles
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer and plr.Character then
			for _, d in ipairs(plr.Character:GetDescendants()) do
				if d:IsA("BasePart") and d.CanCollide then
					pcall(function() d.CanCollide = false end)
					noclip[d] = true
				end
			end
		end
	end
	for _, obj in ipairs(Workspace:GetChildren()) do
		if obj ~= veh and obj:IsA("Model") and obj.Name:sub(-8) == "sVehicle" then
			for _, d in ipairs(obj:GetDescendants()) do
				if d:IsA("BasePart") and d.CanCollide then
					pcall(function() d.CanCollide = false end)
					noclip[d] = true
				end
			end
		end
	end

	-- Nearby world obstacles above road/wheel surface
	local ov = OverlapParams.new()
	ov.FilterType = Enum.RaycastFilterType.Exclude
	local filter = { veh }
	if LocalPlayer.Character then table.insert(filter, LocalPlayer.Character) end
	ov.FilterDescendantsInstances = filter
	for _, p in ipairs(Workspace:GetPartBoundsInRadius(seat.Position, 38, ov)) do
		if p:IsA("BasePart") and p.CanCollide and p.Name ~= "Terrain" then
			local topY = p.Position.Y + p.Size.Y * 0.5
			local isFlatRoad = (p.Size.Y <= 4.5) and (p.Size.X >= 16 or p.Size.Z >= 16) and (p.Position.Y <= seatY + 0.4)
			if topY > (seatY - 0.6) and not isFlatRoad then
				pcall(function() p.CanCollide = false end)
				noclip[p] = true
			end
		end
	end
end

local function driveVehicleWithGpsTo(veh, seat, targetPos, stopRadius, storeModel)
	LocalPlayer:SetAttribute("SaimaiWaypointX", targetPos.X)
	LocalPlayer:SetAttribute("SaimaiWaypointZ", targetPos.Z)

	local gpsRoute = nil
	pcall(function()
		gpsRoute = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("GpsRoute"))
	end)

	local keyState = { W = false, S = false, A = false, D = false }
	local keyMap = {
		W = { Enum.KeyCode.W, 0x57 },
		S = { Enum.KeyCode.S, 0x53 },
		A = { Enum.KeyCode.A, 0x41 },
		D = { Enum.KeyCode.D, 0x44 },
	}
	local function setDriveKeys(w, s, a, d)
		local desired = { W = w == true, S = s == true, A = a == true, D = d == true }
		for k, v in pairs(desired) do
			if keyState[k] ~= v then
				keyState[k] = v
				sendKeySafe(keyMap[k][1], keyMap[k][2], v)
			end
		end
	end

	local vga = ReplicatedStorage:FindFirstChild("VehicleGarageAction")
	local vehName = LocalPlayer.Name .. "sVehicle"
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local stuckSince = nil
	local lastPulseAt = 0
	local lastStoreTryAt = 0
	local lastNoclipAt = 0
	local lastGpsResetAt = os.clock()
	local minDistSeen = math.huge
	local fellInWater = false
	local deadline = os.clock() + 90

	while AutoState.enabled and running and AutoFarm_IsAlive() and hum and hum.SeatPart == seat and Workspace:FindFirstChild(vehName) and os.clock() < deadline do
		if isVehicleInWater(veh, seat) then
			fellInWater = true
			break
		end
		if (os.clock() - lastNoclipAt) >= 0.08 then
			lastNoclipAt = os.clock()
			stepVehicleNoclip(veh, seat)
		end
		local pos = seat.Position
		-- Resolve Store4 exact InteractionPart position as soon as it streams in
		if not (storeModel and storeModel.Parent) then
			storeModel = findNearestSpawnerByPrefix("Store", targetPos, 250)
			if storeModel then
				local ip = storeModel:FindFirstChild("InteractionPart")
				targetPos = ip and ip.Position or storeModel:GetPivot().Position
			end
		end

		local distXZ = (Vector2.new(pos.X - targetPos.X, pos.Z - targetPos.Z)).Magnitude
		if distXZ < minDistSeen then
			minDistSeen = distXZ
		end
		AutoState.travelInfo = string.format("กำลังขับรถไปจุดเก็บรถ (%.0f studs)", distXZ)

		-- Try storing immediately once inside Store4 range
		if storeModel and distXZ <= 15.5 and (os.clock() - lastStoreTryAt) > 0.25 then
			lastStoreTryAt = os.clock()
			if vga then
				pcall(function() vga:FireServer("store", storeModel) end)
			end
		end

		if distXZ <= stopRadius then
			break
		end

		local horizVel = Vector3.new(seat.AssemblyLinearVelocity.X, 0, seat.AssemblyLinearVelocity.Z)
		local speed = horizVel.Magnitude

		-- Pinpoint final-approach velocity clamp (prevents sliding past Store4)
		if distXZ <= 28 and speed > 22 then
			local capped = horizVel.Unit * 22
			seat.AssemblyLinearVelocity = Vector3.new(capped.X, seat.AssemblyLinearVelocity.Y, capped.Z)
			speed = 22
		end

		-- Overshoot guard: if we passed target within 35 studs and are moving away, stop cleanly
		if minDistSeen < 35 and distXZ > (minDistSeen + 6) and speed > 6 then
			setDriveKeys(false, false, false, false)
			seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
			minDistSeen = (Vector2.new(seat.Position.X - targetPos.X, seat.Position.Z - targetPos.Z)).Magnitude
		end

		-- Keep GPS mark alive while > 30 studs; within 85 studs steer directly to Store4 (no GPS dependency)
		local nextWp = targetPos
		if distXZ > 85 and gpsRoute and type(gpsRoute.path3) == "function" then
			local path = gpsRoute.path3()
			if (not path or #path < 2) and (os.clock() - lastGpsResetAt) > 2.0 then
				lastGpsResetAt = os.clock()
				LocalPlayer:SetAttribute("SaimaiWaypointX", targetPos.X)
				LocalPlayer:SetAttribute("SaimaiWaypointZ", targetPos.Z)
			end
			if type(path) == "table" and #path >= 2 then
				local bestIdx, bestD = 1, math.huge
				for i, wp in ipairs(path) do
					local d = (Vector2.new(wp.X - pos.X, wp.Z - pos.Z)).Magnitude
					if d < bestD then
						bestD = d
						bestIdx = i
					end
				end
				for j = bestIdx, #path do
					local wp = path[j]
					if (Vector2.new(wp.X - pos.X, wp.Z - pos.Z)).Magnitude >= 24 then
						nextWp = wp
						break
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
				if dotFwd < -0.25 then
					s = true
					if dotRight > 0.1 then
						a = true
					elseif dotRight < -0.1 then
						d = true
					end
				else
					-- Progressive speed envelope so fast cars decelerate smoothly and stop in 1 pass
					local maxCruise = 999
					if distXZ < 18 then
						maxCruise = 11
					elseif distXZ < 40 then
						maxCruise = 18
					elseif distXZ < 85 then
						maxCruise = 32
					elseif distXZ < 150 then
						maxCruise = 55
					elseif distXZ < 240 then
						maxCruise = 85
					end
					local hardBrake = speed > (maxCruise + 10)
					local coastSlow = speed > maxCruise
					local sharpTurnSlow = (math.abs(dotRight) > 0.65 and speed > 62)
					if hardBrake then
						s = true
					else
						w = not (coastSlow or sharpTurnSlow)
					end
					if dotRight > 0.12 then
						d = true
					elseif dotRight < -0.12 then
						a = true
					end
				end
			end
		end
		setDriveKeys(w, s, a, d)

		if seat.AssemblyLinearVelocity.Magnitude < 2.5 then
			if (w or s) and (os.clock() - (lastPulseAt or 0)) > 0.45 then
				lastPulseAt = os.clock()
				if w then
					sendKeySafe(keyMap.W[1], keyMap.W[2], false)
					task.wait(0.03)
					sendKeySafe(keyMap.W[1], keyMap.W[2], true)
				elseif s then
					sendKeySafe(keyMap.S[1], keyMap.S[2], false)
					task.wait(0.03)
					sendKeySafe(keyMap.S[1], keyMap.S[2], true)
				end
			end
			if not stuckSince then
				stuckSince = os.clock()
			elseif os.clock() - stuckSince > 1.4 then
				setDriveKeys(false, true, not keyState.A, keyState.A)
				task.wait(0.65)
				stuckSince = nil
			end
		else
			stuckSince = nil
		end

		task.wait(0.03)
	end

	-- Dead-stop on arrival so vehicle parks squarely inside Store4 range
	if seat and seat.Parent then
		seat.AssemblyLinearVelocity = Vector3.new(0, seat.AssemblyLinearVelocity.Y, 0)
	end
	setDriveKeys(false, false, false, false)
	clearVehicleNoclip()
	LocalPlayer:SetAttribute("SaimaiWaypointX", nil)
	LocalPlayer:SetAttribute("SaimaiWaypointZ", nil)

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
	if minDistSeen <= 20 and hum and hum.SeatPart ~= seat then
		local storeWait = os.clock() + 0.55
		while os.clock() < storeWait and Workspace:FindFirstChild(vehName) do
			task.wait(0.05)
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
		local deadline = os.clock() + 1.4
		while os.clock() < deadline and Workspace:FindFirstChild(vehName) do
			task.wait(0.1)
		end
		if not Workspace:FindFirstChild(vehName) then
			break
		end
		task.wait(0.25)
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
									-- Verify there is open water 6 - 12 studs out in `dir`
									for _, wd in ipairs({ 8, 10, 6, 12 }) do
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

local function walkAndSprintTo(targetPos, arriveRadius)
	local ch = LocalPlayer.Character
	local hum = ch and ch:FindFirstChildOfClass("Humanoid")
	local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	if not (hum and hrp) then return false end

	local shifting = false
	local function setSprint(on)
		if on == shifting then return end
		shifting = on
		sendKeySafe(Enum.KeyCode.LeftShift, 0xA0, on)
	end

	local prevAutoRotate = hum.AutoRotate
	hum.AutoRotate = true
	local radius = arriveRadius or 2.5
	local PathfindingService = game:GetService("PathfindingService")

	local waypoints = {}
	local wpIdx = 1
	local function computeWaypoints()
		local path = PathfindingService:CreatePath({
			AgentRadius = 2.0,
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

	computeWaypoints()
	local arrived = false
	local bindName = "DuckX_Walk"
	pcall(function() RunService:UnbindFromRenderStep(bindName) end)
	RunService:BindToRenderStep(bindName, Enum.RenderPriority.Input.Value + 2, function()
		if not (AutoState.enabled and running and AutoFarm_IsAlive() and hrp and hrp.Parent and hum and hum.Parent) then
			pcall(function() hum:Move(Vector3.zero, false) end)
			return
		end
		local totalDiff = Vector3.new(targetPos.X - hrp.Position.X, 0, targetPos.Z - hrp.Position.Z)
		if totalDiff.Magnitude <= radius then
			arrived = true
			hum:Move(Vector3.zero, false)
			return
		end
		local wp = waypoints[wpIdx]
		if not wp then
			hum:Move(totalDiff.Unit, false)
			return
		end
		local wpDiff = Vector3.new(wp.Position.X - hrp.Position.X, 0, wp.Position.Z - hrp.Position.Z)
		local reachDist = (wpIdx < #waypoints) and 3.5 or radius
		if wpDiff.Magnitude <= reachDist then
			if wpIdx < #waypoints then
				wpIdx = wpIdx + 1
				wp = waypoints[wpIdx]
				if wp and wp.Action == Enum.PathWaypointAction.Jump then
					hum.Jump = true
				end
				wpDiff = Vector3.new(wp.Position.X - hrp.Position.X, 0, wp.Position.Z - hrp.Position.Z)
			else
				arrived = true
				hum:Move(Vector3.zero, false)
				return
			end
		end
		if wpDiff.Magnitude > 0.05 then
			hum:Move(wpDiff.Unit, false)
		end
	end)

	local deadline = os.clock() + 30
	local lastPos = hrp.Position
	local stuckSince = nil
	local recomputeAt = 0

	while not arrived and AutoState.enabled and running and AutoFarm_IsAlive() and os.clock() < deadline do
		local distXZ = (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude
		AutoState.travelInfo = string.format("กำลังเดิน+วิ่งไปจุดตกปลา (%.0f studs)", distXZ)
		if distXZ <= radius then
			arrived = true
			break
		end

		local stamina = tonumber(LocalPlayer:GetAttribute("Stamina")) or 100
		if stamina > 18 then
			setSprint(true)
		elseif stamina < 8 then
			setSprint(false)
		end

		if (hrp.Position - lastPos).Magnitude < 0.25 then
			if not stuckSince then
				stuckSince = os.clock()
			elseif os.clock() - stuckSince > 0.65 then
				hum.Jump = true
				if (os.clock() - recomputeAt) > 1.8 then
					recomputeAt = os.clock()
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
	setSprint(false)
	pcall(function() hum:Move(Vector3.zero, false) end)
	hum.AutoRotate = prevAutoRotate
	return (Vector2.new(hrp.Position.X - targetPos.X, hrp.Position.Z - targetPos.Z)).Magnitude <= (radius + 2.5)
end

local function AutoFarm_Stop(reason)
	pcall(function() RunService:UnbindFromRenderStep("DuckX_Walk") end)
	clearVehicleNoclip()
	AutoState.enabled = false
	AutoState.autoEat = false
	AutoState.isGliding = false
	AutoState.travelInfo = ""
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

local function AutoFarm_Start()
	if game.PlaceId ~= 92008398898600 then
		AutoState.lastError = "ต้องอยู่ในแมพ Roleplay (PlaceId 92008398898600)"
		AutoState.enabled = false
		AutoState.autoEat = false
		AutoState.phase = "IDLE"
		return
	end
	AutoState.lastError = ""
	FishState.casting = false
	FishState.inGame = false
	FishState.activeToken = nil
	FishState.currentSpot = nil
	FishState.consecutiveMisses = 0
	FishState.lastCastAt = 0
	FishState.lastCatchAt = 0
	AutoState.phase = "PREP"
	AutoState.autoEat = true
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

	if vendDist > 6.0 then
		local okTP, errTP = SafeTP(vendPos, bypassOpts or {})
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
		local okTP2, errTP2 = SafeTP(exactPos, bypassOpts or {})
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

	if AutoFarm_Count("RodLv1") >= 1 and AutoFarm_Count("Balt") > 0 then
		return true
	end

	local okRetry, errRetry = RetryUntil({
		name = "EnsureFishGear",
		interval = 0.8,
		action = function()
			local bagRod = AutoFarm_Count("RodLv1") >= 1
			local bagBait = AutoFarm_Count("Balt")
			if bagRod and bagBait > 0 then
				return true, "bag_ready"
			end

			RemoteGate.waitCooldown("fishState", 0.45)
			local ok, st = pcall(function() return RPSet2Request:InvokeServer("fishState") end)
			if not (ok and type(st) == "table" and st.ok ~= false and st.level ~= nil) then
				return false, "fishState_busy"
			end

			local hasRod = bagRod or (((st.rods or {})[1] or {}).owned == true) or (tonumber(st.rodLevel) or 0) >= 1
			local baitCount = math.max(bagBait, tonumber(((st.baits or {})[1] or {}).count) or tonumber(st.bait) or 0)
			if hasRod and baitCount > 0 then
				return true, "state_ready"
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
				task.wait(1.7)
				return false, "no_cash_for_rod"
			end
			if needBait > 0 and (money - (hasRod and 0 or 500)) < 20 then
				closeVendingUI(VendingReq)
				task.wait(1.7)
				return false, "no_cash_for_bait"
			end

			local vc = safeRequire(Shared and Shared:FindFirstChild("VendingConfig"))
			local maxPerTx = (vc and tonumber(vc.MaxQuantity)) or 99
			local boughtAny = false
			while running and AutoState.enabled and ((not hasRod) or (needBait > 0 and money >= 20)) do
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
				RemoteGate.waitCooldown("vendingBuy", 0.55)
				local okBuy, resBuy = pcall(function()
					return VendingReq:InvokeServer("buy", cart, account, receipt)
				end)
				if type(resBuy) == "table" and type(resBuy.receipt) == "string" then
					receipt = resBuy.receipt
				end
				if not (okBuy and type(resBuy) == "table" and resBuy.ok) then
					if not boughtAny then
						closeVendingUI(VendingReq)
						return false, tostring(type(resBuy) == "table" and resBuy.msg or "vending_buy_failed")
					end
					break
				end
				boughtAny = true
			end

			closeVendingUI(VendingReq)
			task.wait(0.35)
			return true, "bought"
		end,
		verify = function(ok, res)
			if not ok then
				return false, res
			end
			if AutoFarm_Count("RodLv1") >= 1 and AutoFarm_Count("Balt") > 0 then
				return true
			end
			return false, "gear_not_verified"
		end,
	})
	return okRetry, errRetry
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
	if not AutoFarm_HasAnyFish() then return true end
	if not AutoFarm_WaitReady(10) then return false end

	local cashBefore = AutoFarm_GetCash()
	local okSell = RetryUntil({
		name = "SellFish",
		interval = 0.6,
		action = function()
			if not AutoFarm_HasAnyFish() then
				return true, "empty"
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
			local okOpen, resOpen = pcall(function() return FarmSellRemote:InvokeServer("open") end)
			if not (okOpen and type(resOpen) == "table" and resOpen.ok) then
				return false, "sell_open_failed"
			end

			FarmSell_InvokeWithConfirm("sellAll", "fish")
			task.wait(0.35)
			if AutoFarm_HasAnyFish() then
				for _, id in ipairs(FISH_IDS) do
					if not (running and AutoState.enabled and AutoFarm_IsAlive()) then break end
					if AutoFarm_Count(id) > 0 then
						FarmSell_InvokeWithConfirm("sell", id, "all")
					end
				end
			end
			return true, "sold"
		end,
		verify = function(ok, res)
			if not ok then return false, res end
			if not AutoFarm_HasAnyFish() then
				return true
			end
			return false, "fish_remaining_after_sell"
		end,
	})

	if not okSell then
		return false
	end

	AutoState.lastCashGain = math.max(0, AutoFarm_GetCash() - cashBefore)
	AutoState.cycles = AutoState.cycles + 1
	if AutoState.autoWebhook then
		task.spawn(AutoFarm_SendWebhook, false, "Fishing", AutoState.lastCashGain)
	end
	if AutoTransfer_RequestCheck then
		AutoTransfer_RequestCheck("post_sell")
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
	if not (AutoState.enabled and AutoState.autoEat and running and AutoFarm_IsAlive()) then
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
	if (FishState.casting or FishState.inGame) and RPSet2Request then
		pcall(function() RPSet2Request:InvokeServer("fishStop") end)
		FishState.casting = false
		FishState.inGame = false
		FishState.activeToken = nil
	end

	while AutoState.enabled and AutoState.autoEat and running and AutoFarm_IsAlive() and AutoFarm_GetHunger() < 90 do
		if AutoFarm_Count("Coke") <= 0 then
			AutoState.travelInfo = "โค้กหมด กำลังไปซื้อที่ตู้..."
			local bought = AutoFarm_BuyCokeFromVending()
			if not bought or AutoFarm_Count("Coke") <= 0 then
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
		pcall(function() UseSkinItem:InvokeServer("Coke") end)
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
		clearAntiBounceGuard()
		if FishState.casting or FishState.inGame then
			pcall(function() RPSet2Request:InvokeServer("fishStop") end)
			FishState.casting = false
			FishState.inGame = false
			FishState.activeToken = nil
			task.wait(0.5)
		end
		if FishState.currentSpot then
			FishState.lastPillarIdx = FishState.currentSpot.pillarIdx or FishState.lastPillarIdx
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
	local inWater = (hum:GetState() == Enum.HumanoidStateType.Swimming) or (ch:GetAttribute("SaimaiInWater") == true)
	local alreadyInFishZone = (fz and fz:IsA("BasePart")) and (not RPSet2Config or RPSet2Config.inFishingZone(hrp.Position)) and (not inWater) and hrp.Position.Y >= 632.0
	local alreadyNearFishBridge = (not inWater) and hrp.Position.Y >= 632.0
		and (Vector2.new(hrp.Position.X - 7200, hrp.Position.Z + 125)).Magnitude <= 220
		and not Workspace:FindFirstChild(LocalPlayer.Name .. "sVehicle")

	if not alreadyInFishZone and not alreadyNearFishBridge then
		-- Step 1: Check existing vehicle or spawn fastest car directly (no SafeZone hub detour)
		local vehName = LocalPlayer.Name .. "sVehicle"
		local veh = Workspace:FindFirstChild(vehName)
		local forceRespawn = false
		if veh and isVehicleInWater(veh) then
			AutoState.travelInfo = "พบรถตกน้ำ กำลังไปพาวรถใหม่..."
			if hum.SeatPart then
				hum.Sit = false
				task.wait(0.15)
			end
			veh = nil
			forceRespawn = true
		end
		if not veh then
			AutoState.phase = "PREP_CAR"
			AutoState.travelInfo = "กำลังเช็ครถใน Garage & Impound..."
			veh = findAndSpawnFastestVehicle(forceRespawn)
		end

		if not veh then
			AutoState.lastError = "ไม่พบรถที่พาวได้ (Garage/Impound)"
			task.wait(1.5)
			return
		end

		-- Step 3: Check car health (<15% -> repair) and fuel (<20% -> refuel >= 80%)
		if not ensureVehicleReady(veh) then
			task.wait(1.5)
			return
		end
		if not (AutoState.enabled and running) then return end

		-- Step 4: Enter car, lock car, Mark GPS & drive to Store near Fishing Zone
		AutoState.phase = "DRIVE_TO_FISH"
		local seat = enterAndLockVehicle(veh)
		if not seat then
			AutoState.lastError = "ขึ้นรถไม่สำเร็จ"
			task.wait(1.0)
			return
		end

		local fzCenter = (fz and fz:IsA("BasePart")) and fz.Position or Vector3.new(7267, 634, -112)
		local storeModel = findNearestSpawnerByPrefix("Store", fzCenter, 300)
		local storePos = storeModel and (storeModel:FindFirstChild("InteractionPart") and storeModel.InteractionPart.Position or storeModel:GetPivot().Position) or FISH_STORE_POS

		local okDrive, driveReason = driveVehicleWithGpsTo(veh, seat, storePos, 9.5, storeModel)
		if not (AutoState.enabled and running) then return end
		if not okDrive then
			AutoState.travelInfo = (driveReason == "IN_WATER") and "รถตกน้ำ! กำลังกลับไปพาวรถใหม่..." or "ขับรถไม่สำเร็จ กำลังพาวรถใหม่..."
			local curCh = LocalPlayer.Character
			local curHum = curCh and curCh:FindFirstChildOfClass("Humanoid")
			if curHum and curHum.SeatPart then curHum.Sit = false end
			task.wait(0.4)
			return
		end

		-- Step 5: Store vehicle immediately (with retry/reverse if overshot) and Walk+Sprint to bridge spot
		AutoState.travelInfo = "กำลังเก็บรถเข้าการาจ..."
		local okStore, storeReason = storeVehicleAtNearestStore(storeModel, veh, seat, storePos)
		if not okStore and storeReason == "IN_WATER" then
			AutoState.travelInfo = "รถตกน้ำระหว่างเก็บรถ! กำลังกลับไปพาวรถใหม่..."
			task.wait(0.4)
			return
		end

		ch = LocalPlayer.Character
		hrp = ch and ch:FindFirstChild("HumanoidRootPart")
		hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if not (hrp and hum) then return end

		AutoState.phase = "WALK_TO_FISH"
		local standPos, waterPos = pickNearestUncrowdedBridgeSpot(hrp.Position)
		FishState.currentSpot = { stand = standPos, water = waterPos }
		walkAndSprintTo(standPos, 2.5)
		if not (AutoState.enabled and running) then return end
	end

	ch = LocalPlayer.Character
	hrp = ch and ch:FindFirstChild("HumanoidRootPart")
	hum = ch and ch:FindFirstChildOfClass("Humanoid")
	if not (hrp and hum) then return end

	if (not FishState.currentSpot or not FishState.currentSpot.stand) or isSpotCrowded(hrp.Position, 4.5) then
		local sPos, wPos = pickNearestUncrowdedBridgeSpot(hrp.Position)
		FishState.currentSpot = { stand = sPos, water = wPos }
		if (Vector2.new(hrp.Position.X - sPos.X, hrp.Position.Z - sPos.Z)).Magnitude > 3.0 then
			AutoState.phase = "WALK_TO_FISH"
			walkAndSprintTo(sPos, 2.5)
			if not (AutoState.enabled and running) then return end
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

	if ch:GetAttribute("SaimaiRagdoll") ~= true and (os.clock() - FishState.lastCastAt) > 0.65 and (os.clock() - FishState.lastCatchAt) > 0.25 then
		AutoState.phase = "FISHING"
		AutoState.travelInfo = "กำลังตกปลา..."
		FishState.lastCastAt = os.clock()
		local okCast, res = pcall(function() return RPSet2Request:InvokeServer("fishCast") end)
		if okCast and type(res) == "table" and res.ok then
			FishState.casting = true
			AutoState.lastError = ""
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
				task.wait(0.5)
			end
		end
	end
	task.wait(0.05)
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
						local centers = spec.centers or { 0.5 }
						local periods = spec.periods or { 2.2 }
						local period = tonumber(periods[1]) or 2.2
						local center = tonumber(centers[1]) or 0.5
						local halfTol = math.max(0.03, (tonumber(spec.zone) or 0.45) * 0.22)
						local phase = tonumber(spec.phase) or 0
						local startsAt = tonumber(spec.startsAt) or Workspace:GetServerTimeNow()
						local timeLimit = tonumber(spec.timeLimit) or 6

						while stillActive() and curToken do
							local t = Workspace:GetServerTimeNow() - startsAt
							if t > timeLimit then break end
							if t >= 0 and (t - lastTapT) >= 0.16 then
								local needle = (RPSet2Config and RPSet2Config.fishNeedle)
									and RPSet2Config.fishNeedle(t + phase, period)
									or math.abs((t / period) % 2 - 1)
								if math.abs(needle - center) <= halfTol then
									lastTapT = t
									local okTap, resTap = pcall(function()
										return RPSet2Request:InvokeServer("fishTap", curToken)
									end)
									if not stillActive() then return end
									if okTap and type(resTap) == "table" and resTap.ok then
										if resTap.retry then
											curToken = resTap.retry
											FishState.activeToken = curToken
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
	local cfg = _duckEnv and _duckEnv.DuckX_CONFIG
	if type(cfg) ~= "table" then
		return nil, "no_config"
	end
	if cfg.Auto_Transfer == false then
		return nil, "disabled"
	end
	local rawBank = cfg["Transfer_\224\184\186Bank"] or cfg.Transfer_Bank or cfg.Transfer_ID_Bank
	local acct = tostring(rawBank or ""):gsub("%D", "")
	if #acct ~= 10 then
		return nil, "invalid_id_bank"
	end
	local expectedName = cfg.Transfer_Name or cfg.Transfer_username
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
	local ok, res = pcall(function()
		return bankReq:InvokeServer("init")
	end)
	if ok and type(res) == "table" and res.ready == true and type(res.bank) == "number" then
		return math.floor(res.bank), nil, res
	end
	return nil, "bank_not_ready", nil
end

local function AutoTransfer_LookupAndVerify(bankReq, acct, expectedName)
	local okLk, lk = pcall(function()
		return bankReq:InvokeServer("lookup", "account", acct)
	end)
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

local function AutoTransfer_TryOnce()
	if not running then
		return false, "stopped"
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

		local feePct = (bankCfg and tonumber(bankCfg.TransferFeePercent)) or 0
		local rawExcess = bank - tCfg.minKeep
		local amount = (feePct <= 0) and rawExcess or math.floor(rawExcess / (1 + feePct / 100))
		amount = math.min(amount, maxPerTx)
		local fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
		while amount > 0 and (bank - amount - fee) < tCfg.minKeep do
			amount = amount - 1
			fee = (feePct <= 0) and 0 or math.ceil(amount * feePct / 100)
		end
		if amount < 1 or (bank - amount - fee) < tCfg.minKeep then
			return false, "insufficient_keep"
		end

		local phoneRemotes = ReplicatedStorage:FindFirstChild("PhoneRemotes")
		local bankReq = phoneRemotes and phoneRemotes:FindFirstChild("BankRequest")
		if not (bankReq and bankReq:IsA("RemoteFunction")) then
			return false, "no_bank_remote"
		end

		task.wait(0.4)
		local liveCfg = AutoTransfer_GetConfig()
		if not (running and liveCfg and liveCfg.acct == tCfg.acct) then
			return false, "disabled"
		end

		local lk, lkErr = AutoTransfer_LookupAndVerify(bankReq, tCfg.acct, tCfg.expectedName)
		if not lk then
			if lkErr == "id_bank_mismatch" or lkErr == "username_mismatch" or lkErr == "นี่คือบัญชีของคุณเอง" or lkErr == "ไม่พบบัญชีนี้" then
				transferBlockedTargets[targetKey] = lkErr
			end
			return false, lkErr
		end

		task.wait(0.4)
		liveCfg = AutoTransfer_GetConfig()
		if not (running and liveCfg and liveCfg.acct == tCfg.acct) then
			return false, "disabled"
		end

		AutoState.lastTransferAt = os.clock()
		local okTx, tx = pcall(function()
			return bankReq:InvokeServer("transfer", lk.token, lk.userId, amount, "")
		end)
		if okTx and type(tx) == "table" and tx.ok == true then
			local recLabel = lk.name and ("@" .. tostring(lk.name)) or tCfg.acct
			local remain = type(tx.bank) == "number" and math.floor(tx.bank) or (bank - amount - fee)
			NotifyUI("Auto Transfer", ("โอน $%s ให้ %s (%s) สำเร็จ (เหลือ $%s)"):format(AutoFarm_FormatNumber(amount), recLabel, tCfg.acct, AutoFarm_FormatNumber(remain)))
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
			local okSt, resSt = pcall(function()
				return ecoReq:InvokeServer("rewards")
			end)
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
				local okD, resD = pcall(function()
					return ecoReq:InvokeServer("claimDaily")
				end)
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
					local okO, resO = pcall(function()
						return ecoReq:InvokeServer("claimOnline", i)
					end)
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
			local okV, stV = pcall(function()
				return ecoReq:InvokeServer("rewards")
			end)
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

table.insert(connections, LocalPlayer:GetAttributeChangedSignal("Cash"):Connect(function()
	AutoTransfer_RequestCheck("cash_attr")
end))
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
table.insert(connections, LocalPlayer.Idled:Connect(function()
	if running then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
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

	GeneralTab:CreateToggle({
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

task.spawn(function()
	while running do
		if AutoState.enabled then
			local ok, err = pcall(AutoFarm_FishingTick)
			if not ok then
				AutoState.lastError = tostring(err)
				AutoState.phase = "ERROR"
				task.wait(0.6)
			else
				task.wait(0.08)
			end
		else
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

local function Emergency_Trigger(player, reason)
	if panicTriggered then return end
	panicTriggered = true
	running = false
	AutoState.enabled = false
	AutoState.autoEat = false
	AutoState.isGliding = false
	AutoState.travelInfo = ""
	AutoState.phase = "PANIC_HOP"
	AutoState.lastError = "Staff detected: " .. tostring(player and player.Name or "?") .. " (" .. tostring(reason) .. ")"
	pcall(DuckX_MarkCurrentRoomAvoided)

	pcall(function() RunService:UnbindFromRenderStep("DuckX_Walk") end)
	pcall(function() RunService:UnbindFromRenderStep("DuckX_TPFallGuard") end)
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

task.spawn(function()
	task.wait(1.5)
	if running and not panicTriggered and AutoRewards_IsEnabled() then
		pcall(AutoRewards_TryOnce)
	end
	if running and not panicTriggered then
		AutoTransfer_RequestCheck("startup")
	end
end)

if getgenv then
	getgenv().SaimaiAutoFarmOre = {
		Start = AutoFarm_Start,
		Stop = AutoFarm_Stop,
		SafeTP = SafeTP,
		RefreshCoords = RefreshAllCoords,
		GetCoords = function() return Coords end,
		GetState = function() return AutoState end,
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

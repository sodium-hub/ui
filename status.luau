--[[
  Duck X UI Library v1.0.0 (All-in-One Standalone)
  Built: 2026-12-21
  Modules: 34
  Description: Duck X UI Library
]]

local DuckXUI = (function()
	local __CACHE = {}
	local __LOADING = {}
	local __MODULES = {}

	local function __REQ(id)
		if __CACHE[id] ~= nil then
			return __CACHE[id]
		end
		if __LOADING[id] then
			error("[DuckX] Circular require detected: " .. tostring(id), 2)
		end
		local loader = __MODULES[id]
		if not loader then
			error("[DuckX] Missing bundled module: " .. tostring(id), 2)
		end
		__LOADING[id] = true
		local result = loader()
		__LOADING[id] = nil
		if result == nil then
			result = true
		end
		__CACHE[id] = result
		return result
	end

	__MODULES["src/themes/init"] = function()
		-- Theme & Accent system mapped 1:1 to Sodium mockup CSS variables

		local function hex(h)
			return Color3.fromHex(h)
		end

		local function blend(baseColor, overlayColor, alpha)
			return baseColor:Lerp(overlayColor, alpha)
		end

		local WHITE = Color3.new(1, 1, 1)
		local BLACK = Color3.new(0, 0, 0)

		local DARK_BASE = hex("#0a0a0d")
		local LIGHT_BASE = hex("#f8f8fb")
		local LIGHT_CARD_SURFACE = blend(LIGHT_BASE, WHITE, 0.66)

		local Accents = {
			Purple = hex("#8b5cf6"),
			Blue = hex("#3b82f6"),
			Pink = hex("#ec4899"),
			Green = hex("#22c55e"),
			Red = hex("#ef4444"),
		}

		local Themes = {
			Accents = Accents,
			AccentOrder = { "Purple", "Blue", "Pink", "Green", "Red" },
			Definitions = {
				Dark = {
					Name = "Dark",
					IsDark = true,

					WindowBg = DARK_BASE,
					WindowBorder = WHITE,
					WindowBorderTransparency = 0.91,

					Text = hex("#f4f4f5"),
					TextDim = hex("#a1a1aa"),
					TextFaint = hex("#71717a"),

					TabbarBg = blend(DARK_BASE, WHITE, 0.022),
					TabbarBorder = WHITE,
					TabbarBorderTransparency = 0.94,
					TabText = hex("#9b9ba4"),
					TabHoverBg = blend(DARK_BASE, WHITE, 0.04),
					TabActiveBg = blend(DARK_BASE, WHITE, 0.075),
					TabActiveBorder = WHITE,
					TabActiveBorderTransparency = 0.89,

					CardBg = blend(DARK_BASE, WHITE, 0.028),
					CardGradTop = blend(DARK_BASE, WHITE, 0.034),
					CardGradBottom = blend(DARK_BASE, WHITE, 0.012),
					CardBorder = WHITE,
					CardBorderTransparency = 0.93,
					CardBorderHoverTransparency = 0.83,
					SectionHeadHover = blend(DARK_BASE, WHITE, 0.045),

					Divider = WHITE,
					DividerTransparency = 0.94,
					RowHover = blend(DARK_BASE, WHITE, 0.038),

					ControlBg = blend(DARK_BASE, WHITE, 0.045),
					ControlHover = blend(DARK_BASE, WHITE, 0.075),
					ControlBorder = WHITE,
					ControlBorderTransparency = 0.915,

					InputBg = blend(DARK_BASE, WHITE, 0.035),
					InputBorder = WHITE,
					InputBorderTransparency = 0.92,
					InputFocusBorder = WHITE,
					InputFocusBorderTransparency = 0.78,

					ToggleOff = blend(DARK_BASE, WHITE, 0.15),
					ToggleOn = hex("#f4f4f5"),
					ToggleOnKnob = hex("#0c0c0f"),
					ToggleOffKnob = hex("#f4f4f5"),

					SliderTrack = blend(DARK_BASE, WHITE, 0.14),
					SliderFill = hex("#f4f4f5"),
					SliderThumb = WHITE,

					ButtonBg = blend(DARK_BASE, WHITE, 0.06),
					ButtonHover = blend(DARK_BASE, WHITE, 0.10),
					ButtonBorder = WHITE,
					ButtonBorderTransparency = 0.91,
					ButtonText = hex("#f4f4f5"),

					PrimaryBg = hex("#f4f4f5"),
					PrimaryHover = WHITE,
					PrimaryText = hex("#0a0a0d"),

					DangerBg = blend(DARK_BASE, hex("#ef4444"), 0.12),
					DangerHover = blend(DARK_BASE, hex("#ef4444"), 0.18),
					DangerBorder = hex("#ef4444"),
					DangerBorderTransparency = 0.76,
					DangerText = hex("#fca5a5"),

					PopoverBg = hex("#131317"),
					PopoverBorder = WHITE,
					PopoverBorderTransparency = 0.90,

					CodeHeadBg = hex("#121216"),
					StatusbarBorder = WHITE,
					StatusbarBorderTransparency = 0.94,

					OverlayBg = hex("#040408"),
					OverlayTransparency = 0.45,

					ChevronBg = blend(DARK_BASE, WHITE, 0.045),
					ChevronBorder = WHITE,
					ChevronBorderTransparency = 0.915,

					IslandBg = BLACK,
					IslandBorder = WHITE,
					IslandBorderTransparency = 0.90,
					IslandText = WHITE,
					IslandSub = Color3.fromRGB(165, 165, 175),
					IslandLiveBg = Color3.fromRGB(22, 22, 26),
					IslandLiveDot = hex("#34d399"),

					ResizeBand = WHITE,
					ResizeBandTransparency = 0.90,
					ResizeRim = WHITE,
					ResizeRimTransparency = 0.60,

					ShadowColor = BLACK,
					ShadowTransparency = 0.45,
				},

				Light = {
					Name = "Light",
					IsDark = false,

					WindowBg = LIGHT_BASE,
					WindowBorder = BLACK,
					WindowBorderTransparency = 0.86,

					Text = hex("#18181b"),
					TextDim = hex("#52525b"),
					TextFaint = hex("#71717a"),

					TabbarBg = blend(LIGHT_BASE, BLACK, 0.04),
					TabbarBorder = BLACK,
					TabbarBorderTransparency = 0.90,
					TabText = hex("#52525b"),
					TabHoverBg = blend(LIGHT_BASE, BLACK, 0.06),
					TabActiveBg = WHITE,
					TabActiveBorder = BLACK,
					TabActiveBorderTransparency = 0.88,

					CardBg = WHITE,
					CardGradTop = WHITE,
					CardGradBottom = hex("#f5f5fa"),
					CardBorder = BLACK,
					CardBorderTransparency = 0.88,
					CardBorderHoverTransparency = 0.78,
					SectionHeadHover = blend(LIGHT_CARD_SURFACE, BLACK, 0.035),

					Divider = BLACK,
					DividerTransparency = 0.90,
					RowHover = blend(LIGHT_CARD_SURFACE, BLACK, 0.045),

					ControlBg = hex("#ededf2"),
					ControlHover = hex("#e2e2ea"),
					ControlBorder = BLACK,
					ControlBorderTransparency = 0.87,

					InputBg = WHITE,
					InputBorder = BLACK,
					InputBorderTransparency = 0.84,
					InputFocusBorder = BLACK,
					InputFocusBorderTransparency = 0.65,

					ToggleOff = hex("#cfcfd8"),
					ToggleOn = hex("#18181b"),
					ToggleOnKnob = WHITE,
					ToggleOffKnob = WHITE,

					SliderTrack = hex("#d4d4dc"),
					SliderFill = hex("#18181b"),
					SliderThumb = hex("#18181b"),

					ButtonBg = hex("#ececf1"),
					ButtonHover = hex("#e0e0e8"),
					ButtonBorder = BLACK,
					ButtonBorderTransparency = 0.87,
					ButtonText = hex("#18181b"),

					PrimaryBg = hex("#18181b"),
					PrimaryHover = BLACK,
					PrimaryText = WHITE,

					DangerBg = hex("#fdeaea"),
					DangerHover = hex("#fbdcdc"),
					DangerBorder = hex("#ef4444"),
					DangerBorderTransparency = 0.75,
					DangerText = hex("#dc2626"),

					PopoverBg = WHITE,
					PopoverBorder = BLACK,
					PopoverBorderTransparency = 0.86,

					CodeHeadBg = hex("#f1f1f5"),
					StatusbarBorder = BLACK,
					StatusbarBorderTransparency = 0.90,

					OverlayBg = hex("#1f233a"),
					OverlayTransparency = 0.72,

					ChevronBg = hex("#ededf2"),
					ChevronBorder = BLACK,
					ChevronBorderTransparency = 0.87,

					IslandBg = BLACK,
					IslandBorder = WHITE,
					IslandBorderTransparency = 0.90,
					IslandText = WHITE,
					IslandSub = Color3.fromRGB(165, 165, 175),
					IslandLiveBg = Color3.fromRGB(22, 22, 26),
					IslandLiveDot = hex("#34d399"),

					ResizeBand = BLACK,
					ResizeBandTransparency = 0.94,
					ResizeRim = BLACK,
					ResizeRimTransparency = 0.62,

					ShadowColor = hex("#1f233a"),
					ShadowTransparency = 0.80,
				},
			},
		}

		function Themes.AddTheme(themeTable)
			assert(type(themeTable) == "table" and type(themeTable.Name) == "string", "AddTheme requires a table with Name")
			local isDark = themeTable.IsDark ~= false
			local base = Themes.Definitions[isDark and "Dark" or "Light"]
			local merged = {}
			for k, v in pairs(base) do
				merged[k] = v
			end

			-- Support WindUI AddTheme token aliases cleanly
			if themeTable.Background then
				local bg = themeTable.Background
				local mixTarget = isDark and WHITE or BLACK
				merged.WindowBg = bg
				merged.TabbarBg = blend(bg, mixTarget, isDark and 0.024 or 0.04)
				merged.CardBg = blend(bg, mixTarget, isDark and 0.032 or 0.03)
				merged.CardGradTop = blend(bg, mixTarget, isDark and 0.038 or 0.01)
				merged.CardGradBottom = blend(bg, mixTarget, isDark and 0.012 or 0.05)
				merged.ControlBg = blend(bg, mixTarget, isDark and 0.055 or 0.06)
				merged.ControlHover = blend(bg, mixTarget, isDark and 0.085 or 0.10)
				merged.InputBg = blend(bg, mixTarget, isDark and 0.04 or 0.02)
				merged.PopoverBg = blend(bg, mixTarget, isDark and 0.045 or 0.01)
				merged.CodeHeadBg = blend(bg, mixTarget, isDark and 0.04 or 0.05)
			end
			if themeTable.Outline then
				merged.WindowBorder = themeTable.Outline
				merged.CardBorder = themeTable.Outline
				merged.PopoverBorder = themeTable.Outline
				merged.ControlBorder = themeTable.Outline
				merged.ButtonBorder = themeTable.Outline
				merged.TabbarBorder = themeTable.Outline
			end
			if themeTable.Placeholder then
				merged.TextFaint = themeTable.Placeholder
			end
			if themeTable.Button then
				merged.ButtonBg = themeTable.Button
				merged.ButtonHover = blend(themeTable.Button, isDark and WHITE or BLACK, 0.08)
			end
			if themeTable.Icon then
				merged.TextDim = themeTable.Icon
				merged.TabText = themeTable.Icon
			end
			if themeTable.Dialog then
				merged.PopoverBg = themeTable.Dialog
			end

			for k, v in pairs(themeTable) do
				merged[k] = v
			end
			if themeTable.Accent ~= nil then
				merged._hasCustomAccent = true
			end
			Themes.Definitions[merged.Name] = merged
			return merged
		end

		function Themes.BuildActive(themeName, accentInput)
			local base = Themes.Definitions[themeName] or Themes.Definitions.Dark
			local active = {}
			for k, v in pairs(base) do
				active[k] = v
			end

			local accentColor = Accents.Blue
			local accentName = "Purple"
			if accentInput == nil and base._hasCustomAccent and base.Accent then
				accentColor = base.Accent
				accentName = base.Name or "Custom"
			elseif typeof(accentInput) == "Color3" then
				accentColor = accentInput
				accentName = "Custom"
			elseif type(accentInput) == "string" then
				if Accents[accentInput] then
					accentColor = Accents[accentInput]
					accentName = accentInput
				elseif accentInput:match("^#?%x%x%x%x%x%x$") then
					accentColor = hex(accentInput)
					accentName = "Custom"
				end
			end

			active.Accent = accentColor
			active.AccentName = accentName
			active.AccentSoft = blend(active.WindowBg, accentColor, 0.14)
			active.BrandGradA = hex("#c4b5fd")
			active.BrandGradB = hex("#60a5fa")
			active.White = WHITE
			active.Black = BLACK
			return active
		end

		return Themes
	end

	__MODULES["src/modules/Icons"] = function()
		-- WindUI-style high-efficiency icon resolver (Footagesus/Icons)
		-- Zero disk I/O (no workspace files), O(1) memoized lookups, shared in-memory session cache, zero idle threads

		local HttpService = game:GetService("HttpService")

		local BASE_URL = "https://raw.githubusercontent.com/Footagesus/Icons/refs/heads/main/"
		local REMOTE_PACKS = {
			lucide = BASE_URL .. "lucide/dist/Icons.lua",
			solar = BASE_URL .. "solar/dist/Icons.lua",
			craft = BASE_URL .. "craft/dist/Icons.lua",
			geist = BASE_URL .. "geist/dist/Icons.lua",
			sfsymbols = BASE_URL .. "sfsymbols/dist/Icons.lua",
			gravity = BASE_URL .. "gravity/dist/Icons.lua",
		}

		local ZERO_VEC = Vector2.zero
		local MISS = false

		-- Minimal offline fallback for core UI chrome icons if HTTP is blocked
		local FALLBACK_LUCIDE = {
			["bell"] = "rbxassetid://138500877160583",
			["check"] = "rbxassetid://139048779033565",
			["chevron-down"] = "rbxassetid://110113405487757",
			["chevron-left"] = "rbxassetid://133443610134267",
			["chevron-right"] = "rbxassetid://101535061500269",
			["chevron-up"] = "rbxassetid://131090328445283",
			["circle-check"] = "rbxassetid://108206417369322",
			["circle-x"] = "rbxassetid://121830750469103",
			["copy"] = "rbxassetid://137062666114415",
			["crosshair"] = "rbxassetid://125629032825874",
			["eye"] = "rbxassetid://108707090773108",
			["eye-off"] = "rbxassetid://135928786788378",
			["gamepad-2"] = "rbxassetid://122719361724852",
			["globe"] = "rbxassetid://118746672380501",
			["house"] = "rbxassetid://106319645269920",
			["info"] = "rbxassetid://130688081427598",
			["lock"] = "rbxassetid://90788078671461",
			["lock-open"] = "rbxassetid://132693954341578",
			["maximize-2"] = "rbxassetid://114574645873207",
			["minimize-2"] = "rbxassetid://120905248477627",
			["palette"] = "rbxassetid://74337453482442",
			["refresh-cw"] = "rbxassetid://89778868757054",
			["save"] = "rbxassetid://105168232853349",
			["search"] = "rbxassetid://131018341684304",
			["settings"] = "rbxassetid://129785907105396",
			["sliders-horizontal"] = "rbxassetid://72822749425613",
			["sparkles"] = "rbxassetid://117384715109248",
			["trash-2"] = "rbxassetid://81054217795411",
			["triangle-alert"] = "rbxassetid://88547840749312",
			["user"] = "rbxassetid://76731297476348",
			["x"] = "rbxassetid://114174880147967",
		}

		-- Reuse fetched pack tables across script re-executions in the same session (pure RAM, 0 disk I/O)
		local envRoot = (type(getgenv) == "function" and getgenv()) or _G
		local sessionStore = envRoot._DuckXIconsStore
		if type(sessionStore) ~= "table" then
			sessionStore = {
				Packs = {},
				Failed = {},
				Resolved = {},
			}
			envRoot._DuckXIconsStore = sessionStore
		end

		local inFlight = {}

		local Icons = {
			DefaultPack = "lucide",
			Packs = sessionStore.Packs,
			Aliases = {
				home = "house",
				chevronDown = "chevron-down",
				chevronRight = "chevron-right",
				chevronLeft = "chevron-left",
				chevronUp = "chevron-up",
				eyeOff = "eye-off",
				refresh = "refresh-cw",
				trash = "trash-2",
				sliders = "sliders-horizontal",
				maximize = "maximize-2",
				minimize = "minimize-2",
				tree = "tree-pine",
				unlock = "lock-open",
				["alert-triangle"] = "triangle-alert",
				["check-circle"] = "circle-check",
				alertTriangle = "triangle-alert",
				checkCircle = "circle-check",
			},
		}

		local function toKebabCase(str)
			return (str:gsub("(%l)(%u)", "%1-%2"):gsub("_", "-"):lower())
		end

		local function normalizeAsset(value)
			local t = type(value)
			if t == "number" then
				return "rbxassetid://" .. tostring(value)
			end
			if t ~= "string" or value == "" then
				return nil
			end
			if value:match("^rbxassetid://") or value:match("^rbxasset://") or value:match("^http") then
				return value
			end
			if value:match("^%d+$") then
				return "rbxassetid://" .. value
			end
			return nil
		end

		local function httpGetRaw(url)
			local ok, body = pcall(function()
				return game:HttpGet(url)
			end)
			if ok and type(body) == "string" and body ~= "" then
				return body
			end
			ok, body = pcall(function()
				return HttpService:GetAsync(url)
			end)
			if ok and type(body) == "string" and body ~= "" then
				return body
			end
			return nil
		end

		local function loadRemotePack(packName)
			local cachedPack = sessionStore.Packs[packName]
			if cachedPack then
				return cachedPack
			end
			if sessionStore.Failed[packName] then
				return packName == "lucide" and FALLBACK_LUCIDE or nil
			end

			local url = REMOTE_PACKS[packName]
			if not url then
				return nil
			end

			-- Coalesce concurrent requests for the same pack
			while inFlight[packName] do
				task.wait(0.03)
				if sessionStore.Packs[packName] then
					return sessionStore.Packs[packName]
				end
				if sessionStore.Failed[packName] then
					return packName == "lucide" and FALLBACK_LUCIDE or nil
				end
			end

			inFlight[packName] = true
			local raw = httpGetRaw(url)
			local loadedPack = nil
			if raw and type(loadstring) == "function" then
				local fn = loadstring(raw)
				if type(fn) == "function" then
					local ok, data = pcall(fn)
					if ok and type(data) == "table" then
						loadedPack = data
					end
				end
			end
			inFlight[packName] = nil

			if loadedPack then
				sessionStore.Packs[packName] = loadedPack
				return loadedPack
			end

			sessionStore.Failed[packName] = true
			return packName == "lucide" and FALLBACK_LUCIDE or nil
		end

		local function getPack(packName)
			local pack = sessionStore.Packs[packName]
			if pack then
				return pack
			end
			if REMOTE_PACKS[packName] then
				return loadRemotePack(packName)
			end
			return nil
		end

		local function lookupInPack(pack, iconKey)
			if not pack then
				return nil
			end
			local tableToSearch = pack.Icons or pack

			local resolved = tableToSearch[iconKey]
			if not resolved then
				local alias = Icons.Aliases[iconKey]
				if alias then
					resolved = tableToSearch[alias]
				end
			end
			if not resolved then
				local kebab = toKebabCase(iconKey)
				resolved = tableToSearch[kebab] or (Icons.Aliases[kebab] and tableToSearch[Icons.Aliases[kebab]])
			end

			if not resolved then
				return nil
			end

			if type(resolved) == "table" and resolved.Image ~= nil then
				local sheetId = resolved.Image
				local sheetAsset = nil
				if pack.Spritesheets then
					sheetAsset = pack.Spritesheets[tostring(sheetId)] or pack.Spritesheets[sheetId]
				end
				return {
					Image = normalizeAsset(sheetAsset or sheetId) or tostring(sheetAsset or sheetId),
					ImageRectSize = resolved.ImageRectSize,
					ImageRectOffset = resolved.ImageRectPosition or resolved.ImageRectOffset,
					Parts = resolved.Parts,
				}
			end

			return normalizeAsset(resolved)
		end

		function Icons.SetIconsType(packName)
			if type(packName) == "string" and packName ~= "" then
				Icons.DefaultPack = packName
			end
		end

		function Icons.Preload(packName)
			if type(packName) == "string" and packName ~= "" then
				return getPack(packName) ~= nil
			end
			return false
		end

		function Icons.ClearCache()
			table.clear(sessionStore.Resolved)
			table.clear(sessionStore.Failed)
		end

		function Icons.AddIcons(packName, iconTable)
			assert(type(packName) == "string" and packName ~= "", "AddIcons: packName must be a non-empty string")
			assert(type(iconTable) == "table", "AddIcons: iconTable must be a table")
			local pack = sessionStore.Packs[packName]
			if not pack then
				pack = {}
				sessionStore.Packs[packName] = pack
			end
			local target = pack.Icons or pack
			for key, val in pairs(iconTable) do
				target[key] = val
				sessionStore.Resolved[packName .. ":" .. tostring(key)] = nil
			end
			sessionStore.Failed[packName] = nil
		end

		function Icons.Resolve(name, overridePack)
			if name == nil or name == "" then
				return nil
			end

			local directAsset = normalizeAsset(name)
			if directAsset then
				return directAsset
			end

			if type(name) ~= "string" then
				return nil
			end

			local packName, iconKey = name:match("^([%w_%-]+):(.+)$")
			if not packName then
				packName = overridePack or Icons.DefaultPack
				iconKey = name
			end

			local cacheKey = packName .. ":" .. iconKey
			local cached = sessionStore.Resolved[cacheKey]
			if cached ~= nil then
				return cached == MISS and nil or cached
			end

			local pack = getPack(packName)
			local resolved = lookupInPack(pack, iconKey)
			if not resolved and packName == "lucide" and pack ~= FALLBACK_LUCIDE then
				resolved = lookupInPack(FALLBACK_LUCIDE, iconKey)
			end

			if resolved then
				sessionStore.Resolved[cacheKey] = resolved
				return resolved
			end

			sessionStore.Resolved[cacheKey] = MISS
			return nil
		end

		-- WindUI compatibility aliases
		function Icons.GetIcon(name, packType)
			return Icons.Resolve(name, packType)
		end

		local function clearIconParts(imageObject)
			if not imageObject:GetAttribute("_DuckXHasParts") then
				return
			end
			for _, child in ipairs(imageObject:GetChildren()) do
				if child.Name == "_DuckXIconPart" then
					child:Destroy()
				end
			end
			imageObject:SetAttribute("_DuckXHasParts", nil)
		end

		function Icons.Apply(imageObject, name, overridePack)
			clearIconParts(imageObject)

			local resolved = Icons.Resolve(name, overridePack)
			if type(resolved) == "table" then
				imageObject.Image = resolved.Image or ""
				imageObject.ImageRectSize = resolved.ImageRectSize or ZERO_VEC
				imageObject.ImageRectOffset = resolved.ImageRectOffset or ZERO_VEC

				if type(resolved.Parts) == "table" and #resolved.Parts > 0 then
					imageObject:SetAttribute("_DuckXHasParts", true)
					local packName = (type(name) == "string" and name:match("^([%w_%-]+):")) or overridePack or Icons.DefaultPack
					for _, partName in ipairs(resolved.Parts) do
						local partResolved = Icons.Resolve(partName, packName)
						if type(partResolved) == "table" or type(partResolved) == "string" then
							local partImg = Instance.new("ImageLabel")
							partImg.Name = "_DuckXIconPart"
							partImg.BackgroundTransparency = 1
							partImg.Size = UDim2.fromScale(1, 1)
							partImg.ImageColor3 = imageObject.ImageColor3
							partImg.ImageTransparency = imageObject.ImageTransparency
							if type(partResolved) == "table" then
								partImg.Image = partResolved.Image or ""
								partImg.ImageRectSize = partResolved.ImageRectSize or ZERO_VEC
								partImg.ImageRectOffset = partResolved.ImageRectOffset or ZERO_VEC
							else
								partImg.Image = partResolved
							end
							partImg.Parent = imageObject
						end
					end
				end
				return true
			elseif type(resolved) == "string" then
				imageObject.Image = resolved
				imageObject.ImageRectSize = ZERO_VEC
				imageObject.ImageRectOffset = ZERO_VEC
				return true
			end

			imageObject.Image = ""
			imageObject.ImageRectSize = ZERO_VEC
			imageObject.ImageRectOffset = ZERO_VEC
			return false
		end

		return Icons
	end

	__MODULES["src/modules/Motion"] = function()
		-- Motion preset & active tween pool (Full / Reduce / Off) + Pop / SpringPop helpers

		local TweenService = game:GetService("TweenService")

		local Motion = {
			Mode = "Full", -- "Full" | "Reduce" | "Off"
			ActiveTweens = setmetatable({}, { __mode = "k" }),
		}

		function Motion.SetMode(mode)
			if mode == "Full" or mode == "Reduce" or mode == "Off" then
				Motion.Mode = mode
			end
		end

		function Motion.GetMode()
			return Motion.Mode
		end

		function Motion.IsOff()
			return Motion.Mode == "Off"
		end

		function Motion.Duration(seconds)
			if Motion.Mode == "Off" then
				return 0
			end
			if Motion.Mode == "Reduce" then
				return math.max(0.04, seconds * 0.35)
			end
			return seconds
		end

		local function cancelGroup(instance, group)
			local perInstance = Motion.ActiveTweens[instance]
			if not perInstance then
				return nil
			end
			local existing = perInstance[group]
			if existing then
				perInstance[group] = nil
				pcall(function()
					existing:Cancel()
				end)
			end
			return perInstance
		end

		function Motion.Cancel(instance, group)
			if group then
				cancelGroup(instance, group)
				return
			end
			local perInstance = Motion.ActiveTweens[instance]
			if not perInstance then
				return
			end
			for key, tw in pairs(perInstance) do
				perInstance[key] = nil
				pcall(function()
					tw:Cancel()
				end)
			end
		end

		function Motion.CancelAll()
			for instance, perInstance in pairs(Motion.ActiveTweens) do
				for key, tw in pairs(perInstance) do
					perInstance[key] = nil
					pcall(function()
						tw:Cancel()
					end)
				end
				Motion.ActiveTweens[instance] = nil
			end
		end

		function Motion.Play(instance, seconds, properties, easingStyle, easingDirection, group)
			if not instance or not instance.Parent then
				if instance then
					for prop, val in pairs(properties) do
						instance[prop] = val
					end
				end
				return nil
			end

			local tag = group or "_default"
			cancelGroup(instance, tag)

			local dur = Motion.Duration(seconds)
			if dur <= 0 then
				for prop, val in pairs(properties) do
					instance[prop] = val
				end
				return nil
			end

			local style = easingStyle or Enum.EasingStyle.Quint
			local dir = easingDirection or Enum.EasingDirection.Out
			local tween = TweenService:Create(instance, TweenInfo.new(dur, style, dir), properties)

			local bucket = Motion.ActiveTweens[instance]
			if not bucket then
				bucket = {}
				Motion.ActiveTweens[instance] = bucket
			end
			bucket[tag] = tween

			tween.Completed:Connect(function()
				if bucket[tag] == tween then
					bucket[tag] = nil
				end
				tween:Destroy()
			end)

			tween:Play()
			return tween
		end

		function Motion.EnsureScale(target)
			if not target then
				return nil
			end
			local existing = target:FindFirstChild("_SodiumScale")
			if existing and existing:IsA("UIScale") then
				return existing
			end
			local sc = Instance.new("UIScale")
			sc.Name = "_SodiumScale"
			sc.Scale = 1
			sc.Parent = target
			return sc
		end

		local function containsText(target)
			if not target then
				return false
			end
			if target:IsA("TextLabel") or target:IsA("TextButton") or target:IsA("TextBox") then
				if target.Text ~= "" then
					return true
				end
			end
			local lbl = target:FindFirstChildWhichIsA("TextLabel", true)
			if lbl and lbl.Text ~= "" then
				return true
			end
			local box = target:FindFirstChildWhichIsA("TextBox", true)
			if box then
				return true
			end
			local btn = target:FindFirstChildWhichIsA("TextButton", true)
			if btn and btn.Text ~= "" then
				return true
			end
			return false
		end

		-- Single-stage spring pop (skipped automatically on text-bearing targets to keep Roblox text razor-sharp)
		function Motion.Pop(target, fromScale, duration, group)
			if Motion.IsOff() or not target or not target.Parent then
				return
			end
			if containsText(target) then
				return
			end
			local sc = Motion.EnsureScale(target)
			if not sc then
				return
			end
			sc.Scale = fromScale or 0.94
			Motion.Play(sc, duration or 0.2, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, group or "pop")
		end

		-- Two-stage spring overshoot (e.g. tabIconPop: 0.72 -> 1.14 -> 1.0)
		function Motion.SpringPop(target, fromScale, peakScale, duration, group)
			if Motion.IsOff() or not target or not target.Parent then
				return
			end
			local sc = Motion.EnsureScale(target)
			if not sc then
				return
			end
			local total = duration or 0.38
			local tag = group or "spop"
			sc.Scale = fromScale or 0.72
			local tw = Motion.Play(sc, total * 0.55, { Scale = peakScale or 1.14 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, tag)
			if tw then
				tw.Completed:Once(function()
					if sc and sc.Parent then
						Motion.Play(sc, total * 0.45, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, tag)
					end
				end)
			else
				sc.Scale = 1
			end
		end

		return Motion
	end

	__MODULES["src/modules/ViewportScaler"] = function()
		-- Responsive Viewport & SafeArea Scaler for 100% Mobile + PC consistency

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local GuiService = cloneref(game:GetService("GuiService"))
		local UserInputService = cloneref(game:GetService("UserInputService"))
		local Workspace = cloneref(game:GetService("Workspace"))

		local ViewportScaler = {
			BaseWidth = 780,
			BaseHeight = 520,
			PortraitWidth = 500,
			PortraitHeight = 720,
		}

		function ViewportScaler.New(options)
			options = options or {}

			local self = {
				BaseWidth = options.BaseWidth or ViewportScaler.BaseWidth,
				BaseHeight = options.BaseHeight or ViewportScaler.BaseHeight,
				PortraitWidth = options.PortraitWidth or ViewportScaler.PortraitWidth,
				PortraitHeight = options.PortraitHeight or ViewportScaler.PortraitHeight,
				AutoScale = options.AutoScale ~= false,
				AutoDPI = options.AutoDPI ~= false,
				AdaptivePortrait = options.AdaptivePortrait ~= false,
				ManualScale = options.ManualScale or 1,

				Scale = 1,
				IsPortrait = false,
				IsNarrow = false,
				IsCompact = false,
				IsTouchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled,
				ViewportSize = Vector2.new(1280, 720),
				SafeSize = Vector2.new(1280, 720),
				LogicalSize = Vector2.new(780, 520),

				_listeners = {},
				_connections = {},
				_pending = false,
			}

			local function getCameraViewport()
				local cam = Workspace.CurrentCamera
				if cam and cam.ViewportSize.X > 0 and cam.ViewportSize.Y > 0 then
					return cam.ViewportSize
				end
				return Vector2.new(1280, 720)
			end

			function self:OnChange(fn)
				table.insert(self._listeners, fn)
				return function()
					local idx = table.find(self._listeners, fn)
					if idx then
						table.remove(self._listeners, idx)
					end
				end
			end

			function self:Compute()
				local vp = getCameraViewport()
				local ok, tlInset, brInset = pcall(function()
					return GuiService:GetGuiInset()
				end)
				if not ok or not tlInset then
					tlInset = Vector2.zero
					brInset = Vector2.zero
				end

				local safeW = math.max(280, vp.X - (tlInset.X + (brInset and brInset.X or 0)))
				local safeH = math.max(280, vp.Y - (tlInset.Y + (brInset and brInset.Y or 0)))

				local portrait = self.AdaptivePortrait and (vp.X < vp.Y)
				local targetW = portrait and self.PortraitWidth or self.BaseWidth
				local targetH = portrait and self.PortraitHeight or self.BaseHeight

				local margin = (safeW < 920 or safeH < 640) and 12 or 32
				local availW = math.max(240, safeW - margin)
				local availH = math.max(240, safeH - margin)

				local scale = self.ManualScale
				if self.AutoScale then
					local fit = math.min(availW / targetW, availH / targetH)
					local maxScale = 1.0
					if self.AutoDPI and vp.Y > 1080 then
						-- Keep visual proportion consistent on 1440p / 4K displays
						local dpiScale = math.clamp(vp.Y / 1080, 1.0, 1.45)
						maxScale = math.max(0.42, math.min(dpiScale, fit))
					end
					scale = math.clamp(fit, 0.42, maxScale) * self.ManualScale
					-- Never let manual scale overflow viewport bounds
					local hardCap = math.min(availW / targetW, availH / targetH)
					if hardCap < 1 then
						scale = math.min(scale, hardCap)
					end
					scale = math.max(0.40, scale)
				end

				self.ViewportSize = vp
				self.SafeSize = Vector2.new(safeW, safeH)
				self.IsPortrait = portrait
				self.IsTouchOnly = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
				self.IsNarrow = portrait or (targetW <= 860 and availW / scale <= 860)
				self.IsCompact = portrait or (targetW <= 640)
				self.LogicalSize = Vector2.new(targetW, targetH)
				self.Scale = scale

				return self.Scale, self.LogicalSize
			end

			function self:Notify()
				for _, fn in ipairs(self._listeners) do
					task.spawn(fn, self)
				end
			end

			function self:Refresh()
				self:Compute()
				self:Notify()
			end

			function self:SetManualScale(value)
				self.ManualScale = math.clamp(value or 1, 0.65, 1.5)
				self:Refresh()
			end

			local function scheduleRefresh()
				if self._pending then
					return
				end
				self._pending = true
				task.defer(function()
					self._pending = false
					self:Refresh()
				end)
			end

			local function bindCamera(cam)
				if self._camConn then
					self._camConn:Disconnect()
					self._camConn = nil
				end
				if cam then
					self._camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(scheduleRefresh)
				end
			end

			bindCamera(Workspace.CurrentCamera)
			table.insert(self._connections, Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
				bindCamera(Workspace.CurrentCamera)
				scheduleRefresh()
			end))
			table.insert(self._connections, UserInputService:GetPropertyChangedSignal("KeyboardEnabled"):Connect(scheduleRefresh))

			self:Compute()

			function self:Destroy()
				if self._camConn then
					self._camConn:Disconnect()
					self._camConn = nil
				end
				for _, conn in ipairs(self._connections) do
					conn:Disconnect()
				end
				table.clear(self._connections)
				table.clear(self._listeners)
			end

			return self
		end

		return ViewportScaler
	end

	__MODULES["src/modules/BrandAsset"] = function()
		-- Exact DuckX Hub Logo Asset Loader (128x128 lossless PNG via getcustomasset + writefile)
		local BrandAsset = {}

		local ASSET_PATH = "DuckX_Hub/Logo_DuckX_Hub_128.png"
		local cachedUri = nil

		local B64 = table.concat({
			"iVBORw0KGgoAAAANSUhEUgAAAIAAAACACAYAAADDPmHLAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAB5PSURBVHhe7Z0HmFRFtsfxrRGQIDAw5GBAzFlBXXTNrq4BxXV3DSuKGAARxYwRw759uuoqhsWwKoKrYsIMpkVFdgUdUZKDgzgMTOzct29PvfpVV/VUX3q6e0bXad67/+8739y+t+6punVOnXMqTjsfPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48JEPwUjkjLjjvB53EwtjjvNwIBw+tbyqqpd+7OP/MgKR0HUiC9xkst5x3TelQkysjgWG6eSbNh5a9NAW88vKOn69YcO2ZeXlvZauXl26ev360u+//75bZWVlh7Kqqo5TZ8/eUicveixau7Z9XSi0ZzQe/2M8kbg17EQvKKuo2E4/zovqQGBnKehGLfNm4bpuYyKZXCTzuT0QiRzyl7lzt9IsihufLF/eKRKL3ZBwE+/JDy2TH7LKSSQqk8lkZcJ1A/KjgvJvSN6vTTY2rpXX3P9WUpmkj2ULeCOWSMyMJeL3RpzYtbICzqmPRo/YEAsMXVVb21ln83Nhs6r6+iHSPJ8khX2LLNvrsvxrtIzSkM8qNoTr99Hv5ETUcZ7Xrym88sorYvny5fpX85B1Qz0+Eo7FTl1ZWVmi2RUXVq1a1TmWcP6ty/yTglYjqSqRdBfKinhKmsmrQtHoMdXhcF+d/Y8GlikYjR4ecZwrZR6zZKUvdd2ko4uQEzL98tllZTktWXW44QCdXOHNN98UW265pejfv784/vjjxV133SUWLlwoHCd3lm7SrZXK+JJsHOfLxjFEs297hGKxq3UZfzZIpQhLQX0qW+Ed9dHgEYulW9HFyYmyqrKO9eHwPrISxxCEST6fSQpotnlRV1cn1qzJNAYN4eAEzT4rZD7zdFKRSCTE4YcfLrp16yb69u2r/nbs2FGUlPQUB484WEyZMkW88cYbora2Vr+RHbLMcRlMvlZRX7W9zqbtEHedt3W5xHfffSfuvfde8ac//UncfPPN4pprrhGTr5gsJk2aJC6/HLpcfeQNN9wgpk2bJu655x7x6KOPiueff17Mnz9fLF68WKxevVo0NDRojoVBKkOFVIbptdJv6mKlMb98/tbShI5Xptx11+pX8oIWiZl+8cUX1beMHn262H333cROO+2UoQSS54byurouOrsM1IRCx+pkCk8/84zo0KGDGDBgQAZhDUpKSkSnTp3EdtttJ3bbbTcxZswY8eyzzwoZN+m3NwZuaG1gbXedXdtA+vX3dXnEU089JeQt9SGGOnfunCZzb9ttt00Tv7t27Sp69OghevfuLQYPHiz23HMP8atf/UqcddZZ4rrrrhOPP/64+Pjjj4UMIHVOzSPuup+E4tFz2k2d+l+UT8YVH+pHOVFVVSU++OADpcBU/iGHHKKE06VLF1XG7t27iz59+qgWO3ny5fqtFILR8B3k5YV0EZ/rJCIcDot999tPCdqrAF4qLS1V+VJnO+ywgzjllFPEAw88IL7++mvNrQmhWGSyzq5tIM3RfF0WMWv2bNG5U+esH1UI9evXT5lGKgCFQDGMEvXs2VMMHbqzOProo5UVmTNnjli3rnmFkC1zYSgaflb/zEAwGBRffPGFePrpp8VVV10lTjjhBLHLLrukWyH5kh9lMWUbNGiQGDhwoCoj5SsrK9PcVF7R8rrKgbpKFGqCwTP1Y4X7779ftv6OGd9bCKF0WAUaCw2EuKGmpkZzFUK6mCd1lm0DWwFmz35OVmCmAlBpVJ59ryVk3sdMUhm0RCoDpRg6dKiyEs8995yor6/XpcgOXAum/He/+53YZ599FC+7dSNsk5cRtl0G+zfvnH322ZpzCtLNPKWrpJ1Uji2ly1mlHymBDRu2s+jVq1eaR0uJ/HEf5513noolDGQ8c6POtm0gXUBaAZ7DAnTulFFwU6H2vZaQVxg2mdaBMuy+++7ipptuUnFINixfsUJZFdOSeN/mzV9TVpu4780fZSRfXIaB7N6K9XV1e1Mn9dHwxfq2wi233KKEZ+dl8yuEsEh77LFHRoAoG1/4u/p1g5Ug2gqye5JWgH/84x9KGKbQplJb88GFkuFN66KSiSFuvfXWrBbhGRmEoQBeARs+9n3IzsdLRPCY40YpeINIPP7ynI8+2lZ2W9O+iYARXihroby9hMJR7jkvztFcUwjGIpO0GNoOtgWYLS0A5tEU3FSq/TH/SSI/WjeKsO+++4rXX39dl6wJp512mujStYsqlxG+LRhDXt42me/iW1944QXNWbXIRDgeywg66fkgPN4x7+XjbxPv0Kgw/TbibuJjLYK2hdT2tB2cNWtWhgK0FVFpBHSYaYI822euWrVKBXLGDUBGKIZ43+bnJZMOszxixAgRiUQ090x88803quX3l/nZwvfmkSs/As4dd9xR/PDDD5qrUjS3qrZ2Dy2CtoXUxAW6XNoCtL4X0BxRQfmE4iXSYzrbt28vTjrpJLFhwwZdSqG6VHZ/nLTNCcdLdlrcDd3C++67T3POxJjzx6hAk3Q2f0M2r+byhP/f//53zTGFYDR6i67+tkdCmiJdLhWN2zHAT0W5Kol7hrzPzHMqcfjw4ekBHPz2scceq4Rj3jN55MvHXJu0tPCdd95ZVFRUKN4Gn332mQo6UUKbd3PkzZN71OWoUaM0xxQcN/HVokWLttDV3/aIu+5numwbxQBQtsr0kl2hzaVv7r55z7ybLR33KNdBBx0kqrUlYByAwBEB8tzmk4uX4WfS8Rt3wyimDQSHC/Kmz0V2fnRLUR570ohwsyrSMFxXfXGAAZdU8YQauvQqgPkwb6XZlOuZeW5Xjvlt3zP3TX72ffOMYOzEE09IT7wwZI2LMO8ZMu/z10t2Okw7PK+88krFz2DevHlqMIn0ho/9Xi4y78D3oYema44pROLRu3W1Fw+kAnykyyeDwGc3cgHmwwZ7PpK/Jg2/zYfb98y1ec9+11zb6e10Xh5cQ1tvvbUaXgYoApMzDATZftq8Z/PLRlgPArR169YpfgD3ctzxxynzTxqTP9e06Fx8TRlxTcccc4zkldRc1Whj+aK1i9rrai8eyIKlg8CZsp+dzQWoD9QfZ+7ZabKRqQxzna2ymntmnnuv+YtppXV+9FFKb6U/VSbc9tW5+Boyrd8bANItpA5MOnjRW+De9ttvrwasyAv+hkhjCKXq1at0I5dSEwodo6u8uOAkEl/oMorHH3tcTQZ1lf1sKtn4V/sDoWwfXgjxjl2x9u98ZPKE8M2HHXZY2hVMnTpVBYrNRevZCKESU9hdQLqbhx56qFIoFI2WzIARASjD0EuWLFEWh3e932a+h94JrslGxIn9LVXbRYh4IpEOAuljP/nkk2Lu3LlqGpUxd/qx2T42H1EZKBGVSLBmWo0RgH2di0iXjTcCnzlzpio3QqQ/j+CMEnjzMr8NP95n5NPGjBkzVAOgzMOGDRPjxo1TC0BisZh6/sBfH1BWw1seCL4oJrOQ8XhcpQeyga0rryvPOt1cFAiGw9N0WTfCGWecoYSY7YNzEcKGxo8fL8455xyx9957Kz+NGaVlDR40RLqUwlurzdsIEmFjBVzXVWX95z//qfy2Nx3EtSGe8U3MINrDwExVM1bP8DDT4kwv21i5coUquz0AZRODU3zjggVpj6pQEwyepqu6OPHFd190jTqxJbq8GfjNb36jTGC2D85FVAatHosCmL59//33VbRNy1KDTf1TwZR5xxaYl4zgTDpDCJKFKAZMM9uTNvb7hoygPv30U/1WCpR10b/+pX9tDBaUkJ/hbRP3OrTvIK6//nqdOoWo47yoq7m48Xl5eZdILDLVcZsWQIBf//rXrVYAWoo3EAK0tGuvvVa1YNyLt0Jtwdtkp4F4jx7LxIkT",
			"NWchAoGAsjbGEpDG5s/1ttt2EmPGZI7L5wOuoqM0/ZTD8LOvUagDDjhAhEIh/YaK+uuXVVf30VW8aWBNdfWBuvwKxx13nPo4U4GFklEAgqbmwEQPbsI7x24LHbKfeYk8mDRitY7Bu+++q1oqvL08CGopm7FM2RCLp/y9AdO3LPGinPCyFQAiH/Jj7MBGXSh0nq7WTQcymDpUl1+B1TutVQAq+8svv9ScsoNg0wy32u9Tyaai8xHv4/9tsH6RYM0EhKSDH+6BNQdesFgUv3/BBRdstGyN2UACRiN8Uy7+wp+4Zvyl43XqFGJO/C1dpZsW6oLBw/U3KBxxxBHKVBcqDEMoAJRtDZwXuAMqkcpsaT6kR9AsTrWBQPfeZ2/ZXUu1WtLibujDmwidLuR7772nBLznnnuq6J8l3jZYx4gL5FtMfqblQ/DEOlRXV+s39CKPdW28yKO1CIRCGVHMASOPFlt16SX6DpDab1V8PjIVtmzZMs2peaxfv17suOMOKsI2rczLzyb7OdeYX+9cO3jrrbfUswEDU+mwZMzKMcVLn55uI8Kly4cCHnnkkRnTzijIyJEjVdfO5MlfI3yuUT5WRNsIxsITdXVuOlj+w/IekXgsY0gsGImJJ87aXTx2Yg+x65D+orTfxsJojlAAKqiQ3TPgiiuuUAGdXbnZ+GYjLBSDM8lk07CrwcUXX6yEBE9G8ZhB5B0EzntckxeKYi8PA1gVe8rZpDUEjz/84Q86dQrxRGKBrtLix5uLF3eoiTQcxD42GbFmOD6qMjpDftxlWwtxYzcx69RS0aW0cKHQmvm7YsWKFMM8oPJpad5YoBAi1th1110z1gsYsJgTs08Ah9DMCJ5RNNwOiscychsoLmUx32ETfMgThbL3F7CaqLKmZlddvcWBQCRwcDgenyb7o49LQd8cjMUmyr9/cVz3LSn0rDsWGp2IcKTwG89vJyOg7rJ5dhehSb3EXjsNFL37F6YEVBwVlSvatkH3jUGY1ow69pN55Yo35sx5SXSWrdUoF+UyCmDcDiuObYwePVopBmnT+VhxAFaFvQ42wvEiWuTBpoqIE3tYl60gMCbmLntPuHeNEI1jNxeNk3qIRhQAuqZEnDd8gOjSpzDzbCq2vLw8xbwAjDp1lPLJhfC3CcHSE/COwNkYO3asEprNm+ts4/YsisG8wxeFJEZAGdjgMWTIEGWpGCCz4biJr+cuX148O4Flq79dly0nEHoyXCvcxS8Kd/oo4V7aSTRe3F4Kv6cUvlaAySVSAXqIV0aXio64gQIEhImksppb4p0NROOdO6dW+LRECRAUQiHoaw4M6xKt2xYGpdlvv/0yBm+I5gcNGiw233xzxRPXwv4BlIKVysQKTB/blo2ov7qh4QBd9W2PiurqPm7STc9GNEYbRHLZPJGsWiaS61cIt3yhcP/9vHBfnybch04X7vU7isZxW0raSjRe1j0l/EklmqQSSBKT5f0pJeLcEYNEh9LBGQLIRtl8ZD6w9p6Wl41fPqKVvvrqq5pTdtx9992qP2/ewSKwO8mAOYXxEyaKvfbaW80uMqBkdvAwGMQQNvmMGD5C3TNIuImaxStXFs/W74ZI5CxdNuXPE/cdK4W7uXAn91KUvLSzaLxo65SZR+jju2hBl4ikJnV9WeqeUQRxZYkIXt5bnL5vf7FNiexXy15Bc11DFIBNmGvXFryXU9x2221KKDYf46tzWQQsQCEKQMROVxB+tOTTTz9dP0mBbt/iJUsyJogAXUMGxMiDcuAOUFYbMSf+rq7+tgf75HW5RLJ6pUheso2M5rdLCVG2cDGJVm4E2wxh/je6jxLIdyf3FE+f2lsM236gVILsgkEB2PbVEgVgQIhxeptPPuFDxgW88847mtPGmDkztdAFfqRnCHnp0qX6aW5gDcyyM/IjviFW8XYbZcNr+00eoCEU+qMuk2h0HRF/5mLhjttCNF64hVQAKcTLS7MI10NZFUAKX/UKZExwQ4l4dXRv0a23FIBHIBAKgK9siQIwbUwr8/LKRwiUbh6reLOB7iG+HP9Ptw83gLIVgtdee01ZC9MDgFAEEz80NDTtXpKxQHxdTc1uWgxth4rqij5OIpGe0cCgJZbNF+7sSaLxyr5aCXplEbCHpLAV4R4u47f8q4LCnkJM6SXWX1Iqth8khd1/Y6EYBbA3Q+QC+/JGHnaYKJEV6+WVj2iRBJzerpzBhReOTY/l0/JRBnt3LsDHm9VFBvAjjsm2+gcloAcxceIEnTqFWCLx+dT58zfXomg71IeDGZsbAYrgPHSaaDxH9u9ltC8mdBWN0ERD0k0o6iaVhN+d1V8xGYWh5UPyeopUgKk9xYuj+4kefQdmtQBUNGvtvYsqmsO3336rehcI08srH9H6mYqNRqOaWxNYg4BVMS0YV0GrBow9sNoHy8NIpK0A+H1mQo3f9+YJYXnYSGsHkqC5swZ+dtSHwxcxJ63LpeDWVoj4zPHCvXO4SF6/s0hePUi4U/oI94pSGSD2bAoU5e/klH7CuaK/qB/fU9RcUiJ+uKhElF9YKr48v1Q8frIM8gZLQTczPIwCsF8/2+hcNsyY8bdW9wAQKvsFvUAhGO83s5m0ZMb7WUzKwhTWDRB0brPNNhlnBYAbb8z0+80RPIl17FNAaGi1kcDBWgxti7W1tf0j8XjT7kcNCtkYqReNgSqRrFsj3JrVwt2wStK3wq3+VgaP5aKx/gfx0dwXxNC+PcTu2w8QQ4f0F4O1ye9amhJ+c70AM0uW76wcA1pbaxaeQJh3b1QOpk27LUOItFjcEmVD2fiLGecYHBusU7CtRi6CN7xO8/YoEomVHLOnxdC2mDt37lbMT+uytQjzP1wgOm3XQw0B95EC7yuF3y+Lz/cSlcvQbr5DH8AHH36oWjECysYrHxGkvf12+pgjha+++kqVgVjETkseJh+eM7pnuylaMkpiJooKJZTwwQcf1FxSCMZij2kRFAU2C0ej46RL+NR13cwlLznwoRROtgUb+YjK3WuvvfIeFsUM3lFHHdnq1k8+uBrm/21wJo93LN8m7rfv0F7ccccd+g3K0qg2odKi85l+L+HyUDZv17IoF4RW1tUNrA8Gj5Cu4bRQNDom7DhjHde9AIq77vlSSdIL+Tj/Dj/XGgVgqRaLQXMB8+sdo28JZZvJo8/vncb1Et+Ei7It1J133qlcRrb0+Yjyd5VWjIOxMoLJpFvz3YYNvXXVbxqIxpxndPnVrhui7JYqAO/QTw6Hm8bZvbj+hutVa2spb5tQAE7tNGAsf5ddhmXtutmEgrAHwOCDD95XVihXLySfkvIcvswZ2IjEY6/rqt00EHOcJ3TZ1apeWnMhAZFNTQrQtFjTgLn2UaNOVX6zX7/WCx8hexeE0i+Hry0srhkDgPhNr+Dggw9OLw1jRRLWAFeXS8iGR640KBAxCd1PG7JHdomu3uJHPJFIRzOs6m2NAiCcAw/MWGCsBM+6eSqxNSN+NiEEzPWf//xnzT21McQ7agd5hYbLeWnOS/otIc4888yC3BDPcykA9yEUbP/991fjDAZuMhmrDNbsoqu4uBGLxdN7mr/+eqnS6kK7RKaCUAD22DEbyEAJEzEDBqQOSiJYaq4SCyUsjN3NpM//y5G/TPf5DZkymd8oyIknnqjeARwqaft93FE+l9Rc2U0+PMcKXXrppTqXFGKJxGfm8MuiRjASSSvAsmXfKOEXogB266ASGUZlkIRKp8W3ZpSvOWLw5uGHm9a7pM4J2CadP3+9guIb8PNm4QgrfunuUS7SUmaj7D+2rPBSlualJksDgvHoTbqaixfRePxOXV61po8Pak2FUAm09nwtqiWEoFAolqubaHuZdC39ZB69ezf1+b2mmmsCznPPPVe9Q7eRja/4fbN3AIFNf3C6OuyZPOxy874h0nr5ZyOsIMPh9oSYdAWN62pqDtJVXZyQMUB6WI0xej72p2y9P4bob1Oxn3/etIMtW5/fKxzKz7ssCQd0HVEIhA9hGdhoatYCXHLJ",
			"JSqiN3yM0G3hG7LzsYlnKNVvf/tbxdMgnnBWyN5V8R0UYRCOx9P9GHw4ptw7otYWRIvEX0+f3nTsCsfa4W9NmmyC4Zo0V1+dOhUf12F6ChAmn0D3X9bGUGILYyHgYQvf8C2UyOuJJ9IdK4VQLDJdV3fxgdWtupzKfDFcWgwKgN/n2HoDJpoYBewlLQLPEaYtKKMECJfpYqJyJn34jTUw79DSOfreC5aEmTmBbHwLJfKCh3eUcENDwwm6yosLkVgs/c+RKit/UEu72lIBaPkIn90/9uaPCRMmZHTfvApg7iFgzhXkXaaNMffmHa6ZMTQHQHhh9gWaOMFQS5SAtLioo48+Jn2WAXASiUqpFN10tRcPHNdJN7P166vUKdmmxfzchO9G+OzwsYXPnr6u220cqNlC4h5RPgNS4OKLLhIdOjb5dVol3UbvxlIbrBj2njxiqKVK4B23ADLgfk5Xe/FARtfpDfc1NdWyv51aTpXtw/4TZASJ/yUav/OOdKdEIRqNqDN7aL0mvSGvcKh0hoo5+AlLYOdBy77xxhs11xQiTmxGXSiQMbmAgqAoKJvhb8ibv+GfjbCiBLDegykaoqFzddUXB4Lh8GW6bKK+vk7tnEUB+EC7cn8qMnzNNS0T085sIit2vKDPbyJ0865NpnwoCIM+ny5cqCrf9vsIlAOi7GFk2UWrWVmZWt4dicdTy4Y0UJRsrsDOLx+RjmlvlNc+mErmG6qqr2/7/x1kUB8Op4ewAsGAioYZeTOVne3DvPdaSvDA3NM1w9yyRMu7bg98tfQrJUzSegVhl43WitJy8umRRx2V4fdRMH4z1W2jIRL8va6CdssqKvok3ER6NQvzBow98F42V1BoHZAO5fUeTBlznBk667aH1P70voJwJKwCJxTA+yHZrltKCAqzSOuihbILhxnI5nDyySen+/yQLQjI8KWFM/xM7MB5RKaM/CWvKyZfoTmmEHXir+jPT6MmGMxY5mOOprWVzy6DySMXoXy4tc022yxjWXki6ZbpbNseoUgkveeZ41KGjxj+k8YAVCACwsxjElEwTu1gFU8uPPLII0p4Xn5GAIa4xxA0J5yhVHagSL5MUtnrFFg3uXzNmqz/xzAaiz2pkyn89a/3q3KbvBC6UYLmFID8iWcoO9aLU8jolTALaSCtzUKdZdujIRL5vS5X+uBErwUohPhwhE0LR+upOFovJvQoaZbZcEE0n201L5CCSffNKAcmmH/YCA942oK1WyK/GR9g/IL8TRpaH/16+vc26kINf9SfvhH4j6qyu5ax3pyRPfjwHXb+5hqibLgyvhnhc34BsYt38alBIBq+SGfZ9uA/Yutyqa7XyJGHi54lTQss+DiICkWjsQ58LP4R4fDRpnWTnhbHlOvtt98uXn755bw7hqXgl0krdNb6hprj9S0FzvPlfU4Fw2qYVkWr9sYECITymTLzG99LbGFDuru8Z/lsqKvLODbHrBvMZhVpKHw7dUGQiZJ/8sknG203sxF2Yg/LbDZL5VYEiMViGRVPZf/iF79QARqaj2BpgQifYWIWf2IliLg5ZInjV1htw6lZ7KJtbpDFhuu6juM6b9RHgmfOnz9/a12UdtF47BOdJANYDWb1UCpO/UAhjdKhDN4WiZIQzNpz9NLsBldXVg7SWeVEOB79b/2aAv/7h7ogX9wMis9v8pg8ebJaEGKfFuqFVPIaaVlmNYRCx+ksigf1weCRupwKHBn76N8eVePu9KkxoWh1mfTZayoq1Lo6e4SrUMjuTzDuuvMijjOpIRbbQWefgdXrV5fGXSfviubly5eJRx99RP1LObOLF4VFUVEIfnv3DtaHA2N1Nnnx0KJFWzhuIuPQQywRwRz5ofhsOMm1BlIKPRR3nJeD8cjvi/YfSYO1gUB3KdDcqzlbAbRe0oJoPH5PIBY+mW3sOsu8qAkERoTj8Ttkq1mcy5wC5gg4fo55A9wPx8szpGsj5sTf0awLRlVd3Z5u0k2fIoXi083MtflFfq8jhT4vEI2OW1u7tr9mVfwIhELn629oEaTiJORHr5e0BG2Xwr5L+tmz68Ph/Zd+//1PMu4tu2e7hWOxidIyvCkFklNRcT+MvHkGfEKFmn4vGiLBTE1qBvwXllAsNuX79et31K9ueqhpaDjWcd2XpFCXyH7qYukzF8jrt+W9F1g4Gk8k/oeJo6jjjJWB48kN4fCB6+rrBy9ataqzZvEfB1ZEKtjoWCLxmFSGgs6jkRH3OP16qxBx4plHjGvIevlKKvztUtn300l9/JyYtWDBNoFI5BCpmDdLC/SJbOlNh/5pSMvxhE7+Y7CZ5DNBCnyezONjqYD31QYCh24S6/3+P2FDQ8NO0jqNk3HDE9JiPRKIxU7Rj3z48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPnz48OHDhw8fPn4mtGv3v/f71z2HSMIrAAAAAElFTkSuQmCC"
		})

		local function decodeBase64(data)
			if crypt and type(crypt.base64decode) == "function" then
				local ok, res = pcall(crypt.base64decode, data)
				if ok and type(res) == "string" and #res > 0 then
					return res
				end
			end
			if base64_decode and type(base64_decode) == "function" then
				local ok, res = pcall(base64_decode, data)
				if ok and type(res) == "string" and #res > 0 then
					return res
				end
			end
			local b = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
			data = string.gsub(data, "[^" .. b .. "=]", "")
			return (data:gsub(".", function(x)
				if x == "=" then return "" end
				local r, f = "", (b:find(x) - 1)
				for i = 6, 1, -1 do
					r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0")
				end
				return r
			end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
				if #x ~= 8 then return "" end
				local c = 0
				for i = 1, 8 do
					c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0)
				end
				return string.char(c)
			end))
		end

		function BrandAsset.GetLogoUri()
			if cachedUri then
				return cachedUri
			end
			local getAsset = getcustomasset or getsynasset
			if type(getAsset) ~= "function" then
				return nil
			end
			if type(makefolder) == "function" then
				pcall(makefolder, "DuckX_Hub")
			end
			local exists = type(isfile) == "function" and pcall(isfile, ASSET_PATH) and isfile(ASSET_PATH)
			if not exists and type(writefile) == "function" then
				local okDec, raw = pcall(decodeBase64, B64)
				if okDec and type(raw) == "string" and #raw > 0 then
					pcall(writefile, ASSET_PATH, raw)
				end
			end
			local okUri, uri = pcall(getAsset, ASSET_PATH)
			if okUri and type(uri) == "string" and uri ~= "" then
				cachedUri = uri
				return uri
			end
			return nil
		end

		return BrandAsset
	end

	__MODULES["src/modules/Creator"] = function()
		-- Declarative UI builder, weak-key ThemeTag + StrokeGuard, Signals, and Pointer-isolated Drag

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local UserInputService = cloneref(game:GetService("UserInputService"))
		local TextService = cloneref(game:GetService("TextService"))

		local Motion = __REQ("src/modules/Motion")
		local Icons = __REQ("src/modules/Icons")
		local BrandAsset = __REQ("src/modules/BrandAsset")

		local Creator = {
			Theme = nil,
			Scale = 1,
			FontId = "rbxassetid://12187365364", -- Inter
			MonoFont = Font.fromEnum(Enum.Font.RobotoMono),
			ThemeObjects = {},
			StrokeObjects = {},
			Signals = {},
			ThemeCallbacks = {},
			CurrentInputLock = nil,
			Debug = false,
			OnDebugError = nil,
			DefaultProperties = {
				ScreenGui = {
					ResetOnSpawn = false,
					ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
				},
				Frame = {
					BorderSizePixel = 0,
					BackgroundColor3 = Color3.new(1, 1, 1),
				},
				ScrollingFrame = {
					BorderSizePixel = 0,
					BackgroundTransparency = 1,
					ScrollBarImageTransparency = 1,
					ScrollBarThickness = 0,
					ElasticBehavior = Enum.ElasticBehavior.Never,
				},
				TextLabel = {
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Text = "",
					TextColor3 = Color3.new(1, 1, 1),
					TextSize = 13,
				},
				TextButton = {
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					AutoButtonColor = false,
					Text = "",
					TextColor3 = Color3.new(1, 1, 1),
					TextSize = 13,
				},
				TextBox = {
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ClearTextOnFocus = false,
					Text = "",
					TextColor3 = Color3.new(1, 1, 1),
					TextSize = 13,
				},
				ImageLabel = {
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
				},
				ImageButton = {
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					AutoButtonColor = false,
				},
				UIListLayout = {
					SortOrder = Enum.SortOrder.LayoutOrder,
				},
			},
		}

		local function makeFont(weight)
			local ok, f = pcall(function()
				return Font.new(Creator.FontId, weight or Enum.FontWeight.Regular, Enum.FontStyle.Normal)
			end)
			if ok and f then
				return f
			end
			return Font.fromEnum(Enum.Font.GothamMedium)
		end

		Creator.Fonts = {
			Regular = makeFont(Enum.FontWeight.Regular),
			Medium = makeFont(Enum.FontWeight.Medium),
			SemiBold = makeFont(Enum.FontWeight.SemiBold),
			Bold = makeFont(Enum.FontWeight.Bold),
			ExtraBold = makeFont(Enum.FontWeight.ExtraBold),
		}

		function Creator.Font(weightName)
			return Creator.Fonts[weightName] or Creator.Fonts.Regular
		end

		function Creator.Mono(size)
			return Creator.MonoFont
		end

		function Creator.AddSignal(signal, callback)
			local conn = signal:Connect(callback)
			table.insert(Creator.Signals, conn)
			return conn
		end

		function Creator.DisconnectAll()
			for i = #Creator.Signals, 1, -1 do
				local conn = Creator.Signals[i]
				Creator.Signals[i] = nil
				if conn and conn.Connected then
					conn:Disconnect()
				end
			end
			table.clear(Creator.ThemeCallbacks)
			table.clear(Creator.ThemeObjects)
			table.clear(Creator.StrokeObjects)
			Creator.CurrentInputLock = nil
		end

		function Creator.SafeCallback(fn, ...)
			if type(fn) ~= "function" then
				return
			end
			local ok, err = pcall(fn, ...)
			if not ok then
				warn("[DuckX] Callback error: " .. tostring(err))
				if Creator.Debug and Creator.OnDebugError then
					Creator.OnDebugError(tostring(err))
				end
			end
		end

		function Creator.ApplyThemeToObject(obj, tagMap, animate)
			local theme = Creator.Theme
			if not theme or not obj or not obj.Parent then
				return
			end
			local propsToTween = nil
			for prop, token in pairs(tagMap) do
				local val
				if type(token) == "function" then
					val = token(theme)
				else
					val = theme[token]
				end
				if val ~= nil then
					if animate and not Motion.IsOff() then
						propsToTween = propsToTween or {}
						propsToTween[prop] = val
					else
						obj[prop] = val
					end
				end
			end
			if propsToTween then
				Motion.Play(obj, 0.28, propsToTween, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "_theme")
			end
		end

		function Creator.AddThemeObject(obj, tagMap)
			Creator.ThemeObjects[obj] = tagMap
			if Creator.Theme then
				for prop, token in pairs(tagMap) do
					local val = type(token) == "function" and token(Creator.Theme) or Creator.Theme[token]
					if val ~= nil then
						obj[prop] = val
					end
				end
			end
			return obj
		end

		function Creator.SetThemeTag(obj, tagMap, animate)
			local existing = Creator.ThemeObjects[obj]
			if existing then
				for prop, token in pairs(tagMap) do
					existing[prop] = token
				end
			else
				local copy = {}
				for prop, token in pairs(tagMap) do
					copy[prop] = token
				end
				Creator.ThemeObjects[obj] = copy
			end
			Creator.ApplyThemeToObject(obj, tagMap, animate)
			return obj
		end

		local function computeGuardedThickness(base, scale)
			if scale >= 0.85 or scale <= 0 then
				return base
			end
			return math.clamp(base / scale, base, math.max(base, 1.65))
		end

		function Creator.AddStrokeGuard(strokeObj, baseThickness)
			local base = baseThickness or strokeObj.Thickness or 1
			Creator.StrokeObjects[strokeObj] = base
			strokeObj.Thickness = computeGuardedThickness(base, Creator.Scale or 1)
			return strokeObj
		end

		function Creator.UpdateScale(newScale)
			Creator.Scale = newScale or 1
			local dead = nil
			for stroke, base in pairs(Creator.StrokeObjects) do
				if stroke and stroke.Parent then
					stroke.Thickness = computeGuardedThickness(base, Creator.Scale)
				else
					dead = dead or {}
					table.insert(dead, stroke)
				end
			end
			if dead then
				for _, s in ipairs(dead) do
					Creator.StrokeObjects[s] = nil
				end
			end
		end

		function Creator.SetTheme(themeTable, animate)
			Creator.Theme = themeTable
			local dead = nil
			for obj, tagMap in pairs(Creator.ThemeObjects) do
				if obj and obj.Parent then
					Creator.ApplyThemeToObject(obj, tagMap, animate)
				else
					dead = dead or {}
					table.insert(dead, obj)
				end
			end
			if dead then
				for _, o in ipairs(dead) do
					Creator.ThemeObjects[o] = nil
				end
			end
			for _, cb in ipairs(Creator.ThemeCallbacks) do
				Creator.SafeCallback(cb, themeTable)
			end
		end

		function Creator.OnThemeChange(cb)
			table.insert(Creator.ThemeCallbacks, cb)
			return function()
				local idx = table.find(Creator.ThemeCallbacks, cb)
				if idx then
					table.remove(Creator.ThemeCallbacks, idx)
				end
			end
		end

		function Creator.New(className, props, children)
			local obj = Instance.new(className)

			local defaults = Creator.DefaultProperties[className]
			if defaults then
				for k, v in pairs(defaults) do
					obj[k] = v
				end
			end

			local themeTag = nil
			local strokeGuard = nil
			local explicitBgTrans = props and props.BackgroundTransparency ~= nil
			if props then
				for k, v in pairs(props) do
					if k == "ThemeTag" then
						themeTag = v
					elseif k == "StrokeGuard" then
						strokeGuard = v
					elseif k ~= "Parent" then
						obj[k] = v
					end
				end
			end

			if children then
				local count = table.maxn and table.maxn(children) or #children
				for i = 1, count do
					local child = children[i]
					if typeof(child) == "Instance" then
						child.Parent = obj
					end
				end
			end

			if (className == "TextButton" or className == "TextBox") and not explicitBgTrans then
				local hasBgColor = (props and props.BackgroundColor3 ~= nil) or (themeTag and themeTag.BackgroundColor3 ~= nil)
				if hasBgColor then
					obj.BackgroundTransparency = 0
				end
			end

			if themeTag then
				Creator.AddThemeObject(obj, themeTag)
			end

			if className == "UIStroke" and strokeGuard ~= false then
				Creator.AddStrokeGuard(obj, type(strokeGuard) == "number" and strokeGuard or obj.Thickness)
			end

			if props and props.Parent then
				obj.Parent = props.Parent
			end

			return obj
		end

		function Creator.Icon(name, size, themeToken, extraProps)
			local props = {
				Size = UDim2.fromOffset(size or 16, size or 16),
				ScaleType = Enum.ScaleType.Fit,
				ThemeTag = themeToken and { ImageColor3 = themeToken } or nil,
			}
			if extraProps then
				for k, v in pairs(extraProps) do
					props[k] = v
				end
			end
			local img = Creator.New("ImageLabel", props)
			Icons.Apply(img, name)
			return img
		end

		-- Exact DuckX Hub Logo (uses embedded Logo_DuckX_Hub.jpg via getcustomasset, custom URI override, or DX fallback)
		function Creator.BrandLogo(sizePx, customLogo, extraProps)
			local sz = sizePx or 28
			local uri = nil
			if type(customLogo) == "string" and customLogo ~= "" then
				if customLogo:find("rbxassetid://") or customLogo:find("rbxthumb://") or customLogo:find("^https?://") or customLogo:find("rbxasset://") then
					uri = customLogo
				else
					return Creator.Icon(customLogo, sz, nil, extraProps)
				end
			else
				uri = BrandAsset.GetLogoUri()
			end

			if uri then
				local imgProps = {
					Name = "DXBrandLogo",
					Size = UDim2.fromOffset(sz, sz),
					Image = uri,
					BackgroundColor3 = Color3.new(0, 0, 0),
					BackgroundTransparency = 0,
					ScaleType = Enum.ScaleType.Fit,
				}
				if extraProps then
					for k, v in pairs(extraProps) do
						imgProps[k] = v
					end
				end
				return Creator.New("ImageLabel", imgProps, { Creator.Corner(math.max(6, math.floor(sz * 0.22))) })
			end

			local wrapProps = {
				Name = "DXBrandLogo",
				Size = UDim2.fromOffset(sz, sz),
				BackgroundColor3 = Color3.fromHex("#18181c"),
				ClipsDescendants = true,
			}
			if extraProps then
				for k, v in pairs(extraProps) do
					wrapProps[k] = v
				end
			end

			local cornerR = math.max(6, math.floor(sz * 0.26))
			return Creator.New("Frame", wrapProps, {
				Creator.Corner(cornerR),
				Creator.New("UIStroke", {
					ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
					Thickness = math.max(1.2, sz * 0.048),
					Color = Color3.new(1, 1, 1),
					Transparency = 0.08,
				}),
				-- Orange duck-beak accent on the left edge
				Creator.New("Frame", {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0.06, 0.52),
					Size = UDim2.fromScale(0.20, 0.16),
					BackgroundColor3 = Color3.fromHex("#f97316"),
					ZIndex = 2,
				}, {
					Creator.Corner(999),
				}),
				-- Bold DX monogram
				Creator.New("TextLabel", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.55, 0.5),
					Size = UDim2.fromScale(0.84, 0.84),
					BackgroundTransparency = 1,
					FontFace = Creator.Font("ExtraBold"),
					Text = "DX",
					TextScaled = true,
					TextColor3 = Color3.new(1, 1, 1),
					ZIndex = 3,
				}),
				-- Subtle lightning accent on X
				Creator.Icon("zap", math.max(8, math.floor(sz * 0.34)), nil, {
					AnchorPoint = Vector2.new(1, 1),
					Position = UDim2.fromScale(0.94, 0.90),
					ImageColor3 = Color3.fromHex("#f97316"),
					ZIndex = 4,
				}),
			})
		end

		function Creator.Corner(radius)
			return Creator.New("UICorner", { CornerRadius = UDim.new(0, radius) })
		end

		function Creator.Stroke(token, transToken, thickness)
			return Creator.New("UIStroke", {
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				Thickness = thickness or 1,
				ThemeTag = {
					Color = token,
					Transparency = transToken,
				},
			})
		end

		function Creator.Padding(top, right, bottom, left)
			return Creator.New("UIPadding", {
				PaddingTop = UDim.new(0, top or 0),
				PaddingRight = UDim.new(0, right or top or 0),
				PaddingBottom = UDim.new(0, bottom or top or 0),
				PaddingLeft = UDim.new(0, left or right or top or 0),
			})
		end

		local sharedTextParams = Instance.new("GetTextBoundsParams")

		function Creator.MeasureText(text, fontFace, textSize, maxWidth)
			sharedTextParams.Text = text or ""
			sharedTextParams.Font = fontFace or Creator.Fonts.Regular
			sharedTextParams.Size = textSize or 13
			sharedTextParams.Width = maxWidth or 10000
			local ok, size = pcall(function()
				return TextService:GetTextBoundsAsync(sharedTextParams)
			end)
			if ok and size then
				return size
			end
			return Vector2.new(#(text or "") * (textSize or 13) * 0.55, (textSize or 13) + 4)
		end

		function Creator.IsTouchOnly()
			return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
		end

		-- Shared micro-interaction: hover scale + press squish without extra allocations (stuck-hover safe on Touch)
		function Creator.BindHoverScale(button, target, hoverScale, pressScale)
			local scaleTarget = target or button
			local hScale = hoverScale or 1.08
			local pScale = pressScale or 0.90
			local uiScale = Motion.EnsureScale(scaleTarget)
			local hovering = false

			button.MouseEnter:Connect(function()
				if Creator.IsTouchOnly() then
					return
				end
				hovering = true
				Motion.Play(uiScale, 0.16, { Scale = hScale }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "hscale")
			end)
			button.MouseLeave:Connect(function()
				if Creator.IsTouchOnly() then
					return
				end
				hovering = false
				Motion.Play(uiScale, 0.16, { Scale = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "hscale")
			end)
			button.MouseButton1Down:Connect(function()
				Motion.Play(uiScale, 0.08, { Scale = pScale }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hscale")
			end)
			button.MouseButton1Up:Connect(function()
				local targetS = (not Creator.IsTouchOnly() and hovering) and hScale or 1
				Motion.Play(uiScale, 0.14, { Scale = targetS }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "hscale")
			end)
		end

		-- Zero-tween, pointer-isolated, UIScale-aware Drag controller for Mouse & Touch
		function Creator.Drag(targetFrame, handles, options)
			options = options or {}
			local handleList = type(handles) == "table" and handles or { handles or targetFrame }
			local dragging = false
			local activeInput = nil
			local startMouse = nil
			local startPos = nil
			local lockToken = {}

			local controller = {
				Enabled = true,
			}

			local function getParentScale()
				local s = 1
				local cur = targetFrame.Parent
				while cur and cur:IsA("GuiBase2d") do
					local uiScale = cur:FindFirstChildOfClass("UIScale")
					if uiScale then
						s *= uiScale.Scale
					end
					cur = cur.Parent
				end
				return math.max(0.1, s)
			end

			local function clampPosition(posScaleX, newX, posScaleY, newY)
				if options.ClampToViewport == false or not targetFrame.Parent then
					return newX, newY
				end
				local parentSize = targetFrame.Parent.AbsoluteSize
				local parentScale = getParentScale()
				local winSize = targetFrame.AbsoluteSize
				local anchor = targetFrame.AnchorPoint
				local pad = options.Padding or 8

				local minLeft = pad
				local maxLeft = math.max(pad, parentSize.X - winSize.X - pad)
				local minTop = pad
				local maxTop = math.max(pad, parentSize.Y - winSize.Y - pad)

				local minOffsetX = (minLeft + anchor.X * winSize.X - posScaleX * parentSize.X) / parentScale
				local maxOffsetX = (maxLeft + anchor.X * winSize.X - posScaleX * parentSize.X) / parentScale
				local minOffsetY = (minTop + anchor.Y * winSize.Y - posScaleY * parentSize.Y) / parentScale
				local maxOffsetY = (maxTop + anchor.Y * winSize.Y - posScaleY * parentSize.Y) / parentScale

				if minOffsetX > maxOffsetX then
					minOffsetX = (minOffsetX + maxOffsetX) * 0.5
					maxOffsetX = minOffsetX
				end
				if minOffsetY > maxOffsetY then
					minOffsetY = (minOffsetY + maxOffsetY) * 0.5
					maxOffsetY = minOffsetY
				end

				return math.clamp(newX, minOffsetX, maxOffsetX), math.clamp(newY, minOffsetY, maxOffsetY)
			end

			local function updateDrag(input)
				if not dragging or not controller.Enabled then
					return
				end
				local parentScale = getParentScale()
				local delta = (input.Position - startMouse) / parentScale
				local nextX, nextY = clampPosition(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
				targetFrame.Position = UDim2.new(startPos.X.Scale, nextX, startPos.Y.Scale, nextY)
			end

			for _, handle in ipairs(handleList) do
				Creator.AddSignal(handle.InputBegan, function(input)
					if not controller.Enabled or dragging then
						return
					end
					if
						input.UserInputType == Enum.UserInputType.MouseButton1
						or input.UserInputType == Enum.UserInputType.Touch
					then
						if options.CanStart and not options.CanStart(input) then
							return
						end
						if Creator.CurrentInputLock ~= nil and Creator.CurrentInputLock ~= lockToken then
							return
						end
						Creator.CurrentInputLock = lockToken
						dragging = true
						activeInput = input
						startMouse = input.Position
						startPos = targetFrame.Position
						if options.OnDragStart then
							options.OnDragStart(handle)
						end
					end
				end)
			end

			Creator.AddSignal(UserInputService.InputChanged, function(input)
				if not dragging then
					return
				end
				if activeInput.UserInputType == Enum.UserInputType.MouseButton1 then
					if input.UserInputType == Enum.UserInputType.MouseMovement then
						updateDrag(input)
					end
				elseif activeInput.UserInputType == Enum.UserInputType.Touch and input == activeInput then
					updateDrag(input)
				end
			end)

			Creator.AddSignal(UserInputService.InputEnded, function(input)
				if not dragging then
					return
				end
				local endedMatch = (input == activeInput)
					or (
						activeInput.UserInputType == Enum.UserInputType.MouseButton1
						and input.UserInputType == Enum.UserInputType.MouseButton1
					)
				if endedMatch then
					dragging = false
					activeInput = nil
					if Creator.CurrentInputLock == lockToken then
						Creator.CurrentInputLock = nil
					end
					if options.OnDragEnd then
						options.OnDragEnd()
					end
				end
			end)

			function controller:SetEnabled(val)
				controller.Enabled = val
				if not val and dragging then
					dragging = false
					activeInput = nil
					if Creator.CurrentInputLock == lockToken then
						Creator.CurrentInputLock = nil
					end
				end
			end

			return controller
		end

		return Creator
	end

	__MODULES["src/config/init"] = function()
		-- Per-Game + Per-User ConfigManager with Auto-Flag registration, Debounced AutoSave, and AutoLoad

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local HttpService = cloneref(game:GetService("HttpService"))
		local Players = cloneref(game:GetService("Players"))

		local hasFileApi = (
			type(writefile) == "function"
			and type(readfile) == "function"
			and type(isfile) == "function"
			and type(isfolder) == "function"
			and type(makefolder) == "function"
		)

		-- In-memory fallback store (e.g. Roblox Studio without executor filesystem)
		local MemoryStore = {}

		local ConfigManager = {}

		local function safeEncode(tbl)
			local ok, res = pcall(function()
				return HttpService:JSONEncode(tbl)
			end)
			return ok and res or nil
		end

		local function safeDecode(str)
			local ok, res = pcall(function()
				return HttpService:JSONDecode(str)
			end)
			return ok and type(res) == "table" and res or nil
		end

		local function sanitizeName(name)
			local s = tostring(name or "default"):gsub("[^%w%._%- ]", "_"):gsub("^%s+", ""):gsub("%s+$", "")
			if s == "" then
				s = "default"
			end
			return s
		end

		local function getDefaultGameKey()
			local gid = game.GameId
			if type(gid) == "number" and gid > 0 then
				return tostring(gid)
			end
			return tostring(game.PlaceId or 0)
		end

		local function getDefaultUserKey()
			local lp = Players.LocalPlayer
			if lp and lp.UserId then
				return tostring(lp.UserId)
			end
			return "0"
		end

		ConfigManager.Parser = {
			Toggle = {
				Save = function(el)
					return { __type = "Toggle", value = el:Get() }
				end,
				Load = function(el, data, silent)
					if data.value ~= nil then
						el:Set(data.value, silent == true)
					end
				end,
			},
			Slider = {
				Save = function(el)
					return { __type = "Slider", value = el:Get() }
				end,
				Load = function(el, data, silent)
					if data.value ~= nil then
						el:Set(data.value, silent == true)
					end
				end,
			},
			Dropdown = {
				Save = function(el)
					local val = el:Get()
					if type(val) == "table" then
						local copy = {}
						for i, v in ipairs(val) do
							copy[i] = v
						end
						return { __type = "Dropdown", value = copy, multi = true }
					end
					return { __type = "Dropdown", value = val, isNil = (val == nil) }
				end,
				Load = function(el, data, silent)
					if data.isNil then
						el:Set(nil, silent == true)
					elseif data.value ~= nil then
						el:Set(data.value, silent == true)
					end
				end,
			},
			Input = {
				Save = function(el)
					return { __type = "Input", value = el:Get() }
				end,
				Load = function(el, data, silent)
					if data.value ~= nil then
						el:Set(tostring(data.value), silent == true)
					end
				end,
			},
			Keybind = {
				Save = function(el)
					return { __type = "Keybind", value = el:GetName() }
				end,
				Load = function(el, data, silent)
					if data.value ~= nil then
						el:Set(data.value, silent == true)
					end
				end,
			},
			Colorpicker = {
				Save = function(el)
					local c, a = el:Get()
					return {
						__type = "Colorpicker",
						hex = "#" .. c:ToHex(),
						transparency = a or 0,
					}
				end,
				Load = function(el, data, silent)
					if data.hex then
						el:Set(Color3.fromHex(data.hex), data.transparency or 0, silent == true)
					end
				end,
			},
		}

		function ConfigManager.New(window, folderName, scopeOverrides)
			scopeOverrides = scopeOverrides or {}
			local cleanFolder = sanitizeName(folderName or "DuckX_Hub")
			local gameKey = tostring(scopeOverrides.GameId or getDefaultGameKey())
			local userKey = tostring(scopeOverrides.UserId or getDefaultUserKey())

			local self = {
				Window = window,
				Folder = cleanFolder,
				GameKey = gameKey,
				UserKey = userKey,
				RootPath = "",
				ConfigsPath = "",
				PrefsPath = "",
				Configs = {},
				Flags = {},
				PendingData = {},
				Prefs = {
					selected = "default",
					autoSave = false,
					autoLoad = false,
				},
				AutoSaveDebounce = 0.35,
				_autoSaveGen = 0,
				_dirty = false,
				_isLoading = false,
				_destroyed = false,
				_syncListeners = {},
			}

			local function computePaths()
				self.ConfigsRoot = "DuckX_Hub/Configs"
				if self.Folder == "DuckX_Hub" or self.Folder == "DuckXHub" then
					self.BaseFolder = self.ConfigsRoot
				else
					self.BaseFolder = self.ConfigsRoot .. "/" .. self.Folder
				end
				self.GameFolder = self.BaseFolder .. "/" .. self.GameKey
				self.RootPath = self.GameFolder .. "/" .. self.UserKey
				self.ConfigsPath = self.RootPath .. "/configs"
				self.PrefsPath = self.RootPath .. "/prefs.json"
			end
			computePaths()

			local function ensureFolders()
				if not hasFileApi then
					return false
				end
				local dirs = { "DuckX_Hub", self.ConfigsRoot, self.BaseFolder, self.GameFolder, self.RootPath, self.ConfigsPath }
				for _, dir in ipairs(dirs) do
					if not isfolder(dir) then
						pcall(makefolder, dir)
					end
				end
				return true
			end

			local function configPath(name)
				return self.ConfigsPath .. "/" .. sanitizeName(name) .. ".json"
			end

			local function notifySync()
				for _, fn in ipairs(self._syncListeners) do
					task.spawn(fn, self)
				end
			end

			function self:OnSync(fn)
				table.insert(self._syncListeners, fn)
			end

			function self:Sync()
				notifySync()
			end

			function self:GetScopeInfo()
				return {
					Folder = self.Folder,
					GameId = self.GameKey,
					UserId = self.UserKey,
					RootPath = self.RootPath,
					ConfigsPath = self.ConfigsPath,
				}
			end

			function self:LoadPrefs()
				local raw = nil
				if ensureFolders() and isfile(self.PrefsPath) then
					local ok, data = pcall(readfile, self.PrefsPath)
					if ok then
						raw = data
					end
				elseif MemoryStore[self.PrefsPath] then
					raw = MemoryStore[self.PrefsPath]
				end

				local decoded = raw and safeDecode(raw) or nil
				if decoded then
					self.Prefs.selected = sanitizeName(decoded.selected or "default")
					self.Prefs.autoSave = decoded.autoSave == true
					self.Prefs.autoLoad = decoded.autoLoad == true
				else
					self.Prefs.selected = "default"
					self.Prefs.autoSave = false
					self.Prefs.autoLoad = false
				end
				return self.Prefs
			end

			function self:SavePrefs()
				local json = safeEncode(self.Prefs)
				if not json then
					return false
				end
				if ensureFolders() then
					local ok = pcall(writefile, self.PrefsPath, json)
					return ok
				else
					MemoryStore[self.PrefsPath] = json
					return true
				end
			end

			function self:SetSelectedConfigName(name, savePrefs)
				self.Prefs.selected = sanitizeName(name)
				if self.Window then
					self.Window.CurrentConfig = self:CreateConfig(self.Prefs.selected)
				end
				if savePrefs ~= false then
					self:SavePrefs()
				end
			end

			function self:GetSelectedConfigName()
				return self.Prefs.selected or "default"
			end

			function self:SetAutoSave(enabled)
				self.Prefs.autoSave = enabled == true
				self:SavePrefs()
				if self.Prefs.autoSave and self.Window and self.Window.CurrentConfig then
					self.Window.CurrentConfig:Save()
				end
				notifySync()
			end

			function self:SetAutoLoad(enabled)
				self.Prefs.autoLoad = enabled == true
				self:SavePrefs()
				notifySync()
			end

			function self:SetScope(newGameId, newUserId)
				self.GameKey = tostring(newGameId or getDefaultGameKey())
				self.UserKey = tostring(newUserId or getDefaultUserKey())
				table.clear(self.Configs)
				table.clear(self.PendingData)
				computePaths()
				self:LoadPrefs()
				if self.Window then
					self.Window.CurrentConfig = self:CreateConfig(self.Prefs.selected)
				end
				notifySync()
			end

			function self:Register(flag, element)
				if type(flag) ~= "string" or flag == "" or not element or element._ignoreConfig then
					return
				end
				self.Flags[flag] = element
				local pending = self.PendingData[flag]
				if pending and type(pending) == "table" and ConfigManager.Parser[pending.__type] then
					self.PendingData[flag] = nil
					task.defer(function()
						if self._destroyed then
							return
						end
						self._isLoading = true
						pcall(ConfigManager.Parser[pending.__type].Load, element, pending, false)
						self._isLoading = false
					end)
				end
			end

			function self:ScheduleAutoSave()
				if self._destroyed or self._isLoading or not self.Prefs.autoSave then
					return
				end
				self._dirty = true
				self._autoSaveGen += 1
				local gen = self._autoSaveGen
				task.delay(self.AutoSaveDebounce, function()
					if not self._destroyed and self._autoSaveGen == gen and self._dirty and self.Prefs.autoSave then
						self._dirty = false
						local targetCfg = (self.Window and self.Window.CurrentConfig) or self:CreateConfig(self.Prefs.selected)
						if targetCfg then
							targetCfg:Save()
						end
					end
				end)
			end

			function self:FlushAutoSave()
				if self._dirty and self.Prefs.autoSave then
					self._dirty = false
					local targetCfg = (self.Window and self.Window.CurrentConfig) or self:CreateConfig(self.Prefs.selected)
					if targetCfg then
						targetCfg:Save()
					end
				end
			end

			function self:CreateConfig(name)
				local cleanName = sanitizeName(name)
				if self.Configs[cleanName] then
					return self.Configs[cleanName]
				end

				local mgr = self
				local cfg = {
					Name = cleanName,
					Path = configPath(cleanName),
				}

				function cfg:Save()
					mgr._dirty = false
					local win = mgr.Window
					local payload = {
						__meta = {
							gameId = mgr.GameKey,
							userId = mgr.UserKey,
							theme = win and win.ThemeName or "Dark",
							accent = win and win.AccentName or "Purple",
							motion = win and win:GetMotion() or "Full",
							anonymous = win and win.Anonymous == true or false,
							updatedAt = os.time(),
						},
						flags = {},
					}
					for flag, el in pairs(mgr.Flags) do
						if not el._ignoreConfig then
							local parser = el.__type and ConfigManager.Parser[el.__type]
							if parser then
								local ok, saved = pcall(parser.Save, el)
								if ok and saved then
									payload.flags[flag] = saved
								end
							end
						end
					end

					local json = safeEncode(payload)
					if not json then
						return false, "JSON encoding failed"
					end

					if ensureFolders() then
						local ok, err = pcall(writefile, cfg.Path, json)
						return ok, err
					end
					MemoryStore[cfg.Path] = json
					return true
				end

				function cfg:Load(silentCallbacks)
					local raw = nil
					if ensureFolders() and isfile(cfg.Path) then
						local ok, data = pcall(readfile, cfg.Path)
						if ok then
							raw = data
						end
					elseif MemoryStore[cfg.Path] then
						raw = MemoryStore[cfg.Path]
					end

					if not raw then
						return false, "Config not found"
					end

					local decoded = safeDecode(raw)
					if not decoded then
						return false, "Invalid JSON"
					end

					mgr._isLoading = true
					local win = mgr.Window
					if decoded.__meta and win then
						if decoded.__meta.theme then
							win:SetTheme(decoded.__meta.theme, true)
						end
						if decoded.__meta.accent then
							win:SetAccent(decoded.__meta.accent, true)
						end
						if decoded.__meta.motion then
							win:SetMotion(decoded.__meta.motion, true)
						end
						if decoded.__meta.anonymous ~= nil and win.SetAnonymous then
							win:SetAnonymous(decoded.__meta.anonymous == true)
						end
					end

					local fireSilent = silentCallbacks == true
					local flagsData = decoded.flags or decoded
					table.clear(mgr.PendingData)
					for flag, entry in pairs(flagsData) do
						local el = mgr.Flags[flag]
						if el and not el._ignoreConfig and type(entry) == "table" and entry.__type and ConfigManager.Parser[entry.__type] then
							pcall(ConfigManager.Parser[entry.__type].Load, el, entry, fireSilent)
						else
							mgr.PendingData[flag] = entry
						end
					end
					mgr._isLoading = false
					return true
				end

				function cfg:Delete()
					if ensureFolders() and isfile(cfg.Path) and type(delfile) == "function" then
						pcall(delfile, cfg.Path)
					end
					MemoryStore[cfg.Path] = nil
					mgr.Configs[cleanName] = nil
				end

				self.Configs[cleanName] = cfg
				return cfg
			end

			function self:AllConfigs()
				local seen = {}
				local list = {}
				local function addName(n)
					local clean = sanitizeName(n)
					if not seen[clean] then
						seen[clean] = true
						table.insert(list, clean)
					end
				end

				if ensureFolders() and type(listfiles) == "function" then
					local ok, files = pcall(listfiles, self.ConfigsPath)
					if ok and type(files) == "table" then
						for _, path in ipairs(files) do
							local name = path:match("([^/\\]+)%.json$")
							if name then
								addName(name)
							end
						end
					end
				else
					local prefix = self.ConfigsPath .. "/"
					for path in pairs(MemoryStore) do
						if path:sub(1, #prefix) == prefix then
							local name = path:match("([^/\\]+)%.json$")
							if name then
								addName(name)
							end
						end
					end
				end

				if not seen["default"] then
					addName("default")
				end
				table.sort(list, function(a, b)
					if a == "default" then
						return true
					elseif b == "default" then
						return false
					end
					return a:lower() < b:lower()
				end)
				return list
			end

			function self:ResetAll()
				for _, el in pairs(self.Flags) do
					if not el._ignoreConfig and el.Reset then
						pcall(el.Reset, el)
					end
				end
			end

			function self:TryAutoLoad()
				self:LoadPrefs()
				local target = self:CreateConfig(self.Prefs.selected)
				if self.Window then
					self.Window.CurrentConfig = target
				end
				if self.Prefs.autoLoad then
					target:Load(false)
				end
				notifySync()
			end

			function self:Destroy()
				self:FlushAutoSave()
				self._destroyed = true
				table.clear(self._syncListeners)
				table.clear(self.Flags)
				table.clear(self.Configs)
				table.clear(self.PendingData)
			end

			self:LoadPrefs()
			return self
		end

		return ConfigManager
	end

	__MODULES["src/config/ConfigUI"] = function()
		-- Ready-made per-Game & per-User Config Management UI Preset
		-- Layout: Select Config Dropdown (with "+ New Config"), 2-col { Save, Delete } Buttons, Auto Save & Auto Load Toggles

		local ConfigUI = {}

		local NEW_CONFIG_OPTION = "+ New Config"

		local function trimStr(s)
			return tostring(s or ""):match("^%s*(.-)%s*$") or ""
		end

		local function sanitizeDisplayName(s)
			local cleaned = trimStr(s):gsub('[\\/:*?"<>|]+', "_")
			return cleaned
		end

		function ConfigUI.Build(window, target, opts)
			if not window or not window.ConfigManager then
				return nil
			end
			opts = opts or {}

			local mgr = window.ConfigManager
			local section

			if target == nil then
				local tab = window:Tab({
					Title = opts.TabTitle or "Configs",
					PageTitle = opts.PageTitle or opts.TabTitle or "Configs",
					Subtitle = opts.TabSubtitle or "Per-game and per-account configuration profiles",
					Icon = opts.TabIcon or "save",
					Columns = opts.Columns or 2,
				})
				section = tab:Section({
					Title = opts.Title or "Config Manager",
					Icon = opts.Icon or "save",
					Column = opts.Column or 1,
					Collapsible = opts.Collapsible,
					IgnoreConfig = true,
				})
			elseif target.__type == "Section" then
				target.IgnoreConfig = true
				section = target
			else
				section = target:Section({
					Title = opts.Title or "Config Manager",
					Icon = opts.Icon or "save",
					Column = opts.Column,
					Collapsible = opts.Collapsible,
					IgnoreConfig = true,
				})
			end

			local syncing = false
			local selectDropdown
			local autoSaveToggle
			local autoLoadToggle

			local function buildOptions()
				local list = mgr:AllConfigs()
				table.insert(list, NEW_CONFIG_OPTION)
				return list
			end

			local function syncFromManager()
				if window.Destroyed or mgr._destroyed or mgr._isLoading then
					return
				end
				syncing = true
				if selectDropdown then
					local options = buildOptions()
					selectDropdown:Refresh(options)
					selectDropdown:Set(mgr:GetSelectedConfigName(), true)
				end
				if autoSaveToggle then
					autoSaveToggle:Set(mgr.Prefs.autoSave == true, true)
				end
				if autoLoadToggle then
					autoLoadToggle:Set(mgr.Prefs.autoLoad == true, true)
				end
				syncing = false
			end

			local function notify(title, content, icon, ntype, dur)
				if window and window.Notify then
					window:Notify({
						Title = title,
						Content = content,
						Icon = icon or "save",
						Type = ntype or "Info",
						Duration = dur or 2.8,
					})
				end
			end

			local function openNewConfigDialog()
				window:Dialog({
					Title = "New Config",
					Content = "Create a new config profile isolated for this game and account.",
					Icon = "folder-plus",
					Input = {
						Placeholder = "Enter config name (e.g. farm, legit)",
					},
					Buttons = {
						{
							Title = "Create & Save",
							Variant = "Primary",
							Callback = function(rawName)
								local clean = sanitizeDisplayName(rawName)
								if clean == "" or clean == NEW_CONFIG_OPTION then
									notify("Invalid Name", "Please enter a valid config name.", "alert-triangle", "Warning", 3)
									return
								end
								local cfg = mgr:CreateConfig(clean)
								mgr:SetSelectedConfigName(cfg.Name, true)
								local ok, err = cfg:Save()
								syncFromManager()
								if ok then
									notify("Config Created", 'Saved "' .. cfg.Name .. '".', "check", "Success", 3)
								else
									notify("Save Failed", tostring(err or "Write error"), "x-circle", "Danger", 4)
								end
							end,
						},
						{
							Title = "Cancel",
							Variant = "Default",
						},
					},
				})
			end

			-- 1) Dropdown: Select Config (+ Create New)
			selectDropdown = section:Dropdown({
				Title = opts.SelectTitle or "Select Config",
				Values = buildOptions(),
				Value = mgr:GetSelectedConfigName(),
				Clearable = false,
				SearchBarEnabled = opts.SearchBar ~= false,
				IgnoreConfig = true,
				Callback = function(val)
					if syncing then
						return
					end
					if val == NEW_CONFIG_OPTION then
						syncFromManager()
						openNewConfigDialog()
						return
					end
					if type(val) ~= "string" or val == "" then
						syncFromManager()
						return
					end

					local cfg = mgr:CreateConfig(val)
					mgr:SetSelectedConfigName(cfg.Name, true)
					if opts.LoadOnSelect ~= false then
						local ok, err = cfg:Load(opts.SilentLoad == true)
						syncFromManager()
						if ok then
							notify("Config Loaded", 'Loaded "' .. cfg.Name .. '".', "check", "Success", 2.8)
						elseif err == "Config not found" then
							notify("Profile Selected", '"' .. cfg.Name .. '" has no file yet — press Save.', "info", "Info", 3)
						else
							notify("Load Failed", tostring(err or "Read error"), "x-circle", "Danger", 4)
						end
					else
						syncFromManager()
					end
				end,
			})

			-- 2) 2-Column Buttons: { Save, Delete }
			local function performSave()
				local activeName = mgr:GetSelectedConfigName()
				local cfg = mgr:CreateConfig(activeName)
				mgr:SetSelectedConfigName(cfg.Name, true)
				local ok, err = cfg:Save()
				syncFromManager()
				if ok then
					notify("Config Saved", 'Saved "' .. cfg.Name .. '".', "check", "Success", 2.8)
				else
					notify("Save Failed", tostring(err or "Write error"), "x-circle", "Danger", 4)
				end
			end

			local function performDelete()
				local activeName = mgr:GetSelectedConfigName()
				local cfg = mgr:CreateConfig(activeName)
				cfg:Delete()
				mgr:SetSelectedConfigName("default", true)
				syncFromManager()
				notify("Config Deleted", 'Deleted "' .. activeName .. '".', "trash-2", "Info", 2.8)
			end

			local buttonsRow = section:Buttons({
				IgnoreConfig = true,
				Buttons = {
					{
						Title = opts.SaveTitle or "Save",
						Icon = "save",
						Variant = "Primary",
						Callback = performSave,
					},
					{
						Title = opts.DeleteTitle or "Delete",
						Icon = "trash-2",
						Variant = "Danger",
						Callback = function()
							if opts.ConfirmDelete ~= false then
								local activeName = mgr:GetSelectedConfigName()
								window:Dialog({
									Title = "Delete Config",
									Content = 'Are you sure you want to delete "' .. activeName .. '"?',
									Icon = "trash-2",
									Buttons = {
										{ Title = "Delete", Variant = "Danger", Callback = performDelete },
										{ Title = "Cancel", Variant = "Default" },
									},
								})
							else
								performDelete()
							end
						end,
					},
				},
			})

			-- 3) Toggle: Auto Save
			autoSaveToggle = section:Toggle({
				Title = opts.AutoSaveTitle or "Auto Save",
				Value = mgr.Prefs.autoSave == true,
				IgnoreConfig = true,
				Callback = function(val)
					if syncing then
						return
					end
					mgr:SetAutoSave(val == true)
				end,
			})

			-- 4) Toggle: Auto Load
			autoLoadToggle = section:Toggle({
				Title = opts.AutoLoadTitle or "Auto Load",
				Value = mgr.Prefs.autoLoad == true,
				IgnoreConfig = true,
				Callback = function(val)
					if syncing then
						return
					end
					mgr:SetAutoLoad(val == true)
				end,
			})

			mgr:OnSync(syncFromManager)

			return {
				Section = section,
				Dropdown = selectDropdown,
				Buttons = buttonsRow,
				AutoSaveToggle = autoSaveToggle,
				AutoLoadToggle = autoLoadToggle,
				Refresh = syncFromManager,
				Save = performSave,
				Delete = performDelete,
				PromptNew = openNewConfigDialog,
			}
		end

		return ConfigUI
	end

	__MODULES["src/components/ui/OverlayLayer"] = function()
		-- Shared unclipped portal layer for popovers, dropdown menus, and outside-click dismissal

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local OverlayLayer = {}

		function OverlayLayer.New(windowRoot, getScale)
			local self = {
				ActiveClose = nil,
				ActiveOwner = nil,
			}

			local Layer = Creator.New("Frame", {
				Name = "OverlayLayer",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 60,
				Parent = windowRoot,
			})

			local Backdrop = Creator.New("TextButton", {
				Name = "OverlayBackdrop",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				Visible = false,
				ZIndex = 60,
				Parent = Layer,
			})

			local MenuContainer = Creator.New("Frame", {
				Name = "MenuContainer",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 65,
				Parent = Layer,
			})

			self.Layer = Layer
			self.Container = MenuContainer

			function self:Close(exceptOwner)
				if self.ActiveOwner and exceptOwner and self.ActiveOwner == exceptOwner then
					return
				end
				if self.ActiveClose then
					local fn = self.ActiveClose
					self.ActiveClose = nil
					self.ActiveOwner = nil
					Backdrop.Visible = false
					Creator.SafeCallback(fn)
				else
					Backdrop.Visible = false
				end
			end

			function self:Open(owner, onClose, useBackdrop)
				self:Close(owner)
				self.ActiveOwner = owner
				self.ActiveClose = onClose
				Backdrop.Visible = (useBackdrop ~= false)
			end

			-- Position a floating menu relative to an anchor button in logical window coordinates
			function self:PositionMenu(menuFrame, anchorGui, menuWidth, menuHeight, alignRight, forceDown, instant)
				local scale = math.max(0.1, getScale and getScale() or Creator.Scale or 1)
				local rootPos = Layer.AbsolutePosition
				local rootSize = Layer.AbsoluteSize
				local aPos = anchorGui.AbsolutePosition
				local aSize = anchorGui.AbsoluteSize

				local relLeft = (aPos.X - rootPos.X) / scale
				local relTop = (aPos.Y - rootPos.Y) / scale
				local relW = aSize.X / scale
				local relH = aSize.Y / scale
				local maxW = rootSize.X / scale
				local maxH = rootSize.Y / scale

				local x = alignRight ~= false and (relLeft + relW - menuWidth) or relLeft
				x = math.clamp(x, 8, math.max(8, maxW - menuWidth - 8))

				local yBelow = relTop + relH + 6
				local yAbove = relTop - menuHeight - 6
				local openUp = (not forceDown) and (yBelow + menuHeight > maxH - 8) and (yAbove >= 8)
				local y = forceDown and yBelow or (openUp and yAbove or math.clamp(yBelow, 8, math.max(8, maxH - menuHeight - 8)))

				local targetX, targetY = math.round(x), math.round(y)
				if instant or Motion.IsOff() then
					menuFrame.Position = UDim2.fromOffset(targetX, targetY)
				else
					local offsetY = openUp and 4 or -4
					menuFrame.Position = UDim2.fromOffset(targetX, targetY + offsetY)
					Motion.Play(menuFrame, 0.16, { Position = UDim2.fromOffset(targetX, targetY) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "menuPos")
					Motion.Pop(menuFrame, 0.975, 0.16, "menuScale")
				end
				return openUp
			end

			Creator.AddSignal(Backdrop.Activated, function()
				self:Close()
			end)

			return self
		end

		return OverlayLayer
	end

	__MODULES["src/components/window/DynamicIsland"] = function()
		-- Floating Square Brand Button (replaces Dynamic Island: black square + centered DX Brand Logo + draggable)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local DynamicIsland = {}

		function DynamicIsland.New(parentGui, config, onOpen)
			config = config or {}
			local self = {
				Visible = false,
				_draggedMoved = false,
			}

			local Holder = Creator.New("Frame", {
				Name = "DuckXButton",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 16),
				Size = UDim2.fromOffset(48, 48),
				Visible = false,
				ZIndex = 90,
				Parent = parentGui,
				BackgroundColor3 = Color3.new(0, 0, 0),
			}, {
				Creator.Corner(13),
				Creator.Stroke("IslandBorder", "IslandBorderTransparency", 1),
			})

			local HolderScale = Creator.New("UIScale", { Scale = 1, Parent = Holder })
			self._baseScale = 1

			function self:SetBaseScale(scale)
				self._baseScale = math.max(0.82, scale or 1)
				HolderScale.Scale = self._baseScale
			end

			local touchPad = Creator.IsTouchOnly() and 12 or 0
			local ClickButton = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(1, touchPad, 1, touchPad),
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 91,
				Parent = Holder,
			}, {
				Creator.BrandLogo(40, config.Logo, {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					ZIndex = 92,
				}),
			})

			function self:SetTitle(_text) end
			function self:SetSubtitle(_text) end
			function self:SyncControlStates(_isAnon, _themeName) end

			function self:Show()
				if self.Visible then
					return
				end
				self.Visible = true
				Holder.Visible = true

				if Motion.IsOff() then
					HolderScale.Scale = self._baseScale
					return
				end

				HolderScale.Scale = self._baseScale * 0.82
				Motion.Play(HolderScale, 0.24, { Scale = self._baseScale }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "pop")
			end

			function self:Hide()
				if not self.Visible then
					return
				end
				self.Visible = false
				Holder.Visible = false
			end

			-- Draggable with peak-travel threshold so dragging away and back doesn't open window on release
			local startAbsPos = nil
			local maxTravel = 0
			local isDragging = false

			Holder:GetPropertyChangedSignal("Position"):Connect(function()
				if isDragging and startAbsPos then
					local curAbs = Holder.AbsolutePosition
					local dx = math.abs(curAbs.X - startAbsPos.X)
					local dy = math.abs(curAbs.Y - startAbsPos.Y)
					maxTravel = math.max(maxTravel, dx + dy)
				end
			end)

			Creator.Drag(Holder, ClickButton, {
				Padding = 8,
				OnDragStart = function()
					isDragging = true
					startAbsPos = Holder.AbsolutePosition
					maxTravel = 0
					self._draggedMoved = false
				end,
				OnDragEnd = function()
					isDragging = false
					self._draggedMoved = maxTravel > 8
					startAbsPos = nil
				end,
			})

			Creator.AddSignal(ClickButton.MouseEnter, function()
				if self.Visible then
					Motion.Play(HolderScale, 0.16, { Scale = self._baseScale * 1.06 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "hover")
				end
			end)

			Creator.AddSignal(ClickButton.MouseLeave, function()
				if self.Visible then
					Motion.Play(HolderScale, 0.16, { Scale = self._baseScale }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "hover")
				end
			end)

			Creator.AddSignal(ClickButton.MouseButton1Down, function()
				Motion.Play(HolderScale, 0.08, { Scale = self._baseScale * 0.94 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
			end)

			Creator.AddSignal(ClickButton.MouseButton1Up, function()
				Motion.Play(HolderScale, 0.14, { Scale = self._baseScale }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "hover")
			end)

			Creator.AddSignal(ClickButton.Activated, function()
				if self._draggedMoved then
					self._draggedMoved = false
					return
				end
				if onOpen then
					onOpen()
				end
			end)

			self.Frame = Holder
			return self
		end

		return DynamicIsland
	end

	__MODULES["src/components/window/SettingsPopover"] = function()
		-- Topbar Gear Appearance Popover (Dark/Light segment + Accent dropdown + Motion dropdown)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local Themes = __REQ("src/themes/init")

		local SettingsPopover = {}

		function SettingsPopover.New(window, gearBtn, overlay)
			local self = {
				IsOpen = false,
			}

			local Panel = Creator.New("Frame", {
				Name = "SettingsPopover",
				Size = UDim2.fromOffset(266, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				Visible = false,
				ZIndex = 70,
				Parent = overlay.Container,
				ThemeTag = { BackgroundColor3 = "PopoverBg" },
			}, {
				Creator.Corner(13),
				Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
				Creator.Padding(14, 14, 14, 14),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 10),
				}),
				Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 16),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 12,
					Text = "Appearance",
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 1,
					ThemeTag = { TextColor3 = "Text" },
				}),
			})

			-- Dark / Light Segmented Control
			local SegWrap = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 39),
				LayoutOrder = 2,
				Parent = Panel,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(9),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(3, 3, 3, 3),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					Padding = UDim.new(0, 4),
				}),
			})

			local segButtons = {}
			local function makeSegBtn(themeChoice, iconName, order)
				local stroke = Creator.Stroke("TabActiveBorder", "TabActiveBorderTransparency", 1)
				local ic = Creator.Icon(iconName, 14, "Text", { LayoutOrder = 1 })
				local lbl = Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("Medium"),
					TextSize = 12,
					Text = themeChoice,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "Text" },
				})
				local btn = Creator.New("TextButton", {
					Size = UDim2.new(0.5, -2, 1, 0),
					LayoutOrder = order,
					Parent = SegWrap,
					ThemeTag = { BackgroundColor3 = "TabActiveBg" },
				}, {
					Creator.Corner(7),
					stroke,
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 6),
					}),
					ic,
					lbl,
				})
				segButtons[themeChoice] = { Button = btn, Stroke = stroke, Icon = ic, Label = lbl }

				btn.Activated:Connect(function()
					window:SetTheme(themeChoice)
				end)
			end

			makeSegBtn("Dark", "moon", 1)
			makeSegBtn("Light", "sun", 2)

			local function refreshSegment()
				for choice, info in pairs(segButtons) do
					local active = (window.ThemeName == choice)
					Motion.Play(info.Button, 0.14, { BackgroundTransparency = active and 0 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "seg")
					info.Stroke.Enabled = active
					local tok = active and "Text" or "TextDim"
					Creator.SetThemeTag(info.Icon, { ImageColor3 = tok }, true)
					Creator.SetThemeTag(info.Label, { TextColor3 = tok }, true)
				end
			end

			-- Divider
			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				LayoutOrder = 3,
				Parent = Panel,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			-- Compact inline select builder for Accent & Animation inside popover
			local activeSubMenu = nil
			local function closeSubMenu()
				if activeSubMenu then
					activeSubMenu:Destroy()
					activeSubMenu = nil
				end
			end

			local function makeCompactSelectRow(labelText, options, getCurrent, onSelect, showDot, order)
				local row = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 32),
					BackgroundTransparency = 1,
					LayoutOrder = order,
					Parent = Panel,
				}, {
					Creator.New("TextLabel", {
						Size = UDim2.new(1, -126, 1, 0),
						FontFace = Creator.Font("Regular"),
						TextSize = 12,
						Text = labelText,
						TextXAlignment = Enum.TextXAlignment.Left,
						ThemeTag = { TextColor3 = "TextDim" },
					}),
				})

				local Dot = showDot and Creator.New("Frame", {
					Size = UDim2.fromOffset(12, 12),
					LayoutOrder = 1,
				}, {
					Creator.Corner(999),
				}) or nil

				local ValueText = Creator.New("TextLabel", {
					Size = UDim2.new(1, showDot and -38 or -20, 1, 0),
					FontFace = Creator.Font("Medium"),
					TextSize = 12,
					Text = getCurrent(),
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "Text" },
				})

				local Chev = Creator.Icon("chevron-down", 14, "TextFaint", { LayoutOrder = 3 })

				local ValueBtn = Creator.New("TextButton", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, 0, 0.5, 0),
					Size = UDim2.fromOffset(124, 30),
					Parent = row,
					ThemeTag = { BackgroundColor3 = "ControlBg" },
				}, {
					Creator.Corner(8),
					Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
					Creator.Padding(0, 8, 0, 8),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 6),
					}),
					Dot,
					ValueText,
					Chev,
				})

				local function syncValue()
					local cur = getCurrent()
					ValueText.Text = cur
					if Dot then
						Dot.BackgroundColor3 = Themes.Accents[cur] or Creator.Theme.Accent
					end
				end

				ValueBtn.Activated:Connect(function()
					if activeSubMenu and activeSubMenu:GetAttribute("Owner") == labelText then
						closeSubMenu()
						return
					end
					closeSubMenu()

					local menu = Creator.New("Frame", {
						Size = UDim2.fromOffset(132, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						ZIndex = 75,
						Parent = overlay.Container,
						ThemeTag = { BackgroundColor3 = "PopoverBg" },
					}, {
						Creator.Corner(10),
						Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
						Creator.Padding(5, 5, 5, 5),
						Creator.New("UIListLayout", {
							FillDirection = Enum.FillDirection.Vertical,
							Padding = UDim.new(0, 2),
						}),
					})
					menu:SetAttribute("Owner", labelText)
					activeSubMenu = menu

					local cur = getCurrent()
					for idx, opt in ipairs(options) do
						local isSel = (opt == cur)
						local optBtn = Creator.New("TextButton", {
							Size = UDim2.new(1, 0, 0, 28),
							LayoutOrder = idx,
							Parent = menu,
							BackgroundTransparency = 1,
							ThemeTag = { BackgroundColor3 = "ControlBg" },
						}, {
							Creator.Corner(7),
							Creator.Padding(0, 8, 0, 8),
							Creator.New("UIListLayout", {
								FillDirection = Enum.FillDirection.Horizontal,
								VerticalAlignment = Enum.VerticalAlignment.Center,
								Padding = UDim.new(0, 7),
							}),
							showDot and Creator.New("Frame", {
								Size = UDim2.fromOffset(10, 10),
								BackgroundColor3 = Themes.Accents[opt] or Color3.new(1, 1, 1),
								LayoutOrder = 1,
							}, { Creator.Corner(999) }) or nil,
							Creator.New("TextLabel", {
								Size = UDim2.new(1, showDot and -32 or -18, 1, 0),
								FontFace = Creator.Font("Regular"),
								TextSize = 12,
								Text = opt,
								TextXAlignment = Enum.TextXAlignment.Left,
								LayoutOrder = 2,
								ThemeTag = { TextColor3 = isSel and "Text" or "TextDim" },
							}),
							isSel and Creator.Icon("check", 13, "Accent", { LayoutOrder = 3 }) or nil,
						})

						optBtn.MouseEnter:Connect(function()
							Motion.Play(optBtn, 0.12, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
						end)
						optBtn.MouseLeave:Connect(function()
							Motion.Play(optBtn, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
						end)
						optBtn.Activated:Connect(function()
							closeSubMenu()
							onSelect(opt)
							syncValue()
							Motion.Pop(ValueBtn, 0.96, 0.2, "pop")
						end)
					end

					overlay:PositionMenu(menu, ValueBtn, 132, #options * 30 + 12, true)
				end)

				return syncValue
			end

			local syncAccent = makeCompactSelectRow("Theme", Themes.AccentOrder, function()
				return window.AccentName
			end, function(opt)
				window:SetAccent(opt)
			end, true, 4)

			local syncMotion = makeCompactSelectRow("Animation", { "Full", "Reduce", "Off" }, function()
				return Motion.GetMode()
			end, function(opt)
				window:SetMotion(opt)
			end, false, 5)

			-- Anonymous mode toggle row
			local AnonRow = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 32),
				BackgroundTransparency = 1,
				LayoutOrder = 6,
				Parent = Panel,
			}, {
				Creator.New("Frame", {
					Size = UDim2.new(1, -48, 1, 0),
					BackgroundTransparency = 1,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 7),
					}),
					Creator.Icon("eye-off", 14, "TextDim", { LayoutOrder = 1 }),
					Creator.New("TextLabel", {
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						FontFace = Creator.Font("Regular"),
						TextSize = 12,
						Text = "Anonymous",
						TextXAlignment = Enum.TextXAlignment.Left,
						LayoutOrder = 2,
						ThemeTag = { TextColor3 = "TextDim" },
					}),
				}),
			})

			local AnonSwitch = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				Size = UDim2.fromOffset(38, 22),
				Parent = AnonRow,
				ThemeTag = { BackgroundColor3 = window.Anonymous and "ToggleOn" or "ToggleOff" },
			}, {
				Creator.Corner(999),
			})

			local AnonKnob = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, window.Anonymous and 27 or 11, 0.5, 0),
				Size = UDim2.fromOffset(16, 16),
				Parent = AnonSwitch,
				ThemeTag = { BackgroundColor3 = window.Anonymous and "ToggleOnKnob" or "ToggleOffKnob" },
			}, {
				Creator.Corner(999),
			})

			local function syncAnonymous(animate)
				local on = window.Anonymous == true
				local trackTok = on and "ToggleOn" or "ToggleOff"
				local knobTok = on and "ToggleOnKnob" or "ToggleOffKnob"
				local targetPos = UDim2.new(0, on and 27 or 11, 0.5, 0)
				Creator.SetThemeTag(AnonSwitch, { BackgroundColor3 = trackTok }, animate)
				Creator.SetThemeTag(AnonKnob, { BackgroundColor3 = knobTok }, animate)
				if animate and not Motion.IsOff() then
					Motion.Play(AnonKnob, 0.24, { Position = targetPos }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "knob")
				else
					AnonKnob.Position = targetPos
				end
			end

			AnonSwitch.Activated:Connect(function()
				local nextVal = not (window.Anonymous == true)
				window:SetAnonymous(nextVal)
				syncAnonymous(true)
				window:Toast(nextVal and "Anonymous mode enabled" or "Anonymous mode disabled")
			end)

			function self:Sync()
				refreshSegment()
				syncAccent()
				syncMotion()
				syncAnonymous(false)
			end

			function self:Close()
				if not self.IsOpen then
					return
				end
				self.IsOpen = false
				closeSubMenu()
				Panel.Visible = false
				local gIcon = gearBtn:FindFirstChildOfClass("ImageLabel")
				if gIcon then
					Motion.Play(gIcon, 0.22, { Rotation = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "gear")
				end
			end

			function self:Open()
				if self.IsOpen then
					self:Close()
					overlay:Close()
					return
				end
				self:Sync()
				self.IsOpen = true
				overlay:Open(self, function()
					self:Close()
				end, true)
				Panel.Visible = true
				overlay:PositionMenu(Panel, gearBtn, 266, 222, true)
			end

			function self:Toggle()
				if self.IsOpen then
					overlay:Close()
				else
					self:Open()
				end
			end

			Creator.OnThemeChange(function()
				if self.IsOpen then
					self:Sync()
				end
			end)

			return self
		end

		return SettingsPopover
	end

	__MODULES["src/components/search/CommandPalette"] = function()
		-- Ctrl+K Command Palette with token scoring, RichText highlights, keyboard nav, and section flash

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local UserInputService = cloneref(game:GetService("UserInputService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local CommandPalette = {}

		local function escRich(str)
			return tostring(str):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
		end

		local function highlightMatch(text, tokens, accentColor)
			local str = tostring(text)
			local lower = str:lower()
			local ranges = {}

			for _, tok in ipairs(tokens) do
				if tok ~= "" then
					local startIdx = 1
					while true do
						local s, e = lower:find(tok, startIdx, true)
						if not s then
							break
						end
						table.insert(ranges, { s, e })
						startIdx = e + 1
					end
				end
			end

			if #ranges == 0 then
				return escRich(str)
			end

			table.sort(ranges, function(a, b)
				return a[1] < b[1]
			end)

			local merged = {}
			for _, r in ipairs(ranges) do
				local last = merged[#merged]
				if last and r[1] <= last[2] + 1 then
					last[2] = math.max(last[2], r[2])
				else
					table.insert(merged, { r[1], r[2] })
				end
			end

			local hexAccent = "#" .. accentColor:ToHex()
			local out = {}
			local pos = 1
			for _, r in ipairs(merged) do
				if r[1] > pos then
					table.insert(out, escRich(str:sub(pos, r[1] - 1)))
				end
				table.insert(out, string.format('<font color="%s"><b>%s</b></font>', hexAccent, escRich(str:sub(r[1], r[2]))))
				pos = r[2] + 1
			end
			if pos <= #str then
				table.insert(out, escRich(str:sub(pos)))
			end
			return table.concat(out)
		end

		local function scoreItem(item, tokens)
			local label = item.LabelLower
			local keywords = item.KeywordsLower
			local score = 0
			for _, t in ipairs(tokens) do
				if label == t then
					score += 500
				elseif label:sub(1, #t) == t then
					score += 250
				elseif label:find(t, 1, true) then
					score += 150
				elseif keywords:find(t, 1, true) then
					score += 60
				else
					return -1
				end
			end
			if item.Type == "tab" then
				score += 40
			elseif item.Type == "section" then
				score += 20
			end
			return score
		end

		function CommandPalette.New(window, windowRoot)
			local self = {
				IsOpen = false,
				Items = {},
				Filtered = {},
				ActiveIndex = 1,
				_rows = {},
			}

			local Backdrop = Creator.New("TextButton", {
				Name = "CommandPaletteOverlay",
				Size = UDim2.fromScale(1, 1),
				Text = "",
				Visible = false,
				ZIndex = 92,
				Parent = windowRoot,
				ThemeTag = {
					BackgroundColor3 = "OverlayBg",
					BackgroundTransparency = "OverlayTransparency",
				},
			}, {
				Creator.Corner(20),
			})

			local Palette = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(0.92, 0, 0.84, 0),
				ClipsDescendants = true,
				ZIndex = 93,
				Parent = Backdrop,
				ThemeTag = { BackgroundColor3 = "PopoverBg" },
			}, {
				Creator.New("UISizeConstraint", { MinSize = Vector2.new(260, 220), MaxSize = Vector2.new(500, 420) }),
				Creator.Corner(16),
				Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
			})

			local PaletteScale = Creator.New("UIScale", { Scale = 1, Parent = Palette })

			-- Search Input Header (54px)
			local SearchInput = Creator.New("TextBox", {
				Size = UDim2.new(1, -76, 1, 0),
				FontFace = Creator.Font("Regular"),
				TextSize = 15,
				Text = "",
				PlaceholderText = "Search tabs, functions, settings…",
				TextXAlignment = Enum.TextXAlignment.Left,
				ClearTextOnFocus = false,
				LayoutOrder = 2,
				ThemeTag = {
					TextColor3 = "Text",
					PlaceholderColor3 = "TextFaint",
				},
			})

			local EscBadge = Creator.New("TextButton", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 22),
				LayoutOrder = 3,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(5),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 7, 0, 7),
				Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Mono(),
					TextSize = 10.5,
					Text = "Esc",
					ThemeTag = { TextColor3 = "TextDim" },
				}),
			})

			local SearchHead = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 54),
				BackgroundTransparency = 1,
				Parent = Palette,
			}, {
				Creator.Padding(0, 16, 0, 16),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 10),
				}),
				Creator.Icon("search", 18, "TextFaint", { LayoutOrder = 1 }),
				SearchInput,
				EscBadge,
			})

			Creator.New("Frame", {
				Position = UDim2.fromOffset(0, 54),
				Size = UDim2.new(1, 0, 0, 1),
				Parent = Palette,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			local ResultsScroll = Creator.New("ScrollingFrame", {
				Position = UDim2.fromOffset(0, 55),
				Size = UDim2.new(1, 0, 1, -93),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				CanvasSize = UDim2.new(0, 0, 0, 0),
				ScrollBarThickness = 3,
				ScrollBarImageTransparency = 0.6,
				Parent = Palette,
				ThemeTag = { ScrollBarImageColor3 = "TextDim" },
			}, {
				Creator.Padding(8, 8, 8, 8),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 2),
				}),
			})

			-- Footer hint bar (38px)
			Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -38),
				Size = UDim2.new(1, 0, 0, 1),
				Parent = Palette,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			local Footer = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 38),
				BackgroundTransparency = 1,
				Parent = Palette,
			}, {
				Creator.Padding(0, 16, 0, 16),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 16),
				}),
				Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("Regular"),
					TextSize = 11,
					Text = "↑↓ navigate   ·   ↵ select   ·   Esc close",
					ThemeTag = { TextColor3 = "TextFaint" },
				}),
			})

			function self:RegisterItem(item)
				item.LabelLower = tostring(item.Label or ""):lower()
				item.KeywordsLower = tostring(item.Keywords or ""):lower()
				table.insert(self.Items, item)
			end

			function self:Close()
				if not self.IsOpen then
					return
				end
				self.IsOpen = false
				SearchInput:ReleaseFocus()
				Backdrop.Visible = false
			end

			local function activateItem(item)
				if not item then
					return
				end
				if item.Tab and item.Tab.Locked then
					if window and window.Toast then
						window:Toast('"' .. tostring(item.Tab.Title or "Tab") .. '" is locked', 2)
					end
					return
				end
				self:Close()
				if item.Tab then
					window:SelectTab(item.Tab)
				end
				if item.Section then
					task.defer(function()
						item.Section:SetCollapsed(false, true)
						if item.Tab and item.Tab.ScrollToSection then
							item.Tab:ScrollToSection(item.Section)
						end
						item.Section:Flash()
					end)
				end
			end

			local function setActiveIndex(idx)
				if #self.Filtered == 0 then
					return
				end
				self.ActiveIndex = math.clamp(idx, 1, #self.Filtered)
				for i, rowInfo in ipairs(self._rows) do
					local active = (i == self.ActiveIndex)
					Motion.Play(rowInfo.Button, 0.12, { BackgroundTransparency = active and 0 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "rowBg")
					Motion.Play(rowInfo.EnterIcon, 0.12, { ImageTransparency = active and 0.1 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "rowEnt")
					Creator.SetThemeTag(rowInfo.Icon, { ImageColor3 = active and "Accent" or "TextDim" }, true)
				end
			end

			local function renderResults(query)
				for _, child in ipairs(ResultsScroll:GetChildren()) do
					if child:IsA("GuiObject") then
						child:Destroy()
					end
				end
				table.clear(self._rows)

				local tokens = {}
				for word in tostring(query or ""):lower():gmatch("%S+") do
					table.insert(tokens, word)
				end

				local matches = {}
				if #tokens == 0 then
					for _, item in ipairs(self.Items) do
						if item.Type == "tab" then
							table.insert(matches, item)
						end
					end
				else
					local scored = {}
					for _, item in ipairs(self.Items) do
						local sc = scoreItem(item, tokens)
						if sc >= 0 then
							table.insert(scored, { item = item, score = sc })
						end
					end
					table.sort(scored, function(a, b)
						return a.score > b.score
					end)
					for i = 1, math.min(14, #scored) do
						table.insert(matches, scored[i].item)
					end
				end

				local tabsList, funcList = {}, {}
				for _, item in ipairs(matches) do
					if item.Type == "tab" then
						table.insert(tabsList, item)
					else
						table.insert(funcList, item)
					end
				end

				self.Filtered = {}
				for _, it in ipairs(tabsList) do
					table.insert(self.Filtered, it)
				end
				for _, it in ipairs(funcList) do
					table.insert(self.Filtered, it)
				end
				self.ActiveIndex = 1

				if #self.Filtered == 0 then
					Creator.New("TextLabel", {
						Size = UDim2.new(1, 0, 0, 80),
						FontFace = Creator.Font("Regular"),
						TextSize = 13,
						Text = string.format('No results for “%s”', tostring(query):match("^%s*(.-)%s*$")),
						Parent = ResultsScroll,
						ThemeTag = { TextColor3 = "TextFaint" },
					})
					return
				end

				local order = 0
				local accent = (Creator.Theme and Creator.Theme.Accent) or Color3.fromHex("#3b82f6")

				local function appendGroup(titleText, list)
					if #list == 0 then
						return
					end
					order += 1
					Creator.New("TextLabel", {
						Size = UDim2.new(1, 0, 0, 24),
						FontFace = Creator.Font("Bold"),
						TextSize = 10,
						Text = titleText:upper(),
						TextXAlignment = Enum.TextXAlignment.Left,
						LayoutOrder = order,
						Parent = ResultsScroll,
						ThemeTag = { TextColor3 = "TextFaint" },
					}, {
						Creator.Padding(6, 10, 2, 10),
					})

					for _, item in ipairs(list) do
						order += 1
						local rowIdx = #self._rows + 1
						local active = (rowIdx == self.ActiveIndex)

						local iconImg = Creator.Icon(item.Icon or "chevron-right", 15, active and "Accent" or "TextDim", {
							AnchorPoint = Vector2.new(0.5, 0.5),
							Position = UDim2.fromScale(0.5, 0.5),
						})
						local iconBox = Creator.New("Frame", {
							Size = UDim2.fromOffset(30, 30),
							LayoutOrder = 1,
							ThemeTag = { BackgroundColor3 = "ControlBg" },
						}, {
							Creator.Corner(8),
							Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
							iconImg,
						})

						local body = Creator.New("Frame", {
							Size = UDim2.new(1, -64, 0, 32),
							BackgroundTransparency = 1,
							LayoutOrder = 2,
						}, {
							Creator.New("UIListLayout", {
								FillDirection = Enum.FillDirection.Vertical,
								VerticalAlignment = Enum.VerticalAlignment.Center,
								Padding = UDim.new(0, 1),
							}),
							Creator.New("TextLabel", {
								Size = UDim2.new(1, 0, 0, 17),
								RichText = true,
								FontFace = Creator.Font("Medium"),
								TextSize = 13,
								Text = highlightMatch(item.Label, tokens, accent),
								TextXAlignment = Enum.TextXAlignment.Left,
								TextTruncate = Enum.TextTruncate.AtEnd,
								ThemeTag = { TextColor3 = "Text" },
							}),
							Creator.New("TextLabel", {
								Size = UDim2.new(1, 0, 0, 14),
								FontFace = Creator.Font("Regular"),
								TextSize = 11,
								Text = item.Hint or "",
								TextXAlignment = Enum.TextXAlignment.Left,
								TextTruncate = Enum.TextTruncate.AtEnd,
								ThemeTag = { TextColor3 = "TextFaint" },
							}),
						})

						local enterIcon = Creator.Icon("chevron-right", 14, "TextDim", {
							LayoutOrder = 3,
							ImageTransparency = active and 0.1 or 1,
						})

						local btn = Creator.New("TextButton", {
							Size = UDim2.new(1, 0, 0, 48),
							BackgroundTransparency = active and 0 or 1,
							LayoutOrder = order,
							Parent = ResultsScroll,
							ThemeTag = { BackgroundColor3 = "ControlBg" },
						}, {
							Creator.Corner(10),
							Creator.Padding(0, 10, 0, 10),
							Creator.New("UIListLayout", {
								FillDirection = Enum.FillDirection.Horizontal,
								VerticalAlignment = Enum.VerticalAlignment.Center,
								Padding = UDim.new(0, 11),
							}),
							iconBox,
							body,
							enterIcon,
						})

						table.insert(self._rows, {
							Button = btn,
							Icon = iconImg,
							EnterIcon = enterIcon,
						})

						btn.MouseEnter:Connect(function()
							setActiveIndex(rowIdx)
						end)
						btn.Activated:Connect(function()
							activateItem(item)
						end)
					end
				end

				appendGroup("Pages", tabsList)
				appendGroup("Functions", funcList)
			end

			function self:Open()
				if self.IsOpen then
					return
				end
				if window.Overlay then
					window.Overlay:Close()
				end
				self.IsOpen = true
				Backdrop.Visible = true
				SearchInput.Text = ""
				renderResults("")

				if Motion.IsOff() then
					Backdrop.BackgroundTransparency = (Creator.Theme and Creator.Theme.OverlayTransparency) or 0.45
					PaletteScale.Scale = 1
					Palette.Position = UDim2.fromScale(0.5, 0.5)
				else
					Backdrop.BackgroundTransparency = 1
					Motion.Play(Backdrop, 0.2, {
						BackgroundTransparency = (Creator.Theme and Creator.Theme.OverlayTransparency) or 0.45,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "overlayIn")
					Palette.Position = UDim2.new(0.5, 0, 0.5, 14)
					PaletteScale.Scale = 1
					Motion.Play(Palette, 0.22, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "palette")
				end

				task.defer(function()
					if self.IsOpen then
						SearchInput:CaptureFocus()
					end
				end)
			end

			function self:Toggle()
				if self.IsOpen then
					self:Close()
				else
					self:Open()
				end
			end

			Creator.AddSignal(SearchInput:GetPropertyChangedSignal("Text"), function()
				if self.IsOpen then
					renderResults(SearchInput.Text)
				end
			end)

			Creator.AddSignal(SearchInput.FocusLost, function(enterPressed)
				if enterPressed and self.IsOpen and self.Filtered[self.ActiveIndex] then
					activateItem(self.Filtered[self.ActiveIndex])
				end
			end)

			Creator.AddSignal(UserInputService.InputBegan, function(input)
				if not self.IsOpen then
					return
				end
				if input.KeyCode == Enum.KeyCode.Down then
					setActiveIndex(self.ActiveIndex + 1)
				elseif input.KeyCode == Enum.KeyCode.Up then
					setActiveIndex(self.ActiveIndex - 1)
				elseif input.KeyCode == Enum.KeyCode.Escape then
					self:Close()
				end
			end)

			EscBadge.Activated:Connect(function()
				self:Close()
			end)
			Backdrop.Activated:Connect(function()
				self:Close()
			end)

			return self
		end

		return CommandPalette
	end

	__MODULES["src/components/window/TabRail"] = function()
		-- Collapsible Left Tab Rail (196px <-> 56px icon-only) with collapsible TabSections

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local TabRail = {}

		function TabRail.New(window, bodyFrame)
			local rail = {
				IsCollapsed = false,
				UserCollapsed = false,
				Sections = {},
				Tabs = {},
				ActiveTab = nil,
				_sectionOrder = 0,
				_tabOrder = 0,
			}
			local self = rail

			local Rail = Creator.New("ScrollingFrame", {
				Name = "TabRail",
				Size = UDim2.new(0, 196, 1, 0),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				CanvasSize = UDim2.new(0, 0, 0, 0),
				ScrollingDirection = Enum.ScrollingDirection.Y,
				LayoutOrder = 1,
				Parent = bodyFrame,
				BackgroundTransparency = 0,
				ThemeTag = { BackgroundColor3 = "TabbarBg" },
			}, {
				Creator.Corner(15),
				Creator.Stroke("TabbarBorder", "TabbarBorderTransparency", 1),
				Creator.Padding(10, 10, 10, 10),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 3),
				}),
			})

			local RailPad = Rail:FindFirstChildOfClass("UIPadding")

			local function applyRailState(collapsed, animate)
				self.IsCollapsed = collapsed
				local targetWidth = collapsed and 56 or 196
				if animate then
					Motion.Play(Rail, 0.24, { Size = UDim2.new(0, targetWidth, 1, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "rail")
				else
					Rail.Size = UDim2.new(0, targetWidth, 1, 0)
				end

				RailPad.PaddingTop = UDim.new(0, collapsed and 8 or 10)
				RailPad.PaddingBottom = UDim.new(0, collapsed and 8 or 10)
				RailPad.PaddingLeft = UDim.new(0, collapsed and 6 or 10)
				RailPad.PaddingRight = UDim.new(0, collapsed and 6 or 10)

				for _, sec in ipairs(self.Sections) do
					sec.HeaderButton.Visible = not collapsed
					sec.Divider.Visible = sec.ShowDivider
					sec.DividerTopSpacer.Visible = collapsed and sec.ShowDivider
					-- In icon-only rail mode, keep all group tabs accessible
					sec.Body.Visible = collapsed or (not sec.Collapsed)
				end

				for _, tabEntry in ipairs(self.Tabs) do
					tabEntry.Label.Visible = not collapsed
					if tabEntry.LockBadge then
						tabEntry.LockBadge.Visible = (not collapsed) and (tabEntry.Tab and tabEntry.Tab.Locked == true)
					end
					local pad = tabEntry.Padding
					if collapsed then
						pad.PaddingLeft = UDim.new(0, 0)
						pad.PaddingRight = UDim.new(0, 0)
						tabEntry.Layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
					else
						pad.PaddingLeft = UDim.new(0, tabEntry.InSection and 24 or 11)
						pad.PaddingRight = UDim.new(0, 11)
						tabEntry.Layout.HorizontalAlignment = Enum.HorizontalAlignment.Left
					end
				end

				if window.OnRailCollapseChanged then
					window:OnRailCollapseChanged(collapsed)
				end
			end

			function self:SetCollapsed(collapsed, fromUser, animate)
				if fromUser then
					self.UserCollapsed = collapsed
				end
				applyRailState(collapsed, animate ~= false)
			end

			function self:Toggle()
				self:SetCollapsed(not self.IsCollapsed, true, true)
			end

			function self:SyncCompactMode(isCompact)
				if isCompact then
					applyRailState(true, false)
				else
					applyRailState(self.UserCollapsed, false)
				end
			end

			function self:SetActiveTab(tabObj)
				self.ActiveTab = tabObj
				if tabObj and tabObj.SectionGroup and tabObj.SectionGroup.Collapsed then
					tabObj.SectionGroup:SetCollapsed(false)
				end
				for _, entry in ipairs(self.Tabs) do
					local active = (entry.Tab == tabObj) and not (entry.Tab and entry.Tab.Locked)
					local wasActive = entry.IsActive
					entry.IsActive = active
					entry.Stroke.Enabled = active
					local isLocked = entry.Tab and entry.Tab.Locked == true
					Motion.Play(entry.Button, 0.16, { BackgroundTransparency = active and 0 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "bg")
					Creator.SetThemeTag(entry.Button, {
						BackgroundColor3 = active and "TabActiveBg" or "TabHoverBg",
					}, true)
					Creator.SetThemeTag(entry.Label, {
						TextColor3 = active and "Text" or (isLocked and "TextFaint" or "TabText"),
					}, true)
					Creator.SetThemeTag(entry.Icon, {
						ImageColor3 = active and "Accent" or (isLocked and "TextFaint" or "TabText"),
					}, true)
					Motion.Play(entry.Icon, 0.16, { ImageTransparency = active and 0 or (isLocked and 0.55 or 0.25) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "fade")

					if active then
						Motion.Play(entry.Indicator, 0.28, {
							Size = UDim2.fromOffset(3, 18),
							BackgroundTransparency = 0,
						}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "ind")
						if not wasActive then
							Motion.SpringPop(entry.Icon, 0.72, 1.14, 0.40, "tabIcon")
						end
					else
						Motion.Play(entry.Indicator, 0.18, {
							Size = UDim2.fromOffset(3, 0),
							BackgroundTransparency = 1,
						}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ind")
					end
				end
			end

			function self:AddTabSection(config)
				config = config or {}
				self._sectionOrder += 1
				local index = self._sectionOrder

				local showDiv = (index > 1) or (self._hasTopStandalone == true)
				local Divider = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 1),
					LayoutOrder = index * 10 - 2,
					Visible = showDiv,
					Parent = Rail,
					ThemeTag = {
						BackgroundColor3 = "Divider",
						BackgroundTransparency = "DividerTransparency",
					},
				})

				local DividerTopSpacer = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 6),
					BackgroundTransparency = 1,
					LayoutOrder = index * 10 - 1,
					Visible = false,
					Parent = Rail,
				})

				local Wrap = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = index * 10,
					Parent = Rail,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 3),
					}),
				})

				local Chev = Creator.Icon("chevron-down", 12, "TextFaint", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -8, 0.5, 0),
				})

				local HeaderBtn = Creator.New("TextButton", {
					Size = UDim2.new(1, 0, 0, 30),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					Visible = not self.IsCollapsed,
					Parent = Wrap,
					ThemeTag = { BackgroundColor3 = "TabHoverBg" },
				}, {
					Creator.Corner(8),
					Creator.New("Frame", {
						Size = UDim2.new(1, -24, 1, 0),
						BackgroundTransparency = 1,
					}, {
						Creator.Padding(0, 4, 0, 10),
						Creator.New("UIListLayout", {
							FillDirection = Enum.FillDirection.Horizontal,
							VerticalAlignment = Enum.VerticalAlignment.Center,
							Padding = UDim.new(0, 8),
						}),
						Creator.Icon(config.Icon or "folder", 14, "TextFaint", { LayoutOrder = 1 }),
						Creator.New("TextLabel", {
							AutomaticSize = Enum.AutomaticSize.X,
							Size = UDim2.fromScale(0, 1),
							FontFace = Creator.Font("Bold"),
							TextSize = 10.5,
							Text = tostring(config.Title or "Section"):upper(),
							TextXAlignment = Enum.TextXAlignment.Left,
							LayoutOrder = 2,
							ThemeTag = { TextColor3 = "TextFaint" },
						}),
					}),
					Chev,
				})

				local Body = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 2,
					Parent = Wrap,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 3),
					}),
				})

				local secCollapsed = (config.Opened ~= nil) and (config.Opened == false) or (config.Collapsed == true)
				local sec = {
					Index = index,
					ShowDivider = showDiv,
					Collapsed = secCollapsed,
					HeaderButton = HeaderBtn,
					Body = Body,
					Divider = Divider,
					DividerTopSpacer = DividerTopSpacer,
				}

				function sec:SetCollapsed(collapsed)
					self.Collapsed = collapsed
					if not rail.IsCollapsed then
						Body.Visible = not collapsed
					end
					Motion.Play(Chev, 0.18, { Rotation = collapsed and -90 or 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "chev")
				end

				function sec:Open()
					self:SetCollapsed(false)
				end

				function sec:Close()
					self:SetCollapsed(true)
				end

				function sec:Toggle()
					self:SetCollapsed(not self.Collapsed)
				end

				function sec:Tab(tabCfg)
					tabCfg = tabCfg or {}
					tabCfg.Section = self
					return window:Tab(tabCfg)
				end

				HeaderBtn.MouseEnter:Connect(function()
					Motion.Play(HeaderBtn, 0.15, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				end)
				HeaderBtn.MouseLeave:Connect(function()
					Motion.Play(HeaderBtn, 0.15, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				end)
				HeaderBtn.Activated:Connect(function()
					sec:SetCollapsed(not sec.Collapsed)
				end)

				if sec.Collapsed then
					sec:SetCollapsed(true)
				end

				table.insert(self.Sections, sec)
				return sec
			end

			function self:AddTabButton(tabObj, title, iconName, sectionGroup, layoutOrderOverride)
				self._tabOrder += 1
				local parentContainer = (sectionGroup and sectionGroup.Body) or Rail
				local inSection = sectionGroup ~= nil
				if not inSection and layoutOrderOverride and layoutOrderOverride < 0 then
					self._hasTopStandalone = true
				end

				local Indicator = Creator.New("Frame", {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 0, 0.5, 0),
					Size = UDim2.fromOffset(3, 0),
					BackgroundTransparency = 1,
					ThemeTag = { BackgroundColor3 = "Accent" },
				}, {
					Creator.Corner(4),
				})

				local IconImg = Creator.Icon(iconName or "circle", 16, "TabText", {
					LayoutOrder = 1,
					ImageTransparency = 0.25,
				})

				local LockBadge = Creator.Icon("lock", 12, "TextFaint", {
					LayoutOrder = 3,
					Visible = (tabObj and tabObj.Locked == true) or false,
				})

				local Label = Creator.New("TextLabel", {
					Size = UDim2.new(1, (tabObj and tabObj.Locked) and -42 or -26, 1, 0),
					FontFace = Creator.Font("Medium"),
					TextSize = 13,
					Text = title or "Tab",
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					Visible = not self.IsCollapsed,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = (tabObj and tabObj.Locked) and "TextFaint" or "TabText" },
				})

				local Stroke = Creator.Stroke("TabActiveBorder", "TabActiveBorderTransparency", 1)
				Stroke.Enabled = false

				local Pad = Creator.Padding(0, self.IsCollapsed and 0 or 11, 0, self.IsCollapsed and 0 or (inSection and 24 or 11))
				local Layout = Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					HorizontalAlignment = self.IsCollapsed and Enum.HorizontalAlignment.Center or Enum.HorizontalAlignment.Left,
					Padding = UDim.new(0, 10),
				})

				local Content = Creator.New("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
				}, {
					Pad,
					Layout,
					IconImg,
					Label,
					LockBadge,
				})

				local Btn = Creator.New("TextButton", {
					Size = UDim2.new(1, 0, 0, 38),
					BackgroundTransparency = 1,
					ClipsDescendants = true,
					LayoutOrder = layoutOrderOverride or self._tabOrder,
					Parent = parentContainer,
					ThemeTag = { BackgroundColor3 = "TabHoverBg" },
				}, {
					Creator.Corner(9),
					Stroke,
					Indicator,
					Content,
				})

				local entry = {
					Tab = tabObj,
					Button = Btn,
					Stroke = Stroke,
					Indicator = Indicator,
					Icon = IconImg,
					Label = Label,
					LockBadge = LockBadge,
					Padding = Pad,
					Layout = Layout,
					InSection = inSection,
					IsActive = false,
				}

				function entry:SyncLocked(locked)
					local lk = locked == true
					LockBadge.Visible = lk and (not rail.IsCollapsed)
					Label.Size = UDim2.new(1, lk and -42 or -26, 1, 0)
					if not self.IsActive then
						Creator.SetThemeTag(Label, { TextColor3 = lk and "TextFaint" or "TabText" }, true)
						Creator.SetThemeTag(IconImg, { ImageColor3 = lk and "TextFaint" or "TabText" }, true)
						Motion.Play(IconImg, 0.14, { ImageTransparency = lk and 0.55 or 0.25 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "fade")
					end
				end

				-- Staggered tabIn entrance (translateX: -8px -> 0 + fade)
				if not Motion.IsOff() then
					local delaySec = math.min(0.28, 0.04 + (self._tabOrder - 1) * 0.032)
					Content.Position = UDim2.fromOffset(-8, 0)
					Label.TextTransparency = 1
					IconImg.ImageTransparency = 1
					task.delay(delaySec, function()
						if not Btn.Parent then
							return
						end
						Motion.Play(Content, 0.36, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "tabIn")
						Motion.Play(Label, 0.28, { TextTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "tabIn")
						Motion.Play(IconImg, 0.28, { ImageTransparency = entry.IsActive and 0 or 0.25 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "fade")
					end)
				end

				Btn.MouseEnter:Connect(function()
					if tabObj and tabObj.Locked then
						return
					end
					if self.ActiveTab ~= tabObj and not Creator.IsTouchOnly() then
						Motion.Play(Btn, 0.16, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "bg")
						Creator.SetThemeTag(Label, { TextColor3 = "Text" }, true)
						Motion.Play(IconImg, 0.16, { ImageTransparency = 0.08 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "fade")
					end
				end)

				Btn.MouseLeave:Connect(function()
					if tabObj and tabObj.Locked then
						return
					end
					if self.ActiveTab ~= tabObj and not Creator.IsTouchOnly() then
						Motion.Play(Btn, 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "bg")
						Creator.SetThemeTag(Label, { TextColor3 = "TabText" }, true)
						Motion.Play(IconImg, 0.16, { ImageTransparency = 0.25 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "fade")
					end
				end)

				Btn.Activated:Connect(function()
					if tabObj and tabObj.Locked then
						Motion.Pop(LockBadge, 0.78, 0.20, "lockPop")
						return
					end
					window:SelectTab(tabObj)
				end)

				table.insert(self.Tabs, entry)
				return entry
			end

			self.Frame = Rail
			return self
		end

		return TabRail
	end

	__MODULES["src/components/window/SectionCard"] = function()
		-- Collapsible Section Card with gradient surface, border flash, and smooth height toggle

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local SectionCard = {}

		function SectionCard.New(tabPage, parentCol, config, layoutOrder)
			config = config or {}
			local initialCollapsed = (config.Opened ~= nil) and (config.Opened == false) or (config.Collapsed == true)
			local self = {
				__type = "Section",
				Title = config.Title or "Section",
				Icon = config.Icon,
				Collapsed = initialCollapsed,
				Collapsible = config.Collapsible ~= false,
				IgnoreConfig = (config.IgnoreConfig == true or config.ignoreConfig == true),
				Elements = {},
				Tab = tabPage,
				Window = tabPage.Window,
			}

			local CardStroke = Creator.Stroke("CardBorder", "CardBorderTransparency", 1)

			local CardGradient = Creator.New("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new(Creator.Theme.CardGradTop, Creator.Theme.CardGradBottom),
			})

			local Card = Creator.New("Frame", {
				Name = "Section_" .. self.Title,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = Color3.new(1, 1, 1),
				LayoutOrder = layoutOrder or 1,
				Parent = parentCol,
			}, {
				Creator.Corner(15),
				CardStroke,
				CardGradient,
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 0),
				}),
			})

			local function syncGradient(theme)
				CardGradient.Color = ColorSequence.new(theme.CardGradTop, theme.CardGradBottom)
			end
			Creator.OnThemeChange(syncGradient)

			-- Header
			local ChevIcon = Creator.Icon("chevron-down", 13, "TextFaint", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
			})

			local ChevBox = Creator.New("Frame", {
				Size = UDim2.fromOffset(26, 26),
				LayoutOrder = 3,
				Visible = self.Collapsible,
				ThemeTag = { BackgroundColor3 = "ChevronBg" },
			}, {
				Creator.Corner(8),
				Creator.Stroke("ChevronBorder", "ChevronBorderTransparency", 1),
				ChevIcon,
			})

			local HeaderIcon = config.Icon and Creator.Icon(config.Icon, 17, "TextDim", { LayoutOrder = 1 }) or nil

			local HeaderBtn = Creator.New("TextButton", {
				Size = UDim2.new(1, 0, 0, 44),
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				Parent = Card,
				ThemeTag = { BackgroundColor3 = "SectionHeadHover" },
			}, {
				Creator.Corner(15),
				Creator.Padding(12, 14, 10, 16),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 9),
				}),
				HeaderIcon,
				Creator.New("TextLabel", {
					Size = UDim2.new(1, (HeaderIcon and -26 or 0) - (self.Collapsible and 35 or 0), 1, 0),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 14.5,
					Text = self.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "Text" },
				}),
				ChevBox,
			})
			local TitleLabel = HeaderBtn:FindFirstChildOfClass("TextLabel")

			local Body = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				LayoutOrder = 2,
				Parent = Card,
			})

			local BodyInner = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Parent = Body,
			}, {
				Creator.Padding(4, 16, 16, 16),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 11),
				}),
			})

			local BodyListLayout = BodyInner:FindFirstChildOfClass("UIListLayout")

			function self:SetCollapsed(collapsed, instant)
				self.Collapsed = collapsed
				Motion.Play(ChevIcon, instant and 0 or 0.2, { Rotation = collapsed and -90 or 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "chev")

				if instant or Motion.IsOff() then
					Motion.Cancel(Body, "collapse")
					Body.AutomaticSize = collapsed and Enum.AutomaticSize.None or Enum.AutomaticSize.Y
					Body.Size = collapsed and UDim2.new(1, 0, 0, 0) or UDim2.new(1, 0, 0, 0)
					Body.Visible = not collapsed
					return
				end

				if collapsed then
					local startH = Body.AbsoluteSize.Y / math.max(0.1, Creator.Scale or 1)
					Body.AutomaticSize = Enum.AutomaticSize.None
					Body.Size = UDim2.new(1, 0, 0, startH)
					local tw = Motion.Play(Body, 0.24, { Size = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "collapse")
					if tw then
						tw.Completed:Once(function()
							if self.Collapsed then
								Body.Visible = false
							end
						end)
					else
						Body.Visible = false
					end
				else
					Body.Visible = true
					Body.AutomaticSize = Enum.AutomaticSize.None
					local targetH = BodyListLayout.AbsoluteContentSize.Y + 20
					Body.Size = UDim2.new(1, 0, 0, 0)
					local tw = Motion.Play(Body, 0.28, { Size = UDim2.new(1, 0, 0, targetH) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "collapse")
					if tw then
						tw.Completed:Once(function()
							if not self.Collapsed then
								Body.AutomaticSize = Enum.AutomaticSize.Y
							end
						end)
					else
						Body.AutomaticSize = Enum.AutomaticSize.Y
					end
				end
			end

			function self:Flash()
				local theme = Creator.Theme
				if not theme then
					return
				end
				Motion.Cancel(CardStroke, "flash")
				CardStroke.Color = theme.Accent
				CardStroke.Transparency = 0.2
				CardStroke.Thickness = math.max(2, Creator.Scale < 0.85 and 2.2 or 2)

				task.delay(0.65, function()
					if not CardStroke.Parent then
						return
					end
					local curTheme = Creator.Theme
					local baseThick = Creator.Scale < 0.85 and math.clamp(1 / Creator.Scale, 1, 1.65) or 1
					Motion.Play(CardStroke, 0.55, {
						Color = curTheme.CardBorder,
						Transparency = curTheme.CardBorderTransparency,
						Thickness = baseThick,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "flash")
				end)
			end

			function self:PlayEnter(_delaySec)
				-- Page transition uses pure fade via PageVeil without altering card scale/size
			end

			HeaderBtn.MouseEnter:Connect(function()
				Motion.Play(HeaderBtn, 0.16, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				if HeaderIcon then
					Creator.SetThemeTag(HeaderIcon, { ImageColor3 = "Text" }, true)
					Motion.Play(Motion.EnsureScale(HeaderIcon), 0.22, { Scale = 1.08 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "iconScale")
				end
				Creator.SetThemeTag(CardStroke, { Transparency = "CardBorderHoverTransparency" }, true)
				Creator.SetThemeTag(ChevBox, { BackgroundColor3 = "ControlHover" }, true)
			end)

			HeaderBtn.MouseLeave:Connect(function()
				Motion.Play(HeaderBtn, 0.16, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				if HeaderIcon then
					Creator.SetThemeTag(HeaderIcon, { ImageColor3 = "TextDim" }, true)
					Motion.Play(Motion.EnsureScale(HeaderIcon), 0.22, { Scale = 1 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "iconScale")
				end
				Creator.SetThemeTag(CardStroke, { Transparency = "CardBorderTransparency" }, true)
				Creator.SetThemeTag(ChevBox, { BackgroundColor3 = "ChevronBg" }, true)
			end)

			if self.Collapsible then
				HeaderBtn.Activated:Connect(function()
					self:SetCollapsed(not self.Collapsed, false)
				end)
			end

			if self.Collapsed then
				self:SetCollapsed(true, true)
			end

			self.Frame = Card
			self.Container = BodyInner

			function self:Open()
				self:SetCollapsed(false, false)
			end

			function self:Close()
				self:SetCollapsed(true, false)
			end

			function self:Toggle()
				self:SetCollapsed(not self.Collapsed, false)
			end

			function self:SetTitle(newTitle)
				self.Title = tostring(newTitle or "")
				if TitleLabel then
					TitleLabel.Text = self.Title
				end
			end

			function self:Destroy()
				if Card and Card.Parent then
					Card:Destroy()
				end
			end

			-- Register in Command Palette
			if self.Window and self.Window.Palette then
				self.Window.Palette:RegisterItem({
					Type = "section",
					Tab = self.Tab,
					Section = self,
					Label = self.Title,
					Icon = self.Icon or "layers",
					Hint = (self.Tab.Title or "Tab") .. " · Section",
					Keywords = self.Title .. " " .. (self.Tab.Title or ""),
				})
			end

			return self
		end

		return SectionCard
	end

	__MODULES["src/components/window/TabPage"] = function()
		-- Responsive 2-Column / 1-Column Tab Page with lazy visibility and scroll-to-section

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local SectionCard = __REQ("src/components/window/SectionCard")

		local TabPage = {}

		function TabPage.New(window, contentHost, config)
			config = config or {}
			local self = {
				__type = "Tab",
				Title = config.Title or "Tab",
				PageTitle = config.PageTitle or config.Title or "Tab",
				Subtitle = config.Subtitle or config.Desc or "",
				Icon = config.Icon or "circle",
				SectionGroup = config.SectionGroup,
				DefaultColumns = config.Columns or 2,
				Locked = config.Locked == true or config.locked == true,
				SingleColumn = (window and window.IsSingleColumn == true) or false,
				Sections = {},
				Col1Sections = {},
				Col2Sections = {},
				Elements = {},
				Window = window,
				_sectionOrder = 0,
				_defaultSection = nil,
			}

			local ScrollPad = Creator.Padding(4, 8, 16, 4)
			local Scroll = Creator.New("ScrollingFrame", {
				Name = "Page_" .. self.Title,
				Size = UDim2.fromScale(1, 1),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,
				CanvasSize = UDim2.new(0, 0, 0, 0),
				ScrollingDirection = Enum.ScrollingDirection.Y,
				ScrollBarThickness = 3,
				ScrollBarImageTransparency = 0.72,
				Visible = false,
				Parent = contentHost,
				ThemeTag = { ScrollBarImageColor3 = "TextDim" },
			}, {
				ScrollPad,
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 14),
				}),
			})

			-- Page Header
			local Head = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				Parent = Scroll,
			}, {
				Creator.Padding(0, 2, 2, 2),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 5),
				}),
			})

			local PageTitleLabel = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				FontFace = Creator.Font("Bold"),
				TextSize = 28,
				Text = self.PageTitle,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = 1,
				Parent = Head,
				ThemeTag = { TextColor3 = "Text" },
			})

			local PageSubtitleLabel = self.Subtitle ~= "" and Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				FontFace = Creator.Font("Regular"),
				TextSize = 12.5,
				Text = self.Subtitle,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = 2,
				Parent = Head,
				ThemeTag = { TextColor3 = "TextDim" },
			}) or nil

			-- Optional Full-Width Top Slot (e.g. Overview Hero Game Card)
			local TopSlot = Creator.New("Frame", {
				Name = "TopSlot",
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Visible = false,
				LayoutOrder = 2,
				Parent = Scroll,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 14),
				}),
			})
			self.TopSlot = TopSlot

			-- Columns Container
			local ColumnsFrame = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 3,
				Parent = Scroll,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Top,
					Padding = UDim.new(0, 14),
				}),
			})

			local LeftCol = Creator.New("Frame", {
				Name = "LeftColumn",
				Size = UDim2.new(0.5, -7, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				Parent = ColumnsFrame,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 14),
				}),
			})

			local RightCol = Creator.New("Frame", {
				Name = "RightColumn",
				Size = UDim2.new(0.5, -7, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 2,
				Parent = ColumnsFrame,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 14),
				}),
			})

			local function applyColumnLayout()
				local forceSingle = self.SingleColumn or (self.DefaultColumns == 1)
				if forceSingle then
					LeftCol.Size = UDim2.new(1, 0, 0, 0)
					RightCol.Visible = false
					for i, sec in ipairs(self.Col1Sections) do
						sec.Frame.LayoutOrder = i
						sec.Frame.Parent = LeftCol
					end
					for i, sec in ipairs(self.Col2Sections) do
						sec.Frame.LayoutOrder = 1000 + i
						sec.Frame.Parent = LeftCol
					end
				else
					LeftCol.Size = UDim2.new(0.5, -7, 0, 0)
					RightCol.Size = UDim2.new(0.5, -7, 0, 0)
					RightCol.Visible = true
					for i, sec in ipairs(self.Col1Sections) do
						sec.Frame.LayoutOrder = i
						sec.Frame.Parent = LeftCol
					end
					for i, sec in ipairs(self.Col2Sections) do
						sec.Frame.LayoutOrder = i
						sec.Frame.Parent = RightCol
					end
				end
			end

			function self:SetSingleColumn(single)
				if self.SingleColumn == single then
					return
				end
				self.SingleColumn = single
				applyColumnLayout()
			end

			applyColumnLayout()

			self._enterGen = 0

			function self:PlayEnter()
				local veil = window.PageVeil
				if not veil then
					return
				end
				if Motion.IsOff() then
					Motion.Cancel(veil, "pageFade")
					veil.Visible = false
					veil.BackgroundTransparency = 1
					return
				end

				self._enterGen += 1
				Motion.Cancel(veil, "pageFade")
				veil.BackgroundTransparency = 0
				veil.Visible = true
				local tw = Motion.Play(veil, 0.24, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "pageFade")
				if tw then
					tw.Completed:Once(function()
						if veil.Parent and veil.BackgroundTransparency > 0.98 then
							veil.Visible = false
						end
					end)
				else
					veil.Visible = false
				end
			end

			function self:SetVisible(visible)
				Scroll.Visible = visible
				if visible then
					Scroll.CanvasPosition = Vector2.zero
					self:PlayEnter()
				end
			end

			function self:SetLocked(locked)
				self.Locked = locked == true
				if self._railEntry and self._railEntry.SyncLocked then
					self._railEntry:SyncLocked(self.Locked)
				end
			end

			function self:Lock()
				self:SetLocked(true)
			end

			function self:Unlock()
				self:SetLocked(false)
			end

			function self:Select()
				if window and window.SelectTab then
					window:SelectTab(self)
				end
			end

			function self:ScrollToSection(sectionObj)
				if not sectionObj or not sectionObj.Frame or not sectionObj.Frame.Parent then
					return
				end
				local scale = math.max(0.1, Creator.Scale or 1)
				local relY = (sectionObj.Frame.AbsolutePosition.Y - Scroll.AbsolutePosition.Y) / scale + Scroll.CanvasPosition.Y
				local maxY = math.max(0, Scroll.AbsoluteCanvasSize.Y / scale - Scroll.AbsoluteSize.Y / scale)
				local target = Vector2.new(0, math.clamp(relY - 20, 0, maxY))
				Motion.Play(Scroll, 0.34, { CanvasPosition = target }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "scroll")
			end

			function self:Section(secConfig)
				secConfig = secConfig or {}
				self._sectionOrder += 1

				local colIndex = secConfig.Column
				if self.DefaultColumns == 1 then
					colIndex = 1
				elseif colIndex ~= 1 and colIndex ~= 2 then
					-- Auto-balance between column 1 and column 2
					colIndex = (#self.Col1Sections <= #self.Col2Sections) and 1 or 2
				end

				local targetList = colIndex == 1 and self.Col1Sections or self.Col2Sections
				local orderInCol = #targetList + 1
				local parentCol = (self.SingleColumn or self.DefaultColumns == 1) and LeftCol or (colIndex == 1 and LeftCol or RightCol)
				local effectiveOrder = ((self.SingleColumn or self.DefaultColumns == 1) and colIndex == 2) and (1000 + orderInCol) or orderInCol

				local sec = SectionCard.New(self, parentCol, secConfig, effectiveOrder)
				table.insert(targetList, sec)
				table.insert(self.Sections, sec)

				-- Attach Element builders onto SectionCard via window.ElementsLoader
				if window.ElementsLoader then
					window.ElementsLoader.Attach(sec, sec.Container, self, window)
				end

				return sec
			end

			-- Mount a raw non-interactive card frame into the responsive 2-col / 1-col layout
			function self:AddStaticCard(frame, column)
				local colIndex = (self.DefaultColumns == 1) and 1 or (column == 2 and 2 or 1)
				local targetList = colIndex == 1 and self.Col1Sections or self.Col2Sections
				local orderInCol = #targetList + 1
				local parentCol = (self.SingleColumn or self.DefaultColumns == 1) and LeftCol or (colIndex == 1 and LeftCol or RightCol)
				local effectiveOrder = ((self.SingleColumn or self.DefaultColumns == 1) and colIndex == 2) and (1000 + orderInCol) or orderInCol

				frame.LayoutOrder = effectiveOrder
				frame.Parent = parentCol
				table.insert(targetList, { Frame = frame })
				return frame
			end

			-- Allow calling Tab:Toggle(...) directly by lazily creating a default section
			local function ensureDefaultSection()
				if not self._defaultSection then
					self._defaultSection = self:Section({
						Title = self.Title,
						Icon = self.Icon,
						Column = 1,
						Collapsible = false,
					})
				end
				return self._defaultSection
			end

			if window.ElementsLoader then
				window.ElementsLoader.AttachLazyTab(self, ensureDefaultSection, window)
			end

			if window.Palette then
				window.Palette:RegisterItem({
					Type = "tab",
					Tab = self,
					Label = self.Title,
					Icon = self.Icon,
					Hint = "Open page",
					Keywords = string.format("%s %s %s", self.Title, self.PageTitle, self.Subtitle),
				})
			end

			self.ScrollFrame = Scroll
			applyColumnLayout()
			return self
		end

		return TabPage
	end

	__MODULES["src/components/window/Dialog"] = function()
		-- Modal confirmation / alert Dialog styled after Sodium Popover & Paragraph

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local Dialog = {}

		function Dialog.Show(windowRoot, config)
			config = config or {}
			local closed = false

			local Backdrop = Creator.New("TextButton", {
				Name = "DialogOverlay",
				Size = UDim2.fromScale(1, 1),
				Text = "",
				ZIndex = 96,
				Parent = windowRoot,
				ThemeTag = {
					BackgroundColor3 = "OverlayBg",
					BackgroundTransparency = "OverlayTransparency",
				},
			}, {
				Creator.Corner(20),
			})

			local ButtonsWrap = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 4,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = Enum.HorizontalAlignment.Right,
					Padding = UDim.new(0, 8),
				}),
			})

			local InputBox = nil
			local InputWrap = nil
			if config.Input then
				local inCfg = type(config.Input) == "table" and config.Input or {}
				local InputStroke = Creator.Stroke("InputBorder", "InputBorderTransparency", 1)
				InputWrap = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 36),
					LayoutOrder = 3,
					ThemeTag = { BackgroundColor3 = "InputBg" },
				}, {
					Creator.Corner(9),
					InputStroke,
					Creator.Padding(0, 12, 0, 12),
				})
				InputWrap.BackgroundTransparency = 0
				InputBox = Creator.New("TextBox", {
					Size = UDim2.fromScale(1, 1),
					FontFace = Creator.Font("Regular"),
					TextSize = 13,
					Text = tostring(inCfg.Default or ""),
					PlaceholderText = tostring(inCfg.Placeholder or "Enter value..."),
					ClearTextOnFocus = inCfg.ClearTextOnFocus == true,
					TextXAlignment = Enum.TextXAlignment.Left,
					Parent = InputWrap,
					ThemeTag = {
						TextColor3 = "Text",
						PlaceholderColor3 = "TextFaint",
					},
				})
				InputBox.Focused:Connect(function()
					if Creator.Theme then
						Motion.Play(InputStroke, 0.14, {
							Color = Creator.Theme.Accent,
							Transparency = 0.25,
						}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "dlgFocus")
					end
				end)
				InputBox.FocusLost:Connect(function()
					Creator.SetThemeTag(InputStroke, {
						Color = "InputBorder",
						Transparency = "InputBorderTransparency",
					}, true)
				end)
			end

			local bodyMsg = config.Content or config.Desc or config.Text
			local Card = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(0.90, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				ZIndex = 97,
				Parent = Backdrop,
				ThemeTag = { BackgroundColor3 = "PopoverBg" },
			}, {
				Creator.New("UISizeConstraint", { MinSize = Vector2.new(250, 0), MaxSize = Vector2.new(400, 480) }),
				Creator.Corner(16),
				Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
				Creator.Padding(18, 18, 16, 18),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 12),
				}),
				Creator.New("Frame", {
					Size = UDim2.fromScale(1, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 1,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 10),
					}),
					config.Icon and Creator.New("Frame", {
						Size = UDim2.fromOffset(30, 30),
						ThemeTag = { BackgroundColor3 = "ControlBg" },
					}, {
						Creator.Corner(8),
						Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
						Creator.Icon(config.Icon, 16, "Accent", {
							Position = UDim2.fromScale(0.5, 0.5),
							AnchorPoint = Vector2.new(0.5, 0.5),
						}),
					}) or Creator.BrandLogo(30, config.Logo),
					Creator.New("TextLabel", {
						Size = UDim2.new(1, -40, 0, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						FontFace = Creator.Font("SemiBold"),
						TextSize = 15,
						Text = config.Title or "Confirm",
						TextWrapped = true,
						TextXAlignment = Enum.TextXAlignment.Left,
						ThemeTag = { TextColor3 = "Text" },
					}),
				}),
				bodyMsg and Creator.New("TextLabel", {
					Size = UDim2.fromScale(1, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					FontFace = Creator.Font("Regular"),
					TextSize = 12.5,
					Text = tostring(bodyMsg),
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "TextDim" },
				}) or nil,
				InputWrap,
				ButtonsWrap,
			})

			if not Motion.IsOff() then
				Backdrop.BackgroundTransparency = 1
				Card.Position = UDim2.new(0.5, 0, 0.5, 12)
				Motion.Play(Backdrop, 0.18, {
					BackgroundTransparency = (Creator.Theme and Creator.Theme.OverlayTransparency) or 0.45,
				}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "dialogBg")
				Motion.Play(Card, 0.22, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "dialogPos")
			end

			local function close()
				if closed then
					return
				end
				closed = true
				local tw = Motion.Play(Card, 0.15, { Position = UDim2.new(0.5, 0, 0.5, 10) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, "dialogPos")
				Motion.Play(Backdrop, 0.15, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, "dialog")
				local function finalize()
					if Backdrop then
						Backdrop:Destroy()
					end
					if config.OnClose then
						Creator.SafeCallback(config.OnClose)
					end
				end
				if tw then
					tw.Completed:Once(finalize)
				else
					finalize()
				end
			end

			local buttons = config.Buttons or {
				{ Title = "OK", Variant = "Primary" },
			}
			for idx, item in ipairs(buttons) do
				local rawVariant = item.Variant or (idx == 1 and "Primary" or "Default")
				local vLower = tostring(rawVariant):lower()
				local isPrimary = vLower == "primary"
				local isDanger = vLower == "danger" or vLower == "destructive"
				local isTertiary = vLower == "tertiary" or vLower == "ghost" or vLower == "outline"

				local bgTok = isPrimary and "PrimaryBg" or (isDanger and "DangerBg" or (isTertiary and "ControlBg" or "ButtonBg"))
				local textTok = isPrimary and "PrimaryText" or (isDanger and "DangerText" or (isTertiary and "TextDim" or "ButtonText"))
				local borderTok = isDanger and "DangerBorder" or "ButtonBorder"
				local borderTransTok = isDanger and "DangerBorderTransparency" or "ButtonBorderTransparency"
				local btnIcon = item.Icon or item.icon

				local btn = Creator.New("TextButton", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 34),
					BackgroundTransparency = isTertiary and 0.65 or 0,
					LayoutOrder = idx,
					Parent = ButtonsWrap,
					ThemeTag = { BackgroundColor3 = bgTok },
				}, {
					Creator.Corner(9),
					(not isPrimary) and Creator.Stroke(borderTok, borderTransTok, 1) or nil,
					Creator.Padding(0, 14, 0, 14),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 6),
					}),
					btnIcon and Creator.Icon(btnIcon, 14, textTok, { LayoutOrder = 1 }) or nil,
					Creator.New("TextLabel", {
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						FontFace = Creator.Font("SemiBold"),
						TextSize = 12.5,
						Text = item.Title or item.Label or "OK",
						LayoutOrder = 2,
						ThemeTag = { TextColor3 = textTok },
					}),
				})

				btn.Activated:Connect(function()
					local inputVal = InputBox and InputBox.Text or nil
					if item.Validate and not item.Validate(inputVal) then
						return
					end
					if not item.KeepOpen then
						close()
					end
					if item.Callback then
						Creator.SafeCallback(item.Callback, inputVal)
					end
				end)
			end

			Backdrop.Activated:Connect(function()
				if config.CloseOnBackdrop ~= false then
					close()
				end
			end)

			return {
				Close = close,
				Destroy = close,
				Open = function() end,
				Instance = Backdrop,
			}
		end

		return Dialog
	end

	__MODULES["src/components/window/KeySystem"] = function()
		-- Standalone Key Verification Card for Duck X UI Library (WindUI-compatible API)
		-- Shows only the sleek centered Key Check card first; on valid key, main Window zooms in from center.

		local UserInputService = (cloneref or clonereference or function(i)
			return i
		end)(game:GetService("UserInputService"))
		local TweenService = (cloneref or clonereference or function(i)
			return i
		end)(game:GetService("TweenService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local KeySystem = {}

		local DISCORD_COLOR = Color3.fromHex("#5865F2")
		local SUCCESS_COLOR = Color3.fromHex("#22c55e")
		local DANGER_COLOR = Color3.fromHex("#ef4444")

		local function trim(s)
			return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
		end

		local function copyToClipboard(text)
			if not text or text == "" then
				return false
			end
			local fn = setclipboard or toclipboard or (syn and syn.write_clipboard) or (Clipboard and Clipboard.set)
			if type(fn) == "function" then
				local ok = pcall(fn, tostring(text))
				return ok
			end
			return false
		end

		local function readClipboard()
			local fn = getclipboard or (syn and syn.read_clipboard) or (Clipboard and Clipboard.get)
			if type(fn) == "function" then
				local ok, val = pcall(fn)
				if ok and type(val) == "string" then
					return trim(val)
				end
			end
			return nil
		end

		local function getKeyFilePath(ks)
			if type(ks.FileName) == "string" and ks.FileName ~= "" then
				return "DuckX_Hub/" .. ks.FileName
			end
			return "DuckX_Hub/key.txt"
		end

		local function readSavedKey(path)
			if type(isfile) ~= "function" or type(readfile) ~= "function" then
				return nil
			end
			local okExists, exists = pcall(isfile, path)
			if not okExists or not exists then
				return nil
			end
			local okRead, content = pcall(readfile, path)
			if okRead and type(content) == "string" then
				local k = trim(content)
				if k ~= "" then
					return k
				end
			end
			return nil
		end

		local function writeSavedKey(path, keyStr)
			if type(writefile) ~= "function" then
				return false
			end
			if type(makefolder) == "function" and type(isfolder) == "function" then
				local ok, exists = pcall(isfolder, "DuckX_Hub")
				if not (ok and exists) then
					pcall(makefolder, "DuckX_Hub")
				end
			end
			return pcall(writefile, path, tostring(keyStr))
		end

		local function buildKeySet(rawKey)
			local set = {}
			local count = 0
			if type(rawKey) == "string" then
				local k = trim(rawKey)
				if k ~= "" then
					set[k] = true
					count += 1
				end
			elseif type(rawKey) == "table" then
				for _, v in pairs(rawKey) do
					if type(v) == "string" then
						local k = trim(v)
						if k ~= "" and not set[k] then
							set[k] = true
							count += 1
						end
					end
				end
			end
			return set, count
		end

		function KeySystem.Show(window, screenGui, config, onUnlock)
			config = type(config) == "table" and config or {}

			local keySet, keyCount = buildKeySet(config.Key)
			local verifyFn = type(config.Verify) == "function" and config.Verify
				or (type(config.Callback) == "function" and config.Callback or nil)
			local saveEnabled = config.SaveKey == true
			local keyFilePath = getKeyFilePath(config)

			local function checkKey(rawInput)
				local candidate = trim(rawInput)
				if candidate == "" then
					return false, "Please enter a key first."
				end
				if verifyFn then
					local ok, res, msg = pcall(verifyFn, candidate)
					if not ok then
						return false, "Verification error. Please try again."
					end
					if res == true then
						return true, type(msg) == "string" and msg or "Key verified! Opening..."
					end
					return false, type(msg) == "string" and msg or "Invalid key. Please try again."
				end
				if keyCount > 0 then
					if keySet[candidate] then
						return true, "Key verified! Opening..."
					end
					return false, "Invalid key. Please try again."
				end
				return false, "No key validator configured yet."
			end

			-- Fast path: auto-unlock if SaveKey is enabled and saved key is already valid
			if saveEnabled then
				local saved = readSavedKey(keyFilePath)
				if saved then
					local okSaved = checkKey(saved)
					if okSaved then
						if config.OnSuccess then
							Creator.SafeCallback(config.OnSuccess, saved)
						end
						if onUnlock then
							Creator.SafeCallback(onUnlock, true)
						end
						return {
							Unlocked = true,
							SetScale = function() end,
							Close = function() end,
							Destroy = function() end,
						}
					end
				end
			end

			-- Lock window while Key Check is active
			window.KeyLocked = true
			if window.Overlay then
				window.Overlay:Close()
			end
			if window.Palette then
				window.Palette:Close()
			end
			if window.Frame then
				window.Frame.Visible = false
			end

			local closed = false
			local busy = false
			local dotPulseTween = nil
			local submitSheenTween = nil
			local statusGen = 0
			local baseScale = (window.Scaler and window.Scaler.Scale) or 1

			-- Current drag offset from screen center (in pixels, viewport-clamped)
			local CardWrap = nil
			local dragOffset = Vector2.new(0, 0)
			local isDragging = false
			local dragInput = nil
			local dragStartPos = nil
			local dragStartOffset = nil
			local dragConnections = {}

			local function clampOffsetToViewport(offsetVec)
				local vp = screenGui.AbsoluteSize
				local cardSize = CardWrap and CardWrap.AbsoluteSize or Vector2.new(424 * baseScale, 260 * baseScale)
				if vp.X <= 0 or vp.Y <= 0 then
					return offsetVec
				end
				local margin = 8
				local maxX = math.max(0, (vp.X - cardSize.X) * 0.5 - margin)
				local maxY = math.max(0, (vp.Y - cardSize.Y) * 0.5 - margin)
				return Vector2.new(
					math.clamp(offsetVec.X, -maxX, maxX),
					math.clamp(offsetVec.Y, -maxY, maxY)
				)
			end

			local function applyCardPosition(offsetVec, animated)
				dragOffset = clampOffsetToViewport(offsetVec)
				local targetPos = UDim2.new(0.5, math.round(dragOffset.X), 0.5, math.round(dragOffset.Y))
				if animated and not Motion.IsOff() then
					Motion.Play(CardWrap, 0.22, { Position = targetPos }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "ksPos")
				else
					CardWrap.Position = targetPos
				end
			end

			-- Full-screen dim backdrop (keeps game world subtly visible behind the centered card)
			local Backdrop = Creator.New("TextButton", {
				Name = "KeySystemOverlay",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = 0.56,
				Text = "",
				Active = true,
				AutoButtonColor = false,
				ZIndex = 120,
				Parent = screenGui,
			})

			-- Outer positioning wrapper (scaled by viewport scaler so PC & Mobile look identical)
			CardWrap = Creator.New("Frame", {
				Name = "KeySystemCard",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(424, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				ZIndex = 122,
				Parent = Backdrop,
			}, {
				Creator.New("UISizeConstraint", {
					MinSize = Vector2.new(272, 0),
					MaxSize = Vector2.new(424, 520),
				}),
			})

			local CardScale = Creator.New("UIScale", {
				Scale = baseScale,
				Parent = CardWrap,
			})

			-- Actual rounded card body (solid Duck X PopoverBg, crisp 1px border, zero corner overhang)
			local CardBorder = Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1)
			local CardBody = Creator.New("Frame", {
				Name = "CardBody",
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				ZIndex = 122,
				Parent = CardWrap,
				ThemeTag = { BackgroundColor3 = "PopoverBg" },
			}, {
				Creator.Corner(18),
				CardBorder,
			})

			-- Subtle centered drag handle pill (hints draggability, brightens on hover/drag)
			local DragHandlePill = Creator.New("Frame", {
				Name = "DragHandle",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 7),
				Size = UDim2.fromOffset(34, 3),
				BorderSizePixel = 0,
				BackgroundTransparency = 0.65,
				ZIndex = 126,
				Parent = CardBody,
				ThemeTag = { BackgroundColor3 = "TextDim" },
			}, {
				Creator.Corner(99),
			})

			-- Inner content container with balanced generous padding
			local Content = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				ZIndex = 123,
				Parent = CardBody,
			}, {
				Creator.Padding(20, 20, 16, 20),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 14),
					SortOrder = Enum.SortOrder.LayoutOrder,
				}),
			})

			-- Optional Thumbnail Banner (WindUI compatibility)
			if type(config.Thumbnail) == "table" and type(config.Thumbnail.Image) == "string" and config.Thumbnail.Image ~= "" then
				local ThumbFrame = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 92),
					ClipsDescendants = true,
					LayoutOrder = 1,
					Parent = Content,
					ThemeTag = { BackgroundColor3 = "ControlBg" },
				}, {
					Creator.Corner(11),
					Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				})
				Creator.New("ImageLabel", {
					Size = UDim2.fromScale(1, 1),
					Image = config.Thumbnail.Image,
					ScaleType = Enum.ScaleType.Crop,
					BackgroundTransparency = 1,
					Parent = ThumbFrame,
				})
				if config.Thumbnail.Title and tostring(config.Thumbnail.Title) ~= "" then
					Creator.New("Frame", {
						Size = UDim2.fromScale(1, 1),
						BackgroundColor3 = Color3.new(0, 0, 0),
						BackgroundTransparency = 0.55,
						Parent = ThumbFrame,
					}, {
						Creator.Padding(0, 12, 10, 12),
						Creator.New("TextLabel", {
							AnchorPoint = Vector2.new(0, 1),
							Position = UDim2.fromScale(0, 1),
							Size = UDim2.new(1, 0, 0, 20),
							BackgroundTransparency = 1,
							FontFace = Creator.Font("SemiBold"),
							TextSize = 13,
							TextColor3 = Color3.new(1, 1, 1),
							Text = tostring(config.Thumbnail.Title),
							TextXAlignment = Enum.TextXAlignment.Left,
						}),
					})
				end
			end

			-- Status Pill (top right of header)
			local StatusPillText = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				BackgroundTransparency = 1,
				FontFace = Creator.Font("SemiBold"),
				TextSize = 10,
				Text = "LOCKED",
				TextColor3 = DANGER_COLOR,
			})
			local StatusPillDot = Creator.New("Frame", {
				Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = DANGER_COLOR,
			}, {
				Creator.Corner(99),
			})
			if not Motion.IsOff() then
				dotPulseTween = TweenService:Create(
					StatusPillDot,
					TweenInfo.new(1.15, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
					{ BackgroundTransparency = 0.55 }
				)
				dotPulseTween:Play()
			end
			local StatusPillStroke = Creator.New("UIStroke", {
				Color = DANGER_COLOR,
				Transparency = 0.7,
				Thickness = 1,
			})
			local StatusPill = Creator.New("Frame", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 22),
				BackgroundColor3 = DANGER_COLOR,
				BackgroundTransparency = 0.87,
			}, {
				Creator.Corner(99),
				StatusPillStroke,
				Creator.Padding(0, 9, 0, 9),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5),
				}),
				StatusPillDot,
				StatusPillText,
			})

			local function setPillState(label, color)
				StatusPillText.Text = label
				Motion.Play(StatusPillText, 0.16, { TextColor3 = color }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksPillT")
				Motion.Play(StatusPillDot, 0.16, { BackgroundColor3 = color }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksPillD")
				Motion.Play(StatusPill, 0.16, { BackgroundColor3 = color }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksPillB")
				Motion.Play(StatusPillStroke, 0.16, { Color = color }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksPillS")
			end

			-- Header Row: Logo tile + Title/Subtitle + Right Status Pill
			local HeaderRow = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 2,
				Parent = Content,
			})

			local IconTileStroke = Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1)
			local HeaderIconWrap = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.fromOffset(38, 38),
				Parent = HeaderRow,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(10),
				IconTileStroke,
			})
			if config.Icon then
				Creator.Icon(config.Icon, 18, "Accent", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Parent = HeaderIconWrap,
				})
			else
				local logo = Creator.BrandLogo(32, config.Logo)
				logo.AnchorPoint = Vector2.new(0.5, 0.5)
				logo.Position = UDim2.fromScale(0.5, 0.5)
				logo.Parent = HeaderIconWrap
			end

			local titleStr = tostring(config.Title or (window.Title .. " Key Check"))
			local noteStr = tostring(config.Note or "Enter your key to unlock " .. window.Title .. ".")

			Creator.New("Frame", {
				Position = UDim2.fromOffset(50, 0),
				Size = UDim2.new(1, -134, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Parent = HeaderRow,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 2),
				}),
				Creator.New("TextLabel", {
					Size = UDim2.fromScale(1, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					FontFace = Creator.Font("Bold"),
					TextSize = 15.5,
					Text = titleStr,
					TextTruncate = Enum.TextTruncate.AtEnd,
					TextXAlignment = Enum.TextXAlignment.Left,
					ThemeTag = { TextColor3 = "Text" },
				}),
				Creator.New("TextLabel", {
					Size = UDim2.fromScale(1, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					FontFace = Creator.Font("Regular"),
					TextSize = 12,
					Text = noteStr,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					ThemeTag = { TextColor3 = "TextDim" },
				}),
			})
			StatusPill.Parent = HeaderRow

			-- Divider
			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				LayoutOrder = 3,
				Parent = Content,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			-- Key Input Field (44px tall, Mobile-friendly tap target, key icon + Paste/Clear micro-action)
			local InputStroke = Creator.Stroke("InputBorder", "InputBorderTransparency", 1)
			local InputKeyIcon = Creator.Icon("key-round", 15, "TextDim", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 13, 0.5, 0),
			})

			local InputWrap = Creator.New("Frame", {
				Name = "KeyInputWrap",
				Size = UDim2.new(1, 0, 0, 44),
				LayoutOrder = 4,
				Parent = Content,
				ThemeTag = { BackgroundColor3 = "InputBg" },
			}, {
				Creator.Corner(11),
				InputStroke,
				InputKeyIcon,
			})
			InputWrap.BackgroundTransparency = 0

			local KeyBox = Creator.New("TextBox", {
				Name = "KeyTextBox",
				Position = UDim2.new(0, 38, 0, 0),
				Size = UDim2.new(1, -80, 1, 0),
				BackgroundTransparency = 1,
				FontFace = Creator.Font("Regular"),
				TextSize = 13,
				Text = "",
				PlaceholderText = tostring(config.Placeholder or "Enter Key"),
				ClearTextOnFocus = false,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = InputWrap,
				ThemeTag = {
					TextColor3 = "Text",
					PlaceholderColor3 = "TextFaint",
				},
			})

			local QuickActionBtn = Creator.New("TextButton", {
				Name = "QuickKeyAction",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -7, 0.5, 0),
				Size = UDim2.fromOffset(30, 30),
				Text = "",
				AutoButtonColor = false,
				Parent = InputWrap,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(8),
			})
			QuickActionBtn.BackgroundTransparency = 0.5

			local QuickIconPaste = Creator.Icon("clipboard-paste", 13, "TextDim", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Parent = QuickActionBtn,
			})
			local QuickIconClear = Creator.Icon("x", 13, "TextDim", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Visible = false,
				Parent = QuickActionBtn,
			})

			KeyBox:GetPropertyChangedSignal("Text"):Connect(function()
				local hasText = #KeyBox.Text > 0
				QuickIconPaste.Visible = not hasText
				QuickIconClear.Visible = hasText
			end)
			QuickActionBtn.Activated:Connect(function()
				if busy or closed then
					return
				end
				if #KeyBox.Text > 0 then
					KeyBox.Text = ""
					KeyBox:CaptureFocus()
				else
					local pasted = readClipboard()
					if pasted and pasted ~= "" then
						KeyBox.Text = pasted
					end
				end
			end)

			-- Inline status feedback
			local StatusLabel = Creator.New("TextLabel", {
				Name = "KeyStatusLabel",
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				FontFace = Creator.Font("Medium"),
				TextSize = 11.5,
				Text = "",
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				Visible = false,
				LayoutOrder = 5,
				Parent = Content,
				ThemeTag = { TextColor3 = "TextDim" },
			})

			local function showStatus(msg, color, autoHideSec)
				statusGen += 1
				local myGen = statusGen
				StatusLabel.Text = tostring(msg or "")
				StatusLabel.TextColor3 = color or (Creator.Theme and Creator.Theme.TextDim or Color3.fromRGB(161, 161, 170))
				StatusLabel.Visible = (msg ~= nil and msg ~= "")
				if autoHideSec and autoHideSec > 0 then
					task.delay(autoHideSec, function()
						if not closed and statusGen == myGen and StatusLabel then
							StatusLabel.Visible = false
						end
					end)
				end
			end

			KeyBox.Focused:Connect(function()
				if Creator.Theme then
					Motion.Play(InputStroke, 0.14, {
						Color = Creator.Theme.Accent,
						Transparency = 0.12,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksFocus")
					Motion.Play(InputKeyIcon, 0.14, {
						ImageColor3 = Creator.Theme.Accent,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksIconF")
					Motion.Play(IconTileStroke, 0.16, {
						Color = Creator.Theme.Accent,
						Transparency = 0.35,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksTileS")
				end
			end)
			KeyBox.FocusLost:Connect(function()
				if busy or closed then
					return
				end
				Creator.SetThemeTag(InputStroke, {
					Color = "InputBorder",
					Transparency = "InputBorderTransparency",
				}, true)
				Creator.SetThemeTag(InputKeyIcon, { ImageColor3 = "TextDim" }, true)
				Creator.SetThemeTag(IconTileStroke, {
					Color = "ControlBorder",
					Transparency = "ControlBorderTransparency",
				}, true)
			end)

			-- Crisp shake on invalid key (relative to current dragged position!)
			local function shakeCard()
				if Motion.IsOff() then
					return
				end
				task.spawn(function()
					local baseX = math.round(dragOffset.X)
					local baseY = math.round(dragOffset.Y)
					local offsets = { -8, 8, -5, 5, -2, 0 }
					for _, ox in ipairs(offsets) do
						if closed or isDragging then
							return
						end
						Motion.Play(CardWrap, 0.04, { Position = UDim2.new(0.5, baseX + ox, 0.5, baseY) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksShake")
						task.wait(0.042)
					end
					if not closed and not isDragging then
						applyCardPosition(dragOffset, false)
					end
				end)
			end

			-- Tactile button factory
			local function makeActionBtn(opts)
				local bgTok = opts.BgToken
				local borderTok = opts.BorderToken or "ButtonBorder"
				local borderTransTok = opts.BorderTransToken or "ButtonBorderTransparency"
				local textTok = opts.TextToken or "ButtonText"

				local iconInst = opts.Icon and Creator.Icon(opts.Icon, 14, textTok, { LayoutOrder = 1 }) or nil
				if opts.IconColor and iconInst then
					Creator.ThemeObjects[iconInst] = nil
					iconInst.ImageColor3 = opts.IconColor
				end

				local lbl = Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					BackgroundTransparency = 1,
					FontFace = Creator.Font("SemiBold"),
					TextSize = 12,
					Text = opts.Title,
					LayoutOrder = 2,
					ThemeTag = opts.TextColor and nil or { TextColor3 = textTok },
				})
				if opts.TextColor then
					lbl.TextColor3 = opts.TextColor
				end

				local btn = Creator.New("TextButton", {
					Name = opts.Name or opts.Title,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 36),
					AutoButtonColor = false,
					BackgroundColor3 = opts.BgColor,
					BackgroundTransparency = opts.BgTransparency or 0,
					LayoutOrder = opts.LayoutOrder or 1,
					Parent = opts.Parent,
					ThemeTag = opts.BgColor and nil or { BackgroundColor3 = bgTok or "ButtonBg" },
				}, {
					Creator.Corner(9),
					(not opts.NoStroke) and Creator.Stroke(borderTok, borderTransTok, 1) or nil,
					Creator.Padding(0, 12, 0, 12),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 6),
					}),
					iconInst,
					lbl,
				})

				if opts.StrokeColor then
					local st = btn:FindFirstChildOfClass("UIStroke")
					if st then
						Creator.ThemeObjects[st] = nil
						st.Color = opts.StrokeColor
						st.Transparency = opts.StrokeTransparency or 0.55
					end
				end

				local baseBgTrans = opts.BgTransparency or 0
				btn.MouseEnter:Connect(function()
					if busy or closed then
						return
					end
					if opts.HoverBgTransparency ~= nil then
						Motion.Play(btn, 0.12, { BackgroundTransparency = opts.HoverBgTransparency }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					elseif Creator.Theme and opts.HoverToken then
						Motion.Play(btn, 0.12, { BackgroundColor3 = Creator.Theme[opts.HoverToken] }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					end
				end)
				btn.MouseLeave:Connect(function()
					if closed then
						return
					end
					if opts.BgTransparency ~= nil then
						Motion.Play(btn, 0.12, { BackgroundTransparency = opts.BgTransparency }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					elseif Creator.Theme and bgTok then
						Motion.Play(btn, 0.12, { BackgroundColor3 = Creator.Theme[bgTok] }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					end
				end)
				btn.InputBegan:Connect(function(input)
					if busy or closed then
						return
					end
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						Motion.Play(btn, 0.08, { BackgroundTransparency = math.min(0.88, baseBgTrans + 0.14) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					end
				end)
				btn.InputEnded:Connect(function(input)
					if closed then
						return
					end
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						Motion.Play(btn, 0.12, { BackgroundTransparency = opts.HoverBgTransparency or baseBgTrans }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBtnH")
					end
				end)

				return btn, lbl
			end

			-- Action Bar: [Exit] [Get key] [Discord]    [-> Submit]
			local ActionsWrap = Creator.New("Frame", {
				Name = "KeyActions",
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = 6,
				Parent = Content,
			})

			local LeftBtns = Creator.New("Frame", {
				Name = "LeftActions",
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				Parent = ActionsWrap,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 6),
					Wraps = true,
				}),
			})

			local ExitBtn = makeActionBtn({
				Name = "ExitButton",
				Title = "Exit",
				Icon = "log-out",
				BgToken = "ButtonBg",
				HoverToken = "DangerBg",
				TextToken = "ButtonText",
				LayoutOrder = 1,
				Parent = LeftBtns,
			})

			local GetKeyBtn = makeActionBtn({
				Name = "GetKeyButton",
				Title = "Get key",
				Icon = "key-round",
				BgToken = "ButtonBg",
				HoverToken = "ButtonHover",
				TextToken = "ButtonText",
				LayoutOrder = 2,
				Parent = LeftBtns,
			})

			local DiscordBtn = makeActionBtn({
				Name = "DiscordButton",
				Title = "Discord",
				Icon = "message-circle",
				BgColor = DISCORD_COLOR,
				BgTransparency = 0.84,
				HoverBgTransparency = 0.70,
				StrokeColor = DISCORD_COLOR,
				StrokeTransparency = 0.50,
				TextColor = Color3.fromHex("#c7d2fe"),
				IconColor = Color3.fromHex("#a5b4fc"),
				LayoutOrder = 3,
				Parent = LeftBtns,
			})

			local SubmitBtn, SubmitLabel = makeActionBtn({
				Name = "SubmitButton",
				Title = "Submit",
				Icon = "arrow-right",
				BgToken = "PrimaryBg",
				HoverToken = "PrimaryHover",
				TextToken = "PrimaryText",
				NoStroke = true,
				LayoutOrder = 4,
				Parent = ActionsWrap,
			})
			-- Subtle glossy light sheen sweeping smoothly across the primary Submit button (zero layout side-effects)
			local submitSheenGrad = Creator.New("UIGradient", {
				Rotation = 22,
				Offset = Vector2.new(-1, 0),
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(232, 236, 244)),
					ColorSequenceKeypoint.new(0.42, Color3.fromRGB(232, 236, 244)),
					ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
					ColorSequenceKeypoint.new(0.58, Color3.fromRGB(232, 236, 244)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(232, 236, 244)),
				}),
				Parent = SubmitBtn,
			})
			if not Motion.IsOff() then
				submitSheenTween = TweenService:Create(
					submitSheenGrad,
					TweenInfo.new(2.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, false, 1.8),
					{ Offset = Vector2.new(1, 0) }
				)
				submitSheenTween:Play()
			end

			local function updateActionsLayout()
				local compact = (ActionsWrap.AbsoluteSize.X > 0 and ActionsWrap.AbsoluteSize.X < 340)
					or (window.Scaler and window.Scaler.IsCompact and window.Scaler.IsPortrait)
				if compact then
					SubmitBtn.AnchorPoint = Vector2.new(0, 0)
					SubmitBtn.Position = UDim2.fromOffset(0, 44)
					SubmitBtn.Size = UDim2.new(1, 0, 0, 38)
				else
					SubmitBtn.AnchorPoint = Vector2.new(1, 0)
					SubmitBtn.Position = UDim2.fromScale(1, 0)
					SubmitBtn.Size = UDim2.fromOffset(0, 36)
				end
			end
			ActionsWrap:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateActionsLayout)
			task.defer(updateActionsLayout)

			-- Subtle Footer Hint
			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				LayoutOrder = 7,
				Parent = Content,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})
			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 14),
				BackgroundTransparency = 1,
				LayoutOrder = 8,
				Parent = Content,
			}, {
				Creator.New("TextLabel", {
					Size = UDim2.new(0.5, 0, 1, 0),
					BackgroundTransparency = 1,
					FontFace = Creator.Font("Medium"),
					TextSize = 10.5,
					Text = "Secured by " .. (window.Author or "Duck X"),
					TextXAlignment = Enum.TextXAlignment.Left,
					ThemeTag = { TextColor3 = "TextFaint" },
				}),
				Creator.New("TextLabel", {
					Position = UDim2.fromScale(0.5, 0),
					Size = UDim2.new(0.5, 0, 1, 0),
					BackgroundTransparency = 1,
					FontFace = Creator.Font("Regular"),
					TextSize = 10.5,
					Text = "Press Enter to verify",
					TextXAlignment = Enum.TextXAlignment.Right,
					ThemeTag = { TextColor3 = "TextFaint" },
				}),
			})

			-- Smooth PC + Mobile drag support on CardBody (clamped cleanly inside viewport)
			CardBody.Active = true
			table.insert(dragConnections, CardBody.MouseEnter:Connect(function()
				if not isDragging and not closed then
					Motion.Play(DragHandlePill, 0.14, { BackgroundTransparency = 0.3, Size = UDim2.fromOffset(44, 3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksHandle")
				end
			end))
			table.insert(dragConnections, CardBody.MouseLeave:Connect(function()
				if not isDragging and not closed then
					Motion.Play(DragHandlePill, 0.18, { BackgroundTransparency = 0.65, Size = UDim2.fromOffset(34, 3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksHandle")
				end
			end))
			table.insert(dragConnections, CardBody.InputBegan:Connect(function(input)
				if closed then
					return
				end
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					isDragging = true
					dragInput = input
					dragStartPos = Vector2.new(input.Position.X, input.Position.Y)
					dragStartOffset = dragOffset
					Motion.Play(DragHandlePill, 0.12, { BackgroundTransparency = 0.05, Size = UDim2.fromOffset(50, 3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksHandle")
					if Creator.Theme then
						Motion.Play(CardBorder, 0.12, { Color = Creator.Theme.Accent, Transparency = 0.45 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksCardB")
					end
				end
			end))
			table.insert(dragConnections, UserInputService.InputChanged:Connect(function(input)
				if not isDragging or closed then
					return
				end
				if input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
					if dragStartPos and dragStartOffset then
						local delta = Vector2.new(input.Position.X, input.Position.Y) - dragStartPos
						applyCardPosition(dragStartOffset + delta, false)
					end
				end
			end))
			table.insert(dragConnections, UserInputService.InputEnded:Connect(function(input)
				if not isDragging then
					return
				end
				if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					isDragging = false
					dragInput = nil
					dragStartPos = nil
					dragStartOffset = nil
					if not closed then
						Motion.Play(DragHandlePill, 0.18, { BackgroundTransparency = 0.65, Size = UDim2.fromOffset(34, 3) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksHandle")
						Creator.SetThemeTag(CardBorder, {
							Color = "PopoverBorder",
							Transparency = "PopoverBorderTransparency",
						}, true)
					end
				end
			end))

			-- Keep card size cleanly fitting narrow viewport widths
			local function applyViewportScale(newScale)
				baseScale = newScale or (window.Scaler and window.Scaler.Scale) or 1
				local vp = screenGui.AbsoluteSize
				local logicalAvailW = vp.X / math.max(0.1, baseScale)
				local targetW = math.clamp(math.floor(logicalAvailW - 28), 272, 424)
				CardWrap.Size = UDim2.fromOffset(targetW, 0)
				if not closed then
					CardScale.Scale = baseScale
					applyCardPosition(dragOffset, false)
				end
			end
			applyViewportScale(baseScale)

			-- Entrance animation (locked UIScale keeps every glyph razor-sharp during slide-in!)
			if not Motion.IsOff() then
				Backdrop.BackgroundTransparency = 1
				CardScale.Scale = baseScale
				CardWrap.Position = UDim2.new(0.5, 0, 0.5, 16)
				Motion.Play(Backdrop, 0.22, { BackgroundTransparency = 0.56 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksBg")
				Motion.Play(CardWrap, 0.26, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "ksPos")
			end

			local function cleanupAnimations()
				for _, tw in ipairs({ dotPulseTween, submitSheenTween }) do
					if tw then
						pcall(function()
							tw:Cancel()
						end)
					end
				end
				dotPulseTween = nil
				submitSheenTween = nil
				for _, conn in ipairs(dragConnections) do
					pcall(function()
						conn:Disconnect()
					end)
				end
				table.clear(dragConnections)
			end

			local function closeAndRevealWindow(destroyOnly)
				if closed then
					return
				end
				closed = true
				cleanupAnimations()
				if not destroyOnly then
					window.KeyLocked = false
				end
				if Motion.IsOff() then
					Backdrop:Destroy()
					if not destroyOnly and onUnlock then
						Creator.SafeCallback(onUnlock, false)
					end
					return
				end
				local tw = Motion.Play(CardWrap, 0.18, { Position = UDim2.new(0.5, math.round(dragOffset.X), 0.5, math.round(dragOffset.Y) + 12) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, "ksPos")
				Motion.Play(Backdrop, 0.18, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, "ksBg")
				if tw then
					tw.Completed:Once(function()
						if Backdrop then
							Backdrop:Destroy()
						end
						if not destroyOnly and onUnlock then
							Creator.SafeCallback(onUnlock, false)
						end
					end)
				else
					Backdrop:Destroy()
					if not destroyOnly and onUnlock then
						Creator.SafeCallback(onUnlock, false)
					end
				end
			end

			local function notify(title, desc, kind)
				if window.Notifier then
					window.Notifier:Notify({
						Title = title,
						Content = desc,
						Type = kind or "normal",
						Duration = 2.6,
					})
				end
			end

			local function runSubmit()
				if busy or closed then
					return
				end
				local inputKey = trim(KeyBox.Text)
				if inputKey == "" then
					showStatus("Please enter your key.", DANGER_COLOR, 3.0)
					Motion.Play(InputStroke, 0.14, { Color = DANGER_COLOR, Transparency = 0.15 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksFocus")
					shakeCard()
					return
				end

				busy = true
				SubmitLabel.Text = "Checking..."
				setPillState("CHECKING", Creator.Theme and Creator.Theme.Accent or Color3.fromHex("#3b82f6"))
				showStatus("Verifying key...", Creator.Theme and Creator.Theme.TextDim or Color3.fromRGB(161, 161, 170))

				task.spawn(function()
					local ok, msg = checkKey(inputKey)
					if closed then
						return
					end
					if ok then
						if saveEnabled then
							writeSavedKey(keyFilePath, inputKey)
						end
						setPillState("VERIFIED", SUCCESS_COLOR)
						Motion.Play(InputStroke, 0.16, { Color = SUCCESS_COLOR, Transparency = 0.1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksFocus")
						Motion.Play(InputKeyIcon, 0.16, { ImageColor3 = SUCCESS_COLOR }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksIconF")
						Motion.Play(IconTileStroke, 0.18, { Color = SUCCESS_COLOR, Transparency = 0.2 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksTileS")
						Motion.Play(CardBorder, 0.20, { Color = SUCCESS_COLOR, Transparency = 0.45 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksCardB")
						SubmitLabel.Text = "Verified"
						showStatus(msg or "Key verified! Opening...", SUCCESS_COLOR)
						task.wait(0.36)
						if closed then
							return
						end
						closeAndRevealWindow(false)
						notify("Key Verified", "Welcome to " .. window.Title, "green")
						if config.OnSuccess then
							Creator.SafeCallback(config.OnSuccess, inputKey)
						end
					else
						busy = false
						SubmitLabel.Text = "Submit"
						setPillState("INVALID", DANGER_COLOR)
						Motion.Play(InputStroke, 0.14, { Color = DANGER_COLOR, Transparency = 0.12 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksFocus")
						Motion.Play(InputKeyIcon, 0.14, { ImageColor3 = DANGER_COLOR }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "ksIconF")
						showStatus(msg or "Invalid key. Please try again.", DANGER_COLOR, 3.6)
						shakeCard()
						task.delay(1.1, function()
							if not closed and not busy then
								setPillState("LOCKED", DANGER_COLOR)
							end
						end)
					end
				end)
			end

			ExitBtn.Activated:Connect(function()
				if closed then
					return
				end
				closed = true
				cleanupAnimations()
				if config.OnExit then
					Creator.SafeCallback(config.OnExit)
				end
				window:Destroy()
			end)

			GetKeyBtn.Activated:Connect(function()
				if closed then
					return
				end
				if config.OnGetKey then
					Creator.SafeCallback(config.OnGetKey)
				end
				local url = config.URL or config.KeyURL or config.Link
				if type(url) == "string" and url ~= "" then
					local copied = copyToClipboard(url)
					if copied then
						showStatus("Key link copied to clipboard!", SUCCESS_COLOR, 2.8)
						notify("Get Key", "Link copied to clipboard.", "green")
					else
						showStatus("Copy unavailable: " .. url, Creator.Theme and Creator.Theme.TextDim, 4.0)
					end
				else
					showStatus("Get Key link is not configured yet.", Creator.Theme and Creator.Theme.TextDim, 2.8)
				end
			end)

			DiscordBtn.Activated:Connect(function()
				if closed then
					return
				end
				if config.OnDiscord then
					Creator.SafeCallback(config.OnDiscord)
				end
				local discordUrl = config.Discord or config.DiscordURL or config.Invite
				if type(discordUrl) == "string" and discordUrl ~= "" then
					local copied = copyToClipboard(discordUrl)
					if copied then
						showStatus("Discord invite copied to clipboard!", Color3.fromHex("#a5b4fc"), 2.8)
						notify("Discord", "Invite link copied to clipboard.", "normal")
					else
						showStatus("Copy unavailable: " .. discordUrl, Creator.Theme and Creator.Theme.TextDim, 4.0)
					end
				else
					showStatus("Discord invite is not configured yet.", Creator.Theme and Creator.Theme.TextDim, 2.8)
				end
			end)

			SubmitBtn.Activated:Connect(runSubmit)
			KeyBox.FocusLost:Connect(function(enterPressed)
				if enterPressed and not busy and not closed then
					runSubmit()
				end
			end)

			return {
				Unlocked = false,
				SetScale = applyViewportScale,
				Close = function()
					closeAndRevealWindow(false)
				end,
				Destroy = function()
					closeAndRevealWindow(true)
				end,
				SetStatus = showStatus,
				Instance = Backdrop,
			}
		end

		return KeySystem
	end

	__MODULES["src/components/window/OverviewView"] = function()
		-- Dedicated static Overview Dashboard (zero hover effects on status/executor cards)
		-- Layout: Full-width Hero Game Card -> 4 Static KPI Mini Cards.
		-- Telemetry: Event-driven where possible + auto-sleeping RenderStepped FPS counter (0 cost when hidden/inactive).

		local Players = game:GetService("Players")
		local RunService = game:GetService("RunService")
		local Stats = game:GetService("Stats")

		local Creator = __REQ("src/modules/Creator")

		local OverviewView = {}

		local COLOR_OK = Color3.fromHex("#22c55e")
		local COLOR_WARN = Color3.fromHex("#f59e0b")
		local COLOR_ERR = Color3.fromHex("#ef4444")

		local function createCardSurface(name, parent, extraProps)
			local grad = Creator.New("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new(Creator.Theme.CardGradTop, Creator.Theme.CardGradBottom),
			})
			Creator.OnThemeChange(function(th)
				grad.Color = ColorSequence.new(th.CardGradTop, th.CardGradBottom)
			end)

			local props = {
				Name = name,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundColor3 = Color3.new(1, 1, 1),
				ClipsDescendants = true,
				Active = false,
				Parent = parent,
			}
			if extraProps then
				for k, v in pairs(extraProps) do
					props[k] = v
				end
			end

			return Creator.New("Frame", props, {
				Creator.Corner(15),
				Creator.Stroke("CardBorder", "CardBorderTransparency", 1),
				grad,
			})
		end

		local function createStatMiniCard(parent, name, iconName, titleText, initialValue, initialSub, layoutOrder)
			local card = createCardSurface(name, parent, {
				Size = UDim2.new(0.25, -8, 0, 68),
				AutomaticSize = Enum.AutomaticSize.None,
				LayoutOrder = layoutOrder,
			})

			local inner = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Parent = card,
			}, {
				Creator.Padding(10, 12, 10, 12),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 3),
				}),
			})

			local dot = Creator.New("Frame", {
				Size = UDim2.fromOffset(6, 6),
				BackgroundColor3 = COLOR_OK,
				LayoutOrder = 3,
				Visible = false,
			}, { Creator.Corner(999) })

			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 15),
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				Parent = inner,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5),
				}),
				Creator.Icon(iconName, 12, "TextFaint", { LayoutOrder = 1 }),
				Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("Medium"),
					TextSize = 11,
					Text = titleText,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "TextDim" },
				}),
				dot,
			})

			local valueLbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 20),
				FontFace = Creator.Font("Bold"),
				TextSize = 15,
				Text = tostring(initialValue or "—"),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 2,
				Parent = inner,
				ThemeTag = { TextColor3 = "Text" },
			})

			local subLbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 13),
				FontFace = Creator.Font("Regular"),
				TextSize = 10.5,
				Text = tostring(initialSub or ""),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 3,
				Parent = inner,
				ThemeTag = { TextColor3 = "TextFaint" },
			})

			local lastVal, lastSub, lastDotColor = tostring(initialValue or "—"), tostring(initialSub or ""), nil

			return {
				Card = card,
				Set = function(val, sub, dotColor)
					local vs = tostring(val or "—")
					if vs ~= lastVal then
						lastVal = vs
						valueLbl.Text = vs
					end
					if sub ~= nil then
						local ss = tostring(sub)
						if ss ~= lastSub then
							lastSub = ss
							subLbl.Text = ss
						end
					end
					if dotColor ~= nil and dotColor ~= lastDotColor then
						lastDotColor = dotColor
						dot.Visible = true
						dot.BackgroundColor3 = dotColor
					end
				end,
			}
		end

		local function formatDuration(seconds)
			local s = math.max(0, math.floor(seconds))
			local h = math.floor(s / 3600)
			local m = math.floor((s % 3600) / 60)
			local sec = s % 60
			if h > 0 then
				return string.format("%02d:%02d:%02d", h, m, sec)
			end
			return string.format("%02d:%02d", m, sec)
		end

		local pingStatItem = nil
		local function getPingMs()
			if not pingStatItem then
				pcall(function()
					pingStatItem = Stats.Network.ServerStatsItem["Data Ping"]
				end)
			end
			if not pingStatItem then
				return nil
			end
			local ok, val = pcall(pingStatItem.GetValue, pingStatItem)
			if ok and type(val) == "number" then
				return math.floor(val + 0.5)
			end
			return nil
		end

		function OverviewView.Build(window, ov, opts)
			opts = opts or {}
			local localPlayer = opts.LocalPlayer or Players.LocalPlayer
			local resolveExperienceInfo = opts.ResolveExperienceInfo
			local topbarBrandCtrl = opts.TopbarBrandCtrl

			local placeId = game.PlaceId or 0
			local gameId = game.GameId or 0
			local sessionStart = os.clock()

			if not ov.TopSlot then
				return {}
			end
			ov.TopSlot.Visible = true

			-- ----------------------------------------------------------------
			-- 1. Full-Width Hero Game Card
			-- ----------------------------------------------------------------
			local thumbUri = string.format("rbxthumb://type=GameThumbnail&id=%d&w=768&h=432", placeId)
			local iconUri = gameId > 0
				and string.format("rbxthumb://type=GameIcon&id=%d&w=150&h=150", gameId)
				or thumbUri

			local GameCard = createCardSurface("OverviewGameCard", ov.TopSlot, {
				Size = UDim2.new(1, 0, 0, 108),
				AutomaticSize = Enum.AutomaticSize.None,
				LayoutOrder = 1,
				ThemeTag = { BackgroundTransparency = "CardBgTransparency" },
			})

			Creator.New("ImageLabel", {
				Size = UDim2.fromScale(1, 1),
				Image = thumbUri,
				ScaleType = Enum.ScaleType.Crop,
				ImageTransparency = 0.80,
				BackgroundTransparency = 1,
				ZIndex = 1,
				Parent = GameCard,
			}, {
				Creator.Corner(15),
				Creator.New("UIGradient", {
					Rotation = 0,
					Transparency = NumberSequence.new({
						NumberSequenceKeypoint.new(0, 0.55),
						NumberSequenceKeypoint.new(0.55, 0.25),
						NumberSequenceKeypoint.new(1, 0.0),
					}),
				}),
			})

			local CardContent = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Parent = GameCard,
			}, {
				Creator.Padding(14, 16, 14, 16),
			})

			Creator.New("ImageLabel", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.fromOffset(76, 76),
				Image = iconUri,
				ScaleType = Enum.ScaleType.Crop,
				ZIndex = 4,
				Parent = CardContent,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(14),
				Creator.Stroke("CardBorder", "CardBorderTransparency", 1),
			})

			local StatusPill = Creator.New("Frame", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 20),
				LayoutOrder = 1,
				ZIndex = 4,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(999),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 8, 0, 7),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5),
				}),
				Creator.New("Frame", {
					Size = UDim2.fromOffset(6, 6),
					BackgroundColor3 = COLOR_OK,
					LayoutOrder = 1,
				}, { Creator.Corner(999) }),
				Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("Bold"),
					TextSize = 10,
					Text = "IN GAME",
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "TextDim" },
				}),
			})

			local GameTitleLbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 22),
				FontFace = Creator.Font("Bold"),
				TextSize = 17,
				Text = placeId > 0 and ("Experience #" .. tostring(placeId)) or "Roblox Studio",
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 2,
				ZIndex = 4,
				ThemeTag = { TextColor3 = "Text" },
			})

			local cachedCreator = nil
			local function buildMetaText(leavingPlayer)
				local pCount = #Players:GetPlayers()
				if leavingPlayer and leavingPlayer.Parent == Players then
					pCount = math.max(0, pCount - 1)
				end
				local maxP = Players.MaxPlayers or 0
				local cPart = cachedCreator and ("By " .. cachedCreator .. "  ·  ") or ""
				return string.format("%sID %d  ·  %d/%d Players", cPart, placeId, pCount, maxP)
			end

			local GameMetaLbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 16),
				FontFace = Creator.Font("Regular"),
				TextSize = 12,
				Text = buildMetaText(nil),
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 3,
				ZIndex = 4,
				ThemeTag = { TextColor3 = "TextDim" },
			})

			Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 92, 0.5, 0),
				Size = UDim2.new(1, -184, 0, 68),
				BackgroundTransparency = 1,
				ZIndex = 4,
				Parent = CardContent,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 4),
				}),
				StatusPill,
				GameTitleLbl,
				GameMetaLbl,
			})

			local CopyIdBtn = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 30),
				ZIndex = 5,
				Parent = CardContent,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(9),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 10, 0, 10),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 5),
				}),
				Creator.Icon("copy", 12, "TextDim", { LayoutOrder = 1 }),
				Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 11.5,
					Text = "Copy ID",
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "Text" },
				}),
			})
			Creator.BindHoverScale(CopyIdBtn, CopyIdBtn, 1.04, 0.94)
			CopyIdBtn.Activated:Connect(function()
				local fn = setclipboard or toclipboard or (Clipboard and Clipboard.set)
				if type(fn) == "function" then
					pcall(fn, tostring(placeId))
				end
				window:Toast("Copied Place ID: " .. tostring(placeId))
			end)

			if (placeId > 0 or gameId > 0) and resolveExperienceInfo then
				task.spawn(function()
					local realName, creatorName = resolveExperienceInfo(placeId, gameId)
					if GameTitleLbl.Parent then
						if realName and realName ~= "" then
							GameTitleLbl.Text = realName
							if topbarBrandCtrl and topbarBrandCtrl.SetGameTitle then
								topbarBrandCtrl:SetGameTitle(realName)
							end
						end
						if creatorName and creatorName ~= "" then
							cachedCreator = creatorName
							GameMetaLbl.Text = buildMetaText(nil)
						end
					end
				end)
			end

			-- ----------------------------------------------------------------
			-- 2. Static Quick-Status Strip (4 separate NO-HOVER mini cards)
			--    Responsive: 4-across on desktop, 2x2 grid on narrow / mobile
			-- ----------------------------------------------------------------
			local StatsGrid = Creator.New("Frame", {
				Name = "OverviewStatsGrid",
				Size = UDim2.new(1, 0, 0, 68),
				BackgroundTransparency = 1,
				LayoutOrder = 2,
				Parent = ov.TopSlot,
			})

			local statStatus = createStatMiniCard(StatsGrid, "StatCard_Status", "heart-pulse", "STATUS", "Alive", "HP —", 1)
			local statPing = createStatMiniCard(StatsGrid, "StatCard_Ping", "wifi", "PING", "— ms", "Latency", 2)
			local statFps = createStatMiniCard(StatsGrid, "StatCard_FPS", "gauge", "FPS", "—", "Frame rate", 3)
			local statSession = createStatMiniCard(StatsGrid, "StatCard_Session", "clock", "SESSION", "00:00", "Uptime", 4)

			local statCards = { statStatus.Card, statPing.Card, statFps.Card, statSession.Card }
			local statsIsCompact = nil

			local function layoutStatsGrid()
				local w = StatsGrid.AbsoluteSize.X
				local compact = (w > 0 and w < 520)
				if statsIsCompact == compact then
					return
				end
				statsIsCompact = compact

				local gap = 10
				if compact then
					StatsGrid.Size = UDim2.new(1, 0, 0, 68 * 2 + gap)
					for i, c in ipairs(statCards) do
						local col = (i - 1) % 2
						local row = math.floor((i - 1) / 2)
						c.Size = UDim2.new(0.5, -gap / 2, 0, 68)
						c.Position = UDim2.new(col * 0.5, col == 1 and (gap / 2) or 0, 0, row * (68 + gap))
					end
				else
					StatsGrid.Size = UDim2.new(1, 0, 0, 68)
					local perCardGap = (gap * 3) / 4
					for i, c in ipairs(statCards) do
						c.Size = UDim2.new(0.25, -perCardGap, 0, 68)
						c.Position = UDim2.new((i - 1) * 0.25, (i - 1) * (gap / 4), 0, 0)
					end
				end
			end
			layoutStatsGrid()
			Creator.AddSignal(StatsGrid:GetPropertyChangedSignal("AbsoluteSize"), layoutStatsGrid)

			-- ----------------------------------------------------------------
			-- 3. Event-Driven Realtime Updates (ZERO polling!)
			-- ----------------------------------------------------------------
			local function syncPlayerCount(leavingPlayer)
				if GameMetaLbl.Parent then
					GameMetaLbl.Text = buildMetaText(leavingPlayer)
				end
			end
			Creator.AddSignal(Players.PlayerAdded, function()
				syncPlayerCount(nil)
			end)
			Creator.AddSignal(Players.PlayerRemoving, function(leavingPlayer)
				syncPlayerCount(leavingPlayer)
				task.defer(function()
					syncPlayerCount(nil)
				end)
			end)

			local function updateHealthStatus(hp, maxHp)
				if not maxHp or maxHp <= 0 then
					statStatus.Set("Respawning", "No character", COLOR_WARN)
					return
				end
				local cur = math.max(0, math.floor(hp + 0.5))
				local mx = math.max(1, math.floor(maxHp + 0.5))
				local ratio = math.clamp(hp / maxHp, 0, 1)
				local color = (ratio <= 0.25) and COLOR_ERR or ((ratio <= 0.55) and COLOR_WARN or COLOR_OK)
				if hp <= 0 then
					statStatus.Set("Dead", "HP 0 / " .. tostring(mx), COLOR_ERR)
				else
					statStatus.Set("Alive", string.format("HP %d / %d", cur, mx), color)
				end
			end

			local humConns = {}
			local function disconnectHumConns()
				for _, c in ipairs(humConns) do
					if c and c.Disconnect then
						pcall(c.Disconnect, c)
					end
				end
				table.clear(humConns)
			end

			local function bindCharacter(char)
				disconnectHumConns()
				if not char then
					updateHealthStatus(0, 0)
					return
				end
				local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 4)
				if not hum or not StatsGrid.Parent then
					return
				end
				updateHealthStatus(hum.Health, hum.MaxHealth)
				table.insert(humConns, hum.HealthChanged:Connect(function()
					updateHealthStatus(hum.Health, hum.MaxHealth)
				end))
				table.insert(humConns, hum.Died:Connect(function()
					updateHealthStatus(0, hum.MaxHealth)
				end))
			end

			if localPlayer then
				if localPlayer.Character then
					task.spawn(bindCharacter, localPlayer.Character)
				end
				Creator.AddSignal(localPlayer.CharacterAdded, function(char)
					task.spawn(bindCharacter, char)
				end)
				Creator.AddSignal(localPlayer.CharacterRemoving, function()
					disconnectHumConns()
					updateHealthStatus(0, 0)
				end)
			end

			-- ----------------------------------------------------------------
			-- 5. Zero-Waste Realtime Telemetry (RenderStepped auto-disconnects
			--    whenever Overview is hidden or another tab is active!)
			-- ----------------------------------------------------------------
			local fpsConn = nil
			local fpsFrames = 0
			local lastFpsClock = os.clock()
			local lastSecShown = -1

			local function isOverviewActive()
				return window.IsOpen == true and window.ActiveTab == ov and StatsGrid.Parent ~= nil and not window.Destroyed
			end

			local function setFpsListening(on)
				if on then
					if not fpsConn then
						fpsFrames = 0
						lastFpsClock = os.clock()
						fpsConn = RunService.RenderStepped:Connect(function()
							fpsFrames += 1
						end)
					end
				else
					if fpsConn then
						fpsConn:Disconnect()
						fpsConn = nil
					end
				end
			end

			local function tickTelemetry()
				local now = os.clock()

				-- Session (only write when integer second changes)
				local sec = math.floor(now - sessionStart)
				if sec ~= lastSecShown then
					lastSecShown = sec
					statSession.Set(formatDuration(sec), "Uptime", nil)
				end

				-- Ping (diff-checked inside statPing.Set)
				local ping = getPingMs()
				if ping then
					local pColor = (ping <= 80) and COLOR_OK or ((ping <= 150) and COLOR_WARN or COLOR_ERR)
					local pSub = (ping <= 80) and "Excellent" or ((ping <= 150) and "Moderate" or "High")
					statPing.Set(tostring(ping) .. " ms", pSub, pColor)
				else
					statPing.Set("— ms", "Offline", COLOR_WARN)
				end

				-- FPS (only computed from connected RenderStepped window)
				local dt = now - lastFpsClock
				if dt >= 0.45 then
					local fps = math.floor(fpsFrames / dt + 0.5)
					fpsFrames = 0
					lastFpsClock = now
					local fColor = (fps >= 50) and COLOR_OK or ((fps >= 30) and COLOR_WARN or COLOR_ERR)
					local fSub = (fps >= 50) and "Smooth" or ((fps >= 30) and "Stable" or "Low FPS")
					statFps.Set(tostring(fps), fSub, fColor)
				end
			end

			task.spawn(function()
				while StatsGrid.Parent and not window.Destroyed do
					if isOverviewActive() then
						setFpsListening(true)
						tickTelemetry()
						task.wait(0.5)
					else
						setFpsListening(false)
						task.wait(0.35)
					end
				end
				setFpsListening(false)
				disconnectHumConns()
			end)

			syncPlayerCount(nil)

			return {
				SetAnonymous = function() end,
				SyncKeybind = function() end,
				StatsGrid = StatsGrid,
			}
		end

		return OverviewView
	end

	__MODULES["src/components/window/TopbarBrand"] = function()
		-- Animated Topbar Brand: DUCK X shimmer + slow staggered glints + slanted // divider + 2-line status + left-right flowing signal wave

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local RunService = cloneref(game:GetService("RunService"))
		local TextService = cloneref(game:GetService("TextService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local TopbarBrand = {}

		local WHITE = Color3.new(1, 1, 1)
		local BLACK = Color3.new(0, 0, 0)

		local BAR_COUNT = 9
		local WAVE_CYCLE_SEC = 5.4 -- Left -> Right -> Left gentle harmonic signal cycle
		local SHIMMER_CYCLE_SEC = 6.8 -- Slow, unhurried shimmer sweep + calm rest between sweeps

		local function createGlint(parent, pos, maxSize, zIndex)
			local holder = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = pos,
				Size = UDim2.fromOffset(maxSize, maxSize),
				BackgroundTransparency = 1,
				ZIndex = zIndex or 44,
				Parent = parent,
			})

			local scale = Creator.New("UIScale", {
				Scale = 0.25,
				Parent = holder,
			})

			local hBar = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(maxSize, 1.5),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 1,
				Parent = holder,
			}, {
				Creator.Corner(999),
			})

			local vBar = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(1.5, maxSize),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 1,
				Parent = holder,
			}, {
				Creator.Corner(999),
			})

			local core = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(2.5, 2.5),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 1,
				Parent = holder,
			}, {
				Creator.Corner(999),
			})

			local obj = {
				Holder = holder,
				Scale = scale,
				Parts = { hBar, vBar, core },
				LastAlpha = 0,
			}

			function obj:SetColor(color)
				for _, p in ipairs(self.Parts) do
					p.BackgroundColor3 = color
				end
			end

			function obj:SetIntensity(alpha)
				-- Avoid redundant writes when resting invisible
				if alpha <= 0.005 and self.LastAlpha <= 0.005 then
					return
				end
				self.LastAlpha = alpha
				local inv = 1 - math.clamp(alpha, 0, 1)
				hBar.BackgroundTransparency = inv
				vBar.BackgroundTransparency = inv
				core.BackgroundTransparency = inv
				scale.Scale = 0.22 + 0.78 * alpha
				holder.Rotation = -14 + 34 * alpha
			end

			return obj
		end

		local function evalBellWindow(norm, startT, endT)
			if norm < startT or norm > endT then
				return 0
			end
			local u = (norm - startT) / (endT - startT)
			return math.sin(u * math.pi) ^ 1.5
		end

		function TopbarBrand.New(window, topbar, topbarLeft, topbarRight, innerFrame, sidebarToggleBtn, scaler, config)
			config = config or {}

			local customTopSet = config.TopTag ~= nil
			local customBottomSet = config.TopSubtitle ~= nil

			local defaultTopText = customTopSet
				and tostring(config.TopTag):upper()
				or "OVERVIEW"
			local defaultBottomText = customBottomSet
				and tostring(config.TopSubtitle):upper()
				or ((game.PlaceId or 0) > 0 and tostring(window.IslandTitle):upper() or "ROBLOX STUDIO")

			-- Horizontal Brand Strip inside TopbarLeft (no square logo image)
			local BrandGroup = Creator.New("Frame", {
				Name = "DuckXBrandGroup",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 32),
				BackgroundTransparency = 1,
				ClipsDescendants = false,
				LayoutOrder = 2,
				Parent = topbarLeft,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 10),
				}),
			})

			-- 1) Styled DUCK X Text + Slow Metallic Shimmer + Staggered Twinkle Glints
			local BrandTitleWrap = Creator.New("Frame", {
				Name = "BrandTitleWrap",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 26),
				BackgroundTransparency = 1,
				ClipsDescendants = false,
				LayoutOrder = 1,
				Parent = BrandGroup,
			})

			local BrandGradient = Creator.New("UIGradient", {
				Rotation = 14,
				Offset = Vector2.new(-0.85, 0),
			})

			local BrandTitle = Creator.New("TextLabel", {
				Name = "BrandTitle",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				FontFace = Creator.Font("ExtraBold"),
				TextSize = 19,
				Text = tostring(window.Title):upper(),
				TextColor3 = WHITE,
				BackgroundTransparency = 1,
				ZIndex = 42,
				Parent = BrandTitleWrap,
			}, {
				BrandGradient,
			})

			local glintLeft = createGlint(BrandTitleWrap, UDim2.new(0, 1, 0, 5), 9, 44)
			local glintMid = createGlint(BrandTitleWrap, UDim2.new(0.56, 0, 0, 4), 7, 44)
			local glintRight = createGlint(BrandTitleWrap, UDim2.new(1, -1, 1, -5), 9, 44)

			-- 2) Signature Slanted // Divider
			local SlashDivider = Creator.New("Frame", {
				Name = "SlashDivider",
				Size = UDim2.fromOffset(14, 22),
				BackgroundTransparency = 1,
				ClipsDescendants = false,
				LayoutOrder = 2,
				Parent = BrandGroup,
			})

			local Slash1 = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(4, 11),
				Size = UDim2.fromOffset(2.5, 16),
				Rotation = 16,
				BackgroundTransparency = 0.66,
				Parent = SlashDivider,
				ThemeTag = { BackgroundColor3 = "Accent" },
			}, {
				Creator.Corner(999),
			})

			local Slash2 = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(10, 11),
				Size = UDim2.fromOffset(2.5, 16),
				Rotation = 16,
				BackgroundTransparency = 0.26,
				Parent = SlashDivider,
				ThemeTag = { BackgroundColor3 = "Accent" },
			}, {
				Creator.Corner(999),
			})

			-- 3) Two-Line Info Stack beside // (Subtle Active Tab + Muted Gray Game Name)
			local StatusStack = Creator.New("Frame", {
				Name = "StatusStack",
				Size = UDim2.fromOffset(120, 28),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				LayoutOrder = 3,
				Parent = BrandGroup,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 1),
				}),
			})

			local topTagFont = Creator.Font("SemiBold")
			local bottomTitleFont = Creator.Font("Medium")

			local TAB_TEXT_LEFT = 9
			local TAB_BASE_ALPHA = 0.08

			local TabTrackSlot = Creator.New("Frame", {
				Name = "TabTrackSlot",
				Size = UDim2.new(1, 0, 0, 14),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				LayoutOrder = 1,
				Parent = StatusStack,
			})

			local TabDotScale = Creator.New("UIScale", { Scale = 1 })
			local TabDot = Creator.New("Frame", {
				Name = "TabIndicatorDot",
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 0, 0.5, 0),
				Size = UDim2.fromOffset(4, 4),
				BackgroundTransparency = 0.34,
				Parent = TabTrackSlot,
				ThemeTag = { BackgroundColor3 = "Accent" },
			}, {
				Creator.Corner(999),
				TabDotScale,
			})

			local TopStatusTop = Creator.New("TextLabel", {
				Name = "TopStatusTop",
				Position = UDim2.fromOffset(TAB_TEXT_LEFT, 0),
				Size = UDim2.new(1, -TAB_TEXT_LEFT, 1, 0),
				FontFace = topTagFont,
				TextSize = 10.5,
				Text = defaultTopText,
				TextTransparency = TAB_BASE_ALPHA,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = TabTrackSlot,
			})

			local TopStatusGhost = Creator.New("TextLabel", {
				Name = "TopStatusGhost",
				Position = UDim2.fromOffset(TAB_TEXT_LEFT, 0),
				Size = UDim2.new(1, -TAB_TEXT_LEFT, 1, 0),
				FontFace = topTagFont,
				TextSize = 10.5,
				Text = "",
				TextTransparency = 1,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = TabTrackSlot,
			})

			local TabSwitchBar = Creator.New("Frame", {
				Name = "TabSwitchBar",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, TAB_TEXT_LEFT, 1, 0),
				Size = UDim2.fromOffset(0, 1),
				BackgroundTransparency = 1,
				Parent = TabTrackSlot,
				ThemeTag = { BackgroundColor3 = "Accent" },
			}, {
				Creator.Corner(999),
			})

			local TopStatusBottom = Creator.New("TextLabel", {
				Name = "TopStatusBottom",
				Size = UDim2.new(1, 0, 0, 13),
				FontFace = bottomTitleFont,
				TextSize = 10,
				Text = defaultBottomText,
				TextTransparency = 0.24,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 2,
				Parent = StatusStack,
				ThemeTag = { TextColor3 = "TextDim" },
			})

			-- 4) Flowing Left-Right Signal Wave Bars (9 sleek micro bars)
			local SignalWaveWrap = Creator.New("Frame", {
				Name = "SignalWaveBars",
				Size = UDim2.fromOffset(BAR_COUNT * 2 + (BAR_COUNT - 1) * 2 + 4, 18),
				BackgroundTransparency = 1,
				LayoutOrder = 4,
				Parent = BrandGroup,
			}, {
				Creator.Padding(0, 2, 0, 2),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 2),
				}),
			})

			local signalBars = {}
			for i = 1, BAR_COUNT do
				local bar = Creator.New("Frame", {
					Name = "WaveBar" .. tostring(i),
					Size = UDim2.fromOffset(2, 4),
					BackgroundTransparency = 0.45,
					LayoutOrder = i,
					Parent = SignalWaveWrap,
				}, {
					Creator.Corner(999),
				})
				table.insert(signalBars, bar)
			end

			-- 5) Full-width Topbar Bottom Hairline + Flowing Left-Right Signal Ribbon + Soft Aura
			Creator.New("Frame", {
				Name = "TopbarHairline",
				Position = UDim2.fromOffset(0, 61),
				Size = UDim2.new(1, 0, 0, 1),
				ZIndex = 40,
				Parent = innerFrame,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			local RibbonGradient = Creator.New("UIGradient", {
				Offset = Vector2.new(-0.55, 0),
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.32, 1),
					NumberSequenceKeypoint.new(0.42, 0.58),
					NumberSequenceKeypoint.new(0.50, 0.08),
					NumberSequenceKeypoint.new(0.58, 0.58),
					NumberSequenceKeypoint.new(0.68, 1),
					NumberSequenceKeypoint.new(1, 1),
				}),
			})

			local SignalRibbon = Creator.New("Frame", {
				Name = "TopbarSignalRibbon",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromOffset(0, 62),
				Size = UDim2.new(1, 0, 0, 1.5),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 0,
				ZIndex = 41,
				Parent = innerFrame,
			}, {
				RibbonGradient,
			})

			local AuraGradient = Creator.New("UIGradient", {
				Offset = Vector2.new(-0.55, 0),
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 1),
					NumberSequenceKeypoint.new(0.34, 1),
					NumberSequenceKeypoint.new(0.50, 0.89),
					NumberSequenceKeypoint.new(0.66, 1),
					NumberSequenceKeypoint.new(1, 1),
				}),
			})

			local SignalAura = Creator.New("Frame", {
				Name = "TopbarSignalAura",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromOffset(0, 61),
				Size = UDim2.new(1, 0, 0, 6),
				BackgroundColor3 = WHITE,
				BackgroundTransparency = 0,
				ZIndex = 39,
				Parent = innerFrame,
			}, {
				AuraGradient,
			})

			-- Theme Cache Colors for Fast Per-Frame Interpolation
			local cachedAccent = WHITE
			local cachedPeakColor = WHITE
			local cachedIsDark = true

			local function syncTheme(theme)
				theme = theme or Creator.Theme
				if not theme then
					return
				end

				local isDark = theme.IsDark ~= false
				local accent = theme.Accent or Color3.fromHex("#3b82f6")
				cachedIsDark = isDark
				cachedAccent = isDark and accent or accent:Lerp(BLACK, 0.14)
				cachedPeakColor = isDark and accent:Lerp(WHITE, 0.55) or accent:Lerp(BLACK, 0.34)

				-- BrandTitle (DUCK X) Shimmer ColorSequence
				if isDark then
					local baseMetal = Color3.fromHex("#bebeca")
					local shoulder = WHITE:Lerp(accent, 0.28)
					BrandGradient.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0.00, baseMetal),
						ColorSequenceKeypoint.new(0.34, Color3.fromHex("#d4d4df")),
						ColorSequenceKeypoint.new(0.45, shoulder),
						ColorSequenceKeypoint.new(0.50, WHITE),
						ColorSequenceKeypoint.new(0.55, shoulder),
						ColorSequenceKeypoint.new(0.66, Color3.fromHex("#d4d4df")),
						ColorSequenceKeypoint.new(1.00, baseMetal),
					})
					local mutedTab = (theme.TextDim or Color3.fromHex("#a1a1aa")):Lerp(accent, 0.50)
					TopStatusTop.TextColor3 = mutedTab
					TopStatusGhost.TextColor3 = mutedTab
				else
					local darkInk = theme.Text or Color3.fromHex("#18181b")
					local sheenShoulder = darkInk:Lerp(cachedAccent, 0.60)
					BrandGradient.Color = ColorSequence.new({
						ColorSequenceKeypoint.new(0.00, darkInk),
						ColorSequenceKeypoint.new(0.35, darkInk),
						ColorSequenceKeypoint.new(0.45, sheenShoulder),
						ColorSequenceKeypoint.new(0.50, cachedAccent),
						ColorSequenceKeypoint.new(0.55, sheenShoulder),
						ColorSequenceKeypoint.new(0.65, darkInk),
						ColorSequenceKeypoint.new(1.00, darkInk),
					})
					local mutedTab = (theme.TextDim or Color3.fromHex("#52525b")):Lerp(cachedAccent, 0.56)
					TopStatusTop.TextColor3 = mutedTab
					TopStatusGhost.TextColor3 = mutedTab
				end

				-- Glint Accent Colors
				local glintCol = isDark and WHITE:Lerp(accent, 0.25) or cachedAccent
				glintLeft:SetColor(glintCol)
				glintMid:SetColor(glintCol)
				glintRight:SetColor(glintCol)

				-- Ribbon & Aura Signal Gradient Colors
				local beamCore = isDark and accent:Lerp(WHITE, 0.45) or cachedAccent
				RibbonGradient.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0.00, cachedAccent),
					ColorSequenceKeypoint.new(0.42, cachedAccent),
					ColorSequenceKeypoint.new(0.50, beamCore),
					ColorSequenceKeypoint.new(0.58, cachedAccent),
					ColorSequenceKeypoint.new(1.00, cachedAccent),
				})
				AuraGradient.Color = ColorSequence.new(cachedAccent)
			end

			syncTheme(Creator.Theme)
			Creator.OnThemeChange(syncTheme)

			-- Responsive Status Width Guard (prevents ever overlapping TopbarRight buttons)
			local function measureTextWidth(text, fontFace, size)
				local ok, bounds = pcall(function()
					local params = Instance.new("GetTextBoundsParams")
					params.Text = text
					params.Font = fontFace
					params.Size = size
					params.Width = 2000
					return TextService:GetTextBoundsAsync(params)
				end)
				if ok and bounds then
					return bounds.X
				end
				return #text * (size * 0.62)
			end

			local function updateLayout()
				if window.Destroyed then
					return
				end
				local sc = math.max(0.1, window.GetScale and window.GetScale() or 1)
				local invSc = 1 / sc

				local topW = topbar.AbsoluteSize.X * invSc
				if topW <= 0 then
					topW = (window.Frame and (window.Frame.AbsoluteSize.X * invSc)) or (window.LogicalSize and window.LogicalSize.X) or 780
				end
				local rightW = topbarRight.AbsoluteSize.X * invSc
				if rightW <= 0 then
					rightW = 216
				end

				local availLeft = math.max(100, topW - 38 - rightW - 14)
				local sidebarUsed = 0
				if sidebarToggleBtn and sidebarToggleBtn.Visible then
					local sbW = sidebarToggleBtn.AbsoluteSize.X * invSc
					sidebarUsed = (sbW > 0 and sbW or 34) + 10
				end

				local measuredBrand = BrandTitle.AbsoluteSize.X * invSc
				local brandW = math.max(66, measuredBrand > 0 and measuredBrand or BrandTitle.TextBounds.X)
				local waveInnerW = BAR_COUNT * 2 + (BAR_COUNT - 1) * 2 + 4 -- 38px
				local slashAndWaveFixed = 10 + 14 + 10 + 10 + waveInnerW -- 82px

				local remStatus = math.floor(availLeft - sidebarUsed - brandW - slashAndWaveFixed)

				-- On extremely narrow widths, hide StatusStack first while keeping DUCK X // SignalWave intact
				if remStatus < 58 then
					if StatusStack.Visible then
						StatusStack.Visible = false
					end
					local remWithoutStatus = math.floor(availLeft - sidebarUsed - brandW - 20)
					SignalWaveWrap.Visible = remWithoutStatus >= waveInnerW
					SlashDivider.Visible = remWithoutStatus >= 24
					return
				end

				SignalWaveWrap.Visible = true
				SlashDivider.Visible = true
				StatusStack.Visible = true

				local topNatural = measureTextWidth(TopStatusTop.Text, topTagFont, 10.5) + TAB_TEXT_LEFT + 4
				local botNatural = measureTextWidth(TopStatusBottom.Text, bottomTitleFont, 10) + 4
				local desiredW = math.ceil(math.max(topNatural, botNatural))
				local clampedW = math.clamp(desiredW, 58, math.min(280, remStatus))
				StatusStack.Size = UDim2.fromOffset(clampedW, 28)
			end

			Creator.AddSignal(topbar:GetPropertyChangedSignal("AbsoluteSize"), updateLayout)
			Creator.AddSignal(topbarRight:GetPropertyChangedSignal("AbsoluteSize"), updateLayout)
			Creator.AddSignal(BrandTitle:GetPropertyChangedSignal("AbsoluteSize"), updateLayout)
			task.defer(updateLayout)

			-- Animation State Loop (paused automatically when minimized, faded, or Motion Off)
			local animClock = 0
			local isResting = false
			local tabPulseBoost = 0

			local function applyRestingState()
				if isResting then
					return
				end
				isResting = true
				BrandGradient.Offset = Vector2.new(-0.85, 0)
				glintLeft:SetIntensity(0)
				glintMid:SetIntensity(0)
				glintRight:SetIntensity(0)
				Slash1.BackgroundTransparency = 0.66
				Slash2.BackgroundTransparency = 0.26
				for i, bar in ipairs(signalBars) do
					local restingH = 4 + ((i % 2 == 1) and 4 or 2)
					bar.Size = UDim2.fromOffset(2, restingH)
					bar.BackgroundColor3 = cachedAccent
					bar.BackgroundTransparency = 0.35
				end
				SignalRibbon.Visible = false
				SignalAura.Visible = false
			end

			Creator.AddSignal(RunService.Heartbeat, function(dt)
				if window.Destroyed or not window.IsOpen or not window.Frame or not window.Frame.Visible then
					return
				end
				if window._fadeConn ~= nil then
					return
				end

				local mode = Motion.GetMode()
				if mode == "Off" then
					applyRestingState()
					return
				end

				if isResting then
					isResting = false
					SignalRibbon.Visible = true
					SignalAura.Visible = true
				end

				local clampedDt = math.min(dt, 0.05)
				local speedMul = (mode == "Reduce") and 0.45 or 1.0
				animClock += clampedDt * speedMul
				if tabPulseBoost > 0 then
					tabPulseBoost = math.max(0, tabPulseBoost - clampedDt * 2.2)
				end

				-- A) Left-to-Right-to-Left Signal Wave (5.4s harmonic ping-pong)
				local wavePhase = (animClock / WAVE_CYCLE_SEC) * (math.pi * 2)
				local wavePos = 0.5 - 0.5 * math.cos(wavePhase) -- smooth 0..1..0

				-- Signal Ribbon + Soft Aura traveling across bottom Topbar edge
				local ribbonOffX = wavePos * 1.10 - 0.55
				RibbonGradient.Offset = Vector2.new(ribbonOffX, 0)
				AuraGradient.Offset = Vector2.new(ribbonOffX, 0)

				-- Slanted // breathes gently and brightens softly on Tab change
				local slashPulse = 0.5 + 0.5 * math.sin(wavePhase)
				Slash1.BackgroundTransparency = math.clamp(0.70 - 0.14 * (1 - slashPulse) - 0.20 * tabPulseBoost, 0, 1)
				Slash2.BackgroundTransparency = math.clamp(0.24 + 0.14 * (1 - slashPulse) - 0.18 * tabPulseBoost, 0, 1)

				-- 9 Micro Signal Wave Bars driven by traveling Gaussian wave packet
				for i, bar in ipairs(signalBars) do
					local barPos = (i - 1) / (BAR_COUNT - 1)
					local dist = math.abs(barPos - wavePos)
					local packet = math.exp(-(dist * dist) / (2 * 0.17 * 0.17))
					local murmur = 0.10 * (0.5 + 0.5 * math.sin(animClock * 2.1 + i * 0.85))
					local energy = math.clamp(packet + murmur + tabPulseBoost * 0.35, 0, 1)

					local heightPx = math.round(3 + 11 * energy)
					bar.Size = UDim2.fromOffset(2, heightPx)
					bar.BackgroundColor3 = cachedAccent:Lerp(cachedPeakColor, energy * 0.85)
					bar.BackgroundTransparency = 0.68 - 0.60 * energy
				end

				-- B) Slow Bidirectional Shimmer on DUCK X + Staggered Gentle Glints (6.8s cycle with pauses)
				local sNorm = (animClock % SHIMMER_CYCLE_SEC) / SHIMMER_CYCLE_SEC
				local shimmerX
				if sNorm < 0.34 then
					-- Glide Left -> Right (-0.85 .. +0.85)
					local p = 0.5 - 0.5 * math.cos((sNorm / 0.34) * math.pi)
					shimmerX = -0.85 + 1.70 * p
				elseif sNorm < 0.50 then
					-- Calm pause on right
					shimmerX = 0.85
				elseif sNorm < 0.84 then
					-- Glide Right -> Left (+0.85 .. -0.85)
					local p = 0.5 - 0.5 * math.cos(((sNorm - 0.50) / 0.34) * math.pi)
					shimmerX = 0.85 - 1.70 * p
				else
					-- Calm pause on left
					shimmerX = -0.85
				end
				BrandGradient.Offset = Vector2.new(shimmerX, 0)

				-- Gentle staggered glints (never frantic, only 1 subtle twinkle at a time)
				local glintScale = (mode == "Reduce") and 0.45 or 0.92
				glintRight:SetIntensity(evalBellWindow(sNorm, 0.24, 0.44) * glintScale)
				glintMid:SetIntensity(evalBellWindow(sNorm, 0.58, 0.72) * (glintScale * 0.75))
				glintLeft:SetIntensity(evalBellWindow(sNorm, 0.74, 0.94) * glintScale)
			end)

			local tabAnimGen = 0

			local function playTabTransition(newText)
				local oldText = TopStatusTop.Text
				if oldText == newText then
					return
				end
				tabAnimGen += 1
				local gen = tabAnimGen

				TopStatusTop.Text = newText
				updateLayout()

				if Motion.IsOff() or window._fadeConn ~= nil or not window.IsOpen then
					TopStatusTop.Position = UDim2.fromOffset(TAB_TEXT_LEFT, 0)
					TopStatusTop.TextTransparency = TAB_BASE_ALPHA
					TopStatusGhost.TextTransparency = 1
					TabSwitchBar.BackgroundTransparency = 1
					return
				end

				-- Ghost old tab slides up and fades out
				TopStatusGhost.Text = oldText
				TopStatusGhost.Position = UDim2.fromOffset(TAB_TEXT_LEFT, 0)
				TopStatusGhost.TextTransparency = TAB_BASE_ALPHA
				Motion.Play(TopStatusGhost, 0.18, {
					Position = UDim2.fromOffset(TAB_TEXT_LEFT, -12),
					TextTransparency = 1,
				}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "topTabGhost")

				-- New tab glides smoothly up from below
				TopStatusTop.Position = UDim2.fromOffset(TAB_TEXT_LEFT, 11)
				TopStatusTop.TextTransparency = 1
				Motion.Play(TopStatusTop, 0.24, {
					Position = UDim2.fromOffset(TAB_TEXT_LEFT, 0),
					TextTransparency = TAB_BASE_ALPHA,
				}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "topTabIn")

				-- Micro indicator dot spring pop & soft brighten
				TabDot.BackgroundTransparency = 0.05
				TabDotScale.Scale = 0.45
				local popTw = Motion.Play(TabDotScale, 0.16, { Scale = 1.38 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "topTabDot")
				if popTw then
					popTw.Completed:Once(function()
						if TabDotScale and TabDotScale.Parent and tabAnimGen == gen then
							Motion.Play(TabDotScale, 0.18, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "topTabDot")
						end
					end)
				else
					TabDotScale.Scale = 1
				end
				Motion.Play(TabDot, 0.36, { BackgroundTransparency = 0.34 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "topTabDotFade")

				-- Subtle underline accent sweep across tab text, then fades out cleanly
				local lineW = math.max(18, math.ceil(measureTextWidth(newText, topTagFont, 10.5)))
				TabSwitchBar.Size = UDim2.fromOffset(0, 1)
				TabSwitchBar.BackgroundTransparency = 0.38
				Motion.Play(TabSwitchBar, 0.22, { Size = UDim2.fromOffset(lineW, 1) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "topTabSweep")
				Motion.Play(TabSwitchBar, 0.42, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "topTabSweepFade")

				-- Brief gentle boost to // and SignalWave bars
				tabPulseBoost = 1
			end

			local controller = {}

			function controller:SetStatus(topText, bottomText)
				if topText ~= nil then
					customTopSet = true
					playTabTransition(tostring(topText):upper())
				end
				if bottomText ~= nil then
					customBottomSet = true
					TopStatusBottom.Text = tostring(bottomText):upper()
					updateLayout()
				end
			end

			function controller:GetStatus()
				return TopStatusTop.Text, TopStatusBottom.Text
			end

			function controller:SetActiveTab(tabName)
				if not customTopSet and tabName and tabName ~= "" then
					playTabTransition(tostring(tabName):upper())
				end
			end

			function controller:SetGameTitle(placeName)
				if not customBottomSet and placeName and placeName ~= "" then
					local cleaned = tostring(placeName):match("^%s*(.-)%s*$") or tostring(placeName)
					TopStatusBottom.Text = cleaned:upper()
					updateLayout()
				end
			end

			function controller:UpdateLayout()
				updateLayout()
			end

			function controller:SyncTheme(theme)
				syncTheme(theme)
			end

			return controller
		end

		return TopbarBrand
	end

	__MODULES["src/components/Notification"] = function()
		-- Compact Duck X Native Notification System (258px, Max 3 FIFO, 4 Color Modes: red/yellow/green/normal, Icon Tile, Aligned Progress Bar)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local Notification = {}

		local MAX_NOTIFICATIONS = 3

		local TYPE_META = {
			red = { Color = Color3.fromHex("#ef4444"), Icon = "x", Label = "ERROR" },
			danger = { Color = Color3.fromHex("#ef4444"), Icon = "x", Label = "ERROR" },
			error = { Color = Color3.fromHex("#ef4444"), Icon = "x", Label = "ERROR" },

			yellow = { Color = Color3.fromHex("#eab308"), Icon = "alert-triangle", Label = "WARNING" },
			warning = { Color = Color3.fromHex("#eab308"), Icon = "alert-triangle", Label = "WARNING" },
			warn = { Color = Color3.fromHex("#eab308"), Icon = "alert-triangle", Label = "WARNING" },

			green = { Color = Color3.fromHex("#22c55e"), Icon = "check", Label = "SUCCESS" },
			success = { Color = Color3.fromHex("#22c55e"), Icon = "check", Label = "SUCCESS" },

			normal = { Color = nil, Icon = "info", Label = "INFO" },
			info = { Color = nil, Icon = "info", Label = "INFO" },
		}

		local function resolveTypeMeta(ntype, explicitIcon)
			local key = type(ntype) == "string" and ntype:lower() or ""
			local meta = TYPE_META[key]
			local accent = (Creator.Theme and Creator.Theme.Accent) or Color3.fromHex("#3b82f6")
			if meta then
				return {
					Color = meta.Color or accent,
					Icon = (type(explicitIcon) == "string" and explicitIcon ~= "") and explicitIcon or meta.Icon,
					Label = meta.Label,
				}
			end
			return {
				Color = accent,
				Icon = (type(explicitIcon) == "string" and explicitIcon ~= "") and explicitIcon or "info",
				Label = nil,
			}
		end

		function Notification.New(screenRoot, _windowFrame, customLogo)
			local self = {
				Enabled = true,
				_stackCount = 0,
				_activeCards = {},
			}

			function self:BindIsland(_islandObj) end
			function self:HideTop() end

			-- Compact Bottom-Right Stack (258px wide)
			local StackHolder = Creator.New("Frame", {
				Name = "NotificationStack",
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -14, 1, -14),
				Size = UDim2.new(0, 258, 1, -28),
				BackgroundTransparency = 1,
				ZIndex = 95,
				Parent = screenRoot,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					VerticalAlignment = Enum.VerticalAlignment.Bottom,
					HorizontalAlignment = Enum.HorizontalAlignment.Right,
					Padding = UDim.new(0, 7),
				}),
			})

			self.StackScale = Creator.New("UIScale", { Scale = 1, Parent = StackHolder })

			local function removeFromQueue(entry)
				for i, item in ipairs(self._activeCards) do
					if item == entry then
						table.remove(self._activeCards, i)
						break
					end
				end
			end

			function self:Toast(message, duration, iconName)
				if not self.Enabled or message == nil or message == "" then
					return { Close = function() end }
				end
				return self:Notify({
					Title = tostring(message),
					Icon = iconName or "check",
					Duration = duration or 2.2,
				})
			end

			function self:Notify(config)
				if not self.Enabled then
					return { Close = function() end }
				end
				config = config or {}

				local titleText = tostring(config.Title or "Duck X")
				local descText = tostring(config.Desc or config.Description or config.Content or config.Text or "")
				local duration = config.Duration
				if duration == false then
					duration = 0
				elseif type(duration) ~= "number" then
					duration = 3.5
				end

				local meta = resolveTypeMeta(config.Type, config.Icon)
				local statusColor = meta.Color
				local isNormalMode = (type(config.Type) ~= "string" or config.Type == "" or config.Type:lower() == "normal" or config.Type:lower() == "info")
				local buttons = config.Buttons or config.Actions

				-- Enforce max 3 active notifications (FIFO eviction)
				while #self._activeCards >= MAX_NOTIFICATIONS do
					local oldest = table.remove(self._activeCards, 1)
					if oldest and oldest.Evict then
						oldest.Evict()
					end
				end

				self._stackCount += 1
				local layoutOrder = self._stackCount

				local closed = false
				local Card
				local CardWrap
				local entry = {}

				local function removeCard(instant)
					if closed then
						return
					end
					closed = true
					removeFromQueue(entry)
					if not CardWrap or not CardWrap.Parent then
						return
					end
					if instant or Motion.IsOff() then
						CardWrap:Destroy()
						return
					end
					local tw = Motion.Play(Card, 0.16, {
						Position = UDim2.fromOffset(18, 0),
						BackgroundTransparency = 1,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.In, "notifyOut")
					if tw then
						tw.Completed:Once(function()
							if CardWrap then
								CardWrap:Destroy()
							end
						end)
					else
						CardWrap:Destroy()
					end
				end

				entry.Evict = function()
					removeCard(true)
				end

				local baseBg = (Creator.Theme and Creator.Theme.PopoverBg) or Color3.fromHex("#131317")
				local softBg = statusColor:Lerp(baseBg, (Creator.Theme and Creator.Theme.IsDark == false) and 0.88 or 0.84)

				-- Left Visual: Frameless iOS-style Icon (no background, no border) colored by mode
				local badgeNode = Creator.New("Frame", {
					Size = UDim2.fromOffset(22, 22),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					ZIndex = 96,
				}, {
					Creator.Icon(meta.Icon, 18, isNormalMode and "Text" or nil, {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						ImageColor3 = isNormalMode and nil or statusColor,
						ZIndex = 97,
					}),
				})

				local CloseBtn = Creator.New("TextButton", {
					Size = UDim2.fromOffset(16, 16),
					BackgroundTransparency = 1,
					Text = "",
					LayoutOrder = 2,
					ZIndex = 98,
					ThemeTag = { BackgroundColor3 = "ControlHover" },
				}, {
					Creator.Corner(999),
					Creator.Icon("x", 10, "TextFaint", {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						ZIndex = 99,
					}),
				})
				CloseBtn.MouseEnter:Connect(function()
					CloseBtn.BackgroundTransparency = 0
				end)
				CloseBtn.MouseLeave:Connect(function()
					CloseBtn.BackgroundTransparency = 1
				end)
				CloseBtn.Activated:Connect(function()
					removeCard(false)
				end)

				local RightMeta = Creator.New("Frame", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.fromScale(1, 0.5),
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 16),
					BackgroundTransparency = 1,
					ZIndex = 97,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 4),
					}),
					Creator.New("TextLabel", {
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromOffset(0, 14),
						FontFace = Creator.Font("Regular"),
						TextSize = 10.5,
						Text = "now",
						LayoutOrder = 1,
						ZIndex = 97,
						ThemeTag = { TextColor3 = "TextFaint" },
					}),
					CloseBtn,
				})

				local TitleLabel = Creator.New("TextLabel", {
					Size = UDim2.new(1, -46, 1, 0),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 13,
					Text = titleText,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 96,
					ThemeTag = { TextColor3 = "Text" },
				})

				local HeaderRow = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 18),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					ZIndex = 96,
				}, {
					TitleLabel,
					RightMeta,
				})

				local TextCol = Creator.New("Frame", {
					Size = UDim2.new(1, -32, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 2,
					ZIndex = 96,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 2),
					}),
					HeaderRow,
					descText ~= "" and Creator.New("TextLabel", {
						Size = UDim2.fromScale(1, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						FontFace = Creator.Font("Regular"),
						TextSize = 12,
						LineHeight = 1.25,
						Text = descText,
						TextWrapped = true,
						TextXAlignment = Enum.TextXAlignment.Left,
						LayoutOrder = 2,
						ZIndex = 96,
						ThemeTag = { TextColor3 = "TextDim" },
					}) or nil,
				})

				local TopRow = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					ZIndex = 96,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 10),
					}),
					badgeNode,
					TextCol,
				})

				-- Optional Compact Action Row
				local ActionsRow = nil
				if type(buttons) == "table" and #buttons > 0 then
					ActionsRow = Creator.New("Frame", {
						Size = UDim2.new(1, 0, 0, 24),
						BackgroundTransparency = 1,
						LayoutOrder = 2,
						ZIndex = 97,
					}, {
						Creator.New("UIListLayout", {
							FillDirection = Enum.FillDirection.Horizontal,
							VerticalAlignment = Enum.VerticalAlignment.Center,
							Padding = UDim.new(0, 6),
						}),
					})

					local count = #buttons
					local gap = 6
					local offset = (gap * (count - 1)) / count
					for idx, bCfg in ipairs(buttons) do
						local isPrimary = (bCfg.Variant == "Primary") or (bCfg.Variant == nil and idx == count)
						local bBtn = Creator.New("TextButton", {
							Size = UDim2.new(1 / count, -offset, 1, 0),
							LayoutOrder = idx,
							ZIndex = 98,
							Parent = ActionsRow,
							ThemeTag = { BackgroundColor3 = isPrimary and "PrimaryBg" or "ButtonBg" },
						}, {
							Creator.Corner(7),
							not isPrimary and Creator.Stroke("ButtonBorder", "ButtonBorderTransparency", 1) or nil,
							Creator.New("TextLabel", {
								Size = UDim2.fromScale(1, 1),
								FontFace = Creator.Font("SemiBold"),
								TextSize = 11,
								Text = tostring(bCfg.Title or bCfg.Label or "OK"),
								ZIndex = 99,
								ThemeTag = { TextColor3 = isPrimary and "PrimaryText" or "ButtonText" },
							}),
						})
						bBtn.Activated:Connect(function()
							if bCfg.Callback then
								Creator.SafeCallback(bCfg.Callback)
							end
							removeCard(false)
						end)
					end
				end

				local ProgressTrack = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 2.5),
					LayoutOrder = 3,
					Visible = duration > 0,
					ZIndex = 96,
					ThemeTag = {
						BackgroundColor3 = "Divider",
						BackgroundTransparency = "DividerTransparency",
					},
				}, {
					Creator.Corner(999),
				})

				local ProgressFill = Creator.New("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = statusColor,
					ZIndex = 97,
					Parent = ProgressTrack,
				}, {
					Creator.Corner(999),
				})

				local Body = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					ZIndex = 96,
				}, {
					Creator.Padding(10, 13, 9, 13),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 7),
					}),
					TopRow,
					ActionsRow,
					ProgressTrack,
				})

				local CardStroke = Creator.Stroke("CardBorder", "CardBorderTransparency", 1)

				CardWrap = Creator.New("Frame", {
					Name = "DuckXNotif_" .. tostring(layoutOrder),
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = layoutOrder,
					Parent = StackHolder,
				})

				Card = Creator.New("TextButton", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					Position = Motion.IsOff() and UDim2.fromOffset(0, 0) or UDim2.fromOffset(20, 0),
					ClipsDescendants = true,
					Text = "",
					Parent = CardWrap,
					BackgroundTransparency = Motion.IsOff() and 0 or 1,
					ZIndex = 95,
					ThemeTag = { BackgroundColor3 = "PopoverBg" },
				}, {
					Creator.Corner(16),
					CardStroke,
					Body,
				})

				table.insert(self._activeCards, entry)

				Card.MouseEnter:Connect(function()
					Creator.SetThemeTag(CardStroke, { Transparency = "CardBorderHoverTransparency" }, true)
				end)
				Card.MouseLeave:Connect(function()
					Creator.SetThemeTag(CardStroke, { Transparency = "CardBorderTransparency" }, true)
				end)
				Card.Activated:Connect(function()
					removeCard(false)
				end)

				if not Motion.IsOff() then
					Motion.Play(Card, 0.22, { Position = UDim2.fromOffset(0, 0), BackgroundTransparency = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "notifySlide")
					if duration > 0 then
						Motion.Play(ProgressFill, duration, { Size = UDim2.fromScale(0, 1) }, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, "notifyTimer")
					end
				end

				if duration > 0 then
					task.delay(duration, function()
						removeCard(false)
					end)
				end

				return {
					Close = function()
						removeCard(false)
					end,
				}
			end

			return self
		end

		return Notification
	end

	__MODULES["src/components/window/init"] = function()
		-- Main Sodium Window Chrome (Topbar, TabRail, TabPages, Statusbar, Resize, Fullscreen, Dynamic Island)

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local Players = cloneref(game:GetService("Players"))
		local UserInputService = cloneref(game:GetService("UserInputService"))
		local MarketplaceService = cloneref(game:GetService("MarketplaceService"))
		local AssetService = cloneref(game:GetService("AssetService"))
		local HttpService = cloneref(game:GetService("HttpService"))
		local RunService = cloneref(game:GetService("RunService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local Themes = __REQ("src/themes/init")
		local Icons = __REQ("src/modules/Icons")

		local ConfigManager = __REQ("src/config/init")
		local ConfigUI = __REQ("src/config/ConfigUI")
		local OverlayLayer = __REQ("src/components/ui/OverlayLayer")
		local DynamicIsland = __REQ("src/components/window/DynamicIsland")
		local SettingsPopover = __REQ("src/components/window/SettingsPopover")
		local CommandPalette = __REQ("src/components/search/CommandPalette")
		local TabRail = __REQ("src/components/window/TabRail")
		local TabPage = __REQ("src/components/window/TabPage")
		local Dialog = __REQ("src/components/window/Dialog")
		local KeySystem = __REQ("src/components/window/KeySystem")
		local OverviewView = __REQ("src/components/window/OverviewView")
		local TopbarBrand = __REQ("src/components/window/TopbarBrand")

		local WindowInit = {}

		local function formatKeyCode(kc)
			if not kc then
				return "None"
			end
			if kc == Enum.KeyCode.RightControl then
				return "Right Ctrl"
			elseif kc == Enum.KeyCode.LeftControl then
				return "Left Ctrl"
			elseif kc == Enum.KeyCode.RightShift then
				return "Right Shift"
			elseif kc == Enum.KeyCode.LeftShift then
				return "Left Shift"
			elseif kc == Enum.KeyCode.RightAlt then
				return "Right Alt"
			elseif kc == Enum.KeyCode.LeftAlt then
				return "Left Alt"
			elseif kc == Enum.KeyCode.Escape then
				return "Esc"
			elseif kc == Enum.KeyCode.Return then
				return "Enter"
			end
			return kc.Name
		end

		local function fetchUrlText(url)
			local ok, body = pcall(function()
				return game:HttpGet(url)
			end)
			if ok and type(body) == "string" and #body > 0 then
				return body
			end
			local reqFn = request or http_request or (syn and syn.request) or (http and http.request)
			if type(reqFn) == "function" then
				local rOk, res = pcall(reqFn, { Url = url, Method = "GET" })
				if rOk and type(res) == "table" and type(res.Body) == "string" and #res.Body > 0 then
					return res.Body
				end
			end
			return nil
		end

		local function resolveExperienceInfo(placeId, gameId)
			local realName = nil
			local creatorName = nil
			local rootPlaceId = placeId

			-- 1. Roblox Universe API gives the true main Experience name (never sub-place "Game-0")
			if gameId and gameId > 0 then
				local raw = fetchUrlText("https://games.roblox.com/v1/games?universeIds=" .. tostring(gameId))
				if raw then
					local jOk, decoded = pcall(function()
						return HttpService:JSONDecode(raw)
					end)
					local item = jOk and decoded and type(decoded.data) == "table" and decoded.data[1]
					if type(item) == "table" then
						if type(item.name) == "string" and item.name ~= "" then
							realName = item.name
						end
						if tonumber(item.rootPlaceId) and tonumber(item.rootPlaceId) > 0 then
							rootPlaceId = tonumber(item.rootPlaceId)
						end
						if type(item.creator) == "table" and type(item.creator.name) == "string" and item.creator.name ~= "" then
							creatorName = item.creator.name
						end
					end
				end

				-- 2. Fallback inside sandboxed/offline Roblox Studio: AssetService root place
				if not realName or realName == "" then
					pcall(function()
						local pages = AssetService:GetGamePlacesAsync()
						local firstPage = pages and pages:GetCurrentPage()
						local firstPlace = firstPage and firstPage[1]
						if firstPlace then
							if type(firstPlace.Name) == "string" and firstPlace.Name ~= "" then
								realName = firstPlace.Name
							end
							if tonumber(firstPlace.PlaceId) and tonumber(firstPlace.PlaceId) > 0 then
								rootPlaceId = tonumber(firstPlace.PlaceId)
							end
						end
					end)
				end
			end

			-- 3. Fallback / Creator lookup via MarketplaceService on rootPlaceId (or placeId)
			local targetId = (rootPlaceId and rootPlaceId > 0) and rootPlaceId or placeId
			if targetId and targetId > 0 and (not realName or realName == "" or not creatorName) then
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(targetId)
				end)
				if ok and type(info) == "table" then
					if (not realName or realName == "") and type(info.Name) == "string" and info.Name ~= "" then
						realName = info.Name
					end
					if (not creatorName or creatorName == "") and type(info.Creator) == "table" and type(info.Creator.Name) == "string" then
						creatorName = info.Creator.Name
					end
				end
			end

			return realName, creatorName, rootPlaceId
		end

		function WindowInit.New(sodiumUI, screenGui, scaler, notifier, elementsLoader, config)
			config = config or {}

			local localPlayer = Players.LocalPlayer
			local defaultUser = localPlayer and (localPlayer.DisplayName or localPlayer.Name) or "Duck X User"
			local defaultHandle = localPlayer and ("@" .. localPlayer.Name) or "@duckx"
			local customUser = config.User and config.User.Name
			local customHandle = config.User and config.User.Handle
			local initialAnon
			if config.Anonymous ~= nil then
				initialAnon = config.Anonymous == true
			elseif config.HideUsers ~= nil then
				initialAnon = config.HideUsers == true
			else
				initialAnon = true
			end

			local initThemeName = config.Theme or "Dark"
			local initDef = Themes.Definitions[initThemeName]
			local initAccentArg = config.Accent
			if initAccentArg == nil and not (initDef and initDef._hasCustomAccent) then
				initAccentArg = "Purple"
			end

			local window = {
				Title = config.Title or "DUCK X",
				IslandTitle = config.IslandTitle or "Duck X Hub",
				Badge = config.Badge ~= nil and config.Badge or "v.1.0",
				Author = config.Author or "Duck X",
				Folder = config.Folder or "DuckX_Hub",
				ThemeName = initThemeName,
				AccentName = config.Accent or "Purple",
				_namedAccent = config.Accent or "Purple",
				ToggleKey = config.ToggleKey or Enum.KeyCode.RightControl,
				Resizable = config.Resizable ~= false,
				Anonymous = initialAnon,
				HideUsers = initialAnon,
				UserName = customUser or defaultUser,
				UserHandle = customHandle or defaultHandle,
				LogicalSize = config.Size or Vector2.new(780, 520),
				CustomResized = false,

				IsOpen = true,
				IsFullscreen = false,
				IsSingleColumn = false,
				Destroyed = false,
				Tabs = {},
				ActiveTab = nil,
				ElementsLoader = elementsLoader,
				AllElements = {},
				Scaler = scaler,
				Notifier = notifier,
				_savedRect = nil,
				_targetWindowW = nil,
			}

			-- Apply initial Theme + Accent
			local initActiveTheme = Themes.BuildActive(window.ThemeName, initAccentArg)
			window.AccentName = initActiveTheme.AccentName
			Creator.SetTheme(initActiveTheme, false)
			if config.Motion then
				Motion.SetMode(config.Motion)
			end

			-- Main Window Container (Frame keeps native GPU font sharpness; Close/Open uses simultaneous fade snapshot)
			local WindowStroke = Creator.Stroke("WindowBorder", "WindowBorderTransparency", 1)
			local WindowFrame = Creator.New("Frame", {
				Name = "DuckXWindow",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(window.LogicalSize.X, window.LogicalSize.Y),
				ClipsDescendants = false,
				ZIndex = 20,
				Parent = screenGui,
				ThemeTag = { BackgroundColor3 = "WindowBg" },
			}, {
				Creator.Corner(20),
				WindowStroke,
			})

			local WindowScale = Creator.New("UIScale", {
				Scale = scaler.Scale,
				Parent = WindowFrame,
			})

			-- Inner clip container so corner radius cleanly clips statusbar/overlay without clipping outer resize grip
			local InnerFrame = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				Parent = WindowFrame,
			}, {
				Creator.Corner(20),
			})

			local function getWindowScale()
				return WindowScale.Scale
			end

			window.Frame = WindowFrame
			window.WindowScale = WindowScale
			window.GetScale = getWindowScale

			-- ConfigManager + OverlayLayer + CommandPalette + DynamicIsland
			window.ConfigManager = ConfigManager.New(window, window.Folder)
			window.CurrentConfig = window.ConfigManager:CreateConfig(config.ConfigName or window.ConfigManager:GetSelectedConfigName())
			window.Overlay = OverlayLayer.New(InnerFrame, getWindowScale)
			window.Palette = CommandPalette.New(window, InnerFrame)

			-- Bind Notification Stack on screenGui
			local winNotifier = notifier or __REQ("src/components/Notification").New(screenGui, InnerFrame, config.Logo)
			window.Notifier = winNotifier
			winNotifier._baseScale = scaler.Scale
			if winNotifier.StackScale then
				winNotifier.StackScale.Scale = scaler.Scale
			end

			local Island = DynamicIsland.New(screenGui, {
				Title = window.IslandTitle,
				Subtitle = "Tap to open · " .. formatKeyCode(window.ToggleKey),
				Icon = config.Icon,
				Logo = config.Logo,
				OnToggleAnonymous = function()
					window:SetAnonymous(not window:IsAnonymous())
					return window:IsAnonymous()
				end,
				OnToggleTheme = function()
					local nextTheme = window.ThemeName == "Dark" and "Light" or "Dark"
					window:SetTheme(nextTheme)
					return nextTheme
				end,
				OnDestroy = function()
					window:Destroy()
				end,
			}, function()
				window:Open()
			end)
			window.Island = Island
			Island:SetBaseScale(scaler.Scale)
			Island:SyncControlStates(window.Anonymous, window.ThemeName)
			if winNotifier.BindIsland then
				winNotifier:BindIsland(Island)
			end

			-- ---------------- Topbar (62px) ----------------
			local Topbar = Creator.New("Frame", {
				Name = "Topbar",
				Size = UDim2.new(1, 0, 0, 62),
				BackgroundTransparency = 1,
				ZIndex = 40,
				Parent = InnerFrame,
			}, {
				Creator.Padding(0, 18, 0, 20),
			})

			local SidebarToggleIcon = Creator.Icon("chevron-left", 15, "TextDim", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
			})
			local SidebarToggleBtn = Creator.New("TextButton", {
				Size = UDim2.fromOffset(34, 34),
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(10),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				SidebarToggleIcon,
			})
			local sbStroke = SidebarToggleBtn:FindFirstChildOfClass("UIStroke")
			sbStroke.Enabled = false
			Creator.BindHoverScale(SidebarToggleBtn, SidebarToggleIcon, 1.08, 0.90)
			SidebarToggleBtn.MouseEnter:Connect(function()
				Motion.Play(SidebarToggleBtn, 0.15, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				sbStroke.Enabled = true
			end)
			SidebarToggleBtn.MouseLeave:Connect(function()
				Motion.Play(SidebarToggleBtn, 0.15, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
				sbStroke.Enabled = false
			end)

			local TopbarLeft = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 36),
				BackgroundTransparency = 1,
				Parent = Topbar,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 10),
				}),
				SidebarToggleBtn,
			})

			local TopbarRight = Creator.New("Frame", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 36),
				BackgroundTransparency = 1,
				Parent = Topbar,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 8),
				}),
			})

			local function makeIconBtn(iconName, solid, order, isDanger)
				local ic = Creator.Icon(iconName, 16, solid and "Text" or "TextDim", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
				})
				local stroke = Creator.Stroke(
					isDanger and "DangerBorder" or "ControlBorder",
					isDanger and "DangerBorderTransparency" or "ControlBorderTransparency",
					1
				)
				stroke.Enabled = solid
				local btnSize = Creator.IsTouchOnly() and 36 or (solid and 34 or 30)
				local btn = Creator.New("TextButton", {
					Size = UDim2.fromOffset(btnSize, btnSize),
					BackgroundTransparency = solid and 0 or 1,
					LayoutOrder = order,
					Parent = TopbarRight,
					ThemeTag = { BackgroundColor3 = isDanger and "DangerBg" or "ControlBg" },
				}, {
					Creator.Corner(solid and 10 or 9),
					stroke,
					ic,
				})
				Creator.BindHoverScale(btn, solid and ic or btn, solid and 1.08 or 1.0, 0.90)
				btn.MouseEnter:Connect(function()
					if Creator.IsTouchOnly() then
						return
					end
					Motion.Play(btn, 0.15, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
					stroke.Enabled = true
					Creator.SetThemeTag(ic, { ImageColor3 = isDanger and "DangerText" or "Text" }, true)
				end)
				btn.MouseLeave:Connect(function()
					if Creator.IsTouchOnly() then
						return
					end
					Motion.Play(btn, 0.15, { BackgroundTransparency = solid and 0 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
					stroke.Enabled = solid
					Creator.SetThemeTag(ic, { ImageColor3 = solid and "Text" or "TextDim" }, true)
				end)
				return btn, ic
			end

			local SearchBtn = makeIconBtn("search", false, 1, false)
			SearchBtn.Size = UDim2.fromOffset(34, 34)
			local GearBtn, GearIcon = makeIconBtn("settings", true, 2, false)

			-- Traffic separator
			Creator.New("Frame", {
				Size = UDim2.fromOffset(1, 18),
				LayoutOrder = 3,
				Parent = TopbarRight,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})

			local LessBtn = makeIconBtn("eye-off", false, 4, false)
			local FullscreenBtn, FullscreenIcon = makeIconBtn("maximize-2", false, 5, false)
			local CloseBtn = makeIconBtn("x", false, 6, true)

			local TagsWrap = Creator.New("Frame", {
				Name = "TopbarTags",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 28),
				BackgroundTransparency = 1,
				Visible = false,
				LayoutOrder = -10,
				Parent = TopbarRight,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 6),
				}),
			})

			local TopbarBrandCtrl = TopbarBrand.New(window, Topbar, TopbarLeft, TopbarRight, InnerFrame, SidebarToggleBtn, scaler, config)
			window.TopbarBrand = TopbarBrandCtrl

			function window:SetTopStatus(topText, bottomText)
				TopbarBrandCtrl:SetStatus(topText, bottomText)
			end

			function window:GetTopStatus()
				return TopbarBrandCtrl:GetStatus()
			end

			local tagCount = 0
			local function parseTagColor(col, theme)
				if typeof(col) == "Color3" then
					return col
				elseif type(col) == "string" then
					local ok, parsed = pcall(Color3.fromHex, col)
					if ok and parsed then
						return parsed
					end
				end
				return (theme and theme.Accent) or Color3.fromHex("#3b82f6")
			end

			function window:Tag(tagCfg)
				tagCfg = tagCfg or {}
				tagCount += 1
				local tagTitle = tostring(tagCfg.Title or tagCfg.Label or tagCfg.Text or "Tag")
				local tagIconName = tagCfg.Icon or tagCfg.icon
				local customColor = tagCfg.Color or tagCfg.color
				local radiusVal = tagCfg.Radius ~= nil and math.clamp(tonumber(tagCfg.Radius) or 0, 0, 16) or 999
				local showBorder = tagCfg.Border ~= false

				local TagCorner = Creator.Corner(radiusVal)
				local TagStroke = showBorder and Creator.New("UIStroke", {
					ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
					Thickness = 1,
					Transparency = 0.55,
				}) or nil

				local TagIcon = tagIconName and Creator.Icon(tagIconName, 12, nil, { LayoutOrder = 1 }) or nil
				local TagLabel = Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 11,
					Text = tagTitle,
					LayoutOrder = 2,
				})

				local TagFrame = Creator.New("Frame", {
					Name = "WindowTag_" .. tostring(tagCount),
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 24),
					LayoutOrder = tagCount,
					Parent = TagsWrap,
				}, {
					TagCorner,
					TagStroke,
					Creator.Padding(0, 8, 0, 8),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 5),
					}),
					TagIcon,
					TagLabel,
				})

				local function syncTagVisual(theme)
					theme = theme or Creator.Theme
					if not TagFrame.Parent or not theme then
						return
					end
					local isDark = theme.IsDark ~= false
					local c = parseTagColor(customColor, theme)
					local fgColor = isDark and c:Lerp(Color3.new(1, 1, 1), 0.28) or c:Lerp(Color3.new(0, 0, 0), 0.36)
					local bgColor = (theme.WindowBg or Color3.new(0, 0, 0)):Lerp(c, isDark and 0.16 or 0.12)
					TagFrame.BackgroundColor3 = bgColor
					TagLabel.TextColor3 = fgColor
					if TagIcon then
						TagIcon.ImageColor3 = fgColor
					end
					if TagStroke then
						TagStroke.Color = fgColor
						TagStroke.Transparency = isDark and 0.55 or 0.42
					end
				end

				syncTagVisual(Creator.Theme)
				Creator.OnThemeChange(syncTagVisual)

				TagsWrap.Visible = true
				TopbarBrandCtrl:UpdateLayout()

				local tagObj = {
					Frame = TagFrame,
					Title = tagTitle,
				}

				function tagObj:SetTitle(newTitle)
					self.Title = tostring(newTitle or "")
					TagLabel.Text = self.Title
					TopbarBrandCtrl:UpdateLayout()
				end
				tagObj.SetText = tagObj.SetTitle

				function tagObj:SetColor(newColor)
					customColor = newColor
					syncTagVisual(Creator.Theme)
				end

				function tagObj:SetIcon(newIcon)
					if TagIcon and newIcon and newIcon ~= "" then
						Icons.Apply(TagIcon, newIcon)
						TagIcon.Visible = true
					elseif TagIcon then
						TagIcon.Visible = false
					end
					TopbarBrandCtrl:UpdateLayout()
				end

				function tagObj:SetRadius(r)
					local rv = math.clamp(tonumber(r) or 0, 0, 16)
					TagCorner.CornerRadius = UDim.new(0, rv)
				end

				function tagObj:Destroy()
					if TagFrame and TagFrame.Parent then
						TagFrame:Destroy()
					end
					local remaining = 0
					for _, ch in ipairs(TagsWrap:GetChildren()) do
						if ch:IsA("Frame") then
							remaining += 1
						end
					end
					TagsWrap.Visible = remaining > 0
					TopbarBrandCtrl:UpdateLayout()
				end
				tagObj.Remove = tagObj.Destroy

				return tagObj
			end

			local SettingsMenu = SettingsPopover.New(window, GearBtn, window.Overlay)

			-- ---------------- Body (TabRail + ContentHost) ----------------
			local Body = Creator.New("Frame", {
				Name = "Body",
				Position = UDim2.fromOffset(0, 62),
				Size = UDim2.new(1, 0, 1, -108),
				BackgroundTransparency = 1,
				Parent = InnerFrame,
			}, {
				Creator.Padding(4, 18, 14, 18),
			})

			local Rail = TabRail.New(window, Body)
			window.TabRail = Rail

			local ContentHost = Creator.New("Frame", {
				Name = "ContentHost",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(1, -(196 + 14), 1, 0),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				Parent = Body,
			})
			window.ContentHost = ContentHost

			window.PageVeil = Creator.New("Frame", {
				Name = "PageVeil",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
				Active = false,
				ZIndex = 20,
				Parent = ContentHost,
				ThemeTag = { BackgroundColor3 = "WindowBg" },
			})

			local function syncContentWidth(collapsed, animate)
				local railW = collapsed and 56 or 196
				local target = UDim2.new(1, -(railW + 14), 1, 0)
				if animate then
					local tw = Motion.Play(ContentHost, 0.24, { Size = target }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "contentW")
					if tw then
						tw.Completed:Once(function()
							if not window.Destroyed then
								window:UpdateColumnMode()
							end
						end)
					end
				else
					Motion.Cancel(ContentHost, "contentW")
					ContentHost.Size = target
				end
			end

			function window:OnRailCollapseChanged(collapsed)
				Icons.Apply(SidebarToggleIcon, collapsed and "chevron-right" or "chevron-left")
				syncContentWidth(collapsed, not scaler.IsCompact)
				window:UpdateColumnMode(collapsed)
			end

			SidebarToggleBtn.Activated:Connect(function()
				Rail:Toggle()
			end)

			-- ---------------- Statusbar (46px) ----------------
			Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 0, 1, -46),
				Size = UDim2.new(1, 0, 0, 1),
				Parent = InnerFrame,
				ThemeTag = {
					BackgroundColor3 = "StatusbarBorder",
					BackgroundTransparency = "StatusbarBorderTransparency",
				},
			})

			local Statusbar = Creator.New("Frame", {
				Name = "Statusbar",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 46),
				BackgroundTransparency = 1,
				ZIndex = 30,
				Parent = InnerFrame,
			}, {
				Creator.Padding(0, 18, 0, 20),
			})

			local AvatarInitial = Creator.New("TextLabel", {
				Size = UDim2.fromScale(1, 1),
				FontFace = Creator.Font("Bold"),
				TextSize = 11,
				Text = string.sub(window.UserName, 1, 1):upper(),
				ThemeTag = { TextColor3 = "White" },
			})

			local AnonymousIcon = Creator.Icon("eye-off", 14, "White", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Visible = false,
			})

			local AvatarImage = Creator.New("ImageLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Visible = false,
			}, { Creator.Corner(999) })

			local AvatarCircle = Creator.New("Frame", {
				Size = UDim2.fromOffset(26, 26),
				LayoutOrder = 1,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(999),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.New("UIGradient", {
					Rotation = 45,
					Color = ColorSequence.new(Color3.fromHex("#8b5cf6"), Color3.fromHex("#3b82f6")),
				}),
				AvatarInitial,
				AvatarImage,
				AnonymousIcon,
			})

			local hasAvatar = false
			if localPlayer and (not config.User or config.User.Avatar ~= false) then
				hasAvatar = true
				AvatarImage.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", localPlayer.UserId)
				task.spawn(function()
					local ok, thumb = pcall(function()
						return Players:GetUserThumbnailAsync(
							localPlayer.UserId,
							Enum.ThumbnailType.HeadShot,
							Enum.ThumbnailSize.Size100x100
						)
					end)
					if ok and thumb and thumb ~= "" and AvatarImage.Parent then
						AvatarImage.Image = thumb
					end
				end)
			end

			local UserNameLabel = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 18),
				FontFace = Creator.Font("SemiBold"),
				TextSize = 12,
				Text = window.UserName,
				LayoutOrder = 2,
				ThemeTag = { TextColor3 = "Text" },
			})

			local UserHandleLabel = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 18),
				FontFace = Creator.Font("Regular"),
				TextSize = 11,
				Text = window.UserHandle,
				LayoutOrder = 3,
				ThemeTag = { TextColor3 = "TextFaint" },
			})

			local UserWrap = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 28),
				BackgroundTransparency = 1,
				Parent = Statusbar,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 8),
				}),
				AvatarCircle,
				UserNameLabel,
				UserHandleLabel,
			})

			local MadeLabel = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 18),
				RichText = true,
				FontFace = Creator.Font("Regular"),
				TextSize = 11.5,
				Text = "",
				LayoutOrder = 1,
				ThemeTag = { TextColor3 = "TextFaint" },
			})

			local function syncMadeLabel(theme)
				local dimHex = "#" .. (theme and theme.TextDim or Creator.Theme.TextDim):ToHex()
				MadeLabel.Text = string.format('Made by <font color="%s"><b>%s</b></font>', dimHex, tostring(window.Author))
			end
			syncMadeLabel(Creator.Theme)
			Creator.OnThemeChange(syncMadeLabel)

			local FooterKeyText = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				FontFace = Creator.Mono(),
				TextSize = 10.5,
				Text = formatKeyCode(window.ToggleKey),
				ThemeTag = { TextColor3 = "TextDim" },
			})

			local FooterKeyBadge = Creator.New("Frame", {
				Name = "FooterKeyBadge",
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 22),
				LayoutOrder = 2,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(5),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 7, 0, 7),
				FooterKeyText,
			})

			Creator.New("Frame", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				BackgroundTransparency = 1,
				Parent = Statusbar,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 10),
				}),
				MadeLabel,
				FooterKeyBadge,
			})

			-- ---------------- Resize Handle (Bottom-right arc grip) ----------------
			local ResizeHandle = Creator.New("TextButton", {
				Name = "ResizeHandle",
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, 0, 1, 0),
				Size = Creator.IsTouchOnly() and UDim2.fromOffset(38, 38) or UDim2.fromOffset(24, 24),
				BackgroundTransparency = 1,
				Text = "",
				Visible = window.Resizable,
				ZIndex = 45,
				Parent = WindowFrame,
			})

			local ResizeClip = Creator.New("Frame", {
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -2, 1, -2),
				Size = UDim2.fromOffset(18, 18),
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				Parent = ResizeHandle,
			})

			local ResizeArcStroke = Creator.Stroke("ResizeRim", "ResizeRimTransparency", 2)
			Creator.New("Frame", {
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -2, 1, -2),
				Size = UDim2.fromOffset(30, 30),
				BackgroundTransparency = 1,
				Parent = ResizeClip,
			}, {
				Creator.Corner(999),
				ResizeArcStroke,
			})

			ResizeHandle.MouseEnter:Connect(function()
				Motion.Play(ResizeArcStroke, 0.2, { Transparency = 0.35 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "rhover")
			end)
			ResizeHandle.MouseLeave:Connect(function()
				Creator.SetThemeTag(ResizeArcStroke, { Transparency = "ResizeRimTransparency" }, true)
			end)

			-- ---------------- Public Methods ----------------
			local function getExpectedContentLogicalWidth(collapsedOverride)
				local scale = math.max(0.1, WindowScale.Scale)
				local winW = window._targetWindowW
				if not winW or winW <= 0 then
					if WindowFrame.Size.X.Scale == 0 and WindowFrame.Size.X.Offset > 0 then
						winW = WindowFrame.Size.X.Offset
					else
						winW = WindowFrame.AbsoluteSize.X / scale
					end
				end
				local isCollapsed = (collapsedOverride ~= nil) and collapsedOverride or (Rail and Rail.IsCollapsed == true)
				local railW = isCollapsed and 56 or 196
				if winW > 0 then
					return math.max(0, winW - 36 - (railW + 14))
				end
				return ContentHost.AbsoluteSize.X / scale
			end

			function window:UpdateColumnMode(collapsedOverride)
				local contentLogicalW = getExpectedContentLogicalWidth(collapsedOverride)
				local single = scaler.IsPortrait or (contentLogicalW > 0 and contentLogicalW <= 520)
				self.IsSingleColumn = single
				for _, tab in ipairs(self.Tabs) do
					tab:SetSingleColumn(single)
				end
			end

			Creator.AddSignal(ContentHost:GetPropertyChangedSignal("AbsoluteSize"), function()
				if not window.Destroyed then
					window:UpdateColumnMode()
				end
			end)

			function window:SetTheme(themeName, silent)
				local def = Themes.Definitions[themeName]
				if not def then
					return
				end
				self.ThemeName = themeName
				local reqAccent = self._namedAccent or "Purple"
				if def._hasCustomAccent then
					reqAccent = nil
				end
				local built = Themes.BuildActive(self.ThemeName, reqAccent)
				self.AccentName = built.AccentName
				Creator.SetTheme(built, true)
				SettingsMenu:Sync()
				if not silent then
					self:Toast(themeName .. " theme")
				end
			end

			function window:SetAccent(accentInput, silent)
				local active = Themes.BuildActive(self.ThemeName, accentInput)
				self.AccentName = active.AccentName
				self._namedAccent = active.AccentName
				Creator.SetTheme(active, true)
				SettingsMenu:Sync()
				if not silent then
					self:Toast(self.AccentName .. " theme applied")
				end
			end

			function window:SetMotion(mode, silent)
				Motion.SetMode(mode)
				SettingsMenu:Sync()
				if not silent then
					self:Toast("Animation: " .. Motion.GetMode())
				end
			end

			function window:GetMotion()
				return Motion.GetMode()
			end

			local overviewViewCtrl = nil

			local function applyAnonymousVisual(hidden)
				window.Anonymous = hidden == true
				window.HideUsers = window.Anonymous

				if window.Anonymous then
					UserNameLabel.Text = "Anonymous"
					Creator.SetThemeTag(UserNameLabel, { TextColor3 = "TextDim" }, true)
					UserHandleLabel.Visible = false
					AvatarImage.Visible = false
					AvatarInitial.Visible = false
					AnonymousIcon.Visible = true
				else
					UserNameLabel.Text = window.UserName
					Creator.SetThemeTag(UserNameLabel, { TextColor3 = "Text" }, true)
					UserHandleLabel.Text = window.UserHandle
					UserHandleLabel.Visible = window.UserHandle ~= ""
					AvatarImage.Visible = hasAvatar
					AvatarInitial.Visible = not hasAvatar
					AnonymousIcon.Visible = false
				end
				if overviewViewCtrl and overviewViewCtrl.SetAnonymous then
					overviewViewCtrl.SetAnonymous(window.Anonymous)
				end
			end

			applyAnonymousVisual(window.Anonymous)

			function window:SetAnonymous(hidden)
				applyAnonymousVisual(hidden)
				if SettingsMenu and SettingsMenu.Sync then
					SettingsMenu:Sync()
				end
				if self.ConfigManager and self.ConfigManager.Sync then
					self.ConfigManager:Sync()
				end
			end

			function window:IsAnonymous()
				return self.Anonymous == true
			end

			function window:SetHideUsers(hidden)
				self:SetAnonymous(hidden)
			end

			function window:SetToggleKey(keyCode)
				self.ToggleKey = keyCode
				local keyLabel = formatKeyCode(keyCode)
				FooterKeyText.Text = keyLabel
				Island:SetSubtitle("Tap to open · " .. keyLabel)
			end

			function window:Toast(msg, duration)
				self.Notifier:Toast(msg, duration)
			end

			function window:Notify(opts)
				return self.Notifier:Notify(opts)
			end

			function window:Dialog(opts)
				return Dialog.Show(InnerFrame, opts)
			end

			function window:BuildConfigSection(target, opts)
				return ConfigUI.Build(self, target, opts)
			end

			function window:ConfigTab(opts)
				return ConfigUI.Build(self, nil, opts)
			end

			function window:SelectTab(tabObj)
				if not tabObj or tabObj.Locked or self.ActiveTab == tabObj then
					return
				end
				if self.ActiveTab then
					self.ActiveTab:SetVisible(false)
				end
				self.ActiveTab = tabObj
				tabObj:SetVisible(true)
				self:UpdateColumnMode()
				Rail:SetActiveTab(tabObj)
				if TopbarBrandCtrl and TopbarBrandCtrl.SetActiveTab then
					TopbarBrandCtrl:SetActiveTab(tabObj.Title or tabObj.PageTitle)
				end
				self.Overlay:Close()
				self.Palette:Close()
			end

			function window:TabSection(secConfig)
				return Rail:AddTabSection(secConfig)
			end

			function window:Section(secConfig)
				return Rail:AddTabSection(secConfig)
			end

			function window:Tab(tabConfig)
				tabConfig = tabConfig or {}
				-- Protect mandatory standalone Overview tab from being duplicated or altered
				if tostring(tabConfig.Title or ""):lower() == "overview" and self.OverviewTab then
					return self.OverviewTab
				end
				local tab = TabPage.New(self, ContentHost, tabConfig)
				tab._railEntry = Rail:AddTabButton(tab, tab.Title, tab.Icon, tabConfig.Section or tabConfig.SectionGroup)
				table.insert(self.Tabs, tab)
				if not self.ActiveTab and not tab.Locked then
					self:SelectTab(tab)
				end
				task.defer(function()
					self:UpdateColumnMode()
				end)
				return tab
			end

			-- Mandatory standalone Overview Tab (always present, globe icon, no category)
			do
				local ov = TabPage.New(window, ContentHost, {
					Title = "Overview",
					PageTitle = "Overview",
					Subtitle = window.IslandTitle .. " — System & Session Overview.",
					Icon = "globe",
				})
				ov._mandatory = true
				ov._railEntry = Rail:AddTabButton(ov, "Overview", "globe", nil, -100)
				table.insert(window.Tabs, ov)
				window.OverviewTab = ov

				overviewViewCtrl = OverviewView.Build(window, ov, {
					LocalPlayer = localPlayer,
					FormatKeyCode = formatKeyCode,
					ResolveExperienceInfo = resolveExperienceInfo,
					TopbarBrandCtrl = TopbarBrandCtrl,
				})

				window:SelectTab(ov)
				task.defer(function()
					window:UpdateColumnMode()
				end)
			end

			-- Declarative mockup-like builder: Window:BuildFromSchema({ Sections = ..., Tabs = ... })
			function window:BuildFromSchema(schema)
				schema = schema or {}
				local sectionGroups = {}
				for _, secDef in ipairs(schema.Sections or schema.sections or {}) do
					sectionGroups[secDef.Id or secDef.id] = self:TabSection({
						Title = secDef.Title or secDef.title,
						Icon = secDef.Icon or secDef.icon,
					})
				end

				for _, tabDef in ipairs(schema.Tabs or schema.tabs or {}) do
					local groupKey = tabDef.Section or tabDef.section
					local cols = tabDef.Columns or tabDef.columns or {}
					local tab = self:Tab({
						Title = tabDef.Title or tabDef.title,
						PageTitle = tabDef.PageTitle or tabDef.pageTitle,
						Subtitle = tabDef.Subtitle or tabDef.subtitle,
						Icon = tabDef.Icon or tabDef.icon,
						SectionGroup = groupKey and sectionGroups[groupKey] or nil,
						Columns = #cols > 0 and #cols or 2,
					})
					for colIdx, colSections in ipairs(cols) do
						for _, secDef in ipairs(colSections) do
							local sec = tab:Section({
								Title = secDef.Title or secDef.title,
								Icon = secDef.Icon or secDef.icon,
								Column = colIdx,
								Collapsible = (secDef.Collapsible ~= false) and (secDef.collapsible ~= false),
								Collapsed = secDef.Collapsed or secDef.collapsed,
							})
							for _, rowDef in ipairs(secDef.Rows or secDef.rows or {}) do
								local rType = rowDef.Type or rowDef.type
								if self.ElementsLoader and self.ElementsLoader.BuildByType then
									self.ElementsLoader.BuildByType(sec, rType, rowDef)
								end
							end
						end
					end
				end
			end

			-- ---------------- Open / Close / Fullscreen / Drag / Resize ----------------
			local WindowDrag = Creator.Drag(WindowFrame, Topbar, {
				GetScale = getWindowScale,
				Padding = 8,
				CanStart = function()
					return not window.IsFullscreen and window.IsOpen
				end,
			})

			function window:ToggleFullscreen()
				self.Overlay:Close()
				self.Palette:Close()

				if self.IsFullscreen then
					self.IsFullscreen = false
					WindowDrag:SetEnabled(true)
					ResizeHandle.Visible = self.Resizable and not scaler.IsPortrait
					Icons.Apply(FullscreenIcon, "maximize-2")
					if self._savedRect then
						self._targetWindowW = self._savedRect.Size.X.Offset
						local tw = Motion.Play(WindowFrame, 0.28, {
							Size = self._savedRect.Size,
							Position = self._savedRect.Position,
						}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "winmax")
						if tw then
							tw.Completed:Once(function()
								self._targetWindowW = nil
								if not self.Destroyed then
									self:UpdateColumnMode()
								end
							end)
						else
							self._targetWindowW = nil
						end
					end
				else
					self._savedRect = {
						Size = WindowFrame.Size,
						Position = WindowFrame.Position,
					}
					self.IsFullscreen = true
					WindowDrag:SetEnabled(false)
					ResizeHandle.Visible = false
					Icons.Apply(FullscreenIcon, "minimize-2")

					local scale = math.max(0.1, WindowScale.Scale)
					local safeW = math.floor((scaler.SafeSize.X - 24) / scale)
					local safeH = math.floor((scaler.SafeSize.Y - 24) / scale)
					self._targetWindowW = safeW
					local tw = Motion.Play(WindowFrame, 0.28, {
						Size = UDim2.fromOffset(safeW, safeH),
						Position = UDim2.fromScale(0.5, 0.5),
					}, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "winmax")
					if tw then
						tw.Completed:Once(function()
							self._targetWindowW = nil
							if not self.Destroyed then
								self:UpdateColumnMode()
							end
						end)
					else
						self._targetWindowW = nil
					end
				end

				self:UpdateColumnMode()
			end

			window._visGen = 0
			window._fadeConn = nil
			window._fadeSnapshot = nil

			local function stopFadeConn()
				if window._fadeConn then
					window._fadeConn:Disconnect()
					window._fadeConn = nil
				end
			end

			local function restoreFadeSnapshot()
				if window._fadeSnapshot then
					for _, item in ipairs(window._fadeSnapshot) do
						if item[1] and item[1].Parent then
							item[1][item[2]] = item[3]
						end
					end
					window._fadeSnapshot = nil
				end
			end

			local function buildFadeSnapshot()
				local list = {}
				local function capture(inst)
					if inst:IsA("GuiObject") then
						if inst.BackgroundTransparency < 1 then
							table.insert(list, { inst, "BackgroundTransparency", inst.BackgroundTransparency })
						end
						if inst:IsA("TextLabel") or inst:IsA("TextButton") or inst:IsA("TextBox") then
							if inst.TextTransparency < 1 then
								table.insert(list, { inst, "TextTransparency", inst.TextTransparency })
							end
						elseif inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
							if inst.ImageTransparency < 1 then
								table.insert(list, { inst, "ImageTransparency", inst.ImageTransparency })
							end
						elseif inst:IsA("ScrollingFrame") then
							if inst.ScrollBarImageTransparency < 1 then
								table.insert(list, { inst, "ScrollBarImageTransparency", inst.ScrollBarImageTransparency })
							end
						end
					elseif inst:IsA("UIStroke") then
						if inst.Transparency < 1 then
							table.insert(list, { inst, "Transparency", inst.Transparency })
						end
					end
				end
				capture(WindowFrame)
				for _, d in ipairs(WindowFrame:GetDescendants()) do
					capture(d)
				end
				return list
			end

			local function applyFadeAlpha(snapshot, alpha)
				for _, item in ipairs(snapshot) do
					local inst = item[1]
					if inst and inst.Parent then
						local baseVal = item[3]
						inst[item[2]] = baseVal + (1 - baseVal) * alpha
					end
				end
			end

			local function runSimultaneousFade(fromAlpha, toAlpha, durationSec, onDone)
				stopFadeConn()
				local snap = window._fadeSnapshot or buildFadeSnapshot()
				window._fadeSnapshot = snap
				local dur = Motion.Duration(durationSec)
				if dur <= 0 then
					applyFadeAlpha(snap, toAlpha)
					if onDone then
						onDone()
					end
					return
				end

				local startT = os.clock()
				applyFadeAlpha(snap, fromAlpha)
				window._fadeConn = RunService.RenderStepped:Connect(function()
					local elapsed = os.clock() - startT
					local p = math.clamp(elapsed / dur, 0, 1)
					-- Smooth Sine Out easing
					local eased = math.sin(p * math.pi * 0.5)
					local alpha = fromAlpha + (toAlpha - fromAlpha) * eased
					applyFadeAlpha(snap, alpha)
					if p >= 1 then
						stopFadeConn()
						if onDone then
							onDone()
						end
					end
				end)
			end

			function window:Close()
				if self.Destroyed or not self.IsOpen then
					return
				end
				self.IsOpen = false
				self._visGen += 1
				local gen = self._visGen
				self.Overlay:Close()
				self.Palette:Close()
				if self.Notifier and self.Notifier.HideTop then
					self.Notifier:HideTop()
				end

				if Motion.IsOff() then
					stopFadeConn()
					restoreFadeSnapshot()
					WindowFrame.Visible = false
					Island:Show()
					return
				end

				runSimultaneousFade(0, 1, 0.16, function()
					if self._visGen == gen and not self.IsOpen and not self.Destroyed then
						WindowFrame.Visible = false
						restoreFadeSnapshot()
						Island:Show()
					end
				end)
			end

			function window:Open()
				if self.Destroyed or self.IsOpen then
					return
				end
				self.IsOpen = true
				self._visGen += 1
				local gen = self._visGen
				Island:Hide()

				WindowScale.Scale = scaler.Scale
				if Motion.IsOff() then
					stopFadeConn()
					restoreFadeSnapshot()
					WindowFrame.Visible = true
					return
				end

				stopFadeConn()
				if not window._fadeSnapshot then
					window._fadeSnapshot = buildFadeSnapshot()
				end
				applyFadeAlpha(window._fadeSnapshot, 1)
				WindowFrame.Visible = true

				runSimultaneousFade(1, 0, 0.18, function()
					if self._visGen == gen and self.IsOpen and not self.Destroyed then
						restoreFadeSnapshot()
					end
				end)
			end

			function window:Toggle()
				if self.Destroyed or self.KeyLocked then
					return
				end
				if self.IsOpen then
					self:Close()
				else
					self:Open()
				end
			end

			function window:OpenKeySystem(ksOpts)
				if self.Destroyed then
					return nil
				end
				if self._keySystemHandle and self._keySystemHandle.Destroy then
					self._keySystemHandle:Destroy()
				end
				local opts = type(ksOpts) == "table" and ksOpts or {}
				local handle = KeySystem.Show(self, screenGui, opts, function(skipAnim)
					if self.Destroyed then
						return
					end
					self.IsOpen = true
					self._visGen += 1
					local gen = self._visGen
					WindowScale.Scale = scaler.Scale
					WindowFrame.Visible = true
					if skipAnim or Motion.IsOff() then
						stopFadeConn()
						restoreFadeSnapshot()
						WindowFrame.Position = UDim2.fromScale(0.5, 0.5)
						return
					end
					-- Crisp fade-in + subtle glide (keeps WindowScale locked so text never jitters!)
					WindowFrame.Position = UDim2.new(0.5, 0, 0.5, 12)
					Motion.Play(WindowFrame, 0.28, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "winpos")
					runSimultaneousFade(1, 0, 0.24, function()
						if self._visGen == gen and self.IsOpen and not self.Destroyed then
							restoreFadeSnapshot()
						end
					end)
				end)
				self._keySystemHandle = handle
				return handle
			end

			function window:Destroy()
				if self.Destroyed then
					return
				end
				self.Destroyed = true
				self.IsOpen = false
				self.ListeningKeybind = nil
				stopFadeConn()
				window._fadeSnapshot = nil
				self.Overlay:Close()
				self.Palette:Close()
				Island:Hide()
				if self.ConfigManager then
					self.ConfigManager:Destroy()
				end
				Motion.CancelAll()
				scaler:Destroy()
				Creator.DisconnectAll()
				if sodiumUI then
					if sodiumUI.Window == self then
						sodiumUI.Window = nil
					end
					if sodiumUI.ScreenGui == screenGui then
						sodiumUI.ScreenGui = nil
					end
				end
				if screenGui then
					screenGui:Destroy()
				end
				table.clear(self.Tabs)
				table.clear(self.AllElements)
				if config.OnDestroy then
					Creator.SafeCallback(config.OnDestroy)
				end
			end

			local function destroyFromCloseButton()
				if window.Destroyed or window._closingDestroy then
					return
				end
				window._closingDestroy = true
				window.IsOpen = false
				window.Overlay:Close()
				window.Palette:Close()
				Island:Hide()

				if Motion.IsOff() then
					window:Destroy()
					return
				end

				WindowScale.Scale = scaler.Scale
				runSimultaneousFade(0, 1, 0.16, function()
					window:Destroy()
				end)
			end

			local function confirmDestroyFromCloseButton()
				if window.Destroyed or window._closingDestroy then
					return
				end
				if InnerFrame:FindFirstChild("DialogOverlay") then
					return
				end
				window.Overlay:Close()
				window.Palette:Close()
				window:Dialog({
					Title = "Close UI",
					Content = "Are you sure you want to close and destroy the UI?",
					Icon = "power",
					Buttons = {
						{
							Title = "Close UI",
							Variant = "Danger",
							Callback = destroyFromCloseButton,
						},
						{
							Title = "Cancel",
							Variant = "Default",
						},
					},
				})
			end

			-- Button bindings
			SearchBtn.Activated:Connect(function()
				window.Palette:Toggle()
			end)
			GearBtn.Activated:Connect(function()
				SettingsMenu:Toggle()
				Motion.Play(GearIcon, 0.22, { Rotation = SettingsMenu.IsOpen and 55 or 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "gear")
			end)
			LessBtn.Activated:Connect(function()
				window:Close()
			end)
			CloseBtn.Activated:Connect(confirmDestroyFromCloseButton)
			FullscreenBtn.Activated:Connect(function()
				window:ToggleFullscreen()
			end)

			-- Resize Handle drag (Mouse + Touch isolated)
			do
				local resizing = false
				local resizeInput = nil
				local startMouse, startSize, startPos

				Creator.AddSignal(ResizeHandle.InputBegan, function(input)
					if not window.Resizable or window.IsFullscreen or resizing then
						return
					end
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						if Creator.CurrentInputLock ~= nil then
							return
						end
						Creator.CurrentInputLock = ResizeHandle
						resizing = true
						resizeInput = input
						startMouse = input.Position
						startSize = WindowFrame.AbsoluteSize
						startPos = WindowFrame.Position
					end
				end)

				Creator.AddSignal(UserInputService.InputChanged, function(input)
					if not resizing then
						return
					end
					local match = (resizeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
						or (resizeInput.UserInputType == Enum.UserInputType.Touch and input == resizeInput)
					if not match then
						return
					end
					local scale = math.max(0.1, WindowScale.Scale)
					local delta = (input.Position - startMouse) / scale
					local baseW = startSize.X / scale
					local baseH = startSize.Y / scale

					local minW = scaler.IsPortrait and 360 or 620
					local minH = scaler.IsPortrait and 460 or 440
					local maxW = math.max(minW, (scaler.SafeSize.X - 24) / scale)
					local maxH = math.max(minH, (scaler.SafeSize.Y - 24) / scale)

					local newW = math.clamp(baseW + delta.X, minW, maxW)
					local newH = math.clamp(baseH + delta.Y, minH, maxH)
					local dw = newW - baseW
					local dh = newH - baseH

					window._targetWindowW = nil
					window.CustomResized = true
					WindowFrame.Size = UDim2.fromOffset(math.round(newW), math.round(newH))
					WindowFrame.Position = UDim2.new(
						startPos.X.Scale,
						startPos.X.Offset + dw * 0.5,
						startPos.Y.Scale,
						startPos.Y.Offset + dh * 0.5
					)
					window:UpdateColumnMode()
				end)

				Creator.AddSignal(UserInputService.InputEnded, function(input)
					if not resizing then
						return
					end
					if input == resizeInput or (resizeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1) then
						resizing = false
						resizeInput = nil
						if Creator.CurrentInputLock == ResizeHandle then
							Creator.CurrentInputLock = nil
						end
					end
				end)
			end

			-- Responsive Scaler Callback (PC & Mobile orientation/resize)
			scaler:OnChange(function(s)
				WindowScale.Scale = s.Scale
				Island:SetBaseScale(s.Scale)
				winNotifier._baseScale = s.Scale
				if winNotifier.StackScale then
					winNotifier.StackScale.Scale = s.Scale
				end
				if window._keySystemHandle and window._keySystemHandle.SetScale then
					window._keySystemHandle.SetScale(s.Scale)
				end
				Creator.UpdateScale(s.Scale)

				if not window.IsFullscreen and not window.CustomResized then
					window._targetWindowW = nil
					WindowFrame.Size = UDim2.fromOffset(s.LogicalSize.X, s.LogicalSize.Y)
					WindowFrame.Position = UDim2.fromScale(0.5, 0.5)
				elseif window.IsFullscreen then
					local safeW = math.floor((s.SafeSize.X - 24) / math.max(0.1, s.Scale))
					local safeH = math.floor((s.SafeSize.Y - 24) / math.max(0.1, s.Scale))
					WindowFrame.Size = UDim2.fromOffset(safeW, safeH)
				end

				MadeLabel.Visible = not s.IsCompact
				SidebarToggleBtn.Visible = not s.IsCompact
				ResizeHandle.Visible = window.Resizable and not window.IsFullscreen and not s.IsPortrait
				Rail:SyncCompactMode(s.IsCompact)
				window:UpdateColumnMode()
				TopbarBrandCtrl:UpdateLayout()
			end)

			-- Apply initial responsive state immediately
			MadeLabel.Visible = not scaler.IsCompact
			SidebarToggleBtn.Visible = not scaler.IsCompact
			ResizeHandle.Visible = window.Resizable and not scaler.IsPortrait
			Rail:SyncCompactMode(scaler.IsCompact)
			Creator.UpdateScale(scaler.Scale)
			TopbarBrandCtrl:UpdateLayout()

			-- Global Keyboard Shortcuts (Ctrl+K, ToggleKey, Esc)
			Creator.AddSignal(UserInputService.InputBegan, function(input, gameProcessed)
				if input.UserInputType ~= Enum.UserInputType.Keyboard then
					return
				end

				local ctrlHeld = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
					or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
					or UserInputService:IsKeyDown(Enum.KeyCode.LeftMeta)

				if ctrlHeld and input.KeyCode == Enum.KeyCode.K then
					if not window.KeyLocked then
						window.Palette:Toggle()
					end
					return
				end

				if input.KeyCode == Enum.KeyCode.Escape then
					if not window.KeyLocked then
						window.Overlay:Close()
						window.Palette:Close()
					end
					return
				end

				if window.ListeningKeybind or UserInputService:GetFocusedTextBox() then
					return
				end

				if not gameProcessed and window.ToggleKey and input.KeyCode == window.ToggleKey then
					window:Toggle()
				end
			end)

			-- Flush pending AutoSave if the LocalPlayer leaves the server
			Creator.AddSignal(Players.PlayerRemoving, function(plr)
				if plr == Players.LocalPlayer and window.ConfigManager then
					window.ConfigManager:FlushAutoSave()
				end
			end)

			-- Auto-load saved profile after initial UI setup settles (if Auto Load is enabled)
			if config.AutoLoad ~= false then
				task.defer(function()
					if not window.Destroyed and window.ConfigManager then
						window.ConfigManager:TryAutoLoad()
					end
				end)
			end

			-- Optional WindUI-compatible Key Verification modal (hides main UI until verified)
			if type(config.KeySystem) == "table" and config.KeySystem.Enabled ~= false then
				window:OpenKeySystem(config.KeySystem)
			end

			-- Initial windowIn entrance animation (position glide only — locked UIScale keeps text crisp)
			if not window.KeyLocked and config.Open ~= false and not Motion.IsOff() then
				WindowScale.Scale = scaler.Scale
				WindowFrame.Position = UDim2.new(0.5, 0, 0.5, 10)
				Motion.Play(WindowFrame, 0.32, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "winpos")
			end

			return window
		end

		return WindowInit
	end

	__MODULES["src/elements/RowHelper"] = function()
		-- Shared helpers for Duck X UI elements (row framing with Desc, styled buttons, Lock/Unlock overlay)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local RowHelper = {}

		function RowHelper.MakeRow(parent, labelOrCfg, height, order, reserveRight)
			local isCfg = type(labelOrCfg) == "table"
			local labelText = isCfg and (labelOrCfg.Title or labelOrCfg.Label or labelOrCfg.title or labelOrCfg.label or "") or tostring(labelOrCfg or "")
			local descText = isCfg and (labelOrCfg.Desc or labelOrCfg.Description or labelOrCfg.desc or labelOrCfg.description or "") or ""
			local hasDesc = descText ~= ""
			local rightW = reserveRight or (isCfg and labelOrCfg.ReserveRight) or 168

			local row = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, height or 34),
				AutomaticSize = hasDesc and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
				BackgroundTransparency = 1,
				ClipsDescendants = true,
				LayoutOrder = order or 1,
				Parent = parent,
			}, {
				hasDesc and Creator.New("UISizeConstraint", { MinSize = Vector2.new(0, math.max(height or 34, 44)) }) or nil,
				hasDesc and Creator.Padding(4, 0, 4, 0) or nil,
			})

			local leftBox = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.new(1, -rightW, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Parent = row,
			}, {
				Creator.New("UISizeConstraint", { MinSize = Vector2.new(0, 0) }),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 2),
				}),
			})

			local titleLbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 17),
				AutomaticSize = hasDesc and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
				FontFace = Creator.Font("SemiBold"),
				TextSize = 13,
				Text = labelText,
				TextWrapped = hasDesc,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = hasDesc and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd,
				LayoutOrder = 1,
				Parent = leftBox,
				ThemeTag = { TextColor3 = "Text" },
			}, {
				Creator.New("UISizeConstraint", { MinSize = Vector2.new(0, 0) }),
			})

			local descLbl = nil
			if hasDesc then
				descLbl = Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					FontFace = Creator.Font("Regular"),
					TextSize = 11.5,
					LineHeight = 1.25,
					Text = descText,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					Parent = leftBox,
					ThemeTag = { TextColor3 = "TextDim" },
				}, {
					Creator.New("UISizeConstraint", { MinSize = Vector2.new(0, 0) }),
				})
			end

			return row, leftBox, titleLbl, descLbl
		end

		function RowHelper.MakeStyledButton(parent, opts)
			opts = opts or {}
			local variant = opts.Variant or opts.variant or "Default"
			local vLower = tostring(variant):lower()
			local isPrimary = vLower == "primary"
			local isDanger = vLower == "danger" or vLower == "destructive"
			local isTertiary = vLower == "tertiary" or vLower == "ghost" or vLower == "outline"
			local descText = opts.Desc or opts.desc or ""
			local hasDesc = descText ~= ""

			local bgTok = isPrimary and "PrimaryBg" or (isDanger and "DangerBg" or (isTertiary and "ControlBg" or "ButtonBg"))
			local hoverTok = isPrimary and "PrimaryHover" or (isDanger and "DangerHover" or (isTertiary and "ControlHover" or "ButtonHover"))
			local textTok = isPrimary and "PrimaryText" or (isDanger and "DangerText" or (isTertiary and "TextDim" or "ButtonText"))
			local borderTok = isDanger and "DangerBorder" or "ButtonBorder"
			local borderTransTok = isDanger and "DangerBorderTransparency" or "ButtonBorderTransparency"
			local baseBgTrans = isTertiary and 0.65 or 0

			local baseH = hasDesc and math.max(opts.Height or 48, 48) or (opts.Height or 38)
			local btnSize = hasDesc and UDim2.new(1, 0, 0, 0) or (opts.Size or UDim2.new(1, 0, 0, baseH))

			local titleLbl = Creator.New("TextLabel", {
				AutomaticSize = hasDesc and Enum.AutomaticSize.Y or Enum.AutomaticSize.X,
				Size = hasDesc and UDim2.new(1, 0, 0, 17) or UDim2.fromScale(0, 1),
				FontFace = Creator.Font("SemiBold"),
				TextSize = opts.TextSize or 13,
				Text = opts.Label or opts.Title or "Button",
				TextWrapped = hasDesc,
				TextXAlignment = hasDesc and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center,
				LayoutOrder = 1,
				ThemeTag = { TextColor3 = textTok },
			})

			local contentNode
			if hasDesc then
				local descLbl = Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 0, 0),
					FontFace = Creator.Font("Regular"),
					TextSize = 11.5,
					LineHeight = 1.25,
					Text = descText,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = isPrimary and "PrimaryText" or "TextDim" },
				})
				titleLbl.Size = UDim2.new(1, 0, 0, 17)
				contentNode = Creator.New("Frame", {
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, opts.Icon and -24 or 0, 0, 0),
					BackgroundTransparency = 1,
					LayoutOrder = 2,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 2),
					}),
					titleLbl,
					descLbl,
				})
			else
				titleLbl.LayoutOrder = 2
				contentNode = titleLbl
			end

			local btn = Creator.New("TextButton", {
				Size = btnSize,
				AutomaticSize = hasDesc and Enum.AutomaticSize.Y or (opts.AutoWidth and Enum.AutomaticSize.X or Enum.AutomaticSize.None),
				BackgroundTransparency = baseBgTrans,
				LayoutOrder = opts.LayoutOrder or 1,
				Parent = parent,
				ThemeTag = { BackgroundColor3 = bgTok },
			}, {
				hasDesc and Creator.New("UISizeConstraint", { MinSize = Vector2.new(0, baseH) }) or nil,
				Creator.Corner(9),
				(not isPrimary) and Creator.Stroke(borderTok, borderTransTok, 1) or nil,
				Creator.Padding(hasDesc and 9 or 0, opts.PadX or 14, hasDesc and 9 or 0, opts.PadX or 14),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = hasDesc and Enum.HorizontalAlignment.Left or Enum.HorizontalAlignment.Center,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 8),
				}),
				opts.Icon and Creator.Icon(opts.Icon, opts.IconSize or 15, textTok, { LayoutOrder = 1 }) or nil,
				contentNode,
			})

			local hovering = false
			btn.MouseEnter:Connect(function()
				if Creator.IsTouchOnly() then
					return
				end
				hovering = true
				Creator.SetThemeTag(btn, { BackgroundColor3 = hoverTok }, true)
				if isTertiary then
					Motion.Play(btn, 0.14, { BackgroundTransparency = 0.30 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "press")
				end
			end)
			btn.MouseLeave:Connect(function()
				if Creator.IsTouchOnly() then
					return
				end
				hovering = false
				Creator.SetThemeTag(btn, { BackgroundColor3 = bgTok }, true)
				if isTertiary then
					Motion.Play(btn, 0.14, { BackgroundTransparency = baseBgTrans }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "press")
				end
			end)
			btn.MouseButton1Down:Connect(function()
				Motion.Play(btn, 0.08, { BackgroundTransparency = math.min(0.9, baseBgTrans + 0.14) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "press")
			end)
			btn.MouseButton1Up:Connect(function()
				local releaseTrans = (isTertiary and not hovering) and baseBgTrans or (isTertiary and 0.30 or 0)
				Motion.Play(btn, 0.12, { BackgroundTransparency = releaseTrans }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "press")
			end)

			return btn, titleLbl
		end

		function RowHelper.AttachLock(el, frame, initialLocked)
			if not el or el._lockAttached then
				return el
			end
			el._lockAttached = true
			el.Locked = initialLocked == true

			local veil
			local badge

			local function ensureVeil()
				if veil or not frame then
					return
				end
				badge = Creator.New("Frame", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -6, 0.5, 0),
					Size = UDim2.fromOffset(22, 22),
					ThemeTag = { BackgroundColor3 = "ControlBg" },
				}, {
					Creator.Corner(6),
					Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
					Creator.Icon("lock", 12, "TextFaint", {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
					}),
				})

				veil = Creator.New("TextButton", {
					Name = "_LockVeil",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 0.38,
					AutoButtonColor = false,
					Text = "",
					ZIndex = 35,
					Visible = false,
					Active = false,
					Parent = frame,
					ThemeTag = { BackgroundColor3 = "CardBg" },
				}, {
					Creator.Corner(8),
					badge,
				})

				veil.Activated:Connect(function()
					if badge and badge.Parent and not Motion.IsOff() then
						Motion.Pop(badge, 0.85, 0.18, "lockPop")
					end
				end)
			end

			function el:SetLocked(locked)
				self.Locked = locked == true
				if self.Locked then
					ensureVeil()
					if veil then
						veil.Visible = true
						veil.Active = true
					end
				elseif veil then
					veil.Visible = false
					veil.Active = false
				end
			end

			function el:Lock()
				self:SetLocked(true)
			end

			function el:Unlock()
				self:SetLocked(false)
			end

			if not el.Destroy then
				function el:Destroy()
					if self.Frame and self.Frame.Parent then
						self.Frame:Destroy()
					end
				end
			end

			if el.Locked then
				el:SetLocked(true)
			end

			return el
		end

		return RowHelper
	end

	__MODULES["src/elements/Toggle"] = function()
		-- Pill Switch Toggle (42x24, 18x18 springy knob)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Toggle = {}

		function Toggle.New(parent, config, order, window)
			config = config or {}
			local defaultVal = config.Value
			if defaultVal == nil then
				defaultVal = config.Default or false
			end
			defaultVal = defaultVal == true

			local self = {
				__type = "Toggle",
				Title = config.Title or config.Label or "Toggle",
				Value = defaultVal,
				Default = defaultVal,
				Callback = config.Callback,
			}

			local row = RowHelper.MakeRow(parent, config, 32, order, 56)

			local Switch = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				Size = UDim2.fromOffset(42, 24),
				Parent = row,
				ThemeTag = { BackgroundColor3 = self.Value and "ToggleOn" or "ToggleOff" },
			}, {
				Creator.Corner(999),
			})

			local Knob = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, self.Value and 30 or 12, 0.5, 0),
				Size = UDim2.fromOffset(18, 18),
				Parent = Switch,
				ThemeTag = { BackgroundColor3 = self.Value and "ToggleOnKnob" or "ToggleOffKnob" },
			}, {
				Creator.Corner(999),
			})

			local KnobScale = Motion.EnsureScale(Knob)

			local function applyVisual(on, animate)
				local trackTok = on and "ToggleOn" or "ToggleOff"
				local knobTok = on and "ToggleOnKnob" or "ToggleOffKnob"
				local targetPos = UDim2.new(0, on and 30 or 12, 0.5, 0)

				Creator.ThemeObjects[Switch] = { BackgroundColor3 = trackTok }
				Creator.ThemeObjects[Knob] = { BackgroundColor3 = knobTok }
				Creator.ApplyThemeToObject(Switch, { BackgroundColor3 = trackTok }, animate)
				Creator.ApplyThemeToObject(Knob, { BackgroundColor3 = knobTok }, animate)

				if animate and not Motion.IsOff() then
					Motion.Play(Knob, 0.28, { Position = targetPos }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "knob")
					KnobScale.Scale = 0.88
					Motion.Play(KnobScale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "kscale")
				else
					Knob.Position = targetPos
					KnobScale.Scale = 1
				end
			end

			Switch.MouseButton1Down:Connect(function()
				Motion.Play(KnobScale, 0.08, { Scale = 0.90 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "kscale")
			end)
			Switch.MouseButton1Up:Connect(function()
				Motion.Play(KnobScale, 0.14, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, "kscale")
			end)

			function self:Set(val, silent)
				local on = val == true
				if self.Value == on then
					return
				end
				self.Value = on
				applyVisual(on, true)
				if not silent then
					if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, on)
					end
				end
			end

			function self:Get()
				return (Box and Box.Text) or self.Value
			end

			self.Box = Box

			function self:Reset()
				self:Set(self.Default, false)
			end

			Switch.Activated:Connect(function()
				if self.Locked then
					return
				end
				self:Set(not self.Value, false)
			end)

			-- On Touch devices, allow tapping anywhere on the Toggle row so thumbs never miss the pill
			if Creator.IsTouchOnly() then
				local RowTap = Creator.New("TextButton", {
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					Text = "",
					ZIndex = Switch.ZIndex + 1,
					Parent = row,
				})
				RowTap.Activated:Connect(function()
					if self.Locked then
						return
					end
					self:Set(not self.Value, false)
				end)
			end

			self.Frame = row
			return self
		end

		return Toggle
	end

	__MODULES["src/elements/Slider"] = function()
		-- Precision Slider (pointer-isolated Mouse + Touch, scroll lock, tabular value box, step/unit)

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local UserInputService = cloneref(game:GetService("UserInputService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local Slider = {}

		local function findScrollingAncestor(obj)
			local cur = obj.Parent
			while cur do
				if cur:IsA("ScrollingFrame") then
					return cur
				end
				cur = cur.Parent
			end
			return nil
		end

		function Slider.New(parent, config, order, window)
			config = config or {}
			local valCfg = type(config.Value) == "table" and config.Value or {}
			local minVal = config.Min or valCfg.Min or 0
			local maxVal = config.Max or valCfg.Max or 100
			if minVal > maxVal then
				maxVal = minVal
			end
			local step = config.Step or config.step or 1
			local unit = config.Unit or config.unit or ""
			local defaultVal = valCfg.Default or (type(config.Value) == "number" and config.Value) or config.Default or minVal

			local isFloat = (step % 1) ~= 0
			local decimals = 0
			if isFloat then
				local frac = tostring(step):match("%.(%d+)$")
				decimals = frac and #frac or 2
			end

			local self = {
				__type = "Slider",
				Title = config.Title or config.Label or "Slider",
				Min = minVal,
				Max = maxVal,
				Step = step,
				Unit = unit,
				Value = defaultVal,
				Default = defaultVal,
				Callback = config.Callback,
			}

			local function formatValue(v)
				local txt
				if decimals > 0 then
					txt = string.format("%." .. decimals .. "f", v)
				else
					txt = tostring(math.round(v))
				end
				if unit == "%" or unit == "°" then
					return txt .. unit
				elseif unit ~= "" then
					return txt .. " " .. unit
				end
				return txt
			end

			local function snapValue(raw)
				local clamped = math.clamp(raw, minVal, maxVal)
				local snapped = math.round((clamped - minVal) / step) * step + minVal
				snapped = math.clamp(snapped, minVal, maxVal)
				local mult = 10 ^ 4
				return math.round(snapped * mult) / mult
			end

			local descText = config.Desc or config.desc or ""
			local hasDesc = descText ~= ""

			local Wrap = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, hasDesc and 0 or 54),
				AutomaticSize = hasDesc and Enum.AutomaticSize.Y or Enum.AutomaticSize.None,
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			}, {
				Creator.Padding(2, 0, 2, 0),
				hasDesc and Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 3),
				}) or nil,
			})

			-- Head: label + editable value pill
			local Head = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 22),
				BackgroundTransparency = 1,
				LayoutOrder = 1,
				Parent = Wrap,
			}, {
				Creator.New("TextLabel", {
					Size = UDim2.new(1, -66, 1, 0),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 13,
					Text = self.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ThemeTag = { TextColor3 = "Text" },
				}),
			})

			if hasDesc then
				Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					FontFace = Creator.Font("Regular"),
					TextSize = 11.5,
					LineHeight = 1.25,
					Text = descText,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					Parent = Wrap,
					ThemeTag = { TextColor3 = "TextDim" },
				})
			end

			local ValueBox = Creator.New("TextBox", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(52, 22),
				FontFace = Creator.Font("SemiBold"),
				TextSize = 12,
				Text = "",
				ClearTextOnFocus = false,
				Parent = Head,
				ThemeTag = {
					BackgroundColor3 = "ControlBg",
					TextColor3 = "Text",
				},
			}, {
				Creator.New("UISizeConstraint", { MinSize = Vector2.new(52, 22), MaxSize = Vector2.new(110, 22) }),
				Creator.Corner(7),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 8, 0, 8),
			})
			ValueBox.BackgroundTransparency = 0

			-- Slider Hit Area (28px high for comfortable thumb grab) + Track (5px) + Fill + Thumb (16px)
			local HitArea = Creator.New("TextButton", {
				AnchorPoint = hasDesc and Vector2.zero or Vector2.new(0, 1),
				Position = hasDesc and UDim2.fromScale(0, 0) or UDim2.fromScale(0, 1),
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundTransparency = 1,
				Text = "",
				LayoutOrder = 3,
				Parent = Wrap,
			})

			local Track = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.new(1, 0, 0, 5),
				Parent = HitArea,
				ThemeTag = { BackgroundColor3 = "SliderTrack" },
			}, {
				Creator.Corner(999),
			})

			local Fill = Creator.New("Frame", {
				Size = UDim2.fromScale(0, 1),
				Parent = Track,
				ThemeTag = { BackgroundColor3 = "SliderFill" },
			}, {
				Creator.Corner(999),
			})

			local Thumb = Creator.New("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.fromOffset(16, 16),
				ZIndex = 2,
				Parent = Track,
				ThemeTag = { BackgroundColor3 = "SliderThumb" },
			}, {
				Creator.Corner(999),
			})

			local ThumbScale = Creator.New("UIScale", { Scale = 1, Parent = Thumb })

			local function render(v)
				local span = math.max(1e-6, maxVal - minVal)
				local ratio = math.clamp((v - minVal) / span, 0, 1)
				Fill.Size = UDim2.fromScale(ratio, 1)
				Thumb.Position = UDim2.fromScale(ratio, 0.5)
				if not ValueBox:IsFocused() then
					ValueBox.Text = formatValue(v)
				end
			end

			function self:Set(val, silent)
				local nextVal = snapValue(tonumber(val) or self.Value)
				local changed = nextVal ~= self.Value
				self.Value = nextVal
				render(nextVal)
				if changed and not silent then
					if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, nextVal)
					end
				end
			end

			function self:Get()
				return (Box and Box.Text) or self.Value
			end

			self.Box = Box

			function self:Reset()
				self:Set(self.Default, false)
			end

			-- Pointer-isolated Dragging with Smart Touch Intent (yields vertical swipes to ScrollingFrame)
			local dragging = false
			local pendingTouch = false
			local activeInput = nil
			local startTouchPos = nil
			local lockedScroll = nil
			local prevScrollEnabled = true

			local function updateFromPosition(posX)
				local absPos = Track.AbsolutePosition.X
				local absWidth = math.max(1, Track.AbsoluteSize.X)
				local ratio = math.clamp((posX - absPos) / absWidth, 0, 1)
				self:Set(minVal + ratio * (maxVal - minVal), false)
			end

			local function engageScrollLock()
				lockedScroll = findScrollingAncestor(Wrap)
				if lockedScroll then
					prevScrollEnabled = lockedScroll.ScrollingEnabled
					lockedScroll.ScrollingEnabled = false
				end
			end

			local function releaseInteraction()
				dragging = false
				pendingTouch = false
				activeInput = nil
				startTouchPos = nil
				if Creator.CurrentInputLock == HitArea then
					Creator.CurrentInputLock = nil
				end
				if lockedScroll and lockedScroll.Parent then
					lockedScroll.ScrollingEnabled = prevScrollEnabled
				end
				lockedScroll = nil
				Motion.Play(ThumbScale, 0.14, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
			end

			HitArea.MouseEnter:Connect(function()
				if not dragging and not Creator.IsTouchOnly() then
					Motion.Play(ThumbScale, 0.14, { Scale = 1.15 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
				end
			end)

			HitArea.MouseLeave:Connect(function()
				if not dragging and not Creator.IsTouchOnly() then
					Motion.Play(ThumbScale, 0.14, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
				end
			end)

			Creator.AddSignal(HitArea.InputBegan, function(input)
				if self.Locked or dragging or pendingTouch then
					return
				end
				if input.UserInputType == Enum.UserInputType.MouseButton1 then
					if Creator.CurrentInputLock ~= nil then
						return
					end
					Creator.CurrentInputLock = HitArea
					dragging = true
					activeInput = input
					engageScrollLock()
					Motion.Play(ThumbScale, 0.12, { Scale = 1.28 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
					updateFromPosition(input.Position.X)
				elseif input.UserInputType == Enum.UserInputType.Touch then
					if Creator.CurrentInputLock ~= nil then
						return
					end
					Creator.CurrentInputLock = HitArea
					pendingTouch = true
					activeInput = input
					startTouchPos = input.Position
					Motion.Play(ThumbScale, 0.12, { Scale = 1.22 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
				end
			end)

			Creator.AddSignal(UserInputService.InputChanged, function(input)
				if not dragging and not pendingTouch then
					return
				end
				if activeInput and activeInput.UserInputType == Enum.UserInputType.Touch and input == activeInput then
					if pendingTouch and startTouchPos then
						local dx = math.abs(input.Position.X - startTouchPos.X)
						local dy = math.abs(input.Position.Y - startTouchPos.Y)
						if dy > dx + 3 and dy > 5 then
							-- Vertical swipe detected: yield to ScrollingFrame without changing slider value
							releaseInteraction()
							return
						elseif dx >= 5 then
							-- Horizontal drag detected: lock scroll and track finger smoothly
							pendingTouch = false
							dragging = true
							engageScrollLock()
							Motion.Play(ThumbScale, 0.12, { Scale = 1.32 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "thumb")
							updateFromPosition(input.Position.X)
						end
					elseif dragging then
						updateFromPosition(input.Position.X)
					end
				elseif dragging and activeInput and activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement then
					updateFromPosition(input.Position.X)
				end
			end)

			Creator.AddSignal(UserInputService.InputEnded, function(input)
				if not dragging and not pendingTouch then
					return
				end
				if input == activeInput or (activeInput and activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1) then
					if pendingTouch then
						-- Clean tap on slider track: snap to tapped position
						updateFromPosition(input.Position.X)
					end
					releaseInteraction()
				end
			end)

			ValueBox.Focused:Connect(function()
				if self.Locked then
					ValueBox:ReleaseFocus()
					return
				end
				ValueBox.Text = tostring(self.Value)
			end)
			ValueBox.FocusLost:Connect(function()
				local num = tonumber(ValueBox.Text:match("%-?%d+%.?%d*"))
				if num then
					self:Set(num, false)
				else
					render(self.Value)
				end
			end)

			self.Value = snapValue(defaultVal)
			render(self.Value)
			self.Frame = Wrap
			return self
		end

		return Slider
	end

	__MODULES["src/elements/Dropdown"] = function()
		-- Single Select & Multi-Select Dropdown rendered as a centered Search-style Popup Modal

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Dropdown = {}

		function Dropdown.New(parent, config, order, window)
			config = config or {}
			local isMulti = config.Multi == true
			local options = config.Values or config.Options or {}
			local searchEnabled = (config.SearchBarEnabled ~= false) and (config.SearchBar ~= false)
			local clearEnabled = config.Clearable ~= false

			local initVal
			if isMulti then
				initVal = {}
				if type(config.Value) == "table" then
					for _, v in ipairs(config.Value) do
						table.insert(initVal, v)
					end
				end
			else
				initVal = config.Value
				if initVal == nil then
					initVal = options[1]
				end
			end

			local self = {
				__type = "Dropdown",
				Title = config.Title or config.Label or "Dropdown",
				Multi = isMulti,
				Values = options,
				Value = initVal,
				Default = isMulti and { table.unpack(initVal) } or initVal,
				AllowNone = config.AllowNone == true,
				Callback = config.Callback,
				IsOpen = false,
			}

			local row = RowHelper.MakeRow(parent, config, 36, order, 168)

			local ValueText = Creator.New("TextLabel", {
				Size = UDim2.new(1, -22, 1, 0),
				FontFace = Creator.Font("Medium"),
				TextSize = 13,
				Text = "",
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				LayoutOrder = 1,
				ThemeTag = { TextColor3 = "Text" },
			})

			local Chev = Creator.Icon("chevron-down", 14, "TextFaint", { LayoutOrder = 2 })

			local ValueBtn = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				Size = UDim2.fromOffset(152, 34),
				Parent = row,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(8),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
				Creator.Padding(0, 10, 0, 10),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 6),
				}),
				ValueText,
				Chev,
			})

			local function formatDisplay()
				if isMulti then
					if #self.Value == 0 then
						ValueText.Text = "Select…"
						Creator.SetThemeTag(ValueText, { TextColor3 = "TextFaint" }, false)
					else
						local parts = {}
						for i, v in ipairs(self.Value) do
							parts[i] = tostring(v)
						end
						ValueText.Text = table.concat(parts, ", ")
						Creator.SetThemeTag(ValueText, { TextColor3 = "Text" }, false)
					end
				else
					if self.Value == nil then
						ValueText.Text = "Select…"
						Creator.SetThemeTag(ValueText, { TextColor3 = "TextFaint" }, false)
					else
						ValueText.Text = tostring(self.Value)
						Creator.SetThemeTag(ValueText, { TextColor3 = "Text" }, false)
					end
				end
			end
			formatDisplay()

			local function isSelected(opt)
				if isMulti then
					return table.find(self.Value, opt) ~= nil
				end
				return self.Value == opt
			end

			local function fireCallback()
				if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
					window.ConfigManager:ScheduleAutoSave()
				end
				if self.Callback then
					Creator.SafeCallback(self.Callback, self.Value)
				end
			end

			local ActiveModal = nil

			local function closeMenu()
				if not self.IsOpen then
					return
				end
				self.IsOpen = false
				Motion.Play(Chev, 0.18, { Rotation = 0 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "chev")
				if ActiveModal then
					ActiveModal:Destroy()
					ActiveModal = nil
				end
			end

			local function buildMenu()
				closeMenu()
				self.IsOpen = true
				Motion.Play(Chev, 0.18, { Rotation = 180 }, Enum.EasingStyle.Quint, Enum.EasingDirection.Out, "chev")

				-- Dimmed backdrop inside Overlay.Container so clicking outside closes the popup
				local ModalBackdrop = Creator.New("TextButton", {
					Name = "DropdownPopupBackdrop",
					Size = UDim2.fromScale(1, 1),
					Text = "",
					ZIndex = 70,
					Parent = window.Overlay.Container,
					ThemeTag = {
						BackgroundColor3 = "OverlayBg",
						BackgroundTransparency = "OverlayTransparency",
					},
				}, {
					Creator.Corner(20),
				})
				ModalBackdrop.Activated:Connect(function()
					window.Overlay:Close()
				end)
				ActiveModal = ModalBackdrop

				-- Centered Search-style Popup Card
				local Popup = Creator.New("Frame", {
					Name = "DropdownPopup",
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.new(0.84, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					ClipsDescendants = true,
					ZIndex = 72,
					Parent = ModalBackdrop,
					ThemeTag = { BackgroundColor3 = "PopoverBg" },
				}, {
					Creator.New("UISizeConstraint", { MaxSize = Vector2.new(420, 380) }),
					Creator.Corner(16),
					Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 0),
					}),
				})

				-- Header with Search icon + Search input + Close badge
				local searchBox = nil
				local CloseBadge = Creator.New("TextButton", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 24),
					LayoutOrder = 3,
					ZIndex = 74,
					ThemeTag = { BackgroundColor3 = "ControlBg" },
				}, {
					Creator.Corner(6),
					Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
					Creator.Padding(0, 8, 0, 8),
					Creator.New("TextLabel", {
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						FontFace = Creator.Font("SemiBold"),
						TextSize = 11,
						Text = "Close",
						ThemeTag = { TextColor3 = "TextDim" },
					}),
				})
				CloseBadge.Activated:Connect(function()
					window.Overlay:Close()
				end)

				local Header = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 48),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					ZIndex = 73,
					Parent = Popup,
				}, {
					Creator.Padding(0, 14, 0, 14),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 10),
					}),
					Creator.Icon(searchEnabled and "search" or "list", 16, "TextFaint", { LayoutOrder = 1 }),
				})

				if searchEnabled then
					searchBox = Creator.New("TextBox", {
						Size = UDim2.new(1, -82, 1, 0),
						FontFace = Creator.Font("Regular"),
						TextSize = 14,
						Text = "",
						PlaceholderText = "Search " .. self.Title .. "…",
						TextXAlignment = Enum.TextXAlignment.Left,
						ClearTextOnFocus = false,
						LayoutOrder = 2,
						ZIndex = 74,
						Parent = Header,
						ThemeTag = {
							TextColor3 = "Text",
							PlaceholderColor3 = "TextFaint",
						},
					})
				else
					Creator.New("TextLabel", {
						Size = UDim2.new(1, -82, 1, 0),
						FontFace = Creator.Font("SemiBold"),
						TextSize = 14,
						Text = self.Title,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						LayoutOrder = 2,
						ZIndex = 74,
						Parent = Header,
						ThemeTag = { TextColor3 = "Text" },
					})
				end
				CloseBadge.Parent = Header

				-- Divider 1
				Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 1),
					LayoutOrder = 2,
					ZIndex = 73,
					Parent = Popup,
					ThemeTag = {
						BackgroundColor3 = "Divider",
						BackgroundTransparency = "DividerTransparency",
					},
				})

				-- Scrollable Options List
				local rowH = 34
				local visibleRows = math.min(6, math.max(1, #self.Values))
				local listHeight = visibleRows * rowH

				local Scroll = Creator.New("ScrollingFrame", {
					Size = UDim2.new(1, 0, 0, listHeight + 12),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					CanvasSize = UDim2.new(0, 0, 0, 0),
					ScrollingDirection = Enum.ScrollingDirection.Y,
					ScrollBarThickness = 3,
					ScrollBarImageTransparency = 0.6,
					LayoutOrder = 3,
					ZIndex = 73,
					Parent = Popup,
					ThemeTag = { ScrollBarImageColor3 = "TextDim" },
				}, {
					Creator.Padding(6, 8, 6, 8),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 2),
					}),
				})

				local EmptyLbl = Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 36),
					FontFace = Creator.Font("Regular"),
					TextSize = 13,
					Text = "No matching options",
					Visible = false,
					LayoutOrder = 9999,
					ZIndex = 74,
					Parent = Scroll,
					ThemeTag = { TextColor3 = "TextFaint" },
				})

				local StatusLbl = nil
				local function updateStatusText()
					if not StatusLbl then
						return
					end
					if isMulti then
						StatusLbl.Text = string.format("%d selected", #self.Value)
					else
						StatusLbl.Text = self.Value ~= nil and ("Selected: " .. tostring(self.Value)) or "None selected"
					end
				end

				local optionRows = {}
				local function refreshOptionVisuals()
					for _, item in ipairs(optionRows) do
						local sel = isSelected(item.Value)
						local wasSel = item.WasSelected
						item.WasSelected = sel
						Motion.Play(item.Check, 0.14, { ImageTransparency = sel and 0 or 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "chk")
						if sel and not wasSel then
							Motion.Pop(item.Check, 0.68, 0.18, "chkPop")
						end
						Creator.SetThemeTag(item.Label, { TextColor3 = sel and "Text" or "TextDim" }, true)
					end
					updateStatusText()
				end

				for idx, opt in ipairs(self.Values) do
					local sel = isSelected(opt)
					local lbl = Creator.New("TextLabel", {
						Size = UDim2.new(1, -24, 1, 0),
						FontFace = Creator.Font(sel and "SemiBold" or "Regular"),
						TextSize = 13,
						Text = tostring(opt),
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						ZIndex = 74,
						ThemeTag = { TextColor3 = sel and "Text" or "TextDim" },
					})
					local chk = Creator.Icon("check", 14, "Accent", {
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.fromScale(1, 0.5),
						ImageTransparency = sel and 0 or 1,
						ZIndex = 74,
					})
					local optBtn = Creator.New("TextButton", {
						Size = UDim2.new(1, 0, 0, rowH),
						BackgroundTransparency = 1,
						LayoutOrder = idx,
						ZIndex = 74,
						Parent = Scroll,
						ThemeTag = { BackgroundColor3 = "ControlBg" },
					}, {
						Creator.Corner(8),
						Creator.Padding(0, 10, 0, 10),
						lbl,
						chk,
					})

					optBtn.MouseEnter:Connect(function()
						Motion.Play(optBtn, 0.12, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
					end)
					optBtn.MouseLeave:Connect(function()
						Motion.Play(optBtn, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
					end)
					optBtn.Activated:Connect(function()
						if isMulti then
							local foundIdx = table.find(self.Value, opt)
							if foundIdx then
								table.remove(self.Value, foundIdx)
							else
								table.insert(self.Value, opt)
							end
							formatDisplay()
							refreshOptionVisuals()
							Motion.Pop(ValueBtn, 0.97, 0.18, "pop")
							fireCallback()
						else
							if self.Value == opt and self.AllowNone then
								self.Value = nil
							else
								self.Value = opt
							end
							formatDisplay()
							Motion.Pop(ValueBtn, 0.97, 0.2, "pop")
							window.Overlay:Close()
							fireCallback()
						end
					end)

					table.insert(optionRows, {
						Value = opt,
						Button = optBtn,
						Label = lbl,
						Check = chk,
						WasSelected = sel,
					})
				end

				if searchBox then
					searchBox:GetPropertyChangedSignal("Text"):Connect(function()
						local q = searchBox.Text:lower()
						local visibleCount = 0
						for _, item in ipairs(optionRows) do
							local show = (q == "") or tostring(item.Value):lower():find(q, 1, true) ~= nil
							item.Button.Visible = show
							if show then
								visibleCount += 1
							end
						end
						EmptyLbl.Visible = (visibleCount == 0)
					end)
				end

				-- Footer Bar (Status + Clear)
				Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 1),
					LayoutOrder = 4,
					ZIndex = 73,
					Parent = Popup,
					ThemeTag = {
						BackgroundColor3 = "Divider",
						BackgroundTransparency = "DividerTransparency",
					},
				})

				local Footer = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 40),
					BackgroundTransparency = 1,
					LayoutOrder = 5,
					ZIndex = 73,
					Parent = Popup,
				}, {
					Creator.Padding(0, 14, 0, 14),
				})

				StatusLbl = Creator.New("TextLabel", {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.fromScale(0, 0.5),
					Size = UDim2.new(1, -130, 1, 0),
					FontFace = Creator.Font("Regular"),
					TextSize = 12,
					Text = "",
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					ZIndex = 74,
					Parent = Footer,
					ThemeTag = { TextColor3 = "TextFaint" },
				})
				updateStatusText()

				if clearEnabled then
					local ClearBtn = Creator.New("TextButton", {
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.fromScale(1, 0.5),
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromOffset(0, 26),
						ZIndex = 74,
						Parent = Footer,
						ThemeTag = { BackgroundColor3 = "ControlBg" },
					}, {
						Creator.Corner(7),
						Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
						Creator.Padding(0, 10, 0, 10),
						Creator.New("TextLabel", {
							AutomaticSize = Enum.AutomaticSize.X,
							Size = UDim2.fromScale(0, 1),
							FontFace = Creator.Font("SemiBold"),
							TextSize = 12,
							Text = "Clear",
							ThemeTag = { TextColor3 = "TextDim" },
						}),
					})
					ClearBtn.MouseEnter:Connect(function()
						Creator.SetThemeTag(ClearBtn, { BackgroundColor3 = "ControlHover" }, true)
					end)
					ClearBtn.MouseLeave:Connect(function()
						Creator.SetThemeTag(ClearBtn, { BackgroundColor3 = "ControlBg" }, true)
					end)
					ClearBtn.Activated:Connect(function()
						if isMulti then
							table.clear(self.Value)
						else
							self.Value = nil
						end
						if searchBox and searchBox.Text ~= "" then
							searchBox.Text = ""
						end
						formatDisplay()
						refreshOptionVisuals()
						fireCallback()
					end)
				end

				window.Overlay:Open(self, closeMenu, false)
				if not Motion.IsOff() then
					Motion.Pop(Popup, 0.94, 0.20, "ddPop")
				end
			end

			function self:Set(val, silent)
				if isMulti then
					table.clear(self.Value)
					if type(val) == "table" then
						for _, v in ipairs(val) do
							table.insert(self.Value, v)
						end
					end
				else
					self.Value = val
				end
				formatDisplay()
				if not silent then
					fireCallback()
				end
			end

			function self:Get()
				return (Box and Box.Text) or self.Value
			end

			self.Box = Box

			function self:Reset()
				if isMulti then
					self:Set({ table.unpack(self.Default) }, false)
				else
					self:Set(self.Default, false)
				end
			end

			function self:Select(val, silent)
				return self:Set(val, silent)
			end

			function self:Refresh(newValues)
				self.Values = newValues or {}
				if not isMulti and self.Value ~= nil and not table.find(self.Values, self.Value) then
					self.Value = self.Values[1]
				end
				formatDisplay()
				if self.IsOpen then
					buildMenu()
				end
			end

			ValueBtn.MouseEnter:Connect(function()
				Creator.SetThemeTag(ValueBtn, { BackgroundColor3 = "ControlHover" }, true)
			end)
			ValueBtn.MouseLeave:Connect(function()
				Creator.SetThemeTag(ValueBtn, { BackgroundColor3 = "ControlBg" }, true)
			end)
			ValueBtn.Activated:Connect(function()
				if self.Locked then
					return
				end
				if self.IsOpen then
					window.Overlay:Close()
				else
					buildMenu()
				end
			end)

			self.Frame = row
			return self
		end

		return Dropdown
	end

	__MODULES["src/elements/Input"] = function()
		-- Text Input field (label + 36px rounded box with accent focus highlight)

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local Input = {}

		function Input.New(parent, config, order, window)
			config = config or {}
			local defaultText = tostring(config.Value or config.Default or "")

			local self = {
				__type = "Input",
				Title = config.Title or config.Label or "Input",
				Value = defaultText,
				Default = defaultText,
				Callback = config.Callback,
			}

			local descText = config.Desc or config.desc or ""
			local hasDesc = descText ~= ""
			local inputIcon = config.InputIcon or config.Icon or config.icon
			local isTextarea = tostring(config.Type or "Input"):lower() == "textarea"
			local boxHeight = isTextarea and 78 or 36

			local Wrap = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, (hasDesc or isTextarea) and 0 or 62),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 5),
				}),
				Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 18),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 13,
					Text = self.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 1,
					ThemeTag = { TextColor3 = "TextDim" },
				}),
				hasDesc and Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					FontFace = Creator.Font("Regular"),
					TextSize = 11.5,
					LineHeight = 1.25,
					Text = descText,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "TextFaint" },
				}) or nil,
			})

			local BoxStroke = Creator.Stroke("InputBorder", "InputBorderTransparency", 1)
			local BoxFrame = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, boxHeight),
				LayoutOrder = 3,
				Parent = Wrap,
				ThemeTag = { BackgroundColor3 = "InputBg" },
			}, {
				Creator.Corner(9),
				BoxStroke,
				inputIcon and Creator.Icon(inputIcon, 14, "TextFaint", {
					AnchorPoint = isTextarea and Vector2.new(0, 0) or Vector2.new(0, 0.5),
					Position = isTextarea and UDim2.fromOffset(10, 10) or UDim2.new(0, 10, 0.5, 0),
				}) or nil,
				Creator.New("Frame", {
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
				}, {
					Creator.Padding(isTextarea and 8 or 0, 11, isTextarea and 8 or 0, inputIcon and 32 or 11),
				}),
			})

			local BoxPadContainer = BoxFrame:FindFirstChildOfClass("Frame") or BoxFrame
			local Box = Creator.New("TextBox", {
				Size = UDim2.fromScale(1, 1),
				FontFace = Creator.Font("Regular"),
				TextSize = 13,
				Text = self.Value,
				PlaceholderText = config.Placeholder or "",
				MultiLine = isTextarea,
				TextWrapped = isTextarea,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = isTextarea and Enum.TextYAlignment.Top or Enum.TextYAlignment.Center,
				ClearTextOnFocus = config.ClearTextOnFocus == true,
				Parent = BoxPadContainer,
				ThemeTag = {
					TextColor3 = "Text",
					PlaceholderColor3 = "TextFaint",
				},
			})

			function self:Set(text, silent)
				self.Value = tostring(text or "")
				Box.Text = self.Value
				if not silent then
					if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, self.Value)
					end
				end
			end

			function self:Get()
				return (Box and Box.Text) or self.Value
			end

			self.Box = Box

			function self:Reset()
				self:Set(self.Default, false)
			end

			Box.Focused:Connect(function()
				if self.Locked then
					Box:ReleaseFocus()
					return
				end
				if Creator.Theme then
					Motion.Play(BoxStroke, 0.16, {
						Color = Creator.Theme.Accent,
						Transparency = 0.35,
					}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "focus")
				end
			end)

			Box.FocusLost:Connect(function(enterPressed)
				Creator.SetThemeTag(BoxStroke, {
					Color = "InputBorder",
					Transparency = "InputBorderTransparency",
				}, true)

				local nextText = Box.Text
				local changed = nextText ~= self.Value
				self.Value = nextText
				if enterPressed or changed then
					if changed and not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, nextText, enterPressed)
					end
				end
			end)

			self.Frame = Wrap
			return self
		end

		return Input
	end

	__MODULES["src/elements/Keybind"] = function()
		-- Interactive Keybind capture pill (click to listen, Esc to cancel, OnPress trigger)

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local UserInputService = cloneref(game:GetService("UserInputService"))

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Keybind = {}

		local function resolveKeyCode(val)
			if typeof(val) == "EnumItem" and val.EnumType == Enum.KeyCode then
				return val
			end
			if type(val) == "string" then
				local map = {
					["Right Ctrl"] = Enum.KeyCode.RightControl,
					["Left Ctrl"] = Enum.KeyCode.LeftControl,
					["Right Shift"] = Enum.KeyCode.RightShift,
					["Left Shift"] = Enum.KeyCode.LeftShift,
					["Right Alt"] = Enum.KeyCode.RightAlt,
					["Left Alt"] = Enum.KeyCode.LeftAlt,
					["Esc"] = Enum.KeyCode.Escape,
					["Del"] = Enum.KeyCode.Delete,
				}
				if map[val] then
					return map[val]
				end
				local ok, enumItem = pcall(function()
					return Enum.KeyCode[val]
				end)
				if ok and enumItem then
					return enumItem
				end
			end
			return Enum.KeyCode.Unknown
		end

		local function formatKey(kc)
			if not kc or kc == Enum.KeyCode.Unknown then
				return "None"
			end
			local names = {
				RightControl = "Right Ctrl",
				LeftControl = "Left Ctrl",
				RightShift = "Right Shift",
				LeftShift = "Left Shift",
				RightAlt = "Right Alt",
				LeftAlt = "Left Alt",
				Escape = "Esc",
			}
			return names[kc.Name] or kc.Name
		end

		function Keybind.New(parent, config, order, window)
			config = config or {}
			local initialKc = resolveKeyCode(config.Value or config.Default or "G")

			local self = {
				__type = "Keybind",
				Title = config.Title or config.Label or "Keybind",
				KeyCode = initialKc,
				Default = initialKc,
				Listening = false,
				Callback = config.Callback,
				OnPress = config.OnPress,
			}

			local row = RowHelper.MakeRow(parent, config, 32, order, 110)

			local PillText = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				FontFace = Creator.Mono(),
				TextSize = 11,
				Text = formatKey(self.KeyCode),
				ThemeTag = { TextColor3 = "Text" },
			})

			local PillStroke = Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1)
			local Pill = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 28),
				Parent = row,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(7),
				PillStroke,
				Creator.Padding(0, 10, 0, 10),
				PillText,
			})

			Creator.BindHoverScale(Pill, Pill, 1.0, 0.94)
			Pill.MouseEnter:Connect(function()
				Creator.SetThemeTag(Pill, { BackgroundColor3 = "ControlHover" }, true)
			end)
			Pill.MouseLeave:Connect(function()
				Creator.SetThemeTag(Pill, { BackgroundColor3 = "ControlBg" }, true)
			end)

			local pulseActive = false
			local function stopPulse()
				pulseActive = false
				Motion.Cancel(PillStroke, "kpulse")
			end

			local function startPulse()
				if pulseActive or Motion.IsOff() then
					return
				end
				pulseActive = true
				task.spawn(function()
					while pulseActive and self.Listening and Pill.Parent do
						local tw = Motion.Play(PillStroke, 0.6, { Transparency = 0.72 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, "kpulse")
						if tw then
							tw.Completed:Wait()
						else
							task.wait(0.6)
						end
						if not pulseActive or not self.Listening then
							break
						end
						local tw2 = Motion.Play(PillStroke, 0.6, { Transparency = 0.15 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, "kpulse")
						if tw2 then
							tw2.Completed:Wait()
						else
							task.wait(0.6)
						end
					end
					pulseActive = false
				end)
			end

			local function stopListening(cancel)
				if not self.Listening then
					return
				end
				self.Listening = false
				stopPulse()
				if window and window.ListeningKeybind == self then
					window.ListeningKeybind = nil
				end
				Creator.SetThemeTag(PillStroke, {
					Color = "ControlBorder",
					Transparency = "ControlBorderTransparency",
				}, true)
				Creator.SetThemeTag(PillText, { TextColor3 = "Text" }, true)
				PillText.Text = formatKey(self.KeyCode)
				if not cancel then
					Motion.Pop(Pill, 0.94, 0.24, "kpop")
				end
			end

			function self:Set(kcOrName, silent)
				self.KeyCode = resolveKeyCode(kcOrName)
				PillText.Text = formatKey(self.KeyCode)
				if not silent then
					if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, self.KeyCode)
					end
				end
			end

			function self:Get()
				return self.KeyCode
			end

			function self:GetName()
				return self.KeyCode and self.KeyCode.Name or "Unknown"
			end

			function self:Reset()
				self:Set(self.Default, false)
			end

			Pill.Activated:Connect(function()
				if self.Locked or config.CanChange == false then
					return
				end
				if self.Listening then
					stopListening(true)
					return
				end
				if window and window.ListeningKeybind and window.ListeningKeybind._stop then
					window.ListeningKeybind._stop(true)
				end
				self.Listening = true
				if window then
					window.ListeningKeybind = self
				end
				PillText.Text = "Press a key…"
				if Creator.Theme then
					PillStroke.Color = Creator.Theme.Accent
					PillStroke.Transparency = 0.15
					PillText.TextColor3 = Creator.Theme.Accent
				end
				startPulse()
			end)
			self._stop = stopListening

			Creator.AddSignal(UserInputService.InputBegan, function(input, gameProcessed)
				if input.UserInputType ~= Enum.UserInputType.Keyboard then
					return
				end
				if self.Listening then
					if input.KeyCode == Enum.KeyCode.Escape then
						stopListening(true)
						return
					end
					if input.KeyCode ~= Enum.KeyCode.Unknown then
						self.KeyCode = input.KeyCode
						stopListening(false)
						if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
							window.ConfigManager:ScheduleAutoSave()
						end
						if self.Callback then
							Creator.SafeCallback(self.Callback, self.KeyCode)
						end
					end
					return
				end

				if not gameProcessed and not UserInputService:GetFocusedTextBox() and input.KeyCode == self.KeyCode then
					if self.OnPress then
						Creator.SafeCallback(self.OnPress, self.KeyCode)
					end
				end
			end)

			self.Frame = row
			return self
		end

		return Keybind
	end

	__MODULES["src/elements/Button"] = function()
		-- Full-width Button and multi-column Buttons row (Default / Primary / Danger)

		local Creator = __REQ("src/modules/Creator")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Button = {}

		function Button.New(parent, config, order, window)
			config = config or {}
			local title = config.Title or config.Label or "Button"
			local self = {
				__type = "Button",
				Title = title,
				Callback = config.Callback,
			}

			local btn, titleLbl = RowHelper.MakeStyledButton(parent, {
				Label = title,
				Desc = config.Desc or config.desc,
				Icon = config.Icon or config.icon,
				Variant = config.Variant or "Default",
				LayoutOrder = order or 1,
				Size = UDim2.new(1, 0, 0, 38),
			})

			btn.Activated:Connect(function()
				if self.Locked then
					return
				end
				if config.Toast and window then
					window:Toast(config.Toast)
				end
				if self.Callback then
					Creator.SafeCallback(self.Callback)
				end
			end)

			function self:SetTitle(newTitle)
				self.Title = tostring(newTitle or "")
				if titleLbl then
					titleLbl.Text = self.Title
				end
			end

			self.Frame = btn
			return self
		end

		function Button.NewRow(parent, config, order, window)
			config = config or {}
			local items = config.Buttons or config.Items or config
			local count = math.max(1, #items)
			local gap = 8
			local offset = (gap * (count - 1)) / count

			local wrap = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 38),
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			}, {
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, gap),
				}),
			})

			for idx, item in ipairs(items) do
				local btn = RowHelper.MakeStyledButton(wrap, {
					Label = item.Title or item.Label or "Button",
					Icon = item.Icon,
					Variant = item.Variant or "Default",
					LayoutOrder = idx,
					Size = UDim2.new(1 / count, -offset, 0, 38),
				})

				btn.Activated:Connect(function()
					local toastMsg = item.Toast or (item.Label and (item.Label .. " clicked"))
					if item.Toast and window then
						window:Toast(toastMsg)
					end
					if item.Callback then
						Creator.SafeCallback(item.Callback)
					end
				end)
			end

			return {
				__type = "Buttons",
				Frame = wrap,
			}
		end

		return Button
	end

	__MODULES["src/elements/Code"] = function()
		-- Code block card with filename header, Copy button, and horizontal scroll

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")
		local Icons = __REQ("src/modules/Icons")

		local Code = {}

		local function copyToClipboard(text)
			local fn = setclipboard or toclipboard or (Clipboard and Clipboard.set)
			if type(fn) == "function" then
				return pcall(fn, text)
			end
			return false
		end

		function Code.New(parent, config, order, window)
			config = config or {}
			local codeStr = tostring(config.Code or config.code or "")
			local title = config.Title or config.title or "Code"

			local self = {
				__type = "Code",
				Title = title,
				Code = codeStr,
				OnCopy = config.OnCopy,
			}

			local _, lineBreaks = codeStr:gsub("\n", "\n")
			local lineCount = math.max(1, lineBreaks + 1)
			local bodyHeight = math.clamp(lineCount * 17 + 22, 38, 220)

			local Block = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				ClipsDescendants = true,
				LayoutOrder = order or 1,
				Parent = parent,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(10),
				Creator.Stroke("CardBorder", "CardBorderTransparency", 1),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
				}),
			})

			-- Header bar
			local CopyIcon = Creator.Icon("copy", 13, "TextDim", { LayoutOrder = 1 })
			local CopyText = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				FontFace = Creator.Font("Medium"),
				TextSize = 11,
				Text = "Copy",
				LayoutOrder = 2,
				ThemeTag = { TextColor3 = "TextDim" },
			})
			local CopyStroke = Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1)

			local CopyBtn = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromScale(1, 0.5),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 26),
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(7),
				CopyStroke,
				Creator.Padding(0, 9, 0, 9),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 6),
				}),
				CopyIcon,
				CopyText,
			})

			local Head = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 36),
				LayoutOrder = 1,
				Parent = Block,
				ThemeTag = { BackgroundColor3 = "CodeHeadBg" },
			}, {
				Creator.Padding(0, 8, 0, 12),
				Creator.New("Frame", {
					Size = UDim2.new(1, -76, 1, 0),
					BackgroundTransparency = 1,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 7),
					}),
					Creator.Icon(config.Icon or "code", 14, "Accent", { LayoutOrder = 1 }),
					Creator.New("TextLabel", {
						Size = UDim2.new(1, -22, 1, 0),
						FontFace = Creator.Font("SemiBold"),
						TextSize = 12,
						Text = title,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						LayoutOrder = 2,
						ThemeTag = { TextColor3 = "TextDim" },
					}),
				}),
				CopyBtn,
			})

			-- Header bottom divider
			Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				LayoutOrder = 2,
				Parent = Block,
				ThemeTag = {
					BackgroundColor3 = "CardBorder",
					BackgroundTransparency = "CardBorderTransparency",
				},
			})

			local Scroll = Creator.New("ScrollingFrame", {
				Size = UDim2.new(1, 0, 0, bodyHeight),
				AutomaticCanvasSize = Enum.AutomaticSize.XY,
				CanvasSize = UDim2.new(0, 0, 0, 0),
				ScrollingDirection = Enum.ScrollingDirection.XY,
				ScrollBarThickness = 3,
				ScrollBarImageTransparency = 0.65,
				LayoutOrder = 3,
				Parent = Block,
				ThemeTag = { ScrollBarImageColor3 = "TextDim" },
			}, {
				Creator.Padding(11, 13, 11, 13),
			})

			local CodeLabel = Creator.New("TextLabel", {
				AutomaticSize = Enum.AutomaticSize.XY,
				FontFace = Creator.Mono(),
				TextSize = 12,
				LineHeight = 1.35,
				Text = codeStr,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				Parent = Scroll,
				ThemeTag = { TextColor3 = "TextDim" },
			})

			CopyBtn.MouseEnter:Connect(function()
				Creator.SetThemeTag(CopyBtn, { BackgroundColor3 = "ControlHover" }, true)
			end)
			CopyBtn.MouseLeave:Connect(function()
				Creator.SetThemeTag(CopyBtn, { BackgroundColor3 = "ControlBg" }, true)
			end)

			local copyGen = 0
			CopyBtn.Activated:Connect(function()
				local ok = copyToClipboard(self.Code)
				copyGen += 1
				local gen = copyGen

				Motion.Pop(CopyBtn, 0.94, 0.18, "cpop")
				Icons.Apply(CopyIcon, ok and "check" or "copy")
				CopyText.Text = ok and "Copied" or "Failed"
				if ok and Creator.Theme then
					Motion.Play(CopyIcon, 0.14, { ImageColor3 = Creator.Theme.Accent }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "cclr")
					Motion.Play(CopyText, 0.14, { TextColor3 = Creator.Theme.Accent }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "cclr")
					Motion.Play(CopyStroke, 0.14, { Color = Creator.Theme.Accent, Transparency = 0.45 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "cclr")
				end
				if self.OnCopy then
					Creator.SafeCallback(self.OnCopy, self.Code, ok)
				elseif ok and window then
					window:Toast("Copied " .. self.Title)
				end

				task.delay(1.6, function()
					if copyGen ~= gen or not CopyBtn.Parent then
						return
					end
					Icons.Apply(CopyIcon, "copy")
					CopyText.Text = "Copy"
					Creator.SetThemeTag(CopyIcon, { ImageColor3 = "TextDim" }, true)
					Creator.SetThemeTag(CopyText, { TextColor3 = "TextDim" }, true)
					Creator.SetThemeTag(CopyStroke, {
						Color = "ControlBorder",
						Transparency = "ControlBorderTransparency",
					}, true)
				end)
			end)

			function self:SetCode(newCode)
				self.Code = tostring(newCode or "")
				CodeLabel.Text = self.Code
			end

			self.Frame = Block
			return self
		end

		return Code
	end

	__MODULES["src/elements/Paragraph"] = function()
		-- Paragraph card block (icon badge + title + description + optional action buttons)

		local Creator = __REQ("src/modules/Creator")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Paragraph = {}

		function Paragraph.New(parent, config, order, window)
			config = config or {}
			local self = {
				__type = "Paragraph",
				Title = config.Title or config.title or "",
				Desc = config.Desc or config.desc or "",
			}

			local Wrap = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			}, {
				Creator.Padding(2, 0, 2, 0),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Vertical,
					Padding = UDim.new(0, 8),
				}),
			})

			local TitleLbl
			if self.Title ~= "" then
				local hasIcon = config.Icon or config.icon
				local head = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, hasIcon and 30 or 20),
					BackgroundTransparency = 1,
					LayoutOrder = 1,
					Parent = Wrap,
				}, {
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						VerticalAlignment = Enum.VerticalAlignment.Center,
						Padding = UDim.new(0, 9),
					}),
					hasIcon and Creator.New("Frame", {
						Size = UDim2.fromOffset(30, 30),
						LayoutOrder = 1,
						ThemeTag = { BackgroundColor3 = "ControlBg" },
					}, {
						Creator.Corner(8),
						Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
						Creator.Icon(hasIcon, 17, "Accent", {
							AnchorPoint = Vector2.new(0.5, 0.5),
							Position = UDim2.fromScale(0.5, 0.5),
						}),
					}) or nil,
				})

				TitleLbl = Creator.New("TextLabel", {
					Size = UDim2.new(1, hasIcon and -39 or 0, 1, 0),
					FontFace = Creator.Font("SemiBold"),
					TextSize = 14,
					Text = self.Title,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					LayoutOrder = 2,
					Parent = head,
					ThemeTag = { TextColor3 = "Text" },
				})
			end

			local DescLbl
			if self.Desc ~= "" then
				DescLbl = Creator.New("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					FontFace = Creator.Font("Regular"),
					TextSize = 13,
					LineHeight = 1.35,
					Text = self.Desc,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					Parent = Wrap,
					ThemeTag = { TextColor3 = "TextDim" },
				})
			end

			local buttons = config.Buttons or config.buttons
			if type(buttons) == "table" and #buttons > 0 then
				local btnWrap = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					LayoutOrder = 3,
					Parent = Wrap,
				}, {
					Creator.Padding(3, 0, 0, 0),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Horizontal,
						Wraps = true,
						Padding = UDim.new(0, 8),
					}),
				})

				for idx, item in ipairs(buttons) do
					local btn = RowHelper.MakeStyledButton(btnWrap, {
						Label = item.Title or item.Label or item.label or "Action",
						Icon = item.Icon or item.icon,
						IconSize = 14,
						Variant = item.Variant or item.variant or "Default",
						AutoWidth = true,
						Height = 34,
						TextSize = 13,
						PadX = 12,
						LayoutOrder = idx,
					})
					btn.Activated:Connect(function()
						if item.Toast and window then
							window:Toast(item.Toast)
						elseif item.toast and window then
							window:Toast(item.toast)
						end
						if item.Callback then
							Creator.SafeCallback(item.Callback)
						end
					end)
				end
			end

			function self:SetTitle(text)
				self.Title = tostring(text or "")
				if TitleLbl then
					TitleLbl.Text = self.Title
				end
			end

			function self:SetDesc(text)
				self.Desc = tostring(text or "")
				if DescLbl then
					DescLbl.Text = self.Desc
				end
			end

			self.Frame = Wrap
			return self
		end

		return Paragraph
	end

	__MODULES["src/elements/DisplayElements"] = function()
		-- Lightweight display elements: Label, Divider, Space, Info, Link, Note

		local Creator = __REQ("src/modules/Creator")
		local Motion = __REQ("src/modules/Motion")

		local Display = {}

		function Display.Label(parent, config, order)
			config = config or {}
			local text = config.Title or config.Label or config.Text or ""
			local lbl = Creator.New("TextLabel", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				FontFace = Creator.Font("SemiBold"),
				TextSize = 13,
				Text = text,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = order or 1,
				Parent = parent,
				ThemeTag = { TextColor3 = "Text" },
			})
			return { __type = "Label", Title = text, Frame = lbl, Set = function(_, t) lbl.Text = tostring(t or "") end }
		end

		function Display.Divider(parent, _config, order)
			local div = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				LayoutOrder = order or 1,
				Parent = parent,
				ThemeTag = {
					BackgroundColor3 = "Divider",
					BackgroundTransparency = "DividerTransparency",
				},
			})
			return { __type = "Divider", Frame = div }
		end

		function Display.Space(parent, config, order)
			config = config or {}
			local h = config.Size or config.Height or 8
			local sp = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, h),
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			})
			return { __type = "Space", Frame = sp }
		end

		function Display.Info(parent, config, order)
			config = config or {}
			local title = config.Title or config.Label or "Info"
			local value = tostring(config.Value or "")
			local isMono = config.Mono == true or config.mono == true

			local row = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
			})

			local left = Creator.New("TextLabel", {
				Size = UDim2.new(0.5, -6, 1, 0),
				FontFace = Creator.Font("Regular"),
				TextSize = 13,
				Text = title,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = row,
				ThemeTag = { TextColor3 = "TextDim" },
			})

			local right = Creator.New("TextLabel", {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0.5, -6, 1, 0),
				FontFace = isMono and Creator.Mono() or Creator.Font("Medium"),
				TextSize = isMono and 11.5 or 12.5,
				Text = value,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Parent = row,
				ThemeTag = { TextColor3 = isMono and "TextDim" or "Text" },
			})

			return {
				__type = "Info",
				Title = title,
				Frame = row,
				SetValue = function(_, v)
					right.Text = tostring(v or "")
				end,
				SetTitle = function(_, t)
					left.Text = tostring(t or "")
				end,
			}
		end

		function Display.Link(parent, config, order, window)
			config = config or {}
			local title = config.Title or config.Label or "Link"
			local hint = config.Hint or config.hint or ""

			local btn = Creator.New("TextButton", {
				Size = UDim2.new(1, 0, 0, 36),
				BackgroundTransparency = 1,
				LayoutOrder = order or 1,
				Parent = parent,
				ThemeTag = { BackgroundColor3 = "RowHover" },
			}, {
				Creator.Corner(8),
				Creator.Padding(0, 8, 0, 8),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 10),
				}),
				Creator.Icon(config.Icon or "chevron-right", 15, "TextFaint", { LayoutOrder = 1 }),
				Creator.New("TextLabel", {
					Size = UDim2.new(1, hint ~= "" and -105 or -35, 1, 0),
					FontFace = Creator.Font("Medium"),
					TextSize = 13,
					Text = title,
					TextXAlignment = Enum.TextXAlignment.Left,
					TextTruncate = Enum.TextTruncate.AtEnd,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "Text" },
				}),
				hint ~= "" and Creator.New("TextLabel", {
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromScale(0, 1),
					FontFace = Creator.Font("Regular"),
					TextSize = 12,
					Text = hint,
					LayoutOrder = 3,
					ThemeTag = { TextColor3 = "TextFaint" },
				}) or nil,
				Creator.Icon("chevron-right", 14, "TextFaint", { LayoutOrder = 4 }),
			})

			btn.MouseEnter:Connect(function()
				Motion.Play(btn, 0.14, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
			end)
			btn.MouseLeave:Connect(function()
				Motion.Play(btn, 0.14, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, "hover")
			end)
			btn.Activated:Connect(function()
				if config.Toast and window then
					window:Toast(config.Toast)
				elseif window and not config.Callback then
					window:Toast("Opening " .. title .. "...")
				end
				if config.Callback then
					Creator.SafeCallback(config.Callback)
				end
			end)

			return { __type = "Link", Title = title, Frame = btn }
		end

		function Display.Note(parent, config, order)
			config = config or {}
			local rawText = tostring(config.Text or config.text or config.Content or "")
			-- Convert simple HTML <b>...</b> from mockup data into Roblox RichText
			local richText = rawText:gsub("&", "&amp;"):gsub("<b>", "<b>"):gsub("</b>", "</b>")

			local box = Creator.New("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = order or 1,
				Parent = parent,
				ThemeTag = { BackgroundColor3 = "ControlBg" },
			}, {
				Creator.Corner(9),
				Creator.Stroke("CardBorder", "CardBorderTransparency", 1),
				Creator.Padding(10, 11, 10, 11),
				Creator.New("UIListLayout", {
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Top,
					Padding = UDim.new(0, 9),
				}),
				Creator.Icon(config.Icon or "info", 15, "Accent", { LayoutOrder = 1 }),
				Creator.New("TextLabel", {
					Size = UDim2.new(1, -24, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					RichText = true,
					FontFace = Creator.Font("Regular"),
					TextSize = 12,
					LineHeight = 1.35,
					Text = richText,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
					LayoutOrder = 2,
					ThemeTag = { TextColor3 = "TextDim" },
				}),
			})

			return { __type = "Note", Title = rawText:gsub("<[^>]+>", ""), Frame = box }
		end

		return Display
	end

	__MODULES["src/elements/Colorpicker"] = function()
		-- Colorpicker element with Overlay SV pad, Hue slider, Transparency bar, and Hex input

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local UserInputService = cloneref(game:GetService("UserInputService"))

		local Creator = __REQ("src/modules/Creator")
		local RowHelper = __REQ("src/elements/RowHelper")

		local Colorpicker = {}

		local function findScrollingAncestor(obj)
			local cur = obj.Parent
			while cur do
				if cur:IsA("ScrollingFrame") then
					return cur
				end
				cur = cur.Parent
			end
			return nil
		end

		function Colorpicker.New(parent, config, order, window)
			config = config or {}
			local initColor = config.Default or config.Value or Color3.fromHex("#8b5cf6")
			if type(initColor) == "string" then
				initColor = Color3.fromHex(initColor)
			end
			local hasAlpha = config.Transparency ~= nil
			local initAlpha = config.Transparency or 0

			local h0, s0, v0 = initColor:ToHSV()
			local self = {
				__type = "Colorpicker",
				Title = config.Title or config.Label or "Color",
				Color = initColor,
				Transparency = initAlpha,
				Default = initColor,
				DefaultTransparency = initAlpha,
				H = h0,
				S = s0,
				V = v0,
				IsOpen = false,
				Callback = config.Callback,
			}

			local row = RowHelper.MakeRow(parent, config, 32, order, 56)

			local Swatch = Creator.New("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, 0, 0.5, 0),
				Size = UDim2.fromOffset(40, 24),
				BackgroundColor3 = self.Color,
				Parent = row,
			}, {
				Creator.Corner(7),
				Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
			})

			local ActiveMenu = nil

			local function closeMenu()
				if not self.IsOpen then
					return
				end
				self.IsOpen = false
				if ActiveMenu then
					ActiveMenu:Destroy()
					ActiveMenu = nil
				end
			end

			local function updateSwatch()
				Swatch.BackgroundColor3 = self.Color
				Swatch.BackgroundTransparency = math.clamp(self.Transparency or 0, 0, 0.85)
			end
			updateSwatch()

			function self:Set(color, alpha, silent)
				if type(alpha) == "boolean" then
					silent = alpha
					alpha = nil
				end
				if type(color) == "string" then
					local ok, parsed = pcall(Color3.fromHex, color)
					if not ok or not parsed then
						return
					end
					color = parsed
				elseif typeof(color) ~= "Color3" then
					return
				end
				self.Color = color
				self.Transparency = math.clamp(alpha ~= nil and alpha or self.Transparency or 0, 0, 1)
				self.H, self.S, self.V = color:ToHSV()
				updateSwatch()
				if not silent then
					if not (config.IgnoreConfig or config.ignoreConfig) and window and window.ConfigManager then
						window.ConfigManager:ScheduleAutoSave()
					end
					if self.Callback then
						Creator.SafeCallback(self.Callback, self.Color, self.Transparency)
					end
				end
			end

			function self:Get()
				return self.Color, self.Transparency
			end

			function self:Reset()
				self:Set(self.Default, self.DefaultTransparency, false)
			end

			local function bindPadDrag(btn, onSample)
				local dragging = false
				local activeInput = nil
				local lockedScroll = nil
				local prevScroll = true

				local function sample(pos)
					local absPos = btn.AbsolutePosition
					local absSize = btn.AbsoluteSize
					local rx = math.clamp((pos.X - absPos.X) / math.max(1, absSize.X), 0, 1)
					local ry = math.clamp((pos.Y - absPos.Y) / math.max(1, absSize.Y), 0, 1)
					onSample(rx, ry)
				end

				local c1 = btn.InputBegan:Connect(function(input)
					if dragging then
						return
					end
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						dragging = true
						activeInput = input
						lockedScroll = findScrollingAncestor(row)
						if lockedScroll then
							prevScroll = lockedScroll.ScrollingEnabled
							lockedScroll.ScrollingEnabled = false
						end
						sample(input.Position)
					end
				end)
				local c2 = UserInputService.InputChanged:Connect(function(input)
					if not dragging then
						return
					end
					local match = (activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseMovement)
						or (activeInput.UserInputType == Enum.UserInputType.Touch and input == activeInput)
					if match then
						sample(input.Position)
					end
				end)
				local c3 = UserInputService.InputEnded:Connect(function(input)
					if not dragging then
						return
					end
					if input == activeInput or (activeInput.UserInputType == Enum.UserInputType.MouseButton1 and input.UserInputType == Enum.UserInputType.MouseButton1) then
						dragging = false
						activeInput = nil
						if lockedScroll and lockedScroll.Parent then
							lockedScroll.ScrollingEnabled = prevScroll
						end
						lockedScroll = nil
					end
				end)
				btn.Destroying:Connect(function()
					c1:Disconnect()
					c2:Disconnect()
					c3:Disconnect()
				end)
			end

			local function openMenu()
				closeMenu()
				self.IsOpen = true

				local menuW, menuH = 220, hasAlpha and 242 or 214
				local menu = Creator.New("Frame", {
					Size = UDim2.fromOffset(menuW, menuH),
					ZIndex = 70,
					Parent = window.Overlay.Container,
					ThemeTag = { BackgroundColor3 = "PopoverBg" },
				}, {
					Creator.Corner(12),
					Creator.Stroke("PopoverBorder", "PopoverBorderTransparency", 1),
					Creator.Padding(10, 10, 10, 10),
					Creator.New("UIListLayout", {
						FillDirection = Enum.FillDirection.Vertical,
						Padding = UDim.new(0, 8),
					}),
				})
				ActiveMenu = menu

				-- SV Canvas
				local SVPad = Creator.New("TextButton", {
					Size = UDim2.new(1, 0, 0, 128),
					BackgroundColor3 = Color3.fromHSV(self.H, 1, 1),
					Text = "",
					ClipsDescendants = true,
					LayoutOrder = 1,
					Parent = menu,
				}, {
					Creator.Corner(8),
					Creator.New("Frame", {
						Size = UDim2.fromScale(1, 1),
						BackgroundColor3 = Color3.new(1, 1, 1),
					}, {
						Creator.New("UIGradient", {
							Rotation = 0,
							Transparency = NumberSequence.new(0, 1),
						}),
					}),
					Creator.New("Frame", {
						Size = UDim2.fromScale(1, 1),
						BackgroundColor3 = Color3.new(0, 0, 0),
					}, {
						Creator.New("UIGradient", {
							Rotation = 90,
							Transparency = NumberSequence.new(1, 0),
						}),
					}),
				})

				local SVKnob = Creator.New("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(self.S, 1 - self.V),
					Size = UDim2.fromOffset(14, 14),
					BackgroundColor3 = self.Color,
					ZIndex = 3,
					Parent = SVPad,
				}, {
					Creator.Corner(999),
					Creator.New("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2 }),
				})

				-- Hue Bar (18px for comfortable thumb grab)
				local HueBar = Creator.New("TextButton", {
					Size = UDim2.new(1, 0, 0, 18),
					BackgroundColor3 = Color3.new(1, 1, 1),
					Text = "",
					LayoutOrder = 2,
					Parent = menu,
				}, {
					Creator.Corner(999),
					Creator.New("UIGradient", {
						Color = ColorSequence.new({
							ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
							ColorSequenceKeypoint.new(1 / 6, Color3.fromRGB(255, 255, 0)),
							ColorSequenceKeypoint.new(2 / 6, Color3.fromRGB(0, 255, 0)),
							ColorSequenceKeypoint.new(3 / 6, Color3.fromRGB(0, 255, 255)),
							ColorSequenceKeypoint.new(4 / 6, Color3.fromRGB(0, 0, 255)),
							ColorSequenceKeypoint.new(5 / 6, Color3.fromRGB(255, 0, 255)),
							ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
						}),
					}),
				})

				local HueKnob = Creator.New("Frame", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(self.H, 0.5),
					Size = UDim2.fromOffset(16, 16),
					BackgroundColor3 = Color3.new(1, 1, 1),
					Parent = HueBar,
				}, {
					Creator.Corner(999),
					Creator.New("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5 }),
				})

				local AlphaBar, AlphaKnob, AlphaGrad
				if hasAlpha then
					AlphaGrad = Creator.New("UIGradient", {
						Color = ColorSequence.new(self.Color, self.Color),
						Transparency = NumberSequence.new(0, 1),
					})
					AlphaBar = Creator.New("TextButton", {
						Name = "AlphaBar",
						Size = UDim2.new(1, 0, 0, 16),
						BackgroundColor3 = Color3.new(1, 1, 1),
						Text = "",
						LayoutOrder = 3,
						Parent = menu,
					}, {
						Creator.Corner(999),
						Creator.Stroke("ControlBorder", "ControlBorderTransparency", 1),
						AlphaGrad,
					})
					AlphaKnob = Creator.New("Frame", {
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(self.Transparency, 0.5),
						Size = UDim2.fromOffset(14, 14),
						BackgroundColor3 = Color3.new(1, 1, 1),
						Parent = AlphaBar,
					}, {
						Creator.Corner(999),
						Creator.New("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1.5 }),
					})
				end

				-- Hex Box
				local HexWrap = Creator.New("Frame", {
					Size = UDim2.new(1, 0, 0, 30),
					LayoutOrder = hasAlpha and 4 or 3,
					Parent = menu,
					ThemeTag = { BackgroundColor3 = "InputBg" },
				}, {
					Creator.Corner(7),
					Creator.Stroke("InputBorder", "InputBorderTransparency", 1),
					Creator.Padding(0, 8, 0, 8),
				})
				local HexBox = Creator.New("TextBox", {
					Size = UDim2.fromScale(1, 1),
					FontFace = Creator.Mono(),
					TextSize = 12,
					Text = "#" .. self.Color:ToHex(),
					TextXAlignment = Enum.TextXAlignment.Left,
					Parent = HexWrap,
					ThemeTag = { TextColor3 = "Text" },
				})

				local function syncMenu()
					local pure = Color3.fromHSV(self.H, 1, 1)
					SVPad.BackgroundColor3 = pure
					SVKnob.Position = UDim2.fromScale(self.S, 1 - self.V)
					SVKnob.BackgroundColor3 = self.Color
					HueKnob.Position = UDim2.fromScale(self.H, 0.5)
					if AlphaBar and AlphaKnob and AlphaGrad then
						AlphaGrad.Color = ColorSequence.new(self.Color, self.Color)
						AlphaKnob.Position = UDim2.fromScale(self.Transparency, 0.5)
					end
					if not HexBox:IsFocused() then
						HexBox.Text = "#" .. self.Color:ToHex()
					end
				end

				bindPadDrag(SVPad, function(rx, ry)
					self.S = rx
					self.V = 1 - ry
					self:Set(Color3.fromHSV(self.H, self.S, self.V), self.Transparency, false)
					syncMenu()
				end)

				bindPadDrag(HueBar, function(rx)
					self.H = math.clamp(rx, 0, 0.9999)
					self:Set(Color3.fromHSV(self.H, self.S, self.V), self.Transparency, false)
					syncMenu()
				end)

				if AlphaBar then
					bindPadDrag(AlphaBar, function(rx)
						self:Set(self.Color, math.clamp(rx, 0, 1), false)
						syncMenu()
					end)
				end

				HexBox.FocusLost:Connect(function()
					local ok, parsed = pcall(Color3.fromHex, HexBox.Text)
					if ok and parsed then
						self:Set(parsed, self.Transparency, false)
						syncMenu()
					else
						HexBox.Text = "#" .. self.Color:ToHex()
					end
				end)

				window.Overlay:Open(self, closeMenu, true)
				window.Overlay:PositionMenu(menu, Swatch, menuW, menuH, true)
			end

			Creator.BindHoverScale(Swatch, Swatch, 1.05, 0.94)
			Swatch.Activated:Connect(function()
				if self.Locked then
					return
				end
				if self.IsOpen then
					window.Overlay:Close()
				else
					openMenu()
				end
			end)

			self.Frame = row
			return self
		end

		return Colorpicker
	end

	__MODULES["src/elements/init"] = function()
		-- Element factory loader attaching all builders onto SectionCard and lazy TabPage, plus ConfigManager & Palette hooks

		local Toggle = __REQ("src/elements/Toggle")
		local Slider = __REQ("src/elements/Slider")
		local Dropdown = __REQ("src/elements/Dropdown")
		local Input = __REQ("src/elements/Input")
		local Keybind = __REQ("src/elements/Keybind")
		local Button = __REQ("src/elements/Button")
		local Code = __REQ("src/elements/Code")
		local Paragraph = __REQ("src/elements/Paragraph")
		local Display = __REQ("src/elements/DisplayElements")
		local Colorpicker = __REQ("src/elements/Colorpicker")
		local RowHelper = __REQ("src/elements/RowHelper")
		local ConfigUI = __REQ("src/config/ConfigUI")

		local ElementsLoader = {}

		local Builders = {
			Toggle = function(container, cfg, order, window)
				return Toggle.New(container, cfg, order, window)
			end,
			Slider = function(container, cfg, order, window)
				return Slider.New(container, cfg, order, window)
			end,
			Dropdown = function(container, cfg, order, window)
				return Dropdown.New(container, cfg, order, window)
			end,
			Select = function(container, cfg, order, window)
				cfg = cfg or {}
				cfg.Multi = false
				return Dropdown.New(container, cfg, order, window)
			end,
			MultiSelect = function(container, cfg, order, window)
				cfg = cfg or {}
				cfg.Multi = true
				return Dropdown.New(container, cfg, order, window)
			end,
			Input = function(container, cfg, order, window)
				return Input.New(container, cfg, order, window)
			end,
			Keybind = function(container, cfg, order, window)
				return Keybind.New(container, cfg, order, window)
			end,
			Button = function(container, cfg, order, window)
				return Button.New(container, cfg, order, window)
			end,
			Buttons = function(container, cfg, order, window)
				return Button.NewRow(container, cfg, order, window)
			end,
			Code = function(container, cfg, order, window)
				return Code.New(container, cfg, order, window)
			end,
			Paragraph = function(container, cfg, order, window)
				return Paragraph.New(container, cfg, order, window)
			end,
			Colorpicker = function(container, cfg, order, window)
				return Colorpicker.New(container, cfg, order, window)
			end,
			Label = function(container, cfg, order)
				return Display.Label(container, cfg, order)
			end,
			Divider = function(container, cfg, order)
				return Display.Divider(container, cfg, order)
			end,
			Space = function(container, cfg, order)
				return Display.Space(container, cfg, order)
			end,
			Info = function(container, cfg, order)
				return Display.Info(container, cfg, order)
			end,
			Link = function(container, cfg, order, window)
				return Display.Link(container, cfg, order, window)
			end,
			Note = function(container, cfg, order)
				return Display.Note(container, cfg, order)
			end,
		}

		local SchemaMap = {
			toggle = "Toggle",
			slider = "Slider",
			select = "Select",
			multiselect = "MultiSelect",
			dropdown = "Dropdown",
			input = "Input",
			keybind = "Keybind",
			button = "Button",
			buttons = "Buttons",
			code = "Code",
			paragraph = "Paragraph",
			colorpicker = "Colorpicker",
			label = "Label",
			divider = "Divider",
			space = "Space",
			info = "Info",
			link = "Link",
			note = "Note",
		}

		local SaveableTypes = {
			Toggle = true,
			Slider = true,
			Dropdown = true,
			Input = true,
			Keybind = true,
			Colorpicker = true,
		}

		local function registerElement(section, tab, window, methodName, cfg, el)
			table.insert(section.Elements, el)
			table.insert(tab.Elements, el)
			table.insert(window.AllElements, el)

			if el and el.Frame then
				RowHelper.AttachLock(el, el.Frame, (cfg and (cfg.Locked == true or cfg.locked == true)) == true)
			end
			if el then
				if not el.SetValue and el.Set then
					el.SetValue = el.Set
				end
				if not el.GetValue and el.Get then
					el.GetValue = el.Get
				end
			end

			local ignored = (cfg and (cfg.IgnoreConfig == true or cfg.ignoreConfig == true)) or (section and section.IgnoreConfig == true)
			el._ignoreConfig = ignored == true
			local elType = el.__type or methodName

			if not el._ignoreConfig and window.ConfigManager and SaveableTypes[elType] then
				local flag = cfg and (cfg.Flag or cfg.flag)
				if type(flag) ~= "string" or flag == "" then
					local rawTitle = (cfg and (cfg.Title or cfg.Label or cfg.title or cfg.label)) or el.Title
					if type(rawTitle) == "string" and rawTitle ~= "" then
						flag = string.format("%s::%s::%s::%s", tostring(tab.Title or "Tab"), tostring(section.Title or "Section"), tostring(elType), rawTitle)
					else
						flag = string.format("%s::%s::%s::#%d", tostring(tab.Title or "Tab"), tostring(section.Title or "Section"), tostring(elType), tonumber(section._elOrder) or 1)
					end
				end
				if window.ConfigManager.Flags and window.ConfigManager.Flags[flag] then
					flag = flag .. "::#" .. tostring(section._elOrder or 1)
				end
				el.Flag = flag
				window.ConfigManager:Register(flag, el)
			end

			if window.Palette and methodName ~= "Divider" and methodName ~= "Space" then
				local title = (cfg and (cfg.Title or cfg.Label or cfg.title or cfg.label)) or el.Title
				if not title and methodName == "Buttons" and cfg and type(cfg.Buttons or cfg.buttons) == "table" then
					local parts = {}
					for _, b in ipairs(cfg.Buttons or cfg.buttons) do
						table.insert(parts, b.Title or b.Label or b.label or "")
					end
					title = table.concat(parts, ", ")
				end
				if not title and methodName == "Note" and cfg then
					title = tostring(cfg.Text or cfg.text or ""):gsub("<[^>]+>", "")
				end
				if title and title ~= "" then
					window.Palette:RegisterItem({
						Type = "row",
						Tab = tab,
						Section = section,
						Label = title,
						Icon = (cfg and (cfg.Icon or cfg.icon)) or "sliders-horizontal",
						Hint = string.format("%s · %s", tab.Title or "Tab", methodName),
						Keywords = string.format("%s %s %s %s", title, section.Title or "", tab.Title or "", methodName),
					})
				end
			end
		end

		function ElementsLoader.Attach(section, container, tab, window)
			section._elOrder = section._elOrder or 0
			for methodName, builder in pairs(Builders) do
				section[methodName] = function(secSelf, cfg)
					cfg = cfg or {}
					if secSelf.IgnoreConfig and cfg.IgnoreConfig == nil and cfg.ignoreConfig == nil then
						cfg.IgnoreConfig = true
					end
					secSelf._elOrder += 1
					local el = builder(container, cfg, secSelf._elOrder, window)
					registerElement(secSelf, tab, window, methodName, cfg, el)
					return el
				end
			end
			section.ConfigUI = function(secSelf, opts)
				return ConfigUI.Build(window, secSelf, opts)
			end
			section.ConfigManager = section.ConfigUI
		end

		function ElementsLoader.AttachLazyTab(tab, ensureDefaultSection, window)
			for methodName in pairs(Builders) do
				tab[methodName] = function(_tabSelf, cfg)
					local sec = ensureDefaultSection()
					return sec[methodName](sec, cfg)
				end
			end
			tab.ConfigUI = function(tabSelf, opts)
				return ConfigUI.Build(window, tabSelf, opts)
			end
			tab.ConfigManager = tab.ConfigUI
		end

		function ElementsLoader.BuildByType(section, rawType, cfg)
			local methodName = SchemaMap[tostring(rawType or ""):lower()]
			if methodName and section[methodName] then
				return section[methodName](section, cfg)
			end
			return nil
		end

		return ElementsLoader
	end

	__MODULES["src/init"] = function()
		-- Sodium UI Library Entry Point (WindUI-style modular Luau architecture + 1:1 Mockup design)

		local cloneref = (cloneref or clonereference or function(inst)
			return inst
		end)

		local CoreGui = cloneref(game:GetService("CoreGui"))
		local Players = cloneref(game:GetService("Players"))

		local Themes = __REQ("src/themes/init")
		local Icons = __REQ("src/modules/Icons")
		local Motion = __REQ("src/modules/Motion")
		local ViewportScaler = __REQ("src/modules/ViewportScaler")
		local Creator = __REQ("src/modules/Creator")

		local WindowInit = __REQ("src/components/window/init")
		local Dialog = __REQ("src/components/window/Dialog")
		local ElementsLoader = __REQ("src/elements/init")

		local ProtectGui = protectgui or (syn and syn.protect_gui) or function() end

		local SodiumUI = {
			Version = "1.0.0",
			Creator = Creator,
			Themes = Themes,
			Icons = Icons,
			Motion = Motion,
			Window = nil,
			ScreenGui = nil,
		}

		local function canParentGuiTo(target)
			if typeof(target) ~= "Instance" then
				return false
			end
			local ok = pcall(function()
				local probe = Instance.new("ScreenGui")
				probe.Name = "_DuckXProbe"
				probe.Parent = target
				local child = Instance.new("Frame")
				child.Parent = probe
				probe:Destroy()
			end)
			return ok
		end

		local function resolveGuiParent()
			if type(gethui) == "function" then
				local ok, hui = pcall(gethui)
				if ok and canParentGuiTo(hui) then
					return hui
				end
			end
			if canParentGuiTo(CoreGui) then
				return CoreGui
			end
			local lp = Players.LocalPlayer
			return lp and lp:WaitForChild("PlayerGui") or CoreGui
		end

		function SodiumUI:AddIcons(packName, iconTable)
			Icons.AddIcons(packName, iconTable)
		end

		function SodiumUI:SetIconsType(packName)
			Icons.SetIconsType(packName)
		end

		function SodiumUI:PreloadIcons(packName)
			return Icons.Preload(packName)
		end

		function SodiumUI:AddTheme(themeTable)
			return Themes.AddTheme(themeTable)
		end

		function SodiumUI:SetTheme(themeName)
			if self.Window then
				self.Window:SetTheme(themeName)
			else
				Creator.SetTheme(Themes.BuildActive(themeName, "Purple"), false)
			end
		end

		function SodiumUI:SetAccent(accentInput)
			if self.Window then
				self.Window:SetAccent(accentInput)
			end
		end

		function SodiumUI:SetMotion(mode)
			if self.Window then
				self.Window:SetMotion(mode)
			else
				Motion.SetMode(mode)
			end
		end

		function SodiumUI:SetUIScale(scale)
			if self.Window and self.Window.Scaler then
				self.Window.Scaler:SetManualScale(scale)
			end
		end

		function SodiumUI:Toast(message, duration)
			if self.Window then
				self.Window:Toast(message, duration)
			end
		end

		function SodiumUI:Notify(config)
			if self.Window then
				return self.Window:Notify(config)
			end
			return nil
		end

		function SodiumUI:Popup(config)
			config = config or {}
			if self.Window and not self.Window.Destroyed and self.Window.Frame then
				return self.Window:Dialog(config)
			end

			if not Creator.Theme then
				Creator.SetTheme(Themes.BuildActive("Dark", "Purple"), false)
			end

			local parentGui = resolveGuiParent()
			local popupGui = Creator.New("ScreenGui", {
				Name = "DuckXPopupGui",
				IgnoreGuiInset = true,
				ScreenInsets = Enum.ScreenInsets.None,
				DisplayOrder = 150,
				ResetOnSpawn = false,
				ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			})
			pcall(ProtectGui, popupGui)
			popupGui.Parent = parentGui

			local root = Creator.New("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Parent = popupGui,
			})

			local wrappedCfg = {}
			for k, v in pairs(config) do
				wrappedCfg[k] = v
			end
			local origOnClose = config.OnClose
			wrappedCfg.OnClose = function()
				if popupGui and popupGui.Parent then
					popupGui:Destroy()
				end
				if origOnClose then
					Creator.SafeCallback(origOnClose)
				end
			end

			return Dialog.Show(root, wrappedCfg)
		end
		SodiumUI.Dialog = SodiumUI.Popup

		function SodiumUI:Destroy()
			if self.Window then
				self.Window:Destroy()
				self.Window = nil
			end
			if self.ScreenGui and self.ScreenGui.Parent then
				self.ScreenGui:Destroy()
			end
			self.ScreenGui = nil
		end

		local function getSharedEnv()
			if type(getgenv) == "function" then
				local ok, env = pcall(getgenv)
				if ok and type(env) == "table" then
					return env
				end
			end
			return _G
		end

		local function destroyPreviousInstances(self, guiName, parentGui)
			if self.Window and not self.Window.Destroyed then
				pcall(function()
					self.Window:Destroy()
				end)
			end

			local env = getSharedEnv()
			local prevWin = env.__DuckXUI_ActiveWindow
			if prevWin and prevWin ~= self.Window and not prevWin.Destroyed and type(prevWin.Destroy) == "function" then
				pcall(function()
					prevWin:Destroy()
				end)
			end
			env.__DuckXUI_ActiveWindow = nil

			local prevGui = env.__DuckXUI_ActiveGui
			if prevGui and typeof(prevGui) == "Instance" and prevGui.Parent then
				pcall(function()
					prevGui:Destroy()
				end)
			end
			env.__DuckXUI_ActiveGui = nil

			-- Sweep all possible UI containers so no duplicate ScreenGui can ever remain
			local roots = { parentGui }
			if type(gethui) == "function" then
				local ok, hui = pcall(gethui)
				if ok and typeof(hui) == "Instance" then
					table.insert(roots, hui)
				end
			end
			pcall(function()
				table.insert(roots, CoreGui)
			end)
			local lp = Players.LocalPlayer
			if lp then
				local pg = lp:FindFirstChild("PlayerGui")
				if pg then
					table.insert(roots, pg)
				end
			end

			for _, root in ipairs(roots) do
				if typeof(root) == "Instance" then
					local okCh, children = pcall(function()
						return root:GetChildren()
					end)
					if okCh and type(children) == "table" then
						for _, child in ipairs(children) do
							local okHit = false
							pcall(function()
								okHit = child:IsA("ScreenGui") and child.Name == guiName
							end)
							if okHit then
								pcall(function()
									child:Destroy()
								end)
							end
						end
					end
				end
			end
		end

		function SodiumUI:CreateWindow(config)
			config = config or {}

			local parentGui = config.Parent or resolveGuiParent()
			local guiName = config.GuiName or "DuckXUI"

			-- Strictly prevent overlapping UIs: destroy any old instance from this or prior executions
			destroyPreviousInstances(self, guiName, parentGui)

			local screenGui = Creator.New("ScreenGui", {
				Name = guiName,
				IgnoreGuiInset = true,
				ScreenInsets = Enum.ScreenInsets.None,
				DisplayOrder = config.DisplayOrder or 100,
				ResetOnSpawn = false,
				ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			})
			pcall(ProtectGui, screenGui)
			screenGui.Parent = parentGui
			self.ScreenGui = screenGui

			Creator.Debug = config.Debug == true
			Creator.OnDebugError = function(err)
				if self.Window then
					self.Window:Notify({
						Title = "Duck X Debug Error",
						Content = err,
						Icon = "triangle-alert",
						Duration = 6,
					})
				end
			end

			local scaler = ViewportScaler.New({
				BaseWidth = config.BaseWidth or 780,
				BaseHeight = config.BaseHeight or 520,
				PortraitWidth = config.PortraitWidth or 500,
				PortraitHeight = config.PortraitHeight or 720,
				AutoScale = config.AutoScale ~= false,
				AutoDPI = config.AutoDPI ~= false,
				AdaptivePortrait = config.AdaptivePortrait ~= false,
				ManualScale = config.UIScale or 1,
			})

			local window = WindowInit.New(self, screenGui, scaler, nil, ElementsLoader, config)
			self.Window = window

			local env = getSharedEnv()
			env.__DuckXUI_ActiveWindow = window
			env.__DuckXUI_ActiveGui = screenGui

			local origDestroy = window.Destroy
			function window:Destroy()
				if env.__DuckXUI_ActiveWindow == window then
					env.__DuckXUI_ActiveWindow = nil
				end
				if env.__DuckXUI_ActiveGui == screenGui then
					env.__DuckXUI_ActiveGui = nil
				end
				return origDestroy(self)
			end

			if config.Open == false then
				window:Close()
			else
				-- Focus the current UI instance
				screenGui.Enabled = true
				if window.Frame and not window.KeyLocked then
					window.Frame.Visible = true
				end
			end

			return window
		end

		return SodiumUI
	end

	return __REQ("src/init")
end)()

-- ============================================================
-- Application / Hub Script (Ready to run & customize below)
-- ============================================================

-- Saimai Roleplay: Auto Farm Hub (Duck X / Sodium UI Library)
-- Library: C:\Users\Administrator\Downloads\My Project\Sodium Hub\Sodium_UI_Library

-- Using bundled DuckXUI initialized above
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
	Theme = "Dark",
	Accent = "Purple",
	Motion = "Full",
	ToggleKey = Enum.KeyCode.RightShift,
	Anonymous = true,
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
					pcall(function()
						FarmSellRemote:InvokeServer("sell", id, sellAmt)
					end)
					task.wait(0.05)
				end
			end
		end
	else
		local okAll, sellAllRes = pcall(function()
			return FarmSellRemote:InvokeServer("sellAll", "ore")
		end)

		-- Fallback: sell any remaining ore items individually
		if okAll and type(sellAllRes) == "table" and sellAllRes.state and type(sellAllRes.state.items) == "table" then
			for _, item in ipairs(sellAllRes.state.items) do
				if item.cat == "ore" and (tonumber(item.owned) or 0) > 0 then
					pcall(function()
						FarmSellRemote:InvokeServer("sell", item.id, "all")
					end)
					task.wait(0.05)
				end
			end
		elseif not (okAll and type(sellAllRes) == "table" and sellAllRes.ok) then
			for _, id in ipairs(ORE_IDS) do
				if AutoFarm_Count(id) > 0 then
					pcall(function()
						FarmSellRemote:InvokeServer("sell", id, "all")
					end)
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
	LocalPlayer:SetAttribute("SaimaiVendingOpen", false)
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
	local okSt, vSt = pcall(function() return VendingReq:InvokeServer("state") end)
	if okSt and type(vSt) == "table" then
		if type(vSt.cash) == "number" then cash = vSt.cash end
		if type(vSt.bank) == "number" then bank = vSt.bank end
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
	return true, account, balance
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
	local okOpen, accountOrErr, balance = openNearestVending(VendingReq, { requireEnabled = true }, math.max(20, minCost))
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
			return VendingReq:InvokeServer("buy", cart, account, false)
		end)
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
	pcall(function() FarmSellRemote:InvokeServer("sellAll", "fish") end)
	for _, id in ipairs(FISH_IDS) do
		if AutoFarm_Count(id) > 0 then
			pcall(function() FarmSellRemote:InvokeServer("sell", id, "all") end)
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

	local okOpen, accountOrErr, balance = openNearestVending(VendingReq, { requireEnabled = true }, COKE_PRICE)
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
		return VendingReq:InvokeServer("buy", { { id = "Coke", qty = qty } }, account, false)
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
-- 7B. AUTO TRANSFER (EXACT BANK CHECK + KEEP >= 10,000)
-- ============================================================
local TRANSFER_MIN_KEEP = 10000
local transferPlayerMap = {}
local transferBusy = false
local transferSliderRef = nil
local transferDropdownRef = nil

local function AutoTransfer_BuildPlayerList()
	local labels = {}
	local map = {}
	for _, pl in ipairs(Players:GetPlayers()) do
		if pl ~= LocalPlayer then
			local label = string.format("%s (@%s)", pl.DisplayName, pl.Name)
			map[label] = {
				userId = pl.UserId,
				name = pl.Name,
				displayName = pl.DisplayName,
				label = label,
			}
			table.insert(labels, label)
		end
	end
	table.sort(labels)
	transferPlayerMap = map
	return labels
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

local function AutoTransfer_TryOnce()
	if not (AutoState.autoTransfer and running) then
		return false, "disabled"
	end
	if transferBusy then
		return false, "busy"
	end
	transferBusy = true
	local okRun, resOk, resErr = pcall(function()
		if transferDropdownRef and transferDropdownRef.Get then
			local liveLbl = transferDropdownRef:Get()
			if type(liveLbl) == "string" and transferPlayerMap[liveLbl] then
				AutoState.transferTarget = transferPlayerMap[liveLbl]
			end
		end
		if transferSliderRef and transferSliderRef.Get then
			local liveAmt = tonumber(transferSliderRef:Get())
			if liveAmt then
				AutoState.transferAmount = math.floor(liveAmt)
			end
		end

		local target = AutoState.transferTarget
		if type(target) ~= "table" or not target.userId then
			return false, "no_target"
		end
		if not Players:GetPlayerByUserId(target.userId) then
			return false, "target_left"
		end

		local threshold = math.floor(tonumber(AutoState.transferAmount) or 0)
		if threshold < 0 then
			return false, "invalid_threshold"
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

		-- Trigger only when bank > slider threshold, then transfer all excess keeping exactly 10,000 in bank
		if bank <= threshold or bank <= TRANSFER_MIN_KEEP then
			return false, "below_threshold_or_10k"
		end

		local feePct = (bankCfg and tonumber(bankCfg.TransferFeePercent)) or 0
		local rawExcess = bank - TRANSFER_MIN_KEEP
		local amount = (feePct <= 0) and rawExcess or math.floor(rawExcess / (1 + feePct / 100))
		amount = math.min(amount, maxPerTx)
		local fee = feePct <= 0 and 0 or math.ceil(amount * feePct / 100)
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
		if not (AutoState.autoTransfer and running) then
			return false, "disabled"
		end

		local okLk, lk = pcall(function()
			return bankReq:InvokeServer("lookup", "user", tostring(target.userId))
		end)
		if not (okLk and type(lk) == "table" and lk.found == true and lk.token and lk.userId) then
			return false, "lookup_failed"
		end

		task.wait(0.32)
		if not (AutoState.autoTransfer and running) then
			return false, "disabled"
		end

		AutoState.lastTransferAt = os.clock()
		local okTx, tx = pcall(function()
			return bankReq:InvokeServer("transfer", lk.token, lk.userId, amount, "")
		end)
		if okTx and type(tx) == "table" and tx.ok == true then
			local win = getgenv and getgenv().__DuckXUI_ActiveWindow
			if win and win.Toast then
				win:Toast(("โอน $%s ให้ @%s สำเร็จ"):format(AutoFarm_FormatNumber(amount), tostring(target.name)))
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

-- ============================================================
-- 8. DUCK X UI INTEGRATION
-- ============================================================
local Window = getgenv and getgenv().__DuckXUI_ActiveWindow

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

	local MainSec = GeneralTab:Section({ Title = "Auto Farm", Icon = "zap", Column = 1 })

	MainSec:Dropdown({
		Title = "Select Farm",
		Values = { "Fishing", "Ore" },
		Value = "Ore",
		Clearable = false,
		SearchBarEnabled = false,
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
		SearchBarEnabled = false,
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

	local TransferSec = GeneralTab:Section({ Title = "Auto Transfer", Icon = "send", Column = 1 })

	local SelectPlayerDD = TransferSec:Dropdown({
		Title = "Select Player",
		Values = AutoTransfer_BuildPlayerList(),
		Value = nil,
		Clearable = true,
		AllowNone = true,
		SearchBarEnabled = true,
		Flag = "AutoTransferPlayer",
		Callback = function(val)
			if type(val) == "string" and transferPlayerMap[val] then
				AutoState.transferTarget = transferPlayerMap[val]
			else
				AutoState.transferTarget = nil
			end
		end,
	})
	transferDropdownRef = SelectPlayerDD

	local function refreshTransferPlayers()
		local prevLabel = AutoState.transferTarget and AutoState.transferTarget.label
		local labels = AutoTransfer_BuildPlayerList()
		if SelectPlayerDD and SelectPlayerDD.Refresh then
			SelectPlayerDD:Refresh(labels)
		end
		if prevLabel and not transferPlayerMap[prevLabel] then
			AutoState.transferTarget = nil
			if SelectPlayerDD and SelectPlayerDD.Set then
				SelectPlayerDD:Set(nil, true)
			end
		end
	end

	table.insert(connections, Players.PlayerAdded:Connect(function()
		task.defer(refreshTransferPlayers)
	end))
	table.insert(connections, Players.PlayerRemoving:Connect(function()
		task.defer(refreshTransferPlayers)
	end))

	transferSliderRef = TransferSec:Slider({
		Title = "Amount Money",
		Min = 1000,
		Max = 1000000,
		Default = 50000,
		Step = 1000,
		Unit = "$",
		Flag = "AutoTransferAmount",
		Callback = function(val)
			AutoState.transferAmount = math.floor(tonumber(val) or 0)
		end,
	})

	TransferSec:Toggle({
		Title = "Auto Transfer",
		Value = false,
		Flag = "AutoTransferEnabled",
		Callback = function(on)
			AutoState.autoTransfer = (on == true)
			if AutoState.autoTransfer then
				task.spawn(AutoTransfer_TryOnce)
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

	local WebhookSec = MiscTab:Section({ Title = "Webhook", Icon = "send", Column = 1 })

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

	local OptSec = SettingsTab:Section({ Title = "UI Options", Icon = "sliders", Column = 2 })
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

	local KeysSec = SettingsTab:Section({ Title = "Keybinds", Icon = "keyboard", Column = 2 })
	KeysSec:Keybind({
		Title = "Open / Hide Menu",
		Value = "Right Shift",
		Flag = "MenuToggleKey",
		Callback = function(kc)
			if Window.SetToggleKey then
				Window:SetToggleKey(kc)
			end
		end,
	})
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

-- Periodic Auto Transfer loop (exact bank check + keep >= 10k)
task.spawn(function()
	while running do
		if AutoState.autoTransfer then
			pcall(AutoTransfer_TryOnce)
			task.wait(1.5)
		else
			task.wait(0.35)
		end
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

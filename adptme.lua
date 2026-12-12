-- Adopt Me Visual Control Panel (Cleaned + Recent Trade)

-- ==================== OWNED RUNTIME & CLEANUP ====================
local Runtime = {
	Alive = true,
	Connections = {},
	Threads = {},
	Hooks = {},
	Cleanups = {},
	CleanupErrors = {},
	NativeTask = task,
	Instances = setmetatable({}, { __mode = "k" }),
}

function Runtime:OwnInstance(instance)
	self.Instances[instance] = true
	return instance
end

function Runtime:OnShutdown(callback)
	table.insert(self.Cleanups, callback)
end

function Runtime:CaptureHooks(target, keys)
	local records = {}
	for _, key in ipairs(keys) do
		table.insert(records, { target = target, key = key, original = target[key] })
	end
	return records
end

function Runtime:SealHooks(records)
	for _, record in ipairs(records) do
		record.installed = record.target[record.key]
		table.insert(self.Hooks, record)
	end
end

function Runtime:OwnHooks(target, originals)
	for key, original in pairs(originals) do
		table.insert(self.Hooks, { target = target, key = key, original = original, installed = target[key] })
	end
end

function Runtime:RunTask(mode, seconds, callback, ...)
	if not self.Alive then return nil end
	local thread = coroutine.create(function(...)
		local ok, err = xpcall(callback, debug.traceback, ...)
		self.Threads[coroutine.running()] = nil
		if not ok and self.Alive then
			warn("[AdoptMe Visual] " .. tostring(err))
		end
	end)
	self.Threads[thread] = true
	if mode == "delay" then
		self.NativeTask.delay(seconds, thread, ...)
	else
		self.NativeTask[mode](thread, ...)
	end
	return thread
end

function Runtime:Connect(signal, callback)
	for connection in pairs(self.Connections) do
		if not connection.Connected then
			self.Connections[connection] = nil
		end
	end
	local connection = signal:Connect(function(...)
		if self.Alive then
			self:RunTask("spawn", nil, callback, ...)
		end
	end)
	self.Connections[connection] = true
	return connection
end

function Runtime:Shutdown()
	if not self.Alive then return end
	self.Alive = false
	for connection in pairs(self.Connections) do
		pcall(function() connection:Disconnect() end)
	end
	table.clear(self.Connections)

	for thread in pairs(self.Threads) do
		if thread ~= coroutine.running() then
			pcall(self.NativeTask.cancel, thread)
		end
	end
	table.clear(self.Threads)

	for i = #self.Cleanups, 1, -1 do
		local ok, err = pcall(self.Cleanups[i])
		if not ok then
			table.insert(self.CleanupErrors, tostring(err))
		end
	end

	for instance in pairs(self.Instances) do
		pcall(function() instance:Destroy() end)
	end
	table.clear(self.Instances)

	for i = #self.Hooks, 1, -1 do
		local record = self.Hooks[i]
		if record.target[record.key] == record.installed then
			record.target[record.key] = record.original
		end
	end
	table.clear(self.Cleanups)
	table.clear(self.Hooks)

	if _G.CartiAdmRuntime == self then
		_G.CartiAdmRuntime = nil
	end
end

if _G.CartiAdmRuntime then
	assert(type(_G.CartiAdmRuntime.Shutdown) == "function", "An older build is running. Rejoin once before loading this update.")
	_G.CartiAdmRuntime:Shutdown()
end
_G.CartiAdmRuntime = Runtime

Runtime.GlobalHooks = Runtime:CaptureHooks(getfenv(), {
	"CreateFakePlayerCharacterFromPARTNER_NAME", "GetKindPet", "OpenProfile", "BlockPlayer",
	"setActiveTab", "createSettingRow", "updatePartnerFromUsername", "makePartnerAccept",
	"makePartnerUnaccept", "partnerBox", "partnerStroke", "spectatorBox",
})
Runtime.SharedHooks = Runtime:CaptureHooks(_G, { "fakePlayerIds", "EmojiSystem" })
Runtime.ExportHooks = Runtime:CaptureHooks((getgenv and getgenv()) or _G, {
	"CartiHubRemoveTransferredLocalPets", "CartiHubAddReceivedFakeTradePets", "CartiHubAdoptMeLocalPetHooks",
})

local task = {
	wait = Runtime.NativeTask.wait,
	spawn = function(callback, ...) return Runtime:RunTask("spawn", nil, callback, ...) end,
	defer = function(callback, ...) return Runtime:RunTask("defer", nil, callback, ...) end,
	delay = function(seconds, callback, ...) return Runtime:RunTask("delay", seconds, callback, ...) end,
	cancel = Runtime.NativeTask.cancel,
}

-- ==================== SERVICES & GAME MODULES ====================
Runtime.Services = {
	Players = game:GetService("Players"),
	ReplicatedStorage = game:GetService("ReplicatedStorage"),
	RunService = game:GetService("RunService"),
	UserInputService = game:GetService("UserInputService"),
	TweenService = game:GetService("TweenService"),
	HttpService = game:GetService("HttpService"),
	Chat = game:GetService("Chat"),
}

local Players = Runtime.Services.Players
local ReplicatedStorage = Runtime.Services.ReplicatedStorage
local RunService = Runtime.Services.RunService
local UserInputService = Runtime.Services.UserInputService
local TweenService = Runtime.Services.TweenService
local HttpService = Runtime.Services.HttpService
local LocalPlayer = Players.LocalPlayer

pcall(function()
	setthreadidentity(2)
end)

local fakePlayerIds = {}
_G.fakePlayerIds = fakePlayerIds

task.spawn(function()
	task.wait(0.1)
	local SettingsHelper = require(ReplicatedStorage:WaitForChild("Fsys")).load("SettingsHelper")
	local origGetSetting = SettingsHelper.get_setting_server
	SettingsHelper.get_setting_server = function(target, settingName, ...)
		if type(target) == "table" and target.UserId then
			if fakePlayerIds[target.UserId] then return false end
			if not Players:GetPlayerByUserId(target.UserId) then return false end
		end
		local args = { ... }
		local ok, res = pcall(function()
			return origGetSetting(target, settingName, table.unpack(args))
		end)
		return ok and res or false
	end
	Runtime:OwnHooks(SettingsHelper, { get_setting_server = origGetSetting })
end)

task.spawn(function()
	task.wait(0.1)
	local FamilyHelper = require(ReplicatedStorage:WaitForChild("Fsys")).load("FamilyHelper")
	local orig1 = FamilyHelper.are_friends_family
	local orig2 = FamilyHelper.is_my_friend_or_family
	local orig3 = FamilyHelper.are_family_because_friends
	local orig4 = FamilyHelper.is_my_family_because_friend

	FamilyHelper.are_friends_family = function(p1, p2)
		if (type(p1) == "table" and fakePlayerIds[p1.UserId]) or (type(p2) == "table" and fakePlayerIds[p2.UserId]) then
			return false
		end
		return orig1(p1, p2)
	end
	FamilyHelper.is_my_friend_or_family = function(p)
		if type(p) == "table" and fakePlayerIds[p.UserId] then return false end
		return orig2(p)
	end
	FamilyHelper.are_family_because_friends = function(p1, p2)
		if (type(p1) == "table" and fakePlayerIds[p1.UserId]) or (type(p2) == "table" and fakePlayerIds[p2.UserId]) then
			return false
		end
		return orig3(p1, p2)
	end
	FamilyHelper.is_my_family_because_friend = function(p)
		if type(p) == "table" and fakePlayerIds[p.UserId] then return false end
		return orig4(p)
	end

	Runtime:OwnHooks(FamilyHelper, {
		are_friends_family = orig1,
		is_my_friend_or_family = orig2,
		are_family_because_friends = orig3,
		is_my_family_because_friend = orig4,
	})
end)

local loadModule = require(ReplicatedStorage:WaitForChild("Fsys")).load
Runtime.Modules = {
	UIManager = loadModule("UIManager"),
	ClientData = loadModule("ClientData"),
	TableUtil = loadModule("TableUtil"),
	RouterClient = loadModule("RouterClient"),
	InventoryDB = loadModule("InventoryDB"),
	animationManager = loadModule("AnimationManager"),
	ColorThemeManager = loadModule("ColorThemeManager"),
}

local UIManager = Runtime.Modules.UIManager
local ClientData = Runtime.Modules.ClientData
local TableUtil = Runtime.Modules.TableUtil
local RouterClient = Runtime.Modules.RouterClient
local InventoryDB = Runtime.Modules.InventoryDB
local ColorThemeManager = Runtime.Modules.ColorThemeManager
local AnimationManager = Runtime.Modules.animationManager

if UIManager.wait_for_initialization then
	UIManager:wait_for_initialization()
else
	task.wait(2)
end

Runtime.Apps = {
	TradeApp = UIManager.apps.TradeApp,
	BackpackApp = UIManager.apps.BackpackApp,
	DialogApp = UIManager.apps.DialogApp,
	HintApp = UIManager.apps.HintApp,
	SettingsApp = UIManager.apps.SettingsApp,
	PlayerProfileApp = UIManager.apps.PlayerProfileApp,
	TradeHistoryApp = UIManager.apps.TradeHistoryApp,
	TradePreviewApp = UIManager.apps.TradePreviewApp,
}

local TradeApp = Runtime.Apps.TradeApp
local BackpackApp = Runtime.Apps.BackpackApp
local HintApp = Runtime.Apps.HintApp
local DialogApp = Runtime.Apps.DialogApp
local TradeHistoryApp = Runtime.Apps.TradeHistoryApp
local PlayerProfileApp = Runtime.Apps.PlayerProfileApp

if not TradeApp then return end

local NegotiationFrame = LocalPlayer.PlayerGui.TradeApp.Frame.NegotiationFrame

local function setFriendBadge(isFriend)
	NegotiationFrame.FriendHighlight.Visible = isFriend
	NegotiationFrame.FriendBorder.Visible = isFriend
	NegotiationFrame.Header.PartnerFrame.NameLabel.FriendLabel.Visible = isFriend
	local color = ColorThemeManager.lookup(isFriend and "background" or "saturated")
	NegotiationFrame.Header.PartnerFrame.ProfileIcon.ImageColor3 = color
	NegotiationFrame.Header.PartnerFrame.NameLabel.TextColor3 = color
	NegotiationFrame.Header.PartnerFrame.Icon.Visible = isFriend
	NegotiationFrame.Header.PartnerFrame.Icon.Image = "rbxassetid://84667805159408"
end

local DownloadClient = loadModule("DownloadClient")
local petModelCache = {}

local function getPetModel(petKind)
	if petModelCache[petKind] then
		return petModelCache[petKind]:Clone()
	end
	local ok, model = pcall(function()
		local promise = DownloadClient.promise_download_copy("Pets", petKind)
		return promise and promise:expect() or nil
	end)
	if ok and model then
		petModelCache[petKind] = model
		return model:Clone()
	end
	warn("Failed to download pet model for:", petKind)
	return nil
end

-- ==================== PET VALUE SYSTEM ====================
local petKindToName = {}
for category, items in pairs(InventoryDB) do
	if category == "pets" then
		for id, petInfo in pairs(items) do
			petKindToName[id] = petInfo.name
		end
	end
end

local fallbackValues = {
	["Bat Dragon"] = { name = "Bat Dragon", ["rvalue - nopotion"] = 503, ["rvalue - fly&ride"] = 491, ["nvalue - fly&ride"] = 1280, ["mvalue - fly&ride"] = 3620 },
	["Shadow Dragon"] = { name = "Shadow Dragon", ["rvalue - nopotion"] = 473, ["rvalue - fly&ride"] = 331, ["nvalue - fly&ride"] = 777, ["mvalue - fly&ride"] = 1950 },
	["Giraffe"] = { name = "Giraffe", ["rvalue - nopotion"] = 230, ["rvalue - fly&ride"] = 220, ["nvalue - fly&ride"] = 536, ["mvalue - fly&ride"] = 1870 },
	["Frost Dragon"] = { name = "Frost Dragon", ["rvalue - nopotion"] = 181, ["rvalue - fly&ride"] = 170, ["nvalue - fly&ride"] = 361, ["mvalue - fly&ride"] = 1050 },
	["Owl"] = { name = "Owl", ["rvalue - nopotion"] = 144, ["rvalue - fly&ride"] = 142, ["nvalue - fly&ride"] = 389, ["mvalue - fly&ride"] = 1430 },
	["Parrot"] = { name = "Parrot", ["rvalue - nopotion"] = 112.5, ["rvalue - fly&ride"] = 111.5, ["nvalue - fly&ride"] = 242, ["mvalue - fly&ride"] = 840 },
	["Crow"] = { name = "Crow", ["rvalue - nopotion"] = 93, ["rvalue - fly&ride"] = 92.5, ["nvalue - fly&ride"] = 233, ["mvalue - fly&ride"] = 920 },
	["Evil Unicorn"] = { name = "Evil Unicorn", ["rvalue - nopotion"] = 80.5, ["rvalue - fly&ride"] = 80, ["nvalue - fly&ride"] = 174, ["mvalue - fly&ride"] = 670 },
	["Cow"] = { name = "Cow", ["rvalue - nopotion"] = 23, ["rvalue - fly&ride"] = 25.5, ["nvalue - fly&ride"] = 58.5, ["mvalue - fly&ride"] = 212 },
	["Turtle"] = { name = "Turtle", ["rvalue - nopotion"] = 20, ["rvalue - fly&ride"] = 22.5, ["nvalue - fly&ride"] = 48.5, ["mvalue - fly&ride"] = 128.5 },
	["Unicorn"] = { name = "Unicorn", ["rvalue - nopotion"] = 3, ["rvalue - fly&ride"] = 4, ["nvalue - fly&ride"] = 15, ["mvalue - fly&ride"] = 44 },
}

Runtime.ValueSource = "fallback snapshot"
local function fetchLatestValues()
	local ok, res = pcall(function()
		return request({
			Url = "https://elvebredd.com/api/pets/get-latest",
			Method = "GET",
			Headers = { ["Accept"] = "*/*", ["User-Agent"] = "Mozilla/5.0" },
		})
	end)
	if ok and res and res.Success then
		local okJson, decoded = pcall(function() return HttpService:JSONDecode(res.Body) end)
		if okJson and decoded and decoded.pets then
			local okPets, petsTable = pcall(function() return HttpService:JSONDecode(decoded.pets) end)
			if okPets and petsTable and next(petsTable) then
				Runtime.ValueSource = "API snapshot"
				return petsTable
			end
		end
	end
	Runtime.ValueSource = "fallback snapshot"
	return fallbackValues
end

local valuesByName = {}
local latestRawValues = fetchLatestValues()
for _, entry in pairs(latestRawValues) do
	if type(entry) == "table" and entry.name then
		valuesByName[entry.name] = entry
	end
end

local function getPetValue(petKind, props)
	local name = petKindToName[petKind] or petKind
	local info = valuesByName[name]
	if not info then return nil end

	local tier = props.mega_neon and "mvalue" or (props.neon and "nvalue" or "rvalue")
	local suffix = (props.rideable and props.flyable) and " - fly&ride"
		or (props.rideable and " - ride")
		or (props.flyable and " - fly")
		or " - nopotion"

	return tonumber(info[tier .. suffix] or info[tier])
end

local function parseProfilePages(rawData)
	if not rawData then return nil end
	local parsed = { pages = {}, stickers = {}, properties = rawData.properties or {} }
	if rawData.pages then
		for _, page in ipairs(rawData.pages) do
			local idx = page.page_index
			parsed.stickers[idx] = page.stickers
			parsed.pages[idx] = {}
			if page.widgets then
				for _, widget in ipairs(page.widgets) do
					parsed.pages[idx][widget.slot] = widget.data
				end
			end
		end
	end
	return parsed
end

local function extractProfilePets(parsedProfile)
	local list = {}
	if parsedProfile and parsedProfile.pages then
		for _, page in pairs(parsedProfile.pages) do
			for _, slotData in pairs(page) do
				if slotData.widget_kind == "collection" and slotData.widget_data and slotData.widget_data.items then
					for _, item in ipairs(slotData.widget_data.items) do
						local props = item.properties or {}
						table.insert(list, {
							kind = item.kind,
							properties = props,
							displayName = petKindToName[item.kind] or item.kind,
							value = getPetValue(item.kind, props),
							isMega = props.mega_neon or false,
							isNeon = props.neon or false,
							isFly = props.flyable or false,
							isRide = props.rideable or false,
						})
					end
				end
			end
		end
	end
	return list
end

local function formatValue(val)
	if val == nil then return "Unknown" end
	if val >= 1000000 then
		return string.format("%.2fM", val / 1000000)
	elseif val >= 1000 then
		return string.format("%.1fK", val / 1000)
	elseif val >= 100 then
		return string.format("%.0f", val)
	else
		return string.format("%.1f", val)
	end
end

local FetchProfileRemote = RouterClient.get("PlayerProfileAPI/FetchProfile")

-- ==================== CONFIG & STATE ====================
local Config = {
	PARTNER_NAME = "endeavor3313",
	PARTNER_USER_ID = 987654321,
	AUTO_ACCEPT_DELAY = 0.2,
	AUTO_CONFIRM_DELAY = 0.3,
	SPECTATOR_COUNT = 4,
	SPECTATOR_VARIATION_MIN = -1,
	SPECTATOR_VARIATION_MAX = 2,
	AUTO_SPECTATE_ENABLED = false,
	AUTO_SPECTATE_INTERVAL = 1.5,
	AUTO_PARTNER = true,
	NEGOTIATION_LOCK = 5,
	CONFIRMATION_LOCK_PER_ITEM = 3,
	SHOW_TRADE_REQUEST = true,
	TRADE_REQUEST_DELAY = 0,
	ADD_PET_REQUEST_DELAY = 0.5,
	SPAWN_FAKE_PLAYER_WITH_RANDOM_PET = false,
	FAKE_PLAYER_ACCEPT_TRADE_REQUEST = 2,
	CHAT_MESSAGES = {
		"Tysm ! 💗💗", "Thank you", "Trusted TY ❤️", "Can i play also", "Can i spin this pet", "Please respin 🥺",
		"Spin again plss 😔", "Please guys follow", "Pls both ill cry 😢", "My dp neon giraffe", "My dp is bat dragon",
		"Can i get mega pet", "Change last 2 pets", "Add or i will decline", "Add more pets",
		"You are under 😂", "Do mega exotics",
	},
	SHOW_VERIFIED_FRIEND = false,
	FRIEND_PARTNER = true,
	REMOVE_PARTNER_PETS_ON_CONFIRM = false,
}

local baseSpectatorCount = Config.SPECTATOR_COUNT

local function getRandomizedSpectators()
	local delta = math.random(Config.SPECTATOR_VARIATION_MIN, Config.SPECTATOR_VARIATION_MAX)
	return math.max(0, baseSpectatorCount + delta)
end

local TradeState = {
	active = false,
	trade = nil,
	lastTradePartner = nil, -- Enregistre le dernier partenaire de trade (style "Recent Trade")
	isAddingItem = false,
	partnerActionPending = false,
	originalFunctions = {},
	tradeCompleting = false,
	scamWarningShown = true,
	originalDialogFunction = nil,
	blockedTradeRequests = {},
	tradeHistory = {},
	addedTradeIds = {},
	pendingTradeRequest = false,
	canShowTradeRequest = true,
	tradeRequestBlocked = false,
	removePartnerPetsOnConfirm = false,
	isMockTradeDialog = false,
	generation = 0,
}

local PetFlagsState = {
	activeFlags = { F = false, R = false, N = false, M = false },
	validPetNames = {},
	validPetNamesClean = {},
}

local highTierPets = {
	"Shadow Dragon", "Bat Dragon", "Frost Dragon", "Giraffe", "Owl",
	"Parrot", "Crow", "Evil Unicorn",
}

local featuredPets = {
	"Shadow Dragon", "Bat Dragon", "Frost Dragon", "Giraffe", "Owl", "Parrot", "Crow",
	"Evil Unicorn", "Arctic Reindeer", "Dalmatian", "Turtle", "Kangaroo", "Peppermint Penguin",
	"Strawberry Shortcake Bat Dragon", "Chocolate Chip Bat Dragon", "Cow", "Mini Pig",
}

local presetUsernames = {
	"aliceroblox6166", "DIVAHOLIC", "iiicristianxx_o", "Darcie_epic", "banan_bartek1234",
	"s18amg", "Chicken_nuggitx23817", "RmSbx_x", "siqnnaz", "Nidaanurr7", "Kkiraly",
	"daisydoo_billy", "youssefsalah135", "aurivxs", "princeplay", "sofysofy986353",
	"heaseung008800112277",
}

local function pickRandomHighTierPet()
	return highTierPets[math.random(1, #highTierPets)]
end

for _, petInfo in pairs(InventoryDB.pets or {}) do
	table.insert(PetFlagsState.validPetNames, petInfo.name)
	table.insert(PetFlagsState.validPetNamesClean, petInfo.name:lower():gsub("%s+", ""))
end

local function hasTradeLicense(player)
	if not player then return false end
	local ok, hasLicense = pcall(function()
		if TradeApp and TradeApp._check_if_player_has_trade_license then
			return TradeApp:_check_if_player_has_trade_license(player)
		end
		local res = RouterClient.get("TradeAPI/GetTradeLicenseStatus"):InvokeServer(player.UserId)
		return res and res.has_license == true
	end)
	return ok and hasLicense or true
end

local function backupTradeFunctions()
	local keys = {
		"_get_local_trade_state", "_overwrite_local_trade_state", "_change_local_trade_state",
		"_get_my_offer", "_get_partner_offer", "_get_my_player", "_get_partner",
		"_get_current_trade_stage", "_on_accept_pressed", "_on_confirm_pressed",
		"_on_unaccept_pressed", "_decline_trade", "_add_item_to_my_offer",
		"_remove_item_from_my_offer", "_lock_trade_for_appropriate_time", "_get_lock_time",
		"refresh_all", "_evaluate_trade_fairness", "_show_scam_victim_warning", "_show_scam_perpetrator_warning",
	}
	for _, fnName in ipairs(keys) do
		if TradeApp[fnName] then
			TradeState.originalFunctions[fnName] = TradeApp[fnName]
		end
	end
	if TradeHistoryApp then
		if TradeHistoryApp._get_trade_history then
			TradeState.originalGetTradeHistory = TradeHistoryApp._get_trade_history
		end
		if TradeHistoryApp.report_scam then
			TradeState.originalReportScam = TradeHistoryApp.report_scam
		end
	end
end
backupTradeFunctions()

local function createFakePlayer(realPlayer)
	local name = realPlayer and realPlayer.Name or Config.PARTNER_NAME
	local displayName = realPlayer and realPlayer.DisplayName or Config.PARTNER_NAME
	local userId = realPlayer and realPlayer.UserId or Config.PARTNER_USER_ID

	local fake = {
		Name = name,
		DisplayName = displayName,
		UserId = userId,
		ClassName = "Player",
		Character = nil,
		Team = nil,
		TeamColor = BrickColor.new("White"),
		Neutral = true,
		AccountAge = 365,
		MembershipType = Enum.MembershipType.None,
		CharacterAdded = Instance.new("BindableEvent"),
		CharacterRemoving = Instance.new("BindableEvent"),
	}

	Runtime:OnShutdown(function()
		fake.CharacterAdded:Destroy()
		fake.CharacterRemoving:Destroy()
	end)

	return setmetatable(fake, {
		__index = function(t, k)
			if k == "Parent" then return Players end
			if k == "IsA" then
				return function(_, className)
					return className == "Player" or className == "Instance"
				end
			end
			if k == "GetAttribute" or k == "FindFirstChild" or k == "WaitForChild" then
				return function() return nil end
			end
			return rawget(t, k)
		end,
		__tostring = function() return name end,
		__eq = function(a, b)
			if type(b) == "table" then
				return rawget(a, "UserId") == rawget(b, "UserId")
			end
			return false
		end,
	})
end

local currentFakePartner = createFakePlayer()

local function buildMockTrade(realPlayer)
	local partner = realPlayer and createFakePlayer(realPlayer) or currentFakePartner
	local licensed = realPlayer and hasTradeLicense(realPlayer) or true
	return {
		trade_id = "MOCK_" .. tick(),
		sender = LocalPlayer,
		recipient = partner,
		sender_offer = { items = {}, player_name = LocalPlayer.Name, negotiated = false, confirmed = false },
		recipient_offer = { items = {}, player_name = Config.PARTNER_NAME, negotiated = false, confirmed = false },
		current_stage = "negotiation",
		offer_version = 1,
		sender_has_trade_license = true,
		recipient_has_trade_license = licensed,
		busy_indicators = {},
		subscriber_count = Config.SPECTATOR_COUNT,
	}
end

local function recordHistory(trade)
	return {
		trade_id = trade.trade_id,
		timestamp = os.time(),
		sender_user_id = LocalPlayer.UserId,
		sender_name = LocalPlayer.Name,
		sender_items = TableUtil.deep_copy(trade.sender_offer.items),
		recipient_user_id = trade.recipient.UserId,
		recipient_name = Config.PARTNER_NAME,
		recipient_items = TableUtil.deep_copy(trade.recipient_offer.items),
		reported = false,
		reverted = nil,
	}
end

local function pushHistory(record)
	if TradeState.addedTradeIds[record.trade_id] then return end
	TradeState.addedTradeIds[record.trade_id] = true
	table.insert(TradeState.tradeHistory, record)
	if record.recipient_name and record.recipient_name ~= "" then
		TradeState.lastTradePartner = record.recipient_name
	end
end

-- ==================== TRADE SESSION HELPERS ====================
TradeState.invalidate = function()
	TradeState.generation += 1
	TradeState.partnerActionPending = false
	TradeState.isAddingItem = false
	TradeState.tradeCompleting = false
	TradeState.addingPartnerItem = false
	if TradeState.trade then
		TradeState.trade.busy_indicators = {}
	end
end

TradeState.capture = function()
	local trade = TradeState.trade
	return {
		id = trade and trade.trade_id,
		generation = TradeState.generation,
		version = trade and trade.offer_version,
	}
end

TradeState.isCurrent = function(token, checkVersion)
	local trade = TradeState.trade
	return Runtime.Alive
		and TradeState.active
		and trade ~= nil
		and trade.trade_id == token.id
		and TradeState.generation == token.generation
		and (not checkVersion or trade.offer_version == token.version)
end

TradeState.isLocked = function()
	return TradeApp.lock_countdown and TradeApp.lock_countdown.is_going and TradeApp.lock_countdown:is_going()
end

TradeState.resetOffer = function(clearItems)
	if not TradeState.active or not TradeState.trade then return end
	TradeState.invalidate()
	local trade = TradeState.trade
	for _, offer in ipairs({ trade.sender_offer, trade.recipient_offer }) do
		if clearItems then offer.items = {} end
		offer.negotiated, offer.confirmed = false, false
	end
	trade.current_stage = "negotiation"
	trade.offer_version += 1
	TradeApp:_overwrite_local_trade_state(trade)
	if clearItems and BackpackApp.reset_hidden_item_tag then
		BackpackApp:reset_hidden_item_tag("TradeApp")
	end
	if TradeApp._lock_trade_for_appropriate_time then
		TradeApp:_lock_trade_for_appropriate_time()
	end
end

local flushBlockedRequests

TradeState.finishIfReady = function()
	local trade = TradeState.trade
	if not TradeState.active
		or not trade
		or trade.current_stage ~= "confirmation"
		or TradeState.tradeCompleting
		or not trade.sender_offer.confirmed
		or not trade.recipient_offer.confirmed
		or TradeState.isLocked()
	then
		return false
	end

	local token = TradeState.capture()
	TradeState.tradeCompleting = token

	task.spawn(function()
		local ok, err = xpcall(function()
			if TradeApp._set_confirmation_arrow_rotating then
				TradeApp:_set_confirmation_arrow_rotating(true)
			end
			task.wait(3)
			if not TradeState.isCurrent(token, true) then return end

			local completed = TradeState.trade
			if completed.current_stage ~= "confirmation"
				or not completed.sender_offer.confirmed
				or not completed.recipient_offer.confirmed
			then
				return
			end

			-- Sauvegarde du dernier partenaire pour "Recent Trade"
			TradeState.lastTradePartner = Config.PARTNER_NAME

			local history = recordHistory(completed)
			local transferred = {}
			for _, item in ipairs(completed.sender_offer.items) do
				if item.carti_hub_local_pet then
					transferred[item.unique] = true
				end
			end

			local exports = (getgenv and getgenv()) or _G
			TradeState.invalidate()
			TradeState.active, TradeState.trade = false, nil
			TradeState.canShowTradeRequest, TradeState.tradeRequestBlocked = true, false
			TradeApp.local_trade_state = nil

			if BackpackApp.reset_hidden_item_tag then
				BackpackApp:reset_hidden_item_tag("TradeApp")
			end
			UIManager.set_app_visibility("TradeApp", false)
			pushHistory(history)

			if exports.CartiHubRemoveTransferredLocalPets then
				exports.CartiHubRemoveTransferredLocalPets(transferred)
			end
			if exports.CartiHubAddReceivedFakeTradePets then
				exports.CartiHubAddReceivedFakeTradePets(completed.recipient_offer.items)
			end
			if HintApp then
				HintApp:hint({ text = "The trade was successful!", length = 5, overridable = true })
			end
		end, debug.traceback)

		if TradeState.tradeCompleting == token then
			TradeState.tradeCompleting = false
		end
		if not ok then
			warn("[AdoptMe Visual] Mock trade completion failed: " .. tostring(err))
		end
	end)
	return true
end

Runtime:OnShutdown(function()
	TradeState.invalidate()
	if TradeState.active then
		TradeState.active, TradeState.trade = false, nil
		TradeApp.local_trade_state = nil
		if TradeApp.lock_countdown then TradeApp.lock_countdown:stop() end
		if BackpackApp.reset_hidden_item_tag then BackpackApp:reset_hidden_item_tag("TradeApp") end
		UIManager.set_app_visibility("TradeApp", false)
	end
end)

-- ==================== TRADE HISTORY HOOK ====================
local function hookTradeHistory()
	if not TradeHistoryApp then return end

	TradeHistoryApp._get_trade_history = function(self, useCache)
		local realHistory = TradeState.originalGetTradeHistory(self, useCache)
		local merged, seen = {}, {}
		if realHistory then
			for _, realTrade in ipairs(realHistory) do
				if not seen[realTrade.trade_id] then
					table.insert(merged, realTrade)
					seen[realTrade.trade_id] = true
				end
			end
		end
		for _, mockTrade in ipairs(TradeState.tradeHistory) do
			if not seen[mockTrade.trade_id] then
				table.insert(merged, mockTrade)
				seen[mockTrade.trade_id] = true
			end
		end
		self.cached_trade_history = merged
		return merged
	end

	TradeHistoryApp.report_scam = function(self, tradeData)
		if tradeData and string.find(tostring(tradeData.trade_id), "MOCK_") then
			self.UIManager.set_app_visibility(self.ClassName, false)
			local choice = self.UIManager.apps.DialogApp:dialog({
				dialog_type = "ReportScamDialog",
				suspect_name = Config.PARTNER_NAME,
				placeholder_text = "What happened? (Optional)",
				max_length = 500,
				use_utf8_length = true,
				left = "Cancel",
				right = "Report",
			})
			self.UIManager.set_app_visibility(self.ClassName, true)
			if choice == "Report" then
				for _, record in ipairs(TradeState.tradeHistory) do
					if record.trade_id == tradeData.trade_id then
						record.reported = true
						break
					end
				end
				self.UIManager.apps.DialogApp:dialog({ text = "Report submitted for review.", button = "Close", yields = false })
			end
			if self.instance.Frame.Visible then self:_refresh() else self:_clear_scrolling_frame() end
			return
		end
		return TradeState.originalReportScam(self, tradeData)
	end
end
hookTradeHistory()
Runtime:OwnHooks(TradeHistoryApp, {
	_get_trade_history = TradeState.originalGetTradeHistory,
	report_scam = TradeState.originalReportScam,
})

-- ==================== PARTNER OFFER & CHAT HELPERS ====================
local function setPartnerBusy(state)
	local indicators = TradeState.trade.busy_indicators
	local partnerId = TradeApp:_get_partner().UserId
	indicators[tostring(partnerId)] = state
	TradeApp.partner_negotiation_offer_pane:display_busy(indicators[tostring(partnerId)])
end

local function addPartnerPet(petName, flags)
	if not TradeState.active or not TradeState.trade then return false, "No active mock trade" end
	if TradeState.trade.current_stage ~= "negotiation" then return false, "Cannot modify during confirmation" end
	if TradeState.addingPartnerItem or #TradeState.trade.recipient_offer.items >= 18 then return false, "Offer is busy or full" end

	local cleanName = tostring(petName or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
	local petId
	for kind, entry in pairs(InventoryDB.pets) do
		if entry.name:lower() == cleanName then
			petId = kind
			break
		end
	end
	if not petId then return false, "Pet not found" end

	local token = TradeState.capture()
	local savedFlags = table.clone(flags or {})
	TradeState.addingPartnerItem = token

	local ok, result = xpcall(function()
		setPartnerBusy({ picking = true })
		task.wait(Config.ADD_PET_REQUEST_DELAY)
		if not TradeState.isCurrent(token, true) then return false end
		local trade = TradeState.trade
		if trade.current_stage ~= "negotiation" or #trade.recipient_offer.items >= 18 then return false end
		table.insert(trade.recipient_offer.items, {
			category = "pets",
			id = petId,
			kind = petId,
			unique = HttpService:GenerateGUID(false),
			properties = {
				flyable = savedFlags.F,
				rideable = savedFlags.R,
				neon = savedFlags.N,
				mega_neon = savedFlags.M,
				age = 1,
				xp = 0,
			},
		})
		setPartnerBusy({ picking = false })
		TradeState.resetOffer(false)
		return true
	end, debug.traceback)

	if TradeState.addingPartnerItem == token then
		TradeState.addingPartnerItem = false
		if TradeState.isCurrent(token, false) then
			pcall(setPartnerBusy, { picking = false })
		end
	end
	return ok and result == true, ok and (result and "Pet added" or "Action cancelled") or tostring(result)
end

local function removeLatestPartnerPet()
	if not TradeState.active or not TradeState.trade or TradeState.trade.current_stage ~= "negotiation" then
		return false
	end
	if #TradeState.trade.recipient_offer.items == 0 then return false end
	table.remove(TradeState.trade.recipient_offer.items)
	TradeState.resetOffer(false)
	return true
end

local function randomPotionFlags()
	local choice = ({ "FR", "NFR" })[math.random(1, 2)]
	local flags = { F = false, R = false, N = false, M = false }
	if choice == "FR" then
		flags.F, flags.R = true, true
	elseif choice == "NFR" then
		flags.F, flags.R, flags.N = true, true, true
	end
	return flags
end

local function sendPartnerChat(message)
	if not TradeState.active or not TradeState.trade then return false end
	if TradeApp and TradeApp._render_message_in_trade_chat then
		TradeApp:_render_message_in_trade_chat(nil, string.format("%s: %s", Config.PARTNER_NAME, message), true)
		return true
	end
	return false
end

local function autoPartnerAction()
	if not TradeState.active or not TradeState.trade or TradeState.partnerActionPending then return end
	local token = TradeState.capture()
	TradeState.partnerActionPending = token

	local ok, err = xpcall(function()
		while TradeState.isLocked() do
			if not TradeState.isCurrent(token, true) then return end
			task.wait(0.1)
		end
		if not TradeState.isCurrent(token, true) then return end
		local stage = TradeState.trade.current_stage
		task.wait(stage == "negotiation" and Config.AUTO_ACCEPT_DELAY or Config.AUTO_CONFIRM_DELAY)
		if not TradeState.isCurrent(token, true) or TradeState.isLocked() then return end

		local trade = TradeState.trade
		if stage == "negotiation" then
			trade.recipient_offer.negotiated = true
			if trade.sender_offer.negotiated then
				trade.current_stage = "confirmation"
				trade.sender_offer.confirmed, trade.recipient_offer.confirmed = false, false
			end
		elseif stage == "confirmation" then
			trade.recipient_offer.confirmed = true
		end
		trade.offer_version += 1
		TradeApp:_overwrite_local_trade_state(trade)
		if stage == "negotiation" and trade.current_stage == "confirmation" then
			TradeApp:_lock_trade_for_appropriate_time()
		end
		TradeState.finishIfReady()
	end, debug.traceback)

	if TradeState.partnerActionPending == token then
		TradeState.partnerActionPending = false
	end
	if not ok then
		warn("[AdoptMe Visual] Partner action failed: " .. tostring(err))
	end
end

-- ==================== TRADE APP HOOKS ====================
local function installTradeHooks()
	TradeApp._get_local_trade_state = function(self)
		if TradeState.active and TradeState.trade then
			return TableUtil.deep_copy(TradeState.trade)
		end
		return TradeState.originalFunctions._get_local_trade_state(self)
	end

	TradeApp._overwrite_local_trade_state = function(self, newState)
		if TradeState.active then
			if newState then
				if TradeState.trade and TradeState.trade.trade_id ~= newState.trade_id then
					TradeState.invalidate()
				end
				TradeState.trade = newState
				self.local_trade_state = newState
				if TradeState.trade then
					TradeState.trade.subscriber_count = Config.SPECTATOR_COUNT
				end
				if self._on_local_trade_state_changed then
					self:_on_local_trade_state_changed(newState, newState)
				end
				if self.refresh_all then
					self:refresh_all()
					setFriendBadge(true)
				end
			else
				TradeState.invalidate()
				TradeState.trade = nil
				TradeState.active = false
				TradeState.scamWarningShown = false
				TradeState.canShowTradeRequest = true
				TradeState.tradeRequestBlocked = false
				self.local_trade_state = nil
				flushBlockedRequests()
			end
		else
			return TradeState.originalFunctions._overwrite_local_trade_state(self, newState)
		end
	end

	TradeApp._get_my_offer = function(self)
		local state = self:_get_local_trade_state()
		if TradeState.active and state then
			return LocalPlayer == state.sender and state.sender_offer or state.recipient_offer,
				LocalPlayer == state.sender and "sender_offer" or "recipient_offer"
		end
		return TradeState.originalFunctions._get_my_offer(self)
	end

	TradeApp._get_partner_offer = function(self)
		local state = self:_get_local_trade_state()
		if TradeState.active and state then
			return LocalPlayer == state.sender and state.recipient_offer or state.sender_offer,
				LocalPlayer == state.sender and "recipient_offer" or "sender_offer"
		end
		return TradeState.originalFunctions._get_partner_offer(self)
	end

	TradeApp._get_my_player = function(self)
		if TradeState.active and TradeState.trade then return LocalPlayer end
		return TradeState.originalFunctions._get_my_player(self)
	end

	TradeApp._get_partner = function(self)
		if TradeState.active and TradeState.trade then return TradeState.trade.recipient end
		return TradeState.originalFunctions._get_partner(self)
	end

	TradeApp._get_current_trade_stage = function(self)
		if TradeState.active and TradeState.trade then return TradeState.trade.current_stage end
		return TradeState.originalFunctions._get_current_trade_stage(self)
	end

	TradeApp._change_local_trade_state = function(self, changes)
		if TradeState.active then
			local function merge(target, source)
				for k, v in pairs(source) do
					if type(v) == "table" and target[k] and type(target[k]) == "table" then
						merge(target[k], v)
					else
						target[k] = v
					end
				end
				return target
			end
			self:_overwrite_local_trade_state(merge(self:_get_local_trade_state(), changes))
		else
			return TradeState.originalFunctions._change_local_trade_state(self, changes)
		end
	end

	TradeApp._get_lock_time = function(self)
		if TradeState.active and TradeState.trade then
			if self:_get_current_trade_stage() == "negotiation" then
				return Config.NEGOTIATION_LOCK
			end
			local totalItems = #TradeState.trade.sender_offer.items + #TradeState.trade.recipient_offer.items
			return math.clamp(Config.CONFIRMATION_LOCK_PER_ITEM * totalItems, 5, 15)
		end
		return TradeState.originalFunctions._get_lock_time(self)
	end

	TradeApp._lock_trade_for_appropriate_time = function(self)
		if TradeState.active then
			TradeState.invalidate()
			if self.lock_countdown then
				self.lock_countdown:stop()
				self.lock_countdown:set_duration(self:_get_lock_time())
				self.lock_countdown:start()
			end
		else
			return TradeState.originalFunctions._lock_trade_for_appropriate_time(self)
		end
	end

	TradeApp._add_item_to_my_offer = function(self)
		if not TradeState.active then
			return TradeState.originalFunctions._add_item_to_my_offer(self)
		end
		if not TradeState.trade
			or TradeState.isAddingItem
			or TradeState.trade.current_stage ~= "negotiation"
			or #TradeState.trade.sender_offer.items >= 18
		then
			return
		end
		local token = TradeState.capture()
		TradeState.isAddingItem = token
		local ok, item = pcall(function()
			return BackpackApp:pick_item({
				keep_cached_scroll_positions_on_open = true,
				allow_callback = function(val) return not (val and val.carti_hub_local_preview) end,
			})
		end)
		if TradeState.isAddingItem == token then TradeState.isAddingItem = false end
		if not ok or not item or not TradeState.isCurrent(token, true) or item.carti_hub_local_preview then return end

		local items = TradeState.trade.sender_offer.items
		if #items >= 18 then return end
		for _, existing in ipairs(items) do
			if existing.unique == item.unique then return end
		end
		table.insert(items, item)
		TradeState.resetOffer(false)
		if BackpackApp.set_item_unique_hidden then
			BackpackApp:set_item_unique_hidden(item.unique, "TradeApp")
		end
	end

	TradeApp._remove_item_from_my_offer = function(self, item)
		if not TradeState.active then
			return TradeState.originalFunctions._remove_item_from_my_offer(self, item)
		end
		if not TradeState.trade or not item then return end
		for i, existing in ipairs(TradeState.trade.sender_offer.items) do
			if existing.unique == item.unique then
				table.remove(TradeState.trade.sender_offer.items, i)
				TradeState.resetOffer(false)
				if BackpackApp.reset_hidden_item_tag then
					BackpackApp:reset_hidden_item_tag("TradeApp")
				end
				return
			end
		end
	end

	TradeApp._on_accept_pressed = function(self)
		if not TradeState.active then
			return TradeState.originalFunctions._on_accept_pressed(self)
		end
		local trade = TradeState.trade
		if not trade or trade.current_stage ~= "negotiation" or TradeState.isLocked() then return end
		if trade.sender_offer.negotiated then
			TradeState.resetOffer(false)
			return
		end
		trade.sender_offer.negotiated = true
		if trade.recipient_offer.negotiated then
			trade.current_stage = "confirmation"
			trade.sender_offer.confirmed, trade.recipient_offer.confirmed = false, false
		end
		trade.offer_version += 1
		self:_overwrite_local_trade_state(trade)
		if trade.current_stage == "confirmation" then
			self:_lock_trade_for_appropriate_time()
		elseif Config.AUTO_PARTNER then
			task.spawn(autoPartnerAction)
		end
	end

	TradeApp._on_confirm_pressed = function(self)
		if not TradeState.active then
			return TradeState.originalFunctions._on_confirm_pressed(self)
		end
		local trade = TradeState.trade
		if not trade or trade.current_stage ~= "confirmation" or TradeState.isLocked() then return end
		if trade.sender_offer.confirmed or TradeState.tradeCompleting then
			TradeState.finishIfReady()
			return
		end
		if TradeState.removePartnerPetsOnConfirm and #trade.recipient_offer.items > 0 then
			trade.recipient_offer.items = {}
			TradeState.resetOffer(false)
			return
		end
		trade.sender_offer.confirmed = true
		trade.offer_version += 1
		self:_overwrite_local_trade_state(trade)
		if not TradeState.finishIfReady() and Config.AUTO_PARTNER and not trade.recipient_offer.confirmed then
			task.spawn(autoPartnerAction)
		end
	end

	TradeApp._on_unaccept_pressed = function(self)
		if not TradeState.active then
			return TradeState.originalFunctions._on_unaccept_pressed(self)
		end
		TradeState.resetOffer(false)
	end

	TradeApp._decline_trade = function(self, silent)
		if TradeState.active then
			if self.lock_countdown then self.lock_countdown:stop() end
			TradeState.active = false
			TradeState.trade = nil
			TradeState.isAddingItem = false
			TradeState.partnerActionPending = false
			TradeState.tradeCompleting = false
			TradeState.scamWarningShown = false
			TradeState.canShowTradeRequest = true
			TradeState.tradeRequestBlocked = false
			self:_overwrite_local_trade_state(nil)
			UIManager.set_app_visibility("TradeApp", false)
			if BackpackApp.reset_hidden_item_tag then
				BackpackApp:reset_hidden_item_tag("TradeApp")
			end
			flushBlockedRequests()
		else
			return TradeState.originalFunctions._decline_trade(self, silent)
		end
	end

	TradeApp._evaluate_trade_fairness = function(self)
		if TradeState.active and TradeState.trade and not TradeState.scamWarningShown then
			if #TradeState.trade.sender_offer.items > 0 and #TradeState.trade.recipient_offer.items == 0 then
				TradeState.scamWarningShown = true
				if DialogApp then
					DialogApp:dialog({ text = "This trade seems unbalanced. Be careful - you could be getting scammed.", button = "Next", yields = false })
					DialogApp:dialog({ text = "Any items lost to scams WILL NOT be returned. Be sure before you accept!", button = "I understand", yields = false })
				end
			end
		else
			return TradeState.originalFunctions._evaluate_trade_fairness(self)
		end
	end
end
installTradeHooks()
Runtime:OwnHooks(TradeApp, TradeState.originalFunctions)

-- ==================== START TRADE & REQUESTS ====================
local function startMockTrade()
	if TradeState.active or TradeState.partnerLookupPending then return end
	if not TradeState.partnerVerified and not updatePartnerFromUsername(Config.PARTNER_NAME) then return end

	TradeState.invalidate()
	local gen = TradeState.generation

	local ok, err = pcall(function()
		TradeState.active = false
		TradeState.trade = nil
		TradeState.isAddingItem = false
		TradeState.partnerActionPending = false
		TradeState.tradeCompleting = false
		TradeState.scamWarningShown = true
		TradeState.tradeRequestBlocked = true
		TradeState.blockedTradeRequests = {}
		TradeState.pendingTradeRequest = false

		-- Met à jour le dernier partenaire utilisé
		TradeState.lastTradePartner = Config.PARTNER_NAME

		TradeState.trade = buildMockTrade()
		TradeState.active = true

		pcall(function() UIManager.set_app_visibility("TradeApp", false) end)
		task.wait(0.05)
		if gen ~= TradeState.generation or not TradeState.active then return end

		pcall(function() TradeApp:_overwrite_local_trade_state(TradeState.trade) end)
		task.wait(0.05)
		if gen ~= TradeState.generation or not TradeState.active then return end

		pcall(function() UIManager.set_app_visibility("TradeApp", true) end)
		pcall(function() setFriendBadge(true) end)
		pcall(function()
			if TradeApp._show_intro_message then
				TradeApp:_show_intro_message()
			end
		end)
		task.wait(0.05)
		pcall(function()
			if TradeApp.refresh_all then
				TradeApp:refresh_all()
				setFriendBadge(true)
			end
		end)
	end)

	if not ok and HintApp then
		HintApp:hint({ text = "Error starting trade: " .. tostring(err), length = 5, overridable = true })
	end
end

local function showTradeRequestDialog()
	if TradeState.pendingTradeRequest or TradeState.active then return end
	local gen, partnerName = TradeState.generation, Config.PARTNER_NAME
	TradeState.pendingTradeRequest = true
	TradeState.canShowTradeRequest = false

	task.wait(Config.TRADE_REQUEST_DELAY)
	if not TradeState.pendingTradeRequest or TradeState.active or TradeState.generation ~= gen or Config.PARTNER_NAME ~= partnerName then
		TradeState.pendingTradeRequest = false
		TradeState.canShowTradeRequest = true
		return
	end

	local friendDialog = {
		text = partnerName .. " sent you a trade request",
		left = "Decline",
		right = "Accept",
		header = { text = "Verified Friend", icon = "rbxassetid://84667805159408" },
		tooltip_options = { force_display_post_trade_values = true },
		yields = true,
	}
	local normalDialog = {
		text = partnerName .. " sent you a trade request",
		left = "Decline",
		right = "Accept",
		yields = true,
	}

	TradeState.isMockTradeDialog = true
	local ok, choice = pcall(function()
		local payload = Config.FRIEND_PARTNER and friendDialog or normalDialog
		if TradeState.originalDialogFunction then
			return TradeState.originalDialogFunction(DialogApp, payload)
		end
		return DialogApp:dialog(payload)
	end)
	TradeState.isMockTradeDialog = false
	TradeState.pendingTradeRequest = false

	if TradeState.generation == gen and Config.PARTNER_NAME == partnerName and ok and (choice == "Accept" or choice == "right") then
		startMockTrade()
	else
		TradeState.canShowTradeRequest = true
	end
end

local function hookIncomingTradeRequests()
	local ev = RouterClient.get_event("TradeAPI/TradeRequestReceived")
	if not ev then return end
	local conns = getconnections(ev.OnClientEvent)
	local disabled = {}
	for _, conn in pairs(conns) do
		if conn.Enabled then
			table.insert(disabled, conn)
			conn:Disable()
		end
	end
	Runtime:OnShutdown(function()
		for _, conn in ipairs(disabled) do
			pcall(function() conn:Enable() end)
		end
	end)
	Runtime:Connect(ev.OnClientEvent, function(sender)
		if TradeState.active or TradeState.tradeRequestBlocked then
			table.insert(TradeState.blockedTradeRequests, { player = sender, timestamp = tick() })
			return
		end
		for _, conn in pairs(disabled) do
			if conn.Function then conn.Function(sender) end
		end
	end)
end

local function hookDialogApp()
	if not DialogApp or not DialogApp.dialog then return end
	TradeState.originalDialogFunction = DialogApp.dialog
	DialogApp.dialog = function(self, dialogData)
		if dialogData and dialogData.text and string.find(dialogData.text, "has expired!") then
			return "Okay"
		end
		if TradeState.isMockTradeDialog then
			return TradeState.originalDialogFunction(self, dialogData)
		end
		if dialogData and dialogData.header and type(dialogData.header) == "table" and dialogData.header.text == "Verified Friend" then
			return TradeState.originalDialogFunction(self, dialogData)
		end
		if dialogData and dialogData.handle == "trade_request" then
			if TradeState.pendingTradeRequest or TradeState.active or TradeState.tradeRequestBlocked then
				return "Decline"
			end
		end
		return TradeState.originalDialogFunction(self, dialogData)
	end
end

hookDialogApp()
Runtime:OwnHooks(DialogApp, { dialog = TradeState.originalDialogFunction })
hookIncomingTradeRequests()

flushBlockedRequests = function()
	if #TradeState.blockedTradeRequests == 0 then return end
	task.wait(0.5)
	local TradeExcluder = loadModule("TradeExcluder")
	for _, req in ipairs(TradeState.blockedTradeRequests) do
		local sender = req.player
		if TradeExcluder and TradeExcluder.is_player_excluded(sender) then
			RouterClient.get("TradeAPI/AcceptOrDeclineTradeRequest"):InvokeServer(sender, false)
		elseif DialogApp and TradeState.originalDialogFunction then
			local ans = TradeState.originalDialogFunction(DialogApp, {
				text = string.format("%s sent you a trade request", sender.Name),
				left = "Decline",
				right = "Accept",
				handle = "trade_request",
			})
			RouterClient.get("TradeAPI/AcceptOrDeclineTradeRequest"):InvokeServer(sender, ans == "Accept")
		end
	end
	TradeState.blockedTradeRequests = {}
end

task.spawn(function()
	task.wait(1)
	pcall(function()
		local btn = TradeApp and TradeApp.partner_profile_button
		if btn and btn.callbacks and btn.callbacks.mouse_button1_click then
			local origClick = btn.callbacks.mouse_button1_click
			btn.callbacks.mouse_button1_click = function()
				if TradeState.active and TradeState.trade and TradeState.trade.recipient then
					if PlayerProfileApp and PlayerProfileApp.open_player_profile_for_user_id then
						PlayerProfileApp:open_player_profile_for_user_id(TradeState.trade.recipient.UserId)
					end
				elseif origClick then
					origClick()
				end
			end
			Runtime:OwnHooks(btn.callbacks, { mouse_button1_click = origClick })
		end
	end)
end)

function updatePartnerFromUsername(username)
	if TradeState.active then
		if partnerBox then partnerBox.Text = Config.PARTNER_NAME end
		return false, "Finish the current trade before changing partners"
	end
	username = tostring(username or ""):gsub("^%s+", ""):gsub("%s+$", "")
	TradeState.partnerLookupSequence = (TradeState.partnerLookupSequence or 0) + 1
	local seq = TradeState.partnerLookupSequence
	TradeState.partnerLookupPending = true
	TradeState.invalidate()

	local ok, id = pcall(function() return Players:GetUserIdFromNameAsync(username) end)
	if seq ~= TradeState.partnerLookupSequence or not Runtime.Alive then return false end
	TradeState.partnerLookupPending = false

	if not ok or type(id) ~= "number" or id <= 0 then
		if partnerBox then
			partnerBox.Text = TradeState.partnerVerified and Config.PARTNER_NAME or ""
		end
		return false, "Username not found"
	end

	Config.PARTNER_NAME = username
	Config.PARTNER_USER_ID = id
	TradeState.partnerVerified = true
	currentFakePartner = createFakePlayer()
	if partnerBox then partnerBox.Text = username end
	return true
end

-- ==================== GUI & RECENT TRADE BUTTON ====================
for _, gui in ipairs(LocalPlayer:WaitForChild("PlayerGui"):GetChildren()) do
	if gui.Name == "MockTradeControl" then
		gui:Destroy()
	end
end

local screenGui = Runtime:OwnInstance(Instance.new("ScreenGui"))
screenGui.Name = "MockTradeControl"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 10
screenGui.Enabled = true
screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 225, 0, 740)
mainFrame.Position = UDim2.new(0, 10, 0, 10)
mainFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 40)
mainFrame.BorderSizePixel = 0
mainFrame.Active = true
mainFrame.Parent = screenGui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 6)

local mainStroke = Instance.new("UIStroke")
mainStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
mainStroke.Color = Color3.fromRGB(100, 100, 255)
mainStroke.Thickness = 1.5
mainStroke.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, 0, 0, 22)
titleLabel.Position = UDim2.new(0, 0, 0, 2)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Adopt Me Visual"
titleLabel.Font = Enum.Font.FredokaOne
titleLabel.TextSize = 13
titleLabel.TextColor3 = Color3.fromRGB(240, 240, 255)
titleLabel.Parent = mainFrame

local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(0.94, 0, 0, 26)
tabBar.Position = UDim2.new(0.03, 0, 0, 26)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabFrames = {}
local tabButtons = {}
local activeTabPulseTween = nil
local currentTab = "Control"

function setActiveTab(tabName)
	if currentTab == tabName then return end
	if activeTabPulseTween then
		activeTabPulseTween:Cancel()
		activeTabPulseTween = nil
	end
	currentTab = tabName

	for name, data in pairs(tabButtons) do
		local selected = (name == tabName)
		TweenService:Create(data.button, TweenInfo.new(0.2, Enum.EasingStyle.Quint), {
			BackgroundColor3 = selected and Color3.fromRGB(55, 55, 75) or Color3.fromRGB(40, 40, 50),
		}):Play()
		local strokeColor = selected and Color3.fromRGB(100, 100, 255) or Color3.fromRGB(80, 80, 80)
		TweenService:Create(data.stroke, TweenInfo.new(0.2, Enum.EasingStyle.Quint), {
			Color = strokeColor,
			Thickness = selected and 1.2 or 0.8,
		}):Play()
	end

	for name, frame in pairs(tabFrames) do
		frame.Visible = (name == tabName)
	end
end

local tabNames = { "Control", "Users", "Values" }
for idx, tabName in ipairs(tabNames) do
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1 / #tabNames - 0.02, 0, 1, 0)
	btn.Position = UDim2.new((idx - 1) * (1 / #tabNames), 0, 0, 0)
	btn.BackgroundColor3 = idx == 1 and Color3.fromRGB(55, 55, 75) or Color3.fromRGB(40, 40, 50)
	btn.BackgroundTransparency = 0.15
	btn.Text = tabName
	btn.Font = Enum.Font.FredokaOne
	btn.TextSize = 11
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Parent = tabBar
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = idx == 1 and Color3.fromRGB(100, 100, 255) or Color3.fromRGB(80, 80, 80)
	stroke.Thickness = idx == 1 and 1.2 or 0.8
	stroke.Parent = btn
	tabButtons[tabName] = { button = btn, stroke = stroke }

	local frame = Instance.new("ScrollingFrame")
	frame.Size = UDim2.new(0.92, 0, 1, -62)
	frame.Position = UDim2.new(0.04, 0, 0, 58)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ScrollBarThickness = 4
	frame.CanvasSize = UDim2.new(0, 0, 0, 750)
	frame.Visible = (idx == 1)
	frame.Parent = mainFrame
	tabFrames[tabName] = frame

	Runtime:Connect(btn.MouseButton1Click, function()
		setActiveTab(tabName)
	end)
end

-- ==================== CONTROL TAB ====================
local controlTab = tabFrames["Control"]
local controlLayout = Instance.new("UIListLayout")
controlLayout.SortOrder = Enum.SortOrder.LayoutOrder
controlLayout.Padding = UDim.new(0, 5)
controlLayout.Parent = controlTab

local function addSpacer(height)
	local sp = Instance.new("Frame")
	sp.Size = UDim2.new(1, 0, 0, height or 4)
	sp.BackgroundTransparency = 1
	sp.Parent = controlTab
	return sp
end

local function addActionButton(label, bgColor, strokeColor, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, 0, 0, 28)
	btn.BackgroundColor3 = bgColor
	btn.BackgroundTransparency = 0.15
	btn.Text = label
	btn.Font = Enum.Font.FredokaOne
	btn.TextSize = 12
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Parent = controlTab
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = strokeColor
	stroke.Thickness = 1
	stroke.Parent = btn

	Runtime:Connect(btn.MouseButton1Click, callback)
	return btn, stroke
end

function createSettingRow(labelText, defaultValue, parent)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 14)
	lbl.BackgroundTransparency = 1
	lbl.Text = labelText
	lbl.Font = Enum.Font.SourceSansSemibold
	lbl.TextSize = 11
	lbl.TextColor3 = Color3.fromRGB(190, 190, 205)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = parent

	local box = Instance.new("TextBox")
	box.Size = UDim2.new(1, 0, 0, 24)
	box.BackgroundColor3 = Color3.fromRGB(40, 40, 52)
	box.BackgroundTransparency = 0.15
	box.Text = tostring(defaultValue)
	box.Font = Enum.Font.SourceSans
	box.TextSize = 12
	box.TextColor3 = Color3.fromRGB(255, 255, 255)
	box.ClearTextOnFocus = false
	box.TextXAlignment = Enum.TextXAlignment.Center
	box.Parent = parent
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 4)

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = Color3.fromRGB(100, 100, 130)
	stroke.Thickness = 0.8
	stroke.Parent = box

	return box, stroke, lbl
end

partnerBox, partnerStroke = createSettingRow("Partner Username", Config.PARTNER_NAME, controlTab)
Runtime:Connect(partnerBox.FocusLost, function()
	updatePartnerFromUsername(partnerBox.Text)
end)

-- Bouton "Recent Trade" (comme sur ton script MM2)
addActionButton("🕒 Recent Trade", Color3.fromRGB(70, 60, 120), Color3.fromRGB(160, 140, 255), function()
	local recent = TradeState.lastTradePartner
	if not recent and #TradeState.tradeHistory > 0 then
		recent = TradeState.tradeHistory[#TradeState.tradeHistory].recipient_name
	end
	if recent and recent ~= "" then
		partnerBox.Text = recent
		updatePartnerFromUsername(recent)
		if HintApp then
			HintApp:hint({ text = "Recent trade partner: " .. recent, length = 3, overridable = true })
		end
	elseif HintApp then
		HintApp:hint({ text = "No recent trade recorded yet.", length = 3, overridable = true })
	end
end)

-- Bouton "Random User" (pioche dans ta liste de pseudos)
addActionButton("🎲 Random User", Color3.fromRGB(55, 75, 110), Color3.fromRGB(110, 170, 255), function()
	local chosen = presetUsernames[math.random(1, #presetUsernames)]
	partnerBox.Text = chosen
	updatePartnerFromUsername(chosen)
end)

addActionButton("▶ Start Trade", Color3.fromRGB(50, 120, 75), Color3.fromRGB(100, 255, 140), function()
	if TradeState.active or TradeState.pendingTradeRequest then return end
	if Config.SHOW_TRADE_REQUEST then
		task.spawn(showTradeRequestDialog)
	else
		task.spawn(startMockTrade)
	end
end)

addActionButton("➕ Add Random Pet", Color3.fromRGB(100, 50, 150), Color3.fromRGB(200, 100, 255), function()
	if TradeState.active and TradeState.trade then
		addPartnerPet(pickRandomHighTierPet(), randomPotionFlags())
	end
end)

addActionButton("🧹 Clear Trade", Color3.fromRGB(150, 50, 50), Color3.fromRGB(255, 100, 100), function()
	TradeState.resetOffer(true)
end)

addActionButton("✔ Make Partner Accept", Color3.fromRGB(50, 140, 60), Color3.fromRGB(110, 255, 120), function()
	local trade = TradeState.trade
	if not TradeState.active or not trade or TradeState.isLocked() or TradeState.tradeCompleting then return end
	if trade.current_stage == "negotiation" then
		if trade.recipient_offer.negotiated then return end
		trade.recipient_offer.negotiated = true
		if trade.sender_offer.negotiated then
			trade.current_stage = "confirmation"
			trade.sender_offer.confirmed, trade.recipient_offer.confirmed = false, false
		end
		trade.offer_version += 1
		TradeApp:_overwrite_local_trade_state(trade)
		if trade.current_stage == "confirmation" then
			TradeApp:_lock_trade_for_appropriate_time()
		end
	elseif trade.current_stage == "confirmation" then
		if trade.recipient_offer.confirmed then
			TradeState.finishIfReady()
			return
		end
		trade.recipient_offer.confirmed = true
		trade.offer_version += 1
		TradeApp:_overwrite_local_trade_state(trade)
		TradeState.finishIfReady()
	end
end)

addActionButton("✖ Make Partner Unaccept", Color3.fromRGB(145, 55, 55), Color3.fromRGB(255, 120, 120), function()
	if TradeState.active and TradeState.trade then
		TradeState.resetOffer(false)
	end
end)

-- ==================== USERS TAB ====================
local usersTab = tabFrames["Users"]
local usersLayout = Instance.new("UIListLayout")
usersLayout.SortOrder = Enum.SortOrder.LayoutOrder
usersLayout.Padding = UDim.new(0, 4)
usersLayout.Parent = usersTab

for _, uname in ipairs(presetUsernames) do
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(1, 0, 0, 24)
	b.BackgroundColor3 = Color3.fromRGB(50, 45, 70)
	b.Text = uname
	b.Font = Enum.Font.GothamBold
	b.TextSize = 11
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.Parent = usersTab
	Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)

	Runtime:Connect(b.MouseButton1Click, function()
		partnerBox.Text = uname
		updatePartnerFromUsername(uname)
		setActiveTab("Control")
	end)
end

-- ==================== VALUES TAB ====================
local valuesTab = tabFrames["Values"]
local valuesLayout = Instance.new("UIListLayout")
valuesLayout.SortOrder = Enum.SortOrder.LayoutOrder
valuesLayout.Padding = UDim.new(0, 4)
valuesLayout.Parent = valuesTab

for _, petName in ipairs(featuredPets) do
	local entry = valuesByName[petName]
	local valText = entry and tostring(entry["rvalue - fly&ride"] or entry["rvalue - nopotion"] or "?") or "?"
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, 0, 0, 22)
	lbl.BackgroundColor3 = Color3.fromRGB(40, 40, 55)
	lbl.Text = string.format("%s : %s (%s)", petName, valText, Runtime.ValueSource)
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 10
	lbl.TextColor3 = Color3.fromRGB(220, 255, 220)
	lbl.Parent = valuesTab
	Instance.new("UICorner", lbl).CornerRadius = UDim.new(0, 4)
end

-- ==================== DRAG & F6 TOGGLE ====================
local dragging = false
local dragInput, dragStart, startPos

Runtime:Connect(mainFrame.InputBegan, function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = mainFrame.Position
		Runtime:Connect(input.Changed, function()
			if input.UserInputState == Enum.UserInputState.End then
				dragging = false
			end
		end)
	end
end)

Runtime:Connect(mainFrame.InputChanged, function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		dragInput = input
	end
end)

Runtime:Connect(UserInputService.InputChanged, function(input)
	if input == dragInput and dragging then
		local delta = input.Position - dragStart
		mainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)

Runtime:Connect(UserInputService.InputBegan, function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.F6 then
		mainFrame.Visible = not mainFrame.Visible
	end
end)

Runtime:SealHooks(Runtime.GlobalHooks)
Runtime:SealHooks(Runtime.SharedHooks)
Runtime:SealHooks(Runtime.ExportHooks)

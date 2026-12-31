-- BanStore (normal Script)
-- Put this in ServerScriptService.
-- It does 4 things for your AdminPanel:
--   1. saves the list of banned PLAYERS
--   2. saves the list of banned COMMAND WORDS (the Cmds tab)
--   3. sends every chat message to you for the Logs tab (so silent ; commands show too)
--   4. hides "!" messages from banned players

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")

local ADMIN_USER_ID = 1424853412 -- only you can change the lists / receive the logs

local store = DataStoreService:GetDataStore("RelayBans")
local KEY_BANS = "list"
local KEY_CMDS = "cmds"

local bans = {}      -- ["userId"] = true
local cmds = nil     -- array of banned command words (nil = you never saved a list)
local loaded = false

local function newRemote(class, name)
	local r = Instance.new(class)
	r.Name = name
	r.Parent = ReplicatedStorage
	return r
end

local getBans = newRemote("RemoteFunction", "RelayBanGet")
local setBans = newRemote("RemoteEvent", "RelayBanSet")
local getCmds = newRemote("RemoteFunction", "RelayCmdGet")
local setCmds = newRemote("RemoteEvent", "RelayCmdSet")
local logRemote = newRemote("RemoteEvent", "RelayLog")

---------------------------------------------------------------------
-- LOAD
---------------------------------------------------------------------
local function load(key)
	for _ = 1, 5 do
		local ok, data = pcall(function()
			return store:GetAsync(key)
		end)
		if ok then
			return data
		end
		warn("[BanStore] load failed, retrying:", data)
		task.wait(2)
	end
	return nil
end

task.spawn(function()
	local b = load(KEY_BANS)
	if type(b) == "table" then
		bans = b
	end
	local c = load(KEY_CMDS)
	if type(c) == "table" then
		cmds = c
	end
	loaded = true
end)

local function waitLoaded()
	local waited = 0
	while not loaded and waited < 10 do
		task.wait(0.25)
		waited += 0.25
	end
end

---------------------------------------------------------------------
-- PLAYER BANS
---------------------------------------------------------------------
getBans.OnServerInvoke = function(plr)
	if plr.UserId ~= ADMIN_USER_ID then
		return {}
	end
	waitLoaded()
	return bans
end

setBans.OnServerEvent:Connect(function(plr, userId, banned)
	if plr.UserId ~= ADMIN_USER_ID then
		return
	end
	if typeof(userId) ~= "number" or typeof(banned) ~= "boolean" then
		return
	end

	local key = tostring(math.floor(userId))
	bans[key] = banned or nil

	local ok, err = pcall(function()
		store:UpdateAsync(KEY_BANS, function(old)
			old = type(old) == "table" and old or {}
			old[key] = banned or nil
			return old
		end)
	end)
	if not ok then
		warn("[BanStore] save failed:", err)
	end
end)

---------------------------------------------------------------------
-- BANNED COMMAND WORDS
---------------------------------------------------------------------
getCmds.OnServerInvoke = function(plr)
	if plr.UserId ~= ADMIN_USER_ID then
		return false
	end
	waitLoaded()
	return cmds or false
end

local saveToken = 0

setCmds.OnServerEvent:Connect(function(plr, list)
	if plr.UserId ~= ADMIN_USER_ID then
		return
	end
	if typeof(list) ~= "table" or #list > 1000 then
		return
	end

	local clean, seen = {}, {}
	for _, w in list do
		if typeof(w) == "string" then
			local n = string.lower(w)
			n = n:gsub("[^%w]", "")
			if #n >= 1 and #n <= 30 and not seen[n] and #clean < 400 then
				seen[n] = true
				table.insert(clean, n)
			end
		end
	end

	cmds = clean
	saveToken += 1
	local mine = saveToken

	-- wait a moment so a burst of edits is saved once
	task.delay(1.5, function()
		if mine ~= saveToken then
			return
		end
		local ok, err = pcall(function()
			store:SetAsync(KEY_CMDS, clean)
		end)
		if not ok then
			warn("[BanStore] command list save failed:", err)
		end
	end)
end)

---------------------------------------------------------------------
-- CHAT FEED FOR THE LOGS TAB
---------------------------------------------------------------------
local function hook(plr)
	plr.Chatted:Connect(function(msg)
		local admin = Players:GetPlayerByUserId(ADMIN_USER_ID)
		if admin then
			logRemote:FireClient(admin, plr.UserId, plr.Name, string.sub(msg, 1, 200))
		end
	end)
end

Players.PlayerAdded:Connect(hook)
for _, plr in Players:GetPlayers() do
	hook(plr)
end

---------------------------------------------------------------------
-- HIDE "!" MESSAGES FROM BANNED PLAYERS
---------------------------------------------------------------------
local general = TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral")

general.ShouldDeliverCallback = function(message, textSource)
	if textSource and message.Text:sub(1, 1) == "!" then
		if bans[tostring(textSource.UserId)] then
			return false
		end
	end
	return true
end

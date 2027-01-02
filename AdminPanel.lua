-- AdminPanel (LocalScript)
-- Put this in StarterPlayer > StarterPlayerScripts.
-- Glass menu: animated GIF button on the left opens a centered, resizable window.
-- Tabs: Logs (live logs, find player), Relay (relay, command words), Tap, Custom.
-- Needs BanStore (server) for saving lists and for the Logs feed.

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")

local lp = Players.LocalPlayer

---------------------------------------------------------------------
-- SETTINGS
---------------------------------------------------------------------
local ADMIN_USER_ID = 1424853412 -- your Roblox user ID
local IN_PREFIX = "!"            -- what players type
local OUT_PREFIX = ";"           -- "" = normal command, ";" = silent command
local SEPARATOR = ", "           -- the game wants commas: fly, james, 50
local COOLDOWN = 1.5             -- seconds per player
local SEND_DELAY = 1.5           -- seconds between messages you send
local DEBUG = true               -- prints to the console (turn off later)
local TEST_WITH_OWN_MESSAGES = true -- your own "!" messages work (for testing alone)
local ALLOW_GROUP_TARGETS = false   -- players can't use a / all / o / others

local BLUR_WORLD = true          -- blurs the 3D world behind the menu (glass look)
local LOG_MAX = 150              -- lines kept in each log
local WINDOW_W, WINDOW_H = 440, 290 -- starting size of the menu
local MIN_W, MIN_H = 330, 240    -- smallest size when you resize it

-- commands players can only use on THEMSELVES
local SELF_ONLY = {
	freeze = true,
}

local MAX_AMOUNT = {
	hp = 500,
	speed = 50,
	jump = 100,
	fly = 100,
}

-- starting list of banned command words (edit it live in the Cmds tab)
local DEFAULT_BANNED = {
	"delcubes", "glitch", "enlighten", "h",
	"a", "al", "all", "o", "oth", "other", "others", "everyone", "everybody",
	"bomb", "mines", "airstrike", "colorless", "mapsize", "maptide",
	"seatide", "seasize", "explode", "getseed", "launcher", "mapnoise",
	"missiles", "rocket", "cursed",
	"11563251", "11999247", "28277486", "88885539", "34398653", "12902404",
	"83021197", "125013830", "33383241", "90718505", "32356064", "190094159",
	"74385399", "174752553", "225921650", "95258660", "51757158", "80576952",
	"110337853", "169602103", "59806354", "73888479", "24396804", "60357972",
	"178076989", "74385418", "221173389", "16951083", "108875216", "88143093",
	"14130887", "383608755", "75550907", "98346415", "2620470482", "50454086",
	"24839406", "93536827", "78026639", "36913594", "62803173", "511931885",
	"232522034", "95951359", "183704866", "180300142", "181245120", "113299590",
}

---------------------------------------------------------------------
if lp.UserId ~= ADMIN_USER_ID then
	if DEBUG then
		print("[AdminPanel] not active. Your UserId is", lp.UserId, "but ADMIN_USER_ID is", ADMIN_USER_ID)
	end
	return -- everyone else's client does nothing
end

-- run only once per join: a second execute would double every message and loop
local sharedEnv = getgenv and getgenv() or _G
if sharedEnv.AdminPanelRunning then
	warn("[AdminPanel] already running; rejoin to load a new copy")
	return
end
sharedEnv.AdminPanelRunning = true

if DEBUG then
	print("[AdminPanel] active for", lp.Name)
end

local general = TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral")

---------------------------------------------------------------------
-- STATE
---------------------------------------------------------------------
local enabled = true        -- master on/off for players' ! commands
local bannedUsers = {}      -- [userId] = true, can't use any commands
local isOpen = false
local tapOn = false
local currentTab = "Logs"
local unread = false

---------------------------------------------------------------------
-- BANNED COMMAND WORDS
---------------------------------------------------------------------
local bannedList = table.clone(DEFAULT_BANNED)
local BANNED = {}

local function normWord(w)
	local clean = tostring(w):lower():gsub("[^%w]", "")
	return clean
end

local function rebuildSet()
	BANNED = {}
	for _, w in bannedList do
		BANNED[w] = true
	end
end
rebuildSet()

local function addBannedWord(raw)
	local w = normWord(raw)
	if w == "" then
		return false, "Type a command first"
	end
	if #w > 30 then
		return false, "That's too long"
	end
	if BANNED[w] then
		return false, w .. " is already banned"
	end
	if #bannedList >= 400 then
		return false, "The list is full"
	end
	table.insert(bannedList, w)
	BANNED[w] = true
	return true, w
end

local function removeBannedWords(set)
	local keep = {}
	for _, w in bannedList do
		if not set[w] then
			table.insert(keep, w)
		end
	end
	bannedList = keep
	rebuildSet()
end

---------------------------------------------------------------------
-- SAVING (a file in your executor's workspace folder)
---------------------------------------------------------------------
local HttpService = game:GetService("HttpService")
local SAVE_FILE = "AdminPanel_save.json"
local canSave = writefile ~= nil and readfile ~= nil and isfile ~= nil
local saveBlocked = false -- set when an old save can't be read, so it isn't overwritten

local function saveData()
	if not canSave or saveBlocked then
		return
	end
	local ids = {}
	for id in bannedUsers do
		table.insert(ids, tostring(id))
	end
	local ok, err = pcall(function()
		writefile(SAVE_FILE, HttpService:JSONEncode({blacklist = ids, commands = bannedList}))
	end)
	if not ok then
		warn("[AdminPanel] could not save:", err)
	end
end

if canSave and isfile(SAVE_FILE) then
	local ok, data = pcall(function()
		return HttpService:JSONDecode(readfile(SAVE_FILE))
	end)
	if ok and type(data) == "table" then
		for _, id in data.blacklist or {} do
			if tonumber(id) then
				bannedUsers[tonumber(id)] = true
			end
		end
		if type(data.commands) == "table" then
			bannedList = {}
			for _, w in data.commands do
				table.insert(bannedList, normWord(w))
			end
			rebuildSet()
		end
	else
		saveBlocked = true
		warn("[AdminPanel] the save file is unreadable, so nothing will be overwritten")
	end
elseif not canSave then
	warn("[AdminPanel] this executor can't save files, so lists reset when you leave")
end

---------------------------------------------------------------------
-- HELPERS
---------------------------------------------------------------------
local function containsBanned(words)
	for _, word in words do
		local clean = word:lower():gsub("[^%w]", "")
		if BANNED[clean] then
			return true
		end
	end
	return false
end

-- The game can't read "_" in names, so for those players we send the part
-- before the underscore (only if it can't be confused with another player).
local function cmdName(p)
	local name = p.Name
	if not name:find("_") then
		return name
	end

	local short = name:match("^[^_]+")
	if not short or #short < 3 then
		return nil
	end

	local s = short:lower()
	for _, other in Players:GetPlayers() do
		if other ~= p then
			local n = other.Name:lower()
			local d = other.DisplayName:lower()
			if n:sub(1, #s) == s or d:sub(1, #s) == s then
				return nil
			end
		end
	end

	return short
end

-- returns the target text to send, or nil if invalid
local function resolveTarget(sender, word)
	word = (word or "me"):lower()

	if word == "me" then
		return cmdName(sender)
	end

	if word == "a" or word == "all" or word == "o" or word == "others" then
		if ALLOW_GROUP_TARGETS then
			return word
		end
		return nil
	end

	for _, p in Players:GetPlayers() do
		local name = p.Name:lower()
		local display = p.DisplayName:lower()
		if name == word or display == word
			or (#word >= 3 and (name:sub(1, #word) == word or display:sub(1, #word) == word)) then
			return cmdName(p)
		end
	end
	return nil
end

-- queue so we never spam chat too fast
local queue = {}
local sending = false

---------------------------------------------------------------------
-- SENDING: optionally hold The Arkenstone just long enough for the command
---------------------------------------------------------------------
local autoEquip = false
local equipBusy = false
local EQUIP_WAIT = 0.5 -- seconds; the value that worked in testing

local function sendCommand(msg)
	if not autoEquip then
		general:SendAsync(msg)
		return
	end
	while equipBusy do
		task.wait(0.05) -- one at a time, so one command can't unequip another's stone
	end
	equipBusy = true

	local ok, err = pcall(function()
		local character = lp.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local backpack = lp:FindFirstChildOfClass("Backpack")
		local stone = backpack and backpack:FindFirstChild("The Arkenstone")
		if not (humanoid and stone) then
			general:SendAsync(msg) -- already in your hand, or you don't have it
			return
		end

		local previous = character:FindFirstChildOfClass("Tool")
		humanoid:EquipTool(stone)
		task.wait(EQUIP_WAIT)
		local sent, sendErr = pcall(general.SendAsync, general, msg)
		task.wait(EQUIP_WAIT)

		if stone.Parent == character then
			humanoid:UnequipTools()
			if previous and previous.Parent == backpack then
				humanoid:EquipTool(previous)
			end
		end
		assert(sent, sendErr)
	end)

	equipBusy = false
	if not ok then
		error(err, 0)
	end
end

local function enqueue(text)
	table.insert(queue, text)
	if sending then
		return
	end
	sending = true
	task.spawn(function()
		while #queue > 0 do
			local msg = table.remove(queue, 1)
			local ok, err = pcall(function()
				sendCommand(msg)
			end)
			if DEBUG then
				print("[AdminPanel] sent:", msg, "| ok:", ok, err or "")
			end
			task.wait(SEND_DELAY)
		end
		sending = false
	end)
end

---------------------------------------------------------------------
-- CUSTOM COMMANDS: punish / unpunish / loop
---------------------------------------------------------------------
local PUNISH = {"freeze", "blind", "mute", "glitch"}
local UNPUNISH = {"unblind", "unfreeze", "unmute", "tospawn"}
local MAX_LOOP_TIMES = 50

local custom = {}
local customOn = {punish = true, loop = true, execute = true, ghost = true, dj = true, permanent = true} -- chat triggers, switched in the Custom tab
local loops = {} -- [sender userId] = token of the running loop

-- same rules for normal relay and looped commands; returns the text to send or nil
local function buildCommand(sender, cmd, word, amountWord)
	local target = resolveTarget(sender, word)
	if not target or (SELF_ONLY[cmd] and target ~= cmdName(sender)) then
		return nil
	end
	local out = OUT_PREFIX .. cmd .. SEPARATOR .. target
	local amount = tonumber(amountWord)
	if amount then
		if MAX_AMOUNT[cmd] then
			amount = math.min(amount, MAX_AMOUNT[cmd])
		end
		out = out .. SEPARATOR .. amount
	end
	return out
end

do
	local function sendAll(sender, list, word)
		local target = resolveTarget(sender, word)
		if not target or (sender ~= lp and target == cmdName(lp)) then
			return false -- players can't punish the admin
		end
		for _, c in list do
			enqueue(OUT_PREFIX .. c .. SEPARATOR .. target)
		end
		return true
	end

	function custom.punish(sender, args)
		return sendAll(sender, PUNISH, args[2])
	end

	function custom.unpunish(sender, args)
		return sendAll(sender, UNPUNISH, args[2])
	end
	custom.relieve = custom.unpunish
	custom.relieved = custom.unpunish

	function custom.execute(sender, args)
		local target = resolveTarget(sender, args[2])
		if not target then
			return false
		end
		enqueue(OUT_PREFIX .. "freeze" .. SEPARATOR .. target)
		enqueue(OUT_PREFIX .. "bring" .. SEPARATOR .. target)
		enqueue(OUT_PREFIX .. "gear" .. SEPARATOR .. cmdName(sender) .. SEPARATOR .. "94794847")
		return true
	end

	function custom.ghost(sender, args)
		return sendAll(sender, {"invisible", "mute", "fly", "noclip"}, args[2])
	end

	function custom.dj(sender, args)
		local target = resolveTarget(sender, args[2])
		if not target then
			return false
		end
		enqueue(OUT_PREFIX .. "gear" .. SEPARATOR .. target .. SEPARATOR .. "193769809")
		return true
	end

	-- permanent enlighten: re-send "enlighten" while the target doesn't have it.
	-- "enlighten" gives The Arkenstone (a Tool) and turns the player's Arken attribute to true.
	local STONE_NAME = "The Arkenstone"
	local FAST_TRIES, CHECK_EVERY, RESEND_EVERY, SLOW_EVERY = 3, 0.5, 5, 30
	local keep = {} -- [target userId] = {tries, nextSend}

	local function findTarget(sender, word)
		local target = resolveTarget(sender, word)
		for _, p in Players:GetPlayers() do
			if cmdName(p) == target then
				return p
			end
		end
		return nil
	end

	-- permanent enlighten <target>
	function custom.permanent(sender, args)
		local p = args[2]:lower() == "enlighten" and findTarget(sender, args[3])
		if not p then
			return false
		end
		keep[p.UserId] = {tries = 0, nextSend = 0}
		return true
	end

	-- stop enlighten <target>
	function custom.stop(sender, args)
		local p = args[2]:lower() == "enlighten" and findTarget(sender, args[3])
		if not p then
			return false
		end
		keep[p.UserId] = nil
		return true
	end

	local function stoneIn(container)
		local item = container and container:FindFirstChild(STONE_NAME)
		return item and item:IsA("Tool") and item or nil
	end

	-- Another player's Backpack is not visible to your client, only what they hold.
	-- So once the stone is seen on them, it counts as theirs until they respawn or it shows up elsewhere.
	local function hasStone(p, state)
		local character = p.Character
		if state.character ~= character then
			state.character, state.stone = character, nil -- respawned
		end
		local held = stoneIn(character) or stoneIn(p:FindFirstChildOfClass("Backpack"))
		if held then
			state.stone = held
			return true
		end
		if state.stone and state.stone.Parent ~= nil then
			state.stone = nil -- dropped, or someone else is holding it
		end
		-- your own backpack is visible, so no remembering is needed for yourself
		return p:GetAttribute("Arken") == true or (p ~= lp and state.stone ~= nil)
	end

	local function checkEnlightened()
		for userId, state in keep do
			local p = Players:GetPlayerByUserId(userId)
			if not p or not p.Character then
				continue -- applies again when they are back
			end
			if hasStone(p, state) then
				state.tries, state.nextSend = 0, 0
			elseif os.clock() >= state.nextSend then
				state.tries += 1
				-- keeps trying, but slows down if the game keeps refusing
				state.nextSend = os.clock() + (state.tries < FAST_TRIES and RESEND_EVERY or SLOW_EVERY)
				enqueue(OUT_PREFIX .. "enlighten" .. SEPARATOR .. cmdName(p))
			end
		end
	end

	task.spawn(function()
		while true do
			checkEnlightened()
			task.wait(CHECK_EVERY)
		end
	end)

	-- loop <cmd> <target> [amount] <times> <seconds until it loops again>
	function custom.loop(sender, args)
		local n = #args
		if n ~= 5 and n ~= 6 then
			return false
		end
		local cmd, word = args[2]:lower(), args[3]
		local amount = n == 6 and args[4] or nil
		local times, every = tonumber(args[n - 1]), tonumber(args[n])
		if custom[cmd] or cmd == "unloop" or not times or not every
			or not (times >= 1) or not (every >= 0) then
			return false
		end
		times = math.floor(math.min(times, MAX_LOOP_TIMES))
		-- 0 = the normal send delay
		local delay = every > 0 and math.clamp(every, 0.1, 3600) or SEND_DELAY

		if not buildCommand(sender, cmd, word, amount) then
			return false
		end

		local id, token = sender.UserId, {}
		loops[id] = token
		task.spawn(function()
			for _ = 1, times do
				if loops[id] ~= token or not sender.Parent or containsBanned(args)
					or (sender ~= lp and (not enabled or bannedUsers[id])) then
					break
				end
				local out = buildCommand(sender, cmd, word, amount)
				if not out then
					break -- the target left
				end
				task.spawn(function()
					local ok, err = pcall(function()
						sendCommand(out)
					end)
					if DEBUG then
						print("[AdminPanel] loop sent:", out, "| ok:", ok, err or "")
					end
				end)
				task.wait(delay)
			end
			if loops[id] == token then
				loops[id] = nil
			end
		end)
		return true
	end

	function custom.unloop(sender)
		if sender == lp then
			table.clear(loops) -- you stop everyone's loops
		else
			loops[sender.UserId] = nil
		end
		return true
	end
end

---------------------------------------------------------------------
-- PLAYERS' ! COMMANDS
---------------------------------------------------------------------
local last = {}

-- your own custom commands: no prefix, and the word count must fit so normal sentences don't trigger them
local CUSTOM_WORDS = {
	punish = {[2] = true},
	unpunish = {[2] = true},
	relieve = {[2] = true},
	relieved = {[2] = true},
	permanent = {[3] = true},
	stop = {[3] = true},
	execute = {[2] = true},
	ghost = {[2] = true},
	dj = {[2] = true},
	loop = {[5] = true, [6] = true},
	unloop = {[1] = true},
}

local function runOwnCustom(text)
	local args = {}
	for word in text:gmatch("%S+") do
		table.insert(args, word)
	end
	local cmd = (args[1] or ""):lower()
	local counts = CUSTOM_WORDS[cmd]
	if not counts or not counts[#args] or customOn[cmd] == false then
		return false
	end
	local checked = (cmd == "permanent" or cmd == "stop") and {args[3]} or args
	if not containsBanned(checked) then
		custom[cmd](lp, args)
	end
	return true
end

TextChatService.MessageReceived:Connect(function(message)
	local source = message.TextSource
	if not source then
		return -- system message
	end
	if source.UserId == lp.UserId and runOwnCustom(message.Text) then
		return
	end
	if source.UserId == lp.UserId and not TEST_WITH_OWN_MESSAGES then
		return
	end

	local text = message.Text
	if text:sub(1, #IN_PREFIX) ~= IN_PREFIX then
		return
	end

	local sender = Players:GetPlayerByUserId(source.UserId)
	if not sender then
		return
	end

	if not enabled then
		return
	end

	if bannedUsers[sender.UserId] then
		if DEBUG then
			print("[AdminPanel] ignored banned player:", sender.Name)
		end
		return
	end

	local args = text:sub(#IN_PREFIX + 1):split(" ")
	local cmd = (args[1] or ""):lower()
	if cmd == "" then
		return
	end

	if containsBanned(args) then
		return
	end

	if cmd ~= "unloop" and last[sender] and os.clock() - last[sender] < COOLDOWN then
		return
	end
	last[sender] = os.clock()

	if custom[cmd] then
		return -- custom commands are only for you, typed without "!"
	end

	local out = buildCommand(sender, cmd, args[2], args[3])
	if out then
		enqueue(out)
	end
end)

Players.PlayerRemoving:Connect(function(p)
	last[p] = nil
	loops[p.UserId] = nil
end)

---------------------------------------------------------------------
-- GLASS UI HELPERS
---------------------------------------------------------------------
local WHITE = Color3.new(1, 1, 1)
local C = {
	tint = Color3.fromRGB(22, 24, 38),
	accent = Color3.fromRGB(130, 110, 255),
	green = Color3.fromRGB(60, 190, 100),
	red = Color3.fromRGB(235, 75, 85),
	muted = Color3.fromRGB(190, 196, 220),
}

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in props do
		o[k] = v
	end
	o.Parent = parent
	return o
end

local function round(obj, r)
	make("UICorner", {CornerRadius = UDim.new(0, r or 10)}, obj)
end

-- border stroke (Border mode, so text isn't outlined)
local function stroke(obj, transparency, thickness)
	make("UIStroke", {
		Color = WHITE,
		Transparency = transparency or 0.75,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, obj)
end

-- glass button: frosted white by default, or colored if BackgroundColor3 is given
local function button(props, parent)
	props.Font = props.Font or Enum.Font.GothamBold
	props.TextSize = props.TextSize or 13
	props.TextColor3 = props.TextColor3 or WHITE
	if props.BackgroundColor3 == nil then
		props.BackgroundColor3 = WHITE
		props.BackgroundTransparency = props.BackgroundTransparency or 0.86
	else
		props.BackgroundTransparency = props.BackgroundTransparency or 0.2
	end
	local b = make("TextButton", props, parent)
	round(b, 10)
	stroke(b, 0.8, 1)
	return b
end

local function textLabel(props, parent)
	props.BackgroundTransparency = 1
	props.Font = props.Font or Enum.Font.Gotham
	props.TextSize = props.TextSize or 13
	props.TextColor3 = props.TextColor3 or WHITE
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	return make("TextLabel", props, parent)
end

local function textBox(placeholder, props, parent)
	props.Text = ""
	props.PlaceholderText = placeholder
	props.PlaceholderColor3 = C.muted
	props.ClearTextOnFocus = false
	props.BackgroundColor3 = WHITE
	props.BackgroundTransparency = 0.88
	props.TextColor3 = WHITE
	props.Font = Enum.Font.Gotham
	props.TextSize = 14
	local box = make("TextBox", props, parent)
	round(box, 10)
	stroke(box, 0.8, 1)
	return box
end

---------------------------------------------------------------------
-- SCREEN, BLUR, TOP-LEFT BUTTON
---------------------------------------------------------------------
local gui = make("ScreenGui", {
	Name = "AdminPanel",
	ResetOnSpawn = false,
	DisplayOrder = 10,
	IgnoreGuiInset = true,
}, lp:WaitForChild("PlayerGui"))

local blurEffect = nil
if BLUR_WORLD then
	blurEffect = make("BlurEffect", {Name = "AdminPanelBlur", Size = 0}, Lighting)
end

local function blurTo(size)
	if blurEffect then
		TweenService:Create(blurEffect, TweenInfo.new(0.25), {Size = size}):Play()
	end
end

local toggleBtn = make("ImageButton", {
	BackgroundTransparency = 1,
	Size = UDim2.fromOffset(64, 64),
	Position = UDim2.new(0, 10, 0.35, 0),
	ZIndex = 20,
}, gui)

do -- animated GIF on the open/close button
	local GIF_FRAMES = {
		123089536447912, 77966849006262, 90706650878370, 87002259636969, 73799754178855,
		83361462447775, 113560632323038, 74874525195300, 77639325360663, 120239050671655,
		87861790075699, 72838679960908, 125791204314566, 132884455715170, 103589767647425,
		107342924200659, 130362262712010,
	}
	local FRAME_TIME = 0.08 -- seconds per frame; lower is faster

	-- one image per frame, so it doesn't flicker while switching
	local frames = {}
	for i, id in ipairs(GIF_FRAMES) do
		frames[i] = make("ImageLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			ImageTransparency = i == 1 and 0 or 0.999,
			-- the thumbnail address works for both image IDs and decal IDs
			Image = "rbxthumb://type=Asset&id=" .. id .. "&w=420&h=420",
			ZIndex = 20,
		}, toggleBtn)
		round(frames[i], 12)
	end

	task.spawn(function()
		local current = 1
		while gui.Parent do
			task.wait(FRAME_TIME)
			local following = current % #frames + 1
			if frames[following].IsLoaded then
				frames[following].ImageTransparency = 0
				frames[current].ImageTransparency = 0.999
				current = following
			end
		end
	end)
end

local dot = make("Frame", {
	Size = UDim2.fromOffset(10, 10),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -1, 0, 1),
	BackgroundColor3 = C.red,
	Visible = false,
	ZIndex = 21,
}, toggleBtn)
round(dot, 5)

-- status banner at the top of the screen
local banner = make("TextLabel", {
	Size = UDim2.fromOffset(280, 28),
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 46),
	BackgroundColor3 = C.tint,
	BackgroundTransparency = 0.25,
	TextColor3 = WHITE,
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	Visible = false,
	ZIndex = 20,
}, gui)
round(banner, 10)
stroke(banner, 0.6, 1)

local sayToken = 0
local function say(text, secs)
	sayToken += 1
	local mine = sayToken
	banner.Text = text
	banner.Visible = true
	if secs then
		task.delay(secs, function()
			if mine == sayToken and not tapOn then
				banner.Visible = false
			end
		end)
	end
end

---------------------------------------------------------------------
-- WINDOW (centered, resizable, with lock)
---------------------------------------------------------------------
local winW, winH = WINDOW_W, WINDOW_H
local sizeLocked = false

local win = make("CanvasGroup", {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(winW, winH),
	BackgroundColor3 = C.tint,
	BackgroundTransparency = 0.32,
	BorderSizePixel = 0,
	GroupTransparency = 1,
	Visible = false,
	Active = true,
}, gui)
round(win, 18)
stroke(win, 0.6, 1.2)

local scale = make("UIScale", {Scale = 0.92}, win)

-- soft light sheen across the glass
local sheen = make("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = WHITE,
	BorderSizePixel = 0,
	Active = false,
}, win)
round(sheen, 18)
make("UIGradient", {
	Rotation = 35,
	Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.84),
		NumberSequenceKeypoint.new(0.5, 0.96),
		NumberSequenceKeypoint.new(1, 1),
	}),
}, sheen)

local inner = make("Frame", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1}, win)
make("UIPadding", {
	PaddingTop = UDim.new(0, 10),
	PaddingBottom = UDim.new(0, 10),
	PaddingLeft = UDim.new(0, 10),
	PaddingRight = UDim.new(0, 10),
}, inner)

-- header
textLabel({
	Text = "ADMIN",
	Size = UDim2.new(1, -90, 0, 26),
	Font = Enum.Font.GothamBlack,
	TextSize = 17,
}, inner)

local closeBtn = button({
	Text = "X",
	Size = UDim2.fromOffset(26, 26),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 0),
	BackgroundColor3 = C.red,
	TextSize = 12,
}, inner)

local lockBtn = button({
	Text = "🔓",
	Size = UDim2.fromOffset(34, 26),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -32, 0, 0),
	TextSize = 14,
}, inner)

-- tabs
local TAB_NAMES = {"Main", "Logs", "Relay", "Tap", "Custom"}
local tabBar = make("Frame", {
	Size = UDim2.new(1, 0, 0, 28),
	Position = UDim2.fromOffset(0, 32),
	BackgroundTransparency = 1,
}, inner)

local content = make("Frame", {
	Size = UDim2.new(1, 0, 1, -68),
	Position = UDim2.fromOffset(0, 66),
	BackgroundTransparency = 1,
}, inner)

local tabButtons, pages = {}, {}
-- shown as sub-tabs of Logs and Relay
local findPage = make("Frame", {BackgroundTransparency = 1}, nil)
local cmdsPage = make("Frame", {BackgroundTransparency = 1}, nil)

local function styleTab(b, on)
	b.BackgroundColor3 = on and C.accent or WHITE
	b.BackgroundTransparency = on and 0.2 or 0.86
end

local function refreshBadges()
	tabButtons.Logs.Text = unread and "Logs •" or "Logs"
	dot.Visible = unread and not isOpen
end

local function showTab(name)
	currentTab = name
	for n, page in pages do
		page.Visible = (n == name)
		styleTab(tabButtons[n], n == name)
	end
	if name == "Logs" and isOpen then
		unread = false
	end
	refreshBadges()
end

for i, name in TAB_NAMES do
	local b = button({
		Text = name,
		Size = UDim2.new(1 / #TAB_NAMES, -4, 1, 0),
		Position = UDim2.new((i - 1) / #TAB_NAMES, 2, 0, 0),
		TextSize = 13,
	}, tabBar)
	tabButtons[name] = b
	pages[name] = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, content)
	b.Activated:Connect(function()
		showTab(name)
	end)
end

-- resize grip (bottom-right corner)
local grip = button({
	Text = "◢",
	Size = UDim2.fromOffset(26, 26),
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, 4, 1, 4),
	TextSize = 12,
	ZIndex = 10,
}, inner)

lockBtn.Activated:Connect(function()
	sizeLocked = not sizeLocked
	lockBtn.Text = sizeLocked and "🔒" or "🔓"
	lockBtn.BackgroundColor3 = sizeLocked and C.accent or WHITE
	lockBtn.BackgroundTransparency = sizeLocked and 0.2 or 0.86
	grip.Visible = not sizeLocked
end)

local resizing = false
local rStart, rW, rH = nil, 0, 0

grip.InputBegan:Connect(function(input)
	if sizeLocked then
		return
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		resizing = true
		rStart = Vector2.new(input.Position.X, input.Position.Y)
		rW, rH = winW, winH
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if not resizing then
		return
	end
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseMovement then
		local d = Vector2.new(input.Position.X, input.Position.Y) - rStart
		local vp = gui.AbsoluteSize
		-- the window grows from the center, so the corner follows your finger at 2x
		winW = math.clamp(rW + d.X * 2, MIN_W, math.max(MIN_W, vp.X * 0.96))
		winH = math.clamp(rH + d.Y * 2, MIN_H, math.max(MIN_H, vp.Y * 0.92))
		win.Size = UDim2.fromOffset(winW, winH)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	local t = input.UserInputType
	if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
		resizing = false
	end
end)

---------------------------------------------------------------------
-- LOGS TAB: behavior log (;commands) + chat spy
---------------------------------------------------------------------
local logs = {}
local copyState = {} -- per box: on/off, hint, fallback text box
local lineCounter = 0
local HINT = "hold tap or right click to copy the text"
local DARK = Color3.fromRGB(20, 20, 28)

-- two-step warning before a box's history is deleted
local confirm = make("TextButton", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = DARK,
	BackgroundTransparency = 0.08,
	Text = "",
	AutoButtonColor = false,
	Visible = false,
	ZIndex = 20,
}, content)
round(confirm, 12)

local confirmText = textLabel({
	Size = UDim2.new(1, -20, 1, -54),
	Position = UDim2.fromOffset(10, 6),
	TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextSize = 13,
	ZIndex = 21,
}, confirm)

local function choice(text, color, x)
	return button({
		Text = text,
		Size = UDim2.new(0.4, 0, 0, 34),
		Position = UDim2.new(x, 0, 1, -44),
		BackgroundColor3 = color,
		BackgroundTransparency = 0,
		ZIndex = 22,
	}, confirm)
end
local yesBtn = choice("Yes", Color3.fromRGB(40, 167, 69), 0.07)
local noBtn = choice("No", Color3.fromRGB(220, 53, 69), 0.53)

local confirmStep, confirmName, confirmAction = 0, "", nil

-- the final "Yes" sits where the first one was, so it stays locked briefly to stop double taps
local YES_GREEN = Color3.fromRGB(40, 167, 69)
local FINAL_YES_DELAY = 1.3
local yesLocked = false
local lockToken = 0

local function setYesLock(locked)
	lockToken += 1
	yesLocked = locked
	yesBtn.BackgroundColor3 = locked and Color3.fromRGB(110, 110, 120) or YES_GREEN
	yesBtn.Text = locked and "Wait..." or "Yes"
end

local function askClear(name, action)
	setYesLock(false)
	confirmStep, confirmName, confirmAction = 1, name, action
	confirmText.Text = "are you sure about deleting the whole chat history? 🤨"
	confirm.Visible = true
end

yesBtn.Activated:Connect(function()
	if yesLocked then
		return
	end
	if confirmStep == 1 then
		confirmStep = 2
		setYesLock(true)
		local mine = lockToken
		task.delay(FINAL_YES_DELAY, function()
			if lockToken == mine then
				setYesLock(false)
			end
		end)
		confirmText.Text = "are you really really sure about this? Deleting this means the whole "
			.. confirmName .. " chat history will be wiped and will never be returned again😔"
	elseif confirmStep == 2 then
		confirmStep = 0
		confirm.Visible = false
		confirmAction()
	end
end)

noBtn.Activated:Connect(function()
	confirmStep = 0
	confirm.Visible = false
end)

local history = {} -- {box, name, display, rich, text}, searched by the Find tab
local onCleared -- set once the Find tab exists

local function wipe(scroll)
	for _, l in logs[scroll] do
		l:Destroy()
	end
	logs[scroll] = {}
	copyState[scroll].box.Visible = false
end

local function logColumn(title, parent, top)
	top = top or 0
	local col = make("Frame", {
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.92,
	}, parent)
	round(col, 12)
	stroke(col, 0.82, 1)

	textLabel({
		Text = title,
		Size = UDim2.new(1, -118, 0, 22),
		Position = UDim2.fromOffset(8, 2),
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, col)

	local clear = button({
		Text = "Clear",
		Size = UDim2.fromOffset(44, 18),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 4),
		TextSize = 10,
	}, col)

	local copyBtn = button({
		Text = "Copy: OFF",
		Size = UDim2.fromOffset(58, 18),
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -53, 0, 4),
		TextSize = 9,
	}, col)

	local scroll = make("ScrollingFrame", {
		Size = UDim2.new(1, -8, 1, -28 - top),
		Position = UDim2.fromOffset(4, 26 + top),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, col)
	make("UIListLayout", {Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder}, scroll)

	local hint = textLabel({
		Text = HINT,
		Size = UDim2.new(1, -16, 0, 22),
		Position = UDim2.fromOffset(8, 22 + top),
		TextSize = 9,
		TextWrapped = true,
		Visible = false,
	}, col)

	-- fallback when there's no clipboard function: a box you can select and copy from
	local box = make("TextBox", {
		Size = UDim2.new(1, -8, 1, -28 - top),
		Position = UDim2.fromOffset(4, 26 + top),
		BackgroundColor3 = DARK,
		TextColor3 = WHITE,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextWrapped = true,
		TextEditable = false,
		ClearTextOnFocus = false,
		Visible = false,
		ZIndex = 5,
	}, col)
	box.FocusLost:Connect(function()
		box.Visible = false
	end)

	local state = {on = false, hint = hint, box = box}
	copyState[scroll] = state

	copyBtn.Activated:Connect(function()
		state.on = not state.on
		copyBtn.Text = state.on and "Copy: ON" or "Copy: OFF"
		hint.Visible = state.on
		scroll.Position = UDim2.fromOffset(4, (state.on and 46 or 26) + top)
		scroll.Size = UDim2.new(1, -8, 1, (state.on and -48 or -28) - top)
		if not state.on then
			box.Visible = false
		end
	end)

	logs[scroll] = {}
	clear.Activated:Connect(function()
		askClear(title, function()
			wipe(scroll)
			onCleared(scroll)
		end)
	end)

	return scroll
end

-- normal chat on top, behavior logs and PM spy side by side under it
local chatScroll = logColumn("Chat logs", pages.Logs)
local cmdScroll = logColumn("Behavior ( ; )", pages.Logs)
local spyScroll = logColumn("Chat spy (PM)", pages.Logs)

chatScroll.Parent.Size = UDim2.new(1, 0, 0.46, -3)
for side, scroll in {cmdScroll, spyScroll} do
	scroll.Parent.Size = UDim2.new(0.5, -3, 0.54, -3)
	scroll.Parent.Position = UDim2.new((side - 1) * 0.5, (side - 1) * 3, 0.46, 3)
end

local function esc(s)
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function copyText(state, text)
	if setclipboard and pcall(setclipboard, text) then
		state.hint.Text = "copied!"
		task.delay(1.5, function()
			state.hint.Text = HINT
		end)
	else
		state.box.Text = text
		state.box.Visible = true
		state.box:CaptureFocus()
		state.box.SelectionStart = 1
		state.box.CursorPosition = #text + 1
	end
end

-- while a line is being pressed or hovered in copy mode it becomes a white oval with dark text
local function makeCopyable(line, state, value)
	local rich = line.Text
	local token = 0

	local function restore()
		line.RichText = true
		line.Text = rich
		line.TextColor3 = WHITE
		line.BackgroundTransparency = 1
	end

	local function highlight()
		if not state.on then
			return
		end
		token += 1
		if line.RichText then
			local plain = line.ContentText
			line.RichText = false
			line.Text = plain
		end
		line.TextColor3 = DARK
		line.BackgroundTransparency = 0
	end

	local function release(delay)
		local mine = token
		task.delay(delay, function()
			if token == mine then
				restore()
			end
		end)
	end

	line.Active = true
	line.MouseEnter:Connect(highlight)
	line.MouseLeave:Connect(function()
		release(0)
	end)
	line.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.Touch then
			highlight()
			release(2) -- scrolling can swallow the release event
		elseif t == Enum.UserInputType.MouseButton2 and state.on then
			highlight()
			copyText(state, value)
		end
	end)
	line.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			release(0.4)
		end
	end)
	line.TouchLongPress:Connect(function(_, pressState)
		if pressState == Enum.UserInputState.Begin and state.on then
			highlight()
			copyText(state, value)
			release(1)
		end
	end)
end

local function addLine(scroll, rich, value)
	local list = logs[scroll]
	local atBottom = scroll.CanvasPosition.Y >= scroll.AbsoluteCanvasSize.Y - scroll.AbsoluteSize.Y - 10

	lineCounter += 1
	local l = make("TextLabel", {
		Size = UDim2.new(1, -6, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
		RichText = true,
		Text = rich,
		TextWrapped = true,
		TextColor3 = WHITE,
		Font = Enum.Font.Gotham,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = lineCounter,
	}, scroll)
	round(l, 11)
	make("UIPadding", {PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6)}, l)
	makeCopyable(l, copyState[scroll], value)

	table.insert(list, l)
	if #list > LOG_MAX then
		table.remove(list, 1):Destroy()
	end

	if atBottom then
		task.spawn(function()
			task.wait()
			scroll.CanvasPosition = Vector2.new(0, scroll.AbsoluteCanvasSize.Y)
		end)
	end
end

---------------------------------------------------------------------
-- FIND TAB: every saved message of one player
---------------------------------------------------------------------
local findScroll = logColumn("Overall player chat", findPage, 30)
findScroll.Parent.Size = UDim2.fromScale(1, 1)

local search = make("TextBox", {
	Size = UDim2.new(1, -12, 0, 26),
	Position = UDim2.fromOffset(6, 26),
	BackgroundColor3 = DARK,
	TextColor3 = WHITE,
	Font = Enum.Font.Gotham,
	TextSize = 12,
	Text = "",
	PlaceholderText = "username or display name",
	ClearTextOnFocus = false,
}, findScroll.Parent)
round(search, 10)

local function query()
	return (search.Text:lower():gsub("^[%s@]+", ""):gsub("%s+$", ""))
end

local function matches(entry, q)
	return q ~= "" and (entry.name:lower():sub(1, #q) == q or entry.display:lower():sub(1, #q) == q)
end

local function refreshFind()
	wipe(findScroll)
	local q = query()
	local found = {}
	for i = #history, 1, -1 do
		if #found >= LOG_MAX then
			break
		end
		if matches(history[i], q) then
			table.insert(found, history[i])
		end
	end
	for i = #found, 1, -1 do
		addLine(findScroll, found[i].rich, found[i].text)
	end
end
search:GetPropertyChangedSignal("Text"):Connect(refreshFind)

onCleared = function(scroll)
	if scroll == findScroll then
		table.clear(history)
		return
	end
	for i = #history, 1, -1 do
		if history[i].box == scroll then
			table.remove(history, i)
		end
	end
	refreshFind()
end

local function record(box, name, rich, text)
	local p = Players:FindFirstChild(name)
	local entry = {box = box, name = name, display = p and p.DisplayName or name, rich = rich, text = text}
	table.insert(history, entry)
	if #history > 1000 then
		table.remove(history, 1)
	end
	addLine(box, rich, text)
	if matches(entry, query()) then
		addLine(findScroll, rich, text)
	end
end

local function onChat(name, text)
	text = text:sub(1, 200)
	if not text:find("%S") then
		return
	end
	local stamp = '<font color="#9aa8ff">' .. os.date("%H:%M") .. "</font> <b>" .. esc(name) .. "</b>: "

	if text:sub(1, 1) == ";" then
		if name == lp.Name then
			return -- your own silent commands stay out of the logs
		end
		record(cmdScroll, name, stamp .. '<font color="#ffd479">' .. esc(text) .. "</font>", text)
		if not (isOpen and currentTab == "Logs") then
			unread = true
			refreshBadges()
		end
	else
		record(chatScroll, name, stamp .. esc(text), text)
	end
end

-- sender in white, receiver in black (white outline keeps black readable on the dark box)
local function onWhisper(sender, receiver, text)
	local stamp = '<font color="#9aa8ff">' .. os.date("%H:%M") .. "</font> [PM] "
	local from = '<font color="#ffffff"><b>' .. esc(sender) .. "</b></font>"
	local to = '<stroke color="#ffffff" thickness="1"><font color="#000000"><b>' .. esc(receiver) .. "</b></font></stroke>"
	record(spyScroll, sender, stamp .. from .. " to " .. to .. ": " .. esc(text:sub(1, 200)), text)
end

-- The game's chat script blanks ";" messages inside OnIncomingMessage, so MessageReceived
-- and Chatted only get " ". The original text has to be read inside that callback.
local serverFeed = false
local seenIds, seenOrder = {}, {}

local function spy(message)
	local source = message.TextSource
	if not source or message.Status ~= Enum.TextChatMessageStatus.Success then
		return
	end
	local id = message.MessageId
	if seenIds[id] then
		return
	end
	seenIds[id] = true
	table.insert(seenOrder, id)
	if #seenOrder > 200 then
		seenIds[table.remove(seenOrder, 1)] = nil
	end

	local p = Players:GetPlayerByUserId(source.UserId)
	local name = p and p.Name or source.Name

	-- whisper channels are named "RBXWhisper:<userId>_<userId>"
	local channel = message.TextChannel
	local a, b = string.match(channel and channel.Name or "", "^RBXWhisper:(%d+)_(%d+)$")
	if a then
		local otherId = tonumber(a) == source.UserId and tonumber(b) or tonumber(a)
		local other = Players:GetPlayerByUserId(otherId)
		task.defer(onWhisper, name, other and other.Name or tostring(otherId), message.Text)
		return
	end

	-- deferred so a UI error can never break the game's chat
	if not serverFeed then
		task.defer(onChat, name, message.Text)
	end
end

local function currentCallback()
	if not getcallbackvalue then
		return false, nil
	end
	return pcall(getcallbackvalue, TextChatService, "OnIncomingMessage")
end

local chatHook
local function hookChat()
	local _, original = currentCallback()
	if type(original) ~= "function" then
		original = nil
	end
	chatHook = function(message)
		spy(message)
		if original then
			return original(message)
		end
		return nil
	end
	TextChatService.OnIncomingMessage = chatHook
end
hookChat()

if currentCallback() then
	-- the game's script may set its callback after this one; wrap it again if it does
	task.spawn(function()
		while gui.Parent do
			task.wait(2)
			local ok, active = currentCallback()
			if ok and active ~= chatHook then
				hookChat()
			end
		end
	end)
else
	warn("[AdminPanel] can't read the game's chat callback: its chat effects are off while this runs")
end

---------------------------------------------------------------------
-- RELAY TAB: on/off + ban players from all commands
---------------------------------------------------------------------
local relayPage = pages.Relay

local relayToggle = button({
	Size = UDim2.new(1, 0, 0, 36),
	TextSize = 14,
}, relayPage)

local function paintRelay()
	relayToggle.Text = enabled and "Relay: ON" or "Relay: OFF"
	relayToggle.BackgroundColor3 = enabled and C.green or C.red
	relayToggle.BackgroundTransparency = 0.2
end
paintRelay()

relayToggle.Activated:Connect(function()
	enabled = not enabled
	paintRelay()
end)

textLabel({
	Text = "Blacklisted players can't use any commands",
	Size = UDim2.new(1, 0, 0, 16),
	Position = UDim2.fromOffset(2, 76),
	TextColor3 = C.muted,
	TextSize = 11,
}, relayPage)

local playerList = make("ScrollingFrame", {
	Size = UDim2.new(1, 0, 1, -94),
	Position = UDim2.fromOffset(0, 94),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, relayPage)
make("UIListLayout", {Padding = UDim.new(0, 4)}, playerList)

local banGet, banSet -- set by the loader below
local nameCache = {}

local function nameFor(id)
	if nameCache[id] then
		return nameCache[id]
	end
	local ok, n = pcall(function()
		return Players:GetNameFromUserIdAsync(id)
	end)
	nameCache[id] = ok and n or tostring(id)
	return nameCache[id]
end

local function addPlayerRow(userId, text)
	local row = make("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.9,
	}, playerList)
	round(row, 10)
	stroke(row, 0.85, 1)

	local nameLabel = textLabel({
		Text = text,
		Size = UDim2.new(1, -94, 1, 0),
		Position = UDim2.fromOffset(10, 0),
		TextSize = 12,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)

	local b = button({
		Size = UDim2.fromOffset(78, 24),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -5, 0.5, 0),
		TextSize = 12,
	}, row)

	local function paint()
		local isBanned = bannedUsers[userId]
		b.Text = isBanned and "Remove" or "Blacklist"
		b.BackgroundColor3 = isBanned and C.green or C.red
		b.BackgroundTransparency = 0.2
	end
	paint()

	b.Activated:Connect(function()
		bannedUsers[userId] = (not bannedUsers[userId]) or nil
		paint()
		if banSet then
			banSet:FireServer(userId, bannedUsers[userId] == true)
		end
		saveData()
	end)

	return nameLabel
end

local function rebuildPlayers()
	for _, c in playerList:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end

	for _, p in Players:GetPlayers() do
		if p ~= lp then
			addPlayerRow(p.UserId, p.DisplayName .. " (@" .. p.Name .. ")")
		end
	end

	-- banned players who aren't here right now (so you can unban them)
	for id in bannedUsers do
		if not Players:GetPlayerByUserId(id) then
			local nameLabel = addPlayerRow(id, "loading...")
			task.spawn(function()
				nameLabel.Text = "@" .. nameFor(id) .. " (offline)"
			end)
		end
	end
end

-- blacklist someone by username or user ID, even if they aren't in the server
local blackBox = textBox("username or user ID", {
	Size = UDim2.new(1, -92, 0, 30),
	Position = UDim2.fromOffset(0, 42),
}, relayPage)

local blackBtn = button({
	Text = "Blacklist",
	Size = UDim2.fromOffset(84, 30),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 42),
	BackgroundColor3 = C.red,
}, relayPage)

local function addBlacklist()
	local typed = blackBox.Text:gsub("[%s@]", "")
	if typed == "" then
		say("Type a username or user ID", 2)
		return
	end
	local id = tonumber(typed)
	if not id then
		local ok, found = pcall(function()
			return Players:GetUserIdFromNameAsync(typed)
		end)
		id = ok and found or nil
	end
	if not id or id <= 0 or id % 1 ~= 0 then
		say("Player not found: " .. typed, 2.5)
		return
	end
	if id == lp.UserId then
		say("That's you", 2)
		return
	end
	bannedUsers[id] = true
	if banSet then
		banSet:FireServer(id, true)
	end
	saveData()
	blackBox.Text = ""
	say("Blacklisted: " .. typed, 2)
	rebuildPlayers()
end

blackBtn.Activated:Connect(addBlacklist)
blackBox.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		addBlacklist()
	end
end)

Players.PlayerAdded:Connect(rebuildPlayers)
Players.PlayerRemoving:Connect(function()
	task.defer(rebuildPlayers)
end)

---------------------------------------------------------------------
-- TAP TAB: type a command, turn tap mode on, then tap a player
---------------------------------------------------------------------
local setOpen -- defined below

local tapPage = make("ScrollingFrame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, pages.Tap)
make("UIListLayout", {Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder}, tapPage)

local cmdBox = textBox("command (e.g. freeze)", {Size = UDim2.new(1, -6, 0, 34), LayoutOrder = 1}, tapPage)
local amtBox = textBox("amount (optional)", {Size = UDim2.new(1, -6, 0, 34), LayoutOrder = 2}, tapPage)

local tapToggle = button({
	Size = UDim2.new(1, -6, 0, 36),
	TextSize = 14,
	LayoutOrder = 3,
}, tapPage)

textLabel({
	Text = "Tap mode allows you to instantly say your desired commands by clicking or tapping on someone.",
	Size = UDim2.new(1, -6, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	TextColor3 = C.muted,
	TextSize = 12,
	TextWrapped = true,
	TextYAlignment = Enum.TextYAlignment.Top,
	LayoutOrder = 4,
}, tapPage)

local function cleanCmd()
	local c = cmdBox.Text:lower():gsub("[^%w]", "")
	return c
end

local function paintTap()
	tapToggle.Text = tapOn and "Tap mode: ON" or "Tap mode: OFF"
	tapToggle.BackgroundColor3 = tapOn and C.green or C.red
	tapToggle.BackgroundTransparency = 0.2
	if tapOn then
		say("TAP MODE: " .. cleanCmd() .. " (tap a player)")
	else
		banner.Visible = false
	end
end
paintTap()

tapToggle.Activated:Connect(function()
	if not tapOn and cleanCmd() == "" then
		say("Type a command first", 2)
		return
	end
	tapOn = not tapOn
	paintTap()
	if tapOn then
		setOpen(false)
	end
end)

cmdBox.FocusLost:Connect(function()
	if tapOn then
		paintTap()
	end
end)

local mouse = lp:GetMouse()

local function overOwnGui()
	local pg = lp:FindFirstChild("PlayerGui")
	if not pg then
		return false
	end
	local loc = UserInputService:GetMouseLocation()
	for _, g in pg:GetGuiObjectsAtPosition(loc.X, loc.Y) do
		if g:IsDescendantOf(gui) then
			return true
		end
	end
	return false
end

local lastTapAt = 0

mouse.Button1Down:Connect(function()
	if not tapOn then
		return
	end
	if UserInputService:GetFocusedTextBox() or overOwnGui() then
		return
	end

	local hit = mouse.Target
	if not hit then
		return
	end

	local model = hit:FindFirstAncestorOfClass("Model")
	local p = model and Players:GetPlayerFromCharacter(model)
	if not p then
		return
	end

	if os.clock() - lastTapAt < 0.7 then
		return -- avoid double taps
	end
	lastTapAt = os.clock()

	local cmd = cleanCmd()
	if cmd == "" then
		say("Type a command first", 2)
		return
	end

	local nm = cmdName(p)
	if not nm then
		say("Can't target " .. p.Name .. " (name has _)", 2.5)
		return
	end

	local out = OUT_PREFIX .. cmd .. SEPARATOR .. nm
	local amt = tonumber(amtBox.Text)
	if amt then
		out = out .. SEPARATOR .. amt
	end

	enqueue(out)
	say("Sent: " .. cmd .. " > " .. p.DisplayName)

	task.delay(2, function()
		if tapOn then
			paintTap()
		end
	end)
end)

---------------------------------------------------------------------
-- CMDS TAB: ban / unban command words (oval chips)
---------------------------------------------------------------------
local selected = {}
local cmdSet -- RemoteEvent that saves the list (set by the loader)

-- 1) add a command (on top)
local addBox = textBox("add a command to ban, or type to search", {
	Size = UDim2.new(1, -70, 0, 32),
}, cmdsPage)

local addBtn = button({
	Text = "+ Add",
	Size = UDim2.fromOffset(62, 32),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 0),
	BackgroundColor3 = C.green,
	TextSize = 13,
}, cmdsPage)

-- 2) tiny controls above the box
local countLabel = textLabel({
	Text = "",
	Size = UDim2.new(1, -120, 0, 18),
	Position = UDim2.fromOffset(2, 38),
	TextColor3 = C.muted,
	TextSize = 11,
}, cmdsPage)

local delBtn = button({
	Text = "Delete (0)",
	Size = UDim2.fromOffset(66, 18),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, 0, 0, 38),
	BackgroundColor3 = C.red,
	TextSize = 10,
}, cmdsPage)

local resetBtn = button({
	Text = "Reset",
	Size = UDim2.fromOffset(42, 18),
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -72, 0, 38),
	TextSize = 10,
}, cmdsPage)

-- 3) the box of choices
local chipBox = make("ScrollingFrame", {
	Size = UDim2.new(1, 0, 1, -60),
	Position = UDim2.fromOffset(0, 60),
	BackgroundColor3 = WHITE,
	BackgroundTransparency = 0.92,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, cmdsPage)
round(chipBox, 12)
stroke(chipBox, 0.82, 1)
make("UIPadding", {
	PaddingTop = UDim.new(0, 8),
	PaddingLeft = UDim.new(0, 8),
	PaddingRight = UDim.new(0, 4),
	PaddingBottom = UDim.new(0, 4),
}, chipBox)
make("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	Wraps = true,
	SortOrder = Enum.SortOrder.LayoutOrder,
}, chipBox)

local function selCount()
	local n = 0
	for _ in selected do
		n += 1
	end
	return n
end

local function updateCmdControls()
	local n = selCount()
	delBtn.Text = "Delete (" .. n .. ")"
	delBtn.BackgroundTransparency = n > 0 and 0.15 or 0.7
	countLabel.Text = "Banned commands: " .. #bannedList .. "  -  tap to select"
end

local function paintChip(chip, word)
	local on = selected[word]
	chip.BackgroundColor3 = on and C.accent or WHITE
	chip.BackgroundTransparency = on and 0.15 or 0.85
end

local function rebuildChips()
	for _, c in chipBox:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end

	-- forget selections that no longer exist
	local still = {}
	for _, w in bannedList do
		still[w] = true
	end
	for w in selected do
		if not still[w] then
			selected[w] = nil
		end
	end

	local filter = normWord(addBox.Text)

	for i = #bannedList, 1, -1 do -- newest first
		local word = bannedList[i]
		if filter == "" or word:find(filter, 1, true) then
			local wrap = make("Frame", {
				Size = UDim2.fromOffset(0, 30),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundTransparency = 1,
				LayoutOrder = #bannedList - i,
			}, chipBox)
			make("UIPadding", {PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6)}, wrap)

			local chip = make("TextButton", {
				Text = word,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				TextColor3 = WHITE,
				Font = Enum.Font.Gotham,
				TextSize = 12,
				AutoButtonColor = false,
			}, wrap)
			make("UICorner", {CornerRadius = UDim.new(1, 0)}, chip) -- oval
			make("UIPadding", {PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 11)}, chip)
			stroke(chip, 0.75, 1)
			paintChip(chip, word)

			chip.Activated:Connect(function()
				selected[word] = (not selected[word]) or nil
				paintChip(chip, word)
				updateCmdControls()
			end)
		end
	end

	updateCmdControls()
end

local function saveCmds()
	saveData()
	if cmdSet then
		cmdSet:FireServer(bannedList)
	end
end

addBox:GetPropertyChangedSignal("Text"):Connect(rebuildChips)

addBtn.Activated:Connect(function()
	local ok, info = addBannedWord(addBox.Text)
	if ok then
		addBox.Text = ""
		say("Banned: " .. info, 2)
		rebuildChips()
		saveCmds()
	else
		say(info, 2)
	end
end)

addBox.FocusLost:Connect(function(enterPressed)
	if enterPressed and addBox.Text ~= "" then
		local ok, info = addBannedWord(addBox.Text)
		if ok then
			addBox.Text = ""
			say("Banned: " .. info, 2)
			rebuildChips()
			saveCmds()
		else
			say(info, 2)
		end
	end
end)

delBtn.Activated:Connect(function()
	local n = selCount()
	if n == 0 then
		return
	end
	removeBannedWords(selected)
	selected = {}
	say("Unbanned " .. n .. " command(s)", 2)
	rebuildChips()
	saveCmds()
end)

local resetArmed = false
resetBtn.Activated:Connect(function()
	if not resetArmed then
		resetArmed = true
		resetBtn.Text = "Sure?"
		task.delay(3, function()
			resetArmed = false
			resetBtn.Text = "Reset"
		end)
		return
	end
	resetArmed = false
	resetBtn.Text = "Reset"
	bannedList = table.clone(DEFAULT_BANNED)
	rebuildSet()
	selected = {}
	say("Command list reset", 2)
	rebuildChips()
	saveCmds()
end)

rebuildChips()

---------------------------------------------------------------------
-- LOAD SAVED LISTS + LOG FEED FROM BanStore
---------------------------------------------------------------------
task.spawn(function()
	local function find(name, secs)
		return ReplicatedStorage:WaitForChild(name, secs)
	end

	banGet = find("RelayBanGet", 8)
	banSet = find("RelayBanSet", 2)
	local cmdGet = find("RelayCmdGet", 2)
	cmdSet = find("RelayCmdSet", 2)
	local logRemote = find("RelayLog", 2)

	if not (banGet and banSet and cmdGet and cmdSet and logRemote) then
		warn("[AdminPanel] BanStore script not found. Lists won't be saved and the Logs tab uses client chat only.")
	end

	-- the BanStore server feed sees hidden commands too, so it replaces client chat
	if logRemote then
		serverFeed = true
		logRemote.OnClientEvent:Connect(function(_, name, text)
			onChat(name, text)
		end)
	end

	if banGet then
		local ok, saved = pcall(function()
			return banGet:InvokeServer()
		end)
		if ok and type(saved) == "table" then
			for id in saved do
				bannedUsers[tonumber(id)] = true
			end
			saveData()
			rebuildPlayers()
		end
	end

	if cmdGet then
		local ok, saved = pcall(function()
			return cmdGet:InvokeServer()
		end)
		if ok and type(saved) == "table" then
			bannedList = {}
			for _, w in saved do
				local n = normWord(w)
				if n ~= "" then
					table.insert(bannedList, n)
				end
			end
			rebuildSet()
			rebuildChips()
			saveData()
			if DEBUG then
				print("[AdminPanel] loaded saved command list:", #bannedList)
			end
		end
	end
end)

---------------------------------------------------------------------
-- OPEN / CLOSE
---------------------------------------------------------------------
local TWEEN = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

setOpen = function(open)
	if open == isOpen then
		return
	end
	isOpen = open

	if open then
		local vp = gui.AbsoluteSize
		win.Size = UDim2.fromOffset(math.min(winW, vp.X * 0.96), math.min(winH, vp.Y * 0.92))
		win.Visible = true
		TweenService:Create(win, TWEEN, {GroupTransparency = 0}):Play()
		TweenService:Create(scale, TWEEN, {Scale = 1}):Play()
		blurTo(14)
		rebuildPlayers()
		if currentTab == "Logs" then
			unread = false
		end
		refreshBadges()
	else
		TweenService:Create(win, TWEEN, {GroupTransparency = 1}):Play()
		TweenService:Create(scale, TWEEN, {Scale = 0.92}):Play()
		blurTo(0)
		task.delay(0.25, function()
			if not isOpen then
				win.Visible = false
			end
		end)
		refreshBadges()
	end
end

closeBtn.Activated:Connect(function()
	setOpen(false)
end)

-- the GIF button: tap = open/close, drag = move it (it stays inside the screen)
do
	local function place(x, y)
		local limit = gui.AbsoluteSize - toggleBtn.AbsoluteSize
		toggleBtn.Position = UDim2.fromOffset(math.clamp(x, 0, math.max(limit.X, 0)),
			math.clamp(y, 0, math.max(limit.Y, 0)))
	end

	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() -- rotation or resize
		local at = toggleBtn.AbsolutePosition - gui.AbsolutePosition
		place(at.X, at.Y)
	end)

	local drag, start, origin, moved

	toggleBtn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1 then
			drag, start, origin, moved = input, input.Position, toggleBtn.AbsolutePosition - gui.AbsolutePosition, false
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not drag then
			return
		end
		local mouseMove = drag.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		if input ~= drag and not mouseMove then
			return
		end
		local delta = input.Position - start
		if delta.Magnitude > 8 then
			moved = true
		end
		if moved then
			place(origin.X + delta.X, origin.Y + delta.Y)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input ~= drag then
			return
		end
		drag = nil
		if not moved then
			setOpen(not isOpen)
		end
	end)
end

---------------------------------------------------------------------
-- CUSTOM TAB
---------------------------------------------------------------------
do
	local page = make("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, pages.Custom)
	make("UIListLayout", {Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder}, page)

	local order = 0
	local function nextOrder()
		order += 1
		return order
	end
	local function label(text, color, parent)
		return textLabel({
			Text = text,
			Size = UDim2.new(1, -6, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextColor3 = color,
			TextSize = 11,
			TextWrapped = true,
			LayoutOrder = nextOrder(),
		}, parent)
	end

	-- one command: active button + arrow, arrow label, info, hidden manual controls
	local function section(key, title, manualName, info)
		local row = make("Frame", {
			Size = UDim2.new(1, -6, 0, 32),
			BackgroundTransparency = 1,
			LayoutOrder = nextOrder(),
		}, page)
		local active = button({
			Size = UDim2.new(1, -72, 1, 0),
			BackgroundColor3 = C.green,
		}, row)
		local arrow = button({
			Text = "▶",
			Size = UDim2.fromOffset(36, 32),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
		}, row)
		local infoLabel = label("ℹ️ " .. info, WHITE, page)
		infoLabel.Visible = false
		local help = button({
			Text = "(?)",
			Size = UDim2.fromOffset(24, 24),
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -42, 0, 4),
			TextSize = 10,
		}, row)
		help.Activated:Connect(function()
			infoLabel.Visible = not infoLabel.Visible
		end)

		local panel = make("Frame", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Visible = false,
			LayoutOrder = nextOrder(),
		}, page)
		make("UIListLayout", {Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder}, panel)

		local function paint()
			active.Text = title .. (customOn[key] and ": ACTIVE" or ": OFF")
			active.BackgroundColor3 = customOn[key] and C.green or C.red
		end
		paint()
		active.Activated:Connect(function()
			customOn[key] = not customOn[key]
			paint()
		end)
		arrow.Activated:Connect(function()
			panel.Visible = not panel.Visible
			arrow.Text = panel.Visible and "▼" or "▶"
		end)
		return panel
	end

	local function box(placeholder, panel)
		return textBox(placeholder, {Size = UDim2.new(1, -6, 0, 30), LayoutOrder = nextOrder()}, panel)
	end
	local function act(text, color, panel, fn)
		local b = button({
			Text = text,
			Size = UDim2.new(1, -6, 0, 30),
			BackgroundColor3 = color,
			LayoutOrder = nextOrder(),
		}, panel)
		b.Activated:Connect(function()
			say(fn() and (text .. ": ok") or (text .. ": check the fields"), 2)
		end)
	end

	-- holds the stone only while a command is sent; it must be in your backpack
	order += 1
	local equipBtn = button({
		Text = "Auto-equip Arkenstone: OFF",
		Size = UDim2.new(1, -6, 0, 30),
		BackgroundColor3 = C.red,
		LayoutOrder = order,
	}, page)
	equipBtn.Activated:Connect(function()
		autoEquip = not autoEquip
		equipBtn.Text = "Auto-equip Arkenstone: " .. (autoEquip and "ON" or "OFF")
		equipBtn.BackgroundColor3 = autoEquip and C.green or C.red
	end)

	order += 1
	local ownCmd = textBox("your command, e.g. fly", {Size = UDim2.new(1, -6, 0, 30), LayoutOrder = order}, page)
	order += 1
	local runBtn = button({
		Text = "Run my command",
		Size = UDim2.new(1, -6, 0, 30),
		BackgroundColor3 = C.accent,
		LayoutOrder = order,
	}, page)
	runBtn.Activated:Connect(function()
		local body = ownCmd.Text:gsub("^[%s;]+", "")
		if body ~= "" then
			enqueue(OUT_PREFIX .. body)
		end
	end)

	local punishPanel = section("punish", "Punish cmd", "punish",
		'Chat: "punish james" = freeze, blind, mute, glitch. "unpunish james" or "relieve james" = unblind, unfreeze, unmute, tospawn. Only you can use it. Unpunish works even when OFF.')
	local punishTarget = box("target (username or display name)", punishPanel)
	act("Punish", C.red, punishPanel, function()
		return custom.punish(lp, {"punish", punishTarget.Text})
	end)
	act("Unpunish", C.green, punishPanel, function()
		return custom.unpunish(lp, {"unpunish", punishTarget.Text})
	end)

	local function simple(key, title, info)
		local panel = section(key, title, key, info)
		local target = box("target (username or display name)", panel)
		act("Run " .. key, C.accent, panel, function()
			return not containsBanned({key, target.Text}) and custom[key](lp, {key, target.Text})
		end)
	end
	simple("execute", "Execute cmd", 'Chat: "execute james" = freeze and bring james, then gives you gear 94794847.')
	simple("ghost", "Ghost cmd", 'Chat: "ghost james" = invisible, mute, fly and noclip on james.')
	simple("dj", "DJ cmd", 'Chat: "dj james" = gives james gear 193769809.')

	local keepPanel = section("permanent", "Permanent enlighten", "enlighten",
		'Chat: "permanent enlighten james" keeps james enlightened while you are in the server. "stop enlighten james" stops it, even when OFF.')
	local keepTarget = box("target (username or display name)", keepPanel)
	act("Start enlighten", C.accent, keepPanel, function()
		return custom.permanent(lp, {"permanent", "enlighten", keepTarget.Text})
	end)
	act("Stop enlighten", C.red, keepPanel, function()
		return custom.stop(lp, {"stop", "enlighten", keepTarget.Text})
	end)

	local loopPanel = section("loop", "Loop cmd", "loop",
		'Chat: "loop boombox james 7 5" = command, target, times (max ' .. MAX_LOOP_TIMES .. '), loop again in 5 seconds (0 = 1.5 seconds). "unloop" stops it, even when OFF.')
	local loopCmd = box("loop command (e.g. boombox)", loopPanel)
	local loopTarget = box("target (username or display name)", loopPanel)
	local loopAmount = box("amount (optional)", loopPanel)
	local loopTimes = box("times (1-" .. MAX_LOOP_TIMES .. ")", loopPanel)
	local loopEvery = box("loop again in (seconds)", loopPanel)
	act("Start loop", C.accent, loopPanel, function()
		local args = {"loop", (loopCmd.Text:gsub("[^%w]", "")), loopTarget.Text}
		if loopAmount.Text ~= "" then
			table.insert(args, loopAmount.Text)
		end
		table.insert(args, loopTimes.Text)
		table.insert(args, loopEvery.Text)
		return not containsBanned(args) and custom.loop(lp, args)
	end)
	act("Stop all loops", C.red, loopPanel, function()
		return custom.unloop(lp)
	end)
end

---------------------------------------------------------------------
-- SUB-TABS: Find lives inside Logs, command words live inside Relay
---------------------------------------------------------------------
do
	local function subTabs(page, firstName, secondName, second)
		local first = make("Frame", {BackgroundTransparency = 1}, nil)
		for _, child in page:GetChildren() do
			child.Parent = first
		end
		first.Parent = page
		second.Parent = page

		local buttons = {}
		local function show(which)
			first.Visible = which == 1
			second.Visible = which == 2
			for i, b in buttons do
				b.BackgroundColor3 = i == which and C.accent or WHITE
				b.BackgroundTransparency = i == which and 0.2 or 0.86
			end
		end
		for i, view in {first, second} do
			view.Position = UDim2.fromOffset(0, 26)
			view.Size = UDim2.new(1, 0, 1, -26)
			buttons[i] = button({
				Text = i == 1 and firstName or secondName,
				Size = UDim2.new(0.5, -3, 0, 22),
				Position = UDim2.new((i - 1) * 0.5, (i - 1) * 3, 0, 0),
				TextSize = 11,
			}, page)
			buttons[i].Activated:Connect(function()
				show(i)
			end)
		end
		show(1)
	end

	subTabs(pages.Logs, "Live logs", "Find player", findPage)
	subTabs(pages.Relay, "Relay", "Cmd words", cmdsPage)
end

---------------------------------------------------------------------
-- MAIN TAB: your profile and the server's age
---------------------------------------------------------------------
do
	local page = make("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, pages.Main)

	local banner = make("Frame", {
		Size = UDim2.new(1, -8, 0, 80),
		Position = UDim2.fromOffset(2, 2),
		BackgroundColor3 = Color3.fromRGB(45, 45, 52), -- light black
		BorderSizePixel = 0,
	}, page)
	round(banner, 14)

	local avatar = make("ImageLabel", {
		Size = UDim2.fromOffset(72, 72),
		Position = UDim2.fromOffset(4, 4),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 0.88,
		Image = "rbxthumb://type=AvatarHeadShot&id=" .. lp.UserId .. "&w=150&h=150",
	}, banner)
	round(avatar, 36)

	local function line(text, y, x, size, color, font, parent)
		return textLabel({
			Text = text,
			Size = UDim2.new(1, -x - 8, 0, 18),
			Position = UDim2.fromOffset(x, y),
			TextSize = size,
			TextColor3 = color,
			Font = font or Enum.Font.Gotham,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, parent or page)
	end

	local greeting = line("", 18, 86, 15, WHITE, Enum.Font.Code, banner)
	line("@" .. lp.Name, 42, 86, 12, C.muted, nil, banner)
	local serverAge = line("", 90, 8, 12, WHITE)

	-- "decoding" greeting: random symbols that settle into the real letters, left to right
	local GLYPHS = "!#$%&*+=?@<>/0123456789ABCDEFXYZ"
	local chars = {}
	for _, code in utf8.codes("Hello there 👋 " .. lp.DisplayName) do
		table.insert(chars, utf8.char(code))
	end

	local run = 0
	local function decode()
		run += 1
		local mine = run
		task.spawn(function()
			for step = 0, #chars * 2 do
				if run ~= mine then
					return
				end
				local out = {}
				for i, c in chars do
					if i <= step // 2 or c == " " then
						out[i] = c
					else
						local n = math.random(#GLYPHS)
						out[i] = GLYPHS:sub(n, n)
					end
				end
				greeting.Text = table.concat(out)
				task.wait(0.04)
			end
		end)
	end

	-- replay each time the Main tab is shown
	local function onShown()
		if win.Visible and pages.Main.Visible then
			decode()
		end
	end
	pages.Main:GetPropertyChangedSignal("Visible"):Connect(onShown)
	win:GetPropertyChangedSignal("Visible"):Connect(onShown)
	decode()

	task.spawn(function()
		while gui.Parent do
			local t = math.floor(workspace.DistributedGameTime)
			serverAge.Text = string.format("Run time: %dd %02dh %02dm %02ds",
				t // 86400, t // 3600 % 24, t // 60 % 60, t % 60)
			task.wait(1)
		end
	end)
end

showTab("Main")

if DEBUG then
	print("[AdminPanel] ready. Tap the GIF button on the left.")
end

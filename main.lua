local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CoreGui = game:GetService("CoreGui")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local VirtualInputManager = game:GetService("VirtualInputManager")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

local NIGHT3_PLACE_ID = 140260816701736

local SUPPORTED_PLACES = {
	[14896802601] = "My Residence",
	[16667550979] = "My Residence",
	[100255403764514] = "The Bunker",
	[NIGHT3_PLACE_ID] = "Night 3",
}

if not SUPPORTED_PLACES[game.PlaceId] then
	return
end

local CONFIG = {

	ESP_SWEEP_INTERVAL = 15,
	ESP_SWEEP_BUDGET = 1500,
	ESP_PLAYER_INTERVAL = 1,
	ESP_LABEL_INTERVAL = 0.08,
	ESP_MAX_DISTANCE = 2000,
	ACTION_TIMEOUT = 5,
	NOTIFY_TIME = 4,
	DEFAULT_SPRINT_SPEED = 17,
	INF_VALUE = 1e6,
	SURVIVAL_INTERVAL = 1,

	-- ESP name size, in real screen pixels.
	--   MIN  what distant names settle at, never smaller
	--   MAX  the cap when you are close, never bigger
	--   REF  how far the growth reaches; raise it to keep names large further out
	ESP_NAME_MIN = 12,
	ESP_NAME_MAX = 64,
	ESP_NAME_REF = 1400,

	REFILL_TIMEOUT = 3,
	REFILL_CAN_ATTEMPTS = 6,
	PROMPT_INTERVAL = 0.25,
	THREAT_INTERVAL = 0.25,
	SETTINGS_FOLDER = "SulfoxiumHubSettings",
}

-- gethui is missing on some executors and throws on others, so the call is wrapped
-- and the result checked before it is trusted as the UI parent.  Falling back to
-- CoreGui costs a little stealth but always works.
local hiddenUI = CoreGui
if typeof(gethui) == "function" then
	local ok, container = pcall(gethui)
	if ok and typeof(container) == "Instance" then
		hiddenUI = container
	end
end

local ORIGINAL = { lighting = {}, fov = nil }
do
	for _, prop in ipairs({
		"Ambient",
		"OutdoorAmbient",
		"Brightness",
		"GlobalShadows",
		"ShadowSoftness",
		"FogStart",
		"FogEnd",
		"FogColor",
		"ExposureCompensation",
		"EnvironmentDiffuseScale",
		"ColorShift_Top",
		"ColorShift_Bottom",
	}) do
		local ok, value = pcall(function()
			return Lighting[prop]
		end)
		if ok then
			ORIGINAL.lighting[prop] = value
		end
	end

	local camera = Workspace.CurrentCamera
	if camera then
		ORIGINAL.fov = camera.FieldOfView
	end
end

local Exec = {}
do
	local _fireclick = fireclickdetector
	local _fireprompt = fireproximityprompt
	local _mousemoverel = mousemoverel
	local _setclipboard = setclipboard
	local _writefile = writefile
	local _readfile = readfile
	local _isfile = isfile
	local _isfolder = isfolder
	local _makefolder = makefolder
	local _delfile = delfile

	function Exec.clickDetector(detector)
		if typeof(_fireclick) ~= "function" or not detector then
			return false
		end
		return (pcall(_fireclick, detector))
	end

	function Exec.proximityPrompt(prompt)
		if typeof(_fireprompt) ~= "function" or not prompt then
			return false
		end
		return (pcall(_fireprompt, prompt))
	end

	function Exec.mouseMoveRel(dx, dy)
		if typeof(_mousemoverel) ~= "function" then
			return false
		end
		return (pcall(_mousemoverel, dx, dy))
	end

	function Exec.clipboard(text)
		if typeof(_setclipboard) ~= "function" then
			return false
		end
		return (pcall(_setclipboard, text))
	end

	function Exec.ensureFolder(name)
		if typeof(_isfolder) ~= "function" or typeof(_makefolder) ~= "function" then
			return false
		end
		local ok, exists = pcall(_isfolder, name)
		if ok and not exists then
			pcall(_makefolder, name)
		end
		return true
	end

	function Exec.write(path, contents)
		if typeof(_writefile) ~= "function" then
			return false
		end
		return (pcall(_writefile, path, contents))
	end

	function Exec.read(path)
		if typeof(_readfile) ~= "function" or typeof(_isfile) ~= "function" then
			return nil
		end
		local ok, exists = pcall(_isfile, path)
		if not ok or not exists then
			return nil
		end
		local read, contents = pcall(_readfile, path)
		return read and contents or nil
	end

	function Exec.delete(path)
		if typeof(_delfile) ~= "function" then
			return false
		end
		return (pcall(_delfile, path))
	end

	local _customasset = getcustomasset or getsynasset

	function Exec.customAsset(path)
		if typeof(_customasset) ~= "function" then
			return nil
		end
		local ok, url = pcall(_customasset, path)
		if not ok or typeof(url) ~= "string" or url == "" then
			return nil
		end
		-- Executors that only pretend to support this hand back a bare file path.
		-- The engine can load nothing without a content scheme, so treat anything
		-- that is not rbxasset:// / rbxassetid:// / rbxtemp:// as unsupported.
		if not url:match("^rbx%a+://") then
			return nil
		end
		return url
	end

	Exec.hasCustomAsset = typeof(_customasset) == "function"
	Exec.hasClick = typeof(_fireclick) == "function"
	Exec.hasPrompt = typeof(_fireprompt) == "function"
	Exec.hasMouse = typeof(_mousemoverel) == "function"
	Exec.hasFiles = typeof(_writefile) == "function" and typeof(_readfile) == "function"
end

-- Click-cursor artwork for the show/open button.  The PNG rides along inside the
-- script so the hub stays a single file: it is decoded to disk once per launch and
-- handed to the engine through getcustomasset, the only way to draw a local image.
local ICON = {}

do
	local DATA = [==[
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
]==]

	local PATH = CONFIG.SETTINGS_FOLDER .. "/cursor_icon.png"
	local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local VALUES = {}
	for index = 1, #ALPHABET do
		VALUES[ALPHABET:sub(index, index)] = index - 1
	end

	-- Nearly every executor ships a native base64 decoder under one name or another,
	-- and it beats the Lua loop by a wide margin.  Probe by index inside a pcall so a
	-- userdata container or a missing global cannot throw.
	local function nativeDecode(text)
		local sources = {}

		local function offer(container, key)
			if container == nil then
				return
			end
			local ok, value = pcall(function()
				return container[key]
			end)
			if ok and typeof(value) == "function" then
				sources[#sources + 1] = value
			end
		end

		offer(crypt, "base64decode")
		offer(crypt, "base64_decode")
		local nested = nil
		pcall(function()
			nested = crypt and crypt.base64
		end)
		offer(nested, "decode")
		offer(base64, "decode")
		if typeof(base64decode) == "function" then
			sources[#sources + 1] = base64decode
		end

		for _, decoder in ipairs(sources) do
			local ok, out = pcall(decoder, text)
			if ok and typeof(out) == "string" and #out > 0 then
				return out
			end
		end

		return nil
	end

	local function luaDecode(text)
		local out = {}
		local bits, held = 0, 0

		for index = 1, #text do
			local value = VALUES[text:sub(index, index)]
			if value then
				bits = bits * 64 + value
				held = held + 6
				if held >= 8 then
					held = held - 8
					local step = 2 ^ held
					out[#out + 1] = string.char(math.floor(bits / step) % 256)
					bits = bits % step
				end
			end
		end

		return table.concat(out)
	end

	local resolved, tried = nil, false

	-- Returns an image id usable by ImageLabel.Image, or nil when the executor has no
	-- file or custom-asset support.  Callers fall back to plain text in that case.
	function ICON.id()
		if tried then
			return resolved
		end
		tried = true

		if not Exec.hasFiles or not Exec.hasCustomAsset then
			return nil
		end

		local clean = DATA:gsub("[^A-Za-z0-9+/=]", "")
		local binary = nativeDecode(clean) or luaDecode(clean)
		if not binary or #binary == 0 then
			return nil
		end

		Exec.ensureFolder(CONFIG.SETTINGS_FOLDER)
		if not Exec.write(PATH, binary) then
			return nil
		end

		resolved = Exec.customAsset(PATH)
		return resolved
	end
end

local DrawingLib = nil
do
	if typeof(Drawing) == "table" or typeof(Drawing) == "userdata" then
		local ok, obj = pcall(function()
			return Drawing.new("Line")
		end)
		if ok and obj then
			pcall(function()
				obj:Remove()
			end)
			DrawingLib = Drawing
		end
	end
end

local Janitor = {}
Janitor.__index = Janitor

function Janitor.new()
	return setmetatable({ _items = {}, _keyed = {} }, Janitor)
end

local function destroyItem(item)
	if item == nil then
		return
	end
	if typeof(item) == "RBXScriptConnection" then
		pcall(function()
			item:Disconnect()
		end)
	elseif typeof(item) == "Instance" then
		pcall(function()
			item:Destroy()
		end)
	elseif typeof(item) == "thread" then
		pcall(task.cancel, item)
	elseif typeof(item) == "function" then
		pcall(item)
	elseif typeof(item) == "table" then
		if item.Clean then
			pcall(function()
				item:Clean()
			end)
		elseif item.Remove then
			pcall(function()
				item.Visible = false
			end)
			pcall(function()
				item:Remove()
			end)
		end
	end
end

function Janitor:Add(item, key)
	if item == nil then
		return item
	end
	if key then
		self:Remove(key)
		self._keyed[key] = item
	else
		table.insert(self._items, item)
	end
	return item
end

function Janitor:Has(key)
	return self._keyed[key] ~= nil
end

function Janitor:Remove(key)
	local item = self._keyed[key]
	if item then
		self._keyed[key] = nil
		destroyItem(item)
	end
end

function Janitor:Clean()
	for i = #self._items, 1, -1 do
		destroyItem(self._items[i])
		self._items[i] = nil
	end
	for k, v in pairs(self._keyed) do
		self._keyed[k] = nil
		destroyItem(v)
	end
end

local Master = Janitor.new()

local UI

local playNotifySound

local function notify(text, duration)
	text = tostring(text)

	if not UI or not UI.notify then
		warn("[Sulfoxium Hub] " .. text)
		return
	end

	if playNotifySound then
		pcall(playNotifySound)
	end

	local ok, err = pcall(UI.notify, text, duration or CONFIG.NOTIFY_TIME)
	if not ok then
		warn(("[Sulfoxium Hub] %s (notification failed: %s)"):format(text, tostring(err)))
	end
end

local function safe(fn, label)
	return function(...)
		local args = table.pack(...)
		local ok, err = pcall(function()
			return fn(table.unpack(args, 1, args.n))
		end)
		if not ok then
			warn(("[Sulfoxium Hub] %s failed: %s"):format(label or "action", tostring(err)))
			notify(("%s failed (see console)"):format(label or "Action"), 5)
		end
	end
end

local function spawnSafe(fn, label)
	task.spawn(safe(fn, label))
end

local function tog(name)
	local t = Toggles and Toggles[name]
	return t ~= nil and t.Value == true
end

local function opt(name, fallback)
	local o = Options and Options[name]
	if o ~= nil and o.Value ~= nil then
		return o.Value
	end
	return fallback
end

local function setToggle(name, value)
	local t = Toggles and Toggles[name]
	if t then
		pcall(function()
			t:SetValue(value)
		end)
	end
end

local function eachToggle(fn)
	if not Toggles then
		return
	end
	for name, toggle in pairs(Toggles) do
		if typeof(toggle) == "table" then
			fn(name, toggle)
		end
	end
end

local Char = {}

function Char.get()
	return LocalPlayer.Character
end

function Char.root()
	local c = LocalPlayer.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

function Char.humanoid()
	local c = LocalPlayer.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

function Char.alive()
	local hum = Char.humanoid()
	return hum ~= nil and hum.Health > 0
end

function Char.require()
	local root = Char.root()
	if not root then
		error("character not ready", 0)
	end
	return LocalPlayer.Character, root
end

local Collision = {
	original = setmetatable({}, { __mode = "k" }),
	holders = {},
	count = 0,
}

function Collision.capture(part)
	if Collision.original[part] == nil then
		Collision.original[part] = part.CanCollide
	end
end

function Collision.apply()
	local char = Char.get()
	if not char then
		return
	end
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") then
			Collision.capture(part)
			if part.CanCollide then
				part.CanCollide = false
			end
		end
	end
end

function Collision.restore()
	for part, was in pairs(Collision.original) do
		if typeof(part) == "Instance" and part.Parent then
			pcall(function()
				part.CanCollide = was
			end)
		end
	end
	Collision.original = setmetatable({}, { __mode = "k" })
end

function Collision.acquire(tag)
	if Collision.holders[tag] then
		return
	end
	Collision.holders[tag] = true
	Collision.count += 1
	if Collision.count == 1 then
		Collision.apply()
		Master:Add(
			RunService.Stepped:Connect(function()
				Collision.apply()
			end),
			"collisionLoop"
		)
	end
end

function Collision.release(tag)
	if not Collision.holders[tag] then
		return
	end
	Collision.holders[tag] = nil
	Collision.count -= 1
	if Collision.count <= 0 then
		Collision.count = 0
		Master:Remove("collisionLoop")
		Collision.restore()
	end
end

function Collision.releaseAll()
	for tag in pairs(Collision.holders) do
		Collision.holders[tag] = nil
	end
	Collision.count = 0
	Master:Remove("collisionLoop")
	Collision.restore()
end

function Collision.onRespawn()
	Collision.original = setmetatable({}, { __mode = "k" })
	if Collision.count > 0 then
		Collision.apply()
	end
end

local function zeroVelocity(root)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

local function pivotTo(cframe, holdFor)
	local char, root = Char.require()
	char:PivotTo(cframe)
	zeroVelocity(root)

	local deadline = os.clock() + (holdFor or 0.4)
	while os.clock() < deadline do
		RunService.Heartbeat:Wait()
		if not root.Parent then
			return
		end
		root.CFrame = cframe
		zeroVelocity(root)
	end
end

local positionHistory = {}

local function pushPosition()
	local root = Char.root()
	if root then
		table.insert(positionHistory, root.CFrame)
		if #positionHistory > 30 then
			table.remove(positionHistory, 1)
		end
	end
end

local function popPosition()
	local cf = table.remove(positionHistory)
	if cf then
		pivotTo(cf)
		return true
	end
	return false
end

local function truthy(predicate)
	if not predicate then
		return true
	end
	local ok, value = pcall(predicate)
	return ok and value and true or false
end

local function actUntil(action, predicate, timeout)
	local deadline = os.clock() + (timeout or CONFIG.ACTION_TIMEOUT)
	local attempts = 0

	while true do
		if truthy(predicate) then
			return true, attempts
		end
		if os.clock() >= deadline then
			return false, attempts
		end
		if action then
			attempts += 1
			pcall(action)
		end
		RunService.Heartbeat:Wait()
	end
end

local function waitUntil(predicate, timeout)
	return (actUntil(nil, predicate, timeout))
end

local function runAt(destination, action, predicate, timeout)
	local char, root = Char.require()
	local origin = root.CFrame

	Collision.acquire("runAt")

	local ok, done, attempts = pcall(function()
		char:PivotTo(destination)
		zeroVelocity(root)
		return actUntil(action, predicate, timeout)
	end)

	if root.Parent then
		root.CFrame = origin
		zeroVelocity(root)
	end
	Collision.release("runAt")

	if not ok then
		error(done, 0)
	end
	return done, attempts
end

local function firePrompt(prompt)
	if not prompt or not prompt.Parent or not prompt.Enabled then
		return false
	end

	local hold, distance = prompt.HoldDuration, prompt.MaxActivationDistance
	pcall(function()
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = math.huge
	end)

	local fired = Exec.proximityPrompt(prompt)

	pcall(function()
		prompt.HoldDuration = hold
		prompt.MaxActivationDistance = distance
	end)
	return fired
end

local function interact(target)
	if typeof(target) ~= "Instance" or not target.Parent then
		return false
	end

	if target:IsA("ClickDetector") then
		return Exec.clickDetector(target)
	end
	if target:IsA("ProximityPrompt") then
		return firePrompt(target)
	end

	local click = target:FindFirstChildWhichIsA("ClickDetector", true)
	if click and Exec.clickDetector(click) then
		return true
	end

	local prompt = target:FindFirstChildWhichIsA("ProximityPrompt", true)
	if prompt and firePrompt(prompt) then
		return true
	end

	return false
end

local function collectTriggers(root)
	local triggers = {}
	if not root then
		return triggers
	end
	if root:IsA("ClickDetector") or root:IsA("ProximityPrompt") then
		table.insert(triggers, root)
	end
	for _, child in ipairs(root:GetDescendants()) do
		if child:IsA("ClickDetector") or child:IsA("ProximityPrompt") then
			table.insert(triggers, child)
		end
	end
	return triggers
end

local function triggersLive(triggers)
	local live = 0
	for _, trigger in ipairs(triggers) do
		if trigger.Parent and not (trigger:IsA("ProximityPrompt") and not trigger.Enabled) then
			live += 1
		end
	end
	return live
end

local function toolSnapshot()
	local snapshot = {}
	local containers = { Char.get(), LocalPlayer:FindFirstChildOfClass("Backpack") }
	for _, container in ipairs(containers) do
		if container then
			for _, item in ipairs(container:GetChildren()) do
				if item:IsA("Tool") then
					snapshot[item] = true
				end
			end
		end
	end
	return snapshot
end

local function newToolSince(snapshot)
	local containers = { Char.get(), LocalPlayer:FindFirstChildOfClass("Backpack") }
	for _, container in ipairs(containers) do
		if container then
			for _, item in ipairs(container:GetChildren()) do
				if item:IsA("Tool") and not snapshot[item] then
					return item
				end
			end
		end
	end
	return nil
end

local function toolGone(tool)
	return not tool or not tool.Parent
end

local function mainPartOf(inst)
	if inst:IsA("BasePart") then
		return inst
	end
	if inst:IsA("Model") and inst.PrimaryPart then
		return inst.PrimaryPart
	end
	if inst:IsA("Tool") then
		local handle = inst:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			return handle
		end
	end

	local best, bestVolume
	for _, child in ipairs(inst:GetDescendants()) do
		if child:IsA("BasePart") then
			local volume = child.Size.X * child.Size.Y * child.Size.Z
			if not bestVolume or volume > bestVolume then
				best, bestVolume = child, volume
			end
		end
	end
	return best
end

local function worldPosition(inst)
	local part = mainPartOf(inst)
	return part and part.Position
end

local function neutraliseEffect(inst)
	local handled = false

	pcall(function()
		if inst:IsA("BlurEffect") then
			inst.Size = 0
			inst.Enabled = false
			handled = true
		elseif inst:IsA("PostEffect") then
			inst.Enabled = false
			handled = true
		elseif inst:IsA("Atmosphere") then
			inst.Density = 0
			inst.Offset = 0
			inst.Color = Color3.fromRGB(255, 255, 255)
			inst.Decay = Color3.fromRGB(255, 255, 255)
			handled = true
		end
	end)

	if not handled then
		handled = pcall(function()
			inst.Parent = nil
		end)
	end

	return handled
end

local function remotes()
	return ReplicatedStorage:FindFirstChild("Remotes")
end

local function fireRemote(name, ...)
	local folder = remotes()
	local remote = folder and folder:FindFirstChild(name)
	if not remote then
		notify(("Remote '%s' not found in this place."):format(name), 5)
		return false
	end
	remote:FireServer(...)
	return true
end

local ACSuppressor = {
	disabledScripts = {},
	kickSwapped = false,
}

local AC_SCRIPT_PATTERNS = { "anticheat", "anti_cheat", "anti cheat", "anticheating" }

local function looksLikeACScript(name)
	local lower = name:lower()
	for _, pattern in ipairs(AC_SCRIPT_PATTERNS) do
		if lower:find(pattern, 1, true) then
			return true
		end
	end
	return false
end

function ACSuppressor.swapKickRemote()
	local folder = remotes()
	if not folder then
		return false
	end
	if folder:FindFirstChild("DisabledKick") then
		ACSuppressor.kickSwapped = true
		return true
	end

	local kick = folder:FindFirstChild("Kick")
	if not kick then
		return false
	end

	kick.Name = "DisabledKick"
	local decoy = Instance.new("RemoteEvent")
	decoy.Name = "Kick"
	decoy.Parent = folder
	Master:Add(decoy, "kickDecoy")
	ACSuppressor.kickSwapped = true
	return true
end

function ACSuppressor.disableLocalScripts()
	local disabled = 0
	local roots = { LocalPlayer:FindFirstChild("PlayerScripts"), LocalPlayer:FindFirstChild("PlayerGui") }
	for _, root in ipairs(roots) do
		if root then
			for _, obj in ipairs(root:GetDescendants()) do
				if obj:IsA("LocalScript") and not obj.Disabled and looksLikeACScript(obj.Name) then
					obj.Disabled = true
					table.insert(ACSuppressor.disabledScripts, obj)
					disabled += 1
				end
			end
		end
	end
	return disabled
end

function ACSuppressor.run()
	local swapped, count = false, 0
	pcall(function()
		swapped = ACSuppressor.swapKickRemote()
	end)
	pcall(function()
		count = ACSuppressor.disableLocalScripts()
	end)
	return swapped, count
end

function ACSuppressor.restore()
	if ACSuppressor.kickSwapped then
		Master:Remove("kickDecoy")
		local folder = remotes()
		local real = folder and folder:FindFirstChild("DisabledKick")
		if real then
			local leftover = folder:FindFirstChild("Kick")
			if leftover and leftover ~= real then
				pcall(function()
					leftover:Destroy()
				end)
			end
			pcall(function()
				real.Name = "Kick"
			end)
		end
		ACSuppressor.kickSwapped = false
	end

	local restored = 0
	for _, obj in ipairs(ACSuppressor.disabledScripts) do
		if typeof(obj) == "Instance" and obj.Parent then
			pcall(function()
				obj.Disabled = false
			end)
			restored += 1
		end
	end
	ACSuppressor.disabledScripts = {}
	return restored
end

spawnSafe(function()
	ACSuppressor.run()
end, "AC suppressor")

local NIGHT1_SPOTS = {
	{
		name = "Ladder",
		cf = CFrame.new(
			-0.173666388,
			9.29997444,
			-81.3216171,
			0.71976018,
			4.61229028e-08,
			-0.694222808,
			2.05241513e-08,
			1,
			8.7717325e-08,
			0.694222808,
			-7.73837669e-08,
			0.71976018
		),
	},
	{ name = "Generator", cf = CFrame.new(-79.722, 4.675, -131.918) },
	{ name = "Entrance", cf = CFrame.new(-11.036, 7.73, -31.822) },
	{ name = "Living Room", cf = CFrame.new(-34.962, 8.05, -47.153) },
	{ name = "Bedroom", cf = CFrame.new(-32.645, 23.8, -72.845) },
}

local NIGHT2_SPOTS = {
	{ name = "Entrance", cf = CFrame.new(-217.417, 82.4, 65.412) },
	{ name = "Delivery Board", cf = CFrame.new(-282.224, 82.4, 14.674) },
	{ name = "Main", cf = CFrame.new(-304.235, 82.4, -6.777) },
	{ name = "Corridor 1", cf = CFrame.new(-303.846, 82.4, 50.169) },
	{ name = "Corridor 2", cf = CFrame.new(-293.11, 82.4, -89.501) },
	{ name = "Safe Spot", cf = CFrame.new(-339.321, 82.4, -40.622) },
}

local BUNKER_SPOTS = {
	{
		name = "Safe Place",
		cf = CFrame.new(
			-25.3077145,
			25.9999943,
			-150.490356,
			-0.601064324,
			-1.01536057e-09,
			-0.799200654,
			1.33655895e-08,
			1,
			-1.13224878e-08,
			0.799200654,
			-1.13224878e-08,
			-0.601064324
		),
	},
	{
		name = "End (use at 6AM)",
		cf = CFrame.new(
			16.2996006,
			16.9999943,
			68.173172,
			-0.944833934,
			-4.709448836e-08,
			0.327549726,
			-3.33766472e-08,
			1,
			4.75014801e-08,
			-0.327549726,
			3.33766472e-08,
			-0.944833934
		),
	},
	{
		name = "Ventilation",
		cf = CFrame.new(
			68.3592224,
			16.9999943,
			74.6261444,
			-0.999991238,
			-9.77371215e-08,
			0.00418279972,
			-9.77379742e-08,
			1,
			2.32150453e-13,
			-0.00418279972,
			4.09047467e-11,
			-0.999991238
		),
	},
}

local NIGHT3_SPOTS = {
	{ name = "Cabin 1", cf = CFrame.new(102.05, 4.46, -229.50) },
	{ name = "Cabin 2", cf = CFrame.new(-19.80, 4.45, 67.75) },
	{ name = "Cabin 3", cf = CFrame.new(-53.30, 4.45, 267.60) },
	{ name = "Cabin 4", cf = CFrame.new(231.84, 4.45, 229.05) },
	{ name = "Mansion", cf = CFrame.new(-227.51, 17.45, 52.76) },
}

Toggles = {}
Options = {}

local KEYBINDS = {}

local BINDS = {}
local BIND_FILE = CONFIG.SETTINGS_FOLDER .. "/keybinds.json"
local uiReady = false

local SCRIPT_VERSION = "v1.0 (Release)"

local newTab
do
	local TweenService = game:GetService("TweenService")
	local Stats = game:GetService("Stats")

	local THEMES = {
		["Blood Red"] = {
			black = Color3.fromRGB(24, 12, 14),
			panel = Color3.fromRGB(38, 17, 20),
			row = Color3.fromRGB(86, 26, 30),
			rowLit = Color3.fromRGB(120, 32, 36),
			accent = Color3.fromRGB(205, 45, 48),
			border = Color3.fromRGB(190, 40, 42),
			tabOn = Color3.fromRGB(170, 38, 42),
			deep = Color3.fromRGB(96, 26, 30),
			text = Color3.fromRGB(240, 235, 235),
			dim = Color3.fromRGB(132, 126, 126),
		},
		["Green"] = {
			black = Color3.fromRGB(8, 20, 10),
			panel = Color3.fromRGB(14, 32, 18),
			row = Color3.fromRGB(22, 88, 34),
			rowLit = Color3.fromRGB(30, 118, 46),
			accent = Color3.fromRGB(42, 190, 72),
			border = Color3.fromRGB(36, 170, 62),
			tabOn = Color3.fromRGB(34, 158, 58),
			deep = Color3.fromRGB(20, 80, 32),
			text = Color3.fromRGB(238, 245, 238),
			dim = Color3.fromRGB(126, 150, 130),
		},
		["Dracula"] = {
			black = Color3.fromRGB(40, 42, 54),
			panel = Color3.fromRGB(52, 55, 70),
			row = Color3.fromRGB(68, 71, 90),
			rowLit = Color3.fromRGB(98, 102, 128),
			accent = Color3.fromRGB(189, 147, 249),
			border = Color3.fromRGB(189, 147, 249),
			tabOn = Color3.fromRGB(255, 121, 198),
			deep = Color3.fromRGB(68, 71, 90),
			text = Color3.fromRGB(248, 248, 242),
			dim = Color3.fromRGB(152, 152, 176),
		},
		["Dark"] = {
			black = Color3.fromRGB(10, 10, 11),
			panel = Color3.fromRGB(21, 21, 23),
			row = Color3.fromRGB(38, 38, 41),
			rowLit = Color3.fromRGB(56, 56, 60),
			accent = Color3.fromRGB(205, 205, 210),
			border = Color3.fromRGB(92, 92, 98),
			tabOn = Color3.fromRGB(120, 120, 126),
			deep = Color3.fromRGB(60, 60, 64),
			text = Color3.fromRGB(240, 240, 242),
			dim = Color3.fromRGB(140, 140, 146),
		},
		["Ocean"] = {
			black = Color3.fromRGB(8, 16, 26),
			panel = Color3.fromRGB(14, 26, 42),
			row = Color3.fromRGB(22, 62, 104),
			rowLit = Color3.fromRGB(30, 84, 136),
			accent = Color3.fromRGB(62, 172, 255),
			border = Color3.fromRGB(50, 150, 232),
			tabOn = Color3.fromRGB(44, 138, 214),
			deep = Color3.fromRGB(24, 70, 112),
			text = Color3.fromRGB(234, 241, 248),
			dim = Color3.fromRGB(124, 146, 168),
		},
		["Midnight"] = {
			black = Color3.fromRGB(14, 9, 22),
			panel = Color3.fromRGB(25, 15, 39),
			row = Color3.fromRGB(70, 31, 120),
			rowLit = Color3.fromRGB(96, 43, 160),
			accent = Color3.fromRGB(172, 92, 255),
			border = Color3.fromRGB(150, 80, 236),
			tabOn = Color3.fromRGB(138, 70, 220),
			deep = Color3.fromRGB(60, 26, 100),
			text = Color3.fromRGB(240, 236, 248),
			dim = Color3.fromRGB(150, 132, 172),
		},
	}

	local THEME = {}
	for role, value in pairs(THEMES["Blood Red"]) do
		THEME[role] = value
	end

	local painted = {}

	local COLOR_PROPS = {
		BackgroundColor3 = true,
		TextColor3 = true,
		Color = true,
		ScrollBarImageColor3 = true,
		PlaceholderColor3 = true,
		ImageColor3 = true,
	}

	local refreshSelection

	local function paint(inst, prop, role)
		inst[prop] = THEME[role] or THEME.text
		table.insert(painted, { inst = inst, prop = prop, role = role })
	end

	local WINDOW = Vector2.new(1200, 705)
	local SIDEBAR = 300

	local function make(class, props, parent)
		local inst = Instance.new(class)
		for key, value in pairs(props or {}) do
			if COLOR_PROPS[key] and typeof(value) == "string" then
				paint(inst, key, value)
			else
				inst[key] = value
			end
		end
		if parent then
			inst.Parent = parent
		end
		return inst
	end

	local function applyTheme(name)
		local set = THEMES[name]
		if not set then
			return false
		end

		for role, value in pairs(set) do
			THEME[role] = value
		end

		for index = #painted, 1, -1 do
			local entry = painted[index]
			if entry.inst.Parent == nil and entry.inst.ClassName ~= "ScreenGui" then
				table.remove(painted, index)
			else
				pcall(function()
					entry.inst[entry.prop] = THEME[entry.role]
				end)
			end
		end

		if refreshSelection then
			pcall(refreshSelection)
		end
		return true
	end

	local function round(inst, radius)
		make("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, inst)
		return inst
	end

	local function edge(inst, role, transparency)
		make("UIStroke", {
			Color = role or "deep",
			Transparency = transparency or 0.4,
			Thickness = 1,
		}, inst)
		return inst
	end

	local function padding(inst, amount)
		make("UIPadding", {
			PaddingLeft = UDim.new(0, amount),
			PaddingRight = UDim.new(0, amount),
			PaddingTop = UDim.new(0, amount),
			PaddingBottom = UDim.new(0, amount),
		}, inst)
		return inst
	end

	local function tween(inst, time, props)
		local resolved = {}
		for key, value in pairs(props) do
			if COLOR_PROPS[key] and typeof(value) == "string" then
				resolved[key] = THEME[value] or THEME.text
			else
				resolved[key] = value
			end
		end

		local ok, animation = pcall(function()
			return TweenService:Create(
				inst,
				TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				resolved
			)
		end)
		if ok and animation then
			animation:Play()
		end
		return animation
	end

	local function pressFeedback(inst)
		local base = inst.Size
		tween(inst, 0.06, {
			Size = UDim2.new(base.X.Scale, base.X.Offset - 10, base.Y.Scale, base.Y.Offset - 4),
		})
		task.delay(0.08, function()
			if inst.Parent then
				tween(inst, 0.12, { Size = base })
			end
		end)
	end

	-- Sits the click-cursor artwork against the left edge of a text control and
	-- reserves the same strip back off the text, so the caption stays optically
	-- centred instead of sliding under the icon.  A no-op on executors that cannot
	-- serve local images, which leaves the plain text button exactly as it was.
	local function withIcon(inst, size, margin)
		local id = ICON.id()
		if not id then
			return inst
		end

		local reserve = margin + size

		make("UIPadding", { PaddingLeft = UDim.new(0, reserve) }, inst)

		-- That padding moves every child's origin right by `reserve`, the icon
		-- included, so the icon is placed back by the same amount it was pushed.
		make("ImageLabel", {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, margin - reserve, 0.5, 0),
			Size = UDim2.fromOffset(size, size),
			BackgroundTransparency = 1,
			Image = id,
			ImageColor3 = "text",
			ScaleType = Enum.ScaleType.Fit,
		}, inst)

		return inst
	end

	local screen = make("ScreenGui", {
		Name = "Sulfoxium Hub",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 999,
		IgnoreGuiInset = true,
	}, hiddenUI)

	local hud = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -55, 0.5, 0),
		Size = UDim2.new(0, 201, 0, 60 + 6 * 102 + 8 * 20),
		BackgroundTransparency = 1,
	}, screen)

	make("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
	}, hud)

	local function hudBox(order)
		local box = round(
			make("Frame", {
				Size = UDim2.new(1, 0, 0, 51),
				BackgroundColor3 = "row",
				BackgroundTransparency = 0.25,
				LayoutOrder = order,
			}, hud),
			12
		)

		return make("TextLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			TextSize = 21,
			TextColor3 = "text",
			Text = "--",
		}, box)
	end

	make("TextLabel", {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		TextColor3 = "text",
		Text = "SULFOXIUM HUB",
		LayoutOrder = 0,
	}, hud)

	local versionLabel = hudBox(1)
	local executorLabel = hudBox(2)
	local pingLabel = hudBox(3)
	local fpsLabel = hudBox(4)

	versionLabel.Text = SCRIPT_VERSION

	do
		local name = "Unknown"
		local ok, found = pcall(function()
			if identifyexecutor then
				return identifyexecutor()
			end
			if getexecutorname then
				return getexecutorname()
			end
			return nil
		end)
		if ok and typeof(found) == "string" and found ~= "" then
			name = found
		end
		executorLabel.Text = name
	end

	local window = round(
		make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(0, 0),
			BackgroundColor3 = "black",
			BackgroundTransparency = 0.55,
			Visible = false,
			ClipsDescendants = true,
		}, screen),
		8
	)
	make("UIStroke", { Color = "border", Transparency = 0.1, Thickness = 2 }, window)

	local titleBar = make("Frame", {
		Size = UDim2.new(1, 0, 0, 38),
		BackgroundColor3 = "panel",
		BackgroundTransparency = 0.55,
	}, window)
	round(titleBar, 8)

	make("TextLabel", {
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 19,
		TextColor3 = "text",
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "SULFOXIUM HUB",
	}, titleBar)

	make("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 0),
		Size = UDim2.new(0, 170, 1, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = "text",
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = SCRIPT_VERSION,
	}, titleBar)

	local sidebar = make("ScrollingFrame", {
		Position = UDim2.fromOffset(8, 42),
		Size = UDim2.new(0, SIDEBAR, 1, -50),
		BackgroundColor3 = "panel",
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		ScrollBarThickness = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
	}, window)
	round(sidebar, 6)
	edge(sidebar, "border", 0.45)
	padding(sidebar, 5)
	make("UIListLayout", { Padding = UDim.new(0, 15), SortOrder = Enum.SortOrder.LayoutOrder }, sidebar)

	local contentHolder = make("Frame", {
		Position = UDim2.fromOffset(SIDEBAR + 16, 42),
		Size = UDim2.new(1, -(SIDEBAR + 24), 1, -50),
		BackgroundColor3 = "panel",
		BackgroundTransparency = 0.6,
	}, window)
	round(contentHolder, 6)
	edge(contentHolder, "border", 0.45)

	local contentHeader = make("TextLabel", {
		Position = UDim2.fromOffset(0, 6),
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextColor3 = "text",
		Text = "Select a tab",
	}, contentHolder)

	do
		local dragging, startPos, startInput
		titleBar.InputBegan:Connect(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				dragging = true
				startPos = window.Position
				startInput = input.Position
			end
		end)

		Master:Add(UserInputService.InputChanged:Connect(function(input)
			if not dragging then
				return
			end
			if
				input.UserInputType ~= Enum.UserInputType.MouseMovement
				and input.UserInputType ~= Enum.UserInputType.Touch
			then
				return
			end
			local delta = input.Position - startInput
			window.Position =
				UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end))

		Master:Add(UserInputService.InputEnded:Connect(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				dragging = false
			end
		end))
	end

	local shown = false

	local mobile = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

	local showButton, pressLabel

	if mobile then
		showButton = round(
			make("TextButton", {
				AnchorPoint = Vector2.new(0.5, 0),

				Position = UDim2.new(0.5, 0, 0, 112),
				Size = UDim2.fromOffset(285, 51),
				BackgroundColor3 = "row",
				BackgroundTransparency = 0.2,
				Font = Enum.Font.GothamBold,
				TextSize = 22,
				TextColor3 = "text",
				Text = "Show Sulfoxium",
				AutoButtonColor = false,
			}, screen),
			10
		)
		edge(showButton, "border", 0.35)
		withIcon(showButton, 30, 12)
	else
		-- A TextButton rather than a TextLabel, so the prompt can be clicked as well
		-- as triggered with Q.  Keeping .Text means setShown updates it unchanged.
		pressLabel = round(
			make("TextButton", {
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -81),
				Size = UDim2.fromOffset(520, 64),
				BackgroundColor3 = "row",
				BackgroundTransparency = 0.15,
				Font = Enum.Font.GothamBold,
				TextColor3 = "text",
				TextScaled = true,
				Text = "Press Q To Show Sulfoxium",
				AutoButtonColor = false,
			}, screen),
			10
		)
		edge(pressLabel, "border", 0.35)

		make("UITextSizeConstraint", { MaxTextSize = 36 }, pressLabel)
		withIcon(pressLabel, 40, 16)
	end

	local savedIcon

	local function freeCursor(free)
		if free then
			if savedIcon == nil then
				savedIcon = UserInputService.MouseIconEnabled
			end

			Master:Add(
				RunService.RenderStepped:Connect(function()
					local looking = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)

					if not looking and UserInputService.MouseBehavior ~= Enum.MouseBehavior.Default then
						UserInputService.MouseBehavior = Enum.MouseBehavior.Default
					end

					if not UserInputService.MouseIconEnabled then
						UserInputService.MouseIconEnabled = true
					end
				end),
				"freeCursor"
			)
		else
			Master:Remove("freeCursor")

			pcall(function()
				UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			end)

			if savedIcon ~= nil then
				pcall(function()
					UserInputService.MouseIconEnabled = savedIcon
				end)
				savedIcon = nil
			end

			task.spawn(function()
				for _ = 1, 15 do
					RunService.RenderStepped:Wait()
					if UserInputService.MouseBehavior == Enum.MouseBehavior.LockCurrentPosition then
						UserInputService.MouseBehavior = Enum.MouseBehavior.Default
					end
				end
			end)
		end
	end

	local function setShown(state)
		shown = state
		freeCursor(state)

		if showButton then
			showButton.Text = state and "Hide Sulfoxium" or "Show Sulfoxium"
		end
		if pressLabel then
			pressLabel.Text = state and "Press Q To Hide Sulfoxium" or "Press Q To Show Sulfoxium"
		end

		if state then
			window.Visible = true
			window.Size = UDim2.fromOffset(0, 0)

			tween(window, 0.22, { Size = UDim2.fromOffset(WINDOW.X, WINDOW.Y) })
		else
			local animation = tween(window, 0.18, { Size = UDim2.fromOffset(0, 0) })
			if animation then
				animation.Completed:Connect(function()
					if not shown then
						window.Visible = false
					end
				end)
			else
				window.Visible = false
			end
		end
	end

	if showButton then
		showButton.MouseButton1Down:Connect(function()
			pressFeedback(showButton)
		end)
		showButton.MouseButton1Click:Connect(function()
			setShown(not shown)
		end)

		showButton.MouseEnter:Connect(function()
			tween(showButton, 0.12, { BackgroundColor3 = "rowLit" })
		end)
		showButton.MouseLeave:Connect(function()
			tween(showButton, 0.12, { BackgroundColor3 = "row" })
		end)
	else
		KEYBINDS.Q = function()
			setShown(not shown)
		end

		-- Same prompt, two ways in: the Q bind above, or clicking it directly.  Both
		-- go through setShown, so the caption flips to "Press Q To Hide Sulfoxium"
		-- either way and clicking again closes it.
		pressLabel.MouseButton1Down:Connect(function()
			pressFeedback(pressLabel)
		end)
		pressLabel.MouseButton1Click:Connect(function()
			setShown(not shown)
		end)

		pressLabel.MouseEnter:Connect(function()
			tween(pressLabel, 0.12, { BackgroundColor3 = "rowLit" })
		end)
		pressLabel.MouseLeave:Connect(function()
			tween(pressLabel, 0.12, { BackgroundColor3 = "row" })
		end)
	end

	local notifyHolder = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0.78, 0),
		Size = UDim2.fromOffset(700, 320),
		BackgroundTransparency = 1,
	}, screen)

	make("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Bottom,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, notifyHolder)

	local function showNotification(text, duration)
		duration = math.clamp(duration or 4, 1, 5)
		local card = round(
			make("Frame", {
				Size = UDim2.fromOffset(0, 0),
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundColor3 = "accent",
				BackgroundTransparency = 1,
			}, notifyHolder),
			6
		)

		tween(card, 0.18, { BackgroundTransparency = 0.05 })
		padding(card, 6)

		make("TextLabel", {
			Size = UDim2.fromOffset(0, 0),
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold,
			TextSize = 20,
			TextColor3 = "text",
			Text = text,
		}, card)

		task.delay(duration, function()
			tween(card, 0.2, { BackgroundTransparency = 1 })
			task.wait(0.22)
			pcall(function()
				card:Destroy()
			end)
		end)
	end

	local function increment(rounding)
		if not rounding or rounding <= 0 then
			return 1
		end
		return 1 / (10 ^ rounding)
	end

	local function register(store, id, value)
		local entry = store[id]
		if not entry then
			entry = {}
			store[id] = entry
		end
		entry.Value = value
		return entry
	end

	local function row(parent, height)
		local frame = round(
			make("Frame", {
				Size = UDim2.new(1, 0, 0, height or 38),
				BackgroundColor3 = "row",
				BackgroundTransparency = 0.3,
			}, parent),
			8
		)
		edge(frame, "deep", 0.55)
		return frame
	end

	local function rowLabel(parent, text, width)
		return make("TextLabel", {
			Position = UDim2.fromOffset(10, 0),
			Size = width or UDim2.new(1, -20, 1, 0),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 16,
			TextColor3 = "text",
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = text,
		}, parent)
	end

	local function bar(parent, position, size, min, max, rounding, initial, onChange)
		local track = round(
			make("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = position,
				Size = size,
				BackgroundColor3 = "black",
				BackgroundTransparency = 0.2,
			}, parent),
			6
		)

		local fill = round(
			make("Frame", {
				Size = UDim2.fromScale(0, 1),
				BackgroundColor3 = "accent",
				BorderSizePixel = 0,
			}, track),
			6
		)

		local value = initial
		local step = increment(rounding)

		local function apply(newValue, fire)
			value = math.clamp(newValue, min, max)
			value = math.floor(value / step + 0.5) * step
			local span = max - min
			fill.Size = UDim2.fromScale(span > 0 and (value - min) / span or 0, 1)
			if fire then
				onChange(value)
			end
		end

		apply(initial, false)

		local dragging = false
		local function fromInput(input)
			if track.AbsoluteSize.X <= 0 then
				return
			end
			local alpha = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
			apply(min + (max - min) * alpha, true)
		end

		track.InputBegan:Connect(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				dragging = true
				fromInput(input)
			end
		end)

		Master:Add(UserInputService.InputChanged:Connect(function(input)
			if not dragging then
				return
			end
			if
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			then
				fromInput(input)
			end
		end))

		Master:Add(UserInputService.InputEnded:Connect(function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				dragging = false
			end
		end))

		return {
			set = function(v)
				apply(v, false)
			end,
		}
	end

	local bindActions, bindChips = {}, {}
	local listening

	local function setChip(id, text)
		local chip = bindChips[id]
		if chip then
			chip.Text = text
		end
	end

	local function assign(id, key)
		local previous = BINDS[id]
		if previous and KEYBINDS[previous] == bindActions[id] then
			KEYBINDS[previous] = nil
		end

		if key then
			for otherId, otherKey in pairs(BINDS) do
				if otherKey == key and otherId ~= id then
					BINDS[otherId] = nil
					setChip(otherId, "BIND")
				end
			end

			BINDS[id] = key
			KEYBINDS[key] = bindActions[id]
		else
			BINDS[id] = nil
		end

		setChip(id, key or "BIND")

		if Exec.hasFiles then
			pcall(function()
				Exec.ensureFolder(CONFIG.SETTINGS_FOLDER)
				Exec.write(BIND_FILE, HttpService:JSONEncode(BINDS))
			end)
		end
	end

	local function bindChip(parent, id, action, rightOffset)
		bindActions[id] = action

		local chip = round(
			make("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -(rightOffset or 8), 0.5, 0),
				Size = UDim2.fromOffset(52, 20),
				BackgroundColor3 = "black",
				BackgroundTransparency = 0.25,
				Font = Enum.Font.GothamBold,
				TextSize = 12,
				TextColor3 = "dim",
				Text = BINDS[id] or "BIND",
				AutoButtonColor = false,
			}, parent),
			5
		)

		bindChips[id] = chip

		chip.MouseButton1Click:Connect(function()
			listening = id
			chip.Text = "..."
		end)

		return chip
	end

	Master:Add(
		UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if input.UserInputType ~= Enum.UserInputType.Keyboard then
				return
			end
			local key = input.KeyCode.Name

			if listening then
				local id = listening
				listening = nil

				if key == "Escape" or key == "Backspace" then
					assign(id, nil)
				else
					assign(id, key)
				end
				return
			end

			if UserInputService:GetFocusedTextBox() then
				return
			end

			local action = KEYBINDS[key]
			if action then
				action()
			end
		end),
		"keybinds"
	)

	local function newGroup(page, state, title)
		local group = {}

		local function open()
			if state.current == group then
				return
			end
			state.current = group

			local header = make("TextLabel", {
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 16,
				TextColor3 = "text",
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = string.upper(title),
				LayoutOrder = state.order,
			}, page)
			state.order += 1
			return header
		end

		local function place(inst)
			inst.LayoutOrder = state.order
			state.order += 1
			inst.Parent = page
		end

		function group:AddButton(a, b)
			open()
			local text, func, desc
			if typeof(a) == "table" then
				text, func, desc = a.Text, a.Func, a.Tooltip
			else
				text, func = a, b
			end

			-- With the click artwork loaded the row splits in two: an icon-only pill
			-- on the left, its caption alongside.  With no artwork there is nothing
			-- to put in the pill, so the caption stays inside the button as before.
			local iconId = ICON.id()
			local button, caption

			if iconId then
				local holder = make("Frame", {
					Size = UDim2.new(1, 0, 0, 84),
					BackgroundTransparency = 1,
				})
				place(holder)

				button = round(
					make("TextButton", {
						Size = UDim2.new(0.46, 0, 1, 0),
						BackgroundColor3 = "row",
						BackgroundTransparency = 0.3,
						Text = "",
						AutoButtonColor = false,
					}, holder),
					8
				)
				edge(button, "deep", 0.55)

				make("ImageLabel", {
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromOffset(96, 96),
					BackgroundTransparency = 1,
					Image = iconId,
					ImageColor3 = "text",
					ScaleType = Enum.ScaleType.Fit,
				}, button)

				local column = make("Frame", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, 0, 0.5, 0),
					Size = UDim2.new(0.54, -12, 1, 0),
					BackgroundTransparency = 1,
				}, holder)

				make("UIListLayout", {
					SortOrder = Enum.SortOrder.LayoutOrder,
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					Padding = UDim.new(0, 3),
				}, column)

				caption = make("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					Font = Enum.Font.Gotham,
					TextSize = 30,
					TextColor3 = "accent",
					TextWrapped = true,
					Text = text,
					LayoutOrder = 1,
				}, column)

				-- Every button already carried a plain-English Tooltip that nothing
				-- ever drew.  Showing it here is what stops a new user guessing.
				if desc then
					make("TextLabel", {
						Size = UDim2.new(1, 0, 0, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						BackgroundTransparency = 1,
						Font = Enum.Font.Gotham,
						TextSize = 15,
						TextColor3 = "dim",
						TextWrapped = true,
						Text = desc,
						LayoutOrder = 2,
					}, column)
				end
			else
				button = round(
					make("TextButton", {
						Size = UDim2.new(1, 0, 0, 76),
						BackgroundColor3 = "row",
						BackgroundTransparency = 0.3,
						Font = Enum.Font.Gotham,
						TextSize = 32,
						TextColor3 = "text",
						TextWrapped = true,
						Text = text,
						AutoButtonColor = false,
					}),
					8
				)
				edge(button, "deep", 0.55)
				place(button)
				caption = button
			end

			button.MouseEnter:Connect(function()
				tween(button, 0.12, { BackgroundColor3 = "rowLit", BackgroundTransparency = 0.1 })
			end)
			button.MouseLeave:Connect(function()
				tween(button, 0.12, { BackgroundColor3 = "row", BackgroundTransparency = 0.3 })
			end)
			button.MouseButton1Down:Connect(function()
				pressFeedback(button)
			end)
			button.MouseButton1Click:Connect(function()
				if func then
					task.spawn(func)
				end
			end)

			state.binds = (state.binds or 0) + 1
			bindChip(button, ("%s#%d"):format(text, state.binds), function()
				if func then
					task.spawn(func)
				end
			end)

			return {
				SetText = function(_, newText)
					caption.Text = newText
				end,
			}
		end

		function group:AddToggle(id, info)
			open()
			local entry = register(Toggles, id, info.Default == true)

			-- Same story as the buttons: the Tooltip was written and never drawn.
			local desc = info.Tooltip
			-- A locked toggle is greyed out and refuses every route that could change
			-- it - click, keybind and config load - so an option that does nothing in
			-- the current place cannot be switched on.
			local locked = info.Locked == true
			local frame = row(page, desc and 62 or 44)
			place(frame)

			-- Right edge has to clear both the bind chip and the switch beyond it,
			-- or a long description wraps underneath them.
			local column = make("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 12, 0.5, 0),
				Size = UDim2.new(1, -152, 1, 0),
				BackgroundTransparency = 1,
			}, frame)

			make("UIListLayout", {
				SortOrder = Enum.SortOrder.LayoutOrder,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				Padding = UDim.new(0, 2),
			}, column)

			make("TextLabel", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				TextSize = 18,
				TextColor3 = locked and "dim" or "text",
				TextXAlignment = Enum.TextXAlignment.Left,
				TextWrapped = true,
				Text = info.Text,
				LayoutOrder = 1,
			}, column)

			if desc then
				make("TextLabel", {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					Font = Enum.Font.Gotham,
					TextSize = 14,
					TextColor3 = "dim",
					TextXAlignment = Enum.TextXAlignment.Left,
					TextWrapped = true,
					Text = desc,
					LayoutOrder = 2,
				}, column)
			end

			-- Bigger switch than before, so it is an easy target with a mouse or a thumb.
			local pill = round(
				make("Frame", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -12, 0.5, 0),
					Size = UDim2.fromOffset(56, 28),
					BackgroundColor3 = "black",
					BackgroundTransparency = 0.2,
				}, frame),
				14
			)

			local knob = round(
				make("Frame", {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 3, 0.5, 0),
					Size = UDim2.fromOffset(22, 22),
					BackgroundColor3 = "dim",
				}, pill),
				11
			)

			local hit = make("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
			}, frame)

			local function paint()
				if entry.Value then
					tween(knob, 0.14, { Position = UDim2.new(1, -25, 0.5, 0), BackgroundColor3 = "text" })
					tween(pill, 0.14, { BackgroundColor3 = "accent", BackgroundTransparency = 0 })
				else
					tween(knob, 0.14, { Position = UDim2.new(0, 3, 0.5, 0), BackgroundColor3 = "dim" })
					tween(pill, 0.14, { BackgroundColor3 = "black", BackgroundTransparency = 0.2 })
				end
			end
			paint()

			hit.MouseEnter:Connect(function()
				if locked then
					return
				end
				tween(frame, 0.12, { BackgroundColor3 = "rowLit", BackgroundTransparency = 0.1 })
			end)
			hit.MouseLeave:Connect(function()
				if locked then
					return
				end
				tween(frame, 0.12, { BackgroundColor3 = "row", BackgroundTransparency = 0.3 })
			end)
			hit.MouseButton1Down:Connect(function()
				if locked then
					return
				end
				pressFeedback(frame)
			end)

			local function set(value, fire)
				if locked then
					return
				end
				value = value == true
				if entry.Value ~= value then
					entry.Value = value
					paint()
				end
				if fire and info.Callback then
					task.spawn(info.Callback, value)
				end
			end

			hit.MouseButton1Click:Connect(function()
				set(not entry.Value, true)
			end)

			entry.SetValue = function(_, value)
				set(value, true)
			end

			-- Clear of the switch: it is 56 wide at a 12 inset, so the chip starts at
			-- 12 + 56 + 10 of breathing room.
			bindChip(frame, id, function()
				set(not entry.Value, true)
			end, 78)

			entry.AddKeyPicker = function(_, keyId, keyInfo)
				local default = keyInfo and keyInfo.Default
				if not default or default == "None" then
					return
				end
				KEYBINDS[default] = function()
					set(not entry.Value, true)
				end
			end

			entry.AddColorPicker = function(_, colorId, colorInfo)
				local colorEntry = register(Options, colorId, colorInfo.Default)

				local pickerRow = row(page)
				place(pickerRow)
				rowLabel(pickerRow, colorInfo.Title or colorId, UDim2.new(1, -60, 1, 0))

				local swatch = round(
					make("Frame", {
						AnchorPoint = Vector2.new(1, 0.5),
						Position = UDim2.new(1, -10, 0.5, 0),
						Size = UDim2.fromOffset(34, 16),
						BackgroundColor3 = colorInfo.Default,
					}, pickerRow),
					6
				)
				edge(swatch, "deep", 0.3)

				local channels = make("Frame", {
					Size = UDim2.new(1, 0, 0, 66),
					BackgroundTransparency = 1,
					Visible = false,
				}, page)
				place(channels)

				local rgb = { colorInfo.Default.R * 255, colorInfo.Default.G * 255, colorInfo.Default.B * 255 }

				local function push()
					local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
					swatch.BackgroundColor3 = color
					colorEntry.Value = color
					if colorInfo.Callback then
						task.spawn(colorInfo.Callback, color)
					end
				end

				for index, name in ipairs({ "R", "G", "B" }) do
					local line = make("Frame", {
						Position = UDim2.fromOffset(0, (index - 1) * 22),
						Size = UDim2.new(1, 0, 0, 20),
						BackgroundTransparency = 1,
					}, channels)

					make("TextLabel", {
						Size = UDim2.fromOffset(18, 20),
						BackgroundTransparency = 1,
						Font = Enum.Font.Gotham,
						TextSize = 12,
						TextColor3 = "dim",
						Text = name,
					}, line)

					bar(line, UDim2.new(0, 22, 0.5, 0), UDim2.new(1, -32, 0, 8), 0, 255, 0, rgb[index], function(value)
						rgb[index] = value
						push()
					end)
				end

				colorEntry.SetValue = function(_, value)
					if typeof(value) ~= "Color3" then
						return
					end
					rgb = { value.R * 255, value.G * 255, value.B * 255 }
					push()
				end

				local swatchHit = make("TextButton", {
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					Text = "",
				}, pickerRow)

				swatchHit.MouseButton1Click:Connect(function()
					channels.Visible = not channels.Visible
				end)
			end

			return entry
		end

		function group:AddSlider(id, info)
			open()
			local entry = register(Options, id, info.Default)

			local frame = row(page, 54)
			place(frame)

			local caption = rowLabel(frame, info.Text, UDim2.new(1, -20, 0, 24))
			caption.TextYAlignment = Enum.TextYAlignment.Top

			local readout = make("TextLabel", {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -10, 0, 0),
				Size = UDim2.new(0, 110, 0, 24),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 15,
				TextColor3 = "text",
				TextXAlignment = Enum.TextXAlignment.Right,
				Text = "",
			}, frame)

			local decimals = info.Rounding or 0
			local function show(value)
				readout.Text = ("%." .. decimals .. "f%s"):format(value, info.Suffix or "")
			end
			show(info.Default)

			local handle = bar(
				frame,
				UDim2.new(0, 10, 1, -16),
				UDim2.new(1, -20, 0, 10),
				info.Min,
				info.Max,
				info.Rounding,
				info.Default,
				function(value)
					entry.Value = value
					show(value)
					if info.Callback then
						task.spawn(info.Callback, value)
					end
				end
			)

			entry.SetValue = function(_, value)
				if typeof(value) ~= "number" then
					return
				end
				entry.Value = value
				handle.set(value)
				show(value)
				if info.Callback then
					task.spawn(info.Callback, value)
				end
			end

			return entry
		end

		function group:AddDropdown(id, info)
			open()
			local values = info.Values or {}
			local entry = register(Options, id, values[info.Default or 1])

			local frame = row(page)
			place(frame)
			rowLabel(frame, info.Text, UDim2.new(0.5, -10, 1, 0))

			local current = make("TextLabel", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.new(0.5, -10, 1, 0),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 15,
				TextColor3 = "text",
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Text = tostring(entry.Value or "(none)"),
			}, frame)

			local list = make("Frame", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Visible = false,
			}, page)
			place(list)
			make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, list)

			local function rebuild(newValues)
				for _, child in ipairs(list:GetChildren()) do
					if child:IsA("TextButton") then
						child:Destroy()
					end
				end

				for _, value in ipairs(newValues) do
					local option = round(
						make("TextButton", {
							Size = UDim2.new(1, 0, 0, 30),
							BackgroundColor3 = "row",
							BackgroundTransparency = 0.4,
							Font = Enum.Font.Gotham,
							TextSize = 15,
							TextColor3 = "text",
							Text = tostring(value),
							AutoButtonColor = false,
						}, list),
						6
					)

					option.MouseEnter:Connect(function()
						tween(option, 0.1, { BackgroundColor3 = "rowLit", BackgroundTransparency = 0.15 })
					end)
					option.MouseLeave:Connect(function()
						tween(option, 0.1, { BackgroundColor3 = "row", BackgroundTransparency = 0.4 })
					end)
					option.MouseButton1Click:Connect(function()
						pressFeedback(option)
						entry.Value = value
						current.Text = tostring(value)
						list.Visible = false
						if info.Callback then
							task.spawn(info.Callback, value)
						end
					end)
				end
			end

			rebuild(values)

			local hit = make("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
			}, frame)
			hit.MouseEnter:Connect(function()
				tween(frame, 0.12, { BackgroundColor3 = "rowLit", BackgroundTransparency = 0.1 })
			end)
			hit.MouseLeave:Connect(function()
				tween(frame, 0.12, { BackgroundColor3 = "row", BackgroundTransparency = 0.3 })
			end)
			hit.MouseButton1Click:Connect(function()
				pressFeedback(frame)
				list.Visible = not list.Visible
			end)

			entry.SetValue = function(_, value)
				entry.Value = value
				current.Text = tostring(value)
				if info.Callback then
					task.spawn(info.Callback, value)
				end
			end

			entry.SetValues = function(_, newValues)
				rebuild(newValues)
				local stillThere = false
				for _, value in ipairs(newValues) do
					if value == entry.Value then
						stillThere = true
						break
					end
				end
				if not stillThere then
					entry.Value = newValues[1]
					current.Text = tostring(entry.Value or "(none)")
				end
			end

			return entry
		end

		function group:AddInput(id, info)
			open()
			local entry = register(Options, id, info.Default or "")

			local frame = row(page)
			place(frame)
			rowLabel(frame, info.Text, UDim2.new(0.45, -10, 1, 0))

			local box = round(
				make("TextBox", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -8, 0.5, 0),
					Size = UDim2.new(0.5, 0, 0, 26),
					BackgroundColor3 = "black",
					BackgroundTransparency = 0.2,
					Font = Enum.Font.Gotham,
					TextSize = 15,
					TextColor3 = "text",
					PlaceholderText = info.Placeholder or "",
					PlaceholderColor3 = "dim",
					Text = info.Default or "",
					ClearTextOnFocus = false,
				}, frame),
				6
			)

			box.FocusLost:Connect(function()
				entry.Value = box.Text
				if info.Callback then
					task.spawn(info.Callback, box.Text)
				end
			end)

			entry.SetValue = function(_, value)
				entry.Value = tostring(value)
				box.Text = entry.Value
				if info.Callback then
					task.spawn(info.Callback, entry.Value)
				end
			end

			return entry
		end

		function group:AddLabel(text)
			open()
			local label = make("TextLabel", {
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Font = Enum.Font.Gotham,
				TextSize = 15,
				TextColor3 = "dim",
				TextXAlignment = Enum.TextXAlignment.Left,
				TextWrapped = true,
				Text = text,
			})
			place(label)

			return {
				SetText = function(_, newText)
					label.Text = newText
				end,
			}
		end

		return group
	end

	local pages = {}

	local selected = {}

	local function selectPage(page, button, name)
		selected.page, selected.button, selected.name = page, button, name
		contentHeader.Text = name
		for _, other in ipairs(pages) do
			local active = other.button == button
			other.page.Visible = other.page == page
			tween(other.button, 0.16, {
				BackgroundColor3 = active and THEME.tabOn or THEME.row,
				BackgroundTransparency = active and 0.05 or 0.35,
				TextColor3 = "text",
			})
		end
	end

	refreshSelection = function()
		if selected.button then
			selectPage(selected.page, selected.button, selected.name)
		end
	end

	function newTab(name)
		local page = make("ScrollingFrame", {
			Position = UDim2.fromOffset(0, 30),
			Size = UDim2.new(1, 0, 1, -30),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = "accent",
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			Visible = false,
		}, contentHolder)
		padding(page, 10)
		make("UIListLayout", { Padding = UDim.new(0, 20), SortOrder = Enum.SortOrder.LayoutOrder }, page)

		local button = round(
			make("TextButton", {
				Size = UDim2.new(1, 0, 0, 33),
				BackgroundColor3 = "row",
				BackgroundTransparency = 0.35,
				Font = Enum.Font.GothamBold,
				TextSize = 24,
				TextColor3 = "text",
				Text = name,
				TextXAlignment = Enum.TextXAlignment.Left,
				AutoButtonColor = false,
				LayoutOrder = #pages + 1,
			}, sidebar),
			9
		)
		edge(button, "border", 0.6)
		make("UIPadding", { PaddingLeft = UDim.new(0, 10) }, button)

		table.insert(pages, { page = page, button = button })

		button.MouseEnter:Connect(function()
			if selected.button ~= button then
				tween(button, 0.12, { BackgroundColor3 = "rowLit", BackgroundTransparency = 0.15 })
			end
		end)
		button.MouseLeave:Connect(function()
			if selected.button ~= button then
				tween(button, 0.12, { BackgroundColor3 = "row", BackgroundTransparency = 0.35 })
			end
		end)
		button.MouseButton1Down:Connect(function()
			pressFeedback(button)
		end)
		button.MouseButton1Click:Connect(function()
			selectPage(page, button, name)
		end)

		if #pages == 1 then
			selectPage(page, button, name)
		end

		local state = { current = nil, order = 1 }
		return {
			AddLeftGroupbox = function(_, title)
				return newGroup(page, state, title)
			end,
			AddRightGroupbox = function(_, title)
				return newGroup(page, state, title)
			end,
		}
	end

	do
		local frames, elapsed, since = 0, 0, 0

		Master:Add(RunService.RenderStepped:Connect(function(dt)
			frames += 1
			elapsed += dt
			since += dt

			if elapsed >= 0.5 then
				fpsLabel.Text = ("%d fps"):format(math.floor(frames / elapsed + 0.5))
				frames, elapsed = 0, 0
			end

			if since >= 1 then
				since = 0
				local ok, value = pcall(function()
					return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
				end)
				pingLabel.Text = (ok and value) and ("%d ms"):format(math.floor(value + 0.5)) or "-- ms"
			end
		end))
	end

	UI = {

		applyBinds = function(saved)
			if typeof(saved) ~= "table" then
				return
			end
			for id, key in pairs(saved) do
				if bindActions[id] and typeof(key) == "string" then
					assign(id, key)
				end
			end
		end,
		themes = (function()
			local list = {}
			for name in pairs(THEMES) do
				table.insert(list, name)
			end
			table.sort(list)
			return list
		end)(),
		setTheme = applyTheme,
		notify = showNotification,
		destroy = function()
			pcall(freeCursor, false)
			pcall(function()
				screen:Destroy()
			end)
		end,
		setShown = setShown,
	}
end

local Tabs = {
	Main = newTab("Main"),
	Visuals = newTab("Visuals"),
	Night1 = newTab("Night 1"),
	Night2 = newTab("Night 2"),
	Night3 = newTab("Night 3"),
	Bunker = newTab("The Bunker"),
	Server = newTab("Server"),
	Configs = newTab("Configs"),
	Themes = newTab("Themes"),
	Settings = newTab("UI Settings"),
}

local StickyButtons = {}

local function Button(group, text, tooltip, callback, sticky)
	local wrapped = safe(callback, text)
	local run = wrapped

	if sticky then
		local entry = StickyButtons[text] or { pressed = false }
		entry.run = wrapped
		StickyButtons[text] = entry

		run = function()
			entry.pressed = true
			wrapped()
		end
	end

	local ok, btn = pcall(function()
		return group:AddButton({ Text = text, Func = run, Tooltip = tooltip })
	end)
	if ok then
		return btn
	end
	return group:AddButton(text, run)
end

local ToggleButtons = { list = {}, groups = {} }

local function setButtonText(btn, text)
	if typeof(btn) ~= "table" then
		return false
	end
	if pcall(function()
		btn:SetText(text)
	end) then
		return true
	end
	for _, value in pairs(btn) do
		if typeof(value) == "Instance" and (value:IsA("TextLabel") or value:IsA("TextButton")) then
			if pcall(function()
				value.Text = text
			end) then
				return true
			end
		end
	end
	return false
end

local function clearToggleGroup(name, except)
	local bucket = name and ToggleButtons.groups[name]
	if not bucket then
		return
	end
	for _, other in ipairs(bucket) do
		if other ~= except and other.state then
			other.state = false
			other.refresh()
		end
	end
end

local function ToggleButton(group, text, tooltip, apply, revert, options)
	options = options or {}

	local handle = {
		text = text,
		state = options.default == true,
		busy = false,
	}

	function handle.refresh()
		setButtonText(handle.button, handle.state and ("[ON] " .. text) or text)
	end

	function handle:Set(state)
		state = state == true
		if handle.state == state then
			return
		end
		handle.state = state
		handle.refresh()
	end

	function handle:Revert()
		if not handle.state or handle.busy then
			return
		end
		handle.busy = true
		local ok, err = pcall(revert)
		handle.busy = false
		handle.state = false
		handle.refresh()
		if not ok then
			warn(("[Sulfoxium Hub] %s undo failed: %s"):format(text, tostring(err)))
		end
	end

	function handle:SetActive(state)
		state = state == true
		if handle.busy or handle.state == state then
			return
		end

		handle.busy = true
		local ok, err = pcall(function()
			if state then
				clearToggleGroup(handle.groupName, handle)
				if apply() ~= false then
					handle.state = true
				end
			else
				revert()
				handle.state = false
			end
		end)

		handle.busy = false
		handle.refresh()
		if not ok then
			error(err, 0)
		end
	end

	handle.button = Button(group, text, tooltip, function()
		handle:SetActive(not handle.state)
	end)

	handle.keepOnReset = options.keepOnReset == true

	if options.group then
		local bucket = ToggleButtons.groups[options.group]
		if not bucket then
			bucket = {}
			ToggleButtons.groups[options.group] = bucket
		end
		table.insert(bucket, handle)
		handle.groupName = options.group
	end

	table.insert(ToggleButtons.list, handle)
	handle.refresh()
	return handle
end

local function revertToggleButtons()
	for i = #ToggleButtons.list, 1, -1 do
		local handle = ToggleButtons.list[i]
		if handle.state and not handle.keepOnReset then
			pcall(function()
				handle:Revert()
			end)
		end
	end
end

local function Toggle(group, id, info, defaultKey)
	local toggle = group:AddToggle(id, info)
	pcall(function()
		toggle:AddKeyPicker(id .. "Key", {
			Default = defaultKey or "None",
			SyncToggleState = true,
			Mode = "Toggle",
			Text = info.Text,
			NoUI = false,
		})
	end)
	return toggle
end

local function setLabel(label, text)
	if not label then
		return
	end
	pcall(function()
		label:SetText(text)
	end)
end

local MovementGroup = Tabs.Main:AddLeftGroupbox("Movement")
local SurvivalGroup = Tabs.Main:AddLeftGroupbox("Survival")
local BypassGroup = Tabs.Main:AddRightGroupbox("Bypass & Automation")
local UtilityGroup = Tabs.Main:AddRightGroupbox("Utility")

local ESPGroup = Tabs.Visuals:AddLeftGroupbox("ESP")
local CameraGroup = Tabs.Visuals:AddRightGroupbox("Camera")

local N1TPGroup = Tabs.Night1:AddLeftGroupbox("Teleports")
local N1ActGroup = Tabs.Night1:AddRightGroupbox("Actions")

local N2TPGroup = Tabs.Night2:AddLeftGroupbox("Teleports")
local N2ActGroup = Tabs.Night2:AddRightGroupbox("Actions")

local BunkerTPGroup = Tabs.Bunker:AddLeftGroupbox("Teleports")
local BunkerActGroup = Tabs.Bunker:AddRightGroupbox("Actions")

local WaypointGroup = Tabs.Server:AddLeftGroupbox("Waypoints")
local PlayerGroup = Tabs.Server:AddLeftGroupbox("Players")
local ServerGroup = Tabs.Server:AddRightGroupbox("Server")
local WatchGroup = Tabs.Server:AddRightGroupbox("Watch")

local function buildTeleports(group, spots)
	for _, spot in ipairs(spots) do
		Button(group, "TP: " .. spot.name, "Teleport to " .. spot.name, function()
			pushPosition()
			pivotTo(spot.cf)
			notify("Teleported to " .. spot.name)
		end)
	end

	Button(group, "< Return", "Go back to your previous position", function()
		if popPosition() then
			notify("Returned to previous position")
		else
			notify("No saved position to return to.")
		end
	end)
end

buildTeleports(N1TPGroup, NIGHT1_SPOTS)
buildTeleports(N2TPGroup, NIGHT2_SPOTS)
buildTeleports(BunkerTPGroup, BUNKER_SPOTS)

local baseWalkSpeed = 16
local baseJumpPower = 50

local function captureBaseStats()
	local hum = Char.humanoid()
	if not hum then
		return
	end
	if hum.WalkSpeed > 0 and hum.WalkSpeed < 100 then
		baseWalkSpeed = hum.WalkSpeed
	end
	if hum.UseJumpPower and hum.JumpPower > 0 and hum.JumpPower < 200 then
		baseJumpPower = hum.JumpPower
	end
end

Toggle(MovementGroup, "SpeedEnabled", {
	Text = "Speed Hack",
	Default = false,
	Tooltip = "Best speedhack",
	Callback = function(state)
		notify("Speed " .. (state and "enabled" or "disabled"))
	end,
}, "V")

MovementGroup:AddSlider("SpeedLevel", {
	Text = "Level",
	Default = 3.5,
	Min = 0.5,
	Max = 4,
	Rounding = 1,
	Tooltip = "4 Is as far as this goes and is the highest 0.5 is the lowest it goes",
})

Toggle(MovementGroup, "JumpEnabled", {
	Text = "Jump Power",
	Default = false,
	Callback = function(state)
		local hum = Char.humanoid()
		if hum and not state then
			hum.UseJumpPower = true
			hum.JumpPower = baseJumpPower
		end
	end,
})

MovementGroup:AddSlider("JumpPower", {
	Text = "Jump power",
	Default = 75,
	Min = 30,
	Max = 250,
	Rounding = 0,
})

Toggle(MovementGroup, "Noclip", {
	Text = "Noclip",
	Default = false,
	Tooltip = "Classic noclip",
	Callback = function(state)
		if state then
			Collision.acquire("noclip")
		else
			Collision.release("noclip")
		end
		notify("Noclip " .. (state and "enabled" or "disabled"))
	end,
}, "none")

Toggle(MovementGroup, "InfJump", {
	Text = "Infinite Jump",
	Default = false,
	Callback = function(state)
		if state then
			Master:Add(
				UserInputService.JumpRequest:Connect(function()
					if not tog("InfJump") then
						return
					end
					local hum = Char.humanoid()
					if hum then
						hum:ChangeState(Enum.HumanoidStateType.Jumping)
					end
				end),
				"infjump"
			)
		else
			Master:Remove("infjump")
		end
	end,
})

Toggle(MovementGroup, "AntiFling", {
	Text = "Anti-Fling",
	Default = true,
	Tooltip = "You already know what it does",
})

Toggle(MovementGroup, "AntiRagdoll", {
	Text = "Anti-Ragdoll",
	Default = false,
	Tooltip = "Forces you back upright out of PlatformStand / FallingDown",
})

Button(MovementGroup, "Fix Sprint", "Nudges SprintSpeed to unstick the sprint script", function()
	local char = Char.require()
	char:SetAttribute("SprintSpeed", 16)
	task.wait(0.1)
	char:SetAttribute("SprintSpeed", CONFIG.DEFAULT_SPRINT_SPEED)
	notify("Sprint reset.")
end)

local tpWalkCooldown = false

Master:Add(RunService.RenderStepped:Connect(function()
	if not tog("SpeedEnabled") or tpWalkCooldown then
		return
	end

	local root, hum = Char.root(), Char.humanoid()
	if not root or not hum then
		return
	end

	tpWalkCooldown = true
	root.CFrame = root.CFrame + hum.MoveDirection * (opt("SpeedLevel", 2) / 3.5)
	task.wait(0.01)
	tpWalkCooldown = false
end))

Master:Add(RunService.Heartbeat:Connect(function(dt)
	local hum = Char.humanoid()
	if not hum then
		return
	end
	local root = Char.root()
	if not root then
		return
	end

	if tog("JumpEnabled") then
		local power = opt("JumpPower", 75)
		hum.UseJumpPower = true
		if math.abs(hum.JumpPower - power) > 0.5 then
			hum.JumpPower = power
		end
	end

	if tog("AntiFling") then
		local velocity = root.AssemblyLinearVelocity
		if velocity.Magnitude > 250 then
			root.AssemblyLinearVelocity = velocity.Unit * 60
			root.AssemblyAngularVelocity = Vector3.zero
		end
	end

	if tog("AntiRagdoll") then
		if hum.PlatformStand then
			hum.PlatformStand = false
		end
		local state = hum:GetState()
		if state == Enum.HumanoidStateType.FallingDown or state == Enum.HumanoidStateType.Ragdoll then
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end
end))

local Survival = {}
local SurvivalState = {}

function Survival.infiniteStamina()
	local char = Char.get()
	if not char then
		return false
	end
	local sprint = char:FindFirstChild("Sprint")
	local stam = sprint and sprint:FindFirstChild("Stam")
	if not stam then
		return false
	end

	if not SurvivalState.stam or SurvivalState.stam.inst ~= stam then
		SurvivalState.stam = {
			inst = stam,
			max = stam:GetAttribute("Max"),
			value = stam.Value,
		}
	end

	stam:SetAttribute("Max", CONFIG.INF_VALUE)
	stam.Value = CONFIG.INF_VALUE
	return true
end

function Survival.restoreStamina()
	local saved = SurvivalState.stam
	SurvivalState.stam = nil
	if not saved or not saved.inst.Parent then
		return false
	end
	pcall(function()
		saved.inst:SetAttribute("Max", saved.max)
		saved.inst.Value = saved.value
	end)
	return true
end

function Survival.infiniteOxygen()
	local char = Char.get()
	if not char then
		return false
	end
	local breath = char:FindFirstChild("Breath")
	if not breath then
		return false
	end

	local blur = Lighting:FindFirstChild("Blur")
	local sounds = Workspace:FindFirstChild("Sounds")
	local breathSfx = sounds and sounds:FindFirstChild("HeavyBreath")

	if not SurvivalState.breath or SurvivalState.breath.inst ~= breath then
		local blurEnabled, sfxLooped
		if blur then
			blurEnabled = blur.Enabled
		end
		if breathSfx then
			sfxLooped = breathSfx.Looped
		end

		SurvivalState.breath = {
			inst = breath,
			max = breath:GetAttribute("Max"),
			value = breath.Value,
			blur = blur,
			blurOn = blurEnabled,
			sfx = breathSfx,
			sfxLooped = sfxLooped,
		}
	end

	breath:SetAttribute("Max", CONFIG.INF_VALUE)
	breath.Value = CONFIG.INF_VALUE

	if blur then
		blur.Enabled = false
	end

	if breathSfx then
		breathSfx.Looped = false
		breathSfx.Playing = false
	end
	return true
end

function Survival.restoreOxygen()
	local saved = SurvivalState.breath
	SurvivalState.breath = nil
	if not saved then
		return false
	end

	pcall(function()
		if saved.inst.Parent then
			saved.inst:SetAttribute("Max", saved.max)
			saved.inst.Value = saved.value
		end
	end)
	pcall(function()
		if saved.blur and saved.blur.Parent and saved.blurOn ~= nil then
			saved.blur.Enabled = saved.blurOn
		end
	end)
	pcall(function()
		if saved.sfx and saved.sfx.Parent and saved.sfxLooped ~= nil then
			saved.sfx.Looped = saved.sfxLooped
		end
	end)
	return true
end

function Survival.disableCold()
	local char = Char.get()
	if not char then
		return false
	end
	local temp = char:FindFirstChild("Temperature")
	if not temp then
		return false
	end
	SurvivalState.cold = temp
	temp.Enabled = false
	return true
end

function Survival.enableCold()
	local char = Char.get()
	local temp = SurvivalState.cold or (char and char:FindFirstChild("Temperature"))
	SurvivalState.cold = nil
	if not temp or not temp.Parent then
		return false
	end
	temp.Enabled = true
	return true
end

function Survival.disableDeathHandler()
	local scripts = LocalPlayer:FindFirstChild("PlayerScripts")
	local handler = scripts and scripts:FindFirstChild("DeathHandler")
	if not handler then
		return false
	end
	SurvivalState.deathHandler = handler
	handler.Enabled = false
	return true
end

function Survival.enableDeathHandler()
	local scripts = LocalPlayer:FindFirstChild("PlayerScripts")
	local handler = SurvivalState.deathHandler or (scripts and scripts:FindFirstChild("DeathHandler"))
	SurvivalState.deathHandler = nil
	if not handler or not handler.Parent then
		return false
	end
	handler.Enabled = true
	return true
end

function Survival.topUpHealth()
	local hum = Char.humanoid()
	if not hum or hum.Health <= 0 then
		return false
	end
	if hum.Health < hum.MaxHealth then
		hum.Health = hum.MaxHealth
	end
	return true
end

local function survivalButton(text, tooltip, apply, revert, successMsg, revertMsg)
	return ToggleButton(SurvivalGroup, text, tooltip, function()
		if apply() then
			notify(successMsg)
			return true
		end
		notify("Not available in this place / not spawned yet.")
		return false
	end, function()
		revert()
		notify(revertMsg)
	end)
end

survivalButton(
	"Infinite Stamina",
	"Sets Sprint.Stam to a huge value — press again to put the original value back",
	Survival.infiniteStamina,
	Survival.restoreStamina,
	"Infinite stamina applied.",
	"Stamina restored to normal."
)

survivalButton(
	"Infinite Oxygen",
	"Sets Breath to a huge value and kills the blur — press again to put it back",
	Survival.infiniteOxygen,
	Survival.restoreOxygen,
	"Infinite oxygen applied.",
	"Oxygen restored to normal."
)

survivalButton(
	"Disable Cold",
	"Disables the Temperature script — press again to re-enable it",
	Survival.disableCold,
	Survival.enableCold,
	"Freeze script disabled.",
	"Freeze script re-enabled."
)

survivalButton(
	"Disable DeathHandler",
	"Disables the DeathHandler LocalScript — press again to re-enable it",
	Survival.disableDeathHandler,
	Survival.enableDeathHandler,
	"DeathHandler disabled.",
	"DeathHandler re-enabled."
)

Toggle(SurvivalGroup, "SurvivalLoop", {
	Text = "Keep Survival Stats Maxed",
	Default = false,
	Tooltip = "Re-applies stamina, oxygen and cold immunity on a timer",
	Callback = function(state)
		if not state then
			return
		end
		spawnSafe(function()
			while tog("SurvivalLoop") do
				pcall(Survival.infiniteStamina)
				pcall(Survival.infiniteOxygen)
				pcall(Survival.disableCold)
				task.wait(CONFIG.SURVIVAL_INTERVAL)
			end
		end, "Survival loop")
	end,
})

Toggle(SurvivalGroup, "AutoHeal", {
	Text = "Auto Heal",
	Default = false,
	Tooltip = "Restores health whenever it drops below maximum",
	Callback = function(state)
		if not state then
			return
		end
		spawnSafe(function()
			while tog("AutoHeal") do
				pcall(Survival.topUpHealth)
				task.wait(0.5)
			end
		end, "Auto heal")
	end,
})

Toggle(SurvivalGroup, "AutoRespawn", {
	Text = "Auto Respawn",
	Default = false,
	Tooltip = "Fires LoadCharacter shortly after you die",
	Callback = function(state)
		if state then
			local hum = Char.humanoid()
			if hum then
				Master:Add(
					hum.Died:Connect(function()
						if not tog("AutoRespawn") then
							return
						end
						task.wait(2)
						fireRemote("LoadCharacter")
					end),
					"autoRespawn"
				)
			end
		else
			Master:Remove("autoRespawn")
		end
	end,
})

Toggle(SurvivalGroup, "AutoReapply", {
	Text = "Re-apply on respawn",
	Default = true,
	Tooltip = "Automatically restores stamina/oxygen/cold immunity after you respawn",
})

local respawnHooks = {}

local function onCharacterAdded(char)
	char:WaitForChild("HumanoidRootPart", 10)
	char:WaitForChild("Humanoid", 10)
	task.wait(0.5)

	captureBaseStats()
	Collision.onRespawn()

	if tog("AutoRespawn") then
		local hum = Char.humanoid()
		if hum then
			Master:Add(
				hum.Died:Connect(function()
					if not tog("AutoRespawn") then
						return
					end
					task.wait(2)
					fireRemote("LoadCharacter")
				end),
				"autoRespawn"
			)
		end
	end

	if tog("AutoReapply") then
		pcall(Survival.infiniteStamina)
		pcall(Survival.infiniteOxygen)
		pcall(Survival.disableCold)
	end

	for _, hook in ipairs(respawnHooks) do
		pcall(hook)
	end
end

Master:Add(LocalPlayer.CharacterAdded:Connect(function(char)
	spawnSafe(function()
		onCharacterAdded(char)
	end, "respawn handler")
end))

if LocalPlayer.Character then
	captureBaseStats()
end

ToggleButton(
	BypassGroup,
	"Anti-Cheat Bypass",
	"Renames the Kick remote and disables AC LocalScripts — press again to put them back",
	function()
		local swapped, count = ACSuppressor.run()
		notify(
			("Bypass applied. Kick remote: %s | scripts disabled: %d"):format(
				swapped and "swapped" or "not found",
				count
			),
			5
		)
	end,
	function()
		local restored = ACSuppressor.restore()
		notify(("Bypass reverted. Kick remote restored | scripts re-enabled: %d"):format(restored), 5)
	end,
	{ default = true, keepOnReset = true }
)

local closetBarriers = {}

ToggleButton(
	BypassGroup,
	"Remove Closet Barriers",
	"Detaches the Ignore part blocking closets — press again to put them back",
	function()
		local removed = 0
		for _, obj in ipairs(Workspace:GetChildren()) do
			if obj.Name == "Closet" then
				local ignore = obj:FindFirstChild("Ignore")
				if ignore then
					table.insert(closetBarriers, { inst = ignore, parent = obj })
					ignore.Parent = nil
					removed += 1
				end
			end
		end
		notify(("Cleared %d closet barrier(s)."):format(removed))
	end,
	function()
		local restored = 0
		for _, entry in ipairs(closetBarriers) do
			if entry.parent and entry.parent.Parent then
				if pcall(function()
					entry.inst.Parent = entry.parent
				end) then
					restored += 1
				end
			end
		end
		closetBarriers = {}
		notify(("Restored %d closet barrier(s)."):format(restored))
	end
)

Toggle(BypassGroup, "AutoWire", {
	Text = "Auto-Wire",
	Default = false,
	Tooltip = "Automatically clicks sparking wires in the fuse box",
	Callback = function(state)
		if not state then
			return
		end
		spawnSafe(function()
			while tog("AutoWire") do
				local folder = remotes()
				local clickWire = folder and folder:FindFirstChild("ClickWire")
				if not clickWire then
					notify("ClickWire remote missing — Auto-Wire disabled.", 5)
					setToggle("AutoWire", false)
					return
				end

				local fuseBox = Workspace:FindFirstChild("FuseBox")
				local wires = fuseBox and fuseBox:FindFirstChild("Wires")
				if wires then
					for _, wire in ipairs(wires:GetChildren()) do
						if not tog("AutoWire") then
							return
						end
						local sparkles = wire:FindFirstChild("Sparkles")
						if sparkles and sparkles.Enabled then
							clickWire:FireServer(wire)
							task.wait(0.5)
						end
					end
				end
				task.wait(0.4)
			end
		end, "AutoWire")
	end,
})

Toggle(BypassGroup, "AutoPrompt", {
	Text = "Auto Interact",
	Default = false,
	Tooltip = "Fires every ProximityPrompt within range automatically",
	Callback = function(state)
		if not state then
			return
		end
		if not Exec.hasPrompt then
			notify("Executor has no fireproximityprompt — Auto Interact disabled.", 5)
			setToggle("AutoPrompt", false)
			return
		end
		spawnSafe(function()
			while tog("AutoPrompt") do
				local root = Char.root()
				if root then
					local range = opt("PromptRange", 18)
					for _, inst in ipairs(Workspace:GetDescendants()) do
						if not tog("AutoPrompt") then
							return
						end
						if inst:IsA("ProximityPrompt") and inst.Enabled then
							local parent = inst.Parent
							local pos = parent and worldPosition(parent)
							if pos and (pos - root.Position).Magnitude <= range then
								Exec.proximityPrompt(inst)
							end
						end
					end
				end
				task.wait(CONFIG.PROMPT_INTERVAL)
			end
		end, "Auto interact")
	end,
})

BypassGroup:AddSlider("PromptRange", {
	Text = "Interact range",
	Default = 18,
	Min = 5,
	Max = 120,
	Rounding = 0,
	Suffix = " studs",
})

-- Larry does not spawn on Night 3, so the notifier is locked off there rather than
-- left switchable and silent.  The Visuals tab spawn alerts cover that map.
local NIGHT3 = game.PlaceId == NIGHT3_PLACE_ID

Toggle(BypassGroup, "EventNotifier", {
	Text = "Larry Spawn Notifier",
	Default = false,
	Locked = NIGHT3,
	Tooltip = NIGHT3 and "Unavailable on Night 3 - use Spawn Alerts in the Visuals tab"
		or "Notifies when the Mutant spawns or despawns",
	Callback = function(state)
		if state then
			-- Was ChildAdded, which only sees direct children of Workspace and so
			-- missed the Mutant entirely when it spawns nested.
			Master:Add(
				Workspace.DescendantAdded:Connect(function(child)
					if child.Name ~= "Mutant" then
						return
					end
					local config = child:FindFirstChild("Config")
					local wandering = config and config:FindFirstChild("Wandering")
					if wandering then
						notify(wandering.Value and "Larry spawned OUTSIDE!" or "Larry spawned in a WINDOW!", 6)
					else
						notify("Larry spawned!", 6)
					end
				end),
				"notifierAdd"
			)

			Master:Add(
				Workspace.DescendantRemoving:Connect(function(child)
					if child.Name == "Mutant" then
						notify("Larry despawned.", 4)
					end
				end),
				"notifierRemove"
			)
			notify("Spawn notifier enabled.")
		else
			Master:Remove("notifierAdd")
			Master:Remove("notifierRemove")
			notify("Spawn notifier disabled.")
		end
	end,
})

Toggle(BypassGroup, "AntiAFK", {
	Text = "Anti-AFK",
	Default = true,
	Tooltip = "Prevents the 20-minute idle kick",
	Callback = function(state)
		if state then
			Master:Add(
				LocalPlayer.Idled:Connect(function()
					if not tog("AntiAFK") then
						return
					end
					VirtualInputManager:SendMouseMoveEvent(0, 0, game)
					task.wait(1)
					VirtualInputManager:SendMouseMoveEvent(1, 1, game)
				end),
				"antiafk"
			)
		else
			Master:Remove("antiafk")
		end
	end,
})

setToggle("AntiAFK", true)

local staticOverlay

ToggleButton(
	UtilityGroup,
	"Disable Static Overlay",
	"Hides the DialogueUI static effect — press again to show it",
	function()
		local gui = LocalPlayer:FindFirstChild("PlayerGui")
		local dialogue = gui and gui:FindFirstChild("DialogueUI")
		local static = dialogue and dialogue:FindFirstChild("Static")
		if not static then
			notify("Static overlay not found.")
			return false
		end
		staticOverlay = static
		static.Visible = false
		notify("Static disabled.")
	end,
	function()
		if staticOverlay and staticOverlay.Parent then
			pcall(function()
				staticOverlay.Visible = true
			end)
		end
		staticOverlay = nil
		notify("Static overlay restored.")
	end
)

local mutedSounds = {}

ToggleButton(
	UtilityGroup,
	"Mute All Game Sounds",
	"Silences every SoundGroup and loose Sound — press again to bring the volume back",
	function()
		local muted = 0
		for _, inst in ipairs(game:GetDescendants()) do
			if inst:IsA("Sound") and inst.Volume > 0 then
				table.insert(mutedSounds, { inst = inst, volume = inst.Volume })
				inst.Volume = 0
				muted += 1
			end
		end
		notify(("Muted %d sound(s)."):format(muted))
	end,
	function()
		local restored = 0
		for _, entry in ipairs(mutedSounds) do
			if entry.inst.Parent then
				if pcall(function()
					entry.inst.Volume = entry.volume
				end) then
					restored += 1
				end
			end
		end
		mutedSounds = {}
		notify(("Restored %d sound(s)."):format(restored))
	end
)

Button(UtilityGroup, "Rejoin Server", "Teleports you back into the same place", function()
	notify("Rejoining...", 3)
	task.wait(0.5)
	TeleportService:Teleport(game.PlaceId, LocalPlayer)
end)

UtilityGroup:AddLabel("Executor support:")
UtilityGroup:AddLabel(("  ClickDetector: %s"):format(Exec.hasClick and "yes" or "NO"))
UtilityGroup:AddLabel(("  ProximityPrompt: %s"):format(Exec.hasPrompt and "yes" or "NO"))
UtilityGroup:AddLabel(("  mousemoverel: %s"):format(Exec.hasMouse and "yes" or "NO"))
UtilityGroup:AddLabel(("  Drawing API: %s"):format(DrawingLib and "yes" or "NO"))
UtilityGroup:AddLabel(("  File system: %s"):format(Exec.hasFiles and "yes" or "NO"))
-- Reports what actually resolved, not what the executor claims it supports.
UtilityGroup:AddLabel(("  Custom images: %s"):format(ICON.id() and "yes" or "NO (plain buttons)"))
UtilityGroup:AddLabel(("  Hidden UI parent: %s"):format(hiddenUI == CoreGui and "CoreGui" or "gethui"))

local ESP_TRACERS = {}

local ESP = {
	active = {},
	enabled = {},
	running = false,
}

local ESP_NAME_CATEGORIES = {}
local ESP_PATTERN_CATEGORIES = {}

local function notNestedInMatch(inst)
	local parent = inst.Parent
	while parent and parent ~= Workspace do
		if ESP_NAME_CATEGORIES[parent.Name] then
			return false
		end

		local lowerName
		for _, cat in ipairs(ESP_PATTERN_CATEGORIES) do
			lowerName = lowerName or parent.Name:lower()
			for _, word in ipairs(cat.patterns) do
				if lowerName:find(word, 1, true) then
					return false
				end
			end
		end

		parent = parent.Parent
	end
	return true
end

local function hasVisiblePart(inst)
	if inst:IsA("BasePart") then
		return inst.Transparency < 1
	end
	for _, part in ipairs(inst:GetDescendants()) do
		if part:IsA("BasePart") and part.Transparency < 1 then
			return true
		end
	end
	return false
end

local function isLiveJerryCan(inst)
	if inst:FindFirstAncestorOfClass("Backpack") then
		return false
	end
	local model = inst:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return false
		end
		model = model:FindFirstAncestorOfClass("Model")
	end

	local parent = inst.Parent
	while parent and parent ~= Workspace do
		if parent.Name == "Cabins" then
			return false
		end
		parent = parent.Parent
	end

	return hasVisiblePart(inst)
end

local ESP_CATEGORIES = {
    { key = "Players", text = "Players", default = Color3.fromRGB(80, 140, 255) },
    { key = "Larry", text = "Larry (Mutant)", default = Color3.fromRGB(255, 0, 0), names = { Mutant = true } },
    { key = "Stalker", text = "Stalker", default = Color3.fromRGB(255, 0, 200), names = { Stalker = true } },
    { key = "Zombies", text = "Zombies", default = Color3.fromRGB(0, 155, 0), names = { Zombie = true, BloodZombie = true, FrozenZombie = true, FrozenBloodZombie = true } },
    { key = "Abomination", text = "Abomination / Rat", default = Color3.fromRGB(255, 0, 0), names = { BunkerRat = true } },
    { key = "Generators", text = "Generators", default = Color3.fromRGB(140, 215, 255), names = { Generator = true } },
    { key = "Mutant", text = "Mutant", default = Color3.fromRGB(140, 215, 255), names = { Mutant = true } },
    { key = "WorkerHead", text = "WorkerHead", default = Color3.fromRGB(140, 215, 255), names = { WorkerHead = true } },
    { key = "Battery", text = "Battery", default = Color3.fromRGB(140, 215, 255), names = { Battery = true } },
    { key = "Medkit", text = "Medkit", default = Color3.fromRGB(140, 215, 255), names = { Medkit = true } },
    { key = "Camera", text = "Camera", default = Color3.fromRGB(255, 127.5, 255), names = { Camera = true } },
    { key = "Marshmallow", text = "Marshmallow", default = Color3.fromRGB(255, 127.5, 255), names = { Marshmallow = true } },
    { key = "Heater", text = "Heater", default = Color3.fromRGB(140, 215, 255), names = { Heater = true }, size = Vector2.new(0, 0) },
    { key = "JerryCan", text = "JerryCan", default = Color3.fromRGB(40, 1, 55), names = { JerryCan = true }, size = Vector2.new(0, 0) },

    {
        key = "AmmoPiles",
        text = "Ammo",
        displayName = "Ammo",
        default = Color3.fromRGB(255, 200, 50),
        names = { Shells = true, Log = true },
        filter = function(inst)
            if inst.Name ~= "Shells" and inst.Name ~= "Log" then
                return false
            end

            local pile = inst.Parent
            if not pile then
                return false
            end

            if pile.Name ~= "LeftAmmoPile" and pile.Name ~= "RightAmmoPile" then
                return false
            end

            local ammoPiles = Workspace:FindFirstChild("AmmoPiles")
            if not ammoPiles then
                return false
            end

            if pile.Parent ~= ammoPiles then
                return false
            end

            if not pile:FindFirstChild("Shells") then
                return false
            end

            return true
        end
    },
}

local THREAT_KEYS = { Larry = true, Stalker = true, Zombies = true, Abomination = true, Monster = true }

for _, cat in ipairs(ESP_CATEGORIES) do
	if cat.names then
		for name in pairs(cat.names) do
			local claimed = ESP_NAME_CATEGORIES[name]
			if claimed then
				table.insert(claimed, cat)
			else
				ESP_NAME_CATEGORIES[name] = { cat }
			end
		end
	end
end

local ESP_CATEGORY_BY_KEY = {}
for _, cat in ipairs(ESP_CATEGORIES) do
	ESP_CATEGORY_BY_KEY[cat.key] = cat
	if cat.patterns then
		table.insert(ESP_PATTERN_CATEGORIES, cat)
	end
end

local function espColor(key)
	local value = opt("ESP_" .. key .. "Color")
	if value then
		return value
	end
	for _, cat in ipairs(ESP_CATEGORIES) do
		if cat.key == key then
			return cat.default
		end
	end
	return Color3.new(1, 1, 1)
end

local SELF_ESP_COLOR = Color3.fromRGB(0, 80, 20)

local espScreen = Instance.new("ScreenGui")
espScreen.Name = "RMx_ESPLabels"
espScreen.ResetOnSpawn = false
espScreen.IgnoreGuiInset = true
espScreen.DisplayOrder = 998
espScreen.Parent = hiddenUI
Master:Add(espScreen, "espScreen")

local function makeEspEntry(inst, key, label, colorOverride)
	local color = colorOverride or espColor(key)

	local highlight = Instance.new("Highlight")
	highlight.Name = "RMx_ESP"
	highlight.Adornee = inst
	highlight.FillColor = color
	highlight.FillTransparency = 0.6

	highlight.OutlineTransparency = 1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = hiddenUI

	local adornPart
	if inst:IsA("BasePart") then
		adornPart = inst
	elseif inst:IsA("Model") then
		local torso = inst:FindFirstChild("torso", true)

		if torso and torso:IsA("BasePart") then
			adornPart = torso
		elseif inst:FindFirstChildOfClass("Humanoid") then
			local highest
			for _, part in ipairs(inst:GetDescendants()) do
				if part:IsA("BasePart") and (not highest or part.Position.Y > highest.Position.Y) then
					highest = part
				end
			end
			adornPart = highest
		end

		adornPart = adornPart or inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart", true)
	end
    
	local textLabel
	if adornPart and adornPart:IsA("BasePart") then
		textLabel = Instance.new("TextLabel")
		textLabel.Name = "RMx_ESPLabel"
		textLabel.AnchorPoint = Vector2.new(0.5, 1)
		textLabel.Size = UDim2.fromOffset(0, 0)
		textLabel.AutomaticSize = Enum.AutomaticSize.XY
		textLabel.TextScaled = false
		textLabel.TextWrapped = false
		textLabel.BackgroundTransparency = 1
		textLabel.Font = Enum.Font.GothamBold
		textLabel.TextSize = CONFIG.ESP_NAME_MIN
		textLabel.TextColor3 = color
		textLabel.TextStrokeTransparency = 0.4
		textLabel.Text = label or inst.Name
		textLabel.Visible = false
		textLabel.Parent = espScreen
	end

	return {
		key = key,
		label = label or inst.Name,
		realLabel = label or inst.Name,
		color = color,
		colorOverride = colorOverride,
		highlight = highlight,
		text = textLabel,
		adornPart = adornPart,
		humanoid = inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") or nil,
		tracer = nil,
	}
end

local function destroyTracer(entry)
	local tracer = entry.tracer
	if not tracer then
		return
	end
	entry.tracer = nil

	pcall(function()
		tracer.Visible = false
	end)

	if not pcall(function()
		tracer:Remove()
	end) then
		pcall(function()
			tracer:Destroy()
		end)
	end

	ESP_TRACERS[tracer] = nil
end

local function removeEspEntry(inst)
	local entry = ESP.active[inst]
	if not entry then
		return
	end
	ESP.active[inst] = nil
	destroyItem(entry.highlight)
	destroyItem(entry.text)
	destroyTracer(entry)
end

local function addEspEntry(inst, key, label, colorOverride)
	ESP.active[inst] = makeEspEntry(inst, key, label, colorOverride)
end

local function matchesPattern(cat, lowerName)
	for _, word in ipairs(cat.excludes or {}) do
		if lowerName:find(word, 1, true) then
			return false
		end
	end
	for _, word in ipairs(cat.patterns) do
		if lowerName:find(word, 1, true) then
			return true
		end
	end
	return false
end

local function categoryFor(inst)
	local claimed = ESP_NAME_CATEGORIES[inst.Name]

	if claimed then
		if not inst:IsA("Model") and not inst:IsA("BasePart") then
			return nil
		end
		if not hasVisiblePart(inst) then
			return nil
		end

		for _, cat in ipairs(claimed) do
			if ESP.enabled[cat.key] and (not cat.filter or cat.filter(inst)) then
				return cat.key
			end
		end
		return nil
	end

	local lowerName
	for _, cat in ipairs(ESP_PATTERN_CATEGORIES) do
		if ESP.enabled[cat.key] then
			lowerName = lowerName or inst.Name:lower()
			if
				matchesPattern(cat, lowerName)
				and (inst:IsA("Model") or inst:IsA("BasePart"))
				and hasVisiblePart(inst)
				and (not cat.filter or cat.filter(inst))
			then
				return cat.key
			end
		end
	end
	return nil
end

local function considerInstance(inst)
    if ESP.active[inst] then
        return
    end

    local key = categoryFor(inst)

    if key then
        if key == "AmmoPiles" then
            if inst.Name == "Shells" then
                addEspEntry(inst, key, "Ammo")
            elseif inst.Name == "Log" then
                addEspEntry(inst, key, "")
                local entry = ESP.active[inst]
                if entry then
                    entry.noTracer = true
                end
            else
                addEspEntry(inst, key)
            end
        else
            addEspEntry(inst, key)
        end
    end
end

local function sweepPlayers()
	if not ESP.enabled.Players then
		return
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		if char and not ESP.active[char] then
			local isSelf = plr == LocalPlayer
			addEspEntry(char, "Players", tog("HideNames") and "*Hidden*" or plr.Name, isSelf and SELF_ESP_COLOR or nil)

			local fresh = ESP.active[char]
			if fresh then
				fresh.realLabel = plr.Name
			end

			local entry = ESP.active[char]
			if entry then
				entry.isSelf = isSelf
			end
		end
	end
end

local function sweepWorkspace()
	local processed = 0
	for _, inst in ipairs(Workspace:GetDescendants()) do
		if not ESP.running then
			return
		end
		considerInstance(inst)
		processed += 1
		if processed >= CONFIG.ESP_SWEEP_BUDGET then
			processed = 0
			RunService.Heartbeat:Wait()
		end
	end
	sweepPlayers()
end

local function dropDeadEntries()
	for inst in pairs(ESP.active) do
		if not inst:IsDescendantOf(Workspace) then
			removeEspEntry(inst)
		end
	end
end

local function pruneEsp()
	for inst, entry in pairs(ESP.active) do
		local cat = ESP_CATEGORY_BY_KEY[entry.key]

		local stale = not inst:IsDescendantOf(Workspace)
			or not ESP.enabled[entry.key]
			or not hasVisiblePart(inst)
			or (cat and cat.filter and not cat.filter(inst))

		if stale then
			removeEspEntry(inst)
		end
	end
end

local nearestThreat = { name = nil, distance = math.huge }

local function startEsp()
	if ESP.running then
		return
	end
	ESP.running = true

	Master:Add(
		Workspace.DescendantAdded:Connect(function(inst)
			if not ESP.running then
				return
			end

			if not ESP_NAME_CATEGORIES[inst.Name] then
				return
			end
			task.defer(function()
				if inst.Parent then
					considerInstance(inst)
				end
			end)
		end),
		"espAdded"
	)

	task.spawn(function()
		while ESP.running do
			pcall(dropDeadEntries)
			task.wait(0.1)
		end
	end)

	task.spawn(function()
		while ESP.running do
			pcall(sweepPlayers)
			pcall(pruneEsp)
			task.wait(CONFIG.ESP_PLAYER_INTERVAL)
		end
	end)

	task.spawn(function()
		while ESP.running do
			task.wait(CONFIG.ESP_SWEEP_INTERVAL)
			if ESP.running then
				pcall(sweepWorkspace)
			end
		end
	end)

	local accumulator = CONFIG.ESP_LABEL_INTERVAL

	local function drawEsp(dt)
		local camera = Workspace.CurrentCamera
		local tracersOn = DrawingLib ~= nil and camera ~= nil and tog("ESPTracers")

		accumulator += dt
		local doLabels = accumulator >= CONFIG.ESP_LABEL_INTERVAL
		if doLabels then
			accumulator = 0
		end

		for drawing in pairs(ESP_TRACERS) do
			if not pcall(function()
				drawing.Visible = false
			end) then
				ESP_TRACERS[drawing] = nil
			end
		end

		if not doLabels and not tracersOn and next(ESP.active) == nil then
			return
		end

		local root = Char.root()
		if not root then
			return
		end
		local origin = root.Position
		local maxDistance = opt("ESPDistance", CONFIG.ESP_MAX_DISTANCE)

		local viewport = camera and camera.ViewportSize
		local tracerOrigin = viewport and Vector2.new(viewport.X / 2, viewport.Y / 2)

		local limitX = viewport and viewport.X * 3 or 6000
		local limitY = viewport and viewport.Y * 3 or 6000
		local closestName, closestDistance = nil, math.huge

		for inst, entry in pairs(ESP.active) do
			local part = entry.adornPart

			if part and inst:IsDescendantOf(Workspace) and part:IsDescendantOf(Workspace) then
				local distance = (part.Position - origin).Magnitude
				local visible = distance <= maxDistance

				if doLabels and THREAT_KEYS[entry.key] and distance < closestDistance then
					closestName, closestDistance = entry.label, distance
				end

				if entry.text then
					if visible and camera then
						local point = camera:WorldToViewportPoint(part.Position + Vector3.new(0, 2.6, 0))
						entry.text.Visible = point.Z > 0

						if point.Z > 0 then
							entry.text.Position = UDim2.fromOffset(point.X, point.Y)

							-- Sized from the projection depth, which is what
							-- decides how big the target itself looks, then held
							-- between the two limits in CONFIG. Close in it grows
							-- to the cap; far out it settles on the floor and
							-- stays readable however far away the target is.
							entry.text.TextSize = math.clamp(
								math.floor(CONFIG.ESP_NAME_REF / math.max(point.Z, 1)),
								CONFIG.ESP_NAME_MIN,
								CONFIG.ESP_NAME_MAX)
						end
					else
						entry.text.Visible = false
					end
				end

				if tracersOn and visible and not entry.isSelf and not entry.noTracer then
					local tracer = entry.tracer

					if not tracer and not entry.tracerFailed then
						local ok, line = pcall(function()
							return DrawingLib.new("Line")
						end)
						if ok and line then
							line.Thickness = opt("TracerThickness", 1)
							line.Transparency = 1
							line.Color = entry.color
							line.ZIndex = 1
							entry.tracer = line
							tracer = line
							ESP_TRACERS[line] = true
						else
							entry.tracerFailed = true
						end
					end

					if tracer then
						local point = camera:WorldToViewportPoint(part.Position)

						if point.Z > 0 then
							tracer.From = tracerOrigin
							tracer.To =
								Vector2.new(math.clamp(point.X, -limitX, limitX), math.clamp(point.Y, -limitY, limitY))
							tracer.Visible = true
						end
					end
				end
			else
				removeEspEntry(inst)
			end
		end

		if doLabels then
			nearestThreat.name = closestName
			nearestThreat.distance = closestDistance
		end
	end

	RunService:BindToRenderStep("SulfoxiumEsp", Enum.RenderPriority.Last.Value + 1, drawEsp)

	Master:Add(function()
		pcall(function()
			RunService:UnbindFromRenderStep("SulfoxiumEsp")
		end)
	end, "espLabels")
end

local function stopEspIfIdle()
	for _, enabled in pairs(ESP.enabled) do
		if enabled then
			return
		end
	end
	ESP.running = false
	Master:Remove("espAdded")
	Master:Remove("espLabels")
	for inst in pairs(ESP.active) do
		removeEspEntry(inst)
	end
	nearestThreat.name = nil
	nearestThreat.distance = math.huge
end

local function buildEspToggle(group, cat)
	local toggle = Toggle(group, "ESP_" .. cat.key, {
		Text = cat.text,
		Default = false,
		Callback = function(state)
			ESP.enabled[cat.key] = state
			if state then
				startEsp()
				spawnSafe(sweepWorkspace, "ESP sweep")
			else
				pruneEsp()
				stopEspIfIdle()
			end
		end,
	})

	pcall(function()
		toggle:AddColorPicker("ESP_" .. cat.key .. "Color", {
			Default = cat.default,
			Title = cat.text .. " colour",
			Callback = function(color)
				for _, entry in pairs(ESP.active) do
					if entry.key == cat.key and not entry.colorOverride then
						entry.color = color
						entry.highlight.FillColor = color
						if entry.text then
							entry.text.TextColor3 = color
						end
						if entry.tracer then
							entry.tracer.Color = color
						end
					end
				end
			end,
		})
	end)

	return toggle
end

for _, cat in ipairs(ESP_CATEGORIES) do
	local hidden = cat.hideIn and cat.hideIn[game.PlaceId]
	if not cat.tab and not hidden then
		buildEspToggle(ESPGroup, cat)
	end
end

local hiddenNames = setmetatable({}, { __mode = "k" })

local function applyHiddenNames(hide)
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			if hide then
				if hiddenNames[hum] == nil then
					hiddenNames[hum] = hum.DisplayName
				end
				if hum.DisplayName ~= "*Hidden*" then
					hum.DisplayName = "*Hidden*"
				end
			elseif hiddenNames[hum] ~= nil then
				pcall(function()
					hum.DisplayName = hiddenNames[hum]
				end)
				hiddenNames[hum] = nil
			end
		end
	end

	for _, entry in pairs(ESP.active) do
		if entry.key == "Players" then
			entry.label = hide and "*Hidden*" or (entry.realLabel or entry.label)
			if entry.text then
				entry.text.Text = entry.label
			end
		end
	end
end

Toggle(ESPGroup, "HideNames", {
	Text = "Hide Everyone's Names",
	Default = false,
	Tooltip = "Every player becomes Hidden, above their head and on the ESP",
	Callback = function(state)
		if not state then
			applyHiddenNames(false)
			notify("Names restored.")
			return
		end

		spawnSafe(function()
			while tog("HideNames") do
				applyHiddenNames(true)
				task.wait(1)
			end
		end, "Hide names")
		notify("Everyone is Hidden.")
	end,
})

Toggle(ESPGroup, "ESPTracers", {
	Text = "Tracers",
	Default = false,
	Tooltip = DrawingLib and "Redraws every frame so lines stay glued to the target" or "Unsupported: no Drawing API",
	Callback = function(state)
		if state and not DrawingLib then
			notify("Executor has no Drawing API — tracers unavailable.", 5)
			setToggle("ESPTracers", false)
			return
		end
		if not state then
			for _, entry in pairs(ESP.active) do
				destroyTracer(entry)
			end
		end
	end,
})

ESPGroup:AddSlider("TracerThickness", {
	Text = "Tracer thickness",
	Default = 1,
	Min = 1,
	Max = 5,
	Rounding = 0,
	Callback = function(value)
		for _, entry in pairs(ESP.active) do
			if entry.tracer then
				entry.tracer.Thickness = value
			end
		end
	end,
})

ESPGroup:AddSlider("ESPDistance", {
	Text = "Label distance",
	Default = CONFIG.ESP_MAX_DISTANCE,
	Min = 100,
	Max = 5000,
	Rounding = 0,
	Suffix = "m",
})

Button(ESPGroup, "Toggle All ESP", "Turns every ESP in this tab and tracers on, or all off", function()
	local anyOn = tog("ESPTracers")

	if not anyOn then
		for _, cat in ipairs(ESP_CATEGORIES) do
			if not cat.tab and tog("ESP_" .. cat.key) then
				anyOn = true
				break
			end
		end
	end

	local target = not anyOn
	for _, cat in ipairs(ESP_CATEGORIES) do
		if not cat.tab then
			setToggle("ESP_" .. cat.key, target)
		end
	end
	setToggle("ESPTracers", target)

	notify(target and "All ESP enabled." or "All ESP disabled.")
end)

Button(ESPGroup, "Clear All ESP", "Disables every ESP category", function()
	for _, cat in ipairs(ESP_CATEGORIES) do
		setToggle("ESP_" .. cat.key, false)
	end
	setToggle("ESPTracers", false)
	notify("ESP cleared.")
end)

local Fov = {}

local function fovTarget()
	return opt("FieldOfView", 70)
end

CameraGroup:AddSlider("FieldOfView", {
	Text = "Field of view",
	Default = 70,
	Min = 20,
	Max = 120,
	Rounding = 0,
	Tooltip = "Locked here, whatever the game tries to change it to",
	Callback = function(value)
		local camera = Workspace.CurrentCamera
		if camera then
			camera.FieldOfView = value
		end
	end,
})

pcall(function()
	RunService:BindToRenderStep("SulfoxiumFov", Enum.RenderPriority.Last.Value, function()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end

		local target = fovTarget()
		if camera.FieldOfView ~= target then
			camera.FieldOfView = target
		end
	end)
end)

Master:Add(function()
	pcall(function()
		RunService:UnbindFromRenderStep("SulfoxiumFov")
	end)
end)

local function watchCamera()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end

	camera.FieldOfView = fovTarget()

	Master:Add(
		camera:GetPropertyChangedSignal("FieldOfView"):Connect(function()
			local target = fovTarget()
			if camera.FieldOfView ~= target then
				camera.FieldOfView = target
			end
		end),
		"fovWatch"
	)
end

watchCamera()
Master:Add(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera))

local CameraState = { defaultMin = 0.5, defaultMax = 128 }

do
	CameraState.defaultMin = LocalPlayer.CameraMinZoomDistance
	CameraState.defaultMax = LocalPlayer.CameraMaxZoomDistance
end

Toggle(CameraGroup, "UnlockZoom", {
	Text = "Unlock Camera Zoom",
	Default = false,
	Callback = function(state)
		if state then
			LocalPlayer.CameraMinZoomDistance = 0.5
			LocalPlayer.CameraMaxZoomDistance = 1000
		else
			LocalPlayer.CameraMinZoomDistance = CameraState.defaultMin
			LocalPlayer.CameraMaxZoomDistance = CameraState.defaultMax
		end
	end,
})

Toggle(CameraGroup, "ThirdPerson", {
	Text = "Force Third Person",
	Default = false,
	Tooltip = "Puts your camera mode and zoom back exactly as they were when you switched it on",
	Callback = function(state)
		if state then
			CameraState.savedMode = LocalPlayer.CameraMode
			CameraState.savedMin = LocalPlayer.CameraMinZoomDistance

			LocalPlayer.CameraMode = Enum.CameraMode.Classic
			LocalPlayer.CameraMinZoomDistance = 8

			Master:Add(
				RunService.Heartbeat:Connect(function()
					if not tog("ThirdPerson") then
						return
					end
					if LocalPlayer.CameraMode ~= Enum.CameraMode.Classic then
						LocalPlayer.CameraMode = Enum.CameraMode.Classic
					end
				end),
				"thirdPerson"
			)
		else
			Master:Remove("thirdPerson")

			if CameraState.savedMode then
				LocalPlayer.CameraMode = CameraState.savedMode
			end

			if not tog("UnlockZoom") then
				LocalPlayer.CameraMinZoomDistance = CameraState.savedMin or CameraState.defaultMin
			end

			CameraState.savedMode = nil
			CameraState.savedMin = nil
		end
	end,
})

local SpawnAlertGroup = Tabs.Visuals:AddRightGroupbox("Spawn Alerts")

do
	-- These spawn nested, the same way the ESP sweep finds them, so the watcher has
	-- to be DescendantAdded and not ChildAdded.
	local announced = setmetatable({}, { __mode = "k" })

	local function spawnAlert(tag, names, message)
		local connection = Workspace.DescendantAdded:Connect(function(inst)
			if not names[inst.Name] or announced[inst] then
				return
			end
			-- Same guard the ESP uses, so a Folder or Value sharing the name is ignored.
			if not inst:IsA("Model") and not inst:IsA("BasePart") then
				return
			end
			announced[inst] = true
			notify(message, 6)
		end)

		Master:Add(connection, tag)
	end

	-- Both names confirmed in game: the Mutant Worker's model is called plain
	-- "Mutant", which is the same name the Larry notifier watches for.
	local WORKER_HEAD = { WorkerHead = true }
	local MUTANT_WORKER = { Mutant = true }

	Toggle(SpawnAlertGroup, "MutantWorkerNotify", {
		Text = "Mutant Worker Spawn Notify",
		Default = false,
		Tooltip = "Pops a notification the moment a Mutant Worker appears",
		Callback = function(state)
			if state then
				spawnAlert("mutantWorkerNotify", MUTANT_WORKER, "Mutant Worker spawned!")
				notify("Mutant Worker alerts on.")
			else
				Master:Remove("mutantWorkerNotify")
				notify("Mutant Worker alerts off.")
			end
		end,
	})

	Toggle(SpawnAlertGroup, "WorkerHeadNotify", {
		Text = "Worker Head Spawn Notify",
		Default = false,
		Tooltip = "Pops a notification the moment a Worker Head appears",
		Callback = function(state)
			if state then
				spawnAlert("workerHeadNotify", WORKER_HEAD, "Worker Head spawned!")
				notify("Worker Head alerts on.")
			else
				Master:Remove("workerHeadNotify")
				notify("Worker Head alerts off.")
			end
		end,
	})
end

do
	local WorldGroup = Tabs.Visuals:AddRightGroupbox("World")

	Button(
		WorldGroup,
		"Remove Graves Monochrome",
		"Takes the Monochrome effect out of Lighting and keeps it out",
		function()
			local removed = 0

			for _, inst in ipairs(Lighting:GetDescendants()) do
				if inst.Name == "Monochrome" then
					if neutraliseEffect(inst) then
						removed += 1
					end
				end
			end

			Master:Add(
				Lighting.DescendantAdded:Connect(function(child)
					task.defer(function()
						if child.Parent and child.Name == "Monochrome" then
							neutraliseEffect(child)
						end
					end)
				end),
				"monochromeGuard"
			)

			notify(
				removed > 0 and ("Monochrome removed (%d)."):format(removed)
					or "No Monochrome right now — it will go as soon as it appears."
			)
		end,
		true
	)
end

local WAYPOINT_PATH = CONFIG.SETTINGS_FOLDER .. "/waypoints_" .. tostring(game.PlaceId) .. ".json"
local waypoints = {}
local waypointDropdown

local function waypointNames()
	local names = {}
	for name in pairs(waypoints) do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

local function refreshWaypointDropdown()
	if not waypointDropdown then
		return
	end
	local names = waypointNames()
	if #names == 0 then
		names = { "(none)" }
	end
	pcall(function()
		waypointDropdown:SetValues(names)
	end)
end

local function saveWaypoints()
	if not Exec.hasFiles then
		return false
	end
	Exec.ensureFolder(CONFIG.SETTINGS_FOLDER)
	local serialised = {}
	for name, cf in pairs(waypoints) do
		serialised[name] = { cf:GetComponents() }
	end
	local ok, encoded = pcall(function()
		return HttpService:JSONEncode(serialised)
	end)
	if not ok then
		return false
	end
	return Exec.write(WAYPOINT_PATH, encoded)
end

local function loadWaypoints()
	if not Exec.hasFiles then
		return
	end
	local contents = Exec.read(WAYPOINT_PATH)
	if not contents then
		return
	end
	local ok, decoded = pcall(function()
		return HttpService:JSONDecode(contents)
	end)
	if not ok or typeof(decoded) ~= "table" then
		return
	end
	for name, components in pairs(decoded) do
		if typeof(components) == "table" and #components == 12 then
			waypoints[name] = CFrame.new(table.unpack(components))
		end
	end
end

loadWaypoints()

WaypointGroup:AddInput("WaypointName", {
	Text = "Waypoint name",
	Default = "",
	Placeholder = "e.g. hiding spot",
})

waypointDropdown = WaypointGroup:AddDropdown("WaypointList", {
	Values = (function()
		local names = waypointNames()
		return #names > 0 and names or { "(none)" }
	end)(),
	Default = 1,
	Multi = false,
	Text = "Saved waypoints",
})

Button(WaypointGroup, "Save Current Position", "Stores your position under the name above", function()
	local name = opt("WaypointName", "")
	if name == nil or name == "" then
		return notify("Type a waypoint name first.")
	end
	local _, root = Char.require()
	waypoints[name] = root.CFrame
	refreshWaypointDropdown()
	notify(saveWaypoints() and ("Saved waypoint '%s'."):format(name) or ("Saved '%s' (session only)."):format(name))
end)

Button(WaypointGroup, "Teleport To Waypoint", "Go to the selected waypoint", function()
	local name = opt("WaypointList")
	local cf = name and waypoints[name]
	if not cf then
		return notify("No waypoint selected.")
	end
	pushPosition()
	pivotTo(cf)
	notify("Teleported to " .. name)
end)

Button(WaypointGroup, "< Return", "Go back to your previous position", function()
	if popPosition() then
		notify("Returned to previous position")
	else
		notify("No saved position to return to.")
	end
end)

Button(WaypointGroup, "Delete Waypoint", nil, function()
	local name = opt("WaypointList")
	if not name or not waypoints[name] then
		return notify("No waypoint selected.")
	end
	waypoints[name] = nil
	refreshWaypointDropdown()
	saveWaypoints()
	notify("Deleted " .. name)
end)

Button(WaypointGroup, "Clear All Waypoints", nil, function()
	waypoints = {}
	refreshWaypointDropdown()
	Exec.delete(WAYPOINT_PATH)
	notify("All waypoints cleared.")
end)

local playerDropdown

local function playerNames()
	local names = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LocalPlayer then
			table.insert(names, plr.Name)
		end
	end
	table.sort(names)
	if #names == 0 then
		names = { "(nobody)" }
	end
	return names
end

local function refreshPlayerDropdown()
	if not playerDropdown then
		return
	end
	pcall(function()
		playerDropdown:SetValues(playerNames())
	end)
end

playerDropdown = PlayerGroup:AddDropdown("PlayerList", {
	Values = playerNames(),
	Default = 1,
	Multi = false,
	Text = "Player",
})

Button(PlayerGroup, "Refresh List", nil, function()
	refreshPlayerDropdown()
	notify("Player list refreshed.")
end)

Button(PlayerGroup, "Teleport To Player", "Go to the selected player", function()
	local name = opt("PlayerList")
	local target = name and Players:FindFirstChild(name)
	local targetRoot = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
	if not targetRoot then
		return notify("That player has no character right now.")
	end
	pushPosition()
	pivotTo(targetRoot.CFrame * CFrame.new(0, 0, 4))
	notify("Teleported to " .. name)
end)

Button(PlayerGroup, "< Return", "Go back to your previous position", function()
	if popPosition() then
		notify("Returned to previous position")
	else
		notify("No saved position to return to.")
	end
end)

local spectateButton

spectateButton = ToggleButton(
	PlayerGroup,
	"Spectate Player",
	"Point the camera at the selected player — press again to return the camera",
	function()
		local name = opt("PlayerList")
		local target = name and Players:FindFirstChild(name)
		local hum = target and target.Character and target.Character:FindFirstChildOfClass("Humanoid")
		local camera = Workspace.CurrentCamera
		if not hum or not camera then
			notify("That player has no character right now.")
			return false
		end
		camera.CameraSubject = hum
		notify("Spectating " .. name .. " — press the button again to return.")
	end,
	function()
		local hum = Char.humanoid()
		local camera = Workspace.CurrentCamera
		if hum and camera then
			camera.CameraSubject = hum
		end
		notify("Camera returned.")
	end
)

Button(PlayerGroup, "Stop Spectating", nil, function()
	local hum = Char.humanoid()
	local camera = Workspace.CurrentCamera
	if hum and camera then
		camera.CameraSubject = hum
		notify("Camera returned.")
	end
	spectateButton:Set(false)
end)

Master:Add(Players.PlayerAdded:Connect(refreshPlayerDropdown))
Master:Add(Players.PlayerRemoving:Connect(function()
	task.defer(refreshPlayerDropdown)
end))

local serverLabel = ServerGroup:AddLabel("Players: --")

do
	local accumulator = 0
	Master:Add(RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < 2 then
			return
		end
		accumulator = 0
		setLabel(serverLabel, ("Players: %d / %d"):format(#Players:GetPlayers(), Players.MaxPlayers))
	end))
end

Button(ServerGroup, "Copy Job ID", nil, function()
	if Exec.clipboard(tostring(game.JobId)) then
		notify("Job ID copied.")
	else
		notify("Job ID: " .. tostring(game.JobId), 8)
	end
end)

Button(ServerGroup, "Copy Join Script", "Copies a TeleportToPlaceInstance snippet for this server", function()
	local snippet = ("game:GetService('TeleportService'):TeleportToPlaceInstance(%d, '%s', game:GetService('Players').LocalPlayer)"):format(
		game.PlaceId,
		tostring(game.JobId)
	)
	if Exec.clipboard(snippet) then
		notify("Join script copied.")
	else
		notify("Clipboard unsupported.")
	end
end)

Button(ServerGroup, "Rejoin", nil, function()
	notify("Rejoining...", 3)
	task.wait(0.5)
	TeleportService:Teleport(game.PlaceId, LocalPlayer)
end)

Button(ServerGroup, "Server Hop", "Finds another public server and joins it", function()
	notify("Looking for a server...", 4)
	local url = ("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId)
	local ok, body = pcall(function()
		return game:HttpGet(url)
	end)
	if not ok then
		return notify("Could not reach the Roblox server list.")
	end

	local decoded
	ok, decoded = pcall(function()
		return HttpService:JSONDecode(body)
	end)
	if not ok or typeof(decoded) ~= "table" or typeof(decoded.data) ~= "table" then
		return notify("Server list response was unreadable.")
	end

	local candidates = {}
	for _, server in ipairs(decoded.data) do
		if server.id ~= game.JobId and server.playing and server.maxPlayers and server.playing < server.maxPlayers then
			table.insert(candidates, server.id)
		end
	end

	if #candidates == 0 then
		return notify("No other servers with space right now.")
	end
	local pick = candidates[math.random(1, #candidates)]
	notify("Hopping...", 4)
	TeleportService:TeleportToPlaceInstance(game.PlaceId, pick, LocalPlayer)
end)

local threatLabel = WatchGroup:AddLabel("Nearest threat: --")

Toggle(WatchGroup, "ThreatWarning", {
	Text = "Proximity Warning",
	Default = false,
	Tooltip = "Notifies when a tracked threat gets close (needs matching ESP category on)",
})

WatchGroup:AddSlider("ThreatRange", {
	Text = "Warning range",
	Default = 40,
	Min = 10,
	Max = 200,
	Rounding = 0,
	Suffix = " studs",
})

do
	local accumulator, lastWarn = 0, 0
	Master:Add(RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < CONFIG.THREAT_INTERVAL then
			return
		end
		accumulator = 0

		if nearestThreat.name then
			setLabel(
				threatLabel,
				("Nearest threat: %s (%dm)"):format(nearestThreat.name, math.floor(nearestThreat.distance))
			)
			if tog("ThreatWarning") and nearestThreat.distance <= opt("ThreatRange", 40) then
				if tick() - lastWarn > 4 then
					lastWarn = tick()
					notify(("%s is %dm away!"):format(nearestThreat.name, math.floor(nearestThreat.distance)), 3)
				end
			end
		else
			setLabel(threatLabel, "Nearest threat: none tracked")
		end
	end))
end

local function flattenAtmosphere(inst)
	pcall(function()
		inst.Color = Color3.fromRGB(255, 255, 255)
		inst.Decay = Color3.fromRGB(255, 255, 255)
		inst.Density = 0
		inst.Offset = 0
	end)
end

local function clearLightingHaze()
	local removed = 0

	for _, inst in ipairs(Lighting:GetDescendants()) do
		if inst:IsA("Atmosphere") then
			flattenAtmosphere(inst)
		elseif inst.Name == "BloodSky" then
			if neutraliseEffect(inst) then
				removed += 1
			end
		end
	end

	return removed
end

local function applyFullBright()
	local removed = clearLightingHaze()

	local white = Color3.fromRGB(255, 255, 255)

	local function apply()
		Lighting.Ambient = white
		Lighting.OutdoorAmbient = white
		Lighting.ColorShift_Top = white
		Lighting.ColorShift_Bottom = white
		Lighting.Brightness = 0
		Lighting.GlobalShadows = false
		Lighting.ShadowSoftness = 0
		Lighting.FogStart = 1e6
		Lighting.FogEnd = 1e6
	end

	pcall(apply)
	pcall(function()
		Lighting.ExposureCompensation = 0
	end)
	pcall(function()
		Lighting.EnvironmentDiffuseScale = 1
	end)

	pcall(function()
		Lighting.ShadowColor = white
	end)

	pcall(function()
		RunService:BindToRenderStep("SulfoxiumFullBright", Enum.RenderPriority.Last.Value, function()
			pcall(apply)

			local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
			if atmosphere then
				flattenAtmosphere(atmosphere)
			end
		end)
	end)

	Master:Add(function()
		pcall(function()
			RunService:UnbindFromRenderStep("SulfoxiumFullBright")
		end)
	end, "fullBright")

	Master:Add(
		Lighting.DescendantAdded:Connect(function(child)
			task.defer(function()
				if not child.Parent then
					return
				end
				if child:IsA("Atmosphere") then
					flattenAtmosphere(child)
				elseif child.Name == "BloodSky" then
					neutraliseEffect(child)
				end
			end)
		end),
		"fullBrightGuard"
	)

	spawnSafe(function()
		while Master:Has("fullBright") do
			clearLightingHaze()
			task.wait(1)
		end
	end, "FullBright hold")

	for _, inst in ipairs(Workspace:GetDescendants()) do
		if inst:IsA("BasePart") then
			if inst.CastShadow then
				inst.CastShadow = false
			end
		elseif inst:IsA("Light") then
			if inst.Shadows then
				inst.Shadows = false
			end
		end
	end

	notify(("FullBright on — atmosphere flattened, %d BloodSky removed, shadows off."):format(removed), 5)
end

do
	local WOODPILE_CF = CFrame.new(-27.149, 8.7, -118.611)
	local FIREPLACE_CF = CFrame.new(-45.113, 7.84, -60.241)
	local GENERATOR_CF = CFrame.new(-76.039, 4.675, -133.78)

	local function woodPileDetector()
		local pile = Workspace:FindFirstChild("WoodPile")
		local detector = pile and pile:FindFirstChild("Detector")
		if not detector then
			return nil
		end
		detector.CanCollide = false
		return detector:FindFirstChildOfClass("ClickDetector")
	end

	local function grabAt(destination, trigger, label)
		local before = toolSnapshot()
		local held = nil

		local done = runAt(destination, function()
			interact(trigger)
		end, function()
			held = newToolSince(before)
			return held ~= nil
		end)

		if done then
			notify(("%s picked up."):format(label))
		else
			notify(("%s did not register a pickup — check you are close enough."):format(label), 5)
		end
		return done, held
	end

	Button(N1ActGroup, "Grab Wood", "Teleports to the pile and returns the instant the log is in hand", function()
		local click = woodPileDetector()
		if not click then
			return notify("Wood pile not found.")
		end
		pushPosition()
		grabAt(WOODPILE_CF, click, "Wood")
	end)

	Button(N1ActGroup, "Refill Fireplace", "Grabs wood, delivers it, returns the instant it is consumed", function()
		local click = woodPileDetector()
		if not click then
			return notify("Wood pile not found.")
		end

		local char, root = Char.require()
		local origin = root.CFrame
		local before = toolSnapshot()
		pushPosition()
		Collision.acquire("fireplace")

		local delivered = false
		local ok, err = pcall(function()
			char:PivotTo(WOODPILE_CF)
			zeroVelocity(root)

			local log
			local grabbed = actUntil(function()
				interact(click)
			end, function()
				log = newToolSince(before)
				return log ~= nil
			end)

			if not grabbed then
				return
			end

			char:PivotTo(FIREPLACE_CF)
			zeroVelocity(root)

			delivered = actUntil(function()
				local fireplace = Workspace:FindFirstChild("Fireplace")
				if fireplace then
					interact(fireplace)
				end
			end, function()
				return toolGone(log)
			end)
		end)

		char:PivotTo(origin)
		zeroVelocity(root)
		Collision.release("fireplace")

		if not ok then
			error(err, 0)
		end
		notify(delivered and "Fireplace refilled." or "Wood was not consumed — you may already be full.", 5)
	end)

	Button(N1ActGroup, "Grab JerryCan", "Returns the instant the can is in hand", function()
		local shack = Workspace:FindFirstChild("Shack")
		local can = shack and shack:FindFirstChild("JerryCan")
		local click = can and can:FindFirstChildOfClass("ClickDetector")
		if not click then
			return notify("JerryCan not found.")
		end
		pushPosition()
		grabAt(GENERATOR_CF, click, "JerryCan")
	end)

	Button(N1ActGroup, "Refill Generator", "Grabs the can, fuels the generator, returns on completion", function()
		local shack = Workspace:FindFirstChild("Shack")
		if not shack then
			return notify("Shack not found.")
		end
		local can = shack:FindFirstChild("JerryCan")
		local gen = shack:FindFirstChild("Generator")
		local canClick = can and can:FindFirstChildOfClass("ClickDetector")
		local genClick = gen and gen:FindFirstChildOfClass("ClickDetector")
		if not (canClick and genClick) then
			return notify("Generator or can not found.")
		end

		local before = toolSnapshot()
		pushPosition()

		local fuelled = false
		local stage = 1
		local fuel

		runAt(GENERATOR_CF, function()
			if stage == 1 then
				Exec.clickDetector(canClick)
				fuel = newToolSince(before)
				if fuel then
					stage = 2
				end
			else
				Exec.clickDetector(genClick)
			end
		end, function()
			if stage == 1 then
				return false
			end
			fuelled = toolGone(fuel)
			return fuelled
		end)

		notify(fuelled and "Generator refilled." or "Could not confirm the refill — try again closer.", 5)
	end)

	Toggle(N1ActGroup, "AutoFireplace", {
		Text = "Auto Fireplace",
		Default = false,
		Tooltip = "Keeps the fireplace topped up on a timer",
		Callback = function(state)
			if not state then
				return
			end
			spawnSafe(function()
				while tog("AutoFireplace") do
					local click = woodPileDetector()
					if click then
						local char, root = Char.require()
						local origin = root.CFrame
						local before = toolSnapshot()
						Collision.acquire("autoFire")
						pcall(function()
							char:PivotTo(WOODPILE_CF)
							zeroVelocity(root)

							local log
							local grabbed = actUntil(function()
								interact(click)
							end, function()
								log = newToolSince(before)
								return log ~= nil
							end, 3)

							if grabbed then
								char:PivotTo(FIREPLACE_CF)
								zeroVelocity(root)
								actUntil(function()
									local fireplace = Workspace:FindFirstChild("Fireplace")
									if fireplace then
										interact(fireplace)
									end
								end, function()
									return toolGone(log)
								end, 3)
							end
						end)
						char:PivotTo(origin)
						zeroVelocity(root)
						Collision.release("autoFire")
					end
					task.wait(opt("AutoFireplaceDelay", 45))
				end
			end, "Auto fireplace")
		end,
	})

	N1ActGroup:AddSlider("AutoFireplaceDelay", {
		Text = "Fireplace interval",
		Default = 45,
		Min = 10,
		Max = 180,
		Rounding = 0,
		Suffix = "s",
	})

	local upgradeFrameState

	ToggleButton(N1ActGroup, "Open Upgrade Frame", "Press again to close it again", function()
		local gui = LocalPlayer:FindFirstChild("PlayerGui")
		local dialogue = gui and gui:FindFirstChild("DialogueUI")
		local frame = dialogue and dialogue:FindFirstChild("UpgradeFrame")
		if not frame then
			notify("UpgradeFrame not found.")
			return false
		end
		upgradeFrameState = { inst = frame, visible = frame.Visible, position = frame.Position }
		frame.Visible = true
		frame.Position = UDim2.new(0.499, 0, 0.5, 0)
		notify("Upgrade frame opened.")
	end, function()
		local saved = upgradeFrameState
		upgradeFrameState = nil
		if saved and saved.inst.Parent then
			pcall(function()
				saved.inst.Visible = saved.visible
				saved.inst.Position = saved.position
			end)
		end
		notify("Upgrade frame closed.")
	end)

	local gamblerCupColors = {}

	ToggleButton(
		N1ActGroup,
		"Mark Gambler Cups",
		"Colours the cups so the shell game is readable — press again to restore their colours",
		function()
			local assets = ReplicatedStorage:FindFirstChild("Assets")
			local gambler = (assets and assets:FindFirstChild("Gambler")) or Workspace:FindFirstChild("Gambler")
			local cups = gambler and gambler:FindFirstChild("Cups")
			if not cups then
				notify("Gambler cups not found.")
				return false
			end

			local one, three = cups:FindFirstChild("1"), cups:FindFirstChild("3")
			if one then
				table.insert(gamblerCupColors, { inst = one, color = one.BrickColor })
				one.BrickColor = BrickColor.new("Really red")
			end
			if three then
				table.insert(gamblerCupColors, { inst = three, color = three.BrickColor })
				three.BrickColor = BrickColor.new("Lime green")
			end
			notify("Cups marked.")
		end,
		function()
			for _, entry in ipairs(gamblerCupColors) do
				if entry.inst.Parent then
					pcall(function()
						entry.inst.BrickColor = entry.color
					end)
				end
			end
			gamblerCupColors = {}
			notify("Cup colours restored.")
		end
	)

	local cameraRoutineBusy = false
	local CAMERA_TARGETS = {
		{ cf = CFrame.new(-51.5, 18, -89), lookBack = false },
		{ cf = CFrame.new(-14.75, 18, -120), lookBack = true },
		{ cf = CFrame.new(-18.75, 18, 27), lookBack = false },
	}

	Button(N1ActGroup, "Fix All Cameras", "Visits each camera and clicks it", function()
		if cameraRoutineBusy then
			return notify("Camera routine already running.")
		end
		if not Exec.hasMouse then
			notify("Warning: mousemoverel unsupported — cursor lock skipped.", 5)
		end

		cameraRoutineBusy = true
		local routine = Janitor.new()
		Collision.acquire("cameraRoutine")

		local ok, err = pcall(function()
			local _, root = Char.require()
			local hum = Char.humanoid()
			local origin = root.CFrame
			local camera = Workspace.CurrentCamera

			if Exec.hasMouse then
				routine:Add(RunService.RenderStepped:Connect(function()
					local viewport = camera.ViewportSize
					local mouse = UserInputService:GetMouseLocation()
					Exec.mouseMoveRel((viewport.X / 2) - mouse.X, (viewport.Y / 2) - 125 - mouse.Y)
				end))
			end

			if hum then
				hum.PlatformStand = true
			end

			local function frameCamera(position, lookBack)
				local offset = lookBack and Vector3.new(0, 3, 10) or Vector3.new(0, 3, -10)
				camera.CFrame = CFrame.lookAt(position + offset, position + Vector3.new(0, 2, 0))
			end

			local function glideTo(targetCF)
				local start = root.Position
				local finish = targetCF.Position
				local duration = math.clamp((finish - start).Magnitude / 290, 0.05, 0.5)
				local elapsed = 0

				while elapsed < duration do
					elapsed += RunService.RenderStepped:Wait()
					local alpha = math.clamp(elapsed / duration, 0, 1)
					root.CFrame = CFrame.new(start:Lerp(finish, alpha))
					zeroVelocity(root)
					frameCamera(root.Position, false)
				end

				root.CFrame = targetCF
				zeroVelocity(root)
			end

			for _, target in ipairs(CAMERA_TARGETS) do
				glideTo(target.cf)

				local timer = 0
				while timer < 0.08 do
					timer += RunService.RenderStepped:Wait()
					root.CFrame = target.cf
					zeroVelocity(root)
					frameCamera(root.Position, target.lookBack)

					local mouse = UserInputService:GetMouseLocation()
					VirtualInputManager:SendMouseButtonEvent(mouse.X, mouse.Y, 0, true, game, 0)
					task.wait(0.005)
					VirtualInputManager:SendMouseButtonEvent(mouse.X, mouse.Y, 0, false, game, 0)
					task.wait(0.01)
				end

				if target.lookBack then
					frameCamera(root.Position, false)
				end
			end

			if hum then
				hum.PlatformStand = false
			end
			root.CFrame = origin
			zeroVelocity(root)
		end)

		routine:Clean()
		Collision.release("cameraRoutine")

		local hum = Char.humanoid()
		if hum then
			hum.PlatformStand = false
		end

		cameraRoutineBusy = false
		if not ok then
			error(err, 0)
		end
		notify("All cameras fixed.")
	end)

	Button(N1ActGroup, "FullBright", "Lifts the whole map out of the dark and turns shadows off", function()
		applyFullBright()
	end, true)
end

do
	local grantedTablet

	ToggleButton(N2ActGroup, "Give Tablet", "Press again to take the tablet back off you", function()
		local items = ReplicatedStorage:FindFirstChild("Items")
		local tablet = items and items:FindFirstChild("Tablet")
		if not tablet then
			notify("Tablet asset not found.")
			return false
		end
		local char = Char.require()
		grantedTablet = tablet:Clone()
		grantedTablet.Parent = char
		notify("Tablet granted.")
	end, function()
		if grantedTablet then
			pcall(function()
				grantedTablet:Destroy()
			end)
		end
		grantedTablet = nil
		notify("Tablet removed.")
	end)

	Button(N2ActGroup, "Refill Power", "Collects the power cell and loads the generator", function()
		local cell = Workspace:FindFirstChild("PowerCell")
		local gen = Workspace:FindFirstChild("Generator")
		local cellClick = cell and cell:FindFirstChildWhichIsA("ClickDetector", true)
		local genClick = gen and gen:FindFirstChildWhichIsA("ClickDetector", true)
		if not (cellClick and genClick) then
			return notify("Power cell or generator not found.")
		end

		local char, root = Char.require()
		local origin = root.CFrame
		local before = toolSnapshot()
		pushPosition()
		Collision.acquire("power")

		local loaded = false
		local ok, err = pcall(function()
			char:PivotTo(CFrame.new(-318.60, 82.4, 97.89))
			zeroVelocity(root)

			local cellTool
			local collected = actUntil(function()
				Exec.clickDetector(cellClick)
			end, function()
				cellTool = newToolSince(before)
				return cellTool ~= nil or not cellClick.Parent
			end, 3)

			if not collected then
				return
			end

			char:PivotTo(CFrame.new(-271.36, 82.4, 112.97))
			zeroVelocity(root)

			loaded = actUntil(function()
				Exec.clickDetector(genClick)
			end, function()
				if cellTool then
					return toolGone(cellTool)
				end
				return not genClick.Parent
			end, 3)
		end)

		char:PivotTo(origin)
		zeroVelocity(root)
		Collision.release("power")

		if not ok then
			error(err, 0)
		end
		notify(loaded and "Power refilled." or "Could not confirm the refill.", 5)
	end)

	local lookAtRemote

	ToggleButton(
		N2ActGroup,
		"Disable Stalker Gaze Damage",
		"Detaches the LookAt remote — press again to put it back",
		function()
			local folder = remotes()
			local lookAt = folder and folder:FindFirstChild("LookAt")
			if not lookAt then
				notify("LookAt remote not found (already removed?).")
				return false
			end
			lookAtRemote = { inst = lookAt, parent = lookAt.Parent }
			lookAt.Parent = nil
			notify("Immune to Stalker gaze damage.")
		end,
		function()
			local saved = lookAtRemote
			lookAtRemote = nil
			if saved and saved.parent and saved.parent.Parent then
				pcall(function()
					saved.inst.Parent = saved.parent
				end)
			end
			notify("LookAt remote restored.")
		end
	)

	local ventHitboxes = {}

	ToggleButton(
		N2ActGroup,
		"Anti Vent-Pest",
		"Detaches vent grab hitboxes — press again to put them back",
		function()
			local grids = Workspace:FindFirstChild("Grids")
			if not grids then
				notify("Grids folder not found.")
				return false
			end
			local removed = 0
			for _, grid in ipairs(grids:GetChildren()) do
				for _, child in ipairs(grid:GetDescendants()) do
					if child:IsA("BasePart") and child.Name == "Hitbox" then
						table.insert(ventHitboxes, { inst = child, parent = child.Parent })
						child.Parent = nil
						removed += 1
					end
				end
			end
			notify(("Removed %d vent hitbox(es)."):format(removed))
		end,
		function()
			local restored = 0
			for _, entry in ipairs(ventHitboxes) do
				if entry.parent and entry.parent.Parent then
					if pcall(function()
						entry.inst.Parent = entry.parent
					end) then
						restored += 1
					end
				end
			end
			ventHitboxes = {}
			notify(("Restored %d vent hitbox(es)."):format(restored))
		end
	)

	Button(N2ActGroup, "Revive", nil, function()
		if fireRemote("LoadCharacter") then
			notify("Revive requested.")
		end
	end)

	Button(N2ActGroup, "Escape Snatch", nil, function()
		if fireRemote("EscapeSnatch") then
			notify("Escaped the snatch!")
		end
	end)

	Toggle(N2ActGroup, "AutoEscapeSnatch", {
		Text = "Auto Escape Snatch",
		Default = false,
		Tooltip = "Spams EscapeSnatch whenever you stop being able to move",
		Callback = function(state)
			if not state then
				return
			end
			spawnSafe(function()
				while tog("AutoEscapeSnatch") do
					local hum = Char.humanoid()
					if hum and (hum.PlatformStand or hum.WalkSpeed == 0) then
						fireRemote("EscapeSnatch")
						task.wait(0.2)
					end
					task.wait(0.3)
				end
			end, "Auto escape")
		end,
	})

	Button(N2ActGroup, "FullBright", "Lifts the whole map out of the dark and turns shadows off", function()
		applyFullBright()
	end, true)
end

local BUNKER_FUEL_NAMES = { JerryCan = true, Gasoline = true, Fuel = true }
local BUNKER_GEN_NAMES = { Generator = true, Gen = true }
local BUNKER_VENT_NAMES = { Ventilation = true, Vent = true, Debris = true }

local FUEL_REMOTE_NAMES = { "Refuel", "FillGenerator", "UseFuel", "AddFuel", "FuelGenerator" }

local function fireGenerators(generators, fuelTool)
	local fired = false

	for _, gen in ipairs(generators) do
		if interact(gen) then
			fired = true
		end
	end

	if fuelTool and fuelTool.Parent then
		pcall(function()
			fuelTool:Activate()
		end)
		fired = true
	end

	local folder = remotes()
	if folder then
		for _, name in ipairs(FUEL_REMOTE_NAMES) do
			local remote = folder:FindFirstChild(name)
			if remote and remote:IsA("RemoteEvent") then
				pcall(function()
					remote:FireServer()
				end)
				fired = true
			end
		end
	end

	return fired
end

local function isCarried(inst)
	if inst:FindFirstAncestorOfClass("Backpack") then
		return true
	end
	local model = inst:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return true
		end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return false
end

local function fuelInInventory()
	local containers = { Char.get(), LocalPlayer:FindFirstChildOfClass("Backpack") }
	for _, container in ipairs(containers) do
		if container then
			for _, item in ipairs(container:GetChildren()) do
				if item:IsA("Tool") and BUNKER_FUEL_NAMES[item.Name] then
					return item
				end
			end
		end
	end
	return nil
end

local usedCans = setmetatable({}, { __mode = "k" })

local function canCandidates()
	local root = Char.root()
	local origin = root and root.Position or Vector3.zero
	local list = {}

	for _, inst in ipairs(Workspace:GetDescendants()) do
		if BUNKER_FUEL_NAMES[inst.Name] and not usedCans[inst] and not isCarried(inst) then
			local part = mainPartOf(inst)
			if part then
				table.insert(list, {
					inst = inst,
					part = part,
					distance = (part.Position - origin).Magnitude,
				})
			end
		end
	end

	return list
end

local function pickCan()
	local list = canCandidates()

	if #list == 0 then
		usedCans = setmetatable({}, { __mode = "k" })
		list = canCandidates()
	end
	if #list == 0 then
		return nil
	end

	table.sort(list, function(a, b)
		return a.distance < b.distance
	end)
	return list[1]
end

local function findNamedGenerator()
	local direct = Workspace:FindFirstChild("Generator")
	if direct then
		return direct
	end
	for _, inst in ipairs(Workspace:GetDescendants()) do
		if inst.Name == "Generator" and (inst:IsA("Model") or inst:IsA("BasePart")) then
			return inst
		end
	end
	return nil
end

local function generatorSpotCF(gen)
	local part = mainPartOf(gen)
	if not part then
		return nil, nil
	end

	local spot = Vector3.new(-32, 13, -150)
	local target = part.Position

	if (target - spot).Magnitude < 0.1 then
		return CFrame.new(spot), part
	end
	return CFrame.lookAt(spot, Vector3.new(target.X, spot.Y, target.Z)), part
end

local refillBusy = false

local function refillGeneratorRoutine()
	if refillBusy then
		return false, "Refill already running."
	end

	local character, root = Char.require()
	local generator = findNamedGenerator()
	if not generator then
		return false, "No object named 'Generator' found in Workspace."
	end

	local generatorCF, generatorPart = generatorSpotCF(generator)
	if not generatorCF then
		return false, ("Found %s but it contains no BasePart to stand on."):format(generator:GetFullName())
	end

	local origin = root.CFrame
	local timeout = CONFIG.REFILL_TIMEOUT

	refillBusy = true
	Collision.acquire("refill")

	local stage, detail = "start", nil

	local tried = 0

	local ok, err = pcall(function()
		local fuel = fuelInInventory()

		while not fuel and tried < CONFIG.REFILL_CAN_ATTEMPTS do
			local candidate = pickCan()
			if not candidate then
				stage = "nocan"
				return
			end

			tried += 1
			usedCans[candidate.inst] = true

			local canPosition = candidate.part.Position
			local before = toolSnapshot()

			character:PivotTo(CFrame.new(canPosition))
			zeroVelocity(root)

			actUntil(function()
				local part = candidate.part
				local livePosition = (part and part.Parent) and part.Position or canPosition
				root.CFrame = CFrame.new(livePosition)
				zeroVelocity(root)
				interact(candidate.inst)
			end, function()
				fuel = fuelInInventory() or newToolSince(before)
				return fuel ~= nil
			end, timeout)
		end

		if not fuel then
			stage = "nopickup"
			return
		end

		local humanoid = Char.humanoid()
		if humanoid and fuel and fuel.Parent ~= character then
			pcall(function()
				humanoid:EquipTool(fuel)
			end)
			waitUntil(function()
				return fuel.Parent == character
			end, 1)
		end

		character:PivotTo(generatorCF)
		zeroVelocity(root)

		local emptied = actUntil(function()
			root.CFrame = generatorCF
			zeroVelocity(root)
			fireGenerators({ generator }, fuelInInventory())
		end, function()
			return fuelInInventory() == nil
		end, timeout)

		stage = emptied and "done" or "notconsumed"
		detail = ("%s at %d, %d, %d"):format(
			generator:GetFullName(),
			generatorPart.Position.X,
			generatorPart.Position.Y,
			generatorPart.Position.Z
		)
	end)

	if root.Parent then
		pcall(pivotTo, origin, 0.3)
	end
	Collision.release("refill")
	refillBusy = false

	if not ok then
		error(err, 0)
	end

	if stage == "done" then
		local left = #canCandidates()
		return true, ("Generator refilled — %d can%s left in the map."):format(left, left == 1 and "" or "s")
	elseif stage == "nocan" then
		return false, "No JerryCan left in the map that I have not already taken."
	elseif stage == "nopickup" then
		return false,
			("Visited %d can spot(s), none gave a pickup — they were probably already looted."):format(tried)
	elseif stage == "notconsumed" then
		return false, ("Reached %s but the can was never consumed."):format(detail or "the generator")
	end
	return false, "Refill did not complete."
end

do
	local statusLabel = BunkerActGroup:AddLabel("Generator: checking...")

	local FUEL_WORDS = { "fuel", "power", "charge", "energy", "gas" }
	local STATE_WORDS = { "on", "running", "active", "enabled", "started" }

	local function matchesAny(lower, words)
		for _, word in ipairs(words) do
			if lower:find(word, 1, true) then
				return true
			end
		end
		return false
	end

	local cached, nextSearch, accumulator = nil, 0, 0

	local function generator()
		if cached and cached.Parent then
			return cached
		end
		if os.clock() < nextSearch then
			return nil
		end
		nextSearch = os.clock() + 5
		cached = findNamedGenerator()
		return cached
	end

	local function readStatus(gen)
		local fuel, fuelMax, running

		local function consider(name, value)
			local lower = name:lower()
			if typeof(value) == "number" then
				if lower:find("max", 1, true) and matchesAny(lower, FUEL_WORDS) then
					fuelMax = fuelMax or value
				elseif not fuel and matchesAny(lower, FUEL_WORDS) then
					fuel = value
				end
			elseif typeof(value) == "boolean" and running == nil and matchesAny(lower, STATE_WORDS) then
				running = value
			end
		end

		for name, value in pairs(gen:GetAttributes()) do
			consider(name, value)
		end
		for _, child in ipairs(gen:GetDescendants()) do
			if child:IsA("ValueBase") then
				consider(child.Name, child.Value)
			end
		end

		return fuel, fuelMax, running
	end

	local function readLabelText(gen)
		local fallback

		for _, child in ipairs(gen:GetDescendants()) do
			if (child:IsA("TextLabel") or child:IsA("TextButton")) and child.Text:find("%d") then
				local text = child.Text
				local lower = text:lower()

				local isDistance = lower:find("away", 1, true)
					or lower:find("stud", 1, true)
					or lower:match("^%s*%d+%s*m%s*$")

				if not isDistance then
					if lower:find("fuel", 1, true) or text:find("/") or text:find("%%") then
						return text
					end
					fallback = fallback or text
				end
			end
		end

		return fallback
	end

	local dumped = false

	local function dumpSources(gen)
		if dumped then
			return
		end
		dumped = true

		warn("[Sulfoxium Hub] no fuel value found on " .. gen:GetFullName() .. ". It holds:")
		for name, value in pairs(gen:GetAttributes()) do
			warn(("    attribute %s = %s (%s)"):format(name, tostring(value), typeof(value)))
		end
		for _, child in ipairs(gen:GetDescendants()) do
			if child:IsA("ValueBase") then
				warn(("    %s %s = %s"):format(child.ClassName, child.Name, tostring(child.Value)))
			elseif child:IsA("TextLabel") or child:IsA("TextButton") then
				warn(("    %s %s text = %s"):format(child.ClassName, child.Name, tostring(child.Text)))
			end
		end
	end

	local function statusText()
		local gen = generator()
		if not gen then
			return "Generator: not found"
		end

		local fuel, fuelMax, running = readStatus(gen)

		local reading
		if fuel then
			local maximum = fuelMax
			if not maximum or maximum <= 0 then
				maximum = math.max(100, fuel)
			end

			reading = ("%d/%d fuel"):format(math.floor(fuel + 0.5), math.floor(maximum + 0.5))
		else
			reading = readLabelText(gen)
			if not reading then
				dumpSources(gen)
				return "Generator: found, but no fuel value to read"
			end
		end

		if running ~= nil then
			reading = reading .. (running and "  |  running" or "  |  off")
		end

		return "Generator: " .. reading
	end

	Master:Add(RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < 0.1 then
			return
		end
		accumulator = 0
		setLabel(statusLabel, statusText())
	end))
end

Button(
	BunkerActGroup,
	"Refill Generator",
	"TP to a can, grab it, TP to the Generator, refill, return when the can is gone",
	function()
		pushPosition()
		local ok, message = refillGeneratorRoutine()
		notify(message, ok and 4 or 6)
	end
)

local function findVents()
	local vents = {}
	for _, inst in ipairs(Workspace:GetDescendants()) do
		if BUNKER_VENT_NAMES[inst.Name] then
			table.insert(vents, inst)
		end
	end
	return vents
end

Button(BunkerActGroup, "Remove BunkerRat", "Fires the KillPlayer remote", function()
	if fireRemote("KillPlayer") then
		notify("BunkerRat removed.")
	end
end)

Button(BunkerActGroup, "FullBright", "Lifts the whole map out of the dark and turns shadows off", function()
	applyFullBright()
end, true)

Button(BunkerActGroup, "Fix Ventilation", "Teleports to the vent and snaps back the frame it is fixed", function()
	local vents = findVents()
	if #vents == 0 then
		return notify("No ventilation object found — nothing to fix.")
	end

	local triggers = {}
	for _, vent in ipairs(vents) do
		for _, trigger in ipairs(collectTriggers(vent)) do
			table.insert(triggers, trigger)
		end
	end

	if #triggers == 0 then
		return notify("Vent found but it has no prompt or click detector to fire.")
	end

	local startingLive = triggersLive(triggers)
	if startingLive == 0 then
		return notify("Ventilation is already fixed.")
	end

	pushPosition()

	local fixed, attempts = runAt(BUNKER_SPOTS[3].cf, function()
		for _, trigger in ipairs(triggers) do
			interact(trigger)
		end
	end, function()
		for _, vent in ipairs(vents) do
			if vent.Parent then
				return triggersLive(triggers) == 0
			end
		end
		return true
	end, opt("VentTimeout", 6))

	if not fixed then
		notify(
			("Vent still has %d live trigger(s) after %ds — returned anyway."):format(
				triggersLive(triggers),
				opt("VentTimeout", 6)
			),
			6
		)
	end
end)

BunkerActGroup:AddSlider("VentTimeout", {
	Text = "Vent give-up time",
	Default = 6,
	Min = 1,
	Max = 20,
	Rounding = 0,
	Suffix = "s",
})

do
	local TPGroup = Tabs.Night3:AddLeftGroupbox("Teleports")
	local ActGroup = Tabs.Night3:AddRightGroupbox("Actions")

	buildTeleports(TPGroup, NIGHT3_SPOTS)

	local AMMO_PILES = { LeftAmmoPile = true, RightAmmoPile = true }
	local EXCLUDED_ROOTS = { Cabins = true }

	local function underExcludedRoot(inst)
		local parent = inst.Parent
		while parent and parent ~= Workspace do
			if EXCLUDED_ROOTS[parent.Name] then
				return true
			end
			parent = parent.Parent
		end
		return false
	end

	local function isVisible(inst)
		if inst:IsA("BasePart") then
			return inst.Transparency < 1
		end
		for _, part in ipairs(inst:GetDescendants()) do
			if part:IsA("BasePart") and part.Transparency < 1 then
				return true
			end
		end
		return false
	end

	local function ammoSpots()
		local piles, found = 0, {}
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if AMMO_PILES[inst.Name] then
				piles += 1
				for _, child in ipairs(inst:GetDescendants()) do
					if child.Name == "Shells" and not isCarried(child) then
						local pos = worldPosition(child)
						if pos then
							table.insert(found, { pos = pos, inst = child, owner = inst, path = child:GetFullName() })
						end
					end
				end
			end
		end
		return found, piles
	end

	local function canSpots()
		local found = {}
		for _, inst in ipairs(Workspace:GetDescendants()) do
			if inst.Name == "JerryCan" and not isCarried(inst) and not underExcludedRoot(inst) then
				local pos = worldPosition(inst)
				if pos and isVisible(inst) then
					table.insert(found, { pos = pos, inst = inst, path = inst:GetFullName() })
				end
			end
		end
		return found
	end

	local function collect(spot, timeout)
		local char, root = Char.require()
		local before = toolSnapshot()

		warn("[Sulfoxium Hub] collecting: " .. spot.path)

		local triggers = collectTriggers(spot.inst)
		if spot.owner then
			for _, trigger in ipairs(collectTriggers(spot.owner)) do
				table.insert(triggers, trigger)
			end
		end

		warn(("[Sulfoxium Hub] %d trigger(s) on it"):format(#triggers))

		char:PivotTo(CFrame.new(spot.pos + Vector3.new(0, 3, 0)))
		zeroVelocity(root)

		return (
			actUntil(function()
				for _, trigger in ipairs(triggers) do
					interact(trigger)
				end
				if spot.inst and spot.inst.Parent then
					interact(spot.inst)
				end
				if spot.owner and spot.owner.Parent then
					interact(spot.owner)
				end
			end, function()
				return (spot.inst and not spot.inst:IsDescendantOf(Workspace)) or newToolSince(before) ~= nil
			end, timeout or 5)
		)
	end

	Button(ActGroup, "TP To Random Ammo", "Picks a random 'Shells' out of LeftAmmoPile / RightAmmoPile", function()
		local found, piles = ammoSpots()

		if piles == 0 then
			return notify("No LeftAmmoPile or RightAmmoPile in this map.", 6)
		end
		if #found == 0 then
			return notify(("Found %d ammo pile(s) but no Shells in them right now."):format(piles), 6)
		end

		local _, root = Char.require()
		local origin = root.CFrame

		pushPosition()

		collect(found[math.random(1, #found)], 0.35)
		pivotTo(origin, 0.15)
	end)

	Button(ActGroup, "TP To Nearest JerryCan", "Collects every can that has spawned, then brings you back", function()
		local _, root = Char.require()
		local origin = root.CFrame

		if #canSpots() == 0 then
			return notify("No JerryCan has spawned right now.", 5)
		end

		pushPosition()

		local collected = 0
		for _ = 1, 12 do
			local found = canSpots()
			if #found == 0 then
				break
			end

			local here = Char.root()
			if not here then
				break
			end

			local nearest, nearestDistance
			for _, spot in ipairs(found) do
				local distance = (spot.pos - here.Position).Magnitude
				if not nearestDistance or distance < nearestDistance then
					nearest, nearestDistance = spot, distance
				end
			end

			if not collect(nearest) then
				break
			end
			collected += 1
		end

		pivotTo(origin, 0.4)

		notify(
			collected > 0
					and ("Collected %d JerryCan%s — none left to reach. Back where you were."):format(
						collected,
						collected == 1 and "" or "s"
					)
				or "Could not confirm any can pickup. Back where you were.",
			collected > 0 and 4 or 6
		)
	end)

	local SAFE_SPOT = Vector3.new(194.70, 38.70, -215.17)

	Button(ActGroup, "FullBright", "Lifts the whole map out of the dark and turns shadows off", function()
		applyFullBright()
	end, true)

	Button(ActGroup, "Teleport To Safe Spot", "Teleports you to 194.70, 38.70, -215.17", function()
		local _, root = Char.require()

		pushPosition()

		pivotTo(CFrame.new(SAFE_SPOT) * root.CFrame.Rotation, 0.75)

		notify("Teleported to the safe spot. '< Return' brings you back.")
	end)

	local function findDepthEffect()
		for _, inst in ipairs(Lighting:GetDescendants()) do
			if inst:IsA("DepthOfFieldEffect") or inst.Name:lower():find("depth", 1, true) then
				return inst
			end
		end
		return nil
	end

	local depthState

	local function isShotgunBlur(inst)
		return inst.Name == "ShotGunBlur" or inst.Name == "ShotgunBlur"
	end

	ToggleButton(
		ActGroup,
		"No Blur",
		"Holds DepthOfField at 0 and clears the shotgun blur — press again to undo",
		function()
			local effect = findDepthEffect()
			if not effect then
				notify("No DepthOfField effect found in Lighting.", 5)
				return false
			end

			depthState = { inst = effect, far = effect.FarIntensity }
			effect.FarIntensity = 0

			Master:Add(
				RunService.Heartbeat:Connect(function()
					if effect.Parent and effect.FarIntensity ~= 0 then
						effect.FarIntensity = 0
					end
				end),
				"noBlur"
			)

			for _, inst in ipairs(Lighting:GetDescendants()) do
				if isShotgunBlur(inst) then
					neutraliseEffect(inst)
				end
			end

			Master:Add(
				Lighting.DescendantAdded:Connect(function(child)
					task.defer(function()
						if child.Parent and isShotgunBlur(child) then
							neutraliseEffect(child)
						end
					end)
				end),
				"noBlurShotgun"
			)

			warn(
				("[Sulfoxium Hub] holding %s FarIntensity at 0 (was %.3f)"):format(effect:GetFullName(), depthState.far)
			)
			notify("Blur off — FarIntensity held at 0, shotgun blur cleared.")
		end,
		function()
			Master:Remove("noBlur")
			Master:Remove("noBlurShotgun")
			if depthState and depthState.inst.Parent then
				pcall(function()
					depthState.inst.FarIntensity = depthState.far
				end)
			end
			depthState = nil
			notify("FarIntensity restored.")
		end
	)

	for _, cat in ipairs(ESP_CATEGORIES) do
		if cat.tab == "Night3" then
			buildEspToggle(ActGroup, cat)
		end
	end
end

do
	local ThemeGroup = Tabs.Themes:AddLeftGroupbox("Theme")

	ThemeGroup:AddDropdown("ThemeName", {
		Values = UI.themes,
		Default = 1,
		Multi = false,
		Text = "Theme",
		Callback = function(name)
			if UI.setTheme(name) then
				notify(("Theme set to %s."):format(name))
			end
		end,
	})

	for _, name in ipairs(UI.themes) do
		Button(ThemeGroup, name, ("Switch to the %s theme"):format(name), function()
			if UI.setTheme(name) then
				notify(("Theme set to %s."):format(name))
			end
		end)
	end

	ThemeGroup:AddLabel("The theme applies straight away and covers everything already drawn.")
end

do
	local ConfigGroup = Tabs.Configs:AddLeftGroupbox("Configs")

	local FOLDER = CONFIG.SETTINGS_FOLDER .. "/configs"
	local INDEX = FOLDER .. "/index.json"

	local SKIP = {
		WaypointName = true,
		WaypointList = true,
		PlayerList = true,
		N3SpotName = true,
		N3SpotList = true,
		ConfigName = true,
		ConfigList = true,
	}

	local names, listDropdown, status = {}, nil, nil

	local function say(text)
		if status then
			status:SetText(text)
		end
		notify(text)
	end

	local function path(name)
		return ("%s/%s.json"):format(FOLDER, name)
	end

	local function encode(value) 
		if typeof(value) == "Color3" then
			return {
				__color = {
					math.floor(value.R * 255 + 0.5),
					math.floor(value.G * 255 + 0.5),
					math.floor(value.B * 255 + 0.5),
				},
			}
		end
		return value
	end

	local function decode(value)
		if typeof(value) == "table" and value.__color then
			return Color3.fromRGB(value.__color[1], value.__color[2], value.__color[3])
		end
		return value
	end

	local function refresh()
		if not listDropdown then
			return
		end
		pcall(function()
			listDropdown:SetValues(#names > 0 and names or { "(none)" })
		end)
	end

	local function saveIndex()
		table.sort(names)
		local ok, encoded = pcall(function()
			return HttpService:JSONEncode(names)
		end)
		if ok then
			Exec.write(INDEX, encoded)
		end
		refresh()
	end

	local function loadIndex()
		names = {}
		local contents = Exec.read(INDEX)
		if contents then
			local ok, decoded = pcall(function()
				return HttpService:JSONDecode(contents)
			end)
			if ok and typeof(decoded) == "table" then
				for _, name in ipairs(decoded) do
					if Exec.read(path(name)) then
						table.insert(names, name)
					end
				end
			end
		end
		refresh()
	end

	ConfigGroup:AddInput("ConfigName", {
		Text = "Name",
		Default = "",
		Placeholder = "type a name, then Save",
	})

	listDropdown = ConfigGroup:AddDropdown("ConfigList", {
		Values = { "(none)" },
		Default = 1,
		Multi = false,
		Text = "Load which",
	})

	Button(ConfigGroup, "Save", "Saves everything currently on, under the name above", function()
		if not Exec.hasFiles then
			return say("This executor has no file access, so configs cannot be saved.")
		end

		local name = opt("ConfigName", "")
		if name == nil or name == "" then
			return say("Type a name first.")
		end

		local data = { toggles = {}, options = {}, buttons = {} }

		for id, entry in pairs(Toggles) do
			if not SKIP[id] then
				data.toggles[id] = entry.Value == true
			end
		end
		for id, entry in pairs(Options) do
			if not SKIP[id] and entry.Value ~= nil then
				data.options[id] = encode(entry.Value)
			end
		end

		for _, handle in ipairs(ToggleButtons.list) do
			data.buttons[handle.text] = handle.state == true
		end

		data.binds = {}
		for id, key in pairs(BINDS) do
			data.binds[id] = key
		end

		data.sticky = {}
		for label, entry in pairs(StickyButtons) do
			data.sticky[label] = entry.pressed == true
		end

		local ok, encoded = pcall(function()
			return HttpService:JSONEncode(data)
		end)
		if not ok then
			return say("Could not encode this config.")
		end

		Exec.ensureFolder(CONFIG.SETTINGS_FOLDER)
		Exec.ensureFolder(FOLDER)
		if not Exec.write(path(name), encoded) then
			return say("Could not write the config file.")
		end

		local known = false
		for _, existing in ipairs(names) do
			if existing == name then
				known = true
				break
			end
		end
		if not known then
			table.insert(names, name)
		end
		saveIndex()

		say(("Saved '%s'."):format(name))
	end)

	Button(ConfigGroup, "Load", "Puts the whole setup back", function()
		local name = opt("ConfigList")
		if not name or name == "(none)" then
			return say("Pick a config first.")
		end

		local contents = Exec.read(path(name))
		if not contents then
			return say(("'%s' is missing."):format(name))
		end

		local ok, data = pcall(function()
			return HttpService:JSONDecode(contents)
		end)
		if not ok or typeof(data) ~= "table" then
			return say("That config file could not be read.")
		end

		local applied = 0

		for id, value in pairs(data.options or {}) do
			local entry = not SKIP[id] and Options[id]
			if entry and entry.SetValue then
				if pcall(function()
					entry:SetValue(decode(value))
				end) then
					applied += 1
				end
			end
		end

		for id, value in pairs(data.toggles or {}) do
			local entry = not SKIP[id] and Toggles[id]
			if entry and entry.SetValue then
				if pcall(function()
					entry:SetValue(value == true)
				end) then
					applied += 1
				end
			end
		end

		for _, handle in ipairs(ToggleButtons.list) do
			local wanted = (data.buttons or {})[handle.text]
			if wanted ~= nil and handle.state ~= (wanted == true) then
				if pcall(function()
					handle:SetActive(wanted == true)
				end) then
					applied += 1
				end
			end
		end

		for label, wanted in pairs(data.sticky or {}) do
			local entry = StickyButtons[label]
			if wanted == true and entry and not entry.pressed then
				entry.pressed = true
				if pcall(entry.run) then
					applied += 1
				end
			end
		end

		if data.binds then
			pcall(function()
				UI.applyBinds(data.binds)
			end)
		end

		say(("Loaded '%s' — %d setting(s) applied."):format(name, applied))
	end)

	Button(ConfigGroup, "Delete", "Removes the selected config", function()
		local name = opt("ConfigList")
		if not name or name == "(none)" then
			return say("Pick a config first.")
		end

		Exec.delete(path(name))
		for index, existing in ipairs(names) do
			if existing == name then
				table.remove(names, index)
				break
			end
		end
		saveIndex()

		say(("Deleted '%s'."):format(name))
	end)

	status = ConfigGroup:AddLabel("Type a name and press Save. Configs cover every toggle, slider, button and keybind.")

	loadIndex()
end

local SoundGroup = Tabs.Settings:AddLeftGroupbox("Notification Sound")

do
	local sound
	local resolvedFrom, resolvedId

	local function resolve(wanted)
		if wanted == resolvedFrom then
			return resolvedId
		end
		resolvedFrom = wanted

		if wanted:match("^%d+$") then
			resolvedId = "rbxassetid://" .. wanted
		elseif wanted:match("^rbxassetid://") or wanted:match("^rbxasset://") then
			resolvedId = wanted
		else
			resolvedId = Exec.customAsset(wanted)
		end

		return resolvedId
	end

	function playNotifySound()
		if not tog("NotifySound") then
			return
		end

		local id = resolve(opt("NotifySoundFile", "notify.mp3"))
		if not id then
			return
		end

		if not sound or not sound.Parent then
			sound = Instance.new("Sound")
			sound.Name = "SulfoxiumNotify"
			sound.Parent = SoundService
			Master:Add(sound, "notifySound")
		end

		sound.SoundId = id
		sound.Volume = opt("NotifyVolume", 1)
		pcall(function()
			sound:Play()
		end)
	end

	Toggle(SoundGroup, "NotifySound", {
		Text = "Play a sound on notifications",
		Default = true,
	})

	SoundGroup:AddInput("NotifySoundFile", {
		Text = "Sound",
		Default = "17208361335",
		Placeholder = "Roblox asset id, or a file name",
	})

	SoundGroup:AddSlider("NotifyVolume", {
		Text = "Volume",
		Default = 1,
		Min = 0,
		Max = 1,
		Rounding = 2,
	})

	SoundGroup:AddLabel(
		Exec.hasCustomAsset
				and "Any Roblox asset id works. A file in your executor's workspace folder works too — type its name."
			or "Any Roblox asset id works. This executor cannot play files off disk, so a file name will not."
	)
end

local MenuGroup = Tabs.Settings:AddLeftGroupbox("Menu")
local PanicGroup = Tabs.Settings:AddRightGroupbox("Panic")

MenuGroup:AddLabel("Use the Show Sulfoxium button at the top of the screen")

local panicked = false

local function panic(reason)
	if panicked then
		return
	end

	if not uiReady then
		warn("[Sulfoxium Hub] ignored an unload during startup: " .. tostring(reason))
		return
	end

	panicked = true

	eachToggle(function(_, toggle)
		if toggle.Value == true then
			pcall(function()
				toggle:SetValue(false)
			end)
		end
	end)

	pcall(revertToggleButtons)

	Collision.releaseAll()

	local char = Char.get()
	if char then
		local hum = Char.humanoid()
		if hum then
			hum.WalkSpeed = baseWalkSpeed
			hum.JumpPower = baseJumpPower
			hum.PlatformStand = false
		end
		char:SetAttribute("SprintSpeed", CONFIG.DEFAULT_SPRINT_SPEED)
	end

	local camera = Workspace.CurrentCamera
	if camera then
		local hum = Char.humanoid()
		if hum then
			camera.CameraSubject = hum
		end
	end
	LocalPlayer.CameraMinZoomDistance = CameraState.defaultMin
	LocalPlayer.CameraMaxZoomDistance = CameraState.defaultMax

	ESP.running = false
	for inst in pairs(ESP.active) do
		removeEspEntry(inst)
	end

	for drawing in pairs(ESP_TRACERS) do
		pcall(function()
			drawing.Visible = false
		end)
		if not pcall(function()
			drawing:Remove()
		end) then
			pcall(function()
				drawing:Destroy()
			end)
		end
		ESP_TRACERS[drawing] = nil
	end

	for prop, value in pairs(ORIGINAL.lighting) do
		pcall(function()
			Lighting[prop] = value
		end)
	end
	if ORIGINAL.fov and camera then
		pcall(function()
			camera.FieldOfView = ORIGINAL.fov
		end)
	end

	Master:Clean()

	for _, container in ipairs({ hiddenUI, CoreGui }) do
		for _, obj in ipairs(container:GetChildren()) do
			if
				obj.Name == "RMx_ESP"
				or obj.Name == "RMx_ESPLabel"
				or obj.Name == "RMx_ESPLabels"
				or obj.Name == "Sulfoxium Hub"
				or obj.Name == "TheBunkerHelper"
			then
				pcall(function()
					obj:Destroy()
				end)
			end
		end
	end

    for _, obj in ipairs(Workspace:GetDescendants()) do
        if obj:IsA("Highlight")
            and (obj.Name == "RMx_ESP" or obj.Name == "ESPHighlight" or obj.Name == "AbomHighlight")
        then
            pcall(function()
                obj:Destroy()
            end)
        end
    end

	pcall(function()
		UI.destroy()
	end)

	Toggles, Options = nil, nil

	warn("[Sulfoxium Hub] Unloaded (" .. tostring(reason) .. ") — run it again whenever")
end

Button(MenuGroup, "Unload", "Reverts everything and closes the menu", function()
	panic("unload button")
end)

Button(PanicGroup, "PANIC — Unload Everything", "Reverts all changes and closes the menu", function()
	panic("panic button")
end)

Button(PanicGroup, "Soft Reset", "Turns every toggle and toggled button off but keeps the menu open", function()
	local keep = { AutoReapply = true, AntiAFK = true }
	eachToggle(function(name, toggle)
		if toggle.Value == true and not keep[name] then
			pcall(function()
				toggle:SetValue(false)
			end)
		end
	end)
	pcall(revertToggleButtons)
	Collision.releaseAll()
	notify("All features reset.")
end)

PanicGroup:AddLabel("Panic bind: End")

KEYBINDS.End = function()
	panic("panic keybind")
end

refreshWaypointDropdown()
refreshPlayerDropdown()

do
	local contents = Exec.read(BIND_FILE)
	if contents then
		local ok, saved = pcall(function()
			return HttpService:JSONDecode(contents)
		end)
		if ok and typeof(saved) == "table" then
			pcall(function()
				UI.applyBinds(saved)
			end)
		end
	end
end

uiReady = true

notify(("Sulfoxium Hub loaded — %s"):format(SUPPORTED_PLACES[game.PlaceId]), 8)

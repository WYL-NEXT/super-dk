-- Ties everything together: events, options and the update loop.

SuperDK = SuperDK or {}
local UH = SuperDK

BINDING_HEADER_SUPERDK = "Super DK"
BINDING_NAME_SUPERDK_MODE = "Switch auto / single target / AoE"

local UPDATE_EVERY = 0.1 -- seconds

local DEFAULTS = {
	mode = "auto",    -- auto, single, aoe
	cds = "boss",     -- boss, always, off: when to suggest the long cooldowns
	frenzy = true,    -- unholy: keep Ghoul Frenzy up
	dnd = false,      -- unholy: Death and Decay on a single target
	army = true,      -- Army of the Dead, before the pull and in the fight
	locked = true,
	scale = 1,
	point = "CENTER", relativePoint = "CENTER", x = 0, y = -140,
}

local options
local keysChanged = true
local pullAt -- when the pull is, while /sdk pull counts down

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66cc33Super DK:|r " .. text)
end

-- Update loop ---------------------------------------------------------------

local MODE_LABELS = { auto = "Auto", single = "Single", aoe = "AoE" }
local SPEC_LABELS = { unholy = "Unholy", frost = "Frost" }

local function canPlay()
	return UH.State.spec and not UnitIsDeadOrGhost("player") and not UnitHasVehicleUI("player")
end

local function shouldShow()
	return canPlay() and UnitCanAttack("player", "target") and not UnitIsDeadOrGhost("target")
end

-- The icons do not count the global cooldown, they show it with a sweep. The end
-- of a channelled spell is counted.
local function notCounted(state)
	return UH.State.ChannelLeft() > 0 and 0 or state.gcd
end

local function showPull(left)
	local state = UH.State.Read(options, UH.enemies)
	local list = {}
	for i, step in ipairs(UH.Engine.Pull(state, {
		left = left, busy = UH.State.ChannelLeft(), army = options.army, potion = UH.State.HasPotion(),
	})) do
		list[i] = { icon = UH.State.icons[step.key], key = UH.Keys.Get(UH.State.names[step.key]), wait = step.wait - notCounted(state) }
	end
	UH.Display.Show(list, "Pull in " .. math.ceil(left), UH.State.GlobalCooldown())
end

local function update()
	if keysChanged then
		keysChanged = false
		UH.Keys.Refresh()
	end
	if pullAt and (GetTime() >= pullAt or UnitAffectingCombat("player")) then pullAt = nil end
	if pullAt and canPlay() then return showPull(pullAt - GetTime()) end
	if not shouldShow() then
		if options.locked then
			UH.Display.Hide()
		else
			UH.Display.Show({
				{ icon = UH.State.icons.ScourgeStrike, wait = 0 },
				{ icon = UH.State.icons.DeathCoil, wait = 0 },
			}, "Drag me, then /sdk lock", 0, 0)
		end
		return
	end

	local state = UH.State.Read(options, UH.enemies)
	local list = {}
	for i, step in ipairs(UH.Engine.Queue(state, 2)) do
		local name = UH.State.names[step.key]
		list[i] = {
			icon = UH.State.icons[step.key],
			key = UH.Keys.Get(name),
			wait = step.wait - notCounted(state),
			outOfRange = IsSpellInRange(name, "target") == 0,
		}
	end
	local label = SPEC_LABELS[state.spec] .. " - " .. MODE_LABELS[options.mode]
	if options.mode == "auto" and state.aoe then label = label .. ": AoE (" .. state.enemies .. ")" end
	UH.Display.Show(list, label, UH.State.GlobalCooldown())
end

-- Options -------------------------------------------------------------------

local NEXT_MODE = { auto = "single", single = "aoe", aoe = "auto" }

local function setMode(mode)
	options.mode = mode
	say("target mode is now " .. MODE_LABELS[mode] .. ".")
end

function UH.CycleMode()
	if options then setMode(NEXT_MODE[options.mode]) end
end

local function onOff(value) return value and "on" or "off" end

local commands = {}
function commands.auto() setMode("auto") end
function commands.single() setMode("single") end
function commands.aoe() setMode("aoe") end
function commands.cds(value)
	if value ~= "boss" and value ~= "always" and value ~= "off" then
		return say("use /sdk cds boss, /sdk cds always or /sdk cds off.")
	end
	options.cds = value
	say("long cooldowns: " .. value .. ".")
end
function commands.frenzy()
	options.frenzy = not options.frenzy
	say("Ghoul Frenzy is " .. onOff(options.frenzy) .. ".")
end
function commands.dnd()
	options.dnd = not options.dnd
	say("Death and Decay on a single target is " .. onOff(options.dnd) .. ".")
end
function commands.army()
	options.army = not options.army
	say("Army of the Dead is " .. onOff(options.army) .. ".")
end
function commands.pull(value)
	if value == "stop" or value == "0" or (value == "" and pullAt) then
		pullAt = nil
		return say("countdown stopped.")
	end
	local seconds = tonumber(value == "" and 10 or value)
	if not seconds or seconds < 3 or seconds > 60 then
		return say("use a number from 3 to 60, like /sdk pull 10, or /sdk pull stop.")
	end
	if not UH.State.spec then return say("the countdown is for Unholy and Frost.") end
	if UnitAffectingCombat("player") then return say("you are already fighting.") end
	pullAt = GetTime() + seconds
	say("pull in " .. seconds .. " seconds.")
end
function commands.lock()
	options.locked = true
	UH.Display.ApplyOptions(options)
	say("locked.")
end
function commands.unlock()
	options.locked = false
	UH.Display.ApplyOptions(options)
	say("unlocked: drag the icons, then type /sdk lock.")
end
function commands.scale(value)
	local scale = tonumber(value)
	if not scale or scale < 0.5 or scale > 3 then return say("use a number from 0.5 to 3, like /sdk scale 1.2.") end
	options.scale = scale
	UH.Display.ApplyOptions(options)
end
function commands.reset()
	for _, key in ipairs({ "point", "relativePoint", "x", "y", "scale" }) do options[key] = DEFAULTS[key] end
	UH.Display.ApplyOptions(options)
	say("position and size are back to default.")
end

local function help()
	say("commands")
	for _, line in ipairs({
		"/sdk auto, single or aoe - target mode (now " .. options.mode .. ")",
		"/sdk cds boss, always or off - long cooldowns like Gargoyle (now " .. options.cds .. ")",
		"/sdk frenzy - unholy: Ghoul Frenzy on or off (now " .. onOff(options.frenzy) .. ")",
		"/sdk dnd - unholy: Death and Decay on a single target (now " .. onOff(options.dnd) .. ")",
		"/sdk pull 10 - what to press before the pull, /sdk pull stop ends it",
		"/sdk army - Army of the Dead, in that countdown and in the fight (now " .. onOff(options.army) .. ")",
		"/sdk unlock, lock, scale 1.2, reset - position and size",
	}) do DEFAULT_CHAT_FRAME:AddMessage("  " .. line) end
end

-- Start-up and events -------------------------------------------------------

local function start(driver)
	SuperDKDB = SuperDKDB or {}
	options = SuperDKDB
	for key, value in pairs(DEFAULTS) do
		if options[key] == nil then options[key] = value end
	end

	UH.enemies = UH.Enemies.New(UnitGUID("player"))
	UH.State.Refresh()
	UH.Display.Create(options)

	SLASH_SUPERDK1 = "/sdk"
	SLASH_SUPERDK2 = "/superdk"
	SLASH_SUPERDK3 = "/udk" -- from when the addon was called Unholy Helper
	SlashCmdList.SUPERDK = function(message)
		local command, value = message:lower():match("^%s*(%S*)%s*(.-)%s*$")
		local run = commands[command] or help
		run(value)
	end

	for _, event in ipairs({
		"COMBAT_LOG_EVENT_UNFILTERED", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD",
		"SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
		"GLYPH_ADDED", "GLYPH_REMOVED", "GLYPH_UPDATED",
		"ACTIONBAR_SLOT_CHANGED", "UPDATE_BINDINGS",
	}) do driver:RegisterEvent(event) end

	local elapsed = 0
	driver:SetScript("OnUpdate", function(_, seconds)
		elapsed = elapsed + seconds
		if elapsed >= UPDATE_EVERY then
			elapsed = 0
			update()
		end
	end)
end

local driver = CreateFrame("Frame")
driver:RegisterEvent("PLAYER_LOGIN")
driver:SetScript("OnEvent", function(self, event, ...)
	if event == "COMBAT_LOG_EVENT_UNFILTERED" then
		local _, what, source, _, sourceFlags, dest, _, destFlags, spellId = ...
		UH.enemies:OnEvent(GetTime(), what, source, sourceFlags, dest, destFlags, spellId)
	elseif event == "PLAYER_LOGIN" then
		local _, class = UnitClass("player")
		if class == "DEATHKNIGHT" then start(self) end
	elseif event == "PLAYER_REGEN_ENABLED" then
		UH.enemies:Reset()
	elseif event == "ACTIONBAR_SLOT_CHANGED" or event == "UPDATE_BINDINGS" then
		keysChanged = true
	else -- entering the world, spells, talents or glyphs changed
		if event == "PLAYER_ENTERING_WORLD" then UH.enemies:Reset() end
		UH.State.Refresh()
		keysChanged = true
	end
end)

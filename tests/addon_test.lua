-- The whole addon, loaded in .toc order into a small imitation of the 3.3.5
-- client. Widgets only have methods that Blizzard's own 3.3.5 interface code
-- uses, so calling anything newer fails here instead of in the game.

local FRIEND, FOE = 0x511, 0xa48
local NAMES = {
	[45477] = "Icy Touch", [49921] = "Plague Strike", [49930] = "Blood Strike",
	[55271] = "Scourge Strike", [49895] = "Death Coil", [49938] = "Death and Decay",
	[49941] = "Blood Boil", [50842] = "Pestilence", [49206] = "Summon Gargoyle",
	[63560] = "Ghoul Frenzy", [49222] = "Bone Shield", [47568] = "Empower Rune Weapon",
	[57623] = "Horn of Winter", [45529] = "Blood Tap", [46584] = "Raise Dead",
	[55078] = "Blood Plague", [55095] = "Frost Fever", [66803] = "Desolation",
	[56835] = "Reaping", [52143] = "Master of Ghouls", [48265] = "Unholy Presence",
	[58646] = "Strength of Earth",
	[51425] = "Obliterate", [55268] = "Frost Strike", [51411] = "Howling Blast",
	[51271] = "Unbreakable Armor", [51124] = "Killing Machine", [59052] = "Freezing Fog",
	[54637] = "Blood of the North", [49036] = "Epidemic",
	[42650] = "Army of the Dead",
	[63334] = "Glyph of Disease", [58647] = "Glyph of Frost Strike", [60200] = "Glyph of Raise Dead",
}
local function icon(name) return "Icons\\" .. name end

local world, frames

local WIDGET = {}
for method in ([[SetWidth SetHeight SetPoint ClearAllPoints SetAllPoints SetTexture SetTexCoord
	SetVertexColor SetText SetTextColor SetFontObject SetScale SetMovable EnableMouse RegisterForDrag
	StartMoving StopMovingOrSizing SetFrameStrata SetFrameLevel GetFrameLevel SetCooldown SetAlpha
	SetDesaturated SetJustifyH]]):gmatch("%S+") do
	WIDGET[method] = function(self, ...) self["_" .. method] = { ... } end
end
function WIDGET:Show() self.shown = true end
function WIDGET:Hide() self.shown = false end
function WIDGET:IsShown() return self.shown end
function WIDGET:SetScript(name, fn) self.scripts[name] = fn end
function WIDGET:RegisterEvent(event) self.events[event] = true end
function WIDGET:UnregisterEvent(event) self.events[event] = nil end
function WIDGET:GetPoint() return "CENTER", nil, "CENTER", unpack(world.dragTo or { 0, 0 }) end
local function widget(name, parent)
	local w = { shown = true, scripts = {}, events = {}, name = name, parent = parent }
	setmetatable(w, { __index = function(_, key)
		if WIDGET[key] then return WIDGET[key] end
		if type(key) == "string" and key:match("^[A-Z]") then error("not in 3.3.5: " .. key, 2) end
	end })
	return w
end
function WIDGET:CreateTexture() return widget(nil, self) end
function WIDGET:CreateFontString() return widget(nil, self) end

local function visible(w)
	while w do
		if not w.shown then return false end
		w = w.parent
	end
	return true
end

local function installClient()
	function CreateFrame(_, name, parent)
		local f = widget(name, parent)
		frames[#frames + 1] = f
		if name then _G[name] = f end
		return f
	end
	UIParent = widget("UIParent")
	SlashCmdList = {}
	DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) world.chat[#world.chat + 1] = text end }
	function GetTime() return world.now end
	function UnitClass() return "x", world.class end
	function UnitGUID(unit) return world.guid[unit] end
	function UnitExists(unit) return world.guid[unit] and 1 or nil end
	function UnitCanAttack(_, unit) return world.guid[unit] and world.hostile and 1 or nil end
	function UnitIsDeadOrGhost(unit) return world.dead[unit] end
	function UnitHasVehicleUI() return world.vehicle end
	function UnitAffectingCombat() return world.combat and 1 or nil end
	function UnitClassification() return world.classification end
	function UnitLevel() return world.level end
	function UnitHealth(unit) return world.health[unit] or 100 end
	function UnitHealthMax() return 100 end
	function UnitPower(_, kind) assert(kind == 6, "runic power is type 6"); return world.rp end
	function UnitPowerMax(_, kind) assert(kind == 6, "runic power is type 6"); return 100 end
	function UnitAura(unit, i, filter)
		local a = (world.auras[unit .. " " .. filter] or {})[i]
		if a then return a.name, "", icon(a.name), 0, nil, a.duration or 0, a.expires or 0, a.by end
	end
	function GetSpellInfo(spell)
		if type(spell) == "string" then
			if world.unlearned[spell] then return nil end
			return spell, "", icon(spell)
		end
		local name = NAMES[spell]
		if name then return name, "", icon(name) end
	end
	function GetSpellCooldown(name)
		assert(type(name) == "string", "3.3.5 takes a spell name here")
		local cd = world.cooldowns[name]
		if cd then return cd[1], cd[2], 1 end
		return 0, 0, 1
	end
	function IsSpellInRange(name) return world.range[name] end
	function GetRuneType(i) return world.runeType[i] end
	function GetRuneCooldown(i)
		local start = world.runeStart[i]
		if start then return start, 10, false end
		return 0, 0, true
	end
	function GetNumTalentTabs() return 3 end
	function GetNumTalents(tab) return tab == 3 and #world.talents or 0 end
	function GetTalentInfo(_, i) return world.talents[i][1], "", 1, 1, world.talents[i][2], 5 end
	function GetGlyphSocketInfo(i)
		local spell = world.glyphs[i]
		return spell and 1 or nil, 1, spell, spell and "icon" or nil
	end
	function GetItemCount(item) return world.items[item] or 0 end
	function GetItemIcon(item) return "Icons\\item " .. item end
	function GetItemCooldown(item)
		local cd = world.itemCooldowns[item]
		if cd then return cd[1], cd[2], 1 end
		return 0, 0, 1
	end
	function UnitChannelInfo()
		local c = world.channel -- milliseconds
		if c then return c[1], "", c[1], icon(c[1]), c[2] * 1000, c[3] * 1000, nil end
	end
	function GetActionInfo(slot) local a = world.actions[slot]; if a then return unpack(a) end end
	function GetMacroSpell(id) return world.macros[id] end
	function GetBindingKey(command) return world.bindings[command] end
	function GetBindingText(key) return key and (key:gsub("SHIFT%-", "s-")) or "" end
end

local function newWorld()
	frames = {}
	world = {
		now = 1000, class = "DEATHKNIGHT", combat = true, hostile = true,
		guid = { player = "me", pet = "ghoul", target = "boss", targettarget = "tank" },
		dead = {}, health = {}, classification = "worldboss", level = -1, rp = 0,
		auras = {
			["player HELPFUL"] = { { name = "Bone Shield" }, { name = "Horn of Winter" } },
			["pet HELPFUL"] = { { name = "Ghoul Frenzy", expires = 1025 } },
		},
		cooldowns = {}, itemCooldowns = {}, range = {}, chat = {}, glyphs = {}, items = { [37201] = 5 },
		unlearned = { ["Frost Strike"] = true, ["Howling Blast"] = true, ["Unbreakable Armor"] = true },
		runeType = { 1, 1, 2, 2, 3, 3 }, runeStart = {},
		talents = { { "Desolation", 5 }, { "Reaping", 3 }, { "Master of Ghouls", 1 } },
		actions = {}, macros = {}, bindings = {},
	}
end

local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

local function tick()
	world.now = world.now + 0.2
	for _, f in ipairs(frames) do
		if f.scripts.OnUpdate and visible(f) then f.scripts.OnUpdate(f, 0.2) end
	end
end

-- Loads the addon like the client does and logs in.
local function login(setup, saved)
	newWorld()
	if setup then setup() end
	SuperDK, SuperDKDB = nil, saved
	installClient()
	for line in io.lines(ADDON_DIR .. "/SuperDK.toc") do
		line = line:gsub("%s+$", "")
		if line ~= "" and line:sub(1, 1) ~= "#" then assert(loadfile(ADDON_DIR .. "/" .. line))() end
	end
	fire("ADDON_LOADED", "SuperDK")
	fire("PLAYER_LOGIN")
	fire("PLAYER_ENTERING_WORLD")
	tick()
end

local function shownIcon(i)
	local b = SuperDK.Display.buttons[i]
	return b and visible(b) and b.icon._SetTexture[1] or nil
end
local function text(fontString) return visible(fontString) and fontString._SetText and fontString._SetText[1] or "" end
local function diseases(left, by)
	world.auras["target HARMFUL"] = {
		{ name = "Frost Fever", expires = world.now + left, by = by or "player" },
		{ name = "Blood Plague", expires = world.now + left, by = by or "player" },
	}
end
local function allUp()
	diseases(18)
	table.insert(world.auras["player HELPFUL"], { name = "Desolation", expires = world.now + 18 })
end
local function read() return SuperDK.State.Read(SuperDKDB, SuperDK.enemies) end

-- What the player sees --------------------------------------------------------

test("boss without diseases: Icy Touch now, Plague Strike next", function()
	login()
	eq(shownIcon(1), icon("Icy Touch"))
	eq(shownIcon(2), icon("Plague Strike"))
end)

test("the suggestion follows the fight", function()
	login(allUp)
	eq(shownIcon(1), icon("Scourge Strike"))
	world.rp = 60
	tick()
	eq(shownIcon(1), icon("Summon Gargoyle"))
end)

test("nothing is shown without a living enemy target", function()
	login()
	world.guid.target = nil; tick(); eq(shownIcon(1), nil)
	world.guid.target = "boss"; tick(); eq(shownIcon(1), icon("Icy Touch"))
	world.dead.target = 1; tick(); eq(shownIcon(1), nil)
	world.dead.target = nil; world.hostile = false; tick(); eq(shownIcon(1), nil)
	world.hostile = true; world.vehicle = 1; tick(); eq(shownIcon(1), nil)
end)

test("nothing is shown for other classes", function()
	login(function() world.class = "MAGE" end)
	eq(shownIcon(1), nil)
end)

test("nothing is shown in a spec without Scourge Strike, until it is learned", function()
	login(function() world.unlearned["Scourge Strike"] = true end)
	eq(shownIcon(1), nil)
	world.unlearned["Scourge Strike"] = nil
	fire("SPELLS_CHANGED"); tick()
	eq(shownIcon(1), icon("Icy Touch"))
end)

test("out of range spells turn red", function()
	login(function() world.range = { ["Icy Touch"] = 0, ["Plague Strike"] = 0 } end)
	local r, g = unpack(SuperDK.Display.buttons[1].icon._SetVertexColor)
	eq(r > 0.8 and g < 0.5, true)
	world.range = { ["Icy Touch"] = 1, ["Plague Strike"] = 1 }
	tick()
	r, g = unpack(SuperDK.Display.buttons[1].icon._SetVertexColor)
	eq(r == 1 and g == 1, true)
end)

test("waiting for runes shows the seconds left", function()
	login(function()
		allUp()
		for i = 1, 6 do world.runeStart[i] = 994.2 end
		world.cooldowns = {
			["Blood Tap"] = { 990, 60 }, ["Horn of Winter"] = { 995, 20 },
			["Empower Rune Weapon"] = { 900, 300 },
		}
	end)
	eq(shownIcon(1), icon("Scourge Strike"))
	eq(text(SuperDK.Display.buttons[1].timer), "4.0")
end)

test("the keybind is on the icon", function()
	login(function()
		world.actions[3] = { "spell", 12, "spell", 45477 }
		world.bindings.ACTIONBUTTON3 = "3"
		world.actions[61] = { "macro", 7 }
		world.macros[7] = "Plague Strike"
		world.bindings.MULTIACTIONBAR1BUTTON1 = "SHIFT-Q"
	end)
	eq(text(SuperDK.Display.buttons[1].key), "3")
	eq(text(SuperDK.Display.buttons[2].key), "s-Q")
end)

test("moving a spell on the bars updates the keybind", function()
	login(function()
		world.actions[3] = { "spell", 12, "spell", 45477 }
		world.bindings.ACTIONBUTTON3, world.bindings.ACTIONBUTTON5 = "3", "5"
	end)
	world.actions[5], world.actions[3] = world.actions[3], nil
	fire("ACTIONBAR_SLOT_CHANGED", 5); tick()
	eq(text(SuperDK.Display.buttons[1].key), "5")
end)

test("Bartender bar keybinds are found too", function()
	login(function()
		world.actions[75] = { "spell", 12, "spell", 45477 }
		world.bindings["CLICK BT4Button75:LeftButton"] = "F"
	end)
	eq(text(SuperDK.Display.buttons[1].key), "F")
end)

-- Reading the fight -----------------------------------------------------------

test("only my own diseases count", function()
	login(function() diseases(18, "party1") end)
	eq(shownIcon(1), icon("Icy Touch"))
	diseases(10)
	near(read().bp, 10)
	near(read().ff, 10)
end)

test("time to die is read from the target's health", function()
	login(function() world.health.target = 50 end)
	eq(read().dying, math.huge)
	for _ = 1, 30 do world.health.target = world.health.target - 1; tick() end -- 5 a second
	near(read().dying, 4)
	allUp(); diseases(1); tick()
	eq(shownIcon(1), icon("Scourge Strike"))
end)

test("runes: time left and death runes", function()
	login(function() world.runeStart[2] = 995; world.runeType[1] = 4 end)
	local runes = read().runes
	near(runes[2].ready, 995 + 10 - world.now)
	eq(runes[1].type, 4)
	eq(runes[1].base, 1)
	eq(runes[3].ready, 0)
end)

test("a rune cooldown reported on a spell is not the spell's own cooldown", function()
	login(function()
		world.cooldowns["Death and Decay"] = { 998, 10 }
		world.cooldowns["Death Coil"] = { 1000, 1.5 }
	end)
	near(read().cooldowns.DeathAndDecay, 0)
	near(read().cooldowns.DeathCoil, 0)
	near(read().gcd, 1000 + 1.5 - world.now)
	world.cooldowns["Death and Decay"] = { 998, 30 }
	near(read().cooldowns.DeathAndDecay, 998 + 30 - world.now)
end)

test("Ghoul Frenzy is read from the ghoul", function()
	login()
	near(read().frenzy, 1025 - world.now)
	world.guid.pet = nil
	eq(read().pet, false)
end)

test("a shaman's totem is as good as Horn of Winter before the pull", function()
	login(function() world.auras["player HELPFUL"] = { { name = "Strength of Earth" } } end)
	eq(read().strengthBuff, true)
	eq(read().boneShield, false)
end)

test("changing talents is noticed", function()
	login()
	eq(read().hasDesolation, true)
	world.talents = { { "Desolation", 0 } }
	fire("PLAYER_TALENT_UPDATE")
	eq(read().hasDesolation, false)
end)

-- Frost -----------------------------------------------------------------------

local function respecToFrost()
	world.unlearned = { ["Scourge Strike"] = true, ["Ghoul Frenzy"] = true, ["Bone Shield"] = true, ["Summon Gargoyle"] = true }
	world.talents = { { "Blood of the North", 3 } }
	world.guid.pet = nil
end
-- Everything up, with the extra buttons on cooldown.
local function frostFight()
	respecToFrost()
	allUp()
	world.cooldowns = { ["Unbreakable Armor"] = { 990, 60 }, ["Blood Tap"] = { 990, 60 }, ["Raise Dead"] = { 900, 180 } }
end
local function buff(name, seconds)
	table.insert(world.auras["player HELPFUL"], { name = name, expires = world.now + seconds })
end

test("a frost death knight gets the frost rotation", function()
	login(frostFight)
	eq(shownIcon(1), icon("Obliterate"))
	eq(text(SuperDK.Display.label), "Frost - Auto")
end)

test("switching dual spec switches the rotation", function()
	login(allUp)
	eq(shownIcon(1), icon("Scourge Strike"))
	eq(text(SuperDK.Display.label), "Unholy - Auto")
	frostFight()
	fire("ACTIVE_TALENT_GROUP_CHANGED"); tick()
	eq(shownIcon(1), icon("Obliterate"))
end)

test("Glyph of Disease is detected, also when it is changed later", function()
	login(function() frostFight(); diseases(2) end)
	eq(shownIcon(1), icon("Icy Touch"))
	world.glyphs[4] = 63334
	fire("GLYPH_ADDED", 4); tick()
	eq(shownIcon(1), icon("Pestilence"))
	world.glyphs[4] = nil
	fire("GLYPH_REMOVED", 4); tick()
	eq(shownIcon(1), icon("Icy Touch"))
end)

test("Glyph of Frost Strike makes it cost 32", function()
	login(frostFight)
	eq(read().frostStrikeCost, 40)
	world.glyphs[1] = 58647
	fire("GLYPH_UPDATED", 1)
	eq(read().frostStrikeCost, 32)
end)

test("Killing Machine and Rime procs", function()
	login(function()
		frostFight()
		world.rp = 60
		world.cooldowns["Empower Rune Weapon"] = { 900, 300 } -- otherwise it is a burst
		buff("Killing Machine", 20)
	end)
	eq(shownIcon(1), icon("Frost Strike"))
	buff("Freezing Fog", 10); tick()
	eq(shownIcon(1), icon("Howling Blast"))
end)

test("Howling Blast's own cooldown is told apart from waiting for runes", function()
	login(function() frostFight(); world.cooldowns["Howling Blast"] = { 998, 8 } end)
	near(read().cooldowns.HowlingBlast, 998 + 8 - world.now)
	world.cooldowns["Howling Blast"] = { 998, 10 }
	near(read().cooldowns.HowlingBlast, 0)
end)

test("Epidemic makes diseases last longer", function()
	login(frostFight)
	eq(read().diseaseDuration, 15)
	table.insert(world.talents, { "Epidemic", 2 })
	fire("PLAYER_TALENT_UPDATE")
	eq(read().diseaseDuration, 21)
end)

test("Unbreakable Armor is for every fight unless cooldowns are off", function()
	login(function()
		frostFight()
		world.cooldowns["Unbreakable Armor"] = nil
		world.classification, world.level = "elite", 82
	end)
	eq(shownIcon(1), icon("Unbreakable Armor"))
	SlashCmdList.SUPERDK("cds off"); tick()
	eq(shownIcon(1), icon("Obliterate"))
end)

test("Raise Dead needs corpse dust or its glyph", function()
	login(function() allUp(); world.guid.pet = nil; world.items = {} end)
	eq(shownIcon(1), icon("Scourge Strike"))
	world.items[37201] = 1; tick()
	eq(shownIcon(1), icon("Raise Dead"))
	world.items = {}
	world.glyphs[2] = 60200
	fire("GLYPH_ADDED", 2); tick()
	eq(shownIcon(1), icon("Raise Dead"))
end)

test("nothing is shown for a blood spec", function()
	login(function() respecToFrost(); world.unlearned["Frost Strike"] = true end)
	eq(shownIcon(1), nil)
	SlashCmdList.SUPERDK("unlock"); tick()
	ne(shownIcon(1), nil)
end)

-- Several enemies -------------------------------------------------------------

local function log(event, source, sourceFlags, dest, destFlags, ...)
	fire("COMBAT_LOG_EVENT_UNFILTERED", 123.4, event, source, "name", sourceFlags, dest, "name", destFlags, ...)
end

test("three enemies on the tank switch to AoE by themselves", function()
	login(allUp)
	for _, mob in ipairs({ "boss", "add1", "add2" }) do log("SWING_DAMAGE", mob, FOE, "tank", FRIEND, 5000) end
	tick()
	eq(shownIcon(1), icon("Pestilence"))
	log("SPELL_CAST_SUCCESS", "me", FRIEND, "boss", FOE, 50842, "Pestilence", 1)
	tick()
	eq(shownIcon(1), icon("Death and Decay"))
end)

-- Worth it for both specs: tests/dps.py --targets 2 --compare-mode aoe
test("two enemies are enough for AoE", function()
	for _, setup in ipairs({ allUp, frostFight }) do
		login(setup)
		log("SWING_DAMAGE", "boss", FOE, "tank", FRIEND, 5000)
		eq(read().aoe, false)
		log("SWING_DAMAGE", "add1", FOE, "tank", FRIEND, 5000)
		eq(read().enemies, 2)
		eq(read().aoe, true)
	end
end)

test("single mode ignores the extra enemies, AoE mode does not need them", function()
	login(allUp)
	for _, mob in ipairs({ "boss", "add1", "add2" }) do log("SWING_DAMAGE", mob, FOE, "tank", FRIEND, 5000) end
	SlashCmdList.SUPERDK("single"); tick()
	eq(shownIcon(1), icon("Scourge Strike"))
	world.now = world.now + 6
	allUp()
	SlashCmdList.SUPERDK("aoe"); tick()
	eq(shownIcon(1), icon("Pestilence"))
end)

test("leaving combat forgets the old pack", function()
	login()
	for _, mob in ipairs({ "boss", "add1", "add2" }) do log("SWING_DAMAGE", mob, FOE, "tank", FRIEND, 5000) end
	eq(read().enemies, 3)
	fire("PLAYER_REGEN_ENABLED")
	eq(read().enemies, 1)
end)

-- Options ---------------------------------------------------------------------

test("cooldowns are kept for bosses unless told otherwise", function()
	login(function() allUp(); world.rp = 60; world.classification, world.level = "elite", 82 end)
	eq(shownIcon(1), icon("Scourge Strike"))
	SlashCmdList.SUPERDK("cds always"); tick()
	eq(shownIcon(1), icon("Summon Gargoyle"))
	SlashCmdList.SUPERDK("cds off")
	world.classification = "worldboss"; tick()
	eq(shownIcon(1), icon("Scourge Strike"))
end)

-- As 3.3.5 writes them: F130 for a creature, F150 for one that can be ridden,
-- F140 for a pet, then the creature's id and a number of its own.
local function guid(kind, id) return string.format("0x%s%06X00A1B2", kind, id) end
local LOKEN, SKADI, TRASH = 28923, 26693, 28583

test("dungeon bosses are bosses too, although they look like any elite", function()
	login(function() allUp(); world.rp = 60; world.classification, world.level = "elite", 82 end)
	local function suggests(target, spell)
		world.guid.target = target; tick()
		eq(shownIcon(1), icon(spell))
	end
	suggests(guid("F130", LOKEN), "Summon Gargoyle")
	suggests(guid("F150", SKADI), "Summon Gargoyle")
	suggests(guid("F130", LOKEN):lower(), "Summon Gargoyle")
	suggests(guid("F130", TRASH), "Scourge Strike")
	suggests(guid("F140", LOKEN), "Scourge Strike") -- somebody's pet
	suggests(string.format("0x%016X", LOKEN * 2 ^ 24), "Scourge Strike") -- a player
	SlashCmdList.SUPERDK("cds off")
	suggests(guid("F130", LOKEN), "Scourge Strike")
end)

test("the list of dungeon bosses has every dungeon and no slips", function()
	login()
	local dungeons, bosses, seen = 0, 0, {}
	for name, ids in pairs(SuperDK.Dungeons) do
		dungeons = dungeons + 1
		eq(#ids >= 2, true)
		for _, id in ipairs(ids) do
			if seen[id] then error(id .. " is in " .. name .. " and " .. seen[id]) end
			seen[id] = name
			bosses = bosses + 1
			eq(id > 23000 and id < 39000, true)
			eq(SuperDK.IsDungeonBoss(guid("F130", id)), true)
		end
	end
	eq(dungeons, 17) -- 16 dungeons and the holidays
	eq(bosses, 80)
	eq(SuperDK.IsDungeonBoss(nil), false)
	eq(SuperDK.IsDungeonBoss("boss"), false)
end)

test("the key binding cycles auto, single, AoE", function()
	login()
	eq(SuperDKDB.mode, "auto")
	SuperDK.CycleMode(); eq(SuperDKDB.mode, "single")
	SuperDK.CycleMode(); eq(SuperDKDB.mode, "aoe")
	SuperDK.CycleMode(); eq(SuperDKDB.mode, "auto")
end)

test("frenzy and dnd toggles reach the rotation", function()
	login(function()
		allUp()
		world.auras["pet HELPFUL"] = {}
		world.runeType[1] = 4
		world.runeStart[3], world.runeStart[4] = 999, 999
	end)
	eq(shownIcon(1), icon("Ghoul Frenzy"))
	SlashCmdList.SUPERDK("frenzy"); tick()
	eq(shownIcon(1), icon("Scourge Strike"))
	SlashCmdList.SUPERDK("dnd"); tick()
	eq(shownIcon(1), icon("Death and Decay"))
end)

test("settings survive a login and new ones get defaults", function()
	login(nil, { mode = "single", x = 40, y = -90 })
	eq(SuperDKDB.mode, "single")
	eq(SuperDKDB.cds, "boss")
	eq(SuperDK.Display.frame._SetPoint[4], 40)
	eq(SuperDK.Display.frame._SetPoint[5], -90)
end)

test("unlocked: visible without a target, and dragging saves the place", function()
	login()
	world.guid.target = nil; tick()
	eq(shownIcon(1), nil)
	SlashCmdList.SUPERDK("unlock"); tick()
	ne(shownIcon(1), nil)
	local frame = SuperDK.Display.frame
	eq(frame._EnableMouse[1], true)
	world.dragTo = { 12, 34 }
	frame.scripts.OnDragStart(frame)
	frame.scripts.OnDragStop(frame)
	eq(SuperDKDB.x, 12)
	eq(SuperDKDB.y, 34)
	SlashCmdList.SUPERDK("lock"); tick()
	eq(shownIcon(1), nil)
	eq(frame._EnableMouse[1], false)
end)

test("scale only accepts sensible numbers", function()
	login()
	SlashCmdList.SUPERDK("scale 1.5")
	eq(SuperDK.Display.frame._SetScale[1], 1.5)
	for _, bad in ipairs({ "scale 0", "scale 50", "scale big", "scale" }) do SlashCmdList.SUPERDK(bad) end
	eq(SuperDKDB.scale, 1.5)
end)

test("an unknown command prints the help", function()
	login()
	SlashCmdList.SUPERDK("whatever")
	eq(#world.chat > 3, true)
end)

-- The countdown to the pull ---------------------------------------------------

local POTION = 40211
local function beforePull(change)
	return function()
		world.combat = nil
		world.items[POTION] = 3
		if change then change() end
	end
end
local function command(message) SlashCmdList.SUPERDK(message) end
-- Lets the seconds go by, in steps of 0.2.
local function wait(seconds) for _ = 1, math.floor(seconds / 0.2 + 0.5) do tick() end end
local function lastWords() return world.chat[#world.chat] end

test("/sdk pull shows every step at its time", function()
	login(beforePull())
	command("pull 10"); tick()
	eq(shownIcon(1), icon("Army of the Dead"))
	eq(shownIcon(2), icon("Horn of Winter"))
	eq(text(SuperDK.Display.buttons[1].timer), "1.8")
	eq(text(SuperDK.Display.label), "Pull in 10")
	wait(2)
	eq(text(SuperDK.Display.buttons[1].timer), "")
	world.cooldowns["Army of the Dead"] = { world.now, 600 }
	world.channel = { "Army of the Dead", world.now, world.now + 4 }
	wait(4)
	world.channel = nil
	eq(shownIcon(1), icon("Horn of Winter"))
	eq(shownIcon(2), "Icons\\item 40211")
	wait(1.6)
	world.cooldowns["Horn of Winter"] = { world.now, 20 }
	wait(1.4)
	eq(shownIcon(1), "Icons\\item 40211")
	world.itemCooldowns[POTION] = { world.now, 60 }
	tick()
	eq(shownIcon(1), icon("Icy Touch"))
	eq(text(SuperDK.Display.label), "Pull in 1")
	wait(1)
	eq(text(SuperDK.Display.label), "Unholy - Auto")
end)

test("/sdk pull works without a target and for frost", function()
	login(beforePull(function() respecToFrost(); world.guid.target = nil end))
	eq(shownIcon(1), nil)
	command("pull"); tick()
	eq(shownIcon(1), icon("Army of the Dead"))
	eq(text(SuperDK.Display.label), "Pull in 10")
	wait(10)
	eq(shownIcon(1), nil)
end)

test("the countdown ends when the fight begins early, or with /sdk pull again", function()
	login(beforePull())
	command("pull 10"); tick()
	world.combat = true; tick()
	eq(text(SuperDK.Display.label), "Unholy - Auto")
	world.combat = nil; tick()
	eq(text(SuperDK.Display.label), "Unholy - Auto")
	for _, stop in ipairs({ "pull", "pull 0", "pull stop" }) do
		command("pull 10"); tick()
		eq(text(SuperDK.Display.label), "Pull in 10")
		command(stop); tick()
		eq(text(SuperDK.Display.label), "Unholy - Auto")
	end
end)

test("another number starts the countdown again", function()
	login(beforePull())
	command("pull 10"); wait(5)
	command("pull 15"); tick()
	eq(text(SuperDK.Display.label), "Pull in 15")
end)

test("/sdk pull refuses what makes no sense", function()
	login(beforePull())
	for _, value in ipairs({ "2", "61", "-5", "soon" }) do
		command("pull " .. value); tick()
		eq(lastWords():find("from 3 to 60", 1, true) ~= nil, true)
		eq(text(SuperDK.Display.label), "Unholy - Auto")
	end
	world.combat = true
	command("pull 10"); tick()
	eq(lastWords():find("already fighting", 1, true) ~= nil, true)
	login(beforePull(function() world.unlearned["Scourge Strike"] = true end))
	command("pull 10"); tick()
	eq(shownIcon(1), nil)
	eq(lastWords():find("Unholy and Frost", 1, true) ~= nil, true)
end)

-- Army in the fight: the boss loses 1% a second, so it lives long enough.
local function longFight(from)
	return function()
		allUp()
		world.health.target = from or 90
	end
end
local function loseHealth(seconds)
	for _ = 1, seconds * 5 do world.health.target = world.health.target - 0.2; tick() end
end

test("in the fight, Army comes when it is clear that the boss lives long enough", function()
	login(longFight())
	eq(shownIcon(1), icon("Scourge Strike"))
	loseHealth(4)
	eq(shownIcon(1), icon("Army of the Dead"))
	command("army"); tick()
	eq(shownIcon(1), icon("Scourge Strike"))
	login(longFight(30))
	loseHealth(4)
	eq(shownIcon(1), icon("Scourge Strike"))
end)

test("while Army is channelled, the next spell shows how long to wait", function()
	login(longFight())
	loseHealth(4)
	world.cooldowns["Army of the Dead"] = { world.now, 600 }
	world.channel = { "Army of the Dead", world.now, world.now + 4 }
	loseHealth(1)
	eq(shownIcon(1), icon("Scourge Strike"))
	eq(text(SuperDK.Display.buttons[1].timer), "3.0")
	near(read().gcd, 3)
	loseHealth(3)
	world.channel = nil; tick()
	eq(text(SuperDK.Display.buttons[1].timer), "")
end)

test("Army can be turned off and stays off", function()
	login(beforePull())
	command("army")
	eq(SuperDKDB.army, false)
	command("pull 10"); tick()
	eq(shownIcon(1), icon("Horn of Winter"))
	login(beforePull(), { army = false })
	command("pull 10"); tick()
	eq(shownIcon(1), icon("Horn of Winter"))
	command("army"); tick()
	eq(shownIcon(1), icon("Army of the Dead"))
end)

test("no potion in the bags or still on cooldown: none is shown", function()
	login(beforePull(function() world.items[POTION] = nil end))
	command("army"); command("pull 10"); tick()
	eq(shownIcon(2), icon("Icy Touch"))
	world.items[POTION] = 1; tick()
	eq(shownIcon(2), "Icons\\item 40211")
	world.itemCooldowns[POTION] = { world.now - 10, 60 }; tick()
	eq(shownIcon(2), icon("Icy Touch"))
end)

test("the potion's keybind is found", function()
	login(beforePull(function()
		world.actions[4] = { "item", POTION }
		world.bindings.ACTIONBUTTON4 = "4"
	end))
	command("army"); command("pull 10"); tick()
	eq(text(SuperDK.Display.buttons[2].key), "4")
end)

-- Reads the fight from the game and describes it for Engine.lua.

SuperDK = SuperDK or {}

local State = {}
SuperDK.State = State

local RUNIC_POWER = 6
local RUNE_COOLDOWN = 10
local AOE_ENEMIES = 2 -- measured with tests/dps.py
local GLYPH_SOCKETS = 6
local CORPSE_DUST = 37201
local POTION_OF_SPEED = 40211

-- Any rank works: only the name and the icon are used, so this also works on
-- clients in other languages.
local SPELL_IDS = {
	IcyTouch = 45477, PlagueStrike = 49921, BloodStrike = 49930, ScourgeStrike = 55271,
	DeathCoil = 49895, DeathAndDecay = 49938, BloodBoil = 49941, Pestilence = 50842,
	SummonGargoyle = 49206, GhoulFrenzy = 63560, BoneShield = 49222, EmpowerRuneWeapon = 47568,
	HornOfWinter = 57623, BloodTap = 45529, RaiseDead = 46584, ArmyOfTheDead = 42650,
	Obliterate = 51425, FrostStrike = 55268, HowlingBlast = 51411, UnbreakableArmor = 51271,
}
local OTHER_IDS = {
	FrostFever = 55095, BloodPlague = 55078, Desolation = 66803, Reaping = 56835,
	MasterOfGhouls = 52143, UnholyPresence = 48265, StrengthOfEarth = 58646,
	KillingMachine = 51124, FreezingFog = 59052, -- Freezing Fog is the Rime proc
	BloodOfTheNorth = 54637, Epidemic = 49036,
	GlyphOfDisease = 63334, GlyphOfFrostStrike = 58647, GlyphOfRaiseDead = 60200,
}
local RUNE_BASE = { 1, 1, 2, 2, 3, 3 } -- blood, blood, unholy, unholy, frost, frost

State.names = {}
State.icons = {}
State.known = {}
State.spec = nil -- "unholy", "frost" or nil for anything else
local names, known = State.names, State.known
local talents = {}
local glyphs = {} -- [name] = true

local function talentPoints(talentName)
	for tab = 1, GetNumTalentTabs() do
		for i = 1, GetNumTalents(tab) do
			local name, _, _, _, points = GetTalentInfo(tab, i)
			if name == talentName then return points end
		end
	end
	return 0
end

local function readGlyphs()
	for name in pairs(glyphs) do glyphs[name] = nil end
	for socket = 1, GLYPH_SOCKETS do
		local enabled, _, spell = GetGlyphSocketInfo(socket)
		local name = enabled and spell and GetSpellInfo(spell)
		if name then glyphs[name] = true end
	end
end

-- Call after login and whenever spells, talents or glyphs change.
function State.Refresh()
	for key, id in pairs(SPELL_IDS) do
		local name, _, icon = GetSpellInfo(id)
		names[key], State.icons[key] = name, icon
		-- By name, this only answers for spells in the spellbook.
		known[key] = name and GetSpellInfo(name) and true or nil
	end
	for key, id in pairs(OTHER_IDS) do names[key] = GetSpellInfo(id) end
	names.Potion, State.icons.Potion = "item:" .. POTION_OF_SPEED, GetItemIcon(POTION_OF_SPEED)
	talents.desolation = talentPoints(names.Desolation) > 0
	talents.deathRunes = talentPoints(names.Reaping) >= 3 or talentPoints(names.BloodOfTheNorth) >= 3
	talents.masterOfGhouls = talentPoints(names.MasterOfGhouls) > 0
	talents.epidemic = talentPoints(names.Epidemic)
	readGlyphs()
	-- Both strikes are deep talents, so nobody has the two of them.
	State.spec = known.ScourgeStrike and "unholy" or known.FrostStrike and "frost" or nil
end

-- Seconds left on an aura: 0 when missing, math.huge when it does not run out.
local function aura(unit, filter, wanted, onlyMine)
	for i = 1, 40 do
		local name, _, _, _, _, _, expires, caster = UnitAura(unit, i, filter)
		if not name then return 0 end
		if name == wanted and (not onlyMine or caster == "player") then
			if not expires or expires == 0 then return math.huge end
			return math.max(0, expires - GetTime())
		end
	end
	return 0
end

-- Start and length of the running global cooldown. Death Coil shows it best: it
-- costs no runes and has no cooldown of its own.
function State.GlobalCooldown()
	local start, duration = GetSpellCooldown(names.DeathCoil)
	if start and start > 0 and duration <= 1.5 then return start, duration end
	return 0, 0
end

local function spellCooldown(key)
	local start, duration = GetSpellCooldown(names[key])
	if not start or start == 0 or duration <= 1.5 then return 0 end
	-- For spells that cost runes the game also reports the wait for the runes,
	-- about 10 seconds. The engine works that out itself. Howling Blast's own
	-- cooldown is 8 seconds.
	if SuperDK.Engine.spells[key].runes and duration > 8.5 and duration <= RUNE_COOLDOWN then return 0 end
	return math.max(0, start + duration - GetTime())
end

local function readRunes()
	local runes = {}
	for i, base in ipairs(RUNE_BASE) do
		local start, duration, ready = GetRuneCooldown(i)
		runes[i] = {
			base = base,
			type = GetRuneType(i) or base,
			ready = (ready or not start) and 0 or math.max(0, start + duration - GetTime()),
		}
	end
	return runes
end

-- Is there a Potion of Speed that can be drunk now?
function State.HasPotion()
	return GetItemCount(POTION_OF_SPEED) > 0 and (GetItemCooldown(POTION_OF_SPEED)) == 0
end

-- Seconds left of the spell the player is channelling.
function State.ChannelLeft()
	local _, _, _, _, _, ends = UnitChannelInfo("player")
	return ends and math.max(0, ends / 1000 - GetTime()) or 0
end

local function wantsCooldowns(setting)
	if setting == "boss" then
		return UnitClassification("target") == "worldboss" or UnitLevel("target") == -1
			or SuperDK.IsDungeonBoss(UnitGUID("target"))
	end
	return setting == "always"
end

local function targetHealth()
	local most = UnitHealthMax("target") or 0
	return most > 0 and UnitHealth("target") / most or 0
end

function State.Read(options, enemies)
	local now = GetTime()
	local target, victim = UnitGUID("target"), UnitGUID("targettarget")
	local count = enemies:Count(now, target, victim)
	local undiseased = enemies:Undiseased(now, target, victim)
	local aoe = options.mode == "aoe" or (options.mode == "auto" and count >= AOE_ENEMIES)
	-- In forced AoE mode there are more enemies, even if none was noticed yet.
	if options.mode == "aoe" and count <= 1 then undiseased = 1 end

	local gcdStart, gcdDuration = State.GlobalCooldown()
	local hasPet = UnitExists("pet") and not UnitIsDeadOrGhost("pet") and true or false
	local cooldowns = {}
	for key in pairs(known) do cooldowns[key] = spellCooldown(key) end

	return {
		spec = State.spec,
		gcd = math.max(0, gcdStart + gcdDuration - now, State.ChannelLeft()),
		gcdLength = aura("player", "HELPFUL", names.UnholyPresence) > 0 and 1 or 1.5,
		inCombat = UnitAffectingCombat("player") and true or false,
		melee = IsSpellInRange(names.PlagueStrike, "target") ~= 0,
		runes = readRunes(),
		rp = UnitPower("player", RUNIC_POWER),
		rpMax = UnitPowerMax("player", RUNIC_POWER),
		ff = aura("target", "HARMFUL", names.FrostFever, true),
		bp = aura("target", "HARMFUL", names.BloodPlague, true),
		diseaseDuration = 15 + 3 * talents.epidemic,
		glyphDisease = glyphs[names.GlyphOfDisease] or false,
		frostStrikeCost = glyphs[names.GlyphOfFrostStrike] and 32 or 40,
		km = aura("player", "HELPFUL", names.KillingMachine),
		rime = aura("player", "HELPFUL", names.FreezingFog),
		desolation = aura("player", "HELPFUL", names.Desolation),
		hasDesolation = talents.desolation,
		deathRunes = talents.deathRunes,
		pet = hasPet,
		wantsPet = talents.masterOfGhouls,
		canRaise = glyphs[names.GlyphOfRaiseDead] or GetItemCount(CORPSE_DUST) > 0,
		frenzy = hasPet and aura("pet", "HELPFUL", names.GhoulFrenzy) or 0,
		boneShield = aura("player", "HELPFUL", names.BoneShield) > 0,
		strengthBuff = aura("player", "HELPFUL", names.HornOfWinter) > 0
			or aura("player", "HELPFUL", names.StrengthOfEarth) > 0,
		enemies = count,
		undiseased = undiseased,
		sincePestilence = enemies:SincePestilence(now),
		dying = enemies:TimeToDie(now, target, targetHealth()),
		cooldowns = cooldowns,
		known = known,
		aoe = aoe,
		cds = wantsCooldowns(options.cds),
		shortCds = options.cds ~= "off",
		useFrenzy = options.frenzy,
		dndSingle = options.dnd,
		army = options.army,
	}
end

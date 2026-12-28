-- The two Death Knights of the simulated fight, with full raid buffs.
--
-- Stats are the ones wowsims computed (reference/wowsims.json). Talents, glyphs
-- and set bonuses are worked into the numbers here; every number comes from
-- wowsims (commit 563e4a0, MIT licence), from the file named next to it.

Sim = Sim or {}

local MELEE, OFFHAND = "melee", "offhand"
local WHITE, OFFHAND_WHITE = "white", "offhand white"
local PROC, SPELL, TICK = "proc", "spell", "tick"
local EVERYTHING = { MELEE, OFFHAND, WHITE, OFFHAND_WHITE, PROC, SPELL, TICK }

-- Critical strikes with a meta gem: 1 + (2 * 1.03 - 1) * (1 + 15% per talent
-- point). core/character.go, bonusCritMultiplier in deathknight.go
local function critDamage(points)
	return 1 + (2 * 1.03 - 1) * (1 + 0.15 * points)
end
local GUILE = critDamage(3)    -- Guile of Gorefiend
local VICIOUS = critDamage(2)  -- Vicious Strikes
Sim.CRIT = critDamage(0)

-- What an aura does while it is up:
--   strength, attackPower, crit, haste, armorPen   added
--   strengthScale, meleeSpeed, castSpeed, damageScale   multiplied
--   damage   multiplied as 1 + damage; Scourge Strike's shadow part and
--            Wandering Plague add these up instead (ModifyDamageModifier)
Sim.effects = {
	["Bloodlust"]            = { meleeSpeed = 1.3, castSpeed = 1.3 },
	["Icy Talons"]           = { meleeSpeed = 1.2 },
	["Unholy Presence"]      = { meleeSpeed = 1.15 },
	["Blood Presence"]       = { damage = 0.15 },
	["Desolation"]           = { damage = 0.05 },
	["Bone Shield"]          = { damage = 0.02 },
	["Fallen Crusader"]      = { strengthScale = 1.15 },
	["Potion of Speed"]      = { haste = 500 },
	["Hyperspeed"]           = { haste = 340 },
	["Blood Fury"]           = { attackPower = 322 },
	-- Its 25% armor is attack power through Bladed Armor: 5 per 180 armor.
	["Unbreakable Armor"]    = { strengthScale = 1.2, attackPower = 18968.5 * 0.25 * 5 / 180 },
	["Death's Choice"]       = { strength = 510 },
	["Mjolnir Runestone"]    = { armorPen = 751 },
	["Unholy Might"]         = { strength = 180 },
	["Virulence"]            = { strength = 200 },
	["Ashen Band"]           = { attackPower = 480 },
	["Will of Strength"]     = { strength = 700 },
	["Will of Crit"]         = { crit = 700 },
	["Will of Haste"]        = { haste = 700 },
	["Soul Fragments"]       = { strength = 30 }, -- for each one
	["Chaos Bane"]           = { strength = 270 },
	["Ghoul Frenzy"]         = {},                    -- only the ghoul's speed
	["Advantage"]            = { damageScale = 1.03 }, -- Tier 10, four pieces
}

local function perMinute(count, speed) return count * speed / 60 end

Sim.characters = {
	frost = {
		name = "Frost dual wield",
		strength = 2584.296,
		strengthGain = 1.1 * 1.04,        -- Kings, Endless Winter
		attackPower = 8207.644,
		hit = 367.37, expertise = 186.9875, crit = 2138.39, haste = 283, armorPen = 208,
		spellHit = 269, spellCrit = 1592.06, spellHaste = 283,
		meleeSpeed = 1.03 * 1.2 * 1.05,   -- raid, Improved Icy Talons
		weapons = {
			{ min = 394, max = 732, speed = 2.6, normalized = 2.4 },
			{ min = 394, max = 732, speed = 2.6, normalized = 2.4 },
		},
		offhand = 1.25,                   -- Nerves of Cold Steel
		impurity = 1,
		magic = 1.1,                      -- Black Ice
		versusBoss = 1.15,                -- Tundra Stalker
		glacierRot = 1.2,
		mercilessCombat = 1.12,
		razorice = 563 * 0.02,
		plagueCrit = true,                -- Tier 9, four pieces
		diseaseTicks = 5,
		frostFever = 1,
		glyphOfDisease = true,
		frostStrikeCost = 32,             -- glyph
		petHit = 367.37 - 98.37,          -- without Nerves of Cold Steel
		petStrength = 0.7,
		killingMachine = perMinute(5, 2.6),
		rime = 0.15,
		butchery = 2,
		power = { IcyTouch = 15, PlagueStrike = 10, Obliterate = 20, HowlingBlast = 15 },
		howlingPerTarget = 5,             -- Chill of the Grave
		cooldowns = {},
		icyTouch = { scale = 1.15, crit = 0.15 },
		deathCoil = 1,
		-- base: main hand, off hand (obliterate.go, frost_strike.go,
		-- blood_strike.go, plague_strike.go); 420 is the sigil
		strikes = {
			Obliterate = {
				base = { 584 + 420, 292 + 420 }, scale = 0.8 * 1.25, crit = 0.27, critDamage = GUILE,
				perDisease = 0.125, merciless = true,
			},
			FrostStrike = {
				base = { 250, 125 }, scale = 0.55 * 1.1, crit = 0.03, critDamage = GUILE,
				merciless = true, frost = true,
			},
			BloodStrike = {
				base = { 764, 382 }, scale = 0.4 * 1.1, crit = 0.12, critDamage = GUILE, perDisease = 0.125,
			},
			PlagueStrike = { base = { 378, 189 }, scale = 0.5, crit = 0.03, critDamage = Sim.CRIT },
		},
		procs = {
			{ name = "Fallen Crusader", on = { OFFHAND, OFFHAND_WHITE }, chance = perMinute(2, 2.6), seconds = 15 },
			{ name = "Death's Choice", on = EVERYTHING, chance = 0.35, every = 45, seconds = 15 },
			{
				name = "Mjolnir Runestone", on = { MELEE, OFFHAND, WHITE, OFFHAND_WHITE },
				chance = 0.15, every = 45, seconds = 10,
			},
		},
		-- after the cast of a spell (items.go)
		castProcs = { BloodStrike = { name = "Unholy Might", chance = 0.5, every = 45, seconds = 15 } },
		known = {
			"IcyTouch", "PlagueStrike", "BloodStrike", "Obliterate", "FrostStrike", "HowlingBlast", "DeathCoil",
			"DeathAndDecay", "BloodBoil", "Pestilence", "UnbreakableArmor", "EmpowerRuneWeapon", "HornOfWinter",
			"BloodTap", "RaiseDead", "ArmyOfTheDead",
		},
	},

	unholy = {
		name = "Unholy two-hander",
		strength = 3273.373,
		strengthGain = 1.1 * 1.04 * 1.03, -- Kings, Endless Winter, Ravenous Dead
		attackPower = 8950.4205,
		hit = 261, expertise = 81.975, crit = 2058.858, haste = 261, armorPen = 787,
		spellHit = 339.696, spellCrit = 1606.248, spellHaste = 261,
		meleeSpeed = 1.03 * 1.2,
		weapons = { { min = 954, max = 1592, speed = 3.7, normalized = 3.3 } },
		impurity = 1.2,
		magic = 1.1,                      -- Black Ice
		versusBoss = 1.1,                 -- Rage of Rivendare
		wanderingPlague = true,
		necrosis = 0.08,
		bloodCakedBlade = 0.3,
		ebonPlague = true,                -- counts as a third disease
		advantage = true,                 -- Tier 10, four pieces
		diseaseTicks = 7,
		frostFever = 1.2,                 -- Glyph of Icy Touch
		glyphOfDisease = false,
		frostStrikeCost = 40,
		petHit = 261,
		petStrength = 0.7 * 1.6 + 0.4,    -- Ravenous Dead, Glyph of the Ghoul
		masterOfGhouls = true,
		power = { IcyTouch = 10, PlagueStrike = 15, ScourgeStrike = 20 },
		cooldowns = { ArmyOfTheDead = 360 }, -- Night of the Dead
		icyTouch = { scale = 1.15, crit = 0 },
		deathCoil = 1.15,                 -- Glyph of Dark Death
		strikes = {
			ScourgeStrike = { base = { 800 }, scale = 0.7 * 1.2 * 1.1, crit = 0.06, critDamage = VICIOUS },
			BloodStrike = { base = { 764 }, scale = 0.4, crit = 0, critDamage = Sim.CRIT, perDisease = 0.125 },
			PlagueStrike = { base = { 378 }, scale = 0.5 * 1.3, crit = 0.06, critDamage = VICIOUS },
		},
		procs = {
			{ name = "Fallen Crusader", on = { MELEE, WHITE }, chance = perMinute(2, 3.7), seconds = 15 },
			{ name = "Death's Choice", on = EVERYTHING, chance = 0.35, every = 45, seconds = 15 },
			{ name = "Deathbringer's Will", on = { MELEE, WHITE, PROC }, chance = 0.35, every = 105, seconds = 30 },
			{ name = "Ashen Band", on = { MELEE, WHITE }, chance = perMinute(1, 3.7), every = 60, seconds = 10 },
			{ name = "Soul Fragments", on = { MELEE, WHITE, PROC }, chance = perMinute(12, 3.7), seconds = 60, misses = true },
		},
		castProcs = { ScourgeStrike = { name = "Virulence", chance = 0.8, every = 10, seconds = 20 } },
		known = {
			"IcyTouch", "PlagueStrike", "BloodStrike", "ScourgeStrike", "DeathCoil", "DeathAndDecay", "BloodBoil",
			"Pestilence", "SummonGargoyle", "GhoulFrenzy", "BoneShield", "EmpowerRuneWeapon", "HornOfWinter",
			"BloodTap", "RaiseDead", "ArmyOfTheDead",
		},
	},
}

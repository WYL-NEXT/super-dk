-- Rotation decisions. Every state below is a hand-made fight situation; the
-- expected spell is what an Unholy DK with Glyph of Dark Death should press.

local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4
local E = SuperDK.Engine

local KNOWN = {
	"IcyTouch", "PlagueStrike", "BloodStrike", "ScourgeStrike", "DeathCoil",
	"DeathAndDecay", "BloodBoil", "Pestilence", "SummonGargoyle", "GhoulFrenzy",
	"BoneShield", "EmpowerRuneWeapon", "HornOfWinter", "BloodTap", "RaiseDead",
	"ArmyOfTheDead",
}

-- Runes in slot order: two blood, two unholy, two frost. Each argument is the
-- number of seconds until that rune is ready, or {seconds, DEATH}.
local function runes(...)
	local base = { BLOOD, BLOOD, UNHOLY, UNHOLY, FROST, FROST }
	local list = {}
	for i, r in ipairs({ ... }) do
		if type(r) == "table" then
			list[i] = { base = base[i], type = r[2], ready = r[1] }
		else
			list[i] = { base = base[i], type = base[i], ready = r }
		end
	end
	return list
end

-- Mid-fight on one boss with everything up and nothing special going on.
local function fight(changes)
	local s = {
		spec = "unholy", gcd = 0, gcdLength = 1.5, inCombat = true, melee = true,
		runes = runes(0, 0, 0, 0, 0, 0), rp = 0, rpMax = 100,
		ff = 15, bp = 15, diseaseDuration = 21, km = 0, rime = 0,
		desolation = 15, hasDesolation = true, deathRunes = true,
		pet = true, wantsPet = true, canRaise = true, frenzy = 25,
		boneShield = true, strengthBuff = true,
		undiseased = 0, sincePestilence = 60, dying = math.huge,
		cooldowns = {}, known = {},
		aoe = false, cds = true, useFrenzy = true, dndSingle = false, army = true,
	}
	for _, key in ipairs(KNOWN) do s.known[key] = true end
	for k, v in pairs(changes or {}) do s[k] = v end
	return s
end

-- Long cooldowns on every "extra" button, to look at the core spells alone.
local function busy(extra)
	local cd = { SummonGargoyle = 100, EmpowerRuneWeapon = 200, BloodTap = 40, HornOfWinter = 15 }
	for k, v in pairs(extra or {}) do cd[k] = v end
	return cd
end

local function nextIs(s, key, wait)
	local got, gotWait = E.Next(s)
	eq(got, key)
	if wait then near(gotWait, wait) end
end

-- Diseases ------------------------------------------------------------------

test("no diseases: Icy Touch first, then Plague Strike", function()
	local q = E.Queue(fight({ ff = 0, bp = 0 }), 2)
	eq(q[1].key, "IcyTouch")
	eq(q[2].key, "PlagueStrike")
end)

test("no diseases and a single death rune: Blood Plague matters more", function()
	nextIs(fight({ ff = 0, bp = 0, runes = runes({ 0, DEATH }, 9, 9, 9, 9, 9) }), "PlagueStrike")
end)

test("no diseases while running in: Icy Touch reaches, Plague Strike does not", function()
	nextIs(fight({ ff = 0, bp = 0, melee = false, runes = runes({ 0, DEATH }, 9, 9, 9, 9, 9) }), "IcyTouch")
end)

test("no disease is refreshed on a target that is about to die", function()
	nextIs(fight({ ff = 2, bp = 2, dying = 7, cooldowns = busy() }), "IcyTouch")
	nextIs(fight({ ff = 2, bp = 2, dying = 5, cooldowns = busy() }), "ScourgeStrike")
	nextIs(fight({ ff = 0, bp = 0, dying = 5, cooldowns = busy() }), "ScourgeStrike")
end)

test("AoE: the diseases stay up on a dying target, they still have to spread", function()
	nextIs(fight({ ff = 0, bp = 0, dying = 5, aoe = true, undiseased = 2, cooldowns = busy() }), "IcyTouch")
end)

test("Blood Plague about to drop: Plague Strike", function()
	nextIs(fight({ bp = 2 }), "PlagueStrike")
end)

test("Frost Fever about to drop: Icy Touch", function()
	nextIs(fight({ ff = 2 }), "IcyTouch")
end)

test("single target never refreshes diseases with Pestilence", function()
	for _, left in ipairs({ 0, 1, 2 }) do
		local q = E.Queue(fight({ ff = left, bp = left }), 4)
		eq(#q, 4)
		for _, step in ipairs(q) do ne(step.key, "Pestilence") end
	end
end)

test("the last frost and unholy runes go to diseases that would fall off", function()
	nextIs(fight({ ff = 5, bp = 5, runes = runes(9, 9, 0, 9, 0, 9), cooldowns = busy() }), "IcyTouch")
end)

test("Scourge Strike is fine when new runes arrive before the diseases drop", function()
	nextIs(fight({ ff = 5, bp = 5, runes = runes(9, 9, 0, 3, 0, 3), cooldowns = busy() }), "ScourgeStrike")
end)

test("out of melee: use what reaches, otherwise show the melee spell to walk to", function()
	nextIs(fight({ melee = false, rp = 50, cooldowns = busy() }), "DeathCoil")
	nextIs(fight({ melee = false, cooldowns = busy() }), "ScourgeStrike")
end)

-- Desolation, Scourge Strike and rune use -----------------------------------

test("Desolation missing: Blood Strike", function()
	nextIs(fight({ desolation = 0 }), "BloodStrike")
end)

test("Desolation not talented: no Blood Strike for it", function()
	nextIs(fight({ desolation = 0, hasDesolation = false }), "ScourgeStrike")
end)

test("everything up: Scourge Strike", function()
	nextIs(fight(), "ScourgeStrike")
end)

test("only blood runes left: Blood Strike", function()
	nextIs(fight({ runes = runes(0, 0, 9, 9, 9, 9) }), "BloodStrike")
end)

test("two death runes: Scourge Strike", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, { 0, DEATH }, 9, 9, 9, 9) }), "ScourgeStrike")
end)

test("a lone death rune waits for its partner instead of a Blood Strike", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, 9, 9, 9, 4, 9), cooldowns = busy() }), "ScourgeStrike", 4)
end)

test("a leftover death rune that no Scourge Strike needs goes to Blood Strike", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, 9, 7, 9, 7, 9), cooldowns = busy() }), "BloodStrike")
end)

test("runes that come back during the global cooldown count as ready", function()
	nextIs(fight({ gcd = 1.5, runes = runes(9, 9, 1, 9, 1, 9) }), "ScourgeStrike", 1.5)
end)

-- Runic power ---------------------------------------------------------------

test("no runes: Death Coil", function()
	nextIs(fight({ rp = 50, runes = runes(9, 9, 9, 9, 9, 9), cooldowns = busy() }), "DeathCoil")
end)

test("runic power about to overflow: Death Coil before Scourge Strike", function()
	nextIs(fight({ rp = 90, cooldowns = busy() }), "DeathCoil")
end)

test("a bigger runic power bar does not overflow as early", function()
	nextIs(fight({ rp = 90, rpMax = 130, cooldowns = busy() }), "ScourgeStrike")
end)

test("Gargoyle nearly ready: save runic power for it", function()
	nextIs(fight({ rp = 45, runes = runes(9, 9, 9, 9, 9, 9),
		cooldowns = busy({ SummonGargoyle = 5, HornOfWinter = 0 }) }), "HornOfWinter")
end)

test("Gargoyle nearly ready: Death Coil is fine if 60 runic power remains", function()
	nextIs(fight({ rp = 100, rpMax = 130, runes = runes(9, 9, 9, 9, 9, 9),
		cooldowns = busy({ SummonGargoyle = 5 }) }), "DeathCoil")
end)

test("Horn of Winter fills an empty moment", function()
	nextIs(fight({ rp = 20, runes = runes(9, 9, 9, 9, 9, 9), cooldowns = busy({ HornOfWinter = 0 }) }), "HornOfWinter")
end)

-- Cooldowns and pet ---------------------------------------------------------

test("Gargoyle ready with 60 runic power", function()
	nextIs(fight({ rp = 60 }), "SummonGargoyle")
end)

test("no Gargoyle when cooldowns are switched off", function()
	nextIs(fight({ rp = 60, cds = false }), "ScourgeStrike")
end)

test("no Gargoyle before the fight starts", function()
	nextIs(fight({ rp = 60, inCombat = false }), "ScourgeStrike")
end)

test("Blood Tap is saved for Ghoul Frenzy", function()
	nextIs(fight({ rp = 50, runes = runes(8, 8, 8, 8, 8, 8), cooldowns = busy({ BloodTap = 0 }) }), "DeathCoil")
end)

test("Blood Tap is an extra rune when Ghoul Frenzy is off or the ghoul is dead", function()
	local spent = { runes = runes(8, 8, 8, 8, 8, 8), cooldowns = busy({ BloodTap = 0, RaiseDead = 60 }) }
	spent.useFrenzy = false
	nextIs(fight(spent), "BloodTap")
	spent.useFrenzy, spent.pet = true, false
	nextIs(fight(spent), "BloodTap")
end)

test("Empower Rune Weapon when every rune is spent", function()
	nextIs(fight({ runes = runes(8, 8, 8, 8, 8, 8), cooldowns = busy({ EmpowerRuneWeapon = 0 }) }), "EmpowerRuneWeapon")
end)

test("Gargoyle: Empower Rune Weapon as soon as Scourge Strike has to wait", function()
	local waiting = runes(8, 8, 3, 8, 3, 8)
	local tapped = runes({ 0, DEATH }, 8, 3, 8, 8, 8) -- the death rune waits for its partner
	local function with(gargoyle, list, rp)
		return fight({ runes = list, rp = rp or 15, cooldowns = busy({ EmpowerRuneWeapon = 0, SummonGargoyle = gargoyle }) })
	end
	nextIs(with(170, waiting), "EmpowerRuneWeapon")
	nextIs(with(170, tapped), "EmpowerRuneWeapon")
	ne(E.Next(with(140, tapped)), "EmpowerRuneWeapon") -- the Gargoyle has left
	ne(E.Next(with(170, tapped, 90)), "EmpowerRuneWeapon") -- power would overflow
	ne(E.Next(with(170, runes({ 0, DEATH }, 8, 1, 8, 8, 8))), "EmpowerRuneWeapon")
end)

test("no Empower Rune Weapon when runes are about to return", function()
	nextIs(fight({ runes = runes(8, 8, 1, 8, 1, 8), cooldowns = busy({ EmpowerRuneWeapon = 0 }) }), "ScourgeStrike", 1)
end)

test("Ghoul Frenzy never takes an unholy rune", function()
	nextIs(fight({ frenzy = 0 }), "ScourgeStrike")
	nextIs(fight({ frenzy = 0, runes = runes({ 0, DEATH }, 9, 0, 9, 0, 9) }), "ScourgeStrike")
end)

test("a death rune in the first slot pays for Ghoul Frenzy", function()
	nextIs(fight({ frenzy = 0, runes = runes({ 0, DEATH }, 9, 9, 9, 0, 9) }), "GhoulFrenzy")
	nextIs(fight({ frenzy = 20, runes = runes({ 0, DEATH }, 9, 9, 9, 0, 9) }), "ScourgeStrike")
end)

test("Ghoul Frenzy missing and the first rune spent: Blood Tap, then Ghoul Frenzy", function()
	local q = E.Queue(fight({ frenzy = 0, runes = runes(8, 8, 8, 8, 8, 8), cooldowns = busy({ BloodTap = 0 }) }), 2)
	eq(q[1].key, "BloodTap")
	eq(q[2].key, "GhoulFrenzy")
	eq(q[2].wait, 0)
end)

test("no Blood Tap for Ghoul Frenzy while Death and Decay needs the runes", function()
	nextIs(fight({ aoe = true, frenzy = 0, rp = 50, runes = runes(8, 2, 0, 9, 0, 9),
		cooldowns = busy({ BloodTap = 0 }) }), "DeathCoil")
end)

test("Ghoul Frenzy switched off", function()
	nextIs(fight({ frenzy = 0, useFrenzy = false, runes = runes({ 0, DEATH }, 9, 9, 9, 0, 9) }), "ScourgeStrike")
end)

test("ghoul dead: Raise Dead, and no Frenzy", function()
	nextIs(fight({ pet = false, frenzy = 0 }), "RaiseDead")
	nextIs(fight({ pet = false, frenzy = 0, cooldowns = { RaiseDead = 60 } }), "ScourgeStrike")
end)

test("ghoul dead but nothing to raise it with: carry on", function()
	nextIs(fight({ pet = false, frenzy = 0, canRaise = false }), "ScourgeStrike")
end)

test("Empower Rune Weapon comes up in a real boss fight", function()
	local uses = 0
	for _, step in ipairs(E.Queue(fight({ ff = 0, bp = 0, desolation = 0, frenzy = 0 }), 40)) do
		if step.key == "EmpowerRuneWeapon" then uses = uses + 1 end
	end
	eq(uses, 1)
end)

-- Several targets -----------------------------------------------------------

test("AoE: spread diseases with Pestilence once the target has both", function()
	nextIs(fight({ aoe = true, undiseased = 3 }), "Pestilence")
	nextIs(fight({ aoe = true, undiseased = 3, ff = 0 }), "IcyTouch")
end)

test("AoE: no second Pestilence right after one that missed far enemies", function()
	nextIs(fight({ aoe = true, undiseased = 1, sincePestilence = 3 }), "DeathAndDecay")
end)

test("AoE: Death and Decay, then Scourge Strike, then Blood Boil", function()
	nextIs(fight({ aoe = true }), "DeathAndDecay")
	nextIs(fight({ aoe = true, cooldowns = { DeathAndDecay = 12 } }), "ScourgeStrike")
	nextIs(fight({ aoe = true, runes = runes(0, 0, 9, 9, 9, 9), cooldowns = { DeathAndDecay = 12 } }), "BloodBoil")
end)

test("AoE: Blood Boil takes a death rune, even one that Scourge Strike could use", function()
	local waiting = { runes = runes({ 0, DEATH }, 9, 5, 9, 3, 9), cooldowns = busy({ DeathAndDecay = 12 }) }
	nextIs(fight(waiting), "ScourgeStrike", 3)
	waiting.aoe = true
	nextIs(fight(waiting), "BloodBoil", 0)
end)

test("AoE: Blood Boil leaves the death rune that Death and Decay needs", function()
	nextIs(fight({ aoe = true, runes = runes({ 0, DEATH }, 9, 3, 9, 3, 9), cooldowns = busy({ DeathAndDecay = 3 }) }),
		"DeathAndDecay", 3)
end)

test("AoE: keep runes for Death and Decay when the blood rune is seconds away", function()
	nextIs(fight({ aoe = true, runes = runes(2, 9, 0, 9, 0, 9), cooldowns = busy() }), "DeathAndDecay", 2)
end)

test("Death and Decay on one target only when asked for", function()
	nextIs(fight({ dndSingle = true }), "DeathAndDecay")
end)

-- Before the pull -----------------------------------------------------------

test("before the pull: Bone Shield, then Horn of Winter, then Icy Touch", function()
	local pull = { inCombat = false, ff = 0, bp = 0, desolation = 0 }
	local function with(k, v) local c = {}; for a, b in pairs(pull) do c[a] = b end; if k then c[k] = v end; return fight(c) end
	nextIs(with("boneShield", false), "BoneShield")
	nextIs(with("strengthBuff", false), "HornOfWinter")
	nextIs(with(), "IcyTouch")
end)

-- Whole sequences -----------------------------------------------------------

test("opener runs diseases, Desolation, Scourge Strike and into Gargoyle", function()
	local q = E.Queue(fight({ ff = 0, bp = 0, desolation = 0 }), 6)
	local got = {}
	for i, step in ipairs(q) do got[i] = step.key end
	eq(table.concat(got, " "), "IcyTouch PlagueStrike BloodStrike ScourgeStrike BloodStrike SummonGargoyle")
end)

test("blood runes spent on Blood Strike return as death runes", function()
	local s = fight({ runes = runes(0, 0, 9, 9, 9, 9), cooldowns = busy(),
		ff = 21, bp = 21, desolation = 20 })
	local q = E.Queue(s, 5)
	-- Two Blood Strikes, then the two frost/unholy pairs, then the death pair.
	local got = {}
	for i, step in ipairs(q) do got[i] = step.key end
	eq(table.concat(got, " "), "BloodStrike BloodStrike ScourgeStrike ScourgeStrike ScourgeStrike")
end)

test("a spell that is not learned is never suggested", function()
	local s = fight()
	s.known.ScourgeStrike = nil
	local q = E.Queue(s, 5)
	eq(#q, 5)
	for _, step in ipairs(q) do ne(step.key, "ScourgeStrike") end
end)

test("looking ahead leaves the live state untouched", function()
	local s = fight({ rp = 60, ff = 0, bp = 0 })
	eq(#E.Queue(s, 5), 5)
	eq(s.rp, 60)
	eq(s.ff, 0)
	eq(s.runes[5].ready, 0)
	eq(s.cooldowns.SummonGargoyle, nil)
end)

test("diseases last 21 seconds with Epidemic, so they are not refreshed early", function()
	local q = E.Queue(fight({ ff = 0, bp = 0, cooldowns = busy(), frenzy = 60 }), 30)
	local casts = {}
	for _, step in ipairs(q) do if step.key == "IcyTouch" then casts[#casts + 1] = step.wait end end
	if casts[2] < 15 then error("second Icy Touch after " .. casts[2] .. " seconds") end
end)

-- The countdown to the pull ---------------------------------------------------

-- "Spell wait" for every step. pull: seconds left, and what else is special.
local function countdown(left, pull, changes)
	local s = fight({ inCombat = false, ff = 0, bp = 0 })
	for k, v in pairs(changes or {}) do s[k] = v end
	pull = pull or {}
	local steps = {}
	for i, step in ipairs(E.Pull(s, {
		left = left, busy = pull.busy or 0, army = pull.army ~= false, potion = pull.potion ~= false,
	})) do steps[i] = string.format("%s %g", step.key, step.wait) end
	return table.concat(steps, ", ")
end

test("pull: Army 8, Horn of Winter 2.5 and the potion 1 second before it", function()
	eq(countdown(10), "ArmyOfTheDead 2, HornOfWinter 7.5, Potion 9, IcyTouch 10")
end)

test("pull: a step that was done disappears", function()
	eq(countdown(6, { busy = 2 }, { cooldowns = { ArmyOfTheDead = 598 } }), "HornOfWinter 3.5, Potion 5, IcyTouch 6")
	eq(countdown(2, {}, { cooldowns = { ArmyOfTheDead = 594, HornOfWinter = 19.5 } }), "Potion 1, IcyTouch 2")
	eq(countdown(0.8, { potion = false }, { cooldowns = { ArmyOfTheDead = 592, HornOfWinter = 18 } }), "IcyTouch 0.8")
end)

test("pull: Army can be off, not learned, or without its runes", function()
	local without = "HornOfWinter 7.5, Potion 9, IcyTouch 10"
	eq(countdown(10, { army = false }), without)
	eq(countdown(10, {}, { runes = runes(5, 5, 0, 0, 0, 0) }), without)
	local s = fight({ inCombat = false })
	s.known.ArmyOfTheDead = nil
	eq(E.Pull(s, { left = 10, busy = 0, army = true, potion = true })[1].key, "HornOfWinter")
end)

test("pull: a late start still gets the whole Army in, or none", function()
	eq(countdown(6), "ArmyOfTheDead 0, HornOfWinter 4, Potion 5, IcyTouch 6")
	eq(countdown(3.9), "HornOfWinter 1.4, Potion 2.9, IcyTouch 3.9")
end)

test("pull: nothing interrupts Army while it is channelled", function()
	eq(countdown(2.4, { busy = 1.2 }, { cooldowns = { ArmyOfTheDead = 597 } }), "HornOfWinter 1.2, Potion 1.4, IcyTouch 2.4")
	eq(countdown(1, { busy = 1 }, { cooldowns = { ArmyOfTheDead = 597 } }), "IcyTouch 1")
end)

test("pull: the ghoul and Bone Shield come first", function()
	eq(countdown(20, {}, { pet = false, boneShield = false }),
		"RaiseDead 0, BoneShield 1.5, ArmyOfTheDead 12, HornOfWinter 17.5, Potion 19, IcyTouch 20")
	eq(countdown(8, {}, { boneShield = false }), "BoneShield 0, ArmyOfTheDead 1.5, HornOfWinter 5.5, Potion 7, IcyTouch 8")
end)

-- Army of the Dead in the fight ------------------------------------------------

test("Army is called once the target is known to live 40 seconds", function()
	nextIs(fight({ dying = 41, cooldowns = busy() }), "ArmyOfTheDead", 0)
	nextIs(fight({ dying = 39, cooldowns = busy() }), "ScourgeStrike")
	nextIs(fight({ dying = math.huge, cooldowns = busy() }), "ScourgeStrike") -- not known yet
	nextIs(fight({ dying = 200, aoe = true, cooldowns = busy({ DeathAndDecay = 12 }) }), "ArmyOfTheDead", 0)
end)

test("Army waits for Gargoyle, the diseases and Death and Decay", function()
	nextIs(fight({ dying = 200, rp = 60 }), "SummonGargoyle")
	nextIs(fight({ dying = 200, ff = 0, cooldowns = busy() }), "IcyTouch")
	nextIs(fight({ dying = 200, aoe = true, cooldowns = busy() }), "DeathAndDecay")
end)

test("no Army when it is off, without long cooldowns, out of combat, too far away or on cooldown", function()
	local function never(changes)
		changes.dying, changes.cooldowns = 200, changes.cooldowns or busy()
		for _, step in ipairs(E.Queue(fight(changes), 8)) do ne(step.key, "ArmyOfTheDead") end
	end
	never({ army = false })
	never({ cds = false })
	never({ inCombat = false })
	never({ melee = false, ff = 0, bp = 0 })
	never({ cooldowns = busy({ ArmyOfTheDead = 500 }) })
end)

test("Army is channelled for 4 seconds before the next spell", function()
	local q = E.Queue(fight({ dying = 200, rp = 40, cooldowns = busy() }), 2)
	eq(q[1].key, "ArmyOfTheDead")
	near(q[2].wait, 4)
end)

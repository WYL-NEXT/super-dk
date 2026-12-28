-- Frost rotation decisions, in the same style as engine_test.lua.

local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4
local E = SuperDK.Engine

local KNOWN = {
	"IcyTouch", "PlagueStrike", "BloodStrike", "Obliterate", "FrostStrike", "HowlingBlast",
	"DeathCoil", "DeathAndDecay", "BloodBoil", "Pestilence", "UnbreakableArmor",
	"EmpowerRuneWeapon", "HornOfWinter", "BloodTap", "RaiseDead", "ArmyOfTheDead",
}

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

-- Mid-fight on one boss, Glyphs of Disease and Frost Strike, extras on cooldown.
local function fight(changes)
	local s = {
		spec = "frost", gcd = 0, gcdLength = 1.5, inCombat = true, melee = true,
		runes = runes(0, 0, 0, 0, 0, 0), rp = 0, rpMax = 130,
		ff = 15, bp = 15, diseaseDuration = 15, km = 0, rime = 0,
		glyphDisease = true, frostStrikeCost = 32, deathRunes = true,
		desolation = 0, hasDesolation = false,
		pet = false, wantsPet = false, canRaise = true, frenzy = 0,
		boneShield = false, strengthBuff = true,
		enemies = 1, undiseased = 0, sincePestilence = 60, dying = math.huge,
		cooldowns = { UnbreakableArmor = 40, BloodTap = 40, EmpowerRuneWeapon = 200, RaiseDead = 100, HornOfWinter = 15 },
		known = {}, aoe = false, cds = true, shortCds = true, useFrenzy = true, dndSingle = false, army = true,
	}
	for _, key in ipairs(KNOWN) do s.known[key] = true end
	for k, v in pairs(changes or {}) do
		if k == "ready" then
			for _, key in ipairs(v) do s.cooldowns[key] = nil end
		else
			s[k] = v
		end
	end
	return s
end

local function nextIs(s, key, wait)
	local got, gotWait = E.Next(s)
	eq(got, key)
	if wait then near(gotWait, wait) end
end

local function sequence(s, count)
	local got = {}
	for i, step in ipairs(E.Queue(s, count)) do got[i] = step.key end
	return table.concat(got, " ")
end

local NO_RUNES = { 9, 9, 9, 9, 9, 9 }

-- Diseases ------------------------------------------------------------------

test("no diseases: Icy Touch, Plague Strike", function()
	eq(sequence(fight({ ff = 0, bp = 0 }), 2), "IcyTouch PlagueStrike")
end)

test("no diseases and a single death rune: Frost Fever matters more to frost", function()
	nextIs(fight({ ff = 0, bp = 0, runes = runes({ 0, DEATH }, 9, 9, 9, 9, 9) }), "IcyTouch")
end)

test("Glyph of Disease: Pestilence refreshes both diseases", function()
	nextIs(fight({ ff = 2, bp = 2 }), "Pestilence")
end)

test("a target that is about to die: no refresh, and no rune is kept for it", function()
	local last = { ff = 4, bp = 4, runes = runes({ 0, DEATH }, { 0, DEATH }, 8, 8, 8, 8) }
	ne(E.Next(fight(last)), "Obliterate")
	last.dying = 5
	nextIs(fight(last), "Obliterate")
	nextIs(fight({ ff = 2, bp = 2, dying = 7 }), "Pestilence")
	nextIs(fight({ ff = 2, bp = 2, dying = 5 }), "Obliterate")
	nextIs(fight({ ff = 2, bp = 2, dying = 5, glyphDisease = false }), "Obliterate")
	nextIs(fight({ ff = 2, bp = 2, dying = 5, aoe = true }), "Pestilence")
end)

test("no Glyph of Disease: Icy Touch and Plague Strike refresh them", function()
	nextIs(fight({ ff = 2, bp = 2.4, glyphDisease = false }), "IcyTouch")
	nextIs(fight({ bp = 2, glyphDisease = false }), "PlagueStrike")
end)

test("a disease that already dropped cannot be refreshed by Pestilence", function()
	nextIs(fight({ bp = 0 }), "PlagueStrike")
end)

test("the last blood rune is kept for the Pestilence refresh", function()
	nextIs(fight({ ff = 7, bp = 7, rp = 40, runes = runes(0, 8, 9, 9, 9, 9) }), "FrostStrike")
	nextIs(fight({ ff = 7, bp = 7, runes = runes(0, 8, 9, 9, 9, 9) }), "Pestilence")
end)

test("Obliterate does not eat the death rune that Pestilence needs", function()
	nextIs(fight({ ff = 5, bp = 5, runes = runes({ 0, DEATH }, 9, 0, 9, 9, 9) }), "Pestilence")
	nextIs(fight({ ff = 14, bp = 14, runes = runes({ 0, DEATH }, 9, 0, 9, 9, 9) }), "Obliterate")
end)

test("with the glyph, diseases never drop in a long fight", function()
	local touches, refreshes = 0, 0
	local q = E.Queue(fight({ ff = 0, bp = 0, ready = { "UnbreakableArmor", "BloodTap", "EmpowerRuneWeapon" } }), 80)
	eq(#q, 80)
	for _, step in ipairs(q) do
		if step.key == "IcyTouch" then touches = touches + 1 end
		if step.key == "Pestilence" then refreshes = refreshes + 1 end
	end
	eq(touches, 1)
	eq(refreshes >= 5, true)
end)

-- Main strikes and procs ----------------------------------------------------

test("everything up: Obliterate", function()
	nextIs(fight(), "Obliterate")
end)

test("Killing Machine: Frost Strike before Obliterate, if there is power for it", function()
	nextIs(fight({ km = 20, rp = 40 }), "FrostStrike")
	nextIs(fight({ km = 20, rp = 10 }), "Obliterate")
end)

test("Glyph of Frost Strike decides whether 35 runic power is enough", function()
	nextIs(fight({ km = 20, rp = 35 }), "FrostStrike")
	nextIs(fight({ km = 20, rp = 35, frostStrikeCost = 40 }), "Obliterate")
end)

test("Rime: free Howling Blast, even without runes", function()
	nextIs(fight({ rime = 10 }), "HowlingBlast")
	nextIs(fight({ rime = 10, runes = runes(unpack(NO_RUNES)) }), "HowlingBlast")
end)

test("a Rime proc is used once", function()
	eq(sequence(fight({ rime = 10 }), 2), "HowlingBlast Obliterate")
end)

test("no Howling Blast on one target without Rime", function()
	local q = E.Queue(fight(), 20)
	eq(#q, 20)
	for _, step in ipairs(q) do ne(step.key, "HowlingBlast") end
end)

test("only blood runes: Blood Strike", function()
	nextIs(fight({ runes = runes(0, 0, 9, 9, 9, 9) }), "BloodStrike")
end)

test("two death runes: Obliterate", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, { 0, DEATH }, 9, 9, 9, 9) }), "Obliterate")
end)

test("a leftover death rune that no Obliterate needs goes to Blood Strike", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, 9, 7, 9, 7, 9) }), "BloodStrike")
end)

test("a death rune whose partner is 3 seconds away waits for Obliterate", function()
	nextIs(fight({ runes = runes({ 0, DEATH }, { 3, DEATH }, 9, 9, 9, 9) }), "Obliterate", 3)
end)

test("runic power nearly full: Frost Strike before Blood Strike, not before Obliterate", function()
	nextIs(fight({ rp = 120, runes = runes(0, 0, 9, 9, 9, 9) }), "FrostStrike")
	nextIs(fight({ rp = 120 }), "Obliterate")
end)

test("no runes: Frost Strike, or Horn of Winter without power", function()
	nextIs(fight({ rp = 40, runes = runes(unpack(NO_RUNES)) }), "FrostStrike")
	nextIs(fight({ rp = 10, runes = runes(unpack(NO_RUNES)), ready = { "HornOfWinter" } }), "HornOfWinter")
end)

test("frost never suggests Death Coil", function()
	local q = E.Queue(fight({ rp = 130 }), 20)
	eq(#q, 20)
	for _, step in ipairs(q) do ne(step.key, "DeathCoil") end
end)

test("out of melee: Howling Blast reaches with Rime, Frost Strike does not", function()
	nextIs(fight({ melee = false, rime = 10, rp = 100 }), "HowlingBlast")
	nextIs(fight({ melee = false, rp = 100 }), "Obliterate")
end)

-- Cooldowns -----------------------------------------------------------------

test("Unbreakable Armor when ready, with Blood Tap paying for it", function()
	nextIs(fight({ ready = { "UnbreakableArmor" } }), "UnbreakableArmor")
	eq(sequence(fight({ ready = { "UnbreakableArmor", "BloodTap" } }), 2), "BloodTap UnbreakableArmor")
end)

test("Blood Tap is saved for Unbreakable Armor", function()
	nextIs(fight({ rp = 40, runes = runes(unpack(NO_RUNES)), ready = { "BloodTap" } }), "FrostStrike")
end)

test("without Unbreakable Armor, Blood Tap is simply an extra rune", function()
	local s = fight({ runes = runes(unpack(NO_RUNES)), ready = { "BloodTap" } })
	s.known.UnbreakableArmor = nil
	nextIs(s, "BloodTap")
end)

test("no Unbreakable Armor before the pull or with cooldowns off", function()
	nextIs(fight({ inCombat = false, ready = { "UnbreakableArmor" } }), "Obliterate")
	nextIs(fight({ shortCds = false, ready = { "UnbreakableArmor" } }), "Obliterate")
end)

test("Empower Rune Weapon when the runes are spent, only on worthy targets", function()
	local spent = { rp = 10, runes = runes(8, 8, 8, 8, 8, 8), ready = { "EmpowerRuneWeapon", "HornOfWinter" } }
	nextIs(fight(spent), "EmpowerRuneWeapon")
	spent.cds = false
	nextIs(fight(spent), "HornOfWinter")
end)

-- Unbreakable Armor is up, and Empower Rune Weapon is ready or was just used.
local function armor(changes)
	local s = fight(changes)
	s.cooldowns.UnbreakableArmor, s.cooldowns.EmpowerRuneWeapon = 55, changes.empower or 290
	return s
end

test("the burst rules need Empower Rune Weapon, one enemy and cooldowns on", function()
	nextIs(armor({ km = 10, rp = 50, empower = 0 }), "Obliterate")
	nextIs(armor({ km = 10, rp = 50, empower = 200 }), "FrostStrike")
	nextIs(armor({ km = 10, rp = 50, cds = false }), "FrostStrike")
	local aoe = armor({ km = 10, rp = 50, aoe = true })
	aoe.cooldowns.DeathAndDecay, aoe.cooldowns.HowlingBlast = 20, 8
	nextIs(aoe, "FrostStrike")
end)

test("burst: Obliterate goes before Killing Machine", function()
	nextIs(armor({ km = 10, rp = 50 }), "Obliterate")
	nextIs(armor({ km = 10, rp = 50, runes = runes(9, 9, 9, 9, 9, 9) }), "FrostStrike")
	nextIs(fight({ km = 10, rp = 50 }), "FrostStrike")
end)

test("burst: the last death runes go to Obliterate while the diseases have time left", function()
	local last = runes({ 0, DEATH }, { 0, DEATH }, 8, 8, 8, 8)
	nextIs(armor({ runes = last, ff = 9, bp = 9 }), "Obliterate")
	ne(E.Next(armor({ runes = last, ff = 4, bp = 4 })), "Obliterate")
	ne(E.Next(fight({ runes = last, ff = 9, bp = 9 })), "Obliterate")
end)

test("burst: spend the last blood rune, then Empower Rune Weapon", function()
	local last = runes({ 9, DEATH }, 0, 6, 6, 6, 6)
	eq(sequence(armor({ empower = 0, rp = 40, runes = last }), 3), "Pestilence EmpowerRuneWeapon Obliterate")
	eq(sequence(armor({ empower = 0, rp = 40, runes = last, glyphDisease = false }), 2), "BloodStrike EmpowerRuneWeapon")
	-- a death rune is what the next Obliterate needs: it is not thrown away
	nextIs(armor({ empower = 0, rp = 40, runes = runes({ 9, DEATH }, { 0, DEATH }, 6, 6, 6, 6) }), "EmpowerRuneWeapon")
end)

test("burst: no Empower Rune Weapon when it would be wasted or is not wanted", function()
	local last = runes({ 9, DEATH }, 9, 6, 6, 6, 6)
	nextIs(armor({ empower = 0, rp = 40, runes = last }), "EmpowerRuneWeapon")
	ne(E.Next(armor({ empower = 0, rp = 110, runes = last })), "EmpowerRuneWeapon") -- power would overflow
	ne(E.Next(armor({ empower = 0, rp = 40, runes = last, cds = false })), "EmpowerRuneWeapon")
	nextIs(armor({ empower = 0, rp = 10, runes = runes({ 9, DEATH }, 9, 1, 6, 1, 6) }), "Obliterate", 1)
end)

test("Raise Dead as an extra on bosses, when there is something to raise", function()
	local s = { runes = runes(unpack(NO_RUNES)), rp = 40, ready = { "RaiseDead" } }
	nextIs(fight(s), "RaiseDead")
	s.canRaise = false
	nextIs(fight(s), "FrostStrike")
	s.canRaise, s.cds = true, false
	nextIs(fight(s), "FrostStrike")
end)

-- Several targets and the pull ----------------------------------------------

test("AoE: spread, Death and Decay, Howling Blast, Obliterate, Blood Boil", function()
	nextIs(fight({ aoe = true, undiseased = 3 }), "Pestilence")
	nextIs(fight({ aoe = true }), "DeathAndDecay")
	local function later(extra)
		local s = fight({ aoe = true })
		s.cooldowns.DeathAndDecay = 20
		for k, v in pairs(extra) do s[k] = v end
		return s
	end
	nextIs(later({}), "HowlingBlast")
	local s = later({})
	s.cooldowns.HowlingBlast = 6
	nextIs(s, "Obliterate")
	nextIs(later({ runes = runes(0, 0, 9, 9, 9, 9) }), "BloodBoil")
end)

test("AoE: Death and Decay leaves the rune that keeps the diseases up", function()
	local touches = 0
	local q = E.Queue(fight({ aoe = true, undiseased = 3, ff = 0, bp = 0, rp = 10,
		ready = { "UnbreakableArmor", "BloodTap", "EmpowerRuneWeapon", "RaiseDead", "HornOfWinter" } }), 80)
	eq(#q, 80)
	for _, step in ipairs(q) do if step.key == "IcyTouch" then touches = touches + 1 end end
	eq(touches, 1)
end)

-- With two enemies one Obliterate is worth more than Howling Blast on both,
-- unless Killing Machine makes that a critical hit.
local function pack(enemies, changes)
	local s = fight(changes)
	s.aoe, s.enemies, s.cooldowns.DeathAndDecay = true, enemies, changes.decay or 20
	return s
end

test("two enemies: Howling Blast only with a proc, otherwise Obliterate", function()
	nextIs(pack(2, {}), "Obliterate")
	nextIs(pack(3, {}), "HowlingBlast")
	nextIs(pack(2, { km = 10, rp = 50 }), "HowlingBlast")
	nextIs(pack(2, { rime = 10 }), "HowlingBlast")
	nextIs(pack(2, { undiseased = 1 }), "Pestilence")
end)

test("two enemies: Blood Strike for the leftover blood runes, Blood Boil for more", function()
	local blood = { runes = runes(0, 0, 9, 9, 9, 9) }
	nextIs(pack(2, blood), "BloodStrike")
	nextIs(pack(3, blood), "BloodBoil")
end)

test("two enemies: Death and Decay when it is free, but no runes are saved for it", function()
	nextIs(pack(2, { decay = 0 }), "DeathAndDecay")
	local last = { decay = 3, runes = runes(0, 0, 0, 9, 0, 9) }
	nextIs(pack(2, last), "Obliterate")
	ne(E.Next(pack(3, last)), "Obliterate")
end)

test("AoE: without a count, as in forced AoE mode, it plays for many", function()
	nextIs(pack(1, {}), "HowlingBlast")
end)

test("AoE: Killing Machine goes into Howling Blast", function()
	local s = fight({ aoe = true, km = 20, rp = 60 })
	s.cooldowns.DeathAndDecay = 20
	nextIs(s, "HowlingBlast")
end)

test("before the pull: Horn of Winter, then Icy Touch", function()
	local pull = { inCombat = false, ff = 0, bp = 0, strengthBuff = false, ready = { "HornOfWinter" } }
	eq(sequence(fight(pull), 2), "HornOfWinter IcyTouch")
end)

test("opener", function()
	eq(sequence(fight({ ff = 0, bp = 0, ready = { "UnbreakableArmor", "BloodTap" } }), 7),
		"IcyTouch PlagueStrike BloodTap UnbreakableArmor Obliterate FrostStrike Pestilence")
end)

-- Army of the Dead --------------------------------------------------------------

test("Army is called once the target is known to live 40 seconds", function()
	nextIs(fight({ dying = 41 }), "ArmyOfTheDead", 0)
	nextIs(fight({ dying = 39 }), "Obliterate")
	nextIs(fight(), "Obliterate")
	nextIs(fight({ dying = 200, army = false }), "Obliterate")
end)

test("Army leaves the rune that Pestilence needs, and the diseases come first", function()
	nextIs(fight({ dying = 200, ff = 0 }), "IcyTouch")
	nextIs(fight({ dying = 200, ff = 7, bp = 7, runes = runes(0, 9, 0, 9, 0, 9) }), "Obliterate")
	nextIs(fight({ dying = 200, ff = 7, bp = 7 }), "ArmyOfTheDead", 0) -- there is a second one
end)

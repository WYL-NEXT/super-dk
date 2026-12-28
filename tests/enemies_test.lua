-- Counting nearby enemies from the combat log.

local ME, TANK, HEALER = "me", "tank", "healer"
local FRIEND, FOE = 0x511, 0xa48 -- unit flags as the 3.3.5 combat log sends them
local BLOOD_PLAGUE, FROST_FEVER, SCOURGE_STRIKE = 55078, 55095, 55271
local WANDERING_PLAGUE, DEATH_AND_DECAY = 50526, 52212

local function tracker() return SuperDK.Enemies.New(ME) end
local function iHit(t, now, mob, spell)
	t:OnEvent(now, "SPELL_DAMAGE", ME, FRIEND, mob, FOE, spell or SCOURGE_STRIKE)
end
local function mobSwings(t, now, mob, victim)
	t:OnEvent(now, "SWING_DAMAGE", mob, FOE, victim, FRIEND)
end

test("the current target counts even before anything happens", function()
	eq(tracker():Count(0, "a", nil), 1)
	eq(tracker():Count(0, nil, nil), 0)
end)

test("enemies I damage count for five seconds", function()
	local t = tracker()
	iHit(t, 10, "a"); iHit(t, 10, "b"); iHit(t, 12, "c")
	eq(t:Count(14, "a", nil), 3)
	eq(t:Count(16, "a", nil), 2)
	eq(t:Count(30, "a", nil), 1)
end)

test("a pack beating on the same tank counts before I hit it", function()
	local t = tracker()
	mobSwings(t, 10, "a", TANK); mobSwings(t, 10, "b", TANK); mobSwings(t, 10, "c", TANK)
	eq(t:Count(11, "a", TANK), 3)
end)

test("an enemy fighting somebody else does not count", function()
	local t = tracker()
	mobSwings(t, 10, "a", TANK); mobSwings(t, 10, "far", HEALER)
	eq(t:Count(11, "a", TANK), 1)
end)

test("missed swings count too", function()
	local t = tracker()
	t:OnEvent(10, "SWING_MISSED", "b", FOE, TANK, FRIEND)
	eq(t:Count(11, "a", TANK), 2)
end)

test("dead enemies stop counting at once", function()
	local t = tracker()
	iHit(t, 10, "a"); iHit(t, 10, "b")
	t:OnEvent(11, "UNIT_DIED", nil, 0, "b", FOE)
	eq(t:Count(11, "a", nil), 1)
end)

test("friendly units never count", function()
	local t = tracker()
	t:OnEvent(10, "SPELL_DAMAGE", ME, FRIEND, TANK, FRIEND, SCOURGE_STRIKE)
	t:OnEvent(10, "SWING_DAMAGE", HEALER, FRIEND, TANK, FRIEND)
	eq(t:Count(11, "a", TANK), 1)
end)

test("damage by other players does not count", function()
	local t = tracker()
	t:OnEvent(10, "SPELL_DAMAGE", HEALER, FRIEND, "far", FOE, 1)
	eq(t:Count(11, "a", TANK), 1)
end)

test("enemies without my Blood Plague, not counting the target", function()
	local t = tracker()
	iHit(t, 10, "a"); iHit(t, 10, "b"); iHit(t, 10, "c")
	eq(t:Undiseased(11, "a", nil), 2)
	t:OnEvent(11, "SPELL_AURA_APPLIED", ME, FRIEND, "b", FOE, BLOOD_PLAGUE)
	eq(t:Undiseased(11, "a", nil), 1)
	t:OnEvent(12, "SPELL_AURA_REMOVED", ME, FRIEND, "b", FOE, BLOOD_PLAGUE)
	eq(t:Undiseased(12, "a", nil), 2)
end)

test("another death knight's Blood Plague is not mine", function()
	local t = tracker()
	iHit(t, 10, "b")
	t:OnEvent(10, "SPELL_AURA_APPLIED", HEALER, FRIEND, "b", FOE, BLOOD_PLAGUE)
	eq(t:Undiseased(11, "a", nil), 1)
end)

-- After a target swap the old enemy keeps ticking, wherever it stands.
local FAR_AWAY = { SPELL_PERIODIC_DAMAGE = { FROST_FEVER, BLOOD_PLAGUE }, SPELL_DAMAGE = { WANDERING_PLAGUE } }

test("a diseased enemy that fights somebody else does not count", function()
	for event, spells in pairs(FAR_AWAY) do
		for _, spell in ipairs(spells) do
			local t = tracker()
			iHit(t, 10, "old")
			for now = 11, 30 do
				mobSwings(t, now, "old", HEALER)
				t:OnEvent(now, event, ME, FRIEND, "old", FOE, spell)
				mobSwings(t, now, "new", TANK)
				iHit(t, now, "new")
			end
			eq(t:Count(30, "new", TANK), 1)
			eq(t:Undiseased(30, "new", TANK), 0)
		end
	end
end)

test("a diseased enemy counts when nothing says that it is elsewhere", function()
	local t = tracker()
	t:OnEvent(10, "SPELL_PERIODIC_DAMAGE", ME, FRIEND, "caster", FOE, FROST_FEVER)
	t:OnEvent(10, "SPELL_PERIODIC_DAMAGE", ME, FRIEND, "biter", FOE, FROST_FEVER)
	mobSwings(t, 10, "biter", TANK)
	eq(t:Count(11, "a", TANK), 3)
	eq(t:Count(11, "a", nil), 3)
	eq(t:Count(16, "a", TANK), 1)
end)

test("an enemy that my area damage hits counts, whoever it fights", function()
	local t = tracker()
	mobSwings(t, 10, "b", HEALER)
	t:OnEvent(10, "SPELL_PERIODIC_DAMAGE", ME, FRIEND, "b", FOE, FROST_FEVER)
	iHit(t, 10, "b", DEATH_AND_DECAY)
	eq(t:Count(11, "a", TANK), 2)
end)

test("remembers when Pestilence was last cast", function()
	local t = tracker()
	eq(t:SincePestilence(100) > 60, true)
	t:OnEvent(100, "SPELL_CAST_SUCCESS", ME, FRIEND, "a", FOE, 50842)
	near(t:SincePestilence(103), 3)
end)

test("long raids do not pile up old enemies", function()
	local t = tracker()
	for i = 1, 500 do
		iHit(t, i, "mob" .. i)
		mobSwings(t, i, "mob" .. i, TANK)
		t:OnEvent(i, "SPELL_PERIODIC_DAMAGE", ME, FRIEND, "mob" .. i, FOE, FROST_FEVER)
	end
	t:Count(1000, "a", nil)
	local left = 0
	for _, list in ipairs({ t.hit, t.sick, t.swing, t.victim }) do
		for _ in pairs(list) do left = left + 1 end
	end
	eq(left, 0)
end)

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

-- When the target dies ---------------------------------------------------------

-- Health drops from `from` by `rate` per second, looked at every 0.1 seconds.
local function drop(t, start, seconds, mob, from, rate)
	local left
	for i = 0, seconds * 10 do left = t:TimeToDie(start + i / 10, mob, from - rate * i / 10) end
	return left
end

test("time to die follows from how fast the health drops", function()
	near(drop(tracker(), 0, 10, "a", 1, 0.02), 40)
	near(drop(tracker(), 0, 10, "a", 0.3, 0.02), 5)
end)

test("time to die forgets how it was more than ten seconds ago", function()
	local t = tracker()
	drop(t, 0, 60, "a", 1, 0.001)
	local left = drop(t, 60.1, 12, "a", 0.94, 0.02)
	eq(left > 33 and left < 37, true) -- 0.70 left at 0.02 a second
end)

test("health in whole percents is good enough", function()
	local t, left = tracker()
	for i = 0, 150 do left = t:TimeToDie(i / 10, "a", math.ceil(20 - i / 10) / 100) end
	eq(left > 3.5 and left < 7, true) -- really 5
end)

test("time to die is unknown at first, after a swap, and when nothing happens", function()
	local t = tracker()
	eq(drop(t, 0, 2, "a", 1, 0.1), math.huge)
	eq(drop(t, 2, 5, "a", 0.8, 0.1) < 10, true)
	eq(drop(t, 7, 2, "b", 0.5, 0.1), math.huge)
	eq(drop(tracker(), 0, 20, "a", 1, 0), math.huge)
	eq(drop(tracker(), 0, 20, "a", 0.1, -0.01), math.huge) -- healed
	eq(tracker():TimeToDie(0, nil, 0), math.huge)
end)

test("time at full health, before the fight, does not count", function()
	local t = tracker()
	eq(drop(t, 0, 9, "a", 1, 0), math.huge)
	near(drop(t, 9, 4, "a", 1, 0.02), 46)
end)

test("a pause between two looks starts the measuring again", function()
	local t = tracker()
	drop(t, 0, 10, "a", 1, 0.05)
	eq(t:TimeToDie(100, "a", 0.4), math.huge)
end)

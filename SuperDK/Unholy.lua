-- Unholy PvE priorities. Diseases are refreshed with Icy Touch and Plague
-- Strike; Pestilence only spreads them.

local E = SuperDK.Engine
local usable, free, cooldown = E.usable, E.free, E.cooldown

local GARGOYLE_POOL = 10 -- start saving runic power this long before Gargoyle
local GARGOYLE_HERE = 150 -- it stays for the first 30 seconds of its cooldown

local function mayDeathCoil(s)
	if not usable(s, "DeathCoil") then return false end
	local saving = s.cds and s.known.SummonGargoyle and cooldown(s, "SummonGargoyle") <= GARGOYLE_POOL
	return not saving or s.rp - 40 >= 60
end

local function unholyRuneReady(s)
	for _, rune in ipairs(s.runes) do
		if rune.type == E.UNHOLY and rune.ready <= E.SOON then return true end
	end
	return false
end

-- Ghoul Frenzy is paid with a death rune from the first blood slot, never with
-- an unholy rune: those are worth more in Scourge Strike. The game spends a
-- ready unholy rune first, so it has to wait until there is none. Blood Tap
-- brings the first slot back as a death rune when it is spent.
local function frenzy(s, reserved)
	if s.frenzy > 1 then return nil end
	local slot = s.runes[1]
	if slot.ready > E.SOON then
		local decaySoon = #reserved > 0
		if s.inCombat and not decaySoon and usable(s, "BloodTap") then return "BloodTap" end
	elseif slot.type == E.DEATH and not unholyRuneReady(s) and free(s, "GhoulFrenzy", reserved) then
		return "GhoulFrenzy"
	end
	return nil
end

function E.priorities.unholy(s)
	if s.wantsPet and E.shouldRaiseDead(s) then return "RaiseDead" end
	if not s.inCombat then
		if not s.boneShield and usable(s, "BoneShield") then return "BoneShield" end
		if not s.strengthBuff and usable(s, "HornOfWinter") then return "HornOfWinter" end
	end
	if s.inCombat and s.cds and usable(s, "SummonGargoyle") then return "SummonGargoyle" end

	local disease = E.disease(s, "ScourgeStrike")
	if disease then return disease end
	if E.shouldSpread(s) then return "Pestilence" end

	local reserved = {}
	if s.aoe or s.dndSingle then
		if usable(s, "DeathAndDecay") then return "DeathAndDecay" end
		E.reserveDecay(s, reserved)
	end

	if E.shouldCallArmy(s, reserved) then return "ArmyOfTheDead" end
	if s.hasDesolation and s.desolation <= E.REFRESH and free(s, "BloodStrike", reserved) then return "BloodStrike" end
	local useFrenzy = s.useFrenzy and s.pet and s.known.GhoulFrenzy
	local buff = useFrenzy and frenzy(s, reserved)
	if buff then return buff end
	if E.powerFull(s, "ScourgeStrike") and mayDeathCoil(s) then return "DeathCoil" end
	if free(s, "ScourgeStrike", reserved) then return "ScourgeStrike" end

	-- On several enemies Blood Boil may also take the death runes that a later
	-- Scourge Strike could use.
	if s.aoe then
		if free(s, "BloodBoil", reserved) then return "BloodBoil" end
	elseif E.filler(s, "BloodStrike", reserved, "ScourgeStrike") then
		return "BloodStrike"
	end
	if not useFrenzy and s.inCombat and E.bloodRuneOnCooldown(s) and usable(s, "BloodTap") then return "BloodTap" end
	local burst = cooldown(s, "SummonGargoyle") > GARGOYLE_HERE
	if E.shouldEmpower(s, "ScourgeStrike", burst) then return "EmpowerRuneWeapon" end
	if mayDeathCoil(s) then return "DeathCoil" end
	if not s.boneShield and free(s, "BoneShield", reserved) then return "BoneShield" end
	if usable(s, "HornOfWinter") then return "HornOfWinter" end
	return nil
end

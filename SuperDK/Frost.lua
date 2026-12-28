-- Frost PvE priorities. With Glyph of Disease, Pestilence refreshes the
-- diseases, so a blood or death rune is always kept for it. Without the glyph
-- they are refreshed with Icy Touch and Plague Strike.

local E = SuperDK.Engine
local usable, free = E.usable, E.free
local min, max = math.min, math.max

local PESTILENCE_COST = { E.BLOOD }
local ARMOR_UP = 40 -- Unbreakable Armor lasts for the first 20 seconds of its cooldown
local EMPOWERED = 280 -- Empower Rune Weapon was used in the last 20 seconds
local ENOUGH = 5 -- with this many seconds left on the diseases, a burst takes their rune

local function disease(s)
	if E.isDying(s) then return nil end
	local left = min(s.ff, s.bp)
	if s.glyphDisease and left > 0 then
		if left > E.REFRESH then return nil end
		if usable(s, "Pestilence") then return "Pestilence" end
		if E.payWait(s.runes, PESTILENCE_COST) < left then return nil end -- it will be in time
	end
	return E.disease(s, "Obliterate")
end

-- Blood Tap does nothing when both blood runes are ready death runes.
local function canTap(s)
	for _, rune in ipairs(s.runes) do
		if rune.base == E.BLOOD and (rune.type == E.BLOOD or rune.ready > E.SOON) then
			return s.inCombat and usable(s, "BloodTap")
		end
	end
	return false
end

-- One Unbreakable Armor in five has Empower Rune Weapon with it, usually the first:
-- then as many Obliterates as possible have to fit in. Not in AoE, where diseases
-- and area damage are worth more.
local function isBurst(s)
	if s.aoe or not s.cds or E.cooldown(s, "UnbreakableArmor") <= ARMOR_UP then return false end
	local left = E.cooldown(s, "EmpowerRuneWeapon")
	return s.known.EmpowerRuneWeapon and (left <= E.SOON or left > EMPOWERED)
end

function E.priorities.frost(s)
	if not s.inCombat and not s.strengthBuff and usable(s, "HornOfWinter") then return "HornOfWinter" end

	local wanted = disease(s)
	if wanted then return wanted end
	if E.shouldSpread(s) then return "Pestilence" end

	local left = min(s.ff, s.bp)
	local reserved = {}
	local refreshes = s.glyphDisease and left > 0 and not E.isDying(s)
	if refreshes then
		reserved[1] = { PESTILENCE_COST, max(0, left - 1) }
	end
	-- Two enemies are not enough for all of the AoE spells: measured with
	-- tests/dps.py, strikes on one of them are worth more than the weaker ones.
	local many = s.aoe and s.enemies ~= 2
	if s.aoe and free(s, "DeathAndDecay", reserved) then return "DeathAndDecay" end
	if many then E.reserveDecay(s, reserved) end
	if E.shouldCallArmy(s, reserved) then return "ArmyOfTheDead" end

	-- Blood Tap pays for Unbreakable Armor, so it is saved for that.
	local useArmor = s.shortCds and s.known.UnbreakableArmor
	if useArmor and s.inCombat and E.cooldown(s, "UnbreakableArmor") <= E.SOON then
		if canTap(s) then return "BloodTap" end
		if free(s, "UnbreakableArmor", reserved) then return "UnbreakableArmor" end
	end

	if s.rime > 0 and usable(s, "HowlingBlast") then return "HowlingBlast" end
	if (many or s.aoe and s.km > 0) and free(s, "HowlingBlast", reserved) then return "HowlingBlast" end
	local burst = isBurst(s)
	if burst and free(s, "Obliterate", left > ENOUGH and {} or reserved) then return "Obliterate" end
	if s.km > 0 and usable(s, "FrostStrike") then return "FrostStrike" end
	if free(s, "Obliterate", reserved) then return "Obliterate" end
	if E.powerFull(s, "Obliterate") and usable(s, "FrostStrike") then return "FrostStrike" end
	if refreshes and left <= E.HOLD and usable(s, "Pestilence") then return "Pestilence" end

	-- The last blood rune first: it comes back as a death rune, which makes a third
	-- Obliterate out of the six runes.
	if burst and E.shouldEmpower(s, "Obliterate", true) then
		local spender = s.glyphDisease and "Pestilence" or "BloodStrike"
		if usable(s, spender, true) then return spender end
		return "EmpowerRuneWeapon"
	end

	local filler = many and "BloodBoil" or "BloodStrike"
	if E.filler(s, filler, reserved, "Obliterate") then return filler end
	if E.shouldEmpower(s, "Obliterate") then return "EmpowerRuneWeapon" end
	if not useArmor and E.bloodRuneOnCooldown(s) and canTap(s) then return "BloodTap" end
	if s.inCombat and s.cds and E.shouldRaiseDead(s) then return "RaiseDead" end
	if usable(s, "FrostStrike") then return "FrostStrike" end
	if usable(s, "HornOfWinter") then return "HornOfWinter" end

	-- The blood rune is reserved and there is nothing else to press: refresh the
	-- diseases early instead of standing still.
	if s.glyphDisease and left > 0 and usable(s, "Pestilence", true) then return "Pestilence" end
	return nil
end

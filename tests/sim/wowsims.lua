-- wowsims' own rotations as players of the simulated fight. They exist only to
-- prove the simulator: `dps.py --verify` compares the results with the ones
-- wowsims got from the same rotations.
--
-- Copied line by line from ui/deathknight/apls/*.apl.json (commit 563e4a0, MIT
-- licence). Lines that cannot do anything for an orc, and lines that are hidden
-- there, are left out.

Sim = Sim or {}
Sim.wowsims = {}

local min, max = math.min, math.max
local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4
local LEFT_BLOOD, RIGHT_BLOOD, LEFT_FROST, RIGHT_FROST = 1, 2, 5, 6
local EPSILON = 1e-6
local LOOK_AGAIN = 0.05 -- core/apl.go

-- What a rotation can ask (core/apl_values_*.go) ---------------------------------

local function remaining(f) return f.length - f.now end
local function cooldown(f, key) return max(0, (f.cooldownEnd[key] or 0) - f.now) end
local function up(f, aura) return f.auras[aura] ~= nil end
local function ff(f) return f:diseaseLeft(f.targets[1], "ff") end
local function bp(f) return f:diseaseLeft(f.targets[1], "bp") end
local function isDeath(f, slot) return f.runes[slot].type == DEATH end
local function slotCooldown(f, slot) return max(0, f.runes[slot].readyAt - f.now) end

-- Seconds until one rune, or both runes, of a colour are ready.
local function runeCooldown(f, colour)
	return min(slotCooldown(f, colour * 2 - 1), slotCooldown(f, colour * 2))
end
local function bothCooldown(f, colour)
	return max(slotCooldown(f, colour * 2 - 1), slotCooldown(f, colour * 2))
end

-- Ready runes in the two slots of a colour, death runes included or not.
local function count(f, colour, noDeath)
	local ready = 0
	for slot = colour * 2 - 1, colour * 2 do
		if f:isReady(slot) and not (noDeath and isDeath(f, slot)) then ready = ready + 1 end
	end
	return ready
end
local function deathRunes(f)
	local ready = 0
	for slot = 1, 6 do
		if isDeath(f, slot) and f:isReady(slot) then ready = ready + 1 end
	end
	return ready
end

-- How long a rune of that colour has been back, 2.5 seconds at most.
local function grace(f, colour)
	local longest = 0
	for slot = colour * 2 - 1, colour * 2 do
		local rune = f.runes[slot]
		local cameBack = rune.readyAt <= f.now and rune.readyAt or rune.cameBack
		if cameBack > 0 then longest = max(longest, min(2.5, f.now - cameBack)) end
	end
	return longest
end

local function noRuneSoon(f)
	return runeCooldown(f, BLOOD) >= 0.5 and runeCooldown(f, FROST) >= 0.5 and runeCooldown(f, UNHOLY) >= 0.5
end

-- Stepping through a rotation (core/apl.go, apl_actions_sequences.go) ---------------

local function isFree(f) return f.gcdEnd <= f.now + EPSILON end
local function hasBloodTap(f) return f.timers["Blood Tap"] ~= nil end

local function can(f, key)
	if key == "CancelBloodTap" then return hasBloodTap(f) end
	return f:canPress(key)
end

local function act(f, key)
	if key == "CancelBloodTap" then f:endBloodTap() else f:press(key) end
end

local function canStart(f, sequence)
	if not isFree(f) or not can(f, sequence[1]) then return false end
	for _, key in ipairs(sequence) do
		if Sim.spells[key] and cooldown(f, key) > EPSILON then return false end
	end
	return true
end

-- lines: { key, condition } or { { key, key, ... }, condition }. The second kind
-- is done in that order until one cannot be pressed while the global cooldown is
-- free.
local function rotation(start, lines)
	return function()
		local sequence, step

		local function doNext(f)
			if sequence then
				local key = sequence[step]
				if can(f, key) then
					step = step + 1
					if step > #sequence then sequence = nil end
					act(f, key)
					return true
				end
				if not isFree(f) then return false end
				sequence = nil
			end
			for _, line in ipairs(lines) do
				local what, condition = line[1], line[2]
				if type(what) == "table" then
					if canStart(f, what) and condition(f) then
						sequence, step = what, 1
						return true
					end
				elseif (not condition or condition(f)) and can(f, what) then
					act(f, what)
					return true
				end
			end
			return false
		end

		local function look(f)
			if f.channelEnd > f.now + EPSILON then return end
			repeat until not doNext(f)
			if isFree(f) then f:after(LOOK_AGAIN, "look", look) end
		end

		return function(f, event)
			if event == "start" then
				start(f)
				f:at(0, "look", look)
			elseif event == "ready" or event == "swing" then
				look(f)
			end
		end
	end
end

-- Frost ------------------------------------------------------------------------------

-- Before the pull: Frost, Blood and Unholy Presence for their runes, Army of the
-- Dead at -8, Horn of Winter at -2.5, Blood Presence and a potion at -1.
local function startFrost(f)
	f.rp = 25
	f.runes[LEFT_BLOOD].readyAt = 9
	f.runes[RIGHT_BLOOD].readyAt = 2
	f.runes[4].readyAt = 2
	f.runes[RIGHT_FROST].readyAt = 2
	f.cooldownEnd.HornOfWinter = 17.5
	f.cooldownEnd.ArmyOfTheDead = 592
	f.cooldownEnd.Potion = 59
	-- The army keeps the speed of the presence it was called in.
	f:gain("Unholy Presence", math.huge)
	for number = 1, 8 do f:armyGhoul(number, 32 + number * 0.5) end
	f:lose("Unholy Presence")
	f:gain("Blood Presence", math.huge)
	f:gain("Potion of Speed", 14)
	f:gain("Bloodlust", 40)
end

local function armorUp(f) return up(f, "Unbreakable Armor") end

Sim.wowsims.frost_bl_pesti = rotation(startFrost, {
	{ "Obliterate", function(f) return remaining(f) <= 10 end },
	{ "Obliterate", function(f)
		return remaining(f) <= 8 and deathRunes(f) == 2 and slotCooldown(f, RIGHT_BLOOD) <= 2
	end },
	{ "FrostStrike", function(f) return remaining(f) <= 5 end },
	{ "HowlingBlast", function(f) return remaining(f) <= 5 end },
	{ "BloodStrike", function(f) return remaining(f) <= 3 end },
	{ "IcyTouch", function(f) return f.now == 0 or ff(f) == 0 end },
	{ "PlagueStrike", function(f) return bp(f) == 0 end },
	{ {
		"BloodTap", "UnbreakableArmor", "Hyperspeed", "BloodFury", "Obliterate", "FrostStrike", "Pestilence",
		"EmpowerRuneWeapon", "Obliterate", "FrostStrike", "Obliterate", "Obliterate", "RaiseDead", "FrostStrike",
		"FrostStrike", "Obliterate", "Obliterate",
	}, function(f) return f.now <= 19 end },
	{ "Pestilence", function(f) return ff(f) > 0 and ff(f) <= 1.5 end },
	{ { "Pestilence", "UnbreakableArmor" }, function(f)
		return cooldown(f, "UnbreakableArmor") <= 1.5 and isDeath(f, LEFT_BLOOD) and isDeath(f, RIGHT_BLOOD)
			and f:isReady(LEFT_BLOOD) and slotCooldown(f, RIGHT_BLOOD) <= 1.5
			and not f:isReady(LEFT_FROST) and not f:isReady(RIGHT_FROST)
	end },
	{ "Potion", function(f) return armorUp(f) and cooldown(f, "BloodFury") == 0 end },
	{ "BloodFury", armorUp },
	{ "Hyperspeed", armorUp },
	{ { "Obliterate", "BloodTap", "Pestilence" }, function(f)
		return isDeath(f, LEFT_BLOOD) and isDeath(f, RIGHT_BLOOD) and armorUp(f)
			and f:isReady(LEFT_BLOOD) and f:isReady(RIGHT_BLOOD)
	end },
	{ "HowlingBlast", function(f) return up(f, "Rime") and ff(f) >= 3 end },
	{ "FrostStrike", function(f)
		return up(f, "Killing Machine") and grace(f, FROST) <= 1 and grace(f, UNHOLY) <= 1 and ff(f) >= 3
	end },
	{ "Obliterate", function(f) return count(f, FROST) >= 1 and count(f, UNHOLY) >= 1 end },
	{ "FrostStrike", function(f) return f.rp >= 115 end },
	{ "Pestilence", function(f)
		return ff(f) > 0 and ff(f) <= 6 and f:isReady(LEFT_BLOOD) and cooldown(f, "UnbreakableArmor") >= 6
	end },
	{ "BloodStrike", function(f) return ff(f) > 10 end },
	{ "HowlingBlast", function(f) return up(f, "Rime") end },
	{ "RaiseDead" },
	{ "FrostStrike" },
	{ "HornOfWinter", noRuneSoon },
})

Sim.wowsims.frost_uh_pesti = rotation(startFrost, {
	{ "Obliterate", function(f) return remaining(f) <= 10 end },
	{ "Obliterate", function(f)
		return remaining(f) <= 8 and deathRunes(f) == 2 and slotCooldown(f, RIGHT_BLOOD) <= 2
	end },
	{ "FrostStrike", function(f) return remaining(f) <= 5 end },
	{ "HowlingBlast", function(f) return remaining(f) <= 5 end },
	{ "BloodStrike", function(f) return remaining(f) <= 3 end },
	{ "IcyTouch", function(f) return f.now == 0 or ff(f) == 0 end },
	{ "PlagueStrike", function(f) return bp(f) == 0 end },
	{ {
		"Pestilence", "BloodTap", "UnbreakableArmor", "Hyperspeed", "BloodFury", "Obliterate", "FrostStrike",
		"EmpowerRuneWeapon", "Obliterate", "FrostStrike", "Obliterate", "FrostStrike", "Obliterate",
		"CancelBloodTap", "RaiseDead", "FrostStrike",
	}, function(f) return f.now <= 19 end },
	{ { "UnbreakableArmor", "BloodTap", "Obliterate", "CancelBloodTap" }, function(f)
		return f:isReady(LEFT_BLOOD) and not f:isReady(RIGHT_FROST)
			and isDeath(f, RIGHT_BLOOD) and isDeath(f, LEFT_BLOOD) and ff(f) > 9
	end },
	{ "Potion", function(f) return armorUp(f) and cooldown(f, "BloodFury") == 0 end },
	{ "BloodFury", armorUp },
	{ "Hyperspeed", armorUp },
	{ "HowlingBlast", function(f) return up(f, "Rime") and ff(f) > 3 and deathRunes(f) == 0 end },
	{ "FrostStrike", function(f)
		return up(f, "Killing Machine") and grace(f, FROST) <= 1 and grace(f, UNHOLY) <= 1 and ff(f) >= 3
			and deathRunes(f) == 0
	end },
	{ { "Obliterate", "CancelBloodTap" }, function(f)
		return deathRunes(f) == 2 and count(f, FROST) == 0 and count(f, UNHOLY) == 0 and ff(f) > 9 and hasBloodTap(f)
	end },
	{ "Obliterate", function(f)
		return deathRunes(f) == 2 and count(f, FROST) == 0 and count(f, UNHOLY) == 0 and ff(f) > 9
			and not hasBloodTap(f)
	end },
	{ "Pestilence", function(f) return ff(f) > 0 and ff(f) <= 3 end },
	{ "BloodStrike", function(f)
		return ff(f) > 12 and (deathRunes(f) < 1 or slotCooldown(f, LEFT_BLOOD) >= 8)
	end },
	{ "FrostStrike", function(f) return f.rp >= 115 and ff(f) >= 3 end },
	{ "Obliterate", function(f) return ff(f) >= 1.5 and count(f, FROST) >= 1 and count(f, UNHOLY) >= 1 end },
	{ "HowlingBlast", function(f) return up(f, "Rime") and noRuneSoon(f) end },
	{ "RaiseDead", function(f) return ff(f) >= 1.5 end },
	{ "FrostStrike", function(f) return noRuneSoon(f) and ff(f) >= 3 end },
	{ "HornOfWinter", function(f) return noRuneSoon(f) and ff(f) >= 3 end },
})

-- Unholy -----------------------------------------------------------------------------

local function gargoyle(f) return up(f, "Gargoyle") end
local function gargoyleGone(f) return cooldown(f, "SummonGargoyle") > 0 end
local function useGloves(f) return gargoyle(f) or cooldown(f, "SummonGargoyle") > 50 end
local function usePotion(f) return gargoyle(f) or cooldown(f, "SummonGargoyle") > remaining(f) end
local function noDesolation(f) return not up(f, "Desolation") end

local function startUnholy(f)
	f.cooldownEnd.HornOfWinter = 18.5
	f.cooldownEnd.GhoulFrenzy = 2
	f.cooldownEnd.Potion = 59
	f:gain("Ghoul Frenzy", 22)
	f:gain("Potion of Speed", 14)
	f:gain("Bloodlust", 40)
	f:summonMaster()
end

-- Bone Shield at -20, Blood Presence at -10 (Unholy Presence in wowsims' own
-- uh_2h_ss), Ghoul Frenzy at -8, Horn of Winter at -1.5, a potion at -1.
local function startTwoHand(f)
	f.rp = 30
	f.runes[3].readyAt = 2
	f.cooldownEnd.BoneShield = 40
	f:gain("Bone Shield", 280)
	f:gain("Blood Presence", math.huge)
	startUnholy(f)
end

Sim.wowsims.uh_2h_ss_blood = rotation(startTwoHand, {
	{ "BloodFury", isFree }, -- "autocast other cooldowns"
	{ "IcyTouch", function(f) return ff(f) <= bothCooldown(f, FROST) and remaining(f) >= 8 end },
	{ "PlagueStrike", function(f) return bp(f) <= bothCooldown(f, UNHOLY) and remaining(f) >= 8 end },
	{ "BloodStrike", noDesolation },
	{ "Hyperspeed", useGloves },
	{ "Potion", usePotion },
	{ "ArmyOfTheDead", gargoyle },
	{ "BloodTap", function(f) return not up(f, "Ghoul Frenzy") and not f:isReady(LEFT_BLOOD) end },
	{ "GhoulFrenzy", function(f)
		return isDeath(f, LEFT_BLOOD) and not up(f, "Ghoul Frenzy") and count(f, UNHOLY, true) == 0
	end },
	{ "ScourgeStrike" },
	{ "BloodStrike" },
	{ "EmpowerRuneWeapon", gargoyle },
	{ "SummonGargoyle" },
	{ "DeathCoil", gargoyleGone },
	{ "HornOfWinter" },
})

-- Unholy Presence at -10, Ghoul Frenzy at -8, Horn of Winter at -1.5, a potion
-- at -1. Bone Shield is up from the start.
local function startDecay(f)
	f.rp = 20
	f.runes[4].readyAt = 2
	f:gain("Bone Shield", 300)
	f:gain("Unholy Presence", math.huge)
	startUnholy(f)
end

local function decayLater(f) return cooldown(f, "DeathAndDecay") > 6 end
local function decayLaterOrEmpower(f) return decayLater(f) or cooldown(f, "EmpowerRuneWeapon") == 0 end

Sim.wowsims.unholy_dw_ss = rotation(startDecay, {
	{ "BloodFury", isFree },
	{ "IcyTouch", function(f) return ff(f) <= 3 end },
	{ "PlagueStrike", function(f) return bp(f) <= 3 end },
	{ "BloodStrike", noDesolation },
	{ "Hyperspeed", useGloves },
	{ "Potion", usePotion },
	{ "ArmyOfTheDead", function(f)
		return gargoyle(f) and cooldown(f, "EmpowerRuneWeapon") > 0 and count(f, FROST, true) == 1
	end },
	{ "ScourgeStrike", function(f) return not up(f, "Virulence") and not gargoyleGone(f) end },
	{ "DeathAndDecay" },
	{ "ArmyOfTheDead", gargoyle },
	{ "ScourgeStrike", decayLater },
	{ "BloodStrike", function(f) return decayLaterOrEmpower(f) and f:left("Desolation") < 10 end },
	{ "BloodBoil", decayLaterOrEmpower },
	{ "EmpowerRuneWeapon", gargoyle },
	{ "SummonGargoyle" },
	{ "DeathCoil", gargoyleGone },
	{ { "BloodTap", "GhoulFrenzy" }, function() return true end },
	{ "BloodPresence", function(f)
		return up(f, "Unholy Presence") and gargoyleGone(f) and not gargoyle(f)
	end },
	{ "HornOfWinter" },
})

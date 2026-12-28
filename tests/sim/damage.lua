-- What spells, white hits, diseases, pets and procs do in the simulated fight.
--
-- Every formula is from wowsims (commit 563e4a0, MIT licence, see reference/);
-- the Go file is named next to it. The boss is level 83 and attacked from behind.

Sim = Sim or {}

local min, max = math.min, math.max
local Fight, casts = Sim.Fight, Sim.casts
local EPSILON = 1e-6

local HIT, SPELL_HIT = 3278.9989, 2623.1993 -- rating for 100%
local EXPERTISE = 8.197496 * 400
local MISS, DUAL_WIELD_MISS, DODGE, GLANCE = 0.08, 0.19, 0.065, 0.24 -- core/target.go
local SPELL_MISS = 0.17 - 0.03                                      -- 3% is a debuff

local ARMOR, ARMOR_CONSTANT = 10643, 80 * 467.5 - 22167.5
local PHYSICAL_TAKEN, MAGIC_TAKEN, DISEASE_TAKEN = 1.04, 1.13, 1.3   -- core/debuffs.go
local FLAT_BONUS = 8          -- Gift of Arthas, on weapon attacks
local EXECUTE = 0.65          -- Merciless Combat counts the last 35% of the fight
local TICK = 3
local SPELL_HASTE = 3278.9989

-- Bookkeeping ---------------------------------------------------------------------

function Fight:source(name)
	local source = self.sources[name]
	if not source then
		source = { casts = 0, hits = 0, damage = 0 }
		self.sources[name] = source
	end
	return source
end

-- kind: what procs see it as (see `on` in characters.lua), or nil for none.
function Fight:deal(name, amount, kind)
	local source = self:source(name)
	source.hits = source.hits + 1
	source.damage = source.damage + amount
	self.damage = self.damage + amount
	if kind then self:struck(kind, true) end
end

-- Hit, crit, armor, resistance -------------------------------------------------------

-- Chance to be missed or dodged. dualWield: white hits with two weapons.
function Fight:avoided(dualWield)
	local c = self.character
	return max(0, MISS + (dualWield and DUAL_WIELD_MISS or 0) - c.hit / HIT)
		+ max(0, DODGE - c.expertise / EXPERTISE)
end

function Fight:lands(kind, key)
	local missed = kind == "melee" and self:avoided() or max(0, SPELL_MISS - self.character.spellHit / SPELL_HIT)
	return self:roll("hit " .. key) >= missed
end

function Fight:crits(key, chance)
	return self:roll("crit " .. key) < chance
end

-- The share of a physical hit that armor lets through. core/spell_resistances.go,
-- GetArmorDamageModifier; penetration is 0 to 1.
function Fight:armor(target, penetration)
	local armor = ARMOR * 0.95 -- Faerie Fire
	if target.index == 1 then  -- Sunder Armor builds up
		armor = armor * (self.now < 1.5 and 0.96 or self.now < 3 and 0.92 or 0.8)
	end
	armor = armor - min((armor + ARMOR_CONSTANT) / 3, armor) * penetration
	return 1 - armor / (armor + ARMOR_CONSTANT)
end

-- Level-based resistance: 55% none, 30% a tenth, 15% a fifth.
function Fight:resisted()
	local roll = self:roll("resist")
	return roll < 0.15 and 0.8 or roll < 0.45 and 0.9 or 1
end

function Fight:physical(target, base, flat)
	return (base * self.damageScale + flat) * PHYSICAL_TAKEN * self:armor(target, self.armorPen)
end

-- Frost and shadow damage.
function Fight:magic(target, base, isFrost)
	local amount = base * self.damageScale * self.character.magic * MAGIC_TAKEN * self:resisted()
	return isFrost and amount * (1 + 0.02 * target.razorice) or amount
end

function Fight:weapon(hand, isNormalized)
	local weapon = self.character.weapons[hand]
	local damage = weapon.min + self:roll("weapon") * (weapon.max - weapon.min)
		+ (isNormalized and weapon.normalized or weapon.speed) * self.ap / 14
	return hand == 2 and damage * 0.5 or damage
end

function Fight:between(low, high)
	return low + self:roll("spell damage") * (high - low)
end

function Fight:spellPower() return self.ap * self.character.impurity end

function Fight:isExecute() return self.now > self.length * EXECUTE end

-- White hits -------------------------------------------------------------------------

local WHITE = { "White", "White off hand" }
local WHITE_KIND = { "white", "offhand white" }
local SWING = { "swing 1", "swing 2" }
local swing = {}

function Fight:swing(hand)
	if self.channelEnd > self.now + EPSILON then
		self:at(self.channelEnd, SWING[hand], swing[hand])
		return
	end
	self:after(self.character.weapons[hand].speed / self.meleeSpeed, SWING[hand], swing[hand])
	self:white(hand)
	self.player(self, "swing")
end
swing[1] = function(f) f:swing(1) end
swing[2] = function(f) f:swing(2) end

-- core/spell_outcome.go, OutcomeMeleeWhite: one roll decides everything.
function Fight:white(hand)
	local c, target = self.character, self.targets[1]
	local name, kind = WHITE[hand], WHITE_KIND[hand]
	self:source(name).casts = self:source(name).casts + 1
	local roll = self:roll(kind) - self:avoided(#c.weapons == 2)
	if roll < 0 then
		self:struck(kind, false)
		return
	end
	local amount = self:physical(target, self:weapon(hand) * (hand == 2 and c.offhand or 1), FLAT_BONUS)
	if roll < GLANCE then
		amount = amount * 0.75
	elseif roll < GLANCE + self.meleeCrit then
		amount = amount * Sim.CRIT
	end
	self:deal(name, amount, kind)
	if hand == 1 then self:mainHandLanded(target) end
	if c.necrosis then self:deal("Necrosis", amount * c.necrosis * self:resisted()) end
	if hand == 1 and c.killingMachine and self:roll("Killing Machine") < c.killingMachine then
		self:gain("Killing Machine", 30)
		self.player(self, "proc")
	end
	if c.bloodCakedBlade and self:roll("Blood-Caked Blade") < c.bloodCakedBlade then
		self:bloodCakedBlade(target, hand)
	end
end

-- talents_unholy.go, bloodCakedBladeHit. The raid's Ebon Plague counts too.
function Fight:bloodCakedBlade(target, hand)
	if self:roll("hit Blood-Caked Blade") < self:avoided() then
		self:struck("proc", false)
		return
	end
	local diseases = self:ownDiseases(target) + 1
	self:deal("Blood-Caked Blade", self:physical(target, self:weapon(hand) * (0.25 + 0.125 * diseases), 0), "proc")
end

-- Rune of Razorice, on the main hand. items.go
function Fight:mainHandLanded(target)
	local c = self.character
	if not c.razorice then return end
	self:deal("Razorice", self:magic(target, c.razorice, true), "spell")
	target.razorice = min(5, target.razorice + 1)
end

-- Strikes ----------------------------------------------------------------------------

function Fight:strike(key, landed)
	local c, target = self.character, self.targets[1]
	local strike = c.strikes[key]
	local diseases = self:diseases(target)
	local scale = strike.scale * c.versusBoss * (1 + (strike.perDisease or 0) * diseases)
	if strike.merciless and self:isExecute() then scale = scale * c.mercilessCombat end
	if strike.frost and diseases > 0 then scale = scale * c.glacierRot end
	local crit = self.meleeCrit + strike.crit
	if key == "FrostStrike" and self.auras["Killing Machine"] then crit = crit + 1 end

	local function damage(hand)
		local base = (strike.base[hand] + self:weapon(hand, true)) * scale * (hand == 2 and c.offhand or 1)
		local amount = strike.frost and self:magic(target, base, true) or self:physical(target, base, FLAT_BONUS)
		return self:crits(key, crit) and amount * strike.critDamage or amount
	end

	local main = landed and damage(1)
	-- Threat of Thassarian: the off hand strikes too, whatever the main hand did.
	if #c.weapons == 2 then self:deal(key .. " off hand", damage(2), "offhand") end
	return main, target
end

-- The main hand's damage counts only after everything the strike sets off.
function Fight:finish(key, main, target)
	if main then
		self:deal(key, main, "melee")
		self:mainHandLanded(target)
	else
		self:struck("melee", false)
	end
end

function casts.Obliterate(f, landed)
	local main, target = f:strike("Obliterate", landed)
	if f:roll("Rime") < f.character.rime then
		f:gain("Rime", 15)
		f.cooldownEnd.HowlingBlast = nil
		f.player(f, "proc")
	end
	f:finish("Obliterate", main, target)
end

function casts.FrostStrike(f, landed)
	local main, target = f:strike("FrostStrike", landed)
	f:lose("Killing Machine")
	f:finish("FrostStrike", main, target)
end

function casts.BloodStrike(f, landed)
	local main, target = f:strike("BloodStrike", landed)
	if landed and f.spec == "unholy" then f:gain("Desolation", 20) end
	f:finish("BloodStrike", main, target)
end

function casts.PlagueStrike(f, landed)
	local main, target = f:strike("PlagueStrike", landed)
	if landed then f:infect(target, "bp") end
	f:finish("PlagueStrike", main, target)
end

-- scourge_strike.go: 12% of the physical damage per disease as shadow damage.
-- Damage bonuses are added up for it, not multiplied.
function casts.ScourgeStrike(f, landed)
	local main, target = f:strike("ScourgeStrike", landed)
	local diseases = f:diseases(target)
	if landed and diseases > 0 then
		local shadow = main * 0.12 * diseases * (f.character.magic + f.damageBonus) * MAGIC_TAKEN * f:resisted()
		f:deal("ScourgeStrike shadow", shadow, "proc")
	end
	f:finish("ScourgeStrike", main, target)
end

-- Spells -----------------------------------------------------------------------------

-- Critical strike chance against one enemy. The raid's 5% is on the first only.
function Fight:spellCritOn(target)
	return target.index == 1 and self.spellCrit or self.spellCrit - 0.05
end

function Fight:spell(key, target, base, isFrost, crit, critDamage)
	local amount = self:magic(target, base * self.character.versusBoss, isFrost)
	if self:crits(key, self:spellCritOn(target) + (crit or 0)) then amount = amount * (critDamage or Sim.CRIT) end
	self:deal(key, amount, "spell")
end

-- Tundra Stalker and Rage of Rivendare are in `spell`; Glacier Rot and Merciless
-- Combat are only frost's.
function Fight:frostScale(target)
	local c, scale = self.character, 1
	if c.glacierRot and self:diseases(target) > 0 then scale = scale * c.glacierRot end
	if c.mercilessCombat and self:isExecute() then scale = scale * c.mercilessCombat end
	return scale
end

function casts.IcyTouch(f, landed)
	local c, target = f.character, f.targets[1]
	local killing = f.auras["Killing Machine"] and 1 or 0
	if landed then
		local base = (f:between(227, 245) + 0.1 * f:spellPower()) * f:frostScale(target) * c.icyTouch.scale
		f:spell("IcyTouch", target, base, true, c.icyTouch.crit + killing)
		f:infect(target, "ff")
	end
	f:lose("Killing Machine")
end

function casts.HowlingBlast(f, landed)
	local killing = f.auras["Killing Machine"] and 1 or 0
	local critDamage = f.character.strikes.Obliterate.critDamage -- Guile of Gorefiend
	for i, target in ipairs(f.targets) do
		local hit = landed
		if i > 1 then hit = f:lands("spell", "HowlingBlast") end
		if hit then
			f:gainPower(f.character.howlingPerTarget)
			local base = (f:between(518, 562) + 0.2 * f:spellPower()) * f:frostScale(target)
			f:spell("HowlingBlast", target, base, true, killing, critDamage)
		end
	end
	f:lose("Rime")
	f:lose("Killing Machine")
end

function casts.DeathCoil(f, landed)
	if not landed then return end
	f:spell("DeathCoil", f.targets[1], (443 + 0.15 * f:spellPower()) * f.character.deathCoil)
end

function casts.BloodBoil(f, landed)
	for i, target in ipairs(f.targets) do
		local hit = landed
		if i > 1 then hit = f:lands("spell", "BloodBoil") end
		if hit then
			local scale = f:diseases(target) > 0 and 1.5 or 1
			f:spell("BloodBoil", target, (f:between(180, 220) + 0.06 * f:spellPower()) * scale)
		end
	end
end

-- death_and_decay.go: keeps the attack power it was cast with, one hit at once
-- and ten more.
function casts.DeathAndDecay(f)
	local base, left = (62 + 0.0475 * f:spellPower()) * f.character.versusBoss, 10
	local function tick()
		for _, target in ipairs(f.targets) do
			if f:lands("spell", "DeathAndDecay") then
				local amount = f:magic(target, base)
				if f:crits("DeathAndDecay", f:spellCritOn(target)) then amount = amount * Sim.CRIT end
				f:deal("DeathAndDecay", amount)
			end
		end
		if left > 0 then
			left = left - 1
			f:after(1, "Death and Decay", tick)
		end
	end
	tick()
end

-- Diseases ---------------------------------------------------------------------------

local DISEASES = {
	ff = { name = "Frost Fever", base = 29.44, isFrost = true }, -- diseases.go
	bp = { name = "Blood Plague", base = 36.248 },
}

function Fight:diseaseLeft(target, which)
	return target[which] and max(0, target[which].endsAt - self.now) or 0
end

function Fight:ownDiseases(target)
	return (target.ff and 1 or 0) + (target.bp and 1 or 0)
end

-- With Ebon Plague, which any disease of ours brings along.
function Fight:diseases(target)
	local count = self:ownDiseases(target)
	return count > 0 and self.character.ebonPlague and count + 1 or count
end

function Fight:snapshot(which)
	return DISEASES[which].base + 0.06325 * self:spellPower()
end

function Fight:infect(target, which)
	local c = self.character
	self:countDiseases()
	local disease = {
		base = self:snapshot(which),
		scale = self.damageScale * c.magic * c.versusBoss * (which == "ff" and c.frostFever or 1),
		crit = which == "bp" and c.plagueCrit and self:spellCritOn(target),
		nextTick = self.now + TICK,
		endsAt = self.now + TICK * c.diseaseTicks,
	}
	target[which] = disease
	self:continue(target, which)
	if which == "ff" then self:gain("Icy Talons", 20) end
end

-- Glyph of Disease: full length again, and the new attack power, but the rhythm,
-- the damage bonuses and the crit chance stay. (Dot.Rollover)
function Fight:renew(target, which)
	local disease = target[which]
	if not disease then return end
	disease.base = self:snapshot(which)
	disease.endsAt = self.now + TICK * self.character.diseaseTicks
	self:continue(target, which)
	if which == "ff" then self:gain("Icy Talons", 20) end
end

function Fight:continue(target, which)
	local disease = target[which]
	self:at(min(disease.nextTick, disease.endsAt), which .. target.index, function(f)
		if f.now >= disease.nextTick - EPSILON then
			disease.nextTick = disease.nextTick + TICK
			f:tick(target, which, disease)
		end
		if f.now >= disease.endsAt - EPSILON then
			f:countDiseases()
			target[which] = nil
		else
			f:continue(target, which)
		end
	end)
end

function Fight:tick(target, which, disease)
	local info = DISEASES[which]
	local amount = disease.base * disease.scale * MAGIC_TAKEN * DISEASE_TAKEN * self:resisted()
	if info.isFrost then amount = amount * (1 + 0.02 * target.razorice) end
	if disease.crit and self:crits(info.name, disease.crit) then amount = amount * Sim.CRIT end
	self:deal(info.name, amount, "tick")
	if self.character.wanderingPlague and (self.wanderedAt or -1) + 0.5 <= self.now
		and self:roll("Wandering Plague") < self.meleeCrit then
		self.wanderedAt = self.now
		-- Bonuses count for a tenth of their size here. talents_unholy.go
		local scale = 1 + (self.character.magic - 1 + self.damageBonus) / 10
		for _ = 1, #self.targets do self:deal("Wandering Plague", amount * scale * self:resisted()) end
	end
end

-- Adds up the time that the first enemy had both diseases. Call before a change.
function Fight:countDiseases()
	local target = self.targets[1]
	if target.ff and target.bp then self.bothDiseases = self.bothDiseases + self.now - self.countedAt end
	self.countedAt = self.now
end

function casts.Pestilence(f, landed)
	local first = f.targets[1]
	f.pestilenceAt = f.now
	for i, target in ipairs(f.targets) do
		if i == 1 then
			if landed and f.character.glyphOfDisease then
				f:renew(target, "ff")
				f:renew(target, "bp")
			end
		elseif f:lands("spell", "Pestilence") then
			if first.ff then f:infect(target, "ff") end
			if first.bp then f:infect(target, "bp") end
		end
	end
end

-- Cooldowns --------------------------------------------------------------------------

function casts.BloodTap(f) f:bloodTap() end
function casts.EmpowerRuneWeapon(f) f:empower() end
function casts.UnbreakableArmor(f) f:gain("Unbreakable Armor", 20) end
function casts.BoneShield(f) f:gain("Bone Shield", 300) end
function casts.GhoulFrenzy(f) f:gain("Ghoul Frenzy", 30) end
function casts.BloodFury(f) f:gain("Blood Fury", 15) end
function casts.Hyperspeed(f) f:gain("Hyperspeed", 12) end
function casts.Potion(f) f:gain("Potion of Speed", 15) end
function casts.BloodPresence(f)
	f:lose("Unholy Presence")
	f:gain("Blood Presence", math.huge)
end

-- Pets -------------------------------------------------------------------------------

-- ghoul_pet.go. Agility gives them attack power and crit.
local GHOUL_AGILITY = 856
local function petCrit(agility) return agility / 85.5 / 100 + 0.03 - 0.048 end

-- pet: name, id, min, max, scale, crit, ap (number, or function of the fight),
-- speed.
function Fight:summon(pet, seconds)
	pet.focus = 100
	self.pets[pet.id] = pet
	self:petSwing(pet)
	self:claw(pet)
	if seconds then
		self:after(seconds, pet.id, function(f)
			f.pets[pet.id] = nil
			f:cancel(pet.id .. " swing")
			f:cancel(pet.id .. " focus")
		end)
	end
end

function Fight:petDamage(pet)
	local ap = type(pet.ap) == "function" and pet.ap(self) or pet.ap
	local roll = pet.min + self:roll("pet weapon") * (pet.max - pet.min)
	return (roll + 2 * ap / 17.5) * pet.scale
end

function Fight:petAvoided()
	local hit = self.character.petHit / HIT
	return max(0, MISS - hit) + max(0, DODGE - hit * 0.8125 * HIT / EXPERTISE)
end

function Fight:petSwing(pet)
	self:after(2 / pet.speed, pet.id .. " swing", function(f) f:petSwing(pet) end)
	local roll = self:roll("pet white") - self:petAvoided()
	if roll < 0 then return end
	local amount = (self:petDamage(pet) + FLAT_BONUS) * PHYSICAL_TAKEN * self:armor(self.targets[1], 0)
	if roll < GLANCE then
		amount = amount * 0.75
	elseif roll < GLANCE + pet.crit then
		amount = amount * 2
	end
	self:deal(pet.name, amount)
end

-- 40 focus, 10 comes back every second; a miss gives 80% back.
function Fight:claw(pet)
	self:after(1, pet.id .. " focus", function(f)
		pet.focus = min(100, pet.focus + 10)
		f:claw(pet)
	end)
	if pet.focus < 40 then return end
	pet.focus = pet.focus - 40
	if self:roll("hit pet claw") < self:petAvoided() then
		pet.focus = min(100, pet.focus + 32)
		return
	end
	local amount = (self:petDamage(pet) * 1.5 + FLAT_BONUS) * PHYSICAL_TAKEN * self:armor(self.targets[1], 0)
	if self:crits("pet claw", pet.crit) then amount = amount * 2 end
	self:deal(pet.name .. " claw", amount)
end

function Fight:hasGhoul() return self.pets.ghoul ~= nil end

-- The unholy ghoul gets raid buffs, and strength and haste as its owner has them
-- at that moment. 51 and 178 are Mark of the Wild and totems, 687 Battle Shout.
function Fight:summonMaster()
	local agility = (GHOUL_AGILITY + 51 + 178) * 1.1
	self:summon({
		id = "ghoul", name = "Ghoul", min = 50, max = 90, scale = 1.05 * 1.03,
		crit = petCrit(agility) + 0.05,
		ap = function(f)
			local strength = (331 + 51 + 178 + f.character.petStrength * f.strength) * 1.1
			return (-20 + 687 + strength + agility) * 1.1
		end,
		speed = self:masterSpeed(),
	})
end

function Fight:masterSpeed()
	return 1.03 * 1.2 * self.meleeScale * (1 + self.hasteRating / (HIT / 1.3))
		* (self.auras.Bloodlust and 1.3 or 1) * (self.auras["Ghoul Frenzy"] and 1.25 or 1)
end

function Fight:refreshPets()
	local ghoul = self.pets.ghoul
	if ghoul and self.character.masterOfGhouls then
		local speed = self:masterSpeed()
		if speed ~= ghoul.speed then self:stretch("ghoul swing", ghoul.speed / speed) end
		ghoul.speed = speed
	end
end

-- Without Master of Ghouls it fights for a minute, with the stats its owner had
-- when it was raised.
function casts.RaiseDead(f)
	local c = f.character
	f:summon({
		id = "ghoul", name = "Ghoul", min = 50, max = 90, scale = 1.05, crit = petCrit(GHOUL_AGILITY),
		ap = -20 + 331 + c.petStrength * f.strength + GHOUL_AGILITY, speed = f.meleeSpeed,
	}, 60)
end

-- army_of_the_dead.go: eight ghouls, one every half second, for 40 seconds each.
function Fight:armyGhoul(number, seconds, speed)
	self:summon({
		id = "army" .. number, name = "Army", min = 30, max = 74, scale = 1, crit = petCrit(GHOUL_AGILITY),
		ap = -20 + GHOUL_AGILITY + 0.065 * self.ap, speed = speed or self.meleeSpeed,
	}, seconds)
end

function casts.ArmyOfTheDead(f)
	f.channelEnd = f.now + 4
	for number = 1, 8 do
		f:after(number * 0.5, "summon army" .. number, function() f:armyGhoul(number, 40) end)
	end
end

-- summon_gargoyle.go: starts after 2.5 seconds, casts faster with its owner's
-- haste, and keeps the attack power its owner had when it came.
function casts.SummonGargoyle(f)
	f:gain("Gargoyle", 30)
	local attackPower = f.ap * f.character.impurity / 3
	local missed = max(0, SPELL_MISS - f.character.petHit * 1.7 / SPELL_HIT)
	local crit = 0.03 + 0.05 - 0.021
	local function cast()
		local speed = f.meleeScale * (1 + f.hasteRating * 1.3 / SPELL_HASTE)
		f:after(2 / speed, "gargoyle strike", function()
			if f:left("Gargoyle") == 0 then return end
			if f:roll("hit gargoyle") >= missed then
				local amount = (2.05 * f:between(51, 69) + attackPower) * 1.05 * MAGIC_TAKEN * f:resisted()
				if f:crits("gargoyle", crit) then amount = amount * 1.5 end
				f:deal("Gargoyle", amount)
			end
			cast()
		end)
	end
	f:after(2.5, "gargoyle strike", cast)
end

-- Procs ------------------------------------------------------------------------------

local NONE = {}
for _, character in pairs(Sim.characters) do
	character.procsOn = {}
	for _, proc in ipairs(character.procs) do
		for _, kind in ipairs(proc.on) do
			character.procsOn[kind] = character.procsOn[kind] or {}
			table.insert(character.procsOn[kind], proc)
		end
	end
end

-- What a proc does when it is more than its aura.
local special = {}

function Fight:tryProc(proc)
	if (self.procReady[proc.name] or 0) > self.now then return end
	if self:roll(proc.name) >= proc.chance then return end
	if proc.every then self.procReady[proc.name] = self.now + proc.every end
	if special[proc.name] then special[proc.name](self, proc) else self:gain(proc.name, proc.seconds) end
end

function Fight:struck(kind, landed)
	for _, proc in ipairs(self.character.procsOn[kind] or NONE) do
		if landed or proc.misses then self:tryProc(proc) end
	end
end

special["Deathbringer's Will"] = function(f, proc)
	local roll = f:roll("which will")
	f:gain(roll < 1 / 3 and "Will of Strength" or roll < 2 / 3 and "Will of Crit" or "Will of Haste", proc.seconds)
end

-- Shadowmourne: ten fragments turn into Chaos Bane. shadowmourne.go
special["Soul Fragments"] = function(f, proc)
	if f.auras["Chaos Bane"] then return end
	local fragments = (f.stacks["Soul Fragments"] or 0) + 1
	if fragments < 10 then
		f.stacks["Soul Fragments"] = fragments
		f:gain("Soul Fragments", proc.seconds)
		f:refresh()
		return
	end
	f:lose("Soul Fragments")
	local base = f:between(1900, 2100) / #f.targets
	for _, target in ipairs(f.targets) do
		if f:lands("spell", "Chaos Bane") then f:deal("Chaos Bane", f:magic(target, base)) end
	end
	f:gain("Chaos Bane", 10)
end

-- After a spell was cast: procs of the cast itself, and Tier 10's bonus while
-- all runes are spent.
function Fight:afterCast(key, spell, spentRunes)
	local proc = self.character.castProcs[key]
	if proc then self:tryProc(proc) end
	if self.character.advantage and (spentRunes or spell.gcd and self.auras.Advantage) then
		for slot = 1, 6 do
			if self:isReady(slot) then return end
		end
		self:gain("Advantage", 15)
	end
end

-- Start and end ------------------------------------------------------------------------

function Fight:begin()
	local c = self.character
	self.countedAt = 0
	local first, second = 0, 0
	if #c.weapons == 2 then -- core/attack.go: one weapon starts late
		local late = self:roll("late swing") * c.weapons[1].speed / 2
		if self:roll("late hand") < 0.5 then first = late else second = late end
		self:at(second, SWING[2], swing[2])
	end
	self:at(first, SWING[1], swing[1])
	if c.butchery then
		local function butchery(f)
			f:gainPower(c.butchery)
			f:after(5, "Butchery", butchery)
			f.player(f, "power")
		end
		self:after(5, "Butchery", butchery)
	end
end

-- Plays one fight from start to end. options as for Sim.New.
function Sim.Play(options)
	local f = Sim.New(options)
	f:run(f.length)
	f:countDiseases()
	f.player(f, "end")
	return {
		damage = f.damage, length = f.length, sources = f.sources,
		uptime = { diseases = f.bothDiseases / f.length },
		idle = f.idle, refused = f.refused,
	}
end

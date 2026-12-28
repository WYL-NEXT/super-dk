-- A simulated boss fight: the clock, luck, runes, cooldowns, auras and pressing
-- a spell. What a spell does once it is pressed is in damage.lua.
--
-- All times are seconds since the pull. Rules are from wowsims (commit 563e4a0,
-- MIT licence); the file is named where it matters.

Sim = Sim or {}

local min, max = math.min, math.max
local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4 -- same numbers as GetRuneType()
local RUNE_COOLDOWN = 10
local RUNE_GRACE = 2.5      -- runic_power.go: a rune that waited comes back sooner
local RUNE_MISS = 1.5       -- TrinityCore: what a missed spell costs its runes
local MAX_POWER = 130       -- Runic Power Mastery
local EPSILON = 1e-6
local MELEE_HASTE = 3278.9989 / 1.3 -- haste rating for 100% melee speed as a Death Knight
local SPELL_HASTE = 3278.9989
local CRIT = 4590.5987

-- runes, power (runic power gained, or spent when negative), cooldown.
-- gcd: "melee" (fixed) or "spell" (shortened by haste); none = off the global
-- cooldown. hit: what decides whether it lands; none = always.
local spells = {
	IcyTouch          = { runes = { FROST }, power = 10, gcd = "spell", hit = "spell" },
	PlagueStrike      = { runes = { UNHOLY }, power = 10, gcd = "melee", hit = "melee" },
	BloodStrike       = { runes = { BLOOD }, power = 10, gcd = "melee", hit = "melee", death = true },
	Pestilence        = { runes = { BLOOD }, power = 10, gcd = "spell", hit = "spell", death = true },
	BloodBoil         = { runes = { BLOOD }, power = 10, gcd = "spell", hit = "spell" },
	DeathAndDecay     = { runes = { BLOOD, UNHOLY, FROST }, power = 15, gcd = "spell", cooldown = 30 },
	ArmyOfTheDead     = { runes = { BLOOD, UNHOLY, FROST }, power = 15, gcd = "spell", cooldown = 600 },
	DeathCoil         = { power = -40, gcd = "spell", hit = "spell" },
	HornOfWinter      = { power = 10, gcd = "melee", cooldown = 20 },
	RaiseDead         = { power = 0, gcd = "spell", cooldown = 180 },
	ScourgeStrike     = { runes = { UNHOLY, FROST }, power = 15, gcd = "melee", hit = "melee" },
	GhoulFrenzy       = { runes = { UNHOLY }, power = 10, gcd = "spell", cooldown = 10 },
	BoneShield        = { runes = { UNHOLY }, power = 10, gcd = "spell", cooldown = 60 },
	SummonGargoyle    = { power = -60, gcd = "spell", cooldown = 180 },
	Obliterate        = { runes = { UNHOLY, FROST }, power = 15, gcd = "melee", hit = "melee" },
	FrostStrike       = { power = -40, gcd = "melee", hit = "melee", refund = true },
	HowlingBlast      = { runes = { UNHOLY, FROST }, power = 15, gcd = "spell", hit = "spell", cooldown = 8 },
	UnbreakableArmor  = { runes = { FROST }, power = 10, cooldown = 60 },
	BloodTap          = { power = 10, cooldown = 60 },
	EmpowerRuneWeapon = { power = 25, cooldown = 300 },
	BloodPresence     = { runes = { BLOOD }, power = 0, cooldown = 1 },
	-- items and racials
	BloodFury         = { power = 0, cooldown = 120 },
	Hyperspeed        = { power = 0, cooldown = 60 },
	Potion            = { power = 0, cooldown = 3600 }, -- one per fight, besides the one before the pull
}
Sim.spells = spells

local Fight = {}
Fight.__index = Fight
Sim.Fight = Fight
Sim.casts = {} -- [key] = function(fight, landed), filled in by damage.lua

-- options: character ("frost" or "unholy"), seed, length, targets (default 1),
-- player: function(fight, event), called when there may be something to press:
--   "start"   the pull; the player sets up how it begins
--   "ready"   the global cooldown ended
--   "swing"   a white hit was made
--   "proc"    a buff that changes what to press came up
--   "power"   runic power was gained outside of a press
--   "end"     the fight is over
function Sim.New(options)
	local character = Sim.characters[options.character]
	local f = setmetatable({
		character = character, spec = options.character, player = options.player,
		length = options.length, seed = options.seed,
		now = 0, events = {}, order = 0, timers = {}, streams = {},
		runes = {}, rp = 0, gcdEnd = 0, channelEnd = 0, cooldownEnd = {},
		auras = {}, stacks = {}, procReady = {},
		targets = {}, pets = {},
		damage = 0, sources = {}, refused = 0, idle = 0, bothDiseases = 0,
	}, Fight)
	for i, base in ipairs({ BLOOD, BLOOD, UNHOLY, UNHOLY, FROST, FROST }) do
		f.runes[i] = { base = base, type = base, readyAt = 0, cameBack = 0 }
	end
	for i = 1, options.targets or 1 do f.targets[i] = { index = i, razorice = 0 } end
	f:refresh()
	f.player(f, "start")
	f:begin()
	return f
end

-- Luck ------------------------------------------------------------------------

local LARGE = 2147483647

-- Each kind of luck has its own sequence, so pressing one spell more does not
-- change the luck of all the others.
local function startStream(seed, name)
	local hash = 7
	for i = 1, #name do hash = (hash * 31 + name:byte(i)) % 4194301 end
	local x = (seed % LARGE * hash + hash * 509) % LARGE
	if x == 0 then x = 1 end
	for _ = 1, 3 do x = x * 16807 % LARGE end
	return x
end

-- A number from 0 up to, but not including, 1.
function Fight:roll(stream)
	local x = (self.streams[stream] or startStream(self.seed, stream)) * 16807 % LARGE
	self.streams[stream] = x
	return (x - 1) / (LARGE - 1)
end

-- Clock -----------------------------------------------------------------------

local function sooner(a, b)
	if a.at ~= b.at then return a.at < b.at end
	return a.order < b.order
end

local function push(heap, event)
	local i = #heap + 1
	while i > 1 do
		local parent = math.floor(i / 2)
		if not sooner(event, heap[parent]) then break end
		heap[i] = heap[parent]
		i = parent
	end
	heap[i] = event
end

local function pop(heap)
	local first, last = heap[1], heap[#heap]
	heap[#heap] = nil
	local size, i = #heap, 1
	if size == 0 then return first end
	while true do
		local child = i * 2
		if child > size then break end
		if child < size and sooner(heap[child + 1], heap[child]) then child = child + 1 end
		if not sooner(heap[child], last) then break end
		heap[i] = heap[child]
		i = child
	end
	heap[i] = last
	return first
end

-- Calls fn(fight) at that time. A new timer replaces an older one of that name.
function Fight:at(time, name, fn)
	self.order = self.order + 1
	local event = { at = time, order = self.order, name = name, fn = fn }
	self.timers[name] = event
	push(self.events, event)
end

function Fight:after(seconds, name, fn)
	self:at(self.now + seconds, name, fn)
end

function Fight:cancel(name)
	self.timers[name] = nil
end

-- Makes what is left on a timer shorter or longer, as haste does to a swing.
function Fight:stretch(name, factor)
	local event = self.timers[name]
	if event then self:after((event.at - self.now) * factor, name, event.fn) end
end

function Fight:run(untilTime)
	local events, timers = self.events, self.timers
	while events[1] and events[1].at <= untilTime do
		local event = pop(events)
		if timers[event.name] == event then
			timers[event.name] = nil
			self.now = event.at
			event.fn(self)
		end
	end
	self.now = untilTime
end

-- Auras and stats --------------------------------------------------------------

function Fight:left(aura)
	return max(0, (self.auras[aura] or 0) - self.now)
end

function Fight:gain(aura, seconds)
	local isNew = not self.auras[aura]
	self.auras[aura] = self.now + seconds
	self:after(seconds, aura, function(f) f:lose(aura) end)
	if isNew and Sim.effects[aura] then self:refresh() end
end

function Fight:lose(aura)
	if not self.auras[aura] then return end
	self.auras[aura] = nil
	self.stacks[aura] = nil
	self:cancel(aura)
	if Sim.effects[aura] then self:refresh() end
end

-- Works out the stats again from the character and the auras that are up.
function Fight:refresh()
	local c = self.character
	local strength, attackPower, crit, haste, armorPen = 0, 0, 0, 0, 0
	local strengthScale, meleeSpeed, castSpeed = 1, c.meleeSpeed, 1.03 * 1.05
	local damage, damageScale = 0, 1.03 -- raid
	for aura in pairs(self.auras) do
		local effect = Sim.effects[aura]
		if effect then
			strength = strength + (effect.strength or 0) * (self.stacks[aura] or 1)
			attackPower = attackPower + (effect.attackPower or 0)
			crit = crit + (effect.crit or 0)
			haste = haste + (effect.haste or 0)
			armorPen = armorPen + (effect.armorPen or 0)
			strengthScale = strengthScale * (effect.strengthScale or 1)
			meleeSpeed = meleeSpeed * (effect.meleeSpeed or 1)
			castSpeed = castSpeed * (effect.castSpeed or 1)
			damage = damage + (effect.damage or 0)
			damageScale = damageScale * (1 + (effect.damage or 0)) * (effect.damageScale or 1)
		end
	end
	self.strength = (c.strength + c.strengthGain * strength) * strengthScale
	-- 2 attack power per strength, 10% from the raid
	self.ap = c.attackPower + 1.1 * (2 * (self.strength - c.strength) + attackPower)
	-- 3% and 5% are debuffs on the boss (5% for spells, on the first enemy only);
	-- 4.8% and 2.1% is what a boss takes off
	self.meleeCrit = (c.crit + crit) / CRIT + 0.03 - 0.048
	self.spellCrit = (c.spellCrit + crit) / CRIT + 0.03 + 0.05 - 0.021
	self.armorPen = min(1, (c.armorPen + armorPen) / 1399)
	self.hasteRating = c.haste + haste
	self.damageBonus, self.damageScale = damage, damageScale
	self.castSpeed = castSpeed * (1 + (c.spellHaste + haste) / SPELL_HASTE)
	self.meleeScale = meleeSpeed -- without the rating, which pets get separately

	local speed = meleeSpeed * (1 + self.hasteRating / MELEE_HASTE)
	local old = self.meleeSpeed
	self.meleeSpeed = speed
	if old and old ~= speed then
		self:stretch("swing 1", old / speed)
		self:stretch("swing 2", old / speed)
	end
	self:refreshPets()
end

-- Runes and runic power ---------------------------------------------------------

-- runic_power.go, spendRuneCost: matching runes first, then death runes, and
-- which death rune depends on what it stands in for.
local PAY_ORDER = { UNHOLY, FROST, BLOOD }
local DEATH_ORDER = {
	[UNHOLY] = { 3, 4, 5, 6, 1, 2 },
	[FROST] = { 5, 6, 3, 4, 1, 2 },
	[BLOOD] = { 1, 2, 3, 4, 5, 6 },
}

function Fight:isReady(slot)
	return self.runes[slot].readyAt <= self.now + EPSILON
end

-- The slots that pay for these runes now, or nil.
function Fight:pick(cost)
	local ready = 0
	for slot = 1, 6 do
		if self:isReady(slot) then ready = ready + 1 end
	end
	if ready < #cost then return nil end -- the usual case, so it is worth a shortcut
	local picked, used, missing = {}, {}, {}
	for _, want in ipairs(cost) do
		local found
		for slot = want * 2 - 1, want * 2 do
			if self.runes[slot].type == want and self:isReady(slot) then found = slot break end
		end
		if found then
			used[found] = true
			picked[#picked + 1] = found
		else
			missing[want] = true
		end
	end
	for _, want in ipairs(PAY_ORDER) do
		if missing[want] then
			local found
			for _, slot in ipairs(DEATH_ORDER[want]) do
				if not used[slot] and self.runes[slot].type == DEATH and self:isReady(slot) then found = slot break end
			end
			if not found then return nil end
			used[found] = true
			picked[#picked + 1] = found
		end
	end
	return picked
end

local function other(slot) return slot == 1 and 2 or 1 end

function Fight:spend(slots, landed, makesDeath)
	for _, slot in ipairs(slots) do
		local rune = self.runes[slot]
		-- Nothing off for a rune that was never used, or came back before the pull.
		local grace = rune.readyAt > 0 and min(RUNE_GRACE, self.now - rune.readyAt) or 0
		rune.cameBack = rune.readyAt
		if landed then
			rune.readyAt = self.now + RUNE_COOLDOWN - grace
			if slot ~= self.tapped then rune.type = rune.base end
			if makesDeath and rune.base == BLOOD then
				-- talents: Blood of the North, Reaping
				self.runes[slot == self.tapped and other(slot) or slot].type = DEATH
			end
		else
			rune.readyAt = self.now + RUNE_MISS
		end
	end
end

function Fight:gainPower(amount)
	self.rp = min(MAX_POWER, self.rp + amount)
end

-- blood_tap.go: turns one blood rune into a death rune, then brings one back.
function Fight:bloodTap()
	for slot = 1, 2 do
		if self.runes[slot].type ~= DEATH then
			self.runes[slot].type = DEATH
			self.tapped = slot
			break
		end
	end
	for slot = 1, 2 do
		if not self:isReady(slot) then
			self.runes[slot].readyAt = self.now
			break
		end
	end
	self:after(20, "Blood Tap", Fight.endBloodTap)
end

function Fight:endBloodTap()
	self:cancel("Blood Tap")
	if self.tapped then
		self.runes[self.tapped].type = self.runes[self.tapped].base
		self.tapped = nil
	end
end

function Fight:empower()
	for slot, rune in ipairs(self.runes) do
		if not self:isReady(slot) then rune.readyAt = self.now end
	end
end

-- Pressing --------------------------------------------------------------------

-- The runes and the runic power (negative when spent) of pressing it now.
function Fight:cost(key)
	local spell = spells[key]
	if key == "FrostStrike" then return nil, -self.character.frostStrikeCost end
	if key == "HowlingBlast" and self.auras.Rime then return nil, 0 end
	return spell.runes, self.character.power[key] or spell.power
end

function Fight:canPress(key)
	local spell = spells[key]
	local now = self.now + EPSILON
	if spell.gcd and max(self.gcdEnd, self.channelEnd) > now then return false end
	if (self.cooldownEnd[key] or 0) > now then return false end
	local runes, power = self:cost(key)
	if self.rp + power < 0 then return false end
	return not runes or self:pick(runes) ~= nil
end

-- Presses it now. Returns false, and does nothing, when that is not possible.
function Fight:press(key)
	if not self:canPress(key) then return false end
	local spell = spells[key]
	local runes, power = self:cost(key)
	local slots = runes and self:pick(runes)
	local landed = not spell.hit or self:lands(spell.hit, key)

	self:source(key).casts = self:source(key).casts + 1
	if spell.cooldown then
		self.cooldownEnd[key] = self.now + (self.character.cooldowns[key] or spell.cooldown)
	end
	if slots then self:spend(slots, landed, spell.death) end
	if power > 0 then
		if landed then self:gainPower(power) end
	elseif landed or not spell.refund then
		self.rp = self.rp + power
	end
	if spell.gcd then
		local length = self.auras["Unholy Presence"] and 1 or 1.5
		if spell.gcd == "spell" then length = max(1, length / self.castSpeed) end
		self.gcdEnd = self.now + length
	end

	local cast = Sim.casts[key]
	if cast then cast(self, landed) end
	self:afterCast(key, spell, slots)
	if spell.gcd then
		self:at(max(self.gcdEnd, self.channelEnd), "ready", function(f) f.player(f, "ready") end)
	end
	return true
end

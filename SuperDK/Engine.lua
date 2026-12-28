-- Decides which spell to press next. No game calls in here: State.lua describes
-- the fight as a plain table, and this file turns it into a list of spells.
-- The priorities themselves are in Unholy.lua and Frost.lua.
--
-- All times in the state are seconds from now.

SuperDK = SuperDK or {}

local Engine = {}
SuperDK.Engine = Engine

local min, max = math.min, math.max
local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4 -- same numbers as GetRuneType()

local REFRESH = 2.5        -- reapply a disease or Desolation this close to its end
local HOLD = 6             -- look ahead for disease runes when less than this is left
local TOO_LATE = 6         -- a target that dies sooner is not worth a disease
local PESTILENCE_WAIT = 10 -- enemies out of its reach must not make it repeat
local DECAY_SOON = 4       -- save runes when Death and Decay is this close
local ARMY_PAYS = 40       -- Army of the Dead needs a target that lives this long
local ARMY_CHANNEL = 4
local HORIZON = 10         -- how far ahead to look for the next usable spell
local RUNE_COOLDOWN = 10
local SOON = 0.05

Engine.REFRESH, Engine.HOLD, Engine.SOON = REFRESH, HOLD, SOON
Engine.BLOOD, Engine.UNHOLY, Engine.DEATH = BLOOD, UNHOLY, DEATH

-- runes: what it costs. rp: runic power gained (or spent, when negative).
-- melee: needs melee range. instant: does not use the global cooldown.
Engine.spells = {
	-- both
	IcyTouch          = { runes = { FROST }, rp = 10 },
	PlagueStrike      = { runes = { UNHOLY }, rp = 15, melee = true },
	BloodStrike       = { runes = { BLOOD }, rp = 10, melee = true },
	Pestilence        = { runes = { BLOOD }, rp = 10, melee = true },
	BloodBoil         = { runes = { BLOOD }, rp = 10, melee = true },
	DeathAndDecay     = { runes = { BLOOD, UNHOLY, FROST }, rp = 15, cooldown = 30 },
	DeathCoil         = { rp = -40 },
	HornOfWinter      = { rp = 10, cooldown = 20 },
	RaiseDead         = { rp = 0, cooldown = 180 },
	BloodTap          = { rp = 0, cooldown = 60, instant = true },
	EmpowerRuneWeapon = { rp = 25, cooldown = 300, instant = true },
	ArmyOfTheDead     = { runes = { BLOOD, UNHOLY, FROST }, rp = 15, cooldown = 600 },
	-- unholy
	ScourgeStrike     = { runes = { UNHOLY, FROST }, rp = 20, melee = true },
	GhoulFrenzy       = { runes = { UNHOLY }, rp = 10, cooldown = 10 },
	BoneShield        = { runes = { UNHOLY }, rp = 10, cooldown = 60 },
	SummonGargoyle    = { rp = -60, cooldown = 180 },
	-- frost
	Obliterate        = { runes = { UNHOLY, FROST }, rp = 20, melee = true },
	FrostStrike       = { rp = -40, melee = true }, -- 32 with its glyph
	HowlingBlast      = { runes = { UNHOLY, FROST }, rp = 15, cooldown = 8 }, -- free with Rime
	UnbreakableArmor  = { runes = { FROST }, rp = 10, cooldown = 60 },
}
local spells = Engine.spells

-- The runes a spell costs right now, or nil.
local function runeCost(s, key)
	if key == "HowlingBlast" and s.rime > 0 then return nil end
	return spells[key].runes
end

-- The change in runic power from pressing a spell right now.
local function powerChange(s, key)
	if key == "FrostStrike" then return -s.frostStrikeCost end
	if key == "HowlingBlast" and s.rime > 0 then return 0 end
	return spells[key].rp
end

-- Runes ---------------------------------------------------------------------

-- The runes that would pay `cost` at time `at`, or nil. Like the game, it uses
-- a matching rune first and a death rune only when there is none.
local function pay(runes, cost, at, noDeath)
	local used, picked = {}, {}
	for _, want in ipairs(cost) do
		local found
		for i, rune in ipairs(runes) do
			if not used[i] and rune.ready <= at + SOON then
				if rune.type == want then
					found = i
					break
				elseif rune.type == DEATH and not noDeath then
					found = found or i
				end
			end
		end
		if not found then return nil end
		used[found] = true
		picked[#picked + 1] = found
	end
	return picked
end

-- Seconds until `cost` can be paid.
local function payWait(runes, cost)
	local best
	if pay(runes, cost, 0) then return 0 end
	for _, rune in ipairs(runes) do
		if (not best or rune.ready < best) and pay(runes, cost, rune.ready) then
			best = rune.ready
		end
	end
	return best or RUNE_COOLDOWN
end
Engine.payWait = payWait

local function copyRunes(runes)
	local copy = {}
	for i, rune in ipairs(runes) do
		copy[i] = { base = rune.base, type = rune.type, ready = rune.ready }
	end
	return copy
end

local function spendRunes(runes, picked)
	for _, i in ipairs(picked) do
		runes[i].ready = RUNE_COOLDOWN
		runes[i].type = runes[i].base
	end
end

-- Would pressing `key` now make `goal` payable only after `deadline`, although
-- it can be paid in time otherwise?
local function delays(s, key, goal, deadline)
	local cost = runeCost(s, key)
	if not cost or payWait(s.runes, goal) > deadline then return false end
	local picked = pay(s.runes, cost, 0)
	if not picked then return false end
	local after = copyRunes(s.runes)
	spendRunes(after, picked)
	return payWait(after, goal) > deadline
end

-- Building blocks for the priority lists -------------------------------------

local function cooldown(s, key)
	return s.cooldowns[key] or 0
end
Engine.cooldown = cooldown

-- Can it be pressed right now? noDeath: without spending a death rune.
local function usable(s, key, noDeath)
	if not s.known[key] or cooldown(s, key) > SOON then return false end
	if spells[key].melee and not s.melee then return false end
	if s.rp + powerChange(s, key) < 0 then return false end
	local cost = runeCost(s, key)
	return not cost or pay(s.runes, cost, 0, noDeath) ~= nil
end
Engine.usable = usable

-- Usable without taking runes that something more important needs soon.
-- reserved: a list of { runes, deadline }.
function Engine.free(s, key, reserved, noDeath)
	if not usable(s, key, noDeath) then return false end
	for _, goal in ipairs(reserved) do
		if delays(s, key, goal[1], goal[2]) then return false end
	end
	return true
end

-- A spell for leftover blood runes. A death rune only when the next `strike`
-- does not become later without it.
function Engine.filler(s, key, reserved, strike)
	if Engine.free(s, key, reserved, true) then return true end
	local cost = spells[strike].runes
	return Engine.free(s, key, reserved) and not delays(s, key, cost, payWait(s.runes, cost) + SOON)
end

-- Will the target be dead before a refreshed disease pays off? In AoE its
-- diseases still have to spread.
function Engine.isDying(s)
	return not s.aoe and s.dying <= TOO_LATE
end

-- Icy Touch or Plague Strike when a disease is missing or about to drop. Also a
-- little early when the spec's main strike would take the runes they need.
function Engine.disease(s, strike)
	if Engine.isDying(s) then return nil end
	local shortest = min(s.ff, s.bp)
	local limit = REFRESH
	if shortest <= HOLD and usable(s, strike) and delays(s, strike, { UNHOLY, FROST }, shortest) then
		limit = HOLD
	end
	local frost = s.ff <= limit and usable(s, "IcyTouch")
	local plague = s.bp <= limit and usable(s, "PlagueStrike")
	if frost and plague then
		-- Blood Plague is worth more to unholy (Rage of Rivendare), Frost Fever to
		-- frost (Tundra Stalker, Howling Blast). That one gets the runes when they
		-- only cover one of the two.
		if not pay(s.runes, { FROST, UNHOLY }, 0) then
			return s.spec == "frost" and "IcyTouch" or "PlagueStrike"
		end
		return s.bp < s.ff and "PlagueStrike" or "IcyTouch"
	end
	return frost and "IcyTouch" or plague and "PlagueStrike" or nil
end

function Engine.shouldSpread(s)
	return s.aoe and s.undiseased > 0 and s.ff > 0 and s.bp > 0
		and s.sincePestilence >= PESTILENCE_WAIT and usable(s, "Pestilence")
end

-- Death and Decay needs three different runes, so nothing else may take one of
-- them when it is only moments away. Adds that to `reserved`.
function Engine.reserveDecay(s, reserved)
	if s.known.DeathAndDecay and cooldown(s, "DeathAndDecay") <= DECAY_SOON then
		reserved[#reserved + 1] = { spells.DeathAndDecay.runes, DECAY_SOON }
	end
end

-- Army of the Dead costs four seconds of strikes and pays off slowly, so it waits
-- until it is known how long the target lives. At math.huge that is not known.
function Engine.shouldCallArmy(s, reserved)
	return s.army and s.cds and s.inCombat and s.melee
		and s.dying >= ARMY_PAYS and s.dying < math.huge and Engine.free(s, "ArmyOfTheDead", reserved)
end

function Engine.powerFull(s, strike)
	return s.rp + spells[strike].rp > s.rpMax
end

-- Worth an Empower Rune Weapon: no rune is ready, most of the waiting is still
-- ahead, and its runic power fits. burst: the spec's own cooldown is running, and
-- more strikes now are worth more than a few seconds of runes.
function Engine.shouldEmpower(s, strike, burst)
	if not (s.inCombat and s.cds and usable(s, "EmpowerRuneWeapon")) then return false end
	if s.rp + spells.EmpowerRuneWeapon.rp > s.rpMax then return false end
	if burst then return payWait(s.runes, spells[strike].runes) >= 2 end
	local total = 0
	for _, rune in ipairs(s.runes) do
		if rune.ready <= SOON then return false end
		total = total + rune.ready
	end
	return total >= 24 and payWait(s.runes, spells[strike].runes) >= 2
end

function Engine.shouldRaiseDead(s)
	return s.canRaise and not s.pet and usable(s, "RaiseDead")
end

function Engine.bloodRuneOnCooldown(s)
	for _, rune in ipairs(s.runes) do
		if rune.base == BLOOD and rune.ready >= 3 then return true end
	end
	return false
end

-- Priority lists by spec: function(state) returning the best spell that can be
-- pressed right now, or nil.
Engine.priorities = {}

-- Looking ahead -------------------------------------------------------------

local TIMERS = { "ff", "bp", "desolation", "frenzy", "km", "rime", "dying" }

local function advance(s, seconds)
	local later = {}
	for k, v in pairs(s) do later[k] = v end
	later.gcd = max(0, s.gcd - seconds)
	for _, k in ipairs(TIMERS) do later[k] = max(0, s[k] - seconds) end
	later.sincePestilence = s.sincePestilence + seconds
	later.cooldowns = {}
	for k, v in pairs(s.cooldowns) do later.cooldowns[k] = max(0, v - seconds) end
	later.runes = copyRunes(s.runes)
	for _, rune in ipairs(later.runes) do rune.ready = max(0, rune.ready - seconds) end
	return later
end

-- The moments at which something new could become usable, soonest first.
local function moments(s)
	local list = { 0 }
	local function add(t)
		if t > 0 and t <= HORIZON then list[#list + 1] = t end
	end
	for _, rune in ipairs(s.runes) do add(rune.ready) end
	for _, left in pairs(s.cooldowns) do add(left) end
	for _, k in ipairs(TIMERS) do add(s[k] - REFRESH) end
	table.sort(list)
	return list
end

-- The first spell that can be pressed within `limit` seconds, the seconds until
-- then, and the state at that moment.
local function search(s, limit)
	local pick = Engine.priorities[s.spec]
	for _, t in ipairs(moments(s)) do
		if t > limit then return nil end
		local at = advance(s, t)
		local key = pick(at)
		if key then return key, t, at end
	end
end

local function find(s)
	local ready = advance(s, s.gcd)
	if not s.melee then
		-- Too far away: press what reaches if there is something right now,
		-- otherwise show the melee spell so the player knows what to walk up for.
		local key, t, at = search(ready, 1.5)
		if key then return key, s.gcd + t, at end
		ready.melee = true
		ready.army = false -- nobody can channel it on the way
	end
	local key, t, at = search(ready, HORIZON)
	if key then return key, s.gcd + t, at end
end

-- What the fight looks like after pressing `key`.
local function press(s, key)
	local spell = spells[key]
	local after = advance(s, 0)
	local cost = runeCost(s, key)
	if cost then
		local picked = pay(after.runes, cost, 0)
		spendRunes(after.runes, picked)
		if s.deathRunes and (key == "BloodStrike" or key == "Pestilence") then
			for _, i in ipairs(picked) do
				if after.runes[i].base == BLOOD then after.runes[i].type = DEATH end
			end
		end
	end
	after.rp = min(s.rpMax, s.rp + powerChange(s, key))
	if spell.cooldown then after.cooldowns[key] = spell.cooldown end
	after.gcd = spell.instant and 0 or key == "ArmyOfTheDead" and ARMY_CHANNEL or s.gcdLength

	if key == "IcyTouch" then after.ff, after.km = s.diseaseDuration, 0
	elseif key == "PlagueStrike" then after.bp = s.diseaseDuration
	elseif key == "FrostStrike" then after.km = 0
	elseif key == "HowlingBlast" then after.km, after.rime = 0, 0
	elseif key == "BloodStrike" then after.desolation = 20
	elseif key == "GhoulFrenzy" then after.frenzy = 30
	elseif key == "BoneShield" then after.boneShield = true
	elseif key == "HornOfWinter" then after.strengthBuff = true
	elseif key == "RaiseDead" then after.pet = true
	elseif key == "Pestilence" then
		after.undiseased = 0
		after.sincePestilence = 0
		if s.glyphDisease then after.ff, after.bp = s.diseaseDuration, s.diseaseDuration end
	elseif key == "EmpowerRuneWeapon" then
		for _, rune in ipairs(after.runes) do rune.ready = 0 end
	elseif key == "BloodTap" then
		-- Brings back a blood rune if one is spent; either way one turns to death.
		local tapped
		for _, rune in ipairs(after.runes) do
			if rune.base == BLOOD then
				if rune.ready > 0 then tapped = rune break end
				if rune.type == BLOOD then tapped = tapped or rune end
			end
		end
		if tapped then tapped.ready, tapped.type = 0, DEATH end
	end
	return after
end

-- The next spell and the seconds until it can be pressed.
function Engine.Next(s)
	local key, wait = find(s)
	return key, wait
end

-- The next `count` spells as { key =, wait = }. Only the first is certain; the
-- others assume the earlier ones were pressed and landed.
function Engine.Queue(s, count)
	local list, elapsed = {}, 0
	for i = 1, count do
		local key, wait, at = find(s)
		if not key then break end
		elapsed = elapsed + wait
		list[i] = { key = key, wait = elapsed }
		s = press(at, key)
	end
	return list
end

-- Before the pull -----------------------------------------------------------

-- Seconds before the pull, as in wowsims' rotations. Army's runes are back soon
-- after the pull, and Horn of Winter and the potion last as long as possible.
local ARMY_AT, HORN_AT, POTION_AT = 8, 2.5, 1

-- What is left to do before the pull, in order, as { key =, wait = }. "Potion" is
-- the only key that is not a spell.
-- pull: left = seconds to the pull, busy = seconds left of a channelled spell,
-- army = suggest it, potion = there is one to drink.
function Engine.Pull(s, pull)
	local list = {}
	local free = max(s.gcd, pull.busy) -- when the next spell can start
	local function add(key, at)
		if at < pull.left then list[#list + 1] = { key = key, wait = at } end
	end
	local function cast(key, at, seconds)
		add(key, at)
		free = at + seconds
	end

	if s.wantsPet and Engine.shouldRaiseDead(s) then cast("RaiseDead", free, s.gcdLength) end
	if not s.boneShield and usable(s, "BoneShield") then cast("BoneShield", free, s.gcdLength) end

	local at = max(pull.left - ARMY_AT, free)
	if pull.army and s.known.ArmyOfTheDead and cooldown(s, "ArmyOfTheDead") <= SOON
		and payWait(s.runes, spells.ArmyOfTheDead.runes) <= at and at + ARMY_CHANNEL <= pull.left then
		cast("ArmyOfTheDead", at, ARMY_CHANNEL)
	end

	at = max(pull.left - HORN_AT, free)
	if s.known.HornOfWinter and cooldown(s, "HornOfWinter") <= at then cast("HornOfWinter", at, s.gcdLength) end
	if pull.potion then add("Potion", max(pull.left - POTION_AT, pull.busy)) end
	list[#list + 1] = { key = "IcyTouch", wait = pull.left } -- how both rotations begin
	return list
end

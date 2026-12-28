-- Counts the enemies around the target from the combat log. The 3.3.5 client
-- cannot ask "how many enemies are near me", so an enemy counts when I damaged
-- it, or when it is beating on the same victim as my target: a pack on the tank
-- is standing together. My diseases tick at any distance, so after a target swap
-- an enemy that only they damage does not count while it fights somebody else.

SuperDK = SuperDK or {}

local Enemies = {}
Enemies.__index = Enemies
SuperDK.Enemies = Enemies

local band = bit.band

local FORGET = 5 -- seconds
local LOOK_BACK, LOOK_LEAST = 10, 3 -- seconds of health to judge by, at most and at least
local LOOK_EVERY, LOOK_PAUSE = 0.5, 2
local FRIENDLY = 0x10 -- COMBATLOG_OBJECT_REACTION_FRIENDLY
local BLOOD_PLAGUE, PESTILENCE = 55078, 50842
local DISEASES = { [55078] = true, [55095] = true, [50526] = true } -- and Wandering Plague

function Enemies.New(playerGUID)
	return setmetatable({
		player = playerGUID,
		hit = {},      -- [enemy] = when I last damaged it, other than by diseases
		sick = {},     -- [enemy] = when my diseases last damaged it
		swing = {},    -- [enemy] = when it last swung at somebody
		victim = {},   -- [enemy] = whom it swung at
		diseased = {}, -- [enemy] = true while it has my Blood Plague
		pestilence = -1000,
		seen = {},     -- { at =, health = } of the current target, oldest first
	}, Enemies)
end

local function forget(self, guid)
	self.hit[guid], self.sick[guid], self.diseased[guid] = nil, nil, nil
	self.swing[guid], self.victim[guid] = nil, nil
end

function Enemies:OnEvent(now, event, source, sourceFlags, dest, destFlags, spellId)
	if event == "UNIT_DIED" or event == "UNIT_DESTROYED" then
		if dest then forget(self, dest) end
	elseif event == "SWING_DAMAGE" or event == "SWING_MISSED" then
		if source == self.player then
			if band(destFlags, FRIENDLY) == 0 then self.hit[dest] = now end
		elseif source and band(sourceFlags, FRIENDLY) == 0 then
			self.swing[source], self.victim[source] = now, dest
		end
	elseif source == self.player then
		if event == "SPELL_DAMAGE" or event == "SPELL_PERIODIC_DAMAGE" then
			local list = DISEASES[spellId] and self.sick or self.hit
			if band(destFlags, FRIENDLY) == 0 then list[dest] = now end
		elseif event == "SPELL_CAST_SUCCESS" then
			if spellId == PESTILENCE then self.pestilence = now end
		elseif spellId == BLOOD_PLAGUE then
			if event == "SPELL_AURA_APPLIED" or event == "SPELL_AURA_REFRESH" then
				self.diseased[dest] = true
			elseif event == "SPELL_AURA_REMOVED" then
				self.diseased[dest] = nil
			end
		end
	end
end

-- Calls visit(guid) once for every enemy near the target, not the target itself.
local function others(self, now, target, targetVictim, visit)
	local hit, sick, swing, victim = self.hit, self.sick, self.swing, self.victim
	for guid, when in pairs(swing) do
		if now - when > FORGET then swing[guid], victim[guid] = nil, nil end
	end
	for guid, when in pairs(hit) do
		if now - when > FORGET then
			hit[guid] = nil
		elseif guid ~= target then
			visit(guid)
		end
	end
	for guid, when in pairs(sick) do
		local elsewhere = targetVictim and victim[guid] and victim[guid] ~= targetVictim
		if now - when > FORGET then
			sick[guid] = nil
		elseif guid ~= target and not hit[guid] and not elsewhere then
			visit(guid)
		end
	end
	for guid in pairs(swing) do
		if guid ~= target and targetVictim and victim[guid] == targetVictim and not hit[guid] and not sick[guid] then
			visit(guid)
		end
	end
end

function Enemies:Count(now, target, targetVictim)
	local count = target and 1 or 0
	others(self, now, target, targetVictim, function() count = count + 1 end)
	return count
end

-- Enemies near the target that do not have my Blood Plague.
function Enemies:Undiseased(now, target, targetVictim)
	local count = 0
	others(self, now, target, targetVictim, function(guid)
		if not self.diseased[guid] then count = count + 1 end
	end)
	return count
end

function Enemies:SincePestilence(now)
	return now - self.pestilence
end

-- Seconds until the target dies if it keeps losing health like in the last ten
-- seconds, math.huge when that cannot be told. health is a share, from 0 to 1.
function Enemies:TimeToDie(now, target, health)
	local seen = self.seen
	local last = seen[#seen]
	if target ~= self.seenTarget or last and now - last.at > LOOK_PAUSE then
		self.seenTarget, self.seen = target, {}
		seen, last = self.seen, nil
	end
	if not target then return math.huge end
	if health >= 1 then -- the fight has not begun, so this time says nothing
		self.seen = {}
		seen, last = self.seen, nil
	end
	if not last or now - last.at >= LOOK_EVERY then seen[#seen + 1] = { at = now, health = health } end
	while now - seen[1].at > LOOK_BACK do table.remove(seen, 1) end
	local seconds, lost = now - seen[1].at, seen[1].health - health
	if seconds < LOOK_LEAST or lost <= 0 then return math.huge end
	return health * seconds / lost
end

-- A new zone or fight: everything seen so far is stale.
function Enemies:Reset()
	for _, list in ipairs({ self.hit, self.sick, self.swing, self.victim, self.diseased }) do
		for guid in pairs(list) do list[guid] = nil end
	end
	self.seen, self.seenTarget = {}, nil
end

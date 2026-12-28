-- The addon as the player of a simulated fight: describes the fight the way
-- State.lua does in the game, asks the engine what to press, and presses it.

Sim = Sim or {}

local max, huge = math.max, math.huge

-- The addon looks at the fight every 0.1 seconds.
local REACTION = 0.1
-- State.lua needs that long to see how fast the target loses health.
local KNOWS_DYING = 3
local SOON = SuperDK.Engine.SOON

-- The same table as State.Read; a test checks that the fields stay the same.
-- mode: "single" or "aoe", as with /sdk mode.
function Sim.describe(f, mode)
	local c, target = f.character, f.targets[1]
	local runes, known, cooldowns = {}, {}, {}
	for i, rune in ipairs(f.runes) do
		runes[i] = { base = rune.base, type = rune.type, ready = max(0, rune.readyAt - f.now) }
	end
	for _, key in ipairs(c.known) do
		known[key] = true
		-- State.lua cannot tell a cooldown of about 10 seconds from the wait for a
		-- rune, so Ghoul Frenzy always looks ready to the addon.
		local left = key == "GhoulFrenzy" and 0 or max(0, (f.cooldownEnd[key] or 0) - f.now)
		cooldowns[key] = left
	end
	local undiseased = 0
	for i = 2, #f.targets do
		if not f.targets[i].bp then undiseased = undiseased + 1 end
	end
	if mode == "aoe" and #f.targets == 1 then undiseased = 1 end
	return {
		spec = f.spec,
		gcd = max(0, max(f.gcdEnd, f.channelEnd) - f.now),
		gcdLength = f.auras["Unholy Presence"] and 1 or 1.5,
		inCombat = true,
		melee = true,
		runes = runes,
		rp = f.rp,
		rpMax = 130,
		ff = f:diseaseLeft(target, "ff"),
		bp = f:diseaseLeft(target, "bp"),
		diseaseDuration = 3 * c.diseaseTicks,
		glyphDisease = c.glyphOfDisease,
		frostStrikeCost = c.frostStrikeCost,
		km = f:left("Killing Machine"),
		rime = f:left("Rime"),
		desolation = f:left("Desolation"),
		hasDesolation = f.spec == "unholy",
		deathRunes = true,
		pet = f:hasGhoul(),
		wantsPet = c.masterOfGhouls or false,
		canRaise = true,
		frenzy = f:left("Ghoul Frenzy"),
		boneShield = f.auras["Bone Shield"] ~= nil,
		strengthBuff = true, -- from the raid
		enemies = #f.targets,
		undiseased = undiseased,
		sincePestilence = f.now - (f.pestilenceAt or -huge),
		-- in the game an estimate, good enough within 40%
		dying = f.now >= KNOWS_DYING and f.length - f.now or huge,
		cooldowns = cooldowns,
		known = known,
		aoe = mode == "aoe",
		cds = true,
		shortCds = true,
		useFrenzy = true,
		dndSingle = false,
		army = true,
	}
end

-- How the fight begins: buffs up, everything ready, Horn of Winter and a potion
-- just before the pull.
local function start(f)
	f:gain("Blood Presence", huge)
	f:gain("Bloodlust", 40)
	f:gain("Potion of Speed", 14)
	f.rp = 10
	f.cooldownEnd.HornOfWinter = 17.5
	f.cooldownEnd.Potion = 59
	if f.spec == "unholy" then
		f:gain("Bone Shield", 300)
		f:summonMaster()
	end
end

-- The addon does not suggest these, so they always go together with the spec's
-- own cooldown.
local BURST = { UnbreakableArmor = true, SummonGargoyle = true }
local WITH_BURST = { "Hyperspeed", "BloodFury", "Potion" }

-- options.mode: "single" or "aoe". Returns a player for Sim.New.
function Sim.addon(options)
	local pressing = false -- a decision was made and the finger is on its way
	local waitingSince

	local think

	local function press(f, key)
		pressing = false
		if f:press(key) then
			if BURST[key] then
				for _, item in ipairs(WITH_BURST) do f:press(item) end
			end
			if f.gcdEnd <= f.now then think(f) end -- it did not start the global cooldown
		else
			f.refused = f.refused + 1
			think(f)
		end
	end

	function think(f)
		if pressing or max(f.gcdEnd, f.channelEnd) > f.now + 1e-6 then return end
		local spell = SuperDK.Engine.Queue(Sim.describe(f, options.mode), 1)[1]
		if spell and not Sim.spells[spell.key] then
			error("the simulator does not know the spell " .. tostring(spell.key), 0)
		end
		if spell and spell.wait <= SOON then
			if waitingSince then f.idle = f.idle + f.now - waitingSince end
			waitingSince = nil
			pressing = true
			f:after(REACTION, "press", function() press(f, spell.key) end)
			return
		end
		waitingSince = waitingSince or f.now
		-- Nothing in sight: look again in a while.
		f:after(spell and spell.wait or 1, "think", think)
	end

	return function(f, event)
		if event == "start" then
			start(f)
			f:at(0, "think", think)
		elseif event == "end" then
			if waitingSince then f.idle = f.idle + f.now - waitingSince end
		elseif event ~= "swing" then
			think(f)
		end
	end
end

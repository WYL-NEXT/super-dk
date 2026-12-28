-- The simulated fight behind dps.py: the game rules it must follow.
-- Whether its damage is right is a different question, answered by
-- `python tests/dps.py --verify`.

local BLOOD, UNHOLY, FROST, DEATH = 1, 2, 3, 4

-- A fight in which nothing is pressed by itself. Rolls are 0.999 unless a test
-- sets them: attacks land, nothing crits, nothing procs.
local function fight(character, options)
	options = options or {}
	local f = Sim.New({
		character = character, seed = options.seed or 1, length = options.length or 300,
		targets = options.targets, player = function() end,
	})
	f.fixed = options.rolls or {}
	f.roll = function(self, stream) return self.fixed[stream] or 0.999 end
	f:run(options.from or 10)
	f.rp = 0
	return f
end

local function types(f)
	local list = {}
	for i, rune in ipairs(f.runes) do list[i] = rune.type end
	return table.concat(list, " ")
end

-- Seconds until each rune is ready.
local function waits(f)
	local list = {}
	for i, rune in ipairs(f.runes) do list[i] = string.format("%g", math.max(0, rune.readyAt - f.now)) end
	return table.concat(list, " ")
end

local function spend(f, ...)
	for _, i in ipairs({ ... }) do f.runes[i].readyAt = f.now + 9 end
end

-- Runes ---------------------------------------------------------------------

test("a rune that waited gets up to 2.5 seconds off its next cooldown", function()
	for waited, cooldown in pairs({ [0] = 10, [1] = 9, [2.5] = 7.5, [5] = 7.5 }) do
		local f = fight("frost")
		f.runes[5].readyAt = f.now - waited
		f:press("IcyTouch")
		near(f.runes[5].readyAt - f.now, cooldown)
	end
end)

test("a rune that was never used gets nothing off", function()
	local f = fight("frost")
	f:press("IcyTouch")
	near(f.runes[5].readyAt - f.now, 10)
end)

test("Obliterate takes death runes only for what is missing", function()
	local f = fight("frost")
	f.runes[1].type = DEATH
	f:press("Obliterate")
	eq(waits(f), "0 0 10 0 10 0")

	f = fight("frost")
	f.runes[1].type = DEATH
	spend(f, 5, 6)
	f:press("Obliterate")
	eq(waits(f), "10 0 10 0 9 9")
	eq(types(f), "1 1 2 2 3 3") -- a spent death rune is a blood rune again
end)

test("a spell that cannot be paid cannot be pressed", function()
	local f = fight("frost")
	spend(f, 5, 6)
	eq(f:canPress("Obliterate"), false)
	eq(f:canPress("FrostStrike"), false) -- no runic power
	f.rp = 32
	eq(f:canPress("FrostStrike"), true)
end)

test("Blood Strike and Pestilence turn their blood rune into a death rune", function()
	for _, character in ipairs({ "frost", "unholy" }) do
		local f = fight(character)
		f:press("BloodStrike")
		eq(types(f), "4 1 2 2 3 3")
		f:run(f.gcdEnd)
		f:press("Pestilence")
		eq(types(f), "4 4 2 2 3 3")
	end
end)

test("Blood Tap brings a spent blood rune back as a death rune for 20 seconds", function()
	local f = fight("frost")
	spend(f, 1, 2)
	f:press("BloodTap")
	eq(waits(f), "0 9 0 0 0 0")
	eq(types(f), "4 1 2 2 3 3")
	eq(f.rp, 10)
	f:run(f.now + 19.9)
	eq(types(f), "4 1 2 2 3 3")
	f:run(f.now + 0.2)
	eq(types(f), "1 1 2 2 3 3")
end)

test("a tapped rune stays a death rune when it is spent", function()
	local f = fight("frost")
	spend(f, 1, 2, 5, 6)
	f:press("BloodTap")
	f:press("UnbreakableArmor")
	eq(types(f), "4 1 2 2 3 3")
	near(f.runes[1].readyAt - f.now, 10)
end)

test("Empower Rune Weapon readies every rune and gives 25 runic power", function()
	local f = fight("unholy")
	spend(f, 1, 2, 3, 4, 5, 6)
	f:press("EmpowerRuneWeapon")
	eq(waits(f), "0 0 0 0 0 0")
	eq(f.rp, 25)
end)

test("a dodged rune spell costs 1.5 seconds of its runes and gives nothing", function()
	local f = fight("unholy", { rolls = { ["hit ScourgeStrike"] = 0.001 } })
	f.runes[1].type = DEATH
	spend(f, 5, 6)
	f:press("ScourgeStrike")
	eq(waits(f), "1.5 0 1.5 0 9 9")
	eq(types(f), "4 1 2 2 3 3")
	eq(f.rp, 0)
end)

-- Runic power ---------------------------------------------------------------

local function gains(character, key, options)
	local f = fight(character, options)
	if options and options.rime then f:gain("Rime", 15) end
	f:press(key)
	return f.rp
end

test("runic power depends on the talents", function()
	eq(gains("frost", "IcyTouch"), 15)
	eq(gains("frost", "PlagueStrike"), 10)
	eq(gains("frost", "Obliterate"), 20)
	eq(gains("unholy", "IcyTouch"), 10)
	eq(gains("unholy", "PlagueStrike"), 15)
	eq(gains("unholy", "ScourgeStrike"), 20)
end)

test("Howling Blast gives 5 more for every enemy it hits", function()
	eq(gains("frost", "HowlingBlast"), 20)
	eq(gains("frost", "HowlingBlast", { targets = 2 }), 25)
	eq(gains("frost", "HowlingBlast", { rime = true }), 5)
end)

test("runic power stops at 130", function()
	local f = fight("frost")
	f.rp = 125
	f:press("Obliterate")
	eq(f.rp, 130)
end)

-- Global cooldown -------------------------------------------------------------

test("strikes start 1.5 seconds, the instant cooldowns nothing", function()
	local f = fight("frost")
	for _, key in ipairs({ "UnbreakableArmor", "BloodTap", "EmpowerRuneWeapon" }) do
		f:press(key)
		eq(f.gcdEnd <= f.now, true)
	end
	f:press("Obliterate")
	near(f.gcdEnd - f.now, 1.5)
	eq(f:canPress("Obliterate"), false)
end)

test("haste shortens the global cooldown of spells, not below 1 second", function()
	local f = fight("unholy")
	f.rp = 80
	f:press("DeathCoil")
	-- 3% and 5% from the raid, 261 haste rating
	near(f.gcdEnd - f.now, 1.5 / (1.03 * 1.05 * (1 + 261 / 3278.9989)))
	f:run(f.gcdEnd)
	f:gain("Bloodlust", 40)
	f:gain("Potion of Speed", 15)
	f:press("DeathCoil")
	near(f.gcdEnd - f.now, 1)
end)

-- Luck ------------------------------------------------------------------------

test("each kind of luck has its own numbers", function()
	local function draw(other)
		local f = Sim.New({ character = "frost", seed = 7, length = 60, player = function() end })
		for _ = 1, other do f:roll("a") end
		return f:roll("b")
	end
	eq(draw(0), draw(100))
	local f = Sim.New({ character = "frost", seed = 7, length = 60, player = function() end })
	ne(f:roll("a"), f:roll("b"))
end)

test("random numbers are spread evenly", function()
	local f = Sim.New({ character = "frost", seed = 3, length = 60, player = function() end })
	local sum, low = 0, 0
	for _ = 1, 20000 do
		local x = f:roll("a")
		sum = sum + x
		if x < 0.1 then low = low + 1 end
	end
	eq(math.abs(sum / 20000 - 0.5) < 0.01, true)
	eq(math.abs(low / 20000 - 0.1) < 0.01, true)
end)

-- Damage ------------------------------------------------------------------------

local function dealt(f, source) return f.sources[source] and f.sources[source].damage or 0 end
local function hits(f, source) return f.sources[source] and f.sources[source].hits or 0 end

-- Damage that `fn` adds to a source.
local function adds(f, source, fn)
	local before = dealt(f, source)
	fn()
	return dealt(f, source) - before
end

test("armor lets the right share of a hit through", function()
	local f = fight("frost", { from = 1 })
	-- 10,643 armor; the raid's armor debuffs take a few seconds to stack
	eq(string.format("%.4f", f:armor(f.targets[1], 0)), "0.6108")
	f:run(5)
	eq(string.format("%.4f", f:armor(f.targets[1], 0)), "0.6532")
	eq(f:armor(f.targets[1], 1) > f:armor(f.targets[1], 0), true)
end)

test("a two-hand white hit is weapon damage plus attack power", function()
	local f = fight("unholy", { rolls = { ["weapon"] = 0.5 } })
	local armor = f:armor(f.targets[1], f.armorPen)
	local hit = adds(f, "White", function() f:white(1) end)
	near(hit / (((1273 + 3.7 * 8950.4205 / 14) * 1.03 + 8) * 1.04 * armor), 1)
end)

test("a disease keeps the attack power from when it was applied", function()
	local function tick(before, after)
		local f = fight("frost")
		if before then f:gain("Blood Fury", 100) end
		f:press("IcyTouch")
		if after then f:gain("Blood Fury", 100) end
		return adds(f, "Frost Fever", function() f:run(f.now + 3.1) end)
	end
	local plain = tick(false, false)
	eq(plain > 0, true)
	eq(tick(false, true), plain)
	eq(tick(true, false) > plain, true)
end)

test("diseases tick every 3 seconds, 5 times for frost and 7 for unholy", function()
	for character, count in pairs({ frost = 5, unholy = 7 }) do
		local f = fight(character)
		f:press("IcyTouch")
		f:run(12.9)
		eq(hits(f, "Frost Fever"), 0)
		f:run(13.1)
		eq(hits(f, "Frost Fever"), 1)
		f:run(60)
		eq(hits(f, "Frost Fever"), count)
		eq(f:diseaseLeft(f.targets[1], "ff"), 0)
	end
end)

test("Pestilence with its glyph refreshes the diseases and keeps their rhythm", function()
	local f = fight("frost")
	f:press("IcyTouch")
	f:run(12)
	f:press("Pestilence")
	near(f:diseaseLeft(f.targets[1], "ff"), 15)
	eq(f:diseaseLeft(f.targets[1], "bp"), 0)
	f:run(13.1)
	eq(hits(f, "Frost Fever"), 1)
	f:run(27.1)
	eq(hits(f, "Frost Fever"), 5)
	eq(f:diseaseLeft(f.targets[1], "ff"), 0)
end)

test("without the glyph Pestilence does not refresh the target", function()
	local f = fight("unholy")
	f:press("IcyTouch")
	f:run(12)
	f:press("Pestilence")
	near(f:diseaseLeft(f.targets[1], "ff"), 19)
end)

test("Killing Machine makes both hits of a Frost Strike crit, once", function()
	local function strike(proc)
		local f = fight("frost", { rolls = { weapon = 0.5 } })
		f.rp = 100
		if proc then f:gain("Killing Machine", 30) end
		local main = adds(f, "FrostStrike", function() f:press("FrostStrike") end)
		eq(f:left("Killing Machine"), 0)
		return main, dealt(f, "FrostStrike off hand")
	end
	local main, off = strike(false)
	local critMain, critOff = strike(true)
	near(critMain / main, 2.537)
	near(critOff / off, 2.537)
end)

test("Rime makes Howling Blast free and readies it", function()
	local f = fight("frost", { rolls = { Rime = 0.1 } })
	f:press("HowlingBlast")
	f:run(f.gcdEnd)
	eq(f:canPress("HowlingBlast"), false)
	f:press("Obliterate")
	spend(f, 1, 2, 3, 4, 5, 6)
	f:run(f.gcdEnd)
	eq(f:canPress("HowlingBlast"), true)
	f:press("HowlingBlast")
	eq(f:left("Rime"), 0)
end)

test("Obliterate does 12% more in the last 35% of the fight", function()
	local function strike(from)
		local f = fight("frost", { from = from, length = 100, rolls = { weapon = 0.5 } })
		f:press("Obliterate")
		return dealt(f, "Obliterate")
	end
	near(strike(66) / strike(64), 1.12)
end)

test("Scourge Strike's shadow part needs diseases", function()
	local f = fight("unholy")
	f:press("ScourgeStrike")
	eq(dealt(f, "ScourgeStrike shadow"), 0)
	f:run(f.gcdEnd)
	f:press("IcyTouch")
	f:run(f.gcdEnd)
	f:press("EmpowerRuneWeapon")
	f:press("ScourgeStrike")
	eq(dealt(f, "ScourgeStrike shadow") > 0, true)
end)

test("with two enemies strikes hit one and area damage hits both", function()
	local f = fight("frost", { targets = 2 })
	f:press("IcyTouch")
	f:run(f.gcdEnd)
	f:press("PlagueStrike")
	f:run(f.gcdEnd)
	eq(f:diseaseLeft(f.targets[2], "ff"), 0)
	f:press("Pestilence")
	near(f:diseaseLeft(f.targets[2], "ff"), 15)
	near(f:diseaseLeft(f.targets[2], "bp"), 15)
	f:press("EmpowerRuneWeapon")
	f:run(f.gcdEnd)
	f:press("Obliterate")
	eq(hits(f, "Obliterate"), 1)
	f:press("BloodTap")
	f:press("EmpowerRuneWeapon")
	f:run(f.gcdEnd + 10)
	f:press("HowlingBlast")
	eq(hits(f, "HowlingBlast"), 2)
end)

test("Blood Boil hits both enemies, half again as hard with diseases", function()
	local f = fight("unholy", { targets = 2 })
	local plain = adds(f, "BloodBoil", function() f:press("BloodBoil") end)
	eq(hits(f, "BloodBoil"), 2)
	eq(f.rp, 10)
	f:run(f.gcdEnd)
	for _, target in ipairs(f.targets) do f:infect(target, "ff") end
	near(adds(f, "BloodBoil", function() f:press("BloodBoil") end) / plain, 1.5)
end)

test("Death and Decay hits at once and then ten times", function()
	local f = fight("unholy", { targets = 2 })
	f:press("DeathAndDecay")
	eq(hits(f, "DeathAndDecay"), 2)
	f:run(f.now + 30)
	eq(hits(f, "DeathAndDecay"), 22)
end)

test("the ghoul of Raise Dead fights for a minute", function()
	local f = fight("frost")
	f:press("RaiseDead")
	eq(f:hasGhoul(), true)
	f:run(f.now + 59)
	local before = hits(f, "Ghoul")
	eq(before > 20, true)
	f:run(f.now + 2)
	eq(f:hasGhoul(), false)
	local after = hits(f, "Ghoul")
	f:run(f.now + 20)
	eq(hits(f, "Ghoul"), after)
end)

-- The addon as the player ----------------------------------------------------------

-- Runs State.Read against a client in which nothing special is happening.
local function stateFields()
	local function known(name) return type(name) == "number" and "spell " .. name or name end
	local client = {
		GetTime = function() return 100 end,
		UnitGUID = function(unit) return unit end,
		GetSpellInfo = known,
		UnitAura = function() end,
		UnitChannelInfo = function() end,
		GetSpellCooldown = function() return 0, 0 end,
		GetRuneCooldown = function() return 0, 10, true end,
		GetRuneType = function(i) return math.floor((i + 1) / 2) end,
		UnitPower = function() return 0 end,
		UnitHealth = function() return 1 end,
		UnitHealthMax = function() return 1 end,
		UnitPowerMax = function() return 130 end,
		UnitExists = function() return true end,
		UnitIsDeadOrGhost = function() return false end,
		UnitAffectingCombat = function() return true end,
		IsSpellInRange = function() return 1 end,
		GetItemCount = function() return 1 end,
		GetNumTalentTabs = function() return 0 end,
		GetGlyphSocketInfo = function() end,
		GetItemIcon = function() end,
	}
	for name, fn in pairs(client) do _G[name] = fn end
	SuperDK.State.Refresh()
	local s = SuperDK.State.Read({ mode = "single", cds = "always", frenzy = true, dnd = false, army = true }, {
		Count = function() return 1 end,
		Undiseased = function() return 0 end,
		SincePestilence = function() return 100 end,
		TimeToDie = function() return math.huge end,
	})
	for name in pairs(client) do _G[name] = nil end
	return s
end

test("the simulator describes the fight with the same fields as State.Read", function()
	local real = stateFields()
	for _, character in ipairs({ "frost", "unholy" }) do
		local ours = Sim.describe(fight(character), "single")
		for key, value in pairs(real) do
			if type(ours[key]) ~= type(value) then
				error("the simulator's " .. key .. " is a " .. type(ours[key]) .. ", State.Read's a " .. type(value))
			end
		end
		for key in pairs(ours) do
			if real[key] == nil then error("State.Read has no " .. key) end
		end
		for key in pairs(real.runes[1]) do ne(ours.runes[1][key], nil) end
	end
end)

test("the simulator tells the addon what is going on", function()
	local f = fight("frost", { targets = 2, from = 8 })
	local s = Sim.describe(f, "single")
	eq(s.spec, "frost")
	eq(s.enemies, 2)
	eq(s.undiseased, 1)
	eq(s.sincePestilence, math.huge)
	near(s.dying, 292) -- the target dies when the fight ends
	eq(Sim.describe(fight("frost", { from = 2 }), "single").dying, math.huge) -- not known in the first 3 seconds
	eq(s.army, true)
	eq(s.aoe, false)
	eq(s.km + s.rime + s.desolation + s.ff + s.bp + s.gcd + s.rp, 0)
	eq(s.pet, false)
	eq(s.wantsPet, false)
	eq(s.hasDesolation, false)
	eq(s.boneShield, false)
	eq(s.diseaseDuration, 15)
	eq(s.glyphDisease, true)
	eq(s.frostStrikeCost, 32)
	eq(s.known.Obliterate, true)
	eq(s.known.ScourgeStrike, nil)

	f:press("RaiseDead")
	f:run(10)
	f:press("IcyTouch")
	f:run(12)
	f:press("PlagueStrike")
	f:run(14)
	f:press("Pestilence")
	f:gain("Killing Machine", 30)
	f:gain("Rime", 15)
	f:press("BloodTap")
	f:run(14.5)
	s = Sim.describe(f, "aoe")
	eq(s.aoe, true)
	eq(s.undiseased, 0)
	near(s.sincePestilence, 0.5)
	near(s.km, 29.5)
	near(s.rime, 14.5)
	near(s.ff, 14.5)
	near(s.bp, 14.5)
	eq(s.pet, true)
	near(s.gcd, f.gcdEnd - 14.5)
	eq(s.gcd > 0, true)
	eq(s.rp, f.rp)
	eq(s.rp > 0, true)
	near(s.cooldowns.BloodTap, f.cooldownEnd.BloodTap - 14.5)
	eq(s.cooldowns.BloodTap > 0, true)
	eq(s.cooldowns.Obliterate, 0)
	for i, rune in ipairs(s.runes) do
		eq(rune.base, math.floor((i + 1) / 2))
		eq(rune.type, f.runes[i].type)
		near(rune.ready, math.max(0, f.runes[i].readyAt - 14.5))
	end
	near(s.runes[5].ready, 5.5) -- Icy Touch
	near(s.runes[3].ready, 7.5) -- Plague Strike

	f:run(40) -- the diseases, the procs and the global cooldown are over
	s = Sim.describe(f, "aoe")
	eq(s.undiseased, 1)
	eq(s.ff + s.bp + s.rime + s.gcd, 0)
	near(s.km, 4)
end)

test("the simulator tells the unholy addon about its own auras and pets", function()
	local f = fight("unholy")
	local s = Sim.describe(f, "aoe")
	eq(s.spec, "unholy")
	eq(s.enemies, 1)
	eq(s.undiseased, 1) -- forced AoE expects more enemies, as in State.lua
	eq(Sim.describe(f, "single").undiseased, 0)
	eq(s.hasDesolation, true)
	eq(s.wantsPet, true)
	eq(s.diseaseDuration, 21)
	eq(s.glyphDisease, false)
	eq(s.desolation + s.frenzy, 0)
	f:gain("Desolation", 20)
	f:gain("Ghoul Frenzy", 30)
	f:gain("Bone Shield", 300)
	f:summonMaster()
	f:run(11)
	s = Sim.describe(f, "single")
	near(s.desolation, 19)
	near(s.frenzy, 29)
	eq(s.boneShield, true)
	eq(s.pet, true)
end)

local function playWith(queue)
	local real = SuperDK.Engine.Queue
	SuperDK.Engine.Queue = queue
	local ok, result = pcall(Sim.Play, {
		character = "frost", seed = 1, length = 30, player = Sim.addon({ mode = "single" }),
	})
	SuperDK.Engine.Queue = real
	if not ok then error(result, 0) end
	return result
end

test("a rotation that says nothing still reaches the end of the fight", function()
	local result = playWith(function() return {} end)
	eq(result.length, 30)
	eq(result.damage > 0, true)
	eq(result.refused, 0)
	eq(result.idle > 25, true)
end)

test("presses that the game refuses are counted", function()
	local result = playWith(function() return { { key = "UnbreakableArmor", wait = 0 } } end)
	eq(result.sources.UnbreakableArmor.casts, 1)
	eq(result.refused > 50, true)
end)

test("the addon keeps both diseases up and wastes no time", function()
	for _, character in ipairs({ "frost", "unholy" }) do
		local result = Sim.Play({ character = character, seed = 5, length = 60, player = Sim.addon({ mode = "single" }) })
		eq(result.damage > 60 * 5000, true)
		eq(result.uptime.diseases > 1 - 5 / 60, true)
		eq(result.refused, 0)
		eq(result.idle < 6, true)
	end
end)

test("the potion before the pull blocks the next one for a minute", function()
	local f = Sim.New({ character = "frost", seed = 1, length = 300, player = Sim.addon({ mode = "single" }) })
	f:run(58)
	eq(f.sources.UnbreakableArmor.casts, 1)
	eq(f.sources.Potion, nil)
	f:run(300)
	eq(f.sources.Potion.casts, 1)
end)

test("the same seed gives the same fight", function()
	local function play(seed)
		return Sim.Play({ character = "unholy", seed = seed, length = 60, player = Sim.addon({ mode = "single" }) }).damage
	end
	eq(play(11), play(11))
	ne(play(11), play(12))
end)

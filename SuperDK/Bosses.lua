-- The bosses of the level 80 dungeons. To the game they are ordinary elites, so
-- they are recognised by their creature id, which is the same in every language
-- and on normal and heroic. The ids come from Deadly Boss Mods and AzerothCore.

SuperDK = SuperDK or {}

SuperDK.Dungeons = {
	["Utgarde Keep"] = { 23953, 24200, 24201, 23954, 23980 }, -- Ingvar twice: he comes back
	["Utgarde Pinnacle"] = { 26668, 26687, 26693, 26861 },
	["The Nexus"] = { 26731, 26763, 26794, 26723, 26796, 26798 },
	["The Oculus"] = { 27654, 27447, 27655, 27656 },
	["Azjol-Nerub"] = { 28684, 28921, 29120 },
	["Ahn'kahet"] = { 29309, 29308, 29310, 29311, 30258 },
	["Drak'Tharon Keep"] = { 26630, 26631, 27483, 26632 },
	["The Violet Hold"] = { 29315, 29313, 29312, 29316, 29266, 29314, 31134 },
	["Gundrak"] = { 29304, 29305, 29306, 29307, 29573, 29932 },
	["Halls of Stone"] = { 27977, 27975, 27978 },
	["Halls of Lightning"] = { 28586, 28587, 28546, 28923 },
	["The Culling of Stratholme"] = { 26529, 26530, 26532, 26533, 32273 },
	["Trial of the Champion"] = {
		34657, 34701, 34702, 34703, 34705, 35569, 35570, 35571, 35572, 35617, 34928, 35119, 35451,
	},
	["The Forge of Souls"] = { 36497, 36502 },
	["Pit of Saron"] = { 36494, 36476, 36658 },
	["Halls of Reflection"] = { 38112, 38113 },
	-- Coren Direbrew, the Headless Horseman, Ahune, Apothecary Hummel
	["Holidays"] = { 23872, 23682, 25740, 36296 },
}

local isBoss = {}
for _, ids in pairs(SuperDK.Dungeons) do
	for _, id in ipairs(ids) do isBoss[id] = true end
end

-- guid: "0xF130", then six digits for the creature's id and six of its own. The
-- fourth digit is 3 for a creature and 5 for one that can be ridden.
function SuperDK.IsDungeonBoss(guid)
	local id = guid and guid:match("^0x%x%x[35]%x(%x%x%x%x%x%x)%x%x%x%x%x%x$")
	return id and isBoss[tonumber(id, 16)] or false
end

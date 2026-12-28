-- Finds the key that is bound to a spell on the action bars.

SuperDK = SuperDK or {}

local Keys = {}
SuperDK.Keys = Keys

local bound = {} -- [spell name, or "item:" and its id] = key text

-- First slot of each default bar that has its own key bindings.
local BARS = {
	{ 1, "ACTIONBUTTON" },
	{ 61, "MULTIACTIONBAR1BUTTON" }, -- bottom left
	{ 49, "MULTIACTIONBAR2BUTTON" }, -- bottom right
	{ 25, "MULTIACTIONBAR3BUTTON" }, -- right
	{ 37, "MULTIACTIONBAR4BUTTON" }, -- second right
}

local function keyForSlot(slot)
	for _, bar in ipairs(BARS) do
		if slot >= bar[1] and slot < bar[1] + 12 then
			local key = GetBindingKey(bar[2] .. (slot - bar[1] + 1))
			if key then return key end
		end
	end
	return GetBindingKey("CLICK BT4Button" .. slot .. ":LeftButton") -- Bartender4
end

local function spellInSlot(slot)
	local kind, id, _, spellId = GetActionInfo(slot)
	if kind == "spell" and spellId then return (GetSpellInfo(spellId)) end
	if kind == "macro" and id then return (GetMacroSpell(id)) end
	if kind == "item" and id then return "item:" .. id end
end

function Keys.Refresh()
	for name in pairs(bound) do bound[name] = nil end
	for slot = 1, 120 do
		local name = spellInSlot(slot)
		if name and not bound[name] then
			local key = keyForSlot(slot)
			if key then bound[name] = GetBindingText(key, "KEY_", 1) end
		end
	end
end

function Keys.Get(spellName)
	return bound[spellName] or ""
end

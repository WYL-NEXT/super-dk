-- The two icons: the spell to press now, and a smaller one for the spell after.

SuperDK = SuperDK or {}

local Display = { buttons = {} }
SuperDK.Display = Display

local SIZES = { 60, 38 }
local GAP = 6

local function createButton(parent, size)
	local button = CreateFrame("Frame", nil, parent)
	button:SetWidth(size)
	button:SetHeight(size)

	local border = button:CreateTexture(nil, "BACKGROUND")
	border:SetAllPoints(button)
	border:SetTexture(0, 0, 0, 0.8)

	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetPoint("TOPLEFT", button, "TOPLEFT", 2, -2)
	button.icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	button.cooldown:SetAllPoints(button.icon)
	button.cooldown:Hide()

	-- Text sits in its own frame, or the cooldown swirl would cover it.
	local top = CreateFrame("Frame", nil, button)
	top:SetAllPoints(button)
	top:SetFrameLevel((button.cooldown:GetFrameLevel() or 1) + 2)
	button.key = top:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	button.key:SetPoint("TOPRIGHT", button, "TOPRIGHT", -3, -4)
	button.timer = top:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
	button.timer:SetPoint("CENTER", button, "CENTER", 0, 0)
	return button
end

function Display.Create(options)
	local frame = CreateFrame("Frame", "SuperDKFrame", UIParent)
	Display.frame = frame
	frame:SetWidth(SIZES[1] + GAP + SIZES[2])
	frame:SetHeight(SIZES[1])
	frame:SetFrameStrata("MEDIUM")
	frame:SetMovable(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relativePoint, x, y = self:GetPoint()
		options.point, options.relativePoint, options.x, options.y = point, relativePoint, x, y
	end)

	local first = createButton(frame, SIZES[1])
	first:SetPoint("LEFT", frame, "LEFT", 0, 0)
	local second = createButton(frame, SIZES[2])
	second:SetPoint("BOTTOMLEFT", first, "BOTTOMRIGHT", GAP, 0)
	Display.buttons = { first, second }

	Display.label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	Display.label:SetPoint("TOPLEFT", first, "BOTTOMLEFT", 0, -3)

	Display.ApplyOptions(options)
	frame:Hide()
end

function Display.ApplyOptions(options)
	local frame = Display.frame
	frame:SetScale(options.scale)
	frame:ClearAllPoints()
	frame:SetPoint(options.point, UIParent, options.relativePoint, options.x, options.y)
	frame:EnableMouse(not options.locked) -- clicks go through it while locked
end

function Display.Hide()
	Display.frame:Hide()
end

local function showSwirl(cooldown, start, duration)
	if start == cooldown.start then return end
	cooldown.start = start
	if start > 0 then
		cooldown:SetCooldown(start, duration)
		cooldown:Show()
	else
		cooldown:Hide()
	end
end

-- list: { icon =, key =, wait =, outOfRange = } for each icon. wait is the time
-- beyond the global cooldown, which the swirl on the first icon shows.
function Display.Show(list, label, gcdStart, gcdDuration)
	for i, button in ipairs(Display.buttons) do
		local item = list[i]
		if item then
			button.icon:SetTexture(item.icon)
			button.key:SetText(item.key or "")
			if item.outOfRange then
				button.icon:SetVertexColor(1, 0.25, 0.25)
			elseif i == 1 and item.wait > 0.3 then
				button.icon:SetVertexColor(0.5, 0.5, 0.5)
			else
				button.icon:SetVertexColor(1, 1, 1)
			end
			button.timer:SetText(i == 1 and item.wait > 0.3 and string.format("%.1f", item.wait) or "")
			button:Show()
		else
			button:Hide()
		end
	end
	showSwirl(Display.buttons[1].cooldown, gcdStart, gcdDuration)
	Display.label:SetText(label)
	Display.frame:Show()
end

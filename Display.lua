local _, ns = ...

local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_ceil = math.ceil

local FONT_PATH = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- Status colors
local COLOR_GREEN = { 0.20, 1.00, 0.60 }
local COLOR_AMBER = { 1.00, 0.67, 0.20 }
local COLOR_RED   = { 1.00, 0.36, 0.36 }

local frame
local vecOuter = {}
local vecCorners = {}
local vecBrackets = {}
local unlockBorder = {}
local resizeGrip
local items = {}

-- Live grid resize state (OnSizeChanged only runs while isResizing == true)
local isResizing = false
local liveCols = nil
local lastEnabledCount = 6
local lastCellW = 80
local lastCellH = 24
local lastPadX = 8
local lastPadY = 6
local lastColGap = 8

-- Cached theme colors & dirty-tracking state (zero unnecessary UI work on unchanged ticks)
local cachedLabelColor  = { 0.91, 0.75, 0.38 }
local cachedValueColor  = { 0.96, 0.96, 0.96 }
local cachedBgColor     = { 0.05, 0.06, 0.09, 0.72 }
local cachedBorderColor = { 0.91, 0.75, 0.38 }
local cachedRoleColors  = nil
local lastBackdropKey   = nil

local lastValText = {}
local lastValColorKey = {}
local lastShown = nil
local forceLayout = true

local function FormatStatValue(key, s, db)
    if key == "HIT" then
        return string.format("%.2f%%", s.hit), (s.hit >= (s.hitCap or 8.0) and "CAP" or "NORM")
    elseif key == "ARM" then
        return string.format("%d", math_floor(s.armor + 0.5)), (s.armorDR >= ((s.armorCap or 0.75) - 0.0001) and "CAP" or "NORM")
    elseif key == "AVO" then
        return string.format("%.2f%%", s.avoidance), (s.avoidance >= (s.ctcCap or 102.4) and "CAP" or "NORM")
    elseif key == "EXP" then
        local txt = db.expAsPercent and string.format("%.2f%%", s.expertisePct)
            or string.format("%d", math_floor(s.expertisePoints + 0.5))
        return txt, (s.expertisePct >= (s.expCap or 6.5) and "CAP" or "NORM")
    elseif key == "CRITR" then
        local state = "NORM"
        if db.capWarnings then
            if s.critImmune then
                state = "CAP"
            elseif s.bossCritChance >= 1.0 then
                state = "WARN_RED"
            else
                state = "WARN_AMBER"
            end
        elseif db.colorCaps and s.critImmune then
            state = "CAP"
        end
        return string.format("%.2f%%", s.critReduction), state
    elseif key == "EHP" then
        return string.format("%d", math_floor(s.ehp + 0.5)), "NORM"
    elseif key == "DEF" then
        local state = "NORM"
        if db.capWarnings then
            if s.critImmune then
                state = "CAP"
            elseif s.bossCritChance >= 1.0 then
                state = "WARN_RED"
            else
                state = "WARN_AMBER"
            end
        elseif db.colorCaps and s.critImmune then
            state = "CAP"
        end
        return string.format("%d", math_floor(s.defenseTotal + 0.5)), state
    elseif key == "BLK" then
        return string.format("%.2f%%", s.effBlock), "NORM"
    elseif key == "BLKV" then
        return string.format("%d", math_floor(s.blockValue + 0.5)), "NORM"
    elseif key == "HP" then
        return string.format("%d", math_floor(s.maxHealth + 0.5)), "NORM"
    end
    return "", "NORM"
end

local function ResolveValueRGB(state, db)
    if state == "WARN_RED" then
        return COLOR_RED[1], COLOR_RED[2], COLOR_RED[3]
    elseif state == "WARN_AMBER" then
        return COLOR_AMBER[1], COLOR_AMBER[2], COLOR_AMBER[3]
    elseif state == "CAP" and (db.colorCaps or db.capWarnings) then
        return COLOR_GREEN[1], COLOR_GREEN[2], COLOR_GREEN[3]
    end
    return cachedValueColor[1], cachedValueColor[2], cachedValueColor[3]
end

local function ShouldShow(stats, db)
    local vis = db.visibility or "ALWAYS"
    if vis == "HIDDEN" then
        return false
    end
    if not db.locked then
        return true
    end
    if vis == "ALWAYS" then
        return true
    elseif vis == "TANK" then
        return stats and stats.isTankForm or false
    elseif vis == "COMBAT" then
        return UnitAffectingCombat and UnitAffectingCombat("player") or false
    elseif vis == "INSTANCE" then
        return IsInInstance and select(1, IsInInstance()) or false
    end
    return true
end

local function ShowTooltip(self)
    local s = ns.lastStats
    if not s then return end
    local db = ns.db or ns.DEFAULTS

    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:ClearLines()

    local targetText = string.format("vs Level %d (%+d)", s.targetLevel, s.levelDiff)
    GameTooltip:AddDoubleLine("|cffe8c060TankStats|r", targetText, 1, 1, 1, 0.75, 0.75, 0.75)
    GameTooltip:AddLine(" ")

    -- Hit & Expertise
    GameTooltip:AddDoubleLine("Melee Hit", string.format("%.2f%%  |cff888888(Cap: %.2f%%)|r", s.hit, s.hitCap or 8.0), 0.91, 0.75, 0.38, 1, 1, 1)
    GameTooltip:AddDoubleLine("Expertise",
        string.format("%.2f%% (%.0f)  |cff888888(Dodge %.1f%% / Parry 14%%)|r", s.expertisePct, s.expertisePoints, s.expCap or 6.5),
        0.91, 0.75, 0.38, 1, 1, 1)

    GameTooltip:AddLine(" ")

    -- Armor & Mitigation
    GameTooltip:AddDoubleLine("Armor",
        string.format("%d  |cff888888(%.2f%% Phys DR)|r", math_floor(s.armor + 0.5), s.armorDR * 100),
        0.30, 0.90, 0.66, 1, 1, 1)

    -- Defense & Crit Reduction
    local critStatus = s.critImmune and "|cff33ff99Crit Immune|r" or string.format("|cffff5c5c%.2f%% Boss Crit|r", s.bossCritChance)
    GameTooltip:AddDoubleLine("Defense",
        string.format("%d (%d + %d)", s.defenseTotal, s.defenseBase, s.defenseBonus),
        0.49, 0.78, 1.0, 1, 1, 1)
    GameTooltip:AddDoubleLine("Crit Reduction",
        string.format("%.2f%% / %.2f%%  (%s)", s.critReduction, s.critCap, critStatus),
        0.49, 0.78, 1.0, 1, 1, 1)

    GameTooltip:AddLine(" ")

    -- Avoidance Breakdown
    GameTooltip:AddDoubleLine("Avoidance (Pure)", string.format("%.2f%%", s.avoidancePure), 0.49, 0.78, 1.0, 1, 1, 1)
    if s.hasShield then
        local ctcCap = s.ctcCap or 102.4
        local ctcNote = s.avoidanceWithBlock >= ctcCap and "|cff33ff99Uncrushable|r"
            or string.format("|cff888888%.2f%% to %.1f%%|r", ctcCap - s.avoidanceWithBlock, ctcCap)
        GameTooltip:AddDoubleLine("Combat Table (w/ Block)",
            string.format("%.2f%%  (%s)", s.avoidanceWithBlock, ctcNote),
            0.49, 0.78, 1.0, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("  Enemy Miss", string.format("%.2f%%", s.enemyMiss), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    GameTooltip:AddDoubleLine("  Dodge", string.format("%.2f%%", s.effDodge), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    if s.effParry > 0 then
        GameTooltip:AddDoubleLine("  Parry", string.format("%.2f%%", s.effParry), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    end
    if s.hasShield then
        GameTooltip:AddDoubleLine("  Block",
            string.format("%.2f%%  |cff888888(%d Block Value)|r", s.effBlock, s.blockValue),
            0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    end

    GameTooltip:AddLine(" ")

    -- EHP Breakdown
    GameTooltip:AddDoubleLine("Effective Health (EHP)", string.format("%d", math_floor(s.ehp + 0.5)), 0.30, 0.90, 0.66, 1, 1, 1)
    GameTooltip:AddDoubleLine("  Max Health", string.format("%d", s.maxHealth), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    GameTooltip:AddDoubleLine("  Armor Mitigation", string.format("-%.2f%%", s.armorDR * 100), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    for _, src in ipairs(s.drSources) do
        local suffix = src.applied and "" or " |cff888888(not in EHP)|r"
        local sign = (src.pct >= 0) and "-" or "+"
        GameTooltip:AddDoubleLine("  " .. src.name, string.format("%s%g%%%s", sign, math.abs(src.pct), suffix), 0.75, 0.75, 0.75, 0.9, 0.9, 0.9)
    end

    GameTooltip:AddLine(" ")
    if db.locked then
        GameTooltip:AddLine("|cff888888Right-click for options  |  Shift+Drag to move|r")
    else
        GameTooltip:AddLine("|cffe8c060Unlocked:|r |cff888888Drag to move  |  Corner grip to resize grid  |  Right-click for options|r")
    end

    GameTooltip:Show()
end

local function CreateVectorBorders(parent)
    -- 4 outer edges (used by THIN, ORNATE)
    for i = 1, 4 do
        local t = parent:CreateTexture(nil, "BORDER", nil, 1)
        t:Hide()
        vecOuter[i] = t
    end
    -- 4 corner pips (used by ORNATE)
    for i = 1, 4 do
        local t = parent:CreateTexture(nil, "OVERLAY", nil, 1)
        t:Hide()
        vecCorners[i] = t
    end
    -- 8 corner L-bracket segments (used by BRACKETS)
    for i = 1, 8 do
        local t = parent:CreateTexture(nil, "ARTWORK", nil, 2)
        t:Hide()
        vecBrackets[i] = t
    end
end

local function HideAllVectorBorders()
    for i = 1, 4 do vecOuter[i]:Hide() end
    for i = 1, 4 do vecCorners[i]:Hide() end
    for i = 1, 8 do vecBrackets[i]:Hide() end
end

local function ApplyVectorBorder(parent, key, size, r, g, b)
    HideAllVectorBorders()
    local t = math_max(1, math_floor(size or 1))

    if key == "THIN" or key == "ORNATE" then
        local oTop, oBot, oLeft, oRight = vecOuter[1], vecOuter[2], vecOuter[3], vecOuter[4]
        oTop:ClearAllPoints()
        oTop:SetHeight(t)
        oTop:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
        oTop:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)

        oBot:ClearAllPoints()
        oBot:SetHeight(t)
        oBot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
        oBot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

        oLeft:ClearAllPoints()
        oLeft:SetWidth(t)
        oLeft:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -t)
        oLeft:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, t)

        oRight:ClearAllPoints()
        oRight:SetWidth(t)
        oRight:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -t)
        oRight:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, t)

        for i = 1, 4 do
            vecOuter[i]:SetColorTexture(r, g, b, 0.78)
            vecOuter[i]:Show()
        end

        if key == "ORNATE" then
            local pipSize = t + 3
            local anchors = {
                { "TOPLEFT",      1, -1 },
                { "TOPRIGHT",    -1, -1 },
                { "BOTTOMLEFT",   1,  1 },
                { "BOTTOMRIGHT", -1,  1 },
            }
            for i = 1, 4 do
                local a = anchors[i]
                local c = vecCorners[i]
                c:ClearAllPoints()
                c:SetSize(pipSize, pipSize)
                c:SetPoint(a[1], parent, a[1], a[2], a[3])
                c:SetColorTexture(r, g, b, 0.95)
                c:Show()
            end
        end
    elseif key == "BRACKETS" then
        local len = 8 + t * 2
        local cfg = {
            -- TOPLEFT H, V
            { "TOPLEFT",     0, 0, len, t },
            { "TOPLEFT",     0, 0, t, len },
            -- TOPRIGHT H, V
            { "TOPRIGHT",    0, 0, len, t },
            { "TOPRIGHT",    0, 0, t, len },
            -- BOTTOMLEFT H, V
            { "BOTTOMLEFT",  0, 0, len, t },
            { "BOTTOMLEFT",  0, 0, t, len },
            -- BOTTOMRIGHT H, V
            { "BOTTOMRIGHT", 0, 0, len, t },
            { "BOTTOMRIGHT", 0, 0, t, len },
        }
        for i = 1, 8 do
            local c = cfg[i]
            local seg = vecBrackets[i]
            seg:ClearAllPoints()
            seg:SetPoint(c[1], parent, c[1], c[2], c[3])
            seg:SetSize(c[4], c[5])
            seg:SetColorTexture(r, g, b, 0.90)
            seg:Show()
        end
    end
end

-- Lightweight 1px black square placed 2px OUTSIDE the frame so it never collides with borders
local function CreateUnlockBorder(parent)
    local function AddEdge()
        local t = parent:CreateTexture(nil, "OVERLAY", nil, 4)
        t:SetColorTexture(0, 0, 0, 0.55)
        unlockBorder[#unlockBorder + 1] = t
        return t
    end

    local top = AddEdge()
    top:SetHeight(1)
    top:SetPoint("TOPLEFT", parent, "TOPLEFT", -2, 2)
    top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 2, 2)

    local bot = AddEdge()
    bot:SetHeight(1)
    bot:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -2, -2)
    bot:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 2, -2)

    local left = AddEdge()
    left:SetWidth(1)
    left:SetPoint("TOPLEFT", parent, "TOPLEFT", -2, 1)
    left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", -2, -1)

    local right = AddEdge()
    right:SetWidth(1)
    right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 2, 1)
    right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 2, -1)
end

local LayoutItems

function ns.CreateDisplay()
    if frame then return frame end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    frame = CreateFrame("Frame", "TankStatsFrame", UIParent, template)
    frame:SetSize(440, 28)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")

    CreateVectorBorders(frame)
    CreateUnlockBorder(frame)

    -- Bottom-right resize grip handle (visible when unlocked)
    resizeGrip = CreateFrame("Button", nil, frame)
    resizeGrip:SetSize(14, 14)
    resizeGrip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    resizeGrip:SetFrameLevel(frame:GetFrameLevel() + 5)
    resizeGrip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeGrip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeGrip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    local normTex = resizeGrip:GetNormalTexture()
    if normTex then normTex:SetAlpha(0.75) end

    resizeGrip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cffe8c060TankStats Resize|r")
        GameTooltip:AddLine("|cff33ff99Drag:|r Resize & auto-arrange grid (1x6, 2x3, 3x2...)", 0.9, 0.9, 0.9)
        GameTooltip:AddLine("|cff33ff99Right-Click:|r Reset to single row", 0.9, 0.9, 0.9)
        GameTooltip:Show()
    end)
    resizeGrip:SetScript("OnLeave", function() GameTooltip:Hide() end)

    resizeGrip:SetScript("OnMouseDown", function(_, button)
        local db = ns.db or ns.DEFAULTS
        if button ~= "LeftButton" or db.locked then return end

        -- Anchor by TOPLEFT during resize so dragging bottom-right keeps top-left stationary
        local left, top = frame:GetLeft(), frame:GetTop()
        if left and top then
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end

        local count = math_max(1, lastEnabledCount)
        local minW = math_max(48, lastCellW + lastPadX * 2)
        local minH = math_max(22, lastCellH + lastPadY * 2)
        local maxW = math_max(minW + 40, count * (lastCellW + lastColGap) + lastPadX * 2 + 40)
        local maxH = math_max(minH + 40, count * (lastCellH + lastColGap) + lastPadY * 2 + 40)
        if frame.SetResizeBounds then
            frame:SetResizeBounds(minW, minH, maxW, maxH)
        elseif frame.SetMinResize and frame.SetMaxResize then
            frame:SetMinResize(minW, minH)
            frame:SetMaxResize(maxW, maxH)
        end

        isResizing = true
        liveCols = nil
        frame:StartSizing("BOTTOMRIGHT")
    end)

    resizeGrip:SetScript("OnMouseUp", function(_, button)
        local db = ns.db
        if not db or db.locked then return end

        if button == "RightButton" then
            isResizing = false
            liveCols = nil
            db.layout = "HORIZONTAL"
            ns.ApplyDisplaySettings()
            if ns.RefreshOptionsUI then ns.RefreshOptionsUI() end
            return
        end

        if isResizing then
            frame:StopMovingOrSizing()
            isResizing = false

            if liveCols then
                db.gridCols = liveCols
                if liveCols <= 1 then
                    db.layout = "VERTICAL"
                elseif liveCols >= lastEnabledCount then
                    db.layout = "HORIZONTAL"
                else
                    db.layout = "GRID"
                end
            end

            liveCols = nil
            LayoutItems(db, false)

            local point, _, relPoint, x, y = frame:GetPoint()
            if point then
                db.point = point
                db.relPoint = relPoint
                db.x = math_floor((x or 0) + 0.5)
                db.y = math_floor((y or 0) + 0.5)
            end
            if ns.RefreshOptionsUI then ns.RefreshOptionsUI() end
        end
    end)

    frame:SetScript("OnSizeChanged", function(_, w)
        if not isResizing or not ns.db then return end
        local count = math_max(1, lastEnabledCount)
        local availW = math_max(1, (w or 0) - lastPadX * 2)
        local cols = math_max(1, math_min(count, math_floor((availW + lastColGap) / math_max(1, lastCellW + lastColGap))))
        if cols ~= liveCols then
            liveCols = cols
            LayoutItems(ns.db, true)
        end
    end)

    frame:SetScript("OnDragStart", function(self)
        local db = ns.db or ns.DEFAULTS
        if not db.locked or IsShiftKeyDown() then
            self:StartMoving()
        end
    end)

    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if ns.db then
            local point, _, relPoint, x, y = self:GetPoint()
            ns.db.point = point
            ns.db.relPoint = relPoint
            ns.db.x = math_floor((x or 0) + 0.5)
            ns.db.y = math_floor((y or 0) + 0.5)
        end
    end)

    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" and ns.ToggleOptions then
            ns.ToggleOptions()
        end
    end)

    frame:SetScript("OnEnter", ShowTooltip)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    for _, key in ipairs(ns.STAT_ORDER) do
        local meta = ns.STAT_META[key]
        local item = {}

        item.tileBg = frame:CreateTexture(nil, "BACKGROUND")
        item.tileBg:Hide()

        item.icon = frame:CreateTexture(nil, "OVERLAY")
        item.icon:SetTexture(meta.icon)
        item.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        item.icon:Hide()

        item.labelFS = frame:CreateFontString(nil, "OVERLAY")
        item.labelFS:SetFont(FONT_PATH, 15, "OUTLINE")
        item.labelFS:SetShadowOffset(1, -1)
        item.labelFS:SetShadowColor(0, 0, 0, 0.85)
        item.labelFS:SetText(meta.label)
        item.labelFS:SetJustifyH("LEFT")

        item.valueFS = frame:CreateFontString(nil, "OVERLAY")
        item.valueFS:SetFont(FONT_PATH, 15, "OUTLINE")
        item.valueFS:SetShadowOffset(1, -1)
        item.valueFS:SetShadowColor(0, 0, 0, 0.85)
        item.valueFS:SetJustifyH("LEFT")

        items[key] = item
    end

    ns.ApplyDisplaySettings()
    return frame
end

function ns.ApplyDisplaySettings()
    if not frame or not ns.db then return end
    local db = ns.db
    local classFile = ns.GetPlayerClassFile and ns.GetPlayerClassFile() or nil

    cachedLabelColor, cachedValueColor, cachedBgColor, cachedBorderColor, cachedRoleColors =
        ns.ResolveThemeColors(classFile)

    frame:ClearAllPoints()
    frame:SetPoint(db.point or "CENTER", UIParent, db.relPoint or "CENTER", db.x or 0, db.y or -180)
    frame:SetScale(db.scale or 1.0)

    local style = db.style or "PILL"
    local borderInfo = ns.GetBorderInfo(db.borderStyle)
    local borderSize = math_max(1, math_floor(db.borderSize or 1))
    local bgR, bgG, bgB, bgA = cachedBgColor[1], cachedBgColor[2], cachedBgColor[3], cachedBgColor[4] or 0.72
    local brR, brG, brB = cachedBorderColor[1], cachedBorderColor[2], cachedBorderColor[3]

    if frame.SetBackdrop then
        local bdKey = borderInfo.key .. ":" .. borderSize
        if lastBackdropKey ~= bdKey then
            lastBackdropKey = bdKey
            if borderInfo.kind == "blizz" and borderInfo.edgeFile then
                local edgeSize = (borderInfo.baseEdgeSize or 14) + (borderSize - 1) * 3
                local ins = math_max(2, math_floor(edgeSize * 0.25))
                frame:SetBackdrop({
                    bgFile = "Interface\\Buttons\\WHITE8X8",
                    edgeFile = borderInfo.edgeFile,
                    edgeSize = edgeSize,
                    insets = { left = ins, right = ins, top = ins, bottom = ins },
                })
            else
                frame:SetBackdrop({
                    bgFile = "Interface\\Buttons\\WHITE8X8",
                    edgeFile = nil,
                    edgeSize = 0,
                    insets = { left = 0, right = 0, top = 0, bottom = 0 },
                })
            end
        end

        if style == "TILES" then
            frame:SetBackdropColor(0, 0, 0, 0)
        elseif db.showBackdrop then
            frame:SetBackdropColor(bgR, bgG, bgB, bgA)
        else
            frame:SetBackdropColor(0, 0, 0, 0)
        end

        if borderInfo.kind == "blizz" then
            frame:SetBackdropBorderColor(brR, brG, brB, 1)
        end
    end

    if borderInfo.kind == "vector" then
        ApplyVectorBorder(frame, borderInfo.key, borderSize, brR, brG, brB)
    else
        HideAllVectorBorders()
    end

    -- Lightweight 1px black square 2px outside the frame + bottom-right resize grip when unlocked
    local showUnlock = not db.locked
    for _, t in ipairs(unlockBorder) do
        if showUnlock then t:Show() else t:Hide() end
    end
    if resizeGrip then
        if showUnlock then resizeGrip:Show() else resizeGrip:Hide() end
    end

    local size = db.fontSize or 15
    local tileLabelSize = math_max(9, size - 4)
    local tileValueSize = size + 1
    local iconSize = (style == "TILES") and math_max(10, tileLabelSize) or math_max(11, size - 2)

    for _, key in ipairs(ns.STAT_ORDER) do
        local item = items[key]
        local meta = ns.STAT_META[key]
        local lc = (cachedRoleColors and cachedRoleColors[meta.role]) or cachedLabelColor

        if style == "TILES" then
            item.labelFS:SetFont(FONT_PATH, tileLabelSize, "OUTLINE")
            item.valueFS:SetFont(FONT_PATH, tileValueSize, "OUTLINE")
            item.tileBg:SetColorTexture(bgR, bgG, bgB, bgA)
        else
            item.labelFS:SetFont(FONT_PATH, size, "OUTLINE")
            item.valueFS:SetFont(FONT_PATH, size, "OUTLINE")
        end

        item.labelFS:SetTextColor(lc[1], lc[2], lc[3], 1)
        item.icon:SetSize(iconSize, iconSize)

        lastValText[key] = nil
        lastValColorKey[key] = nil
    end

    forceLayout = true
    if ns.lastStats then
        ns.UpdateDisplay(ns.lastStats)
    end
end

LayoutItems = function(db, skipSetSize)
    local style = db.style or "PILL"
    local borderInfo = ns.GetBorderInfo(db.borderStyle)
    local borderSize = math_max(1, math_floor(db.borderSize or 1))
    local spacing = db.spacing or 14
    local showIcons = db.showIcons and true or false

    local basePad = (borderInfo and borderInfo.pad or 8) + (borderSize - 1) * 2
    local padX = basePad
    local padY = math_max(6, basePad - 2)
    local tilePadX, tilePadY = 8, 5

    -- Pass 1: Measure all enabled items for clean uniform alignment
    local order = ns.GetStatOrder()
    local maxTileW, maxTileH = 0, 0
    local maxLeftW, maxValW, maxRowH, maxItemW = 0, 0, 0, 0
    local count = 0

    for _, key in ipairs(order) do
        local item = items[key]
        if db.enabled and db.enabled[key] then
            count = count + 1
            local lw = item.labelFS:GetStringWidth() or 0
            local lh = item.labelFS:GetStringHeight() or 12
            local vw = item.valueFS:GetStringWidth() or 0
            local vh = item.valueFS:GetStringHeight() or 14
            local iconW = item.icon:GetWidth() or 12
            local iw = showIcons and (iconW + 4) or 0

            local topW = iw + lw
            local topH = math_max(lh, showIcons and iconW or 0)
            local tW = math_max(topW, vw) + tilePadX * 2
            local tH = topH + 3 + vh + tilePadY * 2

            maxTileW = math_max(maxTileW, tW)
            maxTileH = math_max(maxTileH, tH)
            maxLeftW = math_max(maxLeftW, topW)
            maxValW  = math_max(maxValW, vw)
            maxRowH  = math_max(maxRowH, lh, vh, showIcons and iconW or 0)
            maxItemW = math_max(maxItemW, iw + lw + 4 + vw)
        end
    end

    lastEnabledCount = count
    lastPadX = padX
    lastPadY = padY

    if count == 0 then
        for _, key in ipairs(order) do
            local item = items[key]
            item.tileBg:Hide()
            item.icon:Hide()
            item.labelFS:Hide()
            item.valueFS:Hide()
        end
        if not skipSetSize then
            frame:SetSize(120, 26)
        end
        return
    end

    -- Determine active column count (supports Horizontal, Vertical, Grid, and live resize)
    local cols
    if isResizing and liveCols then
        cols = math_max(1, math_min(count, liveCols))
    elseif db.layout == "VERTICAL" then
        cols = 1
    elseif db.layout == "GRID" then
        cols = math_max(1, math_min(count, math_floor(db.gridCols or 3)))
    else
        cols = count
    end
    local rows = math_ceil(count / cols)

    -- Compute grid cell metrics & cache for live resize
    local colGap, rowGap, cellW, cellH
    if style == "TILES" then
        cellW = maxTileW
        cellH = maxTileH
        colGap = math_max(1, math_floor(spacing))
        rowGap = math_max(1, math_floor(spacing))
    else
        cellW = (cols == 1) and (maxLeftW + 14 + maxValW) or maxItemW
        cellH = maxRowH
        colGap = math_max(4, math_floor(spacing))
        rowGap = math_max(1, math_floor(spacing))
    end
    lastCellW = cellW
    lastCellH = cellH
    lastColGap = colGap

    -- Pass 2: Position items cleanly in custom order
    local totalW, totalH = 0, 0
    local idx = 0
    local horizX = padX
    local useVariableHoriz = (style ~= "TILES") and (cols == count) and (not isResizing) and (db.layout ~= "GRID")

    for _, key in ipairs(order) do
        local item = items[key]
        if db.enabled and db.enabled[key] then
            local lw = item.labelFS:GetStringWidth() or 0
            local vw = item.valueFS:GetStringWidth() or 0
            local iconW = item.icon:GetWidth() or 12
            local iw = showIcons and (iconW + 4) or 0

            local colIdx = idx % cols
            local rowIdx = math_floor(idx / cols)
            idx = idx + 1

            item.labelFS:ClearAllPoints()
            item.valueFS:ClearAllPoints()
            item.icon:ClearAllPoints()

            if style == "TILES" then
                local x = padX + colIdx * (cellW + colGap)
                local y = -padY - rowIdx * (cellH + rowGap)

                item.tileBg:ClearAllPoints()
                item.tileBg:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
                item.tileBg:SetSize(cellW, cellH)
                if db.showBackdrop then
                    item.tileBg:Show()
                else
                    item.tileBg:Hide()
                end

                local labelCenterShift = showIcons and ((iconW + 4) * 0.5) or 0
                item.labelFS:SetJustifyH("CENTER")
                item.labelFS:SetPoint("TOP", item.tileBg, "TOP", labelCenterShift, -tilePadY)
                if showIcons then
                    item.icon:SetPoint("RIGHT", item.labelFS, "LEFT", -4, 0)
                    item.icon:Show()
                else
                    item.icon:Hide()
                end

                item.valueFS:SetJustifyH("CENTER")
                item.valueFS:SetPoint("BOTTOM", item.tileBg, "BOTTOM", 0, tilePadY)

                item.labelFS:Show()
                item.valueFS:Show()

                totalW = cols * cellW + (cols - 1) * colGap
                totalH = rows * cellH + (rows - 1) * rowGap
            else
                item.tileBg:Hide()

                if useVariableHoriz then
                    -- Compact variable-width single horizontal row
                    local rowCenterY = -padY - (maxRowH * 0.5)
                    local curX = horizX

                    if showIcons then
                        item.icon:SetPoint("LEFT", frame, "TOPLEFT", curX, rowCenterY)
                        item.icon:Show()
                        curX = curX + iw
                    else
                        item.icon:Hide()
                    end

                    item.labelFS:SetJustifyH("LEFT")
                    item.labelFS:SetPoint("LEFT", frame, "TOPLEFT", curX, rowCenterY)
                    item.valueFS:SetJustifyH("LEFT")
                    item.valueFS:SetPoint("LEFT", item.labelFS, "RIGHT", 4, 0)

                    item.labelFS:Show()
                    item.valueFS:Show()

                    local itemW = iw + lw + 4 + vw
                    horizX = horizX + itemW + colGap
                    totalW = horizX - padX - colGap
                    totalH = maxRowH
                elseif cols == 1 then
                    -- Clean 2-column vertical alignment: [icon + label] left-aligned, value right-aligned
                    local rowCenterY = -padY - rowIdx * (cellH + rowGap) - (cellH * 0.5)

                    if showIcons then
                        item.icon:SetPoint("LEFT", frame, "TOPLEFT", padX, rowCenterY)
                        item.icon:Show()
                    else
                        item.icon:Hide()
                    end

                    item.labelFS:SetJustifyH("LEFT")
                    item.labelFS:SetPoint("LEFT", frame, "TOPLEFT", padX + iw, rowCenterY)

                    item.valueFS:SetJustifyH("RIGHT")
                    item.valueFS:SetPoint("RIGHT", frame, "TOPLEFT", padX + cellW, rowCenterY)

                    item.labelFS:Show()
                    item.valueFS:Show()

                    totalW = cellW
                    totalH = rows * cellH + (rows - 1) * rowGap
                else
                    -- Multi-column uniform Grid (2x3, 3x2, 3x3, 4x2...)
                    local cellX = padX + colIdx * (cellW + colGap)
                    local rowCenterY = -padY - rowIdx * (cellH + rowGap) - (cellH * 0.5)

                    if showIcons then
                        item.icon:SetPoint("LEFT", frame, "TOPLEFT", cellX, rowCenterY)
                        item.icon:Show()
                    else
                        item.icon:Hide()
                    end

                    item.labelFS:SetJustifyH("LEFT")
                    item.labelFS:SetPoint("LEFT", frame, "TOPLEFT", cellX + iw, rowCenterY)
                    item.valueFS:SetJustifyH("LEFT")
                    item.valueFS:SetPoint("LEFT", item.labelFS, "RIGHT", 4, 0)

                    item.labelFS:Show()
                    item.valueFS:Show()

                    totalW = cols * cellW + (cols - 1) * colGap
                    totalH = rows * cellH + (rows - 1) * rowGap
                end
            end
        else
            item.tileBg:Hide()
            item.icon:Hide()
            item.labelFS:Hide()
            item.valueFS:Hide()
        end
    end

    if not skipSetSize then
        frame:SetSize(math_max(48, totalW + padX * 2), math_max(22, totalH + padY * 2))
    end
end

function ns.UpdateDisplay(stats)
    if not frame or not ns.db then return end
    local db = ns.db

    local show = ShouldShow(stats, db)
    if not show then
        if lastShown ~= false then
            frame:Hide()
            lastShown = false
        end
        return
    end
    if lastShown ~= true then
        frame:Show()
        lastShown = true
        forceLayout = true
    end

    local anyTextChanged = false
    for _, key in ipairs(ns.GetStatOrder()) do
        if db.enabled and db.enabled[key] then
            local item = items[key]
            local valStr, state = FormatStatValue(key, stats, db)
            if lastValText[key] ~= valStr then
                item.valueFS:SetText(valStr)
                lastValText[key] = valStr
                anyTextChanged = true
            end
            if lastValColorKey[key] ~= state then
                local r, g, b = ResolveValueRGB(state, db)
                item.valueFS:SetTextColor(r, g, b, 1)
                lastValColorKey[key] = state
            end
        end
    end

    if forceLayout or anyTextChanged then
        forceLayout = false
        LayoutItems(db)
    end
end

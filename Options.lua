local _, ns = ...

local optionsFrame
local generalPage
local orderPage
local advancedPage
local tabGenBtn
local tabOrdBtn
local tabAdvBtn
local controls = {}
local orderRows = {}
local draggingRowIdx = nil
local dragGhost = nil
local formulaBoxes = {}
local spellRows = {}
local spellPage = 1
local SPELLS_PER_PAGE = 7
local spellEmptyFS
local spellPageFS
local spellPrevBtn
local spellNextBtn

local function OpenColorPicker(r, g, b, a, hasAlpha, onChange)
    if not ColorPickerFrame then return end
    if ColorPickerFrame.SetupColorPickerAndShow then
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r,
            g = g,
            b = b,
            opacity = a or 1,
            hasOpacity = hasAlpha and true or false,
            swatchFunc = function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                local na = (hasAlpha and ColorPickerFrame.GetColorAlpha) and ColorPickerFrame:GetColorAlpha() or 1
                onChange(nr, ng, nb, na)
            end,
            opacityFunc = hasAlpha and function()
                local nr, ng, nb = ColorPickerFrame:GetColorRGB()
                local na = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or (a or 1)
                onChange(nr, ng, nb, na)
            end or nil,
            cancelFunc = function()
                onChange(r, g, b, a or 1)
            end,
        })
    else
        ColorPickerFrame.hasOpacity = hasAlpha and true or false
        ColorPickerFrame.opacity = 1 - (a or 1)
        ColorPickerFrame.func = function()
            local nr, ng, nb = ColorPickerFrame:GetColorRGB()
            local na = hasAlpha and (1 - (OpacitySliderFrame and OpacitySliderFrame:GetValue() or 0)) or 1
            onChange(nr, ng, nb, na)
        end
        ColorPickerFrame.opacityFunc = ColorPickerFrame.func
        ColorPickerFrame.cancelFunc = function()
            onChange(r, g, b, a or 1)
        end
        ColorPickerFrame:SetColorRGB(r, g, b)
        ColorPickerFrame:Show()
    end
end

local function CreateCheckbox(parent, label, x, y, getter, setter, tooltipText)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    cb:SetSize(22, 22)

    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    text:SetText(label)

    cb:SetScript("OnClick", function(self)
        setter(self:GetChecked() and true or false)
        ns.ApplyDisplaySettings()
        if ns.RequestUpdate then ns.RequestUpdate(true) end
    end)

    if tooltipText then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(label, 0.91, 0.75, 0.38)
            GameTooltip:AddLine(tooltipText, 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    cb.Refresh = function(self)
        self:SetChecked(getter() and true or false)
    end
    controls[#controls + 1] = cb
    return cb
end

local function CreateSlider(parent, label, x, y, width, minVal, maxVal, step, getter, setter, fmt)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    holder:SetSize(width, 34)

    local title = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)

    local slider = CreateFrame("Slider", nil, holder, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -13)
    slider:SetSize(width, 15)
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    if slider.Low then slider.Low:SetText(tostring(minVal)) end
    if slider.High then slider.High:SetText(tostring(maxVal)) end
    if slider.Text then slider.Text:SetText("") end

    local function UpdateTitle(val)
        title:SetText(string.format("%s: |cffe8c060%s|r", label, fmt and fmt(val) or tostring(val)))
    end

    slider:SetScript("OnValueChanged", function(_, value)
        local rounded = math.floor(value / step + 0.5) * step
        UpdateTitle(rounded)
        if not holder.refreshing then
            setter(rounded)
            ns.ApplyDisplaySettings()
            if ns.RequestUpdate then ns.RequestUpdate(true) end
        end
    end)

    holder.Refresh = function(self)
        self.refreshing = true
        local v = getter()
        slider:SetValue(v)
        UpdateTitle(v)
        self.refreshing = false
    end
    controls[#controls + 1] = holder
    return holder
end

local function CreateCycleButton(parent, label, x, y, width, itemsOrFn, getter, setter)
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    title:SetText(label)

    local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 14)
    btn:SetSize(width, 22)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local function GetItems()
        return type(itemsOrFn) == "function" and itemsOrFn() or itemsOrFn
    end

    local function LabelFor(key)
        local list = GetItems()
        for _, it in ipairs(list) do
            if it.key == key then return it.label end
        end
        return list[1] and list[1].label or ""
    end

    btn:SetScript("OnClick", function(self, mouseBtn)
        local list = GetItems()
        local cur = getter()
        local idx = 1
        for i, it in ipairs(list) do
            if it.key == cur then
                idx = i
                break
            end
        end
        local step = (mouseBtn == "RightButton") and -1 or 1
        local nextIdx = ((idx - 1 + step) % #list) + 1
        setter(list[nextIdx].key)
        self:SetText(list[nextIdx].label)
        ns.ApplyDisplaySettings()
        if ns.RequestUpdate then ns.RequestUpdate(true) end
        ns.RefreshOptionsUI()
    end)

    btn.Refresh = function(self)
        self:SetText(LabelFor(getter()))
    end
    controls[#controls + 1] = btn
    return btn
end

local function CreateColorSwatch(parent, label, x, y, hasAlpha, getter, setter)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    btn:SetSize(98, 20)

    local border = btn:CreateTexture(nil, "BACKGROUND")
    border:SetSize(18, 18)
    border:SetPoint("LEFT", btn, "LEFT", 0, 0)
    border:SetColorTexture(0.7, 0.7, 0.7, 0.9)

    local swatch = btn:CreateTexture(nil, "ARTWORK")
    swatch:SetSize(16, 16)
    swatch:SetPoint("CENTER", border, "CENTER", 0, 0)

    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", border, "RIGHT", 6, 0)
    text:SetText(label)

    btn:SetScript("OnClick", function()
        local c = getter()
        OpenColorPicker(c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1, hasAlpha, function(nr, ng, nb, na)
            ns.db.theme = "CUSTOM"
            setter(nr, ng, nb, na)
            swatch:SetColorTexture(nr, ng, nb, hasAlpha and na or 1)
            ns.ApplyDisplaySettings()
            if ns.RequestUpdate then ns.RequestUpdate(true) end
            ns.RefreshOptionsUI()
        end)
    end)

    btn.Refresh = function()
        local c = getter()
        swatch:SetColorTexture(c[1] or 1, c[2] or 1, c[3] or 1, hasAlpha and (c[4] or 1) or 1)
    end
    controls[#controls + 1] = btn
    return btn
end

local function CreateFormulaInput(parent, label, x, y, key)
    local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 4)
    lbl:SetText(label)

    local eb = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    eb:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 132, y)
    eb:SetSize(68, 20)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(10)

    local function Commit()
        local num = tonumber(eb:GetText())
        if num then
            ns.db.formulas = ns.db.formulas or {}
            ns.db.formulas[key] = num
            ns.ApplyDisplaySettings()
            if ns.RequestUpdate then ns.RequestUpdate(true) end
        else
            local cur = (ns.db.formulas and ns.db.formulas[key]) or ns.DEFAULT_FORMULAS[key]
            eb:SetText(tostring(cur))
        end
    end

    eb:SetScript("OnEnterPressed", function(self)
        Commit()
        self:ClearFocus()
    end)
    eb:SetScript("OnEscapePressed", function(self)
        local cur = (ns.db.formulas and ns.db.formulas[key]) or ns.DEFAULT_FORMULAS[key]
        self:SetText(tostring(cur))
        self:ClearFocus()
    end)
    eb:SetScript("OnEditFocusLost", Commit)

    eb.formulaKey = key
    formulaBoxes[#formulaBoxes + 1] = eb
    return eb
end

local function StatLabelFor(key)
    for _, it in ipairs(ns.CUSTOM_SPELL_STATS) do
        if it.key == key then return it.label end
    end
    return key or "DR"
end

local function RefreshCustomSpellList()
    if not advancedPage then return end
    local list = (ns.db and ns.db.customSpells) or {}
    local total = #list
    local maxPage = math.max(1, math.ceil(total / SPELLS_PER_PAGE))
    if spellPage > maxPage then spellPage = maxPage end
    if spellPage < 1 then spellPage = 1 end

    if total == 0 then
        spellEmptyFS:Show()
    else
        spellEmptyFS:Hide()
    end

    local startIdx = (spellPage - 1) * SPELLS_PER_PAGE
    for i = 1, SPELLS_PER_PAGE do
        local row = spellRows[i]
        local idx = startIdx + i
        local rule = list[idx]
        if rule then
            row.ruleIndex = idx
            local name, icon = ns.GetSpellNameAndIcon(rule.spellID)
            if name and not rule.name then
                rule.name = name
            end
            row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            local sign = (rule.value >= 0) and "+" or ""
            local displayName = rule.name or ("Spell " .. tostring(rule.spellID))
            row.text:SetText(string.format("%s |cff888888(%d)|r  |cffe8c060%s %s%g|r",
                displayName, rule.spellID, StatLabelFor(rule.stat), sign, rule.value))
            row.cb:SetChecked(rule.enabled ~= false)
            row:Show()
        else
            row:Hide()
        end
    end

    if total > SPELLS_PER_PAGE then
        spellPageFS:SetText(string.format("Page %d / %d", spellPage, maxPage))
        spellPageFS:Show()
        spellPrevBtn:Show()
        spellNextBtn:Show()
    else
        spellPageFS:Hide()
        spellPrevBtn:Hide()
        spellNextBtn:Hide()
    end
end

local function RefreshOrderList()
    if not orderPage then return end
    local order = ns.GetStatOrder()
    local n = #order
    for i = 1, n do
        local row = orderRows[i]
        local key = order[i]
        local meta = ns.STAT_META[key]
        if row and meta then
            row.statKey = key
            row.posIdx = i
            row.numFS:SetText(string.format("%d.", i))
            row.cb:SetChecked(ns.db and ns.db.enabled and ns.db.enabled[key] and true or false)
            row.icon:SetTexture(meta.icon)
            row.text:SetText(string.format("|cffe8c060%s|r - %s", meta.label, meta.name))
            row:SetAlpha((draggingRowIdx == i) and 0.28 or 1.0)
        end
    end
end

local function StopRowDrag()
    if not draggingRowIdx then return end
    draggingRowIdx = nil
    if orderPage then
        orderPage:SetScript("OnUpdate", nil)
    end
    if dragGhost then
        dragGhost:Hide()
    end
    RefreshOrderList()
    ns.ApplyDisplaySettings()
    if ns.RequestUpdate then ns.RequestUpdate(true) end
end

local function SelectTab(which)
    generalPage:Hide()
    orderPage:Hide()
    advancedPage:Hide()
    tabGenBtn:SetAlpha(0.65)
    tabOrdBtn:SetAlpha(0.65)
    tabAdvBtn:SetAlpha(0.65)

    if which == "ORDER" then
        orderPage:Show()
        tabOrdBtn:SetAlpha(1.0)
        RefreshOrderList()
    elseif which == "ADVANCED" then
        advancedPage:Show()
        tabAdvBtn:SetAlpha(1.0)
        RefreshCustomSpellList()
    else
        generalPage:Show()
        tabGenBtn:SetAlpha(1.0)
    end
end

local function BuildOptionsFrame()
    if optionsFrame then return optionsFrame end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "TankStatsOptionsFrame", UIParent, template)
    f:SetSize(470, 646)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "TankStatsOptionsFrame")
    end

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        f:SetBackdropColor(0.06, 0.08, 0.11, 0.95)
        f:SetBackdropBorderColor(0.91, 0.75, 0.38, 0.70)
    end

    -- Header
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
    title:SetText("|cffe8c060Tank|rStats  |cff888888v" .. ns.VERSION .. " (WoW Forever)|r")

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    -- Tabs: General | Order | Advanced
    tabGenBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    tabGenBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -38)
    tabGenBtn:SetSize(104, 22)
    tabGenBtn:SetText("General")
    tabGenBtn:SetScript("OnClick", function() SelectTab("GENERAL") end)

    tabOrdBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    tabOrdBtn:SetPoint("LEFT", tabGenBtn, "RIGHT", 6, 0)
    tabOrdBtn:SetSize(104, 22)
    tabOrdBtn:SetText("Order")
    tabOrdBtn:SetScript("OnClick", function() SelectTab("ORDER") end)

    tabAdvBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    tabAdvBtn:SetPoint("LEFT", tabOrdBtn, "RIGHT", 6, 0)
    tabAdvBtn:SetSize(104, 22)
    tabAdvBtn:SetText("Advanced")
    tabAdvBtn:SetScript("OnClick", function() SelectTab("ADVANCED") end)

    -- Page containers
    generalPage = CreateFrame("Frame", nil, f)
    generalPage:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -64)
    generalPage:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 42)

    orderPage = CreateFrame("Frame", nil, f)
    orderPage:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -64)
    orderPage:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 42)
    orderPage:Hide()

    advancedPage = CreateFrame("Frame", nil, f)
    advancedPage:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -64)
    advancedPage:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 42)
    advancedPage:Hide()

    ----------------------------------------------------------------------------
    -- GENERAL TAB
    ----------------------------------------------------------------------------
    local secTheme = generalPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secTheme:SetPoint("TOPLEFT", generalPage, "TOPLEFT", 16, -4)
    secTheme:SetText("|cffe8c060Theme & Style|r")

    CreateCycleButton(generalPage, "Theme", 16, -22, 140, ns.THEMES,
        function() return ns.db.theme end,
        function(v) ns.db.theme = v end)

    CreateCycleButton(generalPage, "Style", 166, -22, 140, ns.STYLE_MODES,
        function() return ns.db.style end,
        function(v) ns.db.style = v end)

    CreateCycleButton(generalPage, "Layout", 316, -22, 136, ns.LAYOUT_MODES,
        function() return ns.db.layout end,
        function(v) ns.db.layout = v end)

    -- Custom Color Swatches
    CreateColorSwatch(generalPage, "Label", 16, -66, false,
        function() local l = ns.ResolveThemeColors(); return l end,
        function(r, g, b) ns.db.labelColor = { r, g, b } end)

    CreateColorSwatch(generalPage, "Value", 124, -66, false,
        function() local _, v = ns.ResolveThemeColors(); return v end,
        function(r, g, b) ns.db.valueColor = { r, g, b } end)

    CreateColorSwatch(generalPage, "Background", 232, -66, true,
        function() local _, _, bg = ns.ResolveThemeColors(); return bg end,
        function(r, g, b, a) ns.db.bgColor = { r, g, b, a } end)

    CreateColorSwatch(generalPage, "Border", 354, -66, false,
        function() local _, _, _, br = ns.ResolveThemeColors(); return br end,
        function(r, g, b) ns.db.borderColor = { r, g, b } end)

    -- Visuals & Formulas
    local secGen = generalPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secGen:SetPoint("TOPLEFT", generalPage, "TOPLEFT", 16, -94)
    secGen:SetText("|cffe8c060Visuals & Formulas|r")

    CreateCheckbox(generalPage, "Lock Frame Position", 16, -112,
        function() return ns.db.locked end,
        function(v) ns.db.locked = v end)

    CreateCheckbox(generalPage, "Show Stat Icons", 236, -112,
        function() return ns.db.showIcons end,
        function(v) ns.db.showIcons = v end)

    CreateCheckbox(generalPage, "Show Background", 16, -134,
        function() return ns.db.showBackdrop end,
        function(v) ns.db.showBackdrop = v end)

    CreateCheckbox(generalPage, "Show Expertise as %", 236, -134,
        function() return ns.db.expAsPercent end,
        function(v) ns.db.expAsPercent = v end)

    CreateCheckbox(generalPage, "Smart Crit Cap Warnings", 16, -156,
        function() return ns.db.capWarnings end,
        function(v) ns.db.capWarnings = v end,
        "Colors CRITR / DEF red or amber when below the boss crit-immunity cap, and green once crit-immune.")

    CreateCheckbox(generalPage, "Color-code All Caps", 236, -156,
        function() return ns.db.colorCaps end,
        function(v) ns.db.colorCaps = v end,
        "Turns HIT, EXP, ARM, and AVO values green once you reach their raid-boss caps (8% Hit, 6.5% Exp, 75% Armor DR, 102.4% CTC).")

    CreateCheckbox(generalPage, "Include Block in AVO", 16, -178,
        function() return ns.db.includeBlock end,
        function(v) ns.db.includeBlock = v end)

    CreateCheckbox(generalPage, "Include Temp CDs in EHP", 236, -178,
        function() return ns.db.includeTempCDs end,
        function(v) ns.db.includeTempCDs = v end)

    CreateCheckbox(generalPage, "Show Minimap Button", 16, -200,
        function() return ns.db.showMinimapButton ~= false end,
        function(v)
            ns.db.showMinimapButton = v
            if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        end,
        "Show or hide the quick toggle button on the Minimap border.")

    -- Frame Border, Target & Visibility
    CreateCycleButton(generalPage, "Frame Border (L/R Click)", 16, -232, 140, ns.GetBorderModes,
        function() return ns.db.borderStyle end,
        function(v) ns.db.borderStyle = v end)

    CreateCycleButton(generalPage, "Target Level", 166, -232, 140, ns.TARGET_MODES,
        function() return ns.db.targetMode end,
        function(v) ns.db.targetMode = v end)

    CreateCycleButton(generalPage, "Visibility", 316, -232, 136, ns.VISIBILITY_MODES,
        function() return ns.db.visibility end,
        function(v)
            ns.db.visibility = v
            if v ~= "HIDDEN" then
                ns.db.lastVisibility = v
            end
        end)

    -- Displayed Stats
    local secStats = generalPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secStats:SetPoint("TOPLEFT", generalPage, "TOPLEFT", 16, -280)
    secStats:SetText("|cffe8c060Displayed Stats|r")

    for i, key in ipairs(ns.STAT_ORDER) do
        local meta = ns.STAT_META[key]
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        CreateCheckbox(generalPage, meta.label .. " - " .. meta.name, 16 + col * 220, -298 - row * 21,
            function() return ns.db.enabled[key] end,
            function(v) ns.db.enabled[key] = v end)
    end

    -- Sizing & Overrides
    local secSliders = generalPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secSliders:SetPoint("TOPLEFT", generalPage, "TOPLEFT", 16, -410)
    secSliders:SetText("|cffe8c060Sizing & Overrides|r")

    CreateSlider(generalPage, "Font Size", 16, -428, 204, 10, 28, 1,
        function() return ns.db.fontSize end,
        function(v) ns.db.fontSize = v end)

    CreateSlider(generalPage, "Spacing", 246, -428, 204, 1, 36, 1,
        function() return ns.db.spacing end,
        function(v) ns.db.spacing = v end)

    CreateSlider(generalPage, "Scale", 16, -466, 204, 0.6, 2.0, 0.05,
        function() return ns.db.scale end,
        function(v) ns.db.scale = v end,
        function(v) return string.format("%.2f", v) end)

    CreateSlider(generalPage, "Border Size", 246, -466, 204, 1, 4, 1,
        function() return ns.db.borderSize or 1 end,
        function(v) ns.db.borderSize = v end)

    CreateSlider(generalPage, "Custom Extra DR %", 16, -504, 204, 0, 50, 1,
        function() return ns.db.customDRPct end,
        function(v) ns.db.customDRPct = v end,
        function(v) return string.format("%d%%", v) end)

    ----------------------------------------------------------------------------
    -- ORDER TAB (Drag-and-Drop Display Stat Order)
    ----------------------------------------------------------------------------
    orderPage:SetScript("OnHide", StopRowDrag)

    local secOrder = orderPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secOrder:SetPoint("TOPLEFT", orderPage, "TOPLEFT", 16, -4)
    secOrder:SetText("|cffe8c060Display Stat Order|r")

    local resetOrderBtn = CreateFrame("Button", nil, orderPage, "UIPanelButtonTemplate")
    resetOrderBtn:SetPoint("TOPRIGHT", orderPage, "TOPRIGHT", -16, -2)
    resetOrderBtn:SetSize(104, 20)
    resetOrderBtn:SetText("Reset Order")
    resetOrderBtn:SetScript("OnClick", function()
        StopRowDrag()
        ns.ResetStatOrder()
        ns.ApplyDisplaySettings()
        if ns.RequestUpdate then ns.RequestUpdate(true) end
        ns.RefreshOptionsUI()
    end)

    local orderHint = orderPage:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    orderHint:SetPoint("TOPLEFT", orderPage, "TOPLEFT", 16, -22)
    orderHint:SetText("Drag any row up or down to reorder stats. Toggle checkboxes to show/hide.")

    -- Floating ghost row shown while dragging
    dragGhost = CreateFrame("Frame", nil, UIParent, template)
    dragGhost:SetSize(438, 32)
    dragGhost:SetFrameStrata("TOOLTIP")
    dragGhost:Hide()
    if dragGhost.SetBackdrop then
        dragGhost:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
            insets = { left = 1, right = 1, top = 1, bottom = 1 },
        })
        dragGhost:SetBackdropColor(0.10, 0.13, 0.18, 0.94)
        dragGhost:SetBackdropBorderColor(0.91, 0.75, 0.38, 0.90)
    end
    dragGhost.icon = dragGhost:CreateTexture(nil, "OVERLAY")
    dragGhost.icon:SetSize(16, 16)
    dragGhost.icon:SetPoint("LEFT", dragGhost, "LEFT", 36, 0)
    dragGhost.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    dragGhost.text = dragGhost:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    dragGhost.text:SetPoint("LEFT", dragGhost.icon, "RIGHT", 6, 0)

    local ROW_PITCH = 38
    for i = 1, #ns.STAT_ORDER do
        local row = CreateFrame("Frame", nil, orderPage)
        row:SetPoint("TOPLEFT", orderPage, "TOPLEFT", 16, -42 - (i - 1) * ROW_PITCH)
        row:SetSize(438, 32)
        row:EnableMouse(true)

        if i % 2 == 1 then
            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(1, 1, 1, 0.04)
        end

        row.hoverBg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.hoverBg:SetAllPoints()
        row.hoverBg:SetColorTexture(0.91, 0.75, 0.38, 0.12)
        row.hoverBg:Hide()

        row.numFS = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.numFS:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.numFS:SetWidth(20)
        row.numFS:SetJustifyH("RIGHT")

        row.cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.cb:SetPoint("LEFT", row.numFS, "RIGHT", 4, 0)
        row.cb:SetSize(22, 22)
        row.cb:SetScript("OnClick", function(self)
            if row.statKey and ns.db and ns.db.enabled then
                ns.db.enabled[row.statKey] = self:GetChecked() and true or false
                ns.ApplyDisplaySettings()
                if ns.RequestUpdate then ns.RequestUpdate(true) end
                ns.RefreshOptionsUI()
            end
        end)

        row.icon = row:CreateTexture(nil, "OVERLAY")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row.cb, "RIGHT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetJustifyH("LEFT")

        -- Subtle 3-bar drag grip indicator on the right
        for barIdx = -1, 1 do
            local grip = row:CreateTexture(nil, "OVERLAY")
            grip:SetSize(14, 1)
            grip:SetPoint("RIGHT", row, "RIGHT", -12, barIdx * 4)
            grip:SetColorTexture(0.75, 0.75, 0.75, 0.45)
        end

        row:SetScript("OnEnter", function(self)
            if not draggingRowIdx then
                self.hoverBg:Show()
            end
        end)
        row:SetScript("OnLeave", function(self)
            self.hoverBg:Hide()
        end)

        row:SetScript("OnMouseDown", function(self, button)
            if button ~= "LeftButton" or not self.posIdx then return end
            self.hoverBg:Hide()
            draggingRowIdx = self.posIdx

            local meta = ns.STAT_META[self.statKey]
            if meta then
                dragGhost.icon:SetTexture(meta.icon)
                dragGhost.text:SetText(string.format("|cffe8c060%s|r - %s", meta.label, meta.name))
            end
            dragGhost:Show()
            RefreshOrderList()

            local totalRows = #ns.STAT_ORDER
            orderPage:SetScript("OnUpdate", function()
                if not IsMouseButtonDown("LeftButton") then
                    StopRowDrag()
                    return
                end
                local scale = orderPage:GetEffectiveScale()
                local _, cy = GetCursorPosition()
                cy = cy / scale

                local firstRow = orderRows[1]
                local lastRow = orderRows[totalRows]
                local topY = firstRow and firstRow:GetTop() or cy
                local botY = lastRow and lastRow:GetBottom() or cy
                local leftX = firstRow and firstRow:GetLeft() or 0

                local clampedY = math.max(botY + 16, math.min(topY - 16, cy))
                dragGhost:ClearAllPoints()
                dragGhost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", leftX, clampedY)

                local targetIdx = math.floor((topY - cy) / ROW_PITCH) + 1
                targetIdx = math.max(1, math.min(totalRows, targetIdx))
                if targetIdx ~= draggingRowIdx then
                    ns.MoveStatOrder(draggingRowIdx, targetIdx)
                    draggingRowIdx = targetIdx
                    RefreshOrderList()
                    ns.ApplyDisplaySettings()
                end
            end)
        end)

        row:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and draggingRowIdx then
                StopRowDrag()
            end
        end)

        orderRows[i] = row
    end

    ----------------------------------------------------------------------------
    -- ADVANCED TAB (Formula Parameters + Custom SpellID Rules)
    ----------------------------------------------------------------------------
    local secForm = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secForm:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -4)
    secForm:SetText("|cffe8c060Formula Parameters (Press Enter to Apply)|r")

    local resetFormBtn = CreateFrame("Button", nil, advancedPage, "UIPanelButtonTemplate")
    resetFormBtn:SetPoint("TOPRIGHT", advancedPage, "TOPRIGHT", -16, -2)
    resetFormBtn:SetSize(110, 20)
    resetFormBtn:SetText("Reset Formulas")
    resetFormBtn:SetScript("OnClick", function()
        ns.ResetFormulas()
        ns.ApplyDisplaySettings()
        if ns.RequestUpdate then ns.RequestUpdate(true) end
        ns.RefreshOptionsUI()
    end)

    CreateFormulaInput(advancedPage, "Armor Base Const", 16,  -28, "armorBaseConst")
    CreateFormulaInput(advancedPage, "Armor Per Level",  16,  -52, "armorPerLevel")
    CreateFormulaInput(advancedPage, "Max Armor DR %",   16,  -76, "armorCapPct")
    CreateFormulaInput(advancedPage, "Defense % / Pt",   16, -100, "defPerPoint")
    CreateFormulaInput(advancedPage, "Level Penalty %",  16, -124, "levelPenalty")

    CreateFormulaInput(advancedPage, "Base Miss %",      242,  -28, "baseMiss")
    CreateFormulaInput(advancedPage, "Base Crit %",      242,  -52, "baseCrit")
    CreateFormulaInput(advancedPage, "Hit Cap %",        242,  -76, "hitCap")
    CreateFormulaInput(advancedPage, "Expertise Cap %",  242, -100, "expCap")
    CreateFormulaInput(advancedPage, "Uncrushable %",    242, -124, "ctcCap")

    -- Custom SpellID Rules
    local secSpells = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    secSpells:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -158)
    secSpells:SetText("|cffe8c060Custom SpellID Rules (Active Buffs / Debuffs)|r")

    local spellHint = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    spellHint:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -174)
    spellHint:SetText("Applies while the aura is on you. Use a negative value for debuffs (e.g. -25 DR).")

    -- Input row: SpellID | Stat | Value | Add
    local idLbl = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    idLbl:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -194)
    idLbl:SetText("Spell ID")

    local spellIdBox = CreateFrame("EditBox", nil, advancedPage, "InputBoxTemplate")
    spellIdBox:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 20, -208)
    spellIdBox:SetSize(78, 22)
    spellIdBox:SetAutoFocus(false)
    spellIdBox:SetNumeric(true)
    spellIdBox:SetMaxLetters(9)

    local selectedSpellStat = "DR"
    local statLbl = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statLbl:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 108, -194)
    statLbl:SetText("Affects Stat")

    local spellStatBtn = CreateFrame("Button", nil, advancedPage, "UIPanelButtonTemplate")
    spellStatBtn:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 108, -208)
    spellStatBtn:SetSize(128, 22)
    spellStatBtn:SetText(StatLabelFor(selectedSpellStat))
    spellStatBtn:SetScript("OnClick", function(self)
        local list = ns.CUSTOM_SPELL_STATS
        local idx = 1
        for i, it in ipairs(list) do
            if it.key == selectedSpellStat then idx = i; break end
        end
        local nxt = list[(idx % #list) + 1]
        selectedSpellStat = nxt.key
        self:SetText(nxt.label)
    end)

    local valLbl = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    valLbl:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 246, -194)
    valLbl:SetText("Value")

    local spellValBox = CreateFrame("EditBox", nil, advancedPage, "InputBoxTemplate")
    spellValBox:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 250, -208)
    spellValBox:SetSize(70, 22)
    spellValBox:SetAutoFocus(false)
    spellValBox:SetMaxLetters(8)

    local addSpellBtn = CreateFrame("Button", nil, advancedPage, "UIPanelButtonTemplate")
    addSpellBtn:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 332, -208)
    addSpellBtn:SetSize(120, 22)
    addSpellBtn:SetText("Add Spell Rule")
    addSpellBtn:SetScript("OnClick", function()
        local id = tonumber(spellIdBox:GetText())
        local val = tonumber(spellValBox:GetText())
        if not id or id <= 0 or not val or val == 0 then
            print("|cffe8c060TankStats:|r Enter a valid Spell ID and non-zero Value.")
            return
        end
        ns.db.customSpells = ns.db.customSpells or {}
        local sName = ns.GetSpellNameAndIcon(id)
        table.insert(ns.db.customSpells, {
            spellID = id,
            name = sName,
            stat = selectedSpellStat,
            value = val,
            enabled = true,
        })
        spellIdBox:SetText("")
        spellValBox:SetText("")
        spellIdBox:ClearFocus()
        spellValBox:ClearFocus()
        RefreshCustomSpellList()
        if ns.RequestUpdate then ns.RequestUpdate(true) end
    end)

    -- Spell list rows
    spellEmptyFS = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    spellEmptyFS:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -248)
    spellEmptyFS:SetText("No custom SpellID rules added yet.")

    for i = 1, SPELLS_PER_PAGE do
        local row = CreateFrame("Frame", nil, advancedPage)
        row:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -242 - (i - 1) * 28)
        row:SetSize(436, 24)
        row:Hide()

        row.cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.cb:SetPoint("LEFT", row, "LEFT", 0, 0)
        row.cb:SetSize(20, 20)
        row.cb:SetScript("OnClick", function(self)
            local rule = ns.db.customSpells and ns.db.customSpells[row.ruleIndex]
            if rule then
                rule.enabled = self:GetChecked() and true or false
                if ns.RequestUpdate then ns.RequestUpdate(true) end
            end
        end)

        row.icon = row:CreateTexture(nil, "OVERLAY")
        row.icon:SetSize(16, 16)
        row.icon:SetPoint("LEFT", row.cb, "RIGHT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetJustifyH("LEFT")

        row.del = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        row.del:SetSize(24, 20)
        row.del:SetText("X")
        row.del:SetScript("OnClick", function()
            if ns.db.customSpells and row.ruleIndex then
                table.remove(ns.db.customSpells, row.ruleIndex)
                RefreshCustomSpellList()
                if ns.RequestUpdate then ns.RequestUpdate(true) end
            end
        end)

        spellRows[i] = row
    end

    spellPrevBtn = CreateFrame("Button", nil, advancedPage, "UIPanelButtonTemplate")
    spellPrevBtn:SetPoint("TOPLEFT", advancedPage, "TOPLEFT", 16, -448)
    spellPrevBtn:SetSize(64, 20)
    spellPrevBtn:SetText("< Prev")
    spellPrevBtn:SetScript("OnClick", function()
        spellPage = spellPage - 1
        RefreshCustomSpellList()
    end)

    spellPageFS = advancedPage:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    spellPageFS:SetPoint("LEFT", spellPrevBtn, "RIGHT", 10, 0)

    spellNextBtn = CreateFrame("Button", nil, advancedPage, "UIPanelButtonTemplate")
    spellNextBtn:SetPoint("LEFT", spellPageFS, "RIGHT", 10, 0)
    spellNextBtn:SetSize(64, 20)
    spellNextBtn:SetText("Next >")
    spellNextBtn:SetScript("OnClick", function()
        spellPage = spellPage + 1
        RefreshCustomSpellList()
    end)

    ----------------------------------------------------------------------------
    -- FOOTER BUTTONS (shared across tabs)
    ----------------------------------------------------------------------------
    local resetPosBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetPosBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 12)
    resetPosBtn:SetSize(120, 22)
    resetPosBtn:SetText("Reset Position")
    resetPosBtn:SetScript("OnClick", function()
        ns.ResetPosition()
        ns.ApplyDisplaySettings()
    end)

    local resetAllBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    resetAllBtn:SetPoint("LEFT", resetPosBtn, "RIGHT", 8, 0)
    resetAllBtn:SetSize(120, 22)
    resetAllBtn:SetText("Reset Defaults")
    resetAllBtn:SetScript("OnClick", function()
        ns.ResetDefaults()
        ns.ApplyDisplaySettings()
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        if ns.RequestUpdate then ns.RequestUpdate(true) end
        ns.RefreshOptionsUI()
    end)

    local debugBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    debugBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 12)
    debugBtn:SetSize(110, 22)
    debugBtn:SetText("Debug Dump")
    debugBtn:SetScript("OnClick", function()
        if ns.PrintDebug then ns.PrintDebug() end
    end)

    SelectTab("GENERAL")
    optionsFrame = f
    return f
end

function ns.RefreshOptionsUI()
    if not optionsFrame then return end
    for _, ctrl in ipairs(controls) do
        if ctrl.Refresh then
            ctrl:Refresh()
        end
    end
    for _, eb in ipairs(formulaBoxes) do
        local cur = (ns.db.formulas and ns.db.formulas[eb.formulaKey]) or ns.DEFAULT_FORMULAS[eb.formulaKey]
        eb:SetText(tostring(cur))
    end
    RefreshOrderList()
    RefreshCustomSpellList()
end

function ns.OpenOptions()
    local f = BuildOptionsFrame()
    ns.RefreshOptionsUI()
    f:Show()
end

function ns.ToggleOptions()
    local f = BuildOptionsFrame()
    if f:IsShown() then
        f:Hide()
    else
        ns.RefreshOptionsUI()
        f:Show()
    end
end

function ns.RegisterBlizzardSettings()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    pcall(function()
        local panel = CreateFrame("Frame")
        panel.name = "TankStats"

        local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        title:SetPoint("TOPLEFT", 16, -16)
        title:SetText("|cffe8c060Tank|rStats (WoW Forever)")

        local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
        desc:SetText("Use /ts or /tankstats, or click the button below to open TankStats options.")

        local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        btn:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -14)
        btn:SetSize(170, 26)
        btn:SetText("Open TankStats Options")
        btn:SetScript("OnClick", function()
            ns.OpenOptions()
        end)

        local category = Settings.RegisterCanvasLayoutCategory(panel, "TankStats")
        Settings.RegisterAddOnCategory(category)
    end)
end

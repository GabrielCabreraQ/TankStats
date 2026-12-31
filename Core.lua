local addonName, ns = ...

local eventFrame = CreateFrame("Frame")
local pendingUpdate = false

local function DoUpdate()
    pendingUpdate = false
    if not ns.db then return end
    local stats = ns.CalculateStats()
    ns.UpdateDisplay(stats)
end

function ns.RequestUpdate(immediate)
    if immediate then
        DoUpdate()
        return
    end
    if pendingUpdate then
        return
    end
    pendingUpdate = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.10, DoUpdate)
    else
        DoUpdate()
    end
end

-- Unit events filtered in C++ via RegisterUnitEvent("player") for zero raid-wide Lua overhead
local PLAYER_UNIT_EVENTS = {
    "UNIT_STATS",
    "UNIT_MAXHEALTH",
    "UNIT_AURA",
    "UNIT_INVENTORY_CHANGED",
    "UNIT_RESISTANCES",
}

local GLOBAL_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "COMBAT_RATING_UPDATE",
    "UPDATE_SHAPESHIFT_FORM",
    "TRAIT_CONFIG_UPDATED",
    "ACTIVE_COMBAT_CONFIG_CHANGED",
    "CHARACTER_POINTS_CHANGED",
    "PLAYER_LEVEL_UP",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_REGEN_ENABLED",
    "PLAYER_REGEN_DISABLED",
}

local usedUnitEventFilter = false
for _, evt in ipairs(PLAYER_UNIT_EVENTS) do
    local ok = eventFrame.RegisterUnitEvent and pcall(eventFrame.RegisterUnitEvent, eventFrame, evt, "player")
    if ok then
        usedUnitEventFilter = true
    else
        pcall(eventFrame.RegisterEvent, eventFrame, evt)
    end
end

for _, evt in ipairs(GLOBAL_EVENTS) do
    pcall(eventFrame.RegisterEvent, eventFrame, evt)
end

local UNIT_EVENT_SET = {
    UNIT_STATS = true,
    UNIT_MAXHEALTH = true,
    UNIT_AURA = true,
    UNIT_INVENTORY_CHANGED = true,
    UNIT_RESISTANCES = true,
}

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        ns.InitDB()
        ns.CreateDisplay()
        ns.RegisterBlizzardSettings()
        return
    end

    if not ns.db then return end

    if not usedUnitEventFilter and UNIT_EVENT_SET[event] and arg1 ~= "player" then
        return
    end

    if event == "PLAYER_LOGIN" and ns.InitMinimapButton then
        ns.InitMinimapButton()
    end

    if event == "PLAYER_EQUIPMENT_CHANGED" or event == "UNIT_INVENTORY_CHANGED"
       or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN" then
        ns.InvalidateEquipmentCache()
    end

    if event == "TRAIT_CONFIG_UPDATED" or event == "ACTIVE_COMBAT_CONFIG_CHANGED" or event == "CHARACTER_POINTS_CHANGED" then
        ns.InvalidateTalentCache()
    end

    if event == "PLAYER_TARGET_CHANGED" and ns.db.targetMode ~= "TARGET" then
        return
    end

    ns.RequestUpdate(event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN")
end)

--------------------------------------------------------------------------------
-- Slash Commands (/tankstats and /ts)
--------------------------------------------------------------------------------
SLASH_TANKSTATS1 = "/tankstats"
SLASH_TANKSTATS2 = "/ts"

local function CycleKey(list, current)
    for i, it in ipairs(list) do
        if it.key == current then
            local nxt = list[(i % #list) + 1]
            return nxt.key, nxt.label
        end
    end
    return list[1].key, list[1].label
end

SlashCmdList.TANKSTATS = function(msg)
    local cmd = (msg or ""):match("^%s*(%S*)"):lower()

    if cmd == "" or cmd == "config" or cmd == "options" then
        ns.ToggleOptions()
    elseif cmd == "lock" then
        ns.db.locked = true
        ns.ApplyDisplaySettings()
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Frame locked. (Shift+Drag to move while locked)")
    elseif cmd == "unlock" then
        ns.db.locked = false
        ns.ApplyDisplaySettings()
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Frame unlocked. Drag to move.")
    elseif cmd == "reset" then
        ns.ResetPosition()
        ns.ApplyDisplaySettings()
        print("|cffe8c060TankStats:|r Position reset to center.")
    elseif cmd == "block" then
        ns.db.includeBlock = not ns.db.includeBlock
        ns.RequestUpdate(true)
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Include Block in AVO: " .. (ns.db.includeBlock and "|cff33ff99ON|r" or "|cffff5c5cOFF|r"))
    elseif cmd == "theme" then
        local key, label = CycleKey(ns.THEMES, ns.db.theme)
        ns.db.theme = key
        ns.ApplyDisplaySettings()
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Theme -> " .. label)
    elseif cmd == "style" then
        local key, label = CycleKey(ns.STYLE_MODES, ns.db.style)
        ns.db.style = key
        ns.ApplyDisplaySettings()
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Style -> " .. label)
    elseif cmd == "border" then
        local key, label = CycleKey(ns.GetBorderModes(), ns.db.borderStyle)
        ns.db.borderStyle = key
        ns.ApplyDisplaySettings()
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Frame Border -> " .. label)
    elseif cmd == "toggle" then
        local shown = ns.ToggleVisibility()
        ns.ApplyDisplaySettings()
        ns.RequestUpdate(true)
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Display " .. (shown and "|cff33ff99ON|r" or "|cffff5c5cOFF|r"))
    elseif cmd == "minimap" then
        ns.db.showMinimapButton = not (ns.db.showMinimapButton ~= false)
        if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
        ns.RefreshOptionsUI()
        print("|cffe8c060TankStats:|r Minimap button " .. (ns.db.showMinimapButton and "|cff33ff99SHOWN|r" or "|cffff5c5cHIDDEN|r"))
    elseif cmd == "debug" then
        ns.PrintDebug()
    else
        print("|cffe8c060TankStats|r commands:")
        print("  |cffffffff/ts|r or |cffffffff/tankstats|r - Open options")
        print("  |cffffffff/ts theme|r - Cycle color theme")
        print("  |cffffffff/ts style|r - Cycle bar style (Bar / Tiles / Inline)")
        print("  |cffffffff/ts border|r - Cycle frame border style")
        print("  |cffffffff/ts toggle|r - Toggle display On / Off")
        print("  |cffffffff/ts minimap|r - Show or hide Minimap button")
        print("  |cffffffff/ts lock|r / |cffffffff/ts unlock|r - Lock or unlock frame")
        print("  |cffffffff/ts reset|r - Reset frame position")
        print("  |cffffffff/ts block|r - Toggle Block in Avoidance (AVO)")
        print("  |cffffffff/ts debug|r - Print raw WoW Forever API & formula values")
    end
end

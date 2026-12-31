local addonName, ns = ...

ns.ADDON_NAME = addonName
ns.VERSION = "1.3.0"

ns.STAT_ORDER = {
    "HIT",
    "ARM",
    "AVO",
    "EXP",
    "CRITR",
    "EHP",
    "DEF",
    "BLK",
    "BLKV",
    "HP",
}

ns.STAT_META = {
    HIT   = { label = "HIT",   name = "Melee Hit %",      default = true,  role = "threat",    icon = "Interface\\Icons\\Ability_Marksmanship" },
    ARM   = { label = "ARM",   name = "Armor",            default = true,  role = "survival",  icon = "Interface\\Icons\\Spell_Nature_EnchantArmor" },
    AVO   = { label = "AVO",   name = "Avoidance %",      default = true,  role = "avoidance", icon = "Interface\\Icons\\Ability_Defend" },
    EXP   = { label = "EXP",   name = "Expertise",        default = true,  role = "threat",    icon = "Interface\\Icons\\Ability_MeleeDamage" },
    CRITR = { label = "CRITR", name = "Crit Reduction %", default = true,  role = "avoidance", icon = "Interface\\Icons\\INV_Shield_06" },
    EHP   = { label = "EHP",   name = "Effective Health", default = true,  role = "survival",  icon = "Interface\\Icons\\Spell_Holy_BlessingOfStamina" },
    DEF   = { label = "DEF",   name = "Defense Skill",    default = false, role = "avoidance", icon = "Interface\\Icons\\INV_Shield_04" },
    BLK   = { label = "BLK",   name = "Block Chance %",   default = false, role = "avoidance", icon = "Interface\\Icons\\INV_Shield_05" },
    BLKV  = { label = "BLKV",  name = "Block Value",      default = false, role = "avoidance", icon = "Interface\\Icons\\Ability_Warrior_ShieldWall" },
    HP    = { label = "HP",    name = "Max Health",       default = false, role = "survival",  icon = "Interface\\Icons\\Spell_Holy_GreaterHeal" },
}

ns.THEMES = {
    { key = "FOREVER_GOLD", label = "Forever Gold" },
    { key = "CLASS",        label = "Class Colored" },
    { key = "ROLE_SPLIT",   label = "Role Split" },
    { key = "CLASSIC_CYAN", label = "Classic Cyan" },
    { key = "CUSTOM",       label = "Custom" },
}

ns.THEME_PRESETS = {
    FOREVER_GOLD = {
        label  = { 0.91, 0.75, 0.38 },
        value  = { 0.96, 0.96, 0.96 },
        bg     = { 0.05, 0.06, 0.09, 0.72 },
        border = { 0.91, 0.75, 0.38 },
    },
    CLASS = {
        label  = { 0.78, 0.61, 0.43 }, -- overridden dynamically with RAID_CLASS_COLORS
        value  = { 1.00, 1.00, 1.00 },
        bg     = { 0.05, 0.06, 0.09, 0.72 },
        border = { 0.78, 0.61, 0.43 },
    },
    ROLE_SPLIT = {
        label  = { 0.49, 0.78, 1.00 },
        value  = { 0.98, 0.98, 0.98 },
        bg     = { 0.05, 0.07, 0.10, 0.72 },
        border = { 0.82, 0.86, 0.92 },
        roles  = {
            threat    = { 1.00, 0.72, 0.30 },
            survival  = { 0.30, 0.90, 0.66 },
            avoidance = { 0.49, 0.78, 1.00 },
        },
    },
    CLASSIC_CYAN = {
        label  = { 0.32, 0.82, 1.00 },
        value  = { 1.00, 1.00, 1.00 },
        bg     = { 0.04, 0.06, 0.09, 0.65 },
        border = { 0.32, 0.82, 1.00 },
    },
}

ns.STYLE_MODES = {
    { key = "PILL",   label = "Bar" },
    { key = "TILES",  label = "Stacked Tiles" },
    { key = "INLINE", label = "Minimal Inline" },
}

ns.LAYOUT_MODES = {
    { key = "HORIZONTAL", label = "Horizontal" },
    { key = "VERTICAL",   label = "Vertical" },
    { key = "GRID",       label = "Grid" },
}

ns.BORDER_MODES = {
    { key = "NONE",        label = "None",                 kind = "none",   pad = 6 },
    { key = "THIN",        label = "Thin Line",            kind = "vector", pad = 8 },
    { key = "BRACKETS",    label = "Corner Brackets",      kind = "vector", pad = 10 },
    { key = "ORNATE",      label = "Ornate Corners",       kind = "vector", pad = 11 },
    { key = "TOOLTIP",     label = "Blizzard Tooltip",     kind = "blizz",  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",                baseEdgeSize = 12, pad = 10 },
    { key = "DIALOG",      label = "Blizzard Dialog",      kind = "blizz",  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",           baseEdgeSize = 16, pad = 12 },
    { key = "DIALOG_GOLD", label = "Blizzard Dialog Gold", kind = "blizz",  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border",      baseEdgeSize = 16, pad = 12 },
    { key = "WOOD",        label = "Blizzard Wood",        kind = "blizz",  edgeFile = "Interface\\AchievementFrame\\UI-Achievement-WoodBorder", baseEdgeSize = 16, pad = 12 },
}

local EXCLUDED_LSM_BORDERS = {
    ["1 pixel"]              = true,
    ["1px"]                  = true,
    ["blizzard party"]       = true,
    ["blizzard bubble"]      = true,
    ["blizzard chat bubble"] = true,
    ["tooltip enlarged"]     = true,
    ["double line"]          = true,
    ["none"]                 = true,
}

local cachedBorderModes = nil
local cachedBorderByKey = nil

function ns.GetBorderModes()
    if cachedBorderModes then
        return cachedBorderModes, cachedBorderByKey
    end
    local list = {}
    local byKey = {}
    local seenPaths = {}

    for _, m in ipairs(ns.BORDER_MODES) do
        list[#list + 1] = m
        byKey[m.key] = m
        if m.edgeFile then
            seenPaths[m.edgeFile:lower()] = true
        end
    end

    -- Auto-import any extra borders from LibSharedMedia-3.0 if installed (skipping excluded ones)
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    if lsm and lsm.HashTable then
        local ok, tbl = pcall(lsm.HashTable, lsm, "border")
        if ok and type(tbl) == "table" then
            local names = {}
            for name in pairs(tbl) do
                names[#names + 1] = name
            end
            table.sort(names)
            for _, name in ipairs(names) do
                local path = tbl[name]
                if type(path) == "string" and path ~= ""
                   and not EXCLUDED_LSM_BORDERS[name:lower()]
                   and not seenPaths[path:lower()] then
                    seenPaths[path:lower()] = true
                    local key = "LSM:" .. name
                    local entry = {
                        key = key,
                        label = name,
                        kind = "blizz",
                        edgeFile = path,
                        baseEdgeSize = 14,
                        pad = 11,
                    }
                    list[#list + 1] = entry
                    byKey[key] = entry
                end
            end
        end
    end

    cachedBorderModes = list
    cachedBorderByKey = byKey
    return list, byKey
end

function ns.GetBorderInfo(key)
    local _, byKey = ns.GetBorderModes()
    return byKey[key] or byKey.THIN or ns.BORDER_MODES[1]
end

ns.CUSTOM_SPELL_STATS = {
    { key = "DR",    label = "Damage Red. %" },
    { key = "AVO",   label = "Avoidance %" },
    { key = "CRITR", label = "Crit Red. %" },
    { key = "ARMOR", label = "Flat Armor" },
    { key = "HIT",   label = "Hit %" },
    { key = "EXP",   label = "Expertise %" },
}

ns.DEFAULT_FORMULAS = {
    armorBaseConst = 400,
    armorPerLevel  = 85,
    armorCapPct    = 75,
    defPerPoint    = 0.04,
    baseMiss       = 5.0,
    baseCrit       = 5.0,
    levelPenalty   = 0.20,
    hitCap         = 8.0,
    expCap         = 6.5,
    ctcCap         = 102.4,
}

ns.TARGET_MODES = {
    { key = "BOSS",   label = "Raid Boss (+3)", offset = 3 },
    { key = "PLUS2",  label = "+2 Level",       offset = 2 },
    { key = "PLUS1",  label = "+1 Level",       offset = 1 },
    { key = "SAME",   label = "Same (+0)",      offset = 0 },
    { key = "TARGET", label = "Current Target", offset = nil },
}

ns.VISIBILITY_MODES = {
    { key = "ALWAYS",   label = "Always" },
    { key = "TANK",     label = "Tank Form / Stance" },
    { key = "COMBAT",   label = "In Combat" },
    { key = "INSTANCE", label = "In Instance" },
    { key = "HIDDEN",   label = "Hidden (Off)" },
}

ns.DEFAULTS = {
    locked = false,
    point = "CENTER",
    relPoint = "CENTER",
    x = 0,
    y = -180,
    fontSize = 15,
    spacing = 14,
    scale = 1.0,
    layout = "HORIZONTAL", -- "HORIZONTAL", "VERTICAL", "GRID"
    gridCols = 3,
    theme = "FOREVER_GOLD",
    style = "PILL",        -- "PILL", "TILES", "INLINE"
    borderStyle = "THIN",  -- key from ns.GetBorderModes()
    borderSize = 1,        -- 1..4 thickness / edge scale
    showIcons = true,
    showBackdrop = true,
    capWarnings = true,    -- amber/red CRITR when below cap, green when crit immune
    colorCaps = false,     -- green HIT/EXP/ARM/AVO when capped
    labelColor  = { 0.91, 0.75, 0.38 },
    valueColor  = { 0.96, 0.96, 0.96 },
    bgColor     = { 0.05, 0.06, 0.09, 0.72 },
    borderColor = { 0.91, 0.75, 0.38 },
    targetMode = "BOSS",
    includeBlock = true,
    includeTempCDs = false,
    expAsPercent = true,
    customDRPct = 0,
    visibility = "ALWAYS",
    lastVisibility = "ALWAYS",
    showMinimapButton = true,
    minimap = { minimapPos = 220, hide = false },
    enabled = {
        HIT   = true,
        ARM   = true,
        AVO   = true,
        EXP   = true,
        CRITR = true,
        EHP   = true,
        DEF   = false,
        BLK   = false,
        BLKV  = false,
        HP    = false,
    },
    statOrder = {
        "HIT",
        "ARM",
        "AVO",
        "EXP",
        "CRITR",
        "EHP",
        "DEF",
        "BLK",
        "BLKV",
        "HP",
    },
    formulas = {
        armorBaseConst = 400,
        armorPerLevel  = 85,
        armorCapPct    = 75,
        defPerPoint    = 0.04,
        baseMiss       = 5.0,
        baseCrit       = 5.0,
        levelPenalty   = 0.20,
        hitCap         = 8.0,
        expCap         = 6.5,
        ctcCap         = 102.4,
    },
    customSpells = {},
}

local classColorCache = nil

function ns.ResolveThemeColors(classFile)
    local db = ns.db or ns.DEFAULTS
    local themeKey = db.theme or "FOREVER_GOLD"

    if themeKey == "CUSTOM" then
        return db.labelColor or ns.DEFAULTS.labelColor,
               db.valueColor or ns.DEFAULTS.valueColor,
               db.bgColor or ns.DEFAULTS.bgColor,
               db.borderColor or ns.DEFAULTS.borderColor,
               nil
    end

    local preset = ns.THEME_PRESETS[themeKey] or ns.THEME_PRESETS.FOREVER_GOLD
    if themeKey == "CLASS" then
        local cf = classFile or (UnitClass and select(2, UnitClass("player")))
        local cc = cf and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cf]
        if cc then
            if not classColorCache then
                classColorCache = { cc.r, cc.g, cc.b }
            else
                classColorCache[1], classColorCache[2], classColorCache[3] = cc.r, cc.g, cc.b
            end
            return classColorCache, preset.value, preset.bg, classColorCache, nil
        end
    end

    return preset.label, preset.value, preset.bg, preset.border, preset.roles
end

local function DeepCopy(src)
    if type(src) ~= "table" then
        return src
    end
    local copy = {}
    for k, v in pairs(src) do
        copy[k] = DeepCopy(v)
    end
    return copy
end

local function MergeDefaults(dst, defaults)
    for k, v in pairs(defaults) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = DeepCopy(v)
            else
                MergeDefaults(dst[k], v)
            end
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

local REMOVED_BORDERS = {
    POKEMON = true,
    SIMPLE  = true,
    DOUBLE  = true,
    PARTY   = true,
    CHAT    = true,
    ["LSM:1 Pixel"] = true,
    ["LSM:Tooltip enlarged"] = true,
    ["LSM:Blizzard Party"] = true,
    ["LSM:Blizzard Chat Bubble"] = true,
}

local function SanitizeStatOrder(order)
    local out = {}
    local seen = {}
    if type(order) == "table" then
        for _, key in ipairs(order) do
            if ns.STAT_META[key] and not seen[key] then
                seen[key] = true
                out[#out + 1] = key
            end
        end
    end
    for _, key in ipairs(ns.STAT_ORDER) do
        if not seen[key] then
            seen[key] = true
            out[#out + 1] = key
        end
    end
    return out
end

function ns.GetStatOrder()
    return (ns.db and ns.db.statOrder) or ns.STAT_ORDER
end

function ns.MoveStatOrder(fromIdx, toIdx)
    if not (ns.db and ns.db.statOrder) then return end
    local order = ns.db.statOrder
    local n = #order
    if fromIdx < 1 or fromIdx > n then return end
    toIdx = math.max(1, math.min(n, toIdx))
    if fromIdx == toIdx then return end
    local item = table.remove(order, fromIdx)
    table.insert(order, toIdx, item)
end

function ns.ResetStatOrder()
    if not ns.db then return end
    ns.db.statOrder = DeepCopy(ns.STAT_ORDER)
end

function ns.InitDB()
    if type(TankStatsDB) ~= "table" then
        TankStatsDB = {}
    end
    ns.db = MergeDefaults(TankStatsDB, ns.DEFAULTS)
    ns.db.statOrder = SanitizeStatOrder(ns.db.statOrder)
    if REMOVED_BORDERS[ns.db.borderStyle] then
        ns.db.borderStyle = "THIN"
    end
    return ns.db
end

function ns.ResetFormulas()
    if not ns.db then return end
    ns.db.formulas = DeepCopy(ns.DEFAULT_FORMULAS)
end

function ns.ToggleVisibility()
    if not ns.db then return false end
    if ns.db.visibility == "HIDDEN" then
        local restore = ns.db.lastVisibility
        if not restore or restore == "HIDDEN" then
            restore = "ALWAYS"
        end
        ns.db.visibility = restore
        return true
    else
        ns.db.lastVisibility = ns.db.visibility or "ALWAYS"
        ns.db.visibility = "HIDDEN"
        return false
    end
end

function ns.ResetDefaults()
    TankStatsDB = DeepCopy(ns.DEFAULTS)
    ns.db = TankStatsDB
    return ns.db
end

function ns.ResetPosition()
    if not ns.db then return end
    ns.db.point = ns.DEFAULTS.point
    ns.db.relPoint = ns.DEFAULTS.relPoint
    ns.db.x = ns.DEFAULTS.x
    ns.db.y = ns.DEFAULTS.y
end

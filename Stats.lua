local _, ns = ...

local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local wipe = wipe or table.wipe

-- Cached static / rare state + last-known non-secret values (Interface 16001 safety)
local PLAYER_CLASS_FILE = UnitClass and select(2, UnitClass("player")) or nil
local cache = {}
local talentCache = nil
local cachedHasShield = nil

-- Static reusable tables to keep raid updates zero-GC
local auraByID = {}
local auraByName = {}
local drPool = {}
local drSources = {}
local drCount = 0
local prevDRCount = 0
local accClassDR = 1.0
local accBuffDR = 1.0
local accIncludeTempCDs = false
local statsOut = { drSources = drSources }

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end
ns.IsSecret = IsSecret

local function SafeNum(v, cacheKey, fallback)
    if type(v) == "number" and not IsSecret(v) then
        if cacheKey then
            cache[cacheKey] = v
        end
        return v
    end
    if cacheKey and cache[cacheKey] ~= nil then
        return cache[cacheKey]
    end
    return fallback or 0
end

local function SafeStr(v)
    if type(v) == "string" and not IsSecret(v) then
        return v
    end
    return nil
end

local function SafeCall(fn, ...)
    if type(fn) ~= "function" then
        return false
    end
    return pcall(fn, ...)
end

local function GetPlayerClassFile()
    if not PLAYER_CLASS_FILE and UnitClass then
        PLAYER_CLASS_FILE = select(2, UnitClass("player"))
    end
    return PLAYER_CLASS_FILE
end
ns.GetPlayerClassFile = GetPlayerClassFile

--------------------------------------------------------------------------------
-- Talents (C_Traits / C_ClassTalents for WoW Forever Interface 16001)
--------------------------------------------------------------------------------
function ns.InvalidateTalentCache()
    talentCache = nil
end

function ns.InvalidateEquipmentCache()
    cachedHasShield = nil
end

local function ReadTalentRanks()
    if talentCache ~= nil then
        return talentCache
    end
    local CT = C_ClassTalents
    local T = C_Traits
    if not (CT and CT.GetActiveConfigID and T and T.GetConfigInfo and T.GetTreeNodes
            and T.GetNodeInfo and T.GetEntryInfo and T.GetDefinitionInfo) then
        return {}
    end

    local ok, result = pcall(function()
        local configID = CT.GetActiveConfigID()
        if not configID or IsSecret(configID) then
            return nil
        end
        local info = T.GetConfigInfo(configID)
        if not info or not info.treeIDs then
            return nil
        end
        local out = {}
        local nodeCount = 0
        for _, treeID in ipairs(info.treeIDs) do
            local nodes = T.GetTreeNodes(treeID)
            if nodes then
                for _, nodeID in ipairs(nodes) do
                    local nodeInfo = T.GetNodeInfo(configID, nodeID)
                    if nodeInfo then
                        nodeCount = nodeCount + 1
                        local rank = nodeInfo.currentRank or nodeInfo.ranksPurchased or 0
                        if type(rank) == "number" and not IsSecret(rank) and rank > 0 then
                            local entryID = (nodeInfo.activeEntry and nodeInfo.activeEntry.entryID)
                                or (nodeInfo.entryIDs and nodeInfo.entryIDs[1])
                            local entryInfo = entryID and T.GetEntryInfo(configID, entryID)
                            local defInfo = entryInfo and entryInfo.definitionID
                                and T.GetDefinitionInfo(entryInfo.definitionID)
                            if defInfo and type(defInfo.spellID) == "number" and not IsSecret(defInfo.spellID) then
                                out[defInfo.spellID] = rank
                            end
                        end
                    end
                end
            end
        end
        return nodeCount > 0 and out or nil
    end)

    if ok and result then
        talentCache = result
        return talentCache
    end
    return {}
end

--------------------------------------------------------------------------------
-- Player Auras (O(1) GetPlayerAuraBySpellID preferred; zero-alloc fallback scan)
--------------------------------------------------------------------------------
local hasDirectAuraAPI = C_UnitAuras and type(C_UnitAuras.GetPlayerAuraBySpellID) == "function"

local function HasPlayerAuraID(spellID)
    if hasDirectAuraAPI then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, spellID)
        if ok and aura ~= nil then
            return true
        end
        return false
    end
    return auraByID[spellID] == true
end

function ns.GetSpellNameAndIcon(spellID)
    if type(spellID) ~= "number" then return nil, nil end
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == "table" then
            local name = SafeStr(info.name)
            local icon = (not IsSecret(info.iconID)) and info.iconID or nil
            return name, icon
        end
    elseif GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, spellID)
        if ok then
            return SafeStr(name), (not IsSecret(icon)) and icon or nil
        end
    end
    return nil, nil
end

local function ScanAurasIfNeeded(needNameScan)
    if hasDirectAuraAPI and not needNameScan then
        return
    end
    wipe(auraByID)
    wipe(auraByName)

    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 60 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok or not aura then
                break
            end
            local spellID = aura.spellId
            if type(spellID) == "number" and not IsSecret(spellID) then
                auraByID[spellID] = true
            end
            local name = SafeStr(aura.name)
            if name then
                auraByName[name] = true
            end
        end
    elseif UnitBuff then
        for i = 1, 60 do
            local ok, name, _, _, _, _, _, _, _, _, spellID = pcall(UnitBuff, "player", i)
            if not ok or not name then
                break
            end
            if type(spellID) == "number" and not IsSecret(spellID) then
                auraByID[spellID] = true
            end
            local safeName = SafeStr(name)
            if safeName then
                auraByName[safeName] = true
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Equipment & Target Helpers
--------------------------------------------------------------------------------
local function HasShieldEquipped()
    if cachedHasShield ~= nil then
        return cachedHasShield
    end
    local has = false
    if GetInventoryItemLink then
        local ok, link = pcall(GetInventoryItemLink, "player", 17)
        if ok and link and not IsSecret(link) then
            local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
            if getInfo then
                local ok2, _, _, _, equipLoc = pcall(getInfo, link)
                if ok2 and equipLoc == "INVTYPE_SHIELD" then
                    has = true
                end
            end
        end
    end
    cachedHasShield = has
    return has
end

local function GetTargetLevel(playerLevel)
    local mode = (ns.db and ns.db.targetMode) or "BOSS"
    if mode == "SAME" then
        return playerLevel, 0
    elseif mode == "PLUS1" then
        return playerLevel + 1, 1
    elseif mode == "PLUS2" then
        return playerLevel + 2, 2
    elseif mode == "TARGET" then
        if UnitExists and UnitExists("target") then
            local ok, tLvl = pcall(UnitLevel, "target")
            if ok and type(tLvl) == "number" and not IsSecret(tLvl) then
                if tLvl == -1 then
                    return playerLevel + 3, 3
                elseif tLvl > 0 then
                    return tLvl, tLvl - playerLevel
                end
            end
        end
        return playerLevel + 3, 3
    end
    return playerLevel + 3, 3
end

--------------------------------------------------------------------------------
-- Stat Readers
--------------------------------------------------------------------------------
local function ReadDefense(playerLevel)
    local defaultBase = playerLevel * 5
    local baseDef, modDef

    if UnitDefenseSkill then
        local ok, b, m = pcall(UnitDefenseSkill, "player")
        if ok then
            if type(b) == "number" and not IsSecret(b) and b > 0 then
                baseDef = b
                cache.defBase = b
            end
            if type(m) == "number" and not IsSecret(m) then
                modDef = m
                cache.defMod = m
            end
        end
    elseif UnitDefense then
        local ok, b, m = pcall(UnitDefense, "player")
        if ok then
            if type(b) == "number" and not IsSecret(b) and b > 0 then
                baseDef = b
                cache.defBase = b
            end
            if type(m) == "number" and not IsSecret(m) then
                modDef = m
                cache.defMod = m
            end
        end
    end

    if baseDef == nil then
        baseDef = cache.defBase or defaultBase
    end
    if modDef == nil then
        modDef = cache.defMod or 0
    end

    if modDef == 0 and baseDef > defaultBase then
        modDef = baseDef - defaultBase
        baseDef = defaultBase
    end

    if modDef == 0 and CR_DEFENSE_SKILL and GetCombatRatingBonus then
        local ok, bonus = pcall(GetCombatRatingBonus, CR_DEFENSE_SKILL)
        if ok and type(bonus) == "number" and not IsSecret(bonus) and bonus > 0 then
            modDef = math_floor(bonus)
            cache.defMod = modDef
        end
    end

    return baseDef, modDef, baseDef + modDef
end

local function ReadArmor()
    local ok, baseArmor, effectiveArmor = SafeCall(UnitArmor, "player")
    if ok then
        local eff = SafeNum(effectiveArmor, "armor", 0)
        local base = SafeNum(baseArmor, "baseArmor", eff)
        return base, eff
    end
    return cache.baseArmor or 0, cache.armor or 0
end

local function ReadHit()
    local ratingHit = 0
    if CR_HIT_MELEE and GetCombatRatingBonus then
        local ok, val = pcall(GetCombatRatingBonus, CR_HIT_MELEE)
        if ok and type(val) == "number" and not IsSecret(val) then
            ratingHit = val
            cache.ratingHit = val
        elseif cache.ratingHit then
            ratingHit = cache.ratingHit
        end
    end

    local modHit = 0
    if GetHitModifier then
        local ok, val = pcall(GetHitModifier)
        if ok and type(val) == "number" and not IsSecret(val) then
            modHit = val
            cache.modHit = val
        elseif cache.modHit then
            modHit = cache.modHit
        end
    end

    return ratingHit + modHit
end

local function ReadExpertise()
    local expPct = nil
    local expPts = nil

    if GetExpertisePercent then
        local ok, mhPct = pcall(GetExpertisePercent)
        if ok and type(mhPct) == "number" and not IsSecret(mhPct) then
            expPct = mhPct
            cache.expPct = mhPct
        end
    end

    if GetExpertise then
        local ok, mhExp = pcall(GetExpertise)
        if ok and type(mhExp) == "number" and not IsSecret(mhExp) then
            expPts = mhExp
            cache.expPts = mhExp
        end
    end

    if expPct == nil and CR_EXPERTISE and GetCombatRatingBonus then
        local ok, val = pcall(GetCombatRatingBonus, CR_EXPERTISE)
        if ok and type(val) == "number" and not IsSecret(val) then
            expPts = expPts or val
            expPct = val * 0.25
            cache.expPct = expPct
            cache.expPts = expPts
        end
    end

    expPct = expPct or cache.expPct
    expPts = expPts or cache.expPts

    if expPct == nil and expPts ~= nil then
        expPct = expPts * 0.25
    elseif expPts == nil and expPct ~= nil then
        expPts = expPct * 4
    end

    return expPct or 0, expPts or 0
end

-- Module-level zero-allocation DR accumulator
local function AddDR(name, pct, isBuff, isTemp)
    drCount = drCount + 1
    local entry = drPool[drCount]
    if not entry then
        entry = {}
        drPool[drCount] = entry
    end
    local applied = (not isTemp) or accIncludeTempCDs
    entry.name = name
    entry.pct = pct
    entry.isTemp = isTemp and true or false
    entry.applied = applied
    drSources[drCount] = entry

    if applied then
        local mult = 1.0 - (pct / 100)
        if isBuff then
            accBuffDR = accBuffDR * mult
        else
            accClassDR = accClassDR * mult
        end
    end
end

local IRF_LABELS = {
    [1] = "Improved Righteous Fury (1/3)",
    [2] = "Improved Righteous Fury (2/3)",
    [3] = "Improved Righteous Fury (3/3)",
}

--------------------------------------------------------------------------------
-- Main Calculation (WoW Forever Level 60 / Interface 16001)
--------------------------------------------------------------------------------
function ns.CalculateStats()
    local db = ns.db or ns.DEFAULTS
    local f = db.formulas or ns.DEFAULT_FORMULAS
    local classFile = GetPlayerClassFile()
    local playerLevel = SafeNum(UnitLevel("player"), "playerLevel", 60)
    local targetLevel, levelDiff = GetTargetLevel(playerLevel)
    local attackerSkill = targetLevel * 5

    -- Configurable formula parameters (Advanced tab)
    local armorBaseConst   = tonumber(f.armorBaseConst) or 400
    local armorPerLevel    = tonumber(f.armorPerLevel)  or 85
    local armorCap         = math_min(0.99, math_max(0, (tonumber(f.armorCapPct) or 75) / 100))
    local defPerPoint      = tonumber(f.defPerPoint)    or 0.04
    local baseMiss         = tonumber(f.baseMiss)       or 5.0
    local baseCrit         = tonumber(f.baseCrit)       or 5.0
    local lvlPenaltyPerLvl = tonumber(f.levelPenalty)   or 0.20
    local hitCap           = tonumber(f.hitCap)         or 8.0
    local expCap           = tonumber(f.expCap)         or 6.5
    local ctcCap           = tonumber(f.ctcCap)         or 102.4

    -- Pre-scan auras if needed (Paladin Iron Creed or fallback API)
    ScanAurasIfNeeded(classFile == "PALADIN")

    -- Evaluate active custom SpellID bonuses (zero overhead when list is empty)
    local customArmorBonus = 0
    local customAvoBonus   = 0
    local customCritBonus  = 0
    local customHitBonus   = 0
    local customExpBonus   = 0
    local customSpells = db.customSpells
    local hasCustomSpells = type(customSpells) == "table" and #customSpells > 0

    if hasCustomSpells then
        for i = 1, #customSpells do
            local rule = customSpells[i]
            if rule and rule.enabled ~= false and type(rule.spellID) == "number" and type(rule.value) == "number" then
                if HasPlayerAuraID(rule.spellID) then
                    local st = rule.stat
                    if st == "ARMOR" then
                        customArmorBonus = customArmorBonus + rule.value
                    elseif st == "AVO" then
                        customAvoBonus = customAvoBonus + rule.value
                    elseif st == "CRITR" then
                        customCritBonus = customCritBonus + rule.value
                    elseif st == "HIT" then
                        customHitBonus = customHitBonus + rule.value
                    elseif st == "EXP" then
                        customExpBonus = customExpBonus + rule.value
                    end
                end
            end
        end
    end

    -- Health & Armor
    local okHP, rawHP = SafeCall(UnitHealthMax, "player")
    local maxHealth = SafeNum(okHP and rawHP or nil, "maxHealth", 1)
    local baseArmor, effectiveArmor = ReadArmor()
    effectiveArmor = math_max(0, effectiveArmor + customArmorBonus)

    -- Classic / WoW Forever physical mitigation formula vs targetLevel
    local armorConst = armorBaseConst + armorPerLevel * targetLevel
    local armorDR = 0
    if effectiveArmor > 0 and (effectiveArmor + armorConst) > 0 then
        armorDR = math_min(armorCap, effectiveArmor / (effectiveArmor + armorConst))
    end

    -- Defense & Crit Reduction
    local defBase, defBonus, defTotal = ReadDefense(playerLevel)
    local critRedFromDef = (defTotal - playerLevel * 5) * defPerPoint
    local critRedFromResil = 0
    if CR_CRIT_TAKEN_MELEE and GetCombatRatingBonus then
        local ok, rVal = pcall(GetCombatRatingBonus, CR_CRIT_TAKEN_MELEE)
        if ok and type(rVal) == "number" and not IsSecret(rVal) and rVal > 0 then
            critRedFromResil = rVal
        end
    end
    local critReduction = math_max(0, critRedFromDef + critRedFromResil + customCritBonus)
    local critCap = math_max(0, baseCrit + levelDiff * lvlPenaltyPerLvl)
    local bossCritChance = math_max(0, critCap - critReduction)
    local critImmune = bossCritChance <= 0.001

    -- Avoidance (WoW Forever linear Defense scaling; Night Elf Quickness is already in GetDodgeChance)
    local okDodge, rawDodge = SafeCall(GetDodgeChance)
    local okParry, rawParry = SafeCall(GetParryChance)
    local okBlock, rawBlock = SafeCall(GetBlockChance)
    local okBlkVal, rawBlkVal = SafeCall(GetShieldBlock)

    local dodgeChance = SafeNum(okDodge and rawDodge or nil, "dodge", 0)
    local parryChance = SafeNum(okParry and rawParry or nil, "parry", 0)
    local blockChance = SafeNum(okBlock and rawBlock or nil, "block", 0)
    local blockValue  = SafeNum(okBlkVal and rawBlkVal or nil, "blockValue", 0)
    local hasShield   = HasShieldEquipped()

    local levelPenalty = levelDiff * lvlPenaltyPerLvl
    local enemyMiss = math_max(0, baseMiss + (defTotal - attackerSkill) * defPerPoint)
    local effDodge  = math_max(0, dodgeChance - levelPenalty)
    local effParry  = (parryChance > 0) and math_max(0, parryChance - levelPenalty) or 0
    local effBlock  = (hasShield and blockChance > 0) and math_max(0, blockChance - levelPenalty) or 0

    local avoidancePure = enemyMiss + effDodge + effParry + customAvoBonus
    local avoidanceWithBlock = avoidancePure + effBlock
    local avoidance = db.includeBlock and avoidanceWithBlock or avoidancePure

    -- Hit & Expertise
    local hitChance = ReadHit() + customHitBonus
    local expPct, expPts = ReadExpertise()
    expPct = expPct + customExpBonus
    expPts = expPts + (customExpBonus * 4)

    -- Class & Buff Damage Reduction (zero-alloc)
    local okFormID, rawFormID = SafeCall(GetShapeshiftFormID)
    local formID = SafeNum(okFormID and rawFormID or nil, "formID", 0)
    local okFormIdx, rawFormIdx = SafeCall(GetShapeshiftForm)
    local formIdx = SafeNum(okFormIdx and rawFormIdx or nil, "formIdx", 0)

    accClassDR = 1.0
    accBuffDR = 1.0
    accIncludeTempCDs = db.includeTempCDs and true or false
    drCount = 0
    local isTankForm = false

    -- Warrior: Defensive Stance (-10% damage taken)
    if classFile == "WARRIOR" then
        local inDefStance = (formID == 18) or (formIdx == 2) or HasPlayerAuraID(71)
        if inDefStance then
            isTankForm = true
            AddDR("Defensive Stance", 10, false, false)
        end
    end

    -- Paladin: Improved Righteous Fury (spell 20468: 4%/8%/12% DR while RF 25780 active) & Iron Creed (-6%)
    if classFile == "PALADIN" then
        local hasRF = HasPlayerAuraID(25780) or auraByName["Righteous Fury"]
        if hasRF then
            isTankForm = true
            local talents = ReadTalentRanks()
            local irfRank = talents[20468] or 0
            if irfRank > 0 then
                AddDR(IRF_LABELS[irfRank] or "Improved Righteous Fury", irfRank * 4, false, false)
            end
        end
        if auraByName["Iron Creed"] then
            AddDR("Iron Creed", 6, true, false)
        end
    end

    -- Druid: Bear / Dire Bear Form (Forever reports Bear formID as 8 or 5)
    if classFile == "DRUID" then
        local inBear = (formID == 8) or (formID == 5) or HasPlayerAuraID(5487) or HasPlayerAuraID(9634)
        if inBear then
            isTankForm = true
        end
    end

    -- Temporary Defensive Cooldowns (applied to EHP only if db.includeTempCDs is true)
    if HasPlayerAuraID(871) then
        AddDR("Shield Wall", 75, true, true)
    end
    if HasPlayerAuraID(22812) then
        AddDR("Barkskin", 20, true, true)
    end
    if HasPlayerAuraID(20594) then
        AddDR("Stoneform", 10, true, true)
    end
    if HasPlayerAuraID(498) or HasPlayerAuraID(5573) then
        AddDR("Divine Protection", 50, true, true)
    end
    if HasPlayerAuraID(6940) or HasPlayerAuraID(20729) then
        AddDR("Blessing of Sacrifice", 30, true, true)
    end

    -- Custom SpellID Damage Reduction rules
    if hasCustomSpells then
        for i = 1, #customSpells do
            local rule = customSpells[i]
            if rule and rule.enabled ~= false and rule.stat == "DR"
               and type(rule.spellID) == "number" and type(rule.value) == "number"
               and rule.value ~= 0 and HasPlayerAuraID(rule.spellID) then
                local sName = rule.name or ns.GetSpellNameAndIcon(rule.spellID) or ("Spell " .. rule.spellID)
                AddDR(sName, rule.value, true, false)
            end
        end
    end

    -- User custom extra DR %
    local customDR = tonumber(db.customDRPct) or 0
    if customDR > 0 then
        customDR = math_min(90, customDR)
        AddDR("Custom DR", customDR, true, false)
    end

    -- Clear any trailing entries from previous update so #drSources stays exact
    for i = drCount + 1, prevDRCount do
        drSources[i] = nil
    end
    prevDRCount = drCount

    local otherDR = accClassDR * accBuffDR
    local denom = (1.0 - armorDR) * otherDR
    local ehp = (denom > 0) and (maxHealth / denom) or maxHealth

    local s = statsOut
    s.classFile = classFile
    s.playerLevel = playerLevel
    s.targetLevel = targetLevel
    s.levelDiff = levelDiff
    s.maxHealth = maxHealth
    s.armor = effectiveArmor
    s.baseArmor = baseArmor
    s.armorDR = armorDR
    s.armorCap = armorCap
    s.defenseBase = defBase
    s.defenseBonus = defBonus
    s.defenseTotal = defTotal
    s.dodge = dodgeChance
    s.parry = parryChance
    s.block = blockChance
    s.blockValue = blockValue
    s.hasShield = hasShield
    s.enemyMiss = enemyMiss
    s.effDodge = effDodge
    s.effParry = effParry
    s.effBlock = effBlock
    s.avoidancePure = avoidancePure
    s.avoidanceWithBlock = avoidanceWithBlock
    s.avoidance = avoidance
    s.hit = hitChance
    s.hitCap = hitCap
    s.expertisePct = expPct
    s.expertisePoints = expPts
    s.expCap = expCap
    s.ctcCap = ctcCap
    s.critReduction = critReduction
    s.critCap = critCap
    s.bossCritChance = bossCritChance
    s.critImmune = critImmune
    s.classDR = accClassDR
    s.buffDR = accBuffDR
    s.otherDR = otherDR
    s.ehp = ehp
    s.isTankForm = isTankForm

    ns.lastStats = s
    return s
end

--------------------------------------------------------------------------------
-- Debug Command (/ts debug)
--------------------------------------------------------------------------------
function ns.PrintDebug()
    ns.InvalidateEquipmentCache()
    local s = ns.CalculateStats()
    local function fmtVal(v)
        if v == nil then return "nil" end
        if IsSecret(v) then return "<SECRET>" end
        return tostring(v)
    end

    print("|cff52d1ff[TankStats Debug]|r WoW Forever (Interface 16001) v" .. ns.VERSION)
    print(string.format("  Class: %s | Level: %d | Target: %d (%+d) | TankForm: %s | Shield: %s",
        tostring(s.classFile), s.playerLevel, s.targetLevel, s.levelDiff, tostring(s.isTankForm), tostring(s.hasShield)))

    local okDS, ds1, ds2 = SafeCall(UnitDefenseSkill, "player")
    local okUD, ud1, ud2 = SafeCall(UnitDefense, "player")
    print(string.format("  UnitDefenseSkill: ok=%s (%s, %s) | UnitDefense: ok=%s (%s, %s) | Computed: %d (%d+%d)",
        tostring(okDS), fmtVal(ds1), fmtVal(ds2), tostring(okUD), fmtVal(ud1), fmtVal(ud2),
        s.defenseTotal, s.defenseBase, s.defenseBonus))

    local okHM, hm = SafeCall(GetHitModifier)
    local okCRH, crh = SafeCall(GetCombatRatingBonus, CR_HIT_MELEE)
    print(string.format("  Hit: GetHitModifier=%s | CR_HIT_MELEE=%s | Total=%.2f%%",
        fmtVal(okHM and hm or nil), fmtVal(okCRH and crh or nil), s.hit))

    local okEP, ep = SafeCall(GetExpertisePercent)
    local okE, e = SafeCall(GetExpertise)
    print(string.format("  Expertise: GetExpertisePercent=%s | GetExpertise=%s | Computed=%.2f%% (%.1f pts)",
        fmtVal(okEP and ep or nil), fmtVal(okE and e or nil), s.expertisePct, s.expertisePoints))

    local okAE, ae = SafeCall(C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness, s.armor, s.targetLevel)
    print(string.format("  Armor: %d | FormulaDR=%.2f%% | C_PaperDollInfo=%.2f%%",
        s.armor, s.armorDR * 100, (okAE and type(ae) == "number" and not IsSecret(ae)) and (ae * 100) or -1))

    print(string.format("  Avoidance: Miss=%.2f%% Dodge=%.2f%% Parry=%.2f%% Block=%.2f%% | Pure=%.2f%% CTC=%.2f%%",
        s.enemyMiss, s.effDodge, s.effParry, s.effBlock, s.avoidancePure, s.avoidanceWithBlock))

    print(string.format("  CritR: %.2f%% / %.2f%% (BossCrit=%.2f%%) | HP=%d | otherDR=%.4f | EHP=%d",
        s.critReduction, s.critCap, s.bossCritChance, s.maxHealth, s.otherDR, math_floor(s.ehp + 0.5)))

    if #s.drSources > 0 then
        local parts = {}
        for _, src in ipairs(s.drSources) do
            parts[#parts + 1] = string.format("%s -%d%%%s", src.name, src.pct, src.applied and "" or " (ignored)")
        end
        print("  DR Sources: " .. table.concat(parts, ", "))
    else
        print("  DR Sources: none")
    end
end

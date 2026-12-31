local _, ns = ...

local ICON_PATH = "Interface\\AddOns\\TankStats\\Media\\Icon"
local BUTTON_NAME = "TankStats"

local dbIcon = nil
local standaloneBtn = nil
local registeredLDB = false

local function PopulateTooltip(tooltip)
    local db = ns.db or ns.DEFAULTS
    local isHidden = (db.visibility == "HIDDEN")

    tooltip:AddDoubleLine("|cffe8c060TankStats|r", "|cffffffffv" .. ns.VERSION .. "|r")
    tooltip:AddDoubleLine("Status:", isHidden and "|cffff5c5cHidden (Off)|r" or "|cff33ff99Shown (On)|r", 0.85, 0.85, 0.85)
    tooltip:AddLine("|cffffffffLeft Click:|r |cffffd100Toggle Display (On / Off)|r")
    tooltip:AddLine("|cffffffffShift + Left Click:|r |cffffd100Lock / Unlock Frame|r")
    tooltip:AddLine("|cffffffffRight Click:|r |cffffd100Open Options|r")
    tooltip:AddLine("|cff888888Drag to move around minimap|r")
end

local function HandleClick(button)
    if not ns.db then return end
    if button == "LeftButton" then
        if IsShiftKeyDown() then
            ns.db.locked = not ns.db.locked
            ns.ApplyDisplaySettings()
            if ns.RefreshOptionsUI then ns.RefreshOptionsUI() end
        else
            ns.ToggleVisibility()
            ns.ApplyDisplaySettings()
            if ns.RequestUpdate then ns.RequestUpdate(true) end
            if ns.RefreshOptionsUI then ns.RefreshOptionsUI() end
        end
    elseif button == "RightButton" then
        if ns.ToggleOptions then ns.ToggleOptions() end
    end
end

local function PositionStandaloneButton(btn, angleDeg)
    local rad = math.rad(angleDeg or 220)
    local radius = (Minimap and Minimap:GetWidth() and (Minimap:GetWidth() * 0.5 + 5)) or 80
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function CreateStandaloneButton()
    if standaloneBtn or not Minimap then return standaloneBtn end

    local btn = CreateFrame("Button", "TankStatsMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", btn, "CENTER", 0, 1)
    bg:SetColorTexture(0, 0, 0, 0.85)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetSize(20, 20)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 1)
    icon:SetTexture(ICON_PATH)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetScript("OnClick", function(_, button)
        HandleClick(button)
        if GameTooltip:IsOwned(btn) then
            GameTooltip:ClearLines()
            PopulateTooltip(GameTooltip)
            GameTooltip:Show()
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:ClearLines()
        PopulateTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            local angle = math.deg(math.atan2(cy - my, cx - mx))
            ns.db.minimap = ns.db.minimap or {}
            ns.db.minimap.minimapPos = angle
            PositionStandaloneButton(self, angle)
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    PositionStandaloneButton(btn, ns.db.minimap and ns.db.minimap.minimapPos or 220)
    standaloneBtn = btn
    return btn
end

function ns.UpdateMinimapButton()
    if not ns.db then return end
    local show = (ns.db.showMinimapButton ~= false)
    ns.db.minimap = ns.db.minimap or { minimapPos = 220 }
    ns.db.minimap.hide = not show

    if dbIcon and registeredLDB then
        if show then
            dbIcon:Show(BUTTON_NAME)
        else
            dbIcon:Hide(BUTTON_NAME)
        end
    elseif standaloneBtn then
        if show then
            standaloneBtn:Show()
        else
            standaloneBtn:Hide()
        end
    end
end

function ns.InitMinimapButton()
    if not ns.db then return end
    ns.db.minimap = ns.db.minimap or { minimapPos = 220 }
    ns.db.minimap.hide = (ns.db.showMinimapButton == false)

    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    local iconLib = LibStub and LibStub("LibDBIcon-1.0", true)

    if ldb and iconLib then
        dbIcon = iconLib
        if not registeredLDB then
            local launcher = ldb:NewDataObject(BUTTON_NAME, {
                type = "launcher",
                label = "TankStats",
                icon = ICON_PATH,
                OnClick = function(_, button)
                    HandleClick(button)
                end,
                OnTooltipShow = function(tooltip)
                    PopulateTooltip(tooltip)
                end,
            })
            if iconLib:IsRegistered(BUTTON_NAME) then
                iconLib:Refresh(BUTTON_NAME, ns.db.minimap)
            else
                iconLib:Register(BUTTON_NAME, launcher, ns.db.minimap)
            end
            registeredLDB = true
        end
    else
        CreateStandaloneButton()
    end

    ns.UpdateMinimapButton()
end

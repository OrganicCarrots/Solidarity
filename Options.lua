local _, ns = ...

local X = 16
local panel, category
local controls = {}

local function tooltipFor(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function header(y, text)
    local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    fs:SetPoint("TOPLEFT", X, y)
    fs:SetText(text)
end

local function checkbox(y, field, label, tip)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", X, y)
    cb.label = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    cb.label:SetText(label)
    cb:SetScript("OnClick", function(self) ns.SetSetting(field, self:GetChecked() and true or false) end)
    tooltipFor(cb, label, tip)
    cb.Refresh = function(self) self:SetChecked(ns.db.settings[field] and true or false) end
    controls[field] = cb
end

local function refresh()
    if not ns.db then return end
    for _, c in pairs(controls) do c:Refresh() end
end

local function build()
    panel = CreateFrame("Frame", "SolidarityOptions")
    panel.name = ns.TITLE

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", X, -16)
    title:SetText(ns.TITLE)
    local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    sub:SetWidth(580)
    sub:SetJustifyH("LEFT")
    sub:SetText(("Version %s. Changes apply right away. /sol help lists the commands."):format(ns.VERSION))

    header(-70, "After a run")
    checkbox(-90, "promptAfterRun", "Remind me to vouch after a boss kill",
        "When you leave a group that killed a boss, a line in chat points you to /sol run so you can vouch for the people you'd group with again. It never vouches for anyone by itself.")
    checkbox(-116, "noteInGroup", "Tell me when an ally is in my group",
        "A line in chat when someone you or your guild vouched for, or someone on the ally list, joins your group.")

    header(-156, "Sharing")
    checkbox(-176, "shareGuild", "Share with my guild",
        "Your boss-kill vouches go to guildmates who have Solidarity, and theirs come to you. Vouches you added by hand stay with you.")
    checkbox(-202, "shareGroup", "Share with my group",
        "The same with the people in your group. Vouches from people outside your guild only show as a gray line and never count as a green check.")
    checkbox(-228, "useList", "Use the union list",
        "Union Hall brings in a shared list where every vouch is checked against Blizzard's data. Only vouches Blizzard backs up count.")

    header(-268, "Display")
    checkbox(-288, "showMinimap", "Show the minimap button",
        "If The Summoners Union or The Scab List is also installed, they share one button.")

    local list = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    list:SetSize(110, 22)
    list:SetText("Open the list")
    list:SetScript("OnClick", function() ns.ToggleWindow() end)
    list:SetPoint("TOPLEFT", X, -328)

    panel:SetScript("OnShow", refresh)
    panel.OnCommit = function() end
    panel.OnDefault = function() ns.ResetSettings() end
    panel.OnRefresh = refresh
    panel.okay, panel.cancel, panel.default, panel.refresh = panel.OnCommit, panel.OnCommit, panel.OnDefault, refresh

    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
    ns.Listen("SETTING_CHANGED", function() if panel:IsShown() then refresh() end end)
end

function ns.OpenOptions()
    if not panel then build() end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("The options can't open during combat. Try again after the fight.")
        return
    end
    if category and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(category.GetID and category:GetID() or category.ID)
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

ns.OnReady(function() if not panel then build() end end)

function ns.OptionControls() return controls, panel, category end

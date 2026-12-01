local VERSION = 6

local function secret(v) return issecretvalue ~= nil and v ~= nil and issecretvalue(v) or false end

local hub = UnionHub
if hub and (hub.version or 0) >= VERSION then return end
hub = hub or {}
hub.version = VERSION
hub.modules = hub.modules or {}
hub.lastTab = hub.lastTab or {}
UnionHub = hub

local ROWS, ROW_H = 14, 20
local WIDTH, HEIGHT, LEFT, GAP, PAD, MIN_W, LINE = 640, 440, 14, 4, 20, 60, 26
local SEARCH_W = 120
local SPAN = WIDTH - LEFT - 18 - SEARCH_W - 10 - LEFT
local SIDE, SIDE_GAP = 40, 6
local ALL, ALL_ICON = "@all", "Interface\\Icons\\INV_Misc_Book_09"
local EDGE = 5
local RETAIL = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
local MENUS = { "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_FRIEND" }

local FILTERS = {
    { id = "@everything", label = "Everything", groups = { warn = true, ally = true } },
    { id = "@warnings", label = "Warnings", group = "warn", groups = { warn = true } },
    { id = "@allies", label = "Allies", group = "ally", groups = { ally = true } },
}
for _, F in ipairs(FILTERS) do
    F.all = true
    F.collect = function()
        local out, seen = {}, {}
        for _, m in ipairs(hub.modules) do
            for _, t in ipairs(m.tabs or {}) do
                if t.group and F.groups[t.group] and not seen[t] then
                    seen[t] = true
                    t.module = m
                    for _, it in ipairs(t.collect() or {}) do out[#out + 1] = { src = t, it = it } end
                end
            end
        end
        return out
    end
end

function hub:Register(m)
    for i, old in ipairs(self.modules) do
        if old.id == m.id then
            table.remove(self.modules, i)
            break
        end
    end
    self.modules[#self.modules + 1] = m
    table.sort(self.modules, function(a, b) return (a.order or 50) < (b.order or 50) end)
    if self.frame then self:Layout() end
end

function hub:Unregister(id)
    for i, m in ipairs(self.modules) do
        if m.id == id then
            table.remove(self.modules, i)
            break
        end
    end
    if self.frame then self:Layout() end
end

function hub:Title()
    local names = {}
    for i, m in ipairs(self.modules) do names[i] = m.title end
    return table.concat(names, " & ")
end

local function tabbed()
    local out = {}
    for _, m in ipairs(hub.modules) do
        if m.tabs and #m.tabs > 0 then out[#out + 1] = m end
    end
    return out
end

function hub:Views()
    local mods, views = tabbed(), {}
    if #mods > 1 then
        local groups = {}
        for _, m in ipairs(mods) do
            for _, t in ipairs(m.tabs) do
                if t.group then groups[t.group] = true end
            end
        end
        local tabs = {}
        for _, F in ipairs(FILTERS) do
            if not F.group or groups[F.group] then tabs[#tabs + 1] = F end
        end
        views[1] = { id = ALL, title = "All", icon = ALL_ICON, tabs = tabs }
    end
    for _, m in ipairs(mods) do
        views[#views + 1] = { id = m.id, title = m.title or m.id, icon = m.icon, tabs = m.tabs, module = m }
    end
    return views
end

function hub:CurrentTab()
    local views = self:Views()
    local pick, view, fallback
    for _, v in ipairs(views) do
        for _, t in ipairs(v.tabs) do
            t.module = v.module
            if not pick and t.id == self.tab then pick, view = t, v end
        end
        if not fallback and v.id == self.current then fallback = v end
    end
    if not pick then
        view = fallback or views[1]
        if not view then
            self.tab, self.view = nil, nil
            return
        end
        local last = self.lastTab[view.id]
        for _, t in ipairs(view.tabs) do
            if t.id == last then pick = t end
        end
        pick = pick or view.tabs[1]
    end
    self.tab, self.current, self.view = pick.id, view.id, view
    self.lastTab[view.id] = pick.id
    return pick
end

local function button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b.label = text
    b.width = w
    b:SetScript("OnClick", onClick)
    return b
end

local function fit(b, minWidth)
    local text = b.label or ""
    local fs = b.GetFontString and b:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(w) ~= "number" or w <= 0 then w = #text * 7 end
    w = math.min(SPAN, math.max(minWidth or 0, MIN_W, math.ceil(w) + PAD))
    b:SetSize(w, 22)
    b.width = w
    return w
end

local function flow(list, line)
    if #list == 0 then return line end
    local x = LEFT
    for _, b in ipairs(list) do
        if x > LEFT and x + b.width > LEFT + SPAN then
            line, x = line + 1, LEFT
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x, -30 - line * LINE)
        b:Show()
        x = x + b.width + GAP
    end
    return line + 1
end

local function sideTab(parent, view)
    local b = CreateFrame("CheckButton", nil, parent)
    b:SetSize(SIDE, SIDE)
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    bg:SetSize(80, 80)
    bg:SetPoint("TOPLEFT", -4, 14)
    b:SetNormalTexture(view.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
    local checked = b.GetCheckedTexture and b:GetCheckedTexture()
    if checked then checked:SetBlendMode("ADD") end
    b.tip = view.title
    b.viewId = view.id
    b:SetScript("OnClick", function(self)
        hub.current, hub.tab, hub.offset = self.viewId, hub.lastTab[self.viewId], 0
        hub:Refresh()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

function hub:MakeButtons()
    local f = self.frame
    for _, v in ipairs(self:Views()) do
        if not self.sideTabs[v.id] then self.sideTabs[v.id] = sideTab(f, v) end
        self.sideTabs[v.id].tip = v.title
        for _, t in ipairs(v.tabs) do
            if not self.tabButtons[t.id] then
                self.tabButtons[t.id] = button(f, t.label, MIN_W, function()
                    hub.tab, hub.offset = t.id, 0
                    hub:Refresh()
                end)
            end
        end
    end
end

function hub:PlaceTop(tab)
    local f = self.frame
    self:MakeButtons()
    for _, b in pairs(self.sideTabs) do b:Hide() end
    for _, b in pairs(self.tabButtons) do b:Hide() end
    local views = self:Views()
    if #views > 1 then
        for i, v in ipairs(views) do
            local b = self.sideTabs[v.id]
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -36 - (i - 1) * (SIDE + SIDE_GAP))
            b:SetChecked(v.id == self.current)
            b:Show()
        end
    end
    local list = {}
    for _, t in ipairs(self.view.tabs) do
        local b = self.tabButtons[t.id]
        fit(b)
        if t == tab then b:LockHighlight() else b:UnlockHighlight() end
        list[#list + 1] = b
    end
    local extra = math.max(0, flow(list, 0) - 1) * LINE
    f:SetSize(WIDTH, HEIGHT + extra)
    for i, row in ipairs(self.rows) do
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 18, -60 - extra - (i - 1) * ROW_H)
    end
end

local function plain(s)
    if type(s) ~= "string" then return "" end
    return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower())
end

function hub:Entries(tab)
    local f = self.frame
    local query = f.search and plain(f.search:GetText()):match("^%s*(.-)%s*$") or ""
    local out = {}
    for _, it in ipairs(tab.collect() or {}) do
        local def, item = tab, it
        if tab.all then def, item = it.src, it.it end
        if query == "" or plain((def.text(item))):find(query, 1, true) then
            out[#out + 1] = { def = def, item = item }
        end
    end
    return out
end

function hub:Summary(tab)
    if tab.module then return tab.module.summary and tab.module.summary() or "" end
    local parts = {}
    for _, m in ipairs(self.modules) do
        local s = m.summary and m.summary()
        if s and s ~= "" then parts[#parts + 1] = s end
    end
    return table.concat(parts, "   ")
end

function hub:Refresh()
    local f = self.frame
    if not f or not f:IsShown() then return end
    local tab = self:CurrentTab()
    if not tab then return end
    self:PlaceTop(tab)
    local items = self:Entries(tab)
    self.offset = math.max(0, math.min(self.offset or 0, #items - ROWS))
    for i = 1, ROWS do
        local row, e = self.rows[i], items[self.offset + i]
        if e then
            local def, it = e.def, e.item
            row.item, row.tabDef = it, def
            local a, b, c = def.text(it)
            if tab.all and def.module then
                b = "[" .. (def.module.short or def.module.title or def.module.id) .. "] " .. (b or "")
            end
            row.name:SetText(a)
            row.what:SetText(b)
            row.date:SetText(c)
            if def.remove and (not def.removable or def.removable(it)) then
                local label = def.button
                if type(label) == "function" then label = label(it) end
                row.remove:SetText(label or "Remove")
                row.remove:Show()
            else
                row.remove:Hide()
            end
            row:Show()
        else
            row.item, row.tabDef = nil, tab
            row:Hide()
        end
    end
    f.summary:SetText(self:Summary(tab))
    f.page:SetText(#items > ROWS and ("%d-%d of %d, scroll for more"):format(self.offset + 1, math.min(self.offset + ROWS, #items), #items)
        or (#items == 0 and "Nothing here yet." or ""))
    local x = -LEFT
    fit(f.options)
    f.options:ClearAllPoints()
    f.options:SetPoint("BOTTOMRIGHT", x, 12)
    x = x - f.options.width - GAP
    for _, b in ipairs(f.extra) do
        if tab.module and b.module == tab.module then
            fit(b, b.minWidth)
            b:ClearAllPoints()
            b:SetPoint("BOTTOMRIGHT", x, 12)
            x = x - b.width - GAP
            b:Show()
        else
            b:Hide()
        end
    end
    f.summary:SetWidth(math.max(MIN_W, WIDTH + x - 16 - 8))
end

function hub:BuildWindow()
    local f = CreateFrame("Frame", "UnionHubFrame", UIParent, "BasicFrameTemplateWithInset")
    self.frame = f
    f:SetSize(WIDTH, HEIGHT)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:Hide()
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "UnionHubFrame")
    f:SetScript("OnShow", function() hub:Refresh() end)

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.title:SetPoint("TOP", 0, -6)
    self.tabButtons = {}
    self.sideTabs = {}

    f.search = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.search:SetSize(SEARCH_W, 20)
    f.search:SetPoint("TOPRIGHT", -18, -31)
    f.search:SetAutoFocus(false)
    f.search:SetScript("OnTextChanged", function()
        hub.offset = 0
        hub:Refresh()
    end)
    f.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    f.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        hub.offset = (hub.offset or 0) - delta * 3
        hub:Refresh()
    end)

    self.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, f)
        row:SetSize(604, ROW_H)
        row:SetPoint("TOPLEFT", 18, -60 - (i - 1) * ROW_H)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.name:SetPoint("LEFT", 0, 0)
        row.name:SetWidth(190)
        row.name:SetJustifyH("LEFT")
        row.what = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        row.what:SetPoint("LEFT", 195, 0)
        row.what:SetWidth(285)
        row.what:SetJustifyH("LEFT")
        row.what:SetWordWrap(false)
        row.date = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        row.date:SetPoint("LEFT", 484, 0)
        row.date:SetWidth(62)
        row.date:SetJustifyH("LEFT")
        row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.remove:SetSize(54, 18)
        row.remove:SetPoint("RIGHT", 0, 0)
        row.remove:SetText("Remove")
        row.remove:SetScript("OnClick", function()
            if row.item and row.tabDef and row.tabDef.remove then
                row.tabDef.remove(row.item)
                hub:Refresh()
            end
        end)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            local text = self.item and self.tabDef and self.tabDef.hover and self.tabDef.hover(self.item)
            if not text then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.name:GetText(), 1, 1, 1)
            GameTooltip:AddLine(text, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.rows[i] = row
    end

    f.page = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.page:SetPoint("BOTTOMLEFT", 16, 40)
    f.page:SetWidth(WIDTH - 32)
    f.page:SetJustifyH("LEFT")
    f.page:SetWordWrap(false)
    f.summary = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.summary:SetPoint("BOTTOMLEFT", 16, 18)
    f.summary:SetJustifyH("LEFT")
    f.summary:SetWordWrap(false)
    f.options = button(f, "Options", 80, function()
        local tab = hub:CurrentTab()
        f:Hide()
        if tab and tab.module then
            if tab.module.options then tab.module.options() end
        else
            hub:OpenOptions(f.options)
        end
    end)
    f.extra = {}
    self:Layout()
end

function hub:Layout()
    local f = self.frame
    f.title:SetText(self:Title())
    self.sideTabs = self.sideTabs or {}
    self:MakeButtons()
    local live = {}
    for _, v in ipairs(self:Views()) do
        for _, t in ipairs(v.tabs) do live[t.id] = true end
    end
    for id, b in pairs(self.tabButtons) do
        if not live[id] then b:Hide() end
    end
    for _, b in pairs(self.sideTabs) do b:Hide() end
    for _, m in ipairs(self.modules) do
        for _, def in ipairs(m.buttons or {}) do
            if not def.frame then
                def.frame = button(f, def.label, def.width or 80, def.onClick)
                def.frame.minWidth = def.width or 0
                f.extra[#f.extra + 1] = def.frame
            end
            def.frame.module = m
        end
    end
    for _, b in ipairs(f.extra) do
        local alive = false
        for _, m in ipairs(self.modules) do
            if b.module == m then alive = true end
        end
        if not alive then b:Hide() end
    end
    self:Refresh()
end

function hub:Toggle(tabId)
    if not self.frame then self:BuildWindow() end
    if tabId then self.tab, self.offset = tabId, 0 end
    if self.frame:IsShown() and not tabId then self.frame:Hide() else self.frame:Show() hub:Refresh() end
end

function hub:Window() return self.frame, self.rows, self.tabButtons end

local function minimapOwner()
    for _, m in ipairs(hub.modules) do
        if m.minimap then return m end
    end
end

function hub:FillTooltip(tt, draggable)
    tt:AddLine(self:Title())
    for _, m in ipairs(self.modules) do
        if m.tooltip then m.tooltip(tt) end
    end
    tt:AddLine(" ")
    tt:AddLine("Left-click: open the list", 0.7, 0.7, 0.7)
    tt:AddLine("Right-click: options", 0.7, 0.7, 0.7)
    if draggable then tt:AddLine("Drag: move this button", 0.7, 0.7, 0.7) end
    for _, m in ipairs(self.modules) do
        if m.tips then m.tips(tt) end
    end
end

function hub:OpenOptions(anchor)
    if #self.modules > 1 and MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(anchor or UIParent, function(_, root)
            root:CreateTitle(hub:Title())
            for _, m in ipairs(hub.modules) do
                if m.options then root:CreateButton(m.title .. " options", m.options) end
            end
        end)
        return
    end
    for _, m in ipairs(self.modules) do
        if m.options then return m.options() end
    end
end

local function placeButton()
    local m = minimapOwner()
    local b = hub.button
    local angle = math.rad(m.minimap.angle() or 225)
    local x, y = math.cos(angle), math.sin(angle)
    if GetMinimapShape and GetMinimapShape() == "SQUARE" then
        local d = math.max(math.abs(x), math.abs(y))
        x, y = x / d, y / d
    end
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", x * (Minimap:GetWidth() / 2 + EDGE), y * (Minimap:GetHeight() / 2 + EDGE))
end

local function followCursor()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    minimapOwner().minimap.setAngle(math.floor(math.deg(math.atan2(py - my, px - mx)) % 360 + 0.5))
    placeButton()
end

local function createButton(icon)
    local b = CreateFrame("Button", "UnionHubMinimapButton", Minimap)
    hub.button = b
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetSize(31, 31)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local overlay = b:CreateTexture(nil, "OVERLAY")
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT")
    local background = b:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local art = b:CreateTexture(nil, "ARTWORK")
    art:SetTexture(icon)
    art:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    if RETAIL then
        overlay:SetSize(50, 50)
        background:SetSize(24, 24)
        background:SetPoint("CENTER")
        art:SetSize(18, 18)
        art:SetPoint("CENTER")
    else
        overlay:SetSize(53, 53)
        background:SetSize(20, 20)
        background:SetPoint("TOPLEFT", 7, -5)
        art:SetSize(17, 17)
        art:SetPoint("TOPLEFT", 7, -6)
    end
    b:SetScript("OnClick", function(self, mouseButton)
        if mouseButton == "RightButton" then hub:OpenOptions(self) else hub:Toggle() end
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        hub:FillTooltip(GameTooltip, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:LockHighlight()
        self:SetScript("OnUpdate", followCursor)
    end)
    b:SetScript("OnDragStop", function(self)
        self:UnlockHighlight()
        self:SetScript("OnUpdate", nil)
    end)
end

function hub:UpdateMinimap()
    local m = minimapOwner()
    if not m or not Minimap then return end
    if not m.minimap.shown() then
        if self.button then self.button:Hide() end
        return
    end
    if not self.button then createButton(m.icon) end
    placeButton()
    self.button:Show()
end

function hub:UnitLines(tooltip, unit)
    if not unit or secret(unit) or not UnitIsPlayer(unit) then return end
    for _, m in ipairs(self.modules) do
        if m.unitLines then
            for _, l in ipairs(m.unitLines(unit) or {}) do tooltip:AddLine(l[1], l[2], l[3], l[4], true) end
        end
    end
end

function hub:FillMenu(root, context)
    local entries = {}
    for _, m in ipairs(self.modules) do
        if m.menu then
            for _, e in ipairs(m.menu(context) or {}) do entries[#entries + 1] = e end
        end
    end
    if #entries == 0 then return end
    root:CreateDivider()
    local sub = root:CreateButton(self:Title())
    for _, e in ipairs(entries) do sub:CreateButton(e[1], e[2]) end
end

if not hub.hooked then
    hub.hooked = true
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
            if tooltip ~= GameTooltip then return end
            local _, unit = tooltip:GetUnit()
            UnionHub:UnitLines(tooltip, unit)
        end)
    elseif GameTooltip then
        GameTooltip:HookScript("OnTooltipSetUnit", function(self)
            local _, unit = self:GetUnit()
            UnionHub:UnitLines(self, unit)
        end)
    end
    if Menu and Menu.ModifyMenu then
        for _, tag in ipairs(MENUS) do
            Menu.ModifyMenu(tag, function(_, root, context) UnionHub:FillMenu(root, context) end)
        end
    end
    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_LOGIN")
    events:SetScript("OnEvent", function() UnionHub:UpdateMinimap() end)
end

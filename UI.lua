-- Fanny Pack options window: a dark, card-based window in the style of
-- Pocket Goblin, with a sidebar of pages. The colours and drawing helpers
-- are shared with Bar.lua through ns.

local ADDON_NAME, ns = ...
local L = ns.L

local MEDIA = "Interface\\AddOns\\" .. ADDON_NAME .. "\\Media\\"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- A sidebar of pages, like Pocket Goblin's. Each page is a column of cards
-- that fits the window's width and scrolls when the window is shorter. The
-- window can be resized.
local SIDEBAR_WIDTH = 200
local CARD_WIDTH = 500 -- natural width, for the default size
local SCROLLBAR = 14 -- room on the right for the scroll bar
local WIDTH = SIDEBAR_WIDTH + 20 + CARD_WIDTH + 20 + SCROLLBAR
local MIN_WIDTH = SIDEBAR_WIDTH + 20 + 400 + 20 + SCROLLBAR
local MIN_HEIGHT = 360 -- raised to fit the sidebar once its pages are in (CreateWindow)
local NAV_HEIGHT, NAV_SPACING = 44, 4
local SCREEN_MARGIN = 40
local HEADER_HEIGHT = 72

local C = {
    bg = { 0.047, 0.05, 0.058, 0.97 },
    windowBorder = { 0.17, 0.17, 0.19, 1 },
    card = { 0.078, 0.081, 0.092, 1 },
    cardBorder = { 0.16, 0.165, 0.18, 1 },
    control = { 0.11, 0.114, 0.126, 1 },
    controlHover = { 0.15, 0.154, 0.168, 1 },
    controlBorder = { 0.24, 0.245, 0.265, 1 },
    accent = { 0.37, 0.71, 0.56, 1 }, -- the pack's green in the logo
    accentHover = { 0.47, 0.8, 0.65, 1 },
    danger = { 0.78, 0.29, 0.29, 1 },
    dangerHover = { 0.88, 0.38, 0.38, 1 },
    text = { 0.92, 0.92, 0.93, 1 },
    muted = { 0.53, 0.54, 0.58, 1 },
    off = { 0.2, 0.205, 0.225, 1 },
    knobOff = { 0.78, 0.78, 0.82, 1 },
    white = { 1, 1, 1, 1 },
    sidebar = { 0.035, 0.037, 0.043, 1 },
    accentDim = { 0.37, 0.71, 0.56, 0.14 },
    gold = { 0.94, 0.69, 0.24, 1 }, -- the logo's ring: the "new" dots
}

-- The restock panels' colours (Restock.lua, Auction.lua). Their own, since
-- the Panel look settings change them while the panels are open: filled in
-- by ns.UpdatePanelLook, and Fanny Pack's own look until then.
local P = {
    accent = { unpack(C.accent) },
    accentHover = { unpack(C.accentHover) },
    onAccent = { unpack(C.white) }, -- text on a filled button: dark on a light colour
    bg = { unpack(C.bg) },
    border = { unpack(C.windowBorder) },
}

local window
local updaters = {} -- controls and texts refreshed by RefreshWindow

------------------------------------------------------------------------
-- Drawing helpers
------------------------------------------------------------------------

local function SetColor(texture, color)
    texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
end

local function Lerp(a, b, t)
    return a + (b - a) * t
end

-- A rounded rectangle that keeps its corners at any size (texture slicing).
-- file is "rounded" (filled) or "rounded-border" (1px outline).
local function Rounded(parent, layer, color, file)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
    texture:SetAllPoints()
    if texture.SetTextureSliceMargins then
        texture:SetTexture(MEDIA .. (file or "rounded"))
        texture:SetTextureSliceMargins(8, 8, 8, 8)
        texture:SetTextureSliceMode(Enum.UITextureSliceMode and Enum.UITextureSliceMode.Stretched or 0)
        SetColor(texture, color)
    elseif file == "rounded-border" then
        texture:Hide() -- no slicing support: skip outlines rather than draw a blob
    else
        texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    end
    return texture
end

local function Icon(parent, name, size, color, layer)
    local texture = parent:CreateTexture(nil, layer or "ARTWORK")
    texture:SetTexture(MEDIA .. name)
    texture:SetSize(size, size)
    SetColor(texture, color)
    return texture
end

local function Text(parent, size, color, layer)
    local text = parent:CreateFontString(nil, layer or "ARTWORK")
    text:SetFont(FONT, size, "")
    text:SetTextColor(color[1], color[2], color[3], color[4] or 1)
    text:SetShadowColor(0, 0, 0, 0.6)
    text:SetShadowOffset(1, -1)
    text:SetJustifyH("LEFT")
    return text
end

ns.C, ns.SetColor, ns.Rounded, ns.Text = C, SetColor, Rounded, Text
ns.PANEL = P

local function PlayToggleSound(on)
    if SOUNDKIT then
        PlaySound(on and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
    end
end

------------------------------------------------------------------------
-- Controls
------------------------------------------------------------------------

-- Pill-shaped on/off switch whose knob slides across.
local function CreateToggle(parent, get, set)
    local toggle = CreateFrame("Button", nil, parent)
    toggle:SetSize(48, 24)

    local track = toggle:CreateTexture(nil, "ARTWORK")
    track:SetTexture(MEDIA .. "pill")
    track:SetAllPoints()

    local knob = toggle:CreateTexture(nil, "OVERLAY")
    knob:SetTexture(MEDIA .. "circle")
    knob:SetSize(18, 18)

    local pos = get() and 1 or 0
    local hovered = false

    local function paint()
        knob:SetPoint("LEFT", 3 + pos * 24, 0)
        local on = hovered and C.accentHover or C.accent
        local off = hovered and C.controlBorder or C.off
        track:SetVertexColor(Lerp(off[1], on[1], pos), Lerp(off[2], on[2], pos), Lerp(off[3], on[3], pos))
        knob:SetVertexColor(Lerp(C.knobOff[1], 1, pos), Lerp(C.knobOff[2], 1, pos), Lerp(C.knobOff[3], 1, pos))
    end

    local function animate(self, elapsed)
        local target = get() and 1 or 0
        local step = elapsed * 7
        if math.abs(target - pos) <= step then
            pos = target
            self:SetScript("OnUpdate", nil)
        else
            pos = pos + (target > pos and step or -step)
        end
        paint()
    end

    -- Slides to the current value, or jumps there when not animating.
    function toggle:Update(instant)
        if instant then
            if not self:GetScript("OnUpdate") then
                pos = get() and 1 or 0
                paint()
            end
        else
            self:SetScript("OnUpdate", animate)
        end
    end

    toggle:SetScript("OnClick", function(self)
        local value = not get()
        set(value)
        PlayToggleSound(value)
        self:Update()
    end)
    toggle:SetScript("OnEnter", function() hovered = true; paint() end)
    toggle:SetScript("OnLeave", function() hovered = false; paint() end)

    paint()
    updaters[#updaters + 1] = function() toggle:Update(true) end
    return toggle
end
ns.CreateToggle = CreateToggle -- also in the bar's right-click list

-- Scrolling a page with the mouse wheel shouldn't get caught by a slider
-- the pointer happens to pass over: wheel turns on a slider within this
-- long of scrolling the page keep scrolling the page. Stop for a moment,
-- and the wheel moves the slider.
local WHEEL_HANDOFF = 0.5 -- seconds
local lastPageScroll, scrolledPage = 0, nil

local function PageScrolled(page)
    lastPageScroll, scrolledPage = GetTime(), page
end

-- True (after passing the turn on) if the page was just being scrolled.
local function HandWheelToPage(delta)
    if scrolledPage and scrolledPage:IsVisible() and GetTime() - lastPageScroll < WHEEL_HANDOFF then
        scrolledPage:GetScript("OnMouseWheel")(scrolledPage, delta)
        return true
    end
    return false
end

-- Thin track with a coloured fill, a round knob and the value on the right
-- (unless noValue is set).
local function CreateSlider(parent, minValue, maxValue, get, onChange, width, noValue)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width + (noValue and 0 or 40), 24)

    local slider = CreateFrame("Slider", nil, holder)
    slider:SetOrientation("HORIZONTAL")
    slider:SetSize(width, 24)
    slider:SetPoint("LEFT")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider:SetHitRectInsets(0, 0, -4, -4)

    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(C.off[1], C.off[2], C.off[3], 1)
    track:SetHeight(4)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")

    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    fill:SetHeight(4)
    fill:SetPoint("LEFT")

    slider:SetThumbTexture(MEDIA .. "circle")
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(16, 16)
    SetColor(thumb, C.white)

    local label = Text(holder, 15, C.text)
    label:SetPoint("RIGHT")
    label:SetJustifyH("RIGHT")
    label:SetShown(not noValue)

    local initializing = true
    slider:SetScript("OnValueChanged", function(_, newValue)
        local fraction = (newValue - minValue) / (maxValue - minValue)
        fill:SetWidth(math.max(1, 8 + fraction * (slider:GetWidth() - 16)))
        label:SetText(math.floor(newValue + 0.5))
        if not initializing then onChange(newValue) end
    end)
    slider:EnableMouseWheel(true)
    slider:SetScript("OnMouseWheel", function(self, delta)
        if HandWheelToPage(delta) then return end
        self:SetValue(self:GetValue() + delta)
    end)
    slider:SetValue(get())
    initializing = false

    -- Moves the knob to the current value without calling onChange.
    function holder:Update()
        initializing = true
        slider:SetValue(get())
        initializing = false
    end
    updaters[#updaters + 1] = function() holder:Update() end
    return holder
end

-- Rounded button. style: nil (dark outline) or "primary" (filled).
local BUTTON_STYLES = {
    primary = { C.accent, C.accentHover, C.white },
    danger = { C.danger, C.dangerHover, C.white },
    panel = { P.accent, P.accentHover, P.onAccent }, -- the restock panels' main button, in their colour
}

local function CreateButton(parent, label, width, style)
    local filled = BUTTON_STYLES[style]
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 32)

    local bg = Rounded(button, "BACKGROUND", filled and filled[1] or C.control)
    local border = Rounded(button, "BORDER", filled and filled[1] or C.controlBorder, "rounded-border")
    local text = Text(button, 13, filled and filled[3] or C.text)
    text:SetPoint("CENTER")
    text:SetJustifyH("CENTER")
    text:SetText(label)
    if filled then text:SetShadowOffset(0, 0) end
    button.label = text

    local hovered = false
    local function paint()
        if not button:IsEnabled() then
            SetColor(bg, C.control)
            SetColor(border, C.cardBorder)
            text:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        elseif filled then
            SetColor(bg, hovered and filled[2] or filled[1])
            SetColor(border, hovered and filled[2] or filled[1])
            text:SetTextColor(filled[3][1], filled[3][2], filled[3][3])
        else
            SetColor(bg, hovered and C.controlHover or C.control)
            SetColor(border, C.controlBorder)
            text:SetTextColor(C.text[1], C.text[2], C.text[3])
        end
    end
    button:SetScript("OnEnable", paint)
    button:SetScript("OnDisable", paint)
    button:HookScript("OnEnter", function() hovered = true; paint() end)
    button:HookScript("OnLeave", function() hovered = false; paint() end)
    button:SetMotionScriptsWhileDisabled(true)
    paint()
    button.Repaint = paint -- after its style's colours change (the panels' look)
    return button
end

-- A row of buttons, one per choice; the chosen one is filled.
-- choices: { { value = ..., label = ... }, ... }
local function CreateSegmented(parent, choices, get, set, itemWidth)
    itemWidth = itemWidth or 54
    local holder = CreateFrame("Frame", nil, parent)
    local items, x = {}, 0

    function holder:Update()
        local current = get()
        for _, item in ipairs(items) do
            local chosen = item.value == current
            if chosen then
                SetColor(item.bg, item.hovered and C.accentHover or C.accent)
                SetColor(item.border, item.hovered and C.accentHover or C.accent)
                item.text:SetTextColor(C.white[1], C.white[2], C.white[3])
            else
                SetColor(item.bg, item.hovered and C.controlHover or C.control)
                SetColor(item.border, C.controlBorder)
                item.text:SetTextColor(C.text[1], C.text[2], C.text[3])
            end
        end
    end

    for i, choice in ipairs(choices) do
        local item = CreateFrame("Button", nil, holder)
        item:SetSize(itemWidth, 28)
        item:SetPoint("LEFT", x, 0)
        x = x + itemWidth + 4
        item.value = choice.value
        item.bg = Rounded(item, "BACKGROUND", C.control)
        item.border = Rounded(item, "BORDER", C.controlBorder, "rounded-border")
        item.text = Text(item, 12, C.text)
        item.text:SetPoint("CENTER")
        item.text:SetJustifyH("CENTER")
        item.text:SetShadowOffset(0, 0)
        item.text:SetText(choice.label)
        item:SetScript("OnClick", function()
            set(choice.value)
            PlayToggleSound(true)
            holder:Update()
        end)
        item:SetScript("OnEnter", function() item.hovered = true; holder:Update() end)
        item:SetScript("OnLeave", function() item.hovered = false; holder:Update() end)
        items[i] = item
    end
    holder:SetSize(x - 4, 28)
    holder:Update()
    updaters[#updaters + 1] = function() holder:Update() end
    return holder
end

-- Button showing a choice; a click opens the game's menu to pick another.
-- buildMenu(root) adds the menu's entries. Like Pocket Goblin's.
local function CreateDropdown(parent, width, getLabel, buildMenu)
    local dropdown = CreateFrame("Button", nil, parent)
    dropdown:SetSize(width, 28)
    local bg = Rounded(dropdown, "BACKGROUND", C.control)
    Rounded(dropdown, "BORDER", C.controlBorder, "rounded-border")
    local text = Text(dropdown, 13, C.text)
    text:SetPoint("LEFT", 10, 0)
    text:SetPoint("RIGHT", -26, 0)
    text:SetWordWrap(false)
    local chevron = Icon(dropdown, "icon-chevron", 14, C.muted)
    chevron:SetPoint("RIGHT", -8, 0)

    function dropdown:UpdateLabel()
        text:SetText(getLabel())
    end
    dropdown:SetScript("OnClick", function(self)
        if MenuUtil and MenuUtil.CreateContextMenu then
            MenuUtil.CreateContextMenu(self, function(_, root) buildMenu(root) end)
        end
    end)
    dropdown:SetScript("OnEnter", function() SetColor(bg, C.controlHover) end)
    dropdown:SetScript("OnLeave", function() SetColor(bg, C.control) end)
    dropdown:UpdateLabel()
    updaters[#updaters + 1] = function() dropdown:UpdateLabel() end -- follows profile changes
    return dropdown
end

local function CreateTextInput(parent, width, placeholderText)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width, 28)
    box:SetAutoFocus(false)
    box:SetFont(FONT, 13, "")
    box:SetTextColor(C.text[1], C.text[2], C.text[3])
    box:SetTextInsets(10, 10, 0, 0)
    box:SetMaxLetters(32)
    Rounded(box, "BACKGROUND", C.control)
    local border = Rounded(box, "BORDER", C.controlBorder, "rounded-border")
    local placeholder = Text(box, 13, C.muted)
    placeholder:SetPoint("LEFT", 10, 0)
    placeholder:SetText(placeholderText)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEditFocusGained", function() SetColor(border, C.accent) end)
    box:SetScript("OnEditFocusLost", function() SetColor(border, C.controlBorder) end)
    box:SetScript("OnTextChanged", function(self) placeholder:SetShown(self:GetText() == "") end)
    return box
end

-- "1g 25s 50c" style text for an amount of copper.
local function FormatMoneyText(copper)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "g" end
    if silver > 0 then parts[#parts + 1] = silver .. "s" end
    if rest > 0 or #parts == 0 then parts[#parts + 1] = rest .. "c" end
    return table.concat(parts, " ")
end

-- Parses "25s50c", "1g 2s", "75c" or a plain number (copper). Returns nil
-- if the text isn't a valid amount.
local function ParseMoneyText(text)
    text = text:lower():gsub("%s+", "")
    if text:match("^%d+$") then return tonumber(text) end
    local total = 0
    local rest = text:gsub("(%d+)([gsc])", function(amount, unit)
        total = total + tonumber(amount) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        return ""
    end)
    if text == "" or rest ~= "" then return nil end
    return total
end

-- A slider over preset amounts plus a text box for typing any amount, as
-- Pocket Goblin's. The slider tops out at the last preset; typed amounts
-- can go higher.
local function CreateMoneyInput(parent, presets, get, set)
    local function NearestIndex()
        local copper, best = get(), 1
        for i, preset in ipairs(presets) do
            if math.abs(preset - copper) < math.abs(presets[best] - copper) then best = i end
        end
        return best
    end

    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(236, 28)
    local box = CreateTextInput(holder, 96, "")
    box:SetPoint("RIGHT")
    box:SetMaxLetters(16)
    local function Show() box:SetText(FormatMoneyText(get())) end

    local slider = CreateSlider(holder, 1, #presets, NearestIndex, function(index)
        set(presets[math.floor(index + 0.5)])
        Show()
    end, 124, true)
    slider:SetPoint("LEFT")

    box:SetScript("OnEnterPressed", box.ClearFocus) -- which applies it
    box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:HookScript("OnEditFocusLost", function(self)
        self:HighlightText(0, 0)
        local copper = ParseMoneyText(self:GetText())
        if copper and copper ~= get() then
            set(copper)
            slider:Update()
        end
        Show() -- tidy up, or undo invalid input
    end)
    box:SetScript("OnEscapePressed", function(self)
        Show()
        self:ClearFocus()
    end)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Type an amount like 1g50c, then press Enter."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", GameTooltip_Hide)
    updaters[#updaters + 1] = function() if not box:HasFocus() then Show() end end
    Show()
    return holder
end

ns.CreateButton = CreateButton -- also in the tour's bubbles

-- A button that asks "Confirm?" on the first click and acts on the second.
local function CreateConfirmButton(parent, label, width, style, onConfirm)
    local button = CreateButton(parent, label, width, style)
    local armed = false
    local function disarm()
        armed = false
        button.label:SetText(label)
    end
    button:SetScript("OnClick", function()
        if armed then
            disarm()
            onConfirm()
        else
            armed = true
            button.label:SetText(L["Confirm?"])
            C_Timer.After(3, function() if armed then disarm() end end)
        end
    end)
    return button
end

-- Small chevron button for moving a row up (towards the start) or down.
local function CreateArrow(parent, up, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(24, 24)
    local icon = Icon(button, "icon-chevron", 14, C.muted)
    icon:SetPoint("CENTER")
    if up then icon:SetTexCoord(0, 1, 1, 0) end -- the chevron points down; flip it

    local hovered = false
    local function paint()
        if not button:IsEnabled() then
            SetColor(icon, C.off)
        else
            SetColor(icon, hovered and C.text or C.muted)
        end
    end
    button:SetScript("OnEnter", function() hovered = true; paint() end)
    button:SetScript("OnLeave", function() hovered = false; paint() end)
    button:SetScript("OnEnable", paint)
    button:SetScript("OnDisable", paint)
    button:SetScript("OnClick", onClick)
    button:SetMotionScriptsWhileDisabled(true)
    paint()
    return button
end

-- Small rounded label, e.g. the version number.
local function CreateBadge(parent, color, background)
    local badge = CreateFrame("Frame", nil, parent)
    badge:SetHeight(20)
    Rounded(badge, "BACKGROUND", background)
    badge.text = Text(badge, 11, color)
    badge.text:SetPoint("CENTER")
    badge.text:SetShadowOffset(0, 0)
    function badge:SetText(text)
        self.text:SetText(text)
        self:SetWidth(self.text:GetStringWidth() + 18)
    end
    return badge
end

------------------------------------------------------------------------
-- Cards
------------------------------------------------------------------------

-- A rounded card with an uppercase title and an accent bar. Rows are added
-- with AddRow; LayoutCard stacks them and sizes the card.
local function CreateCard(parent, title, width)
    local card = CreateFrame("Frame", nil, parent)
    card:SetWidth(width)
    Rounded(card, "BACKGROUND", C.card)
    Rounded(card, "BORDER", C.cardBorder, "rounded-border")

    local bar = card:CreateTexture(nil, "ARTWORK")
    bar:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    bar:SetSize(3, 14)
    bar:SetPoint("TOPLEFT", 20, -22)

    local label = Text(card, 13, C.text)
    label:SetPoint("LEFT", bar, "RIGHT", 10, 0)
    label:SetText(title:upper())
    card.title = label -- a custom button's card follows its name

    card.rows = {}
    return card
end

-- A row with a title, a description and a control on the right, or under
-- the text when stacked. makeControl(card) creates the control. Returns the
-- description text, so callers can change it.
local function AddRow(card, title, description, makeControl, stacked)
    local control = makeControl and makeControl(card)
    local titleText = Text(card, 14, C.text)
    titleText:SetText(title)
    local descText = Text(card, 12, C.muted)
    descText:SetText(description)
    descText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 0, -4)
    card.rows[#card.rows + 1] = { title = titleText, desc = descText, control = control, stacked = stacked }
    return descText
end

-- What's new on a setting: a gold dot after the title of the row just
-- added, or of the card for a card that is one setting (NewsCardDot),
-- shown while a point on the What's new card names its key (point.setting
-- in News.lua), so until "Got it". As Pocket Goblin's.
local newsDots = {} -- { dot, key, card, row (nil for a card dot) }
local function NewsDot(card, key)
    local row = card.rows[#card.rows]
    row.newsDot = Icon(card, "circle", 7, C.gold)
    row.newsDot:Hide()
    newsDots[#newsDots + 1] = { row.newsDot, key, card, row }
end

local function NewsCardDot(card, key)
    local dot = Icon(card, "circle", 7, C.gold)
    dot:SetPoint("LEFT", card.title, "RIGHT", 6, 0)
    dot:Hide()
    newsDots[#newsDots + 1] = { dot, key, card }
end

local function UpdateNewsDots()
    local keys = {}
    for _, entry in ipairs(ns.UnseenNews()) do
        for _, point in ipairs(entry.points) do
            if point.setting then keys[point.setting] = true end
        end
    end
    for _, item in ipairs(newsDots) do item[1]:SetShown(keys[item[2]] or false) end
end

-- startY: where the first row goes, for cards with other content on top.
local function LayoutCard(card, startY)
    local y = startY or -56
    for _, row in ipairs(card.rows) do
        local control = row.control
        local beside = control and not row.stacked
        local textWidth = card:GetWidth() - 40 - (beside and control:GetWidth() + 24 or 0)
        row.title:SetWidth(textWidth)
        row.desc:SetWidth(textWidth)
        local textHeight = row.title:GetStringHeight() + 4 + row.desc:GetStringHeight()
        local rowHeight
        row.title:ClearAllPoints()
        if row.newsDot then
            -- Right after the title's text, level with its first line.
            local _, fontHeight = row.title:GetFont()
            row.newsDot:ClearAllPoints()
            row.newsDot:SetPoint("LEFT", row.title, "TOPLEFT",
                math.min(row.title:GetStringWidth(), textWidth) + 6, -(fontHeight or 14) / 2 - 1)
        end
        if row.stacked then
            rowHeight = textHeight + 10 + control:GetHeight()
            row.title:SetPoint("TOPLEFT", 20, y)
            control:ClearAllPoints()
            control:SetPoint("TOPLEFT", 20, y - textHeight - 10)
        else
            rowHeight = math.max(textHeight, control and control:GetHeight() or 0)
            row.title:SetPoint("TOPLEFT", 20, y - (rowHeight - textHeight) / 2)
            if control then
                control:ClearAllPoints()
                control:SetPoint("RIGHT", card, "TOPRIGHT", -20, y - rowHeight / 2)
            end
        end
        y = y - rowHeight - 20
    end
    card:SetHeight(-y)
end

------------------------------------------------------------------------
-- Content
------------------------------------------------------------------------

local function CreateBarCard(parent)
    local card = CreateCard(parent, L["The bar"], CARD_WIDTH)
    AddRow(card, L["Lock the bar"],
        L["Unlock it to drag the bar anywhere. Right-click the bar to lock it again."],
        function(p)
            return CreateToggle(p, function() return ns.account.locked end, ns.SetLocked)
        end)
    AddRow(card, L["Grow toward"], L["The way the bar runs from its first button."],
        function(p)
            return CreateSegmented(p, {
                { value = "RIGHT", label = L["Right"] },
                { value = "LEFT", label = L["Left"] },
                { value = "DOWN", label = L["Down"] },
                { value = "UP", label = L["Up"] },
            }, function() return ns.db.direction end, ns.SetDirection)
        end)
    AddRow(card, L["Buttons per row"],
        L["The bar starts a new row after this many buttons. For a bar growing up or down, it's per column."],
        function(p)
            return CreateSlider(p, 1, 24, function() return ns.db.perRow end, ns.SetPerRow, 140)
        end)
    NewsDot(card, "perRow")
    AddRow(card, L["New rows"], L["Where the bar's next rows go."],
        function(p)
            -- Above or below for a bar growing sideways, left or right otherwise.
            local holder = CreateFrame("Frame", nil, p)
            local get = ns.RowsToward
            local sideways = CreateSegmented(holder, {
                { value = "UP", label = L["Above"] },
                { value = "DOWN", label = L["Below"] },
            }, get, ns.SetRowsToward, 76)
            local upright = CreateSegmented(holder, {
                { value = "LEFT", label = L["Left"] },
                { value = "RIGHT", label = L["Right"] },
            }, get, ns.SetRowsToward, 76)
            sideways:SetPoint("RIGHT")
            upright:SetPoint("RIGHT")
            holder:SetSize(sideways:GetWidth(), sideways:GetHeight())
            local function update()
                local horizontal = ns.db.direction == "LEFT" or ns.db.direction == "RIGHT"
                sideways:SetShown(horizontal)
                upright:SetShown(not horizontal)
            end
            update()
            updaters[#updaters + 1] = update
            return holder
        end)
    AddRow(card, L["Attach to player frame"],
        L["The bar moves along when you move the player frame, in Edit Mode or EllesmereUI's unlock mode. Turn this off to pin it to the screen."],
        function(p)
            return CreateToggle(p, function() return ns.db.attached end, ns.SetAttached)
        end)
    AddRow(card, L["Position"], L["Put the bar back above your player frame."],
        function(p)
            local button = CreateButton(p, L["Reset"], 110)
            button:SetScript("OnClick", ns.ResetPosition)
            return button
        end)
    -- X and Y, typed in: where the first button is, from the player frame
    -- while attached, otherwise from the middle of the screen.
    local exactDesc = AddRow(card, L["Exact position"], "", function(p)
        local holder = CreateFrame("Frame", nil, p)
        holder:SetSize(2 * (18 + 64) + 12, 28)
        local function Field(label, index, x)
            local text = Text(holder, 13, C.muted)
            text:SetPoint("LEFT", x, 0)
            text:SetText(label)
            local box = CreateTextInput(holder, 64, "")
            box:SetPoint("LEFT", x + 18, 0)
            box:SetJustifyH("CENTER")
            box:SetTextInsets(4, 4, 0, 0)
            local function Show()
                local values = { ns.GetPosition() }
                box:SetText(values[index] and tostring(values[index]) or "")
            end
            local function Apply(self)
                local value = tonumber((self:GetText():gsub(",", ".")))
                local x, y = ns.GetPosition()
                if value and x then
                    if index == 1 then x = value else y = value end
                    ns.SetPosition(x, y)
                end
                Show() -- the value it ended up at, or the old one
            end
            box:SetScript("OnEnterPressed", function(self)
                Apply(self)
                self:ClearFocus()
            end)
            box:HookScript("OnEditFocusLost", function(self) Apply(self) end)
            box:SetScript("OnEscapePressed", function(self)
                Show()
                self:ClearFocus()
            end)
            box:SetScript("OnTabPressed", function(self) self:ClearFocus() end)
            updaters[#updaters + 1] = function() if not box:HasFocus() then Show() end end
            Show()
        end
        Field("X", 1, 0)
        Field("Y", 2, 18 + 64 + 12)
        return holder
    end)
    local function DescribeExact()
        local _, _, from = ns.GetPosition()
        exactDesc:SetText(from == "player"
            and L["The first button's corner, from the player frame's top left. Type a number and press Enter."]
            or L["The first button's corner, from the middle of the screen (Y up). Type a number and press Enter."])
    end
    updaters[#updaters + 1] = DescribeExact
    DescribeExact()
    AddRow(card, L["Minimap button"],
        L["Show a Fanny Pack button on the minimap. Click it to open this window, drag it to move it."],
        function(p)
            return CreateToggle(p, function() return ns.account.minimapButton end, ns.SetMinimapButton)
        end)
    AddRow(card, L["Tour"], L["A short tour of the bar, as on your first login."],
        function(p)
            local button = CreateButton(p, L["Show the tour"], 110)
            button:SetScript("OnClick", function()
                window:Hide() -- the tour points at the bar
                ns.StartTour()
            end)
            return button
        end)
    NewsDot(card, "tour")
    AddRow(card, L["Tell me about new features"],
        L["After an update with new features, one line in chat says what's new. This window shows it either way."],
        function(p)
            return CreateToggle(p, function() return ns.account.newsChat ~= false end, ns.SetNewsChat)
        end)
    LayoutCard(card)
    return card
end

-- Dragging rows to sort them (the Buttons page, and a custom button's
-- items). A row is picked up as soon as the mouse button goes down and
-- dropped when it comes up, not when the game decides a drag has begun
-- (after the mouse has moved a few pixels): that way the row moves at once
-- and stays under the pointer where it was grabbed.
-- startDrag(row) and stopDrag(row) are the list's own.
local function MakeRowDraggable(row, startDrag, stopDrag, onMouseUp)
    row:SetScript("OnMouseDown", function(self, button)
        -- An item on the cursor is being dropped here, not a row picked up.
        if button == "LeftButton" and not GetCursorInfo() then startDrag(self) end
    end)
    row:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then stopDrag(self) end
        if onMouseUp then onMouseUp(self, button) end
    end)
    row:SetScript("OnHide", stopDrag) -- the window closed mid-drag
end

-- The buttons in bar order, each with its icon, name, arrows to move it
-- and an on/off switch.
local function CreateButtonsCard(parent)
    local card = CreateCard(parent, L["Buttons"], CARD_WIDTH)
    local rowWidth = CARD_WIDTH - 40

    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["The top one is the bar's first button: drag a row to move its button. Right-click a button on the bar to pick which item it uses and when its count turns red."])
    local top -- where the list starts, under the intro; set by Relayout

    -- Beside the intro: binding keys by hovering the buttons on the bar.
    local KEYS_WIDTH = 110
    local keys = CreateButton(card, L["Bind keys"], KEYS_WIDTH)
    keys:SetPoint("TOPRIGHT", -20, -48)
    keys:SetScript("OnClick", function()
        window:Hide() -- you hover the bar's buttons
        ns.StartKeyBinding()
    end)
    keys:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Hotkeys"], 1, 1, 1)
        GameTooltip:AddLine(L["Hover a button on the bar and press a key to bind it. Also /fannypack bind."],
            0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    keys:HookScript("OnLeave", GameTooltip_Hide)

    -- Headings over the two columns of switches, far enough apart for
    -- "Out of combat" to fit over its switch.
    local COLUMN_GAP = 30
    local shownHeading = Text(card, 10, C.muted)
    shownHeading:SetJustifyH("CENTER")
    shownHeading:SetText(L["Out of combat"])
    local combatHeading = Text(card, 10, C.muted)
    combatHeading:SetJustifyH("CENTER")
    combatHeading:SetText(L["In combat"])

    -- Only the buttons this character gets (poisons are for rogues). Filled
    -- in by Sync, as custom buttons come and go.
    local rows, shown = {}, {}

    local ROW_HEIGHT, ROW_STEP = 28, 32
    local dragged, dropAt -- the row being dragged, and the place it would land (1 = first)

    -- The rows in bar order. While a row is dragged it's left out, and the
    -- others leave a gap where it would land.
    local function Layout()
        local i = 0
        for _, key in ipairs(ns.Order()) do
            local row = rows[key]
            if row and row ~= dragged then
                i = i + 1
                if dragged and i == dropAt then i = i + 1 end -- the gap
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 20, top - (i - 1) * ROW_STEP)
                row.up:SetEnabled(i > 1)
                row.down:SetEnabled(i < #shown)
            end
        end
    end

    -- Dragging a row: it follows the mouse up and down, and the page scrolls
    -- near its top and bottom edges.
    local function CursorY()
        local _, y = GetCursorPosition()
        return y / card:GetEffectiveScale()
    end

    local StopDrag

    local function DragUpdate(row, elapsed)
        -- Let go somewhere the row didn't hear about it.
        if not IsMouseButtonDown("LeftButton") then
            StopDrag(row)
            return
        end
        local scroll = card:GetParent():GetParent()
        local y = CursorY()
        if scroll and scroll.GetVerticalScrollRange then
            local range, current = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
            local step = 600 * elapsed
            if y > scroll:GetTop() - 30 and current > 0 then
                scroll:SetVerticalScroll(math.max(0, current - step))
            elseif y < scroll:GetBottom() + 30 and current < range then
                scroll:SetVerticalScroll(math.min(range, current + step))
            end
            if scroll.UpdateScrollBar then scroll.UpdateScrollBar() end
        end
        -- The row's top, relative to the card, kept within the list.
        local rowTop = y - card:GetTop() + row.grabOffset
        rowTop = math.max(top - (#shown - 1) * ROW_STEP, math.min(top, rowTop))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 20, rowTop)
        local at = math.floor((top - rowTop) / ROW_STEP + 0.5) + 1
        if at ~= dropAt then
            dropAt = at
            Layout()
        end
    end

    local function StartDrag(row)
        if not top or dragged then return end
        -- Where it is now: letting go there moves nothing.
        row.startAt = nil
        local i = 0
        for _, key in ipairs(ns.Order()) do
            if rows[key] then
                i = i + 1
                if rows[key] == row then row.startAt = i end
            end
        end
        dragged, dropAt = row, row.startAt
        row.grabOffset = row:GetTop() - CursorY()
        row:SetFrameLevel(card:GetFrameLevel() + 20)
        SetColor(row.bg, C.controlHover)
        row:SetScript("OnUpdate", DragUpdate)
    end

    function StopDrag(row)
        if dragged ~= row then return end
        row:SetScript("OnUpdate", nil)
        row:SetFrameLevel(card:GetFrameLevel() + 1)
        SetColor(row.bg, C.control)
        if not dropAt or dropAt == row.startAt then -- let go where it was
            dragged, dropAt = nil, nil
            Layout()
            return
        end
        -- Land before the row now at dropAt (counting without this one).
        local before, i = nil, 0
        for _, key in ipairs(ns.Order()) do
            if rows[key] and rows[key] ~= row then
                i = i + 1
                if i == dropAt then
                    before = key
                    break
                end
            end
        end
        dragged, dropAt = nil, nil
        ns.MoveButtonTo(row.key, before)
        Layout()
    end

    local function Move(key, delta)
        ns.MoveButton(key, delta)
        Layout()
    end

    local function MakeRow(kind)
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(rowWidth, ROW_HEIGHT)
        row.key = kind.key
        row.bg = Rounded(row, "BACKGROUND", C.control)
        row:EnableMouse(true)
        MakeRowDraggable(row, StartDrag, StopDrag)

        -- A grip of six dots on the left: the row can be dragged.
        for dot = 0, 5 do
            local texture = row:CreateTexture(nil, "ARTWORK")
            texture:SetSize(2, 2)
            texture:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 0.8)
            texture:SetPoint("LEFT", 7 + (dot % 2) * 4, 4 - math.floor(dot / 2) * 4)
        end

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 22)
        icon:SetPoint("LEFT", 24, 0) -- clear of the grip
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = icon

        local toggle = CreateToggle(row, function() return ns.db.buttons[kind.key] end, function(value)
            ns.SetButtonShown(kind.key, value)
        end)
        toggle:SetPoint("RIGHT", -8, 0)
        local combat = CreateToggle(row, function() return ns.ShowsInCombat(kind.key) end, function(value)
            ns.SetShowsInCombat(kind.key, value)
        end)
        combat:SetPoint("RIGHT", toggle, "LEFT", -COLUMN_GAP, 0)
        row.down = CreateArrow(row, false, function() Move(kind.key, 1) end)
        row.down:SetPoint("RIGHT", combat, "LEFT", -10, 0)
        row.up = CreateArrow(row, true, function() Move(kind.key, -1) end)
        row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)

        local name = Text(row, 14, C.text)
        name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
        name:SetPoint("RIGHT", row.up, "LEFT", -6, 0)
        name:SetWordWrap(false)
        row.name = name

        rows[kind.key] = row
        return row
    end

    -- The rows follow the buttons: custom buttons are made, renamed and
    -- deleted while the window is open.
    local function Sync()
        wipe(shown)
        for _, kind in ipairs(ns.KINDS) do
            if ns.IsAvailable(kind.key) then
                shown[#shown + 1] = kind
                local row = rows[kind.key] or MakeRow(kind)
                row.icon:SetTexture(ns.KindIcon(kind))
                row.name:SetText(kind.name)
                row:Show()
            end
        end
        for key, row in pairs(rows) do
            if not ns.KIND_BY_KEY[key] then
                row:Hide()
                rows[key] = nil
            end
        end
    end
    updaters[#updaters + 1] = Sync
    updaters[#updaters + 1] = Layout

    -- Fits the card to a width; the intro's height decides where the list starts.
    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40 - KEYS_WIDTH - 16)
        local headings = math.min(-52 - intro:GetStringHeight(), -48 - keys:GetHeight()) - 14
        -- Centred over the switches: the right one ends 8 inside the row, which ends 20 inside the card.
        shownHeading:ClearAllPoints()
        shownHeading:SetPoint("TOP", self, "TOPRIGHT", -20 - 8 - 24, headings)
        combatHeading:ClearAllPoints()
        combatHeading:SetPoint("TOP", self, "TOPRIGHT", -20 - 8 - 48 - COLUMN_GAP - 24, headings)
        top = headings - shownHeading:GetStringHeight() - 6
        Sync()
        for _, row in pairs(rows) do row:SetWidth(width - 40) end
        Layout()
        self:SetHeight(-top + #shown * ROW_STEP - (ROW_STEP - ROW_HEIGHT) + 20)
    end
    card:Relayout(CARD_WIDTH)
    return card
end

-- Macros for your own action bars (Macros.lua): one row per macro you
-- keep, which you drag onto a bar, and a menu to add one.
local function CreateMacrosCard(parent)
    local card = CreateCard(parent, L["Macros"], CARD_WIDTH)
    NewsCardDot(card, "macros")
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Fanny Pack keeps a macro for each button you add here, always using the item that button would use. Drag a macro onto any action bar. They're this character's macros."])

    local add = CreateDropdown(card, 170, function() return L["Add a macro"] end, function(root)
        for _, kind in ipairs(ns.KINDS) do
            if ns.IsAvailable(kind.key) and not kind.flyout and not ns.charDB.macros[kind.key] then
                root:CreateButton(kind.name, function() ns.SetMacro(kind.key, true) end)
            end
        end
    end)

    local rows, shown = {}, 0
    local function Row(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Button", nil, card)
        row:SetHeight(28)
        row.bg = Rounded(row, "BACKGROUND", C.control)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("LEFT", 8, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = Text(row, 13, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.remove = CreateFrame("Button", nil, row)
        row.remove:SetSize(24, 24)
        row.remove:SetPoint("RIGHT", -4, 0)
        local x = Icon(row.remove, "icon-close", 10, C.muted)
        x:SetPoint("CENTER")
        row.remove:SetScript("OnEnter", function(self)
            SetColor(x, C.text)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Remove the macro"], 1, 1, 1)
            GameTooltip:Show()
        end)
        row.remove:SetScript("OnLeave", function() SetColor(x, C.muted); GameTooltip:Hide() end)
        row.remove:SetScript("OnClick", function() ns.SetMacro(row.key, false) end)
        row.hint = Text(row, 12, C.muted)
        row.hint:SetPoint("RIGHT", row.remove, "LEFT", -8, 0)
        row.hint:SetText(L["drag to a bar"])
        row.name:SetPoint("RIGHT", row.hint, "LEFT", -8, 0)
        row.name:SetWordWrap(false)
        -- Dragging (or clicking) the row puts the macro on the cursor.
        row:RegisterForDrag("LeftButton")
        row:SetScript("OnDragStart", function(self) ns.PickupMacro(self.key) end)
        row:SetScript("OnClick", function(self) ns.PickupMacro(self.key) end)
        row:SetScript("OnEnter", function(self) SetColor(self.bg, C.controlHover) end)
        row:SetScript("OnLeave", function(self) SetColor(self.bg, C.control) end)
        rows[i] = row
        return row
    end

    local function Fill()
        shown = 0
        for _, kind in ipairs(ns.KINDS) do
            if ns.charDB.macros[kind.key] then
                shown = shown + 1
                local row = Row(shown)
                row.key = kind.key
                local entry = ns.ItemFor(kind.key)
                row.icon:SetTexture(entry and entry.icon or ns.KindIcon(kind))
                row.name:SetText(ns.MacroName(kind.key) .. "  |cff8a8b93" .. (entry and entry.name or L["none in your bags"]) .. "|r")
                row:Show()
            end
        end
        for i = shown + 1, #rows do rows[i]:Hide() end
    end
    updaters[#updaters + 1] = Fill

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local y = -52 - intro:GetStringHeight() - 14
        for i = 1, shown do
            rows[i]:SetWidth(width - 40)
            rows[i]:ClearAllPoints()
            rows[i]:SetPoint("TOPLEFT", 20, y)
            y = y - 32
        end
        add:ClearAllPoints()
        add:SetPoint("TOPLEFT", 20, y - (shown > 0 and 6 or 0))
        self:SetHeight(-y + (shown > 0 and 6 or 0) + 28 + 20)
    end
    Fill()
    card:Relayout(CARD_WIDTH)
    return card
end

-- How items are used: on a target or you, and which stone or oil first.
local function CreateUsingItemsCard(parent)
    local card = CreateCard(parent, L["Using items"], CARD_WIDTH)
    AddRow(card, L["Use on your target"],
        L["Bandages, cures and scrolls go on a friendly target. With no target, or an enemy targeted, they go on you."],
        function(p)
            return CreateToggle(p, function() return ns.db.useOnTarget end, ns.SetUseOnTarget)
        end)
    if select(2, UnitClass("player")) == "HUNTER" then
        AddRow(card, L["Pet shares your food"],
            L["Your pet eats the same food as you when it likes it, so you only carry one kind. Never uses buff food."],
            function(p)
                return CreateToggle(p, function() return ns.db.petSharesFood end, ns.SetPetSharesFood)
            end)
        NewsDot(card, "petSharesFood")
    end
    -- Mages also have imbue scrolls, which replace an oil like any stone.
    local mage = select(2, UnitClass("player")) == "MAGE"
    local weaponText = L["What the button uses first when you carry more than one kind. Stones always go on a weapon they fit: sharpening stones on blades, weightstones on maces and staves. Shift-click puts one on your off-hand."]
    if mage then
        weaponText = weaponText .. " " .. L["Imbue scrolls only go on the weapon they're for: a staff, dagger or sword."]
    end
    AddRow(card, L["Weapon stone or oil"], weaponText,
        function(p)
            local choices = {
                { value = "stone", label = L["Stones"] },
                { value = "wizard", label = L["Wizard oil"] },
                { value = "mana", label = L["Mana oil"] },
            }
            if mage then choices[#choices + 1] = { value = "imbue", label = L["Imbues"] } end
            return CreateSegmented(p, choices, ns.WeaponPreference, ns.SetWeaponPreference, 90)
        end, true)
    NewsDot(card, "weaponPreference")
    LayoutCard(card)
    return card
end

-- When a button is on the bar and when it isn't, under the button list.
local function CreateShowingCard(parent)
    local card = CreateCard(parent, L["When buttons show"], CARD_WIDTH)
    AddRow(card, L["Hide empty buttons"], L["Hide buttons for things you don't carry, instead of fading them."],
        function(p)
            return CreateToggle(p, function() return ns.db.hideEmpty end, ns.SetHideEmpty)
        end)
    NewsDot(card, "hideEmpty")
    AddRow(card, L["Camp gear only where you can camp"],
        L["Hide the Camp gear button in cities and inns. In dungeons and raids it only shows your sleeping bag."],
        function(p)
            return CreateToggle(p, function() return ns.db.campOutdoorsOnly end, ns.SetCampOutdoorsOnly)
        end)
    NewsDot(card, "campOutdoorsOnly")
    AddRow(card, L["Tell me why in tooltips"],
        L["When you carry an item but its button isn't on the bar, a line in the item's tooltip says why, like \"on the bar while you're bleeding\"."],
        function(p)
            return CreateToggle(p, function() return ns.db.itemTooltips end,
                function(value) ns.db.itemTooltips = value and true or false end)
        end)
    NewsDot(card, "itemTooltips")
    LayoutCard(card)
    return card
end

-- How the buttons look.
local function CreateLookCard(parent)
    local card = CreateCard(parent, L["Bar look"], CARD_WIDTH)
    local shape, border
    local shapeDesc = AddRow(card, L["Shape"], L["The shape of the buttons."],
        function(p)
            shape = CreateSegmented(p, {
                { value = "square", label = L["Square"] },
                { value = "rounded", label = L["Rounded"] },
                { value = "round", label = L["Round"] },
            }, function() return ns.db.shape end, ns.SetShape, 76)
            return shape
        end)
    local borderDesc = AddRow(card, L["Border"], L["A thin line around each button."],
        function(p)
            border = CreateSegmented(p, {
                { value = "none", label = L["None"] },
                { value = "silver", label = L["Silver"] },
                { value = "gold", label = L["Gold"] },
            }, function() return ns.db.border end, ns.SetBorder, 76)
            return border
        end)
    -- With a Masque skin on (Skin.lua), the skin decides both. They're
    -- kept, dimmed, for when it's off.
    local function FollowMasque()
        local masque = ns.MasqueActive and ns.MasqueActive()
        shapeDesc:SetText(masque and L["Your Masque skin shapes the buttons: pick one for Fanny Pack in Masque's options (/msq)."]
            or L["The shape of the buttons."])
        borderDesc:SetText(masque and L["Set by your Masque skin."] or L["A thin line around each button."])
        shape:SetAlpha(masque and 0.4 or 1)
        border:SetAlpha(masque and 0.4 or 1)
    end
    FollowMasque()
    updaters[#updaters + 1] = FollowMasque
    AddRow(card, L["Button size"], L["How big the buttons are."],
        function(p)
            return CreateSlider(p, 24, 56, function() return ns.db.buttonSize end, ns.SetButtonSize, 140)
        end)
    AddRow(card, L["Spacing"], L["The gap between the buttons."],
        function(p)
            return CreateSlider(p, 0, 16, function() return ns.db.spacing end, ns.SetSpacing, 140)
        end)
    AddRow(card, L["Fade out of combat"],
        L["The bar fades away outside combat and comes back when you hover over it or a fight starts."],
        function(p)
            return CreateToggle(p, function() return ns.db.fadeOutOfCombat end, ns.SetFadeOutOfCombat)
        end)
    LayoutCard(card)
    return card
end

-- A square of colour; a click opens the game's colour picker on it. get()
-- returns r, g, b; set(r, g, b) runs as the colour changes in the picker,
-- and with the old colour again on Cancel.
local function CreateSwatch(parent, get, set)
    local swatch = CreateFrame("Button", nil, parent)
    swatch:SetSize(28, 28)
    local bg = Rounded(swatch, "BACKGROUND", C.control)
    Rounded(swatch, "BORDER", C.controlBorder, "rounded-border")
    local color = swatch:CreateTexture(nil, "ARTWORK")
    color:SetPoint("TOPLEFT", 6, -6)
    color:SetPoint("BOTTOMRIGHT", -6, 6)
    color:SetColorTexture(1, 1, 1, 1)

    function swatch:Update()
        local r, g, b = get()
        color:SetVertexColor(r, g, b)
    end
    swatch:SetScript("OnClick", function(self)
        local r, g, b = get()
        ColorPickerFrame:SetupColorPickerAndShow({
            r = r, g = g, b = b,
            swatchFunc = function()
                set(ColorPickerFrame:GetColorRGB())
                self:Update()
            end,
            cancelFunc = function(previous)
                set(previous.r, previous.g, previous.b)
                self:Update()
            end,
        })
    end)
    swatch:SetScript("OnEnter", function(self)
        SetColor(bg, C.controlHover)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Pick a color"], 1, 1, 1)
        GameTooltip:Show()
    end)
    swatch:SetScript("OnLeave", function()
        SetColor(bg, C.control)
        GameTooltip_Hide()
    end)
    swatch:Update()
    updaters[#updaters + 1] = function() swatch:Update() end
    return swatch
end

-- Choices for one of the panels' colours, with a swatch for the custom one
-- after them. key: the profile setting with the choice; colorKey: the one
-- with the custom colour ({ r, g, b }, unset until picked); fallback: the
-- colour the swatch starts from until then. Picking a colour chooses Custom.
local function CreateColorChoice(parent, choices, key, colorKey, fallback)
    local holder = CreateFrame("Frame", nil, parent)
    local segmented
    local swatch = CreateSwatch(holder,
        function()
            local custom = ns.db[colorKey]
            if custom then return custom.r, custom.g, custom.b end
            return fallback[1], fallback[2], fallback[3]
        end,
        function(r, g, b)
            ns.db[colorKey] = { r = r, g = g, b = b }
            ns.SetPanelLook(key, "custom")
            segmented:Update()
        end)
    segmented = CreateSegmented(holder, choices, function() return ns.db[key] end,
        function(value)
            ns.SetPanelLook(key, value)
            -- Custom with no colour picked yet: pick one now.
            if value == "custom" and not ns.db[colorKey] then swatch:Click() end
        end, 84)
    segmented:SetPoint("LEFT")
    swatch:SetPoint("LEFT", segmented, "RIGHT", 10, 0)
    holder:SetSize(segmented:GetWidth() + 10 + swatch:GetWidth(), 28)
    return holder
end

-- How the restock panels beside the vendor and the auction house look, with
-- a live copy of one (ns.CreatePanelPreview, Restock.lua). Part of the
-- profile, like the bar's look.
local function CreatePanelLookCard(parent)
    local card = CreateCard(parent, L["Panel look"], CARD_WIDTH)
    NewsCardDot(card, "panelLook")
    local preview = ns.CreatePanelPreview(card)
    preview:SetPoint("TOPRIGHT", -20, -16)
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -48)
    intro:SetText(L["The restock panels beside the vendor and the auction house."])

    local mainChoices = {
        { value = "fannypack", label = L["Fanny Pack"] },
        { value = "class", label = L["Class"] },
    }
    local ellesmere = EllesmereUI and EllesmereUI.GetAccentColor
    if ellesmere then mainChoices[#mainChoices + 1] = { value = "ellesmere", label = "EllesmereUI" } end
    mainChoices[#mainChoices + 1] = { value = "custom", label = L["Custom"] }
    AddRow(card, L["Main color"], ellesmere
        and L["The line under the title, the ticks and the main button. EllesmereUI: the accent color you picked there."]
        or L["The line under the title, the ticks and the main button."],
        function(p) return CreateColorChoice(p, mainChoices, "panelColor", "panelCustomColor", C.accent) end, true)
    AddRow(card, L["Background"], L["Behind the panel's list."],
        function(p)
            return CreateColorChoice(p, {
                { value = "dark", label = L["Dark"] },
                { value = "black", label = L["Black"] },
                { value = "custom", label = L["Custom"] },
            }, "panelBackground", "panelBackgroundColor", C.bg)
        end, true)
    AddRow(card, L["Background opacity"], L["How solid the background is, in percent. At 0 only the panel's border and list show."],
        function(p)
            return CreateSlider(p, 0, 100, function() return ns.db.panelOpacity end,
                function(value) ns.SetPanelLook("panelOpacity", math.floor(value + 0.5)) end, 140)
        end)
    AddRow(card, L["Corners"], L["Square like the game's windows, or rounded like these options."],
        function(p)
            return CreateSegmented(p, {
                { value = "square", label = L["Square"] },
                { value = "rounded", label = L["Rounded"] },
            }, function() return ns.db.panelCorners end, function(value) ns.SetPanelLook("panelCorners", value) end, 76)
        end)
    AddRow(card, L["Size"], L["How big the panels are, text and all, in percent. The copy above stays as it is."],
        function(p)
            return CreateSlider(p, 50, 150, function() return ns.db.panelScale end,
                function(value) ns.SetPanelLook("panelScale", math.floor(value + 0.5)) end, 140)
        end)

    -- The rows start under the preview, which sits beside the title and the intro.
    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40 - preview:GetWidth() - 20)
        LayoutCard(self, math.min(-48 - intro:GetStringHeight() - 20, -16 - preview:GetHeight() - 20))
    end
    card:Relayout(CARD_WIDTH)
    return card
end

-- The items hidden from the buttons (ns.SetHidden), each with the button it
-- would go on and a Show button. Rows are reused as the list changes.
local function CreateHiddenCard(parent)
    local card = CreateCard(parent, L["Hidden items"], CARD_WIDTH)
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Items no button uses. Hide one with the x next to it in a button's right-click list, and show it again here or under Hidden in that list."])
    local empty = Text(card, 13, C.muted)
    empty:SetText(L["Nothing hidden."])

    local rows, shown = {}, 0
    local function GetHiddenRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, card)
        row:SetHeight(32)
        Rounded(row, "BACKGROUND", C.control)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetPoint("LEFT", 8, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.show = CreateButton(row, L["Show"], 70)
        row.show:SetHeight(24)
        row.show:SetPoint("RIGHT", -4, 0)
        row.show:SetScript("OnClick", function() ns.SetHidden(row.itemID, false) end)
        row.button = Text(row, 12, C.muted)
        row.button:SetPoint("RIGHT", row.show, "LEFT", -10, 0)
        row.button:SetJustifyH("RIGHT")
        row.name = Text(row, 14, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", row.button, "LEFT", -8, 0)
        row.name:SetWordWrap(false)
        rows[i] = row
        return row
    end

    local function Fill()
        local items = {}
        for itemID in pairs(ns.db.hidden) do
            local name, _, quality = C_Item.GetItemInfo(itemID)
            if not name then C_Item.RequestLoadItemDataByID(itemID) end -- named on the next refresh
            local key = ns.KindOf(itemID)
            items[#items + 1] = { itemID = itemID, name = name or ("#" .. itemID), quality = quality,
                button = key and ns.KIND_BY_KEY[key] and ns.KIND_BY_KEY[key].name or "" }
        end
        table.sort(items, function(a, b) return a.name < b.name end)
        for i, item in ipairs(items) do
            local row = GetHiddenRow(i)
            row.itemID = item.itemID
            row.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(item.itemID)))
            local color = item.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
            row.name:SetText(color and color.hex and (color.hex .. item.name .. "|r") or item.name)
            row.button:SetText(item.button)
            row:Show()
        end
        for i = #items + 1, #rows do rows[i]:Hide() end
        shown = #items
        empty:SetShown(shown == 0)
    end
    updaters[#updaters + 1] = Fill

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local top = -52 - intro:GetStringHeight() - 14
        empty:ClearAllPoints()
        empty:SetPoint("TOPLEFT", 20, top)
        for i = 1, shown do
            rows[i]:SetWidth(width - 40)
            rows[i]:ClearAllPoints()
            rows[i]:SetPoint("TOPLEFT", 20, top - (i - 1) * 36)
        end
        local listHeight = shown > 0 and shown * 36 - 4 or empty:GetStringHeight()
        self:SetHeight(-top + listHeight + 20)
    end
    Fill()
    card:Relayout(CARD_WIDTH)
    return card
end

-- How the reminder glow looks, with a live preview: a gold sample
-- (missing) and a silver one (running out).
local function CreateGlowLookCard(parent)
    local card = CreateCard(parent, L["Glow look"], CARD_WIDTH)
    NewsCardDot(card, "glowLook")
    local preview = ns.CreateGlowPreview(card)
    preview:SetPoint("TOPRIGHT", -20, -14)
    updaters[#updaters + 1] = function() preview:Refresh() end

    AddRow(card, L["Style"],
        L["Soft: a halo around the button. Border: a frame tight around it, easy to see on any ground. Sparkle: the action bars' proc glow."],
        function(p)
            return CreateSegmented(p, {
                { value = "soft", label = L["Soft"] },
                { value = "border", label = L["Border"] },
                { value = "both", label = L["Both"] },
                { value = "proc", label = L["Sparkle"] },
            }, function() return ns.db.glowStyle end, ns.SetGlowStyle, 64)
        end, true)
    AddRow(card, L["Strength"], L["How strongly the glow shows, in percent."],
        function(p)
            return CreateSlider(p, 50, 200, function() return ns.db.glowStrength end, ns.SetGlowStrength, 140)
        end)
    local pulseToggle
    AddRow(card, L["Pulse"], L["The glow slowly fades in and out. Off: it stays lit. The sparkle has its own movement."],
        function(p)
            pulseToggle = CreateToggle(p, function() return ns.db.glowPulse end, ns.SetGlowPulse)
            return pulseToggle
        end)
    updaters[#updaters + 1] = function() pulseToggle:SetAlpha(ns.db.glowStyle == "proc" and 0.4 or 1) end

    -- The rows start under the preview, which sits beside the title.
    function card:Relayout(width)
        self:SetWidth(width)
        LayoutCard(self, math.min(-56, -14 - preview:GetHeight() - 10))
    end
    preview:Refresh()
    card:Relayout(CARD_WIDTH)
    return card
end

-- The reminder glows as a small table: one row per reminder with its
-- "running out" slider and its on/off switch, under column headings.
local REMINDERS = {
    { name = L["Buff food"], icon = 6888, minutes = "wellFed", setting = "buffFoodGlow", set = "SetBuffFoodGlow" },
    { name = L["Elixirs"], icon = 2454, minutes = "elixir", setting = "elixirGlow", set = "SetElixirGlow" },
    { name = L["Scrolls"], icon = 1181, minutes = "scroll", setting = "scrollGlow", set = "SetScrollGlow" },
    { name = L["Other buffs"], icon = 21151, minutes = "otherBuff", setting = "otherBuffGlow", set = "SetOtherBuffGlow" },
    { name = L["Familiars"], icon = 277483, minutes = "familiar", setting = "familiarGlow", set = "SetFamiliarGlow",
        class = "MAGE" },
    -- Gold while your pet is unhappy, dead or not out, silver while it's
    -- only content; "Hide while on": off the bar while it's happy.
    { name = L["Pet"], icon = 117, minutes = "pet", setting = "petGlow", set = "SetPetGlow", class = "HUNTER" },
    { name = L["Weapons"], icon = 2862, minutes = "weapon", setting = "weaponGlow", set = "SetWeaponGlow" },
    -- No "running out" for cures: they're for a debuff you have, not a buff.
    { name = L["Cures"], icon = 6452, minutes = "cure", setting = "cureGlow", set = "SetCureGlow" },
}

local function CreateRemindersCard(parent)
    local card = CreateCard(parent, L["Reminders"], CARD_WIDTH)
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Buttons glow gold when their buff, or what's on your weapon, is missing, and silver this many minutes before it runs out (0: no silver). \"Hide while on\" keeps a button off the bar until then. Cures glow while you have a poison, disease or bleed they cure, and \"Hide while on\" keeps them off the bar until you do."])

    local SLIDER_WIDTH = 120
    local GAP = 24 -- between the two switches, for their headings
    local sliderHeading = Text(card, 10, C.muted)
    sliderHeading:SetText(L["Running out"])
    local hideHeading = Text(card, 10, C.muted)
    hideHeading:SetText(L["Hide while on"])
    local onHeading = Text(card, 10, C.muted)
    onHeading:SetText(L["Glow"])

    local rows = {}
    local playerClass = select(2, UnitClass("player"))
    for _, info in ipairs(REMINDERS) do
        if not info.class or info.class == playerClass then
            local row = CreateFrame("Frame", nil, card)
            row:SetHeight(32)
            Rounded(row, "BACKGROUND", C.control)
            local icon = row:CreateTexture(nil, "ARTWORK")
            icon:SetSize(22, 22)
            icon:SetPoint("LEFT", 8, 0)
            icon:SetTexture(select(5, C_Item.GetItemInfoInstant(info.icon)))
            icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

            local toggle = CreateToggle(row, function() return ns.db[info.setting] end, function(value)
                ns[info.set](value)
                if ns.RefreshWindow then ns.RefreshWindow() end -- dims the slider
            end)
            toggle:SetPoint("RIGHT", -8, 0)
            local hide = CreateToggle(row, function() return ns.db.hideWhileOn[info.minutes] or false end,
                function(value)
                    ns.SetHideWhileOn(info.minutes, value)
                    if ns.RefreshWindow then ns.RefreshWindow() end -- dims the slider
                end)
            hide:SetPoint("RIGHT", toggle, "LEFT", -GAP, 0)
            local slider
            if ns.RUNNING_OUT[info.minutes] then
                slider = CreateSlider(row, 0, ns.RUNNING_OUT[info.minutes],
                    function() return ns.db[info.minutes .. "Minutes"] end,
                    function(value) ns.SetRunningOut(info.minutes, value) end, SLIDER_WIDTH)
                slider:SetPoint("RIGHT", hide, "LEFT", -16, 0)
                -- The "running out" time matters for the glow and for hiding.
                updaters[#updaters + 1] = function()
                    slider:SetAlpha((ns.db[info.setting] or ns.db.hideWhileOn[info.minutes]) and 1 or 0.4)
                end
            end

            local name = Text(row, 14, C.text)
            name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
            name:SetPoint("RIGHT", slider or hide, "LEFT", -8, 0)
            name:SetWordWrap(false)
            name:SetText(info.name)
            rows[#rows + 1] = row
        end
    end

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local headings = -52 - intro:GetStringHeight() - 12
        -- Over the switches (the right one 8 inside the row, which is 20
        -- inside the card) and the slider's track, which ends 40 before its value.
        onHeading:ClearAllPoints()
        onHeading:SetPoint("TOP", self, "TOPRIGHT", -20 - 8 - 24, headings)
        hideHeading:ClearAllPoints()
        hideHeading:SetPoint("TOP", self, "TOPRIGHT", -20 - 8 - 48 - GAP - 24, headings)
        sliderHeading:ClearAllPoints()
        sliderHeading:SetPoint("TOP", self, "TOPRIGHT", -20 - 8 - 48 - GAP - 48 - 16 - 40 - SLIDER_WIDTH / 2, headings)
        local top = headings - onHeading:GetStringHeight() - 6
        for i, row in ipairs(rows) do
            row:SetWidth(width - 40)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 20, top - (i - 1) * 36)
        end
        self:SetHeight(-top + #rows * 36 - 4 + 20)
    end
    card:Relayout(CARD_WIDTH)
    return card
end

-- The order the scroll button uses your scrolls in, by stat: the highest
-- rank of the first stat you carry. Starts in your class's order; dragged
-- or moved with the arrows, it's the profile's own.
local function CreateScrollOrderCard(parent)
    local card = CreateCard(parent, L["Scroll order"], CARD_WIDTH)
    NewsCardDot(card, "scrollOrder")

    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["The scroll button uses the highest rank of the first stat you carry. Drag a row to move it. It starts in your class's order; with \"Hide while on\" it moves on to the next stat whose buff you don't have."])

    local RESET_WIDTH = 110
    local reset = CreateButton(card, L["Class order"], RESET_WIDTH)
    reset:SetPoint("TOPRIGHT", -20, -48)
    reset:SetScript("OnClick", function() ns.ResetScrollOrder() end)
    reset:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Class order"], 1, 1, 1)
        GameTooltip:AddLine(L["Put the scrolls back in your class's order."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    reset:HookScript("OnLeave", GameTooltip_Hide)
    updaters[#updaters + 1] = function() reset:SetEnabled(not ns.ScrollOrderIsClass()) end

    local rows = {} -- [stat key] = row
    local top -- where the list starts, under the intro; set by Relayout
    local ROW_HEIGHT, ROW_STEP = 28, 32
    local count = #ns.SCROLL_STATS
    local dragged, dropAt -- the row being dragged, and the place it would land (1 = first)

    -- The rows in your order. While a row is dragged it's left out, and the
    -- others leave a gap where it would land.
    local function Layout()
        if not top then return end
        local i = 0
        for _, key in ipairs(ns.ScrollOrder()) do
            local row = rows[key]
            if row ~= dragged then
                i = i + 1
                if dragged and i == dropAt then i = i + 1 end -- the gap
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 20, top - (i - 1) * ROW_STEP)
                row.up:SetEnabled(i > 1)
                row.down:SetEnabled(i < count)
            end
        end
    end

    -- How many of each you carry, dimming the stats you have none of.
    local function Counts()
        local carried = {}
        for _, entry in ipairs(ns.ListFor("scroll")) do
            if entry.stat then carried[entry.stat] = (carried[entry.stat] or 0) + entry.count end
        end
        for key, row in pairs(rows) do
            local n = carried[key] or 0
            row.count:SetText(n > 0 and n or "")
            row.icon:SetDesaturated(n == 0)
            row.name:SetTextColor(unpack(n > 0 and C.text or C.muted))
        end
    end

    local function CursorY()
        local _, y = GetCursorPosition()
        return y / card:GetEffectiveScale()
    end

    local StopDrag

    local function DragUpdate(row)
        if not IsMouseButtonDown("LeftButton") then
            StopDrag(row)
            return
        end
        local rowTop = CursorY() - card:GetTop() + row.grabOffset
        rowTop = math.max(top - (count - 1) * ROW_STEP, math.min(top, rowTop))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 20, rowTop)
        local at = math.floor((top - rowTop) / ROW_STEP + 0.5) + 1
        if at ~= dropAt then
            dropAt = at
            Layout()
        end
    end

    local function StartDrag(row)
        if not top or dragged then return end
        for i, key in ipairs(ns.ScrollOrder()) do
            if key == row.key then row.startAt = i end
        end
        dragged, dropAt = row, row.startAt
        row.grabOffset = row:GetTop() - CursorY()
        row:SetFrameLevel(card:GetFrameLevel() + 20)
        SetColor(row.bg, C.controlHover)
        row:SetScript("OnUpdate", DragUpdate)
    end

    function StopDrag(row)
        if dragged ~= row then return end
        row:SetScript("OnUpdate", nil)
        row:SetFrameLevel(card:GetFrameLevel() + 1)
        SetColor(row.bg, C.control)
        local at = dropAt
        dragged, dropAt = nil, nil
        if not at or at == row.startAt then -- let go where it was
            Layout()
            return
        end
        -- Land before the stat now at that place (counting without this one).
        local before, i = nil, 0
        for _, key in ipairs(ns.ScrollOrder()) do
            if key ~= row.key then
                i = i + 1
                if i == at then
                    before = key
                    break
                end
            end
        end
        ns.MoveScrollStatTo(row.key, before)
    end

    for _, stat in ipairs(ns.SCROLL_STATS) do
        local row = CreateFrame("Frame", nil, card)
        row:SetSize(CARD_WIDTH - 40, ROW_HEIGHT)
        row.key = stat.key
        row.bg = Rounded(row, "BACKGROUND", C.control)
        row:EnableMouse(true)
        MakeRowDraggable(row, StartDrag, StopDrag)

        for dot = 0, 5 do -- the grip
            local texture = row:CreateTexture(nil, "ARTWORK")
            texture:SetSize(2, 2)
            texture:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 0.8)
            texture:SetPoint("LEFT", 7 + (dot % 2) * 4, 4 - math.floor(dot / 2) * 4)
        end

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(22, 22)
        icon:SetPoint("LEFT", 24, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:SetTexture(select(5, C_Item.GetItemInfoInstant(stat.item)))
        row.icon = icon

        row.down = CreateArrow(row, false, function() ns.MoveScrollStat(stat.key, 1) end)
        row.down:SetPoint("RIGHT", -8, 0)
        row.up = CreateArrow(row, true, function() ns.MoveScrollStat(stat.key, -1) end)
        row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)

        local carried = Text(row, 12, C.muted)
        carried:SetPoint("RIGHT", row.up, "LEFT", -12, 0)
        carried:SetJustifyH("RIGHT")
        row.count = carried

        local name = Text(row, 14, C.text)
        name:SetPoint("LEFT", icon, "RIGHT", 10, 0)
        name:SetPoint("RIGHT", carried, "LEFT", -8, 0)
        name:SetWordWrap(false)
        name:SetText(stat.name)
        row.name = name

        rows[stat.key] = row
    end
    updaters[#updaters + 1] = Layout
    updaters[#updaters + 1] = Counts

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40 - RESET_WIDTH - 16)
        top = math.min(-52 - intro:GetStringHeight(), -48 - reset:GetHeight()) - 14
        for _, row in pairs(rows) do row:SetWidth(width - 40) end
        Layout()
        self:SetHeight(-top + count * ROW_STEP - (ROW_STEP - ROW_HEIGHT) + 20)
    end
    card:Relayout(CARD_WIDTH)
    Counts()
    reset:SetEnabled(not ns.ScrollOrderIsClass())
    return card
end

-- A small "- 5 +" control for a number from 0 (shown as "off") up. step:
-- how much a click changes it, 1 if unset; Shift-click always goes by 1.
local function CreateStepper(parent, get, set, step)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(96, 24)

    local function Step(label, delta)
        local button = CreateFrame("Button", nil, holder)
        button:SetSize(24, 24)
        local bg = Rounded(button, "BACKGROUND", C.control)
        Rounded(button, "BORDER", C.controlBorder, "rounded-border")
        local text = Text(button, 14, C.text)
        text:SetPoint("CENTER", 0, 1)
        text:SetJustifyH("CENTER")
        text:SetText(label)
        button:SetScript("OnEnter", function() SetColor(bg, C.controlHover) end)
        button:SetScript("OnLeave", function() SetColor(bg, C.control) end)
        button:SetScript("OnClick", function()
            set(get() + delta * (IsShiftKeyDown() and 1 or step or 1))
            holder:Update()
        end)
        return button
    end
    local minus = Step("-", -1)
    minus:SetPoint("LEFT")
    local plus = Step("+", 1)
    plus:SetPoint("RIGHT")
    local value = Text(holder, 13, C.text)
    value:SetPoint("CENTER")
    value:SetJustifyH("CENTER")

    function holder:Update()
        local number = get()
        value:SetText(number > 0 and number or L["off"])
        minus:SetEnabled(number > 0)
        minus:SetAlpha(number > 0 and 1 or 0.4)
    end
    holder:Update()
    updaters[#updaters + 1] = function() holder:Update() end
    return holder
end

-- The buttons you have, in bar order, as rows for AddNumbers. has(kind)
-- says which ones.
local function ButtonRows(has)
    return function()
        local list = {}
        for _, key in ipairs(ns.Order()) do
            local kind = ns.KIND_BY_KEY[key]
            if kind and ns.IsAvailable(key) and has(kind) then
                list[#list + 1] = { key = key, name = kind.name, icon = ns.KindIcon(kind) }
            end
        end
        return list
    end
end

-- Turns a card with a row or two of its own into one with a list of numbers
-- under them. options: list() returns the rows, { key, name, icon } and
-- optionally itemID (for a tooltip) and step; get(key) and set(key, value)
-- are the number, step is the stepper's, and isOn() (optional) is false to
-- dim the numbers.
local function AddNumbers(card, options)
    local rows, top = {}, nil

    local function MakeRow(entry)
        local row = CreateFrame("Frame", nil, card)
        row:SetHeight(32)
        Rounded(row, "BACKGROUND", C.control)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetPoint("LEFT", 8, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local stepper = CreateStepper(row, function() return options.get(entry.key) end, function(value)
            options.set(entry.key, value)
        end, entry.step or options.step)
        stepper:SetPoint("RIGHT", -8, 0)
        row.name = Text(row, 14, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", stepper, "LEFT", -8, 0)
        row.name:SetWordWrap(false)
        if entry.itemID then
            row:EnableMouse(true)
            row:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(self.itemID)
                GameTooltip:Show()
            end)
            row:SetScript("OnLeave", GameTooltip_Hide)
        end
        rows[entry.key] = row
        return row
    end

    -- Follows the list as its rows come, go and change order. Returns how
    -- many there are.
    local function Sync()
        local on = not options.isOn or options.isOn()
        local list = options.list()
        for _, row in pairs(rows) do row:Hide() end
        for i, entry in ipairs(list) do
            local row = rows[entry.key] or MakeRow(entry)
            row.itemID = entry.itemID
            row.icon:SetTexture(entry.icon)
            row.name:SetText(entry.name)
            row:SetWidth(card:GetWidth() - 40)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 20, top - (i - 1) * 36)
            row:SetAlpha(on and 1 or 0.4)
            row:Show()
        end
        return #list
    end
    updaters[#updaters + 1] = Sync

    -- The card's own rows on top, then the list.
    function card:Relayout(width)
        self:SetWidth(width)
        LayoutCard(self)
        top = -self:GetHeight() + 4
        local count = Sync()
        self:SetHeight(-top + count * 36 - 4 + 20)
    end
    card:Relayout(CARD_WIDTH)
end

-- Every button's low-stock limit in one place. The same limits are at the
-- bottom of each button's right-click list. With the warning off, they're
-- kept but dimmed.
local function CreateLowStockCard(parent)
    local card = CreateCard(parent, L["Low stock"], CARD_WIDTH)
    AddRow(card, L["Low-stock warning"],
        L["A button's count turns red when you're down to its limit or fewer. You can also set a limit at the bottom of the button's right-click list."],
        function(p)
            return CreateToggle(p, function() return ns.db.lowStockWarning end, ns.SetLowStockWarning)
        end)
    AddNumbers(card, {
        list = ButtonRows(function(kind) return not kind.flyout end), -- camp gear has no count
        get = ns.LowStock,
        set = ns.SetLowStock,
        isOn = function() return ns.db.lowStockWarning end,
    })
    return card
end

-- Slider steps for "Money to keep", in copper (up to 100 gold).
local KEEP_AMOUNTS = { 0, 100, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000, 500000, 1000000 }

-- A restock card's on/off switch, level with its title (ns.RestockOn).
local function AddRestockSwitch(card, group)
    local toggle = CreateToggle(card, function() return ns.RestockOn(group) end, function(value)
        ns.SetRestockOn(group, value)
    end)
    toggle:SetPoint("TOPRIGHT", -20, -17)
end

-- "Show at the auction house", for the reagents and ammo cards.
local function AddAuctionRow(card, group, description)
    AddRow(card, L["Show at the auction house"], description, function(p)
        return CreateToggle(p, function() return ns.db.restockAuction[group] == true end, function(value)
            ns.SetRestockAtAuction(group, value)
        end)
    end)
    NewsDot(card, "restockAuction")
end

-- How many of each button's items to buy back up to at a vendor (Restock.lua).
local function CreateRestockCard(parent)
    local card = CreateCard(parent, L["Restock at vendors"], CARD_WIDTH)
    NewsCardDot(card, "restock")
    AddRestockSwitch(card, "buttons")
    AddRow(card, L["Amount to carry"],
        L["The most to carry of each. Vendors that sell it offer to fill you up. Shift-click - or + to go by one."])
    AddRow(card, L["Money to keep"], L["Restocking never takes you below this. 0c means no limit."],
        function(p)
            return CreateMoneyInput(p, KEEP_AMOUNTS, function() return ns.db.restockKeep end, ns.SetRestockKeep)
        end)
    AddNumbers(card, { list = ButtonRows(ns.CanRestock), get = ns.RestockTo, set = ns.SetRestockTo, step = 5,
        isOn = function() return ns.RestockOn("buttons") end })
    return card
end

-- The same for the reagents of your spells. nil for a class without any.
local function CreateReagentsCard(parent)
    if not ns.HasReagents() then return nil end
    local card = CreateCard(parent, L["Class reagents"], CARD_WIDTH)
    NewsCardDot(card, "reagents")
    AddRestockSwitch(card, "reagents")
    AddRow(card, L["Amount to carry"],
        L["The most to carry of what your spells use up."])
    AddAuctionRow(card, "reagents",
        L["The auction house panel lists the reagents you're short on too, with what a vendor last asked for them."])
    local waiting = false
    AddNumbers(card, {
        list = function()
            local list = ns.Reagents()
            for _, entry in ipairs(list) do
                local name, _, _, _, _, _, _, _, _, icon = C_Item.GetItemInfo(entry.itemID)
                entry.name, entry.icon = name or "...", icon
                if not name then
                    C_Item.RequestLoadItemDataByID(entry.itemID)
                    if not waiting then -- named once it has loaded
                        waiting = true
                        C_Timer.After(0.5, function()
                            waiting = false
                            ns.RefreshWindow()
                        end)
                    end
                end
            end
            return list
        end,
        get = ns.RestockTo,
        set = ns.SetRestockTo,
        step = 5,
        isOn = function() return ns.RestockOn("reagents") end,
    })
    return card
end

-- The same for arrows or bullets: hunters, warriors and rogues. nil for other classes.
local function CreateAmmoCard(parent)
    if not ns.UsesAmmo() then return nil end
    local card = CreateCard(parent, L["Ammo"], CARD_WIDTH)
    NewsCardDot(card, "ammo")
    AddRestockSwitch(card, "ammo")
    AddRow(card, L["Amount to carry"],
        L["The most arrows or bullets to carry. Buys the best you can use, 200 at a time."])
    AddAuctionRow(card, "ammo",
        L["The auction house panel lists your ammo too when you're short: the best you carry, or the best a vendor last offered you."])
    AddNumbers(card, {
        list = function() return { ns.AmmoRow() } end,
        get = ns.RestockTo,
        set = ns.SetRestockTo,
        isOn = function() return ns.RestockOn("ammo") end,
    })
    return card
end

------------------------------------------------------------------------
-- Custom buttons (Custom.lua)
------------------------------------------------------------------------

-- The Custom page: a card to make a button, then a card for each one with
-- its name and its items. Those cards come and go with the buttons (see
-- SyncCustomCards).

local customCards = {} -- [button key] = its card
local itemBoxes = {} -- the cards' "add an item" fields, for Shift-clicked links

-- The field a Shift-clicked item goes to: the one you're typing in, or the
-- only one on the page. Not while you're typing anywhere else, like in chat.
local function BoxForLink(link)
    local visible, count = nil, 0
    for box in pairs(itemBoxes) do
        if box:IsVisible() then
            if box:HasFocus() then return box end
            visible, count = box, count + 1
        end
    end
    if count ~= 1 or not link:find("item:", 1, true) then return nil end
    if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return nil end
    if ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then return nil end
    return visible
end

-- Shift-clicking an item adds it to that field's card (the game offers the
-- link to the chat first). Newer clients go through ChatFrameUtil, and one
-- may call the other: the same link twice in a moment counts once.
local lastLink, lastLinkTime
local function OnInsertLink(link)
    if not link or (link == lastLink and GetTime() - lastLinkTime < 0.2) then return end
    local box = BoxForLink(link)
    if not box then return end
    lastLink, lastLinkTime = link, GetTime()
    box.addLink(link)
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink) end
if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", OnInsertLink) end

-- With no chat to put the link in, the same click goes on to split the
-- stack. Closed right away, which also keeps bag addons from opening their own.
if StackSplitFrame and StackSplitFrame.OpenStackSplitFrame then
    hooksecurefunc(StackSplitFrame, "OpenStackSplitFrame", function(self)
        if lastLinkTime == GetTime() then self:Hide() end
    end)
end

local function CreateCustomIntroCard(parent)
    local card = CreateCard(parent, L["Your own buttons"], CARD_WIDTH)
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Make a button for any items you like: a raid potion, Holy Water, a trinket. It uses the first item in its list that you carry, and an item on it leaves its usual button. Your buttons are shared by all your characters; turn them on or off and sort them on the Buttons page."])

    local box = CreateTextInput(card, 220, L["Name, e.g. Raid potions"])
    box:SetMaxLetters(24)
    local create = CreateButton(card, L["Make button"], 120, "primary")
    create:SetHeight(28)
    create:SetPoint("LEFT", box, "RIGHT", 8, 0)
    local function submit()
        local key = ns.CreateCustomButton(box:GetText())
        if key then
            box:SetText("")
            box:ClearFocus()
            ns.ShowCustomButton(key)
        end
    end
    create:SetScript("OnClick", submit)
    box:SetScript("OnEnterPressed", submit)

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local y = -52 - intro:GetStringHeight() - 14
        box:ClearAllPoints()
        box:SetPoint("TOPLEFT", 20, y)
        self:SetHeight(-y + box:GetHeight() + 20)
    end
    card:Relayout(CARD_WIDTH)
    return card
end

-- The row that adds items to a card: a slot to drop one on and a field to
-- type one, with a note under it when something's up. Dropping an item
-- anywhere on the card works too. addItem(itemID) returns whether it was
-- added, and the note (optional). Returns { TakeCursorItem, Place }.
local function CreateItemAdder(card, addItem)
    local adder = {}
    local note = Text(card, 12, C.danger)
    note:Hide()

    local function Say(text, color)
        note:SetText(text or "")
        note:SetTextColor(color[1], color[2], color[3])
        note:SetShown(text ~= nil and text ~= "")
        if ns.RefreshWindow then ns.RefreshWindow() end -- the card grows
    end

    local function AddItem(itemID)
        local ok, message = addItem(itemID)
        Say(message, ok and C.muted or C.danger)
        return ok
    end

    -- An item on the cursor, dropped (or clicked) on the card.
    local function TakeCursorItem()
        local what, itemID = GetCursorInfo()
        if what ~= "item" or not itemID then return end
        ClearCursor()
        AddItem(itemID)
    end
    card:EnableMouse(true)
    card:SetScript("OnReceiveDrag", TakeCursorItem)
    card:SetScript("OnMouseUp", TakeCursorItem)

    -- The add row: a slot to drop an item on, and a field to type one.
    local slot = CreateFrame("Button", nil, card)
    slot:SetSize(28, 28)
    local slotBg = Rounded(slot, "BACKGROUND", C.control)
    Rounded(slot, "BORDER", C.controlBorder, "rounded-border")
    local plus = Icon(slot, "icon-plus", 18, C.muted)
    plus:SetPoint("CENTER")
    slot:SetScript("OnReceiveDrag", TakeCursorItem)
    slot:SetScript("OnClick", TakeCursorItem)
    slot:SetScript("OnEnter", function(self)
        SetColor(slotBg, C.controlHover)
        SetColor(plus, C.text)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Add an item"], 1, 1, 1)
        GameTooltip:AddLine(L["Drop an item from your bags here."], 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function()
        SetColor(slotBg, C.control)
        SetColor(plus, C.muted)
        GameTooltip:Hide()
    end)

    local itemBox = CreateTextInput(card, 200, L["Item name or ID"])
    itemBox:SetMaxLetters(255) -- item links are long
    local add = CreateButton(card, L["Add"], 70)
    add:SetHeight(28)
    local function SubmitItem()
        local text = itemBox:GetText()
        if strtrim(text) == "" then return end
        local answered = false
        ns.FindItem(text, function(itemID)
            answered = true
            if itemBox:GetText() ~= text then return end -- you've typed on meanwhile
            if not itemID then
                Say(L["No item with that name. Check the spelling, or type its item ID."], C.danger)
            elseif AddItem(itemID) then
                itemBox:SetText("")
            end
        end)
        if not answered then Say(L["Looking for it..."], C.muted) end
    end
    add:SetScript("OnClick", SubmitItem)
    itemBox:SetScript("OnEnterPressed", SubmitItem)
    itemBox:HookScript("OnEditFocusGained", ns.LoadItemNames)
    itemBox.addLink = function(link)
        itemBox:SetText(link)
        SubmitItem()
    end
    itemBoxes[itemBox] = true

    adder.TakeCursorItem = TakeCursorItem
    -- Puts the row at y, for a card this wide. Returns where it ends.
    function adder.Place(y, width)
        slot:ClearAllPoints()
        slot:SetPoint("TOPLEFT", 20, y)
        add:ClearAllPoints()
        add:SetPoint("TOPRIGHT", -20, y)
        itemBox:ClearAllPoints()
        itemBox:SetPoint("LEFT", slot, "RIGHT", 8, 0)
        itemBox:SetWidth(width - 40 - 28 - 8 - 8 - 70)
        y = y - 28
        if note:IsShown() then
            note:SetWidth(width - 40)
            note:ClearAllPoints()
            note:SetPoint("TOPLEFT", 20, y - 8)
            y = y - 8 - note:GetStringHeight()
        end
        return y
    end
    card:SetScript("OnHide", function() note:Hide() end) -- old news by the next visit
    return adder
end

local ITEM_STEP = 36

-- One custom button: its name, Delete, its items in order (the first one
-- you carry is used) and a way to add more. Drop an item from your bags
-- anywhere on the card to add it.
local function CreateCustomCard(parent, key)
    local card = CreateCard(parent, "", CARD_WIDTH)
    local rows, shown = {}, 0

    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Uses the first item from the top that you carry. Drag items here from your bags, Shift-click one, or type its name."])

    local nameBox = CreateTextInput(card, 200, L["Button name"])
    nameBox:SetMaxLetters(24)
    local function Rename(self)
        local kind = ns.KIND_BY_KEY[key]
        if kind and not ns.RenameCustomButton(key, self:GetText()) then self:SetText(kind.name) end
    end
    nameBox:SetScript("OnEnterPressed", function(self)
        Rename(self)
        self:ClearFocus()
    end)
    nameBox:HookScript("OnEditFocusLost", Rename)

    local delete = CreateConfirmButton(card, L["Delete"], 90, "danger", function() ns.DeleteCustomButton(key) end)
    delete:SetHeight(28)

    local adder = CreateItemAdder(card, function(itemID)
        local ok, result = ns.AddCustomItem(key, itemID)
        if ok then result = result and L["Moved here from %s."]:format(result) end
        return ok, result
    end)
    local TakeCursorItem = adder.TakeCursorItem

    local empty = Text(card, 13, C.muted)
    empty:SetText(L["No items yet."])

    -- Under the items: the reminder glow, for items that give you a buff.
    local glowTitle = Text(card, 14, C.text)
    glowTitle:SetText(L["Glow while its buff is missing"])
    local glowDesc = Text(card, 12, C.muted)
    glowDesc:SetText(L["For items that give you a buff, like juju or a flask. It glows silver when the buff runs low, as set for Other buffs on the Reminders page."])
    local glow = CreateToggle(card, function()
        local kind = ns.KIND_BY_KEY[key]
        return kind and kind.buff or false
    end, function(value) ns.SetCustomGlow(key, value) end)

    -- Dragging a row moves its item, like the rows on the Buttons page: it
    -- follows the mouse, the others leave a gap where it would land, and
    -- the page scrolls near its top and bottom edges.
    local listTop -- where the first item row goes; set by Relayout
    local dragged, dropAt -- the row being dragged, and the place it would land (1 = first)

    -- The item rows in list order, leaving the dragged one where the mouse
    -- has it and a gap where it would land.
    local function PlaceRows()
        if not listTop then return end
        local place = 0
        for i = 1, shown do
            local row = rows[i]
            if row ~= dragged then
                place = place + 1
                if dragged and place == dropAt then place = place + 1 end -- the gap
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 20, listTop - (place - 1) * ITEM_STEP)
            end
        end
    end

    local function CursorY()
        local _, y = GetCursorPosition()
        return y / card:GetEffectiveScale()
    end

    local StopDrag

    local function DragUpdate(row, elapsed)
        -- Let go somewhere the row didn't hear about it.
        if not IsMouseButtonDown("LeftButton") then
            StopDrag(row)
            return
        end
        local scroll = card:GetParent():GetParent()
        local y = CursorY()
        if scroll and scroll.GetVerticalScrollRange then
            local range, current = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
            local step = 600 * elapsed
            if y > scroll:GetTop() - 30 and current > 0 then
                scroll:SetVerticalScroll(math.max(0, current - step))
            elseif y < scroll:GetBottom() + 30 and current < range then
                scroll:SetVerticalScroll(math.min(range, current + step))
            end
            if scroll.UpdateScrollBar then scroll.UpdateScrollBar() end
        end
        -- The row's top, relative to the card, kept within the list.
        local rowTop = y - card:GetTop() + row.grabOffset
        rowTop = math.max(listTop - (shown - 1) * ITEM_STEP, math.min(listTop, rowTop))
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 20, rowTop)
        local at = math.floor((listTop - rowTop) / ITEM_STEP + 0.5) + 1
        if at ~= dropAt then
            dropAt = at
            PlaceRows()
        end
    end

    local function StartDrag(row)
        if shown < 2 or not listTop or dragged then return end -- nothing to sort
        GameTooltip:Hide()
        dragged, dropAt = row, nil
        for i = 1, shown do
            if rows[i] == row then dropAt = i end -- where it is now
        end
        row.grabOffset = row:GetTop() - CursorY()
        row:SetFrameLevel(card:GetFrameLevel() + 20)
        SetColor(row.bg, C.controlHover)
        row:SetScript("OnUpdate", DragUpdate)
    end

    function StopDrag(row)
        if dragged ~= row then return end
        row:SetScript("OnUpdate", nil)
        row:SetFrameLevel(card:GetFrameLevel() + 1)
        SetColor(row.bg, C.control)
        local at = dropAt
        dragged, dropAt = nil, nil
        -- Land before the item now at that place (counting without this one).
        local before, place = nil, 0
        for i = 1, at and shown or 0 do
            if rows[i] ~= row then
                place = place + 1
                if place == at then
                    before = rows[i].itemID
                    break
                end
            end
        end
        if not (at and ns.MoveCustomItemTo(key, row.itemID, before)) then PlaceRows() end
    end

    local function GetItemRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, card)
        row:SetHeight(32)
        row.bg = Rounded(row, "BACKGROUND", C.control)
        row:EnableMouse(true)
        -- Dropping an item from your bags on a row adds it too.
        MakeRowDraggable(row, StartDrag, StopDrag, TakeCursorItem)
        row.mark = row:CreateTexture(nil, "ARTWORK") -- the item the button uses now
        row.mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
        row.mark:SetSize(3, 16)
        row.mark:SetPoint("LEFT", 2, 0)
        -- A grip of six dots: the row can be dragged.
        for dot = 0, 5 do
            local texture = row:CreateTexture(nil, "ARTWORK")
            texture:SetSize(2, 2)
            texture:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 0.8)
            texture:SetPoint("LEFT", 9 + (dot % 2) * 4, 4 - math.floor(dot / 2) * 4)
        end
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetPoint("LEFT", 24, 0) -- clear of the grip
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.remove = CreateFrame("Button", nil, row)
        row.remove:SetSize(24, 24)
        row.remove:SetPoint("RIGHT", -4, 0)
        local x = Icon(row.remove, "icon-close", 10, C.muted)
        x:SetPoint("CENTER")
        row.remove:SetScript("OnEnter", function(self)
            SetColor(x, C.text)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Take it off this button"], 1, 1, 1)
            GameTooltip:AddLine(L["It goes back on its usual button, if it has one."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        row.remove:SetScript("OnLeave", function() SetColor(x, C.muted); GameTooltip:Hide() end)
        row.remove:SetScript("OnClick", function() ns.RemoveCustomItem(key, row.itemID) end)
        row.down = CreateArrow(row, false, function() ns.MoveCustomItem(key, row.itemID, 1) end)
        row.down:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
        row.up = CreateArrow(row, true, function() ns.MoveCustomItem(key, row.itemID, -1) end)
        row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)

        row.count = Text(row, 12, C.muted)
        row.count:SetPoint("RIGHT", row.up, "LEFT", -8, 0)
        row.count:SetJustifyH("RIGHT")
        row.name = Text(row, 14, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row.name:SetWordWrap(false)
        row:SetScript("OnEnter", function(self)
            if dragged then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.itemID)
            GameTooltip:AddLine(L["Drag to change the order."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row:SetScript("OnReceiveDrag", TakeCursorItem)
        rows[i] = row
        return row
    end

    local loading = false -- a refresh is coming for names the game hadn't loaded

    function card:Fill()
        local kind = ns.KIND_BY_KEY[key]
        if not kind then return end
        self.title:SetText(kind.name:upper())
        if not nameBox:HasFocus() then nameBox:SetText(kind.name) end
        local inUse = ns.ItemFor(key)
        local missing = false
        shown = #kind.items
        for i, itemID in ipairs(kind.items) do
            local row = GetItemRow(i)
            row.itemID = itemID
            local name, _, quality = C_Item.GetItemInfo(itemID)
            if not name then
                C_Item.RequestLoadItemDataByID(itemID)
                missing = true
            end
            local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            name = name or ("#" .. itemID)
            row.name:SetText(color and color.hex and (color.hex .. name .. "|r") or name)
            row.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(itemID)))
            local count = (C_Item.GetItemCount or GetItemCount)(itemID)
            row.count:SetText(count > 0 and count or L["none"])
            row.icon:SetDesaturated(count == 0)
            row.mark:SetShown(inUse ~= nil and inUse.itemID == itemID)
            row.up:SetEnabled(i > 1)
            row.down:SetEnabled(i < shown)
            row:Show()
        end
        for i = shown + 1, #rows do rows[i]:Hide() end
        empty:SetShown(shown == 0)
        if missing and not loading then
            loading = true
            C_Timer.After(0.5, function()
                loading = false
                if ns.RefreshWindow then ns.RefreshWindow() end
            end)
        end
    end

    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local y = -52 - intro:GetStringHeight() - 14
        nameBox:ClearAllPoints()
        nameBox:SetPoint("TOPLEFT", 20, y)
        delete:ClearAllPoints()
        delete:SetPoint("TOPRIGHT", -20, y)
        y = y - 28 - 14
        empty:ClearAllPoints()
        empty:SetPoint("TOPLEFT", 20, y)
        listTop = y
        for i = 1, shown do rows[i]:SetWidth(width - 40) end
        PlaceRows()
        y = y - (shown > 0 and shown * ITEM_STEP or empty:GetStringHeight() + 14)
        y = adder.Place(y, width)
        -- The glow switch's row, like the cards' other rows (see LayoutCard).
        y = y - 20
        local textWidth = width - 40 - glow:GetWidth() - 24
        glowTitle:SetWidth(textWidth)
        glowDesc:SetWidth(textWidth)
        local textHeight = glowTitle:GetStringHeight() + 4 + glowDesc:GetStringHeight()
        local rowHeight = math.max(textHeight, glow:GetHeight())
        glowTitle:ClearAllPoints()
        glowTitle:SetPoint("TOPLEFT", 20, y - (rowHeight - textHeight) / 2)
        glowDesc:ClearAllPoints()
        glowDesc:SetPoint("TOPLEFT", glowTitle, "BOTTOMLEFT", 0, -4)
        glow:ClearAllPoints()
        glow:SetPoint("RIGHT", self, "TOPRIGHT", -20, y - rowHeight / 2)
        y = y - rowHeight
        self:SetHeight(-y + 20)
    end

    card:Fill()
    card:Relayout(CARD_WIDTH)
    return card
end

-- Your own restock list, on the Restock page (ns.RestockList in Restock.lua):
-- each item with how many to carry.
local function CreateRestockListCard(parent)
    local card = CreateCard(parent, L["Your restock list"], CARD_WIDTH)
    NewsCardDot(card, "restockList")
    AddRestockSwitch(card, "list")
    local intro = Text(card, 12, C.muted)
    intro:SetPoint("TOPLEFT", 20, -52)
    intro:SetText(L["Other things this character should carry, from vendors or the auction house. Drag items here, Shift-click one in your bags, or type its name."])
    local empty = Text(card, 13, C.muted)
    empty:SetText(L["No items yet."])
    local adder = CreateItemAdder(card, ns.AddListedItem)
    local rows = {}

    local function AmountOf(itemID)
        for _, item in ipairs(ns.RestockList()) do
            if item.itemID == itemID then return item.amount end
        end
        return 1
    end

    local function GetRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, card)
        row:SetHeight(32)
        Rounded(row, "BACKGROUND", C.control)
        row:EnableMouse(true)
        row:SetScript("OnReceiveDrag", adder.TakeCursorItem)
        row:SetScript("OnMouseUp", adder.TakeCursorItem)
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.itemID)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(22, 22)
        row.icon:SetPoint("LEFT", 8, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        row.remove = CreateFrame("Button", nil, row)
        row.remove:SetSize(24, 24)
        row.remove:SetPoint("RIGHT", -4, 0)
        local x = Icon(row.remove, "icon-close", 10, C.muted)
        x:SetPoint("CENTER")
        row.remove:SetScript("OnEnter", function(self)
            SetColor(x, C.text)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(L["Take it off your list"], 1, 1, 1)
            GameTooltip:Show()
        end)
        row.remove:SetScript("OnLeave", function() SetColor(x, C.muted); GameTooltip:Hide() end)
        row.remove:SetScript("OnClick", function()
            row.box:ClearFocus()
            ns.RemoveListedItem(row.itemID)
            ns.RefreshWindow()
        end)

        -- The amount: typed, or - and + to the next five (Shift: by one).
        local function Show() row.box:SetText(tostring(AmountOf(row.itemID))) end
        local function Step(label, direction)
            local button = CreateFrame("Button", nil, row)
            button:SetSize(24, 24)
            local bg = Rounded(button, "BACKGROUND", C.card)
            Rounded(button, "BORDER", C.controlBorder, "rounded-border")
            local text = Text(button, 14, C.text)
            text:SetPoint("CENTER", 0, 1)
            text:SetText(label)
            button:SetScript("OnEnter", function() SetColor(bg, C.controlHover) end)
            button:SetScript("OnLeave", function() SetColor(bg, C.card) end)
            button:SetScript("OnClick", function()
                row.box:ClearFocus()
                local amount = AmountOf(row.itemID)
                if IsShiftKeyDown() then
                    amount = amount + direction
                elseif direction > 0 then
                    amount = (math.floor(amount / 5) + 1) * 5
                else
                    amount = (math.ceil(amount / 5) - 1) * 5
                end
                ns.SetListedAmount(row.itemID, amount)
                Show()
            end)
            return button
        end
        row.plus = Step("+", 1)
        row.plus:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
        row.box = CreateTextInput(row, 48, "")
        row.box:SetHeight(24)
        row.box:SetNumeric(true)
        row.box:SetMaxLetters(4)
        row.box:SetTextInsets(2, 2, 0, 0)
        row.box:SetJustifyH("CENTER")
        row.box:SetPoint("RIGHT", row.plus, "LEFT", -4, 0)
        row.box:SetScript("OnEnterPressed", row.box.ClearFocus) -- which applies it
        row.box:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
        row.box:HookScript("OnEditFocusLost", function(self)
            self:HighlightText(0, 0)
            local amount = tonumber(self:GetText())
            if amount and amount > 0 then ns.SetListedAmount(row.itemID, amount) end
            Show()
        end)
        row.box:SetScript("OnEscapePressed", function(self)
            Show()
            self:ClearFocus()
        end)
        row.minus = Step("-", -1)
        row.minus:SetPoint("RIGHT", row.box, "LEFT", -4, 0)
        row.ShowAmount = Show

        row.count = Text(row, 12, C.muted)
        row.count:SetPoint("RIGHT", row.minus, "LEFT", -10, 0)
        row.count:SetJustifyH("RIGHT")
        row.name = Text(row, 14, C.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row.name:SetWordWrap(false)
        rows[i] = row
        return row
    end

    local loading = false -- a refresh is coming for names the game hadn't loaded
    function card:Relayout(width)
        self:SetWidth(width)
        intro:SetWidth(width - 40)
        local y = -52 - intro:GetStringHeight() - 14
        local list, missing = ns.RestockList(), false
        for i, item in ipairs(list) do
            local row = GetRow(i)
            row.itemID = item.itemID
            local name, _, quality = C_Item.GetItemInfo(item.itemID)
            if not name then
                C_Item.RequestLoadItemDataByID(item.itemID)
                missing = true
            end
            local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            name = name or ("#" .. item.itemID)
            row.name:SetText(color and color.hex and (color.hex .. name .. "|r") or name)
            row.icon:SetTexture(select(5, C_Item.GetItemInfoInstant(item.itemID)))
            local have = L["have %d"]:format((C_Item.GetItemCount or GetItemCount)(item.itemID))
            local mail = ns.InMail(item.itemID)
            if mail > 0 then have = have .. ", " .. L["%d in the mail"]:format(mail) end
            row.count:SetText(have)
            if not row.box:HasFocus() then row.ShowAmount() end
            row:SetWidth(width - 40)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 20, y)
            row:SetAlpha(ns.RestockOn("list") and 1 or 0.4)
            row:Show()
            y = y - ITEM_STEP
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        empty:SetShown(#list == 0)
        if #list == 0 then
            empty:ClearAllPoints()
            empty:SetPoint("TOPLEFT", 20, y)
            y = y - empty:GetStringHeight() - 14
        end
        self:SetHeight(-adder.Place(y, width) + 20)
        if missing and not loading then
            loading = true
            C_Timer.After(0.5, function()
                loading = false
                ns.RefreshWindow()
            end)
        end
    end
    card:Relayout(CARD_WIDTH)
    return card
end

-- The Custom page's cards: the intro card, then one per custom button in
-- the order they were made. Runs before every layout of the window.
local function SyncCustomCards(page)
    local cards = { page.cards[1] }
    for _, def in ipairs(ns.CustomButtons()) do
        local card = customCards[def.key]
        if not card then
            card = CreateCustomCard(page.content, def.key)
            customCards[def.key] = card
        end
        card:Fill()
        card:Show()
        cards[#cards + 1] = card
    end
    for key, card in pairs(customCards) do
        if not ns.KIND_BY_KEY[key] then
            card:Hide()
            customCards[key] = nil
        end
    end
    page.cards = cards
end

local function ProfileExists(name)
    return name and tContains(ns.GetProfileNames(), name)
end

-- A dropdown with a button on its right, for a stacked row.
local function DropdownWithButton(parent, dropdown, button)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(256, 32)
    dropdown:SetParent(holder)
    dropdown:SetPoint("LEFT")
    button:SetParent(holder)
    button:SetPoint("RIGHT")
    return holder
end

-- Profiles: a whole bar setup each (for a tank, a healer...), like Pocket
-- Goblin's. Each character uses one.
local function CreateProfilesCard(parent)
    local card = CreateCard(parent, L["Profiles"], CARD_WIDTH)
    local copySource, deleteTarget

    AddRow(card, L["Active profile"], L["The bar setup this character uses: buttons, order, layout and look."],
        function(p)
            return CreateDropdown(p, 256,
                function() return ns.GetProfileName() end,
                function(root)
                    for _, name in ipairs(ns.GetProfileNames()) do
                        local others = #ns.GetProfileUsers(name)
                        local label = others > 0
                            and ("%s  |cff8a8b93(+%d %s)|r"):format(name, others,
                                others == 1 and L["character"] or L["characters"])
                            or name
                        root:CreateRadio(label, function() return ns.GetProfileName() == name end,
                            function() ns.SetProfile(name) end)
                    end
                end)
        end, true)
    AddRow(card, L["New profile"], L["Starts as a copy of the active profile, and this character switches to it."],
        function(p)
            local holder = CreateFrame("Frame", nil, p)
            holder:SetSize(256, 32)
            local box = CreateTextInput(holder, 170, L["Profile name"])
            box:SetPoint("LEFT")
            local create = CreateButton(holder, L["Create"], 78, "primary")
            create:SetPoint("RIGHT")
            -- A name that can't be used: said in red under the field, and
            -- gone again when you type.
            local problem = Text(p, 12, C.danger)
            problem:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 2, -4)
            problem:SetText(L["Enter a name that isn't already used by a profile."])
            problem:Hide()
            local function submit()
                if ns.CreateProfile(box:GetText()) then
                    box:SetText("")
                    box:ClearFocus()
                    problem:Hide()
                else
                    problem:Show()
                end
            end
            create:SetScript("OnClick", submit)
            box:SetScript("OnEnterPressed", submit)
            box:HookScript("OnTextChanged", function(_, userInput) if userInput then problem:Hide() end end)
            return holder
        end, true)
    AddRow(card, L["Copy from"], L["Replace the active profile's settings with a copy of another profile."],
        function(p)
            local dropdown
            dropdown = CreateDropdown(p, 170,
                function() return ProfileExists(copySource) and copySource or L["Choose profile"] end,
                function(root)
                    for _, name in ipairs(ns.GetProfileNames()) do
                        if name ~= ns.GetProfileName() then
                            root:CreateRadio(name, function() return copySource == name end, function()
                                copySource = name
                                dropdown:UpdateLabel()
                            end)
                        end
                    end
                end)
            local copy = CreateConfirmButton(p, L["Copy"], 78, nil, function()
                if ProfileExists(copySource) then ns.CopyProfile(copySource) end
            end)
            return DropdownWithButton(p, dropdown, copy)
        end, true)
    AddRow(card, L["Delete profile"],
        L["Characters using it switch to Default. Default and the active profile can't be deleted."],
        function(p)
            local dropdown
            dropdown = CreateDropdown(p, 170,
                function() return ProfileExists(deleteTarget) and deleteTarget or L["Choose profile"] end,
                function(root)
                    for _, name in ipairs(ns.GetProfileNames()) do
                        if name ~= ns.GetProfileName() and name ~= ns.DEFAULT_PROFILE then
                            root:CreateRadio(name, function() return deleteTarget == name end, function()
                                deleteTarget = name
                                dropdown:UpdateLabel()
                            end)
                        end
                    end
                end)
            local delete = CreateConfirmButton(p, L["Delete"], 78, "danger", function()
                if ProfileExists(deleteTarget) then ns.DeleteProfile(deleteTarget) end
                deleteTarget = nil
                dropdown:UpdateLabel()
            end)
            return DropdownWithButton(p, dropdown, delete)
        end, true)
    AddRow(card, L["Reset profile"], L["Back to the default settings."],
        function(p)
            return CreateConfirmButton(p, L["Reset"], 100, "danger", ns.ResetProfile)
        end)
    LayoutCard(card)
    return card
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------


local function SaveGeometry()
    local point, _, relativePoint, x, y = window:GetPoint(1)
    ns.account.window = {
        point = point, relativePoint = relativePoint, x = x, y = y,
        width = window:GetWidth(), height = window:GetHeight(),
    }
end

local function SetResizeBounds(frame, minWidth, minHeight, maxWidth, maxHeight)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
    else -- older clients
        frame:SetMinResize(minWidth, minHeight)
        frame:SetMaxResize(maxWidth, maxHeight)
    end
end

-- Keeps the window on the screen: no bigger than the screen, and scaled
-- down when even its smallest size doesn't fit (small screens, large UI
-- scale). Returns the tallest it may be.
local function FitToScreen()
    local screenWidth, screenHeight = UIParent:GetWidth() - SCREEN_MARGIN, UIParent:GetHeight() - SCREEN_MARGIN
    local scale = math.min(1, screenWidth / MIN_WIDTH, screenHeight / MIN_HEIGHT)
    window:SetScale(scale)
    local maxWidth, maxHeight = math.max(MIN_WIDTH, screenWidth / scale), math.max(MIN_HEIGHT, screenHeight / scale)
    SetResizeBounds(window, MIN_WIDTH, MIN_HEIGHT, maxWidth, maxHeight)
    window:SetSize(math.max(MIN_WIDTH, math.min(window:GetWidth(), maxWidth)),
        math.max(MIN_HEIGHT, math.min(window:GetHeight(), maxHeight)))
    return maxHeight
end

-- Scroll frame with a slim scrollbar on its right, like Pocket Goblin's.
local function CreateScrollArea(parent)
    local area = CreateFrame("ScrollFrame", nil, parent)
    local child = CreateFrame("Frame", nil, area)
    child:SetSize(1, 1)
    area:SetScrollChild(child)
    area:SetScript("OnSizeChanged", function(_, width) child:SetWidth(width) end)

    local bar = CreateFrame("Frame", nil, parent)
    bar:SetWidth(4)
    bar:SetPoint("TOPLEFT", area, "TOPRIGHT", 5, -20)
    bar:SetPoint("BOTTOMLEFT", area, "BOTTOMRIGHT", 5, 20)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.04)

    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(4)
    thumb:EnableMouse(true)
    local thumbTexture = thumb:CreateTexture(nil, "ARTWORK")
    thumbTexture:SetAllPoints()
    thumbTexture:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.75)

    local function update()
        local range = area:GetVerticalScrollRange()
        if range <= 0 then
            bar:Hide()
            area:SetVerticalScroll(0)
            return
        end
        bar:Show()
        local height = bar:GetHeight()
        local thumbHeight = math.max(24, height * height / (height + range))
        thumb:SetHeight(thumbHeight)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -(area:GetVerticalScroll() / range) * (height - thumbHeight))
    end

    local function scrollTo(value)
        local range = area:GetVerticalScrollRange()
        area:SetVerticalScroll(math.max(0, math.min(range, value)))
        update()
    end

    area:EnableMouseWheel(true)
    area:SetScript("OnMouseWheel", function(self, delta)
        PageScrolled(self)
        scrollTo(self:GetVerticalScroll() - delta * 48)
    end)
    area:SetScript("OnScrollRangeChanged", function(self)
        scrollTo(self:GetVerticalScroll())
    end)

    -- Drag the thumb.
    thumb:SetScript("OnMouseDown", function(self)
        local _, startY = GetCursorPosition()
        local startScroll = area:GetVerticalScroll()
        self:SetScript("OnUpdate", function()
            local _, y = GetCursorPosition()
            local range = area:GetVerticalScrollRange()
            local travel = bar:GetHeight() - thumb:GetHeight()
            if travel > 0 then
                scrollTo(startScroll + (startY - y) / bar:GetEffectiveScale() / travel * range)
            end
        end)
    end)
    thumb:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)

    area.UpdateScrollBar = update
    return area, child
end

-- Drag handle in the bottom-right corner.
local function CreateResizeGrip()
    local grip = CreateFrame("Button", nil, window)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(window:GetFrameLevel() + 50)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then window:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function()
        window:StopMovingOrSizing()
        SaveGeometry()
    end)
    grip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Drag to resize"], 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", GameTooltip_Hide)
end

local function CreateHeader()
    local header = CreateFrame("Frame", nil, window)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_HEIGHT)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() window:StartMoving() end)
    header:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        SaveGeometry()
    end)

    local logo = Icon(header, "emblem", 48, C.white)
    logo:SetPoint("LEFT", 16, 0)

    local title = Text(header, 26, C.text)
    title:SetPoint("BOTTOMLEFT", logo, "RIGHT", 14, 0)
    title:SetText("|cff5fb48eFanny|r Pack")

    local version = CreateBadge(header, C.accent, { C.accent[1], C.accent[2], C.accent[3], 0.16 })
    version:SetPoint("LEFT", title, "RIGHT", 12, 0)
    version:SetText(ns.VERSION == "dev" and "dev" or ("v" .. (ns.VERSION or "?")))

    local subtitle = Text(header, 13, C.muted)
    subtitle:SetPoint("TOPLEFT", logo, "RIGHT", 14, -4)
    subtitle:SetText(L["Bandages, food and potions on your hip"])

    local close = CreateFrame("Button", nil, header)
    close:SetSize(32, 32)
    close:SetPoint("RIGHT", -18, 0)
    local closeIcon = Icon(close, "icon-close", 18, C.muted)
    closeIcon:SetPoint("CENTER")
    close:SetScript("OnEnter", function() SetColor(closeIcon, C.text) end)
    close:SetScript("OnLeave", function() SetColor(closeIcon, C.muted) end)
    close:SetScript("OnClick", function() window:Hide() end)

    local line = header:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.55)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 1, 0)
    line:SetPoint("BOTTOMRIGHT", -1, 0)
end

-- The sidebar's pages and the cards on each.
local PAGES = {
    { key = "buttons", title = L["Buttons"], subtitle = L["Order, combat & hotkeys"], icon = "icon-list",
        cards = { CreateButtonsCard, CreateShowingCard } },
    { key = "custom", title = L["Custom"], subtitle = L["Your own buttons"], icon = "icon-plus",
        cards = { CreateCustomIntroCard }, sync = SyncCustomCards },
    { key = "items", title = L["Items"], subtitle = L["Hiding, macros & using items"], icon = "icon-items",
        cards = { CreateUsingItemsCard, CreateMacrosCard, CreateHiddenCard } },
    { key = "bar", title = L["Bar"], subtitle = L["Position & layout"], icon = "icon-sort",
        cards = { CreateBarCard } },
    { key = "look", title = L["Look"], subtitle = L["Bar & restock panels"], icon = "icon-look",
        cards = { CreateLookCard, CreatePanelLookCard } },
    { key = "reminders", title = L["Reminders"], subtitle = L["Glows & low stock"], icon = "icon-clock",
        cards = { CreateGlowLookCard, CreateRemindersCard, CreateScrollOrderCard, CreateLowStockCard } },
    { key = "restock", title = L["Restock"], subtitle = L["Vendors & auction house"], icon = "icon-bag",
        cards = { CreateRestockCard, CreateReagentsCard, CreateAmmoCard, CreateRestockListCard } },
    { key = "profiles", title = L["Profiles"], subtitle = L["Setups for roles & characters"], icon = "icon-profile",
        cards = { CreateProfilesCard } },
}

local pages = {} -- [key] = { frame, scroll, content, cards, nav }
local currentPage = "buttons"
local newsCard -- "What's new", on top of whichever page is open (see CreateNewsCard)

-- Fits a page's cards to the window's width and stacks them. Returns the
-- height of all the cards.
local function LayoutPage(key)
    local page = pages[key]
    local width = window:GetWidth() - SIDEBAR_WIDTH - 1 - SCROLLBAR - 40
    local y = -20
    UpdateNewsDots()
    if newsCard then
        local news = ns.UnseenNews()
        newsCard:SetShown(#news > 0)
        if #news > 0 then
            newsCard:SetParent(page.content)
            newsCard:Fill(news)
            newsCard:Relayout(width)
            newsCard:ClearAllPoints()
            newsCard:SetPoint("TOPLEFT", page.content, "TOPLEFT", 20, y)
            y = y - newsCard:GetHeight() - 16
        end
    end
    for _, card in ipairs(page.cards) do
        if card.Relayout then
            card:Relayout(width)
        else
            card:SetWidth(width)
            LayoutCard(card)
        end
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", page.content, "TOPLEFT", 20, y)
        y = y - card:GetHeight() - 16
    end
    page.content:SetHeight(-y + 4)
    page.scroll.UpdateScrollBar()
    return -y + 4
end

local function SelectPage(key)
    currentPage = key
    ns.MarkPageSeen(key)
    for pageKey, page in pairs(pages) do
        local selected = pageKey == key
        page.frame:SetShown(selected)
        page.nav.selected:SetShown(selected)
        page.nav.accent:SetShown(selected)
        SetColor(page.nav.icon, selected and C.accent or C.muted)
        local color = selected and C.accent or C.text
        page.nav.title:SetTextColor(color[1], color[2], color[3])
        page.nav.newDot:SetShown(ns.PageIsNew(pageKey))
    end
    LayoutPage(key)
end

-- A sidebar entry: icon, title and a short subtitle. A long subtitle wraps
-- onto more lines and the entry grows to fit, like Pocket Goblin's.
local function CreateNavButton(parent, page, y)
    local nav = CreateFrame("Button", nil, parent)
    nav:SetPoint("TOPLEFT", 10, y)

    nav.selected = Rounded(nav, "BACKGROUND", C.accentDim)
    local hover = Rounded(nav, "BACKGROUND", { 1, 1, 1, 0.035 })
    hover:Hide()

    nav.accent = nav:CreateTexture(nil, "ARTWORK")
    nav.accent:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    nav.accent:SetSize(3, 30)
    nav.accent:SetPoint("LEFT")

    nav.icon = Icon(nav, page.icon, 20, C.muted)
    nav.icon:SetPoint("LEFT", 16, 0)

    nav.title = Text(nav, 15, C.text)
    nav.title:SetText(page.title)
    -- A gold dot while the page has news you haven't looked at.
    nav.newDot = Icon(nav, "circle", 7, C.gold)
    nav.newDot:SetPoint("LEFT", nav.title, "RIGHT", 6, 0)
    nav.newDot:Hide()
    local subtitle = Text(nav, 11, C.muted)
    subtitle:SetPoint("TOPLEFT", nav.title, "BOTTOMLEFT", 0, -4)
    subtitle:SetWidth(SIDEBAR_WIDTH - 20 - 56)
    subtitle:SetText(page.subtitle)

    -- Title and subtitle centred together, at least NAV_HEIGHT high.
    local textHeight = nav.title:GetStringHeight() + 4 + subtitle:GetStringHeight()
    local height = math.max(NAV_HEIGHT, math.ceil(textHeight) + 12)
    nav:SetSize(SIDEBAR_WIDTH - 20, height)
    nav.title:SetPoint("TOPLEFT", 48, -(height - textHeight) / 2)

    nav:SetScript("OnEnter", function() if currentPage ~= page.key then hover:Show() end end)
    nav:SetScript("OnLeave", function() hover:Hide() end)
    nav:SetScript("OnClick", function()
        hover:Hide()
        if SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
        SelectPage(page.key)
    end)
    return nav
end

-- "What's new" after an update: each release's points newest first, each
-- with a "Show me" link to its page, and "Got it" to put the card away
-- until the next release with news (ns.WHATS_NEW, in News.lua).
-- A small gold dot (the font has no bullet character), as Pocket Goblin's.
local BULLET = "|T" .. MEDIA .. "circle:7:7:0:0:32:32:0:32:0:32:240:176:61|t  "

local function CreateNewsCard(parent)
    local card = CreateCard(parent, L["What's new"], CARD_WIDTH)
    local headings, points = {}, {}
    local shownHeadings, shownPoints = 0, 0

    local index = 1 -- the update shown, 1 = the newest
    local gotIt = CreateButton(card, L["Got it"], 90, "primary")
    gotIt:SetScript("OnClick", function()
        ns.DismissNews()
        index = 1
        LayoutPage(currentPage)
    end)

    -- More than one update since you last looked: one at a time, newest
    -- first, so the card stays the size of one and fits the window.
    local count = Text(card, 12, C.muted)
    local function NavLink(label, step)
        local link = CreateFrame("Button", nil, card)
        link.label = Text(link, 12, C.accent)
        link.label:SetPoint("CENTER")
        link.label:SetText(label)
        link:SetSize(link.label:GetStringWidth() + 8, 18)
        link:SetScript("OnEnter", function(self) self.label:SetTextColor(C.accentHover[1], C.accentHover[2], C.accentHover[3]) end)
        link:SetScript("OnLeave", function(self) self.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
        link:SetScript("OnClick", function()
            index = index + step
            LayoutPage(currentPage)
        end)
        return link
    end
    local newer = NavLink(L["< Newer"], -1)
    local older = NavLink(L["Older >"], 1)
    older:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -18)
    count:SetPoint("RIGHT", older, "LEFT", -6, 0)
    newer:SetPoint("RIGHT", count, "LEFT", -6, 0)

    local function Heading(i)
        if not headings[i] then headings[i] = Text(card, 12, C.gold) end
        return headings[i]
    end

    -- Lights up a setting's row (or a whole card) in gold for a moment,
    -- then fades. As Pocket Goblin's.
    local function Flash(target, row)
        if not target.flash then
            local flash = target:CreateTexture(nil, "BACKGROUND", nil, 3)
            flash:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.16)
            local fade = flash:CreateAnimationGroup()
            local alpha = fade:CreateAnimation("Alpha")
            alpha:SetFromAlpha(1)
            alpha:SetToAlpha(0)
            alpha:SetStartDelay(1.2)
            alpha:SetDuration(1.2)
            fade:SetScript("OnFinished", function() flash:Hide() end)
            target.flash, target.flashFade = flash, fade
        end
        local flash = target.flash
        flash:ClearAllPoints()
        if row then
            flash:SetPoint("TOPLEFT", row.title, "TOPLEFT", -10, 8)
            flash:SetPoint("RIGHT", target, "RIGHT", -10, 0)
            flash:SetPoint("BOTTOM", row.desc or row.title, "BOTTOM", 0, -8)
        else
            flash:SetPoint("TOPLEFT", 2, -2)
            flash:SetPoint("BOTTOMRIGHT", -2, 2)
        end
        target.flashFade:Stop()
        flash:SetAlpha(1)
        flash:Show()
        target.flashFade:Play()
    end

    -- "Show me" on a point about a setting: scroll the page to its row or
    -- card (a little below the top) and light it up. Only ones shown.
    local function ShowSetting(pageKey, key)
        local page = pages[pageKey]
        for _, item in ipairs(newsDots) do
            local target, row = item[3], item[4]
            local anchor = row and row.title or target
            if item[2] == key and anchor:IsVisible() then
                local top, anchorTop = page.content:GetTop(), anchor:GetTop()
                if top and anchorTop then
                    page.scroll:SetVerticalScroll(math.max(0, math.min(page.scroll:GetVerticalScrollRange(),
                        top - anchorTop - (row and 60 or 20))))
                    page.scroll.UpdateScrollBar()
                end
                Flash(target, row)
                return
            end
        end
    end

    local function Point(i)
        if points[i] then return points[i] end
        local point = {}
        point.text = Text(card, 13, C.text)
        point.link = CreateFrame("Button", nil, card)
        point.link.label = Text(point.link, 12, C.accent)
        point.link.label:SetPoint("RIGHT")
        point.link.label:SetText(L["Show me"])
        point.link:SetSize(point.link.label:GetStringWidth() + 4, 18)
        point.link:SetScript("OnEnter", function(self) self.label:SetTextColor(C.accentHover[1], C.accentHover[2], C.accentHover[3]) end)
        point.link:SetScript("OnLeave", function(self) self.label:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
        point.link:SetScript("OnClick", function(self)
            if not (self.page and pages[self.page]) then return end
            SelectPage(self.page)
            local pageKey, setting = self.page, self.setting
            -- The page lays itself out as it's shown; positions are ready a frame later.
            if setting then C_Timer.After(0, function() ShowSetting(pageKey, setting) end) end
        end)
        points[i] = point
        return point
    end

    -- Puts the entries' text in place; Relayout positions it.
    function card:Fill(news)
        shownHeadings, shownPoints = 0, 0
        self.order = {}
        index = math.max(1, math.min(index, #news))
        local several = #news > 1
        count:SetText(several and L["%d of %d"]:format(index, #news) or "")
        newer:SetShown(several and index > 1)
        older:SetShown(several and index < #news)
        for _, entry in ipairs({ news[index] }) do
            shownHeadings = shownHeadings + 1
            local heading = Heading(shownHeadings)
            heading:SetText(L["Version %s"]:format(entry.version))
            self.order[#self.order + 1] = heading
            for _, info in ipairs(entry.points) do
                shownPoints = shownPoints + 1
                local point = Point(shownPoints)
                point.text:SetText(BULLET .. info.text)
                point.link.page = info.page
                point.link.setting = info.setting
                point.link:SetShown(info.page ~= nil)
                self.order[#self.order + 1] = point
            end
        end
        for i, heading in ipairs(headings) do heading:SetShown(i <= shownHeadings) end
        for i, point in ipairs(points) do
            point.text:SetShown(i <= shownPoints)
            if i > shownPoints then point.link:Hide() end
        end
    end

    function card:Relayout(width)
        self:SetWidth(width)
        local y = -52
        for _, item in ipairs(self.order or {}) do
            if item.text then -- a point, with its link on the right
                item.text:SetWidth(width - 40 - 90)
                item.text:ClearAllPoints()
                item.text:SetPoint("TOPLEFT", 28, y)
                item.link:ClearAllPoints()
                item.link:SetPoint("TOPRIGHT", self, "TOPRIGHT", -20, y + 2)
                y = y - item.text:GetStringHeight() - 8
            else -- a version heading
                item:ClearAllPoints()
                item:SetPoint("TOPLEFT", 20, y)
                y = y - item:GetStringHeight() - 8
            end
        end
        gotIt:ClearAllPoints()
        gotIt:SetPoint("TOPRIGHT", self, "TOPRIGHT", -20, y - 4)
        self:SetHeight(-y + 4 + gotIt:GetHeight() + 20)
    end
    return card
end

local function CreateWindow()
    window = CreateFrame("Frame", "FannyPackFrame", UIParent, "BackdropTemplate")
    local saved = ns.account.window
    if saved and saved.point then
        window:SetPoint(saved.point, UIParent, saved.relativePoint, saved.x, saved.y)
    else
        window:SetPoint("CENTER")
    end
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetResizable(true)
    if window.SetDontSavePosition then window:SetDontSavePosition(true) end -- saved by us instead
    window:EnableMouse(true)
    window:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    window:SetBackdropColor(unpack(C.bg))
    window:SetBackdropBorderColor(unpack(C.windowBorder))
    window:Hide()

    -- Escape closes only this window, not the game options behind it.
    -- Keyboard propagation can't be changed in combat, so Escape is
    -- ignored then.
    window:EnableKeyboard(true)
    window:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown() then return end
        if key == "ESCAPE" then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
            C_Timer.After(0, function()
                if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
            end)
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)

    CreateHeader()
    window:SetSize(saved and saved.width or WIDTH, saved and saved.height or MIN_HEIGHT)

    local sidebar = CreateFrame("Frame", nil, window)
    sidebar:SetPoint("TOPLEFT", 1, -HEADER_HEIGHT - 1)
    sidebar:SetPoint("BOTTOMLEFT", 1, 1)
    sidebar:SetWidth(SIDEBAR_WIDTH)
    local sidebarBg = sidebar:CreateTexture(nil, "BACKGROUND")
    sidebarBg:SetAllPoints()
    sidebarBg:SetColorTexture(unpack(C.sidebar))
    local sidebarLine = sidebar:CreateTexture(nil, "ARTWORK")
    sidebarLine:SetColorTexture(1, 1, 1, 0.06)
    sidebarLine:SetWidth(1)
    sidebarLine:SetPoint("TOPRIGHT")
    sidebarLine:SetPoint("BOTTOMRIGHT")

    -- Each page: its own scrolling column of cards, right of the sidebar.
    newsCard = CreateNewsCard(window)
    newsCard:Hide()
    local tallest, navY = 0, -8
    for _, info in ipairs(PAGES) do
        local frame = CreateFrame("Frame", nil, window)
        frame:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 0, 0)
        frame:SetPoint("BOTTOMRIGHT", -1, 1)
        frame:Hide()
        local scroll, content = CreateScrollArea(frame)
        scroll:SetPoint("TOPLEFT")
        scroll:SetPoint("BOTTOMRIGHT", -SCROLLBAR, 0)
        local cards = {}
        for _, create in ipairs(info.cards) do cards[#cards + 1] = create(content) end -- nil: not for your class
        local nav = CreateNavButton(sidebar, info, navY)
        navY = navY - nav:GetHeight() - NAV_SPACING
        local page = { frame = frame, scroll = scroll, content = content, cards = cards, nav = nav }
        pages[info.key] = page
        -- Pages whose cards come and go (custom buttons) sync before each layout.
        if info.sync then
            info.sync(page)
            updaters[#updaters + 1] = function() info.sync(page) end
        end
        tallest = math.max(tallest, LayoutPage(info.key))
    end
    MIN_HEIGHT = math.max(MIN_HEIGHT, HEADER_HEIGHT + 1 - navY)
    CreateResizeGrip()

    -- The saved size, or tall enough for the longest page, as far as the
    -- screen allows.
    local maxHeight = FitToScreen()
    if not (saved and saved.height) then
        window:SetHeight(math.min(HEADER_HEIGHT + 1 + tallest, maxHeight))
    end
    SelectPage(currentPage)

    window:SetScript("OnSizeChanged", function() LayoutPage(currentPage) end)
    window:SetScript("OnShow", function(self)
        if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
        FitToScreen() -- the screen or UI scale may have changed
        ns.RefreshWindow()
        SelectPage(currentPage) -- lays it out, and marks it seen
    end)
end

function ns.RefreshWindow()
    if not (window and window:IsShown()) then return end
    for _, update in ipairs(updaters) do update() end
    LayoutPage(currentPage) -- a card may have grown or shrunk (Hidden items)
end

-- show: true/false, or nil to toggle.
function ns.ToggleWindow(show)
    if not ns.db then return end
    if not window then CreateWindow() end
    if show == nil then show = not window:IsShown() end
    window:SetShown(show)
end

-- Opens the options at a custom button's card (from its right-click list,
-- or just after making it).
function ns.ShowCustomButton(key)
    ns.ToggleWindow(true)
    if not window:IsShown() then return end
    SelectPage("custom")
    -- Scrolled once the page has its new height.
    C_Timer.After(0, function()
        local card, page = customCards[key], pages.custom
        if not (card and page and card:IsVisible() and card:GetTop()) then return end
        local offset = page.content:GetTop() - card:GetTop() - 20
        page.scroll:SetVerticalScroll(math.max(0, math.min(page.scroll:GetVerticalScrollRange(), offset)))
        page.scroll.UpdateScrollBar()
    end)
end

------------------------------------------------------------------------
-- Copy window: text to select and copy, such as the debug report
------------------------------------------------------------------------

local copyWindow

local function CreateCopyWindow()
    copyWindow = CreateFrame("Frame", "FannyPackCopyWindow", UIParent, "BackdropTemplate")
    copyWindow:SetSize(640, 440)
    copyWindow:SetPoint("CENTER")
    copyWindow:SetFrameStrata("FULLSCREEN_DIALOG")
    copyWindow:SetToplevel(true)
    copyWindow:SetClampedToScreen(true)
    copyWindow:SetMovable(true)
    copyWindow:EnableMouse(true)
    copyWindow:RegisterForDrag("LeftButton")
    copyWindow:SetScript("OnDragStart", copyWindow.StartMoving)
    copyWindow:SetScript("OnDragStop", copyWindow.StopMovingOrSizing)
    copyWindow:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    copyWindow:SetBackdropColor(unpack(C.bg))
    copyWindow:SetBackdropBorderColor(unpack(C.windowBorder))
    tinsert(UISpecialFrames, "FannyPackCopyWindow") -- Escape closes it

    copyWindow.title = Text(copyWindow, 16, C.text)
    copyWindow.title:SetPoint("TOPLEFT", 20, -18)
    copyWindow.hint = Text(copyWindow, 12, C.muted)
    copyWindow.hint:SetPoint("TOPLEFT", copyWindow.title, "BOTTOMLEFT", 0, -6)
    copyWindow.hint:SetPoint("RIGHT", -56, 0)

    local close = CreateFrame("Button", nil, copyWindow)
    close:SetSize(32, 32)
    close:SetPoint("TOPRIGHT", -10, -10)
    local closeIcon = Icon(close, "icon-close", 18, C.muted)
    closeIcon:SetPoint("CENTER")
    close:SetScript("OnEnter", function() SetColor(closeIcon, C.text) end)
    close:SetScript("OnLeave", function() SetColor(closeIcon, C.muted) end)
    close:SetScript("OnClick", function() copyWindow:Hide() end)

    -- The text sits in a dark well. The text box is the scroll frame's own
    -- child with a fixed size (as in Pocket Goblin): a multi-line box
    -- without a height draws nothing. The mouse wheel scrolls it.
    local well = CreateFrame("Frame", nil, copyWindow)
    well:SetPoint("TOPLEFT", 20, -70)
    well:SetPoint("BOTTOMRIGHT", -20, 64)
    Rounded(well, "BACKGROUND", C.control)
    Rounded(well, "BORDER", C.controlBorder, "rounded-border")

    local scroll = CreateFrame("ScrollFrame", nil, well)
    scroll:SetPoint("TOPLEFT", 12, -10)
    scroll:SetPoint("BOTTOMRIGHT", -12, 10)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = self:GetVerticalScrollRange()
        self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40)))
    end)

    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetMaxLetters(100000)
    box:SetAutoFocus(false)
    box:SetWidth(640 - 40 - 24) -- the window minus the well's and the scroll frame's insets
    box:SetHeight(440 - 70 - 64 - 20)
    box:SetFontObject(ChatFontNormal)
    box:SetTextColor(C.text[1], C.text[2], C.text[3])
    box:SetScript("OnEscapePressed", function() copyWindow:Hide() end)
    -- Read only: typing puts the text back.
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            self:SetText(copyWindow.text)
            self:HighlightText()
        end
    end)
    -- A click in the text selects all of it again.
    box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    scroll:SetScrollChild(box)
    copyWindow.box = box

    local done = CreateButton(copyWindow, L["Close"], 110)
    done:SetPoint("BOTTOMRIGHT", -20, 18)
    done:SetScript("OnClick", function() copyWindow:Hide() end)
    copyWindow.copied = Text(copyWindow, 12, C.muted)
    copyWindow.copied:SetPoint("BOTTOMLEFT", 20, 28)
    copyWindow.copied:SetPoint("RIGHT", done, "LEFT", -12, 0)
end

-- Opens a window with text selected, ready for Ctrl+C.
function ns.ShowCopyWindow(title, text, hint)
    if not copyWindow then CreateCopyWindow() end
    copyWindow.text = text
    copyWindow.title:SetText(title)
    copyWindow.hint:SetText(hint or "")
    copyWindow.copied:SetText(L["Press Ctrl+C to copy (Cmd+C on a Mac)."])
    copyWindow:Show()
    copyWindow.box:SetText(text)
    copyWindow.box:SetFocus()
    copyWindow.box:HighlightText()
end

------------------------------------------------------------------------
-- Entry points: AddOns options panel and the minimap addon compartment
------------------------------------------------------------------------

if Settings and Settings.RegisterCanvasLayoutCategory then
    local panel = CreateFrame("Frame")

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Fanny Pack")

    local desc = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    desc:SetText(L["Settings are in the Fanny Pack window (/fannypack)."])

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(180, 24)
    open:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -12)
    open:SetText(L["Open Fanny Pack"])
    open:SetScript("OnClick", function() ns.ToggleWindow(true) end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Fanny Pack")
    Settings.RegisterAddOnCategory(category)
end

function FannyPack_OnAddonCompartmentClick()
    ns.ToggleWindow()
end

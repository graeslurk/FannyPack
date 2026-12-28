-- Gamepad navigation: the game's own, with gamepad mode on.

local ADDON_NAME, ns = ...

-- Whether the game's gamepad mode is on.
function ns.IsGamepadMode()
    return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() or false
end

------------------------------------------------------------------------
-- Panels beside the game's windows, as windows of their own
------------------------------------------------------------------------
-- In gamepad mode the triggers (LT and RT) move between the windows on
-- screen, left to right. Our panels beside the vendor and the auction house
-- join that list while they show (the game lets an addon add its frames to
-- it), so RT moves onto a panel, the D-pad between its buttons, and A clicks
-- them. B goes back to the game's window, and the game's LT and RT icons
-- show under the panel next in line, as under its own windows.
--
-- A panel is a child of the game's window, whose cursor would find the
-- panel's buttons too: right from the vendor's items would then land on the
-- panel instead of turning the page. Marked as a section of its own, the
-- panel is left out of the window's cursor.
--
-- The game's helpers run these out of combat only. Nothing here runs with
-- gamepad mode off.

do
    local panels = {} -- [panel] = { window =, default =, onFocus =, listed =, visited =, marked =, hints = }
    local retrying = false

    local function Manager()
        return GamepadMode and GamepadMode.FrameControlsManager
    end

    local function Usable()
        return ns.IsGamepadMode() and Manager() and SmartNavigation
            and SmartNavigation_MarkFrameSubSection and not InCombatLockdown()
    end

    local function InList(manager, frame)
        for _, shown in ipairs(manager.shownFrames or {}) do
            if shown == frame then return true end
        end
        return false
    end

    -- The visible buttons on frame and inside it.
    local function Buttons(frame, found)
        for _, child in ipairs({ frame:GetChildren() }) do
            if child:IsVisible() then
                if child:IsObjectType("Button") then found[#found + 1] = child end
                Buttons(child, found)
            end
        end
        return found
    end

    -- Of the panel's visible buttons, the one nearest to frame.
    local function Nearest(panel, frame)
        local x, y = frame:GetCenter()
        if not x then return nil end
        local best, bestDistance
        for _, button in ipairs(Buttons(panel, {})) do
            local bx, by = button:GetCenter()
            if bx then
                local distance = (bx - x) ^ 2 + (by - y) ^ 2
                if not best or distance < bestDistance then best, bestDistance = button, distance end
            end
        end
        return best
    end

    -- The game's LT or RT icon under the panel; made the first time it's needed.
    local TEMPLATES = { left = "FrameLeftJumpHintTemplate", right = "FrameRightJumpHintTemplate" }
    local function ShowHint(panel, which, show)
        local info = panels[panel]
        local hint = info.hints[which]
        if hint == nil and show then
            local ok, made = pcall(CreateFrame, "Frame", nil, panel, TEMPLATES[which])
            hint = ok and made or false
            info.hints[which] = hint
        end
        if hint then hint:SetShown(show) end
    end

    local function Mark(panel, info)
        if info.marked then return end
        info.marked = true
        SmartNavigation_MarkFrameSubSection(panel, panel:GetName() or tostring(panel))
        -- The window's cursor may have found the panel's buttons already.
        if SmartNavigation:GetActiveFrame() == info.window then
            SmartNavigation:RefreshButtonGroups(info.window)
        end
    end

    local Retry
    -- Puts the panel in the game's list of windows, after its window (so
    -- the game focuses that one first), without focusing it.
    local function Add(panel)
        local info = panels[panel]
        if info.listed or not panel:IsVisible() or not ns.IsGamepadMode() then return end
        local manager = Manager()
        if not Usable() or not manager.isUIFocused or not InList(manager, info.window) then
            Retry()
            return
        end
        Mark(panel, info)
        info.listed = true
        manager:FrameShown(panel, false, false)
    end

    Retry = function()
        if retrying then return end
        retrying = true
        C_Timer.After(0.5, function()
            retrying = false
            for panel in pairs(panels) do Add(panel) end
        end)
    end

    local function Remove(panel)
        local info = panels[panel]
        info.visited = nil
        if info.onFocus then info.onFocus(false) end
        ShowHint(panel, "left", false)
        ShowHint(panel, "right", false)
        -- In a fight the game skips it, hidden, until it's taken out after (below).
        if not info.listed or InCombatLockdown() then return end
        info.listed = nil
        local manager = Manager()
        if manager then manager:FrameHidden(panel) end
    end

    -- B: out of the list and straight back in, unfocused, so the game
    -- focuses its first window again.
    local function Back(panel)
        local manager = Manager()
        if not panels[panel].listed or not manager or InCombatLockdown() then return false end
        manager:FrameHidden(panel)
        manager:FrameShown(panel, false, false)
        return true
    end

    -- The first time the panel is focused while it shows, the cursor starts
    -- on its main button.
    local function OnFocus(panel)
        local info = panels[panel]
        if info.onFocus then info.onFocus(true) end
        if info.visited then return end
        info.visited = true
        local button = info.default and info.default()
        if button and button:IsVisible() then SmartNavigation:SetTargetButtonForFrame(panel, button) end
    end

    -- panel: a frame of ours beside window (the vendor's or the auction
    -- house's), and a child of it. default: returns the button the cursor
    -- starts on, or nil. onFocus(focused): shows whether the panel is
    -- focused, or nil.
    function ns.AddGamepadPanel(panel, window, default, onFocus)
        panels[panel] = { window = window, default = default, onFocus = onFocus, hints = {} }
        -- The game calls these on the windows in its list.
        panel.FocusGamepad = function() OnFocus(panel) end
        panel.UnfocusGamepad = function() if onFocus then onFocus(false) end end
        panel.SmartNavigationCloseHandler = function() return Back(panel) end
        panel.ShowLeftJumpHint = function() ShowHint(panel, "left", true) end
        panel.HideLeftJumpHint = function() ShowHint(panel, "left", false) end
        panel.ShowRightJumpHint = function() ShowHint(panel, "right", true) end
        panel.HideRightJumpHint = function() ShowHint(panel, "right", false) end

        local function Later() C_Timer.After(0, function() Add(panel) end) end
        panel:HookScript("OnShow", Later)
        panel:HookScript("OnHide", function() Remove(panel) end)
        if panel:IsVisible() then Later() end
    end

    -- After the panel changed: if the cursor was on a button that's gone
    -- now, it moves to the nearest one left.
    function ns.RefreshGamepadPanel(panel)
        local info = panels[panel]
        if not info or not info.listed or InCombatLockdown() or not SmartNavigation
            or SmartNavigation:GetActiveFrame() ~= panel then
            return
        end
        SmartNavigation:RefreshButtonGroups(panel)
        local current = SmartNavigation:GetCurrentButton()
        if current and not current:IsVisible() then
            local button = Nearest(panel, current) or (info.default and info.default())
            if button then SmartNavigation:SetTargetButtonForFrame(panel, button) end
        end
    end

    -- A line for the debug output.
    function ns.DebugGamepadPanels(add)
        local manager = Manager()
        local parts = {}
        for panel, info in pairs(panels) do
            parts[#parts + 1] = ("%s %s%s"):format(panel:GetName() or "?",
                info.listed and "listed" or (panel:IsVisible() and "waiting" or "hidden"),
                manager and manager.focusedFrame == panel and ", focused" or "")
        end
        table.sort(parts)
        add("Gamepad panels: %s", #parts > 0 and table.concat(parts, "; ") or "none yet")
    end

    local events = CreateFrame("Frame")
    events:RegisterEvent("PLAYER_REGEN_ENABLED")
    events:SetScript("OnEvent", function()
        for panel, info in pairs(panels) do
            if info.listed and not panel:IsVisible() then
                Remove(panel)
            else
                Add(panel)
            end
        end
    end)
end

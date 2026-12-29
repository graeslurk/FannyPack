-- Restocking at the auction house: a panel beside it with what you're short
-- on from your restock list, and from your class reagents and ammo when
-- they're on here too (see ns.AuctionWants). With Auctionator it searches for all of it
-- at once, or saves it as a shopping list; without, a click searches for
-- one item. Buying is left to Auctionator or the game's own windows.

local _, ns = ...
local L = ns.L

local C, Rounded, Text = ns.C, ns.Rounded, ns.Text
local P = ns.PANEL -- the panels' own colours (Restock.lua, ns.UpdatePanelLook)
local GetItemCount = C_Item.GetItemCount or GetItemCount

------------------------------------------------------------------------
-- What you bought that's still in the mail
------------------------------------------------------------------------

-- Auctions arrive by mail, so without this the panel would offer them again.
-- Saved per character: charDB.inMail[itemID] = { count, time }. What you
-- take out at a mailbox comes off, and after 30 days the mail is gone.
local MAIL_LASTS = 30 * 24 * 60 * 60
local atMailbox = false
local counts = {} -- [itemID] = how many you carried when last looked

function ns.InMail(itemID)
    local mail = ns.charDB.inMail and ns.charDB.inMail[itemID]
    if not mail then return 0 end
    if time() - mail.time > MAIL_LASTS then
        ns.charDB.inMail[itemID] = nil
        return 0
    end
    return mail.count
end

local function AddToMail(itemID, quantity)
    local inMail = ns.charDB.inMail or {}
    ns.charDB.inMail = inMail
    inMail[itemID] = { count = ns.InMail(itemID) + quantity, time = time() }
    counts[itemID] = GetItemCount(itemID)
end

-- Takes off what reached your bags since the last look, at a mailbox.
local function CheckMail()
    for itemID, mail in pairs(ns.charDB.inMail or {}) do
        local count = GetItemCount(itemID)
        local more = count - (counts[itemID] or count)
        counts[itemID] = count
        if atMailbox and more > 0 then
            mail.count = mail.count - more
            if mail.count <= 0 then ns.charDB.inMail[itemID] = nil end
        end
    end
end

------------------------------------------------------------------------
-- What you're short on
------------------------------------------------------------------------

-- How many of something you want to buy (0: none); see ns.AuctionWants.
local function Missing(want)
    return math.max(0, want.amount - want.carried - want.mail)
end

-- The same by item ID; nil if the panel doesn't offer it.
local function MissingOf(itemID)
    for _, want in ipairs((ns.AuctionWants())) do
        if want.itemID == itemID then return Missing(want) end
    end
end

-- What you have too few of, reagents and ammo first, then your list in its
-- order: { itemID, name, icon, quality, amount, carried, bank, mail,
-- missing, vendorPrice }. withBought: also those with enough in the mail,
-- which are missing 0. Also returns true while the game is still loading
-- some of them.
function ns.MissingItems(withBought)
    local wants, loading = ns.AuctionWants()
    local list = {}
    for _, want in ipairs(wants) do
        local itemID = want.itemID
        local missing, carried, mail = Missing(want), want.carried, want.mail
        if missing > 0 or withBought and mail > 0 then
            local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            if name then
                list[#list + 1] = {
                    itemID = itemID, name = name, icon = icon, quality = quality, amount = want.amount,
                    carried = carried, bank = math.max(0, GetItemCount(itemID, true) - GetItemCount(itemID)),
                    mail = mail, missing = missing, vendorPrice = ns.VendorPrice(itemID),
                }
            else
                C_Item.RequestLoadItemDataByID(itemID)
                loading = true
            end
        end
    end
    return list, loading
end

------------------------------------------------------------------------
-- Searching
------------------------------------------------------------------------

-- Auctionator's functions for other addons, or nil without it.
local function AuctionatorAPI()
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    return api and api.MultiSearchAdvanced and api.CreateShoppingList and api.ConvertToSearchString and api or nil
end

local function SearchTerms(items)
    local terms = {}
    for i, item in ipairs(items) do
        terms[i] = { searchString = item.name, isExact = true, quantity = item.missing }
    end
    return terms
end

-- Runs one of Auctionator's functions; says so if it can't.
local function Try(action, ...)
    local ok = pcall(action, ...)
    if not ok then ns.Print(L["Auctionator couldn't do that. Try again with the auction house open."]) end
    return ok
end

-- Searches for items in Auctionator's Shopping tab, or without it for the
-- first one in the game's own search.
local function Search(items)
    if #items == 0 then return end
    local api = AuctionatorAPI()
    if api then
        Try(api.MultiSearchAdvanced, "FannyPack", SearchTerms(items))
        return
    end
    -- The Buy tab first: showing it empties the search box.
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
    AuctionHouseFrame:GetCategoriesList():SetSelectedCategory(nil)
    AuctionHouseFrame.SearchBar:SetSearchText(items[1].name)
    AuctionHouseFrame.SearchBar:StartSearch()
end

-- Saves what you're short on as a shopping list in Auctionator, in place of
-- this character's last one. Its lists are shared by all your characters,
-- so the name says whose it is.
local function SaveShoppingList(items)
    local api = AuctionatorAPI()
    if not api or #items == 0 then return end
    local name = "FannyPack: " .. UnitName("player")
    local saved = Try(function()
        local strings = {}
        for i, term in ipairs(SearchTerms(items)) do strings[i] = api.ConvertToSearchString("FannyPack", term) end
        api.CreateShoppingList("FannyPack", name, strings)
    end)
    if saved then ns.Print(L["Saved as the shopping list \"%s\" in Auctionator."], name) end
end

------------------------------------------------------------------------
-- The amount in the buy windows
------------------------------------------------------------------------

-- Opening an item on your list, in the game's buy window or Auctionator's,
-- fills in how many you're missing instead of 1, however you found it.
-- Only the number: buying is still your click.

local opened -- the item just opened in the game's window, until its listings arrive

-- Once the listings are in, so the window works out the price and caps the
-- amount at what's for sale. Not if you've typed an amount meanwhile.
local function FillGameWindow()
    local display = AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay
    if not opened or not display:IsVisible() or not display.resultsLoaded then return end
    local itemID = opened
    opened = nil
    if display:GetItemID() ~= itemID or display:GetQuantitySelected() ~= 1 then return end
    local missing = MissingOf(itemID) or 0
    if missing > 1 then
        AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged, missing)
    end
end

-- afterBuying: its window keeps the amount you just bought, so a second
-- click would buy as many again. Down to what's still missing, or 1.
local function FillAuctionatorWindow(afterBuying)
    local frame = AuctionatorBuyCommodityFrame
    local box = frame and frame.DetailsContainer and frame.DetailsContainer.Quantity
    local missing = box and frame:IsVisible() and frame.expectedItemID and MissingOf(frame.expectedItemID)
    if missing and (missing > 0 or afterBuying) then box:SetNumber(math.max(1, missing)) end
end

local hookedGame, hookedAuctionator = false, false
local function HookBuyWindows()
    local buyFrame = AuctionHouseFrame and AuctionHouseFrame.CommoditiesBuyFrame
    if buyFrame and buyFrame.SetItemIDAndPrice and not hookedGame then
        hookedGame = true
        hooksecurefunc(buyFrame, "SetItemIDAndPrice", function(_, itemID) opened = itemID end)
    end
    if AuctionatorBuyCommodityFrame and not hookedAuctionator then
        hookedAuctionator = true
        -- It sets its own amount right after showing, so a moment later.
        AuctionatorBuyCommodityFrame:HookScript("OnShow", function()
            C_Timer.After(0, function() FillAuctionatorWindow(false) end)
        end)
    end
end

------------------------------------------------------------------------
-- The panel beside the auction house
------------------------------------------------------------------------

local WIDTH = 300
local ROW_HEIGHT = 42 -- taller when a line's text wraps
local TEXT_LEFT = 36 -- where a line's text starts, after its icon
local TEXT_WIDTH = WIDTH - 16 - TEXT_LEFT - 54 -- up to the number missing

local panel
local rows = {}
local open, dismissed = false, false -- dismissed: closed with the X, for this visit
local bought = false -- whether you've bought something this visit
local loadTries = 0

local function CreateRow()
    local row = CreateFrame("Button", nil, panel)
    local hover = Rounded(row, "BACKGROUND", { 1, 1, 1, 0.045 })
    hover:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", 6, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.missing = Text(row, 14, C.text)
    row.missing:SetPoint("RIGHT", -8, 0)
    row.missing:SetJustifyH("RIGHT")
    row.check = row:CreateTexture(nil, "ARTWORK") -- instead of the number, once you've bought enough
    row.check:SetTexture("Interface\\AddOns\\FannyPack\\Media\\icon-check")
    row.check:SetSize(18, 18)
    row.check:SetPoint("RIGHT", -8, 0)
    ns.OnPanelLook(function() ns.SetColor(row.check, P.accent) end)
    row.name = Text(row, 12, C.text)
    row.name:SetWidth(TEXT_WIDTH)
    row.have = Text(row, 11, C.muted)
    row.have:SetWidth(TEXT_WIDTH)
    row.have:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.vendor = Text(row, 11, C.muted) -- what a vendor last asked, to compare
    row.vendor:SetWidth(TEXT_WIDTH)
    row.vendor:SetPoint("TOPLEFT", row.have, "BOTTOMLEFT", 0, -2)

    row:SetScript("OnClick", function(self) Search({ self.item }) end)
    row:SetScript("OnEnter", function(self)
        hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.item.itemID)
        GameTooltip:AddLine(L["Click to search for it."], P.accent[1], P.accent[2], P.accent[3], true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        hover:Hide()
        GameTooltip_Hide()
    end)
    return row
end

-- Fills in a row, and makes it as tall as its text needs. Returns the height.
local function UpdateRow(row, item)
    row.item = item
    row.icon:SetTexture(item.icon)
    row.name:SetText(item.name)
    local color = ITEM_QUALITY_COLORS[item.quality or 1] or ITEM_QUALITY_COLORS[1]
    row.name:SetTextColor(color.r, color.g, color.b)
    local done = item.missing == 0
    row.missing:SetText(item.missing)
    row.missing:SetShown(not done)
    row.check:SetShown(done)
    row.icon:SetAlpha(done and 0.5 or 1)
    row.name:SetAlpha(done and 0.5 or 1)
    local have = L["You have %d of %d"]:format(item.carried, item.amount)
    if item.mail > 0 then have = have .. ", " .. L["%d in the mail"]:format(item.mail) end
    if item.bank > 0 then have = have .. ", " .. L["%d in the bank"]:format(item.bank) end
    row.have:SetText(have)
    local price = item.vendorPrice and math.floor(item.vendorPrice + 0.5)
    row.vendor:SetText(price and price > 0 and L["At a vendor: %s each"]:format(GetMoneyString(price, true)) or "")
    row.vendor:SetShown(price ~= nil and price > 0)

    local textHeight = row.name:GetStringHeight() + 4 + row.have:GetStringHeight()
    if row.vendor:IsShown() then textHeight = textHeight + 2 + row.vendor:GetStringHeight() end
    local height = math.max(ROW_HEIGHT, textHeight + 14)
    row:SetHeight(height)
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", TEXT_LEFT, -(height - textHeight) / 2)
    return height
end

local function CreatePanel()
    panel = ns.CreateSidePanel("FannyPackAuctionPanel", AuctionHouseFrame, WIDTH, L["Restock"], function()
        dismissed = true
    end)
    panel.rows = rows
    panel:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 6, 0)
    panel.search = ns.CreatePanelButton(panel, L["Search for all"], WIDTH - 24)
    panel.search:SetScript("OnClick", function() Search((ns.MissingItems())) end)
    panel.save = ns.CreateButton(panel, L["Save as shopping list"], WIDTH - 24)
    panel.save:SetScript("OnClick", function() SaveShoppingList((ns.MissingItems())) end)
    panel.save:SetPoint("BOTTOM", 0, 12)
    panel.search:SetPoint("BOTTOM", panel.save, "TOP", 0, 8)
    panel.note = Text(panel, 11, C.muted)
    panel.note:SetText(L["Click an item to search for it."])
    panel.note:SetPoint("BOTTOMLEFT", 14, 12)

    -- In gamepad mode, a window of its own (Gamepad.lua), with the cursor
    -- starting on Search for all (with Auctionator) or the first item.
    ns.AddGamepadPanel(panel, AuctionHouseFrame, function()
        if panel.search:IsVisible() and panel.search:IsEnabled() then return panel.search end
        return rows[1]
    end, panel.SetGamepadFocus)
end

-- Redraws the panel from your bags and list as they are now.
function ns.RefreshAuction()
    if not ns.charDB then return end
    CheckMail()
    if open then HookBuyWindows() end
    if not open or dismissed or not AuctionHouseFrame then
        if panel then panel:Hide() end
        return
    end
    local items, loading = ns.MissingItems(true)
    local missing = 0
    for _, item in ipairs(items) do
        if item.missing > 0 then missing = missing + 1 end
    end
    if loading and loadTries < 10 then -- some item text arrives without an event
        loadTries = loadTries + 1
        C_Timer.After(0.5, ns.RefreshAuction)
    end
    -- With only checkmarks left it stays for this visit, and is gone the next.
    if #items == 0 or missing == 0 and not bought then
        if panel then panel:Hide() end
        return
    end

    if not panel then CreatePanel() end
    local y = ns.SIDE_PANEL_HEADER
    for i, item in ipairs(items) do
        local row = rows[i] or CreateRow()
        rows[i] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 8, -y)
        row:SetPoint("TOPRIGHT", -8, -y)
        y = y + UpdateRow(row, item)
        row:Show()
    end
    for i = #items + 1, #rows do rows[i]:Hide() end

    local auctionator = AuctionatorAPI() ~= nil
    panel.search:SetEnabled(missing > 0)
    panel.save:SetEnabled(missing > 0)
    panel.search:SetShown(auctionator)
    panel.save:SetShown(auctionator)
    panel.note:SetShown(not auctionator)
    panel:SetHeight(y + (auctionator and 32 + 8 + 32 + 22 or 36))
    ns.UpdatePanelLook()
    panel:Show()    ns.RefreshGamepadPanel(panel)
end

-- What you've confirmed buying, until the server answers: { itemID, quantity }.
-- The answer doesn't say what it's about, and COMMODITY_PURCHASED, which by
-- the documentation does, never comes. The game's window and Auctionator
-- both buy through this function.
local buying
hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, quantity)
    buying = { itemID = itemID, quantity = quantity }
end)

local events = CreateFrame("Frame")
events:RegisterEvent("AUCTION_HOUSE_SHOW")
events:RegisterEvent("AUCTION_HOUSE_CLOSED")
events:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED")
events:RegisterEvent("COMMODITY_PURCHASE_FAILED")
events:RegisterEvent("COMMODITY_SEARCH_RESULTS_RECEIVED")
events:RegisterEvent("MAIL_SHOW")
events:RegisterEvent("MAIL_CLOSED")
events:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_SHOW" then
        buying = nil
        open, dismissed, bought, loadTries = true, false, false, 0
    elseif event == "AUCTION_HOUSE_CLOSED" then
        open = false
    elseif event == "COMMODITY_PURCHASE_FAILED" then
        buying = nil
        return
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
        if not buying then return end
        AddToMail(buying.itemID, buying.quantity)
        buying = nil
        bought = true
        C_Timer.After(0.1, function() FillAuctionatorWindow(true) end)
    elseif event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
        if opened then C_Timer.After(0, FillGameWindow) end -- after the window has taken them in
        return
    elseif event == "MAIL_SHOW" then
        CheckMail() -- what you carry before taking anything
        atMailbox = true
        return
    elseif event == "MAIL_CLOSED" then
        -- The last items may still be on their way to your bags.
        C_Timer.After(1, function()
            CheckMail()
            atMailbox = false
        end)
        return
    end
    C_Timer.After(0.1, ns.RefreshAuction) -- the auction window opens on the same event
end)

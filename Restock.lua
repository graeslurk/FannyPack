-- Restocking at vendors: buttons and class reagents can have an amount to
-- carry ("Amount to carry", on the Restock page). At a vendor that sells
-- something you're short on, a panel beside the vendor window lists what it
-- would buy and what that costs. Nothing is bought until you click.

local _, ns = ...
local L = ns.L

local C, SetColor, Rounded, Text = ns.C, ns.SetColor, ns.Rounded, ns.Text
local P = ns.PANEL -- the panels' own colours (see ns.UpdatePanelLook)

local MOST, MOST_AMMO, MOST_LISTED = 200, 4000, 9999 -- the highest amounts to carry
local LAST_BAG = NUM_BAG_SLOTS or 4 -- without the reagent bag, which takes no food or potions
local GetItemCount = C_Item.GetItemCount or GetItemCount

-- For this vendor visit, by itemID:
local skipped = {} -- true: unticked
local adjusted = {} -- how many to buy, set with the line's - and +
local done = {} -- true: bought what you asked for, so it isn't offered again

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------

-- What vendors always have. The rest is crafted, looted or conjured, or
-- sold by a few vendors in ones and twos, like potions.
local SOLD = { food = true, drink = true, pet = true }

-- Whether a button can have an amount to restock to: the ones above, and
-- your own buttons, which can hold anything.
function ns.CanRestock(kind)
    return SOLD[kind.key] or kind.custom or false
end

-- The reagents of each class's spells that vendors sell, from Forever's
-- game data. key: what the amount is saved under. Each rank: an item and
-- the spells that use it; you get the one for the highest rank you know,
-- so a druid's Rebirth seeds change as you level and the amount stays.
-- untilSpell: not needed any more once you know that one. level: for
-- poison ingredients, from your level instead, as several poisons use them.
-- step: how far - and + go in the options. Light Feathers, Fish Oil, Shiny
-- Fish Scales and Blinding Powder aren't here: no vendor has them.
local REAGENTS = {
    MAGE = {
        { key = "teleportRune", ranks = { { 17031, 3561, 3562, 3563, 3565, 3566, 3567, 1297659 } } },
        { key = "portalRune", ranks = { { 17032, 10059, 11416, 11417, 11418, 11419, 11420 } } },
        { key = "arcanePowder", ranks = { { 17020, 23028 } } },
    },
    SHAMAN = {
        { key = "ankh", ranks = { { 17030, 20608, 21169 } } },
    },
    PRIEST = {
        { key = "holyCandle", ranks = { { 17028, 21562 } }, untilSpell = 21564 },
        { key = "sacredCandle", ranks = { { 17029, 21564, 27681, 27683 } } },
    },
    DRUID = {
        { key = "rebirthSeed", ranks = {
            { 17034, 20484 }, { 17035, 20739 }, { 17036, 20742 }, { 17037, 20747 }, { 17038, 20748 },
        } },
        { key = "giftReagent", ranks = { { 17021, 21849 }, { 17026, 21850 } } },
    },
    PALADIN = {
        { key = "symbolOfKings", ranks = { { 21177, 25782, 25894, 25898, 25916, 25918 } }, step = 20 }, -- sold in twenties
        { key = "symbolOfDivinity", ranks = { { 17033, 19752 } } },
    },
    WARLOCK = {
        { key = "infernalStone", ranks = { { 5565, 1122 } } },
        { key = "demonicFigurine", ranks = { { 16583, 18540 } } },
    },
    ROGUE = {
        { key = "flashPowder", ranks = { { 5140, 1856, 1857 } } },
        { key = "dustOfDecay", ranks = { { 2928 } }, level = 20 },
        { key = "essenceOfPain", ranks = { { 2930 } }, level = 20 },
        { key = "deathweed", ranks = { { 5173 } }, level = 30 },
        { key = "dustOfDeterioration", ranks = { { 8924 } }, level = 36 },
        { key = "essenceOfAgony", ranks = { { 8923 } }, level = 48 },
        { key = "emptyVial", ranks = { { 3371 } }, level = 20 },
        { key = "leadedVial", ranks = { { 3372 } }, level = 28 },
        { key = "crystalVial", ranks = { { 8925 } }, level = 44 },
    },
}

-- Every reagent item of every class, for remembering vendor prices.
local REAGENT_ITEMS = {}
for _, reagents in pairs(REAGENTS) do
    for _, reagent in ipairs(reagents) do
        for _, rank in ipairs(reagent.ranks) do REAGENT_ITEMS[rank[1]] = true end
    end
end

local function IsKnown(spellID)
    local Check = IsPlayerSpell or (C_SpellBook and C_SpellBook.IsSpellKnown)
    return Check ~= nil and Check(spellID) or false
end

-- The item a reagent stands for now, or nil if you don't need it (yet).
local function ReagentItem(reagent)
    if reagent.level then return UnitLevel("player") >= reagent.level and reagent.ranks[1][1] or nil end
    if reagent.untilSpell and IsKnown(reagent.untilSpell) then return nil end
    for i = #reagent.ranks, 1, -1 do
        local rank = reagent.ranks[i]
        for j = 2, #rank do
            if IsKnown(rank[j]) then return rank[1] end
        end
    end
end

-- Ammo: arrows or bullets, whichever your ranged weapon takes. Both share
-- one amount, saved as "ammo". Hunters, warriors and rogues can shoot bows,
-- crossbows and guns; with a thrown weapon or none there's nothing to buy.
local PROJECTILE = Enum.ItemClass and Enum.ItemClass.Projectile or 6
local WEAPON = Enum.ItemClass and Enum.ItemClass.Weapon or 2
local ARROW, BULLET = 2, 3 -- projectile subclasses
local AMMO_FOR = { [2] = ARROW, [18] = ARROW, [3] = BULLET } -- by weapon subclass: bows, crossbows, guns
local RANGED_SLOT = 18
local AMMO_BUNDLE = 200 -- as vendors sell it
local AMMO_LOOKS = {
    [ARROW] = { name = L["Arrows"], item = 2512 }, -- Rough Arrow, for its icon
    [BULLET] = { name = L["Bullets"], item = 2516 }, -- Light Shot
}

local AMMO_CLASSES = { HUNTER = true, WARRIOR = true, ROGUE = true }

function ns.UsesAmmo()
    return AMMO_CLASSES[select(2, UnitClass("player"))] == true
end

-- ARROW or BULLET, or nil without a ranged weapon that takes either.
local function AmmoType()
    local itemID = GetInventoryItemID("player", RANGED_SLOT)
    if not itemID then return nil end
    local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
    return classID == WEAPON and AMMO_FOR[subClassID] or nil
end

-- The best ammo of a type that the vendor sells and you can use, as an
-- entry for a line; nil if there's none. Also returns true while the game
-- is still loading some of it.
local function AmmoToBuy(ammoType, goods, itemIDs)
    local best, loading
    for _, itemID in ipairs(itemIDs) do
        local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
        if classID == PROJECTILE and subClassID == ammoType and goods[itemID].usable then
            local name, _, quality, itemLevel, minLevel, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
            if not name then
                C_Item.RequestLoadItemDataByID(itemID)
                loading = true
            elseif (minLevel or 0) <= UnitLevel("player") and (not best or itemLevel > best.itemLevel) then
                best = { itemID = itemID, name = name, quality = quality, icon = icon, itemLevel = itemLevel }
            end
        end
    end
    return best, loading
end

-- How much ammo of a type you carry that's at least as good as an entry.
local function AmmoCarried(ammoType, entry)
    local total = 0
    for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(info.itemID)
                if classID == PROJECTILE and subClassID == ammoType
                    and (select(4, C_Item.GetItemInfo(info.itemID)) or 0) >= entry.itemLevel then
                    total = total + info.stackCount
                end
            end
        end
    end
    return total
end

-- How much ammo of a type at least as good as an entry is in the mail,
-- bought at the auction house (ns.InMail).
local function AmmoInMail(ammoType, entry)
    local total = 0
    for itemID in pairs(ns.charDB.inMail or {}) do
        local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(itemID)
        if classID == PROJECTILE and subClassID == ammoType
            and (select(4, C_Item.GetItemInfo(itemID)) or 0) >= entry.itemLevel then
            total = total + ns.InMail(itemID)
        end
    end
    return total
end

-- The best ammo seen at a vendor, per type, so the auction house knows what
-- to look for: charDB.ammoSeen[ARROW or BULLET] = { itemID, itemLevel }.
local function SeeAmmo(ammoType, entry)
    ns.charDB.ammoSeen = ns.charDB.ammoSeen or {}
    local seen = ns.charDB.ammoSeen[ammoType]
    if not seen or entry.itemLevel >= seen.itemLevel then
        ns.charDB.ammoSeen[ammoType] = { itemID = entry.itemID, itemLevel = entry.itemLevel }
    end
end

-- The ammo to look for at the auction house: the best you can use of what
-- you carry and what a vendor last offered you. nil without either; also
-- returns true while the game is still loading some of it.
local function AuctionAmmo(ammoType)
    if not ammoType then return nil end
    local best, loading
    local function Consider(itemID)
        local name, _, quality, itemLevel, minLevel, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
        if not name then
            C_Item.RequestLoadItemDataByID(itemID)
            loading = true
        elseif (minLevel or 0) <= UnitLevel("player") and (not best or itemLevel > best.itemLevel) then
            best = { itemID = itemID, name = name, quality = quality, icon = icon, itemLevel = itemLevel }
        end
    end
    local seen = ns.charDB.ammoSeen and ns.charDB.ammoSeen[ammoType]
    if seen then Consider(seen.itemID) end
    for bag = 0, LAST_BAG do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local _, _, _, _, _, classID, subClassID = C_Item.GetItemInfoInstant(info.itemID)
                if classID == PROJECTILE and subClassID == ammoType then Consider(info.itemID) end
            end
        end
    end
    return best, loading
end

-- The ammo row for the options: { key, name, icon, step }.
function ns.AmmoRow()
    local ammoType = AmmoType()
    local looks = AMMO_LOOKS[ammoType or ARROW]
    return {
        key = "ammo",
        name = ammoType and looks.name or L["Arrows or bullets"],
        icon = select(5, C_Item.GetItemInfoInstant(looks.item)),
        step = AMMO_BUNDLE,
    }
end

-- Whether your class has reagents at all.
function ns.HasReagents()
    return REAGENTS[select(2, UnitClass("player"))] ~= nil
end

-- The reagents your spells use now: { key, itemID, step }.
function ns.Reagents()
    local list = {}
    for _, reagent in ipairs(REAGENTS[select(2, UnitClass("player"))] or {}) do
        local itemID = ReagentItem(reagent)
        if itemID then list[#list + 1] = { key = reagent.key, itemID = itemID, step = reagent.step } end
    end
    return list
end

-- The most of a button's items, or of a reagent, to carry; 0: it isn't restocked.
function ns.RestockTo(key)
    return ns.db.restock[key] or 0
end

-- After a change of the amounts: offer everything afresh.
local function AmountsChanged()
    wipe(adjusted)
    wipe(done)
    ns.RefreshRestock()
    ns.RefreshAuction()
end

function ns.SetRestockTo(key, value)
    value = math.max(0, math.min(key == "ammo" and MOST_AMMO or MOST, value))
    ns.db.restock[key] = value > 0 and value or nil
    AmountsChanged()
end

-- Each card on the Restock page has a switch: "buttons", "reagents", "ammo"
-- and "list". Off keeps the amounts but offers nothing. The list's is this
-- character's, like the list itself.
function ns.RestockOn(group)
    if group == "list" then return not ns.charDB.restockListOff end
    return not ns.db.restockOff[group]
end

function ns.SetRestockOn(group, value)
    local off = not value or nil
    if group == "list" then
        ns.charDB.restockListOff = off
    else
        ns.db.restockOff[group] = off
    end
    AmountsChanged()
    ns.RefreshWindow() -- dims the amounts
end

-- Reagents and ammo can be on the auction house panel too ("At the auction
-- house too" on their cards), as long as their card is on.
function ns.RestockAtAuction(group)
    if group == "reagents" and not ns.HasReagents() or group == "ammo" and not ns.UsesAmmo() then return false end
    return ns.RestockOn(group) and ns.db.restockAuction[group] == true
end

function ns.SetRestockAtAuction(group, value)
    ns.db.restockAuction[group] = value and true or nil
    AmountsChanged()
end

-- Your own list of anything else to keep stocked, for this character only,
-- in the order you added them: { itemID, amount }. Vendors that sell one
-- offer it, and the auction house lists what you're short on (Auction.lua).
function ns.RestockList()
    ns.charDB.restockList = ns.charDB.restockList or {}
    return ns.charDB.restockList
end

local function Listed(itemID)
    for i, item in ipairs(ns.RestockList()) do
        if item.itemID == itemID then return item, i end
    end
end

-- Adds an item, at a first amount to change from. Returns true, or false
-- and why not.
function ns.AddListedItem(itemID)
    itemID = tonumber(itemID)
    if not itemID or not C_Item.GetItemInfoInstant(itemID) then
        return false, L["Couldn't find that item. Drag it here from your bags, or Shift-click it."]
    end
    if Listed(itemID) then return false, L["It's already on your list."] end
    C_Item.RequestLoadItemDataByID(itemID) -- named in the options once it arrives
    local stack = select(8, C_Item.GetItemInfo(itemID)) or 5
    table.insert(ns.RestockList(), { itemID = itemID, amount = math.max(1, math.min(5, stack)) })
    AmountsChanged()
    return true
end

function ns.RemoveListedItem(itemID)
    local _, i = Listed(itemID)
    if i then table.remove(ns.RestockList(), i) end
    AmountsChanged()
end

function ns.SetListedAmount(itemID, amount)
    local item = Listed(itemID)
    if not item then return end
    item.amount = math.max(1, math.min(MOST_LISTED, math.floor(amount)))
    AmountsChanged()
end

-- The money restocking leaves you with, in copper.
function ns.SetRestockKeep(copper)
    ns.db.restockKeep = math.max(0, math.floor(copper))
    ns.RefreshRestock()
end

------------------------------------------------------------------------
-- What to buy
------------------------------------------------------------------------

-- Vendors sell these in steps of about ten levels. One whose best is
-- further below you than this only has food you've outgrown.
local OUTGROWN_LEVELS = 15
local OUTGROWS = { food = true, drink = true }

-- What vendors last asked for one of an item, in copper, shared by all
-- your characters: account.vendorPrices[itemID]. Only reagents, ammo and
-- what's on your list, the things the auction house panel shows.
local function RememberPrice(itemID, price, stack)
    local classID = select(6, C_Item.GetItemInfoInstant(itemID))
    if not (REAGENT_ITEMS[itemID] or classID == PROJECTILE or Listed(itemID)) then return end
    ns.account.vendorPrices = ns.account.vendorPrices or {}
    ns.account.vendorPrices[itemID] = price / stack
end

function ns.VendorPrice(itemID)
    return ns.account.vendorPrices and ns.account.vendorPrices[itemID]
end

-- What the vendor sells for plain gold: [itemID] = { index, itemID, price,
-- stack, available, usable }, and the item IDs in the vendor's order.
-- price: for a bundle of stack items. available: nil if there's no limit.
local function VendorGoods()
    local goods, itemIDs = {}, {}
    for index = 1, GetMerchantNumItems() do
        local info = C_MerchantFrame.GetItemInfo(index)
        local itemID = GetMerchantItemID(index)
        if info and itemID and info.isPurchasable and not info.hasExtendedCost and not info.currencyID
            and info.price > 0 and info.numAvailable ~= 0 and not goods[itemID] then
            goods[itemID] = {
                index = index,
                itemID = itemID,
                price = info.price,
                stack = math.max(1, info.stackCount),
                usable = info.isUsable,
            }
            if info.numAvailable >= 0 then -- limited stock; at least a bundle, in whole ones
                local good = goods[itemID]
                good.available = math.max(1, math.floor(info.numAvailable / good.stack)) * good.stack
            end
            itemIDs[#itemIDs + 1] = itemID
            RememberPrice(itemID, info.price, goods[itemID].stack)
        end
    end
    return goods, itemIDs
end

-- The vendor's item for a button: the one you picked by hand, or the best
-- you can use. nil if there's none worth buying.
local function ItemToBuy(key, list, goods)
    local chosen = ns.charDB.chosen[key]
    for _, entry in ipairs(list) do
        local usable = entry.usable and (key == "pet" or goods[entry.itemID].usable)
        if chosen then
            if entry.itemID == chosen then return usable and entry or nil end
        elseif usable then
            if key == "pet" and entry.rank ~= 1 then return nil end -- too low to keep it happy
            if OUTGROWS[key] and UnitLevel("player") - entry.level > OUTGROWN_LEVELS then return nil end
            return entry
        end
    end
end

-- How many you carry that do the button's job at least as well as the item
-- (or of the item itself, if you picked it by hand).
local function Carried(key, entry)
    if ns.charDB.chosen[key] then return GetItemCount(entry.itemID) end
    local total = 0
    for _, other in ipairs(ns.items[key] or {}) do
        if ns.IsAsGood(key, other, entry) then total = total + GetItemCount(other.itemID) end
    end
    return total
end

-- The vendor's item for each button, as a function of the button's key.
-- With "Pet shares your food" on, of equally good foods you get one your
-- pet eats too, and your pet gets that one rather than food of its own.
local function Chooser(lists, goods)
    local eaten = {} -- [itemID] = the pet's entry for food that keeps it happy
    if ns.db.petSharesFood then
        for _, entry in ipairs(lists.pet or {}) do
            if entry.usable and entry.rank == 1 then eaten[entry.itemID] = entry end
        end
    end

    local function Choose(key)
        local entry = lists[key] and ItemToBuy(key, lists[key], goods)
        if not ns.db.petSharesFood or ns.charDB.chosen[key] then return entry end
        if key == "food" and entry and not eaten[entry.itemID] then
            for _, other in ipairs(lists.food) do
                if eaten[other.itemID] and goods[other.itemID].usable and ns.IsAsGood("food", other, entry) then
                    return other
                end
            end
        elseif key == "pet" then
            local food = Choose("food")
            if food and eaten[food.itemID] then return eaten[food.itemID] end
            if ns.SharedPetFood() then return nil end -- it already eats what you carry
        end
        return entry
    end
    return Choose
end

-- Everything you're short on that this vendor sells, in bar order, then
-- your reagents or ammo, then your own list. Each: { key, itemID, name, icon, quality, index, price,
-- stack, available, target, carried, wanted }. Also returns true while the
-- game is still loading some of the items.
function ns.RestockLines()
    local any = #ns.RestockList() > 0
    for _, amount in pairs(ns.db.restock) do any = any or amount > 0 end
    if not any then return {}, false end

    local goods, itemIDs = VendorGoods()
    local lists, loading = ns.RankItems(itemIDs)
    local Choose = Chooser(lists, goods)
    local lines, byItem = {}, {}
    local function Add(key, entry, target, carried)
        if done[entry.itemID] then return end
        local good = goods[entry.itemID]
        -- Whole bundles, as many as fit under the amount: with 14 of 20
        -- and sold in fives, 5 rather than 10.
        local wanted = math.floor((target - carried) / good.stack) * good.stack
        if good.available then wanted = math.min(wanted, good.available) end
        local line = byItem[entry.itemID]
        if not line and wanted > 0 then
            line = {
                itemID = entry.itemID, name = entry.name, icon = entry.icon, quality = entry.quality,
                index = good.index, price = good.price, stack = good.stack, available = good.available,
                wanted = 0,
            }
            byItem[entry.itemID] = line
            lines[#lines + 1] = line
        end
        -- Jerky for you and your pet: one pile, for whichever is shorter.
        if line and wanted > line.wanted then
            line.key, line.target, line.carried, line.wanted = key, target, carried, wanted
        end
    end

    for _, key in ipairs(ns.RestockOn("buttons") and ns.Order() or {}) do
        local target = ns.RestockTo(key)
        local entry = target > 0 and ns.IsAvailable(key) and ns.CanRestock(ns.KIND_BY_KEY[key]) and Choose(key)
        if entry then Add(key, entry, target, Carried(key, entry)) end
    end
    -- One item, if it's sold here.
    local function AddItem(key, itemID, target, carried)
        if target == 0 or not goods[itemID] then return end
        local name, _, quality, _, _, _, _, _, _, icon = C_Item.GetItemInfo(itemID)
        if name then
            Add(key, { itemID = itemID, name = name, quality = quality, icon = icon }, target, carried)
        else
            C_Item.RequestLoadItemDataByID(itemID)
            loading = true
        end
    end
    for _, reagent in ipairs(ns.RestockOn("reagents") and ns.Reagents() or {}) do
        AddItem(reagent.key, reagent.itemID, ns.RestockTo(reagent.key),
            GetItemCount(reagent.itemID) + ns.InMail(reagent.itemID))
    end
    local ammo, ammoType = ns.UsesAmmo() and ns.RestockOn("ammo") and ns.RestockTo("ammo") or 0, AmmoType()
    if ammo > 0 and ammoType then
        local entry, ammoLoading = AmmoToBuy(ammoType, goods, itemIDs)
        if entry then
            SeeAmmo(ammoType, entry)
            Add("ammo", entry, ammo, AmmoCarried(ammoType, entry) + AmmoInMail(ammoType, entry))
        end
        loading = loading or ammoLoading or false
    end
    for _, item in ipairs(ns.RestockOn("list") and ns.RestockList() or {}) do
        AddItem("list", item.itemID, item.amount, GetItemCount(item.itemID) + ns.InMail(item.itemID))
    end
    for _, line in ipairs(lines) do line.wanted = adjusted[line.itemID] or line.wanted end
    return lines, loading
end

-- What the auction house panel can offer (Auction.lua): your reagents and
-- ammo when they're on there too, then your own list. Each: { itemID,
-- amount, carried, mail }; an item on two of them shows once, at the larger
-- amount. Also returns true while the game is still loading some of it.
function ns.AuctionWants()
    local wants, byItem, loading = {}, {}, false
    local function Want(itemID, amount, carried, mail)
        if amount <= 0 then return end
        local want = byItem[itemID]
        if want then
            want.amount = math.max(want.amount, amount)
            return
        end
        want = { itemID = itemID, amount = amount, carried = carried, mail = mail }
        byItem[itemID] = want
        wants[#wants + 1] = want
    end
    if ns.RestockAtAuction("reagents") then
        for _, reagent in ipairs(ns.Reagents()) do
            Want(reagent.itemID, ns.RestockTo(reagent.key), GetItemCount(reagent.itemID), ns.InMail(reagent.itemID))
        end
    end
    if ns.RestockAtAuction("ammo") then
        local ammoType = AmmoType()
        local entry, ammoLoading = AuctionAmmo(ammoType)
        loading = ammoLoading or false
        if entry then
            Want(entry.itemID, ns.RestockTo("ammo"), AmmoCarried(ammoType, entry), AmmoInMail(ammoType, entry))
        end
    end
    for _, item in ipairs(ns.RestockOn("list") and ns.RestockList() or {}) do
        Want(item.itemID, item.amount, GetItemCount(item.itemID), ns.InMail(item.itemID))
    end
    return wants, loading
end

-- Free slots in the bags that take any item, the room left in the stacks
-- you carry ([itemID] = how many more fit), and the free slots of bags for
-- one kind of item, like quivers: a list of { family, free }.
local function BagRoom()
    local free, room, special = 0, {}, {}
    for bag = 0, LAST_BAG do
        local slots, family = C_Container.GetContainerNumFreeSlots(bag)
        if family == 0 then
            free = free + slots
        elseif family and slots > 0 then
            special[#special + 1] = { family = family, free = slots }
        end
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info then
                local most = select(8, C_Item.GetItemInfo(info.itemID)) or 1
                room[info.itemID] = (room[info.itemID] or 0) + math.max(0, most - info.stackCount)
            end
        end
    end
    return free, room, special
end

-- The special bags an item fits in, and their free slots together.
local function SpecialRoom(itemID, special)
    local fits, slots = {}, 0
    if #special == 0 then return fits, slots end
    local family = C_Item.GetItemFamily and C_Item.GetItemFamily(itemID) or 0
    for _, bag in ipairs(special) do
        if bit.band(family, bag.family) ~= 0 then
            fits[#fits + 1] = bag
            slots = slots + bag.free
        end
    end
    return fits, slots
end

-- Fits the lines to your gold and bags, first come first served: sets each
-- line's buy (how many, in whole bundles), cost, and short ("gold" or
-- "space") when that's fewer than wanted, and more: whether another bundle
-- could be bought too. Unticked lines cost nothing. Returns the total cost.
function ns.FitRestock(lines)
    local money = math.max(0, GetMoney() - ns.db.restockKeep)
    local free, room, special = BagRoom()
    local total = 0
    for _, line in ipairs(lines) do
        local most = select(8, C_Item.GetItemInfo(line.itemID)) or 1
        local partial = room[line.itemID] or 0
        local forMoney = math.floor(money / line.price) * line.stack
        local fits, specialFree = SpecialRoom(line.itemID, special)
        local forSpace = math.floor((partial + (free + specialFree) * most) / line.stack) * line.stack
        local another = line.wanted + line.stack
        line.more = another <= math.min(forMoney, forSpace, line.available or math.huge)
        line.buy, line.short = line.wanted, nil
        if not skipped[line.itemID] then
            line.buy = math.min(line.wanted, forMoney, forSpace)
            if line.buy < line.wanted then line.short = forMoney <= forSpace and "gold" or "space" end
        end
        line.cost = line.buy / line.stack * line.price
        if not skipped[line.itemID] then
            money, total = money - line.cost, total + line.cost
            local slots = math.ceil(math.max(0, line.buy - partial) / most)
            for _, bag in ipairs(fits) do -- a quiver fills up first
                local used = math.min(slots, bag.free)
                bag.free, slots = bag.free - used, slots - used
            end
            free = free - slots
        end
    end
    return total
end

------------------------------------------------------------------------
-- Buying
------------------------------------------------------------------------

local BUY_INTERVAL = 0.2 -- seconds between purchases, so the server keeps up
local atVendor = false
local dismissed = false -- closed with the X, for this vendor visit
local buying -- the purchases under way, or nil

-- Says what arrived, by what's in your bags: the server can refuse a purchase.
local function Report(order)
    local got, spent, missing = {}, 0, false
    for _, line in ipairs(order) do
        local arrived = math.max(0, GetItemCount(line.itemID) - line.before)
        if arrived > 0 then got[#got + 1] = ("%d × %s"):format(arrived, line.name) end
        if arrived < line.buy then
            missing = true
        elseif not line.short then
            done[line.itemID] = true
        end
        adjusted[line.itemID] = nil
        spent = spent + math.min(arrived, line.buy) / line.stack * line.price
    end
    if #got > 0 then
        ns.Print(L["Restocked %s for %s."], table.concat(got, ", "), GetMoneyString(math.floor(spent + 0.5), true))
    end
    if missing then ns.Print(L["Couldn't buy all of it. Check your gold and bag space."]) end
end

local function FinishBuying()
    local order = buying
    if not order then return end
    order.ticker:Cancel()
    order.ticker = nil
    -- The last purchase takes a moment to reach your bags.
    C_Timer.After(0.8, function()
        Report(order)
        buying = nil
        ns.QueueScan()
        ns.RefreshRestock()
    end)
end

-- Buys the ticked lines, a stack at a time.
local function Buy()
    if buying or not atVendor then return end
    local lines = ns.RestockLines() -- as it stands now, not when the panel was drawn
    ns.FitRestock(lines)
    local order, purchases = {}, {}
    for _, line in ipairs(lines) do
        if not skipped[line.itemID] and line.buy > 0 then
            line.before = GetItemCount(line.itemID)
            order[#order + 1] = line
            local most = math.max(1, math.floor(GetMerchantItemMaxStack(line.index) / line.stack)) * line.stack
            local left = line.buy
            while left > 0 do
                local count = math.min(left, most)
                purchases[#purchases + 1] = { line = line, count = count }
                left = left - count
            end
        end
    end
    if #order == 0 then return end

    buying = order
    local i = 0
    local function Next()
        i = i + 1
        local purchase = purchases[i]
        -- The vendor closed, or its goods moved: stop rather than buy something else.
        if not purchase or not atVendor or GetMerchantItemID(purchase.line.index) ~= purchase.line.itemID then
            FinishBuying()
            return
        end
        BuyMerchantItem(purchase.line.index, purchase.count)
    end
    order.ticker = C_Timer.NewTicker(BUY_INTERVAL, Next)
    Next()
    ns.RefreshRestock()
end

------------------------------------------------------------------------
-- The panels' look (Panel look, on the Look page)
------------------------------------------------------------------------

local lookParts = {} -- functions that repaint a piece of a panel in P's colours

-- Runs fn now and each time the look changes.
local function OnLook(fn)
    lookParts[#lookParts + 1] = fn
    fn()
end
ns.OnPanelLook = OnLook

local function Fill(color, r, g, b, a)
    color[1], color[2], color[3] = r, g, b
    if a then color[4] = a end
end

local function MainColor(settings)
    local choice = settings.panelColor
    if choice == "class" then
        local _, class = UnitClass("player")
        local color = class and (C_ClassColor and C_ClassColor.GetClassColor(class) or RAID_CLASS_COLORS[class])
        if color then return color.r, color.g, color.b end
    elseif choice == "ellesmere" then
        local get = EllesmereUI and EllesmereUI.GetAccentColor
        local ok, r, g, b = false, nil, nil, nil
        if get then ok, r, g, b = pcall(get) end
        if ok and type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
    elseif choice == "custom" and settings.panelCustomColor then
        local custom = settings.panelCustomColor
        return custom.r, custom.g, custom.b
    end
    return C.accent[1], C.accent[2], C.accent[3]
end

local function Background(settings)
    local choice = settings.panelBackground
    if choice == "black" then return 0, 0, 0 end
    if choice == "custom" and settings.panelBackgroundColor then
        local custom = settings.panelBackgroundColor
        return custom.r, custom.g, custom.b
    end
    return C.bg[1], C.bg[2], C.bg[3]
end

-- Works out the panels' colours from the profile's settings and repaints
-- them. Also each time a panel is shown, as EllesmereUI's accent may have
-- changed.
function ns.UpdatePanelLook()
    local settings = ns.db
    if not settings then return end
    local r, g, b = MainColor(settings)
    Fill(P.accent, r, g, b, 1)
    Fill(P.accentHover, r + (1 - r) * 0.18, g + (1 - g) * 0.18, b + (1 - b) * 0.18, 1)
    -- White text is hard to read on a light colour (a priest's white, a rogue's yellow).
    local light = 0.299 * r + 0.587 * g + 0.114 * b > 0.65
    Fill(P.onAccent, light and 0.06 or 1, light and 0.06 or 1, light and 0.07 or 1, 1)
    local br, bg, bb = Background(settings)
    Fill(P.bg, br, bg, bb, (settings.panelOpacity or 97) / 100)
    for _, fn in ipairs(lookParts) do fn() end
end

-- The main button of a panel, in its colour.
local function PanelButton(parent, label, width)
    local button = ns.CreateButton(parent, label, width, "panel")
    OnLook(button.Repaint)
    return button
end
ns.CreatePanelButton = PanelButton

------------------------------------------------------------------------
-- The panel beside the vendor window
------------------------------------------------------------------------

local WIDTH = 350
local HEADER_HEIGHT = 44
local ROW_HEIGHT = 42 -- taller when a line's text wraps
local TEXT_LEFT = 60 -- where a line's text starts, after its tick and icon
local TEXT_WIDTH = WIDTH - 16 - TEXT_LEFT - 98 -- up to the - button; the cost comes off this
local FOOTER_HEIGHT = 54

local panel
local rows = {}

-- Buys a bundle more or less of a line, and ticks it.
local function Step(line, direction)
    if buying then return end
    adjusted[line.itemID] = math.max(line.stack, line.buy + direction * line.stack)
    skipped[line.itemID] = nil
    ns.RefreshRestock()
end

local function StepButton(row, label, direction)
    local button = CreateFrame("Button", nil, row)
    button:SetSize(22, 22)
    local bg = Rounded(button, "BACKGROUND", C.control)
    Rounded(button, "BORDER", C.controlBorder, "rounded-border")
    local text = Text(button, 14, C.text)
    text:SetPoint("CENTER", 0, 1)
    text:SetText(label)
    button:SetScript("OnEnter", function() SetColor(bg, C.controlHover) end)
    button:SetScript("OnLeave", function() SetColor(bg, C.control) end)
    button:SetScript("OnClick", function() Step(row.line, direction) end)
    return button
end

local function CreateRow()
    local row = CreateFrame("Button", nil, panel)
    row:SetHeight(ROW_HEIGHT)
    local hover = Rounded(row, "BACKGROUND", { 1, 1, 1, 0.045 })
    hover:Hide()

    -- The tick: a box that fills in when the line will be bought.
    local box = CreateFrame("Frame", nil, row)
    box:SetSize(16, 16)
    box:SetPoint("LEFT", 6, 0)
    Rounded(box, "BACKGROUND", C.control)
    Rounded(box, "BORDER", C.controlBorder, "rounded-border")
    row.tick = box:CreateTexture(nil, "OVERLAY")
    row.tick:SetPoint("CENTER")
    row.tick:SetSize(8, 8)
    OnLook(function() row.tick:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 1) end)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", box, "RIGHT", 8, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    -- How many to buy, with - and + on either side.
    row.plus = StepButton(row, "+", 1)
    row.plus:SetPoint("RIGHT", -6, 0)
    row.amount = Text(row, 13, C.text)
    row.amount:SetWidth(38)
    row.amount:SetJustifyH("CENTER")
    row.amount:SetPoint("RIGHT", row.plus, "LEFT", 0, 0)
    row.minus = StepButton(row, "-", -1)
    row.minus:SetPoint("RIGHT", row.amount, "LEFT", 0, 0)

    row.cost = Text(row, 12, C.muted)
    row.cost:SetPoint("RIGHT", row.minus, "LEFT", -10, 0)
    row.cost:SetJustifyH("RIGHT")

    -- The name, and under it what you'd end up with (placed by UpdateRow).
    row.name = Text(row, 12, C.text)
    row.result = Text(row, 11, C.muted)
    row.result:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)

    row:SetScript("OnClick", function(self)
        if buying then return end
        local itemID = self.line.itemID
        skipped[itemID] = not skipped[itemID] or nil
        ns.RefreshRestock()
    end)
    row:SetScript("OnEnter", function(self)
        hover:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetMerchantItem(self.line.index)
        GameTooltip:AddLine(" ")
        local kind = ns.KIND_BY_KEY[self.line.key] -- nil for a reagent, ammo or your list
        local has = kind and L["%s button: you have %d of %d"]:format(
            kind.name, self.line.carried, self.line.target)
            or L["You have %d of %d"]:format(self.line.carried, self.line.target)
        GameTooltip:AddLine(has, 0.7, 0.7, 0.7, true)
        if self.line.stack > 1 then
            GameTooltip:AddLine(L["Sold %d at a time"]:format(self.line.stack), 0.7, 0.7, 0.7, true)
        end
        GameTooltip:AddLine(skipped[self.line.itemID] and L["Click to include it"]
            or L["Click to skip it this time"], P.accent[1], P.accent[2], P.accent[3], true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        hover:Hide()
        GameTooltip_Hide()
    end)
    return row
end

-- Fills in a row, and makes it as tall as its text needs. Returns the height.
local function UpdateRow(row, line)
    row.line = line
    local skip = skipped[line.itemID]
    row.tick:SetShown(not skip and line.buy > 0)
    row.icon:SetTexture(line.icon)
    row.icon:SetDesaturated(skip or line.buy == 0)
    row:SetAlpha((skip or line.buy == 0) and 0.5 or 1)
    row.name:SetText(line.name)
    local color = ITEM_QUALITY_COLORS[line.quality or 1] or ITEM_QUALITY_COLORS[1]
    row.name:SetTextColor(color.r, color.g, color.b)
    row.amount:SetText(line.buy)
    row.minus:SetEnabled(line.buy > line.stack)
    row.minus:SetAlpha(line.buy > line.stack and 1 or 0.4)
    row.plus:SetEnabled(line.more)
    row.plus:SetAlpha(line.more and 1 or 0.4)
    if line.buy == 0 then
        row.result:SetText(line.short == "space" and L["no room"] or L["too little gold"])
        row.result:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
        row.cost:SetText("")
    else
        -- Gold when you've gone past the amount you set.
        local makes = line.carried + line.buy
        row.result:SetText(L["Restock to %d out of %d"]:format(makes, line.target))
        local shade = makes > line.target and C.gold or C.muted
        row.result:SetTextColor(shade[1], shade[2], shade[3])
        row.cost:SetText(GetMoneyString(line.cost, true))
    end

    local costWidth = row.cost:GetStringWidth()
    local width = TEXT_WIDTH - (costWidth > 0 and costWidth + 8 or 0)
    row.name:SetWidth(width)
    row.result:SetWidth(width)
    local textHeight = row.name:GetStringHeight() + 4 + row.result:GetStringHeight()
    local height = math.max(ROW_HEIGHT, textHeight + 14)
    row:SetHeight(height)
    row.name:ClearAllPoints()
    row.name:SetPoint("TOPLEFT", TEXT_LEFT, -(height - textHeight) / 2)
    return height
end

-- Beside the vendor window, or beside Pocket Goblin's panel when that's there.
local function Anchor()
    local other = PocketGoblinMerchantPanel
    if other and not panel.watching then
        panel.watching = true
        other:HookScript("OnShow", Anchor)
        other:HookScript("OnHide", Anchor)
    end
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", other and other:IsShown() and other or MerchantFrame, "TOPRIGHT", 6, 0)
end

ns.SIDE_PANEL_HEADER = HEADER_HEIGHT

-- A panel beside one of the game's windows, with a title and an X. Also the
-- auction house's (Auction.lua). preview: the Panel look card's copy, which
-- stays at its own size.
function ns.CreateSidePanel(name, parent, width, titleText, onClose, preview)
    local frame = CreateFrame("Frame", name, parent, "BackdropTemplate")
    frame:SetWidth(width)
    -- Square corners: a backdrop, as the game's windows have. Rounded: the
    -- same rounded shape as the options' cards, drawn instead.
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8x8",
        edgeFile = "Interface\\Buttons\\WHITE8x8",
        edgeSize = 1,
    })
    local roundBg = Rounded(frame, "BACKGROUND", P.bg)
    local roundBorder = Rounded(frame, "BORDER", P.border, "rounded-border")
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)

    local logo = frame:CreateTexture(nil, "ARTWORK")
    logo:SetTexture("Interface\\AddOns\\FannyPack\\Media\\emblem")
    logo:SetSize(24, 24)
    logo:SetPoint("TOPLEFT", 12, -8)
    local title = Text(frame, 14, C.text)
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetText(titleText)

    local close = CreateFrame("Button", nil, frame)
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -8, -8)
    local closeIcon = close:CreateTexture(nil, "ARTWORK")
    closeIcon:SetTexture("Interface\\AddOns\\FannyPack\\Media\\icon-close")
    closeIcon:SetSize(12, 12)
    closeIcon:SetPoint("CENTER")
    SetColor(closeIcon, C.muted)
    close:SetScript("OnEnter", function() SetColor(closeIcon, C.text) end)
    close:SetScript("OnLeave", function() SetColor(closeIcon, C.muted) end)
    close:SetScript("OnClick", function()
        onClose()
        frame:Hide()
    end)
    frame.close = close

    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 1, -HEADER_HEIGHT + 4)
    line:SetPoint("TOPRIGHT", -1, -HEADER_HEIGHT + 4)

    local function Paint()
        -- (no rounded shape on a client without texture slicing)
        local rounded = ns.db and ns.db.panelCorners == "rounded" and roundBg.SetTextureSliceMargins ~= nil
        -- In the main colour while the gamepad cursor is on the panel.
        local border = frame.gamepadFocused and P.accent or P.border
        roundBg:SetShown(rounded)
        roundBorder:SetShown(rounded)
        if rounded then
            frame:SetBackdropColor(0, 0, 0, 0)
            frame:SetBackdropBorderColor(0, 0, 0, 0)
            SetColor(roundBg, P.bg)
            SetColor(roundBorder, border)
        else
            frame:SetBackdropColor(P.bg[1], P.bg[2], P.bg[3], P.bg[4])
            frame:SetBackdropBorderColor(border[1], border[2], border[3], 1)
        end
        line:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 0.45)
        if not preview then frame:SetScale((ns.db and ns.db.panelScale or 100) / 100) end
    end
    OnLook(Paint)
    -- (Gamepad.lua)
    function frame.SetGamepadFocus(focused)
        frame.gamepadFocused = focused
        Paint()
    end
    return frame
end

-- A small copy of the vendor panel for the Panel look card (UI.lua): the
-- same frame and button, with one made-up line, following the settings.
function ns.CreatePanelPreview(parent)
    local width = 210
    ns.UpdatePanelLook()
    local preview = ns.CreateSidePanel(nil, parent, width, L["Restock"], function() end, true)
    preview:EnableMouse(false)
    preview.close:EnableMouse(false)

    local box = CreateFrame("Frame", nil, preview)
    box:SetSize(16, 16)
    box:SetPoint("TOPLEFT", 14, -HEADER_HEIGHT - 13)
    Rounded(box, "BACKGROUND", C.control)
    Rounded(box, "BORDER", C.controlBorder, "rounded-border")
    local tick = box:CreateTexture(nil, "OVERLAY")
    tick:SetPoint("CENTER")
    tick:SetSize(8, 8)
    OnLook(function() tick:SetColorTexture(P.accent[1], P.accent[2], P.accent[3], 1) end)
    local icon = preview:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("LEFT", box, "RIGHT", 8, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetTexture("Interface\\Icons\\INV_Drink_07")
    local name = Text(preview, 12, C.text)
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 2)
    name:SetText(L["Sweet Nectar"])
    local result = Text(preview, 11, C.muted)
    result:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
    result:SetText(L["Restock to %d out of %d"]:format(20, 20))

    local buy = PanelButton(preview, L["Buy for %s"]:format(GetMoneyString(1200, true)), width - 24)
    buy:SetPoint("BOTTOM", 0, 12)
    preview:SetHeight(HEADER_HEIGHT + ROW_HEIGHT + FOOTER_HEIGHT)
    return preview
end

local function CreatePanel()
    panel = ns.CreateSidePanel("FannyPackRestockPanel", MerchantFrame, WIDTH, L["Restock"], function()
        dismissed = true
    end)
    panel.rows = rows

    panel.note = Text(panel, 11, C.gold)
    panel.note:SetWidth(WIDTH - 28)

    panel.buy = PanelButton(panel, "", WIDTH - 24)
    panel.buy:SetPoint("BOTTOM", 0, 12)
    panel.buy:SetScript("OnClick", Buy)

    -- In gamepad mode, a window of its own (Gamepad.lua), with the cursor
    -- starting on Buy.
    ns.AddGamepadPanel(panel, MerchantFrame, function()
        if panel.buy:IsEnabled() then return panel.buy end
        return rows[1]
    end, panel.SetGamepadFocus)
end

local loadTries = 0

-- Redraws the panel from your bags, gold and settings as they are now.
function ns.RefreshRestock()
    if not atVendor or dismissed or not MerchantFrame then
        if panel then panel:Hide() end
        return
    end
    if buying then -- keep the list still until it's done
        if panel then
            panel.buy:SetEnabled(false)
            panel.buy.label:SetText(L["Buying..."])
        end
        return
    end
    local lines, loading = ns.RestockLines()
    if loading and loadTries < 10 then -- some item text arrives without an event
        loadTries = loadTries + 1
        C_Timer.After(0.5, ns.RefreshRestock)
    end
    if #lines == 0 then
        if panel then panel:Hide() end
        return
    end

    if not panel then CreatePanel() end
    local total = ns.FitRestock(lines)
    local y, short = HEADER_HEIGHT, nil
    for i, line in ipairs(lines) do
        local row = rows[i] or CreateRow()
        rows[i] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 8, -y)
        row:SetPoint("TOPRIGHT", -8, -y)
        y = y + UpdateRow(row, line)
        row:Show()
        short = short or line.short
    end
    for i = #lines + 1, #rows do rows[i]:Hide() end

    panel.note:SetShown(short ~= nil)
    if short then
        local keep = ns.db.restockKeep
        panel.note:SetText(short == "space" and L["Not enough bag space for all of it."]
            or keep > 0 and L["Not all of it, to keep your %s."]:format(GetMoneyString(keep, true))
            or L["Not enough gold for all of it."])
        panel.note:ClearAllPoints()
        panel.note:SetPoint("TOPLEFT", 14, -y - 4)
        y = y + panel.note:GetStringHeight() + 8
    end
    panel.buy:SetEnabled(total > 0)
    panel.buy.label:SetText(total > 0 and L["Buy for %s"]:format(GetMoneyString(total, true)) or L["Nothing to buy"])
    panel:SetHeight(y + FOOTER_HEIGHT)
    Anchor()
    ns.UpdatePanelLook()
    panel:Show()    ns.RefreshGamepadPanel(panel)
end

local queued = false
local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.1, function()
        queued = false
        ns.RefreshRestock()
    end)
end

local events = CreateFrame("Frame")
events:RegisterEvent("MERCHANT_SHOW")
events:RegisterEvent("MERCHANT_UPDATE")
events:RegisterEvent("MERCHANT_CLOSED")
events:RegisterEvent("PLAYER_MONEY")
events:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        atVendor, dismissed, loadTries = true, false, 0
        wipe(skipped)
        wipe(adjusted)
        wipe(done)
    elseif event == "MERCHANT_CLOSED" then
        atVendor = false
    end
    -- Your bags report through ns.QueueScan, after the scan.
    if atVendor or event == "MERCHANT_CLOSED" then Queue() end
end)

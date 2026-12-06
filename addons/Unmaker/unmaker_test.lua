--[[
Offline checks for Unmaker.lua, with a small fake of the game: bags, item data, spell and loot
events, combat lockdown, and Blizzard's secure button (PreClick, then the cast it is set to,
then PostClick). The game does not load this file.
Run: lua5.1 unmaker_test.lua
]]

local folder = arg[0]:match("^(.*)/") or "."
local failed = 0

--- Records one check: prints "ok  <name>", or "FAIL  <name>" and counts the failure.
-- @param name what the check proves
-- @param ok true when it passed
local function Check(name, ok)
    if ok then
        io.write("ok  " .. name .. "\n")
        return
    end
    failed = failed + 1
    io.write("FAIL  " .. name .. "\n")
end

-- The fake game ------------------------------------------------------------------------------

local world -- reset by Load() for each scenario
-- A material the fake game knows an icon for (the tables give its item ID).
local STRANGE_DUST, DUST_ICON = 10940, 132857

local FrameMethods = {}
FrameMethods.__index = FrameMethods

--- Makes a fake frame, texture or font string with empty state.
-- @param kind "Frame", "Button", "CheckButton", "Texture" or "FontString"
-- @param name global name, or nil
-- @param parent parent frame, or nil
-- @param template template names, or nil
-- @return the fake
local function NewFrame(kind, name, parent, template)
    local f = setmetatable({ kind = kind, name = name, parent = parent, template = template or "",
        scripts = {}, attributes = {}, shown = true, enabled = true, events = {}, children = {} }, FrameMethods)
    f.secure = f.template:find("SecureActionButtonTemplate", 1, true) ~= nil
    -- Like Blizzard's MinimalScrollBar: a set position fires OnScroll, as the game's does, and
    -- with hideIfUnscrollable it shows only while part of the list is out of view.
    if template == "MinimalScrollBar" then
        f.callbacks = {}
        f.RegisterCallback = function(self, event, fn, owner) self.callbacks[event] = { fn, owner } end
        f.SetHideIfUnscrollable = function(self, hide) self.hideIfUnscrollable = hide end
        f.SetPanExtentPercentage = function(self, pan) self.pan = pan end
        f.SetVisibleExtentPercentage = function(self, visible)
            self.visible = visible
            if self.hideIfUnscrollable then
                self.shown = visible > 0 and visible < 1
            end
        end
        f.SetScrollPercentage = function(self, percentage)
            self.percentage = percentage
            local callback = self.callbacks.OnScroll
            if callback then
                callback[1](callback[2], percentage)
            end
        end
    end
    -- Like Blizzard's MaximizeMinimizeButtonFrameTemplate: its two buttons call these, and each
    -- runs the callback it was given unless told to skip it.
    if template == "MaximizeMinimizeButtonFrameTemplate" then
        f.SetOnMinimizedCallback = function(self, fn) self.onMinimized = fn end
        f.SetOnMaximizedCallback = function(self, fn) self.onMaximized = fn end
        f.Minimize = function(self, _, skipCallback)
            if self.onMinimized and not skipCallback then
                self:onMinimized()
            end
            self.isMinimized = true
        end
        f.Maximize = function(self, _, skipCallback)
            if self.onMaximized and not skipCallback then
                self.onMaximized(self)
            end
            self.isMinimized = false
        end
        f.IsMinimized = function(self) return self.isMinimized end
    end
    if parent then
        parent.children[#parent.children + 1] = f
    end
    if name then
        _G[name] = f
    end
    world.frames[#world.frames + 1] = f
    -- Like Blizzard's ButtonFrameTemplate: a 24 by 24 close button in the top-right corner.
    if template == "ButtonFrameTemplate" then
        f.CloseButton = NewFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
        f.CloseButton:SetSize(24, 24)
    end
    return f
end

function FrameMethods:SetScript(event, fn) self.scripts[event] = fn end
function FrameMethods:GetScript(event) return self.scripts[event] end
-- Like the game's: each hook runs after the ones before it.
function FrameMethods:HookScript(event, fn)
    self.hooks = self.hooks or {}
    local before = self.hooks[event]
    self.hooks[event] = before and function(...) before(...) fn(...) end or fn
end
function FrameMethods:Show() self.shown = true end
function FrameMethods:Hide() self.shown = false end
function FrameMethods:SetShown(shown) self.shown = shown and true or false end
function FrameMethods:IsShown() return self.shown end
function FrameMethods:SetText(text) self.text = text end
--- Like the game's: the text's width in pixels; here 6 per character and 12 per icon.
function FrameMethods:GetStringWidth()
    local text = (self.text or ""):gsub("|T[^|]*|t", "ii")
    return #text * 6
end
function FrameMethods:GetText() return self.text end
function FrameMethods:SetEnabled(enabled) self.enabled = enabled and true or false end
function FrameMethods:IsEnabled() return self.enabled end
function FrameMethods:SetChecked(checked) self.checked = checked and true or false end
function FrameMethods:GetChecked() return self.checked end
function FrameMethods:SetTexture(texture) self.texture = texture end
function FrameMethods:RegisterEvent(event) self.events[event] = true end
function FrameMethods:RegisterForClicks(...) self.clicks = table.concat({ ... }, ",") end
function FrameMethods:SetAttribute(key, value)
    if world.inCombat and self:IsProtected() then
        world.blocked = world.blocked + 1
        return
    end
    self.attributes[key] = value
end
function FrameMethods:GetAttribute(key) return self.attributes[key] end
function FrameMethods:IsProtected()
    if self.secure then
        return true
    end
    for _, child in ipairs(self.children) do
        if child:IsProtected() then
            return true
        end
    end
    return false
end
function FrameMethods:CreateTexture() return NewFrame("Texture", nil, self) end
function FrameMethods:CreateFontString() return NewFrame("FontString", nil, self) end
-- Moving a frame makes it "user placed", as in the game; dropping it anchors it where
-- world.dropAt says, the way the game re-anchors a dragged frame.
function FrameMethods:StartMoving() self.moving = true; self.userPlaced = true end
function FrameMethods:StopMovingOrSizing()
    self.moving = false
    if world.dropAt then
        self.point = world.dropAt
    end
end
function FrameMethods:SetUserPlaced(placed) self.userPlaced = placed end
function FrameMethods:ClearAllPoints() self.point = nil end
function FrameMethods:SetPoint(...) self.point = { ... } end
function FrameMethods:GetPoint() return unpack(self.point or {}) end
-- A dropdown keeps the menu generator it was given, as Blizzard's DropdownButton does.
function FrameMethods:SetupMenu(generator) self.menuGenerator = generator end
function FrameMethods:SetSize(width, height) self.width, self.height = width, height end
function FrameMethods:EnableKeyboard(on) self.keyboard = on end
function FrameMethods:SetPropagateKeyboardInput(on) self.propagate = on end
function FrameMethods:RegisterForDrag(...) self.drag = table.concat({ ... }, ",") end
-- Where the window's corners are on screen (a test sets left and top).
function FrameMethods:GetLeft() return self.left end
function FrameMethods:GetTop() return self.top end
function FrameMethods:GetRight() return self.right end
function FrameMethods:GetCenter() return self.centerX, self.centerY end
function FrameMethods:GetEffectiveScale() return self.scale or 1 end
function FrameMethods:SetWidth(width) self.width = width end
for _, method in ipairs({ "SetAllPoints", "SetColorTexture", "SetJustifyH", "SetJustifyV",
    "SetWordWrap",
    "EnableMouse", "EnableMouseWheel", "SetMovable",
    "SetClampedToScreen", "SetTitle", "SetPortraitToAsset", "SetID",
    "SetAutoFocus", "SetNumeric", "SetMaxLetters", "ClearFocus" }) do
    FrameMethods[method] = function() end
end
function FrameMethods:SetFrameStrata(strata) self.strata = strata end
-- The Stats chart's bars are checked by their height and color.
function FrameMethods:SetHeight(height) self.height = height end
function FrameMethods:SetColorTexture(r, g, b, a) self.colorTexture = { r, g, b, a } end

--- A mouse click as the game runs it: PreClick, then for a secure button the action its
-- attributes describe, then OnClick and PostClick.
-- @param button the fake button
local function NoMenuCall() end

--- The radio choices a fake dropdown's menu shows, as Blizzard's menu would build them.
-- @param dropdown the dropdown
-- @return list of { text, isSelected, setSelected, data }
local function MenuChoices(dropdown)
    local choices = {}
    local root = setmetatable({
        CreateRadio = function(_, text, isSelected, setSelected, data)
            choices[#choices + 1] = { text = text, isSelected = isSelected, setSelected = setSelected, data = data }
        end,
    }, { __index = function() return NoMenuCall end })
    dropdown.menuGenerator(dropdown, root)
    return choices
end

--- Picks a choice in a fake dropdown's menu, as a player's click would.
-- @param dropdown the dropdown
-- @param label the choice's text
local function Pick(dropdown, label)
    for _, choice in ipairs(MenuChoices(dropdown)) do
        if choice.text == label then
            choice.setSelected(choice.data)
            return
        end
    end
    error("no menu choice " .. label)
end

--- The text of the dropdown's selected choice.
-- @param dropdown the dropdown
-- @return the text, or nil
local function Picked(dropdown)
    for _, choice in ipairs(MenuChoices(dropdown)) do
        if choice.isSelected(choice.data) then
            return choice.text
        end
    end
end

--- Types into a fake edit box, firing its OnTextChanged as the player's typing does.
-- @param box the edit box
-- @param text the new text
local function Type(box, text)
    box:SetText(text)
    local changed = box:GetScript("OnTextChanged")
    if changed then
        changed(box, true)
    end
end

local function Click(button)
    local pre = button:GetScript("PreClick")
    if pre then
        pre(button, "LeftButton", false)
    end
    if button.secure and button.attributes.type == "spell" then
        world.casts[#world.casts + 1] = { spell = button.attributes.spell,
            bag = button.attributes["target-bag"], slot = button.attributes["target-slot"] }
    end
    local on = button:GetScript("OnClick")
    if on then
        on(button, "LeftButton", false)
    end
    local post = button:GetScript("PostClick")
    if post then
        post(button, "LeftButton", false)
    end
end

--- A bag item in the fake bags.
-- @param itemID item ID
-- @param name item name
-- @param quality 0 to 7
-- @param fields optional extras: classID, equipLoc, bound, link
-- @return the item record
local function Gear(itemID, name, quality, fields)
    fields = fields or {}
    return { itemID = itemID, itemName = name, quality = quality, isBound = fields.bound or false,
        hyperlink = fields.link or ("|Hitem:" .. itemID .. "|h[" .. name .. "]|h"), iconFileID = itemID,
        classID = fields.classID or 4, equipLoc = fields.equipLoc or "INVTYPE_CHEST" }
end

--- Put the fake game in place and load the addon files fresh.
-- @param setup optional table: bags = { [bag] = { [slot] = record } }, knows, sets, db, charDB,
--   surname, realmName
local function Load(setup)
    setup = setup or {}
    -- Named frames from the last scenario must not leak into this one.
    for _, f in ipairs(world and world.frames or {}) do
        if f.name then
            _G[f.name] = nil
        end
    end
    world = { frames = {}, casts = {}, blocked = 0, inCombat = false, callbacks = {}, now = 1000, loot = {},
        bags = setup.bags or {}, knows = setup.knows ~= false, sets = setup.sets or {} }
    _G.UnmakerDB = setup.db
    _G.UnmakerCharDB = setup.charDB
    _G.UIParent = NewFrame("Frame", "UIParent")
    -- C_Timer.After(0, fn) runs fn when a test calls RunTimers.
    world.timers = {}
    _G.C_Timer = { After = function(_, fn) world.timers[#world.timers + 1] = fn end }
    _G.ContainerFrame1 = NewFrame("Frame", "ContainerFrame1")
    _G.ContainerFrameCombinedBags = NewFrame("Frame", "ContainerFrameCombinedBags")
    _G.CreateFrame = function(kind, name, parent, template)
        return NewFrame(kind, name, parent, template)
    end
    _G.InCombatLockdown = function() return world.inCombat end
    _G.GetTime = function() return world.now end
    _G.time = function() return 1762900000 + world.now end
    -- Forever gives a surname as UnitName's second value (setup.surname), and since 2026-11-20
    -- can give a blank realm name (setup.realmName).
    _G.UnitName = function() return "Tester", setup.surname end
    _G.GetRealmName = function()
        if setup.realmName ~= nil then
            return setup.realmName
        end
        return "Testrealm"
    end
    _G.GetNumLootItems = function() return #world.loot end
    _G.GetLootSlotInfo = function(slot)
        local mat = world.loot[slot]
        return mat.icon, mat.name, mat.quantity, nil, mat.quality
    end
    _G.GetLootSlotLink = function(slot) return "|Hitem:9|h[" .. world.loot[slot].name .. "]|h" end
    _G.C_SpellBook = { ContainsAnyDisenchantSpell = function() return world.knows end }
    _G.C_Container = {
        GetContainerNumSlots = function(bag) return world.bags[bag] and 16 or 0 end,
        GetContainerItemInfo = function(bag, slot) return world.bags[bag] and world.bags[bag][slot] end,
    }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID)
            -- Like the game's: nil is an error, and an item link works too.
            assert(itemID ~= nil, "Usage: GetItemInfoInstant(itemInfo)")
            if type(itemID) == "string" then
                itemID = tonumber(itemID:match("item:(%d+)"))
            end
            if itemID == STRANGE_DUST then
                return itemID, "", "", "", DUST_ICON, 7, 0
            end
            for _, bag in pairs(world.bags) do
                for _, record in pairs(bag) do
                    if record.itemID == itemID then
                        return itemID, "", "", record.equipLoc, record.iconFileID, record.classID, 0
                    end
                end
            end
        end,
        IsCosmeticItem = function() return false end,
        -- A record's own level and vendor price when the scenario gives them (level, sell).
        GetCurrentItemLevel = function(location)
            local record = world.bags[location.bag] and world.bags[location.bag][location.slot]
            return record and record.level or 20
        end,
        GetItemInfo = function(itemID)
            -- Items not in the bags, once the game has loaded them (world.itemInfo).
            local loaded = world.itemInfo and world.itemInfo[itemID]
            if loaded then
                return loaded.name, loaded.link, loaded.quality, loaded.level, 1, "", "", 1, "", loaded.icon
            end
            for _, bag in pairs(world.bags) do
                for _, record in pairs(bag) do
                    if record.itemID == itemID then
                        return record.itemName, record.hyperlink, record.quality, record.level or 20, 1, "", "",
                            1, record.equipLoc, record.iconFileID, record.sell
                    end
                end
            end
        end,
    }
    _G.GetMoneyString = function(copper) return "<money " .. copper .. ">" end
    _G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    _G.C_EquipmentSet = {
        GetEquipmentSetIDs = function() return { 1 } end,
        GetItemIDs = function() return world.sets end,
    }
    _G.GameTooltip = { SetOwner = function() end, SetBagItem = function(_, bag, slot)
        world.tooltip = bag .. ":" .. slot end, Show = function() end, Hide = function() world.tooltip = nil end,
        SetHyperlink = function(_, link) world.tooltip = link end,
        SetItemByID = function(_, itemID) world.tooltip = "item:" .. itemID end,
        AddLine = function(_, text)
            world.tooltipLine = text
            world.tooltipLines[#world.tooltipLines + 1] = text
        end,
        AddDoubleLine = function(_, left, right)
            world.tooltipLines[#world.tooltipLines + 1] = left .. " | " .. right
        end }
    world.tooltipLines = {}
    -- The game's tooltip data hooks: world.tooltipHook is the function added for item tooltips.
    _G.Enum = { TooltipDataType = { Item = 0 } }
    _G.TooltipDataProcessor = nil
    if not setup.noTooltipHook then
        _G.TooltipDataProcessor = {
            AddTooltipPostCall = function(kind, fn)
                if kind == 0 then
                    world.tooltipHook = fn
                end
            end,
        }
    end
    _G.PanelTemplates_SetNumTabs = function() end
    _G.PanelTemplates_SetTab = function(_, id) world.tab = id end
    _G.PanelTemplates_TabResize = function() end
    _G.EventRegistry = { RegisterCallback = function(_, event, fn) world.callbacks[event] = fn end }
    -- Blizzard's own check, true while any bag window is open (world.bagsOpen).
    _G.IsAnyBagOpen = function() return world.bagsOpen == true end
    -- What the character wears: { [slot] = link }.
    world.equipped = setup.equipped or {}
    _G.GetInventoryItemLink = function(unit, slot) return unit == "player" and world.equipped[slot] or nil end
    _G.SlashCmdList = {}
    -- Key bindings and macros (UnmakerBind), recording every change.
    world.bindings, world.bindingSaves, world.macros, world.picked = setup.bindings or {}, 0, {}, nil
    world.mods = {}
    _G.IsAltKeyDown = function() return world.mods.alt == true end
    _G.IsControlKeyDown = function() return world.mods.ctrl == true end
    _G.IsShiftKeyDown = function() return world.mods.shift == true end
    _G.GetBindingAction = function(key) return world.bindings[key] or "" end
    _G.GetBindingKey = function(action)
        for key, bound in pairs(world.bindings) do
            if bound == action then
                return key
            end
        end
    end
    _G.GetBindingText = function(key) return key end
    _G.SetBinding = function(key, action)
        world.bindings[key] = action
        return true
    end
    _G.GetCurrentBindingSet = function() return 1 end
    _G.SaveBindings = function() world.bindingSaves = world.bindingSaves + 1 end
    _G.BINDING_NAME_ACTIONBUTTON1 = "Action Button 1"
    _G.GetNumMacros = function() return #world.macros, 0 end
    _G.GetMacroInfo = function(index)
        local macro = world.macros[index]
        if macro then
            return macro.name, macro.icon, macro.body
        end
    end
    _G.CreateMacro = function(name, icon, body)
        world.macros[#world.macros + 1] = { name = name, icon = icon, body = body }
        return #world.macros
    end
    _G.PickupMacro = function(index) world.picked = index end
    _G.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120 } }
    _G.C_Spell = { GetSpellTexture = function() return 136244 end }
    -- Like the game: the .toc's files in order, each given the addon's name and one shared table.
    local ns = {}
    for line in io.lines(folder .. "/Unmaker.toc") do
        local file = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
        if file then
            assert(loadfile(folder .. "/" .. file))("Unmaker", ns)
        end
    end
    world.ns = ns
    for _, f in ipairs(world.frames) do
        if f.events.ADDON_LOADED then
            world.events = f
        end
    end
end

--- Fire a game event at the addon.
-- @param event event name
-- @param ... event arguments
local function Fire(event, ...)
    -- The game only sends events the frame registered for.
    if world.events.events[event] then
        world.events:GetScript("OnEvent")(world.events, event, ...)
    end
end

--- Load the addon and start the session, as the game does after login.
-- @param setup as for Load
local function Start(setup)
    Load(setup)
    Fire("ADDON_LOADED", "Unmaker")
    Fire("PLAYER_ENTERING_WORLD")
end

--- The window's list rows that are shown, top first.
-- @return list of row frames
local function ShownRows()
    local shown = {}
    for _, f in ipairs(world.frames) do
        if f.kind == "Button" and f.nameText and f.shown then
            shown[#shown + 1] = f
        end
    end
    return shown
end

--- The Items tab's status line (its second font string, after the count).
-- @return the font string
local function StatusLine()
    local seen = 0
    for _, f in ipairs(world.frames) do
        if f.kind == "FontString" and f.parent == _G.UnmakerNextButton.parent then
            seen = seen + 1
            if seen == 2 then
                return f
            end
        end
    end
end

--- The full text of the window's count and status lines.
-- @return count text, status text
local function Lines()
    local count, status
    for _, f in ipairs(world.frames) do
        if f.kind == "FontString" and f.parent == _G.UnmakerNextButton.parent then
            if count == nil then
                count = f.text
            else
                status = f.text
            end
        end
    end
    return count or "", status or ""
end

--- The bags most scenarios use: a green, a blue, an epic, a soulbound green and a potion.
-- @return bags table for Load
local function StandardBags()
    return {
        [0] = {
            [1] = Gear(11, "Green Vest", 2),
            [2] = Gear(12, "Blue Ring", 3, { equipLoc = "INVTYPE_FINGER" }),
            [3] = Gear(13, "Purple Axe", 4, { classID = 2, equipLoc = "INVTYPE_2HWEAPON" }),
        },
        [1] = {
            [1] = Gear(14, "Bound Boots", 2, { bound = true, equipLoc = "INVTYPE_FEET" }),
            [2] = Gear(15, "Potion", 1, { classID = 0, equipLoc = "" }),
        },
    }
end

--- A whole successful disenchant, from the cast starting to the bags settling. The item
-- leaves the bags, as it does in the game.
-- @param bag bag of the item
-- @param slot slot of the item
-- @param loot optional loot window contents: list of { name, quantity, quality }
local function FinishCast(bag, slot, loot)
    world.loot = loot or {}
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    world.bags[bag][slot] = nil
    Fire("LOOT_READY")
    Fire("LOOT_CLOSED")
    Fire("BAG_UPDATE_DELAYED")
end

-- Scenarios ------------------------------------------------------------------------------------

do
    Start({ bags = StandardBags() })
    local frame = _G.UnmakerFrame
    Check("the window starts hidden", not frame.shown)
    Check("the commands are /unmaker and the short /um",
        _G.SLASH_UNMAKER1 == "/unmaker" and _G.SLASH_UNMAKER2 == "/um")
    _G.SlashCmdList.UNMAKER("")
    Check("/unmaker opens the window", frame.shown)
    local shown = ShownRows()
    Check("the list shows the four items that can be disenchanted", #shown == 4)
    Check("best quality first", shown[1].row.name == "Purple Axe" and shown[2].row.name == "Blue Ring")
    Check("the epic and the soulbound item start unchecked, the others checked",
        shown[1].check.checked == false and shown[2].check.checked == true
        and shown[3].check.checked == false and shown[4].check.checked == true)
    local count = Lines()
    Check("the count line says how many are checked", count:find("2 of 4 checked", 1, true) ~= nil)
    Check("Disenchant next shows how many are left", _G.UnmakerNextButton.text == "Disenchant next (2)")
    Check("Disenchant selected waits for a row to be chosen", not _G.UnmakerSelectedButton.enabled)
    _G.SlashCmdList.UNMAKER("")
    Check("/unmaker again closes it", not frame.shown)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    Check("Disenchant next casts Disenchant on the first checked item", #world.casts == 1
        and world.casts[1].spell == 13262 and world.casts[1].bag == 0 and world.casts[1].slot == 2)
    Check("the button is cleared after the click", _G.UnmakerNextButton.attributes.type == nil
        and _G.UnmakerNextButton.attributes["target-slot"] == nil)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Check("the buttons lock while the cast runs", not _G.UnmakerNextButton.enabled)
    local _, status = Lines()
    Check("the status line names the item", status:find("Blue Ring", 1, true) ~= nil)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    world.bags[0][2] = nil
    Fire("LOOT_READY")
    Fire("BAG_UPDATE_DELAYED")
    Check("still locked while the loot window is open", not _G.UnmakerNextButton.enabled)
    Click(_G.UnmakerNextButton)
    Check("a click while locked casts nothing", #world.casts == 1)
    Fire("LOOT_CLOSED")
    Check("unlocked once the loot is closed and the bags settled", _G.UnmakerNextButton.enabled)
    Check("the item is gone from the list", #ShownRows() == 3)
    Click(_G.UnmakerNextButton)
    Check("the next click goes to the next checked item", #world.casts == 2 and world.casts[2].slot == 1)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    FinishCast(0, 2)
    Check("loot then bags in the usual order also unlocks", _G.UnmakerNextButton.enabled)
    world.events:GetScript("OnUpdate")(world.events, 1)
    Check("the safety timer does nothing when idle", _G.UnmakerNextButton.enabled)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    local onUpdate = world.events:GetScript("OnUpdate")
    onUpdate(world.events, 4)
    Check("before the safety time the buttons stay locked", not _G.UnmakerNextButton.enabled)
    onUpdate(world.events, 7)
    Check("if no loot or bag news comes, the buttons unlock after 10 seconds", _G.UnmakerNextButton.enabled)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    world.bags[0][2] = nil
    Fire("BAG_UPDATE_DELAYED")
    Check("the item leaving the bags before the loot window opens doesn't unlock", not _G.UnmakerNextButton.enabled)
    Fire("LOOT_READY")
    Fire("LOOT_CLOSED")
    Check("it unlocks once that loot window has closed", _G.UnmakerNextButton.enabled)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_FAILED_QUIET", "player", "guid", 13262)
    Check("a cast that fails quietly unlocks and keeps the item", _G.UnmakerNextButton.enabled and #ShownRows() == 4)
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    world.events:GetScript("OnUpdate")(world.events, 11)
    Check("a cast that ends with no news unlocks after 10 seconds", _G.UnmakerNextButton.enabled)
end

do
    Start({ bags = StandardBags() })
    Check("only a left click casts", _G.UnmakerNextButton.clicks == "LeftButtonUp"
        and _G.UnmakerSelectedButton.clicks == "LeftButtonUp")
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local blue = ShownRows()[2]
    world.bags[0][2] = Gear(99, "Something Else", 2)
    Click(_G.UnmakerNextButton)
    Check("if the slot holds a different item now, nothing is cast", #world.casts == 0)
    local _, status = Lines()
    Check("and the status line says the bags changed", status:find("bags changed", 1, true) ~= nil)
    Check("and the list is read again", blue.row == nil or blue.row.name ~= "Blue Ring")
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local axe = ShownRows()[1]
    axe:GetScript("OnClick")(axe)
    Check("clicking a row selects it", axe.highlight.shown)
    Check("Disenchant selected stays off while the selected row is unchecked", not _G.UnmakerSelectedButton.enabled)
    Click(_G.UnmakerSelectedButton)
    Check("Disenchant selected won't touch an unchecked item", #world.casts == 0)
    local _, status = Lines()
    Check("and says to check it first", status:find("first", 1, true) ~= nil)
    axe.check:SetChecked(true)
    axe.check:GetScript("OnClick")(axe.check)
    Check("checking it turns Disenchant selected on", _G.UnmakerSelectedButton.enabled)
    Click(_G.UnmakerSelectedButton)
    Check("once checked, Disenchant selected casts on that item", #world.casts == 1
        and world.casts[1].bag == 0 and world.casts[1].slot == 3)
    axe:GetScript("OnEnter")(axe)
    Check("hovering a row shows that bag item's tooltip", world.tooltip == "0:3")
    axe:GetScript("OnLeave")(axe)
    Check("leaving hides it", world.tooltip == nil)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local green = ShownRows()[4]
    green.check:SetChecked(false)
    green.check:GetScript("OnClick")(green.check)
    Check("unchecking saves the item as kept", _G.UnmakerDB.kept[11] == true)
    Check("and the count drops", _G.UnmakerNextButton.text == "Disenchant next (1)")
    local db = _G.UnmakerDB
    Start({ bags = StandardBags(), db = db })
    _G.SlashCmdList.UNMAKER("")
    Check("after a reload the kept item is still unchecked", ShownRows()[4].check.checked == false)
end

--- The Kept tab's rows that are shown, top first.
-- @return list of row frames
local function KeptRows()
    local shown = {}
    for _, f in ipairs(world.frames) do
        if f.keptRow and f.shown then
            shown[#shown + 1] = f
        end
    end
    return shown
end

--- The first font string whose text starts with the given text.
-- @param prefix the start of the text
-- @return the font string, or nil
local function TextStarting(prefix)
    for _, f in ipairs(world.frames) do
        if f.kind == "FontString" and type(f.text) == "string" and f.text:sub(1, #prefix) == prefix then
            return f
        end
    end
end

do
    -- The Kept tab: every kept item, in the bags or not, each with Forget. The keep settings are
    -- off here, so only the list shows (a setting's keeps have their own scenario).
    Start({ bags = StandardBags(), db = { kept = { [77] = true, [88] = true },
        settings = { keepEpics = false, keepSoulbound = false } } })
    world.itemInfo = { [77] = { name = "Old Cloak", link = "|Hitem:77|h[Old Cloak]|h", quality = 3, level = 25, icon = 9 } }
    _G.SlashCmdList.UNMAKER("")
    local green = ShownRows()[4]
    green.check:SetChecked(false)
    green.check:GetScript("OnClick")(green.check)
    _G.UnmakerFrameTab4:GetScript("OnClick")(_G.UnmakerFrameTab4)
    Check("tab 4 is Kept, and Settings moved to tab 5", world.tab == 4 and _G.UnmakerFrameTab5 ~= nil)
    local rows = KeptRows()
    Check("Kept lists every kept item, A to Z, one the game hasn't loaded last", #rows == 3
        and rows[1].itemText.text:find("Green Vest", 1, true) and rows[2].itemText.text:find("Old Cloak", 1, true)
        and rows[3].itemText.text == "Item 88")
    Check("it says which are in the bags", rows[1].bagText.text == "In bags" and rows[2].bagText.text == "")
    Check("and how many there are", TextStarting("Kept items") and TextStarting("Kept items").text == "Kept items (3)")
    world.itemInfo[88] = { name = "Zed Helm", link = "|Hitem:88|h[Zed Helm]|h", quality = 2, level = 30, icon = 4 }
    Fire("GET_ITEM_INFO_RECEIVED", 88, true)
    Check("when the game loads an item, its name shows", KeptRows()[3].itemText.text:find("Zed Helm", 1, true))
    rows[2]:GetScript("OnEnter")(rows[2])
    Check("hovering a row shows the item's tooltip", world.tooltip == "|Hitem:77|h[Old Cloak]|h")
    rows[2]:GetScript("OnLeave")(rows[2])

    rows[1].forget:GetScript("OnClick")(rows[1].forget)
    Check("Forget takes it off the list", _G.UnmakerDB.kept[11] == nil and #KeptRows() == 2
        and TextStarting("Kept items").text == "Kept items (2)")
    _G.UnmakerFrameTab1:GetScript("OnClick")(_G.UnmakerFrameTab1)
    Check("and it is checked again on the Items tab", ShownRows()[4].check.checked == true
        and _G.UnmakerNextButton.text == "Disenchant next (4)")
    _G.UnmakerFrameTab4:GetScript("OnClick")(_G.UnmakerFrameTab4)
    for _ = 1, 2 do
        local row = KeptRows()[1]
        row.forget:GetScript("OnClick")(row.forget)
    end
    Check("with nothing kept, the tab says how to keep something", #KeptRows() == 0
        and TextStarting("Nothing kept") ~= nil and TextStarting("Nothing kept").shown)
end

do
    -- Gear a setting keeps is on the Kept tab without being unchecked by hand.
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    _G.UnmakerFrameTab4:GetScript("OnClick")(_G.UnmakerFrameTab4)
    local rows = KeptRows()
    Check("Kept lists gear a setting keeps (an epic, soulbound boots)", #rows == 2
        and rows[1].itemText.text:find("Bound Boots", 1, true) and rows[2].itemText.text:find("Purple Axe", 1, true))
    Check("with the setting in place of Forget", rows[1].reasonText.text == "Soulbound" and rows[1].reasonText.shown
        and not rows[1].forget.shown and rows[2].reasonText.text == "Epic")
    rows[1]:GetScript("OnEnter")(rows[1])
    local said = table.concat(world.tooltipLines or {}, " ")
    Check("its hover names the setting", said:find("Keep soulbound", 1, true) ~= nil)
    rows[1]:GetScript("OnLeave")(rows[1])
    _G.UnmakerDB.settings.keepSoulbound = false
    _G.UnmakerFrameTab4:GetScript("OnClick")(_G.UnmakerFrameTab4)
    Check("with the setting off it leaves the list", #KeptRows() == 1 and KeptRows()[1].forget.shown == false)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    Fire("UI_ERROR_MESSAGE", 50, "Can't do that while moving")
    Fire("UNIT_SPELLCAST_FAILED", "player", "guid", 13262)
    Check("a failed cast keeps the item on the list", #ShownRows() == 4)
    local _, status = Lines()
    Check("and the status line gives the game's reason, ending in a period",
        status:find("Can't do that while moving. If", 1, true) ~= nil)
    Check("the buttons unlock after a failure", _G.UnmakerNextButton.enabled)
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_FAILED", "player", "guid", 13262)
    Fire("UI_ERROR_MESSAGE", 51, "That item is not a valid target.")
    _, status = Lines()
    Check("the reason shows when the game's message comes after the failure",
        status:find("not a valid target", 1, true) ~= nil and #ShownRows() == 4)
    Fire("UI_ERROR_MESSAGE", 52, "Not enough rage")
    _, status = Lines()
    Check("a later, unrelated error message doesn't change the status line",
        status:find("not a valid target", 1, true) ~= nil)
    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_INTERRUPTED", "player", "guid", 13262)
    Check("an interrupted cast unlocks and keeps the item", _G.UnmakerNextButton.enabled and #ShownRows() == 4)
    Fire("UNIT_SPELLCAST_START", "party1", "guid", 13262)
    Fire("UNIT_SPELLCAST_START", "player", "guid", 999)
    Check("other people's casts and other spells are ignored", _G.UnmakerNextButton.enabled)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    world.inCombat = true
    Fire("PLAYER_REGEN_DISABLED")
    Click(_G.UnmakerNextButton)
    Check("in combat a click casts nothing", #world.casts == 0)
    _G.SlashCmdList.UNMAKER("")
    Check("in combat the window can't close, so it waits", _G.UnmakerFrame.shown)
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("after the fight it closes as asked", not _G.UnmakerFrame.shown)
    Check("nothing touched a protected button in combat", world.blocked == 0)
end

do
    Load({})
    Check("the rules and stats share the addon's table, not globals", world.ns.Rules and world.ns.Stats
        and _G.UnmakerRules == nil and _G.UnmakerStats == nil)
end

do
    Load({ bags = StandardBags() })
    world.inCombat = true
    Fire("ADDON_LOADED", "Unmaker")
    Check("loaded in combat, the window waits to be built", _G.UnmakerFrame == nil)
    _G.SlashCmdList.UNMAKER("")
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("after the fight it is built and opens as asked", _G.UnmakerFrame ~= nil and _G.UnmakerFrame.shown)
end

do
    Start({ bags = StandardBags(), knows = false })
    _G.SlashCmdList.UNMAKER("")
    local count = Lines()
    Check("without Disenchant the window says to learn Enchanting", count:find("Learn Enchanting", 1, true) ~= nil)
    Check("and both buttons stay off", not _G.UnmakerNextButton.enabled and not _G.UnmakerSelectedButton.enabled)
    Click(_G.UnmakerNextButton)
    Check("a click casts nothing", #world.casts == 0)
end

do
    Start({ bags = {} })
    _G.SlashCmdList.UNMAKER("")
    local count = Lines()
    Check("empty bags say there is nothing to disenchant", count:find("Nothing in your bags", 1, true) ~= nil)
end

do
    Start({ bags = StandardBags(), sets = { 12 } })
    _G.SlashCmdList.UNMAKER("")
    Check("items in an equipment set are hidden", #ShownRows() == 3)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    _G.UnmakerFrameTab5:GetScript("OnClick")(_G.UnmakerFrameTab5)
    Check("the Settings tab shows its checkboxes", world.tab == 5)
    local countLine
    for _, f in ipairs(world.frames) do
        if f.kind == "FontString" and f.text and f.text:find("of %d+ checked") then
            countLine = f
        end
    end
    Check("the count line belongs to the Items tab, so it hides on Settings",
        countLine ~= nil and countLine.parent.shown == false)
    local boxes = {}
    for _, f in ipairs(world.frames) do
        if f.kind == "CheckButton" and f.key then
            boxes[f.key] = f
        end
    end
    Check("each setting has a checkbox showing its value", boxes.keepEpics.checked == true
        and boxes.openOnBags.checked == false)
    boxes.keepEpics:SetChecked(false)
    boxes.keepEpics:GetScript("OnClick")(boxes.keepEpics)
    Check("turning off Keep epics saves it", _G.UnmakerDB.settings.keepEpics == false)
    local settingsPanel = boxes.keepEpics.parent
    local history = settingsPanel.historyDropdown
    Check("Settings has the history length, 500 at first", history ~= nil and Picked(history) == "500 disenchants"
        and #MenuChoices(history) == 4)
    Check("its hint says totals count everything", settingsPanel.historyHint.text:find("count every", 1, true))
    Pick(history, "10,000 disenchants")
    Check("picking 10,000 saves it", _G.UnmakerDB.settings.historyMax == 10000
        and Picked(history) == "10,000 disenchants")
    _G.UnmakerFrameTab1:GetScript("OnClick")(_G.UnmakerFrameTab1)
    Check("and the epic is checked now", ShownRows()[1].check.checked == true)
end

do
    Start({ bags = StandardBags() })
    world.callbacks["ContainerFrame.OpenAllBags"]()
    Check("opening bags doesn't open Unmaker while that setting is off", not _G.UnmakerFrame.shown)
    _G.UnmakerDB.settings.openOnBags = true
    world.callbacks["ContainerFrame.OpenBag"]()
    Check("with Open with my bags on, it opens with the bags", _G.UnmakerFrame.shown)
    local bagButton = _G.UnmakerOpenButton
    Check("the Unmaker button shows with the bags, its own frame, not the bag window's", bagButton ~= nil
        and bagButton.shown and bagButton.parent == _G.UIParent)
    bagButton:GetScript("OnClick")(bagButton, "LeftButton")
    Check("which closes and opens the window", not _G.UnmakerFrame.shown)

    local box
    for _, f in ipairs(world.frames) do
        if f.kind == "CheckButton" and f.key == "bagButton" then
            box = f
        end
    end
    box:SetChecked(false)
    box:GetScript("OnClick")(box)
    Check("Settings can hide the button", _G.UnmakerDB.settings.bagButton == false and not bagButton.shown)
    box:SetChecked(true)
    box:GetScript("OnClick")(box)
    Check("and show it again", bagButton.shown)
    _G.SlashCmdList.UNMAKER("")
    Check("/unmaker still opens the window", _G.UnmakerFrame.shown)
end

--- Open or close the game's bags the way Blizzard does: the bag state changes, then the event.
-- @param open true to open, false to close
-- @param event the EventRegistry event to fire
local function Bags(open, event)
    world.bagsOpen = open
    world.callbacks[event]()
end

do
    Start({ bags = StandardBags(), db = { settings = { openOnBags = true } } })
    Bags(true, "ContainerFrame.OpenAllBags")
    Check("Open with my bags opens it with the bags", _G.UnmakerFrame.shown)
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("and closes it when the bags close", not _G.UnmakerFrame.shown)

    -- Bags shown one window each close one at a time; Unmaker waits for the last one.
    Bags(true, "ContainerFrame.OpenBag")
    world.callbacks["ContainerFrame.CloseBag"]()
    Check("it stays open while another bag window is still open", _G.UnmakerFrame.shown)
    Bags(false, "ContainerFrame.CloseBag")
    Check("and closes with the last bag window", not _G.UnmakerFrame.shown)

    -- It follows the bags however the window was opened.
    _G.SlashCmdList.UNMAKER("")
    Bags(true, "ContainerFrame.OpenBag")
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("a window opened with /um closes with the bags too", not _G.UnmakerFrame.shown)

    Bags(true, "ContainerFrame.OpenBag")
    _G.SlashCmdList.UNMAKER("")
    _G.SlashCmdList.UNMAKER("")
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("closing and opening it by hand while the bags are open, it still closes with them",
        not _G.UnmakerFrame.shown)

    -- The game also closes all bags when a vendor or mailbox closes: Unmaker goes with them.
    _G.SlashCmdList.UNMAKER("")
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("the game closing all bags closes a /um window too", not _G.UnmakerFrame.shown)

    Bags(true, "ContainerFrame.OpenBag")
    world.inCombat = true
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("in combat it waits", _G.UnmakerFrame.shown)
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("and closes when the fight ends", not _G.UnmakerFrame.shown)

    -- Bags opened and closed again in one fight: nothing pops up when it ends.
    world.inCombat = true
    Bags(true, "ContainerFrame.OpenAllBags")
    Bags(false, "ContainerFrame.CloseAllBags")
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("bags opened and closed in one fight leave it closed after", not _G.UnmakerFrame.shown)

    -- Open with the bags, then the bags closed and opened again in one fight: it stays open after.
    Bags(true, "ContainerFrame.OpenAllBags")
    world.inCombat = true
    Bags(false, "ContainerFrame.CloseAllBags")
    Bags(true, "ContainerFrame.OpenAllBags")
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("bags closed and opened again in one fight leave it open after", _G.UnmakerFrame.shown)
    Bags(false, "ContainerFrame.CloseAllBags")

    -- The backpack button shows and hides the combined bag window with no bag event.
    local combined = _G.ContainerFrameCombinedBags
    world.bagsOpen = true
    combined.hooks.OnShow(combined)
    Check("the combined bag window opening by itself opens it", _G.UnmakerFrame.shown)
    world.bagsOpen = false
    combined.hooks.OnHide(combined)
    Check("and its hiding closes it", not _G.UnmakerFrame.shown)
end

do
    Start({ bags = StandardBags() })
    _G.UnmakerDB.settings.openOnBags = false
    _G.SlashCmdList.UNMAKER("")
    Bags(true, "ContainerFrame.OpenBag")
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("with the setting off, closing the bags leaves it open", _G.UnmakerFrame.shown)
end

do
    -- Saved with the bag button off: it starts hidden.
    Start({ bags = StandardBags(), db = { settings = { bagButton = false } } })
    Check("a saved choice to hide the button holds after a reload", not _G.UnmakerOpenButton.shown)
end

do
    -- The Unmaker button follows the bag windows, can be dragged anywhere, and shows in combat.
    -- A /reload in combat: the window waits for the fight to end, the button doesn't.
    Load({ bags = StandardBags() })
    world.inCombat = true
    Fire("ADDON_LOADED", "Unmaker")
    local bags, single = _G.ContainerFrameCombinedBags, _G.ContainerFrame1
    bags.right, bags.top = 1500, 400
    local button = _G.UnmakerOpenButton
    Check("button: made at once in combat, before the window", button ~= nil and button.shown
        and _G.UnmakerFrame == nil and world.blocked == 0)
    button:GetScript("OnClick")(button, "RightButton")
    Check("button: at the bottom right of the screen, never anchored to a bag window",
        button.shown and button.point[1] == "BOTTOMRIGHT" and button.point[2] == _G.UIParent
        and button.point[3] == "BOTTOMRIGHT" and button.point[4] == -20 and button.point[5] == 320)
    Check("button: drawn above the bag windows, so a taller one can't cover it", button.strata == "HIGH")
    local function RunTimers()
        local timers = world.timers
        world.timers = {}
        for _, fn in ipairs(timers) do
            fn()
        end
    end
    bags.shown, single.shown = false, false
    bags.hooks.OnHide(bags)
    RunTimers()
    Check("button: hides when the bags close", not button.shown)
    single.shown, single.right, single.top = true, 1600, 300
    single.hooks.OnShow(single)
    RunTimers()
    Check("button: shows again, at the same spot, when a bag window opens", button.shown and button.point[4] == -20)
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")

    button.centerX, button.centerY = 300.4, 500.6
    button:GetScript("OnDragStart")(button)
    button:GetScript("OnDragStop")(button)
    Check("button: a drag keeps its spot, not the game's layout file", _G.UnmakerDB.buttonSpot.x == 300
        and _G.UnmakerDB.buttonSpot.y == 501 and button.point[1] == "CENTER" and not button.userPlaced)

    single.shown = false
    single.hooks.OnHide(single)
    RunTimers()
    Check("button: with no bag window open, the default hides it", not button.shown)
    local box
    for _, f in ipairs(world.frames) do
        if f.kind == "CheckButton" and f.key == "bagButtonWithBags" then
            box = f
        end
    end
    box:SetChecked(false)
    box:GetScript("OnClick")(box)
    Check("button: with 'only while my bags are open' off, it stays on the screen (a bag addon)",
        button.shown and _G.UnmakerDB.settings.bagButtonWithBags == false)
    button:GetScript("OnClick")(button, "RightButton")
    Check("button: a right-click forgets the spot and puts it back at the bottom right",
        _G.UnmakerDB.buttonSpot == nil and button.point[3] == "BOTTOMRIGHT" and button.point[4] == -20)
    world.tooltipLines = {}
    button:GetScript("OnEnter")(button)
    Check("button: its hover says how to move it and put it back", world.tooltipLines[1] == "Unmaker"
        and world.tooltipLines[2]:find("right-click", 1, true) ~= nil)
    button:GetScript("OnLeave")(button)
end

do
    Start({ bags = StandardBags() })
    _G.UnmakerDB.settings.openOnLoot = true
    Fire("BAG_UPDATE_DELAYED")
    Check("bag updates with nothing new don't open it", not _G.UnmakerFrame.shown)
    world.bags[2] = { [1] = Gear(21, "New Gloves", 2, { equipLoc = "INVTYPE_HAND" }) }
    Fire("BAG_UPDATE_DELAYED")
    Check("with Open when I loot on, new gear opens it", _G.UnmakerFrame.shown)
end

do
    -- Settings are shared by every character, so an alt without Enchanting has them on too.
    Start({ bags = StandardBags(), knows = false })
    _G.UnmakerDB.settings.openOnLoot = true
    _G.UnmakerDB.settings.openOnBags = true
    Fire("BAG_UPDATE_DELAYED")
    world.bags[2] = { [1] = Gear(21, "New Gloves", 2, { equipLoc = "INVTYPE_HAND" }) }
    Fire("BAG_UPDATE_DELAYED")
    Check("Open when I loot does nothing on a character without Disenchant", not _G.UnmakerFrame.shown)
    world.callbacks["ContainerFrame.OpenBag"]()
    Check("Open with my bags does nothing on a character without Disenchant", not _G.UnmakerFrame.shown)
    _G.SlashCmdList.UNMAKER("")
    Check("but /unmaker still opens it there", _G.UnmakerFrame.shown)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local panel = _G.UnmakerNextButton.parent
    for slot = 4, 16 do
        world.bags[0][slot] = Gear(100 + slot, "Extra " .. string.format("%02d", slot), 2)
    end
    Fire("BAG_UPDATE_DELAYED")
    local first = ShownRows()[1].row.name
    panel:GetScript("OnMouseWheel")(panel, -1)
    Check("the mouse wheel scrolls the list", ShownRows()[1].row.name ~= first)
    panel:GetScript("OnMouseWheel")(panel, 1)
    Check("and back", ShownRows()[1].row.name == first)
    local bar
    for _, child in ipairs(panel.children) do
        if child.template == "MinimalScrollBar" then
            bar = child
        end
    end
    Check("a scroll bar shows beside the longer list, at the top", bar and bar.shown and bar.percentage == 0)
    bar:SetScrollPercentage(1)
    Check("dragging it down shows the last rows", bar.last > 0 and bar.first == bar.last
        and ShownRows()[1].row.name ~= first)
    bar:SetScrollPercentage(0)
    Check("and back up", ShownRows()[1].row.name == first)
    _G.UnmakerFrame:GetScript("OnDragStart")(_G.UnmakerFrame)
    Check("the window can be dragged", _G.UnmakerFrame.moving)
    _G.UnmakerFrame:GetScript("OnDragStop")(_G.UnmakerFrame)
    Check("and dropped", not _G.UnmakerFrame.moving)
end

do
    Start({ bags = StandardBags() })
    local point = _G.UnmakerFrame.point
    Check("the window starts in the middle of the screen", point[1] == "CENTER" and point[2] == _G.UIParent
        and point[4] == 0 and point[5] == 0)
    world.dropAt = { "TOPLEFT", _G.UIParent, "TOPLEFT", 120.5, -80 }
    _G.UnmakerFrame:GetScript("OnDragStart")(_G.UnmakerFrame)
    _G.UnmakerFrame:GetScript("OnDragStop")(_G.UnmakerFrame)
    local saved = _G.UnmakerCharDB.position
    Check("dropping the window saves where it is, for this character", saved ~= nil and saved.point == "TOPLEFT"
        and saved.relativePoint == "TOPLEFT" and saved.x == 120.5 and saved.y == -80)
    Check("and Unmaker keeps the spot itself, not the game's layout file", _G.UnmakerFrame.userPlaced == false)

    Check("not for the whole account", _G.UnmakerDB.position == nil)
    local db, charDB = _G.UnmakerDB, _G.UnmakerCharDB
    Start({ bags = StandardBags(), db = db, charDB = charDB })
    point = _G.UnmakerFrame.point
    Check("after a reload the window opens where it was left", point[1] == "TOPLEFT"
        and point[2] == _G.UIParent and point[3] == "TOPLEFT" and point[4] == 120.5 and point[5] == -80)
    Start({ bags = StandardBags(), db = db })
    point = _G.UnmakerFrame.point
    Check("another character's window opens in the middle until it is moved there", point[1] == "CENTER"
        and point[4] == 0 and point[5] == 0)

    Start({ bags = StandardBags() })
    _G.UnmakerFrame:GetScript("OnDragStart")(_G.UnmakerFrame)
    world.inCombat = true
    world.dropAt = { "BOTTOM", _G.UIParent, "BOTTOM", 5, 5 }
    _G.UnmakerFrame:GetScript("OnDragStop")(_G.UnmakerFrame)
    Check("a drop that the game blocks in combat saves nothing", _G.UnmakerCharDB.position == nil)
end

--- The text of the window's line that starts with "Unmade:".
-- @return the text, or ""
local function UnmadeLine()
    for _, f in ipairs(world.frames) do
        if f.kind == "FontString" and f.text and f.text:find("^Unmade:") then
            return f.text
        end
    end
    return ""
end

--- Every text on a panel's own font strings and on its children's, joined.
-- @param panel a fake frame
-- @return all the text
local function PanelText(panel)
    local parts = {}
    local function Walk(f)
        if f.text then
            parts[#parts + 1] = f.text
        end
        for _, child in ipairs(f.children) do
            if child.shown ~= false then
                Walk(child)
            end
        end
    end
    Walk(panel)
    return table.concat(parts, "\n")
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Check("before any disenchant the Unmade line shows zeros", UnmadeLine():find("0 this session", 1, true) ~= nil)
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2, { { name = "Strange Dust", quantity = 2, quality = 1 } })
    local db = _G.UnmakerDB
    Check("a disenchant through Unmaker is recorded", db.stats.total == 1 and #db.history == 1
        and db.history[1].name == "Blue Ring" and db.history[1].character == "Tester")
    Check("with the loot it gave", db.history[1].mats[1] and db.history[1].mats[1].name == "Strange Dust"
        and db.stats.mats["Strange Dust"].count == 2)
    Check("the Unmade line counts it", UnmadeLine():find("1 this session", 1, true) ~= nil
        and UnmadeLine():find("1 lifetime", 1, true) ~= nil)

    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    Check("a Disenchant cast from the spellbook isn't recorded", db.stats.total == 1)
    Fire("LOOT_READY")
    Fire("LOOT_CLOSED")
    Fire("BAG_UPDATE_DELAYED")

    Click(_G.UnmakerNextButton)
    world.now = world.now + 5
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    Check("a cast that starts long after a click isn't credited to that item", db.stats.total == 1)
    Fire("LOOT_READY")
    Fire("LOOT_CLOSED")
    Fire("BAG_UPDATE_DELAYED")

    Click(_G.UnmakerNextButton)
    Fire("UNIT_SPELLCAST_FAILED", "player", "guid", 13262)
    Check("a failed cast isn't recorded", db.stats.total == 1)
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    world.loot = { { name = "Lesser Magic Essence", quantity = 1, quality = 2 } }
    Fire("UNIT_SPELLCAST_START", "player", "guid", 13262)
    Fire("LOOT_READY")
    Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
    Check("loot that shows before the cast reports success is still recorded",
        _G.UnmakerDB.history[1].mats[1] and _G.UnmakerDB.history[1].mats[1].name == "Lesser Magic Essence")
end

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2, { { name = "Strange Dust", quantity = 2, quality = 1 } })
    Click(_G.UnmakerNextButton)
    FinishCast(0, 1, { { name = "Strange Dust", quantity = 1, quality = 1 } })

    _G.UnmakerFrameTab2:GetScript("OnClick")(_G.UnmakerFrameTab2)
    Check("tab 2 is Stats", world.tab == 2)
    local statsPanel
    for _, f in ipairs(world.frames) do
        if f.parent == _G.UnmakerFrame and f.isStats then
            statsPanel = f
        end
    end
    local text = statsPanel and PanelText(statsPanel) or ""
    Check("the Stats tab shows lifetime and quality counts", text:find("Lifetime", 1, true) ~= nil
        and text:find("Uncommon", 1, true) ~= nil)
    Check("and lifetime materials", text:find("3 Strange Dust", 1, true) ~= nil
        or (text:find("Strange Dust", 1, true) ~= nil and text:find("3", 1, true) ~= nil))
    Check("the Items list hides on the Stats tab", _G.UnmakerNextButton.parent.shown == false)

    local db = _G.UnmakerDB
    Check("each disenchant is saved with the character's realm", db.history[1].realm == "Testrealm")
    Check("and counted for that character too", db.characters["Tester-Testrealm"].total == 2)

    _G.UnmakerFrameTab3:GetScript("OnClick")(_G.UnmakerFrameTab3)
    Check("tab 3 is History", world.tab == 3)
    local historyRows = {}
    local headers = {}
    for _, f in ipairs(world.frames) do
        if f.historyRow and f.shown then
            historyRows[#historyRows + 1] = f
        end
        if f.sortKey then
            headers[f.sortKey] = f
        end
    end
    Check("History lists both disenchants", #historyRows == 2)
    Check("newest first by default", historyRows[1].entry.name == "Green Vest")
    headers.name:GetScript("OnClick")(headers.name)
    Check("clicking the Item heading sorts by name", historyRows[1].entry.name == "Blue Ring")
    headers.time:GetScript("OnClick")(headers.time)
    Check("clicking the When heading sorts newest first again", historyRows[1].entry.name == "Green Vest")
    Check("each row shows its loot as a count and an icon", historyRows[1].mats[1].count.text == "1"
        and historyRows[1].mats[1].shown and not historyRows[1].mats[2].shown)
    -- At 520 wide the extra room goes to the item's name (in game the names were cut short with a gap
    -- right of When); When still ends clear of the scroll bar, as it did at 480.
    local row = historyRows[1]
    Check("History: the item's name gets the wider window's room, When ends 17 short of the row",
        row.itemText.width == 175 and row.whenText.point[4] + row.whenText.width == row.width - 17)
    world.tooltipLines = {}
    historyRows[1]:GetScript("OnEnter")(historyRows[1])
    Check("hovering a history row shows the item and who unmade it",
        world.tooltip ~= nil and world.tooltipLines[1]:find("Tester", 1, true) ~= nil)
    Check("and what it gave, names in full", world.tooltipLines[2] == "Got 1 Strange Dust")
    historyRows[1]:GetScript("OnLeave")(historyRows[1])
end

do
    Load({})
    Check("the key binding has a name in the game's Key Bindings menu",
        _G["BINDING_NAME_CLICK UnmakerNextButton:LeftButton"] ~= nil and _G.BINDING_HEADER_UNMAKER == "Unmaker")
    Fire("ADDON_LOADED", "SomeOtherAddon")
    Check("another addon loading changes nothing", _G.UnmakerFrame == nil)
end
do
    -- Saved by an older version: history from another character, and no per-character totals.
    local old = { stats = { total = 1, bestSession = 1 }, history = {
        { itemID = 7, name = "Old Cloak", quality = 2, level = 9, character = "Alt", time = 1762800000,
            mats = { { name = "Strange Dust", quantity = 4 } } },
    } }
    Start({ bags = StandardBags(), db = old })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2, { { name = "Lesser Magic Essence", quantity = 1, quality = 2 } })
    _G.UnmakerFrameTab2:GetScript("OnClick")(_G.UnmakerFrameTab2)
    local statsPanel
    for _, f in ipairs(world.frames) do
        if f.parent == _G.UnmakerFrame and f.isStats then
            statsPanel = f
        end
    end
    local dropdown = statsPanel.viewDropdown
    local function Show(label)
        Pick(dropdown, label)
        return Picked(dropdown), PanelText(statsPanel)
    end
    local names = {}
    for index, choice in ipairs(MenuChoices(dropdown)) do
        names[index] = choice.text
    end
    Check("the character dropdown lists all characters, then each A to Z",
        table.concat(names, ",") == "All characters,Alt,Tester")
    Check("the Stats tab starts on all characters", Picked(dropdown) == "All characters"
        and PanelText(statsPanel):find("Lifetime\n2", 1, true) ~= nil)
    local label, text = Show("Alt")
    Check("picking a character shows its stats, rebuilt from old history", label == "Alt"
        and text:find("Lifetime\n1", 1, true) ~= nil and text:find("4 Strange Dust", 1, true) ~= nil
        and text:find("This session\n-", 1, true) ~= nil)
    label, text = Show("Tester")
    Check("this character shows its own session", label == "Tester"
        and text:find("Lifetime\n1", 1, true) ~= nil and text:find("This session\n1", 1, true) ~= nil
        and text:find("Lesser Magic Essence", 1, true) ~= nil and text:find("Strange Dust", 1, true) == nil)
    label, text = Show("All characters")
    Check("and all characters again", label == "All characters" and text:find("Lifetime\n2", 1, true) ~= nil)
end

-- Items tab: quality and item level filters, vendor price and sortable columns ----------------

--- The shown rows' item names, top first.
-- @return the names joined with commas
local function ShownNames()
    local names = {}
    for _, rowFrame in ipairs(ShownRows()) do
        names[#names + 1] = rowFrame.row.name
    end
    return table.concat(names, ",")
end

--- Bags with item levels and vendor prices on the standard items.
-- @return the bags
local function PricedBags()
    local bags = StandardBags()
    bags[0][1].level, bags[0][1].sell = 10, 120 -- Green Vest
    bags[0][2].level = 20 -- Blue Ring, no vendor price
    bags[0][3].level, bags[0][3].sell = 30, 500 -- Purple Axe
    bags[1][1].level = 25 -- Bound Boots
    return bags
end

do
    Start({ bags = PricedBags() })
    _G.SlashCmdList.UNMAKER("")
    local panel = _G.UnmakerNextButton.parent
    Check("the Items tab has a quality filter starting at any", panel.qualityDropdown ~= nil
        and Picked(panel.qualityDropdown) == "Any quality" and panel.minLevelBox ~= nil and panel.maxLevelBox ~= nil)
    Check("rows start in quality order", ShownNames() == "Purple Axe,Blue Ring,Bound Boots,Green Vest")
    local rows = ShownRows()
    Check("each row shows its item level and vendor price", rows[4].levelText.text == "10"
        and rows[4].vendorText.text == "<money 120>" and rows[2].vendorText.text == "-")

    Pick(panel.qualityDropdown, "Uncommon & down")
    Check("Uncommon & down hides rare and epic gear", ShownNames() == "Bound Boots,Green Vest")
    Check("the count says what the filters hide", (Lines()):find("1 of 2 checked (2 hidden by filters)", 1, true) ~= nil)
    Check("Disenchant next counts the shown rows", _G.UnmakerNextButton.text == "Disenchant next (1)")
    Fire("BAG_UPDATE_DELAYED")
    Check("a bag change keeps the filter", ShownNames() == "Bound Boots,Green Vest")
    Click(_G.UnmakerNextButton)
    Check("Disenchant next takes the first checked row you see, never a hidden one",
        #world.casts == 1 and world.casts[1].bag == 0 and world.casts[1].slot == 1)
end

do
    Start({ bags = PricedBags() })
    _G.SlashCmdList.UNMAKER("")
    local panel = _G.UnmakerNextButton.parent
    Type(panel.minLevelBox, "15")
    Type(panel.maxLevelBox, "25")
    Check("an item level range filters by each item's level", ShownNames() == "Blue Ring,Bound Boots")
    Type(panel.minLevelBox, "")
    Type(panel.maxLevelBox, "")

    local function SortBy(key)
        local button = panel.sortButtons[key]
        button:GetScript("OnClick")(button)
    end
    SortBy("vendor")
    Check("Vendor sorts highest first, items with no price last", ShownNames() == "Purple Axe,Green Vest,Blue Ring,Bound Boots"
        and panel.headerTexts.vendor.text:find("NPE_ArrowDown", 1, true) ~= nil)
    SortBy("vendor")
    Check("again reverses it, still with no price last", ShownNames() == "Green Vest,Purple Axe,Blue Ring,Bound Boots")
    SortBy("ilvl")
    Check("ilvl sorts highest first", ShownNames() == "Purple Axe,Bound Boots,Blue Ring,Green Vest"
        and panel.headerTexts.vendor.text == "Vendor")
    SortBy("name")
    Check("Item sorts A to Z", ShownNames() == "Blue Ring,Bound Boots,Green Vest,Purple Axe")
    Click(_G.UnmakerNextButton)
    Check("Disenchant next follows the sort: the first checked row in it", #world.casts == 1
        and world.casts[1].bag == 0 and world.casts[1].slot == 2)
end

do
    -- Only something to disenchant counts: gear a setting keeps (soulbound here) starts unchecked.
    Start({ bags = StandardBags() })
    _G.UnmakerDB.settings.openOnLoot = true
    world.bags[2] = { [1] = Gear(41, "Quest Sword", 2, { bound = true, classID = 2, equipLoc = "INVTYPE_WEAPON" }) }
    Fire("BAG_UPDATE_DELAYED")
    Check("Open when I loot doesn't open for kept gear (Keep soulbound)", not _G.UnmakerFrame.shown)
    _G.UnmakerDB.kept[42] = true
    world.bags[2][2] = Gear(42, "Kept Gloves", 2, { equipLoc = "INVTYPE_HAND" })
    Fire("BAG_UPDATE_DELAYED")
    Check("nor for gear on the Kept list", not _G.UnmakerFrame.shown)
end

do
    -- A fishing pole swap (another addon, or by hand) puts the weapon worn a moment ago in the bags.
    local sword = Gear(43, "Plain Sword", 2, { classID = 2, equipLoc = "INVTYPE_WEAPON" })
    Start({ bags = StandardBags(), equipped = { [16] = sword.hyperlink } })
    _G.UnmakerDB.settings.openOnLoot = true
    Fire("BAG_UPDATE_DELAYED")
    world.equipped[16] = "|Hitem:6256|h[Fishing Pole]|h"
    world.bags[2] = { [1] = sword }
    Fire("BAG_UPDATE_DELAYED")
    Check("Open when I loot doesn't open for gear just taken off", not _G.UnmakerFrame.shown)
    world.bags[2][2] = Gear(44, "New Gloves", 2, { equipLoc = "INVTYPE_HAND" })
    Fire("BAG_UPDATE_DELAYED")
    Check("but still opens for new loot after it", _G.UnmakerFrame.shown)
end

do
    -- Open with my bags follows the bags whatever they hold: only kept gear, or nothing at all.
    Start({ bags = { [0] = { [1] = Gear(14, "Bound Boots", 2, { bound = true, equipLoc = "INVTYPE_FEET" }) } },
        db = { settings = { openOnBags = true } } })
    Bags(true, "ContainerFrame.OpenAllBags")
    Check("Open with my bags opens even when everything is kept", _G.UnmakerFrame.shown)
    Bags(false, "ContainerFrame.CloseAllBags")
    Check("and closes with them", not _G.UnmakerFrame.shown)
    world.bags = {}
    Bags(true, "ContainerFrame.OpenAllBags")
    Check("it opens with bags holding nothing to disenchant", _G.UnmakerFrame.shown)
end

do
    -- Open when I loot still sees gear the filters hide.
    Start({ bags = PricedBags() })
    _G.UnmakerDB.settings.openOnLoot = true
    _G.SlashCmdList.UNMAKER("")
    Pick(_G.UnmakerNextButton.parent.qualityDropdown, "Uncommon & down")
    _G.SlashCmdList.UNMAKER("")
    world.bags[2] = { [1] = Gear(31, "New Ring", 3, { equipLoc = "INVTYPE_FINGER" }) }
    Fire("BAG_UPDATE_DELAYED")
    Check("Open when I loot opens for new gear even if the filters hide it", _G.UnmakerFrame.shown)
end

-- Stats tab chart ---------------------------------------------------------------------------

do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    _G.UnmakerFrameTab2:GetScript("OnClick")(_G.UnmakerFrameTab2)
    local statsPanel
    for _, f in ipairs(world.frames) do
        if f.parent == _G.UnmakerFrame and f.isStats then
            statsPanel = f
        end
    end
    Check("with nothing unmade in 14 days, no chart", not statsPanel.chart.shown)
    _G.UnmakerFrameTab1:GetScript("OnClick")(_G.UnmakerFrameTab1)
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2)
    Click(_G.UnmakerNextButton)
    FinishCast(0, 1)
    _G.UnmakerFrameTab2:GetScript("OnClick")(_G.UnmakerFrameTab2)
    local chart = statsPanel.chart
    Check("after disenchanting, the Stats tab shows a 14-day chart", chart.shown and #chart.bars == 14)
    Check("today's bar is full height and gold; earlier days have none", chart.bars[14].shown
        and chart.bars[14].height == chart.barArea and chart.bars[14].colorTexture[1] == 1 and not chart.bars[1].shown)
    Check("the chart says its busiest day's count", chart.topText.text == "2")
    Pick(statsPanel.viewDropdown, "Tester")
    Check("it follows the character dropdown", chart.shown and chart.bars[14].shown)
end

-- History: who unmade it and a character filter ---------------------------------------------

do
    local old = { stats = { total = 1, bestSession = 1 }, history = {
        { itemID = 7, name = "Old Cloak", quality = 2, level = 9, character = "Alt", time = 1762800000,
            mats = { { name = "Strange Dust", quantity = 4 } } },
    } }
    Start({ bags = StandardBags(), db = old })
    _G.SlashCmdList.UNMAKER("")
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2)
    _G.UnmakerFrameTab3:GetScript("OnClick")(_G.UnmakerFrameTab3)
    local panel, headers = nil, {}
    local function Shown()
        local names = {}
        for _, f in ipairs(world.frames) do
            if f.historyRow and f.shown then
                names[#names + 1] = f.entry.name .. "/" .. f.whoText.text
            end
        end
        return table.concat(names, ",")
    end
    for _, f in ipairs(world.frames) do
        if f.historyRow then
            panel = f.parent
        end
        if f.sortKey then
            headers[f.sortKey] = f
        end
    end
    Check("History shows who unmade each item", Shown() == "Blue Ring/Tester,Old Cloak/Alt")
    local historyBar
    for _, child in ipairs(panel.children) do
        if child.template == "MinimalScrollBar" then
            historyBar = child
        end
    end
    Check("History's scroll bar hides while every row fits", historyBar and not historyBar.shown)
    local whenOK = false
    for _, f in ipairs(world.frames) do
        if f.historyRow and f.shown and f.entry.name == "Old Cloak" then
            whenOK = f.whenText.text == os.date("%m-%d %H:%M", 1762800000)
        end
    end
    Check("the When column is month-day then time, year-month-day order", whenOK)
    local names = {}
    for index, choice in ipairs(MenuChoices(panel.whoDropdown)) do
        names[index] = choice.text
    end
    Check("the character dropdown lists all characters, then each A to Z",
        table.concat(names, ",") == "All characters,Alt,Tester")
    Pick(panel.whoDropdown, "Alt")
    Check("picking a character shows only theirs, old entries without a realm included",
        Shown() == "Old Cloak/Alt" and Picked(panel.whoDropdown) == "Alt")
    Pick(panel.whoDropdown, "All characters")
    headers.who:GetScript("OnClick")(headers.who)
    Check("the Who heading sorts by character, A to Z", Shown() == "Old Cloak/Alt,Blue Ring/Tester"
        and headers.who.label.text:find("NPE_ArrowUp", 1, true) ~= nil)
    headers.who:GetScript("OnClick")(headers.who)
    Check("clicking it again reverses it", Shown() == "Blue Ring/Tester,Old Cloak/Alt"
        and headers.who.label.text:find("NPE_ArrowDown", 1, true) ~= nil)
    headers.time:GetScript("OnClick")(headers.time)
    Check("another heading moves the arrow there", headers.time.label.text:find("NPE_Arrow", 1, true) ~= nil
        and headers.who.label.text == "Who")
end

do
    -- A Forever character with a surname, after the game started giving a blank realm name.
    -- Its old entries were saved under its first name and the realm the game named then.
    Start({ bags = StandardBags(), surname = "Vale", realmName = "", db = { history = {
        { itemID = 7, name = "Old Gloves", quality = 2, character = "Tester", realm = "Testrealm", time = 5, mats = {} },
    } } })
    Click(_G.UnmakerNextButton)
    FinishCast(0, 2, { { name = "Strange Dust", quantity = 2, quality = 1 } })
    local db = _G.UnmakerDB
    local newest = db.history[#db.history]
    Check("a disenchant is saved under the full name and the remembered realm",
        newest.character == "Tester Vale" and newest.realm == "Testrealm")
    Check("the old first-name entry takes the full name", db.history[1].character == "Tester Vale")
    Check("and counts for the full-name character", db.characters["Tester Vale-Testrealm"] ~= nil
        and db.characters["Tester Vale-Testrealm"].total >= 1)
    Check("no character is saved under the unknown realm", db.characters["Tester Vale-Forever"] == nil)
end


--- True when a tooltip line starts with the given text.
-- @param prefix the start of the line
-- @return true when one does
local function TooltipHas(prefix)
    for _, line in ipairs(world.tooltipLines) do
        if line:sub(1, #prefix) == prefix then
            return true
        end
    end
    return false
end

do
    -- What each item disenchants into: the Gives column, item tooltips and the setting.
    local bags = StandardBags()
    bags[0][1].level = 13 -- Green Vest: green armor, item level 13
    Start({ bags = bags })
    _G.SlashCmdList.UNMAKER("")
    local vest
    for _, row in ipairs(ShownRows()) do
        if row.nameText.text:find("Green Vest", 1, true) then
            vest = row
        end
    end
    Check("Gives: the most likely material first, with its chance", vest.gives[1].text.text == "80%"
        and vest.gives[1].icon.shown and vest.gives[2].text.text == "20%" and vest.gives[3].text.text == ""
        and not vest.gives[3].icon.shown)
    -- In game (2026-12-06) 22 px cut "100%" and "62%" to "1..." and "6...": "12.5%" needs about 30.
    local roomy = true
    for _, cell in ipairs(vest.gives) do
        roomy = roomy and cell.text.width >= 30
    end
    Check("Gives: each chance has room for \"12.5%\", and the cells start right of the ilvl column", roomy
        and vest.gives[1].icon.point[4] > vest.levelText.point[4])
    local axe = ShownRows()[1]
    Check("an epic below the tables' levels shows nothing", axe.gives[1].text.text == "")
    local panel = _G.UnmakerNextButton.parent
    Check("the Gives heading doesn't sort", panel.headerTexts.gives.text == "Gives" and panel.sortButtons.gives == nil)

    Check("the tooltip hook is added once loaded", type(world.tooltipHook) == "function")
    world.tooltipHook(_G.GameTooltip, { id = 11, hyperlink = "|Hitem:11|h[Green Vest]|h" })
    Check("an item tooltip: a title with where the numbers come from, then one line of icons",
        TooltipHas("Disenchants into | Guide") and #world.tooltipLines == 2
        and TooltipHas("|T" .. DUST_ICON .. ":0|t 80% (1-2)   "))
    Check("a material the game has no icon for shows its name", TooltipHas("|T" .. DUST_ICON .. ":0|t 80% (1-2)   Lesser Magic Essence 20% (1-2)"))
    world.tooltipLines = {}
    world.tooltipHook(_G.GameTooltip, { id = 15 })
    Check("not for an item that can't be disenchanted", #world.tooltipLines == 0)
    world.tooltipHook(_G.GameTooltip, { hyperlink = "|Hitem:11|h[Green Vest]|h" })
    Check("an item known by its link only", TooltipHas("Disenchants into"))
    world.tooltipLines = {}
    world.tooltipHook(_G.GameTooltip, {})
    world.tooltipHook(nil, { id = 11 })
    Check("no item, or no tooltip: nothing", #world.tooltipLines == 0)

    vest:GetScript("OnEnter")(vest)
    Check("hovering a row: the hook adds the lines, not the row", #world.tooltipLines == 0)
    _G.UnmakerDB.settings.tooltipResults = false
    world.tooltipHook(_G.GameTooltip, { id = 11 })
    Check("with the setting off, item tooltips don't show it", #world.tooltipLines == 0)
    vest:GetScript("OnEnter")(vest)
    Check("but the Items tab still does", TooltipHas("Disenchants into"))
end

do
    -- The player's own results take over at 5 disenchants of that kind of item.
    local history = {}
    for index = 1, 5 do
        history[index] = { itemID = 11, quality = 2, level = 13, looted = true, time = index,
            mats = { { name = "Strange Dust", link = "|Hitem:10940|h[Strange Dust]|h", quantity = 2 } } }
    end
    -- Loot with no link (an old entry) still shows, with the unknown icon.
    history[1].mats[2] = { name = "Odd Dust", quantity = 1 }
    history[6] = { quality = 2, level = 13, looted = true, time = 6, mats = {} } -- no item ID: left out
    local bags = StandardBags()
    bags[0][1].level = 13
    Start({ bags = bags, db = { history = history } })
    world.tooltipHook(_G.GameTooltip, { id = 11 })
    Check("5 of yours: the tooltip shows your results", TooltipHas("Disenchants into | From 5 of yours")
        and TooltipHas("|T" .. DUST_ICON .. ":0|t 100% (2)   Odd Dust 20%"))
    _G.SlashCmdList.UNMAKER("")
    local vest
    for _, row in ipairs(ShownRows()) do
        if row.nameText.text:find("Green Vest", 1, true) then
            vest = row
        end
    end
    Check("and so does the Gives column", vest.gives[1].text.text == "100%" and vest.gives[2].text.text == "20%"
        and vest.gives[2].icon.texture == 134400)
end

do
    -- A client without the tooltip data hooks: the Items tab still shows the results on hover.
    local bags = StandardBags()
    bags[0][1].level = 13
    Start({ bags = bags, noTooltipHook = true })
    _G.SlashCmdList.UNMAKER("")
    for _, row in ipairs(ShownRows()) do
        if row.nameText.text:find("Green Vest", 1, true) then
            row:GetScript("OnEnter")(row)
        end
    end
    Check("no tooltip hook: the row's tooltip adds the results itself", world.tooltipHook == nil
        and TooltipHas("Disenchants into"))
end

do
    -- The window is narrower than the old 600: the History tab's Got column is icons and counts.
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    Check("the window is 520 wide", _G.UnmakerFrame.width == 520)
end

do
    -- Vendor prices of 1 gold or more leave out the copper, like HouseLedger's day lines.
    local bags = PricedBags()
    bags[0][1].sell = 12345
    Start({ bags = bags })
    _G.SlashCmdList.UNMAKER("")
    local vendor = {}
    for _, row in ipairs(ShownRows()) do
        vendor[row.row.name] = row.vendorText.text
    end
    Check("vendor: from 1 gold the copper is left out", vendor["Green Vest"] == "<money 12300>"
        and vendor["Purple Axe"] == "<money 500>")
end

do
    -- The Got column: each material's count and icon; hovering an icon names it.
    local history = { { itemID = 7, name = "Old Cloak", quality = 2, level = 9, time = 1762800000, looted = true,
        mats = { { name = "Strange Dust", link = "|Hitem:10940|h[Strange Dust]|h", quantity = 2 },
            { name = "Lesser Magic Essence", quantity = 1 } } } }
    Start({ bags = StandardBags(), db = { history = history } })
    _G.SlashCmdList.UNMAKER("")
    _G.UnmakerFrameTab3:GetScript("OnClick")(_G.UnmakerFrameTab3)
    local row
    for _, f in ipairs(world.frames) do
        if f.historyRow and f.shown then
            row = f
        end
    end
    local dust, essence = row.mats[1], row.mats[2]
    Check("Got: a count and an icon per material, no names", dust.count.text == "2" and dust.icon.texture == DUST_ICON
        and essence.count.text == "1" and essence.icon.texture == 134400 and not row.mats[3].shown)
    world.tooltip, world.tooltipLines = nil, {}
    dust:GetScript("OnEnter")(dust)
    Check("Got: hovering an icon shows that material's item tooltip", world.tooltip == "|Hitem:10940|h[Strange Dust]|h")
    dust:GetScript("OnLeave")(dust)
    world.tooltipLines = {}
    essence:GetScript("OnEnter")(essence)
    Check("Got: a material without a link still says its name", world.tooltipLines[1] == "Lesser Magic Essence")
end

--- The Settings tab's panel (the parent of its first checkbox).
-- @return the panel
local function SettingsPanel()
    for _, f in ipairs(world.frames) do
        if f.kind == "CheckButton" and f.key then
            return f.parent
        end
    end
end

-- A key for Disenchant next, set from the Settings tab (not the Items tab, which stays two buttons).
do
    Start({ bags = StandardBags(), bindings = { ["1"] = "ACTIONBUTTON1" } })
    _G.SlashCmdList.UNMAKER("")
    local settings = SettingsPanel()
    local key = settings.keyButton
    local action = "CLICK UnmakerNextButton:LeftButton"
    Check("key: Settings has a key button, showing none set", key ~= nil and key.text == "Set key")
    Check("key: the Items tab has no key or bar button", _G.UnmakerNextButton.parent.keyButton == nil
        and _G.UnmakerNextButton.parent.barButton == nil)
    local function Said()
        return settings.keyStatus.text or ""
    end
    key:GetScript("OnClick")(key, "LeftButton")
    local status = Said()
    Check("key: a click listens for the next key, and says how", key.text == "Press a key" and key.keyboard == true
        and key.propagate == false and status:find("Escape", 1, true) ~= nil)
    world.mods.shift = true
    key:GetScript("OnKeyDown")(key, "LSHIFT")
    Check("key: a modifier alone waits for the key", key.keyboard == true and world.bindingSaves == 0)
    key:GetScript("OnKeyDown")(key, "F")
    world.mods.shift = false
    Check("key: Shift+F now runs Disenchant next, saved like the game's menu",
        world.bindings["SHIFT-F"] == action and world.bindingSaves == 1 and key.keyboard == false
        and key.text == "Key: SHIFT-F")

    key:GetScript("OnClick")(key, "LeftButton")
    key:GetScript("OnKeyDown")(key, "1")
    status = Said()
    Check("key: a key with another use isn't taken; the button asks, and the keyboard goes back to the game",
        world.bindings["1"] == "ACTIONBUTTON1" and status:find("Action Button 1", 1, true) ~= nil
        and key.text == "Use 1?" and key.keyboard == false)
    key:GetScript("OnClick")(key, "RightButton")
    Check("key: a right-click on the question keeps both keys as they were", world.bindings["1"] == "ACTIONBUTTON1"
        and world.bindings["SHIFT-F"] == action and key.text == "Key: SHIFT-F")
    key:GetScript("OnClick")(key, "LeftButton")
    key:GetScript("OnKeyDown")(key, "1")
    key:GetScript("OnClick")(key, "LeftButton")
    Check("key: a click on the question takes it, and the old key is freed", world.bindings["1"] == action
        and world.bindings["SHIFT-F"] == nil and key.text == "Key: 1")

    key:GetScript("OnClick")(key, "LeftButton")
    key:GetScript("OnKeyDown")(key, "ESCAPE")
    Check("key: Escape stops listening and changes nothing", key.keyboard == false and world.bindings["1"] == action
        and key.text == "Key: 1")

    key:GetScript("OnClick")(key, "RightButton")
    Check("key: a right-click clears it", world.bindings["1"] == nil and key.text == "Set key")

    world.bindings.G = action
    Fire("UPDATE_BINDINGS")
    Check("key: a change in the game's own menu shows here", key.text == "Key: G")

    -- Listening never outlives the window or the tab: the keyboard always goes back to the game.
    key:GetScript("OnClick")(key, "LeftButton")
    _G.UnmakerFrameTab2:GetScript("OnClick")(_G.UnmakerFrameTab2)
    Check("key: another tab stops listening", key.keyboard == false and key.text == "Key: G")
    _G.UnmakerFrameTab1:GetScript("OnClick")(_G.UnmakerFrameTab1)
    key:GetScript("OnClick")(key, "LeftButton")
    _G.UnmakerFrame.hooks.OnHide(_G.UnmakerFrame)
    Check("key: closing the window stops listening", key.keyboard == false and key.text == "Key: G")

    world.inCombat = true
    Fire("PLAYER_REGEN_DISABLED")
    key:GetScript("OnClick")(key, "LeftButton")
    Check("key: not in combat", key.keyboard ~= true and key.text == "Key: G")
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
end

-- An action bar button for Disenchant next: a macro picked up onto the cursor.
do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local bar = SettingsPanel().barButton
    Check("bar: Settings has a button to drag to an action bar", bar ~= nil and bar.drag == "LeftButton")
    bar:GetScript("OnDragStart")(bar)
    Check("bar: dragging it puts a /click macro on the cursor", #world.macros == 1
        and world.macros[1].body == "/click UnmakerNextButton" and world.macros[1].icon == 136244 and world.picked == 1)
    world.picked = nil
    bar:GetScript("OnClick")(bar)
    local status = SettingsPanel().keyStatus.text
    Check("bar: a click does the same, reusing the macro, and says where to drop it", #world.macros == 1
        and world.picked == 1 and status:find("action bar", 1, true) ~= nil)
end

-- The compact view: the next item and its button, without the list and tabs.
do
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local window = _G.UnmakerFrame
    window.left, window.top = 100, 700
    local panel = _G.UnmakerNextButton.parent
    local toggle = window.compactToggle
    Check("compact: the title bar has Blizzard's condense button", toggle ~= nil
        and toggle.template == "MaximizeMinimizeButtonFrameTemplate")
    Check("compact: its button is the close button's size, just left of it, as on the World Map",
        toggle.width == 24 and toggle.height == 24 and toggle.point[1] == "RIGHT"
        and toggle.point[2] == window.CloseButton and toggle.point[3] == "LEFT" and toggle.point[4] == -1)
    Check("the cast buttons fit Blizzard's 26-pixel button bar: 22 high, 4 up",
        _G.UnmakerNextButton.height == 22 and _G.UnmakerNextButton.point[5] == 4
        and _G.UnmakerSelectedButton.height == 22 and _G.UnmakerSelectedButton.point[5] == 4)
    toggle:Minimize()
    Check("compact: smaller window, with one status line", window.width == 320 and window.height == 150
        and StatusLine().height == 14)
    Check("compact: no list, filters, tabs or Disenchant selected", #ShownRows() == 0 and not panel.filterRow.shown
        and not panel.header.shown and not _G.UnmakerFrameTab1.shown and not _G.UnmakerSelectedButton.shown)
    Check("compact: Disenchant next stays", _G.UnmakerNextButton.shown)
    Check("compact: the next item shows", panel.nextLine.shown and panel.nextLine.itemText.text:find("[Blue Ring]", 1, true))
    Check("compact: the top-left corner stays put", window.point[1] == "TOPLEFT" and window.point[4] == 100
        and window.point[5] == 700 and _G.UnmakerCharDB.compact == true)
    Fire("BAG_UPDATE_DELAYED")
    Check("compact: a bag change keeps the list hidden", #ShownRows() == 0)
    Check("compact: a short count line, so it fits on one line", (Lines()) == "2 of 4 checked.")

    world.inCombat = true
    Fire("PLAYER_REGEN_DISABLED")
    toggle:Maximize()
    Check("compact: in combat the window waits; the button already shows the view to come",
        window.width == 320 and toggle.isMinimized == false)
    world.inCombat = false
    Fire("PLAYER_REGEN_ENABLED")
    Check("compact: the full view comes back when the fight ends", window.width == 520 and #ShownRows() > 0 and panel.filterRow.shown
        and _G.UnmakerFrameTab1.shown and _G.UnmakerSelectedButton.shown and not panel.nextLine.shown
        and not _G.UnmakerCharDB.compact and StatusLine().height == 36)
end

do
    -- Remembered for each character.
    Start({ bags = StandardBags(), charDB = { compact = true } })
    _G.SlashCmdList.UNMAKER("")
    Check("compact: it opens the way it was left", _G.UnmakerFrame.width == 320 and #ShownRows() == 0
        and _G.UnmakerFrame.compactToggle.isMinimized == true)
end

do
    -- Each view keeps its own spot: compact over the bags, the full window wherever it was left.
    Start({ bags = StandardBags() })
    _G.SlashCmdList.UNMAKER("")
    local window, toggle = _G.UnmakerFrame, _G.UnmakerFrame.compactToggle
    window.left, window.top = 1500, 400
    toggle:Minimize()
    local function Drop(...)
        world.dropAt = { ... }
        window:GetScript("OnDragStart")(window)
        window:GetScript("OnDragStop")(window)
    end
    Drop("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -20, 360)
    local charDB = _G.UnmakerCharDB
    Check("spots: a compact drop saves the compact spot only", charDB.compactPosition ~= nil
        and charDB.compactPosition.point == "BOTTOMRIGHT" and charDB.compactPosition.y == 360
        and charDB.position == nil)
    toggle:Maximize()
    Check("spots: the full window opens in the middle until it is moved", window.point[1] == "CENTER"
        and window.point[4] == 0 and window.point[5] == 0 and window.width == 520)
    Drop("TOP", _G.UIParent, "TOP", 50, -100)
    Check("spots: a full-window drop saves the full spot", charDB.position.point == "TOP"
        and charDB.position.x == 50 and charDB.compactPosition.y == 360)
    toggle:Minimize()
    Check("spots: compact goes back to its own spot", window.point[1] == "BOTTOMRIGHT"
        and window.point[4] == -20 and window.point[5] == 360 and window.width == 320)
    toggle:Maximize()
    Check("spots: and the full window to its own", window.point[1] == "TOP" and window.point[4] == 50
        and window.point[5] == -100)

    toggle:Minimize()
    Start({ bags = StandardBags(), db = _G.UnmakerDB, charDB = charDB })
    window = _G.UnmakerFrame
    Check("spots: after a reload compact opens at its spot", window.width == 320
        and window.point[1] == "BOTTOMRIGHT" and window.point[5] == 360)
end

if failed > 0 then
    io.write(string.format("%d failed\n", failed))
    os.exit(1)
end
io.write("all passed\n")

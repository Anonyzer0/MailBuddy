-- MailBuddy / Core.lua
--
-- Data, recipes, reading the mailbox and bags, planning, and the take loop.
-- No UI in here: the windows listen for the events fired through ns.Fire.

local ADDON, ns = ...
local Plan = ns.Plan

local floor, max, min = math.floor, math.max, math.min

local S = { session = nil, plan = nil, scan = nil, run = nil, watching = false }
ns.S = S
local db

---------------------------------------------------------------
-- Tiny event bus between Core and the windows
---------------------------------------------------------------
local listeners = {}
function ns.On(name, fn)
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], fn)
end
function ns.Fire(name, ...)
    for _, fn in ipairs(listeners[name] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok and geterrorhandler then geterrorhandler()(err) end
    end
end

---------------------------------------------------------------
-- Helpers
---------------------------------------------------------------
local STACK_FALLBACK = 20
local MAX_ATTACH = ATTACHMENTS_MAX_RECEIVE or 16

function ns.Print(msg)
    print("|cff0cd29fMailBuddy|r: " .. msg)
end
local Print = ns.Print

local function Plain(v)
    return v ~= nil and not (issecretvalue and issecretvalue(v))
end
ns.Plain = Plain

do
-- Account-wide positions for movable MailBuddy dialogs.
local anchors={TOPLEFT=true,TOP=true,TOPRIGHT=true,LEFT=true,CENTER=true,RIGHT=true,BOTTOMLEFT=true,BOTTOM=true,BOTTOMRIGHT=true}
local function coordinate(n)
    return type(n)=="number" and n==n and math.abs(n)<math.huge
end

function ns.RestoreWindowPosition(frame,key)
    local pos=ns.db and ns.db[key]
    if type(pos)~="table" or not anchors[pos.point] or not anchors[pos.relative]
        or not coordinate(pos.x) or not coordinate(pos.y) then return false end
    frame:ClearAllPoints()
    local ratio=(pos.scale or 1)/(frame.GetScale and frame:GetScale() or 1)
    -- Child dialogs inherit the main window scale.
    if frame.GetEffectiveScale and UIParent.GetEffectiveScale then
        ratio=(pos.scale or 1)/(frame:GetEffectiveScale()/UIParent:GetEffectiveScale())
    end
    frame:SetPoint(pos.point,UIParent,pos.relative,pos.x*ratio,pos.y*ratio)
    return true
end

-- Share one moving state across all drag handles for a window. Only save
-- when the user actually drags; opening a default-positioned dialog does
-- not override its normal first-use anchor.
function ns.WindowDrag(frame,key)
    local moving=false
    local function start()
        if moving then return end
        moving=true
        frame:StartMoving()
    end
    local function stop()
        if not moving then return end
        moving=false
        frame:StopMovingOrSizing()
        if frame.SetUserPlaced then frame:SetUserPlaced(false) end
        if not ns.db or not frame.GetPoint then return end
        local point,relative,relPoint,x,y=frame:GetPoint(1)
        -- StartMoving normally reanchors to UIParent. If a client leaves a
        -- different relative frame, save its absolute screen location instead.
        if relative~=UIParent and relative~=nil and relative~="UIParent" then
            if not (frame.GetCenter and frame.GetEffectiveScale and UIParent.GetCenter and UIParent.GetEffectiveScale) then return end
            local cx,cy=frame:GetCenter()
            local px,py=UIParent:GetCenter()
            local scale=UIParent:GetEffectiveScale()/frame:GetEffectiveScale()
            if not (cx and cy and px and py) then return end
            point,relPoint,x,y="CENTER","CENTER",cx-px*scale,cy-py*scale
        end
        if anchors[point] and anchors[relPoint] and coordinate(x) and coordinate(y) then
            local scale=frame.GetEffectiveScale and UIParent.GetEffectiveScale and frame:GetEffectiveScale()/UIParent:GetEffectiveScale() or (frame.GetScale and frame:GetScale() or 1)
            ns.db[key]={point=point,relative=relPoint,x=x,y=y,scale=scale}
            ns.RestoreWindowPosition(frame,key)
        end
    end
    frame:HookScript("OnHide",stop)
    return start,stop
end
end
-- End account-wide window positions.

-- Temporary windows are mutually exclusive. Settings and Crafting stats
-- deliberately never register here. Close callbacks can release state
-- without triggering the normal Keep/Back navigation of a mail dialog.
do
local dialogs={}
function ns.RegisterDialog(frame,close,canClose)
    dialogs[frame]={close=close,canClose=canClose}
end
function ns.CloseDialogs(except)
    for frame,entry in pairs(dialogs) do
        if frame~=except and frame:IsShown() and entry.canClose and not entry.canClose() then return false end
    end
    for frame,entry in pairs(dialogs) do
        if frame~=except and frame:IsShown() then
            if entry.close then entry.close() else frame:Hide() end
        end
    end
    return true
end
function ns.ShowDialog(frame)
    if not ns.CloseDialogs(frame) then return false end
    frame:Show()
    return true
end
function ns.HasDialog(except)
    for frame in pairs(dialogs) do if frame~=except and frame:IsShown() then return true end end
    return false
end
end
-- End temporary window coordination.

local function GetInfo(id)
    local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not f then return nil end
    local ok, name, link, _, _, _, _, _, stack, _, icon = pcall(f, id)
    if ok and Plain(name) then return name, stack, icon, link end
end

local requested = {}
function ns.ItemName(id)
    if not id then return "?" end
    local name = GetInfo(id)
    if name then return name end
    if not requested[id] then
        requested[id] = true
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
    return "item " .. tostring(id)
end

function ns.ItemKnown(id)
    return GetInfo(id) ~= nil
end

function ns.ItemIcon(id)
    if not id then return 134400 end
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, v = pcall(C_Item.GetItemIconByID, id)
        if ok and v then icon = v end
    end
    if not icon then
        local _, _, ic = GetInfo(id)
        icon = ic
    end
    return icon or 134400   -- question mark
end

local function StackOf(id)
    local _, stack = GetInfo(id)
    if Plain(stack) and type(stack) == "number" and stack > 0 then return stack, true end
    return STACK_FALLBACK, false
end

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

local function CopyMats(mats)
    local out = {}
    for i, m in ipairs(mats or {}) do
        out[i] = { id = m.id, alt = m.alt, altQty = m.altQty or 1, qty = m.qty or 1 }
    end
    return out
end

---------------------------------------------------------------
-- Ore <-> bar: smelting is 1:1, so an ore counts as its bar.
-- [ore id] = bar id. Copper and tin are confirmed in game; the rest are
-- from memory: if one is wrong, click the small ore icon on the material
-- row to change it, or fix the number here.
---------------------------------------------------------------
local SMELT = {
    [2770]  = 2840,    -- Copper Ore       -> Copper Bar
    [2771]  = 3576,    -- Tin Ore          -> Tin Bar
    [2772]  = 3575,    -- Iron Ore         -> Iron Bar
    [2775]  = 2842,    -- Silver Ore       -> Silver Bar
    [2776]  = 3577,    -- Gold Ore         -> Gold Bar
    [3858]  = 3860,    -- Mithril Ore      -> Mithril Bar
    [7911]  = 6037,    -- Truesilver Ore   -> Truesilver Bar
    [10620] = 12359,   -- Thorium Ore      -> Thorium Bar
    [11370] = 11371,   -- Dark Iron Ore    -> Dark Iron Bar
    [23424] = 23445,   -- Fel Iron Ore     -> Fel Iron Bar
    [23425] = 23446,   -- Adamantite Ore   -> Adamantite Bar
    [23427] = 23447,   -- Eternium Ore     -> Eternium Bar
    [23426] = 23449,   -- Khorium Ore      -> Khorium Bar
    [36909] = 36916,   -- Cobalt Ore       -> Cobalt Bar
    [36912] = 36913,   -- Saronite Ore     -> Saronite Bar
    [36910] = 41163,   -- Titanium Ore     -> Titanium Bar
}
local ORE_OF = {}
for ore, bar in pairs(SMELT) do ORE_OF[bar] = ore end
ns.SMELT, ns.ORE_OF = SMELT, ORE_OF

---------------------------------------------------------------
-- Saved variables and recipes
---------------------------------------------------------------
local DEFAULTS = {
    craftOnly = false,
    scanGuild = true,
    windowTheme = "MailBuddy",
    windowScale = 100,
    windowOpacity = -1, -- use theme opacity until overridden
    fontName = "PT Sans Narrow", -- global UI and countdown font
    favoriteCategoryDisplay = "Shown", -- Shown / Icon / Hidden
    mainTabByChar = {},    -- last selected Inbox / Send / Craft view per character
    sendFavorites = {},    -- account-wide mail recipient favorites
    recipientOptions = {}, -- account-wide custom categories and shapes
    ownCharacters = {},    -- account-wide, confirmed logged-in characters
    manualAlts = {},       -- explicitly marked by the player
    replaceMailbox = false, -- optional standalone MailBuddy mailbox
    keepFree = 1,          -- bag slots to leave empty
    windowByChar = {},     -- ["Name-Realm"] = window next to the mailbox on/off (shown unless turned off)
    recipes = {},          -- { { name = "Bronze Bar", mats = { {id=, alt=, qty=} } } }
    craftByChar = {},      -- [Name-Realm] = {work, recipeTab}; saved recipes remain account-wide
    profCacheByChar = {},  -- ["Name-Realm"][skill line] = recipes read from that character's professions
    stats = { items = {}, earned = 0, spent = 0 },-- crafting time / crafts / units per recipe
    afk = {                -- warning before the game logs you out for being idle
        enabled = true,
        sound = true, soundName = "Raid Warning", warnMin = 1,
        repeatEvery = 30,  -- seconds between warning sounds (0 = once)
        showText = true, showMin = 5, textSize = 12,
        logoutMin = 25,    -- minutes after the AFK flag starts the clock (the game logs you out after 25)
    },
    timer = {
        completionAlert = false, completionMinutes = 10, completionSound = "Alarm Clock",
        enabled = true,
        size = 24,
        locked = false,
        durations = {},    -- seconds per cast, learned per recipe
        cycles = {},       -- cast + gap between crafts, learned per recipe
    },
}

local function FindRecipe(name)
    name = (name or ""):lower()
    for i, r in ipairs(db.recipes) do
        if r.name:lower() == name then return r, i end
    end
end

function ns.Recipes() return db.recipes end
local function EmptyWork()
    return {name = "", mats = {}}
end

local function CraftState()
    local key = ns.CharKey()
    local state = db.craftByChar[key]
    if type(state) ~= "table" then
        state = {}
        db.craftByChar[key] = state
    end
    if type(state.work) ~= "table" or type(state.work.mats) ~= "table" then
        state.work = EmptyWork()
    end
    return state
end

function ns.Work() return CraftState().work end
local function SetWork(work) CraftState().work = work end
function ns.RecipeTab() return CraftState().recipeTab or "all" end
function ns.SetRecipeTab(tab) CraftState().recipeTab = tab end

local function Changed()
    ns.Fire("RECIPE")
    ns.RefreshSoon()
end
ns.Changed = Changed

function ns.NewRecipe()
    SetWork(EmptyWork())
    Changed()
end

function ns.SaveRecipe(name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return false, "Give the recipe a name first." end
    local usable = {}
    for _, m in ipairs(ns.Work().mats) do if m.id then usable[#usable + 1] = m end end
    if #usable == 0 then return false, "Add at least one material first." end
    local entry = FindRecipe(name)
    if not entry then
        entry = { name = name }
        table.insert(db.recipes, entry)
    end
    entry.name = name
    entry.mats = CopyMats(usable)
    entry.prof, entry.profName = ns.Work().prof, ns.Work().profName
    ns.Work().name = name
    ns.Work().mats = CopyMats(usable)
    ns.SetRecipeTab(entry.prof or "custom")        -- show it where it now lives
    Changed()
    return true
end

function ns.LoadRecipe(name)
    local r = FindRecipe(name)
    if not r then return end
    local learned = ns.LearnedProfessions()
    if r.prof and learned and not learned[r.prof] then return end
    SetWork({ name = r.name, mats = CopyMats(r.mats), prof = r.prof, profName = r.profName })
    ns.Fire("RECIPE")
    ns.Refresh()
end

function ns.DeleteRecipe(name)
    local r, i = FindRecipe(name)
    if not r then return end
    table.remove(db.recipes, i)
    Changed()
end

-- True when the recipe being edited differs from its saved version.
function ns.IsDirty()
    local r = FindRecipe(ns.Work().name)
    if not r then
        for _, m in ipairs(ns.Work().mats) do if m.id then return true end end
        return false
    end
    local a, b = {}, {}
    for _, m in ipairs(r.mats) do a[#a + 1] = ("%s/%s/%s/%s"):format(m.id or 0, m.alt or 0, m.qty or 1, m.altQty or 1) end
    for _, m in ipairs(ns.Work().mats) do
        if m.id then b[#b + 1] = ("%s/%s/%s/%s"):format(m.id, m.alt or 0, m.qty or 1, m.altQty or 1) end
    end
    return table.concat(a, ",") ~= table.concat(b, ",")
end

-- Replace the recipe being edited with one read from a profession.
function ns.ImportRecipe(name, mats, prof)
    local merged, order = {}, {}
    for _, m in ipairs(mats or {}) do
        local e = merged[m.id]
        if e then
            e.qty = e.qty + (m.qty or 1)
        else
            e = { id = m.id, alt = m.alt, altQty = m.altQty or 1, qty = m.qty or 1 }
            merged[m.id] = e
            order[#order + 1] = e
        end
    end
    SetWork({ name = name or "", mats = order,
                prof = prof and prof.skillLine or nil, profName = prof and prof.name or nil })
    Changed()
end

-- Every reagent seen in the recipes read from the professions (for suggestions).
function ns.ReagentIDs()
    local set = {}
    local learned = ns.LearnedProfessions()
    for line, p in pairs(ns.ProfCache()) do
        for _, r in ipairs((learned == nil or learned[line]) and p.recipes or {}) do
            for _, m in ipairs(r.mats or {}) do
                set[m.id] = true
                if m.alt then set[m.alt] = true end
            end
        end
    end
    return set
end

-- The professions this character has right now: { [skillLine] = name }, or nil
-- when the client can't tell (then nothing is hidden).
function ns.LearnedProfessions()
    if not (ns.Prof and ns.Prof.Available and ns.Prof.Available()) then return nil end
    local set = {}
    for _, p in ipairs(ns.Prof.List()) do set[p.skillLine] = p.name end
    return set
end

local function RecipeVisible(r, learned)
    return r.prof == nil or learned == nil or learned[r.prof] ~= nil
end

-- A previously selected profession may have been unlearned. Recheck once
-- on mailbox open, when the profession APIs have finished loading.
function ns.ValidateCraftWork()
    local work = ns.Work()
    if not RecipeVisible(work, ns.LearnedProfessions()) then
        SetWork(EmptyWork())
        ns.SetRecipeTab("all")
        Changed()
    end
end

-- Saved recipes you can use now. A recipe from a profession you have unlearned
-- is hidden (not deleted: it returns if you learn the profession again).
-- tab: "all", "custom", or a profession's skill line.
function ns.VisibleRecipes(tab)
    local learned = ns.LearnedProfessions()
    local out = {}
    for _, r in ipairs(db.recipes) do
        if RecipeVisible(r, learned) then
            if tab == nil or tab == "all" or (tab == "custom" and r.prof == nil) or r.prof == tab then
                out[#out + 1] = r
            end
        end
    end
    return out
end

-- The tabs the recipe list needs: one per learned profession that has a saved
-- recipe, plus whether any profession-less ("custom") recipes exist.
function ns.RecipeGroups()
    local learned = ns.LearnedProfessions()
    local byProf, order, custom = {}, {}, false
    for _, r in ipairs(db.recipes) do
        if RecipeVisible(r, learned) then
            if r.prof then
                if not byProf[r.prof] then
                    local name = (learned and learned[r.prof]) or r.profName or ("Profession " .. r.prof)
                    byProf[r.prof] = { key = r.prof, name = name }
                    order[#order + 1] = byProf[r.prof]
                end
            else
                custom = true
            end
        end
    end
    table.sort(order, function(a, b) return a.name < b.name end)
    return order, custom
end

-- Crafting stats, every recipe ever crafted (never hidden), plus totals.
function ns.RecordMailGold(earned,spent)
    if not db then return end
    earned,spent=tonumber(earned) or 0,tonumber(spent) or 0
    if earned<=0 and spent<=0 then return end
    db.stats.earned=(db.stats.earned or 0)+max(0,floor(earned))
    db.stats.spent=(db.stats.spent or 0)+max(0,floor(spent))
    ns.Fire("STATS")
end

function ns.StatsList()
    local list, tot = {}, { time = 0, casts = 0, units = 0, earned=db.stats.earned or 0, spent=db.stats.spent or 0 }
    for key, it in pairs(db.stats.items) do
        local units = floor((it.units or 0) + 0.5)
        list[#list + 1] = { key = key, name = it.name or ("Recipe " .. tostring(key)), icon = it.icon,
                            time = it.time or 0, casts = it.casts or 0, units = units }
        tot.time, tot.casts, tot.units = tot.time + (it.time or 0), tot.casts + (it.casts or 0), tot.units + units
    end
    return list, tot
end

-- Only clear the categories explicitly selected in the confirmation dialog.
-- Settings, recipient categories and the timer's learned gap are preserved.
function ns.ClearCache(saved, cached, stats, favorites)
    if not (saved or cached or stats or favorites) then return false end
    local craft=ns.Timer and ns.Timer.Craft()
    if S.run or (ns.Send and ns.Send.Busy()) or (stats and craft and not craft.fake) then
        ns.Print("Finish active mail operations or crafting before clearing the cache.")
        return false
    end
    if saved then
        db.recipes = {}
        db.craftByChar = {}
        db.legacyCraftWork = nil
    end
    if cached then
        db.profCacheByChar = {}
        db.lastProfession = nil
    end
    if stats then db.stats = { items = {} } end
    if favorites then db.sendFavorites = {} end
    if saved or cached then Changed() end
    if stats then ns.Fire("STATS") end
    if favorites then ns.Fire("SEND_RECIPIENTS") end
    return true
end

-- The window beside the mailbox is on or off per character. A character that
-- has never switched it keeps the default: on.
function ns.CharKey()
    local name, realm = UnitName("player"), GetRealmName()
    if not Plain(name) then name = "?" end
    if not Plain(realm) then realm = "?" end
    return (name or "?") .. "-" .. (realm or "?")
end

-- Only learn identities from characters that actually used MailBuddy.
-- Guild members, favorites and whispers are never treated as proof of ownership.
local function CharacterPart(value)
    if not Plain(value) or type(value)~="string" then return end
    value=value:match("^%s*(.-)%s*$")
    if value=="" or value=="?" then return end
    return value
end

local function CharacterIdentity(name,realm)
    name,realm=CharacterPart(name),CharacterPart(realm)
    if not name or not realm then return end
    local realmKey=realm:lower():gsub("%s","")
    return name:lower().."-"..realmKey,name,realm,realmKey
end

-- Forever (Camelot) returns a surname as the second UnitName/UnitFullName
-- value, not a realm. Read the unmodified identity, independently of the
-- "My Surname" display setting, and never identify a character by first name.
local function ForeverNames()
    if WOW_PROJECT_CAMELOT and WOW_PROJECT_ID==WOW_PROJECT_CAMELOT then return true end
    if RegionalUniqueNamesEnabled then
        local ok,enabled=pcall(RegionalUniqueNamesEnabled)
        if ok and Plain(enabled) and enabled==true then return true end
    end
    return false
end

local function NameParts(api)
    if type(api)~="function" then return end
    local ok,first,second=pcall(api,"player")
    if ok then return CharacterPart(first),CharacterPart(second) end
end

local function JoinSurname(first,surname,realm)
    if not first then return end
    if not surname then return first end
    if realm and surname:lower():gsub("%s","")==realm:lower():gsub("%s","") and first:find(" ",1,true) then return first end
    local tail=" "..surname
    if first:lower():sub(-#tail)==tail:lower() then return first end
    return first..tail
end

local function CurrentIdentity()
    if not UnitName or not GetRealmName then return end
    local name,second=NameParts(UnitName)
    local realm=CharacterPart(GetRealmName())
    if not realm and GetNormalizedRealmName then realm=CharacterPart(GetNormalizedRealmName()) end
    if ForeverNames() then
        realm=realm or "Forever"
        local first,surname=NameParts(UnitNameUnmodified)
        local full=JoinSurname(first,surname,realm)
        local native=NameUtil and NameUtil.GetUnmodifiedUnitFullName
        local nativeFull=NameParts(native)
        local rawFirst,rawSurname=NameParts(UnitFullName)
        local raw=JoinSurname(rawFirst,rawSurname,realm)
        local legacy=JoinSurname(name,second,realm)
        local display=NameParts(GetUnitName)
        -- Prefer unmodified names containing both parts; some APIs still honor
        -- display settings or return only the given name.
        for _,candidate in ipairs({full or false,nativeFull or false,raw or false,legacy or false,display or false}) do
            if candidate and candidate:find(" ",1,true) then return CharacterIdentity(candidate,realm) end
        end
        return CharacterIdentity(full or nativeFull or raw or legacy or display,realm)
    end
    local full,fullRealm=NameParts(UnitFullName)
    return CharacterIdentity(full or name,fullRealm or realm or second)
end

-- Preserve the account-wide category/shape and manual-alt records that old
-- Forever builds accidentally keyed under the local character's surname.
local function MigrateSurnameOptions(name,realm)
    if not ForeverNames() or not db or not name or not realm then return end
    local actual=realm:lower():gsub("%s","")
    local legacy={}
    local surname=name:match("^%S+%s+(.+)$")
    if surname then legacy[surname:lower():gsub("%s","")]=true end
    for _,record in pairs(db.ownCharacters or {}) do
        if type(record)=="table" and type(record.name)=="string" and type(record.realm)=="string"
            and not record.name:find(" ",1,true) then
            local old=record.realm:lower():gsub("%s","")
            if old~=actual then legacy[old]=true end
        end
    end
    legacy[actual]=nil
    db.legacySurnameRecords=db.legacySurnameRecords or {}
    for _,field in ipairs({"recipientOptions","manualAlts"}) do
        local records=db[field]
        if type(records)=="table" then
            db.legacySurnameRecords[field]=db.legacySurnameRecords[field] or {}
            local keys={}
            for key,record in pairs(records) do
                if type(key)=="string" and type(record)=="table" and type(record.realm)=="string"
                    and legacy[record.realm:lower():gsub("%s","")] then keys[#keys+1]=key end
            end
            -- Existing correctly keyed values take precedence. If old aliases
            -- disagree, prefer the currently logged-in character's old record.
            table.sort(keys,function(a,b)
                local aa=surname and records[a].realm:lower():gsub("%s","")==surname:lower():gsub("%s","") or false
                local bb=surname and records[b].realm:lower():gsub("%s","")==surname:lower():gsub("%s","") or false
                if aa~=bb then return aa end
                return a<b
            end)
            for _,key in ipairs(keys) do
                local record=records[key]
                local corrected=CharacterIdentity(record.name,realm)
                if corrected and corrected~=key then
                    if not records[corrected] then
                        local copy={}
                        for k,v in pairs(record) do copy[k]=v end
                        copy.realm=realm
                        records[corrected]=copy
                    end
                    db.legacySurnameRecords[field][key]=record
                    records[key]=nil
                end
            end
        end
    end
end

local function LearnCharacter(name,realm)
    local key,cleanName,cleanRealm=CharacterIdentity(name,realm)
    if key then db.ownCharacters[key]={name=cleanName,realm=cleanRealm} end
end

function ns.TrackOwnCharacter()
    if not db then return end
    if type(db.ownCharacters)~="table" then db.ownCharacters={} end
    -- Migrate existing character-specific settings and profession data once.
    -- Their keys were created only from ns.CharKey(), i.e. the active player.
    if not db.ownCharactersMigrated then
        for _,previous in ipairs({db.windowByChar or {},db.mainTabByChar or {},db.profCacheByChar or {}}) do
            for key in pairs(previous) do
                if type(key)=="string" then
                    local name,realm=key:match("^([^%-]+)%-(.+)$")
                    if name and realm then LearnCharacter(name,realm) end
                end
            end
        end
        db.ownCharactersMigrated=true
    end
    local key,name,realm=CurrentIdentity()
    if key then
        MigrateSurnameOptions(name,realm)
        LearnCharacter(name,realm)
    end
end

local function RecipientIdentity(recipient,includeSelf)
    recipient=CharacterPart(recipient)
    if not recipient then return end
    local current,_,currentRealm=CurrentIdentity()
    if not current then return end
    local name,realm=recipient:match("^([^%-]+)%-(.+)$")
    local key,cleanName,cleanRealm=CharacterIdentity(name or recipient,realm or currentRealm)
    if key and (includeSelf or key~=current) then return key,cleanName,cleanRealm end
end

function ns.RecipientOptionIdentity(recipient)
    return RecipientIdentity(recipient,true)
end

function ns.IsCurrentCharacter(recipient)
    local current=CurrentIdentity()
    return current~=nil and RecipientIdentity(recipient,true)==current
end

function ns.IsManualAlt(recipient)
    local key=RecipientIdentity(recipient)
    return key~=nil and db and db.manualAlts and db.manualAlts[key]~=nil or false
end

function ns.IsOwnAlt(recipient)
    local key=RecipientIdentity(recipient)
    if not key or not db then return false end
    return (db.ownCharacters and db.ownCharacters[key]~=nil) or ns.IsManualAlt(recipient) or false
end

function ns.ToggleManualAlt(recipient)
    local key,name,realm=RecipientIdentity(recipient)
    if not key or not db then return false,"Enter another character's full name." end
    if type(db.manualAlts)~="table" then db.manualAlts={} end
    if db.manualAlts[key] then
        db.manualAlts[key]=nil
        return true,ns.IsOwnAlt(recipient) and "Still recognized as your own character." or "Removed manual alt."
    end
    if db.ownCharacters and db.ownCharacters[key] then return false,"Already recognized as your alt." end
    db.manualAlts[key]={name=name,realm=realm}
    return true,"Marked as your alt."
end

function ns.OwnAltNames(query)
    local result,seen={},{}
    if not db then return result end
    local current,_,_,currentRealmKey=CurrentIdentity()
    if not current then return result end
    local qualified=type(query)=="string" and query:find("-",1,true)
    for _,registry in ipairs({db.ownCharacters or {},db.manualAlts or {}}) do
        for _,record in pairs(registry) do
            if type(record)=="table" then
                local key,name,realm,realmKey=CharacterIdentity(record.name,record.realm)
                if key and key~=current and realmKey==currentRealmKey and not seen[key] then
                    seen[key]=true
                    result[#result+1]=qualified and (name.."-"..realm:gsub("%s","")) or name
                end
            end
        end
    end
    return result
end

local function ValidMainTab(tab)
    if tab=="mail" then return "inbox" end
    if tab=="inbox" or tab=="send" or tab=="craft" then return tab end
end

function ns.MainTab()
    if db.craftOnly then return "craft" end
    local key=ns.CharKey()
    -- Preserve the old global preference for the first character to open
    -- MailBuddy after upgrading; do not copy it to every alt.
    if db.lastMainTab~=nil then
        if not db.mainTabByChar[key] then db.mainTabByChar[key]=ValidMainTab(db.lastMainTab) end
        db.lastMainTab=nil
    end
    return ValidMainTab(db.mainTabByChar[key]) or "craft"
end

function ns.SetMainTab(tab)
    if db.craftOnly then return end
    local valid=ValidMainTab(tab)
    if valid then db.mainTabByChar[ns.CharKey()]=valid end
end

-- The recipes read from THIS character's professions (another character with
-- the same profession may know different recipes, so each has its own).
function ns.ProfCache()
    local key = ns.CharKey()
    db.profCacheByChar[key] = db.profCacheByChar[key] or {}
    return db.profCacheByChar[key]
end

function ns.WindowWanted()
    local v = db.windowByChar[ns.CharKey()]
    if v == nil then return true end
    return v
end

function ns.AddMaterial()
    table.insert(ns.Work().mats, { qty = 1 })
    ns.Fire("RECIPE")
    return #ns.Work().mats
end

function ns.RemoveMaterial(i)
    table.remove(ns.Work().mats, i)
    Changed()
end

function ns.SetQty(i, n)
    local m = ns.Work().mats[i]
    if not m then return end
    m.qty = max(1, min(999, floor(tonumber(n) or 1)))
    Changed()
end

local function Used(id, except)
    for i, m in ipairs(ns.Work().mats) do
        if i ~= except and (m.id == id or m.alt == id) then return true end
    end
end

-- Pick the material. Picking an ore picks its bar (the ore becomes the
-- "also accepts" item); picking a bar fills in its ore automatically.
function ns.SetMaterial(i, id)
    local m = ns.Work().mats[i]
    if not m or not id then return end
    local bar = SMELT[id]
    local ore
    if bar then id, ore = bar, id else ore = ORE_OF[id] end
    if Used(id, i) or (ore and Used(ore, i)) then
        Print((ns.ItemName(id)) .. " is already in this recipe.")
        return
    end
    m.id, m.alt, m.altQty = id, ore, 1      -- only bars get an ore by default
    Changed()
end

-- id = nil clears it.
function ns.SetAlt(i, id)
    local m = ns.Work().mats[i]
    if not m then return end
    if id and (id == m.id or Used(id, i)) then return end
    m.alt = id
    m.altQty = 1
    Changed()
end

-- How many of the secondary item make ONE of the material (3 wool cloth per bolt).
function ns.SetAltQty(i, n)
    local m = ns.Work().mats[i]
    if not m then return end
    m.altQty = max(1, min(999, floor(tonumber(n) or 1)))
    Changed()
end

---------------------------------------------------------------
-- Session: what has been taken since the mailbox was opened
---------------------------------------------------------------
local function NewSession()
    S.session = { units = {}, variants = {}, atts = 0, money = 0, lastTake = 0 }
    S.bagFullWarning = nil
end
NewSession()

---------------------------------------------------------------
-- Bags: free general slots, and what the recipe's items already occupy
---------------------------------------------------------------
local function BagIds()
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    local ids = {}
    for bag = 0, last do ids[#ids + 1] = bag end
    return ids
end
ns.BagIds = BagIds

local function ScanBags(watch)
    local cb = C_Container
    local free = 0
    local have, slots = {}, {}
    for id in pairs(watch) do have[id], slots[id] = 0, 0 end
    for _, bag in ipairs(BagIds()) do
        local nFree, family = cb.GetContainerNumFreeSlots(bag)
        -- Only ordinary bags: an ammo / herb / mining bag's free slots can't
        -- hold the crafted items.
        if Plain(family) and family == 0 then
            free = free + (nFree or 0)
            for slot = 1, (cb.GetContainerNumSlots(bag) or 0) do
                local info = cb.GetContainerItemInfo(bag, slot)
                if info and Plain(info.itemID) and watch[info.itemID] and Plain(info.stackCount) then
                    have[info.itemID] = have[info.itemID] + info.stackCount
                    slots[info.itemID] = slots[info.itemID] + 1
                end
            end
        end
    end
    return free, have, slots
end

---------------------------------------------------------------
-- Mailbox
---------------------------------------------------------------
local function ReadAttachment(mail, slot)
    local ok, name, id2, _, count = pcall(GetInboxItem, mail, slot)
    if not ok or not Plain(name) then return nil end
    local link
    if GetInboxItemLink then
        local got, value = pcall(GetInboxItemLink, mail, slot)
        if got and Plain(value) and type(value) == "string" then link = value end
    end
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id and Plain(id2) and type(id2) == "number" then id = id2 end
    if not (id and Plain(count) and type(count) == "number") then return nil end
    return id, count, link, name
end

-- Item identity independent of owner/tooltip context. Keep enchants, gems,
-- random suffixes, upgrades, bonus IDs and all later modifier fields.
-- Unique instance ID, viewer level and viewer specialization are not
-- variant identifiers. Preserve their positions so later fields stay aligned.
local function VariantKey(link)
    if not Plain(link) or type(link) ~= "string" then return nil end
    -- Caged pets can have their own link type. Species, level, quality and
    -- stats distinguish variants; the pet GUID identifies only the instance.
    local pet = link:match("|H(battlepet:[^|]+)|h") or link:match("^(battlepet:[^|]+)$")
    if pet then return pet:match("^(battlepet:%d+:%d+:%d+:%d+:%d+:%d+)") end
    local payload = link:match("|H(item:[^|]+)|h") or link:match("^(item:[%d:%-]+)$")
    if not payload then return nil end
    local fields = {}
    for value in (payload:sub(6) .. ":"):gmatch("(.-):") do
        fields[#fields + 1] = value == "" and "0" or value
    end
    if not tonumber(fields[1]) then return nil end
    for i = 8, math.min(10, #fields) do fields[i] = "0" end
    -- Treat absent trailing context/default fields the same as explicit zeroes.
    -- Interior fields (including counts and modifier positions) are retained.
    while #fields > 1 and fields[#fields] == "0" do
        fields[#fields] = nil
    end
    return "item:" .. table.concat(fields, ":")
end
ns.MailVariantKey = VariantKey

local function BagVariantKey(info, bag, slot)
    local link = info.hyperlink
    if not VariantKey(link) and C_Container.GetContainerItemLink then
        local ok, value = pcall(C_Container.GetContainerItemLink, bag, slot)
        if ok then link = value end
    end
    return VariantKey(link)
end

local function AttachmentMatches(e, id, count, link)
    return id == e.id and count == e.count and (not e.key or VariantKey(link) == e.key)
end

-- Cash-on-delivery mail would charge gold to open: only a plainly readable
-- zero (or no COD at all) counts as safe. A hidden value is treated as COD.
local function NoCOD(cod)
    if cod == nil then return true end
    return Plain(cod) and cod == 0
end

local function KnownCOD(cod)
    return Plain(cod) and type(cod)=="number" and cod>0 and cod==floor(cod)
end
local function SelectableCOD(cod,allowCOD)
    return NoCOD(cod) or (allowCOD and KnownCOD(cod))
end

-- The plan may include COD, but only the explicit confirmation path can
-- authorize a charge. The ordinary withdrawal loop remains COD-free.
local function ScanMailbox(want,allowCOD)
    local out = { byId = {}, hidden = 0 }
    for id in pairs(want) do out.byId[id] = {} end
    local num, total = GetInboxNumItems()
    num = num or 0
    if total and total > num then out.hidden = total - num end
    for mail = 1, num do
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if hasItem and SelectableCOD(cod,allowCOD) then
            for slot = 1, MAX_ATTACH do
                local id, count, link = ReadAttachment(mail, slot)
                local list = id and out.byId[id]
                if list then list[#list + 1] = { mail = mail, slot = slot, id = id, count = count, cod=KnownCOD(cod) and cod or nil, codKey=VariantKey(link) } end
            end
        end
    end
    return out
end

-- Group only attachments with matching item modifiers. An attachment whose
-- link has not loaded is visible, but cannot be selected until it is known.
function ns.MailInventory()
    local items = {}
    if not (MailFrame and MailFrame:IsShown()) then return items end
    local num = GetInboxNumItems() or 0
    for mail = 1, num do
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if hasItem and SelectableCOD(cod,true) then
            local auction = ns.MailReview and ns.MailReview.IsAuctionMail and ns.MailReview.IsAuctionMail(mail)
            for slot = 1, MAX_ATTACH do
                local id, count, link, name = ReadAttachment(mail, slot)
                if id then
                    local variant = VariantKey(link)
                    local key = variant or ("pending:" .. id)
                    name = (link and link:match("|h%[(.-)%]|h")) or name or ns.ItemName(id)
                    local item = items[key]
                    if not item then
                        item = { id = id, key = key, pending = not variant, count = 0, name = name,
                            link = link, mail = mail, slot = slot, stacks = {} }
                        items[key] = item
                    end
                    item.count = item.count + count
                    if auction then item.auction = true end
                    item.stacks[#item.stacks + 1] = { link = link, count = count }
                end
            end
        end
    end
    local out = {}
    for _, item in pairs(items) do out[#out + 1] = item end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return out
end

-- Inbox indices may shift after items are taken. Confirm the original
-- attachment still matches, then look for the same link elsewhere.
function ns.FindMailTooltipAttachment(item)
    if not (item and MailFrame and MailFrame:IsShown()) then return end
    local num = GetInboxNumItems() or 0
    local function matches(mail, slot)
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if not (hasItem and SelectableCOD(cod,true)) then return false end
        local id, _, link = ReadAttachment(mail, slot)
        return id == item.id and ((item.key and VariantKey(link) == item.key) or (not item.key and link == item.link) or (item.pending and not VariantKey(link)))
    end
    if item.mail and item.slot and item.mail <= num and matches(item.mail, item.slot) then
        return item.mail, item.slot
    end
    for mail = 1, num do
        for slot = 1, MAX_ATTACH do
            if matches(mail, slot) then return mail, slot end
        end
    end
end

-- Money attached to ordinary (non-COD) mail is included in manual withdrawals.
function ns.MailMoney()
    local entries, total = {}, 0
    if not (MailFrame and MailFrame:IsShown()) then return entries, total end
    local num = GetInboxNumItems() or 0
    for mail = 1, num do
        local _, _, _, _, money, cod = GetInboxHeaderInfo(mail)
        money = Plain(money) and tonumber(money) or 0
        if money > 0 and NoCOD(cod) then
            entries[#entries + 1] = { mail = mail, money = money }
            total = total + money
        end
    end
    return entries, total
end

local function SelectedEntries(requests, gold, single, allowCOD)
    local entries, selected = {}, {}
    local num = GetInboxNumItems() or 0
    local order = {}
    for mail = num, 1, -1 do order[#order+1] = mail end
    if single then
        local days = {}
        for _,mail in ipairs(order) do
            local _,_,_,_,_,_,left = GetInboxHeaderInfo(mail)
            days[mail] = Plain(left) and type(left)=="number" and left or math.huge
        end
        table.sort(order,function(a,b) if days[a]~=days[b] then return days[a]<days[b] end return a>b end)
    end
    if allowCOD and not single then
        local free,paid={},{}
        for _,mail in ipairs(order) do
            local _,_,_,_,_,cod=GetInboxHeaderInfo(mail)
            local target=NoCOD(cod) and free or paid
            target[#target+1]=mail
        end
        for _,mail in ipairs(paid) do free[#free+1]=mail end
        order=free
    end
    for _,mail in ipairs(order) do
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if hasItem and (NoCOD(cod) or (allowCOD and KnownCOD(cod))) then
            for slot = 1, MAX_ATTACH do
                local id, count, link = ReadAttachment(mail, slot)
                if id then
                    local variant = VariantKey(link)
                    -- Numeric requests are retained for existing ID-based callers.
                    local key = variant and requests[variant] ~= nil and variant or id
                    local remaining = (requests[key] or 0) - (selected[key] or 0)
                    if remaining > 0 then
                        selected[key] = (selected[key] or 0) + count
                        entries[#entries + 1] = { mail = mail, slot = slot, id = id, count = count,
                            key = type(key) == "string" and key or nil, cod=allowCOD and KnownCOD(cod) and cod or nil, codKey=variant }
                        if single then return entries end
                    end
                end
            end
        end
    end
    if gold and gold > 0 then
        local coins, total = ns.MailMoney()
        if total ~= gold then
            Print("Gold changed. Select Gold again.")
            return {}
        end
        for _, coin in ipairs(coins) do entries[#entries+1] = coin end
    end
    table.sort(entries, function(a, b) return a.mail > b.mail end)
    return entries
end

function ns.CountsForPicker(byVariant)
    local mailN, bagN = {}, {}
    if MailFrame and MailFrame:IsShown() then
        local num = GetInboxNumItems() or 0
        for mail = 1, num do
            local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
            if hasItem and SelectableCOD(cod,true) then
                for slot = 1, MAX_ATTACH do
                    local id, count, link = ReadAttachment(mail, slot)
                    local key = id and (byVariant and (VariantKey(link) or ("pending:" .. id)) or id)
                    if key then mailN[key] = (mailN[key] or 0) + count end
                end
            end
        end
    end
    for _, bag in ipairs(BagIds()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and Plain(info.itemID) and Plain(info.stackCount) then
                local key = byVariant and BagVariantKey(info, bag, slot) or (not byVariant and info.itemID)
                if key then bagN[key] = (bagN[key] or 0) + info.stackCount end
            end
        end
    end
    return mailN, bagN
end

-- Where an attachment is right now. Mail numbers shift as mails disappear, so
-- the position remembered from the scan is only a hint: it is checked first
-- (cheap), and if something else sits there the mailbox is searched again.
local function FindAttachment(e)
    if e.mail and e.mail <= (GetInboxNumItems() or 0) then
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(e.mail)
        if hasItem and NoCOD(cod) then
            local aid, acount, link = ReadAttachment(e.mail, e.slot)
            if AttachmentMatches(e, aid, acount, link) then return e.mail, e.slot end
        end
    end
    local num = GetInboxNumItems() or 0
    for mail = 1, num do
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if hasItem and NoCOD(cod) then
            for slot = 1, MAX_ATTACH do
                local aid, acount, link = ReadAttachment(mail, slot)
                if AttachmentMatches(e, aid, acount, link) then
                    e.mail, e.slot = mail, slot
                    return mail, slot
                end
            end
        end
    end
end

-- How many identical attachments (same item, same count) the mailbox holds.
-- A take is confirmed when this goes down.
local function CountIdentical(id, count, key)
    local n = 0
    local num = GetInboxNumItems() or 0
    for mail = 1, num do
        local _, _, _, _, _, cod, _, hasItem = GetInboxHeaderInfo(mail)
        if hasItem and NoCOD(cod) then
            for slot = 1, MAX_ATTACH do
                local aid, acount, link = ReadAttachment(mail, slot)
                if aid == id and acount == count and (not key or VariantKey(link) == key) then n = n + 1 end
            end
        end
    end
    return n
end

---------------------------------------------------------------
-- Planning
---------------------------------------------------------------
-- The most room any single partial stack of this item has.
local function PartialRoom(id, key)
    local stack, known = StackOf(id)
    if not known then return 0 end
    local best = 0
    for _, bag in ipairs(BagIds()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id and Plain(info.stackCount) and info.stackCount < stack and (not key or BagVariantKey(info, bag, slot) == key) then
                best = max(best, stack - info.stackCount)
            end
        end
    end
    return best
end

local function Recompute(allowCOD)
    local want, active = {}, {}
    for idx, m in ipairs(ns.Work().mats) do
        if m.id then
            active[#active + 1] = { idx = idx, m = m }
            if not want[m.id] then want[m.id] = true end
            if m.alt and not want[m.alt] then want[m.alt] = true end
        end
    end
    local scan = ScanMailbox(want,allowCOD~=false)
    S.scan = scan
    local free, have, slots = ScanBags(want)
    local keep = max(0, db.keepFree or 1)
    local budget = max(0, free - keep)
    local inp = { mats = {}, budget = budget }
    local capacityLimited = false

    local function Type(id, usable)
        local all = (usable and id and scan.byId[id]) or {}
        local attach = all
        -- At the reserved-slot limit, only whole attachments that fit an
        -- existing compatible stack are eligible for the craft plan.
        if budget == 0 and #all > 0 then
            attach = {}
            local rooms = {}
            for _, at in ipairs(all) do
                local key = at.codKey or id
                if rooms[key] == nil then rooms[key] = PartialRoom(id, at.codKey) end
                if at.count <= rooms[key] then attach[#attach + 1] = at else capacityLimited = true end
            end
        end
        local counts = {}
        for i, a in ipairs(attach) do counts[i] = a.count end
        local stack = id and StackOf(id) or STACK_FALLBACK
        return { counts = counts, have = id and have[id] or 0, slotsNow = id and slots[id] or 0,
                 stack = stack }, attach, all
    end

    local infos = {}
    for j, a in ipairs(active) do
        local m = a.m
        local bar, barAttach, barAll = Type(m.id, true)
        local altId = (m.alt and m.alt ~= m.id) and m.alt or nil
        local ore, oreAttach, oreAll = Type(altId, altId ~= nil)
        local ratio = altId and max(1, floor(m.altQty or 1)) or 1
        inp.mats[j] = { bar = bar, ore = ore, qty = max(1, m.qty or 1), ratio = ratio }
        infos[j] = { idx = a.idx, m = m, bar = bar, ore = ore, barAttach = barAttach,
                     oreAttach = oreAttach, barAll = barAll, oreAll = oreAll, altId = altId, ratio = ratio }
    end

    local result = Plan(inp)
    local plan = { inp = inp, result = result, mats = infos, free = free, keep = keep,
                   budget = inp.budget, capacityLimited = capacityLimited, entries = {} }

    -- Order: whole mails at a time (opening a mail is the slow part, so every
    -- wanted attachment of a mail is taken together), highest mail first so the
    -- mails still to come keep their numbers. Which mail comes next is chosen
    -- from the material that is furthest behind its share, so if the bags fill
    -- up early the materials are still in the recipe's ratio.
    local groups, byMail = {}, {}
    for j, info in ipairs(infos) do
        local pick = result.picks[j]
        local function add(list, attach, weight)
            for _, i in ipairs(list) do
                local at = attach[i]
                local g = byMail[at.mail]
                if not g then g = { mail = at.mail, entries = {}, units = {} }; byMail[at.mail] = g; groups[#groups + 1] = g end
                g.entries[#g.entries + 1] = { id = at.id, count = at.count, mat = j, mail = at.mail, slot = at.slot, cod=at.cod, codKey=at.codKey }
                g.units[j] = (g.units[j] or 0) + at.count * weight
            end
        end
        add(pick.bar, info.barAttach, info.ratio)
        add(pick.ore, info.oreAttach, 1)
    end
    table.sort(groups, function(x, y) return x.mail > y.mail end)
    local queues, done, nextIdx = {}, {}, {}
    for j = 1, #infos do queues[j], done[j], nextIdx[j] = {}, 0, 1 end
    for _, g in ipairs(groups) do
        table.sort(g.entries, function(x, y) return x.slot > y.slot end)
        local main, most = 1, -1
        for j, u in pairs(g.units) do if u > most then main, most = j, u end end
        local q = queues[main]
        q[#q + 1] = g
    end
    for _ = 1, #groups do
        local bestJ, bestF
        for j = 1, #infos do
            if nextIdx[j] <= #queues[j] then
                local f = done[j] / max(1, result.add[j] or 1)
                if not bestF or f < bestF then bestF, bestJ = f, j end
            end
        end
        local g = queues[bestJ][nextIdx[bestJ]]
        nextIdx[bestJ] = nextIdx[bestJ] + 1
        for j, u in pairs(g.units) do done[j] = done[j] + u end
        for _, e in ipairs(g.entries) do plan.entries[#plan.entries + 1] = e end
    end
    S.plan = plan
end

local function TryPlan(allowCOD)
    local ok,err=pcall(Recompute,allowCOD)
    S.planFailed=not ok
    if not ok then
        S.plan,S.scan=nil,nil
        if geterrorhandler then geterrorhandler()(err) end
    end
    return ok
end

function ns.Refresh(force, allowCOD)
    if not db or S.run then return end
    if not (force or S.watching) then return end
    local ok=TryPlan(allowCOD)
    ns.Fire("RECOMPUTED")
    return ok
end

local debounce
function ns.RefreshSoon()
    if debounce then return end
    debounce = true
    C_Timer.After(0.25, function() debounce = nil; ns.Refresh() end)
end

---------------------------------------------------------------
-- Taking
--
-- One attachment at a time. After each TakeInboxItem the loop waits until the
-- item has really arrived (bags went up) or really left the mail (mailbox
-- count went down), instead of guessing with a fixed timer. When the mail is
-- slow, allow late bag and mail updates to arrive before stopping.
---------------------------------------------------------------
local TAKE_TIMEOUT = 3.0
local POLL         = 0.2
local MIN_DELAY    = 0.03   -- pause between takes while the mail keeps up
local MAX_DELAY    = 1.5    -- the pause grows to this when it doesn't
local MAX_RESYNCS  = 3      -- re-syncs in a row without any progress before stopping
local MAX_PASSES   = 4      -- extra planning rounds after the queue ran empty
local SETTLE_WAIT  = 6.0    -- maximum wait for confirmed pickups to appear in the bags

local AutoLoot = AutoLootMailItem or (C_Mail and C_Mail.AutoLootMailItem)

local function BagCount(id)
    local f = (C_Item and C_Item.GetItemCount) or GetItemCount
    if f and type(id) == "number" then
        local ok, n = pcall(f, id)
        if ok and Plain(n) and type(n) == "number" then return n end
    end
    local n = 0
    for _, bag in ipairs(BagIds()) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and Plain(info.itemID) and Plain(info.stackCount) then
                if (type(id) == "number" and info.itemID == id) or (type(id) == "string" and BagVariantKey(info, bag, slot) == id) then
                    n = n + info.stackCount
                end
            end
        end
    end
    return n
end

local function StopRun(msg, bagFull)
    if msg then Print(msg) end
    if S.session then S.session.lastTake = GetTime() end
    local finished=S.run
    S.bagFullWarning = bagFull and true or nil
    S.run = nil
    ns.Fire("RUNSTATE")
    ns.RefreshSoon()
    if finished and ns.MailReview then ns.MailReview.Complete(finished) end
end
ns.StopRun = StopRun

local function Progress(head)
    S.progressHead = head
    ns.Fire("PROGRESS")
end

-- Exactly one timer is pending at a time; starting a new one cancels the old.
local function Later(delay, fn)
    local run = S.run
    run.tok = run.tok + 1
    local tok = run.tok
    C_Timer.After(delay, function()
        if S.run == run and run.tok == tok then fn() end
    end)
end

local Step, Poll, Settle, Resync, Advance, Attempt
local CurrentMailboxMoney

-- Re-read bags + mailbox and queue whatever is still worth taking.
local function Replan()
    local run = S.run
    if run.selected or run.hadCOD then return true end
    if not TryPlan(false) then
        ns.Fire("RECOMPUTED")
        StopRun("Planning failed. Withdrawal stopped.")
        return false
    end
    run.queue = {}
    for _, e in ipairs(S.plan.entries) do run.queue[#run.queue + 1] = e end
    return true
end

-- Free slots in the ordinary bags right now.
local function FreeSlots()
    local free = 0
    for _, bag in ipairs(BagIds()) do
        local nFree, family = C_Container.GetContainerNumFreeSlots(bag)
        if Plain(family) and family == 0 then free = free + (nFree or 0) end
    end
    return free
end

-- May this attachment be taken without eating into the slots to keep free?
-- It may if there is a spare slot, or if it fits whole into a partial stack.
-- Checked against the bags as they are NOW, whatever the plan assumed.
local function CanStore(e)
    local keep = max(0, db.keepFree or 1)
    if FreeSlots() > keep then return true end
    return PartialRoom(e.id, e.key or e.codKey) >= e.count
end

-- Plan ordinary Inbox requests against one shared bag budget. Mail items
-- are indivisible attachments; use a compatible partial stack or one new
-- ordinary bag slot. Unknown item data is conservatively treated as a slot.
-- The live CanStore check remains authoritative as bags and mail can change.
function ns.PlanInboxWithdrawal(requests, gold, single, allowCOD, lastKey)
    local wanted, totals = {}, {}
    for key, amount in pairs(requests or {}) do
        if type(amount)=="number" and amount>0 then wanted[key]=math.huge end
    end
    if next(wanted)==nil and not (gold and gold>0) then return {}, totals, false end
    local candidates=SelectedEntries(wanted,gold,single,allowCOD)
    local budget=max(0,FreeSlots()-max(0,db.keepFree or 1))
    local room, stacks={},{}
    local function Stack(id)
        if stacks[id]==nil then
            local size,known=StackOf(id)
            stacks[id]=known and size or false
        end
        return stacks[id]
    end
    for _,bag in ipairs(BagIds()) do
        for slot=1,(C_Container.GetContainerNumSlots(bag) or 0) do
            local info=C_Container.GetContainerItemInfo(bag,slot)
            if info and Plain(info.itemID) and Plain(info.stackCount) then
                local variant=BagVariantKey(info,bag,slot)
                local size=Stack(info.itemID)
                if variant and size and info.stackCount<size then
                    room[variant]=room[variant] or {}
                    room[variant][#room[variant]+1]=size-info.stackCount
                end
            end
        end
    end
    local function Key(e) return e.key or e.id end
    -- Fill existing selections before the newly edited row. Prefer free mail
    -- over COD, and large stacks over small ones to make Max useful even
    -- when the inbox contains mixed-size attachments.
    if not single then
        for i,e in ipairs(candidates) do e.planOrder=i end
        table.sort(candidates,function(a,b)
            if not not a.money ~= not not b.money then return not a.money end
            if a.money then return a.planOrder<b.planOrder end
            if (Key(a)==lastKey) ~= (Key(b)==lastKey) then return Key(b)==lastKey end
            if not not a.cod ~= not not b.cod then return not a.cod end
            if Key(a)~=Key(b) then return tostring(Key(a))<tostring(Key(b)) end
            if a.count~=b.count then return a.count>b.count end
            return a.planOrder<b.planOrder
        end)
    end
    local entries,limited={},false
    local function Remaining(key)
        return (requests[key] or 0)-(totals[key] or 0)
    end
    -- Fill a slot with the largest reachable quantity of whole attachments.
    -- Exact-size stacks are a fast path; mixed stacks use a bounded subset
    -- search only when necessary (e.g. 10+10 instead of a lone 15).
    local function Pick(group,capacity,need)
        local cap=min(capacity,need)
        local above
        for i,e in ipairs(group) do
            if not e.planned then
                if e.count==cap then return {i},e.count end
                if e.count>cap and e.count<=capacity
                    and (not above or e.count<group[above].count) then above=i end
            end
        end
        local reach,prev={[0]=true},{}
        local high=0
        for i,e in ipairs(group) do
            local n=e.count
            if not e.planned and n<=cap then
                for v=min(cap,high+n),n,-1 do
                    if not reach[v] and reach[v-n] then
                        reach[v],prev[v]=true,i
                    end
                end
                high=min(cap,high+n)
                if reach[cap] then break end
            end
        end
        while high>0 and not reach[high] do high=high-1 end
        if high<cap and above then return {above},group[above].count end
        local result,v={},high
        while v>0 do
            local i=prev[v]
            result[#result+1]=i
            v=v-group[i].count
        end
        return result,high
    end
    local function Add(group,picks,count,key)
        for i=#picks,1,-1 do
            local e=group[picks[i]]
            e.planned=true
            entries[#entries+1]=e
        end
        totals[key]=(totals[key] or 0)+count
    end
    local i=1
    while i<=#candidates do
        local e=candidates[i]
        if e.money then
            entries[#entries+1]=e
            i=i+1
        else
            local key,variant=Key(e),e.codKey or e.key
            local group={e}
            i=i+1
            while i<=#candidates do
                local x=candidates[i]
                if x.money or Key(x)~=key or (x.codKey or x.key)~=variant or
                    (not not x.cod)~=(not not e.cod) then break end
                group[#group+1]=x
                i=i+1
            end
            local size=Stack(e.id)
            local partial=variant and room[variant]
            -- An exact request for full stacks need not round up because of
            -- an unrelated small attachment that fits an existing partial.
            local exactFull=false
            if size and Remaining(key)%size==0 and budget>=Remaining(key)/size then
                local full=0
                for _,x in ipairs(group) do if x.count==size then full=full+1 end end
                exactFull=full>=Remaining(key)/size
            end
            if partial and size and not exactFull then
                table.sort(partial)
                for j,capacity in ipairs(partial) do
                    if Remaining(key)<=0 then break end
                    local picks,count=Pick(group,capacity,Remaining(key))
                    Add(group,picks,count,key)
                    partial[j]=capacity-count
                end
            end
            while budget>0 and Remaining(key)>0 do
                local picks,count
                if size and variant then
                    picks,count=Pick(group,size,Remaining(key))
                else
                    for j,x in ipairs(group) do
                        if not x.planned then picks,count={j},x.count;break end
                    end
                end
                if not count or count<=0 then break end
                Add(group,picks,count,key)
                budget=budget-1
                if size and variant and count<size then
                    room[variant]=room[variant] or {}
                    room[variant][#room[variant]+1]=size-count
                end
            end
            if Remaining(key)>0 then
                for _,x in ipairs(group) do if not x.planned then limited=true;break end end
            end
        end
    end
    return entries,totals,limited
end

-- The wanted attachments at the front of the queue that sit in the same mail.
local function HeadGroup(run)
    local first = run.queue[1]
    local group = { first }
    for i = 2, #run.queue do
        local e = run.queue[i]
        if e.money or e.mail ~= first.mail then break end
        group[#group + 1] = e
    end
    return group
end

-- A mail whose attachments are ALL wanted can be emptied with one call, which
-- is much faster than one call per attachment. Never used when the mail holds
-- anything not in the plan, and only with room to spare for every attachment.
local function WholeMail(group)
    if not AutoLoot or #group < 2 then return false end
    local mail = group[1].mail
    local _, _, _, _, cash, cod, _, hasItem = GetInboxHeaderInfo(mail)
    if not Plain(cash) or cash ~= 0 then return false end
    if not (hasItem and NoCOD(cod)) then return false end
    local present = 0
    for slot = 1, MAX_ATTACH do
        if ReadAttachment(mail, slot) then present = present + 1 end
    end
    if present ~= #group then return false end
    local seen = {}
    for _, e in ipairs(group) do
        local aid, acount, link = ReadAttachment(mail, e.slot)
        if seen[e.slot] or not AttachmentMatches(e, aid, acount, link) then return false end
        seen[e.slot] = true
    end
    return FreeSlots() - max(0, db.keepFree or 1) >= #group
end

-- Bags and mail report changes a moment late. Before planning again, wait
-- until what they report has stopped changing.
local function Snapshot()
    local parts = { FreeSlots() }
    for id in pairs(S.run.base) do parts[#parts + 1] = BagCount(id) end
    return table.concat(parts, ":")
end

local function WaitStable(cb, waited, last, same)
    waited, same = waited or 0, same or 0
    local snap = Snapshot()
    if snap == last then same = same + 0.3 else same = 0 end
    if same >= 0.9 or waited >= 6 then return cb() end
    Later(0.3, function() WaitStable(cb, waited + 0.3, snap, same) end)
end

Advance = function()
    local run = S.run
    local c = run.cur
    run.cur = nil
    if c.review and ns.MailReview then ns.MailReview.Note(run,c.review) end
    if c.goldStats then ns.RecordMailGold(c.goldStats.earned,c.goldStats.spent) end
    local ses = S.session
    for _, x in ipairs(c.list) do
        table.remove(run.queue, 1)
        run.taken = run.taken + 1
        if x.money then
            ses.money = (ses.money or 0) + x.money
        else
            local key = x.key or x.id
            run.expect[key] = (run.expect[key] or 0) + x.count
            local variant = x.key or x.actualKey
            if variant then ses.variants[variant] = (ses.variants[variant] or 0) + x.count end
            ses.units[x.id] = (ses.units[x.id] or 0) + x.count
            ses.atts = ses.atts + 1
        end
    end
    run.resyncs = 0
    ses.lastTake = GetTime()
    run.delay = max(MIN_DELAY, run.delay * 0.7)
    Progress()
    Later(run.delay, Step)
end

Attempt = function(whole, mail, slot)
    local c = S.run.cur
    c.sent = GetTime()
    c.review=ns.MailReview and ns.MailReview.Capture(mail,whole and #c.list or 1,0) or nil
    c.goldStats=ns.MailReview and ns.MailReview.GoldSnapshot and ns.MailReview.GoldSnapshot(mail,whole and #c.list or 1,0) or nil
    -- Reading the body can refresh the inbox. Verify the actual attachment
    -- at this index once more before issuing the take.
    if not S.run or S.run.cur~=c then return end
    if whole then
        if not WholeMail(c.list) then return Resync() end
        c.issued=true
        AutoLoot(mail)
    else
        local _,_,_,_,_,cod=GetInboxHeaderInfo(mail)
        local id,count,link=ReadAttachment(mail,slot)
        if not NoCOD(cod) or not AttachmentMatches(c.list[1],id,count,link) then return Resync() end
        c.issued=true
        TakeInboxItem(mail,slot)
    end
    Later(POLL, Poll)
end

Poll = function()
    local run = S.run
    local c = run and run.cur
    if not c or not c.issued then return end
    local now = GetTime()
    if c.money then
        if CurrentMailboxMoney() <= c.moneyBefore - c.list[1].money then return Advance() end
        if now - c.sent >= TAKE_TIMEOUT then return Resync() end
        return Later(POLL, Poll)
    end
    -- Items in the bags are proof. A shrinking mailbox is proof too, but the
    -- bags get a second to say so first.
    local bagsUp, gain = true, 0
    for id, t in pairs(c.ids) do
        local n = BagCount(id)
        gain = gain + max(0, n - t.before)
        if n < t.before + t.sum then bagsUp = false end
    end
    if bagsUp then return Advance() end
    if gain > c.gain then c.gain, c.sent = gain, now end      -- still arriving: keep waiting
    local mailDown = true
    for _, s in pairs(c.same) do
        if CountIdentical(s.id, s.count, s.key) > s.before - s.n then mailDown = false break end
    end
    if mailDown and now - c.sent >= 1.0 then return Advance() end
    if now - c.sent >= TAKE_TIMEOUT + (c.whole and 0.4 * #c.list or 0) then
        return Resync()
    end
    Later(POLL, Poll)
end

-- The mail did not answer. Wait, then plan again from the real state.
Resync = function()
    local run = S.run
    local stalled=run.cur
    run.cur = nil
    run.resyncs = run.resyncs + 1
    if run.resyncs > MAX_RESYNCS then
        return StopRun(("Mail isn't responding, stopped after %d attachments. Click Take Items to carry on: it counts what is already in your bags."):format(run.taken))
    end
    run.delay = MAX_DELAY
    Progress("Mail is slow, waiting...")
    Later(2.0, function()
        WaitStable(function()
            -- Never reissue an unconfirmed pickup against a lookalike
            -- stack. Preserve the original baselines across the wait.
            if stalled and stalled.issued then
                local confirmed
                if stalled.money then
                    confirmed=CurrentMailboxMoney()<=stalled.moneyBefore-stalled.list[1].money
                else
                    local bagsUp,mailDown=true,true
                    for id,t in pairs(stalled.ids) do
                        if BagCount(id)<t.before+t.sum then bagsUp=false end
                    end
                    for _,a in pairs(stalled.same) do
                        if CountIdentical(a.id,a.count,a.key)>a.before-a.n then mailDown=false end
                    end
                    confirmed=bagsUp or mailDown
                end
                if not confirmed then
                    return StopRun("Pickup not confirmed. Check your bags and mail before continuing.")
                end
                run.cur=stalled
                return Advance()
            end
            if not Replan() then return end
            run.total = run.taken + #run.queue
            Step()
        end)
    end)
end

local function BagsCaughtUp()
    local run = S.run
    for id, add in pairs(run.expect) do
        if BagCount(id) < (run.base[id] or 0) + add then return false end
    end
    return true
end

-- Queue empty: let the bags catch up, then look again. New mail may have loaded
-- (the mailbox only shows 50), or actual stacking may have left usable space.
Settle = function(waited)
    local run = S.run
    waited = waited or 0
    if not BagsCaughtUp() then
        if waited < SETTLE_WAIT then
            return Later(0.25, function() Settle(waited + 0.25) end)
        end
        return StopRun("Pickup confirmed in mail; bags have not updated. Check your bags before continuing.")
    end
    WaitStable(function()
        if not Replan() then return end
        -- Another round only if the last one got somewhere (otherwise what is
        -- left is what the bags have no room for).
        if #run.queue > 0 and run.passes < MAX_PASSES and run.taken ~= run.lastPassTaken then
            run.passes = run.passes + 1
            run.lastPassTaken = run.taken
            run.total = run.taken + #run.queue
            return Step()
        end
        local extra = ""
        if run.skipped > 0 then
            extra = (", left %d in the mail to keep %d bag slot(s) free"):format(run.skipped, max(0, db.keepFree or 1))
        elseif run.missing > 0 then
            extra = (" (%d had already gone)"):format(run.missing)
        end
        StopRun(("Done: completed %d pickups%s."):format(run.taken, extra), run.skipped > 0)
    end)
end

CurrentMailboxMoney = function()
    local _, total = ns.MailMoney()
    return total
end

local function FindMoneyMail(e)
    local num = GetInboxNumItems() or 0
    if e.mail and e.mail <= num then
        local _, _, _, _, money, cod = GetInboxHeaderInfo(e.mail)
        if Plain(money) and (tonumber(money) or 0) == e.money and NoCOD(cod) then return e.mail end
    end
    for mail = 1, num do
        local _, _, _, _, money, cod = GetInboxHeaderInfo(mail)
        if Plain(money) and (tonumber(money) or 0) == e.money and NoCOD(cod) then
            e.mail = mail
            return mail
        end
    end
end

Step = function()
    local run = S.run
    if not run then return end
    if not (MailFrame and MailFrame:IsShown()) then return StopRun("Mailbox closed, stopped.") end
    -- COD jobs are processed before ordinary entries, highest mail index
    -- first. Each charged mail is bound to the displayed snapshot and price.
    -- The ordinary retry/replan machinery never receives a COD entry.
    if run.codJobs and #run.codJobs>0 then
        local job=run.codJobs[1]
        local R=ns.MailReview
        if run.codWaiting then return end
        if not job.record then
            local record,why=R.OpenCODJob(job,run.codOrder)
            if not record then return StopRun(why or "COD mail changed. Check the inbox and try again.") end
            job.record=record
        end
        local e=job.entries[1]
        if not e then
            table.remove(run.codJobs,1)
            return Later(0.03,Step)
        end
        if not CanStore(e) then
            -- Do not pay a charge if the selected item will not fit.
            run.skipped=run.skipped+#job.entries
            table.remove(run.codJobs,1)
            return Later(0.03,Step)
        end
        local a
        for _,item in ipairs(job.record.takeItems or {}) do
            if item.slot==e.slot and item.count==e.count and VariantKey(item.link)==e.codKey then a=item; break end
        end
        if not a then return StopRun("COD attachment changed. Nothing further paid.") end
        local before=BagCount(e.codKey)
        run.codWaiting=true
        R.Take(job.record,a,function(ok,why,updated)
            if S.run~=run then return end
            run.codWaiting=nil
            if not ok then return StopRun(why or "COD pickup not confirmed. No automatic retry.") end
            table.remove(job.entries,1)
            run.taken=run.taken+1
            job.record=updated
            run.codOrder=R.InboxOrder()
            if #job.entries==0 then table.remove(run.codJobs,1)
            elseif not updated then return StopRun("COD mail disappeared. Nothing further paid.") end
            Progress()
            -- No further paid requests until the received stack is visible
            -- in the bags, so stale bag space cannot cause another charge.
            local started=GetTime()
            local function landed()
                if BagCount(e.codKey)>=before+e.count then return Step() end
                if GetTime()-started>=6 then return StopRun("COD pickup confirmed in mail; bags have not updated. No further payments.") end
                Later(0.1,landed)
            end
            Later(0.08,landed)
        end,{run=run,price=job.record.cod})
        return
    elseif run.codJobs then
        run.codJobs=nil
        -- The paid phase already credited the session. Baseline ordinary
        -- bag confirmation only after those pickups have settled.
        return Later(0.25,function()
            WaitStable(function()
                for key in pairs(run.base) do run.base[key]=BagCount(key) end
                Step()
            end)
        end)
    end
    -- Look at the bags only once they show everything taken so far.
    if not BagsCaughtUp() then
        run.waitSince = run.waitSince or GetTime()
        if GetTime() - run.waitSince < SETTLE_WAIT then return Later(0.1, Step) end
        return StopRun("Pickup confirmed in mail; bags have not updated. Check your bags before continuing.")
    end
    run.waitSince = nil
    local e = run.queue[1]
    if not e then return Settle() end

    if e.money then
        local before = CurrentMailboxMoney()
        local mail = FindMoneyMail(e)
        if not mail then
            table.remove(run.queue, 1)
            run.missing = run.missing + 1
            return Later(0.02, Step)
        end
        local review=ns.MailReview and ns.MailReview.Capture(mail,0,e.money) or nil
        local _,_,_,_,cash,cod=GetInboxHeaderInfo(mail)
        if not Plain(cash) or cash~=e.money or not NoCOD(cod) then return Resync() end
        run.cur = { list = { e }, ids = {}, same = {}, issued = true, sent = GetTime(), gain = 0, money = true, moneyBefore = before, review=review, goldStats=ns.MailReview and ns.MailReview.GoldSnapshot and ns.MailReview.GoldSnapshot(mail,0,e.money) }
        TakeInboxMoney(mail)
        return Later(POLL, Poll)
    end

    local group = HeadGroup(run)
    local whole = WholeMail(group)
    local list, mail, slot
    if whole then
        list, mail = group, group[1].mail
    else
        if not CanStore(e) then
            -- Would eat into the slots to keep free: leave it in the mail.
            table.remove(run.queue, 1)
            run.skipped = run.skipped + 1
            return Later(0.02, Step)
        end
        mail, slot = FindAttachment(e)
        if not mail then
            -- Gone already (taken by hand?): skip it.
            table.remove(run.queue, 1)
            run.missing = run.missing + 1
            return Later(0.02, Step)
        end
        list = { e }
    end

    -- Retain the actual variant for the per-variant visit summary, even for Craft.
    for _, x in ipairs(list) do
        if not x.key then
            local _, _, link = ReadAttachment(mail, whole and x.slot or slot)
            x.actualKey = VariantKey(link)
        end
    end

    -- What the bags must reach for this take to count. Bags can lag behind the
    -- mail, so items from the previous take that haven't shown up yet are
    -- counted as already there (otherwise their late arrival would be mistaken
    -- for this one).
    local ids, same = {}, {}
    for _, x in ipairs(list) do
        local identity = x.key or x.id
        local t = ids[identity]
        if not t then t = { sum = 0 }; ids[identity] = t end
        t.sum = t.sum + x.count
        local k = tostring(identity) .. "#" .. x.count
        local s = same[k]
        if not s then s = { id = x.id, key = x.key, count = x.count, n = 0 }; same[k] = s end
        s.n = s.n + 1
    end
    for id, t in pairs(ids) do
        if run.base[id] == nil then run.base[id] = BagCount(id) end
        t.before = max(BagCount(id), run.base[id] + (run.expect[id] or 0))
    end
    for _, s in pairs(same) do s.before = CountIdentical(s.id, s.count, s.key) end
    run.cur = { list = list, ids = ids, same = same, sent = 0, gain = 0, whole = whole }
    Attempt(whole, mail, slot)
end

function ns.StartTake(requests, gold, single, excludeCOD, lastKey)
    if db.craftOnly and (requests or gold) then return end
    if ns.MailReview and ns.MailReview.Busy() then return Print("Finish reviewing the current mail first.") end
    if ns.Send and ns.Send.Busy() then return Print("Finish the outgoing shipment first.") end
    if S.run or S.codPrompt then return end
    if not (MailFrame and MailFrame:IsShown()) then return Print("Open the mailbox first.") end
    if requests then
        local copy={}
        for k,v in pairs(requests) do copy[k]=v end
        requests=copy
    end
    -- Just stopped? Give the bags a moment so the plan sees what really arrived.
    if GetTime() - (S.session.lastTake or 0) < 2 then
        Print("Letting the last items land...")
        local visit = S.session
        local token = {}
        S.pending = token
        return C_Timer.After(1.5, function()
            if S.session == visit and S.pending == token and MailFrame:IsShown() then ns.StartTake(requests, gold, single, excludeCOD, lastKey) end
        end)
    end
    S.pending = nil
    if not ns.Refresh(true,not excludeCOD) then return Print("Planning failed. Nothing taken.") end
    local entries,limited
    if requests then
        local totals
        entries,totals,limited=ns.PlanInboxWithdrawal(requests,gold,single,not excludeCOD,lastKey)
    else
        entries=(S.plan and S.plan.entries) or {}
    end
    if #entries==0 then
        if limited then
            S.bagFullWarning=true
            ns.Fire("RUNSTATE")
            return Print("Not enough bag space to take these items.")
        end
        return Print("Nothing to take.")
    end
    local function begin(jobs,order)
        if S.run or not (MailFrame and MailFrame:IsShown()) then return end
        local run = { queue = {}, total = #entries, taken = 0, lastPassTaken = -1, missing = 0, skipped = 0, resyncs = 0, passes = 1,
                      delay = MIN_DELAY * 2, tok = 0, expect = {}, base = {}, selected = requests,
                      codJobs=jobs, codOrder=order, hadCOD=jobs~=nil }
        S.bagFullWarning=nil
        run.single=single
        S.run=run
        for _,e in ipairs(entries) do
            if not e.cod then
                run.queue[#run.queue+1]=e
                local key=e.key or e.id
                if key and run.base[key]==nil then run.base[key]=BagCount(key) end
            end
        end
        ns.Fire("RUNSTATE")
        Progress()
        Step()
    end
    local paid=false
    for _,e in ipairs(entries) do if e.cod then paid=true; break end end
    if not paid then return begin() end
    local R=ns.MailReview
    if not R or not R.PrepareCOD or not R.ShowCODDialog then return Print("COD confirmation unavailable. No mail taken.") end
    local jobs,total,order=R.PrepareCOD(entries)
    if not jobs then return Print("COD mail changed or details unavailable. Check the inbox and try again.") end
    local visit=S.session
    local token={}
    S.codPrompt=token
    R.ShowCODDialog(jobs,total,function(choice)
        if S.codPrompt~=token then return end
        S.codPrompt=nil
        if S.session~=visit or not MailFrame:IsShown() then return end
        if choice=="exclude" then return ns.StartTake(requests,gold,single,true,lastKey) end
        if choice=="accept" then
            if not R.CODOrderMatches(order) or not R.CanAffordCOD(total) then
                return Print("COD mail or available gold changed. Check the inbox and try again.")
            end
            begin(jobs,order)
        end
    end)

end

function ns.IsRunning() return S.run ~= nil end

---------------------------------------------------------------
-- Events
---------------------------------------------------------------
local ev = CreateFrame("Frame")
ns.ev = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("MAIL_SHOW")
ev:RegisterEvent("MAIL_CLOSED")
ev:RegisterEvent("MAIL_INBOX_UPDATE")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("UI_ERROR_MESSAGE")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        -- Keep the original internal addon/SavedVariables identity so
        -- existing BulkBuddy installations upgrade directly to MailBuddy.
        BulkBuddyDB = BulkBuddyDB or CraftBuddyDB or {}
        db = BulkBuddyDB
        ns.db = db
        -- the old on/off "repeat every 10 seconds" becomes a chosen interval
        if db.afk and db.afk.repeatEvery == nil and db.afk.repeatSound ~= nil then
            db.afk.repeatEvery = db.afk.repeatSound and 10 or 0
        end
        -- Upgrade the legacy checkbox without losing the user's choice.
        if db.favoriteCategoryDisplay==nil then
            db.favoriteCategoryDisplay=db.hideFavoriteCategoryText and "Hidden" or "Shown"
        end
        db.hideFavoriteCategoryText=nil
        CopyDefaults(db, DEFAULTS)
        ns.TrackOwnCharacter()
        if db.profCacheV ~= 3 then          -- earlier caches were shared by all characters
            db.profCache, db.profCacheByChar, db.profCacheV = nil, {}, 3
        end
        -- The old selection was account-wide and had no owner. Preserve
        -- any legacy draft as backup data, but never assign it to the first
        -- character that logs in after upgrading.
        if db.work ~= nil then
            if type(db.work) == "table" and type(db.work.mats) == "table" and #db.work.mats > 0
                and db.legacyCraftWork == nil then
                db.legacyCraftWork = db.work
            end
            db.work = nil
        end
        db.recipeTab = nil
        ns.Fire("LOADED")
    elseif event == "PLAYER_LOGIN" then
        ns.TrackOwnCharacter()
    elseif event == "MAIL_SHOW" then
        ns.TrackOwnCharacter()
        ns.ValidateCraftWork()
        NewSession()
        ns.Fire("MAIL_SHOW")
        ns.RefreshSoon()
    elseif event == "MAIL_CLOSED" then
        S.pending = nil
        S.codPrompt = nil
        if S.run then StopRun("Mailbox closed, stopped.") end
        ns.Fire("MAIL_CLOSED")
    elseif event == "UI_ERROR_MESSAGE" then
        local run = S.run
        if run then
            if Plain(arg2) and ERR_INV_FULL and arg2 == ERR_INV_FULL then
                StopRun("Bags are full, stopped.", true)
            elseif Plain(arg2) and ERR_MAIL_DATABASE_ERROR and arg2 == ERR_MAIL_DATABASE_ERROR
                and run.cur and run.cur.issued then
                run.delay = min(run.delay * 2, MAX_DELAY)
            end
        end
    else
        if S.run and S.run.cur and (event == "MAIL_INBOX_UPDATE" or event == "BAG_UPDATE_DELAYED") then
            Poll()   -- something changed: check now instead of waiting for the timer
        end
        if event == "GET_ITEM_INFO_RECEIVED" and not S.itemInfoQueued then
            S.itemInfoQueued=true
            C_Timer.After(0.1,function()
                S.itemInfoQueued=nil
                if S.watching then ns.Fire("ITEMINFO") end
            end)
        end
        ns.RefreshSoon()
    end
end)

-- MailBuddy / MailSearch.lua
-- Class/subclass searches are independent of the player's learned professions.
-- Profession searches combine common material classes with recipe reagents
-- read by MailBuddy on any character. No profession window is opened here.
local ADDON, ns = ...
local function Normalize(s)
    return (s or ""):lower():match("^%s*(.-)%s*$"):gsub("%s+", " ")
end

-- Numeric class/subclass IDs avoid dependence on localized item type names.
-- https://warcraft.wiki.gg/wiki/ItemType
local categories = {}
local function Category(words, class, subs)
    local rule = { class = class, subs = subs }
    for word in words:gmatch("[^|]+") do categories[word] = rule end
end
Category("herb|herbs|herbalism", 7, {[9]=true})
Category("cloth|cloths", 7, {[5]=true})
Category("leather|leathers|hide|hides|skinning", 7, {[6]=true})
Category("mining|metal|metals|metal & stone|metal and stone|stone|stones", 7, {[7]=true})
Category("meat|cooking materials", 7, {[8]=true})
Category("elemental|elementals|elemental materials", 7, {[10]=true})
Category("enchanting materials", 7, {[12]=true})
Category("engineering parts|parts", 7, {[1]=true,[2]=true,[3]=true,[17]=true})
Category("trade goods|tradegoods", 7)
Category("recipe|recipes", 9)
Category("pattern|patterns", 9, {[1]=true,[2]=true})
Category("plans", 9, {[4]=true})
Category("schematic|schematics", 9, {[3]=true})
Category("formula|formulas", 9, {[8]=true})
Category("gem|gems", 3)
Category("weapon|weapons", 2)
Category("armor|armour", 4)
Category("consumable|consumables", 0)

-- Gathering words above are strict categories. Crafting professions include
-- their characteristic material classes and recipe scrolls, as well as an
-- account-wide reverse index of actual recipe reagents.
local professions = {}
local function Profession(words, line, recipe, subs)
    local rule = { line = line, recipe = recipe, subs = subs or {} }
    for word in words:gmatch("[^|]+") do professions[word] = rule end
end
Profession("alchemy|alchemist", 171, 6, {[9]=true})
Profession("blacksmithing|blacksmith|smithing", 164, 4, {[7]=true})
Profession("cooking|cook", 185, 5, {[8]=true})
Profession("enchanting|enchanter", 333, 8, {[12]=true})
Profession("engineering|engineer", 202, 3, {[1]=true,[2]=true,[3]=true,[17]=true,[7]=true})
Profession("first aid|firstaid|bandaging", 129, 7, {[5]=true})
Profession("leatherworking|leatherworker|leather working", 165, 1, {[6]=true})
Profession("tailoring|tailor", 197, 2, {[5]=true})
Profession("fishing", 356, 9)
Profession("jewelcrafting|jewelcrafter", 755, 10, {[4]=true})
Profession("inscription|scribe", 773, 11, {[16]=true})

-- Small verified cross-profession starter set; not a complete recipe DB.
-- The live recipe cache adds the other materials as professions are read.
local starter = {
    [197] = {[2604]=true}, -- Red Dye
    [165] = {[2320]=true,[2321]=true}, -- Coarse/Fine Thread
    [202] = {[4306]=true}, -- Silk Cloth
    [185] = {[2452]=true,[3357]=true}, -- Swiftthistle/Liferoot
    [129] = {[3357]=true}, -- Liferoot
}

local itemClasses = {}
local function ItemClass(id)
    local known = itemClasses[id]
    if known then return known[1], known[2] end
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local class, sub
    if instant then
        local ok, _, _, _, _, _, c, s = pcall(instant, id)
        if ok then class, sub = c, s end
    end
    if type(class) ~= "number" or type(sub) ~= "number" then
        local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        if info then
            local ok, _, _, _, _, _, _, _, _, _, _, _, c, s = pcall(info, id)
            if ok then class, sub = c, s end
        end
    end
    if type(class) == "number" and type(sub) == "number" then
        itemClasses[id] = {class, sub}
        return class, sub
    end
    -- Do not cache failures: item data can arrive later.
end

local function AddMats(set, mats)
    for _, mat in ipairs(mats or {}) do
        if mat.id then set[mat.id] = true end
    end
end

local function Reagents(line)
    local set = {}
    for id in pairs(starter[line] or {}) do set[id] = true end
    local db = ns.db
    if not db then return set end
    for _, charCache in pairs(db.profCacheByChar or {}) do
        local cache = charCache[line]
        if cache then
            for id, present in pairs(cache.reagentIDs or {}) do
                if present then set[id] = true end
            end
            for _, recipe in ipairs(cache.recipes or {}) do AddMats(set, recipe.mats) end
        end
    end
    for _, recipe in ipairs(db.recipes or {}) do
        if recipe.prof == line then AddMats(set, recipe.mats) end
    end
    return set
end

local function IsCraftingReagent(id)
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if info then
        local ok, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, reagent = pcall(info, id)
        return ok and reagent == true
    end
    return false
end

-- Build a predicate once per search, rather than rebuilding the reagent index
-- for every item. Reserved category words are exact and case-insensitive.
-- Other queries preserve ordinary literal substring matching. "name:" forces
-- a literal item-name search even for a reserved keyword.
function ns.MailSearchMatcher(query, inbox)
    query = Normalize(query)
    local literal = query:match("^name:%s*(.*)$")
    if literal then
        return function(item) return literal ~= "" and item.name:lower():find(literal, 1, true) ~= nil end
    end
    if inbox and (query == "auction" or query == "auction house" or query == "ah") then
        return function(item) return item.auction == true end
    end
    if query == "items" or query == "equipment" then
        return function(item)
            local class = ItemClass(item.id)
            return class == 2 or class == 4
        end
    end
    local category = categories[query]
    if category then
        return function(item)
            local class, sub = ItemClass(item.id)
            return (class == category.class and (not category.subs or category.subs[sub]))
                or (query == "gems" or query == "gem") and class == 7 and sub == 4
        end
    end
    local prof = professions[query]
    if prof then
        local reagents = Reagents(prof.line)
        return function(item)
            if reagents[item.id] then return true end
            local class, sub = ItemClass(item.id)
            return (class == 7 and prof.subs[sub]) or (class == 9 and sub == prof.recipe)
        end
    end
    if query == "crafting" or query == "reagents" or query == "reagent"
        or query == "materials" or query == "mats" or query == "crafting materials" then
        return function(item)
            local class = ItemClass(item.id)
            return class == 7 or class == 5 or IsCraftingReagent(item.id)
        end
    end
    -- Ore/bar are narrower than the Metal & Stone subclass.
    if query == "ore" or query == "ores" or query == "bar" or query == "bars" then
        local word = (query == "ore" or query == "ores") and "ore" or "bar"
        return function(item)
            local class, sub = ItemClass(item.id)
            return class == 7 and sub == 7 and item.name:lower():match("%f[%a]" .. word .. "%f[%A]") ~= nil
        end
    end
    return function(item) return item.name:lower():find(query, 1, true) ~= nil end
end


-- Keep suggestion labels aligned with the actual supported predicates.
function ns.SearchCategorySuggestions(query,inbox,reopen)
    query=Normalize(query)
    local colors=ns.Send and ns.Send.RecipientColors or {}
    local entries={
        {"Materials"},{"Equipment"},{"Alchemy","Alchemist"},{"Blacksmithing","Blacksmith"},
        {"Cooking",nil,{0.96,0.70,0.35}},{"Enchanting","Enchanter"},{"Engineering","Engineer"},
        {"First Aid",nil,{0.92,0.45,0.48}},{"Fishing",nil,{0.45,0.70,0.95}},
        {"Herbalism","Alchemist"},{"Leatherworking","Leatherworker"},{"Mining","Blacksmith"},
        {"Skinning","Leatherworker"},{"Tailoring","Tailor"}
    }
    -- Opening an already selected preset browses all categories again.
    -- The actual search text stays untouched; only the popup query changes.
    if reopen and query~="" then
        for _,entry in ipairs(entries) do
            if entry[1]:lower()==query then query=""; break end
        end
    end
    local result={}
    for _,entry in ipairs(entries) do
        if query=="" or entry[1]:lower():sub(1,#query)==query then
            result[#result+1]={label=entry[1],color=entry[3] or colors[entry[2] or ""]}
        end
    end
    return result
end

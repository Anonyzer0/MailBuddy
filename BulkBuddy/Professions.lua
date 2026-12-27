-- MailBuddy / Professions.lua
--
-- Reads the recipes you know from your professions, and the materials each one
-- needs, straight from the game (no outside data). The game only hands out
-- recipes while a profession window is loaded, so the first time a profession
-- is used it is opened for a moment, read, and closed again; the result is
-- kept in the saved variables so later visits are instant. "Re-read" refreshes
-- it (after learning new recipes).

local ADDON, ns = ...
local P = {}
ns.Prof = P

local min = math.min

local SKIP = { [794] = true, [356] = true }     -- archaeology, fishing: nothing to craft

function P.Available()
    return C_TradeSkillUI ~= nil and C_TradeSkillUI.OpenTradeSkill ~= nil
        and C_TradeSkillUI.GetAllRecipeIDs ~= nil and GetProfessions ~= nil
end

-- The professions this character has learned.
function P.List()
    local out = {}
    if not GetProfessions then return out end
    local t = { GetProfessions() }
    for i = 1, 5 do
        local idx = t[i]
        if idx then
            local name, icon, _, _, _, _, skillLine = GetProfessionInfo(idx)
            if name and skillLine and not SKIP[skillLine] then
                out[#out + 1] = { name = name, icon = icon, skillLine = skillLine }
            end
        end
    end
    return out
end

function P.Cached(skillLine)
    local c = ns.db and ns.ProfCache()[skillLine]
    return c and c.recipes and c
end

-- The basic (always required) item reagents of a recipe, as { id, alt, qty }.
local function ReadMats(recipeID)
    local mats = {}
    local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not ok or type(schem) ~= "table" or not schem.reagentSlotSchematics then return mats end
    local basic = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
    for _, slot in ipairs(schem.reagentSlotSchematics) do
        local rs = slot.reagents
        if slot.reagentType == basic and rs and rs[1] and rs[1].itemID then
            local id = rs[1].itemID
            -- Only a bar gets a second item (its ore, 1:1). Anything else starts
            -- without one; add it yourself in the window. (An ore asked for
            -- directly is left alone: a bar can't be smelted again.)
            mats[#mats + 1] = { id = id, alt = ns.ORE_OF[id], altQty = 1, qty = slot.quantityRequired or 1 }
        end
    end
    return mats
end

local token = 0            -- each scan gets a number; a newer scan replaces an older one
local openedByUs = false     -- did we open the profession window (so we close it again)?

-- Does the profession window currently show this profession?
local function ShowsProfession(prof)
    local ts = C_TradeSkillUI
    local base = ts.GetBaseProfessionInfo and ts.GetBaseProfessionInfo()
    if type(base) ~= "table" then return false end
    return base.professionID == prof.skillLine or base.parentProfessionID == prof.skillLine
        or (base.professionName ~= nil and base.professionName == prof.name)
end

-- Does this recipe belong to the profession? (Right after a profession is
-- opened the game can still hand out the previous profession's recipes.)
local function Belongs(id, prof)
    local f = C_TradeSkillUI.GetProfessionInfoByRecipeID
    if not f then return true end
    local ok, info = pcall(f, id)
    if not ok or type(info) ~= "table" then return true end
    if info.professionID == nil and info.parentProfessionID == nil and info.professionName == nil then
        return true     -- nothing to judge by
    end
    return info.parentProfessionID == prof.skillLine or info.professionID == prof.skillLine
        or info.parentProfessionName == prof.name or info.professionName == prof.name
end

-- progress(done, total) while reading; finish(cache) or finish(nil, message).
function P.Scan(prof, progress, finish)
    if not P.Available() then return finish(nil, "Profession recipes aren't available on this client.") end
    local ts = C_TradeSkillUI
    token = token + 1
    local my = token
    local function alive() return my == token end
    local function done(cache, msg)
        if alive() then finish(cache, msg) end
    end
    local function closeOurs()
        if openedByUs and ts.CloseTradeSkill then pcall(ts.CloseTradeSkill) end
        openedByUs = false
    end

    -- Already showing this profession (you opened it yourself)? Leave it open.
    local isReady = ts.IsTradeSkillReady and ts.IsTradeSkillReady()
    if not (isReady and ShowsProfession(prof)) then
        local ok = ts.OpenTradeSkill(prof.skillLine)
        if ok == false then return done(nil, "Couldn't open " .. prof.name .. ".") end
        openedByUs = true
    end

    local tries, lastCount, steady = 0, -1, 0
    local function wait()
        if not alive() then return end
        tries = tries + 1
        local ready = (not ts.IsTradeSkillReady or ts.IsTradeSkillReady())
        local ids = ready and ts.GetAllRecipeIDs() or nil
        local count = ids and #ids or 0
        -- Wait until the right profession is showing AND its recipe list has
        -- stopped growing; give up on the "right profession" check after 6 s
        -- (the per-recipe check below still filters).
        local shows = ShowsProfession(prof) or tries > 24
        if shows and count > 0 and count == lastCount then steady = steady + 1 else steady = 0 end
        lastCount = count
        if steady >= 2 then
            local list, i, n = {}, 1, #ids
            local all, reagentIDs = {}, {}
            local function chunk()
                if not alive() then return end
                local stop = min(i + 24, n)
                for k = i, stop do
                    local info = ts.GetRecipeInfo(ids[k])
                    if info and Belongs(ids[k], prof) then
                        local ok, schematic = pcall(ts.GetRecipeSchematic, ids[k], false)
                        if ok and type(schematic) == "table" then
                            for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
                                for _, reagent in ipairs(slot.reagents or {}) do
                                    if reagent.itemID then reagentIDs[reagent.itemID] = true end
                                end
                            end
                        end
                    end
                    if info and info.learned and info.name then
                        local mats = ReadMats(ids[k])
                        if #mats > 0 then
                            local entry = { id = ids[k], name = info.name, icon = info.icon, mats = mats }
                            all[#all + 1] = entry
                            if Belongs(ids[k], prof) then list[#list + 1] = entry end
                        end
                    end
                end
                i = stop + 1
                if progress then progress(stop, n) end
                if i <= n then
                    C_Timer.After(0, chunk)
                else
                    if #list == 0 then list = all end      -- couldn't verify: better than nothing
                    table.sort(list, function(a, b) return a.name < b.name end)
                    local cache = { name = prof.name, recipes = list, reagentIDs = reagentIDs }
                    ns.ProfCache()[prof.skillLine] = cache
                    closeOurs()
                    ns.Fire("PROF_REAGENTS")
                    done(cache)
                end
            end
            return chunk()
        end
        if tries > 60 then
            closeOurs()
            return done(nil, "The game didn't load " .. prof.name .. ". Open it once yourself, then try again.")
        end
        C_Timer.After(0.25, wait)
    end
    wait()
end

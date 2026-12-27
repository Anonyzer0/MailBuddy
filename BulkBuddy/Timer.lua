-- MailBuddy / Timer.lua
--
-- The "44 seconds left" text. It appears only while you are crafting:
--   * a hook on the crafting call tells it how many crafts you asked for
--     (Create All, or a number),
--   * the first cast tells it how long one craft takes (measured from the real
--     cast, so haste and recipe differences are covered; the time is also
--     remembered per recipe, so the next run can show it from the start),
--   * every finished cast counts one down; an interrupt hides it.

local ADDON, ns = ...
local T = {}
ns.Timer = T

local floor, max, min, ceil = math.floor, math.max, math.min, math.ceil
local F = ns.Fonts
local DEFAULT_POS = { "CENTER", "CENTER", 0, 160 }

local frame, text, extra
local craft          -- the craft being timed, or nil
local preview        -- settings window open: show a sample so it can be placed

local function cfg() return ns.db and ns.db.timer end

---------------------------------------------------------------
-- Text
---------------------------------------------------------------
local function Fmt(sec)
    sec = max(0, ceil(sec - 0.001))
    if sec >= 60 then
        return ("%d min %02d sec left"):format(floor(sec / 60), sec % 60)
    end
    if sec == 1 then return "1 second left" end
    return ("%d seconds left"):format(sec)
end
T.Format = Fmt

-- Time from one cast starting to the next one starting: the cast plus the short
-- gap the game leaves between crafts (about 0.1 s). It is learned per recipe
-- as a running average that is saved between sessions, so the more you craft
-- the steadier the estimate. A recipe never crafted before starts from a
-- typical gap, counted as 3 samples so the first noisy measurements can't
-- swing a long countdown. The average follows roughly the last 40 crafts, so it
-- catches up within a minute or two if your ping or the server changed.
local GAP_GUESS, GAP_WEIGHT, MAX_SAMPLES = 0.1, 3, 40

local function Record(spellID, dur)
    local c = cfg()
    c.cycles = c.cycles or {}
    local rec = spellID and c.cycles[spellID]
    if type(rec) == "number" then rec = { avg = rec, n = 5 } end      -- older save format
    if type(rec) ~= "table" then rec = { avg = dur + GAP_GUESS, n = GAP_WEIGHT } end
    if spellID then c.cycles[spellID] = rec end
    return rec
end

local function Cycle(c)
    local avg = c.rec and c.rec.avg or (c.dur + GAP_GUESS)
    return max(c.dur, avg)
end

local function Left()
    local c = craft
    if not c or not c.dur then return nil end
    if c.fake then return c.total * c.dur - (GetTime() - c.t0) end
    local cycle, now = Cycle(c), GetTime()
    if c.casting then
        return max(0, c.castEnd - now) + (c.total - c.done - 1) * cycle
    end
    if c.lastStart then
        -- between casts: the next one is due a cycle after the last began
        return max(0, c.lastStart + cycle - now) + c.dur + (c.total - c.done - 1) * cycle
    end
    return (c.total - c.done) * cycle
end
T.Left = Left
function T.Shown() return craft and craft.disp end

local function Place()
    local c = cfg()
    local p = c and c.pos or DEFAULT_POS
    frame:ClearAllPoints()
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

-- Independent AFK warning size, 12 by default.
function T.AfkTextSize()
    local afk = ns.db and ns.db.afk
    return max(8,min(72,floor(tonumber(afk and afk.textSize) or 12)))
end

-- Font, size, lock: applied from the settings window.
function T.Apply()
    local c = cfg()
    if not (frame and c) then return end
    local size = max(8, min(72, floor(c.size or 24)))
    F.Set(text, size, c.outline and "OUTLINE" or "")
    local esize = T.AfkTextSize()
    F.Set(extra, esize, c.outline and "OUTLINE" or "")
    frame:EnableMouse(not c.locked)
    frame.bg:SetShown(not c.locked)
    T.Update(true)
end

local lastShown, lastExtra
function T.Update(force)
    local c = cfg()
    if not (frame and c) then return end
    local s
    if craft and c.enabled then
        local left = Left()
        if left then
            -- Count down smoothly and let corrections creep in over a few
            -- seconds, instead of jumping each time the estimate is refined.
            local now = GetTime()
            if not craft.disp then
                craft.disp = left
            else
                local dt = max(0, now - craft.dispT)
                craft.disp = craft.disp - dt
                craft.disp = craft.disp + (left - craft.disp) * min(1, dt / 3)
            end
            craft.dispT = now
            s = Fmt(max(0, craft.disp))
        end
    end
    local ex = T.extraText
    if not s and not ex and preview then s = Fmt(44) end
    if not s and not ex then
        if frame:IsShown() then frame:Hide() end
        lastShown, lastExtra = nil, nil
        return
    end
    s = s or ""
    if s ~= lastShown or ex ~= lastExtra or force then
        text:SetText(s)
        local w, h = text:GetStringWidth() + 20, text:GetStringHeight() + 12
        if ex then
            extra:SetText(ex)
            local col = T.extraColor or { 1, 1, 1 }
            extra:SetTextColor(col[1], col[2], col[3])
            extra:Show()
            w = max(w, extra:GetStringWidth() + 20)
            h = h + extra:GetStringHeight() + 3
        else
            extra:Hide()
        end
        frame:SetSize(max(80, w), max(20, h))
        lastShown, lastExtra = s, ex
    end
    if not frame:IsShown() then frame:Show() end
end

-- The AFK logout warning line shown above the countdown (nil hides it).
function T.SetExtra(str, color)
    if T.extraText == str and T.extraColor == color then return end
    T.extraText, T.extraColor = str, color
    T.Update()
end

-- What the afk module needs to know about the craft in progress.
function T.Craft() return craft end

function T.SetPreview(on)
    preview = on and true or false
    T.Update(true)
end

---------------------------------------------------------------
-- Craft state
---------------------------------------------------------------
---------------------------------------------------------------
-- Stats: crafting time, crafts and units made, per recipe (never expires)
---------------------------------------------------------------
-- Name, icon and items-per-craft of a recipe. Read while crafting, when the
-- profession is open and the game knows them.
local function Describe(spellID)
    local name, icon, per = nil, nil, 1
    local ts = C_TradeSkillUI
    if ts and spellID then
        if ts.GetRecipeInfo then
            local ok, info = pcall(ts.GetRecipeInfo, spellID)
            if ok and type(info) == "table" then name, icon = info.name, info.icon end
        end
        if ts.GetRecipeSchematic then
            local ok, sch = pcall(ts.GetRecipeSchematic, spellID, false)
            if ok and type(sch) == "table" then
                local lo, hi = sch.quantityMin, sch.quantityMax
                if type(lo) == "number" and lo > 0 then
                    per = (type(hi) == "number" and hi >= lo) and (lo + hi) / 2 or lo
                end
            end
        end
    end
    return name, icon, per
end

local function StatItem(c)
    local items = ns.db.stats.items
    local it = items[c.statKey]
    if not it then
        it = { name = c.name, icon = c.icon, time = 0, casts = 0, units = 0 }
        items[c.statKey] = it
    else
        it.name = it.name or c.name
        it.icon = it.icon or c.icon
    end
    return it
end

-- Units are added per finished cast from the recipe's yield. If the game also
-- reports what was really made (multicraft and so on), the difference is added
-- when the craft ends.
local function Finalize(c)
    if not c or c.fake or c.finalized or not c.statKey then return end
    c.finalized = true
    if c.sawResult then
        local it = StatItem(c)
        it.units = it.units + (c.unitsEvent - (c.unitsEst or 0))
        ns.Fire("STATS")
    end
end

local function End()
    Finalize(craft)
    craft = nil
    T.Update()
end
T.End = End

-- Called when the player logs out mid-craft.
function T.Flush() Finalize(craft) end

function T.Begin(total, spellID)
    local c = cfg()
    if not c then return end
    if type(total) ~= "number" or total < 1 then total = 1 end
    if type(spellID) ~= "number" then spellID = nil end
    Finalize(craft)
    craft = { total = floor(total), done = 0, spellID = spellID, t0 = GetTime(), pending = GetTime(),
              dur = spellID and c.durations[spellID] or nil,
              statKey = spellID, unitsEvent = 0, unitsEst = 0 }
    if spellID then craft.name, craft.icon, craft.per = Describe(spellID) end
    if craft.dur then craft.rec = Record(spellID, craft.dur) end
    T.Update()
end

-- A pretend craft (20 x 2.2 s) so the font, size and position can be tried.
function T.Test()
    craft = { fake = true, total = 20, done = 0, dur = 2.2, t0 = GetTime(), started = true }
    T.Update(true)
end

local function Is(a, b)
    return ns.Plain(a) and ns.Plain(b) and a == b
end

local function OnCastStart(castGUID, spellID)
    -- The trade-skill flag alone also covers item-use spells (e.g. placing
    -- a Fish Bowl). Only an explicit profession crafting request can start
    -- a tracked sequence. Each subsequent cast must belong to that recipe.
    if not craft or craft.fake then return end
    local now = GetTime()
    if craft.done >= craft.total or craft.cancelled
        or (not craft.started and now - craft.pending > 4)
        or (craft.started and not craft.casting and craft.lastEnd and now - craft.lastEnd > 3) then
        End()
        return
    end
    local name, _, icon, startMs, endMs, isTradeSkill = UnitCastingInfo("player")
    if not (ns.Plain(startMs) and ns.Plain(endMs) and type(startMs) == "number" and type(endMs) == "number") then return end
    if not (ns.Plain(spellID) and type(spellID)=="number" and ns.Plain(castGUID)) then return end
    if craft.casting then
        if not Is(castGUID,craft.castGUID) then End() end
        return
    end
    if craft.spellID then
        if not Is(spellID,craft.spellID) then End(); return end
    elseif not (ns.Plain(isTradeSkill) and isTradeSkill) then
        End()
        return
    end
    local c = cfg()
    -- Legacy DoTradeSkill may not expose the recipe ID until the first cast.
    if not craft.spellID then
        craft.spellID, craft.statKey = spellID, spellID
        craft.name, craft.icon, craft.per = Describe(spellID)
    end
    if not craft.name and ns.Plain(name) then craft.name=name end
    if not craft.icon and ns.Plain(icon) then craft.icon=icon end
    craft.started = true
    craft.casting = true
    craft.castGUID = castGUID
    craft.dur = max(0.1, (endMs - startMs) / 1000)
    craft.castEnd = endMs / 1000
    local startS = startMs / 1000
    craft.firstStart = craft.firstStart or startS
    if not craft.rec then craft.rec = Record(craft.spellID or (ns.Plain(spellID) and spellID) or nil, craft.dur) end
    if craft.lastStart then
        local iv, rec = startS - craft.lastStart, craft.rec
        -- a real back-to-back cast: not shorter than the cast, not wildly longer than usual
        if iv >= craft.dur * 0.9 and iv <= max(craft.dur + 0.5, rec.avg + 1.0) then
            rec.n = min(rec.n + 1, MAX_SAMPLES)
            rec.avg = rec.avg + (iv - rec.avg) / rec.n
        end
    end
    craft.lastStart = startS
    if not craft.acctT then craft.acctT = startS end
    if craft.spellID then c.durations[craft.spellID] = craft.dur end
    T.Update()
end

local function OnCastSucceeded(castGUID, spellID)
    if not (craft and craft.casting) then return end
    if not (Is(castGUID, craft.castGUID) and Is(spellID, craft.spellID)) then return end
    craft.casting = false
    craft.done = craft.done + 1
    craft.lastEnd = GetTime()
    if craft.statKey and not craft.fake and craft.acctT then
        -- crafting time = the time between finished crafts (cast + gap)
        local now = GetTime()
        local it = StatItem(craft)
        it.time = it.time + min(max(0, now - craft.acctT), (craft.dur or 3) + 5)
        it.casts = it.casts + 1
        local per = craft.per or 1
        it.units = it.units + per
        craft.unitsEst = craft.unitsEst + per
        craft.acctT = now
        ns.Fire("STATS")
    end
    if craft.done >= craft.total or craft.cancelled then
        local mine = craft
        C_Timer.After(0.4, function() if craft == mine then End() end end)
        -- Only a successful final cast can trigger the batch alert.
        local config = cfg()
        if config and config.completionAlert and not mine.cancelled and not mine.fake and mine.firstStart
            and mine.lastEnd - mine.firstStart > 60 * max(1, tonumber(config.completionMinutes) or 10) then
            ns.Afk.PlayNamed(config.completionSound or "Alarm Clock")
        end
    end
end

local function OnCraftResult(result)
    if not craft or craft.fake or not craft.started or type(result) ~= "table" then return end
    if not (craft.casting or craft.done > 0) then return end
    if ns.Plain(result.recipeID) and not Is(result.recipeID,craft.spellID) then return end
    local q = result.quantity
    if ns.Plain(q) and type(q) == "number" and q > 0 then
        craft.sawResult = true
        craft.unitsEvent = craft.unitsEvent + q
    end
end

-- Stopping a repeated recipe can allow the current cast to finish. Keep
-- counting its real result, but never treat it as a natural batch completion.
local function OnRepeatCancelled()
    if not craft or craft.fake or craft.done >= craft.total then return end
    craft.cancelled = true
    if not craft.casting then End() end
end

local function OnCastStopped(castGUID)
    if craft and craft.casting and Is(castGUID, craft.castGUID) then End() end
end

---------------------------------------------------------------
-- Frame
---------------------------------------------------------------
local function Build()
    frame = CreateFrame("Frame", "MailBuddyTimer", UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:Hide()

    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetAllPoints()
    frame.bg:SetColorTexture(0, 0, 0, 0.35)

    text = frame:CreateFontString(nil, "OVERLAY")
    F.Set(text, 24, "")
    text:SetPoint("BOTTOM", 0, 6)
    text:SetTextColor(1, 1, 1)
    text:SetShadowOffset(1, -1)

    -- second line above the countdown: the AFK logout warning
    extra = frame:CreateFontString(nil, "OVERLAY")
    F.Set(extra, 14, "")
    extra:SetPoint("BOTTOM", text, "TOP", 0, 3)
    extra:SetShadowOffset(1, -1)
    extra:Hide()

    frame:SetScript("OnDragStart", function(self)
        local c = cfg()
        if c and not c.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local c = cfg()
        if not c then return end
        local p, _, rp, x, y = self:GetPoint()
        c.pos = { p, rp, floor(x + 0.5), floor(y + 0.5) }
    end)

    local acc = 0
    -- Cast timeouts must run even when the countdown is hidden.
    local ev = CreateFrame("Frame")
    ev:SetScript("OnUpdate", function(_, dt)
        if not craft and not preview and not T.extraText then return end
        acc = acc + dt
        if acc < 0.1 then return end
        acc = 0
        if craft then
            local now = GetTime()
            if craft.fake then
                if now - craft.t0 >= craft.total * craft.dur then return End() end
            elseif not craft.started and now - craft.pending > 4 then
                return End()          -- the craft never began (no reagents?)
            elseif craft.started and not craft.casting and craft.lastEnd
                and craft.done < craft.total and now - craft.lastEnd > 3 then
                return End()          -- the next cast never came: stopped
            end
        end
        T.Update()
    end)

    ev:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
    ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    ev:RegisterUnitEvent("UNIT_SPELLCAST_INTERRUPTED", "player")
    ev:RegisterUnitEvent("UNIT_SPELLCAST_FAILED", "player")
    ev:RegisterEvent("PLAYER_LOGOUT")
    pcall(ev.RegisterEvent, ev, "TRADE_SKILL_ITEM_CRAFTED_RESULT")   -- what was really made
    ev:SetScript("OnEvent", function(_, event, unit, castGUID, spellID)
        if event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then OnCraftResult(unit)
        elseif event == "PLAYER_LOGOUT" then T.Flush()
        elseif event == "UNIT_SPELLCAST_START" then OnCastStart(castGUID, spellID)
        elseif event == "UNIT_SPELLCAST_SUCCEEDED" then OnCastSucceeded(castGUID, spellID)
        else OnCastStopped(castGUID) end
    end)
end

ns.On("FONT_CHANGED", T.Apply)

ns.On("LOADED", function()
    local c = cfg()
    c.pos = c.pos or { DEFAULT_POS[1], DEFAULT_POS[2], DEFAULT_POS[3], DEFAULT_POS[4] }
    Build()
    Place()
    T.Apply()

    -- How many crafts were asked for: Create All, or a number.
    if C_TradeSkillUI and C_TradeSkillUI.CraftRecipe then
        hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID, count)
            T.Begin(count or 1, recipeID)
        end)
    end
    if C_TradeSkillUI and type(C_TradeSkillUI.StopRecipeRepeat) == "function" then
        hooksecurefunc(C_TradeSkillUI, "StopRecipeRepeat", OnRepeatCancelled)
    end
    if type(StopTradeSkillRepeat) == "function" then
        hooksecurefunc("StopTradeSkillRepeat", OnRepeatCancelled)
    end
    if type(DoTradeSkill) == "function" then       -- older clients
        hooksecurefunc("DoTradeSkill", function(index, count)
            local recipeID
            if type(GetTradeSkillRecipeLink)=="function" then
                local ok,link=pcall(GetTradeSkillRecipeLink,index)
                if ok and ns.Plain(link) and type(link)=="string" then
                    recipeID=tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
                end
            end
            T.Begin(count or 1,recipeID)
        end)
    end
end)

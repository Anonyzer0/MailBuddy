-- MailBuddy / Planner.lua
--
-- Pure arithmetic, no WoW API. Given the attachments sitting in the mailbox,
-- what is already in the bags and how many NEW bag slots may be used, choose
-- WHICH attachments to take so that
--   1. as many crafts as possible are covered,
--   2. the materials end up in the recipe's ratio with as little left over as
--      the attachments allow,
--   3. the number of NEW slots stays within the budget (slots are counted from
--      the real stack sizes and the partial stacks already in the bags).
--
-- A mail attachment can only be taken whole, so per material this is a
-- subset-sum problem: a 0/1 reachability table says which totals can be made
-- from the attachments.
--
-- A material has two item types, "bar" (the item the recipe asks for) and
-- "ore" (an optional secondary raw material, e.g. Iron Ore for Iron Bar, or Wool
-- Cloth for a Bolt of Woolen Cloth). `ratio` says how many "ore" make ONE "bar"
-- (1 for ore and bars; 3 for cloth and bolts). Everything is counted in "ore"
-- units internally (a bar is worth `ratio` of them) and reported back that way.
-- A type is
--   { counts = {20,20,10,...},  -- the attachments, in any order
--     have = 37,                -- already in the bags
--     slotsNow = 2,             -- bag slots already holding it
--     stack = 20 }              -- its max stack size
--
-- Finding the answer:
--   * "n crafts is possible" only gets easier as n goes down, so the largest
--     n is found by binary search, using for every material the fewest slots
--     any reachable total >= what n needs would cost;
--   * for that n, a small DP over the slot budget picks the totals that leave
--     the least over.

local ADDON, ns = ...
ns = ns or {}

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

-- New bag slots needed to add `add` units to a type: partial stacks already
-- in the bags fill first.
local function NewSlots(t, add)
    if add <= 0 then return 0 end
    local room = t.slotsNow * t.stack - t.have
    if room < 0 then room = 0 end
    local rest = add - room
    if rest <= 0 then return 0 end
    return ceil(rest / t.stack)
end

-- 0/1 subset-sum reachability: reach[s] is true when some subset of `counts`
-- adds up to s; pick[s] is the last attachment used to get there.
local function BuildReach(counts, cap)
    local reach, pick = { [0] = true }, {}
    local bound=0
    for i = 1, #counts do
        local c = counts[i]
        if c > 0 and c <= cap then
            bound=min(cap,bound+c)
            for s = bound, c, -1 do
                if not reach[s] and reach[s - c] then
                    reach[s] = true
                    pick[s] = i
                end
            end
        end
    end
    return reach, pick
end

local function Reachable(reach, cap)
    local list = {}
    for s = 0, cap do
        if reach[s] then list[#list + 1] = s end
    end
    return list
end

local function Sum(counts)
    local n = 0
    for i = 1, #counts do n = n + counts[i] end
    return n
end

-- Keep all attainable totals for reconstruction. For feasibility only
-- the largest total at each slot cost matters. Both lists are sorted.
local function BuildSide(bar, ore, capUnits, r)
    r = r or 1
    local barCounts = {}
    for i = 1, #bar.counts do barCounts[i] = bar.counts[i] * r end
    local capBar = min(Sum(barCounts), capUnits)
    local capOre = min(Sum(ore.counts), capUnits)
    local rb, pb = BuildReach(barCounts, capBar)
    local ro, po = BuildReach(ore.counts, capOre)
    local lb, lo = Reachable(rb, capBar), Reachable(ro, capOre)
    local function frontier(t,values,scale)
        local out={}
        for _,n in ipairs(values) do
            local slots=NewSlots(t,n/scale)
            if #out>0 and out[#out].slots==slots then out[#out].n=n
            else out[#out+1]={slots=slots,n=n} end
        end
        return out
    end
    return {bars=frontier(bar,lb,r),ores=frontier(ore,lo,1),lb=lb,lo=lo,pb=pb,po=po,barCounts=barCounts}
end

-- The attachments (indices into counts) that make up exactly s.
local function Reconstruct(pick, counts, s)
    local out = {}
    while s > 0 do
        local i = pick[s]
        if not i then break end
        out[#out + 1] = i
        s = s - counts[i]
    end
    return out
end

-- inp = { mats = { { bar = T, ore = T, qty = 3 }, ... }, budget = new slots allowed }
-- Returns { crafts, waste, newSlots,
--           picks = { [i] = { bar = {idx..}, ore = {idx..} } },
--           have = { [i] = n }, total = { [i] = n }, add = { [i] = n } }
function ns.Plan(inp)
    local mats = inp.mats
    local budget = max(0, inp.budget or 0)
    local N = #mats
    local res = { crafts = 0, waste = 0, newSlots = 0, picks = {}, have = {}, total = {}, add = {} }

    local slotsNowAll, maxStack, sumQty, supply = 0, 1, 0, math.huge
    for i, m in ipairs(mats) do
        m.qty = max(1, m.qty or 1)
        m.r = max(1, floor(m.ratio or 1))
        m.qr = m.qty * m.r                                  -- needed per craft, in "ore" units
        local have = m.bar.have * m.r + m.ore.have
        local avail = have + m.r * Sum(m.bar.counts) + Sum(m.ore.counts)
        supply = min(supply, floor(avail / m.qr))
        slotsNowAll = slotsNowAll + m.bar.slotsNow + m.ore.slotsNow
        maxStack = max(maxStack, m.bar.stack, m.ore.stack)
        sumQty = sumQty + m.qty
        res.picks[i] = { bar = {}, ore = {} }
        res.have[i], res.total[i], res.add[i] = have, have, 0
    end
    if N == 0 then return res end

    -- No more crafts than the supply or the slots allow: bounds the search.
    local nMax = min(supply, floor((slotsNowAll + budget) * maxStack / sumQty))
    if nMax <= 0 then
        -- nothing to take: crafts from what is already in the bags
        local c = math.huge
        for i, m in ipairs(mats) do c = min(c, floor(res.have[i] / m.qr)) end
        res.crafts = (c == math.huge) and 0 or c
        return res
    end

    local sides = {}
    for i, m in ipairs(mats) do
        local cap = max(0, nMax * m.qr + 2 * maxStack * m.r - res.have[i])
        sides[i] = BuildSide(m.bar, m.ore, cap, m.r)
    end

    local function need(i, n) return max(0, n * mats[i].qr - res.have[i]) end

    local function Feasible(n)
        local slots = 0
        for i = 1, N do
            local nd = need(i, n)
            if nd > 0 then
                local side=sides[i]
                -- As the bar total rises the minimum ore requirement falls.
                -- Walk the two lists once instead of testing every pair.
                local j,least=#side.ores,math.huge
                for _,b in ipairs(side.bars) do
                    while j>1 and b.n+side.ores[j-1].n>=nd do j=j-1 end
                    if b.n+side.ores[j].n>=nd then least=min(least,b.slots+side.ores[j].slots) end
                end
                slots=slots+least
                if slots > budget then return false end
            end
        end
        return slots <= budget
    end

    local lo, hi = 0, nMax
    while lo < hi do
        local mid = ceil((lo + hi) / 2)
        if Feasible(mid) then lo = mid else hi = mid - 1 end
    end
    local n = lo
    res.crafts = n

    -- What is already in the bags may cover more crafts than anything taken.
    local c = math.huge
    for i, m in ipairs(mats) do c = min(c, floor(res.have[i] / m.qr)) end
    if n <= c then
        res.crafts = max(n, c)
        return res
    end

    -- DP over the slot budget: the totals that leave the least over.
    local opts, needs = {}, {}
    for i = 1, N do
        local nd = need(i, n)
        needs[i] = nd
        local side,byS,m=sides[i],{},mats[i]
        side.best={}
        -- For a fixed bar count any larger ore total would use at least
        -- as many slots and leave more waste. Keep only the smallest match.
        local j=#side.lo
        for _,bar in ipairs(side.lb) do
            while j>1 and bar+side.lo[j-1]>=nd do j=j-1 end
            local ore=side.lo[j]
            local t=bar+ore
            if t>=nd then
                local slots=NewSlots(m.bar,bar/m.r)+NewSlots(m.ore,ore)
                local cur=side.best[t]
                if not cur or slots<=cur.slots then side.best[t]={slots=slots,sBar=bar,sOre=ore} end
            end
            if bar>=nd then break end
        end
        for t,e in pairs(side.best) do
            if e.slots<=budget then byS[e.slots]=min(byS[e.slots] or math.huge,t) end
        end
        local o = {}
        for s, t in pairs(byS) do o[#o + 1] = { slots = s, t = t } end
        opts[i] = o
    end
    local cur, from = { [0] = 0 }, {}
    for i = 1, N do
        local nxt, fr = {}, {}
        for s, w in pairs(cur) do
            for _, op in ipairs(opts[i]) do
                local s2 = s + op.slots
                if s2 <= budget then
                    local nw = w + (op.t - needs[i]) / mats[i].r      -- waste counted in the material's own units
                    local o = nxt[s2]
                    if not o or nw < o then nxt[s2] = nw; fr[s2] = { s, op.t } end
                end
            end
        end
        cur, from[i] = nxt, fr
    end
    local bestS, bestW
    for s, w in pairs(cur) do
        if not bestW or w < bestW or (w == bestW and s < bestS) then bestS, bestW = s, w end
    end
    if not bestS then return res end   -- cannot happen when Feasible(n)

    local s = bestS
    local waste = 0
    for i = N, 1, -1 do
        local step = from[i][s]
        local t = step[2]
        s = step[1]
        local e = sides[i].best[t]
        local m = mats[i]
        res.picks[i].bar = Reconstruct(sides[i].pb, sides[i].barCounts, e.sBar)
        res.picks[i].ore = Reconstruct(sides[i].po, m.ore.counts, e.sOre)
        res.add[i] = t
        res.total[i] = res.have[i] + t
        waste = waste + (res.total[i] - n * m.qr) / m.r
    end
    res.waste = waste
    res.newSlots = bestS
    return res
end

ns.NewSlots = NewSlots

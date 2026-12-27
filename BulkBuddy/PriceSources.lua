-- Optional auction price providers. All prices are copper per individual item.
local _, ns = ...

local function ReadPrice(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and ns.Plain(value) and type(value) == "number"
        and value > 0 and value < math.huge then
        return value
    end
end

-- Classic equipment can have random suffixes (e.g. "of the Eagle").
local function HasRandomSuffix(link)
    local itemString = link:match("|H(item:[^|]+)|h") or link
    local suffix = itemString:match("^item:%d+:[^:]*:[^:]*:[^:]*:[^:]*:[^:]*:([%-]?%d+)")
    return (tonumber(suffix) or 0) ~= 0
end

function ns.MailUnitPrice(itemID, link)
    if not itemID then return nil end

    local auctionator = _G.Auctionator
    local api = auctionator and auctionator.API and auctionator.API.v1
    local price
    if api then
        if link then
            -- Let Auctionator derive its database key from the complete link,
            -- as it does for item-specific pricing. Do not retry the base ID
            -- if the link lookup fails.
            price = ReadPrice(api.GetAuctionPriceByItemLink, "MailBuddy", link)
        else
            price = ReadPrice(api.GetAuctionPriceByItemID, "MailBuddy", itemID)
        end
        if price then return price, "Auctionator" end
    end

    -- Fall back per item, since one addon's database may only cover some items.
    local tsm = _G.TSM_API
    if tsm then
        local item = "i:" .. itemID
        if link then
            if type(tsm.ToItemString) ~= "function" then return nil end
            local ok, converted = pcall(tsm.ToItemString, link)
            if not ok or not ns.Plain(converted) or type(converted) ~= "string" or converted == "" then return nil end
            -- Do not knowingly substitute a base item for a random-suffix item.
            if HasRandomSuffix(link) and converted == item then return nil end
            item = converted
        end
        price = ReadPrice(tsm.GetCustomPriceValue, "dbminbuyout", item)
            or ReadPrice(tsm.GetCustomPriceValue, "dbmarket", item)
        if price then return price, "TradeSkillMaster" end
    end
end

function ns.MailStackValue(itemID, count, link)
    local price, source = ns.MailUnitPrice(itemID, link)
    if price and type(count) == "number" and count > 0 then
        return math.floor(price * count + 0.5), source
    end
end

-- A mailbox row groups only attachments with matching modifier identity.
-- Sum the actual values for every stack, caching identical links for this
-- snapshot only. If any stack is unknown, the row's total is unknown.
function ns.MailInventoryValue(item)
    if not item or not item.stacks or #item.stacks == 0 then return nil end
    local total, prices = 0, {}
    for _, stack in ipairs(item.stacks) do
        -- An uncached link might belong to a variant. Wait for the real link.
        if not stack.link then return nil end
        local price = prices[stack.link]
        if not price then
            price = ns.MailUnitPrice(item.id, stack.link)
            if not price then return nil end
            prices[stack.link] = price
        end
        total = total + price * stack.count
    end
    return math.floor(total + 0.5)
end

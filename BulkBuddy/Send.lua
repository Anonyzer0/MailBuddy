-- MailBuddy / Send.lua
-- Plan shipments without changing bags. Only the confirmed, immutable plan is
-- executed, one acknowledged mail at a time. Never retry an uncertain send.
local ADDON, ns = ...
local M = { status = "Select items or enter a gold amount." }
ns.Send = M
local floor, min, max = math.floor, math.min, math.max
local function plain(v) return ns.Plain(v) end
local function trim(s) return (s or ""):match("^%s*(.-)%s*$") end
local function call(f, ...)
    if type(f) ~= "function" then return false end
    return pcall(f, ...)
end
local function open() return MailFrame and MailFrame:IsShown() end
local function limit() return ATTACHMENTS_MAX_SEND or 12 end
local function validMoney(n) return type(n)=="number" and n>=0 and n==floor(n) and n<=2147483647 end

local function BagItem(bag, slot)
    local ok, info = call(C_Container and C_Container.GetContainerItemInfo, bag, slot)
    if not ok or not info or not plain(info.itemID) or not plain(info.stackCount)
        or type(info.itemID)~="number" or type(info.stackCount)~="number" or info.stackCount<1
        or not plain(info.isLocked) or info.isLocked then return end
    local bound = info.isBound
    if not plain(bound) and C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local got, value = call(function() return C_Item.IsBound(ItemLocation:CreateFromBagAndSlot(bag,slot)) end)
        if got then bound=value end
    end
    -- Fail closed for unknown binding. Don't include account-bound items in this general sender.
    if not plain(bound) or bound ~= false then return end
    local link=info.hyperlink
    if not plain(link) then
        local got, value=call(C_Container.GetContainerItemLink,bag,slot)
        if got then link=value end
    end
    local key=ns.MailVariantKey(link)
    if not key then return end
    local name=link:match("|h%[(.-)%]|h") or ns.ItemName(info.itemID)
    return {id=info.itemID,key=key,link=link,name=name,count=info.stackCount,
        bag=bag,slot=slot,icon=info.iconFileID or ns.ItemIcon(info.itemID)}
end

function M.Inventory()
    local grouped, out = {}, {}
    if not C_Container then return out end
    for _, bag in ipairs(ns.BagIds()) do
        for slot=1,(C_Container.GetContainerNumSlots(bag) or 0) do
            local item=BagItem(bag,slot)
            if item then
                local row=grouped[item.key]
                if not row then
                    row={key=item.key,id=item.id,link=item.link,name=item.name,icon=item.icon,count=0,stacks={}}
                    grouped[item.key]=row
                    out[#out+1]=row
                end
                row.count=row.count+item.count
                row.stacks[#row.stacks+1]=item
            end
        end
    end
    table.sort(out,function(a,b)
        if a.name:lower()~=b.name:lower() then return a.name:lower()<b.name:lower() end
        return a.key<b.key
    end)
    return out
end

-- A dragged bag stack is temporarily missing (or locked) until the cursor
-- is cleared. Compare snapshots to identify the exact restored bag slot.
function M.StackSlot(st) return tostring(st.bag)..":"..tostring(st.slot) end
function M.DroppedStack(before,after,id,link)
    local previous={}
    for _,item in ipairs(before) do
        for _,st in ipairs(item.stacks) do previous[M.StackSlot(st)]=st end
    end
    local key=ns.MailVariantKey(link)
    local found
    for _,item in ipairs(after) do
        for _,st in ipairs(item.stacks) do
            local old=previous[M.StackSlot(st)]
            if st.id==id and (not key or st.key==key) and (not old or old.key~=st.key or old.count~=st.count) then
                if found or (old and old.key==st.key and old.count<st.count) then return nil end
                found=st
            end
        end
    end
    return found
end

-- A partial stack must be materialized and verified in a real bag slot
-- before it is attached. Some clients expose a split cursor before the
-- underlying stack count has actually settled.
local function spareSlot(sourceBag)
    local function find(bag)
        for slot=1,(C_Container.GetContainerNumSlots(bag) or 0) do
            local ok,info=call(C_Container.GetContainerItemInfo,bag,slot)
            if ok and info==nil then return bag,slot end
        end
    end
    local bag,slot=find(sourceBag)
    if bag~=nil then return bag,slot end
    for _,other in ipairs(ns.BagIds()) do
        if other~=sourceBag then
            local ok,_,family=call(C_Container.GetContainerNumFreeSlots,other)
            if ok and family==0 then
                bag,slot=find(other)
                if bag~=nil then return bag,slot end
            end
        end
    end
end

local function livePrice()
    local ok,price=call(GetSendMailPrice)
    if ok and plain(price) and type(price)=="number" and price>=0 and price==floor(price) then return price end
end

function M.EstimatedRate()
    -- Never derive a per-slot rate from a draft that contains attachments.
    if GetSendMailItemLink and GetSendMailPrice then
        local empty=true
        for i=1,limit() do if GetSendMailItemLink(i) then empty=false; break end end
        if empty and (not GetSendMailMoney or GetSendMailMoney()==0)
            and (not GetSendMailCOD or GetSendMailCOD()==0) then
            local price=livePrice()
            if price and price>0 then
                if M.basePostage and M.basePostage~=price then M.postageQuotes=nil end
                M.basePostage=price
            end
        end
    end
    return M.basePostage or 30
end

local function postageKey(n,gold,cod)
    return n..":"..(gold>0 and "gold" or cod>0 and "cod" or "plain")
end

-- Cache actual quotes for the current client session, not across characters.
-- Before the first quote, use the standard fee per occupied slot.
function M.Postage(n,gold,cod)
    local rate=M.EstimatedRate()
    local key=postageKey(n,gold,cod)
    local quotes=M.postageQuotes or {}
    if quotes[key]~=nil then return quotes[key] end
    local plainKey=postageKey(n,0,0)
    if quotes[plainKey]~=nil then return quotes[plainKey] end
    return max(1,n)*rate
end

local function rememberPostage(n,gold,cod,price)
    M.postageQuotes=M.postageQuotes or {}
    M.postageQuotes[postageKey(n,gold,cod)]=price
end

-- Both the planner and click-to-select use exactly the same order:
-- valid explicitly dragged stacks first, then the smallest whole stacks.
local function orderedStacks(item,pinned,matchedPins)
    local stacks,pinTotal={},0
    pinned=pinned or {}; matchedPins=matchedPins or {}
    for _,st in ipairs(item.stacks) do
        stacks[#stacks+1]=st
        local slot=M.StackSlot(st)
        local pin=pinned[slot]
        if pin and pin.key==st.key and pin.count==st.count then
            matchedPins[slot]=true
            pinTotal=pinTotal+st.count
        end
    end
    table.sort(stacks,function(a,b)
        local ap,bp=matchedPins[M.StackSlot(a)],matchedPins[M.StackSlot(b)]
        if not not ap~=not not bp then return not not ap end
        if a.count~=b.count then return a.count<b.count end
        if a.bag~=b.bag then return a.bag<b.bag end
        return a.slot<b.slot
    end)
    return stacks,pinTotal
end

-- Advance to the next physical stack boundary; if a manually entered
-- quantity partially covers a stack, complete that stack before adding more.
function M.NextStackQuantity(item,quantity,pinned)
    local stacks,pinTotal=orderedStacks(item,pinned)
    local selected=max(0,min(item.count,floor(tonumber(quantity) or 0)))
    local total=0
    for _,st in ipairs(stacks) do
        total=total+st.count
        if total>selected and total>=pinTotal then return min(item.count,total) end
    end
    return selected
end

-- Returns a deterministic plan, including per-mail money, COD and postage.
-- COD is the TOTAL requested for the shipment, split by attachment count.
function M.Plan(items, selected, form, rate, pinned)
    local p={batches={},items={},units=0,attachments=0,postage=0,
        recipient=trim(form.recipient),subject=trim(form.subject),body=form.body or "",
        gold=form.mode=="gold" and form.money or 0,cod=form.mode=="cod" and form.money or 0}
    if not validMoney(p.gold) or not validMoney(p.cod) then return nil,"Invalid money amount." end
    if form.mode=="cod" and p.cod<=0 then return nil,"Enter a positive total COD charge." end
    local batch
    local seen, matchedPins={},{}
    pinned=pinned or {}
    for _, item in ipairs(items) do
        local qty=selected[item.key] or 0
        if qty>0 then
            if qty>item.count or qty~=floor(qty) then return nil,"Selected quantities changed. Scan again." end
            seen[item.key]=true
            p.items[#p.items+1]={key=item.key,id=item.id,icon=item.icon,link=item.link,name=item.name,count=qty}
            p.units=p.units+qty
            local stacks,pinTotal=orderedStacks(item,pinned,matchedPins)
            if pinTotal>qty then return nil,"Reduce or clear the specific stack selection first." end
            local remaining=qty
            for _, st in ipairs(stacks) do
                if remaining<=0 then break end
                if not batch or #batch.attachments>=limit() then
                    batch={attachments={},gold=0,cod=0}
                    p.batches[#p.batches+1]=batch
                end
                local n=min(remaining,st.count)
                batch.attachments[#batch.attachments+1]={bag=st.bag,slot=st.slot,id=st.id,key=st.key,
                    count=n,originalCount=st.count,name=st.name,link=st.link}
                p.attachments=p.attachments+1
                remaining=remaining-n
            end
            if remaining>0 then return nil,"Selected stacks are no longer available." end
        end
    end
    for key, qty in pairs(selected) do
        if qty>0 and not seen[key] then return nil,"A selected item is no longer available. Scan again." end
    end
    for slot in pairs(pinned) do if not matchedPins[slot] then return nil,"A selected stack moved or changed. Clear the selection and drag it again." end end
    -- Across item types, stage all whole stacks before any split so that
    -- a full bag can gain space before a partial attachment is attempted.
    if p.attachments>0 then
        local flat={}
        for _,b in ipairs(p.batches) do for _,a in ipairs(b.attachments) do flat[#flat+1]=a; a.order=#flat end end
        table.sort(flat,function(a,b)
            local aw,bw=a.count==a.originalCount,b.count==b.originalCount
            if aw~=bw then return aw end
            if a.originalCount~=b.originalCount then return a.originalCount<b.originalCount end
            return a.order<b.order
        end)
        p.batches={}; batch=nil
        for _,a in ipairs(flat) do
            a.order=nil
            if not batch or #batch.attachments>=limit() then
                batch={attachments={},gold=0,cod=0}; p.batches[#p.batches+1]=batch
            end
            batch.attachments[#batch.attachments+1]=a
        end
    end
    if p.cod>0 and p.attachments==0 then return nil,"COD requires at least one attachment." end
    if #p.batches==0 and (p.gold>0 or p.body:match("%S")) then
        p.batches[1]={attachments={},gold=0,cod=0}
    end
    if #p.batches>0 then
        p.batches[1].gold=p.gold
        if p.cod>0 and p.cod<#p.batches then return nil,"Total COD must be at least one copper per mail." end
        -- Allocate the exact total using cumulative proportional counts,
        -- reserving at least 1c per remaining COD mail.
        local charged, done=0,0
        for i,b in ipairs(p.batches) do
            local n=#b.attachments
            done=done+n
            if p.cod>0 then
                local target=floor(p.cod*done/p.attachments)
                b.cod=min(p.cod-charged-(#p.batches-i),max(1,target-charged))
                charged=charged+b.cod
            end
            b.subject=p.subject~="" and p.subject or (b.attachments[1] and b.attachments[1].name or (p.gold>0 and "Gold" or "Message"))
            b.postage=type(rate)=="function" and rate(n,b.gold,b.cod) or max(1,n)*(rate or 30)
            p.postage=p.postage+b.postage
        end
    end
    return p
end

local function isSelf(name)
    return ns.IsCurrentCharacter and ns.IsCurrentCharacter(name) or false
end

-- Blizzard's own mail completion source, with a direct roster fallback on
-- clients where autocomplete data cannot be read in addon execution.
local guildNames
function M.InvalidateGuild()
    guildNames=nil
end
local function GuildNames()
    if guildNames then return guildNames end
    local ok,n=call(GetNumGuildMembers)
    if not ok or not plain(n) or type(n)~="number" or not GetGuildRosterInfo then return {} end
    local names={byName={}}
    for i=1,n do
        local got,name=call(GetGuildRosterInfo,i)
        if got and plain(name) and type(name)=="string" then
            local good,value=call(Ambiguate,name,"mail")
            if good and plain(value) and type(value)=="string" then name=value end
            names[#names+1]=name
            names.byName[name:lower()]=name
        end
    end
    guildNames=names
    return names
end
local function NativeSuggestions(text,exact)
    if ns.db and ns.db.craftOnly then return {} end
    text=trim(text):lower()
    if text=="" then return {} end
    local scanGuild=not ns.db or ns.db.scanGuild~=false
    local names, seen={},{}
    local function add(name,priority)
        if not plain(name) or type(name)~="string" then return end
        local lower=name:lower()
        if lower:sub(1,#text)~=text or isSelf(name) then return end
        if ns.IsOwnAlt and ns.IsOwnAlt(name) then priority=max(priority,6) end
        local prior=seen[lower]
        if prior then prior.priority=max(prior.priority,priority); return end
        local r={name=name,priority=priority}; seen[lower]=r; names[#names+1]=r
    end
    local params=(SendMailNameEditBox and SendMailNameEditBox.autoCompleteParams) or (AUTOCOMPLETE_LIST and AUTOCOMPLETE_LIST.MAIL)
    local source=C_AutoComplete and C_AutoComplete.GetAutoCompleteResults
    if params and source then
        local include=params.include or params.includeFlags
        local exclude=params.exclude or params.excludeFlags or 0
        if include then
            local ok, results=call(source,text,20,#text,true,include,exclude)
            if ok and type(results)=="table" then
                for _,r in ipairs(results) do
                    local priority=plain(r.priority) and tonumber(r.priority) or 0
                    if scanGuild or priority~=3 then add(r.name,priority or 0) end
                end
            end
        end
    end
    if C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex then
        local ok,n=call(C_FriendList.GetNumFriends)
        if ok and plain(n) then for i=1,n do
            local got,r=call(C_FriendList.GetFriendInfoByIndex,i)
            if got and r then add(r.name,4) end
        end end
    end
    if scanGuild then
        local roster=GuildNames()
        if exact then
            if roster.byName then add(roster.byName[text],3) end
        else
            for _,name in ipairs(roster) do add(name,3) end
        end
    end
    -- Native autocomplete on Forever may expose guild membership but not
    -- account ownership. Add confirmed same-realm alts even if absent from it.
    if ns.OwnAltNames then
        for _,name in ipairs(ns.OwnAltNames(text)) do add(name,6) end
    end
    table.sort(names,function(a,b) if a.priority~=b.priority then return a.priority>b.priority end return a.name:lower()<b.name:lower() end)
    return names
end

-- Account-wide saved favorites, keyed by the complete recipient name
-- (including any realm suffix). Never infer a relationship from a favorite.
local function favoriteTable()
    if not ns.db then return {} end
    if type(ns.db.sendFavorites)~="table" then ns.db.sendFavorites={} end
    return ns.db.sendFavorites
end

function M.IsFavorite(name)
    return type(favoriteTable()[trim(name):lower()])=="string"
end

-- Remove the selected favorite, without resetting its category or shape.
-- A realm-qualified alias of that same recipient is also removed.
function M.RemoveFavorite(name)
    name=trim(name)
    if name=="" or not ns.db then return false end
    local favorites=favoriteTable()
    local key=ns.RecipientOptionIdentity and ns.RecipientOptionIdentity(name)
    local removed=false
    for raw,recipient in pairs(favorites) do
        if type(recipient)=="string" and (raw==name:lower() or (key and ns.RecipientOptionIdentity(recipient)==key)) then
            favorites[raw]=nil
            removed=true
        end
    end
    if removed then ns.Fire("SEND_RECIPIENTS") end
    return removed
end

function M.ToggleFavorite(name)
    name=trim(name)
    if name=="" or not ns.db or isSelf(name) then return false end
    local favorites=favoriteTable()
    local key=name:lower()
    if favorites[key] then favorites[key]=nil; return false end
    favorites[key]=name
    return true
end

-- Category and marker are independent of whether the recipient is favorited.
M.Categories={"Automatic","Alt","Friend","Guild","Tailor","Blacksmith","Enchanter","Engineer","Leatherworker","Alchemist","Important","Banker","Whisper","General"}
M.Shapes={"Star","Circle","Moon","Triangle","Square","Heart"}
function M.CategoryDisplay()
    local db=ns.db
    local mode=db and db.favoriteCategoryDisplay
    if mode=="Shown" or mode=="Icon" or mode=="Hidden" then return mode end
    return db and db.hideFavoriteCategoryText and "Hidden" or "Shown"
end
M.IconColors={"Alt","Friend","Guild","Tailor","Blacksmith","Enchanter","Engineer","Leatherworker","Alchemist","Important","Banker","Whisper"}
-- Shared colors for recipient controls and incoming mail senders.
M.RecipientColors={
    Guild={0.33,0.85,0.55},
    Friend={0.38,0.69,1.00},
    Alt={1.00,0.78,0.30},
    Whisper={1.00,0.50,0.85},
    Tailor={185/255,154/255,245/255},
    Blacksmith={193/255,140/255,107/255},
    Enchanter={78/255,221/255,220/255},
    Engineer={171/255,184/255,200/255},
    Leatherworker={1,148/255,82/255},
    Alchemist={189/255,230/255,106/255},
    Important={244/255,119/255,119/255},
    Banker={255/255,183/255,215/255},
    General={1,1,1},
}
local function validChoice(list,value,fallback)
    for _,v in ipairs(list) do if value==v then return v end end
    return fallback
end
local function optionIdentity(name)
    name=trim(name)
    if name=="" then return end
    if ns.RecipientOptionIdentity then
        local key,clean,realm=ns.RecipientOptionIdentity(name)
        if key then return key,clean,realm end
    end
    return name:lower(),name
end
local function optionTable()
    if not ns.db then return {} end
    if type(ns.db.recipientOptions)~="table" then ns.db.recipientOptions={} end
    return ns.db.recipientOptions
end
function M.GetRecipientOptions(name)
    local key=optionIdentity(name)
    local entry=key and optionTable()[key]
    local category=type(entry)=="table" and validChoice(M.Categories,entry.category)
    if not category then category=ns.IsManualAlt and ns.IsManualAlt(name) and "Alt" or "Automatic" end
    local shape=type(entry)=="table" and validChoice(M.Shapes,entry.shape,"Star") or "Star"
    local iconColor=type(entry)=="table" and validChoice(M.IconColors,entry.iconColor) or nil
    return category,shape,iconColor
end
function M.SaveRecipientOptions(name,category,shape,iconColor)
    local key,clean,realm=optionIdentity(name)
    if not key or not ns.db or isSelf(name) then return false end
    if not validChoice(M.Categories,category) or not validChoice(M.Shapes,shape) then return false end
    if iconColor~=nil and not validChoice(M.IconColors,iconColor) then return false end
    -- Selecting Automatic removes an old explicit manual-alt marking, but
    -- never unlearns ownership of a character recognized at login.
    if category=="Automatic" and ns.IsManualAlt and ns.IsManualAlt(name) and ns.ToggleManualAlt then
        ns.ToggleManualAlt(name)
    end
    local entries=optionTable()
    if category=="Automatic" and shape=="Star" and not iconColor then entries[key]=nil
    else entries[key]={name=clean,realm=realm,category=category,shape=shape,iconColor=iconColor} end
    ns.Fire("SEND_RECIPIENTS")
    return true
end
function M.CustomCategory(name)
    if isSelf(name) then return end
    local category=M.GetRecipientOptions(name)
    if category~="Automatic" then return category end
end
local function configuredName(entry)
    if type(entry)~="table" or type(entry.name)~="string" then return end
    if not entry.realm then return entry.name end
    local _,_,realm=optionIdentity(entry.name)
    if realm and realm:lower():gsub("%s","")==entry.realm:lower():gsub("%s","") then return entry.name end
    return entry.name.."-"..entry.realm:gsub("%s","")
end

local function exactPriority(name)
    if ns.IsOwnAlt and ns.IsOwnAlt(name) then return 6 end
    for _,r in ipairs(NativeSuggestions(name,true)) do
        if r.name:lower()==name:lower() then return r.priority end
    end
    return 0
end

-- Keep a deduplicated session-only list of recent player whisper contacts.
-- Every contact expires independently 15 minutes after their latest whisper.
local WHISPER_TTL=900
M.whispers={}
M.whisperOrder=0
function M.RememberWhisper(name)
    if not plain(name) or type(name)~="string" then return end
    if Ambiguate then
        local ok,value=call(Ambiguate,name,"mail")
        if ok and plain(value) and type(value)=="string" then name=value end
    end
    name=trim(name)
    if name=="" then return end
    local key=name:lower()
    M.whisperOrder=M.whisperOrder+1
    local entry={name=name,order=M.whisperOrder}
    M.whispers[key]=entry
    C_Timer.After(WHISPER_TTL,function()
        if M.whispers[key]==entry then
            M.whispers[key]=nil
            ns.Fire("SEND_RECIPIENTS")
        end
    end)
    ns.Fire("SEND_RECIPIENTS")
end

-- Favorites appear first, with live relationship data from the current character.
function M.Suggestions(text)
    text=trim(text):lower()
    local normal=NativeSuggestions(text)
    local names,seen={},{}
    for _,r in ipairs(normal) do seen[r.name:lower()]=r end
    for key,name in pairs(favoriteTable()) do
        if type(key)=="string" and type(name)=="string" and key:sub(1,#text)==text and not isSelf(name) then
            local r=seen[key] or {name=name,priority=exactPriority(name)}
            r.favorite=true
            seen[key]=r
            names[#names+1]=r
        end
    end
    table.sort(names,function(a,b) return a.name:lower()<b.name:lower() end)
    for _,r in ipairs(normal) do
        if not r.favorite then names[#names+1]=r end
    end
    if text~="" then
        local configured={}
        for _,entry in pairs(optionTable()) do
            local name=configuredName(entry)
            if name and not isSelf(name) then
                local lower=name:lower()
                if lower:sub(1,#text)==text and not seen[lower] then
                    local r={name=name,priority=exactPriority(name)}
                    configured[#configured+1]=r
                    seen[lower]=r
                end
            end
        end
        table.sort(configured,function(a,b) return a.name:lower()<b.name:lower() end)
        for _,r in ipairs(configured) do names[#names+1]=r end
    end
    local contacts={}
    for key,entry in pairs(M.whispers) do
        if key:sub(1,#text)==text and not isSelf(entry.name) then contacts[#contacts+1]=entry end
    end
    -- Insert oldest first so the final order is newest first, above saved
    -- favorites; preserve each contact's actual relationship and favorite flag.
    table.sort(contacts,function(a,b) return a.order<b.order end)
    for _,entry in ipairs(contacts) do
        local recent,key=entry.name,entry.name:lower()
        local r
        for i,candidate in ipairs(names) do
            if candidate.name:lower()==key then r=table.remove(names,i); break end
        end
        r=r or {name=recent,priority=exactPriority(recent),favorite=M.IsFavorite(recent)}
        r.whisper=true
        table.insert(names,1,r)
    end
    return names
end

-- Use Blizzard's relationship priorities rather than guessing from the name.
-- Characters on the same account take precedence over friends and guildmates.
function M.RecipientKind(priority)
    if priority==5 or priority==6 then return "Alt" end
    if priority==4 then return "Friend" end
    if priority==3 then return "Guild" end
end

function M.SuggestionKind(r)
    local custom=M.CustomCategory(r.name)
    if custom then return custom end
    if ns.IsOwnAlt and ns.IsOwnAlt(r.name) then return "Alt" end
    return M.RecipientKind(r.priority) or (r.whisper and "Whisper") or nil
end

function M.ExactRecipientKind(name, results)
    local custom=M.CustomCategory(name)
    if custom then return custom end
    return M.AutomaticRecipientKind(name,results)
end

function M.AutomaticRecipientKind(name, results)
    if ns.IsOwnAlt and ns.IsOwnAlt(name) then return "Alt" end
    name=trim(name):lower()
    if not results then
        local kind=M.RecipientKind(exactPriority(name))
        return kind or (M.whispers[name] and "Whisper") or nil
    end
    for _,r in ipairs(results) do
        if r.name:lower()==name then return M.RecipientKind(r.priority) or (r.whisper and "Whisper") or nil end
    end
end

function M.Active() return M.run~=nil end
function M.Busy() return M.run~=nil or M.unresolved end
local function status(s)
    M.status=s
    ns.Fire("SEND_STATE")
end
local function cursorEmpty()
    if GetCursorInfo then return GetCursorInfo()==nil end
    return CursorHasItem and not CursorHasItem()
end
local function cursorMatches(a)
    if not GetCursorInfo then return not cursorEmpty() end
    local kind,id,link=GetCursorInfo()
    if kind~="item" then return false end
    if plain(id) and type(id)=="number" and id~=a.id then return false end
    local key=ns.MailVariantKey(link)
    return not key or key==a.key
end
local function attached(i)
    local ok,name,id,_,count=call(GetSendMailItem,i)
    if not ok then return nil end
    local got,link=call(GetSendMailItemLink,i)
    if not got then return nil end
    local key=ns.MailVariantKey(link)
    if name or link then return {id=id,key=key,count=count} end
end
local function emptyDraft()
    if not GetSendMailItem or not GetSendMailItemLink or not GetSendMailMoney or not GetSendMailCOD then return false end
    for i=1,limit() do if attached(i) or GetSendMailItemLink(i) then return false end end
    return GetSendMailMoney()==0 and GetSendMailCOD()==0
end
local function nativeTextEmpty()
    for _,box in ipairs({SendMailNameEditBox or false,SendMailSubjectEditBox or false,SendMailBodyEditBox or false}) do
        if box and box.GetText and trim(box:GetText())~="" then return false end
    end
    return true
end
local function nativeFields()
    return {SendMailNameEditBox or false,SendMailSubjectEditBox or false,SendMailBodyEditBox or false}
end
local function writeNativeText(run,batch)
    local values={run.plan.recipient,batch.subject,run.plan.body}
    run.nativeValues=values
    for i,box in ipairs(nativeFields()) do
        if box and box.SetText then
            local ok=call(box.SetText,box,values[i])
            if not ok then return false end
        end
    end
    return true
end
local function nativeMatches(run)
    if not run.nativeValues then return true end
    for i,box in ipairs(nativeFields()) do
        if box and box.GetText and box:GetText()~=run.nativeValues[i] then return false end
    end
    return true
end
-- A client may reset its own subject to the first item's name while
-- staging. Accept only blank/expected fields or this known automatic
-- subject; never overwrite a different recipient or message.
local function nativeFieldsOwned(run,batch)
    if not run.nativeValues then return nativeTextEmpty() end
    local first=batch.attachments[1]
    for i,box in ipairs(nativeFields()) do
        if box and box.GetText then
            local value=box:GetText()
            if value~="" and value~=run.nativeValues[i] then
                if i~=2 or not first or (value~=first.name and value~=first.name.." ("..first.count..")") then return false end
            end
        end
    end
    return true
end
local function clearOwnedNative(run,batch)
    if not run.nativeValues then return end
    local owned=batch and nativeFieldsOwned(run,batch)
    for i,box in ipairs(nativeFields()) do
        if box and box.GetText and box.SetText and (box:GetText()==run.nativeValues[i] or owned) then
            call(box.SetText,box,"")
        end
    end
    run.nativeValues=nil
end

local function validAPI()
    return type(SendMail)=="function" and type(ClickSendMailItemButton)=="function"
        and type(SetSendMailMoney)=="function" and type(SetSendMailCOD)=="function"
        and type(GetSendMailPrice)=="function" and type(ClearSendMail)=="function" and type(SetSendMailShowing)=="function"
        and C_Container and C_Container.PickupContainerItem and C_Container.SplitContainerItem
end
local function availableMoney()
    local ok,n=call(GetMoney)
    if ok and plain(n) and type(n)=="number" then return n end
end

-- Forever exposes the server COD feature flag. Older clients without the
-- query keep their existing behavior; an explicit false/error is disabled.
function M.CODAvailable()
    if C_Mail and type(C_Mail.IsCODEnabled)=="function" then
        local ok,enabled=call(C_Mail.IsCODEnabled)
        return ok and plain(enabled) and enabled==true
    end
    return true
end

function M.Validate(p)
    if not p or #p.batches==0 then return false,"Select items, gold or a message first." end
    if not open() then return false,"Open a mailbox first." end
    if not validAPI() then return false,"Sending API unavailable on this client." end
    if ns.S.run or M.Busy() or (ns.MailReview and ns.MailReview.Busy()) then return false,"Another mailbox operation is active." end
    if p.recipient=="" then return false,"Enter the recipient." end
    if isSelf(p.recipient) then return false,"You cannot send mail to yourself." end
    if not ns.IsCurrentCharacter and UnitName then
        local me=UnitName("player")
        if plain(me) and p.recipient:lower()==me:lower() then return false,"You cannot send mail to yourself." end
    end
    if p.cod>0 and not M.CODAvailable() then return false,"COD is unavailable on this client." end
    if MAX_COD_AMOUNT and p.cod>0 then
        for _, b in ipairs(p.batches) do if b.cod>MAX_COD_AMOUNT*10000 then return false,"COD exceeds the per-mail limit." end end
    end
    local money=availableMoney()
    if not money or money<p.gold+p.postage then return false,"Not enough gold for the shipment and postage." end
    if not cursorEmpty() then return false,"Empty your cursor before sending." end
    if not emptyDraft() or not nativeTextEmpty() then return false,"Blizzard's Send tab has a draft. Clear or send it first." end
    return true
end

local function schedule(run, delay, fn)
    C_Timer.After(delay,function() if M.run==run then fn(run) end end)
end
function M.Release()
    if not M.Active() and not M.unresolved and M.ownsShowing then
        M.ownsShowing=nil
        if not (SendMailFrame and SendMailFrame:IsShown()) then call(SetSendMailShowing,false) end
    end
end
local function ownedDraft(run)
    local b=run.plan.batches[run.sent+1]
    if not b then return false end
    for i=1,limit() do
        local got=attached(i)
        local a=b.attachments[i]
        if got and (not a or got.key~=a.key or (got.count~=a.count and not (run.clickedSlots and run.clickedSlots[i]
            and type(got.count)=="number" and got.count>0 and got.count<=a.originalCount))) then return false end
    end
    local money,cod=GetSendMailMoney(),GetSendMailCOD()
    return (money==0 or money==b.gold) and (cod==0 or cod==b.cod) and nativeFieldsOwned(run,b)
end
local function finish(run, message, uncertain, clear)
    if M.run~=run then return end
    M.run=nil
    M.unresolved=uncertain and true or nil
    M.unsentRecovery=nil
    if run.cursorOwned and cursorMatches(run.cursorOwned) then call(ClearCursor) end
    run.cursorOwned=nil
    -- Only clear our own known unsent draft; never clear an uncertain in-flight mail.
    if clear and run.ownsDraft and open() then
        if ownedDraft(run) then
            -- Clear only our verified unsent draft. ClearSendMail returns
            -- attachments to bags rather than sending or destroying them.
            local cleared=call(ClearSendMail)
            call(SetSendMailMoney,0)
            call(SetSendMailCOD,0)
            local b=run.plan.batches[run.sent+1]
            if nativeFieldsOwned(run,b) then
                for _,box in ipairs(nativeFields()) do if box and box.SetText then call(box.SetText,box,"") end end
            end
            run.nativeValues=nil
            if not cleared or not emptyDraft() then M.unresolved=true; M.unsentRecovery=true; message=message.." Clear Blizzard's unsent draft to retry." end
        else
            message=message.." Review Blizzard's send draft."
            M.unresolved=true
            if not uncertain then M.unsentRecovery=true end
        end
    end
    if not M.unresolved then M.Release() end
    M.last={sent=run.sent,total=#run.plan.batches,postage=run.postage}
    status(message)
    ns.Fire("SEND_DONE",M.last)
end
local function fail(run, msg)
    finish(run,msg,false,true)
end
local function validateSlots(batch)
    for _,a in ipairs(batch.attachments) do
        local item=BagItem(a.bag,a.slot)
        if not item or item.key~=a.key or item.count~=a.originalCount then
            return false,"Bags changed before sending "..a.name..". No further mails sent."
        end
    end
    return true
end
local function verifyDraft(batch)
    for i=1,limit() do
        local a=batch.attachments[i]
        local actual=attached(i)
        if a then
            if not actual or actual.key~=a.key or actual.count~=a.count then return false end
        elseif actual then return false end
    end
    return true
end

local prepare, dispatch
dispatch=function(run)
    if M.run~=run then return end
    if not open() then return finish(run,"Mailbox closed.",false,false) end
    if run.stop then return finish(run,"Stopped.",false,true) end
    local b=run.plan.batches[run.sent+1]
    if run.locked then
        run.lockWait=(run.lockWait or 0)+1
        if run.lockWait>450 then return fail(run,"Blizzard item confirmation timed out. No mail sent.") end
        run.phase="confirming"
        status("Waiting for Blizzard's item confirmation...")
        schedule(run,0.2,dispatch)
        return
    end
    if b.cod>0 and not M.CODAvailable() then return fail(run,"COD is unavailable. No further mail sent.") end
    if not verifyDraft(b) or GetSendMailMoney()~=b.gold or GetSendMailCOD()~=b.cod or not cursorEmpty() then
        return fail(run,"Outgoing attachments or money changed. Stopped.")
    end
    if not nativeMatches(run) then return fail(run,"Native recipient, subject or message changed. Stopped.") end
    local raw=livePrice()
    local money=availableMoney()
    local actual=raw
    local base=M.basePostage or 30
    b.initialPostage=b.initialPostage or b.postage
    -- Accept modest real-world fee differences (base charge, additional money
    -- attachment, rounding), not a wildly different debit or an unknown value.
    local ceiling=max(b.initialPostage+2*base,b.initialPostage*2)
    -- If the API quotes the entire debit instead of postage alone, recognize
    -- it by comparing the before/after gold quotes. For ambiguous small
    -- charges, retain the larger live quote rather than undercount a fee.
    if raw and run.itemPostage and b.gold>0 and (raw>ceiling or M.priceIncludesGold) then
        local fee=raw-b.gold
        if fee>=run.itemPostage and fee<=run.itemPostage+2*base then
            actual=fee
            if raw>ceiling then M.priceIncludesGold=true end
        end
    end
    if not actual then return fail(run,"Could not read the live postage. No mail sent.") end
    if actual>ceiling then
        return fail(run,("Unexpected postage: %dc (planned %dc). No further mail sent."):format(actual,b.postage))
    end
    if not money or money<b.gold+actual then return fail(run,"Not enough gold for this mail.") end
    if run.itemPostage<=ceiling then rememberPostage(#b.attachments,0,0,run.itemPostage) end
    rememberPostage(#b.attachments,b.gold,b.cod,actual)
    run.plan.postage=run.plan.postage-b.postage+actual
    b.postage=actual
    run.currentPostage=actual
    run.phase="waiting"
    status(("Sending mail %d / %d..."):format(run.sent+1,#run.plan.batches))
    local ok,result=call(SendMail,run.plan.recipient,b.subject,run.plan.body)
    if M.run~=run or run.phase~="waiting" then return end
    if not ok or result==false then
        -- A restricted client may require a hardware event. Leave the verified
        -- draft staged and allow the user to click Send next; do not retry automatically.
        run.phase="ready"
        status("Click Send next to send the prepared mail.")
        return
    end
    local index=run.sent
    schedule(run,90,function(r)
        if r.phase=="waiting" and r.sent==index then
            finish(r,"No send confirmation. Check Blizzard's mailbox before trying again.",true,false)
        end
    end)
end
prepare=function(run)
    if not open() then return finish(run,"Mailbox closed.",false,false) end
    if run.stop then return finish(run,"Stopped.",false,false) end
    local b=run.plan.batches[run.sent+1]
    if not b then return finish(run,("Done: %d / %d mails sent."):format(run.sent,#run.plan.batches),false,false) end
    if not emptyDraft() or not nativeTextEmpty() or not cursorEmpty() then return finish(run,"Outgoing draft or cursor is not empty. Stopped.",false,false) end
    local ok,msg=validateSlots(b)
    if not ok then return finish(run,msg,false,false) end
    run.ownsDraft=true
    run.clickedSlots={}
    run.phase="staging"
    if not writeNativeText(run,b) or not nativeMatches(run) then
        return fail(run,"Could not fill the native mail fields. No mail sent.")
    end
    status(("Preparing mail %d / %d..."):format(run.sent+1,#run.plan.batches))
    local i=1
    local function commit()
        if not open() then return finish(run,"Mailbox closed.",false,false) end
        if run.stop then return finish(run,"Stopped.",false,true) end
        if b.cod>0 and not M.CODAvailable() then return fail(run,"COD is unavailable. No further mail sent.") end
        if not verifyDraft(b) then return fail(run,"Attachment check failed. No mail sent.") end
        run.itemPostage=livePrice()
        if not run.itemPostage then return fail(run,"Could not read the item postage. No mail sent.") end
        local g,c
        if b.cod>0 then
            g=call(SetSendMailMoney,0); c=call(SetSendMailCOD,b.cod)
        else
            c=call(SetSendMailCOD,0); g=call(SetSendMailMoney,b.gold)
        end
        if not g or not c or GetSendMailMoney()~=b.gold or GetSendMailCOD()~=b.cod then return fail(run,"Could not set gold or COD. No mail sent.") end
        if not nativeFieldsOwned(run,b) or not writeNativeText(run,b) or not nativeMatches(run) then
            return fail(run,"Could not fill the native mail fields. No mail sent.")
        end
        return dispatch(run)
    end
    local function stage()
        if M.run~=run then return end
        if not open() then return finish(run,"Mailbox closed.",false,false) end
        if run.stop then return finish(run,"Stopped.",false,true) end
        local a=b.attachments[i]
        if not a then
            -- Let native mail events settle for a frame before final verification
            -- and dispatch, rather than imposing a fixed delay on each stack.
            return schedule(run,0,commit)
        end
        local item=BagItem(a.bag,a.slot)
        if not item or item.key~=a.key or item.count~=a.originalCount or not cursorEmpty() or attached(i) then
            return fail(run,"Bag or cursor changed during preparation. Stopped.")
        end
        local function alive()
            if M.run~=run then return false end
            if not open() then finish(run,"Mailbox closed.",false,false); return false end
            if run.stop then finish(run,"Stopped.",false,true); return false end
            return true
        end
        local function attachWhole(bag,slot)
            if not alive() then return end
            local st=BagItem(bag,slot)
            if not st or st.key~=a.key or st.count~=a.count or not cursorEmpty() or attached(i) then
                return fail(run,"Verified stack changed before attaching "..a.name..".")
            end
            local picked=call(C_Container.PickupContainerItem,bag,slot)
            if not picked or not cursorMatches(a) then return fail(run,"Could not pick up "..a.name..".") end
            run.cursorOwned=a
            -- Whole physical stacks have already been checked in the bags.
            -- Use the fast path only if their cursor and target slot are ready.
            -- Do not advance to another stack until the exact attachment is
            -- visible and the cursor is empty; a lagging client falls back to
            -- polling, without clicking the same attachment a second time.
            if not cursorMatches(a) or attached(i) then return fail(run,"Cursor or mail slot changed before attaching "..a.name..".") end
            run.clickedSlots[i]=true
            local clicked=call(ClickSendMailItemButton,i)
            if M.run~=run then return end
            if not clicked then return fail(run,"Could not attach "..a.name..".") end
            local tries=0
            local function check()
                if not alive() then return end
                local got=attached(i)
                if got and got.key==a.key and got.count==a.count and cursorEmpty() then
                    run.cursorOwned=nil
                    i=i+1
                    return stage()
                end
                tries=tries+1
                if tries>=40 and not run.locked then
                    local detail=got and type(got.count)=="number" and (" (expected "..a.count..", got "..got.count..")") or ""
                    return fail(run,"Could not verify "..a.name..detail..". No mail sent.")
                end
                if tries>=750 then return fail(run,"Attachment confirmation timed out. No mail sent.") end
                schedule(run,tries==1 and 0.04 or 0.12,check)
            end
            return check()
        end
        if a.count==item.count then return attachWhole(a.bag,a.slot) end
        -- Do not attach directly from a split cursor: first place the split
        -- into an empty compatible bag slot, then confirm both quantities.
        local bag,slot=spareSlot(a.bag)
        if bag==nil then return fail(run,"Free one bag slot to split "..a.name..", or select a whole stack.") end
        local picked=call(C_Container.SplitContainerItem,a.bag,a.slot,a.count)
        if not picked or not cursorMatches(a) then return fail(run,"Could not split "..a.name..".") end
        run.cursorOwned=a
        schedule(run,0.2,function()
            if not alive() then return end
            local ok,info=call(C_Container.GetContainerItemInfo,bag,slot)
            if not ok or info~=nil or not cursorMatches(a) then return fail(run,"Split destination or cursor changed. No mail sent.") end
            local placed=call(C_Container.PickupContainerItem,bag,slot)
            if not placed then return fail(run,"Could not place split stack in bags. No mail sent.") end
            local attempts=0
            local function verifySplit()
                if not alive() then return end
                local part,remaining=BagItem(bag,slot),BagItem(a.bag,a.slot)
                if cursorEmpty() and part and remaining and part.key==a.key and part.count==a.count
                    and remaining.key==a.key and remaining.count==a.originalCount-a.count then
                    run.cursorOwned=nil
                    return attachWhole(bag,slot)
                end
                attempts=attempts+1
                if attempts>=40 then return fail(run,"Split stack was not verified. No mail sent; check your bags.") end
                schedule(run,0.12,verifySplit)
            end
            schedule(run,0.12,verifySplit)
        end)
    end
    stage()
end

function M.Start(p)
    if ns.db and ns.db.craftOnly then return end
    local ok,msg=M.Validate(p)
    if not ok then status(msg); return false end
    local run={plan=p,sent=0,postage=0,phase="starting"}
    M.run=run
    M.last=nil
    ns.Fire("SEND_STARTED",p)
    local shown=call(SetSendMailShowing,true)
    if not shown then finish(run,"Could not open the send interface.",false,false); return false end
    M.ownsShowing=true
    prepare(run)
    return true
end
function M.Next()
    if M.run and M.run.phase=="ready" then dispatch(M.run) end
end
function M.Stop()
    local r=M.run
    if not r then return end
    r.stop=true
    if r.phase=="waiting" then
        status("Stopping after the current mail is confirmed...")
    else
        finish(r,"Stopped. Unsent items remain in your bags.",false,true)
    end
end

local function event(event,addon,func)
    if event=="GUILD_ROSTER_UPDATE" or event=="PLAYER_GUILD_UPDATE" then
        M.InvalidateGuild()
        return
    end
    if ns.db and ns.db.craftOnly then return end
    if event=="CHAT_MSG_WHISPER" or event=="CHAT_MSG_WHISPER_INFORM" then
        M.RememberWhisper(func) -- chat event argument 2: sender / target
        return
    end
    local r=M.run
    if not r then
        if M.unsentRecovery and (event=="MAIL_SEND_INFO_UPDATE" or event=="BAG_UPDATE_DELAYED") and open()
            and emptyDraft() and nativeTextEmpty() and cursorEmpty() then
            M.unresolved=nil; M.unsentRecovery=nil; M.Release()
            status("Unsent draft cleared. Select Send mails to retry remaining items.")
            ns.Fire("SEND_DONE",M.last)
        end
        return
    end
    if event=="MAIL_LOCK_SEND_ITEMS" then r.locked=true
    elseif event=="MAIL_UNLOCK_SEND_ITEMS" then r.locked=false; r.lockWait=0
    elseif event=="ADDON_ACTION_BLOCKED" and r.phase=="waiting" and addon==ADDON
        and plain(func) and type(func)=="string" and func:find("SendMail",1,true) then
        r.phase="ready"
        status("Click Send next to send the prepared mail.")
    elseif event=="MAIL_SEND_SUCCESS" and r.phase=="waiting" then
        local b=r.plan.batches[r.sent+1]
        r.sent=r.sent+1
        r.postage=r.postage+(r.currentPostage or 0)
        if ns.RecordMailGold then
            local own=(ns.IsOwnAlt and ns.IsOwnAlt(r.plan.recipient)) or (ns.IsCurrentCharacter and ns.IsCurrentCharacter(r.plan.recipient))
            ns.RecordMailGold(0,(r.currentPostage or 0)+(own and 0 or (b.gold or 0)))
        end
        r.ownsDraft=false
        clearOwnedNative(r,b)
        r.locked=false; r.lockWait=0
        r.phase="between"
        status(("%d / %d mails sent"):format(r.sent,#r.plan.batches))
        ns.Fire("SEND_BATCH",b,r.sent,#r.plan.batches)
        if r.stop or r.sent==#r.plan.batches then
            return finish(r,("Sent %d / %d mails."):format(r.sent,#r.plan.batches),false,false)
        end
        -- Wait for two clean observations, not just a fixed delay. Native
        -- send slots and edit boxes can clear asynchronously after success.
        local attempts,clean=0,0
        local function nextBatch()
            if M.run~=r then return end
            if not open() or r.stop then return prepare(r) end
            if emptyDraft() and nativeTextEmpty() and cursorEmpty() and not r.locked then clean=clean+1 else clean=0 end
            if clean>=2 then return prepare(r) end
            attempts=attempts+1
            if attempts>=40 then return finish(r,"Previous mail sent; Blizzard's draft did not clear. Check the send tab.",false,false) end
            schedule(r,0.2,nextBatch)
        end
        schedule(r,0.4,nextBatch)
    elseif event=="MAIL_FAILED" and (r.phase=="waiting" or r.phase=="staging") then
        fail(r,"Mail failed. Stopped; check recipient, restrictions and bags.")
    end
end
M.HandleEvent=event
local events=CreateFrame("Frame")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_GUILD_UPDATE")
events:RegisterEvent("MAIL_SEND_SUCCESS")
events:RegisterEvent("MAIL_FAILED")
pcall(events.RegisterEvent,events,"MAIL_SEND_INFO_UPDATE")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
-- These events exist on the current Forever mail frame; use pcall for older
-- clients listed in the TOC, where a particular event may not exist.
pcall(events.RegisterEvent,events,"MAIL_LOCK_SEND_ITEMS")
pcall(events.RegisterEvent,events,"MAIL_UNLOCK_SEND_ITEMS")
pcall(events.RegisterEvent,events,"ADDON_ACTION_BLOCKED")
events:SetScript("OnEvent",function(_,e,...) event(e,...) end)
ns.On("MAIL_CLOSED",function()
    if M.run then finish(M.run,"Mailbox closed. Check any in-flight mail before retrying.",false,false) end
    M.unresolved=nil; M.unsentRecovery=nil; M.ownsShowing=nil
end)
ns.On("MAIL_SHOW",function()
    M.unresolved=nil; M.unsentRecovery=nil; M.ownsShowing=nil; M.last=nil; M.status="Select items or enter a gold amount."
end)

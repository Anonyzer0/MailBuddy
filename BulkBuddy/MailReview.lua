-- Mail-review snapshots are session-only. Inbox indices are never treated
-- as stable identities; destructive actions recheck the full visible message.
local ADDON,ns=...
local R={}
ns.MailReview=R
local function plain(v) return ns.Plain(v) end
local function open() return MailFrame and MailFrame:IsShown() end
local function call(f,...)
    if type(f)~="function" then return false end
    return pcall(f,...)
end
local function num() return GetInboxNumItems() or 0 end
local function safeFlag(v)
    return v==nil or (plain(v) and (v==false or v==0))
end
local function header(i)
    local ok,_,_,sender,subject,money,cod,days,hasItem,read,returned,created,reply,gm=call(GetInboxHeaderInfo,i)
    if not ok or not plain(sender) or type(sender)~="string" or not plain(subject) or type(subject)~="string" then return end
    if not plain(money) or type(money)~="number" or money<0 then return end
    if cod~=nil and (not plain(cod) or type(cod)~="number") then return end
    if hasItem~=nil and not plain(hasItem) then return end
    if returned~=nil and not plain(returned) then return end
    if gm~=nil and not plain(gm) then return end
    return {index=i,sender=sender,subject=subject,money=money,cod=cod or 0,
        hasItem=not safeFlag(hasItem),read=plain(read) and not safeFlag(read) or false,
        returned=not safeFlag(returned),gm=not safeFlag(gm),reply=plain(reply) and not safeFlag(reply) or false,days=plain(days) and days or nil}
end
local function slotCount(i)
    local n=0
    for slot=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
        local ok,name,id,texture,count=call(GetInboxItem,i,slot)
        local got,link=call(GetInboxItemLink,i,slot)
        if not ok or not got then return end
        for _,value in pairs({name,id,texture,count,link}) do
            if not plain(value) then return end
        end
        if (type(name)=="string" and name~="") or (type(id)=="number" and id>0)
            or (type(link)=="string" and link~="") or (type(count)=="number" and count>0) then n=n+1 end
    end
    return n
end
local function empty(h)
    return h and not h.hasItem and h.money==0 and h.cod==0 and slotCount(h.index)==0
end
local function sameHeader(a,b)
    return a and b and a.sender==b.sender and a.subject==b.subject
        and a.returned==b.returned and a.gm==b.gm
end
local function read(h,allowSpecial)
    local ok,body,_,_,_,invoice,consortium=call(GetInboxText,h.index)
    local readable=ok and plain(body) and type(body)=="string"
    local isInvoice=not safeFlag(invoice)
    local isConsortium=not safeFlag(consortium)
    if not allowSpecial and (not readable or isInvoice or isConsortium) then return end
    local now=header(h.index)
    if not sameHeader(h,now) then return end
    now.body=readable and body or ""
    now.invoice=isInvoice
    now.consortium=isConsortium
    now.protected=not readable or isInvoice or isConsortium
    now.bodyUnavailable=not readable and (not ok or body~=nil)
    return now
end
local rememberNotice,acknowledge
local function sameMessage(a,b)
    return sameHeader(a,b) and a.body==b.body
end
-- Before a confirmed final withdrawal, read only that selected message.
-- Do not mark unrelated inbox mail read or treat invoices as text messages.
function R.Capture(index,items,money)
    if ns.db and ns.db.craftOnly then return end
    local h=header(index)
    if not h or h.gm or h.cod~=0 or h.money~=money then return end
    if slotCount(index)~=items then return end
    local record=read(h)
    if record and record.body:match("%S") then
        record.noticeWasUnread=not h.read
        if rememberNotice then rememberNotice(record) end
        return record
    end
end
function R.Note(run,record)
    run.review=run.review or {}
    run.review[#run.review+1]=record
end
local function matches(record)
    local out={}
    if not open() then return out end
    for i=1,num() do
        local h=header(i)
        if sameHeader(record,h) and empty(h) then
            local message=read(h)
            if sameMessage(record,message) and empty(message) then out[#out+1]=message end
        end
    end
    return out
end
local function resolve(record)
    local h=header(record.index)
    if sameHeader(record,h) and empty(h) then
        local message=read(h)
        if sameMessage(record,message) and empty(message) then return message end
    end
    -- A shifted index can be recovered only if the matching empty message
    -- is unique. Exact duplicates without a reliable index stay in the inbox.
    local all=matches(record)
    if #all==1 then return all[1] end
end
function R.Headers(textOnly)
    local rows={}
    if not open() then return rows end
    for i=1,num() do
        local h=header(i)
        if h and (not textOnly or (not h.hasItem and h.money==0 and h.cod==0)) then rows[#rows+1]=h end
    end
    return rows
end
function R.TextCount() return #R.Headers(true) end
-- GetInboxText marks native mail read. Track messages inspected for the
-- badge separately, until they are actually opened by the player. Keep only
-- headers and a body checksum (not the message itself) in SavedVariables.
local fallbackNotices={}
local scanning,noticeCount=false,0
local noticeRows,checkedRows={},{}
local function clock()
    return (GetServerTime and GetServerTime()) or (time and time()) or 0
end
local function notices()
    if not ns.db then return fallbackNotices end
    ns.db.mailNotices=ns.db.mailNotices or {}
    local char=ns.CharKey and ns.CharKey() or "default"
    ns.db.mailNotices[char]=ns.db.mailNotices[char] or {}
    return ns.db.mailNotices[char]
end
local function expiryTime(h)
    return type(h.days)=="number" and clock()+h.days*86400 or nil
end
local function noticeHeader(h)
    return ("%q;%q;%s;%s"):format(h.sender,h.subject,tostring(h.returned),tostring(h.gm))
end
local function checksum(body)
    local h=0
    for i=1,#body do h=(h*131+body:byte(i))%2147483647 end
    return tostring(#body)..":"..h
end
local function sameNotice(entry,h,body)
    local expires=expiryTime(h)
    return entry.header==noticeHeader(h) and (not entry.expires or not expires or math.abs(entry.expires-expires)<360)
        and (not body or entry.body==checksum(body))
end
-- Use the native GM flag when present. For official system senders without
-- that flag, require an exact reserved name AND no player reply capability.
-- Never grant a Blizzard badge merely because a player name contains "Blizzard".
local officialNames={
    ["blizzard"]=true, ["blizzard entertainment"]=true,
    ["blizzard support"]=true, ["blizzard customer support"]=true, ["customer support"]=true,
    ["battle.net"]=true, ["battle.net support"]=true,
    ["battle.net customer support"]=true, ["world of warcraft support"]=true,
}
local auctionNames={
    ["alliance auction house"]="AllianceAuction",
    ["horde auction house"]="HordeAuction",
    ["auction house"]="NeutralAuction",
    ["neutral auction house"]="NeutralAuction",
    ["booty bay auction house"]="NeutralAuction",
    ["booty bay"]="NeutralAuction",
    ["gadgetzan auction house"]="NeutralAuction",
    ["everlook auction house"]="NeutralAuction",
    ["black market auction house"]="NeutralAuction",
}
local systemColors={
    AllianceAuction={86/255,139/255,215/255},
    HordeAuction={225/255,91/255,86/255},
    NeutralAuction={229/255,190/255,83/255},
    Blizzard={0,168/255,232/255},
}
local function senderName(h)
    return h.sender:lower():match("^%s*(.-)%s*$")
end
local function official(h)
    return h.gm or (not h.reply and officialNames[senderName(h)]==true)
end
local function auctionKind(h)
    if official(h) then return end
    local name=senderName(h)
    if auctionNames[name] then return auctionNames[name] end
    if type(AUCTION_HOUSE)=="string" and name==AUCTION_HOUSE:lower() then return "NeutralAuction" end
    local ok,invoice=call(GetInboxInvoiceInfo,h.index)
    -- If the server only exposes an invoice, its faction is unknown.
    if ok and plain(invoice) and type(invoice)=="string" and invoice~="" and invoice~="none" then return "NeutralAuction" end
end
local function auction(h) return auctionKind(h)~=nil end
-- Reuse the same system-sender/invoice detection for the Inbox item filter.
function R.IsAuctionMail(index)
    local h=header(index)
    return h~=nil and auction(h)
end
-- Account totals use confirmed pickups only. Auction invoices are counted
-- on the final attachment, so a partially collected mail cannot double count.
function R.GoldSnapshot(index,items,money)
    local h=header(index)
    if not h then return end
    local own=(ns.IsOwnAlt and ns.IsOwnAlt(h.sender)) or (ns.IsCurrentCharacter and ns.IsCurrentCharacter(h.sender))
    local earned=(money>0 and not own and not h.returned) and money or 0
    local spent=0
    if items>0 and h.cod>0 then
        spent=own and 0 or h.cod
    elseif items>0 and slotCount(index)==items and auction(h) then
        local ok,kind,_,_,bid=call(GetInboxInvoiceInfo,index)
        if ok and plain(kind) and kind=="buyer" and plain(bid) and type(bid)=="number" and bid>0 then spent=bid end
    end
    return {earned=earned,spent=spent}
end

-- Search headers and currently visible attachments, never read message bodies.
function R.MatchesSearch(h,query,matcher)
    query=(query or ""):lower():match("^%s*(.-)%s*$")
    if query=="" then return true end
    if query~="items" and query~="equipment" and (h.sender:lower():find(query,1,true) or h.subject:lower():find(query,1,true)) then return true end
    local fromAuction=auction(h)
    if fromAuction and (query=="auction" or query=="auction house" or query=="ah") then return true end
    if not h.hasItem or not matcher then return false end
    for slot=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
        local ok,name,id=call(GetInboxItem,h.index,slot)
        if ok and plain(name) and type(name)=="string" and plain(id) and type(id)=="number"
            and matcher({name=name,id=id,auction=fromAuction}) then return true end
    end
    return false
end

function R.SenderKind(h)
    if not h then return end
    if official(h) then return "Blizzard" end
    local house=auctionKind(h)
    if house then return house end
    if ns.Send and ns.Send.ExactRecipientKind then return ns.Send.ExactRecipientKind(h.sender) end
end
function R.SenderColor(kind,fallback)
    return systemColors[kind] or (ns.Send and ns.Send.RecipientColors and ns.Send.RecipientColors[kind]) or fallback
end
-- Reference the client-installed GM chat emblem, not a copied web asset.
local blizzardEmblem="|TInterface\\ChatFrame\\UI-ChatIcon-Blizz:12:20:0:0:32:16:4:28:0:16|t "

rememberNotice=function(record,used)
    if not record or record.invoice or auction(record) or not record.body:match("%S") then return end
    local list=notices()
    for _,entry in ipairs(list) do
        if (not used or not used[entry]) and sameNotice(entry,record,record.body) then return entry end
    end
    if record.read and not record.noticeWasUnread then return end
    local entry={header=noticeHeader(record),expires=expiryTime(record),body=checksum(record.body),created=clock()}
    list[#list+1]=entry
    return entry
end
acknowledge=function(record)
    if not record or record.noticeAcknowledged then return end
    record.noticeAcknowledged=true
    checkedRows[record.index]={header=noticeHeader(record),expires=expiryTime(record),empty=true}
    local list=notices()
    local exact=noticeRows[record.index]
    for i,entry in ipairs(list) do
        if entry==exact and sameNotice(entry,record,record.body or "") then
            table.remove(list,i); noticeRows[record.index]=nil; noticeCount=math.max(0,noticeCount-1); return
        end
    end
    for i,entry in ipairs(list) do
        if sameNotice(entry,record,record.body or "") then
            table.remove(list,i); noticeRows[record.index]=nil; noticeCount=math.max(0,noticeCount-1); return
        end
    end
end
function R.UnreadTextCount()
    if not open() then return 0 end
    if scanning or ns.S.run or R.deleting or (ns.Send and ns.Send.Busy()) then return noticeCount end
    scanning=true
    local list=notices(); local now=clock()
    for i=#list,1,-1 do
        local e=list[i]
        if (e.expires and e.expires<now-360) or (not e.expires and e.created and e.created<now-31*86400) then table.remove(list,i) end
    end
    local used,rows,checked,count={},{},{},0
    local present={}; for _,entry in ipairs(list) do present[entry]=true end
    for _,h in ipairs(R.Headers(false)) do
        if not auction(h) then
            local prior=checkedRows[h.index]
            local entry
            if prior and sameNotice(prior,h) and h.read and (prior.empty or (present[prior.entry] and not used[prior.entry])) then
                entry=prior.entry
                checked[h.index]=prior
            else
                local candidate=not h.read
                if not candidate then
                    for _,saved in ipairs(list) do if not used[saved] and sameNotice(saved,h) then candidate=true; break end end
                end
                if candidate then
                    local record=read(h,true)
                    if record then
                        record.noticeWasUnread=not h.read
                        entry=rememberNotice(record,used)
                        checked[h.index]={header=noticeHeader(record),expires=expiryTime(record),entry=entry,empty=not entry}
                    end
                end
            end
            if entry then used[entry]=true; rows[h.index]=entry; count=count+1 end
        end
    end
    noticeRows,checkedRows,noticeCount=rows,checked,count
    scanning=false
    return count
end
function R.IsUnreadMessage(h)
    return h and noticeRows[h.index]~=nil
end

function R.ExpiryText(h)
    local d=h and h.days
    if type(d)~="number" or d<0 or d>7 then return nil end
    if d<1 then return "Expires in <1 day" end
    local n=math.ceil(d)
    return "Expires in "..n..(n==1 and " day" or " days")
end
function R.ExpiryCount()
    local n=0
    for _,h in ipairs(R.Headers(false)) do if R.ExpiryText(h) then n=n+1 end end
    return n
end

-- Read the actual items from the selected mail, including their links and
-- stack sizes. Unknown metadata stays visible as an unavailable attachment.
function R.Attachments(record)
    local out={}
    if not record or not sameHeader(record,header(record.index)) then return out end
    for slot=1,(ATTACHMENTS_MAX_RECEIVE or 16) do
        local ok,name,id,texture,count=call(GetInboxItem,record.index,slot)
        local got,link=call(GetInboxItemLink,record.index,slot)
        if ok then
            local itemName=plain(name) and type(name)=="string" and name~="" and name or nil
            local itemID=plain(id) and type(id)=="number" and id>0 and id or nil
            local itemLink=got and plain(link) and type(link)=="string" and link~="" and link or nil
            local amount=plain(count) and type(count)=="number" and count>0 and count or nil
            if itemName or itemID or itemLink or amount then
                out[#out+1]={index=record.index,slot=slot,name=itemName or (itemID and ns.ItemName and ns.ItemName(itemID)) or "Unknown attachment",
                    id=itemID,link=itemLink,count=amount,icon=plain(texture) and texture or nil}
            end
        end
    end
    return out
end

-- A return must match the exact attached stacks, money and COD that were
-- displayed. Do not mark unrelated messages read while checking identity.
local function hasValue(h)
    return h.hasItem or h.money>0 or h.cod>0
end
local function itemKey(items,money,cod,skip)
    local parts={tostring(money),tostring(cod)}
    for _,a in ipairs(items) do
        if not a.link or not a.count then return end
        if a.slot~=skip then parts[#parts+1]=("%d:%d:%q"):format(a.slot,a.count,a.link) end
    end
    return table.concat(parts,";")
end
local function contentsKey(h)
    local count=slotCount(h.index)
    if count==nil then return end
    local items=R.Attachments(h)
    if #items~=count or h.hasItem~=(count>0) then return end
    return itemKey(items,h.money,h.cod)
end

-- Inbox order snapshot excludes read state and expiry time. Comparing the
-- surrounding rows prevents a new/shifting mail from retargeting a click,
-- without reading or marking unrelated messages as read.
local function inboxOrder()
    local order={}
    for i=1,num() do
        local h=header(i)
        if not h then return end
        order[i]=("%q;%q;%s;%s;%s;%s;%s"):format(h.sender,h.subject,tostring(h.money),tostring(h.cod),
            tostring(h.hasItem),tostring(h.returned),tostring(h.gm))
    end
    return order
end
local function sameOrder(before,after,index,removed)
    if not before or not after or #after~=#before-(removed and 1 or 0) then return false end
    for i,value in ipairs(before) do
        if i~=index then
            local j=removed and i>index and i-1 or i
            if after[j]~=value then return false end
        end
    end
    return true
end
local function returnable(h)
    if not h or h.gm or h.returned or not h.reply or not hasValue(h) then return false end
    if type(ReturnInboxItem)~="function" then return false end
    local ok,canDelete=call(InboxItemCanDelete,h.index)
    return ok and plain(canDelete) and (canDelete==false or canDelete==0)
end
local function snapshot(record)
    record.returnKey=contentsKey(record)
    record.takeItems=R.Attachments(record)
    record.takeOrder=inboxOrder()
    record.returnable=returnable(record)
    return record
end
local function sameReturnContents(record,h)
    return sameHeader(record,h) and record.returnKey~=nil and contentsKey(h)==record.returnKey
end
local function returnMatches(record)
    local count=0
    for i=1,num() do
        if sameReturnContents(record,header(i)) then count=count+1 end
    end
    return count
end

function R.Read(h)
    if not open() or not h then return end
    local current=header(h.index)
    if not sameHeader(h,current) then return end
    local message=read(current,true)
    if message then
        snapshot(message)
        acknowledge(message)
        ns.Fire("MAIL_MESSAGE_COUNT")
    end
    return message
end
function R.CanDelete(record)
    -- GM/customer support mail can be deleted after collection, just like
    -- an ordinary empty message. GM status still prevents returning it.
    if not open() or ns.S.run or (ns.Send and ns.Send.Busy()) or R.deleting or not record then return false end
    if record.uncertain or record.protected then return false end
    return empty(record)
end
function R.Busy() return R.deleting~=nil or R.current~=nil or R.reviewPending~=nil end
function R.Delete(record,callback)
    if not R.CanDelete(record) then callback(false,"Mail still contains items or money, or cannot be deleted."); return end
    local live=resolve(record)
    if not live then callback(false,"Mail changed. Reopen it from Messages before deleting."); return end
    local before=#matches(live)
    -- Re-check again after scanning; DeleteInboxItem itself does not protect
    -- attached money/items. No blind retries or stored index deletion.
    local last=header(live.index)
    if not sameHeader(live,last) or not empty(last) then callback(false,"Mail changed; nothing deleted."); return end
    local exact=read(last)
    if not sameMessage(live,exact) or not empty(exact) then callback(false,"Mail changed; nothing deleted."); return end
    record.index=exact.index
    local token={record=record,before=before,callback=callback}
    R.deleting=token
    local ok,result=call(DeleteInboxItem,exact.index)
    if not ok or result==false then
        R.deleting=nil
        callback(false,"Game did not accept the deletion.")
        return
    end
    local function confirm(attempt)
        if R.deleting~=token then return end
        if open() and #matches(live)<token.before then
            R.deleting=nil
            callback(true)
        elseif not open() or attempt>=20 then
            R.deleting=nil
            record.uncertain=true
            callback(false,"Deletion not confirmed. Check the inbox before trying again.")
        else C_Timer.After(0.25,function() confirm(attempt+1) end) end
    end
    C_Timer.After(0.25,function() confirm(1) end)
end
function R.CanReturn(record)
    if not open() or ns.S.run or (ns.Send and ns.Send.Busy()) or R.deleting or not record then return false end
    if record.uncertain or record.gm or record.invoice or record.consortium or record.bodyUnavailable then return false end
    return record.returnable==true and record.returnKey~=nil and record.takeOrder~=nil
end

function R.Return(record,callback)
    if not R.CanReturn(record) then callback(false,"This mail cannot be returned."); return end
    -- Keep the exact selected index, as with individual attachment pickup.
    -- Identical shipments are valid: verify the surrounding inbox order and
    -- the selected mail's contents instead of requiring a unique fingerprint.
    local live=header(record.index)
    local order=inboxOrder()
    if not sameReturnContents(record,live) or not returnable(live) or not sameOrder(record.takeOrder,order) then
        record.uncertain=true
        callback(false,"Mail changed. Reopen it before returning."); return
    end
    local exact=read(live,true)
    if not sameMessage(record,exact) or not sameReturnContents(record,exact) or not returnable(exact)
        or exact.gm or exact.invoice or exact.consortium or exact.bodyUnavailable or not sameOrder(order,inboxOrder()) then
        record.uncertain=true
        callback(false,"Mail changed; nothing returned."); return
    end
    local before=returnMatches(record)
    if before<1 or not sameOrder(order,inboxOrder()) or not sameReturnContents(record,header(exact.index)) then
        record.uncertain=true
        callback(false,"Mail changed; nothing returned."); return
    end
    local token={record=record,callback=callback}
    R.deleting=token -- serialize both delete and return with all mailbox operations
    local ok,result=call(ReturnInboxItem,exact.index)
    if not ok or result==false then
        R.deleting=nil
        callback(false,"Game did not accept the return."); return
    end
    local function confirm(attempt)
        if R.deleting~=token then return end
        if open() then
            local now=inboxOrder()
            -- Confirm removal of exactly the selected row, even when other
            -- copies remain. A full inbox may immediately load waiting mail;
            -- in that case, also require the matching-content count to drop
            -- and the remaining rows to shift into their expected positions.
            local removed=sameOrder(order,now,exact.index,true)
            if not removed and now and #now>=#order and returnMatches(record)==before-1 then
                removed=true
                for i,value in ipairs(order) do
                    if i~=exact.index and now[i>exact.index and i-1 or i]~=value then removed=false; break end
                end
            end
            if removed then
                R.deleting=nil
                ns.Fire("MAIL_MESSAGE_COUNT")
                if ns.RefreshSoon then ns.RefreshSoon() end
                callback(true)
                return
            end
        end
        if not open() or attempt>=20 then
            R.deleting=nil
            record.uncertain=true
            callback(false,"Return not confirmed. Check the inbox before trying again.")
        else C_Timer.After(0.25,function() confirm(attempt+1) end) end
    end
    C_Timer.After(0.25,function() confirm(1) end)
end

-- Individual message pickup uses the same native APIs as the Blizzard inbox.
-- No automated retry: a second click is allowed only after the first result.
function R.CanAffordCOD(price)
    local ok,money=call(GetMoney)
    return type(price)=="number" and price>=0 and ok and plain(money) and type(money)=="number" and money>=price
end
function R.InboxOrder() return inboxOrder() end
function R.CODOrderMatches(order) return sameOrder(order,inboxOrder()) end
function R.PrepareCOD(entries)
    local jobs,byIndex,total={}, {},0
    local order=inboxOrder()
    if not order then return end
    for _,e in ipairs(entries) do
        if e.cod then
            local job=byIndex[e.mail]
            if not job then
                local h=header(e.mail)
                if not h or h.cod~=e.cod or h.cod<=0 then return end
                local record=snapshot(h)
                if not record.returnKey then return end
                job={index=e.mail,recordSnapshot=record,price=h.cod,entries={},items=record.takeItems,sender=h.sender,subject=h.subject}
                byIndex[e.mail]=job; jobs[#jobs+1]=job; total=total+h.cod
            end
            if job.price~=e.cod then return end
            local found=false
            for _,a in ipairs(job.items) do
                if a.slot==e.slot and a.count==e.count and a.id==e.id and ns.MailVariantKey(a.link)==e.codKey then found=true; break end
            end
            if not found or not e.codKey then return end
            job.entries[#job.entries+1]=e
        end
    end
    if not sameOrder(order,inboxOrder()) then return end
    table.sort(jobs,function(a,b) return a.index>b.index end)
    return jobs,total,order
end
function R.OpenCODJob(job,order)
    if not sameOrder(order,inboxOrder()) then return nil,"Inbox changed. No further COD paid; check the inbox and try again." end
    local h=header(job.index)
    if not sameReturnContents(job.recordSnapshot,h) or h.cod~=job.price then return nil,"COD mail changed. Check the inbox and try again." end
    local record=read(h,true)
    if not record or record.bodyUnavailable or not sameReturnContents(job.recordSnapshot,record) or not sameOrder(order,inboxOrder()) then
        return nil,"COD mail changed. Check the inbox and try again."
    end
    return snapshot(record)
end
function R.CanTake(record,attachment,approval)
    if not open() or (ns.S.run and (not approval or approval.run~=ns.S.run)) or (ns.Send and ns.Send.Busy()) or R.deleting or not record then return false end
    if record.uncertain or record.bodyUnavailable or not record.returnKey or not record.takeOrder then return false end
    if record.cod>0 and (not attachment or not approval or approval.price~=record.cod) then return false end
    if attachment then
        return attachment.link~=nil and attachment.count~=nil and type(TakeInboxItem)=="function"
    end
    return record.money>0 and type(TakeInboxMoney)=="function"
end

local function creditPickup(record,attachment)
    local ses=ns.S.session
    if not ses then return end
    if attachment then
        ses.atts=(ses.atts or 0)+1
        ses.units=ses.units or {}; ses.variants=ses.variants or {}
        local id=attachment.id
        if id then ses.units[id]=(ses.units[id] or 0)+attachment.count end
        local key=ns.MailVariantKey and ns.MailVariantKey(attachment.link)
        if key then ses.variants[key]=(ses.variants[key] or 0)+attachment.count end
    else
        ses.money=(ses.money or 0)+record.money
    end
    if GetTime then ses.lastTake=GetTime() end
end

function R.Take(record,attachment,callback,approval)
    if not R.CanTake(record,attachment,approval) then
        callback(false,record and record.cod>0 and "Confirm the COD payment first." or "Attachment pickup is unavailable for this mail.")
        return
    end
    local live=header(record.index)
    local order=inboxOrder()
    if not sameReturnContents(record,live) or not sameOrder(record.takeOrder,order) then
        record.uncertain=true
        callback(false,"Mail changed. Reopen it before taking attachments."); return
    end
    local chosen
    if attachment then
        for _,a in ipairs(record.takeItems or {}) do
            if a.slot==attachment.slot and a.link==attachment.link and a.count==attachment.count then chosen=a; break end
        end
        if not chosen then callback(false,"Attachment changed. Reopen the mail."); return end
    end
    local exact=read(live,true)
    if not sameMessage(record,exact) or not sameReturnContents(record,exact) or exact.cod~=record.cod or not sameOrder(order,inboxOrder()) then
        record.uncertain=true
        callback(false,"Mail changed. Nothing taken."); return
    end
    if record.cod>0 and not R.CanAffordCOD(record.cod) then
        callback(false,"Not enough gold to accept this COD mail."); return
    end
    local expectedMoney=chosen and record.money or 0
    local expectedKey=itemKey(record.takeItems or {},expectedMoney,0,chosen and chosen.slot)
    if not expectedKey then callback(false,"Attachment details unavailable."); return end
    local final=expectedMoney==0 and #(record.takeItems or {})==(chosen and 1 or 0)
    local goldStats=R.GoldSnapshot(record.index,chosen and 1 or 0,chosen and 0 or record.money)
    local token={}
    R.deleting=token
    local ok,result
    if chosen then ok,result=call(TakeInboxItem,record.index,chosen.slot)
    else ok,result=call(TakeInboxMoney,record.index) end
    if not ok or result==false then
        R.deleting=nil
        callback(false,"Game did not accept the pickup."); return
    end
    local function success(refreshed)
        R.deleting=nil
        creditPickup(record,chosen)
        if goldStats and ns.RecordMailGold then ns.RecordMailGold(goldStats.earned,goldStats.spent) end
        ns.Fire("MAIL_MESSAGE_COUNT")
        if ns.RefreshSoon then ns.RefreshSoon() end
        callback(true,nil,refreshed)
    end
    local function confirm(attempt)
        if R.deleting~=token then return end
        if open() then
            local now=inboxOrder()
            if final and sameOrder(order,now,record.index,true) then return success(nil) end
            local h=header(record.index)
            if sameOrder(order,now,record.index,false) and sameHeader(record,h) and contentsKey(h)==expectedKey then
                local updated=read(h,true)
                if sameMessage(record,updated) and contentsKey(updated)==expectedKey then
                    return success(snapshot(updated))
                end
            end
            -- A full inbox may immediately refill from waiting mail after the
            -- last attachment is collected. Confirm an unmistakable shift of
            -- the remaining rows, even when a new message appears at the end.
            if final and now and #now>=#order and not sameHeader(record,h) then
                local shifted=true
                for i,value in ipairs(order) do
                    if i~=record.index and now[i>record.index and i-1 or i]~=value then shifted=false; break end
                end
                if shifted then return success(nil) end
            end
        end
        if not open() or attempt>=32 then
            R.deleting=nil
            record.uncertain=true
            callback(false,"Pickup not confirmed. Check your bags or reopen the mail.")
        else C_Timer.After(0.25,function() confirm(attempt+1) end) end
    end
    C_Timer.After(0.25,function() confirm(1) end)
end

-- Collect items from this message only. Each next pickup must use the
-- newly verified snapshot from the previous confirmed pickup. Gold is
-- still collected separately. COD requires explicit approval for the first pickup.
function R.CanTakeAll(record,approval)
    if not record or not record.takeItems or #record.takeItems==0 then return false end
    for _,a in ipairs(record.takeItems) do
        if not R.CanTake(record,a,approval) then return false end
    end
    return true
end

function R.TakeAll(record,callback,approval)
    local function step(current)
        if not R.CanTakeAll(current,approval) then
            callback(false,"Attachment pickup is unavailable for this mail.",current); return
        end
        R.Take(current,current.takeItems[1],function(ok,why,refreshed)
            if not ok then callback(false,why,current)
            elseif not refreshed or #refreshed.takeItems==0 then callback(true,nil,refreshed)
            else step(refreshed) end
        end,approval)
    end
    step(record)
end

-- Queue only messages from successful withdrawals, and allocate at most
-- one current empty mail per completed final pickup.
function R.Complete(run)
    if ns.db and ns.db.craftOnly then return end
    if not run.review or #run.review==0 or not open() then return end
    local visit=ns.S.session
    local token={}
    R.reviewPending=token
    C_Timer.After(0.4,function()
        if R.reviewPending~=token then return end
        R.reviewPending=nil
        if not open() or ns.S.session~=visit then return end
        local used={}
        local queue={}
        for _,record in ipairs(run.review) do
            local all=matches(record)
            local pick
            for _,m in ipairs(all) do
                if not used[m.index] and m.index==record.index then pick=m; break end
            end
            if not pick then
                for _,m in ipairs(all) do if not used[m.index] then pick=m; break end end
            end
            if pick then used[pick.index]=true; queue[#queue+1]=pick end
        end
        if #queue>0 then
            R.queue=R.queue or {}
            for _,record in ipairs(queue) do R.queue[#R.queue+1]=record end
            ns.Fire("MAIL_REVIEW_READY")
        end
    end)
end
ns.On("MAIL_CLOSED",function()
    R.queue=nil; R.current=nil; R.deleting=nil; R.reviewPending=nil
    noticeRows,checkedRows,noticeCount={},{},0
end)

-- Compact modal windows follow MailBuddy's existing dark styling.
local bagTexture="Interface\\AddOns\\"..ADDON.."\\Media\\mail-bag"
local coinTexture="Interface\\MoneyFrame\\UI-GoldIcon"

-- Every outside edge is a drag handle; list rows, scrollbars and buttons
-- remain interactive. Store the position on the account.
local function Movable(frame,key)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    ns.RestoreWindowPosition(frame,key)
    local start,stop=ns.WindowDrag(frame,key)
    local function handle(a,b,height,width)
        local h=CreateFrame("Frame",nil,frame)
        h:SetPoint(a,frame,a,0,0); h:SetPoint(b,frame,b,0,0)
        if height then h:SetHeight(height) end
        if width then h:SetWidth(width) end
        h:SetFrameLevel(frame:GetFrameLevel()+8)
        h:EnableMouse(true); h:RegisterForDrag("LeftButton")
        h:SetScript("OnDragStart",start)
        h:SetScript("OnDragStop",stop)
    end
    handle("TOPLEFT","TOPRIGHT",32)
    handle("BOTTOMLEFT","BOTTOMRIGHT",8)
    handle("TOPLEFT","BOTTOMLEFT",nil,8)
    handle("TOPRIGHT","BOTTOMRIGHT",nil,8)
end

local function BuildMailDetails(review,V,onTake,onTakeAll)
    local Text,List,IconButton,C,Money=V.Text,V.List,V.IconButton,V.C,V.MoneyText
    local max,min=math.max,math.min
    local heading=Text(review,10,C.dim); heading:SetPoint("TOPLEFT",12,-231)
    local list=List(review,3,22,332,function(row)
        row.icon=IconButton(row,19); row.icon:SetPoint("LEFT",1,0)
        local function take() if row.entry then onTake(row.entry) end end
        row:SetScript("OnClick",take)
        row.icon:SetScript("OnClick",take)
        row.icon.tip=function(s)
            local a=row.entry
            if not a then return end
            GameTooltip:SetOwner(s,"ANCHOR_RIGHT")
            -- Snapshot link is safe even if the inbox index has shifted.
            if a.link then pcall(GameTooltip.SetHyperlink,GameTooltip,a.link)
            else GameTooltip:AddLine(a.name or "Unknown attachment") end
            GameTooltip:Show()
        end
        row.name=Text(row,12,C.text); row.name:SetPoint("LEFT",row.icon,"RIGHT",5,0)
        row.name:SetPoint("RIGHT",-56,0); row.name:SetWordWrap(false)
        row.count=Text(row,12,C.text,"RIGHT"); row.count:SetPoint("RIGHT",-3,0); row.count:SetWidth(48)
    end,function(row,a)
        row.entry=a
        row.icon.icon:SetTexture(a.icon or (a.id and ns.ItemIcon(a.id)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.name:SetText(a.name)
        row.count:SetText(a.count and tostring(a.count) or "?")
    end)
    list.frame:SetPoint("TOPLEFT",12,-248)
    local moneyButton=CreateFrame("Button",nil,review)
    moneyButton:SetSize(332,19)
    local currency=Text(moneyButton,12,C.text); currency:SetPoint("LEFT",0,0); currency:SetWidth(332); currency:SetWordWrap(false)
    moneyButton:SetScript("OnClick",function() onTake(nil) end)
    moneyButton:SetScript("OnEnter",function()
        if R.CanTake(R.current) then currency:SetTextColor(unpack(C.gold)) end
    end)
    moneyButton:SetScript("OnLeave",function()
        currency:SetTextColor(unpack(R.CanTake(R.current) and C.text or C.dim))
    end)
    local codText=Text(review,12,C.text); codText:SetWidth(332); codText:SetWordWrap(false)
    local unavailable=Text(review,11,C.dim); unavailable:SetPoint("TOPLEFT",12,-248); unavailable:SetText("Attachment details unavailable.")
    local takeAll=V.Button(review,"Take all",104,24,onTakeAll)
    local status=Text(review,11,C.dim); status:SetWidth(332); status:SetWordWrap(true)
    return status,takeAll,function(record,keepOffset)
        local attachments=record.takeItems or R.Attachments(record)
        local has=record.hasItem or #attachments>0
        local n=min(3,#attachments)
        heading:SetText(("ATTACHMENTS (%d)"):format(#attachments))
        heading:SetShown(has)
        list:SetData(attachments,keepOffset)
        list:SetVisibleRows(max(1,n))
        list.frame:SetShown(n>0)
        unavailable:SetShown(has and n==0)
        local y=has and (248+max(1,n)*22+5) or 230
        local function moneyText(amount) return Money and Money(amount) or tostring(amount).." copper" end
        moneyButton:ClearAllPoints(); moneyButton:SetPoint("TOPLEFT",12,-y)
        moneyButton:SetShown(record.money>0)
        currency:SetText("Attached money: "..moneyText(record.money))
        currency:SetTextColor(unpack(R.CanTake(record) and C.text or C.dim))
        if record.money>0 then y=y+19 end
        codText:ClearAllPoints(); codText:SetPoint("TOPLEFT",12,-y)
        codText:SetShown(record.cod>0)
        codText:SetText("COD to pay: "..moneyText(record.cod))
        if record.cod>0 then y=y+16 end
        takeAll:ClearAllPoints(); takeAll:SetPoint("TOPLEFT",12,-y)
        takeAll:SetShown(has)
        status:ClearAllPoints(); status:SetPoint("TOPLEFT",has and 124 or 12,-y-3)
        status:SetWidth(has and 220 or 332)
        review:SetHeight(max(302,y+(has and 74 or 70)))
    end
end

function R.Build(parent,V)
    local Text,Button,Box,List,C=V.Text,V.Button,V.Box,V.List,V.C
    local min,max=math.min,math.max
    local listFrame=CreateFrame("Frame",nil,parent)
    listFrame:SetSize(356,382); listFrame:SetPoint("CENTER",UIParent,"CENTER",0,0)
    listFrame:SetFrameStrata("FULLSCREEN_DIALOG"); listFrame:EnableMouse(true)
    listFrame.mbPaperWindow=true
    Box(listFrame,C.bg,C.border); listFrame:Hide()
    Movable(listFrame,"messageListPosition")
    local title=Text(listFrame,15,C.gold,"CENTER"); title:SetPoint("TOP",0,-12); title:SetText("Messages")
    local rows,refreshList
    local search=V.Edit and V.Edit(listFrame,332,24,false,80)
    if search then
        search:SetPoint("TOPLEFT",12,-38)
        search:SetTextInsets(6,24,0,0)
        local hint=Text(search,12,C.dim)
        hint:SetPoint("LEFT",6,0); hint:SetText("Search mail or categories...")
        local clear=Button(search,"x",18,18,function() search:ClearFocus(); search:SetText("") end)
        clear:SetPoint("RIGHT",-3,0); clear:SetFrameLevel(search:GetFrameLevel()+2); clear:Hide()
        search:SetScript("OnTextChanged",function(e)
            local empty=e:GetText()==""
            hint:SetShown(empty); clear:SetShown(not empty)
            if refreshList then refreshList() end
        end)
        if V.Suggestions then V.Suggestions(search,true) end
    end
    local review=CreateFrame("Frame",nil,parent)
    review:SetSize(356,302); review:SetPoint("CENTER",UIParent,"CENTER",0,0)
    review:SetFrameStrata("FULLSCREEN_DIALOG"); review:EnableMouse(true)
    review.mbPaperWindow=true
    Box(review,C.bg,C.border); review:Hide()
    Movable(review,"mailMessagePosition")
    local rt=Text(review,15,C.gold,"CENTER"); rt:SetPoint("TOP",0,-12); rt:SetText("Mail message")
    local sender=Text(review,12,C.text); sender:SetPoint("TOPLEFT",12,-40); sender:SetWidth(332); sender:SetWordWrap(false)
    local subject=Text(review,12,C.text); subject:SetPoint("TOPLEFT",12,-58); subject:SetWidth(332); subject:SetWordWrap(false)
    local bodyBox=CreateFrame("Frame",nil,review)
    bodyBox:SetSize(332,142); bodyBox:SetPoint("TOPLEFT",12,-82); Box(bodyBox,C.field,C.border)
    local scroll=CreateFrame("ScrollFrame",nil,bodyBox)
    scroll:SetPoint("TOPLEFT",7,-6); scroll:SetPoint("BOTTOMRIGHT",-7,6)
    local child=CreateFrame("Frame",nil,scroll); child:SetSize(318,130); scroll:SetScrollChild(child)
    local body=Text(child,12,C.text); body:SetWidth(318); body:SetPoint("TOPLEFT",0,0); body:SetWordWrap(true)
    if V.Paper then V.Paper(bodyBox,true,body) end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(_,delta)
        scroll:SetVerticalScroll(max(0,min(scroll:GetVerticalScrollRange(),scroll:GetVerticalScroll()-delta*28)))
    end)
    local codWindow=CreateFrame("Frame",nil,parent)
    codWindow:SetSize(356,318); codWindow:SetPoint("CENTER",UIParent,"CENTER",0,0)
    codWindow:SetFrameStrata("FULLSCREEN_DIALOG"); codWindow:EnableMouse(true)
    Box(codWindow,C.bg,C.border); codWindow:Hide(); Movable(codWindow,"codConfirmPosition")
    local codTitle=Text(codWindow,15,C.gold,"CENTER"); codTitle:SetPoint("TOP",0,-12); codTitle:SetText("Confirm COD payment")
    local codSummary=Text(codWindow,12,C.text); codSummary:SetPoint("TOPLEFT",12,-39); codSummary:SetWidth(332); codSummary:SetWordWrap(true)
    local codTotal=Text(codWindow,12,{1,0.50,0.30}); codTotal:SetPoint("TOPLEFT",12,-60); codTotal:SetWidth(332)
    local codRows=List(codWindow,6,25,332,function(row)
        row.label=Text(row,12,C.text); row.label:SetPoint("LEFT",4,0); row.label:SetWidth(320); row.label:SetWordWrap(false)
    end,function(row,data)
        row.label:SetText(data.label); row.label:SetTextColor(unpack(data.heading and {1,0.50,0.30} or C.text))
    end)
    codRows.frame:SetPoint("TOPLEFT",12,-91)
    local codNote=Text(codWindow,11,C.dim); codNote:SetPoint("TOPLEFT",12,-247); codNote:SetWidth(332); codNote:SetWordWrap(true)
    local codCallback
    local function chooseCOD(choice)
        local fn=codCallback; codCallback=nil; codWindow:Hide()
        if fn then fn(choice) end
    end
    ns.RegisterDialog(codWindow,function() chooseCOD(nil) end)
    local cancelCOD=Button(codWindow,"Cancel",104,26,function() chooseCOD("cancel") end); cancelCOD:SetPoint("BOTTOMLEFT",12,12)
    local excludeCOD=Button(codWindow,"Exclude COD",104,26,function() chooseCOD("exclude") end); excludeCOD:SetPoint("BOTTOM",0,12)
    local acceptCOD=Button(codWindow,"Accept COD",104,26,function() chooseCOD("accept") end); acceptCOD:SetPoint("BOTTOMRIGHT",-12,12)
    local function showCOD(jobs,total,callback,individual)
        if codCallback then callback(nil); return end
        local moneyText=V.MoneyText or tostring
        codSummary:SetText(("%d mail%s require%s COD payment."):format(#jobs,#jobs==1 and "" or "s",#jobs==1 and "s" or ""))
        codTotal:SetText("Total to accept mails: "..moneyText(total))
        local data={}
        for _,job in ipairs(jobs) do
            data[#data+1]={heading=true,label=job.sender.."  -  "..moneyText(job.price)}
            -- Show every charged mail's contents, and mark selected stacks.
            local selected={}
            for _,e in ipairs(job.entries or {}) do selected[e.slot]=true end
            for _,a in ipairs(job.items or {}) do
                data[#data+1]={label=(selected[a.slot] and "" or "(Not selected) ")..tostring(a.count or "?").." x "..a.name}
            end
        end
        codRows:SetData(data)
        local affordable=R.CanAffordCOD(total)
        codNote:SetText(affordable and "" or "Not enough gold to pay the total COD.")
        codNote:SetShown(not affordable)
        codWindow:SetHeight(affordable and 288 or 318)
        acceptCOD:SetActive(affordable); excludeCOD:SetShown(not individual)
        cancelCOD:ClearAllPoints(); cancelCOD:SetPoint("BOTTOMLEFT",12,12)
        codCallback=callback
        if not ns.ShowDialog(codWindow) then chooseCOD(nil) end
    end
    R.ShowCODDialog=showCOD
    local take
    local status,takeAll,showDetails=BuildMailDetails(review,V,function(a) if take then take(a) end end,
        function() if take then take(nil,true) end end)
    local keep,delete,returnButton,reply,filter,reviewClose
    local manual=false
    local replyArmed=false
    local textOnly=true
    local present,nextMail
    ns.RegisterDialog(listFrame)
    ns.RegisterDialog(review,function()
        R.current=nil
        review:Hide()
    end,function() return not R.deleting end)
    local function finish(deleted)
        local old=R.current
        R.current=nil
        review:Hide()
        if not manual and R.queue then
            -- Shift known indices after successful deletion, never assume
            -- they are still valid without a fresh identity check.
            if deleted and old then
                for _,m in ipairs(R.queue) do if m.index>old.index then m.index=m.index-1 end end
            end
            nextMail()
        elseif manual and open() then refreshList(); ns.ShowDialog(listFrame) end
    end
    reviewClose=Button(review,"x",20,20,function()
        if R.deleting then return end
        R.current=nil
        review:Hide()
        if manual and open() then refreshList(); ns.ShowDialog(listFrame) end
    end)
    reviewClose:SetPoint("TOPRIGHT",-8,-7)
    reviewClose:SetFrameLevel(review:GetFrameLevel()+10)
    keep=Button(review,"Close",104,26,function() if not R.deleting then finish(false) end end)
    keep:SetPoint("BOTTOMRIGHT",-12,12)
    reply=Button(review,"Reply",104,26,function()
        local record=R.current
        if not record or R.deleting or not V.Reply or not record.reply or record.gm then return end
        if ns.S.run or (ns.Send and ns.Send.Busy()) then return end
        -- Reply keeps the received mail. Leave other queued reviews for
        -- when the player next opens Messages, rather than interrupting Send.
        R.current=nil
        review:Hide(); listFrame:Hide()
        local ok,why=V.Reply(record,replyArmed)
        if not ok then
            R.current=record; ns.ShowDialog(review)
            replyArmed=true
            status:SetText(why or "Could not open the reply.")
        end
    end)
    reply:SetPoint("BOTTOMLEFT",12,12)
    local function updateActions(record)
        local valued=record and hasValue(record)
        delete:SetShown(not valued)
        delete:SetActive(not valued and R.CanDelete(record))
        returnButton:SetShown(valued and true or false)
        returnButton:SetActive(valued and R.CanReturn(record))
        keep:SetActive(true); reviewClose:SetActive(true)
        reply:SetActive(record and record.reply and not record.gm and V.Reply~=nil)
        takeAll:SetActive(R.CanTakeAll(record,record and {price=record.cod}))
        takeAll.text:SetText("Take all")
    end
    local function lockActions()
        keep:SetActive(false); reviewClose:SetActive(false); delete:SetActive(false); returnButton:SetActive(false); reply:SetActive(false); takeAll:SetActive(false)
    end
    local function act(action,progress,failure)
        if not R.current or R.deleting then return end
        lockActions()
        status:SetText(progress)
        action(R.current,function(ok,why)
            if ok then finish(true)
            else updateActions(R.current); status:SetText(why or failure) end
        end)
    end
    take=function(attachment,all)
        local record=R.current
        if not record or R.deleting then return end
        local approval=record.cod>0 and {price=record.cod} or nil
        local allowed=all and R.CanTakeAll(record,approval) or (not all and R.CanTake(record,attachment,approval))
        if not allowed then
            status:SetText("This attachment cannot currently be taken.")
            return
        end
        local function startPickup()
            lockActions()
            if all then takeAll.text:SetText("Taking..."); status:SetText("")
            else status:SetText(attachment and "Taking attachment..." or "Taking money...") end
            local function complete(ok,why,refreshed)
                if ok and not refreshed then finish(true); return end
                if refreshed then R.current=refreshed end
                showDetails(R.current,true)
                updateActions(R.current)
                status:SetText(ok and "" or (why or "Could not take attachment."))
            end
            if all then R.TakeAll(record,complete,approval) else R.Take(record,attachment,complete,approval) end
        end
        if approval then
            local entries=all and record.takeItems or {attachment}
            review:Hide()
            showCOD({{sender=record.sender,price=record.cod,items=record.takeItems,entries=entries}},record.cod,function(choice)
                if R.current~=record or not open() then return end
                if choice==nil then R.current=nil; return end
                if not ns.ShowDialog(review) then R.current=nil; return end
                if choice=="accept" then startPickup() end
            end,true)
        else startPickup() end
    end
    delete=Button(review,"Delete mail",104,26,function()
        if R.CanDelete(R.current) then act(R.Delete,"Deleting...","Could not delete.") end
    end)
    delete:SetPoint("BOTTOM",0,12)
    returnButton=Button(review,"Return",104,26,function()
        if R.CanReturn(R.current) then act(R.Return,"Returning...","Could not return.") end
    end)
    returnButton:SetPoint("BOTTOM",0,12)
    present=function(record,isManual)
        if not ns.CloseDialogs(review) then return false end
        manual=isManual
        replyArmed=false
        R.current=record
        acknowledge(record)
        ns.Fire("MAIL_MESSAGE_COUNT")
        sender:SetText("From: "..record.sender)
        subject:SetText("Subject: "..record.subject)
        local fallback=record.bodyUnavailable and "(Message text unavailable)" or "(No message text)"
        body:SetText(record.body~="" and record.body or fallback)
        showDetails(record)
        status:SetText("")
        updateActions(record)
        listFrame:Hide(); review:Show()
        child:SetHeight(max(130,body:GetStringHeight()+2)); scroll:SetVerticalScroll(0)
        return true
    end
    nextMail=function()
        while R.queue and #R.queue>0 do
            local record=table.remove(R.queue,1)
            local live=resolve(record)
            if live then return present(live,false) end
        end
        R.queue=nil
    end
    rows=List(listFrame,8,34,332,function(row)
        local b=Button(row,"",326,33,function()
            if ns.S.run or (ns.Send and ns.Send.Busy()) or R.Busy() then return end
            local message=R.Read(row.entry)
            if message then present(message,true)
            else
                if ns.Print then ns.Print("This mail has no readable text or is a special invoice. Use the Blizzard inbox.") end
                refreshList()
            end
        end)
        b:SetPoint("TOPLEFT",0,0)
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel",function(_,delta) rows.offset=rows.offset-delta; rows:Update() end)
        b.text:Hide()
        row.from=Text(b,12,C.text); row.from:SetPoint("TOPLEFT",6,-3); row.from:SetWordWrap(false)
        row.sub=Text(b,11,C.dim); row.sub:SetPoint("TOPLEFT",6,-17); row.sub:SetWordWrap(false)
        row.expiry=Text(b,11,C.bad or {0.9,0.3,0.3},"RIGHT"); row.expiry:SetWordWrap(false); row.expiry:SetWidth(102)
        if V.Paper then
            V.Paper(b,false,
                {region=row.from,color=function() return row.entry and R.SenderColor(R.SenderKind(row.entry),C.text) or C.text end},
                {region=row.sub,color=function() return row.entry and row.entry.read and not R.IsUnreadMessage(row.entry) and C.dim or C.text end},
                {region=row.expiry,color=function() return C.bad or {0.9,0.3,0.3} end})
        end
        row.indicators={}
        row.indicatorParent=b
        for i,path in ipairs({bagTexture,coinTexture}) do
            local icon=b:CreateTexture(nil,"ARTWORK")
            icon:SetSize(14,14); icon:SetTexture(path); icon:Hide()
            if i==1 then icon:SetVertexColor(unpack(C.dim))
            end
            row.indicators[i]=icon
        end
        row.indicators[3]=Text(b,10,{1,0.50,0.30},"RIGHT")
        row.indicators[3]:SetText("COD"); row.indicators[3]:SetWidth(25); row.indicators[3]:Hide()
    end,function(row,h)
        row.entry=h
        local kind=R.SenderKind(h)
        row.from:SetText((kind=="Blizzard" and blizzardEmblem or "")..h.sender)
        local fromColor=R.SenderColor(kind,C.text)
        row.from:SetTextColor(unpack(fromColor))
        row.sub:SetText(h.subject)
        -- Category colors remain the same for read and unread mail. Keep
        -- the existing unread emphasis on the subject instead.
        local subjectColor=(h.read and not R.IsUnreadMessage(h)) and C.dim or C.text
        row.sub:SetTextColor(unpack(subjectColor))
        local flags={h.hasItem,h.money>0,h.cod>0}
        local n=0
        for i=3,1,-1 do
            local icon=row.indicators[i]
            icon:SetShown(flags[i])
            if flags[i] then
                icon:ClearAllPoints()
                icon:SetPoint("RIGHT",row.indicatorParent,"RIGHT",-8-n,0)
                n=n+(i==3 and 29 or 18)
            end
        end
        local expiry=R.ExpiryText(h)
        row.expiry:SetShown(expiry~=nil); row.expiry:SetText(expiry or "")
        row.expiry:ClearAllPoints(); row.expiry:SetPoint("TOPRIGHT",row.indicatorParent,"TOPRIGHT",-8-n,-17)
        row.from:SetWidth(310-n)
        row.sub:SetWidth(310-n-(expiry and 106 or 0))
    end)
    rows.frame:SetPoint("TOPLEFT",12,-72)
    local close=Button(listFrame,"Close",110,24,function() listFrame:Hide() end); close:SetPoint("BOTTOMRIGHT",-12,10)
    local listClose=Button(listFrame,"x",20,20,function() listFrame:Hide() end)
    listClose:SetPoint("TOPRIGHT",-8,-7)
    listClose:SetFrameLevel(listFrame:GetFrameLevel()+10)
    local noMessages=Text(listFrame,12,C.dim,"CENTER")
    noMessages:SetPoint("TOP",0,-72)
    filter=Button(listFrame,"All mail",110,24,function()
        textOnly=not textOnly
        refreshList()
    end)
    filter:SetPoint("BOTTOMLEFT",12,10)
    refreshList=function()
        local data=R.Headers(textOnly)
        local query=search and search:GetText() or ""
        if query~="" then
            local matcher=ns.MailSearchMatcher(query,true)
            local matches={}
            for _,h in ipairs(data) do if R.MatchesSearch(h,query,matcher) then matches[#matches+1]=h end end
            data=matches
        end
        rows:SetData(data,true)
        title:SetText(textOnly and "Text-only mail" or "All mail")
        filter.text:SetText(textOnly and "All mail" or "Text only")
        noMessages:SetText(query~="" and "No matching mail." or (textOnly and "No text-only mail." or "Inbox is empty."))
        noMessages:SetShown(#data==0)
    end
    ns.On("SEND_RECIPIENTS",function() if listFrame:IsVisible() then refreshList() end end)
    ns.On("MAIL_REVIEW_READY",function() if not R.current and open() then nextMail() end end)
    ns.On("MAIL_CLOSED",function() chooseCOD(nil); review:Hide(); listFrame:Hide() end)
    local events=CreateFrame("Frame")
    events:RegisterEvent("MAIL_INBOX_UPDATE")
    events:SetScript("OnEvent",function()
        if ns.db and ns.db.craftOnly then return end
        ns.Fire("MAIL_MESSAGE_COUNT")
        if listFrame:IsVisible() then refreshList() end
    end)
    return {Open=function()
        if ns.db and ns.db.craftOnly then return end
        if R.current then ns.ShowDialog(review); return end
        if ns.S.run or (ns.Send and ns.Send.Busy()) or R.deleting then return end
        if R.queue and #R.queue>0 then nextMail(); if R.current then return end end
        R.UnreadTextCount()
        local hasValuedNotice=false
        for _,h in ipairs(R.Headers(false)) do
            if R.IsUnreadMessage(h) and hasValue(h) then hasValuedNotice=true; break end
        end
        textOnly=not hasValuedNotice and R.TextCount()>0
        if search then search:SetText("") end
        refreshList(); ns.ShowDialog(listFrame)
    end}
end

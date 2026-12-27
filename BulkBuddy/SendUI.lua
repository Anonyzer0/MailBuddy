-- MailBuddy / SendUI.lua
local ADDON, ns = ...
local M=ns.Send
local X={}
ns.SendUI=X
local floor,min,max=math.floor,math.min,math.max
local function trim(s) return (s or ""):match("^%s*(.-)%s*$") end

local recipientColors=M.RecipientColors

local media="Interface\\AddOns\\"..ADDON.."\\Media\\favorite-"
local function markerTexture(shape,filled)
    local prefix=shape=="Star" and "" or shape:lower().."-"
    return media..prefix..(filled and "filled" or "outline")
end
local categoryArt={Alt="social",Friend="social",Guild="social",Important="important",Banker="banker",
    Alchemist="alchemist",Blacksmith="blacksmith",Leatherworker="leatherworker",Engineer="engineer",
    Enchanter="enchanter",Tailor="tailor"}
local function categoryTexture(kind)
    local key=categoryArt[kind]
    return key and ("Interface\\AddOns\\"..ADDON.."\\Media\\category-"..key) or nil
end
local function kindWidth(kind)
    if not kind then return 6 end
    return #kind>7 and 90 or 60
end

local function RecipientStyle(to, Text, Button, C, toggle)
    local kindLabel=Text(to,11,C.dim,"RIGHT")
    kindLabel:SetPoint("RIGHT",-6,0)
    kindLabel:Hide()
    local star=Button(to,"",20,20,toggle)
    star:SetPoint("LEFT",2,0)
    star:SetFrameLevel(to:GetFrameLevel()+2)
    star:EnableMouse(true)
    star:RegisterForClicks("LeftButtonUp","RightButtonUp")
    star:HookScript("OnEnter",function()
        if not GameTooltip then return end
        GameTooltip:SetOwner(star,"ANCHOR_RIGHT")
        GameTooltip:AddLine("Right-click: more options")
        GameTooltip:Show()
    end)
    star:HookScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
    local icon=star:CreateTexture(nil,"ARTWORK")
    icon:SetSize(14,14)
    icon:SetPoint("CENTER")
    local previousKind,initialized
    return function(kind)
        if not initialized or previousKind~=kind then
            local color=recipientColors[kind] or C.text
            to:SetTextColor(unpack(color))
            kindLabel:SetText(kind or "")
            kindLabel:SetTextColor(unpack(color))
            kindLabel:SetShown(kind~=nil)
            local pos=to:GetCursorPosition()
            to:SetTextInsets(26,kindWidth(kind),0,0)
            if to:HasFocus() then to:SetCursorPosition(pos) end
            previousKind,initialized=kind,true
        end
        local name=to:GetText()
        local favorite=M.IsFavorite(name)
        local _,shape,iconColor=M.GetRecipientOptions(name)
        local active=trim(name)~="" and not (ns.IsCurrentCharacter and ns.IsCurrentCharacter(name)) and not M.Busy() and not ns.S.run
        star:SetActive(active)
        icon:SetTexture(markerTexture(shape,favorite))
        icon:SetVertexColor(unpack((favorite or active) and (recipientColors[iconColor] or recipientColors[kind] or C.text) or C.dim))
    end
end

local function ColorHex(color)
    return ("|cff%02x%02x%02x"):format(floor(color[1]*255+0.5),floor(color[2]*255+0.5),floor(color[3]*255+0.5))
end

local function BuildConfirmation(parent,V)
    local Text,Button,Box,List,IconButton,C,Money=V.Text,V.Button,V.Box,V.List,V.IconButton,V.C,V.MoneyText
    local confirm=CreateFrame("Frame",nil,parent)
    confirm:SetSize(356,392)
    if not ns.RestoreWindowPosition(confirm,"sendConfirmPosition") then
        confirm:SetPoint("CENTER",UIParent,"CENTER",0,0)
    end
    confirm:SetFrameStrata("FULLSCREEN_DIALOG"); confirm:EnableMouse(true)
    Box(confirm,C.bg,C.border); confirm:Hide()
    ns.RegisterDialog(confirm,function() confirm.plan=nil; confirm:Hide() end)
    confirm:HookScript("OnHide",function() confirm.plan=nil end)
    confirm:SetMovable(true); confirm:SetClampedToScreen(true)
    local drag=CreateFrame("Frame",nil,confirm)
    drag:SetPoint("TOPLEFT",0,0); drag:SetPoint("TOPRIGHT",0,0); drag:SetHeight(32)
    drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    local start,stop=ns.WindowDrag(confirm,"sendConfirmPosition")
    drag:SetScript("OnDragStart",start)
    drag:SetScript("OnDragStop",stop)
    local h=Text(drag,15,C.gold,"CENTER"); h:SetPoint("TOP",0,-12); h:SetText("Confirm shipment")
    local details=Text(confirm,12,C.text); details:SetPoint("TOPLEFT",12,-40); details:SetWidth(332); details:SetWordWrap(true)
    local lines=List(confirm,6,26,332,function(row)
        row.icon=IconButton(row,21)
        row.icon:SetPoint("LEFT",1,0)
        row.icon.tip=function(s)
            if not row.entry or not row.entry.link then return end
            GameTooltip:SetOwner(s,"ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink,GameTooltip,row.entry.link)
            GameTooltip:Show()
        end
        row.t=Text(row,12,C.text)
        row.t:SetPoint("RIGHT",-3,0); row.t:SetWordWrap(false)
    end,function(row,entry)
        row.entry=entry
        row.icon:SetShown(entry.item==true)
        if entry.item then row.icon.icon:SetTexture(entry.icon or ns.ItemIcon(entry.id)) end
        row.t:ClearAllPoints()
        row.t:SetPoint("LEFT",entry.item and 27 or 3,0)
        row.t:SetPoint("RIGHT",-3,0)
        row.t:SetText(entry.text)
    end)
    lines.frame:SetPoint("TOPLEFT",12,-119)
    local messageLabel=Text(confirm,11,C.dim)
    messageLabel:SetPoint("TOPLEFT",12,-282); messageLabel:SetText("Message in every mail")
    local messageBox=CreateFrame("Frame",nil,confirm)
    messageBox:SetSize(332,96); messageBox:SetPoint("TOPLEFT",12,-299)
    Box(messageBox,C.field,C.border)
    local scroll=CreateFrame("ScrollFrame",nil,messageBox)
    scroll:SetPoint("TOPLEFT",7,-6); scroll:SetPoint("BOTTOMRIGHT",-7,6)
    local child=CreateFrame("Frame",nil,scroll)
    child:SetSize(318,84); scroll:SetScrollChild(child)
    local message=Text(child,12,C.text)
    message:SetPoint("TOPLEFT",0,0); message:SetWidth(318); message:SetWordWrap(true)
    if V.Paper then V.Paper(messageBox,true,message) end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(_,delta)
        scroll:SetVerticalScroll(max(0,min(scroll:GetVerticalScrollRange(),scroll:GetVerticalScroll()-delta*28)))
    end)
    local cancel=Button(confirm,"Cancel",110,26,function() confirm.plan=nil; confirm:Hide() end)
    cancel:SetPoint("BOTTOMLEFT",12,12)
    local go=Button(confirm,"Send shipment",158,26,function()
        local p=confirm.plan; confirm:Hide(); confirm.plan=nil
        if p then M.Start(p) end
    end)
    go:SetPoint("BOTTOMRIGHT",-12,12); go:SetPrimary()
    function confirm:Present(p,kind)
        if not ns.CloseDialogs(self) then return false end
        self.plan=p
        local color=recipientColors[kind] or C.text
        local desc=("To: %s%s|r\n%d mails   •   %d attachments   •   %d units\nPostage: %s"):format(ColorHex(color),p.recipient,#p.batches,p.attachments,p.units,Money(p.postage))
        if p.gold>0 then desc=desc.."\nGold sent once: "..Money(p.gold) end
        if p.cod>0 then desc=desc.."\nTotal COD: "..Money(p.cod).." (split between mails)" end
        details:SetText(desc)
        local data={}
        for _,item in ipairs(p.items) do
            data[#data+1]={item=true,id=item.id,icon=item.icon,link=item.link,text=item.count.." x "..item.name}
        end
        if p.cod>0 then
            for i,b in ipairs(p.batches) do data[#data+1]={text=("Mail %d COD: %s"):format(i,Money(b.cod))} end
        end
        lines:SetData(data)
        local hasMessage=p.body~=""
        messageLabel:SetShown(hasMessage); messageBox:SetShown(hasMessage)
        message:SetText(p.body)
        self:SetHeight(hasMessage and 437 or 320)
        self:Show()
        child:SetHeight(max(84,message:GetStringHeight()+2))
        scroll:SetVerticalScroll(0)
    end
    return confirm
end

-- Always show the whole selection, even if the top list is filtered.
-- Acknowledged items remain in the overview until a new shipment or Clear.
local function BuildShipOverview(parent,w,V,onDrop,onRemove,offset,rows)
    offset=offset or 0; rows=rows or 2
    local Text,List,IconButton,C=V.Text,V.List,V.IconButton,V.C
    local header=V.Header(parent,"Shipment")
    header:SetPoint("TOPLEFT",0,-284-offset); header:SetPoint("TOPRIGHT",0,-284-offset); header:SetHeight(18)
    header:EnableMouse(true); header:SetScript("OnReceiveDrag",onDrop)
    local function column(label,x,width)
        local t=Text(parent,10,C.dim,"RIGHT")
        t:SetPoint("TOPRIGHT",x,-305-offset); t:SetWidth(width); t:SetText(label)
    end
    column("SENT",-8,42); column("SELECTED",-57,56); column("BAGS",-119,44)
    local list=List(parent,rows,20,w,function(row)
        row.icon=IconButton(row,19); row.icon:SetPoint("LEFT",1,0)
        row.icon.tip=function(s)
            if not row.entry or not row.entry.link then return end
            GameTooltip:SetOwner(s,"ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink,GameTooltip,row.entry.link)
            GameTooltip:Show()
        end
        row.name=Text(row,12,C.text); row.name:SetPoint("LEFT",row.icon,"RIGHT",5,0)
        row.name:SetPoint("RIGHT",-167,0); row.name:SetWordWrap(false)
        row.bags=Text(row,12,C.text,"RIGHT"); row.bags:SetPoint("RIGHT",-113,0); row.bags:SetWidth(44)
        row.selected=Text(row,12,C.text,"RIGHT"); row.selected:SetPoint("RIGHT",-51,0); row.selected:SetWidth(56)
        row.sent=Text(row,12,C.good or C.text,"RIGHT"); row.sent:SetPoint("RIGHT",-2,0); row.sent:SetWidth(42)
    end,function(row,item)
        row.entry=item
        row.icon.icon:SetTexture(item.icon or ns.ItemIcon(item.id))
        row.name:SetText(item.name)
        row.bags:SetText(tostring(item.bags))
        row.selected:SetText(tostring(item.selected))
        row.sent:SetText(tostring(item.sent))
    end)
    list.frame:SetPoint("TOPLEFT",0,-320-offset)
    list.frame:EnableMouse(true); list.frame:SetScript("OnReceiveDrag",onDrop)
    for _,row in ipairs(list.rows) do
        row:SetScript("OnReceiveDrag",onDrop); row.icon:SetScript("OnReceiveDrag",onDrop)
        local function remove()
            if row.entry then onRemove(row.entry.key) end
        end
        row:SetScript("OnClick",remove); row.icon:SetScript("OnClick",remove)
    end
    local empty=Text(parent,11,C.dim); empty:SetPoint("TOPLEFT",2,-324-offset); empty:SetText("No items selected.")
    local function update(U,run,visibleRows)
        local data,seen={},{}
        local function add(item,count)
            local sent=U.sentItems[item.key] or 0
            local selected=U.selected[item.key] or 0
            if selected>0 or sent>0 then
                data[#data+1]={key=item.key,id=item.id,icon=item.icon,link=item.link,name=item.name,
                    bags=max(0,count-(run and sent or 0)),selected=selected,sent=sent}
                seen[item.key]=true
            end
        end
        for _,item in ipairs(U.items) do add(item,item.count) end
        for key,item in pairs(U.sentDetails) do if not seen[key] then add(item,0) end end
        table.sort(data,function(a,b) if a.name~=b.name then return a.name<b.name end return a.key<b.key end)
        if visibleRows~=list.n then list:SetVisibleRows(visibleRows) end
        list:SetData(data,true)
        empty:SetShown(#data==0)
    end
    return update,list.frame
end

-- Separate helper keeps the send page below WoW's closure upvalue limit.
local function BuildRecipientOptions(parent,V)
    local Text,Button,Box,C=V.Text,V.Button,V.Box,V.C
    local window=CreateFrame("Frame",nil,parent)
    window:SetSize(328,413)
    if not ns.RestoreWindowPosition(window,"recipientOptionsPosition") then
        window:SetPoint("CENTER",UIParent,"CENTER",0,0)
    end
    window:SetFrameStrata("FULLSCREEN_DIALOG"); window:EnableMouse(true)
    window:SetMovable(true); window:SetClampedToScreen(true)
    Box(window,C.bg,C.border); window:Hide()
    ns.RegisterDialog(window)
    local drag=CreateFrame("Frame",nil,window)
    drag:SetPoint("TOPLEFT",0,0); drag:SetPoint("TOPRIGHT",0,0); drag:SetHeight(32)
    drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    local start,stop=ns.WindowDrag(window,"recipientOptionsPosition")
    drag:SetScript("OnDragStart",start)
    drag:SetScript("OnDragStop",stop)
    local name=Text(drag,15,C.gold,"CENTER"); name:SetPoint("TOP",0,-10); name:SetWidth(264); name:SetWordWrap(false)
    local close=Button(window,"x",20,20,function() window:Hide() end)
    close:SetPoint("TOPRIGHT",-8,-7); close:SetFrameLevel(drag:GetFrameLevel()+2)
    local categoryLabel=Text(window,11,C.dim); categoryLabel:SetPoint("TOPLEFT",12,-34); categoryLabel:SetText("Category")
    local categories,shapes,colors={},{},{}
    local target,category,shape,iconColor
    local update
    for i,kind in ipairs(M.Categories) do
        local b=Button(window,kind,148,22,function() category=kind; update() end)
        b:SetPoint("TOPLEFT",12+((i-1)%2)*156,-50-floor((i-1)/2)*25)
        categories[kind]=b
    end
    local shapeLabel=Text(window,11,C.dim); shapeLabel:SetPoint("TOPLEFT",12,-229); shapeLabel:SetText("Shape")
    for i,kind in ipairs(M.Shapes) do
        local gap=8
        local width=(304-(#M.Shapes-1)*gap)/#M.Shapes
        local b=Button(window,"",width,30,function() shape=kind; update() end)
        b:SetPoint("TOPLEFT",12+(i-1)*(width+gap),-245)
        b.shape=kind
        b.icon=b:CreateTexture(nil,"ARTWORK"); b.icon:SetSize(18,18); b.icon:SetPoint("CENTER")
        b.icon:SetTexture(markerTexture(kind,true)); b.icon:SetVertexColor(unpack(recipientColors.Alt))
        b:HookScript("OnEnter",function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:AddLine(kind); GameTooltip:Show()
        end)
        b:HookScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        shapes[kind]=b
    end
    local colorLabel=Text(window,11,C.dim); colorLabel:SetPoint("TOPLEFT",12,-282); colorLabel:SetText("Icon color")
    local autoColor=Button(window,"Auto",40,18,function() iconColor=nil; update() end)
    autoColor:SetPoint("TOPLEFT",12,-297)
    autoColor:HookScript("OnEnter",function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:AddLine("Follow category color"); GameTooltip:Show()
    end)
    autoColor:HookScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
    for i,kind in ipairs(M.IconColors) do
        local b=Button(window,"",18,18,function() iconColor=kind; update() end)
        b:SetPoint("TOPLEFT",56+(i-1)*22,-297)
        b.iconColor=kind
        b.swatch=b:CreateTexture(nil,"ARTWORK")
        b.swatch:SetSize(12,12); b.swatch:SetPoint("CENTER")
        b.swatch:SetColorTexture(unpack(recipientColors[kind]))
        b:HookScript("OnEnter",function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self,"ANCHOR_TOP"); GameTooltip:AddLine(kind); GameTooltip:Show()
        end)
        b:HookScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        colors[kind]=b
    end
    local previewLabel=Text(window,11,C.dim); previewLabel:SetPoint("TOPLEFT",12,-330); previewLabel:SetText("Preview")
    local preview=CreateFrame("Frame",nil,window)
    preview:SetPoint("TOPLEFT",12,-345); preview:SetSize(304,24); Box(preview,C.field,C.border)
    local marker=preview:CreateTexture(nil,"ARTWORK"); marker:SetSize(14,14); marker:SetPoint("LEFT",6,0)
    marker:SetVertexColor(unpack(recipientColors.Alt))
    local previewName=Text(preview,12,C.text); previewName:SetPoint("LEFT",26,0); previewName:SetWordWrap(false)
    local previewKind=Text(preview,11,C.dim,"RIGHT"); previewKind:SetPoint("RIGHT",-7,0)
    local previewCategoryIcon=preview:CreateTexture(nil,"ARTWORK")
    previewCategoryIcon:SetSize(14,14); previewCategoryIcon:SetPoint("RIGHT",-7,0)
    previewCategoryIcon:Hide()
    previewName:SetPoint("RIGHT",previewKind,"LEFT",-5,0)
    local cancel=Button(window,"Cancel",90,26,function() window:Hide() end)
    cancel:SetPoint("BOTTOMLEFT",12,10)
    local remove=Button(window,"Remove favorite",108,26,function()
        if target and not M.Busy() and not ns.S.run and M.RemoveFavorite(target) then window:Hide() end
    end)
    remove:SetPoint("BOTTOM",0,10)
    local save=Button(window,"Save",90,26,function()
        if target and not M.Busy() and not ns.S.run then
            if M.SaveRecipientOptions(target,category,shape,iconColor) then window:Hide() end
        end
    end)
    save:SetPoint("BOTTOMRIGHT",-12,10); save:SetPrimary()
    local function selected(b,which,color)
        b.baseBorder=which and C.accent or C.border
        for _,edge in ipairs(b.edges or {}) do edge:SetColorTexture(unpack(b.baseBorder)) end
        b.text:SetTextColor(unpack(color or C.text))
    end
    update=function()
        for kind,b in pairs(categories) do
            selected(b,category==kind,recipientColors[kind] or C.text)
        end
        local kind=category~="Automatic" and category or M.AutomaticRecipientKind(target)
        local color=recipientColors[kind] or C.text
        local markerColor=recipientColors[iconColor] or color
        for kind,b in pairs(shapes) do
            selected(b,shape==kind,C.text)
            b.icon:SetVertexColor(unpack(markerColor))
        end
        selected(autoColor,iconColor==nil,C.text)
        for key,b in pairs(colors) do selected(b,iconColor==key,C.text) end
        name:SetText(target)
        remove:SetActive(M.IsFavorite(target))
        if M.IsFavorite(target) and C.bad then remove.text:SetTextColor(unpack(C.bad)) end
        previewName:SetText(target); previewName:SetTextColor(unpack(color))
        previewKind:SetText(kind or ""); previewKind:SetTextColor(unpack(color))
        local mode=M.CategoryDisplay()
        local art=mode=="Icon" and categoryTexture(kind)
        local textShown=mode=="Shown" and kind~=nil
        previewKind:SetShown(textShown)
        previewCategoryIcon:SetTexture(art or nil); previewCategoryIcon:SetVertexColor(unpack(color))
        previewCategoryIcon:SetShown(not not art)
        previewName:ClearAllPoints(); previewName:SetPoint("LEFT",26,0)
        if textShown then previewName:SetPoint("RIGHT",previewKind,"LEFT",-5,0)
        elseif art then previewName:SetPoint("RIGHT",previewCategoryIcon,"LEFT",-5,0)
        else previewName:SetPoint("RIGHT",preview,"RIGHT",-7,0) end
        marker:SetTexture(markerTexture(shape,true))
        marker:SetVertexColor(unpack(markerColor))
    end
    function window:Present(recipient)
        target=trim(recipient)
        if target=="" or (ns.IsCurrentCharacter and ns.IsCurrentCharacter(target)) then return end
        if not ns.CloseDialogs(window) then return end
        category,shape,iconColor=M.GetRecipientOptions(target)
        update()
        window:Show()
    end
    return window
end

function X.Build(parent, w, V)
    local Money=V.MoneyText
    local Text,Edit,Button,Box,Header,List,IconButton,C = V.Text,V.Edit,V.Button,V.Box,V.Header,V.List,V.IconButton,V.C
    local f=CreateFrame("Frame",nil,parent)
    local extra=max(0,(V.Height or 450)-450)
    local bagRows=4+floor(extra*0.65/26)
    local bagExtra=(bagRows-4)*26
    -- Use the space above the fixed footer, not a fixed two-row preview.
    local shipSpace=(V.Height or 450)-62-320-bagExtra
    local shipRows=max(2,min(4,floor(shipSpace/20)))
    f:SetSize(w,V.Height or 450)
    f:Hide()
    local U={frame=f,items={},selected={},pinned={},sentItems={},sentDetails={},mode="gold",autoSubject=true,codAvailable=M.CODAvailable()}
    local render, totals, buttons, suggestions, redraw
    local function clearPins(key)
        for slot,st in pairs(U.pinned) do if st.key==key then U.pinned[slot]=nil end end
    end
    local function dropStack()
        if U.dropPending or M.Busy() or ns.S.run or not GetCursorInfo or not ClearCursor then return end
        local kind,id,link=GetCursorInfo()
        if kind~="item" or type(id)~="number" then return end
        local before=M.Inventory()
        local token={}; U.dropPending=token
        ClearCursor()
        local function settle(attempt)
            if U.dropPending~=token then return end
            local after=M.Inventory()
            local st=M.DroppedStack(before,after,id,link)
            if not st and attempt<5 then C_Timer.After(0.1,function() settle(attempt+1) end); return end
            U.dropPending=nil
            U.items=after
            if st then
                local slot=M.StackSlot(st)
                if not U.pinned[slot] then
                    local total=0
                    for _,item in ipairs(after) do if item.key==st.key then total=item.count; break end end
                    U.pinned[slot]=st
                    U.selected[st.key]=min(total,(U.selected[st.key] or 0)+st.count)
                end
                M.status=""
            else M.status="Could not identify that bag stack. Drag a whole stack from your bags." end
            render(false)
        end
        C_Timer.After(0.1,function() settle(1) end)
    end
    local function label(text,x,y)
        local l=Text(f,12,C.dim)
        l:SetPoint("TOPLEFT",x,y)
        l:SetText(text)
        return l
    end
    label("To",0,-6)
    local to=Edit(f,w-48,24,false,80)
    to:SetPoint("TOPRIGHT",0,0)
    to:SetBlinkSpeed(0.5)
    local recipientKind
    local options,openOptions
    local setRecipientStyle
    setRecipientStyle=RecipientStyle(to,Text,Button,C,function(_,mouseButton)
        if M.Busy() or ns.S.run or trim(to:GetText())=="" then return end
        if mouseButton=="RightButton" then
            openOptions(to:GetText())
            return
        end
        M.ToggleFavorite(to:GetText())
        setRecipientStyle(recipientKind)
        if to:HasFocus() then suggestions(true) end
    end)
    local function updateRecipientStyle(kind)
        recipientKind=kind
        setRecipientStyle(kind)
    end
    label("Subject",0,-36)
    local subject=Edit(f,w-48,24,false,64)
    subject:SetPoint("TOPRIGHT",0,-30)
    subject:SetTextInsets(5,5,0,0)
    local subjectHint=Text(subject,11,C.dim)
    subjectHint:SetPoint("LEFT",5,0)
    subjectHint:SetText("Automatic subject")
    local tabs=CreateFrame("Frame",nil,f)
    tabs:SetPoint("TOPLEFT",0,-62); tabs:SetSize(w,22)
    local itemTab,messageTab
    local pane=CreateFrame("Frame",nil,f)
    pane:SetPoint("TOPLEFT",0,-90); pane:SetSize(w,148+bagExtra)
    local messagePane=CreateFrame("Frame",nil,f)
    messagePane:SetPoint("TOPLEFT",0,-90); messagePane:SetSize(w,148+bagExtra); messagePane:Hide()
    local function showMessage(v)
        pane:SetShown(not v); messagePane:SetShown(v)
        itemTab.text:SetTextColor(unpack(v and C.dim or C.gold))
        messageTab.text:SetTextColor(unpack(v and C.gold or C.dim))
        if V.MarkTab then V.MarkTab(itemTab,not v); V.MarkTab(messageTab,v) end
    end
    itemTab=Button(tabs,"Items",76,22,function() showMessage(false) end)
    itemTab:SetPoint("LEFT",0,0)
    messageTab=Button(tabs,"Message",80,22,function() showMessage(true) end)
    messageTab:SetPoint("LEFT",itemTab,"RIGHT",4,0)
    if V.MarkTab then V.MarkTab(itemTab,true); V.MarkTab(messageTab,false) end
    local note=Text(messagePane,11,C.dim)
    note:SetPoint("TOPLEFT",0,0); note:SetText("This message is included in every mail.")
    -- A fixed backdrop stays tall even when the multiline edit box
    -- auto-sizes itself to a single line of text.
    local bodyBox=CreateFrame("Frame",nil,messagePane)
    bodyBox:SetSize(w,125+bagExtra); bodyBox:SetPoint("TOPLEFT",0,-23)
    Box(bodyBox,C.field,C.border)
    local bodyScroll=CreateFrame("ScrollFrame",nil,bodyBox)
    bodyScroll:SetPoint("TOPLEFT",2,-2); bodyScroll:SetPoint("BOTTOMRIGHT",-2,2)
    local body=Edit(bodyScroll,w-4,121+bagExtra,false,500)
    body:SetPoint("TOPLEFT",0,0)
    body:SetMultiLine(true)
    body:SetTextInsets(7,7,6,6)
    if body.bgTex then body.bgTex:Hide() end
    for _,edge in ipairs(body.edges or {}) do edge:Hide() end
    body.mbNativeRole="flat"
    if body.mbNativeBorder then body.mbNativeBorder:Hide() end
    if V.Paper then V.Paper(bodyBox,true,body) end
    bodyScroll:SetScrollChild(body)
    bodyScroll:EnableMouseWheel(true)
    bodyScroll:SetScript("OnMouseWheel",function(_,delta)
        bodyScroll:SetVerticalScroll(max(0,min(bodyScroll:GetVerticalScrollRange(),bodyScroll:GetVerticalScroll()-delta*28)))
    end)
    body:HookScript("OnCursorChanged",function(_,x,y,_,lineHeight)
        if type(y)~="number" or type(lineHeight)~="number" then return end
        local pos=bodyScroll:GetVerticalScroll()
        local top=-y
        local bottom=top+lineHeight
        local height=bodyScroll:GetHeight()
        if top<pos then pos=top elseif bottom>pos+height then pos=bottom-height end
        bodyScroll:SetVerticalScroll(max(0,min(bodyScroll:GetVerticalScrollRange(),pos)))
    end)
    bodyScroll:EnableMouse(true)
    bodyScroll:SetScript("OnMouseDown",function() if not M.Busy() and not ns.S.run then body:SetFocus() end end)
    -- Multiline fields keep Enter for newlines, Escape releases focus.
    body:SetScript("OnEnterPressed",nil)
    local search=Edit(pane,w-100,24,false,80)
    search:SetPoint("TOPLEFT",0,0)
    search:SetTextInsets(6,23,0,0)
    local placeholder=Text(search,11,C.dim)
    placeholder:SetPoint("LEFT",6,0)
    placeholder:SetText("Search items or categories...")
    local clear=Button(search,"x",18,18,function() search:ClearFocus(); search:SetText("") end)
    clear:SetPoint("RIGHT",-3,0); clear:SetFrameLevel(search:GetFrameLevel()+2)
    clear:EnableMouse(true); clear:RegisterForClicks("LeftButtonUp"); clear:Hide()
    local selectAll=Button(pane,"Select all",94,24,function()
        if M.Busy() or ns.S.run then return end
        local match=ns.MailSearchMatcher(search:GetText())
        for _,item in ipairs(U.items) do if match(item) then U.selected[item.key]=item.count end end
        render(false)
    end)
    selectAll:SetPoint("TOPRIGHT",0,0)
    local listHead=Text(pane,10,C.dim)
    listHead:SetPoint("TOPLEFT",26,-29); listHead:SetText("NAME")
    local qtyHead=Text(pane,10,C.dim)
    qtyHead:SetPoint("TOPRIGHT",-36,-29); qtyHead:SetText("QUANTITY")
    local list=List(pane,bagRows,26,w,function(r)
        r.icon=IconButton(r,21)
        r.icon:SetPoint("LEFT",1,0)
        r.icon.tip=function(s)
            if not r.item then return end
            GameTooltip:SetOwner(s,"ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink,GameTooltip,r.item.link)
            GameTooltip:Show()
        end
        r.name=Text(r,12,C.text)
        r.name:SetPoint("LEFT",r.icon,"RIGHT",5,0)
        r.name:SetWordWrap(false)
        if V.Paper then V.Paper(r,false,r.name) end
        r.max=Button(r,"Max",32,21,function()
            if not r.item or M.Busy() or ns.S.run then return end
            U.selected[r.item.key]=r.item.count
            r.qty:ClearFocus(); r.qty:SetText(tostring(r.item.count)); totals()
        end)
        r.max:SetPoint("RIGHT",0,0)
        r.qty=Edit(r,46,21,true,7)
        r.qty:SetPoint("RIGHT",r.max,"LEFT",-3,0)
        r.qty:SetJustifyH("CENTER")
        r.name:SetPoint("RIGHT",r.qty,"LEFT",-5,0)
        r.qty:SetScript("OnTextChanged",function(s,user)
            if user and r.item and not M.Busy() and not ns.S.run then
                local n=max(0,min(r.item.count,floor(tonumber(s:GetText()) or 0)))
                clearPins(r.item.key)
                U.selected[r.item.key]=n
                totals()
            end
        end)
        r.qty.commit=function(s)
            if r.item then s:SetText(tostring(U.selected[r.item.key] or 0)) end
        end
        local function addStack()
            if not r.item or M.Busy() or ns.S.run or U.dropPending then return end
            if GetCursorInfo and GetCursorInfo()=="item" then return end
            if not ns.CloseDialogs() then return end
            local item=r.item
            local count=M.NextStackQuantity(item,U.selected[item.key],U.pinned)
            U.selected[item.key]=count
            r.qty:ClearFocus()
            r.qty:SetText(tostring(count))
            totals()
        end
        r:RegisterForClicks("LeftButtonUp")
        r.icon:RegisterForClicks("LeftButtonUp")
        r:SetScript("OnClick",addStack)
        r.icon:SetScript("OnClick",addStack)
    end,function(r,item)
        if r.item~=item then r.qty:ClearFocus() end
        r.item=item
        r.icon.icon:SetTexture(item.icon or ns.ItemIcon(item.id))
        r.name:SetText(item.count.." x "..item.name)
        if not r.qty:HasFocus() then r.qty:SetText(tostring(U.selected[item.key] or 0)) end
        local active=not M.Busy() and not ns.S.run
        r.qty:SetEnabled(active); r.max:SetActive(active)
    end)
    list.frame:SetPoint("TOPLEFT",0,-44)
    list.frame:EnableMouse(true); list.frame:SetScript("OnReceiveDrag",dropStack)
    for _,row in ipairs(list.rows) do
        row:SetScript("OnReceiveDrag",dropStack); row.icon:SetScript("OnReceiveDrag",dropStack)
    end
    local noMatches=Text(pane,12,C.dim)
    noMatches:SetPoint("TOP",list.frame,"TOP",0,-24); noMatches:SetText("No mailable items match."); noMatches:Hide()

    -- Gold and COD are mutually exclusive. Values are a shipment total.
    local moneyLabel=label("Send gold",0,-242-bagExtra)
    local goldMode,codMode
    goldMode=Button(f,"Gold",46,22,function()
        if not M.Busy() and not ns.S.run then U.mode="gold"; totals() end
    end)
    goldMode:SetPoint("TOPLEFT",0,-258-bagExtra)
    codMode=Button(f,"COD",44,22,function()
        if U.codAvailable and not M.Busy() and not ns.S.run then U.mode="cod"; totals() end
    end)
    codMode:SetPoint("LEFT",goldMode,"RIGHT",3,0)
    local function coin(field,kind)
        local icon=field:CreateTexture(nil,"ARTWORK")
        icon:SetSize(12,12)
        icon:SetPoint("LEFT",field,"RIGHT",2,0)
        icon:SetTexture("Interface\\MoneyFrame\\UI-"..kind.."Icon")
        return icon
    end
    local g=Edit(f,47,22,true,4); g:SetPoint("TOPLEFT",105,-258-bagExtra)
    local gl=coin(g,"Gold")
    local s=Edit(f,26,22,true,2); s:SetPoint("LEFT",gl,"RIGHT",4,0)
    local sl=coin(s,"Silver")
    local c=Edit(f,26,22,true,2); c:SetPoint("LEFT",sl,"RIGHT",4,0)
    coin(c,"Copper")
    for _,e in ipairs({g,s,c}) do e:SetJustifyH("CENTER"); e:SetText("0") end
    local function removeShipmentItem(key)
        if M.Busy() or ns.S.run or U.dropPending then return end
        if GetCursorInfo and GetCursorInfo()=="item" then return end
        if not ns.CloseDialogs() then return end
        U.selected[key]=nil
        clearPins(key)
        -- Dismiss only this row's displayed history; actual sent mail is unchanged.
        U.sentItems[key]=nil; U.sentDetails[key]=nil
        for _,r in ipairs(list.rows) do
            if r.item and r.item.key==key then r.qty:ClearFocus() end
        end
        render(false)
    end
    local updateOverview,shipFrame=BuildShipOverview(f,w,V,dropStack,removeShipmentItem,bagExtra,shipRows)
    local postage=Text(f,12,C.gold)
    local shipmentCount=Text(f,11,C.dim)
    shipmentCount:Hide()
    local status=Text(f,11,C.dim)
    status:SetPoint("TOPLEFT",shipFrame,"BOTTOMLEFT",0,-5); status:SetWidth(w); status:SetWordWrap(true)
    local progress=CreateFrame("Frame",nil,f)
    progress:SetSize(w,14); progress:SetPoint("BOTTOMLEFT",0,31)
    postage:SetPoint("BOTTOMRIGHT",progress,"TOPRIGHT",0,4)
    shipmentCount:SetPoint("BOTTOMLEFT",progress,"TOPLEFT",0,4)
    Box(progress,C.field,C.border)
    local fill=progress:CreateTexture(nil,"ARTWORK")
    fill:SetPoint("TOPLEFT",1,-1); fill:SetPoint("BOTTOMLEFT",1,1); fill:SetWidth(1)
    fill:SetColorTexture(C.accent[1],C.accent[2],C.accent[3],0.5)
    local progressText=Text(progress,10,C.text,"CENTER"); progressText:SetPoint("CENTER")
    progress:Hide()
    local send=Button(f,"Send mails",130,26,function() U:Confirm() end); send:SetPoint("BOTTOM",0,0); send:SetPrimary()
    local reset=Button(f,"Clear",84,26,function()
        if not M.Busy() and not ns.S.run and ns.CloseDialogs() then U:ClearDraft(true) end
    end)
    reset:SetPoint("BOTTOMLEFT",0,0)
    local stop=Button(f,"Stop",84,26,function() M.Stop() end); stop:SetPoint("BOTTOMRIGHT",0,0)
    local function form()
        return {recipient=to:GetText(),subject=U.autoSubject and "" or subject:GetText(),
            body=body:GetText(),mode=U.mode,money=(tonumber(g:GetText()) or 0)*10000+(tonumber(s:GetText()) or 0)*100+(tonumber(c:GetText()) or 0)}
    end

    local dropdown=CreateFrame("Frame",nil,f)
    dropdown:SetFrameStrata("DIALOG")
    dropdown:SetFrameLevel(to:GetFrameLevel()+20)
    dropdown:SetPoint("TOPLEFT",to,"BOTTOMLEFT",0,-2)
    Box(dropdown,C.bg,C.accent); dropdown:Hide()
    ns.RegisterDialog(dropdown,function() to:ClearFocus(); dropdown:Hide() end)
    local recipientList
    recipientList=List(dropdown,6,22,w-48,function(row)
        local b=Button(row,"",w-54,22,function(b,mouseButton)
            if b.suggestion and not M.Busy() and not ns.S.run then
                if mouseButton=="RightButton" then
                    openOptions(b.suggestion)
                    return
                end
                local name,kind=b.suggestion,b.kind
                to:SetText(name); updateRecipientStyle(kind)
                to:ClearFocus(); dropdown:Hide(); subject:SetFocus(); totals()
            end
        end)
        b:SetPoint("TOPLEFT",0,0)
        b:RegisterForClicks("LeftButtonUp","RightButtonUp")
        b:EnableMouseWheel(true)
        b:SetScript("OnMouseWheel",function(_,delta)
            recipientList.offset=recipientList.offset-delta
            recipientList:Update()
        end)
        b.favoriteIcon=b:CreateTexture(nil,"ARTWORK")
        b.favoriteIcon:SetSize(12,12)
        b.favoriteIcon:SetPoint("LEFT",5,0)
        b.favoriteIcon:SetTexture(markerTexture("Star",true))
        b.favoriteIcon:SetVertexColor(unpack(recipientColors.Alt))
        b.kindLabel=Text(b,11,C.dim,"RIGHT")
        b.kindLabel:SetPoint("RIGHT",-7,0)
        b.kindLabel:SetWidth(52)
        -- Every silhouette shares the same square and right inset, including !.
        local kindButton=CreateFrame("Button",nil,b)
        kindButton:SetSize(14,14); kindButton:SetPoint("RIGHT",-7,0)
        kindButton:SetFrameLevel(b:GetFrameLevel()+2)
        kindButton:RegisterForClicks("LeftButtonUp","RightButtonUp")
        kindButton:EnableMouseWheel(true)
        kindButton:SetScript("OnMouseWheel",function(_,delta)
            recipientList.offset=recipientList.offset-delta; recipientList:Update()
        end)
        kindButton:SetScript("OnClick",function(_,button)
            local handler=b:GetScript("OnClick")
            if handler then handler(b,button) end
        end)
        kindButton:SetScript("OnEnter",function(self)
            if GameTooltip and b.kind then
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:AddLine(b.kind); GameTooltip:Show()
            end
        end)
        kindButton:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        b.kindIcon=kindButton:CreateTexture(nil,"ARTWORK")
        b.kindIcon:SetAllPoints(kindButton)
        b.kindIconButton=kindButton
        kindButton:Hide()
        b.text:ClearAllPoints()
        b.text:SetPoint("LEFT",22,0)
        b.text:SetPoint("RIGHT",b.kindLabel,"LEFT",-5,0)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        row.choice=b
    end,function(row,r)
        local b=row.choice
        b.suggestion=r.name
        b.kind=M.SuggestionKind(r)
        local color=recipientColors[b.kind] or C.text
        b.text:SetText(r.name)
        b.text:SetTextColor(unpack(color))
        b.kindLabel:SetText(b.kind or "")
        b.kindLabel:SetTextColor(unpack(color))
        b.kindLabel:SetWidth(kindWidth(b.kind))
        local mode=M.CategoryDisplay()
        local showKind=mode=="Shown" and b.kind~=nil
        local art=mode=="Icon" and categoryTexture(b.kind)
        b.kindLabel:SetShown(showKind)
        b.kindIcon:SetTexture(art or nil)
        b.kindIcon:SetVertexColor(unpack(color))
        b.kindIconButton:SetShown(not not art)
        b.text:ClearAllPoints()
        b.text:SetPoint("LEFT",22,0)
        if showKind then b.text:SetPoint("RIGHT",b.kindLabel,"LEFT",-5,0)
        elseif art then b.text:SetPoint("RIGHT",b.kindIconButton,"LEFT",-5,0)
        else b.text:SetPoint("RIGHT",b,"RIGHT",-7,0) end
        local _,shape,iconColor=M.GetRecipientOptions(r.name)
        b.favoriteIcon:SetTexture(markerTexture(shape,true))
        b.favoriteIcon:SetVertexColor(unpack(recipientColors[iconColor] or color))
        b.favoriteIcon:SetShown(r.favorite==true)
    end)
    recipientList.frame:SetPoint("TOPLEFT",0,0)
    local quickList=false
    suggestions=function(openFavorites,userAction)
        quickList=openFavorites==true
        if M.Busy() or ns.S.run then dropdown:Hide(); return end
        if not to:HasFocus() then
            updateRecipientStyle(M.ExactRecipientKind(to:GetText()))
            dropdown:Hide(); return
        end
        -- A deliberate click or edit opens the recipient list as the next
        -- transient dialog. Passive updates must not dismiss other windows.
        if ns.HasDialog(dropdown) then
            if not userAction or not ns.CloseDialogs(dropdown) then dropdown:Hide(); return end
        end
        local results=M.Suggestions(to:GetText())
        updateRecipientStyle(M.ExactRecipientKind(to:GetText(),results))
        if openFavorites then
            local favorites=M.Suggestions("")
            if #favorites>0 then results=favorites end
        end
        local n=min(#results,recipientList.n)
        if n==0 then dropdown:Hide(); return end
        dropdown:SetSize(w-48,n*22)
        recipientList.frame:SetHeight(n*22)
        recipientList:SetData(results)
        dropdown:Show()
    end
    options=BuildRecipientOptions(parent,V)
    openOptions=function(name)
        if M.Busy() or ns.S.run or trim(name)=="" then return end
        to:ClearFocus(); dropdown:Hide()
        options:Present(name)
    end
    to:SetScript("OnTextChanged",function(_,user)
        if user then suggestions(false,true); totals()
        else updateRecipientStyle(M.ExactRecipientKind(to:GetText())) end
    end)
    to:HookScript("OnEditFocusGained",function() suggestions(true,true) end)
    to:HookScript("OnMouseUp",function(_,button)
        if button=="LeftButton" and to:HasFocus() and (ns.HasDialog(dropdown) or not dropdown:IsShown()) then suggestions(true,true) end
    end)
    -- Keep the dropdown alive while clicking or dragging its scroll track.
    to:HookScript("OnEditFocusLost",function()
        C_Timer.After(0.15,function()
            if not to:HasFocus() and not (MouseIsOver and MouseIsOver(dropdown)) then dropdown:Hide() end
        end)
    end)
    dropdown:SetScript("OnUpdate",function()
        if not to:HasFocus() and MouseIsOver and not MouseIsOver(dropdown) then dropdown:Hide() end
    end)
    to:SetScript("OnEnterPressed",function() to:ClearFocus(); dropdown:Hide(); subject:SetFocus() end)
    subject:SetScript("OnTextChanged",function(e,user)
        if user then U.autoSubject=trim(e:GetText())==""; totals() end
    end)
    search:SetScript("OnTextChanged",function(e)
        local empty=e:GetText()==""
        placeholder:SetShown(empty); clear:SetShown(not empty)
        render(true)
    end)
    if V.Suggestions then V.Suggestions(search,false) end
    for _,e in ipairs({g,s,c,body}) do e:SetScript("OnTextChanged",function(_,user) if user then totals() end end) end

    local wasLocked
    buttons=function()
        local locked=not not (M.Busy() or ns.S.run~=nil)
        local ready=M.run and M.run.phase=="ready"
        if wasLocked~=locked then
            for _,e in ipairs({to,subject,g,s,c,body}) do
                e:SetEnabled(not locked)
                if locked then e:ClearFocus() end
            end
            wasLocked=locked
        end
        for _,r in ipairs(list.rows) do
            r.qty:SetEnabled(not locked); r.max:SetActive(not locked)
            if locked then r.qty:ClearFocus() end
        end
        goldMode:SetActive(not locked); codMode:SetActive(not locked and U.codAvailable)
        goldMode.text:SetTextColor(unpack(U.mode=="gold" and C.gold or C.dim))
        codMode.text:SetTextColor(unpack(U.mode=="cod" and C.gold or C.dim))
        moneyLabel:SetText(U.mode=="cod" and "Total COD charge" or "Send gold (once)")
        selectAll:SetActive(not locked and #list.data>0)
        reset:SetActive(not locked)
        stop:SetActive(M.Active())
        send.text:SetText(ready and "Send next" or "Send mails")
        send:SetActive(ready or (not locked and U.plan and #U.plan.batches>0 and trim(to:GetText())~=""))
        local selected=false
        for _,n in pairs(U.selected) do if n>0 then selected=true; break end end
        if send.SetReady then send:SetReady(ready or (not locked and (selected or (U.plan and #U.plan.batches>0)))) end
        setRecipientStyle(recipientKind)
        if locked then dropdown:Hide(); options:Hide() end
    end
    totals=function()
        local p,err=M.Plan(U.items,U.selected,form(),M.Postage,U.pinned)
        U.plan=p
        local hasAttachments=p and p.attachments>0
        shipmentCount:SetShown(not not hasAttachments)
        shipmentCount:SetText(hasAttachments and ("%d Mails - %d Attachments"):format(#p.batches,p.attachments) or "")
        if U.autoSubject then
            local title=p and p.batches[1] and p.batches[1].subject or ""
            if subject:GetText()~=title then subject:SetText(title) end
        end
        subjectHint:SetShown(subject:GetText()=="")
        if p then
            postage:SetText("Postage "..Money(p.postage))
        else
            postage:SetText("")
        end
        local r=M.run
        local last=M.last
        if r then
            local n=#r.plan.batches
            progress:Show()
            fill:SetWidth(max(1,(w-2)*r.sent/max(1,n)))
            progressText:SetText(("%d / %d mails sent"):format(r.sent,n))
            postage:SetText("Postage "..Money(r.plan.postage))
        elseif last then
            progress:Show(); fill:SetWidth(max(1,(w-2)*last.sent/max(1,last.total)))
            progressText:SetText(("%d / %d mails sent"):format(last.sent,last.total))
            if last.sent>0 and (not p or #p.batches==0) then postage:SetText("Paid "..Money(last.postage)) end
        else progress:Hide() end
        local notice=(not r and err) or M.status or ""
        -- Keep actionable errors and manual/secure-send prompts, but remove
        -- redundant idle and routine progress text below the shipment.
        if notice=="Select items or enter a gold amount." or notice:match("^Preparing mail %d") or notice:match("^Sending mail %d")
            or notice:match("^%d+ / %d+ mails sent$") or notice:match("^Done: %d") then notice="" end
        status:SetText(notice)
        status:SetShown(notice~="")
        -- Reserve room only when there is an actionable message to display.
        local noticeSpace=notice~="" and (status:GetStringHeight()+5) or 0
        local visibleRows=max(1,min(shipRows,floor((shipSpace-noticeSpace)/20)))
        updateOverview(U,r,visibleRows)
        buttons()
    end
    render=function(resetOffset)
        local match=ns.MailSearchMatcher(search:GetText())
        local rows={}
        for _,item in ipairs(U.items) do if match(item) then rows[#rows+1]=item end end
        list:SetData(rows,not resetOffset); noMatches:SetShown(#rows==0)
        totals()
    end

    -- Sample only on relevant opens and explicit confirmation, not bag
    -- events or per-frame updates. Never convert a COD amount into sent gold.
    function U:CheckCOD()
        self.codAvailable=M.CODAvailable()
        codMode:SetShown(self.codAvailable)
        g:ClearAllPoints(); g:SetPoint("TOPLEFT",self.codAvailable and 105 or 54,-258-bagExtra)
        if not self.codAvailable and self.mode=="cod" and not M.Busy() then
            self.mode="gold"
            g:SetText("0"); s:SetText("0"); c:SetText("0")
            M.status="COD is unavailable. COD amount cleared."
        end
        totals()
    end
    function U:Refresh()
        if ns.db and ns.db.craftOnly then return end
        if U.dropPending then return end
        if M.Active() then totals(); return end
        U.items=M.Inventory()
        local by={}
        for _,item in ipairs(U.items) do by[item.key]=item.count end
        for key,n in pairs(U.selected) do
            if by[key] then U.selected[key]=min(n,by[key]) else U.selected[key]=nil end
        end
        render(false)
    end
    function U:ClearDraft(keepRecipient)
        U.selected={}; U.pinned={}; U.dropPending=nil; U.sentItems={}; U.sentDetails={}; U.autoSubject=true; U.mode="gold"
        if not M.Busy() then M.last=nil; M.status="" end
        if not keepRecipient then to:SetText(""); search:SetText("") end
        subject:SetText(""); body:SetText(""); g:SetText("0"); s:SetText("0"); c:SetText("0")
        showMessage(false); dropdown:Hide(); options:Hide(); U:Refresh()
    end
    function U:Reset()
        U.items={}; self:ClearDraft(false)
        self:CheckCOD()
    end

    function U:HasDraft()
        local draft=form()
        if draft.money>0 or trim(draft.body)~="" or trim(draft.subject)~="" then return true end
        for _,n in pairs(self.selected) do if n>0 then return true end end
        return false
    end
    function U:Reply(record)
        if M.Busy() or ns.S.run then return false end
        -- A reply is a new outgoing draft. Never carry item/gold selections
        -- or a previous message into it.
        self:Reset()
        to:SetText(record.sender)
        local title=record.subject or ""
        if not title:match("^%s*[Rr][Ee]:") then title="RE: "..title end
        U.autoSubject=false
        subject:SetText(title)
        showMessage(true)
        totals()
        body:SetFocus()
        return true
    end

    -- Confirm multiple units only; single-item, money-only and text-only
    -- shipments use the Send button as their confirmation.
    local confirm=BuildConfirmation(parent,V)
    function U:Confirm()
        if M.run and M.run.phase=="ready" then M.Next(); return end
        if M.Busy() or ns.S.run or self.dropPending then return end
        local wasCOD=self.mode=="cod"
        self:CheckCOD()
        if wasCOD and not self.codAvailable then return end
        self:Refresh()
        local p,err=M.Plan(self.items,self.selected,form(),M.Postage,self.pinned)
        if not p then M.status=err; totals(); return end
        if not ns.CloseDialogs() then return end
        local ok,why=M.Validate(p)
        if not ok then M.status=why; totals(); return end
        to:ClearFocus(); subject:ClearFocus(); body:ClearFocus(); dropdown:Hide()
        if p.units<=1 then M.Start(p); return end
        confirm:Present(p,M.ExactRecipientKind(p.recipient))
    end
    f:SetScript("OnShow",function() U:CheckCOD() end)
    f:SetScript("OnHide",function()
        dropdown:Hide(); confirm:Hide(); options:Hide()
        for _,e in ipairs({to,subject,search,g,s,c,body}) do e:ClearFocus() end
    end)
    ns.On("SEND_RECIPIENTS",function()
        if f:IsVisible() and to:HasFocus() and not M.Busy() and not ns.S.run then
            suggestions(quickList)
        else
            updateRecipientStyle(M.ExactRecipientKind(to:GetText()))
        end
    end)
    ns.On("SEND_STATE",function() totals() end)
    ns.On("SEND_STARTED",function(p)
        ns.CloseDialogs()
        U.sentItems={}; U.sentDetails={}
        for _,item in ipairs(p.items) do U.sentDetails[item.key]=item end
    end)
    ns.On("SEND_BATCH",function(batch)
        for _,a in ipairs(batch.attachments) do
            U.pinned[M.StackSlot(a)]=nil
            U.selected[a.key]=max(0,(U.selected[a.key] or 0)-a.count)
            U.sentItems[a.key]=(U.sentItems[a.key] or 0)+a.count
        end
        if batch.gold>0 or batch.cod>0 then
            local value=max(0,form().money-batch.gold-batch.cod)
            g:SetText(tostring(floor(value/10000))); s:SetText(tostring(floor(value/100)%100)); c:SetText(tostring(value%100))
        end
        totals()
    end)
    ns.On("SEND_DONE",function(result)
        if result and result.total>0 and result.sent==result.total and not M.unresolved then
            U:ClearDraft(true)
        else
            -- Preserve unsent selections and the message after a partial or
            -- failed shipment so the player can review and retry safely.
            if form().money==0 then U.mode="gold" end
            U:CheckCOD()
            U:Refresh()
        end
    end)
    ns.On("RUNSTATE",function() if not (ns.db and ns.db.craftOnly) then totals() end end)
    local events=CreateFrame("Frame")
    events:RegisterEvent("BAG_UPDATE_DELAYED")
    events:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    events:SetScript("OnEvent",function() if f:IsVisible() and not M.Active() then U:Refresh() end end)
    codMode:SetShown(U.codAvailable)
    if not U.codAvailable then g:ClearAllPoints(); g:SetPoint("TOPLEFT",54,-258-bagExtra) end
    showMessage(false)
    return U
end

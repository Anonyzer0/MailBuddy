-- MailBuddy appearance: optional UI integrations, independent window scale.
local _,ns=...
local A={}
ns.Appearance=A
A.Choices={"Auto","MailBuddy","EllesmereUI","ElvUI","Blizzard"}
local function color(t)
    if type(t)~="table" then return end
    local r,g,b,a=t.r or t[1],t.g or t[2],t.b or t[3],t.a or t[4]
    if type(r)=="number" and type(g)=="number" and type(b)=="number" then return {r,g,b,a} end
end
local function elv() return type(ElvUI)=="table" and ElvUI[1] end
function A.Active()
    local name=ns.db and ns.db.windowTheme or "MailBuddy"
    if name=="Auto" then
        if elv() then return "ElvUI" end
        if EllesmereUI then return "EllesmereUI" end
        return "MailBuddy"
    end
    if name=="ElvUI" and not elv() or name=="EllesmereUI" and not EllesmereUI then return "MailBuddy" end
    return name
end
function A.Font()
    local mode=A.Active()
    -- EUI Match theme uses the bundled font rather than calling foreign
    -- skin/font functions. Registered fonts are still selectable explicitly.
    if mode=="ElvUI" then
        local e=elv()
        return e.media and e.media.normFont
    end
    if mode=="Blizzard" then return "Fonts\\FRIZQT__.TTF" end
end
local function clone(c) return {c[1],c[2],c[3],c[4]} end
local function tint(c,f)
    return {math.min(1,c[1]*f),math.min(1,c[2]*f),math.min(1,c[3]*f),1}
end
function A.Palette(defaults)
    local p={}
    for k,c in pairs(defaults) do p[k]=clone(c) end
    local mode=A.Active()
    if mode=="ElvUI" then
        local e=elv(); local media=e.media or {}
        p.accent=color(media.rgbvaluecolor) or p.accent
        p.bg=color(media.backdropfadecolor) or color(media.backdropcolor) or p.bg
        p.border=color(media.bordercolor) or p.border
        p.panel=tint(p.bg,1.35); p.field=tint(p.bg,0.65)
    elseif mode=="EllesmereUI" then
        local e=EllesmereUI
        p.accent=color(e.ELLESMERE_GREEN) or p.accent
        -- Copy plain saved colors only; do not invoke external skin helpers.
        local bg
        local db=EllesmereUIDB
        if type(db)=="table" and db.blizzWindowBackground=="custom" then
            bg=color(db.blizzWindowModernDefault) or bg
        end
        p.bg=bg or {0.025,0.025,0.025,1}
        p.panel=tint(p.bg,1.35); p.field=tint(p.bg,0.65)
        if type(db)=="table" then p.border=color(db.blizzWindowBorderColor) or p.border end
    elseif mode=="Blizzard" then
        p.bg={0.105,0.10,0.09,1}; p.panel={0.16,0.145,0.12,1}
        p.field={0.045,0.04,0.035,1}; p.border={0.55,0.47,0.33,1}
        p.accent={1,0.76,0.19}; p.gold={1,0.82,0.22}
        p.text={0.94,0.90,0.82}; p.dim={0.66,0.62,0.54}
    end
    local opacity=ns.db and ns.db.windowOpacity
    if type(opacity)=="number" and opacity>=0 then p.bg[4]=math.max(0.25,math.min(1,opacity/100)) end
    p.bg[4]=p.bg[4] or 0.97
    return p
end
local roots=setmetatable({},{__mode="k"})
function A.RegisterRoot(frame)
    if not frame or not frame.SetScale then return end
    roots[frame]=true
    frame:SetScale(math.max(80,math.min(130,tonumber(ns.db and ns.db.windowScale) or 100))/100)
end
function A.Scale()
    local scale=math.max(80,math.min(130,tonumber(ns.db.windowScale) or 100))/100
    for frame in pairs(roots) do
        local old=frame.GetScale and frame:GetScale() or scale
        local points={}
        if frame.GetNumPoints and frame.GetPoint then
            for i=1,frame:GetNumPoints() do
                local point,relative,anchor,x,y=frame:GetPoint(i)
                points[#points+1]={point,relative,anchor,x,y}
            end
        end
        frame:SetScale(scale)
        -- Absolute screen anchors must not jump when local scale changes.
        if old~=scale and #points>0 then
            frame:ClearAllPoints()
            for _,p in ipairs(points) do
                local ratio=p[2]==UIParent and old/scale or 1
                frame:SetPoint(p[1],p[2],p[3],(p[4] or 0)*ratio,(p[5] or 0)*ratio)
            end
        end
    end
end

-- Native artwork is referenced from the installed client. No copied assets
-- or changes to Blizzard frames are needed to draw our own controls.
local native="Interface\\"
local function show(region,enabled)
    if region and region.SetShown then region:SetShown(enabled) end
end
local function texture(frame,sub)
    return frame:CreateTexture(nil,"BACKGROUND",nil,sub or 1)
end
local function makeFrameArt(frame)
    local art=texture(frame,1)
    art:SetAllPoints(frame)
    return art
end
local function nativeBorder(frame,role)
    if frame.mbNativeBorder then return frame.mbNativeBorder end
    if frame.mbNativeBorderUnavailable then return end
    if not CreateFrame then return end
    local ok,edge=pcall(CreateFrame,"Frame",nil,frame,"BackdropTemplate")
    if not ok or not edge or not edge.SetBackdrop then frame.mbNativeBorderUnavailable=true; if ok and edge and edge.Hide then edge:Hide() end; return end
    local size=(role=="window") and 11 or 8
    local path=(role=="window") and "DialogFrame\\UI-DialogBox-Gold-Border" or "Tooltips\\UI-Tooltip-Border"
    edge:SetAllPoints(frame)
    if edge.EnableMouse then edge:EnableMouse(false) end
    if edge.SetFrameLevel and frame.GetFrameLevel then edge:SetFrameLevel(frame:GetFrameLevel()+1) end
    local applied=pcall(edge.SetBackdrop,edge,{edgeFile=native..path,edgeSize=size})
    if not applied then frame.mbNativeBorderUnavailable=true; edge:Hide(); return end
    frame.mbNativeBorder=edge
    return edge
end
local function makeButtonArt(frame)
    local left,center,right=texture(frame,2),texture(frame,2),texture(frame,2)
    left:SetPoint("TOPLEFT"); left:SetPoint("BOTTOMLEFT"); left:SetWidth(6)
    right:SetPoint("TOPRIGHT"); right:SetPoint("BOTTOMRIGHT"); right:SetWidth(6)
    center:SetPoint("TOPLEFT",left,"TOPRIGHT"); center:SetPoint("BOTTOMRIGHT",right,"BOTTOMLEFT")
    left:SetTexCoord(0,0.0625,0,0.6875)
    center:SetTexCoord(0.0625,0.5625,0,0.6875)
    right:SetTexCoord(0.5625,0.625,0,0.6875)
    return {left,center,right}
end
function A.SkinBox(frame,role,bg,border)
    local blizzard=A.Active()=="Blizzard"
    local nativeRole=frame.mbNativeRole or role
    if nativeRole=="flat" then show(frame.mbNativeBorder,false) end
    if nativeRole=="button" or nativeRole=="tab" or nativeRole=="close" then
        if blizzard and not frame.mbButtonArt and frame.CreateTexture then
            if nativeRole=="close" then
                local t=makeFrameArt(frame)
                t:SetTexture(native.."Buttons\\UI-Panel-MinimizeButton-Up")
                frame.mbButtonArt={t}
            else
                frame.mbButtonArt=makeButtonArt(frame)
            end
        end
        for _,t in ipairs(frame.mbButtonArt or {}) do
            show(t,blizzard)
            if blizzard and nativeRole~="close" then
                if not t.mbPanelTexture then t:SetTexture(native.."Buttons\\UI-Panel-Button-Up"); t.mbPanelTexture=true end
                if t.SetDesaturated then t:SetDesaturated(nativeRole=="tab") end
                local selected=frame.mbSelected or frame.ready
                local r,g,b=1,1,1
                if nativeRole=="tab" then
                    if selected then r,g,b=1,0.85,0.42 else r,g,b=0.62,0.62,0.62 end
                elseif frame.ready then
                    r,g,b=1,0.92,0.66
                end
                if frame.active==false then r,g,b=r*0.52,g*0.52,b*0.52 end
                t:SetVertexColor(r,g,b,1)
            end
        end
        if frame.text and nativeRole=="close" then show(frame.text,not blizzard) end
    elseif nativeRole=="window" or nativeRole=="header" then
        if blizzard and not frame.mbRockArt and frame.CreateTexture then
            frame.mbRockArt=makeFrameArt(frame)
            frame.mbRockArt:SetTexture(native.."FrameGeneral\\UI-Background-Rock")
        end
        show(frame.mbRockArt,blizzard)
        if blizzard and frame.mbRockArt then
            local opacity=nativeRole=="window" and (bg[4] or 1) or 1
            local tone=nativeRole=="header" and 0.45 or 0.75
            frame.mbRockArt:SetVertexColor(tone,tone,tone,opacity*0.8)
        end
        if blizzard then nativeBorder(frame,nativeRole) end
        show(frame.mbNativeBorder,blizzard)
    elseif nativeRole=="inset" then
        if blizzard and frame.GetHeight and (frame:GetHeight() or 0)>=16 then nativeBorder(frame,nativeRole) end
        show(frame.mbNativeBorder,blizzard)
    end
    -- The thin flat outline remains a fallback when a native template is
    -- unavailable, and a selection cue for tabs and palette buttons.
    if frame.edges then
        local nativeArt=blizzard and (frame.mbNativeBorder or frame.mbButtonArt)
        for _,edge in ipairs(frame.edges) do
            if edge.SetAlpha then edge:SetAlpha(nativeArt and not (frame.mbSelected or frame.mbHover) and 0 or 1) end
        end
    end
end
function A.PaperColor(color)
    if A.Active()~="Blizzard" then return color end
    return {color[1]*0.34,color[2]*0.34,color[3]*0.34,1}
end
local function paperTextures(frame,field)
    if frame[field] then return frame[field] end
    local under=texture(frame,1); under:SetColorTexture(0.80,0.63,0.39,1)
    local paper=texture(frame,3); paper:SetTexture(native.."Stationery\\StationeryTest1")
    frame[field]={under,paper}
    return frame[field]
end
function A.StyleWindowPaper(frame,opacity)
    local enabled=A.Active()=="Blizzard"
    if enabled and not frame.mbWindowPaper then
        local layers=paperTextures(frame,"mbWindowPaper")
        for _,t in ipairs(layers) do
            t:SetPoint("TOPLEFT",frame,"TOPLEFT",5,-32)
            t:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-5,5)
        end
    end
    for _,t in ipairs(frame.mbWindowPaper or {}) do
        t:SetAlpha(opacity or 1); show(t,enabled)
    end
end
local function insidePaperWindow(frame)
    local f=frame.GetParent and frame:GetParent()
    while f do
        if f.mbPaperWindow then return true end
        f=f.GetParent and f:GetParent() or nil
    end
    return false
end
function A.StylePaper(frame,full)
    local blizzard=A.Active()=="Blizzard"
    -- Item and message-list rows share the window's continuous parchment.
    -- Individual message sheets still use full stationery.
    local continuous=not full and insidePaperWindow(frame)
    local enabled=blizzard and not continuous
    if enabled and not frame.mbPaper and frame.CreateTexture then
        local layers=paperTextures(frame,"mbPaper")
        for _,t in ipairs(layers) do t:SetAllPoints(frame) end
        if not full then layers[2]:SetTexCoord(0.12,0.88,0.32,0.40) end
    end
    for _,t in ipairs(frame.mbPaper or {}) do show(t,enabled) end
    if continuous and frame.bgTex and frame.bgTex.SetAlpha then frame.bgTex:SetAlpha(blizzard and 0 or 1) end
end

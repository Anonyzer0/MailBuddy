-- MailBuddy / UI.lua
--
-- Everything you see: the window beside the mailbox, the toggle button, the
-- material picker, and the settings window. Drawn flat and dark with thin
-- accent lines to sit next to EllesmereUI (colours in C below).

local ADDON, ns = ...
local S = ns.S
local UI = {}
ns.UI = UI

local floor, max, min = math.floor, math.max, math.min

---------------------------------------------------------------
-- Look
---------------------------------------------------------------
local F = ns.Fonts
local WHITE = "Interface\\Buttons\\WHITE8X8"
local C = {
    bg     = { 0.039, 0.039, 0.043, 0.97 },
    panel  = { 0.075, 0.075, 0.082, 1 },
    field  = { 0.024, 0.024, 0.027, 1 },
    border = { 0.165, 0.165, 0.180, 1 },
    accent = { 0.82, 0.83, 0.86 },      -- neutral light grey: hover borders, primary buttons
    gold   = { 0.96, 0.96, 0.97 },      -- window titles (white, like the EUI settings title)
    text   = { 0.86, 0.87, 0.89 },
    dim    = { 0.50, 0.51, 0.55 },
    good   = { 0.33, 0.85, 0.55 },
    warn   = { 1.00, 0.60, 0.20 },
    bad    = { 0.90, 0.30, 0.30 },
}
local A=ns.Appearance
local defaultColors={}
for key,c in pairs(C) do defaultColors[key]={unpack(c)} end
local themedBoxes=setmetatable({},{__mode="k"})
local themedText=setmetatable({},{__mode="k"})
-- Always keep a solid color behind native art. Texture alpha is not the
-- actual window opacity, especially with Blizzard's translucent dialog art.
local function PaintBackground(frame,bg)
    if frame.bgTex.SetVertexColor then frame.bgTex:SetVertexColor(1,1,1,1) end
    frame.bgTex:SetColorTexture(bg[1],bg[2],bg[3],bg[4] or 1)
end
local papers=setmetatable({},{__mode="k"})
local paperText=setmetatable({},{__mode="k"})
local function InPaperContent(parent)
    local f=parent
    while f do
        if f.mbPaperArea or f.mbPaperWindow then return true end
        local entry=themedBoxes[f]
        if entry then
            -- Fields, buttons, dropdowns and dark title bars retain light ink.
            if entry.bg==C.bg or entry.bg==C.field or (entry.bg==C.panel and f.mbNativeRole) then return false end
            if entry.bg==C.panel and entry.border==C.panel and f.GetObjectType and f:GetObjectType()=="Frame" then return false end
        end
        f=f.GetParent and f:GetParent() or nil
    end
    return false
end
local function RefreshNative(frame)
    local entry=themedBoxes[frame]
    if not A or not entry then return end
    local role=entry.bg==C.bg and "window" or entry.bg==C.field and "inset"
        or entry.bg==C.panel and entry.border==C.panel and frame.GetObjectType and frame:GetObjectType()=="Frame" and "header" or "flat"
    frame.mbSelected=frame.baseBorder==C.accent or frame.textColor==C.accent or frame.mbTabSelected
    frame.mbHover=frame.themeBorder==C.accent
    A.SkinBox(frame,role,entry.bg,entry.border)
    if frame.mbPaperWindow then A.StyleWindowPaper(frame,C.bg[4] or 1) end
end
local function SameColor(a,b)
    return math.abs(a[1]-b[1])<0.005 and math.abs(a[2]-b[2])<0.005 and math.abs(a[3]-b[3])<0.005
end
local function PaperInk(c)
    if A and A.Active()=="Blizzard" then
        if SameColor(c,C.text) then return {0.18,0.105,0.055} end
        if SameColor(c,C.dim) then return {0.33,0.23,0.13} end
        if SameColor(c,C.gold) then return {0.34,0.20,0.045} end
        if math.max(c[1],c[2],c[3])<=0.45 then return c end
    end
    return A and A.PaperColor(c) or c
end
local function RefreshPaper(frame,entry)
    if not A then return end
    A.StylePaper(frame,entry.full)
    for _,spec in ipairs(entry.labels) do
        local region=spec.region or spec
        local c=type(spec.color)=="function" and spec.color() or C.text
        if not region.mbRawSetColor then c=PaperInk(c) end
        region:SetTextColor(c[1],c[2],c[3],c[4] or 1)
    end
end
local function Paper(frame,full,...)
    frame.mbPaperArea=true
    local entry={full=full,labels={...}}
    papers[frame]=entry
    RefreshPaper(frame,entry)
end
local function MarkTab(button,selected)
    button.mbNativeRole="tab"; button.mbTabSelected=selected
    RefreshNative(button)
end
local function ApplyAppearance()
    if not A then return end
    local palette=A.Palette(defaultColors)
    for region,key in pairs(themedText) do
        if region.GetTextColor then
            local r,g,b,alpha=region:GetTextColor()
            if region.mbRequestedColor then r,g,b,alpha=unpack(region.mbRequestedColor) end
            local old=C[key]
            local isButton=region.mbDefaultButton and region.mbDefaultButton.mbNativeRole=="button"
            local buttonColor=isButton and C.gold
            local match=r and math.abs(r-old[1])<0.005 and math.abs(g-old[2])<0.005 and math.abs(b-old[3])<0.005
            local matchButton=buttonColor and r and math.abs(r-buttonColor[1])<0.005 and math.abs(g-buttonColor[2])<0.005 and math.abs(b-buttonColor[3])<0.005
            if match or matchButton then
                local c=isButton and A.Active()=="Blizzard" and palette.gold or palette[key]
                region:SetTextColor(c[1],c[2],c[3],alpha or 1)
            end
        end
    end
    for k,c in pairs(palette) do for i=1,4 do C[k][i]=c[i] end end
    for frame,entry in pairs(themedBoxes) do
        if entry.bg==C.bg or entry.bg==C.field or (entry.bg==C.panel and (entry.border~=C.panel or (frame.GetObjectType and frame:GetObjectType()=="Frame"))) then
            if not frame.ready then
                PaintBackground(frame,entry.bg)
                if frame.active==false then frame.bgTex:SetColorTexture(entry.bg[1],entry.bg[2],entry.bg[3],0.5) end
            end
        end
        local c=frame.baseBorder or frame.themeBorder or entry.border
        if frame.edges then
            for _,edge in ipairs(frame.edges) do edge:SetColorTexture(c[1],c[2],c[3],c[4] or 1) end
        end
        RefreshNative(frame)
    end
    for frame,entry in pairs(papers) do RefreshPaper(frame,entry) end
    for region in pairs(paperText) do
        if region.mbRequestedColor then region:SetTextColor(unpack(region.mbRequestedColor)) end
    end
    F.Refresh(true)
end
local function Hex(c)
    return ("|cff%02x%02x%02x"):format(floor(c[1] * 255 + 0.5), floor(c[2] * 255 + 0.5), floor(c[3] * 255 + 0.5))
end

local W, PAD = 340, 12
local INNER = W - 2 * PAD

local function Num(n) return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n) end

---------------------------------------------------------------
-- Widgets
---------------------------------------------------------------
local function SetBorder(f, c)
    f.themeBorder=c
    for _, e in ipairs(f.edges) do e:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
    RefreshNative(f)
end

local function Box(f, bg, border)
    local t = f:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 1)
    f.bgTex = t
    themedBoxes[f]={bg=bg,border=border}
    if bg==C.bg then
        PaintBackground(f,bg)
        if A and f.GetParent then
            local parent=f:GetParent()
            if parent==UIParent or parent==MailFrame then A.RegisterRoot(f) end
        end
    end
    f.edges = {}
    local function edge(a, b, w, h)
        local e = f:CreateTexture(nil, "BORDER")
        e:SetPoint(a)
        e:SetPoint(b)
        if w then e:SetWidth(w) else e:SetHeight(h) end
        f.edges[#f.edges + 1] = e
    end
    edge("TOPLEFT", "TOPRIGHT", nil, 1)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    edge("TOPLEFT", "BOTTOMLEFT", 1)
    edge("TOPRIGHT", "BOTTOMRIGHT", 1)
    SetBorder(f, border)
end

local function Text(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    F.Track(fs, size or 12, "")
    local c = color or C.text
    local original=fs.SetTextColor
    fs.mbRawSetColor=original
    local paperTitle=parent.mbPaperWindow and size and size>=14 and c==C.gold
    fs.SetTextColor=function(self,r,g,b,a)
        self.mbRequestedColor={r,g,b,a or 1}
        if A and A.Active()=="Blizzard" and not paperTitle and InPaperContent(parent) then
            local ink=PaperInk({r,g,b,a or 1})
            original(self,ink[1],ink[2],ink[3],a or 1)
        else original(self,r,g,b,a or 1) end
    end
    paperText[fs]=true
    fs:SetTextColor(c[1], c[2], c[3])
    for key,paletteColor in pairs(C) do if c==paletteColor then themedText[fs]=key; break end end
    fs:SetJustifyH(justify or "LEFT")
    return fs
end

local function Button(parent, label, w, h, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.mbNativeRole=label=="x" and "close" or label=="" and (w<=50 and "flat" or "inset") or "button"
    Box(b, C.panel, C.border)
    b.text = Text(b, 12, C.text, "CENTER")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b.text.mbDefaultButton=b
    b.active = true
    if A then
        RefreshNative(b)
        if A.Active()=="Blizzard" and b.mbNativeRole=="button" then b.text:SetTextColor(unpack(C.gold)) end
    end
    b:SetScript("OnEnter", function(s) if s.active then SetBorder(s, C.accent) end end)
    b:SetScript("OnLeave", function(s) SetBorder(s, s.baseBorder or C.border) end)
    b:SetScript("OnClick", function(s, ...) if s.active and onClick then onClick(s, ...) end end)
    function b:SetActive(v)
        self.active = v and true or false
        local c = self.active and (self.textColor or (A and A.Active()=="Blizzard" and self.mbNativeRole=="button" and C.gold) or C.text) or C.dim
        self.text:SetTextColor(c[1], c[2], c[3])
        local bg=self.ready and {0.10,0.22,0.14} or C.panel
        self.bgTex:SetColorTexture(bg[1],bg[2],bg[3],self.active and 1 or 0.5)
        if A then RefreshNative(self) end
    end
    function b:SetReady(v)
        self.ready=not not v
        self:SetActive(self.active)
    end
    function b:SetPrimary()
        self.baseBorder, self.textColor = { C.accent[1], C.accent[2], C.accent[3], 0.7 }, C.accent
        SetBorder(self, self.baseBorder)
        self.text:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
    end
    return b
end

local function IconButton(parent, size)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size, size)
    Box(b, C.field, C.border)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b:SetScript("OnEnter", function(s)
        SetBorder(s, C.accent)
        if s.tip then s.tip(s) end
    end)
    b:SetScript("OnLeave", function(s) SetBorder(s, s.baseBorder or C.border); GameTooltip:Hide() end)
    return b
end

local function Edit(parent, w, h, numeric, maxLetters)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w, h)
    Box(e, C.field, C.border)
    F.Track(e, 12, "")
    e:SetTextColor(C.text[1], C.text[2], C.text[3])
    themedText[e]="text"
    e:SetAutoFocus(false)
    e:SetTextInsets(6, 6, 0, 0)
    if numeric then e:SetNumeric(true) end
    if maxLetters then e:SetMaxLetters(maxLetters) end
    e:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(s) SetBorder(s, C.accent) end)
    e:SetScript("OnEditFocusLost", function(s)
        SetBorder(s, C.border)
        if s.commit then s.commit(s) end
    end)
    e:SetScript("OnEnterPressed", function(s) s:ClearFocus() end)
    return e
end

local function Check(parent, label, onToggle)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    Box(b, C.field, C.border)
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetPoint("TOPLEFT", 3, -3)
    b.mark:SetPoint("BOTTOMRIGHT", -3, 3)
    b.mark:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 1)
    b.label = Text(parent, 12, C.text)
    b.label:SetPoint("LEFT", b, "RIGHT", 8, 0)
    b.label:SetText(label)
    function b:SetChecked(v)
        self.checked = v and true or false
        self.mark:SetShown(self.checked)
    end
    b:SetScript("OnEnter", function(s) SetBorder(s, C.accent) end)
    b:SetScript("OnLeave", function(s) SetBorder(s, C.border) end)
    b:SetScript("OnClick", function(s)
        s:SetChecked(not s.checked)
        if onToggle then onToggle(s.checked) end
    end)
    b:SetChecked(false)
    return b
end

-- Small dim capitals with a faint rule, like DISPLAY / COMBAT in the EUI settings.
local function Header(parent, label)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(20)
    h.text = Text(h, 10, C.dim, "LEFT")
    h.text:SetPoint("LEFT", 2, 0)
    h.text:SetText(label:upper())
    h.line = h:CreateTexture(nil, "ARTWORK")
    h.line:SetColorTexture(1, 1, 1, 0.08)
    h.line:SetHeight(1)
    h.line:SetPoint("LEFT", h.text, "RIGHT", 8, 0)
    h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    return h
end

-- A list with a fixed number of rows, mouse wheel and draggable scroll thumb.
local function List(parent, nRows, rowH, w, build, fill)
    local L = { rows = {}, data = {}, offset = 0, n = nRows, fill = fill }
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, nRows * rowH)
    f:EnableMouseWheel(true)
    L.frame = f
    local function Wheel(_, delta)
        L.offset = L.offset - delta
        L:Update()
    end
    for i = 1, nRows do
        local r = CreateFrame("Button", nil, f)
        r:SetSize(w - 6, rowH)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        build(r, i)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", Wheel)
        L.rows[i] = r
    end

    -- The old thumb was a texture only and could not receive mouse events.
    -- Use the reserved six-pixel gutter as a mouse-sensitive track.
    local track = CreateFrame("Frame", nil, f)
    track:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    track:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    track:SetWidth(6)
    track:SetFrameLevel(f:GetFrameLevel() + 5)
    track:EnableMouse(true)
    track:EnableMouseWheel(true)
    track:SetScript("OnMouseWheel", Wheel)
    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetPoint("TOPLEFT"); trackBg:SetPoint("BOTTOMRIGHT")
    trackBg:SetColorTexture(0.10,0.10,0.11,1)
    L.thumb = track:CreateTexture(nil, "OVERLAY")
    L.thumb:SetColorTexture(0.65,0.66,0.70,1)
    L.thumb:SetWidth(4)
    local thumbHeight, thumbTop, grabOffset = 0, 0, nil
    local function StopDrag()
        grabOffset = nil
        track:SetScript("OnUpdate", nil)
    end
    local function PointerY()
        local _, y = GetCursorPosition()
        local top = track:GetTop()
        if top then return top - y / track:GetEffectiveScale() end
    end
    local function Drag()
        local y = PointerY()
        local travel = f:GetHeight() - thumbHeight
        local limit = max(0, #L.data - L.n)
        if y and grabOffset and travel > 0 and limit > 0 then
            local nextOffset = max(0, min(limit, floor((y - grabOffset) / travel * limit + 0.5)))
            if nextOffset ~= L.offset then
                L.offset = nextOffset
                L:Update()
            end
        end
    end
    track:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or #L.data <= L.n then return end
        local y = PointerY()
        if not y then return end
        -- Retain the position grabbed within the thumb; a track click jumps.
        grabOffset = y >= thumbTop and y <= thumbTop + thumbHeight
            and (y - thumbTop) or thumbHeight / 2
        Drag()
        track:SetScript("OnUpdate", function()
            if IsMouseButtonDown("LeftButton") then Drag() else StopDrag() end
        end)
    end)
    track:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then StopDrag() end
    end)
    track:SetScript("OnHide", StopDrag)
    track:Hide()

    function L:Update()
        local total = #self.data
        self.offset = max(0, min(self.offset, total - self.n))
        for i, r in ipairs(self.rows) do
            local item = i <= self.n and self.data[self.offset + i] or nil
            if item ~= nil then
                r:Show()
                self.fill(r, item, self.offset + i)
            else
                r:Hide()
            end
        end
        if total > self.n then
            local h = f:GetHeight()
            thumbHeight = min(h, max(12, h * self.n / total))
            thumbTop = (h - thumbHeight) * (self.offset / (total - self.n))
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOP", track, "TOP", 0, -thumbTop)
            self.thumb:SetHeight(thumbHeight)
            self.thumb:Show()
            track:Show()
        else
            StopDrag()
            thumbHeight, thumbTop = 0, 0
            self.thumb:Hide()
            track:Hide()
        end
    end
    function L:SetVisibleRows(n)
        self.n = max(1,min(nRows,floor(n)))
        f:SetHeight(self.n * rowH)
        self:Update()
    end
    function L:SetData(d, keepOffset)
        self.data = d
        if not keepOffset then self.offset = 0 end
        self:Update()
    end
    f:SetScript("OnMouseWheel", Wheel)
    return L
end

-- A focused search displays matching category names. Selecting one simply
-- enters the existing exact category query; ordinary free-text search stays intact.
local function SearchSuggestions(edit,inbox)
    local popup=CreateFrame("Frame",nil,edit)
    popup:SetPoint("TOPLEFT",edit,"BOTTOMLEFT",0,-2)
    popup:SetWidth(edit:GetWidth())
    popup:SetFrameStrata("TOOLTIP")
    popup:EnableMouse(true)
    Box(popup,C.bg,C.border)
    popup:Hide()
    local list=List(popup,7,23,edit:GetWidth()-6,function(row)
        row.label=Text(row,12,C.text)
        row.label:SetPoint("LEFT",7,0)
        row.label:SetPoint("RIGHT",-6,0)
        row:SetScript("OnMouseDown",function(self,button)
            if button~="LeftButton" or not self.entry then return end
            edit:SetText(self.entry.label)
            edit:ClearFocus()
            popup:Hide()
        end)
        row:SetScript("OnEnter",function(self) self.label:SetTextColor(1,1,1) end)
        row:SetScript("OnLeave",function(self)
            if self.entry then self.label:SetTextColor(unpack(self.entry.color or C.text)) end
        end)
    end,function(row,entry)
        row.entry=entry
        row.label:SetText(entry.label)
        row.label:SetTextColor(unpack(entry.color or C.text))
    end)
    list.frame:SetPoint("TOPLEFT",3,-3)
    local function refresh(reopen)
        if not edit:HasFocus() or not edit:IsVisible() then popup:Hide(); return end
        local data=ns.SearchCategorySuggestions(edit:GetText(),inbox,reopen)
        if #data==0 then popup:Hide(); return end
        local visible=min(7,#data)
        list:SetVisibleRows(visible)
        list:SetData(data)
        popup:SetHeight(visible*23+6)
        popup:Show()
    end
    edit:HookScript("OnEditFocusGained",function() refresh(true) end)
    edit:HookScript("OnMouseUp",function(_,button)
        if button=="LeftButton" then refresh(true) end
    end)
    edit:HookScript("OnTextChanged",function() refresh(false) end)
    edit:HookScript("OnEditFocusLost",function()
        C_Timer.After(0,function()
            if not edit:HasFocus() and not (MouseIsOver and MouseIsOver(popup)) then popup:Hide() end
        end)
    end)
    popup:SetScript("OnLeave",function()
        if not edit:HasFocus() then
            C_Timer.After(0,function() if not (MouseIsOver and MouseIsOver(popup)) then popup:Hide() end end)
        end
    end)
    edit:HookScript("OnHide",function() popup:Hide(); edit:ClearFocus() end)
end

local function ItemTip(self, id, extra)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if id then
        local ok = pcall(GameTooltip.SetItemByID, GameTooltip, id)
        if not ok then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) end
    end
    if extra then GameTooltip:AddLine(extra, C.text[1], C.text[2], C.text[3], true) end
    GameTooltip:Show()
end

---------------------------------------------------------------
-- Adding a material: type part of an item's name, or its item ID. A few
-- suggestions appear as you type; nothing is listed up front.
-- Suggestions come from the game, never from outside: what is in your mailbox
-- and bags, your saved recipes, and the materials of the recipes read from your
-- professions. An exact item name the game already knows also works.
---------------------------------------------------------------
local picker
local browser

local function PickerPool()
    local mailN, bagN = ns.CountsForPicker()
    local ids = {}
    for id in pairs(mailN) do ids[id] = true end
    for id in pairs(bagN) do ids[id] = true end
    for ore, bar in pairs(ns.SMELT) do ids[ore] = true; ids[bar] = true end
    for id in pairs(ns.ReagentIDs()) do ids[id] = true end
    for _, r in ipairs(ns.Recipes()) do
        for _, m in ipairs(r.mats) do
            ids[m.id] = true
            if m.alt then ids[m.alt] = true end
        end
    end
    picker.pool, picker.mailN, picker.bagN = ids, mailN, bagN
end

local MAX_SUGGESTIONS = 6

local function PickerSuggest()
    if not picker then return end
    local q = (picker.search:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local lq = q:lower()
    local out = {}
    if picker.mode == "alt" then out[1] = { none = true } end

    local cand, seen = {}, {}
    local function add(id, rank)
        if id and not seen[id] then
            seen[id] = true
            cand[#cand + 1] = { id = id, name = ns.ItemName(id), mail = picker.mailN[id], bags = picker.bagN[id], rank = rank }
        end
    end
    local direct = tonumber(q) or tonumber((q:match("item:(%d+)")))
    if direct and direct > 0 then
        add(direct, 9)
    elseif #q >= 2 then
        -- an exact name the game already knows
        local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local ok, name, link = pcall(f, q)
        if ok and name and link then add(tonumber(link:match("item:(%d+)")), 8) end
        for id in pairs(picker.pool) do
            if not seen[id] and ns.ItemKnown(id) and ns.ItemName(id):lower():find(lq, 1, true) then
                add(id, picker.mailN[id] and 2 or (picker.bagN[id] and 1 or 0))
            end
        end
    end
    table.sort(cand, function(a, b)
        if a.rank ~= b.rank then return a.rank > b.rank end
        return a.name < b.name
    end)
    for i = 1, min(MAX_SUGGESTIONS, #cand) do out[#out + 1] = cand[i] end
    picker.list:SetData(out)
    if #q == 0 then
        picker.empty:SetText("Start typing an item name,\nor type its item ID.")
    else
        picker.empty:SetText("Nothing matches.\nTry another part of the name,\nor type the item ID.")
    end
    picker.empty:SetShown(#cand == 0)
end

local function BuildPicker(parent)
    picker = CreateFrame("Frame", "MailBuddyPicker", parent)
    picker:SetSize(300, 300)
    picker:SetFrameStrata("DIALOG")
    picker:EnableMouse(true)
    Box(picker, C.bg, C.border)
    picker:Hide()

    picker.title = Text(picker, 14, C.gold, "CENTER")
    picker.title:SetPoint("TOP", 0, -10)
    local close = Button(picker, "x", 20, 20, function() picker:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)

    local hdr = Header(picker, "Item name or ID")
    hdr:SetPoint("TOPLEFT", 12, -34)
    hdr:SetPoint("TOPRIGHT", -12, -34)

    picker.search = Edit(picker, 276, 24)
    picker.search:SetPoint("TOPLEFT", 12, -58)
    picker.search:SetScript("OnTextChanged", function() PickerSuggest() end)
    picker.search:SetScript("OnEscapePressed", function() picker:Hide() end)
    picker.search:SetScript("OnEnterPressed", function()
        local d = picker.list.data
        local first = d[1]
        if first and first.none and d[2] then first = d[2] end
        if first then
            local cb = picker.onPick
            picker:Hide()
            if cb then cb(first.id) end
        end
    end)

    picker.list = List(picker, MAX_SUGGESTIONS + 1, 28, 276, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(22, 22)
        r.icon:SetPoint("LEFT", 3, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r, "RIGHT", -92, 0)
        r.name:SetWordWrap(false)
        r.count = Text(r, 10, C.dim, "RIGHT")
        r.count:SetPoint("RIGHT", -6, 0)
        r.count:SetWidth(84)
        r:SetScript("OnEnter", function(s)
            s.bgTex:SetColorTexture(1, 1, 1, 0.08)
            if s.id then ItemTip(s, s.id) end
        end)
        r:SetScript("OnLeave", function(s)
            s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
            GameTooltip:Hide()
        end)
        r:SetScript("OnClick", function(s)
            local cb = picker.onPick
            picker:Hide()
            if cb then cb(s.id) end
        end)
    end, function(r, e)
        r.id = e.id
        if e.none then
            r.icon:SetTexture(nil)
            r.name:SetText("No alternative")
            r.name:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
            r.count:SetText("")
        else
            r.icon:SetTexture(ns.ItemIcon(e.id))
            r.name:SetText(e.name)
            local c = ns.ItemKnown(e.id) and C.text or C.dim
            r.name:SetTextColor(c[1], c[2], c[3])
            local parts = {}
            if e.mail then parts[#parts + 1] = "mail " .. Num(e.mail) end
            if e.bags then parts[#parts + 1] = "bags " .. Num(e.bags) end
            r.count:SetText(table.concat(parts, "  "))
        end
    end)
    picker.list.frame:SetPoint("TOPLEFT", 12, -92)

    picker.empty = Text(picker, 12, C.dim, "CENTER")
    picker.empty:SetPoint("TOP", picker.list.frame, "TOP", 0, -34)
    picker.empty:SetWidth(260)

    picker.hint = Text(picker, 10, C.dim, "LEFT")
    picker.hint:SetPoint("BOTTOMLEFT", 12, 10)
    picker.hint:SetWidth(276)
    picker.hint:SetText("Suggestions come from your mail, bags, saved recipes and professions. For any other item, type its item ID.")

    picker:SetScript("OnShow", function() picker.search:SetText(""); picker.search:SetFocus() end)
    picker:SetScript("OnHide", function() picker.search:ClearFocus() end)

end

-- mode "mat": choose the material. mode "alt": choose what also counts as it.
local function OpenPicker(win, mode, idx)
    if not picker then BuildPicker(win); ns.RegisterDialog(picker) end
    if not ns.CloseDialogs(picker) then return end
    picker:SetParent(win)
    picker:ClearAllPoints()
    picker:SetPoint("TOPLEFT", win, "TOPRIGHT", 4, 0)
    picker.mode = mode
    picker.title:SetText(mode == "alt" and "Also counts as this material" or "Add a material")
    picker.onPick = function(id)
        if mode == "alt" then ns.SetAlt(idx, id) else ns.SetMaterial(idx, id) end
    end
    PickerPool()
    picker:Show()
    PickerSuggest()
end

---------------------------------------------------------------
-- Recipes from your professions: pick a profession, then a recipe; its
-- materials become the recipe you can tweak and save.
---------------------------------------------------------------
local function BrowserFilter(keepOffset)
    local b = browser
    local q = (b.search:GetText() or ""):lower()
    local out = {}
    for _, r in ipairs(b.recipes or {}) do
        if q == "" or r.name:lower():find(q, 1, true) then out[#out + 1] = r end
    end
    b.list:SetData(out, keepOffset)
    b.empty:SetShown(#out == 0 and not b.busy)
end

local function BrowserSelect(prof, reread)
    local b = browser
    b.prof = prof
    b.recipes = {}
    b.list:SetData({})          -- never show the previous profession while this one loads
    ns.db.lastProfession = prof.skillLine
    for _, pb in ipairs(b.profBtns) do
        SetBorder(pb, pb.prof == prof and C.accent or C.border)
    end
    local cache = (not reread) and ns.Prof.Cached(prof.skillLine)
    if cache then
        b.busy = false
        b.recipes = cache.recipes
        b.status:SetText(("%s: %d recipes you know."):format(prof.name, #cache.recipes))
        return BrowserFilter()
    end
    b.recipes = {}
    b.busy = true
    BrowserFilter()
    b.status:SetText("Reading " .. prof.name .. "... the profession window opens for a moment.")
    ns.Prof.Scan(prof, function(i, n)
        if b.prof == prof then b.status:SetText(("Reading %s recipes... %d / %d"):format(prof.name, i, n)) end
    end, function(result, msg)
        if b.prof ~= prof then return end
        b.busy = false
        if not result then
            b.status:SetText(msg or "Couldn't read the recipes.")
            return BrowserFilter()
        end
        b.recipes = result.recipes
        b.status:SetText(("%s: %d recipes you know."):format(prof.name, #result.recipes))
        BrowserFilter()
    end)
end

local function BuildBrowser(parent)
    local b = CreateFrame("Frame", "MailBuddyRecipes", parent)
    browser = b
    b:SetSize(340, 470)
    b:SetFrameStrata("DIALOG")
    b:EnableMouse(true)
    Box(b, C.bg, C.border)
    b:Hide()
    b.recipes, b.profBtns = {}, {}

    local title = Text(b, 14, C.gold, "CENTER")
    title:SetPoint("TOP", 0, -10)
    title:SetText("Recipes from your professions")
    local close = Button(b, "x", 20, 20, function() b:Hide() end)
    close:SetPoint("TOPRIGHT", -6, -6)

    local h1 = Header(b, "Profession")
    h1:SetPoint("TOPLEFT", 12, -36)
    h1:SetPoint("TOPRIGHT", -12, -36)
    for i = 1, 5 do
        local pb = IconButton(b, 34)
        pb:SetPoint("TOPLEFT", 12 + (i - 1) * 42, -62)
        pb:Hide()
        pb.tip = function(s)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(s.prof.name, 1, 1, 1)
            GameTooltip:Show()
        end
        pb:SetScript("OnClick", function(s) BrowserSelect(s.prof) end)
        b.profBtns[i] = pb
    end

    b.status = Text(b, 11, C.dim)
    b.status:SetPoint("TOPLEFT", 12, -104)
    b.status:SetWidth(316)
    b.status:SetHeight(28)
    b.status:SetJustifyV("TOP")

    local h2 = Header(b, "Recipe")
    h2:SetPoint("TOPLEFT", 12, -138)
    h2:SetPoint("TOPRIGHT", -12, -138)
    b.search = Edit(b, 316, 24)
    b.search:SetPoint("TOPLEFT", 12, -162)
    b.search:SetScript("OnTextChanged", function() BrowserFilter() end)
    b.search:SetScript("OnEscapePressed", function() b:Hide() end)

    b.list = List(b, 9, 26, 316, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(20, 20)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", -8, 0)
        r.name:SetWordWrap(false)
        r:SetScript("OnEnter", function(s)
            s.bgTex:SetColorTexture(1, 1, 1, 0.08)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(s.recipe.name, 1, 1, 1)
            GameTooltip:AddLine("Needs per craft:", C.dim[1], C.dim[2], C.dim[3])
            for _, m in ipairs(s.recipe.mats) do
                GameTooltip:AddLine(("%d x %s"):format(m.qty, ns.ItemName(m.id)), C.text[1], C.text[2], C.text[3])
            end
            GameTooltip:AddLine("Click to use these materials", C.dim[1], C.dim[2], C.dim[3])
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function(s)
            s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
            GameTooltip:Hide()
        end)
        r:SetScript("OnClick", function(s)
            ns.ImportRecipe(s.recipe.name, s.recipe.mats, b.prof)
            b:Hide()
        end)
    end, function(r, rec)
        r.recipe = rec
        r.icon:SetTexture(rec.icon or 134400)
        r.name:SetText(rec.name)
    end)
    b.list.frame:SetPoint("TOPLEFT", 12, -194)

    b.empty = Text(b, 12, C.dim, "CENTER")
    b.empty:SetPoint("TOP", b.list.frame, "TOP", 0, -50)
    b.empty:SetWidth(260)
    b.empty:SetText("No recipes to show.")

    local reread = Button(b, "Re-read recipes", 130, 24, function()
        if b.prof and not b.busy then BrowserSelect(b.prof, true) end
    end)
    reread:SetPoint("BOTTOMRIGHT", -12, 10)
    local hint = Text(b, 10, C.dim)
    hint:SetPoint("BOTTOMLEFT", 12, 14)
    hint:SetWidth(170)
    hint:SetText("Use Re-read after learning new recipes.")

    b:SetScript("OnShow", function() b.search:SetText("") end)
end

local function OpenBrowser(win)
    if not browser then BuildBrowser(win); ns.RegisterDialog(browser) end
    if not ns.CloseDialogs(browser) then return end
    browser:SetParent(win)
    browser:ClearAllPoints()
    browser:SetPoint("TOPLEFT", win, "TOPRIGHT", 4, 0)
    browser.recipes = {}
    browser.list:SetData({})
    browser:Show()

    local profs = ns.Prof.List()
    for i, pb in ipairs(browser.profBtns) do
        local p = profs[i]
        pb.prof = p
        if p then
            pb.icon:SetTexture(p.icon)
            pb:Show()
        else
            pb:Hide()
        end
    end
    if not ns.Prof.Available() then
        browser.recipes = {}
        browser.status:SetText("Profession recipes aren't available on this client.")
        return BrowserFilter()
    end
    if #profs == 0 then
        browser.recipes = {}
        browser.status:SetText("No crafting professions found on this character.")
        return BrowserFilter()
    end
    local pick = profs[1]
    for _, p in ipairs(profs) do
        if p.skillLine == ns.db.lastProfession then pick = p end
    end
    BrowserSelect(pick)
end

---------------------------------------------------------------
-- Main window
---------------------------------------------------------------
local win, toggle, settings
local recList, nameEdit, saveBtn, newBtn
local matRows = {}
local hRec, hMats, hSum, addBtn, sum, prog, btnScan, btnTake, btnStop
local mailPanel, mailScroll, mailChild, mailRows, mailOverview, mailItems = nil, nil, nil, {}, nil, {}
local mailSumHeader, mailSummary, mailSummaryRows = nil, nil, {}
local mailRequests, mailDetails = {}, {}
local gold, preview, manualRun, mailPriority
local mailSearch, mailControls, mailNoMatches, mailSearchTake
local mailSort, mailDescending, mailGoldAmount = "value", true, 0
local SCROLL_GUTTER = 9
local function ScrollBar(view, child, height)
    child:SetWidth(INNER - SCROLL_GUTTER)
    local bar = CreateFrame("Frame", nil, view)
    bar:SetPoint("TOPRIGHT", view, "TOPRIGHT", 0, 0)
    bar:SetSize(5, height)
    bar:SetFrameLevel(view:GetFrameLevel() + 5)
    bar:EnableMouse(true)
    Box(bar, C.field, C.border)
    local thumb = bar:CreateTexture(nil, "ARTWORK")
    thumb:SetColorTexture(0.65,0.66,0.70,1)
    thumb:SetSize(4,24)

    -- Use explicit top-relative coordinates for both the scroll and the thumb.
    -- The thumb moves down by the same fraction as the list's scroll offset.
    local limit, thumbHeight, offset, contentHeight = 0, height, 0, 0
    local grabOffset
    local function Position(value)
        offset = max(0, min(limit, value))
        local travel = height - thumbHeight
        local top = limit > 0 and travel * offset / limit or 0
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", bar, "TOP", 0, -top)
        view:SetVerticalScroll(offset)
    end
    local function PointerY()
        local _, y = GetCursorPosition()
        local top = bar:GetTop()
        if top then return top - y / bar:GetEffectiveScale() end
    end
    local function Drag()
        local y = PointerY()
        local travel = height - thumbHeight
        if y and grabOffset and travel > 0 then
            Position((y - grabOffset) / travel * limit)
        end
    end
    local function StopDrag()
        grabOffset = nil
        bar:SetScript("OnUpdate", nil)
    end
    bar:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or limit <= 0 then return end
        local y = PointerY()
        if not y then return end
        local top = (height - thumbHeight) * offset / limit
        -- Preserve the point grabbed on the thumb. Clicking the track moves it.
        grabOffset = y >= top and y <= top + thumbHeight and (y - top) or thumbHeight / 2
        Drag()
        bar:SetScript("OnUpdate", function()
            if IsMouseButtonDown("LeftButton") then Drag() else StopDrag() end
        end)
    end)
    bar:SetScript("OnMouseUp", StopDrag)
    bar:SetScript("OnHide", StopDrag)
    local function Wheel(_, delta)
        Position(offset - delta * 28)
    end
    view:EnableMouseWheel(true)
    view:SetScript("OnMouseWheel", Wheel)
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", Wheel)
    function view:ResizeList(h)
        contentHeight = max(0,h)
        local oldOffset = self:GetVerticalScroll()
        child:SetHeight(max(1,h))
        limit = max(0,h-height)
        thumbHeight = min(height, max(18, floor(height*height/max(height,h))))
        thumb:SetHeight(thumbHeight)
        Position(oldOffset)
        bar:SetShown(limit > 0)
    end
    function view:ResizeViewport(h)
        height = max(1,h)
        self:SetHeight(height)
        bar:SetHeight(height)
        self:ResizeList(contentHeight)
    end
    function view:ScrollToTop() Position(0) end
    view:ResizeList(0)
end
local TITLE_H = 34
local TAB_W, TAB_GAP, TAB_H = 52, 4, 24
local NAV_H = TAB_H+2*TAB_GAP
local MAIN_H = 540
local INBOX_LIST_H = 196
local INBOX_OVERVIEW_H = 110
local RECIPE_ROWS, MATERIAL_ROWS, CRAFT_MAIL_ROWS = 3, 3, 3
local SEND_H = MAIN_H - TITLE_H - 6 - 10

local function Layout()
    if not win then return end
    local craft = not win.sendMode and not win.mailMode
    local n=#ns.Work().mats
    local materialHeight=max(1,min(MATERIAL_ROWS,n)*32)
    -- Compute the shared height from visible Craft content, even on other
    -- tabs. Do not reserve a progress-bar row when no withdrawal is running.
    local craftContent=TITLE_H+6+24+(win.tabH>0 and win.tabH+4 or 0)
        +recList.frame:GetHeight()+6+32+24+materialHeight+4+32+24+(sum.height or 24)
    local height=max(MAIN_H,craftContent+(S.run and 70 or 44))
    win:SetHeight(height)
    win.craftPane:SetShown(craft)
    if win.sendUI then
        win.sendUI.frame:SetHeight(height-TITLE_H-6-10)
        win.sendUI.frame:SetShown(win.sendMode and true or false)
    end
    mailPanel:SetShown(win.mailMode and true or false)
    win.btnRow:SetShown(not win.sendMode)
    prog:SetShown(not win.sendMode and not not S.run)
    win.btnRow:ClearAllPoints()
    win.btnRow:SetPoint("BOTTOMLEFT",win,"BOTTOMLEFT",PAD,10)
    win.btnRow:SetPoint("BOTTOMRIGHT",win,"BOTTOMRIGHT",-PAD,10)
    win.btnRow:SetHeight(26)
    prog:ClearAllPoints()
    prog:SetPoint("BOTTOMLEFT",win,"BOTTOMLEFT",PAD,44)
    prog:SetPoint("BOTTOMRIGHT",win,"BOTTOMRIGHT",-PAD,44)
    prog:SetHeight(18)
    if win.sendMode then return end
    if win.mailMode then
        mailPanel:ClearAllPoints()
        mailPanel:SetPoint("TOPLEFT",win,"TOPLEFT",PAD,-TITLE_H-6)
        mailPanel:SetPoint("TOPRIGHT",win,"TOPRIGHT",-PAD,-TITLE_H-6)
        mailPanel:SetHeight(height-TITLE_H-6-44)
        mailScroll:ClearAllPoints()
        mailScroll:SetPoint("TOPLEFT",mailPanel,"TOPLEFT",0,-68)
        mailScroll:SetPoint("TOPRIGHT",mailPanel,"TOPRIGHT",0,-68)
        mailScroll:ResizeViewport(INBOX_LIST_H+height-MAIN_H)
        mailSumHeader:ClearAllPoints()
        mailSumHeader:SetPoint("TOPLEFT",mailScroll,"BOTTOMLEFT",0,-7)
        mailSumHeader:SetPoint("TOPRIGHT",mailScroll,"BOTTOMRIGHT",0,-7)
        mailSumHeader:SetHeight(20)
        mailSummary.header:ClearAllPoints()
        mailSummary.header:SetPoint("TOPLEFT",mailSumHeader,"BOTTOMLEFT",0,-1)
        mailSummary.header:SetPoint("TOPRIGHT",mailSumHeader,"BOTTOMRIGHT",0,-1)
        preview:ClearAllPoints()
        preview:SetPoint("TOPLEFT",mailSummary.header,"BOTTOMLEFT",0,-1)
        preview:SetPoint("TOPRIGHT",mailSummary.header,"BOTTOMRIGHT",0,-1)
        preview:ResizeViewport(INBOX_OVERVIEW_H)
        return
    end

    local y = -TITLE_H-6
    local function topPlace(f,h,gap)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT",win.craftPane,"TOPLEFT",PAD,y)
        f:SetPoint("TOPRIGHT",win.craftPane,"TOPRIGHT",-PAD,y)
        f:SetHeight(h)
        y=y-h-(gap or 0)
    end
    hRec:Show()
    win.tabRow:SetShown(win.tabH>0)
    topPlace(hRec,20,4)
    if win.tabH>0 then topPlace(win.tabRow,win.tabH,4) end
    recList.frame:ClearAllPoints()
    recList.frame:SetPoint("TOPLEFT",win.craftPane,"TOPLEFT",PAD,y)
    y=y-recList.frame:GetHeight()-6
    topPlace(win.nameRow,24,8)
    topPlace(hMats,20,4)
    topPlace(win.matScroll,materialHeight,4)
    win.matScroll:ResizeViewport(materialHeight)
    win.matScroll:ResizeList(n*32)
    for i,r in ipairs(matRows) do
        r:SetShown(i<=n)
        if i<=n then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT",win.matChild,"TOPLEFT",0,-(i-1)*32)
            r:SetPoint("TOPRIGHT",win.matChild,"TOPRIGHT",0,-(i-1)*32)
            r:SetHeight(30)
        end
    end
    topPlace(win.addRow,24,8)
    topPlace(hSum,20,4)
    topPlace(sum,sum.height or 24,0)
end

---- material rows (the recipe editor) ----
local function BuildMatRow(i)
    local r = CreateFrame("Frame", nil, win.matChild)
    r:SetHeight(30)
    r.idx = i

    r.iconBtn = IconButton(r, 28)
    r.iconBtn:SetPoint("LEFT", 0, 0)
    r.iconBtn:SetScript("OnClick", function() OpenPicker(win, "mat", r.idx) end)
    r.iconBtn.tip = function(s)
        local m = ns.Work().mats[r.idx]
        if m and m.id then ItemTip(s, m.id, "Click to change") end
    end

    r.del = Button(r, "x", 20, 20, function() ns.RemoveMaterial(r.idx) end)
    r.del:SetPoint("RIGHT", 0, 0)

    r.qty = Edit(r, 40, 22, true, 3)
    r.qty:SetPoint("RIGHT", r.del, "LEFT", -6, 0)
    r.qty:SetJustifyH("CENTER")
    r.qty.commit = function(s) ns.SetQty(r.idx, tonumber(s:GetText()) or 1) end

    r.times = Text(r, 12, C.dim, "CENTER")
    r.times:SetPoint("RIGHT", r.qty, "LEFT", -3, 0)
    r.times:SetText("x")

    -- how many of the second item make ONE of this material (3 wool cloth per bolt)
    r.ratio = Edit(r, 30, 22, true, 3)
    r.ratio:SetPoint("RIGHT", r.times, "LEFT", -8, 0)
    r.ratio:SetJustifyH("CENTER")
    r.ratio.commit = function(s) ns.SetAltQty(r.idx, tonumber(s:GetText()) or 1) end
    r.ratio:SetScript("OnEnter", function(s)
        local m = ns.Work().mats[r.idx]
        GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Select how many items are needed for 1 craft", C.text[1], C.text[2], C.text[3], true)
        if m and m.alt and m.id then
            GameTooltip:AddLine(("%d x %s = 1 x %s"):format(m.altQty or 1, ns.ItemName(m.alt), ns.ItemName(m.id)),
                C.text[1], C.text[2], C.text[3], true)
        end
        GameTooltip:Show()
    end)
    r.ratio:SetScript("OnLeave", function() GameTooltip:Hide() end)

    r.alt = IconButton(r, 22)
    r.alt:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.alt:SetPoint("RIGHT", r.ratio, "LEFT", -3, 0)
    r.alt.plus = Text(r.alt, 16, C.text, "CENTER")
    r.alt.plus:SetPoint("CENTER", 0, 1)
    r.alt.plus:SetText("+")
    r.alt:SetScript("OnClick", function(_, button)
        if button == "RightButton" then ns.SetAlt(r.idx, nil) else OpenPicker(win, "alt", r.idx) end
    end)
    r.alt.tip = function(s)
        local m = ns.Work().mats[r.idx]
        if m and m.alt then
            ItemTip(s, m.alt, "Click to change, right-click to remove.")
        else
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine("Also accept another item", 1, 1, 1)
            GameTooltip:AddLine("Select how many items are needed for 1 craft", C.text[1], C.text[2], C.text[3], true)
            GameTooltip:Show()
        end
    end

    r.nameBtn = CreateFrame("Button", nil, r)
    r.nameBtn:SetPoint("LEFT", r.iconBtn, "RIGHT", 8, 0)
    r.nameBtn:SetPoint("RIGHT", r.alt, "LEFT", -6, 0)
    r.nameBtn:SetHeight(28)
    r.nameBtn:SetScript("OnClick", function() OpenPicker(win, "mat", r.idx) end)
    r.name = Text(r.nameBtn, 12, C.text)
    r.name:SetAllPoints()
    r.name:SetWordWrap(false)
    local function wheel(_,delta)
        local scroll=win.matScroll
        scroll:GetScript("OnMouseWheel")(scroll,delta)
    end
    for _,widget in ipairs({r,r.iconBtn,r.nameBtn,r.del,r.qty,r.ratio,r.alt}) do
        widget:EnableMouseWheel(true)
        widget:SetScript("OnMouseWheel",wheel)
    end
    return r
end

local function UpdateMats()
    if not win then return end
    local work=ns.Work()
    local mats=work.mats
    if win.lastCraftName~=work.name then
        win.lastCraftName=work.name
        win.matScroll:ScrollToTop()
        if sum and sum.scroll then sum.scroll:ScrollToTop() end
    end
    for i, m in ipairs(mats) do
        if not matRows[i] then matRows[i] = BuildMatRow(i) end
        local r = matRows[i]
        r.idx = i
        r:Show()
        if m.id then
            r.iconBtn.icon:SetTexture(ns.ItemIcon(m.id))
            r.name:SetText(ns.ItemName(m.id))
            r.name:SetTextColor(C.text[1], C.text[2], C.text[3])
        else
            r.iconBtn.icon:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 1)
            r.name:SetText("Choose a material...")
            r.name:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
        end
        if m.alt then
            r.alt.icon:SetTexture(ns.ItemIcon(m.alt))
            r.alt.plus:Hide()
            r.alt.baseBorder = C.border
            SetBorder(r.alt, C.border)
            r.ratio:Show()
            if not r.ratio:HasFocus() then r.ratio:SetText(tostring(m.altQty or 1)) end
        else
            -- empty: a clearly visible box with a "+", not a faded one
            r.alt.icon:SetColorTexture(0.11, 0.115, 0.13, 1)
            r.alt.plus:Show()
            r.alt.baseBorder = { 0.62, 0.64, 0.68, 1 }
            SetBorder(r.alt, r.alt.baseBorder)
            r.ratio:Hide()
        end
        if not r.qty:HasFocus() then r.qty:SetText(tostring(m.qty or 1)) end
    end
    for i = #mats + 1, #matRows do matRows[i]:Hide() end
    Layout()
end

---- recipe tabs (professions) ----
local function MakeTab(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(20)
    b.text = Text(b, 12, C.dim, "CENTER")
    b.text:SetPoint("CENTER", 0, 1)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetColorTexture(1, 1, 1, 0.9)
    b.line:SetHeight(1)
    b.line:SetPoint("BOTTOMLEFT", 4, 0)
    b.line:SetPoint("BOTTOMRIGHT", -4, 0)
    b:SetScript("OnEnter", function(s) s.text:SetTextColor(1, 1, 1) end)
    b:SetScript("OnLeave", function(s)
        local c = s.on and C.gold or C.dim
        s.text:SetTextColor(c[1], c[2], c[3])
    end)
    b:SetScript("OnClick", function(s)
        ns.SetRecipeTab(s.key)
        UI.RefreshRecipes()
    end)
    return b
end

-- Tabs appear only once a recipe from a profession is saved: All, one per
-- profession (that you still have), and Custom for recipes without one.
local function UpdateTabs()
    if not win then return end
    local groups, custom = ns.RecipeGroups()
    local tabs = {}
    if #groups > 0 then
        tabs[1] = { key = "all", name = "All" }
        for _, g in ipairs(groups) do tabs[#tabs + 1] = g end
        if custom then tabs[#tabs + 1] = { key = "custom", name = "Custom" } end
    end
    local active, found = ns.RecipeTab(), (#tabs == 0)
    for _, t in ipairs(tabs) do if t.key == active then found = true end end
    if not found or #tabs == 0 then active = "all"; ns.SetRecipeTab("all") end
    win.activeTab = active

    local x, y = 0, 0
    for i, t in ipairs(tabs) do
        local b = win.tabs[i]
        if not b then b = MakeTab(win.tabRow); win.tabs[i] = b end
        b.key = t.key
        b.text:SetText(t.name)
        local w = max(34, b.text:GetStringWidth() + 18)
        if x > 0 and x + w > INNER then x = 0; y = y + 22 end      -- wrap onto a second row
        b:SetWidth(w)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", win.tabRow, "TOPLEFT", x, -y)
        b.on = (t.key == active)
        local c = b.on and C.gold or C.dim
        b.text:SetTextColor(c[1], c[2], c[3])
        b.line:SetShown(b.on)
        b:Show()
        x = x + w + 2
    end
    for i = #tabs + 1, #win.tabs do win.tabs[i]:Hide() end
    win.tabH = (#tabs > 0) and (y + 22) or 0
    win.tabRow:SetShown(#tabs > 0)
    Layout()
end

---- recipes ----
local function UpdateRecipes()
    if not win then return end
    local recipes=ns.VisibleRecipes(win.activeTab)
    local sameTab=win.lastRecipeTab==win.activeTab
    win.lastRecipeTab=win.activeTab
    recList:SetData(recipes,sameTab)
    recList:SetVisibleRows(max(1,min(RECIPE_ROWS,#recipes)))
    Layout()
    if not nameEdit:HasFocus() then nameEdit:SetText(ns.Work().name or "") end
    local dirty = ns.IsDirty()
    saveBtn:SetPrimary()
    SetBorder(saveBtn, dirty and C.accent or { C.accent[1], C.accent[2], C.accent[3], 0.35 })
    saveBtn.baseBorder = dirty and C.accent or { C.accent[1], C.accent[2], C.accent[3], 0.35 }
    saveBtn.text:SetText(dirty and "Save*" or "Save")
end

---- summary ----
local function Pool(parent, list, make, i)
    if not list[i] then list[i] = make(parent) end
    list[i]:Show()
    return list[i]
end

local function MakeMatLine(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(22)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("LEFT", 0, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.take = Text(r, 12, C.accent, "RIGHT"); r.take:SetPoint("RIGHT", 0, 0); r.take:SetWidth(46)
    r.mail = Text(r, 12, C.text, "RIGHT"); r.mail:SetPoint("RIGHT", r.take, "LEFT", -6, 0); r.mail:SetWidth(62)
    r.bags = Text(r, 12, C.text, "RIGHT"); r.bags:SetPoint("RIGHT", r.mail, "LEFT", -6, 0); r.bags:SetWidth(56)
    r.name = Text(r, 12, C.gold)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.bags, "LEFT", -6, 0)
    r.name:SetWordWrap(false)
    return r
end

local function MakeCraftMatLine(parent)
    local r=MakeMatLine(parent)
    r.taken=Text(r,12,C.good,"RIGHT")
    r.taken:SetPoint("RIGHT",0,0); r.taken:SetWidth(43)
    r.take:ClearAllPoints(); r.take:SetPoint("RIGHT",r.taken,"LEFT",-4,0); r.take:SetWidth(43)
    r.mail:ClearAllPoints(); r.mail:SetPoint("RIGHT",r.take,"LEFT",-4,0); r.mail:SetWidth(48)
    r.bags:ClearAllPoints(); r.bags:SetPoint("RIGHT",r.mail,"LEFT",-4,0); r.bags:SetWidth(43)
    r:EnableMouse(true); r:EnableMouseWheel(true)
    r:SetScript("OnMouseWheel",function(_,delta) sum.scroll:GetScript("OnMouseWheel")(sum.scroll,delta) end)
    r:SetScript("OnEnter",function(self) if self.itemID then ItemTip(self,self.itemID) end end)
    r:SetScript("OnLeave",function() GameTooltip:Hide() end)
    return r
end

local function MakeStatLine(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(18)
    r.label = Text(r, 12, C.text)
    r.label:SetPoint("LEFT", 0, 0)
    r.value = Text(r, 12, C.accent, "RIGHT")
    r.value:SetPoint("RIGHT", 0, 0)
    return r
end

local function UpdateSummary()
    if not (win and sum) then return end
    local plan = S.plan
    local ses=S.session
    for _, r in ipairs(sum.mrows) do r:Hide() end
    for _, r in ipairs(sum.srows) do r:Hide() end
    sum.head:Hide(); sum.notes:Hide(); sum.empty:Hide()

    local y = 0
    local function stat(label, value, vc)
        local r = Pool(sum, sum.srows, MakeStatLine, sum.nStat + 1)
        sum.nStat = sum.nStat + 1
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", sum, "TOPLEFT", 0, -y)
        r:SetPoint("TOPRIGHT", sum, "TOPRIGHT", 0, -y)
        r.label:SetText(label)
        local c = vc or C.accent
        r.value:SetTextColor(c[1], c[2], c[3])
        r.value:SetText(value)
        y = y + 18
    end
    sum.nStat = 0

    if not plan or #plan.mats == 0 then
        sum.scroll:Hide()
        sum.empty:SetText(S.planFailed and "Planning failed. Try Scan again." or "Add a material above to get started.")
        sum.empty:Show()
        y=24
        stat("Taken this visit", ("%d attachments"):format(ses and ses.atts or 0), C.dim)
        sum.height = y
        Layout()
        return
    end

    local res = plan.result

    -- material table
    sum.head:ClearAllPoints()
    sum.head:SetPoint("TOPLEFT", sum, "TOPLEFT", 0, 0)
    sum.head:SetPoint("TOPRIGHT", sum, "TOPRIGHT", 0, 0)
    sum.head:Show()
    local rowsHeight=min(CRAFT_MAIL_ROWS,#plan.mats)*22
    sum.scroll:ClearAllPoints()
    sum.scroll:SetPoint("TOPLEFT",sum,"TOPLEFT",0,-16)
    sum.scroll:SetPoint("TOPRIGHT",sum,"TOPRIGHT",0,-16)
    sum.scroll:ResizeViewport(rowsHeight)
    sum.scroll:ResizeList(#plan.mats*22)
    sum.scroll:Show()
    for j, info in ipairs(plan.mats) do
        local r = Pool(sum.child, sum.mrows, MakeCraftMatLine, j)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT",sum.child,"TOPLEFT",0,-(j-1)*22)
        r:SetPoint("TOPRIGHT",sum.child,"TOPRIGHT",0,-(j-1)*22)
        local ratio = info.ratio or 1
        local function eq(bars, ores)
            local v = bars + ores / ratio
            if v == floor(v) then return Num(v) end
            return ("%.1f"):format(v)
        end
        local mailBars, mailOres, takeBars, takeOres = 0, 0, 0, 0
        for _, at in ipairs(info.barAll or info.barAttach) do mailBars = mailBars + at.count end
        for _, at in ipairs(info.oreAll or info.oreAttach) do mailOres = mailOres + at.count end
        for _, i in ipairs(res.picks[j].bar) do takeBars = takeBars + info.barAttach[i].count end
        for _, i in ipairs(res.picks[j].ore) do takeOres = takeOres + info.oreAttach[i].count end
        r.itemID=info.m.id
        r.icon:SetTexture(ns.ItemIcon(info.m.id))
        r.name:SetText(ns.ItemName(info.m.id))
        r.bags:SetText(eq(info.bar.have, info.ore.have))
        r.mail:SetText(eq(mailBars, mailOres))
        local take = takeBars + takeOres
        r.take:SetText(take > 0 and (Hex(PaperInk(C.good)) .. eq(takeBars, takeOres) .. "|r") or "0")
        local taken=ses and ((ses.units[info.m.id] or 0)+(info.altId and ses.units[info.altId] or 0)) or 0
        r.taken:SetText(Num(taken))
        r.taken:SetTextColor(unpack(taken>0 and C.good or C.dim))
    end
    y = 16+rowsHeight+8

    stat("Total crafts", Num(res.crafts), res.crafts > 0 and C.good or C.warn)
    if #plan.entries > 0 then
        if res.waste > 0 then
            stat("Left over after crafting", (res.waste == floor(res.waste)) and Num(res.waste) or ("%.1f"):format(res.waste), C.warn)
        else
            stat("Balance", "perfect", C.good)
        end
    end

    y=y+6
    stat("Taken this visit", ("%d attachments"):format(ses and ses.atts or 0), C.dim)

    local notes = {}
    if S.scan and S.scan.hidden > 0 then
        notes[#notes + 1] = ("%d more mails are waiting beyond the 50 the mailbox shows. Take these first, then Scan."):format(S.scan.hidden)
    end
    if #plan.entries == 0 then
        if plan.capacityLimited then
            notes[#notes + 1] = "No more attachments fit without using reserved bag slots."
        else
            notes[#notes + 1] = (res.crafts > 0) and "Nothing more to take: your bags already cover this." or "Nothing to take."
        end
    end
    if #notes > 0 then
        y = y + 6
        sum.notes:ClearAllPoints()
        sum.notes:SetPoint("TOPLEFT", sum, "TOPLEFT", 0, -y)
        sum.notes:SetPoint("TOPRIGHT", sum, "TOPRIGHT", 0, -y)
        sum.notes:SetText(table.concat(notes, "\n"))
        sum.notes:Show()
        y = y + sum.notes:GetStringHeight() + 2
    end

    sum.height = y
    Layout()
end

local function MoneyText(copper)
    copper = max(0, floor(tonumber(copper) or 0))
    local gold = floor(copper / 10000)
    local silver = floor((copper % 10000) / 100)
    local cop = copper % 100
    local parts = {}
    if gold > 0 then parts[#parts + 1] = gold .. "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t" end
    if silver > 0 then parts[#parts + 1] = silver .. "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t" end
    if cop > 0 or #parts == 0 then parts[#parts + 1] = cop .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t" end
    return table.concat(parts, " ")
end

-- Use the native inbox tooltip first: it retains random enchantments,
-- durability and the attachment context used by other tooltip addons.
local function MailItemTip(self, item)
    if not item then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local mail, slot = ns.FindMailTooltipAttachment(item)
    local ok = false
    if mail and GameTooltip.SetInboxItem then
        ok = pcall(GameTooltip.SetInboxItem, GameTooltip, mail, slot)
    end
    if not ok and item.link then
        ok = pcall(GameTooltip.SetHyperlink, GameTooltip, item.link)
    end
    if not ok then
        ok = pcall(GameTooltip.SetItemByID, GameTooltip, item.id)
        if not ok then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. item.id) end
    end
    if item.pending then
        GameTooltip:AddLine("Item details are still loading. Wait for the inbox to refresh.", 1, 0.82, 0, true)
    end
    GameTooltip:Show()
end

-- Keep the existing icon appearance and add only a mouse-sensitive region.
local function MailIconTooltip(row)
    local hover = CreateFrame("Frame", nil, row)
    hover:SetAllPoints(row.icon)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        MailItemTip(self, row.mailItem)
    end)
    local function Hide(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    hover:SetScript("OnLeave", Hide)
    hover:SetScript("OnHide", Hide)
    row.iconHover = hover
end

local function SetMailRowItem(row, item)
    local previous = row.mailItem
    row.mailItem, row.itemID, row.itemKey = item, item.id, item.key
    if previous ~= item and row.iconHover and GameTooltip:IsOwned(row.iconHover) then
        MailItemTip(row.iconHover, item)
    end
end

local UpdateMailOverview

-- Search and sort the cached mailbox snapshot, without rescanning the inbox
-- or changing the quantities selected for withdrawal.
local function FilterMailItems(items, query, sortKey, descending)
    local matches = ns.MailSearchMatcher(query, true)
    local visible = {}
    for _, item in ipairs(items) do
        if matches(item) then
            visible[#visible + 1] = item
        end
    end
    table.sort(visible, function(a, b)
        if sortKey == "value" then
            if (a.value == nil) ~= (b.value == nil) then return a.value ~= nil end
            if a.value ~= b.value then
                if descending then return a.value > b.value end
                return a.value < b.value
            end
        end
        local an, bn = a.name:lower(), b.name:lower()
        if an ~= bn then
            if sortKey == "name" and descending then return an > bn end
            return an < bn
        end
        if a.id ~= b.id then return a.id < b.id end
        return (a.key or "") < (b.key or "")
    end)
    return visible
end

-- Bulk selection follows the same filter as the visible list, including
-- matches below the scroll area. Hidden selections are left unchanged.
local function SelectFilteredMailItems(items, query, requests)
    if not (query or ""):match("%S") then return false end
    local any = false
    for _, item in ipairs(FilterMailItems(items, query, "name", false)) do
        if not item.pending and item.count > 0 then
            requests[item.key] = item.count
            any = true
        end
    end
    return any
end

local function UpdateSearchTake(visible)
    if not (mailSearchTake and mailSearch) then return end
    local query = mailSearch:GetText() or ""
    local searching = query:match("%S") ~= nil
    mailSearchTake:SetShown(searching)
    local ready = false
    if searching and not S.run then
        for _, item in ipairs(visible or FilterMailItems(mailItems, query, mailSort, mailDescending)) do
            if not item.pending and item.count > 0 then ready = true; break end
        end
    end
    mailSearchTake:SetActive(ready)
end

local function RenderMailItems(resetScroll)
    if not mailPanel then return end
    local amount = mailGoldAmount
    local goldRows = amount > 0 and 1 or 0
    local visible = FilterMailItems(mailItems, mailSearch:GetText(), mailSort, mailDescending)
    UpdateSearchTake(visible)
    for i, item in ipairs(visible) do
        local r = mailRows[i]
        if not r then
            r = CreateFrame("Button", nil, mailChild); r:SetHeight(26)
            r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 2, 0); r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
            MailIconTooltip(r)
            local function takeOne()
                if S.run or S.pending or ns.Send.Busy() or not r.mailItem or r.mailItem.pending then return end
                ns.StartTake({[r.itemKey]=1},nil,true)
            end
            r:SetScript("OnClick",takeOne)
            r.iconHover:SetScript("OnMouseUp",function(_,button) if button=="LeftButton" then takeOne() end end)
            r.name = Text(r, 12, C.text)
            r.name:SetWordWrap(false)
            r.value = Text(r, 11, C.text, "RIGHT")
            r.value:SetWordWrap(false)
            Paper(r,false,r.name,r.value)
            r.qty = Edit(r, 42, 21, true, 6); r.qty:SetPoint("RIGHT", r, "RIGHT", -28, 0); r.qty:SetJustifyH("CENTER")
            r.max = Button(r, "Max", 28, 21, function(b)
                local row = b:GetParent()
                row.qty:ClearFocus()
                mailPriority=row.itemKey
                mailRequests[row.itemKey]=row.available or 0
                UpdateMailOverview()
            end)
            r.max:SetPoint("RIGHT", r, "RIGHT", 0, 0)
            r.qty:SetScript("OnTextChanged", function(box, user)
                if user and not S.run then
                    local row=box:GetParent()
                    mailPriority=row.itemKey
                    mailRequests[row.itemKey]=max(0,floor(tonumber(box:GetText()) or 0))
                    UpdateMailOverview()
                end
            end)
            r.qty.commit=function(box)
                local row=box:GetParent()
                box:SetText(tostring(mailRequests[row.itemKey] or 0))
            end
            r.qty:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
            mailRows[i] = r
        end
        if r.itemKey ~= item.key then r.qty:ClearFocus() end
        SetMailRowItem(r, item)
        r.available = item.count
        r.icon:SetTexture(ns.ItemIcon(item.id))
        r.name:SetText(Hex(PaperInk(C.gold)) .. Num(item.count) .. "|r x " .. item.name)
        local value = item.value
        r.value:ClearAllPoints()
        r.value:SetPoint("RIGHT", r.qty, "LEFT", -7, 0)
        r.value:SetText(value and MoneyText(value) or "")
        r.value:SetShown(value ~= nil)
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        if value then
            r.value:SetWidth(max(1, r.value:GetStringWidth()))
            r.name:SetPoint("RIGHT", r.value, "LEFT", -7, 0)
        else
            r.name:SetPoint("RIGHT", r.qty, "LEFT", -7, 0)
        end
        r.max:SetActive(not S.run and not item.pending)
        r.qty:SetEnabled(not S.run and not item.pending)
        if not r.qty:HasFocus() then r.qty:SetText(tostring(mailRequests[item.key] or 0)) end
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", mailChild, "TOPLEFT", 0, -(i - 1 + goldRows) * 28); r:SetPoint("TOPRIGHT", mailChild, "TOPRIGHT", 0, -(i - 1 + goldRows) * 28); r:Show()
    end
    for i = #visible + 1, #mailRows do mailRows[i]:Hide() end
    local r = mailRows.moneyRow
    if not r then
        r = CreateFrame("Button", nil, mailChild)
        mailRows.moneyRow = r
        r:SetHeight(26)
        local function takeCurrency()
            if S.run or S.pending or ns.Send.Busy() then return end
            local _, value=ns.MailMoney()
            if value>0 then ns.StartTake({},value,true) end
        end
        r:SetScript("OnClick",takeCurrency)
        local icon = IconButton(r,22)
        icon:SetPoint("LEFT",2,0)
        icon.icon:SetTexture([[Interface\MoneyFrame\UI-GoldIcon]])
        icon:SetScript("OnClick",takeCurrency)
        local label = Text(r,12,C.text)
        label:SetPoint("LEFT",icon,"RIGHT",6,0)
        label:SetText("Gold")
        r.take = Button(r,"Take",48,22,takeCurrency)
        r.take:SetPoint("RIGHT")
        r.value = Text(r,12,C.text,"RIGHT")
        r.value:SetPoint("RIGHT",r.take,"LEFT",-8,0)
        Paper(r,false,label,r.value)
    end
    r.value:SetText(MoneyText(amount))
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT",0,0)
    r:SetPoint("TOPRIGHT",0,0)
    r:SetShown(amount > 0)
    r.take:SetActive(not S.run)
    local empty = #visible == 0 and (mailSearch:GetText() or ""):match("%S") ~= nil
    mailNoMatches:ClearAllPoints()
    mailNoMatches:SetPoint("TOPLEFT", mailChild, "TOPLEFT", 4, -(goldRows * 28 + 6))
    mailNoMatches:SetShown(empty)
    mailScroll:ResizeList((#visible + goldRows + (empty and 1 or 0))*28)
    if resetScroll then mailScroll:ScrollToTop() end
end


local function UpdateMailList()
    if not mailPanel then return end
    mailItems = ns.MailInventory()
    local available = {}
    for _, item in ipairs(mailItems) do
        mailDetails[item.key] = item
        item.value = ns.MailInventoryValue(item)
        available[item.key] = true
    end
    for id in pairs(mailRequests) do
        if not available[id] and not (S.session and S.session.variants[id]) then mailRequests[id] = nil end
    end
    local _, amount = ns.MailMoney()
    mailGoldAmount = amount
    if not S.run and gold ~= amount then gold = nil end
    RenderMailItems(false)
    UpdateMailOverview()
end

local function RemoveInboxSelection(key)
    if S.run or ns.Send.Busy() then return end
    if S.codPrompt and not ns.CloseDialogs() then return end
    S.pending=nil
    for _,row in ipairs(mailRows) do
        if row.itemKey==key then row.qty:ClearFocus() end
    end
    mailRequests[key]=nil
    RenderMailItems(false)
    UpdateMailOverview()
end

UpdateMailOverview = function()
    if not mailSummary then return end
    if not S.run then
        local _,fit=ns.PlanInboxWithdrawal(mailRequests,nil,false,true,mailPriority)
        for key,amount in pairs(mailRequests) do
            mailRequests[key]=min(amount,fit[key] or 0)
        end
        for _,row in ipairs(mailRows) do
            if row.itemKey and not row.qty:HasFocus() then
                row.qty:SetText(tostring(mailRequests[row.itemKey] or 0))
            end
        end
    end
    local mailN, bagN = ns.CountsForPicker(true)
    local ses = S.session or { variants = {}, atts = 0, money = 0 }
    local selected = {}
    for key, amount in pairs(mailRequests) do
        local detail = mailDetails[key]
        if detail and amount and (amount > 0 or ses.variants[key]) then
            selected[#selected + 1] = { id = detail.id, key = key, count = mailN[key] or 0, detail = detail }
        end
    end
    table.sort(selected, function(a, b)
        if a.detail.name ~= b.detail.name then return a.detail.name < b.detail.name end
        return a.key < b.key
    end)
    local _, amount = ns.MailMoney()
    mailGoldAmount = amount
    local show = gold and amount > 0
    local goldRows = show and 1 or 0
    for _, row in ipairs(mailSummaryRows) do row:Hide() end
    for i, item in ipairs(selected) do
        local r = mailSummaryRows[i]
        if not r then
            r = MakeMatLine(mailSummary)
            MailIconTooltip(r)
            r:EnableMouse(true)
            local function remove(_,button)
                if button=="LeftButton" and r.itemKey then RemoveInboxSelection(r.itemKey) end
            end
            r:SetScript("OnMouseUp",remove)
            r.iconHover:SetScript("OnMouseUp",remove)
            mailSummaryRows[i] = r
        end
        SetMailRowItem(r, item.detail)
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", mailSummary, "TOPLEFT", 0, -(i - 1 + goldRows) * 22); r:SetPoint("TOPRIGHT", mailSummary, "TOPRIGHT", 0, -(i - 1 + goldRows) * 22)
        r.icon:SetTexture(ns.ItemIcon(item.id)); r.name:SetText(item.detail.name)
        r.bags:SetText(Num(bagN[item.key] or 0)); r.mail:SetText(Num(mailN[item.key] or 0))
        r.take:SetText(Num(ses.variants[item.key] or 0)); r:Show()
    end
    local row = mailSummary.gold
    if not row then
        row = MakeStatLine(mailSummary)
        row.label:SetText("Gold to withdraw")
        mailSummary.gold = row
    end
    row:SetShown(show and true or false)
    if show then
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",0,0)
        row:SetPoint("TOPRIGHT",0,0)
        row.value:SetText(MoneyText(amount))
    end
    local mr = mailRows.moneyRow
    if mr then
        mr.take.text:SetText(gold and "Undo" or "Take")
        mr.take:SetActive(not S.run)
        mr.value:SetText(MoneyText(amount))
    end
    preview:ResizeList((#selected + goldRows)*22)
    local warning=S.bagFullWarning and not S.run
    mailOverview:SetText(warning and "Bags are full" or ("Taken this visit   " .. Num(ses.atts) .. " attachments"))
    mailOverview:SetTextColor(unpack(warning and C.bad or C.dim))
    local any = false
    for _, item in ipairs(selected) do if item.count > 0 and mailRequests[item.key] > 0 then any = true break end end
    local ready=(any or show) and not S.run and not ns.Send.Busy()
    btnTake:SetActive(ready)
    btnTake:SetReady(ready)

end

-- Clear all withdrawal selections, including rows hidden by a search.
-- Do not reset the mailbox visit, search, or sort order.
local function ClearInboxSelection()
    if S.run or ns.Send.Busy() then return end
    if S.codPrompt and not ns.CloseDialogs() then return end
    S.pending = nil
    for _, row in ipairs(mailRows) do row.qty:ClearFocus() end
    mailRequests, gold = {}, nil
    RenderMailItems(false)
    UpdateMailOverview()
end

local function UpdateNavButtons()
    if not (win and win.craftBtn) then return end
    local active=not (ns.Send.Active() or S.run)
    for _, button in ipairs({ win.craftBtn, win.mailBtn, win.sendBtn }) do button:SetActive(active) end
    local function mark(button, selected)
        local c = selected and C.gold or C.dim
        button.text:SetTextColor(c[1], c[2], c[3])
        button.baseBorder = selected and C.accent or C.border
        MarkTab(button,selected)
        SetBorder(button, button.baseBorder)
    end
    mark(win.craftBtn, not win.mailMode and not win.sendMode)
    mark(win.mailBtn, win.mailMode)
    mark(win.sendBtn, win.sendMode)
end

local function UpdateButtons()
    if not win then return end
    local plan = S.plan
    if win.mailMode then
        UpdateMailOverview()
    else
        local ready=plan~=nil and #plan.entries>0 and not S.run and not ns.Send.Busy()
        btnTake:SetActive(ready)
        btnTake:SetReady(ready)
    end
    for _, row in ipairs(mailRows) do
        local ready = row.mailItem and not row.mailItem.pending
        row.max:SetActive(not S.run and ready)
        row.qty:SetEnabled(not S.run and ready)
        if S.run then row.qty:ClearFocus() end
    end
    UpdateSearchTake()
    btnStop:SetActive(S.run ~= nil)
    btnScan.text:SetText(win.mailMode and "Clear" or "Scan")
    btnScan:SetActive(S.run == nil and not ns.Send.Busy())
    if ns.Send.Busy() then btnTake:SetActive(false) end
    UpdateNavButtons()
end

local function UpdateProgress()
    if not (win and prog) then return end
    local run = S.run
    if not run then return end
    local frac = run.total > 0 and min(1, run.taken / run.total) or 0
    prog.fill:SetWidth(max(1, (INNER - 2) * frac))
    prog.text:SetText(("%s  %d / %d"):format(S.progressHead or "Taking...", run.taken, run.total))
    if win.mailMode then UpdateMailOverview() end
end

---- window ----
local originalMailPoints, originalMailClamped
-- Blizzard may show its load-on-demand mailbox before MAIL_SHOW arrives.
-- Mask only its appearance during that transition, never hide the frame.
-- Restore the precise prior alpha immediately after moving it off screen.
local maskedMailbox,maskedAlpha,maskToken
local function RestoreNativeMask()
    if maskedMailbox then
        local frame,alpha=maskedMailbox,maskedAlpha
        maskedMailbox,maskedAlpha,maskToken=nil,nil,nil
        frame:SetAlpha(alpha)
    end
end
local function MaskNativeMailbox()
    if not (ns.db and (ns.db.replaceMailbox and not ns.db.craftOnly) and MailFrame and MailFrame.GetAlpha and MailFrame.SetAlpha) then return end
    if originalMailPoints or (win and win.nativeFallback and MailFrame:IsShown()) then return end
    if maskedMailbox==MailFrame then MailFrame:SetAlpha(0); return end
    RestoreNativeMask()
    maskedMailbox,maskedAlpha=MailFrame,MailFrame:GetAlpha()
    local token={}; maskToken=token
    MailFrame:SetAlpha(0)
    -- Fail open if MAIL_SHOW or coordinate setup fails; never leave an
    -- inaccessible native mailbox behind an invisible window.
    if MailFrame:IsShown() then
        C_Timer.After(0.5,function() if maskToken==token then RestoreNativeMask() end end)
    end
end
local function ArmMailboxMask()
    if not (ns.db and MailFrame) then return end
    if not MailFrame.mailBuddyMaskHook then
        MailFrame.mailBuddyMaskHook=true
        MailFrame:HookScript("OnShow",function()
            if win then win.nativeFallback=false end
            -- A pre-armed hidden mailbox needs its own visible-frame timeout.
            MaskNativeMailbox()
            local token=maskToken
            if token then C_Timer.After(0.5,function() if maskToken==token then RestoreNativeMask() end end) end
        end)
        MailFrame:HookScript("OnHide",RestoreNativeMask)
    end
    if (ns.db.replaceMailbox and not ns.db.craftOnly) then MaskNativeMailbox() else RestoreNativeMask() end
end
local function RestoreMailbox()
    RestoreNativeMask()
    if not originalMailPoints or not MailFrame then return end
    MailFrame:ClearAllPoints()
    for _,p in ipairs(originalMailPoints) do MailFrame:SetPoint(p[1],p[2],p[3],p[4],p[5]) end
    if originalMailClamped~=nil and MailFrame.SetClampedToScreen then MailFrame:SetClampedToScreen(originalMailClamped) end
    originalMailPoints,originalMailClamped=nil,nil
end

local function AnchorToggle()
    if not toggle then return end
    toggle:ClearAllPoints()
    toggle:SetShown(not originalMailPoints)
    local tab = _G.MailFrameTab2
    if tab and tab:IsShown() then
        toggle:SetPoint("LEFT", tab, "RIGHT", 10, 0)
    else
        toggle:SetPoint("TOPRIGHT", MailFrame, "BOTTOMRIGHT", -8, -2)
    end
end

-- Keep the optional fallback in settings, not in the compact title bar.
local function UpdateNativeFallbackButton()
    local b=settings and settings.nativeBtn
    if not b then return end
    b.text:SetText(win and win.nativeFallback and "MailBuddy only" or "Blizzard inbox")
    b:SetActive((ns.db.replaceMailbox and not ns.db.craftOnly) and win and MailFrame and MailFrame:IsShown()
        and not ns.Send.Busy() and not S.run and not (ns.MailReview and ns.MailReview.deleting))
end

-- Keep MailFrame shown to preserve Blizzard's mail interaction/lifecycle.
-- Relocate its visual window only, saving the exact original anchor(s).
local function ApplyMailboxPresentation()
    if not (win and MailFrame and MailFrame:IsShown()) then return end
    local replace=(ns.db.replaceMailbox and not ns.db.craftOnly) and not win.nativeFallback and win:IsShown()
    if replace and not originalMailPoints then
        local left, top=MailFrame:GetLeft(),MailFrame:GetTop()
        local scale=MailFrame:GetEffectiveScale()/UIParent:GetEffectiveScale()
        if not (ns.Plain(left) and ns.Plain(top) and ns.Plain(scale)) then return end
        local points={}
        for i=1,MailFrame:GetNumPoints() do
            local a,b,c,d,e=MailFrame:GetPoint(i); points[#points+1]={a,b,c,d,e}
        end
        if #points==0 then return end
        originalMailPoints=points
        if MailFrame.IsClampedToScreen and MailFrame.SetClampedToScreen then
            originalMailClamped=MailFrame:IsClampedToScreen(); MailFrame:SetClampedToScreen(false)
        end
        if OpenMailFrame and OpenMailFrame:IsShown() and HideUIPanel then HideUIPanel(OpenMailFrame) end
        win:ClearAllPoints()
        local ratio=UIParent:GetEffectiveScale()/win:GetEffectiveScale()
        win:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",left*scale*ratio,top*scale*ratio)
        MailFrame:ClearAllPoints()
        MailFrame:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",-10000,-10000)
    elseif replace and originalMailPoints then
        local left=MailFrame:GetLeft()
        if ns.Plain(left) and left > -5000 then
            MailFrame:ClearAllPoints()
            MailFrame:SetPoint("TOPLEFT",UIParent,"BOTTOMLEFT",-10000,-10000)
        end
    elseif not replace then
        RestoreMailbox()
        win:ClearAllPoints()
        win:SetPoint("TOPLEFT",MailFrame,"TOPRIGHT",4,0)
    end
    RestoreNativeMask()
    UpdateNativeFallbackButton()
    AnchorToggle()
end
UI.ApplyMailboxPresentation=ApplyMailboxPresentation

local function ToggleBlizzardMailbox()
    if not ((ns.db.replaceMailbox and not ns.db.craftOnly) and win and MailFrame and MailFrame:IsShown()) then return false end
    if ns.Send.Busy() or S.run or (ns.MailReview and ns.MailReview.deleting) then return false end
    win.nativeFallback=not win.nativeFallback
    ApplyMailboxPresentation()
    if win.nativeFallback and MailFrameTab_OnClick then pcall(MailFrameTab_OnClick,nil,1) end
    return true
end

local function SetWindowShown(v)
    if not win then return end
    if not v and ns.Send.Active() then ns.Send.Stop(); return end
    if not v and originalMailPoints then
        RestoreMailbox()
        if HideUIPanel then HideUIPanel(MailFrame) else MailFrame:Hide() end
        return
    end
    win:SetShown(v)
    ns.db.windowByChar[ns.CharKey()] = v and true or false
    S.watching = v and true or false
    if v then ns.Refresh(true) end
    ApplyMailboxPresentation()
    if toggle then SetBorder(toggle, v and C.accent or C.border) end
end

local function BuildMailControls(parent)
    local controls = CreateFrame("Frame", nil, parent)
    controls:SetPoint("TOPLEFT", 0, -24)
    controls:SetPoint("TOPRIGHT", 0, -24)
    controls:SetHeight(42)
    local searchWidth = floor(INNER * 2 / 3)
    mailSearch = Edit(controls, searchWidth, 24, false, 80)
    mailSearch:SetPoint("TOPLEFT", 0, 0)
    mailSearch:SetTextInsets(6, 24, 0, 0)
    local placeholder = Text(mailSearch, 12, C.dim)
    placeholder:SetPoint("LEFT", 6, 0)
    placeholder:SetText("Search items or categories...")

    -- The clear button overlaps the edit box: put it in a higher-level
    -- child frame so the edit box cannot intercept clicks on the button.
    local clear = Button(mailSearch, "x", 18, 18, function()
        mailSearch:ClearFocus()
        mailSearch:SetText("")
    end)
    clear:SetPoint("RIGHT", mailSearch, "RIGHT", -3, 0)
    clear:SetFrameLevel(mailSearch:GetFrameLevel() + 2)
    clear:EnableMouse(true)
    clear:RegisterForClicks("LeftButtonUp")
    clear:Hide()

    mailSearchTake = Button(controls, "Select all", INNER - searchWidth - 6, 24, function()
        if S.run then return end
        if not SelectFilteredMailItems(mailItems, mailSearch:GetText(), mailRequests) then return end
        mailPriority=nil
        mailSearch:ClearFocus()
        for _, row in ipairs(mailRows) do row.qty:ClearFocus() end
        RenderMailItems(false)
        UpdateMailOverview()
    end)
    mailSearchTake:SetPoint("TOPRIGHT", 0, 0)
    mailSearchTake:Hide()

    local headings = {}
    local function RefreshHeadings()
        for key, b in pairs(headings) do
            local selected = mailSort == key
            local down = selected and mailDescending or (not selected and key == "value")
            local color = selected and C.gold or C.dim
            b.label:SetTextColor(color[1], color[2], color[3])
            b.chevron:SetTexCoord(0, 1, down and 1 or 0, down and 0 or 1)
            b.chevron:SetVertexColor(color[1], color[2], color[3], 1)
        end
    end
    local function Heading(key, label)
        local b = CreateFrame("Button", nil, controls)
        b:SetSize(84, 16)
        b.label = Text(b, 11, C.dim)
        b.label:SetPoint("LEFT", 0, 0)
        b.label:SetText(label)
        b.chevron = b:CreateTexture(nil, "ARTWORK")
        b.chevron:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Media\\sort-chevron.tga")
        b.chevron:SetSize(12, 12)
        b.chevron:SetPoint("LEFT", b.label, "RIGHT", 3, 0)
        headings[key] = b
        b:SetScript("OnEnter", function(self)
            self.label:SetTextColor(1,1,1)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Sort by " .. label:lower())
            GameTooltip:AddLine("Click again to reverse the order.", 0.8,0.8,0.8)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function()
            RefreshHeadings()
            if GameTooltip:IsOwned(b) then GameTooltip:Hide() end
        end)
        b:SetScript("OnClick", function()
            if mailSort == key then
                mailDescending = not mailDescending
            else
                mailSort = key
                mailDescending = key == "value"
            end
            RefreshHeadings()
            RenderMailItems(true)
        end)
        return b
    end
    Heading("name", "Name"):SetPoint("BOTTOMLEFT", 30, 0)
    local value = Heading("value", "Value")
    value:SetWidth(58)
    value:SetPoint("BOTTOMRIGHT", -SCROLL_GUTTER-76, 0)
    value.label:ClearAllPoints()
    value.label:SetPoint("RIGHT", value, "RIGHT", -15, 0)
    RefreshHeadings()

    mailSearch:SetScript("OnTextChanged", function(self)
        local empty = (self:GetText() or "") == ""
        placeholder:SetShown(empty)
        clear:SetShown(not empty)
        RenderMailItems(true)
    end)
    SearchSuggestions(mailSearch,true)
    return controls
end

-- Separate builders to keep each closure below WoW's 60-upvalue limit.
local function BuildWindowHeader()
    -- A compact attached tab base, only as wide as the three tabs plus
    -- their padding, rather than a full-width strip.
    local nav = CreateFrame("Frame", nil, win)
    nav:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 0, 1)
    nav:SetSize(3*TAB_W+4*TAB_GAP,NAV_H)
    Box(nav,C.bg,C.border)

    -- title bar
    local bar = CreateFrame("Frame", nil, win)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(TITLE_H - 2)
    Box(bar, C.panel, C.panel)
    local title = Text(bar, 14, C.gold, "CENTER")
    title:SetPoint("CENTER")
    title:SetText("MailBuddy")
    local function switch(tab)
        if ns.db.craftOnly and tab~="craft" then return end
        if ns.Send.Active() or S.run or not ns.CloseDialogs() then return end
        win.mailMode,win.sendMode=tab=="inbox",tab=="send"
        ns.SetMainTab(tab)
        if not win.sendMode then ns.Send.Release() end
        if win.mailMode then UpdateMailList()
        elseif win.sendMode then win.sendUI:Refresh()
        else UpdateTabs(); UpdateRecipes(); UpdateMats() end
        UpdateButtons(); UpdateNavButtons(); Layout()
    end
    win.switchTab=switch
    win.mailBtn=Button(nav,"Inbox",TAB_W,TAB_H,function() switch("inbox") end)
    win.mailBtn:SetPoint("LEFT",TAB_GAP,0)
    win.sendBtn=Button(nav,"Send",TAB_W,TAB_H,function() switch("send") end)
    win.sendBtn:SetPoint("LEFT",win.mailBtn,"RIGHT",TAB_GAP,0)
    win.craftBtn=Button(nav,"Craft",TAB_W,TAB_H,function() switch("craft") end)
    win.craftBtn:SetPoint("LEFT",win.sendBtn,"RIGHT",TAB_GAP,0)
    local close = Button(bar, "x", 22, 22, function() SetWindowShown(false) end)
    close:SetPoint("RIGHT", -8, 0)
    local gear = IconButton(bar, 22)
    gear:SetPoint("RIGHT", close, "LEFT", -5, 0)
    gear.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gear.tip = function(s)
        GameTooltip:SetOwner(s, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Settings", 1, 1, 1)
        GameTooltip:Show()
    end
    gear:SetScript("OnClick", function() UI.ToggleSettings() end)
    win.statsBtn=IconButton(bar,22)
    win.statsBtn:SetPoint("RIGHT",gear,"LEFT",-5,0)
    win.statsBtn.icon:SetTexture([[Interface\Icons\Trade_BlackSmithing]])
    win.statsBtn.tip=function(b)
        GameTooltip:SetOwner(b,"ANCHOR_BOTTOM"); GameTooltip:AddLine("Crafting stats",1,1,1); GameTooltip:Show()
    end
    win.statsBtn:SetScript("OnClick",function() UI.ToggleStats() end)
    local messages=Button(bar,"Mailbox",88,22,function() if win.reviewUI then win.reviewUI.Open() end end)
    messages:SetPoint("LEFT",8,0)
    win.messagesBtn=messages
    local function badge(color)
        local b=CreateFrame("Frame",nil,messages)
        b:SetSize(14,14); b:SetFrameLevel(messages:GetFrameLevel()+2)
        local bg=b:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(unpack(color))
        b.text=Text(b,10,{0.04,0.04,0.04},"CENTER"); b.text:SetPoint("CENTER",0,0)
        b:Hide(); return b
    end
    local unread,expiry=badge(C.warn),badge(C.bad)
    function win:ApplyCraftMode()
        local full=not ns.db.craftOnly
        nav:SetShown(full)
        messages:SetShown(full)
    end
    win:ApplyCraftMode()
    function win:RefreshMessageNotice()
        if ns.db.craftOnly then return end
        local n=ns.MailReview.UnreadTextCount()
        local e=ns.MailReview.ExpiryCount()
        unread:SetShown(n>0); expiry:SetShown(e>0)
        unread.text:SetText(tostring(n)); expiry.text:SetText(tostring(e))
        expiry:ClearAllPoints(); expiry:SetPoint("TOPRIGHT",messages,"TOPRIGHT",4,4)
        unread:ClearAllPoints(); unread:SetPoint("TOPRIGHT",messages,"TOPRIGHT",e>0 and -12 or 4,4)
    end
    messages:HookScript("OnEnter",function()
        GameTooltip:SetOwner(messages,"ANCHOR_BOTTOM")
        GameTooltip:AddLine("Mailbox",1,1,1)
        local n,e=ns.MailReview.UnreadTextCount(),ns.MailReview.ExpiryCount()
        if n>0 then GameTooltip:AddLine(n.." unread text mail",unpack(C.warn)) end
        if e>0 then GameTooltip:AddLine(e.." mail expiring within 7 days",unpack(C.bad)) end
        GameTooltip:Show()
    end)
    messages:HookScript("OnLeave",function() GameTooltip:Hide() end)
end

local function BuildCraftPane()
    local pane=CreateFrame("Frame",nil,win)
    pane:SetAllPoints(win)
    win.craftPane=pane
    -- recipes
    hRec = Header(pane, "Recipes")
    win.tabRow = CreateFrame("Frame", nil, pane)
    win.tabs, win.tabH = {}, 0
    recList = List(pane, RECIPE_ROWS, 22, INNER, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", 8, 0)
        r.name:SetPoint("RIGHT", r, "RIGHT", -28, 0)
        r.name:SetWordWrap(false)
        r.del = CreateFrame("Button", nil, r)
        r.del:SetSize(22, 22)
        r.del:SetPoint("RIGHT", 0, 0)
        r.del.text = Text(r.del, 12, C.dim, "CENTER")
        r.del.text:SetPoint("CENTER")
        r.del.text:SetText("x")
        r.del:EnableMouseWheel(true)
        r.del:SetScript("OnMouseWheel",function(_,delta) recList.offset=recList.offset-delta; recList:Update() end)
        r.del:SetScript("OnEnter", function(s)
            s.text:SetTextColor(C.bad[1], C.bad[2], C.bad[3])
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:AddLine(s.armed and "Click again to delete" or "Delete recipe", 1, 1, 1)
            GameTooltip:Show()
        end)
        r.del:SetScript("OnLeave", function(s)
            local c = s.armed and C.bad or C.dim
            s.text:SetTextColor(c[1], c[2], c[3])
            GameTooltip:Hide()
        end)
        r.del:SetScript("OnClick", function(s)
            if s.armed then
                s.armed = nil
                ns.DeleteRecipe(r.recipe)
            else
                s.armed = true
                s.text:SetText("?")
                C_Timer.After(3, function() s.armed = nil; s.text:SetText("x") end)
            end
        end)
        r:SetScript("OnEnter", function(s) s.bgTex:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.12) end)
        r:SetScript("OnLeave", function(s) s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], s.selected and 1 or 0) end)
        r:SetScript("OnClick", function(s) ns.LoadRecipe(s.recipe) end)
    end, function(r, rec)
        r.recipe = rec.name
        r.del.armed = nil
        r.del.text:SetText("x")
        local sel = (ns.Work().name or ""):lower() == rec.name:lower()
        r.selected = sel
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], sel and 1 or 0)
        r.name:SetText(rec.name .. ((sel and ns.IsDirty()) and Hex(PaperInk(C.warn)) .. "  (edited)|r" or ""))
        local c = sel and C.accent or C.text
        r.name:SetTextColor(c[1], c[2], c[3])
    end)

    local scroll=CreateFrame("ScrollFrame",nil,pane)
    local child=CreateFrame("Frame",nil,scroll)
    scroll:SetScrollChild(child)
    scroll:SetSize(INNER,1)
    ScrollBar(scroll,child,1)
    win.matScroll,win.matChild=scroll,child
    local nameRow = CreateFrame("Frame", nil, pane)
    win.nameRow = nameRow
    newBtn = Button(nameRow, "New", 46, 24, function() ns.NewRecipe() end)
    newBtn:SetPoint("LEFT", 0, 0)
    saveBtn = Button(nameRow, "Save", 56, 24, function()
        local ok, err = ns.SaveRecipe(nameEdit:GetText())
        if not ok then ns.Print(err) end
    end)
    saveBtn:SetPoint("RIGHT", 0, 0)
    saveBtn:SetPrimary()
    nameEdit = Edit(nameRow, 100, 24, false, 30)
    nameEdit:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
    nameEdit:SetPoint("RIGHT", saveBtn, "LEFT", -6, 0)
    nameEdit:SetScript("OnEnterPressed", function(s)
        s:ClearFocus()
        local ok, err = ns.SaveRecipe(s:GetText())
        if not ok then ns.Print(err) end
    end)
    nameEdit:SetScript("OnTextChanged", function(s, user)
        if user then ns.Work().name = s:GetText() end
    end)

    -- materials
    hMats = Header(pane, "Materials")
    local addRow = CreateFrame("Frame", nil, pane)
    win.addRow = addRow
    addBtn = Button(addRow, "+  Add material", 120, 24, function()
        local i = ns.AddMaterial()
        UpdateMats()
        OpenPicker(win, "mat", i)
    end)
    addBtn:SetPoint("LEFT", 0, 0)
    local browseBtn = Button(addRow, "From a profession recipe", 100, 24, function() OpenBrowser(win) end)
    browseBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
    browseBtn:SetPoint("RIGHT", 0, 0)

    -- mailbox summary
    hSum = Header(pane, "Mailbox")
    sum = CreateFrame("Frame", nil, pane)
    sum.mrows, sum.srows, sum.nStat = {}, {}, 0
    sum.head = CreateFrame("Frame", nil, sum)
    sum.head:SetHeight(16)
    sum.scroll=CreateFrame("ScrollFrame",nil,sum)
    sum.child=CreateFrame("Frame",nil,sum.scroll)
    sum.scroll:SetScrollChild(sum.child)
    sum.scroll:SetSize(INNER,88)
    ScrollBar(sum.scroll,sum.child,88)
    do
        local h = sum.head
        local function lab(text, w, anchor, rel, x)
            local fs = Text(h, 10, C.dim, "RIGHT")
            fs:SetWidth(w)
            fs:SetPoint("RIGHT", rel, anchor, x, 0)
            fs:SetText(text)
            return fs
        end
        local taken=lab("TAKEN",43,"RIGHT",h,-SCROLL_GUTTER)
        local t=lab("TAKE",43,"LEFT",taken,-4)
        local m=lab("MAIL",48,"LEFT",t,-4)
        lab("BAGS",43,"LEFT",m,-4)
    end
    sum.notes = Text(sum, 11, C.warn)
    sum.notes:SetWordWrap(true)
    sum.empty = Text(sum, 12, C.dim)
    sum.empty:SetPoint("TOPLEFT", 0, -4)
end

local function BuildInboxPane()
    mailPanel = CreateFrame("Frame", nil, win)
    mailPanel:SetHeight(MAIN_H-TITLE_H-6-44)
    local inboxHeader=Header(mailPanel,"Mailbox")
    inboxHeader:SetPoint("TOPLEFT",0,0); inboxHeader:SetPoint("TOPRIGHT",0,0); inboxHeader:SetHeight(20)
    mailScroll = CreateFrame("ScrollFrame", nil, mailPanel)
    mailScroll:SetPoint("TOPLEFT", 0, -68); mailScroll:SetPoint("TOPRIGHT", 0, -68); mailScroll:SetHeight(INBOX_LIST_H)
    mailChild = CreateFrame("Frame", nil, mailScroll); mailChild:SetWidth(INNER)
    mailScroll:SetScrollChild(mailChild)
    ScrollBar(mailScroll,mailChild,INBOX_LIST_H)
    mailNoMatches = Text(mailChild, 12, C.dim)
    mailNoMatches:SetText("No matching items.")
    mailNoMatches:Hide()
    mailControls = BuildMailControls(mailPanel)
    mailPanel:SetScript("OnHide", function() mailSearch:ClearFocus() end)
    mailSumHeader = Header(mailPanel, "Withdraw")
    preview = CreateFrame("ScrollFrame",nil,mailPanel)
    mailSummary = CreateFrame("Frame",nil,preview)
    preview:SetScrollChild(mailSummary)
    ScrollBar(preview,mailSummary,INBOX_OVERVIEW_H)
    mailOverview = Text(mailPanel,11,C.dim)
    mailOverview:SetPoint("BOTTOMLEFT",mailPanel,"BOTTOMLEFT",0,23)
    mailSummaryRows = {}
    local mh = CreateFrame("Frame", nil, mailPanel)
    mh:SetHeight(16)
    local function mailLab(label, width, relative, x)
        local fs = Text(mh, 10, C.dim, "RIGHT"); fs:SetWidth(width); fs:SetPoint("RIGHT", relative, "LEFT", x, 0); fs:SetText(label); return fs
    end
    local tk = Text(mh, 10, C.dim, "RIGHT"); tk:SetWidth(46); tk:SetPoint("RIGHT", mh, "RIGHT", -SCROLL_GUTTER, 0); tk:SetText("TAKEN")
    local ml = mailLab("MAIL", 62, tk, -6)
    mailLab("BAGS", 56, ml, -6)
    mailSummary.header = mh
    mailPanel:Hide()
    win.sendUI=ns.SendUI.Build(win,INNER,{
        Text=Text,Edit=Edit,Button=Button,Box=Box,Header=Header,List=List,IconButton=IconButton,C=C,MoneyText=MoneyText,Height=SEND_H,Suggestions=SearchSuggestions,Paper=Paper,PaperInk=PaperInk,MarkTab=MarkTab
    })
    win.sendUI.frame:SetPoint("TOPLEFT",PAD,-TITLE_H-6)
    win.reviewUI=ns.MailReview.Build(win,{
        Text=Text,Button=Button,Box=Box,List=List,IconButton=IconButton,C=C,MoneyText=MoneyText,Edit=Edit,Suggestions=SearchSuggestions,Paper=Paper,PaperInk=PaperInk,
        Reply=function(record,replace)
            if ns.Send.Busy() or S.run then return false end
            if win.sendUI:HasDraft() and not replace then
                return false,"You have an outgoing draft. Click Reply again to replace it."
            end
            win.switchTab("send")
            return win.sendUI:Reply(record)
        end
    })
end

local function BuildWindowFooter()
    prog = CreateFrame("Frame", nil, win)
    Box(prog, C.field, C.border)
    prog.fill = prog:CreateTexture(nil, "ARTWORK")
    prog.fill:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.45)
    prog.fill:SetPoint("TOPLEFT", 1, -1)
    prog.fill:SetPoint("BOTTOMLEFT", 1, 1)
    prog.fill:SetWidth(1)
    prog.text = Text(prog, 11, C.text, "CENTER")
    prog.text:SetPoint("CENTER")
    prog:Hide()

    -- buttons
    local btnRow = CreateFrame("Frame", nil, win)
    win.btnRow = btnRow
    btnScan = Button(btnRow, "Scan", 84, 26, function() if win.mailMode then ClearInboxSelection() else ns.Refresh(true) end end)
    btnScan:SetPoint("LEFT", 0, 0)
    btnTake = Button(btnRow, "Take Items", 130, 26, function() if win.mailMode then ns.StartTake(mailRequests, gold, nil, nil, mailPriority) else ns.StartTake() end end)
    btnTake:SetPoint("CENTER", 0, 0)
    btnTake:SetPrimary()
    btnStop = Button(btnRow, "Stop", 84, 26, function() if S.run then ns.StopRun("Stopped.") end end)
    btnStop:SetPoint("RIGHT", 0, 0)
    btnStop:SetActive(false)

    win:SetScript("OnShow", function() S.watching = true; Layout(); ns.Refresh(true) end)
    win:SetScript("OnHide", function()
        S.watching = false
        ns.CloseDialogs()
        if win.sendUI then win.sendUI.frame:Hide() end
        if picker then picker:Hide() end
        if browser then browser:Hide() end
        if settings and not settings.standalone then settings:Hide() end
    end)
end

local function BuildWindow()
    win = CreateFrame("Frame", "MailBuddyWindow", MailFrame)
    local lastTab=ns.MainTab()
    win.mailMode = lastTab == "inbox"
    win.sendMode = lastTab == "send"
    win:SetSize(W,MAIN_H)
    win:SetFrameStrata("HIGH")
    if win.SetClampedToScreen then win:SetClampedToScreen(true) end
    win:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
    win:EnableMouse(true)
    win.mbPaperWindow=true
    Box(win, C.bg, C.border)

    BuildWindowHeader()
    BuildCraftPane()
    BuildInboxPane()
    BuildWindowFooter()

    UpdateNavButtons()
    UpdateTabs()
    UpdateRecipes()
    UpdateMats()
    UpdateSummary()
    UpdateButtons()
end

function UI.RefreshRecipes()
    UpdateTabs()
    UpdateRecipes()
end

local function BuildToggle()
    toggle = CreateFrame("Button", "MailBuddyToggle", MailFrame)
    toggle:SetSize(28, 28)
    toggle:SetFrameStrata("HIGH")
    Box(toggle, C.bg, C.border)
    toggle.icon = toggle:CreateTexture(nil, "ARTWORK")
    toggle.icon:SetPoint("TOPLEFT", 2, -2)
    toggle.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    toggle.icon:SetTexture("Interface\\Icons\\inv_misc_cat_trinket06")
    toggle:SetScript("OnEnter", function(s)
        GameTooltip:SetOwner(s, "ANCHOR_TOP")
        GameTooltip:AddLine("MailBuddy", C.gold[1], C.gold[2], C.gold[3])
        GameTooltip:AddLine(win:IsShown() and "Click to hide the window" or "Click to show the window", 1, 1, 1)
        GameTooltip:Show()
    end)
    toggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    toggle:SetScript("OnClick", function() SetWindowShown(not win:IsShown()) end)
end

---------------------------------------------------------------
-- Settings window
---------------------------------------------------------------
local function BuildSettings()
    local T = ns.Timer
    local db = ns.db
    settings = CreateFrame("Frame", "MailBuddySettings", UIParent)
    settings:SetSize(310, 468)
    settings:SetFrameStrata("DIALOG")
    settings:SetMovable(true)
    settings:EnableMouse(true)
    settings:SetClampedToScreen(true)
    Box(settings, C.bg, C.border)
    settings:Hide()

    local bar = CreateFrame("Frame", nil, settings)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(32)
    Box(bar, C.panel, C.panel)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    local title = Text(bar, 14, C.gold, "CENTER")
    title:SetPoint("CENTER")
    title:SetText("MailBuddy settings")
    local close = Button(bar, "x", 22, 22, function() settings:Hide() end)
    close:SetPoint("RIGHT", -8, 0)

    -- Each page owns its controls and drop-downs; only one page is visible.
    local tabs, pages = {}, {}
    local pageHeights = { general=468, timer=350, afk=430 }
    local selectTab
    local nav=CreateFrame("Frame",nil,settings)
    nav:SetPoint("TOPLEFT",PAD,-40)
    nav:SetSize(310-2*PAD,24)
    for i,entry in ipairs({{"general","General"},{"timer","Craft timer"},{"afk","AFK warning"}}) do
        local key,label=entry[1],entry[2]
        local page=CreateFrame("Frame",nil,settings)
        page:SetAllPoints(settings)
        page:Hide()
        pages[key]=page
        local button=Button(nav,label,(310-2*PAD-8)/3,24,function() selectTab(key) end)
        button:SetPoint("LEFT",(i-1)*((310-2*PAD-8)/3+4),0)
        tabs[key]=button
    end
    local general,timerPage,afkPage=pages.general,pages.timer,pages.afk
    local function place(f, parent, y, h)
        f:SetPoint("TOPLEFT", parent, "TOPLEFT", PAD, y)
        f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -PAD, y)
        if h then f:SetHeight(h) end
    end

    -- Appearance
    place(Header(general, "Appearance"), general, -76)
    local replace
    replace=Check(general,"Replace Blizzard mailbox",function(v)
        if db.craftOnly or ns.Send.Busy() or S.run then
            replace:SetChecked(db.replaceMailbox and not db.craftOnly)
            return
        end
        db.replaceMailbox=v
        if not v then RestoreNativeMask() else ArmMailboxMask() end
        if win then
            win.nativeFallback=false
            if v and MailFrame:IsShown() then SetWindowShown(true) end
            ApplyMailboxPresentation()
        end
        UpdateNativeFallbackButton()
    end)
    replace:SetPoint("TOPLEFT",PAD,-102)
    local fallback=Button(general,"Blizzard inbox",100,22,function() ToggleBlizzardMailbox() end)
    fallback:SetPoint("TOPRIGHT",-PAD,-99)
    settings.nativeBtn=fallback

    local fontLabel = Text(general, 12, C.text)
    fontLabel:SetPoint("TOPLEFT", PAD, -136)
    fontLabel:SetText("Font")
    local fontBtn = Button(general, "", 200, 22, nil)
    fontBtn:SetPoint("TOPRIGHT", -PAD, -132)
    fontBtn.text:SetWordWrap(false)
    fontBtn.text:SetWidth(170)
    local chevron = fontBtn:CreateTexture(nil, "ARTWORK")
    chevron:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Media\\sort-chevron.tga")
    chevron:SetSize(12, 12)
    chevron:SetPoint("RIGHT", -5, 0)
    chevron:SetTexCoord(0, 1, 1, 0)

    local categoryDisplayLabel=Text(general,12,C.text)
    categoryDisplayLabel:SetPoint("TOPLEFT",PAD,-164)
    categoryDisplayLabel:SetText("Favorites category text")
    local categoryBtn=Button(general,"",104,22,nil)
    categoryBtn:SetPoint("TOPRIGHT",-PAD,-160)
    categoryBtn.text:SetWidth(78)
    local categoryArrow=categoryBtn:CreateTexture(nil,"ARTWORK")
    categoryArrow:SetTexture("Interface\\AddOns\\"..ADDON.."\\Media\\sort-chevron.tga")
    categoryArrow:SetSize(12,12); categoryArrow:SetPoint("RIGHT",-5,0)
    categoryArrow:SetTexCoord(0,1,1,0)
    local categoryMenu=CreateFrame("Frame",nil,general)
    categoryMenu:SetPoint("TOPRIGHT",categoryBtn,"BOTTOMRIGHT",0,-2)
    categoryMenu:SetSize(104,76); categoryMenu:SetFrameStrata("FULLSCREEN_DIALOG")
    Box(categoryMenu,C.bg,C.accent); categoryMenu:Hide()
    local function refreshCategory()
        categoryBtn.text:SetText(db.favoriteCategoryDisplay or "Shown")
    end
    for i,mode in ipairs({"Shown","Icon","Hidden"}) do
        local b=Button(categoryMenu,mode,100,23,function()
            db.favoriteCategoryDisplay=mode
            categoryMenu:Hide()
            refreshCategory()
            ns.Fire("SEND_RECIPIENTS")
        end)
        b:SetPoint("TOPLEFT",2,-2-(i-1)*24)
    end
    categoryBtn:SetScript("OnClick",function() categoryMenu:SetShown(not categoryMenu:IsShown()) end)
    refreshCategory()

    local themeLabel=Text(general,12,C.text)
    themeLabel:SetPoint("TOPLEFT",PAD,-194); themeLabel:SetText("Window theme")
    local themeBtn=Button(general,"",150,22,nil)
    themeBtn:SetPoint("TOPRIGHT",-PAD,-190)
    local themeMenu=CreateFrame("Frame",nil,general)
    themeMenu:SetPoint("TOPRIGHT",themeBtn,"BOTTOMRIGHT",0,-2)
    themeMenu:SetSize(150,5*24+4); themeMenu:SetFrameStrata("FULLSCREEN_DIALOG")
    Box(themeMenu,C.bg,C.accent); themeMenu:Hide()
    local function showTheme()
        local name=db.windowTheme or "MailBuddy"
        themeBtn.text:SetText(name=="Auto" and ("Auto ("..A.Active()..")") or name)
    end
    for i,name in ipairs(A and A.Choices or {"Auto","MailBuddy","EllesmereUI","ElvUI","Blizzard"}) do
        local b=Button(themeMenu,name,146,23,function()
            db.windowTheme=name
            db.fontName="Match theme"
            themeMenu:Hide()
            if A then ApplyAppearance() end
            showTheme()
        end)
        b:SetPoint("TOPLEFT",2,-2-(i-1)*24)
    end
    themeBtn:SetScript("OnClick",function() categoryMenu:Hide(); themeMenu:SetShown(not themeMenu:IsShown()) end)
    local function appearanceNumber(label,y,get,set,reset)
        local l=Text(general,12,C.text); l:SetPoint("TOPLEFT",PAD,y); l:SetText(label)
        local plus=Button(general,"+",22,22,nil); plus:SetPoint("TOPRIGHT",-PAD,y+4)
        local value=Button(general,"",65,22,nil); value:SetPoint("RIGHT",plus,"LEFT",-4,0)
        local minus=Button(general,"-",22,22,nil); minus:SetPoint("RIGHT",value,"LEFT",-4,0)
        local function refresh() local n=get(); value.text:SetText(n<0 and "Theme" or tostring(n).."%") end
        plus:SetScript("OnClick",function() set(5); refresh() end)
        minus:SetScript("OnClick",function() set(-5); refresh() end)
        value:SetScript("OnClick",function() reset(); refresh() end)
        refresh()
        return refresh
    end
    local refreshScale=appearanceNumber("Window scale",-224,function() return db.windowScale or 100 end,function(delta)
        db.windowScale=max(80,min(130,(db.windowScale or 100)+delta))
        if A then A.Scale() end
    end,function() db.windowScale=100; if A then A.Scale() end end)
    local refreshOpacity=appearanceNumber("Background opacity",-254,function() return db.windowOpacity or -1 end,function(delta)
        local current=db.windowOpacity or -1
        if current<0 then current=floor((C.bg[4] or 0.97)*100+0.5) end
        db.windowOpacity=max(25,min(100,current+delta))
        if A then ApplyAppearance() end
    end,function() db.windowOpacity=-1; if A then ApplyAppearance() end end)
    local scanGuild=Check(general,"Scan guild roster for mail recipients",function(v)
        db.scanGuild=v
        ns.Send.InvalidateGuild()
        ns.Fire("SEND_RECIPIENTS")
    end)
    scanGuild:SetPoint("TOPLEFT",PAD,-286)
    local craftOnly
    local function syncMode()
        local only=not not db.craftOnly
        craftOnly:SetChecked(only)
        replace:SetChecked(db.replaceMailbox and not only)
        replace:EnableMouse(not only)
        replace:SetAlpha(only and 0.4 or 1)
        replace.label:SetAlpha(only and 0.4 or 1)
        fallback:SetShown(not only)
    end
    craftOnly=Check(general,"Craft only (hide Inbox and Send)",function(v)
        if S.run or S.codPrompt or S.pending or ns.Send.Busy() or ns.MailReview.Busy()
            or not ns.CloseDialogs() then
            syncMode()
            ns.Print("Finish the current mail operation before switching modes.")
            return
        end
        db.craftOnly=v
        syncMode()
        ArmMailboxMask()
        if win then
            win.nativeFallback=false
            win:ApplyCraftMode()
            if MailFrame:IsShown() then
                if not v and win.resetSendOnEnable then win.sendUI:Reset(); win.resetSendOnEnable=nil end
                win.switchTab(ns.MainTab())
                win:RefreshMessageNotice()
                SetWindowShown(true)
            else
                local tab=ns.MainTab()
                win.mailMode,win.sendMode=tab=="inbox",tab=="send"
                Layout()
            end
        end
        UpdateNativeFallbackButton()
    end)
    craftOnly:SetPoint("TOPLEFT",PAD,-316)
    -- General
    place(Header(general, "Bags"), general, -346)
    local keepLabel = Text(general, 12, C.text)
    keepLabel:SetPoint("TOPLEFT", PAD, -378)
    keepLabel:SetText("Empty bag slots to keep")
    local keep = Edit(general, 44, 22, true, 2)
    keep:SetPoint("TOPRIGHT", -PAD, -374)
    keep:SetJustifyH("CENTER")
    keep.commit = function(s)
        local n = max(0, min(20, floor(tonumber(s:GetText()) or 1)))
        ns.db.keepFree = n
        s:SetText(tostring(n))
        ns.RefreshSoon()
    end

    -- Timer
    place(Header(timerPage, "Craft timer"), timerPage, -76)
    local enabled = Check(timerPage, "Show the countdown while crafting", function(v)
        db.timer.enabled = v
        T.Update(true)
    end)
    enabled:SetPoint("TOPLEFT", PAD, -102)

    local sizeLabel = Text(timerPage, 12, C.text)
    sizeLabel:SetPoint("TOPLEFT", PAD, -132)
    sizeLabel:SetText("Size")
    local plus = Button(timerPage, "+", 22, 22, nil)
    plus:SetPoint("TOPRIGHT", -PAD, -128)
    local size = Edit(timerPage, 44, 22, true, 2)
    size:SetPoint("RIGHT", plus, "LEFT", -4, 0)
    size:SetJustifyH("CENTER")
    local minus = Button(timerPage, "-", 22, 22, nil)
    minus:SetPoint("RIGHT", size, "LEFT", -4, 0)
    local function setSize(n)
        n = max(8, min(72, floor(n)))
        db.timer.size = n
        size:SetText(tostring(n))
        T.Apply()
    end
    size.commit = function(s) setSize(tonumber(s:GetText()) or 24) end
    plus:SetScript("OnClick", function() setSize((db.timer.size or 24) + 1) end)
    minus:SetScript("OnClick", function() setSize((db.timer.size or 24) - 1) end)

    local outline = Check(timerPage, "Outline", function(v)
        db.timer.outline = v
        T.Apply()
    end)
    outline:SetPoint("TOPLEFT", PAD, -162)
    local lock = Check(timerPage, "Lock position", function(v)
        db.timer.locked = v
        T.Apply()
    end)
    lock:SetPoint("TOPLEFT", PAD + 120, -162)

    local test = Button(timerPage, "Test countdown", 140, 24, function() T.Test() end)
    test:SetPoint("TOPLEFT", PAD, -194)
    local reset = Button(timerPage, "Reset position", 140, 24, function()
        db.timer.pos = { "CENTER", "CENTER", 0, 160 }
        local f = _G.MailBuddyTimer
        if f then
            f:ClearAllPoints()
            f:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
        end
    end)
    reset:SetPoint("TOPRIGHT", -PAD, -194)

    -- AFK logout warning
    local AFK = ns.Afk
    local afkOn = Check(afkPage, "Warn me before an AFK logout while crafting", function(v)
        db.afk.enabled = v
    end)
    afkOn:SetPoint("TOPLEFT", PAD, -76)

    place(Header(afkPage, "Sound"), afkPage, -248)
    local soundOn = Check(afkPage, "Play a sound", function(v) db.afk.sound = v end)
    soundOn:SetPoint("TOPLEFT", PAD, -274)
    local soundBtn = Button(afkPage, "", 218, 22, nil)
    soundBtn:SetPoint("TOPLEFT", PAD, -300)
    soundBtn.text:SetWordWrap(false)
    soundBtn.text:SetWidth(204)
    local soundTest = Button(afkPage, "Test", 62, 22, function() AFK.Play() end)
    soundTest:SetPoint("TOPRIGHT", -PAD, -300)

    local function numberRow(label, y, key, lo, hi, default)
        local l = Text(afkPage, 12, C.text)
        l:SetPoint("TOPLEFT", PAD, y)
        l:SetText(label)
        local e = Edit(afkPage, 44, 22, true, 3)
        e:SetPoint("TOPRIGHT", -PAD, y + 4)
        e:SetJustifyH("CENTER")
        e.commit = function(s)
            local n = max(lo, min(hi, floor(tonumber(s:GetText()) or default)))
            db.afk[key] = n
            s:SetText(tostring(n))
        end
        return e
    end
    local warnMin = numberRow("Play sound this many minutes before", -332, "warnMin", 1, 20, 1)

    place(Header(afkPage, "Visual"), afkPage, -136)
    local textOn = Check(afkPage, "Show 'AFK logout in' above the countdown", function(v) db.afk.showText = v end)
    textOn:SetPoint("TOPLEFT", PAD, -162)
    local showMin = numberRow("Show this many minutes before", -218, "showMin", 1, 30, 5)
    local afkSize = numberRow("AFK logout text size", -190, "textSize", 8, 72, T.AfkTextSize())
    afkSize.commit = function(e)
        db.afk.textSize = max(8,min(72,floor(tonumber(e:GetText()) or T.AfkTextSize())))
        e:SetText(tostring(db.afk.textSize))
        T.Apply()
    end


    -- how often the warning sound repeats
    local repeatLabel = Text(afkPage, 12, C.text)
    repeatLabel:SetPoint("TOPLEFT", PAD, -364)
    repeatLabel:SetText("Repeat the sound")
    local repeatBtn = Button(afkPage, "", 150, 22, nil)
    repeatBtn:SetPoint("TOPRIGHT", -PAD, -360)
    repeatBtn.text:SetWordWrap(false)
    repeatBtn.text:SetWidth(136)
    local repeatList = CreateFrame("Frame", nil, afkPage)
    repeatList:SetSize(156, #AFK.REPEATS * 22 + 4)
    repeatList:SetFrameStrata("FULLSCREEN_DIALOG")
    repeatList:SetPoint("TOPRIGHT", repeatBtn, "BOTTOMRIGHT", 0, -2)
    Box(repeatList, C.bg, C.accent)
    repeatList:Hide()
    local rlist = List(repeatList, #AFK.REPEATS, 22, 150, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", 8, 0)
        r.name:SetPoint("RIGHT", -8, 0)
        r:SetScript("OnEnter", function(s) s.bgTex:SetColorTexture(1, 1, 1, 0.08) end)
        r:SetScript("OnLeave", function(s) s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0) end)
        r:SetScript("OnClick", function(s)
            db.afk.repeatEvery = s.entry.seconds
            repeatBtn.text:SetText(s.entry.label)
            repeatList:Hide()
        end)
    end, function(r, entry)
        r.entry = entry
        r.name:SetText(entry.label)
    end)
    rlist.frame:SetPoint("TOPLEFT", 3, -2)
    repeatBtn:SetScript("OnClick", function()
        if repeatList:IsShown() then repeatList:Hide() return end
        rlist:SetData(AFK.REPEATS)
        repeatList:Show()
    end)

    local logoutMin = numberRow("AFK logout after (minutes)", -108, "logoutMin", 5, 120, 25)
    local afkTest = Button(afkPage, "Test the warning", 150, 24, function() AFK.Test() end)
    afkTest:SetPoint("TOPLEFT", PAD, -392)

    local function soundMenu(page,soundBtn,save)
        local soundList = CreateFrame("Frame", nil, page)
        soundList:SetSize(206, 8 * 22 + 4)
        soundList:SetFrameStrata("FULLSCREEN_DIALOG")
        soundList:SetPoint("TOPRIGHT", soundBtn, "BOTTOMRIGHT", 0, -2)
        Box(soundList, C.bg, C.accent)
        soundList:Hide()
        local slist = List(soundList, 8, 22, 200, function(r)
            Box(r, C.panel, C.panel)
            r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
            r.name = Text(r, 12, C.text)
            r.name:SetPoint("LEFT", 8, 0)
            r.name:SetPoint("RIGHT", -8, 0)
            r.name:SetWordWrap(false)
            r:SetScript("OnEnter", function(s) s.bgTex:SetColorTexture(1, 1, 1, 0.08) end)
            r:SetScript("OnLeave", function(s) s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0) end)
            r:SetScript("OnClick", function(s)
                save(s.entry.name)
                soundList:Hide()
                soundBtn.text:SetText(s.entry.name)
                AFK.Play(s.entry)                      -- hear it when picking it
            end)
        end, function(r, entry)
            r.entry = entry
            r.name:SetText(entry.name)
        end)
        slist.frame:SetPoint("TOPLEFT", 3, -2)
        soundBtn:SetScript("OnClick", function()
            if soundList:IsShown() then soundList:Hide() return end
            slist:SetData(AFK.Sounds())
            soundList:Show()
        end)
    
        return soundList
    end
    local soundList=soundMenu(afkPage,soundBtn,function(name) db.afk.soundName=name end)
    place(Header(timerPage,"Batch completion"),timerPage,-226)
    local alert=Check(timerPage,"Play a sound when the batch finishes",function(v)
        db.timer.completionAlert=v
    end)
    alert:SetPoint("TOPLEFT",PAD,-252)
    local minimum=Text(timerPage,12,C.text)
    minimum:SetPoint("TOPLEFT",PAD,-282)
    minimum:SetText("Only for batches longer than (minutes)")
    local minutes=Edit(timerPage,44,22,true,3)
    minutes:SetPoint("TOPRIGHT",-PAD,-278)
    minutes:SetJustifyH("CENTER")
    minutes.commit=function(e)
        local n=tonumber(e:GetText()) or db.timer.completionMinutes or 10
        db.timer.completionMinutes=max(1,min(999,floor(n)))
        e:SetText(tostring(db.timer.completionMinutes))
    end
    local chime=Button(timerPage,"",218,22,nil)
    chime:SetPoint("TOPLEFT",PAD,-314)
    chime.text:SetWordWrap(false)
    chime.text:SetWidth(204)
    local listen=Button(timerPage,"Test",62,22,function()
        AFK.PlayNamed(db.timer.completionSound or "Alarm Clock")
    end)
    listen:SetPoint("TOPRIGHT",-PAD,-314)
    local chimeList=soundMenu(timerPage,chime,function(name) db.timer.completionSound=name end)
    chimeList:ClearAllPoints()
    chimeList:SetPoint("BOTTOMRIGHT",chime,"TOPRIGHT",0,2)

    -- Data
    place(Header(general, "Data"), general, -406)
    local clear = Button(general, "Clear cache", 150, 24, function() UI.ConfirmClear() end)
    clear:SetPoint("TOPLEFT", PAD, -432)
    clear.textColor = C.bad
    clear.text:SetTextColor(C.bad[1], C.bad[2], C.bad[3])
    -- font list
    local fontList = CreateFrame("Frame", nil, general)
    fontList:SetSize(206, 8 * 22 + 4)
    fontList:SetFrameStrata("FULLSCREEN_DIALOG")
    fontList:SetPoint("TOPRIGHT", fontBtn, "BOTTOMRIGHT", 0, -2)
    Box(fontList, C.bg, C.accent)
    fontList:Hide()
    local flist = List(fontList, 8, 22, 200, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0)
        r.name = Text(r, 12, C.text)
        r.name:SetPoint("LEFT", 8, 0)
        r.name:SetPoint("RIGHT", -8, 0)
        r.name:SetWordWrap(false)
        r:SetScript("OnEnter", function(s) s.bgTex:SetColorTexture(C.accent[1], C.accent[2], C.accent[3], 0.15) end)
        r:SetScript("OnLeave", function(s) s.bgTex:SetColorTexture(C.panel[1], C.panel[2], C.panel[3], 0) end)
        r:SetScript("OnClick", function(s)
            fontList:Hide()
            F.Select(s.fontName)
            fontBtn.text:SetText(F.Name())
        end)
    end, function(r, f)
        r.fontName = f.name
        r.name:SetText(f.name)
        F.Preview(r.name, f.path, 12)
    end)
    flist.frame:SetPoint("TOPLEFT", 3, -2)
    fontBtn:SetScript("OnClick", function()
        if fontList:IsShown() then fontList:Hide() return end
        flist:SetData(F.List())
        fontList:Show()
    end)

    selectTab=function(key)
        if not pages[key] then key="general" end
        for _,edit in ipairs({keep,size,minutes,warnMin,showMin,afkSize,logoutMin}) do
            edit:ClearFocus()
        end
        fontList:Hide(); chimeList:Hide(); soundList:Hide(); repeatList:Hide(); themeMenu:Hide(); categoryMenu:Hide()
        for name,page in pairs(pages) do
            local selected=name==key
            page:SetShown(selected)
            local button=tabs[name]
            button.baseBorder=selected and C.accent or C.border
            if A then MarkTab(button,selected) end
            button.text:SetTextColor(unpack(selected and C.gold or C.dim))
            SetBorder(button,button.baseBorder)
        end
        settings.activeTab=key
        settings:SetHeight(pageHeights[key])
        T.SetPreview(settings:IsShown() and key=="timer")
    end
    function settings.CloseMenu()
        for _,menu in ipairs({fontList,chimeList,soundList,repeatList,themeMenu,categoryMenu}) do
            if menu:IsShown() then menu:Hide(); return true end
        end
    end
    settings.SelectTab=selectTab
    selectTab("general")

    ns.On("FONT_CHANGED", function() fontBtn.text:SetText(F.Name()) end)
    settings:SetScript("OnShow", function()
        syncMode()
        scanGuild:SetChecked(db.scanGuild~=false)
        refreshCategory()
        UpdateNativeFallbackButton()
        alert:SetChecked(not not db.timer.completionAlert)
        minutes:SetText(tostring(db.timer.completionMinutes or 10))
        chime.text:SetText(db.timer.completionSound or "Alarm Clock")
        enabled:SetChecked(db.timer.enabled)
        outline:SetChecked(db.timer.outline)
        lock:SetChecked(db.timer.locked)
        size:SetText(tostring(db.timer.size or 24))
        keep:SetText(tostring(db.keepFree or 1))
        fontBtn.text:SetText(F.Name())
        if A then showTheme() end; refreshScale(); refreshOpacity()
        afkOn:SetChecked(db.afk.enabled)
        soundOn:SetChecked(db.afk.sound)
        textOn:SetChecked(db.afk.showText)
        repeatBtn.text:SetText(AFK.RepeatLabel())
        soundBtn.text:SetText(db.afk.soundName or "Raid Warning")
        warnMin:SetText(tostring(db.afk.warnMin or 1))
        showMin:SetText(tostring(db.afk.showMin or 5))
        afkSize:SetText(tostring(T.AfkTextSize()))
        logoutMin:SetText(tostring(db.afk.logoutMin or 25))
        selectTab(settings.activeTab or "general")
    end)
    settings:SetScript("OnHide", function()
        fontList:Hide()
        themeMenu:Hide()
        categoryMenu:Hide()
        soundList:Hide()
        chimeList:Hide()
        minutes:ClearFocus()
        repeatList:Hide()
        T.SetPreview(false)
    end)
    local start,stop=ns.WindowDrag(settings,"settingsPosition")
    bar:SetScript("OnDragStart",start)
    bar:SetScript("OnDragStop",stop)
end

function UI.ToggleSettings(standalone)
    if not ns.db then return end
    if not settings then BuildSettings(); if UI.WatchEscape then UI.WatchEscape(settings) end end
    if settings:IsShown() then
        if not standalone then settings:Hide(); return end
        if settings.standalone then return end
    end
    settings.standalone = standalone and true or false
    if not ns.RestoreWindowPosition(settings,"settingsPosition") then
        settings:ClearAllPoints()
        if not settings.standalone and win and win:IsVisible() then
            settings:SetPoint("TOPLEFT", win, "TOPRIGHT", 4, 0)
        else
            settings:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
    end
    settings:Show()
end

---------------------------------------------------------------
-- Stats window: time spent crafting, crafts and units made, per recipe and in
-- total. Nothing here is ever hidden, even for professions you have unlearned.
---------------------------------------------------------------
local stats

local function Dur(sec)
    sec = floor((sec or 0) + 0.5)
    local h, m, s = floor(sec / 3600), floor(sec % 3600 / 60), sec % 60
    if h > 0 then return ("%sh %02dm %02ds"):format(Num(h), m, s) end
    if m > 0 then return ("%dm %02ds"):format(m, s) end
    return ("%ds"):format(s)
end

local SW = 540
local COL_TIME, COL_UNITS, COL_CRAFTS, COL_GAP, EDGE = 130, 96, 84, 8, 22
local HEADS = {
    { key = "name",   label = "ITEM" },
    { key = "casts",  label = "CRAFTS" },
    { key = "units",  label = "UNITS" },
    { key = "time",   label = "TIME" },
}

local function UpdateStats()
    if not (stats and stats:IsShown()) then return end
    local list, tot = ns.StatsList()
    stats.tTime:SetText(Dur(tot.time))
    stats.tUnits:SetText(Num(tot.units))
    stats.tCasts:SetText(Num(tot.casts))
    stats.tEarned:SetText(MoneyText(tot.earned))
    stats.tSpent:SetText(MoneyText(tot.spent))
    local key, desc = stats.sortKey, stats.sortDesc
    table.sort(list, function(a, b)
        local x, y = a[key], b[key]
        if x == y then return a.name < b.name end
        if desc then return x > y end
        return x < y
    end)
    for _, h in ipairs(stats.heads) do
        local arrow = ""
        if h.key == key then arrow = desc and " v" or " ^" end
        h.text:SetText(h.label .. arrow)
        local c = (h.key == key) and C.text or C.dim
        h.text:SetTextColor(c[1], c[2], c[3])
    end
    stats.list:SetData(list, true)
    stats.empty:SetShown(#list == 0)
end

local function BuildStats()
    stats = CreateFrame("Frame", "MailBuddyStats", UIParent)
    stats:SetSize(SW, 518)
    stats:SetFrameStrata("DIALOG")
    stats:SetMovable(true)
    stats:EnableMouse(true)
    stats:SetClampedToScreen(true)
    Box(stats, C.bg, C.border)
    stats:Hide()
    stats.sortKey, stats.sortDesc = "time", true

    local bar = CreateFrame("Frame", nil, stats)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(32)
    Box(bar, C.panel, C.panel)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    local start,stop=ns.WindowDrag(stats,"craftingStatsPosition")
    bar:SetScript("OnDragStart",start)
    bar:SetScript("OnDragStop",stop)
    local title = Text(bar, 14, C.gold, "CENTER")
    title:SetPoint("CENTER")
    title:SetText("Crafting stats")
    local close = Button(bar, "x", 22, 22, function() stats:Hide() end)
    close:SetPoint("RIGHT", -8, 0)

    -- totals
    local function total(label, y)
        local l = Text(stats, 12, C.text)
        l:SetPoint("TOPLEFT", PAD, y)
        l:SetText(label)
        local v = Text(stats, 14, C.gold, "RIGHT")
        v:SetPoint("TOPRIGHT", -PAD, y + 1)
        return v
    end
    stats.tTime = total("Total time spent crafting", -46)
    stats.tUnits = total("Units crafted", -70)
    stats.tCasts = total("Crafts", -94)
    stats.tEarned = total("Gold earned", -118)
    stats.tSpent = total("Gold spent", -142)

    local hdr = Header(stats, "Per item")
    hdr:SetPoint("TOPLEFT", PAD, -172)
    hdr:SetPoint("TOPRIGHT", -PAD, -172)

    -- clickable column headers (click again to reverse)
    stats.heads = {}
    local right = { time = EDGE, units = EDGE + COL_TIME + COL_GAP, casts = EDGE + COL_TIME + COL_UNITS + 2 * COL_GAP }
    local width = { time = COL_TIME, units = COL_UNITS, casts = COL_CRAFTS }
    for _, h in ipairs(HEADS) do
        local b = CreateFrame("Button", nil, stats)
        b:SetHeight(16)
        b.key, b.label = h.key, h.label
        b.text = Text(b, 10, C.dim, h.key == "name" and "LEFT" or "RIGHT")
        b.text:SetAllPoints()
        if h.key == "name" then
            b:SetPoint("TOPLEFT", PAD + 24, -196)
            b:SetWidth(120)
        else
            b:SetPoint("TOPRIGHT", -right[h.key], -196)
            b:SetWidth(width[h.key])
        end
        b:SetScript("OnClick", function(s)
            if stats.sortKey == s.key then
                stats.sortDesc = not stats.sortDesc
            else
                stats.sortKey, stats.sortDesc = s.key, (s.key ~= "name")
            end
            UpdateStats()
        end)
        stats.heads[#stats.heads + 1] = b
    end

    stats.list = List(stats, 12, 24, SW - 2 * PAD, function(r)
        Box(r, C.panel, C.panel)
        r.bgTex:SetColorTexture(1, 1, 1, 0)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local function col(w, rightOffset)
            local fs = Text(r, 12, C.text, "RIGHT")
            fs:SetWidth(w)
            fs:SetPoint("RIGHT", r, "RIGHT", -rightOffset, 0)
            return fs
        end
        r.time  = col(COL_TIME, 4)
        r.units = col(COL_UNITS, 4 + COL_TIME + COL_GAP)
        r.casts = col(COL_CRAFTS, 4 + COL_TIME + COL_UNITS + 2 * COL_GAP)
        r.name = Text(r, 12, C.text, "LEFT")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetPoint("RIGHT", r.casts, "LEFT", -COL_GAP, 0)
        r.name:SetWordWrap(false)
        r:SetScript("OnEnter", function(s) s.bgTex:SetColorTexture(1, 1, 1, 0.06) end)
        r:SetScript("OnLeave", function(s) s.bgTex:SetColorTexture(1, 1, 1, 0) end)
    end, function(r, e)
        r.icon:SetTexture(e.icon or 134400)
        r.name:SetText(e.name)
        r.casts:SetText(Num(e.casts))
        r.units:SetText(Num(e.units))
        r.time:SetText(Dur(e.time))
    end)
    stats.list.frame:SetPoint("TOPLEFT", PAD, -218)

    stats.empty = Text(stats, 12, C.dim, "CENTER")
    stats.empty:SetPoint("TOP", stats.list.frame, "TOP", 0, -60)
    stats.empty:SetWidth(400)
    stats.empty:SetText("Nothing crafted yet.\nCraft something with a profession and it shows up here.")

    stats:SetScript("OnShow", UpdateStats)
end

function UI.ToggleStats()
    if not ns.db then return end
    if not stats then BuildStats(); UI.WatchEscape(stats) end
    if stats:IsShown() then
        stats:Hide()
    else
        if not ns.RestoreWindowPosition(stats,"craftingStatsPosition") then
            stats:ClearAllPoints()
            stats:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
        stats:Show()
    end
end

---------------------------------------------------------------
-- Clear cache: asks first, and says exactly what goes
---------------------------------------------------------------
local confirm

function UI.ConfirmClear()
    if not confirm then
        confirm = CreateFrame("Frame", "MailBuddyConfirm", UIParent)
        confirm:Hide()
        ns.RegisterDialog(confirm)
        confirm:SetSize(340, 242)
        confirm:SetFrameStrata("FULLSCREEN_DIALOG")
        confirm:EnableMouse(true)
        Box(confirm, C.bg, C.bad)

        local title = Text(confirm, 15, C.bad, "CENTER")
        title:SetPoint("TOP", 0, -14)
        title:SetText("Clear cache?")
        local body = Text(confirm, 12, C.text, "LEFT")
        body:SetPoint("TOPLEFT", 16, -43)
        body:SetText("Select what you want to permanently delete:")
        local go
        local saved, cached, stats, favorites
        local function update()
            go:SetActive(saved.checked or cached.checked or stats.checked or favorites.checked)
        end
        saved = Check(confirm, "Saved recipes", update)
        saved:SetPoint("TOPLEFT", 16, -68)
        cached = Check(confirm, "Cached profession recipes", update)
        cached:SetPoint("TOPLEFT", 16, -94)
        stats = Check(confirm, "Crafting stats", update)
        stats:SetPoint("TOPLEFT", 16, -120)
        favorites = Check(confirm, "Favorites list", update)
        favorites:SetPoint("TOPLEFT", 16, -146)
        local warning = Text(confirm, 11, C.bad)
        warning:SetPoint("TOPLEFT", 16, -173)
        warning:SetText("This cannot be undone.")
        local cancel = Button(confirm, "Cancel", 120, 26, function() confirm:Hide() end)
        cancel:SetPoint("BOTTOMLEFT", 16, 12)
        go = Button(confirm, "Clear selected", 140, 26, function()
            if not (saved.checked or cached.checked or stats.checked or favorites.checked) then return end
            if ns.ClearCache(saved.checked, cached.checked, stats.checked, favorites.checked) then
                confirm:Hide()
                ns.Print("Selected cache data cleared.")
            end
        end)
        go:SetPoint("BOTTOMRIGHT", -16, 12)
        go.baseBorder, go.textColor = C.bad, C.bad
        SetBorder(go, C.bad)
        function confirm:ResetChecks()
            saved:SetChecked(false); cached:SetChecked(false); stats:SetChecked(false); favorites:SetChecked(false)
            update()
        end
    end
    confirm:ClearAllPoints()
    confirm:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    confirm:ResetChecks()
    ns.ShowDialog(confirm)
end

---------------------------------------------------------------
-- Wiring
---------------------------------------------------------------
-- Only listen while our windows are visible. Never alter game bindings.
do
    local keys=CreateFrame("Frame",nil,UIParent)
    keys:Hide()
    local order={}
    local function sync()
        keys:SetShown(#order>0 and not (InCombatLockdown and InCombatLockdown()))
    end
    local function remove(f)
        for i=#order,1,-1 do if order[i]==f then table.remove(order,i) end end
    end
    function UI.WatchEscape(f)
        if not keys.SetPropagateKeyboardInput then return end
        local function shown()
            remove(f)
            order[#order+1]=f
            sync()
        end
        f:HookScript("OnShow",shown)
        f:HookScript("OnHide",function() remove(f); sync() end)
        if f:IsVisible() then shown() end
    end
    if keys.SetPropagateKeyboardInput then
        keys:SetFrameStrata("DIALOG")
        keys:EnableKeyboard(true)
        keys:SetPropagateKeyboardInput(true)
        keys:RegisterEvent("PLAYER_REGEN_DISABLED")
        keys:RegisterEvent("PLAYER_REGEN_ENABLED")
        keys:SetScript("OnEvent",function(self,event)
            if event=="PLAYER_REGEN_DISABLED" then self:Hide() else sync() end
        end)
        keys:SetScript("OnKeyDown",function(self,key)
            if InCombatLockdown and InCombatLockdown() then return end
            local top=order[#order]
            local pass=key~="ESCAPE" or not top or (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
                or (GameMenuFrame and GameMenuFrame:IsShown())
            self:SetPropagateKeyboardInput(not not pass)
            if pass then return end
            if ns.HasDialog() then ns.CloseDialogs(); return end
            if top==settings and settings.CloseMenu and settings.CloseMenu() then return end
            if top~=win then top:Hide(); return end
            if S.run or ns.Send.Busy() or (ns.MailReview and ns.MailReview.Busy()) then return end
            SetWindowShown(false)
        end)
    end
end

ns.On("LOADED",ArmMailboxMask)
ns.On("LOADED",ApplyAppearance)
ns.On("STATS",UpdateStats)
local mailboxLoader=CreateFrame("Frame")
mailboxLoader:RegisterEvent("ADDON_LOADED")
mailboxLoader:SetScript("OnEvent",function() ArmMailboxMask() end)
mailboxLoader:RegisterEvent("PLAYER_LOGIN")
mailboxLoader:HookScript("OnEvent",function(_,event) if event=="PLAYER_LOGIN" and ns.db then ApplyAppearance() end end)

local function Ensure()
    if win or not MailFrame then return end
    BuildWindow()
    BuildToggle()
    UI.WatchEscape(win)
    ApplyAppearance()
    MailFrame:HookScript("OnHide",RestoreMailbox)
end

ns.On("MAIL_SHOW", function()
    if win then win.nativeFallback=false end
    ArmMailboxMask()
    gold, mailRequests, mailDetails, mailPriority = nil, {}, {}, nil
    mailItems, mailGoldAmount = {}, 0
    if mailSearch and not ns.db.craftOnly then mailSearch:SetText("") end
    Ensure()
    if not win then return end
    win.nativeFallback=false
    win.resetSendOnEnable=ns.db.craftOnly
    if not ns.db.craftOnly then win.sendUI:Reset() end
    win:RefreshMessageNotice()
    AnchorToggle()
    UpdateTabs()        -- professions may have changed since last time
    UpdateRecipes()
    SetWindowShown((ns.db.replaceMailbox and not ns.db.craftOnly) or ns.WindowWanted())
    if win.sendMode then win.sendUI:Refresh() end
    C_Timer.After(0,function()
        if win and MailFrame:IsShown() then
            ApplyMailboxPresentation()
            -- Reapply our own style and fonts after the initial layout and
            -- client show hooks, just as a manual theme switch would.
            if win:IsShown() then ApplyAppearance() end
        end
    end)
end)

ns.On("MAIL_CLOSED",function() ns.CloseDialogs(); RestoreMailbox(); UpdateNativeFallbackButton() end)
ns.On("SEND_STATE",function() if win then UpdateButtons(); UpdateNavButtons() end; UpdateNativeFallbackButton() end)
ns.On("MAIL_MESSAGE_COUNT",function() if win and MailFrame:IsShown() then win:RefreshMessageNotice() end end)

ns.On("FONT_CHANGED", function()
    if not win then return end
    UpdateTabs()
    UpdateRecipes()
    UpdateSummary()
    if win.mailMode then RenderMailItems(false) end
end)

ns.On("RECIPE", function() UpdateTabs(); UpdateRecipes(); UpdateMats() end)
ns.On("PROF_REAGENTS", function()
    if win and win.mailMode and win:IsVisible() and not S.run then RenderMailItems(false) end
end)
ns.On("RECOMPUTED", function()
    UpdateSummary()
    UpdateRecipes()
    if win and win.mailMode and win:IsVisible() and not S.run then UpdateMailList() end
    UpdateButtons()
end)
ns.On("RUNSTATE", function()
    if S.run then
        manualRun = S.run.selected and not S.run.single and S.run
    elseif manualRun then
        for id, taken in pairs(manualRun.expect) do
            mailRequests[id] = max(0,(mailRequests[id] or 0)-taken)
        end
        manualRun, gold = nil, nil
    end
    UpdateButtons(); UpdateProgress(); UpdateSummary(); Layout(); if win and not S.run then
        if win.mailMode then UpdateMailList() end
        win:RefreshMessageNotice()
    end end)
ns.On("MAIL_SHOW", function() if win and win.mailMode then UpdateMailList() end end)
local summaryQueued
ns.On("PROGRESS", function()
    UpdateProgress()
    if summaryQueued then return end       -- the summary is only refreshed twice a second
    summaryQueued = true
    C_Timer.After(0.5, function() summaryQueued = nil; UpdateSummary() end)
end)
ns.On("ITEMINFO", function()
    UpdateMats(); UpdateSummary()
    if picker and picker:IsShown() then PickerSuggest() end
end)

SLASH_MAILBUDDY1 = "/mbud"
SlashCmdList["MAILBUDDY"] = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if not ns.db then return end
    if msg == "settings" then
        UI.ToggleSettings(true)
    elseif msg == "stats" then
        UI.ToggleStats()
    else
        ns.Print("/mbud settings")
        ns.Print("/mbud stats")
    end
end

-- Addon-wide font selection. Only MailBuddy's own font regions are changed.
local ADDON, ns = ...
local F = {}
ns.Fonts = F

local BUNDLED = "Interface\\AddOns\\" .. ADDON .. "\\Media\\PTSansNarrow.ttf"
local GAME = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local DEFAULT = "PT Sans Narrow"
local builtins = {
    { name = "Match theme", path = BUNDLED },
    { name = DEFAULT, path = BUNDLED },
    { name = "Default (game font)", path = GAME },
    { name = "Friz Quadrata", path = "Fonts\\FRIZQT__.TTF" },
    { name = "Arial Narrow", path = "Fonts\\ARIALN.TTF" },
    { name = "Morpheus", path = "Fonts\\MORPHEUS.TTF" },
    { name = "Skurri", path = "Fonts\\SKURRI.TTF" },
}
local regions = setmetatable({}, { __mode = "k" })
local hookedMedia

local function SharedMedia()
    if not LibStub then return nil end
    local ok, lib = pcall(LibStub, "LibSharedMedia-3.0", true)
    if ok then return lib end
    -- LibStub can be a callable table. Lua pcall supports __call.
end

function F.List()
    local list, seen, extra = {}, {}, {}
    for _, entry in ipairs(builtins) do
        list[#list + 1] = entry
        seen[entry.name:lower()] = true
    end
    local lib = SharedMedia()
    if lib then
        local ok, names = pcall(lib.List, lib, "font")
        if ok and type(names) == "table" then
            for _, name in ipairs(names) do
                if type(name) == "string" and not seen[name:lower()] then
                    local valid, path = pcall(lib.Fetch, lib, "font", name, true)
                    if valid and type(path) == "string" and path ~= "" then
                        seen[name:lower()] = true
                        extra[#extra + 1] = { name = name, path = path }
                    end
                end
            end
        end
    end
    table.sort(extra, function(a,b) return a.name:lower() < b.name:lower() end)
    for _, entry in ipairs(extra) do list[#list+1] = entry end
    return list
end

function F.Resolve()
    local name = ns.db and ns.db.fontName or DEFAULT
    if name=="Match theme" then return (ns.Appearance and ns.Appearance.Font()) or BUNDLED, name end
    for _, entry in ipairs(builtins) do
        if entry.name == name then return entry.path, entry.name end
    end
    local lib = SharedMedia()
    if lib and type(name) == "string" then
        local ok, path = pcall(lib.Fetch, lib, "font", name, true)
        if ok and type(path) == "string" and path ~= "" then return path, name end
    end
    return BUNDLED, DEFAULT
end

function F.Name()
    local _, name = F.Resolve()
    return name
end

local function TryFont(region, path, size, flags)
    local ok, applied = pcall(region.SetFont, region, path, size, flags or "")
    return ok and applied
end

local function SetWithFallback(region, path, size, flags)
    if TryFont(region, path, size, flags) then return true end
    if path ~= BUNDLED and TryFont(region, BUNDLED, size, flags) then return true end
    return TryFont(region, GAME, size, flags)
end

function F.Set(region, size, flags)
    local path = F.Resolve()
    return SetWithFallback(region, path, size, flags)
end

function F.Track(region, size, flags)
    regions[region] = { size = size, flags = flags or "" }
    F.Set(region, size, flags)
end

function F.Preview(region, path, size)
    -- Dropdown samples intentionally keep their own fonts.
    regions[region] = nil
    SetWithFallback(region, path, size, "")
end

local currentPath
function F.Refresh(force)
    if not ns.db then return end
    local path = F.Resolve()
    if not force and path == currentPath then return end
    currentPath = path
    for region, entry in pairs(regions) do
        SetWithFallback(region, path, entry.size, entry.flags)
    end
    ns.Fire("FONT_CHANGED")
end

function F.Select(name)
    if not ns.db then return end
    for _, entry in ipairs(F.List()) do
        if entry.name == name then
            ns.db.fontName = name
            F.Refresh(true)
            return true
        end
    end
end

-- Some UI packs register their SharedMedia fonts after MailBuddy loads.
local function CheckMedia()
    local lib = SharedMedia()
    if lib and lib ~= hookedMedia and type(lib.RegisterCallback) == "function" then
        local ok = pcall(lib.RegisterCallback, F, "LibSharedMedia_Registered", function(_, mediaType)
            if mediaType == "font" then F.Refresh(false) end
        end)
        if ok then hookedMedia = lib end
    end
    F.Refresh(false)
end
ns.On("LOADED", CheckMedia)
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", CheckMedia)

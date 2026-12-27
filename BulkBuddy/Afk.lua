-- MailBuddy / Afk.lua
--
-- A warning before the game logs you out for being idle, only while a craft is
-- running.
--
-- How WoW works: after 5 minutes without input the game sets you to "away"
-- (the AFK flag), and it logs you out 25 minutes after that. Anything that
-- clears the flag (a key press, mouse movement over the game, turning with A
-- or D) starts the whole thing over.
--
-- So this module only does what the game does:
--   * it watches the away state (UnitIsAFK("player")),
--   * the moment you become away, a 25 minute countdown starts,
--   * from `showMin` minutes before the end, the countdown is shown above the
--     craft timer,
--   * from `warnMin` minutes before the end, a sound plays, repeating at the
--     interval you picked,
--   * when the away state goes off, everything stops.
-- Nothing is guessed before you are away.
--
-- In newer game versions the away state can be a "secret" value that addons
-- may not look at (testing it is an error). When it is, the game's own chat
-- messages ("You are now AFK" / "You are no longer AFK") tell us instead.

local ADDON, ns = ...
local A = {}
ns.Afk = A

local floor, max = math.floor, math.max

local isAFK                     -- the away state as last seen
local afkSince                  -- GetTime() when it turned on
local warned                    -- GetTime() of the last warning sound (nil = none yet)
local test                      -- { logoutAt, warnAt } while "Test" is running

local function cfg() return ns.db and ns.db.afk end

---------------------------------------------------------------
-- Sounds: a few built in, plus everything LibSharedMedia knows
---------------------------------------------------------------
function A.Sounds()
    local kit = SOUNDKIT or {}
    local list = {
        { name = "Raid Warning", kind = "kit", id = kit.RAID_WARNING or 8959 },
        { name = "Ready Check",  kind = "kit", id = kit.READY_CHECK or 8960 },
        { name = "Alarm Clock",  kind = "kit", id = kit.ALARM_CLOCK_WARNING_3 or 12889 },
        { name = "Map Ping",     kind = "kit", id = kit.MAP_PING or 3175 },
    }
    local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
    if LSM then
        for _, name in ipairs(LSM:List("sound") or {}) do
            local path = LSM:Fetch("sound", name)
            if path and name ~= "None" then list[#list + 1] = { name = name, kind = "file", path = path } end
        end
    end
    return list
end

local function FindSound(name)
    local list = A.Sounds()
    for _, s in ipairs(list) do
        if s.name == name then return s end
    end
    return list[1]
end

function A.PlayNamed(name)
    local played = A.Play(FindSound(name))
    if name == "Alarm Clock" and played == false then
        A.Play(FindSound("Ready Check"))
    end
end

function A.Play(entry)
    entry = entry or FindSound(cfg() and cfg().soundName)
    if not entry then return end
    if entry.kind == "kit" then return PlaySound(entry.id, "Master") else return PlaySoundFile(entry.path, "Master") end
end

-- How often the warning sound repeats once it has started (0 = just once).
A.REPEATS = {
    { seconds = 0,  label = "Once" },
    { seconds = 10, label = "Every 10 seconds" },
    { seconds = 30, label = "Every 30 seconds" },
    { seconds = 60, label = "Every minute" },
}

function A.RepeatLabel()
    local every = cfg() and cfg().repeatEvery or 30
    for _, r in ipairs(A.REPEATS) do
        if r.seconds == every then return r.label end
    end
    return A.REPEATS[3].label
end

---------------------------------------------------------------
-- The away state
---------------------------------------------------------------
local function SetAway(afk)
    if afk and not isAFK then
        afkSince = GetTime()            -- just went away: the logout clock starts
        warned = nil
    elseif not afk and isAFK then
        afkSince = nil                  -- back: the clock is gone
        warned = nil
    end
    isAFK = afk
end

-- true / false, or nil when the game keeps the value secret.
local function ReadAway()
    if not UnitIsAFK then return nil end
    local ok, v = pcall(UnitIsAFK, "player")
    if not ok then return nil end
    if issecretvalue and issecretvalue(v) then return nil end      -- never test a secret value
    return v and true or false
end

-- Looked at on every event and every half second, so it does not matter which
-- of them the game happens to fire when the state changes.
local function Observe()
    local v = ReadAway()
    if v ~= nil then SetAway(v) end
end

-- The game's own wording of the messages, in your language.
local function Pattern(g)
    if type(g) ~= "string" then return nil end
    local p = g:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")      -- escape
    p = p:gsub("%%%%s", ".-")                                       -- %s in the original text
    return "^" .. p .. "$"
end
local PAT_ON  = { Pattern(MARKED_AFK), Pattern(MARKED_AFK_MESSAGE) }
local PAT_OFF = { Pattern(CLEARED_AFK) }

local function Matches(msg, list)
    for _, p in ipairs(list) do
        if p and msg:find(p) then return true end
    end
    return false
end

-- The chat message "You are now AFK..." / "You are no longer AFK."
local function OnSystemMessage(msg)
    if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
    if Matches(msg, PAT_ON) then
        SetAway(true)
    elseif Matches(msg, PAT_OFF) then
        SetAway(false)
    end
end

-- For /bb afkstate: what the addon currently thinks, and how it knows.
function A.State()
    local how = (ReadAway() ~= nil) and "read from the game"
        or "read from the AFK chat messages (the game keeps the value hidden)"
    return isAFK and true or false, how, A.Remaining()
end

-- Seconds until the game logs you out, or nil while you are not away.
function A.Remaining()
    if not afkSince then return nil end
    return afkSince + (cfg().logoutMin or 25) * 60 - GetTime()
end

local function Clock(sec)
    sec = max(0, floor(sec + 0.5))
    return ("%d:%02d"):format(floor(sec / 60), sec % 60)
end

local function Tick()
    local c = cfg()
    local T = ns.Timer
    if not (c and T) then return end
    Observe()
    local now = GetTime()

    local remaining, warnAt, showAt
    if test then
        remaining = test.logoutAt - now
        if remaining < -3 then test = nil; T.SetExtra(nil); return end
        warnAt, showAt = test.warnAt, 30
    else
        local craft = T.Craft()
        -- only while a craft is running, and only while you are away
        if not (c.enabled and craft and not craft.fake) or not afkSince then
            warned = nil
            T.SetExtra(nil)
            return
        end
        remaining = A.Remaining()
        warnAt, showAt = (c.warnMin or 1) * 60, (c.showMin or 5) * 60
    end

    if remaining <= 0 then
        T.SetExtra(nil)
        return
    end

    if c.showText and remaining <= showAt then
        local col = (remaining <= 60) and { 1, 0.25, 0.25 } or (remaining <= 300 and { 1, 0.6, 0.2 } or { 1, 1, 1 })
        T.SetExtra("AFK logout in " .. Clock(remaining), col)
    else
        T.SetExtra(nil)
    end

    if remaining > warnAt then
        warned = nil
    else
        local every = c.repeatEvery or 30
        if not warned then
            if type(FlashClientIcon)=="function" then pcall(FlashClientIcon) end
            if c.sound then A.Play() end
            warned = now
        elseif c.sound and every > 0 and now - warned >= every then
            A.Play()
            warned = now
        end
    end
end

-- Runs a short pretend countdown (about 20 s) so the sound and the text line can be tried.
function A.Test()
    local c = cfg()
    if not c then return end
    ns.Timer.Test()
    warned = nil
    test = { logoutAt = GetTime() + 22, warnAt = 12 }
end

---------------------------------------------------------------
-- Events
---------------------------------------------------------------
ns.On("LOADED", function()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:RegisterEvent("CHAT_MSG_SYSTEM")
    ev:SetScript("OnEvent", function(_, event, arg1)
        if event == "CHAT_MSG_SYSTEM" then
            OnSystemMessage(arg1)
        elseif event == "PLAYER_FLAGS_CHANGED" and arg1 and arg1 ~= "player" then
            return
        else
            Observe()
        end
    end)

    local acc = 0
    ev:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc < 0.5 then return end
        acc = 0
        Tick()
    end)
end)

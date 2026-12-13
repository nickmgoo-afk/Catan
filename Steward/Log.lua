local _, S = ...

-- The Steward log (1.1.8). Nick 12-11: his friend "wants to know everything steward is doing"
-- ("bar rearranging, gear equipping, item selling, talent point spending. Like all the automatic shit
-- steward is doing for him"); "build it as a chat window, integrated right into the chat window as a
-- new window". So: one more tab in the game's chat window, named Steward, that only Steward writes to.
-- Every automatic thing Steward does calls S:Note("..."), which
--   * keeps the line in StewardCharDB.activity (the last 5000, with the time and a running number), and
--   * writes it on the Steward tab if that tab exists and the switch (logTab) is on.
-- The tab is made once per character, out of a fight, with no chat channels on it. If you close it,
-- it stays closed until you turn the switch off and on again (Options > Steward). Nothing is ever
-- typed: there are no chat commands.
-- What was found and done is in StewardDB.logDiag (made, error, how the frame was found).

local TAB = "Steward"
local frame

local function diag()
    StewardDB = StewardDB or {}
    StewardDB.logDiag = StewardDB.logDiag or {}
    return StewardDB.logDiag
end

local function find()
    if not GetChatWindowInfo then return nil end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        -- a closed window keeps its name: it only counts while it is on screen or docked as a tab
        -- (the same test the game's own FCF_OpenNewWindow uses to find a free window)
        local ok, name, _, _, _, _, _, shown = pcall(GetChatWindowInfo, i)
        local f = _G["ChatFrame" .. i]
        if ok and name == TAB and f and (shown or f.isDocked) then return f end
    end
end

local function write(f, when, text)
    if f and f.AddMessage then f:AddMessage("|cff9d9d9d" .. when .. "|r  " .. text, 1, 0.82, 0) end
end

function S:Note(text)
    text = tostring(text or "")
    if text == "" then return end
    local when = date("%H:%M")
    if StewardCharDB then
        local log = StewardCharDB.activity or {}
        StewardCharDB.activity = log
        log[#log + 1] = date("%m-%d ") .. when .. " " .. text
        -- every line has a running number (the newest one's is kept), so reports can send "what you haven't had yet"
        StewardCharDB.activityN = (tonumber(StewardCharDB.activityN) or (#log - 1)) + 1
        while #log > 5000 do table.remove(log, 1) end
    end
    if not (S.Get and S:Get("logTab")) then return end
    if not (frame and frame.AddMessage) then frame = find() end
    if frame then pcall(write, frame, when, text) end
end

local function create()
    local d = diag()
    if not (FCF_OpenNewWindow and GetChatWindowInfo) then d.error = "no FCF_OpenNewWindow" return nil end
    if InCombatLockdown and InCombatLockdown() then return nil end
    local ok, f = pcall(FCF_OpenNewWindow, TAB, true)      -- true: none of the default chat channels
    if not ok then d.error = tostring(f) return nil end
    f = (type(f) == "table" and f) or find()
    if not f then d.error = "the new tab was not found" return nil end
    -- only Steward writes here: no say/party/loot/system lines
    if ChatFrame_RemoveAllMessageGroups then pcall(ChatFrame_RemoveAllMessageGroups, f) end
    if ChatFrame_RemoveAllChannels then pcall(ChatFrame_RemoveAllChannels, f) end
    -- leave you on the tab you were reading
    if FCF_SelectDockFrame and DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME ~= f then pcall(FCF_SelectDockFrame, DEFAULT_CHAT_FRAME) end
    d.made, d.error = date("%m-%d %H:%M"), nil
    return f
end

-- make the tab if it should be there and isn't; fill a new one with what Steward did lately
function S:EnsureLogTab(again)
    if not (S.Get and S:Get("logTab")) or not StewardCharDB then return end
    frame = find()
    if frame then return end
    if StewardCharDB.logTabMade and not again then return end   -- you closed it: it stays closed
    local f = create()
    if not f then return end
    frame, StewardCharDB.logTabMade = f, true
    write(f, date("%H:%M"), "Steward's log. Everything Steward does for you is written here.")
    local log = StewardCharDB.activity or {}
    for i = math.max(1, #log - 29), #log do
        local when, text = tostring(log[i]):match("^%d%d%-%d%d (%d%d:%d%d) (.*)$")
        if when then write(f, when, text) end
    end
end

-- the switch was changed in the options: on again brings a closed tab back
local lastOn
function S:LogTabChanged()
    local on = S:Get("logTab") and true or false
    if lastOn ~= nil and on and not lastOn then S:EnsureLogTab(true) end
    lastOn = on
end

S:On("PLAYER_ENTERING_WORLD", function()
    lastOn = S:Get("logTab") and true or false
    C_Timer.After(4, function() local ok, err = pcall(S.EnsureLogTab, S) if not ok then diag().error = tostring(err) end end)
end)
S:On("PLAYER_REGEN_ENABLED", function()
    if S:Get("logTab") and not frame then pcall(S.EnsureLogTab, S) end
end)

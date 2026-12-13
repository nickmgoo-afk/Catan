-- Steward: where your group is going (1.1.19).
-- Nick 2026-12-11: "I want to be able to see my friend's steward routes ... I want to be able to go where he is
-- going ... it should be my guide line, there is another line for routing to a party member. And then ANOTHER line
-- that routes to his route which I can toggle to have it show the route from me to his goal, or from him to his goal."
--
-- Each Steward tells its party where its guide (or free mode) is taking it: the spot and one line of what for.
-- Yours draws a third line to that spot (Path.lua's "mate" layer), from you or from them, and the tracker says
-- where they're headed; a click on that line switches which end the line starts from.
local _, S = ...
local G = S.G
local PREFIX = "StewardRte"
local FRESH = 300           -- a goal not heard again for this long is dropped (seconds)
local RESEND = 20           -- your own goal is said again this often (60 until 1.1.31)
local mates = {}            -- [short name] = { x, y, inst, mapID, title, at }
S.Mates = mates

-- 1.1.27: what was said and heard, kept with your settings, so "I don't see the blue line" can be looked into
local function diag()
    if not StewardDB then return {} end
    StewardDB.mateDiag = StewardDB.mateDiag or {}
    return StewardDB.mateDiag
end
local function stamp() return date and date("%m-%d %H:%M:%S") or "?" end
local function heardNote(why, from)
    local d = diag()
    d.heardLog = d.heardLog or {}
    d.heardLog[#d.heardLog + 1] = stamp() .. " " .. tostring(from) .. ": " .. why
    while #d.heardLog > 30 do table.remove(d.heardLog, 1) end
end

-- a character's name without its realm. The game can give the sender as "Name-Realm" or as "Name Realm" (seen in
-- Nick's file 12-13: "Sterik Brinnsfolk"), and names never hold a space or a hyphen, so the name is what comes first.
local function short(name)
    if type(name) ~= "string" then return nil end
    return name:match("^([^%-%s]+)")
end

local function channel()
    if IsInRaid and IsInRaid() then return nil end       -- a party's worth: five people, not forty
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

---------------------------------------------------------------- telling the party
-- 1.1.32: what YOUR map shows, so theirs can show the same (Nick 12-13: "WHAT HIS MAP SAYS IS WHAT MY MAP SHOULD
-- SAY"): the spot your own line and arrow go to right now (G.activeGoto: the flight master when the trip starts with
-- a flight, the quest when you've landed), and what your tracker says you're doing.
local function clean(t)
    return (tostring(t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[|\n\r:]", " "))
end
function S:MyGoal()
    local el = G.stepGoto
    if not (el and el.go) or el.corpse then return nil end
    -- a pin he put on the map himself is shared even with his guide switched off (the trip to it works then too)
    if not el.pin and not self:Get("guideShow") then return nil end
    local leg = G.travel and G.travel[1]
    local now = G.activeGoto                       -- what your own line and arrow follow
    local spot = now and now.go or (not leg and el.go) or nil
    local r = spot and self:ResolveGoto(spot)
    if spot and not (r and r.world and r.instance) then return nil end
    if r and S.Secret and S.Secret(r.world.x, r.world.y, r.instance) then return nil end
    local title
    if el.pin then
        title = "a spot marked on the map"
    elseif self:GuideMode() == "free" then
        title = el.label
    elseif G.current then
        local ok, t = pcall(self.StepTitle, self, G.current)
        title = ok and t or nil
    end
    title = clean(title)
    -- on a trip: the trip's step first ("Go to the Auberdine flight master", "Hearth to Auberdine"), then what for
    if leg and leg.text then title = clean(leg.text) .. ", then " .. title end
    title = title:sub(1, 150)
    if not r then return { noSpot = true, title = title } end       -- a Hearthstone or a teleport: no line, as on theirs
    return { x = r.world.x, y = r.world.y, inst = r.instance, mapID = r.mapID or 0, title = title }
end

local lastKey, lastAt = nil, -1000
local function tell(force)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local ch = channel()
    if not ch then lastKey = nil return end
    local on = S:Get("shareRoute")
    local g = on and S:MyGoal() or nil
    local msg = g and (g.noSpot and ("G:2:" .. g.title) or string.format("G:1:%d:%.1f:%.1f:%d:%s", g.inst, g.x, g.y, g.mapID, g.title)) or "G:0"
    local now = GetTime()
    if msg == lastKey and not force and now - lastAt < RESEND then return end
    if msg == "G:0" and lastKey == "G:0" and not force then return end   -- nothing to say, said once
    if not on and lastKey == nil then return end                          -- switched off and never said anything
    lastKey, lastAt = msg, now
    local ok, r = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, ch)
    local d = diag()
    d.sent = (d.sent or 0) + 1
    d.lastSent = stamp() .. " " .. msg:sub(1, 120) .. " -> " .. (ok and tostring(r) or ("error " .. tostring(r)))
end
S.TellRoute = tell

---------------------------------------------------------------- hearing the party
local function unitNamed(name)
    for i = 1, 4 do
        local u = "party" .. i
        if UnitExists(u) and short(UnitName(u)) == name then return u end
    end
end

local function onMessage(prefix, msg, ch, sender)
    if prefix ~= PREFIX or type(msg) ~= "string" then return end
    local name = short(sender)
    if not name or name == short(UnitName("player")) then return end
    if ch ~= "PARTY" then heardNote("ignored, came by " .. tostring(ch), sender) return end
    if not unitNamed(name) then heardNote("ignored, not in your party", sender) return end
    local d = diag()
    d.heard = (d.heard or 0) + 1
    d.lastHeard = stamp() .. " " .. tostring(sender) .. ": " .. msg:sub(1, 120)
    -- 1.1.31: someone just logged in or reloaded and asks where everyone is going: say it now, not in up to a minute
    if msg == "Q" then
        if C_Timer and C_Timer.After then C_Timer.After(1 + math.random() * 2, function() tell(true) end) end
        return
    end
    if msg == "G:0" then
        if mates[name] then mates[name] = nil if S.RefreshGuideUI then S:RefreshGuideUI() end end
        return
    end
    local only = msg:match("^G:2:(.*)$")
    if only then
        local old = mates[name]
        mates[name] = { noSpot = true, title = only:sub(1, 150), at = GetTime() }
        if (not old or not old.noSpot or old.title ~= mates[name].title) and S.RefreshGuideUI then S:RefreshGuideUI() end
        return
    end
    local inst, x, y, mapID, title = msg:match("^G:1:(%-?%d+):(%-?[%d%.]+):(%-?[%d%.]+):(%d+):(.*)$")
    inst, x, y, mapID = tonumber(inst), tonumber(x), tonumber(y), tonumber(mapID)
    if not (inst and x and y) or math.abs(x) > 100000 or math.abs(y) > 100000 then heardNote("could not read: " .. msg:sub(1, 60), sender) return end
    local old = mates[name]
    local changed = not old or old.inst ~= inst or math.abs(old.x - x) > 1 or math.abs(old.y - y) > 1 or old.title ~= title
    mates[name] = { x = x, y = y, inst = inst, mapID = mapID ~= 0 and mapID or nil, title = (title or ""):sub(1, 150), at = GetTime() }
    if changed and S.RefreshGuideUI then S:RefreshGuideUI() end
end
S._mateMessage = onMessage

-- whose goal is shown: the one you're travelling to if they've said theirs, else the first in your party who has
function S:MateGoal()
    if not self:Get("mateLine") then return nil end
    if not channel() then return nil end
    local now = GetTime()
    local function fresh(name)
        local g = name and mates[name]
        if g and now - g.at <= FRESH then return g end
    end
    local follow = self.FollowName and short((self:FollowName()))
    if fresh(follow) and unitNamed(follow) then return follow, mates[follow], unitNamed(follow) end
    for i = 1, 4 do
        local u = "party" .. i
        local name = UnitExists(u) and short(UnitName(u))
        if fresh(name) then return name, mates[name], u end
    end
    return nil
end

-- 1.1.32: the line starts at them unless you click it to start at you, so your map shows what theirs does
function S:MateFrom()
    if StewardDB and StewardDB.mateFromV ~= 2 then StewardDB.mateFrom = "him" StewardDB.mateFromV = 2 end
    return self:Get("mateFrom") == "me" and "me" or "him"
end
function S:MateToggle()
    _G.StewardDB.mateFrom = self:MateFrom() == "him" and "me" or "him"   -- (not S:Set: nothing else hangs on it)
    if self.Path and self.Path.SettingChanged then self.Path.SettingChanged() end
    if self.RefreshGuideUI then self:RefreshGuideUI() end
end

-- for the line (Path.lua): the goal, and where the line starts when that isn't you
function S:MateRoute()
    local name, g, unit = self:MateGoal()
    if not g or g.noSpot then return nil end
    if self:MateFrom() == "him" then
        local v, inst = self:UnitWorld(unit)
        if not v then return nil end
        return g.x, g.y, g.inst, v.x, v.y, inst
    end
    -- from you: no second line over your own when you're both headed to the same spot
    local mine = G.activeGoto and G.activeGoto.go and self:ResolveGoto(G.activeGoto.go)
    if mine and mine.world and mine.instance == g.inst and math.abs(mine.world.x - g.x) < 15 and math.abs(mine.world.y - g.y) < 15 then
        return nil
    end
    return g.x, g.y, g.inst
end

-- the line's colour: a light blue of its own, so it's never taken for your gold line or their class-coloured one
function S:MateColor() return 0.45, 0.85, 1.0 end

-- for the tracker: who, what for, where, how far the goal is from you
function S:MateSummary()
    local name, g = self:MateGoal()
    if not g then return nil end
    local zone
    if g.noSpot then return { name = name, title = g.title, from = self:MateFrom(), noSpot = true } end
    if g.mapID and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, g.mapID)
        zone = ok and info and info.name or nil
    end
    local dist
    local px, py, pinst = self:PlayerWorld()
    if px and pinst == g.inst then dist = math.floor(math.sqrt((px - g.x) ^ 2 + (py - g.y) ^ 2)) end
    return { name = name, title = g.title ~= "" and g.title or nil, zone = zone, dist = dist, from = self:MateFrom() }
end

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
S:On("CHAT_MSG_ADDON", function(prefix, msg, ch, sender) onMessage(prefix, msg, ch, sender) end)
S:On("GROUP_ROSTER_UPDATE", function()
    for name in pairs(mates) do if not unitNamed(name) then mates[name] = nil end end
    if C_Timer and C_Timer.After then C_Timer.After(3, function() tell(true) end) end
end)
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(2, function() tell(false) end) end
-- after a login or reload: ask the party where they're headed, so the blue line is back in seconds
local function ask()
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) or not channel() then return end
    if not S:Get("mateLine") then return end
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, "Q", channel())
end
S:On("PLAYER_ENTERING_WORLD", function()
    if C_Timer and C_Timer.After then C_Timer.After(4, ask) C_Timer.After(4, function() tell(true) end) end
end)

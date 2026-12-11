local _, S = ...

-- Free mode: no guide. You pick up the quests you want; Steward plans the shortest way through
-- what's in your quest log: each quest's objectives (where the game marks them on the map), then
-- its hand-in (who takes it, from Steward's quest data). The same route solver as smart routing
-- puts the stops in order, an objective always before its hand-in. Quests the game gives no spot
-- for on this map, and hand-ins on another continent, are listed but not routed.
-- Quests three or more levels above you (orange and red in the quest log) are held back: Steward
-- never walks you to those. They are listed as "Too high for now" until you level.

local G = S.G

local function dist(ax, ay, bx, by)
    local dx, dy = ax - bx, ay - by
    return math.sqrt(dx * dx + dy * dy)
end

local function title(qid)
    local fn = C_QuestLog and C_QuestLog.GetTitleForQuestID
    return fn and fn(qid) or ("quest " .. qid)
end

-- quests in your log: { id, complete }
local function logQuests()
    local out, CQ = {}, C_QuestLog
    if not (CQ and CQ.GetNumQuestLogEntries and CQ.GetInfo) then return out end
    for i = 1, CQ.GetNumQuestLogEntries() or 0 do
        local info = CQ.GetInfo(i)
        if info and not info.isHeader and info.questID and info.questID > 0 and not info.isHidden then
            local lvl = tonumber(info.difficultyLevel) or tonumber(info.level) or 0
            if lvl <= 0 then
                local q = S.QDB_QUESTS and S.QDB_QUESTS[info.questID]
                lvl = q and tonumber(q[2]) or 0
            end
            out[#out + 1] = { id = info.questID, level = lvl,
                complete = CQ.IsComplete and CQ.IsComplete(info.questID) or false }
        end
    end
    return out
end

-- where the game marks each quest's objectives on the map you're on
local function objectiveSpots(mapID)
    local out, CQ = {}, C_QuestLog
    if not (mapID and CQ and CQ.GetQuestsOnMap) then return out end
    local ok, list = pcall(CQ.GetQuestsOnMap, mapID)
    for _, q in ipairs(ok and list or {}) do
        if q.questID and q.x and q.y then
            out[q.questID] = { mapID = mapID, x = q.x * 100, y = q.y * 100, radius = 15, objective = true }
        end
    end
    return out
end

local function world(go)
    local r = go and S:ResolveGoto(go)
    if r and r.world then return r.world.x, r.world.y, r.instance end
end

-- the plan: G.free = { stops = { {kind, qid, label, go}, ... }, unplaced = { names } }
function S:FreePlan()
    G.free = nil
    if self:GuideMode() ~= "free" or (S.InInstance and S.InInstance()) then return nil end
    local px, py, pinst = self:PlayerWorld()
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local spots = objectiveSpots(mapID)
    local nodes, unplaced, tooHigh = {}, {}, {}
    local myLevel = UnitLevel and UnitLevel("player") or 0
    local n = 0
    local function add(kind, qid, label, go, pred)
        local x, y, inst = world(go)
        if not (x and px and inst == pinst) then return nil end
        n = n + 1
        local node = { x = x, y = y, preds = {}, key = kind .. qid, step = { index = n }, kind = kind, qid = qid,
            label = label, go = go }
        if pred then node.preds[pred] = true end
        nodes[#nodes + 1] = node
        return node
    end
    for _, q in ipairs(logQuests()) do
        local name = title(q.id)
        if q.level and q.level > 0 then name = name .. " [" .. q.level .. "]" end
        local fin = self.QDBFinisher and self:QDBFinisher(q.id)
        local handLabel = "Hand in: " .. name .. (fin and fin.who and (" -- " .. fin.who) or "")
        if q.complete then
            if not (fin and add("turnin", q.id, handLabel, fin.go)) then unplaced[#unplaced + 1] = name end
        elseif myLevel > 0 and q.level and q.level >= myLevel + 3 then
            -- orange or red for you: not routed (the walk there and the fight are both likely to kill you)
            tooHigh[#tooHigh + 1] = name
        else
            local obj = spots[q.id] and add("do", q.id, "Do: " .. name, spots[q.id])
            if obj then
                if fin then add("turnin", q.id, handLabel, fin.go, obj) end
            else
                unplaced[#unplaced + 1] = name
            end
        end
    end
    local stops = {}
    if px and #nodes > 0 and S.RouteTopo and S.RouteSolve then
        local order, succ = S.RouteTopo(nodes)
        local route = S.RouteSolve(order, succ, px, py, nil)
        for _, node in ipairs(route) do stops[#stops + 1] = node end
    end
    table.sort(unplaced)
    table.sort(tooHigh)
    G.free = { stops = stops, unplaced = unplaced, tooHigh = tooHigh }
    -- what Free mode saw, kept whenever it changes (the last 40), so a "it didn't update" report can be
    -- checked afterwards: the stops in order, the quests with no spot, the ones held back, your map
    local parts = {}
    for i, node in ipairs(stops) do if i <= 6 then parts[#parts + 1] = node.label end end
    local sig = table.concat(parts, " > ") .. " | no spot: " .. table.concat(unplaced, ", ") .. " | too high: " .. table.concat(tooHigh, ", ")
    if StewardCharDB and sig ~= S.freeSig then
        S.freeSig = sig
        local log = StewardCharDB.freeLog or {}
        StewardCharDB.freeLog = log
        log[#log + 1] = date("%m-%d %H:%M:%S ") .. "map " .. tostring(mapID) .. " lvl " .. tostring(myLevel) .. ": " .. sig
        while #log > 40 do table.remove(log, 1) end
    end
    return G.free
end

-- where the arrow points in Free mode
function S:FreeGoto()
    local f = G.free
    local first = f and f.stops and f.stops[1]
    if not first then return nil end
    return { go = first.go, free = true, label = first.label }
end

-- what is left of a quest's objectives, as the quest log words them ("Ashenvale Bear slain: 3/8")
local function objectivesLeft(qid)
    local out, CQ = {}, C_QuestLog
    if not (CQ and CQ.GetQuestObjectives) then return out end
    local ok, list = pcall(CQ.GetQuestObjectives, qid)
    for _, o in ipairs(ok and type(list) == "table" and list or {}) do
        if o and not o.finished and type(o.text) == "string" and o.text ~= "" then out[#out + 1] = o.text end
    end
    return out
end

-- the panel's lines: the next few stops (the first one with what is left to do there), then the
-- quests held back for your level, then how many have no spot here
function S:FreeLines()
    local f = G.free
    if not f then return nil end
    local lines = {}
    -- at least the next five stops; more if you asked to see more steps ahead (Options > Guide)
    local most = math.max(5, (tonumber(S.Get and S:Get("stepsAhead")) or 1) + 1)
    for i, stop in ipairs(f.stops) do
        if i > most then break end
        lines[#lines + 1] = (i == 1 and "Next: " or "Then: ") .. stop.label
        if i == 1 and stop.kind == "do" then
            for k, text in ipairs(objectivesLeft(stop.qid)) do
                if k > 4 then break end
                lines[#lines + 1] = "   " .. text
            end
        end
    end
    for i, name in ipairs(f.tooHigh or {}) do
        if i > 3 then
            lines[#lines + 1] = string.format("Too high for now: %d more", #f.tooHigh - 3)
            break
        end
        lines[#lines + 1] = "Too high for now: " .. name
    end
    if #f.unplaced > 0 then
        lines[#lines + 1] = string.format("No spot on this map: %d quest%s", #f.unplaced, #f.unplaced == 1 and "" or "s")
    end
    return lines
end

-- re-plan as you walk: the solver is cheap for a quest log's worth of stops
C_Timer.NewTicker(2, function()
    if S:GuideMode() == "free" and S.UpdateGuide then S:UpdateGuide() end
end)

-- StepGuide（下一步）：根据你现在的状态，一步一步告诉你该做什么。
-- 只读取游戏信息并显示提示，不会替你按键、移动或自动做任何事。
local ADDON, ns = ...
local D = ns.Data

local WIDTH = 300
local PAD = 8
local HEADER_H = 22
local MAX_STEPS = 10

local SG = CreateFrame("Frame", "StepGuideFrame", UIParent)
ns.SG = SG

local db
local dirty = true
local steps = {}
local trackedKey
local scrollOffset = 0
local showRotation = false

-- 打法小抄里的 {技能名} 换成你技能栏上的按键（按键是小帮手插件读出来的）
-- 一行里有还没学的技能就整行不显示
local function rotationLine(line)
  local api = _G.SidekickAPI
  local skip = false
  if line == "@aura" then
    line = api and api.auraLine and api.auraLine()
      or "光环：普通怪开 {惩罚光环}惩罚光环；精英、比你高 2 级的怪开 {虔诚光环}虔诚光环"
  end
  local text = line:gsub("{(.-)}", function(name)
    local k = api and api.spellKey and api.spellKey(name)
    if not api then return "" end
    if k == nil then skip = true return "" end
    if k == false then return "|cffff6060[没放上技能栏]|r" end
    if k == "click" then return "|cff40ff40[鼠标点]|r" end
    return "|cff40ff40[" .. k .. "]|r"
  end)
  if skip then return nil end
  return text
end
local showFlights = false
local atTrainer = false
local lastError

---------------------------------------------------------------------------
-- 安全调用：这个客户端的接口有新有旧，全部包一层，没有就跳过
---------------------------------------------------------------------------
local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
  return nil
end

local function playerLevel() return UnitLevel("player") or 1 end
local function playerClass() local _, c = UnitClass("player") return c end

---------------------------------------------------------------------------
-- 读取状态
---------------------------------------------------------------------------
local function talentSources()
  local res = {}
  if UnitCharacterPoints then res.char = try(UnitCharacterPoints, "player") end
  if GetUnspentTalentPoints then res.unspent = try(GetUnspentTalentPoints) end
  if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo
     and C_Traits.GetTreeCurrencyInfo then
    local cfg = try(C_ClassTalents.GetActiveConfigID)
    local info = cfg and try(C_Traits.GetConfigInfo, cfg)
    if type(info) == "table" and type(info.treeIDs) == "table" then
      local total, found = 0, false
      for _, treeID in ipairs(info.treeIDs) do
        local cur = try(C_Traits.GetTreeCurrencyInfo, cfg, treeID, false)
        if type(cur) == "table" then
          for _, c in ipairs(cur) do
            if type(c.quantity) == "number" then total = total + c.quantity; found = true end
          end
        end
      end
      if found then res.traits = total end
    end
  end
  return res
end

local function unspentTalents()
  local best
  for _, v in pairs(talentSources()) do
    if type(v) == "number" and v >= 0 and v <= 80 and (not best or v > best) then best = v end
  end
  return best
end

local function freeBagSlots()
  local total, any = 0, false
  for bag = 0, 4 do
    local n
    if C_Container and C_Container.GetContainerNumFreeSlots then
      n = try(C_Container.GetContainerNumFreeSlots, bag)
    elseif GetContainerNumFreeSlots then
      n = try(GetContainerNumFreeSlots, bag)
    end
    if type(n) == "number" then total = total + n; any = true end
  end
  if any then return total end
end

local function lowestDurability()
  local low
  for slot = 1, 18 do
    local cur, max = try(GetInventoryItemDurability, slot)
    if type(cur) == "number" and type(max) == "number" and max > 0 then
      local p = cur / max
      if not low or p < low then low = p end
    end
  end
  return low
end

local function playerMap()
  if not (C_Map and C_Map.GetBestMapForUnit) then return end
  local mapID = try(C_Map.GetBestMapForUnit, "player")
  if not mapID then return end
  local pos = try(C_Map.GetPlayerMapPosition, mapID, "player")
  if not pos then return mapID end
  local x, y = pos.x, pos.y
  if pos.GetXY then x, y = pos:GetXY() end
  return mapID, x, y
end

-- 高度（游戏给的话）：用来分辨楼上楼下
local function playerZ()
  if not UnitPosition then return nil end
  local ok, _, _, z = pcall(UnitPosition, "player")
  if not ok or type(z) ~= "number" then return nil end
  local okS, secret = pcall(function() return issecretvalue and issecretvalue(z) end)
  if okS and secret then return nil end
  if z == 0 then return nil end
  return z
end

local function worldPos(mapID, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local _, p = try(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
  if not p then return end
  local wx, wy = p.x, p.y
  if p.GetXY then wx, wy = p:GetXY() end
  return wx, wy
end

local mapNames = {}
local function mapName(mapID)
  if not mapID then return end
  if mapNames[mapID] == nil then
    local info = C_Map and try(C_Map.GetMapInfo, mapID)
    mapNames[mapID] = (info and info.name) or false
  end
  return mapNames[mapID] or nil
end

local function makePoint(mapID, x, y, label)
  local wx, wy = worldPos(mapID, x, y)
  return { mapID = mapID, x = x, y = y, wx = wx, wy = wy, label = label }
end

-- 这个点是不是在地图上看得见、地面走不进去的那一片（D.hiddenSpots，比如地下）
local function hiddenSpot(mapID, x, y)
  if not (D.hiddenSpots and mapID and x) then return nil end
  for _, h in ipairs(D.hiddenSpots) do
    if h.map == mapID then
      local ax, ay = worldPos(mapID, x, y)
      local bx, by = worldPos(mapID, h.x / 100, h.y / 100)
      if ax and bx and math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) <= h.r then return h end
    end
  end
end
local function hiddenNote(mapID, x, y)
  local h = hiddenSpot(mapID, x, y)
  if h and h.via then return ("（在地下，地面走不进去：先到 %.0f, %.0f %s）"):format(h.via.x, h.via.y, h.viaHint or "下楼梯"), h end
  if h and h.note then return "（" .. h.note .. "）", h end
end

---------------------------------------------------------------------------
-- Questie 的数据（装了才用）：交任务的人在哪、任务目标在哪
---------------------------------------------------------------------------
local function questieReady()
  return QuestieLoader and Questie and Questie.API and Questie.API.isReady and true or false
end

local function areaToMap(areaId)
  if not questieReady() then return end
  local ok, m = pcall(function()
    return QuestieLoader:ImportModule("ZoneDB"):GetUiMapIdByAreaId(areaId)
  end)
  if ok and type(m) == "number" and m > 0 then return m end
end

local function addSpawns(out, spawns, label, limit)
  if type(spawns) ~= "table" then return end
  for areaId, list in pairs(spawns) do
    local m = areaToMap(areaId)
    if m and type(list) == "table" then
      for _, s in ipairs(list) do
        if #out >= limit then return end
        if type(s) == "table" and type(s[1]) == "number" and type(s[2]) == "number"
           and s[1] >= 0 and s[2] >= 0 then
          out[#out + 1] = makePoint(m, s[1] / 100, s[2] / 100, label)
        end
      end
    end
  end
end

-- 当前地图上的商人（Questie 的数据）：kind = "repair" 只要能修理的，"any" 任何能卖东西的，"inn" 旅店老板
-- Questie 的 NPC 有好几万个，一次全查一遍会让游戏卡一下。所以登录后分成很多小份慢慢查（每帧 600 个），
-- 只记下商人/修理/旅店老板在哪张地图，以后换地图时直接查这个小索引。
local vendorCache = {}
local npcIndex          -- [areaId] = { {id=, flags=}, ... }
local walkers           -- [areaId] = { npcId, ... }：有巡逻路线的 NPC（卫兵等），给“沿路走”用
local indexing = false

local function buildNpcIndex()
  if npcIndex or indexing or not questieReady() then return end
  indexing = true
  local ok, QDB = pcall(function() return QuestieLoader:ImportModule("QuestieDB") end)
  if not ok or not QDB or not QDB.NPCPointers then indexing = false return end
  local want = bit.bor(QDB.npcFlags.VENDOR or 0, QDB.npcFlags.REPAIR or 0, QDB.npcFlags.INNKEEPER or 0)
  local ids = {}
  for id in pairs(QDB.NPCPointers) do ids[#ids + 1] = id end
  local idx, walk, i = {}, {}, 1
  local function step()
    local stop = math.min(i + 599, #ids)
    local ok2 = pcall(function()
      for k = i, stop do
        local id = ids[k]
        local paths = QDB.QueryNPCSingle(id, "waypoints")
        if type(paths) == "table" then
          for areaId, list in pairs(paths) do
            if type(list) == "table" and next(list) ~= nil then
              walk[areaId] = walk[areaId] or {}
              table.insert(walk[areaId], id)
            end
          end
        end
        local flags = QDB.QueryNPCSingle(id, "npcFlags")
        if type(flags) == "number" and bit.band(flags, want) ~= 0 then
          local spawns = QDB.QueryNPCSingle(id, "spawns")
          if type(spawns) == "table" then
            for areaId in pairs(spawns) do
              idx[areaId] = idx[areaId] or {}
              table.insert(idx[areaId], { id = id, flags = flags })
            end
          end
        end
      end
    end)
    i = stop + 1
    if not ok2 then indexing = false return end
    if i <= #ids then
      C_Timer.After(0, step)
    else
      npcIndex = idx
      walkers = walk
      indexing = false
      vendorCache = {}
      dirty = true
      if ns.Paths then ns.Paths.patrolsChanged = true end
    end
  end
  C_Timer.After(0, step)
end

-- 某张地图上所有 NPC 的巡逻路线（每条是一串 {x, y}，0~100）
local patrolCache = {}
function ns.patrolLines(mapID)
  if not walkers or not questieReady() then return nil end
  if patrolCache[mapID] then return patrolCache[mapID] end
  local out = {}
  pcall(function()
    local QDB = QuestieLoader:ImportModule("QuestieDB")
    local ZDB = QuestieLoader:ImportModule("ZoneDB")
    local areaId = ZDB:GetAreaIdByUiMapId(mapID)
    if not areaId then return end
    for _, id in ipairs(walkers[areaId] or {}) do
      local paths = QDB.QueryNPCSingle(id, "waypoints")
      local list = type(paths) == "table" and paths[areaId]
      if type(list) == "table" then
        if type(list[1]) == "table" and type(list[1][1]) == "number" then
          out[#out + 1] = list -- 只有一条路线
        else
          for _, line in ipairs(list) do
            if type(line) == "table" and #line >= 2 then out[#out + 1] = line end
          end
        end
      end
    end
  end)
  patrolCache[mapID] = out
  return out
end

local function vendorPoints(kind)
  local curMap = playerMap()
  if not curMap or not questieReady() then return nil end
  if not npcIndex then buildNpcIndex() return nil end
  local key = kind .. ":" .. curMap
  if vendorCache[key] ~= nil then return vendorCache[key] or nil end
  local ok, points = pcall(function()
    local QDB = QuestieLoader:ImportModule("QuestieDB")
    local ZDB = QuestieLoader:ImportModule("ZoneDB")
    local areaId = ZDB:GetAreaIdByUiMapId(curMap)
    if not areaId then return {} end
    local mask = (kind == "repair") and QDB.npcFlags.REPAIR
      or (kind == "inn") and QDB.npcFlags.INNKEEPER or QDB.npcFlags.VENDOR
    if not mask then return {} end
    local out = {}
    for _, n in ipairs(npcIndex[areaId] or {}) do
      if bit.band(n.flags, mask) == mask then
        local id = n.id
        local spawns = QDB.QueryNPCSingle(id, "spawns")
        local here = type(spawns) == "table" and spawns[areaId]
        -- 会到处走的流动商人（比如安东尼奥·皮雷利）不算：数据库里只有他的出发点，走过去人早就不在了
        local paths = QDB.QueryNPCSingle(id, "waypoints")
        local walks = type(paths) == "table" and type(paths[areaId]) == "table" and next(paths[areaId]) ~= nil
        -- 不算的：工程学召唤出来的修理机器人（几分钟就消失，数据里却记着它出现过的地方），
        -- 和数据里什么都没有（没阵营、没“友好”、没头衔）的 NPC，多半也是临时出现的（2026-11-26 哨兵岭的 Repair Bot）
        local name = QDB.QueryNPCSingle(id, "name")
        local friendly = QDB.QueryNPCSingle(id, "friendlyToFaction")
        local sub = QDB.QueryNPCSingle(id, "subName")
        local summoned = type(name) == "string" and (name:find("Repair Bot", 1, true) or name:find("修理机器人", 1, true))
        local noData = QDB.QueryNPCSingle(id, "factionID") == nil and friendly == nil and (sub == nil or sub == "")
        if type(here) == "table" and not walks and not summoned and not noData and QDB.IsFriendlyToPlayer(friendly) then
          for j = 1, math.min(#here, 3) do
            local sp = here[j]
            if type(sp) == "table" and type(sp[1]) == "number" and sp[1] >= 0 and #out < 200 then
              -- 在楼上/地下的商人：名字后面写上，免得在一楼转半天
              local hs = hiddenSpot(curMap, sp[1] / 100, sp[2] / 100)
              out[#out + 1] = makePoint(curMap, sp[1] / 100, sp[2] / 100,
                (hs and hs.tag) and (name .. "（" .. hs.tag .. "）") or name)
            end
          end
        end
      end
    end
    return out
  end)
  if not ok then return nil end
  vendorCache[key] = (#points > 0) and points or false
  return vendorCache[key] or nil
end

local questieCache = {}

-- 返回 { finisherName=, finisher={点...}, objectives={ {name=, points={...}}, ... } }
local function questieQuest(questID)
  if questieCache[questID] ~= nil then return questieCache[questID] or nil end
  if not questieReady() then return nil end
  local ok, data = pcall(function()
    local QDB = QuestieLoader:ImportModule("QuestieDB")
    local q = QDB.GetQuest(questID)
    if not q then return false end
    local res = { finisher = {}, objectives = {} }

    local f = q.Finisher
    if type(f) == "table" then
      local ent
      if type(f.NPC) == "table" and f.NPC[1] then ent = QDB:GetNPC(f.NPC[1])
      elseif type(f.GameObject) == "table" and f.GameObject[1] then ent = QDB:GetObject(f.GameObject[1]) end
      if ent then
        res.finisherName = ent.name
        addSpawns(res.finisher, ent.spawns, ent.name, 30)
      end
    end

    if type(q.ObjectiveData) == "table" then
      for _, o in ipairs(q.ObjectiveData) do
        local entry = { points = {} }
        if o.Type == "monster" and o.Id then
          local npc = QDB:GetNPC(o.Id)
          if npc then entry.name = npc.name; addSpawns(entry.points, npc.spawns, npc.name, 150) end
        elseif o.Type == "object" and o.Id then
          local obj = QDB:GetObject(o.Id)
          if obj then entry.name = obj.name; addSpawns(entry.points, obj.spawns, obj.name, 150) end
        elseif o.Type == "killcredit" and type(o.IdList) == "table" then
          for i = 1, math.min(#o.IdList, 8) do
            local npc = QDB:GetNPC(o.IdList[i])
            if npc then
              entry.name = entry.name or npc.name
              addSpawns(entry.points, npc.spawns, npc.name, 150)
            end
          end
        elseif o.Type == "item" and o.Id then
          local item = QDB:GetItem(o.Id)
          if item then
            entry.name = item.name
            if type(item.npcDrops) == "table" then
              for i = 1, math.min(#item.npcDrops, 8) do
                local npc = QDB:GetNPC(item.npcDrops[i])
                if npc then addSpawns(entry.points, npc.spawns, npc.name, 150) end
              end
            end
            if type(item.objectDrops) == "table" then
              for i = 1, math.min(#item.objectDrops, 8) do
                local obj = QDB:GetObject(item.objectDrops[i])
                if obj then addSpawns(entry.points, obj.spawns, obj.name, 150) end
              end
            end
          end
        end
        if entry.name or #entry.points > 0 then res.objectives[#res.objectives + 1] = entry end
      end
    end
    return res
  end)
  if ok then
    questieCache[questID] = data or false
    return data or nil
  end
  questieCache[questID] = false
  return nil
end

---------------------------------------------------------------------------
-- 任务日志
---------------------------------------------------------------------------
local GROUP_TAGS = { [1] = true, [62] = true, [81] = true, [82] = true, [85] = true }

local function readObjectives(questID, logIndex)
  local list = {}
  if C_QuestLog and C_QuestLog.GetQuestObjectives then
    local objs = try(C_QuestLog.GetQuestObjectives, questID)
    if type(objs) == "table" then
      for _, o in ipairs(objs) do
        if type(o.text) == "string" and o.text ~= "" then
          list[#list + 1] = { text = o.text, done = o.finished and true or false }
        end
      end
      return list
    end
  end
  if GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
    local cnt = try(GetNumQuestLeaderBoards, logIndex) or 0
    for j = 1, cnt do
      local text, _, done = try(GetQuestLogLeaderBoard, j, logIndex)
      if type(text) == "string" and text ~= "" then
        list[#list + 1] = { text = text, done = done and true or false }
      end
    end
  end
  return list
end

local function readQuests()
  local quests = {}
  local header = ""
  local useNew = C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetNumQuestLogEntries
  local n
  if useNew then n = try(C_QuestLog.GetNumQuestLogEntries)
  elseif GetNumQuestLogEntries then n = try(GetNumQuestLogEntries) end
  n = tonumber(n) or 0

  for i = 1, n do
    local title, level, group, isHeader, questID, complete, hidden
    if useNew then
      local info = try(C_QuestLog.GetInfo, i)
      if type(info) == "table" then
        title, level, group, isHeader, questID, hidden =
          info.title, info.level, info.suggestedGroup, info.isHeader, info.questID, info.isHidden
        if not level or level <= 0 then level = info.difficultyLevel end
      end
    elseif GetQuestLogTitle then
      local t, l, g, h, _, c, _, id = try(GetQuestLogTitle, i)
      title, level, group, isHeader, questID = t, l, g, h, id
      complete = (c == 1 or c == true)
    end

    if title then
      if isHeader then
        header = title
      elseif questID and questID > 0 and not hidden then
        if C_QuestLog and C_QuestLog.IsComplete then
          complete = try(C_QuestLog.IsComplete, questID) and true or false
        end
        local failed = C_QuestLog and C_QuestLog.IsFailed and try(C_QuestLog.IsFailed, questID)
        local tagID, tagName
        if C_QuestLog and C_QuestLog.GetQuestTagInfo then
          local t = try(C_QuestLog.GetQuestTagInfo, questID)
          if type(t) == "table" then tagID, tagName = t.tagID, t.tagName end
        elseif GetQuestTagInfo then
          tagID, tagName = try(GetQuestTagInfo, questID)
        end
        if not level or level <= 0 then level = playerLevel() end
        -- 任务要用的物品（比如装水样的瓶子）：GetQuestLogSpecialItemInfo 用的是任务日志里的第几行
        local item
        local link, icon = try(GetQuestLogSpecialItemInfo, i)
        if type(link) == "string" then
          local id = tonumber(link:match("item:(%d+)"))
          if id then item = { link = link, icon = icon, id = id, name = link:match("%[(.-)%]"), logIndex = i } end
        end
        quests[#quests + 1] = {
          id = questID, title = title, level = level, header = header,
          complete = complete, failed = failed and true or false,
          group = ((tonumber(group) or 0) > 1) or (tagID and GROUP_TAGS[tagID]) or false,
          tagName = tagName, item = item,
          objectives = readObjectives(questID, i),
        }
      end
    end
  end
  return quests
end

---------------------------------------------------------------------------
-- 生成步骤
---------------------------------------------------------------------------
local C_GREEN, C_GOLD, C_ORANGE, C_RED, C_GRAY, C_WHITE, C_PURPLE =
  "|cff40ff40", "|cffffd100", "|cffff9a2e", "|cffff4040", "|cffa0a0a0", "|cffffffff", "|cffc080ff"

---------------------------------------------------------------------------
-- 跨地图带路（Travel.lua 算路线）
---------------------------------------------------------------------------
local TR = ns.Travel
local routeCache = {}

local function onThisMap(points)
  local curMap = playerMap()
  if not points or not curMap then return false end
  for _, p in ipairs(points) do if p.mapID == curMap then return true end end
  return false
end

-- 分段带路：走到过的路口记下来，之后不再让你往回走；也可以手动点“下一段 / 上一段”
local through = {}  -- [路口] = { at = 时间, wx, wy }
local legSkip = {}  -- [步骤 key] = 箭头往后跳了几段（手动点“下一段”）
local function throughFor()
  local now = GetTime()
  local mapID, x, y = playerMap()
  local pwx, pwy
  if mapID and x and TR then local _; _, pwx, pwy = TR.world(mapID, x, y) end
  local set = {}
  for L, t in pairs(through) do
    local far = pwx and t.wx and math.sqrt((pwx - t.wx) ^ 2 + (pwy - t.wy) ^ 2) > 600
    if now - t.at > 1200 or far then through[L] = nil else set[L] = true end
  end
  return set
end

-- 矿道地铁里面跟外面的地图不连着（读不到你的位置），路线和箭头单独处理
local function inTram(mapID)
  local n = (mapID and mapName(mapID)) or (GetRealZoneText and GetRealZoneText()) or ""
  return (n:find("地铁", 1, true) or n:find("Tram", 1, true)) and true or false
end
local function tramData()
  for _, tr in ipairs(D.transports or {}) do if tr.kind == "tram" then return tr end end
end
-- 记下进地铁之前在哪张地图，就知道你是从哪头进来的
local function noteZone()
  if not (TR and db) then return end
  local mapID = playerMap()
  if inTram(mapID) then
    if db.tramFrom == nil then db.tramFrom = db.lastZone or 0 end
  elseif mapID then
    db.tramFrom = nil
    local z = TR.zoneOf(mapID)
    if db.lastZone ~= z then legSkip = {} end -- 换了地图：手动跳的段数清零
    db.lastZone = z
  end
end

-- 在地铁里：比一比“坐车到另一头再走”和“从进来的地方走出去”哪个快
local function tramRoute(key, points)
  local tr = tramData()
  if not (tr and TR.portEnds) then return end
  local now = GetTime()
  local c = routeCache[key]
  if c and c.map == "tram" and now - c.at < 3 then return c.route end
  local fe, te = TR.portEnds(tr)
  local here, there = fe, te
  local hereName, thereName = mapName(tr.from.map) or "暴风城", mapName(tr.to.map) or "铁炉堡"
  if db.tramFrom == tr.to.map then here, there, hereName, thereName = te, fe, thereName, hereName end
  local lv = playerLevel()
  local okH, rH = pcall(TR.plan, points, { mapID = here.map, x = here.x, y = here.y, level = lv })
  local okT, rT = pcall(TR.plan, points, { mapID = there.map, x = there.x, y = there.y, level = lv })
  rH = (okH and rH and not rH.failed) and rH or nil
  rT = (okT and rT and not rT.failed) and rT or nil
  -- 从进来的这头出发的路线如果又回去坐地铁，那就是“坐车”
  local hUsesTram = false
  for _, leg in ipairs(rH and rH.legs or {}) do
    if leg.mode == "port" and leg.node and leg.node.tr == tr then hUsesTram = true break end
  end
  local ride = rT and (not rH or hUsesTram or rT.secs + tr.time < rH.secs) or false
  local base = ride and rT or rH
  local r
  if base then
    r = {}
    for k, v in pairs(base) do r[k] = v end
    r.secs = (r.secs or 0) + (ride and tr.time or 0)
    r.tram = { ride = ride and true or false, here = hereName, there = thereName }
  end
  routeCache[key] = { at = now, map = "tram", route = r }
  return r
end

local function routeFor(key, points)
  if not TR or not points or #points == 0 then return end
  local mapID, x, y = playerMap()
  if inTram(mapID) then return tramRoute(key, points) end
  if not (mapID and x) then return end
  local now = GetTime()
  local c = routeCache[key]
  if c and c.map == mapID and now - c.at < 1.5 then return c.route end
  local ok, r = pcall(TR.plan, points, { mapID = mapID, x = x, y = y, level = playerLevel(), through = throughFor() })
  if not ok then
    if db then db.lastError = "route: " .. tostring(r) end
    r = nil
  end
  routeCache[key] = { at = now, map = mapID, route = r }
  return r
end

-- 目标都在别的地图时，在这一条下面写上怎么走
local function addRoute(lines, key, points, full)
  if not TR or not points or #points == 0 or onThisMap(points) then return end
  local r = routeFor(key, points)
  if not r then return end
  if full then
    lines[#lines + 1] = C_GOLD .. "怎么去：|r" .. C_GRAY .. "（箭头指的是绿色那一段；箭头右边可以点“下一段 / 上一段”）|r"
    local k = 1 + (legSkip[key] or 0) + (r.tram and 1 or 0)
    for _, s in ipairs(TR.describe(r, 6)) do
      if s:find("^" .. k .. "%) ") then s = C_GREEN .. "→ " .. s .. "|r" end
      lines[#lines + 1] = s
    end
  else
    local first = r.legs and r.legs[1]
    local s = first and TR.legText(first, playerLevel(), true)
    if r.tram then
      s = r.tram.ride and ("在站台等车，坐到%s那头，下车顺着通道走出去"):format(r.tram.there)
        or "不用坐车，从你进来的通道走出去"
    end
    lines[#lines + 1] = C_GOLD .. "怎么去：|r" .. (s or "点这一条看路线")
      .. C_GRAY .. "（点这一条看完整路线）|r"
  end
end

local function talentStep(list)
  local unspent = unspentTalents()
  local level = playerLevel()
  if unspent == nil then
    -- 读不到天赋点数：每升一级提醒一次，点一下就消失
    if level >= 10 and (db.talentAck or 0) < level then
      list[#list + 1] = {
        key = "talent", color = C_PURPLE, title = "看看有没有天赋点",
        lines = { "按 N 打开天赋面板，右上角“未使用的天赋”不是 0 就要加点", "看完点这一条，它就消失" },
        onClick = function() db.talentAck = playerLevel() end,
      }
    end
    return
  end
  if unspent <= 0 then return end

  local plan = D.talentPlan[playerClass() or ""]
  local lines = {}
  if plan then
    local counts, order = {}, {}
    for lv = math.max(level - unspent + 1, 10), level do
      for _, p in ipairs(plan) do
        if lv >= p.from and lv <= p.to then
          if not counts[p] then counts[p] = 0; order[#order + 1] = p end
          counts[p] = counts[p] + 1
          break
        end
      end
    end
    for _, p in ipairs(order) do
      lines[#lines + 1] = ("点【%s】%s（%s）"):format(p.name, counts[p] > 1 and (" ×" .. counts[p]) or "", p.where)
      lines[#lines + 1] = C_GRAY .. "作用：" .. p.why .. "|r"
    end
    if #order == 0 then lines[#lines + 1] = "这一级还没规划，问一下 Claude 该点哪个" end
  else
    lines[#lines + 1] = "这个职业还没写规划，问一下 Claude 该点哪个"
  end
  table.insert(lines, 1, "按 N 打开天赋面板")
  lines[#lines + 1] = "最后点下面的“应用改动”才算数"
  list[#list + 1] = {
    key = "talent", color = C_PURPLE,
    title = ("加天赋（有 %d 点没用）"):format(unspent), lines = lines,
  }
end

local function upkeepSteps(list)
  local low = lowestDurability()
  if low and low < 0.25 then
    list[#list + 1] = {
      key = "repair", color = C_ORANGE,
      title = ("修装备（最差的一件只剩 %d%%）"):format(math.floor(low * 100)),
      lines = { "找头上有铁砧图标的商人（铁匠、武器商、护甲商）", "打开商人窗口，点下面的修理按钮",
                C_GRAY .. "点这一条，箭头指向这张地图上最近的修理商|r" },
      points = vendorPoints("repair"), noAuto = true,
    }
  end
  local free = freeBagSlots()
  if free and free <= 3 then
    if free == 0 then
      list[#list + 1] = {
        key = "bags", color = C_RED,
        title = "背包满了：捡不了东西，任务物品也拿不到",
        lines = { "现在就腾一格：打开背包，把一件不值钱的东西拖到背包外面松手，点“是”丢掉",
                  "不知道丢哪个：输入 /sk bags 看“可以卖”那一组",
                  "然后去卖东西：点这一条，箭头指向这张地图上最近的商人" },
        points = vendorPoints("any"), noAuto = true,
      }
    else
      list[#list + 1] = {
        key = "bags", color = C_ORANGE,
        title = ("清背包（只剩 %d 格）"):format(free),
        lines = { "找任意商人，右键点灰色字的物品卖掉", C_GRAY .. "点这一条，箭头指向这张地图上最近的商人|r" },
        points = vendorPoints("any"), noAuto = true,
      }
    end
  end
end

local function trainerStep(list)
  local level = playerLevel()
  local even = level - (level % 2)
  if even < 2 or even <= (db.trainedLevel or 0) then return end
  local t = D.trainer[playerClass() or ""]
  local lines, points, name = {}, nil, nil
  if t then
    name = t.name
    lines[#lines + 1] = ("找 %s（%s）"):format(t.name, t.place)
    local parts = {}
    for lv = (db.trainedLevel or 0) + 2, even, 2 do
      if t.skills[lv] then parts[#parts + 1] = ("%d 级：%s"):format(lv, t.skills[lv]) end
    end
    for _, s in ipairs(parts) do lines[#lines + 1] = "能学 " .. s end
    local m = areaToMap(t.areaId)
    if m then points = { makePoint(m, t.x / 100, t.y / 100, t.name) } end
  else
    lines[#lines + 1] = "回主城或新手村找你的职业训练师（问卫兵）"
  end
  lines[#lines + 1] = C_GRAY .. "不用专门跑一趟，回城时顺路去。去过训练师后自动消失|r"
  list[#list + 1] = {
    key = "trainer", color = C_GOLD, title = ("学新技能（%d 级有新的）"):format(even),
    lines = lines, points = points, targetName = name,
  }
end


---------------------------------------------------------------------------
-- 新手常忘的事：开飞行点、绑炉石、补吃喝
---------------------------------------------------------------------------
local function flightSteps(list)
  if not TR or playerLevel() < 5 then return end
  local mapID = playerMap()
  if not mapID then return end
  local ok, nodes = pcall(TR.undiscoveredHere, TR.zoneOf(mapID))
  if not ok or type(nodes) ~= "table" then return end
  for _, n in ipairs(nodes) do
    local x, y = TR.toMap(n.cont, n.wx, n.wy, mapID)
    if x and x > 0 and x < 1 and y > 0 and y < 1 then
      list[#list + 1] = {
        key = "flight" .. tostring(n.id), color = C_GOLD, flight = true,
        title = ("顺路开飞行点：%s"):format(n.name or "?"),
        lines = { "走到飞行管理员身边（头上有飞鸟图标的人），右键跟他说一句话就开通了",
                  "开通以后，从别的飞行点能直接飞过来，回来交任务省很多路",
                  C_GRAY .. "点这一条，箭头指向他|r" },
        points = { makePoint(mapID, x, y, (n.name or "") .. " 飞行管理员") }, targetName = "飞行管理员", noAuto = true,
      }
    end
  end
end

local function hearthStep(list, questsHere)
  if not TR or playerLevel() < 5 or questsHere < 3 then return end
  local mapID = playerMap()
  if not mapID then return end
  local zone = TR.zoneOf(mapID)
  local inn
  for _, i in ipairs(D.inns or {}) do if i.map == zone then inn = i break end end
  if not inn then return end
  local h = TR.hearth()
  if not h.have or h.inn == inn then return end
  if h.bind and h.bind ~= "" and (h.bind:find(inn.name, 1, true) or inn.name:find(h.bind, 1, true)) then return end
  local pts = vendorPoints("inn") or { makePoint(zone, inn.x / 100, inn.y / 100, inn.name .. "旅店") }
  list[#list + 1] = {
    key = "hearth", color = C_GOLD, title = ("把炉石设在%s"):format(inn.name),
    lines = {
      ("这附近还有 %d 个任务要做或要交，炉石现在绑在%s"):format(questsHere, (h.bind and h.bind ~= "") and h.bind or "别的地方"),
      "找旅店老板（点这一条，箭头带你去），跟他说话，选“设为你的家”那一项",
      C_GRAY .. "炉石就是背包里那块石头：右键站着读 10 秒，就传送回绑定的旅店，1 小时能用一次。绑在这里，出去打完怪一下就能回来交任务|r",
    },
    points = pts, targetName = "旅店老板", noAuto = true,
  }
end

local function supplyCounts()
  local food, drink = 0, 0
  if not (C_Container and C_Container.GetContainerNumSlots and C_Item and C_Item.GetItemSpell) then return end
  for bag = 0, 4 do
    local n = try(C_Container.GetContainerNumSlots, bag) or 0
    for slot = 1, n do
      local info = try(C_Container.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and info.itemID then
        local spell = try(C_Item.GetItemSpell, info.itemID)
        if type(spell) == "string" then
          local cnt = info.stackCount or 1
          if spell:find("喝水", 1, true) or spell:find("Drink", 1, true) then drink = drink + cnt
          elseif spell:find("进食", 1, true) or spell:find("Food", 1, true) then food = food + cnt
          elseif spell:find("点心", 1, true) or spell:find("Refreshment", 1, true) then food = food + cnt; drink = drink + cnt end
        end
      end
    end
  end
  return food, drink
end

local function supplyStep(list)
  if playerLevel() < 6 then return end
  local food, drink = supplyCounts()
  if not food then return end
  local ok, ptype = pcall(UnitPowerType, "player")
  local usesMana = ok and ptype == 0
  local lowDrink = usesMana and drink < 5
  local lowFood = food < 5
  if not lowDrink and not lowFood then return end
  local what = (lowDrink and lowFood) and "吃的喝的都快没了" or lowDrink and "喝的快没了（回蓝用）" or "吃的快没了（回血用）"
  list[#list + 1] = {
    key = "supply", color = C_ORANGE, title = what,
    lines = {
      ("背包里吃的 %d 个、喝的 %d 个"):format(food, drink),
      "旅店老板和杂货商都卖。点这一条，箭头指向这张地图上最近的旅店老板",
      "买你能用的里面最好的（鼠标放上去看“需要等级”），一次买一组",
      C_GRAY .. "打完怪坐下吃喝，血和蓝回得比站着等快很多|r",
    },
    points = vendorPoints("inn"), targetName = "旅店老板", noAuto = true,
  }
end

local function zoneSuggestion(level)
  local parts = {}
  for _, z in ipairs(D.zones) do
    if level >= z.min and level <= z.max then parts[#parts + 1] = z.text end
  end
  if #parts > 0 then return table.concat(parts, "；") end
end

-- 一组刷怪点离你多远、在哪
local function whereText(points)
  if type(points) ~= "table" or #points == 0 then return C_GRAY .. "（数据库里没有位置）|r" end
  local mapID, px, py = playerMap()
  local best, bestD
  if mapID and px then
    local pwx, pwy = worldPos(mapID, px, py)
    for _, p in ipairs(points) do
      if p.mapID == mapID and p.wx and pwx then
        local d = math.sqrt((p.wx - pwx) ^ 2 + (p.wy - pwy) ^ 2)
        if not bestD or d < bestD then best, bestD = p, d end
      end
    end
  end
  if best then
    if bestD < 40 then return ("|cff40ff40就在附近|r（%.0f, %.0f）"):format(best.x * 100, best.y * 100) end
    return ("最近的在 %d 码外（%.0f, %.0f）"):format(math.floor(bestD), best.x * 100, best.y * 100)
  end
  local other = mapName(points[1].mapID)
  return other and ("在别的地图：" .. other) or C_GRAY .. "（这张地图上没有）|r"
end

-- 任务日志里的一条目标，对应数据库里哪一组刷怪点
local function objectivePoints(q, idx, logObj)
  if q.manualPoints then
    for name, pts in pairs(q.manualPoints) do
      if logObj.text:find(name, 1, true) then return pts end
    end
  end
  local data = q.data
  if not data or type(data.objectives) ~= "table" then return nil end
  for _, o in ipairs(data.objectives) do
    if o.name and logObj.text:find(o.name, 1, true) then return o.points end
  end
  if #data.objectives == #q.objectives and data.objectives[idx] then return data.objectives[idx].points end
end

local lastScan -- questSteps 最后一次读到的任务（要交的、要做的）
local function questSteps(list)
  local quests = readQuests()
  local level = playerLevel()
  local curMap = playerMap()
  local zone = (GetRealZoneText and GetRealZoneText()) or ""
  local curName = mapName(curMap) or ""

  local function here(q)
    return q.header ~= "" and (q.header == zone or q.header == curName)
  end
  local function hasPointsHere(points)
    if not points or not curMap then return false end
    for _, p in ipairs(points) do if p.mapID == curMap then return true end end
    return false
  end

  local turnins, active, gray = {}, {}, {}
  for _, q in ipairs(quests) do
    local data = questieQuest(q.id)
    q.data = data
    local noObjectives = (#q.objectives == 0)
    if q.failed then
      active[#active + 1] = q
    elseif q.complete or noObjectives then
      q.points = data and data.finisher
      q.near = here(q) or hasPointsHere(q.points)
      turnins[#turnins + 1] = q
    elseif q.level <= level - 7 then
      gray[#gray + 1] = q
    else
      -- 还没做完的目标在哪
      local points = {}
      if data then
        local sameCount = (#data.objectives == #q.objectives)
        for idx, o in ipairs(data.objectives) do
          local done, matched = false, false
          if o.name then
            for _, g in ipairs(q.objectives) do
              if g.text:find(o.name, 1, true) then
                matched = true
                if g.done then done = true end
                break
              end
            end
          end
          -- 名字对不上（比如数据库里是英文名）时，按顺序一一对应
          if not matched and sameCount and q.objectives[idx] and q.objectives[idx].done then done = true end
          if not done then
            for _, p in ipairs(o.points) do points[#points + 1] = p end
          end
        end
      end
      -- Questie 没有位置时，用 Data.lua 里手动补的坐标
      local manual = D.manualQuests and D.manualQuests[q.title]
      if manual and #points == 0 then
        local m = manual.mapID
        if manual.zone and curMap and mapName(curMap) == manual.zone then m = curMap end
        q.notes = {}
        for _, mp in ipairs(manual.points) do
          local done = false
          for _, g in ipairs(q.objectives) do
            if g.done and g.text:find(mp.name, 1, true) then done = true break end
          end
          q.manualPoints = q.manualPoints or {}
          q.manualPoints[mp.name] = { makePoint(m, mp.x / 100, mp.y / 100, mp.name) }
          if not done then
            points[#points + 1] = makePoint(m, mp.x / 100, mp.y / 100, mp.name)
            if mp.note then q.notes[#q.notes + 1] = ("%s（%.0f, %.0f）：%s"):format(mp.name, mp.x, mp.y, mp.note) end
          end
        end
      end
      q.points = points
      q.near = here(q) or hasPointsHere(points)
      q.hard = (q.level >= level + 3)
      active[#active + 1] = q
    end
  end

  -- 不在这张地图交的：一趟能交好几个的地方先去，同样多就先去近的（按路上要花的分钟数）
  local perZone = {}
  for _, q in ipairs(turnins) do
    local p = q.points and q.points[1]
    q.zone = p and (TR and TR.zoneOf(p.mapID) or p.mapID) or 0
    perZone[q.zone] = (perZone[q.zone] or 0) + 1
  end
  for _, q in ipairs(turnins) do
    q.many = perZone[q.zone] or 1
    q.mins = 0
    if not q.near and q.points and #q.points > 0 then
      local r = routeFor("turnin" .. q.id, q.points)
      q.mins = (r and not r.failed and r.secs) and math.floor(r.secs / 60) or 999
    end
  end
  table.sort(turnins, function(a, b)
    if a.near ~= b.near then return a.near end
    if a.many ~= b.many then return a.many > b.many end
    if a.mins ~= b.mins then return a.mins < b.mins end
    return a.level < b.level
  end)
  table.sort(active, function(a, b)
    local ra = (a.hard and 2 or 0) + (a.group and 1 or 0)
    local rb = (b.hard and 2 or 0) + (b.group and 1 or 0)
    if ra ~= rb then return ra < rb end
    if a.near ~= b.near then return a.near end
    return a.level < b.level
  end)
  lastScan = { turnins = turnins, active = active, at = GetTime() } -- 给“路线”用

  for i = 1, math.min(#turnins, 10) do
    local q = turnins[i]
    local lines = {}
    local name = q.data and q.data.finisherName
    local where = q.points and q.points[1] and mapName(q.points[1].mapID)
    if name then
      lines[#lines + 1] = ("交给 %s%s"):format(name, where and ("（" .. where .. "）") or "")
    else
      lines[#lines + 1] = "看地图（M）上的黄色问号"
    end
    addRoute(lines, "turnin" .. q.id, q.points, trackedKey == "turnin" .. q.id)
    list[#list + 1] = {
      key = "turnin" .. q.id, color = C_GREEN, title = ("交任务：《%s》"):format(q.title),
      lines = lines, points = q.points, targetName = name, questID = q.id,
    }
  end
  if #turnins > 10 then
    list[#list + 1] = { key = "turnin_more", color = C_GREEN,
      title = ("还有 %d 个任务可以交"):format(#turnins - 10), lines = { "看地图（M）上的黄色问号" } }
  end

  trainerStep(list)

  local questsHere = 0
  for _, q in ipairs(turnins) do if q.near then questsHere = questsHere + 1 end end
  for _, q in ipairs(active) do if q.near and not q.group and not q.hard then questsHere = questsHere + 1 end end
  flightSteps(list)
  hearthStep(list, questsHere)
  supplyStep(list)

  local shown = 0
  for _, q in ipairs(active) do
    if shown >= 15 then break end
    shown = shown + 1
    local lines = {}
    if q.failed then lines[#lines + 1] = C_RED .. "任务失败了：在任务日志（L）里放弃，再重新接|r" end
    local cnt = 0
    for idx, o in ipairs(q.objectives) do
      if not o.done and cnt < 4 then
        local pts = objectivePoints(q, idx, o)
        local where = (pts or ((q.data or q.manualPoints) and #q.objectives > 1)) and whereText(pts) or nil
        lines[#lines + 1] = "· " .. o.text .. (where and ("  " .. where) or "")
        cnt = cnt + 1
      end
    end
    if q.group then
      lines[#lines + 1] = C_ORANGE .. "精英/组队任务，一个人打不过，找人一起|r"
    elseif q.hard then
      lines[#lines + 1] = C_ORANGE .. ("比你高 %d 级，先放着，升几级再来|r"):format(q.level - level)
    end
    if q.notes then
      for _, n in ipairs(q.notes) do lines[#lines + 1] = C_GRAY .. n .. "|r" end
    end
    if #q.points == 0 then lines[#lines + 1] = C_GRAY .. "位置看地图（M）上的 Questie 图标|r" end
    if not q.group and not q.hard then addRoute(lines, "quest" .. q.id, q.points, trackedKey == "quest" .. q.id) end
    if q.item then
      lines[#lines + 1] = C_GOLD .. ("要用任务物品【%s】：点“下一步”窗口左边的那个按钮|r"):format(q.item.name or "?")
    end
    list[#list + 1] = {
      key = "quest" .. q.id,
      color = (q.group or q.hard) and C_GRAY or C_WHITE,
      title = ("做任务：《%s》[%d]"):format(q.title, q.level),
      lines = lines, points = (#q.points > 0) and q.points or nil, questID = q.id, item = q.item,
    }
  end
  if #active > shown then
    list[#list + 1] = { key = "quest_more", color = C_GRAY,
      title = ("还有 %d 个任务在做"):format(#active - shown), lines = { "按 L 看任务日志" } }
  end

  local doable = 0
  for _, q in ipairs(active) do if not q.group and not q.hard then doable = doable + 1 end end
  if doable + #turnins < 3 then
    local lines = { "按 M 看地图，找黄色感叹号（!）接任务" }
    local z = zoneSuggestion(level)
    if z then lines[#lines + 1] = ("%d 级适合去：%s"):format(level, z) end
    list[#list + 1] = { key = "accept", color = C_GOLD, title = "接新任务（手上任务不多了）", lines = lines }
  end

  if #gray > 0 then
    local names = {}
    for i = 1, math.min(#gray, 4) do names[#names + 1] = "《" .. gray[i].title .. "》" end
    list[#list + 1] = {
      key = "gray", color = C_GRAY, title = ("%d 个低级任务可以放弃"):format(#gray),
      lines = { table.concat(names, ""), "经验很少。嫌占位置：按 L 打开日志 → 选中 → 放弃任务" },
    }
  end
end

local function deathStep(list)
  if not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return end
  if UnitIsGhost and UnitIsGhost("player") then
    local points
    local mapID = playerMap()
    if mapID and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition then
      local pos = try(C_DeathInfo.GetCorpseMapPosition, mapID)
      if pos then
        local x, y = pos.x, pos.y
        if pos.GetXY then x, y = pos:GetXY() end
        if type(x) == "number" and type(y) == "number" and (x > 0 or y > 0) then
          points = { makePoint(mapID, x, y, "你的尸体") }
        end
      end
    end
    -- 死在地下副本里（比如死亡矿井）：地图上的尸体在山后面，要先从入口进去
    local hs = points and hiddenSpot(points[1].mapID, points[1].x, points[1].y)
    local under = (hs and hs.via) and ("|cffff9a2e尸体在地下的%s里，翻山过去进不去：|r先到 %.0f, %.0f（%s），%s"):format(
      hs.name or "副本", hs.via.x, hs.via.y, hs.viaText or "", hs.afterText or "") or nil
    list[#list + 1] = {
      key = "death", color = C_RED, title = "你死了：跑回尸体复活",
      lines = {
        under or "跟着箭头跑回尸体，走近后点“复活”",
        C_GRAY .. "不想跑：跟墓地的灵魂医者对话也能复活，但装备多掉耐久，还会虚弱几分钟|r",
      },
      points = points, targetName = "你的尸体",
    }
  else
    list[#list + 1] = {
      key = "death", color = C_RED, title = "你死了：点“释放灵魂”",
      lines = { "点屏幕上方的“释放灵魂”，会变成鬼魂出现在墓地", "然后跑回尸体复活" },
    }
  end
end

---------------------------------------------------------------------------
-- 地图上 Alt+点击 Questie 图标：箭头带你去那里
---------------------------------------------------------------------------
local goTarget  -- { label, points, why, arrivedAt }
local lastHovered -- 地图上最后一个鼠标放上去的 Questie 图标

local function distanceTo(p)
  local mapID, x, y = playerMap()
  if not (mapID and x and p and p.mapID == mapID) then return nil end
  local pwx, pwy = worldPos(mapID, x, y)
  if pwx and p.wx then return math.sqrt((p.wx - pwx) ^ 2 + (p.wy - pwy) ^ 2) end
end

local function setGoTarget(label, points, why)
  if not points or #points == 0 then return end
  local hs = hiddenSpot(points[1].mapID, points[1].x, points[1].y)
  if hs and hs.note and not hs.via then
    why = "|cffff9a2e" .. hs.note .. "|r" .. (why and ("\n" .. why) or "")
  elseif hs then
    why = ("|cffff9a2e在地下，地面走不进去。|r先到 %.0f, %.0f（%s），%s。%s%s"):format(hs.via.x, hs.via.y, hs.viaText,
      hs.afterText, hs.dungeon and ("\n|cffff9a2e" .. hs.dungeon .. "|r") or "", why and ("\n" .. why) or "")
  end
  lastHovered = nil
  goTarget = { label = label, points = points, why = why }
  trackedKey = "goto"
  if db and db.hidden then db.hidden = nil; SG:Show() end
  dirty = true
  print(("|cff40ff40下一步|r 箭头已指向：%s。按 M 关掉地图，跟着左上角的箭头走"):format(label))
end

local function questFinisher(questID)
  local data = questieQuest(questID)
  if data and data.finisherName and #data.finisher > 0 then return data.finisherName, data.finisher end
end

-- 点了某个图标之后决定去哪
local function onIconClick(icon)
  local d = icon.data
  if type(d) ~= "table" or not icon.UiMapID or not icon.x then return end
  local here = makePoint(icon.UiMapID, icon.x / 100, icon.y / 100, d.Name or "目的地")
  local qid = d.Id
  -- 这个任务是怎么接的：找人 / 点东西 / 打怪掉的物品
  local starts
  if qid and QuestieLoader then
    pcall(function()
      local q = QuestieLoader:ImportModule("QuestieDB").GetQuest(qid)
      starts = q and q.Starts
    end)
  end
  if db then
    local function ids(t) return type(t) == "table" and table.concat(t, ",") or "" end
    db.lastIconClick = { name = d.Name, type = d.Type, quest = qid,
      startNPC = starts and ids(starts.NPC), startObj = starts and ids(starts.GameObject), startItem = starts and ids(starts.Item) }
  end
  local itemStart = type(starts) == "table" and type(starts.Item) == "table" and starts.Item[1]
    and not (type(starts.NPC) == "table" and starts.NPC[1])
    and not (type(starts.GameObject) == "table" and starts.GameObject[1])
  if d.Type == "available" and qid and itemStart then
    local fName = questFinisher(qid)
    setGoTarget(d.Name or "目的地", { here },
      ("这个任务不是找人接的：要打这里的「%s」，它会掉一件任务物品。右键点那件物品接任务%s"):format(
        d.Name or "怪", fName and ("，然后交给 " .. fName) or ""))
    return
  end
  if d.Type == "available" and qid then
    local giverName = d.Name or "接任务的人"
    local dist = distanceTo(here)
    local fName, fPoints = questFinisher(qid)
    -- 已经站在接任务的地方了，就直接带你去交任务的人
    if dist and dist < 40 and fPoints then
      setGoTarget(fName, fPoints, "交任务的人。先在这里接任务，再跟着箭头去找他")
    else
      setGoTarget(giverName, { here },
        fName and ("先到这里接任务；接了以后“下一步”会自动指向交任务的人：" .. fName) or "到这里接任务")
    end
  elseif d.Type == "complete" then
    setGoTarget(d.Name or "交任务的人", { here }, "到这里交任务")
  else
    setGoTarget(d.Name or "目的地", { here }, nil)
  end
end
_G.StepGuide_IconClick = onIconClick

-- 飞行点清单：已经开了哪些，还没开的哪些值得去开（点一条，箭头带你去）
local function flightListSteps(list)
  if not TR then return end
  local mapID, px, py = playerMap()
  local level = playerLevel()
  local cont, pwx, pwy
  if mapID and px then cont, pwx, pwy = TR.world(mapID, px, py) end
  -- 在地铁里（或读不到位置）：按进来之前那张地图所在的大陆算
  local onCont = false
  for _, n in ipairs(TR.flights()) do if n.cont == cont then onCont = true break end end
  if not onCont and db.lastZone then
    cont, pwx, pwy = TR.world(db.lastZone, 0.5, 0.5)
  end
  local known, todo = {}, {}
  for _, n in ipairs(TR.flights()) do
    if n.known then
      known[#known + 1] = n.name
    elseif n.cont == cont then
      local lv = D.zoneLevels and D.zoneLevels[n.map]
      if not lv or lv[1] <= level + 4 then
        local d = pwx and math.sqrt((n.wx - pwx) ^ 2 + (n.wy - pwy) ^ 2) or 0
        todo[#todo + 1] = { n = n, d = d, lv = lv }
      end
    end
  end
  table.sort(todo, function(a, b) return a.d < b.d end)
  list[#list + 1] = {
    key = "flyhead", color = C_GOLD, title = ("飞行点：开了 %d 个"):format(#known),
    lines = {
      #known > 0 and ("已开：" .. table.concat(known, "、")) or "一个都还没开（或者插件还不知道：去飞行管理员那里右键打开一次飞行地图，插件就记下来了）",
      "飞行点只能飞到你去过、并且跟那里的飞行管理员说过话的地方",
      C_GRAY .. "下面是还没开、你这个等级去得了的，点一条，箭头带你过去（会说走路、坐地铁还是坐船）。再点上面的“飞行”收起|r",
    },
  }
  for i = 1, math.min(#todo, 8) do
    local t = todo[i]
    local n = t.n
    local x, y = TR.toMap(n.cont, n.wx, n.wy, n.map)
    if x then
      local pt = makePoint(n.map, x, y, (n.name or "") .. " 飞行管理员")
      list[#list + 1] = {
        key = "flyto" .. tostring(n.id), color = C_WHITE,
        title = ("去开：%s"):format(n.name or "?"),
        lines = {
          ("%s%s，离你直线 %d 码"):format(mapName(n.map) or "", t.lv and ("（%d-%d 级）"):format(t.lv[1], t.lv[2]) or "", math.floor(t.d)),
          C_GRAY .. "点这一条：箭头带你去。到了右键跟飞行管理员说句话就开通|r",
        },
        onClick = function()
          showFlights = false
          setGoTarget(pt.label, { pt }, ("去开飞行点：%s。到了右键跟飞行管理员（头上有飞鸟图标）说句话"):format(n.name or ""))
        end,
      }
    end
  end
  if #todo == 0 then
    list[#list + 1] = { key = "flynone", color = C_GRAY, title = "这块大陆上你能去的飞行点都开了", lines = {} }
  end
end

local function goStep(list)
  if not goTarget and lastHovered then
    if GetTime() - lastHovered.at > 180 then lastHovered = nil; return end
    local h = lastHovered
    local what = (h.data.Type == "available") and "接任务的地方" or (h.data.Type == "complete") and "交任务" or "那里"
    local qname
    if h.data.Id and C_QuestLog and C_QuestLog.GetTitleForQuestID then
      qname = try(C_QuestLog.GetTitleForQuestID, h.data.Id)
    end
    list[#list + 1] = {
      key = "hover", color = C_GOLD,
      title = ("地图上刚看的：%s%s"):format(h.data.Name or "这个地方", qname and ("《" .. qname .. "》") or ""),
      lines = { ("点这一条，箭头带你去%s"):format(what), C_GRAY .. "3 分钟内不点会自动消失|r" },
      onClick = function() lastHovered = nil; onIconClick(h) end,
    }
    return
  end
  if not goTarget then return end
  local best
  for _, p in ipairs(goTarget.points) do
    local d = distanceTo(p)
    if d and (not best or d < best) then best = d end
  end
  if best and best < 12 then
    goTarget.arrivedAt = goTarget.arrivedAt or GetTime()
    if GetTime() - goTarget.arrivedAt > 8 then goTarget = nil; trackedKey = nil; return end
  end
  local lines = {}
  if goTarget.why then lines[#lines + 1] = goTarget.why end
  addRoute(lines, "goto", goTarget.points, true)
  lines[#lines + 1] = C_GRAY .. (goTarget.arrivedAt and "到了！这一条几秒后自动消失" or "到了会自动消失；输入 /step clear 取消") .. "|r"
  list[#list + 1] = { key = "goto", color = C_GOLD, title = "前往：" .. goTarget.label, lines = lines,
                      points = goTarget.points, targetName = goTarget.label }
end

---------------------------------------------------------------------------
-- 路线：这张地图上要交的（?）、能接的（!）、要做的（…），排一条最省路的顺序
---------------------------------------------------------------------------
local showPlan = false
local planThen           -- 这张地图做完以后再去的地方（从“先别走”那一条点进来时记下）：{ title, points, targetName }
local planDone = {}      -- [站的 key] = true：走到过 / 做完了
local planOrder          -- 排好的顺序（站的 key 列表）；站没变就不重排，免得走着走着顺序乱跳
local planKeySet = ""

local function wdist(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end

-- 任务等级对你来说是什么颜色（跟游戏里任务名字的颜色一样）
local function questColor(lv, level)
  if not lv then return "yellow" end
  local d = lv - level
  if d >= 5 then return "red" elseif d >= 3 then return "orange" elseif d >= -2 then return "yellow" end
  local range = (UnitQuestTrivialLevelRange and try(UnitQuestTrivialLevelRange, "player"))
    or (GetQuestGreenRange and try(GetQuestGreenRange)) or 5
  if -d <= (tonumber(range) or 5) then return "green" end
  return "gray"
end
local COLOR_WORD = { red = "红色，高很多", orange = "橙色，比你高", yellow = "黄色，正合适", green = "绿色，偏简单", gray = "灰色" }

-- Questie 地图上的“!”：这张地图上能接的任务（灰色的不要）
--   ok = 适合你现在接（黄色、绿色，不是精英）；不 ok 的（橙色、红色、精英）路线里不排，只提一句
local function availableHere(zone)
  local out = {}
  if not (QuestieLoader and TR) then return out end
  local ok, QM = pcall(function() return QuestieLoader:ImportModule("QuestieMap") end)
  if not ok or not QM or type(QM.questIdFrames) ~= "table" then return out end
  local okDB, QDB = pcall(function() return QuestieLoader:ImportModule("QuestieDB") end)
  if not okDB then QDB = nil end
  local level = playerLevel()
  local seen = {}
  for qid, frames in pairs(QM.questIdFrames) do
    for name in pairs(frames) do
      local f = _G[name]
      local d = f and f.data
      if not seen[qid] and d and d.Type == "available" and not f.miniMapIcon and f.UiMapID and f.x and f.y
        and TR.zoneOf(f.UiMapID) == zone then
        local qd = d.QuestData
        local lv = qd and tonumber(qd.level)
        local color = questColor(lv, level)
        if color ~= "gray" then
          seen[qid] = true
          local group = false
          if QDB then
            for _, fn in ipairs({ "IsGroupQuest", "IsDungeonQuest", "IsRaidQuest" }) do
              if type(QDB[fn]) == "function" and try(QDB[fn], qid) then group = true end
            end
          end
          -- 这个任务在哪儿做、交给谁：在这张地图上就能做完，还是要带去别的地方交（送信任务）
          local hs = hiddenSpot(f.UiMapID, f.x / 100, f.y / 100)
          if hs and hs.dungeon then group = true end
          local data = questieQuest(qid)
          local finZone, objHere, objAny = nil, false, false
          if data then
            local fp = data.finisher and data.finisher[1]
            finZone = fp and TR.zoneOf(fp.mapID)
            for _, o in ipairs(data.objectives or {}) do
              for _, p in ipairs(o.points or {}) do
                objAny = true
                if TR.zoneOf(p.mapID) == zone then objHere = true break end
              end
              if objHere then break end
            end
          end
          out[#out + 1] = { qid = qid, title = (qd and qd.name) or ("任务 " .. qid), level = lv, who = d.Name,
                            reqLevel = qd and tonumber(qd.requiredLevel), color = color, group = group,
                            dungeon = hs and hs.dungeon,
                            ok = (color == "yellow" or color == "green") and not group,
                            finZone = finZone, objHere = objHere, objAny = objAny,
                            mapID = f.UiMapID, x = f.x / 100, y = f.y / 100 }
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.qid < b.qid end) -- 顺序固定，免得每次刷新乱跳
  return out
end

-- 游戏自己在地图上画的“…”（任务进行中）位置
local function poiHere(mapID)
  local out = {}
  if not (C_QuestLog and C_QuestLog.GetQuestsOnMap) then return out end
  for _, p in ipairs(try(C_QuestLog.GetQuestsOnMap, mapID) or {}) do
    if p.questID and p.x and p.y then out[p.questID] = { x = p.x, y = p.y } end
  end
  return out
end

local function nearestIn(points, zone, from)
  local best, bd
  for _, p in ipairs(points or {}) do
    if p.mapID and TR.zoneOf(p.mapID) == zone and p.wx then
      local d = from and math.sqrt((p.wx - from.wx) ^ 2 + (p.wy - from.wy) ^ 2) or 0
      if not bd or d < bd then best, bd = p, d end
    end
  end
  return best
end

-- 排顺序：从你现在的位置出发，最近的先去，再用 2-opt 把绕远的地方拉直。
-- finish：做完以后要回去的地方（交任务的人）。给了的话，路线会绕成一圈、最后停在它附近，不会做完了再大老远跑回去
local function orderStops(start, stops, finish)
  local left, path, cur = {}, {}, start
  for i, s in ipairs(stops) do left[i] = s end
  while #left > 0 do
    local bi, bd = 1, math.huge
    for i, s in ipairs(left) do
      local d = wdist(cur, s)
      if d < bd then bi, bd = i, d end
    end
    cur = table.remove(left, bi)
    path[#path + 1] = cur
  end
  local function seg(a, b) return wdist(a, b) end
  local improved, guard = true, 0
  while improved and guard < 50 do
    improved, guard = false, guard + 1
    for i = 1, #path - 1 do
      for j = i + 1, #path do
        local a = (i == 1) and start or path[i - 1]
        local b, c = path[i], path[j]
        local d = path[j + 1] or finish
        local before = seg(a, b) + (d and seg(c, d) or 0)
        local after = seg(a, c) + (d and seg(b, d) or 0)
        if after + 1 < before then
          local x, y = i, j
          while x < y do path[x], path[y] = path[y], path[x]; x, y = x + 1, y - 1 end
          improved = true
        end
      end
    end
  end
  return path
end

-- 一条顺序走完要多少码（从 start 出发，最后到 finish）
local function routeYards(start, list, finish)
  local total, cur = 0, start
  for _, s in ipairs(list) do total = total + wdist(cur, s); cur = s end
  if finish then total = total + wdist(cur, finish) end
  return total
end
-- 身边（250 码内）能接任务的人先去：接了新任务，后面打怪的时候顺手一起做；其余的再排一圈
local function planFrom(me, todo, goal)
  local first, rest = {}, {}
  for _, st in ipairs(todo) do
    local pick = false
    if st.kind == "npc" then
      for _, it in ipairs(st.items) do if it.kind == "pickup" then pick = true break end end
    end
    if pick and wdist(st, me) <= 250 then first[#first + 1] = st else rest[#rest + 1] = st end
  end
  local out = orderStops(me, first)
  for _, st in ipairs(orderStops(out[#out] or me, rest, goal)) do out[#out + 1] = st end
  return out
end
local planCheckedAt = 0   -- 上次按你的位置重新算顺序的时间
local planChangedAt       -- 上次真的换了顺序的时间（窗口里提示一下）

-- 算这张地图的路线。返回 { stops = 排好的站, hard = 先别做的任务, zone = }
local function buildPlan()
  if not (TR and lastScan) then return nil end
  local mapID, px, py = playerMap()
  if not (mapID and px) then return nil end
  local zone = TR.zoneOf(mapID)
  local pwx, pwy = worldPos(mapID, px, py)
  if not pwx then return nil end
  local me = { wx = pwx, wy = pwy }
  local npcStops, doStops, hard, finish = {}, {}, {}, {}

  -- 同一个地方（25 码内）的人合成一站
  local function npcStop(kind, q, title, who, p)
    for _, st in ipairs(npcStops) do
      if math.abs(st.wx - p.wx) + math.abs(st.wy - p.wy) < 25 then
        st.items[#st.items + 1] = { kind = kind, qid = q, title = title }
        st.key = st.key .. kind .. q
        return
      end
    end
    npcStops[#npcStops + 1] = { kind = "npc", who = who, mapID = p.mapID, x = p.x, y = p.y, wx = p.wx, wy = p.wy,
                                items = { { kind = kind, qid = q, title = title } }, key = "n" .. kind .. q }
  end

  for _, q in ipairs(lastScan.turnins or {}) do
    local p = nearestIn(q.points, zone, me)
    if p then npcStop("turnin", q.id, q.title, q.data and q.data.finisherName, p) end
  end
  local offers, later = availableHere(zone), {}
  for _, a in ipairs(offers) do
    local wx, wy = worldPos(a.mapID, a.x, a.y)
    if wx and a.ok then
      npcStop("pickup", a.qid, a.title, a.who, { mapID = a.mapID, x = a.x, y = a.y, wx = wx, wy = wy })
    elseif wx then
      later[#later + 1] = a
    end
  end
  local poi = poiHere(zone)
  for _, q in ipairs(lastScan.active or {}) do
    local inZone = nearestIn(q.points, zone, me)
    local pp = poi[q.id]
    if inZone or pp then
      if q.group or q.hard then
        hard[#hard + 1] = q
      else
        local p = inZone
        if pp then
          local wx, wy = worldPos(zone, pp.x, pp.y)
          if wx then p = { mapID = zone, x = pp.x, y = pp.y, wx = wx, wy = wy } end
        end
        doStops[#doStops + 1] = { kind = "do", qid = q.id, title = q.title, mapID = p.mapID, x = p.x, y = p.y,
                                  wx = p.wx, wy = p.wy, key = "d" .. q.id, points = inZone and q.points or nil }
        -- 做完以后回去交给谁
        local fp = q.data and nearestIn(q.data.finisher, zone, p)
        if fp then finish[#finish + 1] = { qid = q.id, title = q.title, who = q.data.finisherName, p = fp } end
      end
    end
  end

  -- 最后一站：回去交（打完怪的任务交给谁）。同一个人合成一站
  local backs = {}
  for _, f in ipairs(finish) do
    local merged = false
    for _, b in ipairs(backs) do
      if math.abs(b.wx - f.p.wx) + math.abs(b.wy - f.p.wy) < 25 then
        b.items[#b.items + 1] = { kind = "turnin", qid = f.qid, title = f.title }
        merged = true
        break
      end
    end
    if not merged then
      backs[#backs + 1] = { kind = "back", who = f.who, mapID = f.p.mapID, x = f.p.x, y = f.p.y, wx = f.p.wx, wy = f.p.wy,
                            items = { { kind = "turnin", qid = f.qid, title = f.title } }, key = "b" .. f.qid }
    end
  end
  -- 只交任务、不接任务的人，正好站在最后要回去的地方：放到最后一起交，不用中途专门跑回镇上一趟
  for i = #npcStops, 1, -1 do
    local st = npcStops[i]
    local onlyTurnin = true
    for _, it in ipairs(st.items) do if it.kind ~= "turnin" then onlyTurnin = false break end end
    if onlyTurnin and not planDone[st.key] then
      for _, b in ipairs(backs) do
        if wdist(st, b) < 40 then
          for _, it in ipairs(st.items) do b.items[#b.items + 1] = it end
          table.remove(npcStops, i)
          break
        end
      end
    end
  end
  -- 路线的终点：要交东西最多的那个人那里（一般就是镇上）
  local goal
  for _, b in ipairs(backs) do if not goal or #b.items > #goal.items then goal = b end end

  local all = {}
  for _, st in ipairs(npcStops) do all[#all + 1] = st end
  for _, st in ipairs(doStops) do all[#all + 1] = st end
  if #all == 0 and #hard == 0 and #backs == 0 then
    return { stops = {}, backs = {}, far = {}, hard = hard, zone = zone, me = me, offers = offers, later = later }
  end

  -- 离这一圈很远的站（跟别的站、终点都隔 600 码以上，你也不在它旁边）：先不排进这一圈，放到最后单独跑一趟
  local far, near = {}, {}
  for _, st in ipairs(all) do
    local alone = not planDone[st.key] and wdist(st, me) > 300
    if alone then
      if goal and wdist(st, goal) <= 600 then alone = false end
      for _, o in ipairs(all) do
        if o ~= st and not planDone[o.key] and wdist(st, o) <= 600 then alone = false break end
      end
    end
    if alone then far[#far + 1] = st else near[#near + 1] = st end
  end
  -- 只在“这一圈里还有至少 2 个要打怪的任务、离得远的只是少数（不超过三分之一）”时才这样分；
  -- 要是这一圈只剩镇上跑腿，离得远的就是正事，照常排
  local mainDo, undone = 0, 0
  for _, st in ipairs(near) do if not planDone[st.key] and st.kind == "do" then mainDo = mainDo + 1 end end
  for _, st in ipairs(all) do if not planDone[st.key] then undone = undone + 1 end end
  if #far > 0 and mainDo >= 2 and #far * 3 <= undone then all = near else far = {} end

  -- 顺序：站变了（接了新任务、做完一个）就从你现在的位置重排；
  -- 站没变时，每隔几秒按你现在的位置再算一次，新顺序明显更近（少走 80 码以上、或者一成以上）才换，免得来回乱跳
  local keys = {}
  for _, st in ipairs(all) do keys[#keys + 1] = st.key end
  table.sort(keys)
  local keySet = table.concat(keys, ",")
  local byKey = {}
  for _, st in ipairs(all) do byKey[st.key] = st end
  local todo = {}
  for _, st in ipairs(all) do if not planDone[st.key] then todo[#todo + 1] = st end end
  local now = GetTime()
  local order
  if planOrder and keySet == planKeySet then
    order = {}
    for _, k in ipairs(planOrder) do if byKey[k] and not planDone[k] then order[#order + 1] = byKey[k] end end
    if now - planCheckedAt >= 3 and #order > 1 then
      planCheckedAt = now
      local fresh = planFrom(me, todo, goal)
      local old, new = routeYards(me, order, goal), routeYards(me, fresh, goal)
      if new < old - math.max(80, old * 0.1) then
        order = fresh
        if fresh[1] ~= byKey[planOrder[1]] then planChangedAt = now end
      end
    end
  else
    order = planFrom(me, todo, goal)
    if planOrder then planChangedAt = now end
    planCheckedAt = now
  end
  planKeySet = keySet
  planOrder = {}
  for _, st in ipairs(order) do planOrder[#planOrder + 1] = st.key end
  local ordered = {}
  for _, st in ipairs(all) do if planDone[st.key] then ordered[#ordered + 1] = st end end
  for _, st in ipairs(order) do ordered[#ordered + 1] = st end

  -- 好几个人要回去交：从最后一站出发，近的先交
  if #backs > 1 then
    local from = order[#order] or me
    backs = orderStops(from, backs)
  end
  if #far > 1 then far = orderStops(backs[#backs] or order[#order] or me, far) end
  return { stops = ordered, backs = backs, far = far, hard = hard, zone = zone, me = me, offers = offers, later = later }
end

-- 每一站做完了没有：NPC 站走到 20 码内算到过；打怪站看任务做完没
local function stopDone(st, me)
  if planDone[st.key] then return true end
  if st.kind == "do" then
    for _, q in ipairs(lastScan and lastScan.turnins or {}) do if q.id == st.qid then planDone[st.key] = true return true end end
    local still = false
    for _, q in ipairs(lastScan and lastScan.active or {}) do if q.id == st.qid then still = true break end end
    if not still then planDone[st.key] = true return true end
    return false
  end
  if me and wdist(st, me) < 20 then planDone[st.key] = true return true end
  return false
end

local function planSteps(list)
  local plan = buildPlan()
  if not plan then
    list[#list + 1] = { key = "planhead", color = C_GOLD, title = "路线：读不到你的位置或任务，等一下再点“路线”", lines = {} }
    return
  end
  local zoneName = mapName(plan.zone) or "这张地图"
  local stops, n, totalYd, prev = {}, 0, 0, plan.me
  for _, st in ipairs(plan.stops) do
    if not stopDone(st, plan.me) then
      stops[#stops + 1] = st
      totalYd = totalYd + wdist(prev, st)
      prev = st
    end
  end
  local back = plan.backs or {}
  for _, b in ipairs(back) do totalYd = totalYd + wdist(prev, b); prev = b end
  local nDo = 0
  for _, st in ipairs(stops) do if st.kind == "do" then nDo = nDo + 1 end end
  local mins = math.floor(totalYd * 1.3 / 7 / 60 + nDo * 4 + 0.5)
  -- 一行写出整圈的顺序：“打法”开着、下面只显示两条时，也能一眼看到每一站去干什么
  local function shortItems(items)
    local t, p = {}, {}
    for _, it in ipairs(items or {}) do
      if it.kind == "turnin" then t[#t + 1] = "《" .. it.title .. "》" else p[#p + 1] = "《" .. it.title .. "》" end
    end
    local out = {}
    if #t > 0 then out[#out + 1] = "交" .. table.concat(t, "") end
    if #p > 0 then out[#out + 1] = "接" .. table.concat(p, "") end
    return table.concat(out, "、")
  end
  local seq, nSeq = {}, 0
  for _, st in ipairs(stops) do
    nSeq = nSeq + 1
    if nSeq <= 5 then
      seq[#seq + 1] = (st.kind == "do") and ("%d. 做《%s》"):format(nSeq, st.title)
        or ("%d. 找 %s %s"):format(nSeq, st.who or "任务 NPC", shortItems(st.items))
    end
  end
  for _, b in ipairs(back) do
    nSeq = nSeq + 1
    if nSeq <= 5 then seq[#seq + 1] = ("%d. 最后找 %s %s"):format(nSeq, b.who or "交任务的人", shortItems(b.items)) end
  end
  if nSeq > 5 then seq[#seq + 1] = ("……还有 %d 站"):format(nSeq - 5) end
  list[#list + 1] = {
    key = "planhead", color = C_GOLD,
    title = ("路线（%s）：%d 站，大约 %d 分钟"):format(zoneName, #stops + #back, mins),
    lines = {
      C_WHITE .. "这一圈：" .. table.concat(seq, " → ") .. "|r",
      (nDo == 0 and #back == 0) and "按顺序一个个找，箭头指着第一站，找完自动换下一站"
        or "按顺序走：从你现在的位置出发绕一圈，最后回去交。箭头指着第一站，做完自动换下一站",
      (planChangedAt and GetTime() - planChangedAt < 20) and (C_GREEN .. "刚按你现在的位置重新排了顺序|r")
        or (C_GRAY .. "你走到别处、做完一站，都会按你现在的位置重新排（明显更近才换，不会乱跳）|r"),
      C_GRAY .. "点任何一站，箭头改指那里 · 再点上面的“路线”收起|r",
    },
  }
  local function itemsText(items)
    local t, p = {}, {}
    for _, it in ipairs(items) do
      if it.kind == "turnin" then t[#t + 1] = "《" .. it.title .. "》" else p[#p + 1] = "《" .. it.title .. "》" end
    end
    local out = {}
    if #t > 0 then out[#out + 1] = "交 " .. table.concat(t, "") end
    if #p > 0 then out[#out + 1] = "接 " .. table.concat(p, "") end
    return table.concat(out, "，")
  end
  prev = plan.me
  for i, st in ipairs(stops) do
    local d = math.floor(wdist(prev, st))
    local dir = TR.dirWord(st.wx - prev.wx, st.wy - prev.wy)
    local title, lines
    if st.kind == "do" then
      title = ("第 %d 站：做《%s》"):format(i, st.title)
      lines = { ("往%s %d 码，到地图上那个“…”附近打怪、找东西"):format(dir, d), C_GRAY .. "这个任务做完就自动换下一站|r" }
    else
      title = ("第 %d 站：找 %s，%s"):format(i, st.who or "任务 NPC", shortItems(st.items))
      lines = { ("往%s %d 码（%.0f, %.0f）%s"):format(dir, d, st.x * 100, st.y * 100,
                                                    hiddenNote(st.mapID, st.x, st.y) or "") }
    end
    list[#list + 1] = { key = "plan" .. st.key, color = (i == 1) and C_GREEN or C_WHITE, title = title, lines = lines,
                        points = { makePoint(st.mapID, st.x, st.y, st.who or st.title) }, targetName = st.who or st.title }
    prev = st
  end
  for _, b in ipairs(back) do
    local d = math.floor(wdist(prev, b))
    list[#list + 1] = { key = "plan" .. b.key, color = C_WHITE, title = ("最后：回去找 %s，%s"):format(b.who or "交任务的人", shortItems(b.items)),
                        lines = { ("往%s %d 码（%.0f, %.0f）"):format(TR.dirWord(b.wx - prev.wx, b.wy - prev.wy), d, b.x * 100, b.y * 100) },
                        points = { makePoint(b.mapID, b.x, b.y, b.who) }, targetName = b.who }
    prev = b
  end
  for _, st in ipairs(plan.far or {}) do
    if not stopDone(st, plan.me) then
      local d = math.floor(wdist(prev, st))
      local what = st.kind == "do" and ("做《%s》"):format(st.title) or ("找 %s"):format(st.who or "任务 NPC")
      list[#list + 1] = {
        key = "plan" .. st.key, color = C_WHITE, title = "离这一圈很远，做完再单独去：" .. what,
        lines = { st.kind == "do" and ("往%s %d 码，地图上那个“…”附近"):format(TR.dirWord(st.wx - prev.wx, st.wy - prev.wy), d)
                    or (itemsText(st.items) .. ("，往%s %d 码（%.0f, %.0f）"):format(TR.dirWord(st.wx - prev.wx, st.wy - prev.wy), d, st.x * 100, st.y * 100)),
                  C_GRAY .. "跟这一圈别的站都隔 600 码以上，夹在中间去要来回跑。想先去也行：点这一条，箭头改指那里|r" },
        points = { makePoint(st.mapID, st.x, st.y, st.who or st.title) }, targetName = st.who or st.title,
      }
      prev = st
    end
  end
  if planThen and planThen.points then
    local lines = { "这张地图上的做完了再走：点这一条，箭头改指那里" }
    addRoute(lines, "planthen", planThen.points, false)
    list[#list + 1] = { key = "planthen", color = C_WHITE, title = "做完这里，再去：" .. tostring(planThen.title or "?"),
                        lines = lines, points = planThen.points, targetName = planThen.targetName }
  end
  if #plan.hard > 0 then
    local names = {}
    for _, q in ipairs(plan.hard) do names[#names + 1] = "《" .. q.title .. "》" .. (q.group and "（精英/组队）" or "（比你高）") end
    list[#list + 1] = { key = "planhard", color = C_GRAY, title = "先别做（太难，一个人打不过）",
                        lines = { table.concat(names, "、"), "等级高一点或者找到队友再做" } }
  end
  if plan.later and #plan.later > 0 then
    local names = {}
    for i = 1, math.min(#plan.later, 5) do
      local a = plan.later[i]
      names[#names + 1] = ("《%s》%s"):format(a.title, a.dungeon and "（副本任务，要组队）" or a.group and "（精英）"
        or a.level and ("[%d]"):format(a.level) or "")
    end
    list[#list + 1] = { key = "planlater", color = C_GRAY, title = ("这里还有 %d 个任务现在先别接"):format(#plan.later),
                        lines = { table.concat(names, "、"), "比你高 3 级以上、精英或者副本任务，一个人打不过。升几级或者找到队友再来" } }
  end
  if #stops == 0 and #back == 0 then
    list[#list + 1] = { key = "plannone", color = C_GRAY, title = "这张地图上没有要做的了", lines = { "按 M 看看别的地图，或者点“飞行”去下一个地方" } }
  end
  list[#list + 1] = {
    key = "planask", color = "|cff66ccff", title = "拿不准？问助手：现在怎么走最划算",
    lines = { "助手会看你的等级、手上的任务、这张地图上能接的任务，告诉你先做哪些、接哪些、什么时候走",
              C_GRAY .. "点了会刷新一下界面（几秒）。回答会念出来，按 ⌥A 打开助手看全文|r" },
    onClick = function() if ns.askPlan then ns.askPlan() end end,
  }
end
ns._plan = { build = buildPlan, done = planDone, on = function(v) showPlan = v end } -- 给测试用

-- 打开“路线”。thenStep：这张地图做完以后再去的那一条（可以不给）
local function noColor(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function openPlan(thenStep)
  showPlan = true
  planOrder, trackedKey, scrollOffset = nil, nil, 0
  planThen = thenStep and thenStep.points and { title = noColor(thenStep.title), points = thenStep.points,
                                                targetName = thenStep.targetName } or nil
  dirty = true
end

---------------------------------------------------------------------------
-- 先别走：箭头要带你去别的地图时，先看这张地图上还有没有该做的
-- （适合你等级的“!”、能交的“?”、手上能做的“…”）。有就放在最上面提醒你，箭头先指这里
---------------------------------------------------------------------------
local function routeHow(r)
  if not r then return nil end
  if r.failed then return "走不到，可能在别的大陆" end
  if r.tram then return "坐矿道地铁" end
  local fly, boat, inn = false, false, false
  for _, leg in ipairs(r.legs or {}) do
    local k = leg.node and leg.node.kind
    if k == "fly" then fly = true elseif k == "port" then boat = true elseif k == "inn" then inn = true end
  end
  local mins = math.max(1, math.floor((r.secs or 0) / 60 + 0.5))
  local how = inn and "用炉石" or fly and "坐狮鹫" or boat and "坐船或地铁" or "走路"
  return ("%s，大约 %d 分钟"):format(how, mins)
end

local function farStep(s, zone)
  if not (s and s.points and #s.points > 0) then return false end
  for _, p in ipairs(s.points) do
    if p.mapID and TR.zoneOf(p.mapID) == zone then return false end
  end
  return true
end

-- 箭头现在要带你去的那一条：你点过的那条；没点过就是第一条有位置的
local function headingStep(list)
  if trackedKey then
    for _, s in ipairs(list) do if s.key == trackedKey and s.points then return s end end
  end
  for _, s in ipairs(list) do
    if s.points and #s.points > 0 and not s.noAuto then return s end
  end
end

-- 一个“!”的说明：几级、找谁、在哪个方向多远、做完交到哪
local function offerText(a, me, zone, goingZone)
  local wx, wy = worldPos(a.mapID, a.x, a.y)
  local where = ""
  if wx and me then
    where = ("，往%s %d 码"):format(TR.dirWord(wx - me.wx, wy - me.wy), math.floor(math.sqrt((wx - me.wx) ^ 2 + (wy - me.wy) ^ 2)))
  end
  local note = ""
  if a.finZone and a.finZone ~= zone then
    local fz = mapName(a.finZone) or "别的地图"
    if goingZone and a.finZone == goingZone then
      note = C_GREEN .. ("（顺路：做完正好去%s交）"):format(fz) .. "|r"
    elseif not a.objHere then
      note = C_GRAY .. ("（要带去%s交）"):format(fz) .. "|r"
    end
  end
  note = note .. (hiddenNote(a.mapID, a.x, a.y) or "")
  return ("《%s》%s 找%s%s%s"):format(a.title, a.level and ("[%d]"):format(a.level) or "", a.who or "?", where, note)
end

local LEAD_KEYS = { answer = true, asking = true, death = true, hover = true, ["goto"] = true }
local function insertAfterLead(list, items)
  local at = 1
  while list[at] and LEAD_KEYS[list[at].key] do at = at + 1 end
  for i, it in ipairs(items) do table.insert(list, at + i - 1, it) end
end

local function stayCheck(list)
  if not TR or showFlights then return end
  local mapID = playerMap()
  if not mapID or inTram(mapID) then return end
  for _, s in ipairs(list) do if s.key == "death" then return end end
  local zone = TR.zoneOf(mapID)
  local plan = buildPlan()
  if not plan then return end
  local target = headingStep(list)
  local okOffers = {}
  for _, a in ipairs(plan.offers or {}) do if a.ok then okOffers[#okOffers + 1] = a end end

  if not farStep(target, zone) then
    -- 箭头就在这张地图上：只在“接新任务”那一条里写出这里能接的
    if #okOffers == 0 then return end
    local lines = {}
    for i = 1, math.min(#okOffers, 4) do lines[#lines + 1] = "· " .. offerText(okOffers[i], plan.me, zone) end
    if #okOffers > 4 then lines[#lines + 1] = C_GRAY .. ("……还有 %d 个"):format(#okOffers - 4) .. "|r" end
    lines[#lines + 1] = C_GOLD .. "点这一条：用“路线”把接任务和手上的事排成一趟|r"
    local step = { key = "offers", color = C_GOLD, title = ("这张地图上还有 %d 个适合你的新任务没接"):format(#okOffers),
                   lines = lines, onClick = function() openPlan(nil) end }
    for i, s in ipairs(list) do
      if s.key == "accept" then list[i] = step return end
    end
    list[#list + 1] = step
    return
  end

  -- 箭头要带你去别的地图：这张地图上还有事没做完就先提醒
  local stops = {}
  for _, st in ipairs(plan.stops) do if not stopDone(st, plan.me) then stops[#stops + 1] = st end end
  for _, st in ipairs(plan.far or {}) do if not stopDone(st, plan.me) then stops[#stops + 1] = st end end
  local backs = plan.backs or {}
  if #stops == 0 and #backs == 0 then return end
  local byId = {}
  for _, a in ipairs(plan.offers or {}) do byId[a.qid] = a end
  local picks, gives, dos = {}, {}, {}
  for _, st in ipairs(stops) do
    if st.kind == "do" then dos[#dos + 1] = st.title
    else
      for _, it in ipairs(st.items) do
        if it.kind == "turnin" then gives[#gives + 1] = it.title else picks[#picks + 1] = byId[it.qid] end
      end
    end
  end
  local parts = {}
  if #picks > 0 then parts[#parts + 1] = ("%d 个新任务能接"):format(#picks) end
  if #gives > 0 then parts[#parts + 1] = ("%d 个能交"):format(#gives) end
  if #dos > 0 then parts[#parts + 1] = ("%d 个能做"):format(#dos) end
  if #parts == 0 then parts[1] = ("%d 个任务要回去交"):format(#backs) end

  local tp = target.points[1]
  local goingZone = tp and TR.zoneOf(tp.mapID)
  local how = routeHow(routeFor(target.key, target.points))
  local lines = {
    ("箭头本来要带你去「%s」，在%s%s。走之前先把这里的做了，免得以后再跑回来："):format(
      noColor(target.title), mapName(goingZone) or "别的地图", how and ("（" .. how .. "）") or ""),
  }
  for i = 1, math.min(#picks, 4) do lines[#lines + 1] = "· 接" .. offerText(picks[i], plan.me, zone, goingZone) end
  if #picks > 4 then lines[#lines + 1] = C_GRAY .. ("……还有 %d 个能接"):format(#picks - 4) .. "|r" end
  local function names(t)
    local out = {}
    for i = 1, math.min(#t, 3) do out[#out + 1] = "《" .. t[i] .. "》" end
    return table.concat(out, "") .. (#t > 3 and ("等 %d 个"):format(#t) or "")
  end
  if #gives > 0 then lines[#lines + 1] = "· 交" .. names(gives) end
  if #dos > 0 then lines[#lines + 1] = "· 做" .. names(dos) end
  if plan.later and #plan.later > 0 then
    lines[#lines + 1] = C_GRAY .. ("这里还有 %d 个任务比你高 3 级以上、精英或者副本任务，先别接"):format(#plan.later) .. "|r"
  end
  lines[#lines + 1] = C_GOLD .. ("点这一条：把这里的排成路线，一站一站带你走，最后再去「%s」|r"):format(noColor(target.title))
  for i = #list, 1, -1 do if list[i].key == "accept" then table.remove(list, i) end end
  local first = stops[1] or backs[1]
  insertAfterLead(list, {
    { key = "stay", color = C_GOLD, title = "先别急着走：这张地图上还有 " .. table.concat(parts, "、"),
      lines = lines, points = { makePoint(first.mapID, first.x, first.y, first.who or first.title) },
      targetName = first.who or first.title,
      onClick = function() openPlan(target) end },
    { key = "stayask", color = "|cff66ccff", title = "拿不准走还是留？问助手",
      lines = { "助手会看你的等级、手上的任务、这里能接的任务，告诉你现在最划算干什么、接哪些、什么时候走",
                C_GRAY .. "点了会刷新一下界面（几秒）。回答会念出来，按 ⌥A 打开助手看全文|r" },
      onClick = function() if ns.askPlan then ns.askPlan() end end },
  })
end

-- 给助手（Claude）做决定用：这张地图上能接的、能交的、能做的，箭头本来要去哪，插件排的路线
function ns.planContext()
  if not TR then return nil end
  local mapID = playerMap()
  if not mapID then return nil end
  local zone = TR.zoneOf(mapID)
  questSteps({})
  local plan = buildPlan()
  if not plan then return nil end
  local out = { zone = noColor(mapName(zone)), level = playerLevel(), offers = {}, route = {}, here_turnin = {}, here_do = {},
                too_hard_in_log = {}, elsewhere_turnin = {} }
  local shown = {}
  for _, s in ipairs(steps) do if s.key ~= "stay" and s.key ~= "stayask" then shown[#shown + 1] = s end end
  local target = headingStep(shown)
  if target and target.key:find("^plan") then target = nil end
  if showPlan and planThen then target = { title = planThen.title, points = planThen.points, key = "planthen" } end
  local tp = target and target.points and target.points[1]
  local goingZone = tp and TR.zoneOf(tp.mapID)
  for _, a in ipairs(plan.offers or {}) do
    out.offers[#out.offers + 1] = {
      quest = a.title, level = a.level, giver = a.who, color = COLOR_WORD[a.color], elite = a.group or nil,
      where = noColor(offerText(a, plan.me, zone, goingZone ~= zone and goingZone or nil)),
      plan_includes = a.ok,
    }
  end
  local prev = plan.me
  for _, st in ipairs(plan.stops) do
    if not stopDone(st, plan.me) then
      local d = math.floor(wdist(prev, st))
      local what
      if st.kind == "do" then
        what = ("做《%s》"):format(st.title)
      else
        local t = {}
        for _, it in ipairs(st.items) do t[#t + 1] = (it.kind == "turnin" and "交《" or "接《") .. it.title .. "》" end
        what = ("找 %s：%s"):format(st.who or "NPC", table.concat(t, ""))
      end
      out.route[#out.route + 1] = ("%s（%d 码）"):format(what, d)
      prev = st
    end
  end
  for _, b in ipairs(plan.backs or {}) do
    local t = {}
    for _, it in ipairs(b.items) do t[#t + 1] = "《" .. it.title .. "》" end
    out.route[#out.route + 1] = ("最后回去找 %s 交%s"):format(b.who or "?", table.concat(t, ""))
  end
  for _, st in ipairs(plan.far or {}) do
    out.route[#out.route + 1] = ("（离这一圈很远，做完再单独去）%s"):format(st.kind == "do" and ("做《" .. st.title .. "》") or ("找 " .. tostring(st.who)))
  end
  for _, q in ipairs(lastScan and lastScan.turnins or {}) do
    local p = q.points and q.points[1]
    local z = p and TR.zoneOf(p.mapID)
    if z == zone then out.here_turnin[#out.here_turnin + 1] = q.title
    else
      local r = q.points and routeFor("turnin" .. q.id, q.points)
      out.elsewhere_turnin[#out.elsewhere_turnin + 1] = ("《%s》交给 %s（%s%s）"):format(q.title,
        q.data and q.data.finisherName or "?", p and noColor(mapName(p.mapID)) or "?", r and ("，" .. (routeHow(r) or "")) or "")
    end
  end
  for _, q in ipairs(lastScan and lastScan.active or {}) do
    if q.group or q.hard then
      out.too_hard_in_log[#out.too_hard_in_log + 1] = ("《%s》[%d]%s"):format(q.title, q.level, q.group and "精英" or "")
    elseif q.near then
      out.here_do[#out.here_do + 1] = ("《%s》[%d]"):format(q.title, q.level)
    end
  end
  if target and goingZone and goingZone ~= zone then
    out[showPlan and "then_go" or "arrow_was_going"] = ("%s（%s，%s）"):format(noColor(target.title),
      noColor(mapName(goingZone)) or "?", routeHow(routeFor(target.key, target.points)) or "?")
  elseif target then
    out.arrow_now = noColor(target.title) .. "（就在这张地图上）"
  end
  out.plan_mins_note = "route 是插件“路线”按钮现在排的顺序（只排黄色、绿色、不是精英的任务）"
  return out
end

local function buildSteps()
  local list = {}
  noteZone()
  if ns.answerStep then pcall(ns.answerStep, list) end -- /ask 的回答放最上面
  if showPlan then
    questSteps({}) -- 先读一遍任务（不显示），路线要用
    planSteps(list)
    return list
  end
  if showFlights then flightListSteps(list) end
  goStep(list)
  deathStep(list)
  talentStep(list)
  upkeepSteps(list)
  questSteps(list)
  local ok, err = pcall(stayCheck, list)
  if not ok and db then db.lastError = "stay: " .. tostring(err) end
  return list
end

---------------------------------------------------------------------------
-- 界面
---------------------------------------------------------------------------
SG:SetSize(WIDTH, 60)
SG:SetFrameStrata("MEDIUM")
SG:SetClampedToScreen(true)
SG:SetMovable(true)
SG:EnableMouse(true)
SG:RegisterForDrag("LeftButton")
SG:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -240, -150)

local bg = SG:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetColorTexture(0, 0, 0, 0.6)

local headBg = SG:CreateTexture(nil, "BORDER")
headBg:SetPoint("TOPLEFT")
headBg:SetPoint("TOPRIGHT")
headBg:SetHeight(HEADER_H)
headBg:SetColorTexture(0.12, 0.10, 0.04, 0.9)

local titleText = SG:CreateFontString(nil, "OVERLAY", "GameFontNormal")
titleText:SetPoint("TOPLEFT", PAD, -5)
titleText:SetText("下一步")

local function savePosition()
  local x, y = SG:GetLeft(), SG:GetTop()
  if not x or not y then return end
  db.x, db.y = x, y
  SG:ClearAllPoints()
  SG:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

SG:SetScript("OnDragStart", function(self) self:StartMoving() end)
SG:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition() end)

local function textButton(text, width)
  local b = CreateFrame("Button", nil, SG)
  b:SetSize(width, HEADER_H - 4)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetAllPoints()
  fs:SetText(text)
  b.fs = fs
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.18)
  return b
end

local closeBtn = textButton("X", 20)
closeBtn:SetPoint("TOPRIGHT", -2, -2)
local foldBtn = textButton("收起", 34)
foldBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
local rotBtn = textButton("打法", 34)
rotBtn:SetPoint("RIGHT", foldBtn, "LEFT", -2, 0)
local flyBtn = textButton("飞行", 34)
flyBtn:SetPoint("RIGHT", rotBtn, "LEFT", -2, 0)
local planBtn = textButton("路线", 34)
planBtn:SetPoint("RIGHT", flyBtn, "LEFT", -2, 0)

-- 鼠标停在顶上的按钮上：说明这个按钮是干什么的
do
local function tip(owner, lines)
  owner:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(lines[1], 1, 0.82, 0, true)
    for i = 2, #lines do GameTooltip:AddLine(lines[i], 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  owner:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end
tip(planBtn, { "路线", "把这张地图上要交、要接、要做的任务排成最省路的顺序，一站一站带你走", "再点一下收起" })
tip(flyBtn, { "飞行", "你开过的飞行点清单，点一条箭头就指向那个飞行管理员" })
tip(rotBtn, { "打法", "打怪按键小抄，显示在这个窗口旁边", "再点一下收起" })
tip(foldBtn, { "收起 / 展开", "收起：只留箭头和第一件事", "展开：看全部" })
tip(closeBtn, { "关掉", "输入 /step 再打开；/reload 以后也会自己打开" })
-- 标题上：怎么看这个窗口
local helpBtn = CreateFrame("Button", nil, SG)
helpBtn:SetPoint("TOPLEFT", 0, 0)
helpBtn:SetSize(110, HEADER_H)
helpBtn:RegisterForDrag("LeftButton")
helpBtn:SetScript("OnDragStart", function() SG:StartMoving() end)
helpBtn:SetScript("OnDragStop", function() SG:StopMovingOrSizing(); if db then local x, y = SG:GetLeft(), SG:GetTop() if x and y then db.x, db.y = x, y end end end)
tip(helpBtn, { "怎么看这个窗口",
  "· 箭头：指着你现在要去的地方，下面写着离多远、往哪走",
  "· 左边有绿色竖条的那一条：现在要做的事，下面写着找谁、去哪",
  "· 别的条：之后要做的。鼠标停上去看详细，点一下箭头就改指它",
  "· 拖动窗口可以移动；拖右下角的小三角改宽窄",
  "|cffa0a0a0想每条都写全（以前的样子）：输入 /step 详细；再输一次改回来|r" })
end

-- 箭头那一行
local arrowRow = CreateFrame("Frame", nil, SG)
arrowRow:SetSize(WIDTH, 40)
local arrowTex = arrowRow:CreateTexture(nil, "ARTWORK")
arrowTex:SetSize(34, 34)
arrowTex:SetPoint("LEFT", PAD, 0)
arrowTex:SetTexture("Interface\\AddOns\\StepGuide\\arrow.tga")
local arrowName = arrowRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
arrowName:SetPoint("TOPLEFT", arrowTex, "TOPRIGHT", 8, -2)
arrowName:SetWidth(WIDTH - 60)
arrowName:SetJustifyH("LEFT")
arrowName:SetWordWrap(false)
local arrowInfo = arrowRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowInfo:SetPoint("TOPLEFT", arrowName, "BOTTOMLEFT", 0, -3)
arrowInfo:SetWidth(WIDTH - 60)
arrowInfo:SetJustifyH("LEFT")
arrowInfo:SetWordWrap(false)
ns._arrow = { name = arrowName, info = arrowInfo, tex = arrowTex } -- 给测试用
-- 路线有好几段时：手动选箭头指哪一段
local function legButton(text)
  local b = CreateFrame("Button", nil, arrowRow)
  b:SetSize(58, 17)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.25, 0.25, 0.25, 0.85)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.25)
  b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.fs:SetAllPoints()
  b.fs:SetText(text)
  b:Hide()
  return b
end
local legNext = legButton("下一段")
legNext:SetPoint("TOPRIGHT", arrowRow, "TOPRIGHT", -PAD, -2)
local legPrev = legButton("上一段")
legPrev:SetPoint("TOPRIGHT", legNext, "BOTTOMRIGHT", 0, -2)
ns._legButtons = { next = legNext, prev = legPrev } -- 给测试用
local function showLegButtons(on)
  if on then legNext:Show(); legPrev:Show() else legNext:Hide(); legPrev:Hide() end
  local w = on and (WIDTH - 60 - 62) or (WIDTH - 60)
  arrowName:SetWidth(w)
  arrowInfo:SetWidth(w)
end
local arrowLine = arrowRow:CreateTexture(nil, "BORDER")
arrowLine:SetPoint("BOTTOMLEFT", PAD, 0)
arrowLine:SetPoint("BOTTOMRIGHT", -PAD, 0)
arrowLine:SetHeight(1)
arrowLine:SetColorTexture(1, 1, 1, 0.15)

local rows = {}
local function getRow(i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, SG)
  r:SetWidth(WIDTH)
  r.bar = r:CreateTexture(nil, "BORDER")
  r.bar:SetPoint("TOPLEFT", 0, -2)
  r.bar:SetPoint("BOTTOMLEFT", 0, 2)
  r.bar:SetWidth(3)
  r.bar:SetColorTexture(0.25, 1, 0.25, 0.9)
  r.num = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.num:SetPoint("TOPLEFT", PAD, -5)
  r.num:SetWidth(18)
  r.num:SetJustifyH("LEFT")
  r.title = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.title:SetPoint("TOPLEFT", PAD + 18, -5)
  r.title:SetWidth(WIDTH - PAD * 2 - 18)
  r.title:SetJustifyH("LEFT")
  r.title:SetWordWrap(true)
  r.detail = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.detail:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
  r.detail:SetWidth(WIDTH - PAD * 2 - 18)
  r.detail:SetJustifyH("LEFT")
  r.detail:SetWordWrap(true)
  if r.detail.SetSpacing then r.detail:SetSpacing(2) end
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.08)
  -- 鼠标停在一条上：完整内容显示在旁边的提示框里（简洁模式下没展开的条也能看到）
  r:SetScript("OnEnter", function(self)
    local st = self.step
    if not st or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(st.tipTitle or st.title or "", 1, 0.82, 0, true)
    for _, l in ipairs(st.lines or {}) do GameTooltip:AddLine(l, 1, 1, 1, true) end
    if st.onClick then GameTooltip:AddLine("|cffa0a0a0点一下：" .. (st.clickHint or "打开/关掉") .. "|r", 1, 1, 1, true)
    elseif st.points then GameTooltip:AddLine("|cff40ff40点一下：箭头指向这里|r", 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  r:EnableMouseWheel(true)
  r:SetScript("OnMouseWheel", function(_, delta) scrollOffset = math.max(scrollOffset - delta, 0); dirty = true end)
  r:RegisterForDrag("LeftButton")
  r:SetScript("OnDragStart", function() SG:StartMoving() end)
  r:SetScript("OnDragStop", function() SG:StopMovingOrSizing(); savePosition() end)
  r:SetScript("OnClick", function(self)
    local s = self.step
    if not s then return end
    if s.onClick then s.onClick()
    elseif s.points then trackedKey = s.key end
    dirty = true
  end)
  rows[i] = r
  return r
end

local footer = SG:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
footer:SetWidth(WIDTH - PAD * 2)
footer:SetJustifyH("LEFT")
-- 打法小抄：点“打法”后显示在窗口旁边的小框里，不挤掉下面的步骤
local rotPanel = CreateFrame("Frame", nil, SG)
rotPanel.W = 300
rotPanel:SetSize(rotPanel.W, 60)
do
  local rotBg = rotPanel:CreateTexture(nil, "BACKGROUND")
  rotBg:SetAllPoints()
  rotBg:SetColorTexture(0, 0, 0, 0.75)
end
rotPanel:Hide()
local rotText = rotPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
rotText:SetPoint("TOPLEFT", PAD, -PAD)
rotText:SetWidth(rotPanel.W - PAD * 2)
rotText:SetJustifyH("LEFT")
if rotText.SetSpacing then rotText:SetSpacing(2) end
rotText:Hide()

-- 拖右下角的小三角，把窗口拉宽、拉窄（记住你拉的宽度）
local MIN_W, MAX_W = 220, 700
local function applyWidth(w)
  WIDTH = math.floor(math.max(MIN_W, math.min(tonumber(w) or WIDTH, MAX_W)))
  arrowRow:SetWidth(WIDTH)
  showLegButtons(legNext:IsShown())
  for _, r in ipairs(rows) do
    r:SetWidth(WIDTH)
    r.title:SetWidth(WIDTH - PAD * 2 - 18)
    r.detail:SetWidth(WIDTH - PAD * 2 - 18)
  end
  footer:SetWidth(WIDTH - PAD * 2)
  dirty = true
end
ns._applyWidth = applyWidth -- 给测试用
SG:SetResizable(true)
if SG.SetResizeBounds then
  SG:SetResizeBounds(MIN_W, 40, MAX_W, 3000)
elseif SG.SetMinResize then
  SG:SetMinResize(MIN_W, 40)
  SG:SetMaxResize(MAX_W, 3000)
end
local grip = CreateFrame("Button", nil, SG)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -1, 1)
grip:SetFrameLevel((SG:GetFrameLevel() or 1) + 10)
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
local sizing = false
grip:SetScript("OnMouseDown", function()
  sizing = true
  SG:StartSizing("RIGHT")
end)
grip:SetScript("OnMouseUp", function()
  if not sizing then return end
  sizing = false
  SG:StopMovingOrSizing()
  applyWidth(SG:GetWidth())
  SG:SetWidth(WIDTH)
  db.width = WIDTH
  savePosition()
end)
grip:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText("按住往左右拖：窗口变宽、变窄")
  GameTooltip:Show()
end)
grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
SG:SetScript("OnSizeChanged", function(self, w)
  if sizing and w and math.abs(w - WIDTH) >= 2 then applyWidth(w) end
end)

-- 鼠标放在窗口上滚动滚轮，可以看后面的步骤
SG:EnableMouseWheel(true)
SG:SetScript("OnMouseWheel", function(_, delta)
  scrollOffset = math.max(scrollOffset - delta, 0)
  dirty = true
end)

local trackedStep
local lastSpot -- 上一次记录的位置（用来发现你走过了哪个地图交界）
local tripKey, tripUntil = nil, 0 -- 坐地铁时自动指的那一条（下车后接着指）
local updateItemButton -- 下面定义（任务物品按钮）
local function pickTracked()
  trackedStep = nil
  if trackedKey then
    for _, s in ipairs(steps) do
      if s.key == trackedKey and s.points then trackedStep = s break end
    end
  end
  if not trackedStep then
    trackedKey = nil
    -- 在地铁里：你进地铁多半是要去另一头，优先指“要坐车去”的那一条；
    -- 下了车以后 15 分钟内还接着指它，不会一出站又让你坐回去
    local tram, first = inTram(playerMap()), nil
    if not tram and tripKey and GetTime() < tripUntil then
      for _, s in ipairs(steps) do
        if s.key == tripKey and s.points and #s.points > 0 then trackedStep = s break end
      end
    end
    if not trackedStep then
      for _, s in ipairs(steps) do
        if s.points and #s.points > 0 and not s.noAuto then
          if not tram then trackedStep = s break end
          first = first or s
          local r = routeFor(s.key, s.points)
          if r and r.tram and r.tram.ride then
            trackedStep = s
            tripKey, tripUntil = s.key, GetTime() + 900
            break
          end
        end
      end
      trackedStep = trackedStep or first
    end
  end
end

ns._tracked = function() return trackedKey, trackedStep and trackedStep.key end -- 给测试用
local function layout()
  titleText:SetText(("下一步  |cffffffffLv%d|r"):format(playerLevel()))
  foldBtn.fs:SetText(db.folded and "展开" or "收起")
  planBtn.fs:SetText(showPlan and "|cff40ff40路线|r" or "路线")
  local y = -HEADER_H

  pickTracked()
  if trackedStep and not db.folded then
    arrowRow:ClearAllPoints()
    arrowRow:SetPoint("TOPLEFT", SG, "TOPLEFT", 0, y)
    arrowRow:Show()
    y = y - 40
  else
    arrowRow:Hide()
  end

  -- 打法小抄放在窗口旁边（右边放不下就放左边），下面的步骤照常显示
  local rotOn = showRotation and not db.folded
  if rotOn then
    local rl = {}
    local rot = D.rotation[playerClass() or ""]
    if rot then
      rl[#rl + 1] = "|cffffd100打怪顺序|r（[ ] 里是按键，[鼠标点] 就是用鼠标点下面那排）"
      local n = 0
      for _, line in ipairs(rot) do
        local text = rotationLine(line)
        if text then n = n + 1; rl[#rl + 1] = ("|cffffffff%d. %s|r"):format(n, text) end
      end
      if n == 0 then rl[#rl + 1] = "|cffff6060读不到你的技能栏（小帮手插件没开？）|r" end
      rl[#rl + 1] = C_GRAY .. "想换按键、放上新技能：输入 /sk bars · 再点上面的“打法”收起|r"
    else
      rl[#rl + 1] = "这个职业还没写打法"
    end
    rotText:SetText(table.concat(rl, "\n"))
    rotPanel:SetHeight((rotText:GetStringHeight() or 100) + PAD * 2)
    rotPanel:ClearAllPoints()
    local right, screenW = SG:GetRight(), UIParent and UIParent.GetRight and UIParent:GetRight()
    if right and screenW and right + rotPanel.W + 6 > screenW then
      rotPanel:SetPoint("TOPRIGHT", SG, "TOPLEFT", -4, 0)
    else
      rotPanel:SetPoint("TOPLEFT", SG, "TOPRIGHT", 4, 0)
    end
    rotPanel:Show()
  else
    rotPanel:Hide()
  end

  -- 简洁模式（默认）：只有箭头指着的那一条写出去哪、找谁；别的条只写一行标题，鼠标停上去看详细
  -- /step 详细 切回每条都写全
  local simple = not db.detail
  local maxSteps = simple and 8 or MAX_STEPS
  local maxOffset = math.max(#steps - maxSteps, 0)
  if scrollOffset > maxOffset then scrollOffset = maxOffset end
  if db.folded then scrollOffset = 0 end
  local count = db.folded and math.min(#steps, 1) or math.min(#steps - scrollOffset, maxSteps)
  for i = 1, count do
    local s = steps[i + scrollOffset]
    local r = getRow(i)
    r.step = s
    r.num:SetText((i + scrollOffset) .. ".")
    r.title:SetText((s.color or C_WHITE) .. s.title .. "|r")
    local show
    if not (db.folded or not s.lines or #s.lines == 0) then
      if not simple then
        show = s.lines
      elseif s == trackedStep then
        -- 只留要紧的：灰色的那些说明（怎么用、为什么）放到鼠标提示里
        show = {}
        for _, l in ipairs(s.lines) do
          if not l:find("^|cffa0a0a0") then
            if #show >= 4 then show[#show + 1] = C_GRAY .. "（还有，鼠标停在这条上看）|r" break end
            show[#show + 1] = l
          end
        end
        if #show == 0 then show = nil end
      end
    end
    if show then
      r.detail:SetText(table.concat(show, "\n"))
      r.detail:Show()
    else
      r.detail:SetText("")
      r.detail:Hide()
    end
    if s == trackedStep then r.bar:Show() else r.bar:Hide() end
    local h = 5 + (r.title:GetStringHeight() or 12)
    if r.detail:IsShown() then h = h + 3 + (r.detail:GetStringHeight() or 10) end
    h = h + 6
    r:SetHeight(h)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", SG, "TOPLEFT", 0, y)
    r:Show()
    y = y - h
  end
  for i = count + 1, #rows do rows[i]:Hide(); rows[i].step = nil end

  local foot = {}
  if #steps == 0 then foot[#foot + 1] = "现在没有要做的事，去地图上找黄色感叹号接任务" end
  if #steps > maxSteps and not db.folded then
    local below = #steps - scrollOffset - count
    if below > 0 then foot[#foot + 1] = ("下面还有 %d 条：鼠标放在窗口上，滚轮往下"):format(below)
    else foot[#foot + 1] = "已经到底，滚轮往上看前面的" end
  end
  if not db.folded then
    foot[#foot + 1] = simple and "鼠标停在一条上看详细 · 点一下，箭头就指它"
      or "点一条可以让箭头指向它 · 点上面的“飞行”看飞行点 · 拖动可移动 · 拖右下角小三角改宽窄"
  end
  if #foot > 0 then
    footer:SetText(table.concat(foot, "\n"))
    footer:ClearAllPoints()
    footer:SetPoint("TOPLEFT", SG, "TOPLEFT", PAD, y - 4)
    footer:Show()
    y = y - 4 - (footer:GetStringHeight() or 10)
  else
    footer:Hide()
  end

  SG:SetHeight(-y + 6)
end

local function refresh()
  dirty = false
  local ok, res = xpcall(buildSteps, function(e)
    return tostring(e) .. "\n" .. ((debugstack and debugstack(2, 4, 0)) or "")
  end)
  if ok then
    steps = res
    lastError = nil
  else
    lastError = res
    db.lastError = res
    steps = { { key = "error", color = C_RED, title = "插件出错了（截图发给 Claude）",
                lines = { tostring(res):sub(1, 400) } } }
  end
  local ok2, err2 = pcall(layout)
  if not ok2 then db.lastError = tostring(err2) end
  updateItemButton()
end

closeBtn:SetScript("OnClick", function() db.hidden = true; SG:Hide()
  print("|cff40ff40下一步|r 先关掉了：输入 /step 再打开，/reload 以后也会自己打开") end)
foldBtn:SetScript("OnClick", function() db.folded = not db.folded; dirty = true end)
rotBtn:SetScript("OnClick", function() showRotation = not showRotation; dirty = true end)
legNext:SetScript("OnClick", function()
  if not trackedStep then return end
  local r = routeFor(trackedStep.key, trackedStep.points)
  if not (r and r.legs) then return end
  local key = trackedStep.key
  local k = 1 + (legSkip[key] or 0)
  local leg = r.legs[k]
  if k == 1 and leg and leg.node.kind == "link" then
    -- 跳过这个路口：当成你已经过去了
    local mapID, x, y = playerMap()
    local _, pwx, pwy
    if mapID and x then _, pwx, pwy = TR.world(mapID, x, y) end
    through[leg.node.link] = { at = GetTime(), wx = pwx or leg.node.wx, wy = pwy or leg.node.wy }
    routeCache = {}
  elseif r.legs[k + 1] then
    legSkip[key] = (legSkip[key] or 0) + 1
  end
  dirty = true
end)
legPrev:SetScript("OnClick", function()
  if not trackedStep then return end
  local key = trackedStep.key
  if (legSkip[key] or 0) > 0 then
    legSkip[key] = legSkip[key] - 1
  else
    -- 撤销最近一次“已经过了路口”
    local lastL, lastAt
    for L, t in pairs(through) do if not lastAt or t.at > lastAt then lastL, lastAt = L, t.at end end
    if lastL then through[lastL] = nil; routeCache = {} end
  end
  dirty = true
end)
flyBtn:SetScript("OnClick", function() showFlights = not showFlights; scrollOffset = 0; dirty = true end)
planBtn:SetScript("OnClick", function()
  showPlan = not showPlan
  if showPlan then planOrder = nil; trackedKey = nil end -- 重新排一次
  if not showPlan then planThen = nil end
  scrollOffset = 0
  dirty = true
end)

---------------------------------------------------------------------------
-- 箭头：指向最近的目标
---------------------------------------------------------------------------
-- 游戏自带的地图标记（屏幕上会出现一个带距离的小标记）。/step pin 可以关掉
local pinKey
local function clearPin()
  if pinKey and C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
  pinKey = nil
end
local function setPin(mapID, x, y)
  if not db or db.pin == false then return end
  if not (mapID and x and y and x > 0 and x < 1 and y > 0 and y < 1) then return end
  if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return end
  local key = mapID .. ":" .. math.floor(x * 300) .. ":" .. math.floor(y * 300)
  if key == pinKey then return end
  if C_Map.CanSetUserWaypointOnMap and not try(C_Map.CanSetUserWaypointOnMap, mapID) then return end
  local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(mapID, x, y))
  if ok then
    pinKey = key
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
  end
end

local function pointArrow(dn, dw)
  local facing = GetPlayerFacing and GetPlayerFacing()
  if type(facing) ~= "number" then arrowTex:Hide() return end
  local rel = math.atan2(dw, dn) - facing
  arrowTex:SetRotation(rel)
  local c = math.cos(rel)
  if c > 0.9 then arrowTex:SetVertexColor(0.3, 1, 0.3)
  elseif c > 0 then arrowTex:SetVertexColor(1, 0.85, 0.2)
  else arrowTex:SetVertexColor(1, 0.4, 0.3) end
  arrowTex:Show()
end

local function stripNum(s) return (tostring(s or ""):gsub("^%d+%) ", "")) end

-- 同一张地图上：有能走的路就沿路走（一个拐点一个拐点地指），没有就直线
local pathCache = {}
local function pathTo(mapID, px, py, tx, ty)
  if not ns.Paths or (db and db.paths == false) then return nil end
  local key = mapID .. ":" .. math.floor(tx * 2000) .. ":" .. math.floor(ty * 2000)
  local c = pathCache[key]
  local now = GetTime()
  if c and now - c.at < 1 and c.px and math.abs(c.px - px) < 0.002 and math.abs(c.py - py) < 0.002 then return c.r end
  local ok, r = pcall(ns.Paths.route, mapID, px, py, playerZ(), tx, ty)
  if not ok then if db then db.lastError = "paths: " .. tostring(r) end r = nil end
  pathCache = { [key] = { at = now, px = px, py = py, r = r } }
  return r
end

-- 按路线把箭头指向下一个拐点；返回 true 表示用了路线
local function arrowAlongPath(mapID, px, py, tx, ty, finalName)
  local r = pathTo(mapID, px, py, tx, ty)
  if not r then return false end
  local nwx, nwy = worldPos(mapID, r.nx, r.ny)
  local pwx, pwy = worldPos(mapID, px, py)
  if not (nwx and pwx) then return false end
  pointArrow(nwx - pwx, nwy - pwy)
  arrowName:SetText(finalName or "")
  arrowInfo:SetText(("沿路走：下一个拐点 %d 码，之后还拐 %d 次（全程约 %d 码，直线 %d 码）"):format(
    math.floor(r.nextDist), math.max(r.turns - 1, 0), math.floor(r.total), math.floor(r.straight or 0)))
  setPin(mapID, r.nx, r.ny)
  return true
end

-- 目标在别的地图：箭头指向路线上的下一个点（路口、飞行点、码头……）
local function arrowByRoute(mapID, px, py)
  local r = routeFor(trackedStep.key, trackedStep.points)
  if not r or not r.legs or #r.legs == 0 then return false end
  local final = r.target and (r.target.label or trackedStep.targetName) or trackedStep.targetName or ""
  local finalMap = r.target and TR.mapName(r.target.mapID)
  local finalText = ("最终：%s%s"):format(final, finalMap and ("（" .. finalMap .. "）") or "")
  local k = math.min(1 + (legSkip[trackedStep.key] or 0), #r.legs)
  local leg, nextLeg = r.legs[k], r.legs[k + 1]
  showLegButtons(#r.legs > 1 or next(through) ~= nil)
  if r.tram then
    arrowTex:Hide()
    clearPin()
    arrowName:SetText(r.tram.ride and ("坐地铁去%s：在站台等车，车来了走进车厢站着"):format(r.tram.there)
      or "不用坐车：从你进来的通道走出去")
    arrowInfo:SetText(finalText)
    return true
  end
  if leg.mode == "hearth" then
    arrowTex:Hide()
    clearPin()
    arrowName:SetText("现在用炉石回" .. leg.node.inn.name)
    arrowInfo:SetText(finalText)
    return true
  end
  local node = leg.node
  local _, swx, swy = TR.world(mapID, px, py)
  if not swx or not node.wx then return false end
  local dn, dw = node.wx - swx, node.wy - swy
  local d = math.sqrt(dn * dn + dw * dw)
  -- 已经走到两张地图交界的路口了：别再说“往北走 0 码”，直接指向下一段
  if d < 25 and node.kind == "link" and nextLeg and nextLeg.node and nextLeg.node.wx and nextLeg.mode == "walk" then
    -- 记下：这个路口你已经走到了。之后算路线就从路口那一边开始，不会再让你往回走
    if k == 1 and not through[node.link] then
      through[node.link] = { at = GetTime(), wx = node.wx, wy = node.wy }
      routeCache = {}
      dirty = true
    end
    local n2 = nextLeg.node
    local dn2, dw2 = n2.wx - swx, n2.wy - swy
    pointArrow(dn2, dw2)
    clearPin()
    local L = node.link
    local enter = (leg.zone == L.a) and L.b or L.a
    arrowName:SetText("到路口了：接着往前走，进入" .. (TR.mapName(enter) or "下一张地图"))
    arrowInfo:SetText(("%d 码 · %s"):format(math.floor(math.sqrt(dn2 * dn2 + dw2 * dw2)), finalText))
    return true
  end
  if d < 15 and nextLeg and nextLeg.mode ~= "walk" then
    arrowTex:Hide()
    arrowName:SetText(stripNum(TR.legText(nextLeg, playerLevel(), false)))
    arrowInfo:SetText(finalText)
    return true
  end
  local mx, my = TR.toMap(node.cont, node.wx, node.wy, mapID)
  local usedPath = false
  if d > 12 and mx and mx > 0 and mx < 1 and my > 0 and my < 1 then
    local pr = pathTo(mapID, px, py, mx, my)
    if pr then
      local nwx, nwy = worldPos(mapID, pr.nx, pr.ny)
      local pwx, pwy = worldPos(mapID, px, py)
      if nwx and pwx then pointArrow(nwx - pwx, nwy - pwy); usedPath = pr end
    end
  end
  if not usedPath then pointArrow(dn, dw) end
  local label
  if node.kind == "link" then
    local L = node.link
    local enter = (leg.zone == L.a) and L.b or L.a
    label = "先去：往" .. (TR.mapName(enter) or "下一张地图") .. "的路口"
  elseif node.kind == "fly" then label = "先去：" .. (node.name or "") .. " 飞行管理员"
  elseif node.kind == "port" then label = "先去：" .. (node.tr.kind == "boat" and "码头" or "地铁入口")
  elseif node.kind == "inn" then label = "先去：" .. node.inn.name .. "旅店"
  else label = final end
  arrowName:SetText(label)
  if usedPath then
    arrowInfo:SetText(("沿路走：下一个拐点 %d 码 · %s"):format(math.floor(usedPath.nextDist), finalText))
    setPin(mapID, usedPath.nx, usedPath.ny)
  else
    arrowInfo:SetText(("%d 码 · %s"):format(math.floor(d), finalText))
    setPin(mapID, mx, my)
  end
  return true
end

local viaPassed = {} -- [D.hiddenSpots 的一项] = 走到楼梯口的时间
local function updateArrow()
  showLegButtons(false)
  if not trackedStep or not arrowRow:IsShown() then clearPin() return end
  local points = trackedStep.points
  local mapID, px, py = playerMap()
  local best, bestD, otherMap
  if mapID and px and py then
    local pwx, pwy = worldPos(mapID, px, py)
    for _, p in ipairs(points) do
      if p.mapID == mapID then
        local d
        if pwx and p.wx then
          local dn, dw = p.wx - pwx, p.wy - pwy
          d = dn * dn + dw * dw
          if not bestD or d < bestD then best, bestD = { p = p, dn = dn, dw = dw, yards = true }, d end
        else
          local dx, dy = (p.x - px) * 1.5, (p.y - py)
          d = dx * dx + dy * dy
          if not bestD or d < bestD then best, bestD = { p = p, dn = -dy, dw = -dx }, d end
        end
      else
        otherMap = otherMap or p.mapID
      end
    end
  end

  local hs = best and hiddenSpot(mapID, best.p.x, best.p.y)
  if hs and hs.via and best.yards and math.sqrt(bestD) < 15 then viaPassed[hs] = GetTime() end -- 已经到跟前了
  if hs and hs.via and px then
    local vx, vy = hs.via.x / 100, hs.via.y / 100
    local pwx, pwy = worldPos(mapID, px, py)
    local vwx, vwy = worldPos(mapID, vx, vy)
    local cwx, cwy = worldPos(mapID, hs.x / 100, hs.y / 100)
    if pwx and vwx then
      local dv = math.sqrt((vwx - pwx) ^ 2 + (vwy - pwy) ^ 2)
      local dc = math.sqrt((cwx - pwx) ^ 2 + (cwy - pwy) ^ 2)
      if dv < 10 then viaPassed[hs] = GetTime() end
      if viaPassed[hs] and dv > (hs.resetFar or 130) and dc > 60 then viaPassed[hs] = nil end -- 走远了（回到地面别处了）
      if viaPassed[hs] and GetTime() - viaPassed[hs] > 1800 then viaPassed[hs] = nil end
      if not viaPassed[hs] then
        local name = hs.viaName or ("先去下楼梯的地方（" .. (best.p.label or trackedStep.targetName or "目标") .. " 在地下）")
        if not (dv > 12 and arrowAlongPath(mapID, px, py, vx, vy, name)) then
          pointArrow(vwx - pwx, vwy - pwy)
          arrowName:SetText(name)
          arrowInfo:SetText(("%d 码  (%.0f, %.0f)  %s"):format(math.floor(dv), hs.via.x, hs.via.y, hs.viaHint or "到了往左拐下楼梯"))
          setPin(mapID, vx, vy)
        end
        return
      end
    end
  end
  if best then
    local p = best.p
    arrowName:SetText(p.label or trackedStep.targetName or trackedStep.title)
    if hs and viaPassed[hs] then
      arrowName:SetText((p.label or trackedStep.targetName or trackedStep.title) .. "（" .. (hs.afterHint or "下楼梯以后一直往下走") .. "）")
    end
    local dist = best.yards and math.sqrt(bestD) or nil
    local coords = ("%.0f, %.0f"):format(p.x * 100, p.y * 100)
    if dist and dist < 12 then
      arrowTex:Hide()
      clearPin()
      -- 地图坐标没有高度：人可能在楼上、楼下
      local floorHint = ""
      if hs and hs.note and not hs.via then
        floorHint = "  |cffff9a2e" .. hs.note .. "|r"
      elseif select(2, pcall(function() return IsIndoors and IsIndoors() and true or false end)) == true then
        floorHint = "  |cffffd100没看到人？可能在楼上或楼下|r"
      end
      arrowInfo:SetText("|cff40ff40就在你旁边|r  (" .. coords .. ")" .. floorHint)
    elseif hs and hs.note and not hs.via and dist and dist < 40 then
      -- 快到了，人在楼上：直接指过去，并写上怎么上楼
      pointArrow(best.dn, best.dw)
      arrowInfo:SetText(("%d 码  (%s)  |cffff9a2e%s|r"):format(math.floor(dist), coords, hs.note))
      setPin(p.mapID, p.x, p.y)
    elseif dist and dist > 12 and not (hs and hs.via) and arrowAlongPath(mapID, px, py, p.x, p.y, p.label or trackedStep.targetName or trackedStep.title) then
      -- 沿路走
    else
      pointArrow(best.dn, best.dw)
      arrowInfo:SetText(dist and ("%d 码  (%s)"):format(math.floor(dist), coords) or ("坐标 " .. coords))
      setPin(p.mapID, p.x, p.y)
    end
  elseif not otherMap and not best and points and points[1] and not px then
    otherMap = points[1].mapID -- 读不到位置（比如在地铁里）
  end
  if best then
    -- 上面已经处理
  elseif otherMap and TR and (px or inTram(mapID)) and arrowByRoute(mapID, px, py) then
    -- 已经按路线指好了
  else
    arrowTex:Hide()
    clearPin()
    arrowName:SetText(trackedStep.targetName or trackedStep.title)
    local name = otherMap and mapName(otherMap)
    arrowInfo:SetText(name and ("在别的地图：" .. name) or "这张地图上没有，按 M 看地图")
  end
end

---------------------------------------------------------------------------
-- 任务物品按钮：要“使用”某个物品的任务（装水样、插旗子……），窗口左边出现一个按钮，点一下就用
-- 战斗中不能换按钮（游戏规定），打完自动更新
---------------------------------------------------------------------------
local itemBtn
local function makeItemButton()
  if itemBtn then return itemBtn end
  local b = CreateFrame("Button", "StepGuideItemButton", UIParent, "SecureActionButtonTemplate")
  b:SetSize(40, 40)
  b:SetFrameStrata("MEDIUM")
  b:SetClampedToScreen(true)
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetAttribute("type", "item")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.25)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
  b.label:SetWidth(90)
  b.label:SetText("任务物品")
  b:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if self.link then pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) end
    GameTooltip:AddLine("|cff40ff40下一步：点一下就用这个任务物品（要站在任务说的地方）|r")
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  b:Hide()
  itemBtn = b
  return b
end

local wantItem -- 打完仗再更新
updateItemButton = function()
  if InCombatLockdown and InCombatLockdown() then wantItem = true return end
  wantItem = false
  local pick
  if trackedStep and trackedStep.item then pick = trackedStep.item end
  if not pick then
    local curMap = playerMap()
    for _, s in ipairs(steps) do
      if s.item and s.points then
        for _, p in ipairs(s.points) do if p.mapID == curMap then pick = s.item break end end
      end
      if pick then break end
    end
  end
  if not pick then
    for _, s in ipairs(steps) do if s.item then pick = s.item break end end
  end
  local ok = pcall(function()
    local b = makeItemButton()
    if not pick or not SG:IsShown() then b:Hide() return end
    if b.itemID ~= pick.id then
      b:SetAttribute("item", "item:" .. pick.id)
      b.itemID, b.link = pick.id, pick.link
      b.icon:SetTexture(pick.icon or 134400)
      b.label:SetText(pick.name or "任务物品")
    end
    local left, top = SG:GetLeft(), SG:GetTop()
    if left and top then
      b:ClearAllPoints()
      b:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", left - 6, top - 26)
    end
    b:Show()
  end)
  if not ok and db then db.lastError = "itembutton" end
end

---------------------------------------------------------------------------
-- 顺路提醒：路过能交任务的人时喊你一声；离开一张地图时，提醒还有没交的任务
---------------------------------------------------------------------------
local alerted = {}
local lastMapID, lastMapName

local function shout(msg)
  print("|cff40ff40下一步|r " .. msg)
  if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(msg, 0.3, 1, 0.3) end
  if PlaySound and SOUNDKIT and SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 then pcall(PlaySound, SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01) end
end

local function questOf(step) return (step.title or ""):match("《(.-)》") or step.title end

local function checkNearby()
  local mapID = playerMap()
  -- 换地图了：看看刚离开的那张地图上有没有没交的任务
  if mapID and lastMapID and mapID ~= lastMapID then
    local left = {}
    for _, st in ipairs(steps) do
      if type(st.key) == "string" and st.key:find("^turnin%d") and st.points then
        local onOld, onNew = false, false
        for _, p in ipairs(st.points) do
          if p.mapID == lastMapID then onOld = true elseif p.mapID == mapID then onNew = true end
        end
        if onOld and not onNew then left[#left + 1] = "《" .. questOf(st) .. "》（交给 " .. (st.targetName or "?") .. "）" end
      end
    end
    if #left > 0 then
      shout(("你离开了%s，但那里还有任务可以交：%s。现在回去最近，别以后再专门跑一趟"):format(
        lastMapName or "上一张地图", table.concat(left, "、")))
    end
  end
  -- 进了比你高很多级的地图：提醒一句
  if mapID and mapID ~= lastMapID and TR and D.zoneLevels then
    local z = TR.zoneOf(mapID)
    local lv = D.zoneLevels[z]
    if lv and lv[1] > playerLevel() + 3 and not alerted["zone" .. z] then
      alerted["zone" .. z] = true
      shout(("小心：%s 是 %d-%d 级的地方，你才 %d 级。这里的怪会主动打你，沿大路走，别离开路"):format(
        mapName(z) or "这里", lv[1], lv[2], playerLevel()))
    end
  end
  if mapID then lastMapID, lastMapName = mapID, mapName(mapID) end

  -- 路过还没开的飞行点
  for _, st in ipairs(steps) do
    if st.flight and st.points and not alerted[st.key] then
      local d = distanceTo(st.points[1])
      if d and d < 100 then
        alerted[st.key] = true
        shout(("旁边就是飞行管理员（%d 码），这个飞行点你还没开：过去右键跟他说句话就开通了"):format(math.floor(d)))
      end
    end
  end

  -- 路过交任务的人（同一个人的任务合成一句）
  local near, order = {}, {}
  for _, st in ipairs(steps) do
    if type(st.key) == "string" and st.key:find("^turnin%d") and st.points then
      local best
      for _, p in ipairs(st.points) do
        local d = distanceTo(p)
        if d and (not best or d < best) then best = d end
      end
      if best and best < 60 and not alerted[st.key] then
        alerted[st.key] = true
        local who = st.targetName or "交任务的人"
        if not near[who] then near[who] = { d = best, quests = {}, key = st.key }; order[#order + 1] = who end
        table.insert(near[who].quests, "《" .. questOf(st) .. "》")
      elseif best and best > 150 then
        alerted[st.key] = nil
      end
    end
  end
  for _, who in ipairs(order) do
    local n = near[who]
    trackedKey = n.key
    dirty = true
    shout(("顺路：%s 就在附近（%d 码），可以交 %s。箭头已经指向他"):format(who, math.floor(n.d), table.concat(n.quests, "、")))
  end
end

local accRefresh, accArrow, accForce = 0, 0, 0
local accNear = 0
local accTrail = 0
SG:SetScript("OnUpdate", function(_, elapsed)
  accRefresh = accRefresh + elapsed
  accArrow = accArrow + elapsed
  accForce = accForce + elapsed
  if accForce > 5 then accForce = 0; dirty = true end
  if dirty and accRefresh > 0.4 then
    accRefresh = 0
    refresh()
  end
  if accArrow > 0.08 then
    accArrow = 0
    local ok = pcall(updateArrow)
    if not ok then arrowTex:Hide() end
  end
  accTrail = accTrail + elapsed
  if accTrail > 0.5 and ns.Paths and db then
    accTrail = 0
    local mapID, x, y = playerMap()
    local skip = (UnitOnTaxi and UnitOnTaxi("player")) or (IsFlying and IsFlying()) or false
    pcall(ns.Paths.sample, mapID, x, y, playerZ(), skip)
    -- 走路跨过两张地图的交界：记下真正的路口（飞行、炉石、传送都是一下跳很远，不算）
    if TR and TR.noteCrossing and mapID and x and not skip then
      local zone = TR.zoneOf(mapID)
      local cont, wx, wy = TR.world(mapID, x, y)
      if wx then
        if lastSpot and lastSpot.zone ~= zone and lastSpot.cont == cont then
          local d = math.sqrt((wx - lastSpot.wx) ^ 2 + (wy - lastSpot.wy) ^ 2)
          if d < 60 and TR.noteCrossing(lastSpot.zone, zone, (wx + lastSpot.wx) / 2, (wy + lastSpot.wy) / 2, cont) then
            routeCache = {}
          end
        end
        lastSpot = { zone = zone, wx = wx, wy = wy, cont = cont }
      end
    elseif skip then
      lastSpot = nil
    end
  end
  accNear = accNear + elapsed
  if accNear > 2 then
    accNear = 0
    local ok, err = pcall(checkNearby)
    if not ok and db then db.lastError = "nearby: " .. tostring(err) end
  end
end)

---------------------------------------------------------------------------
-- 事件
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local function reg(name) pcall(ev.RegisterEvent, ev, name) end

ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    StepGuideDB = StepGuideDB or {}
    db = StepGuideDB
    if db.trainedLevel == nil then
      local lv = playerLevel()
      db.trainedLevel = (lv % 2 == 0) and (lv - 2) or (lv - 1)
    end
    if db.x and db.y then
      SG:ClearAllPoints()
      SG:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
    end
    if db.width then applyWidth(db.width); SG:SetWidth(WIDTH) end
    -- 每次 /reload 或登录都打开（以前点了 X 会一直关着，你还以为它不见了）。X 只关到下一次 /reload
    db.hidden = nil
    SG:Show()

    for _, name in ipairs({
      "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED",
      "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "BAG_UPDATE", "UPDATE_INVENTORY_DURABILITY",
      "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "CHARACTER_POINTS_CHANGED", "TRAIT_CONFIG_UPDATED",
      "TRAIT_TREE_CURRENCY_INFO_UPDATED", "PLAYER_TALENT_UPDATE", "TRAINER_SHOW", "TRAINER_CLOSED",
      "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST",
      "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "HEARTHSTONE_BOUND", "PLAYER_REGEN_ENABLED",
      "DYNAMIC_GOSSIP_POI_UPDATED",
    }) do reg(name) end
    if TR then TR.db = db; pcall(TR.warmup) end
    if ns.Paths then ns.Paths.db = db end

    if Questie and Questie.API and Questie.API.RegisterOnReady then
      pcall(Questie.API.RegisterOnReady, function()
        questieCache = {}; vendorCache = {}; dirty = true
        C_Timer.After(5, buildNpcIndex)
      end)
    end
    -- 鼠标放到 Questie 地图图标上时，记住这个图标；关掉地图后在“下一步”窗口里点一下就能去
    -- （不用在地图上点：这个版本里带 Alt 点图标会把地图缩小，不可靠）
    if QuestieLoader then
      pcall(function()
        local MIT = QuestieLoader:ImportModule("MapIconTooltip")
        hooksecurefunc(MIT, "ShowOnTooltip", function(icon, tooltip, owner)
          if owner or type(icon) ~= "table" or not icon.UiMapID or not icon.x or type(icon.data) ~= "table" then return end
          local d = icon.data
          lastHovered = { UiMapID = icon.UiMapID, x = icon.x, y = icon.y, at = GetTime(),
                          data = { Type = d.Type, Id = d.Id, Name = d.Name } }
          dirty = true
          if tooltip and tooltip.AddLine then
            tooltip:AddLine("|cff40ff40下一步：关掉地图后，点左上角“下一步”窗口第一条，箭头带你过来|r")
            tooltip:Show()
          end
        end)
      end)
    end
    dirty = true
    return
  end
  if not db then return end
  if event == "DYNAMIC_GOSSIP_POI_UPDATED" then
    -- 问卫兵路时，卫兵会在地图上标一个点：直接把箭头指过去，并记下来（比如地铁入口）
    local mapID = playerMap()
    local id = mapID and C_GossipInfo and C_GossipInfo.GetPoiForUiMapID and try(C_GossipInfo.GetPoiForUiMapID, mapID)
    local info = id and C_GossipInfo.GetPoiInfo and try(C_GossipInfo.GetPoiInfo, mapID, id)
    if type(info) == "table" and info.position then
      local x, y = info.position.x, info.position.y
      if info.position.GetXY then x, y = info.position:GetXY() end
      if x and y then
        local name = info.name or "卫兵指的地方"
        db.guardPOI = db.guardPOI or {}
        db.guardPOI[mapID] = db.guardPOI[mapID] or {}
        db.guardPOI[mapID][name] = { x = x, y = y }
        if TR and TR.resetPorts then TR.resetPorts(); routeCache = {} end
        setGoTarget(name, { makePoint(mapID, x, y, name) }, "卫兵告诉你的地方：跟着箭头走")
      end
    end
  end
  if event == "TAXIMAP_OPENED" then
    if TR then pcall(TR.recordTaxi); routeCache = {} end
  elseif event == "TAXIMAP_CLOSED" then
    if TR then TR.resetFlights(); routeCache = {} end
  elseif event == "HEARTHSTONE_BOUND" then
    routeCache = {}
  elseif event == "PLAYER_REGEN_ENABLED" then
    if wantItem then updateItemButton() end
  end
  if event == "TRAINER_SHOW" then
    local trade = IsTradeskillTrainer and try(IsTradeskillTrainer)
    atTrainer = not trade
  elseif event == "TRAINER_CLOSED" then
    if atTrainer then db.trainedLevel = playerLevel() end
    atTrainer = false
  end
  dirty = true
end)

SG:SetScript("OnShow", function() dirty = true end)
SG:Hide()

-- 右边 Questie 的任务列表：只展开你在的这张地图（和箭头指着的那个任务所在的地图），别的收成一行
-- 换地图时整理一次；接了新地图的任务时只收新冒出来的那一组；你自己展开的不会马上又被收起来
function ns.foldQuestieZones(force)
  if not (db and Questie and Questie.db and Questie.db.char and Questie.db.char.collapsedZones) then return end
  local cz = Questie.db.char.collapsedZones
  db.sgCollapsed = db.sgCollapsed or {}
  db.sgSeen = db.sgSeen or {}
  local mine, seen = db.sgCollapsed, db.sgSeen
  local keep = {}
  local zone = GetRealZoneText and GetRealZoneText()
  if zone and zone ~= "" then keep[zone] = true end
  local ok, quests = pcall(readQuests)
  local headers = {}
  if ok and type(quests) == "table" then
    for _, q in ipairs(quests) do
      if q.header and q.header ~= "" then
        headers[q.header] = true
        if trackedStep and trackedStep.questID == q.id then keep[q.header] = true end
      end
    end
  end
  local changed = false
  if db.questieAllZones then
    for name in pairs(mine) do if cz[name] then cz[name] = nil; changed = true end end
    db.sgCollapsed = {}
  else
    for name in pairs(headers) do
      if keep[name] then
        if mine[name] and cz[name] then cz[name] = nil; changed = true end
        mine[name] = nil
      elseif (force or not seen[name]) and not cz[name] then
        cz[name] = true; mine[name] = true; changed = true
      end
      seen[name] = true
    end
  end
  if changed and QuestieLoader then
    pcall(function() QuestieLoader:ImportModule("QuestieTracker"):Update() end)
  end
end
do
  local folder = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "QUEST_ACCEPTED" }) do pcall(folder.RegisterEvent, folder, e) end
  folder:SetScript("OnEvent", function(_, e)
    local force = (e ~= "QUEST_ACCEPTED")
    C_Timer.After(e == "PLAYER_ENTERING_WORLD" and 4 or 1, function() pcall(ns.foldQuestieZones, force) end)
  end)
end

---------------------------------------------------------------------------
-- 命令：/step 开关，/step reset 复位，/step debug 自检
---------------------------------------------------------------------------
-- 给 /ask 用：把现在的情况整理成一张表，存进存档；电脑上的小助手读它，再去问 Claude
local function plain(v)
  if v == nil then return nil end
  local ok, sec = pcall(function() return issecretvalue and issecretvalue(v) end)
  if ok and sec then return nil end
  return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end
function ns.askContext()
  local mapID, x, y = playerMap()
  local ctx = {
    level = playerLevel(), class = playerClass(),
    zone = plain(GetRealZoneText and GetRealZoneText()), subzone = plain(GetSubZoneText and GetSubZoneText()),
    map = mapID and plain(mapName(mapID)), mapID = mapID,
    x = x and math.floor(x * 1000) / 10, y = y and math.floor(y * 1000) / 10,
    money = plain(GetMoney and GetMoney()), hearth = plain(GetBindLocation and GetBindLocation()),
  }
  local okXP, xp, xpMax = pcall(function() return UnitXP("player"), UnitXPMax("player") end)
  if okXP then ctx.xp, ctx.xpMax = plain(xp), plain(xpMax) end
  ctx.arrow = (plain(arrowName:GetText()) or "") .. " | " .. (plain(arrowInfo:GetText()) or "")
  if trackedStep then
    ctx.tracked = { title = plain(trackedStep.title), target = plain(trackedStep.targetName) }
  end
  ctx.steps = {}
  for i = 1, math.min(#steps, 10) do
    local st = steps[i]
    local e = { title = plain(st.title) }
    if st.lines then
      e.lines = {}
      for j = 1, math.min(#st.lines, 8) do e.lines[j] = plain(st.lines[j]) end
    end
    ctx.steps[i] = e
  end
  ctx.quests = {}
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries then
    for i = 1, (try(C_QuestLog.GetNumQuestLogEntries) or 0) do
      local info = try(C_QuestLog.GetInfo, i)
      if info and not info.isHeader and info.questID and #ctx.quests < 30 then
        local q = { title = plain(info.title), level = info.level, done = try(C_QuestLog.IsComplete, info.questID) and true or false }
        local objs = try(C_QuestLog.GetQuestObjectives, info.questID)
        if type(objs) == "table" then
          q.obj = {}
          for _, o in ipairs(objs) do q.obj[#q.obj + 1] = plain(o.text) end
        end
        ctx.quests[#ctx.quests + 1] = q
      end
    end
  end
  if TR then
    ctx.flights = {}
    for _, n in ipairs(TR.flights()) do if n.known then ctx.flights[#ctx.flights + 1] = plain(n.name) end end
  end
  return ctx
end

-- 地图（M）上 Questie 画的任务图标：调小一点，位置更准。p = 相对 Questie 默认大小的比例（0.6 = 六成）
local QUESTIE_DEFAULT_SCALE = 0.6
-- 游戏自己的任务图标（按 M 看到的带圆圈的“?”、表示任务进行中的“…”、黄色“!”）：
-- 每次游戏算图标大小时，再乘上你选的比例。Questie 设成“用游戏自带图标”时，地图上画的就是这些
local function pinFactor() return (db and db.mapPinScale) or 1 end
-- 目标标记（地图上的目标标记、地图边上指方向的三角、游戏画面里的目标图标和三角）：默认缩到一半
local function markFactor() return (db and db.markScale) or 0.5 end
-- 旅店、信箱、狮鹫管理员这些“城里的人和东西”的图标：默认放大到 1.6 倍
local function townFactor() return (db and db.townScale) or 1.6 end
local function shrinkPin(pin, kind)
  local f = (kind == "mark") and markFactor() or (kind == "town") and townFactor() or pinFactor()
  if f == 1 or not (pin and pin.GetScale and pin.SetScale) then return end
  -- 只在游戏这次真的重新设了大小时才乘（不然会越乘越小）
  local setByGame = (pin.startScale and pin.endScale) or not (pin.IsIgnoringGlobalPinScale and pin:IsIgnoringGlobalPinScale())
  if not setByGame then return end
  local cur = pin:GetScale()
  if pin.__sgShrunk and math.abs(cur - pin.__sgShrunk) < 1e-6 then return end -- 这一次已经缩过了
  pin.__sgShrunk = cur * f
  pin:SetScale(pin.__sgShrunk)
  if pin.ApplyCurrentPosition then pin:ApplyCurrentPosition() end
end
local PIN_TEMPLATES = { QuestPinTemplate = "quest", QuestOfferPinTemplate = "quest",
                        WaypointLocationPinTemplate = "mark", SuperTrackWaypointPinTemplate = "mark",
                        FlightPointPinTemplate = "town" }
local pinHooked = {}
local function hookMapPins()
  for name, kind in pairs({ QuestPinMixin = "quest", QuestOfferPinMixin = "quest",
                            WaypointLocationPinMixin = "mark", SuperTrackWaypointPinMixin = "mark",
                            FlightPointPinMixin = "town" }) do
    local m = _G[name]
    if type(m) == "table" and not pinHooked[name] and m.ApplyCurrentScale then
      hooksecurefunc(m, "ApplyCurrentScale", function(pin) pcall(shrinkPin, pin, kind) end)
      pinHooked[name] = true
    end
  end
  -- 游戏画面里的目标图标（带距离的那个）和目标在屏幕外时指方向的三角
  local F = _G.SuperTrackedFrame
  if F and F.UpdateIcon and F.Icon and not pinHooked.SuperTrackedFrame then
    hooksecurefunc(F, "UpdateIcon", function(self)
      pcall(function()
        local f = markFactor()
        local w, h = self.Icon:GetSize()
        if w and w > 0 then self.Icon:SetSize(w * f, h * f) end
        if self.Arrow then
          self.__sgArrowW = self.__sgArrowW or select(1, self.Arrow:GetSize())
          self.__sgArrowH = self.__sgArrowH or select(2, self.Arrow:GetSize())
          if self.__sgArrowW and self.__sgArrowW > 0 then self.Arrow:SetSize(self.__sgArrowW * f, self.__sgArrowH * f) end
        end
        if self.UpdateIconSize then self:UpdateIconSize() end
      end)
    end)
    pinHooked.SuperTrackedFrame = true
    pcall(F.UpdateIcon, F)
  end
end
-- 地图上代表你自己的那个三角（游戏默认 27）：跟着 /step mark 一起缩
local function meFactor() return (db and (db.meScale or db.markScale)) or 0.6 end
local function applyPlayerArrow()
  if not (WorldMapFrame and type(WorldMapFrame.dataProviders) == "table") then return end
  for dp in pairs(WorldMapFrame.dataProviders) do
    if type(dp) == "table" and dp.SetUnitPinSize and dp.GetUnitPinSizesTable then
      local sizes = dp:GetUnitPinSizesTable()
      dp.__sgBase = dp.__sgBase or (sizes and sizes.player) or 27
      pcall(dp.SetUnitPinSize, dp, "player", dp.__sgBase * meFactor())
      if dp.pin and dp.pin.SynchronizePinSizes then pcall(dp.pin.SynchronizePinSizes, dp.pin) end
    end
  end
end

local function refreshMapPins()
  if WorldMapFrame and WorldMapFrame.ExecuteOnAllPins then
    pcall(WorldMapFrame.ExecuteOnAllPins, WorldMapFrame, function(pin)
      -- 在挂钩之前就已经建好的图标：单独挂上
      local kind = PIN_TEMPLATES[pin.pinTemplate or ""]
      if kind and not pin.__sgHooked and pin.ApplyCurrentScale then
        hooksecurefunc(pin, "ApplyCurrentScale", function(p) pcall(shrinkPin, p, kind) end)
        pin.__sgHooked = true
      end
      if pin.ApplyCurrentScale then pin:ApplyCurrentScale() end
    end)
  end
end
local mapShowHooked = false
local pinWatcher = CreateFrame("Frame")
pinWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
pinWatcher:RegisterEvent("ADDON_LOADED")
pinWatcher:SetScript("OnEvent", function()
  pcall(hookMapPins)
  if WorldMapFrame and not mapShowHooked and WorldMapFrame.HookScript then
    WorldMapFrame:HookScript("OnShow", function() C_Timer.After(0, function() refreshMapPins(); pcall(applyPlayerArrow) end) end)
    mapShowHooked = true
  end
end)

local function setMarks(p)
  p = math.max(0.2, math.min(tonumber(p) or 1, 2))
  if db then db.markScale = p; db.meScale = p end
  refreshMapPins()
  pcall(applyPlayerArrow)
  local F = _G.SuperTrackedFrame
  if F and F.UpdateIcon then pcall(F.UpdateIcon, F) end
end
local function setQuestieIcons(p)
  p = math.max(0.2, math.min(tonumber(p) or 1, 2))
  if db then db.mapPinScale = p end
  refreshMapPins()
  local Q = _G.Questie
  if not (Q and Q.db and Q.db.profile) then return true end
  Q.db.profile.globalScale = QUESTIE_DEFAULT_SCALE * p
  local ok, QM = pcall(function() return QuestieLoader:ImportModule("QuestieMap") end)
  if ok and QM and QM.RescaleIcons then pcall(QM.RescaleIcons, QM) end
  db.questieIconScale = p
  return true
end
-- 旅店、信箱、狮鹫管理员（Questie 画的“城里的人”）和游戏自己的飞行点图标
local function setTownIcons(p)
  p = math.max(0.3, math.min(tonumber(p) or 1, 3))
  if db then db.townScale = p end
  refreshMapPins()
  local Q = _G.Questie
  if not (Q and Q.db and Q.db.profile) then return false end
  Q.db.profile.globalTownsfolkScale = QUESTIE_DEFAULT_SCALE * p
  local ok, QM = pcall(function() return QuestieLoader:ImportModule("QuestieMap") end)
  if ok and QM and QM.RescaleIcons then pcall(QM.RescaleIcons, QM) end
  return true
end
-- 只在第一次装上这个版本时调一次（之后你在 Questie 设置里或用 /step icons 改，都不会被改回去）
local function tuneQuestieIconsOnce(tries)
  if not db then return end
  local Q = _G.Questie
  if not (Q and Q.db and Q.db.profile) then
    if (tries or 0) < 10 then C_Timer.After(3, function() tuneQuestieIconsOnce((tries or 0) + 1) end) end
    return
  end
  -- 任务图标（! ?）他说本来不大：一次性改回原来大小；要缩的是目标标记（三角）
  if not db.iconsRestored then setQuestieIcons(1); db.iconsRestored = true end
  -- 旅店、信箱、狮鹫管理员图标：他说太小，一次性放大（之后用 /step town 改）
  if not db.townApplied then setTownIcons(townFactor()); db.townApplied = true end
end
local iconTuner = CreateFrame("Frame")
iconTuner:RegisterEvent("PLAYER_ENTERING_WORLD")
iconTuner:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  C_Timer.After(5, function() pcall(tuneQuestieIconsOnce, 0) end)
end)

SLASH_STEPGUIDE1 = "/step"
SLASH_STEPGUIDE2 = "/sg"
SlashCmdList["STEPGUIDE"] = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  if not db then return end
  local tpct = msg:match("^town%s*(%d+)$")
  if msg == "town" or tpct then
    if tpct then setTownIcons(tonumber(tpct) / 100) end
    print(("|cff40ff40下一步|r 地图上旅店、信箱、狮鹫管理员这些图标，现在是 Questie 原来大小的 %d%%（按 M 看）。想改就输入 /step town 200（30～300，数字越大越大）"):format(math.floor(townFactor() * 100 + 0.5)))
    return
  end
  local mpct = msg:match("^mark%s*(%d+)$")
  if msg == "mark" or mpct then
    if mpct then setMarks(tonumber(mpct) / 100) end
    print(("|cff40ff40下一步|r 地图上代表你自己的三角、目标标记、地图边上指方向的三角，现在是原来大小的 %d%%（按 M 看）。想改就输入 /step mark 40（20～200）"):format(math.floor(markFactor() * 100 + 0.5)))
    return
  end
  local pct = msg:match("^icons?%s*(%d+)$")
  if msg == "icons" or msg == "icon" or pct then
    if pct then
      if setQuestieIcons(tonumber(pct) / 100) then
        print(("|cff40ff40下一步|r 地图上的任务图标改成原来大小的 %d%%（按 M 看）"):format(math.floor(pinFactor() * 100 + 0.5)))
      else
        print("|cff40ff40下一步|r 改不了图标大小")
      end
    else
      print(("|cff40ff40下一步|r 地图任务图标现在是原来大小的 %d%%。想改就输入 /step icons 50（数字越小图标越小，20～200）"):format(math.floor(pinFactor() * 100 + 0.5)))
    end
    return
  end
  if msg == "trail" or msg == "trail clear" or msg == "paths" then
    local mapID = playerMap()
    if not (ns.Paths and mapID) then return end
    if msg == "trail clear" then
      if db.trails then db.trails[mapID] = nil end
      ns.Paths.reset(mapID)
      print("|cff40ff40下一步|r 已清掉这张地图上记下的路")
      return
    end
    if msg == "paths" then
      db.paths = (db.paths == false) and true or false
      print("|cff40ff40下一步|r 沿路走：" .. (db.paths == false and "关（箭头直接指终点）" or "开"))
      return
    end
    local st = ns.Paths.stats(mapID)
    local z = playerZ()
    local out = {
      ("这张地图（%s）：你走过的点 %d 个、连线 %d 条；卫兵巡逻路线 %d 条；%s"):format(mapName(mapID) or mapID,
        st.trailNodes, st.trailEdges, st.patrolLines, st.city and "是主城" or "不是主城（只用你走过的路）"),
      ("游戏%s告诉插件高度%s"):format(z and "会" or "不会", z and ("（现在 %.1f），能分清楼上楼下"):format(z) or "，楼上楼下只能靠你走过的路来分"),
    }
    db.trailDebug = out
    for _, l in ipairs(out) do print("|cff40ff40下一步|r " .. l) end
    return
  end
  if msg == "详细" or msg == "detail" or msg == "简洁" or msg == "simple" then
    if msg == "详细" or msg == "detail" then db.detail = not db.detail else db.detail = nil end
    print("|cff40ff40下一步|r " .. (db.detail and "详细模式：每条都写全（输入 /step 简洁 改回来）"
      or "简洁模式：只有箭头指着的那条写全，别的鼠标停上去看（输入 /step 详细 看全部）"))
    dirty = true
    return
  end
  if msg == "任务栏" or msg == "tracker" then
    db.questieAllZones = not db.questieAllZones
    if ns.foldQuestieZones then pcall(ns.foldQuestieZones, true) end
    print("|cff40ff40下一步|r 右边 Questie 的任务列表：" .. (db.questieAllZones and "所有地图都展开（输入 /step 任务栏 改回只展开这张地图）"
      or "只展开你在的这张地图，别的地图收成一行（点地图名字可以自己展开）"))
    return
  end
  if msg == "pin" then
    db.pin = (db.pin == false) and true or false
    if db.pin == false then clearPin() end
    print("|cff40ff40下一步|r 屏幕上的目标标记：" .. (db.pin == false and "关" or "开"))
    return
  end
  if msg == "route" then
    local out = {}
    if trackedStep and trackedStep.points then
      local r = routeFor(trackedStep.key, trackedStep.points)
      out[#out + 1] = "跟踪：" .. tostring(trackedStep.title)
      for _, line in ipairs(TR and TR.describe(r, 8) or {}) do out[#out + 1] = "  " .. line end
    end
    if TR then
      local f, known = TR.flights(), 0
      for _, n in ipairs(f) do if n.known then known = known + 1 end end
      out[#out + 1] = ("飞行点：数据里 %d 个，你开过 %d 个"):format(#f, known)
      local h = TR.hearth()
      out[#out + 1] = ("炉石：绑在 %s，%s，%s"):format(tostring(h.bind), h.have and "在背包里" or "不在背包里",
        h.ready and "能用" or ("还要等 %s 秒"):format(tostring(h.left and math.floor(h.left))))
      for _, line in ipairs(TR.linkReport()) do out[#out + 1] = "路口 " .. line end
    end
    db.routeDebug = out
    for _, line in ipairs(out) do print("|cff40ff40下一步|r " .. line) end
    return
  end
  if msg == "clear" then
    goTarget = nil; trackedKey = nil; dirty = true
    print("|cff40ff40下一步|r 已取消前往")
    return
  end
  if msg == "reset" then
    db.x, db.y, db.hidden, db.folded, db.width = nil, nil, nil, nil, nil
    applyWidth(300); SG:SetWidth(WIDTH)
    SG:ClearAllPoints()
    SG:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -240, -150)
    SG:Show()
    dirty = true
  elseif msg == "debug" then
    local t = talentSources()
    local mapID, x, y = playerMap()
    local _, _, _, iface = GetBuildInfo()
    print("|cff40ff40StepGuide|r interface", iface, "Lv", playerLevel(), playerClass())
    print("  talents: char", t.char, "unspent", t.unspent, "traits", t.traits)
    print("  map", mapID, mapName(mapID), x and ("%.3f"):format(x), y and ("%.3f"):format(y),
      "world", worldPos(mapID or 0, x or 0, y or 0))
    print("  facing", GetPlayerFacing and GetPlayerFacing(), "bags", freeBagSlots(), "dur", lowestDurability())
    local ok, q = pcall(readQuests)
    print("  quests", ok and #q or q, "questie", questieReady(), "steps", #steps, "trained", db.trainedLevel)
    print("  api: QL.GetInfo", C_QuestLog and C_QuestLog.GetInfo and 1, "old", GetQuestLogTitle and 1,
      "Container", C_Container and 1, "Traits", C_Traits and 1)
    for _, kind in ipairs({ "any", "repair" }) do
      local pts = vendorPoints(kind) or {}
      local best, bestD
      if mapID and x then
        for _, p in ipairs(pts) do
          local d = ((p.x - x) * 1.5) ^ 2 + (p.y - y) ^ 2
          if not bestD or d < bestD then best, bestD = p, d end
        end
      end
      print("  vendors", kind, #pts, "nearest", best and best.label, best and ("%.0f,%.0f"):format(best.x * 100, best.y * 100))
    end
    if db.lastError then print("  lastError:", db.lastError) end
  else
    if SG:IsShown() then db.hidden = true; SG:Hide() else db.hidden = nil; SG:Show() end
  end
end

-- 打法小抄开着时：换了目标、开打、打完，马上重画（光环那一行是按你点着的怪算的）
;(function()
  local rotWatch = CreateFrame("Frame")
  for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UPDATE_SHAPESHIFT_FORM" }) do
    pcall(rotWatch.RegisterEvent, rotWatch, e)
  end
  rotWatch:SetScript("OnEvent", function(_, event)
    if showRotation then
      dirty = true
      -- 光环推荐每秒算一次；开打后过一会儿（看到怪怎么打人了）再画一次
      if event == "PLAYER_REGEN_DISABLED" and C_Timer then C_Timer.After(4, function() dirty = true end) end
    end
  end)
end)()

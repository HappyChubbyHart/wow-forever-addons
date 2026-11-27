-- StepGuide 带路：要去的地方在别的地图时，算出怎么走（走路过哪个路口、坐飞机、坐地铁坐船、用炉石）。
-- 只算路线、显示提示，不会替你移动、不会替你点飞行管理员。
local ADDON, ns = ...
local D = ns.Data

local T = {}
ns.Travel = T

local RUN_SPEED = 7      -- 跑步每秒大约 7 码
local WINDY = 1.3        -- 路是弯的，直线距离乘一点
local HEARTH_ITEM = 6948

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e = pcall(fn, ...)
  if ok then return a, b, c, d, e end
end

local function xy(v)
  if not v then return end
  if v.GetXY then return v:GetXY() end
  return v.x, v.y
end

---------------------------------------------------------------------------
-- 地图和世界坐标
---------------------------------------------------------------------------
local infoCache = {}
local function mapInfo(mapID)
  if not mapID then return end
  if infoCache[mapID] == nil then
    infoCache[mapID] = (C_Map and try(C_Map.GetMapInfo, mapID)) or false
  end
  return infoCache[mapID] or nil
end

function T.mapName(mapID)
  local i = mapInfo(mapID)
  return i and i.name
end

-- 把小地图（城里的某个区、山洞）换成它所在的大地图
local zoneCache = {}
function T.zoneOf(mapID)
  if not mapID then return end
  if zoneCache[mapID] then return zoneCache[mapID] end
  local m, res = mapID, mapID
  for _ = 1, 6 do
    local i = mapInfo(m)
    if not i then break end
    if i.mapType == 3 then res = m break end           -- 3 = 地区
    if (i.mapType or 9) <= 2 then break end            -- 大陆/世界：不再往上
    m = i.parentMapID
  end
  zoneCache[mapID] = res
  return res
end

local contCache = {}
function T.continentMap(mapID)
  if not mapID then return end
  if contCache[mapID] ~= nil then return contCache[mapID] or nil end
  local m, res = mapID, false
  for _ = 1, 8 do
    local i = mapInfo(m)
    if not i then break end
    if i.mapType == 2 then res = m break end           -- 2 = 大陆
    m = i.parentMapID
  end
  contCache[mapID] = res
  return res or nil
end

-- 地图坐标（0~1）→ 世界坐标。返回 大陆编号, 北, 西
function T.world(mapID, x, y)
  if not (mapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local cont, p = try(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
  local wx, wy = xy(p)
  if not wx then return end
  return cont, wx, wy
end

-- 世界坐标 → 某张地图上的坐标（0~1）
function T.toMap(cont, wx, wy, mapID)
  if not (cont and wx and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return end
  local _, p = try(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(wx, wy), mapID)
  return xy(p)
end

-- 世界上某一点属于哪张地图
local function zoneAt(cont, contMap, wx, wy)
  local x, y = T.toMap(cont, wx, wy, contMap)
  if not x or x < 0 or x > 1 or y < 0 or y > 1 then return end
  local info = try(C_Map.GetMapInfoAtPosition, contMap, x, y)
  return info and info.mapID and T.zoneOf(info.mapID)
end

local function dist(a, b)
  return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
end

-- 一张地图有多大（码²），用来分辨城市小地图和外面的大地图
local areaCache = {}
local function mapArea(z)
  if areaCache[z] == nil then
    local _, n0, w0 = T.world(z, 0, 0)
    local _, n1, w1 = T.world(z, 1, 1)
    areaCache[z] = (n0 and n1) and math.abs((n1 - n0) * (w1 - w0)) or false
  end
  return areaCache[z] or math.huge
end

-- 方向：dn 往北多少，dw 往西多少
function T.dirWord(dn, dw)
  local ang = math.deg(math.atan2(-dw, dn)) -- 0 = 北，90 = 东
  if ang < 0 then ang = ang + 360 end
  local words = { "北", "东北", "东", "东南", "南", "西南", "西", "西北" }
  return words[math.floor((ang + 22.5) / 45) % 8 + 1]
end

---------------------------------------------------------------------------
-- 路口：Data.lua 里的坐标是手填的，第一次用的时候按地图边界校正一次，结果存起来
---------------------------------------------------------------------------
local linkCache = {}
local function linkKey(L) return L.a .. "-" .. L.b end

-- snap = false 时不做校正（校正要查很多次地图，放到登录后慢慢做，见 T.warmup）
local function linkPoint(L, snap)
  if linkCache[L] ~= nil then return linkCache[L] or nil end
  local cont, wx, wy = T.world(L.map, L.x / 100, L.y / 100)
  if not wx then linkCache[L] = false return nil end
  local pt = { kind = "link", link = L, cont = cont, wx = wx, wy = wy, zones = { [L.a] = true, [L.b] = true } }
  -- 你自己走过这个路口：用你真正跨过两张地图的地方，最准
  local cr = T.db and T.db.crossings and T.db.crossings[linkKey(L)]
  if cr and cr.wx and cr.cont == cont then
    pt.wx, pt.wy, pt.crossed = cr.wx, cr.wy, true
    linkCache[L] = pt
    return pt
  end
  local saved = T.db and T.db.linkFix and T.db.linkFix[linkKey(L)]
  -- 自动挪到地图边界的点：挪得太远（≥150 码）多半挪到了山上，不用
  if saved and saved.v == 2 and saved.wx and not L.exact and (saved.moved or 0) >= 0 and (saved.moved or 0) < 150 then
    pt.wx, pt.wy, pt.moved = saved.wx, saved.wy, saved.moved
  elseif saved and saved.v == 2 then
    -- 挪得太远或者是城门：用手填的坐标
  elseif not L.exact and not snap then
    return pt -- 先用手填的坐标，不存
  elseif not L.exact then
    local contMap = T.continentMap(L.map)
    if contMap and C_Map.GetMapInfoAtPosition then
      local function onBorder(x, y)
        local z = zoneAt(cont, contMap, x, y)
        if z ~= L.a and z ~= L.b then return false end
        for k = 0, 3 do
          local a = k * math.pi / 2
          local z2 = zoneAt(cont, contMap, x + 45 * math.cos(a), y + 45 * math.sin(a))
          if (z2 == L.a or z2 == L.b) and z2 ~= z then return true end
        end
        return false
      end
      local found
      for r = 0, 900, 40 do
        local n = (r == 0) and 1 or math.floor(2 * math.pi * r / 40)
        for i = 0, n - 1 do
          local a = 2 * math.pi * i / n
          local x, y = wx + r * math.cos(a), wy + r * math.sin(a)
          if onBorder(x, y) then found = { x, y, r } break end
        end
        if found then break end
      end
      if found then
        pt.wx, pt.wy, pt.moved = found[1], found[2], found[3]
      else
        pt.unverified = true
      end
      if T.db then
        T.db.linkFix = T.db.linkFix or {}
        T.db.linkFix[linkKey(L)] = { v = 2, wx = pt.wx, wy = pt.wy, moved = pt.moved or -1 }
      end
    end
  end
  linkCache[L] = pt
  return pt
end

-- 登录后每 0.3 秒校正一个路口，不卡游戏
-- 你从一张地图走到相邻的另一张（不是飞、不是传送）：记下跨过去的地方，以后带路就用它
function T.noteCrossing(fromZone, toZone, wx, wy, cont)
  if not (T.db and fromZone and toZone and fromZone ~= toZone and wx) then return end
  for _, L in ipairs(D.zoneLinks or {}) do
    if (L.a == fromZone and L.b == toZone) or (L.a == toZone and L.b == fromZone) then
      T.db.crossings = T.db.crossings or {}
      T.db.crossings[linkKey(L)] = { wx = wx, wy = wy, cont = cont }
      linkCache[L] = nil
      return true
    end
  end
end

function T.warmup()
  local list = {}
  for _, L in ipairs(D.zoneLinks or {}) do list[#list + 1] = L end
  local i = 0
  local function step()
    i = i + 1
    local L = list[i]
    if not L then return end
    if not (InCombatLockdown and InCombatLockdown()) then
      pcall(linkPoint, L, true)
    else
      i = i - 1
    end
    C_Timer.After(0.3, step)
  end
  C_Timer.After(3, step)
end

-- 给 /step route 用：每个路口校正了多少
function T.linkReport()
  local out = {}
  for _, tr in ipairs(D.transports or {}) do
    if tr.match then
      local fe, te = T.portEnds(tr)
      out[#out + 1] = ("%s 入口：%s (%.1f, %.1f，%s)；%s (%.1f, %.1f，%s)"):format(tr.kind,
        T.mapName(fe.map) or fe.map, fe.x * 100, fe.y * 100, fe.how, T.mapName(te.map) or te.map, te.x * 100, te.y * 100, te.how)
    end
  end
  for _, L in ipairs(D.zoneLinks or {}) do
    local p = linkCache[L]
    out[#out + 1] = ("%s→%s %s"):format(T.mapName(L.a) or L.a, T.mapName(L.b) or L.b,
      (p == nil and "还没校正") or (p == false and "坐标无效") or (p.crossed and "用你走过的地方") or (L.exact and "定好的点") or
      (p.unverified and "没找到边界") or ("移动了 %d 码"):format(p.moved or 0))
  end
  return out
end

---------------------------------------------------------------------------
-- 飞行点：游戏告诉我们每张地图上的飞行点和你开没开过；
-- 另外在飞行管理员那里打开飞行地图时，把你开过的点记下来（双保险）
---------------------------------------------------------------------------
local flightCache
function T.resetFlights() flightCache = nil end

local function factionCode()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Horde") and 1 or 2
end

function T.flights()
  if flightCache then return flightCache end
  local byID, out = {}, {}
  local want = factionCode()
  local function add(id, name, mapID, x, y, known)
    if not (x and y and x > 0 and x < 1 and y > 0 and y < 1) then return end
    local cont, wx, wy = T.world(mapID, x, y)
    if not wx then return end
    local zone = T.zoneOf(mapID)
    local contMap = T.continentMap(mapID)
    if contMap == mapID and C_Map.GetMapInfoAtPosition then
      zone = zoneAt(cont, contMap, wx, wy) or zone
    end
    local n = byID[id]
    if not n then
      n = { kind = "fly", id = id, name = name, cont = cont, wx = wx, wy = wy, zones = {}, map = zone }
      byID[id] = n
      out[#out + 1] = n
    end
    n.zones[zone] = true
    if known then n.known = true end
  end
  if C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
    for mapID in pairs(D.zoneLevels or {}) do
      local nodes = try(C_TaxiMap.GetTaxiNodesForMap, mapID)
      if type(nodes) == "table" then
        for _, n in ipairs(nodes) do
          if n.faction == 0 or n.faction == want then
            local x, y = xy(n.position)
            -- 这里的 isUndiscovered 在这个客户端不准（没开的点也说开了），
            -- 所以只拿它的位置和名字；开没开过，只信你在飞行管理员那里亲眼看到的（下面的 db.taxi）
            add(n.nodeID, n.name, mapID, x, y, false)
          end
        end
      end
    end
  end
  local seen = T.db and T.db.taxi
  if type(seen) == "table" then
    for id, s in pairs(seen) do
      if type(s) == "table" and s.map then add(id, s.name, s.map, s.x, s.y, true) end
    end
  end
  -- 一个飞行点会同时出现在城市地图和外面那张大地图上（铁炉堡城也画在丹莫罗地图里）。
  -- 只留它真正所在的那一张，不然算路线时会把飞行管理员当成穿过城墙的近路
  for _, n in ipairs(out) do
    local list = {}
    for z in pairs(n.zones) do
      local i = mapInfo(z)
      if not i or (i.mapType or 3) >= 3 then list[#list + 1] = z end -- 去掉大陆
    end
    if #list == 0 then for z in pairs(n.zones) do list[#list + 1] = z end end
    local keep
    -- 名字最可靠：“铁炉堡，丹莫罗”在铁炉堡城里，“瑟银哨塔，灼热峡谷”在灼热峡谷
    local place, region
    if type(n.name) == "string" then place, region = n.name:match("^(.-)%s*[，,]%s*(.+)$") end
    for _, want in ipairs({ place or false, region or false }) do
      if want and not keep then
        for _, z in ipairs(list) do
          if T.mapName(z) == want then keep = z break end
        end
      end
    end
    if not keep then
      for _, z in ipairs(list) do
        if C_Map.IsCityMap and try(C_Map.IsCityMap, z) then keep = z break end
      end
    end
    if not keep and #list > 1 then
      local cm = T.continentMap(list[1])
      local at = cm and C_Map.GetMapInfoAtPosition and zoneAt(n.cont, cm, n.wx, n.wy)
      for _, z in ipairs(list) do if z == at then keep = z end end
    end
    if not keep then
      table.sort(list, function(a, b) return mapArea(a) < mapArea(b) end)
      keep = list[1]
    end
    n.zones = { [keep] = true }
    n.map = keep
  end
  flightCache = out
  return out
end

-- 在飞行管理员那里打开飞行地图时调用：记下开过的点
function T.recordTaxi()
  if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and T.db) then return end
  local mapID = C_Map and try(C_Map.GetBestMapForUnit, "player")
  local contMap = T.continentMap(mapID)
  if not contMap then return end
  local nodes = try(C_TaxiMap.GetAllTaxiNodes, contMap)
  if type(nodes) ~= "table" then return end
  T.db.taxi = T.db.taxi or {}
  for _, n in ipairs(nodes) do
    if n.state == 0 or n.state == 1 then -- 0 = 你站的这个，1 = 开过、能飞
      local x, y = xy(n.position)
      T.db.taxi[n.nodeID] = { name = n.name, map = contMap, x = x, y = y }
    end
  end
  flightCache = nil
end

-- 这张地图上还没开的飞行点
function T.undiscoveredHere(zone)
  local out = {}
  for _, n in ipairs(T.flights()) do
    if not n.known and n.zones[zone] then out[#out + 1] = n end
  end
  return out
end

---------------------------------------------------------------------------
-- 炉石
---------------------------------------------------------------------------
function T.hearth()
  local res = {}
  res.bind = GetBindLocation and try(GetBindLocation)
  local cnt = C_Item and C_Item.GetItemCount and try(C_Item.GetItemCount, HEARTH_ITEM)
  res.have = (tonumber(cnt) or 0) > 0
  if res.have and C_Container and C_Container.GetItemCooldown then
    local ok, left = pcall(function()
      local s, d = C_Container.GetItemCooldown(HEARTH_ITEM)
      if s == 0 then return 0 end
      return math.max(s + d - GetTime(), 0)
    end)
    if ok then res.left = left; res.ready = (left <= 0) end
  end
  if res.bind and D.inns then
    for _, i in ipairs(D.inns) do
      if res.bind == i.name or res.bind:find(i.name, 1, true) or i.name:find(res.bind, 1, true) then res.inn = i break end
    end
  end
  return res
end

---------------------------------------------------------------------------
-- 地铁入口在哪：先问游戏（地图上的连接点、地图图标、卫兵指过的地方），没有再用手填的
---------------------------------------------------------------------------
local function matches(name, pats)
  if type(name) ~= "string" then return false end
  for _, p in ipairs(pats or {}) do if name:find(p, 1, true) then return true end end
  return false
end

local function findOnMap(mapID, pats)
  if C_Map and C_Map.GetMapLinksForMap then
    local links = try(C_Map.GetMapLinksForMap, mapID)
    if type(links) == "table" then
      for _, l in ipairs(links) do
        local name = l.name
        if (not name or name == "") and l.linkedUiMapID then name = T.mapName(l.linkedUiMapID) end
        if matches(name, pats) or (l.linkedUiMapID and matches(T.mapName(l.linkedUiMapID), pats)) then
          local x, y = xy(l.position)
          if x then return x, y, "地图连接" end
        end
      end
    end
  end
  if C_AreaPoiInfo and C_AreaPoiInfo.GetAreaPOIForMap and C_AreaPoiInfo.GetAreaPOIInfo then
    local ids = try(C_AreaPoiInfo.GetAreaPOIForMap, mapID)
    if type(ids) == "table" then
      for _, id in ipairs(ids) do
        local info = try(C_AreaPoiInfo.GetAreaPOIInfo, mapID, id)
        if type(info) == "table" and matches(info.name, pats) then
          local x, y = xy(info.position)
          if x then return x, y, "地图图标" end
        end
      end
    end
  end
  local g = T.db and T.db.guardPOI and T.db.guardPOI[mapID]
  if type(g) == "table" then
    for name, p in pairs(g) do
      if matches(name, pats) and p.x then return p.x, p.y, "卫兵指的路" end
    end
  end
end

local portCache = {}
function T.resetPorts() portCache = {} end
-- 返回 from, to（坐标都是 0~1）和找到的方式
local function portEnds(tr)
  local c = portCache[tr]
  if c then return c.from, c.to end
  local function one(e)
    if tr.match then
      local x, y, how = findOnMap(e.map, tr.match)
      if x then return { map = e.map, x = x, y = y, how = how } end
    end
    return { map = e.map, x = e.x / 100, y = e.y / 100, how = "手填" }
  end
  c = { from = one(tr.from), to = one(tr.to) }
  portCache[tr] = c
  return c.from, c.to
end
T.portEnds = portEnds

---------------------------------------------------------------------------
-- 算路线：从你现在的位置到 targets 里最近的一个
---------------------------------------------------------------------------
local function danger(zone, level)
  local z = D.zoneLevels and D.zoneLevels[zone]
  return z and z[1] > level + 3, z
end

-- targets: { {mapID=, x=0~1, y=0~1, label=}, ... }
-- me: { mapID=, x=, y=, level= }
function T.plan(targets, me)
  if type(targets) ~= "table" or #targets == 0 or not me or not me.mapID or not me.x then return nil end
  local zone = T.zoneOf(me.mapID)
  local scont, swx, swy = T.world(me.mapID, me.x, me.y)
  if not swx then return nil end
  local level = me.level or 1

  local nodes = {}
  local start = { kind = "start", cont = scont, wx = swx, wy = swy, zones = { [zone] = true } }
  -- 已经走到过的路口（me.through）：当成你已经在路口那一边了，不再让你走回去
  for L in pairs(me.through or {}) do
    if L.a == zone then start.zones[L.b] = true elseif L.b == zone then start.zones[L.a] = true end
  end
  nodes[1] = start
  local nTargets = 0
  for i = 1, math.min(#targets, 40) do
    local t = targets[i]
    local cont, wx, wy = T.world(t.mapID, t.x, t.y)
    if wx then
      nodes[#nodes + 1] = { kind = "target", target = t, cont = cont, wx = wx, wy = wy, zones = { [T.zoneOf(t.mapID)] = true } }
      nTargets = nTargets + 1
    end
  end
  if nTargets == 0 then return nil end
  for _, L in ipairs(D.zoneLinks or {}) do
    local p = linkPoint(L)
    if p then nodes[#nodes + 1] = p end
  end
  for _, tr in ipairs(D.transports or {}) do
    local fe, te = portEnds(tr)
    local c1, x1, y1 = T.world(fe.map, fe.x, fe.y)
    local c2, x2, y2 = T.world(te.map, te.x, te.y)
    if x1 and x2 then
      local a = { kind = "port", tr = tr, cont = c1, wx = x1, wy = y1, zones = { [tr.from.map] = true }, where = tr.fromText }
      local b = { kind = "port", tr = tr, cont = c2, wx = x2, wy = y2, zones = { [tr.to.map] = true }, where = tr.toText }
      a.pair, b.pair = b, a
      nodes[#nodes + 1] = a
      nodes[#nodes + 1] = b
    end
  end
  local flights = T.flights()
  local knownFlights = 0
  for _, f in ipairs(flights) do
    if f.known then nodes[#nodes + 1] = f; knownFlights = knownFlights + 1 end
  end
  local h = T.hearth()
  if h.have and h.ready and h.inn then
    local c, x, y = T.world(h.inn.map, h.inn.x / 100, h.inn.y / 100)
    if x then nodes[#nodes + 1] = { kind = "inn", inn = h.inn, cont = c, wx = x, wy = y, zones = { [h.inn.map] = true } } end
  end

  local function edge(u, v)
    if u.kind == "target" then return nil end
    if u.kind == "port" and u.pair == v then return u.tr.time, "port" end
    if u == start and v.kind == "inn" then return 100, "hearth" end -- 炉石 1 小时才能用一次，省得多才用
    if u.cont ~= v.cont then return nil end
    if u.kind == "fly" and v.kind == "fly" then return dist(u, v) / 22 + 40, "fly" end
    if v.kind == "inn" then
      -- 旅店也可以走路过去（当成普通的点）
    end
    for z in pairs(u.zones) do
      if v.zones[z] then
        local c = dist(u, v) * WINDY / RUN_SPEED
        if danger(z, level) then c = c * 1.6 end
        return c, "walk", z
      end
    end
  end

  -- 最短路（点不多，直接算）
  local n = #nodes
  local best, prev, how, done = {}, {}, {}, {}
  for i = 1, n do best[i] = math.huge end
  best[1] = 0
  local goal
  for _ = 1, n do
    local u, bu = nil, math.huge
    for i = 1, n do
      if not done[i] and best[i] < bu then u, bu = i, best[i] end
    end
    if not u then break end
    done[u] = true
    if nodes[u].kind == "target" then goal = u break end
    for v = 2, n do
      if not done[v] then
        local c, mode, z = edge(nodes[u], nodes[v])
        if c and bu + c < best[v] then
          best[v] = bu + c
          prev[v] = u
          how[v] = { mode = mode, zone = z }
        end
      end
    end
  end
  if not goal then
    return { failed = true, knownFlights = knownFlights, hearth = h }
  end

  local path = {}
  local v = goal
  while v and v ~= 1 do
    table.insert(path, 1, { node = nodes[v], from = nodes[prev[v]], mode = how[v].mode, zone = how[v].zone })
    v = prev[v]
  end
  return { legs = path, secs = best[goal], target = nodes[goal].target, knownFlights = knownFlights,
           hearth = h, zone = zone, level = level }
end

---------------------------------------------------------------------------
-- 把路线写成一句一句的话
---------------------------------------------------------------------------
local function enterZoneOf(leg)
  local L = leg.node.link
  if not L then return end
  if leg.zone == L.a then return L.b, L.text end
  return L.a, L.back
end

local function legText(leg, level, isFirst)
  local nd = leg.node
  if leg.mode == "hearth" then
    return ("用炉石回%s（打开背包右键炉石，站着不动读 10 秒）"):format(nd.inn.name)
  elseif leg.mode == "fly" then
    return ("坐飞机到【%s】（跟飞行管理员说话，在地图上点这个地方，要花一点钱）"):format(nd.name or "?")
  elseif leg.mode == "port" then
    return nd.tr.text
  end
  -- 走路
  local dirPart = ""
  local here = false -- 已经走到这一段的终点了（25 码以内）
  if isFirst and leg.from then
    local d = dist(leg.from, nd)
    if d < 25 then
      here = true
    else
      dirPart = ("往%s走 %d 码，"):format(T.dirWord(nd.wx - leg.from.wx, nd.wy - leg.from.wy), math.floor(d))
    end
  end
  if here then
    if nd.kind == "link" then
      local enter, text = enterZoneOf(leg)
      return ("你已经到了%s：接着往前走，就进入%s"):format(text or "路口", T.mapName(enter) or "下一张地图")
    elseif nd.kind == "fly" then
      return ("你已经在【%s】了：找飞行管理员（头上有飞鸟图标的人）"):format(nd.name or "飞行点")
    elseif nd.kind == "port" then
      return ("你已经到了%s：进去"):format(nd.tr.kind == "boat" and "码头" or "地铁入口")
    elseif nd.kind == "inn" then
      return ("你已经到了%s旅店"):format(nd.inn.name)
    end
  end
  if nd.kind == "link" then
    local enter, text = enterZoneOf(leg)
    local s = ("%s到%s，进入%s"):format(dirPart, text or "路口", T.mapName(enter) or "下一张地图")
    local bad, z = danger(enter, level)
    if bad then s = s .. ("|cffff9a2e（那里是 %d-%d 级的地方，沿大路走，别离开路）|r"):format(z[1], z[2]) end
    return s
  elseif nd.kind == "fly" then
    return ("%s到【%s】找飞行管理员（头上有飞鸟图标的人）"):format(dirPart, nd.name or "飞行点")
  elseif nd.kind == "port" then
    local what = nd.tr.kind == "boat" and "码头" or "地铁入口"
    return ("%s到%s%s"):format(dirPart, what, nd.where and ("（" .. nd.where .. "）") or "")
  elseif nd.kind == "inn" then
    return ("%s到%s旅店"):format(dirPart, nd.inn.name)
  elseif nd.kind == "target" then
    local where = T.mapName(nd.target.mapID)
    return ("%s到了%s以后，跟着箭头找%s"):format(dirPart, where or "那里", nd.target.label or "目标")
  end
  return dirPart
end

-- 返回若干行文字
function T.describe(route, maxLines)
  if not route then return {} end
  local lines = {}
  if route.failed then
    lines[1] = "要去的地方在别的大陆或者走不到，问一下 Claude 怎么去"
    return lines
  end
  if route.tram then
    local t = route.tram
    if t.ride then
      lines[#lines + 1] = ("%d) 你在矿道地铁里：走到站台，站在轨道旁边等车（一两分钟来一趟，听到轰隆声就是来了，两边的车都去%s）。车停稳后走进车厢站着别动，坐大约 1 分钟到%s那头，下车顺着通道走出去"):format(#lines + 1, t.there, t.there)
    else
      lines[#lines + 1] = ("%d) 你在矿道地铁里，但要去的地方在%s这边：不用坐车，从你进来的通道走出去（要是已经坐到了%s那头，就再坐回来）"):format(#lines + 1, t.here, t.there)
    end
  end
  -- 走路的几段里，紧挨着的“到路口”和“下一段”分开说
  for i, leg in ipairs(route.legs) do
    if #lines >= (maxLines or 5) then break end
    local s = legText(leg, route.level or 1, i == 1)
    if s and s ~= "" then lines[#lines + 1] = ("%d) %s"):format(#lines + 1, s) end
  end
  -- 路上经过的地图里有没开的飞行点：顺便开
  local zones = { [route.zone or 0] = true }
  for _, leg in ipairs(route.legs) do
    for z in pairs(leg.node.zones or {}) do zones[z] = true end
  end
  local names = {}
  for _, f in ipairs(T.flights()) do
    if not f.known then
      for z in pairs(f.zones) do if zones[z] then names[#names + 1] = "【" .. tostring(f.name) .. "】" break end end
    end
  end
  if #names > 0 then
    lines[#lines + 1] = ("|cffffd100路上顺便开飞行点：%s。到了跟飞行管理员（头上有飞鸟图标）说句话，以后就能直接飞|r"):format(table.concat(names, "、"))
  end
  local mins = math.max(1, math.floor((route.secs or 0) / 60 + 0.5))
  local walkOnly = (route.knownFlights or 0) == 0 and mins >= 4
  lines[#lines + 1] = ("|cffa0a0a0大约 %d 分钟%s|r"):format(mins,
    walkOnly and "。你还没开过飞行点，只能走路；路过飞行管理员跟他说句话就开通了，以后能飞" or "")
  return lines
end

-- 当前这一段要去的点（给箭头用）：返回 node, leg, nextLeg
function T.current(route)
  if not route or not route.legs then return end
  return route.legs[1] and route.legs[1].node, route.legs[1], route.legs[2]
end

T.legText = legText
T.dist = dist

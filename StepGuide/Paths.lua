-- StepGuide 沿路走：箭头不直接指向终点，而是沿着“能走的路”一段一段带你走（先到 A，再到 B，最后到终点）。
-- 能走的路从两个地方来：
--   1. 城里卫兵的巡逻路线（Questie 的数据）：都是真正走得通的路，包括上下层之间的坡道和楼梯
--   2. 你自己走过的路：插件悄悄记下来（每走 4 码记一个点），走过一次的路下次就能带你走
-- 只记坐标、算路线，不会替你移动。
local ADDON, ns = ...
local TR = ns.Travel

local PT = {}
ns.Paths = PT

local STEP = 4          -- 每走多少码记一个点
local MERGE = 3         -- 离已有的点这么近，就当成同一个点
local LINK = 4.5        -- 两条路离这么近，就当成连通的
local ATTACH = 25       -- 你/终点离路多远以内，能接上这条路
local MAX_NODES = 3000  -- 每张地图最多记多少个点
local CELL = 8          -- 查找用的格子大小（码）

local floor, sqrt, abs, huge = math.floor, math.sqrt, math.abs, math.huge

local function try(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end

---------------------------------------------------------------------------
-- 地图坐标（0~1）和码数的换算
---------------------------------------------------------------------------
local scaleCache = {}
local function scale(mapID)
  if scaleCache[mapID] ~= nil then return scaleCache[mapID] or nil end
  local _, ax, ay = TR.world(mapID, 0, 0)
  local _, bx, by = TR.world(mapID, 1, 1)
  if not (ax and bx) or abs(by - ay) < 1 or abs(bx - ax) < 1 then scaleCache[mapID] = false return nil end
  local s = { x = abs(by - ay), y = abs(bx - ax) } -- 地图 x 方向每 1.0 是多少码，y 方向每 1.0 是多少码
  scaleCache[mapID] = s
  return s
end
PT.scale = scale

local function yd(s, x1, y1, x2, y2)
  local dx, dy = (x1 - x2) * s.x, (y1 - y2) * s.y
  return sqrt(dx * dx + dy * dy)
end

local function zOK(z1, z2, limit)
  if not z1 or not z2 or z1 == 0 or z2 == 0 then return true end
  return abs(z1 - z2) <= (limit or 3)
end

---------------------------------------------------------------------------
-- 你走过的路（存在 StepGuideDB.trails[地图] 里）
---------------------------------------------------------------------------
local function store(mapID)
  local db = PT.db
  if not db then return nil end
  db.trails = db.trails or {}
  local t = db.trails[mapID]
  if type(t) ~= "table" then
    t = { n = {}, e = {} }
    db.trails[mapID] = t
  end
  t.n = t.n or {}
  t.e = t.e or {}
  return t
end

-- 内存里的查找格子
local trailGrid = {}
local function gridOf(mapID, s)
  local g = trailGrid[mapID]
  if g then return g end
  g = {}
  local t = store(mapID)
  if t then
    for i, n in ipairs(t.n) do
      local k = floor(n[1] * s.x / CELL) .. ":" .. floor(n[2] * s.y / CELL)
      g[k] = g[k] or {}
      table.insert(g[k], i)
    end
  end
  trailGrid[mapID] = g
  return g
end

local function nearestIn(nodes, grid, s, x, y, z, r)
  local cx, cy = floor(x * s.x / CELL), floor(y * s.y / CELL)
  local span = math.ceil(r / CELL)
  local best, bestD
  for i = cx - span, cx + span do
    for j = cy - span, cy + span do
      local list = grid[i .. ":" .. j]
      if list then
        for _, id in ipairs(list) do
          local n = nodes[id]
          local d = yd(s, x, y, n[1], n[2])
          if d <= r and zOK(z, n[3]) and (not bestD or d < bestD) then best, bestD = id, d end
        end
      end
    end
  end
  return best, bestD
end

local graphDirty = {}
local last -- 上一个记下的点

local function addTrailNode(mapID, s, x, y, z)
  local t = store(mapID)
  if not t then return nil end
  local g = gridOf(mapID, s)
  local id = nearestIn(t.n, g, s, x, y, z, MERGE)
  if id then return id end
  if #t.n >= MAX_NODES then return nil end
  t.n[#t.n + 1] = { floor(x * 100000) / 100000, floor(y * 100000) / 100000, (z and z ~= 0) and floor(z * 10) / 10 or nil }
  id = #t.n
  local k = floor(x * s.x / CELL) .. ":" .. floor(y * s.y / CELL)
  g[k] = g[k] or {}
  table.insert(g[k], id)
  graphDirty[mapID] = true
  return id
end

-- 每 0.5 秒调用一次：在走路时记下你走过的点
function PT.sample(mapID, x, y, z, skip)
  if skip or not (mapID and x and y) or not PT.db or PT.db.trailOff then last = nil return end
  local s = scale(mapID)
  if not s then last = nil return end
  if last and last.map == mapID then
    local d = yd(s, last.x, last.y, x, y)
    if d < STEP then return end
    if d > 30 then last = nil end -- 一下子跑太远：坐飞机、炉石、死了复活……这一段不算路
  else
    last = nil
  end
  local id = addTrailNode(mapID, s, x, y, z)
  if id and last and last.id and last.id ~= id then
    local t = store(mapID)
    t.e[last.id] = t.e[last.id] or {}
    if not t.e[last.id][id] then
      t.e[last.id][id] = true
      graphDirty[mapID] = true
    end
  end
  last = { map = mapID, x = x, y = y, id = id }
end

---------------------------------------------------------------------------
-- 城里卫兵的巡逻路线（Core.lua 建索引时顺便找出来，见 ns.patrolLines）
---------------------------------------------------------------------------
local function isCity(mapID)
  if C_Map and C_Map.IsCityMap then
    local v = try(C_Map.IsCityMap, mapID)
    if v ~= nil then return v and true or false end
  end
  return false
end
PT.isCity = isCity

---------------------------------------------------------------------------
-- 把上面两种路合成一张图
---------------------------------------------------------------------------
local graphs = {}

local function build(mapID)
  local s = scale(mapID)
  if not s then return nil end
  local G = { nodes = {}, adj = {}, grid = {}, s = s, trailNodes = 0, patrolLines = 0 }
  local nodes, adj, grid = G.nodes, G.adj, G.grid

  local function add(x, y, z)
    local id = nearestIn(nodes, grid, s, x, y, z, MERGE)
    if id then return id end
    nodes[#nodes + 1] = { x, y, z }
    id = #nodes
    adj[id] = {}
    local k = floor(x * s.x / CELL) .. ":" .. floor(y * s.y / CELL)
    grid[k] = grid[k] or {}
    table.insert(grid[k], id)
    return id
  end
  local function link(i, j, factor)
    if not i or not j or i == j then return end
    local a, b = nodes[i], nodes[j]
    local w = yd(s, a[1], a[2], b[1], b[2]) * (factor or 1)
    if not adj[i][j] or adj[i][j] > w then adj[i][j] = w end
  end

  -- 你走过的路：走过的方向 1 倍；反方向也能走（除非是从高处跳下来的）
  local t = PT.db and PT.db.trails and PT.db.trails[mapID]
  if type(t) == "table" and type(t.n) == "table" then
    local map = {}
    for i, n in ipairs(t.n) do map[i] = add(n[1], n[2], n[3]) end
    G.trailNodes = #t.n
    for i, set in pairs(t.e or {}) do
      for j in pairs(set) do
        local a, b = t.n[i], t.n[j]
        if a and b then
          link(map[i], map[j], 1)
          local drop = a[3] and b[3] and (a[3] - b[3]) or 0
          if drop < 3 then link(map[j], map[i], 1.1) end
        end
      end
    end
  end

  -- 卫兵巡逻路线（只在主城里用；野外开阔，直线走就行）
  if isCity(mapID) and ns.patrolLines then
    local lines = ns.patrolLines(mapID) or {}
    for _, line in ipairs(lines) do
      local prev, px, py
      for _, p in ipairs(line) do
        local x, y = p[1] / 100, p[2] / 100
        if x > 0 and x < 1 and y > 0 and y < 1 then
          local id = add(x, y, nil)
          if prev and yd(s, px, py, x, y) < 60 then link(prev, id, 1); link(id, prev, 1) end
          prev, px, py = id, x, y
        end
      end
      G.patrolLines = G.patrolLines + 1
    end
  end

  -- 两条路挨得很近的地方连起来（路口）
  for i, n in ipairs(nodes) do
    local cx, cy = floor(n[1] * s.x / CELL), floor(n[2] * s.y / CELL)
    for a = cx - 1, cx + 1 do
      for b = cy - 1, cy + 1 do
        for _, j in ipairs(grid[a .. ":" .. b] or {}) do
          if j > i then
            local m = nodes[j]
            if yd(s, n[1], n[2], m[1], m[2]) <= LINK and zOK(n[3], m[3], 2.5) then link(i, j, 1); link(j, i, 1) end
          end
        end
      end
    end
  end
  return G
end

local builtAt = {}
local function graph(mapID)
  local now = GetTime()
  local G = graphs[mapID]
  if G and not (graphDirty[mapID] and now - (builtAt[mapID] or 0) > 10) and not PT.patrolsChanged then return G end
  PT.patrolsChanged = nil
  G = build(mapID)
  graphs[mapID] = G
  graphDirty[mapID] = nil
  builtAt[mapID] = now
  return G
end
PT.graph = graph

function PT.reset(mapID)
  if mapID then
    graphs[mapID], trailGrid[mapID], graphDirty[mapID] = nil, nil, nil
  else
    graphs, trailGrid, graphDirty = {}, {}, {}
  end
  last = nil
end

---------------------------------------------------------------------------
-- 找路：从你这里沿着路走到终点
---------------------------------------------------------------------------
-- 简单的小根堆
local function push(h, d, i)
  h[#h + 1] = { d, i }
  local c = #h
  while c > 1 do
    local p = floor(c / 2)
    if h[p][1] <= h[c][1] then break end
    h[p], h[c] = h[c], h[p]
    c = p
  end
end
local function pop(h)
  local top = h[1]
  local n = #h
  h[1] = h[n]
  h[n] = nil
  n = n - 1
  local c = 1
  while true do
    local l, r, m = c * 2, c * 2 + 1, c
    if l <= n and h[l][1] < h[m][1] then m = l end
    if r <= n and h[r][1] < h[m][1] then m = r end
    if m == c then break end
    h[m], h[c] = h[c], h[m]
    c = m
  end
  return top
end

local function nearList(G, x, y, z, r, max)
  local s = G.s
  local cx, cy = floor(x * s.x / CELL), floor(y * s.y / CELL)
  local span = math.ceil(r / CELL)
  local out = {}
  for i = cx - span, cx + span do
    for j = cy - span, cy + span do
      for _, id in ipairs(G.grid[i .. ":" .. j] or {}) do
        local n = G.nodes[id]
        local d = yd(s, x, y, n[1], n[2])
        if d <= r and zOK(z, n[3]) then out[#out + 1] = { id, d } end
      end
    end
  end
  table.sort(out, function(a, b) return a[2] < b[2] end)
  while #out > (max or 8) do table.remove(out) end
  return out
end

-- 拉直：把一串点简化成几个拐点（偏离直线 eps 码以内的点都去掉）
local function simplify(s, pts, eps)
  if #pts <= 2 then return pts end
  local keep = { [1] = true, [#pts] = true }
  local function rdp(a, b)
    local ax, ay, bx, by = pts[a][1] * s.x, pts[a][2] * s.y, pts[b][1] * s.x, pts[b][2] * s.y
    local dx, dy = bx - ax, by - ay
    local len = sqrt(dx * dx + dy * dy)
    local far, farD = nil, -1
    for k = a + 1, b - 1 do
      local px, py = pts[k][1] * s.x, pts[k][2] * s.y
      local d
      if len < 0.01 then d = sqrt((px - ax) ^ 2 + (py - ay) ^ 2)
      else d = abs(dy * px - dx * py + bx * ay - by * ax) / len end
      if d > farD then far, farD = k, d end
    end
    if far and farD > eps then
      keep[far] = true
      rdp(a, far)
      rdp(far, b)
    end
  end
  rdp(1, #pts)
  local out = {}
  for k = 1, #pts do if keep[k] then out[#out + 1] = pts[k] end end
  return out
end

-- 返回 { nx, ny = 下一个拐点（地图坐标），total = 全程码数，turns = 拐几次，points = 所有拐点 } 或 nil（就走直线）
function PT.route(mapID, px, py, pz, tx, ty)
  local G = graph(mapID)
  if not G or #G.nodes < 2 then return nil end
  local s = G.s
  local straight = yd(s, px, py, tx, ty)
  local city = isCity(mapID)
  -- 主城里离得近也要找路（目标可能就在你头顶的楼上）；野外离得近直接走过去
  if straight < (city and 12 or 35) then return nil end
  local starts = nearList(G, px, py, pz, ATTACH, 8)
  local goals = nearList(G, tx, ty, nil, ATTACH, 8)
  if #starts == 0 or #goals == 0 then return nil end
  local goalCost = {}
  for _, g in ipairs(goals) do goalCost[g[1]] = g[2] end

  local dist, prev, done = {}, {}, {}
  local h = {}
  for _, st in ipairs(starts) do
    dist[st[1]] = st[2]
    push(h, st[2], st[1])
  end
  local bestTotal, bestEnd = huge, nil
  local guard = 0
  while #h > 0 and guard < 20000 do
    guard = guard + 1
    local top = pop(h)
    local d, u = top[1], top[2]
    if d >= bestTotal then break end
    if not done[u] then
      done[u] = true
      if goalCost[u] and d + goalCost[u] < bestTotal then bestTotal, bestEnd = d + goalCost[u], u end
      for v, w in pairs(G.adj[u] or {}) do
        local nd = d + w
        if not done[v] and nd < (dist[v] or huge) then
          dist[v] = nd
          prev[v] = u
          push(h, nd, v)
        end
      end
    end
  end
  if not bestEnd then return nil end
  -- 太绕就不用。城里允许绕得多：楼上的人离你直线 20 码，绕坡道可能要走 150 码
  local ok
  if city then ok = bestTotal <= straight * 8 or bestTotal <= straight + 500
  else ok = bestTotal <= straight * 1.6 or bestTotal <= straight + 60 end
  if not ok then return nil end
  -- 路线没比直线长多少、也没拐弯，就不用多此一举
  local chain = {}
  local v = bestEnd
  while v do table.insert(chain, 1, v); v = prev[v] end
  local pts = { { px, py } }
  for _, id in ipairs(chain) do pts[#pts + 1] = { G.nodes[id][1], G.nodes[id][2] } end
  pts[#pts + 1] = { tx, ty }
  local simple = simplify(s, pts, 5)
  if #simple <= 2 then return nil end -- 沿路走就是一条直线：直接指终点
  -- 下一个拐点：第一个离你超过 8 码的
  local nextP
  for k = 2, #simple do
    if yd(s, px, py, simple[k][1], simple[k][2]) > 8 or k == #simple then nextP = simple[k] break end
  end
  return { nx = nextP[1], ny = nextP[2], total = bestTotal, turns = #simple - 2, points = simple, straight = straight,
           nextDist = yd(s, px, py, nextP[1], nextP[2]) }
end

-- /step trail 用
function PT.stats(mapID)
  local t = PT.db and PT.db.trails and PT.db.trails[mapID]
  local edges = 0
  if t and t.e then for _, set in pairs(t.e) do for _ in pairs(set) do edges = edges + 1 end end end
  local G = graph(mapID)
  return { trailNodes = t and #t.n or 0, trailEdges = edges, graphNodes = G and #G.nodes or 0,
           patrolLines = G and G.patrolLines or 0, city = isCity(mapID) }
end

-- 卡顿记录：游戏每卡一下（一帧超过 0.15 秒），记下当时是哪个插件在占时间，还是游戏本身 / 电脑在卡。
-- 用游戏自带的插件计时（C_AddOnProfiler），只读数字，几乎不占资源。
-- /sk perf 看结果；结果也存在 SidekickDB.perf / SidekickDB.hitches 里。
local ADDON, ns = ...

local HITCH = 0.15      -- 一帧超过这么多秒算“卡了一下”
local KEEP = 40         -- 最多记最近 40 次

local M = Enum and Enum.AddOnProfilerMetric
local P = C_AddOnProfiler

local names
local function loadedAddons()
  if names then return names end
  names = {}
  local n = (C_AddOns and C_AddOns.GetNumAddOns and ns.try(C_AddOns.GetNumAddOns)) or 0
  for i = 1, n do
    local name = ns.try(C_AddOns.GetAddOnInfo, i)
    if type(name) == "string" and ns.try(C_AddOns.IsAddOnLoaded, name) then names[#names + 1] = name end
  end
  return names
end

local function addonMetric(name, m)
  if not (P and P.GetAddOnMetric and m) then return 0 end
  local v = ns.try(P.GetAddOnMetric, name, m)
  return (type(v) == "number" and not ns.secret(v)) and v or 0
end
local function appMetric(m)
  if not (P and P.GetApplicationMetric and m) then return nil end
  local v = ns.try(P.GetApplicationMetric, m)
  return (type(v) == "number" and not ns.secret(v)) and v or nil
end
local function allAddonsMetric(m)
  if not (P and P.GetOverallMetric and m) then return nil end
  local v = ns.try(P.GetOverallMetric, m)
  return (type(v) == "number" and not ns.secret(v)) and v or nil
end

local function round(v, d) local k = 10 ^ (d or 0) return math.floor((v or 0) * k + 0.5) / k end

-- 卡的那一下：记下时间、卡了多久、插件一共用了多久、最忙的几个插件
local function record(elapsed)
  local db = ns.db
  db.hitches = db.hitches or {}
  local rec = {
    t = date and date("%m-%d %H:%M:%S") or "",
    ms = math.floor(elapsed * 1000),
    combat = (InCombatLockdown and InCombatLockdown()) and true or nil,
    zone = GetRealZoneText and GetRealZoneText() or nil,
    luaMB = round(collectgarbage("count") / 1024, 0),
  }
  if M then
    rec.addonsMs = allAddonsMetric(M.LastTime) and round(allAddonsMetric(M.LastTime), 1)
    local top = {}
    for _, n in ipairs(loadedAddons()) do
      local v = addonMetric(n, M.LastTime)
      if v >= 2 then top[#top + 1] = { n, v } end
    end
    table.sort(top, function(a, b) return a[2] > b[2] end)
    local parts = {}
    for i = 1, math.min(#top, 3) do parts[i] = ("%s %dms"):format(top[i][1], math.floor(top[i][2])) end
    rec.top = table.concat(parts, "，")
  end
  table.insert(db.hitches, rec)
  while #db.hitches > KEEP do table.remove(db.hitches, 1) end
end

local watcher = CreateFrame("Frame")
local started = false
watcher:SetScript("OnUpdate", function(_, elapsed)
  if not started or elapsed < HITCH or not ns.db then return end
  local ok, err = pcall(record, elapsed)
  if not ok then ns.fail("perf", err) end
end)
-- 刚进游戏、读地图的那几秒本来就会卡，不算
ns.on("PLAYER_ENTERING_WORLD", function()
  started = false
  ns.after(15, function() started = true end)
end)
ns.on("LOADING_SCREEN_ENABLED", function() started = false end)

-- 整局汇总：整个游戏卡了几次、插件造成了几次、哪个插件最费时间
local function summary()
  local out = {}
  if not M then
    out[1] = "这个客户端没有插件计时功能，只能看卡顿记录"
    return out
  end
  local app100, add100 = appMetric(M.CountTimeOver100Ms), allAddonsMetric(M.CountTimeOver100Ms)
  local app50, add50 = appMetric(M.CountTimeOver50Ms), allAddonsMetric(M.CountTimeOver50Ms)
  out[#out + 1] = ("这次开游戏以来：整个游戏卡顿超过 0.1 秒 %s 次，其中插件造成的 %s 次；超过 0.05 秒 %s 次，插件造成 %s 次")
    :format(tostring(app100 or "?"), tostring(add100 or "?"), tostring(app50 or "?"), tostring(add50 or "?"))
  local avg = allAddonsMetric(M.SessionAverageTime)
  local appAvg = appMetric(M.SessionAverageTime)
  if avg and appAvg and appAvg > 0 then
    out[#out + 1] = ("每一帧平均：整个游戏 %.1f 毫秒，所有插件加起来 %.2f 毫秒"):format(appAvg, avg)
  end
  local rows = {}
  for _, n in ipairs(loadedAddons()) do
    rows[#rows + 1] = { n = n, avg = addonMetric(n, M.SessionAverageTime), peak = addonMetric(n, M.PeakTime),
                        c50 = addonMetric(n, M.CountTimeOver50Ms), c100 = addonMetric(n, M.CountTimeOver100Ms) }
  end
  table.sort(rows, function(a, b)
    if a.c50 ~= b.c50 then return a.c50 > b.c50 end
    return a.avg > b.avg
  end)
  out[#out + 1] = "最费时间的插件（平均每帧 / 最长一次 / 超过 0.05 秒的次数）："
  for i = 1, math.min(#rows, 6) do
    local r = rows[i]
    out[#out + 1] = ("  %d. %s：%.2f ms / %d ms / %d 次"):format(i, r.n, r.avg, math.floor(r.peak), math.floor(r.c50))
  end
  return out
end

local function report()
  local lines = summary()
  local h = ns.db.hitches or {}
  lines[#lines + 1] = ("最近记下的卡顿（每次超过 %.2f 秒）：%d 次"):format(HITCH, #h)
  for i = math.max(#h - 5, 1), #h do
    local r = h[i]
    lines[#lines + 1] = ("  %s 卡了 %d ms，插件占 %s ms%s%s"):format(r.t or "?", r.ms or 0, tostring(r.addonsMs or "?"),
      (r.top and r.top ~= "") and ("（" .. r.top .. "）") or "（不是插件）", r.combat and "，战斗中" or "")
  end
  ns.db.perf = { when = date and date("%m-%d %H:%M") or "", lines = lines }
  return lines
end

ns.on("PLAYER_LOGOUT", function() pcall(report) end)

ns.commands.perf = function()
  for _, l in ipairs(report()) do print("|cff40ff40小帮手|r " .. l) end
  print("|cff40ff40小帮手|r 插件占的时间远小于卡的时间，说明卡的是游戏本身或电脑，不是插件")
end

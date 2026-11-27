-- 赤脊山（按真实大小 2171×1448 码）：你截图里的情况。“…”的位置是从截图量的
R[1433] = { -300, -2700, 1448, 2171, "赤脊山" }
AREA[44] = 1433
LEVEL = 19
NPCS[401] = { "所罗门镇长", 44, 24, 45 }       -- 湖畔镇
NPCS[402] = { "菲尔顿副队长", 44, 26, 60 }
NPCS[403] = { "镇上的人", 44, 25, 44 }
local function Q(id, title, lv, fin, poi, obj) QUESTS[id] = { title = title, id = id, level = lv, done = false, finisher = fin, obj = { { text = obj, finished = false } }, poi = poi } end
Q(101, "审时度势", 17, 401, { 0.28, 0.705 }, "消灭赤脊山偷猎者: 0/6")
Q(102, "雏龙的鳞片", 18, 403, { 0.255, 0.815 }, "雏龙的腹鳞: 0/6")
Q(103, "丢失的工具", 16, 403, { 0.36, 0.55 }, "奥斯洛的工具箱: 0/1")
Q(104, "卖鱼", 18, 403, { 0.356, 0.503 }, "鱼: 0/10")
Q(105, "黑石氏族的威胁", 18, 401, { 0.328, 0.435 }, "黑石: 0/10")
Q(106, "赤脊山炖肉", 18, 403, { 0.424, 0.358 }, "硬秃鹫肉: 0/5")
Q(107, "豺狼人的乱吠", 20, 401, { 0.185, 0.361 }, "消灭赤脊山蛮兵: 0/10")
Q(108, "封锁黑石", 21, 401, { 0.723, 0.86 }, "黑石: 0/8")
QUESTS[109] = { title = "力量的展示", id = 109, level = 17, done = true, finisher = 402 }
local list = {}
for id = 101, 109 do list[#list + 1] = QUESTS[id] end
setQuests(list)
C_QuestLog.GetQuestsOnMap = function(m)
  if m ~= 1433 then return {} end
  local out = {}
  for id = 101, 108 do local q = QUESTS[id] if not q.done then out[#out + 1] = { questID = id, x = q.poi[1], y = q.poi[2] } end end
  return out
end
local function order(tag)
  local t = {}
  local P = ns._plan.build()
  local yd, prev = 0, P.me
  local function d(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
  for _, st in ipairs(P.stops) do
    if not ns._plan.done[st.key] then
      local name = st.kind == "do" and ("做《" .. st.title .. "》") or ("找 " .. tostring(st.who) .. "（" .. st.items[1].kind .. "《" .. st.items[1].title .. "》）")
      t[#t + 1] = ("%d. %s  +%d码"):format(#t + 1, name, math.floor(d(prev, st))); yd = yd + d(prev, st); prev = st
    end
  end
  for _, b in ipairs(P.backs or {}) do t[#t + 1] = ("回去找 %s 交 %d 个  +%d码"):format(b.who, #b.items, math.floor(d(prev, b))); yd = yd + d(prev, b); prev = b end
  t[#t + 1] = ("全程 %d 码"):format(math.floor(yd))
  for _, st in ipairs(P.far or {}) do t[#t + 1] = "（离得远，最后单独去）" .. (st.title or st.who) end
  print_orig(tag .. "\n   " .. table.concat(t, "\n   "))
  local hd
  for _, f in ipairs(frames) do if rawget(f, "step") and f._shown and f.step.key == "planhead" then hd = f end end
  if hd then print_orig("   [" .. (tostring(hd.title._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. "] " .. (tostring(hd.detail._text):match("\n(.-)\n") or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
end

-- R1. 在镇上点“路线”
setPos(1433, 0.27, 0.45, "赤脊山"); tick(2)
clickBtn("路线"); tick(2)
order("R1. 在湖畔镇点了路线")
-- R2. 没跟着走，自己跑到西南角（你截图里的位置），过几秒
setPos(1433, 0.155, 0.719, "赤脊山"); tick(1)
order("R2. 刚跑到西南角（还没到重算的时候）")
tick(3)
order("R2b. 过几秒：按现在的位置重排")
-- R3. 做完审时度势（任务变成可交）：站变了，马上从当前位置重排
QUESTS[101].done = true; QUESTS[101].obj[1].finished = true
setPos(1433, 0.28, 0.70, "赤脊山"); fire("QUEST_LOG_UPDATE"); tick(2)
order("R3. 做完《审时度势》")
-- R4. 来回走动一点点，不该乱跳
local before = {}
for i = 1, 4 do setPos(1433, 0.28 + (i % 2) * 0.01, 0.70, "赤脊山"); tick(2) end
order("R4. 原地小范围走动后（顺序应该不变）")

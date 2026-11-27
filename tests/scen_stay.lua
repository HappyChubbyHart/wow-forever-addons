-- “先别走”：箭头要带你去暴风城交任务，但赤脊山上还有适合你的“!”和手上的任务
R[1433] = { -300, -2700, 2500, 2500, "赤脊山" }
AREA[44] = 1433
NPCS[401] = { "所罗门镇长", 44, 29, 44 }
NPCS[410] = { "杜加尔·朗德瑞克", 1519, 50, 50 }   -- 暴风城
LEVEL = 18
-- 日志：一个做完了要回暴风城交；一个在赤脊山做
QUESTS[18] = { title = "迪菲亚兄弟会", id = 18, level = 18, done = true, finisher = 410 }
QUESTS[50] = { title = "审时度势", id = 50, level = 17, done = false, finisher = 401, obj = { { text = "消灭赤脊山豺狼人: 0/10", finished = false } } }
-- “!”的交任务人（Questie 数据库）：67 是送信任务，要带去暴风城交
QUESTS[67] = { finisher = 410 }
QUESTS[60] = { finisher = 401 }
setQuests({ QUESTS[18], QUESTS[50] })
C_QuestLog.GetQuestsOnMap = function(m) if m ~= 1433 then return {} end return { { questID = 50, x = 0.45, y = 0.70 } } end
QMAP = { questIdFrames = {} }
local function icon(name, qid, title, lv, who, x, y) _G[name] = { data = { Type = "available", Name = who, QuestData = { name = title, level = lv } }, UiMapID = 1433, x = x, y = y }; QMAP.questIdFrames[qid] = { [name] = name } end
icon("QI1", 60, "赤脊山炖肉", 18, "厨师格鲁", 26.5, 43.5)
icon("QI3", 62, "石望的补给", 19, "石望守卫队长", 78, 30)
icon("QI5", 64, "灰色任务", 9, "某人", 30, 50)
icon("QI6", 65, "精英任务X", 19, "队长", 40, 40)
icon("QI7", 66, "高级任务", 22, "法师", 50, 50)
icon("QI8", 67, "送信去暴风城", 18, "信使", 31, 46)
local QDBm = QuestieLoader:ImportModule("QuestieDB")
QDBm.IsGroupQuest = function(id) return id == 65 end
local origImport = QuestieLoader.ImportModule
QuestieLoader.ImportModule = function(self, n) if n == "QuestieMap" then return QMAP end return origImport(self, n) end

setPos(1433, 0.31, 0.47, "赤脊山"); tick(3)
dump("S1. 在湖畔镇，箭头本来要去暴风城交任务")

-- 点第一条（先别走）→ 打开路线，最后一站是暴风城
click("stay"); tick(3)
dump("S2. 点了“先别走” → 路线")

-- 收起路线；点暴风城那一条（自己选要去） → 箭头听你的，提醒还在
clickBtn("|cff40ff40路线|r"); tick(2)
click("turnin18"); tick(2)
local A = ns._arrow
print_orig("S3. 自己点了暴风城那条，箭头：", A.name._text, "|", A.info._text)
print_orig("    第一条还是：", (function() for _, f in ipairs(frames) do if rawget(f, "step") and f._shown and f.num._text == "1." then return f.step.key end end end)())

-- 问助手：存档里的问题带上了规划数据，并刷新界面
RELOADED = 0
click("stayask"); tick(1)
local ask = StepGuideDB.ask
print_orig("S4. 问助手：reload=" .. tostring(RELOADED) .. " kind=" .. tostring(ask and ask.kind) .. " q=" .. tostring(ask and ask.q))
local P = ask and ask.ctx and ask.ctx.plan
if P then
  print_orig("    zone=" .. tostring(P.zone) .. " arrow_was_going=" .. tostring(P.arrow_was_going))
  for _, o in ipairs(P.offers) do print_orig("    offer: " .. o.quest .. " lv" .. tostring(o.level) .. " " .. tostring(o.color) .. " 排进路线=" .. tostring(o.plan_includes) .. " | " .. o.where) end
  for _, r in ipairs(P.route) do print_orig("    route: " .. r) end
  for _, r in ipairs(P.elsewhere_turnin) do print_orig("    elsewhere: " .. r) end
  for _, r in ipairs(P.here_do) do print_orig("    here_do: " .. r) end
else
  print_orig("    没有 plan！", ask and ask.ctx and ask.ctx.plan)
end

-- 只在本地图做事（没有要去别处的）：不出“先别走”，“接新任务”那条换成这里能接的
setQuests({ QUESTS[50] }); tick(3)
StepGuideDB.answerDone = ask.id
dump("S5. 手上只有赤脊山的任务")
-- 自己点了赤脊山的任务（箭头就在这张地图上）：不出“先别走”，“接新任务”那条换成这里能接的
for _, f in ipairs(frames) do if rawget(f, "step") and f._shown and tostring(f.step.key):find("^flight") then f._scripts.OnClick(f) end end; tick(3)
dump("S6. 点了本地图的任务")

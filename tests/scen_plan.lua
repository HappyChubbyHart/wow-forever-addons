-- 赤脊山：湖畔镇在西边；石望要塞在东边。模拟游戏里的样子
R[1433] = { -9000, -1500, 2700, 4000, "赤脊山" }
AREA[44] = 1433
-- 交任务的人（湖畔镇）
NPCS[401] = { "所罗门镇长", 44, 29, 44 }
NPCS[402] = { "黑衣威利", 44, 27, 45 }
-- 任务：2 个完成（交给湖畔镇的人），3 个没做完
QUESTS[18] = { title = "迪菲亚兄弟会", id = 18, level = 18, done = true, finisher = 402 }
QUESTS[50] = { title = "审时度势", id = 50, level = 17, done = false, finisher = 401, obj = { { text = "消灭赤脊山豺狼人: 0/10", finished = false } } }
QUESTS[51] = { title = "力量的展示", id = 51, level = 17, done = false, finisher = 401, obj = { { text = "尖刺项圈: 0/5", finished = false } } }
QUESTS[52] = { title = "精英任务", id = 52, level = 24, done = false, finisher = 401, obj = { { text = "首领: 0/1", finished = false } } }
setQuests({ QUESTS[18], QUESTS[50], QUESTS[51], QUESTS[52] })
-- 游戏自己画的“…”位置
C_QuestLog.GetQuestsOnMap = function(m) if m ~= 1433 then return {} end
  return { { questID = 50, x = 0.45, y = 0.70 }, { questID = 51, x = 0.62, y = 0.40 }, { questID = 52, x = 0.80, y = 0.60 } } end
-- Questie 地图上的“!”：湖畔镇一个人两个任务，石望要塞一个人两个任务，一个灰色
QMAP = { questIdFrames = {} }
local function icon(name, qid, title, lv, who, x, y) _G[name] = { data = { Type = "available", Name = who, QuestData = { name = title, level = lv } }, UiMapID = 1433, x = x, y = y }; QMAP.questIdFrames[qid] = { [name] = name } end
icon("QI1", 60, "赤脊山炖肉", 18, "厨师格鲁", 26.5, 43.5)
icon("QI2", 61, "鳞片", 18, "厨师格鲁", 26.6, 43.6)
icon("QI3", 62, "石望的补给", 19, "石望守卫队长", 78, 30)
icon("QI4", 63, "巡逻", 19, "石望守卫队长", 78.2, 30.2)
icon("QI5", 64, "灰色任务", 9, "某人", 30, 50)
local origImport = QuestieLoader.ImportModule
QuestieLoader.ImportModule = function(self, n) if n == "QuestieMap" then return QMAP end return origImport(self, n) end
-- 我在湖畔镇桥边
setPos(1433, 0.31, 0.47, "赤脊山"); tick(3)
clickBtn("路线"); tick(3); dump("P1. 在湖畔镇点了“路线”")
-- 走到第一站
local A = ns._arrow
print_orig("箭头指：", A.name._text, A.info._text)
setPos(1433, 0.27, 0.45, "赤脊山"); tick(3)
print_orig("走到黑衣威利旁边后，箭头指：", A.name._text, "|", A.info._text)

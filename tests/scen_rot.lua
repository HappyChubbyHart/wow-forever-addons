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
clickBtn("打法"); tick(2)
dump("R1. 路线开着，再点“打法”")
for _, f in ipairs(ALLFS) do if f._shown and tostring(f._text):find("打怪顺序", 1, true) then print_orig("ROT PANEL TEXT SHOWN: " .. strip(f._text):sub(1, 60)) end end
SlashCmdList["STEPGUIDE"]("详细"); tick(2)
dump("R2. /step 详细")
SlashCmdList["STEPGUIDE"]("简洁"); tick(2)

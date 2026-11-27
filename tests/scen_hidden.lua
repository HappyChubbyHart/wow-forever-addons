-- 铁炉堡地下（旧铁炉堡）：两个“!”在地下，地面走不进去
LEVEL = 19
AREA[1537] = 1455
NPCS[401] = { "所罗门镇长", 44, 29, 44 }
R[1433] = { -300, -2700, 2500, 2500, "赤脊山" }
AREA[44] = 1433
QUESTS[18] = { title = "送往暴风城的信", id = 18, level = 18, done = true, finisher = 401 }
setQuests({ QUESTS[18] })
QMAP = { questIdFrames = {} }
local function icon(name, qid, title, lv, who, x, y) _G[name] = { data = { Type = "available", Name = who, Id = qid, QuestData = { name = title, level = lv } }, UiMapID = 1455, x = x, y = y }; QMAP.questIdFrames[qid] = { [name] = name } end
icon("QH1", 90, "重要的传家宝", 15, "汤姆·费尔奇", 32.4, 44.4)
icon("QH2", 91, "永不安息的亡者", 15, "阿法德拉·顿沃尔", 33.7, 47.5)
icon("QH3", 92, "地面上的任务", 18, "地面的人", 50, 60)
local origImport = QuestieLoader.ImportModule
QuestieLoader.ImportModule = function(self, n) if n == "QuestieMap" then return QMAP end return origImport(self, n) end
setPos(1455, 0.378, 0.456, "铁炉堡"); tick(3)
dump("H1. 在铁炉堡，箭头本来要去赤脊山")
-- 地图上点了地下那个“!”
StepGuide_IconClick(_G.QH1); tick(2)
local A = ns._arrow
dump("H2. 点了地下的“!”")
-- 走到楼梯口
setPos(1455, 0.44, 0.518, "铁炉堡"); tick(2)
print_orig("H3. 到了楼梯口，箭头：", A.name._text, "|", A.info._text)
-- 下楼往里走
setPos(1455, 0.40, 0.50, "铁炉堡"); tick(2)
print_orig("H4. 下楼往里走，箭头：", A.name._text, "|", A.info._text)
setPos(1455, 0.33, 0.45, "铁炉堡"); tick(2)
print_orig("H5. 到门口，箭头：", A.name._text, "|", A.info._text)

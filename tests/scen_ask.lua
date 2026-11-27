NPCS[234] = { "巡山人卡尔·雷矛", 38, 24.7, 18.0 }
setQuests({ { title = "雷矛的包裹", id = 15, level = 15, done = true, finisher = 234, obj = { { text = "给卡尔·雷矛的包裹: 1/1", finished = true } } } })
setPos(1432, 0.166, 0.587, "洛克莫丹"); tick(3)
SlashCmdList.STEPGUIDEASK("我现在该干嘛")
RUNT()
local a = StepGuideDB.ask
print_orig("reloaded:", RELOADED, "ask id:", a and a.id, "q:", a and a.q, "t:", a and a.t)
print_orig("ctx:", a.ctx.zone, a.ctx.map, a.ctx.x, a.ctx.y, "lv", a.ctx.level, "xp", a.ctx.xp, "/", a.ctx.xpMax, "arrow:", a.ctx.arrow)
print_orig("ctx steps:", #a.ctx.steps, a.ctx.steps[1] and a.ctx.steps[1].title, "quests:", #a.ctx.quests, a.ctx.quests[1].title, a.ctx.quests[1].done, a.ctx.quests[1].obj and a.ctx.quests[1].obj[1])
fire("QUEST_LOG_UPDATE"); tick(2); dump("A1. 问完刷新后（还没回答）")
StepGuideAnswer = { id = a.id, q = a.q, a = "先去交任务。\n1. 点第一条，跟着箭头往北走\n2. 找巡山人卡尔·雷矛", t = "x" }
fire("QUEST_LOG_UPDATE"); tick(2); dump("A2. 回答到了（再 /ask 刷新后）")
click("answer"); tick(2); dump("A3. 点了回答（关掉）")
SlashCmdList.STEPGUIDEASK(""); print_orig("reloaded after /ask empty:", RELOADED)
InCombatLockdown = function() return true end
SlashCmdList.STEPGUIDEASK("打架时问"); dump("A4. 战斗中问", true)

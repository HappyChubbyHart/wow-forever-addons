StepGuideDB.taxi = { [2] = { name = "暴风城，艾尔文森林", map = 1415, x = 0.441, y = 0.695 }, [4] = { name = "哨兵岭，西部荒野", map = 1415, x = 0.425, y = 0.771 } }
ns.Travel.resetFlights()
NPCS[235] = { "亨菲·法奥克", 12, 40, 60 }
NPCS[234] = { "巡山人卡尔·雷矛", 38, 37.2, 49.2 }
setQuests({ { title = "圣洁之书", id = 13, level = 13, done = true, finisher = 235 }, { title = "雷矛的包裹", id = 15, level = 15, done = true, finisher = 234 } })
setPos(1453, 0.62, 0.40, "暴风城"); tick(3)
setPos(499, nil, nil, "矿道地铁"); tick(3); dump("T2. 地铁里")
clickBtn("飞行"); tick(2); dump("F1. 地铁里点飞行")
clickBtn("飞行"); setPos(1455, 0.77, 0.51, "铁炉堡"); tick(3); dump("T6. 出了地铁")

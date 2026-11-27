-- 在铁炉堡飞行管理员旁边，跟游戏里一样的任务
StepGuideDB.taxi = {
  [2] = { name = "暴风城，艾尔文森林", map = 1415, x = 0.441, y = 0.695 },
  [4] = { name = "哨兵岭，西部荒野", map = 1415, x = 0.425, y = 0.771 },
  [6] = { name = "铁炉堡，丹莫罗", map = 1415, x = 0.487, y = 0.524 },
}
ns.Travel.resetFlights()
NPCS[235] = { "亨菲·法奥克", 12, 40, 60 }
NPCS[234] = { "巡山人卡尔·雷矛", 38, 37.2, 49.2 }
NPCS[236] = { "宾格斯·雷管", 38, 26, 56 }
NPCS[237] = { "黑衣威利", 44, 27, 45 }
setQuests({
  { title = "圣洁之书", id = 13, level = 13, done = true, finisher = 235 },
  { title = "雷矛的包裹", id = 15, level = 15, done = true, finisher = 234 },
  { title = "寻找宾格斯", id = 16, level = 15, done = true, finisher = 236 },
  { title = "迪菲亚兄弟会", id = 18, level = 18, done = true, finisher = 237 },
})
setPos(1455, 0.555, 0.477, "铁炉堡")
tick(3); dump("I1. 铁炉堡飞行管理员旁边（自动）")
click("turnin15"); tick(2); dump("I2. 点了《雷矛的包裹》")
for _, n in ipairs(ns.Travel.flights()) do local z = {} for k in pairs(n.zones) do z[#z + 1] = k end print_orig("fly node", n.id, n.name, n.known and "known" or "-", table.concat(z, ",")) end

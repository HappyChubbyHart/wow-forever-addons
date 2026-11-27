-- 真实的地图大小（经典版）：丹莫罗、洛克莫丹、铁炉堡
R[1426] = { -3877.08, 1802.08, 3283.33, 4925.0, "丹莫罗" }
R[1432] = { -4487.5, -1993.75, 1839.58, 2758.33, "洛克莫丹" }
R[1455] = { -4569.24, -713.59, 527.61, 790.62, "铁炉堡" }
TAXI_ON_MAP[1426] = { { 6, "铁炉堡，丹莫罗", 0.600, 0.2875 } }
StepGuideDB.taxi = { [6] = { name = "铁炉堡，丹莫罗", map = 1415, x = 0.487, y = 0.524 } }
-- 游戏里存的“自动挪到边界”的点（挪了 200 码，挪到了山上）
StepGuideDB.linkFix = { ["1426-1432"] = { v = 2, wx = -5601.71, wy = -2627.03, moved = 200 } }
ns.Travel.resetFlights()
NPCS[234] = { "巡山人卡尔·雷矛", 38, 24.7, 18.0 }
setQuests({ { title = "雷矛的包裹", id = 15, level = 15, done = true, finisher = 234 } })
setPos(1426, 0.865, 0.495, "丹莫罗")
click("turnin15"); tick(3); dump("S1. 在南门哨岗")
-- 往南走到山口，再进洛克莫丹
setPos(1426, 0.866, 0.515, "丹莫罗"); tick(2)
setPos(1432, 0.173, 0.597, "洛克莫丹"); tick(2)
print_orig("crossing saved:", StepGuideDB.crossings and StepGuideDB.crossings["1426-1432"] and "yes" or "no")
tick(2); dump("S2. 进了洛克莫丹")
local c = StepGuideDB.crossings["1426-1432"]
print_orig(("crossing at world %.1f, %.1f"):format(c.wx, c.wy))
-- 回到丹莫罗另一边，看路线用不用记下的路口
setPos(1426, 0.70, 0.50, "丹莫罗"); tick(3); dump("S3. 回到丹莫罗中部")
for _, l in ipairs(ns.Travel.linkReport()) do if l:find("洛克莫丹") then print_orig("link:", l) end end

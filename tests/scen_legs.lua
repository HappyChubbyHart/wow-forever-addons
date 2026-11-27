R[1432] = { -4487.5, -1993.75, 1839.58, 2758.33, "洛克莫丹" }
R[1437] = { -2200, -400, 2800, 4100, "湿地" }
AREA[11] = 1437
NPCS[300] = { "阿什兰·暗石", 11, 50, 40 }
StepGuideAnswer = nil
setQuests({ { title = "水坝危机", id = 30, level = 18, done = true, finisher = 300 } })
local function show(tag)
  print_orig("==== " .. tag)
  for _, f in ipairs(frames) do
    if rawget(f, "step") and f._shown and f.step.key == "turnin30" and f.detail._shown then
      print_orig("    " .. tostring(f.detail._text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", "\n    "))
    end
  end
  local A = ns._arrow
  print_orig(("ARROW: %s | %s   [按钮 %s]"):format(A.name._text, A.info._text, ns._legButtons.next._shown and "显示" or "隐藏"))
end
setPos(1432, 0.25, 0.17, "洛克莫丹"); tick(2); click("turnin30"); tick(3); show("L1. 离山口 150 码（点了这一条看完整路线）")
setPos(1432, 0.25, 0.09, "洛克莫丹"); tick(3); show("L2. 走到山口那个点")
setPos(1432, 0.255, 0.04, "洛克莫丹"); tick(3); show("L3. 过了山口往北走了 90 码，还在洛克莫丹地图上")
ns._legButtons.prev._scripts.OnClick(ns._legButtons.prev); tick(2); show("L4. 点了“上一段”")
ns._legButtons.next._scripts.OnClick(ns._legButtons.next); tick(2); show("L5. 再点“下一段”")
print_orig("lastError:", StepGuideDB.lastError)

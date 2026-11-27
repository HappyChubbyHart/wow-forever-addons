NPCS[234] = { "巡山人卡尔·雷矛", 38, 24.7, 18.0 }
setQuests({ { title = "雷矛的包裹", id = 15, level = 15, done = true, finisher = 234 } })
setPos(1426, 0.86, 0.50, "丹莫罗"); tick(3)
local function widths(tag)
  local r
  for _, f in ipairs(frames) do if rawget(f, "step") and f._shown then r = f break end end
  print_orig(tag, "SG", StepGuideFrame._w, "row", r and r._w, "title", r and r.title._w, "arrowName", ns._arrow.name._w, "db.width", StepGuideDB.width)
end
widths("默认")
ns._applyWidth(450); StepGuideFrame:SetWidth(450); StepGuideDB.width = 450; tick(2); widths("拉宽到 450")
ns._applyWidth(100); tick(1); widths("拉到太窄（限制 220）")
ns._applyWidth(9999); tick(1); widths("拉到太宽（限制 700）")
SlashCmdList.STEPGUIDE("reset"); tick(1); widths("/step reset")
print_orig("lastError:", StepGuideDB.lastError)

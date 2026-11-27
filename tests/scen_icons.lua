RESCALED = 0
Questie.db = { profile = {} }
QuestieLoader.ImportModule = function(self, n)
  if n == "QuestieMap" then return { RescaleIcons = function() RESCALED = RESCALED + 1 end } end
  if n == "QuestieDB" then return QDB_REF end
  return {}
end
-- 找到 PLAYER_ENTERING_WORLD 的那个小框
fire("PLAYER_ENTERING_WORLD"); for _, f in ipairs(frames) do if f._scripts.OnEvent then local ok, e = pcall(f._scripts.OnEvent, f, "PLAYER_ENTERING_WORLD") if not ok then print_orig("ERR", e) end end end; print_orig("db after:", StepGuideDB ~= nil)
RUNT()
print_orig("第一次自动调：globalScale", Questie.db.profile.globalScale, "townsfolk", Questie.db.profile.globalTownsfolkScale, "rescaled", RESCALED, "db", StepGuideDB.questieIconScale)
SlashCmdList.STEPGUIDE("icons 40"); print_orig("/step icons 40 →", Questie.db.profile.globalScale, StepGuideDB.questieIconScale)
SlashCmdList.STEPGUIDE("icons 5"); print_orig("/step icons 5 →（最小 20%）", Questie.db.profile.globalScale)
SlashCmdList.STEPGUIDE("icons"); dump("查看", true)

R[1453] = { 0, 0, 1000, 1500, "Stormwind City" }
AREA[1519] = 1453
UPD = 0
Questie = Questie or {}
Questie.db = { char = { collapsedZones = { ["Darkshore"] = true } } }  -- 你自己早就收起了黑海岸
local orig = QuestieLoader.ImportModule
QuestieLoader.ImportModule = function(self, n) if n == "QuestieTracker" then return { Update = function() UPD = UPD + 1 end } end return orig(self, n) end
LOG = {
  { title = "Darkshore", isHeader = true }, { title = "Business in Auberdine", questID = 901, level = 17 },
  { title = "Redridge Mountains", isHeader = true }, { title = "A Baying of Gnolls", questID = 902, level = 20 },
  { title = "Stormwind City", isHeader = true }, { title = "Speaking of Fortitude", questID = 903, level = 24 },
  { title = "Westfall", isHeader = true }, { title = "The Defias Brotherhood", questID = 904, level = 18 },
}
local function show(tag)
  local t = {}
  for _, z in ipairs({ "Darkshore", "Redridge Mountains", "Stormwind City", "Westfall" }) do t[#t + 1] = z .. (Questie.db.char.collapsedZones[z] and "=收起" or "=展开") end
  print_orig(tag .. "  " .. table.concat(t, "  ") .. "  (Questie 刷新 " .. UPD .. " 次)")
end
setPos(1453, 0.5, 0.5, "Stormwind City")
ns.foldQuestieZones(true); show("1. 在暴风城")
setPos(1453, 0.5, 0.5, "Redridge Mountains"); ns.foldQuestieZones(true); show("2. 到了赤脊山")
Questie.db.char.collapsedZones["Westfall"] = nil; ns.foldQuestieZones(false); show("3. 你自己点开了西部荒野，接了个任务（不该被收回去）")
SlashCmdList["STEPGUIDE"]("任务栏"); show("4. /step 任务栏（全部展开，你自己收的黑海岸照旧）")
SlashCmdList["STEPGUIDE"]("任务栏"); show("5. 再输一次（又只展开这张地图）")
print_orig("lastError:", StepGuideDB.lastError)

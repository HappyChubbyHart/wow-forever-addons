-- 哨兵岭：背包满了，最近的“商人”是数据里的 Repair Bot（工程学召唤的，早就没了）→ 不该指它
LEVEL = 21
local QDB = QuestieLoader:ImportModule("QuestieDB")
local VEND = {  -- 跟 QuestieDB（Forever）里的真实记录一样
  [254695] = { name = "Repair Bot", spawns = { [40] = { { 53.9, 51.72 } } }, flags = 4 },
  [8931] = { name = "旅店老板希瑟", spawns = { [40] = { { 52.9, 53.7 } } }, flags = 135, friendly = "A", faction = 12, sub = "旅店老板" },
  [8934] = { name = "克里斯托弗·休温", spawns = { [40] = { { 52.2, 52.8 } } }, flags = 4, friendly = "A", faction = 12, sub = "杂货商" },
  [843]  = { name = "吉娜·麦克格雷格", spawns = { [40] = { { 57.6, 54.0 } } }, flags = 4, friendly = "A", faction = 12, sub = "商人" },
  [257057] = { name = "Glop", spawns = { [40] = { { 54.1, 52.0 } } }, flags = 4 },   -- 数据里什么都没有的
  [240482] = { name = "贝尔顿·崖酿", spawns = { [40] = { { 54.2, 52.1 } } }, flags = 128, sub = "旅店老板" }, -- 没阵营但有头衔：算
}
QDB.npcFlags = { VENDOR = 4, REPAIR = 16384, INNKEEPER = 128 }
QDB.NPCPointers = {}
for id in pairs(VEND) do QDB.NPCPointers[id] = true end
QDB.QueryNPCSingle = function(id, f)
  local n = VEND[id]; if not n then return nil end
  if f == "npcFlags" then return n.flags end
  if f == "spawns" then return n.spawns end
  if f == "name" then return n.name end
  if f == "friendlyToFaction" then return n.friendly end
  if f == "factionID" then return n.faction end
  if f == "subName" then return n.sub end
end
C_Container.GetContainerNumFreeSlots = function() return 0 end
setQuests({})
setPos(1436, 0.540, 0.519, "西部荒野"); tick(3); tick(3)
local A = ns._arrow
for _, f in ipairs(frames) do if rawget(f, "title") and tostring(f.title._text):find("背包满了", 1, true) and f._scripts.OnClick then f._scripts.OnClick(f) end end
tick(2)
print_orig("R1. 哨兵岭（54.0, 51.9），背包满了，箭头：", A.name._text, "|", A.info._text)

-- 月溪镇：背包满了，箭头指最近的商人“迪菲亚奸商”，他在大房子二楼，一楼看不到
LEVEL = 21
local QDB = QuestieLoader:ImportModule("QuestieDB")
local VEND = {
  [1669] = { name = "迪菲亚奸商", spawns = { [40] = { { 43.47, 66.76 } } }, flags = 16388 + 128 },
  [843]  = { name = "加娜·伯尔", spawns = { [40] = { { 57.6, 53.9 } } }, flags = 128 },   -- 哨兵岭的商人
}
QDB.NPCPointers = { [1669] = true, [843] = true }
QDB.QueryNPCSingle = function(id, f)
  local n = VEND[id]; if not n then return nil end
  if f == "npcFlags" then return n.flags end
  if f == "spawns" then return n.spawns end
  if f == "name" then return n.name end
  if f == "friendlyToFaction" then return "AH" end
end
C_Container.GetContainerNumFreeSlots = function() return 0 end
INDOORS = true
function IsIndoors() return INDOORS end
setQuests({})
setPos(1436, 0.436, 0.672, "西部荒野"); tick(3); tick(3)
local A = ns._arrow
-- 点“背包满了”这一条
for _, f in ipairs(frames) do if rawget(f, "title") and tostring(f.title._text):find("背包满了", 1, true) and f._scripts.OnClick then f._scripts.OnClick(f) end end
tick(2)
print_orig("F1. 站在一楼（43.6, 67.2），箭头：", A.name._text, "|", A.info._text)
setPos(1436, 0.452, 0.640, "西部荒野"); tick(2)
print_orig("F2. 从远一点走过来，箭头：", A.name._text, "|", A.info._text)
setPos(1436, 0.4352, 0.6690, "西部荒野"); tick(2)
print_orig("F3. 站在他正下方，箭头：", A.name._text, "|", A.info._text)
-- 哨兵岭的商人（普通的，不在楼上），人在屋里
setPos(1436, 0.574, 0.540, "西部荒野"); tick(2)
print_orig("F4. 哨兵岭：最近的商人是普通的，在屋里、就在旁边，箭头：", A.name._text, "|", A.info._text)
INDOORS = false; tick(2)
print_orig("F5. 同上，在屋外：", A.name._text, "|", A.info._text)

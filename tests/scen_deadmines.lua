-- 死在死亡矿井里：鬼魂在月溪镇，尸体在地图上标在山后面（41, 81），入口是月溪镇西南边的大房子（42.6, 71.6）
LEVEL = 21
function UnitIsDeadOrGhost() return true end
function UnitIsGhost() return true end
C_DeathInfo = { GetCorpseMapPosition = function(m) if m == 1436 then return { x = 0.413, y = 0.81 } end end }
setQuests({})
setPos(1436, 0.432, 0.692, "西部荒野"); tick(3); tick(3)
local A = ns._arrow
dump("D1. 鬼魂在月溪镇（43.2, 69.2）")
setPos(1436, 0.427, 0.714, "西部荒野"); tick(2)
print_orig("D2. 走到大房子门口，箭头：", A.name._text, "|", A.info._text)
setPos(1436, 0.420, 0.760, "西部荒野"); tick(2)
print_orig("D3. 进了矿道往下走，箭头：", A.name._text, "|", A.info._text)
setPos(1436, 0.414, 0.805, "西部荒野"); tick(2)
print_orig("D4. 走到最里面，箭头：", A.name._text, "|", A.info._text)

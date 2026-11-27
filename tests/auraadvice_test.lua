-- Sidekick 1.10.0 光环推荐：按怪、按自己的属性动态推荐光环
local AD = arg[1]
local WIDGETS = {}
local widget
widget = function()
  local w = { _scripts = {}, _shown = true }
  WIDGETS[#WIDGETS + 1] = w
  return setmetatable(w, { __index = function(t, k)
    if k == "SetScript" then return function(self, n, f) self._scripts[n] = f end end
    if k == "SetText" then return function(self, s) self._text = s end end
    if k == "GetText" then return function(self) return self._text end end
    if k == "Show" then return function(self) self._shown = true end end
    if k == "Hide" then return function(self) self._shown = false end end
    if k == "IsShown" then return function(self) return self._shown end end
    if k == "IsPlaying" then return function() return false end end
    if k == "GetStringHeight" then return function() return 12 end end
    if tostring(k):match("^Create") then return function() return widget() end end
    return function() end
  end })
end
function CreateFrame() local f = widget() EVF = EVF or f return f end
UIParent = widget(); GameTooltip = widget(); UISpecialFrames = {}
T = 1000
function GetTime() return T end
function time() return 1795500000 + T end
TIMERS, TICKERS = {}, {}
C_Timer = { After = function(sec, f) TIMERS[#TIMERS + 1] = { at = T + sec, f = f } end,
  NewTicker = function(sec, f) TICKERS[#TICKERS + 1] = { every = sec, f = f, next = T + sec } end }
local function advance(sec)
  local stop = T + sec
  while true do
    local best, bi
    for i, x in ipairs(TIMERS) do if x.at <= stop and (not best or x.at < best.at) then best, bi = x, i end end
    for _, x in ipairs(TICKERS) do if x.next <= stop and (not best or x.next < best.at) then best, bi = { at = x.next, tick = x }, nil end end
    if not best then break end
    T = math.max(T, best.at)
    if best.tick then best.tick.next = best.tick.next + best.tick.every; best.tick.f()
    else table.remove(TIMERS, bi); best.f() end
  end
  T = stop
end
LOG = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end LOG[#LOG + 1] = table.concat(t, " ") end
SlashCmdList = {}
function hooksecurefunc() end

-- 保密值（游戏里不能比较）
SECRET = setmetatable({}, { __eq = function() error("比较了保密值") end, __lt = function() error("比较了保密值") end,
  __le = function() error("比较了保密值") end, __concat = function() error("拼接了保密值") end })
function issecretvalue(v) return v == nil and false or rawequal(v, SECRET) end
HIDE = {}   -- 哪些读数是保密的
local function S(key, v) if HIDE[key] then return SECRET end return v end

-- 玩家
ME = { level = 21, armor = 900, min = 60, max = 80, speed = 3.4, inCombat = false, group = 0, instance = false }
SPELLS = { -- 姿态栏：光环
  { id = 643, icon = 135893, name = "虔诚光环" },
  { id = 7294, icon = 135873, name = "惩罚光环" },
}
ACTIVE = 1
NAMES = { [643] = "虔诚光环", [7294] = "惩罚光环", [19891] = "火焰抗性光环", [10290] = "虔诚光环" }
function GetNumShapeshiftForms() return #SPELLS end
function GetShapeshiftForm() return ACTIVE end
function GetShapeshiftFormInfo(i) local s = SPELLS[i] return s.icon, ACTIVE == i, true, s.id end
C_Spell = { GetSpellName = function(id) return NAMES[id] end, GetSpellTexture = function(id) return 100000 + id end,
  GetSpellCooldown = function() return { isActive = false } end, IsSpellUsable = function() return true end }
C_SpellBook = { IsSpellKnown = function(id) for _, s in ipairs(SPELLS) do if s.id == id then return true end end return false end,
  GetNumSpellBookSkillLines = function() return 0 end }
C_ActionBar = { FindSpellActionButtons = function(id) if id == 7294 then return { 6 } end if id == 643 then return { 7 } end return {} end }
function GetBindingKey(b) if b == "ACTIONBUTTON6" then return "6" end if b == "ACTIONBUTTON7" then return "7" end end
C_UnitAuras = { GetAuraDataByIndex = function(unit, i)
  if ME.inCombat then error("战斗中读不到") end
  local list = {}
  local s = SPELLS[ACTIVE]
  if s then list[#list + 1] = { name = s.name, sourceUnit = "player", expirationTime = 0, duration = 0 } end
  if OTHER_AURA then list[#list + 1] = { name = OTHER_AURA, sourceUnit = "party1", expirationTime = 0, duration = 0 } end
  list[#list + 1] = { name = "力量祝福", sourceUnit = "player", expirationTime = T + 3000, duration = 3600 }
  return list[i] end }
C_Secrets = { ShouldAurasBeSecret = function() return ME.inCombat end }

-- 目标和名牌
UNITS = {}
local function U(u) return UNITS[u] end
function UnitExists(u) if u == "player" then return true end return U(u) ~= nil end
function UnitCanAttack(a, u) return U(u) ~= nil and U(u).hostile end
function UnitIsDead(u) return U(u) and U(u).dead or false end
function UnitIsDeadOrGhost() return false end
function UnitIsPlayer(u) return u == "player" end
function UnitLevel(u) if u == "player" then return ME.level end return U(u) and U(u).level end
function UnitClassification(u) return U(u) and U(u).class or "normal" end
function UnitName(u) if u == "player" then return "Player" end return U(u) and S("name", U(u).name) end
function UnitAttackSpeed(u) if u == "player" then return S("stats", ME.speed) end return U(u) and S("stats", U(u).speed) end
function UnitDamage(u) if u == "player" then return S("stats", ME.min), S("stats", ME.max) end end
function UnitArmor(u) return S("stats", ME.armor), S("stats", ME.armor + (ACTIVE == 1 and 275 or 0)) end
function UnitResistance(u, i) return 0, S("stats", 0), S("stats", 0), 0 end
function UnitThreatSituation(p, u) if U(u) and U(u).onMe then return 3 end return nil end
function UnitAffectingCombat() return ME.inCombat end
function UnitClass(u) return "圣骑士", "PALADIN" end
function UnitOnTaxi() return false end
function IsMounted() return false end
function IsResting() return false end
function IsInGroup() return ME.group > 0 end
function GetNumGroupMembers() return ME.group end
function IsInInstance() return ME.instance, ME.instance and "party" or "none" end
function GetRealZoneText() return ME.zone or "赤脊山" end
function UnitHealthPercent() return 1 end
C_CurveUtil = nil

ns = {}
local function load_(file) assert(loadfile(AD .. "/" .. file))("Sidekick", ns) end
load_("Core.lua"); load_("Remind.lua"); load_("AuraAdvice.lua")
SidekickDB = {}
local function fire(e, ...) EVF._scripts.OnEvent(EVF, e, ...) end
fire("PLAYER_LOGIN")
advance(1)

local function icons()
  -- 提醒图标：找所有显示着的 label/sub 文字
  local out = {}
  for _, w in ipairs(WIDGETS) do
    if w._text and w._text ~= "" and (w._text == "换光环" or w._text == "开光环" or w._text == "上祝福" or w._text == "开圣印") then
      out[#out + 1] = w._text
    end
  end
  return table.concat(out, ",")
end
local function remindIcons()
  for _, w in ipairs(WIDGETS) do if w._text == "换光环" or w._text == "开光环" then w._text = "" end end
  ns.Remind.update()
  local res = {}
  for _, w in ipairs(WIDGETS) do
    if w._text == "换光环" or w._text == "开光环" then res[#res + 1] = w._text end
  end
  return table.concat(res, ",")
end
local function subTexts()
  local res = {}
  for _, w in ipairs(WIDGETS) do local sb = rawget(w, "sub") if sb and rawget(sb, "_text") and sb._text ~= "" and w._shown and rawget(w, "label") and (w.label._text == "换光环" or w.label._text == "开光环") then res[#res + 1] = sb._text end end
  return table.concat(res, ",")
end
local function show(tag)
  LOG = {}
  T = T + 1
  ns.commands["光环"]()
  io.write("== ", tag, "\n")
  for _, l in ipairs(LOG) do io.write("  ", (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), "\n") end
  local line = _G.SidekickAPI.auraLine()
  io.write("  打法小抄这一行：", tostring(line), "\n")
  io.write("  脚下提醒图标：", remindIcons(), "   小字：", subTexts(), "\n")
end
local function hit(n, school, event) for _ = 1, n do fire("UNIT_COMBAT", "player", event or "WOUND", "", SECRET, school or 1) end end

show("1. 没点怪，开着虔诚光环")
UNITS.target = { name = "赤脊山豺狼人", level = 21, hostile = true, speed = 2.0 }
show("2. 点了一只同级普通怪（开着虔诚）→ 该换惩罚")
UNITS.target = { name = "黑石斥候", level = 23, hostile = true, class = "elite", speed = 2.0 }
show("3. 点了一只高 2 级的精英怪")
ACTIVE = 2; fire("UPDATE_SHAPESHIFT_FORM")
UNITS.target = { name = "赤脊山豺狼人", level = 21, hostile = true, speed = 2.0, onMe = true }
show("4. 开着惩罚光环打同级普通怪 → 不用换")

-- 被三只围住
ME.inCombat = true; fire("PLAYER_REGEN_DISABLED")
UNITS.nameplate1 = { name = "赤脊山豺狼人", level = 21, hostile = true, onMe = true }
UNITS.nameplate2 = { name = "赤脊山豺狼人", level = 21, hostile = true, onMe = true }
UNITS.nameplate3 = { name = "赤脊山豺狼人", level = 22, hostile = true, onMe = true }
for _ = 1, 8 do hit(1); hit(1, 1, "DODGE"); advance(0.5); hit(1); advance(0.5) end
show("5. 战斗中被 3 只围住（名牌上 3 只在打你）")
ME.inCombat = false; fire("PLAYER_REGEN_ENABLED"); advance(1)
UNITS.nameplate1, UNITS.nameplate2, UNITS.nameplate3 = nil, nil, nil

-- 法师怪：放火球，几乎不近身
ME.level = 36; SPELLS[3] = { id = 19891, icon = 135824, name = "火焰抗性光环" }; fire("SPELLS_CHANGED"); advance(1)
UNITS.target = { name = "迪菲亚魔术师", level = 36, hostile = true, speed = 2.0, onMe = true }
ME.inCombat = true; fire("PLAYER_REGEN_DISABLED")
for _ = 1, 6 do fire("UNIT_SPELLCAST_START", "target", SECRET, SECRET, 1); hit(1, 4); advance(2) end
hit(1); advance(1)
show("6. 36 级、学会了火焰抗性光环；正在打一个放火球的法师怪")
ME.inCombat = false; fire("PLAYER_REGEN_ENABLED"); advance(1)
UNITS.target = nil; advance(1)
UNITS.target = { name = "迪菲亚魔术师", level = 36, hostile = true, speed = 2.0 }
show("7. 脱战后再点同一种法师怪（还没开打）→ 记得它放火")
table.remove(SPELLS, 3); ME.level = 21; fire("SPELLS_CHANGED"); advance(1)

-- 五人副本
ME.group = 5; ME.instance = true; ME.zone = "死亡矿井"
UNITS.target = { name = "迪菲亚矿工", level = 19, hostile = true, speed = 2.0 }
show("8. 五人副本里（死亡矿井），点着 19 级的怪")
OTHER_AURA = "虔诚光环"; fire("PLAYER_REGEN_ENABLED"); advance(1)
show("9. 队里另一个圣骑士已经开了虔诚光环")
OTHER_AURA = nil; fire("PLAYER_REGEN_ENABLED"); advance(1)
ME.group = 0; ME.instance = false; ME.zone = nil

-- 游戏把数值都保密
HIDE = { stats = true, name = true }
UNITS.target = { name = "某怪", level = 22, hostile = true, speed = 2.0 }
show("10. 护甲、伤害、怪名字都读不到（保密）→ 用记下的数，照样给建议")
HIDE = {}
-- 只会一个光环
SPELLS = { { id = 10290, icon = 135893, name = "虔诚光环" } }; ACTIVE = 1; ME.level = 12; fire("SPELLS_CHANGED"); advance(1)
show("11. 12 级只会虔诚光环 → 不叫你换")
ACTIVE = 0; fire("UPDATE_SHAPESHIFT_FORM"); UNITS.target = { name = "狼", level = 12, hostile = true, speed = 2.0 }; advance(1.5)
show("12. 光环没开、点了怪 → 提醒“开光环”")
io.write("lastError: ", tostring(SidekickDB.lastError or ns.lastError), "\n")
io.write("记住的怪：")
for k, v in pairs(SidekickDB.auraMobs or {}) do io.write(k, "(", v.fights, "次) ") end
io.write("\n")
